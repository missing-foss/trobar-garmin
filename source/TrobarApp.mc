// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Application;
using Toybox.Application.Storage;
using Toybox.Lang;

// An Audio Content Provider app: the watch's native Music player owns
// playback UI (play/pause/skip, volume, headphones) — this app only ever
// supplies content (TrobarContentDelegate), a sync source
// (TrobarSyncDelegate), and the two config screens Connect IQ requires
// for this app type, repurposed as pairing/status screens.
class TrobarApp extends Application.AudioContentProviderApp {

    function initialize() {
        AudioContentProviderApp.initialize();
    }

    function getContentDelegate(args) {
        return new TrobarContentDelegate();
    }

    function onStart(state as Lang.Dictionary or Null) as Void {
        // The 0.5.0 beta's leftover "Sync now" mark would replay a sync each
        // time the app opens (trobar-garmin#24): it goes, whoever finds it.
        Storage.deleteValue(TrobarStorageKeys.LEGACY_MANUAL_SYNC_REQUESTED);
        // The 0.5.3 diagnostic beta's saved cover address, no longer read.
        Storage.deleteValue("coverProbe");
    }

    // Unchecked: SDK 9 declares this as returning a
    // Communications.SyncDelegate, and the older Media.SyncDelegate is not
    // one, though the watches that have it accept it here (it is what the
    // API returned before Communications.SyncDelegate existed).
    (:typecheck(false))
    function getSyncDelegate() {
        // Where this watch's build asks for it (TrobarDiag), the same sync
        // goes through the older Media.SyncDelegate.
        if (TrobarDiag.useMedia()) {
            return new TrobarMediaSyncDelegate(new TrobarSyncDelegate());
        }
        return new TrobarSyncDelegate();
    }

    function getPlaybackConfigurationView() {
        return [new TrobarPlaybackConfigView(), new TrobarPlaybackConfigDelegate()];
    }

    function getSyncConfigurationView() {
        return [new TrobarSyncConfigView(), new TrobarSyncConfigDelegate()];
    }
}
