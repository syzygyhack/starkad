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
{"type":"will_appear","context":"default/main/11","action":"clock","settings_json":"{\"titleKey\":\"on\"}"}
{"type":"will_disappear","context":"default/main/11"}
{"type":"key_down","context":"default/main/11","action":"clock","settings_json":"{\"titleKey\":\"on\"}"}
{"type":"key_up","context":"default/main/11","action":"clock","settings_json":"{\"titleKey\":\"on\"}"}
{"type":"set_settings","context":"default/main/11","settings_json":"{\"titleKey\":\"on\"}"}
```

`context` is stable for a key on a page: `<profile>/<page>/<key-index>`.
Nested actions append `#ksN` (key step N) or `#sN` (Multi Action step N); treat
the whole string as opaque and never parse or reconstruct it.

Both settings fields are optional. `settings` is the legacy array form
(`{"key":"...","value":"..."}` entries); `settings_json` is the canonical
JSON-object string and is sent alongside it when the key has plugin settings.
Do not require either field to be present. A plugin may send `set_settings` back
to the host with the same context and a JSON-object string; the host persists it
and replays it on the next `will_appear`. Plugins should treat missing settings
as defaults.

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
5. The host stops the process on exit or plugin reload. A crashed plugin is
   restarted with backoff; its live contexts are replayed with their last
   persisted settings.

Plugins may update their display at any time while they are running. The host
re-renders the affected deck keys and sends them to the device.

## Elgato SDK plugins

Elgato plugins (and OpenDeck plugins, which use the same SDK) are supported on a
best-effort basis. The tested path is Node plugins using the bundled samples and
standard SDK messages. Starkad recognizes an Elgato `manifest.json` (the one
with `Actions`, `CodePath` and `UUID`), synthesizes a native manifest that runs
`scripts/elgato_bridge.py`, and the bridge:

- starts the plugin with the standard `-port <port> -pluginUUID <uuid>
  -registerEvent registerPlugin -info <json>` arguments;
- hosts a local WebSocket server and translates Starkad `will_appear`,
  `key_down`, `key_up` and `will_disappear` stdio messages into SDK
  `willAppear`, `keyDown`, `keyUp` and `willDisappear` events;
- translates SDK `setTitle`, `setImage` (base64 PNG/JPEG written to the cache),
  `logMessage` and `openUrl` back to Starkad stdio messages;
- answers `getSettings` and `setSettings` with `didReceiveSettings`, so SDK
  plugins that render from persisted settings (the common SDK v2 pattern) work;
- persists per-plugin settings under
  `~/.config/starkad/elgato_settings_<uuid>.json` and global settings under
  `~/.config/starkad/elgato_global_<uuid>.json`, answering
  `getSettings`/`setSettings` and `getGlobalSettings`/`setGlobalSettings`;
- runs a single-threaded select() loop over stdin and the plugin socket; socket
  sends have a timeout and input buffers are bounded, so a stalled plugin cannot
  grow memory without limit;
- advertises a fixed 5×3 device in the registration info. Non-MK.2 geometry,
  dial/touch events, and plugins that require a platform-specific native binary
  or an HTML property inspector are not supported unchanged.

Property inspectors are not rendered as HTML yet: `sendToPropertyInspector` and
`propertyInspectorDidAppear` are accepted and ignored. Settings can instead be
edited as JSON in Starkad's inspector, which is sent to the bridge as
`settings_json` and becomes the plugin's settings object. Plugins that depend on
the SDK's rendered inspector or on Node/platform modules absent from the host
will need adaptation.

Install plugins from the Plugins dialog or:

```
./starkad --install-plugin <git-url | .streamDeckPlugin | directory>
```

Git installs are cloned. When a manifest has no `CodePath` on disk, npm is
available, and a nearby `package.json` exists, the installer runs `npm install`
and `npm run build` before installing the plugin. Installation can therefore
execute package scripts; install trusted sources only. Adapter logs go to
`~/.cache/starkad/elgato_bridge.log`; native plugin stderr is written to
`~/.cache/starkad/plugins/<plugin-id>.log`. Node.js must be installed.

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
