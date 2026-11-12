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
| Type text action | ✅ | ✅ wtype/xdotool |
| Multimedia (play/next/volume) | ✅ | ✅ MPRIS with playing-session targeting + wpctl/pactl/amixer |
| Multi-action with delays | ✅ | ✅ sequenced steps with per-step delay |
| Switch profile action | ✅ | ✅ |
| System actions (sleep/lock/screensaver) | ✅ | ✅ lock/sleep/logout/screensaver built-ins |
| Plugin platform | ✅ marketplace | ✅ native JSON + Elgato SDK bridge |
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

This pass improved hierarchy and readability (larger type scale, higher secondary
contrast, clearer selection ring, deck bezel/plate, equal-weight inspector actions),
and added scrolling for the sidebar and inspector so dense pages remain usable.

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
- Touch strip and dial rotation events for Plus/Neo/Studio; dial presses are
  decoded as virtual keys already.
- Firmware update path (HID feature reports).
- A rendered HTML property inspector for Elgato plugins (settings are editable as
  JSON in the inspector today).
- Windows/macOS transport behind the existing device interface.

## 5. Changes in this pass

1. Scale-correct, native-resolution rendering for the whole editor.
2. Interface scale control in Settings (85–135%) with persistence and keyboard shortcuts.
3. Multi-action: sequenced steps, per-step delay, step editing, plugin steps.
4. Text, Switch Profile and system (lock/sleep/logout/screensaver) actions.
5. Linux capability layer with automatic backend selection and a Settings panel that
   reports session, hotkey, typing, audio and media backends.
6. Device access diagnostics, serial-pinned device selection, instance lock.
7. Settings redesign: tabbed sidebar (General, Device, Screensaver, Automation,
   Import & Export, System), startup toggle, plugin path, config path and About.
8. UI polish: type scale, contrast, selection affordance, deck bezel, scrollable panes,
   pluralization, equal-weight inspector buttons.
9. Regression selftest covering selection, page switching, palette assignment, action
   execution, multi-action sequencing and drag-and-drop.
10. Drag-and-drop: key-to-key swap and palette-to-key assignment, plus image drop.
11. Per-app profile activation via WM_CLASS, with a startup toggle and debounce.
12. Per-key custom images and an idle screensaver that wakes on key press.
13. Hotkey recording in the inspector.
14. Plugin ecosystem: native JSON plugins plus an Elgato SDK adapter, plugin install
    from git/zip/folder with npm build, settings/global-settings persistence, and a
    supervised bridge with health backoff, stderr logs and restart.
15. Elgato plugin titles now drive `icon_label` keys, and the adapter answers
    `didReceiveSettings` so SDK v2 plugins render from their own settings.
16. Per-key plugin settings JSON editor, forwarded to Elgato plugins as their
    settings object and applied live.
17. Review pass fixes: frame scratch reset with owned persistent strings, cache
    keys allocated per entry, plugin key textures reused in place, SIGPIPE
    ignored, corrected evdev keycodes, safe installer argument passing, config
    backup on parse failure, plugin process reaping, and profile restoration.
18. Follow-up review fixes: deferred plugin display garbage, plugin settings
    written into the action, step-scoped contexts and key-up pairs, nonblocking
    plugin pipes, dial packet decoding, Mini rotation, DPI-based scaling,
    viewport-clamped modals, page/profile deletion confirmation, clipboard
    paste, image-drop fallback, screensaver wake/clock, and isolated test XDG
    dirs.
19. Second targeted review fixes: cloned plugin context keys, nonblocking stdin
    writes, per-key press capture for overlapping key-ups, key events no longer
    overwriting plugin-written settings, persistent settings for plugin revival,
    cache-key freeing, UTF-8-aware editing, manifest state images on setState,
    profile-scoped page cleanup, and clipboard memory release.
20. Interaction pass: whole-key clipboard (Ctrl+C/V/X/D), microphone icon and
    Mic Mute / Mute Speaker actions whose icon reflects the live system mute
    state, 9-column icon grid, and interface-scale crash fix. Scale changes no
    longer rebuild textures mid-draw; icon-cache buffers are returned as owned
    copies so draw and preview paths cannot double-free them.
21. Selection and state pass: multi-select with Ctrl+click, Shift+drag marquee,
    Ctrl+A, group copy/cut/delete and offset-preserving group paste; generic
    stateful keys with Mic, Speaker, Caps Lock and command providers and
    per-state icon/label/background/foreground overrides.
22. Review hardening: selection flags cleared on every page/profile transition,
    hardware/drop selections sync the primary key, group paste preserves rows
    and columns, duplicate finds a free slot, Caps Lock parsing ignores Num
    Lock, Shift-click uses a drag threshold, state commands run asynchronously
    with a timeout, and icon/texture cache keys are freed on eviction and load
    failure.
23. Scale interaction: the Settings scale slider previews the percentage while
    dragging and applies the new scale once on release. Texture caches rebuild
    once instead of per pixel of travel; keyboard scale changes still apply
    immediately.
24. Layout/typography pass: the deck sits in a dedicated stage with a responsive
    key grid, sidebar and inspector widths taper as scale grows, icon/background
    grids reflow by available width, and the settings shortcuts card compacts on
    short viewports. SDL's noisy X11 DPI report is snapped to 1.0 near 96 DPI,
    text uses float render destinations and physical-pixel snapping to avoid
    fractional resampling, and low-contrast micro-labels were raised.
25. Background operation: closing the window hides it and keeps the device
    handle and action loop alive; a second launch signals the existing process
    to show its window. Quit is explicit via Settings or Ctrl+Q. This matches
    the hardware model: key images live on the deck, but actions execute on the
    host.
26. Tray integration: a Python/PyGObject helper hosts a StatusNotifierItem via
    libayatana-appindicator when a watcher is present, with a legacy Gtk
    StatusIcon fallback, and forwards Show/Quit request files to the editor.
    The window icon is set at runtime and the installer adds hicolor icons and
    Icon/StartupWMClass to the desktop entry. Tray is optional and disabled by
    --no-tray.
27. UI simplification: removed the duplicate Settings/Plugins buttons from the
    sidebar in favour of the top-bar icon buttons, removed the landing-page
    brightness slider (Settings owns hardware brightness), removed the
    duplicate LIVE/connected chip, and replaced the full-height deck stage with
    a content-sized stage. Keys scale up to fill large windows instead of
    leaving a small deck in a large empty card.
29. Review polish: build.sh now resolves ldconfig without /sbin on PATH;
    --selftest/--screenshot run a diagnostic fixture without the live config,
    plugins or deck; palette content height is independent of scroll; Plugins modal height follows its rows,
    uses correct singular/plural and aligned install/status controls; Clear
    labels are distinct; Settings gets a Done action and right-aligned shortcut
    values; prev/mute icons were corrected; toolbar actions are labelled and
    the footer no longer repeats the key count.
28. Deck container: removed the inner bezel/casing entirely. The key grid now
    sits directly in the deck container, fills its usable width, and uses the
    container as the only visual boundary. Ctrl+C/SIGTERM now exit cleanly;
    SDL's signal-to-QUIT translation is disabled so window-close can still hide
    while terminal interrupts quit.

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
