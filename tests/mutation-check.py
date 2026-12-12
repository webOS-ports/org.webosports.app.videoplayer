#!/usr/bin/env python3
"""Breaks the app one way at a time and checks that a test catches it.

Each mutation replaces one piece of text in one file, runs the QML test
file that should notice (tools/run-tests.sh's environment, one screen),
and puts the file back. A mutation that leaves every test passing is a
hole in the tests and makes this script fail.

    python3 -I tests/mutation-check.py [path to luneos-components]

MUTATIONS_MATCHING=<words> runs only the mutations whose description has
those words in it.
"""
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LC = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "luneos-components")

# (what it breaks, file, text, replacement, test file, profile)
MUTATIONS = [
    # Quality: the picture height picked in the player, per kind of server.
    ('quality: heights not sorted', 'qml/js/Online.js', '}).sort(function(a, b) { return b - a; });', '});', 'online', None),
    ('quality: duplicate heights kept', 'qml/js/Online.js', 'h <= 0 || Math.floor(h) !== h || seen[h])', 'h <= 0 || Math.floor(h) !== h)', 'online', None),
    ('quality: one height is a choice', 'qml/js/Online.js', 'if (!heights || heights.length < 2)\n        return [];', 'if (!heights || heights.length < 1)\n        return [];', 'online', None),
    ('quality: Auto not forgotten', 'qml/js/Online.js', '    else\n        delete v[provider];', '', 'online', None),
    ('quality: the pick not asked for', 'qml/main.qml', '{ maxHeight: Online.maxHeightFor(picked, streamHeight),', '{ maxHeight: streamHeight,', 'ui::Ui::test_quality_is_picked_per_kind_of_server', None),
    ('quality: kept for every server', 'qml/main.qml', 'return s && s.provider ? s.provider : sid;', 'return "all";', 'ui::Ui::test_quality_is_picked_per_kind_of_server', None),
    ('quality: switched from the start', 'qml/main.qml', 'position: now.item.kind === "live" || !e ? 0 : e.position', 'position: 0', 'ui::Ui::test_quality_is_picked_per_kind_of_server', None),
    ('quality: the speed lost on a switch', 'qml/main.qml', ', rate: e ? e.rate : 1 };', ' };', 'ui::Ui::test_quality_is_picked_per_kind_of_server', None),
    ('quality: button without a choice', 'qml/PlayerView.qml', 'visible: view.hasQualities\n', 'visible: true\n', 'ui::Ui::test_quality_is_picked_per_kind_of_server', None),
    ('quality: the pick not kept', 'qml/main.qml', 'preferences.streamHeights = Online.withPickedHeight(', 'void Online.withPickedHeight(', 'ui::Ui::test_quality_is_picked_per_kind_of_server', None),
    # Downloads: videos of the servers kept on the device.
    ('downloads: a refused file counts as done', 'qml/js/Downloads.js', 'return reply.completionStatusCode === 200 || reply.completionStatusCode === 206 ? "done" : "failed";', 'return "done";', 'downloads', None),
    ('downloads: over is taken for done', 'qml/js/Downloads.js', 'if (reply.completed === true || reply.state === "completed")', 'if (reply.completed !== undefined || reply.state === "completed")', 'downloads', None),
    ('downloads: a name a file already has', 'qml/js/Downloads.js', 'if (!have[(dir + "/" + name).toLowerCase()])', 'if (true)', 'downloads', None),
    ('downloads: names with the case told apart', 'qml/js/Downloads.js', '(taken || []).forEach(function(p) { have[String(p).toLowerCase()] = true; });', '(taken || []).forEach(function(p) { have[String(p)] = true; });', 'downloads', None),
    ('downloads: a path in a name', 'qml/js/Downloads.js', '        .replace(/[\\/\\\\|]/g, "-")\n', '', 'downloads', None),
    ('downloads: half a character at the cut', 'qml/js/Downloads.js', '            cut--;\n', '', 'downloads', None),
    ('downloads: WebVTT fetched as a sidecar', 'qml/js/Downloads.js', 'if (!s || s.format !== "srt" || typeof', 'if (!s || typeof', 'downloads', None),
    ('downloads: sizes cut to 32 bits', 'qml/js/Downloads.js', 'received: bytes(reply.e_amountReceived, reply.amountReceived), total: bytes(reply.e_amountTotal, reply.amountTotal)', 'received: bytes(undefined, reply.amountReceived), total: bytes(undefined, reply.amountTotal)', 'downloads', None),
    ('downloads: the link kept with the entry', 'qml/DownloadStore.qml', '            mine.path = dir + "/" + name;\n', '            mine.path = dir + "/" + name;\n            mine.url = d.url;\n', 'downloads', None),
    ('downloads: stopped before its ticket, left running', 'qml/DownloadStore.qml', '            e.late = _subs[key];\n            delete _subs[key];\n', '', 'downloads', None),
    ('downloads: a removed file still counts', 'qml/DownloadStore.qml', '        if (exists && !exists(e.path)) {\n            forget(key);\n            return "";\n        }\n', '', 'downloads', None),
    ('downloads: one never handed over kept at the start', 'qml/DownloadStore.qml', 'if (!(e.ticket > 0) || !subscribe) {', 'if (false) {', 'downloads', None),
    ('downloads: asked twice', 'qml/DownloadStore.qml', 'if (state === "queued" || state === "downloading" || !sources || !subscribe)', 'if (!sources || !subscribe)', 'downloads', None),
    ('downloads: the stream plays though the file is here', 'qml/main.qml', '        if (local !== "") {\n            playFile(local, options || {});\n            return;\n        }\n', '', 'ui::Ui::test_a_video_of_a_server_is_downloaded_and_plays_from_the_device', None),
    ('downloads: the library not scanned for a new one', 'qml/main.qml', 'onFinished: function(key, path) { videoScanner.rescan(); }', 'onFinished: function(key, path) { }', 'ui::Ui::test_a_video_of_a_server_is_downloaded_and_plays_from_the_device', None),
    ('downloads: a failure not said', 'qml/main.qml', '            appWindow.notice = "“" + (e ? e.title : "") + "” could not be downloaded. " + text;\n', '', 'ui::Ui::test_stopping_a_download_and_one_that_fails', None),
    ('downloads: not picked up at the start', 'qml/main.qml', '        downloadStore.restore();\n', '', 'ui::Ui::test_downloads_under_way_are_picked_up_at_the_start', None),
    ('downloads: offered where a server only streams', 'qml/BrowsePage.qml', '        if (Downloads.actionFor(page.source, item, item ? page.downloadStateOf(item) : "") === "")\n            return;\n', '', 'ui::Ui::test_a_server_that_only_streams_has_no_download', None),
    ('downloads: the Settings of LunaNext taken for QtCore\'s', 'qml/DownloadStore.qml', 'import QtCore as Core\n', 'import QtCore\n', 'downloads', None),
    ('downloads: no Delete Download in the menu', 'qml/BrowsePage.qml', 'enabled: itemMenu.action === "delete"', 'enabled: false', 'ui::Ui::test_a_downloaded_video_is_deleted', None),
    ('downloads: the library not scanned after a delete', 'qml/main.qml', 'onRemoved: function(key) { videoScanner.rescan(); }', 'onRemoved: function(key) { }', 'ui::Ui::test_a_downloaded_video_is_deleted', None),
    ('downloads: a refused delete forgets the download', 'qml/DownloadStore.qml', '            if (r.returnValue !== true) {', '            if (false) {', 'downloads', None),
    ('downloads: the subtitles left when the video is deleted', 'qml/DownloadStore.qml', '            (e.extra || []).forEach(function(t) {', '            [].forEach(function(t) {', 'downloads', None),
    ('downloads: deleting one still under way', 'qml/DownloadStore.qml', 'if (!e || e.state !== "done" || !call)', 'if (!e || !call)', 'downloads', None),
    ('downloads: no bar on the tile', 'qml/components/OnlineTile.qml', 'visible: tile.downloadState === "downloading" && tile.downloadProgress >= 0', 'visible: false', 'ui::Ui::test_a_video_of_a_server_is_downloaded_and_plays_from_the_device', None),
    ('downloads: an episode held does nothing', 'qml/BrowsePage.qml', '                    onPressAndHold: page.openItemMenu(modelData, show.episodes)\n', '', 'ui::Ui::test_episodes_download_into_their_shows_folder', None),
    # Videos from servers. (The sources are asked for at the start and on
    # coming to the front; a test window comes to the front at once, so
    # dropping either alone is not seen, and is not listed.)
    ('server: ended reported at 0', 'qml/js/Online.js', 'var at = state === "ended" && durationMs > 0 ? durationMs : Math.max(0, Math.round(positionMs));', 'var at = Math.max(0, Math.round(positionMs));', 'online', None),
    ('live: a channel resumes like a film', 'qml/js/Online.js', '    if (item && item.kind === "live")\n        return', '    if (false)\n        return', 'online', None),
    ('live: the seek bar shown', 'qml/PlayerView.qml', '                    visible: !view.live\n                    enabled: view.canSeek', '                    enabled: view.canSeek', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: the time left shown', 'qml/PlayerView.qml', '                    objectName: "remainingLabel"\n                    visible: !view.live\n', '                    objectName: "remainingLabel"\n', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: no LIVE label', 'qml/PlayerView.qml', 'text: view.live ? "\\u25CF LIVE"', 'text: false ? ""', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: jumps and seeks allowed', 'qml/PlayerView.qml', 'engine.seekable && started && !live', 'engine.seekable && started', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: a launch seek allowed', 'qml/PlayerView.qml', 'if (typeof c.seek === "number" && engine && !live)', 'if (typeof c.seek === "number" && engine)', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: speeds allowed', 'qml/PlayerView.qml', '                    enabled: !view.live\n', '', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: remembered on the device', 'qml/PlayerView.qml', 'if (!isOpen || !started || !resume || !engine || live)', 'if (!isOpen || !started || !resume || !engine)', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: reported to the server', 'qml/main.qml', '            if (now.item.kind !== "live")\n                videoSources.report', '            if (true)\n                videoSources.report', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: reported when left for another', 'qml/main.qml', 'if (prev && prev.item.kind !== "live" && playerView.isOpen', 'if (prev && playerView.isOpen', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: a length for the headset', 'qml/main.qml', 'playerView.engine !== null && !playerView.live ? playerView.engine.duration : 0', 'playerView.engine !== null ? playerView.engine.duration : 0', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('live: started at a remembered place', 'qml/PlayerView.qml', 'var at = live ? 0 : opts.position', 'var at = opts.position', 'ui::Ui::test_a_live_channel_has_nothing_to_seek_keep_or_report', None),
    ('server: one section still behind a tile', 'qml/BrowsePage.qml', 'if (entry.sections.length === 1 && sid === sourceId', 'if (false && entry.sections.length === 1 && sid === sourceId', 'ui::Ui::test_a_media_server_folder_and_no_search', None),
    ('server: one section opened under the home', 'qml/BrowsePage.qml', '                stack = [list];\n                loadMore(list);', '                push(list);\n                loadMore(list);', 'ui::Ui::test_a_media_server_folder_and_no_search', None),
    ('tabs: dash label on one line', 'qml/components/SourceBar.qml', '.replace(" – ", "\\n")', '', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: captions shrink to fit again', 'qml/components/SourceBar.qml', '                        font.weight: tab.checked ? Font.Bold : Font.Normal', '                        font.weight: tab.checked ? Font.Bold : Font.Normal\n                        fontSizeMode: Text.HorizontalFit', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: one line only', 'qml/components/SourceBar.qml', 'maximumLineCount: 2', 'maximumLineCount: 1', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: the dark platform bar', 'qml/components/SourceBar.qml', '    background: AppHeader {\n        objectName: "sourceBarBackground"', '    property Item _unused: AppHeader {\n        objectName: "sourceBarBackground"', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: a grey of its own, not the header', 'qml/components/SourceBar.qml', '    background: AppHeader {\n        objectName: "sourceBarBackground"\n        enabled: false\n    }', '    background: Rectangle {\n        objectName: "sourceBarBackground"\n        color: "#e3e3e3"\n    }', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: blue on every tab', 'qml/components/SourceBar.qml', '                    visible: tab.checked\n', '                    visible: true\n', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('flick: the tab row snaps', 'qml/components/SourceBar.qml', 'snapMode: ListView.NoSnap', 'snapMode: ListView.SnapToItem', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('flick: the tab row at Qt\'s speed', 'qml/components/SourceBar.qml', '        maximumFlickVelocity: Math.max(width, 1) * 8\n        flickDeceleration: Math.max(width, 1) * 1.5\n', '', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('tabs: white captions on the light bar', 'qml/components/SourceBar.qml', 'color: tab.checked ? "#ffffff" : bar.captionColor', 'color: "#ffffff"', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: white device icon on the light bar', 'qml/components/SourceBar.qml', 'var icon = String(tab.checked && tab.modelData.selectedIcon', 'var icon = String(tab.modelData.selectedIcon', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('flick: Qt default cap on the home', 'qml/BrowsePage.qml', '            id: home\n            // Qt', '            id: home\n            maximumFlickVelocity: 2500\n            // Qt', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('sources: nothing shown before the answer', 'qml/VideoSources.qml', '            fromCache = list.length > 0;', '            list = []; fromCache = false;', 'ui::Ui::test_the_servers_shown_at_once_from_the_last_time', None),
    ('sources: answer not kept', 'qml/VideoSources.qml', '            fromCache = false;\n            _keep(list);\n            errorText = "";', '            fromCache = false;\n            errorText = "";', 'ui::Ui::test_the_servers_shown_at_once_from_the_last_time', None),
    ('sources: kept after the service is gone', 'qml/VideoSources.qml', '            fromCache = false;\n            _keep(list);\n            loading = false;', '            fromCache = false;\n            loading = false;', 'ui::Ui::test_the_servers_shown_at_once_from_the_last_time', None),
    ('sources: everything kept', 'qml/VideoSources.qml', '        _kept.list = JSON.stringify(l.map(function(s) {', '        _kept.list = JSON.stringify(l.map(function(s) { return Object.assign({ token: "t" }, s);', 'ui::Ui::test_the_servers_shown_at_once_from_the_last_time', None),
    ('tabs: icon centred with its caption', 'qml/components/SourceBar.qml', '                    anchors.top: parent.top\n                    anchors.topMargin: Units.gu(0.4)', '                    anchors.verticalCenter: parent.verticalCenter', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('tabs: each bar scrolled on its own', 'qml/components/SourceBar.qml', '        v.contentX = v.originX + Math.max(0, Math.min(scrollX, v.contentWidth - v.width));\n', '', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('tabs: picked tab not brought into view', 'qml/components/SourceBar.qml', '        v.positionViewAtIndex(currentIndex, ListView.Contain);\n', '', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('tabs: scroll not shared', 'qml/components/SourceBar.qml', '        function onMovementEnded() { bar.scrolled(bar.contentItem.contentX - bar.contentItem.originX); }', '        function onMovementEnded() {}', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('tabs: the platform blue', 'qml/components/SourceBar.qml', 'readonly property color selectedTop: "#306ba3"', 'readonly property color selectedTop: "#4585b8"', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: caption not Messaging grey', 'qml/components/SourceBar.qml', 'readonly property color captionColor: "#333333"', 'readonly property color captionColor: "#2a2929"', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: bar height for one line of caption', 'qml/components/SourceBar.qml', '+ 2 * captionMetrics.height', '+ captionMetrics.height', 'ui::Ui::test_tabs_keep_their_place_and_their_icons_in_line', None),
    ('server: progress without the session', 'qml/js/Online.js', '        args.session = session;', '', 'online', None),
    ('server: neighbour does not skip folders', 'qml/js/Online.js', '                if (items[j].playable)\n                    return items[j];', '                return items[j];', 'online', None),
    ('server: watched shows no full bar', 'qml/js/Online.js', '    if (p.watched)\n        return 1;', '', 'online', None),
    ('server: bus error codes shown raw', 'qml/js/Online.js', 'if (typeof code !== "string" || code === "")', 'if (!code)', 'online', None),
    ('server: repeats kept when paging', 'qml/js/Online.js', '        if (!seen[add[j].id]) {', '        if (true) {', 'online', None),
    ('server: parseKey splits at the last slash', 'qml/js/Online.js', 'var slash = rest.indexOf("/");', 'var slash = rest.lastIndexOf("/");', 'online', None),
    ('server: libraries left below the rows', 'qml/js/Online.js', 'return all.filter(function(s) { return s.layout === "grid"; })\n              .concat(all.filter(function(s) { return s.layout === "row"; }));', 'return all;', 'online', None),
    ('tabs: the full name in the tab', 'qml/components/SourceBar.qml', 'return String(t.label || t.name || "")', 'return String(t.name || "")', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: no name without a label', 'qml/components/SourceBar.qml', 'return String(t.label || t.name || "")', 'return String(t.label || "")', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: the lit tab does not follow the library', 'qml/components/SourceBar.qml', '    onCurrentChanged: follow()\n', '', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('tabs: a tab given its height and shifted up', 'qml/components/SourceBar.qml', '            implicitHeight: bar.availableHeight\n', '            height: bar.height\n', 'ui::Ui::test_servers_are_libraries_beside_the_device', None),
    ('server: the list asked twice at the start', 'qml/VideoSources.qml', '        if (loading && Date.now() - _askedAt < 10000)\n            return;\n', '', 'ui::Ui::test_without_the_service_there_is_no_bar', None),
    ('server: a big screen asks for 720 lines', 'qml/main.qml', 'return Math.min(w, h) >= 1000 ? 1080 : 720;', 'return 720;', 'ui::Ui::test_a_library_pages_and_plays_with_progress_for_the_server', None),
    ('server: episode title without the show', 'qml/js/Online.js', 'if (item.kind === "episode" && item.seriesTitle) {', 'if (false) {', 'online', None),
    ('server: libraries load at once', 'qml/BrowsePage.qml', '                if (s.layout === "row")\n                    loadRow(entry, s.id);', '                loadRow(entry, s.id);', 'ui::Ui::test_servers_are_libraries_beside_the_device', 'mindphone'),
    ('server: no next page', 'qml/BrowsePage.qml', '                if (atYEnd && entry)\n                    page.loadMore(entry);', '', 'ui::Ui::test_a_library_pages_and_plays_with_progress_for_the_server', 'mindphone'),
    ('server: pages after the last', 'qml/BrowsePage.qml', '            entry.done = !entry.cursor;', '            entry.done = false;', 'ui::Ui::test_a_library_pages_and_plays_with_progress_for_the_server', 'mindphone'),
    ('server: searches pile up', 'qml/BrowsePage.qml', '                    if (page.current && page.current.kind === "list" && page.current.query !== undefined)\n                        page.pop();', '', 'ui::Ui::test_search_on_the_server', 'mindphone'),
    ('server: back leaves the app from a server', 'qml/BrowsePage.qml', '        if (sourceId !== "") {\n            appWindow.showSource("");\n            return true;\n        }', '', 'ui::Ui::test_servers_are_libraries_beside_the_device', 'mindphone'),
    ('server: a show opens as a list', 'qml/BrowsePage.qml', '        } else if (item.kind === "show") {\n            openShow(item);', '        } else if (false) {', 'ui::Ui::test_a_show_opens_on_its_seasons_and_plays_on', 'mindphone'),
    ('server: the season picked ignored', 'qml/BrowsePage.qml', '            if (entry.season !== season)\n                return;\n            entry.episodes', '            entry.episodes', 'ui::Ui::test_a_show_opens_on_its_seasons_and_plays_on', 'mindphone'),
    ('server: progress not reported', 'qml/main.qml', '                videoSources.report(Online.progressArgs(k.sourceId, k.itemId, positionMs, durationMs, state, now.session),\n                                    state === "stopped" || state === "ended" ? function() { videoSources.refreshContinue(); } : null);', '', 'ui::Ui::test_a_library_pages_and_plays_with_progress_for_the_server', 'mindphone'),
    # The device's page with the servers: one Continue Watching, search on them too.
    ('continue: not asked again after a stop', 'qml/main.qml', 'state === "stopped" || state === "ended" ? function() { videoSources.refreshContinue(); } : null', 'null', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: every source asked', 'qml/VideoSources.qml', 'var ids = _withFeature("continueWatching");', 'var ids = list.map(function(s) { return s.sourceId; });', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: not asked with the list', 'qml/VideoSources.qml', '    onGenerationChanged: refreshContinue()', '', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: not by time', 'qml/LibraryPage.qml', '            merged.sort(function(a, b) { return b.at - a.at; });', '', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: no limit', 'qml/LibraryPage.qml', 'm < merged.length && m < limit;', 'm < merged.length;', 'ui::Ui::test_continue_watching_shows_eight', 'mindphone'),
    ('continue: servers left out', 'qml/LibraryPage.qml', '            var away = appWindow.sources.continueItems;', '            var away = [];', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: a server row plays as a file', 'qml/LibraryPage.qml', '        if (!row.online) {', '        if (true) {', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: no server named', 'qml/LibraryPage.qml', 'details: [label, left || Online.detailsOf(it)]', 'details: [left || Online.detailsOf(it)]', 'ui::Ui::test_continue_watching_is_the_device_and_the_servers_by_time', 'mindphone'),
    ('continue: a server row can be forgotten', 'qml/LibraryPage.qml', 'enabled: videoMenu.row !== null && !videoMenu.row.online && appWindow', 'enabled: videoMenu.row !== null && appWindow', 'ui::Ui::test_a_server_row_menu_has_no_forgetting', 'mindphone'),
    ('continue: no way to its server', 'qml/LibraryPage.qml', '            onTriggered: appWindow.showSource(videoMenu.row.sourceId)', '            onTriggered: {}', 'ui::Ui::test_a_server_row_menu_has_no_forgetting', 'mindphone'),
    ('search: servers not asked', 'qml/LibraryPage.qml', '        onTriggered: page.searchServers()', '        onTriggered: {}', 'ui::Ui::test_search_also_asks_the_servers', 'mindphone'),
    ('search: servers that cannot search asked', 'qml/VideoSources.qml', 'var ids = _withFeature("search");', 'var ids = list.map(function(s) { return s.sourceId; });', 'ui::Ui::test_search_also_asks_the_servers', 'mindphone'),
    ('search: a typed-over answer shown', 'qml/LibraryPage.qml', '            // Typed on since: the answer for an older text is not shown.\n            if (searchField.text.trim() !== q)\n                return;', '', 'ui::Ui::test_a_server_search_typed_over_is_not_shown', 'mindphone'),
    ('search: still searching with no text', 'qml/LibraryPage.qml', '            page.onlineSearching = q !== "" && page.serversSearch;', '            page.onlineSearching = page.serversSearch;', 'ui::Ui::test_a_server_search_typed_over_is_not_shown', 'mindphone'),
    ('search: a show found plays', 'qml/LibraryPage.qml', '        if (it.playable) {\n            appWindow.playOnline', '        if (true) {\n            appWindow.playOnline', 'ui::Ui::test_a_show_found_opens_on_its_server', 'mindphone'),
    ('search: a show opens on this device', 'qml/LibraryPage.qml', '            appWindow.showSource(row.sourceId);\n            appWindow.browse.activate(it, []);', '            appWindow.browse.activate(it, []);', 'ui::Ui::test_a_show_found_opens_on_its_server', 'mindphone'),
    ('server: the episode left not stopped', 'qml/main.qml', '            if (prev && prev.item.kind !== "live" && playerView.isOpen && playerView.engine && playerView.started)', '            if (false)', 'ui::Ui::test_a_show_opens_on_its_seasons_and_plays_on', 'mindphone'),
    ('server: headset next always jumps', 'qml/main.qml', '                if (!appWindow.playNeighbour(1))', '                if (true)', 'ui::Ui::test_a_show_opens_on_its_seasons_and_plays_on', 'mindphone'),
    ('server: resolve errors not shown', 'qml/main.qml', '            notice = Online.errorText(r);', '', 'ui::Ui::test_errors_say_what_to_do', 'mindphone'),
    ('server: a gone server stays shown', 'qml/main.qml', '            if (appWindow.sourceId !== "" && find(appWindow.sourceId) === null)', '            if (false)', 'ui::Ui::test_a_server_gone_goes_back_to_the_device', 'mindphone'),
    ('server: bar shown with no servers', 'qml/components/SourceBar.qml', '    visible: sources.length > 0', '    visible: true', 'ui::Ui::test_without_the_service_there_is_no_bar', 'mindphone'),
    ("WebVTT voice tags shown", "qml/js/Subtitles.js", "    s = s.replace(/<[^>]*>/g, \"\");\n    s = s.replace(/\\u0001",
     "    s = s.replace(/\\u0001", "subtitles", None),
    ("WebVTT cue times read without hours", "qml/js/Subtitles.js", "var hours = m[1] === undefined ? 0 : parseInt(m[1], 10);",
     "var hours = 0;", "subtitles", None),
    ("WebVTT read as SubRip", "qml/js/Subtitles.js", "? parseVtt(text) : parseSrt(text)", "? parseSrt(text) : parseSrt(text)",
     "subtitles", None),
    ("ftp taken for a stream", "qml/js/Library.js", "return /^https?:\\/\\/", "return /^(?:https?|ftp):\\/\\/", "library", None),
    ("a stream gets a file's time-out", "qml/PlayerView.qml",
     "return streaming ? Playback.streamLoadTimeoutMs : Playback.loadTimeoutMs;", "return Playback.loadTimeoutMs;",
     "ui::Ui::test_a_slow_stream_gets_longer_to_start", "mindphone"),
    ("the server's position ignored", "qml/PlayerView.qml",
     ": (stream && stream.startMs > 0 ? stream.startMs : 0));", ": 0);",
     "ui::Ui::test_a_stream_with_its_subtitles_and_server_position", "mindphone"),
    ("every stream subtitle on by default", "qml/PlayerView.qml",
     "        if (want === \"\" && stream) {", "        if (false) {",
     "ui::Ui::test_a_stream_with_its_subtitles_and_server_position", "mindphone"),
    ("closing not reported", "qml/PlayerView.qml",
     "            positionReported(path, at, length, \"stopped\");", "",
     "ui::Ui::test_a_stream_with_its_subtitles_and_server_position", "mindphone"),
    ("a stream link turned away", "qml/main.qml",
     "        if (Library.isStreamUrl(target)) {", "        if (false) {",
     "ui::Ui::test_a_link_as_target_plays_the_stream", "mindphone"),
    ("a file link taken for a stream", "qml/main.qml",
     "        if (!stream || !Library.isStreamUrl(stream.url)) {", "        if (!stream) {",
     "ui::Ui::test_not_a_stream_link", "mindphone"),
    ("SRT decoded as Latin-1 even when UTF-8", "qml/js/Subtitles.js",
     "    if (utf8 !== null)\n        return { text: utf8, encoding: \"UTF-8\" };", "", "subtitles", None),
    ("Windows-1252 table ignored", "qml/js/Subtitles.js",
     "cp1252[b] !== undefined ? cp1252[b] : b", "b", "subtitles", None),
    ("overlong UTF-8 accepted", "qml/js/Subtitles.js",
     "if (cp < min || cp > 0x10ffff", "if (cp > 0x10ffff", "subtitles", None),
    ("cue end inclusive", "qml/js/Subtitles.js", "if (ms < cues[i].end)", "if (ms <= cues[i].end)", "subtitles", None),
    ("overlapping cues: only the last", "qml/js/Subtitles.js",
     "i >= 0 && i > last - 8", "i >= 0 && i > last - 1", "subtitles", None),
    ("Matroska ASS fields kept", "qml/js/Subtitles.js", "        fields = 8;", "        fields = -1;", "subtitles", None),
    ("ASS override blocks kept", "qml/js/Subtitles.js",
     "            i = close + 1;\n            continue;", "            out += block;\n            i = close + 1;\n            continue;",
     "subtitles", None),
    ("markup not escaped", "qml/js/Subtitles.js", "    s = escapeHtml(s);", "", "subtitles", None),
    ("hidden folders scanned", "qml/js/Library.js", "base.charAt(0) === \".\" || depth > maxDepth",
     "depth > maxDepth", "library", None),
    ("no depth limit", "qml/VideoScanner.qml", "if (Library.shouldScanFolder(name, reader.depth + 1))",
     "if (Library.shouldScanFolder(name, 1))", "scanner", None),
    ("a vanished folder lists another", "qml/VideoScanner.qml",
     "            if (path.substring(0, path.lastIndexOf(\"/\")) !== reader.path)\n                continue;", "",
     "scanner", None),
    # The natural order, accent folding and launch URLs are LuneOS.Components'
    # FileLists now, mutation-checked with luneos-components' tests.
    ("resume at the very end", "qml/js/Playback.js", "&& positionMs <= durationMs - endMarginMs", "", "playback", None),
    ("store not pruned", "qml/js/Playback.js", "if (paths.length > maxRemembered)", "if (false)", "playback", None),
    ("portrait recording passes for landscape", "qml/js/Playback.js",
     "return { width: sourceHeight, height: sourceWidth };", "return { width: sourceWidth, height: sourceHeight };",
     "playback", None),
    ("an unrotated picture swapped", "qml/js/Playback.js",
     "&& (contentWidth > contentHeight) !== (sourceWidth > sourceHeight)", "", "playback", None),
    ("started without a picture", "qml/js/Playback.js", "return hasVideo ? framesShown > 0 : positionMs > 0;",
     "return true;", "playback", None),
    ("probe asks the busy file again", "qml/DurationProbe.qml",
     "_pending = files.filter(function(f) { return f.path !== busyWith; });", "_pending = files.slice();",
     "scanner", None),
    ("hung probe player destroyed", "qml/DurationProbe.qml", "probe._setAside.push(probe._player);",
     "probe._player.destroy();", "scanner", None),
    ("no load time-out", "qml/PlayerView.qml",
     "} else if (view.wantPlay && Playback.loadTimedOut(", "} else if (false && Playback.loadTimedOut(", "ui", "mindphone"),
    ("hung engine reused", "qml/PlayerView.qml", "                engineHost.setAside();", "", "ui", "mindphone"),
    ("screen kept on while paused", "qml/main.qml", "&& playerView.engine.playing && active", "&& active", "ui",
     "mindphone"),
    ("screen held over a second service", "qml/main.qml", "        subscribe: appWindow.busSubscribe\n", "", "ui",
     "mindphone"),
    ("screen held under another name", "qml/main.qml", "clientName: \"org.webosports.app.videoplayer\"",
     "clientName: \"\"", "ui", "mindphone"),
    ("fullscreen button ignored", "qml/main.qml", "        active: appWindow.fullScreen", "        active: playerView.isOpen",
     "ui", "mindphone"),
    ("fullscreen not set on the window", "qml/main.qml", "        window: appWindow\n        active: appWindow.fullScreen",
     "        window: null\n        active: appWindow.fullScreen", "ui", "mindphone"),
    ("resume position not used", "qml/PlayerView.qml", "            e.seek(at);\n", "", "ui", "mindphone"),
    ("SRT not loaded by default", "qml/PlayerView.qml",
     "        if (want === \"\" )\n            want = srtFiles.length > 0 ? \"srt:\" + srtFiles[0] : \"off\";",
     "        if (want === \"\" )\n            want = \"off\";", "ui", "mindphone"),
    ("audio track not remembered", "qml/PlayerView.qml", "            e.activeAudioTrack = audio;", "", "ui", "mindphone"),
    ("not turned on a tall screen", "qml/PlayerView.qml", "(prefs !== null && prefs.turnLandscape && landscapeVideo)",
     "false", "ui", "mindphone"),
    ("turned back at the end", "qml/PlayerView.qml",
     "            if (s.width > 0 && s.height > 0)\n                view.landscapeVideo", "            view.landscapeVideo",
     "ui", "mindphone"),
    ("back does not close the player", "qml/PlayerView.qml", "        if (isOpen) {\n            close();\n            return true;",
     "        if (false) {\n            close();\n            return true;", "ui", "mindphone"),
    ("interruption does not pause", "qml/PlayerView.qml", "        log(\"interrupted\", { reason: reason });\n        pause();",
     "        log(\"interrupted\", { reason: reason });", "ui", "mindphone"),
    ("launched file not learnt after the scan", "qml/main.qml",
     "                playerView.fileInfo = appWindow.fileInfoFor(playerView.path);", "                ;", "ui", "mindphone"),
    ("probe crash not noticed", "qml/main.qml", "            preferences.readLengths = false;\n", "", "ui", "mindphone"),
    ("probe on without being asked", "qml/main.qml", "active: preferences.readLengths && !playerView.isOpen",
     "active: !playerView.isOpen", "ui", "mindphone"),
    ("library rows made again on every change", "qml/LibraryPage.qml", "                rowModel.set(i, r);",
     "                { rowModel.remove(i); rowModel.insert(i, r); }", "ui", "mindphone"),
    ("media session registered for the library", "qml/MediaSession.qml",
     "if (!bus || !appId || !active || _call)", "if (!bus || !appId || _call)", "mediasession", None),
    ("media session kept after the player closed", "qml/MediaSession.qml",
     "onActiveChanged: active ? register() : unregister()", "onActiveChanged: if (active) register()",
     "mediasession", None),
    ("media session activated only once", "qml/MediaSession.qml",
     "if (playing && (all || _sentStatus !== status))", "if (playing && all)", "mediasession", None),
    ("a paused video sent as stopped", "qml/js/MediaSession.js",
     "return open ? \"PLAYSTATE_PAUSED\" : \"PLAYSTATE_STOPPED\";", "return \"PLAYSTATE_STOPPED\";",
     "mediasession", None),
    ("a headset's stop ignored", "qml/js/MediaSession.js", "    case \"pause\":\n    case \"stop\":",
     "    case \"pause\":", "mediasession", None),
    ("a headset's next ignored", "qml/js/MediaSession.js", "    case \"fastForward\":\n        return \"forward\";",
     "    case \"fastForward\":\n        return \"\";", "mediasession", None),
    ("length sent in ms", "qml/js/MediaSession.js", "String(Math.round(durationMs / 1000))", "String(durationMs)",
     "mediasession", None),
    ("another session's keys obeyed", "qml/js/MediaSession.js",
     "if (reply.mediaId !== undefined && reply.mediaId !== mediaId)", "if (false)", "mediasession", None),
    # The app's wiring, against its own test: tst_ui as a whole has a probe
    # test that depends on the test files' times on disk.
    ("media session for the library too", "qml/main.qml", "        active: playerView.isOpen\n",
     "        active: true\n", "ui::Ui::test_media_session_follows_the_player", "mindphone"),
    ("media session never told it plays", "qml/main.qml",
     "        playing: playerView.engine !== null && playerView.engine.playing\n", "        playing: false\n",
     "ui::Ui::test_media_session_follows_the_player", "mindphone"),
    ("headset's next does not jump", "qml/main.qml", "                playerView.jump(Session.JUMP_MS);",
     "                playerView.jump(0);", "ui::Ui::test_media_session_follows_the_player", "mindphone"),
    ("headset's pause ignored", "qml/main.qml", "            else if (action === \"pause\")\n                playerView.pause();",
     "", "ui::Ui::test_media_session_follows_the_player", "mindphone"),
    # Casting to a TV (qml/js/Cast.js, CastController.qml, the player's cast
    # button, picker, panel and handoff).
    ("cast: offline renderers shown", "qml/js/Cast.js",
     "&& typeof r.name === \"string\" && r.name !== \"\" && r.online !== false;",
     "&& typeof r.name === \"string\" && r.name !== \"\";", "cast", None),
    ("cast: this device not marked", "qml/js/Cast.js",
     "{ label: \"This device\", checked: !activeId, key: \"cast\", value: \"\" }];",
     "{ label: \"This device\", checked: false, key: \"cast\", value: \"\" }];", "cast", None),
    ("cast: a local subtitle sent to the TV", "qml/js/Cast.js",
     "return s && typeof s.url === \"string\" && /^https?:/i.test(s.url);",
     "return s && typeof s.url === \"string\";", "cast", None),
    ("cast: a live channel keeps a place", "qml/js/Cast.js",
     "        media.live = true;\n        media.startMs = 0;", "        media.live = true;", "cast", None),
    ("cast: a file media without its path", "qml/js/Cast.js",
     "startMs: startMs > 0 ? Math.round(startMs) : 0, key: path };",
     "startMs: startMs > 0 ? Math.round(startMs) : 0, key: \"\" };", "cast", None),
    ("cast: an error status without its message", "qml/js/Cast.js",
     "errorText: state === \"error\" ? errorText(r) : \"\"", "errorText: errorText(r)", "cast", None),
    ("cast: a dropped search not retried", "qml/CastController.qml",
     "        if (wantDiscovery)\n            _findRetry.restart();", "        if (false)\n            _findRetry.restart();",
     "castcontroller", None),
    ("cast: the old session status left running", "qml/CastController.qml",
     "        if (_status && _status.cancel)\n            _status.cancel();", "", "castcontroller", None),
    ("cast: controls sent with no session", "qml/CastController.qml",
     "    function control(action, positionMs) {\n        if (!call || session === \"\")\n            return;",
     "    function control(action, positionMs) {\n        if (!call)\n            return;", "castcontroller", None),
    ("cast: no cast button filter", "qml/PlayerView.qml",
     "visible: view.cast !== null && view.cast.anyRenderer", "visible: view.cast !== null",
     "ui::Ui::test_casting_a_local_file_hands_over_the_position", "mindphone"),
    ("cast: the player does not stand in as engine", "qml/PlayerView.qml",
     "    readonly property var engine: casting ? cast : engineHost.engine",
     "    readonly property var engine: engineHost.engine", "ui::Ui::test_the_status_moves_the_bars", "mindphone"),
    ("cast: the status does not start the bars", "qml/PlayerView.qml",
     "            var s = view.cast.state;\n            if (view.casting && (s === \"playing\" || s === \"paused\" || s === \"ended\"))\n                view.started = true;",
     "            var s = view.cast.state;", "ui::Ui::test_the_status_moves_the_bars", "mindphone"),
    ("cast: the position not handed over", "qml/PlayerView.qml",
     "        var at = live ? 0 : (engine ? engine.position : 0);", "        var at = 0;",
     "ui::Ui::test_casting_a_local_file_hands_over_the_position", "mindphone"),
    ("cast: a refused cast not said", "qml/PlayerView.qml",
     "function(r) { view.resumeLocal(at); view.showCastNotice(Cast.errorText(r)); }",
     "function(r) { view.resumeLocal(at); }", "ui::Ui::test_a_tv_that_cannot_play_falls_back_to_the_device", "mindphone"),
    ("cast: a refused cast not resumed", "qml/PlayerView.qml",
     "function(r) { view.resumeLocal(at); view.showCastNotice(Cast.errorText(r)); }",
     "function(r) { view.showCastNotice(Cast.errorText(r)); }",
     "ui::Ui::test_a_tv_that_cannot_play_falls_back_to_the_device", "mindphone"),
    ("cast: handing back does not stop the TV", "qml/PlayerView.qml",
     "        var at = cast.position;\n        cast.stop();\n        resumeLocal(at);",
     "        var at = cast.position;\n        resumeLocal(at);", "ui::Ui::test_handing_back_to_the_device", "mindphone"),
    ("cast: discovery not tied to the player", "qml/main.qml",
     "            if (playerView.isOpen)\n                castController.discover();",
     "            if (false)\n                castController.discover();", "ui::Ui::test_discovery_follows_the_player", "mindphone"),
    ("cast: discovery not stopped with the player", "qml/main.qml",
     "            else\n                castController.stopDiscovery();", "            else\n                ;",
     "ui::Ui::test_discovery_follows_the_player", "mindphone"),
]


def run_test(name, profile, conf):
    env = dict(os.environ, XDG_CONFIG_HOME=os.path.join(conf, "config"), XDG_CACHE_HOME=os.path.join(conf, "cache"),
               QT_QPA_PLATFORM="offscreen", QML_XHR_ALLOW_FILE_READ="1",
               QT_QUICK_CONTROLS_STYLE="QtQuick.Controls.LuneOS")
    shutil.rmtree(os.path.join(conf, "config"), ignore_errors=True)
    shutil.rmtree(os.path.join(conf, "cache"), ignore_errors=True)
    args = [os.environ.get("QMLTESTRUNNER", "/usr/lib/qt6/bin/qmltestrunner"),
            "-import", os.path.join(LC, "modules"), "-import", os.path.join(LC, "test/imports")]
    if profile:
        common = os.path.join(conf, "profile-" + profile, "LunaNext", "Common")
        if not os.path.isdir(common):
            shutil.copytree(os.path.join(LC, "test/imports/LunaNext/Common"), common)
            stub = os.path.join(common, "SettingsStub.js")
            text = open(stub).read().replace('var defaultProfile = "desktop";', 'var defaultProfile = "%s";' % profile)
            open(stub, "w").write(text)
        args[1:1] = ["-import", os.path.join(conf, "profile-" + profile)]
    # "ui::Ui::test_x" runs that one test function only.
    name, _, function = name.partition("::")
    args += ["-input", os.path.join(HERE, "tests/qml/tst_%s.qml" % name)]
    if function:
        args.append(function)
    return subprocess.run(args, cwd=HERE, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          timeout=900).returncode


def main():
    holes = 0
    with tempfile.TemporaryDirectory() as conf:
        only = os.environ.get("MUTATIONS_MATCHING", "")
        for what, rel, old, new, test, profile in MUTATIONS:
            if only and only not in what:
                continue
            path = os.path.join(HERE, rel)
            original = open(path, encoding="utf-8").read()
            if original.count(old) != 1:
                print("STALE  %s: the text is not in %s once" % (what, rel))
                holes += 1
                continue
            try:
                open(path, "w", encoding="utf-8").write(original.replace(old, new))
                caught = run_test(test, profile, conf) != 0
            finally:
                open(path, "w", encoding="utf-8").write(original)
            print("%s %s (tst_%s)" % ("caught" if caught else "MISSED", what, test))
            holes += 0 if caught else 1
    total = len([m for m in MUTATIONS if not os.environ.get("MUTATIONS_MATCHING", "") or os.environ["MUTATIONS_MATCHING"] in m[0]])
    print("%d of %d mutations caught" % (total - holes, total))
    return 1 if holes else 0


if __name__ == "__main__":
    sys.exit(main())
