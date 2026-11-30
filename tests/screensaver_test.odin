package main

import "core:fmt"
import "core:os"
import "starkad:render"
import saver "starkad:screensaver"

failures := 0

check :: proc(ok: bool, label: string) {
	if !ok {
		fmt.eprintln("FAIL:", label)
		failures += 1
	}
}

main :: proc() {
	// A 1x1 solid source must fill every fit mode without holes.
	frame := saver.Frame{px = []u8{255, 0, 0, 255}, w = 1, h = 1}
	source := saver.Source{frames = []saver.Frame{frame}}
	fits := [?]saver.Fit{.Cover, .Contain, .Stretch}
	for fit in fits {
		deck := saver.compose(source, 0, 4, 4, fit)
		check(deck.w == 4 && deck.h == 4, "composed dimensions")
		for i in 0 ..< 4 * 4 {
			check(deck.px[i * 4 + 0] == 255 && deck.px[i * 4 + 1] == 0, "solid fill")
		}
		render.canvas_destroy(&deck)
	}

	// Bezel-aware layout helpers: nominal gaps and offset slicing.
	gx, gy := saver.bezel_gaps(72, 72)
	check(gx == 16 && gy == 16, "bezel gaps scale with key size")
	virtual := render.canvas_init(84, 24)
	defer render.canvas_destroy(&virtual)
	for y in 0 ..< 24 {
		for x in 0 ..< 84 {
			i := (y * 84 + x) * 4
			virtual.px[i] = u8(x)
		}
	}
	out := make([]u8, 4 * 4 * 4)
	if saver.slice_key_at(&virtual, 16, 2, 4, 4, out) {
		check(out[0] == 16 && out[(3 * 4 + 3) * 4] == 19, "bezel slice offsets")
	} else {
		check(false, "bezel slice offsets")
	}
	delete(out)

	// Slice mapping: four distinct 2x2 tiles in a 4x2 deck.
	deck := render.canvas_init(4, 4)
	colors := [4]render.Color{{255, 0, 0, 255}, {0, 255, 0, 255}, {0, 0, 255, 255}, {255, 255, 255, 255}}
	for i in 0 ..< 4 {
		col := colors[i]
		x0 := (i % 2) * 2
		y0 := (i / 2) * 2
		for y in 0 ..< 2 {
			for x in 0 ..< 2 {
				di := ((y0 + y) * 4 + x0 + x) * 4
				deck.px[di+0] = col.r
				deck.px[di+1] = col.g
				deck.px[di+2] = col.b
				deck.px[di+3] = 255
			}
		}
	}
	for i in 0 ..< 4 {
		buf := make([]u8, 2 * 2 * 4)
		ok := saver.slice_key(&deck, 2, 2, 2, 2, i, buf)
		check(ok, "slice succeeds")
		col := colors[i]
		check(buf[0] == col.r && buf[1] == col.g && buf[2] == col.b, "slice order")
		delete(buf)
	}
	check(!saver.slice_key(&deck, 2, 2, 2, 2, 9, make([]u8, 16)), "slice rejects out-of-range index")
	render.canvas_destroy(&deck)

	check(saver.fit_from_string("contain") == .Contain, "fit parser contain")
	check(saver.fit_from_string("stretch") == .Stretch, "fit parser stretch")
	check(saver.fit_from_string("unknown") == .Cover, "fit parser fallback")

	missing, ok := saver.load("/tmp/starkad-no-such-screensaver.png")
	check(!ok && len(missing.frames) == 0, "missing source rejected")

	// Static PNG load and deterministic slide ordering.
	tmp_base := os.get_env("TMPDIR", context.temp_allocator)
	if len(tmp_base) == 0 { tmp_base = "/tmp" }
	dir := fmt.tprintf("%s/starkad-saver-test-%d", tmp_base, os.get_pid())
	_ = os.remove_all(dir)
	_ = os.make_directory_all(dir)
	one := render.canvas_init(1, 1)
	one.px[0] = 20
	one.px[1] = 40
	one.px[2] = 60
	one.px[3] = 255
	png := render.encode_png(one.px, 1, 1)
	render.canvas_destroy(&one)
	check(png != nil, "test PNG encoded")
	if png != nil {
		_ = os.write_entire_file_from_bytes(fmt.tprintf("%s/b.png", dir), png)
		_ = os.write_entire_file_from_bytes(fmt.tprintf("%s/a.png", dir), png)
		delete(png)
	}
	still, still_ok := saver.load(fmt.tprintf("%s/a.png", dir))
	check(still_ok && len(still.frames) == 1 && !still.animated, "static image loaded")
	if still_ok { saver.destroy(&still) }
	slides := saver.load_slides(dir)
	check(len(slides) == 2, "slide list count")
	if len(slides) == 2 {
		check(slides[0] < slides[1], "slide list sorted")
	}
	for path in slides { delete(path) }
	delete(slides)
	_ = os.remove_all(dir)

	path := os.get_env_alloc("STARKAD_GIF", context.allocator)
	if len(path) == 0 { path = "tests/fixtures/saver.gif" }
	check(len(path) > 0 && os.exists(path), "GIF fixture exists")
	if len(path) > 0 && os.exists(path) {
		src, loaded := saver.load(path)
		check(loaded && len(src.frames) >= 2, "animated GIF loaded")
		if loaded && len(src.frames) > 0 {
			check(src.animated, "animated GIF detects multiple frames")
			check(src.frames[0].delay_ms > 0, "GIF delay parsed")
			check(src.frames[0].w == 8 && src.frames[0].h == 8, "GIF dimensions")
			check(src.frames[0].px[0] > 200 && src.frames[0].px[1] < 40, "GIF first frame pixels")
			d := saver.compose(src, 1, 8, 6, .Cover)
			check(d.w == 8 && d.h == 6, "GIF frame composes")
			render.canvas_destroy(&d)
			still2, still2_ok := saver.load(path, false)
			check(still2_ok && !still2.animated && len(still2.frames) == 1, "GIF still path uses first frame")
			if still2_ok { saver.destroy(&still2) }
		}
		saver.destroy(&src)
	}

	// Disposal method 3 can make stb 2.30 walk before its frame buffer. The
	// loader must fall back to a still frame instead of decoding the animation.
	disposal, disposal_ok := saver.load("tests/fixtures/saver_disposal.gif")
	check(disposal_ok && len(disposal.frames) > 0, "disposal-3 GIF loads safely")
	check(!disposal.animated || len(disposal.frames) >= 2, "disposal-3 fallback is coherent")
	if disposal_ok { saver.destroy(&disposal) }

	if failures > 0 {
		fmt.eprintln(failures, "screensaver test(s) failed")
		os.exit(1)
	}
	fmt.println("screensaver test: all checks passed")
}
