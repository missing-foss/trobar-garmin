// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Application.Storage;
using Toybox.WatchUi;
using Toybox.Lang;
using Toybox.Time.Gregorian;
using Toybox.Time;

// Shared status text for the two mandatory AudioContentProviderApp config
// screens (TrobarSyncConfigView, TrobarPlaybackConfigView) — nothing
// per-track to configure in v1, so both show the same pairing/last-sync
// status rather than inventing a second thing to maintain.
//
// Pairing failures (LAST_PAIRING_STATUS) and sync failures (LAST_SYNC_STATUS)
// are kept on separate keys and given separate prefixes — conflating them
// once meant a real sync failure ("Network error" mid-sync) would render
// as "Pairing failed: Network error", sending the user to needlessly
// re-check a perfectly valid enrollment code (trobar-garmin#12). A pairing
// failure is checked first since it's the more actionable of the two —
// nothing can sync until it's resolved.
module TrobarStatus {

    function text() as Lang.String {
        var pairingReason = Storage.getValue(TrobarStorageKeys.LAST_PAIRING_STATUS) as Lang.String or Null;
        if (pairingReason != null) {
            var prefix = WatchUi.loadResource(Rez.Strings.statusPairingFailedFmt) as Lang.String;
            return prefix + " " + reasonText(pairingReason);
        }

        if (!TrobarPairing.isPaired()) {
            return WatchUi.loadResource(Rez.Strings.statusNotConfigured) as Lang.String;
        }

        var name = Storage.getValue(TrobarStorageKeys.DEVICE_NAME) as Lang.String;
        var prefix = WatchUi.loadResource(Rez.Strings.statusPairedFmt) as Lang.String;
        return prefix + " " + name;
    }

    // trobar-garmin#25: the watch's own native sync-progress screen is a
    // confirmed liar (trobar-garmin#20 — can stay stuck at 0% even after a
    // genuinely successful sync), so LAST_SYNC_STATUS is no longer surfaced
    // here as something the watch asserts confidently, even though our own
    // recording of it (TrobarSyncDelegate) is accurate. It's still written
    // to Storage for possible future debug use — just not read here.
    // Returns "" (not paired yet, nothing sync-related to say) so callers
    // can skip drawing this line entirely rather than show it empty.
    function syncPointerText() as Lang.String {
        if (!TrobarPairing.isPaired()) {
            return "";
        }
        return syncText(Time.now().value());
    }

    // When a sync last finished with no error (trobar-garmin#24). Today's
    // shows the time only, an earlier one the date too. The track count is a
    // block of its own (trackCountText), so a date that wraps can't push it
    // off the screen. `now` is a parameter so a test can fix it.
    function syncText(now as Lang.Number) as Lang.String {
        var lastOk = Storage.getValue(TrobarStorageKeys.LAST_SYNC_OK_AT);
        if (!(lastOk instanceof Lang.Number)) {
            return WatchUi.loadResource(Rez.Strings.statusNotSyncedYet) as Lang.String;
        }
        var at = Gregorian.info(new Time.Moment(lastOk as Lang.Number), Time.FORMAT_MEDIUM);
        var today = Gregorian.info(new Time.Moment(now), Time.FORMAT_MEDIUM);
        var when = at.hour.format("%02d") + ":" + at.min.format("%02d");
        if (at.day != today.day || !at.month.equals(today.month) || at.year != today.year) {
            when = at.day.toString() + " " + at.month + " " + when;
        }
        return Lang.format(WatchUi.loadResource(Rez.Strings.statusSyncedFmt) as Lang.String, [when]);
    }

    // How many tracks the last good sync left playable, or "" when none is
    // recorded (not paired, or not synced yet).
    function trackCountText() as Lang.String {
        if (!TrobarPairing.isPaired()) {
            return "";
        }
        var count = Storage.getValue(TrobarStorageKeys.TRACK_COUNT);
        if (!(count instanceof Lang.Number)) {
            return "";
        }
        var fmt = (count as Lang.Number) == 1 ? Rez.Strings.statusOneTrack : Rez.Strings.statusTracksFmt;
        return Lang.format(WatchUi.loadResource(fmt) as Lang.String, [count]);
    }

    // Review feedback (trobar-garmin#21): this asks "is there anything to
    // play", not "did everything go well" — onSelect() calls
    // Media.startPlayback() unconditionally regardless of pairing/sync
    // status, so a status-based predicate could disagree with it both
    // ways. A sync failure with content already cached (the offline case
    // this app exists for) would hide the hint even though Select still
    // works; conversely, paired + synced + nothing assigned would show it
    // even though PLAY_ORDER is empty and playback has nothing to do.
    // PLAY_ORDER non-empty is the actual, honest condition.
    function canPlay() as Lang.Boolean {
        var order = Storage.getValue(TrobarStorageKeys.PLAY_ORDER);
        return order instanceof Lang.Array && (order as Lang.Array).size() > 0;
    }

    // Public so TrobarSyncDelegate can reuse the same localized mapping for
    // notifySyncComplete()'s error message.
    function reasonText(reason as Lang.String) as Lang.String {
        if (reason.equals("invalid_code")) {
            return WatchUi.loadResource(Rez.Strings.errInvalidCode) as Lang.String;
        }
        if (reason.equals("network")) {
            return WatchUi.loadResource(Rez.Strings.errNetwork) as Lang.String;
        }
        if (reason.equals("sync_error")) {
            return WatchUi.loadResource(Rez.Strings.errSync) as Lang.String;
        }
        if (reason.equals("unauthorized")) {
            return WatchUi.loadResource(Rez.Strings.errUnauthorized) as Lang.String;
        }
        if (reason.equals("watch_full")) {
            return WatchUi.loadResource(Rez.Strings.errWatchFull) as Lang.String;
        }
        if (reason.equals("needs_https")) {
            return WatchUi.loadResource(Rez.Strings.errNeedsHttps) as Lang.String;
        }
        if (reason.equals("too_large")) {
            return WatchUi.loadResource(Rez.Strings.errTooLarge) as Lang.String;
        }
        if (reason.equals("needs_mp3")) {
            return WatchUi.loadResource(Rez.Strings.errNeedsMp3) as Lang.String;
        }
        return WatchUi.loadResource(Rez.Strings.errNotConfigured) as Lang.String;
    }
}
