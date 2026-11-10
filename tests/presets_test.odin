package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "starkad:config"
import "starkad:presets"
import "starkad:render"

failures := 0
check :: proc(cond: bool, label: string) {
	if !cond {
		fmt.eprintln("FAIL:", label)
		failures += 1
	}
}

same_ptr :: proc(a, b: string) -> bool {
	if len(a) == 0 || len(b) == 0 { return len(a) == 0 && len(b) == 0 }
	return raw_data(a) == raw_data(b)
}

catalog_valid :: proc() -> bool {
	for &q in presets.catalog() {
		if ok, _ := presets.validate(&q); !ok { return false }
	}
	return true
}

free_key :: proc(k: config.Key) {
	if len(k.label) > 0 { delete(k.label) }
	if len(k.icon) > 0 { delete(k.icon) }
	if len(k.bg) > 0 { delete(k.bg) }
	if len(k.fg) > 0 { delete(k.fg) }
	if len(k.style) > 0 { delete(k.style) }
	if len(k.image) > 0 { delete(k.image) }
	if len(k.state_source) > 0 { delete(k.state_source) }
	if len(k.state_command) > 0 { delete(k.state_command) }
	if len(k.state_var) > 0 { delete(k.state_var) }
	if len(k.state_value) > 0 { delete(k.state_value) }
	if len(k.icon_on) > 0 { delete(k.icon_on) }
	if len(k.label_on) > 0 { delete(k.label_on) }
	if len(k.bg_on) > 0 { delete(k.bg_on) }
	if len(k.fg_on) > 0 { delete(k.fg_on) }
	if len(k.action.command) > 0 { delete(k.action.command) }
	if len(k.action.hotkey) > 0 { delete(k.action.hotkey) }
	if len(k.action.target) > 0 { delete(k.action.target) }
	if len(k.action.mode) > 0 { delete(k.action.mode) }
	if len(k.action.page_id) > 0 { delete(k.action.page_id) }
	if len(k.action.profile_id) > 0 { delete(k.action.profile_id) }
	if len(k.action.text) > 0 { delete(k.action.text) }
	if len(k.action.plugin_id) > 0 { delete(k.action.plugin_id) }
	if len(k.action.plugin_action) > 0 { delete(k.action.plugin_action) }
	if len(k.action.settings_json) > 0 { delete(k.action.settings_json) }
}
main :: proc() {
	cat := presets.catalog()
	check(len(cat) >= 10, "catalog has a useful number of presets")
	seen: map[string]bool
	defer delete(seen)
	for &p in cat {
		check(len(p.id) > 0, "preset id")
		check(!strings.contains(p.id, " "), "preset id has no spaces")
		check(!seen[p.id], "preset id unique")
		seen[p.id] = true
		ok, why := presets.validate(&p)
		check(ok, fmt.tprintf("preset validates: %s: %s", p.id, why))
		check(len(p.name) > 0 && len(p.description) > 0, "preset copy")
		check(p.key.action.kind != "page" && p.key.action.kind != "profile", "no dangling navigation")
		check(len(p.key.state_command) == 0, "no state command")
		check(render.icon_known(p.key.icon), "known preset icon")
		if len(p.key.icon_on) > 0 { check(render.icon_known(p.key.icon_on), "known on-state icon") }
	}
	p, ok := presets.find("builtin.media.play_pause")
	check(ok && p != nil, "find play/pause")
	if ok && p != nil {
		first := presets.instantiate(p, 7)
		second := presets.instantiate(p, 9)
		check(first.index == 7 && second.index == 9, "target index applied")
		check(!same_ptr(first.label, p.key.label), "label is copied")
		check(!same_ptr(first.bg, p.key.bg), "background is copied")
		check(!same_ptr(first.action.mode, p.key.action.mode), "action strings copied")
		check(!same_ptr(first.label, second.label), "copies do not share strings")
		delete(first.label)
		first.label = strings.clone("Changed")
		check(p.key.label == "Play", "catalog label immutable")
		check(second.label == "Play", "second copy immutable")
		free_key(first)
		free_key(second)
	}
	// Copies must be allocator-clean when the caller destroys the key.
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	old_alloc := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	tk := presets.instantiate(p, 3)
	config.destroy_key(&tk)
	context.allocator = old_alloc
	check(len(track.allocation_map) == 0, "preset copy has no leaks")
	check(len(track.bad_free_array) == 0, "preset copy has no bad frees")

	// Empty strings must not be treated as shared allocations.
	check(same_ptr("", ""), "empty pointers are neutral")
	// A second catalog call from after stack churn must still be valid.
	check(catalog_valid(), "catalog survives nested call")
	if failures > 0 {
		fmt.eprintln(failures, "presets test(s) failed")
		os.exit(1)
	}
	fmt.println("presets test: all checks passed")
}
