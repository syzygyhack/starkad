package config

import "core:fmt"
import "core:os"
import "core:strings"

@(private)
have_tool :: proc(name: string) -> bool {
	path := os.get_env_alloc("PATH", context.allocator)
	defer delete(path)
	for dir in strings.split(path, ":") {
		if len(dir) == 0 { continue }
		if os.exists(fmt.tprintf("%s/%s", dir, name)) { return true }
	}
	return false
}

// First-run defaults adapt to the host instead of assuming a GNOME desktop.
@(private)
detect_terminal :: proc() -> string {
	names := []string{"x-terminal-emulator", "gnome-terminal", "konsole", "alacritty", "kitty", "foot", "xterm"}
	for name in names {
		if have_tool(name) { return name }
	}
	return "xterm"
}

@(private)
detect_calculator :: proc() -> string {
	names := []string{"gnome-calculator", "kcalc", "qalculate-gtk", "xcalc"}
	for name in names {
		if have_tool(name) { return name }
	}
	return "gnome-calculator"
}

@(private)
mk :: proc(index: int, label, icon, bg, style: string, action: Action) -> Key {
	return Key {
		index = index,
		label = label,
		icon = icon,
		bg = bg,
		fg = "#FFFFFF",
		style = style,
		action = action,
	}
}

default_config :: proc() -> Config {
	main_keys := make([]Key, 15)
	main_keys[0] = mk(0, "Terminal", "terminal", "indigo", "icon_label", action_command(detect_terminal()))
	main_keys[1] = mk(1, "Browser", "globe", "ocean", "icon_label", action_open("https://github.com"))
	main_keys[2] = mk(2, "Files", "folder", "amber", "icon_label", action_open("~"))
	main_keys[3] = mk(3, "Calc", "calculator", "violet", "icon_label", action_command(detect_calculator()))
	main_keys[4] = mk(4, "Lock", "lock", "rose", "icon_label", action_command(COMMAND_LOCK))
	main_keys[5] = mk(5, "Vol -", "volume_down", "slate", "icon_label", action_volume("down"))
	main_keys[6] = mk(6, "Mute", "mute", "graphite", "icon_label", action_volume("mute"))
	main_keys[7] = mk(7, "Vol +", "volume", "slate", "icon_label", action_volume("up"))
	main_keys[8] = mk(8, "Prev", "prev", "midnight", "icon_label", action_media("prev"))
	main_keys[9] = mk(9, "Play", "play", "emerald", "icon_label", action_media("play_pause"))
	main_keys[10] = mk(10, "Next", "next", "midnight", "icon_label", action_media("next"))
	main_keys[11] = mk(11, "Clock", "clock", "cyan", "title", action_plugin("com.starkad.clock", "clock"))
	main_keys[12] = mk(12, "CPU", "cpu", "sunset", "value", action_plugin("com.starkad.sysmon", "cpu"))
	main_keys[13] = mk(13, "Media", "music", "plum", "icon_label", action_page("media"))
	main_keys[14] = mk(14, "Back", "back", "violet", "icon_label", action_back())

	media_keys := make([]Key, 15)
	media_keys[0] = mk(0, "Play", "play", "emerald", "icon_label", action_media("play_pause"))
	media_keys[1] = mk(1, "Next", "next", "midnight", "icon_label", action_media("next"))
	media_keys[2] = mk(2, "Prev", "prev", "midnight", "icon_label", action_media("prev"))
	media_keys[3] = mk(3, "Stop", "stop", "graphite", "icon_label", action_media("stop"))
	media_keys[4] = mk(4, "Vol +", "volume", "slate", "icon_label", action_volume("up"))
	media_keys[5] = mk(5, "Vol -", "volume_down", "slate", "icon_label", action_volume("down"))
	media_keys[6] = mk(6, "Mute", "mute", "graphite", "icon_label", action_volume("mute"))
	media_keys[7] = mk(7, "Back", "back", "indigo", "icon_label", action_page("main"))
	for i in 8 ..< 15 {
		media_keys[i] = empty_key(i)
	}

	pages := make([]Page, 2)
	pages[0] = Page{id = "main", name = "Main", keys = main_keys}
	pages[1] = Page{id = "media", name = "Media", keys = media_keys}

	profiles := make([]Profile, 1)
	profiles[0] = Profile{id = "default", name = "Default", pages = pages}

	return Config {
		version = 1,
		brightness = 75,
		active_profile = "default",
		profiles = profiles,
		settings = Settings{accent = "#7C5CFF", plugin_dir = "", device_name = "", screensaver_mode = "clock", screensaver_fit = "cover", screensaver_align = "content", screensaver_interval = 30, screensaver_brightness = 30, screensaver_clock = true},
	}
}

find_profile :: proc(cfg: ^Config, id: string) -> ^Profile {
	for &p in cfg.profiles {
		if p.id == id {
			return &p
		}
	}
	return nil
}

find_page :: proc(profile: ^Profile, id: string) -> ^Page {
	for &p in profile.pages {
		if p.id == id {
			return &p
		}
	}
	return nil
}

find_key :: proc(page: ^Page, index: int) -> ^Key {
	for &k in page.keys {
		if k.index == index {
			return &k
		}
	}
	return nil
}

ensure_page_keys :: proc(page: ^Page, count: int) {
	target := count
	if len(page.keys) > target {
		target = len(page.keys)
	}
	for k in page.keys {
		if k.index >= 0 && k.index < 32 && k.index >= target { target = k.index + 1 }
	}
	have := make([]bool, target)
	defer delete(have)
	for k in page.keys {
		if k.index >= 0 && k.index < target {
			have[k.index] = true
		}
	}
	need := false
	for i in 0 ..< target {
		if !have[i] {
			need = true
			break
		}
	}
	if !need && len(page.keys) == target {
		return
	}
	owned_old := false
	for &k in page.keys { if key_is_owned(&k) { owned_old = true; break } }
	keys := make([]Key, target)
	for i in 0 ..< target {
		keys[i] = clone_key(empty_key(i))
	}
	for k in page.keys {
		if k.index >= 0 && k.index < target {
			keys[k.index] = k
		}
	}
	page.keys = keys
}
