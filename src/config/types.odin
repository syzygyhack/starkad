package config

import "core:strings"

Setting :: struct {
	key:   string `json:"key"`,
	value: string `json:"value"`,
}

Variable :: struct {
	name:  string `json:"name"`,
	value: string `json:"value,omitempty"`,
}

Trigger :: struct {
	id:          string   `json:"id"`,
	name:        string   `json:"name"`,
	enabled:     bool     `json:"enabled,omitempty"`,
	event:       string   `json:"event"`,
	interval_ms: int      `json:"interval_ms,omitempty"`,
	key_index:   int      `json:"key_index,omitempty"`,
	repeat_ms:   int      `json:"repeat_ms,omitempty"`,
	variable:    string   `json:"variable,omitempty"`,
	value:       string   `json:"value,omitempty"`,
	actions:     []Action `json:"actions,omitempty"`,
}

// Shared command defaults. The action palette and built-in presets must not
// drift apart; these strings are the single source of truth.
COMMAND_LOCK :: "loginctl lock-session 2>/dev/null || xdg-screensaver lock"
COMMAND_SLEEP :: "systemctl suspend 2>/dev/null || loginctl suspend"
COMMAND_LOGOUT :: "loginctl terminate-user \"$USER\""
COMMAND_SCREENSAVER :: "xdg-screensaver activate"

Action :: struct {
	kind:          string            `json:"kind"`,
	command:       string            `json:"command,omitempty"`,
	hotkey:        string            `json:"hotkey,omitempty"`,
	target:        string            `json:"target,omitempty"`,
	mode:          string            `json:"mode,omitempty"`,
	page_id:       string            `json:"page_id,omitempty"`,
	profile_id:    string            `json:"profile_id,omitempty"`,
	text:          string            `json:"text,omitempty"`,
	plugin_id:     string            `json:"plugin_id,omitempty"`,
	plugin_action: string            `json:"plugin_action,omitempty"`,
	settings:      []Setting         `json:"settings,omitempty"`,
	settings_json: string            `json:"settings_json,omitempty"`,
	steps:         []Action          `json:"steps,omitempty"`,
	delay_ms:      int               `json:"delay_ms,omitempty"`,
	_settings_json_owned: bool        `json:"-"`,
}

Key_Step :: struct {
	label:  string `json:"label,omitempty"`,
	icon:   string `json:"icon,omitempty"`,
	bg:     string `json:"bg,omitempty"`,
	fg:     string `json:"fg,omitempty"`,
	style:  string `json:"style,omitempty"`,
	action: Action `json:"action"`,
}

Key :: struct {
	index:  int    `json:"index"`,
	label:  string `json:"label,omitempty"`,
	icon:   string `json:"icon,omitempty"`,
	bg:     string `json:"bg,omitempty"`,
	fg:     string `json:"fg,omitempty"`,
	style:  string `json:"style,omitempty"`,
	image:  string `json:"image,omitempty"`,
	state_source:  string `json:"state_source,omitempty"`,
	state_command: string `json:"state_command,omitempty"`,
	state_var:     string `json:"state_var,omitempty"`,
	state_value:   string `json:"state_value,omitempty"`,
	icon_on:  string `json:"icon_on,omitempty"`,
	label_on: string `json:"label_on,omitempty"`,
	bg_on:    string `json:"bg_on,omitempty"`,
	fg_on:    string `json:"fg_on,omitempty"`,
	action: Action `json:"action"`,
	steps:  []Key_Step `json:"steps,omitempty"`,
	_owned: bool `json:"-"`,
}

Page :: struct {
	id:   string `json:"id"`,
	name: string `json:"name"`,
	app_match: string `json:"app_match,omitempty"`,
	keys: []Key  `json:"keys"`,
}

Profile :: struct {
	id:    string `json:"id"`,
	name:  string `json:"name"`,
	app_match: string `json:"app_match,omitempty"`,
	app_match_legacy: bool `json:"app_match_legacy,omitempty"`,
	app_match_migrated: bool `json:"app_match_migrated,omitempty"`,
	pages: []Page `json:"pages"`,
}

Settings :: struct {
	accent:          string `json:"accent,omitempty"`,
	plugin_dir:      string `json:"plugin_dir,omitempty"`,
	device_name:     string `json:"device_name,omitempty"`,
	device_serial:   string `json:"device_serial,omitempty"`,
	last_key_count:  int    `json:"last_key_count,omitempty"`,
	start_minimized: bool   `json:"start_minimized,omitempty"`,
	window_w:        int    `json:"window_w,omitempty"`,
	window_h:        int    `json:"window_h,omitempty"`,
	ui_scale:        int    `json:"ui_scale,omitempty"`,
	start_with_session: bool `json:"start_with_session,omitempty"`,
	auto_profiles:   bool `json:"auto_profiles,omitempty"`,
	screensaver_min: int  `json:"screensaver_min,omitempty"`,
	screensaver_mode: string `json:"screensaver_mode,omitempty"`,
	screensaver_source: string `json:"screensaver_source,omitempty"`,
	screensaver_fit: string `json:"screensaver_fit,omitempty"`,
	screensaver_align: string `json:"screensaver_align,omitempty"`,
	screensaver_interval: int `json:"screensaver_interval,omitempty"`,
	screensaver_brightness: int `json:"screensaver_brightness,omitempty"`,
	screensaver_clock: bool `json:"screensaver_clock,omitempty"`,
}

Config :: struct {
	version:        int       `json:"version"`,
	brightness:     int       `json:"brightness"`,
	active_profile: string    `json:"active_profile"`,
	profiles:       []Profile `json:"profiles"`,
	variables:      []Variable `json:"variables,omitempty"`,
	triggers:       []Trigger  `json:"triggers,omitempty"`,
	settings:       Settings  `json:"settings"`,
}

normalize_style :: proc(style: string) -> string {
	s := strings.to_lower(strings.trim_space(style))
	defer delete(s)
	if s == "icon" || s == "icon_only" || s == "icons" { return "icon" }
	if s == "title" { return "title" }
	if s == "value" { return "value" }
	return "icon_label"
}

empty_action :: proc() -> Action {
	return Action{kind = "none", settings = nil}
}

empty_key :: proc(index: int) -> Key {
	return Key{index = index, bg = "slate", fg = "#FFFFFF", style = "icon_label", action = empty_action()}
}

action_none :: proc() -> Action {
	return empty_action()
}

action_command :: proc(cmd: string) -> Action {
	return Action{kind = "command", command = cmd, settings = nil}
}

action_hotkey :: proc(keys: string) -> Action {
	return Action{kind = "hotkey", hotkey = keys, settings = nil}
}

action_open :: proc(target: string) -> Action {
	return Action{kind = "open", target = target, settings = nil}
}

action_volume :: proc(mode: string) -> Action {
	return Action{kind = "volume", mode = mode, settings = nil}
}

action_media :: proc(mode: string) -> Action {
	return Action{kind = "media", mode = mode, settings = nil}
}

action_mute :: proc(target: string) -> Action {
	return Action{kind = "mute", target = target, settings = nil}
}

action_ptt :: proc(target: string) -> Action {
	return Action{kind = "ptt", target = target, settings = nil}
}

action_page :: proc(page_id: string) -> Action {
	return Action{kind = "page", page_id = page_id, settings = nil}
}

action_back :: proc() -> Action {
	return Action{kind = "back", settings = nil}
}

action_set_var :: proc(name, value, mode: string) -> Action {
	return Action{kind = "set_var", target = name, text = value, mode = mode, settings = nil}
}

action_multi :: proc() -> Action {
	return Action{kind = "multi", steps = nil, settings = nil}
}

action_text :: proc(text: string) -> Action {
	return Action{kind = "text", text = text, settings = nil}
}

action_profile :: proc(profile_id: string) -> Action {
	return Action{kind = "profile", profile_id = profile_id, settings = nil}
}

action_plugin :: proc(plugin_id, action_id: string) -> Action {
	return Action {
		kind = "plugin",
		plugin_id = plugin_id,
		plugin_action = action_id,
		settings = nil,
	}
}


clone_action :: proc(a: Action) -> Action {
	out := a
	out.kind = strings.clone(a.kind)
	out.command = strings.clone(a.command)
	out.hotkey = strings.clone(a.hotkey)
	out.target = strings.clone(a.target)
	out.mode = strings.clone(a.mode)
	out.page_id = strings.clone(a.page_id)
	out.profile_id = strings.clone(a.profile_id)
	out.text = strings.clone(a.text)
	out.plugin_id = strings.clone(a.plugin_id)
	out.plugin_action = strings.clone(a.plugin_action)
	out.settings_json = strings.clone(a.settings_json)
	out._settings_json_owned = true
	if len(a.settings) > 0 {
		out.settings = make([]Setting, len(a.settings))
		for s, i in a.settings {
			out.settings[i] = Setting{key = strings.clone(s.key), value = strings.clone(s.value)}
		}
	}
	if len(a.steps) > 0 {
		out.steps = make([]Action, len(a.steps))
		for st, i in a.steps {
			out.steps[i] = clone_action(st)
		}
	}
	return out
}

free_step :: proc(st: ^Key_Step) {
	if st == nil { return }
	if len(st.label) > 0 { delete(st.label) }
	if len(st.icon) > 0 { delete(st.icon) }
	if len(st.bg) > 0 { delete(st.bg) }
	if len(st.fg) > 0 { delete(st.fg) }
	if len(st.style) > 0 { delete(st.style) }
	free_action(&st.action)
	st^ = Key_Step{}
}

free_action :: proc(a: ^Action) {
	if a == nil { return }
	if len(a.kind) > 0 { delete(a.kind) }
	if len(a.command) > 0 { delete(a.command) }
	if len(a.hotkey) > 0 { delete(a.hotkey) }
	if len(a.target) > 0 { delete(a.target) }
	if len(a.mode) > 0 { delete(a.mode) }
	if len(a.page_id) > 0 { delete(a.page_id) }
	if len(a.profile_id) > 0 { delete(a.profile_id) }
	if len(a.text) > 0 { delete(a.text) }
	if len(a.plugin_id) > 0 { delete(a.plugin_id) }
	if len(a.plugin_action) > 0 { delete(a.plugin_action) }
	if len(a.settings_json) > 0 && a._settings_json_owned { delete(a.settings_json) }
	if len(a.settings) > 0 {
		for &s in a.settings {
			if len(s.key) > 0 { delete(s.key) }
			if len(s.value) > 0 { delete(s.value) }
		}
		delete(a.settings)
	}
	if len(a.steps) > 0 {
		for &st in a.steps { free_action(&st) }
		delete(a.steps)
	}
	a^ = Action{}
}

// destroy_key frees a key produced by clone_key or by clone_config. Loaded
// config keys are owned by construction and may be destroyed. Do not call this
// on borrowed fixture/preset keys whose fields point at literals; check
// key_is_owned first.
replace_owned :: proc(dst: ^string, value: string, owned: bool) {
	if owned && len(dst^) > 0 { delete(dst^) }
	dst^ = strings.clone(value)
}

key_is_owned :: proc(k: ^Key) -> bool {
	return k != nil && k._owned
}

key_mark_owned :: proc(k: ^Key, owned: bool) {
	if k != nil { k._owned = owned }
}

destroy_key :: proc(k: ^Key) {
	if k == nil { return }
	if len(k.label) > 0 { delete(k.label) }
	if len(k.icon) > 0 { delete(k.icon) }
	if len(k.bg) > 0 { delete(k.bg) }
	if len(k.fg) > 0 { delete(k.fg) }
	if len(k.style) > 0 { delete(k.style) }
	if len(k.image) > 0 { delete(k.image) }
	if len(k.state_source) > 0 { delete(k.state_source) }
	if len(k.state_command) > 0 { delete(k.state_command) }
	if len(k.state_var) > 0 { delete(k.state_var) }
	if len(k.state_value) > 0 { delete(k.state_value) }
	if len(k.icon_on) > 0 { delete(k.icon_on) }
	if len(k.label_on) > 0 { delete(k.label_on) }
	if len(k.bg_on) > 0 { delete(k.bg_on) }
	if len(k.fg_on) > 0 { delete(k.fg_on) }
	free_action(&k.action)
	if len(k.steps) > 0 {
		for &st in k.steps { free_step(&st) }
		delete(k.steps)
	}
	k^ = Key{}
}

clone_trigger :: proc(t: Trigger) -> Trigger {
	out := t
	out.id = strings.clone(t.id)
	out.name = strings.clone(t.name)
	out.event = strings.clone(t.event)
	out.variable = strings.clone(t.variable)
	out.value = strings.clone(t.value)
	if len(t.actions) > 0 {
		out.actions = make([]Action, len(t.actions))
		for a, i in t.actions { out.actions[i] = clone_action(a) }
	}
	return out
}

free_trigger :: proc(t: ^Trigger) {
	if t == nil { return }
	if len(t.id) > 0 { delete(t.id) }
	if len(t.name) > 0 { delete(t.name) }
	if len(t.event) > 0 { delete(t.event) }
	if len(t.variable) > 0 { delete(t.variable) }
	if len(t.value) > 0 { delete(t.value) }
	if len(t.actions) > 0 {
		for &a in t.actions { free_action(&a) }
		delete(t.actions)
	}
	t^ = Trigger{}
}

clone_step :: proc(st: Key_Step) -> Key_Step {
	out := st
	out.label = strings.clone(st.label)
	out.icon = strings.clone(st.icon)
	out.bg = strings.clone(st.bg)
	out.fg = strings.clone(st.fg)
	out.style = strings.clone(st.style)
	out.action = clone_action(st.action)
	return out
}

empty_step :: proc() -> Key_Step {
	return Key_Step{style = "icon_label", action = empty_action()}
}

clone_settings :: proc(s: Settings) -> Settings {
	out := s
	out.accent = strings.clone(s.accent)
	out.plugin_dir = strings.clone(s.plugin_dir)
	out.device_name = strings.clone(s.device_name)
	out.device_serial = strings.clone(s.device_serial)
	out.screensaver_mode = strings.clone(s.screensaver_mode)
	out.screensaver_source = strings.clone(s.screensaver_source)
	out.screensaver_fit = strings.clone(s.screensaver_fit)
	out.screensaver_align = strings.clone(s.screensaver_align)
	return out
}

clone_profile :: proc(p: Profile) -> Profile {
	out := p
	out.id = strings.clone(p.id)
	out.name = strings.clone(p.name)
	out.app_match = strings.clone(p.app_match)
	if len(p.pages) > 0 {
		out.pages = make([]Page, len(p.pages))
		for &page, i in p.pages {
			out.pages[i].id = strings.clone(page.id)
			out.pages[i].name = strings.clone(page.name)
			out.pages[i].app_match = strings.clone(page.app_match)
			if len(page.keys) > 0 {
				out.pages[i].keys = make([]Key, len(page.keys))
				for &key, j in page.keys { out.pages[i].keys[j] = clone_key(key) }
			}
		}
	}
	return out
}

clone_config :: proc(c: Config) -> Config {
	out := c
	out.active_profile = strings.clone(c.active_profile)
	out.settings = clone_settings(c.settings)
	if len(c.profiles) > 0 {
		out.profiles = make([]Profile, len(c.profiles))
		for &profile, i in c.profiles { out.profiles[i] = clone_profile(profile) }
	}
	if len(c.variables) > 0 {
		out.variables = make([]Variable, len(c.variables))
		for &v, i in c.variables { out.variables[i] = Variable{name = strings.clone(v.name), value = strings.clone(v.value)} }
	}
	if len(c.triggers) > 0 {
		out.triggers = make([]Trigger, len(c.triggers))
		for &t, i in c.triggers { out.triggers[i] = clone_trigger(t) }
	}
	return out
}

clone_key :: proc(k: Key) -> Key {
	out := k
	out._owned = true
	out.label = strings.clone(k.label)
	out.icon = strings.clone(k.icon)
	out.bg = strings.clone(k.bg)
	out.fg = strings.clone(k.fg)
	out.style = strings.clone(k.style)
	out.image = strings.clone(k.image)
	out.state_source = strings.clone(k.state_source)
	out.state_command = strings.clone(k.state_command)
	out.state_var = strings.clone(k.state_var)
	out.state_value = strings.clone(k.state_value)
	out.icon_on = strings.clone(k.icon_on)
	out.label_on = strings.clone(k.label_on)
	out.bg_on = strings.clone(k.bg_on)
	out.fg_on = strings.clone(k.fg_on)
	out.action = clone_action(k.action)
	if len(k.steps) > 0 {
		out.steps = make([]Key_Step, len(k.steps))
		for st, i in k.steps { out.steps[i] = clone_step(st) }
	}
	return out
}
