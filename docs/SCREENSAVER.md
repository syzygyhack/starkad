# Screensaver scope

Status: implemented (static images, slideshow folders, animated GIF, and
MP4/WebM/MKV via an optional external `ffmpeg` process).

## Goal

Turn the idle deck from a repeated clock tile into a proper screensaver surface:
one composed image or animation across the whole deck, with legible clock
overlay, graceful fallbacks, and settings a normal user can understand.

## User jobs

- When the deck is idle, I want it to look intentional rather than showing the
  same moon icon on every key.
- When I return, I want any key or mouse movement to restore the deck
  immediately.
- When an image is missing or unreadable, I want the deck to fall back to a
  clock instead of going dark or showing broken tiles.

## Modes

1. **Clock** (default, current behaviour)
   - Clock tiles on every key; minute-boundary refresh.

2. **Image**
   - One image or animated GIF, composed across `cols × rows` keys.
   - Fit: `cover` (default), `contain`, `stretch`.
   - Optional clock overlay in the lower-right.
   - Accepted: PNG, JPEG, BMP, GIF; reject larger than 8192×8192 or
     unreadable files with a Settings warning.
   - GIFs loop at their embedded frame delays.

3. **Slideshow**
   - Folder of images; deterministic sorted order.
   - Interval 5–300 seconds; clean cut in v1.
   - GIFs use their first frame in slideshow mode.
   - Empty/unreadable folder falls back to Clock.

4. **Video**
   - One MP4/WebM/MKV/MOV/M4V file, looped by an external `ffmpeg` process.
   - Audio, subtitles and data streams are dropped.
   - Frames are scaled/cropped/padded to the deck canvas by ffmpeg at 8 fps.
   - Same Cover/Contain/Stretch fit modes as images.
   - Missing ffmpeg shows a Settings warning and falls back to Clock.
   - Video is opt-in. Ordinary images and GIFs decode in-process; only a
     disposal-method-3 GIF may use ffmpeg as a fallback.

The video process is started only when the screensaver activates (or Preview
opens), reads one deck-sized RGBA frame at a time through a non-blocking pipe,
and is torn down on wake, disconnect, error or shutdown. See
`docs/DECODER.md` for the process lifecycle and failure modes.

## Whole-deck composition

- **Gapless (default):** build a `cols * key_w × rows * key_h` canvas, fit the
  source into it, then slice contiguous key tiles.
- **Bezel aware:** build a virtual canvas that includes nominal gaps between
  key faces:
  - `virtual_w = cols * key_w + (cols - 1) * gap_x`
  - `virtual_h = rows * key_h + (rows - 1) * gap_y`
  - The gap is a fraction of the key face (`BEZEL_RATIO = 0.22`, currently
    16 px on a 72 px MK.2 key). This comes from the commonly measured ~3.5 mm
    gap against a ~16 mm key face; the ratio scales to 21 px on 96 px XL keys
    and 27 px on 120 px Plus keys. The device model does not report physical
    bezel geometry, so this is a calibrated estimate, not a per-revision spec.
  - Fit the source against the virtual canvas and sample each key at
    `col * (key_w + gap_x)` / `row * (key_h + gap_y)`. Gap bands remain unlit;
    continuous artwork keeps its physical pitch instead of being compressed
    into the key faces.
- Draw the clock/brand overlay in logical deck coordinates.
- Slice into key canvases, then hand each slice to the existing
  `device.set_key_image`.
- Keep the existing per-model rotation/flip handling in `set_key_image`; slices
  are always composed in logical key orientation.
- Key bezels still interrupt continuous art. The Preview masks gap bands in
  bezel-aware mode so the physical cut is visible before testing on hardware.
  Cover mode preserves focal content near the centre.

## State model

- `off`: screensaver disabled.
- `idle`: last input older than `screensaver_min`.
- `active`: frame visible.
- `waking`: first input received; restore page immediately, then redraw all keys.
- `error`: source missing/unreadable; show fallback clock; Settings shows the
  source error.
- Disconnect: the screensaver wakes and restores normal brightness; the deck is
  redrawn on reconnect. Hiding the window does not stop the deck.

Wake triggers: hardware key/mouse activity, desktop mouse/keyboard activity,
closing a modal, or app shown. Wake must be immediate and must not execute the
key action that woke the deck.

Activation uses desktop-wide idle on X11 (XScreenSaver) plus Starkad/deck
idle. SDL is told to allow the system screensaver (`SDL_VIDEO_ALLOW_SCREENSAVER`)
because SDL otherwise resets the X11 idle counter every ~30 seconds. Settings
modals do not block activation; the Preview modal does. Native Wayland has no
desktop-idle source yet, so it falls back to Starkad-only activity there.

## Configuration

Configuration fields (all optional, persisted in `settings`):

```json
{
  "screensaver_min": 20,
  "screensaver_mode": "clock",
  "screensaver_source": "",
  "screensaver_fit": "cover",
  "screensaver_align": "content",
  "screensaver_interval": 30,
  "screensaver_brightness": 30,
  "screensaver_clock": true
}
```

`screensaver_mode` is `clock`, `image`, `slideshow`, or `video`;
`screensaver_align` is `content` (gapless) or `bezel`.

Defaults: `clock`, `cover`, `content`, 30 seconds, clock overlay on for new
installs.

## Settings UI

The Settings modal has a Screensaver card:

- Idle timeout slider (`Off` … 60 min).
- Mode segmented: `Clock / Image / Slideshow / Video`.
- Image/GIF path, or slideshow folder path.
- Fit segmented: `Cover / Contain / Stretch`.
- Slideshow interval slider.
- Separate screensaver brightness slider (1–100%).
- Clock overlay toggle for image modes.
- Alignment segmented: Gapless / Bezel-aware.
- Status line showing the source error or a short description.

The card scrolls with the Screensaver tab; Preview opens a modal. Other Settings
modals do not block idle activation.

## Performance and limits

- Static/slideshow: compose once per image; send the deck once.
- GIF: compose and send one frame per embedded delay, clamped 50–2000 ms.
  Delays of 10 ms or less use 100 ms, matching browser behavior.
- Maximum 300 cached GIF frames; longer animations use their first frame.
- GIFs using disposal method 3 are decoded through ffmpeg when available
  because stb 2.30's multi-frame history pointer is unsafe for that mode;
  without ffmpeg they use their first frame.
- The Settings card has a **Preview** button for Image, Slideshow and Video. It
  opens a composed-deck preview and animates GIFs/video using the same frame
  timing as the hardware screensaver.
- Source files over 64 MiB and dimensions over 8192 are rejected (falling back
  to Clock). Animations over 300 frames or 256 MiB of decoded frame data fall
  back to a static first frame rather than growing host memory without bound.
- Slideshow mode decodes only the first frame of a GIF, avoiding a full
  animation cache per slide.
- No composition or device writes while the screensaver is inactive.
- JPEG encode quality stays at the existing 92.
- A full-deck send is synchronous; GIF frame rate is therefore bounded by USB
  and JPEG encode time. This is acceptable for typical GIF delays but is not a
  60 fps video path.

## Deck transfer benchmark

Measured on the physical MK.2 with a synthetic full-deck gradient:

- 15 key images at JPEG quality 92: ~26.7 ms per complete frame (~37 fps)
- one key image: ~4.1 ms
- full-screen `0x08` image at quality 92: ~43 ms (~23 fps)
- full-screen at quality 85/70: ~35 ms

Conclusion: the deck is not the limiting factor for a normal GIF. The key-image
path is faster than the full-screen command here, so the screensaver keeps
sending key tiles. The 480x272 full-screen command remains available for a
future wallpaper-style mode.

No files are saved on the deck. GIF frames live in host memory and each frame is
encoded and streamed over HID; the device only holds its display image memory.
Background/gallery slots exist but no animation playback command is documented.

## Implementation notes

- The renderer composes a whole-deck RGBA canvas and slices it into contiguous
  key tiles before handing each tile to `device.set_key_image`.
- Animated GIFs are decoded with stb_image's multi-frame API; frame delays are
  clamped to 50–2000 ms and at most 300 frames are cached. Disposal-method-3
  GIFs use ffmpeg when available and otherwise fall back to their first frame;
  over-300-frame GIFs also use their first frame.
- The deck brightness is set to `screensaver_brightness` on activation and
  restored to the saved normal brightness on wake, disconnect, or quit.
- Source paths accept `~/`.
- Settings changes are persisted immediately; an active screensaver is never
  edited underneath a modal.

## Acceptance tests

- Clock mode still updates on minute boundaries and wakes on first input.
- Static image covers the full deck with correct fit, no upside-down or mirrored
  tiles on MK.2, Mini and XL.
- Video loops, covers/contains/stretches correctly, and does not leave an
  ffmpeg process behind after wake or quit.
- Missing image/slideshow folder falls back to clock and reports a readable
  Settings status.
- Slideshow advances at the configured interval and skips unreadable files.
- GIF advances frames at its delays and loops.
- The screensaver brightness is applied while idle and normal brightness is
  restored on wake/disconnect/quit.
- No key action executes on the wake press.
- Settings serializes new fields and old configs load unchanged.
- Screenshot checks at 100%, 135% and minimum window size.
- Hardware smoke test: static image, GIF, slideshow with 3 files, wake latency,
  and 10-minute idle stability.

## Open decisions

1. Measuring and tuning real bezel geometry per model; the current gap is
   nominal and global.
2. Slideshow crossfades.
3. Whether continuous images should be one composed canvas (current) or
   per-key independent crops.

