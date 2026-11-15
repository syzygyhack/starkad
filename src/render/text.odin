package render

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:unicode/utf8"
import stbtt "vendor:stb/truetype"

Font_Kind :: enum {
	Regular,
	Medium,
	SemiBold,
	Bold,
}

Text_Align :: enum {
	Left,
	Center,
	Right,
}

Font_Registry :: struct {
	loaded: bool,
	data:   [4][]byte,
	info:   [4]stbtt.fontinfo,
}

fonts: Font_Registry

load_fonts :: proc(assets_dir: string) -> bool {
	names := [4]string{"Inter-Regular.ttf", "Inter-Medium.ttf", "Inter-SemiBold.ttf", "Inter-Bold.ttf"}
	ok := true
	for name, i in names {
		path := fmt.tprintf("%s/fonts/%s", assets_dir, name)
		data, err := os.read_entire_file_from_path(path, context.allocator)
		if err != nil {
			fmt.eprintln("starkad: could not load font", path, err)
			ok = false
			continue
		}
		fonts.data[i] = data
		if !stbtt.InitFont(&fonts.info[i], raw_data(data), 0) {
			fmt.eprintln("starkad: invalid font", path)
			ok = false
		}
	}
	fonts.loaded = ok
	return ok
}

@(private)
font_info :: proc(kind: Font_Kind) -> ^stbtt.fontinfo {
	return &fonts.info[int(kind)]
}

text_metrics :: proc(size: f32, kind: Font_Kind) -> (ascent, descent, line_gap: f32) {
	info := font_info(kind)
	a, d, lg: i32
	stbtt.GetFontVMetrics(info, &a, &d, &lg)
	scale := stbtt.ScaleForPixelHeight(info, size)
	return f32(a) * scale, f32(d) * scale, f32(lg) * scale
}

text_height :: proc(size: f32, kind: Font_Kind) -> f32 {
	a, d, _ := text_metrics(size, kind)
	return a - d
}

measure_text :: proc(text: string, size: f32, kind: Font_Kind) -> f32 {
	if !fonts.loaded || len(text) == 0 {
		return 0
	}
	info := font_info(kind)
	scale := stbtt.ScaleForPixelHeight(info, size)
	width: f32 = 0
	prev_glyph: i32 = 0
	remaining := text
	for len(remaining) > 0 {
		r, n := utf8.decode_rune_in_string(remaining)
		if n <= 0 {
			break
		}
		remaining = remaining[n:]
		if r == '\n' {
			break
		}
		glyph := stbtt.FindGlyphIndex(info, r)
		adv, lsb: i32
		stbtt.GetCodepointHMetrics(info, r, &adv, &lsb)
		width += f32(adv) * scale
		if prev_glyph != 0 {
			width += f32(stbtt.GetGlyphKernAdvance(info, prev_glyph, glyph)) * scale
		}
		prev_glyph = glyph
	}
	return width
}

@(private)
truncate_to_width :: proc(text: string, size: f32, kind: Font_Kind, max_width: f32) -> string {
	if measure_text(text, size, kind) <= max_width {
		return text
	}
	ell := "..."
	ell_w := measure_text(ell, size, kind)
	width: f32 = 0
	prev_glyph: i32 = 0
	remaining := text
	cut := 0
	for len(remaining) > 0 {
		r, n := utf8.decode_rune_in_string(remaining)
		if n <= 0 {
			break
		}
		glyph := stbtt.FindGlyphIndex(font_info(kind), r)
		adv, lsb: i32
		stbtt.GetCodepointHMetrics(font_info(kind), r, &adv, &lsb)
		scale := stbtt.ScaleForPixelHeight(font_info(kind), size)
		next := width + f32(adv) * scale
		if prev_glyph != 0 {
			next += f32(stbtt.GetGlyphKernAdvance(font_info(kind), prev_glyph, glyph)) * scale
		}
		if next + ell_w > max_width {
			break
		}
		width = next
		prev_glyph = glyph
		remaining = remaining[n:]
		cut += n
	}
	return strings.concatenate({text[:cut], ell})
}

draw_text :: proc(
	c: ^Canvas,
	text: string,
	x, baseline: f32,
	size: f32,
	kind: Font_Kind,
	col: Color,
	max_width: f32 = 0,
	align: Text_Align = .Left,
) -> f32 {
	if !fonts.loaded || len(text) == 0 {
		return 0
	}
	s := text
	if max_width > 0 {
		s = truncate_to_width(s, size, kind, max_width)
	}
	defer if s != text { delete(s) }
	width := measure_text(s, size, kind)
	start_x := x
	switch align {
	case .Center:
		start_x = x - width * 0.5
	case .Right:
		start_x = x - width
	case .Left:
	}
	info := font_info(kind)
	scale := stbtt.ScaleForPixelHeight(info, size)
	pen := start_x
	prev_glyph: i32 = 0
	remaining := s
	for len(remaining) > 0 {
		r, n := utf8.decode_rune_in_string(remaining)
		if n <= 0 {
			break
		}
		remaining = remaining[n:]
		if r == '\n' {
			break
		}
		glyph := stbtt.FindGlyphIndex(info, r)
		if prev_glyph != 0 {
			pen += f32(stbtt.GetGlyphKernAdvance(info, prev_glyph, glyph)) * scale
		}
		gw, gh, gx, gy: i32
		bitmap := stbtt.GetCodepointBitmap(info, scale, scale, r, &gw, &gh, &gx, &gy)
		if bitmap != nil && gw > 0 && gh > 0 {
			for by in 0 ..< int(gh) {
				for bx in 0 ..< int(gw) {
					cov := f32(bitmap[by * int(gw) + bx]) / 255.0
					if cov > 0 {
						px := int(math.round(pen + f32(gx) + f32(bx)))
						py := int(math.round(baseline + f32(gy) + f32(by)))
						blend_px(c, px, py, col, cov)
					}
				}
			}
			stbtt.FreeBitmap(bitmap, nil)
		}
		adv, lsb: i32
		stbtt.GetCodepointHMetrics(info, r, &adv, &lsb)
		pen += f32(adv) * scale
		prev_glyph = glyph
	}
	return width
}

draw_text_wrapped :: proc(
	c: ^Canvas,
	text: string,
	x, y: f32,
	size: f32,
	kind: Font_Kind,
	col: Color,
	max_width: f32,
	line_height: f32 = 0,
) -> f32 {
	if !fonts.loaded || len(text) == 0 {
		return 0
	}
	lh := line_height
	if lh <= 0 {
		a, d, lg := text_metrics(size, kind)
		lh = a - d + lg + 2
	}
	baseline := y + text_height(size, kind)
	words := strings.fields(text)
	if len(words) == 0 {
		return 0
	}
	line := ""
	lines := 0
	for word in words {
		candidate := word
		if len(line) > 0 {
			candidate = strings.concatenate({line, " ", word}, context.temp_allocator)
		}
		if measure_text(candidate, size, kind) > max_width && len(line) > 0 {
			draw_text(c, line, x, baseline, size, kind, col)
			baseline += lh
			lines += 1
			line = word
		} else {
			line = candidate
		}
	}
	if len(line) > 0 {
		draw_text(c, line, x, baseline, size, kind, col)
		lines += 1
	}
	return f32(lines) * lh
}

// Renders text into a fresh RGBA canvas with a transparent background.
render_text_canvas :: proc(text: string, size: f32, kind: Font_Kind, col: Color, max_width: f32 = 0) -> Canvas {
	w := int(math.ceil(measure_text(text, size, kind))) + 4
	h := int(math.ceil(text_height(size, kind))) + 4
	if max_width > 0 {
		w = int(math.ceil(min(max_width, f32(w)))) + 4
	}
	if w < 1 { w = 1 }
	if h < 1 { h = 1 }
	c := canvas_init(w, h)
	a, _, _ := text_metrics(size, kind)
	draw_text(&c, text, 2, 2 + a, size, kind, col, max_width)
	return c
}
