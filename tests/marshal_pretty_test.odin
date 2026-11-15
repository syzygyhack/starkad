package main

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "starkad:config"

check :: proc(name: string, err: json.Marshal_Error, data: []u8) {
	if err != nil || len(data) == 0 {
		fmt.eprintln("FAIL:", name, err, "len", len(data))
		os.exit(1)
	}
}

main :: proc() {
	cfg := config.default_config()
	d, e := json.marshal(cfg, json.Marshal_Options{pretty = true, use_spaces = true})
	check("pretty", e, d); fmt.println("pretty err:", e, "len:", len(d)); if e == nil { fmt.println(string(d)[:200]) }
}
