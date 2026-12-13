# Videos

The video player for LuneOS: the videos on the device in a library, and a
full-screen player for them, with subtitles, audio tracks, speed and
picking up where you left off.

A QML app on Qt Multimedia (its GStreamer backend), with no C++ of its own.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/screenshots/mindphone-library.png" height="300" alt="Library on a phone"></td>
    <td align="center"><img src="docs/screenshots/mindphone-player.png" height="180" alt="Player"></td>
  </tr>
  <tr>
    <td align="center"><sub>Library, mindphone</sub></td>
    <td align="center"><sub>Player, paused with its controls, mindphone</sub></td>
  </tr>
  <tr>
    <td align="center" colspan="2"><img src="docs/screenshots/touchpad-library.png" height="300" alt="Library on a tablet"></td>
  </tr>
  <tr>
    <td align="center" colspan="2"><sub>Library, HP TouchPad</sub></td>
  </tr>
</table>

## Features

**Library**

- Every video on the internal storage, and on memory cards and USB sticks
  mounted under `/media`, in any folder (hidden and system folders left
  out, six levels deep at most). Formats by extension: MP4, M4V, MOV, 3GP,
  MKV, WebM, AVI, MPEG, MPEG-TS, OGV, FLV, WMV, ASF.
- A list on phones, a grid of pictures on a tablet; sorted by name (with
  "Episode 2" before "Episode 10"), date or size from the app menu;
  searched by name and folder (accents ignored) once there are six or more,
  or as soon as a video server that can search is set up. The search asks
  those servers too, half a second after the typing stops: what each finds
  comes under the device's matches, as "On <server>".
- **Continue Watching** at the top: the videos stopped part way, with how
  much is left - this device's and those of the servers that keep a place
  (Jellyfin, Emby, Plex), in one list, the last watched first, eight at
  most. Press and hold a video for Play from the Start, or to take it off
  the list (a server's own list stays as the server keeps it; Show on Its
  Server opens the server instead).
- The length of each video once it has been played, and a picture of it
  taken a few seconds in. With **Read Video Lengths** in the app menu the
  lengths of all videos are read in the background, one file at a time
  without playing anything (Qt loads the file). That is off by default; see
  AAC below. If reading a file ends the app, the next start says which file
  and switches reading off again.

**Player**

- Full screen, black; a tap shows or hides the bars, which go by
  themselves after five seconds of playing and stay while paused. A double
  tap fits the picture or fills the screen with it (cropped).
- Seek bar with the time played and the time left; back and forward
  10 seconds; play/pause; speed (0.5× to 2×); fullscreen in and out.
- Screen lock, as in Netflix's app: the lock at the top right turns the
  bars and every tap off, for a phone held or pocketed while it plays. A
  tap shows "Screen locked" for a few seconds; tapping that asks "Unlock
  controls?", and a second tap unlocks. The back gesture still closes the
  player, and the end of the video or an error unlocks it.
- Audio track picker for videos with more than one.
- Subtitles: a SubRip file beside the video (`movie.srt`, or `movie.en.srt`
  and the like for other languages; UTF-8, UTF-16 or, when the file is not
  UTF-8, Windows-1252/Latin-1), on by default when there is one; or a text
  subtitle track inside the video, including SubStation Alpha (ASS/SSA)
  tracks, shown as text with italic, bold and underline and without their
  positioning codes. Three text sizes.
- Picks up where it was left, with "Resumed at 1:23 - Start over" for a
  few seconds; remembers the audio track and subtitles chosen for each
  video.
- On a tall screen a wide video is turned to fill it, the way the device
  is held (orientation sensor); the turn button turns it back or round.
  Off in the app menu ("Turn Wide Videos on Tall Screens").
- The player covers the whole screen, status bar and gesture area too
  (with a card shell that has luna-next-cardshell's "LuneOS_fullscreen"
  window property; a flick up from the bottom edge leaves it). Its
  fullscreen button gives them back and takes them away again, and is
  remembered. The library keeps the status bar.
- Keeps the screen on while a video plays, and only then.
- Pauses when the card goes to the background, when a phone call starts
  (oFono), and shows it as paused when the sound system pauses it. With
  **Keep Playing in Background** in the app menu a video plays on with the
  card in the background or the screen off (a call still pauses it); the
  screen is not kept on then.
- A Bluetooth headset's buttons work with the app in the background or the
  screen off: while a video is open it is a media session of
  com.webos.service.mediacontroller, activated whenever it starts or
  resumes playing, with its title and length. Play and pause are play and
  pause; next and previous jump 10 seconds. audiod's pause for a call
  reaches it the same way.
- The back gesture closes a picker, then the player, then the app.
- A video that does not start within 15 seconds - some files hang the
  hardware decoder before the first picture - is given up on with a
  message; the app stays usable and plays the next video.

**Opening videos from other apps**

`appinfo.json` registers the app for the video MIME types, so the file
manager and other apps can hand videos over. The launch parameter is

    {"target": "/media/internal/Movies/film.mkv"}

or a `file://` URL. More parameters, for scripts and tests: `position`
(ms), `subtitle` (`"off"`, `"srt"`, `"track:<n>"`), `audioTrack`, `rate`,
`report` (log what happens as `VIDEOPLAYER {json}` lines), `player`
(commands to the open player: `seek`, `rate`, `audioTrack`, `subtitle`,
`pause`, `play`, `close`) and `snapshot` (a PNG of the app's window, drawn
by the app, with `snapshotDelay`).

**Streams from servers**

- A link (http or https) as the launch target plays that stream: MP4 or
  WebM over HTTP, HLS (`.m3u8`) and DASH (`.mpd`) through GStreamer's
  adaptive demuxers. The video services in Synergy (Jellyfin, Emby,
  Plex, PeerTube, UPnP/DLNA, M3U playlists) open their videos this way,
  with more about each:

      {"stream": {"url": "https://server/Videos/1/master.m3u8?api_key=...",
                  "title": "Episode One", "key": "videos:<account>:<item>",
                  "startMs": 4000,
                  "subtitles": [{"url": "https://server/.../en.vtt",
                                 "label": "English", "lang": "en",
                                 "format": "vtt", "default": true}]}}

  `key` is what the stream is remembered by (where it was left, the
  subtitles and sound chosen); without it, the link. `startMs` is where
  the server says it was left; where this device left it wins.
- Subtitles a server lists for the stream, SubRip or WebVTT: in the
  subtitle picker by the names the server gave them, off unless the
  server marks one as the default.
- Quality: when the server can play a video at more than one picture
  height (the stream's `heights`), the player has a Quality button: Auto
  (as tall as the screen shows: 1080 lines on a screen 1000 pixels or more
  across its short side, else 720) or one of the heights. Picking one asks
  the server again and goes on from the same place, with the same sound,
  subtitles and speed; the pick is kept for that kind of server (all
  Jellyfin accounts, all YouTube videos) for the next videos too.
- A stream has 30 seconds to start rather than 15, for the playlist and
  its first pieces to arrive.
- Where it got to is reported now and then while playing, on a pause, at
  the end and on closing (`PlayerView.positionReported`), for the servers
  that keep it.

**Downloads from servers**

- Press and hold a video of a server whose videos can be kept (Jellyfin,
  Emby, Plex, the Internet Archive, PeerTube, the Mediatheks, UPnP/DLNA
  servers - the service's `features.download`) for **Download**. Shows,
  folders and live channels have none, nor have the servers that only
  stream (M3U playlists, Owncast, YouTube), and a video the server only
  has cut in pieces says so.
- The file goes to `/media/internal/Videos` - an episode into a folder of
  its show, as `Show - S01E02 - Title.mkv`, a film as `Title (2024).mkv` -
  with its SubRip subtitles beside it, and shows in this device's library
  when it is there. Jellyfin, Emby and Plex give the file as the server has
  it; the others the file that would play, at the picture height picked
  for that kind of server.
- The transfer is the system download manager's
  (`com.webos.service.downloadmanager/download`, with `canHandlePause` and
  `autoResume`): it goes on with the app closed and picks up by itself
  after the network was away. The tile has a mark and a bar for how far it
  is while it downloads, and the mark alone once it is on the device; hold
  it again for **Stop Downloading**. At its next start the app asks the
  manager how the downloads under way have done.
- A downloaded video plays from the device, with no server asked, also
  from the server's own lists (**Play from This Device**); where it was
  left is then kept on this device, as for any of its files. Once the file
  is removed (over USB, in the file manager) it plays from the server
  again.
- **Delete Download**, in the same menu, removes a downloaded video and
  the subtitles fetched with it from the device: the download manager
  removes the files it fetched (`deleteDownloadedFile`, by ticket - a
  luna-downloadmgr with that method in `download.operation`). The app
  removes no files itself; when the manager will not, the download stays
  and the page says so.
- Kept of each download: its ticket, title, file and state - never the
  link, which carries the server's sign-in. The download manager has the
  link while it works, and writes it to the system log as it starts one.

**Casting to a TV** (DLNA/UPnP)

- A cast button appears in the player bars once a DLNA/UPnP renderer (a smart
  TV, an AV receiver, a games console, Kodi) is found on the network. It
  lists the TVs found and "This device"; picking a TV hands the video over
  from where it is and turns the player into its remote - the seek bar,
  play/pause and the 10-second jumps drive the TV, a "Casting to &lt;name&gt;"
  panel in place of the picture. Picking "This device" brings it back to the
  device at the same place; a TV that cannot play a video (it decodes its own
  formats, there is no transcoding) says so and the video stays on the
  device.
- Local files and server streams both cast. The renderers are looked for
  only while a video is open. Where the TV gets to is remembered and reported
  the same way as local playback, so Continue Watching keeps up whichever one
  played it. The TV draws its own subtitles and picks its own tracks, so
  those pickers, the speed and the quality are off while casting.
- The app is the control point; the discovery (SSDP for MediaRenderer), the
  AVTransport control and serving a local file to the TV over HTTP are
  `org.webosports.service.videos`' (`castFindRenderers`, `castStart`,
  `castStatus`, `castControl`, `castStop` - flat method names, as that is how
  LuneOS node services take calls). See `docs/casting-design.md`.

## Depends on

- For streams: GStreamer's `souphttpsrc` (gstreamer1.0-plugins-good-soup,
  with glib-networking for TLS) and `hlsdemux2`/`dashdemux2`
  (gstreamer1.0-plugins-good-adaptivedemux2).
- [luneos-components](https://github.com/webOS-ports/luneos-components):
  `LuneOS.Components`, `LuneOS.Forms`, `LuneOS.System` (a version with
  `KeepScreenOn` and `WindowFullScreen`, which hold the screen on while a
  video plays and make the player fullscreen), the LuneOS Qt Quick
  Controls style, and on a development machine its QML stand-ins for
  the C++ plugins.

## The platform underneath

- **Software decoding** (GStreamer's libav decoders) is what plays video on
  devices with the LuneOS images as they are; the hardware decoders through
  gst-droid need Qt Multimedia and gst-droid fixes that are not in the
  images yet. See "Tested on" for what the mindphone plays that way.
- **AAC sound** goes to gst-droid's audio decoder on Halium devices unless
  `GST_PLUGIN_FEATURE_RANK=droidadec:NONE,droidaenc:NONE,avenc_aac:PRIMARY`
  is set for the app; that is a fix for the image (gst-droid's gate), not
  for this app. On the mindphone without it, loading a video with AAC
  sound ends the app (a segmentation fault in a GStreamer thread) - for
  playing it, and for reading its length, which is why that is off by
  default. With it, they play.
- **Hung decoders**: with the gst-droid in the images, some files hang the
  hardware decoder of the TouchPad and the Q25 before the first picture.
  Qt's GStreamer backend sends its requests to GStreamer's threads, so the
  app does not freeze; after 15 seconds it says the video did not start and
  puts that player aside with a new one in its place - destroying a player
  waits for its pipeline, which would freeze the app. The stuck pipeline
  stays in the process until the app ends, and ending the app may then
  hang: the process has to be killed.
- **Subtitles**: Qt draws a subtitle track's text over the video itself, an
  ASS track's raw event line included. The app draws a cleaned copy at its
  own size and gives Qt a zero-width space in its place, of which Qt draws a
  sliver of shade under the app's text while a subtitle shows. Picture
  subtitles (DVD, PGS) are not shown; there is no styled ASS rendering.

## Tests

    tools/run-tests.sh [path to luneos-components]

On the build host with `qmltestrunner` and luneos-components' desktop
stand-ins:

- `tst_subtitles`, `tst_format`, `tst_library`, `tst_playback`: the logic
  in `qml/js/` - decoding (UTF-8, byte order marks, UTF-16, the
  Windows-1252 fallback, invalid UTF-8 forms), SubRip and WebVTT parsing
  and timing, stream links,
  ASS event lines cleaned, what markup reaches the screen; times, lengths,
  sizes, dates; what is a video, which folders, launch targets, subtitle
  files by name, natural order, search; resuming, the remembered state,
  the load time-out, speeds, jumps, turning, track names; the casting logic
  (`tst_cast`: the renderers made of an answer, the picker's rows, the media
  handed to a TV from a file or a stream, the status read back as engine
  state, the error text).
- `tst_downloads`: the names downloads are saved under (safe for vfat, cut
  on whole characters, free of the names the library has), the subtitles
  fetched with them, what each answer of the download manager means, and
  `DownloadStore` against a stand-in service and manager - asking, the
  progress, the end, failures, stopping at every stage, picking up after a
  restart, nothing of the link kept.
- `tst_mediasession`: the media session against a stand-in
  mediacontroller - registered only while a video is open and ended with
  the player or the app, activated on every start, the status, title and
  length it sends, what each key asks for, retries after a refusal.
- `tst_castcontroller`: CastController against a stand-in cast service - the
  findRenderers subscription and its retry, a session started on a renderer
  and its status watched, the controls sent to the TV, and the subscriptions
  cancelled on a stop or a new cast.
- `tst_scanner`: the scan over `tests/data/library` (hidden, system and too
  deep folders left out, a vanished folder), the length probe with a
  stand-in player (a hang stops it and its player is kept, a rescan while
  busy), the cache's folder.
- `tst_ui`: the app itself with a stand-in player engine
  (`tests/qml/mocks/FakeEngine.qml`) on the TouchPad (1024x768), the
  mindphone (480x800), the Q25 (720x720) and the radon (720x1600, a
  phone with a notch and rounded corners): the library, lengths, search,
  the app menu, playing, the bars, play/pause and jumps, the seek bar,
  speed, audio tracks, both kinds of subtitles and their size, fit and
  fill, fullscreen, the screen lock, turning, resuming, a video that
  never starts, a broken one, the back gesture, launch parameters (also before the scan is done),
  interruptions, the end of a video, streams (a link, a stream with its
  subtitles and the server's position, a slow start, a link that is not
  one, the quality picked for each kind of server), casting to a TV (the cast button once a renderer is found, the
  picker, handing a local video over at its position, the status moving the
  bars, the controls driving the TV, a TV that cannot play falling back to
  the device, handing back, the search tied to the player), the library's
  pictures, reading
  lengths switched off after a crash, a headset's keys through the media
  session, and the bars fitting each screen. Screenshots of each
  state go to `build/test-output/ui/<profile>-<state>.png`; `PROFILES="tp
  radon"` picks the screens.

`tests/mutation-check.py` breaks the app in one way at a time and checks
that a test fails: 84 ways. The first 34 were all caught on 2026-10-29,
the 12 for the media session on 2026-10-30, the 10 for streams on
2026-11-03, the 10 for the quality on 2026-11-05, the 18 for casting on
2026-12-07. `MUTATIONS_MATCHING=<words>` runs only those whose description
has those words.

There is no C++ in the app, so no compiler, sanitizer or C/C++ static
analysis applies; `qmllint` reports only what the desktop stand-ins cannot
resolve (Qt Sensors is not installed on the build host).

## On a device

    tools/install.sh <adb serial>
    tools/test-device.sh <adb serial> <name> [file...]

`install.sh` packs the app and installs it through
`com.webos.appInstallService`. `test-device.sh` plays the test videos in
`/media/internal/vp-proto` and drives the player over the bus with its
launch parameters, reading back its `VIDEOPLAYER` lines: start, real-time
playback, seeking, the second audio track, the subtitle track inside a
file, the SubRip file beside it (Latin-1), 1.5× speed, the screen held
only while playing, resuming. Pictures of the app, drawn by the app so
that they work with the screen locked, and the log go to
`build/test-output/device/<name>/`. `RANK=<value>` starts the app by hand
with `GST_PLUGIN_FEATURE_RANK` set (for AAC on images without the
gst-droid fix); `HANG=1` adds a file that never opens, for the time-out;
`NO_LIBRARY=1` leaves out the library on devices where some videos hang
the decoder.

## Tested on

2026-10-16, with `tools/test-device.sh`, software decoding, the screen
partly locked (the app draws its own pictures for that). Numbers are the
app's own: video time per second from its position, pictures per second
from Qt's video sink.

| Device | File | Result |
|---|---|---|
| mindphone (armv7, 480x800) | vp9-480p.webm (Vorbis) | started in 1.0-1.3 s; 1.00x, 30 pictures/s; seek, 1.5x, screen held/let go, resume: pass |
| | xvid-ac3.avi (MPEG-4, AC3) | started in 1.0 s; 1.00x, 25 pictures/s; all checks pass |
| | h264-2audio-ass.mkv (AAC + AC3, ASS, .srt) | with RANK: 1.3 s; 1.00x, 30 pictures/s; second audio track, ASS track cleaned to "EMBEDDED ASS two \<i>italic\</i>", the .srt read as Windows-1252 ("Café naïve"), 1.5x: pass |
| | h264-720p.mp4 (AAC) | with RANK: 1.6 s; 1.00x, 30 pictures/s; 1.5x: pass |
| | h264-1080p.mp4 (AAC) | with RANK: 2.1-2.3 s; 1.00x, 30 pictures/s; 1.5x: pass |
| | hevc-720p.mkv (AAC) | with RANK: 1.5 s; 1.00x, 30 pictures/s; 1.5x: pass |
| | AAC files without RANK | the app ends (segmentation fault in GStreamer) |
| | a named pipe (never opens) | given up after 15.2 s with the message; the next video plays |
| TouchPad (armv7, 1024x768) | vp9-480p.webm | started in 3.5 s; 1.01x, 30 pictures/s; seek, 1.5x: pass; screen locked, so not in front and no pictures |

The TouchPad was only given VP9: the gst-droid in its image hangs on
H.264 and MPEG-4. The Q25 was not used.

## Icon

`icon.svg`, drawn into `icon.png` and `icon-256x256.png` by
`tools/make-icon.sh` with Qt's SVG renderer. It redraws the legacy webOS
Videos icon (the clapperboard), measured against the original 256x256
PNG, with radio waves in the glass's top right corner for streaming, as
on the Music icon. The tilt and perspective are worked into the outlines, since Qt's
SVG renderer has no clip paths or filters.

## Licence

GNU General Public License version 3 (GPL-3.0-only), see `LICENSE`.
