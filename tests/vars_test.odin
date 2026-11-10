package main

import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "starkad:vars"

failures := 0

check :: proc(cond: bool, label: string) {
	if !cond {
		fmt.eprintln("FAIL:", label)
		failures += 1
	}
}

main :: proc() {
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	alloc := mem.tracking_allocator(&track)

	r: vars.Registry
	vars.init(&r, alloc)

	no_token := "plain $HOME ${HOME} $(date) $1"
	out := vars.interpolate(&r, no_token, alloc)
	check(out == no_token, "shell dollars untouched")
	check(vars.has_refs(no_token) == false, "no refs")

	check(vars.set(&r, "mic.muted", "true", .Builtin) == .Changed, "builtin set")
	check(vars.set(&r, "custom", "hello", .Custom) == .Changed, "custom set")
	check(vars.set(&r, "custom", "hello", .Custom) == .Unchanged, "same value no bump")
	check(r.generation == 2, "generation counts real changes")
	check(vars.set(&r, "custom", "x", .Custom) == .Changed, "custom update")
	check(r.generation == 3, "generation update")
	check(vars.set(&r, "custom", "y", .Custom) == .Changed, "custom update 2")
	check(r.generation == 4, "generation update 2")
	check(vars.set(&r, "mic.muted", "false", .Custom) == .Protected, "builtin protected")
	check(vars.set(&r, "bad name", "x", .Custom) == .Invalid, "invalid name rejected")
	check(vars.set(&r, "a.b", "x", .Custom) == .Invalid, "custom dot rejected")

	g1 := vars.interpolate(&r, "muted={{mic.muted}} custom={{custom}}", alloc)
	check(g1 == "muted=true custom=y", "interpolation")
	delete(g1, alloc)
	unknown := vars.interpolate(&r, "{{nope}}", alloc)
	check(unknown == "{{nope}}", "unknown copied")
	delete(unknown, alloc)
	malformed := vars.interpolate(&r, "{{", alloc)
	check(malformed == "{{", "malformed copied")
	invalid := vars.interpolate(&r, "{{bad name}}", alloc)
	check(invalid == "{{bad name}}", "invalid token copied")
	utf8 := vars.interpolate(&r, "é {{custom}} 世界", alloc)
	check(utf8 == "é y 世界", "utf8 preserved")
	delete(utf8, alloc)
	check(vars.truthy("true") && vars.truthy("1") && !vars.truthy("false") && !vars.truthy("0"), "truthy")
	env := vars.env_name("media.title", alloc)
	check(env == "MEDIA_TITLE", "env name mapping")
	env2 := vars.env_name("my-flag", alloc)
	check(env2 == "MY_FLAG", "env punctuation mapping")
	delete(env)
	delete(env2)

	// Environment builder: inherited STARKAD_VAR_* is stripped, built-ins win
	// normalized-name collisions, and long values survive intact.
	_ = vars.set(&r, "page.name", "Built in", .Builtin)
	_ = vars.set(&r, "page-name", "Custom", .Custom)
	long_value := strings.repeat("x", 4096, alloc)
	set_long := vars.set(&r, "long_value", long_value, .Custom)
	check(set_long == .Changed, "long custom set")
	delete(long_value, alloc)
	base := []string{"KEEP=1", "STARKAD_VAR_STALE=old", "STARKAD_VAR_PAGE_NAME=stale"}
	env3 := vars.build_env(base, &r, alloc)
	found_keep, found_stale, found_page, found_long := false, false, false, false
	page_name_count := 0
	for entry in env3 {
		if entry == "KEEP=1" { found_keep = true }
		if strings.has_prefix(entry, "STARKAD_VAR_STALE") { found_stale = true }
		if strings.has_prefix(entry, "STARKAD_VAR_PAGE_NAME=") { page_name_count += 1; if entry == "STARKAD_VAR_PAGE_NAME=Built in" { found_page = true } }
		if strings.has_prefix(entry, "STARKAD_VAR_LONG_VALUE=") && len(entry) > 4096 { found_long = true }
	}
	check(found_keep, "base environment preserved")
	check(!found_stale, "inherited var stripped")
	check(found_page, "builtin wins env collision")
	check(page_name_count == 1, "colliding custom env entry omitted")
	check(found_long, "long env value intact")
	for entry in env3 {
		if strings.has_prefix(entry, "STARKAD_VAR_") { delete(entry, alloc) }
	}
	delete(env3, alloc)

	// A custom entry with a built-in-shaped name must be taken over by the
	// built-in publisher, then permanently protected.
	r2: vars.Registry
	vars.init(&r2, alloc)
	check(vars.set(&r2, "caps", "custom", .Custom) == .Changed, "custom caps allowed before publish")
	check(vars.set(&r2, "caps", "true", .Builtin) == .Changed, "builtin takes ownership")
	check(vars.set(&r2, "caps", "false", .Custom) == .Protected, "builtin caps protected")
	caps_value, caps_ok := vars.get(&r2, "caps")
	check(caps_ok && caps_value == "true", "builtin caps survives")
	vars.destroy(&r2)

	vars.destroy(&r)
	check(len(track.bad_free_array) == 0, "no bad frees")
	check(len(track.allocation_map) == 0, "no leaks")

	if failures > 0 {
		fmt.eprintln(failures, "vars test(s) failed")
		os.exit(1)
	}
	fmt.println("vars test: all checks passed")
}
