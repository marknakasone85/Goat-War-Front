extends Node
## Dev test for the Sfx autoload (you can't listen in a test, so it measures instead):
##   godot --headless --path . res://scenes/dev/sfx_test.tscn -- --sfx-out=/some/folder
## - start-up: main-thread cost of Sfx._ready, wall time until every sound is built, CPU time of the build,
##   and the time to build everything again on one thread
## - every sound and variant: length, peak, RMS, DC offset; fails on clipping (> 0.99), DC, NaN or silence
## - every loop (engines, warning tones): the jump at the seam compared with the jumps inside the loop
## - the 16-bit WAVs really hold the sound; writes them as .wav files to --sfx-out (default user://sfx_test)
## - 60 play3d calls in one frame, far sounds arriving late, unknown names, held 2D sounds, every engine with an
##   rpm/load sweep, while an AudioEffectCapture on Master measures what actually comes out.
## Prints "SFX TEST PASSED" or the list of problems, then quits.

const S := preload("res://scripts/audio/synth.gd")
const SAVE_ALL := true

var out_dir := "user://sfx_test"
var problems: Array[String] = []
var cam: Camera3D
var cap: AudioEffectCapture
var cap_peak := 0.0
var cap_sum := 0.0
var cap_n := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--sfx-out="):
			out_dir = a.substr(10)
	DirAccess.make_dir_recursive_absolute(out_dir)
	cam = Camera3D.new()
	var world := Node3D.new()
	add_child(world)
	world.add_child(cam)
	cam.current = true
	cap = AudioEffectCapture.new()
	cap.buffer_length = 1.0
	AudioServer.add_bus_effect(0, cap)
	_run.call_deferred()


func _run() -> void:
	print("--- Sfx test (Godot %s, %d CPU threads)" % [Engine.get_version_info()["string"], OS.get_processor_count()])
	# 1. start-up
	var waited := 0
	while not Sfx.is_ready() and waited < 600:
		await get_tree().process_frame
		waited += 1
	if not Sfx.is_ready():
		problems.append("background build not finished after 600 frames")
	print("start-up: Sfx._ready %.1f ms on the main thread; every sound built %.0f ms after start (background, %.0f CPU-ms in all threads)"
		% [Sfx.startup_usec / 1000.0, Sfx.prewarm_usec / 1000.0, Sfx.synth_usec / 1000.0])
	if Sfx.startup_usec > 50000:
		problems.append("Sfx._ready took %.0f ms" % (Sfx.startup_usec / 1000.0))
	if Sfx.prewarm_usec > 1500000:
		problems.append("building every sound took %.0f ms" % (Sfx.prewarm_usec / 1000.0))
	_analyse()
	await _play_tests()
	print("stats: ", Sfx.stats)
	Sfx.stop_all()          # sounds still playing when Godot quits are reported as leaked objects
	await _wait(0.1)
	if problems.is_empty():
		print("SFX TEST PASSED")
	else:
		print("SFX TEST FAILED:")
		for p in problems:
			print("  - ", p)
	get_tree().quit(0 if problems.is_empty() else 1)


# ------------------------------------------------------------------ analysis

func _analyse() -> void:
	var t0 := Time.get_ticks_usec()
	var total_samples := 0
	print("%-16s %4s %6s %6s %7s %7s %9s  %s" % ["name", "var", "rate", "len s", "peak", "rms dB", "dc", "notes"])
	for sound: String in Sfx.names():
		var d: Array = Sfx.SOUNDS[sound]
		var rate: int = d[Sfx.RATE]
		var loop: bool = Sfx.HOLD.has(sound)
		for v in int(d[Sfx.VARS]):
			var b := Sfx.raw(sound, v)
			total_samples += b.size()
			var w := S.to_wav(b, rate, loop)
			_check(sound, v, b, rate, loop, w)
			if SAVE_ALL or v == 0:
				w.save_to_wav(out_dir.path_join("%s_%d.wav" % [sound, v]))
	for kind: String in Sfx.engine_kinds():
		var layers := Sfx.raw_engine(kind)
		var spec: Array = Sfx.ENGINES.KINDS[kind]["layers"]
		for i in layers.size():
			var b: PackedFloat32Array = layers[i]
			total_samples += b.size()
			var w := S.to_wav(b, Sfx.ENGINES.RATE, true)
			var label := "%s/%s" % [kind, spec[i][0]]
			_check(label, 0, b, Sfx.ENGINES.RATE, true, w)
			# three times round the loop, to listen for the seam
			var three := b.duplicate()
			three.append_array(b)
			three.append_array(b)
			S.to_wav(three, Sfx.ENGINES.RATE).save_to_wav(out_dir.path_join("engine_%s_%s_x3.wav" % [kind, spec[i][0]]))
	var dt := Time.get_ticks_usec() - t0
	print("rebuilding everything on one thread (with analysis and saving): %.0f ms, %d samples (%.1f s of sound)"
		% [dt / 1000.0, total_samples, total_samples / 22050.0])
	print("wav files in ", ProjectSettings.globalize_path(out_dir))


func _check(label: String, v: int, b: PackedFloat32Array, rate: int, loop: bool, w: AudioStreamWAV) -> void:
	var n := b.size()
	var pk := 0.0
	var sum := 0.0
	var sq := 0.0
	var nan := false
	var dmax := 0.0
	var dsum := 0.0
	var seam := absf(b[0] - b[n - 1])
	var bigger := 0          # steps inside the loop bigger than the step across the seam
	for i in n:
		var x := b[i]
		if is_nan(x) or is_inf(x):
			nan = true
			continue
		pk = maxf(pk, absf(x))
		sum += x
		sq += x * x
		if i > 0:
			var dd := absf(x - b[i - 1])
			dsum += dd
			dmax = maxf(dmax, dd)
			if dd >= seam:
				bigger += 1
	var rms := sqrt(sq / maxi(n, 1))
	var dc := sum / maxi(n, 1)
	var notes := ""
	if nan:
		problems.append("%s #%d has NaN/INF samples" % [label, v])
	if pk > 0.99:
		problems.append("%s #%d clips (peak %.3f)" % [label, v, pk])
	if pk < 0.05:
		problems.append("%s #%d is (nearly) silent (peak %.3f)" % [label, v, pk])
	if absf(dc) > 0.005:
		problems.append("%s #%d has a DC offset of %.4f" % [label, v, dc])
	if not loop:
		# one-shots must end in silence (no click when they stop)
		if absf(b[n - 1]) > 0.001:
			problems.append("%s #%d doesn't end at zero (%.4f)" % [label, v, b[n - 1]])
		if n > rate * 3.6:
			problems.append("%s #%d is long (%.2f s)" % [label, v, float(n) / rate])
	else:
		# a seamless loop: the step from the last sample back to the first is just an ordinary step
		# (at least 1% of the steps inside the loop are as big)
		var mean_step := dsum / maxi(n - 1, 1)
		var share := float(bigger) / maxi(n - 1, 1)
		notes = "loop: seam step %.4f (mean %.4f, max %.4f; %.0f%% of steps are bigger)" % [seam, mean_step, dmax,
			share * 100.0]
		if share < 0.01:
			problems.append("%s: loop seam step %.4f is unusually big (mean step %.4f)" % [label, seam, mean_step])
	# the 16-bit data really holds the sound
	var data := w.data
	var wpk := 0
	for i in range(0, data.size() - 1, 2):
		wpk = maxi(wpk, absi(data.decode_s16(i)))
	if absf(wpk / 32767.0 - pk) > 0.01:
		problems.append("%s #%d: 16-bit peak %.3f vs float peak %.3f" % [label, v, wpk / 32767.0, pk])
	if w.mix_rate != rate or w.format != AudioStreamWAV.FORMAT_16_BITS or w.stereo:
		problems.append("%s #%d: WAV is %d Hz, format %d, stereo %s" % [label, v, w.mix_rate, w.format, w.stereo])
	print("%-16s %4d %6d %6.2f %7.3f %7.1f %9.5f  %s" % [label, v, rate, float(n) / rate, pk, linear_to_db(rms), dc, notes])


# ------------------------------------------------------------------ playing

func _play_tests() -> void:
	await _listen(0.2)
	var silence := cap_peak
	print("capture: driver ", AudioServer.get_driver_name(), ", mix rate ", AudioServer.get_mix_rate(),
		", output peak before playing %.4f" % silence)
	# 60 one-shots in one frame, all within 50 m (no delay): the pool has 48 voices
	var near := ["rifle", "mg", "hmg", "cannon", "explosion", "impact_dirt", "impact_metal", "minigun", "smg",
		"autocannon", "rocket", "gl", "armor_hit", "debris", "crack", "footstep"]
	var t0 := Time.get_ticks_usec()
	for i in 60:
		var pos := Vector3(randf_range(-50, 50), randf_range(0, 5), randf_range(-50, 50)).limit_length(50.0)
		Sfx.play3d(near[i % near.size()], pos, randf_range(-6.0, 0.0))
	var burst_ms := (Time.get_ticks_usec() - t0) / 1000.0
	var busy := 0
	for p: AudioStreamPlayer3D in Sfx._v3:
		if p.playing:
			busy += 1
	print("60 play3d calls in one frame: %.2f ms, %d voices playing, stats %s" % [burst_ms, busy, Sfx.stats])
	if busy > Sfx.VOICES_3D:
		problems.append("more voices playing than the pool has")
	if busy < 40:
		problems.append("only %d voices playing after a burst of 60" % busy)
	await _listen(0.6)
	print("burst output: peak %.3f, rms %.1f dB" % [cap_peak, linear_to_db(_cap_rms())])
	if AudioServer.get_driver_name() != "Dummy" or cap_n > 0:
		if cap_peak <= silence + 0.001:
			problems.append("the burst made no sound at the output")
		if cap_peak > 1.0:
			problems.append("output peak %.3f after the limiter" % cap_peak)
	# far sounds: they arrive late (distance / 343 m/s); beyond max distance they are skipped
	var d0: int = Sfx.stats["delayed"]
	var f0: int = Sfx.stats["far_skipped"]
	Sfx.play3d("cannon_big", Vector3(0, 0, -686), 0.0)          # 2 s away
	Sfx.play3d("bomb", Vector3(0, 0, -1200), 0.0)               # 3.5 s, far_boom
	Sfx.play3d("explosion", Vector3(400, 0, 0), 0.0)            # 1.2 s
	Sfx.play3d("rifle", Vector3(0, 0, 900), 0.0)                # beyond 700 m: skipped
	Sfx.play3d("bomb", Vector3(0, 0, 5000), 0.0)                # beyond 4 km: skipped
	if Sfx.stats["delayed"] - d0 != 3 or Sfx.stats["far_skipped"] - f0 != 2:
		problems.append("far sounds: delayed %d (want 3), skipped %d (want 2)" % [Sfx.stats["delayed"] - d0,
			Sfx.stats["far_skipped"] - f0])
	var p0: int = Sfx.stats["played"]
	await _wait(1.0)
	var at1: int = Sfx.stats["played"] - p0
	await _wait(1.3)
	var at2: int = Sfx.stats["played"] - p0
	await _wait(1.5)
	var at3: int = Sfx.stats["played"] - p0
	print("far sounds started: after 1.0 s %d, after 2.3 s %d, after 3.8 s %d (want 0, 2, 3)" % [at1, at2, at3])
	if at1 != 0 or at2 != 2 or at3 != 3:
		problems.append("far sounds arrived at the wrong times (%d, %d, %d)" % [at1, at2, at3])
	# a rotary cannon called every frame is held to one sound per 0.085 s
	var r0: int = Sfx.stats["too_soon"]
	for i in 30:
		Sfx.play3d("rotary", Vector3(10, 0, 0))
		await get_tree().process_frame
	print("rotary called 30 frames in a row: %d of them merged" % (Sfx.stats["too_soon"] - r0))
	# unknown names: one warning each, no crash
	Sfx.play3d("no_such_sound", Vector3.ZERO)
	Sfx.play3d("no_such_sound", Vector3.ZERO)
	Sfx.play2d("also_not_a_sound")
	var dud := Sfx.engine("hovercraft")
	add_child(dud)
	dud.play()
	Sfx.set_engine(dud, 0.5, 0.5)
	Sfx.set_engine(null, 0.5, 0.5)
	dud.queue_free()
	# 2D sounds
	for sound: String in ["ui_click", "hit_marker", "kill", "capture", "flag_lost", "ui_buy", "deploy", "victory",
			"defeat", "cannon"]:
		Sfx.play2d(sound)
		await _wait(0.05)
	# held sounds: called every frame for 1 s, they keep going; then they stop by themselves
	for i in 60:
		Sfx.play2d("missile_warning")
		Sfx.play2d("lock_tone")
		await get_tree().process_frame
	var holding: bool = Sfx._holds["missile_warning"].playing and Sfx._holds["lock_tone"].playing
	await _wait(1.0)
	var stopped: bool = not Sfx._holds["missile_warning"].playing and not Sfx._holds["lock_tone"].playing
	Sfx.play2d("locking")
	await _wait(0.3)
	var once: bool = Sfx._holds["locking"].playing
	await _wait(0.6)
	var once_stopped: bool = not Sfx._holds["locking"].playing
	# the HUD's way: a timer every 0.25 s (locking) / 0.18 s (missile_warning): never a gap
	var gaps := 0
	var t := 0.0
	var next_lock := 0.0
	var next_warn := 0.0
	while t < 2.0:
		if t >= next_lock:
			Sfx.play2d("locking", -8.0)
			next_lock += 0.25
		if t >= next_warn:
			Sfx.play2d("missile_warning", -4.0)
			next_warn += 0.18
		await get_tree().process_frame
		t += get_process_delta_time()
		if not Sfx._holds["locking"].playing or not Sfx._holds["missile_warning"].playing:
			gaps += 1
	await _wait(0.8)
	var timer_stopped: bool = not Sfx._holds["locking"].playing and not Sfx._holds["missile_warning"].playing
	print("held sounds: playing while asked %s, stopped after %s; one call plays one cycle %s then stops %s;"
		% [holding, stopped, once, once_stopped], " timer calls: %d gap frames, stopped after %s" % [gaps, timer_stopped])
	if not (holding and stopped and once and once_stopped and gaps == 0 and timer_stopped):
		problems.append("held 2D sounds don't hold/stop as they should")
	await _wait(2.5)
	await _engine_tests()


func _engine_tests() -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.position = Vector3(0, 0, -15)
	for kind: String in Sfx.engine_kinds():
		var p := Sfx.engine(kind)
		holder.add_child(p)
		p.play()
		Sfx.set_engine(p, 0.0, 0.0)
		await _listen(0.4)
		var idle_rms := _cap_rms()
		var ids: int = p.get("_ids").size()
		for i in 30:
			var t := i / 29.0
			Sfx.set_engine(p, t, t)
			await get_tree().process_frame
		await _listen(0.4)
		var full_rms := _cap_rms()
		print("engine %-8s layers %d, output rms idle %.1f dB, full %.1f dB, peak %.3f"
			% [kind, ids, linear_to_db(idle_rms), linear_to_db(full_rms), cap_peak])
		if ids != Sfx.ENGINES.KINDS[kind]["layers"].size():
			problems.append("engine %s started %d layers" % [kind, ids])
		if cap_n > 0 and full_rms < 0.0005:
			problems.append("engine %s is silent at full revs" % kind)
		p.stop()
		p.queue_free()
		await get_tree().process_frame


func _listen(sec: float) -> void:
	cap_peak = 0.0
	cap_sum = 0.0
	cap_n = 0
	cap.clear_buffer()
	var t := 0.0
	while t < sec:
		await get_tree().process_frame
		t += get_process_delta_time()
		_read_capture()
	_read_capture()


func _wait(sec: float) -> void:
	await get_tree().create_timer(sec).timeout


func _read_capture() -> void:
	var n := cap.get_frames_available()
	if n <= 0:
		return
	for f: Vector2 in cap.get_buffer(n):
		cap_peak = maxf(cap_peak, maxf(absf(f.x), absf(f.y)))
		cap_sum += f.x * f.x + f.y * f.y
		cap_n += 2


func _cap_rms() -> float:
	return sqrt(cap_sum / maxi(cap_n, 1))
