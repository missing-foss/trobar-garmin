<!--
SPDX-FileCopyrightText: 2026 missing-foss

SPDX-License-Identifier: GPL-3.0-or-later
-->

# Store images

`troubadour/` holds the icon and the listing image. The Connect IQ Store form
also wants **screen images** of the app: PNG, JPG or GIF, each under 150 KB.
At least one is required. They are captures of the real app in the Connect IQ
simulator on `fenix5plus`, at the display's native 240 × 240.

| File | Screen |
|---|---|
| `screen-01-status-unpaired.png` | the status screen before pairing |
| `screen-02-status-paired-synced.png` | paired, with something synced to play |
| `screen-03-menu-forget-pairing.png` | the menu with *Forget pairing* |
| `screen-04-sync-config.png` | the sync screen, paired |
| `screen-05-playback-config.png` | the playback screen, paired, before the first sync (it draws the same as 04) |

## Redoing them after a UI change

The simulator needs the fenix 5 plus **device fonts** as well as the device
itself (the SDK Manager downloads them with the device). Without them it
crashes as soon as the app draws.

Launched normally, this app opens the watch's own media player, and its screens
are reached through the Music app's menus. So each image comes from a
**screenshot build**, which opens straight on one screen with the stored state
that screen reads. Everything on screen is drawn by the app's own code.

1. Copy the source at the commit to capture into a scratch directory, outside
   any git checkout: `git archive HEAD | tar -x -C SCRATCH`.
2. Turn the copy into the build for one screen. This changes the manifest type
   to `watch-app` and adds a `getInitialView()`:
   `store/screenshot_build.py SCRATCH 01-status-unpaired` (or `02-…` to `05-…`).
3. Build it. The type checks are written for the real app type, so use level 0:
   `monkeyc -f SCRATCH/monkey.jungle -d fenix5plus -o shot.prg -y developer-key.der -w -l 0`.
4. Run `shot.prg` in the simulator on `fenix5plus`, and capture the
   240 × 240 display. Outside the round display, make the corners black; the
   app's frame buffer is black there.
5. Save it as `screen-NN-<what>.png`, and record the commit it came from.

Never commit a scratch copy, and never upload a screenshot build: it isn't the
app. Only the images go to the Store.
