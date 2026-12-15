// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Test;
using Toybox.Lang;
using Toybox.Media;

// Which sync interface a watch gets, and what a sync reports through it.
// TrobarDiag.calls holds what reached the system since TrobarDiag.start().

(:test)
function testASyncStartsAtZero(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var d = new TrobarSyncDelegate();
    // Not configured: the sync ends inside onStartSync, after its report.
    d.onStartSync();
    Test.assertEqual(TrobarDiag.calls[0] as Lang.Object, "progress 0");
    Test.assert(d._finished);
    return true;
}

// A sync with nothing to do reports 100% before it completes.
(:test)
function testAnEmptySyncReportsAHundred(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TrobarDiag.start();
    var d = new TrobarSyncDelegate();
    d._totalItems = 0;
    d._reportProgress();
    Test.assertEqual(TrobarDiag.calls[0] as Lang.Object, "progress 100");
    return true;
}

// The older interface only where the build asks for it AND the watch has it.
(:test)
function testTheOlderInterfaceNeedsTheFlagAndTheCalls(logger as Test.Logger) as Lang.Boolean {
    Test.assert(TrobarDiag.chooseMedia(true, true));
    Test.assert(!TrobarDiag.chooseMedia(true, false));
    Test.assert(!TrobarDiag.chooseMedia(false, true));
    Test.assert(!TrobarDiag.chooseMedia(false, false));
    return true;
}

// The fenix 5 Plus build sets the flag (resources-fenix5plus/sync.xml), and
// that watch has the older calls, so it gets the older interface.
(:test, :fenix5plusOnly)
function testTheFenix5PlusBuildAsksForTheOlderInterface(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Test.assert(TrobarDiag.mediaDelegateWanted());
    Test.assert(TrobarDiag.mediaDelegateAvailable());
    Test.assert(TrobarDiag.useMedia());
    return true;
}

// Every other build leaves the flag unset, so it gets the newer interface,
// whatever calls the watch still has.
(:test, :notFenix5plus, :typecheck(false))
function testOtherBuildsUseTheNewerInterface(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TrobarDiag._useMedia = null; // another test sets the cached answer
    Test.assert(!TrobarDiag.mediaDelegateWanted());
    Test.assert(!TrobarDiag.useMedia());
    return true;
}

// The app registers what the decision says.
(:test, :typecheck(false))
function testTheAppRegistersTheChosenDelegate(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var app = new TrobarApp();
    TrobarDiag._useMedia = true;
    Test.assert(app.getSyncDelegate() instanceof TrobarMediaSyncDelegate);
    TrobarDiag._useMedia = false;
    Test.assert(app.getSyncDelegate() instanceof TrobarSyncDelegate);
    Test.assert(!(app.getSyncDelegate() instanceof TrobarMediaSyncDelegate));
    TestSupport.resetStorage();
    return true;
}

// The Media wrapper is the same sync: its calls reach the one delegate.
(:test)
function testTheMediaWrapperForwardsToTheSync(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    if (!TrobarDiag.mediaDelegateAvailable()) {
        return true;  // nothing to wrap on this device
    }
    var sync = new TrobarSyncDelegate();
    var wrapper = new TrobarMediaSyncDelegate(sync);
    Test.assertEqual(wrapper.isSyncNeeded() as Lang.Object, sync.isSyncNeeded() as Lang.Object);
    wrapper.onStartSync();
    Test.assert(sync._finished);  // not configured: ends inside the sync it forwarded to
    return true;
}

// The value of a progress report, and the completion's message, are what
// the log and the tests see.
(:test)
function testCallsRecordValuesAndMessages(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TrobarDiag.start();
    var d = new TrobarSyncDelegate();
    d._totalItems = 4;
    d._completedItems = 1;
    d._reportProgress();
    d._complete(null);
    Test.assertEqual(TrobarDiag.calls[0] as Lang.Object, "progress 25");
    Test.assertEqual(TrobarDiag.calls[1] as Lang.Object, "complete ok");
    return true;
}
