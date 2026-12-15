// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.WatchUi;
using Toybox.Graphics;
using Toybox.Application;
using Toybox.Lang;

// The mandatory playback-configuration screen for an AudioContentProviderApp
// — per Garmin's own guide, "the main view when launched by the media
// player" (confirmed on a real fenix5plus: tapping the Trobar source from
// the Music app's source list lands here). Nothing per-track to configure
// in v1 (a single flat play order, no playlist/track picker to build), so
// Select just starts playback directly — see TrobarPlaybackConfigDelegate.
class TrobarPlaybackConfigView extends WatchUi.View {

    function initialize() {
        View.initialize();
    }

    function onUpdate(dc) {
        // The hint is one or the other, never both: "Press Select to play"
        // is more actionable once there's something to play; otherwise the
        // permanent web-UI pointer. TrobarScreen lays out and wraps the
        // lines.
        var hint = TrobarStatus.canPlay()
            ? WatchUi.loadResource(Rez.Strings.hintPressSelectToPlay) as Lang.String
            : TrobarStatus.syncPointerText();
        TrobarScreen.draw(dc, TrobarStatus.text(), hint, "");
    }
}
