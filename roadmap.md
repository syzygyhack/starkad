# Starkad roadmap

Current target: a beta2 tag on Debian 13/GNOME/X11/MK.2. This file tracks open
work and longer-range direction, not completed history. Historical phase plans
are preserved in git.

## Product boundaries

Starkad is a local Linux editor and USB Stream Deck controller, not a web admin
panel, cloud service or Companion runtime. Keep the native Odin/SDL2 core, avoid
shell interpolation for the safe Open action, never silently rewrite config, and
never expose unauthenticated remote control. Every persisted field needs an
owned load/normalize/clone/free story; automated tests never run destructive
actions.

## Beta2 open work

- [ ] In-app backup restore picker and restart-aware apply flow.
- [ ] Keyboard traversal inside Settings, Triggers, Plugins and the inspector.
- [ ] Trigger editor: reserve bottom padding and use the full left column.
- [ ] Validate the Elgato bridge against Marketplace plugins beyond bundled
      samples; `CodePathLin` and platform overlays are now honored.
- [ ] Validate the experimental Mirabox 293S driver on physical hardware.
- [ ] Physical MK.2 soak: hotplug, sleep/wake, screensaver wake, brightness
      restore, video teardown.
- [ ] One-command diagnostics bundle for beta reports.
- [ ] Rebuild and package after the remaining UI/hardware items close.
- [ ] Add CI, repository description/topics and contribution guidance.
- [ ] Tag and publish the `v0.2.0-beta2` release asset.

## Reference adoption

- [x] Elgato `CodePathLin` and `manifest.linux.json` overlays.
- [x] Send the real deck grid to plugin registration (XL/Plus/Studio).
- [x] Mirabox 293S experimental driver, independently implemented from the public protocol.
- [ ] Ulanzi D200 driver; its keep-alive, image-window and zip-framing protocol
      is not a small transport variant.
- [x] HTML property inspectors with a local WebSocket bridge; optional WebKit
      window with browser fallback.
- [ ] Embed the inspector inside the native Starkad window.

## Code-quality debt

- [x] Replace mixed literal/owned live-config strings with one owned model and
      replacement/destruction helpers.
- [ ] Split App persistence, process supervision, input and bundle
      responsibilities into cohesive services with explicit mutation APIs.
- [ ] Add failure-path regressions for descriptor leaks, stalled children,
      malformed bridge frames, picker deletion/reordering and export races.
- [ ] Audit ignored cleanup/write errors and document intentional best-effort
      cases.

## v2 direction

Ordered by leverage, not effort:

1. **Per-key gestures.** Put Hold/Double/Repeat action slots in the inspector
   with timing preview, removing the numeric trigger-key detour.
2. **Dial and touch support.** Encoder rotation, touch tap/swipe and per-dial
   screens for Plus/Studio, using the normal executor and variables.
3. **Out-of-box Wayland.** Guided portal/uinput setup, permission test, udev
   helper and clear XWayland fallback.
4. **Native file flows.** In-app restore, image drop, crop/fit and final-key
   preview. Export already uses a save dialog.
5. **Embedded plugin property inspectors.** Host Elgato inspectors inside the
   native window; accept dropped `.streamDeckPlugin` packages.
6. **Keyboard-complete editor.** Tab order, focus rings and keyboard control for
   sliders/segments, with focus restoration after modals.
7. **Multi-level undo/history.** Named operations for key, page/profile, import
   and preset changes, with redo.
8. **Keep Open separate from Run command.** Open stays the safe launcher; Run
   command remains the shell escape hatch. A unified palette wrapper is optional.
9. **Multi-deck and remote surfaces.** Per-surface offset/rotation/startup page,
   localhost/Tailscale-only press API with an explicit token, optional emulator.
10. **Reliability budgets.** Long-session CPU/memory targets, plugin crash
    isolation, config journaling, startup budget and repeatable hardware soak.

## Next slice

The independent release review returned GO. The code and package are
release-ready; since that review only documentation and model-label corrections
have landed. The remaining work is outward release plumbing:
push the branch, set repository metadata, add CI, tag `v0.2.0-beta2`, attach the
tarball and run the hardware soak on a physical MK.2.
