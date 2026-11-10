package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "starkad:config"

// Verifies that multi actions with nested steps and delays survive the JSON
// round trip the editor uses for persistence.
main :: proc() {
	cfg := config.default_config()
	prof := &cfg.profiles[0]
	page := &prof.pages[0]
	key := &page.keys[0]
	key.action = config.action_multi()
	key.action.steps = make([]config.Action, 3)
	key.action.steps[0] = config.action_command("notify-send hello")
	key.action.steps[0].delay_ms = 0
	key.action.steps[1] = config.action_hotkey("ctrl+shift+t")
	key.action.steps[1].delay_ms = 250
	key.action.steps[2] = config.action_text("typed text")
	key.action.steps[2].delay_ms = 500

	data, err := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
	if err != nil {
		fmt.eprintln("FAIL marshal:", err)
		os.exit(1)
	}
	defer delete(data)

	back: config.Config
	if uerr := json.unmarshal(data, &back); uerr != nil {
		fmt.eprintln("FAIL unmarshal:", uerr)
		os.exit(1)
	}
	a := back.profiles[0].pages[0].keys[0].action
	if a.kind != "multi" || len(a.steps) != 3 {
		fmt.eprintln("FAIL kind/steps:", a.kind, len(a.steps))
		os.exit(1)
	}
	if a.steps[0].kind != "command" || a.steps[0].command != "notify-send hello" {
		fmt.eprintln("FAIL step0:", a.steps[0])
		os.exit(1)
	}
	if a.steps[1].delay_ms != 250 || a.steps[1].hotkey != "ctrl+shift+t" {
		fmt.eprintln("FAIL step1:", a.steps[1])
		os.exit(1)
	}
	if a.steps[2].text != "typed text" || a.steps[2].delay_ms != 500 {
		fmt.eprintln("FAIL step2:", a.steps[2])
		os.exit(1)
	}
	if !strings.contains(string(data), "\"steps\"") {
		fmt.eprintln("FAIL steps not serialized")
		os.exit(1)
	}
	fmt.println("multi config round-trip OK (3 steps, delays preserved)")
}
