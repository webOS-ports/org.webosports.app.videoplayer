/*
 * Copyright (C) 2026 Herman van Hazendonk <github.com@herrie.org>
 *
 * This program is free software: you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 3, as published
 * by the Free Software Foundation.
 *
 * This program is distributed in the hope that it will be useful, but
 * WITHOUT ANY WARRANTY; without even the implied warranties of
 * MERCHANTABILITY, SATISFACTORY QUALITY, or FITNESS FOR A PARTICULAR
 * PURPOSE.  See the GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program.  If not, see <http://www.gnu.org/licenses/>.
 *
 * SPDX-License-Identifier: GPL-3.0-only
 */

.pragma library

/*
 * Casting to a TV: what the app makes of org.webosports.service.videos'
 * cast methods answers (DLNA/UPnP renderers on the network). The app is the
 * control point; the TV (a MediaRenderer) pulls and plays. The service's
 * shapes are in its contract.js:
 *   findRenderers -> { renderers: [{ id, name, model, icon, canSeek, online }] }
 *   start         -> { session, castUrl } from { rendererId, media }
 *   status        -> { session, state, positionMs, durationMs, errorCode }
 *   control/stop  -> returnValue
 * media = { url?|localPath?, title, mimeType?, startMs, key,
 *           subtitles: [{ url?|localPath?, label, lang, format }] }
 *
 * The functions here are the pure logic between those shapes and the
 * player; the bus calls are CastController's.
 */

// What to tell the user when casting goes wrong (a castStart error, or a
// status whose state is "error"). The TV, not the server, is the subject.
function errorText(reply) {
    var code = reply && reply.errorCode;
    // The bus's own errors (no such service, not allowed) come with numbers,
    // not strings: nothing to say but that there is no answer.
    if (typeof code !== "string" || code === "")
        return "The TV does not answer.";
    switch (code) {
    case "RENDERER_UNREACHABLE":
        return "The TV does not answer. Check that it is on and on the same network.";
    case "RENDERER_BUSY":
        return "The TV is playing something else.";
    case "FORMAT_UNSUPPORTED":
        return "The TV cannot play this video. Try playing it on the device instead.";
    case "NO_LOCAL_SERVER":
        return "This device could not share the file with the TV.";
    case "NOT_FOUND":
        return "The TV cannot find this any more.";
    case "TIMEOUT":
        return "The TV took too long to answer.";
    case "CAST_FAILED":
        return "Casting to the TV failed.";
    }
    var t = reply && typeof reply.errorText === "string" && reply.errorText !== "" ? reply.errorText : "";
    return t !== "" ? t : "Something went wrong (" + code + ").";
}

// The renderers worth showing, from a findRenderers reply: those with an id
// and a name that have not gone away (online is not false). A renderer is
// {id, name, model, icon, canSeek}.
function parseRenderers(reply) {
    var list = reply && Array.isArray(reply.renderers) ? reply.renderers : [];
    return list.filter(function(r) {
        return r && typeof r.id === "string" && r.id !== ""
            && typeof r.name === "string" && r.name !== "" && r.online !== false;
    }).map(function(r) {
        return { id: r.id, name: r.name,
                 model: typeof r.model === "string" ? r.model : "",
                 icon: typeof r.icon === "string" ? r.icon : "",
                 canSeek: r.canSeek !== false };
    });
}

function hasRenderers(renderers) {
    return Array.isArray(renderers) && renderers.length > 0;
}

// The picker's rows (a ChoiceSheet): "This device" first, checked when
// nothing is being cast to (activeId empty), then a row per renderer.
// value "" means the device; key "cast" is what the player's pick() reads.
function rendererChoices(renderers, activeId) {
    var choices = [{ label: "Play on", header: true },
                   { label: "This device", checked: !activeId, key: "cast", value: "" }];
    var list = Array.isArray(renderers) ? renderers : [];
    for (var i = 0; i < list.length; i++)
        choices.push({ label: list[i].name, checked: list[i].id === activeId, key: "cast", value: list[i].id });
    return choices;
}

// The media for castStart from a server stream (PlayerView.stream:
// {url, title, subtitles, startMs, key, live}). Only http(s) subtitles go
// to the TV (a file:// one on this device it cannot fetch).
function streamMedia(stream) {
    if (!stream || typeof stream.url !== "string" || stream.url === "")
        return null;
    var subs = (stream.subtitles || []).filter(function(s) {
        return s && typeof s.url === "string" && /^https?:/i.test(s.url);
    }).map(function(s) {
        return { url: s.url, label: s.label || s.lang || "", lang: s.lang || "", format: s.format || "vtt" };
    });
    var media = { url: stream.url, title: stream.title || "", subtitles: subs,
                  startMs: stream.startMs > 0 ? Math.round(stream.startMs) : 0,
                  key: typeof stream.key === "string" && stream.key !== "" ? stream.key : stream.url };
    // A live channel: nothing to seek or resume, the service does not wait
    // for a place.
    if (stream.live === true) {
        media.live = true;
        media.startMs = 0;
    }
    return media;
}

// The media for castStart from a local file. The service serves this one
// path over HTTP to the TV; subtitles are the SubRip files beside it, as
// {localPath, label, lang} the service serves too. key is the path (what
// the file is remembered by).
function fileMedia(path, title, startMs, subtitles) {
    if (typeof path !== "string" || path === "")
        return null;
    var subs = (Array.isArray(subtitles) ? subtitles : []).filter(function(s) {
        return s && (typeof s.localPath === "string" || typeof s.url === "string");
    });
    return { localPath: path, title: title || "", subtitles: subs,
             startMs: startMs > 0 ? Math.round(startMs) : 0, key: path };
}

// A castStatus reply as the cast engine's state: the booleans the player
// reads off an engine, the position and length, and the error text when the
// TV reports a failure.
function engineState(reply) {
    var r = reply || {};
    var state = typeof r.state === "string" ? r.state : "";
    return {
        state: state,
        playing: state === "playing",
        paused: state === "paused",
        loading: state === "buffering",
        ended: state === "ended",
        position: r.positionMs > 0 ? Math.round(r.positionMs) : 0,
        duration: r.durationMs > 0 ? Math.round(r.durationMs) : 0,
        errorText: state === "error" ? errorText(r) : ""
    };
}
