package main

import "core:fmt"
import "core:os"
import "starkad:triggers"

failures := 0
check :: proc(cond: bool, label: string) {
	if !cond { fmt.eprintln("FAIL:", label); failures += 1 }
}

main :: proc() {
	check(!triggers.var_changed("", "true", false), "startup snapshot is not a change")
	check(triggers.var_changed("false", "true", true), "false to true is a change")
	check(triggers.var_changed("true", "false", true), "true to false is a change")
	check(!triggers.var_changed("true", "true", true), "same value is not a change")

	check(triggers.condition_met("true", true, ""), "truthy condition")
	check(!triggers.condition_met("false", true, ""), "false is not truthy")
	check(triggers.condition_met("armed", true, "armed"), "equality condition")
	check(!triggers.condition_met("armed", true, "off"), "equality mismatch")
	check(!triggers.condition_met("", false, ""), "missing value fails condition")

	check(triggers.interval_due(10, 10), "interval boundary")
	check(!triggers.interval_due(9.9, 10), "interval not due")
	check(!triggers.interval_due(10, 0), "unarmed interval is not due")
	check(triggers.interval_next(5, 1000) == 6, "interval next")
	check(triggers.interval_next(5, 1) == 6, "interval minimum")

	if failures > 0 { fmt.eprintln(failures, "trigger test(s) failed"); os.exit(1) }
	fmt.println("trigger test: all checks passed")
}
