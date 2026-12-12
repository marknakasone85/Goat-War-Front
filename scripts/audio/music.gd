extends RefCounted
## Music for the Sfx autoload, made in code like every other sound (no files, nothing downloaded, all original).
## Both pieces are in D minor, so the stings fit over either of them.
##   "menu"    80 BPM, 16 bars (48 s): a low drone, string pad and cellos, slow snare rolls, timpani, a horn tune.
##   "battle" 100 BPM, 16 bars (38.4 s) in four layers of exactly the same length that start together and are faded
##            by intensity (battle_mix): "bed" (drone, distant rumble, ticking clock), "pulse" (low string ostinato,
##            bass, soft pad), "drums" (war drums, snare, cymbals), "brass" (stabs, then a low brass call).
##   stings   "victory", "defeat", "capture": one-shots played over the music.
## Each piece / layer is made of "stems" (one part each; Sfx builds them as separate jobs on worker threads) and
## finish() adds them up, removes the DC and sets the level by RMS (so the layers keep their designed balance;
## a soft knee keeps every peak under 1).
## Loops have no seam: notes that run past the end carry on at the start (wrapped writes, S.add_wrapped), filters
## run round the loop twice (synth.gd *_loop), and the drones hold whole cycles.

const S := preload("res://scripts/audio/synth.gd")
const RATE := 22050
const BARS := 16
const LEAD := 64

## key -> [bpm (0 = a one-shot), stems, level]: level = RMS in dBFS for loops, the peak for stings.
const KEYS := {
	"menu/main": [80.0, ["m_strings_a", "m_strings_b", "m_cellos", "m_drone", "m_horns", "m_drums"], -17.0],
	"battle/bed": [100.0, ["b_drone", "b_rumble", "b_ticks"], -23.0],
	"battle/pulse": [100.0, ["b_ostinato", "b_bass", "b_pad"], -20.0],
	"battle/drums": [100.0, ["b_taiko", "b_snare"], -18.0],
	"battle/brass": [100.0, ["b_stabs", "b_call"], -19.0],
	"sting/victory": [0.0, ["s_victory"], 0.85],
	"sting/defeat": [0.0, ["s_defeat"], 0.85],
	"sting/capture": [0.0, ["s_capture"], 0.85],
}
## The level of each stem (RMS over the whole loop, dBFS) before they are added up: the mix inside a layer.
## A part that only plays in half the loop reads about 3 dB lower than it sounds.
const STEM_DB := {
	"m_strings_a": -23.0, "m_strings_b": -23.0, "m_cellos": -22.0, "m_drone": -28.0, "m_horns": -19.5,
	"m_drums": -26.0,
	"b_drone": -24.0, "b_rumble": -30.0, "b_ticks": -29.0,
	"b_ostinato": -21.0, "b_bass": -24.0, "b_pad": -26.0,
	"b_taiko": -20.0, "b_snare": -25.0,
	"b_stabs": -22.0, "b_call": -21.5,
}
## The layers of each piece, in the order of battle_mix().
const PIECES := {"menu": ["menu/main"], "battle": ["battle/bed", "battle/pulse", "battle/drums", "battle/brass"]}
const STINGS := ["victory", "defeat", "capture"]

## Menu: per 2 bars [bass (MIDI), chord]: Dm Bb F C Dm Gm Bb A.
const MENU_CHORDS := [
	[38, [57, 62, 65]], [34, [58, 62, 65]], [41, [57, 60, 65]], [36, [55, 60, 64]],
	[38, [57, 62, 65]], [43, [55, 58, 62]], [34, [58, 62, 65]], [33, [57, 61, 64]]]
## The horn tune: [beat, beats, MIDI]. Four 4-bar phrases; the last leads back to the first.
const MENU_TUNE := [
	[0, 1, 57], [1, 2, 62], [3, 1, 64], [4, 2, 65], [6, 1, 67], [7, 1, 65],
	[8, 4, 62], [14, 1, 60], [15, 1, 62],
	[16, 3, 69], [19, 1, 67], [20, 2, 65], [22, 1, 64], [23, 1, 65],
	[24, 4, 67], [28, 2, 64], [31, 1, 57],
	[32, 1.5, 62], [33.5, 0.5, 64], [34, 1, 65], [35, 1, 69], [36, 3, 74], [39, 1, 72],
	[40, 2, 70], [42, 1, 69], [43, 1, 67], [44, 3, 62], [47, 1, 65],
	[48, 2, 65], [50, 1, 67], [51, 1, 65], [52, 2, 62], [54, 1, 58], [55, 1, 60],
	[56, 2, 61], [58, 2, 64], [60, 3, 57]]
## A second horn under the tune in the last two phrases.
const MENU_HARMONY := [
	[32, 4, 57], [36, 3, 65], [39, 1, 64], [40, 2, 62], [42, 2, 58], [44, 3, 58], [47, 1, 62],
	[48, 2, 62], [50, 2, 62], [52, 2, 58], [54, 2, 53], [56, 2, 57], [58, 2, 61], [60, 3, 52]]

## Battle: per 2 bars [root (MIDI, octave 3), chord]: Dm Bb Gm A Dm Bb Eb A.
const BATTLE_CHORDS := [
	[50, [57, 62, 65]], [46, [58, 62, 65]], [43, [58, 62, 67]], [45, [57, 61, 64]],
	[50, [57, 62, 65]], [46, [58, 62, 65]], [51, [58, 63, 67]], [45, [57, 61, 64]]]
## The low brass call in bars 9-16: [beat, beats, MIDI].
const BATTLE_CALL := [
	[32, 1.0, 50], [33, 1.5, 57], [34.5, 0.5, 55], [35, 1.0, 53], [36, 2.0, 52], [38, 2.0, 50],
	[40, 1.5, 53], [41.5, 0.5, 55], [42, 1.0, 53], [43, 1.0, 50], [44, 4.0, 46],
	[48, 1.0, 51], [49, 1.0, 55], [50, 2.0, 58], [52, 1.0, 55], [53, 1.0, 51], [54, 2.0, 55],
	[56, 3.0, 57], [59, 0.5, 55], [59.5, 0.5, 53], [60, 2.0, 52], [62, 2.0, 49]]


## How loud each battle layer is (0..1, linear) at an intensity 0..1: the bed always (a little lower when
## everything plays), the pulse from 0.1 (full at 0.5), drums from 0.5 (full at 0.85), brass from 0.7 (full at 1).
static func battle_mix(x: float) -> PackedFloat32Array:
	return PackedFloat32Array([1.0 - 0.25 * smoothstep(0.6, 1.0, x), smoothstep(0.1, 0.5, x),
		smoothstep(0.5, 0.85, x), smoothstep(0.7, 1.0, x)])


static func is_loop(key: String) -> bool:
	return float(KEYS[key][0]) > 0.0


static func stem_count(key: String) -> int:
	return (KEYS[key][1] as Array).size()


## Samples in a loop: 16 bars of 4 beats.
static func loop_len(key: String) -> int:
	return int(round(BARS * 4.0 * 60.0 / float(KEYS[key][0]) * RATE))


## The order the jobs are built in (highest first): the menu theme (needed at once), the stings (tiny), then the
## battle layers, the biggest first.
static func cost(key: String) -> float:
	if key.begins_with("menu"):
		return 1000.0
	if not is_loop(key):
		return 500.0
	return float(stem_count(key)) * 40.0


## One stem of a key at its level in STEM_DB: a loop of loop_len() samples (or a one-shot). Safe on any thread.
static func render_stem(key: String, stem: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var part: String = KEYS[key][1][stem]
	var b := _render(part, rng)
	if STEM_DB.has(part):
		var sq := 0.0
		for x in b:
			sq += x * x
		var rms := sqrt(sq / maxi(1, b.size()))
		if rms > 1e-9:
			var g := db_to_linear(STEM_DB[part]) / rms
			for i in b.size():
				b[i] *= g
	return b


static func _render(part: String, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match part:
		"m_strings_a": return menu_strings(0, rng)
		"m_strings_b": return menu_strings(4, rng)
		"m_cellos": return menu_cellos(rng)
		"m_drone": return drone(loop_len("menu/main"), 38, 0.5, rng)
		"m_horns": return menu_horns(rng)
		"m_drums": return menu_drums(rng)
		"b_drone": return battle_drone(rng)
		"b_rumble": return battle_rumble(rng)
		"b_ticks": return battle_ticks(rng)
		"b_ostinato": return battle_ostinato(rng)
		"b_bass": return battle_bass(rng)
		"b_pad": return battle_pad(rng)
		"b_taiko": return battle_taiko(rng)
		"b_snare": return battle_snare(rng)
		"b_stabs": return battle_stabs(rng)
		"b_call": return battle_call(rng)
		"s_victory": return sting_victory(rng)
		"s_defeat": return sting_defeat(rng)
		"s_capture": return sting_capture(rng)
	return S.make(0.1, RATE)


## Adds the stems up and sets the level. Loops: DC removed (exact for a loop), RMS set to the key's level, peaks
## above 0.8 bent softly so nothing reaches 1. One-shots: S.finish (DC, tail, peak, fade).
static func finish(key: String, stems: Array) -> PackedFloat32Array:
	var b: PackedFloat32Array = stems[0]
	for i in range(1, stems.size()):
		var s: PackedFloat32Array = stems[i]
		for j in mini(b.size(), s.size()):
			b[j] += s[j]
	var level: float = KEYS[key][2]
	if not is_loop(key):
		return S.finish(b, RATE, level, 1.2, 20.0)
	var n := b.size()
	var sum := 0.0
	for i in n:
		sum += b[i]
	var m := sum / n
	var sq := 0.0
	for i in n:
		var x := b[i] - m
		sq += x * x
	var rms := sqrt(sq / n)
	if rms < 1e-9:
		return b
	var g := db_to_linear(level) / rms
	for i in n:
		var x := (b[i] - m) * g
		var ax := absf(x)
		if ax > 0.8:
			x = signf(x) * (0.8 + 0.19 * tanh((ax - 0.8) / 0.19))
		b[i] = x
	return b


# ------------------------------------------------------------------ helpers

static func hz(midi: float) -> float:
	return 440.0 * pow(2.0, (midi - 69.0) / 12.0)


## Beats -> samples at a tempo. Everything sits LEAD samples after the loop point, so a loop never starts in the
## middle of a drum's attack.
static func at(beats: float, bpm: float) -> int:
	return int(round(beats * 60.0 / bpm * RATE)) + LEAD


## Beats -> a number of samples (a length: no LEAD).
static func span(beats: float, bpm: float) -> int:
	return int(round(beats * 60.0 / bpm * RATE))


## Adds a one-shot into a loop at `beats` (wrapping past the end).
static func put(b: PackedFloat32Array, snd: PackedFloat32Array, beats: float, bpm: float, gain: float) -> PackedFloat32Array:
	return S.add_wrapped(b, snd, at(beats, bpm), gain)


## A smooth rise over na samples, held, then a smooth fall over nr samples after n_on.
static func _swell(k: float, na: float, n_on: float, nr: float) -> float:
	var e := 1.0
	if k < na:
		var x := k / na
		e = x * x * (3.0 - 2.0 * x)
	if k > n_on:
		var y := clampf(1.0 - (k - n_on) / nr, 0.0, 1.0)
		e *= y * y
	return e


# ------------------------------------------------------------------ instruments (wrapped writes into a loop)

## A string-section note: three (or two) detuned saws with a slow swell, a gentle vibrato that grows in, and a
## release, added into the buffer at sample i0 for n_on samples (+ the release), wrapping past the end. The stem is
## low-passed afterwards (a saw alone is a buzz; filtered it's a bowed section).
static func bow(b: PackedFloat32Array, i0: int, n_on: int, f: float, gain: float, attack: float, release: float,
		rng: RandomNumberGenerator, detune: float = 0.0035, voices: int = 3) -> PackedFloat32Array:
	var n := b.size()
	var na := maxf(1.0, attack * RATE)
	var nr := maxf(1.0, release * RATE)
	var total := n_on + int(nr)
	var w := f / RATE
	var p1 := rng.randf()
	var p2 := rng.randf()
	var p3 := rng.randf()
	var vp := rng.randf() * TAU
	var vw := TAU * rng.randf_range(4.6, 5.6) * 64.0 / RATE
	var g := gain / (1.5 if voices == 3 else 1.0)
	var j := posmod(i0, n)
	var e := 0.0
	var k := 0
	while k < total:
		var kend := mini(mini(k + 64, total), k + n - j)      # a block never crosses the end of the loop
		var e_end := g * _swell(kend, na, n_on, nr)
		var de := (e_end - e) / (kend - k)
		var v := 1.0 + 0.0028 * sin(vp) * minf(1.0, k / (na * 2.0))
		vp += vw
		var w1 := w * (1.0 - detune) * v
		var w2 := w * v
		var w3 := w * (1.0 + detune * 1.13) * v
		var j1 := j + kend - k
		if voices == 3:
			for jj in range(j, j1):
				p1 += w1
				if p1 >= 1.0:
					p1 -= 1.0
				p2 += w2
				if p2 >= 1.0:
					p2 -= 1.0
				p3 += w3
				if p3 >= 1.0:
					p3 -= 1.0
				b[jj] += e * (p1 + p2 + p3 - 1.5)
				e += de
		else:
			for jj in range(j, j1):
				p1 += w1
				if p1 >= 1.0:
					p1 -= 1.0
				p3 += w3
				if p3 >= 1.0:
					p3 -= 1.0
				b[jj] += e * (p1 + p3 - 1.0)
				e += de
		j = 0 if j1 >= n else j1
		k = kend
	return b


## A brass note: two detuned band-limited (PolyBLEP) saws through a 2-pole low-pass that opens as the note swells
## (brass gets brighter as it gets louder), a bite (overshoot) on the attack, a slight droop, vibrato on long
## notes. bright 0..1 (0.3 a mellow horn, 1 a blaring stab). Wrapped writes like bow().
static func horn(b: PackedFloat32Array, i0: int, n_on: int, f: float, gain: float, attack: float, release: float,
		bright: float, bite: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := b.size()
	var na := maxf(1.0, attack * RATE)
	var nb := 0.12 * RATE
	var nr := maxf(1.0, release * RATE)
	var total := n_on + int(nr)
	var w := f / RATE
	var p1 := rng.randf()
	var p2 := rng.randf()
	var vp := 0.0
	var vw := TAU * 5.3 * 32.0 / RATE
	var y1 := 0.0
	var y2 := 0.0
	var j := posmod(i0, n)
	var e := 0.0
	var k := 0
	var g := gain * 0.5
	while k < total:
		var kend := mini(k + 32, total)
		# envelope: rise (with bite), settle, droop, release
		var kk := float(kend)
		var lvl := 1.0
		if kk < na:
			var x := kk / na
			lvl = x * x * (3.0 - 2.0 * x) * (1.0 + bite)
		elif kk < na + nb:
			lvl = 1.0 + bite * (1.0 - (kk - na) / nb)
		else:
			lvl = 1.0 - 0.15 * minf(1.0, (kk - na - nb) / (2.0 * RATE))
		if kk > n_on:
			var y := clampf(1.0 - (kk - n_on) / nr, 0.0, 1.0)
			lvl *= y * y
		var e_end := g * lvl
		var de := (e_end - e) / (kend - k)
		var fc := minf(f * (1.1 + bright * 7.0 * lvl), 6500.0)
		var c := S.pole(fc, RATE)
		var vib := 0.0
		if k > na * 3.0 + 0.25 * RATE:
			vib = 0.004
		vp += vw
		var vm := 1.0 + vib * sin(vp)
		var w1 := w * 0.998 * vm
		var w2 := w * 1.002 * vm
		for _q in range(k, kend):
			p1 += w1
			if p1 >= 1.0:
				p1 -= 1.0
			var s1 := 2.0 * p1 - 1.0
			if p1 < w1:
				var t := p1 / w1
				s1 -= t + t - t * t - 1.0
			elif p1 > 1.0 - w1:
				var t := (p1 - 1.0) / w1
				s1 -= t * t + t + t + 1.0
			p2 += w2
			if p2 >= 1.0:
				p2 -= 1.0
			var s2 := 2.0 * p2 - 1.0
			if p2 < w2:
				var t := p2 / w2
				s2 -= t + t - t * t - 1.0
			elif p2 > 1.0 - w2:
				var t := (p2 - 1.0) / w2
				s2 -= t * t + t + t + 1.0
			y1 += c * (s1 + s2 - y1)
			y2 += c * (y1 - y2)
			b[j] += e * y2
			e += de
			j += 1
			if j >= n:
				j = 0
		k = kend
	return b


## A seamless held drone: three saws a whole number of cycles long (slightly apart, so they beat slowly).
static func saw_loop(b: PackedFloat32Array, f: float, gain: float, spread: float) -> PackedFloat32Array:
	var n := b.size()
	var w1 := S.fit(f * (1.0 - spread), n, RATE) / RATE
	var w2 := S.fit(f, n, RATE) / RATE
	var w3 := S.fit(f * (1.0 + spread), n, RATE) / RATE
	var p1 := 0.0
	var p2 := 0.31
	var p3 := 0.62
	for i in n:
		p1 += w1
		if p1 >= 1.0:
			p1 -= 1.0
		p2 += w2
		if p2 >= 1.0:
			p2 -= 1.0
		p3 += w3
		if p3 >= 1.0:
			p3 -= 1.0
		b[i] += gain * (p1 + p2 + p3 - 1.5)
	return b


## A short bowed note for the ostinato (spiccato): two saws, a quick attack, a decay, and a low-pass that closes
## as it fades. A one-shot buffer (placed with put()).
static func spiccato(f: float, dur: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int((dur + 0.06) * RATE)
	var b := S.make(float(n) / RATE, RATE)
	var w1 := f * 0.997 / RATE
	var w2 := f * 1.003 / RATE
	var p1 := rng.randf()
	var p2 := rng.randf()
	var na := 0.004 * RATE
	var dk := exp(-1.0 / (dur * 0.55 * RATE))
	var nd := dur * RATE
	var c := S.pole(minf(f * 9.0, 5000.0), RATE)
	var ck := pow(S.pole(f * 2.5, RATE) / c, 1.0 / n)
	var y1 := 0.0
	var y2 := 0.0
	var e := 1.0
	for i in n:
		p1 += w1
		if p1 >= 1.0:
			p1 -= 1.0
		p2 += w2
		if p2 >= 1.0:
			p2 -= 1.0
		y1 += c * (p1 + p2 - 1.0 - y1)
		y2 += c * (y1 - y2)
		c *= ck
		var a := e
		if i < na:
			a *= i / na
		if i > nd:
			a *= maxf(0.0, 1.0 - (i - nd) / (0.06 * RATE))
		b[i] = a * y2
		e *= dk
	return b


## A low synth-bass pulse: a saw through a closing low-pass, and a sine for weight. A one-shot buffer.
static func bass_note(f: float, dur: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int((dur + 0.05) * RATE)
	var b := S.make(float(n) / RATE, RATE)
	var w := f / RATE
	var p := rng.randf()
	var ph := 0.0
	var c := S.pole(420.0, RATE)
	var ck := pow(S.pole(150.0, RATE) / c, 1.0 / n)
	var y1 := 0.0
	var y2 := 0.0
	var e := 1.0
	var dk := exp(-1.0 / (dur * 0.7 * RATE))
	var nd := dur * RATE
	for i in n:
		p += w
		if p >= 1.0:
			p -= 1.0
		ph += TAU * w
		y1 += c * (2.0 * p - 1.0 - y1)
		y2 += c * (y1 - y2)
		c *= ck
		var a := e * minf(1.0, i / (0.003 * RATE))
		if i > nd:
			a *= maxf(0.0, 1.0 - (i - nd) / (0.05 * RATE))
		b[i] = a * (y2 + 0.5 * sin(ph))
		e *= dk
	return b


# ------------------------------------------------------------------ drums (one-shots)

## A big war drum (taiko-like): a deep pitch-falling boom, a skin overtone, the stick's slap and a short hall echo.
## size 0 big, 1 middle, 2 small.
static func taiko(size: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var f: float = [58.0, 82.0, 118.0][size] * rng.randf_range(0.97, 1.03)
	var tau: float = [0.42, 0.27, 0.16][size]
	var b := S.make(1.6, RATE)
	b = S.thump(b, RATE, 0.0, 1.0, f * 2.1, f, 0.022, 0.002, tau)
	b = S.thump(b, RATE, 0.0, 0.3, f * 3.3, f * 2.4, 0.02, 0.001, 0.05)
	b = S.burst(b, RATE, 0.0, 0.5, 0.0008, 0.016, 3200.0, 700.0, 80.0, rng)
	b = S.burst(b, RATE, 0.004, 0.32, 0.004, tau * 0.55, 420.0, 120.0, 30.0, rng)
	b = S.echo(b, RATE, 0.11, 0.2, 700.0)
	return S.finish(b, RATE, 0.9, 1.5)


## A military snare: the wires' noise, the shell's knock and a little ring. soft = a ghost note / roll stroke.
static func snare(soft: bool, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.5, RATE)
	var tau := 0.05 if soft else 0.085
	b = S.burst(b, RATE, 0.0, 0.7, 0.0005, tau, 7500.0, 3200.0, 500.0, rng)
	b = S.thump(b, RATE, 0.0, 0.45 if soft else 0.6, 250.0, 185.0, 0.01, 0.0005, 0.035)
	b = S.ring(b, RATE, 0.0, 0.15, PackedFloat32Array([335.0, 1.0, 0.04, 520.0, 0.5, 0.025]))
	return S.finish(b, RATE, 0.9, 1.3)


## A tom for fills.
static func tom(f: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.8, RATE)
	b = S.thump(b, RATE, 0.0, 1.0, f * 1.6, f, 0.03, 0.001, 0.2)
	b = S.burst(b, RATE, 0.0, 0.4, 0.0005, 0.012, 3000.0, 900.0, 100.0, rng)
	b = S.burst(b, RATE, 0.002, 0.2, 0.003, 0.1, 500.0, 200.0, 40.0, rng)
	return S.finish(b, RATE, 0.9, 1.4)


## A clock-like tick (hi) or a lower tock: a tiny wooden click.
static func tick(hi: bool, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var f := 2300.0 if hi else 1500.0
	var b := S.make(0.08, RATE)
	b = S.ring(b, RATE, 0.0, 0.6, PackedFloat32Array([f, 1.0, 0.009, f * 1.6, 0.5, 0.006, f * 0.52, 0.4, 0.012]))
	b = S.burst(b, RATE, 0.0, 0.35, 0.0002, 0.002, 7000.0, 5000.0, 900.0, rng)
	return S.finish(b, RATE, 0.9)


## A crash cymbal.
static func crash(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.4, RATE)
	b = S.burst(b, RATE, 0.0, 0.8, 0.002, 0.5, 9500.0, 5500.0, 2800.0, rng)
	b = S.band(b, RATE, 0.0, 2.2, 0.25, 6500.0, 5200.0, 1.5, 0.003, 1.8, rng)
	b = S.ring(b, RATE, 0.0, 0.05, PackedFloat32Array([3150.0, 1.0, 0.5, 4430.0, 0.8, 0.4, 5870.0, 0.6, 0.3]))
	return S.finish(b, RATE, 0.9)


## A cymbal swelling up into the next downbeat (`sec` long, loudest at its very end).
static func swell(sec: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(sec + 0.05, RATE)
	b = S.band(b, RATE, 0.0, sec, 0.6, 3500.0, 7500.0, 0.9, sec * 0.97, 0.02, rng)
	return S.finish(b, RATE, 0.9)


## A timpani note: a tuned boom with the drum's inharmonic overtones and a soft mallet.
static func timpani(f: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.4, RATE)
	b = S.thump(b, RATE, 0.0, 1.0, f * 1.04, f, 0.05, 0.003, 0.65)
	b = S.ring(b, RATE, 0.0, 0.5, PackedFloat32Array([f * 1.5, 0.6, 0.45, f * 1.98, 0.4, 0.35, f * 2.44, 0.25, 0.25,
		f * 2.9, 0.12, 0.18]))
	b = S.burst(b, RATE, 0.0, 0.25, 0.002, 0.02, 900.0, 400.0, 40.0, rng)
	return S.finish(b, RATE, 0.9, 1.2)


## A distant explosion under the music: a dull, low, rolling thud.
static func distant_boom(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(3.0, RATE)
	b = S.thump(b, RATE, 0.0, 1.0, 52.0, 30.0, 0.08, 0.012, 0.6)
	b = S.burst(b, RATE, 0.0, 0.8, 0.02, 0.45, 260.0, 90.0, 25.0, rng)
	b = S.burst(b, RATE, 0.35, 0.35, 0.15, 0.5, 200.0, 80.0, 25.0, rng)
	b = S.echo(b, RATE, 0.55, 0.3, 250.0)
	return S.finish(b, RATE, 0.9, 1.5)


## A snare roll from `beat` for `beats`, getting louder (g0 -> g1), about 17 strokes a second.
static func roll(b: PackedFloat32Array, beat: float, beats: float, bpm: float, g0: float, g1: float,
		strokes: Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var sec := beats * 60.0 / bpm
	var count := maxi(2, int(sec * 17.0))
	for i in count:
		var x := float(i) / count
		var t := beat + beats * x + rng.randf_range(-0.004, 0.004) * bpm / 60.0
		var g := lerpf(g0, g1, x * x) * (1.0 if i % 2 == 0 else 0.85) * rng.randf_range(0.9, 1.05)
		b = put(b, strokes[i % strokes.size()], t, bpm, g)
	return b


# ------------------------------------------------------------------ the menu theme

## The string pad: chords from `first` for four chords (two stems, so two threads can build it).
static func menu_strings(first: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 80.0
	var b := S.make(float(loop_len("menu/main")) / RATE, RATE)
	for c in range(first, first + 4):
		var notes: Array = MENU_CHORDS[c][1]
		for m: int in notes:
			b = bow(b, at(c * 8.0 - 0.3, bpm), span(8.3, bpm), hz(m), 0.2, 1.4, 1.8, rng)
		if c >= 4:      # a high violin line over the second half
			b = bow(b, at(c * 8.0 - 0.2, bpm), span(8.2, bpm), hz(int(notes[notes.size() - 1]) + 12), 0.07, 1.6,
				1.8, rng, 0.0035, 2)
	b = S.lowpass_loop(b, RATE, 1700.0, 2)
	return S.highpass_loop(b, RATE, 90.0)


static func menu_cellos(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 80.0
	var b := S.make(float(loop_len("menu/main")) / RATE, RATE)
	for c in MENU_CHORDS.size():
		var root: int = MENU_CHORDS[c][0]
		if c < 4:
			b = bow(b, at(c * 8.0 - 0.15, bpm), span(8.15, bpm), hz(root), 0.42, 0.6, 1.0, rng, 0.003)
		else:            # second half: re-bowed half notes climbing root, fifth, octave, fifth
			var steps := [0, 7, 12, 7]
			for h in 4:
				b = bow(b, at(c * 8.0 + h * 2.0 - 0.05, bpm), span(1.85, bpm), hz(root + int(steps[h])),
					0.4 if h == 0 else 0.32, 0.12, 0.45, rng, 0.003)
	b = S.lowpass_loop(b, RATE, 750.0, 2)
	return S.highpass_loop(b, RATE, 30.0)


## A low pedal note for a whole loop, breathing slowly. The tone is made a quarter of the loop long (whole cycles,
## so it has no seam) and laid down four times; the slow swell is then shaped over the whole loop.
static func drone(n: int, midi: int, gain: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var q := S.make(float(n >> 2) / RATE, RATE)
	q = saw_loop(q, hz(midi), gain, 0.004)
	q = S.sine_loop(q, RATE, hz(midi - 12), gain * 0.25, 0.0, 0.0, 0.1, 0.002)
	q = S.lowpass_loop(q, RATE, 450.0, 2)
	var b := PackedFloat32Array()
	for i in 4:
		b.append_array(q)
	b.resize(n)
	b = S.am_loop(b, RATE, float(RATE) / n, 0.25, rng.randf() * TAU)
	return S.am_loop(b, RATE, 3.0 * RATE / n, 0.1, rng.randf() * TAU)


static func menu_horns(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 80.0
	var b := S.make(float(loop_len("menu/main")) / RATE, RATE)
	for note: Array in MENU_TUNE:
		var beats: float = note[1]
		b = horn(b, at(float(note[0]), bpm), span(beats, bpm) - int(0.03 * RATE), hz(note[2]), 0.62, 0.06,
			0.12 if beats < 1.5 else 0.3, 0.32, 0.12, rng)
	for note: Array in MENU_HARMONY:
		b = horn(b, at(float(note[0]), bpm), span(float(note[1]), bpm) - int(0.03 * RATE), hz(note[2]), 0.38, 0.09,
			0.3, 0.25, 0.06, rng)
	return S.highpass_loop(b, RATE, 60.0)


static func menu_drums(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 80.0
	var b := S.make(float(loop_len("menu/main")) / RATE, RATE)
	var soft := [snare(true, rng), snare(true, rng), snare(true, rng)]
	var hit := snare(false, rng)
	var big := taiko(0, rng)
	var timp_d := timpani(hz(38), rng)
	var timp_a := timpani(hz(33), rng)
	# slow rolls into every phrase (the last one wraps into the start of the loop)
	for p in 4:
		var end := 16.0 * (p + 1)
		b = roll(b, end - 2.0, 2.0, bpm, 0.05, 0.42, soft, rng)
		b = put(b, hit, end, bpm, 0.5)
		b = put(b, big, end, bpm, 0.32)
	# a quiet march in the second half
	var march := [[0, 0.32], [6, 0.13], [7, 0.17], [8, 0.27], [12, 0.17], [14, 0.13], [15, 0.17]]
	for bar in range(8, 16):
		for m: Array in march:
			if bar % 4 == 3 and int(m[0]) >= 8:
				continue      # the roll is there
			b = put(b, soft[(bar + int(m[0])) % 3], bar * 4.0 + float(m[0]) / 4.0, bpm, m[1])
	# timpani: D at the top of each half, a roll on A into the loop's start
	b = put(b, timp_d, 0.0, bpm, 0.55)
	b = put(b, timp_d, 32.0, bpm, 0.55)
	b = put(b, timp_a, 56.0, bpm, 0.4)
	var count := 64
	for i in count:
		var x := float(i) / count
		b = put(b, timp_a, 60.0 + 4.0 * x, bpm, lerpf(0.04, 0.22, x * x) * rng.randf_range(0.85, 1.05))
	return b


# ------------------------------------------------------------------ the battle layers

static func _battle_buf() -> PackedFloat32Array:
	return S.make(float(loop_len("battle/bed")) / RATE, RATE)


## Bed: a low D pedal, trembling strings on D and A above it (so small speakers hear the bed too), and a faint
## high string harmonic that swells in the second half.
static func battle_drone(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := loop_len("battle/bed")
	var b := drone(n, 38, 0.55, rng)
	var q := S.make(float(n >> 2) / RATE, RATE)
	q = saw_loop(q, hz(50), 0.3, 0.003)
	q = saw_loop(q, hz(57), 0.2, 0.003)
	q = S.am_loop(q, RATE, 7.5, 0.7)                  # bowed tremolo
	q = S.lowpass_loop(q, RATE, 1400.0, 2)
	q = S.highpass_loop(q, RATE, 120.0)
	var trem := PackedFloat32Array()
	for i in 4:
		trem.append_array(q)
	trem.resize(n)
	trem = S.am_loop(trem, RATE, 2.0 * RATE / n, 0.45, rng.randf() * TAU)    # swells twice a loop
	b = S.add_wrapped(b, trem, 0, 1.0)
	b = S.sine_loop(b, RATE, hz(45), 0.06, 0.3, 0.0, 0.05, 0.002)     # the fifth, faint
	# high harmonic (A5, then B flat 5 against it: tension), swelling in and out over bars 9-16
	var hi := _battle_buf()
	hi = S.tone(hi, RATE, 19.2, 18.5, 0.05, hz(81), hz(81), 6.0, 6.0, 0.0, 0.0, 6.5, 0.003)
	hi = S.tone(hi, RATE, 28.8, 9.0, 0.035, hz(82), hz(82), 4.0, 4.0, 0.0, 0.0, 6.1, 0.003)
	return S.add_wrapped(b, hi, 0, 1.0)


## Bed: distant rumble (dark noise that rises and falls) and a few far explosions.
static func battle_rumble(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := loop_len("battle/bed")
	var b := PackedFloat32Array()        # white noise longer than the shared table: pieces of it end to end
	while b.size() < n:
		var off := rng.randi_range(0, S.NOISE_SIZE - 200001)
		b.append_array(S.noise.slice(off, off + mini(200000, n - b.size())))
	b = S.lowpass_loop(b, RATE, 150.0, 2)
	b = S.lowpass_loop(b, RATE, 220.0, 1)
	b = S.highpass_loop(b, RATE, 25.0)
	b = S.normalize(b, 0.22)
	b = S.am_loop(b, RATE, 2.0 * RATE / n, 0.45, rng.randf() * TAU)
	var bpm := 100.0
	var booms := [distant_boom(rng), distant_boom(rng)]
	for i in 5:
		var beat := 12.8 * i + rng.randf_range(0.0, 8.0)
		b = put(b, booms[i % 2], beat, bpm, rng.randf_range(0.35, 0.6))
	return b


## Bed: a sparse ticking clock and a soft heartbeat.
static func battle_ticks(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	var hi := tick(true, rng)
	var lo := tick(false, rng)
	var beat_thud := S.make(0.5, RATE)
	beat_thud = S.thump(beat_thud, RATE, 0.0, 1.0, 100.0, 62.0, 0.03, 0.004, 0.12)
	beat_thud = S.burst(beat_thud, RATE, 0.0, 0.25, 0.002, 0.03, 900.0, 300.0, 60.0, rng)
	beat_thud = S.finish(beat_thud, RATE, 0.9)
	for bar in 16:
		var b0 := bar * 4.0
		for q in 4:
			b = put(b, hi if q % 2 == 0 else lo, b0 + q, bpm, 0.2 if q == 0 else 0.12)
		if bar % 2 == 1:
			b = put(b, lo, b0 + 3.5, bpm, 0.08)
			b = put(b, lo, b0 + 3.75, bpm, 0.1)
		b = put(b, beat_thud, b0, bpm, 0.4)
		b = put(b, beat_thud, b0 + 0.4, bpm, 0.25)
	return b


## Pulse: low strings in driving 16ths (accents in 3+3+2), following the chords.
static func battle_ostinato(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	var cache := {}
	var accents := {0: true, 3: true, 6: true, 8: true, 11: true, 14: true}
	for bar in 16:
		var root: int = BATTLE_CHORDS[bar >> 1][0]
		for s in 16:
			var acc := accents.has(s)
			var m := root - 12 if acc else root
			if bar % 2 == 1 and s == 15:
				m = root + 7
			var key := m
			if not cache.has(key):
				cache[key] = spiccato(hz(m), 0.13, rng)
			b = put(b, cache[key], bar * 4.0 + s * 0.25, bpm, (1.0 if acc else 0.5) * rng.randf_range(0.92, 1.05))
	b = S.lowpass_loop(b, RATE, 2600.0, 1)
	return S.highpass_loop(b, RATE, 50.0)


## Pulse: a synth bass on the root in 8ths.
static func battle_bass(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	var cache := {}
	for bar in 16:
		var root: int = BATTLE_CHORDS[bar >> 1][0] - 12
		if not cache.has(root):
			cache[root] = bass_note(hz(root), 0.22, rng)
		for e in 8:
			b = put(b, cache[root], bar * 4.0 + e * 0.5, bpm, 0.55 if e % 4 == 0 else 0.38)
	return S.highpass_loop(b, RATE, 28.0)


## Pulse: soft held chords.
static func battle_pad(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	for c in BATTLE_CHORDS.size():
		for m: int in BATTLE_CHORDS[c][1]:
			b = bow(b, at(c * 8.0 - 0.3, bpm), span(8.3, bpm), hz(m), 0.11, 0.9, 1.2, rng, 0.004, 2)
	b = S.lowpass_loop(b, RATE, 1500.0, 2)
	return S.highpass_loop(b, RATE, 100.0)


## Drums: war drums, with tom fills every 4th bar.
static func battle_taiko(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	var big := [taiko(0, rng), taiko(0, rng)]
	var mid := [taiko(1, rng), taiko(1, rng)]
	var small := [taiko(2, rng), taiko(2, rng)]
	var toms := [tom(170.0, rng), tom(130.0, rng), tom(95.0, rng)]
	var pattern := [[0, 0, 1.0], [3, 2, 0.5], [6, 1, 0.75], [8, 0, 0.9], [10, 2, 0.45], [12, 1, 0.7], [14, 2, 0.5],
		[15, 2, 0.55]]
	for bar in 16:
		var fill := bar % 4 == 3
		for p: Array in pattern:
			var s: int = p[0]
			if fill and s >= 12:
				continue
			var sz: int = p[1]
			var kit: Array = big if sz == 0 else (mid if sz == 1 else small)
			b = put(b, kit[(bar + s) % 2], bar * 4.0 + s * 0.25, bpm, float(p[2]) * rng.randf_range(0.92, 1.04))
		if fill:
			var last := bar == 15
			for s in range(12, 16):
				var t: PackedFloat32Array = toms[[0, 0, 1, 2][s - 12]]
				if last:
					t = mid[s % 2]
				b = put(b, t, bar * 4.0 + s * 0.25, bpm, 0.55 + 0.1 * (s - 12))
	return b


## Drums: snare backbeat with ghost notes, rolls and cymbals into bars 9 and 1.
static func battle_snare(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	var hit := [snare(false, rng), snare(false, rng)]
	var soft := [snare(true, rng), snare(true, rng), snare(true, rng)]
	var cr := crash(rng)
	var sw := swell(1.2, rng)
	for bar in 16:
		var b0 := bar * 4.0
		b = put(b, hit[0], b0 + 1.0, bpm, 0.55)
		b = put(b, hit[1], b0 + 3.0, bpm, 0.55)
		if bar % 8 == 7:
			b = roll(b, b0 + 2.0, 2.0, bpm, 0.08, 0.5, soft, rng)
		else:
			b = put(b, soft[0], b0 + 1.75, bpm, 0.14)
			b = put(b, soft[1], b0 + 2.5, bpm, 0.12)
			b = put(b, soft[2], b0 + 3.75, bpm, 0.16)
	for start in [0.0, 32.0]:
		b = put(b, cr, start, bpm, 0.45)
		b = put(b, sw, start - 2.0 - 0.05 * bpm / 60.0, bpm, 0.35)
	return b


## Brass: chord stabs on the chord changes.
static func battle_stabs(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	var hits := [[0.0, 0.42, 1.0], [2.5, 0.1, 0.55], [3.0, 0.24, 0.7], [6.5, 0.1, 0.5], [7.0, 0.2, 0.65]]
	for c in BATTLE_CHORDS.size():
		var root: int = BATTLE_CHORDS[c][0]
		var notes: Array = [root - 12]
		notes.append_array(BATTLE_CHORDS[c][1])
		for h: Array in hits:
			for m: int in notes:
				b = horn(b, at(c * 8.0 + float(h[0]), bpm), int(float(h[1]) * RATE), hz(m), 0.22 * float(h[2]), 0.012,
					0.09, 0.85, 0.35, rng)
	return S.highpass_loop(b, RATE, 60.0)


## Brass: the low call in bars 9-16, trombones with horns an octave up.
static func battle_call(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var bpm := 100.0
	var b := _battle_buf()
	for note: Array in BATTLE_CALL:
		var n_on := span(float(note[1]), bpm) - int(0.025 * RATE)
		var i0 := at(float(note[0]), bpm)
		b = horn(b, i0, n_on, hz(note[2]), 0.5, 0.03, 0.15, 0.6, 0.25, rng)
		b = horn(b, i0, n_on, hz(int(note[2]) + 12), 0.3, 0.04, 0.15, 0.45, 0.15, rng)
	return S.highpass_loop(b, RATE, 50.0)


# ------------------------------------------------------------------ stings (one-shots, played over the music)

static func _chord(b: PackedFloat32Array, t: float, dur: float, notes: Array, gain: float, attack: float,
		release: float, bright: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	for m: int in notes:
		b = horn(b, int(t * RATE), int(dur * RATE), hz(m), gain, attack, release, bright, 0.25, rng)
	return b


## Victory: a timpani roll, a brass pickup, then D major - B flat - C - D major with drums and cymbals.
static func sting_victory(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(5.4, RATE)
	var ta := timpani(hz(33), rng)
	for i in 10:
		var x := i / 10.0
		b = S.mix(b, ta, RATE, 0.055 * i, lerpf(0.08, 0.35, x * x))
	for i in 3:
		b = horn(b, int(0.18 * i * RATE), int(0.1 * RATE), hz(57), 0.35, 0.01, 0.06, 0.8, 0.3, rng)
	var d_major := [50, 57, 62, 66, 69]
	b = _chord(b, 0.55, 0.7, d_major, 0.17, 0.015, 0.12, 0.85, rng)
	b = _chord(b, 1.33, 0.36, [46, 53, 58, 62, 65], 0.17, 0.015, 0.08, 0.85, rng)
	b = _chord(b, 1.74, 0.36, [48, 55, 60, 64, 67], 0.17, 0.015, 0.08, 0.85, rng)
	b = _chord(b, 2.15, 1.8, [50, 57, 62, 66, 69, 74], 0.16, 0.02, 1.2, 0.75, rng)
	for m: int in [38, 50, 57, 62, 66]:
		b = bow(b, int(0.5 * RATE), int(3.0 * RATE), hz(m), 0.09, 0.4, 1.4, rng)
	var big := taiko(0, rng)
	var cr := crash(rng)
	b = S.mix(b, big, RATE, 0.55, 0.7)
	b = S.mix(b, cr, RATE, 0.55, 0.3)
	b = S.mix(b, timpani(hz(38), rng), RATE, 0.55, 0.6)
	b = S.mix(b, swell(0.4, rng), RATE, 1.75, 0.2)
	b = S.mix(b, big, RATE, 2.15, 0.8)
	b = S.mix(b, cr, RATE, 2.15, 0.4)
	b = S.mix(b, timpani(hz(38), rng), RATE, 2.15, 0.7)
	return S.lowpass(b, RATE, 7000.0)


## Defeat: low strings in D minor under a slow falling brass line, a soft timpani and a low gong.
static func sting_defeat(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(5.2, RATE)
	for m: int in [26, 38, 45, 50, 53]:
		b = bow(b, 0, int(3.6 * RATE), hz(m), 0.13, 0.5, 1.3, rng)
	var line := [[0.0, 0.5, 57], [0.55, 0.5, 55], [1.1, 0.5, 53], [1.65, 0.45, 52], [2.15, 1.7, 50]]
	for l: Array in line:
		b = horn(b, int(float(l[0]) * RATE), int(float(l[1]) * RATE), hz(l[2]), 0.5, 0.06, 0.5 if l[2] == 50 else 0.1,
			0.3, 0.08, rng)
		b = horn(b, int(float(l[0]) * RATE), int(float(l[1]) * RATE), hz(int(l[2]) - 12), 0.3, 0.07, 0.5, 0.25, 0.05, rng)
	b = S.mix(b, timpani(hz(38), rng), RATE, 2.15, 0.5)
	b = S.ring(b, RATE, 2.15, 0.12, PackedFloat32Array([92.0, 1.0, 1.2, 151.0, 0.6, 0.9, 237.0, 0.4, 0.7,
		318.0, 0.25, 0.5]))
	b = S.mix(b, distant_boom(rng), RATE, 0.0, 0.3)
	b = S.lowpass(b, RATE, 4000.0, 2)
	return S.highpass(b, RATE, 25.0)


## Flag captured: a snare ruff and a "da-da-DAAA" brass call ending on an open D chord (no third, so it fits the
## minor battle music under it), with a drum and a cymbal.
static func sting_capture(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.6, RATE)
	var sn := snare(true, rng)
	for i in 4:
		b = S.mix(b, sn, RATE, 0.05 * i, 0.25 + 0.1 * i)
	b = S.mix(b, snare(false, rng), RATE, 0.24, 0.5)
	b = horn(b, 0, int(0.1 * RATE), hz(57), 0.4, 0.01, 0.05, 0.8, 0.3, rng)
	b = horn(b, int(0.12 * RATE), int(0.1 * RATE), hz(62), 0.4, 0.01, 0.05, 0.8, 0.3, rng)
	b = _chord(b, 0.24, 0.8, [50, 57, 62, 69], 0.22, 0.015, 0.6, 0.8, rng)
	b = S.mix(b, taiko(0, rng), RATE, 0.24, 0.6)
	b = S.mix(b, crash(rng), RATE, 0.24, 0.3)
	return S.lowpass(b, RATE, 7000.0)
