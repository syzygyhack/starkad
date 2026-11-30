package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import "starkad:plugins"

main :: proc() {
	failures := 0

	host := plugins.load_plugins("plugins")
	// Load the temporary overlay fixture after the real plugin root: the
	// loader caches the bridge script path from the first root it sees.
	// Platform overlay: an empty Description is an explicit override, while
	// actions still come from the base manifest.
	overlay_root := fmt.tprintf("/tmp/starkad-overlay-test-%d", time.time_to_unix_nano(time.now()))
	if os.make_directory_all(overlay_root) != nil { os.exit(1) }
	defer os.remove_all(overlay_root)
	plugin_dir := fmt.tprintf("%s/com.example.overlay", overlay_root)
	if os.make_directory_all(plugin_dir) != nil { os.exit(1) }
	base := `{"UUID":"com.example.overlay","Name":"Base","Description":"base","Version":"1.0","Actions":[{"UUID":"run","Name":"Run","Icon":"icon.png"},{"UUID":"inspect","Name":"Inspect","Icon":"icon.png","PropertyInspectorPath":"ui/inspect.html"}]}`
	overlay := `{"Name":"Linux","Description":""}`
	if os.write_entire_file_from_string(fmt.tprintf("%s/manifest.json", plugin_dir), base) != nil { os.exit(1) }
	if os.write_entire_file_from_string(fmt.tprintf("%s/manifest.linux.json", plugin_dir), overlay) != nil { os.exit(1) }
	overlay_host := plugins.load_plugins(overlay_root)
	if len(overlay_host.plugins) != 1 || overlay_host.plugins[0].manifest.name != "Linux" || len(overlay_host.plugins[0].manifest.description) != 0 || len(overlay_host.plugins[0].manifest.actions) != 2 {
		fmt.println("overlay manifest merge failed")
		failures += 1
	} else if inspect_action, ok := plugins.plugin_find_action(overlay_host.plugins[0], "inspect"); !ok || inspect_action.property_inspector != "ui/inspect.html" {
		fmt.println("action property inspector not retained")
		failures += 1
	}
	plugins.plugin_stop_all(overlay_host)
	fmt.println("plugins loaded:", len(host.plugins))
	for p in host.plugins {
		fmt.println(" -", p.manifest.id, p.manifest.name, "actions:", len(p.manifest.actions), "dir:", p.dir, "cmd:", p.manifest.command)
	}
	if !plugins.plugin_activate(host, "com.starkad.clock", "clock", "default/main/11", nil) {
		fmt.println("clock activate failed")
		failures += 1
	}
	if !plugins.plugin_activate(host, "com.starkad.sysmon", "cpu", "default/main/12", nil) {
		fmt.println("sysmon activate failed")
		failures += 1
	}
	time.sleep(3 * time.Second)
	if d, ok := plugins.plugin_display(host, "default/main/11"); ok {
		fmt.println("clock display:", d.title, "|", d.subtitle)
	} else {
		fmt.println("no clock display")
		failures += 1
	}
	time.sleep(3 * time.Second)
	if d, ok := plugins.plugin_display(host, "default/main/12"); ok {
		fmt.println("sysmon display:", d.title, "|", d.subtitle)
	} else {
		fmt.println("no sysmon display")
		failures += 1
	}
	if plugins.plugin_activate(host, "com.elgato.hello-world", "com.elgato.hello-world.newstring", "default/main/0", nil, "{\"titleKey\": \"on\"}") {
		before := ""
		before_version: int = 0
		got_display := false
		// Node startup is slower on shared CI runners than on a workstation.
		// Poll for the first frame instead of assuming a fixed four seconds.
		for _ in 0 ..< 100 {
			if d, ok := plugins.plugin_display(host, "default/main/0"); ok {
				before = d.title
				before_version = plugins.plugin_display_version(host, "default/main/0")
				fmt.println("elgato display:", d.title, "|", d.subtitle)
				got_display = true
				break
			}
			time.sleep(100 * time.Millisecond)
		}
		if !got_display {
			fmt.println("no elgato display (plugin may not set one)")
			failures += 1
		}
		if !plugins.plugin_key_event(host, "com.elgato.hello-world", "com.elgato.hello-world.newstring", "default/main/0", true, nil) {
			fmt.println("elgato key_down was not delivered")
			failures += 1
		}
		for _ in 0 ..< 100 {
			if plugins.plugin_display_version(host, "default/main/0") != before_version { break }
			time.sleep(100 * time.Millisecond)
		}
		if d, ok := plugins.plugin_display(host, "default/main/0"); ok {
			fmt.println("elgato after key_down:", d.title)
			if plugins.plugin_display_version(host, "default/main/0") == before_version { failures += 1 }
		} else {
			failures += 1
		}
	} else {
		fmt.println("elgato activation failed")
		failures += 1
	}
	if len(host.plugins) > 0 {
		path := plugins.plugin_log_path(host.plugins[0])
		big := make([]u8, 1200 * 1024)
		if os.write_entire_file_from_bytes(path, big) == nil {
			plugins.plugin_trim_logs(host)
			live, _ := os.read_entire_file_from_path(path, context.temp_allocator)
			archive, aerr := os.read_entire_file_from_path(fmt.tprintf("%s.1", path), context.temp_allocator)
			if info, err := os.stat(path, context.temp_allocator); err == nil && info.size <= 1024 * 1024 && strings.contains(string(live), "plugin log trimmed") && aerr == nil && len(archive) <= 64 * 1024 {
				fmt.println("plugin log trimmed")
			} else {
				fmt.println("plugin log trim failed")
				failures += 1
			}
		} else {
			fmt.println("could not seed plugin log")
			failures += 1
		}
		delete(big)
	}
	plugins.plugin_stop_all(host)
	if failures > 0 { os.exit(1) }
	fmt.println("stopped")
}
