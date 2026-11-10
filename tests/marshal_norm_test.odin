package main

import "core:encoding/json"
import "core:fmt"
import "starkad:config"

main :: proc() {
	cfg := config.default_config()
	config.normalize_config(&cfg)
	d, e := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
	fmt.println("normalized pretty err:", e, "len:", len(d))
	fmt.println("save:", config.save_config(&cfg))
}
