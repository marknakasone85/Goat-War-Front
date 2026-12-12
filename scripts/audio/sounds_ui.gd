extends RefCounted
## 2D sounds for the Sfx autoload (menus, hits, flags, cockpit warnings), all made in code.
## make(name, variant, rate, rng) returns finished samples. lock_tone, locking and missile_warning are loops
## (Sfx keeps them going while the game keeps asking for them).

const S := preload("res://scripts/audio/synth.gd")


static func make(name: String, _v: int, rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match name:
		"ui_click": return ui_click(rate, rng)
		"hit_marker": return hit_marker(rate, rng)
		"kill": return kill(rate, rng)
		"capture": return capture(rate, rng)
		"flag_lost": return flag_lost(rate, rng)
		"ui_buy": return ui_buy(rate, rng)
		"deploy": return deploy(rate, rng)
		"victory": return victory(rate, rng)
		"defeat": return defeat(rate, rng)
		"lock_tone": return lock_tone(rate)
		"locking": return beeps(rate, 0.6, 2, 0.085, 1000.0)
		"missile_warning": return beeps(rate, 0.4, 4, 0.05, 1500.0)
	return PackedFloat32Array()


static func ui_click(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.05, rate)
	b = S.nwave(b, rate, 0.0, 0.4, 0.0002)
	b = S.ring(b, rate, 0.0, 0.5, PackedFloat32Array([2600.0, 1.0, 0.006, 4100.0, 0.5, 0.004]))
	b = S.burst(b, rate, 0.0, 0.2, 0.0001, 0.002, 8000.0, 6000.0, 1000.0, rng)
	return S.finish(b, rate, 0.7)


## A tiny tick when your shot hits.
static func hit_marker(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.06, rate)
	b = S.ring(b, rate, 0.0, 0.6, PackedFloat32Array([3400.0, 1.0, 0.012, 5300.0, 0.4, 0.008]))
	b = S.nwave(b, rate, 0.0, 0.4, 0.00015)
	b = S.burst(b, rate, 0.0, 0.3, 0.0001, 0.002, 12000.0, 9000.0, 2000.0, rng)
	return S.finish(b, rate, 0.7)


## Kill confirmed: a punchy thunk and a bright two-note ding.
static func kill(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.6, rate)
	b = S.thump(b, rate, 0.0, 0.5, 140.0, 70.0, 0.02, 0.001, 0.05)
	b = S.burst(b, rate, 0.0, 0.25, 0.0002, 0.006, 6000.0, 3000.0, 500.0, rng)
	b = bell(b, rate, 0.0, 1318.5, 0.45, 0.22)
	b = bell(b, rate, 0.07, 1975.5, 0.5, 0.3)
	return S.finish(b, rate, 0.8)


## Flag captured: a rising bright arpeggio (C E G C).
static func capture(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.3, rate)
	var notes := [523.25, 659.25, 783.99, 1046.5]
	for i in notes.size():
		b = bell(b, rate, 0.09 * i, notes[i], 0.5, 0.6 if i == 3 else 0.3)
		b = brass(b, rate, 0.09 * i, 0.5 if i == 3 else 0.12, 0.25, notes[i] * 0.5, 0.02, 0.1, 0.0)
	b = S.band(b, rate, 0.27, 0.8, 0.04, 6000.0, 7000.0, 2.0, 0.05, 0.6, rng)
	return S.finish(b, rate, 0.8)


## Flag lost: a falling, darker G - E flat - C.
static func flag_lost(rate: int, _rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.3, rate)
	var notes := [392.0, 311.13, 261.63]
	for i in notes.size():
		var long := i == 2
		b = brass(b, rate, 0.15 * i, 0.7 if long else 0.16, 0.45, notes[i], 0.02, 0.25 if long else 0.06, 0.0, 0.5)
		b = S.ring(b, rate, 0.15 * i, 0.25, PackedFloat32Array([notes[i], 1.0, 0.3, notes[i] * 3.0, 0.3, 0.15]))
	b = S.thump(b, rate, 0.3, 0.4, 90.0, 60.0, 0.05, 0.005, 0.2)
	return S.finish(b, rate, 0.8)


## Coins: two quick bright clinks with a shimmer.
static func ui_buy(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.6, rate)
	for i in 2:
		var f := 1975.5 if i == 0 else 2637.0
		b = S.ring(b, rate, 0.08 * i, 0.4, PackedFloat32Array([f, 1.0, 0.18, f * 2.76, 0.4, 0.1, f * 5.4, 0.2, 0.05]))
		b = S.burst(b, rate, 0.08 * i, 0.15, 0.0001, 0.002, 9000.0, 7000.0, 2000.0, rng)
	b = S.crackle(b, rate, 0.12, 0.25, 0.05, 6, 0.002, 9000.0, rng)
	return S.finish(b, rate, 0.75)


## Deploy: a rising whoosh and a radio chirp.
static func deploy(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.9, rate)
	b = S.band(b, rate, 0.0, 0.5, 0.5, 400.0, 2500.0, 0.8, 0.35, 0.15, rng)
	b = S.tone(b, rate, 0.5, 0.06, 0.25, 1200.0, 1200.0, 0.004, 0.004, 0.0, 0.3)
	b = S.tone(b, rate, 0.6, 0.08, 0.25, 1600.0, 1600.0, 0.004, 0.004, 0.0, 0.3)
	b = S.thump(b, rate, 0.5, 0.4, 100.0, 60.0, 0.03, 0.002, 0.08)
	return S.finish(b, rate, 0.8)


## Victory: a short brass fanfare (G C E, then a held G major chord) with a timpani hit.
static func victory(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.6, rate)
	var g4 := 392.0
	var c5 := 523.25
	var e5 := 659.25
	var g5 := 783.99
	b = brass(b, rate, 0.0, 0.14, 0.5, g4, 0.015, 0.04, 0.0)
	b = brass(b, rate, 0.16, 0.14, 0.5, c5, 0.015, 0.04, 0.0)
	b = brass(b, rate, 0.32, 0.14, 0.5, e5, 0.015, 0.04, 0.0)
	b = brass(b, rate, 0.48, 1.8, 0.55, g5, 0.02, 0.5, 0.006)
	b = brass(b, rate, 0.48, 1.8, 0.35, e5, 0.03, 0.5, 0.005)
	b = brass(b, rate, 0.48, 1.8, 0.35, c5, 0.03, 0.5, 0.005)
	b = brass(b, rate, 0.48, 1.8, 0.3, g4 * 0.5, 0.04, 0.5, 0.0)
	b = S.thump(b, rate, 0.48, 0.6, 95.0, 75.0, 0.1, 0.003, 0.35)
	b = S.burst(b, rate, 0.48, 0.15, 0.002, 0.08, 1200.0, 500.0, 60.0, rng)
	return S.finish(b, rate, 0.85)


## Defeat: slow falling brass (G F E flat ... C) with a low drum.
static func defeat(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.8, rate)
	var notes := [392.0, 349.23, 311.13, 261.63]
	for i in notes.size():
		var last := i == 3
		b = brass(b, rate, 0.35 * i, 1.5 if last else 0.32, 0.45, notes[i], 0.04, 0.6 if last else 0.08, 0.004, 0.55)
	b = brass(b, rate, 1.05, 1.5, 0.3, 155.56, 0.06, 0.6, 0.0, 0.5)
	b = S.thump(b, rate, 1.05, 0.6, 70.0, 50.0, 0.1, 0.005, 0.5)
	b = S.burst(b, rate, 1.05, 0.12, 0.003, 0.1, 800.0, 300.0, 40.0, rng)
	return S.finish(b, rate, 0.85)


## The steady tone of a locked missile: a slightly buzzy 1.4 kHz tone (loop of whole cycles).
static func lock_tone(rate: int) -> PackedFloat32Array:
	var b := S.make(0.5, rate)
	b = S.sine_loop(b, rate, 1400.0, 1.0, 0.0, 0.22)
	b = S.sine_loop(b, rate, 7000.0, 0.06)
	return S.finish_loop(b, 0.6)


## Beeps in a loop: `count` beeps of `on` seconds evenly spaced over `sec` seconds (with tiny fades, no clicks).
static func beeps(rate: int, sec: float, count: int, on: float, f: float) -> PackedFloat32Array:
	var b := S.make(sec, rate)
	var n := b.size()
	var ff := S.fit(f, n, rate)
	for i in count:
		b = S.tone(b, rate, sec * i / count, on, 1.0, ff, ff, 0.004, 0.006, 0.0, 0.25)
	return S.finish_loop(b, 0.6)


## A bell-like ding: harmonic-ish partials that ring and fade.
static func bell(b: PackedFloat32Array, rate: int, at: float, f: float, gain: float, tau: float) -> PackedFloat32Array:
	return S.ring(b, rate, at, gain, PackedFloat32Array([f, 1.0, tau, f * 2.0, 0.5, tau * 0.6, f * 3.0, 0.25,
		tau * 0.4, f * 4.2, 0.12, tau * 0.3]))


## A brass note: six harmonics (built with the Chebyshev recurrence, so only one cos() per sample),
## a quick swell, a slight droop, vibrato on long notes and a release. dark > 0 takes away brightness.
static func brass(b: PackedFloat32Array, rate: int, at: float, dur: float, gain: float, f: float, attack: float,
		release: float, vib: float, dark: float = 0.0) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var count := mini(int((dur + release) * rate), b.size() - i0)
	if count <= 0:
		return b
	var w := TAU * f / rate
	var vw := TAU * 5.5 / rate
	var na := maxi(1, int(attack * rate))
	var nd := int(dur * rate)
	var nr := maxi(1, int(release * rate))
	var a2 := 0.75 * (1.0 - dark)
	var a3 := 0.6 * (1.0 - dark)
	var a4 := 0.45 * (1.0 - dark) * (1.0 - dark)
	var a5 := 0.3 * (1.0 - dark) * (1.0 - dark)
	var a6 := 0.2 * (1.0 - dark) * (1.0 - dark)
	var norm := gain / (1.0 + a2 + a3 + a4 + a5 + a6)
	var ph := 0.0
	var vp := 0.0
	for k in count:
		vp += vw
		var vib_amt := 0.0
		if k > na * 6:
			vib_amt = vib
		ph += w * (1.0 + vib_amt * sin(vp))
		var e := 1.0
		if k < na:
			e = float(k) / na
		elif k < nd:
			e = 1.0 - 0.25 * float(k - na) / maxf(1.0, nd - na)
		else:
			e = 0.75 * (1.0 - float(k - nd) / nr)
		var c := cos(ph)
		var t2 := 2.0 * c * c - 1.0
		var t3 := 2.0 * c * t2 - c
		var t4 := 2.0 * c * t3 - t2
		var t5 := 2.0 * c * t4 - t3
		var t6 := 2.0 * c * t5 - t4
		b[i0 + k] += norm * e * (c + a2 * t2 + a3 * t3 + a4 * t4 + a5 * t5 + a6 * t6)
	return b
