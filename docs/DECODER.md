# Video decoder scope

Status: implemented for MP4/WebM/MKV/MOV/M4V when `ffmpeg` is installed.
Static images, animated GIF and slideshow folders remain independent of it.

## Recommendation

Use an **external ffmpeg rawvideo stream**, not libavcodec in-process.

Reasons:

- ffmpeg is already present on the target host and handles MP4, WebM, MKV,
  H.264/H.265/VP9/AV1 and hardware decode without adding a large ABI surface.
- The app already has a runtime-loaded-module policy for libdbus, libpulse and
  libxkbcommon. libavformat/libavcodec is a much larger surface with versioned
  ABI changes and no development headers on this host.
- ffmpeg performs scale/crop/pad and pixel conversion, so the app receives
  exactly `deck_w × deck_h × 4` bytes. The existing composition and key-slice
  path remains unchanged.
- Missing ffmpeg becomes a readable capability warning, not a build failure.

Do **not** pre-extract an entire video to PNG/JPEG first: arbitrary-length files
would consume unbounded disk and memory, and startup would block on the whole
transcode.

## Architecture

Module: `src/screensaver/video.odin`.

Public surface:

```odin
Video :: struct { ... }
video_available :: proc() -> bool
video_open :: proc(v: ^Video, path: string, w, h: int, fit: Fit, now: f64) -> bool
video_pump :: proc(v: ^Video, now: f64) -> ([]u8, Video_Status)  // Idle/Frame/Failed
video_error :: proc(v: ^Video) -> string
video_close :: proc(v: ^Video)
```

`video_open` starts:

```text
ffmpeg -nostdin -v error -protocol_whitelist file,pipe
  -stream_loop -1 -re -i <path>
  -an -sn -dn
  -vf fps=<fps>,<fit filter>
  -f rawvideo -pix_fmt rgba pipe:1
```

Filters:

- Cover: `scale=W:H:force_original_aspect_ratio=increase,crop=W:H`
- Contain: `scale=W:H:force_original_aspect_ratio=decrease,pad=W:H:(ow-iw)/2:(oh-ih)/2:black`
- Stretch: `scale=W:H`

`-stream_loop -1` provides looping. `-re` prevents ffmpeg running far ahead of
real time. `-an -sn -dn` drops audio, subtitles and data. Clamp `fps` to 1..10
and put it in the filter; do not rely on the app alone to throttle output.

Before starting, resolve the source to an absolute path and require a regular
local file. Reject URLs and directories. Set `-protocol_whitelist file,pipe`.
The current implementation sends ffmpeg stderr to `/dev/null`; a future
diagnostic pass can retain a bounded tail for better user-facing errors. The
command remains an argv array; no shell interpolation.

The process receives an argv array, never a shell string, so paths are not
interpolated into a command line. Add `-protocol_whitelist file,pipe` unless
remote input is explicitly desired.

## Frame pacing and teardown

The current implementation deliberately keeps I/O on the UI thread and never
blocks it on video. `video_pump` polls stdout with a zero timeout each tick,
reads only the bytes currently available, and returns a frame once exactly
`deck_w * deck_h * 4` RGBA bytes have arrived. There is no queue: the pipe's
bounded buffer applies back-pressure to ffmpeg, and a slow UI simply skips
frames rather than accumulating latency. This avoids a second thread and the
ownership/join complexity that comes with it.

`-re` keeps ffmpeg close to real time; `fps=8` in the filter is the disk/USB
budget for the 15-key JPEG path. A new frame is sent only when it completes, so
the deck never receives a partial tile.

Startup and stall timeout: 5 s without a complete frame marks the stream failed,
falls back to Clock and records a visible Settings error. On wake, disconnect,
error or shutdown, `video_close` kills the process group (when `setsid` was
used), reaps the child, closes the pipe and releases the frame buffer. The
process is launched through `/usr/bin/setsid --` when available so a crash
cannot leave `-stream_loop -1` running indefinitely.

## Settings and state

The fourth mode is `Video`.

Settings card:

- Mode segmented: `Clock / Image / Slideshow / Video`.
- Source: MP4/WebM/MKV path.
- Fit segmented: Cover / Contain / Stretch.
- Clock overlay toggle.
- Screensaver brightness slider (already implemented).
- Status line:
  - `Ready`
  - `ffmpeg not found — install ffmpeg`
  - `Could not decode this video`
  - `Video stopped`

Defaults: 5 fps, cap 10 fps. The deck's USB/JPEG path is the real frame-rate
ceiling; video should be a background moving image, not a 60 fps display.

State machine: `video_loading → video_running → video_failed`; waking or device
disconnect enters the same teardown path as image screensaver cleanup and
restores normal brightness.

## Fit and composition

ffmpeg outputs a frame sized to the active screensaver canvas. In gapless mode
that is the key-content grid; in bezel-aware mode it is the virtual canvas with
nominal gap bands, and key slices sample around those bands. The app draws the
optional clock directly onto that frame, then uses the same key-slice path as
image screensaver frames.

This keeps one rendering contract:

```text
source pixels → deck canvas (W×H RGBA) → key slices → device JPEG
```

No per-key video decoding, no video-specific key renderer.

## Failure modes

- **ffmpeg absent** — `available()` false; Settings explains; fallback clock.
- **Invalid/corrupt file** — process exits or produces short reads; show error,
  fallback clock, release process.
- **Huge resolution** — ffmpeg scales before output; only one deck frame is
  buffered in app memory.
- **Slow decode or USB** — `-re` and latest-frame dropping; no unbounded queue.
- **App quits while playing** — close flag + SIGTERM + wait; no orphan ffmpeg.
- **File changed while playing** — restart on next activation; do not watch files
  mid-flight.
- **Remote URL** — refused by default; the source field is a local path.
- **Malformed ffmpeg output** — discard partial frame; treat EOF as failure.

## Tests

Unit / offline:

- `available()` false when PATH is empty.
- argv construction has no shell metacharacter interpretation.
- `next_frame` rejects buffers shorter than one frame.
- partial read / EOF marks failure and tears down.
- close is idempotent and joins the reader.
- fit filter strings for all three fits.
- settings round-trip for `video` mode and source.

Integration (ffmpeg available):

- `tests/video_test.odin` generates a short H.264 MP4, opens it at 360×216,
  consumes a frame, verifies dimensions and non-zero pixels, then closes and
  checks the player stopped.
- The live Preview modal was manually verified end-to-end with a test pattern.
- Follow-up hardware pass: let it loop for several minutes, wake/close, and
  confirm no ffmpeg child remains.
- Invalid file → failure path and clock fallback (module and Settings warning).

Hardware:

- MK.2: static image, GIF, slideshow, video, brightness restore, wake latency.
- Mini/XL: tile orientation and frame rate.

## Acceptance criteria

- Video mode is opt-in; images and GIF never spawn ffmpeg.
- Missing ffmpeg never prevents Starkad from starting.
- No blocking read on the UI thread.
- Closing the screensaver always terminates ffmpeg.
- Video fits the whole deck, no stretching in Cover mode.
- Clock overlay remains legible.
- Normal brightness is restored on wake/disconnect/quit.
- Full test suite remains green; new video tests are skipped gracefully without
  ffmpeg.

## Alternatives rejected

- **libavcodec in-process** — too large an ABI/header burden for this codebase;
  no dev headers present; high review cost.
- **Pre-extract frames** — unbounded storage and startup latency.
- **GStreamer** — another runtime and plugin graph; no advantage over ffmpeg for
  a single looping local file.
- **GIF-only forever** — user explicitly wants MP4 if cheap; ffmpeg makes it
  cheap without a codec library.

## Effort estimate

- Module + process lifecycle: 1 focused implementation pass.
- Settings mode/source wiring: small.
- Tests and teardown hardening: comparable to the libpulse backend integration.
- Review focus: process lifetime, partial-frame reads, orphan cleanup, and
  whether 8 fps video frame sends starve the key/JPEG pipeline.
