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

import "js/Online.js" as Online
import "js/Cast.js" as Cast

/*
 * Casting to a TV over org.webosports.service.videos' cast methods. The
 * app is the control point; a TV (a DLNA/UPnP MediaRenderer) pulls and
 * plays. Two jobs:
 *
 *   discovery - while a video is open, a findRenderers subscription keeps
 *     the renderers list current (SSDP alive/byebye on the service's side);
 *     the player shows the cast button only while there is one.
 *   a session - start() hands one renderer a stream or a file, a status
 *     subscription brings back where it got to, control() drives it, and
 *     stop() ends it. While a session is on, this object stands in for the
 *     player's engine: play(), pause(), seek() and the read state the bars
 *     show all speak to the TV instead of a local MediaPlayer.
 *
 * The bus is call()/subscribe() (the app wires them to its LunaService; the
 * tests replace them), the same pair VideoSources and MediaSession take.
 */
QtObject {
    id: cast

    // function(uri, json, onReply, onError) and the subscribe() variant that
    // returns a call with cancel(); the tests replace them.
    property var call: null
    property var subscribe: null

    // ---- discovery ----------------------------------------------------------

    // The renderers on the network (Cast.parseRenderers), freshest answer.
    property var renderers: []
    readonly property bool anyRenderer: Cast.hasRenderers(renderers)
    // The app wants renderers found (a video is open): stays on across a
    // dropped subscription so it is retried, off only when the app says so.
    property bool wantDiscovery: false
    readonly property bool discovering: _find !== null
    // Bumped on every renderers answer, for views that keep their place.
    property int generation: 0
    property int retryInterval: 5000

    property var _find: null

    function discover() {
        wantDiscovery = true;
        if (!subscribe || _find)
            return;
        _find = subscribe(Online.SERVICE + "castFindRenderers", JSON.stringify({ subscribe: true }),
                          _onRenderers, _onFindError);
    }

    function stopDiscovery() {
        wantDiscovery = false;
        _findRetry.stop();
        if (_find && _find.cancel)
            _find.cancel();
        _find = null;
    }

    function _onRenderers(message) {
        var reply = _parse(message);
        if (!reply || reply.returnValue === false) {
            _onFindError(reply);
            return;
        }
        renderers = Cast.parseRenderers(reply);
        generation++;
    }

    function _onFindError(reply) {
        if (_find && _find.cancel)
            _find.cancel();
        _find = null;
        renderers = [];
        generation++;
        if (wantDiscovery)
            _findRetry.restart();
    }

    property Timer _findRetry: Timer {
        interval: cast.retryInterval
        onTriggered: cast.discover()
    }

    // ---- a session: standing in for the engine ------------------------------

    property string rendererId: ""
    property string session: ""
    readonly property bool active: session !== ""

    // The engine-facing read state, from the status subscription.
    property string state: ""
    property bool playing: false
    property bool paused: false
    property bool loading: false
    property bool ended: false
    property bool seekable: true
    property int position: 0
    property int duration: 0
    property string errorText: ""

    /*
     * The rest of the engine's interface (qml/VideoEngine.qml), so the
     * player can host a cast where it hosts the local MediaPlayer. Nothing
     * is drawn or decoded on the device while casting: there is no picture,
     * no frames, no tracks to pick (the TV chooses its own audio and
     * subtitle tracks), and no picture to grab. The player hides its video
     * output and these pickers while a cast is on.
     */
    property int framesShown: 0
    property bool hasVideo: false
    property bool hasAudio: false
    property size videoSize: Qt.size(0, 0)
    readonly property rect contentRect: Qt.rect(0, 0, 0, 0)
    property var audioTracks: []
    property var subtitleTracks: []
    property string subtitleText: ""
    property int activeAudioTrack: 0
    property int activeSubtitleTrack: -1
    property real rate: 1.0
    property bool fill: false
    property bool countFrames: false
    function grabPicture(path, size, done) { if (done) done(false); }

    property var _status: null

    // media is Cast.streamMedia(...) or Cast.fileMedia(...). onFail(reply) is
    // called with the service's error (Cast.errorText) when the TV will not
    // take it.
    function start(rid, media, onStarted, onFail) {
        if (!call || !media) {
            if (onFail)
                onFail({ errorCode: "CAST_FAILED" });
            return;
        }
        _endSession();
        rendererId = rid;
        session = "";
        state = "buffering";
        loading = true;
        playing = false;
        paused = false;
        ended = false;
        errorText = "";
        position = media.startMs > 0 ? media.startMs : 0;
        duration = 0;
        seekable = media.live !== true;
        call(Online.SERVICE + "castStart", JSON.stringify({ rendererId: rid, media: media }),
             function(message) {
                 var reply = _parse(message);
                 if (reply && reply.returnValue === true && typeof reply.session === "string" && reply.session !== "") {
                     session = reply.session;
                     _watchStatus();
                     if (onStarted)
                         onStarted(reply);
                 } else {
                     _fail(reply, onFail);
                 }
             },
             function(message) { _fail(_parse(message), onFail); });
    }

    function _fail(reply, onFail) {
        errorText = Cast.errorText(reply || {});
        state = "error";
        loading = false;
        playing = false;
        rendererId = "";
        if (onFail)
            onFail(reply || {});
    }

    function _watchStatus() {
        if (!subscribe || session === "")
            return;
        _status = subscribe(Online.SERVICE + "castStatus", JSON.stringify({ subscribe: true, session: session }),
                            function(message) { cast._applyStatus(_parse(message)); },
                            function(message) { cast._applyStatus({ state: "error", errorCode: "CAST_FAILED" }); });
    }

    function _applyStatus(reply) {
        if (!reply)
            return;
        var s = Cast.engineState(reply);
        state = s.state;
        playing = s.playing;
        paused = s.paused;
        loading = s.loading;
        ended = s.ended;
        position = s.position;
        if (s.duration > 0)
            duration = s.duration;
        errorText = s.errorText;
    }

    // Drive the TV. positionMs only for "seek".
    function control(action, positionMs) {
        if (!call || session === "")
            return;
        var args = { session: session, action: action };
        if (positionMs !== undefined)
            args.positionMs = Math.round(positionMs);
        call(Online.SERVICE + "castControl", JSON.stringify(args), function() {}, function() {});
    }

    function stop() {
        if (call && session !== "")
            call(Online.SERVICE + "castStop", JSON.stringify({ session: session }), function() {}, function() {});
        _endSession();
    }

    function _endSession() {
        if (_status && _status.cancel)
            _status.cancel();
        _status = null;
        session = "";
        rendererId = "";
        state = "";
        playing = false;
        paused = false;
        loading = false;
        ended = false;
        position = 0;
        duration = 0;
        errorText = "";
    }

    // The engine's small interface, so the player can drive a cast like a
    // local MediaPlayer.
    function play() {
        if (ended)
            seek(0);
        control("play");
    }
    function pause() { control("pause"); }
    function seek(ms) { position = Math.max(0, ms); control("seek", position); }

    function _parse(message) {
        if (!message || message.payload === undefined)
            return null;
        try {
            return JSON.parse(message.payload);
        } catch (e) {
            return null;
        }
    }

    Component.onDestruction: {
        stopDiscovery();
        stop();
    }
}
