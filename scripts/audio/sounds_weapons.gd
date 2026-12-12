extends RefCounted
## Gun, cannon and launcher sounds for the Sfx autoload, all made in code.
## make(name, variant, rate, rng) returns finished samples. Every variant shifts sizes, pitches and timings a bit.
## A gunshot is layers: the N-wave crack, a bright noise snap, the noise body of the muzzle blast (decaying fast and
## getting darker), a low sine "boom" gliding down, the gun's own mechanism (a metal clack), a darker reverberant
## tail and feedback echoes off the landscape. Then a soft clip for punch.

const S := preload("res://scripts/audio/synth.gd")

# nw [gain, width]  snap [gain, tau, lp, hp]  blast [gain, attack, tau, lp0, lp1, hp]  boom [gain, f0, f1, glide, tau]
# mech [gain, at, freq]  tail [gain, at, attack, tau, lp0, lp1, hp]  echo [delay, feedback, lp, ...]
const RIFLE := {"len": 0.75, "nw": [0.8, 0.00035], "snap": [0.6, 0.003, 12000.0, 2500.0],
	"blast": [0.9, 0.0004, 0.022, 5000.0, 1200.0, 90.0], "boom": [0.55, 150.0, 60.0, 0.02, 0.045],
	"mech": [0.10, 0.035, 2800.0], "tail": [0.16, 0.015, 0.03, 0.16, 1500.0, 500.0, 150.0],
	"echo": [0.11, 0.22, 1800.0, 0.27, 0.16, 1100.0], "drive": 1.6}
const SMG := {"len": 0.45, "nw": [0.5, 0.0002], "snap": [0.5, 0.002, 12000.0, 3000.0],
	"blast": [0.85, 0.0003, 0.014, 4500.0, 1500.0, 140.0], "boom": [0.4, 190.0, 85.0, 0.012, 0.025],
	"mech": [0.14, 0.022, 3300.0], "tail": [0.10, 0.01, 0.02, 0.10, 1800.0, 600.0, 180.0],
	"echo": [0.09, 0.18, 2000.0], "drive": 1.4}
const MG := {"len": 0.55, "nw": [0.7, 0.0004], "snap": [0.5, 0.003, 9000.0, 2000.0],
	"blast": [0.9, 0.0004, 0.026, 4500.0, 1100.0, 80.0], "boom": [0.6, 140.0, 55.0, 0.02, 0.05],
	"mech": [0.12, 0.03, 2300.0], "tail": [0.15, 0.015, 0.03, 0.18, 1400.0, 450.0, 120.0],
	"echo": [0.12, 0.2, 1500.0], "drive": 1.8}
const HMG := {"len": 0.8, "nw": [0.8, 0.0008], "snap": [0.4, 0.004, 8000.0, 1500.0],
	"blast": [1.0, 0.0005, 0.04, 3500.0, 700.0, 60.0], "boom": [0.8, 110.0, 40.0, 0.03, 0.08],
	"mech": [0.12, 0.045, 1600.0], "tail": [0.2, 0.02, 0.04, 0.25, 1200.0, 350.0, 80.0],
	"echo": [0.14, 0.24, 1200.0, 0.33, 0.16, 800.0], "drive": 2.0}
const SNIPER := {"len": 1.4, "nw": [1.0, 0.0007], "snap": [0.7, 0.004, 14000.0, 2000.0],
	"blast": [1.0, 0.0005, 0.05, 4500.0, 800.0, 50.0], "boom": [0.9, 120.0, 38.0, 0.03, 0.1],
	"tail": [0.25, 0.02, 0.05, 0.35, 1400.0, 300.0, 60.0],
	"echo": [0.21, 0.3, 1400.0, 0.47, 0.22, 900.0], "drive": 2.2}
const MINIGUN := {"len": 0.09, "nw": [0.5, 0.0003], "snap": [0.4, 0.002, 10000.0, 2000.0],
	"blast": [0.8, 0.0003, 0.010, 4500.0, 2000.0, 120.0], "boom": [0.45, 170.0, 90.0, 0.008, 0.014],
	"tail": [0.06, 0.005, 0.01, 0.03, 1500.0, 800.0, 150.0], "drive": 1.5}
const CHAINGUN := {"len": 0.75, "nw": [0.8, 0.0012], "snap": [0.35, 0.004, 7000.0, 1200.0],
	"blast": [1.0, 0.0006, 0.05, 3000.0, 600.0, 50.0], "boom": [0.9, 95.0, 38.0, 0.025, 0.09],
	"mech": [0.15, 0.06, 900.0], "tail": [0.22, 0.03, 0.05, 0.25, 1000.0, 300.0, 50.0],
	"echo": [0.16, 0.22, 1000.0], "drive": 2.2}
const AUTOCANNON := {"len": 1.0, "nw": [0.85, 0.0015], "snap": [0.3, 0.004, 7000.0, 1000.0],
	"blast": [1.0, 0.0007, 0.06, 2800.0, 500.0, 45.0], "boom": [1.0, 85.0, 32.0, 0.03, 0.12],
	"mech": [0.12, 0.08, 700.0], "tail": [0.25, 0.03, 0.06, 0.35, 900.0, 250.0, 45.0],
	"echo": [0.19, 0.25, 900.0, 0.41, 0.18, 600.0], "drive": 2.4}
const FLAK := {"len": 0.9, "nw": [0.9, 0.0013], "snap": [0.35, 0.004, 8000.0, 1200.0],
	"blast": [1.0, 0.0006, 0.05, 3200.0, 700.0, 50.0], "boom": [0.9, 100.0, 40.0, 0.025, 0.1],
	"mech": [0.1, 0.07, 800.0], "tail": [0.22, 0.03, 0.05, 0.3, 1000.0, 300.0, 50.0],
	"echo": [0.17, 0.25, 1000.0], "drive": 2.2}
const CANNON := {"len": 2.2, "nw": [1.0, 0.003], "snap": [0.3, 0.006, 6000.0, 900.0],
	"blast": [1.0, 0.001, 0.12, 2500.0, 280.0, 30.0], "boom": [1.2, 70.0, 26.0, 0.05, 0.22],
	"tail": [0.35, 0.04, 0.08, 0.55, 700.0, 180.0, 30.0],
	"echo": [0.31, 0.32, 700.0, 0.73, 0.24, 450.0], "drive": 2.8}
const CANNON_BIG := {"len": 3.2, "nw": [1.0, 0.004], "snap": [0.3, 0.007, 6000.0, 800.0],
	"blast": [1.0, 0.0012, 0.16, 2300.0, 220.0, 25.0], "boom": [1.3, 60.0, 22.0, 0.07, 0.3],
	"tail": [0.45, 0.05, 0.12, 0.9, 600.0, 140.0, 25.0],
	"echo": [0.38, 0.36, 600.0, 0.86, 0.3, 400.0, 1.37, 0.22, 300.0], "drive": 3.0}


static func make(name: String, _v: int, rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match name:
		"rifle": return gun(RIFLE, rate, rng)
		"smg": return gun(SMG, rate, rng)
		"mg": return gun(MG, rate, rng)
		"hmg": return gun(HMG, rate, rng)
		"sniper": return gun(SNIPER, rate, rng)
		"minigun": return gun(MINIGUN, rate, rng)
		"chaingun": return gun(CHAINGUN, rate, rng)
		"autocannon": return gun(AUTOCANNON, rate, rng)
		"flak": return gun(FLAK, rate, rng)
		"cannon": return gun(CANNON, rate, rng)
		"cannon_big": return gun(CANNON_BIG, rate, rng)
		"rotary": return rotary(rate, rng)
		"brrt": return brrt(rate, rng)
		"gl": return grenade_launcher(rate, rng)
		"rocket": return rocket(rate, rng)
		"missile": return missile(rate, rng)
		"bomb_drop": return bomb_drop(rate, rng)
	return PackedFloat32Array()


## One gunshot from a parameter set (see the constants above); j/k/m nudge size, pitch and timing per variant.
static func gun(p: Dictionary, rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var j := rng.randf_range(0.9, 1.1)      # size
	var k := rng.randf_range(0.92, 1.08)    # pitch
	var m := rng.randf_range(0.85, 1.15)    # room / echo timing
	var b := S.make(float(p["len"]) * maxf(j, 1.0), rate)
	var a: Array = p["nw"]
	b = S.nwave(b, rate, 0.0, a[0], a[1] * j)
	a = p["snap"]
	b = S.burst(b, rate, 0.0, a[0] * rng.randf_range(0.8, 1.2), 0.0002, a[1] * j, a[2] * k, a[2] * k * 0.7, a[3], rng)
	a = p["blast"]
	b = S.burst(b, rate, 0.0003, a[0], a[1], a[2] * j, a[3] * k, a[4] * k, a[5], rng)
	a = p["boom"]
	b = S.thump(b, rate, 0.0, a[0] * rng.randf_range(0.85, 1.15), a[1] * k, a[2] * k, a[3], 0.0008, a[4] * j)
	if p.has("mech"):
		a = p["mech"]
		b = clack(b, rate, a[1] * m, a[0], a[2] * rng.randf_range(0.9, 1.12), rng)
	a = p["tail"]
	b = S.burst(b, rate, a[1], a[0] * rng.randf_range(0.8, 1.2), a[2], a[3] * j, a[4] * k, a[5] * k, a[6], rng)
	if p.has("echo"):
		a = p["echo"]
		for e in range(0, a.size() - 2, 3):
			b = S.echo(b, rate, a[e] * m, a[e + 1] * rng.randf_range(0.85, 1.1), a[e + 2])
	return S.finish(b, rate, 0.89, p["drive"])


## A small metal clack (bolt carrier, belt links, breech): a tick and a few inharmonic ringing partials.
static func clack(b: PackedFloat32Array, rate: int, at: float, gain: float, f: float,
		rng: RandomNumberGenerator) -> PackedFloat32Array:
	b = S.burst(b, rate, at, gain * 0.6, 0.0001, 0.0015, 9000.0, 6000.0, 1500.0, rng)
	return S.ring(b, rate, at, gain, PackedFloat32Array([f, 1.0, 0.012, f * 1.47, 0.7, 0.009,
		f * 2.31, 0.5, 0.007, f * 3.2, 0.3, 0.005]))


## The fighter's 20 mm rotary cannon (about 100 rounds a second): one call is a 0.11 s rip of ~11 rounds
## with a short rumble after it, so calls every 0.1 s join into one continuous ripping buzz.
static func rotary(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.45, rate)
	var period := rng.randf_range(0.0095, 0.0105)
	var t := rng.randf_range(0.0, 0.003)
	var i := 0
	while t < 0.11:
		var a := 0.75 if i == 0 else rng.randf_range(0.85, 1.0)
		b = S.nwave(b, rate, t, 0.45 * a, 0.0005)
		b = S.burst(b, rate, t, 0.5 * a, 0.0002, 0.0035, 6000.0, 3000.0, 300.0, rng)
		b = S.thump(b, rate, t, 0.45 * a, 260.0, 120.0, 0.004, 0.0005, 0.007)
		t += period * rng.randf_range(0.97, 1.03)
		i += 1
	b = S.burst(b, rate, 0.004, 0.22, 0.02, 0.12, 1400.0, 500.0, 80.0, rng)    # the roar under the rounds
	b = S.burst(b, rate, 0.1, 0.12, 0.03, 0.15, 800.0, 250.0, 60.0, rng)      # rolling away
	b = S.echo(b, rate, 0.09, 0.18, 1500.0)
	return S.finish(b, rate, 0.89, 2.0)


## The ground-attack jet's 30 mm gatling (about 65 rounds a second): a deep ripping roar. One call is a
## 0.13 s piece (~8 heavy rounds) with a deep rolling tail; calls every 0.1 s join into one long BRRRT.
static func brrt(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.95, rate)
	var period := rng.randf_range(0.0148, 0.016)
	var t := rng.randf_range(0.0, 0.004)
	var i := 0
	while t < 0.125:
		var a := 0.8 if i == 0 else rng.randf_range(0.88, 1.0)
		b = S.nwave(b, rate, t, 0.55 * a, 0.0012)
		b = S.burst(b, rate, t, 0.75 * a, 0.0004, 0.011, 2600.0, 900.0, 50.0, rng)
		b = S.thump(b, rate, t, 0.95 * a, 115.0, 52.0, 0.008, 0.0008, 0.02)
		t += period * rng.randf_range(0.98, 1.02)
		i += 1
	b = S.burst(b, rate, 0.005, 0.35, 0.02, 0.16, 800.0, 300.0, 40.0, rng)   # deep roar of the burst
	b = S.burst(b, rate, 0.08, 0.3, 0.05, 0.3, 500.0, 180.0, 30.0, rng)     # rolling tail
	b = S.echo(b, rate, 0.23, 0.25, 600.0)
	return S.finish(b, rate, 0.89, 2.6)


## 40 mm grenade launcher: a hollow low "thoomp" with a little click.
static func grenade_launcher(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(0.5, rate)
	b = S.ring(b, rate, 0.0, 0.08, PackedFloat32Array([2400.0 * k, 1.0, 0.006, 3700.0 * k, 0.5, 0.004]))
	b = S.thump(b, rate, 0.002, 0.9, 270.0 * k, 115.0 * k, 0.015, 0.002, 0.03)
	b = S.burst(b, rate, 0.002, 0.5, 0.001, 0.02, 1500.0 * k, 400.0, 80.0, rng)
	b = S.burst(b, rate, 0.01, 0.08, 0.02, 0.1, 900.0, 300.0, 80.0, rng)
	b = S.echo(b, rate, 0.12 * rng.randf_range(0.85, 1.15), 0.15, 1200.0)
	return S.finish(b, rate, 0.89, 1.6)


## Rocket launch: a pop, then a hissing roar that drops in pitch as the rocket rushes away, and motor crackle.
static func rocket(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(1.5, rate)
	b = S.nwave(b, rate, 0.0, 0.6, 0.002)
	b = S.burst(b, rate, 0.0, 0.8, 0.0005, 0.03, 3000.0, 900.0, 60.0, rng)
	b = S.thump(b, rate, 0.0, 0.5, 130.0, 55.0, 0.02, 0.001, 0.05)
	b = S.band(b, rate, 0.02, 1.25, 0.75, 2300.0 * k, 1000.0 * k, 0.8, 0.03, 0.8, rng)
	b = S.burst(b, rate, 0.02, 0.4, 0.02, 0.4, 900.0, 300.0, 60.0, rng)
	b = S.crackle(b, rate, 0.03, 0.9, 0.25, 60, 0.0015, 4000.0, rng)
	b = S.echo(b, rate, 0.2 * k, 0.2, 1000.0)
	return S.finish(b, rate, 0.89, 1.5)


## Missile launch: an ignition crack, then a sustained rocket-motor roar with crackle that fades as it leaves.
static func missile(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.4, rate)
	b = S.nwave(b, rate, 0.0, 0.7, 0.0015)
	b = S.burst(b, rate, 0.0, 0.6, 0.0003, 0.008, 8000.0, 4000.0, 800.0, rng)
	var roar := S.make(2.2, rate)
	roar = S.burst(roar, rate, 0.0, 0.9, 0.02, 30.0, 1800.0 * k, 700.0 * k, 60.0, rng, 2.2)
	roar = S.band(roar, rate, 0.0, 2.1, 0.5, 1500.0 * k, 700.0 * k, 0.7, 0.05, 1.2, rng)
	roar = S.crackle(roar, rate, 0.02, 1.6, 0.3, 160, 0.002, 5000.0, rng, 0.3)
	roar = S.env(roar, rate, PackedFloat32Array([0.0, 0.0, 0.04, 1.0, 0.5, 0.8, 1.2, 0.35, 2.2, 0.0]))
	b = S.mix(b, roar, rate, 0.01, 1.0)
	b = S.thump(b, rate, 0.0, 0.4, 70.0, 40.0, 0.05, 0.01, 0.4)
	b = S.echo(b, rate, 0.25 * k, 0.25, 800.0)
	return S.finish(b, rate, 0.89, 1.8)


## A falling bomb's whistle: a tone gliding down from high to low, growing louder, with wind noise around it.
static func bomb_drop(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.6, rate)
	var w := S.make(2.6, rate)
	w = S.tone(w, rate, 0.0, 2.55, 0.8, 1500.0 * k, 700.0 * k, 0.3, 0.08, 0.25, 0.08, 7.0, 0.008)
	w = S.band(w, rate, 0.0, 2.55, 0.35, 1500.0 * k, 700.0 * k, 4.0, 0.3, 0.08, rng)
	w = S.band(w, rate, 0.0, 2.55, 0.2, 600.0, 400.0, 0.7, 0.5, 0.08, rng)
	w = S.env(w, rate, PackedFloat32Array([0.0, 0.12, 1.5, 0.45, 2.4, 1.0, 2.55, 1.0]))
	b = S.mix(b, w, rate, 0.0, 1.0)
	return S.finish(b, rate)
