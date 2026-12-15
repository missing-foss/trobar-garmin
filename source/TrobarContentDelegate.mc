// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Media;
using Toybox.System;
using Toybox.Time;

// Handles playback events from the native Music player: a finished song is
// kept for the next sync to report (TrobarPlays), and a song that starts gets
// its album's cover (TrobarCovers).
class TrobarContentDelegate extends Media.ContentDelegate {

    function initialize() {
        ContentDelegate.initialize();
    }

    function getContentIterator() {
        return new TrobarContentIterator();
    }

    function resetContentIterator() {
        return new TrobarContentIterator();
    }

    function onSong(contentRefId, songEvent, playbackPosition) {
        TrobarPlays.onSong(contentRefId, songEvent, Time.now().value());
        // The player shows only the cover the app sets (trobar-garmin#54).
        if (songEvent == Media.SONG_EVENT_START && contentRefId != null) {
            try {
                TrobarCovers.show(TrobarContentStore.trackId(contentRefId));
            } catch (e) {
                System.println("trobar: cover not shown: " + e.getErrorMessage());
            }
        }
    }
}
