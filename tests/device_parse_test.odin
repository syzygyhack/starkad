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

	mira, mok := device.find_model(0x6670)
	if !mok || mira.keys != 18 || mira.cols != 6 || mira.rows != 3 {
		fmt.eprintln("FAIL Mirabox model")
		os.exit(1)
	}
	if support := device.model_support(mira); support != .Experimental {
		fmt.eprintln("FAIL Mirabox should be experimental")
		os.exit(1)
	}
	mdev: device.Device
	mdev.model = mira
	mdev.last_states = make([]bool, mira.keys)
	mdev.events = make([dynamic]device.Key_Event)
	mbuf: [512]u8
	copy(mbuf[:8], []u8{0x41, 0x43, 0x4b, 0x00, 0x00, 0x4f, 0x4b, 0x00})
	mbuf[9] = 0x0d // physical top-left key id from the StreamController reference
	device.handle_input(&mdev, mbuf[:10])
	mevs := device.drain_events(&mdev)
	if len(mevs) != 2 || mevs[0].index != 0 || !mevs[0].down || mevs[1].down {
		fmt.eprintln("FAIL Mirabox key decode")
		os.exit(1)
	}
	delete(mevs)
	pkt := device.mirabox_packet([]u8{0x43, 0x52, 0x54, 0x00, 0x00, 0x4c, 0x49, 0x47})
	if len(pkt) != 513 || pkt[0] != 0 || pkt[1] != 0x43 || pkt[6] != 0x4c {
		fmt.eprintln("FAIL Mirabox report framing")
		os.exit(1)
	}
	delete(pkt)
	fmt.println("device parse test: press and release passed; Mirabox model, key decode and 513-byte framing passed")
}
