package main

import "core:fmt"
import "core:strings"
import "vendor:sdl2"
import "starkad:render"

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
	draw_text(&app.cache, fmt.tprintf("%d passed · %d warning(s) · %d failed", app.doctor_report.passed, app.doctor_report.warned, app.doctor_report.failed), px + 28, py + 82, 11, .SemiBold, app.doctor_report.failed > 0 ? RED : (app.doctor_report.warned > 0 ? AMBER : GREEN))
	if ui_icon_button(app, px + pw - 48, py + 18, 28, "close") { app_doctor_close(app) }

	list_top := py + 102
	row_h: f32 = 48
	y := list_top
	for check in app.doctor_report.checks {
		if y + row_h > py + ph - 64 { break }
		col := TEXT_DIM
		switch check.status {
		case .Pass: col = GREEN
		case .Warn: col = AMBER
		case .Fail: col = RED
		case .Info: col = TEXT_MUTED
		}
		draw_panel(&app.cache, px + 20, y + 8, 7, 7, 3, col, col)
		draw_text(&app.cache, check.label, px + 38, y + 20, 12, .SemiBold, TEXT, 170)
		draw_text(&app.cache, check.value, px + 208, y + 20, 12, .Medium, col, pw - 236)
		if len(check.hint) > 0 {
			draw_text(&app.cache, check.hint, px + 38, y + 36, 11, .Medium, TEXT_DIM, pw - 76)
		}
		draw_line(app.renderer, px + 20, y + row_h - 1, px + pw - 20, y + row_h - 1, BORDER_SOFT)
		y += row_h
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
