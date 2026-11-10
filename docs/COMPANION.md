# Bitfocus Companion: teardown and ideas for Starkad

Source reviewed: `bitfocus/companion` main, v5.2.0 workspace, plus the official
user guide pages for surfaces, triggers, variables, expressions, and the
emulator. This is a research note, not an implementation plan.

## What Companion is

Companion is a server plus browser admin UI that turns Stream Decks and other
control surfaces into a generic button grid for 700+ device/software
connections. The important separation is:

```text
physical surface  →  button grid (pages/buttons)  →  actions + feedbacks
                                      ↑
                      variables, expressions, triggers, presets
```

Starkad currently has:

```text
one physical deck  →  profile/page  →  one action (or multi action)
                                      ↑
                       per-key state_source / state_command
```

That is simpler and more direct, but it stops at the point where Companion
starts becoming a programming environment.

## Ideas worth borrowing

### 1. Variables and interpolation

Companion has connection variables, custom variables, expression variables,
local variables and page variables. Text fields that support variables accept
`$(connection:name)`, `$(custom:name)`, etc. A button label can therefore show
live state from an arbitrary connection or a user-defined value.

For Starkad, the highest-value version is smaller:

- A shared variable registry with typed values.
- Built-in variables: time, date, active profile/page, mute state, media state,
  plugin-provided values.
- Custom user variables editable in the editor and settable by actions.
- `{{name}}` substitution in labels and on-labels (the first slice); title and
  value styles inherit the resolved label.
- A small function set: `upper`, `lower`, `trim`, `format`, `if`, time/number
  formatting.

Do not start by cloning Companion's full expression language. It is a
programming language (scripts, scopes, objects, arrays, JSONPath, functions).
A 20% subset would deliver most of the visible value with far less risk.

### 2. Feedbacks as a separate concept

Companion buttons have actions and feedbacks. Feedbacks report state and can
override style: background, text, icon, visibility, flashing, etc. A button
can have many feedbacks, not one state source.

Starkad's `state_source`/`state_command` is a single boolean state provider per
key. The next step is to generalize it:

- Multiple feedbacks per key.
- Each feedback has a source, condition and optional style override.
- Feedbacks can be boolean, numeric or string.
- The same feedback can drive a label, a color, an icon or a trigger condition.

This is the cleanest path to "smart" keys without making actions stateful.

### 3. Triggers

Companion triggers combine:

- Event: interval, random interval, variable change, etc.
- Condition: usually a feedback expression.
- Actions: any action a button can run.

Starkad has no general automation layer. A small trigger system would cover
common cases:

- Every N seconds/minutes.
- On variable change.
- On app focus change.
- On deck connect/disconnect.
- Condition based on a variable or system state.
- Action list, reusing the existing action executor.

This is also a natural home for things that do not belong to a physical key.

### 4. Button steps

Companion buttons can have multiple steps; each press advances the step. The
step can also be set by an expression or an internal action. This is a
stateful toggle/cycle primitive that does not require a separate page.

Starkad has sequential Multi Actions; steps would add:

- Press 1 → action set A, press 2 → action set B.
- Cycle through layouts or modes.
- A step can have its own label/icon/bg, which is already close to Starkad's
  on-state fields.

This is a good fit for the existing inspector and would be much simpler than
Companion's full button-element model.

### 5. Presets and templates

Companion modules publish presets — complete button definitions with actions,
feedbacks and styling. Users drag a preset onto a key. Presets can be linked
(update with the module) or copied.

Starkad already has an action palette, icon picker and plugin actions. Add a
preset layer:

- Built-in preset library: media controls, volume, navigation, system.
- Plugin-provided presets from the Elgato bridge manifest.
- Drag from preset list to key.
- Copy semantics; linked presets can come later.

This improves first-run quality and makes plugins feel integrated rather than
just exposed as an action list.

### 6. Surface abstraction, groups and offsets

Companion separates the logical button grid from physical surfaces:

- A surface can show a sub-rectangle of a larger grid.
- Horizontal/vertical offset.
- Rotation.
- Surface groups keep multiple decks on one page.
- Page permissions per surface/group.
- Startup page and "use last page" per surface.

Starkad currently assumes one deck and one fixed grid. Adding a surface model
would enable:

- Multiple decks on one machine.
- A Mini as a secondary page controller.
- A Studio/XL plus MK.2 layout.
- Rotation for mounted decks.
- Per-surface startup page.

This is a larger structural change. It is worth doing only when multiple-deck
support becomes a real requirement; otherwise it adds abstraction without a
user-visible win.

### 7. Emulator, remote control and Satellite

Companion exposes the same button grid through:

- A browser emulator.
- A touch web page.
- HTTP, WebSocket, OSC, TCP/UDP and Art-Net triggers.
- Satellite for remote surfaces over the network.

Starkad has a preview modal, but no remote surface or network trigger API.
Potentially useful, in order:

1. A browser/phone emulator of the current page, read-only or pressable.
2. HTTP endpoints for pressing a key and changing pages.
3. A remote satellite surface for a second machine.

These are high-value for streamers but large. They also require a clear
security model: Companion documents reverse-proxy, TLS and admin password
concerns, and Starkad would need at least bind-address controls and a token.

## What not to copy

- The Node/TS server + browser UI architecture. Starkad's native Odin editor is
  a feature, not a limitation.
- The full 700-connection module ecosystem. Starkad's Elgato plugin bridge and
  shell actions are a different, deliberately smaller model.
- The full expression language. It is powerful but a multi-month project.
- Companion's density. Starkad's recent work on spacing, previews and simpler
  state controls is the right direction for a desktop editor.

## Suggested Starkad sequence

### Phase 1 — state and text, not a new platform

Reviewed and reduced to a safe first slice:

1. Variable registry and `{{name}}` interpolation in labels/on-labels only.
2. Built-ins: page, profile, microphone mute, speaker mute, Caps Lock.
3. Custom variable definitions in config and a `set_var` action; runtime values
   are not persisted.
4. A `state_source = "var"` key state using the existing on-state overrides.
5. Targeted redraw when the registry generation changes.

Commands and command-backed key states receive variables as `STARKAD_VAR_*`
environment variables. Plugin settings JSON and colour interpolation remain out
of this slice. Feedback lists and expressions wait for Phase 2.

### Phase 2 — automation and repeatable layouts

5. Triggers: interval, variable change, app focus, device connect.
6. Button steps with per-step actions and optional visual state.
7. Presets: built-in library plus plugin-provided presets, drag-to-key.
8. Import/export of a page/profile as a portable bundle.

### Phase 3 — surfaces and remote

9. Multiple decks and surface groups.
10. Offset/rotation/startup page per surface.
11. Browser emulator and HTTP remote press API.
12. Optional Satellite-like network surface.

## Specific opportunities for Starkad

- The inspector already has on-state overrides (`icon_on`, `label_on`, etc.).
  Extending that to steps is a natural fit.
- The action palette already supports plugin actions. A "Presets" tab next to
  actions is a small UI change with large first-run impact.
- Plugin `setState` currently becomes a `set_image` message; the numeric state
  is not forwarded. Plugin-provided variables need a bridge change.
- Starkad polls mute and Caps Lock, but media metadata is not published to the
  app yet. Those can become built-in variables later.

## Bottom line

The most valuable Companion idea is not its module count. It is the separation
of **button content**, **state/feedback**, **variables** and **triggers**.
Starkad should borrow that separation in small pieces, starting with variables
and feedbacks, and leave the server/module platform behind.
