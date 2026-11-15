package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "starkad:config"

main :: proc() {
	// Never let a probe write the user's live configuration.
	tmp := fmt.tprintf("/tmp/starkad-marshal-norm-%d", os.get_pid())
	_ = os.remove_all(tmp)
	_ = os.set_env("XDG_CONFIG_HOME", tmp)
	defer os.remove_all(tmp)
	_ = os.make_directory_all(tmp)
	cfg := config.default_config()
	config.normalize_config(&cfg)
	d, e := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
	fmt.println("normalized pretty err:", e, "len:", len(d))
	if !config.save_config(&cfg) {
		fmt.eprintln("FAIL: save_config returned false")
		os.exit(1)
	}
	fmt.println("save: ok")
}
