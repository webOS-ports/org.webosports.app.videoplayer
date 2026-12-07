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

import "../../qml/js/Cast.js" as Cast

/*
 * The casting logic (qml/js/Cast.js): what Videos makes of the video
 * service's cast answers, the picker's rows, the media it hands over and
 * the engine state it reads back.
 */
TestCase {
    name: "Cast"

    function test_renderers_need_an_id_and_a_name_and_must_be_here() {
        var r = Cast.parseRenderers({ renderers: [
            { id: "udn-1", name: "Living Room TV", model: "Acme 4K", icon: "http://tv/i.png", canSeek: true },
            { id: "udn-2", name: "Kitchen", online: false },
            { id: "", name: "No id" },
            { name: "No id either" },
            { id: "udn-3", name: "" },
            { id: "udn-4", name: "Beamer" }] });
        compare(r.length, 2, "the offline one and the ones missing an id or a name are left out");
        compare(r[0], { id: "udn-1", name: "Living Room TV", model: "Acme 4K", icon: "http://tv/i.png", canSeek: true });
        compare(r[1], { id: "udn-4", name: "Beamer", model: "", icon: "", canSeek: true }, "canSeek true unless it says false");
        compare(Cast.parseRenderers({}), []);
        compare(Cast.parseRenderers(null), []);
        compare(Cast.parseRenderers({ renderers: "nope" }), []);
    }

    function test_cannot_seek_when_the_renderer_says_so() {
        var r = Cast.parseRenderers({ renderers: [{ id: "u", name: "TV", canSeek: false }] });
        compare(r[0].canSeek, false);
    }

    function test_has_renderers() {
        verify(!Cast.hasRenderers([]));
        verify(!Cast.hasRenderers(null));
        verify(Cast.hasRenderers([{ id: "u", name: "TV" }]));
    }

    function test_picker_rows_put_this_device_first() {
        var rs = [{ id: "u1", name: "Living Room TV" }, { id: "u2", name: "Kitchen" }];
        var c = Cast.rendererChoices(rs, "");
        compare(c.length, 4, "a heading, this device, and the two TVs");
        compare(c[0], { label: "Play on", header: true });
        compare(c[1], { label: "This device", checked: true, key: "cast", value: "" });
        compare(c[2], { label: "Living Room TV", checked: false, key: "cast", value: "u1" });
        compare(c[3], { label: "Kitchen", checked: false, key: "cast", value: "u2" });
    }

    function test_picker_marks_the_one_being_cast_to() {
        var rs = [{ id: "u1", name: "Living Room TV" }, { id: "u2", name: "Kitchen" }];
        var c = Cast.rendererChoices(rs, "u2");
        compare(c[1].checked, false, "not the device");
        compare(c[2].checked, false);
        compare(c[3].checked, true, "the kitchen TV");
        compare(Cast.rendererChoices(null, "").length, 2, "just the heading and this device");
    }

    function test_media_from_a_server_stream() {
        var m = Cast.streamMedia({ url: "https://s/v.m3u8", title: "Episode One", startMs: 4000,
            key: "videos:acc/e1", subtitles: [
                { url: "https://s/en.vtt", lang: "en", format: "vtt", default: true },
                { url: "file:///home/me/nl.srt", label: "no" },
                { url: "https://s/de.srt", label: "German", format: "srt" }] });
        compare(m, { url: "https://s/v.m3u8", title: "Episode One", startMs: 4000, key: "videos:acc/e1",
                     subtitles: [{ url: "https://s/en.vtt", label: "en", lang: "en", format: "vtt" },
                                 { url: "https://s/de.srt", label: "German", lang: "", format: "srt" }] },
                "the file:// subtitle the TV cannot fetch is left out");
        verify(m.live === undefined);
        compare(Cast.streamMedia({ url: "https://s/v" }).key, "https://s/v", "the url when there is no key");
        compare(Cast.streamMedia({ url: "https://s/v", startMs: -5 }).startMs, 0);
        compare(Cast.streamMedia(null), null);
        compare(Cast.streamMedia({ title: "no url" }), null);
    }

    function test_a_live_channel_casts_without_a_place() {
        var m = Cast.streamMedia({ url: "https://s/ch1.m3u8", title: "Channel One", startMs: 9000, live: true, subtitles: [] });
        compare(m.live, true);
        compare(m.startMs, 0, "nothing to resume on a live channel");
    }

    function test_media_from_a_local_file() {
        var m = Cast.fileMedia("/media/internal/Movies/film.mkv", "film", 12000, [
            { localPath: "/media/internal/Movies/film.en.srt", label: "English", lang: "en" },
            { nonsense: true }]);
        compare(m, { localPath: "/media/internal/Movies/film.mkv", title: "film", startMs: 12000, key: "/media/internal/Movies/film.mkv",
                     subtitles: [{ localPath: "/media/internal/Movies/film.en.srt", label: "English", lang: "en" }] });
        compare(Cast.fileMedia("/x.mp4", "", 0).subtitles, [], "no subtitles given");
        compare(Cast.fileMedia("/x.mp4", "", -1).startMs, 0);
        compare(Cast.fileMedia("", "t", 0), null);
        compare(Cast.fileMedia(null, "t", 0), null);
    }

    function test_the_engine_state_from_a_status() {
        compare(Cast.engineState({ state: "playing", positionMs: 4200.6, durationMs: 60000 }),
                { state: "playing", playing: true, paused: false, loading: false, ended: false,
                  position: 4201, duration: 60000, errorText: "" });
        var p = Cast.engineState({ state: "paused", positionMs: 5000, durationMs: 60000 });
        verify(p.paused && !p.playing);
        var b = Cast.engineState({ state: "buffering" });
        verify(b.loading && !b.playing);
        compare(b.position, 0);
        compare(b.duration, 0);
        var e = Cast.engineState({ state: "ended", positionMs: 60000, durationMs: 60000 });
        verify(e.ended && !e.playing);
        compare(Cast.engineState({}).state, "");
        compare(Cast.engineState(null).playing, false);
    }

    function test_an_error_status_carries_the_message() {
        var e = Cast.engineState({ state: "error", errorCode: "FORMAT_UNSUPPORTED" });
        verify(/cannot play this video/.test(e.errorText));
        compare(Cast.engineState({ state: "playing", errorCode: "FORMAT_UNSUPPORTED" }).errorText, "",
                "a code on a non-error state is not shown");
    }

    function test_error_texts() {
        verify(/same network/.test(Cast.errorText({ errorCode: "RENDERER_UNREACHABLE" })));
        verify(/something else/.test(Cast.errorText({ errorCode: "RENDERER_BUSY" })));
        verify(/on the device/.test(Cast.errorText({ errorCode: "FORMAT_UNSUPPORTED" })));
        verify(/share the file/.test(Cast.errorText({ errorCode: "NO_LOCAL_SERVER" })));
        verify(/failed/.test(Cast.errorText({ errorCode: "CAST_FAILED" })));
        compare(Cast.errorText({}), "The TV does not answer.");
        compare(Cast.errorText(null), "The TV does not answer.");
        compare(Cast.errorText({ errorCode: -1, errorText: "Unknown service" }), "The TV does not answer.");
        compare(Cast.errorText({ errorCode: "ODD" }), "Something went wrong (ODD).");
        compare(Cast.errorText({ errorCode: "ODD", errorText: "Odd." }), "Odd.");
    }
}
