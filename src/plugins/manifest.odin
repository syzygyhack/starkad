package plugins

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "starkad:config"

Plugin_Action_Info :: struct {
	id:            string `json:"id"`,
	name:          string `json:"name"`,
	icon:          string `json:"icon"`,
	description:   string `json:"description"`,
	default_style: string `json:"default_style"`,
	property_inspector: string `json:"property_inspector,omitempty"`,
}

Plugin_Preset :: struct {
	id:           string `json:"id"`,
	name:         string `json:"name"`,
	description:  string `json:"description"`,
	icon:         string `json:"icon"`,
	label:        string `json:"label"`,
	style:        string `json:"style"`,
	bg:           string `json:"bg"`,
	fg:           string `json:"fg"`,
	action:       string `json:"action"`,
	settings_json: string `json:"settings_json,omitempty"`,
}

Plugin_Manifest :: struct {
	id:          string               `json:"id"`,
	name:        string               `json:"name"`,
	version:     string               `json:"version"`,
	author:      string               `json:"author"`,
	description: string               `json:"description"`,
	command:     []string             `json:"command"`,
	actions:     []Plugin_Action_Info `json:"actions"`,
	presets:     []Plugin_Preset      `json:"presets,omitempty"`,
	property_inspector: string       `json:"property_inspector,omitempty"`,
}

Plugin :: struct {
	manifest: Plugin_Manifest,
	dir:      string,
	host:     ^Plugin_Host,
	process:  os.Process,
	pgid_valid: bool,
	stdin:    ^os.File,
	stdout:   ^os.File,
	thread:   ^thread.Thread,
	running:  i32,
	mutex:    sync.Mutex,
	write_mutex: sync.Mutex,
	outbox:   [dynamic]Outbox_Message,
	outbox_mutex: sync.Mutex,
	contexts: map[string]string,
	display:  map[string]Plugin_Display,
	garbage:  [dynamic]Display_Garbage,
	ctx_settings: map[string]string,
	ctx_settings_saved: map[string]string,
	ctx_pairs: map[string][]config.Setting,
	last_error: string,
	failures:   i32,
	retry_at:   f64,
	started_at: f64,
}

Plugin_Status :: struct {
	running:    bool,
	last_error: string,
	failures:   i32,
	retry_at:   f64,
}

plugin_status_snapshot :: proc(p: ^Plugin) -> Plugin_Status {
	status := Plugin_Status{running = sync.atomic_load(&p.running) != 0}
	sync.mutex_lock(&p.mutex)
	if len(p.last_error) > 0 { status.last_error = strings.clone(p.last_error) }
	status.failures = p.failures
	status.retry_at = p.retry_at
	sync.mutex_unlock(&p.mutex)
	return status
}

plugin_status_destroy :: proc(status: ^Plugin_Status) {
	if len(status.last_error) > 0 { delete(status.last_error); status.last_error = "" }
}

Display_Garbage :: struct {
	title:    string,
	subtitle: string,
	icon:     string,
	image:    []u8,
}

Setting_Update :: struct {
	ctx:       string,
	json:      string,
	plugin_id: string,
}

Plugin_Display :: struct {
	title:     string,
	subtitle:  string,
	icon:      string,
	image:     []u8,
	image_w:   int,
	image_h:   int,
	version:   int,
}

// Elgato SDK manifests use a different schema; they are adapted to the native
// manifest shape and run through scripts/elgato_bridge.py.
Elgato_Action :: struct {
	UUID:    string `json:"UUID"`,
	Name:    string `json:"Name"`,
	Icon:    string `json:"Icon"`,
	Tooltip: string `json:"Tooltip"`,
	PropertyInspectorPath: string `json:"PropertyInspectorPath"`,
}

Elgato_Manifest :: struct {
	Name:        string          `json:"Name"`,
	Version:     string          `json:"Version"`,
	Author:      string          `json:"Author"`,
	Description: string          `json:"Description"`,
	UUID:        string          `json:"UUID"`,
	CodePath:    string          `json:"CodePath"`,
	CodePathLin: string          `json:"CodePathLin"`,
	CodePathMac: string          `json:"CodePathMac"`,
	CodePathWin: string          `json:"CodePathWin"`,
	PropertyInspectorPath: string `json:"PropertyInspectorPath"`,
	DeviceNamespace:       string `json:"DeviceNamespace"`,
	Actions:     []Elgato_Action `json:"Actions"`,
}

@(private)
bridge_path: string

set_bridge_path :: proc(path: string) {
	bridge_path = strings.clone(path)
}

@(private)
resolve_icon :: proc(dir, icon: string) -> string {
	if len(icon) == 0 { return strings.clone("puzzle") }
	base := icon
	if !strings.has_prefix(base, "/") {
		base = fmt.tprintf("%s/%s", dir, icon)
	}
	suffixes := []string{"", ".png", ".jpg", ".jpeg"}
	for suffix in suffixes {
		cand := fmt.tprintf("%s%s", base, suffix)
		if os.exists(cand) {
			return strings.clone(cand)
		}
	}
	return strings.clone("puzzle")
}

@(private)
free_elgato_actions :: proc(actions: []Elgato_Action) {
	for action in actions {
		delete(action.UUID)
		delete(action.Name)
		delete(action.Icon)
		delete(action.Tooltip)
		delete(action.PropertyInspectorPath)
	}
	delete(actions)
}

@(private)
free_elgato_strings :: proc(em: ^Elgato_Manifest) {
	delete(em.Name); delete(em.Version); delete(em.Author); delete(em.Description)
	delete(em.UUID); delete(em.CodePath); delete(em.CodePathLin)
	delete(em.CodePathMac); delete(em.CodePathWin); delete(em.PropertyInspectorPath)
	delete(em.DeviceNamespace)
}

free_elgato_manifest :: proc(em: ^Elgato_Manifest) {
	free_elgato_strings(em)
	free_elgato_actions(em.Actions)
	em^ = Elgato_Manifest{}
}

@(private)
replace_string :: proc(dst: ^string, value: string) {
	if len(dst^) > 0 { delete(dst^) }
	dst^ = strings.clone(value)
}

@(private)
load_elgato_manifest :: proc(dir: string, data: []u8) -> (Elgato_Manifest, bool) {
	em: Elgato_Manifest
	if json.unmarshal(data, &em) != nil {
		free_elgato_manifest(&em)
		return {}, false
	}
	overlay_path := fmt.tprintf("%s/manifest.linux.json", dir)
	if overlay_data, err := os.read_entire_file_from_path(overlay_path, context.allocator); err == nil {
		defer delete(overlay_data)
		overlay_value, perr := json.parse_bytes(overlay_data)
		if perr == .None {
			defer json.destroy_value(overlay_value)
			if obj, is_obj := overlay_value.(json.Object); is_obj {
				ov: Elgato_Manifest
				if json.unmarshal(overlay_data, &ov) == nil {
					// Presence, not truthiness: an empty string or array is a
					// deliberate override and must not leave the base value in place.
					if _, ok := obj["Name"]; ok { replace_string(&em.Name, ov.Name) }
					if _, ok := obj["Version"]; ok { replace_string(&em.Version, ov.Version) }
					if _, ok := obj["Author"]; ok { replace_string(&em.Author, ov.Author) }
					if _, ok := obj["Description"]; ok { replace_string(&em.Description, ov.Description) }
					if _, ok := obj["UUID"]; ok { replace_string(&em.UUID, ov.UUID) }
					if _, ok := obj["CodePath"]; ok { replace_string(&em.CodePath, ov.CodePath) }
					if _, ok := obj["CodePathLin"]; ok { replace_string(&em.CodePathLin, ov.CodePathLin) }
					if _, ok := obj["CodePathMac"]; ok { replace_string(&em.CodePathMac, ov.CodePathMac) }
					if _, ok := obj["CodePathWin"]; ok { replace_string(&em.CodePathWin, ov.CodePathWin) }
					if _, ok := obj["PropertyInspectorPath"]; ok { replace_string(&em.PropertyInspectorPath, ov.PropertyInspectorPath) }
					if _, ok := obj["DeviceNamespace"]; ok { replace_string(&em.DeviceNamespace, ov.DeviceNamespace) }
					if _, ok := obj["Actions"]; ok {
						free_elgato_actions(em.Actions)
						em.Actions = ov.Actions
						ov.Actions = nil
					}
					free_elgato_strings(&ov)
				} else {
					free_elgato_manifest(&ov)
				}
			}
		}
	}
	return em, len(em.Actions) > 0
}

@(private)
elgato_to_native :: proc(dir: string, em: Elgato_Manifest) -> (Plugin_Manifest, bool) {
	if len(em.Actions) == 0 || len(em.UUID) == 0 {
		return {}, false
	}
	m := Plugin_Manifest {
		id = strings.clone(em.UUID),
		name = strings.clone(em.Name),
		version = strings.clone(em.Version),
		author = strings.clone(em.Author),
		description = strings.clone(em.Description),
		property_inspector = strings.clone(em.PropertyInspectorPath),
	}
	m.command = make([]string, 3)
	m.command[0] = strings.clone("python3")
	m.command[1] = strings.clone(bridge_path)
	abs := dir
	if !strings.has_prefix(abs, "/") {
		cwd, _ := os.get_working_directory(context.allocator)
		abs = fmt.tprintf("%s/%s", cwd, dir)
	}
	m.command[2] = strings.clone(abs)
	m.actions = make([]Plugin_Action_Info, len(em.Actions))
	for a, i in em.Actions {
		m.actions[i] = Plugin_Action_Info {
			id = strings.clone(a.UUID),
			name = strings.clone(a.Name),
			icon = resolve_icon(dir, a.Icon),
			description = strings.clone(a.Tooltip),
			default_style = strings.clone("icon_label"),
			property_inspector = strings.clone(a.PropertyInspectorPath),
		}
	}
	return m, true
}

Plugin_Host :: struct {
	plugins: [dynamic]^Plugin,
	dir:     string,
	dirty:   i32,
	dirty_mutex: sync.Mutex,
	mutex:   sync.Mutex,
}

@(private)
free_preset :: proc(pr: Plugin_Preset) {
	if len(pr.id) > 0 { delete(pr.id) }
	if len(pr.name) > 0 { delete(pr.name) }
	if len(pr.description) > 0 { delete(pr.description) }
	if len(pr.icon) > 0 { delete(pr.icon) }
	if len(pr.label) > 0 { delete(pr.label) }
	if len(pr.style) > 0 { delete(pr.style) }
	if len(pr.bg) > 0 { delete(pr.bg) }
	if len(pr.fg) > 0 { delete(pr.fg) }
	if len(pr.action) > 0 { delete(pr.action) }
	if len(pr.settings_json) > 0 { delete(pr.settings_json) }
}

load_plugins :: proc(dir: string) -> ^Plugin_Host {
	if len(bridge_path) == 0 {
		abs := dir
		if !strings.has_prefix(abs, "/") {
			cwd, _ := os.get_working_directory(context.allocator)
			abs = fmt.tprintf("%s/%s", cwd, dir)
		}
		set_bridge_path(fmt.tprintf("%s/../scripts/elgato_bridge.py", abs))
	}
	host := new(Plugin_Host)
	host.dir = strings.clone(dir)
	host.plugins = make([dynamic]^Plugin, 0)
	f, ferr := os.open(dir, {.Read})
	if ferr != nil {
		fmt.eprintln("starkad: plugin dir not found:", dir)
		return host
	}
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil {
		fmt.eprintln("starkad: cannot read plugin dir:", derr)
		return host
	}
	for fi in infos {
		if fi.type != .Directory || strings.has_prefix(fi.name, ".") {
			continue
		}
		manifest_path := fmt.tprintf("%s/%s/manifest.json", dir, fi.name)
		data, err := os.read_entire_file_from_path(manifest_path, context.allocator)
		if err != nil {
			continue
		}
		manifest: Plugin_Manifest
		jerr := json.unmarshal(data, &manifest)
		dir_abs := fmt.tprintf("%s/%s", dir, fi.name)
		if jerr != nil || len(manifest.id) == 0 || len(manifest.command) == 0 {
			free_native_manifest(&manifest)
			em, eok := load_elgato_manifest(dir_abs, data)
			if eok {
				if converted, ok := elgato_to_native(dir_abs, em); ok {
					if jerr != nil { free_manifest(&manifest) }
					manifest = converted
					jerr = nil
				}
			}
			free_elgato_manifest(&em)
		}
		delete(data)
		if jerr != nil || len(manifest.id) == 0 || len(manifest.command) == 0 {
			fmt.eprintln("starkad: invalid plugin manifest in", fi.name)
			continue
		}
		// Presets are a Starkad extension. Reject entries that do not point at a
		// real action; keep the rest usable.
		if len(manifest.presets) > 0 {
			clean := make([dynamic]Plugin_Preset, 0, len(manifest.presets))
			seen := make(map[string]bool)
			for pr in manifest.presets {
				if len(pr.id) == 0 || len(pr.name) == 0 || len(pr.action) == 0 || pr.id in seen {
					free_preset(pr); continue
				}
				if _, ok := plugin_find_action_in(&manifest, pr.action); !ok { free_preset(pr); continue }
				if !preset_settings_valid(pr.settings_json) { free_preset(pr); continue }
				seen[pr.id] = true
				append(&clean, pr)
			}
			delete(seen)
			delete(manifest.presets)
			manifest.presets = clean[:]
		}
		p := new(Plugin)
		p.manifest = manifest
		p.dir = strings.clone(fmt.tprintf("%s/%s", dir, fi.name))
		p.host = host
		p.contexts = make(map[string]string)
		p.display = make(map[string]Plugin_Display)
		p.ctx_settings = make(map[string]string)
		p.ctx_settings_saved = make(map[string]string)
		p.ctx_pairs = make(map[string][]config.Setting)
		p.garbage = make([dynamic]Display_Garbage, 0)
		append(&host.plugins, p)
	}
	return host
}

find_plugin :: proc(host: ^Plugin_Host, id: string) -> ^Plugin {
	for p in host.plugins {
		if p.manifest.id == id {
			return p
		}
	}
	return nil
}

@(private)
preset_settings_valid :: proc(settings: string) -> bool {
	s := strings.trim_space(settings)
	if len(s) == 0 { return true }
	if s[0] != '{' { return false }
	if !json.is_valid(transmute([]u8)s, .JSON) { return false }
	// is_valid accepts a first value and does not require EOF; find the matching
	// closing brace and reject any trailing data.
	depth := 0
	in_string := false
	escaped := false
	for i := 0; i < len(s); i += 1 {
		c := s[i]
		if in_string {
			if escaped { escaped = false }
			else if c == '\\' { escaped = true }
			else if c == '"' { in_string = false }
			continue
		}
		if c == '"' { in_string = true; continue }
		if c == '{' { depth += 1 }
		if c == '}' {
			depth -= 1
			if depth == 0 { return len(strings.trim_space(s[i + 1:])) == 0 }
			if depth < 0 { return false }
		}
	}
	return false
}

plugin_find_action_in :: proc(m: ^Plugin_Manifest, action_id: string) -> (Plugin_Action_Info, bool) {
	for a in m.actions { if a.id == action_id { return a, true } }
	return {}, false
}

plugin_find_action :: proc(p: ^Plugin, action_id: string) -> (Plugin_Action_Info, bool) {
	for a in p.manifest.actions {
		if a.id == action_id {
			return a, true
		}
	}
	return {}, false
}

// destroy_host stops the plugin processes and releases the host record.
// Plugin-internal maps are left to process teardown; this removes the
// per-reload host allocation and plugin records without risking a use-after-free.
free_native_manifest :: proc(m: ^Plugin_Manifest) {
	free_manifest(m)
}

@(private)
free_manifest :: proc(m: ^Plugin_Manifest) {
	if len(m.id) > 0 { delete(m.id) }
	if len(m.name) > 0 { delete(m.name) }
	if len(m.version) > 0 { delete(m.version) }
	if len(m.author) > 0 { delete(m.author) }
	if len(m.description) > 0 { delete(m.description) }
	if len(m.property_inspector) > 0 { delete(m.property_inspector) }
	for &c in m.command { if len(c) > 0 { delete(c) } }
	delete(m.command)
	for &a in m.actions {
		if len(a.id) > 0 { delete(a.id) }
		if len(a.name) > 0 { delete(a.name) }
		if len(a.icon) > 0 { delete(a.icon) }
		if len(a.description) > 0 { delete(a.description) }
		if len(a.default_style) > 0 { delete(a.default_style) }
		if len(a.property_inspector) > 0 { delete(a.property_inspector) }
	}
	delete(m.actions)
	for &pr in m.presets {
		if len(pr.id) > 0 { delete(pr.id) }
		if len(pr.name) > 0 { delete(pr.name) }
		if len(pr.description) > 0 { delete(pr.description) }
		if len(pr.icon) > 0 { delete(pr.icon) }
		if len(pr.label) > 0 { delete(pr.label) }
		if len(pr.style) > 0 { delete(pr.style) }
		if len(pr.bg) > 0 { delete(pr.bg) }
		if len(pr.fg) > 0 { delete(pr.fg) }
		if len(pr.action) > 0 { delete(pr.action) }
		if len(pr.settings_json) > 0 { delete(pr.settings_json) }
	}
	delete(m.presets)
	m^ = Plugin_Manifest{}
}

destroy_host :: proc(host: ^Plugin_Host) {
	if host == nil { return }
	plugin_stop_all(host)
	for p in host.plugins {
		if p == nil { continue }
		for ctx, d in p.display {
			delete(ctx)
			if len(d.title) > 0 { delete(d.title) }
			if len(d.subtitle) > 0 { delete(d.subtitle) }
			if len(d.icon) > 0 { delete(d.icon) }
			if d.image != nil { delete(d.image) }
		}
		delete(p.display)
		for ctx, aid in p.contexts {
			delete(ctx)
			delete(aid)
		}
		delete(p.contexts)
		for ctx, js in p.ctx_settings {
			delete(ctx)
			delete(js)
		}
		delete(p.ctx_settings)
		for ctx, js in p.ctx_settings_saved {
			delete(ctx)
			delete(js)
		}
		delete(p.ctx_settings_saved)
		for ctx, settings in p.ctx_pairs {
			delete(ctx)
			for setting in settings {
				delete(setting.key)
				delete(setting.value)
			}
			delete(settings)
		}
		delete(p.ctx_pairs)
		for g in p.garbage {
			if len(g.title) > 0 { delete(g.title) }
			if len(g.subtitle) > 0 { delete(g.subtitle) }
			if len(g.icon) > 0 { delete(g.icon) }
			if g.image != nil { delete(g.image) }
		}
		delete(p.garbage)
		if len(p.dir) > 0 { delete(p.dir) }
		if len(p.last_error) > 0 { delete(p.last_error) }
		free_manifest(&p.manifest)
		free(p)
	}
	delete(host.plugins)
	if len(host.dir) > 0 { delete(host.dir) }
	free(host)
}
