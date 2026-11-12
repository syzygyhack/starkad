# Starkad beta testing

Target platform for the first beta: Debian 13 (trixie) with GNOME 48, X11
session, Stream Deck MK.2. Wayland is supported through existing fallbacks but
is not the primary validation target yet.

## Run the beta build

Build a relocatable tarball:

```sh
./scripts/package.sh
arch="$(uname -m)"
tar -xzf "dist/starkad-0.2.0-beta1-linux-$arch.tar.gz"
cd "starkad-0.2.0-beta1-linux-$arch"
./bin/starkad
```

To add a desktop entry for the extracted tree, run this from its root:

```sh
./share/starkad/scripts/install-desktop.sh
```

The extracted tree is self-contained: assets, reference plugins, the Elgato
bridge and the tray helper are under `share/starkad`. Configuration is written
to `$XDG_CONFIG_HOME/starkad/config.json` (normally
`~/.config/starkad/config.json`).

Runtime packages on Debian/Ubuntu:

```sh
sudo apt install libsdl2-2.0-0 libx11-6 libxtst6 libxss1 libpulse0 libdbus-1-3 libasound2 python3
```

For key input and typing on GNOME/KDE Wayland, install `ydotool` and make sure
its daemon/socket is running; `wtype` works on wlroots desktops. X11 uses XTest
in-process. XWayland-only tools do not reach native Wayland clients. For Elgato SDK plugins, install Node.js and npm. Tray support
needs `python3-gi`, GTK 3 introspection and an AppIndicator runtime
(`gir1.2-gtk-3.0` plus `gir1.2-ayatanaappindicator3-0.1` or
`gir1.2-appindicator3-0.1` on Debian), and on GNOME the AppIndicator extension. The **Browse**
buttons use `zenity` on GNOME or `kdialog` on KDE; both are optional, and path
fields remain fully editable without either. **Video screensaver** needs
`ffmpeg`; without it the mode is unavailable and the rest of the app is
unaffected.

## Deck permissions

```sh
sudo cp ./udev/70-starkad.rules /etc/udev/rules.d/
sudo udevadm control --reload-rules
sudo udevadm trigger
```

Unplug and replug the deck. Settings distinguishes "no deck" from "present but
unreadable" and shows the udev instruction when permissions are the problem.

## First-run checklist

0. Run `./bin/starkad --doctor` or open **Settings → System → Run check** if the
   deck is not detected. It reports udev, session, input, focus and runtime
   problems without changing the config.
1. Start Starkad; the deck shows the default page and Settings reports the
   model, serial and firmware.
2. Press a key and confirm the editor selection follows the hardware.
3. Bind a shell command, a hotkey and a multi action; run each with Test.
4. Change brightness; unplug/replug the deck and confirm it reconnects.
5. Open Plugins, browse the curated plugin sources, start the bundled Clock or
   system monitor, then restart Starkad.
6. Open the action dock; assign by click and by keyboard (`Tab`, arrows,
   `Enter`).
7. Set an app match, focus that application, and confirm profile switching.
8. Preview the screensaver, wait for the idle timeout, then press a key to wake.
   Compare Gapless and Bezel-aware alignment on a continuous test image; the
   latter should show unlit gap bands and preserve physical pitch. For Video,
   choose an MP4/WebM/MKV and confirm it loops; audio should be ignored and
   wake should terminate the ffmpeg child.
9. Close the window; confirm the process and deck stay alive. Reopen from the
   desktop entry (after `install-desktop.sh`), the tray, or the binary. Quit
   from Settings → System or `Ctrl+Q`.
10. Run `./bin/starkad --help`, `--screenshot /tmp/starkad.png --no-device` and
    `--selftest` (133 checks) to verify the packaged CLI.
11. Back up the config from **Import & Export → Configuration Backup**, or run
    `./bin/starkad --backup-config /tmp/starkad-config.json`. Restore with
    `--restore-config PATH` while the editor is closed.
12. Check the latest release with `./bin/starkad --check-update`.

## Wayland notes

- Native Wayland clients do not accept XTest. Starkad uses `ydotool` on
  GNOME/KDE, `wtype` on wlroots, or an opt-in `/dev/uinput` fallback; it does
  not silently pretend XTest works.
- Per-app profile switching on GNOME Wayland requires the bundled Shell
  extension (`sudo` is not needed):
  `./share/starkad/scripts/install-gnome-extension.sh`, then log out and back in
  if GNOME does not list it.
- Desktop-idle detection uses XScreenSaver on X11. On native Wayland it falls
  back to app-local idle until a compositor idle monitor is available.

## Reporting a problem

Include:

- Debian version, GNOME version, `echo $XDG_SESSION_TYPE`
- Stream Deck model, USB ID and firmware from Settings
- exact command, terminal output and whether a deck was connected
- steps to reproduce, expected and actual behavior
- screenshots for visual issues
- relevant logs, such as `~/.cache/starkad/starkad.log` (when launched with
  `--log-file` or from the desktop entry) and `~/.cache/starkad/plugins/*.log`,
  after removing API keys, tokens, hostnames and other private data
- a minimal sanitized `config.json` only if the report requires it; do not send
  plugin settings JSON without checking it for credentials

## User plugins

Bundled reference plugins are copied into
`${XDG_DATA_HOME:-~/.local/share}/starkad/plugins` on first run. Install new
plugins from the Plugins dialog or the CLI; they live outside the application
tarball, so upgrading Starkad does not discard them. To use a different plugin directory, edit
`settings.plugin_dir` in `config.json` while Starkad is closed; there is no
runtime Settings field for it.

## Beta limitations

- Dial rotation and touch strips are not mapped; dial presses are decoded.
- Firmware updates are read-only; Starkad reports the installed version.
- Elgato property inspectors are JSON fields, not rendered HTML.
- MP4/WebM/MKV screensavers require the optional `ffmpeg` binary; audio is
  ignored and playback is fixed at 8 fps. The idle screensaver and Preview use
  the same decoder path; hardware long-run and wake teardown still need a
  dedicated pass.
- Windows and macOS transports are design targets only.
- The keyboard focus model covers the deck, pages/profiles and action dock;
  buttons and fields inside Settings/Plugins are still primarily mouse-driven.
