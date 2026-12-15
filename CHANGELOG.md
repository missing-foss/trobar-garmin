<!--
SPDX-FileCopyrightText: 2026 missing-foss

SPDX-License-Identifier: GPL-3.0-or-later
-->

# Changelog

What changed for someone using Trobar on a Garmin watch, by version, in the
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) shape. A release's date
is its tag's. Versions before 0.3.0 are in the git log.

## [Unreleased]

## [0.5.5]

### Added

- A finished sync is reported to the server's count.
- A setting for the minimum time between syncs (6 hours by default), to spare
  the battery. It applies to every sync, the one Garmin offers after Trobar's
  status screen included: one within that time ends at once with "Music sync
  completed". For every sync you start to run, set it to "None: every chance".
- Songs you finish on the watch are reported at the next sync, needing Trobar
  server with plays. The server keeps them only if you turned that on. The watch
  holds up to 200 until then, and the oldest go past that.
- Released for the fēnix 5 Plus only. The app also builds for the Forerunner
  245 Music, fenix 7, Venu 3 and fenix 8 47 mm, with its tests run on each in
  the simulator, but none of those is supported until it is reported working
  on the watch.

### Changed

- The watch plays the one playlist the server names, or everything.
- Sync failures say what happened: revoked pairing, full watch, https or MP3.
- Status screens wrap each line to the round display.
- The status screen says when a sync last succeeded and how many tracks are on
  the watch, each on its own line, instead of pointing to the web UI. It only
  shows the status: syncing stays with the watch, which offers it when you
  leave the screen.
- A large library no longer runs into a limit on how many tracks the watch
  can keep a record of. Music already on the watch stays playable after the
  update, before the first sync.
- The Occitan rosette replaces the bard on the launcher icon.
- Support links go to Ko-fi, with a line saying what the money pays for.

### Fixed

- On a fēnix 5 Plus, Garmin's sync screen moves past 0% and says the sync
  completed: the watch is given the older sync interface it needs.
- A sync that hits an unexpected error ends with "Sync error" instead of
  leaving Garmin's sync screen waiting.
- The server's count of the space Trobar's music takes on the watch uses each
  track's size as it arrived when the watch reports one, instead of an
  estimate for a converted track.

## [0.3.0]

This release has a new application ID, so it installs alongside an existing
Trobar rather than over it, and nothing is migrated. Nothing is playable until
the first sync has run.

### Fixed

- Playback for almost every selection: syncing anything not covered by a playlist
  crashed mid-sync once two or more tracks were involved.
- Server URLs with a trailing slash work.

### Changed

- The server URL setting is a URL field in Garmin Connect Mobile.
- Real artwork for the in-app launcher icon.
- The app name is defined for French.
