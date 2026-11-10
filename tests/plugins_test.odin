package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import "starkad:plugins"

main :: proc() {
	failures := 0
	host := plugins.load_plugins("plugins")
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
		time.sleep(4 * time.Second)
		if d, ok := plugins.plugin_display(host, "default/main/0"); ok {
			fmt.println("elgato display:", d.title, "|", d.subtitle)
		} else {
			fmt.println("no elgato display (plugin may not set one)")
		}
		plugins.plugin_key_event(host, "com.elgato.hello-world", "com.elgato.hello-world.newstring", "default/main/0", true, nil)
		time.sleep(1 * time.Second)
		if d, ok := plugins.plugin_display(host, "default/main/0"); ok {
			fmt.println("elgato after key_down:", d.title)
		}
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
