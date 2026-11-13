# Starkad

Starkad is a native Linux controller and editor for Elgato Stream Deck hardware,
written in Odin with SDL2. It provides a full editor, direct hidraw access,
X11/Wayland input, native MPRIS, Elgato plugin compatibility, and a
self-contained screensaver without Electron or a browser runtime.

The current release is **0.2.0-beta2**. The validated target is Debian 13,
GNOME 48, X11 and a Stream Deck MK.2. Other models and Wayland use the same
protocol paths but are less exercised.

## Highlights

- Profiles with per-app activation, pages, and a key grid sized to the model.
- Actions: shell, open app/URL/file, hotkey, typing, volume, media, navigation,
  system, Multi Action sequences, plugins.
- Steps, presets, undo, multi-select, copy/paste, duplicate and drag-to-swap.
- Triggers for interval, variable, focus, deck lifecycle, hold and double-tap.
- Variables in labels and optional command environment values.
- Clock, image, GIF, slideshow and optional video screensavers.
- Native JSON-stdio plugins plus a best-effort Elgato Node adapter.
- Setup check and doctor mode with no config or deck mutation.

Detailed behavior, backend selection and plugin contracts live in
[`docs/REFERENCE.md`](docs/REFERENCE.md).

## Requirements

- Odin dev-2026-11a or compatible, a C toolchain and `ar`. Set `ODIN_BIN` if
  Odin is not on `PATH`; if the stb archives are absent, Odin's `vendor/stb`
  directory must be writable.
- SDL2, libX11, libXtst, libXss, libpulse, libdbus and ALSA runtime libraries.
- Python 3 for bundled plugins and the Elgato adapter.
- Node.js for Elgato plugins; npm only when the plugin has a build step.

On Debian/Ubuntu:

```sh
sudo apt install libsdl2-2.0-0 libx11-6 libxtst6 libxss1 libpulse0 \
  libdbus-1-3 libasound2 python3
sudo apt install nodejs npm   # Elgato plugins only
sudo apt install ydotool      # GNOME/KDE Wayland input
sudo apt install python3-gi gir1.2-webkit2-4.1  # optional in-app inspector window
```

Optional tools are detected at runtime: `wtype` (wlroots), `xdotool`, `wpctl`,
`pactl`, `amixer`, `gdbus`, `playerctl`, `gio`, `zenity`/`kdialog`, `ffmpeg`,
and `python3-gi` with GTK/AppIndicator for the tray.

## Build, install and package

```sh
./build.sh
./starkad

# user install
sh scripts/install.sh

# relocatable beta tarball
./scripts/package.sh
arch="$(uname -m)"
tar -xzf "dist/starkad-0.2.0-beta2-linux-$arch.tar.gz"
cd "starkad-0.2.0-beta2-linux-$arch"
./bin/starkad
```

`build.sh` links against the runtime libraries and needs no `-dev` packages.
If the deck is present but unreadable, install the udev rule and replug:

```sh
sudo sh scripts/install-udev.sh
```

Tray support is optional. It needs `python3-gi`, GTK 3 introspection and an
AppIndicator runtime; use `--no-tray` if the desktop has no tray host.

## First run

1. Run `./starkad --doctor` or **Settings → System → Run check** if the deck is
   not detected.
2. Press a key and confirm the editor follows the hardware.
3. Assign an action, a hotkey and a Multi Action; use **Test action**.
4. Change brightness and cycle the USB connection; confirm reconnect.
5. Open **Settings → Automation** to add variables, app switching or triggers.

Clicking a key selects it. Dragging a key onto another swaps their contents;
dragging a palette row onto a key assigns an action. Closing the window hides
the editor while the deck remains active. Quit from **Settings → System**,
`Ctrl+Q`, or Ctrl+C in the terminal.

## Plugins

Install from the Plugins dialog or the CLI:

```sh
./starkad --install-plugin https://github.com/owner/streamdeck-plugin
./starkad --install-plugin ./local/plugin.sdPlugin
./starkad --install-plugin https://example.com/plugin.streamDeckPlugin
```

Git and archive installs may run npm lifecycle/build scripts before first use.
Plugins run with your user permissions; install only trusted sources. `git` is
needed for git URLs, `curl` or `wget` for remote archives, and Python performs
extraction.

**Plugins → Browse** opens curated links to the Elgato Marketplace, samples, SDK
and community search. Downloading and installing remain explicit. Plugin cards
show READY until the runtime is requested; **Info → Start** loads one and reports
errors. Native stderr goes to `~/.cache/starkad/plugins/<id>.log`; adapter logs
to `~/.cache/starkad/elgato_bridge.log`. Plugin stdout is reserved for JSON.

Elgato plugins are supported on a best-effort, tested-with-Node-samples basis.
The adapter honors `CodePathLin` and `manifest.linux.json`, advertises the
connected deck's real grid size, and opens HTML property inspectors in a small
WebKit window when `python3-gi`/WebKitGTK is available, falling back to the
system browser. A property inspector is optional in the Elgato manifest; many
actions define none, and Starkad then offers its JSON settings field instead.
Platform-specific native binaries, dial/touch events and absent SDK modules are
not covered.
Native plugin contract and settings: [`docs/REFERENCE.md`](docs/REFERENCE.md).

## Hardware

| Device | PID | Keys | Status |
| --- | --- | --- | --- |
| Stream Deck MK.2 | `0x0080` | 15 | Verified |
| MK.2 Scissor / V2 | `0x00a5` / `0x00b9` | 15 | Protocol implemented |
| Original / Original V2 | `0x0060` / `0x006d` | 15 | Protocol implemented |
| Mini / Mini MK.2 / Discord | `0x0063` / `0x0090` / `0x00b3` | 6 | Protocol implemented |
| XL / XL V2 | `0x006c` / `0x008f` | 32 | Protocol implemented |
| Plus | `0x0084` | 8 | Keys and dial presses |
| Pedal | `0x0086` | 3 | Input only |
| Neo | `0x009a` | 8 | Keys only; touch unsupported |
| Studio | `0x00aa` | 32 | Keys and dial presses |
| Mirabox Stream Dock 293S | `0x6670` | 18 | Experimental; ported from StreamController |

The transport is isolated in `src/device/linux.odin`. A Windows/macOS port would
also need process supervision, POSIX pipes/signals, input injection and desktop
focus integrations abstracted.

## Configuration and recovery

Configuration lives at `$XDG_CONFIG_HOME/starkad/config.json`. A backup is
written before each save. Explicit recovery:

```sh
./starkad --backup-config /tmp/starkad-config.json
./starkad --restore-config /tmp/starkad-config.json
./starkad --reset-config
./starkad --check-update
```

Restore validates the file, preserves symlinks and writes a pre-restore copy.
Restart afterward. Import & Export creates validated page/profile bundles;
imports preview before changing anything. Image paths are machine-local and
plugin settings JSON may contain credentials. See
[`docs/REFERENCE.md`](docs/REFERENCE.md#configuration-backups-and-bundles).

## Project layout

```text
src/                 Odin sources
  render/            software rasterizer, fonts, icons, images
  device/            Stream Deck protocol and Linux hidraw transport
  config/            profiles, pages, actions, JSON persistence
  actions/           input, audio, media, OpenURI and capability detection
  plugins/           manifests, Elgato adaptation, process supervision
  screensaver/       image/GIF/video composition
  ui_*.odin          shell, deck, inspector, modals, settings
scripts/             build/package/install helpers and Elgato bridge
plugins/             bundled reference plugins
docs/                release checklist and technical reference
tests/               hardware-free regression probes
```

## Testing

```sh
sh tests/run_all.sh
./starkad --selftest
sh tests/package_test.sh
python3 tests/bridge_test.py
```

`--screenshot` and `--selftest` use an isolated fixture and never read or write
the daily config. `--no-device` disables hardware access but uses the real
configuration. `--log-file` mirrors process output.

## Contributing

Build and test before opening a change:

```sh
./build.sh
sh tests/run_all.sh
```

Keep tests hardware-free unless explicitly opt-in, and never put destructive or
system-changing actions in automated tests. Report bugs with `--doctor` output,
session type, deck model/firmware, reproduction steps, and relevant logs. Remove
API keys, tokens, hostnames and plugin settings before sharing a config; include
only a minimal sanitized config when the report needs it.

## Limitations

- Linux transport only.
- Touch strips, Neo touch keys and dial rotation are not mapped. Dial presses are
  decoded on Plus and Studio. Plus/Neo/Studio support is experimental.
- Mirabox 293S is experimental and unvalidated on hardware; Ulanzi decks are not
  supported.
- Hold/double/repeat are trigger events, not per-key action slots; the normal
  action remains additive.
- Elgato HTML property inspectors open in an optional WebKit window (or the
  system browser), not inside the Starkad window.
- No firmware update support.
- StreamController's Python plugin API is not supported.
- Keyboard traversal covers the deck, pages/profiles and action dock; other
  controls are primarily mouse-driven.

## License

Starkad is released under the MIT License. See [`LICENSE`](LICENSE).

Bundled third-party assets retain their own licenses: the Inter font is under
the SIL Open Font License 1.1 (see `assets/fonts/README.md`), and the bundled
Elgato sample plugin retains its MIT copyright notice in its source.

## Documentation

- [`docs/BETA.md`](docs/BETA.md) — packaged release, validation checklist, bug reports.
- [`docs/REFERENCE.md`](docs/REFERENCE.md) — operator reference, plugin contract and contributor notes.
- [`roadmap.md`](roadmap.md) — open beta work, code-quality debt and v2 direction.

`plan.md` and the superseded planning/research files are preserved in git
history, not as maintained documentation.
