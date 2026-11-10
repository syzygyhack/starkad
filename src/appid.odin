package main

import "core:fmt"
import "core:os"
import "core:strings"

// One normalized identity shared by X11 WM_CLASS, Wayland app_id and GNOME/KDE
// desktop IDs. Aliases are used for matching; pid is deliberately not part of
// identity because Flatpak pids live in a different namespace.
App_Identity :: struct {
	raw:       string,
	canonical: string,
	display:   string,
	resolved:  bool,
	aliases:   [12]string,
	n:         int,
}

App_Entry :: struct {
	id:      string,
	name:    string,
	startup: string,
}

app_ids: map[string]App_Entry
app_ids_claimed: map[string]bool
app_aliases: map[string]App_Entry
app_alias_ambiguous: map[string]bool
app_index_loaded: bool

app_identity_norm :: proc(s: string) -> string {
	low := strings.to_lower(strings.trim_space(s), context.temp_allocator)
	if strings.has_suffix(low, ".desktop") {
		low = low[:len(low) - len(".desktop")]
	}
	return low
}

app_identity_add :: proc(ident: ^App_Identity, s: string) {
	norm := app_identity_norm(s)
	if len(norm) == 0 || ident.n >= len(ident.aliases) { return }
	for i in 0 ..< ident.n {
		if ident.aliases[i] == norm { return }
	}
	ident.aliases[ident.n] = strings.clone(norm)
	ident.n += 1
}

app_identity_load_index :: proc() {
	if app_index_loaded { return }
	app_index_loaded = true
	app_ids = make(map[string]App_Entry)
	app_aliases = make(map[string]App_Entry)
	app_alias_ambiguous = make(map[string]bool)
	app_ids_claimed = make(map[string]bool)
	dirs := make([dynamic]string)
	defer delete(dirs)
	data_home := os.get_env_alloc("XDG_DATA_HOME", context.allocator)
	if len(data_home) == 0 {
		home := os.get_env_alloc("HOME", context.allocator)
		if len(home) > 0 {
			append(&dirs, fmt.tprintf("%s/.local/share/applications", home))
		}
		delete(home)
	} else {
		append(&dirs, fmt.tprintf("%s/applications", data_home))
	}
	delete(data_home)
	data_dirs := os.get_env_alloc("XDG_DATA_DIRS", context.allocator)
	if len(data_dirs) == 0 {
		append(&dirs, "/usr/local/share/applications")
		append(&dirs, "/usr/share/applications")
	} else {
		for d in strings.split(data_dirs, ":") {
			if len(d) > 0 { append(&dirs, fmt.tprintf("%s/applications", d)) }
		}
	}
	delete(data_dirs)

	for dir in dirs {
		f, err := os.open(dir, {.Read})
		if err != nil { continue }
		infos, derr := os.read_directory(f, -1, context.allocator)
		_ = os.close(f)
		if derr != nil { continue }
		for fi in infos {
			if fi.type == .Directory || !strings.has_suffix(fi.name, ".desktop") { continue }
			path := fmt.tprintf("%s/%s", dir, fi.name)
			data, rerr := os.read_entire_file_from_path(path, context.allocator)
			if rerr != nil { continue }
			text := string(data)
			name := ""
			startup := ""
			exec := ""
			hidden := false
			in_desktop := false
			for line in strings.split_lines(text) {
				t := strings.trim_space(line)
				if strings.has_prefix(t, "[") {
					in_desktop = t == "[Desktop Entry]"
					continue
				}
				if !in_desktop { continue }
				if strings.has_prefix(t, "Name=") && len(name) == 0 { name = strings.trim_space(t[5:]) }
				else if strings.has_prefix(t, "StartupWMClass=") { startup = strings.trim_space(t[15:]) }
				else if strings.has_prefix(t, "Exec=") && len(exec) == 0 { exec = strings.trim_space(t[5:]) }
				else if t == "Hidden=true" { hidden = true }
			}
			id := fi.name[:len(fi.name) - len(".desktop")]
			id_key := strings.clone(app_identity_norm(id))
			if _, claimed := app_ids_claimed[id_key]; claimed { continue }
			app_ids_claimed[id_key] = true
			if hidden { continue }
			entry := App_Entry{id = strings.clone(id), name = strings.clone(name), startup = strings.clone(startup)}
			app_ids[id_key] = entry
			add_alias :: proc(key: string, entry: App_Entry) {
				k := app_identity_norm(key)
				if len(k) == 0 { return }
				if old, ok := app_aliases[k]; ok {
					if old.id != entry.id { app_alias_ambiguous[k] = true }
					return
				}
				app_aliases[strings.clone(k)] = entry
			}
			add_alias(startup, entry)
			add_alias(name, entry)
			if len(exec) > 0 {
				parts := strings.split(exec, " ")
				if len(parts) > 0 {
					bin := parts[0]
					if idx := strings.last_index(bin, "/"); idx >= 0 { bin = bin[idx + 1:] }
					add_alias(bin, entry)
				}
			}
			delete(data)
		}
		delete(infos)
	}

}

app_resolve_identity :: proc(raw: string) -> App_Identity {
	app_identity_load_index()
	ident := App_Identity{}
	ident.raw = strings.clone(raw)
	norm := app_identity_norm(raw)
	ident.canonical = strings.clone(norm)
	ident.display = strings.clone(raw)
	app_identity_add(&ident, raw)
	app_identity_add(&ident, norm)
	// org.mozilla.firefox and org.mozilla.firefox.desktop -> firefox
	if dot := strings.last_index(norm, "."); dot >= 0 && dot + 1 < len(norm) {
		app_identity_add(&ident, norm[dot + 1:])
	}
	lookup := norm
	entry: App_Entry
	ok := false
	if id_entry, id_found := app_ids[lookup]; id_found {
		entry = id_entry; ok = true
	} else if alias_entry, alias_found := app_aliases[lookup]; alias_found && !app_alias_ambiguous[lookup] {
		entry = alias_entry; ok = true
	} else if dot := strings.last_index(norm, "."); dot >= 0 {
		lookup = norm[dot + 1:]
		if sub_id_entry, sub_id_found := app_ids[lookup]; sub_id_found { entry = sub_id_entry; ok = true }
		else if sub_alias_entry, sub_alias_found := app_aliases[lookup]; sub_alias_found && !app_alias_ambiguous[lookup] { entry = sub_alias_entry; ok = true }
	}
	if ok {
		if len(ident.canonical) > 0 { delete(ident.canonical) }
		if len(ident.display) > 0 { delete(ident.display) }
		ident.canonical = strings.clone(entry.id)
		ident.display = strings.clone(entry.name)
		ident.resolved = true
		app_identity_add(&ident, entry.id)
		if !app_alias_ambiguous[app_identity_norm(entry.startup)] {
			app_identity_add(&ident, entry.startup)
		}
		if !app_alias_ambiguous[app_identity_norm(entry.name)] {
			app_identity_add(&ident, entry.name)
		}
	}
	return ident
}

app_resolve_window_identity :: proc(cls, instance: string) -> App_Identity {
	// Prefer an instance/desktop-id that resolves to a real desktop entry
	// (Chrome/Electron PWAs), then merge the class and instance as aliases.
	if len(instance) > 0 && instance != cls {
		candidate := app_resolve_identity(instance)
		if candidate.resolved {
			if len(cls) > 0 { app_identity_add(&candidate, cls) }
			app_identity_add(&candidate, instance)
			return candidate
		}
		app_identity_free(&candidate)
	}
	ident := app_resolve_identity(cls)
	if len(instance) > 0 { app_identity_add(&ident, instance) }
	return ident
}

app_identity_free :: proc(ident: ^App_Identity) {
	delete(ident.raw)
	delete(ident.canonical)
	delete(ident.display)
	for i in 0 ..< ident.n { delete(ident.aliases[i]) }
}

app_glob_match :: proc(pattern, text: string) -> bool {
	p, t := 0, 0
	star, mark := -1, 0
	for t < len(text) {
		if p < len(pattern) && (pattern[p] == '?' || pattern[p] == text[t]) {
			p += 1; t += 1
		} else if p < len(pattern) && pattern[p] == '*' {
			star = p; p += 1; mark = t
		} else if star >= 0 {
			p = star + 1; mark += 1; t = mark
		} else {
			return false
		}
	}
	for p < len(pattern) && pattern[p] == '*' { p += 1 }
	return p == len(pattern)
}

// Exact aliases first; an explicit glob is allowed. Legacy substring matching
// is opt-in and visible in the UI so an old profile cannot silently stay broad.
app_identity_matches :: proc(pattern: string, ident: ^App_Identity, legacy := false) -> bool {
	norm := app_identity_norm(pattern)
	if len(norm) == 0 { return false }
	for i in 0 ..< ident.n {
		if ident.aliases[i] == norm { return true }
	}
	if strings.contains(norm, "*") || strings.contains(norm, "?") {
		for i in 0 ..< ident.n {
			if app_glob_match(norm, ident.aliases[i]) { return true }
		}
	}
	if legacy {
		for i in 0 ..< ident.n {
			if strings.contains(ident.aliases[i], norm) { return true }
		}
	}
	return false
}


app_match_rank :: proc(pattern: string, ident: ^App_Identity, legacy := false) -> int {
	norm := app_identity_norm(pattern)
	if len(norm) == 0 { return 0 }
	for i in 0 ..< ident.n {
		if ident.aliases[i] == norm { return 3 }
	}
	if strings.contains(norm, "*") || strings.contains(norm, "?") {
		for i in 0 ..< ident.n {
			if app_glob_match(norm, ident.aliases[i]) { return 2 }
		}
	}
	if legacy {
		for i in 0 ..< ident.n {
			if strings.contains(ident.aliases[i], norm) { return 1 }
		}
	}
	return 0
}
