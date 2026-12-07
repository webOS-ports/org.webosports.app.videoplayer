# Casting to a TV — design and service contract

Status: **implemented** (app side and service side). This describes how "cast
to TV" fits the app and what the bus service offers. Decisions: DLNA/UPnP
first, local files castable too, design before code. The app side lives in
this repo; the service side (discovery, AVTransport control, the file server)
is in `luneos-synergy-connectors` under
`video/_core/service/org.webosports.service.videos`.

## What "cast" means here

Today the device pulls the bytes and decodes them: `VideoEngine.qml` is a Qt
Multimedia `MediaPlayer` drawing into a `VideoOutput`. Casting turns that
around. A TV (or AV receiver, games console, Kodi box) pulls and decodes, and
the app becomes a **remote control**: find targets, hand one a URL, drive
play/pause/seek, and read back where it has got to.

In DLNA/UPnP terms the app is a **Control Point** driving a **MediaRenderer**
(the TV). The bytes come from a **source** the renderer can reach over HTTP:

- a **server stream** (Jellyfin, PeerTube, a UPnP/DLNA server, an M3U list)
  already has an http(s) URL. If the TV is on the same network as that server,
  it can fetch it directly — nothing new to serve.
- a **local file** under `/media` has no URL. Something on the device must
  serve that one file over HTTP to the TV. That is the extra moving part the
  "local files too" choice brings in.

None of the protocol work (SSDP discovery over UDP multicast, AVTransport SOAP
control, an HTTP file server) can be done in QML or Qt Multimedia. It belongs
in a bus service, exactly as all the app's other networking already does
(`org.webosports.service.videos`). So this is a **two-repo change**:

- **the service** gains renderer discovery, renderer control, and (for local
  files) a scoped HTTP file server;
- **this app** gains a cast target picker, a remote-control engine that reuses
  the whole player, and the glue to keep resume and progress working.

The service side is new code; this repo cannot prove a DLNA control point
exists on LuneOS today, and this document does not assume one.

## Where it plugs into this app

The player already has the seam. `PlayerView.qml` does not hard-wire the
player; it hosts whatever `engineSource` points at:

```
property url engineSource: Qt.resolvedUrl("VideoEngine.qml")   // tests pass a stand-in
readonly property var engine: engineHost.engine
```

The tests already swap in `tests/qml/mocks/FakeEngine.qml` through this seam, so
the engine interface is **already abstract**: `play() pause() stop() seek(ms)`,
the read-only `position duration playing paused loading ended seekable
errorText hasVideo audioTracks subtitleTracks`, and a few more. Anything that
honours that interface can host the player's bars, seek bar, resume logic,
media session and progress reporting unchanged.

A **`CastEngine.qml`** implements that same interface, but backed by bus calls
to the service instead of a local `MediaPlayer`:

- `play/pause/stop/seek` → `cast/control` calls;
- `position`, `duration`, `playing`, `paused`, `loading`, `ended`, `errorText`
  ← a `cast/status` subscription;
- `hasVideo` is effectively false locally (nothing is drawn on the device);
  `audioTracks`/`subtitleTracks` are empty, because track choice over
  AVTransport is the renderer's own affair (see "Limits").

While casting, the local `VideoOutput` is hidden and replaced by a simple
"Casting to <TV>" panel — artwork or the video's picture, the title, and the
transport state — while the existing bars and seek bar drive the TV.

This keeps one player, one set of controls, one resume path, whether the video
plays on the glass or on the TV.

## The service contract

Proposed as an extension of `org.webosports.service.videos` (it already carries
the UPnP/DLNA stack for media *servers*; renderers are a second device type on
the same discovery machinery), under a `cast/` namespace. A standalone
`org.webosports.service.cast` is the alternative if keeping renderer control
out of the library service is preferred; the method shapes below do not change.

Error codes extend the vocabulary already in `qml/js/Online.js` `errorText`,
plus: `RENDERER_UNREACHABLE`, `RENDERER_BUSY`, `FORMAT_UNSUPPORTED`,
`NO_LOCAL_SERVER`, `CAST_FAILED`, `NO_SESSION`.

**On the bus the methods are flat single tokens** — `castFindRenderers`,
`castStart`, `castStatus`, `castControl`, `castStop` — because LuneOS node
services register every method under the `/` category (there is no nested
`/cast` category and `message.category()` is unused across the platform). The
`cast/` spelling below only groups them for this document.

### `cast/findRenderers` (subscribe)

Returns the renderers found on the network, and keeps the list current as they
appear and disappear (SSDP alive/byebye, periodic re-search).

```
→ { subscribe: true }
← { subscribed: true,
    renderers: [ { id: "<udn>", name: "Living Room TV", model: "…",
                   icon: "<url|empty>", canSeek: true, online: true } ] }
```

### `cast/start`

Begin casting one item to one renderer. For a `localPath`, the service starts
or reuses its HTTP server, mints a single-file URL reachable from the renderer,
builds DIDL-Lite metadata, calls `SetAVTransportURI` + `Play`, and seeks to
`startMs` if the renderer can seek.

```
→ { rendererId: "<udn>",
    media: { url: "https://…"        // a server stream, OR
             localPath: "/media/internal/Movies/film.mkv",
             title: "Episode One",
             mimeType: "video/x-matroska",   // optional hint
             startMs: 4000,
             key: "videos:<account>:<item>"  // or the file's cache key
             subtitles: [ { url|localPath, label, lang, format } ] } }
← { returnValue: true, session: "<opaque>", castUrl: "http://<lan-ip>:<port>/cast/<token>" }
  | { returnValue: false, errorCode: "FORMAT_UNSUPPORTED" | … , errorText }
```

### `cast/status` (subscribe)

The renderer's transport state, polled from `GetTransportInfo` /
`GetPositionInfo` (about once a second) and/or `LastChange` events.

```
→ { subscribe: true, session: "<opaque>" }
← { session, state: "buffering"|"playing"|"paused"|"stopped"|"ended"|"error",
    positionMs, durationMs, errorCode? }
```

### `cast/control`

```
→ { session, action: "play"|"pause"|"stop"|"seek", positionMs? }
← { returnValue: true } | { returnValue:false, errorCode, errorText }
```

### `cast/stop`

Stop the renderer and tear down any HTTP serving that only this session needed.

```
→ { session }
← { returnValue: true }
```

## Serving local files (the extra moving part)

For a local file the service runs a small HTTP server for the duration of the
cast:

- **bound to the device's LAN address**, not localhost, since the TV connects
  to it; the service has to pick the right interface/IP (and cope with it
  changing, e.g. Wi-Fi reconnect).
- **one file per session**, mapped behind an unguessable token
  (`GET /cast/<token>` → one absolute path). It never exposes a directory and
  never resolves arbitrary paths — only the explicitly shared file(s).
- **HTTP Range** support, because TVs seek by asking for byte ranges; correct
  `Content-Type` from the extension; `HEAD` answered.
- **auto-expire**: the mapping and, if nothing else needs it, the server go
  away on `cast/stop`, on session end, and on a timeout with no requests.
- sidecar subtitles beside the file are offered as a second HTTP resource and
  named in the DIDL `captionInfo`/`CaptionInfo.sec` fields; see "Limits".

Security is the point of the scoping above: a casual HTTP server over `/media`
would hand the whole card to anyone on the network.

## Limits to be honest about up front

- **No transcoding.** The TV plays what it can. MKV/HEVC/AC3 support varies a
  lot between sets. The service may read the renderer's `GetProtocolInfo` sink
  list to filter, but it is unreliable; in practice we attempt the cast and
  surface `FORMAT_UNSUPPORTED` or a renderer error, then offer to play on the
  device instead. Adding a transcoder is a separate project, not this one.
- **Track choice is the renderer's.** Over AVTransport we hand across one URL;
  which audio track or embedded subtitle the TV uses is its own menu. So the
  app's audio-track and embedded-subtitle pickers are hidden while casting.
- **Sidecar subtitles are best-effort.** Many renderers ignore the DIDL caption
  fields. SubRip/WebVTT beside the file are advertised; whether they show is
  the TV's call.
- **Live/channel streams** (IPTV `kind: "live"`) cast without seek or resume,
  as they already play without them.

## Behaviour and edge cases

- **The cast affordance** appears only when at least one renderer is known. In
  the player bars as a cast icon, and as "Play on TV" on a library long-press.
  Tapping opens a `ChoiceSheet` (the existing component) of renderers.
- **Handoff from local**: picking a renderer while a video plays locally stops
  the local engine, keeps the position, and starts the cast there. Picking the
  device again (or the renderer dropping) can resume locally at the cast
  position.
- **Backgrounding and calls**: local playback pauses when the card goes to the
  background or a call starts (oFono). **Casting does not** — the TV is not the
  phone. The app may background freely while the TV plays. This is a deliberate
  difference from local playback and needs its own handling, not the existing
  pause-on-background path.
- **Screen-on**: the "keep the screen on while playing" rule is for local
  decode; while casting the device need not stay awake for the video.
- **Renderer lost mid-cast**: show the error, offer to continue on the device.
- **Resume and progress keep working**: the cast position flows through the
  same `positionReported` → `ResumeStore` / service `progressArgs` path, so
  Continue Watching and a server's own progress update whether the video was
  watched on the glass or on the TV. This is the main reason to reuse the
  player rather than bolt on a separate casting screen.

## A new icon

There is no cast glyph yet. It should follow `icon.svg`'s motif — the same
radio-waves used there for streaming — drawn as the usual "screen with waves"
cast mark, in `qml/images/` with a `-dark` variant like the others
(`device.svg`/`device-dark.svg`).

## Testing, to the project's bar

The app side is fully testable with **no real TV**, by faking the service the
same way `FakeEngine` fakes the player:

- **`qml/js/Cast.js`** — pure logic, unit-tested by **`tst_cast.qml`**: mapping
  a `cast/status` reply to the engine's state; building `cast/start` params
  from a file info or a server item (`Online.playStreamFor` is the sibling to
  copy); choosing what is castable; the cast error text (extends
  `Online.errorText`).
- **`FakeCastEngine.qml`** / a fake cast service for **`tst_ui.qml`**: the cast
  icon's visibility, the picker, handoff from local play, the remote controls
  issuing the right `cast/control` calls, status updates moving the seek bar, a
  `FORMAT_UNSUPPORTED` error falling back to the device, and a cast position
  being reported for resume.
- **`tests/mutation-check.py`** — a break for each new behaviour above.
- The **service** repo carries its own tests and the C/C++ hardening bar
  (gtest, the sanitizers and static analysis in the global rules) for the
  discovery, SOAP and HTTP-server code; that is that repo's responsibility, not
  this one's, and real-device testing against actual TVs follows the existing
  "Tested on" discipline (a format-compatibility matrix per renderer).

## Suggested phasing

0. **This design and the contract** (here). — done
1. **App side, against a fake service**: `CastController.qml` (one object for
   discovery and the session, hosted by `PlayerView` as the engine), the
   picker, the "Casting to <TV>" panel, `Cast.js`, and the tests. Lands
   entirely in this repo, provable without a TV. — done
2. **Service: server streams**: SSDP discovery + AVTransport control + status
   polling (`cast.js` in the videos service). Casts Jellyfin/PeerTube/UPnP
   stream URLs. — done
3. **Service: local files**: the scoped HTTP file server with Range, DIDL and
   sidecar subtitles, and the LAN-address handling (`httpserver.js`). — done
4. **Real devices**: the compatibility matrix against actual renderers (the
   LG webOS TV first), and a `tools/` helper to drive a cast over the bus. —
   to do, needs the service deployed.
