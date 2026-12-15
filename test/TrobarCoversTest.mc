// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Test;
using Toybox.Lang;
using Toybox.Application.Properties;
using Toybox.Application.Storage;

// Album covers (trobar-garmin#54): the plan made from the changes answer,
// the fetches after it, and what is removed, all without a network. The
// requester stands in for makeImageRequest and answers when told to.

(:test)
class FakeCoverRequester {
    var calls as Lang.Array<Lang.String> = [] as Lang.Array<Lang.String>;
    var callback as Lang.Method or Null = null;

    function initialize() {
    }

    function request(url as Lang.String, options as Lang.Dictionary, cb as Lang.Method) as Void {
        calls.add(url);
        callback = cb;
    }

    function answer(code as Lang.Number, data as Lang.Object or Null) as Void {
        (callback as Lang.Method).invoke(code, data);
    }
}

(:test)
class CoverDoneFlag {
    var done as Lang.Boolean = false;

    function initialize() {
    }

    function finish() as Void {
        done = true;
    }
}

(:test)
function testThePlanListsAlbumsWithoutACoverAndLinksTheirTracks(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var todo = TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1, 2]), TestSupport.coverAlbum("bbb", [3])]);
    Test.assertEqual(todo.size() as Lang.Object, 2);
    Test.assertEqual(Storage.getValue(TrobarCovers.trackKey(2)) as Lang.Object, "aaa");
    Test.assertEqual(Storage.getValue(TrobarCovers.trackKey(3)) as Lang.Object, "bbb");
    return true;
}

// A 200 stores the cover; the next plan doesn't ask for it again.
(:test)
function testAFetchedCoverIsStoredAndNotAskedAgain(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    var flag = new CoverDoneFlag();
    TrobarCovers.fetch("https://trobar.example.com", TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]), flag.method(:finish));
    Test.assertEqual(fake.calls[0] as Lang.Object, "https://trobar.example.com/api/device/cover/1?sig=aaa");
    fake.answer(200, "bitmap");
    Test.assert(flag.done);
    Test.assertEqual(Storage.getValue(TrobarCovers.coverKey("aaa")) as Lang.Object, "bitmap");
    Test.assertEqual(TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]).size() as Lang.Object, 0);
    return true;
}

// geoff's condition: an expired or failed fetch stores nothing, and the next
// sync asks again, with that sync's address.
(:test)
function testAFailedFetchStoresNothingAndIsRetriedWithTheNewAddress(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    var flag = new CoverDoneFlag();
    TrobarCovers.fetch("https://trobar.example.com", TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]), flag.method(:finish));
    fake.answer(403, null);  // expired address
    Test.assert(flag.done);  // the sync goes on
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);

    var fresh = {"key" => "aaa", "track_ids" => [1], "url" => "/api/device/cover/1?sig=fresh"};
    var todo = TrobarCovers.plan([fresh]);
    Test.assertEqual(todo.size() as Lang.Object, 1);
    Test.assertEqual(todo[0]["url"] as Lang.Object, "/api/device/cover/1?sig=fresh");
    return true;
}

// Only a 200 is a cover: an answer with any other code stores nothing, even
// when it carries data, and the album stays on the list for the next sync.
(:test)
function testAnAnswerOtherThan200StoresNothingEvenWithData(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    var flag = new CoverDoneFlag();
    TrobarCovers.fetch("https://trobar.example.com", TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]), flag.method(:finish));
    fake.answer(500, "error page");
    Test.assert(flag.done);
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    Test.assertEqual(TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]).size() as Lang.Object, 1);
    return true;
}

// A store that refuses the value keeps nothing for the album, and the sync
// goes on to the next one.
(:test)
function testAStoreThatRefusesKeepsNoHalfCover(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    var flag = new CoverDoneFlag();
    TrobarCovers.fetch("https://trobar.example.com",
        TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1]), TestSupport.coverAlbum("bbb", [2])]), flag.method(:finish));
    // A value Storage won't take (a Method is not a ValueType).
    fake.answer(200, flag.method(:finish));
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    Test.assertEqual(fake.calls.size() as Lang.Object, 2);  // went on to bbb
    fake.answer(200, "bitmap");
    Test.assert(flag.done);
    return true;
}

// Stands in for a full store when the stored-albums list is written: Storage
// refuses the value, as it refuses a Method, and throws.
(:test)
class RefusingListWriter {
    function initialize() {
    }

    function write(list as Lang.Array) as Void {
        Storage.setValue("coverListProbe", method(:write) as Storage.ValueType);
    }
}

// The value stored, then the list write refused: neither the cover nor the
// "no cover" mark is left outside the list, where nothing would ever remove
// it, and the next sync asks for the album again.
(:test)
function testARefusedListWriteLeavesNothingForTheAlbum(logger as Test.Logger) as Lang.Boolean {
    var answers = [[200, "bitmap"], [404, null]];
    for (var i = 0; i < answers.size(); i++) {
        TestSupport.resetStorage();
        var fake = new FakeCoverRequester();
        TrobarCovers.requester = fake.method(:request);
        TrobarCovers.listWriter = new RefusingListWriter().method(:write);
        var flag = new CoverDoneFlag();
        TrobarCovers.fetch("https://trobar.example.com", TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]), flag.method(:finish));
        fake.answer(answers[i][0] as Lang.Number, answers[i][1]);
        Test.assert(flag.done);
        Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
        Test.assert(Storage.getValue(TrobarCovers.noCoverKey("aaa")) == null);
        TrobarCovers.listWriter = null;
        Test.assertEqual(TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]).size() as Lang.Object, 1);
    }
    return true;
}

// A 404 is an album with no cover: not asked again while it stays.
(:test)
function testAnAlbumWithoutACoverIsNotAskedAgain(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    TrobarCovers.fetch("https://trobar.example.com", TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]),
        new CoverDoneFlag().method(:finish));
    fake.answer(404, null);
    Test.assertEqual(TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]).size() as Lang.Object, 0);
    return true;
}

// geoff's condition: an album that leaves the watch loses its cover locally,
// with no request, even with no address at all.
(:test)
function testALeavingAlbumLosesItsCoverWithNoRequest(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    TrobarCovers.fetch("https://trobar.example.com", TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1]), TestSupport.coverAlbum("bbb", [2])]),
        new CoverDoneFlag().method(:finish));
    fake.answer(200, "cover-a");
    fake.answer(200, "cover-b");
    var before = fake.calls.size();

    var todo = TrobarCovers.plan([TestSupport.coverAlbum("bbb", [2])]);  // aaa's tracks are gone
    Test.assertEqual(todo.size() as Lang.Object, 0);
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    Test.assertEqual(Storage.getValue(TrobarCovers.coverKey("bbb")) as Lang.Object, "cover-b");
    Test.assertEqual(fake.calls.size() as Lang.Object, before);

    // A deleted track loses its album link at once, also locally.
    TrobarCovers.forgetTrack(2);
    Test.assert(Storage.getValue(TrobarCovers.trackKey(2)) == null);
    return true;
}

(:test)
function testCoversOffRemovesThemAndAsksForNone(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Storage.setValue(TrobarCovers.coverKey("aaa"), "cover");
    Storage.setValue(TrobarCovers.STORED, ["aaa"]);
    Storage.setValue(TrobarCovers.STORED_SIZE, 90);
    Properties.setValue("albumCovers", false);
    Test.assert(TrobarCovers.requestedSize() == null);
    Test.assertEqual(TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]).size() as Lang.Object, 0);
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    TestSupport.resetStorage();
    return true;
}

(:test)
function testANewSizeReplacesTheStoredCovers(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Test.assertEqual(TrobarCovers.requestedSize() as Lang.Object, 90);
    Storage.setValue(TrobarCovers.coverKey("aaa"), "cover-90");
    Storage.setValue(TrobarCovers.STORED, ["aaa"]);
    Storage.setValue(TrobarCovers.STORED_SIZE, 90);
    Properties.setValue("coverSize", 120);
    var todo = TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1])]);
    Test.assertEqual(todo.size() as Lang.Object, 1);  // fetched again at 120
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    Test.assertEqual(Storage.getValue(TrobarCovers.STORED_SIZE) as Lang.Object, 120);
    TestSupport.resetStorage();
    return true;
}

// A server without covers sends none: nothing is asked, nothing stored.
(:test)
function testNoListMeansNoFetches(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Test.assertEqual(TrobarCovers.plan(null).size() as Lang.Object, 0);
    return true;
}

// A stopped sync makes no more requests.
(:test)
function testStoppingEndsTheFetches(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var fake = new FakeCoverRequester();
    TrobarCovers.requester = fake.method(:request);
    var flag = new CoverDoneFlag();
    TrobarCovers.fetch("https://trobar.example.com",
        TrobarCovers.plan([TestSupport.coverAlbum("aaa", [1]), TestSupport.coverAlbum("bbb", [2])]), flag.method(:finish));
    TrobarCovers.stop();
    fake.answer(200, "cover-a");
    Test.assertEqual(fake.calls.size() as Lang.Object, 1);
    Test.assert(!flag.done);
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    return true;
}
