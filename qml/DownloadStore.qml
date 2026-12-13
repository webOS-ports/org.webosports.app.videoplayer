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

import QtQuick
import QtCore as Core
import LunaNext.Common 0.1
import LuneOS.Components 1.0

import "js/Downloads.js" as Downloads
import "js/Online.js" as Online

/*
 * The videos of the servers kept on this device. The service gives the
 * link of a video as one file (resolveDownload); the system's download
 * manager fetches it into the internal storage, where the library finds
 * it - with the app closed too, and going on by itself after the network
 * was away.
 *
 * entries is what is kept of each, by the item's key (Online.itemKey):
 * {ticket, title, path, state, received, total, error, extra}, state "queued"
 * (asked for, the manager has not said yet), "downloading", "done" or
 * "failed". It is kept in the app's settings - never the link, which
 * carries the server's sign-in. After a start the manager is asked how
 * each one that was under way has done (restore()).
 *
 * The bus is call()/subscribe(), as VideoSources and CastController take
 * them; the tests replace them.
 */
QtObject {
    id: store

    property var call: null
    property var subscribe: null
    // The servers, for the link (VideoSources).
    property var sources: null
    // function(path): is the file there. The tests replace it.
    property var exists: function(path) { return FileUtils.exists(path); }
    // function(): the paths of the videos on the device (the library's),
    // so a download gets a name none of them has.
    property var takenPaths: function() { return []; }

    property var entries: ({})
    // Bumped on every change, for the tiles' bindings.
    property int revision: 0

    // A download is there, at path; or it failed, with what to say.
    signal finished(string key, string path)
    signal failed(string key, string text)
    // A download's file was removed from the device.
    signal removed(string key)

    property Core.Settings _kept: Core.Settings {
        location: AppFiles.preferencesFile("org.webosports.app.videoplayer")
        category: "downloads"
        property string list: "{}"
    }
    // The open subscriptions, by key, and the names downloads under way
    // have taken (they are not in the library yet).
    property var _subs: ({})

    // For the calls whose answer changes nothing.
    function _nothing() {
    }

    function _changed() {
        _kept.list = JSON.stringify(entries);
        revision++;
    }

    function entry(key) {
        return entries[key] || null;
    }

    // "", "queued", "downloading", "done" or "failed".
    function stateOf(key) {
        var e = entries[key];
        return e ? e.state : "";
    }

    function progressOf(key) {
        return Downloads.progressOf(entries[key]);
    }

    // The file of a download that is done and still there, else "". One
    // that was removed since (over USB, in Files) is forgotten.
    function localPath(key) {
        var e = entries[key];
        if (!e || e.state !== "done" || e.path === "")
            return "";
        if (exists && !exists(e.path)) {
            forget(key);
            return "";
        }
        return e.path;
    }

    function forget(key) {
        if (!entries[key])
            return;
        _drop(key);
        delete entries[key];
        _changed();
    }

    function _drop(key) {
        var s = _subs[key];
        delete _subs[key];
        if (s && s.cancel)
            s.cancel();
    }

    function _parse(message) {
        try {
            return JSON.parse(message.payload) || {};
        } catch (e) {
            return {};
        }
    }

    function _taken() {
        var paths = takenPaths ? takenPaths().slice() : [];
        for (var k in entries) {
            if (entries[k].path !== "")
                paths.push(entries[k].path);
        }
        return paths;
    }

    /*
     * Downloads an item of a server: asks the service for its file, then
     * the manager to fetch it. prefer as for playing (the picture height
     * for the servers that have a choice).
     */
    function download(sourceId, item, prefer) {
        var key = Online.itemKey(sourceId, item.id);
        var state = stateOf(key);
        if (state === "queued" || state === "downloading" || !sources || !subscribe)
            return;
        var mine = { ticket: 0, title: Online.titleOf(item), path: "", state: "queued", received: 0, total: 0, error: "", extra: [] };
        entries[key] = mine;
        _changed();
        sources.resolveDownload(sourceId, item.id, prefer, function(r) {
            // Stopped, or asked again, while the service was asked.
            if (entries[key] !== mine)
                return;
            var d = r.download || {};
            var dir = Downloads.folderOf(item);
            var name = Downloads.uniqueName(dir, Downloads.stemOf(item), Downloads.extOf(d.ext), _taken());
            mine.path = dir + "/" + name;
            _changed();
            _subs[key] = subscribe(Downloads.MANAGER + "download", JSON.stringify(Downloads.downloadArgs(d.url, dir, name, true)),
                                   function(message) { store._update(key, mine, store._parse(message)); },
                                   function(message) { store._update(key, mine, Object.assign(store._parse(message), { returnValue: false })); });
            // Its SubRip subtitles beside it; without them the video still plays.
            if (call) {
                Downloads.subtitleFiles(name, d.subtitles).forEach(function(s) {
                    // Its ticket is kept, to remove the file with the video.
                    call(Downloads.MANAGER + "download", JSON.stringify(Downloads.downloadArgs(s.url, dir, s.name, false)), function(message) {
                        var r = store._parse(message);
                        if (r.returnValue !== false && r.ticket > 0 && entries[key] === mine) {
                            mine.extra.push(r.ticket);
                            store._changed();
                        }
                    }, _nothing);
                });
            }
        }, function(r) {
            if (entries[key] !== mine)
                return;
            _fail(key, Online.errorText(r));
        });
    }

    function _fail(key, text) {
        var e = entries[key];
        if (!e)
            return;
        _drop(key);
        e.state = "failed";
        e.error = text;
        e.ticket = 0;
        _changed();
        failed(key, text);
    }

    // An answer of the manager for the download `mine` of key.
    function _update(key, mine, reply) {
        if (entries[key] !== mine) {
            // Stopped before the manager gave its ticket: stopped there now.
            if (reply.returnValue !== false && reply.ticket > 0 && call && mine.ticket === 0) {
                mine.ticket = reply.ticket;
                call(Downloads.MANAGER + "cancelDownload", JSON.stringify({ ticket: reply.ticket }), _nothing, _nothing);
            }
            if (mine.late && mine.late.cancel)
                mine.late.cancel();
            mine.late = null;
            return;
        }
        if (reply.ticket > 0)
            mine.ticket = reply.ticket;
        var amounts = Downloads.amounts(reply);
        if (amounts) {
            mine.received = amounts.received;
            if (amounts.total > 0)
                mine.total = amounts.total;
        }
        switch (Downloads.stateOf(reply)) {
        case "done":
            _drop(key);
            mine.state = "done";
            // The name it ended up with (the first answer's, without the
            // "." it is written under).
            if (typeof reply.target === "string" && reply.target.charAt(0) === "/")
                mine.path = reply.target;
            if (mine.total > 0)
                mine.received = mine.total;
            _changed();
            finished(key, mine.path);
            return;
        case "failed":
            _fail(key, Downloads.errorOf(reply));
            return;
        case "cancelled":
            forget(key);
            return;
        }
        mine.state = "downloading";
        _changed();
    }

    // Stops a download that is asked for or under way; what it wrote goes
    // (the manager removes it).
    function stop(key) {
        var e = entries[key];
        if (!e || (e.state !== "queued" && e.state !== "downloading"))
            return;
        if (e.ticket > 0 && call) {
            call(Downloads.MANAGER + "cancelDownload", JSON.stringify({ ticket: e.ticket }), _nothing, _nothing);
        } else if (_subs[key]) {
            // Asked of the manager, not answered yet: its answer is waited
            // for, as only that has the ticket to stop it by.
            e.late = _subs[key];
            delete _subs[key];
        }
        forget(key);
    }

    /*
     * Removes a download that is there from the device: the manager
     * removes the file it fetched (deleteDownloadedFile, by its ticket),
     * and the subtitles fetched beside it. onError(text) when it would
     * not; the download is then kept.
     */
    function remove(key, onError) {
        var e = entries[key];
        if (!e || e.state !== "done" || !call)
            return;
        if (!(e.ticket > 0)) {
            if (onError)
                onError("This download cannot be removed here. Remove its file in Files.");
            return;
        }
        call(Downloads.MANAGER + "deleteDownloadedFile", JSON.stringify({ ticket: e.ticket }), function(message) {
            var r = store._parse(message);
            if (r.returnValue !== true) {
                if (onError)
                    onError(typeof r.errorText === "string" && r.errorText !== "" ? "The file could not be removed (" + r.errorText + ")."
                                                                                   : "The file could not be removed.");
                return;
            }
            (e.extra || []).forEach(function(t) {
                call(Downloads.MANAGER + "deleteDownloadedFile", JSON.stringify({ ticket: t }), _nothing, _nothing);
            });
            if (entries[key] === e)
                forget(key);
            removed(key);
        }, function(message) {
            if (onError)
                onError("The file could not be removed.");
        });
    }

    /*
     * At the start: what was kept, and how the downloads that were under
     * way have done since - the manager is asked for each, and tells of
     * the rest as it goes. One that was never handed to it is gone, and a
     * finished one whose file was removed since is forgotten.
     */
    function restore() {
        entries = Downloads.parseStore(_kept.list);
        Object.keys(entries).forEach(function(key) {
            var e = entries[key];
            if (e.state === "done") {
                if (e.path === "" || (exists && !exists(e.path)))
                    delete entries[key];
            } else if (e.state !== "failed") {
                if (!(e.ticket > 0) || !subscribe) {
                    delete entries[key];
                    return;
                }
                _subs[key] = subscribe(Downloads.MANAGER + "downloadStatusQuery", JSON.stringify({ ticket: e.ticket, subscribe: true }),
                                       function(message) { store._update(key, e, store._parse(message)); },
                                       function(message) { store._update(key, e, Object.assign(store._parse(message), { returnValue: false })); });
            }
        });
        _changed();
    }
}
