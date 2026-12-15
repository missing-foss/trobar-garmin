// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.WatchUi;
using Toybox.Graphics;
using Toybox.Application;
using Toybox.Lang;

// The mandatory sync-configuration screen for an AudioContentProviderApp —
// repurposed as the pairing/last-sync status screen, since this app has no
// traditional now-playing screen to surface status/errors in otherwise.
class TrobarSyncConfigView extends WatchUi.View {

    function initialize() {
        View.initialize();
    }

    function onUpdate(dc) {
        // Permanent web-UI pointer instead of asserting a sync outcome;
        // empty until paired. TrobarScreen lays out and wraps the lines.
        // The status only (trobar-garmin#24: no Sync now): pairing, the last
        // good sync, and the tracks it left, each in its own block.
        TrobarScreen.draw(dc, TrobarStatus.text(), TrobarStatus.syncPointerText(), TrobarStatus.trackCountText());
    }
}
