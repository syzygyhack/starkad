# Starkad beta testing

Target: Debian 13 (trixie), GNOME 48, X11, Stream Deck MK.2. Wayland works
through the documented fallbacks but is not the primary validation target yet.

## Install a published beta

Download the tarball or Debian package and `SHA256SUMS` from
[GitHub Releases](https://github.com/syzygyhack/starkad/releases), then verify
the files you downloaded:

```sh
sha256sum -c SHA256SUMS
```

Debian 13 / Ubuntu 24.04 (x86-64) users can install the package directly; it
adds the udev rule, desktop entry and icons:

```sh
sudo apt install ./starkad_0.2.0-beta2_amd64.deb
```

For the tarball on another distribution:

```sh
tar -xzf starkad-0.2.0-beta2-linux-x86_64.tar.gz
cd starkad-0.2.0-beta2-linux-x86_64
./bin/starkad
```

## Build a local package

Maintainers can build the same artifacts locally:

```sh
./scripts/package.sh
./scripts/package-deb.sh
```

The extracted tree contains assets, reference plugins, the Elgato adapter, tray
helper and documentation under `share/starkad`. Configuration is written to
`$XDG_CONFIG_HOME/starkad/config.json`, normally
`~/.config/starkad/config.json`.

To add a desktop entry, run this from the extracted root:

```sh
./share/starkad/scripts/install-desktop.sh
```

Runtime packages and backend choices are listed in the README and
[`REFERENCE.md`](REFERENCE.md#desktop-integration). For GNOME/KDE Wayland input,
install `ydotool` and ensure its daemon/socket is running; `wtype` is for
wlroots. Elgato plugins need Node.js; npm is only needed when a plugin has a
build step. Tray support needs `python3-gi`, GTK 3 introspection and an
AppIndicator runtime. The optional plugin-inspector window
uses `python3-gi` plus `gir1.2-webkit2-4.1`; without it Starkad falls back to the
system browser. Video needs `ffmpeg`.

## Deck permissions

```sh
sudo cp ./udev/70-starkad.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger
```

Unplug and replug the deck. Settings distinguishes “no deck” from “present but
unreadable” and shows the udev instruction when permissions are the problem.

## First-run checklist

1. Run `starkad --doctor` (or `./bin/starkad --doctor` from the tarball) if the deck is not detected. It reports udev,
   session, input, focus and runtime problems without changing the config.
2. Start Starkad; the deck shows the default page and Settings reports model,
   serial and firmware.
3. Press a key and confirm the editor selection follows the hardware.
4. Bind a shell command, a hotkey and a Multi Action; run each with Test.
5. Change brightness; unplug/replug and confirm reconnect.
6. Open Plugins, start the bundled Clock or system monitor, then restart
   Starkad.
7. Assign an action by click and by keyboard (`Tab`, arrows, `Enter`).
8. Set an app match, focus that application, and confirm profile switching.
9. Preview the screensaver, wait for idle, then press a key to wake. Compare
   Gapless and Bezel-aware alignment on a continuous image. For Video, confirm
   looping, ignored audio and ffmpeg teardown on wake.
10. Close the window; confirm the process and deck stay alive. Reopen from the
    desktop entry, tray or binary. Quit from Settings or `Ctrl+Q`.
11. Run `starkad --help`, `--screenshot /tmp/starkad.png --no-device` and
    `--selftest`.
12. Back up from **Import & Export → Configuration Backup**, or use
    `--backup-config`; restore with `--restore-config` while the editor is
    closed. Check releases with `--check-update`.

## Reporting a problem

Include:

- Debian/GNOME versions and `echo $XDG_SESSION_TYPE`
- Stream Deck model, USB ID and firmware
- exact command, terminal output and whether a deck was connected
- reproduction steps, expected and actual behavior
- screenshots for visual issues
- relevant logs: `~/.cache/starkad/starkad.log` (when launched with `--log-file`
  or the desktop entry) and `~/.cache/starkad/plugins/*.log`
- a minimal sanitized `config.json` only if required

Remove API keys, tokens, hostnames and plugin settings before sending. Do not
send a full config unless the report genuinely needs it.

## User plugins

Bundled reference plugins are copied into
`${XDG_DATA_HOME:-~/.local/share}/starkad/plugins` on first run. New plugins live
outside the application tarball, so upgrades do not discard them. To use a
different directory, edit `settings.plugin_dir` in `config.json` while Starkad
is closed; there is no runtime Settings field for it.

## Beta limitations

- Dial rotation and touch strips are not mapped; dial presses are decoded on
  Plus and Studio. Neo touch keys are not mapped.
- Firmware updates are read-only; the installed version is reported.
- Elgato HTML property inspectors open in an optional WebKit window or the
  system browser, not inside the Starkad window.
- Video requires `ffmpeg`; audio is ignored and playback is fixed at 8 fps.
  Hardware long-run and wake teardown still need a dedicated pass.
- Windows and macOS transports are design targets only.
- Keyboard focus covers the deck, pages/profiles and action dock; other editor
  controls are primarily mouse-driven.
