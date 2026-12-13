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
## - music: build times, every layer and sting checked like the sounds (peak, RMS, DC, seam), the battle layers
##   exactly as long as each other, the background build identical to a fresh one; then playing: menu, crossfade to
##   battle, intensity 0 -> 1 (layer volumes and output level), a sting, the volume, stop.
## - radio voice: five examples (different voices, a question, an exclamation, a long sentence) and every voice
##   saying the same line; "!" louder and faster, "?" ends higher; the queue (never two at once, 3 waiting, the
##   calm ones dropped first, signals in order, the music ducks).
## - writes the music and radio examples as .wav files to --music-out (default <sfx-out>/music).
## - giant monsters: every monster sound has the right length and a sane peak, is compared in loudness with
##   explosion_big and cannon_big, the roars are different from each other, far versions are used far away, the
##   loops (fire_breath, burrow_rumble) have no seam and loop3d starts, keeps alive, moves, fades out and frees
##   them (stop_all too); writes them as .wav files to --monster-out (default <sfx-out>/monster).
## Prints "SFX TEST PASSED" or the list of problems, then quits.

const S := preload("res://scripts/audio/synth.gd")
const MUSIC := preload("res://scripts/audio/music.gd")
const RADIO := preload("res://scripts/audio/radio_voice.gd")
const SAVE_ALL := true

var out_dir := "user://sfx_test"
var music_out := ""
var monster_out := ""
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
		if a.begins_with("--music-out="):
			music_out = a.substr(12)
		if a.begins_with("--monster-out="):
			monster_out = a.substr(14)
	if music_out == "":
		music_out = out_dir.path_join("music")
	DirAccess.make_dir_recursive_absolute(out_dir)
	if monster_out == "":
		monster_out = out_dir.path_join("monster")
	DirAccess.make_dir_recursive_absolute(music_out)
	DirAccess.make_dir_recursive_absolute(monster_out)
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
	while not Sfx.music_is_ready() and waited < 2400:
		await get_tree().process_frame
		waited += 1
	if not Sfx.music_is_ready():
		problems.append("music not built after %d frames" % waited)
	print("music: the menu theme built %.0f ms after start, all music %.0f ms after start (background, low priority, %.0f CPU-ms in all threads)"
		% [Sfx.music_menu_usec / 1000.0, Sfx.music_usec / 1000.0, Sfx.music_synth_usec / 1000.0])
	if Sfx.music_menu_usec > 5000000 or Sfx.music_usec > 10000000:
		problems.append("music took long to build (menu %.0f ms, all %.0f ms)" % [Sfx.music_menu_usec / 1000.0,
			Sfx.music_usec / 1000.0])
	_analyse()
	_analyse_music()
	_analyse_radio()
	_analyse_monsters()
	await _play_tests()
	await _monster_tests()
	await _music_tests()
	await _radio_tests()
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
		var loop: bool = Sfx.HOLD.has(sound) or Sfx.LOOP3D.has(sound)
		for v in int(d[Sfx.VARS]):
			var b := Sfx.raw(sound, v)
			total_samples += b.size()
			var w := S.to_wav(b, rate, loop)
			_check(sound, v, b, rate, loop, w, 5.2 if int(d[Sfx.LIB]) == 3 else 3.6)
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


func _check(label: String, v: int, b: PackedFloat32Array, rate: int, loop: bool, w: AudioStreamWAV,
		max_len: float = 3.6) -> void:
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
		if n > rate * max_len:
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


# ------------------------------------------------------------------ giant monsters

## [min s, max s] for the monster sounds (the ask: roars 2.5-4 s, hurt 0.5-0.9, death 4-5, step 1-1.5, whoosh ~0.8,
## slam 1.5-2, throw ~1.2, smash ~1.5, wing ~0.7, emerge 2, spit ~0.6, dust ~2, shake ~2.6). Loops: 1.5-3 s.
const MONSTER_LEN := {
	"roar_ape": [2.5, 4.0], "roar_lizard": [2.5, 4.0], "roar_worm": [2.5, 4.0], "roar_moth": [2.5, 4.0],
	"roar_golem": [2.5, 4.0], "monster_hurt": [0.5, 0.9], "monster_death": [4.0, 5.0], "monster_step": [1.0, 1.5],
	"monster_whoosh": [0.6, 1.0], "monster_slam": [1.5, 2.0], "rock_throw": [1.0, 1.4], "rock_smash": [1.3, 1.8],
	"fire_breath": [1.5, 3.0], "wing_beat": [0.5, 0.9], "burrow_rumble": [1.5, 3.0], "monster_emerge": [1.8, 2.4],
	"spit": [0.45, 0.8], "dust_cloud": [1.7, 2.3], "shake_warning": [2.3, 2.9],
}
const FAR_OF := {"roar_ape": "far_roar_ape", "roar_lizard": "far_roar_lizard", "roar_worm": "far_roar_worm",
	"roar_moth": "far_roar_moth", "roar_golem": "far_roar_golem", "monster_step": "far_monster_step",
	"monster_slam": "far_monster_slam", "rock_smash": "far_rock_smash", "monster_emerge": "far_monster_emerge"}


## Length, peak and loudness of every monster sound next to explosion_big and cannon_big; roars differ from each
## other; every loop seamless (checked above, here the three-times-round file); the .wav files.
func _analyse_monsters() -> void:
	var t0 := Time.get_ticks_usec()
	var ref := {}
	for r: String in ["explosion_big", "cannon_big"]:
		var b := Sfx.raw(r, 0)
		ref[r] = [S.peak(b), linear_to_db(_rms(b)), linear_to_db(_rms_active(b))]
	print("monster sounds: peak, rms dB (whole file), rms dB (the loudest 0.5 s); reference explosion_big %s, cannon_big %s"
		% [_fmt3(ref["explosion_big"]), _fmt3(ref["cannon_big"])])
	var cpu := 0
	var roars := {}
	for sound: String in Sfx.names():
		var d: Array = Sfx.SOUNDS[sound]
		if int(d[Sfx.LIB]) != 3:
			continue
		var rate: int = d[Sfx.RATE]
		var loop: bool = Sfx.LOOP3D.has(sound)
		for v in int(d[Sfx.VARS]):
			var tt := Time.get_ticks_usec()
			var b := Sfx.raw(sound, v)
			var dt_us := Time.get_ticks_usec() - tt
			cpu += dt_us
			var sec := float(b.size()) / rate
			var pk := S.peak(b)
			var rms := linear_to_db(_rms(b))
			var act := linear_to_db(_rms_active(b))
			print("  %-20s #%d %5.2f s  peak %.3f  rms %6.1f dB  loud-0.5s %6.1f dB  %5d Hz  build %4.0f ms" % [sound, v, sec,
				pk, rms, act, rate, dt_us / 1000.0])
			if MONSTER_LEN.has(sound):
				var lim: Array = MONSTER_LEN[sound]
				if sec < float(lim[0]) or sec > float(lim[1]):
					problems.append("%s #%d is %.2f s long (want %.1f-%.1f)" % [sound, v, sec, lim[0], lim[1]])
			if pk < 0.8:
				problems.append("%s #%d peak only %.3f (too quiet)" % [sound, v, pk])
			if act < ref["explosion_big"][2] - 14.0 or act > ref["explosion_big"][2] + 14.0:
				problems.append("%s #%d loudness %.1f dB is far from explosion_big (%.1f)" % [sound, v, act,
					ref["explosion_big"][2]])
			var w := S.to_wav(b, rate, loop)
			w.save_to_wav(monster_out.path_join("%s_%d.wav" % [sound, v]))
			if loop:
				var three := b.duplicate()
				three.append_array(b)
				three.append_array(b)
				S.to_wav(three, rate).save_to_wav(monster_out.path_join("%s_x3.wav" % sound))
			if v == 0 and sound.begins_with("roar_"):
				roars[sound] = b
	# every sound with a far version has it (and the far one is a known sound)
	for sound: String in FAR_OF:
		if Sfx.SOUNDS[sound][Sfx.FAR] != FAR_OF[sound] or not Sfx.SOUNDS.has(FAR_OF[sound]):
			problems.append("%s has the wrong far sound" % sound)
	# the roars must not be the same sound: their spectra (energy in 5 bands) differ clearly
	var keys: Array = roars.keys()
	var bands: Dictionary = {}
	for k: String in keys:
		bands[k] = _band_shape(roars[k], int(Sfx.SOUNDS[k][Sfx.RATE]))
		print("  roar spectrum %-12s low/mid/high share: %s" % [k, (bands[k] as Array).map(func(x: float) -> String:
			return "%.2f" % x)])
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			var a: Array = bands[keys[i]]
			var c: Array = bands[keys[j]]
			var dist := 0.0
			for q in a.size():
				dist += absf(float(a[q]) - float(c[q]))
			if dist < 0.25:
				problems.append("%s and %s have nearly the same spectrum (%.2f)" % [keys[i], keys[j], dist])
	print("monster sounds built again on one thread: %.0f CPU-ms (all variants); wav files in %s"
		% [cpu / 1000.0, ProjectSettings.globalize_path(monster_out)])
	print("monster analysis total %.0f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	if Sfx.synth_usec > 0:
		pass


func _fmt3(a: Array) -> String:
	return "peak %.3f rms %.1f loud %.1f" % [a[0], a[1], a[2]]


## RMS (as a linear number) of the loudest half second.
func _rms_active(b: PackedFloat32Array) -> float:
	var win := maxi(1, int(0.5 * 11025))
	var best := 0.0
	var i := 0
	while i < b.size():
		var sq := 0.0
		var e := mini(i + win, b.size())
		for j in range(i, e):
			sq += b[j] * b[j]
		best = maxf(best, sq / (e - i))
		i += win / 2
	return sqrt(best)


## Share of the energy below 150 Hz, 150-1000 Hz, 1-3 kHz, above 3 kHz (by one-pole filters at those points).
func _band_shape(b: PackedFloat32Array, rate: int) -> Array:
	var cuts := [150.0, 1000.0, 3000.0]
	var lows: Array = []
	for c: float in cuts:
		var f := S.lowpass(b.duplicate(), rate, c, 2)
		lows.append(_rms(f))
	var e0: float = lows[0] * lows[0]
	var e1: float = maxf(lows[1] * lows[1] - e0, 0.0)
	var e2: float = maxf(lows[2] * lows[2] - e0 - e1, 0.0)
	var tot := _rms(b)
	var e3: float = maxf(tot * tot - e0 - e1 - e2, 0.0)
	var sum := e0 + e1 + e2 + e3
	return [e0 / sum, e1 / sum, e2 / sum, e3 / sum]


func _monster_tests() -> void:
	print("--- monsters: playing")
	Sfx.stop_all()
	# every sound can be played through play3d / play2d (loops refuse), far ones use the far version
	var played0: int = Sfx.stats["played"]
	for sound: String in MONSTER_LEN:
		if Sfx.LOOP3D.has(sound):
			continue
		Sfx.play3d(sound, Vector3(0, 0, -30), -6.0, 1.0)
		Sfx.play2d(sound, -12.0, 1.0)
	var played := int(Sfx.stats["played"]) - played0
	if played != (MONSTER_LEN.size() - 2) * 2:
		problems.append("monster sounds played: %d (want %d)" % [played, (MONSTER_LEN.size() - 2) * 2])
	var p0: int = Sfx.stats["played"]
	Sfx.play3d("fire_breath", Vector3(0, 0, -30))          # a loop: refused
	Sfx.play2d("burrow_rumble")
	if int(Sfx.stats["played"]) != p0:
		problems.append("play3d/play2d started a loop sound")
	await _listen(0.6)
	print("monster burst output: peak %.3f, rms %.1f dB" % [cap_peak, linear_to_db(_cap_rms())])
	if cap_peak > 1.0:
		problems.append("output peak %.3f after the limiter (monsters)" % cap_peak)
	Sfx.stop_all()
	await _wait(0.3)
	# the far version is used far away (a roar at 1200 m: arrives after 3.5 s, playing far_roar_*)
	Sfx.play3d("roar_ape", Vector3(0, 0, -1200), 0.0)
	Sfx.play3d("monster_step", Vector3(600, 0, 0), 0.0)
	Sfx.play3d("roar_ape", Vector3(0, 0, -200), 0.0)       # near: starts after 0.58 s
	await _wait(3.8)
	var far_names: Array = []
	for p: AudioStreamPlayer3D in Sfx._v3:
		if p.playing and p.stream != null:
			far_names.append(p.stream.get_length())
	var far_len: float = float(Sfx._cache["far_roar_ape"][0].get_length())
	var near_len: float = float(Sfx._cache["roar_ape"][0].get_length())
	var seen_far := false
	for l: float in far_names:
		if absf(l - far_len) < 0.001:
			seen_far = true
	print("far roar: far version %.2f s (near %.2f s); voices playing %s -> far used %s" % [far_len, near_len, far_names,
		seen_far])
	if not seen_far:
		problems.append("the roar 1200 m away didn't play its far version")
	Sfx.stop_all()
	await _wait(0.2)
	await _loop_tests()


func _loop_tests() -> void:
	print("--- loop3d")
	var hold := Node3D.new()
	add_child(hold)
	# 1. started: one voice, playing, looping stream
	Sfx.loop3d("fire_1", "fire_breath", Vector3(0, 0, -20), -3.0, 1.0)
	Sfx.loop3d("burrow_1", "burrow_rumble", Vector3(5, 0, -40), 0.0, 0.8)
	var n0 := Sfx._loops.size()
	var pl: AudioStreamPlayer3D = Sfx._loops["fire_1"]["player"]
	if n0 != 2 or not pl.playing or not (pl.stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD:
		problems.append("loop3d didn't start two looping voices (%d, playing %s)" % [n0, pl.playing])
	if absf(Sfx._loops["burrow_1"]["player"].pitch_scale - 0.8) > 0.001:
		problems.append("loop3d pitch not applied")
	# 2. kept alive every frame for 1.5 s, moved, louder: still one voice each, same player
	var t := 0.0
	var moved := false
	while t < 1.5:
		Sfx.loop3d("fire_1", "fire_breath", Vector3(t * 10.0, 0, -20), -3.0, 1.0)
		Sfx.loop3d("burrow_1", "burrow_rumble", Vector3(5, 0, -40), 0.0, 0.8)
		await get_tree().process_frame
		t += get_process_delta_time()
	var pl2: AudioStreamPlayer3D = Sfx._loops["fire_1"]["player"]
	moved = absf(pl2.global_position.x - 15.0) < 3.0
	var vol_ok := absf(pl2.volume_db - (Sfx.SOUNDS["fire_breath"][Sfx.DB] - 3.0)) < 0.5
	cap_peak = 0.0
	cap_sum = 0.0
	cap_n = 0
	cap.clear_buffer()
	t = 0.0
	while t < 0.5:
		Sfx.loop3d("fire_1", "fire_breath", Vector3(15, 0, -20), -3.0, 1.0)
		Sfx.loop3d("burrow_1", "burrow_rumble", Vector3(5, 0, -40), 0.0, 0.8)
		await get_tree().process_frame
		t += get_process_delta_time()
		_read_capture()
	print("loop3d kept alive 1.5 s: %d voices, same player %s, moved to x=%.1f, volume %.1f dB (full %s), output rms %.1f dB peak %.3f"
		% [Sfx._loops.size(), pl2 == pl, pl2.global_position.x, pl2.volume_db, vol_ok, linear_to_db(_cap_rms()), cap_peak])
	if Sfx._loops.size() != 2 or pl2 != pl or not moved or not vol_ok:
		problems.append("loop3d didn't keep one moving voice alive")
	if cap_n > 0 and _cap_rms() < 0.0005:
		problems.append("loops make no sound at the output")
	# 3. the calls stop for fire_1 only: it fades out ~0.25 + 0.3 s later and is freed; burrow_1 goes on
	var t_stop := Sfx._clock
	var seen_fade := false
	var gone_after := -1.0
	t = 0.0
	while t < 1.5:
		Sfx.loop3d("burrow_1", "burrow_rumble", Vector3(5, 0, -40), 0.0, 0.8)
		await get_tree().process_frame
		t += get_process_delta_time()
		if Sfx._loops.has("fire_1"):
			if float(Sfx._loops["fire_1"]["gain"]) < 0.95:
				seen_fade = true
		elif gone_after < 0.0:
			gone_after = Sfx._clock - t_stop
	var freed := not is_instance_valid(pl)
	print("loop3d calls stopped: fire_1 faded %s, gone after %.2f s (want 0.4-0.8), player freed %s, burrow_1 still there %s"
		% [seen_fade, gone_after, freed, Sfx._loops.has("burrow_1")])
	if not seen_fade or gone_after < 0.4 or gone_after > 0.8 or not freed or not Sfx._loops.has("burrow_1"):
		problems.append("loop3d: the loop didn't fade out and free itself as it should")
	# 4. calling again during the fade brings it back; a new one after it is gone starts again
	Sfx.loop3d("fire_2", "fire_breath", Vector3(0, 0, -20))
	await _wait(0.4)                                    # 0.25 alive + 0.15 of fading
	var g_mid: float = Sfx._loops["fire_2"]["gain"] if Sfx._loops.has("fire_2") else -1.0
	Sfx.loop3d("fire_2", "fire_breath", Vector3(0, 0, -20))
	await _wait(0.2)
	var back: bool = Sfx._loops.has("fire_2") and float(Sfx._loops["fire_2"]["gain"]) > g_mid
	print("loop3d revived during the fade: gain %.2f -> %.2f" % [g_mid, float(Sfx._loops["fire_2"]["gain"]) if Sfx._loops.has("fire_2") else -1.0])
	if not back:
		problems.append("loop3d: a call during the fade didn't bring the loop back")
	# 5. wrong use: unknown sound, a one-shot, a NaN position, too many loops, out of range
	Sfx.loop3d("x", "no_such_sound", Vector3.ZERO)
	Sfx.loop3d("x", "roar_ape", Vector3.ZERO)
	Sfx.loop3d("x", "fire_breath", Vector3(NAN, 0, 0))
	Sfx.loop3d("far", "fire_breath", Vector3(0, 0, -5000))
	if Sfx._loops.has("x") or Sfx._loops.has("far"):
		problems.append("loop3d started a loop it should have refused")
	for i in 30:
		Sfx.loop3d("many_%d" % i, "burrow_rumble", Vector3(i, 0, -20))
	if Sfx._loops.size() > Sfx.LOOPS_MAX:
		problems.append("%d loops at once (max %d)" % [Sfx._loops.size(), Sfx.LOOPS_MAX])
	# 6. stop_loop and stop_all
	Sfx.stop_loop("many_0")
	await _wait(0.5)
	if Sfx._loops.has("many_0"):
		problems.append("stop_loop didn't stop the loop")
	var before := Sfx._loop_holder.get_child_count()
	Sfx.stop_all()
	await get_tree().process_frame
	await get_tree().process_frame
	var left := 0
	for c in Sfx._loop_holder.get_children():
		if not c.is_queued_for_deletion():
			left += 1
	print("loop3d stop_all: %d loop voices before, %d loops and %d live players after" % [before, Sfx._loops.size(), left])
	if Sfx._loops.size() != 0 or left != 0:
		problems.append("stop_all left loops behind (%d, %d)" % [Sfx._loops.size(), left])
	# nothing leaks: after the calls stop everything is gone by itself
	for i in 5:
		Sfx.loop3d("leak_%d" % i, "fire_breath", Vector3(i, 0, -20))
	await _wait(1.0)
	if Sfx._loops.size() != 0 or Sfx._loop_holder.get_child_count() != 0:
		problems.append("loops leaked: %d left, %d nodes" % [Sfx._loops.size(), Sfx._loop_holder.get_child_count()])
	hold.queue_free()


# ------------------------------------------------------------------ music and radio: analysis

func _analyse_music() -> void:
	var t0 := Time.get_ticks_usec()
	var bufs := {}
	for key: String in MUSIC.KEYS:
		var loop := MUSIC.is_loop(key)
		var b := Sfx.raw_music(key)
		bufs[key] = b
		var w := S.to_wav(b, MUSIC.RATE, loop)
		_check("music " + key, 0, b, MUSIC.RATE, loop, w, 6.0)
		w.save_to_wav(music_out.path_join("music_%s.wav" % key.replace("/", "_")))
		# the copy built in the background at start-up is exactly this sound
		var bg: AudioStreamWAV = Sfx._m_cache.get(key)
		if bg == null:
			problems.append("music %s was not built in the background" % key)
		elif bg.data != w.data or (loop and bg.loop_end - bg.loop_begin != b.size()):
			problems.append("music %s: the background build differs from a fresh one" % key)
		if loop:
			var beats := b.size() * float(MUSIC.KEYS[key][0]) / (60.0 * MUSIC.RATE)
			if b.size() != MUSIC.loop_len(key) or absf(beats - 64.0) > 0.001:
				problems.append("music %s: %d samples = %.3f beats (want 16 bars)" % [key, b.size(), beats])
	var n_battle := -1
	for key: String in MUSIC.PIECES["battle"]:
		var n: int = (bufs[key] as PackedFloat32Array).size()
		if n_battle >= 0 and n != n_battle:
			problems.append("battle layers differ in length (%s: %d, want %d)" % [key, n, n_battle])
		n_battle = n
	var menu_sec := float((bufs["menu/main"] as PackedFloat32Array).size()) / MUSIC.RATE
	if menu_sec < 30.0 or menu_sec > 60.0:
		problems.append("the menu loop is %.1f s" % menu_sec)
	print("music: menu loop %.1f s, battle layers %d x %.1f s (all %d samples), built again on one thread in %.0f ms"
		% [menu_sec, MUSIC.PIECES["battle"].size(), float(n_battle) / MUSIC.RATE, n_battle,
		(Time.get_ticks_usec() - t0) / 1000.0])
	# files to listen to: the menu twice round (the seam is in the middle), the battle music at full intensity,
	# and the battle music rising from 0 to 1 over two times round
	var menu: PackedFloat32Array = bufs["menu/main"]
	var two := menu.duplicate()
	two.append_array(menu)
	S.to_wav(two, MUSIC.RATE).save_to_wav(music_out.path_join("music_menu_x2.wav"))
	# louder at each step of intensity (whole loop, so it doesn't depend on where it is listened to)
	var steps: Array = []
	for x in [0.0, 0.25, 0.5, 0.75, 1.0]:
		steps.append(linear_to_db(_rms(_battle_mix(bufs, n_battle, 1, func(_t: float) -> float: return x))))
	print("battle music rms at intensity 0 / 0.25 / 0.5 / 0.75 / 1: %s dB" % [steps.map(func(v: float) -> String:
		return "%.1f" % v)])
	for i in range(1, steps.size()):
		if float(steps[i]) <= float(steps[i - 1]):
			problems.append("battle music isn't louder at higher intensity: %s" % [steps])
	if float(steps[4]) - float(steps[0]) < 8.0 or float(steps[2]) - float(steps[0]) < 3.0:
		problems.append("battle music: too little change with intensity %s" % [steps])
	var full := _battle_mix(bufs, n_battle, 1, func(_x: float) -> float: return 1.0)
	print("battle music, every layer at intensity 1: peak %.3f, rms %.1f dB (before the player's %.0f dB and the Music bus)"
		% [S.peak(full), linear_to_db(_rms(full)), Sfx.MUSIC_DB])
	S.to_wav(S.normalize(full, 0.9), MUSIC.RATE).save_to_wav(music_out.path_join("music_battle_full.wav"))
	var rise := _battle_mix(bufs, n_battle, 2, func(x: float) -> float: return clampf(x * 1.4, 0.0, 1.0))
	S.to_wav(S.normalize(rise, 0.9), MUSIC.RATE).save_to_wav(music_out.path_join("music_battle_rising_x2.wav"))


## The battle layers mixed for `loops` times round, intensity = f(0..1 through the file).
func _battle_mix(bufs: Dictionary, n: int, loops: int, f: Callable) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(n * loops)
	out.fill(0.0)
	var keys: Array = MUSIC.PIECES["battle"]
	var total := n * loops
	var j := 0
	while j < total:
		var jend := mini(j + 2205, total)
		var mix := MUSIC.battle_mix(f.call(float(j) / total))
		for li in keys.size():
			var b: PackedFloat32Array = bufs[keys[li]]
			var g := mix[li]
			for k in range(j, jend):
				out[k] += g * b[k % n]
		j = jend
	return out


func _rms(b: PackedFloat32Array) -> float:
	var sq := 0.0
	for x in b:
		sq += x * x
	return sqrt(sq / maxi(1, b.size()))


const RADIO_EXAMPLES := [
	[1, "Moving up to flag C, cover me.", 0.4],
	[4, "Does anyone have eyes on that helicopter?", 0.5],
	[0, "Enemy tanks! Three of them, coming over the hill!", 0.9],
	[6, "All units, hold the line at the bridge. Reinforcements are on the way, so keep your heads down and watch the left flank until they get here.", 0.3],
	[10, "Flag B is ours. Good work, everyone.", 0.2],
]


func _analyse_radio() -> void:
	print("%-8s %6s %5s %5s %7s %7s %8s  %s" % ["radio", "len s", "syl", "chars", "peak", "rms dB", "build ms", "text"])
	for i in RADIO_EXAMPLES.size():
		var e: Array = RADIO_EXAMPLES[i]
		var job := _radio_job(int(e[0]), str(e[1]), float(e[2]), 4242 + i)
		var b: PackedFloat32Array = job.get_meta("samples")
		_check("radio #%d" % i, 0, b, RADIO.RATE, false, job.wav, 16.0)
		if absf(job.wav.get_length() - job.length) > 0.06:
			problems.append("radio #%d: %.2f s long, planned %.2f s" % [i, job.wav.get_length(), job.length])
		var letters := 0
		for ch in str(e[1]).to_lower():
			if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
				letters += 1
		var want := letters / 2.8
		if job.get("_syllables") < want * 0.6 or job.get("_syllables") > want * 1.5:
			problems.append("radio #%d: %d syllables for %d letters" % [i, job.get("_syllables"), letters])
		print("%-8s %6.2f %5d %5d %7.3f %7.1f %8.1f  v%d u%.1f \"%s\"" % ["#%d" % i, job.length, job.get("_syllables"),
			letters, S.peak(b), linear_to_db(_rms(b)), job.get_meta("usec") / 1000.0, e[0], e[2], e[1]])
		job.wav.save_to_wav(music_out.path_join("radio_%d_voice%d.wav" % [i + 1, int(e[0])]))
	# "!" = louder and faster, "?" = rising end, urgent = faster
	var calm := _radio_job(1, "We are moving to the bridge now.", 0.4, 7)
	var bang := _radio_job(1, "We are moving to the bridge now!", 0.4, 7)
	var ask := _radio_job(1, "We are moving to the bridge now?", 0.4, 7)
	var hurry := _radio_job(1, "We are moving to the bridge now.", 1.0, 7)
	var rc := _rms(calm.get_meta("samples"))
	var rb := _rms(bang.get_meta("samples"))
	var end_calm := _last_f0(calm)
	var end_ask := _last_f0(ask)
	print("radio: \".\" %.2f s %.1f dB, \"!\" %.2f s %.1f dB, urgent %.2f s; pitch at the end: \".\" %.0f Hz, \"?\" %.0f Hz"
		% [calm.length, linear_to_db(rc), bang.length, linear_to_db(rb), hurry.length, end_calm, end_ask])
	if not (rb > rc * 1.05 and bang.length < calm.length):
		problems.append("radio: \"!\" isn't louder and faster")
	if end_ask < end_calm * 1.3:
		problems.append("radio: \"?\" doesn't rise at the end")
	if hurry.length >= calm.length * 0.92:
		problems.append("radio: urgency doesn't speed it up")
	# every voice saying the same line, one after another
	var all := PackedFloat32Array()
	var line := "Bravo team, enemy armour moving towards flag D."
	for v in RADIO.VOICES.size():
		var job := _radio_job(v, line, 0.5, 99)
		all.append_array(job.get_meta("samples"))
		var gap := PackedFloat32Array()
		gap.resize(int(0.35 * RADIO.RATE))
		gap.fill(0.0)
		all.append_array(gap)
	S.to_wav(all, RADIO.RATE).save_to_wav(music_out.path_join("radio_all_12_voices.wav"))
	print("wav files (music and radio) in ", ProjectSettings.globalize_path(music_out))


## A radio call planned and rendered here (samples kept as meta "samples", build time as "usec").
func _radio_job(voice: int, text: String, urgency: float, seed_in: int) -> RADIO:
	var job: RADIO = RADIO.new()
	var t0 := Time.get_ticks_usec()
	job.plan(voice, text, urgency, seed_in)
	job.keep_samples = true
	job.render()
	job.set_meta("usec", Time.get_ticks_usec() - t0)
	job.set_meta("samples", job.samples)
	return job


func _last_f0(job: RADIO) -> float:
	var tr: Array = job.get("_tr")[RADIO.F0]
	return float(tr[tr.size() - 1])


# ------------------------------------------------------------------ music and radio: playing

func _music_tests() -> void:
	Sfx.set_music_volume(0.6)
	Sfx.music_intensity(0.0)
	Sfx.music_play("menu")
	await _wait(2.5)
	await _listen(0.6)
	var menu_rms := _cap_rms()
	var st := Sfx.music_state()
	print("music menu: output rms %.1f dB, peak %.3f; %s" % [linear_to_db(menu_rms), cap_peak, st])
	if not _slot_full(st, "menu"):
		problems.append("the menu music isn't playing at full volume after 2.5 s")
	if cap_n > 0 and menu_rms < 0.001:
		problems.append("the menu music made no sound")
	# crossfade to the battle music (intensity 0: just the bed)
	Sfx.music_play("battle")
	await _wait(0.7)
	st = Sfx.music_state()
	var both := 0
	for s: Dictionary in st["slots"]:
		if s["playing"]:
			both += 1
	await _wait(1.3)
	st = Sfx.music_state()
	var menu_gone := true
	for s: Dictionary in st["slots"]:
		if s["kind"] == "menu" and s["playing"]:
			menu_gone = false
	print("music crossfade: %d players during it; menu stopped after %s; %s" % [both, menu_gone, st])
	if both != 2 or not menu_gone or not _slot_full(st, "battle"):
		problems.append("the crossfade from the menu to the battle music didn't work")
	var levels: Array = []
	for x in [0.0, 0.5, 1.0]:
		Sfx.music_intensity(x)
		await _wait(4.0 if x > 0.0 else 0.5)
		await _listen(1.5)
		levels.append(_cap_rms())
		st = Sfx.music_state()
		var want := MUSIC.battle_mix(float(st["intensity"]))
		var got: Array = []
		for s: Dictionary in st["slots"]:
			if s["kind"] == "battle":
				got = s["layers_db"]
		var ok := got.size() == 4
		for i in mini(4, got.size()):
			if absf(float(got[i]) - linear_to_db(maxf(want[i], 0.0001))) > 1.5:
				ok = false
		print("music intensity %.1f (now %.2f): output rms %.1f dB, layers %s dB" % [x, st["intensity"],
			linear_to_db(levels[levels.size() - 1]), got])
		if not ok:
			problems.append("battle layer volumes %s don't follow intensity %.1f" % [got, x])
	if cap_n > 0 and not (levels[1] > levels[0] * 1.2 and levels[2] > levels[1]):
		problems.append("the battle music doesn't get louder with intensity (%s)" % [levels])
	var sync: AudioStreamSynchronized = null
	for s: Dictionary in Sfx._m_slots:
		if s["kind"] == "battle":
			sync = (s["player"] as AudioStreamPlayer).stream as AudioStreamSynchronized
	if sync == null or sync.stream_count != 4:
		problems.append("the battle music isn't one synchronized stream of 4 layers")
	else:
		for i in 4:
			if absf(sync.get_sync_stream(i).get_length() - sync.get_sync_stream(0).get_length()) > 0.0001:
				problems.append("battle layer %d has another length" % i)
	# a sting over it: the music ducks and comes back
	Sfx.music_sting("capture")
	await _wait(0.4)
	st = Sfx.music_state()
	var ducked: float = st["duck_db"]
	var sting_on: bool = st["sting"]
	await _wait(3.6)
	st = Sfx.music_state()
	print("music sting: playing %s, music ducked %.1f dB, then back to %.1f dB" % [sting_on, ducked, st["duck_db"]])
	if not sting_on or ducked > -3.0 or float(st["duck_db"]) < -1.0:
		problems.append("the capture sting didn't play over the music / duck it")
	Sfx.set_music_volume(0.3)
	var bus_db := AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Music"))
	Sfx.set_music_volume(0.6)
	if absf(bus_db - linear_to_db(0.3)) > 0.05:
		problems.append("set_music_volume(0.3) set the bus to %.1f dB" % bus_db)
	print("music volume 0.3 -> Music bus %.1f dB; startup volume from Settings: %s" % [bus_db,
		Settings.get("music_volume")])


func _slot_full(st: Dictionary, kind: String) -> bool:
	for s: Dictionary in st["slots"]:
		if s["kind"] == kind and s["playing"] and float(s["gain"]) >= 0.999:
			return true
	return false


func _radio_tests() -> void:
	# the battle music keeps playing at full intensity underneath
	await _listen(1.0)
	var music_rms := _cap_rms()
	var events: Array = []
	var on_start := func(v: int, _t: String, l: float) -> void: events.append(["start", v, Sfx._clock, l])
	var on_end := func(v: int, _t: String) -> void: events.append(["end", v, Sfx._clock, 0.0])
	var on_drop := func(v: int, _t: String) -> void: events.append(["drop", v, Sfx._clock, 0.0])
	Sfx.radio_started.connect(on_start)
	Sfx.radio_finished.connect(on_end)
	Sfx.radio_dropped.connect(on_drop)
	var c0: float = Sfx._clock
	var r: Array = []
	r.append(Sfx.radio(3, "Contact front, two hundred metres.", 0.5))
	r.append(Sfx.radio(5, "Copy that, moving up.", 0.2))
	r.append(Sfx.radio(8, "Missile launch! Missile launch!", 1.0))
	r.append(Sfx.radio(1, "Need ammo at flag D?", 0.9))          # full: the oldest calm call (voice 3) goes
	r.append(Sfx.radio(9, "Nice shot.", 0.1))                    # full: the next calm one (voice 5) goes
	var waiting: int = Sfx._r_queue.size()
	print("radio: 5 calls at once -> returned %s s, %d waiting" % [r.map(func(x: float) -> String: return "%.2f" % x),
		waiting])
	var ducked := 0.0
	var loud_rms := 0.0
	var t := 0.0
	while t < 12.0 and Sfx.radio_busy():
		await _listen(0.25)
		t += 0.25
		if Sfx._r_now != null:
			ducked = minf(ducked, float(Sfx.music_state()["duck_db"]))
			loud_rms = maxf(loud_rms, _cap_rms())
	await _wait(0.2)
	var order: Array = events.map(func(e: Array) -> String: return "%s v%d %.2f" % [e[0], e[1], float(e[2]) - c0])
	print("radio events: ", order)
	var want := ["drop v3", "drop v5", "start v8", "end v8", "start v1", "end v1", "start v9", "end v9"]
	var got: Array = events.map(func(e: Array) -> String: return "%s v%d" % [e[0], e[1]])
	if got != want:
		problems.append("radio queue order %s (want %s)" % [got, want])
	else:
		# never two at once (each starts after the last one's end and the gap), and the last one ends when
		# radio() said it would
		for i in [2, 4, 6]:
			var len_i: float = events[i][3]
			if float(events[i + 1][2]) - float(events[i][2]) < len_i - 0.05:
				problems.append("radio call v%d ended early" % events[i][1])
			if i > 2 and float(events[i][2]) < float(events[i - 1][2]) + Sfx.RADIO_GAP - 0.05:
				problems.append("radio call v%d started before the last one was over" % events[i][1])
		var predicted: float = r[4]
		var actual: float = float(events[7][2]) - c0
		print("radio: the last call ended %.2f s after the calls (radio() said %.2f s)" % [actual, predicted])
		if absf(actual - predicted) > 0.3:
			problems.append("radio() said the last call ends after %.2f s, it ended after %.2f s" % [predicted, actual])
	if waiting != 3:
		problems.append("radio queue: %d waiting (want 3)" % waiting)
	print("radio over the battle music: output rms %.1f dB loudest (music alone %.1f dB); music ducked %.1f dB"
		% [linear_to_db(loud_rms), linear_to_db(music_rms), ducked])
	if ducked > -3.0:
		problems.append("the music didn't duck under the radio (%.1f dB)" % ducked)
	if cap_n > 0 and loud_rms < music_rms * 1.4:
		problems.append("the radio isn't clearly louder than the music")
	Sfx.radio_started.disconnect(on_start)
	Sfx.radio_finished.disconnect(on_end)
	Sfx.radio_dropped.disconnect(on_drop)
	# stopping the music
	Sfx.music_stop(0.5)
	await _wait(0.8)
	var still := false
	for s: Dictionary in Sfx._m_slots:
		if (s["player"] as AudioStreamPlayer).playing:
			still = true
	if still:
		problems.append("music_stop(0.5) didn't stop the music")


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
