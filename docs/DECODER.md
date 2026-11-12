# Video decoder

Status: implemented for MP4/WebM/MKV/MOV/M4V when `ffmpeg` is installed. Images,
animated GIFs, and slideshow folders use the normal image path and do not
require ffmpeg, except for the disposal-method-3 GIF fallback described in
`docs/SCREENSAVER.md`.

## Contract

Video is an optional external process, not an in-process codec. Starkad runs:

```text
ffmpeg -nostdin -v error -protocol_whitelist file,pipe \
  -stream_loop -1 -re -i <source> -an -sn -dn \
  -vf fps=8,<fit-filter> -f rawvideo -pix_fmt rgba pipe:1
```

The filter scales, crops or pads each frame to the active screensaver canvas.
The host reads one deck-sized RGBA frame at a time from a non-blocking pipe.
There is no reader thread and no frame queue. One frame buffer is exposed at a
time; the caller copies it before the next pump. Pipe back-pressure is the
bounded queue, so latency cannot grow without limit.

`-re` paces input close to real time and `fps=8` fixes output at 8 fps. The
deck's USB/JPEG path is the real ceiling; a screensaver is a background moving
image, not a 60 fps display. Frames are consumed sequentially; the pump does not
select a newer frame and discard the current one.

The source is resolved to an absolute local path, must be a regular file, and
is passed as an argv element. There is no shell interpolation. The process is
launched through `/usr/bin/setsid --` when available so the process group can be
terminated cleanly.

## Lifecycle

1. Starting Video or opening Preview spawns ffmpeg and its process group.
2. The UI thread polls the pipe with a zero-timeout read. A complete frame is
   composited, sliced and sent through the normal key-image path.
3. Missing ffmpeg, an invalid file, a short frame, EOF, or a stall longer than
   5 seconds reports an error and falls back to the clock.
4. Wake, disconnect, close, error and shutdown kill the process group, reap it,
   close the pipe, free the frame and restore normal brightness.
5. Settings may remain open while the screensaver is active; only Preview blocks
   activation.

No audio, subtitles or data streams are decoded.

## Fit and composition

The ffmpeg filter produces the same canvas used by the image screensaver:

- gapless: `cols * key_w × rows * key_h`;
- bezel-aware: the virtual physical canvas including nominal gap bands.

The optional clock is drawn onto the frame before the normal key-slice path:

```text
source pixels -> deck canvas (W×H RGBA) -> key slices -> device JPEG
```

## Failure modes

- **ffmpeg absent:** `available()` is false; Settings explains and Clock is used.
- **Invalid or corrupt file:** process exit or short read marks the player failed.
- **Huge resolution:** ffmpeg scales before output; only one deck frame is held.
- **Slow decode or USB:** the pipe applies back-pressure; no unbounded queue.
- **App quits while playing:** close flag, process-group termination, wait.
- **File changes while playing:** restart on next activation; no mid-flight watch.
- **Remote URL:** refused; the source is a local path.
- **Malformed output:** discard the partial frame and treat EOF as failure.

## Tests

`tests/video_test.odin` generates a short H.264 MP4, opens it, consumes a frame,
checks dimensions and non-zero pixels, then closes and checks that the player
reports stopped. It skips only when ffmpeg is absent; a fixture encode failure
exits nonzero. The test does not verify OS-level child termination. Manual
Preview and hardware wake/teardown remain part of the beta checklist.
