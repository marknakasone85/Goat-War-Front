extends RefCounted
## The happy little farm tune of the opening (intro.gd), before the goats spoil it: a plucked melody over an oom-pah bass,
## in G major, made in code (plucked strings, Karplus-Strong). An original tune. make() takes about half a second: call it
## on a worker thread.

const RATE := 22050
const BEAT := 0.27               # seconds
## [note (semitones over G3, -99 = rest), beats]
const TUNE := [[12, 1], [16, 1], [19, 1], [16, 1], [21, 1], [19, 1], [16, 2],
	[17, 1], [14, 1], [12, 1], [11, 1], [12, 2], [7, 2],
	[12, 1], [16, 1], [19, 1], [24, 1], [23, 1], [21, 1], [19, 2],
	[17, 1], [19, 1], [16, 1], [14, 1], [12, 3], [-99, 1],
	[21, 1], [21, 1], [19, 1], [16, 1], [17, 1], [19, 1], [16, 2]]
const BASS := [0, 7, 0, 7, 5, 7, 0, 7, 0, 7, 2, 7, 5, 7, 0, 7, 5, 0, 7, 0]          # one note every two beats


static func make() -> AudioStreamWAV:
	var beats := 0.0
	for n: Array in TUNE:
		beats += float(n[1])
	var out := PackedFloat32Array()
	out.resize(int((beats * BEAT + 1.0) * RATE))
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var t := 0.0
	for n: Array in TUNE:
		if int(n[0]) > -90:
			_pluck(out, t, 196.0 * pow(2.0, float(n[0]) / 12.0), 0.8, 0.34, 0.9965, rng)
		t += float(n[1]) * BEAT
	t = 0.0
	for i in BASS.size():
		if t > beats * BEAT - 0.1:
			break
		_pluck(out, t, 98.0 * pow(2.0, float(BASS[i]) / 12.0), 0.5, 0.4, 0.993, rng)
		for c: int in [12, 16, 19]:          # the "pah": a soft chord off the beat
			_pluck(out, t + BEAT, 196.0 * pow(2.0, float(int(BASS[i]) % 12 + c - 12) / 12.0), 0.22, 0.1, 0.985, rng)
		t += BEAT * 2.0
	var data := PackedByteArray()
	data.resize(out.size() * 2)
	for i in out.size():
		data.encode_s16(i * 2, int(clampf(out[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w


static func _pluck(out: PackedFloat32Array, at: float, hz: float, secs: float, vol: float, keep: float, rng: RandomNumberGenerator) -> void:
	var n := maxi(2, int(round(RATE / hz)))
	var ring := PackedFloat32Array()
	ring.resize(n)
	var last := 0.0
	for i in n:
		last = lerpf(last, rng.randf_range(-1.0, 1.0), 0.6)
		ring[i] = last
	var s0 := int(at * RATE)
	var total := mini(int(secs * RATE), out.size() - s0)
	var k := 0
	for i in total:
		var v := ring[k]
		var k2 := k + 1 if k + 1 < n else 0
		ring[k] = (v + ring[k2]) * 0.5 * keep
		var fade := minf(1.0, float(total - i) / 800.0)
		out[s0 + i] += v * vol * fade
		k = k2
