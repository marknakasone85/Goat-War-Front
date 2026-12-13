extends RefCounted
## Thunderback, the giant ape (models_monster.gd loads this file; see its header for the API and how to add a monster).
## ~24 m tall standing, ~16 m on its knuckles. Charcoal fur (fur shader: strands + rim sheen), a silver-grey back, and a
## glowing orange zig-zag scar across the chest: the weak spot (Hit_Scar, reachable from the front).
## Skeleton (rest = standing upright, arms hanging; rest rotations identity):
##   Root > Hips > Spine > Chest > Neck > Head > Jaw;  Chest > ShoulderL/R > ElbowL/R > HandL/R;  Hips > LegL/R > KneeL/R > FootL/R
## One skinned mesh: torso rings (_pt: a surface function, also used to lay the scar on the chest), tube arms and
## legs (M.tube with chain skinning), blob head / hands / feet, fur tufts (cones), the scar (M.ribbon, glow).
## Animation: poses are Dictionaries (see _stand()): root/rootr, hips/hipsr, spine, chest, neck, head (euler), jaw
## (open angle), hl/hr wrist targets + pl/pr elbow poles, fl/fr ankle targets + kl/kr knee poles (root space), hal/har
## hand euler, ftl/ftr foot pitch, flare (extra glow). _loco(): knuckle-walk (lateral sequence) / gallop with feet
## planted by M.gait(); _action(): keyframes per attack; _dead(): slumps forward, face down. pose() mixes them and
## lets M.body() + M.limbs() set the bones.
## Actions (t = seconds since start, w = wind): swat (right arm raised high and out, sweeps across in front at w),
## pound (stands, both fists high overhead, slams the ground at w), throw (grabs a boulder at 0.3w, raises it behind
## its head, throws at w = "release"), leap (crouch during w, tucked pounce while st.air, knuckle landing),
## roar (stands, beats its chest until w ("beat" events), then roars with arms wide).

const M := preload("res://scripts/battle/models_monster.gd")

const APE_BONES := [
	["Root", -1, Vector3.ZERO],
	["Hips", 0, Vector3(0, 9.0, 0.6)],
	["Spine", 1, Vector3(0, 2.6, 0.0)],
	["Chest", 2, Vector3(0, 3.2, -0.2)],
	["Neck", 3, Vector3(0, 3.6, -0.8)],
	["Head", 4, Vector3(0, 1.5, -1.3)],
	["Jaw", 5, Vector3(0, -0.5, -0.6)],
	["ShoulderL", 3, Vector3(-4.3, 2.7, 0.2)],
	["ElbowL", 7, Vector3(0, -7.0, 0)],
	["HandL", 8, Vector3(0, -6.6, 0)],
	["ShoulderR", 3, Vector3(4.3, 2.7, 0.2)],
	["ElbowR", 10, Vector3(0, -7.0, 0)],
	["HandR", 11, Vector3(0, -6.6, 0)],
	["LegL", 1, Vector3(-2.3, -0.5, 0.2)],
	["KneeL", 13, Vector3(0, -4.0, 0)],
	["FootL", 14, Vector3(0, -3.6, 0)],
	["LegR", 1, Vector3(2.3, -0.5, 0.2)],
	["KneeR", 16, Vector3(0, -4.0, 0)],
	["FootR", 17, Vector3(0, -3.6, 0)],
]
## Torso rings: y, half-width, front depth, back depth, centre z, chest muscles.
const APE_TORSO := [
	[6.7, 1.0, 0.9, 0.9, 0.95, 0.0],
	[7.2, 2.4, 1.9, 2.1, 0.85, 0.0],
	[8.3, 3.4, 2.7, 2.8, 0.7, 0.0],
	[9.8, 3.7, 3.1, 2.9, 0.6, 0.0],
	[11.2, 3.8, 3.45, 2.8, 0.45, 0.0],
	[12.6, 4.0, 3.4, 2.9, 0.35, 0.05],
	[14.0, 4.5, 3.3, 3.1, 0.35, 0.12],
	[15.5, 4.9, 3.25, 3.4, 0.45, 0.17],
	[16.9, 5.0, 3.0, 3.75, 0.6, 0.12],
	[18.2, 4.3, 2.5, 3.8, 0.85, 0.0],
	[19.3, 2.9, 1.9, 3.0, 0.6, 0.0],
	[20.2, 2.0, 1.5, 2.1, 0.0, 0.0],
]
const APE_FUR := Color(0.2, 0.19, 0.19)
const APE_SILVER := Color(0.4, 0.4, 0.42)
const APE_SKIN := Color(0.19, 0.16, 0.15)
const SCAR_CORE := Color(1.0, 0.88, 0.5)
const SCAR_EDGE := Color(1.0, 0.3, 0.05)


## Torso row at height y (rows interpolated with Catmull-Rom between the table entries).
static func _row(y: float) -> Array:
	var rows := APE_TORSO
	var n := rows.size()
	var k := 0
	while k < n - 2 and y > float(rows[k + 1][0]):
		k += 1
	var r0: Array = rows[maxi(k - 1, 0)]
	var r1: Array = rows[k]
	var r2: Array = rows[k + 1]
	var r3: Array = rows[mini(k + 2, n - 1)]
	var t := clampf((y - float(r1[0])) / (float(r2[0]) - float(r1[0])), 0.0, 1.0)
	var out := [y]
	for i in range(1, 6):
		var v := M.cr(Vector3(float(r0[i]), 0, 0), Vector3(float(r1[i]), 0, 0), Vector3(float(r2[i]), 0, 0), Vector3(float(r3[i]), 0, 0), t).x
		out.append(v)
	return out


## A point on the torso surface at height y, angle th (0 = +X, PI/2 = front).
static func _pt(y: float, th: float) -> Vector3:
	var r := _row(y)
	var co := cos(th)
	var si := sin(th)
	var e := 2.0 / 2.4
	var x := signf(co) * pow(absf(co), e) * float(r[1])
	var zz := signf(si) * pow(absf(si), e)
	var bump := 0.0
	var pec: float = r[5]
	if si > 0.0:
		var d1 := wrapf(th - (PI * 0.5 - 0.62), -PI, PI)
		var d2 := wrapf(th - (PI * 0.5 + 0.62), -PI, PI)
		var d0 := wrapf(th - PI * 0.5, -PI, PI)
		bump = pec * (exp(-pow(d1 / 0.42, 2.0)) + exp(-pow(d2 / 0.42, 2.0))) - pec * 0.45 * exp(-pow(d0 / 0.16, 2.0))
	var z := float(r[4]) - zz * (float(r[2]) if si > 0.0 else float(r[3])) * (1.0 + bump)
	return Vector3(x, y, z)


static func _nrm(y: float, th: float) -> Vector3:
	var du := _pt(y, th + 0.01) - _pt(y, th - 0.01)
	var dv := _pt(y + 0.05, th) - _pt(y - 0.05, th)
	var n := du.cross(dv).normalized()
	var p := _pt(y, th)
	var r := _row(y)
	if n.dot(p - Vector3(0, y, float(r[4]))) < 0.0:
		n = -n
	return n


static func build_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "ape"
	var bones := M.bones(APE_BONES)
	var g := M.gpos(bones)
	var bi := M.bidx(bones)
	var b := M.SB.new()
	b.skinned = true
	b.dirt = 0.0
	# ---- torso: rings from the seat to the neck, skinned along the spine
	var tchain := [PackedVector3Array([Vector3(0, 6.7, 0.9), g["Hips"], g["Spine"], g["Chest"], g["Neck"], g["Head"]]),
		PackedInt32Array([bi["Hips"], bi["Hips"], bi["Spine"], bi["Chest"], bi["Neck"], bi["Head"]])]
	b.use("fur")
	b.paint(1.0, 0.86)
	var rings := []
	b.clear_maps()
	var NT := 56
	var ys := PackedFloat32Array()
	var y := 6.7
	while y < 20.2:
		ys.append(y)
		y += 0.36 if y > 7.5 else 0.18
	ys.append(20.2)
	for yy in ys:
		var ring := PackedVector3Array()
		var row := _row(yy)
		var w := M.chain_w(tchain[0], tchain[1], Vector3(0, yy, float(row[4])), 1.7)
		for i in NT:
			var th := TAU * i / NT
			var p := _pt(yy, th)
			ring.append(p)
			b.pskin[p] = w
			var back := smoothstep(0.1, 0.6, -sin(th)) * smoothstep(10.8, 12.6, yy) * (1.0 - smoothstep(18.9, 19.9, yy))
			back *= smoothstep(0.25, 0.55, back * (0.75 + 0.5 * sin(p.x * 1.3 + yy * 0.7) * sin(yy * 1.1 - p.z * 0.9)))
			var chest := smoothstep(0.3, 0.8, sin(th)) * smoothstep(12.0, 14.0, yy) * (1.0 - smoothstep(17.0, 18.5, yy))
			var cc := APE_FUR.lerp(APE_SILVER, back * 0.8).lerp(Color(0.17, 0.15, 0.14), chest * 0.6)
			b.pcol[p] = cc
		rings.append(ring)
	b.loft(rings, true, true, true)
	b.clear_maps()
	# glutes and the hump of the shoulders
	b.col = APE_FUR
	for sx: float in [-1.0, 1.0]:
		b.fixed = [bi["Hips"], bi["Hips"], 0.0]
		M.blob(b, Vector3(sx * 1.9, 8.6, 1.7), Vector3(2.4, 2.4, 2.1))
	# ---- the glowing scar across the chest (from the right shoulder down to the left ribs), zig-zag like lightning
	var spts := PackedVector3Array()
	var snrm := PackedVector3Array()
	var swid := PackedFloat32Array()
	var sw := []
	var NS := 19
	for i in NS:
		var f := float(i) / (NS - 1)
		var th := lerpf(PI * 0.5 - 0.78, PI * 0.5 + 0.86, f)
		var yy := lerpf(17.3, 12.4, f)
		var jag := (0.075 if i % 2 == 0 else -0.075) * (1.0 - absf(f - 0.5) * 0.8)
		th += jag
		yy -= jag * 3.0
		var p := _pt(yy, th)
		spts.append(p)
		snrm.append(_nrm(yy, th))
		swid.append(lerpf(0.5, 1.45, sin(PI * f)))
		sw.append(M.chain_w(tchain[0], tchain[1], Vector3(0, yy, float(_row(yy)[4])), 1.7))
	b.use("skin")
	b.raw(Color(0.24, 0.2, 0.19), 0.7)
	var rim := PackedFloat32Array()
	for v in swid:
		rim.append(v + 1.0)
	M.ribbon(b, spts, snrm, rim, 0.12, Color(0.2, 0.16, 0.15), Color(0.28, 0.22, 0.2), sw)
	b.use("glow")
	b.raw(SCAR_EDGE, 0.4)
	M.ribbon(b, spts, snrm, swid, 0.34, SCAR_CORE, SCAR_EDGE, sw)
	# three short cracks branching off the scar
	for br: Array in [[0.3, 0.9, -1.0], [0.55, -0.8, 1.0], [0.78, 0.7, 1.0]]:
		var bp := PackedVector3Array()
		var bn := PackedVector3Array()
		var bw := PackedFloat32Array()
		var bws := []
		var f0: float = br[0]
		for j in 5:
			var f := f0 + float(br[2]) * 0.03 * j
			var th := lerpf(PI * 0.5 - 0.78, PI * 0.5 + 0.86, f) + float(br[1]) * 0.09 * j + (0.04 if j % 2 == 0 else -0.04)
			var yy := lerpf(17.3, 12.4, f) + float(br[1]) * 0.35 * j
			bp.append(_pt(yy, th))
			bn.append(_nrm(yy, th))
			bw.append(lerpf(0.55, 0.12, j / 4.0))
			bws.append(M.chain_w(tchain[0], tchain[1], Vector3(0, yy, float(_row(yy)[4])), 1.7))
		M.ribbon(b, bp, bn, bw, 0.22, SCAR_CORE, SCAR_EDGE, bws)
	# ---- arms
	b.use("fur")
	b.paint(1.0, 0.86)
	var tufts := []
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var S: Vector3 = g["Shoulder" + side]
		var E: Vector3 = g["Elbow" + side]
		var W: Vector3 = g["Hand" + side]
		b.col = APE_FUR
		var arm := M.tube(b, PackedVector3Array([S + Vector3(0, 1.3, 0), S, S + Vector3(0, -3.4, -0.15), E, E + Vector3(0, -2.2, -0.1), W + Vector3(0, 0.6, 0), W + Vector3(0, -0.5, 0)]),
			PackedVector3Array([Vector3(1.7, 1.7, 1.7), Vector3(2.45, 2.45, 2.45), Vector3(2.25, 2.45, 2.1), Vector3(1.8, 1.8, 1.95), Vector3(2.3, 2.35, 2.25), Vector3(1.5, 1.45, 1.45), Vector3(1.4, 1.3, 1.3)]),
			Vector3.FORWARD, 30, 4, 2.0, [PackedVector3Array([S + Vector3(0, 1.3, 0), S, E, W]), PackedInt32Array([bi["Shoulder" + side], bi["Shoulder" + side], bi["Elbow" + side], bi["Hand" + side]])], 1.9)
		b.fixed = [bi["Shoulder" + side], bi["Shoulder" + side], 0.0]
		M.blob(b, S + Vector3(sx * 0.3, 0.1, 0.1), Vector3(2.5, 2.75, 2.5), Basis.IDENTITY, 24, 12)
		# fur tufts: outer shoulder and upper arm, the back of the forearm, the elbow
		var nr: int = (arm["rings"] as Array).size()
		for tf: Array in [[0.24, Vector3(sx, 0.2, 0.3), 2.2], [0.4, Vector3(sx * 0.6, 0, 1), 2.4], [0.5, Vector3(0.2 * sx, -0.3, 1), 3.0],
				[0.62, Vector3(sx * 0.5, 0, 1), 2.4], [0.74, Vector3(sx, 0, 0.6), 2.2], [0.82, Vector3(sx * 0.3, 0, 1), 2.0]]:
			tufts.append([arm, int(float(tf[0]) * (nr - 1)), (tf[1] as Vector3).normalized(), float(tf[2])])
	# ---- legs
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var Hj: Vector3 = g["Leg" + side]
		var Kn: Vector3 = g["Knee" + side]
		var A: Vector3 = g["Foot" + side]
		b.col = APE_FUR
		var leg := M.tube(b, PackedVector3Array([Hj + Vector3(0, 1.0, 0), Hj, Hj + Vector3(0, -2.0, -0.1), Kn, Kn + Vector3(0, -1.6, 0.1), A + Vector3(0, 0.4, 0), A + Vector3(0, -0.2, 0)]),
			PackedVector3Array([Vector3(2.3, 2.3, 2.3), Vector3(2.7, 2.8, 2.8), Vector3(2.45, 2.5, 2.55), Vector3(1.9, 1.9, 2.0), Vector3(1.75, 1.7, 1.95), Vector3(1.35, 1.3, 1.35), Vector3(1.25, 1.2, 1.25)]),
			Vector3.FORWARD, 26, 3, 2.0, [PackedVector3Array([Hj + Vector3(0, 1.0, 0), Hj, Kn, A]), PackedInt32Array([bi["Leg" + side], bi["Leg" + side], bi["Knee" + side], bi["Foot" + side]])], 1.4)
		var nr: int = (leg["rings"] as Array).size()
		for tf: Array in [[0.3, Vector3(sx, 0, 0.3), 1.8], [0.45, Vector3(sx, 0, 0.8), 1.7], [0.7, Vector3(sx * 0.5, 0, 1), 1.5]]:
			tufts.append([leg, int(float(tf[0]) * (nr - 1)), (tf[1] as Vector3).normalized(), float(tf[2])])
	# fur tufts: cones from the surface, hanging down and back
	b.col = APE_FUR.darkened(0.1)
	for tf: Array in tufts:
		var tb: Dictionary = tf[0]
		var ri: int = tf[1]
		var ring: PackedVector3Array = tb["rings"][ri]
		var cen: Vector3 = tb["cent"][ri]
		var want: Vector3 = tf[2]
		var bestj := 0
		var bestd := -2.0
		for j in ring.size():
			var d := (ring[j] - cen).normalized().dot(want)
			if d > bestd:
				bestd = d
				bestj = j
		var p := ring[bestj]
		var nn := (p - cen).normalized()
		var w: Array = tb["w"][ri]
		b.fixed = w
		# a lock of hair: three thin strands hanging down along the surface
		var side_v := nn.cross(Vector3.DOWN).normalized()
		for k in 3:
			var o := side_v * (float(k) - 1.0) * 0.45
			var dir := (nn * 0.28 + Vector3.DOWN * 0.95 + Vector3.BACK * 0.15 + side_v * (float(k) - 1.0) * 0.12).normalized()
			M.cone(b, p - nn * 0.25 + o + Vector3(0, 0.3, 0), p + o + dir * float(tf[3]) * (1.0 - 0.15 * absf(k - 1.0)), 0.36, 5)
	# ---- head
	var H: Vector3 = g["Head"]
	var J: Vector3 = g["Jaw"]
	b.rigid(bi["Head"])
	b.use("fur")
	b.col = APE_FUR
	M.blob(b, H + Vector3(0, 1.0, 0.35), Vector3(2.05, 2.05, 2.3), Basis.IDENTITY, 22, 12)
	# a shaggy swept-back crest
	b.col = APE_FUR.lerp(APE_SILVER, 0.2)
	for i in 6:
		for sx: float in [-0.35, 0.35]:
			var p := H + Vector3(sx, 2.7 - i * 0.1, -0.4 + i * 0.6)
			M.cone(b, p, p + Vector3(sx * 0.6, 0.6 - i * 0.05, 1.6 + i * 0.12), 0.38, 5)
	b.col = APE_FUR
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.75, 0.25, -0.1), Vector3(0.95, 1.45, 1.4), Basis(Vector3.FORWARD, sx * 0.2), 14, 8)
		M.cone(b, H + Vector3(sx * 2.3, -0.3, 0.0), H + Vector3(sx * 2.9, -1.3, 0.5), 0.45, 6)
	b.use("skin")
	b.raw(APE_SKIN, 0.62)
	M.blob(b, H + Vector3(0, 0.45, -1.55), Vector3(1.7, 1.55, 1.05), Basis.IDENTITY, 20, 10)
	M.blob(b, H + Vector3(0, 1.28, -2.1), Vector3(1.9, 0.5, 0.72), Basis.IDENTITY, 20, 8)
	M.blob(b, H + Vector3(0, -0.22, -2.25), Vector3(1.38, 0.98, 1.02), Basis.IDENTITY, 20, 10)
	M.blob(b, H + Vector3(0, 0.38, -3.0), Vector3(0.78, 0.44, 0.38), Basis.IDENTITY, 14, 7)
	b.raw(Color(0.05, 0.04, 0.04), 0.7)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 0.3, 0.28, -3.33), Vector3(0.2, 0.13, 0.1), Basis.IDENTITY, 8, 4)
		b.raw(APE_SKIN.darkened(0.15), 0.62)
		M.blob(b, H + Vector3(sx * 2.05, 0.85, 0.4), Vector3(0.3, 0.55, 0.45), Basis.IDENTITY, 10, 6)
		b.raw(Color(0.05, 0.04, 0.04), 0.7)
	b.raw(Color(0.32, 0.08, 0.07), 0.55)
	M.blob(b, H + Vector3(0, -0.5, -2.2), Vector3(1.05, 0.3, 0.95), Basis.IDENTITY, 14, 6)
	b.use("horn")
	b.raw(Color(0.88, 0.84, 0.72), 0.35)
	for sx: float in [-1.0, 1.0]:
		M.cone(b, H + Vector3(sx * 0.62, -0.55, -2.78), H + Vector3(sx * 0.6, -1.25, -2.85), 0.17, 7)
	b.box(H + Vector3(0, -0.72, -2.95), Vector3(0.85, 0.22, 0.16))
	# eyes: deep amber under the brow
	b.raw(Color(0.78, 0.48, 0.12), 0.15, 0.0, 0.12)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 0.72, 0.84, -2.42), Vector3(0.33, 0.3, 0.3), Basis.IDENTITY, 12, 6)
		b.raw(Color(0.02, 0.02, 0.02), 0.1)
		M.blob(b, H + Vector3(sx * 0.72, 0.84, -2.66), Vector3(0.15, 0.15, 0.1), Basis.IDENTITY, 8, 4)
		b.raw(Color(0.78, 0.48, 0.12), 0.15, 0.0, 0.12)
	# jaw: chin, beard, the inside of the mouth, the lower fangs
	b.rigid(bi["Jaw"])
	b.use("skin")
	b.raw(APE_SKIN, 0.62)
	M.blob(b, J + Vector3(0, -0.6, -0.75), Vector3(1.3, 0.6, 1.2), Basis.IDENTITY, 18, 8)
	b.raw(Color(0.32, 0.08, 0.07), 0.55)
	b.m2 = 1.0
	M.blob(b, J + Vector3(0, -0.25, -0.75), Vector3(1.0, 0.32, 0.95), Basis.IDENTITY, 14, 6)
	b.m2 = 0.0
	b.use("fur")
	b.col = APE_FUR
	M.blob(b, J + Vector3(0, -0.95, -0.2), Vector3(1.45, 0.85, 1.25), Basis.IDENTITY, 16, 8)
	b.use("horn")
	b.raw(Color(0.88, 0.84, 0.72), 0.35)
	for sx: float in [-1.0, 1.0]:
		M.cone(b, J + Vector3(sx * 0.62, -0.3, -1.5), J + Vector3(sx * 0.6, 0.35, -1.55), 0.16, 7)
	# ---- hands: big knuckle fists
	for side: String in ["L", "R"]:
		var sx := -1.0 if side == "L" else 1.0
		var W: Vector3 = g["Hand" + side]
		b.rigid(bi["Hand" + side])
		b.use("skin")
		b.raw(APE_SKIN, 0.65)
		M.blob(b, W + Vector3(0, -1.2, -0.05), Vector3(1.42, 1.5, 1.1), Basis.IDENTITY, 18, 9)
		for i in 4:
			var fx := (-1.05 + 0.7 * i) * sx
			var fp := PackedVector3Array([W + Vector3(fx, -1.6, -0.85), W + Vector3(fx, -2.45, -0.6), W + Vector3(fx, -2.62, 0.05), W + Vector3(fx, -2.2, 0.6)])
			M.tube(b, fp, PackedVector3Array([Vector3(0.48, 0.48, 0.48), Vector3(0.47, 0.47, 0.47), Vector3(0.42, 0.42, 0.42), Vector3(0.36, 0.36, 0.36)]), Vector3.FORWARD, 9, 2, 2.0, [], 1.0, 0.25, 0.25)
		var inn := -sx
		M.tube(b, PackedVector3Array([W + Vector3(inn * 1.1, -0.6, -0.6), W + Vector3(inn * 1.35, -1.4, -1.0), W + Vector3(inn * 1.05, -2.0, -1.15)]),
			PackedVector3Array([Vector3(0.5, 0.5, 0.5), Vector3(0.45, 0.45, 0.45), Vector3(0.38, 0.38, 0.38)]), Vector3.FORWARD, 9, 2, 2.0, [], 1.0, 0.0, 0.3)
		# feet
		var A: Vector3 = g["Foot" + side]
		b.rigid(bi["Foot" + side])
		b.raw(APE_SKIN, 0.7)
		M.blob(b, A + Vector3(0, -0.36, -0.7), Vector3(1.38, 0.62, 2.15), Basis.IDENTITY, 18, 8)
		for i in 4:
			M.blob(b, A + Vector3(sx * (-0.25 + 0.42 * i) * 0.9, -0.62, -2.65), Vector3(0.34, 0.3, 0.55), Basis.IDENTITY, 10, 5)
		M.blob(b, A + Vector3(-sx * 1.2, -0.55, -1.7), Vector3(0.42, 0.36, 0.62), Basis(Vector3.UP, sx * 0.5), 10, 5)
		b.use("fur")
		b.col = APE_FUR
	var sk := M.skin_mesh(root, "ape", b, bones)
	sk.name = "Skeleton"
	# ---- the game's nodes
	var C: Vector3 = g["Chest"]
	M.mark(root, "CamTarget", bi["Chest"], C, Vector3(0, 17.8, 0.5))
	M.mark(root, "Mouth", bi["Head"], H, H + Vector3(0, -0.55, -3.3))
	var WR: Vector3 = g["HandR"]
	M.mark(root, "HandR", bi["HandR"], WR, WR + Vector3(0, -2.0, -2.3))
	M.hit(root, "Head", bi["Head"], H, H + Vector3(0, 0.6, -0.8), H + Vector3(0, 0.6, -0.8), 2.9)
	var s0 := spts[1] + snrm[1] * 0.45
	var s1 := spts[NS - 2] + snrm[NS - 2] * 0.45
	M.hit(root, "Scar", bi["Chest"], C, s0, s1, 1.7, true)
	M.hit(root, "Chest", bi["Chest"], C, Vector3(0, 13.6, 1.2), Vector3(0, 17.6, 1.2), 4.1)
	M.hit(root, "Belly", bi["Spine"], g["Spine"], Vector3(0, 9.2, 0.7), Vector3(0, 12.0, 0.5), 3.8)
	for side: String in ["L", "R"]:
		var S: Vector3 = g["Shoulder" + side]
		var E: Vector3 = g["Elbow" + side]
		var W: Vector3 = g["Hand" + side]
		M.hit(root, "ArmU" + side, bi["Shoulder" + side], S, S, E, 2.4)
		M.hit(root, "ArmL" + side, bi["Elbow" + side], E, E, W + Vector3(0, -1.8, 0), 2.1)
		M.hit(root, "Thigh" + side, bi["Leg" + side], g["Leg" + side], g["Leg" + side], g["Knee" + side], 2.5)
		M.hit(root, "Shin" + side, bi["Knee" + side], g["Knee" + side], g["Knee" + side], g["Foot" + side], 1.9)
	M.boulder(root, "ape", Color(0.5, 0.46, 0.4), 0.7)
	return root


static func bind(a: Dictionary) -> void:
	a["open_acts"] = ["leap"]
	a["limbs"] = [
		M.limb(a, "ShoulderL", "ElbowL", "HandL", "hl", "pl", "hal", Vector3(0, 0, 1), false),
		M.limb(a, "ShoulderR", "ElbowR", "HandR", "hr", "pr", "har", Vector3(0, 0, 1), false),
		M.limb(a, "LegL", "KneeL", "FootL", "fl", "kl", "ftl", Vector3(0, 0, -1), true),
		M.limb(a, "LegR", "KneeR", "FootR", "fr", "kr", "ftr", Vector3(0, 0, -1), true)]
	a["body"] = [["Root", "root", "rootr"], ["Hips", "hips", "hipsr"], ["Spine", "", "spine"], ["Chest", "", "chest"],
		["Neck", "", "neck"], ["Head", "", "head"]]


## Standing upright, arms hanging.
static func _stand() -> Dictionary:
	return {"root": Vector3.ZERO, "rootr": Vector3.ZERO, "hips": Vector3(0, 8.75, 0.6), "hipsr": Vector3(-0.06, 0, 0),
		"spine": Vector3(-0.04, 0, 0), "chest": Vector3(0.02, 0, 0), "neck": Vector3(0.05, 0, 0), "head": Vector3(0.02, 0, 0), "jaw": 0.0,
		"hl": Vector3(-5.6, 5.6, -1.2), "hr": Vector3(5.6, 5.6, -1.2), "pl": Vector3(-0.4, 0, 1), "pr": Vector3(0.4, 0, 1),
		"fl": Vector3(-2.6, 0.9, 0.7), "fr": Vector3(2.6, 0.9, 0.7), "kl": Vector3(-0.3, 0, -1), "kr": Vector3(0.3, 0, -1),
		"hal": Vector3.ZERO, "har": Vector3.ZERO, "ftl": 0.0, "ftr": 0.0, "flare": 0.0}


## On its knuckles (walking, running and standing still), feet planted by the gait.
static func _loco(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> Dictionary:
	var spd := absf(float(c["speed"]))
	a["mv"] = move_toward(a["mv"], clampf(maxf(spd, absf(float(c["turn"])) * 8.0) / 1.5, 0.0, 1.0), dt * 2.0)
	a["run"] = move_toward(a["run"], smoothstep(6.5, 9.5, spd), dt * 1.5)
	var mv: float = a["mv"]
	var run: float = a["run"]
	var rs := 1.0 + 0.15 * float(c["rage"])
	var f := lerpf(0.5, 0.95, run) * rs
	var S := spd / f
	var duty := lerpf(0.62, 0.4, run)
	var offs := [lerpf(0.25, 0.5, run), lerpf(0.75, 0.62, run), 0.0, lerpf(0.5, 0.1, run)]
	var lp := M.walk(a, c, dt, f * (0.6 + 0.4 * mv), offs, ev)
	var ph: float = a["ph"]
	var clock: float = c["clock"]
	var P := _stand()
	var breathe := sin(clock * 1.3)
	var bob := -0.28 * mv * (0.5 + 0.5 * cos(4.0 * TAU * ph)) * (1.0 - run) + 0.7 * run * sin(TAU * ph)
	P["hips"] = Vector3(0.0, 8.4 + bob + 0.05 * breathe, 0.4)
	P["hipsr"] = Vector3(-0.7 - 0.12 * run * sin(TAU * ph + 1.2) + 0.05 * run, 0.05 * mv * sin(TAU * ph) + float(c["turn"]) * 0.1, 0.035 * mv * sin(TAU * ph) * (1.0 - run))
	P["spine"] = Vector3(-0.12, 0.0, -0.02 * mv * sin(TAU * ph))
	P["chest"] = Vector3(-0.1 + 0.025 * breathe, -0.05 * mv * sin(TAU * ph), -0.03 * mv * sin(TAU * ph) - float(c["turn"]) * 0.06)
	P["neck"] = Vector3(0.45 + 0.04 * sin(clock * 0.37), 0.12 * sin(clock * 0.23) * (1.0 - mv), 0.0)
	P["head"] = Vector3(0.36 + 0.1 * run - bob * 0.04, 0.15 * sin(clock * 0.31 + 1.0) * (1.0 - mv), 0.0)
	P["jaw"] = 0.04 + 0.03 * breathe
	var neutral := [Vector3(-4.7, 2.7, -9.0), Vector3(4.7, 2.7, -9.0), Vector3(-2.6, 0.9, 0.6), Vector3(2.6, 0.9, 0.6)]
	var lifts := [2.4, 2.4, 1.6, 1.6]
	var keys := ["hl", "hr", "fl", "fr"]
	for i in 4:
		var n: Vector3 = neutral[i]
		if i < 2:
			n.z -= 1.5 * run
		P[keys[i]] = M.gait(n, lp[i], duty, S, float(lifts[i]) * mv)
	for i in 2:
		var sw := clampf((lp[i] - duty) / (1.0 - duty), 0.0, 1.0)
		P["hal" if i == 0 else "har"] = Vector3(-0.5 * sin(PI * sw) * mv, 0.0, 0.0)
	P["pl"] = Vector3(-0.3, 0, 1)
	P["pr"] = Vector3(0.3, 0, 1)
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
			var up := M.over(S0, {"hips": Vector3(0, 8.6, 0.6), "hipsr": Vector3(-0.2, -0.15, 0), "spine": Vector3(0.0, -0.1, 0),
				"chest": Vector3(0.05, -0.15, 0.12), "hr": Vector3(11.5, 22.0, 1.5), "pr": Vector3(0.3, -1, 0.5), "hl": Vector3(-6.5, 8.0, -6.0),
				"pl": Vector3(-0.4, -0.5, 1), "neck": Vector3(0.15, 0, 0), "head": Vector3(0.15, 0.1, 0), "jaw": 0.35, "har": Vector3(0.4, 0, 0)})
			var peak := M.over(up, {"hr": Vector3(12.5, 24.0, 2.5), "hipsr": Vector3(-0.18, -0.25, 0), "jaw": 0.45})
			var strike := M.over(up, {"hips": Vector3(0, 8.0, 0.2), "hipsr": Vector3(-0.55, 0.45, 0), "chest": Vector3(-0.1, 0.25, -0.1), "hr": Vector3(0.5, 3.6, -12.5),
				"pr": Vector3(1, 0.3, 0.5), "hl": Vector3(-4.8, 2.7, -8.5), "jaw": 0.5, "har": Vector3(-0.3, 0, 0)})
			var follow := M.over(strike, {"hr": Vector3(-5.5, 4.2, -10.0), "hipsr": Vector3(-0.6, 0.6, 0)})
			return M.keys([[0.0, P0], [0.55 * w, up], [0.85 * w, peak], [w, strike, 1], [w + 0.3, follow, 2], [L, P0]], t)
		"pound":
			var rise := M.over(S0, {"hl": Vector3(-4.5, 20, -2.0), "hr": Vector3(4.5, 20, -2.0), "pl": Vector3(-0.5, 0.3, 1), "pr": Vector3(0.5, 0.3, 1),
				"head": Vector3(0.2, 0, 0), "neck": Vector3(0.15, 0, 0), "jaw": 0.3})
			var peak := M.over(S0, {"hips": Vector3(0, 9.0, 0.8), "hipsr": Vector3(0.12, 0, 0), "spine": Vector3(0.08, 0, 0), "chest": Vector3(0.1, 0, 0),
				"hl": Vector3(-1.6, 29.0, 0.5), "hr": Vector3(1.6, 29.0, 0.5), "pl": Vector3(-1, 0, 0.4), "pr": Vector3(1, 0, 0.4),
				"head": Vector3(0.3, 0, 0), "neck": Vector3(0.15, 0, 0), "jaw": 0.55})
			var slam := M.over(peak, {"hips": Vector3(0, 7.2, 0.0), "hipsr": Vector3(-0.95, 0, 0), "spine": Vector3(-0.15, 0, 0), "chest": Vector3(-0.15, 0, 0),
				"hl": Vector3(-2.4, 2.6, -11.5), "hr": Vector3(2.4, 2.6, -11.5), "pl": Vector3(-0.6, 0.2, 1), "pr": Vector3(0.6, 0.2, 1),
				"neck": Vector3(0.55, 0, 0), "head": Vector3(0.3, 0, 0), "jaw": 0.6, "fl": Vector3(-2.8, 0.9, 1.0), "fr": Vector3(2.8, 0.9, 1.0)})
			return M.keys([[0.0, P0], [0.45 * w, rise], [0.8 * w, peak], [0.95 * w, peak], [w, slam, 1], [w + 0.5, slam], [L, P0]], t)
		"throw":
			a["holding"] = t >= 0.3 * w and t < w
			var grab := M.over(P0, {"hips": Vector3(0, 7.8, 0.2), "hipsr": Vector3(-0.8, -0.2, 0), "hr": Vector3(3.8, 2.9, -8.0), "neck": Vector3(0.5, 0, 0)})
			var lift := M.over(S0, {"hipsr": Vector3(0.05, -0.25, 0), "hr": Vector3(3.0, 22.0, -3.5), "hl": Vector3(-4.0, 14.0, -5.0), "pl": Vector3(-0.6, -1, 0.3)})
			var cock := M.over(S0, {"hips": Vector3(0, 8.9, 1.0), "hipsr": Vector3(0.25, -0.4, 0), "spine": Vector3(0.1, -0.15, 0), "chest": Vector3(0.05, -0.1, 0),
				"hr": Vector3(4.0, 28.0, 5.5), "pr": Vector3(0.6, -0.5, 1.0), "hl": Vector3(-7.0, 18.0, -9.5), "pl": Vector3(-0.6, -1, 0.2),
				"head": Vector3(0.12, 0, 0), "jaw": 0.3})
			var rel := M.over(cock, {"hips": Vector3(0, 8.7, 0.0), "hipsr": Vector3(-0.3, 0.3, 0), "spine": Vector3(-0.1, 0.1, 0),
				"hr": Vector3(2.5, 21.0, -11.5), "pr": Vector3(1, -0.3, 0.5), "hl": Vector3(-5.0, 9.0, -3.0), "jaw": 0.5})
			var follow := M.over(rel, {"hipsr": Vector3(-0.55, 0.4, 0), "hr": Vector3(-1.0, 6.0, -11.0), "hl": Vector3(-5.0, 5.0, -2.0)})
			return M.keys([[0.0, P0], [0.3 * w, grab], [0.62 * w, lift], [0.85 * w, cock], [w, rel, 1], [w + 0.35, follow, 2], [L, P0]], t)
		"leap":
			var crouch := M.over(P0, {"hips": Vector3(0, 6.2, 1.2), "hipsr": Vector3(-0.9, 0, 0), "spine": Vector3(-0.1, 0, 0), "chest": Vector3(-0.05, 0, 0),
				"neck": Vector3(0.6, 0, 0), "head": Vector3(0.4, 0, 0), "hl": Vector3(-4.8, 2.7, -6.5), "hr": Vector3(4.8, 2.7, -6.5),
				"fl": Vector3(-2.6, 0.9, 1.5), "fr": Vector3(2.6, 0.9, 1.5), "jaw": 0.25})
			var fly := M.over(S0, {"hips": Vector3(0, 9.0, 0.6), "hipsr": Vector3(-0.45, 0, 0), "hl": Vector3(-6.0, 15.0, -11.0), "hr": Vector3(6.0, 15.0, -11.0),
				"pl": Vector3(-0.5, -1, 0.5), "pr": Vector3(0.5, -1, 0.5), "fl": Vector3(-2.6, 4.5, -1.5), "fr": Vector3(2.6, 4.5, -1.5), "jaw": 0.55, "neck": Vector3(0.3, 0, 0)})
			var land := M.over(crouch, {"hl": Vector3(-5.4, 2.7, -9.5), "hr": Vector3(5.4, 2.7, -9.5), "hips": Vector3(0, 6.8, 0.6), "jaw": 0.4})
			var P := M.keys([[0.0, P0], [0.8 * w, crouch]], t)
			if c["air"]:
				return M.mix(P, fly, float(a["air_w"]))
			if float(a["land_t"]) < 1.0:
				return M.mix(P0, land, 1.0 - smoothstep(0.2, 1.0, float(a["land_t"])))
			return P
		"roar":
			var stand := M.over(S0, {"chest": Vector3(0.1, 0, 0), "neck": Vector3(0.1, 0, 0), "head": Vector3(0.1, 0, 0)})
			var roar := M.over(S0, {"hips": Vector3(0, 9.0, 0.9), "hipsr": Vector3(0.15, 0, 0), "spine": Vector3(0.12, 0, 0), "chest": Vector3(0.15, 0, 0),
				"neck": Vector3(0.35, 0, 0), "head": Vector3(0.45, 0, 0), "jaw": 0.8, "hl": Vector3(-12.0, 22.0, -1.0), "hr": Vector3(12.0, 22.0, -1.0),
				"pl": Vector3(-0.3, -1, 0.5), "pr": Vector3(0.3, -1, 0.5), "flare": 0.8})
			var P := M.keys([[0.0, P0], [0.45, stand], [w - 0.15, stand], [w + 0.2, roar, 2], [L - 0.6, roar], [L, P0]], t)
			var bw := smoothstep(0.45, 0.65, t) * (1.0 - smoothstep(w - 0.35, w - 0.1, t))
			if bw > 0.0:
				# beating its chest, the hands in turn (each hand 1.6 times a second)
				var bt := (t - 0.45) * 1.6
				var B := stand.duplicate()
				for i in 2:
					var sx := -1.0 if i == 0 else 1.0
					var ph := fposmod(bt + 0.5 * i, 1.0)
					var k := pow(0.5 + 0.5 * cos(TAU * ph), 3.0)
					B["hl" if i == 0 else "hr"] = Vector3(sx * 3.4, 15.0, -8.4).lerp(Vector3(sx * 2.2, 15.6, -5.7), k)
					B["pl" if i == 0 else "pr"] = Vector3(sx, -0.6, 0.2)
				var nb := int(floor(maxf(t - 0.45, 0.0) * 3.2 + 0.5))
				if nb > int(a.get("beat_n", 0)) and t < w - 0.2:
					ev.append("beat")
				a["beat_n"] = nb
				B["jaw"] = lerpf(0.1, 0.35, clampf((t - 0.45) / maxf(w - 0.6, 0.1), 0.0, 1.0))
				B["head"] = Vector3(0.15, 0, 0)
				P = M.mix(P, B, bw)
			else:
				a["beat_n"] = 0
			if t > w and t < L - 0.5:
				P["head"] = (P["head"] as Vector3) + Vector3(0, 0.12 * sin(t * 9.0), 0.05 * sin(t * 13.0))
			return P
	return P0


static func _dead(c: Dictionary, P0: Dictionary) -> Dictionary:
	var buckle := M.over(P0, {"hips": Vector3(0, 6.5, 0.5), "hipsr": Vector3(-0.45, 0.1, 0.1), "hl": Vector3(-5.0, 2.7, -4.0), "hr": Vector3(5.0, 2.7, -4.0),
		"fl": Vector3(-2.8, 0.9, 1.4), "fr": Vector3(2.8, 0.9, 1.4), "neck": Vector3(0.2, 0, 0), "head": Vector3(0.3, 0, 0), "jaw": 0.35})
	var fall := M.over(buckle, {"hips": Vector3(0, 5.2, -0.5), "hipsr": Vector3(-1.1, 0.15, 0.2), "spine": Vector3(-0.2, 0, 0), "chest": Vector3(-0.15, 0, 0),
		"hl": Vector3(-8.0, 3.0, -9.0), "hr": Vector3(6.0, 4.0, -10.0), "neck": Vector3(0.0, 0, 0), "head": Vector3(0.1, 0.4, 0)})
	var down := M.over(fall, {"hips": Vector3(0, 4.0, -1.0), "hipsr": Vector3(-1.42, 0.2, 0.25), "spine": Vector3(-0.08, 0, 0), "chest": Vector3(-0.05, 0, 0),
		"hl": Vector3(-10.0, 1.6, -10.0), "hr": Vector3(9.0, 1.6, -12.0), "pl": Vector3(-0.3, 1, 0.3), "pr": Vector3(0.3, 1, 0.3),
		"fl": Vector3(-3.0, 1.0, 3.2), "fr": Vector3(3.2, 1.0, 2.8), "neck": Vector3(0.1, 0, 0), "head": Vector3(0.0, 0.9, 0.2), "jaw": 0.15})
	var bounce := M.over(down, {"hips": Vector3(0, 4.35, -1.0)})
	return M.keys([[0.0, P0], [0.7, buckle], [1.6, fall], [2.3, down, 1], [2.55, bounce, 2], [3.0, down]], float(c["dead_t"]))


static func pose(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> void:
	var P := _loco(a, c, dt, ev)
	a["holding"] = false
	if float(c["aw"]) > 0.0:
		P = M.mix(P, _action(a, c, P, ev), float(c["aw"]))
	M.look(P, c, "neck", "head", 1.0 - (float(c["aw"]) if c["act"] == "roar" else 0.0))
	M.flinch(P, c, "chest", "head")
	if c["dead"]:
		var dtt: float = c["dead_t"]
		P = _dead(c, P)
		if dtt >= 2.3 and not a["fell"]:
			a["fell"] = true
			ev.append("step")
	else:
		a["fell"] = false
	a["flare"] = float(P.get("flare", 0.0))
	a["heat"] = 0.0
	M.body(a, P, a["body"])
	M.jaw(a, "Jaw", float(P["jaw"]))
	M.limbs(a, P)
