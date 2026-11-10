package render

import "core:math"
import "core:strings"

Key_Style :: enum {
	Icon,
	Icon_Label,
	Title,
	Value,
}

Key_Visual :: struct {
	label:     string,
	icon:      string,
	bg:        string,
	fg:        string,
	title:     string,
	subtitle:  string,
	style:     Key_Style,
	empty:     bool,
	pressed:   bool,
	image:     []u8,
	image_w:   int,
	image_h:   int,
	dimmed:    bool,
}

preset_gradient :: proc(name: string) -> (top, bottom: Color) {
	switch name {
	case "indigo":  return Color{108, 92, 231, 255}, Color{67, 56, 202, 255}
	case "violet":  return Color{168, 85, 247, 255}, Color{124, 58, 237, 255}
	case "cyan":    return Color{6, 182, 212, 255}, Color{8, 145, 178, 255}
	case "emerald": return Color{16, 185, 129, 255}, Color{5, 150, 105, 255}
	case "amber":   return Color{245, 158, 11, 255}, Color{217, 119, 6, 255}
	case "rose":    return Color{244, 63, 94, 255}, Color{190, 18, 60, 255}
	case "slate":   return Color{51, 65, 85, 255}, Color{30, 41, 59, 255}
	case "midnight":return Color{30, 41, 59, 255}, Color{15, 23, 42, 255}
	case "graphite":return Color{39, 39, 42, 255}, Color{24, 24, 27, 255}
	case "ocean":   return Color{14, 165, 233, 255}, Color{37, 99, 235, 255}
	case "sunset":  return Color{249, 115, 22, 255}, Color{219, 39, 119, 255}
	case "forest":  return Color{34, 197, 94, 255}, Color{21, 128, 61, 255}
	case "plum":    return Color{192, 38, 211, 255}, Color{126, 34, 206, 255}
	case "steel":   return Color{71, 85, 105, 255}, Color{51, 65, 85, 255}
	case "crimson": return Color{239, 68, 68, 255}, Color{185, 28, 28, 255}
	}
	if strings.has_prefix(name, "#") {
		base := color_hex(name, Color{108, 92, 231, 255})
		return base, color_brighten(base, -0.38)
	}
	return Color{51, 65, 85, 255}, Color{30, 41, 59, 255}
}

@(private)
draw_image_rounded :: proc(c: ^Canvas, img: []u8, iw, ih: int, x, y, w, h, radius: f32) {
	if img == nil || iw <= 0 || ih <= 0 || w <= 0 || h <= 0 {
		return
	}
	r := clamp(radius, 0.0, min(w, h) * 0.5)
	cx := x + w * 0.5
	cy := y + h * 0.5
	hw := w * 0.5
	hh := h * 0.5
	x0 := max(0, int(math.floor(x - 1)))
	x1 := min(c.w, int(math.ceil(x + w + 1)))
	y0 := max(0, int(math.floor(y - 1)))
	y1 := min(c.h, int(math.ceil(y + h + 1)))
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			d := sd_round_rect(f32(px) + 0.5, f32(py) + 0.5, cx, cy, hw, hh, r)
			cov := clamp(0.5 - d, 0.0, 1.0)
			if cov <= 0 {
				continue
			}
			u := (f32(px) + 0.5 - x) / w
			v := (f32(py) + 0.5 - y) / h
			sx := clamp(u * f32(iw), 0, f32(iw - 1))
			sy := clamp(v * f32(ih), 0, f32(ih - 1))
			ix := int(sx)
			iy := int(sy)
			fx := sx - f32(ix)
			fy := sy - f32(iy)
			ix1 := min(iw - 1, ix + 1)
			iy1 := min(ih - 1, iy + 1)
			c00 := img[(iy * iw + ix) * 4 : (iy * iw + ix) * 4 + 4]
			c10 := img[(iy * iw + ix1) * 4 : (iy * iw + ix1) * 4 + 4]
			c01 := img[(iy1 * iw + ix) * 4 : (iy1 * iw + ix) * 4 + 4]
			c11 := img[(iy1 * iw + ix1) * 4 : (iy1 * iw + ix1) * 4 + 4]
			col := Color {
				u8(clamp((f32(c00[0]) * (1 - fx) + f32(c10[0]) * fx) * (1 - fy) + (f32(c01[0]) * (1 - fx) + f32(c11[0]) * fx) * fy, 0, 255)),
				u8(clamp((f32(c00[1]) * (1 - fx) + f32(c10[1]) * fx) * (1 - fy) + (f32(c01[1]) * (1 - fx) + f32(c11[1]) * fx) * fy, 0, 255)),
				u8(clamp((f32(c00[2]) * (1 - fx) + f32(c10[2]) * fx) * (1 - fy) + (f32(c01[2]) * (1 - fx) + f32(c11[2]) * fx) * fy, 0, 255)),
				u8(clamp((f32(c00[3]) * (1 - fx) + f32(c10[3]) * fx) * (1 - fy) + (f32(c01[3]) * (1 - fx) + f32(c11[3]) * fx) * fy, 0, 255)),
			}
			blend_px(c, px, py, col, cov)
		}
	}
}

@(private)
draw_fitted_text :: proc(
	c: ^Canvas,
	text: string,
	x, baseline, max_width: f32,
	size: f32,
	kind: Font_Kind,
	col: Color,
	align: Text_Align,
	min_size: f32 = 8,
) {
	if len(text) == 0 {
		return
	}
	sz := size
	for sz > min_size && measure_text(text, sz, kind) > max_width {
		sz -= 0.5
	}
	draw_text(c, text, x, baseline, sz, kind, col, max_width, align)
}

render_key :: proc(v: Key_Visual, size: int) -> Canvas {
	c := canvas_init(size, size)
	s := f32(size)
	u := s / 72.0

	top, bottom: Color
	if v.empty {
		top = Color{30, 36, 48, 255}
		bottom = Color{18, 22, 31, 255}
	} else {
		top, bottom = preset_gradient(v.bg)
	}
	if v.pressed {
		top = color_brighten(top, 0.18)
		bottom = color_brighten(bottom, 0.12)
	}
	fill_round_rect_gradient(&c, 0, 0, s, s, 12.0 * u, top, bottom)

	// Soft top sheen and inner edge.
	sheen_top := Color{255, 255, 255, v.empty ? 10 : 26}
	sheen_bot := Color{255, 255, 255, 0}
	fill_round_rect_gradient(&c, 2 * u, 2 * u, s - 4 * u, s * 0.46, 10 * u, sheen_top, sheen_bot)
	stroke_round_rect(&c, 0.5 * u, 0.5 * u, s - 1 * u, s - 1 * u, 12.0 * u, 1.0 * u, Color{255, 255, 255, v.empty ? 18 : 38})
	if v.pressed {
		stroke_round_rect(&c, 1.0 * u, 1.0 * u, s - 2 * u, s - 2 * u, 11 * u, 1.4 * u, Color{255, 255, 255, 70})
	}

	fg := color_hex(v.fg, WHITE)
	if v.empty {
		fg = Color{148, 163, 184, 190}
	}
	if v.dimmed {
		fg.a = u8(f32(fg.a) * 0.55)
	}

	if v.image != nil {
		draw_image_rounded(&c, v.image, v.image_w, v.image_h, 0, 0, s, s, 12.0 * u)
		// subtle frame over custom art
		stroke_round_rect(&c, 0.5 * u, 0.5 * u, s - 1 * u, s - 1 * u, 12.0 * u, 1.0 * u, Color{255, 255, 255, 38})
		if v.style != .Icon && len(v.title) > 0 {
			fill_round_rect(&c, 0, s * 0.62, s, s * 0.38, 12 * u, Color{0, 0, 0, 150})
			draw_fitted_text(&c, v.title, s * 0.5, s * 0.88, s * 0.78, 10.5 * u, .SemiBold, WHITE, .Center, 7 * u)
		}
		return c
	}

	if v.empty {
		draw_icon(&c, "plus", s * 0.5 - 8 * u, s * 0.5 - 8 * u, 16 * u, Color{148, 163, 184, 190})
		return c
	}

	switch v.style {
	case .Icon:
		if len(v.icon) == 0 {
			// An icon-only style with no icon must not render a blank tile.
			if len(v.label) > 0 {
				draw_fitted_text(&c, v.label, s * 0.5, s * 0.5 + 5 * u, s * 0.82, 16 * u, .Bold, fg, .Center, 9 * u)
			} else {
				draw_icon(&c, "dot", s * 0.5 - 16 * u, s * 0.5 - 16 * u, 32 * u, fg)
			}
		} else {
			icon_size := 34.0 * u
			icon_x := s * 0.5 - icon_size * 0.5
			icon_y := s * 0.5 - icon_size * 0.5
			draw_icon(&c, v.icon, icon_x + 1 * u, icon_y + 1 * u, icon_size, Color{0, 0, 0, 80})
			draw_icon(&c, v.icon, icon_x, icon_y, icon_size, fg)
		}
	case .Icon_Label:
		icon_size := 26.0 * u
		icon_x := s * 0.5 - icon_size * 0.5
		icon_y := 10.0 * u
		if len(v.label) == 0 {
			icon_y = s * 0.5 - icon_size * 0.5
		}
		draw_icon(&c, v.icon, icon_x + 1 * u, icon_y + 1 * u, icon_size, Color{0, 0, 0, 80})
		draw_icon(&c, v.icon, icon_x, icon_y, icon_size, fg)
		if len(v.label) > 0 {
			draw_fitted_text(&c, v.label, s * 0.5, s - 9.0 * u, s * 0.84, 10.5 * u, .SemiBold, Color{0, 0, 0, 90}, .Center, 8 * u)
			draw_fitted_text(&c, v.label, s * 0.5, s - 10.0 * u, s * 0.84, 10.5 * u, .SemiBold, fg, .Center, 8 * u)
		}
	case .Title:
		draw_icon(&c, v.icon, s * 0.5 - 6.5 * u, 7.0 * u, 13 * u, Color{fg.r, fg.g, fg.b, u8(f32(fg.a) * 0.85)})
		title := v.title
		if len(title) == 0 {
			title = v.label
		}
		draw_fitted_text(&c, title, s * 0.5, s * 0.62 + 1 * u, s * 0.80, 21.0 * u, .Bold, Color{0, 0, 0, 100}, .Center, 10 * u)
		draw_fitted_text(&c, title, s * 0.5, s * 0.62, s * 0.80, 21.0 * u, .Bold, fg, .Center, 10 * u)
		if len(v.subtitle) > 0 {
			draw_fitted_text(&c, v.subtitle, s * 0.5, s * 0.82 + 1 * u, s * 0.78, 8.0 * u, .Medium, Color{0, 0, 0, 90}, .Center, 6 * u)
			draw_fitted_text(&c, v.subtitle, s * 0.5, s * 0.82, s * 0.78, 8.0 * u, .Medium, Color{fg.r, fg.g, fg.b, u8(f32(fg.a) * 0.8)}, .Center, 6 * u)
		}
	case .Value:
		draw_icon(&c, v.icon, s * 0.5 - 6.0 * u, 6.5 * u, 12 * u, Color{fg.r, fg.g, fg.b, u8(f32(fg.a) * 0.85)})
		title := v.title
		if len(title) == 0 {
			title = v.label
		}
		draw_fitted_text(&c, title, s * 0.5, s * 0.64 + 1 * u, s * 0.82, 23.0 * u, .Bold, Color{0, 0, 0, 100}, .Center, 10 * u)
		draw_fitted_text(&c, title, s * 0.5, s * 0.64, s * 0.82, 23.0 * u, .Bold, fg, .Center, 10 * u)
		if len(v.subtitle) > 0 {
			draw_fitted_text(&c, v.subtitle, s * 0.5, s * 0.84 + 1 * u, s * 0.80, 7.5 * u, .Medium, Color{0, 0, 0, 90}, .Center, 6 * u)
			draw_fitted_text(&c, v.subtitle, s * 0.5, s * 0.84, s * 0.80, 7.5 * u, .Medium, Color{fg.r, fg.g, fg.b, u8(f32(fg.a) * 0.8)}, .Center, 6 * u)
		}
	}
	return c
}
