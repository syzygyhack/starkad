// Opt-in uinput text injection for Wayland sessions.
//
// A single virtual keyboard is created on /dev/uinput. Unicode runes are
// resolved through the default XKB layout using a runtime-loaded
// libxkbcommon.so.0, so no development headers or link-time dependency are
// needed. Characters that the layout cannot produce are rejected instead of
// being sent as a guessed key. Dead-key composition is deliberately not
// attempted: a dead key has no Unicode value of its own, so the composed
// character is simply reported as unsupported.
#+build linux
package uinput

import "core:c"
import "core:fmt"
import "core:os"
import "core:mem"
import "core:strings"
import "core:time"
import "core:unicode/utf8"
import "core:sys/linux"
import "core:sys/posix"

// Linux input-event-codes used by this backend.
EV_SYN :: u16(0x00)
EV_KEY :: u16(0x01)
SYN_REPORT :: u16(0)
KEY_MAX :: u16(0x2ff)

KEY_BACKSPACE :: u16(14)
KEY_TAB :: u16(15)
KEY_ENTER :: u16(28)
KEY_LEFTSHIFT :: u16(42)
KEY_RIGHTALT :: u16(100)

// uinput ioctls. These are spelled out here instead of depending on
// <linux/uinput.h>; the values match _IO/_IOW on Linux.
UINPUT_MAX_NAME_SIZE :: 80

Input_Id :: struct {
	bustype: u16,
	vendor:  u16,
	product: u16,
	version: u16,
}

Uinput_Setup :: struct {
	id:             Input_Id,
	name:           [UINPUT_MAX_NAME_SIZE]u8,
	ff_effects_max: u32,
}

Input_Event :: struct {
	time:  linux.Time_Val,
	type:  u16,
	code:  u16,
	value: i32,
}

UI_DEV_CREATE :: u32((u32('U') << 8) | 1)
UI_DEV_DESTROY :: u32((u32('U') << 8) | 2)
UI_DEV_SETUP :: u32((1 << 30) | (u32('U') << 8) | 3 | (u32(size_of(Uinput_Setup)) << 16))
UI_SET_EVBIT :: u32((1 << 30) | (u32('U') << 8) | 100 | (4 << 16))
UI_SET_KEYBIT :: u32((1 << 30) | (u32('U') << 8) | 101 | (4 << 16))

// Opaque libxkbcommon handles.
XKB_Context :: distinct rawptr
XKB_Keymap :: distinct rawptr
Xkb_Rule_Names :: struct {
	rules:   cstring,
	model:   cstring,
	layout:  cstring,
	variant: cstring,
	options: cstring,
}

@(private)
xkb_context_new: proc "c" (flags: c.int) -> XKB_Context
@(private)
xkb_context_unref: proc "c" (ctx: XKB_Context)
@(private)
xkb_keymap_new_from_names: proc "c" (ctx: XKB_Context, names: rawptr, flags: c.int) -> XKB_Keymap
@(private)
xkb_keymap_unref: proc "c" (keymap: XKB_Keymap)
@(private)
xkb_keymap_min_keycode: proc "c" (keymap: XKB_Keymap) -> u32
@(private)
xkb_keymap_max_keycode: proc "c" (keymap: XKB_Keymap) -> u32
@(private)
xkb_keymap_num_layouts_for_key: proc "c" (keymap: XKB_Keymap, keycode: u32) -> u32
@(private)
xkb_keymap_num_levels_for_key: proc "c" (keymap: XKB_Keymap, keycode: u32, layout: u32) -> u32
@(private)
xkb_keymap_key_get_syms_by_level: proc "c" (keymap: XKB_Keymap, keycode: u32, layout: u32, level: u32, syms_out: ^^u32) -> c.int
@(private)
xkb_keysym_to_utf32: proc "c" (keysym: u32) -> u32
@(private)
xkb_keysym_from_name: proc "c" (name: cstring, flags: c.int) -> u32
@(private)
xkb_keymap_mod_get_index: proc "c" (keymap: XKB_Keymap, name: cstring) -> u32
@(private)
xkb_keymap_key_get_mods_for_level: proc "c" (keymap: XKB_Keymap, keycode: u32, layout: u32, level: u32, masks_out: ^u32, masks_size: c.size_t) -> c.size_t

@(private)
lib_handle: posix.Symbol_Table
@(private)
lib_loaded: bool
@(private)
lib_failed: bool
@(private)
load_error: string

@(private)
xkb_context: XKB_Context
@(private)
xkb_keymap: XKB_Keymap
@(private)
shift_mask: u32
@(private)
altgr_mask: u32
@(private)
lock_mask: u32
@(private)
supported_mask: u32

@(private)
device_fd: linux.Fd
@(private)
device_open: bool

// Key_Mapping is the Linux input keycode and modifier state needed to produce
// one rune in the selected layout.
Key_Mapping :: struct {
	keycode: u16,
	shift:   bool,
	altgr:   bool,
}

@(private)
set_error :: proc(message: string) {
	if len(load_error) > 0 {
		delete(load_error)
	}
	load_error = strings.clone(message)
}

@(private)
run_capture :: proc(command: []string) -> string {
	r, w, perr := os.pipe()
	if perr != nil { return "" }
	process, serr := os.process_start(os.Process_Desc{command = command, stdout = w})
	if serr != nil {
		_ = os.close(r)
		_ = os.close(w)
		return ""
	}
	_ = os.close(w)
	out: [dynamic]u8
	buf: [1024]u8
	for {
		n, _ := os.read(r, buf[:])
		if n <= 0 { break }
		append(&out, ..buf[:n])
	}
	_ = os.close(r)
	_, _ = os.process_wait(process)
	return strings.clone(string(out[:]))
}

Layout :: struct {
	layout:  string,
	variant: string,
}

@(private)
split_layout :: proc(value: string) -> Layout {
	trimmed := strings.trim_space(value)
	if plus := strings.index_byte(trimmed, '+'); plus >= 0 {
		return Layout{layout = strings.clone(trimmed[:plus]), variant = strings.clone(trimmed[plus + 1:])}
	}
	return Layout{layout = strings.clone(trimmed)}
}

@(private)
parse_kde_layout :: proc() -> Layout {
	config := os.get_env_alloc("XDG_CONFIG_HOME", context.allocator)
	defer delete(config)
	path := ""
	if len(config) > 0 {
		path = fmt.tprintf("%s/kxkbrc", config)
	} else if home := os.get_env_alloc("HOME", context.allocator); len(home) > 0 {
		path = fmt.tprintf("%s/.config/kxkbrc", home)
		delete(home)
	}
	if len(path) == 0 { return {} }
	data, err := os.read_entire_file_from_path(path, context.allocator)
	if err != nil { return {} }
	defer delete(data)
	layout := ""
	variant := ""
	in_layout := false
	use := false
	for line in strings.split_lines(string(data)) {
		t := strings.trim_space(line)
		if strings.has_prefix(t, "[") {
			in_layout = t == "[Layout]"
			continue
		}
		if !in_layout { continue }
		if strings.has_prefix(t, "Use=") {
			use = strings.trim_space(t[4:]) == "true"
		} else if strings.has_prefix(t, "LayoutList=") {
			list := strings.trim_space(t[11:])
			if comma := strings.index_byte(list, ','); comma >= 0 { list = list[:comma] }
			layout = list
		} else if strings.has_prefix(t, "VariantList=") {
			list := strings.trim_space(t[12:])
			if comma := strings.index_byte(list, ','); comma >= 0 { list = list[:comma] }
			variant = list
		}
	}
	if !use || len(layout) == 0 { return {} }
	result := split_layout(layout)
	if len(result.variant) == 0 && len(variant) > 0 { result.variant = strings.clone(variant) }
	return result
}

@(private)
parse_gsettings_layout :: proc() -> Layout {
	out := run_capture([]string{"timeout", "1", "gsettings", "get", "org.gnome.desktop.input-sources", "sources"})
	defer delete(out)
	idx := strings.index(out, "'xkb'")
	if idx < 0 { return {} }
	rest := out[idx + 5:]
	q1 := strings.index_byte(rest, '\'')
	if q1 < 0 { return {} }
	rest = rest[q1 + 1:]
	q2 := strings.index_byte(rest, '\'')
	if q2 <= 0 { return {} }
	return split_layout(rest[:q2])
}

@(private)
parse_localectl_layout :: proc() -> Layout {
	out := run_capture([]string{"timeout", "1", "localectl", "status"})
	defer delete(out)
	layout := ""
	variant := ""
	for line in strings.split_lines(out) {
		t := strings.trim_space(line)
		if strings.has_prefix(t, "X11 Layout:") {
			layout = strings.trim_space(t[11:])
		} else if strings.has_prefix(t, "X11 Variant:") {
			variant = strings.trim_space(t[12:])
		}
	}
	if len(layout) == 0 { return {} }
	result := split_layout(layout)
	if len(result.variant) == 0 && len(variant) > 0 { result.variant = strings.clone(variant) }
	return result
}

@(private)
parse_keyboard_layout :: proc() -> Layout {
	data, err := os.read_entire_file_from_path("/etc/default/keyboard", context.allocator)
	if err != nil { return {} }
	defer delete(data)
	layout := ""
	variant := ""
	for line in strings.split_lines(string(data)) {
		t := strings.trim_space(line)
		if strings.has_prefix(t, "XKBLAYOUT=") {
			layout = strings.trim(t[10:], "\"")
		} else if strings.has_prefix(t, "XKBVARIANT=") {
			variant = strings.trim(t[11:], "\"")
		}
	}
	if len(layout) == 0 { return {} }
	result := split_layout(layout)
	if len(result.variant) == 0 && len(variant) > 0 { result.variant = strings.clone(variant) }
	return result
}

@(private)
detect_layout :: proc() -> Layout {
	env := os.get_env_alloc("XKB_DEFAULT_LAYOUT", context.allocator)
	defer delete(env)
	if len(env) > 0 {
		result := split_layout(env)
		variant := os.get_env_alloc("XKB_DEFAULT_VARIANT", context.allocator)
		if len(variant) > 0 {
			if len(result.variant) > 0 { delete(result.variant) }
			result.variant = strings.clone(variant)
		}
		delete(variant)
		return result
	}
	desktop_alloc := os.get_env_alloc("XDG_CURRENT_DESKTOP", context.allocator)
	defer delete(desktop_alloc)
	desktop := strings.to_lower(desktop_alloc, context.temp_allocator)
	gnome := strings.contains(desktop, "gnome")
	kde := strings.contains(desktop, "kde")

	if kde {
		if result := parse_kde_layout(); len(result.layout) > 0 { return result }
		if result := parse_localectl_layout(); len(result.layout) > 0 { return result }
		if result := parse_keyboard_layout(); len(result.layout) > 0 { return result }
		if result := parse_gsettings_layout(); len(result.layout) > 0 { return result }
	} else if gnome {
		if result := parse_gsettings_layout(); len(result.layout) > 0 { return result }
		if result := parse_localectl_layout(); len(result.layout) > 0 { return result }
		if result := parse_keyboard_layout(); len(result.layout) > 0 { return result }
		if result := parse_kde_layout(); len(result.layout) > 0 { return result }
	} else {
		if result := parse_localectl_layout(); len(result.layout) > 0 { return result }
		if result := parse_keyboard_layout(); len(result.layout) > 0 { return result }
		if result := parse_gsettings_layout(); len(result.layout) > 0 { return result }
		if result := parse_kde_layout(); len(result.layout) > 0 { return result }
	}
	return {}
}


@(private)
caps_locked :: proc() -> bool {
	f, err := os.open("/sys/class/leds", {.Read})
	if err != nil { return false }
	defer os.close(f)
	infos, derr := os.read_directory(f, -1, context.allocator)
	if derr != nil { return false }
	for fi in infos {
		if !strings.contains(fi.name, "capslock") { continue }
		path := fmt.tprintf("/sys/class/leds/%s/brightness", fi.name)
		data, rerr := os.read_entire_file_from_path(path, context.allocator)
		if rerr != nil { continue }
		on := strings.trim_space(string(data)) == "1"
		delete(data)
		if on { return true }
	}
	return false
}

@(private)
opt_in :: proc() -> bool {
	value := os.get_env_alloc("STARKAD_UINPUT", context.allocator)
	defer delete(value)
	return value == "1"
}

// available reports whether the user opted in, /dev/uinput is writable and
// libxkbcommon can be loaded. It does not create the virtual device.
available :: proc() -> bool {
	if !opt_in() {
		set_error("uinput: disabled; set STARKAD_UINPUT=1 to opt in")
		return false
	}
	if !load_library() { return false }
	if !load_keymap() { return false }
	if device_open { return true }
	fd, err := linux.open("/dev/uinput", {.WRONLY, .NONBLOCK, .CLOEXEC})
	if err != .NONE {
		set_error("uinput: /dev/uinput is not writable")
		return false
	}
	_ = linux.close(fd)
	return true
}

// library_available reports only whether the runtime libxkbcommon symbols were
// found. It is useful for tests that need layout mapping without uinput.
library_available :: proc() -> bool {
	return load_library()
}

load_error_string :: proc() -> string {
	return load_error
}

clear_error :: proc() {
	if len(load_error) > 0 { delete(load_error); load_error = "" }
}

// device_ready reports whether the virtual keyboard is currently created.
device_ready :: proc() -> bool {
	return device_open
}

@(private)
load_library :: proc() -> bool {
	if lib_loaded { return true }
	if lib_failed { return false }

	handle := posix.dlopen("libxkbcommon.so.0", posix.RTLD_Flags{.NOW})
	if handle == nil {
		handle = posix.dlopen("libxkbcommon.so", posix.RTLD_Flags{.NOW})
	}
	if handle == nil {
		lib_failed = true
		set_error("libxkbcommon.so.0 not found")
		return false
	}

	xkb_context_new = cast(proc "c" (c.int) -> XKB_Context)posix.dlsym(handle, "xkb_context_new")
	xkb_context_unref = cast(proc "c" (XKB_Context))posix.dlsym(handle, "xkb_context_unref")
	xkb_keymap_new_from_names = cast(proc "c" (XKB_Context, rawptr, c.int) -> XKB_Keymap)posix.dlsym(handle, "xkb_keymap_new_from_names")
	xkb_keymap_unref = cast(proc "c" (XKB_Keymap))posix.dlsym(handle, "xkb_keymap_unref")
	xkb_keymap_min_keycode = cast(proc "c" (XKB_Keymap) -> u32)posix.dlsym(handle, "xkb_keymap_min_keycode")
	xkb_keymap_max_keycode = cast(proc "c" (XKB_Keymap) -> u32)posix.dlsym(handle, "xkb_keymap_max_keycode")
	xkb_keymap_num_layouts_for_key = cast(proc "c" (XKB_Keymap, u32) -> u32)posix.dlsym(handle, "xkb_keymap_num_layouts_for_key")
	xkb_keymap_num_levels_for_key = cast(proc "c" (XKB_Keymap, u32, u32) -> u32)posix.dlsym(handle, "xkb_keymap_num_levels_for_key")
	xkb_keymap_key_get_syms_by_level = cast(proc "c" (XKB_Keymap, u32, u32, u32, ^^u32) -> c.int)posix.dlsym(handle, "xkb_keymap_key_get_syms_by_level")
	xkb_keysym_to_utf32 = cast(proc "c" (u32) -> u32)posix.dlsym(handle, "xkb_keysym_to_utf32")
	xkb_keysym_from_name = cast(proc "c" (cstring, c.int) -> u32)posix.dlsym(handle, "xkb_keysym_from_name")
	xkb_keymap_mod_get_index = cast(proc "c" (XKB_Keymap, cstring) -> u32)posix.dlsym(handle, "xkb_keymap_mod_get_index")
	xkb_keymap_key_get_mods_for_level = cast(proc "c" (XKB_Keymap, u32, u32, u32, ^u32, c.size_t) -> c.size_t)posix.dlsym(handle, "xkb_keymap_key_get_mods_for_level")

	required := []rawptr{
		rawptr(xkb_context_new),
		rawptr(xkb_context_unref),
		rawptr(xkb_keymap_new_from_names),
		rawptr(xkb_keymap_unref),
		rawptr(xkb_keymap_min_keycode),
		rawptr(xkb_keymap_max_keycode),
		rawptr(xkb_keymap_num_layouts_for_key),
		rawptr(xkb_keymap_num_levels_for_key),
		rawptr(xkb_keymap_key_get_syms_by_level),
		rawptr(xkb_keysym_to_utf32),
		rawptr(xkb_keysym_from_name),
		rawptr(xkb_keymap_mod_get_index),
	}
	for symbol in required {
		if symbol == nil {
			_ = posix.dlclose(handle)
			lib_failed = true
			set_error("libxkbcommon: required symbol missing")
			return false
		}
	}

	lib_handle = handle
	lib_loaded = true
	return true
}

@(private)
load_keymap :: proc() -> bool {
	if xkb_keymap != nil { return true }
	if !load_library() { return false }

	if xkb_context == nil {
		xkb_context = xkb_context_new(0)
		if xkb_context == nil {
			set_error("libxkbcommon: context creation failed")
			return false
		}
	}

	// Never fall back to libxkbcommon's implicit US layout: resolve the
	// session layout first, and refuse rather than type with the wrong keymap.
	layout := detect_layout()
	defer { delete(layout.layout); delete(layout.variant) }
	if len(layout.layout) == 0 {
		set_error("uinput: cannot determine the keyboard layout")
		return false
	}
	clayout := strings.clone_to_cstring(layout.layout)
	clvariant := strings.clone_to_cstring(layout.variant)
	defer delete(clayout)
	defer delete(clvariant)
	names := Xkb_Rule_Names{layout = clayout, variant = clvariant}
	xkb_keymap = xkb_keymap_new_from_names(xkb_context, &names, 0)
	if xkb_keymap == nil {
		set_error("libxkbcommon: cannot compile the default keymap")
		return false
	}

	shift_mask = mod_mask("Shift")
	altgr_mask = mod_mask("Mod5")
	lock_mask = mod_mask("Lock")
	supported_mask = shift_mask | altgr_mask
	return true
}

@(private)
mod_mask :: proc(name: cstring) -> u32 {
	if xkb_keymap == nil || xkb_keymap_mod_get_index == nil { return 0 }
	index := xkb_keymap_mod_get_index(xkb_keymap, name)
	if index == 0xffff_ffff { return 0 }
	return u32(1) << index
}

// mods_for_level selects a modifier set that this backend can synthesize.
// Caps Lock is ignored because Shift already selects level 1 on alphabetic
// keys. If the running libxkbcommon is too old to expose mods-for-level, only
// levels 0 and 1 are trusted so a symbol is never typed with the wrong mods.
@(private)
mods_for_level :: proc(keycode: u32, level: u32) -> (shift: bool, altgr: bool, ok: bool) {
	if xkb_keymap_key_get_mods_for_level != nil {
		masks: [16]u32
		count := xkb_keymap_key_get_mods_for_level(xkb_keymap, keycode, 0, level, &masks[0], c.size_t(len(masks)))
		n := int(count)
		if n > len(masks) { n = len(masks) }
		for i in 0 ..< n {
			usable := masks[i] & ~lock_mask
			if usable & ~supported_mask != 0 { continue }
			return (usable & shift_mask) != 0, (usable & altgr_mask) != 0, true
		}
		if n > 0 { return false, false, false }
	}
	switch level {
	case 0: return false, false, true
	case 1: return true, false, true
	}
	return false, false, false
}

@(private)
special_keycode :: proc(r: rune) -> (u16, bool) {
	switch r {
	case '\b': return KEY_BACKSPACE, true
	case '\t': return KEY_TAB, true
	case '\n': return KEY_ENTER, true
	}
	return 0, false
}

// key_for_rune resolves one rune through the default XKB layout. It does not
// create or touch the uinput device. The bool is false for runes that the
// layout cannot produce, including characters reachable only through a dead
// key.
key_for_rune :: proc(r: rune) -> (Key_Mapping, bool) {
	if code, ok := special_keycode(r); ok {
		return Key_Mapping{keycode = code}, true
	}
	if !load_keymap() { return Key_Mapping{}, false }

	target := u32(r)
	if target == 0 { return Key_Mapping{}, false }

	min_keycode := xkb_keymap_min_keycode(xkb_keymap)
	max_keycode := xkb_keymap_max_keycode(xkb_keymap)
	for keycode in min_keycode ..= max_keycode {
		layouts := xkb_keymap_num_layouts_for_key(xkb_keymap, keycode)
		if layouts == 0 { continue }
		// Layout 0 is the default/current layout. For multi-layout sessions
		// this is the approximation described by the plan.
		levels := xkb_keymap_num_levels_for_key(xkb_keymap, keycode, 0)
		for level in 0 ..< levels {
			syms: ^u32
			count := xkb_keymap_key_get_syms_by_level(xkb_keymap, keycode, 0, level, &syms)
			if count <= 0 || syms == nil { continue }
			sym_array := ([^]u32)(syms)
			matched := false
			for i in 0 ..< int(count) {
				if xkb_keysym_to_utf32(sym_array[i]) == target {
					matched = true
					break
				}
			}
			if !matched { continue }

			shift, altgr, ok := mods_for_level(keycode, level)
			if !ok { continue }
			if keycode <= 8 { continue }
			linux_keycode := keycode - 8
			if linux_keycode > u32(KEY_MAX) { continue }
			return Key_Mapping{keycode = u16(linux_keycode), shift = shift, altgr = altgr}, true
		}
	}
	return Key_Mapping{}, false
}

@(private)
canonical_key_name :: proc(name: string) -> string {
	n := strings.to_lower(strings.trim_space(name))
	if n == "return" || n == "enter" { return "Return" }
	if n == "escape" || n == "esc" { return "Escape" }
	if n == "pageup" || n == "page_up" { return "Page_Up" }
	if n == "pagedown" || n == "page_down" { return "Page_Down" }
	if n == "backspace" { return "BackSpace" }
	if n == "delete" || n == "del" { return "Delete" }
	if n == "insert" { return "Insert" }
	if n == "space" { return "space" }
	if n == "tab" { return "Tab" }
	if n == "up" { return "Up" }
	if n == "down" { return "Down" }
	if n == "left" { return "Left" }
	if n == "right" { return "Right" }
	if n == "home" { return "Home" }
	if n == "end" { return "End" }
	if n == "printscreen" || n == "print" { return "Print" }
	if n == "capslock" { return "Caps_Lock" }
	if n == "numlock" { return "Num_Lock" }
	if n == "scrolllock" { return "Scroll_Lock" }
	if n == "audioplay" { return "XF86AudioPlay" }
	if n == "audionext" { return "XF86AudioNext" }
	if n == "audioprev" { return "XF86AudioPrev" }
	if n == "audiostop" { return "XF86AudioStop" }
	if n == "audiomute" { return "XF86AudioMute" }
	if n == "volumeup" { return "XF86AudioRaiseVolume" }
	if n == "volumedown" { return "XF86AudioLowerVolume" }
	if strings.has_prefix(n, "keypad ") {
		rest := strings.trim_space(n[7:])
		if rest == "+" { return "KP_Add" }
		if rest == "-" { return "KP_Subtract" }
		if rest == "*" { return "KP_Multiply" }
		if rest == "/" { return "KP_Divide" }
		if rest == "." { return "KP_Decimal" }
		if rest == "enter" { return "KP_Enter" }
		return fmt.tprintf("KP_%s", rest)
	}
	if len(n) >= 2 && n[0] == 'f' && n[1] >= '1' && n[1] <= '9' { return strings.to_upper(n) }
	return name
}

// key_for_name resolves a named keysym (F5, Tab, Return, ISO_Left_Tab, ...)
// to a Linux keycode in layout 0. Modifier selection is left to hotkey().
key_for_name :: proc(name: string) -> (Key_Mapping, bool) {
	if !load_keymap() { return Key_Mapping{}, false }
	canonical := canonical_key_name(name)
	cs := strings.clone_to_cstring(canonical)
	defer delete(cs)
	ks := xkb_keysym_from_name(cs, 1) // XKB_KEYSYM_CASE_INSENSITIVE
	if ks == 0 { return Key_Mapping{}, false }
	min_keycode := xkb_keymap_min_keycode(xkb_keymap)
	max_keycode := xkb_keymap_max_keycode(xkb_keymap)
	for keycode in min_keycode ..= max_keycode {
		layouts := xkb_keymap_num_layouts_for_key(xkb_keymap, keycode)
		if layouts == 0 { continue }
		levels := xkb_keymap_num_levels_for_key(xkb_keymap, keycode, 0)
		for level in 0 ..< levels {
			syms: ^u32
			count := xkb_keymap_key_get_syms_by_level(xkb_keymap, keycode, 0, level, &syms)
			if count <= 0 || syms == nil { continue }
			sym_array := ([^]u32)(syms)
			for i in 0 ..< int(count) {
				if sym_array[i] == ks {
					if keycode <= 8 { continue }
					linux_keycode := keycode - 8
					if linux_keycode > u32(KEY_MAX) { continue }
					shift, altgr, mods_ok := mods_for_level(keycode, level)
					if !mods_ok { continue }
					return Key_Mapping{keycode = u16(linux_keycode), shift = shift, altgr = altgr}, true
				}
			}
		}
	}
	return Key_Mapping{}, false
}

@(private)
modifier_keycode :: proc(name: string) -> u16 {
	n := strings.to_lower(strings.trim_space(name))
	if n == "ctrl" || n == "control" { return 29 }
	if n == "shift" { return 42 }
	if n == "alt" || n == "option" { return 56 }
	if n == "super" || n == "meta" || n == "win" || n == "cmd" { return 125 }
	return 0
}

// hotkey resolves a combo such as ctrl+shift+t and injects it through the
// virtual keyboard. It is the Wayland native-client path; X11 keeps XTest.
hotkey :: proc(combo: string) -> bool {
	if !opt_in() { return false }
	parts := strings.split(combo, "+")
	defer delete(parts)
	mods: [dynamic]u16
	defer delete(mods)
	key := ""
	for part in parts {
		name := strings.trim_space(part)
		if len(name) == 0 { continue }
		if kc := modifier_keycode(name); kc != 0 {
			if len(mods) < 16 && !contains_mod(mods[:], kc) { append(&mods, kc) }
		} else {
			key = name
		}
	}
	if len(key) == 0 { return false }

	mapping: Key_Mapping
	ok := false
	if len(key) == 1 {
		r, _ := utf8.decode_rune_in_string(key)
		// A shifting modifier in the combo is explicit; don't double it.
		if (r >= 'A' && r <= 'Z') {
			for m in mods { if m == 42 { r += 'a' - 'A' } }
		}
		mapping, ok = key_for_rune(r)
	} else {
		mapping, ok = key_for_name(key)
	}
	if !ok { return false }
	if !ensure_device() { return false }

	pressed: [16]u16
	pressed_n := 0
	for m in mods {
		if !emit_key(device_fd, m, 1) {
			for i := pressed_n - 1; i >= 0; i -= 1 { _ = emit_key(device_fd, pressed[i], 0) }
			shutdown()
			return false
		}
		pressed[pressed_n] = m
		pressed_n += 1
	}
	shift_added := false
	altgr_added := false
	if mapping.shift && !contains_mod(mods[:], 42) {
		if emit_key(device_fd, KEY_LEFTSHIFT, 1) { shift_added = true } else { ok = false }
	}
	if ok && mapping.altgr {
		if emit_key(device_fd, KEY_RIGHTALT, 1) { altgr_added = true } else { ok = false }
	}
	if ok {
		ok = emit_key(device_fd, mapping.keycode, 1) && emit_key(device_fd, mapping.keycode, 0)
	}
	if altgr_added { if !emit_key(device_fd, KEY_RIGHTALT, 0) { ok = false } }
	if shift_added { if !emit_key(device_fd, KEY_LEFTSHIFT, 0) { ok = false } }
	for i := pressed_n - 1; i >= 0; i -= 1 {
		if !emit_key(device_fd, pressed[i], 0) { ok = false }
	}
	if !emit_syn(device_fd) { ok = false }
	if !ok {
		// A failed release can leave the persistent device holding a modifier;
		// tear it down so the next use starts clean.
		shutdown()
	}
	return ok
}

@(private)
contains_mod :: proc(mods: []u16, keycode: u16) -> bool {
	for m in mods { if m == keycode { return true } }
	return false
}

@(private)
write_event :: proc(fd: linux.Fd, event: Input_Event) -> bool {
	local := event
	bytes := mem.byte_slice(rawptr(&local), size_of(Input_Event))
	for len(bytes) > 0 {
		n, err := linux.write(fd, bytes)
		if err == .EINTR { continue }
		if err != .NONE || n <= 0 { return false }
		bytes = bytes[n:]
	}
	return true
}

@(private)
emit_key :: proc(fd: linux.Fd, code: u16, value: i32) -> bool {
	return write_event(fd, Input_Event{type = EV_KEY, code = code, value = value})
}

@(private)
emit_syn :: proc(fd: linux.Fd) -> bool {
	return write_event(fd, Input_Event{type = EV_SYN, code = SYN_REPORT, value = 0})
}

@(private)
setup_device :: proc(fd: linux.Fd) -> bool {
	setup := Uinput_Setup{}
	setup.id = Input_Id{bustype = 0x03, vendor = 0x1d6b, product = 0x0001, version = 1}
	copy(setup.name[:], "starkad virtual keyboard")

	if linux.ioctl(fd, UI_SET_EVBIT, uintptr(EV_KEY)) != 0 { return false }
	for key in 1 ..= int(KEY_MAX) {
		if linux.ioctl(fd, UI_SET_KEYBIT, uintptr(key)) != 0 { return false }
	}
	if linux.ioctl(fd, UI_DEV_SETUP, uintptr(&setup)) != 0 { return false }
	if linux.ioctl(fd, UI_DEV_CREATE, 0) != 0 { return false }
	// Give udev/libinput a moment to open the new device before the first
	// events are emitted; otherwise early keystrokes are dropped.
	time.sleep(600 * time.Millisecond)
	return true
}

// ensure_device creates the one virtual keyboard if it is not already open.
// Creating a uinput device does not inject any keystrokes.
ensure_device :: proc() -> bool {
	if device_open { return true }
	if !load_library() { return false }

	fd, err := linux.open("/dev/uinput", {.WRONLY, .NONBLOCK, .CLOEXEC})
	if err != .NONE {
		set_error("uinput: cannot open /dev/uinput")
		return false
	}
	if !setup_device(fd) {
		_ = linux.close(fd)
		set_error("uinput: virtual keyboard setup failed")
		return false
	}
	device_fd = fd
	device_open = true
	return true
}

// type_text resolves the whole string before sending anything. If any rune is
// outside the layout, no partial text is typed and false is returned. The
// virtual keyboard is created on first use and kept until shutdown.
type_text :: proc(text: string) -> bool {
	if !opt_in() { return false }
	if caps_locked() {
		set_error("uinput: Caps Lock is on; refusing to guess shifted text")
		return false
	}
	if len(text) == 0 { return false }
	if !load_keymap() { return false }

	// Resolve the whole string before touching the device. Unsupported text
	// therefore creates no device and sends no partial key sequence.
	mappings: [dynamic]Key_Mapping
	defer delete(mappings)
	rest := text
	for len(rest) > 0 {
		r, size := utf8.decode_rune_in_string(rest)
		if size <= 0 { return false }
		rest = rest[size:]
		if r == '\r' { continue }
		mapping, ok := key_for_rune(r)
		if !ok { return false }
		append(&mappings, mapping)
	}
	if len(mappings) == 0 { return true }
	if !ensure_device() { return false }

	for mapping in mappings {
		shift_down := false
		altgr_down := false
		ok := true

		if mapping.shift {
			if emit_key(device_fd, KEY_LEFTSHIFT, 1) {
				shift_down = true
			} else {
				ok = false
			}
		}
		if ok && mapping.altgr {
			if emit_key(device_fd, KEY_RIGHTALT, 1) {
				altgr_down = true
			} else {
				ok = false
			}
		}
		if ok {
			if !emit_key(device_fd, mapping.keycode, 1) { ok = false }
			if ok && !emit_key(device_fd, mapping.keycode, 0) { ok = false }
		}

		// Release modifiers even when a key write failed, so a transient error
		// cannot leave Shift or AltGr held down.
		if altgr_down { if !emit_key(device_fd, KEY_RIGHTALT, 0) { ok = false } }
		if shift_down { if !emit_key(device_fd, KEY_LEFTSHIFT, 0) { ok = false } }
		if !emit_syn(device_fd) { ok = false }
		if !ok {
			shutdown()
			return false
		}
		// Let compositor/libinput consume each character; a single burst can
		// overflow the per-device event buffer for longer strings.
		time.sleep(2 * time.Millisecond)
	}
	return true
}

// shutdown destroys the virtual keyboard and releases the dlopen handle and
// XKB keymap. It is safe to call when nothing was initialized.
shutdown :: proc() {
	if device_open {
		_ = linux.ioctl(device_fd, UI_DEV_DESTROY, 0)
		_ = linux.close(device_fd)
		device_fd = 0
		device_open = false
	}
	if xkb_keymap != nil {
		xkb_keymap_unref(xkb_keymap)
		xkb_keymap = nil
	}
	if xkb_context != nil {
		xkb_context_unref(xkb_context)
		xkb_context = nil
	}
	shift_mask = 0
	altgr_mask = 0
	lock_mask = 0
	supported_mask = 0
	if lib_loaded && lib_handle != nil {
		_ = posix.dlclose(lib_handle)
		lib_handle = nil
		lib_loaded = false
		lib_failed = false
	}
	if len(load_error) > 0 {
		delete(load_error)
		load_error = ""
	}
}
