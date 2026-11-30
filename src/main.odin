package main

import "core:c"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sys/posix"
import "core:time"
import "vendor:sdl2"
import "starkad:actions"
import "starkad:bundle"
import "starkad:config"
import "starkad:device"
import "starkad:presets"
import "starkad:vars"

find_root :: proc() -> string {
	valid_root :: proc(dir: string) -> bool {
		return os.exists(fmt.tprintf("%s/assets/fonts/Inter-Regular.ttf", dir))
	}
	if env := os.get_env_alloc("STARKAD_ROOT", context.temp_allocator); len(env) > 0 {
		if valid_root(env) { return strings.clone(env) }
	}
	exe := os.args[0]
	if real, err := os.read_link("/proc/self/exe", context.temp_allocator); err == nil && len(real) > 0 {
		exe = real
	}
	if slash := strings.last_index(exe, "/"); slash >= 0 {
		dir := exe[:slash]
		if valid_root(dir) { return strings.clone(dir) }
		parent := fmt.tprintf("%s/..", dir)
		if valid_root(parent) { return strings.clone(parent) }
		// Installed layout: <prefix>/bin/starkad with assets under
		// <prefix>/share/starkad/assets.
		share := fmt.tprintf("%s/../share/starkad", dir)
		if valid_root(share) { return strings.clone(share) }
	}
	// Source-tree fallback for a launcher that did not resolve /proc/self/exe.
	if cwd, err := os.get_working_directory(context.temp_allocator); err == nil && valid_root(cwd) {
		return strings.clone(cwd)
	}
	return strings.clone(".")
}

remove_last_char :: proc(buf: ^[dynamic]u8) {
	n := len(buf)
	if n == 0 { return }
	cut := 1
	for cut < n && (buf[n - cut] & 0xC0) == 0x80 {
		cut += 1
	}
	resize(buf, n - cut)
}

Version_Info :: struct {
	major, minor, patch: int,
	pre:                 string,
}

parse_version :: proc(text: string) -> (v: Version_Info, ok: bool) {
	s := strings.trim_prefix(strings.trim_space(text), "v")
	if len(s) == 0 { return v, false }
	if i := strings.index(s, "+"); i >= 0 {
		if i == len(s) - 1 { return v, false }
		s = s[:i]
	}
	core := s
	if i := strings.index(s, "-"); i >= 0 {
		if i == len(s) - 1 { return v, false }
		core = s[:i]
		v.pre = s[i + 1:]
	}
	parts := strings.split(core, ".")
	defer delete(parts)
	if len(parts) != 3 { return v, false }
	if v.major, ok = strconv.parse_int(parts[0], 10); !ok { return v, false }
	if v.minor, ok = strconv.parse_int(parts[1], 10); !ok { return v, false }
	if v.patch, ok = strconv.parse_int(parts[2], 10); !ok { return v, false }
	return v, true
}

prerelease_parts :: proc(pre: string) -> (base: string, number: int) {
	i := len(pre)
	for i > 0 && pre[i - 1] >= '0' && pre[i - 1] <= '9' { i -= 1 }
	number, _ = strconv.parse_int(pre[i:], 10)
	return pre[:i], number
}

version_newer :: proc(candidate, current: string) -> bool {
	c, cok := parse_version(candidate)
	q, qok := parse_version(current)
	if !cok || !qok { return false }
	if c.major != q.major { return c.major > q.major }
	if c.minor != q.minor { return c.minor > q.minor }
	if c.patch != q.patch { return c.patch > q.patch }
	if len(c.pre) == 0 { return len(q.pre) > 0 }
	if len(q.pre) == 0 { return false }
	cb, cn := prerelease_parts(c.pre)
	qb, qn := prerelease_parts(q.pre)
	if strings.compare(cb, qb) != 0 { return strings.compare(cb, qb) > 0 }
	return cn > qn
}

Release_Info :: struct {
	tag_name: string `json:"tag_name"`,
	draft:    bool   `json:"draft"`,
}


// Deterministic UI regression check: drives the real draw/event path with
// synthesized clicks computed from the live layout, then reports pass/fail.
ui_selftest :: proc(app: ^App) -> bool {
	app.debug = true
	// The fixture assigns literal action fields directly; keep the selftest
	// config borrowed rather than exercising owned-key destruction with them.
	app.cfg = config.default_config()
	config.normalize_config(&app.cfg)
	tmp_base := os.get_env_alloc("TMPDIR", context.temp_allocator)
	if len(tmp_base) == 0 { tmp_base = "/tmp" }
	selftest_dir := ""
	for i in 0 ..< 32 {
		candidate := fmt.tprintf("%s/starkad-selftest-%d-%d", tmp_base, os.get_pid(), i)
		if os.make_directory(candidate, os.perm_number(0o700)) == nil { selftest_dir = candidate; break }
	}
	if len(selftest_dir) == 0 {
		fmt.eprintln("selftest: could not create a private temporary directory")
		return false
	}
	defer os.remove_all(selftest_dir)
	app.scale_mult = 1.0
	pw0, ph0: c.int
	sdl2.GetWindowSizeInPixels(app.window, &pw0, &ph0)
	app_sync_view(app, int(pw0), int(ph0))
	pass := 0
	fail := 0
	check :: proc(cond: bool, name: string, pass: ^int, fail: ^int) {
		if cond {
			fmt.println("  PASS", name)
			pass^ += 1
		} else {
			fmt.println("  FAIL", name)
			fail^ += 1
		}
	}
	check(version_newer("0.2.0-beta3", "0.2.0-beta2"), "newer beta is newer", &pass, &fail)
	check(!version_newer("0.2.0-beta1", "0.2.0-beta2"), "older beta is not newer", &pass, &fail)
	check(version_newer("0.2.0", "0.2.0-beta2"), "stable beats beta", &pass, &fail)
	check(!version_newer("0.1.9", "0.2.0-beta2"), "older stable is not newer", &pass, &fail)
	check(!version_newer("0.2.0-beta1+build", "0.2.0-beta2"), "build metadata is ignored", &pass, &fail)
	check(!version_newer("0.2.0-", "0.2.0-beta2"), "empty prerelease is rejected", &pass, &fail)
	click :: proc(app: ^App, x, y: f32) {
		app.mouse_x = int(x)
		app.mouse_y = int(y)
		app.mouse_clicked = true
		app.click_consumed = false
		ui_draw(app)
		app.mouse_clicked = false
		app.click_consumed = false
		app.mouse_released = true
		app_drag_release(app)
		app.mouse_released = false
	}

	// Let ui_center lay out the stage, then click its actual first key.
	ui_draw(app)
	key0x := app.deck_fx + app.deck_pad + app.deck_ks * 0.5
	key0y := app.deck_fy + app.deck_pad + app.deck_ks * 0.5
	ks := app.deck_ks

	click(app, key0x, key0y)
	check(app.selected_key == 0, "select key 0", &pass, &fail)

	prof := app_profile(app)
	page_rows := prof != nil ? len(prof.pages) : 0
	// Sidebar rows: profiles list (50 px each), New profile, PAGES label,
	// New page button, then 52 px page rows.
	media_y := f32(335 + 50 * len(app.cfg.profiles))
	click(app, 100, media_y)
	check(app.page_idx == 1, "switch to page 2", &pass, &fail)
	check(app.selected_key == -1, "selection cleared on page switch", &pass, &fail)
	check(page_rows >= 2, "two default pages", &pass, &fail)

	click(app, key0x, key0y)
	check(app.selected_key == 0, "select key 0 on page 2", &pass, &fail)

	ix := f32(app.width) - ui_inspector_w(app.scale)
	insp_x := ix + 24
	insp_w := ui_inspector_w(app.scale) - 48
	click(app, insp_x + insp_w - 76 + 33, 190)
	check(app.modal == .Action_Palette, "open action palette", &pass, &fail)

	px, py, _, _ := app_palette_rect(app)
	click(app, px + 200, py + 166 + 23)
	key := app_selected_key(app)
	check(app.modal == .None, "palette closes after assign", &pass, &fail)
	check(key != nil && key.action.kind == "command", "action assigned = command", &pass, &fail)
	if key != nil { key.action.command = "true" }

	if app.test_button_y + 36 > f32(app.height) {
		app.scroll_inspector = max(0, app.inspector_content_h - (f32(app.height) - 96))
		ui_draw(app)
	}
	if app.inspector_content_h > f32(app.height) - 96 {
		app.scroll_inspector = max(0, app.inspector_content_h - (f32(app.height) - 96))
		ui_draw(app)
	}
	click(app, insp_x + 20, app.test_button_y + 18)
	check(len(app.toast_msg) > 0, "test action produced feedback", &pass, &fail)

	// Owned-key edits and destruction (the live config path).
	owned_key := config.clone_key(config.empty_key(0))
	app_set_owned_string(app, &owned_key.label, "owned-label", config.key_is_owned(&owned_key))
	check(owned_key.label == "owned-label" && config.key_is_owned(&owned_key), "owned field edit", &pass, &fail)
	config.destroy_key(&owned_key)

	// Multi-action execution: two steps, first immediate, second delayed.
	key.action = config.action_multi()
	key.action.steps = make([]config.Action, 2)
	key.action.steps[0] = config.action_command("true")
	key.action.steps[1] = config.action_command("true")
	key.action.steps[1].delay_ms = 50
	app.selected_step = -1
	app_execute_action(app, key)
	check(len(app.pending) == 2, "multi action queued both steps", &pass, &fail)
	app_run_pending(app)
	check(len(app.pending) == 1, "immediate step ran", &pass, &fail)
	sdl2.Delay(80)
	app_run_pending(app)
	check(len(app.pending) == 0, "delayed step ran", &pass, &fail)

	// Drag-and-drop: move key 0's action onto key 1.
	page := app_page(app)
	k0 := page != nil ? config.find_key(page, 0) : nil
	k1 := page != nil ? config.find_key(page, 1) : nil
	if k0 != nil && k1 != nil {
		k0.action = config.action_command("true")
		k1.action = config.empty_action()
		app.drag_from = 0
		app.dragging = true
		app.drag_payload = config.empty_action()
		app.mouse_x = int(key0x + ks + 14)
		app.mouse_y = int(key0y)
		app_drag_release(app)
		check(k1.action.kind == "command", "drag key action to another key", &pass, &fail)
	}

	// Same-frame palette click: down+up arrive before the next draw. The row
	// must become a pending click, not a drag that leaks into the next release.
	app_select_only(app, 7)
	app.modal = .Action_Palette
	app.palette_tab = .Actions
	app.palette_scroll = 0
	app.mouse_x = int(px + 200)
	app.mouse_y = int(py + 166 + 23)
	app.mouse_clicked = true
	app.mouse_down = false
	app.click_consumed = false
	ui_draw(app)
	check(app.palette_click_pending, "same-frame click is pending", &pass, &fail)
	app_flush_palette_click(app)
	sf := app_selected_key(app)
	check(sf != nil && sf.action.kind == "command", "same-frame click assigns", &pass, &fail)
	if sf != nil { sf.action = config.empty_action() }
	app.modal = .None
	app.mouse_clicked = false

	// Generic key-edit undo: palette assignment and clear-key must be reversible.
	app_select_only(app, 3)
	uk := app_selected_key(app)
	if uk != nil {
		old_kind := uk.action.kind
		app_assign_builtin(app, "media")
		check(uk.action.kind == "media", "click assignment applies", &pass, &fail)
		check(app_undo_preset(app), "assignment undo", &pass, &fail)
		check(uk.action.kind == old_kind, "assignment undo restores", &pass, &fail)
	}

	// Palette scroll must reach the true bottom, not a rounded row multiple.
	app.modal = .Action_Palette
	app.palette_tab = .Actions
	app.palette_scroll = 0
	ui_draw(app)
	_, _, _, palette_h := app_palette_rect(app)
	vis := palette_h - 166 - 16
	want := max(0, app.palette_content_h - vis)
	for _ in 0 ..< 24 { app_scroll(app, -1) }
	check(app.palette_scroll >= want - 0.5, "palette reaches bottom", &pass, &fail)
	app.modal = .None
	app.palette_scroll = 0

	// Key clipboard and state-aware mute icon.
	app_select_only(app, 0)
	k0.label = "CopyMe"
	k0.action = config.action_command("true")
	app_copy_key(app, false)
	app_select_only(app, 1)
	app_paste_key(app)
	check(k1.label == "CopyMe" && k1.action.kind == "command", "copy/paste key", &pass, &fail)
	// Group copy/paste: keys 0-1 to keys 2-3.
	app_select_only(app, 0)
	app.selected_flags[1] = true
	app_copy_key(app, false)
	app_select_only(app, 2)
	app_paste_key(app)
	k2 := page != nil ? config.find_key(page, 2) : nil
	k3 := page != nil ? config.find_key(page, 3) : nil
	check(k2 != nil && k3 != nil && k2.label == "CopyMe" && k3.label == "CopyMe", "group copy/paste", &pass, &fail)
	app_delete_selected(app)
	check(k2.action.kind == "none" && k3.action.kind == "none", "group delete", &pass, &fail)
	check(app.undo_group_valid, "group delete records undo", &pass, &fail)
	check(app_undo_preset(app), "group delete undo", &pass, &fail)
	check(k2.label == "CopyMe" && k3.label == "CopyMe", "group delete restore", &pass, &fail)
	if k2 != nil {
		k2.label = "Caps"
		k2.icon = "keyboard"
		k2.state_source = "caps"
		k2.icon_on = "lock"
		k2.label_on = "CAPS ON"
		k2.bg_on = "crimson"
		app.capslock_on = true
		v := app_build_visual(app, k2)
		check(v.icon == "lock" && v.label == "CAPS ON" && v.bg == "crimson", "generic state visuals", &pass, &fail)
		app.capslock_on = false
	}
	if k3 != nil {
		k3.label = "Mic"
		k3.icon = "mic"
		k3.action = config.action_mute("mic")
		app.mute_mic = true
		v := app_build_visual(app, k3)
		check(v.icon == "mic_off", "mute action uses state icon", &pass, &fail)
		app.mute_mic = false
	}

	// Marquee selection: a rectangle across the first two keys selects both.
	app_clear_selection(app)
	app.marquee = true
	app.marquee_add = false
	app.marquee_x0 = app.deck_fx + 20
	app.marquee_y0 = app.deck_fy + 20
	app.marquee_x1 = app.deck_fx + app.deck_pad + app.deck_ks * 1.5
	app.marquee_y1 = app.deck_fy + app.deck_pad + app.deck_ks * 0.9
	app_marquee_finish(app)
	check(app_selected_count(app) >= 2, "marquee selects keys", &pass, &fail)
	app_clear_selection(app)

	check(config.normalize_style("Icon") == "icon", "style case normalization", &pass, &fail)
	check(config.normalize_style("icon_only") == "icon", "style alias normalization", &pass, &fail)
	check(config.normalize_style("anything") == "icon_label", "style fallback", &pass, &fail)
	app.drag_payload = config.action_command("stale")
	app.dragging = false
	app_drag_release(app)
	check(app.drag_payload.kind == "none", "stale drag reset", &pass, &fail)

	// Presets: full-key replacement, no action execution, one-slot undo.
	app_select_only(app, 0)
	pk := app_selected_key(app)
	if pk != nil {
		pk.label = "Old"
		pk.bg_on = "rose"
		pk.state_var = "old"
		pk.action = config.action_command("true")
		pidx := -1
		for p, i in presets.catalog() {
			if p.id == "builtin.media.play_pause" { pidx = i; break }
		}
		applied := app_apply_preset(app, pidx, 0)
		check(applied, "preset applies", &pass, &fail)
		check(pk.label == "Play", "preset label", &pass, &fail)
		check(pk.bg_on == "" && pk.state_var == "", "preset clears stale fields", &pass, &fail)
		check(pk.action.kind == "media", "preset action", &pass, &fail)
		check(app.undo_valid, "preset undo captured", &pass, &fail)
		check(app_undo_preset(app), "preset undo", &pass, &fail)
		check(pk.label == "Old" && pk.action.kind == "command" && pk.bg_on == "rose", "preset undo restores", &pass, &fail)
		pk.label = ""
		pk.bg_on = ""
		pk.state_var = ""
		pk.action = config.empty_action()
	}
	// The actual palette path: open Presets, click the first row, then undo.
	app_select_only(app, 1)
	app.palette_tab = .Presets
	app.modal = .Action_Palette
	ui_draw(app)
	click(app, px + 200, py + 166 + 23)
	pk1 := app_selected_key(app)
	check(app.modal == .None, "preset row closes palette", &pass, &fail)
	check(pk1 != nil && pk1.action.kind == "media", "preset row applies", &pass, &fail)
	if app.undo_valid { _ = app_undo_preset(app) }
	app.palette_tab = .Actions

	// Key steps: each press executes the current step and advances.
	app_select_only(app, 0)
	sk := app_selected_key(app)
	if sk != nil {
		// Adding the first step must preserve the action the key already had.
		sk.steps = nil
		sk.action = config.action_command("true")
		app.selected_key_step = -1
		app_add_key_step(app, "command")
		check(len(sk.steps) == 2 && sk.steps[0].action.kind == "command", "first key step preserves base action", &pass, &fail)
		check(len(sk.steps) > 1 && sk.steps[1].icon == "terminal", "key step takes builtin icon", &pass, &fail)
		check(len(sk.steps) > 0 && sk.steps[0].style == "", "preserved key step inherits key style", &pass, &fail)
		sk.steps = nil
		sk.action = config.empty_action()
		sk.steps = make([]config.Key_Step, 2)
		sk.steps[0] = config.empty_step()
		sk.steps[0].action = config.action_set_var("step_value", "one", "set")
		sk.steps[1] = config.empty_step()
		sk.steps[1].action = config.action_set_var("step_value", "two", "set")
		app.key_step_idx[0] = 0
		app_execute_action(app, sk)
		check(app.key_step_idx[0] == 1, "step advances", &pass, &fail)
		app_execute_action(app, sk)
		check(app.key_step_idx[0] == 0, "step wraps", &pass, &fail)
		step_value, step_ok := vars.get(&app.var_registry, "step_value")
		check(step_ok && step_value == "two", "step action runs", &pass, &fail)
		sk.steps = nil
	}

	// Built-in action icons must stay specific to the action, including when an
	// action is shown as a step in a Multi Action.
	icon_checks := []struct { action: config.Action, icon: string }{
		{config.action_command(config.COMMAND_LOCK), "lock"},
		{config.action_command(config.COMMAND_SLEEP), "moon"},
		{config.action_command(config.COMMAND_LOGOUT), "power"},
		{config.action_command(config.COMMAND_SCREENSAVER), "monitor"},
		{config.action_command("true"), "terminal"},
		{config.action_open("https://example.com"), "external"},
		{config.action_hotkey("ctrl+alt+t"), "keyboard"},
		{config.action_volume("up"), "volume"},
		{config.action_media("play_pause"), "play"},
		{config.action_mute("mic"), "mic"},
		{config.action_mute("speaker"), "mute"},
		{config.action_ptt("mic"), "record"},
		{config.action_page("page"), "layers"},
		{config.action_profile("profile"), "layers"},
		{config.action_back(), "back"},
		{config.action_text("hello"), "type"},
		{config.action_multi(), "bolt"},
		{config.action_set_var("name", "value", "set"), "sliders"},
		{config.action_plugin("plugin", "action"), "puzzle"},
		{config.action_none(), "dot"},
	}
	for c in icon_checks {
		check(app_action_icon(c.action) == c.icon, fmt.tprintf("builtin icon %s", c.action.kind), &pass, &fail)
	}
	for b in BUILTINS {
		if b.kind == "command" || b.kind == "mute" { continue }
		a := app_step_default(app, b.kind)
		check(app_action_name(a) == b.name, fmt.tprintf("builtin name %s", b.kind), &pass, &fail)
		check(app_action_icon(a) == b.icon, fmt.tprintf("builtin metadata icon %s", b.kind), &pass, &fail)
	}

	// Nested Multi Actions flatten into one deadline-ordered queue. The outer
	// action after the nested sequence must not run before its delayed child.
	for &p in app.pending { config.free_action(&p.action); if len(p.ctx) > 0 { delete(p.ctx) } }
	clear(&app.pending)
	inner := config.action_multi()
	inner.steps = make([]config.Action, 2)
	inner.steps[0] = config.action_command("inner-a")
	inner.steps[0].delay_ms = 1000
	inner.steps[1] = config.action_command("inner-b")
	inner.steps[1].delay_ms = 0
	outer := config.action_multi()
	outer.steps = make([]config.Action, 2)
	outer.steps[0] = inner
	outer.steps[1] = config.action_command("outer-c")
	outer.steps[1].delay_ms = 0
	_ = app_enqueue_multi(app, outer, "nested-test", 0, 100.0, 0)
	nested_order_ok := len(app.pending) == 3 &&
		app.pending[0].ctx == "nested-test#s0#s0" &&
		app.pending[1].ctx == "nested-test#s0#s1" &&
		app.pending[2].ctx == "nested-test#s1" &&
		app.pending[2].at >= 100.99 && app.pending[2].at <= 101.01
	check(nested_order_ok, "nested multi keeps deadline order", &pass, &fail)
	for &p in app.pending { config.free_action(&p.action); if len(p.ctx) > 0 { delete(p.ctx) } }
	clear(&app.pending)

	// A stale undo snapshot must not overwrite a key changed after the edit.
	app_select_only(app, 6)
	sk6 := app_selected_key(app)
	if sk6 != nil {
		app_assign_builtin(app, "media")
		sk6.label = "edited-after-undo"
		check(!app_undo_preset(app), "stale undo rejected", &pass, &fail)
		check(sk6.label == "edited-after-undo" && sk6.action.kind == "media", "stale undo leaves newer edit", &pass, &fail)
		sk6.label = ""
		sk6.action = config.empty_action()
	}

	// Step visual precedence: fields set by the active step beat on-state
	// overrides; empty step fields inherit the key's on-state feedback.
	app_select_only(app, 5)
	stepkey := app_selected_key(app)
	if stepkey != nil {
		_ = vars.set(&app.var_registry, "selftest_step", "true", .Custom)
		stepkey.state_source = "var"; stepkey.state_var = "selftest_step"
		stepkey.label = "Key"; stepkey.icon = "play"; stepkey.bg = "#111111"; stepkey.fg = "#eeeeee"
		stepkey.label_on = "On"; stepkey.icon_on = "pause"; stepkey.bg_on = "#222222"; stepkey.fg_on = "#ffffff"
		stepkey.steps = make([]config.Key_Step, 1)
		stepkey.steps[0] = config.empty_step()
		stepkey.steps[0].label = "Step"; stepkey.steps[0].icon = "next"; stepkey.steps[0].bg = "#333333"; stepkey.steps[0].fg = "#dddddd"; stepkey.steps[0].style = "icon"
		stepkey.steps[0].action = config.action_media("play_pause")
		app.key_step_idx[stepkey.index] = 0
		v := app_build_visual(app, stepkey)
		check(v.label == "Step" && v.icon == "next" && v.bg == "#333333" && v.fg == "#dddddd" && v.style == .Icon, "step fields win over on-state", &pass, &fail)
		stepkey.steps[0].label = ""; stepkey.steps[0].icon = ""; stepkey.steps[0].bg = ""; stepkey.steps[0].fg = ""
		v2 := app_build_visual(app, stepkey)
		check(v2.label == "On" && v2.icon == "pause" && v2.bg == "#222222" && v2.fg == "#ffffff" && v2.style == .Icon, "empty step fields inherit on-state", &pass, &fail)
		stepkey.steps = nil
		stepkey.state_source = ""; stepkey.state_var = ""
		stepkey.label = ""; stepkey.label_on = ""; stepkey.icon = ""; stepkey.icon_on = ""; stepkey.bg = ""; stepkey.bg_on = ""; stepkey.fg = ""; stepkey.fg_on = ""; stepkey.style = "icon_label"
	}

	// Trigger dispatch: a variable-change trigger executes its action once.
	app.trigger_armed = true
	app.cfg.triggers = make([]config.Trigger, 1)
	app.cfg.triggers[0] = config.Trigger{
		id = "selftest-trigger", name = "Selftest", enabled = true, event = "var_change",
		variable = "trigger_source", value = "", actions = make([]config.Action, 1),
	}
	app.cfg.triggers[0].actions[0] = config.action_set_var("trigger_fired", "yes", "set")
	app.trigger_last_value[0] = strings.clone("0")
	app.trigger_last_valid[0] = true
	_ = vars.set(&app.var_registry, "trigger_source", "1", .Custom)
	app.trigger_seen_gen = app.var_registry.generation - 1
	app_run_triggers(app)
	trigger_value, trigger_ok := vars.get(&app.var_registry, "trigger_fired")
	check(trigger_ok && trigger_value == "yes", "trigger fires", &pass, &fail)
	app.cfg.triggers = nil
	_ = vars.set(&app.var_registry, "trigger_source", "2", .Custom)
	app_run_triggers(app)

	// Disabled triggers still arm their last value; re-enabling must wait for
	// the next real change rather than firing on the stale enable transition.
	app.cfg.triggers = make([]config.Trigger, 1)
	app.trigger_cooldown_until[0] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-disabled", name = "Disabled", enabled = false, event = "var_change", variable = "disabled_source", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("disabled_fired", "yes", "set")
	app.trigger_last_value[0] = strings.clone("a")
	app.trigger_last_valid[0] = true
	_ = vars.set(&app.var_registry, "disabled_source", "b", .Custom)
	app_run_triggers(app)
	_, disabled_ok := vars.get(&app.var_registry, "disabled_fired")
	check(!disabled_ok, "disabled trigger does not fire", &pass, &fail)
	app.cfg.triggers[0].enabled = true
	app_run_triggers(app)
	_, reenable_ok := vars.get(&app.var_registry, "disabled_fired")
	check(!reenable_ok, "re-enable does not fire stale value", &pass, &fail)
	_ = vars.set(&app.var_registry, "disabled_source", "c", .Custom)
	app.trigger_cooldown_until[0] = 0
	app_run_triggers(app)
	disabled_value, disabled_ok2 := vars.get(&app.var_registry, "disabled_fired")
	check(disabled_ok2 && disabled_value == "yes", "re-enabled trigger fires on next change", &pass, &fail)

	// A variable that is absent at reset must arm on its first observed value,
	// then fire only on the following transition.
	app.cfg.triggers = make([]config.Trigger, 1)
	app.trigger_cooldown_until[0] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-late", name = "Late", enabled = true, event = "var_change", variable = "late_var", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("late_fired", "yes", "set")
	if len(app.trigger_last_value[0]) > 0 { delete(app.trigger_last_value[0]) }
	app.trigger_last_value[0] = ""
	app.trigger_last_valid[0] = false
	app_run_triggers(app)
	_ = vars.set(&app.var_registry, "late_var", "first", .Custom)
	app_run_triggers(app)
	_, late_ok := vars.get(&app.var_registry, "late_fired")
	check(!late_ok, "missing watched variable arms without firing", &pass, &fail)
	_ = vars.set(&app.var_registry, "late_var", "second", .Custom)
	app_run_triggers(app)
	late_value, late_ok2 := vars.get(&app.var_registry, "late_fired")
	check(late_ok2 && late_value == "yes", "armed missing variable fires next change", &pass, &fail)

	// Cross-trigger writes: a later trigger can consume a value written by an
	// earlier trigger in the same tick.
	app.cfg.triggers = make([]config.Trigger, 2)
	app.trigger_cooldown_until[0] = 0; app.trigger_cooldown_until[1] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-cross-a", name = "Cross A", enabled = true, event = "var_change", variable = "cross_source", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("cross_source2", "armed", "set")
	app.cfg.triggers[1] = config.Trigger{id = "t-cross-b", name = "Cross B", enabled = true, event = "var_change", variable = "cross_source2", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[1].actions[0] = config.action_set_var("cross_fired", "yes", "set")
	app.trigger_last_value[0] = strings.clone("idle"); app.trigger_last_valid[0] = true
	app.trigger_last_value[1] = strings.clone("idle"); app.trigger_last_valid[1] = true
	_ = vars.set(&app.var_registry, "cross_source", "go", .Custom)
	_ = vars.set(&app.var_registry, "cross_source2", "idle", .Custom)
	app_run_triggers(app)
	cross_value, cross_ok := vars.get(&app.var_registry, "cross_fired")
	check(cross_ok && cross_value == "yes", "cross-trigger write fires later trigger", &pass, &fail)

	// Interval, focus and device triggers dispatch through the same path.
	app.cfg.triggers = make([]config.Trigger, 1)
	app.trigger_cooldown_until[0] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-interval", name = "Interval", enabled = true, event = "interval", interval_ms = 1000, variable = "", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("interval_fired", "yes", "set")
	app.trigger_next[0] = -1.0
	app_run_triggers(app)
	iv, iv_ok := vars.get(&app.var_registry, "interval_fired")
	check(iv_ok && iv == "yes", "interval trigger fires", &pass, &fail)

	app.trigger_cooldown_until[0] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-focus", name = "Focus", enabled = true, event = "focus", interval_ms = 1000, variable = "", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("focus_fired", "yes", "set")
	if len(app.trigger_seen_focus) > 0 { delete(app.trigger_seen_focus) }
	app.trigger_seen_focus = strings.clone("other-app")
	app.active_app = "test-app"
	app_run_triggers(app)
	fv, fv_ok := vars.get(&app.var_registry, "focus_fired")
	check(fv_ok && fv == "yes", "focus trigger fires", &pass, &fail)

	app.trigger_cooldown_until[0] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-device", name = "Device", enabled = true, event = "device", interval_ms = 1000, variable = "", value = "", actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("device_fired", "yes", "set")
	app.device_present = false
	app.trigger_seen_device = true
	app_run_triggers(app)
	dv, dv_ok := vars.get(&app.var_registry, "device_fired")
	check(dv_ok && dv == "yes", "device trigger fires", &pass, &fail)
	app.cfg.triggers = nil
	app.active_app = ""
	app_run_triggers(app)

	// Variables: built-in interpolation, set_var, and var-backed state.
	app_select_only(app, 0)
	vk := app_selected_key(app)
	if vk != nil {
		pg := app_page(app)
		if pg != nil {
			vk.label = "{{page.name}}"
			app_publish_builtins(app)
			visual := app_build_visual(app, vk)
			check(visual.label == pg.name, "variable label resolves", &pass, &fail)
			vk.action = config.action_set_var("flag", "true", "set")
			vk.state_source = "var"
			vk.state_var = "flag"
			vk.bg_on = "emerald"
			app_execute_action(app, vk)
			check(app_key_state(app, vk), "var state updates", &pass, &fail)
			app_redraw_var_keys(app)
			var_set_ok := vars.set(&app.var_registry, "envtest", "hello", .Custom) == .Changed
			check(var_set_ok, "env variable set", &pass, &fail)
			env_path := fmt.tprintf("%s/env-test", selftest_dir)
			_ = os.remove(env_path)
			app_execute_ctx(app, config.action_command(fmt.tprintf("printf '%%s' \"$STARKAD_VAR_ENVTEST\" > %s", env_path)), "", 0)
			sdl2.Delay(80)
			env_data, env_err := os.read_entire_file_from_path(env_path, context.temp_allocator)
			check(env_err == nil && string(env_data) == "hello", "command receives STARKAD_VAR_*", &pass, &fail)
			_ = os.remove(env_path)
			vk.label = ""
			vk.action = config.empty_action()
			vk.state_source = "var"
			vk.state_var = "caps"
			check(app_has_state_actions(app), "caps variable state turns polling on", &pass, &fail)
			vk.state_var = "mic.muted"
			check(app_has_mute_actions(app), "mute variable state turns polling on", &pass, &fail)
			vk.state_source = ""
			vk.state_var = ""
			vk.bg_on = ""
		}
	}

	// Interface scale slider must rebuild textures between frames, never in
	// the middle of a draw where SDL commands still reference them.
	old_scale := app.scale_mult
	old_modal := app.modal
	app.modal = .Settings
	ui_draw(app)
	spw: f32 = min(980, f32(app.width) - 32)
	sph := min(f32(732), f32(app.height) - 32)
	spx := (f32(app.width) - spw) * 0.5
	spy := (f32(app.height) - sph) * 0.5
	app.mouse_x = int(spx + 238 + 400)
	app.mouse_y = int(spy + 206 + 5)
	app.mouse_down = true
	ui_draw(app)
	check(app.scale_mult == old_scale && app.scale_pending_active, "scale drag previews without rebuilding", &pass, &fail)
	app.mouse_down = false
	app_apply_pending_scale(app)
	check(app.scale_mult != old_scale, "interface scale slider applies on release", &pass, &fail)
	// Environment normalization: built-ins win collisions and long values are
	// not truncated by a fixed buffer.
	_ = vars.set(&app.var_registry, "MEDIA_TITLE", "custom-shadow", .Custom)
	app_publish_builtins(app)
	env := app_vars_env(app)
	media_env := ""
	for e in env { if strings.has_prefix(e, "STARKAD_VAR_MEDIA_TITLE=") { media_env = e; break } }
	check(strings.has_prefix(media_env, "STARKAD_VAR_MEDIA_TITLE=") && !strings.contains(media_env, "custom-shadow"), "builtin env wins collision", &pass, &fail)
	long_buf: [800]u8
	for i in 0 ..< len(long_buf) { long_buf[i] = 'x' }
	_ = vars.set(&app.var_registry, "long_value", string(long_buf[:]), .Custom)
	env2 := app_vars_env(app)
	long_env := ""
	for e in env2 { if strings.has_prefix(e, "STARKAD_VAR_LONG_VALUE=") { long_env = e; break } }
	check(len(long_env) > 700, "long env value is not truncated", &pass, &fail)

	pw2, ph2: c.int
	sdl2.GetWindowSizeInPixels(app.window, &pw2, &ph2)
	app_sync_view(app, int(pw2), int(ph2))
	ui_draw(app)
	sdl2.RenderPresent(app.renderer)
	check(true, "interface scale slider survives present", &pass, &fail)
	check(bool(sdl2.IsScreenSaverEnabled()), "SDL screensaver allowed", &pass, &fail)
	app.scale_mult = old_scale
	app.modal = old_modal
	app_sync_view(app, int(pw2), int(ph2))

	// Multi-action ownership: Add step must append to the displayed nested
	// action, not to the deck key or the trigger's outer action.
	multi_owner := config.action_multi()
	multi_owner.steps = make([]config.Action, 1)
	multi_owner.steps[0] = config.action_multi()
	app.multi_add_owner = &multi_owner.steps[0]
	app.trigger_step_mode = true
	app_add_step(app, "command")
	check(len(multi_owner.steps) == 1 && len(multi_owner.steps[0].steps) == 1, "nested multi owner Add step", &pass, &fail)
	app.trigger_step_mode = false
	app.multi_add_owner = nil

	app.modal = .Action_Palette
	app.trigger_step_mode = true
	app.multi_add_owner = &app.cfg.profiles[0].pages[0].keys[0].action
	app_close_palette(app)
	check(!app.step_mode && !app.key_step_mode && !app.trigger_action_mode && !app.trigger_step_mode && app.multi_add_owner == nil, "palette close resets add modes", &pass, &fail)

	check(safe_plugin_component("com.example.sdPlugin"), "plugin name accepts safe components", &pass, &fail)
	check(!safe_plugin_component("../escape.sdPlugin"), "plugin name rejects traversal", &pass, &fail)
	check(!safe_plugin_component("bad/name"), "plugin name rejects separators", &pass, &fail)

	// Keyboard navigation: Tab regions move selection and palette rows can be
	// activated without the mouse.
	app.modal = .None
	app.nav_region = .None
	app_select_only(app, 0)
	app_nav_cycle(app, false)
	check(app.nav_region == .Deck, "tab enters deck focus", &pass, &fail)
	app_nav_move(app, 1, 0)
	check(app.selected_key == 1, "arrow moves deck selection", &pass, &fail)
	app_nav_cycle(app, false)
	check(app.nav_region == .Pages, "tab moves to pages", &pass, &fail)
	app_nav_cycle(app, false)
	check(app.nav_region == .Profiles, "tab moves to profiles", &pass, &fail)
	app.recording = true
	app_select_only(app, 2)
	check(!app.recording, "selection cancels hotkey recording", &pass, &fail)
	app.modal = .Action_Palette
	app.nav_region = .Palette
	app.palette_tab = .Actions
	app.palette_scroll = 0
	app.palette_focus = 0
	ui_draw(app)
	app_activate_palette_focus(app)
	ui_draw(app)
	app_flush_palette_click(app)
	kb_key := app_selected_key(app)
	check(app.modal == .None && kb_key != nil && kb_key.action.kind == "command", "Enter activates palette row", &pass, &fail)
	if kb_key != nil { kb_key.action = config.empty_action() }
	app.modal = .Action_Palette
	app.nav_region = .Palette
	app.palette_tab = .Actions
	app.palette_scroll = 0
	app.palette_focus = 0
	ui_draw(app)
	app.palette_focus = app.palette_row_count - 1
	_, _, _, plugin_palette_h := app_palette_rect(app)
	app.palette_scroll = max(0, app.palette_content_h - (plugin_palette_h - 166 - 16))
	ui_draw(app)
	app_activate_palette_focus(app)
	ui_draw(app)
	app_flush_palette_click(app)
	plugin_key := app_selected_key(app)
	check(app.modal == .None && plugin_key != nil && plugin_key.action.kind == "plugin", "Enter activates a plugin palette row", &pass, &fail)
	if plugin_key != nil { plugin_key.action = config.empty_action() }
	app.nav_region = .None
	app.palette_scroll = 0

	// Bundle import is validated first, previewed, then applies a copy.
	clean_page := config.Page{id = "selftest-bundle", name = "Selftest bundle", keys = make([]config.Key, 2)}
	clean_page.keys[0] = config.empty_key(0)
	clean_page.keys[0].label = "One"
	clean_page.keys[0].action = config.action_command("true")
	clean_page.keys[1] = config.empty_key(1)
	if app_page(app) != nil {
		b := bundle.make_page(&clean_page)
		pdata, pok := bundle.encode(b)
		check(pok, "page bundle encodes", &pass, &fail)
		if pok {
			path := fmt.tprintf("%s/bundle.json", selftest_dir)
			check(os.write_entire_file_from_bytes(path, pdata) == nil, "page bundle fixture writes", &pass, &fail)
			app.bundle_path = strings.clone(path)
			check(!app_export_page(app), "export refuses an existing destination", &pass, &fail)
			app.bundle_path = strings.clone(config.config_path())
			check(!app_export_page(app), "export refuses the live config path", &pass, &fail)
			app.bundle_path = strings.clone(config.backup_path())
			check(!app_export_page(app), "export refuses the automatic backup path", &pass, &fail)
			new_path := fmt.tprintf("%s/export-new.json", selftest_dir)
			app.bundle_path = strings.clone(new_path)
			check(app_export_page(app) && os.exists(new_path), "export writes to a new path", &pass, &fail)
			_ = os.remove(new_path)
			tmp_fifo := fmt.tprintf("%s/export.fifo", selftest_dir)
			cfifo := strings.clone_to_cstring(tmp_fifo)
			_ = posix.mkfifo(cfifo, posix.mode_t{.IRUSR, .IWUSR})
			delete(cfifo)
			app.bundle_path = strings.clone(tmp_fifo)
			fifo_start := time.tick_now()
			check(!app_export_page(app), "export refuses a FIFO destination", &pass, &fail)
			check(time.tick_since(fifo_start) < 500 * time.Millisecond, "FIFO destination does not block export", &pass, &fail)
			app.bundle_path = strings.clone(fmt.tprintf("%s/export.json", tmp_fifo))
			fifo_parent_start := time.tick_now()
			check(!app_export_page(app), "export refuses a FIFO parent", &pass, &fail)
			check(time.tick_since(fifo_parent_start) < 500 * time.Millisecond, "FIFO parent does not block export", &pass, &fail)
			_ = os.remove(tmp_fifo)
			app.bundle_path = strings.clone(path)
			pages_before := len(app_profile(app).pages)
			check(app_begin_import_bundle(app) && app.bundle_preview_kind == "page", "page bundle preview", &pass, &fail)
			check(app.bundle_preview_commands > 0, "bundle preview counts commands", &pass, &fail)
			app_cancel_bundle_preview(app)
			check(len(app_profile(app).pages) == pages_before, "cancel leaves config unchanged", &pass, &fail)
			check(app_begin_import_bundle(app) && app_apply_bundle_preview(app) && len(app_profile(app).pages) == pages_before + 1, "page bundle applies", &pass, &fail)
			first_name := app_profile(app).pages[len(app_profile(app).pages) - 1].name
			check(app_begin_import_bundle(app) && app_apply_bundle_preview(app), "repeat page import", &pass, &fail)
			second_name := app_profile(app).pages[len(app_profile(app).pages) - 1].name
			check(first_name != second_name, "repeated page import gets a unique name", &pass, &fail)
			delete(pdata)
		}
	}
	if profile_check := app_profile(app); profile_check != nil {
		clean_prof := config.Profile{name = "Selftest profile", pages = []config.Page{clean_page}}
		pb := bundle.make_profile(&clean_prof)
		defer bundle.destroy_profile(&pb)
		pdata, pok := bundle.encode_profile(pb)
		check(pok, "profile bundle encodes", &pass, &fail)
		if pok {
			path := fmt.tprintf("%s/profile.json", selftest_dir)
			check(os.write_entire_file_from_bytes(path, pdata) == nil, "profile bundle fixture writes", &pass, &fail)
			app.bundle_path = strings.clone(path)
			profiles_before := len(app.cfg.profiles)
			check(app_begin_import_bundle(app) && app.bundle_preview_kind == "profile", "profile bundle preview", &pass, &fail)
			check(app_apply_bundle_preview(app) && len(app.cfg.profiles) == profiles_before + 1, "profile bundle applies", &pass, &fail)
			first_prof := app.cfg.profiles[len(app.cfg.profiles) - 1].name
			check(app_begin_import_bundle(app) && app_apply_bundle_preview(app), "repeat profile import", &pass, &fail)
			second_prof := app.cfg.profiles[len(app.cfg.profiles) - 1].name
			check(first_prof != second_prof, "repeated profile import gets a unique name", &pass, &fail)
			delete(pdata)
		}
	}
	app.autostart_override = selftest_dir
	if app_autostart_apply(app, true) {
		data, derr := os.read_entire_file_from_path(app_autostart_path(app), context.temp_allocator)
		check(derr == nil && strings.contains(string(data), "Exec=\""), "autostart uses an absolute quoted executable", &pass, &fail)
		_ = app_autostart_apply(app, false)
	}
	app.autostart_override = ""

	// The native picker is a separate process. Exercise its pipe/trim path
	// against a fake zenity so this stays hardware- and desktop-independent.
	fakebin := fmt.tprintf("%s/fakebin", selftest_dir)
	_ = os.make_directory_all(fakebin)
	fake_zenity := fmt.tprintf("%s/zenity", fakebin)
	fake_body := "#!/bin/sh\nprintf '%s\\n' '/tmp/starkad-picked-key.png'\n"
	if os.write_entire_file(fake_zenity, transmute([]u8)fake_body) == nil {
		_ = os.change_mode(fake_zenity, os.perm_number(0o755))
		old_path := strings.clone(os.get_env_alloc("PATH", context.temp_allocator))
		defer delete(old_path)
		_ = os.set_env("PATH", fmt.tprintf("%s:%s", fakebin, old_path))
		picked, picked_ok := app_pick_file("", .File, "Selftest picker")
		check(picked_ok && picked == "/tmp/starkad-picked-key.png", "file picker reads native output", &pass, &fail)
		if len(picked) > 0 { delete(picked) }
		app.bundle_path = ""
		app_start_file_picker(app, .Bundle, .Bundle, "Selftest async picker", "")
		for _ in 0 ..< 100 {
			app_poll_file_picker(app)
			if !app.file_picker.running { break }
			time.sleep(10 * time.Millisecond)
		}
		check(!app.file_picker.running && app.bundle_path == "/tmp/starkad-picked-key.png", "async file picker completes", &pass, &fail)
		_ = os.set_env("PATH", old_path)
	}

	report := doctor_build(Doctor_Context{
		config_ok = app.config_read_ok,
		config_path = config.config_path(),
		plugin_dir = app.plugin_dir,
		plugin_count = app.plugins != nil ? len(app.plugins.plugins) : 0,
		device = app.device_present,
		diagnostic = true,
	}, false)
	report_text := doctor_report_text(&report)
	check(len(report.checks) >= 8 && report.passed + report.warned + report.failed + report.informed == len(report.checks), "doctor report has checks and counts", &pass, &fail)
	check(strings.contains(report_text, "Starkad setup check"), "doctor report renders text", &pass, &fail)
	delete(report_text)
	doctor_destroy(&report)
	app.modal = .Settings
	app_doctor_open(app)
	check(app.modal == .Doctor && len(app.doctor_report.checks) > 0, "doctor opens from settings", &pass, &fail)
	app_doctor_close(app)
	check(app.modal == .Settings && len(app.doctor_report.checks) == 0, "doctor returns to settings and frees report", &pass, &fail)
	app.modal = .None
	app_doctor_open(app)
	app_doctor_close(app)
	check(app.modal == .None, "doctor closes to none without settings", &pass, &fail)

	check(!actions.run_hotkey("ctrl+") && len(actions.input_last_error()) > 0, "invalid hotkey reports backend error", &pass, &fail)
	check(!actions.run_text("") && len(actions.input_last_error()) > 0, "empty text reports backend error", &pass, &fail)
	app.modal = .Settings
	app_input_test_open(app)
	check(app.modal == .Input_Test && app.focus == .Input_Test, "input test opens with focused field", &pass, &fail)
	app_input_test_close(app)
	check(app.modal == .Settings && app.focus == .None, "input test returns to settings", &pass, &fail)

	if len(app.device_last_event) > 0 { delete(app.device_last_event) }
	app.device_last_event = strings.clone("Connected")
	app.device_event_count = 1
	app.device_was_disconnected = false
	app_device_note_disconnected(app)
	check(app.device_last_event == "Disconnected" && app.device_was_disconnected, "device disconnect records lifecycle", &pass, &fail)
	app_device_note_connected(app)
	check(app.device_last_event == "Reconnected" && !app.device_was_disconnected, "device reconnect records lifecycle", &pass, &fail)
	app_try_device(app)
	check(!app.device_present, "no-device blocks manual reconnect", &pass, &fail)

	_, _, _, img_ok := app_get_image(app, "assets/starkad-tray.png")
	check(img_ok && len(app.image_cache) > 0, "image cache stores decoded art", &pass, &fail)
	app_clear_image_cache(app)
	check(len(app.image_cache) == 0 && app.image_cache_bytes == 0, "image cache clears", &pass, &fail)
	cache_path := strings.clone("assets/starkad-tray.png")
	_, _, _, cache_ok := app_get_image(app, cache_path)
	delete(cache_path)
	cache_path2 := strings.clone("assets/starkad-tray.png")
	_, _, _, cache_ok2 := app_get_image(app, cache_path2)
	check(cache_ok && cache_ok2 && len(app.image_cache) == 1, "image cache owns lookup keys", &pass, &fail)
	delete(cache_path2)
	app_clear_image_cache(app)
	app.image_cache[strings.clone("evict-old")] = Image_Data{px = make([]u8, 16 * 16 * 4), w = 16, h = 16, last_used = 0}
	app.image_cache_bytes = IMAGE_CACHE_MAX_BYTES
	_, _, _, evict_ok := app_get_image(app, "assets/starkad-tray.png")
	_, old_still_there := app.image_cache["evict-old"]
	check(evict_ok && !old_still_there && len(app.image_cache) >= 1, "image cache evicts the oldest entry", &pass, &fail)
	app_clear_image_cache(app)

	mk2, mk2_ok := device.find_model(0x0080)
	check(mk2_ok && device.model_support(mk2) == .Validated, "MK.2 is the validated model", &pass, &fail)
	plus, plus_ok := device.find_model(0x0084)
	check(plus_ok && device.model_support(plus) == .Experimental && plus.dials == 4 && plus.touch_keys == 0, "Plus is experimental with decoded dials", &pass, &fail)
	neo, neo_ok := device.find_model(0x009a)
	check(neo_ok && neo.touch_keys == 2, "Neo touch keys are represented", &pass, &fail)

	app.cfg.triggers = make([]config.Trigger, 1)
	app.trigger_cooldown_until[0] = 0
	app.cfg.triggers[0] = config.Trigger{id = "t-hold", name = "Hold", enabled = true, event = "key_hold", key_index = 0, interval_ms = 250, actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("hold_fired", "yes", "set")
	app.key_down[0] = true
	app.key_down_at[0] = app_now() - 0.3
	app.key_hold_fired[0] = false
	app_run_key_hold_triggers(app)
	_, hold_ok := vars.get(&app.var_registry, "hold_fired")
	check(hold_ok, "key hold trigger fires", &pass, &fail)
	app.cfg.triggers = make([]config.Trigger, 2)
	app.cfg.triggers[0] = config.Trigger{id = "t-a", name = "A", enabled = true, event = "key_hold", key_index = 0, interval_ms = 250, actions = make([]config.Action, 1)}
	app.cfg.triggers[1] = config.Trigger{id = "t-b", name = "B", enabled = true, event = "key_hold", key_index = 0, interval_ms = 300, actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("hold_a", "yes", "set")
	app.cfg.triggers[1].actions[0] = config.action_set_var("hold_b", "yes", "set")
	app.key_down[0] = true
	app.key_down_at[0] = app_now() - 0.4
	app.key_hold_fired[0] = false
	app.trigger_hold_fired[0] = false
	app.trigger_hold_fired[1] = false
	app.trigger_cooldown_until[0] = 0
	app.trigger_cooldown_until[1] = 0
	app_run_key_hold_triggers(app)
	_, a_ok := vars.get(&app.var_registry, "hold_a")
	_, b_ok := vars.get(&app.var_registry, "hold_b")
	check(a_ok && b_ok, "each hold trigger fires independently", &pass, &fail)
	app.key_down[0] = false
	app.cfg.triggers[0] = config.Trigger{id = "t-repeat", name = "Repeat", enabled = true, event = "key_hold", key_index = 0, interval_ms = 250, repeat_ms = 100, actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("repeat_fired", "yes", "set")
	app.key_down[0] = true
	app.key_down_at[0] = app_now() - 0.3
	app.key_hold_fired[0] = false
	app.trigger_hold_fired[0] = false
	app.trigger_cooldown_until[0] = 0
	app.trigger_next[0] = 0
	app_run_key_hold_triggers(app)
	check(app.key_hold_fired[0] && app.trigger_next[0] > app_now() && app.trigger_cooldown_until[0] == app.trigger_next[0], "repeat hold schedules the next fire", &pass, &fail)
	_ = vars.set(&app.var_registry, "repeat_fired", "no", .Custom)
	app.trigger_next[0] = app_now() - 0.001
	app.trigger_cooldown_until[0] = 0
	app_run_key_hold_triggers(app)
	repeat_val, repeat_ok := vars.get(&app.var_registry, "repeat_fired")
	check(repeat_ok && repeat_val == "yes", "repeat hold fires again", &pass, &fail)
	app.key_down[0] = false
	app.cfg.triggers[0] = config.Trigger{id = "t-double", name = "Double", enabled = true, event = "key_double", key_index = 0, actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.action_set_var("double_fired", "yes", "set")
	app.trigger_cooldown_until[0] = 0
	app.key_last_up[0] = app_now() - 0.1
	app_note_key_event(app, 0, true)
	_, double_ok := vars.get(&app.var_registry, "double_fired")
	check(double_ok, "key double trigger fires", &pass, &fail)
	app_note_key_event(app, 0, false)

	cfgtest := config.Config{
		version = 1,
		profiles = make([]config.Profile, 1),
		triggers = make([]config.Trigger, 2),
	}
	cfgtest.profiles[0] = config.Profile{id = "p", name = "P", pages = make([]config.Page, 1)}
	cfgtest.profiles[0].pages[0] = config.Page{id = "main", name = "Main", keys = make([]config.Key, 15)}
	cfgtest.triggers[0] = config.Trigger{id = "i", name = "I", event = "interval", interval_ms = 300000, actions = make([]config.Action, 1)}
	cfgtest.triggers[1] = config.Trigger{id = "h", name = "H", event = "key_hold", interval_ms = 600, actions = make([]config.Action, 1)}
	cfgtest.triggers[0].actions[0] = config.action_none()
	cfgtest.triggers[1].actions[0] = config.action_none()
	config.normalize_config(&cfgtest)
	check(cfgtest.triggers[0].interval_ms == 300000 && cfgtest.triggers[1].interval_ms == 600, "trigger timings normalize by event", &pass, &fail)

	app.cfg.triggers = make([]config.Trigger, 1)
	app.cfg.triggers[0] = config.Trigger{id = "field-hold", name = "Hold", event = "key_hold", interval_ms = 600, actions = make([]config.Action, 1)}
	app.selected_trigger = 0
	app.focus = .Trigger_Interval
	app.trigger_next[0] = 999
	clear(&app.text_buf)
	append(&app.text_buf, '7', '0', '0')
	app_commit_field(app)
	check(app.cfg.triggers[0].interval_ms == 700 && app.trigger_next[0] == 0, "hold field stores milliseconds", &pass, &fail)

	// Second pass: the live owned-config paths, not the borrowed fixture above.
	app.cfg = config.clone_config(app.cfg)
	app.cfg.triggers = make([]config.Trigger, 1)
	app.cfg.triggers[0] = config.Trigger{id = strings.clone("owned-trigger"), name = strings.clone("Owned"), event = strings.clone("interval"), actions = make([]config.Action, 1)}
	app.cfg.triggers[0].actions[0] = config.clone_action(config.action_none())
	app.selected_trigger = 0
	app_set_owned_string(app, &app.cfg.triggers[0].event, "key_hold", true)
	app_delete_trigger(app, 0)
	check(len(app.cfg.triggers) == 0, "owned trigger event change and delete", &pass, &fail)
	owned := config.clone_key(config.empty_key(0))
	owned.label = strings.clone("owned")
	check(app_replace_key(app, 0, owned), "owned key replacement", &pass, &fail)
	config.destroy_key(&owned)
	if k := config.find_key(app_page(app), 0); k != nil { check(config.key_is_owned(k), "replacement key is owned", &pass, &fail) }

	app.modal = old_modal

	fmt.println("selftest:", pass, "passed,", fail, "failed")
	app.config_dirty = false
	return fail == 0
}

quit_signalled: bool

@(private)
shutdown_signal :: proc "c" (sig: posix.Signal) {
	quit_signalled = true
}

install_quit_signals :: proc() {
	act: posix.sigaction_t
	act.sa_handler = shutdown_signal
	act.sa_flags = {.RESTART}
	_ = posix.sigaction(.SIGINT, &act, nil)
	_ = posix.sigaction(.SIGTERM, &act, nil)
}

show_request_path :: proc() -> string {
	root := os.get_env_alloc("XDG_CACHE_HOME", context.allocator)
	if len(root) == 0 {
		home := os.get_env_alloc("HOME", context.allocator)
		if len(home) == 0 {
			return "/tmp/starkad-show.request"
		}
		return fmt.tprintf("%s/.cache/starkad/show.request", home)
	}
	return fmt.tprintf("%s/starkad/show.request", root)
}

quit_request_path :: proc() -> string {
	root := os.get_env_alloc("XDG_CACHE_HOME", context.allocator)
	if len(root) == 0 {
		home := os.get_env_alloc("HOME", context.allocator)
		if len(home) == 0 {
			return "/tmp/starkad-quit.request"
		}
		return fmt.tprintf("%s/.cache/starkad/quit.request", home)
	}
	return fmt.tprintf("%s/starkad/quit.request", root)
}

app_start_tray :: proc(app: ^App, root: string, show_file, quit_file: string) {
	script := fmt.tprintf("%s/scripts/starkad_tray.py", root)
	if !os.exists(script) {
		return
	}
	icon := fmt.tprintf("%s/assets/starkad-tray.png", root)
	process, err := os.process_start(os.Process_Desc{command = []string{
		"python3", script, "--icon", icon, "--show-file", show_file, "--quit-file", quit_file,
	}})
	if err != nil {
		fmt.eprintln("starkad: tray helper failed:", err)
		return
	}
	app.tray_process = process
	app.tray_started = true
}

APP_VERSION :: "0.2.0-beta2"

print_usage :: proc() {
	fmt.println("Starkad — Stream Deck controller")
	fmt.println("usage: starkad [options]")
	fmt.println()
	fmt.println("Editor options:")
	fmt.println("  --help                 show this help")
	fmt.println("  --version              print the version")
	fmt.println("  --no-device            run the editor without opening a deck")
	fmt.println("  --no-tray              do not start the tray helper")
	fmt.println("  --reset-config         back up and recreate config.json")
	fmt.println("  --doctor               print a setup/environment diagnostic and exit")
	fmt.println("  --backup-config PATH   copy config.json to PATH and exit")
	fmt.println("  --restore-config PATH  validate and restore config.json from PATH, then exit")
	fmt.println("  --check-update         ask GitHub for the latest release tag and exit")
	fmt.println("  --log-file PATH        mirror stdout/stderr to a log file")
	fmt.println("  --debug                enable debug behavior")
	fmt.println()
	fmt.println("Plugin install:")
	fmt.println("  --install-plugin PATH  install from a local directory, HTTPS git URL or .streamDeckPlugin/zip")
	fmt.println("  --plugin-dir PATH      internal: install target used by the editor")
	fmt.println()
	fmt.println("Screenshots and deterministic probes:")
	fmt.println("  --screenshot PATH      render one frame to PNG and exit")
	fmt.println("  --select N             select deck key N")
	fmt.println("  --page N               open page N")
	fmt.println("  --modal NAME           settings|plugins|plugin-browser|triggers|actions|presets|preview|palette|doctor|input-test")
	fmt.println("  --scale PERCENT        interface scale, 85..135")
	fmt.println("  --scroll N             initial scroll offset for the active modal")
	fmt.println("  --mouse X,Y            inject a pointer position")
	fmt.println("  --window WxH           screenshot window size, min 960x640")
	fmt.println("  --settings-tab NAME    general|device|screensaver|automation|data|system")
	fmt.println("  --selftest             run the hardware-free UI/action regression suite")
}

cli_value_error :: proc(option: string, value: string) {
	fmt.eprintf("starkad: invalid value for %s: %s\n", option, value)
	fmt.eprintln("run 'starkad --help' for usage")
	os.exit(2)
}

main :: proc() {
	_ = posix.sigignore(posix.Signal(posix.SIGPIPE))
	screenshot := ""
	select_key := -1
	page_arg := -1
	modal_arg := ""
	scale_arg := 0
	install_arg := ""
	plugin_dir_arg := ""
	window_w_arg, window_h_arg := 0, 0
	settings_tab_arg := ""
	scroll_arg := -1
	mouse_arg_x := -1
	mouse_arg_y := -1
	debug := false
	selftest := false
	no_tray := false
	no_device := false
	reset_config := false
	doctor := false
	log_path := ""
	backup_config_arg := ""
	restore_config_arg := ""
	check_update := false
	select_set, page_set, scroll_set, scale_set := false, false, false, false
	args := os.args
	for i := 1; i < len(args); i += 1 {
		needs_value := args[i] == "--screenshot" || args[i] == "--select" || args[i] == "--page" || args[i] == "--scale" || args[i] == "--scroll" || args[i] == "--mouse" || args[i] == "--modal" || args[i] == "--install-plugin" || args[i] == "--plugin-dir" || args[i] == "--log-file" || args[i] == "--window" || args[i] == "--settings-tab" || args[i] == "--backup-config" || args[i] == "--restore-config"
		if needs_value && i + 1 >= len(args) {
			fmt.eprintf("starkad: %s requires a value\n", args[i])
			os.exit(2)
		}
		if needs_value && len(args[i + 1]) == 0 {
			fmt.eprintf("starkad: %s requires a non-empty value\n", args[i])
			os.exit(2)
		}
		if args[i] == "--screenshot" && i + 1 < len(args) {
			screenshot = args[i + 1]
			i += 1
		} else if args[i] == "--select" && i + 1 < len(args) {
			if v, ok := strconv.parse_int(args[i + 1]); ok { select_key = v; select_set = true } else { cli_value_error("--select", args[i + 1]) }
			i += 1
		} else if args[i] == "--page" && i + 1 < len(args) {
			if v, ok := strconv.parse_int(args[i + 1]); ok { page_arg = v; page_set = true } else { cli_value_error("--page", args[i + 1]) }
			i += 1
		} else if args[i] == "--install-plugin" && i + 1 < len(args) {
			install_arg = args[i + 1]
			i += 1
		} else if args[i] == "--plugin-dir" && i + 1 < len(args) {
			plugin_dir_arg = args[i + 1]
			i += 1
		} else if args[i] == "--scale" && i + 1 < len(args) {
			if v, ok := strconv.parse_int(args[i + 1]); ok { scale_arg = v; scale_set = true } else { cli_value_error("--scale", args[i + 1]) }
			i += 1
		} else if args[i] == "--scroll" && i + 1 < len(args) {
			if v, ok := strconv.parse_int(args[i + 1]); ok { scroll_arg = v; scroll_set = true } else { cli_value_error("--scroll", args[i + 1]) }
			i += 1
		} else if args[i] == "--mouse" && i + 1 < len(args) {
			parts := strings.split(args[i + 1], ",")
			if len(parts) != 2 { cli_value_error("--mouse", args[i + 1]) }
			x, xok := strconv.parse_int(parts[0])
			y, yok := strconv.parse_int(strings.trim_prefix(parts[1], " "))
			if !xok || !yok { cli_value_error("--mouse", args[i + 1]) }
			mouse_arg_x = x
			mouse_arg_y = y
			i += 1
		} else if args[i] == "--modal" && i + 1 < len(args) {
			modal_arg = args[i + 1]
			i += 1
		} else if args[i] == "--debug" {
			debug = true
		} else if args[i] == "--selftest" {
			selftest = true
		} else if args[i] == "--no-device" {
			no_device = true
		} else if args[i] == "--no-tray" {
			no_tray = true
		} else if args[i] == "--reset-config" {
			reset_config = true
		} else if args[i] == "--doctor" {
			doctor = true
		} else if args[i] == "--check-update" {
			check_update = true
		} else if args[i] == "--backup-config" && i + 1 < len(args) {
			backup_config_arg = args[i + 1]
			i += 1
		} else if args[i] == "--restore-config" && i + 1 < len(args) {
			restore_config_arg = args[i + 1]
			i += 1
		} else if args[i] == "--log-file" && i + 1 < len(args) {
			log_path = args[i + 1]
			i += 1
		} else if args[i] == "--settings-tab" && i + 1 < len(args) {
			settings_tab_arg = args[i + 1]
			i += 1
		} else if args[i] == "--window" && i + 1 < len(args) {
			parts := strings.split(args[i + 1], "x")
			if len(parts) != 2 { cli_value_error("--window", args[i + 1]) }
			w, wok := strconv.parse_int(parts[0])
			h, hok := strconv.parse_int(parts[1])
			if !wok || !hok || w < 960 || h < 640 { cli_value_error("--window", args[i + 1]) }
			window_w_arg, window_h_arg = w, h
			i += 1
		} else if args[i] == "--help" || args[i] == "-h" {
			print_usage()
			return
		} else if args[i] == "--version" || args[i] == "-v" {
			fmt.println(APP_VERSION)
			return
		} else {
			fmt.eprintf("starkad: unknown option %s\n", args[i])
			fmt.eprintln("run 'starkad --help' for usage")
			os.exit(2)
		}
	}
	if len(log_path) > 0 {
		parent := log_path[:max(0, strings.last_index(log_path, "/"))]
		if len(parent) > 0 { _ = os.make_directory_all(parent) }
		if info, serr := os.stat(log_path, context.temp_allocator); serr == nil && info.size > 1024 * 1024 {
			_ = os.rename(log_path, fmt.tprintf("%s.1", log_path))
		}
		if f, err := os.open(log_path, {.Write, .Create, .Append}, os.perm_number(0o600)); err == nil {
			_ = os.change_mode(log_path, os.perm_number(0o600))
			fd := posix.FD(os.fd(f))
			_ = posix.dup2(fd, posix.STDOUT_FILENO)
			_ = posix.dup2(fd, posix.STDERR_FILENO)
			_ = os.close(f)
		} else {
			fmt.eprintln("starkad: could not open log file:", log_path)
			os.exit(2)
		}
	}
	if reset_config {
		if !app_single_instance() {
			if msg := app_instance_lock_error(); len(msg) > 0 {
				fmt.eprintln("starkad:", msg)
				os.exit(2)
			}
			fmt.eprintln("starkad: close the running editor before resetting its config")
			os.exit(1)
		}
		if !config.reset_config() { os.exit(1) }
		return
	}
	if len(backup_config_arg) > 0 {
		if !config.backup_config(backup_config_arg) { os.exit(1) }
		fmt.println("starkad: config backed up to", backup_config_arg)
		return
	}
	if len(restore_config_arg) > 0 {
		if !app_single_instance() {
			if msg := app_instance_lock_error(); len(msg) > 0 {
				fmt.eprintln("starkad:", msg)
				os.exit(2)
			}
			fmt.eprintln("starkad: close the running editor before restoring its config")
			os.exit(1)
		}
		if !config.restore_config(restore_config_arg) {
			fmt.eprintln("starkad: could not restore config from", restore_config_arg)
			os.exit(1)
		}
		fmt.println("starkad: config restored; restart the editor")
		return
	}
	if check_update {
		if !tool_exists("curl") {
			fmt.println("Check updates: install curl, or open https://github.com/syzygyhack/starkad/releases")
			return
		}
		best := ""
		fetched := false
		incomplete := false
		for page in 1 ..= 5 {
			url := fmt.tprintf("https://api.github.com/repos/syzygyhack/starkad/releases?per_page=100&page=%d", page)
			data := actions.run_capture([]string{"curl", "-fsSL", "--max-time", "6", url}, 8.0)
			if len(data) == 0 {
				if page > 1 { incomplete = true }
				break
			}
			fetched = true
			releases: []Release_Info
			if json.unmarshal(transmute([]u8)data, &releases) != nil {
				delete(data)
				fmt.println("Check updates: unexpected release metadata")
				return
			}
			for release in releases {
				if release.draft || len(release.tag_name) == 0 { continue }
				if _, valid := parse_version(release.tag_name); !valid { continue }
				if len(best) == 0 || version_newer(release.tag_name, best) { best = release.tag_name }
			}
			count := len(releases)
			delete(data)
			if count < 100 { break }
			if page == 5 { incomplete = true }
		}
		if incomplete {
			fmt.println("Check updates: release list incomplete; try again later")
			return
		}
		if !fetched {
			fmt.println("Check updates: no release metadata available")
			return
		}
		if len(best) == 0 {
			fmt.println("Check updates: no published release available")
			return
		}
		current := strings.trim_prefix(APP_VERSION, "v")
		fmt.println("Starkad", APP_VERSION, "· latest published", best)
		if version_newer(best, current) {
			fmt.println("Update available: restart after installing", best)
		} else {
			fmt.println("Up to date")
		}
		return
	}
	if doctor {
		config_path := config.config_path()
		state, cfg_err, cfg := doctor_probe_config(config_path)
		root := find_root()
		defer delete(root)
		plugin_dir := cfg.settings.plugin_dir
		defer if len(cfg.settings.plugin_dir) == 0 && len(plugin_dir) > 0 { delete(plugin_dir) }
		if len(plugin_dir) == 0 { plugin_dir = app_user_plugin_dir(root) }
		rep := doctor_build(Doctor_Context{
			config_ok = state == .Ok,
			config_missing = state == .Missing,
			config_error = cfg_err,
			config_path = config_path,
			plugin_dir = plugin_dir,
			plugin_count = -1,
		}, true)
		text := doctor_report_text(&rep)
		fmt.print(text)
		delete(text)
		doctor_destroy(&rep)
		return
	}
	if select_set && select_key < 0 { cli_value_error("--select", fmt.tprintf("%d", select_key)) }
	if page_set && page_arg < 0 { cli_value_error("--page", fmt.tprintf("%d", page_arg)) }
	if scroll_set && scroll_arg < 0 { cli_value_error("--scroll", fmt.tprintf("%d", scroll_arg)) }
	if scale_set && (scale_arg < 85 || scale_arg > 135) { cli_value_error("--scale", fmt.tprintf("%d", scale_arg)) }
	if len(modal_arg) > 0 {
		valid_modal := modal_arg == "settings" || modal_arg == "plugins" || modal_arg == "plugin-browser" || modal_arg == "triggers" || modal_arg == "actions" || modal_arg == "presets" || modal_arg == "preview" || modal_arg == "palette" || modal_arg == "doctor" || modal_arg == "input-test"
		if !valid_modal { cli_value_error("--modal", modal_arg) }
	}
	root := find_root()
	defer delete(root)
	session := os.get_env_alloc("XDG_SESSION_TYPE", context.temp_allocator)
	if len(session) == 0 { session = "unknown" }
	fmt.println("starkad", APP_VERSION, "root:", root, "session:", session)
	if len(install_arg) > 0 {
		// Install without taking the instance lock or opening the deck, so a
		// running editor does not block plugin installation.
		tmp: App
		tmp.root = root
		if len(plugin_dir_arg) > 0 {
			tmp.plugin_dir = strings.clone(plugin_dir_arg)
		} else {
			cfg, _ := config.load_config()
			tmp.cfg = cfg
			tmp.plugin_dir = len(cfg.settings.plugin_dir) > 0 ? strings.clone(cfg.settings.plugin_dir) : strings.clone(app_user_plugin_dir(root))
		}
		ok, msg := app_install_plugin(&tmp, install_arg)
		fmt.println(msg)
		if !ok {
			if len(screenshot) == 0 && !selftest { os.exit(1) }
		}
		if len(screenshot) == 0 && !selftest { return }
	}
	if len(screenshot) == 0 && !selftest && !app_single_instance() {
		if msg := app_instance_lock_error(); len(msg) > 0 {
			fmt.eprintln("starkad:", msg)
			os.exit(2)
		}
		_ = os.write_entire_file_from_string(show_request_path(), "show")
		fmt.println("starkad: already running — asked it to show its window")
		return
	}
	// Keep SDL from turning Ctrl+C/SIGTERM into a window-close event; we want
	// signals to quit the process, while the window close button hides it.
	_ = sdl2.SetHint("SDL_NO_SIGNAL_HANDLERS", "1")
	// SDL disables the desktop screensaver by default and resets the X11 idle
	// counter every ~30s. Our screensaver follows desktop idle, so it must not
	// inhibit the very counter it reads.
	_ = sdl2.SetHint("SDL_VIDEO_ALLOW_SCREENSAVER", "1")
	if selftest {
		// The regression check only needs the draw/event path; a headless
		// software renderer keeps it deterministic on machines whose X server
		// has no usable GLX visual.
		_ = sdl2.SetHint("SDL_VIDEODRIVER", "dummy")
		_ = sdl2.SetHint("SDL_RENDER_DRIVER", "software")
	}
	app: App
	if !app_init(&app, root, screenshot, selftest || no_device || len(screenshot) > 0, selftest || len(screenshot) > 0, window_w_arg, window_h_arg) {
		os.exit(1)
	}
	if len(log_path) > 0 { app.log_path = strings.clone(log_path) }
	shutdown_done := false
	defer { if !shutdown_done { app_shutdown(&app) } }
	install_quit_signals()
	if !selftest && len(screenshot) == 0 && !no_tray {
		app_start_tray(&app, root, show_request_path(), quit_request_path())
	}
	app.debug = debug
	if scale_arg > 0 {
		app.scale_mult = clamp(f32(scale_arg) / 100.0, 0.85, 1.35)
		pw, ph: c.int
		sdl2.GetWindowSizeInPixels(app.window, &pw, &ph)
		app_sync_view(&app, int(pw), int(ph))
	}

	if selftest {
		app.config_read_ok = false
		ok := ui_selftest(&app)
		if !ok {
			os.exit(1)
		}
		return
	}

	if page_set {
		if app_profile(&app) == nil || page_arg >= len(app_profile(&app).pages) {
			fmt.eprintln("starkad: --page is outside the available pages")
			app_shutdown(&app)
			shutdown_done = true
			os.exit(2)
		}
		app_change_page_index(&app, page_arg)
	}
	if select_set {
		if app_page(&app) == nil || select_key >= len(app_page(&app).keys) {
			fmt.eprintln("starkad: --select is outside the available keys")
			app_shutdown(&app)
			shutdown_done = true
			os.exit(2)
		}
		app_select_only(&app, select_key)
	}
	if modal_arg == "palette" {
		app.modal = .Action_Palette
		app.palette_scroll = scroll_arg > 0 ? f32(scroll_arg) : 0
		app.focus = .Search
		clear(&app.text_buf)
		sdl2.StartTextInput()
	} else if modal_arg == "settings" {
		app.modal = .Settings
		if scroll_arg > 0 { app.settings_scroll = f32(scroll_arg) }
		switch settings_tab_arg {
		case "", "general": app.settings_tab = .General
		case "device": app.settings_tab = .Device
		case "screensaver": app.settings_tab = .Screensaver
		case "automation": app.settings_tab = .Automation
		case "data": app.settings_tab = .Data
		case "system": app.settings_tab = .System
		case: cli_value_error("--settings-tab", settings_tab_arg)
		}
	} else if modal_arg == "preview" {
		app.modal = .Settings
		app_preview_open(&app)
	} else if modal_arg == "doctor" {
		app_doctor_open(&app)
		if scroll_arg > 0 { app.doctor_scroll = f32(scroll_arg) }
	} else if modal_arg == "input-test" {
		app_input_test_open(&app)
	} else if modal_arg == "plugins" {
		app.modal = .Plugins
	} else if modal_arg == "plugin-browser" {
		app.modal = .Plugin_Browser
	} else if modal_arg == "triggers" {
		app.modal = .Triggers
		app.selected_trigger = len(app.cfg.triggers) > 0 ? 0 : -1
	} else if modal_arg == "presets" {
		app.modal = .Action_Palette
		app.palette_tab = .Presets
	} else if modal_arg == "actions" {
		app.modal = .Action_Palette
		app.palette_tab = .Actions
	}

	if len(screenshot) > 0 {
		if mouse_arg_x >= 0 && mouse_arg_y >= 0 {
			app.mouse_x = mouse_arg_x
			app.mouse_y = mouse_arg_y
		}
		pw, ph: c.int
		sdl2.GetWindowSizeInPixels(app.window, &pw, &ph)
		app_sync_view(&app, int(pw), int(ph))
		ui_draw(&app)
		if take_screenshot(app.renderer, int(pw), int(ph), screenshot) {
			fmt.println("screenshot written:", screenshot)
		} else {
			fmt.eprintln("starkad: could not write screenshot:", screenshot)
			app_shutdown(&app)
			shutdown_done = true
			os.exit(1)
		}
		sdl2.RenderPresent(app.renderer)
		flush_textures(&app.cache)
		return
	}

	for app.running {
		if quit_signalled {
			app.running = false
			break
		}
		event: sdl2.Event
		for sdl2.PollEvent(&event) {
			#partial switch event.type {
			case .QUIT:
				// Closing the window must not stop the deck: hide instead and
				// keep processing hardware events. Quit from Settings (or Ctrl+Q).
				sdl2.HideWindow(app.window)
				app.hidden = true
			case .WINDOWEVENT:
				pw, ph: c.int
				sdl2.GetWindowSizeInPixels(app.window, &pw, &ph)
				app_sync_view(&app, int(pw), int(ph))
				app.window_dirty = true
			case .MOUSEMOTION:
				app.last_input = app_now()
				if app.screensaver {
					app_screen_wake(&app)
				}
				app.mouse_x = int(f32(event.motion.x) * app.pixel_ratio / app.scale + 0.5)
				app.mouse_y = int(f32(event.motion.y) * app.pixel_ratio / app.scale + 0.5)
				if app.marquee_pending {
					dx := abs(f32(app.mouse_x) - app.marquee_x0)
					dy := abs(f32(app.mouse_y) - app.marquee_y0)
					if dx > 5 || dy > 5 {
						app.marquee = true
						app.marquee_pending = false
					}
				}
				if app.marquee {
					app.marquee_x1 = f32(app.mouse_x)
					app.marquee_y1 = f32(app.mouse_y)
				} else if app.mouse_down && app.drag_from >= 0 && !app.dragging {
					app.dragging = true
				}
			case .MOUSEBUTTONDOWN:
				app.last_input = app_now()
				app.recording = false
				app.nav_region = .None
				if app.screensaver {
					app_screen_wake(&app)
					continue
				}
				if app.focus != .None && app.modal != .Input_Test {
					// Commit any in-flight edit before the click changes selection.
					app_commit_field(&app)
					sdl2.StopTextInput()
				}
				app.mouse_x = int(f32(event.button.x) * app.pixel_ratio / app.scale + 0.5)
				app.mouse_y = int(f32(event.button.y) * app.pixel_ratio / app.scale + 0.5)
				if event.button.button == 1 {
					if app.modal == .Action_Palette {
						ppx, ppy, ppw, pph := app_palette_rect(&app)
						if !(f32(app.mouse_x) >= ppx && f32(app.mouse_x) <= ppx + ppw && f32(app.mouse_y) >= ppy && f32(app.mouse_y) <= ppy + pph) {
							if hit := app_key_at(&app, f32(app.mouse_x), f32(app.mouse_y)); hit >= 0 {
								app_select_only(&app, hit)
								app.selected_step = -1
								app.scroll_inspector = 0
							}
						}
					}
					if app.modal == .None { app_drag_reset(&app) }
					app.mouse_down = true
					app.mouse_clicked = true
					app.click_consumed = false
					app.dbl_click = event.button.clicks >= 2
					if app.modal == .None {
						mods := sdl2.GetModState()
						fw := app.deck_ks * f32(app.deck_cols) + app.deck_gap * f32(app.deck_cols - 1) + 56
						fh := app.deck_ks * f32(app.deck_rows) + app.deck_gap * f32(app.deck_rows - 1) + 56
						in_deck := f32(app.mouse_x) >= app.deck_fx && f32(app.mouse_x) <= app.deck_fx + fw && f32(app.mouse_y) >= app.deck_fy && f32(app.mouse_y) <= app.deck_fy + fh
						if (.LSHIFT in mods || .RSHIFT in mods) && in_deck {
							app.marquee = false
							app.marquee_pending = true
							app.marquee_add = .LCTRL in mods || .RCTRL in mods
							app.marquee_x0 = f32(app.mouse_x)
							app.marquee_y0 = f32(app.mouse_y)
							app.marquee_x1 = app.marquee_x0
							app.marquee_y1 = app.marquee_y0
							app.drag_from = -1
						} else {
							hit := app_key_at(&app, f32(app.mouse_x), f32(app.mouse_y))
							if hit >= 0 {
								app.drag_from = hit
								app.dragging = false
							}
						}
					}
				}
			case .MOUSEWHEEL:
				app.last_input = app_now()
				if app.screensaver {
					app_screen_wake(&app)
					continue
				}
				app_scroll(&app, f32(event.wheel.y))
			case .MOUSEBUTTONUP:
				app.last_input = app_now()
				app.mouse_x = int(f32(event.button.x) * app.pixel_ratio / app.scale + 0.5)
				app.mouse_y = int(f32(event.button.y) * app.pixel_ratio / app.scale + 0.5)
				if event.button.button == 1 {
					app.mouse_down = false
					app.mouse_released = true
					if app.marquee { app_marquee_finish(&app) }
					app.marquee_pending = false
					app_drag_release(&app)
				}
			case .KEYDOWN:
				app.last_input = app_now()
				if app.screensaver {
					app_screen_wake(&app)
					continue
				}
				if app.modal == .Input_Test && event.key.keysym.sym == .F12 &&
					(.LCTRL in event.key.keysym.mod || .RCTRL in event.key.keysym.mod) &&
					(.LALT in event.key.keysym.mod || .RALT in event.key.keysym.mod) &&
					(.LSHIFT in event.key.keysym.mod || .RSHIFT in event.key.keysym.mod) {
					app.input_test_hotkey_seen = true
					app_toast(&app, "Hotkey received by Starkad")
					continue
				}
				if app.recording {
					sym := event.key.keysym.sym
					if sym == .ESCAPE {
						app.recording = false
						app_toast(&app, "Hotkey recording cancelled")
						continue
					}
					if sym == .LCTRL || sym == .RCTRL || sym == .LSHIFT || sym == .RSHIFT || sym == .LALT || sym == .RALT || sym == .LGUI || sym == .RGUI {
						continue
					}
					combo := ""
					if .LCTRL in event.key.keysym.mod || .RCTRL in event.key.keysym.mod { combo = "ctrl+" }
					if .LSHIFT in event.key.keysym.mod || .RSHIFT in event.key.keysym.mod { combo = strings.concatenate({combo, "shift+"}) }
					if .LALT in event.key.keysym.mod || .RALT in event.key.keysym.mod { combo = strings.concatenate({combo, "alt+"}) }
					if .LGUI in event.key.keysym.mod || .RGUI in event.key.keysym.mod { combo = strings.concatenate({combo, "super+"}) }
					name := strings.to_lower(string(sdl2.GetKeyName(sym)))
					if len(name) == 0 { name = "space" }
					combo = strings.concatenate({combo, name})
					target := app.edit_action_owner != nil ? app.edit_action_owner : app_edit_action_ptr(&app, app_selected_key(&app))
					if target != nil {
						app_set_owned_string(&app, &target.hotkey, combo, app_action_is_owned(&app, target))
						app_mark_dirty(&app)
						app_toast(&app, fmt.tprintf("Hotkey: %s", combo))
					}
					app.recording = false
					continue
				}
				ctrl := .LCTRL in event.key.keysym.mod || .RCTRL in event.key.keysym.mod
				if ctrl && event.key.keysym.sym == .S {
					app_commit_field(&app)
					app_save(&app)
					continue
				}
				if ctrl && event.key.keysym.sym == .Q {
					app_commit_field(&app)
					app.running = false
					continue
				}
				if ctrl && event.key.keysym.sym == .R {
					app_reload_plugins(&app)
					continue
				}
				if ctrl && event.key.keysym.sym == .Z && app.modal == .None && app.focus == .None {
					if !app.undo_valid && !app.undo_group_valid {
						app_toast(&app, "Nothing to undo")
					} else {
						_ = app_undo_preset(&app)
					}
					continue
				}
				if ctrl && event.key.keysym.sym == .Z {
					app_toast(&app, "Close the active editor to undo a key change")
					continue
				}
				if ctrl && event.key.keysym.sym == .C {
					if app.focus != .None {
						if cs := strings.clone_to_cstring(string(app.text_buf[:])); len(cs) > 0 {
							_ = sdl2.SetClipboardText(cs)
							delete(cs)
						}
						app_toast(&app, "Text copied")
					} else if app.modal == .None {
						app_copy_key(&app, false)
					}
					continue
				}
				if ctrl && event.key.keysym.sym == .X {
					if app.focus != .None {
						if cs := strings.clone_to_cstring(string(app.text_buf[:])); len(cs) > 0 {
							_ = sdl2.SetClipboardText(cs)
							delete(cs)
						}
						clear(&app.text_buf)
						app.text_cursor = 0
						app_toast(&app, "Text cut")
					} else if app.modal == .None {
						app_copy_key(&app, true)
					}
					continue
				}
				if ctrl && event.key.keysym.sym == .A && app.focus == .None && app.modal == .None {
					app_select_all(&app)
					continue
				}
				if ctrl && event.key.keysym.sym == .D && app.focus == .None && app.modal == .None {
					app_duplicate_key(&app)
					continue
				}
				if ctrl && event.key.keysym.sym == .V {
					if app.focus != .None {
						if clip := sdl2.GetClipboardText(); clip != nil {
							text := string(clip)
							text_insert(&app, transmute([]u8)text)
							sdl2.free(rawptr(clip))
						}
					} else if app.modal == .None {
						app_paste_key(&app)
					}
					continue
				}
				if ctrl && (event.key.keysym.sym == .EQUALS || event.key.keysym.sym == .KP_PLUS) {
					app_nudge_scale(&app, 0.05)
					continue
				}
				if ctrl && event.key.keysym.sym == .MINUS {
					app_nudge_scale(&app, -0.05)
					continue
				}
				if ctrl && event.key.keysym.sym == .NUM0 {
					app_nudge_scale(&app, 0.0)
					continue
				}
				shift := .LSHIFT in event.key.keysym.mod || .RSHIFT in event.key.keysym.mod
				if event.key.keysym.sym == .TAB && (app.focus == .None || app.modal == .Action_Palette) {
					if app.modal == .Action_Palette {
						app.palette_tab = app.palette_tab == .Actions ? .Presets : .Actions
						app.nav_region = .Palette
						app.palette_focus = 0
						app.palette_focus_kind = 0
						app_palette_clear_rows(&app)
						app.palette_focus_y = 0
						app.palette_scroll = 0
						app.focus = .None
						sdl2.StopTextInput()
						continue
					} else if app.modal == .None {
						app_nav_cycle(&app, shift)
						continue
					}
				}
				if app.modal == .Action_Palette && app.focus == .None && app.nav_region == .Palette {
					#partial switch event.key.keysym.sym {
					case .UP:
						app_palette_focus_move(&app, -1)
						continue
					case .DOWN:
						app_palette_focus_move(&app, 1)
						continue
					case .RETURN:
						app_activate_palette_focus(&app)
						continue
					case .ESCAPE:
						app_close_palette(&app)
						continue
					case:
					}
				}
				if app.modal == .Doctor && app.focus == .None {
					#partial switch event.key.keysym.sym {
					case .UP:
						app_scroll(&app, 1)
						continue
					case .DOWN:
						app_scroll(&app, -1)
						continue
					case:
					}
				}
				if app.modal == .None && app.focus == .None && app.nav_region != .None {
					#partial switch event.key.keysym.sym {
					case .UP:
						app_nav_move(&app, 0, -1)
						continue
					case .DOWN:
						app_nav_move(&app, 0, 1)
						continue
					case .LEFT:
						app_nav_move(&app, -1, 0)
						continue
					case .RIGHT:
						app_nav_move(&app, 1, 0)
						continue
					case .RETURN:
						app_nav_activate(&app)
						continue
					case .ESCAPE:
						app.nav_region = .None
						app_toast(&app, "Keyboard focus cleared")
						continue
					case:
					}
				}
				#partial switch event.key.keysym.sym {
				case .ESCAPE:
					if app.modal == .Triggers && app.focus != .None { app_commit_field(&app) }
					if app.modal == .Screensaver_Preview {
						app_preview_close(&app)
					} else if app.modal == .Action_Palette {
						app_close_palette(&app)
					} else if app.modal == .Bundle_Preview {
						app_cancel_bundle_preview(&app)
					} else if app.modal == .Doctor {
						app_doctor_close(&app)
					} else if app.modal == .Input_Test {
						app_input_test_close(&app)
					} else if app.modal == .Plugin_Browser {
						app.modal = .Plugins
					} else if app.modal == .Plugin_Info || app.modal == .Delete_Plugin {
						app.modal = .Plugins
						app.plugin_info_idx = -1
						app.pending_remove_plugin = -1
					} else if app.modal == .Triggers {
						app.modal = app.trigger_return_settings ? .Settings : .None
						app.trigger_return_settings = false
						app.focus = .None
						app.trigger_action_mode = false
						app.trigger_step_mode = false
						sdl2.StopTextInput()
					} else if app.modal != .None {
						app.modal = .None
						app.focus = .None
						app.step_mode = false
						app.key_step_mode = false
						app.trigger_action_mode = false
						app.trigger_step_mode = false
						app.icon_picker_step = false
						app.multi_add_owner = nil
						app_drag_reset(&app)
						sdl2.StopTextInput()
					} else if app.focus != .None {
						app.focus = .None
						sdl2.StopTextInput()
					} else {
						app_clear_selection(&app)
					}
				case .RETURN:
					if app.modal == .New_Page && app.focus == .New_Page {
						app_create_page(&app)
					} else {
						app_commit_field(&app)
					}
				case .BACKSPACE:
					if app.focus != .None {
						text_backspace(&app)
					}
				case .DELETE:
					if app.focus != .None {
						text_delete(&app)
					} else if app.modal == .None {
						app_delete_selected(&app)
					}
				case .LEFT:
					if app.focus != .None { app.text_cursor = utf8_prev(string(app.text_buf[:]), app.text_cursor) }
				case .RIGHT:
					if app.focus != .None { app.text_cursor = utf8_next(string(app.text_buf[:]), app.text_cursor) }
				case .HOME:
					if app.focus != .None { app.text_cursor = 0 }
				case .END:
					if app.focus != .None { app.text_cursor = len(app.text_buf) }
				case:
				}
			case .DROPFILE:
				if event.drop.file != nil {
					if app.modal != .None {
						app_toast(&app, "Close the editor before dropping an image")
						sdl2.free(rawptr(event.drop.file))
						continue
					}
					path := strings.clone(string(event.drop.file))
					hit := app_key_at(&app, f32(app.mouse_x), f32(app.mouse_y))
					if hit < 0 { hit = app.selected_key }
					page := app_page(&app)
					if hit >= 0 && page != nil {
						key := config.find_key(page, hit)
						if key != nil {
							app_save_key_undo(&app, hit)
							_ = app_set_key_image(&app, key, path)
							app_finish_key_undo(&app, hit)
							app_select_only(&app, hit)
							app_refresh(&app, true)
							delete(path)
						} else {
							delete(path)
						}
					} else {
						delete(path)
						app_toast(&app, "Drop an image onto a key")
					}
					sdl2.free(rawptr(event.drop.file))
				}
			case .TEXTINPUT:
				if app.modal == .Action_Palette { app.palette_focus_y = 0; app.palette_focus_kind = 0; app_palette_clear_rows(&app) }
				if app.focus != .None {
					bytes: [dynamic]u8
					for i in 0 ..< 32 {
						b := event.text.text[i]
						if b == 0 { break }
						append(&bytes, b)
					}
					text_insert(&app, bytes[:])
					delete(bytes)
				}
			case:
			}
		}
		if app_now() >= app.show_check_at {
			app.show_check_at = app_now() + 0.5
			quit_path := quit_request_path()
			if os.exists(quit_path) {
				_ = os.remove(quit_path)
				app.running = false
			}
			show_path := show_request_path()
			if os.exists(show_path) {
				_ = os.remove(show_path)
				sdl2.ShowWindow(app.window)
				sdl2.RaiseWindow(app.window)
				app.last_input = app_now()
				if app.screensaver { app_screen_wake(&app) }
				app.hidden = false
				app.window_dirty = true
			}
		}
		if app.hidden {
			app_update(&app)
			app_collect_garbage(&app)
			sdl2.Delay(40)
			free_all(context.temp_allocator)
			continue
		}
		pw, ph: c.int
		sdl2.GetWindowSizeInPixels(app.window, &pw, &ph)
		app_sync_view(&app, int(pw), int(ph))
		app_update(&app)
		ui_draw(&app)
		app_flush_palette_click(&app)
		sdl2.RenderPresent(app.renderer)
		flush_textures(&app.cache)
		app.mouse_clicked = false
		app.click_consumed = false
		app.dbl_click = false
		app.mouse_released = false
		app_collect_garbage(&app)
		sdl2.Delay(16)
		free_all(context.temp_allocator)
	}
}
