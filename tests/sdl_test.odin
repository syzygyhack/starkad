package main

import "core:fmt"
import "vendor:sdl2"

main :: proc() {
	if sdl2.Init(sdl2.INIT_VIDEO) != 0 {
		fmt.println("SDL_Init failed:", sdl2.GetError())
		return
	}
	defer sdl2.Quit()

	window: ^sdl2.Window
	renderer: ^sdl2.Renderer
	if sdl2.CreateWindowAndRenderer(640, 400, {.SHOWN, .RESIZABLE}, &window, &renderer) != 0 {
		fmt.println("CreateWindowAndRenderer failed:", sdl2.GetError())
		return
	}
	defer sdl2.DestroyRenderer(renderer)
	defer sdl2.DestroyWindow(window)

	driver: cstring = sdl2.GetCurrentVideoDriver()
	fmt.println("video driver:", driver)

	for i in 0 ..< 120 {
		sdl2.SetRenderDrawColor(renderer, 12, 14, 20, 255)
		sdl2.RenderClear(renderer)
		rect := sdl2.Rect{i32(100 + i), 100, 200, 120}
		sdl2.SetRenderDrawColor(renderer, 108, 92, 231, 255)
		sdl2.RenderFillRect(renderer, &rect)
		sdl2.RenderPresent(renderer)
		sdl2.Delay(16)
	}
	fmt.println("ok")
}
