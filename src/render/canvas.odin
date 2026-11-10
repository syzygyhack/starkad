package render

import "core:math"
import "core:strconv"
import "core:strings"

Color :: struct {
	r, g, b, a: u8,
}

PI_F :: f32(3.14159265358979323846)

cosf :: proc(a: f32) -> f32 {
	return f32(math.cos(f64(a)))
}

sinf :: proc(a: f32) -> f32 {
	return f32(math.sin(f64(a)))
}

TRANSPARENT :: Color{0, 0, 0, 0}
WHITE       :: Color{255, 255, 255, 255}
BLACK       :: Color{0, 0, 0, 255}

color_hex :: proc(hex: string, fallback: Color = WHITE) -> Color {
	s := strings.trim_space(hex)
	if len(s) > 0 && s[0] == '#' {
		s = s[1:]
	}
	if len(s) == 3 {
		r, rok := strconv.parse_u64_of_base(s[0:1], 16)
		g, gok := strconv.parse_u64_of_base(s[1:2], 16)
		b, bok := strconv.parse_u64_of_base(s[2:3], 16)
		if rok && gok && bok {
			return Color{u8(r * 17), u8(g * 17), u8(b * 17), 255}
		}
	}
	if len(s) == 6 {
		v, ok := strconv.parse_u64_of_base(s, 16)
		if ok {
			return Color{u8((v >> 16) & 0xff), u8((v >> 8) & 0xff), u8(v & 0xff), 255}
		}
	}
	if len(s) == 8 {
		v, ok := strconv.parse_u64_of_base(s, 16)
		if ok {
			return Color{u8((v >> 24) & 0xff), u8((v >> 16) & 0xff), u8((v >> 8) & 0xff), u8(v & 0xff)}
		}
	}
	return fallback
}

color_lerp :: proc(a, b: Color, t: f32) -> Color {
	tt := clamp(t, 0.0, 1.0)
	return Color {
		u8(clamp(f32(a.r) + (f32(b.r) - f32(a.r)) * tt, 0, 255)),
		u8(clamp(f32(a.g) + (f32(b.g) - f32(a.g)) * tt, 0, 255)),
		u8(clamp(f32(a.b) + (f32(b.b) - f32(a.b)) * tt, 0, 255)),
		u8(clamp(f32(a.a) + (f32(b.a) - f32(a.a)) * tt, 0, 255)),
	}
}

color_brighten :: proc(c: Color, amount: f32) -> Color {
	if amount >= 0 {
		return Color {
			u8(clamp(f32(c.r) + (255.0 - f32(c.r)) * amount, 0, 255)),
			u8(clamp(f32(c.g) + (255.0 - f32(c.g)) * amount, 0, 255)),
			u8(clamp(f32(c.b) + (255.0 - f32(c.b)) * amount, 0, 255)),
			c.a,
		}
	}
	f := 1.0 + amount
	return Color{u8(f32(c.r) * f), u8(f32(c.g) * f), u8(f32(c.b) * f), c.a}
}

color_alpha :: proc(c: Color, a: u8) -> Color {
	return Color{c.r, c.g, c.b, a}
}

Canvas :: struct {
	w, h: int,
	px:   []u8,
}

canvas_init :: proc(w, h: int) -> Canvas {
	return Canvas{w, h, make([]u8, w * h * 4)}
}

canvas_destroy :: proc(c: ^Canvas) {
	if c.px != nil {
		delete(c.px)
		c.px = nil
	}
}

canvas_clear :: proc(c: ^Canvas, col: Color = TRANSPARENT) {
	for y in 0 ..< c.h {
		for x in 0 ..< c.w {
			i := (y * c.w + x) * 4
			c.px[i+0] = col.r
			c.px[i+1] = col.g
			c.px[i+2] = col.b
			c.px[i+3] = col.a
		}
	}
}

@(private)
blend_px :: proc(c: ^Canvas, x, y: int, col: Color, coverage: f32 = 1.0) {
	if x < 0 || y < 0 || x >= c.w || y >= c.h {
		return
	}
	a := (f32(col.a) / 255.0) * clamp(coverage, 0.0, 1.0)
	if a <= 0.0 {
		return
	}
	i := (y * c.w + x) * 4
	dst_a := f32(c.px[i+3]) / 255.0
	out_a := a + dst_a * (1.0 - a)
	if out_a <= 0.0 {
		return
	}
	sr := f32(col.r) / 255.0
	sg := f32(col.g) / 255.0
	sb := f32(col.b) / 255.0
	dr := f32(c.px[i+0]) / 255.0
	dg := f32(c.px[i+1]) / 255.0
	db := f32(c.px[i+2]) / 255.0
	c.px[i+0] = u8(clamp((sr * a + dr * dst_a * (1.0 - a)) / out_a * 255.0, 0, 255))
	c.px[i+1] = u8(clamp((sg * a + dg * dst_a * (1.0 - a)) / out_a * 255.0, 0, 255))
	c.px[i+2] = u8(clamp((sb * a + db * dst_a * (1.0 - a)) / out_a * 255.0, 0, 255))
	c.px[i+3] = u8(clamp(out_a * 255.0, 0, 255))
}

canvas_blit :: proc(dst: ^Canvas, src: ^Canvas, dx, dy: int) {
	for y in 0 ..< src.h {
		for x in 0 ..< src.w {
			i := (y * src.w + x) * 4
			a := src.px[i+3]
			if a == 0 {
				continue
			}
			blend_px(dst, dx + x, dy + y, Color{src.px[i], src.px[i+1], src.px[i+2], a})
		}
	}
}

// Signed distance to a rounded rectangle. Negative is inside.
@(private)
sd_round_rect :: proc(px, py, cx, cy, hw, hh, r: f32) -> f32 {
	qx := abs(px - cx) - (hw - r)
	qy := abs(py - cy) - (hh - r)
	out := math.sqrt(max(qx, 0.0) * max(qx, 0.0) + max(qy, 0.0) * max(qy, 0.0))
	return out + min(max(qx, qy), 0.0) - r
}

fill_round_rect :: proc(c: ^Canvas, x, y, w, h, radius: f32, col: Color) {
	if w <= 0 || h <= 0 {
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
			if cov > 0 {
				blend_px(c, px, py, col, cov)
			}
		}
	}
}

stroke_round_rect :: proc(c: ^Canvas, x, y, w, h, radius, width: f32, col: Color) {
	if w <= 0 || h <= 0 || width <= 0 {
		return
	}
	r := clamp(radius, 0.0, min(w, h) * 0.5)
	cx := x + w * 0.5
	cy := y + h * 0.5
	hw := w * 0.5
	hh := h * 0.5
	half := width * 0.5
	x0 := max(0, int(math.floor(x - width - 1)))
	x1 := min(c.w, int(math.ceil(x + w + width + 1)))
	y0 := max(0, int(math.floor(y - width - 1)))
	y1 := min(c.h, int(math.ceil(y + h + width + 1)))
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			d := sd_round_rect(f32(px) + 0.5, f32(py) + 0.5, cx, cy, hw, hh, r)
			cov := clamp(half + 0.5 - abs(d), 0.0, 1.0)
			if cov > 0 {
				blend_px(c, px, py, col, cov)
			}
		}
	}
}

fill_round_rect_gradient :: proc(c: ^Canvas, x, y, w, h, radius: f32, top, bottom: Color) {
	if w <= 0 || h <= 0 {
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
		t := clamp((f32(py) + 0.5 - y) / h, 0.0, 1.0)
		col := color_lerp(top, bottom, t)
		for px in x0 ..< x1 {
			d := sd_round_rect(f32(px) + 0.5, f32(py) + 0.5, cx, cy, hw, hh, r)
			cov := clamp(0.5 - d, 0.0, 1.0)
			if cov > 0 {
				blend_px(c, px, py, col, cov)
			}
		}
	}
}

fill_circle :: proc(c: ^Canvas, cx, cy, radius: f32, col: Color) {
	x0 := max(0, int(math.floor(cx - radius - 1)))
	x1 := min(c.w, int(math.ceil(cx + radius + 1)))
	y0 := max(0, int(math.floor(cy - radius - 1)))
	y1 := min(c.h, int(math.ceil(cy + radius + 1)))
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			d := math.sqrt((f32(px) + 0.5 - cx) * (f32(px) + 0.5 - cx) + (f32(py) + 0.5 - cy) * (f32(py) + 0.5 - cy))
			cov := clamp(radius + 0.5 - d, 0.0, 1.0)
			if cov > 0 {
				blend_px(c, px, py, col, cov)
			}
		}
	}
}

stroke_circle :: proc(c: ^Canvas, cx, cy, radius, width: f32, col: Color) {
	x0 := max(0, int(math.floor(cx - radius - width - 1)))
	x1 := min(c.w, int(math.ceil(cx + radius + width + 1)))
	y0 := max(0, int(math.floor(cy - radius - width - 1)))
	y1 := min(c.h, int(math.ceil(cy + radius + width + 1)))
	half := width * 0.5
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			d := math.sqrt((f32(px) + 0.5 - cx) * (f32(px) + 0.5 - cx) + (f32(py) + 0.5 - cy) * (f32(py) + 0.5 - cy))
			cov := clamp(half + 0.5 - abs(d - radius), 0.0, 1.0)
			if cov > 0 {
				blend_px(c, px, py, col, cov)
			}
		}
	}
}

stroke_line :: proc(c: ^Canvas, x1, y1, x2, y2, width: f32, col: Color) {
	dx := x2 - x1
	dy := y2 - y1
	length := math.sqrt(dx * dx + dy * dy)
	if length <= 0.0001 {
		fill_circle(c, x1, y1, width * 0.5, col)
		return
	}
	half := width * 0.5
	x0 := max(0, int(math.floor(min(x1, x2) - half - 1)))
	xx1 := min(c.w, int(math.ceil(max(x1, x2) + half + 1)))
	y0 := max(0, int(math.floor(min(y1, y2) - half - 1)))
	yy1 := min(c.h, int(math.ceil(max(y1, y2) + half + 1)))
	ux := dx / length
	uy := dy / length
	for py in y0 ..< yy1 {
		for px in x0 ..< xx1 {
			vx := f32(px) + 0.5 - x1
			vy := f32(py) + 0.5 - y1
			t := clamp(vx * ux + vy * uy, 0.0, length)
			ex := vx - ux * t
			ey := vy - uy * t
			dist := math.sqrt(ex * ex + ey * ey)
			cov := clamp(half + 0.5 - dist, 0.0, 1.0)
			if cov > 0 {
				blend_px(c, px, py, col, cov)
			}
		}
	}
}

fill_polygon :: proc(c: ^Canvas, points: []Vec2, col: Color) {
	if len(points) < 3 {
		return
	}
	minx, maxx := points[0].x, points[0].x
	miny, maxy := points[0].y, points[0].y
	for p in points {
		minx = min(minx, p.x)
		maxx = max(maxx, p.x)
		miny = min(miny, p.y)
		maxy = max(maxy, p.y)
	}
	x0 := max(0, int(math.floor(minx)))
	x1 := min(c.w, int(math.ceil(maxx)) + 1)
	y0 := max(0, int(math.floor(miny)))
	y1 := min(c.h, int(math.ceil(maxy)) + 1)
	for py in y0 ..< y1 {
		sy := f32(py) + 0.5
		for px in x0 ..< x1 {
			sx := f32(px) + 0.5
			inside := false
			j := len(points) - 1
			for i in 0 ..< len(points) {
				yi := points[i].y
				yj := points[j].y
				if (yi > sy) != (yj > sy) {
					xint := (points[j].x - points[i].x) * (sy - yi) / (yj - yi) + points[i].x
					if sx < xint {
						inside = !inside
					}
				}
				j = i
			}
			if inside {
				blend_px(c, px, py, col)
			}
		}
	}
}

Vec2 :: struct {
	x, y: f32,
}
