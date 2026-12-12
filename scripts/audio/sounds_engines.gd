extends RefCounted
## Engine loops for Sfx.engine(kind), all made in code. Each kind is a few seamless loops ("layers") that
## engine_voice.gd cross-fades and re-pitches with rpm and load.
## Combustion engines are trains of firing pulses (a low resonant thump and a burst of noise per cylinder firing,
## slightly uneven like a real engine), shaped by the exhaust's resonance. Everything is rendered "around the loop"
## (pulses and filters wrap past the end), so the loops have no seam at all.

const S := preload("res://scripts/audio/synth.gd")
const RATE := 22050

## Per kind: unit size (m), max distance (m), far filter cutoff (Hz), player volume (dB) and its layers:
## [layer, dB, weight, a, b, pitch at rpm 0, pitch at rpm 1, extra dB at full load]
## weight: "low" fades out as rpm goes a..b, "high" fades in over a..b, "on" always, "ramp" gain a at rpm 0 to b at 1,
## "load" fades in as load goes a..b (and grows with rpm), "loadrpm" needs load and some rpm (turret strain).
const KINDS := {
	"tank": {"unit": 22.0, "max": 1500.0, "cut": 2500.0, "db": -8.0, "layers": [
		["idle", -3.0, "low", 0.1, 0.75, 0.8, 1.7, 3.0],
		["high", 0.0, "high", 0.1, 0.85, 0.65, 1.2, 3.0],
		["tracks", -3.0, "high", 0.04, 0.5, 0.6, 1.45, 2.0],
		["grit", -6.0, "load", 0.0, 1.0, 0.8, 1.3, 0.0]]},
	"wheeled": {"unit": 16.0, "max": 1000.0, "cut": 3000.0, "db": -9.0, "layers": [
		["idle", -3.0, "low", 0.1, 0.7, 0.8, 1.8, 3.0],
		["high", 0.0, "high", 0.1, 0.85, 0.65, 1.25, 3.0],
		["road", -6.0, "high", 0.05, 0.7, 0.7, 1.3, 1.0],
		["grit", -7.0, "load", 0.0, 1.0, 0.8, 1.3, 0.0]]},
	"jeep": {"unit": 10.0, "max": 700.0, "cut": 3500.0, "db": -10.0, "layers": [
		["idle", -3.0, "low", 0.1, 0.7, 0.8, 1.9, 3.0],
		["high", 0.0, "high", 0.1, 0.85, 0.6, 1.3, 3.0],
		["road", -8.0, "high", 0.05, 0.7, 0.7, 1.3, 1.0],
		["grit", -7.0, "load", 0.0, 1.0, 0.8, 1.4, 0.0]]},
	"heli": {"unit": 40.0, "max": 2500.0, "cut": 2500.0, "db": -6.0, "layers": [
		["rotor", 0.0, "on", 0.0, 1.0, 0.94, 1.06, 2.0],
		["slap", -3.0, "load", 0.2, 1.0, 0.94, 1.06, 0.0],
		["turbine", -7.0, "ramp", 0.6, 1.0, 0.85, 1.15, 1.0]]},
	"jet": {"unit": 60.0, "max": 4000.0, "cut": 2000.0, "db": -5.0, "layers": [
		["roar", 0.0, "ramp", 0.35, 1.0, 0.7, 1.15, 0.0],
		["whine", -4.0, "ramp", 0.6, 1.0, 0.6, 1.25, 0.0],
		["burner", -2.0, "load", 0.3, 1.0, 0.8, 1.2, 0.0]]},
	"turret": {"unit": 3.0, "max": 60.0, "cut": 5000.0, "db": -14.0, "layers": [
		["motor", 0.0, "high", 0.02, 0.3, 0.6, 1.4, 2.0],
		["strain", -6.0, "loadrpm", 0.0, 1.0, 0.8, 1.2, 0.0]]},
}


## One layer of one engine kind: a seamless loop at RATE.
static func make_layer(kind: String, layer: String, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match kind + "/" + layer:
		"tank/idle": return combustion(rng, 1.5, 36.0, [1.0, 0.8, 1.1, 0.9, 1.05, 0.75, 1.0, 0.85, 1.15, 0.8, 0.95, 0.9],
			[95.0, 60.0, 0.018], 900.0, 0.5, 140.0, 1100.0, 0.25, 180.0, 1470.0, 0.03, 1.6)
		"tank/high": return combustion(rng, 1.5, 105.0, [1.0, 0.85, 0.95, 0.9, 1.05, 0.8],
			[170.0, 110.0, 0.008], 2000.0, 0.6, 260.0, 2200.0, 0.5, 1600.0, 2210.0, 0.08, 2.0)
		"tank/tracks": return tracks(rng)
		"tank/grit": return grit(rng, 1.5, 52.0, 1200.0, 3.0)
		"wheeled/idle": return combustion(rng, 1.5, 34.0, [1.0, 0.85, 1.1, 0.9, 1.0, 0.8],
			[80.0, 55.0, 0.015], 800.0, 0.45, 120.0, 1400.0, 0.2, 160.0, 0.0, 0.0, 1.8, 0.15)
		"wheeled/high": return combustion(rng, 1.5, 95.0, [1.0, 0.85, 0.95, 0.9, 1.05, 0.8],
			[150.0, 100.0, 0.007], 1800.0, 0.6, 220.0, 2000.0, 0.45, 1400.0, 3100.0, 0.03, 2.0, 0.1)
		"wheeled/road", "jeep/road": return road(rng, kind == "jeep")
		"wheeled/grit": return grit(rng, 1.5, 47.0, 1300.0, 2.6)
		"jeep/idle": return combustion(rng, 1.2, 27.0, [1.0, 0.9, 1.05, 0.85],
			[120.0, 80.0, 0.012], 1200.0, 0.45, 180.0, 1800.0, 0.15, 200.0, 0.0, 0.0, 1.5)
		"jeep/high": return combustion(rng, 1.2, 150.0, [1.0, 0.9, 1.05, 0.85],
			[260.0, 180.0, 0.005], 3000.0, 0.55, 360.0, 3500.0, 0.35, 2000.0, 0.0, 0.0, 2.2)
		"jeep/grit": return grit(rng, 1.2, 75.0, 2000.0, 2.4)
		"heli/rotor": return rotor(rng, false)
		"heli/slap": return rotor(rng, true)
		"heli/turbine": return turbine(rng)
		"jet/roar": return jet_roar(rng)
		"jet/whine": return jet_whine(rng)
		"jet/burner": return jet_burner(rng)
		"turret/motor": return turret_motor(rng, false)
		"turret/strain": return turret_motor(rng, true)
	return S.make(0.1, RATE)


## A train of firing pulses around a loop of `sec` seconds at `fire` Hz (rounded so the loop holds whole firings).
## pattern = loudness of each cylinder in turn; th = [thump f0, f1, tau]; nlp/ng = the noise grain's brightness and
## level; res = exhaust resonance (Hz); lp = final low-pass; rumble/rlp = a low noise bed; whine/wg = a turbine
## tone (0 = none); drv = soft clip; knock = diesel injector ticks.
static func combustion(rng: RandomNumberGenerator, sec: float, fire: float, pattern: Array, th: Array, nlp: float,
		ng: float, res: float, lp: float, rumble: float, rlp: float, whine: float, wg: float, drv: float,
		knock: float = 0.0) -> PackedFloat32Array:
	var b := S.make(sec, RATE)
	var n := b.size()
	var count := maxi(1, roundi(fire * n / RATE))
	var period := float(n) / count
	var shapes: Array[PackedFloat32Array] = []
	for i in 3:
		var p := S.make(maxf(0.04, float(th[2]) * 5.0), RATE)
		var k := rng.randf_range(0.92, 1.08)
		p = S.thump(p, RATE, 0.0, 1.0, th[0] * k, th[1] * k, float(th[2]) * 0.5, 0.0015, th[2])
		p = S.burst(p, RATE, 0.0, ng, 0.0008, float(th[2]) * 0.45, nlp * k, nlp * 0.5, 40.0, rng)
		if knock > 0.0:
			p = S.burst(p, RATE, 0.002, knock, 0.0001, 0.0015, 7000.0, 5000.0, 2000.0, rng)
		shapes.append(p)
	for i in count:
		var pos := int(i * period + rng.randf_range(-0.04, 0.04) * period)
		var a: float = pattern[i % pattern.size()] * rng.randf_range(0.9, 1.1)
		b = S.add_wrapped(b, shapes[rng.randi() % shapes.size()], pos, a)
	if rumble > 0.0:
		var nb := S.noise_loop(n, rng)
		nb = S.lowpass_loop(nb, RATE, rlp, 2)
		nb = S.am_loop(nb, RATE, fire * 0.5, 0.5)
		nb = S.finish_loop(nb, 1.0)
		b = S.finish_loop(b, 1.0)
		b = S.mix(b, nb, RATE, 0.0, rumble)
	b = S.resonate_loop(b, RATE, res, 2.0, 0.8)
	b = S.lowpass_loop(b, RATE, lp)
	if whine > 0.0:
		b = S.finish_loop(b, 1.0)
		b = S.sine_loop(b, RATE, whine, wg, 0.3, 0.0, 0.3, 0.004)
	b = S.drive(b, drv)
	return S.finish_loop(b, 0.8)


## Track clatter: links slapping the wheels (~13 a second, every 4th from the sprocket louder), a rattle and squeal.
static func tracks(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.5, RATE)
	var n := b.size()
	var count := 20
	var period := float(n) / count
	var shapes: Array[PackedFloat32Array] = []
	for i in 4:
		var p := S.make(0.07, RATE)
		var f := rng.randf_range(900.0, 2600.0)
		p = S.ring(p, RATE, 0.0, 0.6, PackedFloat32Array([f, 1.0, rng.randf_range(0.015, 0.03), f * 1.62, 0.6, 0.015,
			f * 2.7, 0.35, 0.01]))
		p = S.thump(p, RATE, 0.0, 0.8, 140.0, 90.0, 0.01, 0.001, 0.012)
		p = S.burst(p, RATE, 0.0, 0.5, 0.0002, 0.004, 5000.0, 3000.0, 400.0, rng)
		shapes.append(p)
	for i in count:
		var pos := int(i * period + rng.randf_range(-0.06, 0.06) * period)
		var a := (1.4 if i % 4 == 0 else 1.0) * rng.randf_range(0.7, 1.1)
		b = S.add_wrapped(b, shapes[rng.randi() % shapes.size()], pos, a)
	b = S.finish_loop(b, 1.0)
	var r := S.noise_loop(n, rng)
	r = S.lowpass_loop(r, RATE, 3000.0)
	r = S.highpass_loop(r, RATE, 600.0)
	r = S.am_loop(r, RATE, 26.7, 0.8)
	r = S.finish_loop(r, 1.0)
	b = S.mix(b, r, RATE, 0.0, 0.3)
	var sq := S.noise_loop(n, rng)
	sq = S.resonate_loop(sq, RATE, 2800.0, 12.0, 6.0)
	sq = S.highpass_loop(sq, RATE, 1500.0)
	sq = S.am_loop(sq, RATE, 1.33, 0.9)
	sq = S.finish_loop(sq, 1.0)
	b = S.mix(b, sq, RATE, 0.0, 0.12)
	b = S.lowpass_loop(b, RATE, 6000.0)
	return S.finish_loop(b, 0.8)


## Strain and grit under load: dark noise throbbing at the firing rate, squashed hard.
static func grit(rng: RandomNumberGenerator, sec: float, throb: float, lp: float, drv: float) -> PackedFloat32Array:
	var b := S.noise_loop(int(sec * RATE), rng)
	b = S.lowpass_loop(b, RATE, lp, 2)
	b = S.am_loop(b, RATE, throb, 0.7)
	b = S.drive(b, drv)
	b = S.highpass_loop(b, RATE, 80.0)
	return S.finish_loop(b, 0.8)


## Tyres on the road: a low rumble and a little hiss.
static func road(rng: RandomNumberGenerator, light: bool) -> PackedFloat32Array:
	var n := int(1.5 * RATE)
	var b := S.noise_loop(n, rng)
	b = S.lowpass_loop(b, RATE, 330.0 if light else 250.0, 2)
	b = S.highpass_loop(b, RATE, 40.0)
	b = S.finish_loop(b, 1.0)
	var h := S.noise_loop(n, rng)
	h = S.highpass_loop(h, RATE, 1500.0)
	h = S.lowpass_loop(h, RATE, 4000.0)
	h = S.finish_loop(h, 1.0)
	b = S.mix(b, h, RATE, 0.0, 0.15)
	b = S.am_loop(b, RATE, 7.0, 0.2)
	return S.finish_loop(b, 0.8)


## The main rotor: a "whop" each time a blade passes (~18.7 a second for four blades), a low drone and swish.
## slap = true: the sharp crack of the blades under heavy load (blade slap), at exactly the same times,
## so the two layers stay together.
static func rotor(rng: RandomNumberGenerator, slap: bool) -> PackedFloat32Array:
	var b := S.make(1.5, RATE)
	var n := b.size()
	var count := 28
	var period := float(n) / count
	var pattern := [1.0, 0.85, 0.95, 0.8]
	var r2 := RandomNumberGenerator.new()
	r2.seed = 4711          # the same blade timing for both layers
	for i in count:
		var pos := int(i * period + r2.randf_range(-0.01, 0.01) * period)
		var a: float = pattern[i % 4] * r2.randf_range(0.93, 1.07)
		var p := S.make(0.09, RATE)
		if slap:
			p = S.nwave(p, RATE, 0.0, 0.5, 0.0015)
			p = S.burst(p, RATE, 0.0, 1.0, 0.0005, 0.006, 4000.0, 2500.0, 800.0, rng)
			p = S.thump(p, RATE, 0.0, 0.5, 180.0, 120.0, 0.005, 0.001, 0.01)
		else:
			p = S.burst(p, RATE, 0.0, 1.0, 0.004, 0.02, 600.0, 350.0, 120.0, rng)
			p = S.thump(p, RATE, 0.0, 0.9, 70.0, 55.0, 0.02, 0.003, 0.03)
		b = S.add_wrapped(b, p, pos, a)
	b = S.finish_loop(b, 1.0)
	if not slap:
		var d := S.noise_loop(n, rng)
		d = S.lowpass_loop(d, RATE, 150.0, 2)
		d = S.finish_loop(d, 1.0)
		b = S.mix(b, d, RATE, 0.0, 0.2)
		var sw := S.noise_loop(n, rng)
		sw = S.lowpass_loop(sw, RATE, 900.0)
		sw = S.highpass_loop(sw, RATE, 200.0)
		sw = S.am_loop(sw, RATE, 18.67, 0.9, PI)
		sw = S.finish_loop(sw, 1.0)
		b = S.mix(b, sw, RATE, 0.0, 0.15)
		b = S.resonate_loop(b, RATE, 90.0, 1.5, 0.6)
		b = S.am_loop(b, RATE, 18.67, 0.55, PI * 0.5)     # everything beats with the blades: whop-whop
	b = S.drive(b, 1.4)
	return S.finish_loop(b, 0.8)


## The helicopter's turbine whine and hiss, with the tail rotor's buzz.
static func turbine(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.5, RATE)
	var n := b.size()
	b = S.sine_loop(b, RATE, 1650.0, 0.4, 0.0, 0.0, 0.4, 0.003)
	b = S.sine_loop(b, RATE, 3300.0, 0.15, 0.0, 0.0, 0.25, 0.002)
	var h := S.noise_loop(n, rng)
	h = S.highpass_loop(h, RATE, 3000.0)
	h = S.lowpass_loop(h, RATE, 7000.0)
	h = S.finish_loop(h, 1.0)
	b = S.mix(b, h, RATE, 0.0, 0.3)
	var t := S.noise_loop(n, rng)
	t = S.lowpass_loop(t, RATE, 800.0, 2)
	t = S.am_loop(t, RATE, 95.0, 0.9)
	t = S.finish_loop(t, 1.0)
	b = S.mix(b, t, RATE, 0.0, 0.4)
	return S.finish_loop(b, 0.8)


## The jet's roar: dark broadband noise with slow turbulence.
static func jet_roar(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(2.0 * RATE)
	var b := S.noise_loop(n, rng)
	b = S.lowpass_loop(b, RATE, 1200.0, 2)
	b = S.resonate_loop(b, RATE, 300.0, 0.8, 0.5)
	b = S.finish_loop(b, 1.0)
	var lo := S.noise_loop(n, rng)
	lo = S.lowpass_loop(lo, RATE, 120.0, 2)
	lo = S.finish_loop(lo, 1.0)
	b = S.mix(b, lo, RATE, 0.0, 0.5)
	b = S.am_loop(b, RATE, 1.5, 0.15)
	b = S.am_loop(b, RATE, 3.5, 0.1, 1.0)
	return S.finish_loop(b, 0.8)


## The jet's whine: compressor tones, a buzz-saw of fan-blade harmonics and a hiss.
static func jet_whine(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.0, RATE)
	var n := b.size()
	b = S.sine_loop(b, RATE, 2900.0, 0.3, 0.0, 0.0, 0.25, 0.003)
	b = S.sine_loop(b, RATE, 4350.0, 0.15, 0.0, 0.0, 0.4, 0.002)
	for k in range(6, 15):
		b = S.sine_loop(b, RATE, 180.0 * k, rng.randf_range(0.02, 0.06))
	var h := S.noise_loop(n, rng)
	h = S.highpass_loop(h, RATE, 3000.0)
	h = S.finish_loop(h, 1.0)
	b = S.mix(b, h, RATE, 0.0, 0.2)
	return S.finish_loop(b, 0.8)


## Afterburner: a deep crackling roar.
static func jet_burner(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(2.0 * RATE)
	var b := S.noise_loop(n, rng)
	b = S.lowpass_loop(b, RATE, 500.0, 2)
	b = S.finish_loop(b, 1.0)
	var c := S.make(2.0, RATE)
	c = S.crackle(c, RATE, 0.0, 1.98, 1.0, 220, 0.002, 3000.0, rng, 0.0)
	c = S.finish_loop(c, 1.0)
	b = S.mix(b, c, RATE, 0.0, 0.5)
	b = S.drive(b, 2.5)
	return S.finish_loop(b, 0.8)


## An electric turret motor: a whine with harmonics, gear mesh and brush noise.
## strain = true: the lower, grinding sound of the motor working hard.
static func turret_motor(rng: RandomNumberGenerator, strain: bool) -> PackedFloat32Array:
	var b := S.make(1.0, RATE)
	var n := b.size()
	if strain:
		b = S.sine_loop(b, RATE, 140.0, 0.4, 0.5, 0.4)
		var g := S.noise_loop(n, rng)
		g = S.lowpass_loop(g, RATE, 1500.0)
		g = S.am_loop(g, RATE, 23.0, 0.8)
		g = S.finish_loop(g, 1.0)
		b = S.mix(b, g, RATE, 0.0, 0.3)
		b = S.drive(b, 2.0)
	else:
		b = S.sine_loop(b, RATE, 210.0, 0.5, 0.35, 0.2)
		b = S.sine_loop(b, RATE, 1260.0, 0.15)
		b = S.sine_loop(b, RATE, 2520.0, 0.05)
		var h := S.noise_loop(n, rng)
		h = S.highpass_loop(h, RATE, 2000.0)
		h = S.lowpass_loop(h, RATE, 6000.0)
		h = S.finish_loop(h, 1.0)
		b = S.mix(b, h, RATE, 0.0, 0.06)
		b = S.am_loop(b, RATE, 35.0, 0.15)
	return S.finish_loop(b, 0.8)
