package main

import "core:fmt"
import "core:os"
import "starkad:device"

main :: proc() {
	model, ok := device.find_model(0x0080)
	if !ok {
		fmt.println("model not found")
		os.exit(1)
	}
	dev: device.Device
	dev.model = model
	dev.last_states = make([]bool, model.keys)
	dev.events = make([dynamic]device.Key_Event)

	buf: [19]u8
	buf[5] = 1
	device.handle_input(&dev, buf[:])
	evs := device.drain_events(&dev)
	fmt.println("press events:", len(evs))
	if len(evs) != 1 || evs[0].index != 1 || !evs[0].down {
		fmt.eprintln("FAIL MK.2 press decode")
		os.exit(1)
	}
	delete(evs)

	buf[4] = 0
	buf[5] = 0
	device.handle_input(&dev, buf[:])
	evs2 := device.drain_events(&dev)
	fmt.println("release events:", len(evs2))
	if len(evs2) != 1 || evs2[0].index != 1 || evs2[0].down {
		fmt.eprintln("FAIL MK.2 release decode")
		os.exit(1)
	}
	delete(evs2)
	fmt.println("device parse test: press and release passed")
}
