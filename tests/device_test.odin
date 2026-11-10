package main

import "core:fmt"
import "core:time"
import "starkad:device"
import "starkad:render"

main :: proc() {
	_ = render.load_fonts("assets")
	devices := device.scan_devices()
	defer delete(devices)
	fmt.println("found", len(devices), "device(s)")
	for info in devices {
		fmt.println(info.name, info.path, "pid=", info.product_id, "keys=", info.model.keys, "serial=", info.serial)
	}
	if len(devices) == 0 {
		return
	}
	dev, ok := device.open_device(devices[0])
	if !ok {
		fmt.println("open failed")
		return
	}
	defer device.close_device(dev)
	fmt.println("firmware:", dev.info.firmware, "connected:", device.device_connected(dev))

	bgs := []string{"indigo", "ocean", "emerald", "amber", "rose", "violet", "cyan", "sunset"}
	icons := []string{"terminal", "globe", "folder", "play", "pause", "next", "prev", "clock", "cpu", "volume", "mute", "bolt", "layers", "power", "settings"}
	for k in 0 ..< dev.model.keys {
		v := render.Key_Visual {
			label = fmt.tprintf("KEY %d", k + 1),
			icon = icons[k % len(icons)],
			bg = bgs[k % len(bgs)],
			fg = "#FFFFFF",
			style = .Icon_Label,
		}
		c := render.render_key(v, dev.model.key_w)
		ok2 := device.set_key_image(dev, k, c.px, c.w, c.h)
		render.canvas_destroy(&c)
		if !ok2 {
			fmt.println("image write failed for key", k)
		}
	}
	_ = device.set_brightness(dev, 70)
	fmt.println("images written; watching for key events for 4s (press keys now)")

	start := time.now()
	for time.duration_seconds(time.since(start)) < 4.0 {
		events := device.drain_events(dev)
		if events != nil {
			for e in events {
				fmt.println("event:", e.index, e.down)
			}
			delete(events)
		}
		time.sleep(20 * time.Millisecond)
	}
	fmt.println("done, connected:", device.device_connected(dev))
}
