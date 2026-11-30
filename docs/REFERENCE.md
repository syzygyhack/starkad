# Starkad reference

This is the maintained technical reference for Starkad. It covers the operator
workflow, the native plugin contract, and the implementation invariants that
contributors must preserve. The README is the short entry point; BETA.md is the
release checklist; `../roadmap.md` is the current plan.

## Part I — Operator reference

### Configuration, backups and bundles

Configuration lives at `$XDG_CONFIG_HOME/starkad/config.json`, normally
`~/.config/starkad/config.json`. A pre-save backup is written beside it as
`config.json.bak`; **Back up now** in Import & Export creates a separate
timestamped `config.json.manual.*` copy and shows its path. Migration and restore
may create `.bak.v0.*` and `.bak.pre-restore.*` copies. Saves are atomic and
private.

```sh
starkad --backup-config /tmp/starkad-config.json
starkad --restore-config /tmp/starkad-config.json
starkad --reset-config
starkad --check-update
```

`--restore-config` validates the file, preserves symlinks, refuses dangling or
cyclic targets, and writes a pre-restore backup before replacing the live file.
Previews are available for Image, Slideshow and Video; Clock mode has none.
Restart afterward. `--reset-config` is the explicit recovery path for a damaged
configuration; startup/autosave never overwrite a config that failed validation.

Import & Export creates versioned page or profile bundles. Export is atomic and
refuses an existing destination or a destination that resolves to the live
config or a backup. A save dialog is offered when the path field is empty.
Import validates the full action tree before changing anything, then previews.
Bundles preserve key indexes, steps, `app_match`, plugin settings and image
references. Page and profile switch targets are cleared because IDs are not
portable between installations. Image files are **not** embedded, and absolute
image paths are machine-local. Plugin settings JSON is included and may contain
credentials.

Export requires a fresh destination; delete or rename an old bundle first.

### Editor, steps, Multi Actions and presets

Select a key to edit it. Drag a key onto another to swap contents; drag a
palette row onto a key to assign an action. `Ctrl+C` / `Ctrl+V` copy and paste,
`Ctrl+X` cuts, `Ctrl+D` duplicates, `Ctrl+Z` undoes the last key edit.
`Ctrl+click`, `Shift+drag` and `Ctrl+A` support group operations.

A key has a base action plus optional `steps`. With steps present, each normal
press runs that step and advances; the runtime step index is memory-only and
wraps after the last step. Reset the index on page/profile change, Back,
replace, paste, swap, clear, undo and restart. A step can override label, icon,
background, foreground and style. While a step is active its visuals win; empty
fields inherit the key. Step actions run through the normal
executor; a delayed Multi Action does not advance the step index.

Multi Action chains actions with per-step delays. Plugin steps use the same
executor and receive step-scoped contexts (`#ksN` for key steps, `#sN` for
Multi Action steps). Push-to-talk is physical-press only and is rejected inside
Multi Actions and triggers.

Presets are complete key definitions, not a new action type. Applying one copies
action, label, icon, style, colours, state and on-state fields. The previous key
is kept in a one-slot undo buffer; applying another preset replaces it. Presets
are copies: editing the applied key never edits the catalog, and plugin actions
are not linked.

Built-in presets: Play/Pause, Next, Previous, Now Playing, Volume Up, Volume
Down, Speaker Mute, Microphone Mute, Push to Talk, Back, Lock Screen,
Screensaver and Caps Lock Indicator. Built-ins may not carry `state_command`,
page/profile targets, images or nested actions. Plugin presets may copy their
declared action and settings.

The palette has Actions and Presets tabs. Search filters the active tab and
switching tabs resets scroll. The Presets tab is hidden in Multi Action step
mode.

### Triggers

**Settings → Automation → Manage** edits triggers. Events are interval,
variable change, app focus, deck connect/disconnect, key hold and key double-tap.
Hold/double triggers are additive: the normal key action still runs unless it is
set to none. Hold triggers can repeat while held. Trigger actions use the same
executor as key actions.

Runtime state is memory-only: last fire time, last observed variable/focus/
device value, cooldown and repeat deadline. Arm a newly watched variable on its
first observed value without firing; fire only on a later change. A missing
variable invalidates the snapshot instead of comparing against stale data.
Commands and triggers use inert actions in tests; never execute system or
destructive actions in an automated test.

Interval triggers clamp to 1 s–24 h. Hold intervals clamp to 250 ms–10 s and
repeat intervals to 100 ms–60 s. Skip triggers while the screensaver is active.
Reset runtime state when the event, watched value or interval changes, and when
the trigger is added or deleted.

### Variables

Use `{{name}}` in labels and on-labels. Never use `${...}` or `$(...)`; shell
text is not rewritten. Unknown or malformed tokens are displayed literally.
Built-ins:

- `page.name`, `profile.name`
- `mic.muted`, `speaker.muted`, `caps`, `caps.lock`
- `media.status`, `media.title`, `media.artist`

Custom variables live in `Config.variables`; names use letters, digits, `_` and
`-`, and dots are reserved for built-ins. Runtime values are memory-only and
restart at config defaults. The Settings list is read-only for now; edit defaults
in `config.json` while Starkad is closed. The Set Variable action can create a
runtime variable.

Commands and command-backed states receive the normal environment plus
`STARKAD_VAR_*` entries. Names are upper-cased and punctuation becomes `_`;
inherited `STARKAD_VAR_*` entries are stripped. Built-ins win normalized
collisions. Values are never interpolated into shell text. Command-backed state
is polled about every 2.5 s; a variable change does not immediately rerun it.

State sources: None, Mic, Speaker, Caps, Media, Command, Var. Command is ON
when the command exits 0. Var is ON when the variable equals the configured
value, or is truthy when the value is empty. Media is ON while MPRIS reports
`Playing`. ON fields override icon, label, background and text colour.

### Desktop integration

| Need | Preferred | Fallbacks |
| --- | --- | --- |
| X11 hotkeys/typing | XTest in-process | `xdotool` |
| Wayland hotkeys/typing | `ydotool` on GNOME/KDE | `wtype` on wlroots, opt-in uinput |
| Volume/mute | native libpulse | `wpctl`, `pactl`, `amixer` |
| Media | native MPRIS | `gdbus`, `playerctl` |
| Open | `xdg-open` | `gio`, portal for Flatpak |
| X11 focus | Xlib PropertyNotify | GNOME Shell D-Bus |
| GNOME Wayland focus | bundled Shell extension | unavailable |
| KDE Wayland focus | KWin script + focus bridge | unavailable |

XWayland tools such as `xdotool` do not reach native Wayland clients. `wtype`
needs the virtual-keyboard protocol, which GNOME/KDE lack; use `ydotool` with its
daemon/socket available. `STARKAD_UINPUT=1` enables the opt-in uinput fallback
when `/dev/uinput` is writable; it maps the current XKB layout and refuses
out-of-layout text. Caps Lock must be off for uinput text.

MPRIS tracks `org.mpris.MediaPlayer2.*` players, preserves instance suffixes,
and reacts to `NameOwnerChanged`/`PropertiesChanged`. Media targets the player
that is actually playing and remembers the last player.

### Screensaver

Settings → Screensaver has Clock, Image, Slideshow and Video modes. Idle timeout
is 0–60 minutes. Image accepts PNG/JPEG/BMP/GIF and composes across the whole
deck. Slideshow uses a folder in deterministic sorted order and 5–300 s
intervals; GIFs use their first frame per slide. Video accepts
MP4/WebM/MKV/MOV/M4V and needs `ffmpeg`; audio/subtitles/data are dropped and
frames are fixed at 8 fps.

Fit: Cover, Contain, Stretch. Alignment: Gapless (`content`) or Bezel-aware
(`bezel`). Bezel-aware builds a virtual canvas with nominal gap bands
(`BEZEL_RATIO = 0.22`; about 16 px on MK.2), fits artwork to that canvas, and
samples each key at its physical pitch; gaps stay unlit. The ratio is a
calibrated estimate, not per-model geometry.

The screensaver has its own brightness (1–100%). Normal brightness and the
normal page are restored on wake, disconnect and shutdown. A wake press must not
execute its key action or arm a double-tap. Wake on hardware input, desktop
input, closing a Settings modal or showing the app. Preview opens a modal and
blocks idle activation until closed; other Settings modals do not.

Limits: source over 64 MiB or dimensions over 8192 fall back to Clock.
Animations over 300 frames or 256 MiB decoded data fall back to a static first
frame. GIF delays clamp to 50–2000 ms. Disposal-method-3 GIFs use ffmpeg when
available and otherwise their first frame. No files are stored on the deck;
frames are streamed over HID.

Video is an external ffmpeg process with `-nostdin -v error
-protocol_whitelist file,pipe -stream_loop -1 -re`, an argv path (no shell), and
a pipe to the UI thread. One RGBA frame is buffered; there is no reader thread or
queue. The UI polls with a zero-timeout read, and the pipe applies back-pressure.
A 5 s stall, EOF, short frame or unreadable file falls back to Clock. Close kills
the process group, reaps it, frees the frame buffer and restores brightness.

### Plugins

User plugins live under `${XDG_DATA_HOME:-~/.local/share}/starkad/plugins`;
bundled plugins are seeded there on first run. The Plugins dialog installs from
an HTTPS git URL, an HTTPS `.streamDeckPlugin`/zip archive or a local directory,
and exposes logs, status, Start, Remove and a curated Browse list (Elgato
Marketplace, samples, SDK and community search). Non-HTTPS remote sources are
rejected. Installing is explicit; Starkad does not silently install from a
Browse link, and an installed plugin ID must be removed before a different
source can replace it.

Installing a git, archive or local-folder plugin can run `npm install` /
`npm run build` before first use when a manifest lacks its `CodePath` and a
nearby `package.json` exists. Plugins run with the user's permissions; install
only trusted sources. `git` is required for HTTPS git URLs, `curl` for HTTPS
remote archives, and Python performs extraction.

Plugin cards show NOT STARTED until the runtime is requested. Start on the card
(or Info → Start) loads one
immediately, reports errors and offers a copyable report. Native stderr goes to
`${XDG_CACHE_HOME:-~/.cache}/starkad/plugins/<id>.log`; stdout is reserved for
JSON protocol messages. Elgato adapter logs go to
`${XDG_CACHE_HOME:-~/.cache}/starkad/elgato_bridge.log`. Native
`log` messages appear in the host's terminal/log output.

Plugin settings are JSON. Edits are sent as `set_settings`; native plugins should
handle that message for live updates, otherwise the new settings apply on the
next `will_appear`. Settings written by a plugin are persisted and replayed on
restart. Treat settings and reports as credentials when sharing.

### Troubleshooting

- **Deck not detected:** check `lsusb` for `0fd9` or Mirabox `5548:6670`, install
  the udev rule, replug.
  Settings distinguishes absent from present-but-unreadable.
- **Wayland hotkeys/typing:** install `ydotool` on GNOME/KDE and ensure its
  daemon/socket; `wtype` is for wlroots. XTest reaches only X11/XWayland.
- **Elgato plugin NOT STARTED but no display:** Start on the card or Info → Start; check Node, the plugin's
  `CodePath`, and `~/.cache/starkad/elgato_bridge.log`.
- **Tray missing:** install `python3-gi`, GTK 3 introspection and an
  AppIndicator runtime; GNOME also needs the AppIndicator extension.
- **Video unavailable:** install `ffmpeg`; video is the only mode that requires
  it (apart from disposal-3 GIF fallback).
- **Settings feel stale:** run `starkad --doctor`; it reports config, deck,
  udev, input/focus, Node and optional-tool status without modifying anything.

## Part II — Plugin author reference

### Native manifest

A plugin is a directory under the plugin root with `manifest.json` and an
executable command:

```json
{
  "id": "com.example.hello",
  "name": "Hello",
  "version": "1.0.0",
  "author": "You",
  "description": "Example plugin",
  "command": ["python3", "plugin.py"],
  "actions": [
    {
      "id": "hello",
      "name": "Hello",
      "icon": "bolt",
      "description": "Says hello",
      "default_style": "title"
    }
  ]
}
```

`command` is an argv array; the plugin directory is cwd. `icon` is a built-in
icon name or an image supplied through `set_image`. `default_style` is
`icon_label`, `title` or `value`. The host starts the process, sends `hello`, and
replays `will_appear` for live contexts after a restart.

### Messages

Host → plugin, one JSON object per line:

```json
{"type":"hello","host":"starkad","protocol":1}
{"type":"will_appear","context":"default/main/11","action":"clock","settings_json":"{\"titleKey\":\"on\"}"}
{"type":"will_disappear","context":"default/main/11"}
{"type":"key_down","context":"default/main/11","action":"clock","settings_json":"{\"titleKey\":\"on\"}"}
{"type":"key_up","context":"default/main/11","action":"clock","settings_json":"{\"titleKey\":\"on\"}"}
{"type":"set_settings","context":"default/main/11","settings_json":"{\"titleKey\":\"on\"}"}
```

Plugin → host:

```json
{"type":"log","message":"ready"}
{"type":"set_title","context":"default/main/11","title":"14:32"}
{"type":"set_subtitle","context":"default/main/11","subtitle":"Thursday"}
{"type":"set_icon","context":"default/main/11","icon":"clock"}
{"type":"set_image","context":"default/main/11","image":"images/face.png"}
{"type":"set_settings","context":"default/main/11","settings_json":"{\"titleKey\":\"on\"}"}
```

`context` is `<profile>/<page>/<key-index>`; steps append `#ksN` and Multi
Action steps append `#sN`. Treat it as opaque. `settings` (legacy array) and
`settings_json` (canonical JSON-object string) are both optional. `set_settings`
from the plugin is persisted and replayed on the next appearance. `set_image`
accepts an absolute path or a path relative to the plugin directory; PNG and
JPEG work, and an image replaces the generated face with an optional title.

### Presets extension

Native manifests may add `presets`. This is Starkad-specific; Elgato manifests
have no preset section.

```json
"presets": [{
  "id": "play",
  "name": "Play",
  "description": "Start playback",
  "action": "play_action",
  "label": "Play",
  "icon": "dot",
  "style": "icon_label",
  "bg": "emerald",
  "fg": "#FFFFFF",
  "settings_json": "{}"
}]
```

`action` must name an action in the same manifest. The loader drops missing or
duplicate IDs, empty names, unknown actions and malformed entries. Applying a
preset copies its action and settings; it does not link back to the plugin.

### Elgato SDK adapter

Elgato/OpenDeck Node plugins are supported on a best-effort basis. Starkad
recognizes the Elgato manifest, runs `scripts/elgato_bridge.py`, and starts the
plugin with `-port`, `-pluginUUID`, `-registerEvent` and `-info`. The bridge
translates native `will_appear`/`key_down`/`key_up`/`will_disappear` messages to
SDK `willAppear`/`keyDown`/`keyUp`/`willDisappear`, and translates SDK
`setTitle`, `setImage`, `logMessage`, `openUrl` and settings messages back.

The bridge persists per-plugin settings under
`${XDG_CONFIG_HOME:-~/.config}/starkad/elgato_settings_<uuid>.json` and globals
under `${XDG_CONFIG_HOME:-~/.config}/starkad/elgato_global_<uuid>.json`, answering
`getSettings`/`setSettings` and `getGlobalSettings`/`setGlobalSettings`. It
prefers `CodePathLin`, merges an optional `manifest.linux.json` overlay, and
advertises the connected deck's real grid size. HTML property inspectors are
served by the bridge on localhost and opened from the key inspector in a small
WebKit window when `python3-gi`/WebKitGTK is available; otherwise Starkad falls
back to the system browser. Inspectors are optional in the Elgato manifest: the
button appears only when the selected action declares `PropertyInspectorPath`
(or the plugin supplies a plugin-level path); actions without one use the JSON
settings field. Dial/touch events are not supported. Platform-specific native
binaries and SDK modules absent from the host may prevent a plugin from running
unchanged. Settings can also be edited as JSON in Starkad's inspector.

## Part III — Contributor implementation notes

### Module map and ownership

- `src/app.odin`: app state, device/plugin wiring, action execution, image and
  config integration.
- `src/ui_*.odin`: shell, deck, inspector, modals and Settings.
- `src/config/`: profiles, pages, actions, normalization and JSON persistence.
- `src/device/linux.odin`: hidraw transport, device table, event decoding.
- `src/actions/actions.odin`: XTest/uinput input, audio/media actions, OpenURI
  and capability detection; `src/pulse/`, `src/mpris/` and `src/dbus/` hold the
  runtime-loaded backends.
- `src/plugins/`: manifest loading, Elgato adaptation and process supervision.
- `src/screensaver/`: image/GIF composition and the external ffmpeg stream.
- `src/bundle/`: versioned page/profile bundle validation and encoding.

Persisted fields need a load/normalize/clone/free story. `load_config` decodes
into temporary memory, then deep-clones the whole config with `clone_config`;
every live key is therefore owned by construction and may be destroyed with
`config.destroy_key`. The `_owned` marker also marks undo/clipboard clones;
borrowed fixture and temporary preset keys are not owned. Deep-copy keys for
undo, clipboard and bundles, and never destroy a borrowed key whose fields point
at literals.

### Input, focus and media invariants

- X11 typing uses XTest with an XKB-aware keysym pool; restore scratch keycodes.
- Prefer native libpulse, then `wpctl`, `pactl`, `amixer`; report the active
  backend.
- MPRIS uses a runtime-loaded libdbus connection, tracks players by prefix and
  reacts to owner/property changes; do not rescan on every press.
- X11 focus uses PropertyNotify and WM_CLASS; fail closed under native Wayland.
- GNOME and KDE Wayland focus use the bundled extension/script and D-Bus sinks.
- Never target XWayland-only input at native Wayland clients silently.

### Screensaver and decoder invariants

- Compose a whole-deck RGBA canvas; slice key tiles in logical orientation and
  let `device.set_key_image` apply model rotation/flip.
- Keep gapless and bezel-aware geometry in one helper; the bezel gap is a
  nominal ratio, not a hardware query.
- GIF frames are host-memory-only; keep the source, decoded-byte and frame-count
  caps independent.
- Video is one external process and one frame buffer. No reader thread, no
  unbounded queue, no blocking read on the UI thread.
- On wake/disconnect/close/error: kill the process group, reap, close, free and
  restore brightness and the normal page.

### Verification

`sh tests/run_all.sh` covers config, device parsing, focus, plugins, multi-action
round-trip, variables, presets, plugin presets, bundles, triggers, screensaver,
video, MPRIS, CLI, package, install and the hardware-free selftest. `--selftest`
uses an in-memory fixture and never opens the deck or touches the daily config.
`tests/audio_test.odin` is opt-in because it changes the live audio session.
Hardware wake, hotplug, brightness restore, non-MK.2 timing and Elgato
Marketplace breadth remain physical tests.
