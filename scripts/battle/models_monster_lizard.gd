extends RefCounted
## Scorchjaw, the fire lizard (models_monster.gd loads this file; see its header for the API and how to add a monster).
## ~30 m tall, ~57 m from snout to tail tip. Leans forward on two huge legs, a long heavy tail behind, short strong
## arms with three claws, a long-snouted head with backswept horns, yellow glowing eyes and jaws that open wide.
## Dark ruby back, charcoal flanks, a lighter plated belly (scale shader). A row of GLOWING ember spikes runs down
## the back from the neck to the middle of the tail: the weak spot (Hit_SpikesF over the chest, Hit_SpikesB over
## the hips; reachable from behind and above).
## Skeleton (rest = the standing pose; rest rotations identity):
##   Root > Hips > Spine > Chest > Neck1 > Neck2 > Head > Jaw;  Hips > Tail1 > ... > Tail6;
##   Chest > ShoulderL/R > ElbowL/R > HandL/R;  Hips > LegL/R > KneeL/R > FootL/R
## Mesh: one tube from the tail tip through the body and neck (chain skinning over every bone), a tube head and jaw,
## tube arms / legs / toes / claws, blob muscles, cone teeth and horns, glowing spike cones.
## Pose keys (see _stand()): root/rootr, hips/hipsr, spine, chest, neck1, neck2, head (euler), jaw, tail (6 eulers;
## negative x lifts the tail),
## hl/hr + pl/pr (hands), fl/fr + kl/kr (feet), hal/har, ftl/ftr, flare (spike glow), heat (mouth glow).
## Actions: breath (rears back, spikes and throat brighten, at w thrusts the head forward with the jaws wide open and
## holds them open until w + time (or until length - 0.45 for a short "fireball" breath), sweeping the head; Mouth
## tilts down by half the jaw), tail (turns its body one way, then whips the tail across: "hit" mid-sweep at w),
## stomp (lifts the right foot high, leaning back; stamps at w), roar (head thrown up, jaws wide, arms out, spikes
## flare). Death: staggers, then rolls onto its side.

const M := preload("res://scripts/battle/models_monster.gd")

const BONES := [
	["Root", -1, Vector3.ZERO],
	["Hips", 0, Vector3(0, 13.0, 1.0)],
	["Spine", 1, Vector3(0, 4.0, -3.5)],
	["Chest", 2, Vector3(0, 3.6, -3.0)],
	["Neck1", 3, Vector3(0, 2.8, -2.6)],
	["Neck2", 4, Vector3(0, 2.4, -1.8)],
	["Head", 5, Vector3(0, 1.6, -1.2)],
	["Jaw", 6, Vector3(0, -0.9, 0.3)],
	["Tail1", 1, Vector3(0, -0.6, 4.5)],
	["Tail2", 8, Vector3(0, -1.4, 5.8)],
	["Tail3", 9, Vector3(0, -2.0, 6.0)],
	["Tail4", 10, Vector3(0, -2.4, 6.0)],
	["Tail5", 11, Vector3(0, -2.4, 6.0)],
	["Tail6", 12, Vector3(0, -2.0, 5.5)],
	["ShoulderL", 3, Vector3(-3.6, -0.8, -1.4)],
	["ElbowL", 14, Vector3(0, -4.4, -0.8)],
	["HandL", 15, Vector3(0, -4.0, -1.2)],
	["ShoulderR", 3, Vector3(3.6, -0.8, -1.4)],
	["ElbowR", 17, Vector3(0, -4.4, -0.8)],
	["HandR", 18, Vector3(0, -4.0, -1.2)],
	["LegL", 1, Vector3(-3.4, -0.6, 0.0)],
	["KneeL", 20, Vector3(0, -6.0, -1.6)],
	["FootL", 21, Vector3(0, -5.4, 1.4)],
	["LegR", 1, Vector3(3.4, -0.6, 0.0)],
	["KneeR", 23, Vector3(0, -6.0, -1.6)],
	["FootR", 24, Vector3(0, -5.4, 1.4)],
]
const TAIL_TIP := Vector3(0, 0.9, 39.6)
## The body tube: from the tail tip to the base of the head (points) with radii (half-width, back, belly).
const BODY_PTS := [Vector3(0, 0.9, 39.6), Vector3(0, 2.2, 34.8), Vector3(0, 4.2, 29.3), Vector3(0, 6.6, 23.3), Vector3(0, 9.0, 17.3),
	Vector3(0, 11.0, 11.3), Vector3(0, 12.4, 5.5), Vector3(0, 13.0, 1.0), Vector3(0, 14.9, -0.8), Vector3(0, 17.0, -2.5),
	Vector3(0, 20.6, -5.5), Vector3(0, 23.4, -8.1), Vector3(0, 25.8, -9.9), Vector3(0, 27.0, -10.8)]
const BODY_RAD := [Vector3(0.25, 0.25, 0.25), Vector3(0.85, 0.8, 0.75), Vector3(1.35, 1.3, 1.2), Vector3(1.9, 1.85, 1.75),
	Vector3(2.6, 2.5, 2.35), Vector3(3.4, 3.25, 3.1), Vector3(4.2, 3.9, 3.9), Vector3(4.8, 4.4, 4.5), Vector3(4.9, 4.4, 4.9),
	Vector3(4.7, 4.3, 4.9), Vector3(4.4, 4.2, 4.4), Vector3(3.1, 3.2, 3.1), Vector3(2.5, 2.6, 2.4), Vector3(2.2, 2.3, 2.0)]
## The upper head along -Z from the Head bone: z, centre y, half-width, top, bottom.
const HEAD_TAB := [[1.4, 0.2, 2.2, 2.0, 1.3], [-0.5, 0.4, 2.5, 2.2, 1.15], [-2.0, 0.3, 2.2, 1.9, 0.95], [-3.8, 0.0, 1.7, 1.4, 0.8],
	[-5.6, -0.2, 1.4, 1.1, 0.7], [-7.0, -0.3, 1.2, 0.95, 0.62], [-7.7, -0.35, 0.7, 0.55, 0.42]]
const JAW_TAB := [[1.0, -0.3, 1.9, 0.5, 1.0], [-1.0, -0.4, 1.85, 0.5, 0.95], [-3.5, -0.35, 1.5, 0.45, 0.75], [-5.8, -0.25, 1.15, 0.4, 0.6],
	[-7.0, -0.2, 0.85, 0.35, 0.45]]
const BACK := Color(0.36, 0.12, 0.11)
const FLANK := Color(0.21, 0.16, 0.15)
const BELLY := Color(0.44, 0.32, 0.25)
const CLAW := Color(0.13, 0.11, 0.1)
const TOOTH := Color(0.9, 0.86, 0.74)
const MOUTH := Color(0.36, 0.07, 0.05)
const EMBER_BASE := Color(0.85, 0.16, 0.03)
const EMBER_MID := Color(1.0, 0.45, 0.07)
const EMBER_TIP := Color(1.0, 0.82, 0.36)


static func _bodypt(u: float) -> Vector3:
	var n := BODY_PTS.size()
	var k := clampi(int(floor(u)), 0, n - 2)
	var t := u - k
	var p0: Vector3 = BODY_PTS[maxi(k - 1, 0)]
	var p1: Vector3 = BODY_PTS[k]
	var p2: Vector3 = BODY_PTS[k + 1]
	var p3: Vector3 = BODY_PTS[mini(k + 2, n - 1)]
	if k == 0:
		p0 = p1 - (p2 - p1)
	if k == n - 2:
		p3 = p2 + (p2 - p1)
	return M.cr(p0, p1, p2, p3, t)


static func _bodyrad(u: float) -> Vector3:
	var k := clampi(int(floor(u)), 0, BODY_RAD.size() - 2)
	return (BODY_RAD[k] as Vector3).lerp(BODY_RAD[k + 1], clampf(u - k, 0.0, 1.0))


## Frame of the body tube at u: [point, tangent (towards the head), up axis (the back)].
static func _bodyframe(u: float) -> Array:
	var p := _bodypt(u)
	var t := (_bodypt(u + 0.02) - _bodypt(u - 0.02)).normalized()
	var x := Vector3.UP.cross(t).normalized()
	return [p, t, t.cross(x).normalized()]


static func _tab(tab: Array, z: float, col: int) -> float:
	for i in tab.size() - 1:
		var a: Array = tab[i]
		var b: Array = tab[i + 1]
		if z <= float(a[0]) and z >= float(b[0]):
			return lerpf(float(a[col]), float(b[col]), (float(a[0]) - z) / (float(a[0]) - float(b[0])))
	return float((tab[0] if z > float(tab[0][0]) else tab[tab.size() - 1])[col])


static func build_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "lizard"
	var bones := M.bones(BONES)
	var g := M.gpos(bones)
	var bi := M.bidx(bones)
	var b := M.SB.new()
	b.skinned = true
	b.dirt = 0.0
	# ---- the body: tail tip to head, chain-skinned over the tail, hips, spine, chest and neck
	var cpts := PackedVector3Array([TAIL_TIP, g["Tail6"], g["Tail5"], g["Tail4"], g["Tail3"], g["Tail2"], g["Tail1"], g["Hips"], g["Spine"], g["Chest"], g["Neck1"], g["Neck2"], g["Head"]])
	var cown := PackedInt32Array([bi["Tail6"], bi["Tail5"], bi["Tail4"], bi["Tail3"], bi["Tail2"], bi["Tail1"], bi["Hips"], bi["Hips"], bi["Spine"], bi["Chest"], bi["Neck1"], bi["Neck2"], bi["Head"]])
	var chain := [cpts, cown]
	b.use("scale")
	b.raw(FLANK, 0.55)
	var body_paint := func(f: float, p: Vector3, o: Vector3, up: Vector3) -> Color:
		var d := o.dot(up)
		var c := FLANK.lerp(BACK, smoothstep(0.1, 0.7, d)).lerp(BELLY, smoothstep(-0.35, -0.75, d))
		if f < 0.55:
			c = c.darkened(0.18 * smoothstep(0.3, 0.8, sin(p.z * 0.9)) * smoothstep(-0.2, 0.3, d))
		return c
	var body_mask := func(_f: float, _p: Vector3, o: Vector3, up: Vector3) -> Vector2:
		return Vector2(0.0, smoothstep(-0.3, -0.7, o.dot(up)))
	M.tube(b, PackedVector3Array(BODY_PTS), PackedVector3Array(BODY_RAD), Vector3.UP, 40, 5, 2.2, chain, 2.2, 0.0, 0.0, body_paint, body_mask)
	# osteoderms: two rows of small dark bumps along the flanks, and dark spikes on the end of the tail
	b.use("horn")
	b.raw(CLAW, 0.45)
	for i in 26:
		var u := lerpf(11.6, 0.8, float(i) / 25.0)
		var fr := _bodyframe(u)
		var rr := _bodyrad(u)
		var x := (fr[1] as Vector3).cross(fr[2]).normalized()
		b.fixed = M.chain_w(cpts, cown, fr[0], 2.2)
		for sx: float in [-1.0, 1.0]:
			var o := ((fr[2] as Vector3) * 0.55 + x * sx * 0.85).normalized()
			var base: Vector3 = (fr[0] as Vector3) + (fr[2] as Vector3) * rr.y * 0.55 * 0.97 + x * sx * rr.x * 0.85 * 0.97
			var h := clampf(rr.x * 0.16, 0.25, 0.75)
			M.cone(b, base - o * 0.15, base + o * h, h * 0.7, 5)
		if u < 3.7:
			var top: Vector3 = (fr[0] as Vector3) + (fr[2] as Vector3) * rr.y * 0.9
			var h2 := clampf(rr.y * 0.5, 0.35, 1.4)
			M.cone(b, top, top + ((fr[2] as Vector3) * 0.8 - (fr[1] as Vector3) * 0.5).normalized() * h2, h2 * 0.4, 6)
	# ---- the glowing ember spikes down the back (the weak spot)
	b.use("glow")
	b.raw(EMBER_MID, 0.4)
	var spikes := []
	var spaint := func(f: float, _p: Vector3, _o: Vector3) -> Color:
		return EMBER_BASE.lerp(EMBER_MID, smoothstep(0.0, 0.5, f)).lerp(EMBER_TIP, smoothstep(0.5, 1.0, f))
	var smask := func(f: float, _p: Vector3, _o: Vector3) -> Vector2:
		return Vector2(1.0 - 0.85 * f, 0.0)
	for i in 17:
		var u := lerpf(12.3, 3.8, float(i) / 16.0)
		var fr := _bodyframe(u)
		var rr := _bodyrad(u)
		var up: Vector3 = fr[2]
		var tg: Vector3 = fr[1]
		var h := 1.6 + 3.0 * exp(-pow((u - 8.5) / 2.6, 2.0))
		var base: Vector3 = (fr[0] as Vector3) + up * rr.y * 0.9
		var dir := (up * 0.85 - tg * 0.45).normalized()
		var r := 0.36 * h
		b.fixed = M.chain_w(cpts, cown, fr[0], 2.2)
		M.tube(b, PackedVector3Array([base - up * 0.4, base + dir * h * 0.5 - tg * h * 0.06, base + dir * h]),
			PackedVector3Array([Vector3(r, r * 0.8, r * 0.8), Vector3(r * 0.52, r * 0.45, r * 0.45), Vector3(0.05, 0.05, 0.05)]), -tg, 7, 3, 2.0, [], 1.0, 0.0, 0.0, spaint, smask)
		spikes.append([u, base + dir * h * 0.5])
		# a smaller spike either side over the shoulders and hips
		if i % 2 == 1 and h > 2.2:
			var x := tg.cross(up).normalized()
			for sx: float in [-1.0, 1.0]:
				var sb: Vector3 = (fr[0] as Vector3) + up * rr.y * 0.75 + x * sx * rr.x * 0.4
				var sd := (up * 0.8 + x * sx * 0.35 - tg * 0.4).normalized()
				var h2 := h * 0.45
				M.tube(b, PackedVector3Array([sb - up * 0.3, sb + sd * h2]), PackedVector3Array([Vector3(h2 * 0.36, h2 * 0.36, h2 * 0.36), Vector3(0.04, 0.04, 0.04)]),
					-tg, 6, 3, 2.0, [], 1.0, 0.0, 0.0, spaint, smask)
	# ---- head (rigid on Head), lower jaw (Jaw)
	var H: Vector3 = g["Head"]
	var J: Vector3 = g["Jaw"]
	b.rigid(bi["Head"])
	b.use("scale")
	var hp := PackedVector3Array()
	var hr := PackedVector3Array()
	for e: Array in HEAD_TAB:
		hp.append(H + Vector3(0, float(e[1]), float(e[0])))
		hr.append(Vector3(float(e[2]), float(e[3]), float(e[4])))
	var head_paint := func(_f: float, _p: Vector3, o: Vector3, up: Vector3) -> Color:
		var d := o.dot(up)
		return FLANK.lerp(BACK, smoothstep(0.0, 0.7, d)).lerp(BELLY, smoothstep(-0.5, -0.9, d))
	M.tube(b, hp, hr, Vector3.UP, 30, 4, 2.3, [], 1.0, 0.0, 0.5, head_paint)
	b.raw(BACK.darkened(0.2), 0.5)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.5, 1.75, -1.8), Vector3(0.85, 0.5, 1.5), Basis(Vector3.FORWARD, sx * 0.25), 14, 7)
		M.blob(b, H + Vector3(sx * 1.9, 0.2, 0.0), Vector3(0.9, 1.3, 1.6), Basis.IDENTITY, 12, 6)
	# eyes (yellow, glowing a little), slit pupils
	b.use("horn")
	b.raw(Color(1.0, 0.82, 0.12), 0.1, 0.0, 0.35)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.62, 1.05, -2.55), Vector3(0.42, 0.5, 0.55), Basis.IDENTITY, 12, 6)
	b.raw(Color(0.02, 0.02, 0.02), 0.1)
	for sx: float in [-1.0, 1.0]:
		b.push_at(H + Vector3(sx * 1.95, 1.05, -2.65), Basis(Vector3.UP, sx * 0.9))
		b.bbox(Vector3.ZERO, Vector3(0.14, 0.72, 0.16), 0.04)
		b.pop()
	# horns, crest, nostrils, teeth
	b.raw(CLAW, 0.4)
	for sx: float in [-1.0, 1.0]:
		M.horn(b, PackedVector3Array([H + Vector3(sx * 1.4, 1.7, 0.2), H + Vector3(sx * 2.0, 3.0, 1.8), H + Vector3(sx * 2.6, 3.8, 3.6), H + Vector3(sx * 3.0, 4.1, 5.3)]), 0.78, 0.07, 9)
		M.horn(b, PackedVector3Array([H + Vector3(sx * 2.0, 0.0, 0.3), H + Vector3(sx * 2.9, -0.3, 2.0), H + Vector3(sx * 3.4, -0.2, 3.5)]), 0.5, 0.05, 8)
	for i in 4:
		var z := -3.2 + i * 1.1
		var p := H + Vector3(0, _tab(HEAD_TAB, z, 1) + _tab(HEAD_TAB, z, 3) * 0.95, z)
		M.cone(b, p, p + Vector3(0, 0.7, 0.5), 0.3, 6)
	M.cone(b, H + Vector3(0, 0.75, -6.0), H + Vector3(0, 1.5, -6.3), 0.32, 6)
	b.raw(Color(0.03, 0.02, 0.02), 0.6)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 0.42, 0.15, -7.62), Vector3(0.16, 0.1, 0.12), Basis.IDENTITY, 8, 4)
	b.raw(TOOTH, 0.3)
	var z := -7.25
	while z < -1.4:
		for sx: float in [-1.0, 1.0]:
			var top := H + Vector3(sx * _tab(HEAD_TAB, z, 2) * 0.8, _tab(HEAD_TAB, z, 1) - _tab(HEAD_TAB, z, 4) * 0.82, z)
			M.cone(b, top + Vector3(0, 0.15, 0), top + Vector3(0, -0.75, 0), 0.2, 6)
		z += 0.58
	b.use("skin")
	b.raw(MOUTH, 0.5)
	b.m2 = 1.0
	M.blob(b, H + Vector3(0, -0.5, -4.0), Vector3(1.1, 0.22, 3.3), Basis.IDENTITY, 14, 6)
	b.m2 = 0.0
	# lower jaw
	b.rigid(bi["Jaw"])
	b.use("scale")
	var jp := PackedVector3Array()
	var jr := PackedVector3Array()
	for e: Array in JAW_TAB:
		jp.append(J + Vector3(0, float(e[1]), float(e[0])))
		jr.append(Vector3(float(e[2]), float(e[3]), float(e[4])))
	M.tube(b, jp, jr, Vector3.UP, 26, 4, 2.3, [], 1.0, 0.0, 0.4, head_paint, func(_f: float, _p: Vector3, o: Vector3) -> Vector2: return Vector2(0.0, smoothstep(-0.2, -0.7, o.y)))
	b.use("horn")
	b.raw(TOOTH, 0.3)
	z = -6.8
	while z < -1.0:
		for sx: float in [-1.0, 1.0]:
			var bot := J + Vector3(sx * _tab(JAW_TAB, z, 2) * 0.78, _tab(JAW_TAB, z, 1) + _tab(JAW_TAB, z, 3) * 0.7, z)
			M.cone(b, bot + Vector3(0, -0.15, 0), bot + Vector3(0, 0.62, 0), 0.18, 6)
		z += 0.62
	b.use("skin")
	b.raw(MOUTH, 0.5)
	b.m2 = 1.0
	M.blob(b, J + Vector3(0, 0.12, -3.5), Vector3(1.25, 0.22, 3.0), Basis.IDENTITY, 14, 6)
	b.raw(Color(0.45, 0.1, 0.08), 0.4)
	M.blob(b, J + Vector3(0, 0.3, -2.8), Vector3(0.7, 0.24, 2.2), Basis.IDENTITY, 12, 6)
	b.m2 = 0.0
	# ---- arms
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var S: Vector3 = g["Shoulder" + side]
		var E: Vector3 = g["Elbow" + side]
		var W: Vector3 = g["Hand" + side]
		b.use("scale")
		b.raw(FLANK, 0.55)
		M.tube(b, PackedVector3Array([S + Vector3(0, 1.0, 0.3), S, (S + E) * 0.5 + Vector3(0, 0, 0.2), E, (E + W) * 0.5, W, W + Vector3(0, -0.6, -0.3)]),
			PackedVector3Array([Vector3(1.6, 1.6, 1.6), Vector3(1.95, 1.95, 1.95), Vector3(1.75, 1.8, 1.7), Vector3(1.35, 1.35, 1.4), Vector3(1.45, 1.45, 1.4), Vector3(1.05, 1.05, 1.05), Vector3(0.95, 0.95, 0.95)]),
			Vector3.FORWARD, 18, 3, 2.0, [PackedVector3Array([S + Vector3(0, 1.0, 0.3), S, E, W]), PackedInt32Array([bi["Shoulder" + side], bi["Shoulder" + side], bi["Elbow" + side], bi["Hand" + side]])], 1.3)
		b.rigid(bi["Shoulder" + side])
		M.blob(b, S + Vector3(sx * 0.3, 0.2, 0.0), Vector3(2.1, 2.3, 2.2), Basis.IDENTITY, 16, 8)
		b.rigid(bi["Hand" + side])
		M.blob(b, W + Vector3(0, -0.6, -0.4), Vector3(1.0, 0.8, 0.95), Basis.IDENTITY, 12, 6)
		for k in 3:
			var fx := (k - 1) * 0.6
			var f0 := W + Vector3(fx, -0.4, -0.3)
			var f1 := W + Vector3(fx * 1.3, -1.4, -0.9)
			var f2 := W + Vector3(fx * 1.5, -2.1, -1.3)
			b.use("scale")
			b.raw(FLANK, 0.55)
			M.tube(b, PackedVector3Array([f0, f1, f2]), PackedVector3Array([Vector3(0.48, 0.48, 0.48), Vector3(0.42, 0.42, 0.42), Vector3(0.36, 0.36, 0.36)]), Vector3.FORWARD, 8, 2)
			b.use("horn")
			b.raw(CLAW, 0.4)
			M.horn(b, PackedVector3Array([f2, W + Vector3(fx * 1.6, -2.8, -1.6), W + Vector3(fx * 1.6, -3.4, -1.2)]), 0.32, 0.03, 7)
	# ---- legs
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var Hj: Vector3 = g["Leg" + side]
		var Kn: Vector3 = g["Knee" + side]
		var A: Vector3 = g["Foot" + side]
		b.use("scale")
		b.raw(FLANK, 0.55)
		var leg_paint := func(_f: float, _p: Vector3, o: Vector3) -> Color:
			return FLANK.lerp(BACK, smoothstep(0.3, 0.9, o.dot(Vector3(sx, 0.6, 0.2).normalized()))).lerp(BELLY, smoothstep(0.4, 0.9, o.dot(Vector3(-sx, 0, -0.3).normalized())) * 0.6)
		M.tube(b, PackedVector3Array([Hj + Vector3(0, 1.8, 0.3), Hj, Hj + Vector3(0, -3.0, -0.6), Kn, Kn + Vector3(0, -2.7, 0.75), A + Vector3(0, 0.3, 0), A + Vector3(0, -0.2, 0)]),
			PackedVector3Array([Vector3(3.0, 3.0, 3.0), Vector3(3.5, 3.6, 3.6), Vector3(3.1, 3.2, 3.2), Vector3(2.2, 2.2, 2.3), Vector3(1.85, 1.8, 2.0), Vector3(1.35, 1.3, 1.4), Vector3(1.3, 1.25, 1.3)]),
			Vector3.FORWARD, 26, 3, 2.0, [PackedVector3Array([Hj + Vector3(0, 1.8, 0.3), Hj, Kn, A]), PackedInt32Array([bi["Leg" + side], bi["Leg" + side], bi["Knee" + side], bi["Foot" + side]])], 1.8,
			0.0, 0.0, leg_paint)
		b.rigid(bi["Leg" + side])
		b.raw(FLANK.lerp(BACK, 0.4), 0.55)
		M.blob(b, Hj + Vector3(sx * 0.5, -1.2, 0.5), Vector3(3.0, 3.7, 3.4), Basis(Vector3.RIGHT, 0.2), 18, 9)
		# foot: heel pad, three big toes with claws, a dewclaw
		b.rigid(bi["Foot" + side])
		b.raw(FLANK, 0.6)
		M.blob(b, A + Vector3(0, -0.3, 0.3), Vector3(1.5, 0.75, 1.8), Basis.IDENTITY, 14, 7)
		for k in 3:
			var d := Vector3(sx * (k - 1) * 0.38, 0, -1).normalized()
			var t0 := A + Vector3(sx * (k - 1) * 0.5, -0.25, -0.6)
			var t1 := A + d * 2.0 + Vector3(sx * (k - 1) * 0.3, -0.45, 0)
			var t2 := A + d * 3.4 + Vector3(sx * (k - 1) * 0.3, -0.55, 0)
			b.use("scale")
			b.raw(FLANK, 0.6)
			M.tube(b, PackedVector3Array([t0, t1, t2]), PackedVector3Array([Vector3(0.78, 0.7, 0.6), Vector3(0.62, 0.55, 0.5), Vector3(0.48, 0.45, 0.42)]), Vector3.UP, 9, 2)
			b.use("horn")
			b.raw(CLAW, 0.4)
			M.horn(b, PackedVector3Array([t2, t2 + d * 0.8 + Vector3(0, 0.05, 0), t2 + d * 1.35 + Vector3(0, -0.45, 0)]), 0.4, 0.04, 7)
		M.horn(b, PackedVector3Array([A + Vector3(-sx * 0.8, -0.2, 0.9), A + Vector3(-sx * 1.0, -0.4, 1.6), A + Vector3(-sx * 1.0, -0.75, 1.9)]), 0.3, 0.03, 6)
	var sk := M.skin_mesh(root, "lizard", b, bones)
	sk.name = "Skeleton"
	# ---- the game's nodes
	M.mark(root, "CamTarget", bi["Chest"], g["Chest"], g["Chest"] + Vector3(0, 3.0, 0.5))
	M.mark(root, "Mouth", bi["Head"], H, H + Vector3(0, -0.45, -7.5))
	M.hit(root, "Head", bi["Head"], H, H + Vector3(0, 0.3, 0.6), H + Vector3(0, -0.2, -6.4), 2.2)
	M.hit(root, "Neck", bi["Neck1"], g["Neck1"], g["Neck1"], g["Neck2"] + Vector3(0, 0.8, -0.5), 2.9)
	M.hit(root, "Chest", bi["Chest"], g["Chest"], Vector3(0, 18.6, -3.8), Vector3(0, 22.0, -6.8), 4.3)
	M.hit(root, "Belly", bi["Hips"], g["Hips"], Vector3(0, 13.0, 0.8), Vector3(0, 17.0, -2.4), 4.6)
	M.hit(root, "TailA", bi["Tail1"], g["Tail1"], g["Tail1"], g["Tail2"], 3.6)
	M.hit(root, "TailB", bi["Tail2"], g["Tail2"], g["Tail2"], g["Tail3"], 2.9)
	M.hit(root, "TailC", bi["Tail3"], g["Tail3"], g["Tail3"], g["Tail4"], 2.1)
	M.hit(root, "TailD", bi["Tail4"], g["Tail4"], g["Tail4"], g["Tail6"], 1.5)
	for side: String in ["L", "R"]:
		M.hit(root, "Thigh" + side, bi["Leg" + side], g["Leg" + side], g["Leg" + side], g["Knee" + side], 3.1)
		M.hit(root, "Shin" + side, bi["Knee" + side], g["Knee" + side], g["Knee" + side], g["Foot" + side], 2.0)
	# the spike band: front half over the chest and neck, back half over the hips
	var sf0: Vector3 = (spikes[2] as Array)[1]
	var sf1: Vector3 = (spikes[7] as Array)[1]
	var sb0: Vector3 = (spikes[8] as Array)[1]
	var sb1: Vector3 = (spikes[16] as Array)[1]
	M.hit(root, "SpikesF", bi["Chest"], g["Chest"], sf0, sf1, 2.3, true)
	M.hit(root, "SpikesB", bi["Hips"], g["Hips"], sb0, sb1, 2.3, true)
	return root


static func bind(a: Dictionary) -> void:
	a["limbs"] = [
		M.limb(a, "ShoulderL", "ElbowL", "HandL", "hl", "pl", "hal", Vector3(0, 0, 1), false),
		M.limb(a, "ShoulderR", "ElbowR", "HandR", "hr", "pr", "har", Vector3(0, 0, 1), false),
		M.limb(a, "LegL", "KneeL", "FootL", "fl", "kl", "ftl", Vector3(0, 0, -1), true),
		M.limb(a, "LegR", "KneeR", "FootR", "fr", "kr", "ftr", Vector3(0, 0, -1), true)]
	a["body"] = [["Root", "root", "rootr"], ["Hips", "hips", "hipsr"], ["Spine", "", "spine"], ["Chest", "", "chest"],
		["Neck1", "", "neck1"], ["Neck2", "", "neck2"], ["Head", "", "head"]]
	var bi: Dictionary = a["bi"]
	a["tailb"] = [bi["Tail1"], bi["Tail2"], bi["Tail3"], bi["Tail4"], bi["Tail5"], bi["Tail6"]]


static func _zero6() -> PackedVector3Array:
	var t := PackedVector3Array()
	t.resize(6)
	return t


static func _stand() -> Dictionary:
	return {"root": Vector3.ZERO, "rootr": Vector3.ZERO, "hips": Vector3(0, 12.6, 1.0), "hipsr": Vector3.ZERO, "spine": Vector3.ZERO,
		"chest": Vector3.ZERO, "neck1": Vector3.ZERO, "neck2": Vector3.ZERO, "head": Vector3.ZERO, "jaw": 0.0,
		"hl": Vector3(-3.8, 12.2, -10.0), "hr": Vector3(3.8, 12.2, -10.0), "pl": Vector3(-0.3, 0, 1), "pr": Vector3(0.3, 0, 1),
		"fl": Vector3(-3.4, 1.0, 0.8), "fr": Vector3(3.4, 1.0, 0.8), "kl": Vector3(-0.2, 0, -1), "kr": Vector3(0.2, 0, -1),
		"hal": Vector3.ZERO, "har": Vector3.ZERO, "ftl": 0.0, "ftr": 0.0, "tail": _zero6(), "flare": 0.0, "heat": 0.0}


static func _loco(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> Dictionary:
	var spd := absf(float(c["speed"]))
	a["mv"] = move_toward(a["mv"], clampf(maxf(spd, absf(float(c["turn"])) * 8.0) / 1.5, 0.0, 1.0), dt * 1.6)
	a["run"] = move_toward(a["run"], smoothstep(5.0, 7.5, spd), dt * 1.2)
	var mv: float = a["mv"]
	var run: float = a["run"]
	var rs := 1.0 + 0.15 * float(c["rage"])
	var f := lerpf(0.45, 0.6, run) * rs
	var S := spd / f
	var duty := lerpf(0.62, 0.45, run)
	var lp := M.walk(a, c, dt, f * (0.6 + 0.4 * mv), [0.0, 0.5], ev)
	var ph: float = a["ph"]
	var clock: float = c["clock"]
	var breathe := sin(clock * 1.1)
	var sw := sin(TAU * ph)
	var bob := -0.5 * mv * (0.5 + 0.5 * cos(2.0 * TAU * (ph - 0.08))) * (1.0 + 0.5 * run)
	var P := _stand()
	P["hips"] = Vector3(-0.75 * mv * sw, 12.6 + bob + 0.06 * breathe, 1.0)
	P["hipsr"] = Vector3(0.03 * mv * cos(2.0 * TAU * ph) - 0.06 * run, 0.07 * mv * sw + float(c["turn"]) * 0.12, 0.05 * mv * sw)
	P["spine"] = Vector3(-0.02 * run, -0.04 * mv * sw, -0.03 * mv * sw)
	P["chest"] = Vector3(0.025 * breathe, -0.03 * mv * sw, -0.025 * mv * sw - float(c["turn"]) * 0.05)
	P["neck1"] = Vector3(0.05 * sin(clock * 0.3) + 0.04 * run, 0.12 * sin(clock * 0.21) * (1.0 - mv) + 0.05 * mv * sw, 0.0)
	P["neck2"] = Vector3(0.03 * sin(clock * 0.41), 0.08 * sin(clock * 0.27 + 1.0) * (1.0 - mv), 0.0)
	P["head"] = Vector3(-bob * 0.04 + 0.04 * sin(clock * 0.5), 0.06 * sin(clock * 0.33 + 2.0) * (1.0 - mv), 0.0)
	P["jaw"] = 0.03 + 0.02 * breathe
	var tail := PackedVector3Array()
	for i in 6:
		tail.append(Vector3(0.03 * sin(clock * 0.6 - 0.4 * i) + 0.04 * mv * cos(2.0 * TAU * ph - 0.6 * i),
			0.09 * mv * sin(TAU * ph - 0.7 * i) + 0.06 * sin(clock * 0.45 - 0.5 * i) * (1.0 - 0.5 * mv), 0.0))
	P["tail"] = tail
	var neutral := [Vector3(-3.4, 1.0, 0.8), Vector3(3.4, 1.0, 0.8)]
	var keys := ["fl", "fr"]
	for i in 2:
		P[keys[i]] = M.gait(neutral[i], lp[i], duty, S, lerpf(2.2, 3.0, run) * mv)
		var u := clampf((lp[i] - duty) / (1.0 - duty), 0.0, 1.0)
		P["ftl" if i == 0 else "ftr"] = -0.35 * sin(PI * u) * mv
	P["hl"] = Vector3(-3.8, 12.2 + 0.3 * sw * mv, -10.0 + 0.8 * mv * sw)
	P["hr"] = Vector3(3.8, 12.2 - 0.3 * sw * mv, -10.0 - 0.8 * mv * sw)
	return P


## The tail whip: 0 -> +1 during the wind-up, +1 -> -1 across w (0 at w), back to 0 by the end.
static func _whip(tt: float, w: float, L: float) -> float:
	var s0 := maxf(w - 0.18, 0.05)
	if tt < s0:
		return smoothstep(0.0, s0, tt)
	if tt < w + 0.18:
		var u := (tt - s0) / (w + 0.18 - s0)
		return 1.0 - 2.0 * (u * u * (3.0 - 2.0 * u))
	return -1.0 + smoothstep(w + 0.18, L, tt)


static func _action(a: Dictionary, c: Dictionary, P0: Dictionary) -> Dictionary:
	var act: String = c["act"]
	var t: float = c["t"]
	var w: float = c["wind"]
	var L: float = c["len"]
	match act:
		"breath":
			var hold_end := minf(w + float(c["time"]), L - 0.45)
			var rear := M.over(P0, {"hips": Vector3(0, 12.9, 1.4), "hipsr": Vector3(0.12, 0, 0), "spine": Vector3(0.12, 0, 0), "chest": Vector3(0.15, 0, 0),
				"neck1": Vector3(0.25, 0, 0), "neck2": Vector3(0.2, 0, 0), "head": Vector3(0.3, 0, 0), "jaw": 0.25,
				"hl": Vector3(-4.6, 15.0, -9.0), "hr": Vector3(4.6, 15.0, -9.0), "heat": 0.6, "flare": 0.8})
			var blast := M.over(P0, {"hips": Vector3(0, 12.4, 0.6), "hipsr": Vector3(-0.05, 0, 0), "spine": Vector3(-0.03, 0, 0), "chest": Vector3(-0.08, 0, 0),
				"neck1": Vector3(-0.1, 0, 0), "neck2": Vector3(-0.04, 0, 0), "head": Vector3(-0.03, 0, 0), "jaw": 0.85, "heat": 1.0, "flare": 0.5,
				"hl": Vector3(-4.2, 13.0, -10.5), "hr": Vector3(4.2, 13.0, -10.5)})
			var close := M.over(P0, {"jaw": 0.12, "heat": 0.25})
			var P := M.keys([[0.0, P0], [0.8 * w, rear], [w, blast, 1], [maxf(hold_end, w + 0.05), blast], [maxf(hold_end, w + 0.05) + 0.4, close], [L, P0]], t)
			if t > w and t < hold_end:
				P["neck2"] = (P["neck2"] as Vector3) + Vector3(0, 0.12 * sin(TAU * (t - w) / 2.4), 0)
				P["head"] = (P["head"] as Vector3) + Vector3(0, 0.14 * sin(TAU * (t - w) / 2.4), 0)
			return P
		"tail":
			var W := _whip(t, w, L)
			var Wv := PackedFloat32Array()
			for i in 6:
				Wv.append(_whip(t - 0.06 * (i + 1), w, L))
			var P := P0.duplicate()
			P["hipsr"] = (P0["hipsr"] as Vector3) + Vector3(0.0, -0.42 * W, 0.04 * W)
			P["spine"] = (P0["spine"] as Vector3) + Vector3(0.0, -0.08 * W, 0.0)
			P["chest"] = (P0["chest"] as Vector3) + Vector3(0.0, -0.06 * W, 0.0)
			P["neck1"] = (P0["neck1"] as Vector3) + Vector3(0.0, 0.22 * W, 0.0)
			P["neck2"] = (P0["neck2"] as Vector3) + Vector3(0.0, 0.12 * W, 0.0)
			P["jaw"] = 0.3 * absf(W)
			var tl := PackedVector3Array()
			for i in 6:
				tl.append(Vector3(-0.04 * absf(Wv[i]), 0.34 * Wv[i], 0.0))
			P["tail"] = tl
			return P
		"stomp":
			var lift := M.over(P0, {"hips": Vector3(-1.2, 12.9, 1.3), "hipsr": Vector3(0.15, 0, -0.06), "chest": Vector3(0.1, 0, 0),
				"neck1": Vector3(0.12, 0, 0), "head": Vector3(0.05, 0, 0), "fr": Vector3(3.2, 8.5, -3.2), "kr": Vector3(0.2, 0.3, -1),
				"hl": Vector3(-6.5, 17.0, -9.0), "hr": Vector3(6.5, 17.0, -9.0), "jaw": 0.3, "ftr": 0.3})
			var lt: PackedVector3Array = _zero6()
			for i in 6:
				lt[i] = Vector3(-0.05, 0.0, 0.0)
			lift["tail"] = lt
			var slam := M.over(P0, {"hips": Vector3(0.2, 11.4, 0.4), "hipsr": Vector3(-0.12, 0, 0.03), "chest": Vector3(-0.12, 0, 0),
				"neck1": Vector3(-0.1, 0, 0), "head": Vector3(-0.1, 0, 0), "fr": Vector3(3.4, 1.0, -3.5), "jaw": 0.55,
				"hl": Vector3(-4.5, 11.5, -10.5), "hr": Vector3(4.5, 11.5, -10.5)})
			return M.keys([[0.0, P0], [0.75 * w, lift], [0.95 * w, lift], [w, slam, 1], [w + 0.4, slam], [L, P0]], t)
		"roar":
			var inhale := M.over(P0, {"chest": Vector3(0.08, 0, 0), "neck1": Vector3(0.1, 0, 0), "head": Vector3(0.05, 0, 0), "jaw": 0.12, "hips": Vector3(0, 12.9, 1.2)})
			var roar := M.over(P0, {"hips": Vector3(0, 13.3, 1.4), "hipsr": Vector3(0.2, 0, 0), "spine": Vector3(0.15, 0, 0), "chest": Vector3(0.15, 0, 0),
				"neck1": Vector3(0.45, 0, 0), "neck2": Vector3(0.35, 0, 0), "head": Vector3(0.35, 0, 0), "jaw": 0.95,
				"hl": Vector3(-9.0, 19.0, -8.0), "hr": Vector3(9.0, 19.0, -8.0), "pl": Vector3(-0.3, -1, 0.5), "pr": Vector3(0.3, -1, 0.5), "flare": 1.2, "heat": 0.5})
			var rt: PackedVector3Array = _zero6()
			for i in 6:
				rt[i] = Vector3(-0.05, 0.0, 0.0)
			roar["tail"] = rt
			var P := M.keys([[0.0, P0], [0.6, inhale], [w, roar, 2], [L - 0.5, roar], [L, P0]], t)
			if t > w and t < L - 0.5:
				P["head"] = (P["head"] as Vector3) + Vector3(0.03 * sin(t * 11.0), 0.08 * sin(t * 7.0), 0.05 * sin(t * 13.0))
			return P
	return P0


## Dies: staggers, then rolls onto its right side (the body turns about the hips, which come down to the ground).
static func _dead(c: Dictionary, P0: Dictionary) -> Dictionary:
	var stagger := M.over(P0, {"hips": Vector3(-0.8, 11.5, 1.2), "hipsr": Vector3(-0.1, 0.1, 0.15), "neck1": Vector3(-0.2, 0, 0), "head": Vector3(-0.3, 0, 0),
		"jaw": 0.4, "fl": Vector3(-4.2, 1.0, 1.5), "fr": Vector3(3.0, 1.0, -0.5)})
	var down := M.over(stagger, {"rootr": Vector3(0, 0, -1.42), "hips": Vector3(0, 13.0, 1.0), "hipsr": Vector3.ZERO, "spine": Vector3(0.05, 0, 0),
		"neck1": Vector3(-0.15, 0.1, 0), "neck2": Vector3(-0.1, 0.1, 0), "head": Vector3(-0.1, 0.2, 0), "jaw": 0.45,
		"fl": Vector3(-3.6, 2.0, -0.5), "fr": Vector3(3.6, 2.5, -1.0), "hl": Vector3(-3.0, 13.0, -10.5), "hr": Vector3(4.0, 13.5, -10.0)})
	var dt2: PackedVector3Array = _zero6()
	for i in 6:
		dt2[i] = Vector3(0.0, 0.06, 0.0)
	down["tail"] = dt2
	var bounce := M.over(down, {"rootr": Vector3(0, 0, -1.34)})
	var P := M.keys([[0.0, P0], [0.8, stagger], [2.2, down, 1], [2.45, bounce, 2], [3.0, down]], float(c["dead_t"]))
	# turn about the hips, letting them down to the ground (its flank is ~4.8 m wide)
	var rr: Vector3 = P["rootr"]
	var s := clampf(-rr.z / 1.42, 0.0, 1.1)
	var R := Basis.from_euler(rr)
	var pivot := Vector3(0, 13.0, 1.0)
	P["root"] = pivot - R * pivot + Vector3(0, -8.0 * minf(s, 1.0), 0)
	return P


static func pose(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> void:
	var P := _loco(a, c, dt, ev)
	if float(c["aw"]) > 0.0:
		P = M.mix(P, _action(a, c, P), float(c["aw"]))
	var lk := 1.0
	if c["act"] == "roar":
		lk = 1.0 - float(c["aw"])
	elif c["act"] == "breath":
		lk = 1.0 + 0.5 * float(c["aw"])
	M.look(P, c, "neck2", "head", lk)
	M.flinch(P, c, "chest", "head")
	if c["dead"]:
		P = _dead(c, P)
		if float(c["dead_t"]) >= 2.2 and not a["fell"]:
			a["fell"] = true
			ev.append("step")
	else:
		a["fell"] = false
	a["flare"] = float(P.get("flare", 0.0))
	a["heat"] = float(P.get("heat", 0.0))
	a["mouth_tilt"] = float(P["jaw"]) * 0.5
	M.body(a, P, a["body"])
	var tb: Array = a["tailb"]
	var rest: Array[Vector3] = a["rest"]
	var tail: PackedVector3Array = P["tail"]
	# keep the tail off the ground when the hips come down (negative x lifts the tail)
	var lift := -0.09 * clampf(12.6 - (P["hips"] as Vector3).y, -0.5, 2.0) if not c["dead"] else 0.0
	for i in 6:
		var e := tail[i]
		if i == 0:
			e.x += lift
		elif i == 2:
			e.x -= lift * 0.5
		M.pose_bone(a, tb[i], rest[tb[i]], Quaternion.from_euler(e))
	M.jaw(a, "Jaw", float(P["jaw"]))
	M.limbs(a, P)
