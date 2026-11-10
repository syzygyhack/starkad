package screensaver

import "core:fmt"
import "core:os"
import "core:strings"
import "core:sys/posix"

// A bounded ffmpeg -> raw RGBA stream for the optional video screensaver.
// ffmpeg does the scaling/cropping/padding, so the rest of the app keeps the
// same deck-sized frame -> key-slice path used by images and GIFs.
VIDEO_FPS :: 8
VIDEO_STALL_SECONDS :: 5.0
VIDEO_MAX_ERR :: 512

Video_Status :: enum {
	Idle,
	Frame,
	Failed,
}

Video :: struct {
	process:      os.Process,
	stdout:       ^os.File,
	pgid:         bool,
	frame:        []u8,
	filled:       int,
	width:        int,
	height:       int,
	started_at:   f64,
	last_frame_at: f64,
	running:      bool,
	failed:       bool,
	error:        string,
}

@(private)
video_set_error :: proc(v: ^Video, message: string) {
	if len(v.error) > 0 { delete(v.error) }
	v.error = strings.clone(message)
	v.failed = true
}

video_available :: proc() -> bool {
	path := os.get_env_alloc("PATH", context.allocator)
	defer delete(path)
	for dir in strings.split(path, ":") {
		if len(dir) == 0 { continue }
		if os.exists(fmt.tprintf("%s/ffmpeg", dir)) { return true }
	}
	return false
}

video_error :: proc(v: ^Video) -> string {
	return len(v.error) > 0 ? v.error : "Video decoder failed"
}

@(private)
video_fit_filter :: proc(fit: Fit, w, h: int) -> string {
	switch fit {
	case .Contain:
		return fmt.tprintf("fps=%d,scale=%d:%d:force_original_aspect_ratio=decrease,pad=%d:%d:(ow-iw)/2:(oh-ih)/2:black", VIDEO_FPS, w, h, w, h)
	case .Stretch:
		return fmt.tprintf("fps=%d,scale=%d:%d", VIDEO_FPS, w, h)
	case .Cover:
		return fmt.tprintf("fps=%d,scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d", VIDEO_FPS, w, h, w, h)
	}
	return fmt.tprintf("fps=%d,scale=%d:%d:force_original_aspect_ratio=increase,crop=%d:%d", VIDEO_FPS, w, h, w, h)
}

video_open :: proc(v: ^Video, path: string, w, h: int, fit: Fit, now: f64) -> bool {
	video_close(v)
	if v == nil || w <= 0 || h <= 0 || len(strings.trim_space(path)) == 0 { return false }
	if !video_available() {
		video_set_error(v, "ffmpeg is not installed")
		return false
	}
	frame_bytes := w * h * 4
	if frame_bytes <= 0 || frame_bytes > MAX_DECODED_BYTES { return false }

	r, out_w, pipe_err := os.pipe()
	if pipe_err != nil { return false }
	command := []string{"ffmpeg", "-nostdin", "-v", "error",
		"-protocol_whitelist", "file,pipe",
		"-stream_loop", "-1", "-re", "-i", strings.trim_space(path),
		"-an", "-sn", "-dn",
		"-vf", video_fit_filter(fit, w, h),
		"-f", "rawvideo", "-pix_fmt", "rgba", "pipe:1"}
	grouped := false
	if os.exists("/usr/bin/setsid") {
		wrapped := make([]string, len(command) + 2)
		wrapped[0] = "/usr/bin/setsid"
		wrapped[1] = "--"
		copy(wrapped[2:], command[:])
		command = wrapped
		grouped = true
	}
	devnull, devnull_err := os.open("/dev/null", {.Write})
	process, start_err := os.process_start(os.Process_Desc{
		command = command,
		stdout = out_w,
		stderr = devnull,
	})
	if devnull != nil { _ = os.close(devnull) }
	_ = os.close(out_w)
	if start_err != nil {
		_ = os.close(r)
		if grouped { delete(command) }
		return false
	}
	if grouped { delete(command) }
	fd := posix.FD(os.fd(r))
	flags := posix.fcntl(fd, .GETFL)
	_ = posix.fcntl(fd, .SETFL, flags | i32(posix.O_NONBLOCK))
	v.process = process
	v.stdout = r
	v.pgid = grouped
	v.width = w
	v.height = h
	v.frame = make([]u8, frame_bytes)
	v.filled = 0
	v.started_at = now
	v.last_frame_at = now
	v.running = true
	v.failed = false
	if len(v.error) > 0 { delete(v.error); v.error = "" }
	if devnull_err != nil { /* /dev/null is optional; stderr may be inherited */ }
	return true
}

// video_pump reads available raw RGBA bytes without blocking the UI thread.
// A completed frame is returned in video.frame; the caller must copy it before
// the next pump. Only one frame is exposed at a time, so latency cannot grow.
video_pump :: proc(v: ^Video, now: f64) -> ([]u8, Video_Status) {
	if v == nil || !v.running { return nil, .Idle }
	if now - v.last_frame_at > VIDEO_STALL_SECONDS {
		video_set_error(v, "Video stalled")
		return nil, .Failed
	}
	pfd := posix.pollfd{fd = posix.FD(os.fd(v.stdout)), events = {.IN}}
	ready := posix.poll(&pfd, 1, 0)
	if ready < 0 { video_set_error(v, "Video pipe failed"); return nil, .Failed }
	if ready == 0 {
		if now - v.last_frame_at > VIDEO_STALL_SECONDS {
			video_set_error(v, "Video stalled")
			return nil, .Failed
		}
		return nil, .Idle
	}
	if .HUP in pfd.revents || .ERR in pfd.revents || .NVAL in pfd.revents {
		if !(.IN in pfd.revents) {
			video_set_error(v, "Video stream ended")
			return nil, .Failed
		}
	}
	for v.filled < len(v.frame) {
		n, err := os.read(v.stdout, v.frame[v.filled:])
		if n > 0 {
			v.filled += n
			if v.filled >= len(v.frame) { break }
			continue
		}
		if err == nil {
			video_set_error(v, "Video stream ended")
			return nil, .Failed
		}
		break
	}
	if v.filled >= len(v.frame) {
		v.filled = 0
		v.last_frame_at = now
		return v.frame, .Frame
	}
	return nil, .Idle
}

video_close :: proc(v: ^Video) {
	if v == nil { return }
	if v.pgid && v.process.pid != 0 {
		_ = posix.kill(-posix.pid_t(v.process.pid), .SIGKILL)
	}
	if v.process.pid != 0 {
		_ = os.process_kill(v.process)
		_, _ = os.process_wait(v.process)
	}
	if v.stdout != nil {
		_ = os.close(v.stdout)
		v.stdout = nil
	}
	if v.frame != nil {
		delete(v.frame)
		v.frame = nil
	}
	v.process = {}
	v.pgid = false
	v.filled = 0
	v.running = false
	if len(v.error) > 0 { delete(v.error); v.error = "" }
}
