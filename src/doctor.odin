package main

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

Doctor_Context :: struct {
	config_ok:    bool,
	config_path:  string,
	plugin_dir:   string,
	plugin_count: int,
	device:       bool,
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

doctor_build :: proc(ctx: Doctor_Context, probe_device := true) -> Doctor_Report {
	report := Doctor_Report{}
	config_value := ctx.config_path
	if len(config_value) == 0 { config_value = config.config_path() }
	if ctx.config_ok {
		doctor_add(&report, "Configuration", "Readable", config_value, .Pass)
	} else if os.exists(config_value) {
		doctor_add(&report, "Configuration", "Could not read", "Starkad will keep the damaged file and use defaults. Run starkad --reset-config only after saving a copy.", .Fail)
	} else {
		doctor_add(&report, "Configuration", "Not created yet", "Starkad creates it on first launch.", .Warn)
	}

	deck_accessible := ctx.device
	if ctx.device {
		doctor_add(&report, "Stream Deck", "Connected", "", .Pass)
	} else {
		rep := device.device_access_report()
		deck_accessible = rep.accessible
		if rep.found && !rep.accessible {
			doctor_add(&report, "Stream Deck", "Present but not readable", fmt.tprintf("%s exists, but this user cannot open it. Install udev/70-starkad.rules and reload udev.", rep.path), .Fail)
		} else if rep.found {
			doctor_add(&report, "Stream Deck", "Detected, accessible", rep.path, .Pass)
		} else {
			doctor_add(&report, "Stream Deck", "Not detected", "Plug in a Stream Deck and check the USB cable before changing the configuration.", .Warn)
		}
	}

	if doctor_udev_installed() {
		doctor_add(&report, "udev rule", "Installed", "", .Pass)
	} else if deck_accessible {
		doctor_add(&report, "udev rule", "Not required", "The deck is already accessible (desktop ACL or user group). Install the packaged rule if access changes after replugging.", .Info)
	} else {
		doctor_add(&report, "udev rule", "Not installed", "Run: sudo cp udev/70-starkad.rules /etc/udev/rules.d/ && sudo udevadm control --reload-rules && sudo udevadm trigger", .Warn)
	}

	caps := actions.detect_capabilities()
	hotkey_ok := caps.hotkey != "none" && !(caps.session == "wayland" && caps.hotkey == "xtest")
	if hotkey_ok {
		doctor_add(&report, "Hotkeys", caps.hotkey, "", .Pass)
	} else if caps.hotkey == "none" {
		doctor_add(&report, "Hotkeys", "Unavailable", "No usable input backend. Install ydotool, wtype or xdotool, or opt in to /dev/uinput.", .Fail)
	} else {
		doctor_add(&report, "Hotkeys", fmt.tprintf("%s (XWayland only)", caps.hotkey), "Native Wayland apps will ignore XTest. Install ydotool or opt in with STARKAD_UINPUT=1.", .Warn)
	}
	text_ok := caps.text != "none"
	doctor_add(&report, "Text input", caps.text, text_ok ? "" : "Install wtype or xdotool; use the input backend shown in Settings.", text_ok ? .Pass : .Warn)

	focus := actions.focus_backend()
	if focus != "none" {
		doctor_add(&report, "App focus", focus, "", .Pass)
	} else {
		doctor_add(&report, "App focus", "Unavailable", "Per-app profiles need X11 or the GNOME/KDE focus bridge.", .Warn)
	}

	if tool_exists("node") {
		doctor_add(&report, "Elgato plugins", "Node.js available", "", .Pass)
	} else {
		doctor_add(&report, "Elgato plugins", "Node.js missing", "Install Node.js and npm to run Elgato SDK plugins; native Starkad plugins still work.", .Warn)
	}
	if ctx.plugin_count >= 0 {
		doctor_add(&report, "Plugin directory", fmt.tprintf("%d loaded", ctx.plugin_count), ctx.plugin_dir, .Pass)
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
	fmt.sbprintf(&b, "\n%d passed, %d warning(s), %d failed\n", report.passed, report.warned, report.failed)
	return strings.to_string(b)
}

app_doctor_open :: proc(app: ^App) {
	if len(app.doctor_report.checks) > 0 { doctor_destroy(&app.doctor_report) }
	app.doctor_return_settings = app.modal == .Settings
	app.doctor_report = doctor_build(Doctor_Context{
		config_ok = app.config_read_ok,
		config_path = config.config_path(),
		plugin_dir = app.plugin_dir,
		plugin_count = app.plugins != nil ? len(app.plugins.plugins) : 0,
		device = app.device_present,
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
