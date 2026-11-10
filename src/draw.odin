package main

import "core:c"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strings"
import "vendor:sdl2"
import "starkad:render"

// Tex_Cache holds GPU textures that are rasterized at the current interface
// scale. Layout math stays in logical coordinates; every raster surface is
// built at `scale` times its logical size so the compositor maps it 1:1 onto
// physical pixels. This keeps text and edges sharp on HiDPI displays and at
// any window size instead of upscaling low-resolution bitmaps.
Tex_Cache :: struct {
	renderer: ^sdl2.Renderer,
	scale:    f32,
	texts:    map[string]^sdl2.Texture,
	icons:    map[string]^sdl2.Texture,
	panels:   map[string]^sdl2.Texture,
	keys:     map[string]^sdl2.Texture,
	key_versions: map[string]int,
	logos:    map[string]^sdl2.Texture,
	trash:    [dynamic]^sdl2.Texture,
}

tex_cache_init :: proc(renderer: ^sdl2.Renderer, scale: f32) -> Tex_Cache {
	return Tex_Cache {
		renderer = renderer,
		scale = scale,
		texts = make(map[string]^sdl2.Texture),
		icons = make(map[string]^sdl2.Texture),
		panels = make(map[string]^sdl2.Texture),
		keys = make(map[string]^sdl2.Texture),
		key_versions = make(map[string]int),
		logos = make(map[string]^sdl2.Texture),
		trash = make([dynamic]^sdl2.Texture),
	}
}

// Caches can be dropped while a frame is still queued in the renderer. Keep
// old textures alive until after RenderPresent, then destroy them.
@(private)
destroy_map :: proc(cache: ^Tex_Cache, m: ^map[string]^sdl2.Texture) {
	for k, tex in m^ {
		if tex != nil { append(&cache.trash, tex) }
		delete(k)
	}
	clear(m)
}

@(private)
flush_textures :: proc(cache: ^Tex_Cache) {
	for tex in cache.trash {
		if tex != nil { sdl2.DestroyTexture(tex) }
	}
	clear(&cache.trash)
}

tex_cache_destroy :: proc(cache: ^Tex_Cache) {
	destroy_map(cache, &cache.texts)
	destroy_map(cache, &cache.icons)
	destroy_map(cache, &cache.panels)
	destroy_map(cache, &cache.keys)
	destroy_map(cache, &cache.logos)
	delete(cache.texts)
	delete(cache.icons)
	delete(cache.panels)
	delete(cache.keys)
	delete(cache.logos)
	flush_textures(cache)
	delete(cache.trash)
}

@(private)
destroy_versions :: proc(cache: ^Tex_Cache) {
	for k in cache.key_versions { delete(k) }
	clear(&cache.key_versions)
}

@(private)
remove_version :: proc(cache: ^Tex_Cache, key: string) {
	found := ""
	for k in cache.key_versions {
		if k == key { found = k; break }
	}
	if len(found) > 0 {
		delete_key(&cache.key_versions, found)
		delete(found)
	}
}

@(private)
remove_key :: proc(cache: ^Tex_Cache, key: string) {
	found := ""
	for k in cache.keys {
		if k == key { found = k; break }
	}
	if len(found) > 0 {
		delete_key(&cache.keys, found)
		delete(found)
	}
}

clear_all_textures :: proc(cache: ^Tex_Cache) {
	destroy_map(cache, &cache.texts)
	destroy_map(cache, &cache.icons)
	destroy_map(cache, &cache.panels)
	destroy_map(cache, &cache.keys)
	destroy_versions(cache)
	destroy_map(cache, &cache.logos)
}

// Every raster in the cache is scale-baked, so a scale change must drop them.
cache_set_scale :: proc(cache: ^Tex_Cache, scale: f32) {
	if cache.renderer == nil || math.abs(cache.scale - scale) < 0.001 {
		cache.scale = scale
		return
	}
	clear_all_textures(cache)
	cache.scale = scale
}

clear_key_textures :: proc(cache: ^Tex_Cache) {
	destroy_map(cache, &cache.keys)
	destroy_versions(cache)
}

@(private)
upload_texture :: proc(cache: ^Tex_Cache, rgba: []u8, w, h: int) -> ^sdl2.Texture {
	if rgba == nil || w <= 0 || h <= 0 {
		return nil
	}
	tex := sdl2.CreateTexture(cache.renderer, .RGBA32, .STATIC, c.int(w), c.int(h))
	if tex == nil {
		return nil
	}
	_ = sdl2.UpdateTexture(tex, nil, raw_data(rgba), c.int(w * 4))
	_ = sdl2.SetTextureBlendMode(tex, .BLEND)
	_ = sdl2.SetTextureScaleMode(tex, .Linear)
	return tex
}

draw_texture :: proc(renderer: ^sdl2.Renderer, tex: ^sdl2.Texture, x, y, w, h: f32) {
	if tex == nil {
		return
	}
	// Float destination keeps physical widths exact under a fractional UI
	// scale; integer SDL_Rect truncation was resampling text and edges.
	dst := sdl2.FRect{x, y, w, h}
	_ = sdl2.RenderCopyF(renderer, tex, nil, &dst)
}

draw_text :: proc(
	cache: ^Tex_Cache,
	text: string,
	x, baseline: f32,
	size: f32,
	kind: render.Font_Kind,
	col: render.Color,
	max_width: f32 = 0,
	align: render.Text_Align = .Left,
) -> f32 {
	if len(text) == 0 {
		return 0
	}
	s := cache.scale
	if s <= 0 { s = 1 }
	raster_size := size * s
	raster_max := max_width > 0 ? max_width * s : 0
	key := fmt.aprintf("t|%s|%.2f|%d|%.2f", text, raster_size, int(kind), raster_max)
	tex, ok := cache.texts[key]
	if ok {
		delete(key)
	} else {
		// Keep the text cache bounded; entries are cheap to rebuild.
		if len(cache.texts) > 1024 {
			destroy_map(cache, &cache.texts)
		}
		canvas := render.render_text_canvas(text, raster_size, kind, render.WHITE, raster_max)
		tex = upload_texture(cache, canvas.px, canvas.w, canvas.h)
		render.canvas_destroy(&canvas)
		cache.texts[key] = tex
	}
	if tex == nil {
		return 0
	}
	tw, th: c.int
	_ = sdl2.QueryTexture(tex, nil, nil, &tw, &th)
	ascent, _, _ := render.text_metrics(size, kind)
	width := (f32(tw) - 4) / s
	dx := x - 2 / s
	switch align {
	case .Center:
		dx = x - width * 0.5 - 2 / s
	case .Right:
		dx = x - width - 2 / s
	case .Left:
	}
	dy := baseline - ascent - 2 / s
	// Snap glyph origins to physical pixels so linear filtering samples
	// texels 1:1 instead of blurring across fractional positions.
	dx = f32(math.round(dx * s)) / s
	dy = f32(math.round(dy * s)) / s
	_ = sdl2.SetTextureColorMod(tex, col.r, col.g, col.b)
	_ = sdl2.SetTextureAlphaMod(tex, col.a)
	draw_texture(cache.renderer, tex, dx, dy, f32(tw) / s, f32(th) / s)
	return width
}

draw_icon :: proc(cache: ^Tex_Cache, name: string, x, y, size: f32, col: render.Color) {
	s := cache.scale
	if s <= 0 { s = 1 }
	px_size := max(1, int(math.ceil(size * s)))
	// Elgato plugins ship bitmap icons; allow an absolute image path as an icon.
	if strings.contains(name, "/") && os.exists(name) {
		key := fmt.aprintf("img|%s|%d", name, px_size)
		tex, ok := cache.icons[key]
		if ok {
			delete(key)
		} else {
			img, iw, ih, loaded := render.load_image(name)
			if loaded {
				tex = upload_texture(cache, img, iw, ih)
				delete(img)
				cache.icons[key] = tex
			} else {
				delete(key)
			}
		}
		if tex != nil {
			_ = sdl2.SetTextureColorMod(tex, 255, 255, 255)
			_ = sdl2.SetTextureAlphaMod(tex, col.a)
			tw, th: c.int
			_ = sdl2.QueryTexture(tex, nil, nil, &tw, &th)
			scale := min(size / f32(tw), size / f32(th))
			dw := f32(tw) * scale
			dh := f32(th) * scale
			draw_texture(cache.renderer, tex, x + (size - dw) * 0.5, y + (size - dh) * 0.5, dw, dh)
		}
		return
	}
	key := fmt.aprintf("i|%s|%d", name, px_size)
	tex, ok := cache.icons[key]
	if ok {
		delete(key)
	} else {
		if len(cache.icons) > 512 {
			destroy_map(cache, &cache.icons)
		}
		px := render.icon_rgba(name, px_size, render.WHITE)
		tex = upload_texture(cache, px, px_size, px_size)
		delete(px)
		cache.icons[key] = tex
	}
	if tex == nil {
		return
	}
	_ = sdl2.SetTextureColorMod(tex, col.r, col.g, col.b)
	_ = sdl2.SetTextureAlphaMod(tex, col.a)
	draw_texture(cache.renderer, tex, x, y, size, size)
}

draw_panel :: proc(
	cache: ^Tex_Cache,
	x, y, w, h, radius: f32,
	top, bottom: render.Color,
	border: render.Color = {0, 0, 0, 0},
) {
	if w <= 0 || h <= 0 {
		return
	}
	s := cache.scale
	if s <= 0 { s = 1 }
	pw := max(1, int(math.ceil(w * s)))
	ph := max(1, int(math.ceil(h * s)))
	key := fmt.aprintf("p|%d|%d|%.2f|%d,%d,%d,%d|%d,%d,%d,%d|%d,%d,%d,%d", pw, ph, radius * s,
		top.r, top.g, top.b, top.a, bottom.r, bottom.g, bottom.b, bottom.a,
		border.r, border.g, border.b, border.a)
	tex, ok := cache.panels[key]
	if ok {
		delete(key)
	} else {
		if len(cache.panels) > 768 {
			destroy_map(cache, &cache.panels)
		}
		canvas := render.canvas_init(pw, ph)
		render.fill_round_rect_gradient(&canvas, 0, 0, f32(pw), f32(ph), radius * s, top, bottom)
		if border.a > 0 {
			render.stroke_round_rect(&canvas, 0.5, 0.5, f32(pw) - 1, f32(ph) - 1, radius * s, max(1, s), border)
		}
		tex = upload_texture(cache, canvas.px, canvas.w, canvas.h)
		render.canvas_destroy(&canvas)
		cache.panels[key] = tex
	}
	draw_texture(cache.renderer, tex, x, y, w, h)
}

draw_solid :: proc(cache: ^Tex_Cache, x, y, w, h, radius: f32, col: render.Color) {
	draw_panel(cache, x, y, w, h, radius, col, col)
}

draw_shadow :: proc(cache: ^Tex_Cache, x, y, w, h, radius: f32, alpha: u8 = 70) {
	draw_panel(cache, x - 2, y + 3, w + 4, h + 4, radius + 2, render.Color{0, 0, 0, alpha / 2}, render.Color{0, 0, 0, alpha / 2})
	draw_panel(cache, x + 2, y + 5, w + 2, h + 2, radius + 1, render.Color{0, 0, 0, alpha}, render.Color{0, 0, 0, alpha})
}

logo_texture :: proc(cache: ^Tex_Cache, size: int, accent, accent2: render.Color) -> ^sdl2.Texture {
	s := cache.scale
	if s <= 0 { s = 1 }
	px_size := max(1, int(math.ceil(f32(size) * s)))
	key := fmt.aprintf("logo|%d|%d,%d,%d|%d,%d,%d", px_size, accent.r, accent.g, accent.b, accent2.r, accent2.g, accent2.b)
	tex, ok := cache.logos[key]
	if ok {
		delete(key)
	} else {
		canvas := render.canvas_init(px_size, px_size)
		render.draw_logo(&canvas, 0, 0, f32(px_size), accent, accent2)
		tex = upload_texture(cache, canvas.px, canvas.w, canvas.h)
		render.canvas_destroy(&canvas)
		cache.logos[key] = tex
	}
	return tex
}

draw_key_preview :: proc(cache: ^Tex_Cache, key_index, size: int, pressed: bool, visual: render.Key_Visual, version: int) -> ^sdl2.Texture {
	key := fmt.aprintf("k|%d|%d|%v", key_index, size, pressed)
	if tex, ok := cache.keys[key]; ok {
		if cache.key_versions[key] == version {
			delete(key)
			return tex
		}
		// Plugin updates reuse the same slot: replace the texture instead of
		// minting a new cache entry for every version.
		append(&cache.trash, tex)
		remove_key(cache, key)
		remove_version(cache, key)
	}
	canvas := render.render_key(visual, size)
	tex := upload_texture(cache, canvas.px, canvas.w, canvas.h)
	render.canvas_destroy(&canvas)
	cache.keys[key] = tex
	cache.key_versions[strings.clone(key)] = version
	return tex
}

draw_line :: proc(renderer: ^sdl2.Renderer, x1, y1, x2, y2: f32, col: render.Color) {
	_ = sdl2.SetRenderDrawColor(renderer, col.r, col.g, col.b, col.a)
	_ = sdl2.RenderDrawLineF(renderer, x1, y1, x2, y2)
}

// Clip subsequent draw calls to a logical-coordinate rectangle. Pass nil to
// restore full-frame clipping.
draw_clip :: proc(renderer: ^sdl2.Renderer, x, y, w, h: f32) {
	rect := sdl2.Rect{i32(x), i32(y), i32(w), i32(h)}
	_ = sdl2.RenderSetClipRect(renderer, &rect)
}

draw_clip_reset :: proc(renderer: ^sdl2.Renderer) {
	_ = sdl2.RenderSetClipRect(renderer, nil)
}

take_screenshot :: proc(renderer: ^sdl2.Renderer, w, h: int, path: string) -> bool {
	px := make([]u8, w * h * 4)
	defer delete(px)
	res := sdl2.RenderReadPixels(renderer, nil, u32(sdl2.PixelFormatEnum.RGBA32), raw_data(px), c.int(w * 4))
	if res != 0 {
		fmt.eprintln("starkad: screenshot failed:", sdl2.GetError())
		return false
	}
	png := render.encode_png(px, w, h)
	if png == nil {
		return false
	}
	defer delete(png)
	err := os.write_entire_file_from_bytes(path, png)
	return err == nil
}
