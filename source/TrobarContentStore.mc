// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Application.Storage;
using Toybox.Lang;

// Which cached audio holds each track: one Storage key per track ("c" and the
// track id), the content id as its value. It used to be one dictionary under
// CONTENT_MAP, rewritten whole after every download; past the per-key size
// limit on a fuller watch that write threw, and the track's entry was lost
// with its audio still in the cache.
//
// No key lists the tracks: nothing walks them all. The play order, the
// deletes and the play-order filter each ask about one track.
module TrobarContentStore {

    // How the move writes its copies. Null in the app; a test sets it to a
    // writer that drops one copy, since a real Storage never does on demand,
    // to reach the branch that keeps CONTENT_MAP.
    var copyWriter as Lang.Method or Null = null;

    function key(trackId as Lang.Number) as Lang.String {
        return "c" + trackId.toString();
    }

    // The content id for trackId, or null. Until migrateLegacyMap() has run
    // (an updated app that hasn't synced yet), the old map still answers.
    function contentId(trackId as Lang.Number) as Lang.Object or Null {
        var id = Storage.getValue(key(trackId));
        if (id != null) {
            return id;
        }
        var legacy = Storage.getValue(TrobarStorageKeys.CONTENT_MAP);
        if (legacy instanceof Lang.Dictionary) {
            return (legacy as Lang.Dictionary)[trackId.toString()] as Lang.Object or Null;
        }
        return null;
    }

    function setContentId(trackId as Lang.Number, contentId as Lang.Object) as Void {
        Storage.setValue(key(trackId), contentId as Storage.ValueType);
        Storage.setValue(reverseKey(contentId), trackId);
    }

    function remove(trackId as Lang.Number) as Void {
        var id = contentId(trackId);
        if (id != null) {
            Storage.deleteValue(reverseKey(id));
        }
        Storage.deleteValue(key(trackId));
    }

    function reverseKey(contentId as Lang.Object) as Lang.String {
        return "t" + contentId.toString();
    }

    // The track a content id belongs to, or null: what the player reports
    // is the content id.
    function trackId(contentId as Lang.Object) as Lang.Number or Null {
        var id = Storage.getValue(reverseKey(contentId));
        return id instanceof Lang.Number ? (id as Lang.Number) : null;
    }

    // Files on the watch from before the reverse key existed get it from the
    // sync that next mentions them. Cheap once done: one read per track.
    function rememberTrack(trackId as Lang.Number) as Void {
        var id = contentId(trackId);
        if (id != null && Storage.getValue(reverseKey(id)) == null) {
            Storage.setValue(reverseKey(id), trackId);
        }
    }

    // The one-time move from CONTENT_MAP. Every entry is copied, every copy
    // is read back, and only then is CONTENT_MAP deleted: an interruption at
    // any point leaves CONTENT_MAP in place, and the next sync runs the move
    // again from the start. Returns false when a copy didn't read back, which
    // keeps CONTENT_MAP for that next attempt.
    function migrateLegacyMap() as Lang.Boolean {
        var raw = Storage.getValue(TrobarStorageKeys.CONTENT_MAP);
        if (raw == null) {
            return true;
        }
        if (!(raw instanceof Lang.Dictionary)) {
            // Not a map this app ever wrote: nothing in it to keep.
            Storage.deleteValue(TrobarStorageKeys.CONTENT_MAP);
            return true;
        }
        var map = raw as Lang.Dictionary;
        var keys = map.keys();
        for (var i = 0; i < keys.size(); i++) {
            var k = keys[i];
            var v = map[k];
            if (k instanceof Lang.String && v != null) {
                var copyKey = "c" + (k as Lang.String);
                if (copyWriter != null) {
                    (copyWriter as Lang.Method).invoke(copyKey, v);
                } else {
                    Storage.setValue(copyKey, v as Storage.ValueType);
                }
            }
        }
        for (var i = 0; i < keys.size(); i++) {
            var k = keys[i];
            var v = map[k];
            if (k instanceof Lang.String && v != null) {
                var copied = Storage.getValue("c" + (k as Lang.String));
                if (copied == null || !(copied as Lang.Object).equals(v as Lang.Object)) {
                    return false;
                }
            }
        }
        Storage.deleteValue(TrobarStorageKeys.CONTENT_MAP);
        return true;
    }
}
