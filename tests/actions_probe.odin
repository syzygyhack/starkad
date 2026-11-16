package main

import "core:fmt"
import "core:os"
import "core:time"
import "starkad:actions"
import "starkad:config"

main :: proc() {
	fmt.println("command:", actions.execute(config.action_command("echo starkad > /tmp/starkad_action_test")))
	time.sleep(300 * time.Millisecond)
	data, err := os.read_entire_file_from_path("/tmp/starkad_action_test", context.allocator)
	if err == nil {
		fmt.println("command output:", string(data))
		delete(data)
	}
	fmt.println("hotkey:", actions.execute(config.action_hotkey("ctrl+shift+t")))
	fmt.println("volume up:", actions.execute(config.action_volume("up")))
	fmt.println("media play_pause:", actions.execute(config.action_media("play_pause")))
	fmt.println("open (no-op URL):", actions.execute(config.action_open("https://example.com")))
}
