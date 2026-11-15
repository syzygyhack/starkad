package config

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

config_dir :: proc() -> string {
	xdg := os.get_env_alloc("XDG_CONFIG_HOME", context.allocator)
	if len(xdg) > 0 {
		return fmt.tprintf("%s/starkad", xdg)
	}
	home := os.get_env_alloc("HOME", context.allocator)
	return fmt.tprintf("%s/.config/starkad", home)
}

config_path :: proc() -> string {
	return fmt.tprintf("%s/config.json", config_dir())
}

backup_path :: proc() -> string {
	return fmt.tprintf("%s/config.json.bak", config_dir())
}

manual_backup_path :: proc() -> string {
	return fmt.tprintf("%s/config.json.manual.%d", config_dir(), time.time_to_unix_nano(time.now()))
}

resolve_write_path :: proc(path: string, allow_missing: bool = false) -> (string, bool) {
	current := path
	base := path[:max(0, strings.last_index(path, "/"))]
	for _ in 0 ..< 8 {
		info, err := os.lstat(current, context.temp_allocator)
		if err != nil {
			if allow_missing && current == path && !os.exists(path) { return current, true }
			return "", false
		}
		if info.type != .Symlink { return current, true }
		target, rerr := os.read_link(current, context.temp_allocator)
		if rerr != nil || len(target) == 0 { return "", false }
		if strings.has_prefix(target, "/") {
			current = target
		} else {
			current = fmt.tprintf("%s/%s", strings.trim_suffix(base, "/"), target)
		}
		base = current[:max(0, strings.last_index(current, "/"))]
	}
	return "", false
}

backup_file :: proc(src, target: string) -> bool {
	if target == src || !os.exists(src) { return false }
	if si, serr := os.stat(src, context.temp_allocator); serr == nil {
		if ti, terr := os.stat(target, context.temp_allocator); terr == nil && ti.inode == si.inode && ti.device == si.device {
			return false
		}
	}
	tmp := fmt.tprintf("%s.tmp.%d.%d", target, os.get_pid(), time.time_to_unix_nano(time.now()))
	if err := os.copy_file(tmp, src); err != nil { return false }
	_ = os.change_mode(tmp, os.perm_number(0o600))
	bf, berr := os.open(tmp, {.Read})
	if berr != nil { _ = os.remove(tmp); return false }
	if os.sync(bf) != nil { _ = os.close(bf); _ = os.remove(tmp); return false }
	if os.close(bf) != nil { _ = os.remove(tmp); return false }
	if os.rename(tmp, target) != nil { _ = os.remove(tmp); return false }
	dir := target[:max(0, strings.last_index(target, "/"))]
	if len(dir) == 0 { dir = "." }
	df, derr := os.open(dir, {.Read})
	if derr != nil { return false }
	if os.sync(df) != nil { _ = os.close(df); return false }
	if os.close(df) != nil { return false }
	return true
}

backup_config :: proc(dest: string = "") -> bool {
	target := len(dest) > 0 ? dest : backup_path()
	return backup_file(config_path(), target)
}

CONFIG_MAX_BYTES :: 8 * 1024 * 1024

config_nesting_ok :: proc(data: []u8, max_depth := 128) -> bool {
	depth := 0
	in_string := false
	escaped := false
	for c in data {
		if in_string {
			if escaped { escaped = false } else if c == '\\' { escaped = true } else if c == '"' { in_string = false }
			continue
		}
		if c == '"' { in_string = true; continue }
		if c == '{' || c == '[' {
			depth += 1
			if depth > max_depth { return false }
		} else if c == '}' || c == ']' {
			depth -= 1
			if depth < 0 { return false }
		}
	}
	return depth == 0
}

config_file_bounded :: proc(path: string) -> bool {
	info, err := os.stat(path, context.temp_allocator)
	return err == nil && info.type == .Regular && info.size <= CONFIG_MAX_BYTES
}

// config_serialized_ok reports whether the live configuration can be saved
// under the same size and nesting limits used by save_config.
config_serialized_ok :: proc(cfg: Config) -> bool {
	data, err := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
	if err != nil { return false }
	defer delete(data)
	return len(data) <= CONFIG_MAX_BYTES && config_nesting_ok(data, 128)
}

// restore_config validates a backup before replacing the live file. The caller
// must restart Starkad: the in-memory Config is not mutated underneath the UI.
restore_schema_ok :: proc(cfg: ^Config) -> bool {
	if len(cfg.profiles) == 0 { return false }
	profiles := make(map[string]bool)
	defer delete(profiles)
	for profile in cfg.profiles {
		if len(profile.id) == 0 || len(profile.pages) == 0 || profile.id in profiles { return false }
		profiles[profile.id] = true
		pages := make(map[string]bool)
		defer delete(pages)
		for page in profile.pages {
			if len(page.id) == 0 || page.id in pages { return false }
			pages[page.id] = true
			if len(page.keys) > 32 { return false }
			keys := make(map[int]bool)
			defer delete(keys)
			for key in page.keys {
				if key.index < 0 || key.index >= 32 || key.index in keys { return false }
				keys[key.index] = true
				if len(key.steps) > 16 { return false }
			}
		}
	}
	return true
}

restore_config :: proc(src: string) -> bool {
	if len(src) == 0 || !os.exists(src) || !config_file_bounded(src) { return false }
	data, err := os.read_entire_file_from_path(src, context.allocator)
	if err != nil { return false }
	defer delete(data)
	if !config_nesting_ok(data) { return false }
	cfg: Config
	if json.unmarshal(data, &cfg) != nil || !restore_schema_ok(&cfg) { return false }
	if cfg.version == 0 {
		cfg.version = 1
		normalize_config(&cfg)
		migrated, merr := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
		if merr != nil { return false }
		delete(data)
		data = migrated
	} else if cfg.version != 1 {
		return false
	}
	if derr := os.make_directory_all(config_dir()); derr != nil && derr != .Exist { return false }
	dst := config_path()
	write_dst, dst_ok := resolve_write_path(dst, true)
	if !dst_ok { return false }
	if os.exists(dst) {
		if !backup_config(fmt.tprintf("%s.pre-restore.%d", backup_path(), time.time_to_unix_nano(time.now()))) { return false }
	}
	tmp := fmt.tprintf("%s.restore.%d.%d", write_dst, os.get_pid(), time.time_to_unix_nano(time.now()))
	f, oerr := os.open(tmp, {.Write, .Create, .Excl}, os.perm_number(0o600))
	if oerr != nil { return false }
	written, werr := os.write(f, data)
	if werr != nil || written != len(data) { _ = os.close(f); _ = os.remove(tmp); return false }
	if os.sync(f) != nil { _ = os.close(f); _ = os.remove(tmp); return false }
	if os.close(f) != nil { _ = os.remove(tmp); return false }
	_ = os.change_mode(tmp, os.perm_number(0o600))
	if os.rename(tmp, write_dst) != nil { _ = os.remove(tmp); return false }
	dir := write_dst[:max(0, strings.last_index(write_dst, "/"))]
	if len(dir) == 0 { dir = "." }
	df, derr := os.open(dir, {.Read})
	if derr != nil { return false }
	if os.sync(df) != nil { _ = os.close(df); return false }
	if os.close(df) != nil { return false }
	return true
}

@(private)
valid_var_name :: proc(name: string) -> bool {
	if len(name) == 0 { return false }
	for c in name {
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' { continue }
		return false
	}
	return true
}

normalize_config :: proc(cfg: ^Config) {
	if len(cfg.profiles) == 0 {
		cfg^ = default_config()
		return
	}
	if cfg.brightness < 0 {
		cfg.brightness = 75
	}
	cfg.brightness = clamp(cfg.brightness, 0, 100)
	found_active := false
	for &trigger in cfg.triggers {
		if trigger.key_index < 0 { trigger.key_index = 0 }
		if trigger.key_index > 31 { trigger.key_index = 31 }
		if trigger.event == "key_hold" {
			if trigger.interval_ms < 250 { trigger.interval_ms = 600 }
			trigger.interval_ms = clamp(trigger.interval_ms, 250, 10000)
			trigger.repeat_ms = trigger.repeat_ms <= 0 ? 0 : clamp(trigger.repeat_ms, 100, 60000)
		} else if trigger.event == "interval" {
			if trigger.interval_ms <= 0 { trigger.interval_ms = 60000 }
			trigger.interval_ms = clamp(trigger.interval_ms, 1000, 86400000)
		}
	}
	for &profile in cfg.profiles {
		if len(profile.pages) == 0 {
			pages := make([]Page, 1)
			keys := make([]Key, 15)
			for i in 0 ..< 15 {
				keys[i] = clone_key(empty_key(i))
			}
			pages[0] = Page{id = strings.clone("main"), name = strings.clone("Main"), keys = keys}
			profile.pages = pages
		}
		for &page in profile.pages {
			ensure_page_keys(&page, 15)
			for &key in page.keys {
				if len(key.bg) == 0 {
					key.bg = "slate"
				}
				if len(key.fg) == 0 {
					key.fg = "#FFFFFF"
				}
				key.style = normalize_style(key.style)
				if len(key.action.kind) == 0 {
					key.action.kind = "none"
				}
				if len(key.steps) > 16 {
					key.steps = key.steps[:16]
				}
				for &st in key.steps {
					if len(strings.trim_space(st.style)) > 0 { st.style = normalize_style(st.style) }
					if len(st.action.kind) == 0 { st.action.kind = "none" }
				}
			}
		}
		if profile.id == cfg.active_profile {
			found_active = true
		}
	}
	if !found_active {
		cfg.active_profile = cfg.profiles[0].id
	}
	if len(cfg.settings.accent) == 0 {
		cfg.settings.accent = "#7C5CFF"
	}
	if cfg.settings.last_key_count <= 0 {
		cfg.settings.last_key_count = 15
	} else if cfg.settings.last_key_count > 32 {
		cfg.settings.last_key_count = 32
	}
	if len(cfg.variables) > 0 {
		clean := make([dynamic]Variable, 0, len(cfg.variables))
		seen := make(map[string]bool)
		for v in cfg.variables {
			if !valid_var_name(v.name) || strings.contains(v.name, ".") || v.name in seen {
				continue
			}
			seen[v.name] = true
			append(&clean, v)
		}
		delete(seen)
		cfg.variables = clean[:]
	}
	if len(cfg.triggers) > 0 {
		clean := make([dynamic]Trigger, 0, min(len(cfg.triggers), 32))
		seen := make(map[string]bool)
		for &t, i in cfg.triggers {
			if len(clean) >= 32 { break }
			id := len(t.id) > 0 ? t.id : strings.clone(fmt.tprintf("trigger-%d", i + 1))
			if id in seen { continue }
			valid_event := t.event == "interval" || t.event == "var_change" || t.event == "focus" || t.event == "device" || t.event == "key_hold" || t.event == "key_double"
			if !valid_event { continue }
			if len(t.actions) == 0 { continue }
			if t.event == "var_change" && len(strings.trim_space(t.variable)) == 0 { continue }
			seen[id] = true
			t.id = id
			if t.event == "key_hold" {
				if t.interval_ms < 250 { t.interval_ms = 600 }
				t.interval_ms = clamp(t.interval_ms, 250, 10000)
				t.repeat_ms = t.repeat_ms <= 0 ? 0 : clamp(t.repeat_ms, 100, 60000)
			} else if t.event == "interval" {
				if t.interval_ms <= 0 { t.interval_ms = 60000 }
				t.interval_ms = clamp(t.interval_ms, 1000, 86400000)
			}
			for &a in t.actions { if len(a.kind) == 0 { a.kind = "none" } }
			append(&clean, t)
		}
		delete(seen)
		cfg.triggers = clean[:]
	}
	cfg.settings.screensaver_min = clamp(cfg.settings.screensaver_min, 0, 60)
	if cfg.settings.screensaver_mode != "image" && cfg.settings.screensaver_mode != "slideshow" && cfg.settings.screensaver_mode != "video" {
		cfg.settings.screensaver_mode = "clock"
	}
	if cfg.settings.screensaver_fit != "contain" && cfg.settings.screensaver_fit != "stretch" {
		cfg.settings.screensaver_fit = "cover"
	}
	if cfg.settings.screensaver_align != "bezel" {
		cfg.settings.screensaver_align = "content"
	}
	if cfg.settings.screensaver_interval <= 0 {
		cfg.settings.screensaver_interval = 30
	}
	cfg.settings.screensaver_interval = clamp(cfg.settings.screensaver_interval, 5, 300)
	if cfg.settings.screensaver_brightness <= 0 {
		cfg.settings.screensaver_brightness = 30
	}
	cfg.settings.screensaver_brightness = clamp(cfg.settings.screensaver_brightness, 1, 100)
}

@(private)
backup_invalid_config :: proc(path: string) -> bool {
	seq := int(time.time_to_unix_nano(time.now()))
	backup := fmt.tprintf("%s.invalid.%d", path, seq)
	if err := os.copy_file(backup, path); err == nil {
		fmt.eprintln("starkad: kept a copy of the rejected config at", backup)
		return true
	}
	return false
}

reset_config :: proc() -> bool {
	path := config_path()
	if os.exists(path) {
		if !backup_invalid_config(path) {
			fmt.eprintln("starkad: could not back up the existing config; refusing to reset")
			return false
		}
	}
	cfg := default_config()
	normalize_config(&cfg)
	if !save_config(&cfg) {
		return false
	}
	fmt.println("starkad: config reset; the previous file was kept next to it")
	return true
}

load_config :: proc() -> (Config, bool) {
	path := config_path()
	if !os.exists(path) {
		cfg := default_config()
		normalize_config(&cfg)
		cfg = clone_config(cfg)
		_ = save_config(&cfg)
		return cfg, true
	}
	if !config_file_bounded(path) {
		fmt.eprintln("starkad: config is not a bounded regular file")
		_ = backup_invalid_config(path)
		cfg := clone_config(default_config())
		return cfg, false
	}
	data, err := os.read_entire_file_from_path(path, context.allocator)
	if err != nil {
		fmt.eprintln("starkad: could not read config:", err)
		_ = backup_invalid_config(path)
		cfg := clone_config(default_config())
		return cfg, false
	}
	defer delete(data)
	if !config_nesting_ok(data) {
		fmt.eprintln("starkad: config nesting is too deep")
		_ = backup_invalid_config(path)
		cfg := clone_config(default_config())
		return cfg, false
	}
	cfg: Config
	old_allocator := context.allocator
	context.allocator = context.temp_allocator
	jerr := json.unmarshal(data, &cfg)
	context.allocator = old_allocator
	if jerr == nil && !restore_schema_ok(&cfg) {
		fmt.eprintln("starkad: config has an invalid key/page schema")
		_ = backup_invalid_config(path)
		cfg = default_config()
		normalize_config(&cfg)
		cfg = clone_config(cfg)
		return cfg, false
	}
	if jerr != nil {
		fmt.eprintln("starkad: invalid config JSON:", jerr)
		_ = backup_invalid_config(path)
		cfg = default_config()
		normalize_config(&cfg)
		cfg = clone_config(cfg)
		return cfg, false
	}
	if len(cfg.profiles) == 0 {
		fmt.eprintln("starkad: config has an incomplete schema")
		_ = backup_invalid_config(path)
		cfg = default_config()
		normalize_config(&cfg)
		cfg = clone_config(cfg)
		return cfg, false
	}
	if cfg.version == 0 {
		// Version 0 was written before the versioned schema; normalize and
		// persist it as the current schema instead of rejecting the user's work.
		// Keep a durable pre-migration copy because normal saves reuse .bak.
		_, migrated_ok := resolve_write_path(path, true)
		if !migrated_ok {
			fmt.eprintln("starkad: migrated config path has an unresolved symlink chain; keeping it in memory")
			cfg.version = 1
			normalize_config(&cfg)
			cfg = clone_config(cfg)
			return cfg, true
		}
		if !backup_file(path, fmt.tprintf("%s.v0.%d", backup_path(), time.time_to_unix_nano(time.now()))) {
			fmt.eprintln("starkad: could not write the pre-migration backup; keeping the migrated config in memory")
			cfg.version = 1
			normalize_config(&cfg)
			cfg = clone_config(cfg)
			return cfg, true
		}
		cfg.version = 1
		normalize_config(&cfg)
		cfg = clone_config(cfg)
		if !save_config(&cfg) {
			fmt.eprintln("starkad: could not persist the migrated config; keeping it in memory")
		}
		return cfg, true
	}
	if cfg.version != 1 {
		fmt.eprintln("starkad: config has an unsupported schema version")
		_ = backup_invalid_config(path)
		cfg = default_config()
		normalize_config(&cfg)
		cfg = clone_config(cfg)
		return cfg, false
	}
	normalize_config(&cfg)
	cfg = clone_config(cfg)
	return cfg, true
}

save_config :: proc(cfg: ^Config) -> bool {
	dir := config_dir()
	if err := os.make_directory_all(dir); err != nil && err != .Exist {
		fmt.eprintln("starkad: could not create config dir:", err)
		return false
	}
	data, err := json.marshal(cfg^, json.Marshal_Options{pretty = true, use_spaces = true})
	if err != nil {
		fmt.eprintln("starkad: could not marshal config:", err)
		return false
	}
	defer delete(data)
	if len(data) > CONFIG_MAX_BYTES || !config_nesting_ok(data, 128) {
		fmt.eprintln("starkad: config is too large or too deeply nested to save")
		return false
	}
	path := config_path()
	write_path, path_ok := resolve_write_path(path, true)
	if !path_ok { fmt.eprintln("starkad: config path has an unresolved symlink chain"); return false }
	tmp := fmt.tprintf("%s.tmp.%d.%d", write_path, os.get_pid(), time.time_to_unix_nano(time.now()))
	f, oerr := os.open(tmp, {.Write, .Create, .Excl}, os.perm_number(0o600))
	if oerr != nil {
		fmt.eprintln("starkad: could not create config temp file:", oerr)
		return false
	}
	written, werr := os.write(f, data)
	if werr != nil || written != len(data) {
		_ = os.close(f)
		_ = os.remove(tmp)
		fmt.eprintln("starkad: could not write config:", werr)
		return false
	}
	if serr := os.sync(f); serr != nil {
		_ = os.close(f)
		_ = os.remove(tmp)
		fmt.eprintln("starkad: could not sync config:", serr)
		return false
	}
	if cerr := os.close(f); cerr != nil {
		_ = os.remove(tmp)
		fmt.eprintln("starkad: could not close config:", cerr)
		return false
	}
	if os.exists(write_path) {
		if !backup_file(write_path, backup_path()) {
			_ = os.remove(tmp)
			fmt.eprintln("starkad: could not write pre-save backup; config not replaced")
			return false
		}
	}
	if rerr := os.rename(tmp, write_path); rerr != nil {
		_ = os.remove(tmp)
		fmt.eprintln("starkad: could not replace config:", rerr)
		return false
	}
	sync_dir := write_path[:max(0, strings.last_index(write_path, "/"))]
	if len(sync_dir) == 0 { sync_dir = "." }
	df, derr := os.open(sync_dir, {.Read})
	if derr != nil {
		fmt.eprintln("starkad: could not open config directory for sync:", derr)
		return false
	}
	sserr := os.sync(df)
	cserr := os.close(df)
	if sserr != nil {
		fmt.eprintln("starkad: could not sync config directory:", sserr)
		return false
	}
	if cserr != nil {
		fmt.eprintln("starkad: could not close config directory:", cserr)
		return false
	}
	return true
}
