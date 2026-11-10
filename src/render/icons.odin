package render

import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"

ICON_SS :: 4

IconCanvas :: struct {
	w, h: int,
	px:   []u8, // coverage
}

icon_canvas_init :: proc(size: int) -> IconCanvas {
	w := max(1, size) * ICON_SS
	return IconCanvas{w, w, make([]u8, w * w)}
}

@(private)
ic_set :: proc(ic: ^IconCanvas, x, y: int) {
	if x >= 0 && y >= 0 && x < ic.w && y < ic.h {
		ic.px[y * ic.w + x] = 255
	}
}

@(private)
ic_erase :: proc(ic: ^IconCanvas, x, y: int) {
	if x >= 0 && y >= 0 && x < ic.w && y < ic.h {
		ic.px[y * ic.w + x] = 0
	}
}

@(private)
ic_px :: proc(ic: ^IconCanvas, v: f32) -> f32 {
	return v * f32(ic.w) / 24.0
}

@(private)
ic_line :: proc(ic: ^IconCanvas, x1, y1, x2, y2, width: f32) {
	ax, ay := ic_px(ic, x1), ic_px(ic, y1)
	bx, by := ic_px(ic, x2), ic_px(ic, y2)
	w := ic_px(ic, width)
	half := w * 0.5
	dx := bx - ax
	dy := by - ay
	length := math.sqrt(dx * dx + dy * dy)
	if length <= 0.0001 {
		ic_circle(ic, x1, y1, width * 0.5, true, 0)
		return
	}
	ux := dx / length
	uy := dy / length
	x0 := max(0, int(math.floor(min(ax, bx) - half - 1)))
	x1i := min(ic.w, int(math.ceil(max(ax, bx) + half + 1)))
	y0 := max(0, int(math.floor(min(ay, by) - half - 1)))
	y1i := min(ic.h, int(math.ceil(max(ay, by) + half + 1)))
	for py in y0 ..< y1i {
		for px in x0 ..< x1i {
			vx := f32(px) + 0.5 - ax
			vy := f32(py) + 0.5 - ay
			t := clamp(vx * ux + vy * uy, 0.0, length)
			ex := vx - ux * t
			ey := vy - uy * t
			if math.sqrt(ex * ex + ey * ey) <= half {
				ic_set(ic, px, py)
			}
		}
	}
}

@(private)
ic_polyline :: proc(ic: ^IconCanvas, pts: []Vec2, closed: bool, width: f32) {
	for i in 0 ..< len(pts) - 1 {
		ic_line(ic, pts[i].x, pts[i].y, pts[i+1].x, pts[i+1].y, width)
	}
	if closed && len(pts) > 2 {
		ic_line(ic, pts[len(pts)-1].x, pts[len(pts)-1].y, pts[0].x, pts[0].y, width)
	}
}

@(private)
ic_poly_fill :: proc(ic: ^IconCanvas, pts: []Vec2) {
	if len(pts) < 3 {
		return
	}
	minx, maxx := pts[0].x, pts[0].x
	miny, maxy := pts[0].y, pts[0].y
	for p in pts {
		minx = min(minx, p.x); maxx = max(maxx, p.x)
		miny = min(miny, p.y); maxy = max(maxy, p.y)
	}
	x0 := max(0, int(math.floor(ic_px(ic, minx))))
	x1 := min(ic.w, int(math.ceil(ic_px(ic, maxx))) + 1)
	y0 := max(0, int(math.floor(ic_px(ic, miny))))
	y1 := min(ic.h, int(math.ceil(ic_px(ic, maxy))) + 1)
	for py in y0 ..< y1 {
		sy := f32(py) + 0.5
		for px in x0 ..< x1 {
			sx := f32(px) + 0.5
			inside := false
			j := len(pts) - 1
			for i in 0 ..< len(pts) {
				yi := ic_px(ic, pts[i].y)
				yj := ic_px(ic, pts[j].y)
				if (yi > sy) != (yj > sy) {
					xint := (ic_px(ic, pts[j].x) - ic_px(ic, pts[i].x)) * (sy - yi) / (yj - yi) + ic_px(ic, pts[i].x)
					if sx < xint {
						inside = !inside
					}
				}
				j = i
			}
			if inside {
				ic_set(ic, px, py)
			}
		}
	}
}

@(private)
ic_circle :: proc(ic: ^IconCanvas, cx, cy, r: f32, filled: bool, stroke_w: f32) {
	ccx, ccy := ic_px(ic, cx), ic_px(ic, cy)
	rr := ic_px(ic, r)
	sw := ic_px(ic, stroke_w)
	x0 := max(0, int(math.floor(ccx - rr - sw - 1)))
	x1 := min(ic.w, int(math.ceil(ccx + rr + sw + 1)))
	y0 := max(0, int(math.floor(ccy - rr - sw - 1)))
	y1 := min(ic.h, int(math.ceil(ccy + rr + sw + 1)))
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			dx := f32(px) + 0.5 - ccx
			dy := f32(py) + 0.5 - ccy
			d := math.sqrt(dx * dx + dy * dy)
			if filled {
				if d <= rr {
					ic_set(ic, px, py)
				}
			} else {
				if abs(d - rr) <= sw * 0.5 {
					ic_set(ic, px, py)
				}
			}
		}
	}
}

@(private)
ic_erase_circle :: proc(ic: ^IconCanvas, cx, cy, r: f32) {
	ccx, ccy := ic_px(ic, cx), ic_px(ic, cy)
	rr := ic_px(ic, r)
	x0 := max(0, int(math.floor(ccx - rr - 1)))
	x1 := min(ic.w, int(math.ceil(ccx + rr + 1)))
	y0 := max(0, int(math.floor(ccy - rr - 1)))
	y1 := min(ic.h, int(math.ceil(ccy + rr + 1)))
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			dx := f32(px) + 0.5 - ccx
			dy := f32(py) + 0.5 - ccy
			if math.sqrt(dx * dx + dy * dy) <= rr {
				ic_erase(ic, px, py)
			}
		}
	}
}

@(private)
ic_round_rect :: proc(ic: ^IconCanvas, x, y, w, h, radius: f32, filled: bool, stroke_w: f32) {
	ax, ay := ic_px(ic, x), ic_px(ic, y)
	aw, ah := ic_px(ic, w), ic_px(ic, h)
	rr := ic_px(ic, radius)
	sw := ic_px(ic, stroke_w)
	cx := ax + aw * 0.5
	cy := ay + ah * 0.5
	hw := aw * 0.5
	hh := ah * 0.5
	x0 := max(0, int(math.floor(ax - sw - 1)))
	x1 := min(ic.w, int(math.ceil(ax + aw + sw + 1)))
	y0 := max(0, int(math.floor(ay - sw - 1)))
	y1 := min(ic.h, int(math.ceil(ay + ah + sw + 1)))
	for py in y0 ..< y1 {
		for px in x0 ..< x1 {
			pxf := f32(px) + 0.5
			pyf := f32(py) + 0.5
			qx := abs(pxf - cx) - (hw - rr)
			qy := abs(pyf - cy) - (hh - rr)
			out := math.sqrt(max(qx, 0.0) * max(qx, 0.0) + max(qy, 0.0) * max(qy, 0.0))
			d := out + min(max(qx, qy), 0.0) - rr
			if filled {
				if d <= 0 {
					ic_set(ic, px, py)
				}
			} else {
				if abs(d) <= sw * 0.5 {
					ic_set(ic, px, py)
				}
			}
		}
	}
}

@(private)
ic_arc :: proc(ic: ^IconCanvas, cx, cy, r, a0, a1, width: f32) {
	steps := max(4, int(abs(a1 - a0) * 12))
	prev := Vec2{ic_px(ic, cx + r * cosf(a0)), ic_px(ic, cy + r * sinf(a0))}
	for i in 1 ..= steps {
		t := f32(i) / f32(steps)
		a := a0 + (a1 - a0) * t
		p := Vec2{ic_px(ic, cx + r * cosf(a)), ic_px(ic, cy + r * sinf(a))}
		ic_line(ic, prev.x / f32(ic.w) * 24, prev.y / f32(ic.h) * 24, p.x / f32(ic.w) * 24, p.y / f32(ic.h) * 24, width)
		prev = p
	}
}

@(private)
ic_ellipse :: proc(ic: ^IconCanvas, cx, cy, rx, ry, width: f32, filled: bool) {
	steps := 64
	pts := make([]Vec2, steps)
	defer delete(pts)
	for i in 0 ..< steps {
		a := f32(i) / f32(steps) * PI_F * 2
		pts[i] = Vec2{cx + rx * cosf(a), cy + ry * sinf(a)}
	}
	if filled {
		ic_poly_fill(ic, pts)
	} else {
		ic_polyline(ic, pts, true, width)
	}
}

@(private)
KNOWN_ICONS := [?]string{
	"terminal", "globe", "folder", "calculator", "lock", "power", "volume",
	"volume_down", "mute", "mic", "mic_off", "prev", "play", "pause", "next",
	"stop", "record", "clock", "cpu", "music", "camera", "moon", "sun",
	"monitor", "bolt", "layers", "puzzle", "settings", "grid", "plus", "back",
	"chevron_right", "chevron_down", "search", "close", "check", "refresh",
	"trash", "external", "keyboard", "type", "sliders", "info", "home", "star",
	"shield", "battery", "wifi", "dot", "empty",
}

icon_known :: proc(name: string) -> bool {
	for known in KNOWN_ICONS { if name == known { return true } }
	return false
}

draw_icon_shapes :: proc(ic: ^IconCanvas, name: string) {
	switch name {
	case "terminal":
		ic_round_rect(ic, 2.5, 4, 19, 16, 2.6, false, 1.8)
		ic_polyline(ic, []Vec2{{7, 9}, {10.5, 12}, {7, 15}}, false, 1.9)
		ic_line(ic, 13, 15, 17.5, 15, 1.9)
	case "globe":
		ic_circle(ic, 12, 12, 8.7, false, 1.8)
		ic_ellipse(ic, 12, 12, 4.0, 8.7, 1.6, false)
		ic_line(ic, 3.3, 12, 20.7, 12, 1.6)
		ic_ellipse(ic, 12, 8.2, 6.4, 2.6, 1.4, false)
		ic_ellipse(ic, 12, 15.8, 6.4, 2.6, 1.4, false)
	case "folder":
		ic_polyline(ic, []Vec2{{3, 6.5}, {9, 6.5}, {11.2, 8.8}, {21, 8.8}, {21, 19}, {3, 19}}, true, 1.8)
	case "calculator":
		ic_round_rect(ic, 5, 3, 14, 18, 2.2, false, 1.8)
		ic_line(ic, 8, 7.5, 16, 7.5, 1.6)
		for row in 0 ..< 3 {
			for col in 0 ..< 3 {
				ic_circle(ic, 8.5 + f32(col) * 3.5, 12 + f32(row) * 3.2, 1.0, true, 0)
			}
		}
	case "lock":
		ic_round_rect(ic, 4.5, 10.5, 15, 10.5, 2.2, true, 0)
		ic_arc(ic, 12, 10.5, 4.2, PI_F, PI_F * 2, 2.0)
		ic_circle(ic, 12, 15.5, 1.2, true, 0)
	case "power":
		ic_arc(ic, 12, 13, 7.2, PI_F * 0.25, PI_F * 1.75, 1.9)
		ic_line(ic, 12, 3, 12, 10.5, 1.9)
	case "volume":
		ic_poly_fill(ic, []Vec2{{3.5, 9}, {7.5, 9}, {12.5, 4}, {12.5, 20}, {7.5, 15}, {3.5, 15}})
		ic_arc(ic, 13, 12, 4.2, -0.7, 0.7, 1.7)
		ic_arc(ic, 13, 12, 7.2, -0.8, 0.8, 1.7)
	case "volume_down":
		ic_poly_fill(ic, []Vec2{{3.5, 9}, {7.5, 9}, {12.5, 4}, {12.5, 20}, {7.5, 15}, {3.5, 15}})
		ic_arc(ic, 13, 12, 4.2, -0.7, 0.7, 1.7)
	case "mute":
		ic_poly_fill(ic, []Vec2{{3.5, 9}, {7.5, 9}, {12.5, 4}, {12.5, 20}, {7.5, 15}, {3.5, 15}})
		ic_line(ic, 14.5, 8.0, 21.0, 16.0, 2.2)
	case "mic":
		ic_round_rect(ic, 8.8, 2.6, 6.4, 12.0, 3.2, true, 0)
		ic_arc(ic, 12, 12.0, 6.0, 0, PI_F, 2.0)
		ic_line(ic, 12, 18.0, 12, 21.4, 2.0)
		ic_line(ic, 8.2, 21.4, 15.8, 21.4, 2.0)
	case "mic_off":
		ic_round_rect(ic, 8.8, 2.6, 6.4, 12.0, 3.2, true, 0)
		ic_arc(ic, 12, 12.0, 6.0, 0, PI_F, 2.0)
		ic_line(ic, 12, 18.0, 12, 21.4, 2.0)
		ic_line(ic, 8.2, 21.4, 15.8, 21.4, 2.0)
		ic_line(ic, 4.2, 4.2, 19.8, 19.8, 2.2)
	case "prev":
		ic_round_rect(ic, 4.5, 5, 2.4, 14, 1.0, true, 0)
		ic_poly_fill(ic, []Vec2{{18.5, 5}, {8.0, 12}, {18.5, 19}})
	case "play":
		ic_poly_fill(ic, []Vec2{{8, 4.5}, {20.5, 12}, {8, 19.5}})
	case "pause":
		ic_round_rect(ic, 6.5, 4.5, 3.8, 15, 1.4, true, 0)
		ic_round_rect(ic, 13.7, 4.5, 3.8, 15, 1.4, true, 0)
	case "next":
		ic_poly_fill(ic, []Vec2{{4, 5}, {14.5, 12}, {4, 19}})
		ic_round_rect(ic, 17.2, 5, 2.4, 14, 1.0, true, 0)
	case "stop":
		ic_round_rect(ic, 5.5, 5.5, 13, 13, 2.4, true, 0)
	case "record":
		ic_circle(ic, 12, 12, 6.2, true, 0)
	case "clock":
		ic_circle(ic, 12, 12, 8.7, false, 1.8)
		ic_polyline(ic, []Vec2{{12, 6.8}, {12, 12}, {15.6, 14.2}}, false, 1.9)
	case "cpu":
		ic_round_rect(ic, 5.5, 5.5, 13, 13, 1.6, false, 1.7)
		ic_round_rect(ic, 8.6, 8.6, 6.8, 6.8, 1.0, false, 1.5)
		xs := [3]f32{8.2, 12, 15.8}
		for x in xs {
			ic_line(ic, x, 2.5, x, 5.5, 1.5)
			ic_line(ic, x, 18.5, x, 21.5, 1.5)
		}
		ys := [3]f32{8.2, 12, 15.8}
		for y in ys {
			ic_line(ic, 2.5, y, 5.5, y, 1.5)
			ic_line(ic, 18.5, y, 21.5, y, 1.5)
		}
	case "music":
		ic_circle(ic, 8, 17.5, 3.2, true, 0)
		ic_line(ic, 11.2, 17.5, 11.2, 6, 1.9)
		ic_polyline(ic, []Vec2{{11.2, 6}, {17, 8}, {17, 11.2}}, false, 1.9)
	case "camera":
		ic_round_rect(ic, 2.5, 6.5, 19, 13, 2.6, false, 1.8)
		ic_circle(ic, 12, 13, 4.2, false, 1.7)
		ic_polyline(ic, []Vec2{{8.5, 6.5}, {9.5, 4.5}, {14.5, 4.5}, {15.5, 6.5}}, false, 1.6)
	case "moon":
		ic_circle(ic, 12, 12, 8.6, true, 0)
		ic_erase_circle(ic, 16.2, 9.2, 7.2)
	case "sun":
		ic_circle(ic, 12, 12, 4.0, true, 0)
		for i in 0 ..< 8 {
			a := f32(i) * PI_F / 4
			ic_line(ic, 12 + 6.2 * cosf(a), 12 + 6.2 * sinf(a), 12 + 9.2 * cosf(a), 12 + 9.2 * sinf(a), 1.7)
		}
	case "monitor":
		ic_round_rect(ic, 2.5, 3.5, 19, 12.5, 2.0, false, 1.8)
		ic_line(ic, 12, 16, 12, 20, 1.7)
		ic_line(ic, 8, 20, 16, 20, 1.7)
	case "bolt":
		ic_poly_fill(ic, []Vec2{{13.5, 2}, {5, 13}, {11, 13}, {9.5, 22}, {19.5, 10}, {13, 10}})
	case "layers":
		ic_polyline(ic, []Vec2{{12, 2.8}, {21, 8}, {12, 13.2}, {3, 8}}, true, 1.7)
		ic_polyline(ic, []Vec2{{3, 12}, {12, 17.2}, {21, 12}}, false, 1.7)
		ic_polyline(ic, []Vec2{{3, 16}, {12, 21.2}, {21, 16}}, false, 1.7)
	case "puzzle":
		ic_round_rect(ic, 4.5, 4.5, 15, 15, 2.2, true, 0)
		ic_erase_circle(ic, 12, 4.5, 2.5)
		ic_erase_circle(ic, 19.5, 12, 2.5)
		ic_erase_circle(ic, 12, 19.5, 2.5)
		ic_erase_circle(ic, 4.5, 12, 2.5)
	case "settings":
		ic_circle(ic, 12, 12, 3.2, false, 1.8)
		ic_circle(ic, 12, 12, 7.4, false, 1.6)
		for i in 0 ..< 8 {
			a := f32(i) * PI_F / 4 + PI_F / 8
			ic_line(ic, 12 + 7.2 * cosf(a), 12 + 7.2 * sinf(a), 12 + 9.4 * cosf(a), 12 + 9.4 * sinf(a), 2.2)
		}
	case "grid":
		ic_round_rect(ic, 3.5, 3.5, 7.2, 7.2, 1.6, true, 0)
		ic_round_rect(ic, 13.3, 3.5, 7.2, 7.2, 1.6, true, 0)
		ic_round_rect(ic, 3.5, 13.3, 7.2, 7.2, 1.6, true, 0)
		ic_round_rect(ic, 13.3, 13.3, 7.2, 7.2, 1.6, true, 0)
	case "plus":
		ic_line(ic, 12, 4, 12, 20, 2.4)
		ic_line(ic, 4, 12, 20, 12, 2.4)
	case "back":
		ic_line(ic, 4, 12, 20, 12, 2.0)
		ic_polyline(ic, []Vec2{{10, 6}, {4, 12}, {10, 18}}, false, 2.0)
	case "chevron_right":
		ic_polyline(ic, []Vec2{{9, 6}, {15, 12}, {9, 18}}, false, 2.0)
	case "chevron_down":
		ic_polyline(ic, []Vec2{{6, 9}, {12, 15}, {18, 9}}, false, 2.0)
	case "search":
		ic_circle(ic, 10, 10, 6.2, false, 1.9)
		ic_line(ic, 14.7, 14.7, 20, 20, 1.9)
	case "close":
		ic_line(ic, 6, 6, 18, 18, 2.0)
		ic_line(ic, 18, 6, 6, 18, 2.0)
	case "check":
		ic_polyline(ic, []Vec2{{5, 12}, {10, 17}, {19, 7}}, false, 2.2)
	case "refresh":
		ic_arc(ic, 12, 12, 7.2, -0.6, 4.2, 1.8)
		ic_polyline(ic, []Vec2{{15.5, 3.8}, {20.5, 7.2}, {17.2, 9.5}}, false, 1.8)
	case "trash":
		ic_line(ic, 4, 7, 20, 7, 1.8)
		ic_polyline(ic, []Vec2{{6, 7}, {7.2, 20}, {16.8, 20}, {18, 7}}, false, 1.8)
		ic_line(ic, 9, 4.5, 15, 4.5, 1.6)
		ic_line(ic, 10, 10, 10, 17, 1.4)
		ic_line(ic, 14, 10, 14, 17, 1.4)
	case "external":
		ic_polyline(ic, []Vec2{{4, 10}, {4, 20}, {14, 20}, {14, 10}}, false, 1.8)
		ic_line(ic, 10, 14, 20, 4, 1.9)
		ic_polyline(ic, []Vec2{{14, 4}, {20, 4}, {20, 10}}, false, 1.9)
	case "keyboard":
		ic_round_rect(ic, 2, 6.5, 20, 11, 2.2, false, 1.7)
		for row in 0 ..< 3 {
			for col in 0 ..< 6 {
				ic_circle(ic, 5.0 + f32(col) * 2.8, 9.5 + f32(row) * 2.6, 0.9, true, 0)
			}
		}
	case "type":
		ic_line(ic, 5, 5.5, 19, 5.5, 2.0)
		ic_line(ic, 12, 5.5, 12, 19, 2.0)
		ic_line(ic, 9, 19, 15, 19, 2.0)
	case "sliders":
		ys := [3]f32{7, 12, 17}
		ks := [3]f32{8, 16, 11}
		for y, i in ys {
			ic_line(ic, 3, y, 21, y, 1.6)
			ic_circle(ic, ks[i], y, 2.4, true, 0)
		}
	case "info":
		ic_circle(ic, 12, 12, 8.7, false, 1.8)
		ic_circle(ic, 12, 7.5, 1.2, true, 0)
		ic_line(ic, 12, 10.5, 12, 17, 2.0)
	case "home":
		ic_polyline(ic, []Vec2{{3, 11}, {12, 3}, {21, 11}}, false, 1.9)
		ic_polyline(ic, []Vec2{{6, 11}, {6, 20}, {18, 20}, {18, 11}}, false, 1.8)
	case "star":
		pts := make([]Vec2, 10)
		defer delete(pts)
		for i in 0 ..< 10 {
			a := -PI_F / 2 + f32(i) * PI_F / 5
			r: f32 = i % 2 == 0 ? 8.6 : 3.8
			pts[i] = Vec2{12 + r * cosf(a), 12 + r * sinf(a)}
		}
		ic_poly_fill(ic, pts)
	case "shield":
		ic_polyline(ic, []Vec2{{12, 2.5}, {20, 5.5}, {20, 12}, {12, 21.5}, {4, 12}, {4, 5.5}}, true, 1.8)
	case "battery":
		ic_round_rect(ic, 2.5, 7, 16.5, 10, 2.0, false, 1.7)
		ic_round_rect(ic, 19.5, 10, 2, 4, 0.8, true, 0)
		ic_round_rect(ic, 5, 9, 10, 6, 1.0, true, 0)
	case "wifi":
		rs := [3]f32{4.5, 7.5, 10.5}
		for r in rs {
			ic_arc(ic, 12, 17, r, -PI_F * 0.75, -PI_F * 0.25, 1.8)
		}
		ic_circle(ic, 12, 18.5, 1.2, true, 0)
	case "dot":
		ic_circle(ic, 12, 12, 3.2, true, 0)
	case "empty":
		ic_circle(ic, 12, 12, 1.6, true, 0)
	case:
		ic_circle(ic, 12, 12, 6, false, 1.8)
	}
}

Icon_Cache :: struct {
	m: map[string][]u8,
}

ICON_CACHE_MAX :: 256

icon_cache_trim :: proc() {
	if len(icon_cache.m) < ICON_CACHE_MAX { return }
	for key, value in icon_cache.m {
		delete(key)
		delete(value)
	}
	clear(&icon_cache.m)
}

icon_cache: Icon_Cache

icon_rgba :: proc(name: string, size: int, col: Color) -> []u8 {
	key := fmt.aprintf("%s|%d|%d,%d,%d,%d", name, size, col.r, col.g, col.b, col.a)
	if cached, ok := icon_cache.m[key]; ok {
		out := make([]u8, len(cached))
		copy(out, cached)
		delete(key)
		return out
	}
	icon_cache_trim()
	if strings.contains(name, "/") && os.exists(name) {
		if img, iw, ih, loaded := load_image(name); loaded {
			out := make([]u8, size * size * 4)
			for y in 0 ..< size {
				for x in 0 ..< size {
					sx := clamp(x * iw / size, 0, iw - 1)
					sy := clamp(y * ih / size, 0, ih - 1)
					si := (sy * iw + sx) * 4
					di := (y * size + x) * 4
					out[di+0] = img[si+0]
					out[di+1] = img[si+1]
					out[di+2] = img[si+2]
					out[di+3] = u8(u32(img[si+3]) * u32(col.a) / 255)
				}
			}
			delete(img)
			icon_cache.m[key] = out
			clone := make([]u8, len(out))
			copy(clone, out)
			return clone
		}
	}
	ic := icon_canvas_init(size)
	defer delete(ic.px)
	draw_icon_shapes(&ic, name)
	out := make([]u8, size * size * 4)
	ss := ICON_SS
	for y in 0 ..< size {
		for x in 0 ..< size {
			sum: u32 = 0
			for sy in 0 ..< ss {
				for sx in 0 ..< ss {
					sum += u32(ic.px[(y * ss + sy) * ic.w + (x * ss + sx)])
				}
			}
			cov := f32(sum) / f32(ss * ss)
			i := (y * size + x) * 4
			out[i+0] = col.r
			out[i+1] = col.g
			out[i+2] = col.b
			out[i+3] = u8(clamp(cov * f32(col.a), 0, 255))
		}
	}
	icon_cache.m[key] = out
	clone := make([]u8, len(out))
	copy(clone, out)
	return clone
}

draw_icon :: proc(c: ^Canvas, name: string, x, y, size: f32, col: Color) {
	px := int(math.round(x))
	py := int(math.round(y))
	sz := max(1, int(math.round(size)))
	rgba := icon_rgba(name, sz, col)
	defer delete(rgba)
	for yy in 0 ..< sz {
		for xx in 0 ..< sz {
			i := (yy * sz + xx) * 4
			a := rgba[i+3]
			if a == 0 {
				continue
			}
			blend_px(c, px + xx, py + yy, Color{rgba[i], rgba[i+1], rgba[i+2], a})
		}
	}
}

draw_logo :: proc(c: ^Canvas, x, y, size: f32, accent, accent2: Color) {
	sz := max(1, int(math.round(size)))
	grad := canvas_init(sz, sz)
	defer canvas_destroy(&grad)
	fill_round_rect_gradient(&grad, 0, 0, f32(sz), f32(sz), f32(sz) * 0.28, accent, accent2)
	// Sowilo-inspired rune mark.
	stroke_line(&grad, f32(sz) * 0.63, f32(sz) * 0.18, f32(sz) * 0.37, f32(sz) * 0.48, f32(sz) * 0.085, WHITE)
	stroke_line(&grad, f32(sz) * 0.37, f32(sz) * 0.48, f32(sz) * 0.61, f32(sz) * 0.52, f32(sz) * 0.085, WHITE)
	stroke_line(&grad, f32(sz) * 0.61, f32(sz) * 0.52, f32(sz) * 0.35, f32(sz) * 0.82, f32(sz) * 0.085, WHITE)
	canvas_blit(c, &grad, int(math.round(x)), int(math.round(y)))
}
