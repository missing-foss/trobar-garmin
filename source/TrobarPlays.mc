// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Application.Properties;
using Toybox.Application.Storage;
using Toybox.Lang;
using Toybox.Media;
using Toybox.System;

// Finished songs, kept here until the next sync can report them: the watch
// is offline most of the time, and it only reaches the network during a sync.
// A list of [track id, Unix seconds], oldest first, capped so it can't fill
// Storage or outgrow the memory a request has to fit in on a watch. Past the
// cap the oldest go.
//
// Whether any of this is kept is the person's choice, on the server: with it
// off the server says so, and what was sent is dropped here all the same.
//
// A track id only means something on one server, and a play belongs to one
// person, so the queue is tied to the device id and server URL it was kept
// under. Paired to anything else, it is dropped, never sent. Re-pairing the
// same device on the same server keeps it.
module TrobarPlays {

    const MAX = 200;

    function pending() as Lang.Array {
        var raw = Storage.getValue(TrobarStorageKeys.PENDING_PLAYS);
        return raw instanceof Lang.Array ? (raw as Lang.Array) : ([] as Lang.Array);
    }

    // Who a play now would belong to, or null while unpaired.
    function owner() as Lang.String or Null {
        var deviceId = Storage.getValue(TrobarStorageKeys.DEVICE_ID);
        var url = TrobarApi.normalizeServerUrl(Properties.getValue("serverUrl"));
        if (deviceId == null || url == null) {
            return null;
        }
        return deviceId.toString() + "@" + (url as Lang.String);
    }

    function _isOurs(current as Lang.String or Null) as Lang.Boolean {
        var kept = Storage.getValue(TrobarStorageKeys.PENDING_PLAYS_OWNER);
        return current != null && kept instanceof Lang.String && (kept as Lang.String).equals(current);
    }

    // What this pairing may report. A queue kept under another is dropped.
    function reportable() as Lang.Array {
        if (_isOurs(owner())) {
            return pending();
        }
        clear();
        return [] as Lang.Array;
    }

    function clear() as Void {
        Storage.deleteValue(TrobarStorageKeys.PENDING_PLAYS);
        Storage.deleteValue(TrobarStorageKeys.PENDING_PLAYS_OWNER);
    }

    function add(trackId as Lang.Number, playedAt as Lang.Number) as Void {
        var current = owner();
        if (current == null) {
            return;  // unpaired: this play belongs to nobody the server knows
        }
        if (!_isOurs(current)) {
            clear();
            Storage.setValue(TrobarStorageKeys.PENDING_PLAYS_OWNER, current);
        }
        var plays = pending();
        plays.add([trackId, playedAt] as Lang.Object);
        if (plays.size() > MAX) {
            plays = plays.slice(plays.size() - MAX, null);
        }
        Storage.setValue(TrobarStorageKeys.PENDING_PLAYS, plays as Storage.ValueType);
    }

    // A song the player finished. A skipped one isn't a play, and a song
    // Trobar can't name is left out. Runs inside the player, so it never
    // throws: losing a play is better than disturbing playback.
    function onSong(contentRefId as Lang.Object or Null, songEvent as Lang.Number, now as Lang.Number) as Void {
        if (songEvent != Media.SONG_EVENT_COMPLETE || contentRefId == null) {
            return;
        }
        try {
            var trackId = TrobarContentStore.trackId(contentRefId as Lang.Object);
            if (trackId != null) {
                add(trackId as Lang.Number, now);
            }
        } catch (e) {
            System.println("TrobarPlays.onSong " + e.getErrorMessage());
        }
    }

    // Removes the first `count`, the ones just reported: a song finished
    // during the request stays.
    function dropFirst(count as Lang.Number) as Void {
        var plays = pending();
        if (count >= plays.size()) {
            clear();
        } else {
            Storage.setValue(TrobarStorageKeys.PENDING_PLAYS,
                plays.slice(count, null) as Storage.ValueType);
        }
    }

    // Whether an answer settles the plays sent: taken, or refused for what
    // they are, which sending again won't change. A network failure (a
    // negative code), a revoked token and an older server keep them for later.
    function isSettled(responseCode as Lang.Number) as Lang.Boolean {
        return (responseCode >= 200 && responseCode < 300) || responseCode == 400 || responseCode == 413;
    }
}
