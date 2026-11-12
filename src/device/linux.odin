package device

import "core:c"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "core:sys/posix"
import "core:sys/linux"
import "starkad:render"

Device :: struct {
	fd:            posix.FD,
	info:          Device_Info,
	model:         Model,
	alive:         i32,
	write_mutex:   sync.Mutex,
	events_mutex:  sync.Mutex,
	events:        [dynamic]Key_Event,
	last_states:   []bool,
	thread:        ^thread.Thread,
	brightness:    int,
}

hidraw_numbers :: proc() -> []int {
	f, err := os.open("/sys/class/hidraw", {.Read})
	if err != nil { return nil }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return nil }
	defer delete(infos)
	out: [dynamic]int
	for fi in infos {
		if !strings.has_prefix(fi.name, "hidraw") { continue }
		n, ok := strconv.parse_int(fi.name[len("hidraw"):], 10)
		if ok { append(&out, int(n)) }
	}
	return out[:]
}

scan_devices :: proc() -> []Device_Info {
	out: [dynamic]Device_Info
	numbers := hidraw_numbers()
	defer delete(numbers)
	for i in numbers {
		uevent_path := fmt.tprintf("/sys/class/hidraw/hidraw%d/device/uevent", i)
		data, err := os.read_entire_file_from_path(uevent_path, context.allocator)
		if err != nil {
			continue
		}
		text := string(data)
		hid_id := ""
		hid_name := ""
		hid_uniq := ""
		for line in strings.split_lines(text) {
			if strings.has_prefix(line, "HID_ID=") {
				hid_id = line[len("HID_ID="):]
			} else if strings.has_prefix(line, "HID_NAME=") {
				hid_name = line[len("HID_NAME="):]
			} else if strings.has_prefix(line, "HID_UNIQ=") {
				hid_uniq = line[len("HID_UNIQ="):]
			}
		}
		parts := strings.split(hid_id, ":")
		if len(parts) != 3 {
			delete(parts)
			delete(data)
			continue
		}
		vid, vok := strconv.parse_u64_of_base(parts[1], 16)
		pid, pok := strconv.parse_u64_of_base(parts[2], 16)
		delete(parts)
		if !vok || !pok || (vid != 0x0fd9 && vid != 0x5548) {
			delete(data)
			continue
		}
		model, found := find_model(u16(pid))
		if !found {
			delete(data)
			continue
		}
		append(&out, Device_Info {
			path       = strings.clone(fmt.tprintf("/dev/hidraw%d", i)),
			serial     = strings.clone(hid_uniq),
			name       = strings.clone(hid_name),
			product_id = u16(pid),
			model      = model,
		})
		delete(data)
	}
	return out[:]
}

// Access_Report distinguishes "no deck plugged in" from "deck present but the
// user cannot open it", which is the usual udev/permission failure mode.
Access_Report :: struct {
	found:      bool,
	accessible: bool,
	path:       string,
}

device_access_report :: proc() -> Access_Report {
	rep := Access_Report{}
	numbers := hidraw_numbers()
	defer delete(numbers)
	for i in numbers {
		uevent_path := fmt.tprintf("/sys/class/hidraw/hidraw%d/device/uevent", i)
		data, err := os.read_entire_file_from_path(uevent_path, context.allocator)
		if err != nil {
			continue
		}
		text := string(data)
		hid_id := ""
		for line in strings.split_lines(text) {
			if strings.has_prefix(line, "HID_ID=") {
				hid_id = line[len("HID_ID="):]
			}
		}
		parts := strings.split(hid_id, ":")
		if len(parts) != 3 {
			delete(parts)
			delete(data)
			continue
		}
		vid, vok := strconv.parse_u64_of_base(parts[1], 16)
		delete(parts)
		delete(data)
		if !vok || (vid != 0x0fd9 && vid != 0x5548) {
			continue
		}
		path := fmt.tprintf("/dev/hidraw%d", i)
		rep.found = true
		rep.path = path
		cpath := strings.clone_to_cstring(path)
		fd := posix.open(cpath, {.RDWR, .CLOEXEC})
		delete(cpath)
		if fd >= 0 {
			posix.close(fd)
			rep.accessible = true
			return rep
		}
	}
	return rep
}

@(private)
feature_request :: proc(length: int, nr: u32) -> u32 {
	return u32(0xC0000000) | (u32(length) << 16) | (u32('H') << 8) | nr
}

@(private)
feature_set :: proc(dev: ^Device, payload: []u8) -> bool {
	buf := make([]u8, len(payload))
	defer delete(buf)
	copy(buf, payload)
	req := feature_request(len(buf), 0x06)
	res := linux.ioctl(linux.Fd(dev.fd), req, uintptr(raw_data(buf)))
	return res == 0
}

@(private)
feature_get :: proc(dev: ^Device, report_id: u8, length: int) -> []u8 {
	buf := make([]u8, length)
	buf[0] = report_id
	req := feature_request(length, 0x07)
	linux.ioctl(linux.Fd(dev.fd), req, uintptr(raw_data(buf)))
	return buf
}

@(private)
extract_string :: proc(data: []u8, offset: int) -> string {
	if offset >= len(data) {
		return ""
	}
	end := offset
	for end < len(data) && data[end] != 0 {
		end += 1
	}
	return strings.clone(string(data[offset:end]))
}

@(private)
read_firmware :: proc(dev: ^Device) -> string {
	if dev.model.protocol == .V1 {
		buf := feature_get(dev, 0x04, 17)
		defer delete(buf)
		return extract_string(buf, 5)
	}
	buf := feature_get(dev, 0x05, 32)
	defer delete(buf)
	return extract_string(buf, 6)
}

handle_input :: proc(dev: ^Device, data: []u8) {
	if mirabox_key(dev.model.pid) {
		// 293S sends one ACK-style report on release; emulate press and release.
		if len(data) < 10 || data[0] != 0x41 || data[1] != 0x43 || data[2] != 0x4b || data[5] != 0x4f || data[6] != 0x4b {
			return
		}
		idx, ok := mirabox_key_index(data[9])
		if !ok { return }
		sync.mutex_lock(&dev.events_mutex)
		defer sync.mutex_unlock(&dev.events_mutex)
		now := time.time_to_unix_nano(time.now())
		append(&dev.events, Key_Event{index = idx, down = true, timestamp = now})
		append(&dev.events, Key_Event{index = idx, down = false, timestamp = now})
		if idx < len(dev.last_states) { dev.last_states[idx] = false }
		return
	}
	offset := 1 if dev.model.protocol == .V1 else 4
	if len(data) < offset + dev.model.keys {
		return
	}
	// Devices with dials or touch controls interleave other event types on the
	// same input endpoint. Dial presses are mapped to virtual key indices past
	// the physical keys so pages can address them if they define those keys.
	if dev.model.dials > 0 && len(data) >= 5 {
		// Stream Deck Plus/Studio report: data[1] = 0x03 for dial packets,
		// data[4] = 0x00 push or 0x01 turn, then one byte per dial.
		if data[1] == 0x03 {
			k := data[4]
			if k == 0x00 {
				for i in 0 ..< dev.model.dials {
					if 5 + i >= len(data) { break }
					idx := dev.model.keys + i
					down := data[5 + i] != 0
					sync.mutex_lock(&dev.events_mutex)
					if idx < len(dev.last_states) && dev.last_states[idx] != down {
						dev.last_states[idx] = down
						append(&dev.events, Key_Event{index = idx, down = down, timestamp = time.time_to_unix_nano(time.now())})
					}
					sync.mutex_unlock(&dev.events_mutex)
				}
			}
			// Rotation values (k == 0x01) are not mapped to an action yet.
			return
		}
		if data[1] == 0x02 {
			return // touchscreen event
		}
	}
	if (dev.model.dials > 0 || dev.model.touch_keys > 0) && len(data) > 1 && data[1] != 0x00 {
		return
	}
	sync.mutex_lock(&dev.events_mutex)
	defer sync.mutex_unlock(&dev.events_mutex)
	for s in 0 ..< dev.model.keys {
		index := s
		if dev.model.key_hflip {
			col := s % dev.model.cols
			index = s - col + (dev.model.cols - 1 - col)
		}
		down := data[offset + s] != 0
		if index < len(dev.last_states) && dev.last_states[index] != down {
			dev.last_states[index] = down
			append(&dev.events, Key_Event{index = index, down = down, timestamp = time.time_to_unix_nano(time.now())})
		}
	}
}

@(private)
reader_proc :: proc(data: rawptr) {
	dev := cast(^Device)data
	buf: [512]u8
	for sync.atomic_load(&dev.alive) != 0 {
		pfd := posix.pollfd{fd = dev.fd, events = {.IN}}
		res := posix.poll(&pfd, 1, 100)
		if res < 0 {
			break
		}
		if res == 0 {
			continue
		}
		if .HUP in pfd.revents || .ERR in pfd.revents || .NVAL in pfd.revents {
			break
		}
		n := posix.read(dev.fd, raw_data(buf[:]), c.size_t(len(buf)))
		if n <= 0 {
			break
		}
		handle_input(dev, buf[:int(n)])
	}
	sync.atomic_store(&dev.alive, 0)
}

open_device :: proc(info: Device_Info) -> (^Device, bool) {
	path_c := strings.clone_to_cstring(info.path)
	defer delete(path_c)
	fd := posix.open(path_c, {.RDWR, .CLOEXEC})
	if fd < 0 {
		fmt.eprintln("starkad: cannot open", info.path, "(check udev permissions)")
		return nil, false
	}
	dev := new(Device)
	dev.fd = fd
	dev.info = info
	dev.info.path = strings.clone(info.path)
	dev.info.serial = strings.clone(info.serial)
	dev.info.name = strings.clone(info.name)
	dev.model = info.model
	dev.brightness = 80
	dev.last_states = make([]bool, info.model.keys + info.model.dials)
	dev.events = make([dynamic]Key_Event)
	dev.alive = 1
	if mirabox_key(dev.model.pid) {
		// Mirabox has no Elgato feature-report serial/firmware block; the
		// hidraw uevent serial (if any) is the best available identity.
		if dev.info.serial == "" { dev.info.serial = strings.clone(info.serial) }
	} else {
		dev.info.firmware = read_firmware(dev)
		if dev.info.serial == "" {
			if dev.model.protocol == .V1 {
				buf := feature_get(dev, 0x03, 17)
				defer delete(buf)
				dev.info.serial = extract_string(buf, 5)
			} else {
				buf := feature_get(dev, 0x06, 32)
				defer delete(buf)
				dev.info.serial = extract_string(buf, 2)
			}
		}
	}
	reset_key_stream(dev)
	dev.thread = thread.create_and_start_with_data(rawptr(dev), reader_proc, self_cleanup = false)
	return dev, true
}

device_connected :: proc(dev: ^Device) -> bool {
	return dev != nil && sync.atomic_load(&dev.alive) != 0
}

close_device :: proc(dev: ^Device) {
	if dev == nil {
		return
	}
	sync.atomic_store(&dev.alive, 0)
	// Let the reader leave poll() before the fd number can be reused.
	if dev.thread != nil {
		thread.join(dev.thread)
		thread.destroy(dev.thread)
	}
	posix.close(dev.fd)
	delete(dev.last_states)
	delete(dev.events)
	delete(dev.info.path)
	delete(dev.info.serial)
	delete(dev.info.name)
	delete(dev.info.firmware)
	free(dev)
}

reset_key_stream :: proc(dev: ^Device) {
	if !dev.model.has_images {
		return
	}
	if mirabox_key(dev.model.pid) {
		sync.mutex_lock(&dev.write_mutex)
		defer sync.mutex_unlock(&dev.write_mutex)
		mirabox_write(dev, []u8{0x43, 0x52, 0x54, 0x00, 0x00, 0x44, 0x49, 0x53})
		mirabox_write(dev, []u8{0x43, 0x52, 0x54, 0x00, 0x00, 0x43, 0x4f, 0x4e, 0x4e, 0x45, 0x43, 0x54})
		mirabox_write(dev, []u8{0x43, 0x52, 0x54, 0x00, 0x00, 0x43, 0x4c, 0x45, 0x00, 0x00, 0x00, 0xff})
		return
	}
	buf := make([]u8, dev.model.report_len)
	defer delete(buf)
	buf[0] = 0x02
	sync.mutex_lock(&dev.write_mutex)
	defer sync.mutex_unlock(&dev.write_mutex)
	posix.write(dev.fd, raw_data(buf), c.size_t(len(buf)))
}

@(private)
write_report :: proc(dev: ^Device, report: []u8) -> bool {
	n := posix.write(dev.fd, raw_data(report), c.size_t(len(report)))
	return int(n) == len(report)
}

// Mirabox/Stream Dock v1 reports are a leading report-ID byte followed by 512
// payload bytes. Some reference implementations accidentally grow the buffer by
// one byte while assigning the payload; the wire format is 513 bytes.
mirabox_packet :: proc(payload: []u8) -> []u8 {
	report := make([]u8, 513)
	copy(report[1:], payload)
	return report
}

@(private)
mirabox_write :: proc(dev: ^Device, payload: []u8) -> bool {
	report := mirabox_packet(payload)
	defer delete(report)
	return write_report(dev, report)
}

@(private)
send_mirabox_image :: proc(dev: ^Device, key: int, image: []u8) -> bool {
	header: [13]u8
	header[0] = 0x43; header[1] = 0x52; header[2] = 0x54
	header[3] = 0x00; header[4] = 0x00
	header[5] = 0x42; header[6] = 0x41; header[7] = 0x54
	header[8] = 0x00; header[9] = 0x00
	header[10] = u8((len(image) >> 8) & 0xff)
	header[11] = u8(len(image) & 0xff)
	header[12] = mirabox_key_id(key)
	if !mirabox_write(dev, header[:]) { return false }
	sent := 0
	for sent < len(image) {
		n := min(512, len(image) - sent)
		if !mirabox_write(dev, image[sent:sent+n]) { return false }
		sent += n
	}
	return mirabox_write(dev, []u8{0x43, 0x52, 0x54, 0x00, 0x00, 0x53, 0x54, 0x50})
}

@(private)
send_image :: proc(dev: ^Device, key: int, image: []u8) -> bool {
	if !dev.model.has_images || len(image) == 0 {
		return true
	}
	sync.mutex_lock(&dev.write_mutex)
	defer sync.mutex_unlock(&dev.write_mutex)

	if mirabox_key(dev.model.pid) {
		return send_mirabox_image(dev, key, image)
	}

	report := make([]u8, dev.model.report_len)
	defer delete(report)

	if dev.model.protocol == .V2 {
		payload_len := dev.model.report_len - 8
		sent := 0
		page := 0
		for sent < len(image) {
			n := min(payload_len, len(image) - sent)
			last := sent + n == len(image)
			report[0] = 0x02
			report[1] = 0x07
			report[2] = u8(key)
			report[3] = last ? 1 : 0
			report[4] = u8(n & 0xff)
			report[5] = u8((n >> 8) & 0xff)
			report[6] = u8(page & 0xff)
			report[7] = u8((page >> 8) & 0xff)
			copy(report[8:8+n], image[sent:sent+n])
			if !write_report(dev, report) {
				return false
			}
			sent += n
			page += 1
		}
		return true
	}

	mapped := key
	if dev.model.key_hflip {
		col := key % dev.model.cols
		mapped = key - col + (dev.model.cols - 1 - col)
	}
	payload_len := dev.model.report_len - 16
	if dev.model.report_len == 8191 {
		payload_len = len(image) / 2
	}
	sent := 0
	page := 0
	for sent < len(image) {
		n := min(payload_len, len(image) - sent)
		last := sent + n == len(image)
		for i in 0 ..< len(report) {
			report[i] = 0
		}
		report[0] = 0x02
		report[1] = 0x01
		report[2] = u8(page + (dev.model.report_len == 8191 ? 1 : 0))
		report[3] = 0
		report[4] = last ? 1 : 0
		report[5] = u8(mapped + 1)
		copy(report[16:16+n], image[sent:sent+n])
		if !write_report(dev, report) {
			return false
		}
		sent += n
		page += 1
	}
	return true
}


@(private)
send_full_screen :: proc(dev: ^Device, image: []u8) -> bool {
	if !dev.model.has_images || len(image) == 0 { return true }
	sync.mutex_lock(&dev.write_mutex)
	defer sync.mutex_unlock(&dev.write_mutex)
	report := make([]u8, dev.model.report_len)
	defer delete(report)
	payload_len := dev.model.report_len - 8
	sent := 0
	page := 0
	for sent < len(image) {
		n := min(payload_len, len(image) - sent)
		last := sent + n == len(image)
		report[0] = 0x02
		report[1] = 0x08
		report[2] = 0
		report[3] = last ? 1 : 0
		report[4] = u8(n & 0xff)
		report[5] = u8((n >> 8) & 0xff)
		report[6] = u8(page & 0xff)
		report[7] = u8((page >> 8) & 0xff)
		copy(report[8:8+n], image[sent:sent+n])
		if !write_report(dev, report) { return false }
		sent += n
		page += 1
	}
	return true
}

// full_screen_size returns the LCD geometry documented for models that support
// the full-screen image command. Zero dimensions mean unsupported.
full_screen_size :: proc(model: Model) -> (w, h: int) {
	switch model.pid {
	case 0x0063, 0x0090, 0x00b3:
		return 320, 240
	case 0x006c, 0x008f:
		return 1024, 600
	case 0x006d, 0x0080, 0x00a5, 0x00b9:
		return 480, 272
	case 0x0084:
		return 800, 480
	case 0x009a:
		return 480, 320
	}
	return 0, 0
}

// set_full_screen_image uploads one LCD frame. The caller supplies RGBA in
// logical orientation; the device orientation is applied by the encoder.
set_full_screen_image :: proc(dev: ^Device, rgba: []u8, w, h: int, quality: int = 92) -> bool {
	if dev == nil || !dev.model.has_images || dev.model.format != .JPEG { return false }
	ew, eh := full_screen_size(dev.model)
	if ew <= 0 || w != ew || h != eh { return false }
	encoded := render.encode_jpeg(rgba, w, h, quality, dev.model.flip_x, dev.model.flip_y)
	if encoded == nil { return false }
	defer delete(encoded)
	return send_full_screen(dev, encoded)
}

set_key_image :: proc(dev: ^Device, key: int, rgba: []u8, w, h: int) -> bool {
	if !dev.model.has_images || key < 0 || key >= dev.model.keys {
		return true
	}
	rotated: []u8
	src := rgba
	if dev.model.pid == 0x0063 || dev.model.pid == 0x0090 || dev.model.pid == 0x00b3 || mirabox_key(dev.model.pid) {
		rotated = render.rotate_rgba90(rgba, w, h)
		src = rotated
	}
	encoded: []u8
	switch dev.model.format {
	case .JPEG:
		encoded = render.encode_jpeg(src, w, h, 92, dev.model.flip_x, dev.model.flip_y)
	case .BMP:
		encoded = render.encode_bmp(src, w, h, dev.model.flip_x, dev.model.flip_y)
	case .None:
		if rotated != nil { delete(rotated) }
		return true
	}
	if rotated != nil { delete(rotated) }
	if encoded == nil {
		return false
	}
	defer delete(encoded)
	return send_image(dev, key, encoded)
}


// fill_lcd paints the panel background. It clears any full-screen image left by
// a previous process/benchmark so key tiles do not show stale art behind their
// rounded corners.
fill_lcd :: proc(dev: ^Device, color: render.Color) -> bool {
	if dev == nil || !dev.model.has_images || dev.model.protocol == .V1 || mirabox_key(dev.model.pid) { return false }
	payload: [32]u8
	payload[0] = 0x03
	payload[1] = 0x05
	payload[2] = color.r
	payload[3] = color.g
	payload[4] = color.b
	return feature_set(dev, payload[:])
}

set_brightness :: proc(dev: ^Device, percent: int) -> bool {
	if !dev.model.has_brightness {
		return true
	}
	p := clamp(percent, 0, 100)
	if mirabox_key(dev.model.pid) {
		sync.mutex_lock(&dev.write_mutex)
		defer sync.mutex_unlock(&dev.write_mutex)
		return mirabox_write(dev, []u8{0x43, 0x52, 0x54, 0x00, 0x00, 0x4c, 0x49, 0x47, 0x00, 0x00, u8(p), 0x00})
	}
	if dev.model.protocol == .V1 {
		payload: [17]u8
		payload[0] = 0x05
		payload[1] = 0x55
		payload[2] = 0xAA
		payload[3] = 0xD1
		payload[4] = 0x01
		payload[5] = u8(p)
		return feature_set(dev, payload[:])
	}
	payload: [32]u8
	payload[0] = 0x03
	payload[1] = 0x08
	payload[2] = u8(p)
	return feature_set(dev, payload[:])
}

drain_events :: proc(dev: ^Device) -> []Key_Event {
	sync.mutex_lock(&dev.events_mutex)
	defer sync.mutex_unlock(&dev.events_mutex)
	if len(dev.events) == 0 {
		return nil
	}
	out := make([]Key_Event, len(dev.events))
	copy(out, dev.events[:])
	clear(&dev.events)
	return out
}
