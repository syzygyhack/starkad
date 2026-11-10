package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import "starkad:dbus"
import "starkad:mpris"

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

wait_player :: proc() -> (string, bool) {
	for _ in 0 ..< 150 {
		_ = mpris.pump()
		if mpris.player_count() > 0 {
			p := mpris.player_at(0)
			if len(p.name) > 0 {
				return strings.clone(p.name), true
			}
		}
		time.sleep(20 * time.Millisecond)
	}
	return "", false
}

wait_props :: proc() -> (string, string, bool) {
	for _ in 0 ..< 150 {
		_ = mpris.pump()
		if mpris.player_count() > 0 {
			p := mpris.player_at(0)
			if len(p.status) > 0 && len(p.title) > 0 {
				return strings.clone(p.status), strings.clone(p.title), true
			}
		}
		time.sleep(20 * time.Millisecond)
	}
	return "", "", false
}

wait_status :: proc(want: string) -> (string, bool) {
	for _ in 0 ..< 150 {
		_ = mpris.pump()
		if mpris.player_count() > 0 {
			p := mpris.player_at(0)
			if p.status == want {
				return strings.clone(p.status), true
			}
		}
		time.sleep(20 * time.Millisecond)
	}
	return "", false
}

wait_title :: proc(want: string) -> (string, bool) {
	for _ in 0 ..< 150 {
		_ = mpris.pump()
		if mpris.player_count() > 0 {
			p := mpris.player_at(0)
			if p.title == want {
				return strings.clone(p.title), true
			}
		}
		time.sleep(20 * time.Millisecond)
	}
	return "", false
}

main :: proc() {
	if !dbus.available() {
		fmt.println("mpris fake-player test: SKIP (libdbus-1 unavailable)")
		return
	}
	if !mpris.init() {
		fmt.println("mpris fake-player test: FAIL (cannot connect to private session bus)")
		os.exit(1)
	}

	name, found := wait_player()
	check(found, "tracked fake MPRIS player")
	check(strings.has_prefix(name, "org.mpris.MediaPlayer2."), "player prefix preserved")
	check(strings.has_suffix(name, ".instance1"), "instance suffix preserved")
	defer delete(name)

	status, title, props_ok := wait_props()
	check(props_ok, "PlaybackStatus and Metadata readable")
	check(status == "Paused" || status == "Playing", "PlaybackStatus tracked")
	check(title == "Fake Track", "Metadata title tracked")

	picked := mpris.pick("instance1", "")
	check(picked == name, "pick keeps the requested instance")
	delete(picked)

	cached_status := mpris.status(name)
	check(len(cached_status) > 0, "status lookup returns tracked state")
	delete(cached_status)

	ok := mpris.control_player(name, "play_pause")
	check(ok, "PlayPause direct method call")
	if new_status, playing := wait_status("Playing"); playing {
		check(true, "PropertiesChanged updated PlaybackStatus")
		delete(new_status)
	} else {
		check(false, "PropertiesChanged updated PlaybackStatus")
	}

	ok = mpris.control_player(name, "next")
	check(ok, "Next direct method call")
	if new_title, next_ok := wait_title("Next Track"); next_ok {
		check(true, "PropertiesChanged updated Metadata")
		delete(new_title)
	} else {
		check(false, "PropertiesChanged updated Metadata")
	}

	ok = mpris.control_player(name, "stop")
	check(ok, "Stop direct method call")
	if stopped, stop_ok := wait_status("Stopped"); stop_ok {
		check(true, "Stop updated PlaybackStatus")
		delete(stopped)
	} else {
		check(false, "Stop updated PlaybackStatus")
	}

	ok = mpris.control_player(name, "play")
	check(ok, "Play direct method call")
	if played, play_ok := wait_status("Playing"); play_ok {
		check(true, "Play updated PlaybackStatus")
		delete(played)
	} else {
		check(false, "Play updated PlaybackStatus")
	}

	ok = mpris.control_player(name, "pause")
	check(ok, "Pause direct method call")
	if paused, pause_ok := wait_status("Paused"); pause_ok {
		check(true, "Pause updated PlaybackStatus")
		delete(paused)
	} else {
		check(false, "Pause updated PlaybackStatus")
	}

	ok = mpris.control_player(name, "prev")
	check(ok, "Previous direct method call")
	if previous_title, prev_ok := wait_title("Previous Track"); prev_ok {
		check(true, "Previous updated Metadata")
		delete(previous_title)
	} else {
		check(false, "Previous updated Metadata")
	}

	ok = dbus.call_void(name, "/org/mpris/MediaPlayer2", "org.starkad.Test", "Quit", 1000)
	check(ok, "fake player accepted Quit")

	removed := false
	for _ in 0 ..< 150 {
		_ = mpris.pump()
		if mpris.player_count() == 0 {
			removed = true
			break
		}
		time.sleep(20 * time.Millisecond)
	}
	check(removed, "NameOwnerChanged removed the player")

	delete(status)
	delete(title)
	mpris.shutdown()
	dbus.shutdown()

	fmt.println("mpris fake-player test:", pass, "passed,", fail, "failed")
	if fail > 0 { os.exit(1) }
}
