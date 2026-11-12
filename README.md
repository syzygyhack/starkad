# Starkad

Starkad is a native Linux Stream Deck controller and editor, built in Odin with a
custom software renderer and SDL2 windowing. It aims at feature parity with
Elgato's official Stream Deck software, adds Linux-native integration, and can
run plugins written for Elgato's SDK through a bundled adapter.

See `docs/ASSESSMENT.md` for the benchmark against Elgato 6.x and
[`roadmap.md`](roadmap.md) for beta2 fixes and the v2 direction.

## Status

Beta. The first tester target is Debian 13/GNOME 48 with an X11 session and a
Stream Deck MK.2. See `docs/BETA.md` for the package, checklist and known
Wayland limits.

- Verified on a Stream Deck MK.2 (0fd9:0080): key rendering, input, brightness,
  serial and firmware reporting.
- Device table covers Original, Original V2, Mini, Mini MK.2, XL, XL V2, Plus,
  Pedal, Neo, Studio and MK.2 variants. Dial presses are decoded as virtual keys;
  touch strips are not mapped yet. Settings → Device labels the validated MK.2
  target and the experimental Plus/Neo/Studio limitations.
- Editor: profiles with per-app activation, pages, per-key actions, labels,
  32-icon library, custom key images, styles, gradients, accent theming,
  brightness, autosave, startup toggle, composed image/GIF/slideshow/video
  screensaver
  with its own brightness.
- Actions: shell command, open app/URL/file, hotkey (with recording), type text,
  volume, media, switch page, switch profile, back, system (lock/sleep/logout/
  screensaver), multi-action sequences with delays, plugins.
- Drag-and-drop: drag a key onto another to swap their contents, or drag an
  action from the palette onto a key.
- Plugin host: native JSON-stdio plugins, supervised and restarted, plus an
  Elgato SDK adapter (`scripts/elgato_bridge.py`) that runs Node plugins over
  the Elgato WebSocket protocol. Install plugins from a git URL, a
  `.streamDeckPlugin`/zip archive, or a local folder.
- Linux integration: X11 and Wayland input backends, PipeWire/Pulse/ALSA volume,
  MPRIS/playerctl media, xdg-open/gio, app focus detection, udev diagnostics,
  instance lock.

## Requirements

- Odin (tested with the current nightly)
- A C compiler and `ar` for the vendored stb libraries
- SDL2 runtime, libX11, libXtst
- Python 3 for the bundled plugins and the Elgato adapter
- Node.js for Elgato SDK plugins (and npm if the plugin needs a build step)

Optional, detected at runtime and shown in Settings:

| Need | Best backend | Fallbacks |
| --- | --- | --- |
| Hotkeys / typing | `wtype` (Wayland) | `ydotool`, `xdotool`, XTest |
| Volume / mute | libpulse (PulseAudio/PipeWire-pulse) | `wpctl`, `pactl`, `amixer` |
| Text input | XTest (X11) | wtype/ydotool/xdotool |
| Media | native MPRIS D-Bus | `gdbus`, `playerctl` |
| Open | `xdg-open` | `gio` |
| App focus | `xprop` | GNOME Shell `gdbus` |

On Debian/Ubuntu:

```
sudo apt install libsdl2-2.0-0 libx11-6 libxtst6 libxss1 python3
sudo apt install nodejs npm   # only for Elgato SDK plugins
sudo apt install wtype   # Wayland hotkeys/typing
```

## Build and run

```
./build.sh
./starkad
```

`build.sh` creates local symlinks to the runtime libraries in `lib/`, so `-dev`
packages are not required.

If the deck is not accessible, install the udev rule:

```
sudo sh scripts/install-udev.sh
```

Then unplug and replug the deck. Settings reports whether a deck is present but
unreadable, which is the usual permission failure.

## Install

```
sh scripts/install.sh          # installs to ~/.local by default
PREFIX=/usr/local sh scripts/install.sh
sh scripts/install.sh --no-udev
```

For beta testers who do not want to install system-wide, build a relocatable
tarball instead:

```
./scripts/package.sh
tar -xzf dist/starkad-0.2.0-beta1-linux-x86_64.tar.gz
./starkad-0.2.0-beta1-linux-x86_64/bin/starkad
```

`install.sh` installs the binary, assets, reference plugins, adapter, tray and
focus helpers and a desktop entry. It does not run `sudo` by default; pass
`--with-udev` (or `STARKAD_INSTALL_UDEV=1`) to install the udev rule, otherwise
run `sh scripts/install-udev.sh` yourself.

## Usage

- A tray icon is provided through StatusNotifierItem/AppIndicator where the
  desktop supports it (KDE, XFCE, and GNOME with the AppIndicator extension),
  with a legacy XEmbed fallback. It offers Show and Quit. Tray support needs
  `python3-gi`; without it the deck still works. `--no-tray` disables the helper.
- Closing the window hides Starkad instead of quitting: it keeps the deck open
  and keeps executing key actions. Launch the app again (or its desktop entry)
  to bring the window back. Use Settings → System → Quit, `Ctrl+Q`, or Ctrl+C
  in the terminal to stop it. The
  Stream Deck stores the rendered key images, not the actions; MK.2 hardware
  cannot execute commands on its own.
- Click a key to select it; use Test action to run it. Drag a key onto another key
  to swap their action, label, icon and style. `Ctrl+C` / `Ctrl+V` copy and paste
  a whole key, `Ctrl+X` cuts it and `Ctrl+D` duplicates it.
- Multi-select: `Ctrl+click` toggles keys, `Shift+drag` on the deck draws a
  marquee, `Ctrl+A` selects the page. Copy, cut, delete and paste work on the
  whole selection; group paste preserves the copied grid offsets.
- Assign actions from "Change". Palette rows can be dragged straight onto a key.
- Presets: the palette's Presets tab applies a complete key (action, icon,
  style, colours and state). Built-ins and plugin-provided presets apply on a
  click to the selected key; `Ctrl+Z` undoes the last key edit. See `docs/PRESETS.md`.
- Style: the four-tile visual picker selects icon-only, icon+label, title or
  value without ambiguous text labels. Built-in presets use icon-only where it
  makes sense.
- Steps: in the inspector, use **Add step** to make a key cycle through actions.
  Each press runs the current step and advances; step label, icon, background,
  style and action settings are editable, with reorder and a current-step marker.
- Settings uses a left tab rail: General, Device, Screensaver, Automation,
  Import & Export, and System. Automation contains app switching, variables and
  trigger management; Screensaver has its own tab.
- Triggers: **Settings → Automation → Manage** opens trigger events for
  interval, variable changes, app focus, deck connect/disconnect, key hold and
  key double-tap. Hold/double are trigger-based: the normal key action still
  runs unless you set it to none. Key-hold triggers can repeat while held. The editor scrolls long forms and validates
  variable names.
- Portable bundles: **Settings → Import & Export** exports a page or profile
  atomically and previews an import before changing config. Bundles validate
  actions, steps, indexes, command state and image paths first. A full config
  backup is kept before each save; use `--backup-config PATH` and
  `--restore-config PATH` for explicit copies and restoration.
- Multi Action: add steps, set a delay per step, and edit each step's settings.
- Hotkey: use "Record" and press the combination; Esc cancels.
- Type Text sends a string to the focused window.
- Mic Mute and Mute Speaker toggle the default source/sink. Their icon follows
  the real system mute state, so the key reads live even when another app
  changes it.
- Stateful keys: choose None, Mic, Speaker, Caps, Command or Var under STATE. The ON
  fields override icon, label, background and text colour while the state is
  active. With Command, any shell command that exits 0 counts as ON, which
  covers OBS, VPN, CI or other external status scripts.
- Custom key image: drop an image file onto a key, enter a path in the
  inspector's IMAGE field, or use **Browse** for the native file picker. Image
  paths are machine-local references, not embedded assets; exported page/profile
  bundles do not copy the image files. Plugin settings JSON is included in
  exports and may contain credentials.
- User plugins are stored outside the application tree under
  `${XDG_DATA_HOME:-~/.local/share}/starkad/plugins`; bundled reference plugins
  are seeded there on first run.
- Plugin settings: select a plugin key and edit PLUGIN SETTINGS (JSON), e.g.
  `{"apiKey": "..."}`. Starkad stores it and sends it as the plugin's settings
  object; Elgato plugins that read settings on appear pick it up immediately.
- Profiles: set "App Match (WM_CLASS)" and enable "Switch profiles with focused
  app" in Settings to activate profiles per application.
- Variables: labels and on-labels support `{{page.name}}`, mute state, profile
  names, media metadata and custom values; see `docs/VARIABLES.md`. Set Variable
  is available in the action palette, and commands receive `STARKAD_VAR_*`
  environment values.
- Screensaver: set an idle timeout in Settings. Modes are Clock, Image (still
  or animated GIF), Slideshow (folder) and Video (MP4/WebM/MKV when `ffmpeg` is
  installed). Images are composed across the whole
  deck; the card has its own brightness, fit and clock-overlay controls. The
  normal brightness is restored on wake. Use **Browse** beside the image,
  folder or video field to choose the source, and **Preview** in the
  Screensaver card to see the composed deck and video/GIF playback before
  leaving it idle. **Alignment** switches between gapless content and a
  bezel-aware virtual canvas; bezel gaps are nominal per model. Video audio is
  ignored and loops at 8 fps; see `docs/DECODER.md`.
- Sidebar, inspector and action palette scroll with the mouse wheel.
- Setup check: **Settings → System → Run check** or `starkad --doctor` reports
  config, deck access, udev, input/focus backends, Node, plugins and optional
  tools without modifying the configuration. **Input Test** sends a real text
  string or Ctrl+Alt+Shift+F12 through the active backend.
- Changes autosave; `Ctrl+S` saves now. Dragging the interface-scale slider
  previews the percentage and applies it on release, so the editor does not
  rebuild every texture per pixel. `Ctrl+=` / `Ctrl+-` adjust interface
  scale, `Ctrl+0` resets.

### Plugins

Install from the Plugins dialog or the CLI:

```
./starkad --install-plugin https://github.com/owner/streamdeck-plugin
./starkad --install-plugin ./local/plugin.sdPlugin
./starkad --install-plugin https://example.com/plugin.streamDeckPlugin
```

Git installs are cloned, every `.sdPlugin` in the repo is built with npm when
needed (TypeScript plugins), and each is installed into the plugin folder.
Elgato manifests are detected automatically and run through the adapter; native
Starkad manifests use the JSON-stdio protocol. The adapter finds Node from PATH,
Volta, nvm, fnm, `~/.local/bin`, or `STARKAD_NODE`, so desktop launches do not
depend on the shell PATH.

Use **Plugins → Browse** for known sources: the official Elgato Marketplace,
Elgato's plugin samples, the Stream Deck SDK, and a community GitHub search.
Download a plugin, then install it from the Plugins field. Plugin cards show
`READY` until first use; open **Info → Start** to load and test one immediately.

### Interface scale and rendering

Layout is expressed in a logical coordinate space, but every text run, icon,
panel and key preview is rasterized at the current physical pixel scale. Nothing
is upscaled by the compositor, so the editor stays sharp at 100%, 125% or any
window size. Scale is adjustable in Settings (85–135%) and persisted.

## Hardware support

| Device | PID | Keys | Status |
| --- | --- | --- | --- |
| Stream Deck MK.2 | 0x0080 | 15 | Verified |
| Stream Deck MK.2 Scissor / V2 | 0x00a5 / 0x00b9 | 15 | Protocol implemented |
| Stream Deck Original | 0x0060 | 15 | Protocol implemented |
| Stream Deck Original V2 | 0x006d | 15 | Protocol implemented |
| Stream Deck Mini / MK.2 / Discord | 0x0063 / 0x0090 / 0x00b3 | 6 | Protocol implemented |
| Stream Deck XL / XL V2 | 0x006c / 0x008f | 32 | Protocol implemented |
| Stream Deck Plus | 0x0084 | 8 | Keys + dial presses decoded |
| Stream Deck Pedal | 0x0086 | 3 | Input only |
| Stream Deck Neo | 0x009a | 8 | Keys + dial presses decoded |
| Stream Deck Studio | 0x00aa | 32 | Keys + dial presses decoded |

The transport lives in `src/device/linux.odin` behind `scan_devices`,
`open_device`, `set_key_image`, `set_brightness`, `drain_events`. A Windows or
macOS transport can implement the same operations with hidapi; the UI, renderer,
config and plugin protocol are platform-neutral.

## Plugin protocol

Native plugins are directories containing `manifest.json` and an executable.
Starkad seeds bundled plugins into `${XDG_DATA_HOME:-~/.local/share}/starkad/plugins`
on first run; installs go there unless `plugin_dir` is set in the Plugins dialog. See
`docs/plugin-protocol.md`. Minimal manifest:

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

The host sends `hello`, `will_appear`, `will_disappear`, `key_down`, `key_up`;
plugins answer with `set_title`, `set_subtitle`, `set_icon`, `set_image`, `log`.
Crashed plugins are restarted and their live contexts replayed.

Elgato SDK plugins are supported without modification: Starkad detects the
Elgato manifest, starts the plugin with the standard `-port/-pluginUUID/
-registerEvent/-info` arguments, and bridges the Elgato WebSocket protocol to the
stdio protocol. See `docs/plugin-protocol.md` for the mapping.

## Project layout

```
src/                 Odin sources
  render/            software rasterizer, fonts, icons, JPEG/BMP/PNG
  device/            Stream Deck protocol, models, Linux hidraw transport
  config/            profiles, pages, actions, JSON persistence
  dbus/              runtime-loaded libdbus-1 session bus and signal helpers
  mpris/             native MPRIS player tracking and direct controls
  actions/           capability detection and action backends
  plugins/           manifest loading, Elgato manifest adaptation, process host
  ui_shell.odin      window chrome, controls, sidebar
  ui_deck.odin       deck preview, drag targets
  ui_inspector.odin  key/page/profile inspector
  ui_modals.odin     palette, plugins, page dialogs
  ui_settings.odin   tabbed Settings and shared settings components
  filepicker.odin    zenity/kdialog native file picker
  screensaver/       image/GIF/video composition and decoder stream
  app.odin           state, device/plugin wiring, action execution
scripts/             package/install helpers, elgato_bridge.py
plugins/             bundled reference plugins (seeded into user data)
docs/                protocol, assessment, beta checklist
tests/               regression probes
```

## Tests

```
sh tests/run_all.sh
./starkad --selftest        # 133 UI/action checks
sh tests/cli_test.sh        # help, version, option validation and diagnostics
sh tests/package_test.sh    # extracted beta tarball starts
sh tests/plugin_install_test.sh # safe install, reinstall and traversal
python3 tests/bridge_test.py # Elgato bridge end-to-end (settings + key event)
sh tests/mpris_test.sh     # native MPRIS fake player on a private D-Bus session
./starkad --screenshot out.png --select 0 --modal settings   # diagnostic: no deck, no live config
./starkad --screenshot out.png --scale 125
./starkad --no-tray        # skip the tray helper
./starkad --reset-config   # back up and recreate a damaged config
./starkad --log-file PATH  # capture stdout/stderr for a bug report
./starkad --no-device      # editor/test run without opening the deck
```

## Troubleshooting

- **Deck not detected**: check `lsusb` for `0fd9:0080`, then install the udev
  rule (`sh scripts/install-udev.sh`).
  Settings shows "present but not readable" when permissions are the cause.
- **Hotkeys do nothing on Wayland**: native Wayland clients ignore XTest. Install
  `wtype` (or `ydotool`); Settings shows the active backend and warns when XTest
  is the only option.
- **Typing does nothing**: requires `wtype` or `xdotool`.
- **Elgato plugin shows READY but no display**: cards are READY until first use.
  Open **Info → Start** to load it, then check the error. Ensure Node.js is
  installed and the plugin's `CodePath` exists (reinstall from git to trigger the
  npm build). Adapter logs are written to `~/.cache/starkad/elgato_bridge.log`.
- **Tray icon is missing**: GNOME needs the AppIndicator extension; KDE and
  XFCE show StatusNotifier items directly. The helper also needs `python3-gi`.
  Use `--no-tray` if the desktop has no tray host.
- **No media control**: no MPRIS player is running. Media keys target whichever
  player is actually playing, remember the last player, and accept a per-key
  player pin.
- **Audio**: `wpctl` is preferred; `pactl` and `amixer` are used when present.

## Limitations

- Linux-only transport in this build.
- Touch strips and touch keys are not mapped yet; dial rotation is ignored.
- Long press, hold, double tap and repeat-while-held are available as trigger
  events, not per-key action slots; the normal action is additive.
- `--check-update` reports the latest GitHub release tag; `--restore-config`
  requires a restart.
- No firmware update yet.
- No plugin marketplace browser; install is by URL/path. Plugin Info shows the
  runtime, source, log path and a copyable report.
- Elgato property inspectors are not rendered as HTML. Plugin settings can be
  edited directly as JSON in the inspector (including API keys), and settings
  written by the plugin itself are persisted.
- SVG-only plugin artwork needs `cairosvg` available to the bridge; PNG/JPEG
  images and raster state art render without it.
- StreamController's Python plugin API is not supported (Elgato SDK and native
  JSON plugins are).

`tests/audio_test.odin` mutates the live session's default sink/source. It is
skipped unless `STARKAD_AUDIO_TEST=1` is set; run it explicitly when you want a
live libpulse verification.

## GNOME Wayland focus

Per-app profiles on native Wayland need the focus helper: install the bundled
extension with `scripts/install-gnome-extension.sh`, then log out and back in if
GNOME does not list it. It exports `com.starkad.Focus`; Settings reports the
backend as `gnome` when the extension is running. KDE/wlroots bridges are not
implemented yet.

## Text input on Wayland

When `STARKAD_UINPUT=1` is set, `wtype`/`ydotool` are absent and `/dev/uinput`
is writable, Starkad creates
a virtual keyboard and maps characters through the current XKB layout. This
reaches native Wayland clients, but only characters the layout can produce:
out-of-layout Unicode is refused rather than guessed. The portal/libei path for
full Unicode and consent-based input is still on the roadmap.

## KDE Wayland focus

Run `scripts/install-kwin-focus.sh`, then start `~/.local/bin/starkad-focus-bridge`
(or log out and back in). The script installs the KWin script, a user autostart
entry, and the small PyGObject D-Bus helper. Settings reports the backend as
`kwin` after the script reports its first focus change.
