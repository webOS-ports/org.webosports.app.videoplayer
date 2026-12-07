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

import "../../qml"
import "../../qml/js/Online.js" as Online

/*
 * CastController against a fake org.webosports.service.videos cast: the
 * findRenderers subscription and what it makes of the answers, a session
 * started on a renderer, the status read back, the controls sent to the TV,
 * and the subscriptions cancelled when it stops or a new cast starts.
 */
Item {
    id: root
    width: 100
    height: 100

    // --- the fake bus ------------------------------------------------------

    property var calls: []        // { method, payload } of every call()
    property var subs: []         // every subscription made

    function method(uri) { return uri.replace(Online.SERVICE, ""); }

    function subsFor(name) {
        return root.subs.filter(function(s) { return s.method === name && !s.cancelled; });
    }
    function sentFor(name) {
        return root.calls.filter(function(c) { return c.method === name; });
    }

    QtObject {
        id: fakeBus
        function subscribe(uri, args, onReply, onError) {
            var call = {
                method: root.method(uri), payload: JSON.parse(args), cancelled: false,
                reply: function(p) { onReply({ payload: JSON.stringify(p) }); },
                fail: function(p) { onError({ payload: JSON.stringify(p || {}) }); },
                cancel: function() { this.cancelled = true; }
            };
            root.subs.push(call);
            return call;
        }
        function call(uri, args, onReply, onError) {
            root.calls.push({ method: root.method(uri), payload: JSON.parse(args) });
            onReply({ payload: "{\"returnValue\":true}" });
        }
    }

    Component {
        id: controllerComponent
        CastController {
            call: fakeBus.call
            subscribe: fakeBus.subscribe
            retryInterval: 20
        }
    }

    TestCase {
        name: "CastController"
        when: windowShown

        property var cast: null

        function init() {
            root.calls = [];
            root.subs = [];
            cast = createTemporaryObject(controllerComponent, root);
            verify(cast);
        }

        // --- discovery ----------------------------------------------------

        function test_discovery_subscribes_and_lists_renderers() {
            cast.discover();
            var find = root.subsFor("castFindRenderers");
            compare(find.length, 1);
            compare(find[0].payload.subscribe, true);
            verify(cast.discovering);
            verify(!cast.anyRenderer);
            find[0].reply({ returnValue: true, renderers: [
                { id: "u1", name: "Living Room TV", canSeek: true },
                { id: "", name: "No id" }] });
            compare(cast.renderers.length, 1, "the one without an id is left out");
            compare(cast.renderers[0].name, "Living Room TV");
            verify(cast.anyRenderer);
            compare(cast.generation, 1);
        }

        function test_discovery_is_not_doubled() {
            cast.discover();
            cast.discover();
            compare(root.subsFor("castFindRenderers").length, 1);
        }

        function test_stop_discovery_cancels() {
            cast.discover();
            cast.stopDiscovery();
            compare(root.subsFor("castFindRenderers").length, 0, "cancelled");
            verify(!cast.discovering);
            verify(!cast.wantDiscovery);
        }

        function test_a_dropped_discovery_is_retried_while_wanted() {
            cast.discover();
            root.subsFor("castFindRenderers")[0].fail({});
            compare(cast.renderers.length, 0);
            verify(cast.wantDiscovery, "still wanted");
            tryVerify(function() { return root.subsFor("castFindRenderers").length === 1; }, 1000, "subscribes again");
        }

        function test_a_dropped_discovery_is_not_retried_once_stopped() {
            cast.discover();
            root.subsFor("castFindRenderers")[0].fail({});
            cast.stopDiscovery();
            wait(60);
            compare(root.subsFor("castFindRenderers").length, 0, "nothing retried after a stop");
        }

        // --- a session ----------------------------------------------------

        function startOn(rid) {
            var started = [];
            cast.start(rid || "u1", { url: "https://s/v.m3u8", title: "Ep", startMs: 4000 },
                       function(r) { started.push(r); }, function(r) { started.push({ failed: r }); });
            var starts = root.sentFor("castStart");
            compare(starts.length, 1);
            compare(starts[0].payload.rendererId, rid || "u1");
            compare(starts[0].payload.media.url, "https://s/v.m3u8");
            return started;
        }

        function test_start_sends_the_renderer_and_media() {
            startOn("u1");
        }

        function test_start_reply_sets_the_session() {
            // A bus whose castStart returns a session, for this test only.
            cast.call = function(uri, args, onReply) {
                root.calls.push({ method: root.method(uri), payload: JSON.parse(args) });
                if (root.method(uri) === "castStart")
                    onReply({ payload: JSON.stringify({ returnValue: true, session: "sess-1", castUrl: "http://d/c/t" }) });
                else
                    onReply({ payload: "{\"returnValue\":true}" });
            };
            var ok = [];
            cast.start("u1", { localPath: "/m/film.mkv", title: "film", startMs: 0 }, function(r) { ok.push(r); });
            compare(cast.session, "sess-1");
            verify(cast.active);
            compare(cast.rendererId, "u1");
            compare(ok.length, 1);
            compare(ok[0].castUrl, "http://d/c/t");
            var status = root.subsFor("castStatus");
            compare(status.length, 1, "a status subscription for the session");
            compare(status[0].payload.session, "sess-1");
        }

        function test_a_start_failure_shows_an_error() {
            cast.call = function(uri, args, onReply, onError) {
                root.calls.push({ method: root.method(uri), payload: JSON.parse(args) });
                onError({ payload: JSON.stringify({ returnValue: false, errorCode: "FORMAT_UNSUPPORTED" }) });
            };
            var failed = [];
            cast.start("u1", { localPath: "/m/film.mkv" }, function() {}, function(r) { failed.push(r); });
            verify(!cast.active, "no session");
            compare(cast.state, "error");
            verify(/cannot play this video/.test(cast.errorText));
            compare(failed.length, 1);
            compare(failed[0].errorCode, "FORMAT_UNSUPPORTED");
        }

        function liveSession() {
            cast.call = function(uri, args, onReply) {
                root.calls.push({ method: root.method(uri), payload: JSON.parse(args) });
                if (root.method(uri) === "castStart")
                    onReply({ payload: JSON.stringify({ returnValue: true, session: "sess-1" }) });
                else
                    onReply({ payload: "{\"returnValue\":true}" });
            };
            cast.start("u1", { url: "https://s/v", title: "Ep", startMs: 2000 }, function() {}, function() {});
            verify(cast.active);
        }

        function test_status_updates_the_engine_state() {
            liveSession();
            var status = root.subsFor("castStatus")[0];
            status.reply({ returnValue: true, session: "sess-1", state: "playing", positionMs: 5200, durationMs: 60000 });
            verify(cast.playing);
            verify(!cast.paused);
            compare(cast.position, 5200);
            compare(cast.duration, 60000);
            status.reply({ returnValue: true, session: "sess-1", state: "paused", positionMs: 6000, durationMs: 60000 });
            verify(cast.paused && !cast.playing);
            status.reply({ returnValue: true, session: "sess-1", state: "ended", positionMs: 60000, durationMs: 60000 });
            verify(cast.ended && !cast.playing);
        }

        function test_a_status_error_is_shown() {
            liveSession();
            root.subsFor("castStatus")[0].reply({ returnValue: true, session: "sess-1", state: "error", errorCode: "RENDERER_UNREACHABLE" });
            verify(/same network/.test(cast.errorText));
        }

        function test_controls_speak_to_the_tv() {
            liveSession();
            cast.pause();
            var ctl = root.sentFor("castControl");
            compare(ctl.slice(-1)[0].payload, { session: "sess-1", action: "pause" });
            cast.play();
            compare(root.sentFor("castControl").slice(-1)[0].payload.action, "play");
            cast.seek(12000);
            compare(cast.position, 12000, "the seek shows at once, before the status catches up");
            compare(root.sentFor("castControl").slice(-1)[0].payload, { session: "sess-1", action: "seek", positionMs: 12000 });
        }

        function test_stop_ends_the_session_and_cancels_status() {
            liveSession();
            var status = root.subsFor("castStatus")[0];
            cast.stop();
            compare(root.sentFor("castStop").slice(-1)[0].payload, { session: "sess-1" });
            verify(!cast.active);
            compare(cast.session, "");
            verify(status.cancelled, "the status subscription is cancelled");
            // Controls after a stop go nowhere.
            var before = root.sentFor("castControl").length;
            cast.pause();
            compare(root.sentFor("castControl").length, before);
        }

        function test_a_new_cast_cancels_the_old_status() {
            liveSession();
            var first = root.subsFor("castStatus")[0];
            cast.start("u2", { url: "https://s/w" }, function() {}, function() {});
            verify(first.cancelled, "the first session's status is cancelled");
            compare(root.subsFor("castStatus").length, 1, "only the new one is live");
            compare(cast.rendererId, "u2");
        }
    }
}
