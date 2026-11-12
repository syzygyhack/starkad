# Starkad

Starkad is a native Linux controller and editor for Elgato Stream Deck hardware,
written in Odin with SDL2. It targets the everyday workflow of Elgato's Stream
Deck app while fitting Linux: hidraw access, X11 and Wayland input, native MPRIS,
Elgato plugin compatibility, and a self-contained editor.

The current release is **0.2.0-beta1**. The validated target is Debian 13 with
GNOME 48 on X11 and a Stream Deck MK.2; other models and Wayland work through the
same protocol paths but are less exercised.

## What it does

- Profiles with per-application activation, pages, and a key grid sized to the
  connected model (3–32 keys).
- Actions for shell commands, opening apps/URLs/files, hotkeys, typing, volume,
  media, page/profile navigation, system commands, multi-action sequences, and
  plugins.
- A visual key inspector with labels, icons, custom images, styles, gradients,
  per-state overrides, and action-specific settings.
- Steps and Multi Action sequences, presets, undo, multi-select, copy/paste,
  duplicate, and drag-to-swap.
- Triggers for intervals, variables, app focus, deck connect/disconnect, key
  hold and double-tap.
- Variables in labels and on-labels, with `STARKAD_VAR_*` exposed to commands.
- Clock, image, GIF, slideshow, and optional video screensavers composed across
  the whole deck.
- Native JSON-stdio plugins plus a best-effort Elgato SDK adapter for Node
  plugins. Platform-specific native binaries, rendered Elgato property
  inspectors, and non-MK.2 registration geometry are not covered.
- A setup check and doctor mode that report config, deck, udev, input, focus,
  Node, and optional-tool problems without modifying anything.

## Requirements

- Odin dev-2026-11a or a compatible development build, plus a C toolchain and
  `ar`. Set `ODIN_BIN` if the compiler is not on `PATH`. If the vendored stb
  archives are absent, Odin's `vendor/stb` directory must be writable so
  `build.sh` can build them.
- SDL2, libX11, libXtst, libXss, libpulse, libdbus, and ALSA runtime libraries.
- Python 3 for the bundled plugins and the Elgato adapter.
- Node.js for Elgato SDK plugins. npm is needed only when the plugin has a build
  step.

Optional tools are detected at runtime and shown in Settings:

| Need | Preferred backend | Fallbacks |
| --- | --- | --- |
| Hotkeys / typing | `ydotool` on GNOME/KDE Wayland | `wtype` on wlroots, `xdotool`, XTest |
| Volume / mute | libpulse (PulseAudio/PipeWire-pulse) | `wpctl`, `pactl`, `amixer` |
| Media | native MPRIS over D-Bus | `gdbus`, `playerctl` |
| Open | `xdg-open` | `gio` |
| App focus | `xprop` on X11 | GNOME Shell D-Bus |
| File pickers | `zenity` | `kdialog`, editable path fields |
| Video screensaver | `ffmpeg` | video mode unavailable |

On Debian/Ubuntu:

```sh
sudo apt install libsdl2-2.0-0 libx11-6 libxtst6 libxss1 libpulse0 \
  libdbus-1-3 libasound2 python3
sudo apt install nodejs npm   # only for Elgato SDK plugins
sudo apt install ydotool      # GNOME/KDE Wayland; wtype works on wlroots
```

## Build and run

```sh
./build.sh
./starkad
```

`build.sh` creates local symlinks to the runtime libraries, so `-dev` packages
are not required. If the deck is not accessible, install the udev rule:

```sh
sudo sh scripts/install-udev.sh
```

Then unplug and replug the deck. Settings distinguishes “no deck” from “present
but unreadable”, which is normally a permission problem.

Install into the user prefix:

```sh
sh scripts/install.sh
PREFIX=/usr/local sh scripts/install.sh
sh scripts/install.sh --no-udev
```

Or build the relocatable beta tarball:

```sh
./scripts/package.sh
tar -xzf dist/starkad-0.2.0-beta1-linux-$(uname -m).tar.gz
./starkad-0.2.0-beta1-linux-$(uname -m)/bin/starkad
```

## Using Starkad

- Closing the window hides the editor; the process and deck stay active. Reopen
  it from the desktop entry, the tray, or by launching the binary again. Quit
  from **Settings → System**, `Ctrl+Q`, or Ctrl+C in the terminal.
- Click a key to select it. Drag a key onto another to swap their contents, or
  drag an action from the palette onto a key. Use **Test action** to run a key
  without touching the hardware.
- `Ctrl+C` / `Ctrl+V` copy and paste keys, `Ctrl+X` cuts, `Ctrl+D` duplicates,
  and `Ctrl+Z` undoes the last key edit. `Ctrl+click`, marquee drag, and `Ctrl+A`
  support group operations.
- The palette has Actions and Presets tabs. Presets apply a complete key;
  `docs/PRESETS.md` lists the built-ins and the extension format.
- **Settings** uses a left tab rail: General, Device, Screensaver, Automation,
  Import & Export, and System. Automation contains app switching, variables, and
  triggers.
- **Add step** turns a key into a cycling sequence. **Multi Action** chains
  actions with per-step delays. PTT, plugins, and all other actions are available
  inside steps where the action model permits it.
- Custom key images can be dropped onto a key, typed into the inspector, or
  chosen with **Browse**. Image paths are machine-local references, not embedded
  assets; exported bundles do not copy the files.
- Stateful keys can follow mic, speaker, Caps Lock, a command exit status, or a
  variable, with separate ON icon/label/background/text overrides.
- App profiles use an **App Match (WM_CLASS)** value; enable app switching in
  Settings → Automation to activate them as focus changes.
- The tray helper provides Show and Quit through StatusNotifierItem/AppIndicator
  where available. It needs `python3-gi`, GTK 3 introspection and an
  AppIndicator runtime (`gir1.2-gtk-3.0` plus
  `gir1.2-ayatanaappindicator3-0.1` or `gir1.2-appindicator3-0.1` on Debian);
  use `--no-tray` to disable it.
- Plugin settings are JSON fields in the inspector. Edits are sent as
  `set_settings`; native plugins should handle that message for live updates,
  otherwise the new settings apply on the next `will_appear`. Treat these fields
  as credentials when sharing configs.
- **Settings → System → Run check** (or `starkad --doctor`) reports setup
  problems; **Input Test** sends a real text string or hotkey through the active
  backend.
- Labels and on-labels support `{{page.name}}`, mute/profile/media values, and
  custom variables. See `docs/VARIABLES.md`.
- The screensaver supports Clock, Image, Slideshow, and Video. It has its own
  brightness, fit, alignment, and clock overlay controls; normal brightness is
  restored on wake. Use **Preview** before leaving the deck idle. See
  `docs/SCREENSAVER.md` and `docs/DECODER.md`.

Changes autosave; `Ctrl+S` saves immediately. `Ctrl+=`, `Ctrl+-`, and `Ctrl+0`
adjust or reset interface scale. Rendering is rasterized at the physical pixel
scale rather than upscaled by the compositor.

## Plugins

Install from the Plugins dialog or the CLI:

```sh
./starkad --install-plugin https://github.com/owner/streamdeck-plugin
./starkad --install-plugin ./local/plugin.sdPlugin
./starkad --install-plugin https://example.com/plugin.streamDeckPlugin
```

Git installs are cloned, every `.sdPlugin` in the repository is built with npm
when needed, and each plugin is installed into the user plugin directory.
Elgato manifests are adapted automatically; native Starkad manifests use the
JSON-stdio protocol documented in `docs/plugin-protocol.md`.

Installing a git or archive plugin may run npm lifecycle/build scripts before
you ever press Start. Plugins execute with your user permissions. Install only
trusted sources, and review a plugin's manifest and build scripts if it comes
from outside the official samples. `git` is needed for git URLs; `curl` or
`wget` is needed for remote archives; Python performs archive extraction.

**Plugins → Browse** opens curated links to the Elgato Marketplace, Elgato's
plugin samples, the Stream Deck SDK, and a community GitHub search. Downloading
and installing remain explicit user actions; Starkad does not silently install
from a link. Plugin cards show `READY` until the runtime is requested; **Info →
Start** loads one immediately and reports startup errors.

Native and Elgato plugins are supervised. Crashed plugins are restarted with
backoff and their live contexts replayed. Adapter logs are written to
`~/.cache/starkad/elgato_bridge.log`; native plugin stderr goes to
`~/.cache/starkad/plugins/<id>.log`. Plugin stdout is reserved for the JSON
protocol and is consumed by the host; plugin `log` messages appear in the
host's terminal/log output. Plugin settings are JSON and may contain credentials,
so treat exported bundles and copied reports accordingly.

## Hardware support

| Device | PID | Keys | Status |
| --- | --- | --- | --- |
| Stream Deck MK.2 | `0x0080` | 15 | Verified |
| Stream Deck MK.2 Scissor / V2 | `0x00a5` / `0x00b9` | 15 | Protocol implemented |
| Stream Deck Original | `0x0060` | 15 | Protocol implemented |
| Stream Deck Original V2 | `0x006d` | 15 | Protocol implemented |
| Stream Deck Mini / MK.2 / Discord | `0x0063` / `0x0090` / `0x00b3` | 6 | Protocol implemented |
| Stream Deck XL / XL V2 | `0x006c` / `0x008f` | 32 | Protocol implemented |
| Stream Deck Plus | `0x0084` | 8 | Keys and dial presses decoded |
| Stream Deck Pedal | `0x0086` | 3 | Input only |
| Stream Deck Neo | `0x009a` | 8 | Keys only; touch controls not mapped |
| Stream Deck Studio | `0x00aa` | 32 | Keys and dial presses decoded |

The device transport is isolated in `src/device/linux.odin`; the UI, renderer,
config, and plugin protocol are platform-neutral. The device interface is the
first portability boundary, but a Windows or macOS port would also need
process supervision, POSIX signals/pipes, input injection, and desktop focus
integrations replaced or abstracted.

## Configuration and recovery

Configuration lives at `$XDG_CONFIG_HOME/starkad/config.json` (normally
`~/.config/starkad/config.json`). A backup is written beside it before each
save; the editor also supports explicit backup and restore:

```sh
./starkad --backup-config /tmp/starkad-config.json
./starkad --restore-config /tmp/starkad-config.json
./starkad --reset-config
./starkad --check-update
```

Restore validates the file before replacing the live config and keeps a
pre-restore copy. Restart afterward. Import & Export creates portable page or
profile bundles; imports are validated and previewed before they modify the
config. Bundles carry image references and plugin settings, not image files.

## Project layout

```text
src/                 Odin sources
  render/            software rasterizer, fonts, icons, images
  device/            Stream Deck protocol and Linux hidraw transport
  config/            profiles, pages, actions, JSON persistence
  actions/           capability detection and action backends
  plugins/           manifests, Elgato adaptation, process supervision
  screensaver/       image/GIF/video composition and decoder stream
  ui_*.odin          editor shell, deck, inspector, modals, settings
  app.odin           application state and wiring
scripts/             build/package/install helpers and Elgato bridge
plugins/             bundled reference plugins
docs/                protocol, feature and beta documentation
tests/               hardware-free regression probes
```

## Testing

```sh
sh tests/run_all.sh
./starkad --selftest        # 133 hardware-free UI/action checks
sh tests/cli_test.sh        # CLI, config safety and diagnostics
sh tests/package_test.sh    # extracted tarball starts and renders
sh tests/plugin_install_test.sh
python3 tests/bridge_test.py
sh tests/mpris_test.sh
```

`--screenshot` and `--selftest` use an isolated fixture and never read or write
the daily config. `--no-device` disables hardware access but otherwise runs a
normal editor with the real configuration. `--log-file` only mirrors process
output:

```sh
./starkad --screenshot out.png --modal settings --no-device --no-tray
./starkad --screenshot out.png --scale 125
./starkad --no-device
./starkad --log-file /tmp/starkad.log
```

`tests/audio_test.odin` mutates the live audio session and is skipped unless
`STARKAD_AUDIO_TEST=1` is set.

## Troubleshooting

- **Deck not detected:** check `lsusb` for `0fd9:0080`, then install the udev
  rule and replug. Settings reports “present but not readable” for permission
  failures.
- **Hotkeys or typing do nothing on Wayland:** native Wayland clients ignore
  XTest. On GNOME or KDE install `ydotool` and make sure its daemon/socket is
  running; `wtype` only works on compositors that expose the virtual-keyboard
  protocol. Settings shows the active backend, including the uinput fallback.
  XWayland-only tools such as `xdotool` do not reach native Wayland clients.
- **Elgato plugin shows READY but no display:** open **Info → Start**, check the
  error and `~/.cache/starkad/elgato_bridge.log`, and verify Node and the
  plugin's `CodePath`.
- **Tray icon missing:** GNOME needs the AppIndicator extension; the helper also
  needs `python3-gi`. Use `--no-tray` when the desktop has no tray host.
- **No media control:** no MPRIS player is running. Media keys target the player
  that is actually playing and remember the last player.
- **Audio:** native libpulse is preferred; `wpctl`, `pactl`, and `amixer` are
  fallbacks.
- **Video screensaver unavailable:** install `ffmpeg`; the rest of the app is
  unaffected.

## Limitations

- Linux transport only in this build.
- Touch strips, Neo touch keys, and dial rotation are not mapped. Dial presses
  are decoded on Plus and Studio; Neo has no dials. Plus/Neo/Studio support is
  labeled experimental until hardware validation is complete.
- Long press, hold, double tap, and repeat-while-held are trigger events, not
  per-key action slots. The normal key action remains additive unless set to
  none.
- Elgato property inspectors are not rendered as HTML. Plugin settings are JSON
  fields in the inspector, and settings written by the plugin are persisted.
- SVG-only plugin artwork needs `cairosvg`; PNG and JPEG artwork work without it.
- No firmware update support; Starkad reports the installed version.
- StreamController's Python plugin API is not supported. Elgato SDK plugins and
  native Starkad JSON plugins are.
- Keyboard traversal currently covers the deck, pages/profiles, and action dock.
  Buttons and fields inside Settings, Plugins, and the inspector are still
  primarily mouse-driven.

## Wayland notes

- Native Wayland clients do not accept XTest. Starkad uses `ydotool` on
  GNOME/KDE, `wtype` on wlroots desktops, or an opt-in `/dev/uinput` path; it does
  not silently pretend XTest works.
- With `STARKAD_UINPUT=1`, the uinput fallback maps characters through the
  current XKB layout. Out-of-layout Unicode is refused rather than guessed; the
  portal/libei path for full Unicode is still on the roadmap.
- Per-app profiles on GNOME Wayland need the bundled Shell extension:
  `scripts/install-gnome-extension.sh`, then log out and back in if GNOME does
  not list it.
- KDE Wayland focus uses `scripts/install-kwin-focus.sh` and the installed
  `starkad-focus-bridge` helper.
- Desktop-idle detection uses XScreenSaver on X11 and falls back to app-local
  idle on native Wayland until a compositor idle monitor is available.

## Contributing

Build and test before opening a change:

```sh
./build.sh
sh tests/run_all.sh
```

Keep tests hardware-free unless a test is explicitly opt-in, and never make a
destructive or system-changing action part of an automated test. Report bugs
with the output of `./starkad --doctor`, the session type, deck model/firmware,
reproduction steps, and the relevant logs. `~/.cache/starkad/starkad.log` exists
when launched with `--log-file` or from the supplied desktop entry. Remove API
keys, tokens, hostnames, and plugin settings before sharing a config; include
only a minimal sanitized config when the report requires it.

## Documentation

- `docs/BETA.md` — packaged beta, first-run checklist, reporting and known limits.
- `docs/plugin-protocol.md` — native plugin manifest and JSON-stdio messages.
- `docs/VARIABLES.md` — variable syntax, built-ins and `STARKAD_VAR_*`.
- `docs/PRESETS.md` — built-in presets and plugin preset extension.
- `docs/SCREENSAVER.md` — composition, fit/alignment and preview behavior.
- `docs/DECODER.md` — image/GIF/video decoding and external ffmpeg path.
- `docs/ASSESSMENT.md` — benchmark against Elgato 6.x and current verification.
- `roadmap.md` — beta release checklist, code-quality debt and v2 direction.

`plan.md`, `docs/ROADMAP.md`, `docs/PHASE2.md`, `docs/COMPANION.md`, and
`docs/OSS_PAIN_POINTS.md` are historical design and research notes; the root
`roadmap.md` is the current plan.
