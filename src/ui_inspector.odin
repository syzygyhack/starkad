package main
import "core:os"
import "core:strconv"

import "core:fmt"
import "core:strings"
import "vendor:sdl2"
import "starkad:config"
import "starkad:plugins"
import "starkad:render"
import "starkad:vars"

// Four unlabelled previews: icon, icon+label, title, value. The shapes are
// deliberately textual-free so the control reads as a style selector rather
// than a second set of ambiguous names.
ui_style_picker :: proc(app: ^App, x, y, w: f32, current: render.Key_Style, icon: string) -> render.Key_Style {
	styles := []render.Key_Style{.Icon, .Icon_Label, .Title, .Value}
	tw := (w - 18) / 4
	result := current
	for style, i in styles {
		bx := x + f32(i) * (tw + 6)
		sel := style == current
		hover := ui_hover(app, bx, y, tw, 34)
		draw_panel(&app.cache, bx, y, tw, 34, 8, sel ? accent_fill(app, 0.18) : (hover ? PANEL_3 : PANEL_2), sel ? accent_fill(app, 0.10) : PANEL, sel ? app.accent : BORDER)
		ic := len(icon) > 0 ? icon : "dot"
		switch style {
		case .Icon:
			draw_icon(&app.cache, ic, bx + tw * 0.5 - 9, y + 8, 18, sel ? WHITE : TEXT_MUTED)
		case .Icon_Label:
			draw_icon(&app.cache, ic, bx + tw * 0.5 - 7, y + 6, 14, sel ? WHITE : TEXT_MUTED)
			draw_panel(&app.cache, bx + tw * 0.25, y + 26, tw * 0.5, 3, 1, sel ? WHITE : TEXT_DIM, sel ? WHITE : TEXT_DIM)
		case .Title:
			draw_panel(&app.cache, bx + tw * 0.2, y + 13, tw * 0.6, 5, 2, sel ? WHITE : TEXT_MUTED, sel ? WHITE : TEXT_MUTED)
			draw_panel(&app.cache, bx + tw * 0.3, y + 23, tw * 0.4, 3, 1, sel ? WHITE : TEXT_DIM, sel ? WHITE : TEXT_DIM)
		case .Value:
			draw_panel(&app.cache, bx + tw * 0.2, y + 9, tw * 0.6, 14, 3, sel ? WHITE : TEXT_MUTED, sel ? WHITE : TEXT_MUTED)
		}
		if ui_click(app, bx, y, tw, 34) { result = style }
	}
	names := []string{"Icon only", "Icon + label", "Title", "Value"}
	idx := 0
	for style, i in styles { if style == result { idx = i } }
	draw_text(&app.cache, names[idx], x, y + 48, 10, .Medium, TEXT_DIM, w)
	return result
}

ui_inspector_scrollbar :: proc(app: ^App, ix, iw: f32) {
	visible := f32(app.height) - 96
	if app.inspector_content_h <= visible && app.scroll_inspector <= 0 { return }
	track_x := ix + iw - 6
	track_y := f32(TOP_H + 8)
	track_h := f32(app.height - TOP_H - 16)
	draw_panel(&app.cache, track_x, track_y, 5, track_h, 2, BORDER_SOFT, BORDER_SOFT)
	thumb_h := max(40, track_h * clamp(visible / max(1, app.inspector_content_h), 0.05, 1.0))
	max_scroll := max(1, app.inspector_content_h - visible)
	t := clamp(app.scroll_inspector / max_scroll, 0.0, 1.0)
	thumb_y := track_y + t * (track_h - thumb_h)
	draw_panel(&app.cache, track_x, thumb_y, 5, thumb_h, 2, accent_tint(app, 190), accent_tint(app, 150))
}

ui_inspector_image :: proc(app: ^App, key: ^config.Key, x, y, w: f32) -> f32 {
	start := y
	yy := y
	ui_label(app, "KEY IMAGE", x, yy)
	yy += 8
	image_display := key.image
	if base := strings.last_index(image_display, "/"); base >= 0 { image_display = image_display[base + 1:] }
	ui_text_field(app, .Key_Image, x, yy, w, 32, key.image, "Path to a square PNG or JPG", image_display)
	yy += 40
	image_btn_w := (w - 8) * 0.5
	if ui_button(app, x, yy, image_btn_w, 32, "Browse", "folder") {
		app_start_file_picker(app, .Key_Image, .File, "Choose key image", key.image)
	}
	if ui_button(app, x + image_btn_w + 8, yy, image_btn_w, 32, "Remove", "trash") {
		_ = app_set_key_image(app, key, "")
	}
	yy += 38
	if len(key.image) > 0 {
		if app.image_failures[key.image] {
			draw_text(&app.cache, "Image could not be loaded; use a PNG or JPG.", x, yy + 8, 11, .Medium, AMBER, w)
		} else if !os.exists(key.image) {
			draw_text(&app.cache, "Image not found — check the path.", x, yy + 8, 11, .Medium, AMBER, w)
		} else {
			draw_text(&app.cache, "Image active · icon hidden; style sets label.", x, yy + 8, 11, .Medium, GREEN, w)
		}
	} else {
		draw_text(&app.cache, "Choose a square PNG/JPG. It overrides the icon and label.", x, yy + 8, 11, .Medium, TEXT_DIM, w)
	}
	yy += 24
	return yy - start
}

ui_inspector :: proc(app: ^App) {
	ix := f32(app.width) - ui_inspector_w(app.scale)
	iw := ui_inspector_w(app.scale)
	draw_panel(&app.cache, ix, TOP_H, iw, f32(app.height - TOP_H), 0, PANEL, BG_2, BORDER_SOFT)
	draw_line(app.renderer, ix, TOP_H, ix, f32(app.height), BORDER_SOFT)
	draw_clip(app.renderer, ix, TOP_H, iw, f32(app.height - TOP_H))
	app.clip_active = true
	app.clip_x = ix; app.clip_y = TOP_H; app.clip_w = iw; app.clip_h = f32(app.height - TOP_H)
	x := ix + 24
	w := iw - 48
	if app.inspector_content_h > 0 {
		app.scroll_inspector = clamp(app.scroll_inspector, 0, max(0, app.inspector_content_h - (f32(app.height) - 96)))
	}
	y := f32(96) - app.scroll_inspector
	ui_label(app, "INSPECTOR", x, y)
	y += 16
	key := app_selected_key(app)
	if key == nil {
		content := ui_inspector_page(app, x, y, w)
		app.inspector_content_h = content + 16
		app.scroll_inspector = clamp(app.scroll_inspector, 0, max(0, app.inspector_content_h - (f32(app.height) - 96)))
		draw_clip_reset(app.renderer)
		app.clip_active = false
		ui_inspector_scrollbar(app, ix, iw)
		return
	}
	draw_text(&app.cache, fmt.tprintf("KEY %02d", key.index + 1), x, y + 20, 18, .Bold, TEXT)
	act := app_key_action(app, key)
	badge := app_action_name(act)
	bw := render.measure_text(badge, 10, .SemiBold) + 20
	draw_panel(&app.cache, x + w - bw, y + 4, bw, 22, 11, accent_fill(app, 0.16), accent_fill(app, 0.10), accent_tint(app, 70))
	draw_text(&app.cache, badge, x + w - bw * 0.5, y + 18, 10, .SemiBold, app.accent, 0, .Center)
	y += 42

	// Action card
	draw_panel(&app.cache, x, y, w, 68, 10, PANEL_2, PANEL, BORDER)
	draw_panel(&app.cache, x + 10, y + 10, 48, 48, 9, accent_fill(app, 0.14), accent_fill(app, 0.08), accent_tint(app, 60))
	draw_icon(&app.cache, app_action_icon_state(app, act), x + 24, y + 24, 20, app.accent)
	draw_text(&app.cache, app_action_name(act), x + 70, y + 28, 13, .SemiBold, TEXT, w - 150)
	desc := app_action_desc(act)
	draw_text(&app.cache, desc, x + 70, y + 45, 11, .Medium, TEXT_MUTED, w - 150)
	if len(key.steps) > 0 {
		if ui_button(app, x + w - 86, y + 22, 76, 28, "Edit steps", "") {
			app.selected_key_step = 0
		}
	} else if ui_button(app, x + w - 76, y + 22, 66, 28, "Change", "") {
		app_open_palette(app, .Actions)
		app.focus = .Search
		clear(&app.text_buf)
		clear(&app.search_buf)
		sdl2.StartTextInput()
	}
	y += 88
	y += ui_inspector_image(app, key, x, y, w)

	ui_label(app, "LABEL", x, y)
	y += 8
	ui_text_field(app, .Label, x, y, w, 34, key.label, "Key label or {{variable}}")
	if vars.has_refs(key.label) {
		resolved := vars.interpolate(&app.var_registry, key.label)
		draw_text(&app.cache, fmt.tprintf("Shows: %s", resolved), x, y + 50, 11, .Medium, TEXT_DIM, w)
		y += 18
	}
	y += 54

	ui_label(app, "ICON", x, y)
	y += 10
	draw_panel(&app.cache, x, y, 40, 40, 8, accent_fill(app, 0.12), accent_fill(app, 0.06), accent_tint(app, 45))
	draw_icon(&app.cache, len(key.icon) > 0 ? key.icon : "dot", x + 10, y + 10, 20, app.accent)
	draw_text(&app.cache, len(key.icon) > 0 ? key.icon : "No icon", x + 50, y + 25, 12, .Medium, TEXT_MUTED, w - 160)
	if len(key.image) == 0 && ui_button(app, x + w - 112, y + 4, 112, 32, "Choose icon", "grid") {
		app.icon_picker_on = false
		app.icon_picker_step = false
		app.modal = .Icon_Picker
	} else if len(key.image) > 0 {
		draw_text(&app.cache, "Hidden by key image", x + w - 112, y + 24, 11, .Medium, TEXT_DIM, 112, .Right)
	}
	y += 60

	ui_label(app, len(key.steps) > 0 ? "KEY STYLE" : "STYLE", x, y)
	y += 8
	current_style := app_parse_style(key.style)
	new_style := ui_style_picker(app, x, y, w, current_style, key.icon)
	if new_style != current_style {
		app_set_owned_string(app, &key.style, app_style_name(new_style), config.key_is_owned(key))
		app_mark_dirty(app)
	}
	y += 64

	ui_label(app, "STATE (ON / OFF)", x, y)
	y += 14
	providers := []struct{id, label: string}{
		{"", "None"}, {"mic", "Mic"}, {"speaker", "Spk"}, {"caps", "Caps"}, {"media", "Play"}, {"command", "Cmd"}, {"var", "Var"},
	}
	per_row := 4
	state_bw := (w - f32(per_row - 1) * 6) / f32(per_row)
	for p, i in providers {
		col := i % per_row
		row := i / per_row
		bx := x + f32(col) * (state_bw + 6)
		by := y + f32(row) * 34
		if ui_button(app, bx, by, state_bw, 30, p.label, "", p.id == key.state_source) {
			app_set_owned_string(app, &key.state_source, p.id, config.key_is_owned(key))
			app_stop_state_commands(app)
			clear(&app.key_states)
			app.state_poll_at = 0
			app_mark_dirty(app)
		}
		if p.id == key.state_source {
			draw_panel(&app.cache, bx + 6, by + 6, 5, 5, 2, on_accent(app), on_accent(app))
		}
	}
	y += 72
	draw_text(&app.cache, "Mic / Spk = muted · Caps = active", x, y, 11, .Medium, TEXT_DIM, w)
	draw_text(&app.cache, "Cmd = exit 0 · Var = value / truthy", x, y + 14, 11, .Medium, TEXT_DIM, w)
	y += 38
	if key.state_source == "command" {
		ui_text_field(app, .State_Command, x, y, w, 30, key.state_command, "Shell command; exit 0 = on")
		y += 38
	}
	if key.state_source == "var" {
		ui_text_field(app, .State_Var, x, y, w, 30, key.state_var, "Variable name, e.g. my_flag")
		y += 38
		ui_text_field(app, .State_Value, x, y, w, 30, key.state_value, "Equal value; empty = truthy")
		y += 38
	}
	if len(key.state_source) > 0 {
		ui_label(app, "ON-STATE ICON", x, y)
		y += 14
		preview := len(key.icon_on) > 0 ? key.icon_on : "dot"
		draw_panel(&app.cache, x, y, 32, 32, 7, accent_fill(app, 0.12), accent_fill(app, 0.06), accent_tint(app, 45))
		draw_icon(&app.cache, preview, x + 8, y + 8, 16, app.accent)
		draw_text(&app.cache, len(key.icon_on) > 0 ? key.icon_on : "Default", x + 42, y + 21, 11, .Medium, TEXT_MUTED, w - 150)
		if ui_button(app, x + w - 104, y, 104, 32, "Choose icon", "grid") {
			app.icon_picker_on = true
			app.icon_picker_step = false
			app.modal = .Icon_Picker
		}
		y += 42
		if len(key.icon_on) > 0 {
			if ui_button(app, x, y, 78, 26, "Clear", "trash") {
				app_set_owned_string(app, &key.icon_on, "", config.key_is_owned(key))
				app_mark_dirty(app)
			}
			y += 32
		}
		ui_text_field(app, .Label_On, x, y, w, 30, key.label_on, "On label (optional)")
		y += 38
		half := (w - 8) * 0.5
		ui_text_field(app, .Bg_On, x, y, half, 30, key.bg_on, "On background")
		ui_text_field(app, .Fg_On, x + half + 8, y, half, 30, key.fg_on, "On text color")
		y += 38
		hint := "On = microphone muted."
		if key.state_source == "speaker" { hint = "On = speaker muted." }
		if key.state_source == "caps" { hint = "On = Caps Lock is active." }
		if key.state_source == "media" { hint = "Pause while media is playing." }
		if key.state_source == "command" { hint = "On = command exits with 0." }
		if key.state_source == "var" { hint = "On = variable equals the value, or is truthy." }
		draw_text(&app.cache, hint, x, y, 11, .Medium, TEXT_DIM, w)
		y += 10
	}

	ui_label(app, "BACKGROUND", x, y)
	y += 8
	bgs := []string{"indigo", "violet", "cyan", "emerald", "amber", "rose", "slate", "midnight", "graphite", "ocean", "sunset", "forest", "plum", "steel", "crimson"}
	bcols := max(4, int((w + 4) / 37))
	if len(bgs) % bcols == 1 { bcols -= 1 }
	for name, i in bgs {
		col := i % bcols
		row := i / bcols
		bx := x + f32(col) * 37
		by := y + f32(row) * 28
		top, bottom := render.preset_gradient(name)
		draw_panel(&app.cache, bx, by, 33, 22, 6, top, bottom, key.bg == name ? WHITE : render.Color{255, 255, 255, 36})
		if ui_click(app, bx, by, 33, 22) {
			app_set_owned_string(app, &key.bg, name, config.key_is_owned(key))
			app_mark_dirty(app)
		}
	}
	y += f32((len(bgs) + bcols - 1) / bcols) * 28 + 14

	if len(key.steps) > 0 {
		y += 8
		step_header := y
		ui_label(app, "STEPS", x, step_header)
		y += 24
		for &st, i in key.steps {
			sel := app.selected_key_step == i
			draw_panel(&app.cache, x, y, w, 34, 8, sel ? accent_fill(app, 0.18) : PANEL_2, sel ? accent_fill(app, 0.10) : PANEL, sel ? app.accent : BORDER)
			draw_text(&app.cache, fmt.tprintf("%d", i + 1), x + 10, y + 21, 11, .SemiBold, sel ? WHITE : TEXT_MUTED)
			if app_key_step_index(app, key) == i {
				draw_panel(&app.cache, x + w - 132, y + 13, 5, 5, 2, GREEN, GREEN)
			}
			draw_text(&app.cache, app_action_name(st.action), x + 30, y + 21, 11, .SemiBold, TEXT, w - 150)
			if i > 0 && ui_button(app, x + w - 120, y + 4, 22, 24, "↑", "") {
				app_move_key_step(app, key, i, i - 1)
				draw_clip_reset(app.renderer)
				return
			}
			if i + 1 < len(key.steps) && ui_button(app, x + w - 94, y + 4, 22, 24, "↓", "") {
				app_move_key_step(app, key, i, i + 1)
				draw_clip_reset(app.renderer)
				return
			}
			if ui_icon_button(app, x + w - 34, y + 4, 26, "trash") {
				app_remove_key_step(app, key, i)
				draw_clip_reset(app.renderer)
				return
			}
			if ui_click(app, x, y, w - 40, 34) {
				if app.selected_key_step != i { app_commit_field(app) }
				app.selected_key_step = i
			}
			y += 38
		}
		if ui_button(app, x + w - 124, y + 2, 124, 28, "Add key step", "plus") {
			app_open_palette(app, .Actions)
			app.key_step_mode = true
			app.focus = .Search
			clear(&app.text_buf)
			clear(&app.search_buf)
			sdl2.StartTextInput()
		}
		y += 38
		if app.selected_key_step < 0 || app.selected_key_step >= len(key.steps) {
			app.selected_key_step = 0
		}
		if app.selected_key_step >= 0 && app.selected_key_step < len(key.steps) {
			st := &key.steps[app.selected_key_step]
			ui_label(app, "STEP SETTINGS", x, y + 8)
			y += 18
			ui_text_field(app, .Step_Label, x, y, w, 30, st.label, "Step label; empty uses key label")
			y += 36
			ui_text_field(app, .Step_Icon, x, y, w - 112, 30, st.icon, "Step icon; empty uses key icon")
			if ui_button(app, x + w - 106, y, 106, 30, "Choose icon", "grid") {
				app.icon_picker_step = true
				app.icon_picker_on = false
				app.modal = .Icon_Picker
			}
			y += 36
			ui_text_field(app, .Step_Bg, x, y, w, 30, st.bg, "Step background; empty uses key")
			y += 36
			ui_label(app, "STEP STYLE", x, y)
			y += 8
			step_style := app_parse_style(len(st.style) > 0 ? st.style : key.style)
			new_step_style := ui_style_picker(app, x, y, w, step_style, len(st.icon) > 0 ? st.icon : key.icon)
			if new_step_style != step_style {
				app_set_owned_string(app, &st.style, app_style_name(new_step_style), config.key_is_owned(key))
				app_mark_dirty(app)
			}
			y += 64
			extra := ui_action_fields(app, key, x, y, w, &st.action, fmt.tprintf("%s#ks%d", app_context(app, key), app.selected_key_step))
			y += 74 + extra
		}
	} else {
		y += 10
		if ui_button(app, x + w - 124, y - 12, 124, 28, "Add key step", "plus") {
			app_open_palette(app, .Actions)
			app.key_step_mode = true
			app.focus = .Search
			clear(&app.text_buf)
			clear(&app.search_buf)
			sdl2.StartTextInput()
		}
		y += 30
		extra := ui_action_fields(app, key, x, y, w, nil, app_context(app, key))
		y += 74 + extra
	}
	app.test_button_y = y

	if ui_button(app, x, y, (w - 10) * 0.5, 36, "Test action", "play", true) {
		test_act := app_key_action(app, key)
		// Capture the step being tested: executing a multi action advances the
		// key's step index, so reading it afterwards releases a different step.
		test_step := len(key.steps) > 0 ? app_key_step_index(app, key) : -1
		if test_act.kind == "ptt" {
			app_toast(app, "Push-to-talk requires a physical press and release")
		} else {
			app_execute_action(app, key)
			if test_act.kind == "plugin" && app.plugins != nil {
				ctx := app_context(app, key)
				if test_step >= 0 { ctx = fmt.tprintf("%s#ks%d", ctx, test_step) }
				plugins.plugin_key_event(app.plugins, test_act.plugin_id, test_act.plugin_action, ctx, false, test_act.settings, test_act.settings_json)
			}
		}
	}
	if ui_button(app, x + (w + 10) * 0.5, y, (w - 10) * 0.5, 36, "Clear key", "trash") {
		idx := key.index
		app_save_key_undo(app, idx)
		app_clear_live_key(app, key, idx)
		app_finish_key_undo(app, idx)
		app.key_step_idx[idx] = 0
		app.selected_key_step = -1
		app_mark_dirty(app)
		app_refresh(app, true)
	}
	app.inspector_content_h = y + 36 - 96 + app.scroll_inspector + 24
	if app.inspector_content_h > 0 {
		app.scroll_inspector = clamp(app.scroll_inspector, 0, max(0, app.inspector_content_h - (f32(app.height) - 96)))
	}
	draw_clip_reset(app.renderer)
	app.clip_active = false
	ui_inspector_scrollbar(app, ix, iw)
}

app_action_desc :: proc(a: config.Action) -> string {
	switch a.kind {
	case "command": return a.command
	case "open":    return a.target
	case "hotkey":  return a.hotkey
	case "volume":  return fmt.tprintf("Volume %s", a.mode)
	case "media":   return fmt.tprintf("Media %s", a.mode)
	case "mute":    return a.target == "mic" ? "Toggle microphone mute" : "Toggle output mute"
	case "ptt":     return "Hold to unmute the default microphone"
	case "multi":   return fmt.tprintf("%d step(s)", len(a.steps))
	case "text":    return a.text
	case "profile": return "Switch to another profile"
	case "page":    return "Switch to another page"
	case "back":    return "Return to previous page"
	case "plugin":  return fmt.tprintf("%s / %s", a.plugin_id, a.plugin_action)
	}
	return "Choose an action to assign"
}

app_step_default :: proc(app: ^App, kind: string) -> config.Action {
	if kind == "command" { return config.action_command("") }
	if kind == "open" { return config.action_open("https://") }
	if kind == "hotkey" { return config.action_hotkey("ctrl+alt+t") }
	if kind == "text" { return config.action_text("") }
	if kind == "set_var" { return config.action_set_var("", "true", "set") }
	if kind == "multi" { return config.action_multi() }
	if kind == "mute_mic" { return config.action_mute("mic") }
	if kind == "mute" { return config.action_mute("speaker") }
	if kind == "ptt" { return config.action_ptt("mic") }
	if kind == "volume" { return config.action_volume("up") }
	if kind == "media" { return config.action_media("play_pause") }
	if kind == "lock" { return config.action_command(config.COMMAND_LOCK) }
	if kind == "sleep" { return config.action_command(config.COMMAND_SLEEP) }
	if kind == "logout" { return config.action_command(config.COMMAND_LOGOUT) }
	if kind == "screensaver" { return config.action_command(config.COMMAND_SCREENSAVER) }
	if kind == "back" { return config.action_back() }
	if kind == "page" {
		prof := app_profile(app)
		page := app_page(app)
		if prof != nil && page != nil {
			for p in prof.pages {
				if p.id != page.id {
					return config.action_page(p.id)
				}
			}
		}
		return config.action_page("")
	}
	if kind == "profile" {
		prof := app_profile(app)
		if prof != nil {
			for p in app.cfg.profiles {
				if p.id != prof.id {
					return config.action_profile(p.id)
				}
			}
		}
		return config.action_profile("")
	}
	return config.empty_action()
}

Step_Selection :: struct {
	path:  string,
	index: int,
}

app_step_collect_selections :: proc(app: ^App, action: ^config.Action, path: string, out: ^[dynamic]Step_Selection) {
	if action == nil { return }
	if index, ok := app.step_selections[uintptr(action)]; ok {
		append(out, Step_Selection{path = strings.clone(path), index = index})
	}
	if action.kind == "multi" {
		for &child, i in action.steps {
			child_path := len(path) == 0 ? fmt.tprintf("%d", i) : fmt.tprintf("%s/%d", path, i)
			app_step_collect_selections(app, &child, child_path, out)
		}
	}
}

app_step_clear_selections :: proc(app: ^App, action: ^config.Action) {
	if action == nil { return }
	app_clear_step_selection(app, action)
	if action.kind == "multi" {
		for &child in action.steps {
			app_step_clear_selections(app, &child)
		}
	}
}

app_step_remap_after_remove :: proc(selections: ^[dynamic]Step_Selection, removed: int) {
	kept := make([dynamic]Step_Selection, 0)
	for i in 0 ..< len(selections^) {
		selection := selections[i]
		if len(selection.path) == 0 {
			append(&kept, selection)
			continue
		}
		slash := strings.index(selection.path, "/")
		first := slash < 0 ? selection.path : selection.path[:slash]
		index, ok := strconv.parse_int(first)
		if !ok || index == removed {
			if len(selection.path) > 0 { delete(selection.path) }
			continue
		}
		if index > removed {
			rest := slash < 0 ? "" : selection.path[slash:]
			new_path := strings.clone(fmt.tprintf("%d%s", index - 1, rest))
			delete(selection.path)
			selection.path = new_path
		}
		append(&kept, selection)
	}
	delete(selections^)
	selections^ = kept
}

app_step_apply_selections :: proc(app: ^App, action: ^config.Action, path: string, selections: []Step_Selection) {
	if action == nil { return }
	for selection in selections {
		if selection.path == path {
			app_set_step_selection(app, action, selection.index)
			break
		}
	}
	if action.kind == "multi" {
		for &child, i in action.steps {
			child_path := len(path) == 0 ? fmt.tprintf("%d", i) : fmt.tprintf("%s/%d", path, i)
			app_step_apply_selections(app, &child, child_path, selections)
		}
	}
}

app_remove_step :: proc(app: ^App, owner: ^config.Action, idx: int) {
	if owner == nil || idx < 0 || idx >= len(owner.steps) { return }
	key := app_selected_key(app)
	app_commit_field(app)
	app_apply_plugin_settings(app)
	if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
		app_cancel_pending_prefix(app, fmt.tprintf("trigger/%d/%s", app.selected_trigger, app.cfg.triggers[app.selected_trigger].id))
	}
	if key != nil && app_action_is_owned(app, owner) { app_cancel_pending_key(app, key) }
	selections: [dynamic]Step_Selection
	app_step_collect_selections(app, owner, "", &selections)
	defer {
		for selection in selections { if len(selection.path) > 0 { delete(selection.path) } }
		delete(selections)
	}
	removed := owner.steps[idx]
	app_action_clear_owner(app, &owner.steps[idx])
	owned := app_action_is_owned(app, owner)
	steps := make([]config.Action, len(owner.steps) - 1)
	j := 0
	for st, i in owner.steps {
		if i == idx { continue }
		steps[j] = st
		j += 1
	}
	app_step_clear_selections(app, owner)
	app_step_remap_after_remove(&selections, idx)
	app_defer_action_slice(app, owner.steps)
	owner.steps = steps
	if owned { app_defer_action(app, removed) }
	app_step_apply_selections(app, owner, "", selections[:])
}

app_append_step :: proc(app: ^App, owner: ^config.Action, step: config.Action) {
	selections: [dynamic]Step_Selection
	app_step_collect_selections(app, owner, "", &selections)
	defer {
		for selection in selections { if len(selection.path) > 0 { delete(selection.path) } }
		delete(selections)
	}
	steps := make([]config.Action, len(owner.steps) + 1)
	copy(steps, owner.steps)
	steps[len(owner.steps)] = step
	app_step_clear_selections(app, owner)
	app_defer_action_slice(app, owner.steps)
	owner.steps = steps
	app_step_apply_selections(app, owner, "", selections[:])
}

app_multi_owner :: proc(app: ^App, key: ^config.Key) -> ^config.Action {
	if app.modal == .Triggers || app.trigger_step_mode {
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			t := &app.cfg.triggers[app.selected_trigger]
			if len(t.actions) > 0 { return &t.actions[0] }
		}
		return nil
	}
	if key == nil { return nil }
	if st := app_key_step_ptr(app, key); st != nil { return &st.action }
	if len(key.steps) > 0 {
		idx := app_key_step_index(app, key)
		if idx >= 0 { return &key.steps[idx].action }
	}
	return &key.action
}

app_add_step :: proc(app: ^App, kind: string) {
	key := app_selected_key(app)
	owner := app.multi_add_owner
	if owner == nil { owner = app_multi_owner(app, key) }
	app.multi_add_owner = nil
	if owner == nil { return }
	if owner.kind != "multi" {
		if app_action_is_owned(app, owner) { app_defer_action(app, owner^) }
		owner^ = config.clone_action(config.action_multi())
	}
	app_apply_plugin_settings(app)
	app_append_step(app, owner, config.clone_action(app_step_default(app, kind)))
	app_set_step_selection(app, owner, len(owner.steps) - 1)
	app.selected_step = len(owner.steps) - 1
	app_mark_dirty(app)
	app_refresh(app, true)
}

app_add_plugin_step :: proc(app: ^App, p: ^plugins.Plugin, a: plugins.Plugin_Action_Info) {
	key := app_selected_key(app)
	owner := app.multi_add_owner
	if owner == nil { owner = app_multi_owner(app, key) }
	app.multi_add_owner = nil
	if owner == nil { return }
	if owner.kind != "multi" {
		if app_action_is_owned(app, owner) { app_defer_action(app, owner^) }
		owner^ = config.clone_action(config.action_multi())
	}
	app_apply_plugin_settings(app)
	app_append_step(app, owner, config.clone_action(config.action_plugin(p.manifest.id, a.id)))
	app_set_step_selection(app, owner, len(owner.steps) - 1)
	app.selected_step = len(owner.steps) - 1
	app_mark_dirty(app)
	app_refresh(app, true)
}

// Moving a configured key action into the first cycle step prevents Add step
// from silently replacing the action the user already had. Ownership of the
// action's strings transfers to the step; the base action becomes empty.
app_preserve_base_key_step :: proc(key: ^config.Key) {
	if key == nil || len(key.steps) > 0 { return }
	if len(key.action.kind) == 0 || key.action.kind == "none" { return }
	key.steps = make([]config.Key_Step, 1)
	// An empty style inherits the key style. Build the step without literals so
	// an owned key can retain ownership of the moved action.
	key.steps[0] = config.Key_Step{style = "", action = key.action}
	key.action = config.clone_action(config.empty_action())
}

app_append_key_step :: proc(app: ^App, key: ^config.Key, step: config.Key_Step) {
	steps := make([]config.Key_Step, len(key.steps) + 1)
	copy(steps, key.steps)
	steps[len(key.steps)] = step
	app_defer_step_slice(app, key.steps)
	key.steps = steps
}

app_add_key_step :: proc(app: ^App, kind: string) {
	key := app_selected_key(app)
	if key == nil { return }
	if len(key.steps) >= 16 {
		app_toast(app, "A key can have at most 16 steps")
		return
	}
	st := config.Key_Step{style = strings.clone("icon_label"), action = config.clone_action(app_step_default(app, kind))}
	if len(kind) > 0 && kind != "none" && len(key.icon_on) == 0 {
		st.label = ""
		st.icon = strings.clone(app_action_icon(st.action))
	}
	app_apply_plugin_settings(app)
	app_preserve_base_key_step(key)
	app_append_key_step(app, key, st)
	app.selected_key_step = len(key.steps) - 1
	if key.index >= 0 && key.index < 32 { app.key_step_idx[key.index] = 0 }
	app_mark_dirty(app)
	app_refresh(app, true)
}

app_add_key_plugin_step :: proc(app: ^App, p: ^plugins.Plugin, a: plugins.Plugin_Action_Info) {
	key := app_selected_key(app)
	if key == nil { return }
	if len(key.steps) >= 16 {
		app_toast(app, "A key can have at most 16 steps")
		return
	}
	st := config.Key_Step{style = strings.clone("icon_label"), action = config.clone_action(config.action_plugin(p.manifest.id, a.id))}
	st.icon = strings.clone(len(a.icon) > 0 ? a.icon : "puzzle")
	app_apply_plugin_settings(app)
	app_preserve_base_key_step(key)
	app_append_key_step(app, key, st)
	app.selected_key_step = len(key.steps) - 1
	if key.index >= 0 && key.index < 32 { app.key_step_idx[key.index] = 0 }
	app_mark_dirty(app)
	app_refresh(app, true)
}

app_move_key_step :: proc(app: ^App, key: ^config.Key, from, to: int) {
	if key == nil || from < 0 || to < 0 || from >= len(key.steps) || to >= len(key.steps) { return }
	if from == to { return }
	app_commit_field(app)
	app_apply_plugin_settings(app)
	app_cancel_pending_key(app, key)
	tmp := key.steps[from]
	key.steps[from] = key.steps[to]
	key.steps[to] = tmp
	app.selected_key_step = to
	app.key_step_idx[key.index] = 0
	app_mark_dirty(app)
	app_refresh(app, true)
}

app_remove_key_step :: proc(app: ^App, key: ^config.Key, idx: int) {
	if key == nil || idx < 0 || idx >= len(key.steps) { return }
	app_commit_field(app)
	app_apply_plugin_settings(app)
	app_cancel_pending_key(app, key)
	removed := key.steps[idx]
	app_action_clear_owner(app, &key.steps[idx].action)
	owned := config.key_is_owned(key)
	steps := make([]config.Key_Step, len(key.steps) - 1)
	j := 0
	for st, i in key.steps {
		if i == idx { continue }
		steps[j] = st
		j += 1
	}
	app_defer_step_slice(app, key.steps)
	key.steps = steps
	if owned { app_defer_step(app, removed) }
	if app.selected_key_step >= idx { app.selected_key_step -= 1 }
	if app.selected_key_step < 0 || app.selected_key_step >= len(key.steps) {
		app.selected_key_step = len(key.steps) > 0 ? 0 : -1
	}
	if key.index >= 0 && key.index < 32 { app.key_step_idx[key.index] = 0 }
	app_mark_dirty(app)
	app_refresh(app, true)
}

app_unique_trigger_id :: proc(app: ^App) -> string {
	for n := 1; n <= 64; n += 1 {
		id := fmt.tprintf("trigger-%d", n)
		used := false
		for t in app.cfg.triggers { if t.id == id { used = true; break } }
		if !used { return strings.clone(id) }
	}
	return strings.clone(fmt.tprintf("trigger-%d", len(app.cfg.triggers) + 1))
}

app_add_trigger :: proc(app: ^App) {
	if app.focus != .None { app_commit_field(app) }
	if len(app.cfg.triggers) >= 32 {
		app_toast(app, "At most 32 triggers")
		return
	}
	t := config.Trigger{
		id = app_unique_trigger_id(app),
		name = strings.clone("New trigger"),
		enabled = true,
		event = strings.clone("interval"),
		interval_ms = 60000,
		actions = make([]config.Action, 1),
	}
	t.actions[0] = config.clone_action(config.empty_action())
	triggers := make([]config.Trigger, len(app.cfg.triggers) + 1)
	copy(triggers, app.cfg.triggers)
	triggers[len(app.cfg.triggers)] = t
	app.cfg.triggers = triggers
	app.selected_trigger = len(app.cfg.triggers) - 1
	app.trigger_edit_scroll = 0
	app_reset_trigger_runtime(app)
	app_mark_dirty(app)
}

app_delete_trigger :: proc(app: ^App, idx: int) {
	if idx < 0 || idx >= len(app.cfg.triggers) { return }
	if app.focus != .None { app_commit_field(app) }
	for i := len(app.pending) - 1; i >= 0; i -= 1 {
		if !strings.has_prefix(app.pending[i].ctx, "trigger/") { continue }
		config.free_action(&app.pending[i].action)
		delete(app.pending[i].ctx)
		ordered_remove(&app.pending, i)
	}
	removed := app.cfg.triggers[idx]
	triggers := make([]config.Trigger, len(app.cfg.triggers) - 1)
	j := 0
	for t, i in app.cfg.triggers {
		if i == idx { continue }
		triggers[j] = t
		j += 1
	}
	app.cfg.triggers = triggers
	app.recording = false
	for &a in removed.actions {
		app_action_clear_owner(app, &a)
		app_defer_action(app, a)
	}
	delete(removed.actions)
	removed.actions = nil
	config.free_trigger(&removed)
	app.selected_trigger = len(triggers) > 0 ? min(idx, len(triggers) - 1) : -1
	app.trigger_edit_scroll = 0
	app_reset_trigger_runtime(app)
	app_mark_dirty(app)
}

app_set_trigger_action :: proc(app: ^App, a: config.Action) {
	if app.selected_trigger < 0 || app.selected_trigger >= len(app.cfg.triggers) { return }
	t := &app.cfg.triggers[app.selected_trigger]
	app_cancel_pending_prefix(app, fmt.tprintf("trigger/%d/%s", app.selected_trigger, t.id))
	if len(t.actions) == 0 { t.actions = make([]config.Action, 1) } else {
		if app.edit_action_owner == &t.actions[0] { app.edit_action_owner = nil }
		app_defer_action(app, t.actions[0])
	}
	t.actions[0] = config.clone_action(a)
	app_mark_dirty(app)
}

ui_action_fields :: proc(app: ^App, key: ^config.Key, x, y, w: f32, owner: ^config.Action = nil, action_ctx: string = "") -> f32 {
	label_y := y + 12
	ui_label(app, "ACTION SETTINGS", x, label_y)
	yy := label_y + 10
	act := owner != nil ? owner : &key.action
	// Keep the previous owner until the displayed non-Multi action is known.
	// The Multi parent has no fields; its child recursion sets the owner after
	// row clicks have had a chance to commit the previous child.
	if act.kind != "multi" { app.edit_action_owner = act }
	kind := act.kind
	if kind == "command" {
		ui_text_field(app, .Command, x, yy, w, 34, act.command, "e.g. gnome-terminal")
	} else if kind == "set_var" {
		ui_text_field(app, .Target, x, yy, w, 34, act.target, "Variable name, e.g. my_flag")
		ui_text_field(app, .Text, x, yy + 40, w, 34, act.text, "Value (set mode)")
		mode_idx := act.mode == "toggle" ? 1 : 0
		ni := ui_segmented(app, x, yy + 84, w, 30, []string{"Set", "Toggle"}, mode_idx)
		if ni != mode_idx {
			// Clone so an owned key never ends up with a literal mode string.
			app_set_owned_string(app, &act.mode, ni == 1 ? "toggle" : "set", app_action_is_owned(app, act))
			app_mark_dirty(app)
		}
		return 122
	} else if kind == "open" {
		ui_text_field(app, .Target, x, yy, w, 34, act.target, "URL, app or path")
	} else if kind == "hotkey" {
		ui_text_field(app, .Hotkey, x, yy, w - 102, 34, act.hotkey, "e.g. ctrl+shift+t")
		if ui_button(app, x + w - 96, yy, 96, 34, app.recording ? "Listening…" : "Record", "keyboard", app.recording) {
			app.recording = true
			app.focus = .None
			sdl2.StopTextInput()
			app_toast(app, "Press a key combination, Esc to cancel")
		}
	} else if kind == "volume" {
		idx := 0
		if act.mode == "down" { idx = 0 }
		if act.mode == "mute" { idx = 1 }
		if act.mode == "up" { idx = 2 }
		ni := ui_segmented(app, x, yy, w, 32, []string{"Down", "Mute", "Up"}, idx)
		if ni != idx {
			vol_modes := []string{"down", "mute", "up"}
			app_set_owned_string(app, &act.mode, vol_modes[ni], app_action_is_owned(app, act))
			app_mark_dirty(app)
		}
	} else if kind == "mute" {
		idx := act.target == "mic" ? 1 : 0
		ni := ui_segmented(app, x, yy, w, 32, []string{"Speaker", "Microphone"}, idx)
		if ni != idx {
			app_set_owned_string(app, &act.target, ni == 1 ? "mic" : "speaker", app_action_is_owned(app, act))
			app_mark_dirty(app)
		}
		draw_text(&app.cache, "Icon follows mute state; press toggles.", x, yy + 50, 11, .Medium, TEXT_DIM, w)
		return 16
	} else if kind == "ptt" {
		idx := act.target == "mic" ? 1 : 0
		ni := ui_segmented(app, x, yy, w, 32, []string{"Speaker", "Microphone"}, idx)
		if ni != idx {
			app_set_owned_string(app, &act.target, ni == 1 ? "mic" : "speaker", app_action_is_owned(app, act))
			app_mark_dirty(app)
		}
		draw_text(&app.cache, "Hold to unmute. Release to mute again.", x, yy + 50, 11, .Medium, TEXT_DIM, w)
		return 16
	} else if kind == "media" {
		modes := []string{"prev", "play_pause", "next", "stop"}
		idx := 0
		for m, i in modes {
			if m == act.mode {
				idx = i
			}
		}
		ni := ui_segmented(app, x, yy, w, 32, []string{"Prev", "Play", "Next", "Stop"}, idx)
		if ni != idx {
			app_set_owned_string(app, &act.mode, modes[ni], app_action_is_owned(app, act))
			app_mark_dirty(app)
		}
		ui_text_field(app, .Target, x, yy + 36, w, 28, act.target, "preferred player, empty = auto")
		return 30
	} else if kind == "page" {
		prof := app_profile(app)
		if prof != nil && len(prof.pages) > 0 {
			cols := min(3, len(prof.pages))
			for &page, i in prof.pages {
				row := i / cols
				col := i % cols
				bw := w / f32(cols)
				bx := x + f32(col) * bw
				by := yy + f32(row) * 36
				if ui_button(app, bx, by, bw - 6, 32, page.name, "layers", page.id == act.page_id) {
					app_set_owned_string(app, &act.page_id, page.id, app_action_is_owned(app, act))
					app_mark_dirty(app)
				}
			}
			return f32((len(prof.pages) + cols - 1) / cols - 1) * 36
		}
	} else if kind == "text" {
		ui_text_field(app, .Text, x, yy, w, 34, act.text, "Text to type into the focused window")
	} else if kind == "profile" {
		for &prof, i in app.cfg.profiles {
			row := i / 2
			col := i % 2
			bw := (w - 8) * 0.5
			bx := x + f32(col) * (bw + 8)
			by := yy + f32(row) * 40
			if ui_button(app, bx, by, bw, 34, prof.name, "layers", prof.id == act.profile_id) {
				app_set_owned_string(app, &act.profile_id, prof.id, app_action_is_owned(app, act))
				app_mark_dirty(app)
			}
		}
		return max(0, f32((len(app.cfg.profiles) + 1) / 2 - 1) * 40)
	} else if kind == "multi" {
		steps := act.steps
		row_h: f32 = 36
		selected := app_step_selection(app, act)
		// Top-level Multi edits retain the historical global selection; nested
		// Multi owners use their own map entry so selecting a child cannot
		// switch the parent's visible step.
		if selected < 0 && !strings.contains(action_ctx, "#s") {
			selected = app.selected_step
		}
		for &step, i in steps {
			ry := yy + f32(i) * (row_h + 6)
			sel := i == selected
			draw_panel(&app.cache, x, ry, w, row_h, 8, sel ? accent_fill(app, 0.18) : PANEL_2, sel ? accent_fill(app, 0.10) : PANEL, sel ? app.accent : BORDER)
			draw_icon(&app.cache, app_action_icon(step), x + 10, ry + 10, 16, sel ? WHITE : TEXT_MUTED)
			draw_text(&app.cache, fmt.tprintf("%d. %s", i + 1, app_action_name(step)), x + 34, ry + 16, 11, .SemiBold, TEXT, w - 200)
			draw_text(&app.cache, app_action_desc(step), x + 34, ry + 29, 11, .Medium, TEXT_DIM, w - 200)
			if ui_button(app, x + w - 128, ry + 6, 22, 24, "−", "") {
				step.delay_ms = max(0, step.delay_ms - 100)
				app_mark_dirty(app)
			}
			draw_text(&app.cache, fmt.tprintf("%.1fs", f32(step.delay_ms) / 1000.0), x + w - 102, ry + 22, 10, .SemiBold, TEXT_MUTED)
			if ui_button(app, x + w - 74, ry + 6, 22, 24, "+", "") {
				step.delay_ms = min(10000, step.delay_ms + 100)
				app_mark_dirty(app)
			}
			if ui_icon_button(app, x + w - 44, ry + 5, 26, "trash") {
				app_commit_field(app)
				app_remove_step(app, act, i)
				if selected >= i { selected -= 1 }
				app_set_step_selection(app, act, selected)
				if !strings.contains(action_ctx, "#s") { app.selected_step = selected }
				app_mark_dirty(app)
				app_refresh(app, true)
			}
			if ui_click(app, x, ry, w - 140, row_h) {
				app_commit_field(app)
				selected = i
				app_set_step_selection(app, act, i)
				if !strings.contains(action_ctx, "#s") { app.selected_step = i }
			}
		}
		add_y := yy + f32(len(steps)) * (row_h + 6) + 2
		if ui_button(app, x, add_y, w * 0.52, 30, "Add step", "plus") {
			trigger_step := app.modal == .Triggers
			app_commit_field(app)
			app_open_palette(app, .Actions)
			app.multi_add_owner = act
			app.trigger_step_mode = trigger_step
			app.step_mode = !trigger_step
			app.focus = .Search
			clear(&app.text_buf)
			clear(&app.search_buf)
			sdl2.StartTextInput()
		}
		extra := f32(len(steps)) * (row_h + 6) + 42
		if selected >= 0 && selected < len(steps) {
			sub_y := add_y + 40
			draw_text(&app.cache, "STEP SETTINGS", x, sub_y + 8, 10, .SemiBold, TEXT_DIM)
			base_ctx := action_ctx
			if len(base_ctx) == 0 && key != nil {
				base_ctx = app_context(app, key)
			}
			sub_ctx := ""
			if len(base_ctx) > 0 {
				sub_ctx = fmt.tprintf("%s#s%d", base_ctx, selected)
			}
			sub := ui_action_fields(app, key, x, sub_y + 14, w, &act.steps[selected], sub_ctx)
			extra += 96 + sub
		}
		return extra
	} else if kind == "plugin" {
		p := plugins.find_plugin(app.plugins, act.plugin_id)
		name := act.plugin_id
		desc := act.plugin_action
		if p != nil {
			name = p.manifest.name
			if a, ok := plugins.plugin_find_action(p, act.plugin_action); ok {
				desc = a.description
			}
		}
		draw_panel(&app.cache, x, yy, w, 52, 8, PANEL_2, PANEL, BORDER)
		draw_icon(&app.cache, "puzzle", x + 12, yy + 14, 20, app.accent)
		draw_text(&app.cache, name, x + 42, yy + 24, 12, .SemiBold, TEXT, w - 60)
		draw_text(&app.cache, desc, x + 42, yy + 39, 11, .Medium, TEXT_MUTED, w - 60)
		ui_label(app, "PLUGIN SETTINGS (JSON)", x, yy + 76)
		ui_text_field(app, .Plugin_Settings, x, yy + 84, w, 34, act.settings_json, "{\"key\": \"value\"} — passed to the plugin")
		inspector_context := action_ctx
		if len(inspector_context) == 0 && key != nil {
			inspector_context = app_context(app, key)
		}
		if len(inspector_context) > 0 {
			if url := plugins.plugin_inspector_url(p, inspector_context, act.plugin_action); len(url) > 0 {
				opened := ui_button(app, x, yy + 124, w, 30, "Open plugin inspector", "puzzle")
				if opened { app_open_inspector(app, url) }
				return 166
			}
		}
		return 128
	} else {
		draw_text(&app.cache, "No action assigned. Use Change to pick one.", x, yy + 20, 11, .Medium, TEXT_DIM, w)
	}
	return 0
}

ui_inspector_page :: proc(app: ^App, x, y, w: f32) -> f32 {
	page := app_page(app)
	profile := app_profile(app)
	if page == nil || profile == nil { return 0 }
	yy := y
	draw_panel(&app.cache, x, yy, w, 70, 10, PANEL_2, PANEL, accent_tint(app, 60))
	draw_icon(&app.cache, "grid", x + 18, yy + 20, 22, app.accent)
	draw_text(&app.cache, "Select a key", x + 52, yy + 26, 14, .Bold, TEXT)
	draw_text(&app.cache, "Click any key on the deck to edit it.", x + 52, yy + 46, 11, .Medium, TEXT_MUTED, w - 64)
	yy += 88
	draw_text(&app.cache, "PAGE / PROFILE", x, yy + 18, 14, .Bold, TEXT)
	yy += 38
	ui_label(app, "PAGE NAME", x, yy)
	yy += 8
	ui_text_field(app, .Page_Name, x, yy, w, 34, page.name, "Page name")
	yy += 60
	ui_label(app, "PROFILE NAME", x, yy)
	yy += 8
	ui_text_field(app, .Profile_Name, x, yy, w, 34, profile.name, "Profile name")
	yy += 60
	ui_label(app, "APP MATCH", x, yy)
	yy += 8
	ui_text_field(app, .App_Match, x, yy, w, 34, profile.app_match, "canonical id, alias or glob; empty = manual")
	yy += 38
	if profile.app_match_legacy {
		draw_text(&app.cache, "Legacy substring match — edit the field to make it exact.", x, yy - 8, 11, .Medium, AMBER, w)
		yy += 10
	}
	draw_text(&app.cache, "With app switching enabled, this profile activates while", x, yy + 10, 11, .Medium, TEXT_DIM, w)
	draw_text(&app.cache, "the matched app has focus.", x, yy + 22, 11, .Medium, TEXT_DIM, w)
	yy += 38
	draw_panel(&app.cache, x, yy, w, 52, 10, PANEL_2, PANEL, BORDER)
	draw_icon(&app.cache, "grid", x + 14, yy + 16, 20, TEXT_MUTED)
	draw_text(&app.cache, fmt.tprintf("%d keys on this page", page_visible_keys(app, page)), x + 44, yy + 31, 12, .Medium, TEXT)
	yy += 66
	if len(profile.pages) > 1 {
		if ui_button(app, x, yy, w, 34, "Delete this page", "trash", false, true) {
			app.pending_delete_page = app.page_idx; app.modal = .Delete_Page
		}
		yy += 44
	}
	if len(app.cfg.profiles) > 1 {
		if ui_button(app, x, yy, w, 34, "Delete this profile", "trash", false, true) {
			app.pending_delete_profile = app.profile_idx; app.modal = .Delete_Profile
		}
		yy += 44
	}
	return yy - y + 24
}
