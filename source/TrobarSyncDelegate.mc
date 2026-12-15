// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Communications;
using Toybox.Application.Storage;
using Toybox.Application.Properties;
using Toybox.Media;
using Toybox.PersistedContent;
using Toybox.WatchUi;
using Toybox.Time;
using Toybox.System;
using Toybox.Lang;

// A lexical-only interface (exists purely at compile time) purely so
// `has :getId` has genuine ambiguity to work with — see _idFromHandle.
typedef _ContentHandle as interface {
    function getId() as Lang.Object;
};

// The sync entry point for an Audio Content Provider app: whenever
// isSyncNeeded() returns true, the system activates the watch's own
// configured WiFi and calls onStartSync() — no phone needs to be present.
// This is also the one guaranteed moment WiFi is up, so pairing redemption
// (TrobarPairing.redeemIfNeeded) happens as the very first step here rather
// than anywhere else.
//
// Sequencing mirrors Garmin's own monkeymusic sample: single-threaded,
// callback-chained (Monkey C has no coroutines/threads) — deletes fully
// complete before downloads start, and downloads go one at a time via
// recursion through the *Acked callbacks below, not in parallel.
//
// Known, deliberate deprecation risk: what's marked
// "may be removed after System 9" is AppBase.getSyncDelegate() (the getter
// that registers this class), not this class or its methods. If that
// getter is ever removed, playback keeps working (getContentDelegate() is
// unmarked) — only new-content delivery would silently stop, which would
// look like a server problem rather than an app one. Not acted on now;
// tracked deliberately rather than missed.
//
// Known Connect IQ platform limitation (trobar-garmin#20) — confirmed on a
// real fenix5plus across three independent scenarios (nothing to sync, one
// track that never even started downloading, and a real fully-successful
// multi-track sync with live transcoding): the system's own sync-progress
// screen can stay stuck at 0% and never dismiss itself, even though a debug
// breadcrumb confirmed Communications.notifySyncComplete() was genuinely
// called every time, correctly, per Garmin's own documented contract. A
// 400ms Timer-based delay before that call was tried and made no
// difference — reverted rather than kept as dead complexity. This appears
// to be a firmware/platform bug outside this app's control, not something
// fixable in onStartSync()'s own sequencing. Don't re-attempt a delay-based
// fix without new evidence; if it recurs, the sync itself has almost
// certainly still completed (verify server-side) — cancelling the stuck
// screen is safe.
//
// QUALIFIED by trobar-garmin#44, found later: that crash
// threw inside _computePlayOrder() — called from _processNextDownload()
// immediately before notifySyncComplete() — so on any sync it reached, the
// completion notification never happened at all. "Downloads finish, screen
// never dismisses" is the same symptom from a cause that WAS in this app's
// control, which is what the paragraph above rules out. So treat "platform
// bug, nothing to do here" as unconfirmed rather than settled.
//
// It is not a straight replacement, and #56 exists to establish which:
// #44 only fired when the play-order remainder held 2+ entries (an
// insertion sort's inner loop never runs with fewer), so a multi-track
// sync of a single playlist — every entry claimed, remainder empty —
// reproduces #20's conditions without touching #44's. That may be how both
// were true at once. And the breadcrumb above did record
// notifySyncComplete() being called on a successful multi-track sync,
// which #44 firing would have prevented. Don't repeat "#44 explained #20"
// as though it were established.
//
// NB, reconciling this with the notifySyncProgress() comment below: that
// fix and this finding aren't in tension, even though read back-to-back
// they can sound like it. notifySyncProgress() is necessary — skipping it
// entirely was separately confirmed to hang every time — but not
// sufficient, per the testing above, to guarantee the screen dismisses.
// The calls stay because Garmin's contract requires them (and SubMusic,
// a real Store-published app, keeps the same calls) — not because they
// cure this bug. Don't read #18's original "fixes the stuck screen"
// framing as still accurate; that's what this comment corrects.
class TrobarSyncDelegate extends Communications.SyncDelegate {

    var _serverUrl as Lang.String or Null = null;
    var _token as Lang.String or Null = null;
    var _toDelete as Lang.Array or Null = null;
    var _toDownload as Lang.Array or Null = null;
    var _downloaded as Lang.Array or Null = null;
    var _playlists as Lang.Array or Null = null;
    // The albums whose cover this sync still fetches (TrobarCovers.plan).
    var _coverTodo as Lang.Array<Lang.Dictionary> = [] as Lang.Array<Lang.Dictionary>;
    // The filename of the one playlist this watch plays, chosen per device
    // on the server (trobar-server's play_playlist), or null to play
    // everything: see _computePlayOrder().
    var _playPlaylist as Lang.String or Null = null;
    var _deleteIndex as Lang.Number = 0;
    var _downloadIndex as Lang.Number = 0;
    // Per Garmin's own docs for onStartSync(): notifySyncProgress() "must"
    // be called intermittently, not just notifySyncComplete() at the end —
    // confirmed on a real fenix5plus that skipping it entirely (as this
    // class originally did) leaves the system's sync screen stuck
    // indefinitely even though notifySyncComplete() *is* still called.
    // Necessary, not sufficient, though — see the class-level comment
    // above on #20 for what calling it does *not* guarantee. The two
    // totals below drive this periodic call.
    var _totalItems as Lang.Number = 0;
    var _completedItems as Lang.Number = 0;
    var _playsSent as Lang.Number = 0;
    // Holds a short internal reason code ("network" etc, see TrobarStatus)
    // — not a localized string — so it can double as what gets persisted
    // to LAST_SYNC_STATUS, localizing only at the point of use.
    var _firstError as Lang.String or Null = null;
    // The current download's size as last reported to _onDownloadProgress;
    // null until it reports one.
    var _downloadFileSize as Lang.Number or Null = null;
    // onStopSync's cancelAllRequests() doesn't unwind the callback chain —
    // a cancelled request still invokes its callback (with a failure code),
    // which would otherwise walk the rest of the list and call
    // notifySyncComplete a second time. Checked at the top of both
    // "process next" drivers, which every callback funnels back into.
    var _cancelled as Lang.Boolean = false;
    // Set by the one call to notifySyncComplete() a sync makes, so a
    // callback that throws after completing cannot complete it twice.
    var _finished as Lang.Boolean = false;

    function initialize() {
        SyncDelegate.initialize();
    }

    function isSyncNeeded() as Lang.Boolean {
        // Once paired: there's no cheap way to know "nothing changed" without
        // a network round trip, so this is a time gap instead. A sync is
        // needed once minSyncGapHours (a setting, 6 by default, 0 for none)
        // have passed since the last one that finished with no error, so a
        // failed sync is tried again at the next opportunity.
        if (TrobarPairing.isPaired()) {
            // The gap applies to every sync, the one Garmin offers after the
            // status screen included: the system can't tell the app who asked.
            // Someone who wants each sync they ask for to run sets the gap to
            // none (trobar-garmin#24).
            return _gapHasPassed(Time.now().value());
        }
        // A URL the app can't use is the same as no URL at all here: waking
        // WiFi for it would spend battery on a request that cannot succeed.
        var serverUrl = TrobarApi.normalizeServerUrl(Properties.getValue("serverUrl"));
        var code = Properties.getValue("enrollCode");
        return serverUrl != null &&
            (code instanceof Lang.String) && !(code as Lang.String).equals("");
    }

    function _gapHasPassed(now as Lang.Number) as Lang.Boolean {
        var lastOk = Storage.getValue(TrobarStorageKeys.LAST_SYNC_OK_AT);
        var hours = Properties.getValue("minSyncGapHours");
        // A gap of 0 needs no case of its own: any time since is >= 0.
        if (!(lastOk instanceof Lang.Number) || !(hours instanceof Lang.Number)) {
            return true;
        }
        return now - (lastOk as Lang.Number) >= (hours as Lang.Number) * 3600;
    }

    function onStartSync() as Void {
        _cancelled = false;
        _finished = false;
        _firstError = null;
        _deleteIndex = 0;
        _downloadIndex = 0;
        _totalItems = 0;
        _completedItems = 0;
        _playsSent = 0;
        // Reported here, before anything can fail, so every exit path to
        // notifySyncComplete() — including an early bail-out on a pairing
        // failure, missing config, or a non-200 /changes response, all more
        // common in practice than a mid-download error — is preceded by at
        // least one notifySyncProgress() call. The call in
        // _onChangesResponse below is now redundant-but-harmless rather
        // than load-bearing.
        TrobarDiag.start();
        TrobarDiag.progress(0);
        try {
            // The move off the old single-map store, once per watch. Until
            // it has verified, this sync touches nothing: the next one tries
            // the move again.
            if (!TrobarContentStore.migrateLegacyMap()) {
                _complete("sync_error");
                return;
            }
            TrobarPairing.redeemIfNeeded(method(:_onPairingDone));
        } catch (e) {
            _abort(e);
        }
    }

    function onStopSync() as Void {
        _cancelled = true;
        _finished = true;
        Communications.cancelAllRequests();
        TrobarCovers.stop();
        TrobarDiag.log("onStopSync");
        TrobarDiag.complete(null);
    }

    // Every way a sync ends goes through here: the outcome is recorded and
    // the system's sync screen is told, once. A Storage write that throws
    // (a full store) must not stand between a sync and its completion.
    function _complete(reason as Lang.String or Null) as Void {
        if (_finished) {
            return;
        }
        _finished = true;
        try {
            _recordSyncOutcome(reason);
        } catch (e) {
            System.println("trobar: recording the sync outcome failed: " + e.getErrorMessage());
        }
        TrobarDiag.complete(reason != null ? TrobarStatus.reasonText(reason) : null);
    }

    // An exception escaping a callback would leave the sync unfinished, and
    // the system's sync screen waiting for a completion that never comes.
    // Every callback catches and ends here instead.
    function _abort(e as Lang.Exception) as Void {
        System.println("trobar: sync failed: " + e.getErrorMessage());
        if (_cancelled) {
            return;
        }
        _complete("sync_error");
    }

    function _onPairingDone(paired as Lang.Boolean, failureReason as Lang.String or Null) as Void {
        // Logged, not counted as the first callback: when the watch is
        // already paired this runs synchronously inside onStartSync.
        TrobarDiag.log("_onPairingDone " + paired);
        try {
            if (!paired) {
                var reason = failureReason != null ? failureReason : "network";
                // Recorded here for the same reason as every other exit path
                // (see _onChangesResponse): a sync that dies before it starts
                // must not leave LAST_SYNC_STATUS/LAST_SYNC_AT describing the
                // previous run. Invisible today — TrobarStatus stopped reading
                // LAST_SYNC_STATUS, and a pairing failure is separately
                // recorded under LAST_PAIRING_STATUS — but two sibling branches
                // disagreeing about whether to record is how that key comes
                // back wrong the day something reads it again.
                _complete(reason);
                return;
            }

            // Re-read and re-normalized rather than carried over from pairing:
            // the user can edit serverUrl in Garmin Connect Mobile at any time,
            // including after a successful pairing, so a watch that paired fine
            // can still hold an unusable URL by the time it syncs.
            var serverUrl = TrobarApi.normalizeServerUrl(Properties.getValue("serverUrl"));
            var rawToken = Storage.getValue(TrobarStorageKeys.DEVICE_TOKEN);

            if (serverUrl == null || !(rawToken instanceof Lang.String)) {
                _complete("not_configured");
                return;
            }

            _serverUrl = serverUrl as Lang.String;
            _token = rawToken as Lang.String;
            _reportPlays();
        } catch (e) {
            _abort(e);
        }
    }

    // What the watch played since the last sync, before anything else. It
    // can't stop the sync: whatever the answer, /changes comes next.
    function _reportPlays() as Void {
        var plays = TrobarPlays.reportable();
        _playsSent = plays.size();
        if (_playsSent == 0) {
            TrobarApi.getChanges(_serverUrl as Lang.String, _token as Lang.String, method(:_onChangesResponse));
        } else {
            TrobarApi.postPlays(_serverUrl as Lang.String, _token as Lang.String, plays, method(:_onPlaysReported));
        }
    }

    function _onPlaysReported(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void {
        TrobarDiag.callback("_onPlaysReported " + responseCode);
        try {
            if (TrobarPlays.isSettled(responseCode)) {
                TrobarPlays.dropFirst(_playsSent);
            }
            if (!_cancelled) {
                TrobarApi.getChanges(_serverUrl as Lang.String, _token as Lang.String, method(:_onChangesResponse));
            }
        } catch (e) {
            _abort(e);
        }
    }

    function _onChangesResponse(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void {
        TrobarDiag.callback("_onChangesResponse " + responseCode);
        try {
            if (responseCode != 200 || data == null) {
                // Without this, a sync that dies here leaves LAST_SYNC_STATUS/
                // LAST_SYNC_AT holding whatever the *previous* sync recorded —
                // the status screen would then read "Paired: name" as though
                // nothing happened, while a partial download failure further
                // down is reported faithfully.
                var reason = responseCode != 200 ? TrobarApi.failureReason(responseCode) : "network";
                if (reason.equals("unauthorized")) {
                    _dropRevokedPairing();
                }
                _complete(reason);
                return;
            }

            var rawToDelete = data["to_delete"];
            var rawToDownload = data["to_download"];
            var rawDownloaded = data["downloaded"];
            var rawPlaylists = data["playlists"];
            _toDelete = rawToDelete instanceof Lang.Array ? rawToDelete as Lang.Array : [];
            _toDownload = rawToDownload instanceof Lang.Array ? rawToDownload as Lang.Array : [];
            _downloaded = rawDownloaded instanceof Lang.Array ? rawDownloaded as Lang.Array : [];
            _playlists = rawPlaylists instanceof Lang.Array ? rawPlaylists as Lang.Array : [];
            _playPlaylist = _readPlayPlaylist(data);
            // Covers no longer wanted go now, locally; the rest are fetched
            // after the tracks (trobar-garmin#54). A cover problem must never
            // stand in the way of the tracks.
            try {
                var rawCovers = data["covers"];
                _coverTodo = TrobarCovers.plan(rawCovers instanceof Lang.Array ? rawCovers as Lang.Array : null);
            } catch (e) {
                System.println("trobar: cover plan failed: " + e.getErrorMessage());
                _coverTodo = [] as Lang.Array<Lang.Dictionary>;
            }

            _totalItems = (_toDelete as Lang.Array).size() + (_toDownload as Lang.Array).size();
            _completedItems = 0;
            _reportProgress();

            _processNextDelete();
        } catch (e) {
            _abort(e);
        }
    }

    // The changes answer's play_playlist: the filename of the one playlist to
    // play, or null for everything. Anything but a string, an older server's
    // missing key included, is everything.
    function _readPlayPlaylist(data as Lang.Dictionary) as Lang.String or Null {
        var raw = data["play_playlist"];
        return raw instanceof Lang.String ? raw as Lang.String : null;
    }

    // See the comment on _totalItems above: without at least one call here,
    // a real device's own sync screen has been observed to never dismiss
    // itself even though notifySyncComplete() is called correctly.
    function _reportProgress() as Void {
        var pct = _totalItems > 0 ? (_completedItems * 100 / _totalItems) : 100;
        TrobarDiag.progress(pct as Lang.Number);
    }

    function _processNextDelete() as Void {
        if (_cancelled) {
            return;
        }
        var deletes = _toDelete as Lang.Array;
        if (_deleteIndex >= deletes.size()) {
            _downloadIndex = 0;
            _processNextDownload();
            return;
        }

        var entry = deletes[_deleteIndex] as Lang.Dictionary;
        var trackId = entry["track_id"] as Lang.Number;
        _removeFromContentMap(trackId);

        var serverUrl = _serverUrl;
        var token = _token;
        if (serverUrl == null || token == null) {
            _deleteIndex++;
            _completedItems++;
            _processNextDelete();
            return;
        }
        TrobarApi.ackTrack(serverUrl, token, trackId, "removed", null, method(:_onDeleteAcked));
    }

    // Response code intentionally ignored: on failure the server simply
    // keeps the track in status='removed' and re-sends it as a to_delete
    // entry next sync, so a dropped ack here just costs one extra round
    // trip later, not correctness.
    function _onDeleteAcked(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void {
        TrobarDiag.callback("_onDeleteAcked " + responseCode);
        try {
            if (_cancelled) {
                return;
            }
            _deleteIndex++;
            _completedItems++;
            _reportProgress();
            _processNextDelete();
        } catch (e) {
            _abort(e);
        }
    }

    // If the store had already lost this track's entry for some other
    // reason, the cached audio itself is orphaned here — nothing calls
    // deleteCachedItem for it, since there's no id left to reference. Not
    // expected in normal operation (TrobarContentStore is the only place a
    // content id is ever recorded), but worth knowing as a failure mode.
    function _removeFromContentMap(trackId as Lang.Number) as Void {
        var contentId = TrobarContentStore.contentId(trackId);
        if (contentId != null) {
            Media.deleteCachedItem(new Media.ContentRef(contentId as Lang.Object, Media.CONTENT_TYPE_AUDIO));
        }
        TrobarContentStore.remove(trackId);
        TrobarCovers.forgetTrack(trackId);
    }

    function _processNextDownload() as Void {
        if (_cancelled) {
            return;
        }
        var downloads = _toDownload as Lang.Array;
        if (_downloadIndex >= downloads.size()) {
            // The downloads are already on the watch: a play order that
            // cannot be computed is reported, and the sync still completes.
            try {
                _computePlayOrder();
            } catch (e) {
                System.println("trobar: play order failed: " + e.getErrorMessage());
                if (_firstError == null) {
                    _firstError = "sync_error";
                }
            }
            // Then the album covers, one at a time; the sync goes on when
            // they're done, whatever came of them (trobar-garmin#54).
            if (_coverTodo.size() > 0 && _serverUrl != null) {
                var todo = _coverTodo;
                _coverTodo = [] as Lang.Array<Lang.Dictionary>;
                TrobarCovers.fetch(_serverUrl as Lang.String, todo, method(:_afterCovers));
                return;
            }
            _afterCovers();
            return;
        }

        var entry = downloads[_downloadIndex] as Lang.Dictionary;
        var trackId = entry["track_id"] as Lang.Number;

        // A track the watch can't play as sent (a FLAC with transcoding off)
        // is skipped, and the sync says how to fix it, rather than spending
        // the download to report a network error.
        if (!TrobarApi.isPlayableDownload(entry)) {
            if (_firstError == null) {
                _firstError = "needs_mp3";
            }
            _downloadIndex++;
            _completedItems++;
            _processNextDownload();
            return;
        }

        var serverUrl = _serverUrl;
        var token = _token;
        if (serverUrl == null || token == null) {
            _downloadIndex++;
            _completedItems++;
            _processNextDownload();
            return;
        }
        _downloadFileSize = null;
        TrobarApi.downloadTrack(serverUrl, token, trackId, method(:_onDownloadProgress), method(:_onTrackDownloaded));
    }

    // The download's own size, as the system reports it while it arrives.
    function _onDownloadProgress(totalBytesTransferred as Lang.Number, fileSize as Lang.Number or Null) as Void {
        if (fileSize != null) {
            _downloadFileSize = fileSize;
        }
    }

    function _onTrackDownloaded(
        responseCode as Lang.Number,
        data as Lang.Dictionary or Lang.String or PersistedContent.Iterator or Null
    ) as Void {
        TrobarDiag.callback("_onTrackDownloaded " + responseCode);
        try {
            if (_cancelled) {
                return;
            }
            var downloads = _toDownload as Lang.Array;
            var entry = downloads[_downloadIndex] as Lang.Dictionary;
            var trackId = entry["track_id"] as Lang.Number;

            var contentId = _extractContentId(responseCode, data);
            if (contentId != null) {
                _addToContentMap(trackId, contentId as Lang.Object);
                var serverUrl = _serverUrl;
                var token = _token;
                if (serverUrl != null && token != null) {
                    // The size the download reported, as bytes_on_device: a
                    // transcoded track's real size, where the server could
                    // only estimate. Null (no size from the server) leaves
                    // it estimating, as before.
                    TrobarApi.ackTrack(serverUrl, token, trackId, "downloaded", _downloadFileSize,
                        method(:_onDownloadAcked));
                    return;
                }
            } else {
                var reason = responseCode != 200 ? TrobarApi.failureReason(responseCode) : "network";
                // A full watch, or a token the server no longer accepts,
                // fails every download after this one the same way: stop,
                // and say that, rather than try each in turn.
                if (reason.equals("watch_full") || reason.equals("unauthorized")) {
                    if (reason.equals("unauthorized")) {
                        _dropRevokedPairing();
                    }
                    _firstError = reason;
                    _downloadIndex = downloads.size();
                    _processNextDownload();
                    return;
                }
                if (_firstError == null) {
                    _firstError = reason;
                }
            }

            _downloadIndex++;
            _completedItems++;
            _reportProgress();
            _processNextDownload();
        } catch (e) {
            _abort(e);
        }
    }

    // makeWebRequest's declared callback union for audio downloads
    // (Dictionary/String/PersistedContent.Iterator/Null — confirmed by the
    // real compiler, the same fixed shape for every use of makeWebRequest
    // regardless of :responseType) includes PersistedContent.Iterator,
    // which is a real hint an audio download may hand back an iterator
    // over cached content rather than an object directly exposing getId()
    // — handled explicitly below so a real-device test can tell "wrong
    // extraction" apart from "wrong everything" if downloads report
    // network errors. Neither Dictionary/String/Iterator nor plain Object
    // statically has :getId (confirmed by the real compiler across
    // iterations), which is why the duck-typed fallback path casts to the
    // lexical-only _ContentHandle interface instead — `has` only works
    // against a type the checker can't already prove membership on.
    function _extractContentId(
        responseCode as Lang.Number,
        data as Lang.Dictionary or Lang.String or PersistedContent.Iterator or Null
    ) as Lang.Object or Null {
        if (responseCode != 200) {
            return null;
        }
        if (data == null) {
            return null;
        }
        if (data instanceof PersistedContent.Iterator) {
            var first = (data as PersistedContent.Iterator).next();
            if (first == null) {
                return null;
            }
            return _idFromHandle(first as Lang.Object);
        }
        return _idFromHandle(data as Lang.Object);
    }

    function _idFromHandle(obj as Lang.Object) as Lang.Object or Null {
        var handle = obj as _ContentHandle;
        if (!(handle has :getId)) {
            return null;
        }
        return handle.getId();
    }

    // A sync with no error is reported to the server, which counts every
    // device's; it completes when the answer comes back, whatever it is,
    // since a request still in flight when the system ends the sync could be
    // lost.
    function _afterCovers() as Void {
        if (_cancelled) {
            return;
        }
        try {
            if (_firstError == null && _serverUrl != null && _token != null) {
                TrobarApi.reportSyncCompleted(_serverUrl as Lang.String, _token as Lang.String,
                    method(:_onSyncReported));
                return;
            }
            _complete(_firstError);
        } catch (e) {
            _abort(e);
        }
    }

    // The report's answer, a 404 from an older server or a network error
    // included: the sync succeeded either way.
    function _onSyncReported(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void {
        TrobarDiag.callback("_onSyncReported " + responseCode);
        try {
            _complete(null);
        } catch (e) {
            _abort(e);
        }
    }

    function _onDownloadAcked(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void {
        TrobarDiag.callback("_onDownloadAcked " + responseCode);
        try {
            if (_cancelled) {
                return;
            }
            _downloadIndex++;
            _completedItems++;
            _reportProgress();
            _processNextDownload();
        } catch (e) {
            _abort(e);
        }
    }

    function _addToContentMap(trackId as Lang.Number, contentId as Lang.Object) as Void {
        TrobarContentStore.setContentId(trackId, contentId);
    }

    // The server no longer accepts this watch's token: forget it, so the
    // next sync pairs again with the code in Garmin Connect, and say so on
    // the status screen, where a pairing problem is shown first.
    function _dropRevokedPairing() as Void {
        TrobarPairing.forget();
        Storage.setValue(TrobarStorageKeys.LAST_PAIRING_STATUS, "unauthorized");
    }

    function _recordSyncOutcome(reason as Lang.String or Null) as Void {
        var now = Time.now().value();
        Storage.setValue(TrobarStorageKeys.LAST_SYNC_AT, now);
        if (reason == null) {
            Storage.setValue(TrobarStorageKeys.LAST_SYNC_OK_AT, now);
            Storage.deleteValue(TrobarStorageKeys.LAST_SYNC_STATUS);
        } else {
            Storage.setValue(TrobarStorageKeys.LAST_SYNC_STATUS, reason);
        }
    }

    // Play order. When the server names one playlist to play
    // (play_playlist), the order is that playlist's and nothing else; when
    // it names none, or one this answer doesn't carry, it is everything on
    // the watch, as follows. Every assigned playlist follows its own .m3u8
    // order (the only place ordering is explicit — the flat
    // to_download/downloaded arrays carry none), processed in the order
    // the server returned them;
    // anything left over (album/artist/track selections alongside, or
    // instead of, playlists) is appended sorted by relative_path
    // lexicographically, which already reproduces correct album order
    // because the server zero-pads track numbers and prefixes multi-disc
    // tracks as CDn-NN. Entries that failed to download (no CONTENT_MAP
    // entry) are filtered out first — a ContentIterator returning null
    // mid-list is how it signals end-of-content, so a failed track left
    // in PLAY_ORDER would stop playback early rather than being skipped.
    function _computePlayOrder() as Void {
        var entries = [] as Lang.Array;
        var downloads = _toDownload as Lang.Array;
        var downloaded = _downloaded as Lang.Array;
        for (var i = 0; i < downloads.size(); i++) {
            entries.add(downloads[i] as Lang.Object);
        }
        for (var i = 0; i < downloaded.size(); i++) {
            entries.add(downloaded[i] as Lang.Object);
        }
        entries = _filterToCachedContent(entries);
        // Every track this sync left playable, whatever the play order then
        // picks from them: the count the status screen shows.
        Storage.setValue(TrobarStorageKeys.TRACK_COUNT, entries.size());

        var order = [] as Lang.Array;
        var used = {} as Lang.Dictionary;

        var playlists = _playlists as Lang.Array;
        var chosen = _chosenPlaylist(playlists);
        if (chosen != null) {
            playlists = [chosen] as Lang.Array;
        }
        for (var p = 0; p < playlists.size(); p++) {
            var playlist = playlists[p] as Lang.Dictionary;
            // A playlist the server sent without its file text orders nothing.
            var content = playlist["content"];
            if (!(content instanceof Lang.String)) {
                continue;
            }
            var playlistOrder = _orderFromPlaylist(content as Lang.String, entries);
            for (var i = 0; i < playlistOrder.size(); i++) {
                var trackId = playlistOrder[i] as Lang.Number;
                // A track in two playlists would otherwise land in
                // PLAY_ORDER twice (one flat queue, not per-playlist) —
                // first playlist that claims it wins.
                if (used[trackId.toString()] != null) {
                    continue;
                }
                order.add(trackId as Lang.Object);
                used[trackId.toString()] = true;
            }
        }

        if (chosen != null) {
            Storage.setValue(TrobarStorageKeys.PLAY_ORDER, order as Storage.ValueType);
            return;
        }

        var remaining = [] as Lang.Array;
        for (var i = 0; i < entries.size(); i++) {
            var e = entries[i] as Lang.Dictionary;
            var trackId = e["track_id"] as Lang.Number;
            if (used[trackId.toString()] == null) {
                remaining.add(e as Lang.Object);
            }
        }
        _sortEntriesByRelativePath(remaining);
        for (var i = 0; i < remaining.size(); i++) {
            var e = remaining[i] as Lang.Dictionary;
            order.add(e["track_id"] as Lang.Object);
        }

        Storage.setValue(TrobarStorageKeys.PLAY_ORDER, order as Storage.ValueType);
    }

    // The playlist play_playlist names, by its filename, or null when it
    // names none or none of these carries that name (a playlist with no
    // track on this watch has no file, so the server sends null then too).
    function _chosenPlaylist(playlists as Lang.Array) as Lang.Dictionary or Null {
        if (_playPlaylist == null) {
            return null;
        }
        for (var p = 0; p < playlists.size(); p++) {
            var playlist = playlists[p] as Lang.Dictionary;
            var name = playlist["filename"];
            if (name instanceof Lang.String && (_playPlaylist as Lang.String).equals(name as Lang.String)) {
                return playlist;
            }
        }
        return null;
    }

    function _filterToCachedContent(entries as Lang.Array) as Lang.Array {
        var filtered = [] as Lang.Array;
        for (var i = 0; i < entries.size(); i++) {
            var e = entries[i] as Lang.Dictionary;
            var trackId = e["track_id"] as Lang.Number;
            if (TrobarContentStore.contentId(trackId) != null) {
                TrobarContentStore.rememberTrack(trackId);
                filtered.add(e as Lang.Object);
            }
        }
        return filtered;
    }

    // Simple insertion sort — entries.size() is small (a single-selection
    // v1 MVP), so Array.sort()'s Comparator ceremony isn't worth it here.
    function _sortEntriesByRelativePath(entries as Lang.Array) as Void {
        for (var i = 1; i < entries.size(); i++) {
            var current = entries[i] as Lang.Dictionary;
            var currentPath = current["relative_path"] as Lang.String;
            var j = i - 1;
            while (j >= 0 && _comparePaths(
                    (entries[j] as Lang.Dictionary)["relative_path"] as Lang.String,
                    currentPath) > 0) {
                entries[j + 1] = entries[j];
                j--;
            }
            entries[j + 1] = current;
        }
    }

    // Lang.String has no compareTo() at runtime on this device, even though
    // the type checker accepts the call at -l 3 — it fails with "Could not
    // find symbol 'compareTo'" only once the line actually executes, which
    // takes a remainder of two or more entries (an insertion sort's inner
    // loop never runs with fewer). Ordering by code point matches what the
    // server's zero-padded, CDn-prefixed names are built for.
    function _comparePaths(a as Lang.String, b as Lang.String) as Lang.Number {
        var ac = a.toCharArray();
        var bc = b.toCharArray();
        var shortest = ac.size() < bc.size() ? ac.size() : bc.size();
        for (var i = 0; i < shortest; i++) {
            var av = (ac[i] as Lang.Char).toNumber();
            var bv = (bc[i] as Lang.Char).toNumber();
            if (av != bv) {
                return av - bv;
            }
        }
        return ac.size() - bc.size();
    }

    function _orderFromPlaylist(content as Lang.String, entries as Lang.Array) as Lang.Array {
        var pathToTrackId = {} as Lang.Dictionary;
        for (var i = 0; i < entries.size(); i++) {
            var e = entries[i] as Lang.Dictionary;
            pathToTrackId[e["relative_path"] as Lang.String] = e["track_id"];
        }

        var order = [] as Lang.Array;
        var lines = _splitLines(content);
        for (var i = 0; i < lines.size(); i++) {
            var line = _stripCR(lines[i] as Lang.String);
            if (line.length() == 0 || _startsWithHash(line)) {
                continue;
            }
            var trackId = pathToTrackId[line];
            if (trackId != null) {
                order.add(trackId as Lang.Object);
            }
        }
        return order;
    }

    function _startsWithHash(line as Lang.String) as Lang.Boolean {
        var first = line.substring(0, 1);
        return first != null && (first as Lang.String).equals("#");
    }

    // Lang.String has no split() — walk it manually via find()/substring().
    function _splitLines(content as Lang.String) as Lang.Array {
        var lines = [] as Lang.Array;
        var remaining = content;
        var idx = remaining.find("\n");
        while (idx != null) {
            lines.add(remaining.substring(0, idx) as Lang.String);
            remaining = remaining.substring((idx as Lang.Number) + 1, remaining.length()) as Lang.String;
            idx = remaining.find("\n");
        }
        if (remaining.length() > 0) {
            lines.add(remaining);
        }
        return lines;
    }

    function _stripCR(line as Lang.String) as Lang.String {
        var len = line.length();
        if (len > 0) {
            var last = line.substring(len - 1, len);
            if (last != null && (last as Lang.String).equals("\r")) {
                return line.substring(0, len - 1) as Lang.String;
            }
        }
        return line;
    }
}
