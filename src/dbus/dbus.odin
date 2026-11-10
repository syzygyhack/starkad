// Runtime-loaded libdbus-1 layer.
//
// The build host does not need libdbus development headers or a link-time
// libdbus dependency: the library is opened with dlopen() and every entry point
// is resolved with dlsym(). The connection is owned by the app loop, which
// calls pump() from its normal frame update. This keeps watches/timeouts out of
// a second thread while still using the standard libdbus dispatcher.
package dbus

import "core:c"
import "base:runtime"
import "core:strings"
import "core:sys/posix"
import "core:time"

DBus_Connection :: distinct rawptr
DBus_Message :: distinct rawptr

// Public libdbus structures. These layouts are part of the stable libdbus ABI;
// the development headers are not required at build time.
DBus_Error :: struct {
	name:        cstring,
	message:     cstring,
	dummy_bits:  u32,
	padding2:    i32,
	pad:         rawptr, // libdbus writes a full 32-byte object on amd64
}

DBus_Message_Iter :: struct {
	dummy1:  rawptr,
	dummy2:  rawptr,
	dummy3:  u32,
	dummy4:  i32,
	dummy5:  i32,
	dummy6:  i32,
	dummy7:  i32,
	dummy8:  i32,
	dummy9:  i32,
	dummy10: i32,
	dummy11: i32,
	pad1:    i32,
	pad2:    i32,
	pad3:    rawptr,
}

DBus_Handler_Result :: enum c.int {
	HANDLED         = 0,
	NOT_YET_HANDLED = 1,
	NEED_MEMORY     = 2,
}

DBus_Message_Type :: enum c.int {
	INVALID       = 0,
	METHOD_CALL   = 1,
	METHOD_RETURN = 2,
	ERROR         = 3,
	SIGNAL        = 4,
}

DBus_Bus_Type :: enum c.int {
	SESSION = 0,
	SYSTEM  = 1,
	STARTER = 2,
}

DBUS_TYPE_INVALID      :: c.int(0)
DBUS_TYPE_STRING       :: c.int('s')
DBUS_TYPE_OBJECT_PATH  :: c.int('o')
DBUS_TYPE_SIGNATURE    :: c.int('g')
DBUS_TYPE_UINT32       :: c.int('u')
DBUS_TYPE_INT32        :: c.int('i')
DBUS_TYPE_UINT64       :: c.int('t')
DBUS_TYPE_INT64        :: c.int('x')
DBUS_TYPE_BOOLEAN      :: c.int('b')
DBUS_TYPE_ARRAY        :: c.int('a')
DBUS_TYPE_DICT_ENTRY   :: c.int('e')
DBUS_TYPE_VARIANT      :: c.int('v')

Filter_Fn :: proc "c" (connection: DBus_Connection, message: DBus_Message, user_data: rawptr) -> c.int

Signal_Callback :: proc(message: DBus_Message, user_data: rawptr) -> bool

Signal_Listener :: struct {
	iface:    string,
	member:   string,
	path:     string, // empty means any path
	callback: Signal_Callback,
	user_data: rawptr,
}

Empty_Dict :: struct {}

Arg :: union {
	string,
	u32,
	bool,
	Empty_Dict,
}

@(private)
lib_handle: posix.Symbol_Table
@(private)
lib_loaded: bool
@(private)
lib_failed: bool
@(private)
load_error: string

@(private)
threads_ready: bool

@(private)
connection: DBus_Connection
@(private)
connection_ready: bool
@(private)
last_connect_attempt: time.Time
@(private)
connect_attempted: bool

@(private)
listeners: [dynamic]Signal_Listener
@(private)
listeners_ready: bool

@(private)
filter_installed: bool
@(private)
dispatching: bool
@(private)
reset_pending: bool
@(private)
connection_generation: u64

@(private)
dbus_threads_init_default: proc "c" () -> u32
@(private)
dbus_bus_get: proc "c" (bus_type: c.int, error: ^DBus_Error) -> DBus_Connection
@(private)
dbus_connection_set_exit_on_disconnect: proc "c" (connection: DBus_Connection, exit_on_disconnect: u32)
@(private)
dbus_connection_unref: proc "c" (connection: DBus_Connection)
@(private)
dbus_connection_flush: proc "c" (connection: DBus_Connection)
@(private)
dbus_connection_read_write_dispatch: proc "c" (connection: DBus_Connection, timeout_milliseconds: c.int) -> u32
@(private)
dbus_connection_dispatch: proc "c" (connection: DBus_Connection) -> c.int
@(private)
dbus_connection_get_dispatch_status: proc "c" (connection: DBus_Connection) -> c.int
@(private)
dbus_connection_get_is_connected: proc "c" (connection: DBus_Connection) -> u32
@(private)
dbus_connection_add_filter: proc "c" (connection: DBus_Connection, filter: Filter_Fn, user_data: rawptr, free_data: rawptr) -> u32
@(private)
dbus_connection_remove_filter: proc "c" (connection: DBus_Connection, filter: Filter_Fn, user_data: rawptr)
@(private)
dbus_bus_add_match: proc "c" (connection: DBus_Connection, rule: cstring, error: ^DBus_Error)
@(private)
dbus_bus_remove_match: proc "c" (connection: DBus_Connection, rule: cstring, error: ^DBus_Error)
@(private)
dbus_bus_get_unique_name: proc "c" (connection: DBus_Connection) -> cstring
@(private)
dbus_error_init: proc "c" (error: ^DBus_Error)
@(private)
dbus_error_free: proc "c" (error: ^DBus_Error)
@(private)
dbus_error_is_set: proc "c" (error: ^DBus_Error) -> u32
@(private)
dbus_message_unref: proc "c" (message: DBus_Message)
@(private)
dbus_message_new_method_call: proc "c" (destination: cstring, path: cstring, iface: cstring, method: cstring) -> DBus_Message
@(private)
dbus_message_get_type: proc "c" (message: DBus_Message) -> c.int
@(private)
dbus_message_get_sender: proc "c" (message: DBus_Message) -> cstring
@(private)
dbus_message_get_path: proc "c" (message: DBus_Message) -> cstring
@(private)
dbus_message_get_interface: proc "c" (message: DBus_Message) -> cstring
@(private)
dbus_message_get_member: proc "c" (message: DBus_Message) -> cstring
@(private)
dbus_message_is_signal: proc "c" (message: DBus_Message, iface: cstring, member: cstring) -> u32
@(private)
dbus_connection_send_with_reply_and_block: proc "c" (connection: DBus_Connection, message: DBus_Message, timeout_milliseconds: c.int, error: ^DBus_Error) -> DBus_Message
@(private)
dbus_message_iter_init: proc "c" (message: DBus_Message, iter: ^DBus_Message_Iter) -> u32
@(private)
dbus_message_iter_init_append: proc "c" (message: DBus_Message, iter: ^DBus_Message_Iter)
@(private)
dbus_message_iter_append_basic: proc "c" (iter: ^DBus_Message_Iter, type: c.int, value: rawptr) -> u32
@(private)
dbus_message_iter_open_container: proc "c" (iter: ^DBus_Message_Iter, type: c.int, contained_signature: cstring, sub: ^DBus_Message_Iter) -> u32
@(private)
dbus_message_iter_close_container: proc "c" (iter: ^DBus_Message_Iter, sub: ^DBus_Message_Iter) -> u32
@(private)
dbus_message_iter_get_arg_type: proc "c" (iter: ^DBus_Message_Iter) -> c.int
@(private)
dbus_message_iter_get_basic: proc "c" (iter: ^DBus_Message_Iter, value: rawptr)
@(private)
dbus_message_iter_recurse: proc "c" (iter: ^DBus_Message_Iter, sub: ^DBus_Message_Iter)
@(private)
dbus_message_iter_next: proc "c" (iter: ^DBus_Message_Iter) -> u32

@(private)
sym :: proc(handle: posix.Symbol_Table, name: cstring) -> rawptr {
	return posix.dlsym(handle, name)
}

@(private)
load_library :: proc() -> bool {
	if lib_loaded { return true }
	if lib_failed { return false }

	names := []cstring{"libdbus-1.so.3", "libdbus-1.so", "libdbus-1.so.3.38.3"}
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

	dbus_threads_init_default = cast(proc "c" () -> u32)sym(handle, "dbus_threads_init_default")
	dbus_bus_get = cast(proc "c" (c.int, ^DBus_Error) -> DBus_Connection)sym(handle, "dbus_bus_get")
	dbus_connection_set_exit_on_disconnect = cast(proc "c" (DBus_Connection, u32))sym(handle, "dbus_connection_set_exit_on_disconnect")
	dbus_connection_unref = cast(proc "c" (DBus_Connection))sym(handle, "dbus_connection_unref")
	dbus_connection_flush = cast(proc "c" (DBus_Connection))sym(handle, "dbus_connection_flush")
	dbus_connection_read_write_dispatch = cast(proc "c" (DBus_Connection, c.int) -> u32)sym(handle, "dbus_connection_read_write_dispatch")
	dbus_connection_dispatch = cast(proc "c" (DBus_Connection) -> c.int)sym(handle, "dbus_connection_dispatch")
	dbus_connection_get_dispatch_status = cast(proc "c" (DBus_Connection) -> c.int)sym(handle, "dbus_connection_get_dispatch_status")
	dbus_connection_get_is_connected = cast(proc "c" (DBus_Connection) -> u32)sym(handle, "dbus_connection_get_is_connected")
	dbus_connection_add_filter = cast(proc "c" (DBus_Connection, Filter_Fn, rawptr, rawptr) -> u32)sym(handle, "dbus_connection_add_filter")
	dbus_connection_remove_filter = cast(proc "c" (DBus_Connection, Filter_Fn, rawptr))sym(handle, "dbus_connection_remove_filter")
	dbus_bus_add_match = cast(proc "c" (DBus_Connection, cstring, ^DBus_Error))sym(handle, "dbus_bus_add_match")
	dbus_bus_remove_match = cast(proc "c" (DBus_Connection, cstring, ^DBus_Error))sym(handle, "dbus_bus_remove_match")
	dbus_bus_get_unique_name = cast(proc "c" (DBus_Connection) -> cstring)sym(handle, "dbus_bus_get_unique_name")
	dbus_error_init = cast(proc "c" (^DBus_Error))sym(handle, "dbus_error_init")
	dbus_error_free = cast(proc "c" (^DBus_Error))sym(handle, "dbus_error_free")
	dbus_error_is_set = cast(proc "c" (^DBus_Error) -> u32)sym(handle, "dbus_error_is_set")
	dbus_message_unref = cast(proc "c" (DBus_Message))sym(handle, "dbus_message_unref")
	dbus_message_new_method_call = cast(proc "c" (cstring, cstring, cstring, cstring) -> DBus_Message)sym(handle, "dbus_message_new_method_call")
	dbus_message_get_type = cast(proc "c" (DBus_Message) -> c.int)sym(handle, "dbus_message_get_type")
	dbus_message_get_sender = cast(proc "c" (DBus_Message) -> cstring)sym(handle, "dbus_message_get_sender")
	dbus_message_get_path = cast(proc "c" (DBus_Message) -> cstring)sym(handle, "dbus_message_get_path")
	dbus_message_get_interface = cast(proc "c" (DBus_Message) -> cstring)sym(handle, "dbus_message_get_interface")
	dbus_message_get_member = cast(proc "c" (DBus_Message) -> cstring)sym(handle, "dbus_message_get_member")
	dbus_message_is_signal = cast(proc "c" (DBus_Message, cstring, cstring) -> u32)sym(handle, "dbus_message_is_signal")
	dbus_connection_send_with_reply_and_block = cast(proc "c" (DBus_Connection, DBus_Message, c.int, ^DBus_Error) -> DBus_Message)sym(handle, "dbus_connection_send_with_reply_and_block")
	dbus_message_iter_init = cast(proc "c" (DBus_Message, ^DBus_Message_Iter) -> u32)sym(handle, "dbus_message_iter_init")
	dbus_message_iter_init_append = cast(proc "c" (DBus_Message, ^DBus_Message_Iter))sym(handle, "dbus_message_iter_init_append")
	dbus_message_iter_append_basic = cast(proc "c" (^DBus_Message_Iter, c.int, rawptr) -> u32)sym(handle, "dbus_message_iter_append_basic")
	dbus_message_iter_open_container = cast(proc "c" (^DBus_Message_Iter, c.int, cstring, ^DBus_Message_Iter) -> u32)sym(handle, "dbus_message_iter_open_container")
	dbus_message_iter_close_container = cast(proc "c" (^DBus_Message_Iter, ^DBus_Message_Iter) -> u32)sym(handle, "dbus_message_iter_close_container")
	dbus_message_iter_get_arg_type = cast(proc "c" (^DBus_Message_Iter) -> c.int)sym(handle, "dbus_message_iter_get_arg_type")
	dbus_message_iter_get_basic = cast(proc "c" (^DBus_Message_Iter, rawptr))sym(handle, "dbus_message_iter_get_basic")
	dbus_message_iter_recurse = cast(proc "c" (^DBus_Message_Iter, ^DBus_Message_Iter))sym(handle, "dbus_message_iter_recurse")
	dbus_message_iter_next = cast(proc "c" (^DBus_Message_Iter) -> u32)sym(handle, "dbus_message_iter_next")

	required := []rawptr{
		rawptr(dbus_threads_init_default),
		rawptr(dbus_bus_get),
		rawptr(dbus_connection_set_exit_on_disconnect),
		rawptr(dbus_connection_unref),
		rawptr(dbus_connection_flush),
		rawptr(dbus_connection_read_write_dispatch),
		rawptr(dbus_connection_dispatch),
		rawptr(dbus_connection_get_dispatch_status),
		rawptr(dbus_connection_get_is_connected),
		rawptr(dbus_connection_add_filter),
		rawptr(dbus_connection_remove_filter),
		rawptr(dbus_bus_add_match),
		rawptr(dbus_bus_remove_match),
		rawptr(dbus_bus_get_unique_name),
		rawptr(dbus_error_init),
		rawptr(dbus_error_free),
		rawptr(dbus_error_is_set),
		rawptr(dbus_message_unref),
		rawptr(dbus_message_new_method_call),
		rawptr(dbus_message_get_type),
		rawptr(dbus_message_get_sender),
		rawptr(dbus_message_get_path),
		rawptr(dbus_message_get_interface),
		rawptr(dbus_message_get_member),
		rawptr(dbus_message_is_signal),
		rawptr(dbus_connection_send_with_reply_and_block),
		rawptr(dbus_message_iter_init),
		rawptr(dbus_message_iter_init_append),
		rawptr(dbus_message_iter_append_basic),
		rawptr(dbus_message_iter_open_container),
		rawptr(dbus_message_iter_close_container),
		rawptr(dbus_message_iter_get_arg_type),
		rawptr(dbus_message_iter_get_basic),
		rawptr(dbus_message_iter_recurse),
		rawptr(dbus_message_iter_next),
	}
	for p in required {
		if p == nil {
			_ = posix.dlclose(handle)
			lib_failed = true
			load_error = strings.clone("libdbus-1: required symbol missing")
			return false
		}
	}

	lib_handle = handle
	lib_loaded = true
	return true
}

// available reports whether libdbus-1 can be loaded. It does not connect.
available :: proc() -> bool {
	return load_library()
}

load_error_string :: proc() -> string {
	return load_error
}

@(private)
error_clear :: proc(err: ^DBus_Error) {
	if dbus_error_is_set != nil && dbus_error_is_set(err) != 0 {
		dbus_error_free(err)
	}
	dbus_error_init(err)
}

@(private)
cstr :: proc(s: cstring) -> string {
	if s == nil { return "" }
	return string(s)
}

@(private)
free_listeners :: proc() {
	if !listeners_ready { return }
	for &l in listeners {
		delete(l.iface)
		delete(l.member)
		delete(l.path)
	}
	delete(listeners)
	listeners = nil
	listeners_ready = false
}

@(private)
reset_connection :: proc() {
	if dispatching {
		// Never unref the connection or free listeners while libdbus is inside
		// our filter callback.
		reset_pending = true
		return
	}
	if connection_ready && connection != nil {
		if filter_installed {
			dbus_connection_remove_filter(connection, dbus_filter, nil)
		}
		dbus_connection_unref(connection)
	}
	connection = nil
	connection_ready = false
	filter_installed = false
	free_listeners()
}

@(private)
dbus_filter :: proc "c" (conn: DBus_Connection, message: DBus_Message, user_data: rawptr) -> c.int {
	context = runtime.default_context()

	if dbus_message_get_type(message) != c.int(DBus_Message_Type.SIGNAL) {
		return c.int(DBus_Handler_Result.NOT_YET_HANDLED)
	}

	iface := cstr(dbus_message_get_interface(message))
	member := cstr(dbus_message_get_member(message))
	path := cstr(dbus_message_get_path(message))

	for &l in listeners {
		if len(l.iface) > 0 && l.iface != iface { continue }
		if len(l.member) > 0 && l.member != member { continue }
		if len(l.path) > 0 && l.path != path { continue }
		if l.callback != nil && l.callback(message, l.user_data) {
			return c.int(DBus_Handler_Result.HANDLED)
		}
	}
	return c.int(DBus_Handler_Result.NOT_YET_HANDLED)
}

@(private)
ensure_connection :: proc() -> bool {
	if connection_ready && connection != nil {
		if dbus_connection_get_is_connected(connection) != 0 { return true }
		if dispatching { return false }
		reset_connection()
	}
	if !load_library() { return false }

	now := time.now()
	if connect_attempted && time.since(last_connect_attempt) < 2 * time.Second {
		return false
	}
	connect_attempted = true
	last_connect_attempt = now

	if !threads_ready {
		_ = dbus_threads_init_default()
		threads_ready = true
	}

	err: DBus_Error
	dbus_error_init(&err)
	conn := dbus_bus_get(c.int(DBus_Bus_Type.SESSION), &err)
	if conn == nil {
		error_clear(&err)
		return false
	}
	error_clear(&err)

	dbus_connection_set_exit_on_disconnect(conn, 0)
	if !filter_installed {
		if dbus_connection_add_filter(conn, dbus_filter, nil, nil) != 0 {
			filter_installed = true
		}
	}
	connection = conn
	connection_ready = true
	connection_generation += 1
	return true
}

// connected reports whether a live session-bus connection is available.
connected :: proc() -> bool {
	return connection_ready && connection != nil && dbus_connection_get_is_connected(connection) != 0
}

// generation increments for every new session-bus connection. Protocol
// backends use it to re-register matches after a reconnect.
generation :: proc() -> u64 {
	return connection_generation
}

// unique_name returns this process's bus-unique name, or "" when disconnected.
unique_name :: proc() -> string {
	if !connected() { return "" }
	return cstr(dbus_bus_get_unique_name(connection))
}

// pump performs one non-blocking libdbus read/dispatch pass. Call it from the
// app loop; it also handles disconnects and lazily reconnects.
pump :: proc() -> bool {
	if !ensure_connection() { return false }
	dispatching = true
	alive := dbus_connection_read_write_dispatch(connection, 0) != 0
	if alive {
		// read_write_dispatch handles at most one message; drain the queue so
		// signal bursts do not lag a frame behind the UI.
		for _ in 0 ..< 128 {
			if dbus_connection_get_dispatch_status(connection) != 0 { break }
			_ = dbus_connection_dispatch(connection)
		}
	}
	dispatching = false
	if !alive || reset_pending {
		reset_pending = false
		reset_connection()
		return false
	}
	return true
}

// add_signal_listener registers a callback for a signal. Empty iface/member/path
// are wildcards. Listeners are cleared when the bus connection drops.
add_signal_listener :: proc(iface, member, path: string, callback: Signal_Callback, user_data: rawptr = nil) -> bool {
	if callback == nil { return false }
	if !listeners_ready {
		listeners = make([dynamic]Signal_Listener, 0)
		listeners_ready = true
	}
	append(&listeners, Signal_Listener{
		iface = strings.clone(iface),
		member = strings.clone(member),
		path = strings.clone(path),
		callback = callback,
		user_data = user_data,
	})
	return true
}

// add_match installs a D-Bus signal match rule.
add_match :: proc(rule: string) -> bool {
	if !ensure_connection() { return false }
	cs := strings.clone_to_cstring(rule)
	defer delete(cs)
	err: DBus_Error
	dbus_error_init(&err)
	dbus_bus_add_match(connection, cs, &err)
	ok := dbus_error_is_set(&err) == 0
	error_clear(&err)
	return ok
}

// remove_match removes a previously installed match rule.
remove_match :: proc(rule: string) -> bool {
	if !connected() { return false }
	cs := strings.clone_to_cstring(rule)
	defer delete(cs)
	err: DBus_Error
	dbus_error_init(&err)
	dbus_bus_remove_match(connection, cs, &err)
	ok := dbus_error_is_set(&err) == 0
	error_clear(&err)
	return ok
}

@(private)
append_arg :: proc(iter: ^DBus_Message_Iter, arg: Arg) -> bool {
	switch v in arg {
	case string:
		cs := strings.clone_to_cstring(v)
		defer delete(cs)
		return dbus_message_iter_append_basic(iter, DBUS_TYPE_STRING, rawptr(&cs)) != 0
	case u32:
		val := v
		return dbus_message_iter_append_basic(iter, DBUS_TYPE_UINT32, rawptr(&val)) != 0
	case bool:
		val: u32 = v ? 1 : 0
		return dbus_message_iter_append_basic(iter, DBUS_TYPE_BOOLEAN, rawptr(&val)) != 0
	case Empty_Dict:
		sub: DBus_Message_Iter
		if dbus_message_iter_open_container(iter, DBUS_TYPE_ARRAY, "{sv}", &sub) == 0 { return false }
		return dbus_message_iter_close_container(iter, &sub) != 0
	}
	return false
}

// call performs a synchronous method call and returns the reply message. The
// caller owns the reply and must call message_unref(). Returns false on any
// transport error; the reply itself may still be a D-Bus error (check
// message_type()).
call :: proc(dest, path, iface, method: string, args: []Arg = nil, timeout_ms: c.int = 2000) -> (DBus_Message, bool) {
	if !ensure_connection() { return nil, false }

	cdest := strings.clone_to_cstring(dest)
	cpath := strings.clone_to_cstring(path)
	ciface := strings.clone_to_cstring(iface)
	cmethod := strings.clone_to_cstring(method)
	defer delete(cdest)
	defer delete(cpath)
	defer delete(ciface)
	defer delete(cmethod)

	msg := dbus_message_new_method_call(cdest, cpath, ciface, cmethod)
	if msg == nil { return nil, false }
	defer dbus_message_unref(msg)

	if len(args) > 0 {
		iter: DBus_Message_Iter
		dbus_message_iter_init_append(msg, &iter)
		for arg in args {
			if !append_arg(&iter, arg) { return nil, false }
		}
	}

	err: DBus_Error
	dbus_error_init(&err)
	reply := dbus_connection_send_with_reply_and_block(connection, msg, timeout_ms, &err)
	if reply == nil {
		error_clear(&err)
		return nil, false
	}
	error_clear(&err)
	return reply, true
}

// call_void is a convenience for methods with no arguments and no useful reply.
call_void :: proc(dest, path, iface, method: string, timeout_ms: c.int = 2000) -> bool {
	reply, ok := call(dest, path, iface, method, nil, timeout_ms)
	if !ok { return false }
	defer message_unref(reply)
	return message_type(reply) != c.int(DBus_Message_Type.ERROR)
}

// get_property performs org.freedesktop.DBus.Properties.Get and returns the
// reply message. The caller owns the reply.
get_property :: proc(dest, path, iface, prop: string, timeout_ms: c.int = 2000) -> (DBus_Message, bool) {
	return call(dest, path, "org.freedesktop.DBus.Properties", "Get",
		[]Arg{Arg(iface), Arg(prop)}, timeout_ms)
}

// get_property_string reads a string property.
get_property_string :: proc(dest, path, iface, prop: string, timeout_ms: c.int = 2000) -> (string, bool) {
	reply, ok := get_property(dest, path, iface, prop, timeout_ms)
	if !ok { return "", false }
	defer message_unref(reply)
	if message_type(reply) == c.int(DBus_Message_Type.ERROR) { return "", false }

	iter: DBus_Message_Iter
	if dbus_message_iter_init(reply, &iter) == 0 { return "", false }
	if iter_arg_type(&iter) != DBUS_TYPE_VARIANT { return "", false }
	sub: DBus_Message_Iter
	dbus_message_iter_recurse(&iter, &sub)
	return iter_get_string(&sub)
}

// get_name_owner resolves a well-known bus name to its unique owner.
get_name_owner :: proc(name: string) -> (string, bool) {
	reply, ok := call("org.freedesktop.DBus", "/org/freedesktop/DBus",
		"org.freedesktop.DBus", "GetNameOwner", []Arg{Arg(name)}, 2000)
	if !ok { return "", false }
	defer message_unref(reply)
	if message_type(reply) == c.int(DBus_Message_Type.ERROR) { return "", false }

	iter: DBus_Message_Iter
	if dbus_message_iter_init(reply, &iter) == 0 { return "", false }
	return iter_get_string(&iter)
}

// list_names returns all well-known names currently on the bus. The returned
// strings are owned by the caller.
list_names :: proc() -> ([]string, bool) {
	reply, ok := call("org.freedesktop.DBus", "/org/freedesktop/DBus",
		"org.freedesktop.DBus", "ListNames", nil, 2000)
	if !ok { return nil, false }
	defer message_unref(reply)
	if message_type(reply) == c.int(DBus_Message_Type.ERROR) { return nil, false }

	iter: DBus_Message_Iter
	if dbus_message_iter_init(reply, &iter) == 0 { return nil, false }
	if iter_arg_type(&iter) != DBUS_TYPE_ARRAY { return nil, false }

	out: [dynamic]string
	array: DBus_Message_Iter
	dbus_message_iter_recurse(&iter, &array)
	for {
		if iter_arg_type(&array) != DBUS_TYPE_STRING { break }
		str, got := iter_get_string(&array)
		if got { append(&out, str) }
		if dbus_message_iter_next(&array) == 0 { break }
	}
	return out[:], true
}

// Low-level message helpers used by protocol-specific backends.
message_unref :: proc(message: DBus_Message) {
	if message != nil { dbus_message_unref(message) }
}

message_type :: proc(message: DBus_Message) -> c.int {
	return dbus_message_get_type(message)
}

message_sender :: proc(message: DBus_Message) -> string {
	return cstr(dbus_message_get_sender(message))
}

message_path :: proc(message: DBus_Message) -> string {
	return cstr(dbus_message_get_path(message))
}

message_interface :: proc(message: DBus_Message) -> string {
	return cstr(dbus_message_get_interface(message))
}

message_member :: proc(message: DBus_Message) -> string {
	return cstr(dbus_message_get_member(message))
}

message_is_signal :: proc(message: DBus_Message, iface, member: string) -> bool {
	ciface := strings.clone_to_cstring(iface)
	cmember := strings.clone_to_cstring(member)
	defer delete(ciface)
	defer delete(cmember)
	return dbus_message_is_signal(message, ciface, cmember) != 0
}

iter_init :: proc(message: DBus_Message) -> (DBus_Message_Iter, bool) {
	iter: DBus_Message_Iter
	return iter, dbus_message_iter_init(message, &iter) != 0
}

iter_arg_type :: proc(iter: ^DBus_Message_Iter) -> c.int {
	return dbus_message_iter_get_arg_type(iter)
}

iter_recurse :: proc(iter: ^DBus_Message_Iter) -> (DBus_Message_Iter, bool) {
	sub: DBus_Message_Iter
	dbus_message_iter_recurse(iter, &sub)
	return sub, true
}

iter_next :: proc(iter: ^DBus_Message_Iter) -> bool {
	return dbus_message_iter_next(iter) != 0
}

iter_get_string :: proc(iter: ^DBus_Message_Iter) -> (string, bool) {
	if iter_arg_type(iter) != DBUS_TYPE_STRING && iter_arg_type(iter) != DBUS_TYPE_OBJECT_PATH && iter_arg_type(iter) != DBUS_TYPE_SIGNATURE {
		return "", false
	}
	value: cstring
	dbus_message_iter_get_basic(iter, rawptr(&value))
	if value == nil { return "", true }
	return strings.clone(string(value)), true
}

iter_get_u32 :: proc(iter: ^DBus_Message_Iter) -> (u32, bool) {
	if iter_arg_type(iter) != DBUS_TYPE_UINT32 && iter_arg_type(iter) != DBUS_TYPE_BOOLEAN {
		return 0, false
	}
	value: u32
	dbus_message_iter_get_basic(iter, rawptr(&value))
	return value, true
}

iter_get_i64 :: proc(iter: ^DBus_Message_Iter) -> (i64, bool) {
	t := iter_arg_type(iter)
	if t != DBUS_TYPE_INT64 && t != DBUS_TYPE_UINT64 && t != DBUS_TYPE_INT32 && t != DBUS_TYPE_UINT32 {
		return 0, false
	}
	if t == DBUS_TYPE_INT64 {
		value: i64
		dbus_message_iter_get_basic(iter, rawptr(&value))
		return value, true
	}
	if t == DBUS_TYPE_UINT64 {
		value: u64
		dbus_message_iter_get_basic(iter, rawptr(&value))
		return i64(value), true
	}
	if t == DBUS_TYPE_INT32 {
		value: i32
		dbus_message_iter_get_basic(iter, rawptr(&value))
		return i64(value), true
	}
	value: u32
	dbus_message_iter_get_basic(iter, rawptr(&value))
	return i64(value), true
}

// shutdown releases the connection and all registered listeners.
shutdown :: proc() {
	reset_connection()
	if lib_loaded && lib_handle != nil {
		_ = posix.dlclose(lib_handle)
		lib_handle = nil
		lib_loaded = false
	}
}

// debug_error is useful in tests and when a connection cannot be established.
debug_error :: proc() -> string {
	if len(load_error) > 0 { return load_error }
	return ""
}
