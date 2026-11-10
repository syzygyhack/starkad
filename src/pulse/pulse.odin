// Runtime-loaded libpulse audio backend.
//
// PulseAudio development headers are not required: libpulse.so.0 is opened with
// dlopen() and every entry point is resolved with dlsym(). The context runs on
// a pa_mainloop owned by the app loop. Actions drive short synchronous
// operations, while pump() services subscriptions and reconnects with bounded
// exponential backoff. Default sink/source names are re-resolved after server
// events so mute keys follow device switches.
package pulse

import "base:runtime"
import "core:c"
import "core:strings"
import "core:sys/posix"
import "core:time"

PA_Mainloop :: distinct rawptr
PA_Mainloop_Api :: distinct rawptr
PA_Context :: distinct rawptr
PA_Operation :: distinct rawptr

PA_Context_State :: enum c.int {
	UNCONNECTED = 0,
	CONNECTING  = 1,
	AUTHORIZING = 2,
	SETTING_NAME = 3,
	READY       = 4,
	FAILED      = 5,
	TERMINATED  = 6,
}

PA_Operation_State :: enum c.int {
	RUNNING   = 0,
	DONE      = 1,
	CANCELLED = 2,
}

// libpulse ABI values (subscription masks are not sequential facilities).
PA_SUBSCRIPTION_MASK_SERVER :: c.int(0x0080)
PA_SUBSCRIPTION_MASK_SINK   :: c.int(0x0001)
PA_SUBSCRIPTION_MASK_SOURCE :: c.int(0x0002)

PA_SUBSCRIPTION_EVENT_FACILITY_MASK :: c.int(0x000F)
PA_SUBSCRIPTION_EVENT_SERVER        :: c.int(0x0007)
PA_SUBSCRIPTION_EVENT_SINK          :: c.int(0x0000)
PA_SUBSCRIPTION_EVENT_SOURCE        :: c.int(0x0001)

PA_VOLUME_NORM :: u32(0x10000)
PA_CHANNELS_MAX :: 32
VOLUME_STEP :: u32((PA_VOLUME_NORM * 5 + 50) / 100)

// Public libpulse ABI structures. Only the leading fields needed by this
// backend are declared; the callback pointers are never indexed as arrays.
PA_Sample_Spec :: struct {
	format:   c.int,
	rate:     u32,
	channels: u8,
	_pad:     [3]u8,
}

PA_Channel_Map :: struct {
	channels:  u8,
	_pad:      [3]u8,
	positions: [PA_CHANNELS_MAX]c.int,
}

PA_CVolume :: struct {
	channels: u8,
	_pad:     [3]u8,
	values:   [PA_CHANNELS_MAX]u32,
}

PA_Server_Info :: struct {
	user_name:           cstring,
	host_name:           cstring,
	server_version:      cstring,
	server_name:         cstring,
	sample_spec:         PA_Sample_Spec,
	default_sink_name:   cstring,
	default_source_name: cstring,
	cookie:              u32,
}

PA_Sink_Info :: struct {
	name:          cstring,
	index:         u32,
	_pad0:         u32,
	description:   cstring,
	sample_spec:   PA_Sample_Spec,
	channel_map:   PA_Channel_Map,
	owner_module:  u32,
	volume:        PA_CVolume,
	mute:          c.int,
}

PA_Source_Info :: struct {
	name:          cstring,
	index:         u32,
	_pad0:         u32,
	description:   cstring,
	sample_spec:   PA_Sample_Spec,
	channel_map:   PA_Channel_Map,
	owner_module:  u32,
	volume:        PA_CVolume,
	mute:          c.int,
}

PA_Context_Notify_Cb :: proc "c" (ctx: PA_Context, user_data: rawptr)
PA_Context_Subscribe_Cb :: proc "c" (ctx: PA_Context, event: c.int, index: u32, user_data: rawptr)
PA_Context_Success_Cb :: proc "c" (ctx: PA_Context, success: c.int, user_data: rawptr)
PA_Server_Info_Cb :: proc "c" (ctx: PA_Context, info: ^PA_Server_Info, user_data: rawptr)
PA_Sink_Info_Cb :: proc "c" (ctx: PA_Context, info: ^PA_Sink_Info, eol: c.int, user_data: rawptr)
PA_Source_Info_Cb :: proc "c" (ctx: PA_Context, info: ^PA_Source_Info, eol: c.int, user_data: rawptr)

@(private)
lib_handle: posix.Symbol_Table
@(private)
lib_loaded: bool
@(private)
lib_failed: bool
@(private)
load_error: string

@(private)
mainloop: PA_Mainloop
@(private)
mainloop_api: PA_Mainloop_Api
@(private)
pa_ctx: PA_Context
@(private)
context_state: PA_Context_State = .UNCONNECTED
@(private)
subscribed: bool
@(private)
default_sink: string
@(private)
default_source: string
@(private)
defaults_dirty: bool
@(private)
server_generation: u64

@(private)
retry_scheduled: bool
@(private)
next_retry: time.Time
@(private)
retry_delay: time.Duration = 250 * time.Millisecond

@(private)
pa_mainloop_new: proc "c" () -> PA_Mainloop
@(private)
pa_mainloop_free: proc "c" (m: PA_Mainloop)
@(private)
pa_mainloop_get_api: proc "c" (m: PA_Mainloop) -> PA_Mainloop_Api
@(private)
pa_mainloop_iterate: proc "c" (m: PA_Mainloop, block: c.int, retval: ^c.int) -> c.int
@(private)
pa_context_new: proc "c" (api: PA_Mainloop_Api, name: cstring) -> PA_Context
@(private)
pa_context_unref: proc "c" (ctx: PA_Context)
@(private)
pa_context_disconnect: proc "c" (ctx: PA_Context)
@(private)
pa_context_connect: proc "c" (ctx: PA_Context, server: cstring, flags: c.int, api: PA_Mainloop_Api) -> c.int
@(private)
pa_context_get_state: proc "c" (ctx: PA_Context) -> c.int
@(private)
pa_context_errno: proc "c" (ctx: PA_Context) -> c.int
@(private)
pa_strerror: proc "c" (error: c.int) -> cstring
@(private)
pa_context_set_state_callback: proc "c" (ctx: PA_Context, cb: PA_Context_Notify_Cb, user_data: rawptr)
@(private)
pa_context_set_subscribe_callback: proc "c" (ctx: PA_Context, cb: PA_Context_Subscribe_Cb, user_data: rawptr)
@(private)
pa_context_subscribe: proc "c" (ctx: PA_Context, mask: c.int, cb: PA_Context_Success_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_get_server_info: proc "c" (ctx: PA_Context, cb: PA_Server_Info_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_get_sink_info_by_name: proc "c" (ctx: PA_Context, name: cstring, cb: PA_Sink_Info_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_get_source_info_by_name: proc "c" (ctx: PA_Context, name: cstring, cb: PA_Source_Info_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_set_sink_volume_by_name: proc "c" (ctx: PA_Context, name: cstring, volume: ^PA_CVolume, cb: PA_Context_Success_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_set_source_volume_by_name: proc "c" (ctx: PA_Context, name: cstring, volume: ^PA_CVolume, cb: PA_Context_Success_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_set_sink_mute_by_name: proc "c" (ctx: PA_Context, name: cstring, mute: c.int, cb: PA_Context_Success_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_context_set_source_mute_by_name: proc "c" (ctx: PA_Context, name: cstring, mute: c.int, cb: PA_Context_Success_Cb, user_data: rawptr) -> PA_Operation
@(private)
pa_operation_cancel: proc "c" (op: PA_Operation)
@(private)
pa_operation_unref: proc "c" (op: PA_Operation)

@(private)
sym :: proc(handle: posix.Symbol_Table, name: cstring) -> rawptr {
	return posix.dlsym(handle, name)
}

@(private)
load_library :: proc() -> bool {
	if lib_loaded { return true }
	if lib_failed { return false }

	names := []cstring{"libpulse.so.0", "libpulse.so"}
	handle: posix.Symbol_Table
	for name in names {
		handle = posix.dlopen(name, posix.RTLD_Flags{.NOW})
		if handle != nil { break }
	}
	if handle == nil {
		lib_failed = true
		if e := posix.dlerror(); e != nil {
			load_error = strings.clone(string(e))
		}
		return false
	}

	pa_mainloop_new = cast(proc "c" () -> PA_Mainloop)sym(handle, "pa_mainloop_new")
	pa_mainloop_free = cast(proc "c" (PA_Mainloop))sym(handle, "pa_mainloop_free")
	pa_mainloop_get_api = cast(proc "c" (PA_Mainloop) -> PA_Mainloop_Api)sym(handle, "pa_mainloop_get_api")
	pa_mainloop_iterate = cast(proc "c" (PA_Mainloop, c.int, ^c.int) -> c.int)sym(handle, "pa_mainloop_iterate")
	pa_context_new = cast(proc "c" (PA_Mainloop_Api, cstring) -> PA_Context)sym(handle, "pa_context_new")
	pa_context_unref = cast(proc "c" (PA_Context))sym(handle, "pa_context_unref")
	pa_context_disconnect = cast(proc "c" (PA_Context))sym(handle, "pa_context_disconnect")
	pa_context_connect = cast(proc "c" (PA_Context, cstring, c.int, PA_Mainloop_Api) -> c.int)sym(handle, "pa_context_connect")
	pa_context_get_state = cast(proc "c" (PA_Context) -> c.int)sym(handle, "pa_context_get_state")
	pa_context_errno = cast(proc "c" (PA_Context) -> c.int)sym(handle, "pa_context_errno")
	pa_strerror = cast(proc "c" (c.int) -> cstring)sym(handle, "pa_strerror")
	pa_context_set_state_callback = cast(proc "c" (PA_Context, PA_Context_Notify_Cb, rawptr))sym(handle, "pa_context_set_state_callback")
	pa_context_set_subscribe_callback = cast(proc "c" (PA_Context, PA_Context_Subscribe_Cb, rawptr))sym(handle, "pa_context_set_subscribe_callback")
	pa_context_subscribe = cast(proc "c" (PA_Context, c.int, PA_Context_Success_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_subscribe")
	pa_context_get_server_info = cast(proc "c" (PA_Context, PA_Server_Info_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_get_server_info")
	pa_context_get_sink_info_by_name = cast(proc "c" (PA_Context, cstring, PA_Sink_Info_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_get_sink_info_by_name")
	pa_context_get_source_info_by_name = cast(proc "c" (PA_Context, cstring, PA_Source_Info_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_get_source_info_by_name")
	pa_context_set_sink_volume_by_name = cast(proc "c" (PA_Context, cstring, ^PA_CVolume, PA_Context_Success_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_set_sink_volume_by_name")
	pa_context_set_source_volume_by_name = cast(proc "c" (PA_Context, cstring, ^PA_CVolume, PA_Context_Success_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_set_source_volume_by_name")
	pa_context_set_sink_mute_by_name = cast(proc "c" (PA_Context, cstring, c.int, PA_Context_Success_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_set_sink_mute_by_name")
	pa_context_set_source_mute_by_name = cast(proc "c" (PA_Context, cstring, c.int, PA_Context_Success_Cb, rawptr) -> PA_Operation)sym(handle, "pa_context_set_source_mute_by_name")
	pa_operation_cancel = cast(proc "c" (PA_Operation))sym(handle, "pa_operation_cancel")
	pa_operation_unref = cast(proc "c" (PA_Operation))sym(handle, "pa_operation_unref")

	required := []rawptr{
		rawptr(pa_mainloop_new),
		rawptr(pa_mainloop_free),
		rawptr(pa_mainloop_get_api),
		rawptr(pa_mainloop_iterate),
		rawptr(pa_context_new),
		rawptr(pa_context_unref),
		rawptr(pa_context_disconnect),
		rawptr(pa_context_connect),
		rawptr(pa_context_get_state),
		rawptr(pa_context_errno),
		rawptr(pa_strerror),
		rawptr(pa_context_set_state_callback),
		rawptr(pa_context_set_subscribe_callback),
		rawptr(pa_context_subscribe),
		rawptr(pa_context_get_server_info),
		rawptr(pa_context_get_sink_info_by_name),
		rawptr(pa_context_get_source_info_by_name),
		rawptr(pa_context_set_sink_volume_by_name),
		rawptr(pa_context_set_source_volume_by_name),
		rawptr(pa_context_set_sink_mute_by_name),
		rawptr(pa_context_set_source_mute_by_name),
		rawptr(pa_operation_cancel),
		rawptr(pa_operation_unref),
	}
	for p in required {
		if p == nil {
			_ = posix.dlclose(handle)
			lib_failed = true
			load_error = strings.clone("libpulse: required symbol missing")
			return false
		}
	}

	lib_handle = handle
	lib_loaded = true
	return true
}

// available reports whether libpulse.so.0 can be loaded. It does not connect.
available :: proc() -> bool {
	return load_library()
}

load_error_string :: proc() -> string {
	return load_error
}

@(private)
cstr :: proc(s: cstring) -> string {
	if s == nil { return "" }
	return string(s)
}

@(private)
set_default :: proc(field: ^string, value: cstring) {
	next := cstr(value)
	delete(field^)
	field^ = strings.clone(next)
}

@(private)
clear_defaults :: proc() {
	delete(default_sink)
	delete(default_source)
	default_sink = ""
	default_source = ""
}

@(private)
schedule_retry :: proc() {
	if retry_scheduled { return }
	retry_scheduled = true
	next_retry = time.time_add(time.now(), retry_delay)
	if retry_delay < 30 * time.Second {
		retry_delay = min(retry_delay * 2, 30 * time.Second)
	}
}

@(private)
destroy_context :: proc() {
	if pa_ctx != nil {
		if context_state != .UNCONNECTED {
			pa_context_disconnect(pa_ctx)
		}
		pa_context_unref(pa_ctx)
		pa_ctx = nil
	}
	context_state = .UNCONNECTED
	subscribed = false
	defaults_dirty = true
	clear_defaults()
}

@(private)
context_state_callback :: proc "c" (ctx: PA_Context, user_data: rawptr) {
	context = runtime.default_context()
	if ctx == nil { return }
	state := PA_Context_State(pa_context_get_state(ctx))
	context_state = state
	if state == .FAILED || state == .TERMINATED {
		defaults_dirty = true
		schedule_retry()
	}
}

@(private)
subscription_callback :: proc "c" (ctx: PA_Context, event: c.int, index: u32, user_data: rawptr) {
	context = runtime.default_context()
	facility := event & PA_SUBSCRIPTION_EVENT_FACILITY_MASK
	if facility == PA_SUBSCRIPTION_EVENT_SERVER ||
		facility == PA_SUBSCRIPTION_EVENT_SINK ||
		facility == PA_SUBSCRIPTION_EVENT_SOURCE {
		defaults_dirty = true
		server_generation += 1
	}
}

@(private)
Wait_Result :: struct {
	done:    bool,
	success: bool,
}

@(private)
success_callback :: proc "c" (ctx: PA_Context, success: c.int, user_data: rawptr) {
	context = runtime.default_context()
	w := cast(^Wait_Result)user_data
	if w == nil { return }
	w.success = success != 0
	w.done = true
}

@(private)
Server_Wait :: struct {
	done:   bool,
	found:  bool,
}

@(private)
server_info_callback :: proc "c" (ctx: PA_Context, info: ^PA_Server_Info, user_data: rawptr) {
	context = runtime.default_context()
	w := cast(^Server_Wait)user_data
	if w == nil { return }
	if info != nil {
		w.found = true
		set_default(&default_sink, info.default_sink_name)
		set_default(&default_source, info.default_source_name)
	}
	w.done = true
}

@(private)
Info_Wait :: struct {
	done:     bool,
	found:    bool,
	index:    u32,
	volume:   u32,
	channels: u8,
	mute:     bool,
	values:   [PA_CHANNELS_MAX]u32,
	peak:     u32,
}

@(private)
cvolume_max :: proc(volume: ^PA_CVolume) -> u32 {
	n := int(volume.channels)
	if n <= 0 || n > PA_CHANNELS_MAX { return 0 }
	peak := u32(0)
	for i in 0 ..< n { if volume.values[i] > peak { peak = volume.values[i] } }
	return peak
}

@(private)
cvolume_avg :: proc(volume: ^PA_CVolume) -> u32 {
	n := int(volume.channels)
	if n <= 0 || n > PA_CHANNELS_MAX { return 0 }
	sum: u64
	for i in 0 ..< n {
		sum += u64(volume.values[i])
	}
	return u32(sum / u64(n))
}

@(private)
sink_info_callback :: proc "c" (ctx: PA_Context, info: ^PA_Sink_Info, eol: c.int, user_data: rawptr) {
	context = runtime.default_context()
	w := cast(^Info_Wait)user_data
	if w == nil { return }
	if info != nil {
		w.found = true
		w.index = info.index
		w.channels = info.volume.channels
		w.volume = cvolume_avg(&info.volume)
		w.peak = cvolume_max(&info.volume)
		for i in 0 ..< PA_CHANNELS_MAX { w.values[i] = info.volume.values[i] }
		w.mute = info.mute != 0
	}
	if eol != 0 { w.done = true }
}

@(private)
source_info_callback :: proc "c" (ctx: PA_Context, info: ^PA_Source_Info, eol: c.int, user_data: rawptr) {
	context = runtime.default_context()
	w := cast(^Info_Wait)user_data
	if w == nil { return }
	if info != nil {
		w.found = true
		w.index = info.index
		w.channels = info.volume.channels
		w.volume = cvolume_avg(&info.volume)
		w.peak = cvolume_max(&info.volume)
		for i in 0 ..< PA_CHANNELS_MAX { w.values[i] = info.volume.values[i] }
		w.mute = info.mute != 0
	}
	if eol != 0 { w.done = true }
}

@(private)
wait_operation :: proc(op: PA_Operation, done: ^bool, timeout: time.Duration) -> bool {
	deadline := time.time_add(time.now(), timeout)
	for !done^ {
		if pa_ctx == nil { break }
		if context_state == .FAILED || context_state == .TERMINATED { break }
		if time.since(deadline) >= 0 { break }
		retval: c.int
		if pa_mainloop_iterate(mainloop, 0, &retval) < 0 { break }
		if !done^ { time.sleep(time.Millisecond) }
	}
	if done^ {
		pa_operation_unref(op)
		return true
	}
	// Cancel before dropping the reference so a late callback cannot touch the
	// stack-allocated wait state after this function returns.
	pa_operation_cancel(op)
	retval: c.int
	_ = pa_mainloop_iterate(mainloop, 0, &retval)
	pa_operation_unref(op)
	return false
}

@(private)
subscribe_state :: proc() -> bool {
	if pa_ctx == nil || context_state != .READY { return false }
	w: Wait_Result
	op := pa_context_subscribe(pa_ctx,
		PA_SUBSCRIPTION_MASK_SERVER | PA_SUBSCRIPTION_MASK_SINK | PA_SUBSCRIPTION_MASK_SOURCE,
		success_callback, rawptr(&w))
	if op == nil { return false }
	ok := wait_operation(op, &w.done, 750 * time.Millisecond)
	if ok && w.success {
		subscribed = true
		defaults_dirty = true
		return true
	}
	return false
}

@(private)
resolve_defaults :: proc(timeout: time.Duration) -> bool {
	if pa_ctx == nil || context_state != .READY { return false }
	w: Server_Wait
	op := pa_context_get_server_info(pa_ctx, server_info_callback, rawptr(&w))
	if op == nil { return false }
	ok := wait_operation(op, &w.done, timeout)
	if ok && w.found {
		defaults_dirty = false
		return true
	}
	return false
}

@(private)
wait_ready :: proc(timeout: time.Duration) -> bool {
	deadline := time.time_add(time.now(), timeout)
	for context_state != .READY {
		if pa_ctx == nil { return false }
		if context_state == .FAILED || context_state == .TERMINATED { return false }
		if time.since(deadline) >= 0 { return false }
		retval: c.int
		if pa_mainloop_iterate(mainloop, 0, &retval) < 0 { return false }
		if context_state != .READY { time.sleep(time.Millisecond) }
	}
	return true
}

@(private)
ensure_connected :: proc(timeout: time.Duration) -> bool {
	if !load_library() { return false }

	if pa_ctx != nil && context_state == .READY {
		return true
	}
	if pa_ctx != nil && (context_state == .FAILED || context_state == .TERMINATED) {
		destroy_context()
	}

	if pa_ctx == nil {
		if retry_scheduled && time.since(next_retry) < 0 {
			return false
		}
		if mainloop == nil {
			mainloop = pa_mainloop_new()
			if mainloop == nil {
				schedule_retry()
				return false
			}
			mainloop_api = pa_mainloop_get_api(mainloop)
			if mainloop_api == nil {
				pa_mainloop_free(mainloop)
				mainloop = nil
				schedule_retry()
				return false
			}
		}
		pa_ctx = pa_context_new(mainloop_api, "starkad")
		if pa_ctx == nil {
			schedule_retry()
			return false
		}
		context_state = .UNCONNECTED
		retry_scheduled = false
		pa_context_set_state_callback(pa_ctx, context_state_callback, nil)
		pa_context_set_subscribe_callback(pa_ctx, subscription_callback, nil)
		if pa_context_connect(pa_ctx, nil, c.int(1), nil) < 0 { // PA_CONTEXT_NOAUTOSPAWN
			destroy_context()
			schedule_retry()
			return false
		}
	}

	if !wait_ready(timeout) {
		if pa_ctx != nil && (context_state == .FAILED || context_state == .TERMINATED) {
			destroy_context()
			schedule_retry()
		}
		return false
	}

	retry_scheduled = false
	retry_delay = 250 * time.Millisecond
	next_retry = time.Time{}
	if !subscribed {
		_ = subscribe_state()
	}
	return context_state == .READY
}

@(private)
ensure_ready :: proc(timeout: time.Duration) -> bool {
	if !ensure_connected(timeout) { return false }
	if !subscribed {
		_ = subscribe_state()
	}
	// Always resolve the current defaults before an action. This makes mute and
	// volume keys follow a sink/source switch even if the app loop has not yet
	// dispatched the subscription event.
	if !resolve_defaults(750 * time.Millisecond) {
		return len(default_sink) > 0 || len(default_source) > 0
	}
	return true
}

// refresh_defaults re-reads the server's current default sink/source.
refresh_defaults :: proc() -> bool {
	if !ensure_ready(750 * time.Millisecond) { return false }
	return resolve_defaults(750 * time.Millisecond)
}

// connected reports whether a live PulseAudio/PipeWire-pulse context is ready.
connected :: proc() -> bool {
	return pa_ctx != nil && context_state == .READY
}

// probe attempts a short connection. It is used by capability detection so the
// preferred backend reflects what can actually connect in this session.
probe :: proc() -> bool {
	if !ensure_connected(750 * time.Millisecond) { return false }
	if !subscribed {
		_ = subscribe_state()
	}
	_ = resolve_defaults(750 * time.Millisecond)
	return true
}

// pump services the mainloop, subscriptions, and bounded reconnect attempts.
// Call it from the app loop; it never blocks for long.
pump :: proc() -> bool {
	if !load_library() { return false }
	if !ensure_connected(20 * time.Millisecond) { return false }
	retval: c.int
	if pa_mainloop_iterate(mainloop, 0, &retval) < 0 {
		destroy_context()
		schedule_retry()
		return false
	}
	if defaults_dirty {
		_ = resolve_defaults(250 * time.Millisecond)
	}
	return context_state == .READY
}

default_sink_name :: proc() -> string {
	return strings.clone(default_sink)
}

default_source_name :: proc() -> string {
	return strings.clone(default_source)
}

server_generation_value :: proc() -> u64 {
	return server_generation
}

Info :: struct {
	volume:   u32,
	channels: u8,
	mute:     bool,
	index:    u32,
	values:   [PA_CHANNELS_MAX]u32,
	peak:     u32,
}

@(private)
default_for :: proc(target: string) -> string {
	if target == "mic" || target == "source" || target == "microphone" {
		return default_source
	}
	return default_sink
}

@(private)
get_info :: proc(target: string) -> (Info, bool) {
	if !ensure_ready(750 * time.Millisecond) { return {}, false }
	name := default_for(target)
	if len(name) == 0 {
		_ = resolve_defaults(750 * time.Millisecond)
		name = default_for(target)
	}
	if len(name) == 0 { return {}, false }

	cname := strings.clone_to_cstring(name)
	defer delete(cname)
	w: Info_Wait
	op: PA_Operation
	if target == "mic" || target == "source" || target == "microphone" {
		op = pa_context_get_source_info_by_name(pa_ctx, cname, source_info_callback, rawptr(&w))
	} else {
		op = pa_context_get_sink_info_by_name(pa_ctx, cname, sink_info_callback, rawptr(&w))
	}
	if op == nil { return {}, false }
	ok := wait_operation(op, &w.done, 750 * time.Millisecond)
	if !ok || !w.found { return {}, false }
	return Info{volume = w.volume, channels = w.channels, mute = w.mute, index = w.index, values = w.values, peak = w.peak}, true
}

get_volume :: proc(target: string) -> (u32, bool) {
	info, ok := get_info(target)
	if !ok { return 0, false }
	return info.volume, true
}

get_mute :: proc(target: string) -> (bool, bool) {
	info, ok := get_info(target)
	if !ok { return false, false }
	return info.mute, true
}

@(private)
apply_volume :: proc(target: string, channels: u8, value: u32) -> bool {
	name := default_for(target)
	if len(name) == 0 { return false }
	n := int(channels)
	if n <= 0 || n > PA_CHANNELS_MAX { n = 2 }
	volume: PA_CVolume
	volume.channels = u8(n)
	for i in 0 ..< n {
		volume.values[i] = value
	}
	cname := strings.clone_to_cstring(name)
	defer delete(cname)
	w: Wait_Result
	var: PA_Operation
	if target == "mic" || target == "source" || target == "microphone" {
		var = pa_context_set_source_volume_by_name(pa_ctx, cname, &volume, success_callback, rawptr(&w))
	} else {
		var = pa_context_set_sink_volume_by_name(pa_ctx, cname, &volume, success_callback, rawptr(&w))
	}
	if var == nil { return false }
	ok := wait_operation(var, &w.done, 750 * time.Millisecond)
	return ok && w.success
}

@(private)
apply_volume_scaled :: proc(target: string, info: Info, value: u32) -> bool {
	name := default_for(target)
	if len(name) == 0 { return false }
	n := int(info.channels)
	if n <= 0 || n > PA_CHANNELS_MAX { n = 2 }
	volume: PA_CVolume
	volume.channels = u8(n)
	for i in 0 ..< n {
		v := value
		if info.peak > 0 {
			next := (u64(info.values[i]) * u64(value)) / u64(info.peak)
			if next > u64(PA_VOLUME_NORM) { next = u64(PA_VOLUME_NORM) }
			v = u32(next)
		}
		volume.values[i] = v
	}
	cname := strings.clone_to_cstring(name)
	defer delete(cname)
	w: Wait_Result
	var: PA_Operation
	if target == "mic" || target == "source" || target == "microphone" {
		var = pa_context_set_source_volume_by_name(pa_ctx, cname, &volume, success_callback, rawptr(&w))
	} else {
		var = pa_context_set_sink_volume_by_name(pa_ctx, cname, &volume, success_callback, rawptr(&w))
	}
	if var == nil { return false }
	ok := wait_operation(var, &w.done, 750 * time.Millisecond)
	return ok && w.success
}

set_volume :: proc(target: string, value: u32) -> bool {
	info, ok := get_info(target)
	if !ok { return false }
	return apply_volume_scaled(target, info, min(value, PA_VOLUME_NORM))
}

@(private)
apply_mute :: proc(target: string, muted: bool) -> bool {
	name := default_for(target)
	if len(name) == 0 { return false }
	cname := strings.clone_to_cstring(name)
	defer delete(cname)
	w: Wait_Result
	var: PA_Operation
	if target == "mic" || target == "source" || target == "microphone" {
		var = pa_context_set_source_mute_by_name(pa_ctx, cname, muted ? 1 : 0, success_callback, rawptr(&w))
	} else {
		var = pa_context_set_sink_mute_by_name(pa_ctx, cname, muted ? 1 : 0, success_callback, rawptr(&w))
	}
	if var == nil { return false }
	ok := wait_operation(var, &w.done, 750 * time.Millisecond)
	return ok && w.success
}

set_mute :: proc(target: string, muted: bool) -> bool {
	if !ensure_ready(750 * time.Millisecond) { return false }
	return apply_mute(target, muted)
}

// set_mute_by_name pins a device name so a push-to-talk release cannot mute a
// different default device if the user switches headsets while holding the key.
set_mute_by_name :: proc(target, name: string, muted: bool) -> bool {
	if len(name) == 0 { return set_mute(target, muted) }
	if !ensure_ready(750 * time.Millisecond) { return false }
	cname := strings.clone_to_cstring(name)
	defer delete(cname)
	w: Wait_Result
	var: PA_Operation
	if target == "mic" || target == "source" || target == "microphone" {
		var = pa_context_set_source_mute_by_name(pa_ctx, cname, muted ? 1 : 0, success_callback, rawptr(&w))
	} else {
		var = pa_context_set_sink_mute_by_name(pa_ctx, cname, muted ? 1 : 0, success_callback, rawptr(&w))
	}
	if var == nil { return false }
	ok := wait_operation(var, &w.done, 750 * time.Millisecond)
	return ok && w.success
}

toggle_mute :: proc(target: string) -> bool {
	muted, ok := get_mute(target)
	if !ok { return false }
	return apply_mute(target, !muted)
}

// run_volume implements the up/down/mute action modes on the default sink.
run_volume :: proc(mode: string) -> bool {
	info, ok := get_info("speaker")
	if !ok { return false }
	switch mode {
	case "up":
		if info.peak >= PA_VOLUME_NORM { return true }
		next := info.peak + VOLUME_STEP
		if next > PA_VOLUME_NORM { next = PA_VOLUME_NORM }
		return apply_volume_scaled("speaker", info, next)
	case "down":
		next := u32(0)
		if info.peak > VOLUME_STEP { next = info.peak - VOLUME_STEP }
		return apply_volume_scaled("speaker", info, next)
	case "mute":
		return apply_mute("speaker", !info.mute)
	}
	return false
}

// run_mute toggles the default sink or source mute state.
run_mute :: proc(target: string) -> bool {
	return toggle_mute(target)
}

// mute_state returns the current default sink/source mute state. The bool is
// false when the state could not be read.
mute_state :: proc(target: string) -> (bool, bool) {
	return get_mute(target)
}

// shutdown releases the context, mainloop and the dlopen handle.
shutdown :: proc() {
	destroy_context()
	if mainloop != nil {
		pa_mainloop_free(mainloop)
		mainloop = nil
		mainloop_api = nil
	}
	clear_defaults()
	retry_scheduled = false
	next_retry = time.Time{}
	retry_delay = 250 * time.Millisecond
	subscribed = false
	defaults_dirty = false
	server_generation = 0
	if lib_loaded && lib_handle != nil {
		_ = posix.dlclose(lib_handle)
		lib_handle = nil
		lib_loaded = false
		lib_failed = false
	}
}
