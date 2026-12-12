extends AudioStreamPlayer3D
## A looping engine made by Sfx.engine(kind): several seamless layers (idle, high revs, tracks, grit ...) played
## together through an AudioStreamPolyphonic, cross-faded and re-pitched from rpm and load.
## The game adds it to the vehicle, calls play(), and calls Sfx.set_engine(player, rpm, load) whenever it likes
## (every frame is fine). Changes are smoothed here, so jumps in rpm don't click.

const SMOOTH := 0.1          # seconds to follow a change in rpm or load

var kind := ""
var layers: Array = []       # AudioStreamWAV loops
var spec: Array = []         # per layer: [layer, dB, weight, a, b, pitch at rpm 0, pitch at rpm 1, dB at full load]
var target_rpm := 0.0
var target_load := 0.0
var rpm := 0.0
var work := 0.0
var _pb: AudioStreamPlaybackPolyphonic = null
var _ids := PackedInt64Array()


func setup(engine_kind: String, loops: Array, layer_spec: Array) -> void:
	kind = engine_kind
	layers = loops
	spec = layer_spec
	var poly := AudioStreamPolyphonic.new()
	poly.polyphony = maxi(1, layers.size())
	stream = poly


func set_rpm_load(new_rpm: float, new_load: float) -> void:
	target_rpm = clampf(new_rpm, 0.0, 1.0) if not is_nan(new_rpm) else 0.0
	target_load = clampf(new_load, 0.0, 1.0) if not is_nan(new_load) else 0.0
	if _pb == null:        # not started yet: start from where the game says, not from idle
		rpm = target_rpm
		work = target_load


func _process(delta: float) -> void:
	if layers.is_empty() or not playing or not has_stream_playback():
		return
	var k := 1.0 - exp(-delta / SMOOTH)
	rpm += (target_rpm - rpm) * k
	work += (target_load - work) * k
	var pb := get_stream_playback() as AudioStreamPlaybackPolyphonic
	if pb == null:
		return
	if pb != _pb:
		_start(pb)
		return
	for i in _ids.size():
		var vp := _level(i)
		pb.set_stream_volume(_ids[i], vp.x)
		pb.set_stream_pitch_scale(_ids[i], vp.y)


## A new playback (after play()): start every layer at the same random point, so engines don't play in step
## and layers made to match (the rotor and its blade slap) stay together.
func _start(pb: AudioStreamPlaybackPolyphonic) -> void:
	_pb = pb
	_ids.clear()
	var frac := randf() * 0.95
	for i in layers.size():
		var w: AudioStreamWAV = layers[i]
		var vp := _level(i)
		_ids.append(pb.play_stream(w, frac * w.get_length(), vp.x, vp.y))


## (volume dB, pitch) of layer i at the current rpm and load.
func _level(i: int) -> Vector2:
	var s: Array = spec[i]
	var a: float = s[3]
	var b: float = s[4]
	var w := 1.0
	match str(s[2]):
		"low":
			w = sqrt(1.0 - smoothstep(a, b, rpm))
		"high":
			w = sqrt(smoothstep(a, b, rpm))
		"ramp":
			w = lerpf(a, b, rpm)
		"load":
			w = smoothstep(a, b, work) * (0.4 + 0.6 * rpm)
		"loadrpm":
			w = smoothstep(a, b, work) * smoothstep(0.02, 0.3, rpm)
	var db: float = float(s[1]) + float(s[7]) * work
	var vol := -80.0 if w < 0.001 else db + linear_to_db(w)
	return Vector2(vol, lerpf(s[5], s[6], rpm))
