package main

import "core:fmt"
import "core:os"
import "starkad:actions"
import "starkad:pulse"

pass: int
fail: int

check :: proc(cond: bool, name: string) {
	if cond {
		fmt.println("  PASS", name)
		pass += 1
	} else {
		fmt.println("  FAIL", name)
		fail += 1
	}
}

near :: proc(a, b: u32) -> bool {
	// Some servers quantize volume to their hardware step size. Allow a small
	// tolerance while still proving that the requested level took effect.
	if a > b { return a - b <= 1024 }
	return b - a <= 1024
}

main :: proc() {
	fmt.println("== libpulse audio probe")
	if !pulse.available() {
		fmt.println("SKIP: libpulse.so.0 not available", pulse.load_error_string())
		return
	}
	if !pulse.probe() {
		fmt.println("SKIP: no PulseAudio/PipeWire-pulse server available")
		return
	}
	opt_in := os.get_env_alloc("STARKAD_AUDIO_TEST", context.allocator)
	defer delete(opt_in)
	if opt_in != "1" {
		fmt.println("SKIP: live audio test mutates the real session; set STARKAD_AUDIO_TEST=1 to run")
		return
	}

	check(pulse.connected(), "connected to PulseAudio/PipeWire-pulse")

	caps := actions.detect_capabilities()
	fmt.println("detected audio backend:", caps.volume)
	check(caps.volume == "libpulse", "libpulse is the preferred audio backend")

	sink := pulse.default_sink_name()
	defer delete(sink)
	source := pulse.default_source_name()
	defer delete(source)
	fmt.println("default sink:", len(sink) > 0 ? sink : "<none>")
	fmt.println("default source:", len(source) > 0 ? source : "<none>")
	check(len(sink) > 0, "default sink resolved")

	// Mute toggle through the public action API, then restore the prior state.
	original_mute, mute_ok := pulse.mute_state("speaker")
	check(mute_ok, "get speaker mute state")
	if mute_ok {
		check(actions.run_mute("speaker"), "toggle speaker mute")
		after, after_ok := pulse.mute_state("speaker")
		check(after_ok && after != original_mute, "speaker mute state changed")
		check(actions.run_mute("speaker"), "restore speaker mute")
		final, final_ok := pulse.mute_state("speaker")
		check(final_ok && final == original_mute, "speaker mute state restored")
	}

	// Volume get/set and the action up/down path, always restoring the original.
	original_volume, volume_ok := pulse.get_volume("speaker")
	check(volume_ok, "get speaker volume")
	if volume_ok {
		target := original_volume > pulse.VOLUME_STEP ? original_volume - pulse.VOLUME_STEP : original_volume + pulse.VOLUME_STEP
		check(pulse.set_volume("speaker", target), "set speaker volume")
		got, got_ok := pulse.get_volume("speaker")
		check(got_ok && near(got, target), "speaker volume readback")
		check(pulse.set_volume("speaker", original_volume), "restore speaker volume")

		check(actions.run_volume("down"), "actions.run_volume down")
		check(actions.run_volume("up"), "actions.run_volume up")
		check(pulse.set_volume("speaker", original_volume), "restore volume after actions")
		restored, restored_ok := pulse.get_volume("speaker")
		check(restored_ok && near(restored, original_volume), "speaker volume restored")
	}

	if len(source) > 0 {
		original_mic, mic_ok := pulse.mute_state("mic")
		check(mic_ok, "get microphone mute state")
		if mic_ok {
			check(actions.run_mute("mic"), "toggle microphone mute")
			after, after_ok := pulse.mute_state("mic")
			check(after_ok && after != original_mic, "microphone mute state changed")
			check(actions.run_mute("mic"), "restore microphone mute")
			final, final_ok := pulse.mute_state("mic")
			check(final_ok && final == original_mic, "microphone mute state restored")

			check(actions.run_mute_set("mic", true), "pre-mute for push-to-talk")
			check(actions.run_ptt("mic", true), "push-to-talk press unmutes")
			talking, talking_ok := pulse.mute_state("mic")
			check(talking_ok && !talking, "microphone live while held")
			check(actions.run_ptt("mic", false), "push-to-talk release mutes")
			muted_again, muted_ok := pulse.mute_state("mic")
			check(muted_ok && muted_again, "microphone muted after release")
			device := actions.ptt_device("mic")
			check(len(device) > 0, "push-to-talk resolves a concrete device")
			if len(device) > 0 {
				check(actions.run_ptt_device("mic", device, true), "pinned-device push-to-talk press")
				pinned_live, pinned_ok := pulse.mute_state("mic")
				check(pinned_ok && !pinned_live, "pinned-device press unmutes")
				check(actions.run_ptt_device("mic", device, false), "pinned-device push-to-talk release")
				pinned_muted, pinned_muted_ok := pulse.mute_state("mic")
				check(pinned_muted_ok && pinned_muted, "pinned-device release mutes")
			}
			delete(device)
			check(actions.run_mute_set("mic", original_mic), "restore push-to-talk mic state")
		}
	} else {
		fmt.println("SKIP: no default source for microphone mute test")
	}

	fmt.println("audio probe:", pass, "passed,", fail, "failed")
	if fail > 0 {
		os.exit(1)
	}
}
