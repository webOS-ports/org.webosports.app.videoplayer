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
import QtQuick.Controls
import QtQuick.Controls.LuneOS 2.0
import QtCore as Core

import Eos.Window 0.1
import LunaNext.Common 0.1
import LuneOS.Service 1.0
import LuneOS.System 1.0

import LuneOS.Components 1.0 as LC
import "js/Library.js" as Library
import "js/MediaSession.js" as Session
import "js/Online.js" as Online

/*
 * Videos: the videos on the device, and a player for them.
 *
 * Opened with {"target": "<path or file: URL>"} - by Files, Email, the
 * browser's downloads (appinfo.json's mimeTypes) - it plays that video;
 * with an http(s) link as the target, or {"stream": {...}} (playStream),
 * it plays that stream.
 * The video servers of the accounts (org.webosports.service.videos:
 * Jellyfin, PeerTube, UPnP/DLNA media servers) are libraries beside this
 * device's: picked in the bar under the header, browsed in BrowsePage.
 * The back gesture (an Escape key) closes the player, then the app.
 */
WebOSWindow {
    id: appWindow

    title: "Videos"
    width: Settings.displayWidth
    height: Settings.displayHeight
    visible: true
    color: "black"
    windowType: "_WEBOS_WINDOW_TYPE_CARD"

    // The settings apps' header, less of it where the screen has little to
    // spare.
    readonly property real headerHeight: (height < Units.gu(70) || width < Units.gu(50)) ? Units.gu(7.5)
                                                                                     : Units.gu(10)
    readonly property bool compact: width < Units.gu(50)
    readonly property url appIcon: Qt.resolvedUrl("../icon.png")

    // What the tests replace: the player engine, the length probe's player,
    // the folders scanned.
    property url engineSource: Qt.resolvedUrl("VideoEngine.qml")
    property url probePlayerSource: Qt.resolvedUrl("ProbePlayer.qml")
    property var scanRoots: []

    property alias prefs: preferences
    property alias resume: resumeStore
    property alias cache: mediaCache
    property alias scanner: videoScanner
    property alias probe: durationProbe
    property alias player: playerView
    property alias library: libraryPage
    property alias appMenu: appMenu
    property alias probeGuard: probeGuard
    property alias session: mediaSession
    property alias sources: videoSources
    property alias browse: browsePage
    property alias downloads: downloadStore

    // The library shown: "" for this device, else a server's sourceId.
    property string sourceId: ""
    // How far the libraries' tab row is scrolled, for both pages' bars.
    property real tabScrollX: 0
    // What plays from a server: {sourceId, item, session, siblings}, else
    // null.
    property var onlineNow: null

    // The back gesture in the library ends the app (not in the tests).
    property bool quitOnBack: true
    signal quitRequested()

    // Says what went wrong, at the top of the library, until dismissed.
    property string notice: ""
    readonly property bool active: Qt.application.state === Qt.ApplicationActive

    PreferencesModel {
        id: preferences
    }

    ResumeStore {
        id: resumeStore
    }

    MediaCache {
        id: mediaCache
    }

    VideoScanner {
        id: videoScanner
        roots: appWindow.scanRoots
        onGenerationChanged: {
            appWindow.requestLengths();
            // Opened from another app before the scan was done: now the
            // player knows the file (for its length and picture).
            if (playerView.isOpen && !playerView.fileInfo)
                playerView.fileInfo = appWindow.fileInfoFor(playerView.path);
        }
    }

    DurationProbe {
        id: durationProbe
        playerSource: appWindow.probePlayerSource
        // Asked for (preferences), and not while a video plays: it would
        // take from its decoding.
        active: preferences.readLengths && !playerView.isOpen
        onStarting: function(path) { probeGuard.mark(path); }
        onFinished: function(path) { probeGuard.mark(""); }
        onMeasured: function(key, durationMs) { mediaCache.update(key, { duration: durationMs }); }
        onFailed: function(key) { mediaCache.update(key, { failed: true }); }
    }

    /*
     * The file the probe is loading, written to disk before it is loaded:
     * a file that ends the app (a crashing decoder) is still named there at
     * the next start, and the probe is switched off then. Written with
     * setValue() and sync(), not a property, which would be saved a moment
     * later - too late in a crash.
     */
    Core.Settings {
        id: probeGuard
        location: preferences.location
        category: "probe"

        function mark(path) {
            setValue("loading", path);
            sync();
        }

        function check() {
            var crashed = String(value("loading", ""));
            if (crashed === "")
                return;
            mark("");
            preferences.readLengths = false;
            appWindow.notice = "Reading the length of “" + LC.FileLists.displayName(crashed) + "” stopped the app, so "
                    + "reading lengths is switched off. It can be switched on again in the app menu.";
        }
    }

    // The lengths not known yet, newest files first.
    function requestLengths() {
        var facts = mediaCache.all();
        var wanted = Library.sorted(videoScanner.files, "date").filter(function(f) {
            var fact = facts[Library.cacheKey(f)];
            return !fact || (!(fact.duration > 0) && !fact.failed && fact.duration !== 0);
        });
        durationProbe.request(wanted);
    }

    // Videos come and go over USB while the app is in the background: look
    // again on coming back. Going to the background pauses the video,
    // unless it is to keep playing there (preferences).
    onActiveChanged: active ? cameToFront() : wentToBackground()

    function cameToFront() {
        videoScanner.rescan();
        videoSources.refresh();
    }

    function wentToBackground() {
        if (!preferences.backgroundPlay)
            playerView.interrupt("inactive");
        playerView.saveState();
    }

    function fileInfoFor(path) {
        var files = videoScanner.files;
        for (var i = 0; i < files.length; i++) {
            if (files[i].path === path)
                return files[i];
        }
        return null;
    }

    // Plays a file: from the library, or a launch target. A link to a
    // stream on a server (http, https) is played as a stream.
    function playFile(target, options) {
        if (Library.isStreamUrl(target)) {
            playStream({ url: target }, options);
            return;
        }
        var path = LC.FileLists.localPath(target);
        if (path === "") {
            notice = "Only videos on this device can be played: " + target;
            return;
        }
        playerView.open(path, options);
        playerView.fileInfo = fileInfoFor(path);
    }

    /*
     * Plays a stream: {url (http or https), title, subtitles: [{url, label,
     * lang, format, default}], startMs, key}. key is what it is remembered
     * by (where it was left, the subtitles chosen); without one, the url.
     */
    function playStream(stream, options) {
        if (!stream || !Library.isStreamUrl(stream.url)) {
            notice = "This is not a link to a video: " + (stream && stream.url !== undefined ? stream.url : "");
            return;
        }
        options = options || {};
        var key = typeof stream.key === "string" && stream.key !== "" ? stream.key : stream.url;
        var opts = {};
        for (var k in options)
            opts[k] = options[k];
        opts.stream = stream;
        playerView.open(key, opts);
        playerView.fileInfo = null;
    }

    LunaService {
        id: service
        name: "org.webosports.app.videoplayer"
    }

    // function(uri, json, onReply, onError): one call on the bus; the tests
    // replace it.
    property var busCall: function(uri, json, onReply, onError) {
        return service.call(uri, json, onReply || function() {}, onError || function() {});
    }

    VideoSources {
        id: videoSources
        call: appWindow.busCall
        // A server gone (the account removed, the media server off): back
        // to this device.
        onGenerationChanged: {
            if (appWindow.sourceId !== "" && find(appWindow.sourceId) === null)
                appWindow.showSource("");
        }
    }

    /*
     * The servers' videos kept on this device: fetched by the system's
     * download manager into the internal storage, where the scan finds
     * them. Needs "download.operation".
     */
    DownloadStore {
        id: downloadStore
        call: appWindow.busCall
        subscribe: appWindow.busSubscribe
        sources: videoSources
        takenPaths: function() { return videoScanner.files.map(function(f) { return f.path; }); }
        // Now in the library of this device.
        onFinished: function(key, path) { videoScanner.rescan(); }
        // Gone from it again.
        onRemoved: function(key) { videoScanner.rescan(); }
        onFailed: function(key, text) {
            var e = downloadStore.entry(key);
            appWindow.notice = "“" + (e ? e.title : "") + "” could not be downloaded. " + text;
        }
    }

    // An item of a server, downloaded at the height it would play at.
    function downloadOnline(sid, item) {
        downloadStore.download(sid, item, { maxHeight: Online.maxHeightFor(pickedHeightFor(sid), streamHeight), codecs: ["h264"],
                                            audioCodecs: ["aac", "mp3"] });
    }

    // Casting to a TV (DLNA/UPnP renderers on the network, through the same
    // service). Renderers are looked for only while a video is open.
    CastController {
        id: castController
        call: appWindow.busCall
        subscribe: appWindow.busSubscribe
    }

    function showSource(id) {
        sourceId = id;
    }

    // The tallest picture to ask a server for: what the screen shows.
    readonly property int streamHeight: streamHeightFor(width, height)
    function streamHeightFor(w, h) {
        return Math.min(w, h) >= 1000 ? 1080 : 720;
    }

    /*
     * Plays an item of a server: asks the service for its link, then plays
     * that as a stream, remembered by the item (Online.itemKey). siblings
     * are the list it was in (a season's episodes), for the next and the
     * previous one. One that was downloaded plays from this device. options as playFile's ({position: 0}: from the start).
     */
    function playOnline(sid, item, siblings, options) {
        // Downloaded: the file on this device plays, with no server asked
        // (and its place kept here, as for any file of the device).
        var local = downloadStore.localPath(Online.itemKey(sid, item.id));
        if (local !== "") {
            playFile(local, options || {});
            return;
        }
        var picked = pickedHeightFor(sid);
        videoSources.resolve(sid, item.id, { maxHeight: Online.maxHeightFor(picked, streamHeight), codecs: ["h264"],
                                             audioCodecs: ["aac", "mp3"] },
                             function(r) {
            // One server video after another (the next episode): the one
            // left is stopped there.
            var prev = onlineNow;
            if (prev && prev.item.kind !== "live" && playerView.isOpen && playerView.engine && playerView.started)
                videoSources.report(Online.progressArgs(prev.sourceId, prev.item.id, playerView.engine.position,
                                                        playerView.engine.duration, "stopped", prev.session));
            onlineNow = { sourceId: sid, item: item, session: r.stream.session || null, siblings: siblings || [] };
            var ps = Online.playStreamFor(sid, item, r.stream);
            ps.picked = picked;
            playStream(ps, options || {});
        }, function(r) {
            notice = Online.errorText(r);
        });
    }

    // The kind of server a source is ("jellyfin", "youtube"): the quality
    // picked is kept for each.
    function providerOf(sid) {
        var s = videoSources.find(sid);
        return s && s.provider ? s.provider : sid;
    }

    function pickedHeightFor(sid) {
        return Online.pickedHeight(preferences.streamHeights, providerOf(sid));
    }

    /*
     * The quality picked in the player (0: Auto): kept for that kind of
     * server, and what plays asked for again at it, from where it is, with
     * the sound, subtitles and speed it had.
     */
    function chooseQuality(height) {
        var now = onlineNow;
        if (!now || !playerView.isOpen)
            return;
        preferences.streamHeights = Online.withPickedHeight(preferences.streamHeights, providerOf(now.sourceId), height);
        var e = playerView.engine;
        var options = { position: now.item.kind === "live" || !e ? 0 : e.position, rate: e ? e.rate : 1 };
        playOnline(now.sourceId, now.item, now.siblings, options);
    }

    // The next (1) or previous (-1) episode of what plays; false if none.
    function playNeighbour(step) {
        if (!onlineNow || !onlineNow.item || onlineNow.item.kind !== "episode")
            return false;
        var next = Online.neighbour(onlineNow.siblings, onlineNow.item.id, step);
        if (!next)
            return false;
        playOnline(onlineNow.sourceId, next, onlineNow.siblings);
        return true;
    }

    // The server keeps where it got to (Jellyfin's Continue Watching).
    Connections {
        target: playerView
        // Renderers are only looked for while a video is open.
        function onIsOpenChanged() {
            if (playerView.isOpen)
                castController.discover();
            else
                castController.stopDiscovery();
        }
        function onPositionReported(path, positionMs, durationMs, state) {
            var k = Online.parseKey(path);
            var now = appWindow.onlineNow;
            if (!k || !now || now.sourceId !== k.sourceId || now.item.id !== k.itemId)
                return;
            // Stopped or at its end, the server's list of what to carry on
            // with has changed: asked for again once the server has it.
            if (now.item.kind !== "live")
                videoSources.report(Online.progressArgs(k.sourceId, k.itemId, positionMs, durationMs, state, now.session),
                                    state === "stopped" || state === "ended" ? function() { videoSources.refreshContinue(); } : null);
            if (state === "stopped")
                appWindow.onlineNow = null;
        }
    }

    // function(uri, json, onReply, onError): a subscription on the bus,
    // returning the call (with cancel()); the tests replace it.
    property var busSubscribe: function(uri, json, onReply, onError) {
        return service.subscribe(uri, json, onReply || function() {}, onError || function() {});
    }

    // The media session's bus (call() and subscribe()); the tests replace it.
    property var mediaBus: service

    /*
     * The screen kept on while a video plays. Needs "display.operation".
     * Paused, ended or in the background, it is let go.
     */
    readonly property bool keepScreenOn: playerView.isOpen && !playerView.casting && playerView.engine !== null
                                         && playerView.engine.playing && active
    readonly property bool screenBlocked: screenHold.blocked

    KeepScreenOn {
        id: screenHold
        clientName: "org.webosports.app.videoplayer"
        subscribe: appWindow.busSubscribe
        active: appWindow.keepScreenOn
        onBlockedChanged: playerView.log("screen", { blocked: blocked })
    }

    /*
     * The player covers the whole screen, the status bar and the gesture
     * area too, unless its fullscreen button said otherwise (prefs); a
     * flick up from the bottom edge still leaves it. The library keeps the
     * bar.
     */
    readonly property bool fullScreen: playerView.isOpen && preferences.fullScreen
    onFullScreenChanged: playerView.log("fullscreen", { on: fullScreen })
    WindowFullScreen {
        window: appWindow
        active: appWindow.fullScreen
    }

    // A phone call starting pauses the video. Without oFono's QML module
    // (no modem) the loader stays empty.
    Loader {
        id: callWatcher
        source: Qt.resolvedUrl("CallWatcher.qml")
    }
    Connections {
        target: callWatcher.item
        ignoreUnknownSignals: true
        function onCallStarted() { playerView.interrupt("call"); }
    }

    /*
     * A media session of com.webos.service.mediacontroller while a video is
     * open: a Bluetooth headset's buttons reach the player in the background
     * too, and audiod can pause it for a call. Next and previous jump, as
     * the player's 10 s buttons do. Needs "mediacontroller.query".
     */
    MediaSession {
        id: mediaSession
        bus: appWindow.mediaBus
        appId: "org.webosports.app.videoplayer"
        active: playerView.isOpen
        playing: playerView.engine !== null && playerView.engine.playing
        title: playerView.title
        durationMs: playerView.engine !== null && !playerView.live ? playerView.engine.duration : 0
        onActionRequested: function(action) {
            playerView.log("mediaKey", { action: action });
            if (action === "play")
                playerView.play();
            else if (action === "pause")
                playerView.pause();
            else if (action === "forward") {
                // An episode goes on to the next one, anything else 10 s.
                if (!appWindow.playNeighbour(1))
                    playerView.jump(Session.JUMP_MS);
            } else if (action === "back") {
                if (!appWindow.playNeighbour(-1))
                    playerView.jump(-Session.JUMP_MS);
            }
        }
    }

    /* {"target": path} plays it; with "position" (ms), "subtitle" ("off",
     * "srt", "track:<n>"), "audioTrack" and "rate" it starts so, and with
     * "report": true it logs what happens. For tools/test-device.sh also
     * {"player": {...}} (PlayerView.command) and {"snapshot": "<png path>"},
     * a picture of the app's window drawn by the app itself, which works
     * with the screen locked ("snapshotDelay": ms, taken that much later). */
    LaunchParams {
        window: appWindow
        onLaunched: function(params) {
            if (params.player && typeof params.player === "object")
                playerView.command(params.player);
            if (typeof params.snapshot === "string" && params.snapshot.charAt(0) === "/") {
                if (typeof params.snapshotDelay === "number") {
                    snapshotTimer.path = params.snapshot;
                    snapshotTimer.interval = params.snapshotDelay;
                    snapshotTimer.restart();
                } else {
                    appWindow.snapshot(params.snapshot);
                }
            }
            var options = {
                position: typeof params.position === "number" ? params.position : undefined,
                subtitle: typeof params.subtitle === "string" ? params.subtitle : undefined,
                audioTrack: typeof params.audioTrack === "number" ? params.audioTrack : undefined,
                rate: typeof params.rate === "number" ? params.rate : undefined,
                report: params.report === true
            };
            if (params.stream && typeof params.stream === "object")
                appWindow.playStream(params.stream, options);
            else if (typeof params.target === "string" && params.target !== "")
                appWindow.playFile(params.target, options);
        }
        onAppMenuRequested: appWindow.openAppMenu()
    }

    Timer {
        id: snapshotTimer
        property string path
        onTriggered: appWindow.snapshot(path)
    }

    function snapshot(path) {
        var ok = root.grabToImage(function(result) {
            var saved = result.saveToFile(path);
            console.warn("VIDEOPLAYER " + JSON.stringify({ event: "snapshot", path: path, saved: saved }));
        });
        if (!ok)
            console.warn("VIDEOPLAYER " + JSON.stringify({ event: "snapshot", path: path, saved: false }));
    }

    // The app menu drops from the top of the window, as in every app. Only
    // over the library: the player has its own bars.
    function openAppMenu() {
        if (!playerView.isOpen)
            appMenu.popup(0, 0);
    }

    Menu {
        id: appMenu
        objectName: "appMenu"
        LuneOSMenu.appMenuStyle: true

        MenuItem {
            text: "Sort by Name"
            checkable: true
            checked: preferences.sortOrder === "name"
            onTriggered: preferences.sortOrder = "name"
        }
        MenuItem {
            text: "Sort by Date"
            checkable: true
            checked: preferences.sortOrder === "date"
            onTriggered: preferences.sortOrder = "date"
        }
        MenuItem {
            text: "Sort by Size"
            checkable: true
            checked: preferences.sortOrder === "size"
            onTriggered: preferences.sortOrder = "size"
        }
        MenuItem {
            text: "Turn Wide Videos on Tall Screens"
            checkable: true
            checked: preferences.turnLandscape
            onTriggered: preferences.turnLandscape = !preferences.turnLandscape
        }
        MenuItem {
            text: "Read Video Lengths"
            checkable: true
            checked: preferences.readLengths
            onTriggered: preferences.readLengths = !preferences.readLengths
        }
        MenuItem {
            text: "Keep Playing in Background"
            checkable: true
            checked: preferences.backgroundPlay
            onTriggered: preferences.backgroundPlay = !preferences.backgroundPlay
        }
        MenuItem {
            text: "Refresh"
            onTriggered: videoScanner.rescan()
        }
    }

    FocusScope {
        id: root
        anchors.fill: parent
        focus: true

        LibraryPage {
            id: libraryPage
            anchors.fill: parent
            visible: !playerView.isOpen && appWindow.sourceId === ""
        }

        BrowsePage {
            id: browsePage
            anchors.fill: parent
            visible: !playerView.isOpen && appWindow.sourceId !== ""
            sourceId: appWindow.sourceId
        }

        PlayerView {
            id: playerView
            anchors.fill: parent
            engineSource: appWindow.engineSource
            prefs: preferences
            resume: resumeStore
            cache: mediaCache
            cast: castController
            onClosed: root.forceActiveFocus()
            onQualityRequested: (height) => appWindow.chooseQuality(height)
        }

        // The back gesture arrives as Escape (see LunaNext.Common's
        // EventType): it closes what is open - a picker, the player, the
        // search - and then the app.
        Keys.onReleased: function(event) {
            if (event.key === Qt.Key_Escape) {
                event.accepted = true;
                if (playerView.handleBack())
                    return;
                if (appWindow.sourceId !== "" ? browsePage.handleBack() : libraryPage.handleBack())
                    return;
                appWindow.quitRequested();
                if (appWindow.quitOnBack)
                    Qt.quit();
            } else if (playerView.isOpen && event.key === Qt.Key_Space) {
                event.accepted = true;
                playerView.togglePlay();
            } else if (playerView.isOpen && event.key === Qt.Key_Left) {
                event.accepted = true;
                playerView.jump(-10000);
            } else if (playerView.isOpen && event.key === Qt.Key_Right) {
                event.accepted = true;
                playerView.jump(10000);
            }
        }
    }

    Component.onCompleted: {
        probeGuard.check();
        downloadStore.restore();
        videoScanner.rescan();
        videoSources.refresh();
    }
}
