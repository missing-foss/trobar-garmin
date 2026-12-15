// SPDX-FileCopyrightText: 2026 missing-foss
// SPDX-License-Identifier: GPL-3.0-or-later
using Toybox.Communications;
using Toybox.Media;
using Toybox.PersistedContent;
using Toybox.Lang;

// Thin wrapper over Communications.makeWebRequest for every trobar-server
// endpoint this client talks to — owns URL-joining and Bearer-header
// injection so callers never touch makeWebRequest directly.
module TrobarApi {

    // serverUrl is free text the user typed into Garmin Connect Mobile, so
    // it arrives with whatever they pasted from a browser — most often a
    // trailing slash, sometimes surrounding whitespace. Concatenating that
    // raw produced "https://host//api/device/changes", which works only if
    // something upstream collapses duplicate slashes (nginx does by
    // default, Flask/Werkzeug on its own does not) — so the watch worked or
    // didn't depending on a property of someone else's deployment
    // (trobar-garmin#43).
    //
    // Every request goes through here rather than through the normalized
    // value alone, so a caller that hasn't normalized still can't build a
    // malformed URL. That makes the strip a no-op in the normal path, which
    // is the point: correctness here doesn't depend on remembering to
    // normalize somewhere else.
    function _join(serverUrl as Lang.String, path as Lang.String) as Lang.String {
        return _trimTrailingSlashes(_trim(serverUrl)) + path;
    }

    // Returns the cleaned-up URL, or null when it can't be used at all.
    // The scheme check exists so a missing "https://" is reported as a
    // configuration problem rather than as a network error: makeWebRequest
    // fails either way, but "Network error" sends the user to re-check
    // their wifi and their server, when the actual fix is four characters
    // in a settings field.
    function normalizeServerUrl(raw as Lang.Object or Null) as Lang.String or Null {
        if (!(raw instanceof Lang.String)) {
            return null;
        }
        var value = _trimTrailingSlashes(_trim(raw as Lang.String));
        // Scheme comparison is case-insensitive (RFC 3986 §3.1), and this
        // is not a theoretical case: a phone keyboard auto-capitalising the
        // first character of a text field is exactly how "Https://…"
        // arrives. The scheme is then re-emitted in lower case so what
        // reaches makeWebRequest is canonical regardless of what was typed;
        // everything after it is left exactly as the user wrote it, since
        // path case is significant even though host case isn't.
        //
        // The length tests reject a bare scheme with no host after it.
        if (_startsWithIgnoringCase(value, "https://") && value.length() > 8) {
            return "https://" + (value.substring(8, value.length()) as Lang.String);
        }
        if (_startsWithIgnoringCase(value, "http://") && value.length() > 7) {
            return "http://" + (value.substring(7, value.length()) as Lang.String);
        }
        return null;
    }

    // Lang.String has no trim(), startsWith() or endsWith() — walk the
    // characters. Comparing code points rather than one-character
    // substrings also sidesteps substring()'s null return at the edges.
    function _trim(value as Lang.String) as Lang.String {
        var chars = value.toCharArray();
        var start = 0;
        var end = chars.size();
        while (start < end && _isBlank(chars[start] as Lang.Char)) {
            start++;
        }
        while (end > start && _isBlank(chars[end - 1] as Lang.Char)) {
            end--;
        }
        if (start == 0 && end == chars.size()) {
            return value;
        }
        if (start == end) {
            return "";
        }
        return value.substring(start, end) as Lang.String;
    }

    function _isBlank(c as Lang.Char) as Lang.Boolean {
        var n = c.toNumber();
        return n == 32 || n == 9 || n == 10 || n == 13;
    }

    function _trimTrailingSlashes(value as Lang.String) as Lang.String {
        var chars = value.toCharArray();
        var end = chars.size();
        while (end > 0 && (chars[end - 1] as Lang.Char).toNumber() == 47) {
            end--;
        }
        if (end == chars.size()) {
            return value;
        }
        if (end == 0) {
            return "";
        }
        return value.substring(0, end) as Lang.String;
    }

    // `prefix` must be lower case. toLower() is safe on this app's 3.1.0
    // floor — checked against the SDK's API database rather than assumed,
    // since a method newer than minSdkVersion compiles clean and throws at
    // runtime (trobar-garmin#44); it has been there since 1.0.0. Only the
    // prefix is folded, never the whole value, because the path after the
    // scheme is case-sensitive.
    function _startsWithIgnoringCase(value as Lang.String, prefix as Lang.String) as Lang.Boolean {
        if (value.length() < prefix.length()) {
            return false;
        }
        var head = value.substring(0, prefix.length());
        if (head == null) {
            return false;
        }
        return (head as Lang.String).toLower().equals(prefix);
    }

    // POST /api/enrollment/redeem — session-less, exchanges a short-lived
    // enrollment code for {id, name, token}.
    function redeemEnrollment(
        serverUrl as Lang.String,
        code as Lang.String,
        deviceName as Lang.String,
        callback as Method(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void
    ) as Void {
        var params = {
            "code" => code,
            "name" => deviceName,
            "device_type" => "watch",
        };
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
        };
        Communications.makeWebRequest(_join(serverUrl, "/api/enrollment/redeem"), params, options, callback);
    }

    // What a failed request's code means, as one of TrobarStatus's reason
    // codes, so the watch can say what to do instead of "Network error"
    // for everything. 401 is the server refusing this watch's token (the
    // device was deleted or re-paired in the web UI); the negative codes
    // are Connect IQ's own.
    function failureReason(responseCode as Lang.Number) as Lang.String {
        if (responseCode == 401) {
            return "unauthorized";
        }
        if (responseCode == Communications.STORAGE_FULL) {
            return "watch_full";
        }
        if (responseCode == Communications.SECURE_CONNECTION_REQUIRED) {
            return "needs_https";
        }
        if (responseCode == Communications.NETWORK_RESPONSE_TOO_LARGE ||
                responseCode == Communications.NETWORK_RESPONSE_OUT_OF_MEMORY) {
            return "too_large";
        }
        return "network";
    }

    // Whether the watch can take this download as it is sent: every
    // download asks for MP3 (Media.ENCODING_MP3, see downloadTrack), so a
    // track is fine when the server transcodes it or it already is one.
    function isPlayableDownload(entry as Lang.Dictionary) as Lang.Boolean {
        if (entry["transcode"] == true) {
            return true;
        }
        var path = entry["relative_path"];
        if (!(path instanceof Lang.String)) {
            return false;
        }
        var p = (path as Lang.String).toLower();
        var ext = p.length() >= 4 ? p.substring(p.length() - 4, p.length()) : null;
        return ext != null && ext.equals(".mp3");
    }

    // GET /api/device/changes — the full (unpaginated) to_download/
    // to_delete/downloaded/playlists/transcode_format working set.
    function getChanges(
        serverUrl as Lang.String,
        token as Lang.String,
        callback as Method(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void
    ) as Void {
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => { "Authorization" => "Bearer " + token },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
        };
        // The album covers' size (trobar-garmin#54), when covers are on: the
        // answer then lists a signed cover address per album.
        var coverSize = TrobarCovers.requestedSize();
        var params = coverSize != null ? {"cover_size" => coverSize} : null;
        Communications.makeWebRequest(_join(serverUrl, "/api/device/changes"), params, options, callback);
    }

    // GET /api/device/file/<id> — audio responseType, routes the response
    // straight into the system's encrypted content cache. The watch's
    // transcode_format must be set to an mp3_* tier server-side (no FLAC
    // support in Media.ENCODING_*) — an operational setup step, not
    // something this client can enforce.
    //
    // The callback type below is Communications.makeWebRequest's own
    // declared shape (confirmed by the real compiler, not assumed) — it's
    // the same fixed union for every use of makeWebRequest regardless of
    // :responseType, so PersistedContent.Iterator here doesn't imply
    // anything about audio specifically. What the audio responseType
    // actually hands back isn't fully captured by this static type; the
    // `has :getId` duck-type check in TrobarSyncDelegate is the real
    // (runtime, not static) arbiter, and only a real-device test can
    // confirm it.
    //
    // progress gets (bytes so far, the file's size or null): the size is the
    // one byte count the audio path reports, and what the ack sends as
    // bytes_on_device. Connect IQ has no call for the watch's media storage
    // itself (System.Stats is memory), so this is what the server can know.
    function downloadTrack(
        serverUrl as Lang.String,
        token as Lang.String,
        trackId as Lang.Number,
        progress as Method(totalBytesTransferred as Lang.Number, fileSize as Lang.Number or Null) as Void,
        callback as Method(responseCode as Lang.Number, data as Lang.Dictionary or Lang.String or PersistedContent.Iterator or Null) as Void
    ) as Void {
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => { "Authorization" => "Bearer " + token },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_AUDIO,
            :mediaEncoding => Media.ENCODING_MP3,
            :fileDownloadProgressCallback => progress,
        };
        Communications.makeWebRequest(_join(serverUrl, "/api/device/file/" + trackId), null, options, callback);
    }

    // The ack's body. bytes_on_device only when known: absent, the server
    // keeps its own estimate for the track, where a made-up 0 would count
    // it as taking no space.
    function ackParams(trackId as Lang.Number, status as Lang.String,
            bytesOnDevice as Lang.Number or Null) as Lang.Dictionary<Lang.Object, Lang.Object> {
        var params = {
            "track_id" => trackId,
            "status" => status,
        } as Lang.Dictionary<Lang.Object, Lang.Object>;
        if (bytesOnDevice != null) {
            params["bytes_on_device"] = bytesOnDevice;
        }
        return params;
    }

    // POST /api/device/ack — {track_id, status, bytes_on_device?}.
    function ackTrack(
        serverUrl as Lang.String,
        token as Lang.String,
        trackId as Lang.Number,
        status as Lang.String,
        bytesOnDevice as Lang.Number or Null,
        callback as Method(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void
    ) as Void {
        var params = ackParams(trackId, status, bytesOnDevice);
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                "Authorization" => "Bearer " + token,
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
        };
        Communications.makeWebRequest(_join(serverUrl, "/api/device/ack"), params, options, callback);
    }

    // The body of POST /api/device/plays, from TrobarPlays' [track id, time] pairs.
    function playsParams(plays as Lang.Array) as Lang.Dictionary<Lang.Object, Lang.Object> {
        var body = [] as Lang.Array;
        for (var i = 0; i < plays.size(); i++) {
            var play = plays[i] as Lang.Array;
            body.add({"track_id" => play[0], "played_at" => play[1]} as Lang.Object);
        }
        return {"plays" => body} as Lang.Dictionary<Lang.Object, Lang.Object>;
    }

    // POST /api/device/plays — what the watch played since the last sync.
    function postPlays(
        serverUrl as Lang.String,
        token as Lang.String,
        plays as Lang.Array,
        callback as Method(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void
    ) as Void {
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                "Authorization" => "Bearer " + token,
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
        };
        Communications.makeWebRequest(_join(serverUrl, "/api/device/plays"), playsParams(plays), options, callback);
    }

    // POST /api/device/sync-completed — a sync finished with no error. The
    // server only counts it (all devices together); an older server answers
    // 404, which the caller treats like any other answer.
    function reportSyncCompleted(
        serverUrl as Lang.String,
        token as Lang.String,
        callback as Method(responseCode as Lang.Number, data as Lang.Dictionary or Null) as Void
    ) as Void {
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON,
                "Authorization" => "Bearer " + token,
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON,
        };
        Communications.makeWebRequest(_join(serverUrl, "/api/device/sync-completed"), {}, options, callback);
    }
}
