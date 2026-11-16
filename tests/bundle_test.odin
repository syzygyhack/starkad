package main

import "core:fmt"
import "core:os"
import "starkad:bundle"
import "starkad:config"

failures := 0
check :: proc(cond: bool, label: string) {
	if !cond { fmt.eprintln("FAIL:", label); failures += 1 }
}

main :: proc() {
	keys := make([]config.Key, 2)
	keys[0] = config.empty_key(0)
	keys[0].label = "One"
	keys[0].action = config.action_command("true")
	keys[1] = config.empty_key(1)
	keys[1].label = "Two"
	keys[1].action = config.action_media("play_pause")
	page := config.Page{id = "local", name = "Exported", keys = keys}
	b := bundle.make_page(&page)
	defer bundle.destroy_page(&b)
	data, ok := bundle.encode(b)
	check(ok && len(data) > 0, "encode page")
	back, why, ok2 := bundle.decode(data)
	check(ok2 && len(back.keys) == 2, "decode page")
	check(back.name == "Exported" && back.version == bundle.VERSION, "bundle metadata")
	ordered := bundle.keys_in_order(back)
	check(len(ordered) == 2 && ordered[0].index == 0 && ordered[1].index == 1, "keys remapped")
	check(ordered[0].action.kind == "command" && ordered[1].action.kind == "media", "actions preserved")
	for &k in ordered { config.destroy_key(&k) }

	bad := b
	bad.format = "other"
	ok3, why3 := bundle.validate(&bad)
	check(!ok3 && len(why3) > 0, "reject wrong format")
	bad2 := b
	bad2.keys = make([]config.Key, len(b.keys))
	copy(bad2.keys, b.keys)
	bad2.keys[0].action = config.action_page("other")
	ok4, _ := bundle.validate(&bad2)
	check(!ok4, "reject page target")
	bad3 := b
	bad3.keys = make([]config.Key, len(b.keys))
	copy(bad3.keys, b.keys)
	bad3.keys[0].state_source = "command"
	ok5, _ := bundle.validate(&bad3)
	check(!ok5, "reject command state")
	bad4 := b
	bad4.keys = make([]config.Key, len(b.keys))
	copy(bad4.keys, b.keys)
	bad4.keys[0].steps = make([]config.Key_Step, 1)
	bad4.keys[0].steps[0] = config.empty_step()
	bad4.keys[0].steps[0].action = config.action_page("nested")
	ok6, _ := bundle.validate(&bad4)
	check(!ok6, "reject nested page target")
	bad5 := b
	bad5.keys = make([]config.Key, len(b.keys))
	copy(bad5.keys, b.keys)
	bad5.keys[0].action = config.action_multi()
	bad5.keys[0].action.steps = make([]config.Action, 1)
	bad5.keys[0].action.steps[0] = config.action_profile("nested")
	ok7, _ := bundle.validate(&bad5)
	check(!ok7, "reject nested multi target")
	bad6 := b
	bad6.keys = make([]config.Key, len(b.keys))
	copy(bad6.keys, b.keys)
	bad6.keys[0].image = "/home/user/picture.png"
	ok8, _ := bundle.validate(&bad6)
	check(ok8, "absolute image reference passes through")
	bad7 := b
	bad7.keys = make([]config.Key, len(b.keys))
	copy(bad7.keys, b.keys)
	bad7.keys[0].state_source = "var"
	bad7.keys[0].state_command = "true"
	ok9, _ := bundle.validate(&bad7)
	check(!ok9, "reject leftover state command")
	bad8 := b
	bad8.keys = make([]config.Key, len(b.keys))
	copy(bad8.keys, b.keys)
	bad8.keys[0].action = config.action_page("")
	ok10, _ := bundle.validate(&bad8)
	check(ok10, "allow navigation with empty target")

	sparse := b
	sparse.keys = make([]config.Key, 2)
	sparse.keys[0] = config.empty_key(7)
	sparse.keys[1] = config.empty_key(0)
	ordered2 := bundle.keys_in_order(sparse)
	check(len(ordered2) == 8 && ordered2[7].index == 7, "sparse indices preserved")
	config.destroy_key(&ordered2[7])
	// Profile bundles carry pages; every page uses the same portability rules.
	prof := config.Profile{id = "local-prof", name = "Profile", app_match = "com.example.App", pages = []config.Page{page}}
	pb := bundle.make_profile(&prof)
	defer bundle.destroy_profile(&pb)
	pdata, pok := bundle.encode_profile(pb)
	check(pok && len(pdata) > 0, "encode profile")
	pback, pwhy, pok2 := bundle.decode_profile(pdata)
	check(pok2 && len(pback.pages) == 1, "decode profile")
	check(pback.kind == "profile" && pback.name == "Profile", "profile metadata")
	check(pback.app_match == "com.example.App", "profile app match preserved")
	check(pback.pages[0].keys[0].action.kind == "command", "profile page actions preserved")
	check(len(pwhy) == 0, "profile decode has no reason")
	bad_prof := pb
	bad_prof.pages = make([]bundle.Page_Bundle, len(pb.pages))
	copy(bad_prof.pages, pb.pages)
	bad_prof.pages[0].keys = make([]config.Key, len(pb.pages[0].keys))
	copy(bad_prof.pages[0].keys, pb.pages[0].keys)
	bad_prof.pages[0].keys[0].image = "../escape.png"
	pok3, _ := bundle.validate_profile(&bad_prof)
	check(!pok3, "profile rejects image traversal")

	stock := config.default_config()
	stock_bundle := bundle.make_page(&stock.profiles[0].pages[0])
	stock_ok, stock_why := bundle.validate(&stock_bundle)
	check(stock_ok && len(stock_why) == 0, "stock profile page exports")
	bundle.destroy_page(&stock_bundle)

	check(len(why) == 0, "valid decode has no reason")

	if failures > 0 { fmt.eprintln(failures, "bundle test(s) failed"); os.exit(1) }
	fmt.println("bundle test: all checks passed")
}
