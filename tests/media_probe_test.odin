package main

import "core:fmt"
import "starkad:actions"

main :: proc() {
	prefer := ""
	p, ok := actions.media_probe(prefer)
	fmt.println("probe auto ->", ok ? p : "<none>")

}
