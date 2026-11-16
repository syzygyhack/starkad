// Portable page bundle: a small, versioned JSON envelope with no runtime IDs.
package bundle

import "core:encoding/json"
import "core:strings"
import "starkad:config"

FORMAT :: "starkad.page"
VERSION :: 1

Page_Bundle :: struct {
	format:    string       `json:"format"`,
	version:   int          `json:"version"`,
	kind:      string       `json:"kind"`,
	name:      string       `json:"name"`,
	app_match: string       `json:"app_match,omitempty"`,
	keys:      []config.Key `json:"keys"`,
}

sanitize_export_action :: proc(a: ^config.Action, depth: int) {
	if depth > 8 { return }
	a.page_id = ""
	a.profile_id = ""
	if a.kind == "multi" {
		for &step in a.steps { sanitize_export_action(&step, depth + 1) }
	}
}

make_page :: proc(page: ^config.Page) -> Page_Bundle {
	keys := make([]config.Key, len(page.keys))
	for &key, i in page.keys {
		keys[i] = config.clone_key(key)
		sanitize_export_action(&keys[i].action, 0)
		for &st in keys[i].steps { sanitize_export_action(&st.action, 0) }
	}
	return Page_Bundle{
		format = FORMAT,
		version = VERSION,
		kind = "page",
		name = page.name,
		app_match = page.app_match,
		keys = keys,
	}
}

destroy_page :: proc(p: ^Page_Bundle) {
	for &key in p.keys { config.destroy_key(&key) }
	delete(p.keys)
	p.keys = nil
}

encode :: proc(p: Page_Bundle) -> ([]u8, bool) {
	data, err := json.marshal(p, json.Marshal_Options{pretty = true, use_spaces = true})
	if err != nil { return nil, false }
	return data, true
}


// nesting_ok rejects pathologically deep JSON before the recursive decoder
// runs. A bundle's valid action nesting is bounded far below this limit.
nesting_ok :: proc(data: []u8, max_depth := 32) -> bool {
	depth := 0
	in_string := false
	escaped := false
	for c in data {
		if in_string {
			if escaped { escaped = false } else if c == '\\' { escaped = true } else if c == '"' { in_string = false }
			continue
		}
		if c == '"' { in_string = true; continue }
		if c == '{' || c == '[' {
			depth += 1
			if depth > max_depth { return false }
		} else if c == '}' || c == ']' {
			depth -= 1
			if depth < 0 { return false }
		}
	}
	return depth == 0
}

decode :: proc(data: []u8) -> (Page_Bundle, string, bool) {
	if len(data) > 4 * 1024 * 1024 { return {}, "bundle is too large", false }
	if !nesting_ok(data) { return {}, "bundle nesting is too deep", false }
	p: Page_Bundle
	if err := json.unmarshal(data, &p); err != nil {
		return {}, "invalid JSON", false
	}
	if ok, why := validate(&p); !ok { return {}, why, false }
	return p, "", true
}

validate_action :: proc(a: ^config.Action, depth: int) -> (ok: bool, why: string) {
	if depth > 8 { return false, "action nesting is too deep" }
	if len(a.page_id) > 0 || len(a.profile_id) > 0 {
		return false, "page/profile targets are not portable"
	}
	switch a.kind {
	case "", "none", "command", "open", "hotkey", "volume", "media", "mute", "ptt", "back", "text", "plugin", "multi", "set_var", "page", "profile":
	case:
		return false, "unknown action kind"
	}
	if a.kind == "multi" {
		for &step in a.steps {
			if ok2, why2 := validate_action(&step, depth + 1); !ok2 { return false, why2 }
		}
	}
	return true, ""
}

image_path_portable :: proc(path: string) -> bool {
	if len(path) == 0 { return true }
	if strings.contains(path, "://") || strings.contains(path, "\\") { return false }
	for c in path { if c < 0x20 || c == 0x7f { return false } }
	parts := strings.split(path, "/")
	defer delete(parts)
	for part in parts { if part == ".." { return false } }
	return true
}

// validate rejects entries that cannot be portable or that could silently
// acquire a target in another config. Commands are allowed because a page
// bundle is user-authored config, but command state is deliberately excluded.
validate :: proc(p: ^Page_Bundle) -> (ok: bool, why: string) {
	if p.format != FORMAT { return false, "not a Starkad page bundle" }
	if p.version != VERSION { return false, "unsupported bundle version" }
	if p.kind != "page" { return false, "bundle is not a page" }
	if len(strings.trim_space(p.name)) == 0 { return false, "page name is empty" }
	if len(p.keys) == 0 || len(p.keys) > 32 { return false, "page must have 1–32 keys" }
	seen := make(map[int]bool)
	defer delete(seen)
	for &k in p.keys {
		if k.index < 0 || k.index >= 32 || k.index in seen { return false, "invalid or duplicate key index" }
		seen[k.index] = true
		if k.state_source == "command" || len(k.state_command) > 0 { return false, "command state is not portable" }
		if !image_path_portable(k.image) { return false, "image path is not portable" }
		if ok2, why2 := validate_action(&k.action, 0); !ok2 { return false, why2 }
		if len(k.steps) > 16 { return false, "too many key steps" }
		for &st in k.steps {
			if ok2, why2 := validate_action(&st.action, 0); !ok2 { return false, why2 }
		}
	}
	return true, ""
}

// keys_in_order returns a compact, index-remapped copy safe for appending as a
// new page. The caller owns the key strings through normal config ownership.
keys_in_order :: proc(p: Page_Bundle) -> []config.Key {
	max_index := -1
	for &k in p.keys { if k.index > max_index { max_index = k.index } }
	n := max(max_index + 1, len(p.keys))
	out := make([]config.Key, n)
	for i in 0 ..< n { out[i] = config.clone_key(config.empty_key(i)) }
	for &k in p.keys {
		if k.index < 0 || k.index >= n { continue }
		out[k.index] = config.clone_key(k)
		out[k.index].index = k.index
	}
	return out
}

Profile_Bundle :: struct {
	format:  string         `json:"format"`,
	version: int            `json:"version"`,
	kind:    string         `json:"kind"`,
	name:    string         `json:"name"`,
	app_match: string      `json:"app_match,omitempty"`,
	pages:   []Page_Bundle  `json:"pages"`,
}

make_profile :: proc(p: ^config.Profile) -> Profile_Bundle {
	pages := make([]Page_Bundle, len(p.pages))
	for &page, i in p.pages { pages[i] = make_page(&page) }
	return Profile_Bundle{format = FORMAT, version = VERSION, kind = "profile", name = p.name, app_match = p.app_match, pages = pages}
}

destroy_profile :: proc(p: ^Profile_Bundle) {
	for &page in p.pages { destroy_page(&page) }
	delete(p.pages)
	p.pages = nil
}

encode_profile :: proc(p: Profile_Bundle) -> ([]u8, bool) {
	data, err := json.marshal(p, json.Marshal_Options{pretty = true, use_spaces = true})
	if err != nil { return nil, false }
	return data, true
}

decode_profile :: proc(data: []u8) -> (Profile_Bundle, string, bool) {
	if len(data) > 8 * 1024 * 1024 { return {}, "profile bundle is too large", false }
	if !nesting_ok(data) { return {}, "bundle nesting is too deep", false }
	p: Profile_Bundle
	if err := json.unmarshal(data, &p); err != nil { return {}, "invalid JSON", false }
	if ok, why := validate_profile(&p); !ok { return {}, why, false }
	return p, "", true
}

validate_profile :: proc(p: ^Profile_Bundle) -> (ok: bool, why: string) {
	if p.format != FORMAT { return false, "not a Starkad bundle" }
	if p.version != VERSION { return false, "unsupported bundle version" }
	if p.kind != "profile" { return false, "bundle is not a profile" }
	if len(strings.trim_space(p.name)) == 0 { return false, "profile name is empty" }
	if len(p.pages) == 0 || len(p.pages) > 32 { return false, "profile must have 1–32 pages" }
	seen := make(map[string]bool)
	defer delete(seen)
	for &page in p.pages {
		// A page inside a profile shares the page envelope but has no independent
		// target; validate its payload with the same portability rules.
		if page.kind != "page" { return false, "profile page has wrong kind" }
		if len(strings.trim_space(page.name)) == 0 { return false, "page name is empty" }
		if ok2, why2 := validate(&page); !ok2 { return false, why2 }
		if page.name in seen { return false, "duplicate page name" }
		seen[page.name] = true
	}
	return true, ""
}

bundle_kind :: proc(data: []u8) -> string {
	head: struct { kind: string `json:"kind"` }
	if json.unmarshal(data, &head) != nil { return "" }
	return head.kind
}
