extends RefCounted
## Goat War Front landmarks, set A: London, Moscow and Tokyo. Stylised original low-poly models built in code
## so each city is recognisable from the air.
##   var n: Node3D = Landmarks.build("clock_tower")     # null for an unknown id
## The result: origin on the ground at the footprint centre, facing -Z, children
##   "Whole"  (the intact model; the wheel's turning part is "Whole/Spin" at the hub, rotate it about local Z),
##   "Body"   (StaticBody3D, layer 1, mask 0, boxes / cylinders for the solid parts),
##   "Rubble" (hidden heap for when it is destroyed).
## Metas on the root: foot (Vector2 x, z), height, title, topple, hp.

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB
const GP := preload("res://scripts/battle/goat_props.gd")

const GOLD := Color(0.85, 0.66, 0.22)
const DARK := Color(0.08, 0.07, 0.07)
const DEFS := {
	"clock_tower": {"title": "THE CLOCK TOWER", "foot": Vector2(14, 14), "height": 75.0, "topple": true, "hp": 4000.0},
	"big_wheel": {"title": "THE BIG WHEEL", "foot": Vector2(52, 22), "height": 53.0, "topple": false, "hp": 6000.0},
	"dome": {"title": "THE GREAT DOME", "foot": Vector2(50, 50), "height": 60.0, "topple": false, "hp": 6000.0},
	"onion_church": {"title": "THE ONION DOMES", "foot": Vector2(44, 44), "height": 45.0, "topple": false, "hp": 6000.0},
	"bell_tower": {"title": "THE WHITE BELL TOWER", "foot": Vector2(14, 14), "height": 70.0, "topple": true, "hp": 4000.0},
	"lattice_tower": {"title": "THE RED TOWER", "foot": Vector2(40, 40), "height": 109.0, "topple": true, "hp": 6000.0},
	"pagoda": {"title": "THE PAGODA", "foot": Vector2(16, 16), "height": 35.0, "topple": true, "hp": 2500.0},
	"torii": {"title": "THE RED GATE", "foot": Vector2(16, 4), "height": 14.0, "topple": false, "hp": 2500.0},
}
## where the little goat flag goes (position, scale) under "Whole"
const FLAGS := {
	"clock_tower": [Vector3(0, 70, 0), 0.45],
	"big_wheel": [Vector3(8, 1.2, -8.5), 0.5],
	"dome": [Vector3(17, 34, -16.5), 0.5],
	"onion_church": [Vector3(0, 8.4, -15), 0.5],
	"lattice_tower": [Vector3(2.0, 85.5, 0), 0.5],
	"pagoda": [Vector3(7, 1.6, -7), 0.4],
}

static var _cache := {}


static func ids() -> Array:
	return DEFS.keys()


static func _lm_mesh_node(parent: Node, n: String, mesh: Mesh, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := K.mesh_node(parent, n, mesh, pos)
	var kinds: PackedStringArray = mesh.get_meta("kinds", PackedStringArray())
	for i in kinds.size():
		mi.set_surface_override_material(i, K.for_kind(kinds[i], "grey", -1, "ground"))
	return mi


static func build(id: String) -> Node3D:
	if not DEFS.has(id):
		return null
	if not _cache.has(id):
		_cache[id] = _make(id)
	var meshes: Dictionary = _cache[id]
	var d: Dictionary = DEFS[id]
	var root := Node3D.new()
	root.name = id
	root.set_meta("foot", d["foot"])
	root.set_meta("height", d["height"])
	root.set_meta("title", d["title"])
	root.set_meta("topple", d["topple"])
	root.set_meta("hp", d["hp"])
	var whole := K.node(root, "Whole")
	_lm_mesh_node(whole, "M", meshes["M"])
	if meshes.has("S"):
		var spin := K.node(whole, "Spin", Vector3(0, 27.5, 0))
		_lm_mesh_node(spin, "M", meshes["S"])
	if FLAGS.has(id):
		var f: Array = FLAGS[id]
		var fl: Node3D = GP.goat_flag()
		fl.position = f[0]
		fl.scale = Vector3.ONE * float(f[1])
		whole.add_child(fl)
		if id == "dome":
			var fl2: Node3D = GP.goat_flag()
			fl2.position = Vector3(-17, 34, -16.5)
			fl2.scale = Vector3.ONE * float(f[1])
			whole.add_child(fl2)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	_body(id, body)
	var rub := _lm_mesh_node(root, "Rubble", meshes["R"])
	rub.visible = false
	return root


static func _make(id: String) -> Dictionary:
	var out := {}
	match id:
		"clock_tower":
			out["M"] = _clock_mesh()
			out["R"] = _clock_rubble()
		"big_wheel":
			var m: Array = _wheel_meshes()
			out["M"] = m[0]
			out["S"] = m[1]
			out["R"] = _wheel_rubble()
		"dome":
			out["M"] = _dome_mesh()
			out["R"] = _dome_rubble()
		"onion_church":
			out["M"] = _church_mesh()
			out["R"] = _church_rubble()
		"bell_tower":
			out["M"] = _bell_mesh()
			out["R"] = _bell_rubble()
		"lattice_tower":
			out["M"] = _lattice_mesh()
			out["R"] = _lattice_rubble()
		"pagoda":
			out["M"] = _pagoda_mesh()
			out["R"] = _pagoda_rubble()
		"torii":
			out["M"] = _torii_mesh()
			out["R"] = _torii_rubble()
	return out


# ---------------------------------------------------------------- shared helpers
static func _dark(b: MB) -> void:
	b.raw(DARK, 0.5, 0.2)


## A square pyramid / frustum (axis aligned): half = half the side at y0, half2 at y1.
static func _pyr(b: MB, cx: float, cz: float, y0: float, y1: float, half: float, half2 := 0.0) -> void:
	b.push_at(Vector3(cx, 0, cz), Basis(Vector3.UP, PI * 0.25))
	b.cyl(Vector3(0, y0, 0), Vector3(0, y1, 0), half * 1.41421, 4, true, half2 * 1.41421, true)
	b.pop()


static func _bar(b: MB, p0: Vector3, p1: Vector3, r: float, segs := 4) -> void:
	b.cyl(p0, p1, r, segs, false)


## A stripe-painted onion dome, faceted, twisted by `twist` radians from bottom to top.
static func _onion(b: MB, c: Vector3, r: float, h: float, c1: Color, c2: Color, twist: float, segs := 12) -> void:
	var ts := [0.0, 0.1, 0.22, 0.36, 0.52, 0.68, 0.82, 0.93, 1.0]
	var fs := [0.62, 0.92, 1.0, 0.94, 0.76, 0.5, 0.28, 0.11, 0.0]
	for j in segs:
		b.raw(c1 if j % 2 == 0 else c2, 0.35, 0.3)
		for k in ts.size() - 1:
			var t0: float = ts[k]
			var t1: float = ts[k + 1]
			var f0: float = fs[k]
			var f1: float = fs[k + 1]
			var a0 := TAU * j / segs + twist * t0
			var a1 := TAU * (j + 1) / segs + twist * t0
			var a2 := TAU * (j + 1) / segs + twist * t1
			var a3 := TAU * j / segs + twist * t1
			var p0 := c + Vector3(cos(a0) * r * f0, h * t0, sin(a0) * r * f0)
			var p1 := c + Vector3(cos(a1) * r * f0, h * t0, sin(a1) * r * f0)
			var p2 := c + Vector3(cos(a2) * r * f1, h * t1, sin(a2) * r * f1)
			var p3 := c + Vector3(cos(a3) * r * f1, h * t1, sin(a3) * r * f1)
			var am := (a0 + a1 + a2 + a3) * 0.25
			b.quad(p0, p1, p2, p3, Vector3(cos(am), 0.15, sin(am)))


## windows (dark thin boxes) on the faces of an octagon (vertex on +X) whose faces are `d` from the axis.
static func _oct_windows(b: MB, y: float, h: float, w: float, d: float) -> void:
	_dark(b)
	for k in 8:
		var a := deg_to_rad(22.5 + 45.0 * k)
		b.push_at(Vector3(cos(a), 0, sin(a)) * d, Basis(Vector3.UP, -a))
		b.box(Vector3(0, y, 0), Vector3(0.3, h, w))
		b.pop()


## Rubble heap: n broken blocks piling up toward the middle of a (2hx x 2hz) area.
static func _heap(b: MB, sd: int, hx: float, hz: float, cols: Array, n: int, smin: float, smax: float, hmax: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	for i in n:
		var x := rng.randf_range(-hx, hx)
		var z := rng.randf_range(-hz, hz)
		var edge := maxf(absf(x) / hx, absf(z) / hz)
		var s := rng.randf_range(smin, smax)
		var y := hmax * pow(1.0 - edge, 0.8) * rng.randf() + s * 0.3
		b.raw(cols[i % cols.size()], 0.9)
		b.push_at(Vector3(x, y, z), Basis(Vector3(rng.randf() + 0.1, rng.randf() + 0.1, rng.randf() + 0.1).normalized(), rng.randf() * TAU))
		b.bbox(Vector3.ZERO, Vector3(s, s * rng.randf_range(0.5, 0.9), s * rng.randf_range(0.8, 1.4)), 0.08)
		b.pop()


## Twisted beams lying on the ground: each is two bent pieces.
static func _beams(b: MB, sd: int, hx: float, hz: float, col: Color, n: int, length: float, r: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd
	b.raw(col, 0.6, 0.5)
	for i in n:
		var a := Vector3(rng.randf_range(-hx, hx), rng.randf_range(0.3, 1.2), rng.randf_range(-hz, hz))
		var ang := rng.randf() * TAU
		var dir := Vector3(cos(ang), rng.randf_range(0.0, 0.25), sin(ang))
		var m := a + dir * length * 0.5
		var ang2 := ang + rng.randf_range(-0.8, 0.8)
		var e := m + Vector3(cos(ang2), rng.randf_range(-0.1, 0.3), sin(ang2)) * length * 0.5
		m.y = maxf(m.y, 0.3)
		e.y = maxf(e.y, 0.3)
		b.cyl(a, m, r, 5, true)
		b.cyl(m, e, r, 5, true)


# collision helpers
static func _cbox(body: StaticBody3D, c: Vector3, s: Vector3, yaw := 0.0) -> void:
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = s
	cs.shape = bs
	cs.transform = Transform3D(Basis(Vector3.UP, yaw), c)
	body.add_child(cs)


static func _ccyl(body: StaticBody3D, c: Vector3, r: float, h: float) -> void:
	var cs := CollisionShape3D.new()
	var s := CylinderShape3D.new()
	s.radius = r
	s.height = h
	cs.shape = s
	cs.position = c
	body.add_child(cs)


static func _cbar(body: StaticBody3D, a: Vector3, e: Vector3, t: float) -> void:
	var d := e - a
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(t, t, d.length())
	cs.shape = bs
	var up := Vector3.RIGHT if absf(d.normalized().y) > 0.95 else Vector3.UP
	cs.transform = Transform3D(Basis.looking_at(d.normalized(), up), (a + e) * 0.5)
	body.add_child(cs)


static func _body(id: String, body: StaticBody3D) -> void:
	match id:
		"clock_tower":
			_cbox(body, Vector3(0, 22, 0), Vector3(12, 44, 12))
			_cbox(body, Vector3(0, 51.5, 0), Vector3(13.5, 15, 13.5))
			_cbox(body, Vector3(0, 64, 0), Vector3(7, 10, 7))
		"big_wheel":
			_cbar(body, Vector3(0, 27.5, 2.5), Vector3(-12, 0, 8), 2.0)
			_cbar(body, Vector3(0, 27.5, 2.5), Vector3(12, 0, 8), 2.0)
			_cbox(body, Vector3(0, 0.6, -6.5), Vector3(20, 1.2, 7))
			_cbox(body, Vector3(-6, 2.8, -7.5), Vector3(6, 3.6, 4))
		"dome":
			_cbox(body, Vector3(0, 11, 0), Vector3(40, 22, 38))
			_cbox(body, Vector3(0, 8, -22.5), Vector3(34, 16, 6))
			_cbox(body, Vector3(0, 8, 21), Vector3(20, 16, 6))
			_ccyl(body, Vector3(0, 29.5, 0), 12.5, 15)
			_ccyl(body, Vector3(0, 43.5, 0), 10.5, 13)
			_cbox(body, Vector3(17, 28, -16.5), Vector3(7, 12, 7))
			_cbox(body, Vector3(-17, 28, -16.5), Vector3(7, 12, 7))
		"onion_church":
			_cbox(body, Vector3(0, 4, 0), Vector3(34, 8, 34))
			_ccyl(body, Vector3(0, 20, 0), 6.5, 24)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					_ccyl(body, Vector3(sx * 14, 14, sz * 14), 4.0, 12)
			for p: Vector2 in [Vector2(17, 0), Vector2(-17, 0), Vector2(0, 17), Vector2(0, -17)]:
				_ccyl(body, Vector3(p.x, 11, p.y), 3.0, 6)
		"bell_tower":
			_ccyl(body, Vector3(0, 12, 0), 6.0, 24)
			_ccyl(body, Vector3(0, 35, 0), 4.8, 22)
			_ccyl(body, Vector3(0, 55, 0), 3.8, 26)
		"lattice_tower":
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					_cbar(body, Vector3(sx * _lat_half(0), 0, sz * _lat_half(0)), Vector3(sx * _lat_half(50), 50, sz * _lat_half(50)), 2.4)
					_cbar(body, Vector3(sx * _lat_half(50), 50, sz * _lat_half(50)), Vector3(sx * _lat_half(100), 100, sz * _lat_half(100)), 1.6)
			_cbox(body, Vector3(0, 50, 0), Vector3(21, 5, 21))
			_cbox(body, Vector3(0, 84, 0), Vector3(9, 4, 9))
		"pagoda":
			_cbox(body, Vector3(0, 0.8, 0), Vector3(15.5, 1.6, 15.5))
			for i in 5:
				var e := 7.0 - i * 0.7
				_cbox(body, Vector3(0, 1.6 + i * 5.7 + 2.8, 0), Vector3(e * 2.0 - 1.0, 5.6, e * 2.0 - 1.0))
		"torii":
			_ccyl(body, Vector3(-5, 5.5, 0), 0.8, 11)
			_ccyl(body, Vector3(5, 5.5, 0), 0.8, 11)
			_cbox(body, Vector3(0, 12.4, 0), Vector3(16, 2.2, 2.8))


# ---------------------------------------------------------------- London: the clock tower
static func _clock_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.25
	var stone := Color(0.66, 0.58, 0.41)
	var stone2 := Color(0.5, 0.44, 0.32)
	var roof := Color(0.34, 0.5, 0.45)
	b.raw(stone2, 0.9)
	b.bbox(Vector3(0, 2, 0), Vector3(14, 4, 14), 0.2)
	b.raw(stone, 0.9)
	b.bbox(Vector3(0, 24, 0), Vector3(11, 40, 11), 0.1)
	# vertical stone ribs: corner buttresses and a rib in the middle of every face
	b.raw(stone2, 0.9)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bbox(Vector3(sx * 5.4, 24, sz * 5.4), Vector3(1.9, 40, 1.9), 0.1)
	for s: float in [-1.0, 1.0]:
		b.bbox(Vector3(0, 24, s * 5.7), Vector3(1.5, 40, 0.7), 0.05)
		b.bbox(Vector3(s * 5.7, 24, 0), Vector3(0.7, 40, 1.5), 0.05)
		b.bbox(Vector3(-2.7, 24, s * 5.65), Vector3(0.7, 40, 0.5), 0.05)
		b.bbox(Vector3(2.7, 24, s * 5.65), Vector3(0.7, 40, 0.5), 0.05)
		b.bbox(Vector3(s * 5.65, 24, -2.7), Vector3(0.5, 40, 0.7), 0.05)
		b.bbox(Vector3(s * 5.65, 24, 2.7), Vector3(0.5, 40, 0.7), 0.05)
	_dark(b)
	for k in 4:
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, k * PI * 0.5))
		for y: float in [12.0, 24.0, 35.0]:
			b.box(Vector3(-1.3, y, -5.7), Vector3(0.8, 4.0, 0.3))
			b.box(Vector3(1.3, y, -5.7), Vector3(0.8, 4.0, 0.3))
		b.pop()
	b.raw(stone2, 0.9)
	b.bbox(Vector3(0, 44.6, 0), Vector3(13.4, 1.4, 13.4), 0.15)
	b.raw(stone, 0.9)
	b.bbox(Vector3(0, 51.5, 0), Vector3(12, 13, 12), 0.1)
	b.raw(stone2, 0.9)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bbox(Vector3(sx * 6.0, 51.5, sz * 6.0), Vector3(2.0, 13, 2.0), 0.1)
	# four big clock faces
	for k in 4:
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, k * PI * 0.5))
		b.raw(GOLD, 0.4, 0.7)
		b.cyl(Vector3(0, 51.5, -6.0), Vector3(0, 51.5, -6.25), 4.9, 20)
		b.lamp(Color(1.0, 0.97, 0.85), 0.9)
		b.cyl(Vector3(0, 51.5, -6.25), Vector3(0, 51.5, -6.5), 4.3, 20)
		_dark(b)
		for h in 12:
			var a := h * TAU / 12.0
			b.push_at(Vector3(sin(a) * 3.6, 51.5 + cos(a) * 3.6, -6.6), Basis(Vector3.BACK, -a))
			b.box(Vector3.ZERO, Vector3(0.3, 0.7, 0.1))
			b.pop()
		b.push_at(Vector3(0, 51.5, -6.7), Basis(Vector3.BACK, -0.9))
		b.box(Vector3(0, 1.0, 0), Vector3(0.45, 2.2, 0.1))
		b.pop()
		b.push_at(Vector3(0, 51.5, -6.75), Basis(Vector3.BACK, 0.35))
		b.box(Vector3(0, 1.6, 0), Vector3(0.3, 3.5, 0.1))
		b.pop()
		b.pop()
	b.raw(stone2, 0.9)
	b.bbox(Vector3(0, 58.6, 0), Vector3(13.8, 1.4, 13.8), 0.15)
	# the steep green-grey spire, dormers, corner pinnacles
	b.raw(roof, 0.5, 0.3)
	_pyr(b, 0, 0, 59.3, 70.0, 5.2, 0.3)
	for k in 4:
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, k * PI * 0.5))
		b.raw(stone, 0.9)
		b.bbox(Vector3(0, 62.2, -4.0), Vector3(1.6, 2.2, 1.0), 0.05)
		b.raw(roof, 0.5, 0.3)
		_pyr(b, 0, -3.9, 63.2, 65.0, 1.0, 0.0)
		b.pop()
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.raw(stone, 0.9)
			b.bbox(Vector3(sx * 6.0, 60.4, sz * 6.0), Vector3(1.5, 2.2, 1.5), 0.05)
			b.raw(roof, 0.5, 0.3)
			_pyr(b, sx * 6.0, sz * 6.0, 61.5, 66.0, 0.8, 0.0)
	b.raw(GOLD, 0.35, 0.8)
	b.cyl(Vector3(0, 69.8, 0), Vector3(0, 71.0, 0), 0.2, 6)
	return b.commit("clock_tower")


static func _clock_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	_heap(b, 11, 7.0, 7.0, [Color(0.6, 0.53, 0.38), Color(0.46, 0.4, 0.3)], 22, 1.5, 3.4, 4.0)
	b.raw(Color(0.34, 0.5, 0.45), 0.6, 0.3)
	b.push_at(Vector3(2, 1.2, 1), Basis(Vector3(0.3, 1, 0.2).normalized(), 0.9))
	_pyr(b, 0, 0, 0, 5, 2.5, 0.1)
	b.pop()
	b.lamp(Color(1.0, 0.97, 0.85), 0.5)
	b.push_at(Vector3(-2.5, 2.2, -3), Basis(Vector3.RIGHT, 1.2))
	b.cyl(Vector3.ZERO, Vector3(0, 0.3, 0), 3.0, 14)
	b.pop()
	return b.commit("clock_rubble")


# ---------------------------------------------------------------- London: the big wheel
const WHEEL_R := 23.0
const WHEEL_HUB := 27.5


static func _wheel_meshes() -> Array:
	var white := Color(0.93, 0.94, 0.96)
	# the fixed part
	var b := MB.new()
	b.dirt = 0.2
	b.raw(white, 0.45, 0.2)
	var hub := Vector3(0, WHEEL_HUB, 2.5)
	b.cyl(Vector3(0, WHEEL_HUB, -3.5), Vector3(0, WHEEL_HUB, 4.0), 1.0, 10)
	for sx: float in [-1.0, 1.0]:
		var foot := Vector3(sx * 12.0, 0, 8.0)
		b.cyl(foot, hub, 1.1, 8, true, 0.8)
		# cross strut
		b.cyl(Vector3(sx * 7.6, 10.0, 6.0), Vector3(0, 10.0, 6.0), 0.35, 6)
		b.raw(Color(0.4, 0.4, 0.42), 0.6, 0.5)
		b.bbox(Vector3(sx * 12.0, 0.4, 8.0), Vector3(3.0, 0.8, 3.0), 0.1)
		b.raw(white, 0.45, 0.2)
	# boarding platform and a little station
	b.raw(Color(0.55, 0.55, 0.57), 0.8)
	b.bbox(Vector3(0, 0.6, -6.5), Vector3(20, 1.2, 7), 0.1)
	b.raw(white, 0.5)
	b.bbox(Vector3(-6, 3.0, -7.5), Vector3(6, 3.6, 4), 0.1)
	b.raw(Color(0.18, 0.4, 0.6), 0.4, 0.2)
	b.bbox(Vector3(-6, 5.0, -7.5), Vector3(7, 0.5, 5), 0.1)
	b.lamp(Color(0.7, 0.9, 1.0), 0.4)
	b.box(Vector3(-6, 3.0, -9.55), Vector3(4.4, 1.6, 0.1))
	b.raw(Color(0.9, 0.9, 0.92), 0.5)
	for x: float in [-1.0, 1.0]:
		b.cyl(Vector3(x * 9.6, 1.2, -9.6), Vector3(x * 9.6, 3.2, -9.6), 0.12, 4)
	var fixed := b.commit("wheel_fixed")
	# the turning part, built around the hub (origin = hub)
	var s := MB.new()
	s.dirt = 0.0
	s.raw(white, 0.45, 0.2)
	var n := 40
	for zz: float in [-1.2, 1.2]:
		for i in n:
			var a0 := TAU * i / n
			var a1 := TAU * (i + 1) / n
			s.cyl(Vector3(cos(a0) * WHEEL_R, sin(a0) * WHEEL_R, zz), Vector3(cos(a1) * WHEEL_R, sin(a1) * WHEEL_R, zz), 0.4, 6, false)
	s.cyl(Vector3(0, 0, -2.5), Vector3(0, 0, 3.0), 1.5, 10)
	s.sphere(Vector3.ZERO, 2.0, 10, 5)
	for i in 16:
		var a := TAU * i / 16.0
		var rim := Vector3(cos(a) * WHEEL_R, sin(a) * WHEEL_R, 0)
		for zz: float in [-1.2, 1.2]:
			_bar(s, Vector3(0, 0, zz), rim + Vector3(0, 0, zz), 0.12)
		_bar(s, rim + Vector3(0, 0, -1.2), rim + Vector3(0, 0, 1.2), 0.22)
	for i in 28:
		var a := TAU * (i + 0.5) / 28.0
		var rim := Vector3(cos(a) * WHEEL_R, sin(a) * WHEEL_R, 0)
		var pc := Vector3(cos(a) * (WHEEL_R + 1.4), sin(a) * (WHEEL_R + 1.4), 0)
		s.raw(Color(0.62, 0.8, 0.95) if i % 2 == 0 else white, 0.3, 0.3)
		s.sphere(pc, 1.1, 8, 4, Vector3(1.0, 1.0, 1.5))
		s.raw(white, 0.45, 0.2)
		_bar(s, rim, pc, 0.1)
	var spin := s.commit("wheel_spin")
	return [fixed, spin]


static func _wheel_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	var white := Color(0.93, 0.94, 0.96)
	_heap(b, 5, 9.0, 8.0, [Color(0.6, 0.6, 0.62), white], 14, 1.2, 3.0, 2.5)
	# the bent rim lying on the ground: two arcs
	b.raw(white, 0.5, 0.3)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for arc in 2:
		var a0 := 0.2 + arc * PI
		var steps := 12
		for i in steps:
			var t0 := a0 + i * 0.22
			var t1 := a0 + (i + 1) * 0.22
			var w0 := rng.randf_range(0.2, 1.8)
			var w1 := rng.randf_range(0.2, 1.8)
			b.cyl(Vector3(cos(t0) * 23.0, w0, sin(t0) * 8.0), Vector3(cos(t1) * 23.0, w1, sin(t1) * 8.0), 0.45, 5, true)
	_beams(b, 9, 16.0, 7.0, white, 9, 9.0, 0.3)
	for i in 6:
		b.raw(Color(0.62, 0.8, 0.95) if i % 2 == 0 else white, 0.4)
		b.sphere(Vector3(rng.randf_range(-20, 20), 0.8, rng.randf_range(-8, 8)), 1.1, 8, 4, Vector3(1.0, 1.0, 1.5))
	return b.commit("wheel_rubble")


# ---------------------------------------------------------------- London: the great dome
static func _dome_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.25
	var stone := Color(0.82, 0.79, 0.7)
	var stone2 := Color(0.68, 0.65, 0.57)
	var lead := Color(0.45, 0.48, 0.52)
	b.raw(stone2, 0.9)
	b.bbox(Vector3(0, 0.5, -22), Vector3(40, 1.0, 8), 0.1)
	b.bbox(Vector3(0, 1.1, -22), Vector3(36, 0.6, 6.5), 0.1)
	b.raw(stone, 0.9)
	b.bbox(Vector3(0, 11, 0), Vector3(40, 22, 38), 0.2)
	b.bbox(Vector3(0, 8, 21), Vector3(20, 16, 6), 0.2)
	b.bbox(Vector3(0, 22.4, 0), Vector3(41, 1.2, 39), 0.15)
	# portico: eight columns, beam and a triangular pediment
	b.raw(stone, 0.85)
	for i in 8:
		var x := -14.0 + i * 4.0
		b.cyl(Vector3(x, 1.4, -22.5), Vector3(x, 15.0, -22.5), 0.85, 10)
	b.raw(stone2, 0.9)
	b.bbox(Vector3(0, 16.0, -22.5), Vector3(32, 2.0, 5.6), 0.1)
	b.raw(stone, 0.9)
	b.push_at(Vector3(0, 17.0, 0))
	b.stack_z(PackedVector2Array([Vector2(-16, 0), Vector2(16, 0), Vector2(0, 5.5)]), [[-25.2, 0.0], [-19.8, 0.0]])
	b.pop()
	# windows
	_dark(b)
	for s: float in [-1.0, 1.0]:
		for i in 5:
			var z := -13.0 + i * 6.5
			b.box(Vector3(s * 20.0, 6.0, z), Vector3(0.3, 4.0, 1.8))
			b.box(Vector3(s * 20.0, 15.0, z), Vector3(0.3, 3.5, 1.8))
	for i in 3:
		b.box(Vector3(-8.0 + i * 8.0, 7.5, -19.1), Vector3(2.4, 7.0, 0.3))
	# twin front towers
	for s: float in [-1.0, 1.0]:
		b.raw(stone, 0.9)
		b.bbox(Vector3(s * 17.0, 28.0, -16.5), Vector3(7, 12, 7), 0.15)
		b.raw(stone2, 0.9)
		b.bbox(Vector3(s * 17.0, 34.3, -16.5), Vector3(8, 0.8, 8), 0.1)
		_dark(b)
		b.box(Vector3(s * 17.0, 29.0, -20.05), Vector3(2.0, 5.0, 0.3))
	# the drum, colonnade and lead dome
	b.raw(stone, 0.9)
	b.bbox(Vector3(0, 25, 0), Vector3(30, 6, 30), 0.2)
	b.cyl(Vector3(0, 28, 0), Vector3(0, 36, 0), 11.5, 24)
	b.raw(stone2, 0.85)
	for i in 16:
		var a := TAU * i / 16.0
		b.cyl(Vector3(cos(a) * 12.4, 28.0, sin(a) * 12.4), Vector3(cos(a) * 12.4, 35.6, sin(a) * 12.4), 0.55, 6)
	b.raw(stone, 0.9)
	b.cyl(Vector3(0, 35.6, 0), Vector3(0, 36.8, 0), 13.4, 24)
	b.raw(lead, 0.45, 0.4)
	b.lathe(PackedVector2Array([Vector2(0, 36.5), Vector2(11.9, 36.5), Vector2(11.7, 39.0), Vector2(10.7, 43.0), Vector2(8.9, 47.0), Vector2(6.3, 50.5), Vector2(3.4, 52.8), Vector2(2.6, 53.6)]), 24, true, 60.0)
	b.raw(stone, 0.9)
	b.cyl(Vector3(0, 53.4, 0), Vector3(0, 56.4, 0), 2.3, 12)
	b.raw(GOLD, 0.35, 0.8)
	b.cyl(Vector3(0, 56.4, 0), Vector3(0, 57.7, 0), 2.7, 12, true, 0.3)
	b.sphere(Vector3(0, 58.6, 0), 1.0, 10, 5)
	return b.commit("dome")


static func _dome_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	_heap(b, 31, 23.0, 23.0, [Color(0.78, 0.75, 0.67), Color(0.62, 0.59, 0.52), Color(0.45, 0.48, 0.52)], 46, 2.0, 5.0, 6.0)
	b.raw(Color(0.82, 0.79, 0.7), 0.85)
	var rng := RandomNumberGenerator.new()
	rng.seed = 32
	for i in 6:
		var a := rng.randf() * TAU
		var p := Vector3(cos(a) * 14.0, 1.0, sin(a) * 14.0)
		b.cyl(p, p + Vector3(cos(a + 1.3), rng.randf_range(0.0, 0.2), sin(a + 1.3)) * 8.0, 0.85, 8)
	b.raw(GOLD, 0.35, 0.8)
	b.sphere(Vector3(6, 0.9, 5), 1.0, 8, 4)
	return b.commit("dome_rubble")


# ---------------------------------------------------------------- Moscow: the onion domes
static func _church_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.25
	var brick := Color(0.62, 0.2, 0.15)
	var brick2 := Color(0.5, 0.16, 0.12)
	var white := Color(0.9, 0.88, 0.82)
	var red := Color(0.8, 0.12, 0.1)
	var green := Color(0.12, 0.55, 0.28)
	var blue := Color(0.15, 0.32, 0.75)
	b.raw(brick, 0.85)
	b.bbox(Vector3(0, 4, 0), Vector3(34, 8, 34), 0.2)
	b.raw(white, 0.8)
	b.bbox(Vector3(0, 8.2, 0), Vector3(35, 0.6, 35), 0.1)
	b.bbox(Vector3(0, 4.0, 0), Vector3(35, 0.5, 35), 0.1)
	_dark(b)
	for k in 4:
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, k * PI * 0.5))
		for x: float in [-9.0, -3.0, 3.0, 9.0]:
			b.box(Vector3(x, 6.0, -17.0), Vector3(1.4, 2.6, 0.3))
		b.box(Vector3(0, 2.0, -17.05), Vector3(4.0, 3.8, 0.3))
		b.pop()
	# the tall middle tower
	b.raw(brick, 0.85)
	b.cyl(Vector3(0, 8, 0), Vector3(0, 24, 0), 7.0, 8, true, 6.0, true)
	b.raw(white, 0.8)
	b.cyl(Vector3(0, 24, 0), Vector3(0, 24.8, 0), 6.5, 8, true, -1.0, true)
	b.cyl(Vector3(0, 24.8, 0), Vector3(0, 30, 0), 4.6, 8, true, -1.0, true)
	_oct_windows(b, 27.5, 3.0, 1.2, 4.6 * 0.924)
	_oct_windows(b, 17.0, 6.0, 1.4, 6.5 * 0.924)
	_onion(b, Vector3(0, 30, 0), 6.0, 11.0, red, white, 1.6, 16)
	b.raw(GOLD, 0.3, 0.8)
	b.cyl(Vector3(0, 40.5, 0), Vector3(0, 45.0, 0), 0.25, 6, true, 0.05)
	b.sphere(Vector3(0, 42.2, 0), 0.6, 8, 4)
	# four corner towers
	var pals := [[green, GOLD], [blue, white], [GOLD, red], [green, white]]
	var idx := 0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			var c := Vector3(sx * 14.0, 0, sz * 14.0)
			b.raw(brick2, 0.85)
			b.cyl(c + Vector3(0, 8, 0), c + Vector3(0, 18, 0), 4.2, 8, true, 3.8, true)
			b.raw(white, 0.8)
			b.cyl(c + Vector3(0, 18, 0), c + Vector3(0, 22, 0), 2.8, 8, true, -1.0, true)
			var pal: Array = pals[idx]
			_onion(b, c + Vector3(0, 22, 0), 3.8, 8.0, pal[0], pal[1], 1.4 * (1.0 if idx % 2 == 0 else -1.0), 12)
			b.raw(GOLD, 0.3, 0.8)
			b.cyl(c + Vector3(0, 29.5, 0), c + Vector3(0, 33.0, 0), 0.2, 6, true, 0.05)
			b.sphere(c + Vector3(0, 30.7, 0), 0.45, 8, 4)
			idx += 1
	# four small side chapels
	var spal := [[red, GOLD], [blue, GOLD], [green, white], [red, white]]
	var si := 0
	for p: Vector2 in [Vector2(17, 0), Vector2(-17, 0), Vector2(0, 17), Vector2(0, -17)]:
		var c := Vector3(p.x, 0, p.y)
		b.raw(brick, 0.85)
		b.cyl(c + Vector3(0, 8, 0), c + Vector3(0, 14, 0), 3.0, 8, true, 2.8, true)
		b.raw(white, 0.8)
		b.cyl(c + Vector3(0, 14, 0), c + Vector3(0, 17, 0), 2.0, 8, true, -1.0, true)
		var pal2: Array = spal[si]
		_onion(b, c + Vector3(0, 17, 0), 2.7, 6.0, pal2[0], pal2[1], 1.2, 10)
		b.raw(GOLD, 0.3, 0.8)
		b.cyl(c + Vector3(0, 22.5, 0), c + Vector3(0, 25.0, 0), 0.15, 6, true, 0.04)
		si += 1
	return b.commit("onion_church")


static func _church_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	_heap(b, 41, 19.0, 19.0, [Color(0.62, 0.2, 0.15), Color(0.5, 0.16, 0.12), Color(0.9, 0.88, 0.82)], 40, 1.5, 4.0, 5.0)
	var cols := [Color(0.8, 0.12, 0.1), Color(0.12, 0.55, 0.28), Color(0.15, 0.32, 0.75), GOLD, Color(0.9, 0.88, 0.82)]
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	for i in 5:
		b.raw(cols[i], 0.4, 0.3)
		b.sphere(Vector3(rng.randf_range(-16, 16), 1.8, rng.randf_range(-16, 16)), 3.0, 10, 5, Vector3(1.0, 0.8, 1.0))
	return b.commit("church_rubble")


# ---------------------------------------------------------------- Moscow: the white bell tower
static func _bell_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.25
	var white := Color(0.93, 0.92, 0.88)
	var grey := Color(0.6, 0.58, 0.54)
	b.raw(grey, 0.9)
	b.cyl(Vector3(0, 0, 0), Vector3(0, 3, 0), 7.0, 8, true, 6.6, true)
	b.raw(white, 0.8)
	b.cyl(Vector3(0, 3, 0), Vector3(0, 24, 0), 6.2, 8, true, 5.5, true)
	_oct_windows(b, 12.0, 4.0, 1.4, 5.9 * 0.924)
	_oct_windows(b, 19.5, 2.4, 1.0, 5.7 * 0.924)
	b.raw(GOLD, 0.4, 0.6)
	b.cyl(Vector3(0, 24, 0), Vector3(0, 25, 0), 6.0, 8, true, -1.0, true)
	b.raw(white, 0.8)
	b.cyl(Vector3(0, 25, 0), Vector3(0, 38, 0), 5.0, 8, true, 4.5, true)
	_oct_windows(b, 32.0, 4.5, 1.2, 4.7 * 0.924)
	b.raw(GOLD, 0.4, 0.6)
	b.cyl(Vector3(0, 38, 0), Vector3(0, 39, 0), 5.0, 8, true, -1.0, true)
	b.raw(white, 0.8)
	b.cyl(Vector3(0, 39, 0), Vector3(0, 49, 0), 4.2, 8, true, 3.8, true)
	_oct_windows(b, 44.0, 3.5, 1.0, 4.0 * 0.924)
	b.raw(GOLD, 0.4, 0.6)
	b.cyl(Vector3(0, 49, 0), Vector3(0, 50, 0), 4.4, 8, true, -1.0, true)
	# the open bell chamber: pillars and dark arches
	b.raw(white, 0.8)
	b.cyl(Vector3(0, 50, 0), Vector3(0, 57, 0), 3.4, 8, true, -1.0, true)
	_oct_windows(b, 53.5, 5.0, 1.8, 3.4 * 0.924)
	b.raw(white, 0.8)
	for k in 8:
		var a := deg_to_rad(45.0 * k)
		b.cyl(Vector3(cos(a) * 3.5, 50, sin(a) * 3.5), Vector3(cos(a) * 3.5, 57, sin(a) * 3.5), 0.45, 6)
	b.bbox(Vector3(0, 57.4, 0), Vector3(8.6, 0.8, 8.6), 0.1)
	b.cyl(Vector3(0, 57, 0), Vector3(0, 58, 0), 4.6, 8, true, -1.0, true)
	b.cyl(Vector3(0, 58, 0), Vector3(0, 60, 0), 2.5, 8, true, -1.0, true)
	# gold onion and finial
	b.raw(GOLD, 0.3, 0.85)
	b.lathe(PackedVector2Array([Vector2(0, 60), Vector2(2.3, 60), Vector2(3.3, 61.4), Vector2(3.4, 62.8), Vector2(2.7, 64.3), Vector2(1.5, 65.6), Vector2(0.7, 66.5), Vector2(0.25, 67.2)]), 12, true, 55.0)
	b.cyl(Vector3(0, 67.0, 0), Vector3(0, 70.0, 0), 0.25, 6, true, 0.05)
	b.sphere(Vector3(0, 68.0, 0), 0.5, 8, 4)
	return b.commit("bell_tower")


static func _bell_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	_heap(b, 51, 7.0, 7.0, [Color(0.9, 0.88, 0.82), Color(0.6, 0.58, 0.54)], 20, 1.4, 3.2, 3.5)
	b.raw(GOLD, 0.3, 0.85)
	b.sphere(Vector3(2.0, 1.8, 1.0), 2.4, 10, 5, Vector3(1.0, 0.9, 1.0))
	b.raw(Color(0.9, 0.88, 0.82), 0.8)
	b.push_at(Vector3(-1, 1.0, 3), Basis(Vector3.UP, 0.6))
	b.cyl(Vector3(0, 0.4, 0), Vector3(10, 0.9, 0), 3.0, 8, true, 2.8, true)
	b.pop()
	return b.commit("bell_rubble")


# ---------------------------------------------------------------- Tokyo: the red lattice tower
static func _lat_half(y: float) -> float:
	return 2.0 + 16.0 * pow(maxf(1.0 - y / 100.0, 0.0), 1.7)


const LAT_L := [0.0, 12.0, 25.0, 38.0, 50.0, 62.0, 74.0, 84.0, 92.0, 100.0]


static func _lattice_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.2
	var orange := Color(0.92, 0.3, 0.08)
	var white := Color(0.93, 0.93, 0.9)
	var corners := [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	var nb: int = LAT_L.size() - 1
	for i in nb:
		var y0: float = LAT_L[i]
		var y1: float = LAT_L[i + 1]
		var h0 := _lat_half(y0)
		var h1 := _lat_half(y1)
		var r0 := 1.1 - 0.7 * y0 / 100.0
		var r1 := 1.1 - 0.7 * y1 / 100.0
		var col := orange if i % 2 == 0 else white
		var other := white if i % 2 == 0 else orange
		for c in 4:
			var ca: Vector2 = corners[c]
			var cb: Vector2 = corners[(c + 1) % 4]
			var a0 := Vector3(ca.x * h0, y0, ca.y * h0)
			var a1 := Vector3(ca.x * h1, y1, ca.y * h1)
			var b0 := Vector3(cb.x * h0, y0, cb.y * h0)
			var b1 := Vector3(cb.x * h1, y1, cb.y * h1)
			b.raw(col, 0.55, 0.3)
			b.cyl(a0, a1, r0, 6, false, r1)
			b.raw(other, 0.55, 0.3)
			_bar(b, a0, b1, 0.25)
			_bar(b, b0, a1, 0.25)
			_bar(b, a1, b1, 0.3)
	# the main deck (about 45%) and the small upper deck
	b.raw(orange, 0.5, 0.3)
	b.bbox(Vector3(0, 48.2, 0), Vector3(20, 2.4, 20), 0.2)
	b.raw(white, 0.5, 0.3)
	b.bbox(Vector3(0, 52.4, 0), Vector3(22, 0.8, 22), 0.15)
	b.bbox(Vector3(0, 46.6, 0), Vector3(17, 1.2, 17), 0.15)
	b.lamp(Color(1.0, 0.95, 0.7), 0.5)
	b.box(Vector3(0, 50.6, 0), Vector3(21.2, 1.8, 21.2))
	b.raw(orange, 0.5, 0.3)
	b.bbox(Vector3(0, 82.6, 0), Vector3(8.4, 1.6, 8.4), 0.15)
	b.raw(white, 0.5, 0.3)
	b.bbox(Vector3(0, 85.6, 0), Vector3(9.4, 0.6, 9.4), 0.1)
	b.lamp(Color(1.0, 0.95, 0.7), 0.5)
	b.box(Vector3(0, 84.2, 0), Vector3(8.8, 1.6, 8.8))
	# the mast and antenna, striped
	for i in 4:
		var y := 98.0 + i * 2.5
		b.raw(orange if i % 2 == 0 else white, 0.5, 0.3)
		b.cyl(Vector3(0, y, 0), Vector3(0, y + 2.5, 0), 0.6 - i * 0.1, 8, true, 0.5 - i * 0.1)
	b.raw(white, 0.5, 0.3)
	b.cyl(Vector3(0, 108.0, 0), Vector3(0, 108.8, 0), 0.15, 6)
	# glowing red aircraft lights
	b.lamp(Color(1.0, 0.1, 0.05), 2.0)
	b.sphere(Vector3(0, 108.8, 0), 0.4, 8, 4)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.sphere(Vector3(sx * 10.8, 53.2, sz * 10.8), 0.5, 8, 4)
			b.sphere(Vector3(sx * 4.8, 86.0, sz * 4.8), 0.4, 8, 4)
	b.sphere(Vector3(0, 98.0, 0), 0.45, 8, 4)
	return b.commit("lattice_tower")


static func _lattice_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	_heap(b, 61, 12.0, 12.0, [Color(0.92, 0.3, 0.08), Color(0.93, 0.93, 0.9), Color(0.4, 0.4, 0.42)], 26, 1.2, 3.0, 3.0)
	_beams(b, 62, 14.0, 14.0, Color(0.92, 0.3, 0.08), 8, 12.0, 0.7)
	_beams(b, 63, 14.0, 14.0, Color(0.93, 0.93, 0.9), 7, 12.0, 0.6)
	b.raw(Color(0.92, 0.3, 0.08), 0.5, 0.3)
	b.bbox(Vector3(6, 1.6, -5), Vector3(11, 2.2, 11), 0.2)
	b.lamp(Color(1.0, 0.1, 0.05), 1.0)
	b.sphere(Vector3(-8, 0.6, 7), 0.5, 8, 4)
	return b.commit("lattice_rubble")


# ---------------------------------------------------------------- Tokyo: the pagoda
static func _pagoda_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.25
	var cream := Color(0.9, 0.85, 0.7)
	var red := Color(0.72, 0.12, 0.08)
	var roof := Color(0.14, 0.16, 0.2)
	b.raw(Color(0.5, 0.5, 0.5), 0.9)
	b.bbox(Vector3(0, 0.8, 0), Vector3(15.5, 1.6, 15.5), 0.15)
	b.bbox(Vector3(0, 0.3, -7.9), Vector3(5, 0.6, 1.2), 0.05)
	for i in 5:
		var e := 7.0 - i * 0.7
		var y0 := 1.6 + i * 5.7
		var bh := e - 1.8
		# body (sunk into the roof below), red posts and a door
		b.raw(cream, 0.85)
		b.bbox(Vector3(0, (y0 - 2.0 + y0 + 3.0) * 0.5, 0), Vector3(bh * 2.0, 5.0, bh * 2.0), 0.05)
		b.raw(red, 0.6)
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				b.bbox(Vector3(sx * bh, y0 + 1.5, sz * bh), Vector3(0.55, 3.0, 0.55), 0.05)
			b.bbox(Vector3(sx * bh * 0.5, y0 + 1.5, -bh), Vector3(0.4, 3.0, 0.45), 0.04)
			b.bbox(Vector3(sx * bh * 0.5, y0 + 1.5, bh), Vector3(0.4, 3.0, 0.45), 0.04)
		b.bbox(Vector3(0, y0 + 2.7, 0), Vector3(bh * 2.0 + 0.5, 0.45, bh * 2.0 + 0.5), 0.05)
		_dark(b)
		b.box(Vector3(0, y0 + 1.3, -bh - 0.05), Vector3(bh * 0.55, 2.2, 0.25))
		# the dark roof: eight points a ring, corners flicked up
		b.raw(roof, 0.5, 0.2)
		var rings := []
		for sc: Array in [[1.0, 3.0], [0.8, 3.5], [0.55, 4.6], [0.5, 5.2]]:
			var s: float = sc[0]
			var yy := y0 + float(sc[1])
			var lift := 0.0 if s < 0.99 else 0.9
			var ring := PackedVector3Array()
			var ext := 0.7 if s > 0.99 else 0.0
			for k in 4:
				var ax := 1.0 if (k == 0 or k == 1) else -1.0
				var az := -1.0 if (k == 0 or k == 3) else 1.0
				# corner then the middle of the next side
				ring.append(Vector3(ax * (e * s + ext), yy + lift, az * (e * s + ext)))
				var mx := 0.0
				var mz := 0.0
				if k == 0:
					mx = 1.0
				elif k == 1:
					mz = 1.0
				elif k == 2:
					mx = -1.0
				else:
					mz = -1.0
				ring.append(Vector3(mx * e * s, yy, mz * e * s))
			rings.append(ring)
		b.loft(rings)
	# the spire
	var top := 1.6 + 5 * 5.7 - 0.5
	b.raw(GOLD, 0.35, 0.8)
	b.cyl(Vector3(0, top - 1.0, 0), Vector3(0, top + 5.0, 0), 0.3, 8, true, 0.1)
	for i in 7:
		b.cyl(Vector3(0, top + 0.2 + i * 0.65, 0), Vector3(0, top + 0.45 + i * 0.65, 0), 1.0 - i * 0.1, 10)
	b.sphere(Vector3(0, top + 4.8, 0), 0.5, 8, 4)
	return b.commit("pagoda")


static func _pagoda_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	_heap(b, 71, 7.5, 7.5, [Color(0.14, 0.16, 0.2), Color(0.9, 0.85, 0.7), Color(0.72, 0.12, 0.08)], 22, 1.2, 3.0, 3.5)
	_beams(b, 72, 7.0, 7.0, Color(0.72, 0.12, 0.08), 6, 7.0, 0.3)
	return b.commit("pagoda_rubble")


# ---------------------------------------------------------------- Tokyo: the red gate
static func _torii_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.2
	var red := Color(0.85, 0.22, 0.06)
	b.raw(Color(0.3, 0.3, 0.3), 0.9)
	for sx: float in [-1.0, 1.0]:
		b.cyl(Vector3(sx * 5, 0, 0), Vector3(sx * 5, 1.2, 0), 1.05, 12, true, 0.95)
	b.raw(red, 0.55)
	for sx: float in [-1.0, 1.0]:
		b.cyl(Vector3(sx * 5, 1.2, 0), Vector3(sx * 5, 11.4, 0), 0.7, 12, true, 0.55)
	# lower crossbeam and the little post between the beams
	b.bbox(Vector3(0, 8.4, 0), Vector3(13.4, 0.8, 0.8), 0.08)
	b.bbox(Vector3(0, 10.0, 0), Vector3(0.7, 1.6, 0.7), 0.05)
	# the top beam: black cap and a curved, upturned red roof beam
	b.raw(Color(0.08, 0.07, 0.07), 0.5)
	b.bbox(Vector3(0, 11.45, 0), Vector3(15.0, 0.55, 1.4), 0.05)
	b.raw(red, 0.55)
	var xs := [-8.0, -6.0, -3.0, 0.0, 3.0, 6.0, 8.0]
	var lifts := [1.0, 0.35, 0.06, 0.0, 0.06, 0.35, 1.0]
	var rings := []
	for i in xs.size():
		var x: float = xs[i]
		var l: float = lifts[i]
		rings.append(PackedVector3Array([Vector3(x, 11.7 + l, -1.3), Vector3(x, 11.7 + l, 1.3), Vector3(x, 12.9 + l, 1.0), Vector3(x, 12.9 + l, -1.0)]))
	b.loft(rings)
	b.raw(Color(0.08, 0.07, 0.07), 0.5)
	b.bbox(Vector3(0, 13.1, 0), Vector3(12.0, 0.4, 2.0), 0.05)
	return b.commit("torii")


static func _torii_rubble() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	var red := Color(0.85, 0.22, 0.06)
	b.raw(red, 0.6)
	b.push_at(Vector3(-3, 0.7, 0.4), Basis(Vector3.UP, 0.15))
	b.cyl(Vector3.ZERO, Vector3(5.5, 0.4, 0.8), 0.65, 10)
	b.pop()
	b.push_at(Vector3(2, 0.7, -0.5), Basis(Vector3.UP, -0.2))
	b.cyl(Vector3.ZERO, Vector3(5.0, 0.4, 1.0), 0.6, 10)
	b.pop()
	b.bbox(Vector3(0, 0.9, 0.2), Vector3(7.0, 1.2, 2.4), 0.1)
	b.bbox(Vector3(-5.5, 0.7, -0.6), Vector3(4.0, 0.9, 1.0), 0.1)
	b.raw(Color(0.08, 0.07, 0.07), 0.5)
	b.bbox(Vector3(4.5, 0.8, 0.3), Vector3(5.0, 0.6, 1.4), 0.05)
	b.raw(Color(0.3, 0.3, 0.3), 0.9)
	b.bbox(Vector3(-6.5, 0.6, 1.0), Vector3(1.8, 1.2, 1.8), 0.1)
	return b.commit("torii_rubble")
