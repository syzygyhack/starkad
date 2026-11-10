# Presets

The action palette has two tabs: **Actions** and **Presets**. Presets are
complete key definitions, not a new action type. Applying one copies its
action, label, icon, style, colours and feedback state onto the selected key.

## Using a preset

1. Select a key, or drag a preset onto one.
2. Open the inspector's action palette and choose **Presets**.
3. Click a preset row to apply it to the selected key, or drag the row onto
   another key.

The previous key is kept in a one-slot undo buffer. Press `Ctrl+Z` while the
editor has focus to restore it. Applying another preset replaces that buffer.

Presets are copies: editing the applied key never edits the catalog, and
plugin actions are not linked.

## Built-in catalog

| Category | Preset |
| --- | --- |
| Media | Play / Pause, Next Track, Previous Track, Now Playing |
| Audio | Volume Up, Volume Down, Speaker Mute, Microphone Mute, Push to Talk |
| Navigation | Back |
| System | Lock Screen, Screensaver |
| Utility | Caps Lock Indicator |

Speaker and microphone presets use the existing state provider, so their
on-state icon, label and colour work immediately. Caps uses `state_source =
"caps"`. Now Playing uses `{{media.title}}`.

## Plugin presets

Starkad manifests may include a `presets` array. Each entry names an existing
plugin action and provides a complete key. The loader drops unknown actions,
duplicate IDs and malformed entries. Elgato manifests have no preset section;
this is a Starkad-specific extension.

## Deliberately absent

- Pages and profiles; their IDs can dangle across configs.
- Command-backed state and nested Multi Actions in the built-in catalog; both
  are too risky there. Plugin presets copy their declared action and settings.
- Linked presets; portable page bundles are a separate Settings feature.
