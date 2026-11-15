package main

import "core:fmt"
import "core:os"
import "core:strings"
import "starkad:config"

main :: proc() {
	// Always isolate this probe. Honouring the caller's XDG_CONFIG_HOME would
	// overwrite the user's daily configuration when the test is run directly.
	test_home := fmt.tprintf("/tmp/starkad-config-test-%d", os.get_pid())
	_ = os.remove_all(test_home)
	_ = os.set_env("XDG_CONFIG_HOME", test_home)
	defer os.remove_all(test_home)
	_ = os.make_directory_all(test_home)
	cfg, ok := config.load_config()
	fmt.println("loaded:", ok, "profiles:", len(cfg.profiles), "pages:", len(cfg.profiles[0].pages))
	fmt.println("config path:", config.config_path())
	p := config.find_page(&cfg.profiles[0], "main")
	fmt.println("main keys:", len(p.keys), "key0:", p.keys[0].label, p.keys[0].action.kind, p.keys[0].action.command)
	k := config.find_key(p, 11)
	fmt.println("key11:", k.label, k.action.kind, k.action.plugin_id)
	cfg.variables = []config.Variable{{name = "roundtrip", value = "yes"}}
	p.keys[0].state_var = "roundtrip"
	p.keys[0].state_value = "yes"
	p.keys[0].steps = make([]config.Key_Step, 2)
	p.keys[0].steps[0] = config.empty_step()
	p.keys[0].steps[0].label = "one"
	p.keys[0].steps[0].action = config.action_command("true")
	p.keys[0].steps[1] = config.empty_step()
	p.keys[0].steps[1].label = "two"
	p.keys[0].steps[1].action = config.action_media("play_pause")
	cfg.triggers = make([]config.Trigger, 1)
	cfg.triggers[0] = config.Trigger{
		id = "trigger-test", name = "Test", enabled = true, event = "var_change",
		variable = "mic.muted", value = "true",
		actions = make([]config.Action, 1),
	}
	cfg.triggers[0].actions[0] = config.action_command("true")
	cfg.settings.screensaver_mode = "video"
	cfg.settings.screensaver_align = "bezel"
	saved := config.save_config(&cfg)
	if !saved {
		fmt.eprintln("FAIL config save")
		os.exit(1)
	}
	back, ok2 := config.load_config()
	if !ok2 || len(back.variables) != 1 || back.variables[0].name != "roundtrip" || back.variables[0].value != "yes" {
		fmt.eprintln("FAIL variable round-trip")
		os.exit(1)
	}
	if back.profiles[0].pages[0].keys[0].state_var != "roundtrip" {
		fmt.eprintln("FAIL state_var round-trip")
		os.exit(1)
	}
	if back.settings.screensaver_mode != "video" {
		fmt.eprintln("FAIL video screensaver mode round-trip")
		os.exit(1)
	}
	if back.settings.screensaver_align != "bezel" {
		fmt.eprintln("FAIL bezel alignment round-trip")
		os.exit(1)
	}
	if len(back.profiles[0].pages[0].keys[0].steps) != 2 || back.profiles[0].pages[0].keys[0].steps[1].action.kind != "media" {
		fmt.eprintln("FAIL key steps round-trip")
		os.exit(1)
	}
	if len(back.triggers) != 1 || back.triggers[0].event != "var_change" || back.triggers[0].actions[0].kind != "command" {
		fmt.eprintln("FAIL triggers round-trip")
		os.exit(1)
	}
	fmt.println("saved:", saved)

	// A rejected file must be backed up and reset only through the explicit path.
	path := config.config_path()
	if err := os.write_entire_file_from_string(path, "{\n"); err != nil {
		fmt.eprintln("FAIL could not write malformed config")
		os.exit(1)
	}
	_, ok3 := config.load_config()
	if ok3 {
		fmt.eprintln("FAIL malformed config was accepted")
		os.exit(1)
	}
	entries, _ := os.read_directory_by_path(config.config_dir(), -1, context.allocator)
	found_backup := false
	for e in entries { if strings.has_prefix(e.name, "config.json.invalid.") { found_backup = true } }
	if !found_backup {
		fmt.eprintln("FAIL malformed config was not backed up")
		os.exit(1)
	}
	if !config.reset_config() {
		fmt.eprintln("FAIL explicit config reset")
		os.exit(1)
	}
	_, ok4 := config.load_config()
	if !ok4 {
		fmt.eprintln("FAIL reset config does not load")
		os.exit(1)
	}
	fmt.println("config recovery: malformed backup and reset passed")
}
