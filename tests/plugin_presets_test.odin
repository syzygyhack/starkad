package main

import "core:fmt"
import "core:os"
import "starkad:plugins"

failures := 0
check :: proc(cond: bool, label: string) {
	if !cond { fmt.eprintln("FAIL:", label); failures += 1 }
}

main :: proc() {
	dir := "/tmp/starkad-plugin-presets-test"
	_ = os.remove_all(dir)
	_ = os.make_directory_all(fmt.tprintf("%s/plug", dir))
	manifest := `{
		"id": "test.presets",
		"name": "Test Presets",
		"version": "1",
		"author": "test",
		"command": ["true"],
		"actions": [{"id": "act", "name": "Do it", "icon": "dot", "description": "a"}],
		"presets": [
			{"id": "good", "name": "Good", "description": "valid", "action": "act", "label": "Do", "icon": "dot"},
			{"id": "bad", "name": "Bad", "description": "missing action", "action": "nope"},
			{"id": "badjson", "name": "Bad JSON", "description": "invalid settings", "action": "act", "settings_json": "{broken"},
			{"id": "arrayjson", "name": "Array JSON", "description": "not object", "action": "act", "settings_json": "[1,2]"},
			{"id": "trailingjson", "name": "Trailing JSON", "description": "trailing data", "action": "act", "settings_json": "{\"a\":1} junk"},
			{"id": "twojson", "name": "Two JSON", "description": "two values", "action": "act", "settings_json": "{}{}"},
			{"id": "goodjson", "name": "Good JSON", "description": "valid settings", "action": "act", "settings_json": "{\"key\":true}"}
		]
	}`
	_ = os.write_entire_file_from_string(fmt.tprintf("%s/plug/manifest.json", dir), manifest)
	host := plugins.load_plugins(dir)
	check(len(host.plugins) == 1, "plugin loaded")
	if len(host.plugins) == 1 {
		p := host.plugins[0]
		check(len(p.manifest.presets) == 2, "invalid presets filtered")
		if len(p.manifest.presets) == 2 {
			check(p.manifest.presets[0].id == "good", "preset id kept")
			check(p.manifest.presets[0].action == "act", "preset action kept")
			check(p.manifest.presets[1].id == "goodjson", "valid settings preset kept")
			check(p.manifest.presets[1].settings_json == "{\"key\":true}", "settings JSON retained")
		}
	}
	plugins.destroy_host(host)
	_ = os.remove_all(dir)
	if failures > 0 { fmt.eprintln(failures, "plugin presets test(s) failed"); os.exit(1) }
	fmt.println("plugin presets test: all checks passed")
}
