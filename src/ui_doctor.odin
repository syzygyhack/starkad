package main

DOCTOR_ROW_H :: 58

import "core:fmt"
import "core:strings"
import "vendor:sdl2"
import "starkad:render"

doctor_draw_hint :: proc(app: ^App, text: string, x, y, max_w: f32) {
	remaining := text
	for line in 0 ..< 2 {
		if len(remaining) == 0 { break }
		if render.measure_text(remaining, 11, .Medium) <= max_w {
			draw_text(&app.cache, remaining, x, y + f32(line) * 13, 11, .Medium, TEXT_DIM)
			break
		}
		cut := 0
		for i in 1 ..= len(remaining) {
			if remaining[i - 1] == ' ' && render.measure_text(remaining[:i - 1], 11, .Medium) <= max_w {
				cut = i - 1
			}
		}
		if cut == 0 { cut = len(remaining) }
		draw_text(&app.cache, remaining[:cut], x, y + f32(line) * 13, 11, .Medium, TEXT_DIM)
		remaining = strings.trim_space(remaining[cut:])
	}
}

ui_doctor_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(780, f32(app.width) - 32)
	ph: f32 = min(620, f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Setup check", px + 28, py + 40, 20, .Bold, TEXT)
	draw_text(&app.cache, "The things that usually stop a deck from working.", px + 28, py + 60, 11, .Medium, TEXT_MUTED, pw - 76)
	if len(app.doctor_report.checks) == 0 {
		draw_text(&app.cache, "No results — run the check again.", px + 28, py + 84, 11, .SemiBold, AMBER)
	} else {
		summary_col := app.doctor_report.failed > 0 ? RED : (app.doctor_report.warned > 0 ? AMBER : (app.doctor_report.passed > 0 ? GREEN : TEXT_MUTED))
		draw_text(&app.cache, fmt.tprintf("%d passed · %d warning(s) · %d failed · %d info", app.doctor_report.passed, app.doctor_report.warned, app.doctor_report.failed, app.doctor_report.informed), px + 28, py + 82, 11, .SemiBold, summary_col)
	}
	if ui_icon_button(app, px + pw - 48, py + 18, 28, "close") { app_doctor_close(app) }

	list_top := py + 102
	list_bottom := py + ph - 64
	visible := list_bottom - list_top
	content: f32 = 0
	for check in app.doctor_report.checks { content += len(check.hint) > 0 ? f32(DOCTOR_ROW_H) : 38 }
	app.doctor_scroll = clamp(app.doctor_scroll, 0, max(0, content - visible))
	draw_clip(app.renderer, px + 14, list_top, pw - 28, visible)
	app.clip_active = true
	app.clip_x = px + 14
	app.clip_y = list_top
	app.clip_w = pw - 28
	app.clip_h = visible
	y := list_top - app.doctor_scroll
	for check in app.doctor_report.checks {
		col := TEXT_DIM
		switch check.status {
		case .Pass: col = GREEN
		case .Warn: col = AMBER
		case .Fail: col = RED
		case .Info: col = TEXT_MUTED
		}
		draw_panel(&app.cache, px + 20, y + 9, 9, 9, 4, col, col)
		draw_text(&app.cache, check.label, px + 38, y + 20, 12, .SemiBold, TEXT, 170)
		draw_text(&app.cache, check.value, px + 208, y + 20, 12, .Medium, col, pw - 236)
		if len(check.hint) > 0 {
			doctor_draw_hint(app, check.hint, px + 38, y + 36, pw - 82)
		}
		rh := len(check.hint) > 0 ? f32(DOCTOR_ROW_H) : 38
		draw_line(app.renderer, px + 20, y + rh - 1, px + pw - 20, y + rh - 1, BORDER_SOFT)
		y += rh
	}
	draw_clip_reset(app.renderer)
	app.clip_active = false
	if content > visible && visible > 0 {
		thumb_h := max(32, visible * visible / content)
		thumb_y := list_top + (visible - thumb_h) * (app.doctor_scroll / max(1, content - visible))
		draw_panel(&app.cache, px + pw - 12, list_top, 4, visible, 2, BORDER_SOFT, BORDER_SOFT)
		draw_panel(&app.cache, px + pw - 12, thumb_y, 4, thumb_h, 2, accent_tint(app, 190), accent_tint(app, 150))
	}

	fy := py + ph - 54
	draw_line(app.renderer, px + 20, fy - 8, px + pw - 20, fy - 8, BORDER_SOFT)
	if ui_button(app, px + 20, fy, 132, 34, "Copy report", "info") {
		text := doctor_report_text(&app.doctor_report)
		cs := strings.clone_to_cstring(text)
		_ = sdl2.SetClipboardText(cs)
		delete(cs)
		delete(text)
		app_toast(app, "Setup report copied")
	}
	if ui_button(app, px + pw - 132, fy, 112, 34, "Close", "check", true) { app_doctor_close(app) }
}
