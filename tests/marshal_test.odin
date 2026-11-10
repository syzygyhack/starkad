package main

import "core:encoding/json"
import "core:fmt"
import "starkad:config"

main :: proc() {
	cfg := config.default_config()
	a := config.action_command("ls")
	d1, e1 := json.marshal(a)
	fmt.println("action err:", e1, "len:", len(d1))

	k := config.empty_key(0)
	d2, e2 := json.marshal(k)
	fmt.println("key err:", e2, "len:", len(d2))

	p := cfg.profiles[0].pages[0]
	d3, e3 := json.marshal(p)
	fmt.println("page err:", e3, "len:", len(d3))

	pr := cfg.profiles[0]
	d4, e4 := json.marshal(pr)
	fmt.println("profile err:", e4, "len:", len(d4))

	d5, e5 := json.marshal(cfg)
	fmt.println("config err:", e5, "len:", len(d5))
}
