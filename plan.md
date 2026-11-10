# Starkad input, focus and media plan

Goal: broad Linux compatibility and a Settings surface that reports capabilities
Starkad itself provides, with honest limitations instead of requiring external
tools for basic features.

## 1. X11 typing and hotkeys

Implement XTest text injection in-process as the X11 text backend.

- Read active XKB group and locked modifiers with XkbGetState.
- Resolve keysyms in the current group.
- Prefer legacy keysyms for Latin-1 and common symbols; use Unicode keysyms only
  when no legacy form exists.
- Allocate a scratch keycode pool from unused keycodes.
- Batch missing keysyms into one XChangeKeyboardMapping call per string; remap
  mid-string only when the pool is exhausted.
- XSync between remapping and synthetic key events.
- Compensate for Caps Lock and locked groups.
- Restore/clear scratch keycodes after the sequence.
- No watchdog. At startup clear only scratch keycodes whose mapping still looks
  like ours; never replay a stale keymap backup.
- XTest is the X11 text backend; installation guidance is for Wayland only.

## 2. App identity and X11 focus

- Define App_Identity: canonical id, desktop id, app_id, WM_CLASS instance/class,
  StartupWMClass, pid hint, display name, aliases.
- Normalize case and trailing `.desktop`; resolve desktop entries and aliases.
- Match exact canonical/alias first, explicit glob second; no silent substring
  matching for new profiles.
- Migrate legacy `app_match`: resolve unique strings to aliases; preserve
  unresolved values as flagged legacy patterns; surface ambiguity.
- Rename the field to "App match" and show the live identity in Settings.
- X11 focus: private Xlib connection, root PropertyChangeMask, PropertyNotify,
  `_NET_ACTIVE_WINDOW`, WM_CLASS. No xprop subprocess.
- Fail closed under Wayland; never use X11 focus for native Wayland windows.
- Ignore Starkad's own window.
- Add an App focus row with backend and current identity; disable per-app
  switching with an explanation when unavailable.

## 3. Shared D-Bus layer

- libdbus-1 loaded at runtime, one session connection.
- Integrate watches/timeouts into the app loop or use a dedicated thread with a
  queue.
- dbus_threads_init_default when multiple threads use it.
- Generic NameOwnerChanged/PropertiesChanged/method-call helpers.
- Reuse for MPRIS, portal input/clipboard, logind and the focus service.

## 4. Wayland input chain

1. wlroots: zwp_virtual_keyboard_manager_v1.
2. GNOME/KDE: RemoteDesktop portal + libei, with restore token.
3. Portal NotifyKeyboardKeysym/NotifyKeyboardKeycode fallback.
4. Unicode: Clipboard portal, then wlr/ext-data-control on wlroots, then
   Ctrl+Shift+U hex entry on IBus/GTK fields.
5. Opt-in uinput fallback; approximate for multi-layout sessions.

Portal UX:

- Explicit "Grant input access" action in Settings.
- Handle Closed/revoked sessions and offer re-grant.
- Detect restore-token support and state when consent is needed each launch.
- State clearly when non-layout Unicode cannot be typed.

## 5. MPRIS over D-Bus

- Track players by `org.mpris.MediaPlayer2.` prefix, preserving instance
  suffixes.
- NameOwnerChanged for player lifecycle; no rescan per press.
- PropertiesChanged for PlaybackStatus and Metadata.
- Seeked plus local interpolation for Position.
- Direct method calls for Play/Pause/Next/Previous/Stop.
- Async album-art fetch/cache; a Now Playing key later.
- CLI fallbacks only.

## 6. Audio via libpulse

- Preferred backend for PulseAudio and PipeWire's pulse server.
- pa_context plus mainloop; subscribe to state changes.
- Reconnect/backoff on server restart; re-resolve default sink/source on server
  changes.
- wpctl remains the pure-PipeWire fallback; pactl/amixer last resorts.
- Show active backend in Settings.

## 7. Focus backends

- X11: PropertyNotify events (above).
- wlroots: wlr-foreign-toplevel-management activated state. Do not use
  ext-foreign-toplevel-list-v1 as a focus source.
- KDE: runtime-loaded KWin script; Plasma 5 and 6 variants or feature detection;
  report through callDBus; unload on exit.
- GNOME: optional Shell extension, published on extensions.gnome.org; ESM for
  GNOME 45+; distinct "installed, log out to activate" state; maintain
  shell-version.
- Focus service logs sender and validates payload; internal backends report
  directly.

## 8. OpenURI

Keep xdg-open. Add gio fallback. Add org.freedesktop.portal.OpenURI only for a
Flatpak/sandboxed build.

## Priority

1. X11 XTest typing; App focus row; Wayland text guidance.
2. X11 focus events; app identity model; legacy migration; rename App match.
3. Shared libdbus layer.
4. Wayland input: virtual keyboard, portal/libei, Notify fallback, Unicode
   clipboard/hex fallback, opt-in uinput with explicit consent.
5. MPRIS over D-Bus.
6. libpulse audio.
7. wlroots focus, runtime KWin script, GNOME extension.
8. Album art and Now Playing key.
9. OpenURI portal only for Flatpak.

## Testing

- XTest under Xvfb with a keysym-recording client: multi-layout, Caps Lock,
  Unicode, pool exhaustion, remap batching.
- Virtual keyboard under headless Sway.
- Portal/libei manual matrix plus headless GNOME where feasible.
- Identity resolver fixtures: desktop entries, ambiguous StartupWMClass,
  Electron classes, legacy migration.
- MPRIS fake player on private D-Bus: instance suffixes, Seeked, metadata.

## Implementation status

Implemented:
- X11 XTest Unicode text injection with keysym pool, modifier/caps handling and
  restoration.
- X11 focus via PropertyNotify, WM_CLASS/PID, error trapping and Wayland
  fail-closed behavior.
- Canonical app identity, alias resolution, migration flags and ranking.
- Runtime-loaded libpulse audio backend with reconnect and live tests.
- Runtime-loaded libdbus + native MPRIS backend with NameOwnerChanged,
  PropertiesChanged, instance-preserving player tracking and direct controls.
- App focus/Text input rows, capability gating, legacy-match warning.
- OpenURI portal for Flatpak (falls back to xdg-open).
- Tests: mpris fake player (22), opt-in libpulse live probe (27), plus existing suite.
- Push-to-talk mute action (mic/output) with key-down unmute and key-up mute.
- GNOME Wayland focus bridge: `extensions/starkad-focus@starkad` exports
  `com.starkad.Focus.FocusChanged`; Starkad consumes it and reports `gnome`.
- KDE Wayland focus bridge: KWin script + `starkad_focus_bridge.py` helper
  exposing `com.starkad.FocusSink.SetFocus`; Starkad consumes the signal and
  reports `kwin`.
- WM_CLASS instance aliases and same-frame PropertyNotify focus refresh.
- Opt-in uinput text backend using libxkbcommon layout mapping and hotkeys
  (19/19 test); requires STARKAD_UINPUT=1 and Caps Lock off.
- Review-7/8/9 hardening: PTT concrete backend/device pinning and serialized
  release (pactl/wpctl numeric IDs), default refresh, test button disabled,
  plugin key-ups drained on disconnect; uinput paced output, modifier bounds/
  unwind, layout+variant detection with desktop-source ordering, recorder key
  names, Caps refusal for text; GNOME GetFocus handshake and owner-change
  invalidation; self-window filtering; focus resolved before hardware actions;
  instance-first identity resolution; KWin SetFocusEx compatibility;
  MPRIS invalidation refreshes, sender matching and shorter timeouts; pulse
  peak-channel volume; Hidden vs NoDisplay; GNOME 49-51 and KWin 6 metadata.
- Review-6 hardening: 32-byte DBusError ABI, drained dispatch queue, deferred
  MPRIS refresh outside the signal filter, reset guard during dispatch,
  per-channel volume scaling, no-autospawn libpulse connect, XDG precedence and
  hidden desktop entries, modifier bounds/restore safety.

Remaining:
- Wayland input: virtual-keyboard protocol, RemoteDesktop/libei, portal Notify
  fallback, Clipboard/hex Unicode fallback. Opt-in uinput is implemented for
  in-layout text and hotkey combos; out-of-layout runes are refused.
- wlroots foreign-toplevel focus bridge. GNOME and KWin bridges are implemented.
- MPRIS album art / Now Playing / Seeked interpolation UI.
- XTest crash-remnant cleanup at startup.
- WM_CLASS pid hint; ambiguity surfaced distinctly from unresolved.
