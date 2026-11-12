# Starkad — assessment against Elgato's official Stream Deck software

Snapshot: 2026-11-12
Scope: product benchmark, gap analysis, and the engineering changes that brought
the beta to its current state.
Benchmark: Elgato Stream Deck 6.x (Windows/macOS) — the reference implementation for
the MK.2 and the rest of the current hardware line.

## 1. Executive summary

Starkad is a credible editor and runtime: it renders to the real MK.2, reads key
presses, drives profiles/pages, runs shell/open/hotkey/volume/media actions, supports
multi-actions, presets, per-app profiles, custom images, triggers, variables,
screensavers, and hosts plugins over a documented protocol while persisting
configuration safely. The remaining gaps are concentrated in hardware gesture
mapping, Elgato property inspectors, firmware updates, and Wayland validation rather
than the editor foundation.

On Linux, Starkad is already ahead of Elgato simply by existing natively. For the
validated MK.2 target it is a practical replacement today; the limitations table and
root `roadmap.md` are the authoritative current list.

## 2. Feature matrix

Legend: ✅ parity or better, ◐ partial, ✗ missing.

| Capability | Elgato 6.x | Starkad (this build) |
| --- | --- | --- |
| MK.2 keys, images, brightness, input | ✅ | ✅ verified on hardware |
| Original / V2 / Mini / XL / Plus / Pedal / Neo / Studio | ✅ | ◐ protocol table covers all; dials/touch not mapped |
| Hotplug + reconnect | ✅ | ✅ 3 s rescan, serial-pinned device selection |
| Profiles | ✅ | ✅ multiple profiles |
| Per-application profile switching | ✅ | ✅ WM_CLASS match, xprop/GNOME detection |
| Pages / folders + navigation | ✅ | ✅ pages + switch/back actions |
| Shell command action | ✅ | ✅ |
| Open app / URL / file | ✅ | ✅ xdg-open/gio |
| Hotkey action | ✅ | ✅ XTest, xdotool, wtype, ydotool fallbacks + recording |
| Type text action | ✅ | ✅ XTest, xdotool, ydotool, wtype, opt-in uinput |
| Multimedia (play/next/volume) | ✅ | ✅ native MPRIS + libpulse; wpctl/pactl/amixer fallbacks |
| Multi-action with delays | ✅ | ✅ sequenced steps with per-step delay |
| Switch profile action | ✅ | ✅ |
| System actions (sleep/lock/screensaver) | ✅ | ✅ lock/sleep/logout/screensaver built-ins |
| Plugin platform | ✅ marketplace | ◐ native JSON + best-effort Elgato Node bridge |
| Plugin marketplace / install UI | ✅ | ◐ curated Browse links; install from git/zip/local, list + reload |
| Icon library / custom key images | ✅ large library | ◐ 32 vector icons; per-key image path + drag-drop |
| Property inspector | ✅ | ◐ native key inspector; Elgato HTML property inspectors are not rendered |
| Drag-and-drop action assignment | ✅ | ✅ palette-to-key and key-to-key swap |
| Key press/release semantics for plugins | ✅ | ✅ key_down/key_up |
| Brightness control | ✅ | ✅ hardware feature report |
| Screensaver on idle | ✅ | ✅ clock/image/GIF/slideshow/video, preview, wake restore |
| Firmware update | ✅ | ✗ (read-only reporting) |
| Launch at login | ✅ | ✅ desktop autostart entry |
| Multi-device management | ✅ | ◐ serial preference; no device picker UI |
| Linux support | ✗ (no official app) | ✅ native |
| Wayland | n/a | ◐ depends on wtype/ydotool for injection |
| Config portability | ◐ export/import | ✅ plain JSON, atomic writes |

## 3. UX and visual comparison

Elgato's editor is a desktop app with a fixed hardware mockup, a large action library
on the left, and a property panel on the right; its visual language is light, dense and
utilitarian. Starkad's editor is a dark, editor-first three-pane layout with the deck
as the focal point.

Where Starkad is stronger:
- The deck preview is the primary canvas, with per-key rendering identical to what the
  hardware receives (same rasterizer), so what you see is what the deck shows.
- Theming is coherent: accent color drives selection, badges, sliders and key glows.
- Live plugin surfaces render at key resolution, including plugin images.
- No account, no telemetry, no cloud dependency.

Where Elgato is stronger:
- Action library breadth and search, a richer icon library, Marketplace install and
  rendered property inspectors.

The editor uses a dark, editor-first three-pane layout with a physical key grid
as the focal point, scalable typography, a selection ring, and scrollable sidebar
and inspector panes.

## 4. Engineering assessment

Strengths:
- Single-language Odin codebase with a software rasterizer and direct hidraw transport;
  no hidapi, no Electron, no runtime services.
- Layout and rendering are separated; configuration is schema-versioned JSON with
  atomic replace; plugin protocol is documented and supervised (health backoff, stderr logs and revive).
- Device protocol table is data-driven, so new hardware is a table entry plus optional
  dial handling.

Weaknesses found and addressed:
- Rendering was logical-resolution bitmaps upscaled by the compositor: text and edges
  blurred above 100% scale. Fixed by rasterizing every surface at physical pixel scale
  (`Tex_Cache.scale`), with cache invalidation on scale changes. Text, icons, panels,
  key previews and the logo now map 1:1 to physical pixels.
- Action dispatch used a string `switch` that the current Odin nightly miscompiled in
  one path, which is why "Test action" and deck keys could silently do nothing. All
  dispatch paths are now if/else chains.
- Missing Linux fallbacks: hotkeys assumed X11; volume assumed wpctl; text was absent.
  Added capability detection and backends: wtype/ydotool/xdotool/XTest, wpctl/pactl/
  amixer, gdbus/playerctl, xdg-open/gio.
- Device permission failures were silent. Now distinguished from "no device" and
  surfaced in Settings with the udev fix.
- Second instances could fight over hidraw/config. Added an advisory instance lock.
- Memory hygiene: toast/plugin display/search buffers and pending actions are freed;
  texture caches are bounded and cleared on scale change.

Remaining structural work:
- Touch strip, Neo touch keys, and dial rotation events for Plus/Studio; dial
  presses are decoded as virtual keys already.
- Firmware update path (HID feature reports).
- A rendered HTML property inspector for Elgato plugins (settings are editable as
  JSON in the inspector today).
- Windows/macOS transport behind the existing device interface.

## 6. Verification

- `./starkad --selftest`: 133/133 checks pass, including the scale preview/apply,
  plugin palette activation and ASAN run. The selftest uses an in-memory fixture
  and cannot read or overwrite the live config.
- `tests/multi_config_test.odin`: multi-action JSON round-trip with delays.
- `tests/plugins_test.odin`: both reference plugins load and update; the Elgato
  hello-world plugin registers, renders a title, and changes it on key_down.
- `tests/app_focus_test.odin`: session/backend detection and focused WM_CLASS.
- `tests/bridge_test.py`: Elgato bridge end-to-end (registration, settings_json,
  rendered title, key_down update).
- Memory: idle RSS flat at ~186–190 MB across 25 s headless runs after replacing
  per-frame cache-key leaks and reusing plugin key textures in place.
- Texture lifetime: deferred destruction after RenderPresent; ASAN selftest
  clean.
- Screenshots rendered at 1362×851 and at 125% scale; text confirmed crisp by review.
- Hardware: MK.2 opens, firmware/serial read, brightness and all 15 key images written.

## 7. Roadmap

This section is historical. The current release checklist and v2 plan live in
[`../roadmap.md`](../roadmap.md). The highest-value remaining work is per-key
gestures in the inspector, dial/touch support, out-of-box Wayland setup, portable
file flows, plugin property inspectors, keyboard-complete editing, and undo
history.
