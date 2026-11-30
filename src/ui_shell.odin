package main

import "core:fmt"
import "core:math"
import "vendor:sdl2"
import "starkad:config"
import "starkad:device"
import "starkad:render"

accent_tint :: proc(app: ^App, a: u8) -> render.Color {
	return render.Color{app.accent.r, app.accent.g, app.accent.b, a}
}

accent_fill :: proc(app: ^App, t: f32) -> render.Color {
	return render.color_lerp(PANEL, app.accent, t)
}

// Keys actually shown for this page given the connected deck.
page_visible_keys :: proc(app: ^App, page: ^config.Page) -> int {
	kc := app_key_count(app)
	return min(len(page.keys), kc)
}

ui_hover :: proc(app: ^App, x, y, w, h: f32) -> bool {
	if app.modal != .None && !app.modal_layer {
		return false
	}
	return f32(app.mouse_x) >= x && f32(app.mouse_x) < x + w && f32(app.mouse_y) >= y && f32(app.mouse_y) < y + h
}

ui_click :: proc(app: ^App, x, y, w, h: f32) -> bool {
	if !app.mouse_clicked || app.click_consumed {
		return false
	}
	if app.modal != .None && !app.modal_layer {
		return false
	}
	if !ui_in_clip(app) { return false }
	if ui_hover(app, x, y, w, h) {
		app.click_consumed = true
		return true
	}
	return false
}

ui_in_clip :: proc(app: ^App) -> bool {
	if !app.clip_active { return true }
	cx := f32(app.mouse_x)
	cy := f32(app.mouse_y)
	return cx >= app.clip_x && cy >= app.clip_y && cx <= app.clip_x + app.clip_w && cy <= app.clip_y + app.clip_h
}

on_accent :: proc(app: ^App) -> render.Color {
	c := app.accent
	r := f32(c.r) / 255.0
	g := f32(c.g) / 255.0
	b := f32(c.b) / 255.0
	r = r <= 0.03928 ? r / 12.92 : math.pow((r + 0.055) / 1.055, 2.4)
	g = g <= 0.03928 ? g / 12.92 : math.pow((g + 0.055) / 1.055, 2.4)
	b = b <= 0.03928 ? b / 12.92 : math.pow((b + 0.055) / 1.055, 2.4)
	lum := 0.2126 * r + 0.7152 * g + 0.0722 * b
	return lum > 0.28 ? render.Color{18, 20, 28, 255} : render.Color{255, 255, 255, 255}
}

ui_focus_outline :: proc(app: ^App, x, y, w, h: f32) {
	draw_panel(&app.cache, x - 2, y - 2, w + 4, h + 4, 10, render.Color{0, 0, 0, 0}, render.Color{0, 0, 0, 0}, accent_tint(app, 170))
	draw_panel(&app.cache, x - 1, y - 1, w + 2, h + 2, 9, render.Color{0, 0, 0, 0}, render.Color{0, 0, 0, 0}, accent_tint(app, 230))
}

ui_button :: proc(app: ^App, x, y, w, h: f32, label: string, icon: string, primary := false, danger := false) -> bool {
	hover := ui_hover(app, x, y, w, h)
	top, bottom, border: render.Color
	if danger {
		top = hover ? render.Color{248, 113, 113, 255} : render.Color{60, 32, 40, 255}
		bottom = hover ? render.Color{220, 80, 90, 255} : render.Color{42, 24, 32, 255}
		border = render.Color{248, 113, 113, hover ? 160 : 70}
	} else if primary {
		top = hover ? render.color_brighten(app.accent, 0.12) : app.accent
		bottom = hover ? app.accent : render.color_brighten(app.accent, -0.22)
		border = render.Color{255, 255, 255, hover ? 55 : 30}
	} else {
		top = hover ? PANEL_3 : PANEL_2
		bottom = hover ? PANEL_2 : PANEL
		border = hover ? render.Color{70, 80, 100, 255} : BORDER
	}
	draw_panel(&app.cache, x, y, w, h, 9, top, bottom, border)
	label_w := render.measure_text(label, 13, .SemiBold)
	icon_size: f32 = 16
	total := label_w + (len(icon) > 0 ? icon_size + 8 : 0)
	start := x + (w - total) * 0.5
	if len(icon) > 0 {
		draw_icon(&app.cache, icon, start, y + h * 0.5 - icon_size * 0.5, icon_size, primary ? on_accent(app) : TEXT)
		start += icon_size + 8
	}
	draw_text(&app.cache, label, start, y + h * 0.5 + 4, 13, .SemiBold, primary ? on_accent(app) : TEXT)
	return ui_click(app, x, y, w, h)
}

ui_icon_button :: proc(app: ^App, x, y, size: f32, icon: string, active := false) -> bool {
	hover := ui_hover(app, x, y, size, size)
	top := active ? app.accent : (hover ? PANEL_3 : PANEL_2)
	bottom := active ? render.color_brighten(app.accent, -0.22) : (hover ? PANEL_2 : PANEL)
	draw_panel(&app.cache, x, y, size, size, 9, top, bottom, active ? render.Color{255, 255, 255, 60} : BORDER)
	draw_icon(&app.cache, icon, x + size * 0.5 - 9, y + size * 0.5 - 9, 18, TEXT)
	return ui_click(app, x, y, size, size)
}

ui_toolbar_button :: proc(app: ^App, x, y, w: f32, icon, label: string, active := false) -> bool {
	hover := ui_hover(app, x, y, w, 36)
	top := active ? app.accent : (hover ? PANEL_3 : PANEL_2)
	bottom := active ? render.color_brighten(app.accent, -0.22) : (hover ? PANEL_2 : PANEL)
	draw_panel(&app.cache, x, y, w, 36, 9, top, bottom, active ? render.Color{255, 255, 255, 60} : BORDER)
	draw_icon(&app.cache, icon, x + 12, y + 9, 18, active ? on_accent(app) : TEXT)
	draw_text(&app.cache, label, x + 36, y + 22, 12, .SemiBold, active ? on_accent(app) : TEXT)
	return ui_click(app, x, y, w, 36)
}

set_text_buf :: proc(app: ^App, text: string) {
	clear(&app.text_buf)
	app.text_cursor = len(text)
	for i in 0 ..< len(text) {
		append(&app.text_buf, text[i])
	}
}

text_insert :: proc(app: ^App, bytes: []u8) {
	if len(bytes) == 0 { return }
	for b in bytes {
		append(&app.text_buf, 0)
		if app.text_cursor < 0 { app.text_cursor = 0 }
		if app.text_cursor > len(app.text_buf) - 1 { app.text_cursor = len(app.text_buf) - 1 }
		i := len(app.text_buf) - 1
		for i > app.text_cursor {
			app.text_buf[i] = app.text_buf[i - 1]
			i -= 1
		}
		app.text_buf[app.text_cursor] = b
		app.text_cursor += 1
	}
}

utf8_prev :: proc(s: string, i: int) -> int {
	j := i - 1
	for j > 0 && (s[j] & 0xC0) == 0x80 { j -= 1 }
	return max(0, j)
}

utf8_next :: proc(s: string, i: int) -> int {
	if i >= len(s) { return len(s) }
	j := i + 1
	for j < len(s) && (s[j] & 0xC0) == 0x80 { j += 1 }
	return j
}

text_backspace :: proc(app: ^App) {
	if app.text_cursor > 0 && len(app.text_buf) > 0 {
		start := utf8_prev(string(app.text_buf[:]), app.text_cursor)
		for app.text_cursor > start {
			ordered_remove(&app.text_buf, app.text_cursor - 1)
			app.text_cursor -= 1
		}
	}
}

text_delete :: proc(app: ^App) {
	if app.text_cursor >= 0 && app.text_cursor < len(app.text_buf) {
		end := utf8_next(string(app.text_buf[:]), app.text_cursor)
		for app.text_cursor < end && app.text_cursor < len(app.text_buf) {
			ordered_remove(&app.text_buf, app.text_cursor)
			end -= 1
		}
	}
}

ui_text_field :: proc(app: ^App, id: Field, x, y, w, h: f32, value, placeholder: string, display_value: string = "") -> bool {
	focused := app.focus == id
	draw_panel(&app.cache, x, y, w, h, 7, focused ? render.Color{26, 30, 42, 255} : PANEL_2, focused ? render.Color{20, 24, 34, 255} : PANEL, focused ? app.accent : BORDER)
	display := len(display_value) > 0 ? display_value : value
	if focused {
		display = string(app.text_buf[:])
	}
	col := len(display) == 0 ? TEXT_DIM : TEXT
	shown := display
	if len(shown) == 0 {
		shown = placeholder
	}
	draw_text(&app.cache, shown, x + 10, y + h * 0.5 + 4, 12, .Medium, col, w - 20)
	if focused {
		before := display
		if app.text_cursor >= 0 && app.text_cursor < len(display) {
			before = display[:app.text_cursor]
		}
		tw := render.measure_text(before, 12, .Medium)
		cx := x + 10 + tw
		if cx < x + w - 8 {
			draw_line(app.renderer, cx, y + 8, cx, y + h - 8, app.accent)
		}
	}
	if ui_click(app, x, y, w, h) && !focused {
		app_commit_field(app)
		app.focus = id
		clear(&app.text_buf)
		append(&app.text_buf, ..transmute([]u8)value)
		app.text_cursor = len(app.text_buf)
		sdl2.StartTextInput()
	}
	return focused
}

ui_segmented :: proc(app: ^App, x, y, w, h: f32, labels: []string, selected: int) -> int {
	draw_panel(&app.cache, x, y, w, h, 8, PANEL, PANEL, BORDER)
	seg_w := w / f32(len(labels))
	result := selected
	for label, i in labels {
		active := i == selected
		sx := x + f32(i) * seg_w
		if active {
			draw_panel(&app.cache, sx + 2, y + 2, seg_w - 4, h - 4, 6, app.accent, render.color_brighten(app.accent, -0.22), render.Color{255, 255, 255, 40})
		} else if ui_hover(app, sx, y, seg_w, h) {
			draw_panel(&app.cache, sx + 2, y + 2, seg_w - 4, h - 4, 6, PANEL_3, PANEL_3)
		}
		draw_text(&app.cache, label, sx + seg_w * 0.5, y + h * 0.5 + 4, 12, .SemiBold, active ? on_accent(app) : TEXT_MUTED, 0, .Center)
		if ui_click(app, sx, y, seg_w, h) {
			result = i
		}
	}
	return result
}

ui_slider :: proc(app: ^App, x, y, w: f32, value: int, min_v: int = 0, max_v: int = 100) -> int {
	span := max(1, max_v - min_v)
	draw_panel(&app.cache, x, y + 5, w, 4, 2, BORDER, BORDER)
	t := f32(clamp(value - min_v, 0, span)) / f32(span)
	fill_w := w * t
	draw_panel(&app.cache, x, y + 5, max(2, fill_w), 4, 2, app.accent, ACCENT_DARK)
	knob_x := x + fill_w - 7
	draw_panel(&app.cache, knob_x, y, 14, 14, 7, render.Color{240, 242, 248, 255}, render.Color{200, 205, 220, 255}, render.Color{255, 255, 255, 120})
	if app.mouse_down && ui_in_clip(app) && ui_hover(app, x - 8, y - 6, w + 16, 26) {
		tt := clamp((f32(app.mouse_x) - x) / w, 0.0, 1.0)
		return min_v + int(math.round(tt * f32(span)))
	}
	return value
}

ui_toggle :: proc(app: ^App, x, y, w, h: f32, label: string, on: bool) -> bool {
	hover := ui_in_clip(app) && ui_hover(app, x, y, w, h)
	draw_panel(&app.cache, x, y, w, h, 8, hover ? PANEL_3 : PANEL_2, hover ? PANEL_2 : PANEL, BORDER)
	draw_text(&app.cache, label, x + 14, y + h * 0.5 + 4, 12, .Medium, TEXT, w - 70)
	sw: f32 = 42
	sx := x + w - sw - 12
	sy := y + (h - 20) * 0.5
	draw_panel(&app.cache, sx, sy, sw, 20, 10, on ? app.accent : PANEL_3, on ? ACCENT_DARK : PANEL_2, on ? render.Color{255, 255, 255, 50} : BORDER)
	kx := on ? sx + sw - 18 : sx + 2
	draw_panel(&app.cache, kx, sy + 2, 16, 16, 8, render.Color{245, 247, 252, 255}, render.Color{215, 220, 232, 255})
	return ui_click(app, x, y, w, h)
}

ui_label :: proc(app: ^App, text: string, x, y: f32) {
	draw_text(&app.cache, text, x, y, 12, .SemiBold, TEXT_MUTED)
}

ui_draw :: proc(app: ^App) {
	_ = sdl2.RenderSetScale(app.renderer, app.scale, app.scale)
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, BG, BG_2)
	app.modal_layer = false
	ui_top_bar(app)
	ui_sidebar(app)
	ui_center(app)
	ui_inspector(app)
	app.modal_layer = true
	switch app.modal {
	case .Action_Palette:
		ui_action_palette(app)
	case .Settings:
		ui_settings_modal(app)
	case .Plugins:
		ui_plugins_modal(app)
	case .Plugin_Browser:
		ui_plugin_browser_modal(app)
	case .New_Page:
		ui_new_page_modal(app)
	case .Delete_Page:
		ui_delete_page_modal(app)
	case .Delete_Profile:
		ui_delete_profile_modal(app)
	case .Plugin_Info:
		ui_plugin_info_modal(app)
	case .Delete_Plugin:
		ui_delete_plugin_modal(app)
	case .Icon_Picker:
		ui_icon_picker_modal(app)
	case .Screensaver_Preview:
		ui_screensaver_preview_modal(app)
	case .Triggers:
		ui_triggers_modal(app)
	case .Bundle_Preview:
		ui_bundle_preview_modal(app)
	case .Doctor:
		ui_doctor_modal(app)
	case .Input_Test:
		ui_input_test_modal(app)
	case .None:
	}
	app.modal_layer = false
	if app.dragging && (len(app.drag_payload.kind) > 0 || app.drag_preset >= 0 || app.drag_plugin_preset >= 0) {
		gx := f32(app.mouse_x) - 70
		gy := f32(app.mouse_y) - 22
		draw_shadow(&app.cache, gx, gy, 140, 44, 10, 100)
		draw_panel(&app.cache, gx, gy, 140, 44, 10, PANEL_3, PANEL_2, app.accent)
		draw_icon(&app.cache, app.drag_icon, gx + 12, gy + 12, 20, app.accent)
		draw_text(&app.cache, app.drag_label, gx + 40, gy + 27, 12, .SemiBold, TEXT, 92)
	}
	if len(app.toast_msg) > 0 && app_now() < app.toast_until {
		tw := render.measure_text(app.toast_msg, 12, .Medium) + 40
		tx := f32(app.width) - tw - 24
		// Keep transient feedback clear of a modal footer (Settings Done, Close).
		ty := app.modal != .None ? f32(app.height) - 150 : f32(app.height) - 58
		draw_shadow(&app.cache, tx, ty, tw, 36, 9, 60)
		draw_panel(&app.cache, tx, ty, tw, 36, 9, PANEL_3, PANEL_2, BORDER)
		draw_icon(&app.cache, app.toast_error ? "close" : "check", tx + 12, ty + 10, 16, app.toast_error ? RED : GREEN)
		draw_text(&app.cache, app.toast_msg, tx + 34, ty + 22, 12, .Medium, TEXT)
	}
}

ui_top_bar :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), TOP_H, 0, PANEL, BG_2, BORDER_SOFT)
	draw_texture(app.renderer, logo_texture(&app.cache, 36, app.accent, ACCENT_2), 22, 18, 36, 36)
	draw_text(&app.cache, "Starkad", 70, 42, 20, .Bold, TEXT)
	draw_panel(&app.cache, 22, TOP_H - 3, 36, 3, 2, app.accent, ACCENT_DARK)
	draw_text(&app.cache, "Stream Deck controller", 71, 57, 11, .Medium, TEXT_DIM)

	chip_x := f32(240)
	draw_panel(&app.cache, chip_x, 18, 286, 36, 18, PANEL_2, PANEL, BORDER)
	preview_mode := len(app.screenshot) > 0 && !app.device_present
	dot_col := app.device_present ? GREEN : (preview_mode ? app.accent : RED)
	draw_panel(&app.cache, chip_x + 14, 30, 10, 10, 5, dot_col, dot_col)
	device_name := preview_mode ? "Preview mode" : "No deck connected"
	device_sub := preview_mode ? "Isolated demo data" : "Plug in a USB Stream Deck"
	if app.device_present && app.device != nil {
		device_name = app.device.model.name
		device_sub = fmt.tprintf("%d keys · connected", app.device.model.keys)
	}
	draw_text(&app.cache, device_name, chip_x + 32, 36, 12, .SemiBold, TEXT)
	draw_text(&app.cache, device_sub, chip_x + 32, 48, 11, .Medium, TEXT_MUTED)
	if ui_click(app, chip_x, 18, 286, 36) {
		app.settings_tab = .Device
		app.modal = .Settings
		app.focus = .None
		app.settings_scroll = 0
	}

	plabel := "Plugins"
	if app.plugins != nil && len(app.plugins.plugins) > 0 { plabel = fmt.tprintf("Plugins %d", len(app.plugins.plugins)) }
	if ui_toolbar_button(app, f32(app.width) - 232, 18, 100, "puzzle", plabel, app.modal == .Plugins) {
		app.modal = app.modal == .Plugins ? .None : .Plugins
		app.focus = .None
	}
	if ui_toolbar_button(app, f32(app.width) - 124, 18, 100, "settings", "Settings", app.modal == .Settings) {
		app.modal = app.modal == .Settings ? .None : .Settings
		app.focus = .None
	}
	if !app.config_read_ok && !app.diagnostic {
		draw_text(&app.cache, "CONFIG DAMAGED · restore a backup or run starkad --doctor", f32(app.width) * 0.5, 38, 11, .SemiBold, AMBER, 420, .Center)
	} else if app.config_dirty {
		draw_text(&app.cache, "Unsaved", f32(app.width) - 244, 38, 11, .Medium, AMBER, 90, .Right)
	}
}

device_set_brightness :: proc(app: ^App, percent: int) -> bool {
	if app.device == nil {
		return false
	}
	return device.set_brightness(app.device, percent)
}

ui_sidebar :: proc(app: ^App) {
	sx := f32(0)
	sw := ui_sidebar_w(app.scale)
	draw_panel(&app.cache, sx, TOP_H, sw, f32(app.height - TOP_H), 0, BG_2, BG, BORDER_SOFT)
	draw_line(app.renderer, sw, TOP_H, sw, f32(app.height), BORDER_SOFT)

	ui_label(app, "PROFILES", 20, 102)
	if ui_button(app, 12, 116, sw - 24, 36, "New profile", "plus") {
		app_add_profile(app)
	}
	profile_top := f32(162)
	profile_rows := min(4, len(app.cfg.profiles))
	profile_area_h := f32(profile_rows) * 50
	app.scroll_profiles = clamp(app.scroll_profiles, 0, f32(max(0, len(app.cfg.profiles) - 4)) * 50)
	draw_clip(app.renderer, 0, profile_top, sw, profile_area_h)
	y := profile_top - app.scroll_profiles
	for &profile, i in app.cfg.profiles {
		if y + 44 < profile_top || y > profile_top + profile_area_h { y += 50; continue }
		selected := i == app.profile_idx
		if selected {
			draw_panel(&app.cache, 12, y, sw - 24, 44, 8, accent_fill(app, 0.16), accent_fill(app, 0.10), accent_tint(app, 90))
			if app.nav_region == .Profiles { ui_focus_outline(app, 12, y, sw - 24, 44) }
		} else if ui_hover(app, 12, y, sw - 24, 44) {
			draw_panel(&app.cache, 12, y, sw - 24, 44, 8, PANEL_2, PANEL_2)
		}
		draw_icon(&app.cache, "layers", 22, y + 14, 16, selected ? app.accent : TEXT_MUTED)
		draw_text(&app.cache, profile.name, 46, y + 24, 13, .SemiBold, selected ? TEXT : TEXT_MUTED, 150)
		draw_text(&app.cache, fmt.tprintf("%d %s", len(profile.pages), len(profile.pages) == 1 ? "page" : "pages"), 46, y + 37, 11, .Medium, TEXT_DIM)
		if ui_click(app, 12, y, sw - 24, 44) {
			app.profile_idx = i
			app.page_idx = 0
			app_clear_selection(app)
			app_reset_key_steps(app)
			clear(&app.key_states)
			app.state_poll_at = 0
			app.scroll_sidebar = 0
			app.scroll_inspector = 0
			app_refresh(app, true)
		}
		y += 50
	}
	draw_clip_reset(app.renderer)
	y = profile_top + profile_area_h + 10

	ui_label(app, "PAGES", 20, y + 4)
	y += 26
	if ui_button(app, 12, y + 2, sw - 24, 36, "New page", "plus") {
		app.modal = .New_Page
		app.focus = .New_Page
		clear(&app.text_buf)
		set_text_buf(app, "Page")
		sdl2.StartTextInput()
	}
	y += 58
	by := f32(app.height) - 48
	draw_clip(app.renderer, 0, y, sw, by - y - 8)
	profile := app_profile(app)
	if profile != nil {
		yy := y - app.scroll_sidebar
		for &page, i in profile.pages {
			if yy < y || yy + 46 > by - 8 { yy += 52; continue }
			selected := i == app.page_idx
			if selected {
				draw_panel(&app.cache, 12, yy, sw - 24, 46, 8, accent_fill(app, 0.16), accent_fill(app, 0.10), accent_tint(app, 90))
				if app.nav_region == .Pages { ui_focus_outline(app, 12, yy, sw - 24, 46) }
			} else if ui_hover(app, 12, yy, sw - 24, 46) {
				draw_panel(&app.cache, 12, yy, sw - 24, 46, 8, PANEL_2, PANEL_2)
			}
			draw_icon(&app.cache, "grid", 22, yy + 15, 16, selected ? app.accent : TEXT_MUTED)
			draw_text(&app.cache, page.name, 46, yy + 24, 13, .SemiBold, selected ? TEXT : TEXT_MUTED, 140)
			draw_text(&app.cache, fmt.tprintf("%d keys", page_visible_keys(app, &page)), 46, yy + 38, 11, .Medium, TEXT_DIM)
			if ui_click(app, 12, yy, sw - 24, 46) {
				app_change_page_index(app, i)
				app.scroll_inspector = 0
			}
			yy += 52
		}
	}
	draw_clip_reset(app.renderer)
	draw_line(app.renderer, 16, by - 10, sw - 16, by - 10, BORDER_SOFT)
	draw_text(&app.cache, fmt.tprintf("v%s · Linux", APP_VERSION), 20, f32(app.height) - 16, 11, .Medium, TEXT_MUTED)
}
