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
	a := config.action_command("ls")
	d1, e1 := json.marshal(a)
	check("action", e1, d1); fmt.println("action err:", e1, "len:", len(d1))

	k := config.empty_key(0)
	d2, e2 := json.marshal(k)
	check("key", e2, d2); fmt.println("key err:", e2, "len:", len(d2))

	p := cfg.profiles[0].pages[0]
	d3, e3 := json.marshal(p)
	check("page", e3, d3); fmt.println("page err:", e3, "len:", len(d3))

	pr := cfg.profiles[0]
	d4, e4 := json.marshal(pr)
	check("profile", e4, d4); fmt.println("profile err:", e4, "len:", len(d4))

	d5, e5 := json.marshal(cfg)
	check("config", e5, d5); fmt.println("config err:", e5, "len:", len(d5))
}
