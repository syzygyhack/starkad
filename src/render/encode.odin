package render

import "base:runtime"
import "core:c"
import "core:os"
import stbi "vendor:stb/image"


@(private)
jpeg_write_cb :: proc "c" (ctx: rawptr, data: rawptr, size: c.int) {
	context = runtime.default_context()
	buf := cast(^[dynamic]u8)ctx
	if size <= 0 {
		return
	}
	bytes := ([^]u8)(data)[:size]
	append(buf, ..bytes)
}

@(private)
png_write_cb :: proc "c" (ctx: rawptr, data: rawptr, size: c.int) {
	context = runtime.default_context()
	buf := cast(^[dynamic]u8)ctx
	if size <= 0 {
		return
	}
	bytes := ([^]u8)(data)[:size]
	append(buf, ..bytes)
}

@(private)
rgba_to_rgb :: proc(rgba: []u8, w, h: int, flip_x, flip_y: bool) -> []u8 {
	rgb := make([]u8, w * h * 3)
	for y in 0 ..< h {
		for x in 0 ..< w {
			sx := x
			sy := y
			if flip_x {
				sx = w - 1 - x
			}
			if flip_y {
				sy = h - 1 - y
			}
			si := (sy * w + sx) * 4
			di := (y * w + x) * 3
			rgb[di+0] = rgba[si+0]
			rgb[di+1] = rgba[si+1]
			rgb[di+2] = rgba[si+2]
		}
	}
	return rgb
}

// Rotate RGBA 90 degrees counter-clockwise (Stream Deck Mini key orientation).
rotate_rgba90 :: proc(rgba: []u8, w, h: int) -> []u8 {
	out := make([]u8, w * h * 4)
	for y in 0 ..< w {
		for x in 0 ..< h {
			sx := w - 1 - y
			sy := x
			si := (sy * w + sx) * 4
			di := (y * h + x) * 4
			out[di+0] = rgba[si+0]
			out[di+1] = rgba[si+1]
			out[di+2] = rgba[si+2]
			out[di+3] = rgba[si+3]
		}
	}
	return out
}

encode_jpeg :: proc(rgba: []u8, w, h, quality: int, flip_x: bool = true, flip_y: bool = true) -> []u8 {
	rgb := rgba_to_rgb(rgba, w, h, flip_x, flip_y)
	defer delete(rgb)
	buf: [dynamic]u8
	res := stbi.write_jpg_to_func(jpeg_write_cb, &buf, c.int(w), c.int(h), 3, raw_data(rgb), c.int(clamp(quality, 1, 100)))
	if res == 0 {
		return nil
	}
	return buf[:]
}

encode_bmp :: proc(rgba: []u8, w, h: int, flip_x: bool = true, flip_y: bool = true) -> []u8 {
	rgb := rgba_to_rgb(rgba, w, h, flip_x, flip_y)
	defer delete(rgb)
	buf: [dynamic]u8
	res := stbi.write_bmp_to_func(jpeg_write_cb, &buf, c.int(w), c.int(h), 3, raw_data(rgb))
	if res == 0 {
		return nil
	}
	return buf[:]
}

encode_png :: proc(rgba: []u8, w, h: int, flip_vertical: bool = false) -> []u8 {
	if flip_vertical {
		flipped := make([]u8, len(rgba))
		defer delete(flipped)
		for y in 0 ..< h {
			copy(flipped[(h - 1 - y) * w * 4:(h - y) * w * 4], rgba[y * w * 4:(y + 1) * w * 4])
		}
		buf: [dynamic]u8
		res := stbi.write_png_to_func(png_write_cb, &buf, c.int(w), c.int(h), 4, raw_data(flipped), c.int(w * 4))
		if res == 0 { return nil }
		return buf[:]
	}
	buf: [dynamic]u8
	res := stbi.write_png_to_func(png_write_cb, &buf, c.int(w), c.int(h), 4, raw_data(rgba), c.int(w * 4))
	if res == 0 {
		return nil
	}
	return buf[:]
}

load_image :: proc(path: string) -> ([]u8, int, int, bool) {
	info, serr := os.stat(path, context.temp_allocator)
	if serr != nil || info.type != .Regular || info.size > 32 * 1024 * 1024 {
		return nil, 0, 0, false
	}
	data, err := os.read_entire_file_from_path(path, context.allocator)
	if err != nil {
		return nil, 0, 0, false
	}
	defer delete(data)
	w, h, channels: c.int
	if stbi.info_from_memory(raw_data(data), c.int(len(data)), &w, &h, &channels) == 0 ||
	   w <= 0 || h <= 0 || w > 2048 || h > 2048 || i64(w) * i64(h) > 4 * 1024 * 1024 {
		return nil, 0, 0, false
	}
	px := stbi.load_from_memory(raw_data(data), c.int(len(data)), &w, &h, &channels, 4)
	if px == nil || w <= 0 || h <= 0 || w > 2048 || h > 2048 || i64(w) * i64(h) > 4 * 1024 * 1024 {
		if px != nil { stbi.image_free(px) }
		return nil, 0, 0, false
	}
	defer stbi.image_free(px)
	out := make([]u8, int(w) * int(h) * 4)
	copy(out, ([^]u8)(px)[:len(out)])
	return out, int(w), int(h), true
}

// load_image_limited downsamples large key art before it enters the app cache.
// The deck's largest key is 120 px and previews draw at a small multiple of
// that; a 256 px ceiling keeps a page of photos well under the cache budget
// while preserving detail at every supported key size.
load_image_limited :: proc(path: string, max_dim: int) -> ([]u8, int, int, bool) {
	px, w, h, ok := load_image(path)
	if !ok { return nil, 0, 0, false }
	if max_dim <= 0 || (w <= max_dim && h <= max_dim) { return px, w, h, true }
	scale := min(f32(max_dim) / f32(w), f32(max_dim) / f32(h))
	dw := max(1, int(f32(w) * scale))
	dh := max(1, int(f32(h) * scale))
	out := make([]u8, dw * dh * 4)
	defer delete(px)
	for y in 0 ..< dh {
		sy := min(h - 1, y * h / dh)
		for x in 0 ..< dw {
			sx := min(w - 1, x * w / dw)
			si := (sy * w + sx) * 4
			di := (y * dw + x) * 4
			out[di + 0] = px[si + 0]
			out[di + 1] = px[si + 1]
			out[di + 2] = px[si + 2]
			out[di + 3] = px[si + 3]
		}
	}
	return out, dw, dh, true
}
