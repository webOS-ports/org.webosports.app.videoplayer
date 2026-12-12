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
import QtTest

import "../../qml/js/Downloads.js" as Downloads
import "../../qml" as App

/*
 * Videos of the servers kept on this device: the names they are saved
 * under and what is made of the download manager's answers
 * (qml/js/Downloads.js), and the store that asks the service and the
 * manager (qml/DownloadStore.qml), with both stood in for.
 */
TestCase {
    id: test
    name: "Downloads"

    readonly property var episode: ({ id: "e2", kind: "episode", title: "The Second", seriesTitle: "Test Show", season: 1, episode: 2,
                                      playable: true })
    readonly property var film: ({ id: "m1", kind: "movie", title: "Night Train", year: 2024, playable: true })
    readonly property var canDownload: ({ features: { download: true } })

    // ---- the names -----------------------------------------------------------

    function test_names_are_safe_for_vfat() {
        compare(Downloads.safeName("AC/DC: Live? \"Yes\" <1>|2*", "x"), "AC-DC - Live 'Yes' 1-2");
        compare(Downloads.safeName("back\\slash", "x"), "back-slash");
        compare(Downloads.safeName("  ..hidden.. ", "x"), "hidden");
        compare(Downloads.safeName("...", "Video"), "Video", "never . or ..");
        compare(Downloads.safeName("", "Video"), "Video");
        compare(Downloads.safeName(undefined, "Video"), "Video");
        compare(Downloads.safeName("a\tb\nc\u0000d", "x"), "a b c d");
        compare(Downloads.safeName("../../etc/passwd", "x"), "-..-etc-passwd");
        verify(Downloads.safeName("../../etc/passwd", "x").indexOf("/") < 0);
    }

    function test_long_names_are_cut_on_whole_characters() {
        var lots = "";
        for (var i = 0; i < 300; i++)
            lots += "a";
        compare(Downloads.safeName(lots, "x").length, Downloads.MAX_STEM);
        // 😀 is two units: a cut in the middle of one drops it.
        var s = Downloads.safeName("abcd😀", "x", 5);
        compare(s, "abcd");
        compare(Downloads.safeName("abc😀", "x", 5), "abc😀");
        compare(Downloads.safeName("abcd. efgh", "x", 6), "abcd", "no dot or space left at the cut");
    }

    function test_an_episode_is_named_by_its_show_and_number() {
        compare(Downloads.stemOf(episode), "Test Show - S01E02 - The Second");
        compare(Downloads.stemOf({ kind: "episode", title: "Pilot", seriesTitle: "Show", episode: 12 }), "Show - E12 - Pilot");
        compare(Downloads.stemOf({ kind: "episode", title: "Pilot", seriesTitle: "Show" }), "Show - Pilot");
        compare(Downloads.stemOf({ kind: "episode", title: "Pilot" }), "Pilot", "no show known");
        compare(Downloads.stemOf(film), "Night Train (2024)");
        compare(Downloads.stemOf({ kind: "movie", title: "No Year" }), "No Year");
        compare(Downloads.stemOf({ kind: "video", title: "Clip: one", year: 2020 }), "Clip - one");
        compare(Downloads.stemOf(null), "Video");
        compare(Downloads.folderOf(episode), "/media/internal/Videos/Test Show");
        compare(Downloads.folderOf({ kind: "episode", title: "x", seriesTitle: "A/B: C" }), "/media/internal/Videos/A-B - C");
        compare(Downloads.folderOf(film), "/media/internal/Videos");
        compare(Downloads.folderOf({ kind: "episode", title: "x", seriesTitle: ".." }), "/media/internal/Videos/Series");
    }

    function test_extensions() {
        compare(Downloads.extOf("mkv"), "mkv");
        compare(Downloads.extOf("MKV"), "mkv");
        compare(Downloads.extOf(undefined), "mp4");
        compare(Downloads.extOf("../x"), "mp4");
        compare(Downloads.extOf("m"), "mp4");
    }

    function test_a_name_no_file_has_whatever_the_case() {
        var dir = "/media/internal/Videos";
        compare(Downloads.uniqueName(dir, "Night Train (2024)", "mkv", []), "Night Train (2024).mkv");
        compare(Downloads.uniqueName(dir, "Night Train (2024)", "mkv", [dir + "/night train (2024).MKV"]), "Night Train (2024) (2).mkv");
        compare(Downloads.uniqueName(dir, "a", "mp4", [dir + "/a.mp4", dir + "/a (2).mp4", "/media/internal/videos/A (3).mp4"]), "a (4).mp4");
        compare(Downloads.uniqueName(dir, "a", "mp4", ["/elsewhere/a.mp4"]), "a.mp4");
    }

    function test_subtitles_the_player_finds_beside_the_video() {
        compare(Downloads.subtitleFiles("Night Train (2024).mkv", [
            { url: "https://s/1.srt", format: "srt", lang: "eng" },
            { url: "https://s/2.vtt", format: "vtt", lang: "nl" },
            { url: "https://s/3.srt", format: "srt", lang: "eng" },
            { url: "https://s/4.srt", format: "srt" },
            { url: "file:///etc/passwd", format: "srt", lang: "de" },
            { url: "https://s/5.srt", format: "srt", lang: "../PT-br" }]),
                [{ url: "https://s/1.srt", name: "Night Train (2024).eng.srt" },
                 { url: "https://s/4.srt", name: "Night Train (2024).srt" },
                 { url: "https://s/5.srt", name: "Night Train (2024).pt-br.srt" }]);
        compare(Downloads.subtitleFiles("a.mp4", undefined), []);
    }

    // ---- the manager's answers ---------------------------------------------------

    function test_what_the_manager_is_asked() {
        compare(Downloads.downloadArgs("https://s/v.mkv?ApiKey=k", "/media/internal/Videos", "a.mkv", true),
                { target: "https://s/v.mkv?ApiKey=k", targetDir: "/media/internal/Videos", targetFilename: "a.mkv",
                  canHandlePause: true, autoResume: true, subscribe: true });
        verify(Downloads.downloadArgs("https://s/a.srt", "/d", "a.srt", false).subscribe === undefined);
    }

    function test_states() {
        compare(Downloads.stateOf({ returnValue: true, ticket: 7, target: "/media/internal/Videos/a.mkv", subscribed: true }), "downloading");
        compare(Downloads.stateOf({ returnValue: true, ticket: 7, e_amountReceived: "10", e_amountTotal: "100" }), "downloading");
        compare(Downloads.stateOf({ returnValue: true, ticket: 7, completed: true, completionStatusCode: 200, interrupted: false, aborted: false }), "done");
        compare(Downloads.stateOf({ returnValue: true, completed: true, completionStatusCode: 206 }), "done", "one that was picked up again");
        compare(Downloads.stateOf({ returnValue: true, completed: true, completionStatusCode: -5, httpStatus: 404 }), "failed",
                "completed only says it is over");
        compare(Downloads.stateOf({ returnValue: true, completed: false, interrupted: true, completionStatusCode: 11 }), "downloading",
                "the manager goes on when the network is back");
        compare(Downloads.stateOf({ returnValue: true, completed: false, interrupted: true, completionStatusCode: -2 }), "downloading");
        compare(Downloads.stateOf({ returnValue: true, aborted: true, completed: false, completionStatusCode: 12 }), "cancelled");
        compare(Downloads.stateOf({ returnValue: false, errorCode: "-4", errorText: "start returned with an error code" }), "failed");
        compare(Downloads.stateOf(null), "failed");
        // From the manager's history (downloadStatusQuery).
        compare(Downloads.stateOf({ returnValue: true, state: "completed", completed: true, completionStatusCode: 200 }), "done");
        compare(Downloads.stateOf({ returnValue: true, state: "cancelled" }), "cancelled");
        compare(Downloads.stateOf({ returnValue: true, state: "interrupted" }), "downloading");
        compare(Downloads.stateOf({ returnValue: true, state: "running" }), "downloading");
    }

    function test_amounts_are_the_whole_numbers() {
        compare(Downloads.amounts({ amountReceived: 705032704, e_amountReceived: "5000000000", amountTotal: 0, e_amountTotal: "8000000000" }),
                { received: 5000000000, total: 8000000000 });
        compare(Downloads.amounts({ amountReceived: 10, amountTotal: 20 }), { received: 10, total: 20 });
        compare(Downloads.amounts({ e_amountReceived: "x", e_amountTotal: "-1" }), { received: 0, total: 0 });
        compare(Downloads.amounts({ ticket: 1 }), null);
        compare(Downloads.progressOf({ received: 50, total: 200 }), 0.25);
        compare(Downloads.progressOf({ received: 300, total: 200 }), 1);
        compare(Downloads.progressOf({ received: 50, total: 0 }), -1);
        compare(Downloads.progressOf(undefined), -1);
    }

    function test_errors_say_why() {
        compare(Downloads.errorOf({ returnValue: false, errorCode: "-4" }), "There is not enough free space.");
        compare(Downloads.errorOf({ returnValue: false, errorCode: "-6" }), "There is no network to download over.");
        compare(Downloads.errorOf({ returnValue: false, errorCode: "-3" }), "Too many downloads are waiting already.");
        compare(Downloads.errorOf({ returnValue: false, errorText: "ticket_not_found" }), "The download was lost.");
        compare(Downloads.errorOf({ returnValue: false }), "The download could not be started.");
        compare(Downloads.errorOf({ completed: true, completionStatusCode: -5, httpStatus: 403 }), "The server refused the download.");
        compare(Downloads.errorOf({ completed: true, completionStatusCode: -5, httpStatus: 404 }), "The server does not have this any more.");
        compare(Downloads.errorOf({ completed: true, completionStatusCode: -5, httpStatus: 500 }), "The server answered with an error (500).");
        compare(Downloads.errorOf({ completed: true, completionStatusCode: -6 }), "The file could not be written. Is the storage full?");
        compare(Downloads.errorOf({ completed: true, completionStatusCode: -1 }), "The download broke off.");
    }

    function test_what_is_kept_is_checked() {
        compare(Downloads.parseStore("not json"), {});
        compare(Downloads.parseStore("[1]"), {});
        compare(Downloads.parseStore(JSON.stringify({
            a: { ticket: 3, title: "A", path: "/media/internal/Videos/a.mkv", state: "done", received: 5, total: 5, error: "" },
            b: { state: "weird" }, c: null,
            d: { ticket: "x", path: "relative", state: "downloading", url: "https://s/?token" } })),
                { a: { ticket: 3, title: "A", path: "/media/internal/Videos/a.mkv", state: "done", received: 5, total: 5, error: "", extra: [] },
                  d: { ticket: 0, title: "", path: "", state: "downloading", received: 0, total: 0, error: "", extra: [] } });
        // The subtitles' tickets: numbers only.
        compare(Downloads.parseStore(JSON.stringify({ a: { ticket: 3, state: "done", extra: [4, "5", -1, null, 6] } })).a.extra, [4, 6]);
    }

    function test_what_the_menu_offers() {
        compare(Downloads.actionFor(canDownload, film, ""), "download");
        compare(Downloads.actionFor(canDownload, film, "failed"), "download");
        compare(Downloads.actionFor(canDownload, film, "queued"), "stop");
        compare(Downloads.actionFor(canDownload, film, "downloading"), "stop");
        compare(Downloads.actionFor(canDownload, film, "done"), "delete");
        // One that is there can be deleted whatever its server does now.
        compare(Downloads.actionFor({ features: { download: false } }, film, "done"), "delete");
        compare(Downloads.actionFor(null, film, "done"), "delete");
        compare(Downloads.actionFor({ features: { download: false } }, film, ""), "");
        compare(Downloads.actionFor({ features: {} }, film, ""), "");
        compare(Downloads.actionFor(null, film, ""), "");
        compare(Downloads.actionFor(canDownload, { id: "s", kind: "show", playable: false }, ""), "");
        compare(Downloads.actionFor(canDownload, { id: "l", kind: "live", playable: true }, ""), "");
    }

    // ---- the store -------------------------------------------------------------------

    property var calls: []
    property var subs: []
    property var resolves: []
    property var files: ({})
    property var finishedWith: []
    property var failedWith: []
    property var removedWith: []

    readonly property QtObject fakeSources: QtObject {
        function resolveDownload(sourceId, itemId, prefer, onReply, onError) {
            test.resolves.push({ sourceId: sourceId, itemId: itemId, prefer: prefer, reply: onReply, fail: onError });
        }
    }

    Component {
        id: storeComponent
        App.DownloadStore {
            sources: test.fakeSources
            call: function(uri, json, onReply, onError) {
                test.calls.push({ method: uri.split("/").pop(), uri: uri, args: JSON.parse(json),
                                  reply: function(p) { onReply({ payload: JSON.stringify(p) }); },
                                  fail: function() { onError({ payload: "{}" }); } });
            }
            subscribe: function(uri, json, onReply, onError) {
                var s = { method: uri.split("/").pop(), uri: uri, args: JSON.parse(json), cancelled: false,
                          reply: function(p) { onReply({ payload: JSON.stringify(p) }); },
                          fail: function(p) { onError({ payload: JSON.stringify(p || {}) }); } };
                test.subs.push(s);
                return { cancel: function() { s.cancelled = true; } };
            }
            exists: function(path) { return test.files[path] === true; }
            takenPaths: function() { return Object.keys(test.files); }
            onFinished: function(key, path) { test.finishedWith.push([key, path]); }
            onFailed: function(key, text) { test.failedWith.push([key, text]); }
            onRemoved: function(key) { test.removedWith.push(key); }
        }
    }

    function init() {
        calls = [];
        subs = [];
        resolves = [];
        files = ({});
        finishedWith = [];
        failedWith = [];
        removedWith = [];
    }

    function newStore(kept) {
        var s = createTemporaryObject(storeComponent, test);
        verify(s);
        s._kept.list = kept === undefined ? "{}" : JSON.stringify(kept);
        s.restore();
        return s;
    }

    readonly property string filmKey: "videos:acc-jf/m1"
    readonly property string link: "https://jf.example/Videos/m1/stream?static=true&ApiKey=secret-token"

    function test_a_download_from_asking_to_the_file() {
        var s = newStore();
        s.download("acc-jf", film, { maxHeight: 720 });
        compare(s.stateOf(filmKey), "queued");
        compare(resolves.length, 1);
        compare([resolves[0].sourceId, resolves[0].itemId, resolves[0].prefer.maxHeight], ["acc-jf", "m1", 720]);
        s.download("acc-jf", film, {});
        compare(resolves.length, 1, "asked once");
        resolves[0].reply({ download: { url: link, ext: "mkv", subtitles: [{ url: "https://jf.example/s.srt?ApiKey=secret-token", format: "srt", lang: "en" }] } });
        compare(subs.length, 1);
        compare(subs[0].uri, "luna://com.webos.service.downloadmanager/download");
        compare(subs[0].args, { target: link, targetDir: "/media/internal/Videos", targetFilename: "Night Train (2024).mkv",
                                canHandlePause: true, autoResume: true, subscribe: true });
        compare(calls.map(function(c) { return [c.method, c.args.targetFilename, c.args.targetDir]; }),
                [["download", "Night Train (2024).en.srt", "/media/internal/Videos"]], "its subtitles beside it");
        calls[0].reply({ returnValue: true, ticket: 42, subscribed: false });
        compare(s.entry(filmKey).extra, [42]);
        subs[0].reply({ returnValue: true, ticket: 41, url: link, target: "/media/internal/Videos/Night Train (2024).mkv", subscribed: true });
        compare(s.stateOf(filmKey), "downloading");
        compare(s.entry(filmKey).ticket, 41);
        compare(s.progressOf(filmKey), -1, "no size yet");
        var before = s.revision;
        subs[0].reply({ returnValue: true, ticket: 41, amountReceived: 250, e_amountReceived: "250", amountTotal: 1000, e_amountTotal: "1000" });
        compare(s.progressOf(filmKey), 0.25);
        verify(s.revision > before, "the tiles hear of it");
        // The network away: the manager waits and goes on.
        subs[0].reply({ returnValue: true, ticket: 41, completionStatusCode: 11, interrupted: true, completed: false, aborted: false,
                        target: "/media/internal/Videos/.Night Train (2024).mkv" });
        compare(s.stateOf(filmKey), "downloading");
        compare(s.localPath(filmKey), "", "not there yet");
        verify(!subs[0].cancelled);
        files["/media/internal/Videos/Night Train (2024).mkv"] = true;
        subs[0].reply({ returnValue: true, ticket: 41, completionStatusCode: 200, httpStatus: 200, interrupted: false, completed: true,
                        aborted: false, target: "/media/internal/Videos/Night Train (2024).mkv", e_amountReceived: "1000", e_amountTotal: "1000" });
        compare(s.stateOf(filmKey), "done");
        compare(finishedWith, [[filmKey, "/media/internal/Videos/Night Train (2024).mkv"]]);
        compare(s.localPath(filmKey), "/media/internal/Videos/Night Train (2024).mkv");
        verify(subs[0].cancelled, "nothing more to hear");
        // Kept, and never with the link or its token.
        compare(JSON.parse(s._kept.list)[filmKey], { ticket: 41, title: "Night Train", path: "/media/internal/Videos/Night Train (2024).mkv",
                                                    state: "done", received: 1000, total: 1000, error: "", extra: [42] });
        verify(s._kept.list.indexOf("secret-token") < 0);
        verify(s._kept.list.indexOf("https://") < 0);
        // The file removed since (over USB): not downloaded any more.
        files = ({});
        compare(s.localPath(filmKey), "");
        compare(s.stateOf(filmKey), "");
    }

    // On the devices LunaNext.Common has a Settings singleton (the stand-in
    // here has none): beside it QtCore's must be named by its import, or
    // the store, and main.qml with it, does not load. Seen on a Q25.
    function test_the_settings_are_qtcores() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", Qt.resolvedUrl("../../qml/DownloadStore.qml"), false);
        xhr.send();
        var text = xhr.responseText;
        verify(text.length > 0, "read");
        verify(/^import LunaNext\.Common /m.test(text));
        verify(!/^import QtCore\s*$/m.test(text), "QtCore imported under a name");
        verify(!/[^.\w]Settings\s*\{/.test(text), "no bare Settings element");
    }

    // Delete Download: the manager removes the file by its ticket, and the
    // subtitles' by theirs; refused, the download stays.
    function test_a_download_is_deleted_through_the_manager() {
        var path = "/media/internal/Videos/Night Train (2024).mkv";
        files[path] = true;
        var kept = {};
        kept[filmKey] = { ticket: 41, title: "Night Train", path: path, state: "done", received: 9, total: 9, error: "", extra: [42, 43] };
        var s = newStore(kept);
        var said = [];
        s.remove(filmKey, function(text) { said.push(text); });
        compare(calls.map(function(c) { return [c.uri, c.args]; }),
                [["luna://com.webos.service.downloadmanager/deleteDownloadedFile", { ticket: 41 }]]);
        compare(s.stateOf(filmKey), "done", "until the manager has said");
        // Refused: kept, and said.
        calls[0].reply({ returnValue: false, ticket: 41, errorText: "requested download record not found" });
        compare(s.stateOf(filmKey), "done");
        compare(said, ["The file could not be removed (requested download record not found)."]);
        compare(removedWith, []);
        compare(calls.length, 1, "its subtitles are left too");
        // No answer at all (the method not allowed): kept as well.
        s.remove(filmKey, function(text) { said.push(text); });
        calls[1].fail();
        compare(s.stateOf(filmKey), "done");
        compare(said.length, 2);
        // Taken: the subtitles follow, and it is forgotten.
        s.remove(filmKey, function(text) { said.push(text); });
        calls[2].reply({ returnValue: true, ticket: 41 });
        compare(calls.slice(3).map(function(c) { return [c.method, c.args.ticket]; }),
                [["deleteDownloadedFile", 42], ["deleteDownloadedFile", 43]]);
        compare(s.stateOf(filmKey), "");
        compare(removedWith, [filmKey]);
        compare(said.length, 2);
        compare(JSON.parse(s._kept.list), {});
    }

    function test_only_a_download_that_is_there_is_deleted() {
        var s = newStore();
        s.download("acc-jf", film, {});
        resolves[0].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        subs[0].reply({ returnValue: true, ticket: 41, target: "/media/internal/Videos/Night Train (2024).mkv" });
        s.remove(filmKey);
        s.remove("videos:acc-jf/none");
        compare(calls.length, 0);
        compare(s.stateOf(filmKey), "downloading");
        // One from before tickets were kept: said, not guessed at.
        files["/media/internal/Videos/a.mkv"] = true;
        var s2 = newStore({ "videos:a/b": { ticket: 0, title: "A", path: "/media/internal/Videos/a.mkv", state: "done" } });
        var said = "";
        s2.remove("videos:a/b", function(text) { said = text; });
        compare(calls.length, 0);
        verify(said.indexOf("Files") > 0, said);
        compare(s2.stateOf("videos:a/b"), "done");
    }

    function test_an_episode_goes_in_its_shows_folder_under_a_free_name() {
        files["/media/internal/Videos/Test Show/test show - s01e02 - the second.MP4"] = true;
        var s = newStore();
        s.download("acc-jf", episode, {});
        resolves[0].reply({ download: { url: link, ext: "mp4", subtitles: [] } });
        compare([subs[0].args.targetDir, subs[0].args.targetFilename],
                ["/media/internal/Videos/Test Show", "Test Show - S01E02 - The Second (2).mp4"]);
        compare(calls.length, 0);
        // Another under way has its name already, though no file yet.
        s.download("acc-other", episode, {});
        resolves[1].reply({ download: { url: link, ext: "mp4", subtitles: [] } });
        compare(subs[1].args.targetFilename, "Test Show - S01E02 - The Second (3).mp4");
    }

    function test_the_service_says_no() {
        var s = newStore();
        s.download("acc-jf", film, {});
        resolves[0].fail({ returnValue: false, errorCode: "NOT_SUPPORTED", errorText: "This video can only be streamed." });
        compare(s.stateOf(filmKey), "failed");
        compare(failedWith, [[filmKey, "This server cannot do that."]]);
        compare(subs.length, 0);
        // Failed is asked again.
        s.download("acc-jf", film, {});
        compare(s.stateOf(filmKey), "queued");
        compare(resolves.length, 2);
    }

    function test_the_manager_says_no_or_the_server_does() {
        var s = newStore();
        s.download("acc-jf", film, {});
        resolves[0].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        subs[0].reply({ returnValue: false, errorCode: "-4", errorText: "start returned with an error code", subscribed: false });
        compare(s.stateOf(filmKey), "failed");
        compare(failedWith, [[filmKey, "There is not enough free space."]]);
        s.download("acc-jf", film, {});
        resolves[1].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        subs[1].reply({ returnValue: true, ticket: 9, target: "/media/internal/Videos/Night Train (2024).mkv" });
        subs[1].reply({ returnValue: true, ticket: 9, completionStatusCode: -5, httpStatus: 403, interrupted: false, completed: true, aborted: false });
        compare(s.stateOf(filmKey), "failed");
        compare(failedWith[1], [filmKey, "The server refused the download."]);
        compare(s.localPath(filmKey), "");
        // No bus at all (the manager is not there).
        s.download("acc-jf", film, {});
        resolves[2].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        subs[2].fail({});
        compare(failedWith[2], [filmKey, "The download could not be started."]);
    }

    function test_stopping() {
        var s = newStore();
        // While the service is asked: nothing reaches the manager.
        s.download("acc-jf", film, {});
        s.stop(filmKey);
        compare(s.stateOf(filmKey), "");
        resolves[0].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        compare(subs.length, 0);
        // Under way: by its ticket.
        s.download("acc-jf", film, {});
        resolves[1].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        subs[0].reply({ returnValue: true, ticket: 5, target: "/media/internal/Videos/Night Train (2024).mkv" });
        s.stop(filmKey);
        compare(calls.map(function(c) { return [c.method, c.args.ticket]; }), [["cancelDownload", 5]]);
        compare(s.stateOf(filmKey), "");
        verify(subs[0].cancelled);
        compare(failedWith, [], "stopping is no failure");
        // Before the manager answered: its answer is waited for, and stopped by.
        s.download("acc-jf", film, {});
        resolves[2].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        s.stop(filmKey);
        compare(s.stateOf(filmKey), "");
        verify(!subs[1].cancelled, "still listening for the ticket");
        subs[1].reply({ returnValue: true, ticket: 6, target: "/media/internal/Videos/Night Train (2024).mkv" });
        compare(calls.map(function(c) { return [c.method, c.args.ticket]; }), [["cancelDownload", 5], ["cancelDownload", 6]]);
        verify(subs[1].cancelled);
        compare(s.stateOf(filmKey), "");
        // The manager's own word that one was cancelled (from elsewhere).
        s.download("acc-jf", film, {});
        resolves[3].reply({ download: { url: link, ext: "mkv", subtitles: [] } });
        subs[2].reply({ returnValue: true, ticket: 7, target: "/x" });
        subs[2].reply({ returnValue: true, ticket: 7, aborted: true, completed: false, interrupted: false, completionStatusCode: 12 });
        compare(s.stateOf(filmKey), "");
        // A done one is not stopped.
        s.stop("videos:none/x");
    }

    function test_after_a_restart_the_manager_is_asked() {
        files["/media/internal/Videos/there.mkv"] = true;
        var s = newStore({
            "videos:a/done": { ticket: 1, title: "Done", path: "/media/internal/Videos/there.mkv", state: "done", received: 9, total: 9, error: "" },
            "videos:a/gone": { ticket: 2, title: "Gone", path: "/media/internal/Videos/gone.mkv", state: "done", received: 9, total: 9, error: "" },
            "videos:a/going": { ticket: 3, title: "Going", path: "/media/internal/Videos/going.mkv", state: "downloading", received: 1, total: 9, error: "" },
            "videos:a/finished": { ticket: 4, title: "Finished", path: "/media/internal/Videos/fin.mkv", state: "downloading", received: 1, total: 9, error: "" },
            "videos:a/lost": { ticket: 5, title: "Lost", path: "/media/internal/Videos/lost.mkv", state: "downloading", received: 1, total: 9, error: "" },
            "videos:a/never": { ticket: 0, title: "Never", path: "", state: "queued", received: 0, total: 0, error: "" },
            "videos:a/failed": { ticket: 0, title: "Failed", path: "", state: "failed", received: 0, total: 0, error: "x" } });
        compare(s.stateOf("videos:a/done"), "done");
        compare(s.stateOf("videos:a/gone"), "", "its file was removed");
        compare(s.stateOf("videos:a/never"), "", "never reached the manager");
        compare(s.stateOf("videos:a/failed"), "failed");
        compare(subs.map(function(x) { return [x.method, x.args.ticket, x.args.subscribe]; }),
                [["downloadStatusQuery", 3, true], ["downloadStatusQuery", 4, true], ["downloadStatusQuery", 5, true]]);
        // Still running: its place, then the end as for any.
        subs[0].reply({ returnValue: true, ticket: 3, url: "https://s/?t", amountReceived: 3, e_amountReceived: "3", amountTotal: 9, e_amountTotal: "9", subscribed: true });
        compare(s.stateOf("videos:a/going"), "downloading");
        compare(s.entry("videos:a/going").received, 3);
        subs[0].reply({ returnValue: true, ticket: 3, completionStatusCode: 200, completed: true, interrupted: false, aborted: false,
                        target: "/media/internal/Videos/going.mkv" });
        compare(s.stateOf("videos:a/going"), "done");
        // Finished while the app was closed: from the manager's history.
        subs[1].reply({ returnValue: true, ticket: 4, state: "completed", completed: true, completionStatusCode: 200, interrupted: false,
                        aborted: false, target: "/media/internal/Videos/fin.mkv", e_amountReceived: "9", e_amountTotal: "9", subscribed: true });
        compare(s.stateOf("videos:a/finished"), "done");
        compare(finishedWith.map(function(f) { return f[0]; }), ["videos:a/going", "videos:a/finished"]);
        // The manager does not know it any more.
        subs[2].reply({ returnValue: false, subscribed: false, errorText: "ticket_not_found", ticket: 5 });
        compare(s.stateOf("videos:a/lost"), "failed");
        compare(failedWith, [["videos:a/lost", "The download was lost."]]);
    }

    function test_a_download_the_manager_gave_up_after_its_own_restart() {
        var s = newStore({ "videos:a/x": { ticket: 8, title: "X", path: "/media/internal/Videos/x.mkv", state: "downloading",
                                           received: 1, total: 9, error: "" } });
        // The manager marks what ran when it stopped as cancelled.
        subs[0].reply({ returnValue: true, ticket: 8, state: "cancelled", target: "/media/internal/Videos/.x.mkv", subscribed: true });
        compare(s.stateOf("videos:a/x"), "", "to be downloaded again");
    }
}
