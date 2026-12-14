extends RefCounted
## The Ram King, the giant goat (id "billy"; models_monster.gd loads this file: see its header for the API and how to
## add a monster). Cartoon-evil, kid-friendly. ~22 m tall at the horns in model metres (x1.4 in the game: ~30 m).
## Stands on four legs: a shaggy white-grey coat with a dark stripe down the back and long hair hanging under the belly,
## dark socks and cloven hooves, a big head with huge ridged golden ram horns, a long beard, floppy ears, angry brows,
## glowing green eyes with goat slit pupils, buck teeth, a battered golden crown, and a GLOWING GREEN COMET STONE set
## in the forehead: the weak spot (Hit_Stone, the first hitbox a shot from the front meets).
## Skeleton (rest = standing, legs straight down, rest rotations identity):
##   Root > Hips > Spine > Chest > Neck > Head > Jaw;  Hips > Tail;  Chest > ShoulderL/R > ElbowL/R > HandL/R (front
##   legs: the middle joint is the knee, bending forward);  Hips > LegL/R > KneeL/R > FootL/R (hind legs: the middle
##   joint is the hock, bending back). HandL/R and FootL/R carry the hooves.
## One skinned mesh: the barrel body and the neck are M.tube with chain skinning, legs too; rigid head, jaw, horns,
## crown, beard, hooves, tail; hair locks are cones on the tube surfaces; the stone is the "glow" material.
## Animation: poses are Dictionaries like the ape's (root/rootr, hips/hipsr, spine, chest, neck, head, tail, jaw, hl/hr
## front hoof targets + pl/pr knee poles, fl/fr hind hoof targets + kl/kr hock poles (root space), hal/har/ftl/ftr
## hoof pitch, flare, stiff). Walk / gallop from M.walk() + M.gait() (lateral sequence, like the ape's).
## Actions (the ape's set; t = seconds since start, w = wind):
##   swat   head down and swung out to its right, then a sideways horn-swing headbutt across the front at w ("hit")
##   pound  rears up on its hind legs, front hooves pawing high, stomps them down in front at w ("hit")
##   throw  scoops a boulder up in its teeth (Boulder shown from 0.3w), throws its head back, flings it at w ("release";
##          the rock leaves from the HandR marker in front of its mouth)
##   leap   the charge: crouches on its hind legs, horns down, flies stretched out (front legs tucked, horns first)
##          while st.air, lands on braced front legs
##   roar   head down, horns shaking, pawing the ground; then head up, mouth wide open for a huge bleat ("roar")
## Dead: a fainting goat: freezes stiff-legged in surprise, topples over onto its side with its legs sticking out
## ("step" when it lands), the stone goes dark.

const M := preload("res://scripts/battle/models_monster.gd")

const BONES := [
	["Root", -1, Vector3.ZERO],
	["Hips", 0, Vector3(0, 11.0, 4.6)],
	["Spine", 1, Vector3(0, 0.2, -4.6)],
	["Chest", 2, Vector3(0, 0.3, -4.6)],
	["Neck", 3, Vector3(0, 1.6, -2.6)],
	["Head", 4, Vector3(0, 4.2, -2.4)],
	["Jaw", 5, Vector3(0, -1.3, -1.6)],
	["Tail", 1, Vector3(0, 1.2, 3.8)],
	["ShoulderL", 3, Vector3(-2.5, -2.0, -0.6)],
	["ElbowL", 8, Vector3(0, -4.2, 0)],
	["HandL", 9, Vector3(0, -4.0, 0)],
	["ShoulderR", 3, Vector3(2.5, -2.0, -0.6)],
	["ElbowR", 11, Vector3(0, -4.2, 0)],
	["HandR", 12, Vector3(0, -4.0, 0)],
	["LegL", 1, Vector3(-2.5, -1.5, 0.6)],
	["KneeL", 14, Vector3(0, -4.2, 0)],
	["FootL", 15, Vector3(0, -4.0, 0)],
	["LegR", 1, Vector3(2.5, -1.5, 0.6)],
	["KneeR", 17, Vector3(0, -4.2, 0)],
	["FootR", 18, Vector3(0, -4.0, 0)],
]
const FUR := Color(0.7, 0.68, 0.64)
const FUR_SHADE := Color(0.5, 0.48, 0.45)
const MANE := Color(0.4, 0.38, 0.36)
const LOCK := Color(0.6, 0.58, 0.55)
const STRIPE := Color(0.33, 0.29, 0.26)
const SOCK := Color(0.3, 0.26, 0.23)
const BEARD := Color(0.7, 0.68, 0.64)
const HOOF := Color(0.11, 0.1, 0.1)
const NOSE := Color(0.22, 0.19, 0.19)
const MOUTH := Color(0.36, 0.1, 0.1)
const GOLD := Color(0.88, 0.66, 0.2)
const EYE := Color(0.5, 1.0, 0.28)
const STONE := Color(0.42, 1.0, 0.22)
const STONE_CORE := Color(0.8, 1.0, 0.55)
## The stone on the forehead (head bone space offset) and the way it faces.
const STONE_AT := Vector3(0, 1.32, -2.05)
const STONE_N := Vector3(0, 0.55, -0.835)


# ================================================================= model
## Hanging locks of hair on a tube: at fraction fr along it, on the side facing want; n strands.
static func _locks(b: M.SB, tb: Dictionary, fr: float, want: Vector3, length: float, r: float, n := 3, spread := 0.5) -> void:
	var rings: Array = tb["rings"]
	var ri := clampi(int(round(fr * (rings.size() - 1))), 0, rings.size() - 1)
	var ring: PackedVector3Array = rings[ri]
	var cen: Vector3 = tb["cent"][ri]
	var wv := want.normalized()
	var bestj := 0
	var bestd := -2.0
	for j in ring.size():
		var d := (ring[j] - cen).normalized().dot(wv)
		if d > bestd:
			bestd = d
			bestj = j
	var p := ring[bestj]
	var nn := (p - cen).normalized()
	var w: Array = tb["w"][ri]
	if not w.is_empty():
		b.fixed = w
	var side_v := nn.cross(Vector3.DOWN)
	if side_v.length_squared() < 0.01:
		side_v = Vector3.RIGHT
	side_v = side_v.normalized()
	var c0 := b.col
	for k in n:
		var m := float(k) - (n - 1) * 0.5
		var o := side_v * m * spread
		var jit := M.h3(p + Vector3(k * 1.7, 3.1, 0.7))
		var dir := (nn * 0.3 + Vector3.DOWN * 0.95 + side_v * m * 0.12).normalized()
		b.col = c0.darkened(0.2 * M.h3(p * 1.3 + Vector3(k, 0, 0)))
		M.cone(b, p - nn * 0.3 + o + Vector3(0, 0.25, 0), p + o + dir * length * (0.75 + 0.5 * jit), r, 5)
	b.col = c0


## Points of a ridged, curling ram horn from its root (head bone space; sx = side).
static func _horn_path(R: Vector3, sx: float) -> PackedVector3Array:
	var ry := 3.6
	var rz := 2.9
	var th0 := -1.35
	var C := R + Vector3(0, -ry * cos(th0), -rz * sin(th0))
	var out := PackedVector3Array()
	var n := 44
	for i in n:
		var t := float(i) / (n - 1)
		var th := th0 + t * 1.18 * TAU
		var k := 1.0 - 0.62 * t
		out.append(C + Vector3(sx * (2.3 * t + 0.5 * sin(PI * t)), ry * k * cos(th), rz * k * sin(th)))
	return out


static func build_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "billy"
	var bones := M.bones(BONES)
	var g := M.gpos(bones)
	var bi := M.bidx(bones)
	var b := M.SB.new()
	b.skinned = true
	b.dirt = 0.0
	# ---- the barrel body: rump to chest, skinned along the spine
	var coat := func(_f: float, p: Vector3, o: Vector3) -> Color:
		var under := smoothstep(0.0, 0.9, -o.y)
		var c := FUR.lerp(FUR_SHADE, under * 0.55)
		var stripe := smoothstep(0.92, 0.985, o.y) * (1.0 - smoothstep(7.5, 9.5, p.z))
		var cape := clampf((-p.z - 1.5) / 3.5, 0.0, 1.0) * smoothstep(-0.5, 0.4, o.y)
		c = c.lerp(MANE, cape * 0.85)
		c = c.lerp(STRIPE, stripe * 0.85)
		var n := M.h3(Vector3(floorf(p.x * 1.3), floorf(p.y * 1.3), floorf(p.z * 1.3)))
		return c.darkened(0.08 * n)
	b.use("fur")
	b.raw(FUR, 0.86)
	var tchain := [PackedVector3Array([Vector3(0, 11.2, 9.0), g["Hips"], g["Spine"], g["Chest"], g["Neck"]]),
		PackedInt32Array([bi["Hips"], bi["Hips"], bi["Spine"], bi["Chest"], bi["Neck"]])]
	var torso := M.tube(b, PackedVector3Array([Vector3(0, 11.4, 9.0), Vector3(0, 11.2, 7.0), Vector3(0, 11.0, 4.6), Vector3(0, 11.0, 0.0),
			Vector3(0, 11.4, -4.6), Vector3(0, 12.3, -7.4)]),
		PackedVector3Array([Vector3(2.1, 2.0, 2.3), Vector3(3.2, 3.0, 3.3), Vector3(3.5, 3.1, 3.6), Vector3(3.7, 3.0, 4.0),
			Vector3(3.6, 3.4, 4.3), Vector3(2.9, 3.0, 3.6)]),
		Vector3.UP, 40, 4, 2.0, tchain, 2.0, 1.8, 1.6, coat)
	# ---- the neck, up and forward from the chest
	var nchain := [PackedVector3Array([g["Chest"], g["Neck"], g["Head"]]), PackedInt32Array([bi["Chest"], bi["Neck"], bi["Head"]])]
	var neck := M.tube(b, PackedVector3Array([Vector3(0, 11.6, -5.4), g["Neck"], Vector3(0, 15.3, -8.4), g["Head"] + Vector3(0, 0.3, 0.2)]),
		PackedVector3Array([Vector3(2.8, 2.9, 3.2), Vector3(2.5, 2.5, 2.8), Vector3(2.0, 2.0, 2.3), Vector3(1.8, 1.8, 1.9)]),
		Vector3.BACK, 30, 3, 2.0, nchain, 1.6, 0.0, 0.0, coat)
	# ---- legs: front (knee forward) and hind (a thick ham, the hock back); dark socks below the joint
	var legs := []
	for side: String in ["L", "R"]:
		for hind: bool in [false, true]:
			var S: Vector3 = g[("Leg" if hind else "Shoulder") + side]
			var E: Vector3 = g[("Knee" if hind else "Elbow") + side]
			var W: Vector3 = g[("Foot" if hind else "Hand") + side]
			var bs: Array = [bi[("Leg" if hind else "Shoulder") + side], bi[("Knee" if hind else "Elbow") + side], bi[("Foot" if hind else "Hand") + side]]
			var ey := E.y
			var sock := func(_f: float, p: Vector3, _o: Vector3) -> Color:
				return FUR.lerp(SOCK, clampf((ey + 1.4 - p.y) / 2.2, 0.0, 1.0))
			var rad := PackedVector3Array([Vector3(1.1, 1.1, 1.1), Vector3(1.55, 1.6, 1.6), Vector3(1.45, 1.5, 1.5), Vector3(0.95, 0.95, 1.05),
				Vector3(0.82, 0.8, 0.85), Vector3(0.78, 0.78, 0.78), Vector3(0.85, 0.85, 0.85)])
			if hind:
				rad = PackedVector3Array([Vector3(1.5, 1.4, 1.6), Vector3(1.85, 1.6, 2.3), Vector3(1.7, 1.4, 2.1), Vector3(1.0, 0.95, 1.15),
					Vector3(0.82, 0.8, 0.85), Vector3(0.78, 0.78, 0.78), Vector3(0.85, 0.85, 0.85)])
			var leg := M.tube(b, PackedVector3Array([S + Vector3(0, 1.6, 0), S, S + Vector3(0, -2.2, 0), E, E + Vector3(0, -1.8, 0), W + Vector3(0, 0.6, 0), W + Vector3(0, -0.2, 0)]),
				rad, Vector3.FORWARD, 22, 3, 2.0, [PackedVector3Array([S + Vector3(0, 1.6, 0), S, E, W]), PackedInt32Array([bi["Hips" if hind else "Chest"], bs[0], bs[1], bs[2]])], 1.4,
				0.0, 0.0, sock)
			legs.append([leg, side, hind])
	# ---- shaggy hair: a long fringe under the belly, a ruff on the chest, a mane under the neck, leg feathers
	b.raw(LOCK, 0.9)
	for i in 14:
		var fr := lerpf(0.16, 0.86, float(i) / 13.0)
		for sx: float in [-1.0, 1.0]:
			_locks(b, torso, fr, Vector3(sx, -0.75, 0), 3.0, 0.5, 3, 0.55)
			_locks(b, torso, fr + 0.02, Vector3(sx * 0.45, -1.0, 0), 3.3, 0.5, 2, 0.6)
		_locks(b, torso, fr, Vector3(0, -1, 0), 2.6, 0.5, 2, 0.7)
	b.raw(MANE, 0.9)
	for i in 6:
		var fr := lerpf(0.15, 0.85, float(i) / 5.0)
		for sx: float in [-0.5, 0.0, 0.5]:
			_locks(b, neck, fr, Vector3(sx, -0.3, -1.0), 2.6 - 0.2 * i, 0.5, 2, 0.6)
		for sx: float in [-1.0, 1.0]:
			_locks(b, neck, fr, Vector3(sx, 0.2, 0.0), 1.8, 0.42, 2, 0.5)
	b.raw(MANE.lerp(LOCK, 0.4), 0.9)
	for i in 4:
		for sx: float in [-1.0, -0.4, 0.4, 1.0]:
			_locks(b, torso, 0.85 + 0.03 * i, Vector3(sx, -0.2, -1.0), 2.8, 0.5, 2, 0.55)
	b.raw(LOCK, 0.9)
	for e: Array in legs:
		var sx := -1.0 if e[1] == "L" else 1.0
		var tb: Dictionary = e[0]
		for fr: float in [0.4, 0.55]:
			_locks(b, tb, fr, Vector3(sx, 0, 0.6 if e[2] else 0.2), 1.6, 0.4, 3, 0.4)
			_locks(b, tb, fr, Vector3(0, 0, 1), 1.6, 0.4, 2, 0.4)
		b.raw(SOCK, 0.9)
		_locks(b, tb, 0.8, Vector3(0, 0, 1), 1.2, 0.36, 3, 0.3)
		_locks(b, tb, 0.8, Vector3(sx, 0, 0), 1.1, 0.34, 2, 0.3)
		b.raw(LOCK, 0.9)
	# ---- hooves: two dark toes, dewclaws behind
	for side: String in ["L", "R"]:
		for hind: bool in [false, true]:
			var bn: String = ("Foot" if hind else "Hand") + side
			var W: Vector3 = g[bn]
			b.rigid(bi[bn])
			b.use("horn")
			b.raw(HOOF, 0.45)
			for tx: float in [-1.0, 1.0]:
				b.push_at(W + Vector3(tx * 0.42, -1.3, -0.25), Basis(Vector3.UP, tx * 0.15) * Basis.from_scale(Vector3(0.95, 1.0, 1.35)))
				b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.52, 0.0), Vector2(0.5, 0.25), Vector2(0.42, 0.75), Vector2(0.3, 1.05), Vector2(0.0, 1.1)]), 12)
				b.pop()
				M.blob(b, W + Vector3(tx * 0.35, -0.3, 0.75), Vector3(0.2, 0.22, 0.24), Basis.IDENTITY, 6, 4)
	# ---- tail: a stubby tuft sticking up
	var T: Vector3 = g["Tail"]
	b.rigid(bi["Tail"])
	b.use("fur")
	b.raw(FUR.darkened(0.1), 0.9)
	M.blob(b, T + Vector3(0, 0.6, 0.4), Vector3(0.9, 1.4, 0.8), Basis(Vector3.RIGHT, 0.55), 12, 6)
	b.raw(STRIPE, 0.9)
	for k in 5:
		var a := (float(k) - 2.0) * 0.35
		M.cone(b, T + Vector3(sin(a) * 0.4, 1.2, 0.6), T + Vector3(sin(a) * 1.0, 2.6 - absf(a) * 0.6, 1.4), 0.4, 5)
	# ---- head
	var H: Vector3 = g["Head"]
	var J: Vector3 = g["Jaw"]
	b.rigid(bi["Head"])
	b.use("fur")
	b.raw(FUR, 0.86)
	M.blob(b, H + Vector3(0, 0.55, 0.3), Vector3(1.95, 1.85, 2.1), Basis.IDENTITY, 22, 12)
	# the face: a pale bridge, dark stripes from the eyes down the sides of the muzzle
	var face := func(f: float, _p: Vector3, o: Vector3) -> Color:
		var c := FUR.lerp(FUR.lightened(0.2), smoothstep(0.3, 0.9, o.y)).lerp(FUR_SHADE, smoothstep(0.2, 0.9, -o.y) * 0.4)
		var ax := absf(o.x)
		var st := smoothstep(0.3, 0.5, ax) * (1.0 - smoothstep(0.9, 0.99, ax)) * smoothstep(-0.45, -0.1, o.y) * (1.0 - smoothstep(0.75, 0.95, f))
		return c.lerp(Color(0.24, 0.22, 0.21), st * 0.9)
	M.tube(b, PackedVector3Array([H + Vector3(0, 0.55, -0.7), H + Vector3(0, -0.25, -2.6), H + Vector3(0, -0.95, -4.1), H + Vector3(0, -1.25, -4.9)]),
		PackedVector3Array([Vector3(1.6, 1.6, 1.6), Vector3(1.38, 1.22, 1.25), Vector3(1.08, 0.92, 0.95), Vector3(0.92, 0.78, 0.8)]),
		Vector3.UP, 22, 3, 2.0, [], 1.0, 0.0, 0.6, face)
	# cheek tufts
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			M.cone(b, H + Vector3(sx * 1.6, 0.1 - k * 0.35, -0.6 + k * 0.4), H + Vector3(sx * 2.4, -1.1 - k * 0.3, 0.0 + k * 0.4), 0.4, 5)
	# dark eye patches and heavy angry brows (inner ends down)
	b.raw(Color(0.2, 0.19, 0.18), 0.9)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.22, 0.88, -1.42), Vector3(0.72, 0.62, 0.6), Basis.IDENTITY, 12, 6)
		M.blob(b, H + Vector3(sx * 1.32, 1.5, -1.5), Vector3(0.95, 0.3, 0.48), Basis(Vector3.UP, sx * 0.45) * Basis(Vector3.BACK, sx * 0.45), 12, 6)
	# floppy ears sticking out sideways
	for sx: float in [-1.0, 1.0]:
		b.raw(FUR.darkened(0.05), 0.88)
		var eb := Basis(Vector3.BACK, sx * -0.4) * Basis(Vector3.UP, sx * 0.35)
		M.blob(b, H + Vector3(sx * 1.9, 0.55, 0.45) + eb * Vector3(sx * 1.0, 0, 0), Vector3(1.35, 0.3, 0.6), eb, 12, 6)
		b.use("skin")
		b.raw(Color(0.62, 0.43, 0.4), 0.6)
		M.blob(b, H + Vector3(sx * 1.9, 0.45, 0.25) + eb * Vector3(sx * 1.1, 0, 0), Vector3(1.05, 0.2, 0.36), eb, 10, 5)
		b.use("fur")
	# nose and nostrils
	b.use("skin")
	b.raw(NOSE, 0.55)
	M.blob(b, H + Vector3(0, -1.0, -5.4), Vector3(0.82, 0.55, 0.38), Basis(Vector3.RIGHT, 0.4), 14, 7)
	b.raw(Color(0.06, 0.04, 0.04), 0.7)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 0.33, -1.05, -5.72), Vector3(0.2, 0.13, 0.1), Basis(Vector3.BACK, sx * 0.5), 8, 4)
	# the upper mouth (inside) and two goofy buck teeth
	b.raw(MOUTH, 0.55)
	b.m2 = 1.0
	M.blob(b, H + Vector3(0, -1.85, -3.6), Vector3(0.85, 0.3, 1.5), Basis.IDENTITY, 12, 6)
	b.m2 = 0.0
	b.use("horn")
	b.raw(Color(0.93, 0.9, 0.78), 0.35)
	for sx: float in [-1.0, 1.0]:
		b.push_at(H + Vector3(sx * 0.21, -2.05, -4.95), Basis(Vector3.RIGHT, 0.15))
		b.box(Vector3.ZERO, Vector3(0.38, 0.6, 0.2))
		b.pop()
	# eyes: glowing green, set wide, a black goat slit across each
	for sx: float in [-1.0, 1.0]:
		var ec := H + Vector3(sx * 1.3, 0.88, -1.62)
		var en := Vector3(sx * 0.6, 0.05, -0.8).normalized()
		b.raw(EYE, 0.2, 0.0, 4.0)
		M.blob(b, ec, Vector3(0.56, 0.44, 0.5), Basis(Vector3.BACK, sx * 0.3), 14, 7)
		b.raw(Color(0.02, 0.02, 0.02), 0.2)
		b.push_at(ec + en * 0.46, Basis.looking_at(-en, Vector3.UP))
		b.box(Vector3.ZERO, Vector3(0.66, 0.15, 0.08))
		b.pop()
	# ---- the comet stone in a golden setting, and glowing veins spreading from it
	var sc := H + STONE_AT
	var sbas := Basis.looking_at(-STONE_N, Vector3.UP)
	b.raw(GOLD, 0.3)
	b.cyl(sc - STONE_N * 0.45, sc + STONE_N * 0.12, 1.05, 14, true, 0.95)
	for k in 4:
		var a := TAU * (k + 0.5) / 4.0
		var off := sbas * Vector3(cos(a) * 0.95, sin(a) * 1.2, 0)
		M.cone(b, sc + off + STONE_N * 0.05, sc + off * 0.72 + STONE_N * 0.55, 0.16, 5)
	b.use("glow")
	b.raw(STONE, 0.3)
	M.blob(b, sc + STONE_N * 0.25, Vector3(0.82, 1.15, 0.6), sbas, 6, 4)
	b.raw(STONE_CORE, 0.3)
	M.blob(b, sc + STONE_N * 0.5, Vector3(0.42, 0.62, 0.42), sbas, 6, 3)
	b.raw(STONE, 0.3)
	for k in 5:
		var a := -0.4 + PI * 0.25 * k + PI
		var d := sbas * Vector3(cos(a), sin(a) * 0.8, 0)
		M.cone(b, sc + d * 0.95 - STONE_N * 0.05, sc + d * 1.55 - STONE_N * 0.2, 0.1, 4)
	# ---- the horns: huge ridged golden ram curls
	b.use("horn")
	b.raw(GOLD, 0.3)
	for sx: float in [-1.0, 1.0]:
		var hp := _horn_path(H + Vector3(sx * 1.35, 1.8, -0.2), sx)
		var hr := PackedVector3Array()
		for i in hp.size():
			var t := float(i) / (hp.size() - 1)
			var r := lerpf(0.88, 0.14, pow(t, 0.85)) * (1.07 if i % 2 == 0 else 0.97)
			hr.append(Vector3(r, r, r))
		M.tube(b, hp, hr, Vector3(sx, 0, 0), 12, 2, 2.0, [], 1.0, 0.5, 0.15)
	# ---- a battered golden crown jammed on between the horns, a bit crooked, one point bent
	var cb := Basis(Vector3.BACK, 0.2) * Basis(Vector3.RIGHT, -0.12)
	var cc := H + Vector3(0.1, 2.45, 0.8)
	b.raw(GOLD.lightened(0.08), 0.28)
	b.push(Transform3D(cb, cc))
	b.cyl(Vector3.ZERO, Vector3(0, 0.7, 0), 0.92, 16, false, 1.04)
	b.cyl(Vector3(0, -0.02, 0), Vector3(0, 0.14, 0), 0.98, 16, false, 0.99)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3
		var base := Vector3(cos(a) * 1.0, 0.62, sin(a) * 1.0)
		var tip := Vector3(cos(a) * 1.2, 1.75, sin(a) * 1.2)
		if k == 2:
			tip = Vector3(cos(a) * 1.9, 1.05, sin(a) * 1.9)
		M.cone(b, base, tip, 0.33, 5)
	b.raw(Color(0.85, 0.12, 0.1), 0.2, 0.0, 0.6)
	for k in 5:
		var a := TAU * k / 5.0 + 0.3 + PI / 5.0
		M.blob(b, Vector3(cos(a) * 1.02, 0.35, sin(a) * 1.02), Vector3(0.16, 0.16, 0.16), Basis.IDENTITY, 6, 4)
	b.pop()
	# ---- the jaw: chin, the inside of the mouth, little teeth, and the long beard
	b.rigid(bi["Jaw"])
	b.use("fur")
	b.raw(FUR.darkened(0.04), 0.86)
	M.tube(b, PackedVector3Array([J + Vector3(0, 0.0, 0.3), J + Vector3(0, -0.55, -1.6), J + Vector3(0, -0.75, -3.0)]),
		PackedVector3Array([Vector3(1.1, 0.6, 0.7), Vector3(0.95, 0.5, 0.6), Vector3(0.72, 0.4, 0.5)]), Vector3.UP, 16, 3, 2.0, [], 1.0, 0.0, 0.45)
	b.use("skin")
	b.raw(MOUTH, 0.55)
	b.m2 = 1.0
	M.blob(b, J + Vector3(0, -0.1, -1.7), Vector3(0.8, 0.28, 1.45), Basis.IDENTITY, 12, 6)
	b.m2 = 0.0
	b.use("horn")
	b.raw(Color(0.93, 0.9, 0.78), 0.35)
	for k in 4:
		b.box(J + Vector3(-0.42 + 0.28 * k, -0.15, -3.25 + absf(k - 1.5) * 0.12), Vector3(0.22, 0.3, 0.14))
	b.use("fur")
	b.raw(BEARD, 0.9)
	M.tube(b, PackedVector3Array([J + Vector3(0, -0.6, -2.2), J + Vector3(0, -2.0, -2.0), J + Vector3(0, -3.5, -1.6), J + Vector3(0, -5.0, -1.0)]),
		PackedVector3Array([Vector3(0.95, 0.75, 0.75), Vector3(0.88, 0.7, 0.7), Vector3(0.55, 0.45, 0.45), Vector3(0.12, 0.12, 0.12)]),
		Vector3.FORWARD, 14, 3, 2.0, [], 1.0, 0.4, 0.0)
	for k in 7:
		var x := (float(k) - 3.0) * 0.28
		M.cone(b, J + Vector3(x, -1.0, -2.1 + absf(x) * 0.3), J + Vector3(x * 1.5, -3.6 - (1.0 - absf(x)) * 1.0, -1.6), 0.32, 5)
	var sk := M.skin_mesh(root, "billy", b, bones)
	sk.name = "Skeleton"
	# ---- the game's nodes
	var C: Vector3 = g["Chest"]
	M.mark(root, "CamTarget", bi["Chest"], C, Vector3(0, 14.0, -6.0))
	M.mark(root, "Mouth", bi["Head"], H, H + Vector3(0, -1.7, -5.3))
	M.mark(root, "HandR", bi["Head"], H, H + Vector3(0, -2.0, -7.0))
	M.hit(root, "Head", bi["Head"], H, H + Vector3(0, 0.4, 0.5), H + Vector3(0, -1.15, -3.6), 1.7)
	M.hit(root, "Stone", bi["Head"], H, sc + STONE_N * 0.3, sc + STONE_N * 0.3, 1.25, true)
	M.hit(root, "Neck", bi["Neck"], g["Neck"], Vector3(0, 12.4, -6.4), Vector3(0, 15.6, -8.5), 2.3)
	M.hit(root, "Chest", bi["Chest"], C, Vector3(0, 11.2, -6.2), Vector3(0, 11.2, -2.0), 3.9)
	M.hit(root, "Rump", bi["Hips"], g["Hips"], Vector3(0, 11.0, 0.6), Vector3(0, 11.2, 7.4), 3.6)
	for side: String in ["L", "R"]:
		M.hit(root, "LegF" + side, bi["Shoulder" + side], g["Shoulder" + side], g["Shoulder" + side], g["Elbow" + side], 1.7)
		M.hit(root, "ShinF" + side, bi["Elbow" + side], g["Elbow" + side], g["Elbow" + side], g["Hand" + side] + Vector3(0, -0.6, 0), 1.0)
		M.hit(root, "LegH" + side, bi["Leg" + side], g["Leg" + side], g["Leg" + side], g["Knee" + side], 2.1)
		M.hit(root, "ShinH" + side, bi["Knee" + side], g["Knee" + side], g["Knee" + side], g["Foot" + side] + Vector3(0, -0.6, 0), 1.0)
	M.boulder(root, "billy", Color(0.52, 0.47, 0.4), 0.5)
	return root


# ================================================================= animation
static func bind(a: Dictionary) -> void:
	a["open_acts"] = ["leap"]
	a["limbs"] = [
		M.limb(a, "ShoulderL", "ElbowL", "HandL", "hl", "pl", "hal", Vector3(0, 0, -1), true),
		M.limb(a, "ShoulderR", "ElbowR", "HandR", "hr", "pr", "har", Vector3(0, 0, -1), true),
		M.limb(a, "LegL", "KneeL", "FootL", "fl", "kl", "ftl", Vector3(0, 0, 1), true),
		M.limb(a, "LegR", "KneeR", "FootR", "fr", "kr", "ftr", Vector3(0, 0, 1), true)]
	a["body"] = [["Root", "root", "rootr"], ["Hips", "hips", "hipsr"], ["Spine", "", "spine"], ["Chest", "", "chest"],
		["Neck", "", "neck"], ["Head", "", "head"], ["Tail", "", "tail"]]


## Standing square on four legs.
static func _stand() -> Dictionary:
	return {"root": Vector3.ZERO, "rootr": Vector3.ZERO, "hips": Vector3(0, 10.5, 4.6), "hipsr": Vector3.ZERO,
		"spine": Vector3.ZERO, "chest": Vector3.ZERO, "neck": Vector3.ZERO, "head": Vector3.ZERO, "tail": Vector3.ZERO, "jaw": 0.05,
		"hl": Vector3(-2.6, 1.3, -5.4), "hr": Vector3(2.6, 1.3, -5.4), "pl": Vector3(0, 0, -1), "pr": Vector3(0, 0, -1),
		"fl": Vector3(-2.6, 1.3, 5.0), "fr": Vector3(2.6, 1.3, 5.0), "kl": Vector3(0, 0, 1), "kr": Vector3(0, 0, 1),
		"hal": 0.0, "har": 0.0, "ftl": 0.0, "ftr": 0.0, "flare": 0.0, "stiff": 0.0}


## Walking, galloping and standing still (chewing, tail flicking), hooves planted by the gait.
static func _loco(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> Dictionary:
	var spd := absf(float(c["speed"]))
	a["mv"] = move_toward(a["mv"], clampf(maxf(spd, absf(float(c["turn"])) * 8.0) / 1.5, 0.0, 1.0), dt * 2.0)
	a["run"] = move_toward(a["run"], smoothstep(6.5, 9.5, spd), dt * 1.5)
	var mv: float = a["mv"]
	var run: float = a["run"]
	var rs := 1.0 + 0.15 * float(c["rage"])
	var f := lerpf(0.55, 1.0, run) * rs
	var S := spd / f
	var duty := lerpf(0.64, 0.4, run)
	var offs := [lerpf(0.25, 0.5, run), lerpf(0.75, 0.62, run), 0.0, lerpf(0.5, 0.1, run)]
	var lp := M.walk(a, c, dt, f * (0.6 + 0.4 * mv), offs, ev)
	var ph: float = a["ph"]
	var clock: float = c["clock"]
	var still := 1.0 - mv
	var P := _stand()
	var breathe := sin(clock * 1.3)
	var bob := -0.22 * mv * (0.5 + 0.5 * cos(4.0 * TAU * ph)) * (1.0 - run) + 0.6 * run * sin(TAU * ph)
	P["hips"] = Vector3(0.0, 10.5 + bob + 0.05 * breathe - 0.3 * run, 4.6)
	P["hipsr"] = Vector3(0.07 * run * sin(TAU * ph + 1.2), 0.04 * mv * sin(TAU * ph) + float(c["turn"]) * 0.1, 0.03 * mv * sin(TAU * ph) * (1.0 - run))
	P["spine"] = Vector3(0.05 * run * sin(TAU * ph + 2.2), 0.0, -0.02 * mv * sin(TAU * ph))
	P["chest"] = Vector3(0.02 * breathe, -0.04 * mv * sin(TAU * ph), -float(c["turn"]) * 0.06)
	P["neck"] = Vector3(0.04 * sin(clock * 0.37) - 0.18 * run, 0.12 * sin(clock * 0.23) * still, 0.0)
	P["head"] = Vector3(0.05 * sin(clock * 0.5) - bob * 0.05 - 0.1 * run, 0.14 * sin(clock * 0.31 + 1.0) * still, 0.06 * sin(clock * 0.27) * still)
	# chewing its cud when it stands still
	P["jaw"] = 0.05 + 0.12 * maxf(0.0, sin(clock * 3.2)) * still * (0.5 + 0.5 * sin(clock * 0.4)) + 0.15 * run
	P["tail"] = Vector3(-0.15 + 0.12 * sin(clock * 2.0) - 0.3 * run, 0.0, 0.35 * sin(clock * 6.0) * (0.3 + 0.7 * maxf(0.0, sin(clock * 0.7))))
	var neutral := [Vector3(-2.6, 1.3, -5.4), Vector3(2.6, 1.3, -5.4), Vector3(-2.6, 1.3, 5.0), Vector3(2.6, 1.3, 5.0)]
	var lifts := [2.2, 2.2, 1.8, 1.8]
	var keys := ["hl", "hr", "fl", "fr"]
	var pk := ["hal", "har", "ftl", "ftr"]
	for i in 4:
		var n: Vector3 = neutral[i]
		if i < 2:
			n.z -= 1.0 * run
		else:
			n.z += 0.6 * run
		P[keys[i]] = M.gait(n, lp[i], duty, S, float(lifts[i]) * mv)
		var sw := clampf((lp[i] - duty) / (1.0 - duty), 0.0, 1.0)
		P[pk[i]] = -0.7 * sin(PI * sw) * mv
	return P


static func _action(a: Dictionary, c: Dictionary, P0: Dictionary, ev: Array) -> Dictionary:
	var act: String = c["act"]
	var t: float = c["t"]
	var w: float = c["wind"]
	var L: float = c["len"]
	var S0 := _stand()
	a["holding"] = false
	match act:
		"swat":
			# head down and out to its right, then the horns swing across the front
			var cock := M.over(S0, {"hips": Vector3(0, 10.0, 5.0), "hipsr": Vector3(-0.05, -0.25, 0.04), "chest": Vector3(0, -0.2, 0),
				"neck": Vector3(-0.45, -0.55, 0.3), "head": Vector3(-0.25, -0.4, 0.25), "jaw": 0.3, "tail": Vector3(-0.5, 0, 0),
				"hl": Vector3(-3.3, 1.3, -6.2), "hr": Vector3(3.0, 1.3, -4.8), "fl": Vector3(-2.8, 1.3, 5.6)})
			var peak := M.over(cock, {"neck": Vector3(-0.5, -0.7, 0.35), "head": Vector3(-0.3, -0.5, 0.3), "jaw": 0.4})
			var strike := M.over(cock, {"hips": Vector3(0, 10.0, 3.8), "hipsr": Vector3(-0.05, 0.3, -0.04), "chest": Vector3(0, 0.25, 0),
				"neck": Vector3(-0.5, 0.6, -0.35), "head": Vector3(-0.3, 0.5, -0.3), "jaw": 0.5, "hl": Vector3(-2.8, 1.3, -6.6), "hr": Vector3(3.3, 1.3, -6.2)})
			var follow := M.over(strike, {"neck": Vector3(-0.4, 0.8, -0.3), "head": Vector3(-0.2, 0.65, -0.25)})
			return M.keys([[0.0, P0], [0.55 * w, cock], [0.85 * w, peak], [w, strike, 1], [w + 0.3, follow, 2], [L, P0]], t)
		"pound":
			# rears up on its hind legs, then stomps both front hooves down
			var rise := M.over(S0, {"hips": Vector3(0, 10.1, 5.2), "hipsr": Vector3(0.5, 0, 0), "neck": Vector3(-0.3, 0, 0), "head": Vector3(-0.15, 0, 0),
				"hl": Vector3(-2.6, 8.5, -7.5), "hr": Vector3(2.6, 7.5, -7.0), "hal": -0.8, "har": -0.6, "fl": Vector3(-2.6, 1.3, 4.8), "fr": Vector3(2.6, 1.3, 4.8),
				"jaw": 0.3, "tail": Vector3(-0.6, 0, 0)})
			var peak := M.over(rise, {"hips": Vector3(0, 9.7, 5.6), "hipsr": Vector3(0.95, 0, 0), "spine": Vector3(0.05, 0, 0),
				"neck": Vector3(-0.55, 0, 0), "head": Vector3(-0.3, 0, 0), "hl": Vector3(-2.8, 14.0, -7.5), "hr": Vector3(2.8, 12.5, -8.0),
				"hal": -1.0, "har": -0.8, "jaw": 0.55, "flare": 0.3})
			var paw := M.over(peak, {"hl": Vector3(-2.8, 12.5, -8.0), "hr": Vector3(2.8, 14.0, -7.5)})
			var slam := M.over(S0, {"hips": Vector3(0, 9.6, 4.0), "hipsr": Vector3(-0.12, 0, 0), "neck": Vector3(-0.4, 0, 0), "head": Vector3(-0.2, 0, 0),
				"hl": Vector3(-2.9, 1.3, -8.2), "hr": Vector3(2.9, 1.3, -8.2), "fl": Vector3(-2.7, 1.3, 4.6), "fr": Vector3(2.7, 1.3, 4.6), "jaw": 0.55,
				"tail": Vector3(-0.3, 0, 0)})
			return M.keys([[0.0, P0], [0.45 * w, rise], [0.75 * w, peak], [0.88 * w, paw], [w, slam, 1], [w + 0.5, slam], [L, P0]], t)
		"throw":
			# scoops a boulder up in its teeth, throws its head back and flings it
			a["holding"] = t >= 0.3 * w and t < w
			var scoop := M.over(S0, {"hips": Vector3(0, 10.0, 4.6), "hipsr": Vector3(-0.15, 0, 0), "chest": Vector3(-0.1, 0, 0),
				"neck": Vector3(-1.05, 0, 0), "head": Vector3(-0.45, 0, 0), "jaw": 0.75,
				"hl": Vector3(-3.4, 1.3, -5.6), "hr": Vector3(3.4, 1.3, -5.6)})
			var lift := M.over(S0, {"hipsr": Vector3(0.1, 0, 0), "neck": Vector3(0.2, 0, 0), "head": Vector3(0.15, 0, 0), "jaw": 0.5})
			var cock := M.over(S0, {"hips": Vector3(0, 10.2, 5.4), "hipsr": Vector3(0.3, 0, 0), "neck": Vector3(0.5, 0, 0), "head": Vector3(0.45, 0, 0),
				"jaw": 0.5, "hr": Vector3(2.6, 3.8, -6.6), "har": -0.6, "tail": Vector3(-0.5, 0, 0)})
			var rel := M.over(S0, {"hips": Vector3(0, 10.0, 3.8), "hipsr": Vector3(-0.1, 0, 0), "neck": Vector3(-0.45, 0, 0), "head": Vector3(-0.45, 0, 0),
				"jaw": 0.95, "hl": Vector3(-2.7, 1.3, -6.6), "hr": Vector3(2.7, 1.3, -6.8)})
			var follow := M.over(rel, {"neck": Vector3(-0.3, 0, 0), "head": Vector3(-0.2, 0, 0), "jaw": 0.6})
			return M.keys([[0.0, P0], [0.3 * w, scoop], [0.62 * w, lift], [0.85 * w, cock], [w, rel, 1], [w + 0.35, follow, 2], [L, P0]], t)
		"leap":
			# the charge: crouch on the hind legs, horns down, then fly horns first
			var crouch := M.over(P0, {"hips": Vector3(0, 8.0, 5.6), "hipsr": Vector3(0.12, 0, 0), "spine": Vector3(-0.05, 0, 0),
				"neck": Vector3(-0.65, 0, 0), "head": Vector3(-0.35, 0, 0), "fl": Vector3(-2.6, 1.3, 5.4), "fr": Vector3(2.6, 1.3, 5.4),
				"hl": Vector3(-2.6, 1.3, -5.6), "hr": Vector3(2.6, 1.3, -5.6), "jaw": 0.25, "tail": Vector3(-0.5, 0, 0)})
			var fly := M.over(S0, {"hips": Vector3(0, 10.5, 4.6), "hipsr": Vector3(-0.08, 0, 0), "spine": Vector3(0.05, 0, 0),
				"neck": Vector3(-0.6, 0, 0), "head": Vector3(-0.5, 0, 0), "jaw": 0.35,
				"hl": Vector3(-2.5, 6.0, -9.0), "hr": Vector3(2.5, 6.0, -9.0), "pl": Vector3(0, 0.3, -1), "pr": Vector3(0, 0.3, -1), "hal": -1.2, "har": -1.2,
				"fl": Vector3(-2.6, 3.6, 12.0), "fr": Vector3(2.6, 3.6, 12.0), "ftl": 1.0, "ftr": 1.0, "tail": Vector3(-0.8, 0, 0), "flare": 0.3})
			var land := M.over(S0, {"hips": Vector3(0, 9.0, 4.2), "hipsr": Vector3(-0.15, 0, 0), "neck": Vector3(-0.55, 0, 0), "head": Vector3(-0.3, 0, 0),
				"hl": Vector3(-3.2, 1.3, -7.2), "hr": Vector3(3.2, 1.3, -7.2), "fl": Vector3(-2.8, 1.3, 4.0), "fr": Vector3(2.8, 1.3, 4.0), "jaw": 0.45})
			var P := M.keys([[0.0, P0], [0.8 * w, crouch]], t)
			if c["air"]:
				return M.mix(P, fly, float(a["air_w"]))
			if float(a["land_t"]) < 1.0:
				return M.mix(P0, land, 1.0 - smoothstep(0.2, 1.0, float(a["land_t"])))
			return P
		"roar":
			# head down, shaking its horns and pawing the ground; then head up for a huge bleat
			var lower := M.over(S0, {"hips": Vector3(0, 10.2, 4.9), "neck": Vector3(-0.4, 0, 0), "head": Vector3(-0.3, 0, 0), "jaw": 0.15,
				"tail": Vector3(-0.4, 0, 0)})
			var roar := M.over(S0, {"hips": Vector3(0, 10.7, 5.0), "hipsr": Vector3(0.1, 0, 0), "neck": Vector3(0.3, 0, 0), "head": Vector3(-0.22, 0, 0),
				"jaw": 0.9, "hl": Vector3(-2.9, 1.3, -5.8), "hr": Vector3(2.9, 1.3, -5.8), "tail": Vector3(-0.9, 0, 0), "flare": 0.8})
			var P := M.keys([[0.0, P0], [0.45, lower], [w - 0.15, lower], [w + 0.2, roar, 2], [L - 0.6, roar], [L, P0]], t)
			var pw := smoothstep(0.45, 0.65, t) * (1.0 - smoothstep(w - 0.4, w - 0.15, t))
			if pw > 0.0:
				# scraping the ground with the right front hoof, the horns tossing side to side
				var u := fposmod((t - 0.45) * 1.5, 1.0)
				var scrape := Vector3(2.7, 1.3, -6.8).lerp(Vector3(2.7, 1.3, -3.6), smoothstep(0.0, 0.55, u))
				if u > 0.55:
					var v := (u - 0.55) / 0.45
					scrape = Vector3(2.7, 1.3 + 2.4 * sin(PI * v), lerpf(-3.6, -6.8, v))
				P["hr"] = (P["hr"] as Vector3).lerp(scrape, pw)
				P["har"] = lerpf(float(P["har"]), -0.4, pw)
				P["head"] = (P["head"] as Vector3) + Vector3(0, 0.3 * sin(t * 5.0), 0.15 * sin(t * 5.0)) * pw
			if t > w and t < L - 0.5:
				P["head"] = (P["head"] as Vector3) + Vector3(0.04 * sin(t * 7.0), 0.1 * sin(t * 9.0), 0.06 * sin(t * 13.0))
				P["jaw"] = float(P["jaw"]) + 0.08 * sin(t * 17.0)
			return P
	return P0


## The fainting goat: freezes stiff-legged, then topples over onto its left side.
static func _dead(c: Dictionary, P0: Dictionary) -> Dictionary:
	var shock := M.over(P0, {"hips": Vector3(0, 11.0, 4.6), "hipsr": Vector3.ZERO, "spine": Vector3.ZERO, "chest": Vector3.ZERO,
		"neck": Vector3(0.3, 0, 0), "head": Vector3(0.2, 0, 0), "jaw": 0.7, "tail": Vector3(-1.0, 0, 0), "stiff": 1.0})
	var wobble := M.over(shock, {"hipsr": Vector3(0, 0, -0.08)})
	var tip := M.over(shock, {"hips": Vector3(-0.8, 9.6, 4.6), "hipsr": Vector3(0, 0, 0.55)})
	var down := M.over(shock, {"hips": Vector3(-1.0, 3.9, 4.6), "hipsr": Vector3(0, 0, 1.5), "neck": Vector3(0.1, 0, -0.2), "head": Vector3(0.0, 0.1, -0.2),
		"jaw": 0.5, "tail": Vector3(-0.3, 0, 0)})
	var bounce := M.over(down, {"hips": Vector3(-1.0, 4.6, 4.6), "hipsr": Vector3(0, 0, 1.4)})
	return M.keys([[0.0, P0], [0.3, shock, 2], [0.65, wobble], [1.0, shock], [1.55, tip, 1], [1.95, down, 1], [2.15, bounce, 2], [2.4, down, 1]], float(c["dead_t"]))


## Stiff legs for the faint: each leg straight out from its joint, a little splayed, in the body's own frame.
static func _stiff(a: Dictionary, P: Dictionary, k: float) -> void:
	var G: Array[Transform3D] = a["G"]
	var inv := G[0].affine_inverse()
	var keys := ["hl", "hr", "fl", "fr"]
	var i := 0
	for L: Dictionary in a["limbs"]:
		var os: Vector3 = L["os"]
		var sx := signf(os.x)
		var want: Vector3 = inv * (G[L["p"]] * (os + Vector3(sx * 1.6, -7.9, 0.6 if i >= 2 else -0.6)))
		P[keys[i]] = (P[keys[i]] as Vector3).lerp(want, k)
		i += 1


static func pose(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> void:
	var P := _loco(a, c, dt, ev)
	a["holding"] = false
	if float(c["aw"]) > 0.0:
		P = M.mix(P, _action(a, c, P, ev), float(c["aw"]))
	M.look(P, c, "neck", "head", 1.0 - (float(c["aw"]) if c["act"] == "roar" else 0.0))
	M.flinch(P, c, "chest", "head")
	var dead: bool = c["dead"]
	if dead:
		var dtt: float = c["dead_t"]
		P = _dead(c, P)
		if dtt >= 1.95 and not a["fell"]:
			a["fell"] = true
			ev.append("step")
	else:
		a["fell"] = false
	a["flare"] = float(P.get("flare", 0.0))
	a["heat"] = 0.0
	a["mouth_tilt"] = float(P["jaw"]) * 0.5
	M.body(a, P, a["body"])
	M.jaw(a, "Jaw", float(P["jaw"]))
	var stiff := float(P.get("stiff", 0.0))
	for L: Dictionary in a["limbs"]:
		L["flat"] = stiff < 0.5
	if stiff > 0.0:
		_stiff(a, P, stiff)
	M.limbs(a, P)
