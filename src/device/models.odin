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
