package main

import "core:fmt"
import "core:os"
import "core:time"
import saver "starkad:screensaver"

failures := 0

check :: proc(ok: bool, label: string) {
	if !ok {
		fmt.eprintln("FAIL:", label)
		failures += 1
	}
}

main :: proc() {
	old_path := os.get_env_alloc("PATH", context.temp_allocator)
	if len(old_path) > 0 {
		_ = os.set_env("PATH", "/nonexistent")
		check(!saver.video_available(), "video availability checks PATH")
		_ = os.set_env("PATH", old_path)
	}
	if !saver.video_available() {
		fmt.println("video test: skipped (ffmpeg not installed)")
		return
	}

	root := os.get_env_alloc("TMPDIR", context.temp_allocator)
	if len(root) == 0 { root = "/tmp" }
	path := fmt.tprintf("%s/starkad-video-test-%d.mp4", root, os.get_pid())
	defer os.remove(path)
	process, err := os.process_start(os.Process_Desc{command = []string{
		"ffmpeg", "-y", "-nostdin", "-v", "error",
		"-f", "lavfi", "-i", "testsrc=size=64x48:rate=10",
		"-t", "1", "-pix_fmt", "yuv420p", path,
	}})
	check(err == nil, "test video starts")
	if err != nil { os.exit(1) }
	state, _ := os.process_wait(process)
	check(state.exit_code == 0 && os.exists(path), "test video encodes")
	if state.exit_code != 0 || !os.exists(path) {
		os.exit(1)
	}

	video: saver.Video
	if !saver.video_open(&video, path, 360, 216, .Cover, 0.0) {
		fmt.eprintln("FAIL: video opens:", saver.video_error(&video))
		failures += 1
		os.exit(1)
	}
	got := false
	for i in 0 ..< 100 {
		frame, status := saver.video_pump(&video, f64(i) * 0.1)
		if status == .Frame {
			check(len(frame) == 360 * 216 * 4, "video frame size")
			nonzero := false
			for px in frame {
				if px != 0 { nonzero = true; break }
			}
			check(nonzero, "video frame has pixels")
			got = true
			break
		}
		if status == .Failed {
			fmt.eprintln("FAIL: video pump:", saver.video_error(&video))
			failures += 1
			break
		}
		time.sleep(30 * time.Millisecond)
	}
	check(got, "video produces a frame")
	saver.video_close(&video)
	check(!video.running, "video closes")

	if failures > 0 {
		fmt.eprintln(failures, "video test(s) failed")
		os.exit(1)
	}
	fmt.println("video test: all checks passed")
}
