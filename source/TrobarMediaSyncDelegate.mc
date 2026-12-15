// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Media;
using Toybox.Lang;

// The 0% sync screen test (trobar-garmin#23), variant 1: the same sync as
// TrobarSyncDelegate, registered through the older Media.SyncDelegate,
// which a known bug report says the fenix 5 Plus generation needs for its
// progress screen to move. Every call goes to the one TrobarSyncDelegate;
// TrobarDiag sends progress and completion through Media to match.
class TrobarMediaSyncDelegate extends Media.SyncDelegate {

    var _sync as TrobarSyncDelegate;

    function initialize(sync as TrobarSyncDelegate) {
        Media.SyncDelegate.initialize();
        _sync = sync;
    }

    function isSyncNeeded() as Lang.Boolean {
        return _sync.isSyncNeeded();
    }

    function onStartSync() as Void {
        _sync.onStartSync();
    }

    function onStopSync() as Void {
        _sync.onStopSync();
    }
}
