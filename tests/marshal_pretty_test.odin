package main

import "core:encoding/json"
import "core:fmt"
import "starkad:config"

main :: proc() {
	cfg := config.default_config()
	d, e := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
	fmt.println("pretty err:", e, "len:", len(d))
	if e == nil { fmt.println(string(d)[:200]) }
}
