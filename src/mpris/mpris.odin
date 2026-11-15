// Native MPRIS backend on top of the runtime-loaded D-Bus layer.
//
// Players are discovered by the org.mpris.MediaPlayer2. prefix and tracked via
// NameOwnerChanged/PropertiesChanged. The full well-known name (including the
// instance suffix) is preserved so two instances of the same player remain
// distinct.
package mpris

import "core:c"
import "core:strings"
import "core:time"
import "starkad:dbus"

PLAYER_PREFIX :: "org.mpris.MediaPlayer2."
PLAYER_PATH :: "/org/mpris/MediaPlayer2"
PLAYER_INTERFACE :: "org.mpris.MediaPlayer2.Player"

Player :: struct {
	name:        string, // well-known name, e.g. org.mpris.MediaPlayer2.vlc.instance2
	owner:       string, // bus-unique owner used to correlate PropertiesChanged
	status:      string, // PlaybackStatus
	title:       string,
	artist:      string,
	album:       string,
	trackid:     string,
	length_us:   i64,
	position_us: i64,
	position_at: time.Time,
	needs_refresh: bool,
	refresh_after: f64,
}

@(private)
players: [dynamic]Player
@(private)
players_ready: bool
@(private)
initialized: bool
@(private)
tracked_generation: u64

@(private)
name_owner_rule :: "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0namespace='org.mpris.MediaPlayer2'"
@(private)
properties_rule :: "type='signal',interface='org.freedesktop.DBus.Properties',member='PropertiesChanged',path='/org/mpris/MediaPlayer2',arg0='org.mpris.MediaPlayer2.Player'"
@(private)
seeked_rule :: "type='signal',interface='org.mpris.MediaPlayer2.Player',member='Seeked',path='/org/mpris/MediaPlayer2'"

@(private)
now_seconds :: proc() -> f64 {
	return f64(time.time_to_unix_nano(time.now())) / 1_000_000_000.0
}

@(private)
clear_metadata :: proc(player: ^Player) {
	delete(player.title)
	delete(player.artist)
	delete(player.album)
	delete(player.trackid)
	player.title = ""
	player.artist = ""
	player.album = ""
	player.trackid = ""
	player.length_us = 0
}

@(private)
clear_player :: proc(player: ^Player) {
	delete(player.name)
	delete(player.owner)
	delete(player.status)
	clear_metadata(player)
	player.position_us = 0
	player.position_at = time.Time{}
}

@(private)
clear_players :: proc() {
	if !players_ready { return }
	for &p in players {
		clear_player(&p)
	}
	delete(players)
	players = nil
	players_ready = false
}

@(private)
set_string :: proc(field: ^string, value: string) {
	delete(field^)
	field^ = value
}

@(private)
find_by_name :: proc(name: string) -> ^Player {
	for &p in players {
		if p.name == name { return &p }
	}
	return nil
}

@(private)
find_by_owner :: proc(owner: string) -> ^Player {
	for &p in players {
		if p.owner == owner { return &p }
	}
	return nil
}

@(private)
has_player_prefix :: proc(name: string) -> bool {
	return strings.has_prefix(name, PLAYER_PREFIX) && len(name) > len(PLAYER_PREFIX)
}

@(private)
parse_string_array :: proc(iter: ^dbus.DBus_Message_Iter) -> string {
	if dbus.iter_arg_type(iter) != dbus.DBUS_TYPE_ARRAY { return "" }
	array, _ := dbus.iter_recurse(iter)
	parts: [dynamic]string
	for {
		if dbus.iter_arg_type(&array) != dbus.DBUS_TYPE_STRING { break }
		s, ok := dbus.iter_get_string(&array)
		if ok && len(s) > 0 { append(&parts, s) }
		if !dbus.iter_next(&array) { break }
	}
	if len(parts) == 0 {
		delete(parts)
		return ""
	}
	joined, _ := strings.join(parts[:], ", ")
	for s in parts { delete(s) }
	delete(parts)
	return joined
}

@(private)
apply_metadata_value :: proc(player: ^Player, key: string, iter: ^dbus.DBus_Message_Iter) {
	t := dbus.iter_arg_type(iter)
	switch key {
	case "xesam:title":
		if t == dbus.DBUS_TYPE_STRING {
			if s, ok := dbus.iter_get_string(iter); ok { set_string(&player.title, s) }
		}
	case "xesam:album":
		if t == dbus.DBUS_TYPE_STRING {
			if s, ok := dbus.iter_get_string(iter); ok { set_string(&player.album, s) }
		}
	case "xesam:artist":
		if t == dbus.DBUS_TYPE_ARRAY {
			set_string(&player.artist, parse_string_array(iter))
		}
	case "mpris:trackid":
		if t == dbus.DBUS_TYPE_OBJECT_PATH || t == dbus.DBUS_TYPE_STRING {
			if s, ok := dbus.iter_get_string(iter); ok { set_string(&player.trackid, s) }
		}
	case "mpris:length":
		if v, ok := dbus.iter_get_i64(iter); ok { player.length_us = v }
	}
}

@(private)
parse_metadata :: proc(player: ^Player, iter: ^dbus.DBus_Message_Iter) {
	if dbus.iter_arg_type(iter) != dbus.DBUS_TYPE_ARRAY { return }
	clear_metadata(player)
	dict, _ := dbus.iter_recurse(iter)
	for {
		if dbus.iter_arg_type(&dict) != dbus.DBUS_TYPE_DICT_ENTRY { break }
		entry, _ := dbus.iter_recurse(&dict)
		key, key_ok := dbus.iter_get_string(&entry)
		if key_ok && dbus.iter_next(&entry) && dbus.iter_arg_type(&entry) == dbus.DBUS_TYPE_VARIANT {
			value, _ := dbus.iter_recurse(&entry)
			apply_metadata_value(player, key, &value)
		}
		if key_ok { delete(key) }
		if !dbus.iter_next(&dict) { break }
	}
}

@(private)
apply_player_property :: proc(player: ^Player, key: string, iter: ^dbus.DBus_Message_Iter) {
	switch key {
	case "PlaybackStatus":
		if dbus.iter_arg_type(iter) == dbus.DBUS_TYPE_STRING {
			if s, ok := dbus.iter_get_string(iter); ok { set_string(&player.status, s) }
		}
	case "Metadata":
		parse_metadata(player, iter)
	case "Position":
		if v, ok := dbus.iter_get_i64(iter); ok {
			player.position_us = v
			player.position_at = time.now()
		}
	}
}

@(private)
parse_properties_changed :: proc(message: dbus.DBus_Message) {
	iter, ok := dbus.iter_init(message)
	if !ok { return }

	iface, iface_ok := dbus.iter_get_string(&iter)
	if !iface_ok { return }
	defer delete(iface)
	if iface != PLAYER_INTERFACE { return }

	if !dbus.iter_next(&iter) || dbus.iter_arg_type(&iter) != dbus.DBUS_TYPE_ARRAY { return }

	owner := dbus.message_sender(message)
	player := find_by_owner(owner)
	if player == nil { return }

	dict, _ := dbus.iter_recurse(&iter)
	for {
		if dbus.iter_arg_type(&dict) != dbus.DBUS_TYPE_DICT_ENTRY { break }
		entry, _ := dbus.iter_recurse(&dict)
		key, key_ok := dbus.iter_get_string(&entry)
		if key_ok && dbus.iter_next(&entry) && dbus.iter_arg_type(&entry) == dbus.DBUS_TYPE_VARIANT {
			value, _ := dbus.iter_recurse(&entry)
			apply_player_property(player, key, &value)
		}
		if key_ok { delete(key) }
		if !dbus.iter_next(&dict) { break }
	}

	if !dbus.iter_next(&iter) || dbus.iter_arg_type(&iter) != dbus.DBUS_TYPE_ARRAY { return }
	invalidated, _ := dbus.iter_recurse(&iter)
	for {
		if dbus.iter_arg_type(&invalidated) != dbus.DBUS_TYPE_STRING { break }
		prop, prop_ok := dbus.iter_get_string(&invalidated)
		if prop_ok {
			if prop == "Metadata" {
				clear_metadata(player)
				player.needs_refresh = true
			} else if prop == "PlaybackStatus" {
				set_string(&player.status, "")
				player.needs_refresh = true
			} else if prop == "Position" {
				player.needs_refresh = true
			}
			delete(prop)
		}
		if !dbus.iter_next(&invalidated) { break }
	}
}

@(private)
query_player_properties :: proc(player: ^Player) -> bool {
	if len(player.name) == 0 { return false }
	ok := false
	if s, status_ok := dbus.get_property_string(player.name, PLAYER_PATH, PLAYER_INTERFACE, "PlaybackStatus", 50); status_ok {
		set_string(&player.status, s)
		ok = true
	}
	if reply, metadata_ok := dbus.get_property(player.name, PLAYER_PATH, PLAYER_INTERFACE, "Metadata", 50); metadata_ok {
		if dbus.message_type(reply) != c.int(dbus.DBus_Message_Type.ERROR) {
			iter, iter_ok := dbus.iter_init(reply)
			if iter_ok && dbus.iter_arg_type(&iter) == dbus.DBUS_TYPE_VARIANT {
				value, _ := dbus.iter_recurse(&iter)
				parse_metadata(player, &value)
				ok = true
			}
		}
		dbus.message_unref(reply)
	}
	// Position is optional: some players do not implement it. A failed
	// position query must not force an endless metadata refresh loop.
	if reply, position_ok := dbus.get_property(player.name, PLAYER_PATH, PLAYER_INTERFACE, "Position", 50); position_ok {
		if dbus.message_type(reply) != c.int(dbus.DBus_Message_Type.ERROR) {
			iter, iter_ok := dbus.iter_init(reply)
			if iter_ok && dbus.iter_arg_type(&iter) == dbus.DBUS_TYPE_VARIANT {
				value, _ := dbus.iter_recurse(&iter)
				if v, v_ok := dbus.iter_get_i64(&value); v_ok {
					player.position_us = v
					player.position_at = time.now()
				}
			}
		}
		dbus.message_unref(reply)
	}
	return ok
}

@(private)
add_or_update_player :: proc(name, owner: string) {
	if !players_ready {
		players = make([dynamic]Player, 0)
		players_ready = true
	}
	if existing := find_by_name(name); existing != nil {
		if existing.owner != owner {
			set_string(&existing.owner, strings.clone(owner))
			set_string(&existing.status, "")
			clear_metadata(existing)
			existing.needs_refresh = true
			existing.refresh_after = 0
		}
		return
	}
	append(&players, Player{
		name = strings.clone(name),
		owner = strings.clone(owner),
		needs_refresh = true,
		refresh_after = 0,
	})
}

@(private)
remove_player :: proc(name: string) {
	for i := 0; i < len(players); i += 1 {
		if players[i].name == name {
			clear_player(&players[i])
			ordered_remove(&players, i)
			return
		}
	}
}

@(private)
parse_name_owner_changed :: proc(message: dbus.DBus_Message) {
	iter, ok := dbus.iter_init(message)
	if !ok { return }
	name, name_ok := dbus.iter_get_string(&iter)
	if !name_ok { return }
	defer delete(name)
	if !dbus.iter_next(&iter) { return }
	old_owner, ok_old := dbus.iter_get_string(&iter)
	if !ok_old { return }
	defer delete(old_owner)
	if !dbus.iter_next(&iter) { return }
	new_owner, ok_new := dbus.iter_get_string(&iter)
	if !ok_new { return }
	defer delete(new_owner)

	if !has_player_prefix(name) { return }
	if len(new_owner) > 0 {
		add_or_update_player(name, new_owner)
	} else if len(old_owner) > 0 {
		remove_player(name)
	}
}

@(private)
parse_seeked :: proc(message: dbus.DBus_Message) {
	iter, ok := dbus.iter_init(message)
	if !ok { return }
	position, position_ok := dbus.iter_get_i64(&iter)
	if !position_ok { return }
	owner := dbus.message_sender(message)
	player := find_by_owner(owner)
	if player == nil { return }
	player.position_us = position
	player.position_at = time.now()
}

@(private)
on_signal :: proc(message: dbus.DBus_Message, user_data: rawptr) -> bool {
	iface := dbus.message_interface(message)
	member := dbus.message_member(message)
	if iface == "org.freedesktop.DBus" && member == "NameOwnerChanged" {
		if dbus.message_sender(message) != "org.freedesktop.DBus" { return false }
		parse_name_owner_changed(message)
		return true
	}
	if iface == "org.freedesktop.DBus.Properties" && member == "PropertiesChanged" {
		parse_properties_changed(message)
		return true
	}
	if iface == PLAYER_INTERFACE && member == "Seeked" {
		parse_seeked(message)
		return true
	}
	return false
}

@(private)
scan_players :: proc() {
	names, ok := dbus.list_names()
	if !ok { return }
	defer {
		for n in names { delete(n) }
		delete(names)
	}
	for name in names {
		if !has_player_prefix(name) { continue }
		if owner, owner_ok := dbus.get_name_owner(name); owner_ok {
			add_or_update_player(name, owner)
			delete(owner)
		}
	}
}

@(private)
ensure_tracking :: proc() -> bool {
	if !dbus.connected() { return false }
	generation := dbus.generation()
	if initialized && generation == tracked_generation { return true }

	clear_players()
	_ = dbus.add_signal_listener("org.freedesktop.DBus", "NameOwnerChanged", "", on_signal)
	_ = dbus.add_signal_listener("org.freedesktop.DBus.Properties", "PropertiesChanged", PLAYER_PATH, on_signal)
	_ = dbus.add_signal_listener(PLAYER_INTERFACE, "Seeked", PLAYER_PATH, on_signal)
	_ = dbus.add_match(name_owner_rule)
	_ = dbus.add_match(properties_rule)
	_ = dbus.add_match(seeked_rule)

	initialized = true
	tracked_generation = generation
	scan_players()
	return true
}

// init establishes the session bus, installs MPRIS matches and performs the
// initial player scan. It is safe to call repeatedly.
init :: proc() -> bool {
	if !dbus.available() { return false }
	if !dbus.pump() { return false }
	return ensure_tracking()
}

// pump advances the D-Bus dispatcher and keeps MPRIS tracking registered.
pump :: proc() -> bool {
	if !dbus.available() { return false }
	if !dbus.pump() { return false }
	if !ensure_tracking() { return false }
	_ = dbus.pump()
	now := now_seconds()
	for i in 0 ..< len(players) {
		if players[i].needs_refresh && now >= players[i].refresh_after {
			if query_player_properties(&players[i]) {
				players[i].needs_refresh = false
				players[i].refresh_after = 0
			} else {
				players[i].refresh_after = now + 5.0
			}
		}
	}
	return true
}

// shutdown releases the tracked-player list. The shared bus connection is
// closed separately by dbus.shutdown().
shutdown :: proc() {
	clear_players()
	initialized = false
	tracked_generation = 0
}

@(private)
ensure_ready :: proc() -> bool {
	if !dbus.available() { return false }
	if !dbus.connected() {
		if !dbus.pump() { return false }
	}
	if !ensure_tracking() { return false }
	now := now_seconds()
	for i in 0 ..< len(players) {
		if players[i].needs_refresh && now >= players[i].refresh_after {
			if query_player_properties(&players[i]) {
				players[i].needs_refresh = false
				players[i].refresh_after = 0
			} else {
				players[i].refresh_after = now + 5.0
			}
		}
	}
	return true
}

// active reports whether native MPRIS tracking is live on the session bus.
active :: proc() -> bool {
	return initialized && dbus.connected()
}

// now_playing returns the preferred player: the first playing player, then the
// first tracked player. String fields are borrowed like player_at.
now_playing :: proc() -> (Player, bool) {
	_ = ensure_ready()
	if len(players) == 0 { return Player{}, false }
	for p in players {
		if p.status == "Playing" { return p, true }
	}
	return players[0], true
}

// player_count returns the number of tracked MPRIS players.
player_count :: proc() -> int {
	_ = ensure_ready()
	return len(players)
}

// player_at returns a copy of a tracked player. String fields are borrowed and
// remain valid until the next bus disconnect or shutdown.
player_at :: proc(index: int) -> Player {
	if index < 0 || index >= len(players) { return Player{} }
	return players[index]
}

// pick selects a destination using the same policy as the old CLI path:
// explicit pin, then a playing player, then the last player we commanded, then
// the first known player. The returned name is owned by the caller.
pick :: proc(prefer, cached: string) -> string {
	if !ensure_ready() { return "" }
	if len(players) == 0 { return "" }

	pin := strings.to_lower(prefer)
	defer delete(pin)
	if len(pin) > 0 {
		for &p in players {
			if strings.contains(strings.to_lower(p.name), pin) {
				return strings.clone(p.name)
			}
		}
	}
	for &p in players {
		if p.status == "Playing" {
			return strings.clone(p.name)
		}
	}
	if len(cached) > 0 {
		for &p in players {
			if strings.contains(p.name, cached) {
				return strings.clone(p.name)
			}
		}
	}
	return strings.clone(players[0].name)
}

// status returns the cached PlaybackStatus for a destination, querying it once
// if the player was not tracked. The returned string is owned by the caller.
status :: proc(name: string) -> string {
	if len(name) == 0 { return "" }
	_ = ensure_ready()
	if player := find_by_name(name); player != nil && len(player.status) > 0 {
		return strings.clone(player.status)
	}
	if s, ok := dbus.get_property_string(name, PLAYER_PATH, PLAYER_INTERFACE, "PlaybackStatus", 200); ok {
		return s
	}
	return ""
}

// control_player sends a direct MPRIS method call. Play/Pause/Next/Previous/
// Stop are all direct Player interface methods; no shell process is involved.
control_player :: proc(name, mode: string) -> bool {
	if len(name) == 0 { return false }
	method := ""
	switch mode {
	case "play_pause": method = "PlayPause"
	case "play":       method = "Play"
	case "pause":      method = "Pause"
	case "next":       method = "Next"
	case "prev", "previous": method = "Previous"
	case "stop":       method = "Stop"
	}
	if len(method) == 0 { return false }
	return dbus.call_void(name, PLAYER_PATH, PLAYER_INTERFACE, method, 1500)
}
