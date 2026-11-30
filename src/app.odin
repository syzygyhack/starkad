package main

import "core:c"
import "core:encoding/json"
import "core:fmt"
import "core:math"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "core:sys/posix"
import "vendor:sdl2"
import "starkad:actions"
import "starkad:bundle"
import "starkad:config"
import "starkad:device"
import "starkad:idle"
import "starkad:mpris"
import "starkad:plugins"
import "starkad:presets"
import "starkad:triggers"
import "starkad:render"
import "starkad:vars"
import saver "starkad:screensaver"

bundle_tmp_seq: u64

Palette_Tab :: enum u8 {
	Actions,
	Presets,
}

App :: struct {
	window:         ^sdl2.Window,
	renderer:       ^sdl2.Renderer,
	cache:          Tex_Cache,
	width:          int,
	height:         int,
	root:           string,
	cfg:            config.Config,
	device:         ^device.Device,
	device_present: bool,
	device_hint:    string,
	device_last_event: string,
	device_event_count: int,
	device_was_disconnected: bool,
	focus_last_result: string,
	focus_last_at: f64,
	key_down: [32]bool,
	key_down_at: [32]f64,
	key_last_up: [32]f64,
	key_hold_fired: [32]bool,
	wake_key_block: [32]bool,
	trigger_hold_fired: [32]bool,
	no_device:      bool,
	plugins:        ^plugins.Plugin_Host,
	plugin_dir:     string,
	install_process: os.Process,
	install_running: bool,
	install_confirm_url: string,
	install_pgid: bool,
	install_started: f64,
	profile_idx:    int,
	page_idx:       int,
	selected_key:   int,
	pressed_key:    int,
	hover_key:      int,
	mouse_x:        int,
	mouse_y:        int,
	mouse_clicked:  bool,
	mouse_down:     bool,
	click_consumed: bool,
	dbl_click:      bool,
	modal_layer:    bool,
	modal:          Modal,
	doctor_report:  Doctor_Report,
	doctor_return_settings: bool,
	doctor_scroll: f32,
	input_test_return_settings: bool,
	input_test_hotkey_seen: bool,
	focus:          Field,
	text_buf:       [dynamic]u8,
	text_cursor:    int,
	search_buf:     [dynamic]u8,
	page_history:   [dynamic]string,
	active_ctx:     [dynamic]string,
	active_pid:     [dynamic]string,
	active_aid:     [dynamic]string,
	toast_msg:      string,
	toast_until:    f64,
	toast_error:    bool,
	save_at:        f64,
	config_dirty:   bool,
	window_dirty:   bool,
	hidden:         bool,
	show_check_at:  f64,
	tray_process:   os.Process,
	tray_started:   bool,
	pressed_until:  f64,
	down_ctxs:      [32]string,
	down_pids:      [32]string,
	down_aids:      [32]string,
	down_settings:  [32][]config.Setting,
	down_jsons:     [32]string,
	down_ptt:       [32]bool,
	down_ptt_targets: [32]string,
	down_ptt_devices: [32]string,
	next_scan:      f64,
	plugin_check_at: f64,
	scale:          f32,
	scale_mult:     f32,
	scale_pending:  f32,
	scale_pending_active: bool,
	dpi_scale:      f32,
	config_read_ok: bool,
	diagnostic:     bool,
	autostart_override: string,
	pixel_ratio:    f32,
	scroll_sidebar: f32,
	scroll_inspector: f32,
	inspector_content_h: f32,
	accent:         render.Color,
	pending:        [dynamic]Pending_Action,
	deferred_actions: [dynamic]config.Action,
	deferred_steps:   [dynamic]config.Key_Step,
	deferred_action_slices: [dynamic][]config.Action,
	deferred_step_slices:   [dynamic][]config.Key_Step,
	deferred_strings:       [dynamic]string,
	selected_step:  int,
	step_selections: map[uintptr]int,
	mute_worker:    ^thread.Thread,
	mute_worker_stop: i32,
	mute_cache_mutex: sync.Mutex,
	mute_cache_mic: bool,
	mute_cache_speaker: bool,
	mute_cache_mic_valid: bool,
	mute_cache_speaker_valid: bool,
	mute_cache_valid: bool,
	caps_worker: ^thread.Thread,
	caps_worker_stop: i32,
	caps_cache_mutex: sync.Mutex,
	caps_cache: bool,
	caps_cache_valid: bool,
	nav_region:     Nav_Region,
	palette_focus:  int,
	palette_row_count: int,
	palette_row_y: [128]f32,
	palette_row_h: [128]f32,
	palette_row_kind: [128]u8,
	palette_row_index: [128]int,
	palette_row_plugin: [128]int,
	palette_row_action: [128]int,
	palette_row_builtin: [128]string,
	palette_focus_y: f32,
	palette_focus_h: f32,
	palette_focus_kind: u8,
	palette_focus_index: int,
	palette_focus_plugin: int,
	palette_focus_action: int,
	palette_focus_builtin: string,
	edit_action_owner: ^config.Action,
	multi_add_owner: ^config.Action,
	selected_key_step: int,
	key_step_idx:   [32]int,
	step_mode:      bool,
	key_step_mode:  bool,
	selected_trigger: int,
	trigger_action_mode: bool,
	trigger_step_mode: bool,
	trigger_scroll: f32,
	trigger_edit_scroll: f32,
	trigger_edit_content_h: f32,
	bundle_path: string,
	manual_backup_path: string,
	bundle_preview_data: []u8,
	bundle_preview_kind: string,
	bundle_preview_name: string,
	bundle_preview_pages: int,
	bundle_preview_keys: int,
	bundle_preview_valid: bool,
	bundle_preview_commands: int,
	bundle_preview_hotkeys: int,
	bundle_preview_text: int,
	install_url:    string,
	file_picker:    File_Picker_State,
	active_app:     string,
	active_instance: string,
	app_poll_at:    f64,
	auto_switched:  bool,
	image_cache:    map[string]Image_Data,
	image_cache_bytes: int,
	image_failures: map[string]bool,
	log_path: string,
	log_check_at: f64,
	plugin_log_check_at: f64,
	screensaver:    bool,
	screen_minute:  int,
	screen_source:  saver.Source,
	screen_video:   saver.Video,
	screen_deck:    render.Canvas,
	screen_deck_valid: bool,
	screen_slides:  []string,
	screen_slide_idx: int,
	screen_frame_idx: int,
	screen_next_at: f64,
	screen_brightness_saved: int,
	screen_error:   string,
	preview_source: saver.Source,
	preview_video:  saver.Video,
	preview_tex:    ^sdl2.Texture,
	preview_slides: []string,
	preview_slide_idx: int,
	preview_frame_idx: int,
	preview_next_at: f64,
	preview_w:      int,
	preview_h:      int,
	pending_delete_page: int,
	plugin_info_idx: int,
	pending_remove_plugin: int,
	plugin_scroll:   f32,
	test_button_y: f32,
	settings_scroll: f32,
	settings_content_h: f32,
	settings_tab: Settings_Tab,
	trigger_return_settings: bool,
	scroll_profiles: f32,
	icon_picker_on: bool,
	icon_picker_step: bool,
	clip_active: bool,
	clip_x: f32,
	clip_y: f32,
	clip_w: f32,
	clip_h: f32,
	pending_delete_profile: int,
	clip_keys:      [dynamic]config.Key,
	clip_cols:      int,
	has_clip:       bool,
	selected_flags: [32]bool,
	marquee:        bool,
	marquee_pending: bool,
	marquee_add:    bool,
	marquee_x0:     f32,
	marquee_y0:     f32,
	marquee_x1:     f32,
	marquee_y1:     f32,
	mute_mic:       bool,
	mute_speaker:   bool,
	mute_poll_at:   f64,
	capslock_on:    bool,
	state_poll_at:  f64,
	key_states:     map[int]bool,
	state_running:  [32]bool,
	state_procs:    [32]os.Process,
	state_pgid:     [32]bool,
	state_started:  [32]f64,
	last_input:     f64,
	screen_debug_at: f64,
	var_registry:   vars.Registry,
	vars_seen_gen:  u64,
	trigger_next:   [32]f64,
	trigger_last_value: [32]string,
	trigger_last_valid: [32]bool,
	trigger_cooldown_until: [32]f64,
	trigger_armed: bool,
	trigger_seen_gen: u64,
	trigger_seen_focus: string,
	trigger_seen_device: bool,
	recording:      bool,
	dragging:       bool,
	drag_is_payload: bool,
	drag_from:      int,
	drag_payload:   config.Action,
	drag_label:     string,
	drag_icon:      string,
	drag_style:     string,
	drag_row_x:     f32,
	drag_row_y:     f32,
	drag_row_w:     f32,
	drag_row_h:     f32,
	palette_click_pending: bool,
	palette_scroll: f32,
	palette_content_h: f32,
	palette_tab:     Palette_Tab,
	drag_preset:     int,
	drag_plugin_preset: int,
	undo_valid:      bool,
	undo_group_keys: [dynamic]config.Key,
	undo_group_post_keys: [dynamic]config.Key,
	undo_group_indices: [dynamic]int,
	undo_group_valid: bool,
	undo_key:        config.Key,
	undo_post:       config.Key,
	undo_post_valid: bool,
	undo_index:      int,
	undo_profile:    int,
	undo_page:       int,
	mouse_released: bool,
	deck_fx:        f32,
	deck_fy:        f32,
	deck_ks:        f32,
	deck_cols:      int,
	deck_rows:      int,
	deck_gap:       f32,
	deck_pad:       f32,
	running:        bool,
	debug:          bool,
	screenshot:     string,
}

// Keep layout math in a constant logical coordinate space while rasterizing
// every surface at physical pixel scale. The reference height is 800 logical px.
app_sync_view :: proc(app: ^App, pixel_w, pixel_h: int) {
	// Scale from display DPI, not window size: resizing gives more space
	// instead of zooming the whole interface.
	base := app.dpi_scale
	if base <= 0 { base = 1.0 }
	if base < 0.8 { base = 0.8 }
	if base > 2.4 { base = 2.4 }
	scale := base * app.scale_mult
	if scale != app.scale {
		app.scale = scale
		cache_set_scale(&app.cache, scale)
	}
	app.width = int(f32(pixel_w) / app.scale + 0.5)
	app.height = int(f32(pixel_h) / app.scale + 0.5)
	if app.window != nil {
		ww, wh: c.int
		sdl2.GetWindowSize(app.window, &ww, &wh)
		if ww > 0 {
			app.pixel_ratio = f32(pixel_w) / f32(ww)
		}
	}
}

app_pixel_size :: proc(app: ^App) -> (int, int) {
	if app.window == nil { return 0, 0 }
	pw, ph: c.int
	sdl2.GetWindowSizeInPixels(app.window, &pw, &ph)
	return int(pw), int(ph)
}

// Apply an interface scale multiplier immediately: the window keeps its
// physical size while logical space grows or shrinks.
app_set_scale_mult :: proc(app: ^App, mult: f32) {
	m := clamp(mult, 0.85, 1.35)
	if app.mouse_down {
		// Dragging the slider is a preview: changing scale rebuilds every
		// texture, so applying it per pixel makes the drag stutter. Hold the
		// value until the button is released.
		app.scale_pending = m
		app.scale_pending_active = true
		return
	}
	app.scale_pending_active = false
	if math.abs(m - app.scale_mult) < 0.001 {
		return
	}
	app.scale_mult = m
	app.cfg.settings.ui_scale = int(m * 100.0 + 0.5)
	app.config_dirty = true
	app.save_at = app_now() + 0.6
	// Do not rebuild the texture cache here: this is called from inside
	// ui_draw (the settings slider), where SDL render commands already
	// reference the current textures. The main loop re-syncs the view at the
	// start of the next frame, before anything is drawn.
	app_toast(app, fmt.tprintf("Interface scale %d%%", app.cfg.settings.ui_scale))
}

app_apply_pending_scale :: proc(app: ^App) {
	if !app.scale_pending_active || app.mouse_down {
		return
	}
	m := app.scale_pending
	app.scale_pending_active = false
	if math.abs(m - app.scale_mult) < 0.001 {
		return
	}
	app.scale_mult = m
	app.cfg.settings.ui_scale = int(m * 100.0 + 0.5)
	app.config_dirty = true
	app.save_at = app_now() + 0.6
	pw, ph := app_pixel_size(app)
	app_sync_view(app, pw, ph)
	app_toast(app, fmt.tprintf("Interface scale %d%%", app.cfg.settings.ui_scale))
}

app_nudge_scale :: proc(app: ^App, d: f32) {
	if d == 0 {
		app_set_scale_mult(app, 1.0)
	} else {
		app_set_scale_mult(app, app.scale_mult + d)
	}
}

instance_lock_fd: posix.FD = -1
instance_lock_error: string

app_instance_lock_error :: proc() -> string {
	return instance_lock_error
}

app_display_path :: proc(path: string) -> string {
	home := os.get_env_alloc("HOME", context.temp_allocator)
	if len(home) == 0 { return path }
	if path == home { return "~" }
	if strings.has_prefix(path, fmt.tprintf("%s/", home)) { return fmt.tprintf("~%s", path[len(home):]) }
	return path
}

// A second editor instance would fight the first over /dev/hidraw and the
// config file, so hold an advisory lock for the lifetime of the process.
// Return false with an empty error for "already running"; a non-empty error
// means the lock itself could not be established and startup must stop.
app_single_instance :: proc() -> bool {
	instance_lock_error = ""
	// Derive the lock from the account, not from optional environment
	// variables: two launches with different XDG values must still meet at the
	// same lock. systemd systems always provide /run/user/<uid>; /var/tmp is a
	// stable fallback for systems without it.
	uid := int(posix.geteuid())
	root := fmt.tprintf("/run/user/%d", uid)
	if info, err := os.stat(root, context.temp_allocator); err != nil || info.type != .Directory {
		instance_lock_error = fmt.tprintf("No secure per-user runtime directory at /run/user/%d; cannot lock the editor", uid)
		return false
	}
	dir := fmt.tprintf("%s/starkad", root)
	if err := os.make_directory_all(dir); err != nil && err != .Exist {
		instance_lock_error = fmt.aprintf("Could not create lock directory %s: %v", dir, err)
		return false
	}
	path := fmt.tprintf("%s/instance.lock", dir)
	cpath := strings.clone_to_cstring(path)
	defer delete(cpath)
	fd := posix.open(cpath, {.RDWR, .CREAT, .CLOEXEC}, {.IRUSR, .IWUSR, .IRGRP, .IROTH})
	if fd < 0 {
		instance_lock_error = fmt.aprintf("Could not open instance lock %s", path)
		return false
	}
	fl: posix.flock
	fl.l_type = .WRLCK
	fl.l_whence = 0
	fl.l_start = 0
	fl.l_len = 0
	if posix.fcntl(fd, .SETLK, &fl) != 0 {
		posix.close(fd)
		return false
	}
	instance_lock_fd = fd
	return true
}

// Wheel scrolling for the sidebar and inspector panes.
app_cancel_palette_modes :: proc(app: ^App) {
	app.step_mode = false
	app.key_step_mode = false
	app.trigger_action_mode = false
	app.trigger_step_mode = false
	app.multi_add_owner = nil
	app.edit_action_owner = nil
}

app_open_palette :: proc(app: ^App, tab: Palette_Tab = .Actions) {
	app.recording = false
	app_palette_clear_rows(app)
	app_cancel_palette_modes(app)
	app.modal = .Action_Palette
	app.palette_tab = tab
	app.palette_scroll = 0
	app.palette_focus = 0
	app.palette_focus_y = 0
	app.palette_focus_h = 0
	app.nav_region = .Palette
	app.focus = .None
	sdl2.StopTextInput()
	app_drag_reset(app)
}

app_close_palette :: proc(app: ^App) {
	app.recording = false
	return_to_triggers := app.trigger_action_mode || app.trigger_step_mode
	app.modal = return_to_triggers ? .Triggers : .None
	app_cancel_palette_modes(app)
	app.nav_region = .None
	app.focus = .None
	sdl2.StopTextInput()
	app_drag_reset(app)
}

app_palette_rect :: proc(app: ^App) -> (px, py, pw, ph: f32) {
	pw = min(f32(400), f32(app.width) - 32)
	ph = min(f32(900), f32(app.height) - f32(TOP_H) - 24)
	px = f32(app.width) - pw - 12
	py = f32(TOP_H) + 12
	return
}

app_scroll :: proc(app: ^App, dir: f32) {
	if app.modal == .Action_Palette {
		_, _, _, ph := app_palette_rect(app)
		list_top := (app.step_mode || app.key_step_mode || app.trigger_action_mode || app.trigger_step_mode) ? f32(126) : f32(166)
		visible := ph - list_top - 16
		max_scroll := max(0, app.palette_content_h - visible)
		target := clamp(app.palette_scroll - dir * 56, 0, max_scroll)
		// Snap to the 50 px row pitch, but always allow the true bottom. A
		// rounded multiple can be short of max_scroll (e.g. 170 -> 150).
		snapped := f32(int(target / 50.0 + 0.5)) * 50.0
		if target >= max_scroll - 1.0 { snapped = max_scroll }
		app.palette_scroll = clamp(snapped, 0, max_scroll)
		return
	}
	if app.modal == .Triggers {
		ph := min(690, f32(app.height) - 32)
		py := (f32(app.height) - ph) * 0.5
		if f32(app.mouse_y) < py || f32(app.mouse_y) > py + ph { return }
		visible := ph - 148
		pw := min(f32(820), f32(app.width) - 32)
		if f32(app.mouse_x) >= (f32(app.width) - pw) * 0.5 + 328 {
			app.trigger_edit_scroll = clamp(app.trigger_edit_scroll - dir * 64, 0, max(0, app.trigger_edit_content_h - visible))
		} else {
			content := f32(len(app.cfg.triggers)) * 58
			app.trigger_scroll = clamp(app.trigger_scroll - dir * 58, 0, max(0, content - visible))
		}
		return
	}
	if app.modal == .Settings {
		ph := min(732, f32(app.height) - 32)
		visible := ph - 154
		app.settings_scroll = clamp(app.settings_scroll - dir * 72, 0, max(0, app.settings_content_h - visible))
		return
	}
	if app.modal == .Doctor {
		ph := min(620, f32(app.height) - 32)
		visible := ph - 166
		content := f32(len(app.doctor_report.checks)) * f32(DOCTOR_ROW_H)
		app.doctor_scroll = clamp(app.doctor_scroll - dir * f32(DOCTOR_ROW_H), 0, max(0, content - visible))
		return
	}
	if app.modal == .Plugins {
		pcount := app.plugins != nil ? len(app.plugins.plugins) : 0
		ph := min(max(380, 180 + f32(pcount) * 104), f32(app.height) - 32)
		visible := ph - 148
		content := f32(pcount) * 104
		app.plugin_scroll = clamp(app.plugin_scroll - dir * 80, 0, max(0, content - visible))
		return
	}
	if app.modal != .None {
		return
	}
	if f32(app.mouse_x) < ui_sidebar_w(app.scale) {
		profile_rows := min(4, len(app.cfg.profiles))
		profile_bottom := 116.0 + f32(profile_rows) * 50.0
		if f32(app.mouse_y) < profile_bottom && len(app.cfg.profiles) > 4 {
			max_profile_scroll := f32(len(app.cfg.profiles) - 4) * 50.0
			app.scroll_profiles = clamp(app.scroll_profiles - dir * 50, 0, max_profile_scroll)
		} else {
			app.scroll_sidebar = clamp(app.scroll_sidebar - dir * 48, 0, 600)
		}
	} else if f32(app.mouse_x) >= f32(app.width) - ui_inspector_w(app.scale) {
		visible := f32(app.height) - 96
		max_scroll := max(0, app.inspector_content_h - visible)
		app.scroll_inspector = clamp(app.scroll_inspector - dir * 48, 0, max_scroll)
	}
}

app_autostart_path :: proc(app: ^App = nil) -> string {
	if app != nil && len(app.autostart_override) > 0 {
		return fmt.tprintf("%s/starkad.desktop", app.autostart_override)
	}
	xdg := os.get_env_alloc("XDG_CONFIG_HOME", context.allocator)
	if len(xdg) > 0 {
		return fmt.tprintf("%s/autostart/starkad.desktop", xdg)
	}
	home := os.get_env_alloc("HOME", context.allocator)
	return fmt.tprintf("%s/.config/autostart/starkad.desktop", home)
}

app_autostart_apply :: proc(app: ^App, enabled: bool) -> bool {
	path := app_autostart_path(app)
	if !enabled {
		if os.exists(path) {
			_ = os.remove(path)
		}
		return true
	}
	dir, _ := os.get_working_directory(context.temp_allocator)
	exe := os.args[0]
	if real, err := os.read_link("/proc/self/exe", context.temp_allocator); err == nil && len(real) > 0 {
		exe = real
		if strings.has_suffix(exe, " (deleted)") { exe = strings.trim_suffix(exe, " (deleted)") }
	} else if !strings.has_prefix(exe, "/") {
		exe = fmt.tprintf("%s/%s", dir, exe)
	}
	// Desktop Entry Exec values are not shell strings; quote the executable
	// path so an installed path containing spaces still starts.
	escaped, _ := strings.replace_all(exe, "\\", "\\\\", context.temp_allocator)
	escaped, _ = strings.replace_all(escaped, "\"", "\\\"", context.temp_allocator)
	escaped, _ = strings.replace_all(escaped, "$", "\\$", context.temp_allocator)
	escaped, _ = strings.replace_all(escaped, "`", "\\`", context.temp_allocator)
	escaped, _ = strings.replace_all(escaped, "%", "%%", context.temp_allocator)
	quoted := fmt.tprintf("\"%s\"", escaped)
	home := os.get_env_alloc("HOME", context.temp_allocator)
	log_path := fmt.tprintf("\"%s/.cache/starkad/starkad.log\"", home)
	content := fmt.tprintf("[Desktop Entry]\nType=Application\nName=Starkad\nComment=Stream Deck controller\nExec=%s --log-file %s\nTerminal=false\nX-GNOME-Autostart-enabled=true\n", quoted, log_path)
	if err := os.make_directory_all(fmt.tprintf("%s", strings.trim_suffix(path, "/starkad.desktop"))); err != nil && err != .Exist {
		return false
	}
	return os.write_entire_file_from_string(path, content) == nil
}

Pending_Action :: struct {
	at:        f64,
	action:    config.Action,
	ctx:       string,
	key_index: int,
}

Image_Data :: struct {
	px: []u8,
	w:  int,
	h:  int,
	last_used: f64,
}

IMAGE_CACHE_MAX_BYTES :: 64 * 1024 * 1024

app_clear_image_cache :: proc(app: ^App) {
	for key, data in app.image_cache {
		if len(data.px) > 0 { delete(data.px) }
		delete(key)
	}
	clear(&app.image_cache)
	app.image_cache_bytes = 0
	for key in app.image_failures { delete(key) }
	clear(&app.image_failures)
}

app_set_key_image :: proc(app: ^App, key: ^config.Key, path: string) -> bool {
	if key == nil { return false }
	app_forget_image(app, key.image)
	app_forget_image(app, path)
	if config.key_is_owned(key) && len(key.image) > 0 { delete(key.image) }
	key.image = strings.clone(path)
	if !config.key_is_owned(key) { config.key_mark_owned(key, false) }
	app_mark_dirty(app)
	if len(path) == 0 {
		app_toast(app, "Key image cleared")
		return true
	}
	if _, _, _, ok := app_get_image(app, path); ok {
		app_toast(app, "Key image updated")
		return true
	}
	app_toast_error(app, "Image could not be loaded; use a PNG or JPG")
	return false
}

app_forget_image :: proc(app: ^App, path: string) {
	if len(path) == 0 { return }
	for key, data in app.image_cache {
		if key == path {
			if len(data.px) > 0 { delete(data.px) }
			app.image_cache_bytes -= data.w * data.h * 4
			delete_key(&app.image_cache, key)
			delete(key)
			break
		}
	}
	for key in app.image_failures {
		if key == path {
			delete_key(&app.image_failures, key)
			delete(key)
			break
		}
	}
}

app_rotate_log :: proc(app: ^App) {
	if len(app.log_path) == 0 { return }
	now := app_now()
	if now < app.log_check_at { return }
	app.log_check_at = now + 30.0
	info, err := os.stat(app.log_path, context.temp_allocator)
	if err != nil || info.size < 1024 * 1024 { return }
	_ = os.rename(app.log_path, fmt.tprintf("%s.1", app.log_path))
	f, oerr := os.open(app.log_path, {.Write, .Create, .Append}, os.perm_number(0o600))
	if oerr != nil { return }
	_ = os.change_mode(app.log_path, os.perm_number(0o600))
	fd := posix.FD(os.fd(f))
	_ = posix.dup2(fd, posix.STDOUT_FILENO)
	_ = posix.dup2(fd, posix.STDERR_FILENO)
	_ = os.close(f)
}

app_get_image :: proc(app: ^App, path: string) -> ([]u8, int, int, bool) {
	if len(path) == 0 {
		return nil, 0, 0, false
	}
	if app.image_failures[path] { return nil, 0, 0, false }
	if d, ok := app.image_cache[path]; ok {
		d.last_used = app_now()
		app.image_cache[path] = d
		return d.px, d.w, d.h, true
	}
	px, w, h, loaded := render.load_image_limited(path, 256)
	if !loaded {
		if !app.image_failures[path] { app.image_failures[strings.clone(path)] = true }
		return nil, 0, 0, false
	}
	bytes := w * h * 4
	for len(app.image_cache) > 0 && app.image_cache_bytes + bytes > IMAGE_CACHE_MAX_BYTES {
		oldest_key: string
		oldest_at := max(f64)
		for key, data in app.image_cache {
			if data.last_used < oldest_at { oldest_at = data.last_used; oldest_key = key }
		}
		if len(oldest_key) == 0 { break }
		if data, ok := app.image_cache[oldest_key]; ok {
			if len(data.px) > 0 { delete(data.px) }
			app.image_cache_bytes -= data.w * data.h * 4
			delete_key(&app.image_cache, oldest_key)
			delete(oldest_key)
		}
	}
	app.image_cache[strings.clone(path)] = Image_Data{px = px, w = w, h = h, last_used = app_now()}
	app.image_cache_bytes += bytes
	return px, w, h, true
}

// Maps a point to a deck key using the geometry published by ui_center.
app_key_at :: proc(app: ^App, x, y: f32) -> int {
	if app.deck_cols <= 0 || app.deck_ks <= 0 {
		return -1
	}
	for row in 0 ..< app.deck_rows {
		for col in 0 ..< app.deck_cols {
			kx := app.deck_fx + app.deck_pad + f32(col) * (app.deck_ks + app.deck_gap)
			ky := app.deck_fy + app.deck_pad + f32(row) * (app.deck_ks + app.deck_gap)
			if x >= kx && x < kx + app.deck_ks && y >= ky && y < ky + app.deck_ks {
				return row * app.deck_cols + col
			}
		}
	}
	return -1
}

app_swap_keys :: proc(app: ^App, a, b: int) {
	app_clear_key_undo(app)
	if ka := config.find_key(app_page(app), a); ka != nil { app_cancel_pending_key(app, ka) }
	if kb := config.find_key(app_page(app), b); kb != nil { app_cancel_pending_key(app, kb) }
	app_reap_state_command(app, a)
	app_reap_state_command(app, b)
	page := app_page(app)
	if page == nil { return }
	ka := config.find_key(page, a)
	kb := config.find_key(page, b)
	if ka == nil || kb == nil { return }
	ka^, kb^ = kb^, ka^
	ka.index = a
	kb.index = b
	if a >= 0 && a < 32 { app.key_step_idx[a] = 0 }
	if b >= 0 && b < 32 { app.key_step_idx[b] = 0 }
	app_mark_dirty(app)
	app_refresh(app, true)
}

app_drag_reset :: proc(app: ^App) {
	app.dragging = false
	app.drag_from = -1
	app.drag_preset = -1
	app.drag_plugin_preset = -1
	app.drag_is_payload = false
	app.drag_payload = config.empty_action()
	app.drag_label = ""
	app.drag_icon = ""
	app.drag_style = ""
	app.drag_row_x = 0
	app.drag_row_y = 0
	app.drag_row_w = 0
	app.drag_row_h = 0
	app.palette_click_pending = false
}

app_flush_palette_click :: proc(app: ^App) {
	if !app.palette_click_pending { return }
	app.palette_click_pending = false
	app_drag_release(app)
}

app_drag_release :: proc(app: ^App) {
	if !app.dragging {
		app_drag_reset(app)
		return
	}
	// While a modal palette is open, coordinates over the deck are still covered
	// by the modal. Never resolve a palette click to a deck key behind it; the
	// row release assigns to the selected key instead.
	target := -1
	if app.modal == .None { target = app_key_at(app, f32(app.mouse_x), f32(app.mouse_y)) }
	if app.drag_plugin_preset >= 0 {
		pi := app.drag_plugin_preset
		mx := f32(app.mouse_x)
		my := f32(app.mouse_y)
		row_release := mx >= app.drag_row_x && mx < app.drag_row_x + app.drag_row_w && my >= app.drag_row_y && my < app.drag_row_y + app.drag_row_h
		applied := false
		if target >= 0 { applied = app_apply_plugin_preset(app, pi, target) }
		else if row_release || app.modal == .Action_Palette { applied = app_apply_plugin_preset(app, pi, app.selected_key) }
		if applied {
			if app.modal == .Action_Palette { app_close_palette(app) } else { app.focus = .None; sdl2.StopTextInput() }
		}
		app_drag_reset(app)
		return
	}
	if app.drag_preset >= 0 {
		pi := app.drag_preset
		mx := f32(app.mouse_x)
		my := f32(app.mouse_y)
		row_release := mx >= app.drag_row_x && mx < app.drag_row_x + app.drag_row_w && my >= app.drag_row_y && my < app.drag_row_y + app.drag_row_h
		applied := false
		if target >= 0 {
			applied = app_apply_preset(app, pi, target)
		} else if row_release || app.modal == .Action_Palette {
			applied = app_apply_preset(app, pi, app.selected_key)
		}
		if applied {
			if app.modal == .Action_Palette { app_close_palette(app) } else { app.focus = .None; app.step_mode = false; app.key_step_mode = false; sdl2.StopTextInput() }
		}
		app_drag_reset(app)
		return
	}
	if app.drag_is_payload {
		if target >= 0 {
			page := app_page(app)
			key := page != nil ? config.find_key(page, target) : nil
			if key != nil {
				app_save_key_undo(app, target)
				app_discard_key_payload(app, key)
				key.action = config.clone_action(app.drag_payload)
				key.steps = nil
				owned := config.key_is_owned(key)
				app_set_owned_string(app, &key.label, app.drag_label, owned)
				app_set_owned_string(app, &key.icon, app.drag_icon, owned)
				app_set_owned_string(app, &key.style, len(app.drag_style) > 0 ? app.drag_style : "icon_label", owned)
				app_finish_key_undo(app, target)
				app_select_only(app, target)
				app.selected_step = -1
	app.selected_key_step = -1
	app.selected_trigger = -1
	app.plugin_info_idx = -1
	app.pending_remove_plugin = -1
				app_mark_dirty(app)
				app_refresh(app, true)
			}
			if app.modal == .Action_Palette { app_close_palette(app) } else { app.focus = .None; app.step_mode = false; app.key_step_mode = false; sdl2.StopTextInput() }
		} else {
			mx := f32(app.mouse_x)
			my := f32(app.mouse_y)
			// The palette is modal, so a plain click (even with a few pixels of
			// movement) assigns to the selected key. Never fall through to a deck
			// key hidden behind the modal.
			if app.modal == .Action_Palette || (mx >= app.drag_row_x && mx < app.drag_row_x + app.drag_row_w && my >= app.drag_row_y && my < app.drag_row_y + app.drag_row_h) {
				key := app_selected_key(app)
				if key != nil {
					app_save_key_undo(app, key.index)
					app_discard_key_payload(app, key)
					key.action = config.clone_action(app.drag_payload)
					key.steps = nil
					owned := config.key_is_owned(key)
					app_set_owned_string(app, &key.label, app.drag_label, owned)
					app_set_owned_string(app, &key.icon, app.drag_icon, owned)
					app_set_owned_string(app, &key.style, len(app.drag_style) > 0 ? app.drag_style : "icon_label", owned)
					app_finish_key_undo(app, key.index)
					app_mark_dirty(app)
					app_refresh(app, true)
					app_close_palette(app)
				} else {
					app_toast(app, "Select a key first")
				}
			}
		}
	} else if app.drag_from >= 0 && target >= 0 && target != app.drag_from {
		app_swap_keys(app, app.drag_from, target)
	}
	app_drag_reset(app)
}

app_now :: proc() -> f64 {
	return f64(sdl2.GetTicks64()) / 1000.0
}

app_user_plugin_dir :: proc(root: string) -> string {
	data := os.get_env_alloc("XDG_DATA_HOME", context.temp_allocator)
	if len(data) == 0 {
		home := os.get_env_alloc("HOME", context.temp_allocator)
		data = fmt.tprintf("%s/.local/share", home)
	}
	return strings.clone(fmt.tprintf("%s/starkad/plugins", data))
}

@(private)
seed_user_plugins :: proc(root, dest: string) -> bool {
	bundled := fmt.tprintf("%s/plugins", root)
	if !os.exists(bundled) { return false }
	if err := os.make_directory_all(dest); err != nil && err != .Exist { return false }
	lock_fd, locked := plugin_install_lock(dest)
	if !locked { return false }
	defer posix.close(lock_fd)
	f, err := os.open(bundled, {.Read})
	if err != nil { return false }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return false }
	defer delete(infos)
	for fi in infos {
		if fi.type != .Directory || strings.has_prefix(fi.name, ".") { continue }
		target := fmt.tprintf("%s/%s", dest, fi.name)
		if os.exists(target) { continue }
		src := fmt.tprintf("%s/%s", bundled, fi.name)
		if ok, _ := install_plugin_tree(dest, fi.name, src); !ok { remove_tree_nofollow(target) }
	}
	return true
}

app_init :: proc(app: ^App, root: string, screenshot: string, no_device := false, diagnostic := false, force_w := 0, force_h := 0) -> bool {
	app.root = strings.clone(root)
	app.diagnostic = diagnostic
	app.screenshot = strings.clone(screenshot)
	app.running = true
	app.selected_key = -1
	app.pressed_key = -1
	app.hover_key = -1
	app.profile_idx = 0
	app.page_idx = 0
	app.next_scan = 0
	app.device_last_event = ""
	app.text_buf = make([dynamic]u8, 0, 512)
	app.search_buf = make([dynamic]u8, 0, 128)
	app.page_history = make([dynamic]string, 0)
	app.active_ctx = make([dynamic]string, 0)
	app.active_pid = make([dynamic]string, 0)
	app.active_aid = make([dynamic]string, 0)
	app.pending = make([dynamic]Pending_Action, 0)
	app.step_selections = make(map[uintptr]int)
	app.selected_step = -1
	app.selected_key_step = -1
	app.selected_trigger = -1
	app.plugin_info_idx = -1
	app.pending_remove_plugin = -1
	app.image_cache = make(map[string]Image_Data)
	app.image_failures = make(map[string]bool)
	app.key_states = make(map[int]bool)
	app.clip_keys = make([dynamic]config.Key, 0)
	app.drag_from = -1
	app.drag_preset = -1
	app.drag_plugin_preset = -1
	app.undo_group_keys = make([dynamic]config.Key, 0)
	app.undo_group_post_keys = make([dynamic]config.Key, 0)
	app.undo_group_indices = make([dynamic]int, 0)
	app.undo_index = -1
	app.undo_profile = -1
	app.undo_page = -1
	app.palette_tab = .Actions
	app.last_input = app_now()
	if !app.diagnostic && !actions.native_audio_available() {
		app.mute_worker = thread.create_and_start_with_data(rawptr(app), app_mute_worker, self_cleanup = false)
	}
	if !app.diagnostic {
		app.caps_worker = thread.create_and_start_with_data(rawptr(app), app_caps_worker, self_cleanup = false)
	}

	if sdl2.Init(sdl2.INIT_VIDEO) != 0 {
		fmt.eprintln("starkad: SDL init failed:", sdl2.GetError())
		return false
	}
	_ = sdl2.SetHint("SDL_VIDEO_ALLOW_SCREENSAVER", "1")
	sdl2.EnableScreenSaver()
	ddpi, hdpi, vdpi: f32
	if sdl2.GetDisplayDPI(0, &ddpi, &hdpi, &vdpi) == 0 && ddpi > 0 {
		d := ddpi / 96.0
		// X11/multi-monitor DPI reports are noisy (109 DPI on a 96 DPI panel
		// is common). Treat near-1 values as 1 so the user's scale is exact.
		if d < 1.2 { d = 1.0 }
		app.dpi_scale = d
	}
	cfg: config.Config
	cfg_ok := false
	if diagnostic {
		// Screenshots and the selftest use an in-memory fixture. Never read,
		// migrate or write the daily config from a diagnostic process.
		cfg = config.default_config()
		config.normalize_config(&cfg)
		cfg = config.clone_config(cfg)
		app.config_read_ok = false
	} else {
		cfg, cfg_ok = config.load_config()
		if !cfg_ok {
			fmt.eprintln("starkad: using default config")
		}
		app.config_read_ok = cfg_ok
	}
	if !diagnostic && len(cfg.settings.plugin_dir) == 0 {
		user_plugins := app_user_plugin_dir(root)
		if seed_user_plugins(root, user_plugins) {
			app_set_owned_string(app, &cfg.settings.plugin_dir, user_plugins, true)
			app.config_dirty = true
		}
	}
	app.cfg = cfg
	for prof, i in app.cfg.profiles {
		if prof.id == app.cfg.active_profile {
			app.profile_idx = i
			break
		}
	}
	if !diagnostic && !app.config_read_ok {
		app_toast_error(app, "Config could not be loaded or saved; run starkad --doctor")
	}
	app.accent = render.color_hex(app.cfg.settings.accent, ACCENT)
	vars.init(&app.var_registry)
	for v in app.cfg.variables {
		_ = vars.set(&app.var_registry, v.name, v.value, .Custom)
	}
	app_publish_builtins(app)
	app.vars_seen_gen = app.var_registry.generation
	app.trigger_seen_gen = app.var_registry.generation
	app.trigger_seen_device = false
	app_reset_trigger_runtime(app)
	if app.cfg.brightness <= 0 {
		app.cfg.brightness = 75
	}
	win_w, win_h := i32(1440), i32(900)
	if force_w >= 960 && force_h >= 640 {
		win_w = i32(force_w)
		win_h = i32(force_h)
	} else if app.cfg.settings.window_w >= 960 && app.cfg.settings.window_h >= 640 {
		win_w = i32(app.cfg.settings.window_w)
		win_h = i32(app.cfg.settings.window_h)
	} else {
		dm: sdl2.DisplayMode
		if sdl2.GetDesktopDisplayMode(0, &dm) == 0 && dm.w > 0 && dm.h > 0 {
			ww := int(dm.w) * 4 / 5
			wh := int(dm.h) * 4 / 5
			if ww > 1920 { ww = 1920 }
			if wh > 1200 { wh = 1200 }
			if ww < 1024 { ww = 1024 }
			if wh < 680 { wh = 680 }
			win_w, win_h = i32(ww), i32(wh)
		}
	}
	title := strings.clone_to_cstring("Starkad")
	defer delete(title)
	quality := strings.clone_to_cstring("1")
	defer delete(quality)
	_ = sdl2.SetHint(cstring("SDL_RENDER_SCALE_QUALITY"), quality)
	window := sdl2.CreateWindow(title, sdl2.WINDOWPOS_CENTERED, sdl2.WINDOWPOS_CENTERED, win_w, win_h, {.SHOWN, .RESIZABLE, .ALLOW_HIGHDPI})
	if window == nil {
		fmt.eprintln("starkad: window creation failed:", sdl2.GetError())
		return false
	}
	renderer := sdl2.CreateRenderer(window, -1, {.ACCELERATED, .PRESENTVSYNC})
	if renderer == nil {
		fmt.eprintln("starkad: renderer creation failed:", sdl2.GetError())
		sdl2.DestroyWindow(window)
		return false
	}
	app.window = window
	app.renderer = renderer
	app.scale_mult = 1.0
	if app.cfg.settings.ui_scale != 0 {
		m := f32(app.cfg.settings.ui_scale) / 100.0
		if m >= 0.85 && m <= 1.35 {
			app.scale_mult = m
		}
	}
	pw, ph: c.int
	sdl2.GetWindowSizeInPixels(window, &pw, &ph)
	app_sync_view(app, int(pw), int(ph))
	app.cache = tex_cache_init(renderer, app.scale)
	sdl2.SetWindowMinimumSize(window, 1100, 680)

	assets := fmt.tprintf("%s/assets", root)
	if !render.load_fonts(assets) {
		fmt.eprintln("starkad: fonts missing at", assets)
	}
	icon_path := fmt.tprintf("%s/starkad-tray.png", assets)
	if px, iw, ih, ok := render.load_image(icon_path); ok {
		if surf := sdl2.CreateRGBSurfaceWithFormatFrom(raw_data(px), c.int(iw), c.int(ih), 32, c.int(iw * 4), u32(sdl2.PixelFormatEnum.RGBA32)); surf != nil {
			sdl2.SetWindowIcon(window, surf)
			sdl2.FreeSurface(surf)
		}
		delete(px)
	}

	if app.profile_idx >= len(app.cfg.profiles) {
		app.profile_idx = 0
	}
	if len(app.cfg.profiles) > 0 {
		prof := &app.cfg.profiles[app.profile_idx]
		if app.page_idx >= len(prof.pages) {
			app.page_idx = 0
		}
	}

	pdir := app.cfg.settings.plugin_dir
	if len(pdir) == 0 {
		pdir = fmt.tprintf("%s/plugins", root)
	}
	app.plugin_dir = strings.clone(pdir)
	if !diagnostic { recover_plugin_transactions_locked(app.plugin_dir) }
	bridge_script, bridge_abs_err := os.get_absolute_path(fmt.tprintf("%s/scripts/elgato_bridge.py", root), context.allocator)
	if bridge_abs_err == nil { plugins.set_bridge_path(bridge_script); delete(bridge_script) }
	app.plugins = plugins.load_plugins(app.plugin_dir)

	app_migrate_app_matches(app)
	app.no_device = no_device
	if !no_device {
		app_try_device(app)
	}
	app_fit_key_counts(app)
	if !diagnostic { app_sync_plugins(app) }
	app_render_all_device(app)
	// Device metadata (serial/key count) and config migrations should not
	// leave the editor permanently showing "Unsaved" on launch.
	if app.config_dirty && app.config_read_ok {
		if config.save_config(&app.cfg) { app.config_dirty = false }
	}
	return true
}

app_release_ptt :: proc(app: ^App) {
	for i in 0 ..< 32 {
		if app.down_ptt[i] {
			target := app.down_ptt_targets[i]
			if len(target) == 0 { target = "mic" }
			_ = actions.run_mute_set_name(target, app.down_ptt_devices[i], true)
			if len(app.down_ptt_targets[i]) > 0 { delete(app.down_ptt_targets[i]) }
			if len(app.down_ptt_devices[i]) > 0 { delete(app.down_ptt_devices[i]) }
			app.down_ptt_targets[i] = ""
			app.down_ptt_devices[i] = ""
			app.down_ptt[i] = false
		}
	}
}

@(private)
app_clone_settings :: proc(settings: []config.Setting) -> []config.Setting {
	if len(settings) == 0 { return nil }
	out := make([]config.Setting, len(settings))
	for setting, i in settings {
		out[i] = config.Setting{key = strings.clone(setting.key), value = strings.clone(setting.value)}
	}
	return out
}

@(private)
app_free_settings :: proc(settings: []config.Setting) {
	for setting in settings {
		if len(setting.key) > 0 { delete(setting.key) }
		if len(setting.value) > 0 { delete(setting.value) }
	}
	if settings != nil { delete(settings) }
}

// Actions and steps discarded during a draw are freed after the frame, when no
// cached inspector slice or raster can still be reading them.
app_defer_string :: proc(app: ^App, value: string) {
	if len(value) > 0 { append(&app.deferred_strings, value) }
}

app_set_owned_string :: proc(app: ^App, dst: ^string, value: string, owned: bool) {
	if owned && len(dst^) > 0 { app_defer_string(app, dst^) }
	dst^ = strings.clone(value)
}

app_defer_action :: proc(app: ^App, action: config.Action) {
	append(&app.deferred_actions, action)
}

app_defer_step :: proc(app: ^App, step: config.Key_Step) {
	append(&app.deferred_steps, step)
}

app_defer_action_slice :: proc(app: ^App, steps: []config.Action) {
	if steps != nil { append(&app.deferred_action_slices, steps) }
}

app_defer_step_slice :: proc(app: ^App, steps: []config.Key_Step) {
	if steps != nil { append(&app.deferred_step_slices, steps) }
}

app_discard_key_payload :: proc(app: ^App, key: ^config.Key) {
	if key == nil { return }
	app_cancel_pending_key(app, key)
	if !config.key_is_owned(key) { return }
	if app.edit_action_owner == &key.action { app.edit_action_owner = nil }
	if app.multi_add_owner == &key.action { app.multi_add_owner = nil }
	for &st in key.steps {
		if app.edit_action_owner == &st.action { app.edit_action_owner = nil }
		if app.multi_add_owner == &st.action { app.multi_add_owner = nil }
	}
	app_defer_action(app, key.action)
	for &st in key.steps { app_defer_step(app, st) }
	app_defer_step_slice(app, key.steps)
	key.steps = nil
}

app_action_clear_owner :: proc(app: ^App, action: ^config.Action) {
	if action == nil { return }
	if app.edit_action_owner == action { app.edit_action_owner = nil }
	if app.multi_add_owner == action { app.multi_add_owner = nil }
	for &st in action.steps { app_action_clear_owner(app, &st) }
}

app_action_contains_ptr :: proc(action: ^config.Action, owner: ^config.Action) -> bool {
	if action == nil || owner == nil { return false }
	if action == owner { return true }
	for &st in action.steps {
		if app_action_contains_ptr(&st, owner) { return true }
	}
	return false
}

app_action_is_owned :: proc(app: ^App, owner: ^config.Action) -> bool {
	if owner == nil { return false }
	for &t in app.cfg.triggers {
		for &a in t.actions {
			if app_action_contains_ptr(&a, owner) { return true }
		}
	}
	for &prof in app.cfg.profiles {
		for &page in prof.pages {
			for &key in page.keys {
				if !config.key_is_owned(&key) { continue }
				if app_action_contains_ptr(&key.action, owner) { return true }
				for &st in key.steps {
					if app_action_contains_ptr(&st.action, owner) { return true }
				}
			}
		}
	}
	return false
}

app_release_plugin_keys :: proc(app: ^App) {
	if app.plugins == nil { return }
	for i in 0 ..< 32 {
		if len(app.down_pids[i]) == 0 { continue }
		plugins.plugin_key_event(app.plugins, app.down_pids[i], app.down_aids[i], app.down_ctxs[i], false, app.down_settings[i], app.down_jsons[i])
		if len(app.down_ctxs[i]) > 0 { delete(app.down_ctxs[i]) }
		if len(app.down_pids[i]) > 0 { delete(app.down_pids[i]) }
		if len(app.down_aids[i]) > 0 { delete(app.down_aids[i]) }
		if len(app.down_jsons[i]) > 0 { delete(app.down_jsons[i]) }
		app_free_settings(app.down_settings[i])
		app.down_settings[i] = nil
		app.down_ctxs[i] = ""
		app.down_pids[i] = ""
		app.down_aids[i] = ""
		app.down_jsons[i] = ""
	}
}

app_shutdown :: proc(app: ^App) {
	if app.focus != .None { app_commit_field(app) }
	if app.screensaver && app.device != nil {
		_ = device.set_brightness(app.device, app.screen_brightness_saved)
		app.screensaver = false
		app_render_all_device(app)
	}
	app_screen_clear_media(app)
	app_screen_clear_error(app)
	app_preview_clear(app)
	app_cancel_file_picker(app)
	if len(app.doctor_report.checks) > 0 { doctor_destroy(&app.doctor_report) }
	app_release_ptt(app)
	app_release_plugin_keys(app)
	size_changed := false
	if app.window != nil {
		pw, ph := app_pixel_size(app)
		if pw >= 400 && ph >= 300 {
			if app.cfg.settings.window_w != pw || app.cfg.settings.window_h != ph {
				app.cfg.settings.window_w = pw
				app.cfg.settings.window_h = ph
				size_changed = true
			}
		}
	}
	if app.config_read_ok && (app.config_dirty || size_changed) {
		_ = config.save_config(&app.cfg)
	}
	for &p in app.pending {
		config.free_action(&p.action)
		delete(p.ctx)
	}
	delete(app.pending)
	if app.plugins != nil {
		plugins.plugin_stop_all(app.plugins, 2200)
	}
	if app.device != nil {
		device.close_device(app.device)
		app.device = nil
	}
	if app.install_running {
		if app.install_pgid { _ = posix.kill(-posix.pid_t(app.install_process.pid), .SIGKILL) }
		_ = os.process_kill(app.install_process)
		_, _ = os.process_wait(app.install_process)
		app.install_running = false
		app.install_pgid = false
		app.install_started = 0
		app.install_process = os.Process{}
	}
	if len(app.install_confirm_url) > 0 { delete(app.install_confirm_url); app.install_confirm_url = "" }
	if app.tray_started {
		_ = os.process_kill(app.tray_process)
		app.tray_started = false
	}
	app_stop_state_commands(app)
	if len(app.active_app) > 0 { delete(app.active_app) }
	if len(app.active_instance) > 0 { delete(app.active_instance) }
	if app.mute_worker != nil {
		sync.atomic_store(&app.mute_worker_stop, 1)
		thread.join(app.mute_worker)
		thread.destroy(app.mute_worker)
		app.mute_worker = nil
	}
	if app.caps_worker != nil {
		sync.atomic_store(&app.caps_worker_stop, 1)
		thread.join(app.caps_worker)
		thread.destroy(app.caps_worker)
		app.caps_worker = nil
	}
	actions.shutdown_backends()
	vars.destroy(&app.var_registry)
	app_clear_key_undo(app)
	app_clear_bundle_preview(app)
	for i in 0 ..< 32 { if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) } }
	if len(app.trigger_seen_focus) > 0 { delete(app.trigger_seen_focus) }
	if len(app.device_last_event) > 0 { delete(app.device_last_event) }
	if len(app.device_hint) > 0 { delete(app.device_hint) }
	if len(app.log_path) > 0 { delete(app.log_path) }
	if len(app.manual_backup_path) > 0 { delete(app.manual_backup_path) }
	if len(app.focus_last_result) > 0 { delete(app.focus_last_result) }
	idle.shutdown()
	app_clear_image_cache(app)
	tex_cache_destroy(&app.cache)
	if app.renderer != nil { sdl2.DestroyRenderer(app.renderer) }
	if app.window != nil { sdl2.DestroyWindow(app.window) }
	sdl2.Quit()
}

app_key_count :: proc(app: ^App) -> int {
	if app.device_present && app.device != nil {
		return app.device.model.keys
	}
	n := app.cfg.settings.last_key_count
	if n < 15 { n = 15 }
	if n > 32 { n = 32 }
	return n
}

app_fit_key_counts :: proc(app: ^App) {
	count := app_key_count(app)
	changed := false
	for &profile in app.cfg.profiles {
		for &page in profile.pages {
			before := len(page.keys)
			config.ensure_page_keys(&page, count)
			if len(page.keys) != before {
				changed = true
			}
		}
	}
	if changed {
		app.config_dirty = true
		app.save_at = app_now() + 0.6
	}
}

app_migrate_app_matches :: proc(app: ^App) {
	for &prof in app.cfg.profiles {
		if len(prof.app_match) == 0 {
			prof.app_match_migrated = true
			continue
		}
		if prof.app_match_migrated { continue }
		ident := app_resolve_identity(prof.app_match)
		if ident.resolved && app_identity_matches(prof.app_match, &ident, false) {
			app_set_owned_string(app, &prof.app_match, ident.canonical, true)
			prof.app_match_legacy = false
		} else {
			// Keep an unresolved substring as a visible legacy pattern.
			prof.app_match_legacy = true
		}
		prof.app_match_migrated = true
		app.config_dirty = true
		app_identity_free(&ident)
	}
}

app_device_event :: proc(app: ^App, event: string) {
	if len(app.device_last_event) > 0 { delete(app.device_last_event) }
	app.device_last_event = strings.clone(event)
	app.device_event_count += 1
}

app_device_reset_transient :: proc(app: ^App) {
	app.pressed_key = -1
	app.hover_key = -1
	app.marquee = false
	app.marquee_pending = false
	app.mouse_down = false
	for i in 0 ..< 32 {
		app.key_down[i] = false
		app.key_down_at[i] = 0
		app.key_last_up[i] = 0
		app.key_hold_fired[i] = false
		app.trigger_hold_fired[i] = false
		app.wake_key_block[i] = false
	}
	app_drag_reset(app)
}

app_device_note_connected :: proc(app: ^App) {
	app_device_event(app, app.device_was_disconnected ? "Reconnected" : "Connected")
	app.device_was_disconnected = false
}

app_device_note_disconnected :: proc(app: ^App) {
	app.device_was_disconnected = true
	app_device_reset_transient(app)
	app_device_event(app, "Disconnected")
}

app_device_note_waiting :: proc(app: ^App) {
	if len(app.device_last_event) > 0 { return }
	app_device_event(app, "Waiting for deck")
}

app_try_device :: proc(app: ^App) {
	if app.no_device { return }
	infos := device.scan_devices()
	defer {
		for info in infos {
			delete(info.path)
			delete(info.serial)
			delete(info.name)
		}
		delete(infos)
	}
	if len(infos) == 0 {
		app.device_present = false
		rep := device.device_access_report()
		if len(app.device_hint) > 0 { delete(app.device_hint); app.device_hint = "" }
		if rep.found && !rep.accessible {
			app.device_hint = strings.clone(fmt.tprintf("%s is present but not readable — install the udev rule (udev/70-starkad.rules)", rep.path))
		}
		app_device_note_waiting(app)
		return
	}
	if len(app.device_hint) > 0 { delete(app.device_hint); app.device_hint = "" }
	// Prefer the deck this profile last used, so multi-deck setups stay stable
	// even when hidraw numbering changes.
	chosen := infos[0]
	if len(app.cfg.settings.device_serial) > 0 {
		for info in infos {
			if info.serial == app.cfg.settings.device_serial {
				chosen = info
				break
			}
		}
	}
	dev, ok := device.open_device(chosen)
	if !ok {
		app.device_present = false
		if len(app.device_hint) > 0 { delete(app.device_hint) }
		app.device_hint = strings.clone(fmt.tprintf("%s is present but not readable — install the udev rule (udev/70-starkad.rules)", chosen.path))
		if app.device_last_event != "Open failed" { app_device_event(app, "Open failed") }
		return
	}
	app.device = dev
	app.device_present = true
	app_device_note_connected(app)
	plugins.set_device_geometry(dev.model.cols, dev.model.rows)
	plugins.set_device_sdk_type(device.sdk_type(dev.model.pid))
	if len(dev.info.serial) > 0 && app.cfg.settings.device_serial != dev.info.serial {
		app_set_owned_string(app, &app.cfg.settings.device_serial, dev.info.serial, true)
		app.config_dirty = true
		app.save_at = app_now() + 0.6
	}
	if app.cfg.settings.last_key_count != dev.model.keys {
		app.cfg.settings.last_key_count = dev.model.keys
		app.config_dirty = true
	}
	app_fit_key_counts(app)
	_ = device.fill_lcd(dev, render.BLACK)
	_ = device.set_brightness(dev, app.cfg.brightness)
}

app_profile :: proc(app: ^App) -> ^config.Profile {
	if app.profile_idx < 0 || app.profile_idx >= len(app.cfg.profiles) {
		return nil
	}
	return &app.cfg.profiles[app.profile_idx]
}

// Keep the persisted active profile in sync with the live selection. The old
// value may be a literal from defaults, so it is intentionally not freed.
app_remember_profile :: proc(app: ^App) {
	if app.profile_idx < 0 || app.profile_idx >= len(app.cfg.profiles) { return }
	id := app.cfg.profiles[app.profile_idx].id
	if app.cfg.active_profile != id {
		app_set_owned_string(app, &app.cfg.active_profile, id, true)
		app_mark_dirty(app)
	}
}


app_vars_env :: proc(app: ^App) -> []string {
	base, _ := os.environ(context.temp_allocator)
	return vars.build_env(base, &app.var_registry, context.temp_allocator)
}

app_publish_builtins :: proc(app: ^App) {
	page := app_page(app)
	profile := app_profile(app)
	if page != nil {
		_ = vars.set(&app.var_registry, "page.name", page.name, .Builtin)
	}
	if profile != nil {
		_ = vars.set(&app.var_registry, "profile.name", profile.name, .Builtin)
	}
	_ = vars.set(&app.var_registry, "mic.muted", app.mute_mic ? "true" : "false", .Builtin)
	_ = vars.set(&app.var_registry, "speaker.muted", app.mute_speaker ? "true" : "false", .Builtin)
	_ = vars.set(&app.var_registry, "caps", app.capslock_on ? "true" : "false", .Builtin)
	_ = vars.set(&app.var_registry, "caps.lock", app.capslock_on ? "true" : "false", .Builtin)
	status, title, artist := "", "", ""
	if mpris.active() {
		if p, ok := mpris.now_playing(); ok {
			status = p.status
			title = p.title
			artist = p.artist
		}
	}
	_ = vars.set(&app.var_registry, "media.status", status, .Builtin)
	_ = vars.set(&app.var_registry, "media.title", title, .Builtin)
	_ = vars.set(&app.var_registry, "media.artist", artist, .Builtin)
}

app_key_uses_vars :: proc(app: ^App, key: ^config.Key) -> bool {
	if key == nil { return false }
	if key.state_source == "var" || key.state_source == "media" || vars.has_refs(key.label) || vars.has_refs(key.label_on) { return true }
	for st in key.steps {
		if vars.has_refs(st.label) { return true }
	}
	return false
}

app_redraw_var_keys :: proc(app: ^App) {
	if app.var_registry.generation == app.vars_seen_gen { return }
	app.vars_seen_gen = app.var_registry.generation
	page := app_page(app)
	if page == nil { return }
	clear_key_textures(&app.cache)
	app.window_dirty = true
	if app.screensaver { return }
	for &key in page.keys {
		if app_key_uses_vars(app, &key) { app_render_key_device(app, key.index) }
	}
}

app_page :: proc(app: ^App) -> ^config.Page {
	p := app_profile(app)
	if p == nil || app.page_idx < 0 || app.page_idx >= len(p.pages) {
		return nil
	}
	return &p.pages[app.page_idx]
}

app_marquee_finish :: proc(app: ^App) {
	if !app.marquee { return }
	x0 := min(app.marquee_x0, app.marquee_x1)
	y0 := min(app.marquee_y0, app.marquee_y1)
	x1 := max(app.marquee_x0, app.marquee_x1)
	y1 := max(app.marquee_y0, app.marquee_y1)
	app.marquee = false
	if !app.marquee_add {
		for i in 0 ..< 32 { app.selected_flags[i] = false }
	}
	last := -1
	for row in 0 ..< app.deck_rows {
		for col in 0 ..< app.deck_cols {
			kx := app.deck_fx + app.deck_pad + f32(col) * (app.deck_ks + app.deck_gap)
			ky := app.deck_fy + app.deck_pad + f32(row) * (app.deck_ks + app.deck_gap)
			if kx < x1 && kx + app.deck_ks > x0 && ky < y1 && ky + app.deck_ks > y0 {
				idx := row * app.deck_cols + col
				if idx < 32 { app.selected_flags[idx] = true; last = idx }
			}
		}
	}
	if last >= 0 { app.selected_key = last }
	if app_selected_count(app) == 0 { app.selected_key = -1 }
}

app_selected_key :: proc(app: ^App) -> ^config.Key {
	page := app_page(app)
	if page == nil || app.selected_key < 0 {
		return nil
	}
	return config.find_key(page, app.selected_key)
}

@(private)
app_log_inspector :: proc(app: ^App, text: string) {
	cache, cerr := os.user_cache_dir(context.temp_allocator)
	if cerr != nil { return }
	path := fmt.tprintf("%s/starkad/inspector.log", cache)
	if f, err := os.open(path, {.Write, .Create, .Append}, os.perm_number(0o600)); err == nil {
		_, _ = os.write(f, transmute([]u8)(fmt.tprintf("%s\n", text)))
		_ = os.close(f)
	}
}

@(private)
app_open_inspector_redirect :: proc(app: ^App, url: string) -> bool {
	cache, cerr := os.user_cache_dir(context.temp_allocator)
	if cerr != nil { return false }
	dir := fmt.tprintf("%s/starkad", cache)
	if err := os.make_directory_all(dir); err != nil && err != .Exist { return false }
	path := fmt.tprintf("%s/inspector-redirect-%d.html", dir, os.get_pid())
	f, oerr := os.open(path, {.Write, .Create, .Trunc}, os.perm_number(0o600))
	if oerr != nil { return false }
	doc := fmt.tprintf("<!doctype html><meta charset=\"utf-8\"><meta http-equiv=\"refresh\" content=\"0;url=%s\"><p>Opening plugin inspector…</p>", url)
	written, werr := os.write(f, transmute([]u8)doc)
	_ = os.close(f)
	if werr != nil || written != len(doc) { _ = os.remove(path); return false }
	_ = os.change_mode(path, os.perm_number(0o600))
	if !actions.open_external(path) { _ = os.remove(path); return false }
	// The shell's argument is the redirect path only; never the bearer URL.
	_ = actions.spawn_argv([]string{"/bin/sh", "-c", "sleep 30; rm -f -- \"$1\"", "_", path})
	return true
}

app_open_inspector :: proc(app: ^App, url: string) {
	if app != nil && len(app.root) > 0 {
		help := fmt.tprintf("%s/scripts/starkad_inspector.py", app.root)
		if os.exists(help) {
			python := os.exists("/usr/bin/python3") ? "/usr/bin/python3" : "python3"
			app_log_inspector(app, fmt.tprintf("helper=%s spawn=start", help))
			// Keep the bearer URL out of argv, where another local account can
			// read it from /proc while the WebKit window is open.
			if actions.spawn_stdin([]string{python, help, "--stdin", "--parent", fmt.tprintf("%d", os.get_pid())}, fmt.tprintf("%s\n", url)) {
				app_log_inspector(app, "spawn=ok")
				app_toast(app, "Opening plugin inspector…")
				return
			}
			app_log_inspector(app, "spawn=failed")
		}
	}
	app_log_inspector(app, "fallback=browser")
	app_toast(app, "Opening plugin inspector in browser…")
	_ = app_open_inspector_redirect(app, url)
}

app_context :: proc(app: ^App, key: ^config.Key) -> string {
	prof := app_profile(app)
	page := app_page(app)
	if prof == nil || page == nil {
		return ""
	}
	return fmt.tprintf("%s/%s/%d", prof.id, page.id, key.index)
}

app_parse_style :: proc(style: string) -> render.Key_Style {
	switch config.normalize_style(style) {
	case "icon": return .Icon
	case "title": return .Title
	case "value": return .Value
	}
	return .Icon_Label
}

app_style_name :: proc(style: render.Key_Style) -> string {
	switch style {
	case .Icon: return "icon"
	case .Icon_Label: return "icon_label"
	case .Title: return "title"
	case .Value: return "value"
	}
	return "icon_label"
}

app_key_state :: proc(app: ^App, key: ^config.Key) -> bool {
	if key.state_source == "mic" { return app.mute_mic }
	if key.state_source == "speaker" { return app.mute_speaker }
	if key.state_source == "caps" { return app.capslock_on }
	if key.state_source == "media" {
		value, ok := vars.get(&app.var_registry, "media.status")
		return ok && value == "Playing"
	}
	if key.state_source == "command" { return app.key_states[key.index] }
	if key.state_source == "var" {
		value, ok := vars.get(&app.var_registry, key.state_var)
		if !ok { return false }
		if len(key.state_value) == 0 { return vars.truthy(value) }
		return value == key.state_value
	}
	return false
}

app_key_refs_var :: proc(key: ^config.Key, name: string) -> bool {
	if key == nil { return false }
	if key.state_var == name { return true }
	token := fmt.tprintf("{{%s}}", name)
	if strings.contains(key.label, token) || strings.contains(key.label_on, token) { return true }
	for st in key.steps {
		if strings.contains(st.label, token) { return true }
	}
	return false
}

app_has_state_actions :: proc(app: ^App) -> bool {
	page := app_page(app)
	if page == nil { return false }
	for &k in page.keys {
		if k.state_source == "caps" || k.state_source == "command" { return true }
		if app_key_refs_var(&k, "caps") || app_key_refs_var(&k, "caps.lock") { return true }
	}
	return false
}

app_reap_state_command :: proc(app: ^App, i: int) {
	if i < 0 || i >= 32 || !app.state_running[i] { return }
	pid := posix.pid_t(app.state_procs[i].pid)
	if pid > 0 {
		if app.state_pgid[i] { _ = posix.kill(-pid, .SIGKILL) }
		_ = posix.kill(pid, .SIGKILL)
		_, _ = os.process_wait(app.state_procs[i])
	}
	app.state_running[i] = false
	app.state_pgid[i] = false
	app.state_procs[i] = os.Process{}
	app.key_states[i] = false
}

app_stop_state_commands :: proc(app: ^App) {
	for i in 0 ..< 32 {
		app_reap_state_command(app, i)
	}
	clear(&app.key_states)
}

@(private)
app_poll_state_command :: proc(app: ^App, key: ^config.Key) -> bool {
	i := key.index
	if i < 0 || i >= 32 { return false }
	if app.state_running[i] {
		state, werr := os.process_wait(app.state_procs[i], 0)
		if werr == nil && state.exited {
			if app.state_pgid[i] { _ = posix.kill(-posix.pid_t(app.state_procs[i].pid), .SIGKILL) }
			app.state_running[i] = false
			app.state_pgid[i] = false
			app.state_procs[i] = os.Process{}
			on := state.exit_code == 0
			if app.key_states[i] != on {
				app.key_states[i] = on
				return true
			}
			return false
		}
		if werr != .Timeout {
			app_reap_state_command(app, i)
			return false
		}
		if app_now() - app.state_started[i] > 3.0 {
			was_on := app.key_states[i]
			app_reap_state_command(app, i)
			if was_on { return true }
		}
		return false
	}
	if len(strings.trim_space(key.state_command)) == 0 { return false }
	command := []string{"/bin/sh", "-c", key.state_command}
	grouped := false
	if os.exists("/usr/bin/setsid") {
		wrapped := make([]string, len(command) + 2)
		wrapped[0] = "/usr/bin/setsid"
		wrapped[1] = "--"
		copy(wrapped[2:], command)
		command = wrapped
		grouped = true
	}
	process, err := os.process_start(os.Process_Desc{command = command, env = app_vars_env(app)})
	if grouped { delete(command) }
	if err != nil { return false }
	app.state_running[i] = true
	app.state_procs[i] = process
	app.state_pgid[i] = grouped
	app.state_started[i] = app_now()
	return false
}

app_poll_key_states :: proc(app: ^App) {
	page := app_page(app)
	if page == nil { return }
	caps := app.capslock_on
	if app.caps_worker != nil {
		valid := false
		sync.mutex_lock(&app.caps_cache_mutex)
		caps, valid = app.caps_cache, app.caps_cache_valid
		sync.mutex_unlock(&app.caps_cache_mutex)
		if !valid { caps = app.capslock_on }
	} else {
		caps = actions.capslock_state()
	}
	changed := caps != app.capslock_on
	app.capslock_on = caps
	busy := false
	for i in 0 ..< len(page.keys) {
		k := &page.keys[i]
		if k.state_source == "command" {
			if app_poll_state_command(app, k) { changed = true }
			if app.state_running[k.index] { busy = true }
		}
	}
	if busy { app.state_poll_at = app_now() + 0.25 }
	if changed {
		clear_key_textures(&app.cache)
		if !app.screensaver { app_render_all_device(app) }
	}
}

app_reset_key_steps :: proc(app: ^App) {
	for i in 0 ..< 32 { app.key_step_idx[i] = 0 }
	app.selected_key_step = -1
}

app_key_step_index :: proc(app: ^App, key: ^config.Key) -> int {
	if key == nil || len(key.steps) == 0 || key.index < 0 || key.index >= 32 { return -1 }
	idx := app.key_step_idx[key.index] % len(key.steps)
	if idx < 0 { idx = 0 }
	return idx
}

// app_key_action returns the action a press will run now. Step-backed keys use
// their current step; ordinary keys use key.action.
app_key_action :: proc(app: ^App, key: ^config.Key) -> config.Action {
	idx := app_key_step_index(app, key)
	if idx >= 0 { return key.steps[idx].action }
	return key.action
}

app_advance_key_step :: proc(app: ^App, key: ^config.Key) {
	if key == nil || len(key.steps) == 0 || key.index < 0 || key.index >= 32 { return }
	idx := app_key_step_index(app, key)
	if idx >= 0 { app.key_step_idx[key.index] = (idx + 1) % len(key.steps) }
}

app_key_step_ptr :: proc(app: ^App, key: ^config.Key) -> ^config.Key_Step {
	if app == nil || key == nil || app.selected_key_step < 0 || app.selected_key_step >= len(key.steps) { return nil }
	return &key.steps[app.selected_key_step]
}

// Each Multi Action keeps its own selected child. A single global index lets
// selecting a nested child silently change the parent's selected step.
app_step_selection :: proc(app: ^App, owner: ^config.Action) -> int {
	if app == nil || owner == nil { return -1 }
	if index, ok := app.step_selections[uintptr(owner)]; ok { return index }
	return -1
}

app_set_step_selection :: proc(app: ^App, owner: ^config.Action, index: int) {
	if app == nil || owner == nil { return }
	app.step_selections[uintptr(owner)] = index
}

app_clear_step_selection :: proc(app: ^App, owner: ^config.Action) {
	if app == nil || owner == nil { return }
	if _, ok := app.step_selections[uintptr(owner)]; ok {
		delete_key(&app.step_selections, uintptr(owner))
	}
}

// app_edit_action_ptr resolves the action being edited. Trigger editor takes
// precedence, then an explicitly selected key step, then a step-backed key's
// current step, then a selected Multi Action child, then the base action.
app_edit_action_ptr :: proc(app: ^App, key: ^config.Key) -> ^config.Action {
	if app == nil { return nil }
	if (app.modal == .Triggers || app.trigger_step_mode) && app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
		t := &app.cfg.triggers[app.selected_trigger]
		if len(t.actions) == 0 { t.actions = make([]config.Action, 1); t.actions[0] = config.clone_action(config.empty_action()) }
		a := &t.actions[0]
		if a.kind == "multi" {
			idx := app_step_selection(app, a)
			if idx >= 0 && idx < len(a.steps) { return &a.steps[idx] }
		}
		return a
	}
	if key == nil { return nil }
	if st := app_key_step_ptr(app, key); st != nil {
		if st.action.kind == "multi" {
			idx := app_step_selection(app, &st.action)
			if idx >= 0 && idx < len(st.action.steps) { return &st.action.steps[idx] }
		}
		return &st.action
	}
	if len(key.steps) > 0 {
		idx := app_key_step_index(app, key)
		if idx >= 0 {
			a := &key.steps[idx].action
			if a.kind == "multi" {
				sel := app_step_selection(app, a)
				if sel >= 0 && sel < len(a.steps) { return &a.steps[sel] }
			}
			return a
		}
	}
	if key.action.kind == "multi" {
		idx := app_step_selection(app, &key.action)
		if idx >= 0 && idx < len(key.action.steps) { return &key.action.steps[idx] }
	}
	return &key.action
}

// app_action_context_path finds the live context for a target inside a nested
// Multi Action tree. Pointers are only used for identity here; the returned
// path always matches the #sN suffixes used during activation.
app_action_context_path :: proc(action: ^config.Action, target: ^config.Action, ctx: string) -> string {
	if action == nil || target == nil { return "" }
	if action == target { return ctx }
	if action.kind == "multi" {
		for &child, i in action.steps {
			path := app_action_context_path(&child, target, fmt.tprintf("%s#s%d", ctx, i))
			if len(path) > 0 { return path }
		}
	}
	return ""
}

// app_edit_action_context returns the plugin context for the action currently
// being edited. Multi Action children need the same #sN suffix here that
// activation uses; otherwise settings updates miss the live plugin instance.
app_edit_action_context :: proc(app: ^App, key: ^config.Key, target: ^config.Action) -> string {
	if app == nil || key == nil || target == nil { return "" }
	base := app_context(app, key)
	if len(base) == 0 { return "" }
	for &step, i in key.steps {
		if path := app_action_context_path(&step.action, target, fmt.tprintf("%s#ks%d", base, i)); len(path) > 0 {
			return path
		}
	}
	if path := app_action_context_path(&key.action, target, base); len(path) > 0 {
		return path
	}
	return base
}

app_build_visual :: proc(app: ^App, key: ^config.Key) -> render.Key_Visual {
	base_label := key.label
	base_icon := key.icon
	base_bg := key.bg
	base_fg := key.fg
	base_style := key.style
	step := app_key_step_index(app, key)
	step_label := false
	step_icon := false
	step_bg := false
	step_fg := false
	if step >= 0 {
		st := key.steps[step]
		if len(st.label) > 0 { base_label = st.label; step_label = true }
		if len(st.icon) > 0 { base_icon = st.icon; step_icon = true }
		if len(st.bg) > 0 { base_bg = st.bg; step_bg = true }
		if len(st.fg) > 0 { base_fg = st.fg; step_fg = true }
		if len(st.style) > 0 { base_style = st.style }
	}
	act := app_key_action(app, key)
	v := render.Key_Visual {
		label = vars.interpolate(&app.var_registry, base_label),
		icon = base_icon,
		bg = base_bg,
		fg = base_fg,
		style = app_parse_style(base_style),
	}
	if app_key_state(app, key) {
		// Step visuals win over on-state overrides for fields the step sets;
		// empty step fields still inherit the key's on-state feedback.
		if len(key.icon_on) > 0 && !step_icon { v.icon = key.icon_on }
		if len(key.label_on) > 0 && !step_label {
			v.label = vars.interpolate(&app.var_registry, key.label_on)
			v.title = v.label
		}
		if len(key.bg_on) > 0 && !step_bg { v.bg = key.bg_on }
		if len(key.fg_on) > 0 && !step_fg { v.fg = key.fg_on }
	}
	if act.kind == "mute" {
		if act.target == "mic" {
			if len(v.icon) == 0 || v.icon == "mic" || v.icon == "mic_off" {
				v.icon = app.mute_mic ? "mic_off" : "mic"
			}
		} else {
			if len(v.icon) == 0 || v.icon == "volume" || v.icon == "mute" {
				v.icon = app.mute_speaker ? "mute" : "volume"
			}
		}
	} else if act.kind == "volume" && act.mode == "mute" {
		if len(v.icon) == 0 || v.icon == "volume" || v.icon == "mute" {
			v.icon = app.mute_speaker ? "mute" : "volume"
		}
	}
	if act.kind == "plugin" {
		ctx := app_context(app, key)
		if step >= 0 { ctx = fmt.tprintf("%s#ks%d", ctx, step) }
		if d, ok := plugins.plugin_display(app.plugins, ctx); ok {
			if len(d.title) > 0 {
				v.title = d.title
				if v.style == .Icon_Label {
					v.label = d.title
				}
			}
			if len(d.subtitle) > 0 { v.subtitle = d.subtitle }
			if len(d.icon) > 0 { v.icon = d.icon }
			if d.image != nil {
				v.image = d.image
				v.image_w = d.image_w
				v.image_h = d.image_h
			}
		}
	}
	if len(key.image) > 0 {
		if px, iw, ih, ok := app_get_image(app, key.image); ok {
			v.image = px
			v.image_w = iw
			v.image_h = ih
		}
	}
	if v.style == .Title && len(v.title) == 0 {
		v.title = v.label
	}
	if v.style == .Value && len(v.title) == 0 {
		v.title = v.label
	}
	v.empty = act.kind == "none" && len(base_label) == 0 && len(base_icon) == 0
	v.pressed = key.index == app.pressed_key
	return v
}

app_render_key_device :: proc(app: ^App, index: int) {
	if app.device == nil || !device.device_connected(app.device) || app.screensaver {
		return
	}
	page := app_page(app)
	if page == nil {
		return
	}
	key := config.find_key(page, index)
	if key == nil {
		return
	}
	visual := app_build_visual(app, key)
	size := app.device.model.key_w
	if size <= 0 { size = 72 }
	canvas := render.render_key(visual, size)
	defer render.canvas_destroy(&canvas)
	_ = device.set_key_image(app.device, index, canvas.px, canvas.w, canvas.h)
}

app_screen_clear_error :: proc(app: ^App) {
	if len(app.screen_error) > 0 {
		delete(app.screen_error)
		app.screen_error = ""
	}
}

app_screen_set_error :: proc(app: ^App, message: string) {
	app_screen_clear_error(app)
	app.screen_error = strings.clone(message)
}

app_screen_clear_media :: proc(app: ^App) {
	saver.destroy(&app.screen_source)
	saver.video_close(&app.screen_video)
	if app.screen_deck_valid {
		render.canvas_destroy(&app.screen_deck)
		app.screen_deck_valid = false
	}
	for path in app.screen_slides {
		delete(path)
	}
	delete(app.screen_slides)
	app.screen_slides = nil
	app.screen_slide_idx = 0
	app.screen_frame_idx = 0
	app.screen_next_at = 0
}

app_screen_validate_source :: proc(app: ^App) {
	app_screen_clear_error(app)
	mode := app.cfg.settings.screensaver_mode
	if mode != "image" && mode != "slideshow" && mode != "video" { return }
	path := strings.trim_space(app.cfg.settings.screensaver_source)
	if len(path) == 0 {
		app_screen_set_error(app, mode == "slideshow" ? "Choose a folder of images" : "Choose an image or GIF")
		return
	}
	actual := actions.expand_home(path)
	info, err := os.stat(actual, context.temp_allocator)
	if err != nil {
		app_screen_set_error(app, "That path does not exist")
	} else if mode == "slideshow" && info.type != .Directory {
		app_screen_set_error(app, "Slideshow needs a folder")
	} else if mode == "image" && info.type != .Regular {
		app_screen_set_error(app, "Choose a regular image file")
	} else if mode == "video" && info.type != .Regular {
		app_screen_set_error(app, "Choose a regular video file")
	} else if mode == "video" && !saver.video_available() {
		app_screen_set_error(app, "ffmpeg is not installed")
	}
}

app_screen_apply_brightness :: proc(app: ^App, idle: bool) {
	if app.device == nil { return }
	level := idle ? app.cfg.settings.screensaver_brightness : app.screen_brightness_saved
	_ = device.set_brightness(app.device, level)
}

app_screen_key_size :: proc(app: ^App) -> (cols, rows, kw, kh: int) {
	cols, rows, kw, kh = 5, 3, 72, 72
	if app.device != nil {
		if app.device.model.cols > 0 { cols = app.device.model.cols }
		if app.device.model.rows > 0 { rows = app.device.model.rows }
		if app.device.model.key_w > 0 { kw = app.device.model.key_w }
		if app.device.model.key_h > 0 { kh = app.device.model.key_h }
	}
	return
}

app_screen_layout :: proc(app: ^App) -> (cols, rows, kw, kh, gap_x, gap_y, virtual_w, virtual_h: int) {
	cols, rows, kw, kh = app_screen_key_size(app)
	if app.cfg.settings.screensaver_align == "bezel" {
		gap_x, gap_y = saver.bezel_gaps(kw, kh)
	}
	virtual_w = cols * kw + max(0, cols - 1) * gap_x
	virtual_h = rows * kh + max(0, rows - 1) * gap_y
	return
}

app_screen_compose :: proc(app: ^App) -> bool {
	if len(app.screen_source.frames) == 0 { return false }
	_, _, _, _, _, _, virtual_w, virtual_h := app_screen_layout(app)
	if app.screen_deck_valid {
		render.canvas_destroy(&app.screen_deck)
		app.screen_deck_valid = false
	}
	fit := saver.fit_from_string(app.cfg.settings.screensaver_fit)
	app.screen_deck = saver.compose(app.screen_source, app.screen_frame_idx, virtual_w, virtual_h, fit)
	app.screen_deck_valid = true
	if app.cfg.settings.screensaver_clock {
		h, m, _ := time.clock_from_time(time.now())
		saver.draw_clock(&app.screen_deck, h, m)
	}
	return true
}

app_screen_send :: proc(app: ^App) {
	if app.device == nil || !app.screen_deck_valid { return }
	cols, rows, kw, kh, gap_x, gap_y, _, _ := app_screen_layout(app)
	buf := make([]u8, kw * kh * 4)
	defer delete(buf)
	count := min(app_key_count(app), cols * rows)
	for i in 0 ..< count {
		col := i % cols
		row := i / cols
		x0 := col * (kw + gap_x)
		y0 := row * (kh + gap_y)
		if saver.slice_key_at(&app.screen_deck, x0, y0, kw, kh, buf) {
			_ = device.set_key_image(app.device, i, buf, kw, kh)
		}
	}
}

app_screen_video_step :: proc(app: ^App) {
	if !app.screen_video.running { return }
	frame, status := saver.video_pump(&app.screen_video, app_now())
	switch status {
	case .Failed:
		app_screen_set_error(app, saver.video_error(&app.screen_video))
		saver.video_close(&app.screen_video)
		app_screen_clock(app)
	case .Frame:
		_, _, _, _, _, _, w, h := app_screen_layout(app)
		if !app.screen_deck_valid || app.screen_deck.w != w || app.screen_deck.h != h {
			if app.screen_deck_valid { render.canvas_destroy(&app.screen_deck) }
			app.screen_deck = render.canvas_init(w, h)
			app.screen_deck_valid = true
		}
		copy(app.screen_deck.px, frame)
		if app.cfg.settings.screensaver_clock {
			hour, minute, _ := time.clock_from_time(time.now())
			saver.draw_clock(&app.screen_deck, hour, minute)
		}
		app_screen_send(app)
	case .Idle:
	}
}

app_screen_clock :: proc(app: ^App) {
	if app.device == nil || !device.device_connected(app.device) { return }
	h, m, _ := time.clock_from_time(time.now())
	v := render.Key_Visual {
		label = "",
		icon = "moon",
		bg = "midnight",
		fg = "#FFFFFF",
		style = .Title,
		title = fmt.tprintf("%02d:%02d", h, m),
		subtitle = "Starkad",
	}
	for i in 0 ..< app_key_count(app) {
		canvas := render.render_key(v, app.device.model.key_w)
		_ = device.set_key_image(app.device, i, canvas.px, canvas.w, canvas.h)
		render.canvas_destroy(&canvas)
	}
}

app_screen_render :: proc(app: ^App) {
	if app.device == nil || !device.device_connected(app.device) { return }
	if app.cfg.settings.screensaver_mode == "video" {
		if app.screen_video.running {
			if !app.screen_deck_valid { app_screen_clock(app) }
			app_screen_video_step(app)
		} else {
			app_screen_clock(app)
		}
		return
	}
	if app_screen_compose(app) {
		app_screen_send(app)
	} else {
		app_screen_clock(app)
	}
}

app_screen_load_slide :: proc(app: ^App, start: int) -> bool {
	if len(app.screen_slides) == 0 { return false }
	for offset in 0 ..< len(app.screen_slides) {
		idx := (start + offset) % len(app.screen_slides)
		path := app.screen_slides[idx]
		source, ok := saver.load(path, false)
		if !ok { continue }
		saver.destroy(&app.screen_source)
		app.screen_source = source
		app.screen_slide_idx = idx
		app.screen_frame_idx = 0
		old_next := app.screen_next_at
		now := app_now()
		interval := f64(app.cfg.settings.screensaver_interval)
		if old_next > 0 && now - old_next < interval * 2.0 {
			app.screen_next_at = old_next + interval
		} else {
			app.screen_next_at = now + interval
		}
		return true
	}
	return false
}

app_screen_load :: proc(app: ^App) {
	app_screen_clear_media(app)
	app_screen_clear_error(app)
	app_preview_clear(app)
	app_cancel_file_picker(app)
	mode := app.cfg.settings.screensaver_mode
	if mode != "image" && mode != "slideshow" && mode != "video" { return }
	source_path := strings.trim_space(app.cfg.settings.screensaver_source)
	if len(source_path) == 0 {
		app_screen_set_error(app, mode == "slideshow" ? "Choose a folder of images" : (mode == "video" ? "Choose a video file" : "Choose an image or GIF"))
		return
	}
	if mode == "video" {
		if !saver.video_available() {
			app_screen_set_error(app, "ffmpeg is not installed")
			return
		}
		actual := actions.expand_home(source_path)
		info, ierr := os.stat(actual, context.temp_allocator)
		if ierr != nil || info.type != .Regular {
			app_screen_set_error(app, "Choose a regular video file")
			return
		}
		_, _, _, _, _, _, virtual_w, virtual_h := app_screen_layout(app)
		if !saver.video_open(&app.screen_video, actual, virtual_w, virtual_h, saver.fit_from_string(app.cfg.settings.screensaver_fit), app_now()) {
			app_screen_set_error(app, saver.video_error(&app.screen_video))
			saver.video_close(&app.screen_video)
		}
		return
	}
	if mode == "slideshow" {
		app.screen_slides = saver.load_slides(source_path)
		if len(app.screen_slides) == 0 {
			app_screen_set_error(app, "Folder has no images")
			return
		}
		if !app_screen_load_slide(app, 0) {
			app_screen_set_error(app, "Could not load images from this folder")
		}
		return
	}
	source, ok := saver.load(source_path)
	if !ok {
		app_screen_set_error(app, "Could not load this image")
		return
	}
	app.screen_source = source
	app.screen_frame_idx = 0
	app.screen_next_at = app_now() + (source.animated && len(source.frames) > 0 ? f64(source.frames[0].delay_ms) / 1000.0 : 3600.0)
}

app_screen_activate :: proc(app: ^App) {
	if app.screensaver { return }
	// Preview is an active editor surface; other modals may remain open while
	// the user walks away and should not prevent the deck from idling.
	if app.modal == .Screensaver_Preview { return }
	if app.device == nil || !app.device.model.has_images { return }
	app.screensaver = true
	app.screen_brightness_saved = app.cfg.brightness
	app_screen_apply_brightness(app, true)
	app_screen_load(app)
	h, m, _ := time.clock_from_time(time.now())
	app.screen_minute = h * 60 + m
	app_screen_render(app)
}

app_screen_wake :: proc(app: ^App) {
	if !app.screensaver { return }
	app.screensaver = false
	// Clear the LCD background and repaint the page before restoring brightness
	// and releasing a potentially large GIF cache. The page is visible first.
	if app.device != nil { _ = device.fill_lcd(app.device, render.BLACK) }
	app_render_all_device(app)
	app_screen_apply_brightness(app, false)
	app_screen_clear_media(app)
}

app_screen_update :: proc(app: ^App) {
	if !app.screensaver { return }
	mode := app.cfg.settings.screensaver_mode
	if mode == "video" {
		if app.screen_video.running { app_screen_video_step(app) }
		return
	}
	h, m, _ := time.clock_from_time(time.now())
	minute := h * 60 + m
	clock_mode := mode == "clock" || len(app.screen_source.frames) == 0 || len(app.screen_error) > 0
	if clock_mode {
		if minute != app.screen_minute {
			app.screen_minute = minute
			app_screen_clock(app)
		}
		return
	}

	need_render := false
	if app.cfg.settings.screensaver_clock && minute != app.screen_minute {
		app.screen_minute = minute
		need_render = true
	}
	now := app_now()
	if now >= app.screen_next_at {
		if mode == "slideshow" {
			next := app.screen_slide_idx + 1
			if !app_screen_load_slide(app, next) {
				app_screen_set_error(app, "Could not load images from this folder")
				app_screen_clock(app)
				return
			}
			need_render = true
		} else if app.screen_source.animated {
			old_next := app.screen_next_at
			app.screen_frame_idx = (app.screen_frame_idx + 1) % len(app.screen_source.frames)
			delay := f64(clamp(app.screen_source.frames[app.screen_frame_idx].delay_ms, 50, 2000)) / 1000.0
			// Keep the animation timeline anchored to the previous deadline. If
			// the app fell far behind, rebase instead of accumulating lateness.
			if old_next > 0 && now - old_next < 2.0 {
				app.screen_next_at = old_next + delay
			} else {
				app.screen_next_at = now + delay
			}
			need_render = true
		} else {
			app.screen_next_at = now + 3600.0
		}
	}
	if need_render {
		app_screen_render(app)
	}
}

app_preview_clear :: proc(app: ^App) {
	saver.destroy(&app.preview_source)
	saver.video_close(&app.preview_video)
	if app.preview_tex != nil {
		sdl2.DestroyTexture(app.preview_tex)
		app.preview_tex = nil
	}
	for path in app.preview_slides { delete(path) }
	delete(app.preview_slides)
	app.preview_slides = nil
	app.preview_slide_idx = 0
	app.preview_frame_idx = 0
	app.preview_next_at = 0
	app.preview_w = 0
	app.preview_h = 0
}

app_preview_render :: proc(app: ^App) {
	if len(app.preview_source.frames) == 0 { return }
	_, _, _, _, _, _, virtual_w, virtual_h := app_screen_layout(app)
	fit := saver.fit_from_string(app.cfg.settings.screensaver_fit)
	deck := saver.compose(app.preview_source, app.preview_frame_idx, virtual_w, virtual_h, fit)
	defer render.canvas_destroy(&deck)
	if app.cfg.settings.screensaver_clock {
		h, m, _ := time.clock_from_time(time.now())
		saver.draw_clock(&deck, h, m)
	}
	if app.preview_tex != nil { sdl2.DestroyTexture(app.preview_tex) }
	app.preview_tex = upload_texture(&app.cache, deck.px, deck.w, deck.h)
	app.preview_w = deck.w
	app.preview_h = deck.h
}

app_preview_upload_frame :: proc(app: ^App, frame: []u8) {
	if len(frame) == 0 { return }
	_, _, _, _, _, _, w, h := app_screen_layout(app)
	if len(frame) < w * h * 4 { return }
	deck := render.canvas_init(w, h)
	defer render.canvas_destroy(&deck)
	copy(deck.px, frame[:w * h * 4])
	if app.cfg.settings.screensaver_clock {
		hour, minute, _ := time.clock_from_time(time.now())
		saver.draw_clock(&deck, hour, minute)
	}
	if app.preview_tex != nil { sdl2.DestroyTexture(app.preview_tex) }
	app.preview_tex = upload_texture(&app.cache, deck.px, deck.w, deck.h)
	app.preview_w = w
	app.preview_h = h
}

app_preview_load_slide :: proc(app: ^App, start: int) -> bool {
	if len(app.preview_slides) == 0 { return false }
	for offset in 0 ..< len(app.preview_slides) {
		idx := (start + offset) % len(app.preview_slides)
		source, ok := saver.load(app.preview_slides[idx], false)
		if !ok { continue }
		saver.destroy(&app.preview_source)
		app.preview_source = source
		app.preview_slide_idx = idx
		app.preview_frame_idx = 0
		app.preview_next_at = app_now() + f64(app.cfg.settings.screensaver_interval)
		return true
	}
	return false
}

app_preview_open :: proc(app: ^App) {
	app_preview_clear(app)
	mode := app.cfg.settings.screensaver_mode
	if mode != "image" && mode != "slideshow" && mode != "video" {
		app_toast(app, "Preview is available for Image, Slideshow and Video")
		return
	}
	path := strings.trim_space(app.cfg.settings.screensaver_source)
	if len(path) == 0 {
		app_toast(app, "Choose a source first")
		return
	}
	if mode == "video" {
		if !saver.video_available() {
			app_toast(app, "Install ffmpeg to preview video")
			return
		}
		actual := actions.expand_home(path)
		info, ierr := os.stat(actual, context.temp_allocator)
		if ierr != nil || info.type != .Regular {
			app_toast(app, "Choose a regular video file")
			return
		}
		_, _, _, _, _, _, virtual_w, virtual_h := app_screen_layout(app)
		if !saver.video_open(&app.preview_video, actual, virtual_w, virtual_h, saver.fit_from_string(app.cfg.settings.screensaver_fit), app_now()) {
			app_toast(app, saver.video_error(&app.preview_video))
			saver.video_close(&app.preview_video)
			return
		}
		app.preview_w = virtual_w
		app.preview_h = virtual_h
		app.modal = .Screensaver_Preview
		return
	}
	if mode == "slideshow" {
		app.preview_slides = saver.load_slides(path)
		if len(app.preview_slides) == 0 {
			app_toast(app, "Folder has no images")
			app_preview_clear(app)
			return
		}
		if !app_preview_load_slide(app, 0) {
			app_toast_error(app, "Could not load this folder")
			app_preview_clear(app)
			return
		}
	} else {
		source, ok := saver.load(path)
		if !ok {
			app_toast_error(app, "Could not load this image")
			return
		}
		app.preview_source = source
		app.preview_frame_idx = 0
		app.preview_next_at = app_now() + (source.animated && len(source.frames) > 0 ? f64(source.frames[0].delay_ms) / 1000.0 : 3600.0)
	}
	app_preview_render(app)
	if app.preview_tex == nil {
		app_toast_error(app, "Preview could not be rendered")
		app_preview_clear(app)
		return
	}
	app.modal = .Screensaver_Preview
}

app_preview_close :: proc(app: ^App) {
	app_preview_clear(app)
	app.modal = .Settings
	app.focus = .None
}

app_preview_update :: proc(app: ^App) {
	if app.modal != .Screensaver_Preview { return }
	if app.preview_video.running {
		frame, status := saver.video_pump(&app.preview_video, app_now())
		switch status {
		case .Failed:
			app_toast(app, saver.video_error(&app.preview_video))
			app_preview_close(app)
		case .Frame:
			app_preview_upload_frame(app, frame)
		case .Idle:
		}
		return
	}
	if len(app.preview_source.frames) == 0 { return }
	now := app_now()
	if now < app.preview_next_at { return }
	if len(app.preview_slides) > 0 {
		if !app_preview_load_slide(app, app.preview_slide_idx + 1) { return }
	} else if app.preview_source.animated {
		app.preview_frame_idx = (app.preview_frame_idx + 1) % len(app.preview_source.frames)
		delay := f64(clamp(app.preview_source.frames[app.preview_frame_idx].delay_ms, 50, 2000)) / 1000.0
		app.preview_next_at = now + delay
	} else {
		return
	}
	app_preview_render(app)
}

app_render_all_device :: proc(app: ^App) {
	if app.device == nil || !device.device_connected(app.device) {
		return
	}
	page := app_page(app)
	if page == nil {
		return
	}
	for key in page.keys {
		app_render_key_device(app, key.index)
	}
}

@(private)
app_activate_plugin_action :: proc(app: ^App, action: ^config.Action, ctx: string) {
	if action.kind == "plugin" {
		for active in app.active_ctx { if active == ctx { return } }
		if plugins.plugin_activate(app.plugins, action.plugin_id, action.plugin_action, ctx, action.settings, action.settings_json) {
			append(&app.active_ctx, strings.clone(ctx))
			append(&app.active_pid, strings.clone(action.plugin_id))
			append(&app.active_aid, strings.clone(action.plugin_action))
		}
		return
	}
	if action.kind == "multi" {
		for &step, si in action.steps {
			app_activate_plugin_action(app, &step, fmt.tprintf("%s#s%d", ctx, si))
		}
	}
}

@(private)
app_has_pending_context :: proc(app: ^App, ctx: string) -> bool {
	for p in app.pending {
		if p.ctx == ctx || strings.has_prefix(p.ctx, fmt.tprintf("%s#", ctx)) { return true }
	}
	return false
}

app_sync_plugins :: proc(app: ^App) {
	if app.diagnostic { return }
	if app.plugins == nil {
		return
	}
	// A plugin can queue setSettings immediately before a page switch. Apply
	// those updates while the old context still owns them; deactivation drops
	// its queued updates.
	app_apply_plugin_settings(app)
	// Keep contexts that a queued Multi Action step still needs. The page sync
	// runs before the queue drains; deactivating them here would make the
	// plugin ignore the queued key event.
	for i := len(app.active_ctx) - 1; i >= 0; i -= 1 {
		if app_has_pending_context(app, app.active_ctx[i]) { continue }
		plugins.plugin_deactivate(app.plugins, app.active_pid[i], app.active_ctx[i])
		plugins.plugin_clear_display(app.plugins, app.active_ctx[i])
		delete(app.active_ctx[i])
		delete(app.active_pid[i])
		delete(app.active_aid[i])
		ordered_remove(&app.active_ctx, i)
		ordered_remove(&app.active_pid, i)
		ordered_remove(&app.active_aid, i)
	}
	page := app_page(app)
	if page == nil {
		return
	}
	for &key in page.keys {
		base := app_context(app, &key)
		app_activate_plugin_action(app, &key.action, base)
		for &st, si in key.steps {
			app_activate_plugin_action(app, &st.action, fmt.tprintf("%s#ks%d", base, si))
		}
	}
}

@(private)
app_apply_plugin_update :: proc(app: ^App, action: ^config.Action, ctx: string, u: plugins.Setting_Update) {
	if action.kind == "plugin" && action.plugin_id == u.plugin_id && ctx == u.ctx && action.settings_json != u.json {
		// Keep one plugin's settings from making the whole config unsavable.
		if len(u.json) > 8 * 1024 {
			app_toast_error(app, "Plugin settings exceed the save limit")
			return
		}
		if len(action.settings_json) > 0 && action._settings_json_owned { app_defer_string(app, action.settings_json) }
		action.settings_json = strings.clone(u.json)
		action._settings_json_owned = true
		app_mark_dirty(app)
		return
	}
	if action.kind == "multi" {
		for &step, si in action.steps {
			app_apply_plugin_update(app, &step, fmt.tprintf("%s#s%d", ctx, si), u)
		}
	}
}

app_apply_plugin_settings :: proc(app: ^App) {
	if app.plugins == nil { return }
	updates := plugins.plugin_take_settings(app.plugins)
	defer {
		for u in updates {
			delete(u.ctx)
			if len(u.json) > 0 { delete(u.json) }
		}
		delete(updates)
	}
	if len(updates) == 0 { return }
	for &prof in app.cfg.profiles {
		for &page in prof.pages {
			for &key in page.keys {
				base := fmt.tprintf("%s/%s/%d", prof.id, page.id, key.index)
				for u in updates {
					app_apply_plugin_update(app, &key.action, base, u)
					for &st, si in key.steps {
						app_apply_plugin_update(app, &st.action, fmt.tprintf("%s#ks%d", base, si), u)
					}
				}
			}
		}
	}
	for &t, ti in app.cfg.triggers {
		base := fmt.tprintf("trigger/%d/%s", ti, t.id)
		for u in updates {
			for &a, ai in t.actions {
				app_apply_plugin_update(app, &a, fmt.tprintf("%s/%d", base, ai), u)
			}
		}
	}
}

app_collect_garbage :: proc(app: ^App) {
	plugins.plugin_collect_garbage(app.plugins)
	for &a in app.deferred_actions { config.free_action(&a) }
	clear(&app.deferred_actions)
	for &st in app.deferred_steps { config.free_step(&st) }
	clear(&app.deferred_steps)
	for steps in app.deferred_action_slices { delete(steps) }
	clear(&app.deferred_action_slices)
	for steps in app.deferred_step_slices { delete(steps) }
	clear(&app.deferred_step_slices)
	for value in app.deferred_strings { delete(value) }
	clear(&app.deferred_strings)
}

app_refresh :: proc(app: ^App, resync: bool = false) {
	clear_key_textures(&app.cache)
	if resync {
		app_sync_plugins(app)
	}
	if !app.screensaver {
		app_render_all_device(app)
	}
}

app_clear_selection :: proc(app: ^App) {
	for i in 0 ..< 32 { app.selected_flags[i] = false }
	app.selected_key = -1
	app.selected_key_step = -1
	clear(&app.step_selections)
}

app_select_only :: proc(app: ^App, index: int) {
	if app.recording { app.recording = false }
	if app.modal == .Action_Palette { app_cancel_palette_modes(app) }
	if app.selected_key != index {
		app.selected_key_step = -1
		clear(&app.step_selections)
	}
	for i in 0 ..< 32 { app.selected_flags[i] = index >= 0 && i == index }
	app.selected_key = index
}

app_toggle_selected :: proc(app: ^App, index: int) {
	if index < 0 || index >= 32 { return }
	app.selected_flags[index] = !app.selected_flags[index]
	if app.selected_flags[index] {
		app.selected_key = index
	} else if app.selected_key == index {
		app.selected_key = -1
		for i in 0 ..< 32 {
			if app.selected_flags[i] { app.selected_key = i; break }
		}
	}
}

app_is_selected :: proc(app: ^App, index: int) -> bool {
	if index < 0 || index >= 32 { return false }
	return app.selected_flags[index]
}

app_selected_count :: proc(app: ^App) -> int {
	n := 0
	for i in 0 ..< 32 { if app.selected_flags[i] { n += 1 } }
	return n
}

app_select_all :: proc(app: ^App) {
	page := app_page(app)
	if page == nil { return }
	for k in page.keys {
		if k.index >= 0 && k.index < 32 { app.selected_flags[k.index] = true }
	}
	if len(page.keys) > 0 { app.selected_key = page.keys[0].index }
}

app_delete_selected :: proc(app: ^App) {
	page := app_page(app)
	if page == nil { return }
	one_target := -1
	selected_count := 0
	for k in page.keys {
		if app_is_selected(app, k.index) {
			selected_count += 1
			one_target = selected_count == 1 ? k.index : -2
		}
	}
	if selected_count > 1 { _ = app_save_group_undo(app) } else if one_target >= 0 { _ = app_save_key_undo(app, one_target) } else { app_clear_key_undo(app) }
	n := 0
	for &k in page.keys {
		if app_is_selected(app, k.index) {
			app_clear_live_key(app, &k, k.index)
			n += 1
		}
	}
	if n == 0 { return }
	if selected_count == 1 && one_target >= 0 {
		app_finish_key_undo(app, one_target)
	} else if selected_count > 1 {
		app_finish_group_undo(app)
	}
	app_clear_selection(app)
	app_mark_dirty(app)
	app_refresh(app, true)
	app_toast(app, n == 1 ? "Key cleared" : fmt.tprintf("%d keys cleared", n))
}

app_copy_key :: proc(app: ^App, cut: bool) {
	if app_selected_count(app) == 0 && app.selected_key >= 0 {
		app.selected_flags[app.selected_key] = true
	}
	n := app_selected_count(app)
	if n == 0 {
		app_toast(app, "Select a key to copy")
		return
	}
	for &old in app.clip_keys { config.destroy_key(&old) }
	clear(&app.clip_keys)
	app.clip_cols = app.deck_cols > 0 ? app.deck_cols : 5
	page := app_page(app)
	if page == nil { return }
	for k in page.keys {
		if app_is_selected(app, k.index) {
			append(&app.clip_keys, config.clone_key(k))
		}
	}
	app.has_clip = len(app.clip_keys) > 0
	if cut {
		app_clear_key_undo(app)
		for &k in page.keys {
			if app_is_selected(app, k.index) { app_clear_live_key(app, &k, k.index) }
		}
		app_clear_selection(app)
		app_reset_key_steps(app)
		app_mark_dirty(app)
		app_refresh(app, true)
		app_toast(app, n == 1 ? "Key cut" : fmt.tprintf("%d keys cut", n))
	} else {
		app_toast(app, n == 1 ? "Key copied" : fmt.tprintf("%d keys copied", n))
	}
}

app_clear_live_key :: proc(app: ^App, key: ^config.Key, index: int) {
	if key == nil { return }
	app_cancel_pending_key(app, key)
	app_reap_state_command(app, index)
	app_action_clear_owner(app, &key.action)
	for &st in key.steps { app_action_clear_owner(app, &st.action) }
	if config.key_is_owned(key) { config.destroy_key(key) }
	key^ = config.clone_key(config.empty_key(index))
	if index >= 0 && index < 32 { app.key_step_idx[index] = 0 }
}

// Replace one live key with a deep copy. Live config keys are owned by
// construction; the replacement only destroys the current key when it carries
// the owned marker, so borrowed fixture/preset keys are left intact.
app_replace_key :: proc(app: ^App, target: int, src: config.Key) -> bool {
	page := app_page(app)
	if page == nil { return false }
	key := config.find_key(page, target)
	if key == nil { return false }
	idx := key.index
	app_cancel_pending_key(app, key)
	app_reap_state_command(app, idx)
	app_action_clear_owner(app, &key.action)
	for &st in key.steps { app_action_clear_owner(app, &st.action) }
	if config.key_is_owned(key) { config.destroy_key(key) }
	key^ = config.clone_key(src)
	key.index = idx
	if idx >= 0 && idx < 32 { app.key_step_idx[idx] = 0 }
	app_select_only(app, target)
	return true
}

app_clear_key_undo :: proc(app: ^App) {
	if app.undo_valid { config.destroy_key(&app.undo_key) }
	if app.undo_post_valid { config.destroy_key(&app.undo_post) }
	for &k in app.undo_group_keys { config.destroy_key(&k) }
	for &k in app.undo_group_post_keys { config.destroy_key(&k) }
	clear(&app.undo_group_keys)
	clear(&app.undo_group_post_keys)
	clear(&app.undo_group_indices)
	app.undo_group_valid = false
	app.undo_valid = false
	app.undo_post_valid = false
	app.undo_index = -1
	app.undo_profile = -1
	app.undo_page = -1
}

app_finish_key_undo :: proc(app: ^App, target: int) {
	if !app.undo_valid { return }
	page := app_page(app)
	if page == nil { return }
	key := config.find_key(page, target)
	if key == nil { return }
	if app.undo_post_valid { config.destroy_key(&app.undo_post) }
	app.undo_post = config.clone_key(key^)
	app.undo_post_valid = true
}

app_key_json :: proc(k: config.Key) -> []u8 {
	data, err := json.marshal(k)
	if err != nil { return nil }
	return data
}

app_key_equal :: proc(a, b: config.Key) -> bool {
	ad := app_key_json(a)
	bd := app_key_json(b)
	if ad == nil || bd == nil { return false }
	defer delete(ad)
	defer delete(bd)
	if len(ad) != len(bd) { return false }
	for i in 0 ..< len(ad) { if ad[i] != bd[i] { return false } }
	return true
}

app_save_group_undo :: proc(app: ^App) -> bool {
	page := app_page(app)
	if page == nil { return false }
	app_clear_key_undo(app)
	for &k in page.keys {
		if app_is_selected(app, k.index) {
			append(&app.undo_group_keys, config.clone_key(k))
			append(&app.undo_group_indices, k.index)
		}
	}
	if len(app.undo_group_keys) == 0 { return false }
	app.undo_group_valid = true
	app.undo_profile = app.profile_idx
	app.undo_page = app.page_idx
	return true
}

app_finish_group_undo :: proc(app: ^App) {
	if !app.undo_group_valid { return }
	page := app_page(app)
	if page == nil { return }
	for &k in app.undo_group_post_keys { config.destroy_key(&k) }
	clear(&app.undo_group_post_keys)
	for idx in app.undo_group_indices {
		if key := config.find_key(page, idx); key != nil {
			append(&app.undo_group_post_keys, config.clone_key(key^))
		}
	}
}

app_save_key_undo :: proc(app: ^App, target: int) -> bool {
	page := app_page(app)
	if page == nil { return false }
	key := config.find_key(page, target)
	if key == nil { return false }
	if app.undo_valid { config.destroy_key(&app.undo_key) }
	if app.undo_post_valid { config.destroy_key(&app.undo_post) }
	app.undo_post_valid = false
	for &k in app.undo_group_keys { config.destroy_key(&k) }
	for &k in app.undo_group_post_keys { config.destroy_key(&k) }
	clear(&app.undo_group_keys)
	clear(&app.undo_group_post_keys)
	clear(&app.undo_group_indices)
	app.undo_group_valid = false
	app.undo_key = config.clone_key(key^)
	app.undo_index = target
	app.undo_profile = app.profile_idx
	app.undo_page = app.page_idx
	app.undo_valid = true
	return true
}

app_apply_key_preset :: proc(app: ^App, src: config.Key, name: string, target: int) -> bool {
	idx := target
	if idx < 0 { idx = app.selected_key }
	if idx < 0 {
		app_toast(app, "Select a key or drag a preset onto the deck")
		return false
	}
	page := app_page(app)
	if page == nil { return false }
	if !app_save_key_undo(app, idx) { return false }
	if !app_replace_key(app, idx, src) { return false }
	app_finish_key_undo(app, idx)
	app.selected_step = -1
	app.selected_key_step = -1
	app_mark_dirty(app)
	app_refresh(app, true)
	app_toast(app, fmt.tprintf("Applied %s — Ctrl+Z to undo", name))
	return true
}

app_apply_preset :: proc(app: ^App, preset_index, target: int) -> bool {
	cat := presets.catalog()
	if preset_index < 0 || preset_index >= len(cat) { return false }
	p := &cat[preset_index]
	if ok, _ := presets.validate(p); !ok { return false }
	key := presets.instantiate(p, target >= 0 ? target : app.selected_key)
	defer config.destroy_key(&key)
	return app_apply_key_preset(app, key, p.name, target)
}

app_plugin_preset_at :: proc(app: ^App, index: int) -> (^plugins.Plugin, ^plugins.Plugin_Preset, bool) {
	if app.plugins == nil || index < 0 { return nil, nil, false }
	n := 0
	for p in app.plugins.plugins {
		for &pr in p.manifest.presets {
			if n == index { return p, &pr, true }
			n += 1
		}
	}
	return nil, nil, false
}

app_apply_plugin_preset :: proc(app: ^App, preset_index, target: int) -> bool {
	p, pr, ok := app_plugin_preset_at(app, preset_index)
	if !ok || p == nil || pr == nil { return false }
	icon := pr.icon
	if len(icon) == 0 {
		if a, found := plugins.plugin_find_action(p, pr.action); found { icon = a.icon }
	}
	if len(icon) == 0 { icon = "puzzle" }
	key := config.Key{
		label = len(pr.label) > 0 ? pr.label : pr.name,
		icon = icon,
		bg = len(pr.bg) > 0 ? pr.bg : "slate",
		fg = len(pr.fg) > 0 ? pr.fg : "#FFFFFF",
		style = len(pr.style) > 0 ? pr.style : "icon_label",
		action = config.action_plugin(p.manifest.id, pr.action),
	}
	key.action.settings_json = pr.settings_json
	key.action._settings_json_owned = false
	// The key borrows manifest strings and literals. app_apply_key_preset
	// clones it; do not destroy this temporary key.
	return app_apply_key_preset(app, key, pr.name, target)
}

app_undo_preset :: proc(app: ^App) -> bool {
	if app.undo_group_valid {
		if app.profile_idx != app.undo_profile || app.page_idx != app.undo_page {
			app_clear_key_undo(app)
			app_toast(app, "Undo target changed; nothing restored")
			return false
		}
		page := app_page(app)
		if page == nil { return false }
		if len(app.undo_group_post_keys) == len(app.undo_group_indices) {
			for idx, i in app.undo_group_indices {
				key := config.find_key(page, idx)
				if key == nil || !app_key_equal(key^, app.undo_group_post_keys[i]) {
					app_clear_key_undo(app)
					app_toast(app, "Those keys changed since the deletion; undo skipped")
					return false
				}
			}
		}
		for idx, i in app.undo_group_indices {
			if i < len(app.undo_group_keys) { _ = app_replace_key(app, idx, app.undo_group_keys[i]) }
		}
		app_clear_key_undo(app)
		app_mark_dirty(app)
		app_refresh(app, true)
		app_toast(app, "Delete undone")
		return true
	}
	if !app.undo_valid { return false }
	if app.profile_idx != app.undo_profile || app.page_idx != app.undo_page {
		app_clear_key_undo(app)
		app_toast(app, "Undo target changed; nothing restored")
		return false
	}
	page := app_page(app)
	if page == nil { return false }
	key := config.find_key(page, app.undo_index)
	if key == nil { return false }
	if app.undo_post_valid && !app_key_equal(key^, app.undo_post) {
		app_clear_key_undo(app)
		app_toast(app, "That key changed since the last edit; undo skipped")
		return false
	}
	if !app_replace_key(app, app.undo_index, app.undo_key) { return false }
	app_clear_key_undo(app)
	app.selected_step = -1
	app_mark_dirty(app)
	app_refresh(app, true)
	app_toast(app, "Change undone")
	return true
}

app_paste_key :: proc(app: ^App) {
	target := app.selected_key
	if target < 0 {
		for i in 0 ..< 32 { if app.selected_flags[i] { target = i; break } }
	}
	app_paste_at(app, target)
}

app_paste_at :: proc(app: ^App, target: int) {
	app_clear_key_undo(app)
	if !app.has_clip || len(app.clip_keys) == 0 {
		app_toast(app, "Copy a key first")
		return
	}
	page := app_page(app)
	if page == nil { return }
	if target < 0 {
		app_toast(app, "Select a key to paste into")
		return
	}
	if len(app.clip_keys) == 1 {
		_ = app_replace_key(app, target, app.clip_keys[0])
	} else {
		base := 999
		for ck in app.clip_keys { if ck.index < base { base = ck.index } }
		src_cols := app.clip_cols > 0 ? app.clip_cols : 5
		cols := app.deck_cols > 0 ? app.deck_cols : 5
		base_row := base / src_cols
		base_col := base % src_cols
		tgt_row := target / cols
		tgt_col := target % cols
		for i in 0 ..< 32 { app.selected_flags[i] = false }
		for ck in app.clip_keys {
			src_row := ck.index / src_cols
			src_col := ck.index % src_cols
			dc := src_col - base_col + tgt_col
			dr := src_row - base_row + tgt_row
			if dc < 0 || dc >= cols || dr < 0 { continue }
			idx := dr * cols + dc
			key := config.find_key(page, idx)
			if key == nil { continue }
			app_cancel_pending_key(app, key)
			app_reap_state_command(app, idx)
			if config.key_is_owned(key) { config.destroy_key(key) }
			key^ = config.clone_key(ck)
			key.index = idx
			if idx < 32 { app.selected_flags[idx] = true }
		}
		app.selected_key = target
	}
	app_reset_key_steps(app)
	app_mark_dirty(app)
	app_refresh(app, true)
	app_toast(app, len(app.clip_keys) == 1 ? "Key pasted" : "Keys pasted")
}

app_duplicate_key :: proc(app: ^App) {
	app_clear_key_undo(app)
	if app_selected_count(app) == 0 && app.selected_key >= 0 {
		app.selected_flags[app.selected_key] = true
	}
	if app_selected_count(app) == 0 {
		app_toast(app, "Select a key to duplicate")
		return
	}
	page := app_page(app)
	if page == nil { return }
	top := -1
	for i in 0 ..< 32 {
		if app.selected_flags[i] && i > top { top = i }
	}
	target := -1
	for k in page.keys {
		if k.index <= top { continue }
		if k.action.kind == "none" && len(k.label) == 0 && len(k.icon) == 0 && len(k.steps) == 0 {
			target = k.index
			break
		}
	}
	if target < 0 {
		app_toast(app, "No free key to duplicate into")
		return
	}
	app_copy_key(app, false)
	app.selected_key = target
	app_paste_at(app, target)
	app_toast(app, "Key duplicated")
}

app_mark_dirty :: proc(app: ^App) {
	app.config_dirty = true
	app.save_at = app_now() + 0.6
	clear_key_textures(&app.cache)
	if !app.screensaver {
		app_render_all_device(app)
	}
}

@(private)
tool_exists :: proc(name: string) -> bool {
	path := os.get_env_alloc("PATH", context.allocator)
	defer delete(path)
	for dir in strings.split(path, ":") {
		if len(dir) == 0 { continue }
		if os.exists(fmt.tprintf("%s/%s", dir, name)) { return true }
	}
	return false
}

@(private)
run_sync :: proc(cmd: []string, cwd: string = "") -> bool {
	desc := os.Process_Desc{command = cmd}
	if len(cwd) > 0 { desc.working_dir = cwd }
	process, err := os.process_start(desc)
	if err != nil {
		fmt.eprintln("starkad: command failed:", cmd, err)
		return false
	}
	state, _ := os.process_wait(process)
	return state.exit_code == 0
}

@(private)
find_manifest :: proc(dir: string, depth: int) -> string {
	if depth < 0 { return "" }
	cand := fmt.tprintf("%s/manifest.json", dir)
	if os.exists(cand) {
		return strings.clone(cand)
	}
	f, err := os.open(dir, {.Read})
	if err != nil { return "" }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return "" }
	defer delete(infos)
	for fi in infos {
		if fi.type != .Directory { continue }
		found := find_manifest(fmt.tprintf("%s/%s", dir, fi.name), depth - 1)
		if len(found) > 0 { return found }
	}
	return ""
}

@(private)
find_manifests :: proc(dir: string, depth: int, out: ^[dynamic]string) {
	if depth < 0 { return }
	cand := fmt.tprintf("%s/manifest.json", dir)
	if os.exists(cand) {
		append(out, cand)
		return
	}
	f, err := os.open(dir, {.Read})
	if err != nil { return }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return }
	defer delete(infos)
	for fi in infos {
		if fi.type != .Directory { continue }
		if fi.name == "node_modules" || fi.name == ".git" || fi.name == "__MACOSX" { continue }
		find_manifests(fmt.tprintf("%s/%s", dir, fi.name), depth - 1, out)
	}
}

@(private)
ensure_code_built :: proc(work: string) -> bool {
	found: [dynamic]string
	defer delete(found)
	find_manifests(work, 4, &found)
	if len(found) == 0 { return false }
	ok := true
	for mf in found {
		if !ensure_code_built_for(mf) { ok = false }
	}
	return ok
}

@(private)
ensure_code_built_for :: proc(mf: string) -> bool {
	data, _ := os.read_entire_file_from_path(mf, context.allocator)
	if data == nil { return false }
	defer delete(data)
	em: plugins.Elgato_Manifest
	if json.unmarshal(data, &em) != nil {
		plugins.free_elgato_manifest(&em)
		return false
	}
	defer plugins.free_elgato_manifest(&em)
	code_lin := em.CodePathLin
	code := em.CodePath
	dir := strings.trim_suffix(mf, "/manifest.json")
	// The Linux overlay may replace either entry point. Mirror the bridge's
	// presence-based merge so the build and runtime choose the same path.
	overlay_path := fmt.tprintf("%s/manifest.linux.json", dir)
	ov: plugins.Elgato_Manifest
	defer plugins.free_elgato_manifest(&ov)
	if overlay_data, oerr := os.read_entire_file_from_path(overlay_path, context.allocator); oerr == nil {
		defer delete(overlay_data)
		if json.unmarshal(overlay_data, &ov) == nil {
			if overlay_value, perr := json.parse_bytes(overlay_data); perr == .None {
				defer json.destroy_value(overlay_value)
				if obj, is_obj := overlay_value.(json.Object); is_obj {
					if _, ok := obj["CodePathLin"]; ok { code_lin = ov.CodePathLin }
					if _, ok := obj["CodePath"]; ok { code = ov.CodePath }
				}
			}
		}
	}
	effective := code_lin
	if len(effective) == 0 { effective = code }
	if len(effective) == 0 {
		// Native/custom plugins may declare a command instead of a Node entry
		// point; there is nothing to build, so leave validation to the runtime.
		return true
	}
	if plugin_entrypoint_ok(dir, effective) {
		return true
	}
	// Node/TS plugins are built from the package that contains the .sdPlugin
	// directory (repo root or one level above).
	build_dir := dir
	if !os.exists(fmt.tprintf("%s/package.json", build_dir)) {
		if idx := strings.last_index(build_dir, "/"); idx > 0 {
			build_dir = build_dir[:idx]
		}
	}
	if !os.exists(fmt.tprintf("%s/package.json", build_dir)) {
		return false
	}
	if !tool_exists("npm") { return false }
	fmt.println("starkad: building plugin in", build_dir)
	if !run_sync([]string{"npm", "install", "--no-audit", "--no-fund"}, build_dir) { return false }
	if !run_sync([]string{"npm", "run", "build"}, build_dir) { return false }
	return plugin_entrypoint_ok(dir, effective)
}

@(private)
remove_tree_nofollow :: proc(path: string) {
	info, err := os.lstat(path, context.temp_allocator)
	if err != nil { return }
	if info.type == .Symlink {
		_ = os.remove(path)
	} else {
		_ = os.remove_all(path)
	}
}

@(private)
plugin_install_lock :: proc(dest_root: string) -> (posix.FD, bool) {
	path := fmt.tprintf("%s/.install.lock", dest_root)
	cpath := strings.clone_to_cstring(path)
	defer delete(cpath)
	fd := posix.open(cpath, {.RDWR, .CREAT, .CLOEXEC}, {.IRUSR, .IWUSR, .IRGRP, .IROTH})
	if fd < 0 { return fd, false }
	fl: posix.flock
	fl.l_type = .WRLCK
	fl.l_whence = 0
	fl.l_start = 0
	fl.l_len = 0
	if posix.fcntl(fd, .SETLK, &fl) != 0 {
		_ = posix.close(fd)
		return -1, false
	}
	return fd, true
}

@(private)
recover_plugin_transactions_locked :: proc(dest_root: string) {
	fd, ok := plugin_install_lock(dest_root)
	if !ok { return }
	recover_plugin_transactions(dest_root)
	_ = posix.close(fd)
}

@(private)
cleanup_install_temps :: proc(tmp_root: string) {
	if len(tmp_root) == 0 { return }
	f, err := os.open(tmp_root, {.Read})
	if err != nil { return }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return }
	defer delete(infos)
	now := time.time_to_unix_nano(time.now())
	for fi in infos {
		if !strings.has_prefix(fi.name, "starkad-install-") { continue }
		stamp, ok := strconv.parse_int(fi.name[len("starkad-install-"):])
		if !ok || now - i64(stamp) < i64(time.Hour) { continue }
		remove_tree_nofollow(fmt.tprintf("%s/%s", tmp_root, fi.name))
	}
}

@(private)
recover_plugin_transactions :: proc(dest_root: string) {
	if len(dest_root) == 0 || !os.exists(dest_root) { return }
	f, err := os.open(dest_root, {.Read})
	if err != nil { return }
	infos, derr := os.read_directory(f, -1, context.allocator)
	_ = os.close(f)
	if derr != nil { return }
	defer delete(infos)
	for fi in infos {
		if !strings.has_prefix(fi.name, ".") { continue }
		full := fmt.tprintf("%s/%s", dest_root, fi.name)
		if strings.has_prefix(fi.name, ".starkad-stage-") {
			remove_tree_nofollow(full)
			continue
		}
		idx := strings.last_index(fi.name, ".old-")
		if idx > 1 {
			if _, numeric := strconv.parse_int(fi.name[idx + len(".old-"):]); !numeric { continue }
			base := fi.name[1:idx]
			if !safe_plugin_component(base) { continue }
			if info, lerr := os.lstat(full, context.temp_allocator); lerr != nil || info.type == .Symlink {
				remove_tree_nofollow(full)
				continue
			}
			dest := fmt.tprintf("%s/%s", dest_root, base)
			if !os.exists(dest) {
				if os.rename(full, dest) == nil { fmt.eprintln("starkad: recovered interrupted plugin install:", base) }
			} else {
				remove_tree_nofollow(full)
			}
		}
	}
}

@(private)
plugin_entrypoint_ok :: proc(dir, rel: string) -> bool {
	if len(rel) == 0 || os.is_absolute_path(rel) { return false }
	base, berr := os.get_absolute_path(dir, context.temp_allocator)
	if berr != nil { return false }
	cand, cerr := os.get_absolute_path(fmt.tprintf("%s/%s", dir, rel), context.temp_allocator)
	if cerr != nil { return false }
	if !strings.has_prefix(cand, fmt.tprintf("%s/", strings.trim_suffix(base, "/"))) { return false }
	info, serr := os.stat(cand, context.temp_allocator)
	return serr == nil && info.type == .Regular
}

@(private)
install_manifest_usable :: proc(dir: string) -> bool {
	data, err := os.read_entire_file_from_path(fmt.tprintf("%s/manifest.json", dir), context.temp_allocator)
	if err != nil { return false }
	M :: struct {
		id: string `json:"id"`, UUID: string `json:"UUID"`,
		command: []string `json:"command"`,
		CodePath: string `json:"CodePath"`, CodePathLin: string `json:"CodePathLin"`,
		actions: []struct{} `json:"actions"`, Actions: []struct{} `json:"Actions"`,
	}
	m: M
	if json.unmarshal(data, &m) != nil { return false }
	if len(m.command) > 0 {
		if len(m.command[0]) == 0 { return false }
		if len(m.id) > 0 { return true }
	}
	effective_id := m.UUID
	lin := m.CodePathLin
	code := m.CodePath
	has_actions := len(m.Actions) > 0
	if od, oerr := os.read_entire_file_from_path(fmt.tprintf("%s/manifest.linux.json", dir), context.temp_allocator); oerr == nil {
		O :: struct {
			Name: string `json:"Name"`,
			UUID: string `json:"UUID"`,
			CodePath: string `json:"CodePath"`, CodePathLin: string `json:"CodePathLin"`,
			Actions: []struct{} `json:"Actions"`,
		}
		o: O
		if json.unmarshal(od, &o) == nil {
			if val, perr := json.parse_bytes(od); perr == .None {
				defer json.destroy_value(val)
				if obj, is_obj := val.(json.Object); is_obj {
					if _, has_uuid := obj["UUID"]; has_uuid { effective_id = o.UUID }
					if _, ok := obj["CodePathLin"]; ok { lin = o.CodePathLin }
					if _, ok := obj["CodePath"]; ok { code = o.CodePath }
					if _, has_actions_upper := obj["Actions"]; has_actions_upper { has_actions = len(o.Actions) > 0 }
				}
			}
		}
	}
	if len(effective_id) == 0 { return false }
	if !has_actions { return false }
	effective := lin
	if len(effective) == 0 { effective = code }
	return plugin_entrypoint_ok(dir, effective)
}

@(private)
install_manifest_id :: proc(dir: string) -> string {
	data, err := os.read_entire_file_from_path(fmt.tprintf("%s/manifest.json", dir), context.temp_allocator)
	if err != nil { return "" }
	M :: struct { id: string `json:"id"`, UUID: string `json:"UUID"`, command: []string `json:"command"` }
	m: M
	if json.unmarshal(data, &m) != nil { return "" }
	if len(m.command) > 0 && len(m.id) > 0 { return m.id }
	if od, oerr := os.read_entire_file_from_path(fmt.tprintf("%s/manifest.linux.json", dir), context.temp_allocator); oerr == nil {
		O :: struct { Name: string `json:"Name"`, UUID: string `json:"UUID"` }
		o: O
		if json.unmarshal(od, &o) == nil {
			if len(o.UUID) > 0 { return o.UUID }
		}
	}
	if len(m.UUID) > 0 { return m.UUID }
	return m.id
}

@(private)
install_plugin_tree :: proc(dest_root, name, src: string, allow_replace := false) -> (bool, string) {
	seq := int(time.time_to_unix_nano(time.now()))
	stage_root := fmt.tprintf("%s/.starkad-stage-%d", dest_root, seq)
	stage := fmt.tprintf("%s/%s", stage_root, name)
	backup := fmt.tprintf("%s/.%s.old-%d", dest_root, name, seq)
	dest := fmt.tprintf("%s/%s", dest_root, name)
	defer remove_tree_nofollow(stage_root)
	if err := os.make_directory_all(stage_root); err != nil {
		return false, fmt.tprintf("Could not create staging directory: %v", err)
	}
	if !run_sync([]string{"cp", "-RP", "--", fmt.tprintf("%s/.", src), stage}) {
		return false, "Could not copy plugin into staging directory"
	}
	if !install_manifest_usable(stage) {
		return false, "Plugin copy has no usable manifest"
	}
	id := install_manifest_id(stage)
	if len(id) > 0 {
		if dirf, derr := os.open(dest_root, {.Read}); derr == nil {
			dirs, _ := os.read_directory(dirf, -1, context.temp_allocator)
			_ = os.close(dirf)
			for fi in dirs {
				if fi.type != .Directory || strings.has_prefix(fi.name, ".") { continue }
				other := fmt.tprintf("%s/%s", dest_root, fi.name)
				if other == dest { continue }
				if install_manifest_id(other) == id {
					return false, fmt.tprintf("Plugin ID %s is already installed in %s", id, fi.name)
				}
			}
		}
	}
	had_old := os.exists(dest)
	if had_old && !allow_replace {
		return false, "Plugin is already installed; remove it before reinstalling"
	}
	if had_old {
		if err := os.rename(dest, backup); err != nil {
			return false, fmt.tprintf("Could not preserve the existing plugin: %v", err)
		}
	}
	if err := os.rename(stage, dest); err != nil {
		if had_old { _ = os.rename(backup, dest) }
		return false, fmt.tprintf("Could not install plugin: %v", err)
	}
	if had_old { remove_tree_nofollow(backup) }
	return true, ""
}

@(private)
safe_plugin_component :: proc(name: string) -> bool {
	if len(name) == 0 || name[0] == '.' { return false }
	for c in name {
		if c == '/' || c == '\\' || c < 0x20 || c == 0x7f { return false }
	}
	return true
}

@(private)
app_install_log_path :: proc() -> string {
	cache := os.get_env_alloc("XDG_CACHE_HOME", context.temp_allocator)
	if len(cache) == 0 {
		home := os.get_env_alloc("HOME", context.temp_allocator)
		cache = fmt.tprintf("%s/.cache", home)
	}
	dir := fmt.tprintf("%s/starkad", cache)
	_ = os.make_directory_all(dir)
	return fmt.tprintf("%s/install.log", dir)
}

app_start_install_plugin :: proc(app: ^App, src: string) -> bool {
	if app.install_running || len(strings.trim_space(src)) == 0 { return false }
	if strings.has_prefix(strings.to_lower(strings.trim_space(src)), "http://") {
		app_toast_error(app, "Plugin downloads must use https")
		return false
	}
	if info, serr := os.stat(src, context.temp_allocator); serr == nil && info.type == .Directory {
		data, derr := os.read_entire_file_from_path(fmt.tprintf("%s/manifest.json", src), context.temp_allocator)
		if derr == nil {
			Named :: struct { id: string `json:"id"`, UUID: string `json:"UUID"` }
			n: Named
			if json.unmarshal(data, &n) == nil {
				id := len(n.UUID) > 0 ? n.UUID : n.id
				if len(id) > 0 {
					name := strings.has_suffix(id, ".sdPlugin") ? id : fmt.tprintf("%s.sdPlugin", id)
					if os.exists(fmt.tprintf("%s/%s", app.plugin_dir, name)) {
						app_toast_error(app, fmt.tprintf("%s is already installed; remove it before reinstalling", id))
						return false
					}
				}
			}
		}
	}
	exe := os.args[0]
	if real, err := os.read_link("/proc/self/exe", context.temp_allocator); err == nil && len(real) > 0 {
		exe = real
		if strings.has_suffix(exe, " (deleted)") { exe = strings.trim_suffix(exe, " (deleted)") }
	} else if !strings.has_prefix(exe, "/") {
		if cwd, cerr := os.get_working_directory(context.temp_allocator); cerr == nil { exe = fmt.tprintf("%s/%s", cwd, exe) }
	}
	if !os.exists(exe) { exe = fmt.tprintf("/proc/%d/exe", os.get_pid()) }
	command := []string{exe, "--install-plugin", src, "--plugin-dir", app.plugin_dir}
	grouped := false
	if os.exists("/usr/bin/setsid") {
		wrapped := make([]string, len(command) + 2)
		wrapped[0] = "/usr/bin/setsid"
		wrapped[1] = "--"
		copy(wrapped[2:], command)
		command = wrapped
		grouped = true
	}
	log_path := app_install_log_path()
	if info, serr := os.stat(log_path, context.temp_allocator); serr == nil && info.size > 1024 * 1024 {
		_ = os.rename(log_path, fmt.tprintf("%s.1", log_path))
	}
	log_file: ^os.File
	if f, lerr := os.open(log_path, {.Write, .Create, .Append}, os.perm_number(0o600)); lerr == nil {
		log_file = f
		_ = os.change_mode(log_path, os.perm_number(0o600))
	}
	desc := os.Process_Desc{command = command, stdout = log_file, stderr = log_file}
	process, err := os.process_start(desc)
	if log_file != nil { _ = os.close(log_file) }
	if grouped { delete(command) }
	if err != nil {
		app_toast_error(app, "Could not start plugin installer")
		return false
	}
	app.install_process = process
	app.install_pgid = grouped
	app.install_running = true
	app.install_started = app_now()
	app_toast(app, "Installing plugin…")
	return true
}

app_cancel_install_plugin :: proc(app: ^App) {
	if !app.install_running { return }
	if app.install_pgid { _ = posix.kill(-posix.pid_t(app.install_process.pid), .SIGKILL) }
	_ = os.process_kill(app.install_process)
	_, _ = os.process_wait(app.install_process)
	app.install_running = false
	app.install_pgid = false
	app.install_started = 0
	app.install_process = os.Process{}
	recover_plugin_transactions_locked(app.plugin_dir)
	app_toast(app, "Plugin install cancelled")
}

app_poll_install_plugin :: proc(app: ^App) {
	if !app.install_running { return }
	if app_now() - app.install_started > 900.0 {
		if app.install_pgid { _ = posix.kill(-posix.pid_t(app.install_process.pid), .SIGKILL) }
		_ = posix.kill(posix.pid_t(app.install_process.pid), .SIGKILL)
		_, _ = os.process_wait(app.install_process)
		app.install_running = false
		app.install_pgid = false
		app.install_started = 0
		app.install_process = os.Process{}
		recover_plugin_transactions_locked(app.plugin_dir)
		app_toast(app, "Plugin install timed out")
		return
	}
	state, werr := os.process_wait(app.install_process, 0)
	if werr == .Timeout { return }
	if app.install_pgid { _ = posix.kill(-posix.pid_t(app.install_process.pid), .SIGKILL) }
	app.install_running = false
	app.install_pgid = false
	app.install_process = os.Process{}
	app.install_started = 0
	recover_plugin_transactions_locked(app.plugin_dir)
	if werr == nil && state.exited && state.exit_code == 0 {
		app_reload_plugins(app)
		app_toast(app, "Plugin installed")
	} else {
		app_toast_error(app, fmt.tprintf("Plugin install failed; see %s", app_install_log_path()))
	}
}

// Install a plugin from a git URL, a .streamDeckPlugin/.zip archive, or a
// local directory. Returns a human-readable result.
app_install_plugin :: proc(app: ^App, src: string) -> (bool, string) {
	if len(strings.trim_space(src)) == 0 {
		return false, "No plugin source given"
	}
	lower_src := strings.to_lower(strings.trim_space(src))
	if strings.contains(lower_src, "://") && !strings.has_prefix(lower_src, "https://") {
		return false, "Plugin downloads must use https"
	}
	if !os.exists(src) && !strings.contains(lower_src, "://") && strings.contains(lower_src, ":") {
		return false, "Plugin downloads must use https"
	}
	dest_root := app.plugin_dir
	if len(dest_root) == 0 {
		dest_root = fmt.tprintf("%s/plugins", app.root)
	}
	_ = os.make_directory_all(dest_root)
	lock_fd, locked := plugin_install_lock(dest_root)
	if !locked { return false, "Another plugin install is in progress" }
	defer posix.close(lock_fd)
	recover_plugin_transactions(dest_root)
	cache_root, cache_err := os.user_cache_dir(context.allocator)
	if cache_err != nil { return false, "Could not resolve the cache directory" }
	defer delete(cache_root)
	tmp_root := fmt.tprintf("%s/starkad/tmp", cache_root)
	if err := os.make_directory_all(tmp_root, os.perm_number(0o700)); err != nil && err != .Exist {
		return false, "Could not create install workspace"
	}
	cleanup_install_temps(tmp_root)
	tmp := fmt.tprintf("%s/starkad-install-%d", tmp_root, time.time_to_unix_nano(time.now()))
	if err := os.make_directory_all(tmp, os.perm_number(0o700)); err != nil && err != .Exist {
		return false, "Could not create install workspace"
	}
	defer remove_tree_nofollow(tmp)

	work := ""
	if strings.has_suffix(src, ".zip") || strings.has_suffix(src, ".streamDeckPlugin") {
		archive := src
		if !os.exists(archive) {
			archive = fmt.tprintf("%s/plugin.zip", tmp)
			downloaded := false
			if tool_exists("curl") {
				downloaded = run_sync([]string{"curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "-o", archive, "--", src})
			}
			if !downloaded { return false, "Download failed; install curl for HTTPS plugin downloads" }
		}
		unpack := fmt.tprintf("%s/unpacked", tmp)
		_ = os.make_directory_all(unpack)
		extract := "import sys,zipfile;z=zipfile.ZipFile(sys.argv[1]);infos=z.infolist();total=0;count=0\nfor i in infos:\n count+=1;total+=i.file_size\n if count>2000 or total>256*1024*1024: raise SystemExit('bundle too large')\n if i.is_dir(): continue\nz.extractall(sys.argv[2])"
		if !run_sync([]string{"python3", "-c", extract, archive, unpack}) {
			return false, "Unzip failed"
		}
		work = unpack
	} else if os.exists(src) {
		work = src
	} else {
		repo := fmt.tprintf("%s/repo", tmp)
		if !run_sync([]string{"git", "-c", "protocol.http.allow=never", "-c", "protocol.git.allow=never", "-c", "http.followRedirects=false", "clone", "--depth", "1", "--", src, repo}) {
			return false, "git clone failed"
		}
		work = repo
	}

	if !ensure_code_built(work) {
		return false, "Plugin build failed or entry point is missing"
	}
	found: [dynamic]string
	defer delete(found)
	find_manifests(work, 4, &found)
	if len(found) == 0 {
		return false, "No manifest.json found in plugin source"
	}
	names: [dynamic]string
	defer delete(names)
	for mf in found {
		plugin_src := strings.trim_suffix(mf, "/manifest.json")
		name := plugin_src
		if idx := strings.last_index(plugin_src, "/"); idx >= 0 {
			name = plugin_src[idx + 1:]
		}
		if data, derr := os.read_entire_file_from_path(mf, context.allocator); derr == nil {
			Named :: struct {
				id:   string `json:"id"`,
				UUID: string `json:"UUID"`,
			}
			n: Named
			if json.unmarshal(data, &n) == nil {
				if len(n.UUID) > 0 { name = n.UUID }
				else if len(n.id) > 0 { name = n.id }
			}
			delete(data)
		}
		if !safe_plugin_component(name) {
			fmt.eprintln("starkad: refusing unsafe plugin name:", name)
			continue
		}
		if !strings.has_suffix(name, ".sdPlugin") { name = fmt.tprintf("%s.sdPlugin", name) }
		if !safe_plugin_component(name) {
			fmt.eprintln("starkad: refusing unsafe plugin name:", name)
			continue
		}
		allow_replace := os.get_env("STARKAD_ALLOW_PLUGIN_REPLACE", context.temp_allocator) == "1"
		if strings.trim_suffix(plugin_src, "/") == strings.trim_suffix(fmt.tprintf("%s/%s", dest_root, name), "/") { allow_replace = true }
		if ok, why := install_plugin_tree(dest_root, name, plugin_src, allow_replace); ok {
			append(&names, name)
		} else {
			fmt.eprintln("starkad: plugin install failed:", why)
		}
	}
	if len(names) == 0 {
		return false, "Could not copy plugin into plugin directory"
	}
	if len(names) == 1 {
		return true, fmt.tprintf("Installed %s into %s", names[0], dest_root)
	}
	return true, fmt.tprintf("Installed %d plugins into %s", len(names), dest_root)
}

app_save :: proc(app: ^App) {
	if !app.config_read_ok {
		app_toast(app, "Config is damaged; use starkad --reset-config before editing")
		app.save_at = app_now() + 3600.0
		return
	}
	if config.save_config(&app.cfg) {
		app.config_dirty = false
		app_toast(app, "Settings saved")
	} else {
		app.save_at = app_now() + 5.0
		app_toast_error(app, "Could not save config; check disk and permissions")
	}
}

app_toast :: proc(app: ^App, msg: string, is_error := false) {
	if len(app.toast_msg) > 0 {
		delete(app.toast_msg)
	}
	app.toast_msg = strings.clone(msg)
	app.toast_until = app_now() + 3.0
	app.toast_error = is_error
}

app_toast_error :: proc(app: ^App, msg: string) {
	app_toast(app, msg, true)
}

app_nav_cycle :: proc(app: ^App, backwards: bool) {
	if app.modal != .None { return }
	switch app.nav_region {
	case .None, .Palette:
		app.nav_region = backwards ? .Profiles : .Deck
	case .Deck:
		app.nav_region = backwards ? .Profiles : .Pages
	case .Pages:
		app.nav_region = backwards ? .Deck : .Profiles
	case .Profiles:
		app.nav_region = backwards ? .Pages : .Deck
	}
	if app.nav_region == .Deck && app.selected_key < 0 { app.selected_key = 0 }
	label := "Deck"
	if app.nav_region == .Pages { label = "Pages" }
	if app.nav_region == .Profiles { label = "Profiles" }
	app_toast(app, fmt.tprintf("Keyboard focus: %s", label))
}

app_nav_move :: proc(app: ^App, dx, dy: int) {
	switch app.nav_region {
	case .Deck:
		if app.selected_key < 0 { app.selected_key = 0; return }
		cols := app.deck_cols > 0 ? app.deck_cols : 5
		rows := app.deck_rows > 0 ? app.deck_rows : 3
		idx := app.selected_key
		col := idx % cols
		row := idx / cols
		col = clamp(col + dx, 0, cols - 1)
		row = clamp(row + dy, 0, rows - 1)
		app_select_only(app, row * cols + col)
	case .Pages:
		prof := app_profile(app)
		if prof == nil { return }
		idx := clamp(app.page_idx + dy, 0, len(prof.pages) - 1)
		if idx != app.page_idx { app_change_page_index(app, idx) }
	case .Profiles:
		idx := clamp(app.profile_idx + dy, 0, len(app.cfg.profiles) - 1)
		if idx != app.profile_idx {
			app.profile_idx = idx
			app.page_idx = 0
			app.recording = false
			app_clear_selection(app)
			app_reset_key_steps(app)
			app_stop_state_commands(app)
			app.state_poll_at = 0
			app.scroll_sidebar = 0
			app.scroll_inspector = 0
			app_remember_profile(app)
			app_refresh(app, true)
		}
	case .None, .Palette:
	}
}

app_palette_clear_rows :: proc(app: ^App) {
	for i in 0 ..< len(app.palette_row_kind) { app.palette_row_kind[i] = 0 }
}

app_palette_record_row :: proc(app: ^App, slot: int, kind: u8, index := -1, plugin := -1, action := -1, builtin: string = "") {
	if slot < 0 || slot >= len(app.palette_row_kind) { return }
	app.palette_row_kind[slot] = kind
	app.palette_row_index[slot] = index
	app.palette_row_plugin[slot] = plugin
	app.palette_row_action[slot] = action
	app.palette_row_builtin[slot] = builtin
}

app_palette_focus_move :: proc(app: ^App, delta: int) {
	if app.palette_row_count <= 0 { return }
	app.palette_focus = clamp(app.palette_focus + delta, 0, app.palette_row_count - 1)
	if app.palette_focus < len(app.palette_row_kind) {
		app.palette_focus_kind = app.palette_row_kind[app.palette_focus]
		app.palette_focus_index = app.palette_row_index[app.palette_focus]
		app.palette_focus_plugin = app.palette_row_plugin[app.palette_focus]
		app.palette_focus_action = app.palette_row_action[app.palette_focus]
		app.palette_focus_builtin = app.palette_row_builtin[app.palette_focus]
	}
	_, py, _, ph := app_palette_rect(app)
	list_top := (app.step_mode || app.key_step_mode || app.trigger_action_mode || app.trigger_step_mode) ? py + 126 : py + 166
	list_bottom := py + ph - 16
	if app.palette_focus >= len(app.palette_row_y) { return }
	old_scroll := app.palette_scroll
	top := app.palette_row_y[app.palette_focus]
	h := app.palette_row_h[app.palette_focus]
	if top < list_top { app.palette_scroll = max(0, app.palette_scroll - (list_top - top) - 4) }
	if top + h > list_bottom { app.palette_scroll += (top + h - list_bottom) + 4 }
	// Keep keyboard activation correct even if Enter arrives before the next draw.
	app.palette_focus_y = top - (app.palette_scroll - old_scroll)
	app.palette_focus_h = h
}

app_activate_palette_focus :: proc(app: ^App) {
	if app.palette_row_count <= 0 || app.palette_focus_kind == 0 { return }
	app.palette_focus = clamp(app.palette_focus, 0, app.palette_row_count - 1)
	applied := false
	add_mode := app.step_mode || app.key_step_mode || app.trigger_action_mode || app.trigger_step_mode
	if app.palette_focus_kind == 1 {
		if add_mode {
			action := app_step_default(app, app.palette_focus_builtin)
			if app.trigger_action_mode {
				app_set_trigger_action(app, action)
			} else if app.key_step_mode {
				app_add_key_step(app, app.palette_focus_builtin)
			} else {
				app_add_step(app, app.palette_focus_builtin)
			}
			applied = true
		} else {
			app_assign_builtin(app, app.palette_focus_builtin)
			applied = true
		}
	} else if app.palette_focus_kind == 2 {
		applied = app_apply_preset(app, app.palette_focus_index, app.selected_key)
	} else if app.palette_focus_kind == 3 {
		if app.plugins != nil && app.palette_focus_plugin >= 0 && app.palette_focus_plugin < len(app.plugins.plugins) {
			p := app.plugins.plugins[app.palette_focus_plugin]
			if app.palette_focus_action >= 0 && app.palette_focus_action < len(p.manifest.actions) {
				a := p.manifest.actions[app.palette_focus_action]
				if add_mode {
					if app.trigger_action_mode {
						app_set_trigger_action(app, config.action_plugin(p.manifest.id, a.id))
					} else if app.key_step_mode {
						app_add_key_plugin_step(app, p, a)
					} else {
						app_add_plugin_step(app, p, a)
					}
				} else {
					app_assign_plugin(app, p, a)
				}
				applied = true
			}
		}
	} else if app.palette_focus_kind == 4 {
		applied = app_apply_plugin_preset(app, app.palette_focus_index, app.selected_key)
	}
	if applied {
		app_close_palette(app)
		app_mark_dirty(app)
		app_refresh(app, true)
	}
}

app_nav_activate :: proc(app: ^App) {
	if app.nav_region == .Deck && app.selected_key >= 0 {
		app_open_palette(app, .Actions)
	}
}

app_change_page_index :: proc(app: ^App, idx: int) {
	app.recording = false
	prof := app_profile(app)
	if prof == nil || idx < 0 || idx >= len(prof.pages) {
		return
	}
	if app.page_idx != idx {
		old := prof.pages[app.page_idx].id
		append(&app.page_history, strings.clone(old))
	}
	app.page_idx = idx
	app_clear_selection(app)
	app_reset_key_steps(app)
	app_stop_state_commands(app)
	app.state_poll_at = 0
	app.pressed_key = -1
	app_refresh(app, true)
}

app_change_page_id :: proc(app: ^App, id: string) -> bool {
	prof := app_profile(app)
	if prof == nil { return false }
	for page, i in prof.pages {
		if page.id == id {
			app_change_page_index(app, i)
			return true
		}
	}
	return false
}

app_go_back :: proc(app: ^App) -> bool {
	if len(app.page_history) == 0 {
		return false
	}
	id := app.page_history[len(app.page_history) - 1]
	resize(&app.page_history, len(app.page_history) - 1)
	defer delete(id)
	prof := app_profile(app)
	if prof == nil { return false }
	for page, i in prof.pages {
		if page.id == id {
			app_stop_state_commands(app)
			app.page_idx = i
			app_clear_selection(app)
			app_reset_key_steps(app)
			app.state_poll_at = 0
			app_refresh(app, true)
			return true
		}
	}
	return false
}

app_execute_action :: proc(app: ^App, key: ^config.Key) {
	base_ctx := app_context(app, key)
	if len(key.steps) > 0 {
		idx := app_key_step_index(app, key)
		if idx < 0 { return }
		a := key.steps[idx].action
		ctx := fmt.tprintf("%s#ks%d", base_ctx, idx)
		app_advance_key_step(app, key)
		app_execute_ctx(app, a, ctx, key.index)
		app_render_key_device(app, key.index)
		return
	}
	app_execute_ctx(app, key.action, base_ctx, key.index)
}

// Flatten a Multi Action into one deadline-ordered queue. A nested Multi
// contributes its own sequence and its total duration to the following outer
// step, so siblings cannot overtake delayed nested children.
app_enqueue_multi :: proc(app: ^App, a: config.Action, ctx: string, key_index: int, start_at: f64, depth: int) -> f64 {
	if depth > 16 {
		app_toast_error(app, "Multi actions are nested too deeply")
		return start_at
	}
	offset := start_at
	for step, si in a.steps {
		if step.kind == "ptt" {
			app_toast_error(app, "Push-to-talk cannot run inside a Multi Action")
			continue
		}
		offset += f64(step.delay_ms) / 1000.0
		step_ctx := fmt.tprintf("%s#s%d", ctx, si)
		if step.kind == "multi" {
			offset = app_enqueue_multi(app, step, step_ctx, key_index, offset, depth + 1)
		} else if len(app.pending) < 1024 {
			append(&app.pending, Pending_Action{
				at = offset,
				action = config.clone_action(step),
				ctx = strings.clone(step_ctx),
				key_index = key_index,
			})
		}
	}
	return offset
}

// Executes one action. Multi actions enqueue their steps with cumulative
// delays; everything else runs immediately. Page/profile/plugin transitions
// stay on the UI thread, while external actions spawn asynchronously.
app_execute_ctx :: proc(app: ^App, a: config.Action, ctx: string, key_index: int) {
	if a.kind == "multi" {
		if len(a.steps) == 0 {
			app_toast(app, "Multi action has no steps")
			return
		}
		_ = app_enqueue_multi(app, a, ctx, key_index, app_now(), 0)
		return
	}
	if a.kind == "set_var" {
		name := strings.trim_space(a.target)
		if len(name) == 0 {
			app_toast(app, "Name the variable in Action settings")
			return
		}
		value := a.text
		if a.mode == "toggle" {
			current, ok := vars.get(&app.var_registry, name)
			value = (!ok || !vars.truthy(current)) ? "true" : "false"
		}
		res := vars.set(&app.var_registry, name, value, .Custom)
		if res == .Protected {
			app_toast(app, "That name is reserved by a built-in variable")
		} else if res == .Invalid {
			app_toast(app, "Variable names allow letters, digits, _ and - only")
		}
		return
	}
	if a.kind == "command" && strings.trim_space(a.command) == "" {
		app_toast(app, "Add a command in Action settings")
		return
	}
	if a.kind == "none" {
		return
	} else if a.kind == "page" {
		if !app_change_page_id(app, a.page_id) {
			app_toast_error(app, "Page not found")
		}
	} else if a.kind == "back" {
		if !app_go_back(app) {
			app_toast(app, "No previous page")
		}
	} else if a.kind == "profile" {
		found := false
		for prof, i in app.cfg.profiles {
			if prof.id == a.profile_id {
				app.profile_idx = i
				app.page_idx = 0
				app_clear_selection(app)
				app_reset_key_steps(app)
				app_stop_state_commands(app)
				app.state_poll_at = 0
				app.scroll_sidebar = 0
				app.scroll_inspector = 0
				app_remember_profile(app)
				app_refresh(app, true)
				app_toast(app, fmt.tprintf("Profile: %s", prof.name))
				found = true
				break
			}
		}
		if !found {
			app_toast_error(app, "Profile not found")
		}
	} else if a.kind == "ptt" {
		_ = actions.run_ptt(a.target, true)
		app.mute_poll_at = app_now() + 0.1
	} else if a.kind == "plugin" {
		plugins.plugin_key_event(app.plugins, a.plugin_id, a.plugin_action, ctx, true, a.settings, a.settings_json)
		// Multi-action steps have no physical key-up, so complete the pair.
		if strings.contains(ctx, "#s") || strings.has_prefix(ctx, "trigger/") {
			plugins.plugin_key_event(app.plugins, a.plugin_id, a.plugin_action, ctx, false, a.settings, a.settings_json)
		}
	} else {
		ok := actions.execute(a, app_vars_env(app))
		if a.kind == "mute" {
			app.mute_poll_at = app_now() + 0.25
		}
		if !ok {
			if a.kind == "hotkey" || a.kind == "text" {
				err := actions.input_last_error()
				app_toast_error(app, len(err) > 0 ? fmt.tprintf("Input failed: %s", err) : "Input failed")
			} else {
				app_toast_error(app, "Action failed")
			}
		} else {
			app_toast(app, app_action_label(a))
		}
	}
}

@(private)
app_prune_active_contexts :: proc(app: ^App) {
	if app.plugins == nil { return }
	page := app_page(app)
	if page == nil { return }
	for i := len(app.active_ctx) - 1; i >= 0; i -= 1 {
		if app_has_pending_context(app, app.active_ctx[i]) { continue }
		keep := false
		for &key in page.keys {
			base := app_context(app, &key)
			if app.active_ctx[i] == base || strings.has_prefix(app.active_ctx[i], fmt.tprintf("%s#", base)) { keep = true; break }
		}
		if keep { continue }
		plugins.plugin_deactivate(app.plugins, app.active_pid[i], app.active_ctx[i])
		plugins.plugin_clear_display(app.plugins, app.active_ctx[i])
		delete(app.active_ctx[i])
		delete(app.active_pid[i])
		delete(app.active_aid[i])
		ordered_remove(&app.active_ctx, i)
		ordered_remove(&app.active_pid, i)
		ordered_remove(&app.active_aid, i)
	}
}

app_cancel_pending_prefix :: proc(app: ^App, prefix: string) {
	base := strings.trim_suffix(prefix, "/")
	for i := len(app.pending) - 1; i >= 0; i -= 1 {
		p := app.pending[i]
		if p.ctx != base && !strings.has_prefix(p.ctx, fmt.tprintf("%s#", base)) && !strings.has_prefix(p.ctx, fmt.tprintf("%s/", base)) { continue }
		config.free_action(&p.action)
		delete(p.ctx)
		ordered_remove(&app.pending, i)
	}
}

app_cancel_pending_key :: proc(app: ^App, key: ^config.Key) {
	if key == nil { return }
	app_cancel_pending_prefix(app, app_context(app, key))
}

app_run_pending :: proc(app: ^App) {
	for {
		idx := -1
		now := app_now()
		best_at := 0.0
		for p, i in app.pending {
			if now >= p.at && (idx < 0 || p.at < best_at) {
				idx = i
				best_at = p.at
			}
		}
		if idx < 0 {
			break
		}
		e := app.pending[idx]
		ordered_remove(&app.pending, idx)
		app_execute_ctx(app, e.action, e.ctx, e.key_index)
		config.free_action(&e.action)
		delete(e.ctx)
	}
	if len(app.pending) == 0 { app_prune_active_contexts(app) }
}

app_action_label :: proc(a: config.Action) -> string {
	switch a.kind {
	case "command": return "Ran command"
	case "open":    return fmt.tprintf("Opened %s", a.target)
	case "hotkey":  return fmt.tprintf("Sent %s", a.hotkey)
	case "volume":  return fmt.tprintf("Volume %s", a.mode)
	case "media":   return fmt.tprintf("Media %s", a.mode)
	case "page":    return "Switched page"
	case "back":    return "Went back"
	case "profile": return "Switched profile"
	case "text":    return "Typed text"
	case "plugin":  return "Plugin action"
	case "multi":   return "Multi action"
	case "set_var": return "Set variable"
	}
	return "Done"
}

@(private)
app_builtin_command_name :: proc(command: string) -> string {
	if command == config.COMMAND_LOCK { return "Lock Screen" }
	if command == config.COMMAND_SLEEP { return "Sleep" }
	if command == config.COMMAND_LOGOUT { return "Log Out" }
	if command == config.COMMAND_SCREENSAVER { return "Screensaver" }
	return "Run Command"
}

@(private)
app_builtin_command_icon :: proc(command: string) -> string {
	if command == config.COMMAND_LOCK { return "lock" }
	if command == config.COMMAND_SLEEP { return "moon" }
	if command == config.COMMAND_LOGOUT { return "power" }
	if command == config.COMMAND_SCREENSAVER { return "monitor" }
	return "terminal"
}

app_action_name :: proc(a: config.Action) -> string {
	if a.kind == "command" { return app_builtin_command_name(a.command) }
	if a.kind == "mute" { return a.target == "mic" ? "Mic Mute" : "Mute Speaker" }
	if info, ok := builtin_info(a.kind); ok { return info.name }
	return a.kind == "plugin" ? "Plugin Action" : "Action"
}

app_action_icon_state :: proc(app: ^App, a: config.Action) -> string {
	if a.kind == "mute" || a.kind == "ptt" {
		if a.target == "mic" { return app.mute_mic ? "mic_off" : "mic" }
		return app.mute_speaker ? "mute" : "volume"
	}
	if a.kind == "volume" && a.mode == "mute" {
		return app.mute_speaker ? "mute" : "volume"
	}
	return app_action_icon(a)
}

app_action_icon :: proc(a: config.Action) -> string {
	if a.kind == "command" { return app_builtin_command_icon(a.command) }
	if a.kind == "mute" { return a.target == "mic" ? "mic" : "mute" }
	if a.kind == "ptt" { return "record" }
	if info, ok := builtin_info(a.kind); ok { return info.icon }
	return a.kind == "plugin" ? "puzzle" : "dot"
}

app_sync_focus :: proc(app: ^App) {
	// Focus is polled even when switching is off so Settings can show the live
	// identity; the X11 backend consumes PropertyNotify events rather than
	// spawning xprop. Native Wayland focus needs an extension/script backend.
	if app_now() >= app.app_poll_at {
		app.app_poll_at = app_now() + 1.0
		cls := actions.active_app_class()
		inst := actions.active_app_instance()
		if len(cls) > 0 || len(inst) > 0 {
			ident := app_resolve_window_identity(cls, inst)
			identity_changed := ident.canonical != app.active_app || (len(inst) > 0 && inst != app.active_instance)
			if identity_changed {
				if len(app.active_app) > 0 { delete(app.active_app) }
				if len(app.active_instance) > 0 { delete(app.active_instance) }
				app.active_app = strings.clone(ident.canonical)
				app.active_instance = strings.clone(inst)
				if len(app.focus_last_result) > 0 { delete(app.focus_last_result) }
				app.focus_last_result = strings.clone("Focus changed")
				app.focus_last_at = app_now()
				if app.cfg.settings.auto_profiles {
					matched := -1
					best_rank := 0
					for prof, i in app.cfg.profiles {
						if len(prof.app_match) == 0 { continue }
						rank := app_match_rank(prof.app_match, &ident, prof.app_match_legacy)
						if rank > best_rank {
							best_rank = rank
							matched = i
						}
					}
					if matched >= 0 && matched != app.profile_idx {
						if app.focus != .None { app_commit_field(app) }
						app.profile_idx = matched
						app.page_idx = 0
						app_clear_selection(app)
						app_reset_key_steps(app)
						app_stop_state_commands(app)
						app.state_poll_at = 0
						app_remember_profile(app)
						app_refresh(app, true)
						app.auto_switched = true
						if len(app.focus_last_result) > 0 { delete(app.focus_last_result) }
						app.focus_last_result = strings.clone(fmt.tprintf("Switched to %s", app.cfg.profiles[matched].name))
						app.focus_last_at = app_now()
						app_toast(app, fmt.tprintf("Profile: %s", app.cfg.profiles[matched].name))
					} else if matched < 0 && app.auto_switched {
						for prof, i in app.cfg.profiles {
							if len(prof.app_match) == 0 {
								if app.profile_idx != i {
									app.profile_idx = i
									app.page_idx = 0
									app_clear_selection(app)
									app_reset_key_steps(app)
									app_stop_state_commands(app)
									app.state_poll_at = 0
									app_remember_profile(app)
									app_refresh(app, true)
								}
								break
							}
						}
						app.auto_switched = false
						if len(app.focus_last_result) > 0 { delete(app.focus_last_result) }
						app.focus_last_result = strings.clone("No profile match")
						app.focus_last_at = app_now()
					}
				}
			}
			app_identity_free(&ident)
			if len(inst) > 0 { delete(inst) }
		} else if len(app.active_app) > 0 {
			delete(app.active_app)
			app.active_app = ""
			if len(app.active_instance) > 0 { delete(app.active_instance) }
			app.active_instance = ""
		}
		if len(cls) > 0 { delete(cls) }
	}
}

app_fire_key_triggers :: proc(app: ^App, index: int, event: string) {
	now := app_now()
	for &t, i in app.cfg.triggers {
		if i >= 32 || !t.enabled || t.event != event || t.key_index != index { continue }
		if now < app.trigger_cooldown_until[i] { continue }
		if !app_trigger_condition(app, &t) { continue }
		app_fire_trigger(app, &t, i)
		app.trigger_cooldown_until[i] = now + 2.0
	}
}

app_note_key_event :: proc(app: ^App, index: int, down: bool) {
	if index < 0 || index >= 32 { return }
	if down {
		now := app_now()
		if app.key_last_up[index] > 0 && now - app.key_last_up[index] <= 0.30 {
			app_fire_key_triggers(app, index, "key_double")
			app.key_last_up[index] = 0
		}
		app.key_down[index] = true
		app.key_down_at[index] = now
		app.key_hold_fired[index] = false
		for &t, i in app.cfg.triggers {
			if i < 32 && t.event == "key_hold" && t.key_index == index {
				app.trigger_hold_fired[i] = false
				app.trigger_cooldown_until[i] = 0
				app.trigger_next[i] = 0
			}
		}
	} else {
		app.key_down[index] = false
		app.key_last_up[index] = app_now()
	}
}

app_run_key_hold_triggers :: proc(app: ^App) {
	if app.device == nil && !app.diagnostic { return }
	if app.device != nil && !app.device_present { return }
	now := app_now()
	for index in 0 ..< 32 {
		if !app.key_down[index] { continue }
		for &t, i in app.cfg.triggers {
			if i >= 32 || !t.enabled || t.event != "key_hold" || t.key_index != index { continue }
			hold := f64(max(250, min(10000, t.interval_ms))) / 1000.0
			if now - app.key_down_at[index] < hold { continue }
			if app.trigger_hold_fired[i] {
				if t.repeat_ms <= 0 { continue }
				if app.trigger_next[i] > now { continue }
			}
			if now < app.trigger_cooldown_until[i] { continue }
			if !app_trigger_condition(app, &t) { continue }
			app_fire_trigger(app, &t, i)
			app.key_hold_fired[index] = true
			app.trigger_hold_fired[i] = true
			repeat := t.repeat_ms > 0 ? f64(t.repeat_ms) / 1000.0 : 2.0
			if t.repeat_ms > 0 {
				next := app.trigger_next[i] + repeat
				app.trigger_next[i] = next > now ? next : now + repeat
				app.trigger_cooldown_until[i] = app.trigger_next[i]
			} else {
				app.trigger_cooldown_until[i] = now + 2.0
				app.trigger_next[i] = 0
			}
		}
	}
}

app_handle_device_events :: proc(app: ^App) {
	if app.device == nil || !device.device_connected(app.device) {
		return
	}
	events := device.drain_events(app.device)
	if events == nil { return }
	defer delete(events)
	for e in events {
		if e.down && app.screensaver {
			if e.index >= 0 && e.index < 32 { app.wake_key_block[e.index] = true }
			app.last_input = app_now()
			app_screen_wake(app)
			continue
		}
		if !e.down && e.index >= 0 && e.index < 32 && app.wake_key_block[e.index] {
			app.wake_key_block[e.index] = false
			continue
		}
		if !e.down { app_note_key_event(app, e.index, false) }
		if !e.down && e.index >= 0 && e.index < 32 && app.down_ptt[e.index] {
			target := app.down_ptt_targets[e.index]
			if len(target) == 0 { target = "mic" }
			_ = actions.run_mute_set_name(target, app.down_ptt_devices[e.index], true)
			if len(app.down_ptt_targets[e.index]) > 0 { delete(app.down_ptt_targets[e.index]) }
			if len(app.down_ptt_devices[e.index]) > 0 { delete(app.down_ptt_devices[e.index]) }
			app.down_ptt_targets[e.index] = ""
			app.down_ptt_devices[e.index] = ""
			app.down_ptt[e.index] = false
			app.mute_poll_at = app_now() + 0.1
			app_render_key_device(app, e.index)
			continue
		}
		page := app_page(app)
		if page == nil { continue }
		key := config.find_key(page, e.index)
		if key == nil { continue }
		if app.debug {
			fmt.println("starkad: key", e.index, e.down ? "down" : "up")
		}
		if e.down {
			app.last_input = app_now()
		}
		if e.down {
			if app.focus != .None {
				app_commit_field(app)
				sdl2.StopTextInput()
			}
			// Commit first: the field edit may replace/free the action's owned
			// settings JSON that this snapshot reads.
			act := app_key_action(app, key)
			app_select_only(app, e.index)
			app.pressed_key = e.index
			app.pressed_until = app_now() + 0.14
			if act.kind == "plugin" && e.index >= 0 && e.index < 32 {
				i := e.index
				if len(app.down_ctxs[i]) > 0 { delete(app.down_ctxs[i]) }
				if len(app.down_pids[i]) > 0 { delete(app.down_pids[i]) }
				if len(app.down_aids[i]) > 0 { delete(app.down_aids[i]) }
				if len(app.down_jsons[i]) > 0 { delete(app.down_jsons[i]) }
				app_free_settings(app.down_settings[i])
				ctx := app_context(app, key)
				if len(key.steps) > 0 { ctx = fmt.tprintf("%s#ks%d", ctx, app_key_step_index(app, key)) }
				app.down_ctxs[i] = strings.clone(ctx)
				app.down_pids[i] = strings.clone(act.plugin_id)
				app.down_aids[i] = strings.clone(act.plugin_action)
				app.down_settings[i] = app_clone_settings(act.settings)
				app.down_jsons[i] = strings.clone(act.settings_json)
			}
			if act.kind == "ptt" && e.index >= 0 && e.index < 32 {
				app.down_ptt[e.index] = true
				if len(app.down_ptt_targets[e.index]) > 0 { delete(app.down_ptt_targets[e.index]) }
				if len(app.down_ptt_devices[e.index]) > 0 { delete(app.down_ptt_devices[e.index]) }
				app.down_ptt_targets[e.index] = strings.clone(act.target)
				app.down_ptt_devices[e.index] = actions.ptt_device(act.target)
			}
			if act.kind == "ptt" {
				_ = actions.run_ptt_device(act.target, app.down_ptt_devices[e.index], true)
				app.mute_poll_at = app_now() + 0.1
				app_advance_key_step(app, key)
			} else {
				app_execute_action(app, key)
			}
			app_render_key_device(app, e.index)
			app_note_key_event(app, e.index, true)
		} else {
			if e.index >= 0 && e.index < 32 && len(app.down_pids[e.index]) > 0 {
				i := e.index
				plugins.plugin_key_event(app.plugins, app.down_pids[i], app.down_aids[i], app.down_ctxs[i], false, app.down_settings[i], app.down_jsons[i])
				delete(app.down_ctxs[i])
				delete(app.down_pids[i])
				delete(app.down_aids[i])
				if len(app.down_jsons[i]) > 0 { delete(app.down_jsons[i]) }
				app_free_settings(app.down_settings[i])
				app.down_settings[i] = nil
				app.down_ctxs[i] = ""
				app.down_pids[i] = ""
				app.down_aids[i] = ""
				app.down_jsons[i] = ""
			}
		}
	}
}

@(private)
app_action_has_mute :: proc(a: config.Action) -> bool {
	if a.kind == "mute" || a.kind == "ptt" { return true }
	if a.kind == "volume" && a.mode == "mute" { return true }
	if a.kind == "multi" {
		for st in a.steps { if app_action_has_mute(st) { return true } }
	}
	return false
}

app_has_mute_actions :: proc(app: ^App) -> bool {
	for prof in app.cfg.profiles {
		for pg in prof.pages {
			for &k in pg.keys {
				if k.state_source == "mic" || k.state_source == "speaker" { return true }
				if app_key_refs_var(&k, "mic.muted") || app_key_refs_var(&k, "speaker.muted") { return true }
				if strings.contains(k.label, "{{mic.muted}}") || strings.contains(k.label, "{{speaker.muted}}") || strings.contains(k.label_on, "{{mic.muted}}") || strings.contains(k.label_on, "{{speaker.muted}}") { return true }
				if app_action_has_mute(k.action) { return true }
				for st in k.steps { if app_action_has_mute(st.action) { return true } }
			}
		}
	}
	return false
}

@(private)
app_mute_worker :: proc(data: rawptr) {
	app := (^App)(data)
	for sync.atomic_load(&app.mute_worker_stop) == 0 {
		m, m_ok: bool = actions.mute_state_cli_ok("mic")
		o, o_ok: bool = actions.mute_state_cli_ok("speaker")
		sync.mutex_lock(&app.mute_cache_mutex)
		app.mute_cache_mic_valid = m_ok
		if m_ok { app.mute_cache_mic = m }
		app.mute_cache_speaker_valid = o_ok
		if o_ok { app.mute_cache_speaker = o }
		app.mute_cache_valid = app.mute_cache_mic_valid || app.mute_cache_speaker_valid
		sync.mutex_unlock(&app.mute_cache_mutex)
		time.sleep(2 * time.Second)
	}
}

@(private)
app_caps_worker :: proc(data: rawptr) {
	app := (^App)(data)
	for sync.atomic_load(&app.caps_worker_stop) == 0 {
		caps := actions.capslock_state()
		sync.mutex_lock(&app.caps_cache_mutex)
		app.caps_cache = caps
		app.caps_cache_valid = true
		sync.mutex_unlock(&app.caps_cache_mutex)
		time.sleep(2 * time.Second)
	}
}

app_poll_mute :: proc(app: ^App) {
	if app.mute_worker != nil {
		m: bool
		o: bool
		m_ok: bool
		o_ok: bool
		sync.mutex_lock(&app.mute_cache_mutex)
		m, o = app.mute_cache_mic, app.mute_cache_speaker
		m_ok, o_ok = app.mute_cache_mic_valid, app.mute_cache_speaker_valid
		sync.mutex_unlock(&app.mute_cache_mutex)
		changed := false
		if !m_ok { if v, ok := actions.mute_state_native("mic"); ok { m = v; m_ok = true } }
		if !o_ok { if v, ok := actions.mute_state_native("speaker"); ok { o = v; o_ok = true } }
		if m_ok && m != app.mute_mic { app.mute_mic = m; changed = true }
		if o_ok && o != app.mute_speaker { app.mute_speaker = o; changed = true }
		if changed {
			clear_key_textures(&app.cache)
			if !app.screensaver { app_render_all_device(app) }
		}
		return
	}
	m: bool
	m_ok: bool
	o: bool
	o_ok: bool
	m, m_ok = actions.mute_state_native("mic")
	o, o_ok = actions.mute_state_native("speaker")
	if !m_ok || !o_ok {
		if app.mute_worker == nil && !app.diagnostic {
			app.mute_worker = thread.create_and_start_with_data(rawptr(app), app_mute_worker, self_cleanup = false)
		}
		if !m_ok && !o_ok { return }
	}
	changed := false
	if m_ok && m != app.mute_mic { app.mute_mic = m; changed = true }
	if o_ok && o != app.mute_speaker { app.mute_speaker = o; changed = true }
	if changed {
		clear_key_textures(&app.cache)
		if !app.screensaver { app_render_all_device(app) }
	}
}

app_trigger_condition :: proc(app: ^App, t: ^config.Trigger) -> bool {
	if len(t.variable) == 0 { return true }
	value, ok := vars.get(&app.var_registry, t.variable)
	return triggers.condition_met(value, ok, t.value)
}

@(private)
app_release_active_prefix :: proc(app: ^App, prefix: string) {
	if app.plugins == nil { return }
	for i := len(app.active_ctx) - 1; i >= 0; i -= 1 {
		if app.active_ctx[i] != prefix && !strings.has_prefix(app.active_ctx[i], fmt.tprintf("%s#", prefix)) && !strings.has_prefix(app.active_ctx[i], fmt.tprintf("%s/", prefix)) { continue }
		plugins.plugin_deactivate(app.plugins, app.active_pid[i], app.active_ctx[i])
		plugins.plugin_clear_display(app.plugins, app.active_ctx[i])
		delete(app.active_ctx[i])
		delete(app.active_pid[i])
		delete(app.active_aid[i])
		ordered_remove(&app.active_ctx, i)
		ordered_remove(&app.active_pid, i)
		ordered_remove(&app.active_aid, i)
	}
}

app_fire_trigger :: proc(app: ^App, t: ^config.Trigger, index: int) {
	ctx := fmt.tprintf("trigger/%d/%s", index, t.id)
	// Trigger actions are not page keys: activate their plugin contexts first
	// so willAppear/context registration exists before key_down is sent.
	app_release_active_prefix(app, ctx)
	for &a, ai in t.actions {
		if a.kind == "ptt" {
			app_toast_error(app, "Push-to-talk cannot run from a trigger")
			continue
		}
		actx := fmt.tprintf("%s/%d", ctx, ai)
		app_activate_plugin_action(app, &a, actx)
		app_execute_ctx(app, a, actx, -1)
	}
}

// app_reset_trigger_runtime frees per-position trigger state and rearms
// interval deadlines. Call after adding, deleting, or structurally editing a
// trigger so deadlines cannot migrate to another array position.
app_reset_trigger_runtime :: proc(app: ^App) {
	for i in 0 ..< 32 {
		if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) }
		app.trigger_last_value[i] = ""
		app.trigger_last_valid[i] = false
		app.trigger_cooldown_until[i] = 0
		app.trigger_next[i] = 0
		app.trigger_hold_fired[i] = false
	}
	now := app_now()
	for &t, i in app.cfg.triggers {
		if i >= 32 { break }
		if t.event == "interval" { app.trigger_next[i] = triggers.interval_next(now, t.interval_ms) }
		if t.event == "var_change" && len(t.variable) > 0 {
			if v, ok := vars.get(&app.var_registry, t.variable); ok {
				app.trigger_last_value[i] = strings.clone(v)
				app.trigger_last_valid[i] = true
			}
		}
	}
}

// app_run_triggers is a small event layer, not an expression engine. It runs
// after built-ins are published so conditions see the current values.
//
// Variable events compare the watched value per trigger, not the registry's
// global generation. An empty Value means "any change"; a non-empty Value is an
// equality condition. After a fire, the value is re-read and the cooldown set,
// which prevents a synchronous or short-delayed self-write from looping.
app_run_triggers :: proc(app: ^App) {
	if app.screensaver { return }
	if !app.trigger_armed {
		app.trigger_armed = true
		if app.trigger_seen_focus != app.active_app {
			if len(app.trigger_seen_focus) > 0 { delete(app.trigger_seen_focus) }
			app.trigger_seen_focus = strings.clone(app.active_app)
		}
		app.trigger_seen_device = app.device_present
		app_reset_trigger_runtime(app)
		return
	}
	if len(app.cfg.triggers) == 0 {
		app.trigger_seen_gen = app.var_registry.generation
		if app.trigger_seen_focus != app.active_app {
			if len(app.trigger_seen_focus) > 0 { delete(app.trigger_seen_focus) }
			app.trigger_seen_focus = strings.clone(app.active_app)
		}
		app.trigger_seen_device = app.device_present
		return
	}
	now := app_now()
	focus_changed := app.trigger_seen_focus != app.active_app
	device_changed := app.trigger_seen_device != app.device_present
	for &t, i in app.cfg.triggers {
		if i >= 32 { break }
		if t.event == "key_hold" || t.event == "key_double" { continue }
		value, has_value := vars.get(&app.var_registry, t.variable)
		changed := false
		if t.event == "var_change" && len(t.variable) > 0 {
			if !has_value {
				// A deleted/absent variable is not a fireable transition. Drop the
				// snapshot so the first value after it appears arms without firing.
				if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) }
				app.trigger_last_value[i] = ""
				app.trigger_last_valid[i] = false
			} else if !app.trigger_last_valid[i] {
				app.trigger_last_value[i] = strings.clone(value)
				app.trigger_last_valid[i] = true
			} else {
				changed = triggers.var_changed(app.trigger_last_value[i], value, true)
			}
		}
		if !t.enabled {
			if changed {
				if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) }
				app.trigger_last_value[i] = strings.clone(value)
				app.trigger_last_valid[i] = true
			}
			continue
		}
		fire := false
		if t.event == "var_change" {
			fire = changed && (len(t.value) == 0 || (has_value && value == t.value))
		} else if t.event == "focus" {
			fire = focus_changed
		} else if t.event == "device" {
			fire = device_changed
		} else if t.event == "interval" {
			if app.trigger_next[i] == 0 { app.trigger_next[i] = triggers.interval_next(now, t.interval_ms) }
			if triggers.interval_due(now, app.trigger_next[i]) {
				app.trigger_next[i] = triggers.interval_next(now, t.interval_ms)
				fire = true
			}
		}
		if t.event != "var_change" && !app_trigger_condition(app, &t) { fire = false }
		if fire && now >= app.trigger_cooldown_until[i] {
			app_fire_trigger(app, &t, i)
			app.trigger_cooldown_until[i] = now + 2.0
			if len(t.variable) > 0 {
				if v, ok := vars.get(&app.var_registry, t.variable); ok {
					if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) }
					app.trigger_last_value[i] = strings.clone(v)
					app.trigger_last_valid[i] = true
				} else {
					if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) }
					app.trigger_last_value[i] = ""
					app.trigger_last_valid[i] = false
				}
			}
		} else if changed && !fire {
			// A change that did not satisfy the condition is consumed so a later
			// condition edit cannot replay an old transition. A change deferred by
			// cooldown keeps its old snapshot and fires when the cooldown expires.
			if len(app.trigger_last_value[i]) > 0 { delete(app.trigger_last_value[i]) }
			app.trigger_last_value[i] = strings.clone(value)
			app.trigger_last_valid[i] = true
		}
	}
	app.trigger_seen_gen = app.var_registry.generation
	if app.trigger_seen_focus != app.active_app {
		if len(app.trigger_seen_focus) > 0 { delete(app.trigger_seen_focus) }
		app.trigger_seen_focus = strings.clone(app.active_app)
	}
	app.trigger_seen_device = app.device_present
}
app_clear_bundle_preview :: proc(app: ^App) {
	if app.bundle_preview_data != nil { delete(app.bundle_preview_data) }
	app.bundle_preview_data = nil
	app.bundle_preview_kind = ""
	if len(app.bundle_preview_name) > 0 { delete(app.bundle_preview_name) }
	app.bundle_preview_name = ""
	app.bundle_preview_pages = 0
	app.bundle_preview_keys = 0
	app.bundle_preview_valid = false
	app.bundle_preview_commands = 0
	app.bundle_preview_hotkeys = 0
	app.bundle_preview_text = 0
}

@(private)
app_realpath :: proc(path: string) -> string {
	cpath, cerr := strings.clone_to_cstring(path, context.temp_allocator)
	if cerr != nil { return "" }
	resolved := posix.realpath(cpath, nil)
	if resolved == nil { return "" }
	defer posix.free(resolved)
	return strings.clone(string(resolved), context.temp_allocator)
}

@(private)
app_resolve_destination :: proc(path: string) -> string {
	// Resolve only the parent with realpath(3). os.get_absolute_path opens the
	// final component on Linux, which blocks forever when it is a FIFO.
	idx := strings.last_index(path, "/")
	dir := idx > 0 ? path[:idx] : (strings.has_prefix(path, "/") ? "/" : ".")
	base := idx >= 0 ? path[idx + 1:] : path
	if len(base) == 0 || base == "." || base == ".." { return "" }
	parent := app_realpath(dir)
	if len(parent) == 0 { return "" }
	return fmt.tprintf("%s/%s", parent, base)
}

@(private)
app_export_path_ok :: proc(app: ^App, path: string) -> bool {
	abs := app_resolve_destination(path)
	if len(abs) == 0 {
		app_toast_error(app, "Export destination directory does not exist")
		return false
	}
	cfg := config.config_path()
	cfg_abs := app_resolve_destination(cfg)
	if len(cfg_abs) == 0 { cfg_abs = cfg }
	bak_abs := app_resolve_destination(config.backup_path())
	if len(bak_abs) == 0 { bak_abs = config.backup_path() }
	if abs == cfg_abs || abs == bak_abs ||
	   strings.has_prefix(abs, fmt.tprintf("%s.pre-restore", cfg_abs)) ||
	   strings.has_prefix(abs, fmt.tprintf("%s.v0", cfg_abs)) ||
	   strings.has_prefix(abs, fmt.tprintf("%s.", bak_abs)) {
		app_toast_error(app, "Choose a destination outside the live config and backups")
		return false
	}
	if os.exists(abs) {
		app_toast_error(app, "Destination exists; choose a new filename")
		return false
	}
	return true
}

@(private)
app_write_bundle_atomic :: proc(path: string, data: []u8) -> bool {
	tmp := ""
	f: ^os.File
	for _ in 0 ..< 32 {
		seq := bundle_tmp_seq
		bundle_tmp_seq += 1
		candidate := fmt.tprintf("%s.tmp.%d.%d", path, os.get_pid(), seq)
		opened, oerr := os.open(candidate, {.Write, .Create, .Excl}, os.perm_number(0o600))
		if oerr == nil { tmp = candidate; f = opened; break }
	}
	if f == nil { return false }
	written, werr := os.write(f, data)
	if werr != nil || written != len(data) {
		_ = os.close(f)
		_ = os.remove(tmp)
		return false
	}
	if serr := os.sync(f); serr != nil {
		_ = os.close(f)
		_ = os.remove(tmp)
		return false
	}
	if cerr := os.close(f); cerr != nil {
		_ = os.remove(tmp)
		return false
	}
	// Hard-link the complete temp file into place. link(2) is atomic and fails
	// with EEXIST, unlike rename(2), which would replace a destination created
	// between an exists check and the rename.
	if lerr := os.link(tmp, path); lerr != nil {
		_ = os.remove(tmp)
		return false
	}
	_ = os.remove(tmp)
	idx := strings.last_index(path, "/")
	sync_dir := idx > 0 ? path[:idx] : (strings.has_prefix(path, "/") ? "/" : ".")
	df, derr := os.open(sync_dir, {.Read})
	if derr != nil {
		_ = os.remove(path)
		return false
	}
	sync_err := os.sync(df)
	_ = os.close(df)
	if sync_err != nil {
		_ = os.remove(path)
		return false
	}
	return true
}

app_export_page :: proc(app: ^App) -> bool {
	return app_export_page_obj(app, app_page(app))
}

app_export_page_obj :: proc(app: ^App, page: ^config.Page) -> bool {
	if page == nil { return false }
	path := strings.trim_space(app.bundle_path)
	if len(path) == 0 { app_toast(app, "Enter an export path in Settings"); return false }
	if !app_export_path_ok(app, path) { return false }
	b := bundle.make_page(page)
	defer bundle.destroy_page(&b)
	if ok, why := bundle.validate(&b); !ok {
		app_toast_error(app, fmt.tprintf("Export rejected: %s", why))
		return false
	}
	data, ok := bundle.encode(b)
	if !ok { app_toast_error(app, "Could not encode page"); return false }
	defer delete(data)
	if len(data) > 4 * 1024 * 1024 { app_toast_error(app, "Exported page exceeds the import size limit"); return false }
	if !app_write_bundle_atomic(path, data) {
		app_toast_error(app, "Export failed; check the path and permissions")
		return false
	}
	app_toast(app, fmt.tprintf("Exported %s", page.name))
	return true
}

app_export_profile :: proc(app: ^App) -> bool {
	return app_export_profile_obj(app, app_profile(app))
}

app_export_profile_obj :: proc(app: ^App, prof: ^config.Profile) -> bool {
	if prof == nil { return false }
	path := strings.trim_space(app.bundle_path)
	if len(path) == 0 { app_toast(app, "Enter an export path in Settings"); return false }
	if !app_export_path_ok(app, path) { return false }
	b := bundle.make_profile(prof)
	defer bundle.destroy_profile(&b)
	if ok, why := bundle.validate_profile(&b); !ok {
		app_toast_error(app, fmt.tprintf("Export rejected: %s", why))
		return false
	}
	data, ok := bundle.encode_profile(b)
	if !ok { app_toast_error(app, "Could not encode profile"); return false }
	defer delete(data)
	if len(data) > 8 * 1024 * 1024 { app_toast_error(app, "Exported profile exceeds the import size limit"); return false }
	if !app_write_bundle_atomic(path, data) {
		app_toast_error(app, "Export failed; check the path and permissions")
		return false
	}
	app_toast(app, fmt.tprintf("Exported profile %s", prof.name))
	return true
}

@(private)
bundle_count_action :: proc(a: config.Action, commands, hotkeys, texts: ^int) {
	if a.kind == "command" { commands^ += 1 }
	if a.kind == "hotkey" { hotkeys^ += 1 }
	if a.kind == "text" { texts^ += 1 }
	if a.kind == "multi" { for st in a.steps { bundle_count_action(st, commands, hotkeys, texts) } }
}

@(private)
bundle_count_key :: proc(k: config.Key, commands, hotkeys, texts: ^int) {
	bundle_count_action(k.action, commands, hotkeys, texts)
	for st in k.steps { bundle_count_action(st.action, commands, hotkeys, texts) }
}

app_begin_import_bundle :: proc(app: ^App) -> bool {
	app_clear_bundle_preview(app)
	path := strings.trim_space(app.bundle_path)
	if len(path) == 0 { app_toast(app, "Enter an import path in Settings"); return false }
	info, stat_err := os.stat(path, context.temp_allocator)
	if stat_err != nil { app_toast_error(app, "Could not read bundle"); return false }
	if info.type != .Regular { app_toast_error(app, "Import rejected: not a regular file"); return false }
	if info.size > 8 * 1024 * 1024 { app_toast_error(app, "Import rejected: bundle is too large"); return false }
	data, err := os.read_entire_file_from_path(path, context.temp_allocator)
	if err != nil { app_toast_error(app, "Could not read bundle"); return false }
	if len(data) > 8 * 1024 * 1024 { app_toast_error(app, "Import rejected: bundle is too large"); return false }
	if !bundle.nesting_ok(data) { app_toast_error(app, "Import rejected: bundle nesting is too deep"); return false }
	old_allocator := context.allocator
	context.allocator = context.temp_allocator
	kind := bundle.bundle_kind(data)
	preview_name := ""
	preview_pages := 0
	preview_keys := 0
	preview_kind := ""
	preview_commands := 0
	preview_hotkeys := 0
	preview_text := 0
	if kind == "page" {
		b, why, ok := bundle.decode(data)
		if !ok {
			context.allocator = old_allocator
			app_toast_error(app, fmt.tprintf("Import rejected: %s", why))
			return false
		}
		preview_kind = "page"
		preview_name = b.name
		preview_pages = 1
		preview_keys = len(b.keys)
		for k in b.keys { bundle_count_key(k, &preview_commands, &preview_hotkeys, &preview_text) }
	} else if kind == "profile" {
		b, why, ok := bundle.decode_profile(data)
		if !ok {
			context.allocator = old_allocator
			app_toast_error(app, fmt.tprintf("Import rejected: %s", why))
			return false
		}
		preview_kind = "profile"
		preview_name = b.name
		preview_pages = len(b.pages)
		for &p in b.pages {
			preview_keys += len(p.keys)
			for k in p.keys { bundle_count_key(k, &preview_commands, &preview_hotkeys, &preview_text) }
		}
	} else {
		context.allocator = old_allocator
		app_toast_error(app, "Import rejected: unknown bundle kind")
		return false
	}
	context.allocator = old_allocator
	app.bundle_preview_kind = preview_kind
	app.bundle_preview_name = strings.clone(preview_name)
	app.bundle_preview_pages = preview_pages
	app.bundle_preview_keys = preview_keys
	app.bundle_preview_commands = preview_commands
	app.bundle_preview_hotkeys = preview_hotkeys
	app.bundle_preview_text = preview_text
	app.bundle_preview_data = make([]u8, len(data))
	copy(app.bundle_preview_data, data)
	app.bundle_preview_valid = true
	app.modal = .Bundle_Preview
	app.focus = .None
	return true
}


app_cancel_bundle_preview :: proc(app: ^App) {
	app_clear_bundle_preview(app)
	app.modal = .Settings
}

@(private)
page_name_exists :: proc(prof: ^config.Profile, name: string) -> bool {
	for p in prof.pages { if p.name == name { return true } }
	return false
}

@(private)
profile_name_exists :: proc(app: ^App, name: string) -> bool {
	for p in app.cfg.profiles { if p.name == name { return true } }
	return false
}

@(private)
app_free_import_page :: proc(page: ^config.Page) {
	if page == nil { return }
	for &key in page.keys {
		if config.key_is_owned(&key) { config.destroy_key(&key) }
	}
	if len(page.keys) > 0 { delete(page.keys) }
	if len(page.id) > 0 { delete(page.id) }
	if len(page.name) > 0 { delete(page.name) }
	if len(page.app_match) > 0 { delete(page.app_match) }
	page^ = config.Page{}
}

@(private)
app_free_profile_tree :: proc(profile: ^config.Profile) {
	if profile == nil { return }
	for &page in profile.pages { app_free_import_page(&page) }
	if len(profile.pages) > 0 { delete(profile.pages) }
	if len(profile.id) > 0 { delete(profile.id) }
	if len(profile.name) > 0 { delete(profile.name) }
	if len(profile.app_match) > 0 { delete(profile.app_match) }
	profile^ = config.Profile{}
}

@(private)
app_apply_page_bundle :: proc(app: ^App, b: bundle.Page_Bundle) -> bool {
	prof := app_profile(app)
	if prof == nil { app_toast(app, "No profile to import into"); return false }
	if len(prof.pages) >= 32 { app_toast_error(app, "Profile page limit reached"); return false }
	id := fmt.tprintf("import-%d", len(prof.pages) + 1)
	for n := 0; n < 32; n += 1 {
		exists := false
		for p in prof.pages { if p.id == id { exists = true; break } }
		if !exists { break }
		id = fmt.tprintf("import-%d-%d", len(prof.pages) + 1, n + 2)
	}
	keys := bundle.keys_in_order(b)
	name := b.name
	if page_name_exists(prof, name) {
		base := name
		for n := 2; ; n += 1 {
			candidate := fmt.tprintf("%s (import %d)", base, n)
			if !page_name_exists(prof, candidate) { name = candidate; break }
		}
	}
	new_page := config.Page{id = strings.clone(id), name = strings.clone(name), app_match = strings.clone(b.app_match), keys = keys}
	config.ensure_page_keys(&new_page, app_key_count(app))
	pages := make([]config.Page, len(prof.pages) + 1)
	copy(pages, prof.pages)
	pages[len(prof.pages)] = new_page
	old_pages := prof.pages
	prof.pages = pages
	if !config.config_serialized_ok(app.cfg) {
		prof.pages = old_pages
		app_free_import_page(&new_page)
		delete(pages)
		app_toast_error(app, "Import would make the configuration too large to save")
		return false
	}
	app_clear_key_undo(app)
	app_stop_state_commands(app)
	app.page_idx = len(pages) - 1
	app_clear_selection(app)
	app_reset_key_steps(app)
	app.state_poll_at = 0
	app_mark_dirty(app)
	app_refresh(app, true)
	app_toast(app, fmt.tprintf("Imported %s", new_page.name))
	return true
}

@(private)
app_apply_profile_bundle :: proc(app: ^App, b: bundle.Profile_Bundle) -> bool {
	if len(app.cfg.profiles) >= 32 { app_toast_error(app, "Profile limit reached"); return false }
	name := b.name
	if profile_name_exists(app, name) {
		base := name
		for n := 2; ; n += 1 {
			candidate := fmt.tprintf("%s (import %d)", base, n)
			if !profile_name_exists(app, candidate) { name = candidate; break }
		}
	}
	id := fmt.tprintf("profile-import-%d", len(app.cfg.profiles) + 1)
	for n := 0; n < 32; n += 1 {
		exists := false
		for p in app.cfg.profiles { if p.id == id { exists = true; break } }
		if !exists { break }
		id = fmt.tprintf("profile-import-%d-%d", len(app.cfg.profiles) + 1, n + 2)
	}
	pages := make([dynamic]config.Page, 0, len(b.pages))
	for &pb, i in b.pages {
		pid := fmt.tprintf("page-import-%d", i + 1)
		keys := bundle.keys_in_order(pb)
		page := config.Page{id = strings.clone(pid), name = strings.clone(pb.name), app_match = strings.clone(pb.app_match), keys = keys}
		config.ensure_page_keys(&page, app_key_count(app))
		append(&pages, page)
	}
	new_prof := config.Profile{id = strings.clone(id), name = strings.clone(name), app_match = strings.clone(b.app_match), pages = pages[:]}
	profiles := make([]config.Profile, len(app.cfg.profiles) + 1)
	copy(profiles, app.cfg.profiles)
	profiles[len(app.cfg.profiles)] = new_prof
	old_profiles := app.cfg.profiles
	old_active := app.cfg.active_profile
	app.cfg.profiles = profiles
	app_set_owned_string(app, &app.cfg.active_profile, new_prof.id, true)
	if !config.config_serialized_ok(app.cfg) {
		app.cfg.profiles = old_profiles
		app.cfg.active_profile = strings.clone(old_active)
		for &page in new_prof.pages { app_free_import_page(&page) }
		if len(new_prof.pages) > 0 { delete(new_prof.pages) }
		if len(new_prof.id) > 0 { delete(new_prof.id) }
		if len(new_prof.name) > 0 { delete(new_prof.name) }
		if len(new_prof.app_match) > 0 { delete(new_prof.app_match) }
		delete(profiles)
		app_toast_error(app, "Import would make the configuration too large to save")
		return false
	}
	app.profile_idx = len(profiles) - 1
	app.page_idx = 0
	app_stop_state_commands(app)
	app.state_poll_at = 0
	app.scroll_sidebar = 0
	app.scroll_inspector = 0
	app.scroll_profiles = 0
	app_clear_key_undo(app)
	app_clear_selection(app)
	app_reset_key_steps(app)
	app_mark_dirty(app)
	app_refresh(app, true)
	app_toast(app, fmt.tprintf("Imported profile %s", new_prof.name))
	return true
}

app_apply_bundle_preview :: proc(app: ^App) -> bool {
	if !app.bundle_preview_valid || app.bundle_preview_data == nil { return false }
	data := app.bundle_preview_data
	kind := app.bundle_preview_kind
	old_allocator := context.allocator
	ok := false
	if kind == "page" {
		context.allocator = context.temp_allocator
		b, why, decoded := bundle.decode(data)
		context.allocator = old_allocator
		if !decoded { app_toast_error(app, fmt.tprintf("Import rejected: %s", why)); return false }
		ok = app_apply_page_bundle(app, b)
	} else if kind == "profile" {
		context.allocator = context.temp_allocator
		b, why, decoded := bundle.decode_profile(data)
		context.allocator = old_allocator
		if !decoded { app_toast_error(app, fmt.tprintf("Import rejected: %s", why)); return false }
		ok = app_apply_profile_bundle(app, b)
	}
	if ok {
		app_clear_bundle_preview(app)
		app.modal = .Settings
	}
	return ok
}


app_import_page :: proc(app: ^App) -> bool {
	return app_begin_import_bundle(app)
}

app_update :: proc(app: ^App) {
	app_poll_file_picker(app)
	if app.palette_click_pending {
		app.palette_click_pending = false
		app_drag_release(app)
	}
	app_apply_pending_scale(app)
	// Service the shared D-Bus connection on the UI thread. MPRIS lifecycle
	// and property signals are dispatched here; no external playerctl/gdbus
	// process is needed while the native layer is available.
	actions.pump_backends()
	if text_error := actions.text_take_error(); len(text_error) > 0 {
		app_toast_error(app, text_error)
		delete(text_error)
	}
	if actions.focus_events_poll() { app.app_poll_at = 0 }
	app_sync_focus(app)
	if app.device != nil && !device.device_connected(app.device) {
		app_device_note_disconnected(app)
		device.close_device(app.device)
		app.device = nil
		app.device_present = false
		app_release_ptt(app)
		app_release_plugin_keys(app)
		app_screen_wake(app)
		app.next_scan = app_now() + 1.0
		app_toast(app, "Stream Deck disconnected")
	}
	app_handle_device_events(app)
	app_run_pending(app)
	app_apply_plugin_settings(app)
	if app.plugins != nil { plugins.plugin_flush_outbox(app.plugins) }

	if app_now() >= app.mute_poll_at {
		app.mute_poll_at = app_now() + 2.0
		if app_has_mute_actions(app) {
			app_poll_mute(app)
		}
	}
	if app_now() >= app.state_poll_at {
		app.state_poll_at = app_now() + 2.5
		if app_has_state_actions(app) {
			app_poll_key_states(app)
		}
	}

	app_publish_builtins(app)
	app_run_key_hold_triggers(app)
	app_run_triggers(app)
	app_redraw_var_keys(app)

	app_preview_update(app)

	// A screensaver must follow whole-desktop idle, not just input inside
	// Starkad. Otherwise it activates while the user is typing in another app.
	global_idle, global_idle_ok := idle.seconds()
	if app.debug && app_now() >= app.screen_debug_at {
		app.screen_debug_at = app_now() + 5.0
		fmt.println("starkad: idle app=", app_now() - app.last_input, "global=", global_idle, "ok=", global_idle_ok, "saver=", app.screensaver, "min=", app.cfg.settings.screensaver_min)
	}
	if app.screensaver && global_idle_ok && global_idle < 1.0 {
		app_screen_wake(app)
	}

	// Idle screensaver on the hardware.
	if app.cfg.settings.screensaver_min > 0 {
		idle := app_now() - app.last_input
		if global_idle_ok {
			idle = min(idle, global_idle)
		}
		if !app.screensaver && idle > f64(app.cfg.settings.screensaver_min) * 60.0 {
			app_screen_activate(app)
		} else if app.screensaver {
			app_screen_update(app)
		}
	} else if app.screensaver {
		app_screen_wake(app)
	}



	// Revive plugins that exited; replay their live contexts.
	if app.plugins != nil && !app.diagnostic && app_now() >= app.plugin_check_at {
		app.plugin_check_at = app_now() + 3.0
		for p in app.plugins.plugins {
			if len(p.contexts) > 0 && !plugins.plugin_alive(p) {
				_ = plugins.plugin_revive(p)
			}
		}
	}
	if app.plugins != nil && plugins.plugin_take_dirty(app.plugins) && !app.screensaver {
		// Re-render only keys driven by plugins; static keys are unchanged.
		page := app_page(app)
		if page != nil {
			for &key in page.keys {
				if key.action.kind == "plugin" {
					app_render_key_device(app, key.index)
				} else {
					for &st in key.steps {
						if st.action.kind == "plugin" { app_render_key_device(app, key.index); break }
					}
				}
			}
		}
	}
	if app.pressed_key >= 0 && app_now() >= app.pressed_until {
		app.pressed_key = -1
		page := app_page(app)
		if page != nil {
			for key in page.keys {
				app_render_key_device(app, key.index)
			}
		}
	}
	app_poll_install_plugin(app)
	app_rotate_log(app)
	if app_now() >= app.plugin_log_check_at {
		app.plugin_log_check_at = app_now() + 30.0
		if app.plugins != nil { plugins.plugin_trim_logs(app.plugins) }
	}
	if app.config_dirty && app_now() >= app.save_at {
		app_save(app)
	}
	if !app.no_device && !app.device_present && app_now() >= app.next_scan {
		app.next_scan = app_now() + 3.0
		app_try_device(app)
		if app.device_present {
			_ = device.set_brightness(app.device, app.cfg.brightness)
			app_sync_plugins(app)
			app_render_all_device(app)
			app_toast(app, "Stream Deck connected")
		}
	}
}

app_commit_field :: proc(app: ^App) {
	if app.focus == .None {
		return
	}
	value := strings.clone(string(app.text_buf[:]))
	defer delete(value)
	was_search := app.focus == .Search || app.focus == .Input_Test
	key := app_selected_key(app)
	key_owned := key != nil && config.key_is_owned(key)
	// Field values are cloned below. Keep an owned key owned so clearing it
	// still releases the rest of its allocations, and release the previous
	// value when this key is a clone.
	page := app_page(app)
	target := key != nil ? &key.action : nil
	if app.focus == .Command || app.focus == .Hotkey || app.focus == .Target || app.focus == .Text || app.focus == .Plugin_Settings {
		target = app.edit_action_owner != nil ? app.edit_action_owner : app_edit_action_ptr(app, key)
	}
	step_target := app_key_step_ptr(app, key)
	switch app.focus {
	case .Label:
		if key != nil { app_set_owned_string(app, &key.label, value, key_owned) }
	case .Step_Label:
		if step_target != nil { app_set_owned_string(app, &step_target.label, value, key_owned) }
	case .Step_Icon:
		if step_target != nil { app_set_owned_string(app, &step_target.icon, value, key_owned) }
	case .Step_Bg:
		if step_target != nil { app_set_owned_string(app, &step_target.bg, value, key_owned) }
	case .Trigger_Name:
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			app_set_owned_string(app, &app.cfg.triggers[app.selected_trigger].name, value, true)
		}
	case .Trigger_Key:
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			if n, ok := strconv.parse_int(value); ok {
				old := app.cfg.triggers[app.selected_trigger].key_index
				app.cfg.triggers[app.selected_trigger].key_index = clamp(n - 1, 0, 31)
				if old != app.cfg.triggers[app.selected_trigger].key_index {
					app.trigger_hold_fired[app.selected_trigger] = false
					app.trigger_cooldown_until[app.selected_trigger] = 0
					app.trigger_next[app.selected_trigger] = 0
				}
			}
		}
	case .Trigger_Repeat:
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			if v, ok := strconv.parse_int(strings.trim_space(value)); ok {
				old := app.cfg.triggers[app.selected_trigger].repeat_ms
				app.cfg.triggers[app.selected_trigger].repeat_ms = v <= 0 ? 0 : clamp(v, 100, 60000)
				if old != app.cfg.triggers[app.selected_trigger].repeat_ms {
					app.trigger_hold_fired[app.selected_trigger] = false
					app.trigger_cooldown_until[app.selected_trigger] = 0
					app.trigger_next[app.selected_trigger] = 0
				}
			}
		}
	case .Trigger_Interval:
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			if v, ok := strconv.parse_int(strings.trim_space(value)); ok {
				t := &app.cfg.triggers[app.selected_trigger]
				if t.event == "key_hold" {
					old := t.interval_ms
					t.interval_ms = clamp(v, 250, 10000)
					if old != t.interval_ms {
						app.trigger_hold_fired[app.selected_trigger] = false
						app.trigger_cooldown_until[app.selected_trigger] = 0
						app.trigger_next[app.selected_trigger] = 0
					}
				} else {
					t.interval_ms = clamp(v, 1, 86400) * 1000
					app.trigger_next[app.selected_trigger] = app_now() + f64(t.interval_ms) / 1000.0
				}
			}
		}
	case .Trigger_Variable:
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			trimmed := strings.trim_space(value)
			if len(trimmed) > 0 && !vars.valid_name(trimmed) {
				app_toast(app, "Variable names may use letters, digits, _ or -")
			} else {
				app_set_owned_string(app, &app.cfg.triggers[app.selected_trigger].variable, trimmed, true)
			}
			app_reset_trigger_runtime(app)
		}
	case .Trigger_Value:
		if app.selected_trigger >= 0 && app.selected_trigger < len(app.cfg.triggers) {
			app_set_owned_string(app, &app.cfg.triggers[app.selected_trigger].value, value, true)
		}
	case .Bundle_Path:
		app.bundle_path = strings.clone(value)
	case .Command:
		if target != nil { app_set_owned_string(app, &target.command, value, app_action_is_owned(app, target)) }
	case .Hotkey:
		if target != nil { app_set_owned_string(app, &target.hotkey, value, app_action_is_owned(app, target)) }
	case .Target:
		if target != nil { app_set_owned_string(app, &target.target, value, app_action_is_owned(app, target)) }
	case .Text:
		if target != nil { app_set_owned_string(app, &target.text, value, app_action_is_owned(app, target)) }
	case .Page_Name:
		if page != nil { app_set_owned_string(app, &page.name, value, true) }
	case .Key_Image:
		if key != nil { _ = app_set_key_image(app, key, value) }
	case .Profile_Name:
		prof := app_profile(app)
		if prof != nil { app_set_owned_string(app, &prof.name, value, true) }
	case .App_Match:
		prof := app_profile(app)
		if prof != nil {
			app_set_owned_string(app, &prof.app_match, value, true)
			prof.app_match_legacy = false
			prof.app_match_migrated = true
		}
	case .State_Command:
		if key != nil {
			app_set_owned_string(app, &key.state_command, value, key_owned)
			app_stop_state_commands(app)
			app.state_poll_at = 0
		}
	case .State_Var:
		if key != nil { app_set_owned_string(app, &key.state_var, value, key_owned) }
	case .State_Value:
		if key != nil { app_set_owned_string(app, &key.state_value, value, key_owned) }
	case .Icon_On:
		if key != nil { app_set_owned_string(app, &key.icon_on, value, key_owned) }
	case .Label_On:
		if key != nil { app_set_owned_string(app, &key.label_on, value, key_owned) }
	case .Bg_On:
		if key != nil { app_set_owned_string(app, &key.bg_on, value, key_owned) }
	case .Fg_On:
		if key != nil { app_set_owned_string(app, &key.fg_on, value, key_owned) }
	case .Plugin_Settings:
		if target != nil {
			if len(target.settings_json) > 0 && target._settings_json_owned { app_defer_string(app, target.settings_json) }
			target.settings_json = strings.clone(value)
			target._settings_json_owned = true
			if target.kind == "plugin" {
				ctx := app_edit_action_context(app, key, target)
				plugins.plugin_push_settings(app.plugins, target.plugin_id, target.plugin_action, ctx, target.settings_json)
			}
		}
	case .Screen_Source:
		app_set_owned_string(app, &app.cfg.settings.screensaver_source, value, true)
		app_screen_validate_source(app)
	case .Plugin_URL:
		if len(app.install_url) > 0 { delete(app.install_url) }
		app.install_url = strings.clone(value)
		if len(app.install_confirm_url) > 0 { delete(app.install_confirm_url); app.install_confirm_url = "" }
	case .Plugin_Dir:
		if value == app.plugin_dir {
			break
		}
		app_set_owned_string(app, &app.cfg.settings.plugin_dir, value, true)
		if len(value) == 0 {
			app.plugin_dir = strings.clone(fmt.tprintf("%s/plugins", app.root))
		} else {
			app.plugin_dir = strings.clone(value)
		}
		app_reload_plugins(app)
	case .Search:
		delete(app.search_buf)
		app.search_buf = make([dynamic]u8, len(app.text_buf))
		copy(app.search_buf[:], app.text_buf[:])
	case .Input_Test, .New_Page, .None:
	}
	app.focus = .None
	sdl2.StopTextInput()
	if !was_search {
		app_mark_dirty(app)
	}
}

app_remove_plugin :: proc(app: ^App, idx: int) -> (bool, string) {
	if app.plugins == nil || idx < 0 || idx >= len(app.plugins.plugins) {
		return false, "Plugin not found"
	}
	p := app.plugins.plugins[idx]
	dir := strings.trim_suffix(p.dir, "/")
	base := strings.trim_suffix(app.plugin_dir, "/")
	base_sep := fmt.tprintf("%s/", base)
	if len(dir) == 0 || len(base) == 0 || !strings.has_prefix(dir, base_sep) {
		return false, "Refusing to remove a directory outside the plugin folder"
	}
	rel := strings.trim_suffix(dir[len(base_sep):], "/")
	if !safe_plugin_component(rel) {
		return false, "Refusing to remove an unsafe plugin path"
	}
	root_info, root_err := os.lstat(base, context.temp_allocator)
	if root_err != nil || root_info.type == .Symlink {
		return false, "Refusing to remove through a symlinked plugin root"
	}
	name := strings.clone(p.manifest.name)
	plugin_id := strings.clone(p.manifest.id)
	defer { delete(name); delete(plugin_id) }
	plugins.plugin_stop_all(app.plugins)
	info, stat_err := os.lstat(dir, context.temp_allocator)
	if stat_err != nil {
		app_reload_plugins(app)
		return false, fmt.tprintf("Could not inspect %s", name)
	}
	if info.type == .Symlink {
		if err := os.remove(dir); err != nil {
			app_reload_plugins(app)
			return false, fmt.tprintf("Could not remove %s", name)
		}
	} else if err := os.remove_all(dir); err != nil {
		app_reload_plugins(app)
		return false, fmt.tprintf("Could not remove %s", name)
	}
	// Applied keys keep their plugin action IDs and settings: uninstalling a
	// plugin must not silently rewrite the user's layout. The action will report
	// unavailable until the plugin is reinstalled.
	app_refresh(app, true)
	app_mark_dirty(app)
	app_reload_plugins(app)
	return true, fmt.tprintf("Removed %s", name)
}
