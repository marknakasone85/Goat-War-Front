extends RefCounted
## Old Granite, the rock giant (models_monster.gd loads this file; see its header for the API and how to add a monster).
## ~28 m tall: a walking mountain of grey granite blocks with snow on every flat top, a little moss low down, a few
## pine trees on its shoulders, icicles under its brow, glowing blue eyes, and a GLOWING BLUE CRYSTAL HEART in the
## chest: the weak spot (Hit_Crystal, the first hitbox a shot from the front meets).
## Skeleton (rest = standing, arms hanging, rest rotations identity):
##   Root > Hips > Spine > Chest > Neck > Head > Jaw;  Chest > ShoulderL/R > ElbowL/R > HandL/R;  Hips > LegL/R > KneeL/R > FootL/R
## One skinned mesh: a smooth rock torso, arms and legs (M.tube, chain skinning) wearing rigid faceted granite blocks
## (M.rock), the crystal shards and eyes ("glow" material: pulse, rage, hurt flash, goes dark when it dies).
## Animation: poses are Dictionaries like the ape's (root/rootr, hips/hipsr, spine, chest, neck, head, jaw, hl/hr hand
## targets + pl/pr elbow poles, fl/fr foot targets + kl/kr knee poles, hal/har, ftl/ftr, flare).
## Actions (t = seconds since start, w = wind):
##   slam   both fists up over its head (0..0.78w), then smashed down in front of it at w ("hit"), leaning forward
##   throw  stoops, rips a boulder out of the ground (Boulder shown from 0.3w), lifts it over its head, cocks back,
##          hurls it forward at w ("release"; the rock leaves from the HandR marker)
##   quake  shifts its weight to the right leg and lifts the left foot to hip height (a very slow, obvious wind-up),
##          arms out for balance, stamps at w ("hit")
##   roar   gathers itself, then arms wide and head back; the jaw opens, the mouth and the crystal flare
## Dead: shakes, kneels, falls forward onto its face over ~2.4 s ("step" when it lands), the crystal goes dark.

const M := preload("res://scripts/battle/models_monster.gd")
const K := preload("res://scripts/battle/models_mats.gd")

const BONES := [
	["Root", -1, Vector3.ZERO],
	["Hips", 0, Vector3(0, 12.0, 0)],
	["Spine", 1, Vector3(0, 2.8, 0)],
	["Chest", 2, Vector3(0, 3.2, 0)],
	["Neck", 3, Vector3(0, 4.2, -0.2)],
	["Head", 4, Vector3(0, 2.0, -0.7)],
	["Jaw", 5, Vector3(0, -1.0, -1.4)],
	["ShoulderL", 3, Vector3(-10.0, 2.6, 0)],
	["ElbowL", 7, Vector3(0, -7.6, 0)],
	["HandL", 8, Vector3(0, -7.4, 0)],
	["ShoulderR", 3, Vector3(10.0, 2.6, 0)],
	["ElbowR", 10, Vector3(0, -7.6, 0)],
	["HandR", 11, Vector3(0, -7.4, 0)],
	["LegL", 1, Vector3(-4.2, -0.5, 0)],
	["KneeL", 13, Vector3(0, -5.4, 0)],
	["FootL", 14, Vector3(0, -5.2, 0)],
	["LegR", 1, Vector3(4.2, -0.5, 0)],
	["KneeR", 16, Vector3(0, -5.4, 0)],
	["FootR", 17, Vector3(0, -5.2, 0)],
]
const CRYS_CORE := Color(0.16, 0.62, 1.0)
const CRYS_TIP := Color(0.3, 0.8, 1.0)
const CRYS := Color(0.08, 0.46, 1.0)
const CRYS_DEEP := Color(0.04, 0.3, 0.95)
const HEART := Vector3(0, 18.2, -3.8)


# ================================================================= model
## A faceted granite block rigid on one bone. shade < 1 darker; snow / moss as in M.rock.
static func _blk(b: M.SB, bone: int, c: Vector3, size: Vector3, sd: int, n := 4, snow := 0.8, moss := 0.0, shade := 1.0,
		rot := Vector3.ZERO, rnd := 0.24) -> void:
	b.rigid(bone)
	var jr := Vector3(M.h3(Vector3(sd, 1.1, 2.3)) - 0.5, M.h3(Vector3(sd, 4.1, 0.3)) - 0.5, M.h3(Vector3(sd, 7.7, 1.9)) - 0.5) * 0.3
	var bas := Basis.from_euler(rot + jr)
	var k := 0.9 + 0.2 * M.h3(Vector3(sd, 9.1, 5.5))
	var tint := Color(0.46 * shade * k, 0.465 * shade * k, 0.49 * shade * k)
	M.rock(b, c, size, bas, sd, n, rnd, 0.1, snow, moss, tint)


## A hexagonal crystal shard: a prism ending in a point.
static func _crystal(b: M.SB, base: Vector3, dir: Vector3, ln: float, r: float, col: Color) -> void:
	var d := dir.normalized()
	b.raw(col, 0.3)
	var mid := base + d * ln * 0.7
	b.cyl(base, mid, r, 6, true, r * 0.92, true)
	b.cyl(mid, base + d * ln, r * 0.92, 6, true, 0.03, true)


## A little pine tree (trunk + three cones), base at p.
static func _pine(b: M.SB, p: Vector3, s: float) -> void:
	b.raw(Color(0.28, 0.19, 0.12), 0.9)
	b.cyl(p + Vector3(0, -0.2, 0), p + Vector3(0, 1.3 * s, 0), 0.22 * s, 6)
	b.raw(Color(0.1, 0.27, 0.14), 0.9)
	M.cone(b, p + Vector3(0, 0.9 * s, 0), p + Vector3(0, 3.0 * s, 0), 1.35 * s, 8)
	M.cone(b, p + Vector3(0, 2.1 * s, 0), p + Vector3(0, 4.0 * s, 0), 1.05 * s, 8)
	M.cone(b, p + Vector3(0, 3.2 * s, 0), p + Vector3(0, 5.2 * s, 0), 0.75 * s, 8)


static func _boulder(root: Node3D) -> void:
	var b := M.SB.new()
	b.use("rock")
	b.paint(1.0, 0.9)
	M.rock(b, Vector3.ZERO, Vector3(5.0, 4.4, 4.8), Basis(Vector3(0.3, 1, 0.2).normalized(), 0.6), 931, 3, 0.55, 0.16, 0.7, 0.3, Color(0.46, 0.46, 0.49))
	M.rock(b, Vector3(1.2, 0.9, -0.6), Vector3(2.4, 2.0, 2.2), Basis(Vector3.UP, 0.8), 932, 2, 0.4, 0.15, 0.7, 0.3, Color(0.5, 0.5, 0.53))
	var mi := K.mesh_node(root, "Boulder", b.commit("boulder"))
	M.dress_mesh(mi, "golem", false)
	mi.visible = false


static func build_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "golem"
	var bones := M.bones(BONES)
	var g := M.gpos(bones)
	var bi := M.bidx(bones)
	var b := M.SB.new()
	b.skinned = true
	b.dirt = 0.0
	b.use("rock")
	b.paint(1.0, 0.9)
	b.up_m1 = 0.8
	var paint_fn := func(_f: float, p: Vector3, _o: Vector3) -> Color:
		var v := 0.86 + 0.28 * M.h3(Vector3(floorf(p.x * 0.5), floorf(p.y * 0.5), floorf(p.z * 0.5)))
		return Color(0.45 * v, 0.45 * v, 0.47 * v, 1.0)
	var moss_fn := func(_f: float, p: Vector3, _o: Vector3) -> Vector2:
		return Vector2(0.0, 0.55 * (1.0 - smoothstep(1.0, 8.0, p.y)))
	var none_fn := func(_f: float, _p: Vector3, _o: Vector3) -> Vector2:
		return Vector2(0.0, 0.0)
	# ---- the smooth rock core: torso
	var tpts := PackedVector3Array([Vector3(0, 10.4, 0), g["Hips"], g["Spine"], g["Chest"], g["Neck"], g["Head"]])
	var town := PackedInt32Array([bi["Hips"], bi["Hips"], bi["Spine"], bi["Chest"], bi["Neck"], bi["Head"]])
	b.col = Color(0.45, 0.45, 0.47)
	M.tube(b, PackedVector3Array([Vector3(0, 11.2, 0.1), Vector3(0, 14.0, 0.2), Vector3(0, 17.6, 0.3), Vector3(0, 20.4, 0.2), Vector3(0, 22.2, 0.0)]),
		PackedVector3Array([Vector3(4.6, 3.6, 3.6), Vector3(5.0, 4.0, 4.0), Vector3(6.4, 4.4, 5.0), Vector3(6.8, 4.2, 4.8), Vector3(4.6, 3.2, 3.6)]),
		Vector3.FORWARD, 24, 4, 2.6, [tpts, town], 2.2, 0.0, 2.0, paint_fn, none_fn)
	# ---- arms and legs
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var S: Vector3 = g["Shoulder" + side]
		var E: Vector3 = g["Elbow" + side]
		var W: Vector3 = g["Hand" + side]
		var sb: int = bi["Shoulder" + side]
		var eb: int = bi["Elbow" + side]
		var hb: int = bi["Hand" + side]
		b.use("rock")
		M.tube(b, PackedVector3Array([S + Vector3(0, 1.0, 0), S, S + Vector3(0, -3.6, -0.1), E, E + Vector3(0, -3.0, -0.1), W + Vector3(0, 0.4, 0), W + Vector3(0, -0.4, 0)]),
			PackedVector3Array([Vector3(2.7, 2.7, 2.7), Vector3(3.0, 3.0, 3.0), Vector3(2.8, 2.8, 2.8), Vector3(2.5, 2.5, 2.5), Vector3(2.7, 2.7, 2.7), Vector3(2.7, 2.7, 2.7), Vector3(2.4, 2.4, 2.4)]),
			Vector3.FORWARD, 22, 4, 2.4, [PackedVector3Array([S + Vector3(0, 1.0, 0), S, E, W]), PackedInt32Array([sb, sb, eb, hb])], 1.9, 0.0, 0.0, paint_fn, none_fn)
		# pauldron and upper arm
		_blk(b, sb, S + Vector3(sx * 0.4, 0.6, 0.0), Vector3(6.0, 5.0, 6.0), 40 + int(sx) * 3, 6, 0.9, 0.0, 1.05)
		_blk(b, sb, S + Vector3(sx * 0.8, 3.1, -0.3), Vector3(3.8, 2.4, 3.6), 45 + int(sx), 4, 0.95, 0.0, 1.1, Vector3(0, 0.4 * sx, 0.15 * sx))
		_blk(b, sb, S + Vector3(sx * 0.3, -3.3, 0.0), Vector3(4.8, 4.6, 4.6), 50 + int(sx), 5, 0.8, 0.0, 0.95)
		_blk(b, sb, S + Vector3(sx * 2.4, -1.4, 1.4), Vector3(2.2, 3.0, 2.4), 55 + int(sx), 3, 0.7, 0.2, 0.9)
		# elbow, forearm
		_blk(b, eb, E + Vector3(0, 0.3, 1.5), Vector3(4.2, 3.8, 3.8), 60 + int(sx), 4, 0.8, 0.0, 0.9)
		_blk(b, eb, E + Vector3(0, -3.5, -0.1), Vector3(4.8, 5.6, 4.8), 65 + int(sx), 5, 0.5, 0.15, 0.95)
		_blk(b, eb, E + Vector3(sx * 2.3, -2.0, -0.8), Vector3(1.9, 3.2, 2.2), 70 + int(sx), 3, 0.5, 0.0, 1.05)
		# the great fist
		_blk(b, hb, W + Vector3(0, -2.4, 0.0), Vector3(5.8, 5.0, 5.4), 75 + int(sx), 6, 0.6, 0.1, 1.0)
		for i in 3:
			_blk(b, hb, W + Vector3((float(i) - 1.0) * 1.9, -3.4, -2.5), Vector3(2.1, 2.1, 1.9), 80 + i + int(sx) * 5, 3, 0.4, 0.0, 1.05)
		var Hj: Vector3 = g["Leg" + side]
		var Kn: Vector3 = g["Knee" + side]
		var A: Vector3 = g["Foot" + side]
		var lb: int = bi["Leg" + side]
		var kb: int = bi["Knee" + side]
		var fb: int = bi["Foot" + side]
		b.use("rock")
		b.col = Color(0.44, 0.44, 0.46)
		M.tube(b, PackedVector3Array([Hj + Vector3(0, 1.0, 0), Hj, Hj + Vector3(0, -2.6, -0.1), Kn, Kn + Vector3(0, -2.4, 0.1), A + Vector3(0, 0.5, 0), A + Vector3(0, -0.2, 0)]),
			PackedVector3Array([Vector3(3.0, 3.0, 3.0), Vector3(3.2, 3.2, 3.2), Vector3(3.0, 3.0, 3.0), Vector3(2.5, 2.5, 2.5), Vector3(2.7, 2.7, 2.7), Vector3(2.4, 2.4, 2.4), Vector3(2.3, 2.3, 2.3)]),
			Vector3.FORWARD, 20, 3, 2.4, [PackedVector3Array([Hj + Vector3(0, 1.0, 0), Hj, Kn, A]), PackedInt32Array([lb, lb, kb, fb])], 1.5, 0.0, 0.0, paint_fn, moss_fn)
		_blk(b, lb, Hj + Vector3(sx * 0.4, -2.8, -0.2), Vector3(5.4, 5.6, 5.4), 90 + int(sx), 5, 0.6, 0.1, 0.92)
		_blk(b, lb, Hj + Vector3(sx * 0.2, 0.4, 0.3), Vector3(5.6, 3.4, 5.6), 94 + int(sx), 4, 0.9, 0.0, 0.95)
		_blk(b, kb, Kn + Vector3(0, 0.1, -2.1), Vector3(4.2, 4.0, 3.4), 100 + int(sx), 4, 0.8, 0.1, 0.9)
		_blk(b, kb, Kn + Vector3(0, -2.8, 0.3), Vector3(4.6, 5.4, 4.6), 105 + int(sx), 5, 0.4, 0.4, 0.88)
		_blk(b, kb, Kn + Vector3(sx * 2.1, -1.4, -0.6), Vector3(2.0, 3.2, 2.4), 108 + int(sx), 3, 0.5, 0.3, 0.9)
		_blk(b, fb, A + Vector3(0, -0.15, -1.4), Vector3(5.0, 2.0, 7.6), 110 + int(sx), 5, 0.5, 0.45, 0.85)
		for i in 3:
			_blk(b, fb, A + Vector3((float(i) - 1.0) * 1.6, -0.1, -5.0), Vector3(1.7, 1.6, 1.9), 115 + i + int(sx) * 4, 3, 0.4, 0.3, 0.9)
		_blk(b, fb, A + Vector3(0, 0.2, 2.0), Vector3(4.0, 1.8, 2.4), 120 + int(sx), 3, 0.4, 0.3, 0.88)
	# ---- pelvis, belly, back, chest, neck
	var hib: int = bi["Hips"]
	var spb: int = bi["Spine"]
	var chb: int = bi["Chest"]
	_blk(b, hib, Vector3(0, 11.6, 0.1), Vector3(10.4, 4.4, 7.2), 130, 6, 0.9, 0.0, 0.9)
	_blk(b, hib, Vector3(0, 10.2, -3.2), Vector3(5.2, 4.4, 1.8), 131, 4, 0.5, 0.0, 0.92)
	for sx: float in [-1.0, 1.0]:
		_blk(b, hib, Vector3(sx * 5.2, 11.8, 0.2), Vector3(4.0, 3.8, 5.2), 132 + int(sx), 4, 0.8, 0.0, 0.92)
		_blk(b, spb, Vector3(sx * 5.2, 14.4, -0.6), Vector3(3.0, 3.2, 5.0), 136 + int(sx), 4, 0.7, 0.1, 0.95)
		# trapezius, pectoral plates, lower chest plates
		_blk(b, chb, Vector3(sx * 4.2, 21.8, 0.6), Vector3(4.6, 2.8, 4.8), 140 + int(sx), 4, 0.95, 0.0, 1.05)
		_blk(b, chb, Vector3(sx * 5.2, 20.0, -3.0), Vector3(4.2, 3.8, 3.2), 144 + int(sx), 5, 0.7, 0.0, 1.0)
		_blk(b, chb, Vector3(sx * 4.4, 15.6, -3.8), Vector3(3.8, 3.4, 2.6), 148 + int(sx), 4, 0.6, 0.1, 0.95)
		_blk(b, chb, Vector3(sx * 4.2, 17.0, 5.2), Vector3(4.4, 4.2, 2.6), 152 + int(sx), 4, 0.8, 0.0, 0.95)
		_blk(b, hib, Vector3(sx * 3.0, 9.6, -3.4), Vector3(2.4, 2.4, 2.0), 125 + int(sx), 3, 0.4, 0.2, 0.88)
	_blk(b, spb, Vector3(0, 14.0, -4.0), Vector3(5.6, 3.0, 2.0), 160, 4, 0.5, 0.15, 0.95)
	_blk(b, spb, Vector3(0, 13.8, 4.4), Vector3(7.0, 3.6, 2.4), 161, 4, 0.7, 0.15, 0.9)
	_blk(b, chb, Vector3(0, 19.8, 5.1), Vector3(9.4, 7.6, 3.2), 163, 6, 0.9, 0.0, 0.92)
	_blk(b, chb, Vector3(0, 22.6, 4.2), Vector3(6.0, 2.8, 2.8), 164, 4, 1.0, 0.0, 1.05)
	_blk(b, bi["Neck"], Vector3(0, 22.4, -0.3), Vector3(5.0, 3.0, 4.6), 165, 4, 0.9, 0.0, 1.0)
	# the heart's socket: a ring of rocks around the crystal
	for i in 8:
		var ang := TAU * (float(i) + 0.5) / 8.0
		_blk(b, chb, HEART + Vector3(cos(ang) * 3.4, sin(ang) * 3.2, 0.5), Vector3(2.6, 2.6, 2.4), 170 + i, 3, 0.3, 0.0, 0.8, Vector3(0, 0, ang))
	# jagged spikes up the back
	b.rigid(chb)
	for i in 6:
		var y := 14.5 + float(i) * 1.7
		var x := sin(float(i) * 2.1) * 3.0
		M.cone(b, Vector3(x, y, 6.2), Vector3(x * 1.1, y + 2.2, 9.0 - float(i) * 0.15), 1.5 - 0.06 * float(i), 6)
	# ---- the head: big, brow-heavy, standing clear of the shoulders
	var H: Vector3 = g["Head"]
	var J: Vector3 = g["Jaw"]
	var hdb: int = bi["Head"]
	_blk(b, hdb, H + Vector3(0, 0.6, -0.6), Vector3(6.2, 4.6, 5.8), 180, 6, 0.9, 0.0, 1.05)
	_blk(b, hdb, H + Vector3(0, 1.8, -3.3), Vector3(6.6, 1.5, 2.8), 181, 5, 0.9, 0.0, 0.9)
	_blk(b, hdb, H + Vector3(0, -0.4, -3.5), Vector3(1.5, 2.0, 1.8), 182, 3, 0.4, 0.0, 1.0)
	for sx: float in [-1.0, 1.0]:
		_blk(b, hdb, H + Vector3(sx * 2.9, -0.5, -2.4), Vector3(2.0, 1.8, 2.4), 183 + int(sx), 3, 0.5, 0.0, 1.0)
		_blk(b, hdb, H + Vector3(sx * 3.2, 0.9, 0.2), Vector3(1.8, 2.4, 2.4), 187 + int(sx), 3, 0.5, 0.0, 1.0)
	b.rigid(hdb)
	for i in 5:
		var x := (float(i) - 2.0) * 1.1
		M.cone(b, H + Vector3(x, 2.6, -0.8 + float(i % 2) * 1.2), H + Vector3(x * 1.25, 4.6 - absf(x) * 0.4, 0.2 + float(i % 2) * 1.4), 0.75, 5)
	# mouth cavity roof (glows with heat when the jaw is open)
	b.raw(Color(0.1, 0.1, 0.12), 0.8, 0.0, 1.0)
	b.box(H + Vector3(0, -1.55, -2.3), Vector3(3.8, 0.2, 3.2))
	b.rigid(bi["Jaw"])
	b.box(J + Vector3(0, 0.3, -2.0), Vector3(3.8, 0.25, 3.2))
	b.paint(1.0, 0.9)
	_blk(b, bi["Jaw"], J + Vector3(0, -0.5, -1.6), Vector3(5.2, 1.8, 4.2), 190, 4, 0.2, 0.0, 0.98)
	b.rigid(bi["Jaw"])
	for sx: float in [-1.0, 1.0]:
		b.col = Color(0.62, 0.62, 0.64)
		M.cone(b, J + Vector3(sx * 1.6, 0.3, -3.3), J + Vector3(sx * 1.55, 1.6, -3.4), 0.4, 5)
	# ---- the glowing parts: the crystal heart and the eyes
	b.use("glow")
	b.m1 = 0.0
	b.rigid(chb)
	_crystal(b, HEART + Vector3(0, 0, 0.8), Vector3(0, 0.05, -1), 4.4, 1.6, CRYS_CORE)
	for i in 8:
		var ang := TAU * float(i) / 8.0 + 0.3
		var big := i % 2 == 0
		var dir := Vector3(cos(ang) * 0.55, sin(ang) * 0.55, -1.0)
		var base := HEART + Vector3(cos(ang) * 1.7, sin(ang) * 1.7, 0.8)
		_crystal(b, base, dir, 2.8 + 0.9 * M.h3(Vector3(i, 3.3, 1.7)) if big else 2.2, 0.75 if big else 0.6, CRYS if big else CRYS_DEEP)
	for i in 5:
		var ang := TAU * float(i) / 5.0 + 0.9
		_crystal(b, HEART + Vector3(cos(ang) * 2.6, sin(ang) * 2.5, 1.0), Vector3(cos(ang) * 0.95, sin(ang) * 0.95, -0.6), 1.9, 0.5, CRYS_TIP)
	b.rigid(hdb)
	b.raw(Color(0.4, 0.82, 1.0), 0.3)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.6, 0.75, -3.8), Vector3(1.0, 0.36, 0.34), Basis(Vector3.FORWARD, sx * 0.3), 12, 6)
	# ---- ice and little trees
	b.use("ice")
	b.raw(Color(0.72, 0.88, 1.0), 0.2)
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var S: Vector3 = g["Shoulder" + side]
		b.rigid(bi["Shoulder" + side])
		for i in 4:
			var z := (float(i) - 1.5) * 1.6
			M.cone(b, S + Vector3(sx * 3.2, -1.8, z), S + Vector3(sx * 3.3, -1.8 - 1.8 - 1.2 * M.h3(Vector3(i, sx, 3.0)), z), 0.32, 5)
		b.rigid(bi["Elbow" + side])
		var E: Vector3 = g["Elbow" + side]
		for i in 3:
			var z := (float(i) - 1.0) * 1.5
			M.cone(b, E + Vector3(sx * 2.6, -1.0, z), E + Vector3(sx * 2.7, -2.8 - 0.8 * float(i % 2), z), 0.28, 5)
	b.use("pine")
	b.m1 = 0.0
	b.rigid(bi["ShoulderL"])
	var SL: Vector3 = g["ShoulderL"]
	_pine(b, SL + Vector3(-1.2, 4.0, 0.6), 1.0)
	_pine(b, SL + Vector3(0.8, 3.2, 1.9), 0.75)
	_pine(b, SL + Vector3(-2.4, 2.9, -1.4), 0.6)
	b.rigid(chb)
	_pine(b, Vector3(3.2, 23.6, 4.4), 0.8)
	var sk := M.skin_mesh(root, "golem", b, bones)
	sk.name = "Skeleton"
	# ---- the game's nodes
	var C: Vector3 = g["Chest"]
	M.mark(root, "CamTarget", bi["Chest"], C, Vector3(0, 21.0, 0.0))
	M.mark(root, "Mouth", bi["Head"], H, H + Vector3(0, -1.0, -3.9))
	var WR: Vector3 = g["HandR"]
	M.mark(root, "HandR", bi["HandR"], WR, WR + Vector3(0, -4.0, 0.0))
	M.hit(root, "Head", bi["Head"], H, H + Vector3(0, 0.3, -0.8), H + Vector3(0, 0.3, -0.8), 3.3)
	M.hit(root, "Crystal", bi["Chest"], C, HEART + Vector3(0, 0, -0.9), HEART + Vector3(0, 0, -0.9), 2.7, true)
	M.hit(root, "Chest", bi["Chest"], C, Vector3(-3.0, 19.0, 0.6), Vector3(3.0, 19.0, 0.6), 5.0)
	M.hit(root, "Belly", bi["Spine"], g["Spine"], Vector3(0, 11.8, 0.1), Vector3(0, 15.2, 0.1), 4.8)
	for side: String in ["L", "R"]:
		var S: Vector3 = g["Shoulder" + side]
		var E: Vector3 = g["Elbow" + side]
		var W: Vector3 = g["Hand" + side]
		M.hit(root, "ArmU" + side, bi["Shoulder" + side], S, S + Vector3(0, 0.5, 0), E, 3.5)
		M.hit(root, "ArmL" + side, bi["Elbow" + side], E, E, W + Vector3(0, -2.8, 0), 3.3)
		M.hit(root, "Thigh" + side, bi["Leg" + side], g["Leg" + side], g["Leg" + side], g["Knee" + side], 3.4)
		M.hit(root, "Shin" + side, bi["Knee" + side], g["Knee" + side], g["Knee" + side], g["Foot" + side] + Vector3(0, 0, -1.0), 2.9)
	_boulder(root)
	return root


# ================================================================= animation
static func bind(a: Dictionary) -> void:
	a["open_acts"] = []
	a["limbs"] = [
		M.limb(a, "ShoulderL", "ElbowL", "HandL", "hl", "pl", "hal", Vector3(0, 0, 1), false),
		M.limb(a, "ShoulderR", "ElbowR", "HandR", "hr", "pr", "har", Vector3(0, 0, 1), false),
		M.limb(a, "LegL", "KneeL", "FootL", "fl", "kl", "ftl", Vector3(0, 0, -1), true),
		M.limb(a, "LegR", "KneeR", "FootR", "fr", "kr", "ftr", Vector3(0, 0, -1), true)]
	a["body"] = [["Root", "root", "rootr"], ["Hips", "hips", "hipsr"], ["Spine", "", "spine"], ["Chest", "", "chest"],
		["Neck", "", "neck"], ["Head", "", "head"]]


## Standing, arms hanging, feet apart.
static func _stand() -> Dictionary:
	return {"root": Vector3.ZERO, "rootr": Vector3.ZERO, "hips": Vector3(0, 11.4, 0), "hipsr": Vector3(-0.03, 0, 0),
		"spine": Vector3(-0.02, 0, 0), "chest": Vector3(0.0, 0, 0), "neck": Vector3(0.08, 0, 0), "head": Vector3(0.05, 0, 0), "jaw": 0.0,
		"hl": Vector3(-10.1, 6.4, -0.6), "hr": Vector3(10.1, 6.4, -0.6), "pl": Vector3(-0.3, 0, 1), "pr": Vector3(0.3, 0, 1),
		"fl": Vector3(-4.1, 0.9, -0.4), "fr": Vector3(4.1, 0.9, -0.4), "kl": Vector3(-0.15, 0, -1), "kr": Vector3(0.15, 0, -1),
		"hal": Vector3.ZERO, "har": Vector3.ZERO, "ftl": 0.0, "ftr": 0.0, "flare": 0.0}


## Idle and the slow, heavy walk: feet planted by M.gait, the body swaying over each stance foot.
static func _loco(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> Dictionary:
	var spd := absf(float(c["speed"]))
	a["mv"] = move_toward(a["mv"], clampf(maxf(spd, absf(float(c["turn"])) * 8.0) / 1.5, 0.0, 1.0), dt * 2.0)
	var mv: float = a["mv"]
	var rs := 1.0 + 0.15 * float(c["rage"])
	var f := clampf(spd / 8.0, 0.3, 1.0) * rs
	var S := spd / f
	var duty := 0.62
	var lp := M.walk(a, c, dt, f * (0.6 + 0.4 * mv), [0.0, 0.5], ev)
	var ph: float = a["ph"]
	var clock: float = c["clock"]
	var P := _stand()
	var breathe := sin(clock * 1.1)
	var sway := sin(TAU * (ph - 0.06))
	var bob := -0.35 * mv * (0.5 + 0.5 * cos(4.0 * PI * ph)) - 0.5 * mv
	P["hips"] = Vector3(-0.9 * sway * mv, 11.4 + bob + 0.06 * breathe, 0.0)
	P["hipsr"] = Vector3(-0.03 - 0.05 * mv, 0.08 * sin(TAU * ph) * mv + float(c["turn"]) * 0.12, 0.0)
	P["spine"] = Vector3(-0.02 - 0.03 * mv, -0.05 * sin(TAU * ph) * mv, 0.04 * sway * mv)
	P["chest"] = Vector3(0.01 + 0.015 * breathe, -0.06 * sin(TAU * ph) * mv, 0.04 * sway * mv)
	P["neck"] = Vector3(0.1 + 0.03 * sin(clock * 0.37), 0.1 * sin(clock * 0.2) * (1.0 - mv), 0.0)
	P["head"] = Vector3(0.06, 0.14 * sin(clock * 0.27 + 1.0) * (1.0 - mv), 0.0)
	P["jaw"] = 0.02 + 0.02 * breathe
	var neutral := [Vector3(-4.1, 0.9, -0.4), Vector3(4.1, 0.9, -0.4)]
	for i in 2:
		var key := "fl" if i == 0 else "fr"
		P[key] = M.gait(neutral[i], lp[i], duty, S, 2.3 * mv)
		var swp := clampf((lp[i] - duty) / (1.0 - duty), 0.0, 1.0)
		P["ftl" if i == 0 else "ftr"] = -0.35 * sin(PI * swp) * mv
	var sw := 1.8 * mv * cos(TAU * ph)
	P["hl"] = Vector3(-10.2, 6.4 + 0.2 * mv, -0.6 + sw)
	P["hr"] = Vector3(10.2, 6.4 + 0.2 * mv, -0.6 - sw)
	return P


static func _action(a: Dictionary, c: Dictionary, P0: Dictionary, ev: Array) -> Dictionary:
	var act: String = c["act"]
	var t: float = c["t"]
	var w: float = c["wind"]
	var L: float = c["len"]
	var S0 := _stand()
	a["holding"] = false
	match act:
		"slam":
			var rise := M.over(S0, {"hips": Vector3(0, 11.6, 0.6), "hipsr": Vector3(0.1, 0, 0), "spine": Vector3(0.08, 0, 0), "chest": Vector3(0.12, 0, 0),
				"hl": Vector3(-6.5, 31.0, 0.5), "hr": Vector3(6.5, 31.0, 0.5), "pl": Vector3(-0.9, 0.1, 0.6), "pr": Vector3(0.9, 0.1, 0.6),
				"neck": Vector3(0.12, 0, 0), "head": Vector3(0.15, 0, 0), "jaw": 0.2, "fl": Vector3(-4.6, 0.9, 0.2), "fr": Vector3(4.6, 0.9, 0.2)})
			var peak := M.over(rise, {"hl": Vector3(-5.5, 34.0, 3.0), "hr": Vector3(5.5, 34.0, 3.0), "hipsr": Vector3(0.2, 0, 0), "chest": Vector3(0.2, 0, 0),
				"jaw": 0.45, "flare": 0.4})
			var slam := M.over(peak, {"hips": Vector3(0, 9.7, -1.5), "hipsr": Vector3(-0.6, 0, 0), "spine": Vector3(-0.25, 0, 0), "chest": Vector3(-0.2, 0, 0),
				"neck": Vector3(0.45, 0, 0), "head": Vector3(0.1, 0, 0), "hl": Vector3(-5.5, 3.4, -12.5), "hr": Vector3(5.5, 3.4, -12.5),
				"pl": Vector3(-0.7, 0.4, 1), "pr": Vector3(0.7, 0.4, 1), "jaw": 0.5, "fl": Vector3(-5.0, 0.9, 0.8), "fr": Vector3(5.0, 0.9, 0.8), "flare": 0.2})
			return M.keys([[0.0, P0], [0.45 * w, rise], [0.78 * w, peak], [w, slam, 1], [w + 0.55, slam], [L, P0]], t)
		"throw":
			a["holding"] = t >= 0.3 * w and t < w
			var stoop := M.over(S0, {"hips": Vector3(0, 10.0, -1.5), "hipsr": Vector3(-0.55, 0.1, 0), "spine": Vector3(-0.2, 0, 0), "chest": Vector3(-0.15, 0, 0),
				"neck": Vector3(0.5, 0, 0), "head": Vector3(0.15, 0, 0), "hr": Vector3(6.4, 5.8, -11.0), "pr": Vector3(0.6, 0.2, 1),
				"hl": Vector3(-9.0, 8.0, -5.0), "pl": Vector3(-1, 0, 0.3), "fl": Vector3(-4.8, 0.9, 0.4), "fr": Vector3(4.8, 0.9, 0.4)})
			var rip := M.over(stoop, {"hr": Vector3(6.2, 8.0, -9.0), "hips": Vector3(0, 10.4, -1.0), "hipsr": Vector3(-0.4, 0.1, 0), "jaw": 0.2})
			var lift := M.over(S0, {"hips": Vector3(0, 11.4, 0.2), "hipsr": Vector3(0.05, -0.2, 0), "hr": Vector3(7.0, 27.0, -2.0), "pr": Vector3(0.7, 0, 0.6),
				"hl": Vector3(-6.0, 14.0, -9.0), "pl": Vector3(-1, 0, 0.3), "fl": Vector3(-4.6, 0.9, 0.2), "fr": Vector3(4.6, 0.9, 0.2)})
			var cock := M.over(S0, {"hips": Vector3(0, 11.6, 0.8), "hipsr": Vector3(0.22, -0.4, 0), "spine": Vector3(0.1, -0.15, 0), "chest": Vector3(0.1, -0.1, 0),
				"hr": Vector3(7.5, 29.0, 6.5), "pr": Vector3(0.7, -0.3, 1.0), "hl": Vector3(-7.0, 16.0, -10.0), "pl": Vector3(-1, 0, 0.2),
				"head": Vector3(0.15, 0.1, 0), "jaw": 0.3, "fl": Vector3(-4.8, 0.9, 0.5), "fr": Vector3(4.8, 0.9, -0.8)})
			var rel := M.over(cock, {"hips": Vector3(0, 11.0, -0.8), "hipsr": Vector3(-0.35, 0.3, 0), "spine": Vector3(-0.12, 0.1, 0), "chest": Vector3(-0.1, 0.1, 0),
				"hr": Vector3(4.5, 23.5, -13.0), "pr": Vector3(1, -0.3, 0.5), "hl": Vector3(-6.0, 9.0, -4.0), "jaw": 0.5, "fr": Vector3(4.8, 0.9, -1.6)})
			var follow := M.over(rel, {"hipsr": Vector3(-0.6, 0.35, 0), "hips": Vector3(0, 10.2, -1.6), "hr": Vector3(2.0, 6.0, -12.5), "hl": Vector3(-6.0, 5.0, -2.0)})
			return M.keys([[0.0, P0], [0.3 * w, stoop], [0.48 * w, rip], [0.72 * w, lift], [0.82 * w, cock], [w, rel, 1], [w + 0.4, follow, 2], [L, P0]], t)
		"quake":
			var pre := M.over(S0, {"hips": Vector3(0.6, 11.0, 0), "hipsr": Vector3(0.0, 0, 0), "spine": Vector3(0, 0, -0.03), "chest": Vector3(0, 0, -0.03),
				"hl": Vector3(-11.5, 9.0, -2.0), "hr": Vector3(11.5, 9.0, -2.0), "pl": Vector3(-1, 0, 0.5), "pr": Vector3(1, 0, 0.5),
				"fl": Vector3(-4.2, 2.5, -1.5), "jaw": 0.1})
			var high := M.over(S0, {"hips": Vector3(1.8, 11.2, 0), "hipsr": Vector3(0.04, 0, 0.0), "spine": Vector3(0, 0, -0.07), "chest": Vector3(0.02, 0, -0.06),
				"hl": Vector3(-14.5, 16.0, -3.0), "hr": Vector3(14.5, 16.0, -3.0), "pl": Vector3(-1, 0.2, 0.4), "pr": Vector3(1, 0.2, 0.4),
				"fl": Vector3(-4.4, 10.5, -5.5), "kl": Vector3(-0.1, 0.1, -1), "ftl": -0.5, "head": Vector3(0.12, 0, 0), "neck": Vector3(0.14, 0, 0), "jaw": 0.3, "flare": 0.5})
			var peak := M.over(high, {"fl": Vector3(-4.4, 11.6, -6.0), "hl": Vector3(-15.5, 18.0, -2.0), "hr": Vector3(15.5, 18.0, -2.0), "flare": 0.9, "jaw": 0.4})
			var stomp := M.over(S0, {"hips": Vector3(0.6, 10.0, -0.8), "hipsr": Vector3(-0.2, 0, 0), "spine": Vector3(-0.1, 0, 0), "chest": Vector3(-0.1, 0, 0),
				"fl": Vector3(-4.6, 0.9, -6.5), "ftl": 0.1, "hl": Vector3(-11.5, 7.0, -3.5), "hr": Vector3(11.5, 7.0, -3.5), "neck": Vector3(0.3, 0, 0), "jaw": 0.4, "flare": 0.3})
			return M.keys([[0.0, P0], [0.25 * w, pre], [0.62 * w, high], [0.92 * w, peak], [w, stomp, 1], [w + 0.6, stomp], [L, P0]], t)
		"roar":
			var gather := M.over(S0, {"hips": Vector3(0, 10.6, 0.0), "hipsr": Vector3(-0.15, 0, 0), "spine": Vector3(-0.08, 0, 0), "neck": Vector3(0.15, 0, 0),
				"head": Vector3(0.1, 0, 0), "hl": Vector3(-9.5, 5.5, -3.0), "hr": Vector3(9.5, 5.5, -3.0), "jaw": 0.1, "flare": 0.6})
			var roar := M.over(S0, {"hips": Vector3(0, 11.6, 0.8), "hipsr": Vector3(0.2, 0, 0), "spine": Vector3(0.12, 0, 0), "chest": Vector3(0.2, 0, 0),
				"neck": Vector3(0.45, 0, 0), "head": Vector3(0.4, 0, 0), "jaw": 0.75, "hl": Vector3(-16.0, 28.0, -4.0), "hr": Vector3(16.0, 28.0, -4.0),
				"pl": Vector3(-0.5, -0.5, 0.5), "pr": Vector3(0.5, -0.5, 0.5), "flare": 1.5})
			var P := M.keys([[0.0, P0], [0.6 * w, gather], [w - 0.1, gather], [w + 0.25, roar, 2], [L - 0.6, roar], [L, P0]], t)
			if t > w and t < L - 0.5:
				P["head"] = (P["head"] as Vector3) + Vector3(0, 0.1 * sin(t * 9.0), 0.04 * sin(t * 13.0))
				P["flare"] = float(P["flare"]) + 0.3 * sin(t * 11.0)
			return P
	return P0


static func _dead(c: Dictionary, P0: Dictionary) -> Dictionary:
	var buckle := M.over(P0, {"hips": Vector3(0, 9.6, 0.2), "hipsr": Vector3(-0.2, 0.05, 0.05), "hl": Vector3(-10.0, 5.0, -2.5), "hr": Vector3(10.0, 5.0, -2.5),
		"fl": Vector3(-4.6, 0.9, -1.0), "fr": Vector3(4.6, 0.9, -1.0), "neck": Vector3(0.2, 0, 0), "head": Vector3(0.3, 0, 0), "jaw": 0.2})
	var kneel := M.over(buckle, {"hips": Vector3(0, 7.4, -0.8), "hipsr": Vector3(-0.55, 0.1, 0.1), "spine": Vector3(-0.2, 0, 0), "chest": Vector3(-0.15, 0, 0),
		"hl": Vector3(-10.5, 3.0, -8.0), "hr": Vector3(9.5, 3.5, -9.0), "fl": Vector3(-4.6, 1.0, 2.5), "fr": Vector3(4.6, 1.0, 2.0), "head": Vector3(0.0, 0.3, 0.1), "jaw": 0.3})
	var down := M.over(kneel, {"hips": Vector3(0, 5.8, -3.0), "hipsr": Vector3(-1.45, 0.15, 0.1), "spine": Vector3(-0.06, 0, 0), "chest": Vector3(-0.04, 0, 0),
		"hl": Vector3(-13.0, 2.4, -22.0), "hr": Vector3(12.5, 2.4, -21.0), "pl": Vector3(-0.3, 1, 0.3), "pr": Vector3(0.3, 1, 0.3),
		"fl": Vector3(-4.8, 1.0, 9.5), "fr": Vector3(4.8, 1.0, 9.0), "neck": Vector3(0.1, 0, 0), "head": Vector3(0.0, 0.7, 0.1), "jaw": 0.15})
	var bounce := M.over(down, {"hips": Vector3(0, 6.2, -3.0)})
	return M.keys([[0.0, P0], [0.7, buckle], [1.6, kneel], [2.35, down, 1], [2.6, bounce, 2], [3.1, down]], float(c["dead_t"]))


static func pose(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> void:
	var P := _loco(a, c, dt, ev)
	a["holding"] = false
	if float(c["aw"]) > 0.0:
		P = M.mix(P, _action(a, c, P, ev), float(c["aw"]))
	M.look(P, c, "neck", "head", 0.8 * (1.0 - 0.8 * float(c["aw"])))
	M.flinch(P, c, "chest", "head")
	if c["dead"]:
		var dtt: float = c["dead_t"]
		P = _dead(c, P)
		# rumbling and crumbling, then it settles into the ground
		var shake := 0.3 * (1.0 - smoothstep(1.7, 2.3, dtt)) * smoothstep(0.1, 0.5, dtt)
		P["hips"] = (P["hips"] as Vector3) + Vector3(sin(dtt * 43.0), sin(dtt * 37.0 + 1.0), sin(dtt * 29.0)) * shake
		P["root"] = Vector3(0, -1.6 * smoothstep(2.6, 3.8, dtt), 0)
		if dtt >= 2.35 and not a["fell"]:
			a["fell"] = true
			ev.append("step")
		P["flare"] = 0.0
	else:
		a["fell"] = false
	a["flare"] = float(P.get("flare", 0.0))
	a["heat"] = clampf(float(P["jaw"]) * 1.6, 0.0, 1.0) if c["act"] == "roar" and not c["dead"] else 0.0
	M.body(a, P, a["body"])
	M.jaw(a, "Jaw", float(P["jaw"]))
	M.limbs(a, P)
