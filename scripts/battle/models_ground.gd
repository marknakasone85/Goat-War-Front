extends RefCounted
## Ground vehicles: main battle tank, light tank, IFV, 8x8 armoured car, light utility 4x4, anti-air tank.
## models.gd calls build(id, data) once per vehicle id and caches the tree; every mesh is left without
## materials (models.gd dresses each copy with the camouflage and team colour).
## Coordinates: metres, the origin on the ground under the middle, facing -Z, +X right.

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB

const OLIVE := Color(0.29, 0.3, 0.2)        # canvas bags and tarps
const TAN := Color(0.48, 0.42, 0.31)
const BLACK := Color(0.045, 0.045, 0.045)
const LENS := Color(0.85, 0.85, 0.78)
const RED_LAMP := Color(0.8, 0.06, 0.03)
const AMBER := Color(0.95, 0.55, 0.08)


static func build(id: String, d: Dictionary) -> Node3D:
	match id:
		"light_tank":
			return light_tank(d)
		"ifv":
			return ifv(d)
		"apc":
			return apc(d)
		"jeep":
			return jeep(d)
		"spaag":
			return spaag(d)
	return mbt(d)


# ================================================================= running gear
## Road wheels, sprockets and idlers are drawn into the (skinned) hull mesh, each on its own bone; Wheel0..N are
## plain Node3Ds exactly where the data puts them (animate_vehicle moves them and copies them to the bones).
## Return rollers are static. The two track belts are meshes "TrackL"/"TrackR" (moving-track material: instance
## uniforms scroll, offs_a, offs_b). Returns the bone list for K.skinned_mesh().
## g: tw track width, t track thickness, spr / idl Vector3(z, y, r), rr return roller z list, rr_r radius.
static func running_gear(root: Node3D, d: Dictionary, g: Dictionary, hull) -> Array:
	var wheels: Array = d["wheels"]
	var wr: float = d["wheel_r"]
	var t: float = g["t"]
	var tw: float = g["tw"]
	var rw := wr - t
	var spr: Vector3 = g["spr"]
	var idl: Vector3 = g["idl"]
	var rr_r: float = g.get("rr_r", 0.09)
	var bones := [["Hull", -1, Transform3D.IDENTITY]]
	for i in wheels.size():
		var p: Vector3 = wheels[i]
		K.node(root, "Wheel%d" % i, p)
		hull.bone = bones.size()
		bones.append(["Wheel%d" % i, 0, Transform3D(Basis.IDENTITY, p)])
		hull.push_at(p)
		road_wheel(hull, rw, tw * 0.9, p.x < 0.0, true)
		hull.pop()
	hull.bone = 0
	for side in [-1.0, 1.0]:
		var xs: float = absf((wheels[0] as Vector3).x) * side
		var zs: Array = []
		for p: Vector3 in wheels:
			if signf(p.x) == side:
				zs.append(p.z)
		zs.sort()
		var circles: Array = [Vector3(idl.x, idl.y, idl.z), Vector3(spr.x, spr.y, spr.z)]
		for z in zs:
			circles.append(Vector3(z, wr, rw))
		hull.steel(0.2)
		for z: float in g.get("rr", []):
			var f := (z - idl.x) / (spr.x - idl.x)
			var top := lerpf(idl.y + idl.z, spr.y + spr.z, f)
			circles.append(Vector3(z, top - rr_r, rr_r))
			hull.paint(0.8)
			hull.cyl(Vector3(xs - side * tw * 0.42, top - rr_r, z), Vector3(xs + side * tw * 0.2, top - rr_r, z), rr_r, 10)
			hull.dark(0.12)
			hull.cyl(Vector3(xs - side * tw * 0.65, top - rr_r, z), Vector3(xs - side * tw * 0.42, top - rr_r, z), rr_r * 0.4, 6)
		var lr := "L" if side < 0.0 else "R"
		var belt := belt_mesh(circles, xs - tw * 0.5, xs + tw * 0.5, t, zs, wr, rw)
		K.mesh_node(root, "Track" + lr, belt)
		for part in ["Sprocket", "Idler"]:
			var c: Vector3 = spr if part == "Sprocket" else idl
			hull.bone = bones.size()
			bones.append([part + lr, 0, Transform3D(Basis.IDENTITY, Vector3(xs, c.y, c.x))])
			hull.push_at(Vector3(xs, c.y, c.x))
			if part == "Sprocket":
				sprocket(hull, c.z, tw, side < 0.0)
			else:
				road_wheel(hull, c.z, tw * 0.85, side < 0.0, false)
			hull.pop()
		hull.bone = 0
		# final drive housing and idler arm (static, in the hull)
		hull.paint(0.75)
		hull.cyl(Vector3(xs - side * tw * 0.75, spr.y, spr.x), Vector3(xs - side * tw * 0.35, spr.y, spr.x), spr.z * 0.55, 12)
		hull.cyl(Vector3(xs - side * tw * 0.75, idl.y, idl.x), Vector3(xs - side * tw * 0.4, idl.y, idl.x), idl.z * 0.35, 10)
	return bones


## Wheels of a wheeled vehicle drawn into its skinned hull (one bone each); Wheel0..N are plain Node3Ds.
static func wheel_set(root: Node3D, d: Dictionary, h, width: float, rim: float, lugs: int) -> Array:
	var wheels: Array = d["wheels"]
	var wr: float = d["wheel_r"]
	var bones := [["Hull", -1, Transform3D.IDENTITY]]
	for i in wheels.size():
		var p: Vector3 = wheels[i]
		K.node(root, "Wheel%d" % i, p)
		h.bone = bones.size()
		bones.append(["Wheel%d" % i, 0, Transform3D(Basis.IDENTITY, p)])
		h.push_at(p)
		tyre(h, wr, width, rim, p.x < 0.0, lugs)
		h.pop()
	h.bone = 0
	return bones


## A dual road wheel (two rubber-tyred discs with a gap for the track's guide horns) about the X axis,
## hub facing outwards (-X for the left side). tyred = false: a steel idler.
static func road_wheel(b, r: float, w: float, left: bool, tyred: bool) -> void:
	var st: Array = b.state()
	b.base(0.92)
	var hw := w * 0.5
	var g := w * 0.1
	var prof := PackedVector2Array([
		Vector2(0, g * 0.5 + 0.02), Vector2(r * 0.55, g * 0.5), Vector2(r - 0.055, g * 0.5), Vector2(r - 0.02, g * 0.5 + 0.012),
		Vector2(r, g * 0.5 + 0.03), Vector2(r, hw - 0.03), Vector2(r - 0.02, hw - 0.012), Vector2(r - 0.055, hw),
		Vector2(r * 0.84, hw - 0.012), Vector2(r * 0.64, hw - 0.045), Vector2(r * 0.38, hw - 0.03), Vector2(r * 0.27, hw + 0.015),
		Vector2(r * 0.17, hw + 0.03), Vector2(0, hw + 0.03)])
	var rub := [Color(0.06, 0.06, 0.06, 0.0), Color(0.86, 0.0, 0.0, 0.0)]
	var stl := [Color(0.34, 0.33, 0.31, 0.0), Color(0.38, 0.85, 0.0, 0.0)]
	var rim := rub if tyred else stl
	var mats := [null, null, rim, rim, rim, rim, rim, null, null, null, null, null, null]
	# the inner disc is hidden behind the outer one: a plainer profile
	var inner := PackedVector2Array([Vector2(r - 0.055, -hw), Vector2(r, -hw + 0.03), Vector2(r, -g * 0.5 - 0.03),
		Vector2(r - 0.055, -g * 0.5), Vector2(r * 0.5, -g * 0.5 - 0.01), Vector2(0, -g * 0.5 - 0.02)])
	var imats := [rim, rim, rim, null, null]
	b.dirt = 0.45
	if left:
		b.push(Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3.ZERO))
	b.push(Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO))
	b.lathe(prof, 16, true, 38.0, mats)
	b.lathe(inner, 16, true, 38.0, imats)
	b.pop()
	# hub bolts
	b.dark(0.2)
	for i in 6:
		var a := TAU * i / 6.0
		var p := Vector3(hw + 0.02, cos(a) * r * 0.22, sin(a) * r * 0.22)
		b.cyl(p, p + Vector3(0.025, 0, 0), 0.013, 5, true, -1.0, true)
	if left:
		b.pop()
	b.restore(st)


## Drive sprocket: two toothed rings on a dished hub, about the X axis.
static func sprocket(b, r: float, w: float, left: bool) -> void:
	var st: Array = b.state()
	var teeth := 11
	var poly := PackedVector2Array()
	var pitch := TAU / teeth
	for i in teeth:
		var a := pitch * i
		for f: Vector2 in [Vector2(0.0, r - 0.035), Vector2(0.12, r + 0.035), Vector2(0.36, r + 0.035), Vector2(0.5, r - 0.035)]:
			var aa := a + f.x * pitch
			poly.append(Vector2(cos(aa) * f.y, sin(aa) * f.y))
	if left:
		b.push(Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3.ZERO))
	b.base(0.85, 0.5)
	for xx: float in [-w * 0.3, w * 0.18]:
		b.stack_x(poly, [[xx, 0.0], [xx + w * 0.11, 0.0]])
	b.base(0.8)
	b.cyl(Vector3(-w * 0.2, 0, 0), Vector3(w * 0.2, 0, 0), r * 0.82, 16)
	b.push(Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO))
	b.lathe(PackedVector2Array([Vector2(r * 0.8, w * 0.29), Vector2(r * 0.5, w * 0.33), Vector2(r * 0.3, w * 0.42), Vector2(r * 0.12, w * 0.46), Vector2(0, w * 0.46)]), 16)
	b.pop()
	b.dark(0.18)
	for i in 6:
		var a := TAU * i / 6.0
		var p := Vector3(w * 0.37, cos(a) * r * 0.42, sin(a) * r * 0.42)
		b.cyl(p, p + Vector3(0.03, 0, 0), 0.018, 6, true, -1.0, true)
	if left:
		b.pop()
	b.restore(st)


static func _deform(p: Vector2, zs: Array, axle_y: float, rw: float) -> Color:
	var low := clampf((axle_y - p.y) / (rw * 0.85), 0.0, 1.0)
	if low <= 0.0:
		return Color(0, 0, 0, 0)
	var n := zs.size()
	var z := p.x
	if z <= zs[0]:
		return Color(0, 0, 0, low * clampf(1.0 - (zs[0] - z) / 0.7, 0.0, 1.0))
	if z >= zs[n - 1]:
		var k := (n - 1) / 15.0
		return Color(k, k, 0, low * clampf(1.0 - (z - zs[n - 1]) / 0.7, 0.0, 1.0))
	for i in n - 1:
		if z <= zs[i + 1]:
			var w: float = (z - zs[i]) / (zs[i + 1] - zs[i])
			return Color(i / 15.0, (i + 1) / 15.0, w, low)
	return Color(0, 0, 0, 0)


## The track belt: wraps the convex outline of the circles (Vector3(z, y, r): idler, sprocket, road wheels,
## return rollers) with a band of thickness t from x0 to x1. UV.x counts links along the loop, UV.y says which
## face (0..1 ground side across, 2..3 inner side, 5 the edges). CUSTOM0 says which road wheels the bottom run
## follows (the shader lifts it by their suspension offsets). Mesh meta "link" = metres per link.
static func belt_mesh(circles: Array, x0: float, x1: float, t: float, zs: Array, axle_y: float, rw: float) -> ArrayMesh:
	var pts := PackedVector2Array()
	for c: Vector3 in circles:
		for i in 56:
			var a := TAU * i / 56.0
			pts.append(Vector2(c.x + cos(a) * c.z, c.y + sin(a) * c.z))
	var hull := Geometry2D.convex_hull(pts)
	if hull.size() > 2 and hull[0].is_equal_approx(hull[hull.size() - 1]):
		hull.remove_at(hull.size() - 1)
	var area := 0.0
	var nh := hull.size()
	for i in nh:
		var a := hull[i]
		var bb := hull[(i + 1) % nh]
		area += a.x * bb.y - bb.x * a.y
	if area < 0.0:
		hull.reverse()
	var cum := PackedFloat32Array([0.0])
	for i in nh:
		cum.append(cum[i] + hull[i].distance_to(hull[(i + 1) % nh]))
	var L := cum[nh]
	var links := maxi(int(round(L / 0.165)), 8)
	var m := int(ceil(L / 0.085))
	var path := PackedVector2Array()
	var seg := 0
	for k in m:
		var s := L * k / m
		while seg < nh - 1 and cum[seg + 1] < s:
			seg += 1
		var f := (s - cum[seg]) / maxf(cum[seg + 1] - cum[seg], 1e-6)
		path.append(hull[seg].lerp(hull[(seg + 1) % nh], f))
	var nrm := PackedVector2Array()
	for k in m:
		var tg := path[(k + 1) % m] - path[(k - 1 + m) % m]
		nrm.append(Vector2(tg.y, -tg.x).normalized())
	var b := MB.new()
	b.use("track")
	b.raw(Color(1, 1, 1))
	for k in m:
		var k1 := (k + 1) % m
		var u0 := float(k) * links / m
		var u1 := float(k + 1) * links / m
		var i0 := path[k]
		var i1 := path[k1]
		var o0 := i0 + nrm[k] * t
		var o1 := i1 + nrm[k1] * t
		var c0 := _deform(i0, zs, axle_y, rw)
		var c1 := _deform(i1, zs, axle_y, rw)
		var n0 := Vector3(0, nrm[k].y, nrm[k].x)
		var n1 := Vector3(0, nrm[k1].y, nrm[k1].x)
		var cc := [c0, c0, c1, c1]
		b.quad_raw([Vector3(x0, o0.y, o0.x), Vector3(x1, o0.y, o0.x), Vector3(x1, o1.y, o1.x), Vector3(x0, o1.y, o1.x)],
			[n0, n0, n1, n1], [Vector2(u0, 0.0), Vector2(u0, 1.0), Vector2(u1, 1.0), Vector2(u1, 0.0)], cc, n0 + n1)
		b.quad_raw([Vector3(x0, i0.y, i0.x), Vector3(x1, i0.y, i0.x), Vector3(x1, i1.y, i1.x), Vector3(x0, i1.y, i1.x)],
			[-n0, -n0, -n1, -n1], [Vector2(u0, 2.0), Vector2(u0, 3.0), Vector2(u1, 3.0), Vector2(u1, 2.0)], cc, -(n0 + n1))
		for sx: float in [x0, x1]:
			var sn := Vector3(signf(sx - (x0 + x1) * 0.5), 0, 0)
			b.quad_raw([Vector3(sx, i0.y, i0.x), Vector3(sx, o0.y, o0.x), Vector3(sx, o1.y, o1.x), Vector3(sx, i1.y, i1.x)],
				[sn, sn, sn, sn], [Vector2(u0, 5.0), Vector2(u0, 5.0), Vector2(u1, 5.0), Vector2(u1, 5.0)], [c0, c0, c1, c1], sn)
	var mesh := b.commit("track")
	mesh.set_meta("link", L / links)
	var aabb := mesh.get_aabb()
	mesh.custom_aabb = aabb.grow(0.4)
	return mesh


## A rubber tyre on a steel rim about the X axis, hub outwards (+X, or -X when left). Chunky staggered lugs.
static func tyre(b, R: float, W: float, rim_r: float, left: bool, lugs := 18) -> void:
	var st: Array = b.state()
	b.dirt = 0.8
	var hw := W * 0.5
	var prof := PackedVector2Array([
		Vector2(0, -hw * 0.35), Vector2(rim_r * 0.9, -hw * 0.4), Vector2(rim_r, -hw + 0.03), Vector2(rim_r + 0.025, -hw),
		Vector2(R - 0.08, -hw - 0.012), Vector2(R - 0.025, -hw * 0.86), Vector2(R - 0.012, -hw * 0.7), Vector2(R - 0.012, hw * 0.7),
		Vector2(R - 0.025, hw * 0.86), Vector2(R - 0.08, hw + 0.012), Vector2(rim_r + 0.025, hw), Vector2(rim_r, hw - 0.03),
		Vector2(rim_r * 0.92, hw - 0.09), Vector2(rim_r * 0.62, hw - 0.08), Vector2(rim_r * 0.4, hw - 0.04), Vector2(rim_r * 0.3, hw + 0.01),
		Vector2(rim_r * 0.16, hw + 0.03), Vector2(0, hw + 0.03)])
	var rub := [Color(0.055, 0.055, 0.055, 0.0), Color(0.9, 0.0, 0.0, 0.0)]
	var mats := [null, null, rub, rub, rub, rub, rub, rub, rub, rub, null, null, null, null, null, null, null]
	if left:
		b.push(Transform3D(Basis.from_scale(Vector3(-1, 1, 1)), Vector3.ZERO))
	b.base(0.9, 0.55)
	b.push(Transform3D(Basis(Vector3.BACK, -PI * 0.5), Vector3.ZERO))
	b.lathe(prof, 22, true, 40.0, mats)
	b.pop()
	# tread lugs: two staggered rows, slanted like a chevron
	b.rubber()
	var lug_h := 0.028
	for row in 2:
		var hx := (-1.0 if row == 0 else 1.0) * hw * 0.36
		for i in lugs:
			var a := TAU * (i + row * 0.5) / lugs
			b.push(Transform3D(Basis(Vector3.RIGHT, a), Vector3.ZERO))
			b.push(Transform3D(Basis(Vector3.UP, 0.32 * (1.0 if row == 0 else -1.0)), Vector3(hx, R - 0.012 + lug_h * 0.5, 0)))
			b.box(Vector3.ZERO, Vector3(hw * 0.62, lug_h, TAU * R / lugs * 0.46))
			b.pop()
			b.pop()
	# hub nuts
	b.steel(0.3)
	for i in 8:
		var a := TAU * i / 8.0
		var p := Vector3(hw + 0.005, cos(a) * rim_r * 0.34, sin(a) * rim_r * 0.34)
		b.cyl(p, p + Vector3(0.025, 0, 0), 0.014, 6, true, -1.0, true)
	b.base(0.7)
	b.cyl(Vector3(hw + 0.02, 0, 0), Vector3(hw + 0.06, 0, 0), rim_r * 0.14, 10, true, rim_r * 0.1)
	if left:
		b.pop()
	b.restore(st)


# ================================================================= small details
## Smoke grenade launchers: n tubes in two rows, firing forward-up and out to `side`.
static func smoke_launchers(b, pos: Vector3, side: float, n := 4, yaw := 0.45) -> void:
	var s: Array = b.state()
	b.push_at(pos, Basis(Vector3.UP, -side * yaw) * Basis(Vector3.RIGHT, 0.5))
	b.paint(0.75)
	var per_row := (n + 1) >> 1
	b.bbox(Vector3(0, -0.02, 0.06), Vector3(0.09 * per_row + 0.06, 0.1, 0.12), 0.015)
	for i in n:
		var col_i := i % per_row
		var row := 1 if i >= per_row else 0
		var x := (col_i - (per_row - 1) * 0.5) * 0.09
		var y := row * 0.085
		b.paint(0.8)
		b.cyl(Vector3(x, y, 0.02), Vector3(x, y, -0.2), 0.036, 8)
		b.dark(0.05)
		b.cyl(Vector3(x, y, -0.2), Vector3(x, y, -0.202), 0.028, 8)
	b.pop()
	b.restore(s)


static func headlight(b, pos: Vector3, guard := true, w := 0.2) -> void:
	var s: Array = b.state()
	b.paint(0.85)
	b.bbox(pos, Vector3(w, 0.13, 0.13), 0.02)
	b.lamp(LENS, 0.04)
	b.cyl(pos + Vector3(-w * 0.22, 0, -0.06), pos + Vector3(-w * 0.22, 0, -0.072), 0.045, 10)
	b.lamp(AMBER, 0.08)
	b.cyl(pos + Vector3(w * 0.27, 0, -0.06), pos + Vector3(w * 0.27, 0, -0.072), 0.025, 8)
	if guard:
		b.paint(0.7)
		for x: float in [-w * 0.5, w * 0.5]:
			b.box(pos + Vector3(x, 0.02, -0.1), Vector3(0.015, 0.015, 0.1))
		b.box(pos + Vector3(0, 0.075, -0.14), Vector3(w + 0.015, 0.015, 0.015))
		b.box(pos + Vector3(0, -0.03, -0.14), Vector3(w + 0.015, 0.015, 0.015))
	b.restore(s)


static func tail_light(b, pos: Vector3) -> void:
	var s: Array = b.state()
	b.paint(0.8)
	b.bbox(pos, Vector3(0.16, 0.1, 0.06), 0.015)
	b.lamp(RED_LAMP, 0.15)
	b.box(pos + Vector3(-0.035, 0, 0.032), Vector3(0.05, 0.05, 0.008))
	b.lamp(AMBER, 0.08)
	b.box(pos + Vector3(0.04, 0, 0.032), Vector3(0.04, 0.04, 0.008))
	b.restore(s)


## A periscope / vision block: armoured head with a glass face looking along `dir` (horizontal).
static func periscope(b, pos: Vector3, yaw := 0.0, w := 0.16) -> void:
	var s: Array = b.state()
	b.push_at(pos, Basis(Vector3.UP, yaw))
	b.paint(0.85)
	b.bbox(Vector3(0, 0.045, 0), Vector3(w, 0.09, 0.1), 0.012)
	b.use("glass")
	b.box(Vector3(0, 0.05, -0.051), Vector3(w * 0.8, 0.05, 0.004))
	b.pop()
	b.restore(s)


static func antenna(b, pos: Vector3, h := 2.2, r := 0.006) -> void:
	var s: Array = b.state()
	b.dark(0.1)
	b.cyl(pos, pos + Vector3(0, 0.12, 0), 0.035, 8)
	b.cyl(pos + Vector3(0, 0.12, 0), pos + Vector3(0, 0.2, 0), 0.02, 6)
	b.cyl(pos + Vector3(0, 0.2, 0), pos + Vector3(0, h, 0), r * 1.4, 4, true, r * 0.6)
	b.restore(s)


## A grille: dark opening with n slats running along x (size: x, z) on top of a deck at height y.
static func grille(b, c: Vector3, sx: float, sz: float, n: int, across := true) -> void:
	var s: Array = b.state()
	b.dark(0.05)
	b.box(c + Vector3(0, 0.005, 0), Vector3(sx, 0.01, sz))
	b.paint(0.8)
	b.bbox(c + Vector3(-sx * 0.5 - 0.02, 0.02, 0), Vector3(0.04, 0.04, sz + 0.04), 0.008)
	b.bbox(c + Vector3(sx * 0.5 + 0.02, 0.02, 0), Vector3(0.04, 0.04, sz + 0.04), 0.008)
	b.bbox(c + Vector3(0, 0.02, -sz * 0.5 - 0.02), Vector3(sx, 0.04, 0.04), 0.008)
	b.bbox(c + Vector3(0, 0.02, sz * 0.5 + 0.02), Vector3(sx, 0.04, 0.04), 0.008)
	for i in n:
		if across:
			var z := -sz * 0.5 + sz * (i + 0.5) / n
			b.box(c + Vector3(0, 0.022, z), Vector3(sx, 0.012, sz / n * 0.45))
		else:
			var x := -sx * 0.5 + sx * (i + 0.5) / n
			b.box(c + Vector3(x, 0.022, 0), Vector3(sx / n * 0.45, 0.012, sz))
	b.restore(s)


## A machine gun along -Z: receiver at pos, muzzle at pos + (0, 0, -len). heavy: a .50 with a ribbed barrel.
static func mg(b, pos: Vector3, length := 1.1, heavy := false) -> void:
	var s: Array = b.state()
	var gm := Color(0.11, 0.11, 0.105)
	b.raw(gm, 0.45, 0.6)
	var rs := 1.4 if heavy else 1.0
	b.bbox(pos + Vector3(0, 0, 0.18 * rs), Vector3(0.09 * rs, 0.11 * rs, 0.42 * rs), 0.012)
	b.bbox(pos + Vector3(0, -0.02, 0.45 * rs), Vector3(0.06, 0.09, 0.16 * rs), 0.01)      # back plate / grips
	b.cyl(pos + Vector3(0, 0.01, 0.0), pos + Vector3(0, 0.01, -length * 0.55), 0.03 * rs, 10)
	b.cyl(pos + Vector3(0, 0.01, -length * 0.55), pos + Vector3(0, 0.01, -length), 0.016 * rs, 8)
	if heavy:
		b.cyl(pos + Vector3(0, 0.01, -length + 0.06), pos + Vector3(0, 0.01, -length), 0.028, 8)
		b.bbox(pos + Vector3(0, 0.08, 0.02), Vector3(0.06, 0.04, 0.12), 0.008)
	b.raw(OLIVE.darkened(0.25), 0.8)
	b.bbox(pos + Vector3(-0.12 * rs, -0.06, 0.15), Vector3(0.13 * rs, 0.16 * rs, 0.26 * rs), 0.015)   # ammo can
	b.restore(s)


static func tow_hook(b, pos: Vector3, back := false) -> void:
	var s: Array = b.state()
	var dz := 0.06 if back else -0.06
	b.paint(0.7)
	b.bbox(pos, Vector3(0.12, 0.16, 0.1), 0.02)
	b.steel(0.25)
	b.cyl(pos + Vector3(-0.05, 0, dz), pos + Vector3(0.05, 0, dz), 0.03, 8)
	b.restore(s)


## Bags, rolls and boxes stowed on a vehicle (raw canvas colours), between corners a and b.
static func stowage(b, c: Vector3, size: Vector3, seed_i: int) -> void:
	var s: Array = b.state()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_i
	var x := -size.x * 0.5
	while x < size.x * 0.5 - 0.15:
		var w := minf(rng.randf_range(0.25, 0.6), size.x * 0.5 - x)
		var h := rng.randf_range(0.5, 1.0) * size.y
		var cols := [OLIVE, TAN, OLIVE.darkened(0.2), Color(0.25, 0.27, 0.2)]
		b.raw(cols[rng.randi() % cols.size()], 0.92)
		if rng.randf() < 0.35:
			b.cyl(c + Vector3(x, -size.y * 0.5 + h * 0.5, -size.z * 0.45), c + Vector3(x, -size.y * 0.5 + h * 0.5, size.z * 0.45), h * 0.5, 8)
			x += h
		else:
			b.bbox(c + Vector3(x + w * 0.5, -size.y * 0.5 + h * 0.5, rng.randf_range(-0.05, 0.05)), Vector3(w * 0.95, h, size.z * rng.randf_range(0.7, 0.95)), minf(0.06, h * 0.3))
			x += w
	b.restore(s)


## A ribbon in team colour around a stack_y polygon (e.g. a turret band): heights y0..y1 with insets i0, i1.
static func band(b, poly: PackedVector2Array, y0: float, y1: float, i0: float, i1: float) -> void:
	var s: Array = b.state()
	b.team()
	b.stack_y(poly, [[y0, i0 - 0.008], [y1, i1 - 0.008]], false, false)
	b.restore(s)


static func markers_common(root: Node3D, cam: Vector3, exhausts: Array, fire: Vector3) -> void:
	K.marker(root, "CamTarget", cam)
	for i in exhausts.size():
		var e: Array = exhausts[i]
		K.marker(root, "Exhaust" if i == 0 else "Exhaust%d" % (i + 1), e[0], K.facing(e[1]))
	K.marker(root, "EngineFire", fire)


# ================================================================= main battle tank
static func mbt(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "mbt"
	var h := MB.new()
	h.skinned = true
	h.paint()
	# lower hull between the tracks
	var low := PackedVector2Array([Vector2(-3.2, 0.46), Vector2(3.35, 0.46), Vector2(3.62, 0.66), Vector2(3.62, 1.02), Vector2(-3.66, 1.02)])
	h.stack_x(low, [[-1.08, 0.0], [1.08, 0.0]])
	# upper hull: sponsons over the tracks, glacis, deck
	var up := PackedVector2Array([Vector2(-3.74, 1.0), Vector2(3.68, 1.0), Vector2(3.68, 1.5), Vector2(3.6, 1.6), Vector2(-2.3, 1.6), Vector2(-3.74, 1.2)])
	h.stack_x(up, [[-1.72, 0.035], [-1.685, 0.0], [1.685, 0.0], [1.72, 0.035]])
	# turret ring
	h.paint(0.7)
	h.cyl(Vector3(0, 1.59, 0.4), Vector3(0, 1.65, 0.4), 1.14, 28)
	# driver's hatch and periscopes
	h.paint(0.95)
	h.cyl(Vector3(0, 1.6, -1.95), Vector3(0, 1.66, -1.95), 0.33, 16)
	h.bbox(Vector3(0.18, 1.67, -1.95), Vector3(0.16, 0.04, 0.12), 0.01)
	for i in 3:
		periscope(h, Vector3((i - 1) * 0.21, 1.57, -2.34), 0.0, 0.17)
	# headlights, tow hooks, mudflaps on the nose
	for sx: float in [-1.0, 1.0]:
		headlight(h, Vector3(sx * 1.42, 1.34, -3.47), true)
		tow_hook(h, Vector3(sx * 0.72, 1.08, -3.78))
		h.rubber()
		h.box(Vector3(sx * 1.45, 0.93, -3.725), Vector3(0.6, 0.14, 0.02))
		h.box(Vector3(sx * 1.45, 0.93, 3.69), Vector3(0.6, 0.14, 0.02))
		h.paint()
		# side skirts: heavy panels in front, thinner ones behind, rubber strip along the bottom
		var zs := [-3.6, -2.62, -1.64, -0.66, 0.32, 1.3, 2.28, 3.1]
		for i in zs.size() - 1:
			var thick := 0.075 if i < 2 else 0.045
			var c := Vector3(sx * (1.755 + thick * 0.5), 0.8, (zs[i] + zs[i + 1]) * 0.5)
			h.bbox(c, Vector3(thick, 0.44, zs[i + 1] - zs[i] - 0.018), 0.012)
			h.dark(0.22)
			for k in 3:
				h.box(c + Vector3(sx * (thick * 0.5 + 0.006), 0.15, (k - 1) * 0.3), Vector3(0.012, 0.035, 0.035))
			h.paint()
		h.rubber()
		h.box(Vector3(sx * 1.77, 0.56, -0.25), Vector3(0.03, 0.06, 6.7))
		h.paint()
		# fuel caps and lifting eyes
		h.paint(0.8)
		h.cyl(Vector3(sx * 1.48, 1.6, 1.15), Vector3(sx * 1.48, 1.63, 1.15), 0.09, 10)
		h.bbox(Vector3(sx * 1.6, 1.62, -2.6), Vector3(0.05, 0.08, 0.14), 0.01)
		h.bbox(Vector3(sx * 1.6, 1.62, 3.4), Vector3(0.05, 0.08, 0.14), 0.01)
		# engine deck grilles
		grille(h, Vector3(sx * 0.78, 1.6, 2.55), 1.05, 1.55, 11)
		tail_light(h, Vector3(sx * 1.5, 1.42, 3.7))
	# rear plate: big exhaust grille, infantry phone, tow pintle
	h.dark(0.05)
	h.box(Vector3(0, 1.24, 3.69), Vector3(1.4, 0.4, 0.02))
	h.paint(0.85)
	for i in 6:
		h.box(Vector3(0, 1.08 + i * 0.065, 3.705), Vector3(1.4, 0.022, 0.03))
	h.bbox(Vector3(1.05, 1.2, 3.72), Vector3(0.22, 0.26, 0.1), 0.02)
	tow_hook(h, Vector3(0, 0.8, 3.66), true)
	h.paint(0.9)
	h.bbox(Vector3(0, 1.6, 2.55), Vector3(0.3, 0.05, 1.6), 0.015)
	# team marks on the front and back
	h.team()
	h.box(Vector3(-1.1, 1.1, -3.748), Vector3(0.36, 0.14, 0.006))
	h.box(Vector3(-0.95, 1.4, 3.692), Vector3(0.36, 0.14, 0.006))
	var bones := running_gear(root, d, {"tw": 0.6, "t": 0.07, "spr": Vector3(3.38, 0.6, 0.3), "idl": Vector3(-3.43, 0.6, 0.25),
		"rr": [-1.75, 0.0, 1.7], "rr_r": 0.09}, h)
	K.skinned_mesh(root, "Body", h.commit("mbt_hull"), bones)

	# ---------------- turret
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.paint()
	var tp := PackedVector2Array([Vector2(-0.5, -1.82), Vector2(0.5, -1.82), Vector2(1.32, -1.5), Vector2(1.45, -1.25),
		Vector2(1.45, 0.95), Vector2(1.3, 1.2), Vector2(1.22, 1.8), Vector2(-1.22, 1.8), Vector2(-1.3, 1.2), Vector2(-1.45, 0.95),
		Vector2(-1.45, -1.25), Vector2(-1.32, -1.5)])
	t.stack_y(tp, [[-0.02, 0.12], [0.1, 0.0], [0.66, 0.06], [0.82, 0.2]])
	band(t, tp, 0.3, 0.42, 0.0214, 0.0343)
	# wedge-shaped add-on armour on both front cheeks, the mantlet recessed between them
	for sx: float in [-1.0, 1.0]:
		var wedge := PackedVector2Array([Vector2(sx * 0.5, -1.8), Vector2(sx * 0.53, -2.22), Vector2(sx * 1.38, -1.52), Vector2(sx * 1.3, -1.47)])
		t.paint(0.97)
		t.stack_y(wedge, [[0.06, 0.02], [0.1, 0.0], [0.7, 0.02], [0.76, 0.06]])
		t.dark(0.2)
		for k in 3:
			var f := 0.25 + 0.25 * k
			var p := Vector2(sx * 0.53, -2.22).lerp(Vector2(sx * 1.38, -1.52), f)
			t.box(Vector3(p.x, 0.66, p.y), Vector3(0.04, 0.03, 0.04))
	t.team()
	t.box(Vector3(0, 0.823, 1.15), Vector3(1.3, 0.006, 0.7))
	# commander's cupola with vision blocks, hatch and a small remote weapon station
	t.paint(0.92)
	t.cyl(Vector3(0.6, 0.8, 0.2), Vector3(0.6, 0.98, 0.2), 0.4, 14)
	for i in 6:
		var a := -PI * 0.5 + (i - 2.5) * 0.5
		periscope(t, Vector3(0.6 + cos(a) * 0.36, 0.86, 0.2 + sin(a) * 0.36), -a - PI * 0.5, 0.12)
	t.paint(0.95)
	t.cyl(Vector3(0.6, 0.98, 0.25), Vector3(0.6, 1.03, 0.25), 0.3, 14)
	t.bbox(Vector3(0.6, 1.08, -0.1), Vector3(0.24, 0.1, 0.3), 0.02)
	mg(t, Vector3(0.6, 1.17, -0.12), 1.05, true)
	# gunner's sight (doghouse) and the commander's independent viewer
	t.paint(0.95)
	t.bbox(Vector3(0.78, 0.97, -1.0), Vector3(0.48, 0.3, 0.58), 0.03)
	t.use("glass")
	t.box(Vector3(0.78, 0.98, -1.295), Vector3(0.34, 0.16, 0.01))
	t.use("paint")
	t.paint(0.85)
	t.cyl(Vector3(-0.5, 0.8, -0.65), Vector3(-0.5, 1.12, -0.65), 0.09, 10)
	t.bbox(Vector3(-0.5, 1.2, -0.65), Vector3(0.36, 0.26, 0.32), 0.03)
	t.use("glass")
	t.box(Vector3(-0.5, 1.21, -0.815), Vector3(0.26, 0.13, 0.01))
	t.use("paint")
	# loader's hatch with a shielded machine gun
	t.paint(0.95)
	t.bbox(Vector3(-0.62, 0.84, 0.35), Vector3(0.62, 0.05, 0.72), 0.03)
	t.cyl(Vector3(-0.62, 0.82, -0.12), Vector3(-0.62, 1.05, -0.12), 0.03, 8)
	mg(t, Vector3(-0.62, 1.1, -0.15), 1.0)
	t.paint(0.9)
	t.bbox(Vector3(-0.62, 1.12, -0.36), Vector3(0.42, 0.3, 0.03), 0.01)
	# smoke grenade launchers, stowage boxes, antennas, wind sensor
	for sx: float in [-1.0, 1.0]:
		smoke_launchers(t, Vector3(sx * 1.4, 0.62, -1.18), sx, 6)
		t.paint(0.9)
		t.bbox(Vector3(sx * 1.47, 0.6, 0.45), Vector3(0.16, 0.26, 0.9), 0.03)
		antenna(t, Vector3(sx * 1.0, 0.82, 1.55), 2.3)
	t.paint(0.8)
	t.cyl(Vector3(0, 0.82, 1.45), Vector3(0, 1.3, 1.45), 0.018, 6)
	t.box(Vector3(0, 1.3, 1.45), Vector3(0.22, 0.02, 0.02))
	t.cyl(Vector3(0, 1.28, 1.45), Vector3(0, 1.36, 1.45), 0.03, 8)
	# bustle rack with bags
	t.steel(0.18)
	var rx := 1.22
	for p: Vector3 in [Vector3(-rx, 0, 2.35), Vector3(rx, 0, 2.35), Vector3(-rx, 0, 1.8), Vector3(rx, 0, 1.8)]:
		t.box(p + Vector3(0, 0.45, 0), Vector3(0.03, 0.55, 0.03))
	for y: float in [0.2, 0.72]:
		t.box(Vector3(0, y, 2.35), Vector3(rx * 2.0, 0.03, 0.03))
		t.box(Vector3(-rx, y, 2.08), Vector3(0.03, 0.03, 0.55))
		t.box(Vector3(rx, y, 2.08), Vector3(0.03, 0.03, 0.55))
	t.box(Vector3(0, 0.18, 2.08), Vector3(rx * 2.0, 0.02, 0.55))
	stowage(t, Vector3(0, 0.46, 2.07), Vector3(2.3, 0.5, 0.5), 11)
	K.mesh_node(turret, "TurretMesh", t.commit("mbt_turret"))

	# ---------------- gun
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.4
	g.paint(0.95)
	g.bbox(Vector3(0, -0.02, -0.69), Vector3(0.84, 0.56, 0.14), 0.035)
	g.dark(0.15)
	for i in 6:
		var by := 0.2 - (0.42 if i >= 3 else 0.0)
		g.cyl(Vector3((i % 3 - 1) * 0.28, by, -0.76), Vector3((i % 3 - 1) * 0.28, by, -0.775), 0.022, 6, true, -1.0, true)
	g.paint(0.9)
	g.cyl(Vector3(0, 0, -0.75), Vector3(0, 0, -0.98), 0.2, 16, true, 0.16)
	barrel(g, glen, 0.122, 0.155, 0.11, true)
	# coax machine gun port
	g.dark(0.08)
	g.cyl(Vector3(0.3, -0.13, -0.7), Vector3(0.3, -0.13, -0.84), 0.022, 8)
	K.mesh_node(gun, "GunMesh", g.commit("mbt_gun"))
	K.marker(gun, "Muzzle1", Vector3(0, 0, -glen))
	K.marker(gun, "Muzzle2", Vector3(0, 0, -glen))
	K.marker(gun, "Muzzle3", Vector3(0.3, -0.13, -0.85))
	markers_common(root, Vector3(tpos.x, 3.0, tpos.z), [[Vector3(0, 1.24, 3.74), Vector3.BACK]], Vector3(0, 1.25, 2.6))
	return root


## A long gun barrel along -Z from the trunnion (in Gun space): thermal sleeve with clamps, fume extractor,
## muzzle reference sensor and a dark bore. r: sleeve radius, fe: fume extractor radius, rm: muzzle radius.
static func barrel(g, length: float, r: float, fe: float, rm: float, smoothbore := true, start := 0.95) -> void:
	var L := length
	var prof := PackedVector2Array([Vector2(0, start), Vector2(r + 0.035, start), Vector2(r + 0.025, start + 0.1), Vector2(r, start + 0.14),
		Vector2(r, L * 0.3), Vector2(r + 0.008, L * 0.3 + 0.02), Vector2(r + 0.008, L * 0.3 + 0.1), Vector2(r, L * 0.3 + 0.12),
		Vector2(r, L * 0.47), Vector2(fe, L * 0.5), Vector2(fe, L * 0.6), Vector2(r - 0.004, L * 0.63),
		Vector2(r - 0.004, L * 0.78), Vector2(r + 0.004, L * 0.78 + 0.02), Vector2(r + 0.004, L * 0.78 + 0.09), Vector2(rm, L * 0.78 + 0.11),
		Vector2(rm, L - 0.12), Vector2(rm + 0.006, L - 0.1), Vector2(rm + 0.006, L), Vector2(rm * 0.55, L), Vector2(rm * 0.55, L - 0.3), Vector2(0, L - 0.3)])
	var bore := [Color(0.03, 0.03, 0.03, 0.0), Color(0.6, 0.3, 0.0, 0.0)]
	var mats := []
	mats.resize(prof.size() - 1)
	mats[prof.size() - 3] = bore
	mats[prof.size() - 2] = bore
	g.lathe_on(Vector3.ZERO, Vector3.FORWARD, prof, 16, true, 40.0, mats)
	if smoothbore:
		g.dark(0.12)
		g.bbox(Vector3(0, rm + 0.035, -(L - 0.14)), Vector3(0.07, 0.05, 0.12), 0.01)
		g.box(Vector3(0, rm + 0.012, -(L - 0.14)), Vector3(0.03, 0.02, 0.05))




## A six-corner hull section at z: flat bottom (half width wb at yb), vertical side up to ym, sloped to (wt, yt).
static func sec6(z: float, yb: float, ym: float, yt: float, wb: float, wt: float) -> PackedVector3Array:
	return PackedVector3Array([Vector3(-wb, yb, z), Vector3(wb, yb, z), Vector3(wb, ym, z), Vector3(wt, yt, z), Vector3(-wt, yt, z), Vector3(-wb, ym, z)])


## A V-shaped belly section at z: bottom (wb at yb), knuckle (wk at yk), straight up to yt.
static func vsec(z: float, yb: float, yk: float, yt: float, wb: float, wk: float) -> PackedVector3Array:
	return PackedVector3Array([Vector3(-wb, yb, z), Vector3(wb, yb, z), Vector3(wk, yk, z), Vector3(wk, yt, z), Vector3(-wk, yt, z), Vector3(-wk, yk, z)])


## A plate lying on a plane through the 4 corners (given in order), lifted by `lift` along its normal.
static func skin(b, pts: Array, thick: float, lift := 0.0) -> void:
	var ring := PackedVector3Array(pts)
	var n: Vector3 = MB.newell(ring).normalized()
	var out := PackedVector3Array()
	for p in ring:
		out.append(p + n * (lift + thick * 0.5))
	b.plate(out, thick)


## Hatch: a low round lid with a hinge.
static func hatch(b, pos: Vector3, r: float) -> void:
	var s: Array = b.state()
	b.paint(0.95)
	b.cyl(pos, pos + Vector3(0, 0.06, 0), r, 14)
	b.cyl(pos + Vector3(0, 0.06, 0), pos + Vector3(0, 0.075, 0), r * 0.8, 14)
	b.paint(0.7)
	b.bbox(pos + Vector3(r * 0.5, 0.085, 0), Vector3(r * 0.5, 0.025, 0.05), 0.008)
	b.cyl(pos + Vector3(-r * 0.3, 0.06, r * 0.95), pos + Vector3(r * 0.3, 0.06, r * 0.95), 0.03, 8)
	b.restore(s)


## A muzzle brake (two baffles) on a barrel ending at z = -L.
static func muzzle_brake(g, L: float, r: float, len: float) -> void:
	var s: Array = g.state()
	g.paint(0.85)
	g.cyl(Vector3(0, 0, -(L - len)), Vector3(0, 0, -L), r, 14)
	g.dark(0.04)
	g.cyl(Vector3(0, 0, -L), Vector3(0, 0, -L - 0.002), r * 0.5, 12)
	for k in 2:
		var z := -(L - len * (0.3 + 0.38 * k))
		for sx: float in [-1.0, 1.0]:
			g.box(Vector3(sx * r * 0.92, 0, z), Vector3(r * 0.2, r * 1.3, len * 0.18))
	g.restore(s)


# ================================================================= light tank
static func light_tank(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "light_tank"
	var h := MB.new()
	h.skinned = true
	h.paint()
	h.stack_x(PackedVector2Array([Vector2(-2.9, 0.45), Vector2(2.95, 0.45), Vector2(3.15, 0.64), Vector2(3.15, 0.97), Vector2(-3.2, 0.97)]), [[-0.92, 0.0], [0.92, 0.0]])
	h.loft([sec6(-3.22, 0.95, 1.06, 1.12, 1.42, 1.3), sec6(-2.15, 0.95, 1.22, 1.45, 1.48, 1.22), sec6(2.95, 0.95, 1.22, 1.45, 1.48, 1.22), sec6(3.2, 0.95, 1.16, 1.33, 1.46, 1.2)])
	h.paint(0.7)
	h.cyl(Vector3(0, 1.44, 0.3), Vector3(0, 1.49, 0.3), 0.98, 24)
	hatch(h, Vector3(0, 1.45, -1.8), 0.28)
	for i in 3:
		periscope(h, Vector3((i - 1) * 0.2, 1.4, -2.12), 0.0, 0.15)
	for sx: float in [-1.0, 1.0]:
		headlight(h, Vector3(sx * 1.2, 1.25, -3.02), true, 0.18)
		tow_hook(h, Vector3(sx * 0.6, 0.92, -3.24))
		tow_hook(h, Vector3(sx * 0.6, 0.85, 3.2), true)
		tail_light(h, Vector3(sx * 1.3, 1.22, 3.2))
		h.rubber()
		h.box(Vector3(sx * 1.2, 0.86, -3.215), Vector3(0.5, 0.15, 0.02))
		h.box(Vector3(sx * 1.2, 0.86, 3.19), Vector3(0.5, 0.15, 0.02))
		# a light steel skirt over the top run of the track
		h.paint(0.9)
		h.bbox(Vector3(sx * 1.47, 0.89, -0.05), Vector3(0.04, 0.14, 5.9), 0.01)
		h.rubber()
		h.box(Vector3(sx * 1.47, 0.8, -0.05), Vector3(0.03, 0.05, 5.9))
		# exhaust louvres in the back plate, stowage bins on the fenders
		h.dark(0.05)
		h.box(Vector3(sx * 0.62, 1.1, 3.165), Vector3(0.5, 0.22, 0.02))
		h.paint(0.85)
		for k in 4:
			h.box(Vector3(sx * 0.62, 1.01 + k * 0.06, 3.18), Vector3(0.5, 0.02, 0.025))
		h.paint(0.9)
		h.bbox(Vector3(sx * 1.25, 1.53, 1.6), Vector3(0.4, 0.17, 1.1), 0.025)
		h.bbox(Vector3(sx * 1.25, 1.53, -1.15), Vector3(0.4, 0.17, 0.75), 0.025)
		grille(h, Vector3(sx * 0.48, 1.45, 2.2), 0.7, 1.2, 9)
	h.team()
	h.box(Vector3(-0.85, 1.05, -3.222), Vector3(0.3, 0.1, 0.006))
	h.box(Vector3(0.0, 1.27, 3.197), Vector3(0.36, 0.12, 0.006))
	var bones := running_gear(root, d, {"tw": 0.48, "t": 0.065, "spr": Vector3(2.95, 0.56, 0.27), "idl": Vector3(-3.0, 0.56, 0.24),
		"rr": [-1.2, 1.2], "rr_r": 0.08}, h)
	K.skinned_mesh(root, "Body", h.commit("light_hull"), bones)
	# turret
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.paint()
	var tp := PackedVector2Array([Vector2(-0.42, -1.45), Vector2(0.42, -1.45), Vector2(1.08, -1.12), Vector2(1.2, -0.7), Vector2(1.2, 0.75),
		Vector2(1.05, 1.05), Vector2(0.98, 1.45), Vector2(-0.98, 1.45), Vector2(-1.05, 1.05), Vector2(-1.2, 0.75), Vector2(-1.2, -0.7), Vector2(-1.08, -1.12)])
	t.stack_y(tp, [[-0.04, 0.08], [0.05, 0.0], [0.56, 0.13], [0.66, 0.21]])
	band(t, tp, 0.2, 0.3, 0.0382, 0.0637)
	t.team()
	t.box(Vector3(0, 0.663, 0.8), Vector3(1.0, 0.006, 0.6))
	t.paint(0.92)
	t.cyl(Vector3(-0.5, 0.64, 0.1), Vector3(-0.5, 0.8, 0.1), 0.32, 12)
	for i in 5:
		var a := -PI * 0.5 + (i - 2) * 0.55
		periscope(t, Vector3(-0.5 + cos(a) * 0.28, 0.72, 0.1 + sin(a) * 0.28), -a - PI * 0.5, 0.1)
	hatch(t, Vector3(-0.5, 0.8, 0.12), 0.25)
	mg(t, Vector3(-0.5, 0.98, -0.2), 0.9)
	t.paint(0.9)
	t.cyl(Vector3(-0.5, 0.8, -0.1), Vector3(-0.5, 0.95, -0.1), 0.025, 6)
	t.bbox(Vector3(0.55, 0.76, -0.78), Vector3(0.38, 0.24, 0.44), 0.025)
	t.use("glass")
	t.box(Vector3(0.55, 0.77, -1.005), Vector3(0.28, 0.12, 0.01))
	t.use("paint")
	hatch(t, Vector3(0.5, 0.64, 0.45), 0.24)
	for sx: float in [-1.0, 1.0]:
		smoke_launchers(t, Vector3(sx * 1.13, 0.42, -0.95), sx, 4)
		t.paint(0.88)
		t.bbox(Vector3(sx * 1.14, 0.37, 0.75), Vector3(0.14, 0.26, 0.85), 0.025)
		antenna(t, Vector3(sx * 0.75, 0.65, 1.25), 2.0)
	t.steel(0.18)
	for y: float in [0.12, 0.55]:
		t.box(Vector3(0, y, 1.85), Vector3(1.9, 0.03, 0.03))
	for sx: float in [-0.95, 0.95]:
		t.box(Vector3(sx, 0.34, 1.85), Vector3(0.03, 0.46, 0.03))
		t.box(Vector3(sx, 0.55, 1.65), Vector3(0.03, 0.03, 0.4))
	t.box(Vector3(0, 0.1, 1.65), Vector3(1.9, 0.02, 0.4))
	stowage(t, Vector3(0, 0.36, 1.64), Vector3(1.75, 0.42, 0.36), 21)
	K.mesh_node(turret, "TurretMesh", t.commit("light_turret"))
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.4
	g.paint(0.95)
	g.bbox(Vector3(0, -0.03, -0.55), Vector3(0.72, 0.46, 0.22), 0.08)
	g.paint(0.9)
	g.cyl(Vector3(0, 0, -0.64), Vector3(0, 0, -0.85), 0.17, 14, true, 0.14)
	barrel(g, glen - 0.3, 0.1, 0.13, 0.092, false, 0.8)
	muzzle_brake(g, glen, 0.118, 0.34)
	g.dark(0.08)
	g.cyl(Vector3(0.28, -0.12, -0.6), Vector3(0.28, -0.12, -0.72), 0.022, 8)
	K.mesh_node(gun, "GunMesh", g.commit("light_gun"))
	K.marker(gun, "Muzzle1", Vector3(0, 0, -glen))
	K.marker(gun, "Muzzle2", Vector3(0.28, -0.12, -0.73))
	markers_common(root, Vector3(tpos.x, 2.75, tpos.z), [[Vector3(-0.62, 1.1, 3.22), Vector3.BACK], [Vector3(0.62, 1.1, 3.22), Vector3.BACK]], Vector3(0, 1.2, 2.2))
	return root


# ================================================================= infantry fighting vehicle
static func ifv(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "ifv"
	var h := MB.new()
	h.skinned = true
	h.paint()
	h.stack_x(PackedVector2Array([Vector2(-3.0, 0.42), Vector2(3.1, 0.42), Vector2(3.3, 0.6), Vector2(3.3, 1.02), Vector2(-3.32, 1.02)]), [[-1.06, 0.0], [1.06, 0.0]])
	h.loft([sec6(-3.3, 1.0, 1.12, 1.2, 1.6, 1.5), sec6(-1.85, 1.0, 1.74, 1.9, 1.65, 1.52), sec6(3.22, 1.0, 1.74, 1.9, 1.65, 1.52), sec6(3.3, 1.0, 1.7, 1.84, 1.63, 1.48)])
	h.paint(0.7)
	h.cyl(Vector3(0, 1.89, 0.6), Vector3(0, 1.94, 0.6), 1.02, 24)
	# trim vane folded on the glacis (it swims)
	h.paint(0.95)
	var gy := func(z: float) -> float: return 1.2 + (z + 3.3) * (0.7 / 1.45)
	skin(h, [Vector3(-1.3, gy.call(-3.18), -3.18), Vector3(1.3, gy.call(-3.18), -3.18), Vector3(1.3, gy.call(-2.4), -2.4), Vector3(-1.3, gy.call(-2.4), -2.4)], 0.03, 0.02)
	h.paint(0.75)
	h.cyl(Vector3(-1.2, gy.call(-3.2) + 0.03, -3.2), Vector3(1.2, gy.call(-3.2) + 0.03, -3.2), 0.035, 8)
	hatch(h, Vector3(-0.85, 1.9, -1.45), 0.28)
	for i in 3:
		periscope(h, Vector3(-0.85 + (i - 1) * 0.2, 1.85, -1.8), 0.0, 0.15)
	grille(h, Vector3(0.75, 1.9, -1.25), 0.75, 0.8, 8)
	h.dark(0.05)
	h.box(Vector3(1.652, 1.62, -1.2), Vector3(0.02, 0.18, 0.5))
	h.paint(0.85)
	for k in 3:
		h.box(Vector3(1.665, 1.56 + k * 0.06, -1.2), Vector3(0.025, 0.02, 0.5))
	for sx: float in [-1.0, 1.0]:
		headlight(h, Vector3(sx * 1.38, 1.3, -3.18), true, 0.18)
		tow_hook(h, Vector3(sx * 0.7, 0.95, -3.36))
		tail_light(h, Vector3(sx * 1.42, 1.72, 3.31))
		h.rubber()
		h.box(Vector3(sx * 1.35, 0.9, -3.31), Vector3(0.55, 0.16, 0.02))
		h.box(Vector3(sx * 1.35, 0.9, 3.3), Vector3(0.55, 0.16, 0.02))
		# skirts over the track and bolted armour tiles on the hull side
		h.paint()
		var zs := [-2.95, -1.95, -0.95, 0.05, 1.05, 2.05, 3.1]
		for i in zs.size() - 1:
			h.bbox(Vector3(sx * 1.67, 0.8, (zs[i] + zs[i + 1]) * 0.5), Vector3(0.045, 0.4, zs[i + 1] - zs[i] - 0.02), 0.01)
		h.rubber()
		h.box(Vector3(sx * 1.68, 0.58, 0.07), Vector3(0.03, 0.06, 6.0))
		for row in 2:
			for col in 6:
				var c := Vector3(sx * 1.675, 1.22 + row * 0.33, -1.9 + col * 0.84)
				h.paint(0.97)
				h.bbox(c, Vector3(0.05, 0.3, 0.8), 0.012)
				h.dark(0.2)
				for k in 2:
					h.box(c + Vector3(sx * 0.028, 0.1, -0.3 + k * 0.6), Vector3(0.012, 0.03, 0.03))
		h.paint(0.9)
		h.bbox(Vector3(sx * 1.25, 1.35, 3.33), Vector3(0.45, 0.5, 0.12), 0.02)
	# rear ramp with a door
	h.paint(0.95)
	h.bbox(Vector3(0, 1.3, 3.32), Vector3(1.6, 1.1, 0.05), 0.02)
	h.paint(0.85)
	h.bbox(Vector3(0.35, 1.32, 3.355), Vector3(0.6, 0.85, 0.03), 0.01)
	h.dark(0.2)
	h.box(Vector3(0.1, 1.35, 3.375), Vector3(0.05, 0.1, 0.02))
	h.team()
	h.box(Vector3(-1.15, 1.1, -3.312), Vector3(0.34, 0.12, 0.006))
	h.box(Vector3(-0.5, 1.7, 3.351), Vector3(0.36, 0.14, 0.006))
	var bones := running_gear(root, d, {"tw": 0.53, "t": 0.065, "spr": Vector3(-3.12, 0.62, 0.26), "idl": Vector3(3.1, 0.6, 0.25),
		"rr": [-1.55, 0.0, 1.6], "rr_r": 0.08}, h)
	K.skinned_mesh(root, "Body", h.commit("ifv_hull"), bones)
	# turret
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.paint()
	var tp := PackedVector2Array([Vector2(-0.36, -1.15), Vector2(0.36, -1.15), Vector2(0.88, -0.92), Vector2(1.0, -0.55), Vector2(1.0, 0.85),
		Vector2(0.86, 1.15), Vector2(-0.86, 1.15), Vector2(-1.0, 0.85), Vector2(-1.0, -0.55), Vector2(-0.88, -0.92)])
	t.stack_y(tp, [[0.0, 0.05], [0.07, 0.0], [0.56, 0.1], [0.68, 0.18]])
	band(t, tp, 0.2, 0.3, 0.0265, 0.047)
	t.team()
	t.box(Vector3(0, 0.683, 0.55), Vector3(0.9, 0.006, 0.5))
	t.paint(0.9)
	t.cyl(Vector3(0.48, 0.66, 0.2), Vector3(0.48, 1.0, 0.2), 0.07, 10)
	t.bbox(Vector3(0.48, 1.08, 0.2), Vector3(0.28, 0.2, 0.3), 0.03)
	t.use("glass")
	t.box(Vector3(0.48, 1.09, 0.045), Vector3(0.2, 0.1, 0.01))
	t.use("paint")
	t.paint(0.9)
	t.bbox(Vector3(-0.42, 0.78, -0.55), Vector3(0.34, 0.22, 0.4), 0.025)
	t.use("glass")
	t.box(Vector3(-0.42, 0.79, -0.755), Vector3(0.24, 0.1, 0.01))
	t.use("paint")
	hatch(t, Vector3(0.48, 0.67, 0.75), 0.24)
	hatch(t, Vector3(-0.45, 0.67, 0.45), 0.24)
	for sx: float in [-1.0, 1.0]:
		smoke_launchers(t, Vector3(sx * 0.9, 0.5, -0.9), sx, 4, 0.7)
		antenna(t, Vector3(sx * 0.72, 0.68, 0.98), 1.9)
	t.paint(0.9)
	t.bbox(Vector3(0.6, 0.38, 1.22), Vector3(0.7, 0.5, 0.18), 0.025)
	stowage(t, Vector3(-0.45, 0.4, 1.3), Vector3(0.9, 0.42, 0.3), 31)
	K.mesh_node(turret, "TurretMesh", t.commit("ifv_turret"))
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.3
	g.paint(0.95)
	g.bbox(Vector3(0, -0.02, -0.53), Vector3(0.46, 0.36, 0.22), 0.04)
	g.cyl(Vector3(0, 0, -0.6), Vector3(0, 0, -1.35), 0.068, 12, true, 0.06)
	g.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
	g.cyl(Vector3(0, 0, -1.35), Vector3(0, 0, -glen + 0.16), 0.04, 10)
	g.cyl(Vector3(0, 0, -glen + 0.18), Vector3(0, 0, -glen), 0.055, 10)
	g.dark(0.03)
	g.cyl(Vector3(0, 0, -glen), Vector3(0, 0, -glen - 0.002), 0.022, 8)
	g.dark(0.08)
	g.cyl(Vector3(0.2, -0.08, -0.6), Vector3(0.2, -0.08, -0.7), 0.02, 8)
	# guided missile launcher on the left side of the turret: two tubes, elevates with the gun
	g.paint(0.95)
	g.bbox(Vector3(-1.2, 0.0, -0.25), Vector3(0.34, 0.42, 1.0), 0.035)
	g.paint(0.8)
	g.bbox(Vector3(-1.06, -0.02, -0.1), Vector3(0.14, 0.14, 0.3), 0.02)
	g.dark(0.03)
	for y: float in [0.1, -0.1]:
		g.cyl(Vector3(-1.2, y, -0.75), Vector3(-1.2, y, -0.752), 0.075, 12)
	K.mesh_node(gun, "GunMesh", g.commit("ifv_gun"))
	K.marker(gun, "Muzzle1", Vector3(0, 0, -glen))
	K.marker(gun, "Muzzle2", Vector3(-1.2, 0.1, -0.76))
	K.marker(gun, "Muzzle2b", Vector3(-1.2, -0.1, -0.76))
	K.marker(gun, "Muzzle3", Vector3(0.2, -0.08, -0.71))
	markers_common(root, Vector3(tpos.x, 3.2, tpos.z), [[Vector3(1.7, 1.62, -1.2), Vector3(1, 0.3, 0)]], Vector3(0.75, 1.5, -1.3))
	return root


# ================================================================= anti-air tank
static func spaag(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "spaag"
	var h := MB.new()
	h.skinned = true
	h.paint()
	h.stack_x(PackedVector2Array([Vector2(-3.05, 0.45), Vector2(3.2, 0.45), Vector2(3.45, 0.62), Vector2(3.45, 0.98), Vector2(-3.5, 0.98)]), [[-1.1, 0.0], [1.1, 0.0]])
	h.loft([sec6(-3.5, 0.95, 1.06, 1.1, 1.62, 1.55), sec6(-2.35, 0.95, 1.56, 1.65, 1.66, 1.58), sec6(3.35, 0.95, 1.56, 1.65, 1.66, 1.58), sec6(3.5, 0.95, 1.5, 1.6, 1.64, 1.55)])
	h.paint(0.7)
	h.cyl(Vector3(0, 1.64, 0.6), Vector3(0, 1.69, 0.6), 1.15, 24)
	hatch(h, Vector3(-0.75, 1.62, -1.85), 0.27)
	for i in 3:
		periscope(h, Vector3(-0.75 + (i - 1) * 0.2, 1.58, -2.3), 0.0, 0.15)
	for sx: float in [-1.0, 1.0]:
		headlight(h, Vector3(sx * 1.38, 1.3, -3.2), true, 0.18)
		tow_hook(h, Vector3(sx * 0.75, 0.95, -3.53))
		tail_light(h, Vector3(sx * 1.45, 1.45, 3.51))
		h.rubber()
		h.box(Vector3(sx * 1.4, 0.88, -3.49), Vector3(0.55, 0.15, 0.02))
		h.box(Vector3(sx * 1.4, 0.88, 3.5), Vector3(0.55, 0.15, 0.02))
		h.paint()
		var zs := [-3.3, -2.15, -1.0, 0.15, 1.3, 2.45, 3.25]
		for i in zs.size() - 1:
			h.bbox(Vector3(sx * 1.685, 0.8, (zs[i] + zs[i + 1]) * 0.5), Vector3(0.04, 0.34, zs[i + 1] - zs[i] - 0.02), 0.01)
		h.rubber()
		h.box(Vector3(sx * 1.69, 0.6, -0.02), Vector3(0.03, 0.08, 6.5))
		grille(h, Vector3(sx * 0.75, 1.65, 2.55), 0.95, 1.3, 10)
		h.paint(0.9)
		h.bbox(Vector3(sx * 1.4, 1.71, 1.6), Vector3(0.42, 0.12, 0.7), 0.02)
	h.dark(0.05)
	h.box(Vector3(0, 1.22, 3.51), Vector3(1.2, 0.3, 0.02))
	h.paint(0.85)
	for k in 4:
		h.box(Vector3(0, 1.1 + k * 0.08, 3.525), Vector3(1.2, 0.02, 0.025))
	tow_hook(h, Vector3(0, 0.8, 3.48), true)
	h.team()
	h.box(Vector3(-1.1, 1.02, -3.502), Vector3(0.34, 0.1, 0.006))
	h.box(Vector3(0.95, 1.42, 3.502), Vector3(0.34, 0.12, 0.006))
	var bones := running_gear(root, d, {"tw": 0.55, "t": 0.07, "spr": Vector3(3.35, 0.57, 0.28), "idl": Vector3(-3.4, 0.56, 0.25),
		"rr": [-1.65, 0.0, 1.65], "rr_r": 0.085}, h)
	K.skinned_mesh(root, "Body", h.commit("spaag_hull"), bones)
	# turret: a tall box with the guns outside, the tracking radar in front and the search radar on top
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.paint()
	var tp := PackedVector2Array([Vector2(-1.08, -1.4), Vector2(1.08, -1.4), Vector2(1.28, -1.18), Vector2(1.28, 1.2), Vector2(1.1, 1.4),
		Vector2(-1.1, 1.4), Vector2(-1.28, 1.2), Vector2(-1.28, -1.18)])
	t.stack_y(tp, [[0.0, 0.05], [0.07, 0.0], [1.04, 0.05], [1.18, 0.16]])
	band(t, tp, 0.2, 0.32, 0.0067, 0.0129)
	t.team()
	t.box(Vector3(0, 1.183, -0.55), Vector3(1.3, 0.006, 0.7))
	# tracking radar dish on the turret front
	t.paint(0.85)
	t.cyl(Vector3(0, 0.75, -1.38), Vector3(0, 0.75, -1.6), 0.22, 14)
	t.push_at(Vector3(0, 0.75, -1.6), Basis(Vector3.RIGHT, PI * 0.5))
	t.paint(0.95)
	t.lathe(PackedVector2Array([Vector2(0, -0.02), Vector2(0.2, 0.0), Vector2(0.38, 0.07), Vector2(0.45, 0.13), Vector2(0.44, 0.15), Vector2(0.36, 0.1), Vector2(0.2, 0.04), Vector2(0, 0.02)]), 18)
	t.pop()
	t.dark(0.15)
	t.cyl(Vector3(0, 0.75, -1.62), Vector3(0, 0.75, -1.95), 0.03, 6)
	t.cyl(Vector3(0, 0.75, -1.95), Vector3(0, 0.75, -2.0), 0.06, 8)
	# roof: hatches, periscopes, radar mast
	hatch(t, Vector3(-0.55, 1.18, -0.2), 0.26)
	hatch(t, Vector3(0.55, 1.18, -0.2), 0.26)
	for sx: float in [-1.0, 1.0]:
		for k in 3:
			periscope(t, Vector3(sx * 0.55 + (k - 1) * 0.17, 1.15, -0.62), 0.0, 0.12)
		smoke_launchers(t, Vector3(sx * 0.85, 0.98, -1.45), sx, 4, 0.3)
		antenna(t, Vector3(sx * 0.95, 1.18, 1.25), 1.8)
		t.paint(0.88)
		t.bbox(Vector3(sx * 1.3, 0.3, 0.7), Vector3(0.1, 0.35, 0.9), 0.02)
	t.paint(0.85)
	t.cyl(Vector3(0, 1.18, 0.9), Vector3(0, 1.45, 0.9), 0.1, 12)
	t.bbox(Vector3(0, 0.6, 1.45), Vector3(1.6, 0.6, 0.1), 0.02)
	var radar := K.node(turret, "Radar", Vector3(0, 1.45, 0.9))
	var rb := MB.new()
	rb.ground = tpos.y + 1.45
	rb.dirt = 0.0
	rb.paint(0.9)
	rb.cyl(Vector3(0, 0, 0), Vector3(0, 0.12, 0), 0.12, 12)
	rb.bbox(Vector3(0, 0.12, 0.05), Vector3(0.18, 0.1, 0.25), 0.02)
	for i in 7:
		var a := (i - 3) * 0.16
		rb.push_at(Vector3(sin(a) * 1.0, 0.3, cos(a) * 1.0 - 0.85), Basis(Vector3.UP, a) * Basis(Vector3.RIGHT, -0.18))
		rb.bbox(Vector3.ZERO, Vector3(0.2, 0.42, 0.04), 0.008)
		rb.pop()
	rb.paint(0.7)
	rb.box(Vector3(0, 0.3, 0.12), Vector3(0.06, 0.06, 0.12))
	rb.cyl(Vector3(0, 0.12, 0.05), Vector3(0, 0.3, 0.2), 0.025, 6)
	K.mesh_node(radar, "RadarMesh", rb.commit("spaag_radar"))
	K.mesh_node(turret, "TurretMesh", t.commit("spaag_turret"))
	# the guns: one 35 mm cannon outside each side of the turret, a twin missile pod on top of each
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.2
	var names := [["Muzzle2", "Muzzle2b"], ["Muzzle2c", "Muzzle2d"]]
	for si in 2:
		var sx := -1.0 if si == 0 else 1.0
		var x := sx * 1.56
		g.paint(0.8)
		g.cyl(Vector3(sx * 1.26, 0, 0), Vector3(sx * 1.38, 0, 0), 0.16, 12)
		g.paint(0.97)
		g.bbox(Vector3(x, -0.02, -0.15), Vector3(0.4, 0.55, 1.55), 0.05)
		g.paint(0.85)
		g.bbox(Vector3(sx * 1.34, 0.12, 0.35), Vector3(0.18, 0.28, 0.4), 0.03)
		g.cyl(Vector3(x, 0, -0.92), Vector3(x, 0, -1.5), 0.075, 12, true, 0.068)
		g.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
		g.cyl(Vector3(x, 0, -1.5), Vector3(x, 0, -glen + 0.2), 0.043, 10)
		g.cyl(Vector3(x, 0, -glen + 0.2), Vector3(x, 0, -glen), 0.06, 10)
		g.bbox(Vector3(x, 0.08, -glen + 0.12), Vector3(0.05, 0.05, 0.14), 0.01)
		g.dark(0.03)
		g.cyl(Vector3(x, 0, -glen), Vector3(x, 0, -glen - 0.002), 0.024, 8)
		# missile pod
		g.paint(0.8)
		g.bbox(Vector3(x, 0.31, -0.3), Vector3(0.12, 0.1, 0.3), 0.02)
		g.paint(0.95)
		g.bbox(Vector3(x, 0.47, -0.4), Vector3(0.36, 0.26, 1.25), 0.03)
		for k in 2:
			var mx := x + (k - 0.5) * 0.16 * sx
			g.dark(0.04)
			g.cyl(Vector3(mx, 0.47, -1.025), Vector3(mx, 0.47, -1.03), 0.07, 12)
			g.raw(Color(0.85, 0.85, 0.82), 0.4)
			g.lathe_on(Vector3(mx, 0.47, -0.99), Vector3.FORWARD, PackedVector2Array([Vector2(0.06, 0.0), Vector2(0.05, 0.03), Vector2(0.02, 0.06), Vector2(0, 0.065)]), 10)
			K.marker(gun, names[si][k], Vector3(mx, 0.47, -1.04))
	K.mesh_node(gun, "GunMesh", g.commit("spaag_guns"))
	K.marker(gun, "Muzzle1", Vector3(-1.56, 0, -glen))
	K.marker(gun, "Muzzle1b", Vector3(1.56, 0, -glen))
	markers_common(root, Vector3(tpos.x, 3.6, tpos.z), [[Vector3(0, 1.22, 3.55), Vector3.BACK]], Vector3(0, 1.25, 2.5))
	return root


# ================================================================= 8x8 armoured car
static func apc(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "apc"
	var h := MB.new()
	h.skinned = true
	h.paint()
	# V-shaped lower hull between the wheels, then the wide upper hull with sloped upper sides and a boat nose
	h.loft([vsec(-3.78, 1.0, 1.15, 1.3, 0.3, 0.8), vsec(-3.1, 0.58, 0.88, 1.3, 0.38, 0.95), vsec(3.35, 0.58, 0.88, 1.3, 0.38, 0.95), vsec(3.75, 0.85, 1.0, 1.3, 0.38, 0.9)])
	h.loft([sec6(-3.8, 1.22, 1.42, 1.5, 1.3, 1.1), sec6(-2.45, 1.22, 1.78, 2.2, 1.45, 1.22), sec6(3.7, 1.22, 1.78, 2.2, 1.45, 1.22), sec6(3.8, 1.22, 1.74, 2.14, 1.43, 1.2)])
	h.paint(0.7)
	h.cyl(Vector3(0, 2.19, 0.4), Vector3(0, 2.27, 0.4), 0.7, 20)
	var gy := func(z: float) -> float: return 1.5 + (z + 3.8) * (0.7 / 1.35)
	h.paint(0.95)
	skin(h, [Vector3(-1.0, gy.call(-3.7), -3.7), Vector3(1.0, gy.call(-3.7), -3.7), Vector3(1.0, gy.call(-2.9), -2.9), Vector3(-1.0, gy.call(-2.9), -2.9)], 0.03, 0.02)
	hatch(h, Vector3(-0.65, 2.2, -2.1), 0.27)
	for i in 3:
		periscope(h, Vector3(-0.65 + (i - 1) * 0.19, 2.15, -2.42), 0.0, 0.14)
	grille(h, Vector3(0.65, 2.2, -1.85), 0.7, 0.7, 7)
	h.paint(0.95)
	for sx: float in [-1.0, 1.0]:
		h.bbox(Vector3(sx * 0.55, 2.22, 2.55), Vector3(0.7, 0.04, 1.1), 0.015)
	h.paint(0.9)
	h.cyl(Vector3(0.0, 2.2, -0.95), Vector3(0.0, 2.25, -0.95), 0.25, 12)
	for sx: float in [-1.0, 1.0]:
		headlight(h, Vector3(sx * 1.08, 1.58, -3.66), true, 0.18)
		tow_hook(h, Vector3(sx * 0.55, 1.12, -3.8))
		tow_hook(h, Vector3(sx * 0.55, 1.05, 3.78), true)
		tail_light(h, Vector3(sx * 1.22, 1.9, 3.81))
		# stowage bins along the sides, mudflaps behind the axle pairs
		h.paint(0.92)
		h.bbox(Vector3(sx * 1.49, 1.55, -1.6), Vector3(0.1, 0.28, 1.6), 0.02)
		h.bbox(Vector3(sx * 1.49, 1.55, 2.0), Vector3(0.1, 0.28, 2.2), 0.02)
		h.rubber()
		h.box(Vector3(sx * 1.25, 1.0, -0.56), Vector3(0.42, 0.42, 0.02))
		h.box(Vector3(sx * 1.25, 1.0, 3.55), Vector3(0.42, 0.42, 0.02))
		h.paint(0.85)
		h.cyl(Vector3(sx * 0.7, 1.05, 3.55), Vector3(sx * 0.7, 1.05, 3.8), 0.15, 12)
		h.dark(0.03)
		h.cyl(Vector3(sx * 0.7, 1.05, 3.8), Vector3(sx * 0.7, 1.05, 3.802), 0.11, 10)
		h.dark(0.1)
		for k in 4:
			var z: float = [-2.7, -1.35, 1.35, 2.7][k]
			h.box(Vector3(sx * 0.98, 0.95, z), Vector3(0.06, 0.18, 0.5))
		h.paint(0.85)
		for z: float in [-2.7, -1.35, 1.35, 2.7]:
			for k in 5:
				var a := PI * (0.15 + 0.7 * k / 4.0)
				h.push_at(Vector3(sx * 1.25, 0.6 + cos(a - PI * 0.5) * 0.0 + sin(a) * 0.7, z + cos(a) * 0.7), Basis(Vector3.RIGHT, -(a - PI * 0.5)))
				h.box(Vector3.ZERO, Vector3(0.44, 0.025, 0.32))
				h.pop()
	# exhaust louvres on the right side, rear ramp
	h.dark(0.04)
	h.box(Vector3(1.452, 1.62, -1.55), Vector3(0.02, 0.2, 0.6))
	h.paint(0.85)
	for k in 4:
		h.box(Vector3(1.465, 1.54 + k * 0.055, -1.55), Vector3(0.025, 0.018, 0.6))
	h.paint(0.95)
	h.bbox(Vector3(0, 1.72, 3.79), Vector3(1.5, 0.9, 0.05), 0.02)
	h.paint(0.85)
	h.bbox(Vector3(-0.35, 1.75, 3.825), Vector3(0.55, 0.75, 0.03), 0.01)
	h.team()
	h.box(Vector3(0.75, 1.44, -3.776), Vector3(0.34, 0.1, 0.006))
	h.box(Vector3(0.45, 1.95, 3.817), Vector3(0.36, 0.14, 0.006))
	h.box(Vector3(0, 2.206, -1.15), Vector3(0.8, 0.006, 0.5))
	var bones := wheel_set(root, d, h, 0.4, 0.34, 16)
	K.skinned_mesh(root, "Body", h.commit("apc_hull"), bones)
	# turret: a small one-man turret with the heavy machine gun
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.paint()
	var tp := PackedVector2Array([Vector2(-0.42, -0.7), Vector2(0.42, -0.7), Vector2(0.6, -0.45), Vector2(0.6, 0.48), Vector2(0.45, 0.7),
		Vector2(-0.45, 0.7), Vector2(-0.6, 0.48), Vector2(-0.6, -0.45)])
	t.stack_y(tp, [[0.0, 0.04], [0.07, 0.0], [0.5, 0.07], [0.6, 0.13]])
	band(t, tp, 0.18, 0.28, 0.0179, 0.0342)
	t.paint(0.9)
	t.bbox(Vector3(-0.3, 0.7, -0.3), Vector3(0.24, 0.2, 0.3), 0.02)
	t.use("glass")
	t.box(Vector3(-0.3, 0.71, -0.455), Vector3(0.18, 0.09, 0.01))
	t.use("paint")
	hatch(t, Vector3(0.18, 0.6, 0.25), 0.22)
	for sx: float in [-1.0, 1.0]:
		smoke_launchers(t, Vector3(sx * 0.6, 0.3, -0.2), sx, 4, 1.1)
	antenna(t, Vector3(-0.4, 0.6, 0.55), 1.8)
	K.mesh_node(turret, "TurretMesh", t.commit("apc_turret"))
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.2
	g.paint(0.95)
	g.bbox(Vector3(0, -0.01, -0.42), Vector3(0.38, 0.3, 0.16), 0.03)
	g.raw(Color(0.11, 0.11, 0.105), 0.45, 0.6)
	g.cyl(Vector3(0, 0, -0.5), Vector3(0, 0, -1.05), 0.042, 10)
	g.cyl(Vector3(0, 0, -1.05), Vector3(0, 0, -glen + 0.1), 0.023, 8)
	g.cyl(Vector3(0, 0, -glen + 0.12), Vector3(0, 0, -glen), 0.032, 8)
	g.dark(0.08)
	g.cyl(Vector3(0.18, -0.06, -0.5), Vector3(0.18, -0.06, -0.62), 0.018, 8)
	K.mesh_node(gun, "GunMesh", g.commit("apc_gun"))
	K.marker(gun, "Muzzle1", Vector3(0, 0, -glen))
	K.marker(gun, "Muzzle2", Vector3(0.18, -0.06, -0.63))
	markers_common(root, Vector3(tpos.x, 3.5, tpos.z), [[Vector3(1.5, 1.62, -1.55), Vector3(1, 0.2, 0.3)]], Vector3(0.6, 1.7, -2.0))
	return root


# ================================================================= light utility 4x4
static func jeep(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "jeep"
	var h := MB.new()
	h.skinned = true
	h.paint()
	h.dirt_top = 1.3
	# chassis tub between the wheels
	h.stack_x(PackedVector2Array([Vector2(-2.0, 0.6), Vector2(2.05, 0.6), Vector2(2.2, 0.75), Vector2(2.2, 1.0), Vector2(-2.25, 1.0), Vector2(-2.25, 0.8)]), [[-0.78, 0.0], [0.78, 0.0]])
	# hood
	h.loft([sec6(-2.3, 0.98, 1.06, 1.12, 1.0, 0.9), sec6(-2.12, 0.98, 1.12, 1.2, 1.05, 0.96), sec6(-0.75, 0.98, 1.2, 1.3, 1.05, 0.96)])
	# cabin with a sloped windscreen and the roof
	h.loft([sec6(-0.75, 0.98, 1.3, 1.36, 1.05, 1.0), sec6(-0.5, 0.98, 1.36, 1.88, 1.05, 0.92), sec6(1.0, 0.98, 1.36, 1.88, 1.05, 0.92), sec6(1.06, 0.98, 1.36, 1.84, 1.04, 0.9)])
	# rear bed: floor and low sides, tailgate
	h.box(Vector3(0, 1.02, 1.65), Vector3(2.08, 0.08, 1.2))
	for sx: float in [-1.0, 1.0]:
		h.bbox(Vector3(sx * 1.01, 1.18, 1.65), Vector3(0.06, 0.36, 1.2), 0.012)
	h.bbox(Vector3(0, 1.18, 2.24), Vector3(2.08, 0.36, 0.06), 0.012)
	stowage(h, Vector3(0, 1.22, 1.6), Vector3(1.6, 0.36, 0.7), 41)
	# windscreen (two panes), side windows
	h.use("glass")
	for sx: float in [-1.0, 1.0]:
		var x0 := sx * 0.08
		var x1 := sx * 0.88
		skin(h, [Vector3(x0, 1.42, -0.7), Vector3(x1, 1.42, -0.7), Vector3(x1, 1.82, -0.54), Vector3(x0, 1.82, -0.54)], 0.01, 0.003)
		for zz: Array in [[-0.42, 0.22], [0.32, 0.9]]:
			var xa := sx * (1.05 - 0.13 * (1.44 - 1.36) / 0.52)
			var xb := sx * (1.05 - 0.13 * (1.8 - 1.36) / 0.52)
			skin(h, [Vector3(xa, 1.44, zz[0]), Vector3(xa, 1.44, zz[1]), Vector3(xb, 1.8, zz[1]), Vector3(xb, 1.8, zz[0])], 0.01, 0.003)
	h.use("paint")
	h.paint(0.85)
	h.box(Vector3(0, 1.62, -0.625), Vector3(0.12, 0.42, 0.05))
	# gunner's ring on the roof
	h.paint(0.8)
	h.cyl(Vector3(0, 1.87, 0.3), Vector3(0, 1.95, 0.3), 0.5, 18)
	# grille, headlights, bumper with winch, brush guard
	h.dark(0.04)
	h.box(Vector3(0, 1.04, -2.305), Vector3(1.3, 0.12, 0.02))
	h.paint(0.9)
	for k in 7:
		h.box(Vector3((k - 3) * 0.17, 1.04, -2.32), Vector3(0.05, 0.14, 0.03))
	for sx: float in [-1.0, 1.0]:
		h.paint(0.85)
		h.cyl(Vector3(sx * 0.82, 1.04, -2.3), Vector3(sx * 0.82, 1.04, -2.34), 0.08, 12)
		h.lamp(LENS, 0.05)
		h.cyl(Vector3(sx * 0.82, 1.04, -2.34), Vector3(sx * 0.82, 1.04, -2.345), 0.06, 12)
		tail_light(h, Vector3(sx * 0.9, 1.15, 2.28))
		# fender flares over the wheels (half rings)
		h.rubber()
		for z: float in [-1.6, 1.6]:
			var arc := PackedVector2Array()
			for k in 9:
				var a := PI * k / 8.0
				arc.append(Vector2(z + cos(a) * 0.58, 0.45 + sin(a) * 0.58))
			for k in 9:
				var a := PI * (8 - k) / 8.0
				arc.append(Vector2(z + cos(a) * 0.52, 0.45 + sin(a) * 0.52))
			h.stack_x(arc, [[sx * 0.8, 0.0], [sx * 1.08, 0.0]])
		# mirrors on arms
		h.dark(0.12)
		h.box(Vector3(sx * 1.14, 1.42, -0.62), Vector3(0.18, 0.02, 0.02))
		h.bbox(Vector3(sx * 1.24, 1.5, -0.62), Vector3(0.04, 0.18, 0.12), 0.01)
		antenna(h, Vector3(sx * 0.95, 1.3, 2.15), 2.0)
		# door handles and seams
		h.dark(0.15)
		h.box(Vector3(sx * 1.055, 1.3, -0.05), Vector3(0.01, 0.03, 0.12))
		h.box(Vector3(sx * 1.055, 1.3, 0.7), Vector3(0.01, 0.03, 0.12))
		h.box(Vector3(sx * 1.052, 1.15, 0.27), Vector3(0.006, 0.36, 0.01))
	h.steel(0.2)
	h.bbox(Vector3(0, 0.82, -2.38), Vector3(2.0, 0.18, 0.14), 0.02)
	h.bbox(Vector3(0, 0.82, -2.46), Vector3(0.4, 0.14, 0.14), 0.02)
	for sx: float in [-0.65, 0.65]:
		h.box(Vector3(sx, 1.05, -2.44), Vector3(0.05, 0.32, 0.05))
	h.box(Vector3(0, 1.2, -2.44), Vector3(1.35, 0.05, 0.05))
	h.bbox(Vector3(0, 0.78, 2.28), Vector3(1.8, 0.14, 0.1), 0.02)
	h.team()
	h.box(Vector3(0, 1.255, -1.5), Vector3(0.7, 0.006, 0.5))
	for sx: float in [-1.0, 1.0]:
		h.box(Vector3(sx * 1.054, 1.18, 0.27), Vector3(0.006, 0.16, 0.36))
	var bones := wheel_set(root, d, h, 0.34, 0.25, 15)
	K.skinned_mesh(root, "Body", h.commit("jeep_body"), bones)
	# gunner's turret: ring, three-sided shield with a window, the .50 on a cradle
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.paint(0.9)
	t.cyl(Vector3(0, -0.02, 0), Vector3(0, 0.06, 0), 0.47, 18)
	t.cyl(Vector3(0, 0.06, -0.1), Vector3(0, 0.22, -0.1), 0.04, 8)
	# shield: a front plate with a notch for the gun and a bullet-proof window, angled wings at the sides
	t.paint()
	t.push_at(Vector3(0, 0.3, -0.46), Basis(Vector3.RIGHT, 0.1))
	t.bbox(Vector3(0, -0.05, 0), Vector3(0.78, 0.26, 0.025), 0.008)
	for sx: float in [-1.0, 1.0]:
		t.bbox(Vector3(sx * 0.26, 0.14, 0), Vector3(0.26, 0.16, 0.025), 0.008)
	t.use("glass")
	t.box(Vector3(-0.26, 0.15, -0.014), Vector3(0.18, 0.1, 0.006))
	t.use("paint")
	t.team()
	t.box(Vector3(0.24, -0.06, -0.015), Vector3(0.24, 0.08, 0.006))
	t.pop()
	t.paint()
	for sx: float in [-1.0, 1.0]:
		t.push_at(Vector3(sx * 0.5, 0.3, -0.36), Basis(Vector3.UP, -sx * 0.65))
		t.bbox(Vector3.ZERO, Vector3(0.26, 0.3, 0.025), 0.008)
		t.pop()
	K.mesh_node(turret, "TurretMesh", t.commit("jeep_turret"))
	var gpos: Vector3 = d["gun_pos"]
	var glen: float = d["gun_len"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.1
	mg(g, Vector3(0, 0, 0), glen, true)
	g.raw(Color(0.11, 0.11, 0.105), 0.5, 0.5)
	for sx: float in [-0.06, 0.06]:
		g.cyl(Vector3(sx, -0.02, 0.62), Vector3(sx, -0.02, 0.72), 0.015, 6)
	K.mesh_node(gun, "GunMesh", g.commit("jeep_gun"))
	K.marker(gun, "Muzzle1", Vector3(0, 0.01, -glen))
	markers_common(root, Vector3(0, 2.6, 0.3), [[Vector3(0.75, 0.72, 2.0), Vector3(0.6, 0, 1)]], Vector3(0, 1.05, -1.5))
	return root
