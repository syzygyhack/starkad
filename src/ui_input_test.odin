package main

import "core:fmt"
import "vendor:sdl2"
import "starkad:actions"
import "starkad:render"

app_input_test_open :: proc(app: ^App) {
	if app.focus != .None { app_commit_field(app) }
	app.input_test_return_settings = app.modal == .Settings
	app.modal = .Input_Test
	app.focus = .Input_Test
	clear(&app.text_buf)
	app.text_cursor = 0
	sdl2.StartTextInput()
}

app_input_test_close :: proc(app: ^App) {
	app.modal = app.input_test_return_settings ? .Settings : .None
	app.input_test_return_settings = false
	app.focus = .None
	clear(&app.text_buf)
	app.text_cursor = 0
	sdl2.StopTextInput()
}

ui_input_test_modal :: proc(app: ^App) {
	draw_panel(&app.cache, 0, 0, f32(app.width), f32(app.height), 0, render.Color{0, 0, 0, 160}, render.Color{0, 0, 0, 160})
	pw: f32 = min(620, f32(app.width) - 32)
	ph: f32 = min(438, f32(app.height) - 32)
	px := (f32(app.width) - pw) * 0.5
	py := (f32(app.height) - ph) * 0.5
	draw_shadow(&app.cache, px, py, pw, ph, 20, 140)
	draw_panel(&app.cache, px, py, pw, ph, 20, PANEL_2, PANEL, BORDER)
	draw_text(&app.cache, "Input test", px + 24, py + 40, 20, .Bold, TEXT)
	draw_text(&app.cache, "Send a real string and a harmless hotkey through the active backend.", px + 24, py + 60, 11, .Medium, TEXT_MUTED, pw - 64)
	if ui_icon_button(app, px + pw - 48, py + 18, 28, "close") { app_input_test_close(app) }

	caps := actions.detect_capabilities()
	row_y := py + 88
	ui_env_row(app, px + 16, row_y, pw - 32, "Session", len(caps.desktop) > 0 ? fmt.tprintf("%s · %s", caps.session, caps.desktop) : caps.session, true)
	ui_env_row(app, px + 16, row_y + 30, pw - 32, "Hotkeys", caps.hotkey, caps.hotkey != "none")
	ui_env_row(app, px + 16, row_y + 60, pw - 32, "Text input", caps.text, caps.text != "none")
	ui_env_row(app, px + 16, row_y + 90, pw - 32, "App focus", actions.focus_backend(), actions.focus_backend() != "none")

	ui_settings_field_label(app, "TEST TEXT", px + 24, py + 196)
	_ = ui_text_field(app, .Input_Test, px + 24, py + 204, pw - 48, 38, "", "Click here, then Send test text")
	if ui_button(app, px + 24, py + 258, 172, 34, "Send test text", "type", true) {
		ok := actions.run_text("Starkad input test")
		if ok {
			app_toast(app, fmt.tprintf("Text sent via %s", caps.text))
		} else {
			err := actions.input_last_error()
			app_toast(app, len(err) > 0 ? fmt.tprintf("Input failed: %s", err) : "Text input failed")
		}
	}
	if ui_button(app, px + 204, py + 258, 156, 34, "Test hotkey", "keyboard") {
		ok := actions.run_hotkey("ctrl+alt+shift+F12")
		if ok {
			app_toast(app, fmt.tprintf("Hotkey sent via %s", caps.hotkey))
		} else {
			err := actions.input_last_error()
			app_toast(app, len(err) > 0 ? fmt.tprintf("Input failed: %s", err) : "Hotkey failed")
		}
	}
	draw_text(&app.cache, "Hotkey test sends Ctrl+Alt+Shift+F12; use a text editor to verify it.", px + 24, py + 308, 11, .Medium, TEXT_DIM, pw - 48)
	draw_text(&app.cache, "The text field stays focused, so a successful text test appears above.", px + 24, py + 326, 11, .Medium, TEXT_DIM, pw - 48)
	if ui_button(app, px + pw - 132, py + ph - 48, 112, 34, "Close", "check") { app_input_test_close(app) }
}
