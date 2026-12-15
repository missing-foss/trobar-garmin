// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Application.Properties;
using Toybox.Application.Storage;
using Toybox.Lang;
using Toybox.Media;
using Toybox.Test;

(:test)
module PlaysTestSupport {
    function pair(deviceId as Lang.Number, url as Lang.String) as Void {
        Storage.setValue(TrobarStorageKeys.DEVICE_ID, deviceId);
        Properties.setValue("serverUrl", url);
    }
}

(:test)
function testAFinishedSongIsKeptWithItsTrackAndTime(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarContentStore.setContentId(7, "content-7");
    TrobarPlays.onSong("content-7", Media.SONG_EVENT_COMPLETE, 1700000000);
    var plays = TrobarPlays.pending();
    Test.assert(plays.size() == 1);
    Test.assertEqual((plays[0] as Lang.Array)[0] as Lang.Object, 7);
    Test.assertEqual((plays[0] as Lang.Array)[1] as Lang.Object, 1700000000);
    return true;
}

(:test)
function testASkippedOrStartedSongIsNotAPlay(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarContentStore.setContentId(7, "content-7");
    TrobarPlays.onSong("content-7", Media.SONG_EVENT_SKIP_NEXT, 1);
    TrobarPlays.onSong("content-7", Media.SONG_EVENT_START, 2);
    TrobarPlays.onSong("content-7", Media.SONG_EVENT_STOP, 3);
    Test.assert(TrobarPlays.pending().size() == 0);
    return true;
}

(:test)
function testASongTrobarCantNameIsLeftOut(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.onSong("unknown", Media.SONG_EVENT_COMPLETE, 1);
    TrobarPlays.onSong(null, Media.SONG_EVENT_COMPLETE, 2);
    Test.assert(TrobarPlays.pending().size() == 0);
    return true;
}

(:test)
function testTheQueueKeepsTheNewestUpToTheCap(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    for (var i = 0; i < TrobarPlays.MAX + 3; i++) {
        TrobarPlays.add(i, 1000 + i);
    }
    var plays = TrobarPlays.pending();
    Test.assert(plays.size() == TrobarPlays.MAX);
    Test.assertEqual((plays[0] as Lang.Array)[0] as Lang.Object, 3);
    Test.assertEqual((plays[plays.size() - 1] as Lang.Array)[0] as Lang.Object, TrobarPlays.MAX + 2);
    return true;
}

(:test)
function testDroppingLeavesASongFinishedDuringTheRequest(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(1, 10);
    TrobarPlays.add(2, 20);
    TrobarPlays.add(3, 30);
    TrobarPlays.dropFirst(2);
    var plays = TrobarPlays.pending();
    Test.assert(plays.size() == 1);
    Test.assertEqual((plays[0] as Lang.Array)[0] as Lang.Object, 3);
    TrobarPlays.dropFirst(1);
    Test.assert(Storage.getValue(TrobarStorageKeys.PENDING_PLAYS) == null);
    return true;
}

(:test)
function testAQueueIsNeverSentToAnotherServer(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(7, 10);
    Test.assert(TrobarPlays.reportable().size() == 1);
    PlaysTestSupport.pair(1, "https://b.example");
    Test.assert(TrobarPlays.reportable().size() == 0);
    PlaysTestSupport.pair(1, "https://a.example");
    Test.assert(TrobarPlays.reportable().size() == 0);
    return true;
}

(:test)
function testAQueueIsNeverSentForAnotherDevice(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(7, 10);
    PlaysTestSupport.pair(2, "https://a.example");
    Test.assert(TrobarPlays.reportable().size() == 0);
    return true;
}

(:test)
function testAQueueCheckedWhileUnpairedIsDropped(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(7, 10);
    Storage.deleteValue(TrobarStorageKeys.DEVICE_ID);
    Test.assert(TrobarPlays.reportable().size() == 0);
    PlaysTestSupport.pair(1, "https://a.example");
    Test.assert(TrobarPlays.reportable().size() == 0);
    return true;
}

(:test)
function testClearLeavesNoQueueAndNoOwner(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(7, 10);
    TrobarPlays.clear();
    Test.assert(TrobarPlays.pending().size() == 0);
    Test.assert(Storage.getValue(TrobarStorageKeys.PENDING_PLAYS_OWNER) == null);
    return true;
}

(:test)
function testRepairingTheSameDeviceKeepsTheQueue(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(7, 10);
    Storage.deleteValue(TrobarStorageKeys.DEVICE_TOKEN);
    Properties.setValue("serverUrl", "https://a.example/");
    Test.assert(TrobarPlays.reportable().size() == 1);
    return true;
}

(:test)
function testAPlayWhileUnpairedIsNotKept(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TrobarPlays.add(7, 10);
    Test.assert(TrobarPlays.pending().size() == 0);
    return true;
}

(:test)
function testAPlayUnderANewPairingStartsAFreshQueue(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarPlays.add(7, 10);
    PlaysTestSupport.pair(2, "https://b.example");
    TrobarPlays.add(8, 20);
    var plays = TrobarPlays.reportable();
    Test.assert(plays.size() == 1);
    Test.assertEqual((plays[0] as Lang.Array)[0] as Lang.Object, 8);
    return true;
}

(:test)
function testOnlyAnAnswerThatSettlesThePlaysDropsThem(logger as Test.Logger) as Lang.Boolean {
    var settled = [200, 201, 400, 413] as Lang.Array;
    for (var i = 0; i < settled.size(); i++) {
        Test.assert(TrobarPlays.isSettled(settled[i] as Lang.Number) == true);
    }
    var kept = [-104, -2, 0, 401, 403, 404, 429, 500, 503] as Lang.Array;
    for (var i = 0; i < kept.size(); i++) {
        Test.assert(TrobarPlays.isSettled(kept[i] as Lang.Number) == false);
    }
    return true;
}

(:test)
function testPlaysBecomeTheServersBody(logger as Test.Logger) as Lang.Boolean {
    var body = TrobarApi.playsParams([[7, 1000], [8, 2000]] as Lang.Array);
    var plays = body["plays"] as Lang.Array;
    Test.assert(plays.size() == 2);
    Test.assertEqual((plays[1] as Lang.Dictionary)["track_id"] as Lang.Object, 8);
    Test.assertEqual((plays[1] as Lang.Dictionary)["played_at"] as Lang.Object, 2000);
    return true;
}

(:test)
function testContentMapsBackToItsTrackAndForgets(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarContentStore.setContentId(7, "content-7");
    Test.assert(TrobarContentStore.trackId("content-7") == 7);
    TrobarContentStore.remove(7);
    Test.assert(TrobarContentStore.trackId("content-7") == null);
    return true;
}

(:test)
function testAFileFromBeforeTheReverseKeyGetsIt(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    Storage.setValue(TrobarContentStore.key(7), "content-7");
    Test.assert(TrobarContentStore.trackId("content-7") == null);
    TrobarContentStore.rememberTrack(7);
    Test.assert(TrobarContentStore.trackId("content-7") == 7);
    return true;
}

(:test)
function testContentIdsThatLookLikeNumbersStillMap(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    PlaysTestSupport.pair(1, "https://a.example");
    TrobarContentStore.setContentId(7, 12345);
    Test.assert(TrobarContentStore.trackId(12345) == 7);
    return true;
}
