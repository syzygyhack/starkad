# Starkad

Starkad is a native Linux controller and editor for Elgato Stream Deck hardware. It talks to your deck directly over hidraw and runs as an Odin/SDL2 desktop application, not an Electron or browser wrapper. It also has a best-effort adapter for Elgato Node plugins.

**Current alpha: 0.1.0.** It has been validated on Debian 13, GNOME 48 and X11 with a Stream Deck MK.2. Other models and Wayland use the same protocol paths but have had less testing.

![Starkad editor connected to a Stream Deck MK.2, with live Clock and CPU plugin keys](assets/readme/starkad-editor.png)

| Action palette | Plugins | Settings |
| --- | --- | --- |
| ![Action palette](assets/readme/starkad-palette.png) | ![Plugins](assets/readme/starkad-plugins.png) | ![Settings](assets/readme/starkad-settings.png) |

The editor mirrors your deck's key grid and follows hardware presses. Profiles can switch automatically when an app takes focus, and closing the window leaves the deck running.

What's included:

- **Profiles and pages** with per-app activation and a key grid that matches your model.
- **Actions** for shell, open app/URL/file, hotkey, typing, volume, media, navigation, system, Multi Action sequences and plugins.
- **Editing** with steps, presets, undo, multi-select, copy/paste, duplicate and drag-to-swap.
- **Automation** with interval, variable, focus, deck lifecycle, hold and double-tap triggers. Variables work in labels and, optionally, as command environment values.
- **Desktop integration** through X11 and Wayland input, native MPRIS media control and per-app profile switching.
- **Plugins**, both native JSON-stdio plugins and Elgato Node plugins through a best-effort adapter.
- **A self-contained screensaver** that can show a clock, images, GIFs, a slideshow or, optionally, video.
- **A setup check and a doctor mode.** Neither one changes your config or your deck.

Detailed behavior, backend selection and plugin contracts are in [`docs/REFERENCE.md`](docs/REFERENCE.md).

## Install a release

Published alphas live at [github.com/syzygyhack/starkad/releases](https://github.com/syzygyhack/starkad/releases). Each release carries a relocatable x86-64 tarball for Linux, a Debian package for Debian 13/Ubuntu 24.04 on x86-64, and a `SHA256SUMS` file.

Debian 13 / Ubuntu 24.04 (x86-64):

```sh
sudo apt install ./starkad_0.1.0_amd64.deb
starkad
```

The package installs the udev rule, desktop entry and icons. On other distributions, extract the tarball, install the udev rule, then run `./bin/starkad`:

```sh
tar -xzf starkad-0.1.0-linux-x86_64.tar.gz
cd starkad-0.1.0-linux-x86_64
sudo sh share/starkad/scripts/install-udev.sh
./bin/starkad
```

Download `SHA256SUMS` alongside the artifacts and verify with `sha256sum -c SHA256SUMS`. If no release is published yet, build from source below.

## Quick start

You'll need Odin dev-2026-11a or a compatible version, a C toolchain, `ar`, the SDL2, X11, XTest, XScreenSaver, PulseAudio, D-Bus and ALSA runtime libraries, and Python 3. Node.js is only needed for Elgato plugins, and npm only when a plugin has a build step. `build.sh` links against the runtime libraries, so you don't need any `-dev` packages. Set `ODIN_BIN` if Odin isn't on `PATH`. If the stb archives are missing, Odin's `vendor/stb` directory must be writable.

**1. Install dependencies** (Debian/Ubuntu):

```sh
sudo apt install libsdl2-2.0-0 libx11-6 libxtst6 libxss1 libpulse0 \
  libdbus-1-3 libasound2t64 libxkbcommon0 python3
sudo apt install nodejs npm   # Elgato plugins only
sudo apt install ydotool      # GNOME/KDE Wayland input
sudo apt install python3-gi gir1.2-webkit2-4.1  # optional in-app inspector window
```

**2. Build and run:**

```sh
./build.sh
./starkad
```

If your deck isn't detected, run `./starkad --doctor` or open **Settings → System → Run check**. If the deck is present but can't be read, install the udev rule with `sudo sh scripts/install-udev.sh` and replug it.

**3. Try it out.** Press a key on the deck and check that the editor follows. Assign an action, a hotkey and a Multi Action, then click **Test action**. Change the brightness, then unplug and replug the USB cable to confirm the deck reconnects. Open **Settings → Automation** to add variables, app switching or triggers.

Click a key to select it, drag an action from the palette onto it, or drag one key onto another to swap their contents. Closing the window hides the editor while the deck stays active; on stock GNOME the tray needs the AppIndicator extension, and `Ctrl+Q` (or Ctrl+C in the terminal) quits. Quit is also in **Settings → System**.

## Installing, packaging and extras

```sh
sh scripts/install.sh   # user install

# relocatable alpha tarball and Debian package
./scripts/package.sh
./scripts/package-deb.sh
arch="$(uname -m)"
tar -xzf "dist/starkad-0.1.0-linux-$arch.tar.gz"
cd "starkad-0.1.0-linux-$arch"
./bin/starkad
```

Starkad detects these optional tools at runtime: `wtype` (wlroots), `xdotool`, `wpctl`, `pactl`, `amixer`, `gdbus`, `playerctl`, `gio`, `zenity`/`kdialog`, `ffmpeg`, and `python3-gi` with GTK/AppIndicator for the tray. The tray is optional. It needs `python3-gi`, GTK 3 introspection and an AppIndicator runtime. If your desktop has no tray host, use `--no-tray`.

## Plugins

Install plugins from the Plugins dialog or from the command line:

```sh
./starkad --install-plugin https://github.com/owner/streamdeck-plugin
./starkad --install-plugin ./local/plugin.sdPlugin
./starkad --install-plugin https://example.com/plugin.streamDeckPlugin
```

**Plugins → Browse** opens curated links to the Elgato Marketplace, samples, the SDK and community search. Nothing is downloaded or installed until you choose to do it. Plugin cards show **NOT STARTED** until the runtime is requested; **Start** on the card (or Info → Start) loads a plugin and reports any errors.

Plugins run with your user permissions, so only install them from sources you trust. Git, archive and local-folder installs may run npm lifecycle or build scripts before first use. Remote sources must use HTTPS; archives need `curl` over HTTPS, and a plugin ID that is already installed cannot be replaced from a different source until it is removed. Native plugin stderr goes to `~/.cache/starkad/plugins/<id>.log` and the adapter logs to `~/.cache/starkad/elgato_bridge.log`. Plugin stdout is reserved for JSON.

**Elgato plugins** are supported on a best-effort basis and have been tested with the bundled Node sample. The adapter honors `CodePathLin` and `manifest.linux.json` and reports the connected deck's real grid size. If `python3-gi`/WebKitGTK is available, HTML property inspectors open in a small WebKit window. Otherwise they open in the system browser. Property inspectors are optional in the Elgato manifest and many actions don't define one, so for those actions Starkad shows its JSON settings field instead. Platform-specific native binaries, dial/touch events and missing SDK modules are not covered. The native plugin contract and settings are documented in [`docs/REFERENCE.md`](docs/REFERENCE.md).

## Hardware

| Device | PID | Keys | Status |
| --- | --- | --- | --- |
| Stream Deck MK.2 | `0x0080` | 15 | Verified |
| MK.2 Scissor / V2 | `0x00a5` / `0x00b9` | 15 | Protocol implemented |
| Original / Original V2 | `0x0060` / `0x006d` | 15 | Protocol implemented |
| Mini / Mini MK.2 / Discord | `0x0063` / `0x0090` / `0x00b3` | 6 | Protocol implemented |
| XL / XL V2 | `0x006c` / `0x008f` | 32 | Protocol implemented |
| Plus | `0x0084` | 8 | Experimental; keys and dial presses |
| Pedal | `0x0086` | 3 | Input only |
| Neo | `0x009a` | 8 | Experimental; keys only, touch unsupported |
| Studio | `0x00aa` | 32 | Experimental; keys and dial presses |
| Mirabox Stream Dock 293S | `0x6670` | 18 | Experimental; protocol independently implemented |

The transport is isolated in `src/device/linux.odin`. A Windows or macOS port would also need abstractions for process supervision, POSIX pipes and signals, input injection, and desktop focus integration.

## Limitations

Starkad is in alpha, and these are its current limits:

- Linux transport only.
- Touch strips, Neo touch keys and dial rotation are not mapped. Dial presses are decoded on the Plus and Studio. Plus, Neo and Studio support is experimental.
- Mirabox 293S support is experimental and has not been validated on hardware. Ulanzi decks are not supported.
- Hold, double-tap and repeat are trigger events, not separate per-key action slots. The key's normal action still runs as well.
- Elgato HTML property inspectors open in an optional WebKit window or the system browser, not inside the Starkad window.
- No firmware update support.
- StreamController's Python plugin API is not supported.
- Keyboard navigation covers the deck, pages/profiles and the action dock. Other controls are mostly mouse-driven.

## Configuration and recovery

Your configuration is stored at `$XDG_CONFIG_HOME/starkad/config.json`, and Starkad writes a backup before each save. You can also back up, restore or reset it yourself:

```sh
./starkad --backup-config /tmp/starkad-config.json
./starkad --restore-config /tmp/starkad-config.json
./starkad --reset-config
./starkad --check-update
```

Restore validates the file, preserves symlinks and saves a pre-restore copy. Restart Starkad after restoring. **Import & Export** creates validated page and profile bundles, and imports show a preview before anything changes. Image paths are machine-local, and plugin settings JSON may contain credentials. See [`docs/REFERENCE.md`](docs/REFERENCE.md#configuration-backups-and-bundles).

## Testing and contributing

Contributions are welcome. Build and run the tests before opening a change:

```sh
./build.sh
sh tests/run_all.sh
./starkad --selftest
sh tests/package_test.sh
python3 tests/bridge_test.py
```

`--screenshot` and `--selftest` use an isolated fixture and never read or write your daily config. `--no-device` turns off hardware access but still uses your real configuration. `--log-file` mirrors process output to a file. Tests should not need hardware unless they are explicitly opt-in, and destructive or system-changing actions never belong in automated tests.

When you report a bug, include your `--doctor` output, session type, deck model and firmware, steps to reproduce and any relevant logs. Before sharing a config, remove API keys, tokens, hostnames and plugin settings, and only include a minimal, sanitized config when the report needs one.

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

## Documentation and license

- [`docs/ALPHA.md`](docs/ALPHA.md): packaged release, validation checklist, bug reports.
- [`docs/REFERENCE.md`](docs/REFERENCE.md): operator reference, plugin contract and contributor notes.
- [`CONTRIBUTING.md`](CONTRIBUTING.md): build, test and pull-request expectations.
- [`roadmap.md`](roadmap.md): open alpha work, code-quality debt and v2 direction.
- [`SECURITY.md`](SECURITY.md): private vulnerability reporting and scope.

Starkad is released under the MIT License. See [`LICENSE`](LICENSE). Bundled third-party assets keep their own licenses; see [`THIRD_PARTY.md`](THIRD_PARTY.md). The Inter font is under the SIL Open Font License 1.1 (see `assets/fonts/README.md`), and the bundled Elgato sample plugin keeps its MIT copyright notice in its source.

Starkad is an independent project. It is not affiliated with, endorsed by, or sponsored by Elgato or Corsair. “Elgato” and “Stream Deck” are trademarks of their respective owners.
