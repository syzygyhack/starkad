# Phase 2 scope — repeatable layouts

Status: Phase 2A–2E implemented and tested. Phase 1 (variables, variable state,
command environment) is also implemented. Phase 3 remains deferred; remaining
P2 work is listed in `docs/ROADMAP.md`. Phase 2 in `docs/COMPANION.md` contains
triggers, button steps, presets and import/export. That is too much for one
change, so this document records the reviewed first vertical slice.

## Product goal

A new user should be able to turn an empty key into a good-looking, useful key
without knowing command syntax or hand-building an action. Existing users
should be able to reuse those same definitions across pages and profiles
without exporting their whole configuration.

## Candidate slices

### A. Built-in presets (recommended)

- Static catalog of complete key definitions: media, volume, navigation,
  system, and a few utility keys.
- A Presets tab in the action palette beside Actions.
- Click a preset to apply it to the selected key; drag a preset to a deck key.
- Copy semantics: applying a preset copies action, label, icon, style, colours,
  state provider and any on-state fields. Later edits do not change the preset.
- Presets are data, not a second action type. They produce a normal `Key`.

Why first: no new runtime loop, no new process lifecycle, and the result is
immediately visible in the editor and on hardware. It exercises the existing
action/visual model without touching triggers or key press state.

Scope boundary: built-in catalog only. Plugin-provided presets wait for an
Elgato manifest extension. No linked presets, no cloud, no import/export in this
slice.

### B. Button steps

- `Key.steps`: per-step action plus optional visual overrides.
- Press cycles through steps; inspector edits each step; runtime step index is
  memory-only.
- Useful for mode toggles, but adds state to key rendering and press handling.

### C. Triggers

- Interval, variable-change, app-focus and device-connect events; condition and
  action list.
- Highest automation value, but needs a new editor, timer/event plumbing and
  careful loop prevention. Better after presets have made actions reusable.

## Proposed Phase 2A implementation

### Data

```odin
Preset :: struct {
    id: string,
    name: string,
    description: string,
    category: Category,   // enum
    key: config.Key,     // row icon is key.icon
}
```

The catalog is package-level data in `src/presets/presets.odin`; `instantiate`
uses `config.clone_key` so no strings or slices are shared with the catalog or
another key. Presets include the action defaults but not page IDs or profile
IDs that could dangle.

### UI

- Add `palette_tab` to `App` (`actions` / `presets`).
- Two pill buttons under the palette title; preserve search and scrolling.
- Preset rows show icon, name, description and a category tag.
- Clicking a row applies to the selected key; dragging carries a catalog
  index (`App.drag_preset`) rather than a shallow `Key`.
- Full-key replacement, including clearing stale on-state fields.
- One-slot undo: `Ctrl+Z` restores the previous key; the toast says so.
- Presets tab is hidden in Multi Action step mode.
- Multi-selection applies to the primary selected key; the action is explicit
  in the row/empty-state copy.
- Search filters only the active tab; switching tabs resets scroll.
- No `state_command`, `page`, `profile`, image or nested-action presets in this
  slice.

### Catalog (13 presets)

Play/Pause, Next, Previous, Now Playing, Volume Up, Volume Down, Speaker Mute,
Microphone Mute, Push to Talk, Back, Lock Screen, Screensaver, Caps indicator.
Plugin presets and portable import/export remain out of scope.

### Tests

- Catalog IDs unique; every preset has a usable action and a label.
- `instantiate` copies every string and nested slice; pointer-inequality checks
  prove the catalog is untouched.
- Catalog IDs are unique, action kinds are known, icons exist, and no preset
  carries `state_command`, `page_id`, `profile_id`, image or nested actions.
- Selftest applies a preset, checks stale on-state fields are cleared, and
  restores it with `Ctrl+Z`. Preset actions are never executed by tests.
- Palette search and scroll reset across tabs; there is no keyboard navigation
  claim in this slice.

### Risks

- Overwriting an assigned key can surprise; require a selected key, show the
  applied preset in the toast, and provide one-slot `Ctrl+Z` undo.
- Preset visuals must use the same icon and colour vocabularies as the editor.
- Avoid duplicating action defaults between palette and presets; use the
  existing `config.action_*` constructors.

## Review outcome

Claude reviewed this scope and the Phase 1 implementation at
`/home/user/.hermes/cache/scratch/phase2_review_claude.md`.

- **GO for presets first.** Steps and triggers touch key state, press handling
  and new runtime loops; presets reuse the existing palette and key-copy paths.
- Three Phase 1 defects had to land first: variable-backed Caps/Mic polling,
  the false "variable could not be set" toast on an unchanged write, and
  built-in/custom ownership for `caps`. All are fixed.
- The catalog is package-level data, `instantiate` deep-copies, and tests check
  pointer inequality.
- Overwrite uses full-key replacement and a one-slot `Ctrl+Z` undo.
- Drag is included using a catalog-index payload; the Presets tab is hidden in
  Multi Action step mode.
- No `state_command`, page/profile targets, images or nested actions in presets.
- Tests must never execute preset actions: Lock, Screensaver and future system
  presets can have destructive commands.
