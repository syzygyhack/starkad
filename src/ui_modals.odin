package main

import "core:fmt"
import "core:strings"
import "core:time"
import "vendor:sdl2"
import "starkad:actions"
import "starkad:config"
import "starkad:plugins"
import "starkad:presets"
import "starkad:render"
import "starkad:vars"


Builtin_Info :: struct {
	kind:  string,
	name:  string,
	label: string,
	icon:  string,
	desc:  string,
}

BUILTINS := [?]Builtin_Info{
	{"command", "Run Command", "Command", "terminal", "Launch a shell command or app"},
	{"open", "Open App / URL", "Open", "external", "Open a website, file or application"},
	{"hotkey", "Hotkey", "Hotkey", "keyboard", "Send a keyboard shortcut"},
	{"text", "Type Text", "Type", "type", "Type a string into the focused window"},
	{"profile", "Switch Profile", "Profile", "layers", "Jump to another profile"},
	{"multi", "Multi Action", "Multi", "bolt", "Run several actions in sequence"},
	{"set_var", "Set Variable", "Set Var", "sliders", "Set a runtime {{variable}}"},
	{"volume", "Volume Control", "Volume", "volume", "Volume up, down or mute"},
	{"media", "Media Control", "Play", "play", "Play, pause, skip or stop"},
	{"mute_mic", "Mic Mute", "Mic", "mic", "Toggle the default microphone"},
	{"ptt", "Push to Talk", "Talk", "record", "Hold to unmute, release to mute"},
	{"mute", "Mute Speaker", "Sound", "mute", "Toggle the default output"},
	{"lock", "Lock Screen", "Lock", "lock", "Lock the session"},
	{"sleep", "Sleep", "Sleep", "moon", "Suspend the machine"},
	{"logout", "Log Out", "Log Out", "power", "End the desktop session"},
	{"screensaver", "Screensaver", "Screensaver", "monitor", "Activate the desktop screensaver"},
	{"page", "Switch Page", "Page", "layers", "Jump to another page"},
	{"back", "Back", "Back", "back", "Return to the previous page"},
	{"none", "Unassigned", "", "dot", "Leave this key empty"},
}

builtin_info :: proc(kind: string) -> (Builtin_Info, bool) {
	for b in BUILTINS {
		if b.kind == kind { return b, true }
	}
	return {}, false
}

ui_action_palette :: proc(app: ^App) {
	px, py, pw, ph := app_palette_rect(app)
	draw_shadow(&app.cache, px, py, pw, ph, 16, 120)
	draw_panel(&app.cache, px, py, pw, ph, 16, PANEL_2, PANEL, BORDER)
	add_mode := app.step_mode || app.key_step_mode || app.trigger_action_mode || app.trigger_step_mode
	is_presets := app.palette_tab == .Presets && !add_mode
	headline := app.trigger_action_mode ? "Choose trigger action" : (app.trigger_step_mode ? "Add a trigger step" : (app.key_step_mode ? "Add a key step" : (app.step_mode ? "Add a step" : (is_presets ? "Choose a preset" : "Choose an action"))))
	subline := app.trigger_action_mode ? "This action runs when the trigger fires." : (app.trigger_step_mode ? "Pick one action for this Multi Action step in the trigger." : (app.key_step_mode ? "Pick the action for this step in the press cycle." : (app.step_mode ? "Pick one action for this Multi Action step." : (is_presets ? "Apply a complete key: action, icon, style and feedback state." : "Assign a built-in action or a plugin action to this key."))))
	draw_text(&app.cache, headline, px + 24, py + 42, 17, .Bold, TEXT, pw - 72)
	draw_text(&app.cache, subline, px + 24, py + 62, 10, .Medium, TEXT_MUTED, pw - 72)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		app_close_palette(app)
	}
	tab_h: f32 = 30
	if !add_mode {
		tab_idx := app.palette_tab == .Presets ? 1 : 0
		ni := ui_segmented(app, px + 24, py + 76, 200, tab_h, []string{"Actions", "Presets"}, tab_idx)
		if ni != tab_idx {
			app.palette_tab = ni == 1 ? .Presets : .Actions
			app.palette_scroll = 0
		}
	}
	search_y := add_mode ? py + 80 : py + 120
	ui_text_field(app, .Search, px + 24, search_y, pw - 48, 36, "", is_presets ? "Search presets" : "Search actions")
	draw_icon(&app.cache, "search", px + pw - 48, search_y + 10, 16, TEXT_DIM)
	query := strings.to_lower(string(app.text_buf[:]), context.temp_allocator)
	list_top := add_mode ? py + 126 : py + 166
	list_bottom := py + ph - 16
	draw_clip(app.renderer, px + 16, list_top, pw - 32, list_bottom - list_top)
	app.palette_row_count = 0
	y := list_top - app.palette_scroll
	row_h: f32 = 46
	if is_presets {
		cat := presets.catalog()
		for p, i in cat {
			if len(query) > 0 && !strings.contains(strings.to_lower(p.name, context.temp_allocator), query) && !strings.contains(strings.to_lower(p.description, context.temp_allocator), query) && !strings.contains(strings.to_lower(presets.category_name(p.category), context.temp_allocator), query) {
				continue
			}
			row_slot := app.palette_row_count
			app.palette_row_count += 1
			if row_slot < len(app.palette_row_y) {
				app.palette_row_y[row_slot] = y
				app.palette_row_h[row_slot] = row_h
			}
			app_palette_record_row(app, row_slot, 2, i)
			if row_slot == app.palette_focus {
				app.palette_focus_y = y
				app.palette_focus_h = row_h
				app.palette_focus_kind = 2
				app.palette_focus_index = i
			}
			if app.nav_region == .Palette && row_slot == app.palette_focus { ui_focus_outline(app, px + 20, y, pw - 40, row_h) }
			hover := ui_hover(app, px + 20, y, pw - 40, row_h)
			if hover {
				draw_panel(&app.cache, px + 20, y, pw - 40, row_h, 8, PANEL_3, PANEL_2, BORDER)
			}
			draw_panel(&app.cache, px + 28, y + 9, 36, 36, 8, accent_fill(app, 0.12), accent_fill(app, 0.08), accent_tint(app, 45))
			draw_icon(&app.cache, p.key.icon, px + 38, y + 19, 16, app.accent)
			draw_text(&app.cache, p.name, px + 74, y + 24, 13, .SemiBold, TEXT, pw - 220)
			draw_text(&app.cache, p.description, px + 74, y + 39, 11, .Medium, TEXT_MUTED, pw - 220)
			draw_panel(&app.cache, px + pw - 130, y + 14, 94, 20, 10, PANEL, PANEL_2, BORDER)
			draw_text(&app.cache, presets.category_name(p.category), px + pw - 83, y + 28, 10, .SemiBold, TEXT_DIM, 78, .Center)
			if hover && app.mouse_clicked && !app.click_consumed && f32(app.mouse_y) >= list_top && f32(app.mouse_y) < list_bottom {
				app.click_consumed = true
				app.drag_preset = i
				app.drag_payload = config.empty_action()
				app.drag_label = p.name
				app.drag_icon = p.key.icon
				app.drag_style = p.key.style
				app.drag_row_x = px + 20
				app.drag_row_y = y
				app.drag_row_w = pw - 40
				app.drag_row_h = row_h
				app.drag_from = -1
				app.drag_is_payload = false
				app.dragging = true
				if !app.mouse_down { app.palette_click_pending = true }
			}
			y += row_h + 4
		}
		if app.plugins != nil && len(app.plugins.plugins) > 0 {
			pi := 0
			for p in app.plugins.plugins {
				for &pr in p.manifest.presets {
					if len(query) > 0 && !strings.contains(strings.to_lower(pr.name, context.temp_allocator), query) && !strings.contains(strings.to_lower(pr.description, context.temp_allocator), query) && !strings.contains(strings.to_lower(p.manifest.name, context.temp_allocator), query) {
						pi += 1
						continue
					}
					row_slot := app.palette_row_count
					app.palette_row_count += 1
					if row_slot < len(app.palette_row_y) {
						app.palette_row_y[row_slot] = y
						app.palette_row_h[row_slot] = row_h
					}
					app_palette_record_row(app, row_slot, 4, pi)
					if row_slot == app.palette_focus {
						app.palette_focus_y = y
						app.palette_focus_h = row_h
						app.palette_focus_kind = 4
						app.palette_focus_index = pi
					}
					if app.nav_region == .Palette && row_slot == app.palette_focus { ui_focus_outline(app, px + 20, y, pw - 40, row_h) }
					hover := ui_hover(app, px + 20, y, pw - 40, row_h)
					if hover { draw_panel(&app.cache, px + 20, y, pw - 40, row_h, 8, PANEL_3, PANEL_2, BORDER) }
					draw_panel(&app.cache, px + 28, y + 9, 36, 36, 8, render.Color{28, 34, 44, 255}, render.Color{24, 30, 40, 255}, BORDER)
					icon := len(pr.icon) > 0 ? pr.icon : "puzzle"
					draw_icon(&app.cache, icon, px + 38, y + 19, 16, ACCENT_2)
					draw_text(&app.cache, pr.name, px + 74, y + 24, 13, .SemiBold, TEXT, pw - 220)
					draw_text(&app.cache, fmt.tprintf("%s · %s", p.manifest.name, pr.description), px + 74, y + 39, 11, .Medium, TEXT_MUTED, pw - 220)
					draw_panel(&app.cache, px + pw - 130, y + 14, 94, 20, 10, PANEL, PANEL_2, BORDER)
					draw_text(&app.cache, "Plugin", px + pw - 122, y + 28, 10, .SemiBold, TEXT_DIM, 78, .Center)
					if hover && app.mouse_clicked && !app.click_consumed && f32(app.mouse_y) >= list_top && f32(app.mouse_y) < list_bottom {
						app.click_consumed = true
						app.drag_plugin_preset = pi
						app.drag_preset = -1
						app.drag_payload = config.empty_action()
						app.drag_label = pr.name
						app.drag_icon = icon
						app.drag_style = len(pr.style) > 0 ? pr.style : "icon_label"
						app.drag_row_x = px + 20
						app.drag_row_y = y
						app.drag_row_w = pw - 40
						app.drag_row_h = row_h
						app.drag_from = -1
						app.drag_is_payload = false
						app.dragging = true
						if !app.mouse_down { app.palette_click_pending = true }
					}
					pi += 1
					y += row_h + 4
				}
			}
		}
		if y == list_top {
			draw_text(&app.cache, "No presets match this search.", px + 32, y + 26, 12, .Medium, TEXT_MUTED)
		}
	} else {
	for b in BUILTINS {
		if app.step_mode && b.kind == "multi" {
			continue
		}
		if len(query) > 0 && !strings.contains(strings.to_lower(b.name), query) && !strings.contains(strings.to_lower(b.desc), query) {
			continue
		}
		row_slot := app.palette_row_count
		app.palette_row_count += 1
		if row_slot < len(app.palette_row_y) {
			app.palette_row_y[row_slot] = y
			app.palette_row_h[row_slot] = row_h
		}
		app_palette_record_row(app, row_slot, 1, builtin = b.kind)
		if row_slot == app.palette_focus {
			app.palette_focus_y = y
			app.palette_focus_h = row_h
			app.palette_focus_kind = 1
			app.palette_focus_builtin = b.kind
		}
		if app.nav_region == .Palette && row_slot == app.palette_focus { ui_focus_outline(app, px + 20, y, pw - 40, row_h) }
		hover := ui_hover(app, px + 20, y, pw - 40, row_h)
		if hover {
			draw_panel(&app.cache, px + 20, y, pw - 40, row_h, 8, PANEL_3, PANEL_2, BORDER)
		}
		draw_panel(&app.cache, px + 28, y + 9, 36, 36, 8, accent_fill(app, 0.12), accent_fill(app, 0.08), accent_tint(app, 45))
		draw_icon(&app.cache, b.icon, px + 38, y + 19, 16, app.accent)
		draw_text(&app.cache, b.name, px + 74, y + 24, 13, .SemiBold, TEXT, pw - 110)
		draw_text(&app.cache, b.desc, px + 74, y + 39, 11, .Medium, TEXT_MUTED, pw - 110)
		if add_mode {
			if ui_click(app, px + 20, y, pw - 40, row_h) && f32(app.mouse_y) >= list_top && f32(app.mouse_y) < list_bottom {
				if app.trigger_action_mode {
					app_set_trigger_action(app, app_step_default(app, b.kind))
				} else {
					if app.key_step_mode { app_add_key_step(app, b.kind) } else { app_add_step(app, b.kind) }
				}
				app_close_palette(app)
				app_mark_dirty(app)
				app_refresh(app, true)
				draw_clip_reset(app.renderer)
				return
			}
		} else if hover && app.mouse_clicked && !app.click_consumed && f32(app.mouse_y) >= list_top && f32(app.mouse_y) < list_bottom {
			// Drag a row onto a deck key, or release on the row to assign it to
			// the selected key.
			app.click_consumed = true
			app.drag_payload = app_step_default(app, b.kind)
			app.drag_label = b.kind == "none" ? "" : b.name
			app.drag_icon = b.kind == "none" ? "" : b.icon
			app.drag_style = "icon_label"
			app.drag_row_x = px + 20
			app.drag_row_y = y
			app.drag_row_w = pw - 40
			app.drag_row_h = row_h
			app.drag_from = -1
			app.drag_is_payload = true
			app.dragging = true
			if !app.mouse_down { app.palette_click_pending = true }
		}
		y += row_h + 4
	}
	if app.plugins != nil && len(app.plugins.plugins) > 0 {
		ui_label(app, "PLUGIN ACTIONS", px + 28, y + 14)
		y += 26
		for p, pidx in app.plugins.plugins {
			for a, aidx in p.manifest.actions {
				if len(query) > 0 && !strings.contains(strings.to_lower(a.name), query) && !strings.contains(strings.to_lower(p.manifest.name, context.temp_allocator), query) {
					continue
				}
					row_slot := app.palette_row_count
				app.palette_row_count += 1
				if row_slot < len(app.palette_row_y) {
					app.palette_row_y[row_slot] = y
					app.palette_row_h[row_slot] = row_h
				}
				app_palette_record_row(app, row_slot, 3, plugin = pidx, action = aidx)
				if row_slot == app.palette_focus {
					app.palette_focus_y = y
					app.palette_focus_h = row_h
					app.palette_focus_kind = 3
					app.palette_focus_plugin = pidx
					app.palette_focus_action = aidx
				}
				if app.nav_region == .Palette && row_slot == app.palette_focus { ui_focus_outline(app, px + 20, y, pw - 40, row_h) }
				hover := ui_hover(app, px + 20, y, pw - 40, row_h)
				if hover {
					draw_panel(&app.cache, px + 20, y, pw - 40, row_h, 8, PANEL_3, PANEL_2, BORDER)
				}
				draw_panel(&app.cache, px + 28, y + 9, 36, 36, 8, render.Color{28, 34, 44, 255}, render.Color{24, 30, 40, 255}, BORDER)
				draw_icon(&app.cache, len(a.icon) > 0 ? a.icon : "puzzle", px + 38, y + 19, 16, ACCENT_2)
				draw_text(&app.cache, fmt.tprintf("%s · %s", p.manifest.name, a.name), px + 78, y + 24, 13, .SemiBold, TEXT)
				draw_text(&app.cache, a.description, px + 78, y + 39, 11, .Medium, TEXT_MUTED)
				if add_mode {
					if ui_click(app, px + 20, y, pw - 40, row_h) && f32(app.mouse_y) >= list_top && f32(app.mouse_y) < list_bottom {
						if app.trigger_action_mode {
							app_set_trigger_action(app, config.action_plugin(p.manifest.id, a.id))
						} else {
							if app.key_step_mode { app_add_key_plugin_step(app, p, a) } else { app_add_plugin_step(app, p, a) }
						}
						app_close_palette(app)
						app_mark_dirty(app)
						app_refresh(app, true)
						draw_clip_reset(app.renderer)
						return
					}
				} else if hover && app.mouse_clicked && !app.click_consumed && f32(app.mouse_y) >= list_top && f32(app.mouse_y) < list_bottom {
					app.click_consumed = true
					app.drag_payload = config.action_plugin(p.manifest.id, a.id)
					app.drag_label = a.name
					app.drag_icon = len(a.icon) > 0 ? a.icon : "puzzle"
					app.drag_style = len(a.default_style) > 0 ? a.default_style : "icon_label"
					app.drag_row_x = px + 20
					app.drag_row_y = y
					app.drag_row_w = pw - 40
					app.drag_row_h = row_h
					app.drag_from = -1
					app.drag_is_payload = true
					app.dragging = true
					if !app.mouse_down { app.palette_click_pending = true }
				}
				y += row_h + 4
			}
		}
	}
	}
	app.palette_content_h = y + app.palette_scroll - list_top + 18
	draw_clip_reset(app.renderer)
	visible := list_bottom - list_top
	if app.palette_row_count > 0 {
		app.palette_focus = clamp(app.palette_focus, 0, app.palette_row_count - 1)
	} else {
		app.palette_focus = 0
	}
	if app.palette_content_h > visible {
		track_x := px + pw - 13
		draw_panel(&app.cache, track_x, list_top, 5, visible, 2, BORDER_SOFT, BORDER_SOFT)
		thumb_h := max(36, visible * visible / app.palette_content_h)
		t := clamp(app.palette_scroll / max(1, app.palette_content_h - visible), 0, 1)
		draw_panel(&app.cache, track_x, list_top + t * (visible - thumb_h), 5, thumb_h, 2, accent_tint(app, 190), accent_tint(app, 150))
	}
}

app_assign_builtin :: proc(app: ^App, kind: string) {
	key := app_selected_key(app)
	if key == nil { return }
	app_save_key_undo(app, key.index)
	app_discard_key_payload(app, key)
	// Keep direct assignment and Multi Action step creation on one action
	// mapping so a new built-in cannot diverge between the two paths.
	key.action = config.clone_action(app_step_default(app, kind))
	if kind == "multi" { app.selected_step = -1 }
	// Clone every presentation string so an owned (pasted/imported) key can
	// remain safely deletable instead of being downgraded to borrowed.
	own := config.key_is_owned(key)
	if info, ok := builtin_info(kind); ok {
		app_set_owned_string(app, &key.label, info.label, own)
		app_set_owned_string(app, &key.icon, info.icon, own)
	}
	app_set_owned_string(app, &key.style, "icon_label", own)
	key.steps = nil
	app_finish_key_undo(app, key.index)
}

app_assign_plugin :: proc(app: ^App, p: ^plugins.Plugin, a: plugins.Plugin_Action_Info) {
	key := app_selected_key(app)
	if key == nil { return }
	app_save_key_undo(app, key.index)
	app_discard_key_payload(app, key)
	key.action = config.clone_action(config.action_plugin(p.manifest.id, a.id))
	own := config.key_is_owned(key)
	app_set_owned_string(app, &key.label, a.name, own)
	app_set_owned_string(app, &key.icon, a.icon, own)
	app_set_owned_string(app, &key.style, config.normalize_style(a.default_style), own)
	key.steps = nil
	app_finish_key_undo(app, key.index)
}

swatch_on_color :: proc(c: render.Color) -> render.Color {
	lum := (int(c.r) * 3 + int(c.g) * 6 + int(c.b)) / 10
	return lum > 145 ? render.Color{18, 20, 28, 255} : render.Color{255, 255, 255, 255}
}

ui_env_row :: proc(app: ^App, x, y, w: f32, label, value: string, ok: bool) {
	draw_text(&app.cache, label, x + UI_CARD_PAD, y + 16, 12, .Medium, TEXT_MUTED, w * 0.4)
	col := ok ? TEXT_MUTED : AMBER
	if value == "none" { col = RED }
	if !ok { draw_panel(&app.cache, x + w - UI_CARD_PAD, y + 7, 7, 7, 3, col, col) }
	draw_text(&app.cache, value, x + w - UI_CARD_PAD - 10, y + 16, 12, .SemiBold, col, w * 0.5, .Right)
}


app_reload_plugins :: proc(app: ^App) {
	// Drain settings emitted immediately before the reload; destroying the
	// host first would discard the plugin's last accepted update.
	app_apply_plugin_settings(app)
	app_drag_reset(app)
	if app.plugins != nil {
		plugins.destroy_host(app.plugins)
		app.plugins = nil
	}
	for ctx in app.active_ctx { if len(ctx) > 0 { delete(ctx) } }
	for pid in app.active_pid { if len(pid) > 0 { delete(pid) } }
	for aid in app.active_aid { if len(aid) > 0 { delete(aid) } }
	clear(&app.active_ctx)
	clear(&app.active_pid)
	clear(&app.active_aid)
	app.plugins = plugins.load_plugins(app.plugin_dir)
	app_sync_plugins(app)
	app_toast(app, fmt.tprintf("Loaded %d plugins", len(app.plugins.plugins)))
	clear_key_textures(&app.cache)
	app_render_all_device(app)
}

ui_plugins_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(840, f32(app.width) - 32)
	pcount := app.plugins != nil ? len(app.plugins.plugins) : 0
	ph: f32 = min(max(380, 180 + f32(pcount) * 104), f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Plugins", px + 28, py + 46, 22, .Bold, TEXT)
	plugin_path := app_display_path(app.plugin_dir)
	if app.plugin_dir == fmt.tprintf("%s/plugins", app.root) { plugin_path = "Bundled plugins" }
	draw_text(&app.cache, plugin_path, px + 28, py + 66, 11, .Medium, TEXT_MUTED, pw - 160)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		app.modal = .None
		app.focus = .None
	}
	if ui_button(app, px + pw - 226, py + 20, 86, 28, "Browse", "globe") {
		app.modal = .Plugin_Browser
	}
	if ui_button(app, px + pw - 136, py + 20, 80, 28, "Refresh", "refresh") {
		app_reload_plugins(app)
	}
	ui_text_field(app, .Plugin_URL, px + 24, py + 82, pw - 210, 32, app.install_url, "HTTPS git URL, archive or local folder")
	draw_text(&app.cache, "Plugins run with your user permissions. Install only from sources you trust.", px + 28, py + 124, 11, .Medium, AMBER, pw - 56)
	install_enabled := len(strings.trim_space(app.install_url)) > 0
	install_confirmed := len(app.install_confirm_url) > 0 && app.install_confirm_url == strings.trim_space(app.install_url)
	if app.install_running {
		if ui_button(app, px + pw - 176, py + 82, 152, 32, "Cancel", "close") {
			app_cancel_install_plugin(app)
		}
	} else if ui_button(app, px + pw - 176, py + 82, 152, 32, install_confirmed ? "Confirm install" : "Install", "plus", install_enabled) {
		if !install_enabled { app_toast(app, "Enter a plugin path or URL first") }
		else {
			if app.focus == .Plugin_URL { app_commit_field(app) }
			trimmed := strings.trim_space(app.install_url)
			if !install_confirmed {
				if len(app.install_confirm_url) > 0 { delete(app.install_confirm_url) }
				app.install_confirm_url = strings.clone(trimmed)
				app_toast(app, "Review the plugin, then click Confirm install")
			} else if app_start_install_plugin(app, app.install_url) {
				if len(app.install_url) > 0 { delete(app.install_url) }
				app.install_url = ""
				delete(app.install_confirm_url)
				app.install_confirm_url = ""
			}
		}
	}
	y := py + 148
	if app.plugins == nil || len(app.plugins.plugins) == 0 {
		draw_text(&app.cache, "No plugins installed.", px + 28, y + 20, 14, .Medium, TEXT_MUTED)
		draw_text(&app.cache, "Install a plugin above, or drop a folder with manifest.json into the plugin directory.", px + 28, y + 42, 11, .Medium, TEXT_DIM, pw - 56)
		return
	}
	list_top := y
	list_bottom := py + ph - 16
	content_h := f32(len(app.plugins.plugins)) * 104
	app.plugin_scroll = clamp(app.plugin_scroll, 0, max(0, content_h - (list_bottom - list_top)))
	draw_clip(app.renderer, px + 16, list_top, pw - 32, list_bottom - list_top)
	y -= app.plugin_scroll
	for p, idx in app.plugins.plugins {
		if y + 96 < list_top || y > list_bottom { y += 104; continue }
		visible := y >= list_top && y + 96 <= list_bottom
		draw_panel(&app.cache, px + 24, y, pw - 48, 96, 10, PANEL, PANEL, BORDER)
		draw_panel(&app.cache, px + 36, y + 14, 48, 48, 9, accent_fill(app, 0.14), accent_fill(app, 0.08), accent_tint(app, 55))
		picon := "puzzle"
		if strings.contains(p.manifest.id, "clock") { picon = "clock" }
		else if strings.contains(p.manifest.id, "sysmon") { picon = "cpu" }
		else if strings.contains(p.manifest.id, "lightsout") { picon = "grid" }
		else if strings.contains(p.manifest.id, "hello") { picon = "globe" }
		else if len(p.manifest.actions) > 0 && len(p.manifest.actions[0].icon) > 0 { picon = p.manifest.actions[0].icon }
		draw_icon(&app.cache, picon, px + 50, y + 28, 20, app.accent)
		pname := p.manifest.name
		if p.manifest.id == "com.elgato.hello-world" { pname = fmt.tprintf("%s (sample)", pname) }
		draw_text(&app.cache, pname, px + 100, y + 28, 16, .SemiBold, TEXT)
		draw_text(&app.cache, fmt.tprintf("%s  ·  v%s  ·  %d %s", p.manifest.id, p.manifest.version, len(p.manifest.actions), len(p.manifest.actions) == 1 ? "action" : "actions"), px + 100, y + 48, 12, .Medium, TEXT_MUTED, pw - 390)
		draw_text(&app.cache, p.manifest.description, px + 100, y + 68, 12, .Medium, TEXT_DIM, pw - 390)
		ps := plugins.plugin_status_snapshot(p)
		running := ps.running
		failed := !running && len(ps.last_error) > 0
		status := running ? "RUNNING" : failed ? "FAILED" : "NOT STARTED"
		scol := running ? GREEN : failed ? render.Color{224, 110, 100, 255} : TEXT_DIM
		draw_panel(&app.cache, px + pw - 144, y + 16, 96, 24, 11, PANEL_2, PANEL_2, BORDER)
		draw_text(&app.cache, status, px + pw - 96, y + 32, 11, .Bold, scol, 0, .Center)
		if failed {
			draw_text(&app.cache, ps.last_error, px + 100, y + 84, 11, .Medium, render.Color{224, 120, 110, 255}, pw - 390)
		}
		if visible {
			if !running && ui_button(app, px + pw - 306, y + 60, 84, 30, "Start", "play") {
				if plugins.plugin_start(app.plugins, p.manifest.id) {
					app_toast(app, fmt.tprintf("Started %s", p.manifest.name))
				} else {
					app_toast_error(app, fmt.tprintf("Could not start %s; see Info for the log", p.manifest.name))
				}
			}
			if ui_button(app, px + pw - 212, y + 60, 84, 30, "Info", "info") {
				app.plugin_info_idx = idx
				app.modal = .Plugin_Info
			}
			if ui_button(app, px + pw - 120, y + 60, 88, 30, "Remove", "trash") {
				app.pending_remove_plugin = idx
				app.modal = .Delete_Plugin
			}
		}
		plugins.plugin_status_destroy(&ps)
		y += 104
	}
	draw_clip_reset(app.renderer)
	list_h := list_bottom - list_top
	if content_h > list_h {
		thumb_h := max(36, list_h * list_h / content_h)
		thumb_y := list_top + (list_h - thumb_h) * (app.plugin_scroll / max(1, content_h - list_h))
		draw_panel(&app.cache, px + pw - 10, list_top, 5, list_h, 2, BORDER, BORDER)
		draw_panel(&app.cache, px + pw - 10, thumb_y, 5, thumb_h, 2, accent_tint(app, 190), accent_tint(app, 150))
	}
}

ui_plugin_browser_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(720, f32(app.width) - 32)
	ph: f32 = min(560, f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Plugin library", px + 28, py + 44, 22, .Bold, TEXT)
	draw_text(&app.cache, "Known Stream Deck sources. Download a plugin, then install it from Plugins › Install.", px + 28, py + 64, 11, .Medium, TEXT_MUTED, pw - 56)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		app.modal = .Plugins
	}
	repos := [4][2]string{
		{"Elgato Marketplace", "https://marketplace.elgato.com/stream-deck/plugins"},
		{"Elgato plugin samples", "https://github.com/elgatosf/streamdeck-plugin-samples"},
		{"Elgato Stream Deck SDK", "https://github.com/elgatosf/streamdeck"},
		{"GitHub community search", "https://github.com/search?q=streamdeck+plugin&type=repositories"},
	}
	desc := [4]string{
		"Official catalogue. Browse, sign in and download plugins from Elgato.",
		"Official Hello World, Lights Out and layout samples.",
		"SDK docs, CLI and templates for building plugins.",
		"Community repositories; review the source before installing.",
	}
	y := py + 82
	for repo, i in repos {
		draw_panel(&app.cache, px + 20, y, pw - 40, 74, 10, PANEL, PANEL, BORDER)
		draw_text(&app.cache, repo[0], px + 38, y + 20, 14, .SemiBold, TEXT, pw - 200)
		draw_text(&app.cache, repo[1], px + 38, y + 37, 11, .Medium, TEXT_MUTED, pw - 190)
		draw_text(&app.cache, desc[i], px + 38, y + 55, 11, .Medium, TEXT_DIM, pw - 190)
		if ui_button(app, px + pw - 140, y + 21, 104, 30, "Open", "globe") {
			if actions.open_external(repo[1]) { app_toast(app, "Opened in your browser") } else { app_toast_error(app, "Could not open a browser") }
		}
		y += 84
	}
	draw_text(&app.cache, "Marketplace downloads may require the official Stream Deck app. GitHub samples can be zipped and installed here.", px + 28, py + ph - 48, 11, .Medium, TEXT_DIM, pw - 190)
	if ui_button(app, px + pw - 140, py + ph - 64, 112, 34, "Close", "check", true) {
		app.modal = .Plugins
	}
}

ui_plugin_info_modal :: proc(app: ^App) {
	if app.plugins == nil || app.plugin_info_idx < 0 || app.plugin_info_idx >= len(app.plugins.plugins) {
		app.modal = .Plugins
		return
	}
	p := app.plugins.plugins[app.plugin_info_idx]
	ps := plugins.plugin_status_snapshot(p)
	defer plugins.plugin_status_destroy(&ps)
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = 600
	ph: f32 = min(640, f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, p.manifest.name, px + 28, py + 48, 22, .Bold, TEXT, pw - 90)
	draw_text(&app.cache, fmt.tprintf("%s  ·  v%s", p.manifest.id, p.manifest.version), px + 28, py + 68, 11, .Medium, TEXT_MUTED)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		app.modal = .Plugins
		app.plugin_info_idx = -1
	}
	y := py + 100
	ui_label(app, "DETAILS", px + 28, y)
	y += 14
	runtime := "Native JSON"
	if len(p.manifest.command) > 0 {
		for part in p.manifest.command {
			if strings.contains(part, "elgato_bridge.py") { runtime = "Elgato SDK bridge"; break }
		}
	}
	details := [6][2]string{
		{"Author", len(p.manifest.author) > 0 ? p.manifest.author : "Unknown"},
		{"Runtime", runtime},
		{"Directory", p.dir},
		{"Log", plugins.plugin_log_path(p)},
		{"Status", ps.running ? "Running" : (len(ps.last_error) > 0 ? "Failed" : "Ready (starts on first use)")},
		{"Error", len(ps.last_error) > 0 ? ps.last_error : "None"},
	}
	for row in details {
		draw_text(&app.cache, row[0], px + 28, y + 4, 11, .Medium, TEXT_MUTED, 110)
		draw_text(&app.cache, row[1], px + 150, y + 4, 11, .Medium, TEXT, pw - 178)
		y += 26
	}
	y += 8
	ui_label(app, "ACTIONS", px + 28, y)
	y += 14
	if len(p.manifest.actions) == 0 {
		draw_text(&app.cache, "This plugin declares no actions.", px + 28, y + 14, 11, .Medium, TEXT_DIM)
	} else {
		shown := 0
		max_rows := int((py + ph - 78 - y) / 28)
		if max_rows < 1 { max_rows = 1 }
		for a in p.manifest.actions {
			if shown >= max_rows { break }
			draw_text(&app.cache, a.name, px + 28, y + 14, 12, .SemiBold, TEXT)
			draw_text(&app.cache, a.description, px + 170, y + 14, 11, .Medium, TEXT_MUTED, pw - 198)
			y += 28
			shown += 1
		}
		if len(p.manifest.actions) > shown {
			draw_text(&app.cache, fmt.tprintf("… and %d more actions", len(p.manifest.actions) - shown), px + 28, y + 14, 11, .Medium, TEXT_DIM)
		}
	}
	fy := py + ph - 58
	draw_line(app.renderer, px + 24, fy - 14, px + pw - 24, fy - 14, BORDER_SOFT)
	if ui_button(app, px + 24, fy, 132, 36, "Copy report", "info") {
		text := fmt.tprintf("Starkad plugin report\nName: %s\nID: %s\nVersion: %s\nRuntime: %s\nDirectory: %s\nLog: %s\nStatus: %s\nError: %s\nActions: %d\nPresets: %d", p.manifest.name, p.manifest.id, p.manifest.version, runtime, p.dir, plugins.plugin_log_path(p), ps.running ? "Running" : (len(ps.last_error) > 0 ? "Failed" : "Ready (starts on first use)"), len(ps.last_error) > 0 ? ps.last_error : "None", len(p.manifest.actions), len(p.manifest.presets))
		cs := strings.clone_to_cstring(text)
		_ = sdl2.SetClipboardText(cs)
		delete(cs)
		app_toast(app, "Plugin report copied")
	}
	if ui_button(app, px + 164, fy, 100, 36, "Start", "play") {
		if plugins.plugin_start(app.plugins, p.manifest.id) {
			app_toast(app, fmt.tprintf("%s started", p.manifest.name))
		} else {
			fresh := plugins.plugin_status_snapshot(p)
			app_toast_error(app, len(fresh.last_error) > 0 ? fresh.last_error : "Plugin could not start")
			plugins.plugin_status_destroy(&fresh)
		}
	}
	if ui_button(app, px + 274, fy, 110, 36, "Remove", "trash", false, true) {
		app.pending_remove_plugin = app.plugin_info_idx
		app.modal = .Delete_Plugin
	}
	if ui_button(app, px + pw - 128, fy, 104, 36, "Close", "check", true) {
		app.modal = .Plugins
		app.plugin_info_idx = -1
	}
}

ui_delete_plugin_modal :: proc(app: ^App) {
	if app.plugins == nil || app.pending_remove_plugin < 0 || app.pending_remove_plugin >= len(app.plugins.plugins) {
		app.modal = .Plugins
		return
	}
	p := app.plugins.plugins[app.pending_remove_plugin]
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = 520
	ph: f32 = 260
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 18, 140)
	draw_panel(&app.cache, px, py, pw, ph, 18, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Remove this plugin?", px + 28, py + 48, 20, .Bold, TEXT)
	draw_text(&app.cache, p.manifest.name, px + 28, py + 74, 14, .SemiBold, TEXT)
	draw_text(&app.cache, p.dir, px + 28, py + 96, 11, .Medium, TEXT_MUTED, pw - 56)
	draw_text(&app.cache, "The plugin directory and its files are deleted. Keys that use this plugin will stop working.", px + 28, py + 126, 11, .Medium, TEXT_DIM, pw - 56)
	if ui_button(app, px + 28, py + ph - 58, 130, 36, "Cancel", "") {
		app.modal = .Plugins
		app.pending_remove_plugin = -1
	}
	if ui_button(app, px + pw - 178, py + ph - 58, 150, 36, "Remove plugin", "trash", false, true) {
		ok, msg := app_remove_plugin(app, app.pending_remove_plugin)
		app_toast(app, msg)
		app.pending_remove_plugin = -1
		if ok {
			app.plugin_info_idx = -1
			app.modal = .Plugins
		}
	}
}

ui_new_page_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = 480
	ph: f32 = 240
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 18, 140)
	draw_panel(&app.cache, px, py, pw, ph, 18, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "New page", px + 26, py + 40, 18, .Bold, TEXT)
	draw_text(&app.cache, "Create a fresh page with 15 empty keys.", px + 26, py + 58, 11, .Medium, TEXT_MUTED)
	ui_text_field(app, .New_Page, px + 26, py + 86, pw - 52, 36, "", "Page name")
	if ui_button(app, px + 26, py + ph - 56, (pw - 60) * 0.5, 34, "Create", "plus", true) {
		app_create_page(app)
	}
	if ui_button(app, px + 26 + (pw - 60) * 0.52, py + ph - 56, (pw - 60) * 0.48, 34, "Cancel", "") {
		app.modal = .None
		app.focus = .None
		sdl2.StopTextInput()
	}
}

app_create_page :: proc(app: ^App) {
	prof := app_profile(app)
	if prof == nil { return }
	name := strings.trim_space(string(app.text_buf[:]))
	if len(name) == 0 { name = fmt.tprintf("Page %d", len(prof.pages) + 1) }
	pages := make([]config.Page, len(prof.pages) + 1)
	copy(pages, prof.pages)
	count := app_key_count(app)
	if count < 15 { count = 15 }
	keys := make([]config.Key, count)
	for i in 0 ..< count { keys[i] = config.clone_key(config.empty_key(i)) }
	id := fmt.tprintf("page-%d", time.time_to_unix_nano(time.now()))
	pages[len(prof.pages)] = config.Page{id = strings.clone(id), name = strings.clone(name), keys = keys}
	prof.pages = pages
	app.page_idx = len(pages) - 1
	app_clear_selection(app)
	app.modal = .None
	app.focus = .None
	sdl2.StopTextInput()
	app_refresh(app, true)
	app_mark_dirty(app)
}

app_add_profile :: proc(app: ^App) {
	profiles := make([]config.Profile, len(app.cfg.profiles) + 1)
	copy(profiles, app.cfg.profiles)
	count := app_key_count(app)
	if count < 15 { count = 15 }
	keys := make([]config.Key, count)
	for i in 0 ..< count { keys[i] = config.clone_key(config.empty_key(i)) }
	page := config.Page{id = strings.clone("main"), name = strings.clone("Main"), keys = keys}
	pages := make([]config.Page, 1)
	pages[0] = page
	id := fmt.tprintf("profile-%d", time.time_to_unix_nano(time.now()))
	profiles[len(app.cfg.profiles)] = config.Profile{id = strings.clone(id), name = strings.clone(fmt.tprintf("Profile %d", len(app.cfg.profiles) + 1)), pages = pages}
	app.cfg.profiles = profiles
	app.profile_idx = len(profiles) - 1
	app.page_idx = 0
	app_clear_selection(app)
	app_remember_profile(app)
	app_refresh(app, true)
	app_mark_dirty(app)
}

ui_delete_page_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = 440
	ph: f32 = 220
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 18, 140)
	draw_panel(&app.cache, px, py, pw, ph, 18, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Delete this page?", px + 26, py + 44, 18, .Bold, TEXT)
	draw_text(&app.cache, "Keys on the page are removed. Actions that switch to it are cleared.", px + 26, py + 66, 11, .Medium, TEXT_MUTED, pw - 52)
	if ui_button(app, px + 26, py + ph - 56, (pw - 60) * 0.5, 34, "Cancel", "") {
		app.modal = .None
	}
	if ui_button(app, px + 26 + (pw - 60) * 0.52, py + ph - 56, (pw - 60) * 0.48, 34, "Delete", "trash", false, true) {
		app_delete_page(app, app.pending_delete_page)
		app.modal = .None
	}
}

ui_delete_profile_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = 440
	ph: f32 = 220
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 18, 140)
	draw_panel(&app.cache, px, py, pw, ph, 18, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Delete this profile?", px + 26, py + 44, 18, .Bold, TEXT)
	draw_text(&app.cache, "All pages in this profile are removed. Switch-profile actions are cleared.", px + 26, py + 66, 11, .Medium, TEXT_MUTED, pw - 52)
	if ui_button(app, px + 26, py + ph - 56, (pw - 60) * 0.5, 34, "Cancel", "") {
		app.modal = .None
	}
	if ui_button(app, px + 26 + (pw - 60) * 0.52, py + ph - 56, (pw - 60) * 0.48, 34, "Delete", "trash", false, true) {
		app_delete_profile(app, app.pending_delete_profile)
		app.modal = .None
	}
}

app_clear_navigation_action :: proc(app: ^App, a: ^config.Action, kind, deleted_id: string, owned: bool) -> bool {
	if a == nil { return false }
	if a.kind == kind {
		if (kind == "page" && a.page_id == deleted_id) || (kind == "profile" && a.profile_id == deleted_id) {
			old := a^
			a^ = config.clone_action(config.empty_action())
			if owned {
				app_action_clear_owner(app, &old)
				app_defer_action(app, old)
			}
			return true
		}
	}
	changed := false
	if a.kind == "multi" {
		for &step in a.steps {
			if app_clear_navigation_action(app, &step, kind, deleted_id, owned) { changed = true }
		}
	}
	return changed
}

app_clear_navigation_key :: proc(app: ^App, k: ^config.Key, kind, deleted_id: string) {
	if k == nil { return }
	owned := config.key_is_owned(k)
	_ = app_clear_navigation_action(app, &k.action, kind, deleted_id, owned)
	for &step in k.steps {
		_ = app_clear_navigation_action(app, &step.action, kind, deleted_id, owned)
	}
}

app_clear_page_owners :: proc(app: ^App, pages: []config.Page) {
	for &pg in pages {
		for &k in pg.keys {
			app_action_clear_owner(app, &k.action)
			for &st in k.steps { app_action_clear_owner(app, &st.action) }
		}
	}
}

app_delete_profile :: proc(app: ^App, idx: int) {
	app_clear_key_undo(app)
	if len(app.cfg.profiles) <= 1 || idx < 0 || idx >= len(app.cfg.profiles) { return }
	deleted_id := strings.clone(app.cfg.profiles[idx].id)
	defer delete(deleted_id)
	removed_profile := app.cfg.profiles[idx]
	app_cancel_pending_prefix(app, fmt.tprintf("%s/", deleted_id))
	profiles := make([]config.Profile, len(app.cfg.profiles) - 1)
	j := 0
	for p, i in app.cfg.profiles {
		if i == idx { continue }
		profiles[j] = p
		j += 1
	}
	app_stop_state_commands(app)
	app.cfg.profiles = profiles
	for &p in app.cfg.profiles {
		for &pg in p.pages {
			for &k in pg.keys {
				app_clear_navigation_key(app, &k, "profile", deleted_id)
			}
		}
	}
	for &t in app.cfg.triggers {
		owned := app_action_is_owned(app, &t.actions[0])
		for &a in t.actions { _ = app_clear_navigation_action(app, &a, "profile", deleted_id, owned) }
	}
	app.profile_idx = clamp(idx, 0, len(app.cfg.profiles) - 1)
	app.page_idx = 0
	app_reset_key_steps(app)
	app_clear_selection(app)
	app_remember_profile(app)
	app_clear_page_owners(app, removed_profile.pages)
	app_free_profile_tree(&removed_profile)
	app_refresh(app, true)
	app_mark_dirty(app)
	app_toast(app, "Profile deleted")
}

app_delete_page :: proc(app: ^App, idx: int) {
	app_clear_key_undo(app)
	prof := app_profile(app)
	if prof == nil || len(prof.pages) <= 1 || idx < 0 || idx >= len(prof.pages) { return }
	deleted_id := prof.pages[idx].id
	removed_page := prof.pages[idx]
	for &pg in prof.pages {
		for &k in pg.keys {
			app_clear_navigation_key(app, &k, "page", deleted_id)
		}
	}
	for &t in app.cfg.triggers {
		owned := len(t.actions) > 0 && app_action_is_owned(app, &t.actions[0])
		for &a in t.actions { _ = app_clear_navigation_action(app, &a, "page", deleted_id, owned) }
	}
	app_clear_key_undo(app)
	pages := make([]config.Page, len(prof.pages) - 1)
	j := 0
	for page, i in prof.pages {
		if i == idx { continue }
		pages[j] = page
		j += 1
	}
	app_stop_state_commands(app)
	app_cancel_pending_prefix(app, fmt.tprintf("%s/%s/", prof.id, deleted_id))
	prof.pages = pages
	app_clear_page_owners(app, []config.Page{removed_page})
	app_free_import_page(&removed_page)
	if app.page_idx >= len(pages) { app.page_idx = len(pages) - 1 }
	app_reset_key_steps(app)
	app_clear_selection(app)
	app_refresh(app, true)
	app_mark_dirty(app)
	app_toast(app, "Page deleted")
}

ui_icon_picker_modal :: proc(app: ^App) {
	key := app_selected_key(app)
	if key == nil {
		app.modal = .None
		return
	}
	step := app.icon_picker_step ? app_key_step_ptr(app, key) : nil
	if app.icon_picker_step && step == nil { app.icon_picker_step = false }
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = 520
	picker_rows := (len(render.KNOWN_ICONS) - 1 + 9) / 10
	ph: f32 = max(380, 86 + f32(picker_rows) * 44 + 56)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 18, 140)
	draw_panel(&app.cache, px, py, pw, ph, 18, PANEL_2, PANEL, BORDER)
	picker_title := app.icon_picker_step ? "Step icon" : (app.icon_picker_on ? "On-state icon" : "Key icon")
	draw_text(&app.cache, picker_title, px + 24, py + 42, 20, .Bold, TEXT)
	draw_text(&app.cache, app.icon_picker_step ? "Shown while this step is active." : (app.icon_picker_on ? "Shown while the selected state is active." : "Shown on the key normally."), px + 24, py + 62, 11, .Medium, TEXT_MUTED)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		app.modal = .None
		app.icon_picker_step = false
	}
	icons := render.KNOWN_ICONS[:]
	cell: f32 = 38
	gap: f32 = 6
	cols := 10
	drawn := 0
	for name in icons {
		if name == "empty" { continue }
		i := drawn
		drawn += 1
		col := i % cols
		row := i / cols
		bx := px + 24 + f32(col) * (cell + gap)
		by := py + 86 + f32(row) * (cell + gap)
		active := (app.icon_picker_step ? step.icon : (app.icon_picker_on ? key.icon_on : key.icon)) == name
		if active {
			draw_panel(&app.cache, bx, by, cell, cell, 8, accent_fill(app, 0.20), accent_fill(app, 0.12), app.accent)
		} else if ui_hover(app, bx, by, cell, cell) {
			draw_panel(&app.cache, bx, by, cell, cell, 8, PANEL_3, PANEL_2)
		}
		draw_icon(&app.cache, name, bx + 10, by + 10, 18, active ? WHITE : TEXT_MUTED)
		if ui_click(app, bx, by, cell, cell) {
			owned := key != nil && config.key_is_owned(key)
			if app.icon_picker_step && step != nil { app_set_owned_string(app, &step.icon, name, owned) } else if app.icon_picker_on && key != nil { app_set_owned_string(app, &key.icon_on, name, owned) } else if key != nil { app_set_owned_string(app, &key.icon, name, owned) }
			app_mark_dirty(app)
			app.modal = .None
			app.icon_picker_step = false
		}
	}
	if ui_button(app, px + 24, py + ph - 54, 98, 34, "Default", "dot") {
		owned := key != nil && config.key_is_owned(key)
		if app.icon_picker_step && step != nil { app_set_owned_string(app, &step.icon, "", owned) } else if app.icon_picker_on && key != nil { app_set_owned_string(app, &key.icon_on, "", owned) } else if key != nil { app_set_owned_string(app, &key.icon, "", owned) }
		app_mark_dirty(app)
		app.modal = .None
		app.icon_picker_step = false
	}
}


ui_screensaver_preview_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 185}, render.Color{0, 0, 0, 185})
	dw := app.preview_w > 0 ? f32(app.preview_w) : 360
	dh := app.preview_h > 0 ? f32(app.preview_h) : 216
	max_w := min(920, f32(app.width) - 80)
	max_h := min(560, f32(app.height) - 190)
	scale := min(max_w / dw, max_h / dh)
	iw := dw * scale
	ih := dh * scale
	pw := iw + 56
	ph := ih + 150
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 150)
	draw_panel(&app.cache, px, py, pw, ph, 16, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Screensaver preview", px + 28, py + 38, 20, .Bold, TEXT)
	mode := app.cfg.settings.screensaver_mode == "slideshow" ? "Slideshow" : (app.cfg.settings.screensaver_mode == "video" ? "Video" : "Image / GIF")
	source := app.cfg.settings.screensaver_source
	base := source
	if cut := strings.last_index_byte(source, '/'); cut >= 0 { base = source[cut + 1:] }
	draw_text(&app.cache, fmt.tprintf("%s · %s", mode, base), px + 28, py + 57, 11, .Medium, TEXT_MUTED, pw - 100)
	if ui_icon_button(app, px + pw - 48, py + 18, 28, "close") {
		app_preview_close(app)
	}
	if app.preview_tex != nil {
		draw_texture(app.renderer, app.preview_tex, px + 28, py + 78, iw, ih)
		cols, rows, kw, kh, gap_x, gap_y, virtual_w, virtual_h := app_screen_layout(app)
		if virtual_w <= 0 || virtual_h <= 0 {
			cols, rows = 5, 3
			kw, kh = 72, 72
			gap_x, gap_y = 0, 0
			virtual_w, virtual_h = cols * kw, rows * kh
		}
		// The composed texture is continuous through the virtual gap bands. Mask
		// those bands in the preview so the physical key faces are visible.
		for c in 0 ..< cols - 1 {
			gap_l := px + 28 + iw * f32(c * (kw + gap_x) + kw) / f32(virtual_w)
			gap_w := iw * f32(gap_x) / f32(virtual_w)
			if gap_x > 0 {
				draw_panel(&app.cache, gap_l, py + 78, gap_w, ih, 0, render.BLACK, render.BLACK)
			}
		}
		for r in 0 ..< rows - 1 {
			gap_t := py + 78 + ih * f32(r * (kh + gap_y) + kh) / f32(virtual_h)
			gap_h := ih * f32(gap_y) / f32(virtual_h)
			if gap_y > 0 {
				draw_panel(&app.cache, px + 28, gap_t, iw, gap_h, 0, render.BLACK, render.BLACK)
			}
		}
		// Do not draw a white grid or a white frame over the artwork. In bezel
		// mode the masked gap bands already show the physical key boundaries; in
		// gapless mode the preview shows the actual continuous composition.
	} else {
		label := app.cfg.settings.screensaver_mode == "video" ? "Starting video…" : "No preview frame available."
		draw_text(&app.cache, label, px + 28, py + 100, 12, .Medium, AMBER)
	}
	draw_text(&app.cache, "Esc or close returns to Settings.", px + 28, py + ph - 22, 11, .Medium, TEXT_DIM)
}

trigger_subheading :: proc(app: ^App, text: string, x, y: f32) {
	ui_label(app, text, x, y)
}

trigger_event_label :: proc(e: string) -> string {
	switch e {
	case "interval": return "Every interval"
	case "var_change": return "Variable changes"
	case "focus": return "App focus changes"
	case "device": return "Deck connects or disconnects"
	case "key_hold": return "Key held"
	case "key_double": return "Key double-tapped"
	}
	return e
}

ui_triggers_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(820, f32(app.width) - 32)
	ph: f32 = len(app.cfg.triggers) == 0 ? min(320, f32(app.height) - 32) : min(690, f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Triggers", px + 28, py + 44, 22, .Bold, TEXT)
	draw_text(&app.cache, "Run an action list from a timer, variable, focus change, deck event or key gesture.", px + 28, py + 64, 11, .Medium, TEXT_MUTED)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		if app.focus != .None { app_commit_field(app) }
		app.modal = app.trigger_return_settings ? .Settings : .None
		app.trigger_return_settings = false
		app.focus = .None
		sdl2.StopTextInput()
	}
	if len(app.cfg.triggers) > 0 && ui_button(app, px + pw - 190, py + 82, 132, 32, "Add trigger", "plus") {
		app_add_trigger(app)
	}
	app.trigger_scroll = clamp(app.trigger_scroll, 0, max(0, f32(len(app.cfg.triggers)) * 58 - (ph - 148)))
	list_x := px + 24
	list_top := py + 128
	list_w: f32 = 280
	list_h := ph - 148
	app.trigger_edit_scroll = clamp(app.trigger_edit_scroll, 0, max(0, app.trigger_edit_content_h - list_h))
	list_y := list_top - app.trigger_scroll
	if len(app.cfg.triggers) == 0 {
		draw_panel(&app.cache, px + 24, list_top, pw - 48, 106, 12, PANEL, PANEL_2, BORDER)
		draw_icon(&app.cache, "bolt", px + 44, list_top + 28, 22, app.accent)
		draw_text(&app.cache, "No triggers yet", px + 80, list_top + 38, 14, .Bold, TEXT)
		draw_text(&app.cache, "Run actions on a timer, variable, focus change, deck event or key gesture.", px + 80, list_top + 58, 11, .Medium, TEXT_MUTED, pw - 300)
		if ui_button(app, px + pw - 172, list_top + 44, 132, 30, "Add trigger", "plus", true) { app_add_trigger(app) }
	} else {
		draw_clip(app.renderer, list_x, list_top, list_w, list_h)
		app.clip_active = true
		app.clip_x = list_x; app.clip_y = list_top; app.clip_w = list_w; app.clip_h = list_h
		for &t, i in app.cfg.triggers {
			ry := list_y + f32(i) * 58
			if ry + 52 < list_top || ry > list_top + list_h { continue }
			sel := app.selected_trigger == i
			draw_panel(&app.cache, list_x, ry, list_w, 50, 8, sel ? accent_fill(app, 0.18) : PANEL, sel ? accent_fill(app, 0.10) : PANEL_2, sel ? app.accent : BORDER)
			draw_text(&app.cache, t.name, list_x + 12, ry + 21, 12, .SemiBold, TEXT, list_w - 44)
			draw_text(&app.cache, trigger_event_label(t.event), list_x + 12, ry + 38, 10, .Medium, t.enabled ? TEXT_MUTED : TEXT_DIM, list_w - 44)
			if !t.enabled { draw_text(&app.cache, "off", list_x + list_w - 34, ry + 21, 10, .SemiBold, TEXT_DIM) }
			if ui_click(app, list_x, ry, list_w - 40, 50) {
				app_commit_field(app)
				app.focus = .None
				sdl2.StopTextInput()
				app.selected_trigger = i
				app.trigger_edit_scroll = 0
			}
			if ui_icon_button(app, list_x + list_w - 30, ry + 12, 24, "trash") {
				app_delete_trigger(app, i)
				break
			}
		}
		draw_clip_reset(app.renderer)
		app.clip_active = false
	}
	rx := px + 328
	rw := pw - 352
	if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
		t := &app.cfg.triggers[app.selected_trigger]
		draw_clip(app.renderer, rx - 4, list_top, rw + 8, list_h)
		app.clip_active = true
		app.clip_x = rx - 4; app.clip_y = list_top; app.clip_w = rw + 8; app.clip_h = list_h
		yy := list_top + 14 - app.trigger_edit_scroll
		trigger_subheading(app, "NAME", rx, yy)
		yy += 8
		ui_text_field(app, .Trigger_Name, rx, yy, rw, 32, t.name, "Trigger name")
		yy += 42
		if ui_toggle(app, rx, yy, rw, 32, "Enabled", t.enabled) {
			t.enabled = !t.enabled
			if t.enabled && t.event == "interval" {
				app.trigger_next[app.selected_trigger] = app_now() + f64(t.interval_ms) / 1000.0
			}
			app_mark_dirty(app)
		}
		yy += 56
		trigger_subheading(app, "EVENT", rx, yy)
		yy += 8
		events := []string{"interval", "var_change", "focus", "device", "key_hold", "key_double"}
		eidx := 0
		for e, i in events { if e == t.event { eidx = i } }
		ne := ui_segmented(app, rx, yy, rw, 30, []string{"Interval", "Variable", "Focus", "Deck", "Hold", "Double"}, eidx)
		if ne != eidx {
			app_set_owned_string(app, &t.event, events[ne], true)
			if t.event != "var_change" {
				app_set_owned_string(app, &t.variable, "", true)
				app_set_owned_string(app, &t.value, "", true)
			}
			if t.event == "key_hold" {
				if t.interval_ms < 250 || t.interval_ms > 10000 { t.interval_ms = 600 }
			} else if t.event == "interval" {
				if t.interval_ms < 1000 || t.interval_ms > 86400000 { t.interval_ms = 60000 }
			}
			app.trigger_edit_scroll = 0
			app_reset_trigger_runtime(app)
			app_mark_dirty(app)
		}
		yy += 52
		if t.event == "key_hold" || t.event == "key_double" {
			trigger_subheading(app, "KEY INDEX", rx, yy)
			yy += 8
			ui_text_field(app, .Trigger_Key, rx, yy, 120, 32, fmt.tprintf("%d", t.key_index + 1), "1")
			draw_text(&app.cache, "Matches the KEY number in the inspector.", rx + 136, yy + 20, 11, .Medium, TEXT_DIM, rw - 136)
			yy += 54
			if t.event == "key_hold" {
				trigger_subheading(app, "HOLD (MILLISECONDS)", rx, yy)
				yy += 8
				ui_text_field(app, .Trigger_Interval, rx, yy, 120, 32, fmt.tprintf("%d", t.interval_ms), "600")
				draw_text(&app.cache, "Leave the key's normal action empty for hold-only.", rx + 136, yy + 20, 11, .Medium, TEXT_DIM, rw - 136)
				yy += 54
				trigger_subheading(app, "REPEAT (MILLISECONDS, 0 = OFF)", rx, yy)
				yy += 8
				ui_text_field(app, .Trigger_Repeat, rx, yy, 120, 32, fmt.tprintf("%d", t.repeat_ms), "0")
				draw_text(&app.cache, "Repeats while held; 0 fires once, minimum 100 ms.", rx + 136, yy + 20, 11, .Medium, TEXT_DIM, rw - 136)
				yy += 54
			}
		} else if t.event == "interval" {
			trigger_subheading(app, "INTERVAL (SECONDS)", rx, yy)
			yy += 8
			ui_text_field(app, .Trigger_Interval, rx, yy, rw, 32, fmt.tprintf("%d", max(1, t.interval_ms / 1000)), "60")
			yy += 54
		} else if t.event == "var_change" {
			trigger_subheading(app, "VARIABLE", rx, yy)
			yy += 8
			ui_text_field(app, .Trigger_Variable, rx, yy, rw, 32, t.variable, "Variable name, e.g. page.name")
			yy += 54
			trigger_subheading(app, "VALUE", rx, yy)
			yy += 8
			ui_text_field(app, .Trigger_Value, rx, yy, rw, 32, t.value, "Value; empty = any change")
			yy += 54
			if len(strings.trim_space(t.variable)) == 0 || !vars.valid_name(strings.trim_space(t.variable)) {
				draw_text(&app.cache, "Choose a valid variable; invalid triggers do not run.", rx, yy, 10, .Medium, AMBER, rw)
				yy += 16
			}
		} else {
			draw_text(&app.cache, "Fires whenever this event changes. No condition.", rx, yy + 16, 11, .Medium, TEXT_DIM, rw)
			yy += 38
		}
		yy += 20
		trigger_subheading(app, "ACTION", rx, yy)
		yy += 8
		a := len(t.actions) > 0 ? t.actions[0] : config.empty_action()
		draw_panel(&app.cache, rx, yy, rw, 64, 9, PANEL, PANEL_2, BORDER)
		draw_icon(&app.cache, app_action_icon_state(app, a), rx + 12, yy + 22, 18, app.accent)
		draw_text(&app.cache, app_action_name(a), rx + 42, yy + 26, 12, .SemiBold, TEXT, rw - 150)
		draw_text(&app.cache, app_action_desc(a), rx + 42, yy + 43, 10, .Medium, TEXT_MUTED, rw - 150)
		if ui_button(app, rx + rw - 88, yy + 18, 76, 28, "Change", "") {
			app_open_palette(app, .Actions)
			app.trigger_action_mode = true
			app.focus = .Search
			clear(&app.text_buf)
			clear(&app.search_buf)
			sdl2.StartTextInput()
		}
		yy += 74
		if len(t.actions) == 0 { t.actions = make([]config.Action, 1) }
		extra := ui_action_fields(app, nil, rx, yy, rw, &t.actions[0])
		yy += 74 + extra
		yy += 14
		app.trigger_edit_content_h = yy - (list_top - app.trigger_edit_scroll)
		draw_clip_reset(app.renderer)
		app.clip_active = false
		if app.trigger_edit_content_h > list_h {
			track_y := list_top
			thumb_h := max(30, list_h * list_h / app.trigger_edit_content_h)
			thumb_y := track_y + (list_h - thumb_h) * (app.trigger_edit_scroll / max(1, app.trigger_edit_content_h - list_h))
			draw_panel(&app.cache, px + pw - 10, track_y, 5, list_h, 2, BORDER, BORDER)
			draw_panel(&app.cache, px + pw - 10, thumb_y, 5, thumb_h, 2, accent_tint(app, 190), accent_tint(app, 150))
		}
	} else {
		app.trigger_edit_content_h = 0
		app.trigger_edit_scroll = 0
	}
}

ui_bundle_preview_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(520, f32(app.width) - 32)
	ph: f32 = 390
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Import bundle", px + 24, py + 42, 20, .Bold, TEXT)
	draw_text(&app.cache, "Nothing changes until Import is confirmed.", px + 24, py + 62, 11, .Medium, TEXT_MUTED)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") { app_cancel_bundle_preview(app) }

	kind := app.bundle_preview_kind == "profile" ? "Profile bundle" : "Page bundle"
	draw_text(&app.cache, kind, px + 24, py + 104, 10, .SemiBold, app.accent)
	draw_text(&app.cache, app.bundle_preview_name, px + 24, py + 132, 16, .Bold, TEXT, pw - 48)
	stats := app.bundle_preview_kind == "profile" ? fmt.tprintf("%d page(s) · %d key(s)", app.bundle_preview_pages, app.bundle_preview_keys) : fmt.tprintf("%d key(s)", app.bundle_preview_keys)
	draw_text(&app.cache, stats, px + 24, py + 154, 11, .Medium, TEXT_DIM)
	draw_text(&app.cache, app.bundle_preview_kind == "profile" ? "A new profile with its pages will be added." : "A new page will be added to the active profile.", px + 24, py + 190, 11, .Medium, TEXT_MUTED, pw - 48)
	draw_text(&app.cache, "Validated before applying: actions, key indexes, steps and page targets.", px + 24, py + 210, 10, .Medium, TEXT_DIM, pw - 48)
	if app.bundle_preview_commands + app.bundle_preview_hotkeys + app.bundle_preview_text > 0 {
		draw_text(&app.cache, fmt.tprintf("Contains %d command(s), %d hotkey(s), %d text action(s).", app.bundle_preview_commands, app.bundle_preview_hotkeys, app.bundle_preview_text), px + 24, py + 234, 11, .SemiBold, render.Color{255, 190, 120, 255}, pw - 48)
		draw_text(&app.cache, "Imported actions run with your user privileges when pressed.", px + 24, py + 252, 10, .Medium, TEXT_MUTED, pw - 48)
	}

	if ui_button(app, px + 24, py + ph - 56, 132, 36, "Cancel", "") { app_cancel_bundle_preview(app) }
	if ui_button(app, px + pw - 156, py + ph - 56, 132, 36, "Import", "download") { _ = app_apply_bundle_preview(app) }
}
