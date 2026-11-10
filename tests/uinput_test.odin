package main

import "core:fmt"
import "core:os"
import "starkad:actions"
import "starkad:uinput"

pass: int
fail: int

check :: proc(cond: bool, name: string) {
	if cond {
		fmt.println("  PASS", name)
		pass += 1
	} else {
		fmt.println("  FAIL", name)
		fail += 1
	}
}

check_key :: proc(r: rune, keycode: u16, shift: bool, altgr: bool, name: string) {
	mapping, ok := uinput.key_for_rune(r)
	good := ok && mapping.keycode == keycode && mapping.shift == shift && mapping.altgr == altgr
	check(good, name)
	if !good {
		fmt.println("    got ok=", ok, "keycode=", mapping.keycode, "shift=", mapping.shift, "altgr=", mapping.altgr)
	}
}

main :: proc() {
	fmt.println("== uinput mapping/device probe")

	// Make the layout deterministic for the keycode assertions. libxkbcommon
	// reads these before the keymap is compiled.
	_ = os.set_env("STARKAD_UINPUT", "1")
	_ = os.set_env("XKB_DEFAULT_LAYOUT", "us")
	_ = os.set_env("XKB_DEFAULT_VARIANT", "")
	_ = os.set_env("XKB_DEFAULT_OPTIONS", "")

	if !uinput.library_available() {
		fmt.println("SKIP: libxkbcommon.so.0 unavailable:", uinput.load_error_string())
	} else {
		check_key('a', 30, false, false, "lowercase a maps to KEY_A")
		check_key('A', 30, true, false, "uppercase A uses Shift")
		check_key('1', 2, false, false, "digit 1 maps to KEY_1")
		check_key('!', 2, true, false, "! uses Shift")
		check_key('@', 3, true, false, "@ uses Shift")
		check_key('z', 44, false, false, "z maps to KEY_Z")
		check_key(' ', 57, false, false, "space maps to KEY_SPACE")
		check_key('\n', 28, false, false, "newline maps to KEY_ENTER")
		check_key('\t', 15, false, false, "tab maps to KEY_TAB")

		if mapping, ok := uinput.key_for_name("F5"); ok {
			check(mapping.keycode == 63, "named F5 maps to KEY_F5")
		} else {
			check(false, "named F5 maps to KEY_F5")
		}
		if mapping, ok := uinput.key_for_name("return"); ok {
			check(mapping.keycode == 28, "recorded lowercase 'return' maps to KEY_ENTER")
		} else {
			check(false, "recorded lowercase 'return' maps to KEY_ENTER")
		}
		if mapping, ok := uinput.key_for_name("pageup"); ok {
			check(mapping.keycode == 104, "recorded 'pageup' maps to KEY_PAGEUP")
		} else {
			check(false, "recorded 'pageup' maps to KEY_PAGEUP")
		}
		if mapping, ok := uinput.key_for_name("Tab"); ok {
			check(mapping.keycode == 15, "named Tab maps to KEY_TAB")
		} else {
			check(false, "named Tab maps to KEY_TAB")
		}
		if mapping, ok := uinput.key_for_rune('€'); ok {
			check(mapping.keycode > 0 && !mapping.shift, "EuroSign resolves through the Unicode keysym")
		} else {
			check(false, "EuroSign resolves through the Unicode keysym")
		}
		if _, ok := uinput.key_for_rune('中'); ok {
			check(false, "rune outside the US layout is rejected")
		} else {
			check(true, "rune outside the US layout is rejected")
		}
	}

	// Capability selection: X11 must keep XTest; Wayland without CLI tools
	// reports uinput only when the device and library are usable.
	_ = os.set_env("PATH", "/nonexistent")
	_ = os.set_env("XDG_SESSION_TYPE", "x11")
	_ = os.set_env("DISPLAY", ":99")
	_ = os.set_env("WAYLAND_DISPLAY", "")
	actions.reset_capabilities()
	caps := actions.detect_capabilities()
	check(caps.text == "xtest", "X11 keeps XTest as the text backend")

	_ = os.set_env("XDG_SESSION_TYPE", "wayland")
	_ = os.set_env("DISPLAY", "")
	_ = os.set_env("WAYLAND_DISPLAY", "wayland-test")
	actions.reset_capabilities()
	caps = actions.detect_capabilities()
	if uinput.available() {
		check(caps.text == "uinput", "Wayland reports uinput when no CLI tool is present")
	} else {
		check(caps.text == "none", "Wayland reports none when uinput is unavailable")
		fmt.println("SKIP: /dev/uinput is not writable")
	}

	if uinput.available() {
		check(uinput.ensure_device(), "create one virtual keyboard device")
		check(uinput.device_ready(), "virtual keyboard remains open")
		// Creating the device does not send EV_KEY events, and an unsupported
		// string is rejected before any key event, so this probe never injects
		// text into the user's session.
		check(!uinput.type_text("中"), "unsupported text is rejected before typing")
		uinput.shutdown()
		check(!uinput.device_ready(), "shutdown destroys the virtual keyboard")
	} else {
		fmt.println("SKIP: device creation needs a writable /dev/uinput")
	}

	// Layout changes must be honored rather than silently using US.
	uinput.shutdown()
	_ = os.set_env("XKB_DEFAULT_LAYOUT", "de")
	if mapping, ok := uinput.key_for_rune('z'); ok {
		check(mapping.keycode == 21, "German layout maps z to the physical Y key")
	} else {
		check(false, "German layout maps z to the physical Y key")
	}
	_ = os.set_env("XKB_DEFAULT_LAYOUT", "us+intl")
	if _, ok := uinput.key_for_rune('a'); ok {
		check(true, "GNOME layout+variant notation is split")
	} else {
		check(false, "GNOME layout+variant notation is split")
	}
	_ = os.set_env("XKB_DEFAULT_LAYOUT", "us")

	fmt.println("uinput probe:", pass, "passed,", fail, "failed")
	if fail > 0 {
		os.exit(1)
	}
}
