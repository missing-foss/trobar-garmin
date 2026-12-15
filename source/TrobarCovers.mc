// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Application;
using Toybox.Application.Properties;
using Toybox.Application.Storage;
using Toybox.Communications;
using Toybox.Media;
using Toybox.System;
using Toybox.WatchUi;
using Toybox.Graphics;
using Toybox.Lang;

// Album covers in the Music player (trobar-garmin#54). The player shows only
// the cover the app sets with Media.setAlbumArt, never the one in the file,
// so the watch keeps one small cover per album and sets it when a track
// starts.
//
// The server lists the albums in the changes answer (at most 60, its
// playlists' albums first), each with the watch's track ids in it and a
// signed address for its cover: makeImageRequest takes no headers, so the
// device token can't go with it. Covers are fetched after the tracks, one at
// a time. A cover is stored whole or not at all: a failed or expired fetch
// leaves nothing and is tried again at the next sync, with that sync's fresh
// address. An album that leaves the list loses its cover here and now, with
// no server call.
//
// Two settings: albumCovers (on by default) and coverSize (90 by default, or
// 120). Turning covers off, or changing the size, removes the stored ones at
// the next sync.
module TrobarCovers {

    // The album keys whose cover is stored, and the size they were stored at.
    const STORED = "coverAlbums";
    const STORED_SIZE = "coverSize";

    // Replaces Communications.makeImageRequest in the tests:
    // (url, options, callback).
    var requester as Lang.Method or Null = null;
    // Replaces the write of the stored-albums list in the tests: (list).
    var listWriter as Lang.Method or Null = null;
    // Replaces Media.setAlbumArt in the tests: (cover).
    var albumArtSetter as Lang.Method or Null = null;


    var _queue as Lang.Array<Lang.Dictionary> = [] as Lang.Array<Lang.Dictionary>;
    var _serverUrl as Lang.String = "";
    var _size as Lang.Number = 90;
    var _done as Lang.Method or Null = null;

    function coverKey(album as Lang.String) as Lang.String {
        return "cov_" + album;
    }

    function noCoverKey(album as Lang.String) as Lang.String {
        return "covn_" + album;
    }

    function trackKey(trackId as Lang.Number) as Lang.String {
        return "covt_" + trackId;
    }

    // Replaces this watch's coversSupported resource in the tests.
    var supportedOverride as Lang.Boolean or Null = null;

    // Whether this watch's build shows covers at all (resources/covers.xml).
    function supported() as Lang.Boolean {
        if (supportedOverride != null) {
            return supportedOverride as Lang.Boolean;
        }
        var value = Application.loadResource(Rez.JsonData.coversSupported) as Lang.Object or Null;
        return (value instanceof Lang.Boolean) && (value as Lang.Boolean);
    }

    // The size to ask the server for, or null when covers are off or this
    // watch can't show them. Null also makes plan() remove what is stored.
    function requestedSize() as Lang.Number or Null {
        if (!supported()) {
            return null;
        }
        var on = Properties.getValue("albumCovers");
        if (on instanceof Lang.Boolean && !(on as Lang.Boolean)) {
            return null;
        }
        var size = Properties.getValue("coverSize");
        return size instanceof Lang.Number && ((size as Lang.Number) == 90 || (size as Lang.Number) == 120)
            ? size as Lang.Number : 90;
    }

    function _stored() as Lang.Array<Lang.String> {
        var stored = Storage.getValue(STORED);
        return stored instanceof Lang.Array ? stored as Lang.Array<Lang.String> : [] as Lang.Array<Lang.String>;
    }

    // Everything stored for an album: its cover, or its "no cover" mark.
    function _forget(album as Lang.String) as Void {
        Storage.deleteValue(coverKey(album));
        Storage.deleteValue(noCoverKey(album));
    }

    function removeAll() as Void {
        var stored = _stored();
        for (var i = 0; i < stored.size(); i++) {
            _forget(stored[i]);
        }
        Storage.deleteValue(STORED);
        Storage.deleteValue(STORED_SIZE);
    }

    // A track that left the watch: its album link goes, locally.
    function forgetTrack(trackId as Lang.Number) as Void {
        Storage.deleteValue(trackKey(trackId));
    }

    // Takes this sync's album list (`covers`, or null when the server sent
    // none) and returns the albums whose cover is still to fetch. Covers off,
    // or a new size, removes what is stored; an album no longer listed loses
    // its cover. All of it local: no request is made here.
    function plan(covers as Lang.Array or Null) as Lang.Array<Lang.Dictionary> {
        var size = requestedSize();
        if (size == null) {
            removeAll();
            return [] as Lang.Array<Lang.Dictionary>;
        }
        var storedSize = Storage.getValue(STORED_SIZE);
        if (!(storedSize instanceof Lang.Number) || (storedSize as Lang.Number) != size) {
            removeAll();
            Storage.setValue(STORED_SIZE, size);
        }
        if (covers == null) {
            return [] as Lang.Array<Lang.Dictionary>;
        }

        var wanted = {} as Lang.Dictionary<Lang.String, Lang.Boolean>;
        var todo = [] as Lang.Array<Lang.Dictionary>;
        for (var i = 0; i < covers.size(); i++) {
            var album = covers[i];
            if (!(album instanceof Lang.Dictionary)) {
                continue;
            }
            var key = (album as Lang.Dictionary)["key"];
            var url = (album as Lang.Dictionary)["url"];
            var tracks = (album as Lang.Dictionary)["track_ids"];
            if (!(key instanceof Lang.String) || !(url instanceof Lang.String)) {
                continue;
            }
            wanted[key as Lang.String] = true;
            if (tracks instanceof Lang.Array) {
                for (var t = 0; t < (tracks as Lang.Array).size(); t++) {
                    var tid = (tracks as Lang.Array)[t];
                    if (tid instanceof Lang.Number) {
                        Storage.setValue(trackKey(tid as Lang.Number), key as Lang.String);
                    }
                }
            }
            if (Storage.getValue(coverKey(key as Lang.String)) == null
                    && Storage.getValue(noCoverKey(key as Lang.String)) == null) {
                todo.add({"key" => key, "url" => url});
            }
        }

        var stored = _stored();
        var kept = [] as Lang.Array<Lang.String>;
        for (var i = 0; i < stored.size(); i++) {
            if (wanted.hasKey(stored[i])) {
                kept.add(stored[i]);
            } else {
                _forget(stored[i]);
            }
        }
        Storage.setValue(STORED, kept as Storage.ValueType);
        return todo;
    }

    // Fetches the covers of `todo` one at a time, then calls `done`.
    function fetch(serverUrl as Lang.String, todo as Lang.Array<Lang.Dictionary>, done as Lang.Method) as Void {
        _serverUrl = serverUrl;
        _queue = todo;
        _done = done;
        var size = requestedSize();
        _size = size != null ? size as Lang.Number : 90;
        _next();
    }

    // Nothing more is asked, and `done` is not called: a late answer finds
    // the queue empty and returns before _next.
    function stop() as Void {
        _queue = [] as Lang.Array<Lang.Dictionary>;
    }

    function _next() as Void {
        if (_queue.size() == 0) {
            var done = _done;
            _done = null;
            if (done != null) {
                (done as Lang.Method).invoke();
            }
            return;
        }
        var album = _queue[0];
        var url = TrobarApi._join(_serverUrl, album["url"] as Lang.String);
        var options = {:maxWidth => _size, :maxHeight => _size};
        if (requester != null) {
            (requester as Lang.Method).invoke(url, options, new Lang.Method(TrobarCovers, :_onCover));
        } else {
            Communications.makeImageRequest(url, null, options, new Lang.Method(TrobarCovers, :_onImage));
        }
    }

    // makeImageRequest's own callback, typed as it requires.
    function _onImage(responseCode as Lang.Number,
                      data as WatchUi.BitmapResource or Graphics.BitmapReference or Null) as Void {
        _onCover(responseCode, data);
    }

    // A cover is stored whole or not at all. 404 means the album has none:
    // marked, so it isn't asked for again while it stays on the watch. Any
    // other answer (an expired address, no network) stores nothing, and the
    // next sync tries again with a fresh address.
    function _onCover(responseCode as Lang.Number, data as Lang.Object or Null) as Void {
        // stop() empties the queue, so a late answer finds nothing to fill.
        if (_queue.size() == 0) {
            return;
        }
        var key = _queue[0]["key"] as Lang.String;
        _queue = _queue.slice(1, null) as Lang.Array<Lang.Dictionary>;
        try {
            if (responseCode == 200 && data != null) {
                Storage.setValue(coverKey(key), data as Storage.ValueType);
                _remember(key);
            } else if (responseCode == 404) {
                Storage.setValue(noCoverKey(key), true);
                _remember(key);
            }
        } catch (e) {
            // A full store or a value it won't take, for the cover, its
            // "no cover" mark or the list after either: nothing kept for this
            // album, since a value outside the list is never removed. The
            // sync goes on, and the next one asks again.
            _forget(key);
            System.println("trobar: cover not stored: " + e.getErrorMessage());
        }
        _next();
    }

    function _remember(key as Lang.String) as Void {
        var stored = _stored();
        if (stored.indexOf(key) < 0) {
            stored.add(key);
            if (listWriter != null) {
                (listWriter as Lang.Method).invoke(stored);
            } else {
                Storage.setValue(STORED, stored as Storage.ValueType);
            }
        }
    }

    // When a track starts: its album's cover, if the watch holds one. With
    // none, the player is left alone: setAlbumArt(null) would make it show
    // the system's default art, and could hide a cover embedded in the file.
    function show(trackId as Lang.Number or Null) as Void {
        if (!(Media has :setAlbumArt) && albumArtSetter == null) {
            return;
        }
        var cover = null;
        if (trackId != null) {
            var key = Storage.getValue(trackKey(trackId as Lang.Number));
            if (key instanceof Lang.String) {
                var stored = Storage.getValue(coverKey(key as Lang.String));
                // Watches with the graphics pool (Connect IQ 4 and later)
                // download, store and read back a cover as a BitmapReference,
                // never a BitmapResource: both are a cover.
                if (stored instanceof WatchUi.BitmapResource
                        || ((Graphics has :BitmapReference) && stored instanceof Graphics.BitmapReference)) {
                    cover = stored as Graphics.BitmapType;
                }
            }
        }
        if (cover == null) {
            return;
        }
        _setAlbumArt(cover);
    }

    function _setAlbumArt(art as Graphics.BitmapType) as Void {
        if (albumArtSetter != null) {
            (albumArtSetter as Lang.Method).invoke(art);
        } else {
            Media.setAlbumArt(art);
        }
    }
}
