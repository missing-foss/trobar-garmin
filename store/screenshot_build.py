#!/usr/bin/env python3

# SPDX-FileCopyrightText: 2026 missing-foss
#
# SPDX-License-Identifier: GPL-3.0-or-later

"""Turns a scratch copy of this repository into a build that opens straight
on one of the status screens, for the Store's screen images.

Launched normally, an audio content provider app opens the watch's own media
player, and its screens are reached through the Music app's menus. A
screenshot build is a watch-app instead, whose initial view is the screen
wanted, with the stored state that screen reads. Everything it draws is the
app's own code; only the way in differs. Never commit a tree this has run on.

Usage: store/screenshot_build.py SCRATCH_COPY SCREEN
SCREEN is one of: """

import re
import sys
from pathlib import Path

PAIRED = (
    '        Application.Storage.setValue(TrobarStorageKeys.DEVICE_TOKEN, "screenshot");\n'
    "        Application.Storage.setValue(TrobarStorageKeys.DEVICE_ID, 1);\n"
    # What a pairing stores today: the server's copy of the name the app sends.
    '        Application.Storage.setValue(TrobarStorageKeys.DEVICE_NAME, "fenix5plus");\n'
)
SYNCED = "        Application.Storage.setValue(TrobarStorageKeys.PLAY_ORDER, [1, 2, 3]);\n"
PLAYBACK = "        return [new TrobarPlaybackConfigView(), new TrobarPlaybackConfigDelegate()];\n"
SYNC = "        return [new TrobarSyncConfigView(), new TrobarSyncConfigDelegate()];\n"
MENU = (
    "        var label = WatchUi.loadResource(Rez.Strings.menuForgetPairing) as Lang.String;\n"
    "        var menu = new WatchUi.Menu2({ :title => label });\n"
    "        menu.addItem(new WatchUi.MenuItem(label, null, :forgetPairing, {}));\n"
    "        return [menu, new TrobarConfigMenuDelegate()];\n"
)
SCREENS = {
    "01-status-unpaired": PLAYBACK,
    "02-status-paired-synced": PAIRED + SYNCED + PLAYBACK,
    "03-menu-forget-pairing": PAIRED + MENU,
    "04-sync-config": PAIRED + SYNC,
    "05-playback-config": PAIRED + PLAYBACK,
}
__doc__ += ", ".join(SCREENS) + "."


def main() -> int:
    if len(sys.argv) != 3 or sys.argv[2] not in SCREENS:
        print(__doc__, file=sys.stderr)
        return 2
    root = Path(sys.argv[1])
    if (root / ".git").exists():
        print("refusing: run this on a scratch copy, not a git checkout", file=sys.stderr)
        return 2

    manifest = root / "manifest.xml"
    text = manifest.read_text(encoding="utf-8")
    if text.count('type="audio-content-provider-app"') != 1:
        raise SystemExit("manifest.xml: expected one audio-content-provider-app type")
    manifest.write_text(text.replace('type="audio-content-provider-app"', 'type="watch-app"'), encoding="utf-8")

    app = root / "source" / "TrobarApp.mc"
    text = app.read_text(encoding="utf-8")
    for old, new in (("Application.AudioContentProviderApp {", "Application.AppBase {"),
                     ("AudioContentProviderApp.initialize();", "AppBase.initialize();")):
        if text.count(old) != 1:
            raise SystemExit(f"TrobarApp.mc: expected one {old!r}")
        text = text.replace(old, new)
    view = ("    function getInitialView() {\n"
            "        Application.Storage.clearValues();\n"
            + SCREENS[sys.argv[2]] + "    }\n\n")
    text, n = re.subn(r"(\n    function getSyncConfigurationView\(\))", "\n" + view.rstrip("\n") + r"\n\1", text)
    if n != 1:
        raise SystemExit("TrobarApp.mc: expected one getSyncConfigurationView")
    text = text.replace("using Toybox.Application;",
                        "using Toybox.Application;\nusing Toybox.WatchUi;\nusing Toybox.Lang;", 1)
    app.write_text(text, encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
