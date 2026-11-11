package main

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"
import "starkad:config"
import "vendor:sdl2"

File_Picker_Mode :: enum {
	File,
	Directory,
	Bundle,
	Video,
}

File_Picker_Target :: enum {
	None,
	Screen_Source,
	Key_Image,
	Bundle,
}

// Native pickers are asynchronous. The picker process owns a GTK/KDE event
// loop; blocking the Starkad event loop while it runs makes the editor look
// frozen even though the dialog is alive. The UI starts the process, polls its
// stdout without blocking, and applies the result when the process exits.
File_Picker_State :: struct {
	process:     os.Process,
	stdout:      ^os.File,
	target:      File_Picker_Target,
	key_index:   int,
	profile_idx: int,
	page_idx:    int,
	out:         [dynamic]u8,
	started_at:  f64,
	running:     bool,
}

// Native pickers on Linux are best-effort: zenity is the GNOME/GTK default,
// kdialog covers KDE and many other desktops. If neither is installed the
// editable path field remains the fallback, and callers surface a clear toast.
app_file_picker_available :: proc() -> bool {
	return tool_exists("zenity") || tool_exists("kdialog")
}

@(private)
file_picker_command :: proc(start: string, mode: File_Picker_Mode, title: string) -> ([dynamic]string, bool) {
	command: [dynamic]string
	if tool_exists("zenity") {
		append(&command, "zenity", "--file-selection", "--modal", fmt.tprintf("--title=%s", title))
		if mode == .Directory {
			append(&command, "--directory")
		} else if mode == .Bundle {
			append(&command, "--file-filter=Starkad bundles | *.json *.starkad")
		} else if mode == .Video {
			append(&command, "--file-filter=Videos | *.mp4 *.webm *.mkv *.mov *.m4v")
		} else {
			append(&command, "--file-filter=Images | *.png *.jpg *.jpeg *.webp *.gif *.bmp")
		}
		if len(start) > 0 {
			append(&command, fmt.tprintf("--filename=%s", strings.trim_space(start)))
		}
	} else if tool_exists("kdialog") {
		if mode == .Directory {
			cwd := len(strings.trim_space(start)) > 0 ? strings.trim_space(start) : "."
			append(&command, "kdialog", "--getexistingdirectory", cwd, "--title", title)
		} else {
			filter := mode == .Bundle ? "Starkad bundles (*.json *.starkad)" : (mode == .Video ? "Videos (*.mp4 *.webm *.mkv *.mov *.m4v)" : "Images (*.png *.jpg *.jpeg *.webp *.gif *.bmp)")
			append(&command, "kdialog", "--getopenfilename", len(strings.trim_space(start)) > 0 ? strings.trim_space(start) : ".", filter, "--title", title)
		}
	} else {
		delete(command)
		return nil, false
	}
	return command, true
}

// Synchronous helper retained for the self-test's fake-zenity probe. UI callers
// must use app_start_file_picker so the editor keeps processing events.
app_pick_file :: proc(start: string, mode: File_Picker_Mode, title: string) -> (string, bool) {
	command, ok := file_picker_command(start, mode, title)
	if !ok { return "", false }
	defer delete(command)
	r, w, pipe_err := os.pipe()
	if pipe_err != nil { return "", false }
	process, start_err := os.process_start(os.Process_Desc{command = command[:], stdout = w})
	_ = os.close(w)
	if start_err != nil {
		_ = os.close(r)
		return "", false
	}
	out: [dynamic]u8
	defer delete(out)
	buf: [4096]u8
	for {
		n, _ := os.read(r, buf[:])
		if n <= 0 { break }
		append(&out, ..buf[:n])
		if len(out) > 16 * 1024 { break }
	}
	_ = os.close(r)
	state, _ := os.process_wait(process)
	if state.exit_code != 0 || len(out) == 0 { return "", false }
	path := strings.trim_space(string(out[:]))
	if len(path) == 0 { return "", false }
	return strings.clone(path), true
}

app_start_file_picker :: proc(app: ^App, target: File_Picker_Target, mode: File_Picker_Mode, title, start: string) {
	if !app_file_picker_available() {
		app_toast(app, "Install zenity or kdialog, or type a path")
		return
	}
	if app.file_picker.running {
		app_toast(app, "A file picker is already open")
		return
	}
	command, ok := file_picker_command(start, mode, title)
	if !ok { app_toast(app, "Could not start the file picker"); return }
	defer delete(command)
	r, w, pipe_err := os.pipe()
	if pipe_err != nil { app_toast(app, "Could not start the file picker"); return }
	process, start_err := os.process_start(os.Process_Desc{command = command[:], stdout = w})
	_ = os.close(w)
	if start_err != nil {
		_ = os.close(r)
		app_toast(app, "Could not start the file picker")
		return
	}
	fd := posix.FD(os.fd(r))
	flags := posix.fcntl(fd, .GETFL)
	_ = posix.fcntl(fd, .SETFL, flags | i32(posix.O_NONBLOCK))
	app.file_picker = File_Picker_State{
		process = process,
		stdout = r,
		target = target,
		key_index = app.selected_key,
		profile_idx = app.profile_idx,
		page_idx = app.page_idx,
		started_at = app_now(),
		running = true,
	}
}

app_cancel_file_picker :: proc(app: ^App) {
	if !app.file_picker.running { return }
	_ = os.process_kill(app.file_picker.process)
	_, _ = os.process_wait(app.file_picker.process)
	if app.file_picker.stdout != nil { _ = os.close(app.file_picker.stdout) }
	delete(app.file_picker.out)
	app.file_picker = {}
}

@(private)
app_apply_file_picker_path :: proc(app: ^App, path: string) {
	if len(path) == 0 { return }
	switch app.file_picker.target {
	case .Screen_Source:
		app.cfg.settings.screensaver_source = strings.clone(path)
		app_screen_validate_source(app)
		app.config_dirty = true
		app.save_at = app_now() + 0.4
	case .Bundle:
		app.bundle_path = strings.clone(path)
	case .Key_Image:
		if app.file_picker.profile_idx >= 0 && app.file_picker.profile_idx < len(app.cfg.profiles) {
			prof := &app.cfg.profiles[app.file_picker.profile_idx]
			if app.file_picker.page_idx >= 0 && app.file_picker.page_idx < len(prof.pages) {
				key := config.find_key(&prof.pages[app.file_picker.page_idx], app.file_picker.key_index)
				if key != nil {
					app_forget_image(app, key.image)
					app_forget_image(app, path)
					if len(key.image) > 0 { delete(key.image) }
					key.image = strings.clone(path)
					app_mark_dirty(app)
					if _, _, _, ok := app_get_image(app, path); ok {
						app_toast(app, "Key image updated")
					} else {
						app_toast(app, "Image could not be loaded; use a PNG or JPG")
					}
				}
			}
		}
	case .None:
	}
}

app_poll_file_picker :: proc(app: ^App) {
	if !app.file_picker.running { return }
	if app_now() - app.file_picker.started_at > 300.0 {
		app_cancel_file_picker(app)
		app_toast(app, "File picker closed")
		return
	}
	fd := posix.FD(os.fd(app.file_picker.stdout))
	pfd := posix.pollfd{fd = fd, events = {.IN}}
	ready := posix.poll(&pfd, 1, 0)
	if ready > 0 && .IN in pfd.revents {
		buf: [4096]u8
		for {
			n, _ := os.read(app.file_picker.stdout, buf[:])
			if n <= 0 { break }
			append(&app.file_picker.out, ..buf[:n])
			if len(app.file_picker.out) > 16 * 1024 {
				app_cancel_file_picker(app)
				app_toast(app, "File picker returned too much data")
				return
			}
		}
	}
	state, werr := os.process_wait(app.file_picker.process, 0)
	if werr != nil && werr != .Timeout {
		app_cancel_file_picker(app)
		return
	}
	if werr == nil && state.exited {
		// Drain anything left after the process exited.
		buf: [4096]u8
		for {
			n, _ := os.read(app.file_picker.stdout, buf[:])
			if n <= 0 { break }
			append(&app.file_picker.out, ..buf[:n])
			if len(app.file_picker.out) > 16 * 1024 { break }
		}
		ok := state.exit_code == 0 && len(app.file_picker.out) > 0
		path := ok ? strings.trim_space(string(app.file_picker.out[:])) : ""
		if len(path) > 0 { app_apply_file_picker_path(app, path) }
		if app.file_picker.stdout != nil { _ = os.close(app.file_picker.stdout) }
		delete(app.file_picker.out)
		app.file_picker = {}
		sdl2.RaiseWindow(app.window)
	}
}

app_browse_screensaver_source :: proc(app: ^App) {
	mode := app.cfg.settings.screensaver_mode
	directory := mode == "slideshow"
	title := directory ? "Choose screensaver folder" : (mode == "video" ? "Choose screensaver video" : "Choose screensaver image")
	picker: File_Picker_Mode = .File
	if directory { picker = .Directory } else if mode == "video" { picker = .Video }
	app_start_file_picker(app, .Screen_Source, picker, title, app.cfg.settings.screensaver_source)
}
