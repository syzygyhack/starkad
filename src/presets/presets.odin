// Built-in, copy-on-apply key presets. This package deliberately has no App,
// SDL or plugin dependency so its catalog can be validated without hardware.
package presets

import "starkad:config"

Category :: enum u8 {
	Media,
	Audio,
	Navigation,
	System,
	Utility,
}

Preset :: struct {
	id:          string,
	name:        string,
	description: string,
	category:    Category,
	key:         config.Key,
}

// Keep all catalog data at package scope. A slice literal created inside a proc
// would point at that proc's stack after return.
@(private)
SET_PRESETS := [?]Preset{
	{
		id = "builtin.media.play_pause",
		name = "Play / Pause",
		description = "Toggle the active media player",
		category = .Media,
		key = config.Key{
			label = "Play", icon = "play", bg = "emerald", fg = "#FFFFFF", style = "icon",
			state_source = "media", label_on = "Pause", icon_on = "pause",
			action = config.Action{kind = "media", mode = "play_pause"},
		},
	},
	{
		id = "builtin.media.next",
		name = "Next Track",
		description = "Skip to the next track",
		category = .Media,
		key = config.Key{
			label = "Next", icon = "next", bg = "midnight", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "media", mode = "next"},
		},
	},
	{
		id = "builtin.media.previous",
		name = "Previous Track",
		description = "Return to the previous track",
		category = .Media,
		key = config.Key{
			label = "Prev", icon = "prev", bg = "midnight", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "media", mode = "prev"},
		},
	},
	{
		id = "builtin.media.now_playing",
		name = "Now Playing",
		description = "Show the active track title",
		category = .Media,
		key = config.Key{
			label = "{{media.title}}", icon = "music", bg = "violet", fg = "#FFFFFF", style = "title",
			action = config.Action{kind = "none"},
		},
	},
	{
		id = "builtin.audio.volume_up",
		name = "Volume Up",
		description = "Raise the default output volume",
		category = .Audio,
		key = config.Key{
			label = "Vol +", icon = "volume", bg = "ocean", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "volume", mode = "up"},
		},
	},
	{
		id = "builtin.audio.volume_down",
		name = "Volume Down",
		description = "Lower the default output volume",
		category = .Audio,
		key = config.Key{
			label = "Vol -", icon = "volume_down", bg = "ocean", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "volume", mode = "down"},
		},
	},
	{
		id = "builtin.audio.speaker_mute",
		name = "Speaker Mute",
		description = "Toggle the default output mute",
		category = .Audio,
		key = config.Key{
			label = "Sound", icon = "volume", bg = "amber", fg = "#FFFFFF", style = "icon",
			state_source = "speaker", label_on = "Muted", icon_on = "mute",
			bg_on = "crimson", fg_on = "#FFFFFF",
			action = config.Action{kind = "mute", target = "speaker"},
		},
	},
	{
		id = "builtin.audio.mic_mute",
		name = "Microphone Mute",
		description = "Toggle the default microphone",
		category = .Audio,
		key = config.Key{
			label = "Mic", icon = "mic", bg = "rose", fg = "#FFFFFF", style = "icon",
			state_source = "mic", label_on = "Muted", icon_on = "mic_off",
			bg_on = "crimson", fg_on = "#FFFFFF",
			action = config.Action{kind = "mute", target = "mic"},
		},
	},
	{
		id = "builtin.audio.push_to_talk",
		name = "Push to Talk",
		description = "Hold to unmute the microphone",
		category = .Audio,
		key = config.Key{
			label = "Talk", icon = "mic", bg = "plum", fg = "#FFFFFF", style = "icon_label",
			action = config.Action{kind = "ptt", target = "mic"},
		},
	},
	{
		id = "builtin.navigation.back",
		name = "Back",
		description = "Return to the previous page",
		category = .Navigation,
		key = config.Key{
			label = "Back", icon = "back", bg = "slate", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "back"},
		},
	},
	{
		id = "builtin.system.lock",
		name = "Lock Screen",
		description = "Lock the desktop session",
		category = .System,
		key = config.Key{
			label = "Lock", icon = "lock", bg = "graphite", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "command", command = config.COMMAND_LOCK},
		},
	},
	{
		id = "builtin.system.screensaver",
		name = "Screensaver",
		description = "Activate the desktop screensaver",
		category = .System,
		key = config.Key{
			label = "Screensaver", icon = "monitor", bg = "steel", fg = "#FFFFFF", style = "icon",
			action = config.Action{kind = "command", command = config.COMMAND_SCREENSAVER},
		},
	},
	{
		id = "builtin.utility.caps",
		name = "Caps Lock Indicator",
		description = "Light up while Caps Lock is active",
		category = .Utility,
		key = config.Key{
			label = "Caps", icon = "keyboard", bg = "forest", fg = "#FFFFFF", style = "icon",
			state_source = "caps", label_on = "Caps On", icon_on = "keyboard",
			bg_on = "emerald", fg_on = "#FFFFFF",
			action = config.Action{kind = "none"},
		},
	},
}

catalog :: proc() -> []Preset {
	return SET_PRESETS[:]
}

find :: proc(id: string) -> (^Preset, bool) {
	for &p in SET_PRESETS {
		if p.id == id { return &p, true }
	}
	return nil, false
}

category_name :: proc(c: Category) -> string {
	switch c {
	case .Media:      return "Media"
	case .Audio:      return "Audio"
	case .Navigation: return "Navigation"
	case .System:     return "System"
	case .Utility:    return "Utility"
	}
	return "Utility"
}

// instantiate returns a key that owns every string and nested slice. The
// catalog's Key is never handed directly to a live page.
instantiate :: proc(p: ^Preset, index: int) -> config.Key {
	out := config.clone_key(p.key)
	out.index = index
	return out
}

// validate is intentionally conservative: presets must not carry targets that
// can dangle, shell command states, images, or nested actions in this phase.
validate :: proc(p: ^Preset) -> (ok: bool, why: string) {
	if len(p.id) == 0 { return false, "empty id" }
	if len(p.name) == 0 { return false, "empty name" }
	if len(p.description) == 0 { return false, "empty description" }
	if len(p.key.label) == 0 { return false, "empty label" }
	if len(p.key.icon) == 0 { return false, "empty icon" }
	if len(p.key.bg) == 0 { return false, "empty background" }
	if len(p.key.fg) == 0 { return false, "empty foreground" }
	if len(p.key.style) == 0 { return false, "empty style" }
	if len(p.key.image) != 0 { return false, "presets cannot carry images" }
	if len(p.key.state_command) != 0 { return false, "presets cannot carry state commands" }
	if len(p.key.state_var) != 0 || len(p.key.state_value) != 0 { return false, "variable state is not a preset source" }
	if p.key.action.kind == "page" || p.key.action.kind == "profile" { return false, "page/profile targets are not portable" }
	if len(p.key.action.page_id) != 0 || len(p.key.action.profile_id) != 0 { return false, "dangling page/profile target" }
	if len(p.key.action.settings) != 0 || len(p.key.action.settings_json) != 0 || len(p.key.action.steps) != 0 {
		return false, "nested actions are not supported in presets yet"
	}
	if p.key.state_source == "command" { return false, "command state is not a preset source" }
	switch p.key.state_source {
	case "", "caps", "mic", "speaker", "media":
	case:
		return false, "unsupported state source"
	}
	switch p.key.action.kind {
	case "", "none", "command", "media", "volume", "mute", "ptt", "back":
	case:
		return false, "unsupported action kind"
	}
	return true, ""
}
