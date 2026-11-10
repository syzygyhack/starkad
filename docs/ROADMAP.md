# Starkad roadmap after Phase 2

Status: Phase 1 and Phase 2A–2E are implemented. This document records the
remaining scope and the Phase 3 boundary. The implementation was reviewed by
Claude and Codex; high-priority findings were fixed, and the remaining P2 items
are listed below.

## Ground rules

- Keep Starkad a local editor + USB deck, not a server or browser-admin clone.
- Every new persisted field needs a load/normalize/clone/free story. Config
  strings loaded from disk are not freed by the live app; cloned keys are.
- Any new action runner must use the existing action executor and its
  `STARKAD_VAR_*` environment contract.
- A slice is done only with: unit tests, a hardware-free selftest path, a
  screenshot/visual check where it has a UI, docs, and no regression in
  `tests/run_all.sh`.
- Never execute system/destructive actions in automated tests.

## Fixes landed with 2B–2E

The earlier P2 issues were addressed where they affected the new features:

- Environment names are normalized with a deterministic, built-ins-first
  collision policy; inherited `STARKAD_VAR_*` entries are stripped and values
  use a dynamic builder.
- Command-backed key state remains on its 2.5 s poll; the limitation is
  documented in `docs/VARIABLES.md`.
- The config-string ownership rule is documented beside `clone_key` and
  `config.destroy_key`.
- Keyboard navigation and focus rings remain a separate, unfinished UX slice.

## Phase 2B — Button steps (implemented)

Goal: one physical key presses through a sequence of action sets.

Data:
- `Key.steps: []Step`, where `Step` owns `action`, `label`, `icon`, `bg`, `fg`,
  `style` and optional `label_on`/`icon_on`.
- Runtime step index per key is memory-only. Reset on page/profile change,
  config reload, key replacement and app restart. Do not persist it.
- If `steps` is non-empty, pressing executes the current step and advances;
  empty steps falls back to the existing single action. Define reset-on-last
  behaviour explicitly (recommended: wrap to step 0 after the last press).

UI:
- Inspector: Steps card with add/edit/remove/reorder, current-step marker,
  shared icon picker, and a visual preview of each step.
- Copy/paste/swap must copy steps deeply; preset apply must clear them.
- Do not mix step visuals with on-state overrides silently. The step visual
  wins while a step is active; document the fallback.

Risks/tests:
- Press handling interacts with pending Multi Actions and PTT release. Step
  advances only on a normal press, never on a delayed multi step.
- Config round-trip, deep-copy pointer checks, cycle order, reset rules, undo,
  and visual fallback. No step action may run during tests.

Gate: ship after presets because presets force the full-key replacement helper
that steps reuse.

## Phase 2C — Triggers (implemented, with remaining P2)

Goal: run action lists from events rather than a key press.

Data:
- `Config.triggers: []Trigger` with `id`, `name`, `enabled`, `event`, optional
  `interval_ms`, `variable`, `value`, `action`.
- Events: interval, variable change, app-focus change, deck connect/disconnect.
- Conditions: variable equality/truthiness; no expression language yet.
- Runtime-only state: last fire time, last seen variable generation, last
  focus/app fingerprint, suppression flags.

UI:
- Automation card in Settings or a dedicated modal. List with enabled switch,
  event description, condition, action summary, Edit/Delete, Add.
- Editor uses a compact event picker and the existing action palette in
  step-edit mode.

Safety:
- Loop prevention: a trigger that sets the variable it watches must not
  re-fire in the same tick. Compare generations and require a changed source
  value after the trigger action completes.
- Per-trigger cooldown/debounce; skip while screensaver is active unless the
  trigger is explicitly marked wake-safe.
- Commands are user-created; tests use inert commands only.

Tests:
- Pure `trigger_due` evaluator; interval boundary/cooldown; variable change
  one-shot; focus/deck event arming; disabled triggers; config round-trip;
  no action execution in tests.

Gate: needs an event/timer design review before implementation. Do not build
network triggers in this slice.

## Phase 2D — Plugin presets (implemented)

Goal: make plugin actions available as complete keys without hand assembly.

Data:
- Starkad-specific manifest extension: `presets: [{id,name,description,icon,
  action,settings,label,style,bg,fg}]`.
- Validate plugin id/action at install/load; reject page/profile/target and
  `state_command` entries. Copy settings JSON safely.
- Presets are copies, not linked. Plugin uninstall leaves applied keys intact.

UI:
- Presets tab groups built-ins and installed plugin presets with a provider
  label. Empty/absent manifests simply show built-ins.
- Apply and undo reuse Phase 2A. No new action type.

Tests:
- Manifest parse/reject cases, missing action, settings copy, stale plugin id,
  uninstall behavior, no command execution.

Gate: wait until plugin bridge manifest stability is reviewed. Elgato's own
manifest has no presets, so this is explicitly a Starkad extension.

## Phase 2E — Portable page bundles (implemented; page-only)

Goal: move a page between configs without copying the whole file.

Data:
- Versioned bundle `{format, version, kind, name, app_match, keys}`. No runtime
  IDs for targets; validate and report dangling `page`/`profile` actions rather
  than silently repairing them.
- Import is copy-on-apply and creates a new page/profile name on collision.
- Images remain path references in the first slice; do not embed binary data.

UI:
- Export: file path field or clipboard, with a visible success/error result.
- Import: validate before changing config; preview key count; cancel restores
  nothing.

Tests:
- Round-trip, version rejection, collision naming, unknown action targets,
  oversized input, path traversal in image fields, no partial config mutation.

Gate: after steps/presets, because bundles must preserve the step model.

## Phase 3 — Surfaces and remote control

Not implemented; deliberately deferred until Phase 2 is proven on hardware:

- Multiple decks/surfaces, per-surface offset, rotation, startup page.
- Browser emulator and HTTP remote press API with an explicit token and
  localhost/Tailscale bind policy.
- Optional Satellite-like network surface.
- No unauthenticated network control; no server-side config store.

## Recommended order

1. Phase 2B button steps (reuses full-key copy/undo and action executor).
2. Phase 2C triggers (needs event/timer design review).
3. Phase 2D plugin presets (depends on manifest extension).
4. Phase 2E bundles (depends on steps and presets).
5. Phase 3 surfaces/remote after the above are proven on hardware.

Each item got its own test gate; the full `tests/run_all.sh` passes after the
2B–2E implementation. Remaining P2 work is listed at the end of this document.

## Remaining P2 work

The Phase 2 P2 slice is implemented and covered by the suite:

- Trigger runtime arms missing watched variables, handles disabled/re-enable,
  cross-trigger writes, cooldown-deferred variable changes and editor-driven
  resets; the trigger editor clips, scrolls and validates variable names.
- Steps expose reorder, current-step marker, per-step background/style fields,
  a shared step icon picker and on-state/step precedence tests.
- Multi Action editing uses the displayed action owner for Add/Remove, fields
  and Commit, including trigger and key-step actions.
- Plugin presets reject malformed settings JSON and invalid action references;
  copy ownership is tracking-allocator tested.
- Bundles cover page and profile export, preview-before-apply import, unique
  collision naming, sparse indexes, atomic exclusive-temp export, pre-read size
  checks, strict action-tree validation, command-state rejection and image-path
  checks. Absolute image paths remain machine-local references; relative paths
  resolve from the process working directory.
- Environment construction has pure tests for inherited-variable stripping,
  normalized-name collisions, allocator ownership and long values.

## Phase 3

Phase 3 remains deliberately deferred until the Phase 2 surface is proven on
physical hardware:

- Multiple decks/surfaces, per-surface offset, rotation and startup page.
- Browser emulator and authenticated HTTP remote press API.
- Optional Satellite-like network surface.
- No unauthenticated network control; no server-side config store.
