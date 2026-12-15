// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Test;
using Toybox.Lang;
using Toybox.Application.Properties;
using Toybox.Application.Storage;
using Toybox.WatchUi;
using Toybox.Graphics;

// Album art is set only from a stored cover; with none, the player is left
// alone. The fenix 5 Plus build has covers off altogether.

(:test)
class FakeAlbumArtSetter {
    var calls as Lang.Array<Lang.Object or Null> = [] as Lang.Array<Lang.Object or Null>;

    function initialize() {
    }

    function set(cover as Lang.Object or Null) as Void {
        calls.add(cover);
    }
}

// With no cover stored, the player is left alone: no setAlbumArt(null),
// which would show the default.
(:test)
function testWithNoStoredCoverThePlayerIsLeftAlone(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var setter = new FakeAlbumArtSetter();
    TrobarCovers.albumArtSetter = setter.method(:set);
    TrobarCovers.plan([TestSupport.coverAlbum("aaa", [7])]);
    TrobarCovers.show(7);
    TrobarCovers.show(null);
    Test.assertEqual(setter.calls.size() as Lang.Object, 0);
    TestSupport.resetStorage();
    return true;
}

(:test)
function testAStoredCoverIsSetWhenItsTrackStarts(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    var setter = new FakeAlbumArtSetter();
    TrobarCovers.albumArtSetter = setter.method(:set);
    TrobarCovers.plan([TestSupport.coverAlbum("aaa", [7])]);
    // A BitmapResource on older watches; a BitmapReference on those with
    // the graphics pool, as a downloaded cover is there too.
    var bitmap = WatchUi.loadResource(Rez.Drawables.LauncherIcon) as Graphics.BitmapType;
    Storage.setValue(TrobarCovers.coverKey("aaa"), bitmap as Storage.ValueType);
    TrobarCovers.show(7);
    Test.assertEqual(setter.calls.size() as Lang.Object, 1);
    Test.assert(setter.calls[0] instanceof WatchUi.BitmapResource
        || ((Graphics has :BitmapReference) && setter.calls[0] instanceof Graphics.BitmapReference));
    TestSupport.resetStorage();
    return true;
}


// This build, as it ships for the fenix 5 Plus: covers off. No size is asked
// for, and what an earlier beta stored goes at the next plan.
(:test)
function testTheFenix5PlusBuildHasCoversOff(logger as Test.Logger) as Lang.Boolean {
    TestSupport.resetStorage();
    TrobarCovers.plan([TestSupport.coverAlbum("aaa", [7])]);
    Storage.setValue(TrobarCovers.coverKey("aaa"), "bitmap");
    var list = ["aaa"] as Lang.Array<Lang.String>;
    Storage.setValue(TrobarCovers.STORED, list as Storage.ValueType);
    TrobarCovers.supportedOverride = null;
    Test.assert(!TrobarCovers.supported());
    Test.assert(TrobarCovers.requestedSize() == null);
    Test.assertEqual(TrobarCovers.plan([TestSupport.coverAlbum("aaa", [7])]).size() as Lang.Object, 0);
    Test.assert(Storage.getValue(TrobarCovers.coverKey("aaa")) == null);
    TestSupport.resetStorage();
    return true;
}
