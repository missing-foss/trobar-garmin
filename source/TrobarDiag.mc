// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Communications;
using Toybox.Media;
using Toybox.Application;
using Toybox.System;
using Toybox.Lang;

// Every sync progress and completion call the app makes to the system goes
// through here, so that the log shows, next to what the sync screen did, what
// was called and when.
//
// Each call is written with System.println, which a watch keeps in the app's
// log file (GARMIN/APPS/LOGS/<the app's .PRG name>.TXT) once that file
// exists; without the file nothing is kept. Times are milliseconds since the
// sync started.
//
// The interface: the newer Communications.SyncDelegate,
// unless this watch's build sets useMediaSyncDelegate (resources/sync.xml,
// overridden in resources-<device>/) and the watch still has the older
// Media.SyncDelegate and Media's notify calls.
module TrobarDiag {

    var _startedAt as Lang.Number = 0;

    // The calls made since the last start(), as "progress N" and
    // "complete ..." strings, oldest first: what the tests read.
    var calls as Lang.Array<Lang.String> = [] as Lang.Array<Lang.String>;

    // The decision, made once: null until then.
    var _useMedia as Lang.Boolean or Null = null;

    // Whether this watch has the older Media sync calls at all.
    function mediaDelegateAvailable() as Lang.Boolean {
        return (Media has :SyncDelegate) && (Media has :notifySyncProgress)
            && (Media has :notifySyncComplete);
    }

    // Whether this watch's build asks for the older interface.
    function mediaDelegateWanted() as Lang.Boolean {
        // A JSON boolean; the API's declared types don't list one, so it is
        // narrowed before use.
        var value = Application.loadResource(Rez.JsonData.useMediaSyncDelegate) as Lang.Object or Null;
        return (value instanceof Lang.Boolean) && (value as Lang.Boolean);
    }

    // The older interface only where the build asks for it and the watch
    // still has it.
    function chooseMedia(wanted as Lang.Boolean, available as Lang.Boolean) as Lang.Boolean {
        return wanted && available;
    }

    function useMedia() as Lang.Boolean {
        if (_useMedia == null) {
            _useMedia = chooseMedia(mediaDelegateWanted(), mediaDelegateAvailable());
        }
        return _useMedia as Lang.Boolean;
    }

    function start() as Void {
        _startedAt = System.getTimer();
        calls = [] as Lang.Array<Lang.String>;
        log("sync started, " + (useMedia() ? "Media" : "Communications") + " interface");
    }

    // The last lines logged, oldest first, for the tests (capped).
    var logged as Lang.Array<Lang.String> = [] as Lang.Array<Lang.String>;

    function log(what as Lang.String) as Void {
        logged.add(what);
        if (logged.size() > 40) {
            logged = logged.slice(-40, null) as Lang.Array<Lang.String>;
        }
        System.println("trobar-diag " + (System.getTimer() - _startedAt) + "ms " + what);
    }

    function progress(pct as Lang.Number) as Void {
        calls.add("progress " + pct);
        log("notifySyncProgress(" + pct + ")");
        if (useMedia()) {
            Media.notifySyncProgress(pct);
        } else {
            Communications.notifySyncProgress(pct);
        }
    }

    function complete(message as Lang.String or Null) as Void {
        calls.add("complete " + (message == null ? "ok" : message));
        log("notifySyncComplete(" + (message == null ? "null" : message) + ")");
        if (useMedia()) {
            Media.notifySyncComplete(message);
        } else {
            Communications.notifySyncComplete(message);
        }
    }

    // Called at the top of each web-request callback; `name` goes in the log.
    function callback(name as Lang.String) as Void {
        log("callback " + name);
    }
}
