package screensaver

import "core:c"
import "core:c/libc"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "core:time"
import "core:sys/posix"
import stbi "vendor:stb/image"
import "starkad:render"

MAX_DIM :: 8192
MAX_SOURCE_BYTES :: 64 * 1024 * 1024
MAX_DECODED_BYTES :: 256 * 1024 * 1024
MAX_FRAMES :: 300

Fit :: enum {
	Cover,
	Contain,
	Stretch,
}

Frame :: struct {
	px:       []u8,
	w:        int,
	h:        int,
	delay_ms: int,
}

Source :: struct {
	frames:   []Frame,
	animated: bool,
}

fit_from_string :: proc(value: string) -> Fit {
	switch value {
	case "contain": return .Contain
	case "stretch": return .Stretch
	}
	return .Cover
}

fit_name :: proc(fit: Fit) -> string {
	switch fit {
	case .Cover: return "cover"
	case .Contain: return "contain"
	case .Stretch: return "stretch"
	}
	return "cover"
}

destroy :: proc(source: ^Source) {
	if source == nil { return }
	for &frame in source.frames {
		if frame.px != nil { delete(frame.px) }
		frame.px = nil
	}
	delete(source.frames)
	source.frames = nil
	source.animated = false
}

@(private)
copy_frame :: proc(px: [^]u8, w, h, delay_ms: int) -> Frame {
	out := make([]u8, w * h * 4)
	copy(out, px[:len(out)])
	return Frame{px = out, w = w, h = h, delay_ms = delay_ms}
}


@(private)
skip_gif_subblocks :: proc(data: []u8, start: int) -> int {
	pos := start
	for pos < len(data) {
		n := int(data[pos])
		pos += 1
		if n == 0 { return pos }
		pos += n
	}
	return len(data)
}

// Count image descriptors without decoding. This lets the loader reject a
// hostile GIF before stb allocates every frame.
gif_frame_count :: proc(data: []u8) -> int {
	if len(data) < 13 { return 0 }
	if data[0] != 'G' || data[1] != 'I' || data[2] != 'F' { return 0 }
	pos := 13
	packed := data[10]
	if packed & 0x80 != 0 {
		pos += 3 << ((packed & 0x07) + 1)
	}
	count := 0
	for pos < len(data) {
		switch data[pos] {
		case 0x3B:
			return count
		case 0x2C:
			count += 1
			if pos + 10 > len(data) { return count }
			local := data[pos + 9]
			pos += 10
			if local & 0x80 != 0 {
				pos += 3 << ((local & 0x07) + 1)
			}
			pos += 1 // LZW minimum code size
			pos = skip_gif_subblocks(data, pos)
		case 0x21:
			if pos + 2 > len(data) { return count }
			pos += 2
			pos = skip_gif_subblocks(data, pos)
		case:
			return count
		}
	}
	return count
}


@(private)
gif_uses_previous_disposal :: proc(data: []u8) -> bool {
	if len(data) < 13 { return false }
	if data[0] != 'G' || data[1] != 'I' || data[2] != 'F' { return false }
	pos := 13
	packed := data[10]
	if packed & 0x80 != 0 {
		pos += 3 << ((packed & 0x07) + 1)
	}
	for pos < len(data) {
		switch data[pos] {
		case 0x3B:
			return false
		case 0x21:
			if pos + 2 > len(data) { return false }
			label := data[pos + 1]
			pos += 2
			if label == 0xF9 && pos < len(data) {
				size := int(data[pos])
				if size >= 4 && pos + 1 < len(data) {
					packed_gce := data[pos + 1]
					if (packed_gce >> 2) & 0x07 == 3 {
						return true
					}
				}
			}
			pos = skip_gif_subblocks(data, pos)
		case 0x2C:
			if pos + 10 > len(data) { return false }
			local := data[pos + 9]
			pos += 10
			if local & 0x80 != 0 {
				pos += 3 << ((local & 0x07) + 1)
			}
			pos += 1
			pos = skip_gif_subblocks(data, pos)
		case:
			return false
		}
	}
	return false
}


// ffmpeg fallback for GIFs using disposal method 3, where stb 2.30's
// multi-frame history pointer is unsafe. Output is raw RGBA at the source
// size; frame timing is normalized to 100 ms. Missing ffmpeg simply falls
// back to the still frame handled by the caller.
@(private)
load_gif_ffmpeg :: proc(path: string, w, h: int) -> (Source, bool) {
	if w <= 0 || h <= 0 { return {}, false }
	frame_bytes := w * h * 4
	if frame_bytes <= 0 || frame_bytes > MAX_DECODED_BYTES { return {}, false }
	r, out_w, perr := os.pipe()
	if perr != nil { return {}, false }
	process, serr := os.process_start(os.Process_Desc{
		command = []string{
			"ffmpeg", "-nostdin", "-v", "error", "-i", path,
			"-an", "-sn", "-dn", "-vf", "fps=10",
			"-f", "rawvideo", "-pix_fmt", "rgba", "pipe:1",
		},
		stdout = out_w,
	})
	if serr != nil {
		_ = os.close(r)
		_ = os.close(out_w)
		return {}, false
	}
	_ = os.close(out_w)
	read_fd := posix.FD(os.fd(r))
	flags := posix.fcntl(read_fd, .GETFL)
	_ = posix.fcntl(read_fd, .SETFL, flags | i32(posix.O_NONBLOCK))
	out: [dynamic]u8
	buf: [65536]u8
	overflow := false
	deadline := time.tick_now()
	for {
		pfd := posix.pollfd{fd = read_fd, events = {.IN}}
		ready := posix.poll(&pfd, 1, 100)
		if ready < 0 { break }
		if ready == 0 {
			if time.tick_since(deadline) > 10 * time.Second {
				overflow = true
				break
			}
			continue
		}
		n, _ := os.read(r, buf[:])
		if n <= 0 {
			if time.tick_since(deadline) > 10 * time.Second {
				overflow = true
			}
			break
		}
		append(&out, ..buf[:n])
		if len(out) > MAX_DECODED_BYTES {
			overflow = true
			break
		}
	}
	_ = os.close(r)
	if overflow { _ = os.process_kill(process) }
	state, _ := os.process_wait(process)
	if overflow || state.exit_code != 0 || len(out) < frame_bytes {
		delete(out)
		return {}, false
	}
	count := len(out) / frame_bytes
	if count > MAX_FRAMES { count = MAX_FRAMES }
	if count <= 0 {
		delete(out)
		return {}, false
	}
	frames := make([]Frame, count)
	for i in 0 ..< count {
		px := make([]u8, frame_bytes)
		copy(px, out[i * frame_bytes:(i + 1) * frame_bytes])
		frames[i] = Frame{px = px, w = w, h = h, delay_ms = 100}
	}
	delete(out)
	return Source{frames = frames, animated = count > 1}, true
}

@(private)
load_static :: proc(data: []u8) -> (Source, bool) {
	w, h, channels: c.int
	info_w, info_h, info_channels: c.int
	if stbi.info_from_memory(raw_data(data), c.int(len(data)), &info_w, &info_h, &info_channels) == 0 {
		return {}, false
	}
	if info_w <= 0 || info_h <= 0 || info_w > MAX_DIM || info_h > MAX_DIM {
		return {}, false
	}
	if int(info_w) * int(info_h) * 4 > MAX_DECODED_BYTES {
		return {}, false
	}
	px := stbi.load_from_memory(raw_data(data), c.int(len(data)), &w, &h, &channels, 4)
	if px == nil || w <= 0 || h <= 0 {
		return {}, false
	}
	defer stbi.image_free(px)
	frames := make([]Frame, 1)
	frames[0] = copy_frame(px, int(w), int(h), 0)
	return Source{frames = frames}, true
}

@(private)
load_gif :: proc(data: []u8) -> (Source, bool) {
	delays: [^]c.int
	w, h, z, channels: c.int
	px := stbi.load_gif_from_memory(raw_data(data), c.int(len(data)), &delays, &w, &h, &z, &channels, 4)
	if px == nil {
		// stb frees the delays buffer itself on its OOM path and does not
		// clear the caller's pointer; do not touch it here.
		return {}, false
	}
	defer {
		stbi.image_free(px)
		if delays != nil { libc.free(rawptr(delays)) }
	}
	if w <= 0 || h <= 0 || w > MAX_DIM || h > MAX_DIM || z <= 0 {
		return {}, false
	}
	count := int(z)
	if count > MAX_FRAMES { count = MAX_FRAMES }
	if int(w) * int(h) * 4 * count > MAX_DECODED_BYTES {
		return {}, false
	}
	frames := make([]Frame, count)
	stride := int(w) * int(h) * 4
	for i in 0 ..< count {
		delay := 100
		if delays != nil {
			d := int(delays[i])
			if d <= 10 { delay = 100 } else { delay = clamp(d, 50, 2000) }
		}
		frames[i] = copy_frame(px[i * stride:], int(w), int(h), delay)
	}
	return Source{frames = frames, animated = count > 1}, true
}

// load reads a still image or an animated GIF. A frame is kept in source
// orientation; composition and device rotation happen later.
load :: proc(path: string, animated: bool = true) -> (Source, bool) {
	if len(path) == 0 { return {}, false }
	actual := path
	if strings.has_prefix(path, "~/") {
		home := os.get_env_alloc("HOME", context.temp_allocator)
		if len(home) > 0 { actual = fmt.tprintf("%s/%s", home, path[2:]) }
	}
	info, stat_err := os.stat(actual, context.temp_allocator)
	if stat_err != nil || info.type != .Regular || info.size > MAX_SOURCE_BYTES {
		return {}, false
	}
	data, err := os.read_entire_file_from_path(actual, context.allocator)
	if err != nil { return {}, false }
	defer delete(data)
	if len(data) > MAX_SOURCE_BYTES { return {}, false }
	ext := strings.to_lower(actual[strings.last_index(actual, ".") + 1:], context.temp_allocator)
	if ext == "gif" && animated {
		// stb 2.30's disposal-3 history pointer can walk before the frame
		// buffer on multi-frame GIFs. Use the first frame for those files.
		if gif_uses_previous_disposal(data) {
			w, h, channels: c.int
			if stbi.info_from_memory(raw_data(data), c.int(len(data)), &w, &h, &channels) != 0 && w > 0 && h > 0 {
				if source, ok := load_gif_ffmpeg(actual, int(w), int(h)); ok {
					return source, true
				}
			}
			return load_static(data)
		}
		frames := gif_frame_count(data)
		if frames > MAX_FRAMES {
			return load_static(data)
		}
		w, h, channels: c.int
		if stbi.info_from_memory(raw_data(data), c.int(len(data)), &w, &h, &channels) != 0 && w > 0 && h > 0 {
			if int(w) * int(h) * 4 * max(frames, 1) > MAX_DECODED_BYTES {
				return load_static(data)
			}
		}
		if source, ok := load_gif(data); ok {
			return source, true
		}
	}
	return load_static(data)
}

slide_name_ok :: proc(name: string) -> bool {
	lower := strings.to_lower(name, context.temp_allocator)
	exts := [?]string{".png", ".jpg", ".jpeg", ".bmp", ".gif"}
	for ext in exts {
		if strings.has_suffix(lower, ext) { return true }
	}
	return false
}

// load_slides returns sorted full paths. The caller owns every string.
load_slides :: proc(dir: string) -> []string {
	actual := dir
	if strings.has_prefix(dir, "~/") {
		home := os.get_env_alloc("HOME", context.temp_allocator)
		if len(home) > 0 { actual = fmt.tprintf("%s/%s", home, dir[2:]) }
	}
	f, err := os.open(actual, {.Read})
	if err != nil { return nil }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return nil }
	defer {
		for info in infos {
			os.file_info_delete(info, context.allocator)
		}
		delete(infos)
	}
	out := make([dynamic]string)
	for info in infos {
		if info.type == .Directory { continue }
		if !slide_name_ok(info.name) { continue }
		path := fmt.tprintf("%s/%s", strings.trim_suffix(actual, "/"), info.name)
		append(&out, strings.clone(path))
	}
	// Small directories make an insertion sort cheaper than pulling in a
	// general sorter and its allocation behavior.
	for i in 1 ..< len(out) {
		value := out[i]
		j := i - 1
		for j >= 0 && out[j] > value {
			out[j + 1] = out[j]
			j -= 1
		}
		out[j + 1] = value
	}
	return out[:]
}

@(private)
sample :: proc(frame: Frame, u, v: f32) -> render.Color {
	if frame.w <= 0 || frame.h <= 0 { return render.BLACK }
	x := clamp(u, 0, f32(frame.w - 1))
	y := clamp(v, 0, f32(frame.h - 1))
	x0 := int(math.floor_f32(x))
	y0 := int(math.floor_f32(y))
	x1 := min(frame.w - 1, x0 + 1)
	y1 := min(frame.h - 1, y0 + 1)
	fx := x - f32(x0)
	fy := y - f32(y0)
	i00 := (y0 * frame.w + x0) * 4
	i10 := (y0 * frame.w + x1) * 4
	i01 := (y1 * frame.w + x0) * 4
	i11 := (y1 * frame.w + x1) * 4
	lerp := proc(a, b, t: f32) -> f32 { return a + (b - a) * t }
	r := lerp(lerp(f32(frame.px[i00+0]), f32(frame.px[i10+0]), fx), lerp(f32(frame.px[i01+0]), f32(frame.px[i11+0]), fx), fy)
	g := lerp(lerp(f32(frame.px[i00+1]), f32(frame.px[i10+1]), fx), lerp(f32(frame.px[i01+1]), f32(frame.px[i11+1]), fx), fy)
	b := lerp(lerp(f32(frame.px[i00+2]), f32(frame.px[i10+2]), fx), lerp(f32(frame.px[i01+2]), f32(frame.px[i11+2]), fx), fy)
	a := lerp(lerp(f32(frame.px[i00+3]), f32(frame.px[i10+3]), fx), lerp(f32(frame.px[i01+3]), f32(frame.px[i11+3]), fx), fy)
	return render.Color{u8(clamp(r, 0, 255)), u8(clamp(g, 0, 255)), u8(clamp(b, 0, 255)), u8(clamp(a, 0, 255))}
}

// compose fills a whole-deck canvas. The caller owns the returned canvas.
compose :: proc(source: Source, frame_index, deck_w, deck_h: int, fit: Fit) -> render.Canvas {
	c := render.canvas_init(deck_w, deck_h)
	if len(source.frames) == 0 || deck_w <= 0 || deck_h <= 0 {
		return c
	}
	frame := source.frames[clamp(frame_index, 0, len(source.frames) - 1)]
	if frame.w <= 0 || frame.h <= 0 { return c }

	src_w := f32(frame.w)
	src_h := f32(frame.h)
	dst_w := f32(deck_w)
	dst_h := f32(deck_h)
	dx, dy, dw, dh := f32(0), f32(0), dst_w, dst_h
	sx, sy, sw, sh := f32(0), f32(0), src_w, src_h
	switch fit {
	case .Cover:
		scale := max(dst_w / src_w, dst_h / src_h)
		sw = dst_w / scale
		sh = dst_h / scale
		sx = (src_w - sw) * 0.5
		sy = (src_h - sh) * 0.5
	case .Contain:
		scale := min(dst_w / src_w, dst_h / src_h)
		dw = src_w * scale
		dh = src_h * scale
		dx = (dst_w - dw) * 0.5
		dy = (dst_h - dh) * 0.5
		render.canvas_clear(&c, render.BLACK)
	case .Stretch:
	}

	x0 := max(0, int(math.floor_f32(dx)))
	y0 := max(0, int(math.floor_f32(dy)))
	x1 := min(deck_w, int(math.ceil_f32(dx + dw)))
	y1 := min(deck_h, int(math.ceil_f32(dy + dh)))
	for y in y0 ..< y1 {
		v := f32(y) + 0.5
		for x in x0 ..< x1 {
			u := f32(x) + 0.5
			su := sx + (u - dx) / dw * sw - 0.5
			sv := sy + (v - dy) / dh * sh - 0.5
			col := sample(frame, su, sv)
			a := f32(col.a) / 255.0
			i := (y * deck_w + x) * 4
			c.px[i+0] = u8(f32(col.r) * a)
			c.px[i+1] = u8(f32(col.g) * a)
			c.px[i+2] = u8(f32(col.b) * a)
			c.px[i+3] = 255
		}
	}
	return c
}

// draw_clock draws a compact time overlay in the lower-right of the deck.
draw_clock :: proc(c: ^render.Canvas, hour, minute: int) {
	if c == nil || c.w <= 0 || c.h <= 0 { return }
	text := fmt.tprintf("%02d:%02d", hour, minute)
	size := clamp(f32(c.h) * 0.22, 24, 64)
	pad := f32(c.h) * 0.06
	baseline := f32(c.h) - pad
	tw := render.measure_text(text, size, .Bold)
	box_w := tw + 22 + pad
	box_h := size + 14
	bx := f32(c.w) - box_w - pad
	by := f32(c.h) - box_h - pad * 0.5
	render.fill_round_rect(c, bx, by, box_w, box_h, 10, render.Color{0, 0, 0, 105})
	render.draw_text(c, text, f32(c.w) - pad - 10, baseline, size, .Bold, render.Color{0, 0, 0, 180}, 0, .Right)
	render.draw_text(c, text, f32(c.w) - pad - 10, baseline - 1, size, .Bold, render.WHITE, 0, .Right)
}

// slice_key copies one key tile out of the composed deck into out. The caller
// supplies an out buffer of exactly key_w * key_h * 4 bytes.
slice_key_at :: proc(deck: ^render.Canvas, x0, y0, key_w, key_h: int, out: []u8) -> bool {
	if deck == nil || key_w <= 0 || key_h <= 0 { return false }
	if x0 < 0 || y0 < 0 || x0 + key_w > deck.w || y0 + key_h > deck.h { return false }
	if len(out) < key_w * key_h * 4 { return false }
	for y in 0 ..< key_h {
		src := ((y0 + y) * deck.w + x0) * 4
		dst := y * key_w * 4
		copy(out[dst:dst + key_w * 4], deck.px[src:src + key_w * 4])
	}
	return true
}

slice_key :: proc(deck: ^render.Canvas, cols, rows, key_w, key_h, index: int, out: []u8) -> bool {
	if deck == nil || cols <= 0 || rows <= 0 || key_w <= 0 || key_h <= 0 { return false }
	if index < 0 || index >= cols * rows { return false }
	if len(out) < key_w * key_h * 4 { return false }
	col := index % cols
	row := index / cols
	return slice_key_at(deck, col * key_w, row * key_h, key_w, key_h, out)
}

// Nominal physical pitch. elgato's 15-key decks use 16 px between 72 px key
// images (measured ~3.5 mm gap against a ~16 mm key face); scaling that ratio
// gives 21 px on a 96 px XL key and 27 px on a 120 px Plus key. The model does
// not report bezel geometry, so this remains a calibrated estimate rather than
// a per-revision hardware measurement. See
// https://www.reddit.com/r/ElgatoGaming/comments/6bq6ld/stream_deck_pixel_width_of_space_between_buttons/
// and https://thestreamingblog.com/elgato-stream-deck-xl-review
BEZEL_RATIO :: 0.22

bezel_gaps :: proc(key_w, key_h: int) -> (int, int) {
	gx := max(2, int(f32(key_w) * BEZEL_RATIO + 0.5))
	gy := max(2, int(f32(key_h) * BEZEL_RATIO + 0.5))
	return gx, gy
}
