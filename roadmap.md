# Starkad roadmap

Status: `0.2.0-beta1` is feature-complete for the current beta. This document
tracks the release fixes for beta2 and the larger v2 direction. Historical
Phase 2 detail remains in [`docs/ROADMAP.md`](docs/ROADMAP.md).

## Product position

Starkad is a native Linux editor and USB Stream Deck controller. It is not a
web admin panel, a cloud service, or a Companion-compatible runtime. The
benchmark is Elgato Stream Deck 6.x on Debian/GNOME/X11, with honest support for
Wayland and non-MK.2 hardware where the protocol allows it.

Principles:

- Native core: Odin + SDL2; Python stdlib Elgato bridge; optional external
  tooling only where it is replaceable.
- Safe by default: no shell interpolation for `open`, no silent config
  rewrites, no unauthenticated remote control.
- Every persisted field has a load/normalize/clone/free story.
- Every UI slice ships with a hardware-free selftest path and a screenshot at
  1100x680/135% and 1600x1000/135%.
- Never execute destructive/system actions in automated tests.

## Release beta2 — fix list

These are the remaining review findings before the next beta tag.

### Correctness and safety

- [x] Key-image edits refresh immediately and validate image paths.
- [x] Replacing an image at the same path reloads it instead of reusing stale
      pixels.
- [x] Elgato plugins use the newest installed Node, including Volta, nvm and
      fnm; `STARKAD_NODE` wins.
- [x] Plugin status distinguishes READY from RUNNING/FAILED and offers
      `Info → Start`.
- [x] Trigger key numbers agree with the inspector (1-based display, 0-based
      storage).
- [x] Packaged Back preset performs a real back action.
- [x] Export refuses an existing destination, resolves `..` and symlinked
      parents without opening a FIFO, publishes with atomic no-replace
      `link(2)`, protects the live config and every `.bak` backup name, syncs
      the directory, and writes bundles 0600.
- [x] Failed pre-save backups abort config replacement instead of silently
      continuing.
- [x] Typing, Browse and drag-and-drop all use the same image-assignment path,
      invalidating decoded and failed-image caches.
- [x] A screensaver wake consumes the whole wake gesture, so its key-up cannot
      arm a double-tap.
- [x] Error toasts show a close icon and red status for failure messages.
- [x] The trigger editor's clipped helper line was removed; the footer carries
      the scroll affordance.
- [x] With a custom image active, the ICON section marks the icon as hidden and
      removes the misleading Choose icon button.
- [x] Profile bundles preserve `app_match`; README states that image paths are
      machine-local and plugin settings JSON may contain credentials.
- [x] Export opens a native save picker when the path field is empty; a typed
      path remains available for scripted export.
- [ ] Restore still needs an in-app backup picker and a restart-aware apply
      flow.
- [ ] Keyboard traversal must work inside Settings, Triggers, Plugins and the
      inspector.

### UI/UX polish

- [x] Sidebar add controls: New profile and New page now share the same
      above-the-list placement and button size.
- [x] Plugin count moved from the deck stage to the Plugins toolbar button.
- [x] “At a glance” cells show a chevron affordance.
- [x] Interface scale shows one current percentage; the duplicate endpoint
      labels were removed.
- [x] Doctor rows collapse when they have no hint; status dots are larger.
- [ ] Trigger editor should reserve bottom padding and use the full left column
      for trigger selection.
- [ ] Fix the duplicate Close/X affordance pattern only if it becomes a
      discoverability problem; consistency is otherwise acceptable.

### Extension and hardware validation

- [ ] Validate the Elgato bridge against Marketplace plugins beyond the
      bundled samples.
- [ ] Physical MK.2 soak: hotplug, sleep/wake, screensaver wake, brightness
      restore.
- [ ] Add a one-command diagnostics bundle for beta reports.
- [x] Rebuild and package after the beta2 fix list is complete.

## Codex roadmap-review delta

A second review against the beta2 snapshot found these release concerns. They
are folded into the checklist above where fixed.

- **Export safety was the largest release risk.** The original exporter replaced
  an existing path and could be pointed at the live config or `.bak`; the new
  path check and 0600 bundles close that.
- **Backup failure had to abort replacement**, not merely log. A save without a
  recovery copy is not the promised behaviour.
- **Image assignment had three entry points; only two invalidated caches.**
  Drag-and-drop now shares the same validated helper.
- **Wake gesture handling** must consume both down and up; otherwise the key-up
  can arm a double-tap.
- **Profile bundle app-match** was omitted; it is now carried through.
- **Portable does not mean self-contained.** Absolute image paths and plugin
  settings remain machine-local references and can contain secrets; this must
  be explicit in the export UI/docs.
- **Screenshot coverage:** the final beta2 evidence should include every Settings
  tab, both inspector states, HOLD/variable triggers, Plugins and the Plugin
  library at 1600x1000/135%, plus the 1100x680 minimum.

## Code-quality hardening

Open-source readiness work from the code-quality reviews. These are not new
features; they are the contracts a contributor needs to trust.

- [x] Plugin startup closes both pipe pairs when the interpreter is missing and
      frees a grouped command on process-start failure.
- [x] Plugin status is read through a mutex-protected snapshot; retry/backoff
      and error updates use the same lock.
- [x] Export publishes atomically with `link(2)`, is FIFO-safe, normalizes
      symlinked parents and protects all automatic backup names.
- [x] Save picker and image picker results resolve captured object identities,
      not mutable array positions.
- [x] Toast severity is explicit (`app_toast_error`), not inferred from message
      prefixes.
- [x] Subprocess capture is nonblocking, deadline-bound, output-capped, reaps
      its child, and frees its buffer.
- [x] Elgato bridge caps handshake, frame, RX, fragment, stdin and outbox sizes;
      sends have a timeout; settings writes are atomic and 0600.
- [x] `last_key_count` is clamped; hidraw discovery is not capped at 31;
      image removal uses the shared setter; bundle export syncs its directory;
      package filenames derive the build architecture.
- [ ] Replace the mixed literal/owned live-config string model with one owned
      representation and replacement/destruction helpers.
- [ ] Split the App module's persistence, process supervision, input and bundle
      responsibilities into cohesive services with explicit mutation APIs.
- [ ] Add failure-path regressions for descriptor leaks, stalled children,
      malformed bridge frames, picker deletion/reordering and export races.
- [ ] Audit remaining ignored cleanup/write errors and document the intentional
      best-effort ones.

## v2 — bigger ideas

Ordered by leverage, not by ease. Items 1–3 remove the largest daily friction;
items 4–7 unlock the ecosystem.

### 1. Per-key gestures in the inspector

Move hold, double-tap and repeat out of the Triggers modal and onto the key
itself: a “Press · Hold · Double” section with action slots and a visible
gesture timing preview. Removes the numeric key-index detour and the most
awkward flow in the app.

### 2. Dial rotation and touch strip for Plus and Studio

Owners of Plus/Studio currently lose half their hardware. Implement encoder
rotation, touch tap/swipe and per-dial screens with the same action executor
and variable state model. Keep unsupported models explicitly marked until
hardware-verified.

### 3. Wayland that works out of the box

Guided uinput/portal setup from Setup Check, with a one-click udev rule,
permission test, and clear XWayland fallback. Keyboard, text injection and focus
should not require the user to read a wiki page.

### 4. Native file flows and image editing

Save dialogs for export, in-app restore from backup, drag-and-drop images onto
the inspector, crop/fit controls, and an image preview thumbnail. Image
application should show the final key face before it is sent to the deck.

### 5. Plugin property inspectors and Marketplace install

Render plugin settings as a real form from the manifest, or host the Elgato
property inspector in a controlled webview. Accept a dropped
`.streamDeckPlugin` on the Plugins modal. This is the single biggest unlock for
Marketplace plugins; raw JSON settings remain an advanced fallback.

### 6. Keyboard-complete editor

Tab order through every field and control, arrow keys on sliders and segmented
controls, focus rings everywhere, and a visible focus restoration path when a
modal closes. The deck already has this; the surrounding editor should match.

### 7. Multi-level undo and edit history

Replace the single preset undo slot with a real stack for key edits, profile/
page changes, imports and plugin-preset application. Show a compact history
list with named operations and a redo path.

### 8. Action model consolidation

Keep `Open` and `Run command` as separate user-facing actions:

- `Open` is the safe launcher: URLs, apps and folders, `~` expansion, no shell.
- `Run command` is arbitrary `/bin/sh`, with quoting and environment access.

Consider a single “Run” action only as a palette presentation wrapper, not as a
backend merge. Packaged presets should use `Open` for anything that is not
inherently a shell operation.

### 9. Multi-deck and remote surfaces

Multiple decks with per-surface offset, rotation and startup page; a localhost/
Tailscale-only remote press API with explicit token; optional browser emulator.
No unauthenticated network control and no server-side config.

### 10. Reliability and performance budgets

Long-session memory/CPU budgets, plugin crash isolation, config journaling,
startup time targets, and a repeatable hardware soak. Make diagnostics
copyable and comparable across beta reports.

## Immediate next slice

1. Finish every unchecked beta2 item.
2. Re-run `tests/run_all.sh`, `tests/package_test.sh`, bridge test and `vet`.
3. Retake the six Settings tabs, both inspector states, HOLD/variable triggers,
   Plugins and Plugin library at 1600x1000/135%.
4. Ask Fable/Codex for a final go/no-go on the beta2 snapshot.
