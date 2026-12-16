extends RefCounted
## Aircraft: attack helicopter, scout helicopter, fighter jet and ground-attack jet (models.gd caches them).
## Origin on the ground under the middle (aircraft stand on their wheels / skids), facing -Z, +X right.
## Helicopters: "Rotor" (spins about Y: Hub, Blade1.., Disc = the blur disc), "TailRotor" (spins about X),
## "Turret" + "Turret/Gun". Jets: "Afterburner"/"Afterburner2" flame cones (+Z), "Gear" (all landing gear).

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB
const G := preload("res://scripts/battle/models_ground.gd")

const DARK_GREY := Color(0.13, 0.135, 0.14)
const FLIGHT_SUIT := Color(0.33, 0.34, 0.27)
const HELMET := Color(0.42, 0.43, 0.38)
const WHITE := Color(0.86, 0.86, 0.84)
const OLIVE_BOMB := Color(0.3, 0.32, 0.22)
const YELLOW := Color(0.85, 0.7, 0.12)


static func build(id: String, d: Dictionary) -> Node3D:
	match id:
		"attack_heli":
			return attack_heli(d)
		"scout_heli":
			return scout_heli(d)
		"attack_jet":
			return attack_jet(d)
		"gunship":
			return load("res://scripts/battle/models_gunship.gd").build(d)
	return fighter(d)


# ================================================================= shape helpers
## Eight-corner section at z: bottom (wb, yb), lower side (wm, ymd), upper side (wm, ymu), top (wt, yt).
static func oct(z: float, yb: float, ymd: float, ymu: float, yt: float, wb: float, wm: float, wt: float) -> PackedVector3Array:
	return PackedVector3Array([Vector3(-wb, yb, z), Vector3(wb, yb, z), Vector3(wm, ymd, z), Vector3(wm, ymu, z),
		Vector3(wt, yt, z), Vector3(-wt, yt, z), Vector3(-wm, ymu, z), Vector3(-wm, ymd, z)])


## A superellipse ring at z (n = 2 ellipse, bigger = boxier).
static func sring(z: float, cy: float, a: float, b: float, n := 2.0, pts := 14, cx := 0.0) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for i in pts:
		var t := TAU * i / pts
		var c := cos(t)
		var s := sin(t)
		ring.append(Vector3(cx + a * signf(c) * pow(absf(c), 2.0 / n), cy + b * signf(s) * pow(absf(s), 2.0 / n), z))
	return ring


## An airfoil section: chord from le along cdir, thickness along tdir.
static func airfoil(le: Vector3, chord: float, thick: float, tdir := Vector3.UP, cdir := Vector3.BACK) -> PackedVector3Array:
	var pts := [Vector2(0, 0), Vector2(0.05, 0.5), Vector2(0.25, 1.0), Vector2(0.6, 0.75), Vector2(1.0, 0.0),
		Vector2(0.6, -0.55), Vector2(0.25, -0.75), Vector2(0.05, -0.4)]
	var ring := PackedVector3Array()
	for p: Vector2 in pts:
		ring.append(le + cdir * p.x * chord + tdir * p.y * thick * 0.5)
	return ring


## A canopy bubble from z0 to z1 resting on the sill: width w, height h above the sill.
static func bubble(b, z0: float, z1: float, sill: Callable, w: float, h: float, peak := 0.42, steps := 8) -> void:
	var rings := []
	for i in steps + 1:
		var t := float(i) / steps
		var tt := t / peak * 0.5 if t < peak else 0.5 + (t - peak) / (1.0 - peak) * 0.5
		var f := pow(sin(PI * tt), 0.55)
		var z := lerpf(z0, z1, t)
		var ys: float = sill.call(z)
		var ww := maxf(w * pow(sin(PI * clampf(tt, 0.0, 1.0)), 0.35), 0.03)
		var hh := maxf(h * f, 0.02)
		var ring := PackedVector3Array()
		for k in 9:
			var a := PI * k / 8.0
			var c := cos(a)
			var s := sin(a)
			ring.append(Vector3(ww * signf(c) * pow(absf(c), 0.8), ys + hh * pow(s, 0.8), z))
		rings.append(ring)
	b.loft(rings, true, true, true)


## A blade along -Z from r0 to r1 (chord along X, thickness along Y), drawn with the fading blade material.
static func blade(b, r0: float, r1: float, chord: float, thick: float, tip := Color(0.75, 0.72, 0.6)) -> void:
	b.use("blade")
	b.raw(DARK_GREY)
	b.dirt = 0.0
	var rings := []
	for rr: Array in [[r0, 0.55], [r0 + (r1 - r0) * 0.08, 1.0], [r1 - chord * 0.6, 1.0], [r1, 0.55]]:
		var c: float = chord * rr[1]
		rings.append(airfoil(Vector3(-c * 0.3, 0, -rr[0]), c, thick, Vector3.UP, Vector3.RIGHT))
	b.loft(rings.slice(0, 3), true, false)
	b.raw(tip)
	b.loft(rings.slice(2, 4), false, true)


## The translucent blur disc of a spinning rotor (radius r, in the XZ plane; UV over the disc).
static func disc_mesh(r: float) -> ArrayMesh:
	var b := MB.new()
	b.use("disc")
	b.dirt = 0.0
	b.uv_fn = func(p: Vector3) -> Vector2: return Vector2(p.x / r * 0.5 + 0.5, p.z / r * 0.5 + 0.5)
	b.raw(Color(0.1, 0.1, 0.1))
	b.lathe(PackedVector2Array([Vector2(r * 0.06, 0.0), Vector2(r, 0.0)]), 40, false)
	return b.commit("disc")


## Rotor head: "Rotor" node with "Hub", "Blades" (all blades, one mesh), "Disc" (the blur disc) and "Broken"
## (stubs shown on a wreck). tail: a tail rotor (turns about X).
static func rotor(parent: Node3D, n: String, pos: Vector3, radius: float, blades: int, chord: float, angles := [], tail := false) -> Node3D:
	var rn := K.node(parent, n, pos)
	var hub := MB.new()
	hub.dirt = 0.0
	hub.raw(DARK_GREY.darkened(0.2), 0.5, 0.5)
	if tail:
		hub.push(Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3.ZERO))
	hub.cyl(Vector3(0, -radius * 0.02, 0), Vector3(0, radius * 0.025, 0), radius * 0.045, 10)
	hub.paint(0.8)
	hub.sphere(Vector3(0, radius * 0.03, 0), radius * 0.03, 10, 4, Vector3(1, 0.6, 1))
	hub.raw(DARK_GREY, 0.5, 0.4)
	for i in blades:
		var a: float = angles[i] if i < angles.size() else TAU * i / blades
		hub.push_at(Vector3.ZERO, Basis(Vector3.UP, a))
		hub.bbox(Vector3(0, 0, -radius * 0.075), Vector3(chord * 0.5, chord * 0.35, radius * 0.08), 0.01)
		hub.pop()
	if tail:
		hub.pop()
	K.mesh_node(rn, "Hub", hub.commit("hub"))
	var whole := MB.new()
	var broken := MB.new()
	for i in blades:
		var a: float = angles[i] if i < angles.size() else TAU * i / blades
		var basis := Basis(Vector3.UP, a)
		if tail:
			basis = Basis(Vector3.RIGHT, a) * Basis(Vector3.BACK, PI * 0.5)
		whole.push(Transform3D(basis, Vector3.ZERO))
		blade(whole, radius * 0.08, radius, chord, chord * 0.12)
		whole.pop()
		# a wreck keeps short, bent stubs
		broken.push(Transform3D(basis * Basis(Vector3.RIGHT, -0.18 * (i % 2)), Vector3.ZERO))
		blade(broken, radius * 0.08, radius * (0.22 + 0.17 * ((i * 7) % 3)), chord, chord * 0.12)
		broken.pop()
	K.mesh_node(rn, "Blades", whole.commit("blades"))
	var bk := K.mesh_node(rn, "Broken", broken.commit("broken_blades"))
	bk.visible = false
	var disc := K.mesh_node(rn, "Disc", disc_mesh(radius), Vector3.ZERO, Basis(Vector3.BACK, PI * 0.5) if tail else Basis.IDENTITY)
	disc.visible = false
	return rn


## A missile along -Z: nose at pos + (0,0,-len/2). IR seeker (glass dome) or a dark nose.
static func missile(b, c: Vector3, length: float, r: float, body := WHITE, canards := true) -> void:
	var s: Array = b.state()
	b.raw(body, 0.45, 0.1)
	var h := length * 0.5
	b.lathe_on(c + Vector3(0, 0, h), Vector3.FORWARD, PackedVector2Array([Vector2(0, 0), Vector2(r * 0.85, 0.0), Vector2(r, 0.04),
		Vector2(r, length - r * 2.2), Vector2(r * 0.7, length - r * 0.9), Vector2(r * 0.3, length - r * 0.2), Vector2(0, length)]), 10)
	b.raw(Color(0.35, 0.33, 0.28), 0.5)
	b.cyl(c + Vector3(0, 0, -h + r * 2.4), c + Vector3(0, 0, -h + r * 3.0), r * 1.03, 10)
	b.raw(body.darkened(0.15), 0.5, 0.1)
	for k in 4:
		var a := PI * 0.25 + PI * 0.5 * k
		b.push_at(c, Basis(Vector3.BACK, a))
		b.box(Vector3(r * 2.0, 0, h - r * 1.6), Vector3(r * 2.2, r * 0.12, r * 3.0))
		if canards:
			b.box(Vector3(r * 1.5, 0, -h + r * 4.5), Vector3(r * 1.2, r * 0.1, r * 1.6))
		b.pop()
	b.restore(s)


## A rocket pod along -Z with `tubes` openings in its front face.
static func rocket_pod(b, c: Vector3, length: float, r: float, tubes := 19) -> void:
	var s: Array = b.state()
	var h := length * 0.5
	b.base(0.85)
	b.lathe_on(c + Vector3(0, 0, h), Vector3.FORWARD, PackedVector2Array([Vector2(0, 0), Vector2(r * 0.7, 0), Vector2(r, r * 0.4),
		Vector2(r, length - r * 0.15), Vector2(r * 0.96, length)]), 14)
	b.dark(0.04)
	b.cyl(c + Vector3(0, 0, -h), c + Vector3(0, 0, -h - 0.004), r * 0.95, 14)
	b.raw(Color(0.55, 0.53, 0.48), 0.5, 0.3)
	var placed := 0
	var ring_r := [0.0, r * 0.38, r * 0.72]
	var ring_n := [1, 6, 12]
	for ri in 3:
		for k in ring_n[ri]:
			if placed >= tubes:
				break
			var a: float = TAU * k / ring_n[ri]
			var p := c + Vector3(cos(a) * ring_r[ri], sin(a) * ring_r[ri], -h - 0.006)
			b.cyl(p, p + Vector3(0, 0, -0.004), r * 0.12, 6, true, -1.0, true)
			placed += 1
	b.base(0.75)
	b.cyl(c + Vector3(0, 0, h - 0.15), c + Vector3(0, 0, h - 0.22), r * 1.04, 14)
	b.cyl(c + Vector3(0, 0, -h + 0.18), c + Vector3(0, 0, -h + 0.25), r * 1.04, 14)
	b.restore(s)


## A bomb along -Z with tail fins (low-drag 500 lb).
static func bomb(b, c: Vector3, length: float, r: float) -> void:
	var s: Array = b.state()
	b.raw(OLIVE_BOMB, 0.6, 0.15)
	var h := length * 0.5
	b.lathe_on(c + Vector3(0, 0, h), Vector3.FORWARD, PackedVector2Array([Vector2(0, 0), Vector2(r * 0.35, 0.0), Vector2(r * 0.7, length * 0.18),
		Vector2(r, length * 0.4), Vector2(r, length * 0.62), Vector2(r * 0.55, length * 0.92), Vector2(r * 0.2, length), Vector2(0, length)]), 12)
	b.raw(YELLOW, 0.5)
	b.cyl(c + Vector3(0, 0, -h * 0.55), c + Vector3(0, 0, -h * 0.62), r * 0.98, 12)
	b.raw(OLIVE_BOMB.darkened(0.1), 0.6, 0.15)
	for k in 4:
		b.push_at(c, Basis(Vector3.BACK, PI * 0.25 + PI * 0.5 * k))
		b.box(Vector3(r * 0.9, 0, h - length * 0.08), Vector3(r * 1.1, 0.012, length * 0.16))
		b.pop()
	b.restore(s)


## A seated crew member (flight suit, helmet with dark visor) at pos (hips), facing -Z.
static func pilot(b, p: Vector3) -> void:
	var s: Array = b.state()
	b.raw(Color(0.12, 0.12, 0.12), 0.8)
	b.bbox(p + Vector3(0, 0.25, 0.22), Vector3(0.5, 0.75, 0.12), 0.03)
	b.raw(FLIGHT_SUIT, 0.85)
	b.bbox(p + Vector3(0, 0.32, 0.05), Vector3(0.38, 0.52, 0.24), 0.06)
	b.bbox(p + Vector3(0, 0.0, -0.22), Vector3(0.34, 0.16, 0.48), 0.05)
	for sx: float in [-1.0, 1.0]:
		b.cyl(p + Vector3(sx * 0.2, 0.52, 0.02), p + Vector3(sx * 0.22, 0.28, -0.18), 0.05, 6)
	b.raw(HELMET, 0.5)
	b.sphere(p + Vector3(0, 0.75, 0.0), 0.14, 10, 5, Vector3(0.95, 1.0, 1.08))
	b.raw(Color(0.04, 0.04, 0.05), 0.08, 0.6)
	b.bbox(p + Vector3(0, 0.73, -0.12), Vector3(0.2, 0.08, 0.06), 0.025)
	b.restore(s)


## Landing-gear wheel (about X) added to an MB at c.
static func gear_wheel(b, c: Vector3, r: float, w: float) -> void:
	var s: Array = b.state()
	var rub := [Color(0.05, 0.05, 0.05, 0.0), Color(0.88, 0.0, 0.0, 0.0)]
	b.push(Transform3D(Basis(Vector3.BACK, -PI * 0.5), c))
	b.raw(Color(0.6, 0.6, 0.58), 0.5, 0.5)
	b.lathe(PackedVector2Array([Vector2(0, -w * 0.35), Vector2(r * 0.55, -w * 0.4), Vector2(r * 0.62, -w * 0.5), Vector2(r * 0.95, -w * 0.48),
		Vector2(r, -w * 0.3), Vector2(r, w * 0.3), Vector2(r * 0.95, w * 0.48), Vector2(r * 0.62, w * 0.5), Vector2(r * 0.55, w * 0.4),
		Vector2(r * 0.2, w * 0.42), Vector2(0, w * 0.42)]), 14, true, 40.0, [null, null, rub, rub, rub, rub, rub, null, null, null])
	b.pop()
	b.restore(s)


static func flame(parent: Node3D, n: String, pos: Vector3, r: float, length: float) -> MeshInstance3D:
	var b := MB.new()
	b.use("flame")
	b.dirt = 0.0
	b.raw(Color(1, 1, 1))
	b.uv_fn = func(p: Vector3) -> Vector2: return Vector2(0.0, clampf(p.y / length, 0.0, 1.0))
	b.lathe_on(Vector3.ZERO, Vector3.BACK, PackedVector2Array([Vector2(r, 0.0), Vector2(r * 0.9, length * 0.15), Vector2(r * 0.55, length * 0.55), Vector2(r * 0.12, length)]), 14, true, 60.0)
	b.lathe_on(Vector3(0, 0, -0.05), Vector3.BACK, PackedVector2Array([Vector2(0, 0.0), Vector2(r * 0.95, 0.0)]), 14, false)
	var m := K.mesh_node(parent, n, b.commit("flame"), pos)
	m.visible = false
	return m


static func stripe_ring(b, ring: PackedVector3Array, dz: float, k := 1.015) -> void:
	var s: Array = b.state()
	b.team()
	var a := grow(ring, k)
	var bb := PackedVector3Array()
	for p in a:
		bb.append(p + Vector3(0, 0, dz))
	b.loft([a, bb], false, false)
	b.restore(s)


## A ring scaled about its centre.
static func grow(ring: PackedVector3Array, k: float) -> PackedVector3Array:
	var c := MB.centroid(ring)
	var o := PackedVector3Array()
	for p in ring:
		o.append(c + (p - c) * k)
	return o


## The airfoil of a straight-tapered wing at span fraction t, a little bigger (for paint bands on it).
## w = [root_le, root_chord, root_thick, tip_le, tip_chord, tip_thick]
static func wing_ring(w: Array, t: float, k := 1.04) -> PackedVector3Array:
	var le: Vector3 = (w[0] as Vector3).lerp(w[3], t)
	var c := lerpf(w[1], w[4], t)
	var th := lerpf(w[2], w[5], t)
	return airfoil(le + Vector3(0, 0, -c * (k - 1.0) * 0.3), c * (1.0 + (k - 1.0) * 0.6), th * k + 0.006)


# ================================================================= attack helicopter
static func attack_heli(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "attack_heli"
	var f := MB.new()
	f.dirt_top = 1.6
	f.dirt = 0.6
	f.paint()
	var rings := [oct(-5.45, 1.5, 1.58, 1.8, 1.88, 0.12, 0.2, 0.1), oct(-5.1, 1.32, 1.45, 1.92, 2.02, 0.28, 0.4, 0.24),
		oct(-3.7, 1.2, 1.38, 2.0, 2.08, 0.36, 0.48, 0.32), oct(-2.2, 1.12, 1.32, 2.15, 2.28, 0.42, 0.54, 0.36),
		oct(-1.75, 1.05, 1.28, 2.35, 2.6, 0.5, 0.62, 0.42), oct(-1.45, 1.0, 1.25, 2.4, 2.72, 0.55, 0.95, 0.5),
		oct(0.9, 1.0, 1.25, 2.4, 2.75, 0.55, 0.95, 0.5), oct(1.5, 1.35, 1.5, 2.35, 2.62, 0.35, 0.48, 0.32),
		oct(5.4, 2.15, 2.25, 2.62, 2.72, 0.14, 0.19, 0.12), oct(6.45, 2.3, 2.38, 2.6, 2.66, 0.08, 0.1, 0.07)]
	f.loft(rings)
	stripe_ring(f, oct(3.6, 1.78, 1.9, 2.5, 2.67, 0.237, 0.32, 0.21), 0.35, 1.03)
	# nose sensor turret
	f.raw(DARK_GREY, 0.5, 0.3)
	f.cyl(Vector3(0, 1.42, -5.55), Vector3(0, 1.98, -5.55), 0.27, 14)
	f.sphere(Vector3(0, 2.0, -5.5), 0.17, 10, 4)
	f.use("glass")
	for y: float in [1.58, 1.82]:
		f.box(Vector3(0, y, -5.82), Vector3(0.22, 0.12, 0.02))
	f.use("paint")
	# canopies: gunner in front, pilot higher behind
	f.use("canopy")
	f.raw(Color(1, 1, 1))
	var hx := func(z: float, ys: float, ym: float, yt: float, ws: float, wm: float, wt: float) -> PackedVector3Array:
		return PackedVector3Array([Vector3(-ws, ys, z), Vector3(ws, ys, z), Vector3(wm, ym, z), Vector3(wt, yt, z), Vector3(-wt, yt, z), Vector3(-wm, ym, z)])
	var cg := [hx.call(-5.15, 1.95, 2.05, 2.1, 0.27, 0.22, 0.12), hx.call(-4.6, 2.0, 2.3, 2.45, 0.34, 0.33, 0.2), hx.call(-3.7, 2.05, 2.32, 2.48, 0.37, 0.36, 0.22)]
	var cp := [hx.call(-3.75, 2.05, 2.35, 2.5, 0.37, 0.36, 0.22), hx.call(-3.55, 2.08, 2.55, 2.75, 0.4, 0.38, 0.24), hx.call(-2.1, 2.25, 2.6, 2.8, 0.42, 0.4, 0.26), hx.call(-1.75, 2.45, 2.62, 2.7, 0.42, 0.38, 0.25)]
	f.loft(cg)
	f.loft(cp)
	f.use("paint")
	f.raw(DARK_GREY, 0.6)
	for r: PackedVector3Array in [cg[0], cg[1], cg[2], cp[1], cp[2]]:
		var c := MB.centroid(r)
		var a := PackedVector3Array()
		var bb := PackedVector3Array()
		for p in r:
			a.append(c + (p - c) * 1.03)
			bb.append(c + (p - c) * 1.03 + Vector3(0, 0, 0.05))
		f.loft([a, bb], false, false)
	# cockpit interior and crew (seen through the glass)
	f.raw(Color(0.1, 0.1, 0.1), 0.8)
	f.box(Vector3(0, 1.95, -3.5), Vector3(0.62, 0.12, 3.1))
	f.bbox(Vector3(0, 2.1, -4.95), Vector3(0.45, 0.2, 0.25), 0.02)
	f.bbox(Vector3(0, 2.35, -3.45), Vector3(0.5, 0.22, 0.2), 0.02)
	pilot(f, Vector3(0, 1.85, -4.25))
	pilot(f, Vector3(0, 2.1, -2.75))
	# mast fairing, mast, engine nacelles with intakes and angled exhausts
	f.paint(0.95)
	f.loft([oct(-1.85, 2.55, 2.6, 2.7, 2.75, 0.4, 0.42, 0.3), oct(-1.2, 2.7, 2.8, 3.1, 3.2, 0.45, 0.5, 0.32),
		oct(0.6, 2.7, 2.8, 3.1, 3.2, 0.45, 0.5, 0.32), oct(1.25, 2.55, 2.6, 2.72, 2.78, 0.35, 0.36, 0.25)])
	f.raw(DARK_GREY, 0.5, 0.5)
	f.cyl(Vector3(0, 3.15, -0.3), Vector3(0, 3.78, -0.3), 0.13, 12)
	for sx: float in [-1.0, 1.0]:
		f.paint()
		var nr := []
		for zr: Vector2 in [Vector2(-0.95, 0.28), Vector2(-0.65, 0.38), Vector2(1.3, 0.38), Vector2(1.7, 0.3)]:
			nr.append(sring(zr.x, 2.8, zr.y * 1.05, zr.y, 2.6, 10, sx * 0.8))
		f.loft(nr)
		f.dark(0.03)
		f.cyl(Vector3(sx * 0.8, 2.8, -0.95), Vector3(sx * 0.8, 2.8, -0.955), 0.22, 10)
		f.raw(DARK_GREY, 0.6, 0.3)
		f.push_at(Vector3(sx * 1.0, 2.8, 1.85), Basis(Vector3.UP, -sx * 0.55))
		f.bbox(Vector3.ZERO, Vector3(0.36, 0.34, 0.55), 0.04)
		f.dark(0.02)
		f.box(Vector3(0, 0, 0.276), Vector3(0.26, 0.24, 0.01))
		f.pop()
		# stub wing with an inner pylon (rocket pod) and an outer pylon (missile rack)
		f.paint()
		f.loft([airfoil(Vector3(sx * 0.95, 2.05, -1.25), 1.15, 0.18), airfoil(Vector3(sx * 2.75, 2.05, -1.15), 0.95, 0.12)])
		f.raw(DARK_GREY, 0.5, 0.3)
		f.bbox(Vector3(sx * 2.8, 2.05, -0.75), Vector3(0.12, 0.16, 0.85), 0.03)
		f.paint(0.9)
		for px: float in [1.6, 2.45]:
			f.bbox(Vector3(sx * px, 1.92, -0.7), Vector3(0.1, 0.22, 0.75), 0.02)
		rocket_pod(f, Vector3(sx * 1.6, 1.56, -0.7), 1.6, 0.25)
		f.raw(DARK_GREY, 0.5, 0.3)
		f.bbox(Vector3(sx * 2.45, 1.76, -0.7), Vector3(0.48, 0.08, 0.95), 0.015)
		for my: float in [1.6, 1.38]:
			for mx: float in [-0.13, 0.13]:
				missile(f, Vector3(sx * 2.45 + mx, my, -0.7), 1.6, 0.09, Color(0.32, 0.33, 0.27), true)
		# sponson details, main landing gear
		f.paint(0.92)
		f.bbox(Vector3(sx * 0.96, 1.82, -0.3), Vector3(0.04, 0.6, 1.6), 0.01)
		f.raw(Color(0.2, 0.2, 0.2), 0.5, 0.5)
		f.cyl(Vector3(sx * 0.5, 1.15, -1.95), Vector3(sx * 1.02, 0.35, -2.3), 0.06, 8)
		f.cyl(Vector3(sx * 0.95, 1.25, -1.6), Vector3(sx * 1.02, 0.4, -2.25), 0.045, 8)
		gear_wheel(f, Vector3(sx * 1.08, 0.3, -2.3), 0.3, 0.2)
		f.lamp(Color(0.9, 0.1, 0.05) if sx < 0.0 else Color(0.1, 0.9, 0.2), 0.6)
		f.sphere(Vector3(sx * 2.86, 2.05, -1.12), 0.035, 6, 3)
	# tail: fin, stabiliser, tail wheel
	f.paint()
	f.stack_x(PackedVector2Array([Vector2(5.35, 2.5), Vector2(6.5, 2.4), Vector2(6.75, 3.98), Vector2(6.35, 4.12)]), [[-0.075, 0.02], [-0.055, 0.0], [0.055, 0.0], [0.075, 0.02]])
	f.stack_x(PackedVector2Array([Vector2(5.35, 2.32), Vector2(6.42, 2.32), Vector2(6.42, 1.0), Vector2(6.12, 0.95)]), [[-0.07, 0.015], [-0.055, 0.0], [0.055, 0.0], [0.07, 0.015]])
	f.team()
	f.stack_x(PackedVector2Array([Vector2(6.18, 3.72), Vector2(6.69, 3.67), Vector2(6.75, 3.98), Vector2(6.35, 4.12)]), [[-0.08, 0.0], [0.08, 0.0]])
	f.paint()
	f.loft([airfoil(Vector3(-1.7, 2.52, 6.0), 0.6, 0.08), airfoil(Vector3(1.7, 2.52, 6.0), 0.6, 0.08)])
	f.raw(Color(0.2, 0.2, 0.2), 0.5, 0.5)
	f.cyl(Vector3(0, 1.05, 6.28), Vector3(0, 0.25, 6.2), 0.05, 8)
	for sx: float in [-0.09, 0.09]:
		f.box(Vector3(sx, 0.3, 6.2), Vector3(0.025, 0.16, 0.08))
	gear_wheel(f, Vector3(0, 0.22, 6.2), 0.22, 0.14)
	f.lamp(Color(1, 1, 1), 0.5)
	f.sphere(Vector3(0, 4.15, 6.4), 0.04, 6, 3)
	K.mesh_node(root, "Body", f.commit("heli_body"))
	# chin gun turret
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.raw(DARK_GREY, 0.55, 0.3)
	t.cyl(Vector3(0, -0.05, 0), Vector3(0, 0.12, 0), 0.25, 14)
	for sx: float in [-1.0, 1.0]:
		t.bbox(Vector3(sx * 0.17, -0.12, 0), Vector3(0.05, 0.22, 0.3), 0.015)
	K.mesh_node(turret, "TurretMesh", t.commit("heli_turret"))
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.0
	g.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
	g.bbox(Vector3(0, 0, 0.05), Vector3(0.2, 0.22, 0.7), 0.03)
	g.cyl(Vector3(0, 0, -0.3), Vector3(0, 0, -glen + 0.15), 0.035, 10)
	g.cyl(Vector3(0, 0, -glen + 0.18), Vector3(0, 0, -glen), 0.055, 10)
	g.raw(Color(0.18, 0.18, 0.17), 0.6, 0.3)
	g.cyl(Vector3(0, 0, -0.3), Vector3(0, 0, -0.9), 0.06, 10)
	K.mesh_node(gun, "GunMesh", g.commit("heli_gun"))
	K.marker(gun, "Muzzle1", Vector3(0, 0, -glen))
	K.marker(root, "Muzzle2", Vector3(-1.6, 1.56, -1.52))
	K.marker(root, "Muzzle2b", Vector3(1.6, 1.56, -1.52))
	K.marker(root, "Muzzle3", Vector3(-2.58, 1.6, -1.52))
	K.marker(root, "Muzzle3b", Vector3(-2.32, 1.6, -1.52))
	K.marker(root, "Muzzle3c", Vector3(2.32, 1.6, -1.52))
	K.marker(root, "Muzzle3d", Vector3(2.58, 1.6, -1.52))
	rotor(root, "Rotor", Vector3(0, 3.85, -0.3), float(d.get("rotor_r", 7.3)), 4, 0.53, [PI * 0.25, PI * 0.75, PI * 1.25, PI * 1.75])
	rotor(root, "TailRotor", Vector3(-0.2, 3.65, 6.3), 1.4, 4, 0.25, [0.0, deg_to_rad(55), PI, PI + deg_to_rad(55)], true)
	K.marker(root, "CamTarget", Vector3(0, 4.3, 0))
	K.marker(root, "Exhaust", Vector3(-1.2, 2.8, 2.05), K.facing(Vector3(-1, 0, 1.2)))
	K.marker(root, "Exhaust2", Vector3(1.2, 2.8, 2.05), K.facing(Vector3(1, 0, 1.2)))
	K.marker(root, "EngineFire", Vector3(0.8, 2.8, 0.6))
	return root


# ================================================================= scout helicopter
static func scout_heli(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "scout_heli"
	var f := MB.new()
	f.dirt = 0.5
	var egg := [[-2.05, 1.3, 0.04, 0.04], [-1.9, 1.3, 0.4, 0.48], [-1.5, 1.36, 0.62, 0.72], [-0.9, 1.42, 0.7, 0.8],
		[-0.2, 1.44, 0.7, 0.82], [0.45, 1.5, 0.6, 0.7], [0.95, 1.62, 0.36, 0.42], [1.25, 1.75, 0.18, 0.2]]
	var rings := []
	for e: Array in egg:
		rings.append(sring(e[0], e[1], e[2], e[3], 2.3, 16))
	# glass bubble in front, painted body behind, a painted pan under the nose
	f.use("canopy")
	f.raw(Color(1, 1, 1))
	f.loft(rings.slice(0, 4), true, false, true)
	f.use("paint")
	f.paint()
	f.loft(rings.slice(3), false, true, true)
	f.loft([sring(-1.8, 0.86, 0.2, 0.08, 2.3, 14), sring(-1.5, 0.74, 0.5, 0.13, 2.3, 14), sring(-0.9, 0.7, 0.62, 0.14, 2.3, 14), sring(-0.6, 0.7, 0.64, 0.14, 2.3, 14)], true, true, true)
	f.raw(DARK_GREY, 0.6)
	var fr: PackedVector3Array = sring(-0.9, 1.42, 0.715, 0.815, 2.3, 16)
	f.loft([fr, sring(-0.84, 1.42, 0.715, 0.815, 2.3, 16)], false, false, true)
	# interior and crew
	f.raw(Color(0.1, 0.1, 0.1), 0.8)
	f.box(Vector3(0, 0.82, -0.9), Vector3(1.1, 0.1, 1.8))
	f.bbox(Vector3(0, 1.28, -1.5), Vector3(0.95, 0.22, 0.2), 0.03)
	pilot(f, Vector3(-0.3, 1.0, -0.95))
	pilot(f, Vector3(0.3, 1.0, -0.95))
	# engine fairing, mast, exhaust
	f.paint(0.95)
	f.loft([sring(-0.65, 2.1, 0.12, 0.08, 2.5, 12), sring(-0.4, 2.18, 0.38, 0.2, 2.5, 12), sring(0.6, 2.12, 0.38, 0.2, 2.5, 12), sring(1.0, 1.98, 0.18, 0.1, 2.5, 12)], true, true, true)
	f.raw(DARK_GREY, 0.5, 0.5)
	f.cyl(Vector3(0, 2.3, -0.15), Vector3(0, 2.75, -0.15), 0.07, 10)
	f.dark(0.05)
	f.cyl(Vector3(0, 2.05, 0.92), Vector3(0, 2.0, 1.08), 0.09, 10)
	# tail boom, T-tail with end plates, fins
	f.paint()
	f.cyl(Vector3(0, 1.75, 1.1), Vector3(0, 1.95, 4.2), 0.17, 12, true, 0.09)
	f.team()
	f.cyl(Vector3(0, 1.8, 2.2), Vector3(0, 1.83, 2.55), 0.162, 12, false, 0.152)
	f.paint()
	f.loft([airfoil(Vector3(-0.85, 1.98, 3.82), 0.38, 0.05), airfoil(Vector3(0.85, 1.98, 3.82), 0.38, 0.05)])
	f.team()
	for sx: float in [-1.0, 1.0]:
		f.stack_x(PackedVector2Array([Vector2(3.8, 1.8), Vector2(4.22, 1.8), Vector2(4.25, 2.22), Vector2(3.95, 2.22)]), [[sx * 0.85 - 0.02, 0.0], [sx * 0.85 + 0.02, 0.0]])
	f.paint()
	f.stack_x(PackedVector2Array([Vector2(3.95, 1.95), Vector2(4.3, 1.95), Vector2(4.32, 2.55), Vector2(4.15, 2.55)]), [[-0.03, 0.0], [0.03, 0.0]])
	f.stack_x(PackedVector2Array([Vector2(3.95, 1.95), Vector2(4.3, 1.95), Vector2(4.35, 1.4), Vector2(4.2, 1.4)]), [[-0.03, 0.0], [0.03, 0.0]])
	# skids
	f.raw(Color(0.18, 0.18, 0.18), 0.5, 0.5)
	for sx: float in [-1.0, 1.0]:
		f.cyl(Vector3(sx * 0.85, 0.05, -1.3), Vector3(sx * 0.85, 0.05, 1.1), 0.04, 8)
		f.cyl(Vector3(sx * 0.85, 0.05, -1.3), Vector3(sx * 0.85, 0.28, -1.7), 0.04, 8)
		for z: float in [-0.95, 0.55]:
			f.cyl(Vector3(sx * 0.85, 0.05, z), Vector3(sx * 0.48, 0.72, z), 0.04, 8)
	for z: float in [-0.95, 0.55]:
		f.cyl(Vector3(-0.48, 0.72, z), Vector3(0.48, 0.72, z), 0.04, 8)
	f.lamp(Color(0.9, 0.1, 0.05), 0.6)
	f.sphere(Vector3(-0.02, 2.56, 4.2), 0.03, 6, 3)
	K.mesh_node(root, "Body", f.commit("scout_body"))
	# fixed weapon plank: miniguns inboard, rocket pods outboard (the game never turns this mount)
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var gun := K.node(turret, "Gun", d["gun_pos"])
	var g := MB.new()
	g.ground = tpos.y
	g.dirt = 0.2
	g.base(0.9)
	g.bbox(Vector3(0, -0.28, 1.0), Vector3(2.9, 0.08, 0.2), 0.02)
	for sx: float in [-1.0, 1.0]:
		g.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
		g.bbox(Vector3(sx * 1.0, -0.4, 1.0), Vector3(0.16, 0.18, 0.45), 0.02)
		for k in 6:
			var a := TAU * k / 6.0
			var o := Vector3(sx * 1.0 + cos(a) * 0.045, -0.42 + sin(a) * 0.045, 0)
			g.cyl(o + Vector3(0, 0, 0.8), o + Vector3(0, 0, -0.15), 0.013, 5, true, -1.0, true)
		g.cyl(Vector3(sx * 1.0, -0.42, 0.05), Vector3(sx * 1.0, -0.42, -0.02), 0.075, 10)
		g.base(0.9)
		g.bbox(Vector3(sx * 1.35, -0.33, 0.75), Vector3(0.06, 0.1, 0.4), 0.01)
		rocket_pod(g, Vector3(sx * 1.35, -0.55, 0.75), 1.25, 0.2, 7)
	K.mesh_node(gun, "GunMesh", g.commit("scout_guns"))
	K.marker(gun, "Muzzle1", Vector3(-1.0, -0.42, -0.16))
	K.marker(gun, "Muzzle1b", Vector3(1.0, -0.42, -0.16))
	K.marker(gun, "Muzzle2", Vector3(-1.35, -0.55, 0.12))
	K.marker(gun, "Muzzle2b", Vector3(1.35, -0.55, 0.12))
	rotor(root, "Rotor", Vector3(0, 2.8, -0.15), float(d.get("rotor_r", 4.2)), 5, 0.2)
	rotor(root, "TailRotor", Vector3(-0.14, 2.08, 4.25), 0.72, 2, 0.12, [], true)
	K.marker(root, "CamTarget", Vector3(0, 3.3, 0))
	K.marker(root, "Exhaust", Vector3(0, 2.02, 1.1), K.facing(Vector3(0, 0.4, 1)))
	K.marker(root, "EngineFire", Vector3(0, 2.1, 0.3))
	return root


# ================================================================= fighter jet
static func fighter(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "fighter"
	var f := MB.new()
	f.dirt = 0.15
	f.paint(1.0, 0.5)
	var fus := [[-8.0, 1.92, 0.015, 0.015, 2.0], [-7.4, 1.93, 0.22, 0.2, 2.0], [-6.4, 1.95, 0.42, 0.38, 2.0], [-5.3, 1.97, 0.55, 0.5, 2.2],
		[-4.0, 1.97, 0.62, 0.55, 2.5], [-3.0, 1.95, 0.8, 0.56, 3.0], [-1.6, 1.92, 1.3, 0.58, 4.0], [2.8, 1.92, 1.32, 0.56, 4.0],
		[5.0, 1.92, 1.18, 0.5, 4.0], [6.1, 1.92, 1.08, 0.45, 3.5]]
	var rings := []
	for e: Array in fus:
		rings.append(sring(e[0], e[1], e[2], e[3], e[4], 18))
	f.loft(rings.slice(2), false, true, true)
	f.raw(Color(0.36, 0.37, 0.38), 0.45, 0.2)
	f.loft(rings.slice(0, 3), true, false, true)
	f.steel(0.5)
	f.cyl(Vector3(0, 1.92, -7.98), Vector3(0, 1.92, -8.45), 0.018, 6)
	# canopy over the cockpit, with the pilot inside
	var sill := func(z: float) -> float: return 2.4 + clampf((z + 5.7) * 0.03, 0.0, 0.08)
	f.raw(Color(0.1, 0.1, 0.1), 0.8)
	f.box(Vector3(0, 2.32, -4.3), Vector3(0.7, 0.12, 2.4))
	f.bbox(Vector3(0, 2.55, -5.35), Vector3(0.55, 0.18, 0.3), 0.03)
	pilot(f, Vector3(0, 2.3, -4.0))
	f.use("canopy")
	f.raw(Color(1, 1, 1))
	bubble(f, -5.75, -2.85, sill, 0.5, 0.58, 0.4)
	f.use("paint")
	# intakes on both sides, leading-edge extensions, wings, stabilators, twin canted fins
	for sx: float in [-1.0, 1.0]:
		f.paint(1.0, 0.5)
		var r0 := PackedVector3Array([Vector3(sx * 0.78, 1.38, -3.45), Vector3(sx * 1.45, 1.38, -3.45), Vector3(sx * 1.45, 2.08, -3.8), Vector3(sx * 0.78, 2.08, -3.8)])
		var r1 := PackedVector3Array([Vector3(sx * 0.85, 1.42, -1.3), Vector3(sx * 1.35, 1.42, -1.3), Vector3(sx * 1.35, 1.95, -1.3), Vector3(sx * 0.85, 1.95, -1.3)])
		f.loft([r0, r1])
		f.dark(0.02)
		G.skin(f, [Vector3(sx * 0.86, 1.45, -3.47), Vector3(sx * 1.37, 1.45, -3.47), Vector3(sx * 1.37, 2.01, -3.8), Vector3(sx * 0.86, 2.01, -3.8)], 0.01, 0.0)
		f.paint(1.0, 0.5)
		G.skin(f, [Vector3(sx * 0.75, 2.1, -4.4), Vector3(sx * 1.35, 1.99, -2.4), Vector3(sx * 1.35, 1.99, -1.0), Vector3(sx * 0.75, 2.12, -1.0)], 0.04, 0.0)
		f.loft([airfoil(Vector3(sx * 1.1, 1.96, -2.4), 5.6, 0.26), airfoil(Vector3(sx * 4.95, 1.98, 1.4), 1.75, 0.07)], true, true, true)
		f.loft([airfoil(Vector3(sx * 1.2, 1.88, 5.4), 2.3, 0.12), airfoil(Vector3(sx * 3.55, 1.88, 6.9), 1.0, 0.05)], true, true, true)
		var cant := Basis(Vector3.BACK, -sx * deg_to_rad(15))
		var tdir := cant * Vector3.RIGHT
		var up := cant * Vector3.UP
		var base := Vector3(sx * 1.32, 2.32, 3.9)
		var tip := base + up * 2.0 + Vector3(0, 0, 2.1)
		var mid := base.lerp(tip, 0.84) + Vector3(0, 0, -0.84 * 0.05)
		var fin0 := airfoil(base, 2.8, 0.16, tdir)
		var fin1 := airfoil(mid, lerpf(2.8, 1.3, 0.84), lerpf(0.16, 0.06, 0.84), tdir)
		var fin2 := airfoil(tip, 1.3, 0.06, tdir)
		f.loft([fin0, fin1], true, false, true)
		f.team()
		f.loft([fin1, fin2], false, true, true)
		f.paint(1.0, 0.5)
		# wingtip launch rail and an underwing pylon, each with an IR missile
		f.raw(Color(0.3, 0.31, 0.32), 0.5, 0.3)
		f.bbox(Vector3(sx * 5.0, 1.97, 2.0), Vector3(0.08, 0.1, 1.6), 0.02)
		f.bbox(Vector3(sx * 3.0, 1.83, 0.9), Vector3(0.08, 0.18, 1.3), 0.02)
		missile(f, Vector3(sx * 5.05, 1.97, 0.45), 2.9, 0.064)
		missile(f, Vector3(sx * 3.0, 1.62, 0.55), 2.9, 0.064)
		f.team()
		var wr := [Vector3(sx * 1.1, 1.96, -2.4), 5.6, 0.26, Vector3(sx * 4.95, 1.98, 1.4), 1.75, 0.07]
		f.loft([wing_ring(wr, 0.88), wing_ring(wr, 0.995)], false, false)
		# nozzles
		f.raw(Color(0.3, 0.29, 0.28), 0.45, 0.8)
		var hot := [Color(0.16, 0.12, 0.1, 0.0), Color(0.5, 0.7, 0.0, 0.0)]
		f.lathe_on(Vector3(sx * 0.55, 1.9, 5.9), Vector3.BACK, PackedVector2Array([Vector2(0.52, 0.0), Vector2(0.5, 0.6), Vector2(0.45, 1.5), Vector2(0.4, 1.5), Vector2(0.37, 0.9), Vector2(0.37, 0.3), Vector2(0, 0.3)]), 16, true, 40.0, [null, null, null, hot, hot, hot])
		f.lamp(Color(0.9, 0.1, 0.05) if sx < 0.0 else Color(0.1, 0.9, 0.2), 0.6)
		f.sphere(Vector3(sx * 5.0, 1.97, 1.15), 0.035, 6, 3)
	# gun port at the right wing root
	f.dark(0.03)
	f.cyl(Vector3(1.15, 2.25, -2.2), Vector3(1.15, 2.25, -2.32), 0.05, 8)
	f.team()
	f.loft([grow(sring(-1.0, 1.92, 1.3, 0.58, 4.0, 18), 1.008), grow(sring(-0.6, 1.92, 1.3, 0.58, 4.0, 18), 1.008)], false, false, true)
	K.mesh_node(root, "Body", f.commit("fighter_body"))
	K.marker(root, "Muzzle1", Vector3(1.15, 2.25, -2.34))
	K.marker(root, "Muzzle2", Vector3(-5.05, 1.97, -1.0))
	K.marker(root, "Muzzle2b", Vector3(5.05, 1.97, -1.0))
	K.marker(root, "Muzzle2c", Vector3(-3.0, 1.62, -0.9))
	K.marker(root, "Muzzle2d", Vector3(3.0, 1.62, -0.9))
	# landing gear (hidden in flight)
	var gear := K.node(root, "Gear")
	var gb := MB.new()
	gb.dirt = 0.3
	gb.raw(Color(0.55, 0.55, 0.53), 0.45, 0.6)
	gb.cyl(Vector3(0, 1.45, -5.0), Vector3(0, 0.33, -5.0), 0.06, 8)
	gb.cyl(Vector3(0, 0.75, -4.95), Vector3(0, 1.35, -4.6), 0.035, 6)
	gear_wheel(gb, Vector3(0, 0.33, -5.0), 0.33, 0.18)
	for sx: float in [-1.0, 1.0]:
		gb.raw(Color(0.55, 0.55, 0.53), 0.45, 0.6)
		gb.cyl(Vector3(sx * 1.15, 1.45, 1.0), Vector3(sx * 1.3, 0.42, 1.0), 0.08, 8)
		gb.cyl(Vector3(sx * 1.25, 0.8, 1.0), Vector3(sx * 0.95, 1.4, 1.5), 0.04, 6)
		gear_wheel(gb, Vector3(sx * 1.4, 0.42, 1.0), 0.42, 0.25)
		gb.paint(1.0, 0.5)
		gb.bbox(Vector3(sx * 0.95, 1.05, 1.1), Vector3(0.03, 0.6, 1.4), 0.01)
	gb.paint(1.0, 0.5)
	for sx: float in [-1.0, 1.0]:
		gb.bbox(Vector3(sx * 0.2, 1.2, -4.9), Vector3(0.02, 0.4, 1.0), 0.005)
	gb.lamp(Color(1, 0.95, 0.8), 0.4)
	gb.cyl(Vector3(0, 0.95, -5.08), Vector3(0, 0.95, -5.12), 0.05, 8)
	K.mesh_node(gear, "GearMesh", gb.commit("fighter_gear"))
	flame(root, "Afterburner", Vector3(-0.55, 1.9, 7.42), 0.36, 3.2)
	flame(root, "Afterburner2", Vector3(0.55, 1.9, 7.42), 0.36, 3.2)
	K.marker(root, "Exhaust", Vector3(-0.55, 1.9, 7.45), K.facing(Vector3.BACK))
	K.marker(root, "Exhaust2", Vector3(0.55, 1.9, 7.45), K.facing(Vector3.BACK))
	K.marker(root, "EngineFire", Vector3(0, 1.9, 4.6))
	K.marker(root, "CamTarget", Vector3(0, 3.6, 0.5))
	return root


# ================================================================= ground-attack jet
static func attack_jet(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "attack_jet"
	var f := MB.new()
	f.dirt = 0.2
	f.paint(1.0, 0.55)
	var fus := [[-7.35, 1.75, 0.2, 0.2, 2.0], [-6.9, 1.8, 0.5, 0.5, 2.5], [-6.0, 1.9, 0.72, 0.75, 3.0], [-4.5, 1.95, 0.8, 0.85, 3.5],
		[-1.5, 1.95, 0.82, 0.85, 4.0], [2.0, 2.05, 0.72, 0.8, 4.0], [4.2, 2.25, 0.42, 0.5, 3.0], [5.6, 2.4, 0.18, 0.22, 2.5], [6.2, 2.45, 0.05, 0.06, 2.0]]
	var rings := []
	for e: Array in fus:
		rings.append(sring(e[0], e[1], e[2], e[3], e[4], 16))
	f.loft(rings, true, true, true)
	f.team()
	f.loft([grow(sring(-3.2, 1.95, 0.81, 0.86, 3.8, 16), 1.012), grow(sring(-2.8, 1.95, 0.815, 0.86, 3.9, 16), 1.012)], false, false, true)
	# the big seven-barrel gun under the nose
	f.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
	f.cyl(Vector3(-0.12, 1.62, -7.0), Vector3(-0.12, 1.62, -7.3), 0.16, 12)
	for k in 7:
		var a := TAU * k / 7.0
		var o := Vector3(-0.12 + cos(a) * 0.09, 1.62 + sin(a) * 0.09, 0)
		f.cyl(o + Vector3(0, 0, -7.2), o + Vector3(0, 0, -7.85), 0.022, 6, true, -1.0, true)
	f.cyl(Vector3(-0.12, 1.62, -7.6), Vector3(-0.12, 1.62, -7.66), 0.13, 12)
	# canopy
	f.raw(Color(0.1, 0.1, 0.1), 0.8)
	f.box(Vector3(0, 2.45, -5.0), Vector3(0.75, 0.12, 2.0))
	pilot(f, Vector3(0, 2.45, -4.85))
	f.use("canopy")
	f.raw(Color(1, 1, 1))
	bubble(f, -6.15, -3.85, func(z: float) -> float: return 2.62 - clampf(-(z + 5.0) * 0.06, 0.0, 0.1), 0.52, 0.62, 0.42)
	f.use("paint")
	for sx: float in [-1.0, 1.0]:
		f.paint(1.0, 0.55)
		# straight wing with a dihedral outer panel
		f.loft([airfoil(Vector3(sx * 0.75, 1.45, -1.5), 3.0, 0.42), airfoil(Vector3(sx * 3.5, 1.48, -1.2), 2.5, 0.3),
			airfoil(Vector3(sx * 8.0, 1.75, -0.75), 1.7, 0.14)], true, true, true)
		f.team()
		var wr := [Vector3(sx * 3.5, 1.48, -1.2), 2.5, 0.3, Vector3(sx * 8.0, 1.75, -0.75), 1.7, 0.14]
		f.loft([wing_ring(wr, 0.9), wing_ring(wr, 0.998)], false, false)
		f.paint(1.0, 0.55)
		# landing gear pod under the wing
		f.loft([sring(-2.0, 1.25, 0.04, 0.04, 2.0, 10, sx * 2.2), sring(-1.6, 1.22, 0.28, 0.3, 2.4, 10, sx * 2.2),
			sring(0.3, 1.25, 0.28, 0.28, 2.4, 10, sx * 2.2), sring(0.9, 1.32, 0.06, 0.06, 2.0, 10, sx * 2.2)], true, true, true)
		# engine pod on a pylon, fan face, hot exhaust
		var ex := sx * 1.25
		f.lathe_on(Vector3(ex, 3.0, 1.2), Vector3.BACK, PackedVector2Array([Vector2(0.5, 0.0), Vector2(0.58, 0.05), Vector2(0.64, 0.4),
			Vector2(0.64, 2.4), Vector2(0.52, 3.3), Vector2(0.42, 3.5), Vector2(0.34, 3.5), Vector2(0.3, 3.2), Vector2(0, 3.2)]), 16, true, 40.0,
			[null, null, null, null, null, null, [Color(0.15, 0.12, 0.1, 0.0), Color(0.5, 0.6, 0.0, 0.0)], [Color(0.15, 0.12, 0.1, 0.0), Color(0.5, 0.6, 0.0, 0.0)]])
		f.lathe_on(Vector3(ex, 3.0, 1.2), Vector3.BACK, PackedVector2Array([Vector2(0.5, 0.0), Vector2(0.5, 0.3), Vector2(0.15, 0.35), Vector2(0, 0.38)]), 16, true, 40.0,
			[[Color(0.25, 0.25, 0.25, 0.0), Color(0.5, 0.5, 0.0, 0.0)], [Color(0.05, 0.05, 0.05, 0.0), Color(0.5, 0.5, 0.0, 0.0)], [Color(0.3, 0.3, 0.3, 0.0), Color(0.4, 0.8, 0.0, 0.0)]])
		f.paint(1.0, 0.55)
		G.skin(f, [Vector3(sx * 0.55, 2.55, 2.0), Vector3(sx * 0.7, 2.62, 4.0), Vector3(sx * 0.95, 2.85, 3.6), Vector3(sx * 0.9, 2.8, 2.2)], 0.12, 0.0)
		f.bbox(Vector3(sx * 0.75, 2.68, 2.9), Vector3(0.5, 0.18, 1.6), 0.04)
		# weapon pylons: two bombs and a rocket pod under each wing
		for px: float in [3.4, 4.6, 5.8]:
			f.raw(Color(0.3, 0.31, 0.3), 0.55, 0.3)
			f.bbox(Vector3(sx * px, 1.38, -0.4), Vector3(0.08, 0.22, 1.1), 0.02)
		bomb(f, Vector3(sx * 3.4, 1.1, -0.3), 2.2, 0.14)
		bomb(f, Vector3(sx * 4.6, 1.1, -0.3), 2.2, 0.14)
		rocket_pod(f, Vector3(sx * 5.8, 1.15, -0.2), 1.6, 0.2)
		f.lamp(Color(0.9, 0.1, 0.05) if sx < 0.0 else Color(0.1, 0.9, 0.2), 0.6)
		f.sphere(Vector3(sx * 8.02, 1.75, -0.4), 0.04, 6, 3)
	# twin-tail: stabiliser across the tail with a fin at each end
	f.paint(1.0, 0.55)
	f.loft([airfoil(Vector3(-2.95, 2.4, 5.0), 1.7, 0.12), airfoil(Vector3(2.95, 2.4, 5.0), 1.7, 0.12)], true, true, true)
	for sx: float in [-1.0, 1.0]:
		var fin := PackedVector2Array([Vector2(4.95, 1.55), Vector2(6.62, 1.55), Vector2(6.42, 4.05), Vector2(5.25, 4.05)])
		f.paint(1.0, 0.55)
		f.stack_x(fin, [[sx * 2.95 - 0.07, 0.02], [sx * 2.95 - 0.05, 0.0], [sx * 2.95 + 0.05, 0.0], [sx * 2.95 + 0.07, 0.02]])
		f.team()
		f.stack_x(PackedVector2Array([Vector2(5.2, 3.6), Vector2(6.46, 3.6), Vector2(6.42, 4.05), Vector2(5.25, 4.05)]), [[sx * 2.95 - 0.075, 0.0], [sx * 2.95 + 0.075, 0.0]])
	K.mesh_node(root, "Body", f.commit("attack_jet_body"))
	K.marker(root, "Muzzle1", Vector3(-0.12, 1.62, -7.86))
	K.marker(root, "Muzzle2", Vector3(-3.4, 1.1, -0.3))
	K.marker(root, "Muzzle2b", Vector3(3.4, 1.1, -0.3))
	K.marker(root, "Muzzle2c", Vector3(-4.6, 1.1, -0.3))
	K.marker(root, "Muzzle2d", Vector3(4.6, 1.1, -0.3))
	K.marker(root, "Muzzle3", Vector3(-5.8, 1.15, -1.02))
	K.marker(root, "Muzzle3b", Vector3(5.8, 1.15, -1.02))
	# gear: nose wheel offset to the right (the gun sits in the middle), main wheels under the pods
	var gear := K.node(root, "Gear")
	var gb := MB.new()
	gb.dirt = 0.3
	gb.raw(Color(0.55, 0.55, 0.53), 0.45, 0.6)
	gb.cyl(Vector3(0.35, 1.25, -5.4), Vector3(0.35, 0.33, -5.4), 0.06, 8)
	gear_wheel(gb, Vector3(0.35, 0.33, -5.4), 0.33, 0.2)
	for sx: float in [-1.0, 1.0]:
		gb.raw(Color(0.55, 0.55, 0.53), 0.45, 0.6)
		gb.cyl(Vector3(sx * 2.2, 1.1, -1.0), Vector3(sx * 2.2, 0.48, -1.2), 0.09, 8)
		gear_wheel(gb, Vector3(sx * 2.2, 0.46, -1.2), 0.46, 0.28)
	K.mesh_node(gear, "GearMesh", gb.commit("attack_jet_gear"))
	flame(root, "Afterburner", Vector3(-1.25, 3.0, 4.72), 0.33, 2.0)
	flame(root, "Afterburner2", Vector3(1.25, 3.0, 4.72), 0.33, 2.0)
	K.marker(root, "Exhaust", Vector3(-1.25, 3.0, 4.75), K.facing(Vector3.BACK))
	K.marker(root, "Exhaust2", Vector3(1.25, 3.0, 4.75), K.facing(Vector3.BACK))
	K.marker(root, "EngineFire", Vector3(1.25, 3.0, 3.2))
	K.marker(root, "CamTarget", Vector3(0, 4.4, 0.5))
	return root
