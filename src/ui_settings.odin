package main

import "core:fmt"
import "core:strings"
import "starkad:actions"
import "starkad:config"
import "starkad:device"
import "starkad:render"
import saver "starkad:screensaver"
import "vendor:sdl2"

// Settings primitives. Section labels, cards, fields, buttons and sliders all
// go through these helpers so spacing and control heights stay comparable as
// tabs are added. Every card uses the same inner padding and radius.
ui_settings_section :: proc(app: ^App, text: string, x, y: f32) -> f32 {
	ui_label(app, text, x, y)
	return y + UI_LABEL_GAP
}

ui_settings_card :: proc(app: ^App, x, y, w, h: f32) {
	draw_panel(&app.cache, x, y, w, h, UI_CARD_RADIUS, PANEL, PANEL, BORDER)
}

ui_settings_field_label :: proc(app: ^App, text: string, x, y: f32) {
	draw_text(&app.cache, text, x, y, 11, .SemiBold, TEXT_DIM)
}

ui_settings_button :: proc(app: ^App, x, y, w: f32, label, icon: string, primary := false, danger := false) -> bool {
	return ui_button(app, x, y, w, UI_CONTROL_H, label, icon, primary, danger)
}

ui_settings_slider_row :: proc(
	app: ^App,
	label: string,
	x, y, w: f32,
	value, min_v, max_v: int,
	suffix: string,
	off_label := false,
) -> (int, f32) {
	ui_settings_field_label(app, label, x, y + 10)
	next := ui_slider(app, x, y + 18, w - 70, value, min_v, max_v)
	shown := off_label && value == 0 ? "Off" : fmt.tprintf("%d%s", value, suffix)
	draw_text(&app.cache, shown, x + w - 52, y + 29, 11, .SemiBold, TEXT_MUTED)
	return next, y + 54
}

ui_settings_segment_row :: proc(
	app: ^App,
	label: string,
	x, y, w: f32,
	labels: []string,
	selected: int,
) -> (int, f32) {
	ui_settings_field_label(app, label, x, y + 10)
	next := ui_segmented(app, x, y + 18, w, UI_CONTROL_H, labels, selected)
	return next, y + 62
}

settings_tab_info :: proc(tab: Settings_Tab) -> (title, description, icon: string) {
	switch tab {
	case .General:    return "General", "Appearance, scale and startup", "settings"
	case .Device:     return "Device", "Deck connection and brightness", "grid"
	case .Screensaver:return "Screensaver", "What the deck shows while idle", "monitor"
	case .Automation: return "Automation", "Profiles, triggers and variables", "bolt"
	case .Data:       return "Import & Export", "Move pages and profiles between machines", "folder"
	case .System:     return "System", "Linux backends, shortcuts and version", "cpu"
	}
	return "Settings", "", "settings"
}

ui_settings_sidebar :: proc(app: ^App, x, y, w, h: f32) {
	draw_text(&app.cache, "Settings", x + 8, y + 22, 20, .Bold, TEXT)
	draw_text(&app.cache, "Everything in one place", x + 8, y + 40, 10, .Medium, TEXT_DIM)
	row_y := y + 62
	row_h: f32 = 38
	for i in 0 ..< 6 {
		tab := Settings_Tab(i)
		title, _, icon := settings_tab_info(tab)
		selected := app.settings_tab == tab
		hover := ui_hover(app, x, row_y, w, row_h)
		if selected {
			draw_panel(&app.cache, x, row_y, w, row_h, 8, accent_fill(app, 0.16), accent_fill(app, 0.10), accent_tint(app, 90))
			draw_panel(&app.cache, x, row_y + 9, 3, row_h - 18, 2, app.accent, ACCENT_DARK)
		} else if hover {
			draw_panel(&app.cache, x, row_y, w, row_h, 8, PANEL, PANEL, BORDER_SOFT)
		}
		draw_icon(&app.cache, icon, x + 14, row_y + 11, 16, selected ? app.accent : TEXT_MUTED)
		draw_text(&app.cache, title, x + 42, row_y + 24, 12, selected ? .SemiBold : .Medium, selected ? TEXT : TEXT_MUTED, w - 50)
		if ui_click(app, x, row_y, w, row_h) {
			if app.settings_tab != tab {
				if app.focus != .None { app_commit_field(app) }
				app.focus = .None
				sdl2.StopTextInput()
				app.settings_tab = tab
				app.settings_scroll = 0
			}
		}
		row_y += row_h + 3
	}
	draw_text(&app.cache, fmt.tprintf("v%s", APP_VERSION), x + 8, y + h - 10, 10, .Medium, TEXT_DIM)
}

ui_settings_general :: proc(app: ^App, x, y0, w: f32) -> f32 {
	y := y0
	start := y
	y = ui_settings_section(app, "APPEARANCE", x, y)
	draw_text(&app.cache, "Accent color", x, y + 10, 11, .Medium, TEXT_MUTED)
	y += 20
	accents := []string{"#7C5CFF", "#22D3EE", "#34D399", "#F59E0B", "#F43F5E", "#A855F7", "#0EA5E9", "#64748B"}
	for c, i in accents {
		bx := x + f32(i) * 44
		col := render.color_hex(c)
		selected_swatch := app.cfg.settings.accent == c
		draw_panel(&app.cache, bx, y, 38, 26, 7, col, render.color_brighten(col, -0.2), selected_swatch ? WHITE : render.Color{0, 0, 0, 60})
		if selected_swatch { draw_icon(&app.cache, "check", bx + 12, y + 6, 14, swatch_on_color(col)) }
		if ui_click(app, bx, y, 38, 26) {
			app_set_owned_string(app, &app.cfg.settings.accent, c, true)
			app.accent = col
			app.config_dirty = true
			app.save_at = app_now() + 0.4
			clear_key_textures(&app.cache)
		}
	}
	y += 50
	draw_text(&app.cache, "Interface scale", x, y + 10, 11, .Medium, TEXT_MUTED)
	y += 20
	sv := int(app.scale_mult * 100.0 + 0.5)
	if app.scale_pending_active { sv = int(app.scale_pending * 100.0 + 0.5) }
	nv := ui_slider(app, x, y, w - 70, sv, 85, 135)
	if nv != sv { app_set_scale_mult(app, f32(nv) / 100.0) }
	shown := app.scale_pending_active ? int(app.scale_pending * 100.0 + 0.5) : int(app.scale_mult * 100.0 + 0.5)
	draw_text(&app.cache, fmt.tprintf("%d%%", shown), x + w - 52, y + 11, 11, .SemiBold, TEXT_MUTED)
	y += 38
	draw_text(&app.cache, "Text and icons rasterize at native pixel density. Ctrl +/- and Ctrl+0 adjust.", x, y + 8, 11, .Medium, TEXT_DIM, w)
	y += 8 + UI_SECTION_GAP

	y = ui_settings_section(app, "STARTUP", x, y)
	if ui_toggle(app, x, y, w, UI_TOGGLE_H, "Launch Starkad at login", app.cfg.settings.start_with_session) {
		want := !app.cfg.settings.start_with_session
		if app_autostart_apply(app, want) {
			app.cfg.settings.start_with_session = want
			app.config_dirty = true
			app.save_at = app_now() + 0.4
			app_toast(app, want ? "Autostart enabled" : "Autostart disabled")
		} else {
			app_toast_error(app, "Could not write autostart entry")
		}
	}
	y += UI_TOGGLE_H + 16
	draw_text(&app.cache, "Closing the window hides Starkad; the deck stays active.", x, y + 8, 11, .Medium, TEXT_DIM, w)
	y += 8 + UI_SECTION_GAP
	y = ui_settings_section(app, "AT A GLANCE", x, y)
	ui_settings_card(app, x, y, w, 88)
	cell := w / 3
	for i in 0 ..< 3 {
		cx := x + cell * f32(i) + UI_CARD_PAD
		cw := cell - UI_CARD_PAD * 2
		if i > 0 { draw_line(app.renderer, x + cell * f32(i), y + 14, x + cell * f32(i), y + 74, BORDER_SOFT) }
		draw_icon(&app.cache, "chevron_right", cx + cw - 16, y + 24, 12, TEXT_DIM)
		caption, value: string
		if i == 0 { caption = "DECK"; value = app.device_present && app.device != nil ? app.device.model.name : "No deck connected" }
		if i == 1 { caption = "SCREENSAVER"; value = app.cfg.settings.screensaver_min == 0 ? "Off" : fmt.tprintf("%d min", app.cfg.settings.screensaver_min) }
		if i == 2 { caption = "PLUGINS"; value = fmt.tprintf("%d installed", app.plugins != nil ? len(app.plugins.plugins) : 0) }
		draw_text(&app.cache, caption, cx, y + 24, 10, .SemiBold, TEXT_DIM, cw)
		draw_text(&app.cache, value, cx, y + 46, 11, .SemiBold, TEXT, cw)
		if ui_click(app, x + cell * f32(i), y, cell, 88) {
			switch i {
			case 0: app.settings_tab = .Device
			case 1: app.settings_tab = .Screensaver
			case 2: app.modal = .Plugins
			}
			app.settings_scroll = 0
		}
	}
	y += 88
	return y - start
}

ui_settings_device :: proc(app: ^App, x, y0, w: f32) -> f32 {
	y := y0
	start := y
	y = ui_settings_section(app, "DECK", x, y)
	ui_settings_card(app, x, y, w, 142)
	if app.device_present && app.device != nil {
		draw_text(&app.cache, app.device.model.name, x + UI_CARD_PAD, y + 28, 15, .SemiBold, TEXT, w - UI_CARD_PAD * 2)
		draw_text(&app.cache, fmt.tprintf("%s · %d keys · fw %s", app.device.info.path, app.device.model.keys, app.device.info.firmware), x + UI_CARD_PAD, y + 50, 12, .Medium, TEXT_MUTED, w - 112)
		draw_text(&app.cache, fmt.tprintf("Serial %s", app.device.info.serial), x + UI_CARD_PAD, y + 70, 12, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2)
		draw_panel(&app.cache, x + w - 102, y + 14, 86, 22, 11, render.Color{20, 48, 36, 255}, render.Color{16, 38, 30, 255}, render.Color{52, 211, 153, 70})
		draw_text(&app.cache, "CONNECTED", x + w - 92, y + 29, 10, .Bold, GREEN)
		draw_text(&app.cache, "Brightness applies to the hardware immediately.", x + UI_CARD_PAD, y + 94, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
		draw_text(&app.cache, fmt.tprintf("Last: %s · %d session event(s)", len(app.device_last_event) > 0 ? app.device_last_event : "none", app.device_event_count), x + UI_CARD_PAD, y + 116, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	} else {
		draw_text(&app.cache, "No deck connected", x + UI_CARD_PAD, y + 28, 14, .SemiBold, AMBER)
		if app.no_device {
			draw_text(&app.cache, "Device access is disabled by --no-device.", x + UI_CARD_PAD, y + 50, 11, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2)
		} else if len(app.device_hint) > 0 {
			draw_text(&app.cache, app.device_hint, x + UI_CARD_PAD, y + 50, 11, .Medium, AMBER, w - UI_CARD_PAD * 2)
		} else {
			draw_text(&app.cache, "Plug in a Stream Deck; Starkad reconnects automatically.", x + UI_CARD_PAD, y + 50, 11, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2)
		}
		check_x := app.no_device ? x + w - UI_CARD_PAD - 116 : x + w - UI_CARD_PAD - 240
		if ui_settings_button(app, check_x, y + 68, 116, "Setup check", "settings") {
			app_doctor_open(app)
		}
		if !app.no_device && ui_settings_button(app, x + w - UI_CARD_PAD - 116, y + 68, 116, "Reconnect", "refresh") {
			app_try_device(app)
			if app.device_present {
				app_sync_plugins(app)
				app_render_all_device(app)
				app_toast(app, "Stream Deck connected")
			}
		}
		if !app.no_device {
			draw_text(&app.cache, fmt.tprintf("Auto-retry every 3 s · last: %s · %d event(s)", len(app.device_last_event) > 0 ? app.device_last_event : "none", app.device_event_count), x + UI_CARD_PAD, y + 116, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
		}
	}
	y += 142 + UI_SECTION_GAP
	b, next := ui_settings_slider_row(app, "DEVICE BRIGHTNESS", x, y, w, app.cfg.brightness, 0, 100, "%")
	if b != app.cfg.brightness {
		app.cfg.brightness = b
		_ = device_set_brightness(app, b)
		app.config_dirty = true
		app.save_at = app_now() + 0.4
	}
	y = next
	draw_text(&app.cache, "The hardware keeps the last brightness after the editor closes.", x, y + 8, 11, .Medium, TEXT_DIM, w)
	y += 8 + UI_SECTION_GAP

	y = ui_settings_section(app, "MODEL SUPPORT", x, y)
	ui_settings_card(app, x, y, w, 150)
	model_name := "No deck connected"
	support := "Connect a deck to identify its model."
	if app.device_present && app.device != nil {
		model_name = app.device.model.name
		support = device.model_support_name(device.model_support(app.device.model))
	}
	draw_text(&app.cache, model_name, x + UI_CARD_PAD, y + 24, 12, .SemiBold, TEXT, w - UI_CARD_PAD * 2)
	draw_text(&app.cache, support, x + UI_CARD_PAD, y + 43, 11, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2)
	draw_text(&app.cache, "Validated: Stream Deck MK.2", x + UI_CARD_PAD, y + 66, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	draw_text(&app.cache, "Implemented: Original, Mini, XL · Experimental: Plus, Neo, Studio, Mirabox 293S", x + UI_CARD_PAD, y + 84, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	draw_text(&app.cache, "Input only: Pedal (no key grid); dial presses are mapped, rotation and touch are not.", x + UI_CARD_PAD, y + 102, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	if app.device_present && app.device != nil && app.device.model.dials > 0 {
		draw_text(&app.cache, fmt.tprintf("%d dial(s), %d touch key(s) present — input mapping is partial.", app.device.model.dials, app.device.model.touch_keys), x + UI_CARD_PAD, y + 122, 11, .Medium, AMBER, w - UI_CARD_PAD * 2)
	}
	y += 150
	return y - start
}

ui_settings_screensaver :: proc(app: ^App, x, y0, w: f32) -> f32 {
	y := y0
	start := y
	y = ui_settings_section(app, "IDLE DECK", x, y)
	draw_text(&app.cache, "After the timeout, Starkad composes one image across all keys.", x, y + 8, 11, .Medium, TEXT_DIM, w)
	y += 28
	mode := app.cfg.settings.screensaver_mode
	has_media := mode == "image" || mode == "slideshow" || mode == "video"
	is_slideshow := mode == "slideshow"
	is_video := mode == "video"
	card_h := f32(UI_CARD_PAD * 2 + 54 + 62 + 54) + (has_media ? 62 * 2 : 0) + (is_slideshow ? 54 : 0) + (has_media ? 62 : 0) + (has_media ? 48 : 0) + 8 + UI_CONTROL_H
	ui_settings_card(app, x, y, w, card_h)
	ix := x + UI_CARD_PAD
	iw := w - UI_CARD_PAD * 2
	iy := y + UI_CARD_PAD

	sm, slider_next := ui_settings_slider_row(app, "IDLE AFTER", ix, iy, iw, app.cfg.settings.screensaver_min, 0, 60, " min", true)
	if sm != app.cfg.settings.screensaver_min {
		app.cfg.settings.screensaver_min = sm
		app.config_dirty = true
		app.save_at = app_now() + 0.4
	}
	iy = slider_next

	modes := []string{"Clock", "Image", "Slideshow", "Video"}
	mode_values := []string{"clock", "image", "slideshow", "video"}
	mode_idx := 0
	if mode == "image" { mode_idx = 1 }
	if mode == "slideshow" { mode_idx = 2 }
	if mode == "video" { mode_idx = 3 }
	next_mode, mode_next := ui_settings_segment_row(app, "MODE", ix, iy, iw, modes, mode_idx)
	if next_mode != mode_idx {
		app_set_owned_string(app, &app.cfg.settings.screensaver_mode, mode_values[next_mode], true)
		app.config_dirty = true
		app.save_at = app_now() + 0.4
		app_screen_validate_source(app)
	}
	iy = mode_next

	if has_media {
		ui_settings_field_label(app, is_slideshow ? "IMAGE FOLDER" : (is_video ? "VIDEO FILE" : "IMAGE / GIF"), ix, iy + 10)
		placeholder := is_slideshow ? "/path/to/folder" : (is_video ? "/path/to/video.mp4" : "/path/to/image.jpg")
		ui_text_field(app, .Screen_Source, ix, iy + 18, iw - 100, UI_CONTROL_H, app.cfg.settings.screensaver_source, placeholder)
		if ui_settings_button(app, ix + iw - 92, iy + 18, 92, "Browse", "folder") {
			app_browse_screensaver_source(app)
		}
		iy += 62

		fits := []string{"Cover", "Contain", "Stretch"}
		fit_values := []string{"cover", "contain", "stretch"}
		fit_idx := 0
		if app.cfg.settings.screensaver_fit == "contain" { fit_idx = 1 }
		if app.cfg.settings.screensaver_fit == "stretch" { fit_idx = 2 }
		next_fit, fit_next := ui_settings_segment_row(app, "FIT", ix, iy, iw, fits, fit_idx)
		if next_fit != fit_idx {
			app_set_owned_string(app, &app.cfg.settings.screensaver_fit, fit_values[next_fit], true)
			app.config_dirty = true
			app.save_at = app_now() + 0.4
		}
		iy = fit_next

		aligns := []string{"Gapless", "Bezel aware"}
		align_values := []string{"content", "bezel"}
		align_idx := app.cfg.settings.screensaver_align == "bezel" ? 1 : 0
		next_align, align_next := ui_settings_segment_row(app, "ALIGNMENT", ix, iy, iw, aligns, align_idx)
		if next_align != align_idx {
			app_set_owned_string(app, &app.cfg.settings.screensaver_align, align_values[next_align], true)
			app.config_dirty = true
			app.save_at = app_now() + 0.4
		}
		iy = align_next

		if is_slideshow {
			si, interval_next := ui_settings_slider_row(app, "SLIDE INTERVAL", ix, iy, iw, app.cfg.settings.screensaver_interval, 5, 300, "s")
			if si != app.cfg.settings.screensaver_interval {
				app.cfg.settings.screensaver_interval = si
				app.config_dirty = true
				app.save_at = app_now() + 0.4
			}
			iy = interval_next
		}
	}

	sb, brightness_next := ui_settings_slider_row(app, "SCREENSAVER BRIGHTNESS", ix, iy, iw, app.cfg.settings.screensaver_brightness, 1, 100, "%")
	if sb != app.cfg.settings.screensaver_brightness {
		app.cfg.settings.screensaver_brightness = sb
		app.config_dirty = true
		app.save_at = app_now() + 0.4
	}
	iy = brightness_next

	if has_media {
		if ui_toggle(app, ix, iy, iw, UI_TOGGLE_H, "Show clock over image", app.cfg.settings.screensaver_clock) {
			app.cfg.settings.screensaver_clock = !app.cfg.settings.screensaver_clock
			app.config_dirty = true
			app.save_at = app_now() + 0.4
		}
		iy += 48
	}

	footer_y := y + card_h - UI_CARD_PAD - UI_CONTROL_H
	if len(app.screen_error) > 0 && has_media {
		draw_text(&app.cache, app.screen_error, ix, footer_y + 22, 11, .Medium, AMBER, iw - 120)
	} else if is_video {
		draw_text(&app.cache, saver.video_available() ? "Loops with ffmpeg; audio is ignored." : "ffmpeg is not installed; Video is unavailable.", ix, footer_y + 22, 11, .Medium, saver.video_available() ? TEXT_DIM : AMBER, iw - 120)
	} else if has_media {
		if app.cfg.settings.screensaver_align == "bezel" {
			draw_text(&app.cache, "Physical key pitch; bezel gaps stay unlit.", ix, footer_y + 22, 11, .Medium, TEXT_DIM, iw - 120)
		} else {
			draw_text(&app.cache, is_slideshow ? "Sorted folder. GIFs use their first frame here." : "Composed across the whole deck; GIFs loop.", ix, footer_y + 22, 11, .Medium, TEXT_DIM, iw - 120)
		}
	} else {
		draw_text(&app.cache, "Clock tiles on every key while idle.", ix, footer_y + 22, 11, .Medium, TEXT_DIM, iw - 120)
	}
	if has_media && ui_settings_button(app, ix + iw - 100, footer_y, 100, "Preview", "play") { app_preview_open(app) }
	y += card_h
	return y - start
}

ui_settings_automation :: proc(app: ^App, x, y0, w: f32) -> f32 {
	y := y0
	start := y
	y = ui_settings_section(app, "APP SWITCHING", x, y)
	if ui_toggle(app, x, y, w, UI_TOGGLE_H, "Switch profiles with focused app", app.cfg.settings.auto_profiles) {
		if actions.focus_backend() == "none" {
			app_toast(app, "App focus backend unavailable in this session")
		} else {
			app.cfg.settings.auto_profiles = !app.cfg.settings.auto_profiles
			app.config_dirty = true
			app.save_at = app_now() + 0.4
			app_toast(app, app.cfg.settings.auto_profiles ? "App switching on" : "App switching off")
		}
	}
	y += UI_TOGGLE_H + 10
	focus_b := actions.focus_backend()
	focus_name := len(app.active_app) > 0 ? app.active_app : "none"
	draw_text(&app.cache, fmt.tprintf("Backend: %s · Focus: %s", focus_b, focus_name), x, y, 11, .Medium, TEXT_DIM, w)
	y += 18
	last := len(app.focus_last_result) > 0 ? app.focus_last_result : "No focus change seen yet"
	draw_text(&app.cache, last, x, y, 11, .Medium, app.cfg.settings.auto_profiles ? TEXT_MUTED : TEXT_DIM, w)
	y += UI_SECTION_GAP

	y = ui_settings_section(app, "VARIABLES", x, y)
	var_h: f32 = 52 + f32(max(1, len(app.cfg.variables))) * 22
	ui_settings_card(app, x, y, w, var_h)
	if len(app.cfg.variables) == 0 {
		draw_text(&app.cache, "No custom variables yet.", x + UI_CARD_PAD, y + 26, 12, .SemiBold, TEXT)
		draw_text(&app.cache, "Use the Set Variable action, or edit config.json.", x + UI_CARD_PAD, y + 44, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	} else {
		for v, i in app.cfg.variables {
			draw_text(&app.cache, v.name, x + UI_CARD_PAD, y + 26 + f32(i) * 22, 11, .SemiBold, TEXT_MUTED, w * 0.45)
			draw_text(&app.cache, v.value, x + w * 0.48, y + 26 + f32(i) * 22, 11, .Medium, TEXT, w * 0.48)
		}
	}
	y += var_h + UI_SECTION_GAP

	y = ui_settings_section(app, "TRIGGERS", x, y)
	ui_settings_card(app, x, y, w, 70)
	draw_text(&app.cache, "Automation events", x + UI_CARD_PAD, y + 28, 12, .SemiBold, TEXT)
	draw_text(&app.cache, fmt.tprintf("%d configured", len(app.cfg.triggers)), x + UI_CARD_PAD, y + 47, 11, .Medium, TEXT_DIM)
	if ui_settings_button(app, x + w - UI_CARD_PAD - 98, y + 18, 98, "Manage", "bolt") {
		app.modal = .Triggers
		app.trigger_return_settings = true
		app.selected_trigger = len(app.cfg.triggers) > 0 ? 0 : -1
	}
	y += 70
	return y - start
}

ui_settings_data :: proc(app: ^App, x, y0, w: f32) -> f32 {
	y := y0
	start := y
	y = ui_settings_section(app, "PORTABLE BUNDLES", x, y)
	draw_text(&app.cache, "Export a page or profile as a JSON bundle; import previews first.", x, y + 8, 11, .Medium, TEXT_DIM, w)
	y += 28
	ui_text_field(app, .Bundle_Path, x, y, w, UI_CONTROL_H, app.bundle_path, "/path/to/bundle.json")
	y += UI_CONTROL_H + 10
	if ui_settings_button(app, x, y, (w - 8) * 0.5, "Export page", "external") {
		if len(strings.trim_space(app.bundle_path)) > 0 { _ = app_export_page(app) } else { app_start_file_picker(app, .Bundle_Export_Page, .Save, "Export page bundle", "") }
	}
	if ui_settings_button(app, x + (w + 8) * 0.5, y, (w - 8) * 0.5, "Export profile", "external") {
		if len(strings.trim_space(app.bundle_path)) > 0 { _ = app_export_profile(app) } else { app_start_file_picker(app, .Bundle_Export_Profile, .Save, "Export profile bundle", "") }
	}
	y += UI_CONTROL_H + 10
	if ui_settings_button(app, x, y, w, "Import bundle…", "folder") {
		app_start_file_picker(app, .Bundle, .Bundle, "Choose a Starkad bundle", app.bundle_path)
	}
	y += UI_CONTROL_H + UI_SECTION_GAP
	y = ui_settings_section(app, "CONFIGURATION BACKUP", x, y)
	ui_settings_card(app, x, y, w, 120)
	draw_text(&app.cache, config.backup_path(), x + UI_CARD_PAD, y + 26, 12, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2 - 128)
	draw_text(&app.cache, "A copy is kept automatically before each save.", x + UI_CARD_PAD, y + 46, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2 - 128)
	draw_text(&app.cache, "Restore: starkad --restore-config PATH (restart afterwards).", x + UI_CARD_PAD, y + 64, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	if len(app.manual_backup_path) > 0 {
		draw_text(&app.cache, fmt.tprintf("Manual backup: %s", app.manual_backup_path), x + UI_CARD_PAD, y + 86, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2 - 128)
	}
	if ui_settings_button(app, x + w - UI_CARD_PAD - 124, y + 28, 124, "Back up now", "download") {
		path := config.manual_backup_path()
		if config.backup_config(path) {
			if len(app.manual_backup_path) > 0 { delete(app.manual_backup_path) }
			app.manual_backup_path = strings.clone(path)
			app_toast(app, "Manual backup saved")
		} else { app_toast_error(app, "Could not write backup") }
	}
	y += 120 + UI_SECTION_GAP
	y = ui_settings_section(app, "CONFIGURATION FILE", x, y)
	ui_settings_card(app, x, y, w, 62)
	draw_text(&app.cache, config.config_path(), x + UI_CARD_PAD, y + 26, 12, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2)
	draw_text(&app.cache, "If this file is damaged, back it up or restore a previous copy before resetting.", x + UI_CARD_PAD, y + 45, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	y += 62
	return y - start
}

ui_settings_system :: proc(app: ^App, x, y0, w: f32) -> f32 {
	y := y0
	start := y
	focus_b := actions.focus_backend()
	caps := actions.detect_capabilities()
	y = ui_settings_section(app, "LINUX ENVIRONMENT", x, y)
	ui_settings_card(app, x, y, w, 220)
	session := caps.session
	if len(caps.desktop) > 0 { session = fmt.tprintf("%s · %s", caps.session, caps.desktop) }
	ui_env_row(app, x, y + 6, w, "Session", session, true)
	ui_env_row(app, x, y + 36, w, "Hotkeys", caps.hotkey, caps.hotkey != "none" && !(caps.session == "wayland" && caps.hotkey == "xtest"))
	text_shown := caps.text
	if caps.session == "wayland" && caps.text == "xdotool" { text_shown = "xdotool (XWayland)" }
	ui_env_row(app, x, y + 66, w, "Text input", text_shown, caps.text != "none")
	focus_val := focus_b == "none" ? "unavailable" : (len(app.active_app) > 0 ? fmt.tprintf("%s · %s", focus_b, app.active_app) : focus_b)
	ui_env_row(app, x, y + 96, w, "App focus", focus_val, focus_b != "none")
	ui_env_row(app, x, y + 126, w, "Audio", caps.volume, caps.volume != "none")
	ui_env_row(app, x, y + 156, w, "Media", caps.media, caps.media != "none")
	if caps.session == "wayland" && caps.hotkey == "xtest" {
		draw_text(&app.cache, "Wayland input: install wtype/ydotool or opt in with STARKAD_UINPUT=1.", x + UI_CARD_PAD, y + 202, 11, .Medium, AMBER, w - UI_CARD_PAD * 2)
	} else if focus_b == "none" {
		draw_text(&app.cache, "Per-app profiles need a focus backend.", x + UI_CARD_PAD, y + 202, 11, .Medium, AMBER, w - UI_CARD_PAD * 2)
	} else {
		draw_text(&app.cache, "Text feeds Type Text; focus feeds profiles.", x + UI_CARD_PAD, y + 202, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2)
	}
	y += 220 + UI_SECTION_GAP

	y = ui_settings_section(app, "INPUT TEST", x, y)
	ui_settings_card(app, x, y, w, 92)
	draw_text(&app.cache, "Send a real text string through the active backend.", x + UI_CARD_PAD, y + 26, 11, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2 - 128)
	draw_text(&app.cache, "Use a text editor to verify the separate hotkey test.", x + UI_CARD_PAD, y + 45, 11, .Medium, TEXT_DIM, w - UI_CARD_PAD * 2 - 128)
	if ui_settings_button(app, x + w - UI_CARD_PAD - 124, y + 34, 124, "Test input", "type") {
		app_input_test_open(app)
	}
	y += 92 + UI_SECTION_GAP

	y = ui_settings_section(app, "SETUP CHECK", x, y)
	ui_settings_card(app, x, y, w, 104)
	draw_text(&app.cache, "Check the deck, udev, input backends, focus and optional tools.", x + UI_CARD_PAD, y + 26, 11, .Medium, TEXT_MUTED, w - UI_CARD_PAD * 2 - 128)
	if ui_settings_button(app, x + w - UI_CARD_PAD - 124, y + 50, 124, "Run check", "settings") {
		app_doctor_open(app)
	}
	y += 104 + UI_SECTION_GAP

	y = ui_settings_section(app, "KEYBOARD SHORTCUTS", x, y)
	ui_settings_card(app, x, y, w, 192)
	shortcuts := [7][2]string{{"Save now", "Ctrl+S"}, {"Copy key", "Ctrl+C"}, {"Paste key", "Ctrl+V"}, {"Multi-select", "Ctrl+click / Shift+drag"}, {"Scale up", "Ctrl+="}, {"Scale down", "Ctrl+-"}, {"Reset scale", "Ctrl+0"}}
	for row, i in shortcuts {
		draw_text(&app.cache, row[0], x + UI_CARD_PAD, y + 26 + f32(i) * 24, 11, .Medium, TEXT_MUTED)
		draw_text(&app.cache, row[1], x + w - UI_CARD_PAD, y + 26 + f32(i) * 24, 11, .SemiBold, TEXT, 0, .Right)
	}
	y += 192 + UI_SECTION_GAP

	y = ui_settings_section(app, "ABOUT", x, y)
	ui_settings_card(app, x, y, w, 92)
	draw_text(&app.cache, "Starkad", x + UI_CARD_PAD, y + 24, 12, .SemiBold, TEXT)
	draw_text(&app.cache, fmt.tprintf("v%s · Linux", APP_VERSION), x + UI_CARD_PAD, y + 43, 11, .Medium, TEXT_MUTED)
	serial := app.cfg.settings.device_serial
	if len(serial) == 0 { serial = "No deck serial" }
	draw_text(&app.cache, serial, x + w - UI_CARD_PAD, y + 34, 11, .Medium, TEXT_DIM, 0, .Right)
	if ui_settings_button(app, x + w - UI_CARD_PAD - 116, y + 48, 116, "Quit", "power", false, true) {
		app.running = false
	}
	y += 92
	return y - start
}

ui_settings_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(980, f32(app.width) - 32)
	ph: f32 = min(732, f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	if ui_icon_button(app, px + pw - 48, py + 20, 28, "close") {
		app.modal = .None
		app.focus = .None
		sdl2.StopTextInput()
	}
	ui_settings_sidebar(app, px + 18, py + 18, 184, ph - 36)
	draw_line(app.renderer, px + 214, py + 24, px + 214, py + ph - 24, BORDER_SOFT)
	content_x := px + 238
	content_w := pw - 262
	body_top := py + 92
	body_bottom := py + ph - 62
	if app.settings_content_h > 0 {
		app.settings_scroll = clamp(app.settings_scroll, 0, max(0, app.settings_content_h - (body_bottom - body_top)))
	}
	title, description, _ := settings_tab_info(app.settings_tab)
	draw_text(&app.cache, title, content_x, py + 56, 20, .Bold, TEXT, content_w)
	draw_text(&app.cache, description, content_x, py + 74, 11, .Medium, TEXT_MUTED, content_w)
	draw_clip(app.renderer, px + 220, py + 94, pw - 236, body_bottom - (py + 94))
	app.clip_active = true
	app.clip_x = px + 220
	app.clip_y = py + 94
	app.clip_w = pw - 236
	app.clip_h = body_bottom - (py + 94)
	y := body_top - app.settings_scroll + 12
	ch: f32 = 0
	switch app.settings_tab {
	case .General: ch = ui_settings_general(app, content_x, y, content_w)
	case .Device: ch = ui_settings_device(app, content_x, y, content_w)
	case .Screensaver: ch = ui_settings_screensaver(app, content_x, y, content_w)
	case .Automation: ch = ui_settings_automation(app, content_x, y, content_w)
	case .Data: ch = ui_settings_data(app, content_x, y, content_w)
	case .System: ch = ui_settings_system(app, content_x, y, content_w)
	}
	app.settings_content_h = ch + 12 + 24
	body_h := body_bottom - body_top
	if app.settings_content_h <= body_h {
		app.settings_scroll = 0
	}
	draw_clip_reset(app.renderer)
	app.clip_active = false
	if app.settings_content_h > body_h {
		thumb_h := max(36, body_h * body_h / app.settings_content_h)
		thumb_y := body_top + (body_h - thumb_h) * (app.settings_scroll / max(1, app.settings_content_h - body_h))
		draw_panel(&app.cache, px + pw - 14, body_top, 5, body_h, 2, BORDER_SOFT, BORDER_SOFT)
		draw_panel(&app.cache, px + pw - 14, thumb_y, 5, thumb_h, 2, accent_tint(app, 190), accent_tint(app, 150))
	}

	fy := py + ph - 50
	draw_line(app.renderer, px + 24, fy - 12, px + pw - 24, fy - 12, BORDER_SOFT)
	if ui_settings_button(app, px + pw - 144, fy, 120, "Done", "check", true) {
		app_save(app)
		app.modal = .None
		app.focus = .None
		sdl2.StopTextInput()
	}
}
