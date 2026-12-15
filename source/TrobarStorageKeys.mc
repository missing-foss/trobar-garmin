// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later

// Centralizes Application.Storage key names so they're only ever spelled
// once. DEVICE_*/LAST_PAIRING_STATUS land with pairing;
// CONTENT_MAP/PLAY_ORDER/LAST_SYNC_* with the sync engine. Pairing and
// sync failures are deliberately kept on separate keys — TrobarStatus
// picks a different prefix for each, and conflating them once mislabeled
// a real sync failure as a pairing problem.
module TrobarStorageKeys {
    const DEVICE_TOKEN = "deviceToken";
    const DEVICE_ID = "deviceId";
    const DEVICE_NAME = "deviceName";
    const LAST_PAIRING_STATUS = "lastPairingStatus";
    // The old single-map content store: only TrobarContentStore reads it,
    // to move it to one key per track.
    const CONTENT_MAP = "contentMap";
    const PLAY_ORDER = "playOrder";
    const LAST_SYNC_STATUS = "lastSyncStatus";
    const LAST_SYNC_AT = "lastSyncAt";
    // When a sync last finished with no error (Time.now().value()), and how
    // many tracks it left playable on the watch: what the status screen
    // shows, and what isSyncNeeded() measures the minimum gap from.
    const LAST_SYNC_OK_AT = "lastSyncOkAt";
    const TRACK_COUNT = "trackCount";
    // Left by the 0.5.0 beta's "Sync now", which is gone (trobar-garmin#24):
    // a mark still set from it would replay a sync each time the app opens,
    // so the app deletes it when it starts. Nothing sets it any more.
    const LEGACY_MANUAL_SYNC_REQUESTED = "manualSyncRequested";
    const PENDING_PLAYS = "pendingPlays";
    const PENDING_PLAYS_OWNER = "pendingPlaysOwner";
}
