package main

import "core:fmt"
import "core:os"
import "starkad:render"

hash_pixels :: proc(px: []u8) -> u64 {
	h: u64 = 1469598103934665603
	for b in px { h = (h ~ u64(b)) * 1099511628211 }
	return h
}

main :: proc() {
	ok := render.load_fonts("assets")
	fmt.println("fonts loaded:", ok)
	if !ok { os.exit(1) }

	visuals := []render.Key_Visual{
		{label = "Terminal", icon = "terminal", bg = "indigo", fg = "#FFFFFF", style = .Icon_Label},
		{label = "Browser", icon = "globe", bg = "ocean", fg = "#FFFFFF", style = .Icon_Label},
		{label = "Play", icon = "play", bg = "emerald", fg = "#FFFFFF", style = .Icon_Label},
		{label = "Clock", icon = "clock", bg = "cyan", fg = "#FFFFFF", style = .Title, title = "14:32", subtitle = "Thursday"},
		{label = "CPU", icon = "cpu", bg = "sunset", fg = "#FFFFFF", style = .Value, title = "23%", subtitle = "system load"},
		{label = "", icon = "bolt", bg = "violet", fg = "#FFFFFF", style = .Icon_Label},
		{empty = true},
	}

	sheet := render.canvas_init(144 * 4 + 60, 144 * 2 + 40)
	defer render.canvas_destroy(&sheet)
	render.canvas_clear(&sheet, render.Color{11, 13, 18, 255})

	for v, i in visuals {
		c := render.render_key(v, 144)
		defer render.canvas_destroy(&c)
		x := 20 + (i % 4) * 154
		y := 20 + (i / 4) * 154
		render.canvas_blit(&sheet, &c, x, y)
	}

	png := render.encode_png(sheet.px, sheet.w, sheet.h)
	if len(png) == 0 { fmt.eprintln("FAIL: key sheet PNG is empty"); os.exit(1) }
	if os.write_entire_file("tests/keys.png", png) != nil { fmt.eprintln("FAIL: could not write key sheet"); os.exit(1) }
	fmt.println("sheet:", sheet.w, sheet.h, "png bytes:", len(png))

	// Icon sheet
	icons := []string{
		"terminal", "globe", "folder", "calculator", "power", "volume", "mute", "volume_down",
		"prev", "play", "pause", "next", "stop", "record", "clock", "cpu",
		"music", "camera", "moon", "sun", "monitor", "bolt", "layers", "puzzle",
		"settings", "grid", "plus", "back", "search", "close", "check", "refresh",
		"trash", "external", "keyboard", "type", "sliders", "info", "home", "star",
	}
	icon_sheet := render.canvas_init(8 * 80 + 40, 5 * 90 + 40)
	defer render.canvas_destroy(&icon_sheet)
	render.canvas_clear(&icon_sheet, render.Color{16, 19, 26, 255})
	for name, i in icons {
		x := 20 + (i % 8) * 80
		y := 20 + (i / 8) * 90
		render.draw_icon(&icon_sheet, name, f32(x + 10), f32(y), 48, render.WHITE)
		render.draw_text(&icon_sheet, name, f32(x + 10), f32(y + 70), 9, .Regular, render.Color{148, 163, 184, 255}, 0, .Left)
	}
	ipng := render.encode_png(icon_sheet.px, icon_sheet.w, icon_sheet.h)
	if len(ipng) == 0 { fmt.eprintln("FAIL: icon sheet PNG is empty"); os.exit(1) }
	if os.write_entire_file("tests/icons.png", ipng) != nil { fmt.eprintln("FAIL: could not write icon sheet"); os.exit(1) }
	fmt.println("icon sheet:", icon_sheet.w, icon_sheet.h, "png bytes:", len(ipng))

	// Every supported icon must produce visible, distinct pixels. Compare each
	// small icon canvas against a known-unknown fallback so a missing glyph
	// cannot hide behind the sheet background or labels.
	check_icons := []string{
		"terminal", "globe", "folder", "calculator", "lock", "power", "volume", "volume_down",
		"mute", "mic", "mic_off", "prev", "play", "pause", "next", "stop",
		"record", "clock", "cpu", "music", "camera", "moon", "sun", "monitor",
		"bolt", "layers", "puzzle", "settings", "grid", "plus", "back", "chevron_right",
		"chevron_down", "search", "close", "check", "refresh", "trash", "external", "keyboard",
		"type", "sliders", "info", "home", "star", "shield", "battery", "wifi", "dot",
	}
	fallback := render.canvas_init(48, 48)
	defer render.canvas_destroy(&fallback)
	render.canvas_clear(&fallback, render.Color{0, 0, 0, 255})
	render.draw_icon(&fallback, "__definitely_unknown_icon__", 0, 0, 48, render.WHITE)
	fallback_hash := hash_pixels(fallback.px)
	clear := render.canvas_init(48, 48)
	render.canvas_clear(&clear, render.Color{0, 0, 0, 255})
	clear_hash := hash_pixels(clear.px)
	render.canvas_destroy(&clear)
	for name in check_icons {
		icon_canvas := render.canvas_init(48, 48)
		render.canvas_clear(&icon_canvas, render.Color{0, 0, 0, 255})
		render.draw_icon(&icon_canvas, name, 0, 0, 48, render.WHITE)
		icon_hash := hash_pixels(icon_canvas.px)
		render.canvas_destroy(&icon_canvas)
		if icon_hash == clear_hash || icon_hash == fallback_hash {
			fmt.eprintln("FAIL: icon has no unique visible output:", name)
			os.exit(1)
		}
	}

	// JPEG for device
	c := render.render_key(visuals[0], 72)
	defer render.canvas_destroy(&c)
	jpg := render.encode_jpeg(c.px, c.w, c.h, 92, true)
	if len(jpg) == 0 { fmt.eprintln("FAIL: key JPEG is empty"); os.exit(1) }
	if os.write_entire_file("tests/key72.jpg", jpg) != nil { fmt.eprintln("FAIL: could not write key JPEG"); os.exit(1) }
	fmt.println("jpeg bytes:", len(jpg))
}
