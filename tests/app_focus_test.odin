package main

import "core:fmt"
import "core:os"
import "starkad:actions"

main :: proc() {
	caps := actions.detect_capabilities()
	fmt.println("session:", caps.session, "desktop:", caps.desktop)
	fmt.println("hotkey:", caps.hotkey, "text:", caps.text, "volume:", caps.volume, "media:", caps.media)
	if len(caps.session) == 0 || len(caps.hotkey) == 0 || len(caps.text) == 0 || len(caps.volume) == 0 {
		fmt.eprintln("FAIL capability detection")
		os.exit(1)
	}
	cls := actions.active_app_class()
	fmt.println("focused app class:", len(cls) > 0 ? cls : "<none>")
	fmt.println("app focus test: capability detection passed")
}
