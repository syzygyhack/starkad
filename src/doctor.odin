package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "starkad:actions"
import "starkad:config"
import "starkad:device"
import "vendor:sdl2"

// Doctor is deliberately a report, not a repair tool. It answers the first
// support question ("why is this not working?") without changing the user's
// configuration or requiring them to read a log first.
Doctor_Status :: enum u8 {
	Pass,
	Warn,
	Fail,
	Info,
}

Doctor_Check :: struct {
	label: string,
	value: string,
	hint:  string,
	status: Doctor_Status,
}

Doctor_Report :: struct {
	checks: [dynamic]Doctor_Check,
	passed: int,
	warned: int,
	failed: int,
	informed: int,
}

Doctor_Config_State :: enum {
	Missing,
	Unreadable,
	Invalid,
	Ok,
}

Doctor_Context :: struct {
	config_ok:      bool,
	config_missing: bool,
	config_error:   string,
	config_path:    string,
	plugin_dir:     string,
	plugin_count:   int,
	device:         bool,
	diagnostic:     bool,
}

// Read-only config check. Never saves a default, never backs up, never repairs.
// --doctor may be run many times by a user trying to diagnose a failure.
doctor_probe_config :: proc(path: string) -> (state: Doctor_Config_State, err: string, cfg: config.Config) {
	if !os.exists(path) { return .Missing, "", {} }
	data, read_err := os.read_entire_file_from_path(path, context.allocator)
	if read_err != nil { return .Unreadable, fmt.tprintf("could not read: %v", read_err), {} }
	defer delete(data)
	jerr := json.unmarshal(data, &cfg)
	if jerr != nil { return .Invalid, fmt.tprintf("invalid JSON: %v", jerr), {} }
	if cfg.version != 1 || len(cfg.profiles) == 0 {
		return .Invalid, "unsupported or incomplete schema", {}
	}
	return .Ok, "", cfg
}

@(private)
doctor_add :: proc(
	report: ^Doctor_Report,
	label, value, hint: string,
	status: Doctor_Status,
) {
	append(&report.checks, Doctor_Check{
		label = strings.clone(label),
		value = strings.clone(value),
		hint = strings.clone(hint),
		status = status,
	})
	switch status {
	case .Pass: report.passed += 1
	case .Warn: report.warned += 1
	case .Fail: report.failed += 1
	case .Info: report.informed += 1
	}
}

doctor_destroy :: proc(report: ^Doctor_Report) {
	for &check in report.checks {
		delete(check.label)
		delete(check.value)
		delete(check.hint)
	}
	delete(report.checks)
	report^ = {}
}

doctor_status_name :: proc(status: Doctor_Status) -> string {
	switch status {
	case .Pass: return "PASS"
	case .Warn: return "WARN"
	case .Fail: return "FAIL"
	case .Info: return "INFO"
	}
	return "INFO"
}

doctor_udev_installed :: proc() -> bool {
	paths := [3]string{
		"/etc/udev/rules.d/70-starkad.rules",
		"/usr/lib/udev/rules.d/70-starkad.rules",
		"/run/udev/rules.d/70-starkad.rules",
	}
	for path in paths {
		if os.exists(path) { return true }
	}
	return false
}

doctor_find_node :: proc() -> string {
	explicit := os.get_env_alloc("STARKAD_NODE", context.temp_allocator)
	if len(explicit) > 0 && os.exists(explicit) { return explicit }
	if tool_exists("node") { return "node (PATH)" }
	home := os.get_env_alloc("HOME", context.temp_allocator)
	candidates := []string{
		fmt.tprintf("%s/.volta/bin/node", home),
		fmt.tprintf("%s/.local/bin/node", home),
		fmt.tprintf("%s/.nvm/current/bin/node", home),
		"/usr/local/bin/node",
		"/usr/bin/node",
	}
	for candidate in candidates {
		if os.exists(candidate) { return candidate }
	}
	roots := []struct{path, suffix: string}{
		{fmt.tprintf("%s/.nvm/versions/node", home), "/bin/node"},
		{fmt.tprintf("%s/.local/share/fnm/node-versions", home), "/installation/bin/node"},
	}
	for root in roots {
		f, err := os.open(root.path, {.Read})
		if err != nil { continue }
		infos, derr := os.read_directory(f, -1, context.temp_allocator)
		_ = os.close(f)
		if derr != nil { continue }
		for info in infos {
			candidate := fmt.tprintf("%s/%s%s", root.path, info.name, root.suffix)
			if os.exists(candidate) { return candidate }
		}
	}
	return ""
}

doctor_build :: proc(ctx: Doctor_Context, probe_device := true) -> Doctor_Report {
	report := Doctor_Report{}
	if ctx.diagnostic {
		doctor_add(&report, "Configuration", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "Stream Deck", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "udev rule", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "Hotkeys", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "Text input", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "App focus", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "Elgato plugins", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "Plugin directory", "Diagnostic fixture", "", .Info)
		doctor_add(&report, "Optional tools", "Diagnostic fixture", "", .Info)
		return report
	}
	config_value := ctx.config_path
	if len(config_value) == 0 { config_value = config.config_path() }
	if ctx.config_ok {
		doctor_add(&report, "Configuration", "Readable", config_value, .Pass)
	} else if ctx.config_missing {
		doctor_add(&report, "Configuration", "Not created yet", "Starkad creates it on first launch; this check does not write anything.", .Info)
	} else {
		hint := ctx.config_error
		if len(hint) == 0 { hint = "The file exists but is not a valid Starkad config." }
		hint = fmt.tprintf("%s · %s", config_value, hint)
		doctor_add(&report, "Configuration", "Could not read", hint, .Fail)
	}

	deck_found := ctx.device
	deck_accessible := ctx.device
	deck_blocked := false
	if ctx.device {
		doctor_add(&report, "Stream Deck", "Connected", "", .Pass)
	} else if !probe_device {
		doctor_add(&report, "Stream Deck", "Skipped", "Hardware probe disabled for this run.", .Info)
	} else {
		rep := device.device_access_report()
		deck_found = rep.found
		deck_accessible = rep.accessible
		deck_blocked = rep.found && !rep.accessible
		if deck_blocked {
			doctor_add(&report, "Stream Deck", "Present but not readable", fmt.tprintf("%s exists, but this user cannot open it. Reload udev, replug, and verify the session/group.", rep.path), .Fail)
		} else if rep.found {
			doctor_add(&report, "Stream Deck", "Detected, accessible", rep.path, .Pass)
		} else {
			doctor_add(&report, "Stream Deck", "Not detected", "Plug in a Stream Deck and check the USB cable before changing the configuration.", .Warn)
		}
	}

	udev_installed := doctor_udev_installed()
	if udev_installed && deck_blocked {
		doctor_add(&report, "udev rule", "Installed but not applied", "Run: sudo udevadm control --reload-rules && sudo udevadm trigger; then replug the deck and verify the session/group.", .Warn)
	} else if udev_installed {
		doctor_add(&report, "udev rule", "Installed", "", .Pass)
	} else if deck_accessible {
		doctor_add(&report, "udev rule", "Not required", "The deck is already accessible (desktop ACL or user group). Install the packaged rule if access changes after replugging.", .Info)
	} else if deck_found {
		doctor_add(&report, "udev rule", "Not installed", "Run: sudo cp udev/70-starkad.rules /etc/udev/rules.d/ && sudo udevadm control --reload-rules && sudo udevadm trigger", .Fail)
	} else {
		doctor_add(&report, "udev rule", "Not installed", "The packaged rule is not installed; it is needed when the deck is present but unreadable.", .Warn)
	}

	caps := actions.detect_capabilities()
	xwayland_only := actions.backend_xwayland_only(caps.hotkey)
	if caps.hotkey != "none" && !xwayland_only {
		doctor_add(&report, "Hotkeys", caps.hotkey, "", .Pass)
	} else if caps.hotkey == "none" {
		doctor_add(&report, "Hotkeys", "Unavailable", "No usable input backend. Install ydotool or xdotool, or opt in to /dev/uinput.", .Fail)
	} else {
		doctor_add(&report, "Hotkeys", fmt.tprintf("%s (XWayland only)", caps.hotkey), "Native Wayland apps will ignore XTest/xdotool. Install ydotool or opt in with STARKAD_UINPUT=1.", .Warn)
	}
	text_xwayland := actions.backend_xwayland_only(caps.text)
	text_ok := caps.text != "none" && !text_xwayland
	text_hint := "Install ydotool for native Wayland text, or xdotool for XWayland only; use the backend shown in Settings."
	if caps.desktop != "" && (strings.contains(strings.to_lower(caps.desktop), "gnome") || strings.contains(strings.to_lower(caps.desktop), "kde")) {
		text_hint = "GNOME/KDE Wayland needs ydotool or the opt-in uinput fallback; wtype is not available there."
	}
	doctor_add(&report, "Text input", text_xwayland ? fmt.tprintf("%s (XWayland only)", caps.text) : caps.text, text_ok ? "" : text_hint, text_ok ? .Pass : .Warn)

	focus := actions.focus_backend()
	if focus != "none" {
		doctor_add(&report, "App focus", focus, "", .Pass)
	} else {
		doctor_add(&report, "App focus", "Unavailable", "Per-app profiles need X11 or the GNOME/KDE focus bridge.", .Warn)
	}

	node_path := doctor_find_node()
	if len(node_path) > 0 {
		doctor_add(&report, "Elgato plugins", "Node.js available", node_path, .Pass)
	} else {
		doctor_add(&report, "Elgato plugins", "Node.js missing", "Install Node.js or set STARKAD_NODE to run Elgato SDK plugins; native Starkad plugins still work.", .Warn)
	}
	if ctx.plugin_count > 0 {
		doctor_add(&report, "Plugin directory", fmt.tprintf("%d loaded", ctx.plugin_count), ctx.plugin_dir, .Pass)
	} else if ctx.plugin_count == 0 {
		doctor_add(&report, "Plugin directory", "No plugins loaded", ctx.plugin_dir, .Warn)
	} else if len(ctx.plugin_dir) > 0 && os.exists(ctx.plugin_dir) {
		doctor_add(&report, "Plugin directory", "Present", ctx.plugin_dir, .Info)
	} else {
		doctor_add(&report, "Plugin directory", "Not created yet", "Created with the default plugins on first launch.", .Info)
	}

	optional: [dynamic]string
	defer delete(optional)
	if tool_exists("ffmpeg") { append(&optional, "ffmpeg") }
	if tool_exists("zenity") || tool_exists("kdialog") { append(&optional, "file picker") }
	if actions.detect_capabilities().volume != "none" { append(&optional, "audio") }
	if actions.detect_capabilities().media != "none" { append(&optional, "media") }
	value := "none found"
	joined: string
	if len(optional) > 0 {
		joined = strings.join(optional[:], ", ")
		value = joined
	}
	doctor_add(&report, "Optional tools", value, "ffmpeg enables Video screensavers; zenity/kdialog enable Browse buttons.", len(optional) > 0 ? .Pass : .Info)
	if len(joined) > 0 { delete(joined) }
	return report
}

doctor_report_text :: proc(report: ^Doctor_Report) -> string {
	b := strings.builder_make()
	strings.write_string(&b, "Starkad setup check\n")
	for check in report.checks {
		fmt.sbprintf(&b, "%-10s %-18s %s\n", doctor_status_name(check.status), check.label, check.value)
		if len(check.hint) > 0 { fmt.sbprintf(&b, "           %s\n", check.hint) }
	}
	fmt.sbprintf(&b, "\n%d passed, %d warning(s), %d failed, %d info\n", report.passed, report.warned, report.failed, report.informed)
	return strings.to_string(b)
}

app_doctor_open :: proc(app: ^App) {
	if len(app.doctor_report.checks) > 0 { doctor_destroy(&app.doctor_report) }
	app.doctor_return_settings = app.modal == .Settings
	app.doctor_scroll = 0
	config_path := config.config_path()
	app.doctor_report = doctor_build(Doctor_Context{
		config_ok = app.config_read_ok,
		config_missing = !os.exists(config_path),
		config_error = "The configuration could not be loaded; see the log for the parser error.",
		config_path = config_path,
		plugin_dir = app.plugin_dir,
		plugin_count = app.plugins != nil ? len(app.plugins.plugins) : -1,
		device = app.device_present,
		diagnostic = app.diagnostic,
	}, true)
	app.modal = .Doctor
	app.focus = .None
	sdl2.StopTextInput()
}

app_doctor_close :: proc(app: ^App) {
	doctor_destroy(&app.doctor_report)
	app.modal = app.doctor_return_settings ? .Settings : .None
	app.doctor_return_settings = false
	app.focus = .None
	sdl2.StopTextInput()
}
