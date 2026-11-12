# Variables

Variables are display and state values. They are deliberately not interpolated
into shell text, because `command` runs through `/bin/sh -c` and shell text must
not be rewritten from user or media values. Commands receive the same values as
`STARKAD_VAR_*` environment variables instead.

## Syntax

Use braces, never shell syntax:

```text
{{page.name}}
{{profile.name}}
{{mic.muted}}
{{speaker.muted}}
{{caps}}
{{my_flag}}
```

The syntax is only recognized for a well-formed `{{identifier}}`. Unknown names
and malformed tokens are displayed literally. `$HOME`, `${HOME}`, `$(date)` and
other shell text are untouched.

## Built-ins

- `page.name`
- `profile.name`
- `mic.muted` — `true` / `false`
- `speaker.muted` — `true` / `false`
- `caps` — `true` / `false`
- `caps.lock` — alias for `caps`
- `media.status`, `media.title`, `media.artist` — active MPRIS player

These are republished as state changes and when the page/profile changes.

## Custom variables

Custom variables can be defined in `config.json`:

```json
"variables": [
  { "name": "my_flag", "value": "false" },
  { "name": "my_label", "value": "On Air" }
]
```

Names may contain letters, digits, `_` and `-`. Dots are reserved for built-ins.
The Set Variable action creates a runtime variable if its name is not already
defined. Runtime values are not persisted; restarting Starkad restores the
config defaults.

## Commands

Shell commands and command-backed key states receive every variable as an
environment variable:

```text
STARKAD_VAR_PAGE_NAME
STARKAD_VAR_MIC_MUTED
STARKAD_VAR_MEDIA_TITLE
```

Dots and other non-alphanumeric characters become `_`; names are upper-cased.
The environment is the normal process environment plus these additions. Values
are never substituted into the shell text, so `$(...)` and `${...}` remain
under the user's control. Names are normalized by upper-casing and replacing
punctuation with `_`; a normalized collision is resolved deterministically with
built-ins first. Inherited `STARKAD_VAR_*` entries are removed before the new
values are appended.

Command-backed key state is polled about every 2.5 s; changing a variable does
not immediately rerun it.

## Set Variable action

- **Variable name** — target name.
- **Value** — used in Set mode.
- **Set / Toggle** — Toggle flips truthy values: empty/`false`/`0`/`off`/`no`
  become `true`; `true` becomes `false`.

## Variable-backed key state

Set a key’s state source to **Var**, then enter a variable name and optional
value. The key is on when the variable equals that value; with an empty value,
the variable’s truthiness is used.

## Surface

Labels and on-labels are resolved in the key renderer. Title and Value styles
fall back to the resolved label, so all three styles can display variables.
Plugin-provided titles are not interpolated.

## Deliberately deferred

- Interpolation into shell text (environment variables are supported).
- Variables in plugin settings JSON.
- Colour interpolation.
- Expressions, functions and conditionals.
- Persisting runtime variable values.
- A variable editor in Settings; the current list is read-only.
