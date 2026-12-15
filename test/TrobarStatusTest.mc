// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Test;
using Toybox.Lang;
using Toybox.Application.Storage;
using Toybox.Time;

// Status text and the can-we-play predicate.
//
// These assert on the *distinctness* and presence of the strings, never on
// their English wording — the copy is translated (resources-fre/) and a
// test that pins exact text would fail for a legitimate rewording while
// still missing the bug that actually happened, which was two different
// failures rendering as the same message (trobar-garmin#12).

(:test)
function testReasonTextDistinguishesFailures(logger as Test.Logger) as Lang.Boolean {
    var invalid = TrobarStatus.reasonText("invalid_code");
    var network = TrobarStatus.reasonText("network");
    var notConfigured = TrobarStatus.reasonText("not_configured");

    Test.assert(invalid.length() > 0);
    Test.assert(network.length() > 0);
    Test.assert(notConfigured.length() > 0);
    // A wrong enrollment code and an unreachable server send the user to
    // completely different places; they must never read the same.
    Test.assert(!invalid.equals(network));
    Test.assert(!invalid.equals(notConfigured));
    Test.assert(!network.equals(notConfigured));
    return true;
}

(:test)
function testReasonTextFallsBackForUnknownReason(logger as Test.Logger) as Lang.Boolean {
    // Reason codes are persisted to Storage, so an older build's value can
    // outlive the code that wrote it. Anything unrecognised must still
    // produce a real message rather than an empty screen.
    var unknown = TrobarStatus.reasonText("something_from_a_future_version");
    Test.assert(unknown.length() > 0);
    Test.assertEqual(unknown as Lang.Object, TrobarStatus.reasonText("not_configured"));
    return true;
}

(:test)
function testCanPlayFollowsPlayOrder(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Test.assert(!TrobarStatus.canPlay());

    TestSupport.seedPlayOrder([] as Lang.Array);
    // Paired and synced but nothing assigned still means nothing to play.
    Test.assert(!TrobarStatus.canPlay());

    TestSupport.seedPlayOrder([11] as Lang.Array);
    Test.assert(TrobarStatus.canPlay());
    return true;
}

(:test)
function testCanPlayIgnoresSyncStatus(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TestSupport.seedPlayOrder([11] as Lang.Array);
    Storage.setValue(TrobarStorageKeys.LAST_SYNC_STATUS, "network");

    // The offline case this app exists for: the last sync failed, the
    // cached tracks are still perfectly playable, and Select still starts
    // playback — so the hint must not disappear (trobar-garmin#21).
    Test.assert(TrobarStatus.canPlay());
    return true;
}

(:test)
function testSyncPointerTextOnlyWhenPaired(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    // Empty means "draw nothing", which is what an unpaired watch needs —
    // there is no sync to point at yet.
    Test.assertEqual(TrobarStatus.syncPointerText().length() as Lang.Object, 0);

    Storage.setValue(TrobarStorageKeys.DEVICE_TOKEN, "tok");
    Test.assert(TrobarStatus.syncPointerText().length() > 0);
    return true;
}

// trobar-garmin#24: what the status screen says about syncs.
(:test)
function testSyncTextSaysWhen(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var now = Time.now().value();
    var never = TrobarStatus.syncText(now);
    Test.assert(never.length() > 0);

    Storage.setValue(TrobarStorageKeys.LAST_SYNC_OK_AT, now);
    var today = TrobarStatus.syncText(now);
    Test.assert(!today.equals(never));

    // An earlier day shows the date too, so it is longer than today's.
    Storage.setValue(TrobarStorageKeys.LAST_SYNC_OK_AT, now - 3 * 86400);
    var earlier = TrobarStatus.syncText(now);
    Test.assert(earlier.length() > today.length());

    // The count is a block of its own (trobar-garmin#24): never in this one,
    // where a wrapping date could push it off the screen.
    Storage.setValue(TrobarStorageKeys.TRACK_COUNT, 142);
    Test.assert(TrobarStatus.syncText(now).find("142") == null);
    return true;
}

(:test)
function testTrackCountTextOnlyWhenPairedAndCounted(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    Storage.setValue(TrobarStorageKeys.TRACK_COUNT, 142);
    Test.assertEqual(TrobarStatus.trackCountText().length() as Lang.Object, 0);  // not paired

    Storage.setValue(TrobarStorageKeys.DEVICE_TOKEN, "tok");
    var many = TrobarStatus.trackCountText();
    Test.assert(many.find("142") != null);
    Test.assert(many.find("\n") == null);

    Storage.setValue(TrobarStorageKeys.TRACK_COUNT, 1);
    var one = TrobarStatus.trackCountText();
    Test.assert(one.find("1") != null);
    Test.assert(!one.equals(many));

    Storage.deleteValue(TrobarStorageKeys.TRACK_COUNT);
    Test.assertEqual(TrobarStatus.trackCountText().length() as Lang.Object, 0);  // not synced yet
    return true;
}
