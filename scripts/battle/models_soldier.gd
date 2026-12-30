extends RefCounted
## Soldiers on foot: Heavy Trooper, Rifleman, Scout Sniper, Engineer (models.gd caches one tree per class).
## Origin at the feet, facing -Z, about 1.8 m tall. One skinned mesh ("Skeleton/Mesh", 2-3 draw calls) on a
## Skeleton3D "Skeleton" whose bones are the joints:
##   Body > Hips > LegL/LegR > KneeL/KneeR > FootL/FootR
##                 Spine > Neck (head), Aim (pitches with aim_pitch) > Recoil > ArmL/ArmR > ElbowL/ElbowR
## Weapons: each of the class's two weapons is in the mesh twice, on bone "W_<id>" (in the hands, under Recoil)
## and "S_<id>" (slung on the back or hip); the one named in st.weapon is shown in the hands, the other slung
## (hidden copies are scaled to nothing). Marker3D "Muzzle1" (primary) and "Muzzle2" (secondary) are root
## children that animate_soldier keeps at the barrel tips. "CamTarget" sits at the right shoulder.

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB

const BOOT := Color(0.12, 0.1, 0.08)
const GLOVE := Color(0.1, 0.1, 0.09)
const POLY := Color(0.055, 0.055, 0.055)
const METAL := Color(0.09, 0.09, 0.09)
const SKIN := {"assault": Color(0.74, 0.57, 0.45), "heavy": Color(0.7, 0.53, 0.42), "scout": Color(0.5, 0.36, 0.27), "engineer": Color(0.62, 0.45, 0.33)}
const L_UPPER := 0.3
const L_FORE := 0.285
const SHOULDER_X := 0.2
## Bladed stance: the left shoulder a little forward, the right one back (shoulder joint offsets).
const SHOULDER_Z := {"L": -0.06, "R": 0.02}
const HIDDEN := Vector3(0.0001, 0.0001, 0.0001)

## Where a held weapon sits in Aim space, and where the hands go (offsets from the weapon origin).
const HOLD := {
	"rifle": {"pos": Vector3(0.1, -0.06, -0.3), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.01, -0.02, -0.21)},
	"carbine": {"pos": Vector3(0.1, -0.06, -0.3), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.01, -0.04, -0.2)},
	"lmg": {"pos": Vector3(0.11, -0.09, -0.28), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.01, -0.03, -0.24)},
	"sniper": {"pos": Vector3(0.1, -0.05, -0.29), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.01, -0.03, -0.24)},
	"smg": {"pos": Vector3(0.1, -0.07, -0.3), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.01, -0.04, -0.17)},
	"at_rocket": {"pos": Vector3(0.17, 0.1, -0.12), "r": Vector3(0, -0.11, 0.0), "l": Vector3(-0.02, -0.1, -0.3)},
	"repair": {"pos": Vector3(0.1, -0.2, -0.35), "r": Vector3(0, -0.06, 0.03), "l": Vector3(-0.02, 0.0, -0.13)},
	"gl40": {"pos": Vector3(0.1, -0.06, -0.3), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.01, -0.06, -0.21)},
	"laser": {"pos": Vector3(0.08, -0.05, -0.3), "r": Vector3(0, -0.05, 0.01), "l": Vector3(-0.02, -0.02, -0.16)},
	"slingshot": {"pos": Vector3(0.08, -0.02, -0.38), "r": Vector3(0, -0.06, 0.02), "l": Vector3(0.0, -0.05, -0.04)},
}
## Hand to hand (the Goat War finale, 2.3.0): no gun in the hands. "hands" = nothing at all, arms down (cutscenes).
const MELEE := ["knife", "headbutt_h", "hands"]
const JOINTS := ["Body", "Hips", "LegL", "KneeL", "FootL", "LegR", "KneeR", "FootR", "Spine", "Neck", "Aim", "Recoil",
	"ArmL", "ElbowL", "ArmR", "ElbowR"]


static func _t(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(x, y, z))


## The skeleton: [[name, parent, rest], ...] (joints first, then the weapon bones).
static func bones_for(d: Dictionary) -> Array:
	var bones := [["Body", -1, Transform3D.IDENTITY], ["Hips", 0, _t(0, 0.95, 0)],
		["LegL", 1, _t(-0.1, -0.03, 0)], ["KneeL", 2, _t(0, -0.43, 0)], ["FootL", 3, _t(0, -0.41, 0)],
		["LegR", 1, _t(0.1, -0.03, 0)], ["KneeR", 5, _t(0, -0.43, 0)], ["FootR", 6, _t(0, -0.41, 0)],
		["Spine", 1, _t(0, 0.08, 0)], ["Neck", 8, _t(0, 0.5, 0)], ["Aim", 8, _t(0, 0.4, 0)], ["Recoil", 10, Transform3D.IDENTITY],
		["ArmL", 11, _t(-SHOULDER_X, 0, SHOULDER_Z["L"])], ["ElbowL", 12, _t(0, -L_UPPER, 0)],
		["ArmR", 11, _t(SHOULDER_X, 0, SHOULDER_Z["R"])], ["ElbowR", 14, _t(0, -L_UPPER, 0)]]
	if not d.get("goat", false):
		# the combat knife, in the right hand (scaled to nothing until it's drawn)
		bones.append(["Knife", 15, Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, -L_FORE - 0.02, -0.01))])
	var weapons: Array = d["weapons"]
	for wi in weapons.size():
		var w: String = weapons[wi]
		if w == "gl40":
			continue
		bones.append(["W_" + w, 11, Transform3D(Basis.IDENTITY, HOLD.get(w, HOLD["rifle"])["pos"])])
		var sl := slung(w, wi)
		bones.append(["S_" + w, 8 if sl[2] else 1, Transform3D(sl[1], sl[0])])
	return bones


static func build(id: String, d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = id
	var bones := bones_for(d)
	var g := K.bone_globals(bones)
	var bi := {}
	for i in bones.size():
		bi[bones[i][0]] = i
	var goat := id.begins_with("goat")
	var b := MB.new()
	b.skinned = true
	b.dirt_top = 0.7
	_at(b, g, bi["Hips"])
	if goat:
		goat_pelvis(b, id)
	else:
		pelvis(b, id)
	b.pop()
	for side: float in [-1.0, 1.0]:
		var lr := "L" if side < 0.0 else "R"
		_at(b, g, bi["Leg" + lr])
		if goat:
			goat_thigh(b, id, side)
		else:
			thigh(b, id, side)
		b.pop()
		_at(b, g, bi["Knee" + lr])
		if goat:
			goat_shin(b, id)
		else:
			shin(b, id)
		b.pop()
		_at(b, g, bi["Foot" + lr])
		if goat:
			goat_hoof(b, id)
		else:
			boot(b, id)
		b.pop()
		_at(b, g, bi["Arm" + lr])
		if goat:
			goat_upper_arm(b, id, side)
		else:
			upper_arm(b, id, side)
		b.pop()
		_at(b, g, bi["Elbow" + lr])
		if goat:
			goat_forearm(b, id)
		else:
			forearm(b, id)
		b.pop()
	_at(b, g, bi["Spine"])
	if goat:
		goat_torso(b, id)
	else:
		torso(b, id)
	b.pop()
	_at(b, g, bi["Neck"])
	if goat:
		goat_head(b, id)
	else:
		head(b, id)
	b.pop()
	if bi.has("Knife"):
		_at(b, g, bi["Knife"])
		knife(b)
		b.pop()
	var weapons: Array = d["weapons"]
	var muzzles := []
	for wi in weapons.size():
		var w: String = weapons[wi]
		if w == "gl40":
			continue
		_at(b, g, bi["W_" + w])
		var mz: Array = weapon(b, w)
		b.pop()
		_at(b, g, bi["S_" + w])
		weapon(b, w)
		b.pop()
		muzzles.append(["Muzzle%d" % (wi + 1), bi["W_" + w], mz[0]])
		if mz[1] != Vector3.ZERO:
			muzzles.append(["Muzzle2", bi["W_" + w], mz[1]])
	K.skinned_mesh(root, "Skeleton", b.commit(id), bones)
	for mz: Array in muzzles:
		var mk := K.marker(root, mz[0], g[mz[1]] * (mz[2] as Vector3))
		mk.set_meta("bone", mz[1])
		mk.set_meta("local", mz[2])
	K.marker(root, "CamTarget", Vector3(0.35, 1.6, 0))
	root.set_meta("tris", b.tris)
	return root


static func _at(b, g: Array[Transform3D], i: int) -> void:
	b.bone = i
	b.push(g[i])


## Where a weapon rides when it isn't in the hands: [position, basis, on the spine (else the hips)].
static func slung(w: String, slot: int) -> Array:
	match w:
		"smg":
			return [Vector3(0.21, 0.02, 0.06), Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, PI * 0.5), false]
		"repair", "laser":
			return [Vector3(-0.21, 0.0, 0.04), Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, -PI * 0.5), false]
		"slingshot":
			return [Vector3(-0.2, 0.0, 0.05), Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, -PI * 0.5), false]
		"at_rocket":
			return [Vector3(0.02, 0.28, 0.23), Basis(Vector3.BACK, -0.55) * Basis(Vector3.RIGHT, PI * 0.5), true]
	var tilt := 0.6 if slot == 0 else -0.6
	return [Vector3(0.0, 0.24, 0.19), Basis(Vector3.BACK, tilt) * Basis(Vector3.RIGHT, PI * 0.5) * Basis(Vector3.FORWARD, PI * 0.5), true]


# ================================================================= shape helpers
## A horizontal (XZ) ring at height y.
static func hring(y: float, a: float, b: float, n := 2.4, pts := 10, cx := 0.0, cz := 0.0) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for i in pts:
		var t := TAU * i / pts
		var c := cos(t)
		var s := sin(t)
		ring.append(Vector3(cx + a * signf(c) * pow(absf(c), 2.0 / n), y, cz + b * signf(s) * pow(absf(s), 2.0 / n)))
	return ring


## A limb or body part: rings [[y, a, b, cz], ...] from the top down, smooth.
static func limb(b, spec: Array, pts := 10, n := 2.3) -> void:
	var rings := []
	for e: Array in spec:
		rings.append(hring(e[0], e[1], e[2], n, pts, 0.0, e[3] if e.size() > 3 else 0.0))
	b.loft(rings, true, true, true)


static func band_ring(b, y0: float, y1: float, a: float, bb: float, n := 2.4, pts := 10, cz := 0.0) -> void:
	b.loft([hring(y0, a, bb, n, pts, 0.0, cz), hring(y1, a, bb, n, pts, 0.0, cz)], false, false, true)


## A hanging strip of cloth (both sides drawn), from p down along dir.
static func strip(b, p: Vector3, dir: Vector3, w: float, side: Vector3) -> void:
	var q := p + dir
	var a := p - side * w * 0.5
	var c := p + side * w * 0.5
	var d := q + side * w * 0.35
	var e := q - side * w * 0.35
	var n := side.cross(dir).normalized()
	b.quad(a, c, d, e, n)
	b.quad(a, c, d, e, -n)


# ================================================================= body parts
static func pelvis(b, id: String) -> void:
	b.dirt = 0.3
	b.paint(0.95, 0.85)
	var k := 1.12 if id == "heavy" else 1.0
	limb(b, [[0.11, 0.155 * k, 0.1 * k], [0.02, 0.17 * k, 0.11 * k], [-0.07, 0.16 * k, 0.105 * k], [-0.12, 0.08, 0.07]])
	b.raw(GLOVE, 0.7)
	band_ring(b, 0.06, 0.1, 0.165 * k + 0.006, 0.108 * k + 0.006)
	var kit := Color(0.24, 0.24, 0.2)
	b.raw(kit, 0.85)
	for x: float in [-0.13, 0.13]:
		b.bbox(Vector3(x * k, 0.03, 0.05), Vector3(0.05, 0.1, 0.08), 0.015)
	b.bbox(Vector3(0, 0.04, 0.115 * k), Vector3(0.14, 0.09, 0.05), 0.015)
	if id == "engineer":
		b.raw(Color(0.33, 0.3, 0.22), 0.85)
		for x: float in [-0.16, 0.16]:
			b.bbox(Vector3(x, 0.0, -0.04), Vector3(0.06, 0.13, 0.1), 0.02)
		b.steel(0.4)
		b.box(Vector3(0.17, 0.1, -0.06), Vector3(0.012, 0.12, 0.025))
		b.box(Vector3(-0.17, 0.1, -0.03), Vector3(0.012, 0.1, 0.02))
	if id == "heavy":
		b.paint(0.9, 0.55)
		b.bbox(Vector3(0, -0.06, -0.12), Vector3(0.2, 0.18, 0.04), 0.015)
		for x: float in [-0.17, 0.17]:
			b.bbox(Vector3(x, -0.02, 0.0), Vector3(0.04, 0.16, 0.2), 0.015)
	return


static func thigh(b, id: String, side: float) -> void:
	b.dirt = 0.5
	b.paint(1.0, 0.85)
	var k := 1.12 if id == "heavy" else 1.0
	limb(b, [[0.06, 0.088 * k, 0.092 * k, 0.0], [-0.06, 0.094 * k, 0.1 * k, -0.005], [-0.25, 0.082 * k, 0.088 * k, -0.01], [-0.4, 0.064 * k, 0.066 * k, 0.0], [-0.46, 0.055, 0.058, 0.005]])
	b.paint(0.9, 0.85)
	b.bbox(Vector3(side * 0.08 * k, -0.2, -0.01), Vector3(0.03, 0.14, 0.11), 0.012)
	if id == "heavy":
		b.paint(0.92, 0.5)
		b.push_at(Vector3(side * 0.03, -0.17, -0.075), Basis(Vector3.UP, -side * 0.35))
		b.bbox(Vector3.ZERO, Vector3(0.15, 0.27, 0.045), 0.015)
		b.pop()
		b.bbox(Vector3(side * 0.095, -0.15, 0.0), Vector3(0.04, 0.24, 0.13), 0.012)
	return


static func shin(b, id: String) -> void:
	b.dirt = 0.8
	b.paint(1.0, 0.85)
	var k := 1.1 if id == "heavy" else 1.0
	limb(b, [[0.04, 0.058 * k, 0.062 * k, 0.0], [-0.1, 0.06 * k, 0.068 * k, 0.012], [-0.3, 0.048 * k, 0.05 * k, 0.0], [-0.39, 0.046, 0.049, 0.0]])
	if id != "scout":
		b.raw(Color(0.18, 0.18, 0.16), 0.7)
		b.bbox(Vector3(0, -0.01, -0.065), Vector3(0.1, 0.11, 0.05), 0.02)
	if id == "heavy":
		b.paint(0.92, 0.5)
		b.bbox(Vector3(0, -0.2, -0.06), Vector3(0.11, 0.3, 0.05), 0.015)
		b.bbox(Vector3(0, 0.0, -0.09), Vector3(0.13, 0.12, 0.05), 0.025)
	return


static func boot(b, id: String) -> void:
	b.dirt = 1.0
	b.raw(BOOT if id != "scout" else Color(0.32, 0.25, 0.17), 0.75)
	limb(b, [[0.15, 0.052, 0.056], [0.0, 0.058, 0.062], [-0.03, 0.06, 0.068]])
	var rings := [sring_x(0.07, -0.035, 0.05, 0.05), sring_x(-0.06, -0.04, 0.056, 0.045), sring_x(-0.17, -0.05, 0.05, 0.03), sring_x(-0.215, -0.06, 0.04, 0.015)]
	b.loft(rings, true, true, true)
	b.raw(Color(0.05, 0.045, 0.04), 0.9)
	b.bbox(Vector3(0, -0.07, -0.07), Vector3(0.115, 0.025, 0.3), 0.008)
	return


## A ring in the XY plane at z (for boots).
static func sring_x(z: float, cy: float, a: float, bb: float) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for i in 10:
		var t := TAU * i / 10.0
		var c := cos(t)
		var s := sin(t)
		ring.append(Vector3(a * signf(c) * pow(absf(c), 0.8), cy + bb * signf(s) * pow(absf(s), 0.8), z))
	return ring


static func torso(b, id: String) -> void:
	b.dirt = 0.15
	var heavy := id == "heavy"
	var k := 1.1 if heavy else 1.0
	b.paint(1.0, 0.85)
	limb(b, [[0.0, 0.155 * k, 0.1 * k], [0.15, 0.165 * k, 0.105 * k, -0.005], [0.3, 0.185 * k, 0.115 * k, -0.01], [0.4, 0.2 * k, 0.11 * k], [0.46, 0.17 * k, 0.09 * k], [0.5, 0.07, 0.06]], 12, 2.6)
	for sx: float in [-1.0, 1.0]:
		b.sphere(Vector3(sx * 0.185 * k, 0.4, 0.0), 0.066 * k, 10, 5, Vector3(1.0, 0.9, 1.0))
	b.paint(0.9, 0.85)
	b.loft([hring(0.45, 0.1, 0.085, 2.4, 10), hring(0.53, 0.072, 0.066, 2.4, 10), hring(0.545, 0.068, 0.062, 2.4, 10)], false, false, true)
	match id:
		"assault", "engineer":
			b.base(0.82, 0.8)
			band_ring(b, 0.08, 0.26, 0.172, 0.118, 2.8, 12)
			b.bbox(Vector3(0, 0.27, -0.125), Vector3(0.3, 0.32, 0.05), 0.02)
			b.bbox(Vector3(0, 0.27, 0.125), Vector3(0.3, 0.32, 0.05), 0.02)
			for sx: float in [-1.0, 1.0]:
				b.box(Vector3(sx * 0.11, 0.45, 0.0), Vector3(0.06, 0.02, 0.24))
			b.base(0.72, 0.8)
			for x: float in [-0.085, 0.0, 0.085]:
				b.bbox(Vector3(x, 0.17, -0.165), Vector3(0.075, 0.13, 0.05), 0.012)
			b.raw(GLOVE, 0.7)
			b.box(Vector3(0, 0.36, -0.152), Vector3(0.22, 0.02, 0.01))
			if id == "assault":
				b.base(0.75, 0.8)
				b.bbox(Vector3(0, 0.25, 0.18), Vector3(0.22, 0.3, 0.07), 0.03)
				b.raw(Color(0.12, 0.12, 0.12), 0.6)
				b.bbox(Vector3(0.12, 0.3, 0.16), Vector3(0.07, 0.14, 0.05), 0.01)
				b.cyl(Vector3(0.13, 0.36, 0.16), Vector3(0.15, 0.75, 0.2), 0.005, 4)
			else:
				# engineer's pack: tools, a gas bottle for the torch and a coiled hose
				b.raw(Color(0.3, 0.29, 0.22), 0.85)
				b.bbox(Vector3(0, 0.24, 0.23), Vector3(0.32, 0.42, 0.2), 0.04)
				b.bbox(Vector3(0, 0.1, 0.34), Vector3(0.26, 0.16, 0.06), 0.02)
				b.raw(Color(0.55, 0.45, 0.12), 0.45, 0.4)
				b.cyl(Vector3(0.2, 0.02, 0.26), Vector3(0.2, 0.44, 0.26), 0.055, 10)
				b.steel(0.45)
				b.cyl(Vector3(0.2, 0.44, 0.26), Vector3(0.2, 0.5, 0.26), 0.02, 6)
				b.box(Vector3(-0.19, 0.24, 0.27), Vector3(0.02, 0.34, 0.035))
				b.box(Vector3(-0.19, 0.4, 0.27), Vector3(0.05, 0.04, 0.05))
				b.raw(Color(0.08, 0.08, 0.08), 0.8)
				b.push_at(Vector3(0, 0.47, 0.25), Basis(Vector3.RIGHT, 0.3))
				b.lathe(PackedVector2Array([Vector2(0.1, -0.015), Vector2(0.115, 0.0), Vector2(0.1, 0.015), Vector2(0.085, 0.0)]), 12)
				b.pop()
		"heavy":
			# full armour: big chest and back plates, belly plates, side plates, collar
			b.paint(0.95, 0.5)
			b.push_at(Vector3(0, 0.28, -0.15), Basis(Vector3.RIGHT, -0.08))
			b.loft([to3(MB.rect2(0, 0, 0.42, 0.32), 0.04), to3(MB.inset(MB.rect2(0, 0, 0.42, 0.32), 0.045), -0.05)])
			b.pop()
			b.bbox(Vector3(0, 0.3, 0.14), Vector3(0.42, 0.36, 0.08), 0.03)
			for i in 3:
				b.bbox(Vector3(0, 0.03 + i * 0.065, -0.12 + i * 0.003), Vector3(0.3 - i * 0.02, 0.06, 0.05), 0.015)
			for sx: float in [-1.0, 1.0]:
				b.bbox(Vector3(sx * 0.19, 0.2, 0.0), Vector3(0.05, 0.24, 0.22), 0.02)
			b.paint(0.85, 0.5)
			b.lathe_on(Vector3(0, 0.44, 0), Vector3.UP, PackedVector2Array([Vector2(0.15, 0.0), Vector2(0.155, 0.03), Vector2(0.12, 0.12), Vector2(0.1, 0.12)]), 12)
			b.raw(Color(0.12, 0.12, 0.11), 0.6)
			b.bbox(Vector3(0, 0.24, 0.2), Vector3(0.24, 0.26, 0.06), 0.02)
		"scout":
			# light chest rig, scarf, ghillie strips over the shoulders and back
			b.base(0.8, 0.85)
			b.bbox(Vector3(0, 0.2, -0.125), Vector3(0.28, 0.16, 0.04), 0.015)
			for x: float in [-0.1, -0.035, 0.035, 0.1]:
				b.bbox(Vector3(x, 0.2, -0.15), Vector3(0.055, 0.1, 0.035), 0.01)
			for sx: float in [-1.0, 1.0]:
				b.box(Vector3(sx * 0.1, 0.38, -0.05), Vector3(0.04, 0.2, 0.15))
			b.raw(Color(0.62, 0.55, 0.42), 0.95)
			band_ring(b, 0.44, 0.52, 0.1, 0.085, 2.4, 10)
			b.loft([hring(0.43, 0.13, 0.11, 2.4, 10), hring(0.47, 0.1, 0.09, 2.4, 10)], false, false, true)
			var rng := RandomNumberGenerator.new()
			rng.seed = 77
			for i in 36:
				var a := rng.randf_range(-PI * 0.95, PI * 0.95)
				var y := rng.randf_range(0.3, 0.47)
				var p := Vector3(sin(a) * 0.19, y, cos(a) * 0.12)
				if p.z < -0.02 and absf(p.x) < 0.14:
					p.z = 0.11
				b.paint([0.7, 0.85, 1.0][i % 3], 0.95)
				var dir := Vector3(rng.randf_range(-0.04, 0.04), -rng.randf_range(0.14, 0.3), rng.randf_range(-0.02, 0.05) + p.z * 0.25)
				strip(b, p * 1.08, dir, rng.randf_range(0.025, 0.045), Vector3(cos(a), 0, -sin(a)))
	return


static func to3(p: PackedVector2Array, z: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for q in p:
		out.append(Vector3(q.x, q.y, z))
	return out


static func head(b, id: String) -> void:
	b.dirt = 0.0
	var skin: Color = SKIN.get(id, SKIN["assault"])
	b.raw(skin, 0.6)
	b.cyl(Vector3(0, -0.03, 0.0), Vector3(0, 0.1, -0.005), 0.05, 10)
	b.sphere(Vector3(0, 0.155, -0.005), 0.1, 12, 7, Vector3(0.82, 1.12, 1.0))
	b.sphere(Vector3(0, 0.095, -0.03), 0.06, 10, 5, Vector3(0.95, 0.75, 1.1))
	b.raw(skin.darkened(0.08), 0.6)
	b.push_at(Vector3(0, 0.145, -0.1), Basis(Vector3.RIGHT, 0.25))
	b.bbox(Vector3.ZERO, Vector3(0.024, 0.05, 0.03), 0.008)
	b.pop()
	b.bbox(Vector3(0, 0.192, -0.093), Vector3(0.1, 0.016, 0.022), 0.006)
	for sx: float in [-1.0, 1.0]:
		b.bbox(Vector3(sx * 0.082, 0.155, 0.0), Vector3(0.018, 0.05, 0.035), 0.006)
	b.raw(Color(0.07, 0.05, 0.04), 0.5)
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(sx * 0.034, 0.174, -0.094), Vector3(0.026, 0.012, 0.01))
	b.raw(skin.darkened(0.3), 0.6)
	b.box(Vector3(0, 0.105, -0.093), Vector3(0.04, 0.007, 0.01))
	match id:
		"heavy":
			b.paint(0.9, 0.45)
			b.lathe_on(Vector3(0, 0.0, 0.0), Vector3.UP, PackedVector2Array([Vector2(0.12, 0.02), Vector2(0.138, 0.06), Vector2(0.142, 0.17),
				Vector2(0.13, 0.24), Vector2(0.1, 0.29), Vector2(0.05, 0.312), Vector2(0, 0.316)]), 14)
			b.bbox(Vector3(0, 0.06, -0.105), Vector3(0.16, 0.08, 0.08), 0.03)
			b.team()
			b.lathe_on(Vector3.ZERO, Vector3.UP, PackedVector2Array([Vector2(0.144, 0.19), Vector2(0.14, 0.22)]), 14)
			b.use("visor")
			b.raw(Color(1, 1, 1))
			b.push_at(Vector3(0, 0.155, -0.128), Basis(Vector3.RIGHT, 0.1))
			b.bbox(Vector3.ZERO, Vector3(0.19, 0.1, 0.035), 0.015)
			b.pop()
			b.use("paint")
		"scout":
			b.paint(0.95, 0.9)
			b.lathe_on(Vector3(0, 0, 0.005), Vector3.UP, PackedVector2Array([Vector2(0.1, 0.195), Vector2(0.205, 0.178), Vector2(0.205, 0.188),
				Vector2(0.113, 0.212), Vector2(0.108, 0.278), Vector2(0.08, 0.302), Vector2(0, 0.306)]), 14)
			b.team()
			b.lathe_on(Vector3(0, 0, 0.005), Vector3.UP, PackedVector2Array([Vector2(0.112, 0.218), Vector2(0.111, 0.243)]), 14)
			var rng := RandomNumberGenerator.new()
			rng.seed = 5
			for i in 10:
				var a := TAU * i / 10.0 + rng.randf_range(-0.2, 0.2)
				b.paint([0.7, 0.85, 1.0][i % 3], 0.95)
				var p := Vector3(cos(a) * 0.18, 0.185, sin(a) * 0.18)
				strip(b, p, Vector3(cos(a) * 0.03, -rng.randf_range(0.06, 0.12), sin(a) * 0.03), 0.035, Vector3(-sin(a), 0, cos(a)))
			b.raw(Color(0.62, 0.55, 0.42), 0.95)
			b.bbox(Vector3(0, 0.075, -0.045), Vector3(0.135, 0.075, 0.115), 0.035)
		_:
			b.paint(0.92, 0.75)
			b.lathe_on(Vector3(0, 0.0, 0.0), Vector3.UP, PackedVector2Array([Vector2(0.112, 0.188), Vector2(0.124, 0.192), Vector2(0.128, 0.225),
				Vector2(0.116, 0.265), Vector2(0.086, 0.29), Vector2(0.045, 0.303), Vector2(0, 0.306)]), 14)
			b.team()
			b.lathe_on(Vector3(0, 0.0, 0.0), Vector3.UP, PackedVector2Array([Vector2(0.13, 0.2), Vector2(0.129, 0.226)]), 14)
			b.raw(Color(0.1, 0.1, 0.1), 0.6, 0.3)
			b.bbox(Vector3(0, 0.235, -0.128), Vector3(0.05, 0.055, 0.03), 0.01)
			for sx: float in [-1.0, 1.0]:
				b.box(Vector3(sx * 0.127, 0.215, 0.0), Vector3(0.012, 0.025, 0.11))
				b.box(Vector3(sx * 0.085, 0.13, -0.035), Vector3(0.008, 0.11, 0.01))
			if id == "engineer":
				b.raw(Color(0.12, 0.12, 0.12), 0.7)
				band_ring(b, 0.232, 0.252, 0.131, 0.133, 2.0, 14)
				b.raw(Color(0.2, 0.2, 0.2), 0.5)
				for sx: float in [-1.0, 1.0]:
					b.cyl(Vector3(sx * 0.042, 0.248, -0.118), Vector3(sx * 0.042, 0.252, -0.152), 0.033, 10)
				b.use("glass")
				for sx: float in [-1.0, 1.0]:
					b.cyl(Vector3(sx * 0.042, 0.252, -0.152), Vector3(sx * 0.042, 0.253, -0.156), 0.027, 10)
				b.use("paint")
			else:
				b.use("glass")
				b.bbox(Vector3(0, 0.172, -0.1), Vector3(0.135, 0.032, 0.018), 0.008)
				b.use("paint")
	return


static func upper_arm(b, id: String, side: float) -> void:
	b.dirt = 0.0
	var k := 1.12 if id == "heavy" else 1.0
	b.paint(1.0, 0.85)
	limb(b, [[0.04, 0.064 * k, 0.06 * k], [-0.05, 0.062 * k, 0.06 * k], [-0.2, 0.052 * k, 0.05 * k], [-0.3, 0.046, 0.046]])
	if side < 0.0:
		b.team()
		band_ring(b, -0.08, -0.14, 0.066 * k, 0.064 * k)
	else:
		b.team()
		b.bbox(Vector3(0.062 * k, -0.07, 0.0), Vector3(0.012, 0.07, 0.065), 0.004)
	if id == "heavy":
		b.paint(0.92, 0.5)
		b.push_at(Vector3(side * 0.02, 0.02, 0), Basis(Vector3.BACK, side * 0.3))
		b.sphere(Vector3.ZERO, 0.1, 12, 4, Vector3(1.05, 0.75, 1.1))
		b.pop()
		if side > 0.0:
			b.team()
			b.push_at(Vector3(0.05, 0.035, 0), Basis(Vector3.BACK, 0.75))
			b.box(Vector3.ZERO, Vector3(0.012, 0.06, 0.12))
			b.pop()
		b.paint(0.92, 0.5)
		b.bbox(Vector3(side * 0.04, -0.17, 0), Vector3(0.04, 0.16, 0.1), 0.012)
	return


static func forearm(b, id: String) -> void:
	b.dirt = 0.0
	var k := 1.1 if id == "heavy" else 1.0
	b.paint(1.0, 0.85)
	limb(b, [[0.03, 0.048 * k, 0.048 * k], [-0.08, 0.05 * k, 0.05 * k], [-0.2, 0.04, 0.04], [-0.23, 0.038, 0.038]])
	b.raw(GLOVE, 0.75)
	b.bbox(Vector3(0, -0.27, -0.005), Vector3(0.065, 0.1, 0.09), 0.025)
	b.cyl(Vector3(0, -0.2, 0), Vector3(0, -0.235, 0), 0.043, 8)
	if id == "heavy":
		b.paint(0.92, 0.5)
		b.bbox(Vector3(0, -0.11, 0), Vector3(0.115, 0.16, 0.115), 0.025)
	return


# ================================================================= evolved goats (Goat War Front)
## The Horned Horde's foot soldiers stand on the same skeleton as people, so they walk, aim and hold every weapon
## the same way. Fur colours per class [main, second], hooves for boots and hands, horns, a beard, and eyes that
## glow green with the comet's light (the "evolution" glow). The team colour stays on the left arm and the scarf.
const GOAT_FUR := {
	"goat_grunt": [Color(0.86, 0.84, 0.78), Color(0.7, 0.64, 0.56)],
	"goat_gunner": [Color(0.46, 0.29, 0.16), Color(0.66, 0.5, 0.35)],
	"goat_bazooka": [Color(0.13, 0.12, 0.12), Color(0.32, 0.29, 0.27)],
	"goat_bleater": [Color(0.9, 0.88, 0.83), Color(0.52, 0.32, 0.16)],
	"goat_king": [Color(0.22, 0.21, 0.23), Color(0.62, 0.62, 0.66)],
}
const HOOF := Color(0.12, 0.1, 0.09)
const HORN := Color(0.66, 0.58, 0.44)
const GOAT_EYE := Color(0.5, 1.0, 0.28)
const ROPE := Color(0.5, 0.42, 0.28)
const LEATHER := Color(0.25, 0.17, 0.11)
const RUST := Color(0.45, 0.27, 0.15)


static func fur(id: String, second := false) -> Color:
	var f: Array = GOAT_FUR.get(id, GOAT_FUR["goat_grunt"])
	return f[1] if second else f[0]


## Shaggy fur: strips hanging round an elliptical ring at height y.
static func fur_fringe(b, y: float, a: float, bb: float, n: int, length: float, seed: int, cz := 0.0, only_back := false) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	for i in n:
		var t := TAU * (i + rng.randf_range(-0.3, 0.3)) / n
		var p := Vector3(cos(t) * a, y, cz + sin(t) * bb)
		if only_back and p.z < 0.0:
			continue
		var out := Vector3(cos(t), 0, sin(t))
		strip(b, p * Vector3(1.04, 1.0, 1.04), Vector3(out.x * 0.03, -length * rng.randf_range(0.7, 1.2), out.z * 0.03),
			rng.randf_range(0.04, 0.06), Vector3(-sin(t), 0, cos(t)))


## A horn: from root, sweeping up and back, curling down at the tip (z+ is back).
static func horn(b, root: Vector3, side: float, length: float, r0: float, curl := 1.0) -> void:
	var prev := root
	var n := 7
	for i in range(1, n + 1):
		var t := float(i) / n
		var ang := t * PI * 0.8 * curl
		var p := root + Vector3(side * (0.03 * t + 0.05 * t * t), length * 0.55 * sin(ang), length * 0.55 * (1.0 - cos(ang)))
		var ra := lerpf(r0, r0 * 0.18, float(i - 1) / n)
		var rb := lerpf(r0, r0 * 0.18, t)
		b.cyl(prev, p, ra, 8, i == n, rb)
		prev = p


static func goat_pelvis(b, id: String) -> void:
	b.dirt = 0.4
	b.raw(fur(id), 0.95)
	limb(b, [[0.11, 0.17, 0.12], [0.02, 0.185, 0.13], [-0.07, 0.17, 0.12], [-0.12, 0.09, 0.08]])
	fur_fringe(b, -0.04, 0.18, 0.125, 14, 0.12, 11)
	b.raw(LEATHER, 0.8)
	band_ring(b, 0.06, 0.1, 0.188, 0.133)
	b.raw(Color(0.55, 0.5, 0.3), 0.4, 0.6)
	b.bbox(Vector3(0, 0.08, -0.135), Vector3(0.06, 0.05, 0.02), 0.01)
	b.raw(LEATHER.lightened(0.1), 0.85)
	for x: float in [-0.14, 0.14]:
		b.bbox(Vector3(x, 0.03, 0.06), Vector3(0.05, 0.09, 0.08), 0.015)
	# the stubby tail sticking up at the back
	b.raw(fur(id), 0.95)
	b.push_at(Vector3(0, 0.08, 0.13), Basis(Vector3.RIGHT, 0.6))
	b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.035, 0.0), Vector2(0.03, 0.06), Vector2(0.0, 0.11)]), 8)
	b.pop()


static func goat_thigh(b, id: String, side: float) -> void:
	b.dirt = 0.5
	b.raw(fur(id), 0.95)
	limb(b, [[0.06, 0.1, 0.105, 0.0], [-0.06, 0.11, 0.115, -0.005], [-0.25, 0.09, 0.095, 0.0], [-0.4, 0.062, 0.064, 0.0], [-0.46, 0.05, 0.052, 0.005]])
	fur_fringe(b, -0.18, 0.1, 0.1, 9, 0.1, 21 + int(side))
	return


static func goat_shin(b, id: String) -> void:
	b.dirt = 0.8
	b.raw(fur(id).darkened(0.12), 0.95)
	# goats' lower legs are thin and bony
	limb(b, [[0.04, 0.052, 0.056, 0.0], [-0.1, 0.05, 0.056, 0.012], [-0.3, 0.036, 0.04, 0.0], [-0.39, 0.034, 0.037, 0.0]])
	if id == "goat_bazooka" or id == "goat_gunner":
		b.raw(Color(0.2, 0.2, 0.17), 0.7)
		b.bbox(Vector3(0, -0.01, -0.055), Vector3(0.09, 0.1, 0.04), 0.02)
	return


static func goat_hoof(b, id: String) -> void:
	b.dirt = 1.0
	# a tuft of fur above the hoof, then the cloven hoof (two toes)
	b.raw(fur(id).darkened(0.18), 0.95)
	limb(b, [[0.05, 0.045, 0.05], [-0.02, 0.055, 0.06], [-0.04, 0.05, 0.055]])
	b.raw(HOOF, 0.55)
	for sx: float in [-1.0, 1.0]:
		b.push_at(Vector3(sx * 0.026, -0.065, -0.05), Basis(Vector3.UP, sx * 0.08))
		b.lathe(PackedVector2Array([Vector2(0.0, -0.01), Vector2(0.03, -0.01), Vector2(0.026, 0.035), Vector2(0.0, 0.045)]), 8, true, 38.0, [], 0.0, false)
		b.bbox(Vector3(0, 0.0, -0.03), Vector3(0.042, 0.04, 0.09), 0.015)
		b.pop()
	return


static func goat_torso(b, id: String) -> void:
	b.dirt = 0.15
	b.raw(fur(id), 0.95)
	# a barrel chest (goats are round), shoulders, a thick neck
	limb(b, [[0.0, 0.17, 0.12], [0.15, 0.195, 0.14, -0.01], [0.3, 0.205, 0.135, -0.01], [0.4, 0.205, 0.12], [0.46, 0.16, 0.09], [0.52, 0.075, 0.07, -0.01]], 12, 2.4)
	for sx: float in [-1.0, 1.0]:
		b.sphere(Vector3(sx * 0.19, 0.4, 0.0), 0.07, 10, 5, Vector3(1.0, 0.9, 1.0))
	b.raw(fur(id, true), 0.95)
	b.sphere(Vector3(0, 0.22, -0.085), 0.12, 10, 6, Vector3(1.15, 1.5, 0.55))
	b.raw(fur(id), 0.95)
	fur_fringe(b, 0.42, 0.2, 0.13, 16, 0.14, 31)
	# a scarf in the team colour (friend or enemy at a glance)
	b.team(0.8)
	band_ring(b, 0.44, 0.5, 0.12, 0.1, 2.4, 12, -0.005)
	b.push_at(Vector3(0.05, 0.44, 0.1), Basis(Vector3.RIGHT, 0.3))
	strip(b, Vector3.ZERO, Vector3(0.02, -0.16, 0.04), 0.07, Vector3.RIGHT)
	b.pop()
	match id:
		"goat_gunner":
			# two belts of brass bullets across the chest
			for sx: float in [-1.0, 1.0]:
				b.push_at(Vector3(0, 0.25, 0), Basis(Vector3.BACK, sx * 0.62))
				b.raw(LEATHER, 0.8)
				band_ring(b, -0.02, 0.02, 0.21, 0.145, 2.6, 12)
				b.raw(Color(0.78, 0.6, 0.25), 0.35, 0.8)
				for i in 7:
					b.cyl(Vector3(-0.09 + i * 0.03, 0.0, -0.15), Vector3(-0.09 + i * 0.03, 0.0, -0.19), 0.008, 5)
				b.pop()
		"goat_bazooka":
			# a backpack with two spare rockets
			b.raw(Color(0.3, 0.29, 0.2), 0.85)
			b.bbox(Vector3(0, 0.25, 0.2), Vector3(0.3, 0.36, 0.16), 0.04)
			b.raw(Color(0.28, 0.3, 0.22), 0.75)
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(sx * 0.09, 0.05, 0.27), Vector3(sx * 0.09, 0.62, 0.27), 0.04, 10)
				b.raw(Color(0.55, 0.12, 0.08), 0.6)
				b.lathe_on(Vector3(sx * 0.09, 0.62, 0.27), Vector3.UP, PackedVector2Array([Vector2(0.04, 0.0), Vector2(0.03, 0.06), Vector2(0.0, 0.11)]), 10)
				b.raw(Color(0.28, 0.3, 0.22), 0.75)
		"goat_king":
			# a royal cape in the team colour, golden armour on the chest and shoulders, a chain of goat skulls
			b.team(0.9)
			for i in 11:
				var x := -0.24 + i * 0.048
				strip(b, Vector3(x, 0.5, 0.14 + absf(x) * 0.15), Vector3(x * 0.25, -1.0 - 0.05 * float(i % 3), 0.18), 0.06, Vector3.RIGHT)
			b.raw(Color(0.85, 0.68, 0.22), 0.3, 0.85)
			b.push_at(Vector3(0, 0.28, -0.14), Basis(Vector3.RIGHT, -0.08))
			b.bbox(Vector3.ZERO, Vector3(0.34, 0.3, 0.05), 0.03)
			b.pop()
			for sx: float in [-1.0, 1.0]:
				b.sphere(Vector3(sx * 0.2, 0.42, 0.0), 0.09, 10, 5, Vector3(1.1, 0.7, 1.1))
			b.raw(Color(0.92, 0.9, 0.84), 0.8)
			for i in 5:
				b.sphere(Vector3(-0.12 + i * 0.06, 0.47 - 0.03 * absf(i - 2), -0.12), 0.022, 6, 4)
		"goat_bleater":
			# a ragged cape and a big curved war horn over the shoulder
			b.team(0.9)
			for i in 9:
				var x := -0.2 + i * 0.05
				strip(b, Vector3(x, 0.47, 0.14 + absf(x) * 0.1), Vector3(x * 0.15, -0.62 - 0.04 * float(i % 3), 0.1), 0.06, Vector3.RIGHT)
			b.raw(HORN.lightened(0.1), 0.5)
			var prev := Vector3(-0.17, 0.42, -0.06)
			for i in range(1, 7):
				var t := float(i) / 6.0
				var p := Vector3(-0.17 + 0.32 * t, 0.42 - 0.3 * t + 0.25 * t * t, -0.12 - 0.05 * sin(t * PI))
				b.cyl(prev, p, lerpf(0.018, 0.05, t), 8, i == 6)
				prev = p
			b.raw(Color(0.75, 0.62, 0.25), 0.3, 0.8)
			b.cyl(Vector3(-0.17, 0.42, -0.06), Vector3(-0.19, 0.43, -0.05), 0.02, 6)
		_:
			# Billy Grunt: a rope over the shoulder with a bag of stones for the slingshot
			b.raw(ROPE, 0.9)
			b.push_at(Vector3(0, 0.26, 0), Basis(Vector3.BACK, 0.6))
			band_ring(b, -0.015, 0.015, 0.215, 0.15, 2.6, 12)
			b.pop()
			b.raw(Color(0.55, 0.47, 0.33), 0.95)
			b.sphere(Vector3(-0.2, 0.06, 0.06), 0.08, 10, 6, Vector3(0.8, 1.0, 0.9))
			b.raw(Color(0.5, 0.49, 0.46), 0.9)
			for i in 3:
				b.sphere(Vector3(-0.21 + i * 0.02, 0.15, 0.05 + i * 0.01), 0.025, 6, 4)
			# a scrap-metal plate tied on the chest
			b.raw(RUST, 0.8, 0.4)
			b.push_at(Vector3(0.03, 0.27, -0.15), Basis(Vector3.BACK, 0.12))
			b.bbox(Vector3.ZERO, Vector3(0.2, 0.17, 0.02), 0.01)
			b.pop()
	return


static func goat_head(b, id: String) -> void:
	b.dirt = 0.0
	var f := fur(id)
	b.raw(f, 0.95)
	# neck, skull, then the long muzzle pointing forward (-Z)
	b.cyl(Vector3(0, -0.03, 0.02), Vector3(0, 0.12, -0.01), 0.07, 10)
	b.sphere(Vector3(0, 0.17, 0.0), 0.1, 12, 7, Vector3(0.9, 0.95, 1.05))
	b.push_at(Vector3(0, 0.15, -0.08), Basis(Vector3.RIGHT, 0.38))
	b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.075, 0.0), Vector2(0.072, -0.08), Vector2(0.06, -0.17), Vector2(0.045, -0.22), Vector2(0.0, -0.23)]), 12)
	b.pop()
	# nose and mouth
	b.raw(Color(0.2, 0.14, 0.13), 0.6)
	b.sphere(Vector3(0, 0.085, -0.27), 0.034, 8, 5, Vector3(1.3, 0.8, 0.6))
	b.raw(Color(0.08, 0.05, 0.05), 0.7)
	b.box(Vector3(0, 0.045, -0.225), Vector3(0.075, 0.008, 0.07))
	# the beard
	b.raw(fur(id, true) if id != "goat_grunt" else f.darkened(0.05), 0.95)
	b.push_at(Vector3(0, 0.03, -0.16), Basis(Vector3.RIGHT, 0.2))
	b.lathe(PackedVector2Array([Vector2(0.0, 0.03), Vector2(0.035, 0.02), Vector2(0.025, -0.06), Vector2(0.0, -0.13)]), 8)
	b.pop()
	# glowing green eyes (the comet's light), set wide on the sides like a goat's
	b.raw(GOAT_EYE, 0.3, 0.0, 2.4)
	for sx: float in [-1.0, 1.0]:
		b.sphere(Vector3(sx * 0.072, 0.19, -0.06), 0.024, 8, 5, Vector3(0.7, 0.85, 1.0))
	b.raw(Color(0.02, 0.02, 0.02), 0.3)
	for sx: float in [-1.0, 1.0]:
		b.box(Vector3(sx * 0.084, 0.19, -0.065), Vector3(0.006, 0.012, 0.03))
	# angry brows
	b.raw(f.darkened(0.35), 0.9)
	for sx: float in [-1.0, 1.0]:
		b.push_at(Vector3(sx * 0.06, 0.225, -0.075), Basis(Vector3.BACK, sx * -0.45))
		b.box(Vector3.ZERO, Vector3(0.06, 0.014, 0.02))
		b.pop()
	# ears stick out sideways
	b.raw(f.darkened(0.05), 0.9)
	for sx: float in [-1.0, 1.0]:
		b.push_at(Vector3(sx * 0.1, 0.2, 0.02), Basis(Vector3.BACK, sx * -1.25) * Basis(Vector3.UP, sx * 0.4))
		b.sphere(Vector3(0, 0.07, 0), 0.034, 8, 4, Vector3(0.6, 2.1, 0.35))
		b.pop()
	# horns
	var big := 1.25 if id == "goat_bleater" else (0.8 if id == "goat_grunt" else (1.7 if id == "goat_king" else 1.0))
	b.raw(HORN, 0.55)
	for sx: float in [-1.0, 1.0]:
		horn(b, Vector3(sx * 0.045, 0.245, -0.01), sx, 0.24 * big, 0.026 * big, 1.0 if id != "goat_gunner" else 0.75)
	match id:
		"goat_gunner":
			# an old army helmet with holes cut for the horns
			b.paint(0.92, 0.75)
			b.lathe_on(Vector3(0, 0.05, 0.0), Vector3.UP, PackedVector2Array([Vector2(0.14, 0.17), Vector2(0.148, 0.175), Vector2(0.135, 0.22),
				Vector2(0.11, 0.255), Vector2(0.06, 0.275), Vector2(0.0, 0.279)]), 14)
			b.raw(LEATHER, 0.8)
			for sx: float in [-1.0, 1.0]:
				b.box(Vector3(sx * 0.115, 0.15, 0.01), Vector3(0.012, 0.12, 0.02))
		"goat_bazooka":
			# flying goggles pushed up on the forehead
			b.raw(LEATHER, 0.8)
			band_ring(b, 0.235, 0.255, 0.098, 0.105, 2.0, 14)
			b.raw(Color(0.35, 0.3, 0.2), 0.4, 0.6)
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(sx * 0.04, 0.255, -0.085), Vector3(sx * 0.04, 0.26, -0.12), 0.03, 10)
			b.use("glass")
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(sx * 0.04, 0.26, -0.12), Vector3(sx * 0.04, 0.261, -0.124), 0.024, 10)
			b.use("paint")
		"goat_king":
			# the Grand Billy's crown: gold, tall points, the comet's stone glowing in front
			b.raw(Color(0.85, 0.68, 0.22), 0.25, 0.9)
			band_ring(b, 0.24, 0.3, 0.1, 0.105, 2.0, 14)
			for i in 8:
				var t := TAU * (i + 0.5) / 8.0
				b.cyl(Vector3(cos(t) * 0.095, 0.3, sin(t) * 0.1), Vector3(cos(t) * 0.11, 0.4, sin(t) * 0.115), 0.016, 5, true, 0.002)
			b.raw(GOAT_EYE, 0.2, 0.0, 3.5)
			b.sphere(Vector3(0, 0.29, -0.105), 0.03, 8, 5)
		"goat_bleater":
			# a crown of little horns with a glowing comet stone
			b.raw(Color(0.75, 0.62, 0.25), 0.3, 0.8)
			band_ring(b, 0.24, 0.27, 0.095, 0.1, 2.0, 14)
			for i in 6:
				var t := TAU * (i + 0.5) / 6.0
				b.cyl(Vector3(cos(t) * 0.09, 0.27, sin(t) * 0.095), Vector3(cos(t) * 0.1, 0.33, sin(t) * 0.105), 0.012, 5, true, 0.002)
			b.raw(GOAT_EYE, 0.2, 0.0, 3.0)
			b.sphere(Vector3(0, 0.27, -0.1), 0.022, 8, 5)
		_:
			# Billy Grunt wears a cooking pot for a helmet
			b.raw(Color(0.42, 0.42, 0.44), 0.35, 0.85)
			b.lathe_on(Vector3(0, 0.21, 0.01), Vector3.UP, PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.1, 0.0), Vector2(0.105, 0.075), Vector2(0.115, 0.08), Vector2(0.0, 0.085)]), 14)
			b.raw(Color(0.1, 0.1, 0.1), 0.6, 0.5)
			b.cyl(Vector3(0.1, 0.27, 0.01), Vector3(0.2, 0.27, 0.03), 0.012, 6)
	return


static func goat_upper_arm(b, id: String, side: float) -> void:
	b.dirt = 0.0
	b.raw(fur(id), 0.95)
	limb(b, [[0.04, 0.07, 0.066], [-0.05, 0.068, 0.066], [-0.2, 0.056, 0.054], [-0.3, 0.048, 0.048]])
	fur_fringe(b, -0.1, 0.066, 0.064, 7, 0.08, 41 + int(side))
	if side < 0.0:
		b.team()
		band_ring(b, -0.09, -0.15, 0.072, 0.07)
	return


static func goat_forearm(b, id: String) -> void:
	b.dirt = 0.0
	b.raw(fur(id).darkened(0.1), 0.95)
	limb(b, [[0.03, 0.05, 0.05], [-0.08, 0.048, 0.048], [-0.2, 0.036, 0.036], [-0.23, 0.034, 0.034]])
	# a hoof for a hand (it grips somehow)
	b.raw(HOOF, 0.55)
	b.cyl(Vector3(0, -0.21, 0), Vector3(0, -0.3, -0.005), 0.042, 10, true, 0.034)
	b.raw(Color(0.04, 0.03, 0.03), 0.7)
	b.box(Vector3(0, -0.28, -0.005), Vector3(0.004, 0.05, 0.07))
	return


# ================================================================= weapons
## Each weapon has its origin at the pistol grip (right hand), bore along -Z at y ~0.05.
## Returns [muzzle, muzzle2] (muzzle2 = the rifle's grenade launcher, else zero).
static func weapon(b, w: String) -> Array:
	b.dirt = 0.0
	b.raw(POLY, 0.6, 0.1)
	var muzzle := Vector3(0, 0.05, -0.6)
	var muzzle2 := Vector3.ZERO
	match w:
		"rifle", "carbine":
			_receiver(b, 0.34)
			var hl := 0.3 if w == "rifle" else 0.24
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, 0.05, -0.19 - hl * 0.5), Vector3(0.056, 0.06, hl), 0.012)
			var end := -0.19 - hl
			b.raw(METAL, 0.4, 0.7)
			b.cyl(Vector3(0, 0.055, end), Vector3(0, 0.055, end - 0.15), 0.011, 8)
			b.cyl(Vector3(0, 0.055, end - 0.15), Vector3(0, 0.055, end - 0.21), 0.015, 8)
			muzzle = Vector3(0, 0.055, end - 0.22)
			if w == "rifle":
				b.raw(Color(0.12, 0.12, 0.11), 0.5, 0.4)
				b.cyl(Vector3(0, -0.005, -0.2), Vector3(0, -0.005, -0.45), 0.022, 10)
				b.bbox(Vector3(0, -0.02, -0.17), Vector3(0.04, 0.05, 0.07), 0.01)
				muzzle2 = Vector3(0, -0.005, -0.455)
			else:
				b.bbox(Vector3(0, -0.02, -0.33), Vector3(0.03, 0.08, 0.035), 0.01)
		"lmg":
			_receiver(b, 0.42, 1.15)
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, 0.06, -0.38), Vector3(0.07, 0.07, 0.28), 0.012)
			b.raw(Color(0.22, 0.24, 0.18), 0.8)
			b.bbox(Vector3(-0.05, -0.04, -0.1), Vector3(0.09, 0.12, 0.13), 0.012)
			b.raw(METAL, 0.4, 0.7)
			b.cyl(Vector3(0, 0.06, -0.52), Vector3(0, 0.06, -0.78), 0.016, 8)
			b.cyl(Vector3(0, 0.06, -0.78), Vector3(0, 0.06, -0.84), 0.02, 8)
			b.cyl(Vector3(0, 0.125, -0.2), Vector3(0, 0.125, -0.34), 0.008, 5)
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(sx * 0.012, 0.03, -0.62), Vector3(sx * 0.025, 0.02, -0.36), 0.007, 4)
			muzzle = Vector3(0, 0.06, -0.85)
		"sniper":
			_receiver(b, 0.36, 1.0, true)
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, 0.045, -0.36), Vector3(0.055, 0.06, 0.32), 0.015)
			b.raw(METAL, 0.4, 0.7)
			b.cyl(Vector3(0, 0.055, -0.5), Vector3(0, 0.055, -0.98), 0.013, 8)
			b.cyl(Vector3(0, 0.055, -0.98), Vector3(0, 0.055, -1.06), 0.022, 8)
			b.raw(Color(0.1, 0.1, 0.1), 0.45, 0.5)
			b.lathe_on(Vector3(0, 0.135, 0.06), Vector3.FORWARD, PackedVector2Array([Vector2(0, 0), Vector2(0.026, 0.0), Vector2(0.026, 0.06),
				Vector2(0.019, 0.09), Vector2(0.019, 0.24), Vector2(0.03, 0.3), Vector2(0.03, 0.34), Vector2(0, 0.34)]), 10)
			b.bbox(Vector3(0, 0.1, -0.08), Vector3(0.03, 0.04, 0.12), 0.008)
			b.use("glass")
			b.cyl(Vector3(0, 0.135, -0.281), Vector3(0, 0.135, -0.284), 0.026, 10)
			b.use("paint")
			for sx: float in [-1.0, 1.0]:
				b.raw(METAL, 0.5, 0.5)
				b.cyl(Vector3(sx * 0.012, 0.02, -0.6), Vector3(sx * 0.03, 0.01, -0.38), 0.007, 4)
			muzzle = Vector3(0, 0.055, -1.07)
		"smg":
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, 0.05, -0.08), Vector3(0.045, 0.08, 0.26), 0.012)
			b.bbox(Vector3(0, -0.04, 0.02), Vector3(0.03, 0.1, 0.045), 0.01)
			b.bbox(Vector3(0, -0.06, -0.1), Vector3(0.028, 0.14, 0.04), 0.008)
			b.raw(METAL, 0.45, 0.6)
			b.cyl(Vector3(0, 0.055, -0.21), Vector3(0, 0.055, -0.4), 0.02, 10)
			b.box(Vector3(0, 0.04, 0.12), Vector3(0.012, 0.012, 0.2))
			b.box(Vector3(0, 0.035, 0.22), Vector3(0.035, 0.06, 0.015))
			b.raw(POLY, 0.5, 0.2)
			b.bbox(Vector3(0, 0.105, -0.06), Vector3(0.03, 0.035, 0.07), 0.008)
			muzzle = Vector3(0, 0.055, -0.41)
		"at_rocket":
			b.raw(Color(0.28, 0.3, 0.22), 0.75)
			b.lathe_on(Vector3(0, 0, 0.55), Vector3.FORWARD, PackedVector2Array([Vector2(0.04, 0.0), Vector2(0.075, 0.0), Vector2(0.06, 0.1),
				Vector2(0.055, 0.14), Vector2(0.055, 1.0), Vector2(0.062, 1.03), Vector2(0.062, 1.13), Vector2(0.045, 1.13), Vector2(0.045, 1.0)]), 12)
			b.raw(Color(0.22, 0.24, 0.17), 0.7)
			b.lathe_on(Vector3(0, 0, -0.58), Vector3.FORWARD, PackedVector2Array([Vector2(0.045, 0.0), Vector2(0.05, 0.08), Vector2(0.035, 0.16), Vector2(0.0, 0.2)]), 10)
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, -0.07, 0.0), Vector3(0.03, 0.1, 0.045), 0.01)
			b.bbox(Vector3(0, -0.06, -0.3), Vector3(0.03, 0.08, 0.04), 0.01)
			b.bbox(Vector3(-0.07, 0.03, -0.1), Vector3(0.04, 0.06, 0.12), 0.01)
			b.use("glass")
			b.box(Vector3(-0.07, 0.03, -0.161), Vector3(0.025, 0.03, 0.004))
			b.use("paint")
			b.raw(Color(0.12, 0.12, 0.12), 0.8)
			b.bbox(Vector3(0, -0.06, 0.2), Vector3(0.06, 0.05, 0.12), 0.015)
			muzzle = Vector3(0, 0, -0.78)
		"slingshot":
			# a forked stick with a rubber band, and a glowing comet pebble ready to fly
			b.raw(Color(0.42, 0.28, 0.15), 0.85)
			b.cyl(Vector3(0, -0.12, 0.0), Vector3(0, 0.02, -0.02), 0.018, 6)
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(0, 0.02, -0.02), Vector3(sx * 0.055, 0.13, -0.04), 0.014, 6)
			b.raw(Color(0.55, 0.12, 0.08), 0.6)
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(sx * 0.055, 0.12, -0.04), Vector3(sx * 0.01, 0.09, 0.12), 0.005, 4)
			b.raw(LEATHER, 0.8)
			b.bbox(Vector3(0, 0.09, 0.13), Vector3(0.035, 0.02, 0.03), 0.005)
			muzzle = Vector3(0, 0.12, -0.06)
		"repair":
			b.raw(Color(0.75, 0.55, 0.1), 0.5, 0.2)
			b.bbox(Vector3(0, 0.05, -0.04), Vector3(0.065, 0.09, 0.22), 0.02)
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, -0.04, 0.02), Vector3(0.035, 0.1, 0.045), 0.01)
			b.bbox(Vector3(0, 0.0, -0.13), Vector3(0.03, 0.08, 0.035), 0.01)
			b.steel(0.55)
			b.cyl(Vector3(0, 0.06, -0.15), Vector3(0, 0.06, -0.33), 0.013, 8)
			b.cyl(Vector3(0, 0.06, -0.33), Vector3(0, 0.07, -0.38), 0.018, 8, true, 0.012)
			b.raw(Color(0.05, 0.05, 0.05), 0.8)
			b.cyl(Vector3(0, 0.05, 0.07), Vector3(0, -0.02, 0.2), 0.012, 6)
			muzzle = Vector3(0, 0.07, -0.385)
		"laser":
			# a laser designator: a chunky sand-coloured box with two big lenses and a pistol grip
			b.raw(Color(0.55, 0.5, 0.38), 0.7, 0.1)
			b.bbox(Vector3(0, 0.07, -0.12), Vector3(0.14, 0.1, 0.26), 0.02)
			b.raw(POLY, 0.6, 0.1)
			b.bbox(Vector3(0, -0.04, 0.0), Vector3(0.035, 0.11, 0.045), 0.01)
			b.raw(Color(0.05, 0.05, 0.06), 0.2, 0.3)
			for sx: float in [-1.0, 1.0]:
				b.cyl(Vector3(sx * 0.035, 0.07, -0.25), Vector3(sx * 0.035, 0.07, -0.27), 0.03, 10)
			b.raw(Color(1.0, 0.1, 0.05), 0.3, 0.0, 2.0)
			b.cyl(Vector3(0, 0.13, -0.24), Vector3(0, 0.13, -0.26), 0.012, 8)
			muzzle = Vector3(0, 0.07, -0.28)
	return [muzzle, muzzle2]


## Upper receiver, stock, pistol grip, magazine and an optic, shared by the long guns.
## The combat knife: the blade points down the bone (-Y), out of the fist; the edge faces forward.
static func knife(b) -> void:
	b.dirt = 0.0
	b.raw(Color(0.07, 0.07, 0.065), 0.8)
	b.bbox(Vector3(0, 0.03, 0), Vector3(0.026, 0.12, 0.034), 0.008)
	b.raw(Color(0.3, 0.3, 0.31), 0.35, 0.85)
	b.bbox(Vector3(0, -0.035, 0), Vector3(0.03, 0.012, 0.075), 0.004)
	b.raw(Color(0.78, 0.8, 0.83), 0.18, 0.95)
	var top := -0.04
	var tip := Vector3(0, -0.27, -0.012)
	for side: float in [-1.0, 1.0]:
		var x := 0.0055 * side
		var n := Vector3(side, 0, 0)
		# back (thick) to edge (thin), then the point
		b.tri(Vector3(x, top, 0.02), Vector3(0, top, -0.022), Vector3(x, -0.2, 0.02), n)
		b.tri(Vector3(0, top, -0.022), Vector3(0, -0.21, -0.022), Vector3(x, -0.2, 0.02), n)
		b.tri(Vector3(x, -0.2, 0.02), Vector3(0, -0.21, -0.022), tip, n)
	b.tri(Vector3(-0.0055, top, 0.02), Vector3(0.0055, top, 0.02), Vector3(0.0055, -0.2, 0.02), Vector3(0, 0, 1))
	b.tri(Vector3(-0.0055, top, 0.02), Vector3(0.0055, -0.2, 0.02), Vector3(-0.0055, -0.2, 0.02), Vector3(0, 0, 1))
	b.tri(Vector3(-0.0055, -0.2, 0.02), Vector3(0.0055, -0.2, 0.02), tip, Vector3(0, 0, 1))


static func _receiver(b, length: float, k := 1.0, bolt := false) -> void:
	b.raw(POLY, 0.6, 0.1)
	b.bbox(Vector3(0, 0.05, -0.04), Vector3(0.05 * k, 0.085 * k, length), 0.01)
	b.bbox(Vector3(0, 0.035, 0.27), Vector3(0.045, 0.1 * k, 0.24), 0.015)
	b.bbox(Vector3(0, 0.0, 0.39), Vector3(0.05, 0.14 * k, 0.03), 0.01)
	b.push_at(Vector3(0, -0.04, 0.02), Basis(Vector3.RIGHT, -0.25))
	b.bbox(Vector3.ZERO, Vector3(0.032, 0.1, 0.045), 0.01)
	b.pop()
	if not bolt:
		b.raw(Color(0.12, 0.12, 0.11), 0.55, 0.3)
		b.push_at(Vector3(0, -0.04, -0.1), Basis(Vector3.RIGHT, 0.22))
		b.bbox(Vector3(0, -0.04, 0), Vector3(0.032, 0.15, 0.075), 0.008)
		b.pop()
		b.raw(Color(0.08, 0.08, 0.08), 0.4, 0.4)
		b.bbox(Vector3(0, 0.12, -0.04), Vector3(0.04, 0.05, 0.1), 0.01)
		b.use("glass")
		b.box(Vector3(0, 0.125, -0.091), Vector3(0.03, 0.03, 0.003))
		b.use("paint")
	else:
		b.raw(Color(0.12, 0.12, 0.11), 0.55, 0.3)
		b.bbox(Vector3(0, -0.02, -0.08), Vector3(0.032, 0.07, 0.09), 0.008)
		b.steel(0.4)
		b.cyl(Vector3(0.03, 0.07, 0.06), Vector3(0.07, 0.06, 0.06), 0.008, 5)


# ================================================================= binding and IK
## Look up the bones once, solve the arm poses for each weapon, show the starting weapon.
static func bind(m: Node3D, d: Dictionary) -> void:
	var sk: Skeleton3D = m.get_node("Skeleton")
	var a := {"sk": sk}
	var bi := {}
	for n: String in JOINTS:
		bi[n] = sk.find_bone(n)
	a["b"] = bi
	var weapons: Array = d["weapons"]
	a["weapons"] = weapons
	var held := {}
	var slung_b := {}
	for w: String in weapons:
		if w == "gl40":
			continue
		held[w] = sk.find_bone("W_" + w)
		slung_b[w] = sk.find_bone("S_" + w)
	a["held"] = held
	a["slung"] = slung_b
	a["knife"] = sk.find_bone("Knife")
	if int(a["knife"]) >= 0:
		sk.set_bone_pose_scale(a["knife"], HIDDEN)
	var muzzles := []
	for c in m.get_children():
		if c is Marker3D and c.has_meta("bone"):
			muzzles.append([c, int(c.get_meta("bone")), c.get_meta("local")])
	a["muzzles"] = muzzles
	var poses := {}
	for w: String in weapons:
		var h: Dictionary = HOLD.get(w, HOLD["rifle"])
		var base: Vector3 = h["pos"]
		var r := _ik(Vector3(SHOULDER_X, 0, SHOULDER_Z["R"]), base + (h["r"] as Vector3), Vector3(0.35, -1.0, 0.25))
		var l := _ik(Vector3(-SHOULDER_X, 0, SHOULDER_Z["L"]), base + (h["l"] as Vector3), Vector3(-0.3, -1.0, 0.05))
		poses[w] = [(r[0] as Basis).get_rotation_quaternion(), (r[1] as Basis).get_rotation_quaternion(),
			(l[0] as Basis).get_rotation_quaternion(), (l[1] as Basis).get_rotation_quaternion()]
	a["poses"] = poses
	# arms flung out, for the dead pose
	a["limp"] = [_bone(Vector3(0.9, -0.3, 0.25), Vector3(0, 0, 1)).get_rotation_quaternion(), Quaternion(Vector3.RIGHT, -0.5),
		_bone(Vector3(-0.9, -0.2, -0.3), Vector3(0, 0, 1)).get_rotation_quaternion(), Quaternion(Vector3.RIGHT, -0.3)]
	a["limp_on"] = false
	a["weapon"] = ""
	a["phase"] = 0.0
	a["t"] = randf() * 10.0
	a["dead"] = 0.0
	a["dead_dir"] = 1.0 if randf() < 0.6 else -1.0
	a["air"] = 0.0
	a["sprint"] = 0.0
	a["move"] = 0.0
	a["fire_t"] = 0.0
	a["kick"] = 0.0
	m.set_meta("anim", a)
	_set_weapon(a, weapons[0])
	_update_muzzles(a)


## Two-bone arm: shoulder s, hand target h, elbow pushed towards pole. Returns [upper basis, elbow local basis].
static func _ik(s: Vector3, h: Vector3, pole: Vector3) -> Array:
	var d := s.distance_to(h)
	d = clampf(d, absf(L_UPPER - L_FORE) + 0.01, (L_UPPER + L_FORE) * 0.999)
	var u := (h - s).normalized()
	var a := (L_UPPER * L_UPPER - L_FORE * L_FORE + d * d) / (2.0 * d)
	var hh := sqrt(maxf(L_UPPER * L_UPPER - a * a, 0.0))
	var v := (pole - u * pole.dot(u)).normalized()
	var e := s + u * a + v * hh
	var hand := s + u * d
	var b1 := _bone(e - s, pole)
	var b2 := _bone(hand - e, pole)
	return [b1, b1.inverse() * b2]


## A basis whose -Y runs along dir (a bone hanging from its joint).
static func _bone(dir: Vector3, pole: Vector3) -> Basis:
	var y := -dir.normalized()
	var x := pole.cross(y)
	if x.length_squared() < 1e-6:
		x = Vector3.RIGHT
	x = x.normalized()
	var z := x.cross(y)
	return Basis(x, y, z)


static func _set_weapon(a: Dictionary, w: String) -> void:
	var weapons: Array = a["weapons"]
	var melee := MELEE.has(w)
	if not weapons.has(w) and not melee:
		w = weapons[0]
	if a["weapon"] == w:
		return
	a["weapon"] = w
	var sk: Skeleton3D = a["sk"]
	if int(a["knife"]) >= 0:
		sk.set_bone_pose_scale(a["knife"], Vector3.ONE if w == "knife" else HIDDEN)
	if melee:
		# every gun on the back (none at all for "hands"); animate() poses the arms every frame
		for k: String in a["held"]:
			sk.set_bone_pose_scale(a["held"][k], HIDDEN)
			sk.set_bone_pose_scale(a["slung"][k], HIDDEN if w == "hands" else Vector3.ONE)
		return
	var in_hand := "rifle" if w == "gl40" else w
	var held: Dictionary = a["held"]
	var sl: Dictionary = a["slung"]
	for k: String in held:
		sk.set_bone_pose_scale(held[k], Vector3.ONE if k == in_hand else HIDDEN)
		sk.set_bone_pose_scale(sl[k], HIDDEN if k == in_hand else Vector3.ONE)
	_arms(a, a["poses"][w], 0.0)


## Arm bones from a weapon pose, blended towards the limp (dead) pose by e.
static func _arms(a: Dictionary, pose: Array, e: float) -> void:
	var sk: Skeleton3D = a["sk"]
	var bi: Dictionary = a["b"]
	var names := ["ArmR", "ElbowR", "ArmL", "ElbowL"]
	var limp: Array = a["limp"]
	for k in 4:
		var q: Quaternion = pose[k]
		sk.set_bone_pose_rotation(bi[names[k]], q.slerp(limp[k], e) if e > 0.0 else q)


static func _update_muzzles(a: Dictionary) -> void:
	var sk: Skeleton3D = a["sk"]
	for mz: Array in a["muzzles"]:
		(mz[0] as Node3D).transform = sk.get_bone_global_pose(mz[1]) * Transform3D(Basis.IDENTITY, mz[2])


# ================================================================= animation
## The hands and the body for a stab or a headbutt. wind = drawn back (0..1), hit = the blow itself (0..1), reach = how far
## an empty right hand is held out ("hands": to stroke a goat). Returns [spine, neck, body position, lunge 0..1].
static func _fight(a: Dictionary, w: String, wind: float, hit: float, reach: float, t: float) -> Array:
	var r := Vector3.ZERO          # the hands, from the middle of the shoulders
	var l := Vector3.ZERO
	var spine := Vector3.ZERO
	var neck := Vector3.ZERO
	var pos := Vector3.ZERO
	var sway := 0.012 * sin(t * 3.1)
	match w:
		"knife":
			r = Vector3(0.17, -0.2 + sway, -0.33).lerp(Vector3(0.36, -0.02, 0.06), wind).lerp(Vector3(0.03, -0.02, -0.6), hit)
			l = Vector3(-0.12, -0.08 - sway, -0.36).lerp(Vector3(-0.2, -0.1, -0.34), wind).lerp(Vector3(-0.28, -0.26, -0.1), hit)
			spine = Vector3(-0.08 + 0.12 * wind - 0.3 * hit, -0.4 * wind + 0.5 * hit, 0.0)
			neck = Vector3(0.05 + 0.15 * hit, 0.35 * wind - 0.4 * hit, 0.0)
			pos = Vector3(0.0, -0.04 - 0.06 * hit, 0.08 * wind - 0.34 * hit)
		"headbutt_h":
			# fists up; grab him with both hands, lean right back... and the helmet comes down
			r = Vector3(0.17, -0.12 + sway, -0.32).lerp(Vector3(0.16, 0.0, -0.52), wind).lerp(Vector3(0.24, -0.16, -0.26), hit)
			l = Vector3(-0.15, -0.1 - sway, -0.34).lerp(Vector3(-0.16, 0.0, -0.52), wind).lerp(Vector3(-0.24, -0.16, -0.26), hit)
			spine = Vector3(-0.08 + 0.5 * wind - 0.62 * hit, 0.0, 0.0)
			neck = Vector3(0.05 + 0.42 * wind - 0.5 * hit, 0.0, 0.0)
			pos = Vector3(0.0, -0.03 + 0.02 * wind - 0.02 * hit, 0.14 * wind - 0.5 * hit)
		_:
			r = Vector3(0.27, -0.52, -0.06 + sway).lerp(Vector3(0.12, -0.32, -0.48), reach)
			l = Vector3(-0.27, -0.52, -0.04 - sway)
			spine = Vector3(-0.22 * reach, 0.1 * reach, 0.0)
			neck = Vector3(-0.2 * reach, 0.0, 0.0)
	var ar := _ik(Vector3(SHOULDER_X, 0, SHOULDER_Z["R"]), r, Vector3(0.5, -1.0, 0.25))
	var al := _ik(Vector3(-SHOULDER_X, 0, SHOULDER_Z["L"]), l, Vector3(-0.5, -1.0, 0.15))
	a["fight_pose"] = [(ar[0] as Basis).get_rotation_quaternion(), (ar[1] as Basis).get_rotation_quaternion(),
		(al[0] as Basis).get_rotation_quaternion(), (al[1] as Basis).get_rotation_quaternion()]
	return [spine, neck, pos, maxf(hit, 0.0)]


## st: speed (m/s), move (Vector2: x right, y forward), aim_pitch (rad, + up), sprint, air, firing, dead, weapon.
## Hand to hand (weapon "knife" / "headbutt_h" / "hands"): wind and hit (0..1, see _fight), reach. Goats: butt (0..1, horns
## first; below 0 = rearing up) and dizzy (0..1).
static func animate(m: Node3D, st: Dictionary, delta: float) -> void:
	var a: Dictionary = m.get_meta("anim", {})
	if a.is_empty():
		return
	_set_weapon(a, str(st.get("weapon", a["weapon"])))
	var sk: Skeleton3D = a["sk"]
	var bi: Dictionary = a["b"]
	a["t"] = a["t"] + delta
	var t: float = a["t"]
	var speed := absf(float(st.get("speed", 0.0)))
	var mv: Vector2 = st.get("move", Vector2(0, 1))
	if mv.length_squared() < 0.0001:
		mv = Vector2(0, 1) if speed > 0.05 else Vector2.ZERO
	mv = mv.normalized()
	var sprinting := bool(st.get("sprint", false)) and speed > 0.5
	a["sprint"] = move_toward(a["sprint"], 1.0 if sprinting else 0.0, delta * 4.0)
	a["air"] = move_toward(a["air"], 1.0 if bool(st.get("air", false)) else 0.0, delta * 6.0)
	a["move"] = move_toward(a["move"], clampf(speed / 0.8, 0.0, 1.0), delta * 5.0)
	a["dead"] = move_toward(a["dead"], 1.0 if bool(st.get("dead", false)) else 0.0, delta / 0.5)
	var sp: float = a["sprint"]
	var air: float = a["air"]
	var mov: float = a["move"]
	var step := clampf(0.55 + speed * 0.13, 0.6, 1.45)
	if speed > 0.05:
		a["phase"] = wrapf(a["phase"] + delta * speed / step * PI, 0.0, TAU)
	var ph: float = a["phase"]
	var amp := lerpf(0.32, 0.62, clampf(speed / 6.0, 0.0, 1.0)) * mov + 0.12 * sp
	var run := clampf((speed - 2.5) / 2.5, 0.0, 1.0)
	var f := mv.y
	var s := mv.x
	var dd: float = a["dead"]
	var e := dd * dd * (3.0 - 2.0 * dd)
	var dir: float = a["dead_dir"]
	# legs: [hip, knee, foot] euler angles per side
	var leg := []
	for side in 2:
		var p: float = ph + (0.0 if side == 0 else PI)
		var sw := sin(p)
		var lift := maxf(0.0, cos(p))
		var hip_x := amp * sw * f
		var hip_z := amp * 0.5 * sw * s
		var knee_x := -(lift * (0.5 + 0.9 * run) * amp * 1.6 + 0.06 * mov + 0.04)
		var lead := side == 0
		hip_x = lerpf(hip_x, 0.75 if lead else -0.2, air)
		hip_z = lerpf(hip_z, 0.0, air)
		knee_x = lerpf(knee_x, -1.25 if lead else -0.55, air)
		var foot_x := -(hip_x + knee_x) * 0.75 + (0.2 * maxf(0.0, -sw) * amp * f if f > 0.0 else 0.0)
		var hip := Vector3(hip_x, 0.0, hip_z)
		var knee := Vector3(knee_x, 0.0, 0.0)
		var foot := Vector3(foot_x, 0.0, -hip_z * 0.5)
		if e > 0.0:
			hip = hip.lerp(Vector3(0.1, 0.0, -0.18) if lead else Vector3(0.35, 0.0, 0.12), e)
			knee = knee.lerp(Vector3(-0.1, 0, 0) if lead else Vector3(-0.6, 0, 0), e)
			foot = foot.lerp(Vector3(0.5 * dir, 0, 0), e)
		leg.append([hip, knee, foot])
	sk.set_bone_pose_rotation(bi["LegL"], Quaternion.from_euler(leg[0][0]))
	sk.set_bone_pose_rotation(bi["KneeL"], Quaternion.from_euler(leg[0][1]))
	sk.set_bone_pose_rotation(bi["FootL"], Quaternion.from_euler(leg[0][2]))
	sk.set_bone_pose_rotation(bi["LegR"], Quaternion.from_euler(leg[1][0]))
	sk.set_bone_pose_rotation(bi["KneeR"], Quaternion.from_euler(leg[1][1]))
	sk.set_bone_pose_rotation(bi["FootR"], Quaternion.from_euler(leg[1][2]))
	# body bob, hip twist, lean; the upper body keeps facing the aim
	var breathe := sin(t * 1.7) * (1.0 - mov)
	var bob := 0.03 * amp * cos(2.0 * ph) * (1.0 + run) - 0.04 * run * mov - 0.02 * air
	var yaw := 0.14 * amp * sin(ph) * f
	if absf(f) > 0.3 and absf(s) > 0.3:
		yaw += clampf(-s * signf(f) * 0.45, -0.45, 0.45)
	var hips_pos := Vector3(0.0, 0.95 + bob, 0.0)
	var hips_rot := Vector3(0.0, yaw, 0.04 * amp * cos(ph) * f)
	var lean := 0.06 * amp * f + 0.12 * run * f + 0.3 * sp
	var pitch := clampf(float(st.get("aim_pitch", 0.0)), -1.3, 1.3)
	var spine_rot := Vector3(-lean + pitch * 0.2 + breathe * 0.012, -yaw, -hips_rot.z)
	# sprinting: weapon carried low and across the chest
	var aim_rot := Vector3(lerpf(pitch * 0.8 + lean, -0.75, sp), lerpf(0.0, 0.55, sp), lerpf(0.0, 0.25, sp))
	var aim_pos := Vector3(0.0, 0.4 + breathe * 0.004 + 0.01 * amp * sin(2.0 * ph), 0.0)
	var neck_rot := Vector3(pitch * 0.35 + lean * 0.6 - sp * 0.1, 0.0, 0.0)
	# recoil
	if bool(st.get("firing", false)):
		a["fire_t"] = a["fire_t"] + delta
		a["kick"] = 1.0
	else:
		a["kick"] = move_toward(a["kick"], 0.0, delta * 8.0)
	var kick: float = a["kick"] * absf(sin(a["fire_t"] * 38.0))
	var rec_pos := Vector3(0.0, 0.0, 0.035 * kick)
	var rec_rot := Vector3(0.05 * kick, 0.0, 0.0)
	var body_rot := Vector3.ZERO
	var body_pos := Vector3.ZERO
	# hand to hand: a stab, a headbutt
	if MELEE.has(a["weapon"]) and e <= 0.0:
		var ft := _fight(a, a["weapon"], clampf(float(st.get("wind", 0.0)), 0.0, 1.0), clampf(float(st.get("hit", 0.0)), 0.0, 1.0),
			clampf(float(st.get("reach", 0.0)), 0.0, 1.0), t)
		_arms(a, a["fight_pose"], 0.0)
		rec_pos = Vector3.ZERO
		rec_rot = Vector3.ZERO
		aim_rot = Vector3(pitch * 0.5, 0.0, 0.0)
		spine_rot += ft[0]
		neck_rot += ft[1]
		body_pos += ft[2]
		var lunge: float = ft[3] * (1.0 - air)
		if lunge > 0.0:          # a big step into it
			sk.set_bone_pose_rotation(bi["LegL"], Quaternion.from_euler((leg[0][0] as Vector3).lerp(Vector3(0.62, 0, 0), lunge)))
			sk.set_bone_pose_rotation(bi["KneeL"], Quaternion.from_euler((leg[0][1] as Vector3).lerp(Vector3(-0.62, 0, 0), lunge)))
			sk.set_bone_pose_rotation(bi["LegR"], Quaternion.from_euler((leg[1][0] as Vector3).lerp(Vector3(-0.55, 0, 0), lunge)))
			sk.set_bone_pose_rotation(bi["KneeR"], Quaternion.from_euler((leg[1][1] as Vector3).lerp(Vector3(-0.12, 0, 0), lunge)))
			body_pos.y -= 0.07 * lunge
	# a goat's headbutt: horns first (it rears up a little before)
	var butt := float(st.get("butt", 0.0))
	if butt != 0.0 and e <= 0.0:
		var up := maxf(0.0, -butt)
		butt = maxf(0.0, butt)
		spine_rot.x += 0.35 * up - 0.7 * butt
		neck_rot.x += 0.3 * up - 0.75 * butt
		body_pos += Vector3(0.0, -0.05 * butt, 0.12 * up - 0.45 * butt)
	# out on its feet: swaying round and round
	var dizzy := float(st.get("dizzy", 0.0))
	if dizzy > 0.0 and e <= 0.0:
		body_rot = Vector3(0.12 * sin(t * 2.7), 0.0, 0.16 * sin(t * 2.1 + 0.8)) * dizzy
		neck_rot += Vector3(0.25 * sin(t * 2.3 + 1.0), 0.3 * sin(t * 1.9), 0.3 * cos(t * 2.3)) * dizzy
	# dead: fall over (back or front) and lie on the ground, the weapon drops, the arms go limp
	if e > 0.0:
		body_rot = Vector3(dir * PI * 0.5 * e, 0.0, 0.0)
		body_pos = Vector3(0.0, 0.13 * e, 0.0)
		hips_pos = hips_pos.lerp(Vector3(0, 0.95, 0), e)
		hips_rot = hips_rot.lerp(Vector3(0.0, 0.0, 0.08), e)
		spine_rot = spine_rot.lerp(Vector3(0.1 * dir, 0.0, 0.05), e)
		aim_rot = aim_rot.lerp(Vector3(0.6 if dir > 0.0 else 0.2, 0.0, 0.0), e)
		neck_rot = neck_rot.lerp(Vector3(0.25 * dir, 0.4, 0.0), e)
		rec_pos = Vector3.ZERO
		rec_rot = Vector3.ZERO
		_arms(a, a["fight_pose"] if MELEE.has(a["weapon"]) and a.has("fight_pose") else a["poses"].get(a["weapon"], a["poses"][a["weapons"][0]]), e)
		var held: Dictionary = a["held"]
		var in_hand := "rifle" if a["weapon"] == "gl40" else str(a["weapon"])
		if held.has(in_hand):
			sk.set_bone_pose_scale(held[in_hand], Vector3.ONE if e < 0.35 else HIDDEN)
		if int(a["knife"]) >= 0 and e >= 0.35:
			sk.set_bone_pose_scale(a["knife"], HIDDEN)
		a["limp_on"] = true
	elif a["limp_on"]:
		a["limp_on"] = false
		var w: String = a["weapon"]
		a["weapon"] = ""
		_set_weapon(a, w)
	sk.set_bone_pose_rotation(bi["Body"], Quaternion.from_euler(body_rot))
	sk.set_bone_pose_position(bi["Body"], body_pos)
	sk.set_bone_pose_position(bi["Hips"], hips_pos)
	sk.set_bone_pose_rotation(bi["Hips"], Quaternion.from_euler(hips_rot))
	sk.set_bone_pose_rotation(bi["Spine"], Quaternion.from_euler(spine_rot))
	sk.set_bone_pose_rotation(bi["Aim"], Quaternion.from_euler(aim_rot))
	sk.set_bone_pose_position(bi["Aim"], aim_pos)
	sk.set_bone_pose_rotation(bi["Neck"], Quaternion.from_euler(neck_rot))
	sk.set_bone_pose_position(bi["Recoil"], rec_pos)
	sk.set_bone_pose_rotation(bi["Recoil"], Quaternion.from_euler(rec_rot))
	_update_muzzles(a)
