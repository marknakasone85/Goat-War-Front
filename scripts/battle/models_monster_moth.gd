extends RefCounted
## Duskwing, the giant moth (models_monster.gd loads this file; see its header for the API and how to add a monster).
## Wingspan 56 m, body ~14 m nose to tail, standing ~6 m tall on six legs when landed. Dusky brown / grey wings with
## big pale eye-spots and soft bands (the "wing" shader draws the pattern from UVs: UV.x = metres out from the body,
## UV.y = metres back from the leading edge, plus offsets), a fuzzy body, feathery antennae and a GLOWING amber head
## with bright amber eyes: the weak spot (Hit_Head, reachable from the front, the sides and below).
## Skeleton (rest = wings flat out to the sides, legs standing; rest rotations identity; -Z forward):
##   Root > Body > Abdomen, Head > AntL1..3 / AntR1..3;  Body > FwL1..3 / FwR1..3 (forewing: root, mid, tip),
##   HwL1..2 / HwR1..2 (hindwing);  Body > LegFL > KneeFL > FootFL ... (F, M, H = front, middle, hind; L, R)
## One skinned mesh: body tube with fuzz tufts, glowing head, wing grids (vertex weights along the span, so the
## beat bends the wings), antenna tubes with thin barbs, leg tubes. The origin is the ground under the body.
## Animation: poses are Dictionaries (see _base()): body (position) / bodyr / abd / head (euler), antx, wing angles
## fa (flap, + = tips up) fm / ft (mid and tip bend relative) fs (sweep back) ftw (twist) and ha hm hs htw (hindwing),
## foot targets tXY and knee poles pXY (root space; X = F/M/H, Y = L/R), flare (extra glow).
## _ground(): standing, tripod walk; wings slowly open and close. _air(): big slow beats, legs tucked; the two are
## mixed by the model's air weight. _action(): gust (wings up, then one huge downstroke at "wind", a second beat),
## dust (wings spread wide and shuddering until the end), dive (wings swept back), roar (wings spread, head up).
## _dead(): wings go limp and flutter while it falls, crash, lies with the wings spread on the ground.

const M := preload("res://scripts/battle/models_monster.gd")

const BODY0 := Vector3(0.0, 5.8, -1.0)
const SIDES := [["L", -1.0], ["R", 1.0]]
## Legs: name, hip z offset from the body, standing foot z offset from the hip, knee pole z.
const LEGS := [["F", -2.4, -1.2, -0.5], ["M", -0.6, 0.2, 0.0], ["H", 1.2, 2.4, 0.5]]
## Body rows: z, centre y, half-width, half-height up, half-height down.
const BODY := [[-4.6, 6.0, 1.3, 1.3, 1.3], [-3.4, 6.0, 2.3, 2.3, 2.2], [-1.8, 5.9, 2.75, 2.7, 2.55], [-0.2, 5.8, 2.6, 2.55, 2.4],
	[1.2, 5.65, 2.3, 2.25, 2.15], [3.0, 5.45, 2.35, 2.3, 2.2], [5.0, 5.2, 1.9, 1.85, 1.8], [6.6, 4.95, 1.1, 1.1, 1.05],
	[7.6, 4.8, 0.25, 0.25, 0.25]]
const FW_X0 := 1.6
const FW_X1 := 28.0
const HW_X1 := 18.0
const FW_Y := 6.5
const HW_Y := 6.0


static func _spec() -> Array:
	var s: Array = [["Root", -1, Vector3.ZERO], ["Body", 0, BODY0], ["Abdomen", 1, Vector3(0, -0.2, 2.0)], ["Head", 1, Vector3(0, 0.4, -4.4)]]
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		var i := s.size()
		s.append(["Ant" + n + "1", 3, Vector3(sx * 0.9, 1.2, -0.8)])
		s.append(["Ant" + n + "2", i, Vector3(sx * 2.1, 4.4, -1.4)])
		s.append(["Ant" + n + "3", i + 1, Vector3(sx * 3.0, 2.0, 1.1)])
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		var i := s.size()
		s.append(["Fw" + n + "1", 1, Vector3(sx * 1.9, 0.7, -0.5)])
		s.append(["Fw" + n + "2", i, Vector3(sx * 9.4, 0, 0)])
		s.append(["Fw" + n + "3", i + 1, Vector3(sx * 9.0, 0, 0)])
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		var i := s.size()
		s.append(["Hw" + n + "1", 1, Vector3(sx * 1.9, 0.5, 0.9)])
		s.append(["Hw" + n + "2", i, Vector3(sx * 8.0, 0, 0)])
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		for lg: Array in LEGS:
			var i := s.size()
			var ln: String = lg[0]
			s.append(["Leg" + ln + n, 1, Vector3(sx * (1.7 if ln == "M" else 1.5), -2.2 if ln == "H" else -2.3, float(lg[1]))])
			s.append(["Knee" + ln + n, i, Vector3(sx * 4.0, 1.8, 0.0)])
			s.append(["Foot" + ln + n, i + 1, Vector3(sx * 1.5, -5.0, 0.0)])
	return s


# ================================================================= wing shape
static func _lead(x: float, hind: bool) -> float:
	if hind:
		return 0.2 + 1.5 * clampf((x - FW_X0) / (HW_X1 - FW_X0), 0.0, 1.0)
	return -4.6 + 6.0 * pow(clampf((x - FW_X0) / (FW_X1 - FW_X0), 0.0, 1.0), 1.5)


static func _chord(x: float, hind: bool) -> float:
	if hind:
		var s := clampf((x - FW_X0) / (HW_X1 - FW_X0), 0.0, 1.0)
		return (9.0 + 2.5 * smoothstep(0.0, 0.3, s)) * pow(maxf(1.0 - s * s, 0.0), 0.6)
	var s2 := clampf((x - FW_X0) / (FW_X1 - FW_X0), 0.0, 1.0)
	return (6.5 + 3.5 * smoothstep(0.0, 0.35, s2)) * pow(maxf(1.0 - pow(s2, 2.2), 0.0), 0.55)


static func _wing_col(s: float, v: float, hind: bool) -> Color:
	var c: Color
	if hind:
		c = Color(0.33, 0.24, 0.19).lerp(Color(0.45, 0.35, 0.28), smoothstep(0.1, 0.9, v) * 0.7)
		c = c.lerp(Color(0.15, 0.115, 0.1), smoothstep(0.78, 0.9, v) * (1.0 - smoothstep(0.93, 1.0, v)) * 0.8)
		c = c.lerp(Color(0.2, 0.15, 0.12), (1.0 - smoothstep(0.0, 0.25, s)) * 0.7)
	else:
		c = Color(0.25, 0.2, 0.17).lerp(Color(0.4, 0.35, 0.31), smoothstep(0.1, 0.95, v) * 0.7)
		c = c.lerp(Color(0.15, 0.12, 0.1), (1.0 - smoothstep(0.0, 0.3, s)) * 0.8)
		c = c.lerp(Color(0.52, 0.47, 0.4), (1.0 - smoothstep(0.0, 0.07, v)) * 0.5)
	var edge := maxf(smoothstep(0.9, 1.0, v), smoothstep(0.95, 1.0, s))
	return c.lerp(Color(0.6, 0.54, 0.45), edge * 0.8)


## One wing as a grid (sx = -1 left, +1 right), skinned along the span.
static func _wing(b: M.SB, hind: bool, sx: float, pts: PackedVector3Array, own: PackedInt32Array) -> void:
	var ns := 44 if hind else 60
	var nc := 18 if hind else 22
	var x1 := HW_X1 if hind else FW_X1
	var root_y := HW_Y if hind else FW_Y
	var grid := []
	b.clear_maps()
	for i in ns + 1:
		var s := float(i) / ns
		var x := lerpf(FW_X0, x1, s)
		var lead := _lead(x, hind)
		var chord := _chord(x, hind)
		var row := PackedVector3Array()
		for j in nc + 1:
			var v := float(j) / nc
			var scal := 1.0 + 0.05 * sin(x * 1.7 + (2.0 if hind else 0.0)) * smoothstep(0.65, 1.0, v)
			var z := lead + chord * v * scal
			var y := root_y + 0.45 * sin(PI * v) * (1.0 - 0.5 * s) - 1.0 * s * s + 0.1 * sin(x * 1.1 + v * 3.0)
			if hind:
				y -= 0.1
			var p := Vector3(sx * x, y, z)
			row.append(p)
			b.pskin[p] = M.chain_w(pts, own, p, 4.0)
			b.pcol[p] = _wing_col(s, v, hind)
		grid.append(row)
	var nrm := []
	for i in ns + 1:
		var row := PackedVector3Array()
		for j in nc + 1:
			var g0: PackedVector3Array = grid[maxi(i - 1, 0)]
			var g1: PackedVector3Array = grid[mini(i + 1, ns)]
			var gr: PackedVector3Array = grid[i]
			var dx: Vector3 = g1[j] - g0[j]
			var dz: Vector3 = gr[mini(j + 1, nc)] - gr[maxi(j - 1, 0)]
			var n := dz.cross(dx)
			if n.length_squared() < 1e-9:
				n = Vector3.UP
			n = n.normalized()
			if n.y < 0.0:
				n = -n
			row.append(n)
		nrm.append(row)
	b.m1 = 1.0 if hind else 0.0
	if hind:
		b.uv_fn = func(lp: Vector3) -> Vector2:
			var xa := absf(lp.x)
			var l := 0.2 + 1.5 * clampf((xa - 1.6) / 16.4, 0.0, 1.0)
			return Vector2(xa, lp.z - l + 0.4)
	else:
		b.uv_fn = func(lp: Vector3) -> Vector2:
			var xa := absf(lp.x)
			var l := -4.6 + 6.0 * pow(clampf((xa - 1.6) / 26.4, 0.0, 1.0), 1.5)
			return Vector2(xa, lp.z - l - 1.0)
	for i in ns:
		for j in nc:
			var r0: PackedVector3Array = grid[i]
			var r1: PackedVector3Array = grid[i + 1]
			var n0: PackedVector3Array = nrm[i]
			var n1: PackedVector3Array = nrm[i + 1]
			b.tri_s(r0[j], r1[j], r1[j + 1], n0[j], n1[j], n1[j + 1], Vector3.UP)
			b.tri_s(r0[j], r1[j + 1], r0[j + 1], n0[j], n1[j + 1], n0[j + 1], Vector3.UP)
	b.uv_fn = Callable()
	b.m1 = 0.0
	b.clear_maps()


# ================================================================= small shapes
## A three-sided spike (fuzz tuft / spine): triangle base at `base`, point at `tip`.
static func _tuft(b: M.SB, base: Vector3, tip: Vector3, r: float) -> void:
	var d := (tip - base).normalized()
	var u := d.cross(Vector3.UP)
	if u.length_squared() < 0.01:
		u = d.cross(Vector3.RIGHT)
	u = u.normalized()
	var v := d.cross(u)
	var p0 := base + u * r
	var p1 := base + (-0.5 * u + 0.866 * v) * r
	var p2 := base + (-0.5 * u - 0.866 * v) * r
	b.tri(p0, p1, tip, (p0 + p1) * 0.5 - base)
	b.tri(p1, p2, tip, (p1 + p2) * 0.5 - base)
	b.tri(p2, p0, tip, (p2 + p0) * 0.5 - base)


static func _body_at(z: float) -> Array:
	var n := BODY.size()
	for k in n - 1:
		var r0: Array = BODY[k]
		var r1: Array = BODY[k + 1]
		if z <= float(r1[0]) or k == n - 2:
			var t := clampf((z - float(r0[0])) / (float(r1[0]) - float(r0[0])), 0.0, 1.0)
			return [lerpf(float(r0[1]), float(r1[1]), t), lerpf(float(r0[2]), float(r1[2]), t), lerpf(float(r0[3]), float(r1[3]), t),
				lerpf(float(r0[4]), float(r1[4]), t)]
	return [5.8, 2.5, 2.5, 2.5]


## A point on the body surface at z, angle th (0 = +X, PI/2 = up), pushed out by `out` metres; returns [point, normal].
static func _body_pt(z: float, th: float, out: float) -> Array:
	var r := _body_at(z)
	var co := cos(th)
	var si := sin(th)
	var ry: float = r[2] if si >= 0.0 else r[3]
	var p := Vector3(co * float(r[1]), float(r[0]) + si * ry, z)
	var n := Vector3(co / float(r[1]), si / ry, 0.0).normalized()
	return [p + n * out, n]


static func build_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "moth"
	var bones := M.bones(_spec())
	var g := M.gpos(bones)
	var bi := M.bidx(bones)
	var b := M.SB.new()
	b.skinned = true
	b.dirt = 0.0
	# ---- body: one tube from the neck to the tail, fuzzy, banded abdomen
	var bpath := PackedVector3Array()
	var brad := PackedVector3Array()
	for rw: Array in BODY:
		bpath.append(Vector3(0.0, float(rw[1]), float(rw[0])))
		brad.append(Vector3(float(rw[2]), float(rw[3]), float(rw[4])))
	var paint := func(_f: float, wp: Vector3, out: Vector3) -> Color:
		var top := clampf(out.y * 0.5 + 0.5, 0.0, 1.0)
		var c := Color(0.2, 0.16, 0.13).lerp(Color(0.32, 0.26, 0.21), top * 0.7)
		if wp.z < -2.6:
			c = c.lerp(Color(0.52, 0.46, 0.37), smoothstep(-2.6, -3.9, wp.z) * 0.8)
		if wp.z > 1.0:
			c = c.lerp(Color(0.38, 0.31, 0.24), (0.5 + 0.5 * sin(wp.z * 2.5)) * 0.65)
		return c.lerp(Color(0.46, 0.4, 0.32), (1.0 - top) * 0.45)
	b.use("fuzz")
	b.raw(Color(0.2, 0.16, 0.13), 0.95)
	M.tube(b, bpath, brad, Vector3.UP, 30, 4, 2.0, [PackedVector3Array([Vector3(0, 6.0, -4.6), Vector3(0, 5.6, 1.0), Vector3(0, 4.8, 7.6)]),
		PackedInt32Array([bi["Body"], bi["Abdomen"], bi["Abdomen"]])], 2.5, 0.8, 0.9, paint)
	# fuzz tufts over the thorax and abdomen, leaning back
	for zz: float in [-3.7, -3.1, -2.5, -1.9, -1.3, -0.7, -0.1, 0.5, 1.1, 1.8, 2.5, 3.2, 3.9, 4.6, 5.3, 6.0]:
		var bone: int = bi["Body"] if zz < 1.0 else bi["Abdomen"]
		b.fixed = [bone, bone, 0.0]
		var cnt := 18 if zz < 1.0 else 14
		for k in cnt:
			var th := TAU * (k + 0.5 * (int(zz * 10.0) % 2)) / cnt
			var pn := _body_pt(zz, th, -0.2)
			var p: Vector3 = pn[0]
			var n: Vector3 = pn[1]
			var h := M.h3(p * 3.0)
			var tip := p + (n * 0.5 + Vector3(0, 0, 0.85)).normalized() * (1.1 + 0.8 * h)
			b.col = Color(0.3, 0.25, 0.2).lerp(Color(0.5, 0.44, 0.35), h * 0.7 * (1.0 if n.y > -0.2 else 0.3))
			_tuft(b, p, tip, 0.45)
	# a pale ruff around the neck, pointing forward
	b.fixed = [bi["Body"], bi["Body"], 0.0]
	for k in 24:
		var th := TAU * k / 24.0
		var pn := _body_pt(-3.5, th, -0.1)
		var p: Vector3 = pn[0]
		var n: Vector3 = pn[1]
		b.col = Color(0.6, 0.54, 0.44).lerp(Color(0.4, 0.34, 0.27), M.h3(p) * 0.6)
		_tuft(b, p, p + (n * 0.6 + Vector3(0, 0, -1.0)).normalized() * 2.0, 0.55)
	# hairy wing roots
	b.col = Color(0.36, 0.31, 0.26)
	for sd: Array in SIDES:
		var sx: float = sd[1]
		b.fixed = [bi["Body"], bi["Body"], 0.0]
		M.blob(b, Vector3(sx * 3.1, 6.5, -1.5), Vector3(1.8, 1.0, 3.3), Basis.IDENTITY, 14, 8)
	# ---- the head: dark fuzzy back, a GLOWING amber face with big amber eyes
	var H: Vector3 = g["Head"]
	b.rigid(bi["Head"])
	b.raw(Color(0.2, 0.16, 0.13), 0.95)
	M.blob(b, H + Vector3(0, 0.15, 0.95), Vector3(2.1, 1.9, 1.6), Basis.IDENTITY, 20, 10)
	for k in 20:
		var th := TAU * k / 20.0
		var rp := H + Vector3(cos(th) * 2.0, 0.2 + sin(th) * 1.8, 0.3)
		b.col = Color(0.42, 0.36, 0.28)
		_tuft(b, rp, rp + Vector3(cos(th) * 0.8, sin(th) * 0.8, 1.4), 0.5)
	b.use("glow")
	b.raw(Color(0.9, 0.27, 0.03), 0.4)
	M.blob(b, H + Vector3(0, 0, -0.55), Vector3(1.95, 1.85, 1.8), Basis.IDENTITY, 30, 16)
	b.raw(Color(1.0, 0.5, 0.08), 0.3)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.05, 0.35, -1.3), Vector3(0.95, 1.15, 0.9), Basis.IDENTITY, 22, 12)
	b.use("horn")
	b.raw(Color(0.12, 0.06, 0.03), 0.3)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 1.1, 0.3, -2.15), Vector3(0.3, 0.55, 0.12), Basis.IDENTITY, 10, 6)
	# the curled tongue, and small palps
	b.raw(Color(0.62, 0.52, 0.38), 0.4)
	M.horn(b, PackedVector3Array([H + Vector3(0, -0.9, -2.0), H + Vector3(0, -1.9, -2.7), H + Vector3(0, -3.0, -2.6), H + Vector3(0, -3.5, -1.9),
		H + Vector3(0, -3.0, -1.2), H + Vector3(0, -2.4, -1.5)]), 0.32, 0.08, 8, Vector3.RIGHT)
	b.use("fuzz")
	b.raw(Color(0.3, 0.25, 0.2), 0.95)
	for sx: float in [-1.0, 1.0]:
		M.blob(b, H + Vector3(sx * 0.9, -1.4, -1.6), Vector3(0.4, 0.55, 0.9), Basis.IDENTITY, 10, 6)
		M.blob(b, H + Vector3(sx * 1.0, 1.4, -0.8), Vector3(0.6, 0.5, 0.6), Basis.IDENTITY, 10, 6)
	# ---- antennae: a shaft with feathery barbs
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		var a1: Vector3 = g["Ant" + n + "1"]
		var a2: Vector3 = g["Ant" + n + "2"]
		var a3: Vector3 = g["Ant" + n + "3"]
		var ap := PackedVector3Array([a1, a1.lerp(a2, 0.5) + Vector3(sx * 0.2, 0, 0), a2, a2.lerp(a3, 0.5) + Vector3(0, 0.5, 0), a3,
			a3 + Vector3(sx * 2.4, 0.5, 1.2)])
		var apts := PackedVector3Array([a1, a2, a3, a3 + Vector3(sx * 2.4, 0.5, 1.2)])
		var aown := PackedInt32Array([bi["Ant" + n + "1"], bi["Ant" + n + "2"], bi["Ant" + n + "3"], bi["Ant" + n + "3"]])
		b.use("fuzz")
		b.raw(Color(0.25, 0.2, 0.16), 0.9)
		M.tube(b, ap, PackedVector3Array([Vector3(0.34, 0.34, 0.34), Vector3(0.3, 0.3, 0.3), Vector3(0.24, 0.24, 0.24), Vector3(0.18, 0.18, 0.18),
			Vector3(0.14, 0.14, 0.14), Vector3(0.08, 0.08, 0.08)]), Vector3.FORWARD, 8, 3, 2.0, [apts, aown], 2.0, 0.3, 0.0)
		b.use("thin")
		b.raw(Color(0.55, 0.47, 0.36), 0.9)
		var samples := 44
		for k in samples:
			var f := float(k) / samples
			var seg := mini(int(f * 5.0), 4)
			var t := f * 5.0 - seg
			var p := M.cr(ap[maxi(seg - 1, 0)], ap[seg], ap[seg + 1], ap[mini(seg + 2, 5)], t)
			var p2 := M.cr(ap[maxi(seg - 1, 0)], ap[seg], ap[seg + 1], ap[mini(seg + 2, 5)], minf(t + 0.03, 1.0))
			var tg := (p2 - p).normalized()
			if tg.length_squared() < 0.5:
				continue
			var n1 := tg.cross(Vector3.FORWARD).normalized()
			var n2 := tg.cross(n1).normalized()
			var ln := 2.6 * (1.0 - f * 0.55)
			b.fixed = M.chain_w(apts, aown, p, 2.0)
			for dr: Vector3 in [n1, -n1, n2, -n2]:
				var dir := (dr * 0.9 + tg * 0.5).normalized()
				b.tri(p - tg * 0.16, p + tg * 0.16, p + dir * ln, dr)
	# ---- the wings
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		b.use("wing")
		b.raw(Color(0.3, 0.25, 0.2), 0.8)
		var fp := PackedVector3Array([g["Fw" + n + "1"], g["Fw" + n + "2"], g["Fw" + n + "3"], g["Fw" + n + "3"] + Vector3(sx * 12.0, 0, 0)])
		var fo := PackedInt32Array([bi["Fw" + n + "1"], bi["Fw" + n + "2"], bi["Fw" + n + "3"], bi["Fw" + n + "3"]])
		_wing(b, false, sx, fp, fo)
		var hp := PackedVector3Array([g["Hw" + n + "1"], g["Hw" + n + "2"], g["Hw" + n + "2"] + Vector3(sx * 12.0, 0, 0)])
		var ho := PackedInt32Array([bi["Hw" + n + "1"], bi["Hw" + n + "2"], bi["Hw" + n + "2"]])
		_wing(b, true, sx, hp, ho)
	# ---- the legs: fuzzy tubes, a few spines, claws
	var legs_ctx := []
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		for lg: Array in LEGS:
			var ln: String = lg[0]
			var Hj: Vector3 = g["Leg" + ln + n]
			var Kn: Vector3 = g["Knee" + ln + n]
			var A: Vector3 = g["Foot" + ln + n]
			var bh: int = bi["Leg" + ln + n]
			var bk: int = bi["Knee" + ln + n]
			var bf: int = bi["Foot" + ln + n]
			var lpaint := func(f: float, _wp: Vector3, _out: Vector3) -> Color:
				var band := smoothstep(0.45, 0.55, absf(fposmod(f * 7.0, 1.0) - 0.5))
				return Color(0.16, 0.13, 0.11).lerp(Color(0.4, 0.34, 0.26), band * 0.7)
			b.use("fuzz")
			b.raw(Color(0.16, 0.13, 0.11), 0.9)
			var lchain := [PackedVector3Array([Hj + Vector3(0, 0.9, 0), Hj, Kn, A]), PackedInt32Array([bh, bh, bk, bf])]
			M.tube(b, PackedVector3Array([Hj + Vector3(0, 0.9, 0), Hj, Hj.lerp(Kn, 0.5), Kn, Kn.lerp(A, 0.5), A + Vector3(0, 0.4, 0), A + Vector3(0, -0.1, 0)]),
				PackedVector3Array([Vector3(0.95, 0.95, 0.95), Vector3(1.0, 1.0, 1.0), Vector3(0.78, 0.78, 0.78), Vector3(0.68, 0.68, 0.68),
				Vector3(0.5, 0.5, 0.5), Vector3(0.34, 0.34, 0.34), Vector3(0.26, 0.26, 0.26)]), Vector3.FORWARD, 14, 3, 2.0, lchain, 1.5, 0.0, 0.0, lpaint)
			# fuzz and spines
			for k in 5:
				var f := 0.15 + 0.17 * k
				var p := Hj.lerp(Kn, f) + Vector3(0, 0.75, 0)
				b.fixed = M.chain_w(lchain[0], lchain[1], p, 1.5)
				b.col = Color(0.4, 0.34, 0.27)
				_tuft(b, p, p + Vector3(sx * 0.3, 1.0, 0.7), 0.4)
			b.col = Color(0.25, 0.2, 0.16)
			for k in 4:
				var p := Kn.lerp(A, 0.2 + 0.2 * k)
				b.fixed = M.chain_w(lchain[0], lchain[1], p, 1.5)
				_tuft(b, p + Vector3(sx * 0.3, 0, 0), p + Vector3(sx * 1.5, 0.3, 0.0), 0.2)
			b.use("horn")
			b.raw(Color(0.18, 0.13, 0.1), 0.4)
			b.rigid(bf)
			M.blob(b, A + Vector3(0, 0.05, 0), Vector3(0.5, 0.3, 0.7), Basis.IDENTITY, 10, 6)
			b.raw(Color(0.5, 0.42, 0.3), 0.4)
			_tuft(b, A + Vector3(sx * 0.2, 0.1, -0.4), A + Vector3(sx * 0.35, -0.8, -0.9), 0.2)
			_tuft(b, A + Vector3(sx * -0.2, 0.1, -0.4), A + Vector3(sx * -0.05, -0.8, -0.9), 0.2)
	var sk := M.skin_mesh(root, "moth", b, bones)
	sk.name = "Skeleton"
	# ---- the game's nodes and the hitboxes
	var bb: Vector3 = g["Body"]
	M.mark(root, "CamTarget", bi["Body"], bb, Vector3(0, 8.2, -1.5))
	M.mark(root, "Mouth", bi["Head"], H, H + Vector3(0, -0.9, -2.6))
	M.hit(root, "Head", bi["Head"], H, H + Vector3(0, 0, -0.7), H + Vector3(0, 0, -0.7), 2.7, true)
	M.hit(root, "Thorax", bi["Body"], bb, Vector3(0, 5.9, -2.4), Vector3(0, 5.8, 0.8), 2.8)
	M.hit(root, "Abdomen", bi["Abdomen"], g["Abdomen"], Vector3(0, 5.5, 2.5), Vector3(0, 5.0, 6.3), 2.2)
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		M.hit(root, "FwIn" + n, bi["Fw" + n + "1"], g["Fw" + n + "1"], Vector3(sx * 4.0, 6.9, -0.8), Vector3(sx * 10.0, 6.9, -0.4), 4.3)
		M.hit(root, "FwMid" + n, bi["Fw" + n + "2"], g["Fw" + n + "2"], Vector3(sx * 12.0, 7.0, 1.4), Vector3(sx * 18.0, 7.0, 2.3), 4.0)
		M.hit(root, "FwOut" + n, bi["Fw" + n + "3"], g["Fw" + n + "3"], Vector3(sx * 20.5, 6.8, 2.4), Vector3(sx * 26.5, 6.4, 2.8), 3.0)
		M.hit(root, "HwIn" + n, bi["Hw" + n + "1"], g["Hw" + n + "1"], Vector3(sx * 4.5, 6.2, 5.2), Vector3(sx * 13.0, 6.2, 5.2), 4.2)
	return root


static func bind(a: Dictionary) -> void:
	var bi: Dictionary = a["bi"]
	var limbs := []
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		for lg: Array in LEGS:
			var ln: String = lg[0]
			limbs.append(M.limb(a, "Leg" + ln + n, "Knee" + ln + n, "Foot" + ln + n, "t" + ln + n, "p" + ln + n, "fx", Vector3(sx * 0.5, 1.0, 0.0), false))
	a["limbs"] = limbs
	var ants := []
	var fw := []
	var hw := []
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		ants.append([bi["Ant" + n + "1"], bi["Ant" + n + "2"], bi["Ant" + n + "3"], sx])
		fw.append([bi["Fw" + n + "1"], bi["Fw" + n + "2"], bi["Fw" + n + "3"], sx])
		hw.append([bi["Hw" + n + "1"], bi["Hw" + n + "2"], sx])
	a["ants"] = ants
	a["fw"] = fw
	a["hw"] = hw
	a["wph"] = 0.0
	a["dead_seen"] = false
	a["dair"] = false


# ================================================================= poses
static func _base() -> Dictionary:
	var P := {"body": BODY0, "bodyr": Vector3.ZERO, "abd": Vector3.ZERO, "head": Vector3.ZERO, "antx": 0.0, "flare": 0.0,
		"fa": 0.1, "fm": 0.0, "ft": 0.0, "fs": 0.0, "ftw": 0.0, "ha": 0.1, "hm": 0.0, "hs": 0.0, "htw": 0.0}
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		for lg: Array in LEGS:
			var ln: String = lg[0]
			P["t" + ln + n] = Vector3(sx * 7.0, 1.0, BODY0.z + float(lg[1]) + float(lg[2]))
			P["p" + ln + n] = Vector3(sx * 0.55, 1.0, float(lg[3]) * 0.6)
	return P


## Standing and walking (tripod gait), wings slowly opening and closing.
static func _ground(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> Dictionary:
	var spd := absf(float(c["speed"]))
	var P := _base()
	var clock: float = c["clock"]
	var lp := PackedFloat32Array([0.0, 0.5])
	if c["air"]:
		a["mv"] = 0.0
	else:
		a["mv"] = move_toward(float(a["mv"]), clampf(spd / 1.5, 0.0, 1.0), dt * 2.0)
		lp = M.walk(a, c, dt, 0.7 * (0.6 + 0.4 * float(a["mv"])), [0.0, 0.5], ev)
	var mv: float = a["mv"]
	var ph: float = a["ph"]
	var fq := 0.7 * (0.6 + 0.4 * mv)
	var S := spd / fq
	P["body"] = Vector3(0.0, BODY0.y - 0.18 * mv * (0.5 + 0.5 * cos(2.0 * TAU * ph)) + 0.06 * sin(clock * 1.1), BODY0.z)
	P["bodyr"] = Vector3(0.02 * sin(clock * 0.7), 0.04 * mv * sin(TAU * ph), 0.025 * mv * sin(TAU * ph))
	P["abd"] = Vector3(0.05 + 0.03 * sin(clock * 0.9), 0.0, 0.0)
	P["head"] = Vector3(0.05 * sin(clock * 0.5), 0.12 * sin(clock * 0.33) * (1.0 - mv), 0.0)
	P["antx"] = 0.0
	var li := 0
	for lg: Array in LEGS:
		var si := 0
		for sd: Array in SIDES:
			var n: String = sd[0]
			var sx: float = sd[1]
			var key: String = str(lg[0]) + n
			var grp := (li + si) % 2
			var neutral := Vector3(sx * 7.0, 1.0, BODY0.z + float(lg[1]) + float(lg[2]))
			P["t" + key] = M.gait(neutral, lp[grp], 0.55, S, 1.7 * mv)
			si += 1
		li += 1
	# wings: slowly open and close, flat
	var osc := 0.5 + 0.5 * sin(clock * 0.9)
	P["fa"] = lerpf(0.1, 0.3, osc)
	P["fs"] = lerpf(0.0, 0.42, osc)
	P["fm"] = -0.04 - 0.04 * osc
	P["ft"] = -0.05 - 0.05 * osc
	P["ftw"] = 0.04
	P["ha"] = lerpf(0.08, 0.26, osc)
	P["hs"] = lerpf(0.05, 0.6, osc)
	P["hm"] = -0.05
	P["htw"] = 0.0
	return P


## In flight: big slow beats, legs tucked.
static func _air(a: Dictionary, c: Dictionary, dt: float) -> Dictionary:
	var P := _base()
	var f: float = c["flap"]
	var clock: float = c["clock"]
	a["wph"] = fposmod(float(a["wph"]) + dt * (0.42 + 0.22 * f), 1.0)
	var u := TAU * float(a["wph"])
	var A := 0.16 + 0.5 * f
	P["fa"] = 0.12 + A * sin(u)
	P["fm"] = -0.5 * A * cos(u) + 0.06
	P["ft"] = -0.75 * A * cos(u - 0.5) + 0.05
	P["fs"] = 0.1 + 0.14 * A * sin(u + 1.2)
	P["ftw"] = 0.3 * A * cos(u)
	P["ha"] = 0.05 + 0.9 * A * sin(u - 0.4)
	P["hm"] = -0.5 * A * cos(u - 0.8)
	P["hs"] = 0.2 + 0.14 * A * sin(u + 1.2)
	P["htw"] = 0.3 * A * cos(u - 0.4)
	P["body"] = Vector3(0.0, BODY0.y - 2.0 * A * cos(u - 0.3), BODY0.z)
	P["bodyr"] = Vector3(0.06 * sin(u + 0.3), 0.0, 0.02 * sin(u * 0.5))
	P["abd"] = Vector3(-0.1 * sin(u - 0.5) - 0.05, 0.0, 0.0)
	P["head"] = Vector3(0.04 * sin(u), 0.0, 0.0)
	P["antx"] = 0.45
	var by: float = (P["body"] as Vector3).y
	var legs_dz := {"F": -0.5, "M": 0.0, "H": 0.5}
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		for lg: Array in LEGS:
			var ln: String = lg[0]
			var hip := Vector3(sx * (1.7 if ln == "M" else 1.5), by - (2.2 if ln == "H" else 2.3), BODY0.z + float(lg[1]))
			P["t" + ln + n] = hip + Vector3(sx * 1.2, -2.2, float(legs_dz[ln]) + 0.1 * sin(clock * 1.3 + sx))
			P["p" + ln + n] = Vector3(sx * 1.0, -0.15, float(lg[3]) * 1.4)
	return P


## wing keyframe helper: forewing angles and matching hindwing angles on top of P.
static func _w(P: Dictionary, fa: float, fm: float, ft: float, fs: float, tw: float, extra := {}) -> Dictionary:
	var d := M.over(P, {"fa": fa, "fm": fm, "ft": ft, "fs": fs, "ftw": tw, "ha": fa * 0.85, "hm": fm * 0.8, "hs": fs * 0.8 + 0.06, "htw": tw})
	d.merge(extra, true)
	return d


static func _action(a: Dictionary, c: Dictionary, P0: Dictionary) -> Dictionary:
	var act: String = c["act"]
	var t: float = c["t"]
	var w: float = c["wind"]
	var L: float = c["len"]
	var B := BODY0
	match act:
		"gust":
			# wings swept up and back, then one huge downstroke through t = wind, then a second smaller beat
			var up := _w(P0, 1.15, -0.28, -0.4, 0.1, 0.25, {"body": B + Vector3(0, -0.4, 0.3), "bodyr": Vector3(0.22, 0, 0), "head": Vector3(0.15, 0, 0), "antx": 0.1})
			var mid := _w(P0, 0.1, 0.18, 0.3, 0.08, -0.1, {"body": B + Vector3(0, 0.5, 0.0), "bodyr": Vector3(0.1, 0, 0), "antx": 0.3})
			var low := _w(P0, -0.95, 0.22, 0.38, 0.0, -0.15, {"body": B + Vector3(0, 1.6, 0.4), "bodyr": Vector3(-0.1, 0, 0), "antx": 0.6})
			var up2 := _w(P0, 0.65, -0.2, -0.3, 0.1, 0.15, {"body": B + Vector3(0, 0.6, 0.2), "bodyr": Vector3(0.12, 0, 0)})
			var tm := maxf(w + 0.7, L - 0.45)
			return M.keys([[0.0, P0], [0.45 * w, up], [w, mid, 1], [w + 0.28, low, 2], [tm, up2], [maxf(L, tm + 0.2), P0]], t)
		"dust":
			# wings flung wide, then shuddering to shake the dust off until the end
			var wide := _w(P0, 0.5, -0.1, -0.12, -0.12, 0.15, {"body": B + Vector3(0, 0.4, 0), "bodyr": Vector3(0.15, 0, 0), "head": Vector3(0.1, 0, 0), "antx": -0.15})
			var peak := _w(P0, 0.62, -0.08, -0.1, -0.2, 0.18, {"body": B + Vector3(0, 0.7, 0), "bodyr": Vector3(0.2, 0, 0), "head": Vector3(0.15, 0, 0), "antx": -0.2, "flare": 0.5})
			var P := M.keys([[0.0, P0], [0.7 * w, wide], [w, peak, 1], [maxf(L - 0.7, w + 0.1), peak], [maxf(L, w + 0.3), P0]], t)
			var env := smoothstep(0.75 * w, w + 0.2, t) * (1.0 - smoothstep(L - 1.3, L - 0.5, t))
			if env > 0.0:
				P["fa"] = float(P["fa"]) + 0.07 * env * sin(t * 19.0)
				P["fm"] = float(P["fm"]) + 0.05 * env * sin(t * 23.0 + 1.0)
				P["ft"] = float(P["ft"]) + 0.07 * env * sin(t * 27.0 + 2.0)
				P["ha"] = float(P["ha"]) + 0.06 * env * sin(t * 21.0 + 0.7)
				P["body"] = (P["body"] as Vector3) + Vector3(0.12 * sin(t * 31.0), 0.1 * sin(t * 24.0), 0.0) * env
				P["head"] = (P["head"] as Vector3) + Vector3(0.0, 0.12 * sin(t * 17.0), 0.06 * sin(t * 13.0)) * env
			return P
		"dive":
			var raise := _w(P0, 0.95, -0.15, -0.2, 0.05, 0.1, {"body": B + Vector3(0, 0.3, 0.2), "bodyr": Vector3(0.1, 0, 0)})
			var tuck := _w(P0, 0.4, 0.05, 0.1, 1.0, 0.0, {"body": B + Vector3(0, -0.2, -0.3), "bodyr": Vector3(-0.55, 0, 0), "head": Vector3(0.45, 0, 0), "antx": 0.85,
				"abd": Vector3(0.15, 0, 0)})
			var tk := tuck
			tk = M.over(tk, {"hs": 1.1, "ha": 0.5, "hm": 0.05})
			var P := M.keys([[0.0, P0], [0.6 * w, raise], [w + 0.15, tk, 1], [maxf(L - 0.4, w + 0.3), tk], [maxf(L, w + 0.6), P0]], t)
			var fl := 0.03 * sin(t * 15.0) * smoothstep(w, w + 0.4, t)
			P["fa"] = float(P["fa"]) + fl
			P["ha"] = float(P["ha"]) - fl
			return P
		"roar":
			var spread := _w(P0, 0.5, -0.05, -0.1, -0.32, 0.2, {"body": B + Vector3(0, 1.0, 0.6), "bodyr": Vector3(0.32, 0, 0), "head": Vector3(0.42, 0, 0),
				"antx": -0.35, "flare": 0.8})
			var P := M.keys([[0.0, P0], [0.8 * w, spread], [maxf(L - 0.6, w + 0.1), spread], [maxf(L, w + 0.5), P0]], t)
			if t > w and t < L - 0.5:
				var q := smoothstep(w, w + 0.3, t)
				P["fa"] = float(P["fa"]) + 0.05 * q * sin(t * 14.0)
				P["ft"] = float(P["ft"]) + 0.07 * q * sin(t * 16.0)
				P["head"] = (P["head"] as Vector3) + Vector3(0.0, 0.1 * sin(t * 9.0), 0.04 * sin(t * 13.0)) * q
			return P
	return P0


## Limp wings, the fall, the crash and lying with the wings spread on the ground.
static func _dead(a: Dictionary, c: Dictionary, P0: Dictionary, ev: Array) -> Dictionary:
	var dt_: float = c["dead_t"]
	if not bool(a["dead_seen"]):
		a["dead_seen"] = true
		a["dair"] = float(a["air_w"]) > 0.5
	var dair: bool = a["dair"]
	var crash := 2.3 if dair else 1.0
	var low := Vector3(0.0, 2.75, BODY0.z)
	var sprawl := {"body": low, "bodyr": Vector3(-0.1, 0.1, 0.04), "abd": Vector3(0.08, 0, 0), "head": Vector3(-0.3, 0.35, 0.05), "antx": 0.5,
		"fa": -0.1, "fm": -0.01, "ft": -0.01, "fs": 0.04, "ftw": 0.0, "ha": -0.15, "hm": -0.01, "hs": 0.08, "htw": 0.0, "flare": 0.0}
	for sd: Array in SIDES:
		var n: String = sd[0]
		var sx: float = sd[1]
		for lg: Array in LEGS:
			var ln: String = lg[0]
			sprawl["t" + ln + n] = Vector3(sx * 7.6, 0.9, BODY0.z + float(lg[1]) + float(lg[2]) * 1.3)
			sprawl["p" + ln + n] = Vector3(sx * 0.5, 1.0, float(lg[3]) * 0.6)
	var settle := M.over(P0, sprawl)
	var impact := M.over(settle, {"body": low + Vector3(0, -0.45, 0.0), "fa": -0.4, "ha": -0.4, "bodyr": Vector3(-0.15, 0.1, 0.0)})
	var bounce := M.over(settle, {"body": low + Vector3(0, 0.5, 0.0), "fa": 0.18, "ha": 0.15, "ft": 0.1})
	var P: Dictionary
	if dair:
		var limp := _w(P0, 1.0, 0.4, 0.6, 0.3, 0.0, {"body": BODY0 + Vector3(0, 0.0, 0), "bodyr": Vector3(-0.5, 0.2, 0.45), "head": Vector3(-0.2, 0.2, 0.0), "antx": 0.9})
		var tumble := _w(P0, 0.7, 0.5, 0.7, 0.5, 0.3, {"bodyr": Vector3(-0.95, 0.3, 0.9), "head": Vector3(-0.4, 0.0, 0.0), "antx": 1.0})
		var tumble2 := _w(P0, 1.1, 0.4, 0.7, 0.2, -0.2, {"bodyr": Vector3(-0.75, 0.1, -0.45), "head": Vector3(-0.4, 0.0, 0.0), "antx": 1.0})
		P = M.keys([[0.0, P0], [0.45, limp], [1.4, tumble], [crash - 0.1, tumble2], [crash, impact, 1], [crash + 0.35, bounce], [crash + 1.1, settle, 2]], dt_)
		if dt_ < crash:
			P["fa"] = float(P["fa"]) + 0.14 * sin(dt_ * 8.0) * (1.0 - dt_ / crash)
			P["ha"] = float(P["ha"]) + 0.12 * sin(dt_ * 7.0 + 1.0) * (1.0 - dt_ / crash)
	else:
		var buckle := M.over(P0, {"body": Vector3(0.0, 4.4, BODY0.z), "bodyr": Vector3(-0.2, 0, 0.1), "fa": 0.0, "ha": 0.0, "fm": -0.1, "ft": -0.15, "head": Vector3(-0.2, 0.2, 0.0)})
		P = M.keys([[0.0, P0], [0.5, buckle], [crash, impact, 1], [crash + 0.35, bounce], [crash + 1.1, settle, 2]], dt_)
	if dt_ >= crash and not bool(a["fell"]):
		a["fell"] = true
		ev.append("step")
	return P


static func pose(a: Dictionary, c: Dictionary, dt: float, ev: Array) -> void:
	var aw: float = a["air_w"]
	var Pg := _ground(a, c, dt, ev)
	var Pa := _air(a, c, dt)
	var P := M.mix(Pg, Pa, aw)
	if float(c["aw"]) > 0.0 and not c["dead"]:
		P = M.mix(P, _action(a, c, P), float(c["aw"]))
	# look and flinch
	P["head"] = (P["head"] as Vector3) + Vector3(float(c["lp"]) * 0.7, float(c["ly"]) * 0.8, 0.0)
	var fl: float = c["flinch"]
	if fl > 0.001:
		P["fa"] = float(P["fa"]) + 0.45 * fl
		P["ha"] = float(P["ha"]) + 0.4 * fl
		P["bodyr"] = (P["bodyr"] as Vector3) + Vector3(0.18, 0.05, 0.06) * fl
		P["head"] = (P["head"] as Vector3) + Vector3(0.25, 0.3, 0.0) * fl
	if c["dead"]:
		P = _dead(a, c, P, ev)
	else:
		a["fell"] = false
		a["dead_seen"] = false
	a["flare"] = float(P.get("flare", 0.0))
	a["heat"] = 0.0
	_bones(a, c, P)
	M.limbs(a, P)


static func _wing_rot(sx: float, fa: float, sw: float, tw: float) -> Quaternion:
	return Quaternion(Vector3.BACK, sx * fa) * Quaternion(Vector3.UP, -sx * sw) * Quaternion(Vector3.RIGHT, tw)


static func _bones(a: Dictionary, c: Dictionary, P: Dictionary) -> void:
	var bi: Dictionary = a["bi"]
	var rest: Array[Vector3] = a["rest"]
	var clock: float = c["clock"]
	M.pose_bone(a, 0, Vector3.ZERO, Quaternion.IDENTITY)
	M.pose_bone(a, bi["Body"], P["body"], Quaternion.from_euler(P["bodyr"]))
	M.pose_bone(a, bi["Abdomen"], rest[bi["Abdomen"]], Quaternion.from_euler(P["abd"]))
	M.pose_bone(a, bi["Head"], rest[bi["Head"]], Quaternion.from_euler(P["head"]))
	var antx: float = P["antx"]
	for e: Array in a["ants"]:
		var sx: float = e[3]
		var wv := sin(clock * 1.3 + sx * 1.1)
		var b1: int = e[0]
		var b2: int = e[1]
		var b3: int = e[2]
		M.pose_bone(a, b1, rest[b1], Quaternion.from_euler(Vector3(antx + 0.05 * wv, 0.0, sx * 0.05 * wv)))
		M.pose_bone(a, b2, rest[b2], Quaternion.from_euler(Vector3(0.1 * sin(clock * 1.7 + 1.0 + sx), 0.0, sx * 0.06 * wv)))
		M.pose_bone(a, b3, rest[b3], Quaternion.from_euler(Vector3(0.14 * sin(clock * 2.1 + sx), 0.0, 0.0)))
	var fa: float = P["fa"]
	var fm: float = P["fm"]
	var ft: float = P["ft"]
	var fs: float = P["fs"]
	var ftw: float = P["ftw"]
	for e: Array in a["fw"]:
		var sx: float = e[3]
		var b1: int = e[0]
		var b2: int = e[1]
		var b3: int = e[2]
		M.pose_bone(a, b1, rest[b1], _wing_rot(sx, fa, fs, ftw))
		M.pose_bone(a, b2, rest[b2], Quaternion(Vector3.BACK, sx * fm) * Quaternion(Vector3.UP, -sx * fs * 0.12))
		M.pose_bone(a, b3, rest[b3], Quaternion(Vector3.BACK, sx * ft) * Quaternion(Vector3.UP, -sx * fs * 0.1))
	var ha: float = P["ha"]
	var hm: float = P["hm"]
	var hs: float = P["hs"]
	var htw: float = P["htw"]
	for e: Array in a["hw"]:
		var sx: float = e[2]
		var b1: int = e[0]
		var b2: int = e[1]
		M.pose_bone(a, b1, rest[b1], _wing_rot(sx, ha, hs, htw))
		M.pose_bone(a, b2, rest[b2], Quaternion(Vector3.BACK, sx * hm) * Quaternion(Vector3.UP, -sx * hs * 0.1))
