// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Test;
using Toybox.Lang;
using Toybox.Application.Storage;

// TrobarContentStore: one key per track, and the one-time move off the old
// CONTENT_MAP a watch from an earlier release still holds.

(:test)
function testAWatchWithTheOldMapStillPlaysBeforeItsFirstSync(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([1, 2] as Lang.Array);

    // What the content iterator and the play-order filter ask.
    Test.assertEqual(TrobarContentStore.contentId(1) as Lang.Object, 1001);
    Test.assertEqual(TrobarContentStore.contentId(2) as Lang.Object, 1002);
    Test.assert(TrobarContentStore.contentId(3) == null);
    return true;
}

(:test)
function testTheMoveCopiesEveryEntryThenDeletesTheMap(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([1, 2, 3] as Lang.Array);

    Test.assert(TrobarContentStore.migrateLegacyMap());

    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) == null);
    Test.assertEqual(Storage.getValue("c1") as Lang.Object, 1001);
    Test.assertEqual(Storage.getValue("c2") as Lang.Object, 1002);
    Test.assertEqual(Storage.getValue("c3") as Lang.Object, 1003);
    return true;
}

(:test)
function testAnInterruptedMoveFinishesOnTheNextSync(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([1, 2, 3] as Lang.Array);
    // What an interruption part-way through the copy leaves: some keys
    // written, the map still there.
    Storage.setValue("c1", 1001);

    Test.assert(TrobarContentStore.migrateLegacyMap());

    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) == null);
    Test.assertEqual(TrobarContentStore.contentId(2) as Lang.Object, 1002);
    Test.assertEqual(TrobarContentStore.contentId(3) as Lang.Object, 1003);
    return true;
}

(:test)
function testAStaleCopyIsOverwrittenByTheMap(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([1] as Lang.Array);
    Storage.setValue("c1", 7);

    Test.assert(TrobarContentStore.migrateLegacyMap());

    Test.assertEqual(TrobarContentStore.contentId(1) as Lang.Object, 1001);
    return true;
}

(:test)
function testTheMoveIsANoOpWithoutAMap(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedContentMap([5] as Lang.Array);

    Test.assert(TrobarContentStore.migrateLegacyMap());

    Test.assertEqual(TrobarContentStore.contentId(5) as Lang.Object, 5);
    return true;
}

(:test)
function testAnOldValueThatIsNotAMapIsDropped(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Storage.setValue(TrobarStorageKeys.CONTENT_MAP, 42);

    Test.assert(TrobarContentStore.migrateLegacyMap());

    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) == null);
    return true;
}

(:test)
function testADeletedTrackLeavesNoEntry(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedContentMap([1, 2] as Lang.Array);

    TrobarContentStore.remove(1);

    Test.assert(TrobarContentStore.contentId(1) == null);
    Test.assertEqual(TrobarContentStore.contentId(2) as Lang.Object, 2);
    return true;
}

(:test)
function testADownloadIsRecordedUnderItsOwnKey(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var d = new TrobarSyncDelegate();

    d._addToContentMap(9, 4242);

    Test.assertEqual(Storage.getValue("c9") as Lang.Object, 4242);
    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) == null);
    return true;
}

(:test)
function testASyncMovesTheOldMapFirst(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([4] as Lang.Array);
    var d = new TrobarSyncDelegate();

    // Not paired and nothing configured: the sync ends at pairing, with no
    // request made, after the move has run.
    d.onStartSync();

    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) == null);
    Test.assertEqual(Storage.getValue("c4") as Lang.Object, 1004);
    return true;
}

// Writes every copy but the one for track 2: what a Storage write that
// silently didn't happen would leave.
(:test)
class DroppingWriter {
    function initialize() {
    }

    function write(key as Lang.String, value as Lang.Object) as Void {
        if (!key.equals("c2")) {
            Storage.setValue(key, value as Storage.ValueType);
        }
    }
}

(:test)
function testACopyThatDoesNotReadBackKeepsTheMap(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([1, 2, 3] as Lang.Array);
    TrobarContentStore.copyWriter = new DroppingWriter().method(:write);

    Test.assert(!TrobarContentStore.migrateLegacyMap());

    // The map is still there, and still answers for the track it couldn't copy.
    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) != null);
    Test.assertEqual(TrobarContentStore.contentId(2) as Lang.Object, 1002);
    TestSupport.resetStorage();
    return true;
}

(:test)
function testASyncWhoseMoveDoesNotVerifyStopsThere(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedLegacyContentMap([1, 2] as Lang.Array);
    TrobarContentStore.copyWriter = new DroppingWriter().method(:write);
    var d = new TrobarSyncDelegate();

    d.onStartSync();

    Test.assert(d._finished);
    Test.assertEqual(
        Storage.getValue(TrobarStorageKeys.LAST_SYNC_STATUS) as Lang.Object, "sync_error");
    Test.assert(Storage.getValue(TrobarStorageKeys.CONTENT_MAP) != null);
    TestSupport.resetStorage();
    return true;
}
