package device

Image_Format :: enum {
	None,
	JPEG,
	BMP,
}

Protocol :: enum {
	V1,
	V2,
}

Model :: struct {
	pid:           u16,
	name:          string,
	keys:          int,
	cols:          int,
	rows:          int,
	key_w:         int,
	key_h:         int,
	format:        Image_Format,
	protocol:      Protocol,
	report_len:    int,
	header_len:    int,
	flip_x:        bool,
	flip_y:        bool,
	key_hflip:     bool,
	has_images:    bool,
	has_brightness: bool,
	dials:         int,
	touch_keys:    int,
	experimental:  bool,
}

MODELS := []Model {
	{0x0060, "Stream Deck Original", 15, 5, 3, 72, 72, .BMP, .V1, 8191, 16, true, true, true, true, true, 0, 0, false},
	{0x0063, "Stream Deck Mini", 6, 3, 2, 80, 80, .BMP, .V1, 1024, 16, false, true, false, true, true, 0, 0, false},
	{0x006c, "Stream Deck XL", 32, 8, 4, 96, 96, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 0, false},
	{0x006d, "Stream Deck Original V2", 15, 5, 3, 72, 72, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 0, false},
	{0x0080, "Stream Deck MK.2", 15, 5, 3, 72, 72, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 0, false},
	{0x0084, "Stream Deck Plus", 8, 4, 2, 120, 120, .JPEG, .V2, 1024, 8, false, false, false, true, true, 4, 0, true},
	{0x0086, "Stream Deck Pedal", 3, 3, 1, 0, 0, .None, .V2, 1024, 8, false, false, false, false, false, 0, 0, false},
	{0x008f, "Stream Deck XL V2", 32, 8, 4, 96, 96, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 0, false},
	{0x0090, "Stream Deck Mini MK.2", 6, 3, 2, 80, 80, .BMP, .V1, 1024, 16, false, true, false, true, true, 0, 0, false},
	{0x009a, "Stream Deck Neo", 8, 4, 2, 96, 96, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 2, true},
	{0x00aa, "Stream Deck Studio", 32, 16, 2, 80, 120, .JPEG, .V2, 1024, 8, false, false, false, true, true, 2, 0, true},
	{0x00a5, "Stream Deck MK.2 Scissor", 15, 5, 3, 72, 72, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 0, false},
	{0x00b9, "Stream Deck MK.2 V2", 15, 5, 3, 72, 72, .JPEG, .V2, 1024, 8, true, true, false, true, true, 0, 0, false},
	{0x00b3, "Stream Deck Mini Discord", 6, 3, 2, 80, 80, .BMP, .V1, 1024, 16, false, true, false, true, true, 0, 0, false},
	// Non-Elgato deck using the Stream Dock protocol. Driver ported from the
	// Public protocol facts cross-checked against StreamController; this is an
	// independent implementation and ships no StreamController code. Experimental
	// until tested on hardware.
	{0x6670, "Mirabox Stream Dock 293S", 18, 6, 3, 85, 85, .JPEG, .V2, 512, 0, false, false, false, true, true, 0, 0, true},
}

sdk_type :: proc(pid: u16) -> int {
	switch pid {
	case 0x0063, 0x0090, 0x00b3:
		return 1
	case 0x006c, 0x008f:
		return 2
	case 0x0086:
		return 5
	case 0x0084:
		return 7
	case 0x009a:
		return 9
	case 0x00c6:
		return 13
	}
	return 0
}

mirabox_key :: proc(pid: u16) -> bool {
	return pid == 0x6670
}

mirabox_key_id :: proc(key: int) -> u8 {
	ids := [18]u8{0x0d, 0x0a, 0x07, 0x04, 0x01, 0x10, 0x0e, 0x0b, 0x08, 0x05, 0x02, 0x11, 0x0f, 0x0c, 0x09, 0x06, 0x03, 0x12}
	return ids[clamp(key, 0, 17)]
}

mirabox_key_index :: proc(id: u8) -> (int, bool) {
	ids := [18]u8{0x0d, 0x0a, 0x07, 0x04, 0x01, 0x10, 0x0e, 0x0b, 0x08, 0x05, 0x02, 0x11, 0x0f, 0x0c, 0x09, 0x06, 0x03, 0x12}
	for value, i in ids {
		if value == id { return i, true }
	}
	return 0, false
}

find_model :: proc(pid: u16) -> (Model, bool) {
	for m in MODELS {
		if m.pid == pid {
			return m, true
		}
	}
	return {}, false
}

Device_Info :: struct {
	path:       string,
	serial:     string,
	firmware:   string,
	name:       string,
	product_id: u16,
	model:      Model,
}

Key_Event :: struct {
	index:     int,
	down:      bool,
	timestamp: i64,
}

Model_Support :: enum {
	Validated,
	Supported,
	Experimental,
}

// The model table describes what the transport can address. Only MK.2 has been
// physically validated for this beta; do not let the existence of a PID imply
// that touch strips or dial rotation have been tested.
model_support :: proc(m: Model) -> Model_Support {
	if m.pid == 0x0080 || m.pid == 0x00a5 || m.pid == 0x00b9 {
		return .Validated
	}
	if m.pid == 0x6670 { return .Experimental }
	if m.experimental {
		return .Experimental
	}
	return .Supported
}

model_support_name :: proc(s: Model_Support) -> string {
	switch s {
	case .Validated: return "Validated on hardware"
	case .Supported: return "Supported key grid"
	case .Experimental: return "Experimental"
	}
	return "Unknown"
}
