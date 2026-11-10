# Open-source Stream Deck software: recurring pain points

Research snapshot: 2026-11-10. Pulled issue metadata from the three public
repositories and read representative threads. Counts exclude pull requests.

| Project | Stack | Snapshot |
|---|---|---|
| OpenDeck (`nekename/OpenDeck`) | Rust + TypeScript/Tauri | 2,397 stars, 273 issues, 32 open |
| StreamController (`StreamController/StreamController`) | Python + GTK | 1,148 stars, 361 issues, 34 open |
| Bitfocus Companion (`bitfocus/companion`) | TypeScript/Node + web GUI | 2,362 stars, 2,653 issues, 275 open |

The three are not direct peers. OpenDeck and StreamController are Linux desktop
replacements for Elgato's editor. Companion is a broadcast control surface with
a web admin UI and a very large module ecosystem. The overlap is what matters:
all three have to discover USB hardware, render button state, execute actions,
host third-party integrations, and survive desktop sessions.

The strongest signal is not a missing feature. It is **the number of failure
points between installing the app and getting a reliably working deck**.

## Cross-cutting complaint clusters

### 1. Device discovery, hotplug and reconnection

This is the most consistent theme. Users expect USB devices to behave like a
keyboard: plug in, sleep, wake, reconnect, continue. In practice:

- OpenDeck: "No devices detected but Stream Deck is semi-working"; malformed
  serial numbers; disconnected-device configurations.
  [#335](https://github.com/nekename/OpenDeck/issues/335),
  [#24](https://github.com/nekename/OpenDeck/issues/24),
  [#336](https://github.com/nekename/OpenDeck/issues/336)
- StreamController: KVM switching, unplug/replug, sleep/wake, and hotplug
  crashes require an app restart.
  [#142](https://github.com/StreamController/StreamController/issues/142),
  [#690](https://github.com/StreamController/StreamController/issues/690),
  [#652](https://github.com/StreamController/StreamController/issues/652)
- Companion: decks and network docks disappear, fail after reboot, or are
  detected as the wrong model.
  [#1564](https://github.com/bitfocus/companion/issues/1564),
  [#3770](https://github.com/bitfocus/companion/issues/3770),
  [#4503](https://github.com/bitfocus/companion/issues/4503)

Prediction for Starkad: a beta tester will unplug the deck, close the lid, or
switch a KVM and expect Starkad to recover without a restart. Any failure here
will be reported as "the app lost my deck", regardless of whether the hidraw
device actually re-enumerated.

### 2. Installation, permissions and packaging

Every project pays for Linux plumbing.

- OpenDeck must explain udev rules, Flatpak limitations, Wine and Node
  requirements, and warns against AppImage.
- StreamController has Flatpak permission, tray, namespace and "no decks found"
  reports. [#421](https://github.com/StreamController/StreamController/issues/421),
  [#375](https://github.com/StreamController/StreamController/issues/375),
  [#370](https://github.com/StreamController/StreamController/issues/370)
- Companion's Linux installer failed on plain Debian 13.
  [#4237](https://github.com/bitfocus/companion/issues/4237)

The recurring question is "why can't it see my deck?" and the recurring answer is
permissions, udev, sandboxing, or a missing runtime.

Prediction for Starkad: testers will run the tarball directly, skip the udev
step, and conclude the app is broken. A doctor/first-run check is worth more than
another action type.

### 3. Input simulation, hotkeys and Wayland

This is the weakest cross-desktop layer and the most dangerous place to promise
feature parity with Elgato.

- OpenDeck: input simulation crashed X11 sessions; the desktop permission prompt
  returns every login; uppercase text and key combinations fail.
  [#120](https://github.com/nekename/OpenDeck/issues/120),
  [#171](https://github.com/nekename/OpenDeck/issues/171),
  [#287](https://github.com/nekename/OpenDeck/issues/287),
  [#468](https://github.com/nekename/OpenDeck/issues/468)
- StreamController: "does not send input to the system"; wrong characters on
  non-US layouts; KDE/X11 focus backends burn CPU.
  [#477](https://github.com/StreamController/StreamController/issues/477),
  [#191](https://github.com/StreamController/StreamController/issues/191),
  [#644](https://github.com/StreamController/StreamController/issues/644)
- Companion: requests for proper modifiers, key down/up, global hotkeys and
  press duration. [#464](https://github.com/bitfocus/companion/issues/464),
  [#1505](https://github.com/bitfocus/companion/issues/1505),
  [#2401](https://github.com/bitfocus/companion/issues/2401)

The hard parts are not the key names. They are focus, layout, Unicode, modifier
state, key hold/release, and Wayland's refusal to accept synthetic X11 input.

Prediction for Starkad: "Hotkey does nothing" will be the most common action
complaint. The app should show the active backend, test the path in Settings, and
fail with a specific reason rather than silently doing nothing.

### 4. Stability, resource use and logs

Long-running desktop software exposes leaks and busy loops that short tests miss.

- OpenDeck: high CPU and unresponsive UI from an image-update loop; frozen
  HTML/webview plugin actions; shutdown delayed by the running app.
  [#408](https://github.com/nekename/OpenDeck/issues/408),
  [#445](https://github.com/nekename/OpenDeck/issues/445),
  [#261](https://github.com/nekename/OpenDeck/issues/261)
- StreamController: RAM use is a recurring question; a memory leak while the
  screen is locked; crashes during ordinary editing; logs grow without a cap.
  [#123](https://github.com/StreamController/StreamController/issues/123),
  [#203](https://github.com/StreamController/StreamController/issues/203),
  [#687](https://github.com/StreamController/StreamController/issues/687)
- Companion: "stuck on Unknown, waiting for webserver"; UI freezes on large
  option lists; slow GUI and failed bank loading.
  [#2405](https://github.com/bitfocus/companion/issues/2405),
  [#4494](https://github.com/bitfocus/companion/issues/4494),
  [#1992](https://github.com/bitfocus/companion/issues/1992)

Starkad's native core is an advantage here, but the plugin bridge and image
pipeline still need budgets: log rotation, a decoded-image cap, a bounded frame
time, and a clean shutdown path that never delays logout.

### 5. Plugin and module support

Plugin ecosystems create more support load than they remove.

- OpenDeck: one plugin stops working, another cannot connect; plugin archives can
  install unintended extra plugins; store metadata is thin.
  [#94](https://github.com/nekename/OpenDeck/issues/94),
  [#502](https://github.com/nekename/OpenDeck/issues/502),
  [#485](https://github.com/nekename/OpenDeck/issues/485)
- StreamController: the plugin store fails to load; plugins have poor
  descriptions and no repository link; dependencies are unclear.
  [#108](https://github.com/StreamController/StreamController/issues/108),
  [#646](https://github.com/StreamController/StreamController/issues/646),
  [#105](https://github.com/StreamController/StreamController/issues/105)
- Companion: 700+ modules, but module requests, OAuth, store refresh failures
  and version pinning remain ongoing work.
  [#2546](https://github.com/bitfocus/companion/issues/2546),
  [#3425](https://github.com/bitfocus/companion/issues/3425),
  [#545](https://github.com/bitfocus/companion/issues/545)

Companion's advantage is breadth. OpenDeck and StreamController's vulnerability
is compatibility. Starkad's Elgato SDK bridge has the same exposure: a plugin
that works under Elgato software but not under Starkad is a high-severity bug in
the user's eyes.

The missing piece in Starkad is not a marketplace. It is a **compatibility and
diagnosis surface**: plugin source, manifest validation, required runtime,
last error, log path, and a clear "works / partially works / unsupported"
statement.

### 6. Configuration, profiles, pages and import/export

Users reorganise their decks constantly, and they expect that work to survive
upgrades and machine changes.

- OpenDeck: app-based profile switching fails on COSMIC; a profile named
  "Default.json" replaces the default; backups are requested.
  [#460](https://github.com/nekename/OpenDeck/issues/460),
  [#214](https://github.com/nekename/OpenDeck/issues/214),
  [#311](https://github.com/nekename/OpenDeck/issues/311)
- StreamController: automatic page switching misses windows; settings do not
  persist; import crashes.
  [#215](https://github.com/StreamController/StreamController/issues/215),
  [#601](https://github.com/StreamController/StreamController/issues/601),
  [#334](https://github.com/StreamController/StreamController/issues/334)
- Companion: importing a full configuration can crash; users want portable mode
  and backup restore. [#1561](https://github.com/bitfocus/companion/issues/1561),
  [#1465](https://github.com/bitfocus/companion/issues/1465),
  [#4397](https://github.com/bitfocus/companion/issues/4397)

Starkad already has atomic saves, bundle preview, page/profile export, a
whole-config backup/restore path and a version-0 migration. The remaining gap
is **migration coverage for future schema versions and richer import from other
tools**. A beta tester who loses a profile will not care that the write was
atomic.

### 7. UI scale, layout and text rendering

Complaints cluster around the editor, not the deck image.

- OpenDeck: canvas zoom and layout requests; icons overwritten by plugin events.
  [#469](https://github.com/nekename/OpenDeck/issues/469),
  [#283](https://github.com/nekename/OpenDeck/issues/283),
  [#152](https://github.com/nekename/OpenDeck/issues/152)
- StreamController: poor font rendering, animated GIFs slowing the UI, clipping
  and scaling bugs. [#657](https://github.com/StreamController/StreamController/issues/657),
  [#654](https://github.com/StreamController/StreamController/issues/654),
  [#683](https://github.com/StreamController/StreamController/issues/683)
- Companion: XL rendering scales poorly; wrong model layout; button text does
  not fit; font size is a common request.
  [#687](https://github.com/bitfocus/companion/issues/687),
  [#1174](https://github.com/bitfocus/companion/issues/1174),
  [#2237](https://github.com/bitfocus/companion/issues/2237)

Starkad's physical-pixel rendering is a real differentiator. Keep testing at
100/125/135/150/200%, across two monitors, with long labels and plugin-supplied
images. The failure mode is not a blurry texture; it is clipped or overlapping
text at a scale the developer never used.

### 8. Idle, sleep, wake and shutdown

A Stream Deck app is expected to be invisible until needed.

- OpenDeck: deck display sleep is requested; system shutdown is delayed.
- StreamController: deck does not wake properly; app prevents the computer from
  sleeping. [#112](https://github.com/StreamController/StreamController/issues/112),
  [#458](https://github.com/StreamController/StreamController/issues/458)
- Companion: locks up after idle; screensaver request remains open since 2019.
  [#1314](https://github.com/bitfocus/companion/issues/1314),
  [#428](https://github.com/bitfocus/companion/issues/428)

Starkad is ahead on screensaver composition and idle detection. The remaining
risk is the unglamorous part: wake repaint, deck brightness restore, video
process teardown, and a shutdown that returns the session immediately.

### 9. Hardware breadth and missing interaction primitives

The ecosystem keeps adding surfaces: Plus, Neo, Studio, Pedal, XL, Mini, network
docks, third-party controllers. Software lags.

- OpenDeck: Plus LCD layouts, Neo touch, pages inside profiles.
  [#345](https://github.com/nekename/OpenDeck/issues/345),
  [#169](https://github.com/nekename/OpenDeck/issues/169),
  [#404](https://github.com/nekename/OpenDeck/issues/404)
- StreamController: Plus support, touchscreen swipes, dial actions that only
  work once. [#43](https://github.com/StreamController/StreamController/issues/43),
  [#169](https://github.com/StreamController/StreamController/issues/169),
  [#294](https://github.com/StreamController/StreamController/issues/294)
- Companion: Plus swipes, Studio buttons sticking, Neo touch order.
  [#2227](https://github.com/bitfocus/companion/issues/2227),
  [#4596](https://github.com/bitfocus/companion/issues/4596),
  [#4594](https://github.com/bitfocus/companion/issues/4594)

Long press / hold / double tap was the clearest interaction gap across all
three; Starkad now covers it with trigger events, including repeat-while-held:

- OpenDeck [#254](https://github.com/nekename/OpenDeck/issues/254)
- StreamController [#110](https://github.com/StreamController/StreamController/issues/110),
  [#596](https://github.com/StreamController/StreamController/issues/596)
- Companion [#925](https://github.com/bitfocus/companion/issues/925),
  [#1889](https://github.com/bitfocus/companion/issues/1889),
  [#1125](https://github.com/bitfocus/companion/issues/1125)

Starkad currently decodes dial presses as virtual keys and ignores rotation and
touch. That is an honest beta limitation, but it must be visible in the model
matrix and Settings, not discovered by a tester with a Plus.

## Predicted Starkad pain points

| Predicted complaint | Why it is likely | Current exposure | Mitigation |
|---|---|---|---|
| "It can't see my deck" | udev, permissions, Flatpak, KVM, replug | Settings has a permissions hint, but setup is manual | First-run doctor, copyable report, one-command installer |
| "Hotkeys do nothing" | Wayland, layout, focus, backend availability | X11/XTest, wtype, ydotool, uinput fallbacks; no self-test | Backend badge + test button + per-backend error |
| "My plugin doesn't work" | Elgato bridge, Node/Wine, HTML property inspector | JSON settings only; no compatibility list | Plugin diagnostics, manifest/source view, HTML inspector fallback |
| "It lost my deck after sleep/unplug" | USB re-enumeration and wake repaint | Reconnects, but needs hardware soak testing | Hotplug/wake test matrix; visible reconnect state |
| "Dials/touch do nothing" | Plus/Neo/Studio users expect full support | Dials decoded, rotation/touch ignored | Model support matrix; disable/hide unsupported UI; implement Plus next |
| "No long press" | Users want more actions per key | Trigger events for hold, double-tap and repeat-while-held; normal action is additive | Per-key gesture action slots and hardware timing validation |
| "I lost my config" | Upgrade or bad import | Atomic writes, automatic `.bak`, CLI/UI backup/restore and version-0 migration | Migration fixtures for future schema versions |
| "UI is tiny/clipped at 150%" | Multi-monitor and HiDPI | Physical-pixel renderer, tested at 135% | Scale test matrix; max-width/ellipsis rules |
| "Why is it using RAM/CPU?" | Plugin bridge, image cache, GIF/video | Native core, but no long-soak budget | Memory/frame budgets, log rotation, soak test |
| "How do I update?" | Beta testers run stale builds | `--check-update` and packaged tarball | In-app update check and signed release metadata |
| "Can I control another machine?" | Companion/StreamController offer CLI/remote | Local-only by design | Defer; authenticated remote is Phase 3 |
| "Can I import my old setup?" | Users migrate from Elgato/other tools | Bundle import only | Config migration/import plan |

## Features worth building, in order

### P0 — beta survival

1. **Doctor / first-run check.** Detect hidraw, udev rule, serial, session type,
   input backend, Node, ffmpeg, zenity, plugin directory, and config validity.
   Offer "copy report". This directly attacks the largest complaint cluster.
2. **Input backend contract.** One abstraction for XTest, wtype, ydotool and
   uinput; report which is active; test a hotkey and a text string from Settings;
   preserve key down/up and modifier state. Add a clear Wayland warning.
3. **Device lifecycle soak test.** Unplug/replug, KVM, suspend/resume, lid close,
   screen lock, and app restart. Verify serial pinning, brightness restore, and
   screensaver cleanup.
4. **Log and memory guardrails.** Rotate the app log and plugin logs; cap
   decoded images; measure RSS after a 24-hour idle and a plugin-heavy session;
   make quit fast and non-blocking.
5. **Model matrix in Settings.** Say exactly what is supported, experimental, or
   decoded-only. Do not let a Plus user discover dial/touch limits by pressing a
   dial.

### P1 — high-value parity

6. **Long press / hold / double tap.** Implemented as key-hold/key-double
   trigger events with repeat-while-held. The remaining polish is a per-key
   gesture action model and hardware timing validation; the trigger engine
   already provides the executor.
7. **Plugin compatibility center.** Show source, manifest, runtime, last error,
   log path, and an install/update action. Keep JSON settings, but add a
   browser-based HTML property inspector fallback for Elgato plugins.
8. **Whole-config backup/restore and schema migration.** Keep bundles; add one
   full snapshot with a version, automatic rotation, and a restore preview.
9. **Update check.** Query a signed release manifest; show version, notes, and
   the exact install command. Do not silently replace the binary in beta.
10. **Profile/page switching diagnostics.** Show the detected window, WM_CLASS,
   matcher result, and last switch. This turns a silent miss into a fixable
    configuration issue.

### P2 — differentiators / later

11. Plus dials and touch strip support, if beta testers actually have Plus units.
12. Multiple decks and per-surface layout (already Phase 3 in the roadmap).
13. Authenticated local/tailnet remote press API and a browser emulator.
14. Localization, accessibility, and font/contrast controls.

## What not to copy

- **A full plugin marketplace with ratings and reviews.** It creates moderation,
  security and metadata work; a curated list plus install-by-URL covers beta.
- **A full web admin GUI.** Companion owns that use case. Starkad's ground rule
  is a local editor plus USB deck.
- **A silent auto-updater.** Signing, rollback and trust are a project of their
  own; a release check plus package-manager guidance is enough for beta.
- **Hundreds of integrations.** The Elgato bridge is the leverage; make the
  bridge trustworthy before expanding the catalog.

## Product conclusion

The open-source field is not losing because it lacks actions. It is losing
reliability at the seams: USB, permissions, input simulation, plugins, sleep,
and configuration. Starkad's native core and physical-pixel editor are genuine
advantages, but they only matter after the deck is detected and the first hotkey
works.

The beta should be positioned around **"it just works, and when it doesn't, it
tells you why"**: doctor, input diagnostics, device lifecycle, plugin
compatibility, backup/restore. Long-press and Plus dials are the most valuable
feature gaps after that.
