// Pure trigger predicates. No App, SDL, config or process dependencies so the
// event semantics can be tested without hardware or timing flakiness.
package triggers

import "core:strings"

// condition_met is the equality/truthy rule used by non-variable events.
condition_met :: proc(value: string, has_value: bool, expected: string) -> bool {
	if len(expected) == 0 { return has_value && truthy(value) }
	return has_value && value == expected
}

truthy :: proc(value: string) -> bool {
	s := strings.to_lower(strings.trim_space(value), context.temp_allocator)
	if len(s) == 0 { return false }
	return s != "false" && s != "0" && s != "off" && s != "no" && s != "null" && s != "undefined"
}

// var_changed reports a value transition. An invalid previous snapshot is not a
// change: startup arming must not fire every variable trigger.
var_changed :: proc(previous, current: string, valid: bool) -> bool {
	return valid && previous != current
}

interval_due :: proc(now, next_fire: f64) -> bool {
	// Zero means "not armed"; a negative deadline is an explicitly due test
	// value and is allowed.
	return next_fire != 0 && now >= next_fire
}

interval_next :: proc(now: f64, interval_ms: int) -> f64 {
	ms := interval_ms
	if ms < 1000 { ms = 1000 }
	return now + f64(ms) / 1000.0
}
