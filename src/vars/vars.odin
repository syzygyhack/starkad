// Pure variable registry and {{name}} interpolation.
// No App, SDL, or config dependencies so it can be tested in isolation.
package vars

import "core:mem"
import "core:sort"
import "core:strings"

Owner :: enum u8 {
	Builtin,
	Custom,
}

// Set_Result distinguishes "nothing changed" from a rejected write. Callers must
// not report an unchanged value as an error.
Set_Result :: enum u8 {
	Changed,
	Unchanged,
	Protected,
	Invalid,
}

Entry :: struct {
	value: string, // owned by the registry
	owner: Owner,
}

Registry :: struct {
	entries:    map[string]Entry, // keys owned by the registry
	generation: u64,
	allocator:  mem.Allocator,
}

init :: proc(r: ^Registry, allocator := context.allocator) {
	r.allocator = allocator
	r.entries = make(map[string]Entry, allocator)
	r.generation = 0
}

destroy :: proc(r: ^Registry) {
	if r.entries == nil { return }
	// Map keys are owned strings, but the map's internal storage does not own
	// them. Collect them first so deleting the map cannot invalidate iteration.
	names := make([dynamic]string, 0, len(r.entries), r.allocator)
	for name in r.entries { append(&names, name) }
	for name in names {
		if entry, ok := r.entries[name]; ok {
			delete(entry.value, r.allocator)
			delete(name, r.allocator)
		}
	}
	delete(names)
	delete(r.entries)
	r.entries = nil
	r.generation = 0
}

valid_name :: proc(name: string) -> bool {
	if len(name) == 0 { return false }
	for c in name {
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.' {
			continue
		}
		return false
	}
	return true
}

// env_name maps a variable name to the STARKAD_VAR_* suffix. Dots and other
// punctuation become underscores, and names are upper-cased. Callers must
// handle normalized-name collisions deterministically.
env_name :: proc(name: string, allocator := context.temp_allocator) -> string {
	out := strings.builder_make(allocator)
	for c in name {
		ch := c
		if ch >= 'a' && ch <= 'z' { ch -= 32 }
		if (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') {
			strings.write_byte(&out, u8(ch))
		} else {
			strings.write_byte(&out, '_')
		}
	}
	return strings.to_string(out)
}

truthy :: proc(value: string) -> bool {
	s := strings.to_lower(strings.trim_space(value), context.temp_allocator)
	if len(s) == 0 { return false }
	if s == "false" || s == "0" || s == "off" || s == "no" || s == "null" || s == "undefined" {
		return false
	}
	return true
}

// build_env returns base with every inherited STARKAD_VAR_* removed and the
// registry emitted deterministically. Built-ins win normalized-name collisions.
build_env :: proc(base: []string, r: ^Registry, allocator := context.temp_allocator) -> []string {
	out := make([dynamic]string, 0, len(base) + (r != nil ? len(r.entries) : 0), allocator)
	for s in base {
		if !strings.has_prefix(s, "STARKAD_VAR_") { append(&out, s) }
	}
	if r == nil || len(r.entries) == 0 { return out[:] }
	names := make([dynamic]string, 0, len(r.entries), allocator)
	defer delete(names)
	for name in r.entries { append(&names, name) }
	sort.bubble_sort_proc(names[:], proc(a, b: string) -> int {
		if a < b { return -1 }
		if a > b { return 1 }
		return 0
	})
	ordered := make([dynamic]string, 0, len(names), allocator)
	defer delete(ordered)
	for name in names { if r.entries[name].owner == .Builtin { append(&ordered, name) } }
	for name in names { if r.entries[name].owner != .Builtin { append(&ordered, name) } }
	seen := make(map[string]bool)
	defer delete(seen)
	suffixes := make([dynamic]string, 0, len(ordered), allocator)
	defer {
		for suffix in suffixes { delete(suffix, allocator) }
		delete(suffixes)
	}
	for name in ordered {
		entry, ok := r.entries[name]
		if !ok { continue }
		suffix := env_name(name, allocator)
		append(&suffixes, suffix)
		if suffix in seen { continue }
		seen[suffix] = true
		b := strings.builder_make(allocator)
		strings.write_string(&b, "STARKAD_VAR_")
		strings.write_string(&b, suffix)
		strings.write_byte(&b, '=')
		strings.write_string(&b, entry.value)
		append(&out, strings.to_string(b))
	}
	return out[:]
}

get :: proc(r: ^Registry, name: string) -> (string, bool) {
	if r == nil { return "", false }
	entry, ok := r.entries[name]
	return entry.value, ok
}

// set clones the value. Built-in writes take ownership of a colliding custom
// entry; custom writes can never overwrite a built-in.
set :: proc(r: ^Registry, name, value: string, owner: Owner = .Custom) -> Set_Result {
	if r == nil || !valid_name(name) { return .Invalid }
	if entry, ok := r.entries[name]; ok {
		if entry.owner == .Builtin && owner == .Custom { return .Protected }
		owner_changed := entry.owner != owner
		if entry.value == value && !owner_changed { return .Unchanged }
		delete(entry.value, r.allocator)
		entry.value = strings.clone(value, r.allocator)
		entry.owner = owner
		r.entries[name] = entry
		r.generation += 1
		return .Changed
	}
	if owner == .Custom && strings.contains(name, ".") { return .Invalid }
	key := strings.clone(name, r.allocator)
	r.entries[key] = Entry{value = strings.clone(value, r.allocator), owner = owner}
	r.generation += 1
	return .Changed
}

// token_end finds the closing braces starting after "{{".
@(private)
token_end :: proc(s: string, start: int) -> int {
	end := strings.index(s[start:], "}}")
	if end < 0 { return -1 }
	return start + end
}

has_refs :: proc(s: string) -> bool {
	i := 0
	for i + 1 < len(s) {
		if s[i] == '{' && s[i + 1] == '{' {
			end := token_end(s, i + 2)
			if end >= 0 && valid_name(s[i + 2:end]) { return true }
		}
		i += 1
	}
	return false
}

// interpolate resolves well-formed {{name}} tokens. Unknown names and malformed
// tokens are copied verbatim. If there is no token the original string data is
// returned without allocating.
interpolate :: proc(r: ^Registry, s: string, allocator := context.temp_allocator) -> string {
	if !has_refs(s) { return s }
	b := strings.builder_make(allocator)
	i := 0
	for i < len(s) {
		if i + 1 < len(s) && s[i] == '{' && s[i + 1] == '{' {
			end := token_end(s, i + 2)
			if end >= 0 {
				name := s[i + 2:end]
				if valid_name(name) {
					if value, ok := get(r, name); ok {
						strings.write_string(&b, value)
						i = end + 2
						continue
					}
				}
			}
		}
		strings.write_byte(&b, s[i])
		i += 1
	}
	result := strings.clone(strings.to_string(b), allocator)
	strings.builder_destroy(&b)
	return result
}
