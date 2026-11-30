package plugins

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "core:sys/posix"
import "starkad:config"
import "starkad:render"

// Match the bridge's frame limit. A plugin may legitimately send a large
// settings or image payload; killing a healthy process at 256 KiB was wrong.
MAX_PLUGIN_LINE :: 1024 * 1024
// Contexts are owned by the plugin and bounded by the activation lifecycle;
// the display cache must hold every validated context (nine keys with sixteen
// Multi Action steps already produce 144).
MAX_PLUGIN_DISPLAY :: 1024
MAX_OUTBOX_MESSAGES :: 256
MAX_OUTBOX_BYTES :: 4 * 1024 * 1024

Outbox_Message :: struct {
	data:   []u8,
	offset: int,
}

Host_Message :: struct {
	kind:     string           `json:"type"`,
	host:     string           `json:"host,omitempty"`,
	protocol: int              `json:"protocol,omitempty"`,
	ctx:      string           `json:"context,omitempty"`,
	action:   string           `json:"action,omitempty"`,
	settings: []config.Setting `json:"settings,omitempty"`,
	settings_json: string      `json:"settings_json,omitempty"`,
	cols: int `json:"cols,omitempty"`,
	rows: int `json:"rows,omitempty"`,
}

@(private)
device_cols: int
@(private)
device_rows: int
@(private)
device_sdk_type: int

set_device_geometry :: proc(cols, rows: int) {
	device_cols = cols
	device_rows = rows
}

set_device_sdk_type :: proc(t: int) {
	device_sdk_type = t
}

Plugin_Message :: struct {
	kind:     string `json:"type"`,
	ctx:      string `json:"context"`,
	title:    string `json:"title"`,
	subtitle: string `json:"subtitle"`,
	icon:     string `json:"icon"`,
	image:    string `json:"image"`,
	message:  string `json:"message"`,
	settings_json: string `json:"settings_json"`,
}

send_message :: proc(p: ^Plugin, msg: Host_Message) -> bool {
	m := msg
	if m.cols == 0 { m.cols = device_cols }
	if m.rows == 0 { m.rows = device_rows }
	data, err := json.marshal(m)
	if err != nil { return false }
	defer delete(data)
	buf := make([]u8, len(data) + 1)
	copy(buf, data)
	buf[len(data)] = '\n'
	sync.mutex_lock(&p.outbox_mutex)
	total := 0
	for queued in p.outbox { total += len(queued.data) - queued.offset }
	if len(p.outbox) >= MAX_OUTBOX_MESSAGES || total + len(buf) > MAX_OUTBOX_BYTES {
		sync.mutex_unlock(&p.outbox_mutex)
		delete(buf)
		// A full queue is a broken delivery path, not a reason to silently lose
		// lifecycle events. Retire the process so recovery replays contexts.
		sync.mutex_lock(&p.mutex)
		process := p.process
		sync.mutex_unlock(&p.mutex)
		sync.atomic_store(&p.running, 0)
		if process.pid > 0 { _ = os.process_kill(process) }
		return false
	}
	append(&p.outbox, Outbox_Message{data = buf})
	sync.mutex_unlock(&p.outbox_mutex)
	return plugin_flush_one(p)
}

@(private)
plugin_flush_one :: proc(p: ^Plugin) -> bool {
	sync.mutex_lock(&p.outbox_mutex)
	if len(p.outbox) == 0 {
		sync.mutex_unlock(&p.outbox_mutex)
		return true
	}
	data := p.outbox[0].data[p.outbox[0].offset:]
	sync.mutex_unlock(&p.outbox_mutex)
	sync.mutex_lock(&p.mutex)
	stdin := p.stdin
	process := p.process
	running := sync.atomic_load(&p.running) != 0
	sync.mutex_unlock(&p.mutex)
	if stdin == nil || !running { return false }
	sync.mutex_lock(&p.write_mutex)
	n, werr := os.write(stdin, data)
	sync.mutex_unlock(&p.write_mutex)
	if n > 0 {
		sync.mutex_lock(&p.outbox_mutex)
		if len(p.outbox) > 0 {
			p.outbox[0].offset += n
			if p.outbox[0].offset >= len(p.outbox[0].data) {
				delete(p.outbox[0].data)
				ordered_remove(&p.outbox, 0)
			}
		}
		sync.mutex_unlock(&p.outbox_mutex)
	}
	if werr != nil {
		if pe, ok := werr.(os.Platform_Error); ok && (pe == .EAGAIN || pe == .EINTR) { return true }
		sync.atomic_store(&p.running, 0)
		_ = os.process_kill(process)
		return false
	}
	return true
}

plugin_flush_outbox :: proc(host: ^Plugin_Host) {
	if host == nil { return }
	for p in host.plugins { _ = plugin_flush_one(p) }
}

@(private)
plugin_signal :: proc(p: ^Plugin, sig: posix.Signal) {
	pid := posix.pid_t(p.process.pid)
	if pid <= 0 { return }
	if p.pgid_valid {
		_ = posix.kill(-pid, sig)
	}
	_ = posix.kill(pid, sig)
}

@(private)
plugin_request_stop :: proc(p: ^Plugin) {
	if p.process.pid == 0 { return }
	if p.pgid_valid { _ = posix.kill(-posix.pid_t(p.process.pid), .SIGTERM) }
	_ = posix.kill(posix.pid_t(p.process.pid), .SIGTERM)
}

@(private)
plugin_finish_stop :: proc(p: ^Plugin) {
	if p.process.pid == 0 { return }
	plugin_signal(p, .SIGKILL)
	_, _ = os.process_wait(p.process)
	p.process = os.Process{}
	p.pgid_valid = false
}


@(private)
plugin_cache_id_safe :: proc(id: string) -> bool {
	if len(id) == 0 || id == "." || id == ".." { return false }
	for c in id { if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-') { return false } }
	return true
}

plugin_clear_inspector_url :: proc(p: ^Plugin) {
	if !plugin_cache_id_safe(p.manifest.id) { return }
	cache, cerr := os.user_cache_dir(context.temp_allocator)
	if cerr != nil { return }
	_ = os.remove(fmt.tprintf("%s/starkad/elgato_inspector_%s.url", cache, p.manifest.id))
}

@(private)
plugin_executable_exists :: proc(name: string) -> bool {
	if len(name) == 0 { return false }
	if strings.contains(name, "/") { return os.exists(name) }
	path := os.get_env_alloc("PATH", context.temp_allocator)
	for dir in strings.split(path, ":") {
		if len(dir) > 0 && os.exists(fmt.tprintf("%s/%s", dir, name)) { return true }
	}
	return false
}

@(private)
plugin_command_with_group :: proc(cmd: []string) -> (command: []string, grouped: bool) {
	if os.exists("/usr/bin/setsid") {
		out := make([]string, len(cmd) + 2)
		out[0] = "/usr/bin/setsid"
		out[1] = "--"
		copy(out[2:], cmd)
		return out, true
	}
	return cmd, false
}

plugin_log_path :: proc(p: ^Plugin) -> string {
	cache := os.get_env_alloc("XDG_CACHE_HOME", context.temp_allocator)
	if len(cache) == 0 {
		home := os.get_env_alloc("HOME", context.temp_allocator)
		cache = fmt.tprintf("%s/.cache", home)
	}
	dir := fmt.tprintf("%s/starkad/plugins", cache)
	name := p.manifest.id
	for c, i in name {
		if c == '/' || c == '\\' || c == ':' { name = fmt.tprintf("%s_%d", name[:i], i); break }
	}
	return fmt.tprintf("%s/%s.log", dir, name)
}

@(private)
plugin_stderr_file :: proc(p: ^Plugin) -> ^os.File {
	path := plugin_log_path(p)
	_ = os.make_directory_all(fmt.tprintf("%s", path[:strings.last_index(path, "/")]))
	if info, serr := os.stat(path, context.temp_allocator); serr == nil && info.size > 1024 * 1024 {
		_ = os.rename(path, fmt.tprintf("%s.1", path))
	}
	f, err := os.open(path, {.Write, .Create, .Append}, os.perm_number(0o600))
	if err != nil { return nil }
	_ = os.change_mode(path, os.perm_number(0o600))
	return f
}

plugin_trim_logs :: proc(host: ^Plugin_Host, max_bytes: i64 = 1024 * 1024) {
	if host == nil { return }
	for p in host.plugins {
		path := plugin_log_path(p)
		info, err := os.stat(path, context.temp_allocator)
		if err != nil || info.size <= max_bytes { continue }
		keep := 64 * 1024
		rf, rerr := os.open(path, {.Read})
		if rerr != nil { continue }
		if _, serr := os.seek(rf, -i64(keep), .End); serr != nil { _ = os.close(rf); continue }
		tail := make([]u8, keep)
		n, rderr := os.read(rf, tail)
		_ = os.close(rf)
		if rderr != nil { delete(tail); continue }
		if n <= 0 { delete(tail); continue }
		archive := fmt.tprintf("%s.1", path)
		af, aerr := os.open(archive, {.Write, .Create, .Trunc}, os.perm_number(0o600))
		if aerr != nil { delete(tail); continue }
		written, werr := os.write(af, tail[:n])
		if werr != nil || written != n { _ = os.close(af); delete(tail); continue }
		if os.sync(af) != nil { _ = os.close(af); delete(tail); continue }
		if os.close(af) != nil { delete(tail); continue }
		_ = os.change_mode(archive, os.perm_number(0o600))
		delete(tail)
		f, oerr := os.open(path, {.Write, .Append}, os.perm_number(0o600))
		if oerr != nil { continue }
		if posix.ftruncate(posix.FD(os.fd(f)), 0) < posix.result(0) { _ = os.close(f); continue }
		// Anything written between the tail read and this truncate is lost; the
		// next 30 s check keeps the archive and the notice as recovery context.
		msg := "\n[starkad] plugin log trimmed; last 64 KiB kept in .1\n"
		if notice_n, notice_err := os.write(f, transmute([]u8)msg); notice_err != nil || notice_n != len(msg) { _ = os.close(f); continue }
		_ = os.close(f)
	}
}

start_plugin :: proc(p: ^Plugin) -> bool {
	if sync.atomic_load(&p.running) != 0 {
		return true
	}
	// A previous instance may have exited on its own; reap it before reuse.
	if p.thread != nil {
		thread.join(p.thread)
		thread.destroy(p.thread)
		p.thread = nil
	}
	if p.stdin != nil { _ = os.close(p.stdin); p.stdin = nil }
	if p.stdout != nil { _ = os.close(p.stdout); p.stdout = nil }
	sync.mutex_lock(&p.outbox_mutex)
	for queued in p.outbox { delete(queued.data) }
	clear(&p.outbox)
	sync.mutex_unlock(&p.outbox_mutex)
	plugin_finish_stop(p)
	plugin_clear_inspector_url(p)
	stdin_r, stdin_w, perr := os.pipe()
	if perr != nil {
		return false
	}
	stdout_r, stdout_w, perr2 := os.pipe()
	if perr2 != nil {
		_ = os.close(stdin_r)
		_ = os.close(stdin_w)
		return false
	}
	if len(p.manifest.command) == 0 || !plugin_executable_exists(p.manifest.command[0]) {
		_ = os.close(stdin_r)
		_ = os.close(stdin_w)
		_ = os.close(stdout_r)
		_ = os.close(stdout_w)
		sync.mutex_lock(&p.mutex)
		if len(p.last_error) > 0 { delete(p.last_error) }
		p.last_error = strings.clone("failed to start (missing plugin interpreter)")
		sync.mutex_unlock(&p.mutex)
		return false
	}
	command, grouped := plugin_command_with_group(p.manifest.command)
	stderr_file := plugin_stderr_file(p)
	// The bridge starts the plugin before the host sends hello; pass geometry
	// through the environment so registration info is correct for XL/Plus/etc.
	base_env, _ := os.environ(context.temp_allocator)
	env: [dynamic]string
	defer delete(env)
	for entry in base_env { append(&env, entry) }
	if device_cols > 0 && device_rows > 0 {
		append(&env, fmt.tprintf("STARKAD_DEVICE_COLS=%d", device_cols))
		append(&env, fmt.tprintf("STARKAD_DEVICE_ROWS=%d", device_rows))
		append(&env, fmt.tprintf("STARKAD_DEVICE_TYPE=%d", device_sdk_type))
	}
	desc := os.Process_Desc {
		command = command,
		working_dir = p.dir,
		env = env[:],
		stdin = stdin_r,
		stdout = stdout_w,
		stderr = stderr_file,
	}
	process, serr := os.process_start(desc)
	if stderr_file != nil { _ = os.close(stderr_file) }
	if grouped { delete(command) }
	if serr != nil {
		_ = os.close(stdin_r)
		_ = os.close(stdin_w)
		_ = os.close(stdout_r)
		_ = os.close(stdout_w)
		fmt.eprintln("starkad: could not start plugin", p.manifest.id, serr)
		return false
	}
	_ = os.close(stdin_r)
	_ = os.close(stdout_w)
	p.stdin = stdin_w
	p.stdout = stdout_r
	p.process = process
	p.pgid_valid = grouped
	fd := posix.FD(os.fd(stdin_w))
	flags := posix.fcntl(fd, .GETFL)
	if flags < 0 || posix.fcntl(fd, .SETFL, flags | i32(posix.O_NONBLOCK)) < 0 {
		p.stdin = nil
		p.stdout = nil
		p.process = os.Process{}
		p.pgid_valid = false
		_ = os.close(stdin_w); _ = os.close(stdout_r)
		_ = os.process_kill(process)
		_, _ = os.process_wait(process)
		return false
	}
	// Ask for a pipe large enough that a valid <=1 MiB host message is a
	// single write; otherwise a short write looks like a dead plugin.
	_ = posix.fcntl(fd, posix.FCNTL_Cmd(1031), 1024 * 1024) // F_SETPIPE_SZ
	out_fd := posix.FD(os.fd(stdout_r))
	out_flags := posix.fcntl(out_fd, .GETFL)
	if out_flags < 0 || posix.fcntl(out_fd, .SETFL, out_flags | i32(posix.O_NONBLOCK)) < 0 {
		_ = os.close(p.stdin); p.stdin = nil
		_ = os.close(p.stdout); p.stdout = nil
		p.process = os.Process{}
		p.pgid_valid = false
		_ = os.process_kill(process)
		_, _ = os.process_wait(process)
		return false
	}
	sync.mutex_lock(&p.mutex)
	if len(p.last_error) > 0 { delete(p.last_error); p.last_error = "" }
	p.started_at = now_seconds()
	sync.mutex_unlock(&p.mutex)
	sync.atomic_store(&p.running, 1)
	p.thread = thread.create_and_start_with_data(rawptr(p), plugin_reader, self_cleanup = false)
	_ = send_message(p, Host_Message{kind = "hello", host = "starkad", protocol = 1})
	return true
}

@(private)
plugin_reader :: proc(data: rawptr) {
	context = runtime.default_context()
	p := cast(^Plugin)data
	buf: [4096]u8
	line: [dynamic]u8
	defer delete(line)
	pfd := posix.pollfd{fd = posix.FD(os.fd(p.stdout)), events = {.IN}}
	for sync.atomic_load(&p.running) != 0 {
		ready := posix.poll(&pfd, 1, 100)
		if ready < 0 { break }
		if ready == 0 { continue }
		hangup := .HUP in pfd.revents || .ERR in pfd.revents || .NVAL in pfd.revents
		if hangup && !(.IN in pfd.revents) { break }
		n, err := os.read(p.stdout, buf[:])
		if n <= 0 {
			if err == nil { break }
			continue
		}
		for i in 0 ..< n {
			b := buf[i]
			if b == '\n' {
				handle_plugin_line(p, string(line[:]))
				clear(&line)
			} else if b != '\r' {
				if len(line) >= MAX_PLUGIN_LINE {
					sync.mutex_lock(&p.mutex)
					if len(p.last_error) > 0 { delete(p.last_error) }
					p.last_error = strings.clone("plugin exceeded the 1 MiB protocol line limit")
					sync.mutex_unlock(&p.mutex)
					sync.atomic_store(&p.running, 0)
					plugin_signal(p, .SIGKILL)
					sync.mutex_lock(&p.mutex)
					p.failures += 1
					p.retry_at = now_seconds() + 2.0
					sync.mutex_unlock(&p.mutex)
					return
				}
				append(&line, b)
			}
		}
		if err != nil && n == 0 {
			break
		}
		free_all(context.temp_allocator)
	}
	clear(&line)
	sync.atomic_store(&p.running, 0)
	sync.mutex_lock(&p.mutex)
	if len(p.last_error) == 0 {
		p.last_error = strings.clone("process exited")
	}
	if now_seconds() - p.started_at > 30.0 { p.failures = 0 }
	p.failures += 1
	delay := f64(2)
	for _ in 0 ..< min(int(p.failures), 5) { delay *= 2 }
	if delay > 60 { delay = 60 }
	p.retry_at = now_seconds() + delay
	sync.mutex_unlock(&p.mutex)
}

@(private)
handle_plugin_line :: proc(p: ^Plugin, line: string) {
	if len(line) == 0 {
		return
	}
	old_allocator := context.allocator
	context.allocator = context.temp_allocator
	msg: Plugin_Message
	err := json.unmarshal(transmute([]u8)line, &msg)
	context.allocator = old_allocator
	defer free_all(context.temp_allocator)
	if err != nil {
		// Never echo the protocol line: plugin settings can contain credentials.
		fmt.eprintln("starkad: plugin", p.manifest.id, "sent invalid JSON:", err)
		return
	}
	kind := msg.kind
	if kind == "log" {
		fmt.println("[plugin", p.manifest.id, "]", msg.message)
	} else if kind == "set_title" || kind == "set_subtitle" || kind == "set_icon" || kind == "set_image" {
		new_image: []u8
		new_image_w, new_image_h: int
		image_loaded := false
		image_consumed := false
		defer { if new_image != nil && !image_consumed { delete(new_image) } }
		if kind == "set_image" && len(msg.image) > 0 {
			sync.mutex_lock(&p.mutex)
			_, owned := p.contexts[msg.ctx]
			sync.mutex_unlock(&p.mutex)
			if !owned { return }
			path := msg.image
			if !strings.has_prefix(path, "/") { path = fmt.tprintf("%s/%s", p.dir, path) }
			new_image, new_image_w, new_image_h, image_loaded = render.load_image_limited(path, 256)
		}
		sync.mutex_lock(&p.mutex)
		if _, owned := p.contexts[msg.ctx]; !owned {
			sync.mutex_unlock(&p.mutex)
			return
		}
		d, ok := p.display[msg.ctx]
		if !ok && len(p.display) >= MAX_PLUGIN_DISPLAY {
			sync.mutex_unlock(&p.mutex)
			return
		}
		if !ok {
			d = Plugin_Display{}
		}
		if kind == "set_title" {
			append(&p.garbage, Display_Garbage{title = d.title})
			d.title = strings.clone(msg.title)
		} else if kind == "set_subtitle" {
			append(&p.garbage, Display_Garbage{subtitle = d.subtitle})
			d.subtitle = strings.clone(msg.subtitle)
		} else if kind == "set_icon" {
			append(&p.garbage, Display_Garbage{icon = d.icon})
			d.icon = strings.clone(msg.icon)
		} else if kind == "set_image" {
			if len(msg.image) == 0 {
				append(&p.garbage, Display_Garbage{image = d.image})
				d.image = nil
				d.image_w = 0
				d.image_h = 0
			} else if image_loaded {
				append(&p.garbage, Display_Garbage{image = d.image})
				d.image = new_image
				image_consumed = true
				d.image_w = new_image_w
				d.image_h = new_image_h
			}
		}
		d.version += 1
		if ok {
			p.display[msg.ctx] = d
		} else if len(p.display) < MAX_PLUGIN_DISPLAY {
			p.display[strings.clone(msg.ctx)] = d
		}
		sync.mutex_unlock(&p.mutex)
		if p.host != nil {
			plugin_mark_dirty(p.host)
		}
	} else if kind == "set_settings" {
		if len(msg.settings_json) > 64 * 1024 {
			fmt.eprintln("starkad: plugin", p.manifest.id, "settings exceed 64 KiB; update dropped")
			return
		}
		sync.mutex_lock(&p.mutex)
		if _, owned := p.contexts[msg.ctx]; !owned {
			sync.mutex_unlock(&p.mutex)
			return
		}
		if old, exists := p.ctx_settings[msg.ctx]; exists {
			delete(old)
			p.ctx_settings[msg.ctx] = strings.clone(msg.settings_json)
		} else if len(p.ctx_settings) < MAX_PLUGIN_DISPLAY {
			p.ctx_settings[strings.clone(msg.ctx)] = strings.clone(msg.settings_json)
		}
		if old, exists := p.ctx_settings_saved[msg.ctx]; exists {
			delete(old)
			p.ctx_settings_saved[msg.ctx] = strings.clone(msg.settings_json)
		} else if len(p.ctx_settings_saved) < MAX_PLUGIN_DISPLAY {
			p.ctx_settings_saved[strings.clone(msg.ctx)] = strings.clone(msg.settings_json)
		}
		sync.mutex_unlock(&p.mutex)
		if p.host != nil {
			plugin_mark_dirty(p.host)
		}
	}
}

// Free display strings replaced by the reader thread. Called on the UI thread
// after a frame, when no raster is still referencing the old data.
plugin_collect_garbage :: proc(host: ^Plugin_Host) {
	if host == nil { return }
	for p in host.plugins {
		sync.mutex_lock(&p.mutex)
		items := p.garbage
		p.garbage = make([dynamic]Display_Garbage, 0)
		sync.mutex_unlock(&p.mutex)
		for g in items {
			if len(g.title) > 0 { delete(g.title) }
			if len(g.subtitle) > 0 { delete(g.subtitle) }
			if len(g.icon) > 0 { delete(g.icon) }
			if g.image != nil { delete(g.image) }
		}
		delete(items)
	}
}

plugin_clear_display :: proc(host: ^Plugin_Host, ctx: string) {
	if host == nil { return }
	for p in host.plugins {
		sync.mutex_lock(&p.mutex)
		stored_key := ""
		d: Plugin_Display
		found := false
		for k, value in p.display {
			if k == ctx {
				stored_key = k
				d = value
				found = true
				break
			}
		}
		if found {
			append(&p.garbage, Display_Garbage{title = d.title, subtitle = d.subtitle, icon = d.icon, image = d.image})
			delete_key(&p.display, stored_key)
			if len(stored_key) > 0 { delete(stored_key) }
		}
		sync.mutex_unlock(&p.mutex)
	}
}

plugin_take_settings :: proc(host: ^Plugin_Host) -> []Setting_Update {
	out: [dynamic]Setting_Update
	if host == nil { return out[:] }
	for p in host.plugins {
		sync.mutex_lock(&p.mutex)
		key_store: [dynamic]string
		for ctx, js in p.ctx_settings {
			append(&out, Setting_Update{ctx = strings.clone(ctx), json = js, plugin_id = p.manifest.id})
			append(&key_store, ctx)
		}
		clear(&p.ctx_settings)
		for k in key_store { delete(k) }
		delete(key_store)
		sync.mutex_unlock(&p.mutex)
	}
	return out[:]
}

@(private)
url_query_escape :: proc(value: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	defer strings.builder_destroy(&b)
	hex := "0123456789ABCDEF"
	for i in 0 ..< len(value) {
		c := value[i]
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~' {
			strings.write_byte(&b, c)
		} else {
			strings.write_byte(&b, '%')
			strings.write_byte(&b, hex[c >> 4])
			strings.write_byte(&b, hex[c & 0x0f])
		}
	}
	return strings.clone(strings.to_string(b), context.temp_allocator)
}

@(private)
plugin_action_has_inspector :: proc(p: ^Plugin, action: string) -> bool {
	if p == nil { return false }
	if len(p.manifest.property_inspector) > 0 { return true }
	for a in p.manifest.actions {
		if a.id == action { return len(a.property_inspector) > 0 }
	}
	return false
}

// The bridge writes this URL after starting a plugin with an HTML property
// inspector. The caller appends the selected key context/action.
plugin_inspector_url :: proc(p: ^Plugin, ctx, action: string) -> string {
	if p == nil || !plugin_alive(p) || !plugin_action_has_inspector(p, action) || !plugin_cache_id_safe(p.manifest.id) { return "" }
	cache, cerr := os.user_cache_dir(context.temp_allocator)
	if cerr != nil { return "" }
	path := fmt.tprintf("%s/starkad/elgato_inspector_%s.url", cache, p.manifest.id)
	data, rerr := os.read_entire_file_from_path(path, context.temp_allocator)
	if rerr != nil { return "" }
	base := strings.trim_space(string(data))
	if len(base) == 0 { return "" }
	sep := strings.contains(base, "?") ? "&" : "?"
	ctx_escaped := url_query_escape(ctx)
	action_escaped := url_query_escape(action)
	return fmt.tprintf("%s%scontext=%s&action=%s", base, sep, ctx_escaped, action_escaped)
}

plugin_start :: proc(host: ^Plugin_Host, plugin_id: string) -> bool {
	if host == nil { return false }
	for p in host.plugins {
		if p.manifest.id == plugin_id {
			plugin_clear_retry(p)
			return plugin_revive(p)
		}
	}
	return false
}

@(private)
clone_settings :: proc(settings: []config.Setting) -> []config.Setting {
	if len(settings) == 0 { return nil }
	out := make([]config.Setting, len(settings))
	for setting, i in settings {
		out[i] = config.Setting{key = strings.clone(setting.key), value = strings.clone(setting.value)}
	}
	return out
}

@(private)
free_settings :: proc(settings: []config.Setting) {
	for setting in settings {
		if len(setting.key) > 0 { delete(setting.key) }
		if len(setting.value) > 0 { delete(setting.value) }
	}
	if settings != nil { delete(settings) }
}

@(private)
store_context_pair :: proc(p: ^Plugin, ctx: string, settings: []config.Setting) {
	if old, exists := p.ctx_pairs[ctx]; exists {
		free_settings(old)
		if len(settings) > 0 {
			p.ctx_pairs[ctx] = clone_settings(settings)
		} else {
			stored_key := ""
			for k, _ in p.ctx_pairs {
				if k == ctx { stored_key = k; break }
			}
			if len(stored_key) > 0 {
				delete_key(&p.ctx_pairs, stored_key)
				delete(stored_key)
			}
		}
		return
	}
	if len(settings) > 0 {
		p.ctx_pairs[strings.clone(ctx)] = clone_settings(settings)
	}
}

plugin_activate :: proc(host: ^Plugin_Host, plugin_id, action_id, ctx: string, settings: []config.Setting, settings_json: string = "") -> bool {
	p := find_plugin(host, plugin_id)
	if p == nil {
		return false
	}
	// Record the context even while the plugin is in backoff, so a page switch
	// does not lose this key from the eventual will_appear replay.
	sync.mutex_lock(&p.mutex)
	if old, exists := p.contexts[ctx]; exists {
		delete(old)
		p.contexts[ctx] = strings.clone(action_id)
	} else {
		p.contexts[strings.clone(ctx)] = strings.clone(action_id)
	}
	if old, exists := p.ctx_settings_saved[ctx]; exists {
		delete(old)
		p.ctx_settings_saved[ctx] = strings.clone(settings_json)
	} else if len(settings_json) > 0 {
		p.ctx_settings_saved[strings.clone(ctx)] = strings.clone(settings_json)
	}
	store_context_pair(p, ctx, settings)
	sync.mutex_unlock(&p.mutex)
	if plugin_backoff_active(p) { return true }
	if !start_plugin(p) {
		plugin_record_failure(p, "failed to start (is node/python installed?)")
		// The context is recorded above; returning true makes the app track it
		// for cleanup even though delivery is deferred until recovery.
		return true
	}
	sync.mutex_lock(&p.mutex)
	if old, exists := p.contexts[ctx]; exists {
		delete(old)
		p.contexts[ctx] = strings.clone(action_id)
	} else {
		p.contexts[strings.clone(ctx)] = strings.clone(action_id)
	}
	if old, exists := p.ctx_settings_saved[ctx]; exists {
		delete(old)
		p.ctx_settings_saved[ctx] = strings.clone(settings_json)
	} else if len(settings_json) > 0 {
		p.ctx_settings_saved[strings.clone(ctx)] = strings.clone(settings_json)
	}
	store_context_pair(p, ctx, settings)
	sync.mutex_unlock(&p.mutex)
	_ = send_message(p, Host_Message {
		kind = "will_appear",
		ctx = ctx,
		action = action_id,
		settings = settings,
		settings_json = settings_json,
	})
	// Ownership was recorded above; a pipe/process failure must not make the
	// app forget this context and leave it out of page-switch cleanup.
	return true
}

plugin_deactivate :: proc(host: ^Plugin_Host, plugin_id, ctx: string) {
	p := find_plugin(host, plugin_id)
	if p == nil {
		return
	}
	sync.mutex_lock(&p.mutex)
	stored_key := ""
	stored_action := ""
	stored_value := ""
	for k, v in p.contexts {
		if k == ctx { stored_key = k; stored_action = strings.clone(v); stored_value = v; break }
	}
	if len(stored_key) > 0 {
		delete_key(&p.contexts, stored_key)
		delete(stored_key)
		if len(stored_value) > 0 { delete(stored_value) }
	}
	saved_key := ""
	saved_value := ""
	for k, v in p.ctx_settings_saved {
		if k == ctx { saved_key = k; saved_value = v; break }
	}
	if len(saved_key) > 0 {
		delete_key(&p.ctx_settings_saved, saved_key)
		delete(saved_key)
		if len(saved_value) > 0 { delete(saved_value) }
	}
	pairs_key := ""
	for k, settings in p.ctx_pairs {
		if k == ctx {
			pairs_key = k
			free_settings(settings)
			break
		}
	}
	if len(pairs_key) > 0 {
		delete_key(&p.ctx_pairs, pairs_key)
		delete(pairs_key)
	}
	// Drop queued updates for this context too; otherwise a reordered step
	// could apply the previous action's settings by positional context.
	pending_key := ""
	pending_value := ""
	for k, v in p.ctx_settings {
		if k == ctx { pending_key = k; pending_value = v; break }
	}
	if len(pending_key) > 0 {
		delete_key(&p.ctx_settings, pending_key)
		delete(pending_key)
		delete(pending_value)
	}
	sync.mutex_unlock(&p.mutex)
	_ = send_message(p, Host_Message{kind = "will_disappear", ctx = ctx, action = stored_action})
	if len(stored_action) > 0 { delete(stored_action) }
}

plugin_push_settings :: proc(host: ^Plugin_Host, plugin_id, action_id, ctx, settings_json: string) {
	p := find_plugin(host, plugin_id)
	if p == nil { return }
	// Recovery uses this cache, so a manual JSON edit must replace it even
	// when the plugin is currently stopped or does not echo setSettings.
	sync.mutex_lock(&p.mutex)
	if old, exists := p.ctx_settings_saved[ctx]; exists {
		delete(old)
		p.ctx_settings_saved[ctx] = strings.clone(settings_json)
	} else {
		p.ctx_settings_saved[strings.clone(ctx)] = strings.clone(settings_json)
	}
	if old, exists := p.ctx_pairs[ctx]; exists {
		free_settings(old)
		stored_key := ""
		for k, _ in p.ctx_pairs {
			if k == ctx { stored_key = k; break }
		}
		if len(stored_key) > 0 {
			delete_key(&p.ctx_pairs, stored_key)
			delete(stored_key)
		}
	}
	sync.mutex_unlock(&p.mutex)
	_ = send_message(p, Host_Message{
		kind = "set_settings",
		ctx = ctx,
		action = action_id,
		settings_json = settings_json,
	})
}

plugin_key_event :: proc(host: ^Plugin_Host, plugin_id, action_id, ctx: string, down: bool, settings: []config.Setting, settings_json: string = "") -> bool {
	p := find_plugin(host, plugin_id)
	if p == nil {
		return false
	}
	if plugin_backoff_active(p) { return false }
	if !plugin_alive(p) {
		if !plugin_revive(p) { return false }
	} else if !start_plugin(p) {
		return false
	}
	return send_message(p, Host_Message {
		kind = down ? "key_down" : "key_up",
		ctx = ctx,
		action = action_id,
		settings = settings,
		settings_json = settings_json,
	})
}

plugin_display_version :: proc(host: ^Plugin_Host, ctx: string) -> int {
	for p in host.plugins {
		sync.mutex_lock(&p.mutex)
		d, ok := p.display[ctx]
		sync.mutex_unlock(&p.mutex)
		if ok {
			return d.version
		}
	}
	return 0
}

plugin_alive :: proc(p: ^Plugin) -> bool {
	return sync.atomic_load(&p.running) != 0
}

@(private)
now_seconds :: proc() -> f64 {
	return f64(time.time_to_unix_nano(time.now())) / 1_000_000_000.0
}

@(private)
plugin_backoff_active :: proc(p: ^Plugin) -> bool {
	sync.mutex_lock(&p.mutex)
	defer sync.mutex_unlock(&p.mutex)
	return p.host != nil && p.retry_at > 0 && now_seconds() < p.retry_at
}

@(private)
plugin_clear_retry :: proc(p: ^Plugin) {
	sync.mutex_lock(&p.mutex)
	if p.retry_at > now_seconds() { p.retry_at = 0 }
	sync.mutex_unlock(&p.mutex)
}

@(private)
plugin_record_failure :: proc(p: ^Plugin, msg: string) {
	sync.mutex_lock(&p.mutex)
	p.failures += 1
	delay := f64(2)
	for _ in 0 ..< min(int(p.failures), 5) { delay *= 2 }
	if delay > 60 { delay = 60 }
	p.retry_at = now_seconds() + delay
	if len(p.last_error) > 0 { delete(p.last_error) }
	p.last_error = strings.clone(msg)
	sync.mutex_unlock(&p.mutex)
}

Context_Action :: struct {
	ctx: string,
	aid: string,
	settings_json: string,
	settings: []config.Setting,
}

// Restart a plugin that exited and replay will_appear for its live contexts.
plugin_revive :: proc(p: ^Plugin) -> bool {
	if plugin_alive(p) {
		sync.mutex_lock(&p.mutex)
		if p.started_at > 0 && now_seconds() - p.started_at > 30.0 {
			p.failures = 0
			p.retry_at = 0
		}
		sync.mutex_unlock(&p.mutex)
		return true
	}
	if plugin_backoff_active(p) { return false }
	if !start_plugin(p) {
		plugin_record_failure(p, "failed to start (is node/python installed?)")
		return false
	}
	sync.mutex_lock(&p.mutex)
	entries: [dynamic]Context_Action
	for ctx, aid in p.contexts {
		js := p.ctx_settings_saved[ctx]
		pairs := p.ctx_pairs[ctx]
		append(&entries, Context_Action{ctx = strings.clone(ctx), aid = strings.clone(aid), settings_json = len(js) > 0 ? strings.clone(js) : "", settings = clone_settings(pairs)})
	}
	sync.mutex_unlock(&p.mutex)
	for e in entries {
		_ = send_message(p, Host_Message{kind = "will_appear", ctx = e.ctx, action = e.aid, settings_json = e.settings_json, settings = e.settings})
	}
	for i in 0 ..< len(entries) {
		delete(entries[i].ctx)
		delete(entries[i].aid)
		if len(entries[i].settings_json) > 0 { delete(entries[i].settings_json) }
		free_settings(entries[i].settings)
	}
	delete(entries)
	if p.host != nil {
		plugin_mark_dirty(p.host)
	}
	return true
}

plugin_display :: proc(host: ^Plugin_Host, ctx: string) -> (Plugin_Display, bool) {
	for p in host.plugins {
		sync.mutex_lock(&p.mutex)
		d, ok := p.display[ctx]
		sync.mutex_unlock(&p.mutex)
		if ok {
			return d, true
		}
	}
	return {}, false
}

plugin_mark_dirty :: proc(host: ^Plugin_Host) {
	sync.mutex_lock(&host.dirty_mutex)
	sync.atomic_store(&host.dirty, 1)
	sync.mutex_unlock(&host.dirty_mutex)
}

plugin_take_dirty :: proc(host: ^Plugin_Host) -> bool {
	sync.mutex_lock(&host.dirty_mutex)
	defer sync.mutex_unlock(&host.dirty_mutex)
	if sync.atomic_load(&host.dirty) != 0 {
		sync.atomic_store(&host.dirty, 0)
		return true
	}
	return false
}

plugin_stop_all :: proc(host: ^Plugin_Host, grace_ms := 100) {
	// Ask every plugin to exit first, then give the whole set one grace period.
	for p in host.plugins {
		sync.atomic_store(&p.running, 0)
		sync.mutex_lock(&p.outbox_mutex)
		for queued in p.outbox { delete(queued.data) }
		clear(&p.outbox)
		sync.mutex_unlock(&p.outbox_mutex)
		if p.stdin != nil {
			_ = os.close(p.stdin)
			p.stdin = nil
		}
		plugin_request_stop(p)
	}
	if grace_ms > 0 { time.sleep(time.Duration(grace_ms) * time.Millisecond) }
	for p in host.plugins {
		// The reader only uses p.stdout/p.running. Let it observe running=0 and
		// exit before the process handle is reaped and reset.
		if p.thread != nil {
			thread.join(p.thread)
			thread.destroy(p.thread)
			p.thread = nil
		}
		if p.stdout != nil {
			_ = os.close(p.stdout)
			p.stdout = nil
		}
		plugin_finish_stop(p)
	}
}
