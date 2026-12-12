extends RefCounted
## Buildings and base props, built from boxes and extrusions in code, drawn by building_surface.gdshader
## (procedural plaster, brick, planks, tiles, corrugated metal, concrete...). Used through props.gd.
## Each call returns a new Node3D: a MeshInstance3D (shared, cached mesh) and a StaticBody3D (layer 1, mask 0)
## with simple collision shapes. Origin = the middle of the footprint at ground level; meta "radius" = footprint radius.

const Look := preload("res://scripts/battle/look.gd")
const Trees := preload("res://scripts/battle/props_trees.gd")
const SURFACE := preload("res://shaders/building_surface.gdshader")
const FLAG := preload("res://shaders/building_flag.gdshader")
const MB := Trees.MB

const TEAM_COLORS := [Color(0.80, 0.14, 0.12), Color(0.16, 0.36, 0.86)]
const NEUTRAL := Color(0.92, 0.92, 0.88)

static var _mats := {}
static var _cache := {}       # key -> [mesh, shapes (Array of [Shape3D, Transform3D]), radius]


# ================================================================ materials
## kind numbers: see building_surface.gdshader
static func mat(kind: int, a: Color, b: Color, grime: float = 0.5, wear: float = 0.4, swap_uv: bool = false) -> ShaderMaterial:
	var key := "%d|%s|%s|%.2f|%.2f|%s" % [kind, a.to_html(), b.to_html(), grime, wear, swap_uv]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = SURFACE
	m.set_shader_parameter("noise_tex", Look.noise_texture())
	m.set_shader_parameter("normal_tex", Look.normal_texture())
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("color_a", a)
	m.set_shader_parameter("color_b", b)
	m.set_shader_parameter("grime", grime)
	m.set_shader_parameter("wear", wear)
	m.set_shader_parameter("swap_uv", swap_uv)
	_mats[key] = m
	return m


## The palette of each biome's buildings: name -> material.
static func palette(biome: String) -> Dictionary:
	var p := {
		"glass": mat(8, Color.BLACK, Color.BLACK, 0.0, 0.0),
		"trim": mat(2, Color(0.86, 0.84, 0.78), Color(0.76, 0.74, 0.68), 0.3, 0.2),
		"wood": mat(2, Color(0.42, 0.32, 0.22), Color(0.30, 0.22, 0.15), 0.5, 0.5),
		"darkwood": mat(2, Color(0.25, 0.19, 0.14), Color(0.18, 0.13, 0.10), 0.4, 0.3),
		"concrete": mat(5, Color(0.52, 0.51, 0.48), Color(0.40, 0.39, 0.37), 0.85, 0.6),
		"stone": mat(9, Color(0.56, 0.53, 0.48), Color(0.40, 0.38, 0.35), 0.6, 0.4),
		"brick": mat(1, Color(0.56, 0.27, 0.19), Color(0.42, 0.20, 0.15), 0.5, 0.4),
		"metal": mat(4, Color(0.62, 0.63, 0.64), Color(0.52, 0.53, 0.55), 0.6, 0.55),
		"paint": mat(7, Color(0.33, 0.36, 0.28), Color(0.55, 0.55, 0.5), 0.4, 0.4),
		"steel": mat(13, Color(0.32, 0.20, 0.13), Color(0.48, 0.28, 0.15), 0.0, 0.0),
		"void": mat(5, Color(0.04, 0.04, 0.04), Color(0.03, 0.03, 0.03), 0.0, 0.0),
		"snow": mat(11, Color(0.93, 0.95, 0.99), Color(0.93, 0.95, 0.99), 0.0, 0.0),
		"sandbag": mat(10, Color(0.56, 0.49, 0.36), Color(0.45, 0.40, 0.30), 0.0, 0.0),
		"helipad": mat(12, Color(0.55, 0.55, 0.53), Color(0.5, 0.5, 0.5), 0.0, 0.0),
	}
	match biome:
		"desert":
			p["wall"] = mat(6, Color(0.78, 0.64, 0.48), Color(0.68, 0.52, 0.38), 0.6, 0.6)
			p["wall2"] = p["wall"]
			p["roof"] = mat(4, Color(0.60, 0.58, 0.55), Color(0.5, 0.48, 0.45), 0.6, 0.8)
			p["barnwall"] = mat(6, Color(0.74, 0.60, 0.45), Color(0.62, 0.48, 0.35), 0.6, 0.6)
			p["wood"] = mat(2, Color(0.52, 0.42, 0.30), Color(0.40, 0.32, 0.23), 0.4, 0.8)
			p["sandbag"] = mat(10, Color(0.70, 0.60, 0.44), Color(0.6, 0.52, 0.38), 0.0, 0.0)
		"island":
			p["wall"] = mat(6, Color(0.90, 0.86, 0.76), Color(0.80, 0.74, 0.62), 0.5, 0.5)
			p["wall2"] = mat(0, Color(0.55, 0.72, 0.72), Color(0.45, 0.6, 0.6), 0.5, 0.5)
			p["roof"] = mat(4, Color(0.62, 0.6, 0.58), Color(0.5, 0.48, 0.45), 0.6, 0.8)
			p["barnwall"] = mat(2, Color(0.55, 0.62, 0.60), Color(0.42, 0.48, 0.46), 0.5, 0.7)
		"snow":
			p["wall"] = mat(14, Color(0.40, 0.29, 0.20), Color(0.30, 0.21, 0.15), 0.3, 0.3)
			p["wall2"] = p["wall"]
			p["roof"] = mat(2, Color(0.28, 0.22, 0.18), Color(0.2, 0.16, 0.13), 0.2, 0.3)
			p["barnwall"] = mat(2, Color(0.42, 0.20, 0.16), Color(0.30, 0.15, 0.12), 0.4, 0.5)
		"mountains":
			p["wall"] = p["stone"]
			p["wall2"] = mat(2, Color(0.46, 0.33, 0.21), Color(0.34, 0.24, 0.15), 0.4, 0.4)
			p["roof"] = mat(3, Color(0.36, 0.36, 0.38), Color(0.28, 0.28, 0.30), 0.3, 0.6)
			p["barnwall"] = mat(2, Color(0.46, 0.40, 0.34), Color(0.36, 0.31, 0.26), 0.4, 0.8)
		"jungle":
			p["wall"] = mat(0, Color(0.86, 0.80, 0.58), Color(0.72, 0.66, 0.46), 0.8, 0.6)
			p["wall2"] = p["wall"]
			p["roof"] = mat(4, Color(0.55, 0.53, 0.50), Color(0.45, 0.44, 0.42), 0.6, 0.95)
			p["barnwall"] = mat(2, Color(0.46, 0.36, 0.24), Color(0.34, 0.26, 0.17), 0.6, 0.6)
		_:
			p["wall"] = mat(0, Color(0.88, 0.85, 0.77), Color(0.78, 0.74, 0.66), 0.6, 0.35)
			p["wall2"] = p["wall"]
			p["roof"] = mat(3, Color(0.52, 0.24, 0.17), Color(0.38, 0.18, 0.13), 0.3, 0.6)
			p["barnwall"] = mat(2, Color(0.50, 0.17, 0.12), Color(0.40, 0.14, 0.10), 0.5, 0.3)
	return p


# ================================================================ geometry helpers
class Build:
	var parts := {}      # material -> MB
	var shapes := []     # [Shape3D, Transform3D]

	func mb(m: Material) -> MB:
		if not parts.has(m):
			parts[m] = MB.new()
		return parts[m]

	func shape_box(c: Vector3, size: Vector3, basis: Basis = Basis()) -> void:
		var s := BoxShape3D.new()
		s.size = size
		shapes.append([s, Transform3D(basis, c)])

	func shape_convex(points: PackedVector3Array) -> void:
		var s := ConvexPolygonShape3D.new()
		s.points = points
		shapes.append([s, Transform3D()])

	func mesh() -> ArrayMesh:
		var out := ArrayMesh.new()
		for m in parts:
			var b: MB = parts[m]
			if b.i.is_empty():
				continue
			out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b.arrays())
			out.surface_set_material(out.get_surface_count() - 1, m)
		return out


## A box. UV in metres: walls get (along the wall, height), tops and bottoms get (x, z). skip: 1 bottom, 2 top,
## 4 +x, 8 -x, 16 +z, 32 -z.
static func box(m: MB, c: Vector3, size: Vector3, basis: Basis = Basis(), skip: int = 1) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0), 4],
		[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0), 8],
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0), 16],
		[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0), 32],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1), 2],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1), 1]]
	for f in faces:
		if skip & int(f[3]):
			continue
		var n: Vector3 = f[0]
		var u: Vector3 = f[1]
		var v: Vector3 = f[2]
		var hn := absf(h.dot(n))
		var hu := absf(h.dot(u))
		var hv := absf(h.dot(v))
		var corners := [n * hn - u * hu - v * hv, n * hn + u * hu - v * hv, n * hn + u * hu + v * hv, n * hn - u * hu + v * hv]
		var wn := (basis * n).normalized()
		var wu := (basis * u).normalized()
		var wh := Vector3(wu.x, 0.0, wu.z)
		wh = wh.normalized() if wh.length() > 0.01 else Vector3.RIGHT
		var ids := []
		for k in 4:
			var p: Vector3 = c + basis * (corners[k] as Vector3)
			var uv: Vector2
			if absf(wn.y) > 0.6:
				uv = Vector2(p.x, p.z)
			else:
				uv = Vector2(p.dot(wh), p.y)
			ids.append(m.add(p, wn, uv, Vector2.ZERO, Color.WHITE, wu))
		m.tri(ids[0], ids[1], ids[2])
		m.tri(ids[0], ids[2], ids[3])


static func tri_face(m: MB, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	var wh := Vector3(-n.z, 0, n.x).normalized() if absf(n.y) < 0.9 else Vector3.RIGHT
	var ids := []
	for p in [a, b, c]:
		ids.append(m.add(p, n, Vector2((p as Vector3).dot(wh), (p as Vector3).y), Vector2.ZERO, Color.WHITE, wh))
	m.tri(ids[0], ids[1], ids[2])


static func quad_face(m: MB, a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, uvs: Array = []) -> void:
	var wh := Vector3(-n.z, 0, n.x).normalized() if absf(n.y) < 0.9 else Vector3.RIGHT
	var ids := []
	var pts := [a, b, c, d]
	for k in 4:
		var p: Vector3 = pts[k]
		var uv: Vector2 = uvs[k] if uvs.size() == 4 else (Vector2(p.x, p.z) if absf(n.y) > 0.6 else Vector2(p.dot(wh), p.y))
		ids.append(m.add(p, n, uv, Vector2.ZERO, Color.WHITE, wh))
	m.tri(ids[0], ids[1], ids[2])
	m.tri(ids[0], ids[2], ids[3])


## A cylinder along `axis` (open or capped), UV: (round in metres, along in metres).
static func cylinder(m: MB, a: Vector3, b: Vector3, r: float, sides: int, caps: bool = true) -> void:
	var ax := (b - a).normalized()
	var ref := Vector3.UP if absf(ax.y) < 0.9 else Vector3.RIGHT
	var n1 := ax.cross(ref).normalized()
	var n2 := ax.cross(n1)
	var ln := a.distance_to(b)
	var base := m.v.size()
	for s in sides + 1:
		var t := float(s) / sides * TAU
		var d := n1 * cos(t) + n2 * sin(t)
		var tg := -n1 * sin(t) + n2 * cos(t)
		m.add(a + d * r, d, Vector2(t * r, 0.0), Vector2.ZERO, Color.WHITE, tg)
		m.add(b + d * r, d, Vector2(t * r, ln), Vector2.ZERO, Color.WHITE, tg)
	for s in sides:
		var i0 := base + s * 2
		m.tri(i0, i0 + 2, i0 + 1)
		m.tri(i0 + 1, i0 + 2, i0 + 3)
	if caps:
		for end in [[a, -ax], [b, ax]]:
			var c: Vector3 = end[0]
			var n: Vector3 = end[1]
			var ci := m.add(c, n, Vector2.ZERO, Vector2.ZERO, Color.WHITE, n1)
			var ring := []
			for s in sides + 1:
				var t := float(s) / sides * TAU
				var d := n1 * cos(t) + n2 * sin(t)
				ring.append(m.add(c + d * r, n, Vector2(cos(t) * r, sin(t) * r), Vector2.ZERO, Color.WHITE, n1))
			for s in sides:
				m.tri(ci, ring[s], ring[s + 1])


## A pitched roof over a w (x) by d (z) footprint whose walls end at y0; the ridge runs along x.
## Roof slabs go to `roof`, the gable triangles to `gable`. Returns the ridge height.
static func gable_roof(bd: Build, roof: Material, gable: Material, w: float, d: float, y0: float, pitch: float, over: float, thick: float, snow: Material = null) -> float:
	var t := tan(deg_to_rad(pitch))
	var half := d * 0.5 + over
	var ridge := y0 + d * 0.5 * t
	var eave := y0 - over * t
	var slope_len := sqrt(half * half + (ridge - eave) * (ridge - eave))
	for side in [-1.0, 1.0]:
		var basis := Basis(Vector3.RIGHT, side * deg_to_rad(pitch))
		var nrm := basis * Vector3.UP
		var mid := Vector3(0, (ridge + eave) * 0.5, side * half * 0.5) + nrm * thick * 0.5
		box(bd.mb(roof), mid, Vector3(w + over * 2.0, thick, slope_len), basis, 0)
		if snow:
			box(bd.mb(snow), mid + nrm * (thick * 0.5 + 0.09), Vector3(w + over * 2.0 + 0.1, 0.18, slope_len + 0.05), basis, 1)
	for sx in [-1.0, 1.0]:
		var x: float = sx * w * 0.5
		tri_face(bd.mb(gable), Vector3(x, y0, -d * 0.5), Vector3(x, y0, d * 0.5), Vector3(x, ridge, 0), Vector3(sx, 0, 0))
	var pts := PackedVector3Array()
	for sx in [-1.0, 1.0]:
		var x: float = sx * (w * 0.5 + over)
		pts.append(Vector3(x, eave, -half))
		pts.append(Vector3(x, eave, half))
		pts.append(Vector3(x, ridge + thick, 0))
		pts.append(Vector3(x, y0 - 0.05, 0))
	bd.shape_convex(pts)
	return ridge


## A window on a wall facing `n` (unit, horizontal) centred at c: frame, sill, glass and a cross bar.
static func window(bd: Build, p: Dictionary, c: Vector3, n: Vector3, w: float, h: float, shutters: bool = false) -> void:
	var side := Vector3(-n.z, 0, n.x)
	var basis := Basis(side, Vector3.UP, n)
	var trim: Material = p["trim"]
	var fr := 0.09
	box(bd.mb(p["glass"]), c + n * 0.02, Vector3(w, h, 0.04), basis)
	box(bd.mb(trim), c + n * 0.05 + Vector3(0, h * 0.5 + fr * 0.5, 0), Vector3(w + fr * 2.0, fr, 0.1), basis)
	box(bd.mb(trim), c + n * 0.07 - Vector3(0, h * 0.5 + fr * 0.5, 0), Vector3(w + fr * 2.6, fr, 0.16), basis)
	box(bd.mb(trim), c + n * 0.05 + side * (w * 0.5 + fr * 0.5), Vector3(fr, h, 0.1), basis)
	box(bd.mb(trim), c + n * 0.05 - side * (w * 0.5 + fr * 0.5), Vector3(fr, h, 0.1), basis)
	box(bd.mb(trim), c + n * 0.05, Vector3(0.05, h, 0.05), basis)
	box(bd.mb(trim), c + n * 0.05 + Vector3(0, h * 0.12, 0), Vector3(w, 0.05, 0.05), basis)
	if shutters:
		for sd in [-1.0, 1.0]:
			box(bd.mb(p["darkwood"]), c + n * 0.06 + side * sd * (w * 0.5 + fr + w * 0.25), Vector3(w * 0.5, h + 0.1, 0.05), basis)


static func door(bd: Build, p: Dictionary, c: Vector3, n: Vector3, w: float, h: float, panel: Material = null) -> void:
	var side := Vector3(-n.z, 0, n.x)
	var basis := Basis(side, Vector3.UP, n)
	var fr := 0.1
	box(bd.mb(panel if panel else p["darkwood"]), c + n * 0.03 + Vector3(0, h * 0.5, 0), Vector3(w, h, 0.06), basis)
	box(bd.mb(p["trim"]), c + n * 0.06 + Vector3(0, h + fr * 0.5, 0), Vector3(w + fr * 2.0, fr, 0.12), basis)
	for sd in [-1.0, 1.0]:
		box(bd.mb(p["trim"]), c + n * 0.06 + side * sd * (w * 0.5 + fr * 0.5) + Vector3(0, h * 0.5, 0), Vector3(fr, h, 0.12), basis)


# ================================================================ buildings
static func building(kind: String, biome: String) -> Node3D:
	var key := kind + "|" + biome
	if not _cache.has(key):
		var bd := Build.new()
		var radius := 8.0
		match kind:
			"house":
				radius = _house_flat(bd, biome) if biome in ["desert", "island"] else _house(bd, biome)
			"barn": radius = _barn(bd, biome)
			"bunker": radius = _bunker(bd, biome)
			"watchtower": radius = _watchtower(bd, biome)
			"ruin": radius = _ruin(bd, biome)
			"warehouse": radius = _warehouse(bd, biome)
			"hangar": radius = _hangar(bd, biome)
			_: radius = _house(bd, biome)
		_cache[key] = [bd.mesh(), bd.shapes, radius]
	var entry: Array = _cache[key]
	return _instance(kind, entry[0], entry[1], entry[2])


static func _instance(nm: String, mesh: Mesh, shapes: Array, radius: float) -> Node3D:
	var root := Node3D.new()
	root.name = nm.capitalize().replace(" ", "")
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	root.add_child(mi)
	if not shapes.is_empty():
		var body := StaticBody3D.new()
		body.name = "Body"
		body.collision_layer = 1
		body.collision_mask = 0
		for s in shapes:
			var cs := CollisionShape3D.new()
			cs.shape = s[0]
			cs.transform = s[1]
			body.add_child(cs)
		root.add_child(body)
	root.set_meta("radius", radius)
	return root


## Two-storey village house with a pitched roof, chimney, windows with shutters and a front door.
static func _house(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var w := 10.0
	var d := 7.6
	var wall_h := 5.8
	var snow: Material = p["snow"] if biome == "snow" else null
	# plinth, ground floor and upper floor (mountain chalets: stone below, wood above)
	box(bd.mb(p["stone"]), Vector3(0, 0.0, 0), Vector3(w + 0.2, 1.0, d + 0.2))
	box(bd.mb(p["wall"]), Vector3(0, 0.5 + (wall_h * 0.5 - 0.25) * 0.5, 0), Vector3(w, wall_h * 0.5 - 0.25, d), Basis(), 3)
	box(bd.mb(p["wall2"]), Vector3(0, (wall_h * 0.5 + wall_h) * 0.5, 0), Vector3(w, wall_h * 0.5, d), Basis(), 3)
	bd.shape_box(Vector3(0, wall_h * 0.5, 0), Vector3(w, wall_h, d))
	var pitch := 25.0 if biome == "mountains" else (32.0 if biome == "jungle" else 40.0)
	var over := 1.1 if biome == "mountains" else 0.5
	var ridge := gable_roof(bd, p["roof"], p["wall2"], w, d, wall_h, pitch, over, 0.2, snow)
	# chimney
	box(bd.mb(p["brick"] if biome != "snow" else p["stone"]), Vector3(w * 0.28, ridge - 0.6, d * 0.12), Vector3(0.8, 2.6, 0.8), Basis(), 1)
	box(bd.mb(p["concrete"]), Vector3(w * 0.28, ridge + 0.75, d * 0.12), Vector3(0.95, 0.12, 0.95))
	# windows: two rows on the long sides, one or two on the ends; the door in front
	for sz in [-1.0, 1.0]:
		var n := Vector3(0, 0, sz)
		for row in 2:
			var y := 1.9 + row * 2.6
			for k in 3:
				var x := (k - 1) * 3.1
				if sz > 0.0 and row == 0 and k == 1:
					continue
				window(bd, p, Vector3(x, y, sz * d * 0.5), n, 1.0, 1.3, biome in ["temperate", "mountains"])
	door(bd, p, Vector3(0, 0.5, d * 0.5), Vector3(0, 0, 1), 1.1, 2.2)
	box(bd.mb(p["concrete"]), Vector3(0, 0.3, d * 0.5 + 0.5), Vector3(2.0, 0.3, 1.0))
	for sx in [-1.0, 1.0]:
		var n := Vector3(sx, 0, 0)
		window(bd, p, Vector3(sx * w * 0.5, 1.9, 1.4), n, 1.0, 1.3)
		window(bd, p, Vector3(sx * w * 0.5, 4.5, -1.2), n, 1.0, 1.3)
		window(bd, p, Vector3(sx * w * 0.5, ridge - 1.4, 0), n, 0.8, 0.9)
	if biome == "mountains":
		# a wooden balcony along the front of the upper floor
		box(bd.mb(p["wall2"]), Vector3(0, 3.35, d * 0.5 + 0.7), Vector3(w * 0.8, 0.15, 1.4), Basis(), 0)
		box(bd.mb(p["wall2"]), Vector3(0, 3.9, d * 0.5 + 1.35), Vector3(w * 0.8, 0.95, 0.08), Basis(), 0)
	return Vector2(w, d).length() * 0.5 + over


## Flat-roofed adobe house (desert, island): thick walls, parapet, small deep windows, roof beams poking out.
static func _house_flat(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var w := 9.0
	var d := 7.0
	var h := 6.0
	box(bd.mb(p["wall"]), Vector3(0, h * 0.5, 0), Vector3(w, h, d), Basis(), 1)
	bd.shape_box(Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	# parapet with rounded-off look (two steps)
	for sz in [-1.0, 1.0]:
		box(bd.mb(p["wall"]), Vector3(0, h + 0.35, sz * (d * 0.5 - 0.15)), Vector3(w, 0.7, 0.3), Basis(), 1)
	for sx in [-1.0, 1.0]:
		box(bd.mb(p["wall"]), Vector3(sx * (w * 0.5 - 0.15), h + 0.35, 0), Vector3(0.3, 0.7, d - 0.6), Basis(), 1)
	# a stair hut on the roof
	box(bd.mb(p["wall"]), Vector3(-w * 0.25, h + 1.2, -d * 0.2), Vector3(2.6, 2.4, 2.4), Basis(), 1)
	door(bd, p, Vector3(-w * 0.25, h, -d * 0.2 + 1.2), Vector3(0, 0, 1), 0.9, 1.9, p["wood"])
	bd.shape_box(Vector3(-w * 0.25, h + 1.2, -d * 0.2), Vector3(2.6, 2.4, 2.4))
	# roof beams (vigas) under the parapet
	for k in 8:
		var x := -w * 0.5 + 0.6 + k * (w - 1.2) / 7.0
		for sz in [-1.0, 1.0]:
			box(bd.mb(p["wood"]), Vector3(x, h - 0.35, sz * (d * 0.5 + 0.25)), Vector3(0.18, 0.18, 0.5))
	# small, deep windows with wooden lintels
	for sz in [-1.0, 1.0]:
		for row in 2:
			for k in 3:
				if sz > 0.0 and row == 0 and k == 1:
					continue
				var c := Vector3((k - 1) * 2.8, 1.6 + row * 2.6, sz * d * 0.5)
				var n := Vector3(0, 0, sz)
				box(bd.mb(p["void"]), c + n * 0.01, Vector3(0.8, 1.0, 0.02))
				box(bd.mb(p["wood"]), c + n * 0.05 + Vector3(0, 0.6, 0), Vector3(1.2, 0.16, 0.12))
				box(bd.mb(p["wood"]), c + n * 0.03 - Vector3(0, 0.5, 0), Vector3(0.9, 0.08, 0.08))
	for sx in [-1.0, 1.0]:
		for row in 2:
			var c := Vector3(sx * w * 0.5, 1.6 + row * 2.6, 0.8)
			box(bd.mb(p["void"]), c + Vector3(sx * 0.01, 0, 0), Vector3(0.02, 1.0, 0.8))
			box(bd.mb(p["wood"]), c + Vector3(sx * 0.05, 0.6, 0), Vector3(0.12, 0.16, 1.2))
	door(bd, p, Vector3(0, 0, d * 0.5), Vector3(0, 0, 1), 1.1, 2.2, p["wood"])
	# an awning on posts over the door
	box(bd.mb(p["wood"]), Vector3(0, 2.7, d * 0.5 + 1.0), Vector3(3.2, 0.1, 2.0), Basis(), 0)
	for sx in [-1.0, 1.0]:
		box(bd.mb(p["wood"]), Vector3(sx * 1.45, 1.35, d * 0.5 + 1.85), Vector3(0.14, 2.7, 0.14))
	if biome == "island":
		# a water tank on the roof
		cylinder(bd.mb(p["paint"]), Vector3(w * 0.25, h, d * 0.15), Vector3(w * 0.25, h + 1.4, d * 0.15), 0.7, 12)
	return Vector2(w, d).length() * 0.5 + 0.5


## A big barn: plank walls, a steep roof, big doors in the gable end with X braces, a hayloft door.
static func _barn(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var w := 20.0
	var d := 12.0
	var h := 4.6
	var snow: Material = p["snow"] if biome == "snow" else null
	box(bd.mb(p["concrete"]), Vector3(0, 0.1, 0), Vector3(w + 0.2, 0.6, d + 0.2))
	box(bd.mb(p["barnwall"]), Vector3(0, 0.4 + (h - 0.4) * 0.5, 0), Vector3(w, h - 0.4, d), Basis(), 3)
	bd.shape_box(Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	var roof: Material = p["metal"] if biome != "mountains" else p["roof"]
	var ridge := gable_roof(bd, roof, p["barnwall"], w, d, h, 44.0, 0.45, 0.15, snow)
	var trim: Material = p["trim"]
	for sx in [-1.0, 1.0]:
		var n := Vector3(sx, 0, 0)
		var side := Vector3(0, 0, sx)
		var basis := Basis(side, Vector3.UP, n)
		# double doors, a little ajar
		var doorm: Material = p["wood"]
		for sd in [-1.0, 1.0]:
			var c := Vector3(sx * (w * 0.5 + 0.06), 0.4 + 1.9, sd * 1.25)
			box(bd.mb(doorm), c, Vector3(2.4, 3.8, 0.1), basis)
			var diag := Basis(n, sd * atan2(3.6, 2.2)) * basis
			box(bd.mb(trim), c + n * 0.06, Vector3(0.14, 4.2, 0.05), diag)
			box(bd.mb(trim), c + n * 0.06 + Vector3(0, 1.8, 0), Vector3(2.4, 0.14, 0.05), basis)
			box(bd.mb(trim), c + n * 0.06 - Vector3(0, 1.8, 0), Vector3(2.4, 0.14, 0.05), basis)
		# hayloft door
		box(bd.mb(p["void"]), Vector3(sx * (w * 0.5 + 0.02), h + 1.4, 0), Vector3(1.6, 1.6, 0.04), basis)
		box(bd.mb(trim), Vector3(sx * (w * 0.5 + 0.06), h + 2.3, 0), Vector3(2.0, 0.14, 0.1), basis)
		box(bd.mb(p["wood"]), Vector3(sx * (w * 0.5 + 0.4), ridge - 0.25, 0), Vector3(0.2, 0.2, 0.8), basis)
	for sz in [-1.0, 1.0]:
		for k in 4:
			window(bd, p, Vector3(-7.5 + k * 5.0, 2.7, sz * d * 0.5), Vector3(0, 0, sz), 0.9, 0.7)
	# roof vents along the ridge
	for k in 3:
		box(bd.mb(roof), Vector3(-6.0 + k * 6.0, ridge + 0.3, 0), Vector3(1.2, 0.6, 1.2), Basis(), 1)
	return Vector2(w, d).length() * 0.5 + 0.5


## A concrete bunker half dug in: chamfered roof, firing slits, sandbags, an entrance at the back.
static func _bunker(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var w := 9.0
	var d := 7.0
	var h := 2.4
	var con: Material = p["concrete"]
	box(bd.mb(con), Vector3(0, h * 0.5 - 0.4, 0), Vector3(w, h + 0.8, d), Basis(), 3)
	# chamfered roof slab
	var top := h
	var ch := 0.6
	var m := bd.mb(con)
	var a := Vector3(-w * 0.5, top, -d * 0.5)
	var b := Vector3(w * 0.5, top, -d * 0.5)
	var c := Vector3(w * 0.5, top, d * 0.5)
	var dd := Vector3(-w * 0.5, top, d * 0.5)
	var ta := Vector3(-w * 0.5 + ch, top + ch, -d * 0.5 + ch)
	var tb := Vector3(w * 0.5 - ch, top + ch, -d * 0.5 + ch)
	var tc := Vector3(w * 0.5 - ch, top + ch, d * 0.5 - ch)
	var td := Vector3(-w * 0.5 + ch, top + ch, d * 0.5 - ch)
	quad_face(m, ta, tb, tc, td, Vector3.UP)
	quad_face(m, a, b, tb, ta, Vector3(0, 0.7, -0.7).normalized())
	quad_face(m, b, c, tc, tb, Vector3(0.7, 0.7, 0).normalized())
	quad_face(m, c, dd, td, tc, Vector3(0, 0.7, 0.7).normalized())
	quad_face(m, dd, a, ta, td, Vector3(-0.7, 0.7, 0).normalized())
	bd.shape_box(Vector3(0, (h + ch) * 0.5 - 0.2, 0), Vector3(w, h + ch + 0.4, d))
	# firing slits: front (-z) and sides
	for k in 3:
		var x := (k - 1) * 2.8
		box(bd.mb(p["void"]), Vector3(x, h - 0.55, -d * 0.5 - 0.01), Vector3(1.5, 0.3, 0.04))
		box(bd.mb(con), Vector3(x, h - 0.3, -d * 0.5 - 0.12), Vector3(1.9, 0.2, 0.24))
	for sx in [-1.0, 1.0]:
		box(bd.mb(p["void"]), Vector3(sx * (w * 0.5 + 0.01), h - 0.55, -0.8), Vector3(0.04, 0.3, 1.2))
	# entrance at the back: a dark doorway between two wing walls, steps down
	box(bd.mb(p["void"]), Vector3(1.8, 0.9, d * 0.5 + 0.01), Vector3(1.2, 1.9, 0.04))
	for sx in [1.0, 2.6]:
		box(bd.mb(con), Vector3(sx + 0.6 - 0.8 if sx < 2.0 else 2.6, 0.6, d * 0.5 + 1.0), Vector3(0.3, 1.6, 2.0))
	# sandbags along the front edge of the roof
	_bag_row(bd, p["sandbag"], Vector3(-w * 0.5 + 0.6, h + ch, -d * 0.5 + 0.9), Vector3(1, 0, 0), w - 1.2, 2)
	if biome == "snow":
		box(bd.mb(p["snow"]), Vector3(0, top + ch + 0.08, 0), Vector3(w - ch * 2.0 + 0.2, 0.16, d - ch * 2.0 + 0.2))
	return Vector2(w, d).length() * 0.5 + 1.0


## A wooden watchtower: four splayed legs with cross braces, a walled platform at 8 m, a roof and a ladder.
static func _watchtower(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var wood: Material = p["wood"]
	var top := 8.0
	var base_half := 2.0
	var top_half := 1.5
	var legs := []
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var a := Vector3(sx * base_half, -0.3, sz * base_half)
			var b := Vector3(sx * top_half, top + 3.2, sz * top_half)
			legs.append([a, b])
			cylinder(bd.mb(wood), a, b, 0.13, 6, false)
	# cross braces on each side, two levels
	for k in 4:
		var l0: Array = legs[[0, 1, 3, 2][k]]
		var l1: Array = legs[[1, 3, 2, 0][k]]
		for lv in 2:
			var t0 := 0.05 + lv * 0.42
			var t1 := t0 + 0.38
			var p00: Vector3 = (l0[0] as Vector3).lerp(l0[1], t0 * top / (top + 3.5))
			var p01: Vector3 = (l0[0] as Vector3).lerp(l0[1], t1 * top / (top + 3.5))
			var p10: Vector3 = (l1[0] as Vector3).lerp(l1[1], t0 * top / (top + 3.5))
			var p11: Vector3 = (l1[0] as Vector3).lerp(l1[1], t1 * top / (top + 3.5))
			cylinder(bd.mb(wood), p00, p11, 0.06, 5, false)
			cylinder(bd.mb(wood), p10, p01, 0.06, 5, false)
	# platform, parapet walls (planks), roof
	var ph := top_half + 0.35
	box(bd.mb(wood), Vector3(0, top, 0), Vector3(ph * 2.0, 0.2, ph * 2.0), Basis(), 0)
	for k in 4:
		var n := Vector3([1.0, -1.0, 0.0, 0.0][k], 0, [0.0, 0.0, 1.0, -1.0][k])
		var side := Vector3(-n.z, 0, n.x)
		box(bd.mb(wood), n * ph + Vector3(0, top + 0.6, 0), Vector3(ph * 2.0, 1.0, ph * 2.0) * (side.abs() + Vector3(0, 1, 0)) + n.abs() * 0.08, Basis(), 0)
	gable_roof(bd, p["metal"] if biome != "snow" else p["roof"], wood, ph * 2.0, ph * 2.0, top + 3.0, 30.0, 0.35, 0.08, p["snow"] if biome == "snow" else null)
	# ladder up one side
	var lx := ph + 0.25
	for sd in [-0.3, 0.3]:
		cylinder(bd.mb(wood), Vector3(lx, -0.2, sd), Vector3(lx - 0.2, top + 1.0, sd), 0.045, 4, false)
	for k in 22:
		var y := 0.3 + k * 0.36
		var x := lx - 0.2 * y / (top + 1.2)
		cylinder(bd.mb(wood), Vector3(x, y, -0.3), Vector3(x, y, 0.3), 0.03, 4, false)
	bd.shape_box(Vector3(0, top + 0.6, 0), Vector3(ph * 2.0, 1.2, ph * 2.0))
	for l in legs:
		var a: Vector3 = l[0]
		var b: Vector3 = l[1]
		var mid := (a + b) * 0.5
		var dir := (b - a).normalized()
		var basis := Basis(Quaternion(Vector3.UP, dir))
		bd.shape_box(mid, Vector3(0.3, a.distance_to(b), 0.3), basis)
	return base_half * 1.5 + 0.5


## The broken walls of a shelled house, with rubble and charred beams.
static func _ruin(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var wallm: Material = p["stone"] if biome in ["mountains", "snow"] else (p["wall"] if biome in ["desert", "island"] else p["brick"])
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var w := 10.0
	var d := 8.0
	var th := 0.45
	var walls := [[Vector3(-w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, 0, -d * 0.5)], [Vector3(w * 0.5, 0, -d * 0.5), Vector3(w * 0.5, 0, d * 0.5)],
		[Vector3(w * 0.5, 0, d * 0.5), Vector3(-w * 0.5, 0, d * 0.5)], [Vector3(-w * 0.5, 0, d * 0.5), Vector3(-w * 0.5, 0, -d * 0.5)]]
	var hmax := [5.5, 3.8, 1.6, 4.6]
	for wi in 4:
		var a: Vector3 = walls[wi][0]
		var b: Vector3 = walls[wi][1]
		var ln := a.distance_to(b)
		var dir := (b - a) / ln
		var nrm := Vector3(dir.z, 0, -dir.x)
		var basis := Basis(dir, Vector3.UP, -nrm)
		var cols := int(ln / 0.5)
		for k in cols:
			var t := (k + 0.5) / cols
			var hh: float = hmax[wi] * (0.35 + 0.65 * sin(PI * clampf(t * 1.15 - 0.05, 0.0, 1.0))) * rng.randf_range(0.75, 1.0)
			hh = maxf(hh, 0.4)
			var c := a + dir * ln * t
			# a window gap in the taller walls
			var win: bool = float(hmax[wi]) > 3.0 and absf(t - 0.5) < 0.1
			if win and hh > 2.4:
				box(bd.mb(wallm), c + Vector3(0, 0.5, 0), Vector3(0.5, 1.0, th), basis)
				box(bd.mb(wallm), c + Vector3(0, 2.3 + (hh - 2.3) * 0.5, 0), Vector3(0.5, hh - 2.3, th), basis)
			else:
				box(bd.mb(wallm), c + Vector3(0, hh * 0.5, 0), Vector3(0.5, hh, th), basis)
		var mid := (a + b) * 0.5
		bd.shape_box(mid + Vector3(0, hmax[wi] * 0.35, 0), Vector3(ln, hmax[wi] * 0.7, th), basis)
	# rubble: tumbled blocks in heaps, and burnt beams
	for k in 60:
		var c := Vector3(rng.randf_range(-w * 0.6, w * 0.6), 0, rng.randf_range(-d * 0.6, d * 0.6))
		if rng.randf() < 0.5:
			c = c * 0.5 + Vector3(w * 0.3, 0, d * 0.35)
		var s := Vector3(rng.randf_range(0.3, 0.9), rng.randf_range(0.2, 0.5), rng.randf_range(0.3, 0.7))
		var basis := Basis(Vector3(rng.randf(), 1, rng.randf()).normalized(), rng.randf() * TAU)
		box(bd.mb(wallm), c + Vector3(0, s.y * 0.3, 0), s, basis, 0)
	for k in 4:
		var a := Vector3(rng.randf_range(-3, 3), rng.randf_range(0.2, 1.5), rng.randf_range(-2.5, 2.5))
		var basis := Basis(Vector3(rng.randf(), rng.randf() * 0.5, rng.randf()).normalized(), rng.randf_range(0.4, 1.2))
		box(bd.mb(p["darkwood"]), a, Vector3(0.22, 0.22, rng.randf_range(3.0, 5.0)), basis, 0)
	return Vector2(w, d).length() * 0.5 + 1.0


## A corrugated-metal warehouse on a concrete base, shallow roof, two roller doors.
static func _warehouse(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var w := 30.0
	var d := 18.0
	var h := 7.0
	var metal: Material = mat(4, Color(0.60, 0.62, 0.60) if biome != "jungle" else Color(0.56, 0.60, 0.56), Color(0.50, 0.52, 0.52), 0.6, 0.5)
	box(bd.mb(p["concrete"]), Vector3(0, 0.5, 0), Vector3(w + 0.1, 1.6, d + 0.1), Basis(), 1)
	box(bd.mb(metal), Vector3(0, 1.3 + (h - 1.3) * 0.5, 0), Vector3(w, h - 1.3, d), Basis(), 3)
	bd.shape_box(Vector3(0, h * 0.5, 0), Vector3(w, h, d))
	var ridge := gable_roof(bd, p["metal"], metal, w, d, h, 10.0, 0.6, 0.15, p["snow"] if biome == "snow" else null)
	var door_m := mat(4, Color(0.42, 0.46, 0.40), Color(0.35, 0.38, 0.33), 0.4, 0.3, true)
	for sx in [-1.0, 1.0]:
		var n := Vector3(sx, 0, 0)
		var basis := Basis(Vector3(0, 0, sx), Vector3.UP, n)
		for k in 2:
			var z := (k - 0.5) * 8.0
			var c := Vector3(sx * (w * 0.5 + 0.05), 2.9, z)
			box(bd.mb(door_m), c, Vector3(5.0, 5.8, 0.1), basis)
			box(bd.mb(p["paint"]), c + n * 0.08 + Vector3(0, 3.05, 0), Vector3(5.6, 0.4, 0.4), basis)
		door(bd, p, Vector3(sx * w * 0.5, 0.8, 0.0), n, 1.0, 2.1, p["paint"])
	for sz in [-1.0, 1.0]:
		for k in 6:
			window(bd, p, Vector3(-12.5 + k * 5.0, h - 1.2, sz * d * 0.5), Vector3(0, 0, sz), 2.0, 0.7)
	return Vector2(w, d).length() * 0.5 + 0.6


## A big arched hangar (open front so vehicles and aircraft fit inside), corrugated shell, back wall, floor slab.
static func _hangar(bd: Build, biome: String) -> float:
	var p := palette(biome)
	var R := 19.0
	var H := 14.0
	var L := 44.0
	var segs := 24
	var shell := mat(4, Color(0.50, 0.53, 0.50), Color(0.42, 0.45, 0.42), 0.6, 0.5)
	var inner := mat(4, Color(0.30, 0.31, 0.30), Color(0.25, 0.26, 0.25), 0.2, 0.3)
	var prof := []
	var arc := [0.0]
	for k in segs + 1:
		var a := PI * float(k) / segs
		prof.append(Vector2(R * cos(a), H * sin(a)))
		if k > 0:
			arc.append(arc[k - 1] + (prof[k] as Vector2).distance_to(prof[k - 1]))
	var trimesh := PackedVector3Array()
	for side in 2:
		var m := bd.mb(shell if side == 0 else inner)
		var off := 0.0 if side == 0 else -0.25
		var base := m.v.size()
		for k in segs + 1:
			var pr: Vector2 = prof[k]
			var nrm := Vector3(pr.x / (R * R), pr.y / (H * H), 0).normalized()
			var pos := Vector3(pr.x, pr.y, 0) + nrm * off
			var nn := nrm if side == 0 else -nrm
			var tg := Vector3(0, 0, 1)
			m.add(pos + Vector3(0, 0, -L * 0.5), nn, Vector2(-L * 0.5, arc[k]), Vector2.ZERO, Color.WHITE, tg)
			m.add(pos + Vector3(0, 0, L * 0.5), nn, Vector2(L * 0.5, arc[k]), Vector2.ZERO, Color.WHITE, tg)
		for k in segs:
			var i0 := base + k * 2
			m.tri(i0, i0 + 2, i0 + 1)
			m.tri(i0 + 1, i0 + 2, i0 + 3)
			if side == 0:
				var a0: Vector3 = m.v[i0]
				var a1: Vector3 = m.v[i0 + 1]
				var a2: Vector3 = m.v[i0 + 2]
				var a3: Vector3 = m.v[i0 + 3]
				trimesh.append_array([a0, a2, a1, a1, a2, a3])
	var conc := ConcavePolygonShape3D.new()
	conc.set_faces(trimesh)
	conc.backface_collision = true
	bd.shapes.append([conc, Transform3D()])
	# back wall (closes the arch at +z) with a small door
	var back := bd.mb(shell)
	var center := back.add(Vector3(0, 0, L * 0.5), Vector3(0, 0, 1), Vector2(0, 0), Vector2.ZERO, Color.WHITE, Vector3.RIGHT)
	var ids := []
	for k in segs + 1:
		var pr: Vector2 = prof[k]
		ids.append(back.add(Vector3(pr.x, pr.y, L * 0.5), Vector3(0, 0, 1), Vector2(pr.x, pr.y), Vector2.ZERO, Color.WHITE, Vector3.RIGHT))
	for k in segs:
		back.tri(center, ids[k], ids[k + 1])
	var backi := bd.mb(inner)
	var ci := backi.add(Vector3(0, 0, L * 0.5 - 0.2), Vector3(0, 0, -1), Vector2(0, 0), Vector2.ZERO, Color.WHITE, Vector3.RIGHT)
	var ids2 := []
	for k in segs + 1:
		var pr: Vector2 = prof[k]
		ids2.append(backi.add(Vector3(pr.x * 0.99, pr.y * 0.99, L * 0.5 - 0.2), Vector3(0, 0, -1), Vector2(pr.x, pr.y), Vector2.ZERO, Color.WHITE, Vector3.RIGHT))
	for k in segs:
		backi.tri(ci, ids2[k + 1], ids2[k])
	bd.shape_box(Vector3(0, H * 0.4, L * 0.5), Vector3(R * 1.6, H * 0.8, 0.4))
	door(bd, p, Vector3(6.0, 0.0, L * 0.5), Vector3(0, 0, 1), 1.2, 2.2, p["paint"])
	# a steel frame round the open front and sliding doors pushed aside
	for k in segs:
		var a: Vector2 = prof[k]
		var b: Vector2 = prof[k + 1]
		cylinder(bd.mb(p["paint"]), Vector3(a.x * 1.01, a.y * 1.01, -L * 0.5 - 0.15), Vector3(b.x * 1.01, b.y * 1.01, -L * 0.5 - 0.15), 0.3, 6, false)
	for sx in [-1.0, 1.0]:
		var c := Vector3(sx * (R - 4.0), 4.0, -L * 0.5 - 0.6)
		box(bd.mb(shell), c, Vector3(8.0, 8.0, 0.2), Basis(), 1)
		bd.shape_box(c, Vector3(8.0, 8.0, 0.3))
	# concrete floor and apron
	box(bd.mb(p["concrete"]), Vector3(0, 0.05, -4.0), Vector3(R * 2.0 + 2.0, 0.3, L + 10.0), Basis(), 1)
	bd.shape_box(Vector3(0, 0.05, -4.0), Vector3(R * 2.0 + 2.0, 0.3, L + 10.0))
	if biome == "snow":
		var sm := bd.mb(p["snow"])
		var sb := sm.v.size()
		for k in range(6, segs - 5):
			var pr: Vector2 = prof[k]
			var nrm := Vector3(pr.x / (R * R), pr.y / (H * H), 0).normalized()
			sm.add(Vector3(pr.x, pr.y, -L * 0.5) + nrm * 0.15, nrm, Vector2(-L * 0.5, arc[k]), Vector2.ZERO, Color.WHITE, Vector3(0, 0, 1))
			sm.add(Vector3(pr.x, pr.y, L * 0.5) + nrm * 0.15, nrm, Vector2(L * 0.5, arc[k]), Vector2.ZERO, Color.WHITE, Vector3(0, 0, 1))
		for k in range(0, segs - 12):
			var i0 := sb + k * 2
			sm.tri(i0, i0 + 2, i0 + 1)
			sm.tri(i0 + 1, i0 + 2, i0 + 3)
	return Vector2(R * 2.0, L).length() * 0.5


# ================================================================ base props
## A flag pole (~10 m) with a waving cloth flag. team -1 white, 0 red, 1 blue.
static func flag_pole(team: int) -> Node3D:
	if not _cache.has("flagpole"):
		var bd := Build.new()
		var p := palette("temperate")
		box(bd.mb(p["concrete"]), Vector3(0, 0.2, 0), Vector3(1.0, 0.6, 1.0))
		cylinder(bd.mb(mat(7, Color(0.72, 0.73, 0.74), Color(0.5, 0.5, 0.5), 0.0, 0.2)), Vector3(0, 0.4, 0), Vector3(0, 10.4, 0), 0.06, 10)
		cylinder(bd.mb(mat(7, Color(0.75, 0.62, 0.25), Color(0.5, 0.4, 0.2), 0.0, 0.1)), Vector3(0, 10.4, 0), Vector3(0, 10.55, 0), 0.1, 8)
		bd.shape_box(Vector3(0, 0.2, 0), Vector3(1.0, 0.6, 1.0))
		var s := CylinderShape3D.new()
		s.radius = 0.12
		s.height = 10.0
		bd.shapes.append([s, Transform3D(Basis(), Vector3(0, 5.4, 0))])
		# the cloth: 1.9 x 1.25 m, from the pole outwards (+x), hanging down from its top edge
		var cloth := ArrayMesh.new()
		var m := MB.new()
		var nx := 16
		var ny := 8
		for j in ny + 1:
			for i in nx + 1:
				var u := float(i) / nx
				var v := float(j) / ny
				m.add(Vector3(0.07 + u * 1.9, -v * 1.25, 0), Vector3(0, 0, 1), Vector2(u, v), Vector2.ZERO, Color.WHITE)
		for j in ny:
			for i in nx:
				var a := j * (nx + 1) + i
				m.raw_tri(a, a + 1, a + nx + 1)
				m.raw_tri(a + 1, a + nx + 2, a + nx + 1)
		cloth.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.arrays())
		cloth.custom_aabb = AABB(Vector3(0, -1.5, -0.6), Vector3(2.2, 1.7, 1.2))
		_cache["flagpole"] = [bd.mesh(), bd.shapes, 1.0, cloth]
	var e: Array = _cache["flagpole"]
	var root := _instance("FlagPole", e[0], e[1], e[2])
	var flag := MeshInstance3D.new()
	flag.name = "Flag"
	flag.mesh = e[3]
	var fm := ShaderMaterial.new()
	fm.shader = FLAG
	fm.set_shader_parameter("noise_tex", Look.noise_texture())
	flag.material_override = fm
	flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	root.add_child(flag)
	set_flag(root, team, 1.0)
	return root


## Recolour a flag pole's flag (team -1 white, 0 red, 1 blue) and slide it up (1) or down (0) the pole.
static func set_flag(node: Node3D, team: int, height01: float) -> void:
	if node == null:
		return
	var flag := node.get_node_or_null("Flag") as MeshInstance3D
	if flag == null:
		return
	var col: Color = NEUTRAL if team < 0 or team > 1 else TEAM_COLORS[team]
	var fm := flag.material_override as ShaderMaterial
	if fm:
		fm.set_shader_parameter("team_color", col)
		fm.set_shader_parameter("emblem", 0.0 if team < 0 or team > 1 else 1.0)
		fm.set_shader_parameter("emblem_color", Color(0.95, 0.95, 0.9))
	flag.position = Vector3(0, lerpf(1.7, 10.3, clampf(height01, 0.0, 1.0)), 0)


## One sandbag: a soft pillow (squashed superellipsoid) added to `m` at transform t.
static func _bag(m: MB, t: Transform3D) -> void:
	var rings := 3
	var segs := 6
	var base := m.v.size()
	for a in rings + 1:
		var phi := PI * float(a) / rings - PI * 0.5
		for b in segs + 1:
			var th := TAU * float(b) / segs
			var cx := cos(phi) * cos(th)
			var cz := cos(phi) * sin(th)
			var sy := sin(phi)
			var e := 0.45
			var p := Vector3(signf(cx) * pow(absf(cx), e) * 0.31, signf(sy) * pow(absf(sy), 0.8) * 0.085, signf(cz) * pow(absf(cz), e) * 0.18)
			var n := Vector3(cx / 0.31, sy / 0.085, cz / 0.18).normalized()
			m.add(t * p, (t.basis * n).normalized(), Vector2(th * 0.25, phi * 0.2), Vector2.ZERO, Color.WHITE, t.basis * Vector3.RIGHT)
	for a in rings:
		for b in segs:
			var i0 := base + a * (segs + 1) + b
			m.tri(i0, i0 + 1, i0 + segs + 1)
			m.tri(i0 + 1, i0 + segs + 2, i0 + segs + 1)


static func _bag_row(bd: Build, mt: Material, start: Vector3, dir: Vector3, length: float, courses: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(length * 100.0) + courses
	var m := bd.mb(mt)
	var yaw := atan2(-dir.z, dir.x)
	for c in courses:
		var n := int(length / 0.6)
		var off := 0.3 if c % 2 == 1 else 0.0
		for k in n:
			var x := k * 0.6 + off + 0.3
			if x > length:
				continue
			var basis := Basis(Vector3.UP, yaw + rng.randf_range(-0.06, 0.06)).scaled(Vector3(rng.randf_range(0.95, 1.05), 1.0, 1.0))
			_bag(m, Transform3D(basis, start + dir * x + Vector3(0, 0.085 + c * 0.16, rng.randf_range(-0.02, 0.02))))


## A wall of sandbags `length` metres long (along +x from the middle), about 1 m high.
static func sandbag_wall(length: float, biome: String) -> Node3D:
	var key := "sandbags|%.1f|%s" % [length, biome]
	if not _cache.has(key):
		var bd := Build.new()
		var p := palette(biome)
		var mt: Material = p["sandbag"]
		_bag_row(bd, mt, Vector3(-length * 0.5, 0, -0.19), Vector3(1, 0, 0), length, 6)
		_bag_row(bd, mt, Vector3(-length * 0.5 + 0.15, 0, 0.19), Vector3(1, 0, 0), length - 0.3, 5)
		bd.shape_box(Vector3(0, 0.48, 0), Vector3(length, 0.96, 0.75))
		_cache[key] = [bd.mesh(), bd.shapes, length * 0.5]
	var e: Array = _cache[key]
	return _instance("Sandbags", e[0], e[1], e[2])


## A steel "hedgehog" anti-tank obstacle: three crossed beams standing on three ends.
static func tank_trap() -> Node3D:
	if not _cache.has("tanktrap"):
		var bd := Build.new()
		var steel := mat(13, Color(0.20, 0.19, 0.18), Color(0.38, 0.22, 0.13), 0.0, 0.0)
		# turn the cube's diagonal upright: beams along the rotated x, y and z axes
		var q := Quaternion(Vector3(1, 1, 1).normalized(), Vector3.UP)
		var rot := Basis(q)
		var ln := 2.2
		var lift := ln * 0.5 / sqrt(3.0) + 0.08
		for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
			var dir: Vector3 = rot * ax
			var basis := Basis(Quaternion(Vector3.UP, dir))
			# an angle-iron beam: two plates at right angles
			box(bd.mb(steel), Vector3(0, lift, 0), Vector3(0.18, ln, 0.03), basis, 0)
			box(bd.mb(steel), Vector3(0, lift, 0), Vector3(0.03, ln, 0.18), basis, 0)
			bd.shape_box(Vector3(0, lift, 0), Vector3(0.2, ln, 0.2), basis)
		_cache["tanktrap"] = [bd.mesh(), bd.shapes, 1.2]
	var e: Array = _cache["tanktrap"]
	return _instance("TankTrap", e[0], e[1], e[2])


## A 16 m concrete helipad with an H in a circle (collision: a thin slab).
static func helipad() -> Node3D:
	if not _cache.has("helipad"):
		var bd := Build.new()
		var p := palette("temperate")
		var m := bd.mb(p["helipad"])
		var s := 8.0
		quad_face(m, Vector3(-s, 0.25, -s), Vector3(s, 0.25, -s), Vector3(s, 0.25, s), Vector3(-s, 0.25, s), Vector3.UP,
			[Vector2(-s, -s), Vector2(s, -s), Vector2(s, s), Vector2(-s, s)])
		box(bd.mb(p["concrete"]), Vector3(0, -0.15, 0), Vector3(s * 2.0, 0.8, s * 2.0), Basis(), 3)
		bd.shape_box(Vector3(0, 0.0, 0), Vector3(s * 2.0, 0.5, s * 2.0))
		# edge lights
		var lm := mat(7, Color(0.9, 0.75, 0.2), Color(0.5, 0.5, 0.5), 0.0, 0.2)
		for k in 8:
			var a := k * TAU / 8.0
			box(bd.mb(lm), Vector3(cos(a) * 7.4, 0.33, sin(a) * 7.4), Vector3(0.2, 0.16, 0.2))
		_cache["helipad"] = [bd.mesh(), bd.shapes, s * 1.41]
	var e: Array = _cache["helipad"]
	return _instance("Helipad", e[0], e[1], e[2])


## Fuel storage: two long tanks on concrete saddles, a tall tank, pipes and a ladder.
static func fuel_tanks() -> Node3D:
	if not _cache.has("fuel"):
		var bd := Build.new()
		var p := palette("temperate")
		var paint := mat(7, Color(0.58, 0.60, 0.56), Color(0.45, 0.45, 0.43), 0.5, 0.6)
		var olive := mat(7, Color(0.33, 0.36, 0.27), Color(0.5, 0.5, 0.45), 0.3, 0.5)
		for k in 2:
			var z := -2.2 + k * 4.4
			cylinder(bd.mb(paint if k == 0 else olive), Vector3(-4.5, 2.0, z), Vector3(4.5, 2.0, z), 1.5, 18)
			for sx in [-2.8, 2.8]:
				box(bd.mb(p["concrete"]), Vector3(sx, 0.35, z), Vector3(0.7, 1.0, 2.6))
			var s := CylinderShape3D.new()
			s.radius = 1.5
			s.height = 9.0
			bd.shapes.append([s, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, 2.0, z))])
			# walkway and ladder on top
			box(bd.mb(p["steel"]), Vector3(0, 3.55, z), Vector3(6.0, 0.06, 0.6))
		cylinder(bd.mb(paint), Vector3(7.5, 0.0, 0.0), Vector3(7.5, 6.0, 0.0), 2.0, 20)
		cylinder(bd.mb(paint), Vector3(7.5, 6.0, 0.0), Vector3(7.5, 6.5, 0.0), 1.2, 16)
		var s2 := CylinderShape3D.new()
		s2.radius = 2.0
		s2.height = 6.5
		bd.shapes.append([s2, Transform3D(Basis(), Vector3(7.5, 3.25, 0))])
		# pipes between them
		cylinder(bd.mb(p["steel"]), Vector3(-4.5, 0.6, -2.2), Vector3(-6.0, 0.6, 0.0), 0.12, 6)
		cylinder(bd.mb(p["steel"]), Vector3(4.5, 0.6, 2.2), Vector3(5.5, 0.6, 0.0), 0.12, 6)
		cylinder(bd.mb(p["steel"]), Vector3(-6.0, 0.6, 0.0), Vector3(5.5, 0.6, 0.0), 0.12, 6)
		for k in 14:
			cylinder(bd.mb(p["steel"]), Vector3(5.45, 0.3 + k * 0.4, -0.3), Vector3(5.45, 0.3 + k * 0.4, 0.3), 0.025, 4, false)
		_cache["fuel"] = [bd.mesh(), bd.shapes, 10.0]
	var e: Array = _cache["fuel"]
	return _instance("FuelTanks", e[0], e[1], e[2])


## A camouflage net draped over poles (no collision). Colours follow the biome.
static func camo_net(biome: String) -> Node3D:
	var key := "camonet|" + biome
	if not _cache.has(key):
		var cols := [Color(0.32, 0.40, 0.21), Color(0.42, 0.40, 0.26), Color(0.22, 0.27, 0.15)]
		match biome:
			"desert": cols = [Color(0.66, 0.56, 0.40), Color(0.54, 0.44, 0.30), Color(0.72, 0.64, 0.50)]
			"snow": cols = [Color(0.88, 0.89, 0.90), Color(0.70, 0.72, 0.74), Color(0.92, 0.93, 0.95)]
			"island": cols = [Color(0.30, 0.36, 0.20), Color(0.50, 0.46, 0.32), Color(0.22, 0.26, 0.14)]
		var tex := Look.cached_texture("camonet_" + biome, func() -> Image: return _net_image(cols, biome))
		var lm := ShaderMaterial.new()
		lm.shader = Trees.LEAF_SHADER
		lm.set_shader_parameter("leaf_tex", tex)
		lm.set_shader_parameter("noise_tex", Look.noise_texture())
		lm.set_shader_parameter("translucency", 0.3)
		lm.set_shader_parameter("variation", 0.0)
		lm.set_shader_parameter("wind", 0.25)
		lm.set_shader_parameter("leaf_roughness", 0.95)
		var m := MB.new()
		var n := 14
		var size := 13.0
		var poles := [Vector2(-4.5, -4.5), Vector2(4.5, -4.5), Vector2(4.5, 4.5), Vector2(-4.5, 4.5), Vector2(0, 0)]
		var noise := FastNoiseLite.new()
		noise.frequency = 0.25
		var hs := PackedFloat32Array()
		hs.resize((n + 1) * (n + 1))
		for j in n + 1:
			for i in n + 1:
				var x := (float(i) / n - 0.5) * size
				var z := (float(j) / n - 0.5) * size
				var hh := 0.6
				for pp in poles:
					var d := Vector2(x, z).distance_to(pp)
					hh = maxf(hh, (3.4 if pp == Vector2.ZERO else 3.0) - d * d * 0.06)
				var edge := maxf(absf(x), absf(z)) / (size * 0.5)
				hh = lerpf(hh, 0.4, smoothstep(0.7, 1.0, edge))
				hh += noise.get_noise_2d(x, z) * 0.25
				hs[j * (n + 1) + i] = hh
		var step := size / n
		for j in n + 1:
			for i in n + 1:
				var x := (float(i) / n - 0.5) * size
				var z := (float(j) / n - 0.5) * size
				var hx0 := hs[j * (n + 1) + maxi(i - 1, 0)]
				var hx1 := hs[j * (n + 1) + mini(i + 1, n)]
				var hz0 := hs[maxi(j - 1, 0) * (n + 1) + i]
				var hz1 := hs[mini(j + 1, n) * (n + 1) + i]
				var nrm := Vector3(hx0 - hx1, step * 2.0, hz0 - hz1).normalized()
				m.add(Vector3(x, hs[j * (n + 1) + i], z), nrm, Vector2(float(i) / n * 3.0, float(j) / n * 3.0), Vector2(0.5, 1.0), Color(0.8, 0.5, 0.4, 1.0))
		for j in n:
			for i in n:
				var a := j * (n + 1) + i
				m.raw_tri(a, a + 1, a + n + 1)
				m.raw_tri(a + 1, a + n + 2, a + n + 1)
		var bd := Build.new()
		var wood := palette(biome)["wood"] as Material
		for pp in poles:
			var ph := 3.4 if pp == Vector2.ZERO else 3.0
			cylinder(bd.mb(wood), Vector3(pp.x, 0, pp.y), Vector3(pp.x, ph - 0.05, pp.y), 0.06, 6)
		var mesh := bd.mesh()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, lm)
		_cache[key] = [mesh, [], 9.0]
	var e: Array = _cache[key]
	return _instance("CamoNet", e[0], e[1], e[2])


## Net texture: a mesh with leafy cloth garnish in three colours, holes between.
static func _net_image(cols: Array, biome: String) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(biome)
	var cv := Trees.Canvas.new(256, 256, cols[0])
	for k in 40:
		var y := k * 6.4
		cv.line(0, y, 256, y + 6, 1.2, 1.2, Color(0.15, 0.15, 0.12))
		cv.line(y, 0, y + 6, 256, 1.2, 1.2, Color(0.15, 0.15, 0.12))
	for k in 520:
		var c: Color = cols[rng.randi() % cols.size()]
		var x := rng.randf() * 256.0
		var y := rng.randf() * 256.0
		cv.leaf(x, y, rng.randf() * TAU, rng.randf_range(12.0, 22.0), rng.randf_range(4.0, 7.0), c * rng.randf_range(0.85, 1.1), 2, 0.0)
	return cv.image(0.5)
