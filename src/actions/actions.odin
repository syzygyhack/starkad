package actions

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "core:unicode/utf8"
import "core:sys/posix"
import "starkad:config"
import "starkad:dbus"
import "starkad:mpris"
import "starkad:pulse"
import "starkad:uinput"
import xlib "vendor:x11/xlib"

when ODIN_OS == .Linux {
	foreign import xtst "system:Xtst"

foreign import x11lib "system:X11"

@(default_calling_convention = "c")
foreign x11lib {
	XkbKeycodeToKeysym :: proc(display: ^xlib.Display, kc: xlib.KeyCode, group: c.int, level: c.int) -> xlib.KeySym ---
	XkbLockModifiers :: proc(display: ^xlib.Display, device_spec: u32, affect: u32, values: u32) -> b32 ---
	XFree :: proc(data: rawptr) ---
}

	@(default_calling_convention = "c")
	foreign xtst {
		XTestFakeKeyEvent :: proc(display: ^xlib.Display, keycode: c.uint, is_press: c.int, delay: c.ulong) -> c.int ---
	}
}

@(private)
waiter :: proc(data: rawptr) {
	p := cast(^os.Process)data
	_, _ = os.process_wait(p^)
	free(p)
}

@(private)
spawn :: proc(command: []string) -> bool {
	return spawn_env(command, nil)
}

// spawn_argv is the public form for callers outside this package; it runs the
// command without a shell and reaps it on a worker thread.
spawn_argv :: proc(command: []string) -> bool {
	return spawn(command)
}

@(private)
Stdin_Writer :: struct {
	fd:    os.File,
	input: string,
}

@(private)
stdin_writer :: proc(data: rawptr) {
	writer := cast(^Stdin_Writer)data
	if writer == nil { return }
	if len(writer.input) > 0 { _, _ = os.write(&writer.fd, transmute([]u8)writer.input) }
	_ = os.close(&writer.fd)
	if len(writer.input) > 0 { delete(writer.input) }
	free(writer)
}

// spawn_stdin starts a command with a private stdin payload. Use this for
// credentials that must not appear in process arguments; the child reads the
// value from its inherited pipe. The payload is written on a worker so a slow
// or non-reading child cannot block the UI thread.
spawn_stdin :: proc(command: []string, input: string) -> bool {
	r, w, perr := os.pipe()
	if perr != nil { return false }
	desc := os.Process_Desc{command = command, stdin = r}
	process, err := os.process_start(desc)
	if err != nil {
		_ = os.close(r)
		_ = os.close(w)
		return false
	}
	_ = os.close(r)
	writer := new(Stdin_Writer)
	writer.fd = w^
	writer.input = strings.clone(input)
	if thread.create_and_start_with_data(rawptr(writer), stdin_writer, self_cleanup = true) == nil {
		_ = os.close(w)
		delete(writer.input)
		free(writer)
		_ = os.process_kill(process)
		return false
	}
	p := new(os.Process)
	p^ = process
	thread.create_and_start_with_data(rawptr(p), waiter, self_cleanup = true)
	return true
}

@(private)
spawn_env :: proc(command, env_list: []string) -> bool {
	desc := os.Process_Desc{command = command, env = env_list}
	process, err := os.process_start(desc)
	if err != nil {
		fmt.eprintln("starkad: process start failed:", err)
		return false
	}
	p := new(os.Process)
	p^ = process
	thread.create_and_start_with_data(rawptr(p), waiter, self_cleanup = true)
	return true
}

run_shell :: proc(cmd: string) -> bool {
	return spawn([]string{"/bin/sh", "-c", cmd})
}

// run_shell_env passes the complete environment to /bin/sh. Callers should
// merge os.environ with STARKAD_VAR_* entries rather than replacing the
// environment with only the variables.
run_shell_env :: proc(cmd: string, env_list: []string) -> bool {
	return spawn_env([]string{"/bin/sh", "-c", cmd}, env_list)
}

run_capture :: proc(command: []string, timeout_seconds := 3.0) -> string {
	r, w, perr := os.pipe()
	if perr != nil { return "" }
	desc := os.Process_Desc{command = command, stdout = w}
	process, serr := os.process_start(desc)
	if serr != nil {
		_ = os.close(r)
		_ = os.close(w)
		return ""
	}
	_ = os.close(w)
	out: [dynamic]u8
	defer delete(out)
	defer _ = os.close(r)
	fd := posix.FD(os.fd(r))
	flags := posix.fcntl(fd, .GETFL)
	_ = posix.fcntl(fd, .SETFL, flags | i32(posix.O_NONBLOCK))
	start_tick := time.tick_now()
	buf: [4096]u8
	for {
		for {
			n, _ := os.read(r, buf[:])
			if n <= 0 { break }
			append(&out, ..buf[:n])
			if len(out) > 1024 * 1024 { break }
		}
		if len(out) > 1024 * 1024 {
			_ = os.process_kill(process)
			_, _ = os.process_wait(process)
			break
		}
		state, werr := os.process_wait(process, 0)
		if werr == nil && state.exited {
			for {
				n, _ := os.read(r, buf[:])
				if n <= 0 { break }
				append(&out, ..buf[:n])
				if len(out) > 1024 * 1024 { break }
			}
			break
		}
		if f64(time.tick_since(start_tick)) / f64(time.Second) > timeout_seconds {
			_ = os.process_kill(process)
			_, _ = os.process_wait(process)
			break
		}
		time.sleep(10 * time.Millisecond)
	}
	return strings.clone(string(out[:]))
}

expand_home :: proc(path: string) -> string {
	if strings.has_prefix(path, "~/") {
		home := os.get_env_alloc("HOME", context.allocator)
		defer delete(home)
		return fmt.tprintf("%s/%s", home, path[2:])
	}
	if path == "~" {
		return os.get_env_alloc("HOME", context.allocator)
	}
	return path
}

// Capabilities describes what this Linux session can actually do. The editor
// shows it in Settings and the action layer picks the best available backend
// instead of assuming one desktop stack.
Capabilities :: struct {
	session: string,
	desktop: string,
	hotkey:  string,
	text:    string,
	volume:  string,
	media:   string,
	open:    string,
}

@(private)
have_tool :: proc(name: string) -> bool {
	path := os.get_env_alloc("PATH", context.allocator)
	defer delete(path)
	parts := strings.split(path, ":")
	defer delete(parts)
	for dir in parts {
		if len(dir) == 0 {
			continue
		}
		if os.exists(fmt.tprintf("%s/%s", dir, name)) {
			return true
		}
	}
	return false
}

@(private)
cap_cache: Capabilities
@(private)
cap_cached: bool
@(private)
input_error: string
@(private)
input_backend: string

@(private)
set_input_error :: proc(message: string) {
	if len(input_error) > 0 { delete(input_error) }
	input_error = strings.clone(message)
}

input_last_error :: proc() -> string {
	return input_error
}

input_last_backend :: proc() -> string {
	return input_backend
}

// A backend can start successfully and still reach only XWayland clients.
backend_xwayland_only :: proc(backend: string) -> bool {
	return is_wayland() && (backend == "xtest" || backend == "xdotool")
}

is_wayland :: proc() -> bool {
	s := os.get_env_alloc("XDG_SESSION_TYPE", context.allocator)
	w := os.get_env_alloc("WAYLAND_DISPLAY", context.allocator)
	defer { delete(s); delete(w) }
	lower := strings.to_lower(s)
	defer delete(lower)
	return lower == "wayland" || len(w) > 0
}

detect_capabilities :: proc() -> Capabilities {
	if cap_cached {
		return cap_cache
	}
	c := Capabilities{}
	c.session = strings.clone(os.get_env_alloc("XDG_SESSION_TYPE", context.allocator))
	if len(c.session) == 0 {
		c.session = "unknown"
	}
	c.desktop = strings.clone(os.get_env_alloc("XDG_CURRENT_DESKTOP", context.allocator))
	has_display := len(os.get_env_alloc("DISPLAY", context.allocator)) > 0
	wayland := is_wayland()
	gnome := strings.contains(strings.to_lower(c.desktop), "gnome")
	kde := strings.contains(strings.to_lower(c.desktop), "kde")
	if wayland {
		if have_tool("ydotool") {
			c.hotkey = "ydotool"
			c.text = "ydotool"
		} else if !gnome && !kde && have_tool("wtype") {
			// wtype needs the virtual-keyboard protocol, which GNOME/KDE lack.
			c.hotkey = "wtype"
			c.text = "wtype"
		} else if uinput.available() {
			// A virtual keyboard reaches native Wayland clients. Prefer it over
			// xdotool, which only reaches XWayland.
			c.text = "uinput"
			c.hotkey = "uinput"
		} else if have_tool("xdotool") && has_display {
			c.hotkey = "xdotool"
			c.text = "xdotool"
		} else if has_display {
			c.hotkey = "xtest"
		}
	} else {
		if have_tool("xdotool") {
			c.hotkey = "xdotool"
		} else if has_display {
			c.hotkey = "xtest"
		}
		if has_display {
			c.text = "xtest"
		}
	}
	if len(c.hotkey) == 0 {
		c.hotkey = "none"
	}
	if len(c.text) == 0 {
		c.text = "none"
	}
	// Prefer the in-process PulseAudio/PipeWire-pulse protocol when it can
	// connect. wpctl remains the pure-PipeWire fallback, then the CLI tools.
	if pulse.probe() {
		c.volume = "libpulse"
	} else if have_tool("wpctl") {
		c.volume = "wpctl"
	} else if have_tool("pactl") {
		c.volume = "pactl"
	} else if have_tool("amixer") {
		c.volume = "amixer"
	} else {
		c.volume = "none"
	}
	if dbus.available() {
		c.media = "mpris"
	} else if have_tool("gdbus") {
		c.media = "gdbus"
	} else if have_tool("playerctl") {
		c.media = "playerctl"
	} else {
		c.media = "none"
	}
	if have_tool("xdg-open") {
		c.open = "xdg-open"
	} else if have_tool("gio") {
		c.open = "gio"
	} else {
		c.open = "none"
	}
	cap_cache = c
	cap_cached = true
	return c
}

// reset_capabilities clears the cached detection result. The app detects once;
// tests use this after changing the simulated session environment.
reset_capabilities :: proc() {
	delete(cap_cache.session)
	delete(cap_cache.desktop)
	cap_cache = {}
	cap_cached = false
}

open_external :: proc(target: string) -> bool { return run_open(target) }

@(private)
run_open :: proc(target: string) -> bool {
	expanded := expand_home(target)
	// Inside Flatpak, xdg-open cannot see host applications; use the
	// OpenURI portal when it is available.
	flatpak := os.get_env_alloc("FLATPAK_ID", context.allocator)
	is_flatpak := len(flatpak) > 0
	delete(flatpak)
	if is_flatpak && dbus.available() {
		reply, ok := dbus.call("org.freedesktop.portal.Desktop",
			"/org/freedesktop/portal/desktop", "org.freedesktop.portal.OpenURI",
			"OpenURI", []dbus.Arg{dbus.Arg(""), dbus.Arg(expanded), dbus.Arg(dbus.Empty_Dict{})}, 5000)
		if ok {
			defer dbus.message_unref(reply)
			if dbus.message_type(reply) != c.int(dbus.DBus_Message_Type.ERROR) { return true }
		}
	}
	c := detect_capabilities()
	if c.open == "gio" {
		return spawn([]string{"gio", "open", expanded})
	}
	return spawn([]string{"xdg-open", expanded})
}

@(private)
key_name :: proc(token: string) -> string {
	switch strings.to_lower(token) {
	case "ctrl", "control": return "Control_L"
	case "shift":           return "Shift_L"
	case "alt", "option":   return "Alt_L"
	case "super", "meta", "win", "cmd": return "Super_L"
	case "enter", "return": return "Return"
	case "esc", "escape":   return "Escape"
	case "space":           return "space"
	case "tab":             return "Tab"
	case "backspace":       return "BackSpace"
	case "delete", "del":   return "Delete"
	case "up":              return "Up"
	case "down":            return "Down"
	case "left":            return "Left"
	case "right":           return "Right"
	case "home":            return "Home"
	case "end":             return "End"
	case "pageup":          return "Page_Up"
	case "pagedown":        return "Page_Down"
	case "minus", "-":      return "minus"
	case "equal", "=":      return "equal"
	case "comma", ",":      return "comma"
	case "period", ".":     return "period"
	case "slash", "/":      return "slash"
	case "semicolon", ";":  return "semicolon"
	case "apostrophe", "'": return "apostrophe"
	case "bracketleft", "[": return "bracketleft"
	case "bracketright", "]": return "bracketright"
	case "backslash", "\\": return "backslash"
	case "grave", "`":      return "grave"
	}
	low := strings.to_lower(token)
	if len(low) >= 2 && low[0] == 'f' {
		if n, ok := strconv.parse_int(low[1:]); ok && n >= 1 && n <= 12 {
			return fmt.tprintf("F%d", n)
		}
	}
	if strings.has_prefix(low, "keypad ") {
		return fmt.tprintf("KP_%s", low[len("keypad "):])
	}
	if strings.has_prefix(low, "kp_") {
		return fmt.tprintf("KP_%s", low[3:])
	}
	return token
}

@(private)
wtype_mod :: proc(token: string) -> string {
	switch strings.to_lower(token) {
	case "ctrl", "control": return "ctrl"
	case "shift":           return "shift"
	case "alt", "option":   return "alt"
	case "super", "meta", "win", "cmd": return "logo"
	}
	return token
}

@(private)
wtype_key :: proc(token: string) -> string {
	switch strings.to_lower(token) {
	case "enter", "return": return "Return"
	case "esc", "escape":   return "Escape"
	case "space":           return "space"
	case "tab":             return "Tab"
	case "backspace":       return "BackSpace"
	case "delete", "del":   return "Delete"
	case "up":              return "Up"
	case "down":            return "Down"
	case "left":            return "Left"
	case "right":           return "Right"
	case "home":            return "Home"
	case "end":             return "End"
	case "pageup":          return "Page_Up"
	case "pagedown":        return "Page_Down"
	case "minus", "-":      return "minus"
	case "equal", "=":      return "equal"
	case "comma", ",":      return "comma"
	case "period", ".":     return "period"
	case "slash", "/":      return "slash"
	case "semicolon", ";":  return "semicolon"
	case "apostrophe", "'": return "apostrophe"
	case "bracketleft", "[": return "bracketleft"
	case "bracketright", "]": return "bracketright"
	case "backslash", "\\": return "backslash"
	case "grave", "`":      return "grave"
	}
	low := strings.to_lower(token)
	if len(low) >= 2 && low[0] == 'f' {
		if n, ok := strconv.parse_int(low[1:]); ok && n >= 1 && n <= 12 {
			return fmt.tprintf("F%d", n)
		}
	}
	if strings.has_prefix(low, "keypad ") {
		return fmt.tprintf("KP_%s", low[len("keypad "):])
	}
	if strings.has_prefix(low, "kp_") {
		return fmt.tprintf("KP_%s", low[3:])
	}
	return token
}

@(private)
linux_keycode :: proc(token: string) -> int {
	t := strings.to_lower(token)
	if len(t) == 1 {
		ch := t[0]
		if ch >= 'a' && ch <= 'z' {
			// evdev keycodes for QWERTY letter keys, indexed a..z.
			codes := [26]int{30, 48, 46, 32, 18, 33, 34, 35, 23, 36, 37, 38, 50, 49, 24, 25, 16, 19, 31, 20, 22, 47, 17, 45, 21, 44}
			return codes[int(ch - 'a')]
		}
		if ch >= '1' && ch <= '9' { return 2 + int(ch - '1') }
		if ch == '0' { return 11 }
	}
	switch t {
	case "enter", "return": return 28
	case "esc", "escape":   return 1
	case "space":           return 57
	case "tab":             return 15
	case "backspace":       return 14
	case "delete", "del":   return 111
	case "up":              return 103
	case "down":            return 108
	case "left":            return 105
	case "right":           return 106
	case "home":            return 102
	case "end":             return 107
	case "pageup":          return 104
	case "pagedown":        return 109
	case "minus", "-":      return 12
	case "equal", "=":      return 13
	case "comma", ",":      return 51
	case "period", ".":     return 52
	case "slash", "/":      return 53
	case "semicolon", ";":  return 39
	case "apostrophe", "'": return 40
	case "bracketleft", "[": return 26
	case "bracketright", "]": return 27
	case "backslash", "\\": return 43
	case "grave", "`":      return 41
	case "f1": return 59
	case "f2": return 60
	case "f3": return 61
	case "f4": return 62
	case "f5": return 63
	case "f6": return 64
	case "f7": return 65
	case "f8": return 66
	case "f9": return 67
	case "f10": return 68
	case "f11": return 87
	case "f12": return 88
	}
	return -1
}

@(private)
linux_mod_code :: proc(token: string) -> int {
	switch strings.to_lower(token) {
	case "ctrl", "control": return 29
	case "shift":           return 42
	case "alt", "option":   return 56
	case "super", "meta", "win", "cmd": return 125
	}
	return -1
}

@(private)
run_hotkey_wtype :: proc(mods: []string, key: string) -> bool {
	args: [dynamic]string
	defer delete(args)
	append(&args, "wtype")
	for m in mods {
		append(&args, "-M")
		append(&args, wtype_mod(m))
	}
	append(&args, "-k")
	append(&args, wtype_key(key))
	for i := len(mods) - 1; i >= 0; i -= 1 {
		append(&args, "-m")
		append(&args, wtype_mod(mods[i]))
	}
	return spawn(args[:])
}

@(private)
run_hotkey_ydotool :: proc(mods: []string, key: string) -> bool {
	code := linux_keycode(key)
	if code < 0 {
		set_input_error(fmt.tprintf("ydotool does not know key %s", key))
		return false
	}
	args: [dynamic]string
	defer delete(args)
	append(&args, "ydotool")
	append(&args, "key")
	for m in mods {
		mc := linux_mod_code(m)
		if mc > 0 {
			append(&args, fmt.tprintf("%d:1", mc))
		}
	}
	append(&args, fmt.tprintf("%d:1", code))
	append(&args, fmt.tprintf("%d:0", code))
	for i := len(mods) - 1; i >= 0; i -= 1 {
		mc := linux_mod_code(mods[i])
		if mc > 0 {
			append(&args, fmt.tprintf("%d:0", mc))
		}
	}
	return spawn(args[:])
}

@(private)
send_key :: proc(display: ^xlib.Display, name: string, press: bool) -> bool {
	cname := strings.clone_to_cstring(name)
	defer delete(cname)
	keysym := xlib.StringToKeysym(cname)
	if u64(keysym) == 0 {
		return false
	}
	keycode := xlib.KeysymToKeycode(display, keysym)
	if keycode == 0 {
		return false
	}
	XTestFakeKeyEvent(display, c.uint(keycode), press ? 1 : 0, 0)
	return true
}

run_hotkey :: proc(combo: string) -> bool {
	return run_hotkey_sync(combo)
}

run_hotkey_sync :: proc(combo: string) -> bool {
	if len(input_error) > 0 { delete(input_error); input_error = "" }
	if len(input_backend) > 0 { delete(input_backend); input_backend = "" }
	parts := strings.split(combo, "+")
	defer delete(parts)
	if len(parts) == 0 {
		set_input_error("empty hotkey")
		return false
	}
	mods: [dynamic]string
	defer delete(mods)
	key := ""
	for part in parts {
		name := strings.trim_space(part)
		if len(name) == 0 {
			continue
		}
		lower := strings.to_lower(name)
		switch lower {
		case "ctrl", "control", "shift", "alt", "option", "super", "meta", "win", "cmd":
			append(&mods, name)
		case:
			key = name
		}
	}
	if len(key) == 0 {
		set_input_error("hotkey has no key")
		return false
	}
	c := detect_capabilities()
	ok := false
	attempted_uinput := false
	if c.hotkey == "uinput" {
		input_backend = strings.clone("uinput")
		sync.mutex_lock(&uinput_mutex)
		uinput.clear_error()
		sync.mutex_unlock(&uinput_mutex)
		attempted_uinput = true
		sync.mutex_lock(&uinput_mutex)
		ok = uinput.hotkey(combo)
		sync.mutex_unlock(&uinput_mutex)
	} else if c.hotkey == "wtype" {
		input_backend = strings.clone("wtype")
		ok = run_hotkey_wtype(mods[:], key)
	} else if c.hotkey == "ydotool" {
		input_backend = strings.clone("ydotool")
		ok = run_hotkey_ydotool(mods[:], key)
	} else if c.hotkey == "xdotool" {
		input_backend = strings.clone("xdotool")
		ok = spawn([]string{"xdotool", "key", "--clearmodifiers", combo})
	} else if c.hotkey == "xtest" {
		input_backend = strings.clone("xtest")
		display := xlib.OpenDisplay(nil)
		if display == nil {
			set_input_error("cannot open the X display")
			return false
		}
		defer xlib.CloseDisplay(display)
		xmods: [dynamic]string
		defer delete(xmods)
		for m in mods {
			append(&xmods, key_name(m))
		}
		for m in xmods {
			_ = send_key(display, m, true)
		}
		ok = send_key(display, key_name(key), true)
		_ = send_key(display, key_name(key), false)
		for i := len(xmods) - 1; i >= 0; i -= 1 {
			_ = send_key(display, xmods[i], false)
		}
		xlib.Flush(display)
	} else {
		set_input_error("no hotkey backend for this session")
		return false
	}
	if !ok && len(input_error) == 0 {
		if attempted_uinput {
			err := uinput.load_error_string()
			if len(err) > 0 { set_input_error(err) } else { set_input_error("uinput did not accept the hotkey") }
		} else {
			backend := len(input_backend) > 0 ? input_backend : c.hotkey
			set_input_error(fmt.tprintf("%s did not accept the hotkey", backend))
		}
	}
	return ok
}
// X11 text injection: keysyms are looked up in the current XKB map, and
// missing characters are bound to scratch keycodes. This is the same mechanism
// xdotool uses, but in-process and without an external dependency.
@(private)
xtest_keysym_for_rune :: proc(r: rune) -> xlib.KeySym {
	cp := u64(r)
	if cp <= 0x7F { return xlib.KeySym(cp) }
	// Latin-1 keysyms are widely handled by older toolkits. Common typography
	// also has legacy keysyms; only fall back to Unicode keysyms when needed.
	if cp <= 0xFF { return xlib.KeySym(cp) }
	switch cp {
	case 0x20AC: return xlib.KeySym(0x20AC) // EuroSign has a real legacy keysym
	}
	// Everything else uses the Unicode keysym space. Mapping arbitrary
	// codepoints into the legacy range produces wrong glyphs (e.g. 0x2013 is
	// not en dash), so only known legacy keysyms are used above.
	return xlib.KeySym(0x01000000 | cp)
}

@(private)
xtest_shift_keycode :: proc(display: ^xlib.Display) -> xlib.KeyCode {
	ks := xlib.StringToKeysym("Shift_L")
	if ks == xlib.KeySym(0) { return 0 }
	return xlib.KeysymToKeycode(display, ks)
}

@(private)
run_text_xtest :: proc(text: string) -> bool {
	display := xlib.OpenDisplay(nil)
	if display == nil { return false }
	defer xlib.CloseDisplay(display)
	if xlib.Pending(display) > 0 {
		ev: xlib.XEvent
		for xlib.Pending(display) > 0 { xlib.NextEvent(display, &ev) }
	}

	state: xlib.XkbStateRec
	group: u8 = 0
	caps_was_locked := false
	if xlib.XkbGetState(display, u32(xlib.XkbUseCoreKbd), &state) == .Success {
		group = state.group
		caps_was_locked = (state.locked_mods & (1 << 1)) != 0
	}
	if caps_was_locked {
		// Lock-state manipulation is reliable even when Caps is remapped to
		// Escape/Control; synthesizing Caps_Lock is not.
		_ = XkbLockModifiers(display, u32(xlib.XkbUseCoreKbd), 1 << 1, 0)
		xlib.Sync(display, false)
	}
	defer if caps_was_locked {
		_ = XkbLockModifiers(display, u32(xlib.XkbUseCoreKbd), 1 << 1, 1 << 1)
		xlib.Sync(display, false)
	}

	// Held/locked modifiers would turn text into shortcuts or wrong symbols.
	// Release them for the duration and restore only those that were down.
	held_mods: [10]xlib.KeyCode
	held_n := 0
	mod_keys := [10]cstring{"Shift_L", "Shift_R", "Control_L", "Control_R", "Alt_L", "Alt_R", "Super_L", "Super_R", "ISO_Level3_Shift", "Mode_switch"}
	keys_before: [8]u32
	xlib.QueryKeymap(display, &keys_before[0])
	for name in mod_keys {
		kc := xlib.KeysymToKeycode(display, xlib.StringToKeysym(name))
		if kc == 0 { continue }
		if keys_before[int(kc) / 32] & (1 << (u32(kc) % 32)) != 0 {
			duplicate := false
			for i in 0 ..< held_n { if held_mods[i] == kc { duplicate = true; break } }
			if duplicate { continue }
			XTestFakeKeyEvent(display, c.uint(kc), 0, 0)
			held_mods[held_n] = kc
			held_n += 1
		}
	}
	if held_n > 0 { xlib.Sync(display, false) }
	// Do not re-press modifiers blindly: if the user released one while the
	// synthetic string was being typed, re-pressing would leave it stuck. The
	// physical release will restore the X server state naturally.
	_ = held_mods

	min_kc, max_kc: i32
	xlib.DisplayKeycodes(display, &min_kc, &max_kc)

	runes: [dynamic]rune
	defer delete(runes)
	ksyms: [dynamic]xlib.KeySym
	defer delete(ksyms)
	missing: [dynamic]xlib.KeySym
	defer delete(missing)
	rest := text
	for len(rest) > 0 {
		r, n := utf8.decode_rune_in_string(rest)
		if n <= 0 { break }
		rest = rest[n:]
		if r == '\r' { continue }
		ks := xlib.KeySym(0)
		if r == '\n' { ks = xlib.StringToKeysym("Return") }
		else if r == '\t' { ks = xlib.StringToKeysym("Tab") }
		else { ks = xtest_keysym_for_rune(r) }
		append(&runes, r)
		append(&ksyms, ks)
		if ks != xlib.KeySym(0) {
			kc := xlib.KeysymToKeycode(display, ks)
			found := false
			if kc != 0 {
				for lvl in 0 ..< 2 {
					if XkbKeycodeToKeysym(display, kc, c.int(group), c.int(lvl)) == ks { found = true; break }
				}
			}
			if !found {
				seen := false
				for m in missing { if m == ks { seen = true; break } }
				if !seen { append(&missing, ks) }
			}
		}
	}
	if len(runes) == 0 { return true }

	// Scratch keycode pool: only keycodes with no keysyms in any group/level.
	per: i32
	map_count := int(max_kc - min_kc + 1)
	map_ptr := xlib.GetKeyboardMapping(display, xlib.KeyCode(min_kc), max_kc - min_kc + 1, &per)
	if map_ptr == nil || per <= 0 { return false }
	defer XFree(map_ptr)
	kmap := ([^]xlib.KeySym)(map_ptr)[:map_count * int(per)]
	// Use one contiguous run of unbound keycodes. XChangeKeyboardMapping and
	// restoration operate on ranges, so selecting scattered keycodes could
	// overwrite a real key between two scratch slots.
	best_start := 0
	best_len := 0
	cur_start := 0
	cur_len := 0
	for kc in min_kc ..= max_kc {
		empty := true
		base := int(kc - min_kc) * int(per)
		for lvl in 0 ..< int(per) {
			if kmap[base + lvl] != xlib.KeySym(0) { empty = false; break }
		}
		if empty {
			if cur_len == 0 { cur_start = int(kc) }
			cur_len += 1
			if cur_len > best_len { best_len = cur_len; best_start = cur_start }
		} else {
			cur_len = 0
		}
	}
	scratch: [64]xlib.KeyCode
	scratch_n := min(best_len, len(scratch))
	for i in 0 ..< scratch_n { scratch[i] = xlib.KeyCode(u8(best_start + i)) }
	if scratch_n == 0 { return false }

	if scratch_n == 0 { return false }
	// Bind as many missing keysyms as the pool allows in one round-trip.
	bind_n := len(missing)
	overflow_kc := xlib.KeyCode(0)
	if bind_n >= scratch_n && scratch_n > 0 {
		// Keep the last scratch slot for characters that exceed the batch.
		bind_n = scratch_n - 1
		overflow_kc = scratch[scratch_n - 1]
	}
	overflow_used := false
	if bind_n > 0 {
		batch: [64]xlib.KeySym
		for i in 0 ..< bind_n { batch[i] = missing[i] }
		xlib.ChangeKeyboardMapping(display, scratch[0], 1, raw_data(batch[:bind_n]), i32(bind_n))
		xlib.Sync(display, false)
	}

	shift_kc := xtest_shift_keycode(display)
	ok := true
	for i in 0 ..< len(runes) {
		ks := ksyms[i]
		if ks == xlib.KeySym(0) { continue }
		kc := xlib.KeysymToKeycode(display, ks)
		need_shift := false
		if kc != 0 {
			l0 := XkbKeycodeToKeysym(display, kc, c.int(group), 0)
			l1 := XkbKeycodeToKeysym(display, kc, c.int(group), 1)
			if l0 != ks && l1 == ks { need_shift = true }
			else if l0 != ks && l1 != ks { kc = 0 }
		}
		if kc == 0 {
			idx := -1
			for m, mi in missing {
				if m == ks { idx = mi; break }
			}
			if idx >= 0 && idx < bind_n {
				kc = scratch[idx]
			} else if overflow_kc != 0 {
				// Overflow: bind the reserved slot and type immediately, but let
				// clients finish decoding the previous character first.
				if overflow_used { time.sleep(25 * time.Millisecond) }
				one := [1]xlib.KeySym{ks}
				xlib.ChangeKeyboardMapping(display, overflow_kc, 1, raw_data(one[:]), 1)
				xlib.Sync(display, false)
				kc = overflow_kc
				overflow_used = true
			}
		}
		if kc == 0 { ok = false; continue }
		if need_shift && shift_kc != 0 {
			XTestFakeKeyEvent(display, c.uint(shift_kc), 1, 0)
		}
		XTestFakeKeyEvent(display, c.uint(kc), 1, 0)
		XTestFakeKeyEvent(display, c.uint(kc), 0, 0)
		if need_shift && shift_kc != 0 {
			XTestFakeKeyEvent(display, c.uint(shift_kc), 0, 0)
		}
	}
	xlib.Sync(display, false)

	// Give clients time to process the synthetic events before removing the
	// keycode mappings; XSync only drains the server, not client event queues.
	if bind_n > 0 || overflow_used {
		time.sleep(60 * time.Millisecond)
		count := overflow_used ? scratch_n : bind_n
		zeros: [64]xlib.KeySym
		xlib.ChangeKeyboardMapping(display, scratch[0], 1, raw_data(zeros[:count]), i32(count))
		xlib.Sync(display, false)
	}
	return ok
}

Text_Job :: struct { text: string, uinput: bool, hotkey: bool }
text_worker_thread: ^thread.Thread
text_worker_busy: bool
text_worker_mutex: sync.Mutex
text_worker_error: string
text_queue: [dynamic]Text_Job
uinput_mutex: sync.Mutex

@(private)
text_worker :: proc(data: rawptr) {
	job := cast(^Text_Job)data
	for job != nil {
		ok := false
		if job.hotkey { ok = run_hotkey_sync(job.text) } else if job.uinput {
			sync.mutex_lock(&uinput_mutex)
			ok = uinput.type_text(job.text)
			sync.mutex_unlock(&uinput_mutex)
		} else {
			ok = run_text_xtest(job.text)
		}
		if len(job.text) > 0 { delete(job.text) }
		free(job)
		sync.mutex_lock(&text_worker_mutex)
		if !ok {
			if len(text_worker_error) > 0 { delete(text_worker_error) }
			text_worker_error = strings.clone("Text injection failed")
		}
		if len(text_queue) == 0 {
			text_worker_busy = false
			sync.mutex_unlock(&text_worker_mutex)
			job = nil
			break
		}
		next := text_queue[0]
		ordered_remove(&text_queue, 0)
		sync.mutex_unlock(&text_worker_mutex)
		job = new(Text_Job)
		job^ = next
	}
}

@(private)
spawn_text_job :: proc(text: string, use_uinput: bool, hotkey := false) -> bool {
	sync.mutex_lock(&text_worker_mutex)
	if text_worker_busy {
		if len(text_queue) < 64 {
			append(&text_queue, Text_Job{text = strings.clone(text), uinput = use_uinput, hotkey = hotkey})
			sync.mutex_unlock(&text_worker_mutex)
			return true
		}
		sync.mutex_unlock(&text_worker_mutex)
		return false
	}
	previous := text_worker_thread
	text_worker_thread = nil
	sync.mutex_unlock(&text_worker_mutex)
	if previous != nil {
		thread.join(previous)
		thread.destroy(previous)
	}
	sync.mutex_lock(&text_worker_mutex)
	job := new(Text_Job)
	job.text = strings.clone(text)
	job.uinput = use_uinput
	job.hotkey = hotkey
	text_worker_busy = true
	text_worker_thread = thread.create_and_start_with_data(rawptr(job), text_worker, self_cleanup = false)
	if text_worker_thread == nil {
		text_worker_busy = false
		delete(job.text)
		free(job)
		sync.mutex_unlock(&text_worker_mutex)
		return false
	}
	sync.mutex_unlock(&text_worker_mutex)
	return true
}

text_take_error :: proc() -> string {
	sync.mutex_lock(&text_worker_mutex)
	result := text_worker_error
	text_worker_error = ""
	sync.mutex_unlock(&text_worker_mutex)
	return result
}

@(private)
text_worker_join :: proc() {
	sync.mutex_lock(&text_worker_mutex)
	worker := text_worker_thread
	text_worker_thread = nil
	sync.mutex_unlock(&text_worker_mutex)
	if worker != nil {
		thread.join(worker)
		thread.destroy(worker)
	}
	sync.mutex_lock(&text_worker_mutex)
	text_worker_busy = false
	for queued in text_queue { if len(queued.text) > 0 { delete(queued.text) } }
	clear(&text_queue)
	sync.mutex_unlock(&text_worker_mutex)
}


run_text :: proc(text: string) -> bool {
	if len(text) == 0 {
		set_input_error("empty text")
		return false
	}
	if len(text) > 256 * 1024 {
		set_input_error("text is too large to type safely")
		return false
	}
	if len(input_error) > 0 { delete(input_error); input_error = "" }
	if len(input_backend) > 0 { delete(input_backend); input_backend = "" }
	c := detect_capabilities()
	ok := false
	attempted_uinput := false
	if c.text == "xtest" {
		// XTest is the preferred X11 backend; uinput is never used there.
		input_backend = strings.clone("xtest")
		ok = spawn_text_job(text, false)
	} else if c.text == "wtype" {
		input_backend = strings.clone("wtype")
		// Text can contain passwords; never put it in the child's argv.
		ok = spawn_stdin([]string{"wtype", "-"}, text)
	} else if c.text == "ydotool" {
		input_backend = strings.clone("ydotool")
		ok = spawn_stdin([]string{"ydotool", "type", "--file", "-"}, text)
	} else if c.text == "xdotool" {
		input_backend = strings.clone("xdotool")
		ok = spawn_stdin([]string{"xdotool", "type", "--clearmodifiers", "--delay", "12", "--file", "-"}, text)
	} else if c.text == "uinput" {
		input_backend = strings.clone("uinput")
		sync.mutex_lock(&uinput_mutex)
		uinput.clear_error()
		sync.mutex_unlock(&uinput_mutex)
		attempted_uinput = true
		ok = spawn_text_job(text, true)
	}
	// On Wayland, an absent or unstartable CLI tool falls through to the
	// opt-in virtual keyboard. Never retry an already-attempted uinput
	// injection: it may have emitted a prefix before failing.
	if !ok && !attempted_uinput && c.text != "xtest" && is_wayland() {
		if len(input_backend) > 0 { delete(input_backend); input_backend = "" }
		input_backend = strings.clone("uinput")
		sync.mutex_lock(&uinput_mutex)
		uinput.clear_error()
		sync.mutex_unlock(&uinput_mutex)
		attempted_uinput = true
		ok = spawn_text_job(text, true)
	}
	if !ok && len(input_error) == 0 {
		if attempted_uinput {
			err := uinput.load_error_string()
			if len(err) > 0 { set_input_error(err) } else { set_input_error("uinput did not accept the text") }
		} else {
			backend := len(input_backend) > 0 ? input_backend : c.text
			set_input_error(backend == "none" ? "no text backend for this session" : fmt.tprintf("%s did not accept the text", backend))
		}
	}
	return ok
}
// CLI fallbacks, in the plan's order: wpctl for pure PipeWire, then pactl,
// then amixer. libpulse is tried first by the public action procedures.
@(private)
run_volume_cli :: proc(mode: string) -> bool {
	if have_tool("wpctl") {
		switch mode {
		case "up":   return spawn([]string{"wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "5%+"})
		case "down": return spawn([]string{"wpctl", "set-volume", "@DEFAULT_AUDIO_SINK@", "5%-"})
		case "mute": return spawn([]string{"wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"})
		}
		return false
	}
	if have_tool("pactl") {
		switch mode {
		case "up":   return spawn([]string{"pactl", "set-sink-volume", "@DEFAULT_SINK@", "+5%"})
		case "down": return spawn([]string{"pactl", "set-sink-volume", "@DEFAULT_SINK@", "-5%"})
		case "mute": return spawn([]string{"pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"})
		}
		return false
	}
	if have_tool("amixer") {
		switch mode {
		case "up":   return spawn([]string{"amixer", "-D", "pulse", "sset", "Master", "5%+"})
		case "down": return spawn([]string{"amixer", "-D", "pulse", "sset", "Master", "5%-"})
		case "mute": return spawn([]string{"amixer", "-D", "pulse", "sset", "Master", "toggle"})
		}
		return false
	}
	return false
}

@(private)
run_mute_cli :: proc(target: string) -> bool {
	microphone := target == "mic"
	if have_tool("wpctl") {
		dev := microphone ? "@DEFAULT_AUDIO_SOURCE@" : "@DEFAULT_AUDIO_SINK@"
		return spawn([]string{"wpctl", "set-mute", dev, "toggle"})
	}
	if have_tool("pactl") {
		if microphone {
			return spawn([]string{"pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle"})
		}
		return spawn([]string{"pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"})
	}
	if have_tool("amixer") {
		if microphone {
			return spawn([]string{"amixer", "-D", "pulse", "sset", "Capture", "toggle"})
		}
		return spawn([]string{"amixer", "-D", "pulse", "sset", "Master", "toggle"})
	}
	return false
}

@(private)
mute_state_cli :: proc(target: string) -> bool {
	microphone := target == "mic"
	if have_tool("wpctl") {
		dev := microphone ? "@DEFAULT_AUDIO_SOURCE@" : "@DEFAULT_AUDIO_SINK@"
		out := run_capture([]string{"wpctl", "get-volume", dev})
		defer if len(out) > 0 { delete(out) }
		return strings.contains(out, "MUTED")
	}
	if have_tool("pactl") {
		args := microphone ? []string{"pactl", "get-source-mute", "@DEFAULT_SOURCE@"} : []string{"pactl", "get-sink-mute", "@DEFAULT_SINK@"}
		out := run_capture(args)
		defer if len(out) > 0 { delete(out) }
		lower := strings.to_lower(out)
		defer delete(lower)
		return strings.contains(lower, "yes")
	}
	if have_tool("amixer") {
		dev := microphone ? "Capture" : "Master"
		out := run_capture([]string{"amixer", "-D", "pulse", "get", dev})
		defer if len(out) > 0 { delete(out) }
		return strings.contains(out, "[off]")
	}
	return false
}

run_volume :: proc(mode: string) -> bool {
	c := detect_capabilities()
	if c.volume == "libpulse" || pulse.connected() {
		if pulse.run_volume(mode) {
			return true
		}
	}
	return run_volume_cli(mode)
}

run_mute_set :: proc(target: string, muted: bool) -> bool {
	c := detect_capabilities()
	if c.volume == "libpulse" || pulse.connected() {
		if pulse.set_mute(target, muted) { return true }
	}
	microphone := target == "mic"
	state := muted ? "1" : "0"
	if have_tool("wpctl") {
		dev := microphone ? "@DEFAULT_AUDIO_SOURCE@" : "@DEFAULT_AUDIO_SINK@"
		return spawn([]string{"wpctl", "set-mute", dev, state})
	}
	if have_tool("pactl") {
		if microphone {
			return spawn([]string{"pactl", "set-source-mute", "@DEFAULT_SOURCE@", state})
		}
		return spawn([]string{"pactl", "set-sink-mute", "@DEFAULT_SINK@", state})
	}
	if have_tool("amixer") {
		dev := microphone ? "Capture" : "Master"
		return spawn([]string{"amixer", "-D", "pulse", "sset", dev, muted ? "mute" : "unmute"})
	}
	return false
}

@(private)
run_wait :: proc(command: []string) -> bool {
	process, err := os.process_start(os.Process_Desc{command = command})
	if err != nil { return false }
	start := time.tick_now()
	for {
		state, werr := os.process_wait(process, 0)
		if werr == nil && state.exited { return state.success }
		if f64(time.tick_since(start)) / f64(time.Second) > 1.0 {
			_ = os.process_kill(process)
			_, _ = os.process_wait(process)
			return false
		}
		time.sleep(10 * time.Millisecond)
	}
}

@(private)
run_mute_set_wait :: proc(target: string, muted: bool) -> bool {
	microphone := target == "mic"
	state := muted ? "1" : "0"
	if have_tool("wpctl") {
		dev := microphone ? "@DEFAULT_AUDIO_SOURCE@" : "@DEFAULT_AUDIO_SINK@"
		return run_wait([]string{"wpctl", "set-mute", dev, state})
	}
	if have_tool("pactl") {
		if microphone { return run_wait([]string{"pactl", "set-source-mute", "@DEFAULT_SOURCE@", state}) }
		return run_wait([]string{"pactl", "set-sink-mute", "@DEFAULT_SINK@", state})
	}
	if have_tool("amixer") {
		dev := microphone ? "Capture" : "Master"
		return run_wait([]string{"amixer", "-D", "pulse", "sset", dev, muted ? "mute" : "unmute"})
	}
	return false
}

run_ptt :: proc(target: string, pressed: bool) -> bool {
	c := detect_capabilities()
	if c.volume == "libpulse" || pulse.connected() {
		return pulse.set_mute(target, !pressed)
	}
	// Keep the UI responsive when libpulse is unavailable; the CLI helper runs
	// asynchronously like the other mute paths.
	return run_mute_set(target, !pressed)
}

@(private)
run_named_cli_wait :: proc(target, name: string, muted: bool) -> bool {
	if len(name) == 0 { return false }
	state := muted ? "1" : "0"
	microphone := target == "mic" || target == "source" || target == "microphone"
	if have_tool("pactl") {
		if microphone { return run_wait([]string{"pactl", "set-source-mute", name, state}) }
		return run_wait([]string{"pactl", "set-sink-mute", name, state})
	}
	if have_tool("wpctl") {
		return run_wait([]string{"wpctl", "set-mute", name, state})
	}
	return false
}

// ptt_device captures the concrete default device at key-down. Pass it to
// run_ptt_device on key-up so a device switch cannot mute the wrong one.
ptt_device :: proc(target: string) -> string {
	microphone := target == "mic" || target == "source" || target == "microphone"
	if pulse.connected() {
		_ = pulse.refresh_defaults()
		name := microphone ? pulse.default_source_name() : pulse.default_sink_name()
		if len(name) > 0 { return name }
		delete(name)
	}
	return ""
}

@(private)
run_named_cli :: proc(target, name: string, muted: bool) -> bool {
	return run_named_cli_wait(target, name, muted)
}

run_ptt_device :: proc(target, name: string, pressed: bool) -> bool {
	muted := !pressed
	if len(name) > 0 && pulse.set_mute_by_name(target, name, muted) { return true }
	if len(name) > 0 { return run_named_cli(target, name, muted) }
	return run_ptt(target, pressed)
}

run_mute_set_name :: proc(target, name: string, muted: bool) -> bool {
	if len(name) > 0 {
		if pulse.set_mute_by_name(target, name, muted) { return true }
		return run_named_cli_wait(target, name, muted)
	}
	return run_mute_set(target, muted)
}

run_mute :: proc(target: string) -> bool {
	c := detect_capabilities()
	if c.volume == "libpulse" || pulse.connected() {
		if pulse.run_mute(target) {
			return true
		}
	}
	return run_mute_cli(target)
}

// mute_state_cli_probe lets a background poller avoid the libpulse context,
// which belongs to the UI thread. It uses only the desktop CLI fallbacks.
mute_state_cli_probe :: proc(target: string) -> bool {
	return mute_state_cli(target)
}

mute_state_cli_ok :: proc(target: string) -> (bool, bool) {
	microphone := target == "mic"
	if have_tool("wpctl") {
		dev := microphone ? "@DEFAULT_AUDIO_SOURCE@" : "@DEFAULT_AUDIO_SINK@"
		out := run_capture([]string{"wpctl", "get-volume", dev})
		defer if len(out) > 0 { delete(out) }
		if len(out) == 0 { return false, false }
		if strings.contains(out, "Volume") || strings.contains(out, "MUTED") { return strings.contains(out, "MUTED"), true }
	}
	if have_tool("pactl") {
		args := microphone ? []string{"pactl", "get-source-mute", "@DEFAULT_SOURCE@"} : []string{"pactl", "get-sink-mute", "@DEFAULT_SINK@"}
		out := run_capture(args)
		defer if len(out) > 0 { delete(out) }
		if len(out) == 0 { return false, false }
		lower := strings.to_lower(out)
		defer delete(lower)
		if strings.contains(lower, "mute:") { return strings.contains(lower, "yes"), true }
	}
	if have_tool("amixer") {
		dev := microphone ? "Capture" : "Master"
		out := run_capture([]string{"amixer", "-D", "pulse", "get", dev})
		defer if len(out) > 0 { delete(out) }
		if len(out) == 0 { return false, false }
		if strings.contains(out, "[off]") || strings.contains(out, "[on]") { return strings.contains(out, "[off]"), true }
	}
	return false, false
}

native_audio_available :: proc() -> bool {
	c := detect_capabilities()
	return c.volume == "libpulse" || pulse.connected()
}

mute_state_native :: proc(target: string) -> (bool, bool) {
	if pulse.connected() {
		return pulse.mute_state(target)
	}
	return false, false
}

mute_state :: proc(target: string) -> bool {
	c := detect_capabilities()
	if c.volume == "libpulse" || pulse.connected() {
		if muted, ok := pulse.mute_state(target); ok {
			return muted
		}
	}
	return mute_state_cli(target)
}

capslock_state :: proc() -> bool {
	out := run_capture([]string{"xset", "q"})
	defer if len(out) > 0 { delete(out) }
	lines := strings.split_lines(out)
	defer delete(lines)
	for line in lines {
		if strings.contains(line, "Caps Lock") {
			idx := strings.index(line, ":")
			if idx >= 0 {
				rest := strings.trim_space(line[idx + 1:])
				return strings.has_prefix(rest, "on")
			}
		}
	}
	return false
}

state_command_ok :: proc(cmd: string) -> bool {
	if len(strings.trim_space(cmd)) == 0 { return false }
	process, err := os.process_start(os.Process_Desc{command = []string{"/bin/sh", "-c", cmd}})
	if err != nil { return false }
	state, _ := os.process_wait(process)
	return state.exit_code == 0
}

@(private)
list_mpris_players_gdbus :: proc() -> [dynamic]string {
	out := run_capture([]string{"gdbus", "call", "--session", "--dest", "org.freedesktop.DBus", "--object-path", "/org/freedesktop/DBus", "--method", "org.freedesktop.DBus.ListNames"})
	defer delete(out)
	players: [dynamic]string
	needle := "org.mpris.MediaPlayer2."
	rest := out
	for {
		idx := strings.index(rest, needle)
		if idx < 0 {
			break
		}
		rest = rest[idx + len(needle):]
		end := len(rest)
		for i in 0 ..< len(rest) {
			ch := rest[i]
			if ch == '\'' || ch == '"' || ch == ',' || ch == ']' || ch == ' ' {
				end = i
				break
			}
		}
		name := fmt.aprintf("%s%s", needle, rest[:end])
		append(&players, name)
		if len(rest) == end {
			break
		}
		rest = rest[end:]
	}
	return players
}

@(private)
mpris_cached :: proc() -> string {
	root := os.get_env_alloc("XDG_CACHE_HOME", context.allocator)
	if len(root) == 0 {
		home := os.get_env_alloc("HOME", context.allocator)
		defer delete(home)
		if len(home) == 0 {
			return ""
		}
		root = fmt.tprintf("%s/.cache", home)
	}
	path := fmt.tprintf("%s/starkad/last_player", root)
	data, err := os.read_entire_file_from_path(path, context.allocator)
	if err != nil {
		return ""
	}
	defer delete(data)
	return strings.clone(strings.trim_space(string(data)))
}

@(private)
mpris_cache_store :: proc(dest: string) {
	if len(dest) == 0 {
		return
	}
	root := os.get_env_alloc("XDG_CACHE_HOME", context.allocator)
	if len(root) == 0 {
		home := os.get_env_alloc("HOME", context.allocator)
		defer delete(home)
		if len(home) == 0 {
			return
		}
		root = fmt.tprintf("%s/.cache", home)
	}
	dir := fmt.tprintf("%s/starkad", root)
	_ = os.make_directory_all(dir)
	path := fmt.tprintf("%s/last_player", dir)
	_ = os.write_entire_file_from_string(path, strings.concatenate({dest, "\n"}))
}

// PlaybackStatus via the properties interface; "" on failure.
@(private)
mpris_status_gdbus :: proc(dest: string) -> string {
	out := run_capture([]string{"gdbus", "call", "--session", "--dest", dest, "--object-path", "/org/mpris/MediaPlayer2", "--method", "org.freedesktop.DBus.Properties.Get", "org.mpris.MediaPlayer2.Player", "PlaybackStatus"})
	defer delete(out)
	if strings.contains(out, "Playing") {
		return "Playing"
	}
	if strings.contains(out, "Paused") {
		return "Paused"
	}
	if strings.contains(out, "Stopped") {
		return "Stopped"
	}
	return ""
}

// Pick the media destination the way the OS would: an explicit user pin wins,
// then whoever is actually playing, then the last player we commanded.
@(private)
pick_mpris_player :: proc(prefer: string) -> string {
	cached := mpris_cached()
	defer delete(cached)

	// Native tracking is authoritative while the session bus is connected.
	// Do not rescan on every key press; NameOwnerChanged keeps the list live.
	if dbus.available() {
		player := mpris.pick(prefer, cached)
		if mpris.active() {
			return player
		}
		if len(player) > 0 {
			return player
		}
	}

	// CLI fallback for systems where the native layer cannot reach a bus.
	players := list_mpris_players_gdbus()
	if len(players) == 0 {
		return ""
	}
	defer {
		for p in players { delete(p) }
		delete(players)
	}
	pin := strings.to_lower(prefer)
	defer delete(pin)
	fallback := ""
	playing := ""
	for p in players {
		if len(pin) > 0 && strings.contains(strings.to_lower(p), pin) {
			return strings.clone(p)
		}
		if len(fallback) == 0 {
			fallback = strings.clone(p)
		}
		if len(playing) == 0 && mpris_status_gdbus(p) == "Playing" {
			playing = strings.clone(p)
		}
	}
	if len(playing) > 0 {
		delete(fallback)
		return playing
	}
	if len(cached) > 0 {
		for p in players {
			if strings.contains(p, cached) {
				delete(fallback)
				return strings.clone(p)
			}
		}
	}
	if len(fallback) > 0 {
		return fallback
	}
	return ""
}

@(private)
last_quoted :: proc(text: string) -> string {
	best := ""
	i := 0
	for i < len(text) {
		ch := text[i]
		if ch == '\'' || ch == '"' {
			q := ch
			j := i + 1
			for j < len(text) && text[j] != q {
				j += 1
			}
			if j < len(text) {
				best = string(text[i + 1:j])
				i = j
			}
		}
		i += 1
	}
	return best
}

// Best-effort WM_CLASS of the focused window across X11 and GNOME Wayland.
focus_display: ^xlib.Display
focus_root: xlib.Window
focus_active_atom: xlib.Atom
focus_class_atom: xlib.Atom
focus_pid_atom: xlib.Atom
focus_inited: bool
focus_cached: string
focus_cached_instance: string
wl_focus_ready: bool
wl_focus_generation: u64
wl_focus_app: string
wl_focus_class: string
wl_focus_instance: string
wl_owner_checked: f64
wl_owner_cached: bool
wl_focus_dirty: bool
wl_focus_queried: bool
wl_focus_source: string

@(private)
x_ignore_error :: proc "c" (display: ^xlib.Display, event: ^xlib.XErrorEvent) -> i32 {
	return 0
}

@(private)
focus_read_active :: proc(display: ^xlib.Display) -> string {
	old_handler := xlib.SetErrorHandler(x_ignore_error)
	defer _ = xlib.SetErrorHandler(old_handler)
	act_type: xlib.Atom
	act_format: i32
	nitems: uint
	bytes_after: uint
	props: rawptr
	if xlib.GetWindowProperty(display, focus_root, focus_active_atom, 0, 1, false, xlib.Atom(0),
		&act_type, &act_format, &nitems, &bytes_after, &props) != 0 || props == nil {
		return ""
	}
	defer XFree(props)
	if act_format != 32 || nitems == 0 { return "" }
	win := xlib.Window((cast(^c.ulong)props)^)
	if win == 0 { return "" }
	// Watch WM_CLASS on the active window: some toolkits set it after mapping.
	xlib.SelectInput(display, win, {.PropertyChange})

	// Ignore our own editor window by pid where possible.
	pid_type: xlib.Atom
	pid_format: i32
	pid_n: uint
	pid_bytes: uint
	pid_props: rawptr
	if xlib.GetWindowProperty(display, win, focus_pid_atom, 0, 1, false, xlib.Atom(0),
		&pid_type, &pid_format, &pid_n, &pid_bytes, &pid_props) == 0 && pid_props != nil {
		if pid_format == 32 && pid_n > 0 {
			wpid := u32((cast(^c.ulong)pid_props)^)
			if int(wpid) == int(posix.getpid()) { XFree(pid_props); return "" }
		}
		XFree(pid_props)
	}

	// WM_CLASS returns "instance\0class\0". Prefer the class name, which is
	// what desktop files' StartupWMClass usually references.
	cprops: rawptr
	cformat: i32
	cn: uint
	cbytes: uint
	if xlib.GetWindowProperty(display, win, focus_class_atom, 0, 1024, false, xlib.Atom(31),
		&act_type, &cformat, &cn, &cbytes, &cprops) != 0 || cprops == nil {
		return ""
	}
	defer XFree(cprops)
	if cn == 0 { return "" }
	raw := (cast([^]u8)cprops)[:cn]
	first := -1
	second := -1
	for b, i in raw {
		if b == 0 {
			if first < 0 { first = i } else { second = i; break }
		}
	}
	if first < 0 { return "" }
	inst := string(raw[:first])
	if len(focus_cached_instance) > 0 { delete(focus_cached_instance) }
	focus_cached_instance = strings.clone(inst)
	cls := string(raw[first + 1:second >= 0 ? second : len(raw)])
	if len(cls) == 0 { return "" }
	lower := strings.to_lower(cls)
	if lower == "starkad" || strings.contains(lower, "starkad") { return "" }
	return strings.clone(cls)
}

@(private)
focus_poll :: proc() -> bool {
	if !focus_inited {
		focus_display = xlib.OpenDisplay(nil)
		if focus_display == nil { return false }
		focus_root = xlib.DefaultRootWindow(focus_display)
		focus_active_atom = xlib.InternAtom(focus_display, "_NET_ACTIVE_WINDOW", false)
		focus_class_atom = xlib.InternAtom(focus_display, "WM_CLASS", false)
		focus_pid_atom = xlib.InternAtom(focus_display, "_NET_WM_PID", false)
		xlib.SelectInput(focus_display, focus_root, {.PropertyChange})
		focus_inited = true
		focus_cached = focus_read_active(focus_display)
		return true
	}
	ev: xlib.XEvent
	changed := false
	for xlib.Pending(focus_display) > 0 {
		xlib.NextEvent(focus_display, &ev)
		if ev.type == .PropertyNotify && (ev.xproperty.atom == focus_active_atom || ev.xproperty.atom == focus_class_atom) {
			changed = true
		}
	}
	if changed {
		next := focus_read_active(focus_display)
		if len(focus_cached) > 0 { delete(focus_cached) }
		focus_cached = next
	}
	return changed
}

@(private)
wl_focus_store :: proc(message: dbus.DBus_Message, source: string) -> bool {
	iter, ok := dbus.iter_init(message)
	if !ok { return false }
	app, app_ok := dbus.iter_get_string(&iter)
	if !app_ok { return false }
	class := ""
	instance := ""
	if dbus.iter_next(&iter) {
		if s, class_ok := dbus.iter_get_string(&iter); class_ok { class = s }
		if dbus.iter_next(&iter) {
			if s, inst_ok := dbus.iter_get_string(&iter); inst_ok { instance = s }
		}
	}
	if strings.contains(strings.to_lower(app, context.temp_allocator), "starkad") || strings.contains(strings.to_lower(class, context.temp_allocator), "starkad") || strings.contains(strings.to_lower(instance, context.temp_allocator), "starkad") {
		if len(app) > 0 { delete(app) }
		if len(class) > 0 { delete(class) }
		if len(instance) > 0 { delete(instance) }
		app = ""
		class = ""
		instance = ""
	}
	if len(wl_focus_app) > 0 { delete(wl_focus_app) }
	if len(wl_focus_class) > 0 { delete(wl_focus_class) }
	if len(wl_focus_instance) > 0 { delete(wl_focus_instance) }
	wl_focus_app = app
	wl_focus_class = class
	wl_focus_instance = instance
	wl_focus_source = source
	wl_focus_dirty = true
	return true
}

@(private)
wl_focus_signal :: proc(message: dbus.DBus_Message, user_data: rawptr) -> bool {
	return wl_focus_store(message, "gnome")
}

@(private)
wl_kwin_signal :: proc(message: dbus.DBus_Message, user_data: rawptr) -> bool {
	return wl_focus_store(message, "kwin")
}

@(private)
wl_owner_changed :: proc(message: dbus.DBus_Message, user_data: rawptr) -> bool {
	if dbus.message_sender(message) != "org.freedesktop.DBus" { return false }
	iter, ok := dbus.iter_init(message)
	if !ok { return false }
	name, name_ok := dbus.iter_get_string(&iter)
	if !name_ok { return false }
	defer delete(name)
	if name != "com.starkad.Focus" && name != "com.starkad.FocusSink" { return false }
	wl_focus_queried = false
	wl_focus_dirty = true
	return true
}

@(private)
wayland_focus_query :: proc(dest, path, iface, source: string) {
	// Keep focus probing off the critical path: a missing compositor helper
	// must not stall the UI for seconds. The signal listener fills the cache.
	reply, ok := dbus.call(dest, path, iface, "GetFocus", nil, 50)
	if !ok { return }
	defer dbus.message_unref(reply)
	if dbus.message_type(reply) == c.int(dbus.DBus_Message_Type.ERROR) { return }
	iter, iter_ok := dbus.iter_init(reply)
	if !iter_ok { return }
	app, app_ok := dbus.iter_get_string(&iter)
	if !app_ok { return }
	class := ""
	instance := ""
	if dbus.iter_next(&iter) {
		if s, class_ok := dbus.iter_get_string(&iter); class_ok { class = s }
		if dbus.iter_next(&iter) {
			if s, inst_ok := dbus.iter_get_string(&iter); inst_ok { instance = s }
		}
	}
	if strings.contains(strings.to_lower(app, context.temp_allocator), "starkad") || strings.contains(strings.to_lower(class, context.temp_allocator), "starkad") || strings.contains(strings.to_lower(instance, context.temp_allocator), "starkad") {
		if len(app) > 0 { delete(app) }
		if len(class) > 0 { delete(class) }
		if len(instance) > 0 { delete(instance) }
		app = ""
		class = ""
		instance = ""
	}
	if len(wl_focus_app) > 0 { delete(wl_focus_app) }
	if len(wl_focus_class) > 0 { delete(wl_focus_class) }
	if len(wl_focus_instance) > 0 { delete(wl_focus_instance) }
	wl_focus_app = app
	wl_focus_class = class
	wl_focus_instance = instance
	wl_focus_source = source
	wl_focus_queried = true
	wl_focus_dirty = true
}

@(private)
wayland_focus_init :: proc() {
	if !dbus.available() { return }
	gen := dbus.generation()
	if wl_focus_ready && wl_focus_generation == gen { return }
	wl_focus_ready = true
	wl_focus_generation = gen
	wl_focus_queried = false
	_ = dbus.add_match("type='signal',sender='com.starkad.Focus',interface='com.starkad.Focus',member='FocusChanged'")
	_ = dbus.add_signal_listener("com.starkad.Focus", "FocusChanged", "/com/starkad/Focus", wl_focus_signal)
	_ = dbus.add_match("type='signal',sender='com.starkad.FocusSink',interface='com.starkad.FocusSink',member='FocusChanged'")
	_ = dbus.add_signal_listener("com.starkad.FocusSink", "FocusChanged", "/com/starkad/FocusSink", wl_kwin_signal)
	_ = dbus.add_match("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='com.starkad.Focus'")
	_ = dbus.add_match("type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='com.starkad.FocusSink'")
	_ = dbus.add_signal_listener("org.freedesktop.DBus", "NameOwnerChanged", "", wl_owner_changed)
	wayland_focus_query("com.starkad.Focus", "/com/starkad/Focus", "com.starkad.Focus", "gnome")
	if !wl_focus_queried {
		wayland_focus_query("com.starkad.FocusSink", "/com/starkad/FocusSink", "com.starkad.FocusSink", "kwin")
	}
}

@(private)
wayland_focus_owner_names :: proc() -> [2]bool {
	_, g := dbus.get_name_owner("com.starkad.Focus")
	_, k := dbus.get_name_owner("com.starkad.FocusSink")
	return {g, k}
}

@(private)
wayland_focus_owner :: proc() -> bool {
	now := f64(time.time_to_unix(time.now()))
	if wl_owner_checked > 0 && now - wl_owner_checked < 2.0 { return wl_owner_cached }
	wl_owner_checked = now
	_, gnome := dbus.get_name_owner("com.starkad.Focus")
	_, kwin := dbus.get_name_owner("com.starkad.FocusSink")
	wl_owner_cached = gnome || kwin
	if !wl_focus_queried {
		if gnome {
			wayland_focus_query("com.starkad.Focus", "/com/starkad/Focus", "com.starkad.Focus", "gnome")
		} else if kwin {
			wayland_focus_query("com.starkad.FocusSink", "/com/starkad/FocusSink", "com.starkad.FocusSink", "kwin")
		}
	}
	if !gnome && !kwin {
		if len(wl_focus_app) > 0 { delete(wl_focus_app); wl_focus_app = "" }
		if len(wl_focus_class) > 0 { delete(wl_focus_class); wl_focus_class = "" }
		if len(wl_focus_instance) > 0 { delete(wl_focus_instance); wl_focus_instance = "" }
		wl_focus_source = ""
		wl_focus_queried = false
		wl_focus_dirty = true
	}
	return gnome || kwin
}

focus_backend :: proc() -> string {
	session_alloc := os.get_env_alloc("XDG_SESSION_TYPE", context.allocator)
	defer delete(session_alloc)
	if is_wayland() {
		wayland_focus_init()
		if wayland_focus_owner() {
			if len(wl_focus_source) > 0 { return wl_focus_source }
			if wayland_focus_owner_names()[0] { return "gnome" }
			return "kwin"
		}
		return "none"
	}
	disp := os.get_env_alloc("DISPLAY", context.allocator)
	defer delete(disp)
	if len(disp) > 0 { return "x11" }
	return "none"
}

focus_events_poll :: proc() -> bool {
	if is_wayland() {
		wayland_focus_init()
		if wl_focus_dirty { wl_focus_dirty = false; return true }
		return false
	}
	return focus_poll()
}

active_app_class :: proc() -> string {
	if is_wayland() {
		wayland_focus_init()
		if len(wl_focus_class) > 0 { return strings.clone(wl_focus_class) }
		return strings.clone(wl_focus_app)
	}
	_ = focus_poll()
	return strings.clone(focus_cached)
}

active_app_instance :: proc() -> string {
	if is_wayland() {
		wayland_focus_init()
		if len(wl_focus_instance) > 0 { return strings.clone(wl_focus_instance) }
		return strings.clone(wl_focus_app)
	}
	_ = focus_poll()
	return strings.clone(focus_cached_instance)
}


// Advance the shared audio and D-Bus dispatchers from the app loop. The
// libpulse context processes subscriptions here and reconnects with backoff.
pump_backends :: proc() {
	wayland_focus_init()
	if is_wayland() {
		// Owner loss must invalidate cached focus even when Settings is not open.
		_ = wayland_focus_owner()
	}
	if pulse.available() {
		_ = pulse.pump()
	}
	if dbus.available() {
		_ = mpris.pump()
	}
}

// Release the shared audio context, session-bus connection, player state and
// the opt-in virtual keyboard.
shutdown_backends :: proc() {
	text_worker_join()
	pulse.shutdown()
	mpris.shutdown()
	dbus.shutdown()
	uinput.shutdown()
	if len(input_error) > 0 { delete(input_error); input_error = "" }
	if len(input_backend) > 0 { delete(input_backend); input_backend = "" }
	sync.mutex_lock(&text_worker_mutex)
	if len(text_worker_error) > 0 { delete(text_worker_error); text_worker_error = "" }
	sync.mutex_unlock(&text_worker_mutex)
}

@(private)
run_media_playerctl :: proc(mode: string) -> bool {
	cmd := "play-pause"
	switch mode {
	case "play": cmd = "play"
	case "pause": cmd = "pause"
	case "next": cmd = "next"
	case "prev", "previous": cmd = "previous"
	case "stop": cmd = "stop"
	}
	return spawn([]string{"playerctl", cmd})
}

@(private)
run_media_gdbus :: proc(mode, player: string) -> bool {
	method := ""
	switch mode {
	case "play_pause": method = "org.mpris.MediaPlayer2.Player.PlayPause"
	case "play":       method = "org.mpris.MediaPlayer2.Player.Play"
	case "pause":      method = "org.mpris.MediaPlayer2.Player.Pause"
	case "next":       method = "org.mpris.MediaPlayer2.Player.Next"
	case "prev", "previous": method = "org.mpris.MediaPlayer2.Player.Previous"
	case "stop":       method = "org.mpris.MediaPlayer2.Player.Stop"
	}
	if len(method) == 0 { return false }
	return spawn([]string{"gdbus", "call", "--session", "--dest", player, "--object-path", "/org/mpris/MediaPlayer2", "--method", method})
}

// Diagnostics/testing hook: resolves the media target the way run_media does.
media_probe :: proc(prefer: string) -> (string, bool) {
	player := pick_mpris_player(prefer)
	return player, len(player) > 0
}

run_media :: proc(mode, prefer: string) -> bool {
	c := detect_capabilities()
	if c.media == "playerctl" {
		return run_media_playerctl(mode)
	}

	player := pick_mpris_player(prefer)
	if len(player) > 0 {
		defer delete(player)
		if strings.contains(player, "org.mpris.MediaPlayer2.") {
			mpris_cache_store(player)
		}
		// Direct method call is the native path. If it fails, the CLI is only a
		// fallback, not the primary backend.
		if dbus.available() && mpris.active() && mpris.control_player(player, mode) {
			return true
		}
		if have_tool("gdbus") && run_media_gdbus(mode, player) {
			return true
		}
	}
	if have_tool("playerctl") {
		return run_media_playerctl(mode)
	}
	return false
}

execute :: proc(action: config.Action, env_list: []string = nil) -> bool {
	k := action.kind
	if k == "command" {
		return run_shell_env(action.command, env_list)
	} else if k == "open" {
		return run_open(action.target)
	} else if k == "hotkey" {
		return run_hotkey(action.hotkey)
	} else if k == "volume" {
		return run_volume(action.mode)
	} else if k == "media" {
		return run_media(action.mode, action.target)
	} else if k == "mute" {
		return run_mute(action.target)
	} else if k == "text" {
		return run_text(action.text)
	}
	return true
}
