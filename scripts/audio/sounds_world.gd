extends RefCounted
## Explosions, impacts and vehicle/world sounds for the Sfx autoload, all made in code.
## make(name, variant, rate, rng) returns finished samples.
## An explosion is: the N-wave crack of the shock front, a bright snap, a noise body that darkens as it fades,
## a sub-bass boom gliding down, a slow rumble that swells after the bang, dirt and debris raining down, and
## echoes rolling back off the hills. "far_boom" / "far_gun" are what the big ones sound like from kilometres away.

const S := preload("res://scripts/audio/synth.gd")

# nw [gain, width]  snap [gain, tau, lp, hp]  body [gain, attack, tau, lp0, lp1, hp]  boom [gain, f0, f1, glide, tau]
# rumble [gain, at, attack, tau, lp0, lp1]  debris [count, from, dur, gain]  echo [delay, feedback, lp, ...]
const SMALL := {"len": 1.6, "nw": [0.9, 0.002], "snap": [0.5, 0.004, 8000.0, 1000.0],
	"body": [1.0, 0.001, 0.09, 4000.0, 400.0, 40.0], "boom": [1.0, 90.0, 35.0, 0.04, 0.15],
	"rumble": [0.35, 0.03, 0.05, 0.35, 600.0, 150.0], "debris": [40, 0.1, 1.1, 0.12],
	"echo": [0.27, 0.25, 700.0], "drive": 3.0}
const MEDIUM := {"len": 2.4, "nw": [1.0, 0.003], "snap": [0.5, 0.005, 7000.0, 900.0],
	"body": [1.0, 0.0012, 0.14, 3500.0, 300.0, 35.0], "boom": [1.2, 75.0, 28.0, 0.05, 0.25],
	"rumble": [0.45, 0.04, 0.08, 0.6, 500.0, 120.0], "debris": [70, 0.15, 1.7, 0.14],
	"echo": [0.34, 0.28, 600.0, 0.79, 0.2, 400.0], "drive": 3.2}
const BIG := {"len": 2.9, "nw": [1.0, 0.004], "snap": [0.5, 0.006, 6500.0, 800.0],
	"body": [1.0, 0.0015, 0.2, 3000.0, 220.0, 30.0], "boom": [1.3, 60.0, 22.0, 0.07, 0.4],
	"rumble": [0.55, 0.05, 0.12, 0.9, 400.0, 100.0], "debris": [110, 0.15, 2.4, 0.15],
	"echo": [0.41, 0.3, 500.0, 0.93, 0.24, 350.0, 1.5, 0.18, 250.0], "drive": 3.5}
const BOMB := {"len": 3.0, "nw": [1.0, 0.006], "snap": [0.45, 0.008, 6000.0, 700.0],
	"body": [1.0, 0.002, 0.26, 2600.0, 160.0, 25.0], "boom": [1.5, 50.0, 18.0, 0.1, 0.55],
	"rumble": [0.65, 0.06, 0.15, 1.1, 350.0, 80.0], "debris": [140, 0.2, 2.8, 0.15],
	"echo": [0.47, 0.32, 450.0, 1.06, 0.25, 300.0, 1.71, 0.2, 220.0], "drive": 4.0}
const FLAK_BURST := {"len": 1.8, "nw": [1.0, 0.0015], "snap": [0.7, 0.005, 9000.0, 1500.0],
	"body": [0.9, 0.0008, 0.05, 4000.0, 900.0, 120.0], "boom": [0.6, 140.0, 60.0, 0.02, 0.06],
	"rumble": [0.25, 0.04, 0.06, 0.5, 700.0, 200.0],
	"echo": [0.33, 0.35, 900.0, 0.71, 0.25, 600.0], "drive": 2.5}


static func make(name: String, v: int, rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	match name:
		"explosion_small": return explosion(SMALL, rate, rng)
		"explosion": return explosion(MEDIUM, rate, rng)
		"explosion_big": return explosion(BIG, rate, rng)
		"bomb": return explosion(BOMB, rate, rng)
		"flak_burst": return flak_burst(rate, rng)
		"vehicle_explode": return vehicle_explode(rate, rng)
		"far_boom": return far_boom(rate, rng)
		"far_gun": return far_gun(rate, rng)
		"impact_dirt": return impact_dirt(rate, rng)
		"impact_metal": return impact_metal(rate, rng)
		"armor_hit": return armor_hit(rate, rng)
		"penetrate": return penetrate(rate, rng)
		"impact_water": return impact_water(rate, rng)
		"ricochet": return ricochet(rate, rng)
		"crack": return crack(rate, rng)
		"debris": return debris(rate, rng)
		"tree_fall": return tree_fall(rate, rng)
		"reload_tank": return reload_tank(rate, rng)
		"reload": return reload(rate, rng)
		"torch": return torch(rate, rng)
		"jet_flyby": return jet_flyby(rate, rng, v)
		"gear": return gear(rate, rng)
		"splash_big": return splash_big(rate, rng)
		"footstep": return footstep(rate, rng)
	return PackedFloat32Array()


## One explosion from a parameter set; j/k/m nudge size, pitch and echo timing per variant.
## raw = true: not finished, just scaled to peak 1, for sounds that add more layers and finish themselves.
static func explosion(p: Dictionary, rate: int, rng: RandomNumberGenerator, extra: float = 0.0,
		raw: bool = false) -> PackedFloat32Array:
	var j := rng.randf_range(0.88, 1.12)
	var k := rng.randf_range(0.9, 1.1)
	var m := rng.randf_range(0.85, 1.15)
	var b := S.make(float(p["len"]) + extra, rate)
	var a: Array = p["nw"]
	b = S.nwave(b, rate, 0.0, a[0], a[1] * j)
	a = p["snap"]
	b = S.burst(b, rate, 0.0, a[0], 0.0003, a[1] * j, a[2] * k, a[2] * k * 0.6, a[3], rng)
	a = p["body"]
	b = S.burst(b, rate, 0.0005, a[0], a[1], a[2] * j, a[3] * k, a[4] * k, a[5], rng)
	a = p["boom"]
	b = S.thump(b, rate, 0.0, a[0], a[1] * k, a[2] * k, a[3] * j, 0.002, a[4] * j)
	a = p["rumble"]
	b = S.burst(b, rate, a[1], a[0] * rng.randf_range(0.8, 1.2), a[2], a[3] * j, a[4] * k, a[5], 20.0, rng)
	# the rumble rolls: a few late swells
	for i in 2:
		var t: float = a[1] + rng.randf_range(0.15, 0.6) * (1.0 + i)
		b = S.burst(b, rate, t, a[0] * rng.randf_range(0.3, 0.55), 0.08, float(a[3]) * 0.5, a[5] * 1.5, a[5], 20.0, rng)
	if p.has("debris"):
		a = p["debris"]
		b = S.crackle(b, rate, a[1], a[2], a[3], a[0], 0.003, 3000.0, rng)
	a = p["echo"]
	for e in range(0, a.size() - 2, 3):
		b = S.echo(b, rate, a[e] * m, a[e + 1] * rng.randf_range(0.85, 1.1), a[e + 2])
	if raw:
		return S.normalize(b)
	return S.finish(b, rate, 0.89, p["drive"], 14.0)


## Anti-aircraft shell bursting in the air: a sharp hollow crack, a short puff, shrapnel whizz and a long echo.
static func flak_burst(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := explosion(FLAK_BURST, rate, rng, 0.0, true)
	b = S.band(b, rate, 0.02, 0.25, 0.08, 3500.0, 2000.0, 2.0, 0.01, 0.2, rng)
	return S.finish(b, rate, 0.89, FLAK_BURST["drive"])


## A vehicle blowing up: a big blast, the fireball's "whoomp", ammunition cooking off and metal parts
## clanging down around it.
static func vehicle_explode(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := explosion(BIG, rate, rng, 0.1, true)
	b = S.burst(b, rate, 0.12, 0.45, 0.06, 0.4, 900.0, 200.0, 30.0, rng)       # fireball
	b = S.crackle(b, rate, 0.3, 1.6, 0.25, 50, 0.004, 2500.0, rng, 0.0)          # cook-off
	var n := rng.randi_range(7, 10)
	for _i in n:
		var t := 0.25 + pow(rng.randf(), 1.4) * 2.4
		var f := rng.randf_range(350.0, 1400.0)
		var g := rng.randf_range(0.12, 0.3) * (1.0 - 0.25 * t / 2.6)
		b = S.ring(b, rate, t, g, PackedFloat32Array([f, 1.0, rng.randf_range(0.06, 0.18),
			f * 2.42, 0.6, 0.07, f * 3.87, 0.4, 0.04, f * 5.3, 0.25, 0.025]))
		b = S.thump(b, rate, t, g * 1.5, 160.0, 80.0, 0.01, 0.001, 0.025)
		b = S.burst(b, rate, t, g, 0.0002, 0.006, 4000.0, 2000.0, 300.0, rng)
	return S.finish(b, rate, 0.89, 3.0, 14.0)


## A big explosion kilometres away: no crack (the air ate the highs), just a dull thud and a long rolling
## rumble, like distant thunder.
static func far_boom(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.9, rate)
	b = S.burst(b, rate, 0.0, 1.0, 0.015, 0.35, 450.0 * k, 120.0, 25.0, rng)
	b = S.thump(b, rate, 0.0, 1.0, 48.0 * k, 22.0, 0.08, 0.01, 0.5)
	var t := 0.15
	while t < 1.8:
		b = S.burst(b, rate, t, rng.randf_range(0.25, 0.55) * (1.0 - t / 2.4), rng.randf_range(0.1, 0.25),
			rng.randf_range(0.3, 0.6), 260.0, 110.0, 25.0, rng)
		t += rng.randf_range(0.2, 0.45)
	b = S.echo(b, rate, 0.6 * k, 0.3, 300.0)
	return S.finish(b, rate, 0.89, 2.0, 12.0)


## A big gun far away: a dull "thoom" with a rolling echo.
static func far_gun(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.9, 1.1)
	var b := S.make(2.0, rate)
	b = S.burst(b, rate, 0.0, 1.0, 0.008, 0.12, 600.0 * k, 200.0, 30.0, rng)
	b = S.thump(b, rate, 0.0, 0.9, 60.0 * k, 30.0, 0.04, 0.005, 0.2)
	b = S.burst(b, rate, 0.3 * k, 0.35, 0.06, 0.3, 300.0, 150.0, 30.0, rng)
	b = S.burst(b, rate, 0.7 * k, 0.22, 0.1, 0.35, 280.0, 120.0, 30.0, rng)
	b = S.echo(b, rate, 0.45 * k, 0.3, 350.0)
	return S.finish(b, rate, 0.89, 1.8, 12.0)


## A bullet into earth: a dull thud and a spray of dirt.
static func impact_dirt(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.85, 1.15)
	var b := S.make(0.4, rate)
	b = S.thump(b, rate, 0.0, 0.8, 140.0 * k, 60.0 * k, 0.01, 0.0005, 0.025)
	b = S.burst(b, rate, 0.0, 0.7, 0.0005, 0.018, 2500.0 * k, 800.0, 150.0, rng)
	b = S.crackle(b, rate, 0.01, 0.28, 0.2, 18, 0.002, 5000.0, rng)
	b = S.band(b, rate, 0.003, 0.25, 0.15, 3000.0, 2200.0, 0.8, 0.005, 0.2, rng)
	return S.finish(b, rate, 0.89, 1.5)


## A bullet pinging off steel.
static func impact_metal(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var f := rng.randf_range(1800.0, 3200.0)
	var b := S.make(0.45, rate)
	b = S.nwave(b, rate, 0.0, 0.5, 0.0002)
	b = S.burst(b, rate, 0.0, 0.6, 0.0001, 0.002, 15000.0, 9000.0, 3000.0, rng)
	b = S.ring(b, rate, 0.0, 0.35, PackedFloat32Array([f, 1.0, rng.randf_range(0.05, 0.08), f * 1.58, 0.6, 0.045,
		f * 2.43, 0.45, 0.03, f * 3.31, 0.3, 0.02]))
	b = S.thump(b, rate, 0.0, 0.2, 320.0, 250.0, 0.01, 0.0003, 0.01)
	return S.finish(b, rate)


## A shell clanging off armour it didn't get through: a big bell-like clang with a thud.
static func armor_hit(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var f := rng.randf_range(380.0, 520.0)
	var b := S.make(1.3, rate)
	b = S.nwave(b, rate, 0.0, 0.9, 0.001)
	b = S.burst(b, rate, 0.0, 0.6, 0.0002, 0.006, 7000.0, 4000.0, 800.0, rng)
	b = S.thump(b, rate, 0.0, 0.8, 160.0, 70.0, 0.02, 0.001, 0.05)
	b = S.ring(b, rate, 0.0, 0.4, PackedFloat32Array([f, 1.0, 0.45, f * 2.32, 0.7, 0.3, f * 3.71, 0.5, 0.22,
		f * 5.15, 0.35, 0.15, f * 6.9, 0.25, 0.1]))
	b = S.burst(b, rate, 0.0, 0.25, 0.001, 0.08, 3000.0, 1500.0, 400.0, rng)
	b = S.echo(b, rate, 0.18, 0.2, 1500.0)
	return S.finish(b, rate, 0.89, 1.8)


## A shell punching through armour: a heavy thud, grinding crunch and tearing metal.
static func penetrate(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.9, rate)
	b = S.nwave(b, rate, 0.0, 1.0, 0.0015)
	b = S.thump(b, rate, 0.0, 1.0, 120.0, 45.0, 0.03, 0.001, 0.07)
	for _i in rng.randi_range(5, 8):
		b = S.burst(b, rate, rng.randf_range(0.0, 0.12), rng.randf_range(0.4, 0.8), 0.0005,
			rng.randf_range(0.01, 0.03), 3000.0, 1200.0, 100.0, rng)
	b = S.band(b, rate, 0.01, 0.35, 0.4, 2500.0, 1200.0, 2.5, 0.005, 0.3, rng)
	b = S.ring(b, rate, 0.0, 0.25, PackedFloat32Array([220.0, 1.0, 0.15, 510.0, 0.7, 0.12, 900.0, 0.5, 0.08]))
	b = S.crackle(b, rate, 0.05, 0.6, 0.15, 30, 0.003, 3000.0, rng)
	b = S.echo(b, rate, 0.2, 0.2, 1000.0)
	return S.finish(b, rate, 0.89, 2.5)


## A bullet into water: a little splash, a bubbly plop and droplets.
static func impact_water(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.85, 1.15)
	var b := S.make(0.55, rate)
	b = S.band(b, rate, 0.0, 0.3, 0.8, 2500.0 * k, 1500.0 * k, 0.7, 0.003, 0.27, rng)
	b = S.thump(b, rate, 0.01, 0.4, 400.0 * k, 900.0 * k, 0.03, 0.002, 0.04)
	b = S.crackle(b, rate, 0.05, 0.4, 0.15, 14, 0.003, 6000.0, rng)
	return S.finish(b, rate, 0.89, 1.2)


## A ricochet: a tick and a whining bullet tumbling away (pitch falling, fluttering).
static func ricochet(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var f := rng.randf_range(2600.0, 4200.0)
	var dur := rng.randf_range(0.4, 0.6)
	var b := S.make(0.7, rate)
	b = S.nwave(b, rate, 0.0, 0.5, 0.0002)
	b = S.burst(b, rate, 0.0, 0.5, 0.0001, 0.002, 14000.0, 9000.0, 2500.0, rng)
	b = S.tone(b, rate, 0.004, dur, 0.5, f, f * rng.randf_range(0.45, 0.65), 0.01, dur * 0.6, 0.15, 0.0,
		rng.randf_range(25.0, 45.0), 0.03)
	b = S.band(b, rate, 0.004, dur, 0.25, f, f * 0.55, 6.0, 0.01, dur * 0.6, rng)
	return S.finish(b, rate)


## A supersonic bullet passing close by: the sharp N-wave "snap" and a tiny zip.
static func crack(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.18, rate)
	b = S.nwave(b, rate, 0.0, 1.0, rng.randf_range(0.0003, 0.0006))
	b = S.burst(b, rate, 0.0, 0.5, 0.0001, 0.0015, 16000.0, 12000.0, 3000.0, rng)
	b = S.band(b, rate, 0.0, 0.06, 0.15, 4000.0, 2500.0, 1.5, 0.001, 0.05, rng)
	b = S.echo(b, rate, 0.035, 0.15, 4000.0)
	return S.finish(b, rate)


## Debris raining down after a blast: thuds, stone ticks and metal clinks, thinning out.
static func debris(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.4, rate)
	for _i in rng.randi_range(8, 12):
		var t := 0.05 + pow(rng.randf(), 1.3) * 1.1
		var g := rng.randf_range(0.3, 0.8) * (1.0 - 0.5 * t)
		match rng.randi() % 3:
			0:
				b = S.thump(b, rate, t, g, rng.randf_range(100.0, 200.0), 60.0, 0.01, 0.0005, 0.02)
				b = S.burst(b, rate, t, g * 0.5, 0.0003, 0.01, 2000.0, 800.0, 100.0, rng)
			1:
				var f := rng.randf_range(1500.0, 4000.0)
				b = S.ring(b, rate, t, g * 0.3, PackedFloat32Array([f, 1.0, 0.02, f * 1.7, 0.5, 0.012]))
				b = S.burst(b, rate, t, g * 0.4, 0.0001, 0.003, 6000.0, 4000.0, 800.0, rng)
			_:
				var f := rng.randf_range(700.0, 1600.0)
				b = S.ring(b, rate, t, g * 0.3, PackedFloat32Array([f, 1.0, 0.06, f * 2.6, 0.5, 0.04, f * 4.1, 0.3, 0.02]))
	b = S.crackle(b, rate, 0.02, 1.2, 0.1, 50, 0.002, 4000.0, rng)
	return S.finish(b, rate)


## A tree coming down: the trunk creaks, snaps, rushes through the air and crashes into the ground.
static func tree_fall(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(2.6, rate)
	# creak: stick-slip clicks of the wood speeding up, each ringing the trunk's resonances
	var t := 0.0
	var f := rng.randf_range(0.9, 1.1)
	while t < 0.7:
		var rate_hz := 25.0 + 55.0 * t / 0.7
		b = S.ring(b, rate, t, 0.25 * (0.4 + t), PackedFloat32Array([330.0 * f, 1.0, 0.012, 780.0 * f, 0.6, 0.009,
			1400.0 * f, 0.35, 0.006]))
		t += 1.0 / rate_hz * rng.randf_range(0.8, 1.2)
	b = S.nwave(b, rate, 0.72, 0.6, 0.002)                                       # snap
	b = S.burst(b, rate, 0.72, 0.8, 0.0003, 0.02, 5000.0, 2000.0, 200.0, rng)
	b = S.crackle(b, rate, 0.72, 0.2, 0.3, 25, 0.002, 5000.0, rng)
	b = S.band(b, rate, 0.8, 0.95, 0.5, 700.0, 300.0, 0.7, 0.5, 0.3, rng)          # rushing leaves
	b = S.crackle(b, rate, 0.8, 0.9, 0.15, 40, 0.003, 3000.0, rng, 0.0)
	b = S.thump(b, rate, 1.7, 1.0, 90.0, 40.0, 0.03, 0.002, 0.12)                # crash
	b = S.burst(b, rate, 1.7, 0.8, 0.002, 0.15, 2000.0, 400.0, 40.0, rng)
	b = S.crackle(b, rate, 1.7, 0.8, 0.2, 60, 0.003, 3500.0, rng)
	b = S.band(b, rate, 1.72, 0.6, 0.25, 2500.0, 2000.0, 0.6, 0.02, 0.5, rng)
	return S.finish(b, rate, 0.89, 1.5)


## A tank gun's breech: the shell slides in, the rammer clanks, the breech block slams shut and locks.
static func reload_tank(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.3, rate)
	b = S.band(b, rate, 0.0, 0.25, 0.3, 1200.0, 1800.0, 2.0, 0.03, 0.05, rng)
	b = S.thump(b, rate, 0.28, 0.7, 140.0, 70.0, 0.02, 0.001, 0.04)
	b = S.ring(b, rate, 0.28, 0.4, PackedFloat32Array([420.0, 1.0, 0.18, 1010.0, 0.6, 0.12, 1730.0, 0.45, 0.08,
		2650.0, 0.3, 0.05]))
	b = S.burst(b, rate, 0.28, 0.3, 0.0002, 0.004, 6000.0, 3000.0, 500.0, rng)
	b = S.nwave(b, rate, 0.62, 0.5, 0.0008)
	b = S.ring(b, rate, 0.62, 0.45, PackedFloat32Array([650.0, 1.0, 0.12, 1580.0, 0.7, 0.08, 2890.0, 0.4, 0.05]))
	b = S.thump(b, rate, 0.62, 0.6, 200.0, 100.0, 0.01, 0.001, 0.03)
	b = S.ring(b, rate, 0.8, 0.2, PackedFloat32Array([2400.0, 1.0, 0.02, 3900.0, 0.5, 0.012]))
	b = S.echo(b, rate, 0.05, 0.25, 3000.0)
	return S.finish(b, rate)


## A rifle magazine change: release click, magazine out, new one in, charging handle back and slam forward.
static func reload(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var k := rng.randf_range(0.92, 1.08)
	var b := S.make(1.1, rate)
	b = S.ring(b, rate, 0.0, 0.15, PackedFloat32Array([3200.0 * k, 1.0, 0.008, 5100.0 * k, 0.5, 0.005]))
	b = S.burst(b, rate, 0.0, 0.1, 0.0001, 0.002, 8000.0, 6000.0, 1500.0, rng)
	b = S.band(b, rate, 0.12, 0.08, 0.2, 1500.0, 900.0, 1.5, 0.01, 0.04, rng)
	b = S.ring(b, rate, 0.18, 0.25, PackedFloat32Array([1200.0 * k, 1.0, 0.03, 2700.0 * k, 0.5, 0.02]))
	b = S.band(b, rate, 0.45, 0.06, 0.2, 900.0, 1400.0, 1.5, 0.01, 0.02, rng)
	b = S.nwave(b, rate, 0.52, 0.3, 0.0003)
	b = S.ring(b, rate, 0.52, 0.4, PackedFloat32Array([900.0 * k, 1.0, 0.04, 2100.0 * k, 0.6, 0.03,
		3600.0 * k, 0.4, 0.02]))
	b = S.thump(b, rate, 0.52, 0.3, 250.0, 150.0, 0.005, 0.0005, 0.01)
	b = S.band(b, rate, 0.75, 0.07, 0.2, 2000.0, 1400.0, 1.5, 0.01, 0.03, rng)
	b = S.ring(b, rate, 0.79, 0.2, PackedFloat32Array([2600.0 * k, 1.0, 0.015]))
	b = S.nwave(b, rate, 0.86, 0.4, 0.0003)
	b = S.ring(b, rate, 0.86, 0.45, PackedFloat32Array([1500.0 * k, 1.0, 0.05, 3300.0 * k, 0.6, 0.03,
		4800.0 * k, 0.3, 0.02]))
	b = S.burst(b, rate, 0.86, 0.3, 0.0001, 0.006, 6000.0, 4000.0, 500.0, rng)
	return S.finish(b, rate)


## A repair torch: a gas hiss with fizzing sparks. 0.9 s with soft ends, so calls every ~0.7 s blend together.
static func torch(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.95, rate)
	b = S.band(b, rate, 0.0, 0.95, 0.45, 5000.0, 4600.0, 0.5, 0.12, 0.2, rng)
	b = S.band(b, rate, 0.0, 0.95, 0.3, 700.0, 650.0, 0.6, 0.12, 0.2, rng)
	b = S.crackle(b, rate, 0.05, 0.8, 0.25, 70, 0.0012, 9000.0, rng, 0.0)
	return S.finish(b, rate, 0.8)


## A jet screaming past: the whine is Doppler-shifted high as it comes and low as it goes, the roar peaks
## as it passes and a rumble trails behind it.
static func jet_flyby(rate: int, rng: RandomNumberGenerator, v: int) -> PackedFloat32Array:
	var dur := 3.4
	var b := S.make(dur, rate)
	var speed := rng.randf_range(180.0, 240.0)
	var miss := rng.randf_range(40.0, 80.0)           # closest distance
	var tp := 1.4                                     # time of the pass
	var fw := rng.randf_range(1900.0, 2400.0)         # engine whine at the source
	var n := b.size()
	var nz := S.noise
	var off := rng.randi() % (S.NOISE_SIZE - n)
	var ph := 0.0
	var ph2 := 0.0
	# the noise roar goes through a band-pass whose centre follows the Doppler shift too; the geometry and the
	# filter are worked out every 32 samples, the oscillators and filter run every sample
	var ic1 := 0.0
	var ic2 := 0.0
	var kq := 1.0 / 0.6
	var k := 0
	while k < n:
		var kend := mini(k + 32, n)
		var x := speed * (float(k) / rate - tp)
		var r := sqrt(x * x + miss * miss)
		var cosang := -x / r                          # +1 coming straight at us, -1 going away
		var dop := 343.0 / (343.0 - speed * cosang * 0.9)
		var amp := miss / r
		var g := tan(PI * minf(900.0 * dop, rate * 0.4) / rate)
		var a1 := 1.0 / (1.0 + g * (g + kq))
		var a2 := g * a1
		var a3 := g * a2
		var w1 := TAU * fw * dop / rate
		var w2 := w1 * 1.51
		var h2 := 0.15 if w2 < PI * 0.9 else 0.0
		var nv := amp * 1.6
		var wv := amp * 0.9 * (0.35 + 0.65 * maxf(cosang, 0.0))   # the whine is loudest coming in
		for i in range(k, kend):
			var v3: float = nz[off + i] - ic2
			var v1 := a1 * ic1 + a2 * v3
			ic2 += 2.0 * (a2 * ic1 + a3 * v3)
			ic1 = 2.0 * v1 - ic1
			ph += w1
			ph2 += w2
			b[i] = nv * v1 + wv * (0.35 * sin(ph) + h2 * sin(ph2))
		k = kend
	b = S.lowpass(b, rate, 5000.0)
	b = S.burst(b, rate, tp - 0.2, 0.5, 0.3, 1.0, 400.0, 100.0, 25.0, rng)      # the rumble left behind
	b = S.echo(b, rate, 0.5 + 0.1 * v, 0.25, 500.0)
	b = S.env(b, rate, PackedFloat32Array([0.0, 0.0, 0.3, 1.0, dur - 0.4, 1.0, dur, 0.0]))
	return S.finish(b, rate)


## Landing gear: a hydraulic motor whine, then the gear clunks into its lock.
static func gear(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.5, rate)
	b = S.tone(b, rate, 0.0, 0.95, 0.35, 380.0, 520.0, 0.05, 0.1, 0.3, 0.2, 9.0, 0.004)
	b = S.band(b, rate, 0.0, 0.95, 0.12, 3000.0, 3200.0, 1.0, 0.05, 0.1, rng)
	b = S.nwave(b, rate, 1.0, 0.5, 0.001)
	b = S.thump(b, rate, 1.0, 0.9, 130.0, 60.0, 0.02, 0.001, 0.06)
	b = S.ring(b, rate, 1.0, 0.4, PackedFloat32Array([300.0, 1.0, 0.15, 760.0, 0.6, 0.1, 1350.0, 0.4, 0.06]))
	b = S.ring(b, rate, 1.12, 0.2, PackedFloat32Array([2000.0, 1.0, 0.02, 3100.0, 0.5, 0.012]))
	return S.finish(b, rate)


## Something big hitting water: a slap, a deep "bloomp", a sheet of spray and water raining back down.
static func splash_big(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(1.8, rate)
	b = S.nwave(b, rate, 0.0, 0.6, 0.002)
	b = S.burst(b, rate, 0.0, 0.8, 0.001, 0.05, 6000.0, 2000.0, 200.0, rng)
	b = S.thump(b, rate, 0.0, 0.7, 90.0, 40.0, 0.04, 0.003, 0.12)
	b = S.band(b, rate, 0.01, 1.0, 0.8, 1800.0, 1200.0, 0.6, 0.02, 0.8, rng)
	b = S.crackle(b, rate, 0.2, 1.4, 0.25, 120, 0.004, 5000.0, rng, 0.5)
	for _i in 6:
		b = S.thump(b, rate, rng.randf_range(0.1, 0.8), 0.15, 300.0, 700.0, 0.02, 0.002, 0.03)
	return S.finish(b, rate, 0.89, 1.4)


## A boot on gravel: a soft thud and a crunch.
static func footstep(rate: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := S.make(0.2, rate)
	b = S.thump(b, rate, 0.0, 0.6, 95.0 * rng.randf_range(0.9, 1.1), 55.0, 0.01, 0.002, 0.015)
	b = S.crackle(b, rate, 0.0, 0.08, 0.35, 14, 0.0015, 6000.0, rng)
	b = S.burst(b, rate, 0.002, 0.3, 0.002, 0.012, 2500.0, 1500.0, 200.0, rng)
	return S.finish(b, rate)
