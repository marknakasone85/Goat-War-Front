extends RefCounted
## Giant-monster sounds for the Sfx autoload, all made in code (Monster Campaign).
## make(name, variant, rate, rng) returns finished samples. fire_breath and burrow_rumble are LOOPS (built with the
## *_loop blocks of synth.gd, so they have no seam; Sfx.loop3d keeps them going).
## The roars come from voice(): a pulse source (the throat, its pitch follows a contour with jitter and vibrato)
## chopped by a growl (amplitude wobble) and mixed with breath noise, sent through two gliding resonances (the mouth).
## Each roar is a different animal: ape = deep chest bellow + pounding, lizard = rasp + hiss + fire crackle,
## worm = sub-bass grinding groan, moth = eerie fluttering shriek + chitter, golem = stone groan + cracking rock.
## The "far_*" sounds are what big ones sound like from far away: no highs, a long rolling rumble (cheap: low rate).

const S := preload("res://scripts/audio/synth.gd")


static func make(name: String, v: int, rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match name:
		"roar_ape": return roar_ape(rate, rng)
		"roar_lizard": return roar_lizard(rate, rng)
		"roar_worm": return roar_worm(rate, rng)
		"roar_moth": return roar_moth(rate, rng)
		"roar_golem": return roar_golem(rate, rng)
		"far_roar_ape": return far_roar(rate, rng, 3.4, 75.0, 55.0, 0.3, 14.0)
		"far_roar_lizard": return far_roar(rate, rng, 3.0, 200.0, 120.0, 0.9, 40.0)
		"far_roar_worm": return far_roar(rate, rng, 3.8, 38.0, 30.0, 0.5, 9.0)
		"far_roar_moth": return far_roar(rate, rng, 2.7, 650.0, 900.0, 0.5, 20.0)
		"far_roar_golem": return far_roar(rate, rng, 3.4, 60.0, 42.0, 0.8, 12.0)
		"monster_hurt": return monster_hurt(rate, rng)
		"monster_death": return monster_death(rate, rng)
		"monster_step": return monster_step(rate, rng)
		"far_monster_step": return far_step(rate, rng)
		"monster_whoosh": return monster_whoosh(rate, rng)
		"monster_slam": return monster_slam(rate, rng)
		"far_monster_slam": return far_slam(rate, rng)
		"rock_throw": return rock_throw(rate, rng)
		"rock_smash": return rock_smash(rate, rng)
		"far_rock_smash": return far_smash(rate, rng)
		"fire_breath": return fire_breath(rate, rng)
		"wing_beat": return wing_beat(rate, rng)
		"burrow_rumble": return burrow_rumble(rate, rng)
		"monster_emerge": return monster_emerge(rate, rng)
		"far_monster_emerge": return far_emerge(rate, rng)
		"spit": return spit(rate, rng)
		"dust_cloud": return dust_cloud(rate, rng)
		"shake_warning": return shake_warning(rate, rng)
		"goat_bleat": return goat_bleat(rate, rng, v)
		"goat_baah": return goat_baah(rate, rng, v)
		"goat_hurt": return goat_hurt(rate, rng)
		"goat_death": return goat_death(rate, rng)
		"goat_horn": return goat_horn(rate, rng)
		"headbutt": return headbutt(rate, rng, v)
	return PackedFloat32Array()


# ------------------------------------------------------------------ blocks

## Value of a piecewise-linear contour pts = [t0, v0, t1, v1, ...] at time t (flat before and after).
static func contour(pts: PackedFloat32Array, t: float) -> float:
	var n := pts.size()
	if t <= pts[0]:
		return pts[1]
	var i := 2
	while i < n:
		if t < pts[i]:
			var u := (t - pts[i - 2]) / maxf(pts[i] - pts[i - 2], 0.000001)
			return pts[i - 1] + (pts[i + 1] - pts[i - 1]) * u
		i += 2
	return pts[n - 1]


## An animal voice. f0 = pitch contour (Hz), fa / fb = the two mouth resonances [from Hz, to Hz, q, amount]
## (they glide over the length of the voice), growl = depth 0..1 of the amplitude chopping at growl_hz,
## breath = share of noise in the source, jitter = random pitch shake, vib = pitch vibrato (fraction) at vib_hz,
## amp = loudness contour [t, v, ...] (seconds from the start of the voice).
static func voice(b: PackedFloat32Array, rate: int, at: float, dur: float, gain: float, f0: PackedFloat32Array,
		fa: Array, fb: Array, growl_hz: float, growl: float, breath: float, jitter: float, vib_hz: float,
		vib: float, amp: PackedFloat32Array, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var i0 := int(at * rate)
	var count := mini(mini(int(dur * rate), b.size() - i0), S.NOISE_SIZE - 1)
	if count <= 0 or i0 < 0:
		return b
	var fa0: float = fa[0]
	var fa1: float = fa[1]
	var kqa: float = 1.0 / float(fa[2])
	var aa: float = float(fa[3]) * kqa
	var fb0: float = fb[0]
	var fb1: float = fb[1]
	var kqb: float = 1.0 / float(fb[2])
	var ab: float = float(fb[3]) * kqb
	var ic1a := 0.0
	var ic2a := 0.0
	var ic1b := 0.0
	var ic2b := 0.0
	var ph := rng.randf()
	var gp := 0.0
	var gw := TAU * growl_hz / rate
	var vp := 0.0
	var jit := 0.0
	var nz := S.noise
	var off := rng.randi() % maxi(1, S.NOISE_SIZE - count)
	var sh := i0 - off
	var sb := 1.0 - breath
	var nyq := rate * 0.45
	var e := gain * contour(amp, 0.0)
	var k := 0
	while k < count:
		var kend := mini(k + 32, count)
		var u := float(k) / count
		jit += (rng.randf() * 2.0 - 1.0 - jit) * 0.35
		vp += TAU * vib_hz * 32.0 / rate
		var f := maxf(contour(f0, float(k) / rate) * (1.0 + jitter * jit + vib * sin(vp)), 8.0)
		var dph := f / rate
		var ga := tan(PI * minf(lerpf(fa0, fa1, u), nyq) / rate)
		var a1a := 1.0 / (1.0 + ga * (ga + kqa))
		var a2a := ga * a1a
		var a3a := ga * a2a
		var gb := tan(PI * minf(lerpf(fb0, fb1, u), nyq) / rate)
		var a1b := 1.0 / (1.0 + gb * (gb + kqb))
		var a2b := gb * a1b
		var a3b := gb * a2b
		var e_end := gain * contour(amp, float(kend) / rate)
		var de := (e_end - e) / (kend - k)
		for j in range(off + k, off + kend):
			ph += dph
			if ph >= 1.0:
				ph -= 1.0
			gp += gw
			var x := (sb * (2.0 * ph - 1.0) + breath * nz[j]) * (1.0 - growl * (0.5 + 0.5 * sin(gp)))
			var v3a: float = x - ic2a
			var v1a := a1a * ic1a + a2a * v3a
			ic2a += 2.0 * (a2a * ic1a + a3a * v3a)
			ic1a = 2.0 * v1a - ic1a
			var v3b: float = x - ic2b
			var v1b := a1b * ic1b + a2b * v3b
			ic2b += 2.0 * (a2b * ic1b + a3b * v3b)
			ic1b = 2.0 * v1b - ic1b
			e += de
			b[j + sh] += e * (aa * v1a + ab * v1b)
		k = kend
	return b


## Multiplies a buffer by 1 + depth * sin() where the rate glides from f0 to f1 (pulsing, flutter).
static func pulse(b: PackedFloat32Array, rate: int, f0: float, f1: float, depth: float,
		at: float = 0.0) -> PackedFloat32Array:
	var n := b.size()
	var ph := 0.0
	var i0 := int(at * rate)
	var span := maxf(1.0, n - i0)
	for i in range(i0, n):
		ph += TAU * lerpf(f0, f1, (i - i0) / span) / rate
		b[i] *= 1.0 + depth * sin(ph)
	return b


## A layer that is faded out at the end, so a cut-off buffer ends in silence.
static func fade_out(b: PackedFloat32Array, rate: int, from: float) -> PackedFloat32Array:
	return S.env(b, rate, PackedFloat32Array([from, 1.0, b.size() / float(rate), 0.0]))


## A dull roll of far-off rumble under everything: gain, start, rise, decay.
static func rumble(b: PackedFloat32Array, rate: int, at: float, gain: float, attack: float, tau: float,
		lp0: float, lp1: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	return S.burst(b, rate, at, gain, attack, tau, lp0, lp1, 18.0, rng)


# ------------------------------------------------------------------ roars

## THUNDERBACK, the giant ape: a deep chest bellow (two voices an octave apart) and fists drumming its chest.
static func roar_ape(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.95, 1.05)
	var b := S.make(3.5, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.12, 0.9, 0.4, 1.0, 2.5, 0.9, 3.1, 0.3, 3.4, 0.0])
	b = voice(b, rate, 0.0, 3.4, 1.0, PackedFloat32Array([0.0, 60.0 * j, 0.25, 105.0 * j, 0.9, 128.0 * j, 1.8, 110.0 * j,
		2.6, 80.0 * j, 3.3, 52.0 * j]), [380.0, 460.0, 6.0, 1.0], [850.0, 650.0, 7.0, 0.8], 27.0, 0.6, 0.25, 0.03,
		5.0, 0.012, amp, rng)
	b = voice(b, rate, 0.0, 3.4, 0.6, PackedFloat32Array([0.0, 30.0 * j, 0.25, 52.0 * j, 0.9, 64.0 * j, 1.8, 55.0 * j,
		2.6, 40.0 * j, 3.3, 26.0 * j]), [150.0, 200.0, 4.0, 1.0], [320.0, 260.0, 5.0, 0.6], 13.0, 0.5, 0.2, 0.04,
		4.0, 0.01, amp, rng)
	# the chest pounding: thump and slap, alternating hands, a little faster and softer as it goes
	var t := 0.7
	var i := 0
	while t < 2.9:
		var g := 0.85 - 0.05 * i
		b = S.thump(b, rate, t, g, 95.0 * j, 48.0, 0.03, 0.002, 0.09)
		b = S.burst(b, rate, t, 0.6 * g, 0.001, 0.05, 1200.0, 300.0, 60.0, rng)
		t += 0.26 - 0.012 * i
		i += 1
	b = rumble(b, rate, 2.9, 0.4, 0.08, 0.5, 300.0, 100.0, rng)
	b = S.echo(b, rate, 0.31, 0.3, 700.0)
	b = S.echo(b, rate, 0.77, 0.25, 450.0)
	return S.finish(b, rate, 0.89, 2.6, 16.0)


## SCORCHJAW, the fire lizard: a rasping, hissing roar, hot breath and crackling flames.
static func roar_lizard(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.95, 1.05)
	var b := S.make(3.1, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.1, 0.8, 0.45, 1.0, 2.2, 0.9, 2.7, 0.3, 3.0, 0.0])
	b = voice(b, rate, 0.0, 3.0, 1.0, PackedFloat32Array([0.0, 150.0 * j, 0.3, 270.0 * j, 1.0, 215.0 * j, 1.9, 255.0 * j,
		2.7, 120.0 * j]), [900.0, 1500.0, 5.0, 1.0], [2600.0, 1900.0, 6.0, 0.9], 52.0, 0.85, 0.65, 0.07, 6.0, 0.02,
		amp, rng)
	b = S.band(b, rate, 0.05, 2.8, 0.45, 5200.0, 3600.0, 0.7, 0.35, 0.8, rng)                 # hiss
	b = S.burst(b, rate, 0.0, 0.5, 0.45, 0.9, 2500.0, 600.0, 120.0, rng)                      # hot breath
	b = S.crackle(b, rate, 0.3, 2.5, 0.35, 110, 0.0015, 6500.0, rng, 0.0)                     # fire
	b = S.echo(b, rate, 0.27, 0.3, 1500.0)
	return S.finish(b, rate, 0.89, 2.4, 40.0)


## THE BURROWER, the sand worm: a very deep grinding groan, sand grinding in its throat.
static func roar_worm(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.95, 1.05)
	var b := S.make(3.9, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.5, 0.8, 1.3, 1.0, 2.8, 0.9, 3.5, 0.3, 3.85, 0.0])
	b = voice(b, rate, 0.0, 3.85, 1.0, PackedFloat32Array([0.0, 32.0 * j, 0.6, 48.0 * j, 1.6, 62.0 * j, 2.8, 44.0 * j,
		3.8, 28.0 * j]), [110.0, 150.0, 5.0, 1.0], [260.0, 190.0, 5.0, 0.9], 13.0, 0.8, 0.5, 0.05, 3.0, 0.015, amp, rng)
	var g := S.make(3.9, rate)
	g = S.band(g, rate, 0.3, 3.4, 1.0, 140.0, 330.0, 1.3, 1.0, 1.1, rng)                     # the grinding
	g = S.band(g, rate, 0.6, 3.0, 0.4, 600.0, 300.0, 2.0, 1.0, 1.0, rng)
	g = S.am_loop(g, rate, 9.0, 0.8)
	b = S.mix(b, g, rate, 0.0, 0.9)
	b = S.crackle(b, rate, 0.4, 3.1, 0.5, 130, 0.006, 900.0, rng, 0.0)                        # sand grains
	b = rumble(b, rate, 0.0, 0.6, 0.8, 1.4, 200.0, 70.0, rng)
	b = S.echo(b, rate, 0.4, 0.3, 350.0)
	return S.finish(b, rate, 0.89, 2.2, 14.0)


## DUSKWING, the giant moth: an eerie fluttering shriek (two voices a little apart) and chittering.
static func roar_moth(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.97, 1.03)
	var b := S.make(2.8, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.15, 0.8, 0.5, 1.0, 1.9, 0.9, 2.4, 0.4, 2.7, 0.0])
	var f0 := PackedFloat32Array([0.0, 800.0 * j, 0.25, 1500.0 * j, 0.8, 2200.0 * j, 1.4, 1750.0 * j, 2.0, 2450.0 * j,
		2.65, 1300.0 * j])
	var v1 := voice(S.make(2.8, rate), rate, 0.0, 2.7, 1.0, f0, [1700.0, 2400.0, 8.0, 1.0], [3600.0, 4300.0, 9.0, 0.9],
		30.0, 0.5, 0.3, 0.02, 8.0, 0.05, amp, rng)
	v1 = S.am_loop(v1, rate, 24.0, 0.55)                                                       # wing flutter
	b = S.mix(b, v1, rate, 0.0, 1.0)
	var v2 := voice(S.make(2.8, rate), rate, 0.0, 2.7, 0.6, PackedFloat32Array([0.0, 420.0 * j, 0.3, 780.0 * j,
		0.9, 1100.0 * j, 2.0, 900.0 * j, 2.6, 520.0 * j]), [900.0, 1300.0, 6.0, 1.0], [2100.0, 2500.0, 7.0, 0.6],
		21.0, 0.7, 0.4, 0.04, 6.0, 0.06, amp, rng)
	b = S.mix(b, v2, rate, 0.0, 1.0)
	b = S.crackle(b, rate, 0.15, 2.4, 0.5, 110, 0.0012, 6500.0, rng, 0.3)                    # chitter
	b = S.echo(b, rate, 0.21, 0.28, 3000.0)
	return S.finish(b, rate, 0.89, 2.0, 120.0)


## OLD GRANITE, the rock giant: a grinding stone groan with rock cracking and tumbling.
static func roar_golem(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.95, 1.05)
	var b := S.make(3.5, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.3, 0.9, 0.6, 1.0, 2.4, 0.9, 3.1, 0.3, 3.45, 0.0])
	b = voice(b, rate, 0.0, 3.45, 1.0, PackedFloat32Array([0.0, 48.0 * j, 0.4, 75.0 * j, 1.2, 92.0 * j, 2.2, 70.0 * j,
		3.3, 40.0 * j]), [210.0, 280.0, 4.0, 1.0], [620.0, 420.0, 5.0, 0.8], 17.0, 0.9, 0.5, 0.14, 4.0, 0.01, amp, rng)
	var g := S.make(3.5, rate)
	g = S.band(g, rate, 0.2, 3.1, 1.0, 260.0, 720.0, 1.0, 0.5, 0.9, rng)
	g = S.band(g, rate, 0.4, 2.8, 0.35, 1700.0, 1000.0, 3.0, 0.6, 0.8, rng)                  # stone scraping stone
	g = S.am_loop(g, rate, 13.0, 0.85)
	b = S.mix(b, g, rate, 0.0, 0.8)
	for t in [0.55, 1.35, 2.2, 2.85]:                                                         # cracks
		var tt: float = t + rng.randf_range(-0.05, 0.05)
		b = S.nwave(b, rate, tt, 0.35, 0.002)
		b = S.burst(b, rate, tt, 0.7, 0.0004, 0.03, 4500.0, 1200.0, 200.0, rng)
		b = S.ring(b, rate, tt, 0.3, PackedFloat32Array([420.0 * j, 1.0, 0.07, 980.0 * j, 0.6, 0.05, 1900.0 * j, 0.4,
			0.03]))
		b = S.thump(b, rate, tt, 0.5, 110.0, 55.0, 0.02, 0.001, 0.07)
	b = S.crackle(b, rate, 0.5, 2.9, 0.3, 90, 0.003, 3500.0, rng, 0.5)                        # gravel falling
	b = S.echo(b, rate, 0.33, 0.3, 800.0)
	return S.finish(b, rate, 0.89, 2.4, 20.0)


## A roar from far away: a thin low wail with a growl, rolling off over the hills. No highs.
static func far_roar(rate: int, rng: RandomNumberGenerator, sec: float, f_from: float, f_to: float, rasp: float,
		grow_hz: float) -> PackedFloat32Array:
	var k := rng.randf_range(0.95, 1.05)
	var b := S.make(sec + 0.6, rate)
	b = S.tone(b, rate, 0.05, sec * 0.8, 0.9, f_from * k, f_to * k, 0.4, sec * 0.35, 0.7, 0.35, 4.5, 0.02)
	b = S.band(b, rate, 0.05, sec * 0.75, 0.5 * rasp, f_from * 3.0, f_to * 3.0, 1.0, 0.45, sec * 0.3, rng)
	b = S.am_loop(b, rate, grow_hz, 0.5)
	b = rumble(b, rate, 0.0, 0.5, 0.35, 0.9, 300.0, 100.0, rng)
	b = S.echo(b, rate, 0.55 * k, 0.35, 300.0)
	b = S.lowpass(b, rate, 1100.0, 2)
	b = fade_out(b, rate, sec * 0.75)
	return S.finish(b, rate, 0.89, 2.0 if f_from < 300.0 else 0.0, 12.0 if f_from < 300.0 else 70.0)   # (the moth's high wail: no soft clipping, it would skew its mean)


# ------------------------------------------------------------------ hurt and death

## A short pained grunt-cry (the game pitches it per monster).
static func monster_hurt(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.9, 1.1)
	var b := S.make(0.75, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.025, 1.0, 0.3, 0.9, 0.55, 0.5, 0.72, 0.0])
	b = voice(b, rate, 0.0, 0.72, 1.0, PackedFloat32Array([0.0, 140.0 * j, 0.1, 340.0 * j, 0.3, 300.0 * j, 0.72, 140.0 * j]),
		[650.0, 900.0, 5.0, 1.0], [1700.0, 1300.0, 6.0, 0.7], 36.0, 0.55, 0.3, 0.05, 6.0, 0.02, amp, rng)
	b = voice(b, rate, 0.0, 0.72, 0.5, PackedFloat32Array([0.0, 70.0 * j, 0.1, 170.0 * j, 0.3, 150.0 * j, 0.72, 70.0 * j]),
		[300.0, 400.0, 4.0, 1.0], [800.0, 600.0, 5.0, 0.5], 22.0, 0.5, 0.3, 0.04, 5.0, 0.02, amp, rng)
	b = S.thump(b, rate, 0.0, 0.4, 90.0, 50.0, 0.03, 0.003, 0.08)
	b = S.echo(b, rate, 0.13, 0.2, 1200.0)
	return S.finish(b, rate, 0.89, 2.0, 40.0)


## A long falling cry that gives out, then the heavy collapse and a rumble of settling rubble (4.6 s).
static func monster_death(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.95, 1.05)
	var b := S.make(4.8, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.1, 1.0, 2.2, 0.95, 3.0, 0.5, 3.7, 0.0])
	b = voice(b, rate, 0.0, 3.7, 1.0, PackedFloat32Array([0.0, 170.0 * j, 0.3, 270.0 * j, 1.0, 220.0 * j, 2.2, 120.0 * j,
		3.1, 66.0 * j, 3.7, 36.0 * j]), [600.0, 250.0, 5.0, 1.0], [1500.0, 600.0, 6.0, 0.7], 20.0, 0.55, 0.3, 0.05, 5.0,
		0.025, amp, rng)
	b = voice(b, rate, 0.0, 3.7, 0.6, PackedFloat32Array([0.0, 85.0 * j, 0.3, 135.0 * j, 1.0, 110.0 * j, 2.2, 60.0 * j,
		3.1, 33.0 * j, 3.7, 20.0 * j]), [250.0, 150.0, 4.0, 1.0], [600.0, 300.0, 5.0, 0.5], 12.0, 0.5, 0.3, 0.05, 4.0,
		0.02, amp, rng)
	# the collapse
	b = S.nwave(b, rate, 3.4, 0.25, 0.004)
	b = S.thump(b, rate, 3.4, 1.4, 75.0, 26.0, 0.1, 0.004, 0.45)
	b = S.burst(b, rate, 3.4, 1.0, 0.01, 0.5, 700.0, 100.0, 20.0, rng)
	b = rumble(b, rate, 3.5, 0.8, 0.15, 0.9, 300.0, 80.0, rng)
	b = S.crackle(b, rate, 3.45, 1.2, 0.3, 90, 0.003, 3000.0, rng)
	b = S.thump(b, rate, 3.85, 0.4, 70.0, 35.0, 0.03, 0.002, 0.15)                             # a last tumble
	b = S.echo(b, rate, 0.42, 0.3, 500.0)
	b = fade_out(b, rate, 4.2)
	return S.finish(b, rate, 0.89, 2.2, 14.0)


# ------------------------------------------------------------------ steps, swings, slams

## A giant footfall: sub-bass thud, ground rumble and a little falling debris.
static func monster_step(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(1.4, rate)
	b = S.thump(b, rate, 0.0, 1.2, 70.0 * k, 29.0, 0.05, 0.004, 0.2)
	b = S.thump(b, rate, 0.0, 0.6, 120.0 * k, 55.0, 0.02, 0.002, 0.08)
	b = S.burst(b, rate, 0.0, 0.9, 0.004, 0.22, 380.0, 90.0, 22.0, rng)
	b = rumble(b, rate, 0.1, 0.45, 0.12, 0.55, 220.0, 70.0, rng)
	b = S.crackle(b, rate, 0.1, 0.9, 0.2, 28, 0.003, 2500.0, rng)
	b = S.echo(b, rate, 0.37 * k, 0.28, 400.0)
	return S.finish(b, rate, 0.89, 2.6, 14.0)


static func far_step(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(1.7, rate)
	b = S.burst(b, rate, 0.0, 1.0, 0.012, 0.3, 240.0 * k, 80.0, 20.0, rng)
	b = S.thump(b, rate, 0.0, 1.0, 45.0 * k, 24.0, 0.07, 0.01, 0.3)
	b = rumble(b, rate, 0.25, 0.3, 0.15, 0.5, 150.0, 70.0, rng)
	b = S.echo(b, rate, 0.45 * k, 0.3, 250.0)
	return S.finish(b, rate, 0.89, 2.0, 12.0)


## A huge limb or tail swung through the air (0.8 s): the rush rises, passes and falls away, with a deep whump.
static func monster_whoosh(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(0.85, rate)
	b = S.band(b, rate, 0.0, 0.5, 1.0, 200.0 * k, 650.0 * k, 0.8, 0.3, 0.12, rng)
	b = S.band(b, rate, 0.35, 0.5, 1.0, 700.0 * k, 170.0 * k, 0.8, 0.1, 0.38, rng)
	b = S.band(b, rate, 0.1, 0.65, 0.35, 1800.0, 900.0, 1.2, 0.3, 0.3, rng)
	b = S.tone(b, rate, 0.2, 0.5, 0.5, 80.0 * k, 45.0, 0.2, 0.25, 0.3, 0.0)
	return S.finish(b, rate, 0.89, 1.4, 25.0)


## A fist or foot smashing the ground: a deep boom with dirt and rock raining down (no explosive crack).
static func monster_slam(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.0, rate)
	b = S.thump(b, rate, 0.0, 1.3, 68.0 * k, 27.0, 0.07, 0.004, 0.35)
	b = S.burst(b, rate, 0.0, 1.0, 0.005, 0.4, 420.0, 80.0, 20.0, rng)
	b = S.burst(b, rate, 0.0, 0.5, 0.003, 0.12, 1800.0, 500.0, 120.0, rng)                    # dirt
	b = rumble(b, rate, 0.1, 0.5, 0.1, 0.7, 250.0, 70.0, rng)
	b = S.crackle(b, rate, 0.1, 1.5, 0.3, 100, 0.003, 3000.0, rng)
	for _i in 4:                                                                              # rocks coming down
		var t := rng.randf_range(0.3, 1.3)
		b = S.thump(b, rate, t, rng.randf_range(0.15, 0.3), rng.randf_range(100.0, 170.0), 55.0, 0.01, 0.001, 0.04)
		b = S.burst(b, rate, t, 0.15, 0.0005, 0.02, 2200.0, 800.0, 100.0, rng)
	b = S.echo(b, rate, 0.42 * k, 0.3, 400.0)
	return S.finish(b, rate, 0.89, 2.8, 14.0)


static func far_slam(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.3, rate)
	b = S.burst(b, rate, 0.0, 1.0, 0.015, 0.4, 260.0 * k, 80.0, 20.0, rng)
	b = S.thump(b, rate, 0.0, 1.0, 48.0 * k, 22.0, 0.08, 0.01, 0.4)
	b = rumble(b, rate, 0.3, 0.3, 0.2, 0.6, 160.0, 70.0, rng)
	b = S.echo(b, rate, 0.55 * k, 0.3, 250.0)
	return S.finish(b, rate, 0.89, 2.0, 12.0)


# ------------------------------------------------------------------ rocks

## A boulder wrenched out of the ground and flung: ripping roots, grinding stone, the throw's whoosh.
static func rock_throw(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(1.25, rate)
	b = S.band(b, rate, 0.0, 0.75, 0.9, 350.0 * k, 1100.0 * k, 2.0, 0.5, 0.1, rng)           # grinding stone
	b = S.crackle(b, rate, 0.0, 0.8, 0.5, 90, 0.003, 3000.0, rng, -0.4)                       # tearing and gravel
	b = S.ring(b, rate, 0.28, 0.25, PackedFloat32Array([180.0 * k, 1.0, 0.08, 410.0 * k, 0.6, 0.06]))
	b = S.thump(b, rate, 0.3, 0.6, 110.0, 50.0, 0.03, 0.002, 0.1)                             # it comes free
	b = S.burst(b, rate, 0.3, 0.5, 0.002, 0.06, 2800.0, 800.0, 100.0, rng)
	b = S.nwave(b, rate, 0.3, 0.2, 0.002)
	b = S.band(b, rate, 0.7, 0.5, 0.7, 250.0 * k, 900.0 * k, 0.8, 0.12, 0.3, rng)            # the throw
	b = S.tone(b, rate, 0.72, 0.4, 0.3, 70.0, 45.0, 0.1, 0.2, 0.3, 0.0)
	return S.finish(b, rate, 0.89, 1.8, 25.0)


## A boulder crashing into the ground or a tank: a crunch, rock breaking and a rumble.
static func rock_smash(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(1.6, rate)
	b = S.thump(b, rate, 0.0, 1.2, 105.0 * k, 38.0, 0.05, 0.003, 0.2)
	b = S.nwave(b, rate, 0.0, 0.3, 0.003)
	b = S.burst(b, rate, 0.0, 0.9, 0.001, 0.09, 3000.0, 400.0, 70.0, rng)                      # the crunch
	for _i in 5:                                                                              # pieces breaking and landing
		var t := 0.03 + pow(rng.randf(), 1.3) * 0.9
		var f := rng.randf_range(250.0, 900.0)
		var g := rng.randf_range(0.15, 0.35)
		b = S.ring(b, rate, t, g, PackedFloat32Array([f, 1.0, rng.randf_range(0.04, 0.1), f * 2.3, 0.5, 0.05]))
		b = S.thump(b, rate, t, g * 1.5, rng.randf_range(90.0, 160.0), 50.0, 0.01, 0.001, 0.05)
	b = S.crackle(b, rate, 0.05, 1.3, 0.3, 110, 0.003, 3500.0, rng)
	b = rumble(b, rate, 0.05, 0.6, 0.06, 0.55, 300.0, 90.0, rng)
	b = S.echo(b, rate, 0.31 * k, 0.28, 600.0)
	return S.finish(b, rate, 0.89, 2.6, 16.0)


static func far_smash(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.0, rate)
	b = S.burst(b, rate, 0.0, 1.0, 0.01, 0.28, 300.0 * k, 90.0, 20.0, rng)
	b = S.thump(b, rate, 0.0, 0.9, 55.0 * k, 28.0, 0.06, 0.008, 0.25)
	b = S.crackle(b, rate, 0.1, 0.8, 0.12, 25, 0.004, 1200.0, rng)
	b = S.echo(b, rate, 0.4 * k, 0.3, 250.0)
	return S.finish(b, rate, 0.89, 2.0, 12.0)


# ------------------------------------------------------------------ fire, wings, earth

## LOOP: a roaring blowtorch rush: low roar, hot hiss and a flickering crackle.
static func fire_breath(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(2.0 * rate)
	var white := S.noise_loop(n, rng)
	var low := S.normalize(S.lowpass_loop(white.duplicate(), rate, 450.0, 2))
	var mid := S.normalize(S.lowpass_loop(white.duplicate(), rate, 2200.0, 1))
	var hiss := S.normalize(S.highpass_loop(S.lowpass_loop(white.duplicate(), rate, 6500.0, 1), rate, 2500.0))
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		b[i] = 1.0 * low[i] + 0.8 * mid[i] + 0.3 * hiss[i]
	b = S.am_loop(b, rate, 7.0, 0.22)
	b = S.am_loop(b, rate, 13.0, 0.18, 1.3)
	b = S.am_loop(b, rate, 2.0, 0.15, 0.6)
	var pop := PackedFloat32Array()                                                           # fire pops
	pop.resize(70)
	for i in 70:
		pop[i] = rng.randf_range(-1.0, 1.0) * exp(-float(i) / 14.0)
	for _i in 36:
		b = S.add_wrapped(b, pop, rng.randi_range(100, n - 200), rng.randf_range(0.3, 1.0) * 0.9)   # (never across the seam)
	b = S.drive_loop(b, 1.6)
	return S.finish_loop(b, 0.85)


## One huge soft wing beat: a deep whump of air, no sharp attack (0.7 s).
static func wing_beat(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.92, 1.08)
	var b := S.make(0.8, rate)
	b = S.burst(b, rate, 0.0, 1.0, 0.11, 0.14, 260.0 * k, 80.0, 25.0, rng)
	b = S.thump(b, rate, 0.04, 1.0, 58.0 * k, 38.0, 0.12, 0.09, 0.16)
	b = S.band(b, rate, 0.02, 0.6, 0.6, 300.0 * k, 130.0, 0.7, 0.12, 0.4, rng)
	b = S.band(b, rate, 0.1, 0.4, 0.15, 1100.0, 500.0, 0.8, 0.12, 0.25, rng)
	return S.finish(b, rate, 0.89, 1.3, 20.0)


## LOOP: deep moving earth with grinding and sand hissing.
static func burrow_rumble(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := int(2.0 * rate)
	var deep := S.normalize(S.lowpass_loop(S.noise_loop(n, rng), rate, 75.0, 2))
	deep = S.sine_loop(deep, rate, 38.0, 0.5, 0.0, 0.0, 0.5, 0.04)
	var grind := S.lowpass_loop(S.noise_loop(n, rng), rate, 420.0, 2)
	grind = S.normalize(S.resonate_loop(grind, rate, 170.0, 3.0, 1.5))
	grind = S.am_loop(grind, rate, 5.0, 0.6)
	var sand := S.normalize(S.highpass_loop(S.lowpass_loop(S.noise_loop(n, rng), rate, 4600.0, 1), rate, 1800.0))
	sand = S.am_loop(sand, rate, 1.0, 0.5, 0.5)
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		b[i] = deep[i] + 0.55 * grind[i] + 0.3 * sand[i]
	return S.finish_loop(b, 0.85)


## The ground bursting open: a swelling groan of earth, then the eruption of sand and rock (2 s).
static func monster_emerge(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.2, rate)
	b = S.burst(b, rate, 0.0, 0.8, 0.4, 0.5, 450.0, 90.0, 20.0, rng)                          # the swell
	b = S.thump(b, rate, 0.2, 1.0, 55.0 * k, 28.0, 0.1, 0.18, 0.45)
	b = S.band(b, rate, 0.0, 0.5, 0.4, 120.0, 260.0, 1.0, 0.4, 0.05, rng)
	b = S.burst(b, rate, 0.45, 1.0, 0.025, 0.3, 3500.0, 350.0, 50.0, rng)                      # the eruption
	b = S.band(b, rate, 0.45, 1.6, 0.4, 3200.0, 1400.0, 0.6, 0.05, 1.0, rng)                  # sand hiss
	b = S.thump(b, rate, 0.45, 1.1, 62.0 * k, 26.0, 0.08, 0.01, 0.35)
	b = S.crackle(b, rate, 0.45, 1.6, 0.3, 160, 0.003, 3500.0, rng, 1.0)
	for _i in 4:
		var t := rng.randf_range(0.7, 1.6)
		b = S.thump(b, rate, t, rng.randf_range(0.2, 0.4), rng.randf_range(90.0, 150.0), 50.0, 0.01, 0.001, 0.05)
	b = S.echo(b, rate, 0.4 * k, 0.3, 500.0)
	return S.finish(b, rate, 0.89, 2.4, 14.0)


static func far_emerge(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.6, rate)
	b = S.burst(b, rate, 0.0, 0.6, 0.45, 0.6, 250.0, 80.0, 20.0, rng)
	b = S.burst(b, rate, 0.5, 1.0, 0.04, 0.4, 320.0 * k, 90.0, 20.0, rng)
	b = S.thump(b, rate, 0.5, 1.0, 50.0 * k, 24.0, 0.08, 0.015, 0.35)
	b = S.echo(b, rate, 0.5 * k, 0.3, 250.0)
	return S.finish(b, rate, 0.89, 2.0, 12.0)


# ------------------------------------------------------------------ small ones

## A wet-sand glob launched with a gurgle (0.6 s).
static func spit(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(0.65, rate)
	b = S.tone(b, rate, 0.0, 0.28, 0.6, 210.0 * k, 330.0 * k, 0.04, 0.08, 0.5, 0.2, 32.0, 0.35)    # gurgle
	for t in [0.0, 0.06, 0.13, 0.19]:
		b = S.thump(b, rate, t, 0.35, rng.randf_range(250.0, 400.0) * k, rng.randf_range(700.0, 1100.0), 0.03, 0.002, 0.03)
	b = S.band(b, rate, 0.22, 0.3, 0.7, 500.0, 2400.0 * k, 1.5, 0.03, 0.2, rng)               # launched
	b = S.crackle(b, rate, 0.1, 0.5, 0.2, 35, 0.002, 5000.0, rng)                              # wet sand
	b = S.thump(b, rate, 0.5, 0.3, 380.0, 180.0, 0.02, 0.002, 0.04)
	return S.finish(b, rate, 0.89, 1.4, 60.0)


## A glowing dust cloud spreading: a shimmering, sparkling hiss (2 s).
static func dust_cloud(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.1, rate)
	var h := S.make(2.1, rate)
	h = S.band(h, rate, 0.0, 2.0, 1.0, 4200.0, 6800.0, 1.5, 0.55, 1.0, rng)
	h = S.am_loop(h, rate, 11.0, 0.55)                                                         # shimmer
	b = S.mix(b, h, rate, 0.0, 1.0)
	b = S.tone(b, rate, 0.0, 2.0, 0.12, 1250.0, 1800.0, 0.6, 1.0, 0.3, 0.0, 6.0, 0.02)
	for _i in 12:                                                                             # sparkles
		var t := rng.randf_range(0.1, 1.8)
		var f := rng.randf_range(2600.0, 7200.0)
		var tau := rng.randf_range(0.05, 0.16)
		b = S.ring(b, rate, t, rng.randf_range(0.1, 0.22), PackedFloat32Array([f, 1.0, tau, f * 1.5, 0.4, tau * 0.7]))
	b = S.crackle(b, rate, 0.1, 1.7, 0.12, 60, 0.0008, 9000.0, rng, 0.0)
	b = S.echo(b, rate, 0.19, 0.25, 6000.0)
	return S.finish(b, rate, 0.8, 1.2, 150.0)


## The ground starting to shake: a low rumble that rises, a pulsing undertone that speeds up, rattling stones (2.6 s).
static func shake_warning(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.7, rate)
	b = S.band(b, rate, 0.0, 2.6, 1.0, 55.0, 150.0, 0.8, 1.9, 0.3, rng)
	b = S.band(b, rate, 0.4, 2.2, 0.3, 300.0, 520.0, 1.0, 1.5, 0.3, rng)
	var u := S.make(2.7, rate)
	u = S.tone(u, rate, 0.0, 2.6, 1.0, 40.0, 62.0, 1.3, 0.3, 0.5, 0.2, 3.0, 0.02)
	u = pulse(u, rate, 2.5, 9.0, 0.8)                                                          # the pulse speeds up
	b = S.mix(b, u, rate, 0.0, 1.0)
	b = S.crackle(b, rate, 0.3, 2.2, 0.25, 90, 0.003, 2500.0, rng, -0.6)                       # stones rattling
	return S.finish(b, rate, 0.89, 1.6, 20.0)


# ------------------------------------------------------------------ Goat War Front: the Horned Horde
## A goat's bleat is a nasal "meh-eh-eh-eh": a buzzy voice whose pitch AND loudness shake together 9-12 times a
## second (that shiver is what makes it a goat), through "eh" resonances (about 650 and 1900 Hz).

## A goat bleat (0.5-0.8 s). Variants: 0 a nanny, 1 a big billy (lower), 2 a kid (high), 3 a grumpy one.
static func goat_bleat(rate: int, rng: RandomNumberGenerator, v: int) -> PackedFloat32Array:
	var k: float = [1.0, 0.72, 1.45, 0.85][v % 4] * rng.randf_range(0.93, 1.07)
	var dur := rng.randf_range(0.5, 0.75) * (1.15 if v == 1 else 1.0)
	var shiver := rng.randf_range(9.0, 12.0)
	var b := S.make(dur + 0.25, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.035, 1.0, dur * 0.55, 0.85, dur, 0.0])
	b = voice(b, rate, 0.0, dur, 1.0, PackedFloat32Array([0.0, 380.0 * k, dur * 0.2, 470.0 * k, dur * 0.7, 430.0 * k, dur, 330.0 * k]),
		[680.0 * minf(k, 1.2), 620.0 * minf(k, 1.2), 4.0, 1.0], [1950.0, 1750.0, 6.0, 0.8], shiver, 0.62, 0.14, 0.04, shiver, 0.05, amp, rng)
	b = S.band(b, rate, 0.0, dur * 0.9, 0.05, 3000.0, 2600.0, 2.0, 0.02, 0.2, rng)      # the breathy edge
	b = S.echo(b, rate, 0.09, 0.12, 2500.0)
	return S.finish(b, rate, 0.89, 1.5)


## The battle cry: a loud, long, angry "BAAAAH!" that rises and then breaks (1-1.3 s); variant 2 is two goats.
static func goat_baah(rate: int, rng: RandomNumberGenerator, v: int) -> PackedFloat32Array:
	var k := rng.randf_range(0.85, 1.1) * (0.8 if v == 1 else 1.0)
	var dur := rng.randf_range(1.0, 1.3)
	var b := S.make(dur + 0.6, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.05, 1.0, dur * 0.7, 1.0, dur, 0.0])
	var f0 := PackedFloat32Array([0.0, 300.0 * k, dur * 0.25, 470.0 * k, dur * 0.6, 450.0 * k, dur * 0.85, 380.0 * k, dur, 250.0 * k])
	b = voice(b, rate, 0.0, dur, 1.0, f0, [950.0, 820.0, 4.0, 1.0], [1450.0, 1250.0, 5.0, 0.8], 10.5, 0.55, 0.2, 0.06, 10.5, 0.06, amp, rng)
	b = voice(b, rate, 0.0, dur, 0.35, f0, [480.0, 420.0, 3.0, 1.0], [900.0, 800.0, 4.0, 0.5], 10.5, 0.45, 0.2, 0.05, 10.5, 0.05, amp, rng)
	if v == 2:
		var f1 := PackedFloat32Array([0.0, 380.0 * k, dur * 0.3, 560.0 * k, dur * 0.8, 480.0 * k, dur, 300.0 * k])
		b = voice(b, rate, 0.18, dur * 0.9, 0.7, f1, [800.0, 700.0, 4.0, 1.0], [1900.0, 1700.0, 6.0, 0.8], 12.0, 0.6, 0.15, 0.05, 12.0, 0.05, amp, rng)
	b = S.echo(b, rate, 0.11, 0.18, 2200.0)
	return S.finish(b, rate, 0.89, 2.5)


## Hit: a short high squeal (0.35 s).
static func goat_hurt(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.15)
	var b := S.make(0.5, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.015, 1.0, 0.2, 0.8, 0.34, 0.0])
	b = voice(b, rate, 0.0, 0.34, 1.0, PackedFloat32Array([0.0, 620.0 * k, 0.07, 820.0 * k, 0.34, 480.0 * k]),
		[900.0, 800.0, 4.0, 1.0], [2300.0, 2000.0, 6.0, 0.8], 14.0, 0.5, 0.2, 0.05, 14.0, 0.05, amp, rng)
	return S.finish(b, rate, 0.89, 2.0)


## Down: a long bleat that falls and runs out of breath, then a thud (1.1 s).
static func goat_death(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(1.3, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.03, 1.0, 0.5, 0.7, 0.9, 0.0])
	b = voice(b, rate, 0.0, 0.9, 1.0, PackedFloat32Array([0.0, 520.0 * k, 0.15, 560.0 * k, 0.6, 330.0 * k, 0.9, 200.0 * k]),
		[700.0, 500.0, 4.0, 1.0], [1900.0, 1400.0, 6.0, 0.8], 11.0, 0.6, 0.2, 0.05, 8.0, 0.06, amp, rng)
	b = S.thump(b, rate, 0.92, 0.35, 120.0, 60.0, 0.02, 0.004, 0.07)
	return S.finish(b, rate, 0.89, 1.5)


## The Bleater's war horn: a ram's-horn blast, low and brassy, rising at the start, with an echo off the hills (2 s).
static func goat_horn(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.8, rate)
	var amp := PackedFloat32Array([0.0, 0.0, 0.12, 0.8, 0.3, 1.0, 1.5, 0.9, 1.75, 0.0])
	var f0 := PackedFloat32Array([0.0, 140.0, 0.2, 175.0, 1.4, 180.0, 1.75, 165.0])
	b = voice(b, rate, 0.0, 1.75, 1.0, f0, [520.0, 560.0, 3.0, 1.0], [1250.0, 1300.0, 4.0, 0.7], 0.0, 0.0, 0.07, 0.006, 5.0, 0.008, amp, rng)
	b = voice(b, rate, 0.0, 1.75, 0.4, PackedFloat32Array([0.0, 280.0, 0.2, 350.0, 1.4, 360.0, 1.75, 330.0]),
		[1100.0, 1150.0, 4.0, 1.0], [2500.0, 2600.0, 5.0, 0.5], 0.0, 0.0, 0.05, 0.006, 5.0, 0.008, amp, rng)
	b = S.echo(b, rate, 0.42, 0.35, 1400.0)
	return S.finish(b, rate, 0.89, 2.2)


## A headbutt: a hollow BONK (horns on helmet: a clang of the cooking pot) and a thud.
static func headbutt(rate: int, rng: RandomNumberGenerator, v: int) -> PackedFloat32Array:
	var b := S.make(0.6, rate)
	b = S.thump(b, rate, 0.0, 0.9, 260.0, 90.0, 0.015, 0.002, 0.06)
	var f := rng.randf_range(0.92, 1.08) * (1.0 if v == 0 else 1.25)
	b = S.ring(b, rate, 0.0, 0.5, PackedFloat32Array([620.0 * f, 1.0, 0.16, 1490.0 * f, 0.6, 0.09, 2650.0 * f, 0.4, 0.05, 3900.0 * f, 0.2, 0.03]))
	b = S.nwave(b, rate, 0.0, 0.3, 0.002)
	return S.finish(b, rate, 0.89, 2.5)
