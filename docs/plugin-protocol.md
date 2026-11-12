# Starkad plugin protocol

Plugins are child processes launched by Starkad. Communication is newline-delimited
JSON over stdin/stdout. Plugins may be written in any language; the bundled
examples use Python 3.

## Manifest

Place a plugin in a directory under the configured plugin directory. The default
is `${XDG_DATA_HOME:-~/.local/share}/starkad/plugins`; bundled reference plugins
are seeded there on first run. The directory must contain `manifest.json`:

```json
{
  "id": "com.example.hello",
  "name": "Hello",
  "version": "1.0.0",
  "author": "You",
  "description": "Example plugin",
  "command": ["python3", "plugin.py"],
  "actions": [
    {
      "id": "hello",
      "name": "Hello",
      "icon": "bolt",
      "description": "Says hello",
      "default_style": "title"
    }
  ]
}
```

Fields:

- `id` — unique plugin identifier, reverse-DNS recommended.
- `name`, `version`, `author`, `description` — display metadata.
- `command` — argv array. The process runs with the plugin directory as cwd.
- `actions` — actions exposed to the editor. `icon` may be a built-in icon name
  (`clock`, `cpu`, `terminal`, `globe`, etc.) or an image path supplied through
  `set_image`. `default_style` is `icon_label`, `title`, or `value`.

## Host-to-plugin messages

Each line is a JSON object. The host sends:

```json
{"type":"hello","host":"starkad","protocol":1}
{"type":"will_appear","context":"default/main/11","action":"clock","settings":[]}
{"type":"will_disappear","context":"default/main/11"}
{"type":"key_down","context":"default/main/11","action":"clock","settings":[]}
{"type":"key_up","context":"default/main/11","action":"clock","settings":[]}
```

`context` is stable for a key on a page: `<profile>/<page>/<key-index>`.
`settings` is an array of `{"key":"...","value":"..."}` entries from the key's
configuration. Plugins should treat missing settings as defaults.

## Plugin-to-host messages

```json
{"type":"log","message":"ready"}
{"type":"set_title","context":"default/main/11","title":"14:32"}
{"type":"set_subtitle","context":"default/main/11","subtitle":"Thursday"}
{"type":"set_icon","context":"default/main/11","icon":"clock"}
{"type":"set_image","context":"default/main/11","image":"images/face.png"}
```

`set_image` accepts an absolute path or a path relative to the plugin directory.
PNG and JPEG are supported. An image replaces the generated key face; an optional
title is overlaid at the bottom.

## Lifecycle

1. The host starts the process and sends `hello`.
2. When a page containing the plugin action becomes active, the host sends
   `will_appear` for each context.
3. The host sends `key_down` and `key_up` when the physical key is pressed and
   released.
4. When the page is left, the host sends `will_disappear`.
5. The host stops the process on exit or plugin reload.

Plugins may update their display at any time while they are running. The host
re-renders the affected deck keys and sends them to the device.

## Elgato SDK plugins

Elgato plugins (and OpenDeck plugins, which use the same SDK) are supported
without source changes. Starkad recognizes an Elgato `manifest.json` (the one
with `Actions`, `CodePath` and `UUID`), synthesizes a native manifest that runs
`scripts/elgato_bridge.py`, and the bridge:

- starts the plugin with `-port <port> -pluginUUID <uuid> -registerEvent
  registerPlugin -info <json>`, exactly as the official software does, including
  the device list in the registration info;
- hosts a local WebSocket server and translates `willAppear`, `keyDown`,
  `keyUp`, `willDisappear` into the Starkad stdio messages;
- translates `setTitle`, `setImage` (base64 PNG/JPEG written to the cache),
  `logMessage` and `openUrl` back to Starkad;
- answers `getSettings` and `setSettings` with `didReceiveSettings`, so SDK
  plugins that render from persisted settings (the common SDK v2 pattern) work;
- persists per-plugin settings under
  `~/.config/starkad/elgato_settings_<uuid>.json` and global settings under
  `~/.config/starkad/elgato_global_<uuid>.json`, answering
  `getSettings`/`setSettings` and `getGlobalSettings`/`setGlobalSettings`;
- runs a single-threaded select() loop over stdin and the plugin socket, so a
  stalled plugin or a closed socket cannot deadlock the adapter.

Property inspectors are not rendered as HTML yet: `sendToPropertyInspector` and
`propertyInspectorDidAppear` are accepted and ignored. Settings can instead be
edited as JSON in Starkad's inspector, which is sent to the bridge as
`settings_json` and becomes the plugin's settings object; dial/touch events are
not forwarded.

Install plugins from the Plugins dialog or:

```
./starkad --install-plugin <git-url | .streamDeckPlugin | directory>
```

Git installs are cloned and every `.sdPlugin` in the repository is built with
npm when it ships TypeScript and the built `CodePath` is missing; each plugin is
installed. Adapter logs go to `~/.cache/starkad/elgato_bridge.log`; native
plugin stderr is written to `~/.cache/starkad/plugins/<plugin-id>.log`. Node.js must
be installed.

## Presets extension

Native Starkad manifests may add a `presets` array. This is not part of
Elgato's manifest schema; Elgato plugins are adapted without presets.

```json
"presets": [
  {
    "id": "play",
    "name": "Play",
    "description": "Start playback",
    "action": "play_action",
    "label": "Play",
    "icon": "dot",
    "style": "icon_label",
    "bg": "emerald",
    "fg": "#FFFFFF",
    "settings_json": "{}"
  }
]
```

`action` must name an action in the same manifest. The loader drops presets
with missing/duplicate IDs, empty names, unknown actions or malformed entries.
Applying a preset copies its action and settings into a normal key; it does not
link back to the plugin.

## Example

See `plugins/clock/plugin.py` and `plugins/sysmon/plugin.py` for complete working
implementations.
