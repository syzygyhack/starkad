package idle

import "core:c"
import "core:os"
import "core:strings"
import "core:time"
import xlib "vendor:x11/xlib"

when ODIN_OS == .Linux {
	foreign import xss "system:Xss"

	@(default_calling_convention = "c")
	foreign xss {
		XScreenSaverQueryInfo :: proc(display: ^xlib.Display, drawable: xlib.Window, info: ^XScreenSaverInfo) -> c.int ---
	}

	XScreenSaverInfo :: struct {
		window:       xlib.Window,
		state:        c.int,
		kind:         c.int,
		til_or_since: c.ulong,
		idle:         c.ulong,
		event_mask:   c.ulong,
	}
}

display: ^xlib.Display
root: xlib.Window
checked: bool
usable: bool
last_poll: f64
cached: f64
have_sample: bool
start_tick: time.Tick
started: bool

@(private)
mono :: proc() -> f64 {
	if !started {
		start_tick = time.tick_now()
		started = true
	}
	return f64(time.tick_since(start_tick)) / f64(time.Second)
}

@(private)
is_wayland :: proc() -> bool {
	s := os.get_env_alloc("XDG_SESSION_TYPE", context.temp_allocator)
	w := os.get_env_alloc("WAYLAND_DISPLAY", context.temp_allocator)
	return strings.to_lower(s) == "wayland" || len(w) > 0
}

// seconds returns the desktop-wide idle time. It is deliberately unsupported
// on Wayland: XScreenSaver only sees XWayland clients there, which would make
// the deck activate while the user is typing into native Wayland applications.
seconds :: proc() -> (f64, bool) {
	when ODIN_OS != .Linux {
		return 0, false
	}
	if !checked {
		checked = true
		if !is_wayland() {
			display = xlib.OpenDisplay(nil)
			if display != nil {
				root = xlib.DefaultRootWindow(display)
				usable = root != 0
			}
		}
	}
	if !usable || display == nil { return 0, false }
	now := mono()
	if have_sample && now - last_poll < 0.2 { return cached, true }
	last_poll = now
	info: XScreenSaverInfo
	if XScreenSaverQueryInfo(display, root, &info) == 0 {
		usable = false
		return 0, false
	}
	cached = f64(info.idle) / 1000.0
	have_sample = true
	return cached, true
}

shutdown :: proc() {
	if display != nil {
		xlib.CloseDisplay(display)
		display = nil
	}
	usable = false
	checked = true
}
