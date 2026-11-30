package main

import "core:fmt"
import "starkad:config"
import "starkad:plugins"
import "vendor:sdl2"
import "starkad:render"

ui_center :: proc(app: ^App) {
	cx := ui_sidebar_w(app.scale)
	cw := f32(app.width) - cx - ui_inspector_w(app.scale)
	page := app_page(app)
	profile := app_profile(app)
	if page == nil || profile == nil {
		return
	}
	draw_text(&app.cache, page.name, cx + 48, 112, 24, .Bold, TEXT)
	draw_text(&app.cache, fmt.tprintf("Page %d of %d", app.page_idx + 1, len(profile.pages)), cx + 49, 132, 11, .Medium, TEXT_MUTED)
	// A deliberate stage: the deck sits in its own surface instead of
	// floating in the middle column with uneven empty space around it. The
	// stage is sized to its content so large windows do not leave a huge
	// empty card; it is centred in the available middle column.
	stage_x := cx + 24
	stage_w := cw - 48
	max_stage_h := f32(app.height) - 154 - 24
	gap: f32 = 14
	cols := 5
	rows := 3
	if app.device_present && app.device != nil {
		if app.device.model.cols > 0 { cols = app.device.model.cols }
		if app.device.model.rows > 0 { rows = app.device.model.rows }
	}
	by_w := (stage_w - 48 - gap * f32(cols - 1)) / f32(cols)
	by_h := (max_stage_h - 24 - 96 - gap * f32(rows - 1)) / f32(rows)
	key_size := min(f32(220), min(by_w, by_h))
	if key_size < 23 { key_size = 23 }
	deck_w := key_size * f32(cols) + gap * f32(cols - 1)
	deck_h := key_size * f32(rows) + gap * f32(rows - 1)
	stage_h := min(max_stage_h, 24 + deck_h + 96)
	stage_y := f32(154) + 8
	draw_panel(&app.cache, stage_x, stage_y, stage_w, stage_h, 18, BG_2, BG, BORDER_SOFT)
	// No inner bezel: the stage is the deck container and the key grid is the
	// window inside it. Fill the available width rather than wrapping the
	// grid in a second frame.
	fx := stage_x + (stage_w - deck_w) * 0.5
	fy := stage_y + 24
	app.deck_fx = fx
	app.deck_fy = fy
	app.deck_ks = key_size
	app.deck_pad = 0
	app.deck_cols = cols
	app.deck_rows = rows
	app.deck_gap = gap

	for row in 0 ..< rows {
		for col in 0 ..< cols {
			index := row * cols + col
			key := config.find_key(page, index)
			if key == nil { continue }
			kx := fx + f32(col) * (key_size + gap)
			ky := fy + f32(row) * (key_size + gap)
			visual := app_build_visual(app, key)
			version := 0
			if len(key.steps) > 0 {
				step_index := app_key_step_index(app, key)
				if step_index >= 0 {
					version = step_index + 1
					if key.steps[step_index].action.kind == "plugin" && app.plugins != nil {
						version = version * 1000000 + plugins.plugin_display_version(app.plugins, fmt.tprintf("%s#ks%d", app_context(app, key), step_index))
					}
				}
			} else if key.action.kind == "plugin" && app.plugins != nil {
				version = plugins.plugin_display_version(app.plugins, app_context(app, key))
			}
			tex := draw_key_preview(&app.cache, index, int(key_size * 2), app.pressed_key == index, visual, version)
			if app.pressed_key != index {
				draw_panel(&app.cache, kx + 1, ky + 3, key_size, key_size, 13, render.Color{0, 0, 0, 90}, render.Color{0, 0, 0, 60})
			}
			if app.pressed_key == index {
				kx += 3; ky += 3
				draw_texture(app.renderer, tex, kx, ky, key_size - 6, key_size - 6)
			} else {
				draw_texture(app.renderer, tex, kx, ky, key_size, key_size)
			}
			if app_is_selected(app, index) {
				draw_panel(&app.cache, kx - 2, ky - 2, key_size + 4, key_size + 4, 15, render.Color{0, 0, 0, 0}, render.Color{0, 0, 0, 0}, render.Color{255, 255, 255, app.selected_key == index ? 200 : 120})
				draw_panel(&app.cache, kx - 6, ky - 6, key_size + 12, key_size + 12, 17, render.Color{0, 0, 0, 0}, render.Color{0, 0, 0, 0}, accent_tint(app, app.selected_key == index ? 90 : 55))
				if app.nav_region == .Deck && app.selected_key == index { ui_focus_outline(app, kx - 8, ky - 8, key_size + 16, key_size + 16) }
			} else if ui_hover(app, kx, ky, key_size, key_size) {
				draw_panel(&app.cache, kx - 2, ky - 2, key_size + 4, key_size + 4, 15, render.Color{0, 0, 0, 0}, render.Color{0, 0, 0, 0}, render.Color{255, 255, 255, 70})
			}
			if app.dragging && app_key_at(app, f32(app.mouse_x), f32(app.mouse_y)) == index {
				draw_panel(&app.cache, kx - 4, ky - 4, key_size + 8, key_size + 8, 16, render.Color{0, 0, 0, 0}, render.Color{0, 0, 0, 0}, app.accent)
			}
			if ui_click(app, kx, ky, key_size, key_size) && !app.marquee {
				mods := sdl2.GetModState()
				additive := .LCTRL in mods || .RCTRL in mods || .LSHIFT in mods || .RSHIFT in mods
				if additive {
					app_toggle_selected(app, index)
				} else {
					app_select_only(app, index)
				}
				app.selected_step = -1
				app.scroll_inspector = 0
			}
		}
	}

	if app.marquee {
		mx0 := min(app.marquee_x0, app.marquee_x1)
		my0 := min(app.marquee_y0, app.marquee_y1)
		mw := max(1, abs(app.marquee_x1 - app.marquee_x0))
		mh := max(1, abs(app.marquee_y1 - app.marquee_y0))
		draw_panel(&app.cache, mx0, my0, mw, mh, 4, accent_tint(app, 30), accent_tint(app, 12), accent_tint(app, 180))
	}

	hy := stage_y + stage_h - 58
	hint := "Click to edit  ·  Drag to swap  ·  Enter to assign"
	draw_text(&app.cache, hint, stage_x + 24, hy, 12, .Medium, TEXT_DIM, stage_w - 48)

}
