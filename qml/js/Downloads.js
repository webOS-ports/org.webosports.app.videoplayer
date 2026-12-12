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
.pragma library

/*
 * Videos of a server kept on this device: the name and folder a download is
 * saved under, and what the app makes of the download manager's answers
 * (com.webos.service.downloadmanager, which does the transfer - it goes on
 * with the app closed, and picks up again after the network was away).
 *
 * The manager's answers: the first to "download" has the ticket and the
 * file; then {ticket, e_amountReceived, e_amountTotal} as it goes; and one
 * last with completed, interrupted, aborted and completionStatusCode (the
 * HTTP status when it went well). downloadStatusQuery for a ticket that is
 * over answers the same from its history, with state.
 */

var MANAGER = "luna://com.webos.service.downloadmanager/";

// Where downloads go: in the internal storage, where the library finds
// them and they show over USB. vfat (the TouchPad) takes "videos" and
// "Videos" for one folder.
var FOLDER = "/media/internal/Videos";

// The longest name made, without its extension, in UTF-16 units (vfat
// takes 255 for a whole name: this leaves room for " (99)", a language
// and the extension, and for the manager's "." in front while it writes).
var MAX_STEM = 120;

/*
 * s as a file or folder name: none of the characters vfat refuses, no
 * control characters, no dot or space at either end (so never "." or
 * ".." or a hidden file), at most max units of whole characters; fallback
 * when nothing is left.
 */
function safeName(s, fallback, max) {
    var out = String(s === undefined || s === null ? "" : s)
        .replace(/[\u0000-\u001f\u007f-\u009f]/g, " ")
        .replace(/[\/\\|]/g, "-")
        .replace(/:/g, " -")
        .replace(/"/g, "'")
        .replace(/[*?<>]/g, "")
        .replace(/\s+/g, " ")
        .replace(/^[. ]+|[. ]+$/g, "");
    var limit = max > 0 ? max : MAX_STEM;
    if (out.length > limit) {
        var cut = limit;
        // Not between the two halves of one character.
        if (cut > 0 && out.charCodeAt(cut - 1) >= 0xd800 && out.charCodeAt(cut - 1) <= 0xdbff)
            cut--;
        out = out.substring(0, cut).replace(/[. ]+$/, "");
    }
    return out !== "" ? out : (fallback || "Video");
}

function pad2(n) {
    return (n < 10 ? "0" : "") + n;
}

// A download's name without its extension: an episode with its show and
// number ("Test Show - S01E02 - The Second"), a film with its year.
function stemOf(item) {
    if (!item)
        return "Video";
    var title = safeName(item.title, "Video", MAX_STEM);
    if (item.kind === "episode" && item.seriesTitle) {
        var se = (typeof item.season === "number" ? "S" + pad2(item.season) : "")
               + (typeof item.episode === "number" ? "E" + pad2(item.episode) : "");
        return safeName(item.seriesTitle + (se !== "" ? " - " + se : "") + " - " + title, "Video", MAX_STEM);
    }
    if (item.kind === "movie" && typeof item.year === "number" && item.year > 0)
        return safeName(title + " (" + item.year + ")", "Video", MAX_STEM);
    return title;
}

// The folder it goes in: a show's episodes in a folder of the show's name.
function folderOf(item) {
    if (item && item.kind === "episode" && item.seriesTitle)
        return FOLDER + "/" + safeName(item.seriesTitle, "Series", MAX_STEM);
    return FOLDER;
}

// The extension the service gave, if it is one the library lists (the
// service already cut it to its own list); else mp4.
function extOf(ext) {
    var e = String(ext || "").toLowerCase();
    return /^[a-z0-9]{2,5}$/.test(e) ? e : "mp4";
}

/*
 * A name for stem + "." + ext in dir that no path in taken has ("stem
 * (2).ext" and so on), whatever the case: the manager writes over a file
 * of the name it is given, and vfat does not tell cases apart.
 */
function uniqueName(dir, stem, ext, taken) {
    var have = {};
    (taken || []).forEach(function(p) { have[String(p).toLowerCase()] = true; });
    for (var i = 1; ; i++) {
        var name = stem + (i > 1 ? " (" + i + ")" : "") + "." + ext;
        if (!have[(dir + "/" + name).toLowerCase()])
            return name;
    }
}

/*
 * The subtitles to fetch with a video saved as fileName: the SubRip ones
 * (the only kind the player looks for beside a video), as [{url, name}]
 * with the names it knows them by - "film.en.srt", or "film.srt" for one
 * with no language. One per language.
 */
function subtitleFiles(fileName, subtitles) {
    var dot = fileName.lastIndexOf(".");
    var stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    var seen = {};
    var out = [];
    (subtitles || []).forEach(function(s) {
        if (!s || s.format !== "srt" || typeof s.url !== "string" || !/^https?:\/\//i.test(s.url))
            return;
        var lang = String(s.lang || "").toLowerCase().replace(/[^a-z0-9-]/g, "").substring(0, 12);
        if (seen[lang])
            return;
        seen[lang] = true;
        out.push({ url: s.url, name: stem + (lang !== "" ? "." + lang : "") + ".srt" });
    });
    return out;
}

// What the manager is asked: the link is only ever here, never kept.
function downloadArgs(url, dir, name, subscribe) {
    var args = { target: url, targetDir: dir, targetFilename: name, canHandlePause: true, autoResume: true };
    if (subscribe)
        args.subscribe = true;
    return args;
}

function bytes(v, fallback) {
    var n = typeof v === "string" && /^\d+$/.test(v) ? Number(v) : (typeof fallback === "number" && fallback > 0 ? fallback : 0);
    return isFinite(n) && n > 0 ? n : 0;
}

// {received, total} of an answer, in bytes; null for one that says neither
// (the e_ ones are whole, the others cut to 32 bits).
function amounts(reply) {
    if (!reply || (reply.e_amountReceived === undefined && reply.amountReceived === undefined))
        return null;
    return { received: bytes(reply.e_amountReceived, reply.amountReceived), total: bytes(reply.e_amountTotal, reply.amountTotal) };
}

/*
 * What an answer of the manager says of a download: "downloading" (also
 * while it waits for the network to come back: the manager goes on by
 * itself), "done", "failed" or "cancelled".
 */
function stateOf(reply) {
    if (!reply || reply.returnValue === false)
        return "failed";
    if (reply.aborted === true || reply.completionStatusCode === 12 || reply.state === "cancelled")
        return "cancelled";
    // completed only says it is over: the status says how it went.
    if (reply.completed === true || reply.state === "completed")
        return reply.completionStatusCode === 200 || reply.completionStatusCode === 206 ? "done" : "failed";
    // On its way, or interrupted (code 11): the manager picks that up again.
    return "downloading";
}

// Why it failed, for the user: the manager's start codes (errorCode, as
// text) and completion codes.
function errorOf(reply) {
    var r = reply || {};
    if (r.returnValue === false) {
        switch (String(r.errorCode)) {
        case "-3":
            return "Too many downloads are waiting already.";
        case "-4":
            return "There is not enough free space.";
        case "-6":
            return "There is no network to download over.";
        }
        if (r.errorText === "ticket_not_found")
            return "The download was lost.";
        return "The download could not be started.";
    }
    switch (r.completionStatusCode) {
    case -2:
        return "The server did not answer.";
    case -4:
    case -6:
        return "The file could not be written. Is the storage full?";
    case -5:
        return r.httpStatus === 401 || r.httpStatus === 403 ? "The server refused the download."
             : r.httpStatus === 404 ? "The server does not have this any more."
             : "The server answered with an error" + (r.httpStatus > 0 ? " (" + r.httpStatus + ")." : ".");
    }
    return "The download broke off.";
}

// 0..1 of a download, or -1 while its size is not known.
function progressOf(entry) {
    if (!entry || !(entry.total > 0))
        return -1;
    return Math.max(0, Math.min(1, entry.received / entry.total));
}

// The entries kept ({key: {ticket, title, path, state, received, total,
// error, extra}}), from the settings' JSON: only what is whole. extra is
// the tickets of the subtitles fetched beside the video.
function parseStore(json) {
    var v = null;
    try {
        v = JSON.parse(json || "{}");
    } catch (e) {
        v = null;
    }
    var out = {};
    if (!v || typeof v !== "object" || Array.isArray(v))
        return out;
    Object.keys(v).forEach(function(key) {
        var e = v[key];
        if (!e || typeof e !== "object" || ["queued", "downloading", "done", "failed"].indexOf(e.state) < 0)
            return;
        out[key] = { ticket: typeof e.ticket === "number" && e.ticket > 0 ? e.ticket : 0,
                     title: typeof e.title === "string" ? e.title : "",
                     path: typeof e.path === "string" && e.path.charAt(0) === "/" ? e.path : "",
                     state: e.state,
                     received: e.received > 0 ? e.received : 0, total: e.total > 0 ? e.total : 0,
                     error: typeof e.error === "string" ? e.error : "",
                     extra: (Array.isArray(e.extra) ? e.extra : []).filter(function(t) { return typeof t === "number" && t > 0; }) };
    });
    return out;
}

/*
 * What can be done with an item of a source, given its download (stateOf
 * of the store, "" for none): "download", "stop", "delete" (one that is
 * there: whatever its source can do now), or "" - nothing for a source that
 * cannot, a folder or a live channel.
 */
function actionFor(source, item, state) {
    if (state === "done")
        return "delete";
    if (!source || !source.features || source.features.download !== true)
        return "";
    if (!item || item.playable !== true || item.kind === "live")
        return "";
    if (state === "queued" || state === "downloading")
        return "stop";
    return "download";
}
