extends RefCounted
## Landmarks, part B: Las Vegas (needle_tower, neon_sign, casino), New York (torch_statue, spire_tower),
## Cairo (goat_sphinx, obelisk) and two street props (red_bus, phone_box). All original, low-poly, made in code.
## build(id) -> Node3D (origin on the ground at the footprint centre, facing -Z) with children:
##   "Whole" (the intact model), "Body" (StaticBody3D, layer 1), "Rubble" (hidden heap).
## Metas on the root: foot (Vector2), height, title, topple, hp.

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB
const MS := preload("res://scripts/battle/models_soldier.gd")
const GoatProps := preload("res://scripts/battle/goat_props.gd")

const CONCRETE := Color(0.72, 0.72, 0.70)
const CONCRETE_DARK := Color(0.45, 0.45, 0.44)
const GOLD := Color(0.88, 0.68, 0.22)
const STEEL := Color(0.62, 0.66, 0.72)
const SAND := Color(0.78, 0.65, 0.42)
const SAND_DARK := Color(0.6, 0.48, 0.3)
const COPPER := Color(0.36, 0.64, 0.54)
const COPPER_DARK := Color(0.25, 0.46, 0.4)
const PINK := Color(1.0, 0.2, 0.65)
const CYAN := Color(0.2, 0.95, 1.0)
const BULBS := [Color(1.0, 0.85, 0.2), Color(1.0, 0.25, 0.3), Color(0.3, 1.0, 0.5), Color(0.3, 0.7, 1.0)]

static var _cache := {}

## id -> [title, foot, height, topple, hp]
const INFO := {
	"needle_tower": ["THE NEEDLE TOWER", Vector2(24, 24), 120.0, true, 4000.0],
	"neon_sign": ["THE GOAT VEGAS SIGN", Vector2(16, 4), 16.5, false, 2500.0],
	"casino": ["THE NEON CASINO", Vector2(44, 30), 75.0, false, 6000.0],
	"torch_statue": ["THE TORCH STATUE", Vector2(30, 30), 72.0, true, 6000.0],
	"spire_tower": ["THE SPIRE TOWER", Vector2(32, 32), 170.0, true, 6000.0],
	"goat_sphinx": ["THE GOAT SPHINX", Vector2(20, 52), 22.0, false, 4000.0],
	"obelisk": ["THE OBELISK", Vector2(6, 6), 32.0, true, 2500.0],
	"red_bus": ["BUS", Vector2(3, 11), 4.4, false, 300.0],
	"phone_box": ["PHONE BOX", Vector2(1.2, 1.2), 2.5, false, 80.0],
}


static func ids() -> Array:
	return INFO.keys()


static func _lmb_mesh_node(parent: Node, n: String, mesh: Mesh, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := K.mesh_node(parent, n, mesh, pos)
	var kinds: PackedStringArray = mesh.get_meta("kinds", PackedStringArray())
	for i in kinds.size():
		mi.set_surface_override_material(i, K.for_kind(kinds[i], "grey", -1, "ground"))
	return mi


static func build(id: String) -> Node3D:
	if not INFO.has(id):
		return null
	if not _cache.has(id):
		var m: Array
		match id:
			"needle_tower": m = [_needle_mesh(), _rubble_mesh(id, 11.0, 11.0, 5.0, CONCRETE, CONCRETE_DARK, 11)]
			"neon_sign": m = [_sign_mesh(), _rubble_mesh(id, 8.0, 2.0, 2.0, Color(0.2, 0.15, 0.35), STEEL, 12)]
			"casino": m = [_casino_mesh(), _rubble_mesh(id, 20.0, 13.0, 6.0, Color(0.55, 0.4, 0.5), PINK * 0.6, 13)]
			"torch_statue": m = [_torch_mesh(), _rubble_mesh(id, 13.0, 13.0, 6.0, COPPER, Color(0.45, 0.42, 0.4), 14)]
			"spire_tower": m = [_spire_mesh(), _rubble_mesh(id, 14.0, 14.0, 7.0, Color(0.55, 0.52, 0.48), STEEL, 15)]
			"goat_sphinx": m = [_sphinx_mesh(), _rubble_mesh(id, 9.0, 24.0, 5.0, SAND, SAND_DARK, 16)]
			"obelisk": m = [_obelisk_mesh(), _rubble_mesh(id, 2.6, 2.6, 2.0, Color(0.55, 0.5, 0.42), GOLD, 17)]
			"red_bus": m = [_bus_mesh(), _bus_wreck_mesh()]
			_: m = [_phone_mesh(), _rubble_mesh(id, 0.5, 0.5, 0.8, Color(0.6, 0.1, 0.08), Color(0.1, 0.1, 0.12), 19)]
		_cache[id] = m
	var meshes: Array = _cache[id]
	var info: Array = INFO[id]
	var root := Node3D.new()
	root.name = "Landmark_" + id
	root.set_meta("foot", info[1])
	root.set_meta("height", info[2])
	root.set_meta("title", info[0])
	root.set_meta("topple", info[3])
	root.set_meta("hp", info[4])
	var whole := K.node(root, "Whole")
	_lmb_mesh_node(whole, "M", meshes[0])
	_extras(id, whole)
	var rub := K.node(root, "Rubble")
	_lmb_mesh_node(rub, "M", meshes[1])
	rub.visible = false
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	for s: Array in _shapes(id):
		var cs := CollisionShape3D.new()
		if s.size() == 3:   # cylinder: [centre, radius, height]
			var cy := CylinderShape3D.new()
			cy.radius = s[1]
			cy.height = s[2]
			cs.shape = cy
		else:
			var bs := BoxShape3D.new()
			bs.size = s[1]
			cs.shape = bs
		cs.position = s[0]
		body.add_child(cs)
	return root


## Collision: [centre, size] = box, [centre, radius, height] = cylinder.
static func _shapes(id: String) -> Array:
	match id:
		"needle_tower":
			return [[Vector3(0, 52, 0), 4.2, 104.0], [Vector3(0, 97, 0), 10.5, 14.0], [Vector3(0, 113, 0), 4.0, 14.0]]
		"neon_sign":
			return [[Vector3(-5, 4, 0), Vector3(1.0, 8.0, 1.0)], [Vector3(5, 4, 0), Vector3(1.0, 8.0, 1.0)],
				[Vector3(0, 10, 0), Vector3(15.5, 8.5, 1.0)], [Vector3(0, 14.8, 0), Vector3(5.0, 3.0, 1.0)]]
		"casino":
			return [[Vector3(0, 5, 0), Vector3(43, 10, 29)], [Vector3(0, 40, 0), Vector3(30, 60, 20)]]
		"torch_statue":
			return [[Vector3(0, 11, 0), Vector3(23, 22, 23)], [Vector3(0, 40, 0), 6.0, 36.0], [Vector3(5, 66, 0), 2.0, 12.0]]
		"spire_tower":
			return [[Vector3(0, 20, 0), Vector3(32, 40, 32)], [Vector3(0, 60, 0), Vector3(26, 40, 26)],
				[Vector3(0, 98, 0), Vector3(20, 36, 20)], [Vector3(0, 128, 0), Vector3(14, 26, 14)],
				[Vector3(0, 152, 0), Vector3(9, 22, 9)], [Vector3(0, 166, 0), 1.2, 8.0]]
		"goat_sphinx":
			return [[Vector3(0, 5, 14), Vector3(11, 10, 24)], [Vector3(0, 6, -5), Vector3(10, 12, 14)],
				[Vector3(-3.6, 1.6, -17), Vector3(3.2, 3.2, 18)], [Vector3(3.6, 1.6, -17), Vector3(3.2, 3.2, 18)],
				[Vector3(0, 15, -10), Vector3(6, 10, 8)]]
		"obelisk":
			return [[Vector3(0, 1, 0), Vector3(5.8, 2.0, 5.8)], [Vector3(0, 17, 0), Vector3(3.2, 30, 3.2)]]
		"red_bus":
			return [[Vector3(0, 2.2, 0), Vector3(2.5, 4.4, 11.0)]]
		_:
			return [[Vector3(0, 1.25, 0), Vector3(1.0, 2.5, 1.0)]]


## Things that are not part of the shared mesh: the sign's words, a goat flag.
static func _extras(id: String, whole: Node3D) -> void:
	match id:
		"needle_tower":
			var f := GoatProps.goat_flag()
			f.position = Vector3(7.5, 106.0, 0)
			f.scale = Vector3.ONE * 0.6
			whole.add_child(f)
		"neon_sign":
			for side in 2:
				var rot := PI if side == 0 else 0.0     # the front faces -Z
				var z := -0.45 if side == 0 else 0.45
				_label(whole, "WELCOME TO", Vector3(0, 11.3, z), rot, 80, Color(1.0, 0.95, 0.5))
				_label(whole, "GOAT VEGAS", Vector3(0, 8.7, z), rot, 96, Color(1.0, 0.35, 0.75))
		"spire_tower":
			var f2 := GoatProps.goat_flag()
			f2.position = Vector3(5.0, 115.0, 5.0)
			f2.scale = Vector3.ONE * 0.7
			whole.add_child(f2)
		"torch_statue":
			var f3 := GoatProps.goat_flag()
			f3.position = Vector3(-9.0, 22.0, -9.0)
			f3.scale = Vector3.ONE * 0.8
			whole.add_child(f3)
		"goat_sphinx":
			var f4 := GoatProps.goat_flag()
			f4.position = Vector3(7.0, 0.0, -24.0)
			f4.scale = Vector3.ONE * 0.7
			whole.add_child(f4)


static func _label(parent: Node3D, text: String, pos: Vector3, rot: float, size: int, c: Color) -> void:
	var l := Label3D.new()
	l.name = "Words"
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	l.double_sided = true
	l.pixel_size = 0.02
	l.font_size = size
	l.outline_size = 14
	l.modulate = c
	l.outline_modulate = Color(0.12, 0.04, 0.2)
	l.shaded = false
	l.position = pos
	l.rotation = Vector3(0, rot, 0)
	parent.add_child(l)


static func _ell(rx: float, rz: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := TAU * i / n
		out.append(Vector2(cos(a) * rx, sin(a) * rz))
	return out


static func _new_mb() -> MB:
	var b := MB.new()
	b.dirt = 0.0
	return b


# ---------------------------------------------------------------- Las Vegas
static func _needle_mesh() -> ArrayMesh:
	var b := _new_mb()
	b.raw(CONCRETE, 0.75)
	# a flared base, then a slim tapering shaft
	b.lathe_on(Vector3.ZERO, Vector3.UP, PackedVector2Array([Vector2(0, 0), Vector2(8.5, 0), Vector2(6.0, 6.0),
		Vector2(4.2, 24.0), Vector2(3.4, 70.0), Vector2(3.0, 91.0), Vector2(0, 91.0)]), 12, true, 50.0)
	# three fins up the shaft
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		b.push_at(Vector3(cos(a) * 3.3, 0, sin(a) * 3.3), Basis(Vector3.UP, -a))
		b.raw(CONCRETE_DARK, 0.8)
		b.box(Vector3(0, 40, 0), Vector3(1.2, 80, 0.5))
		b.pop()
	# the pod: a wide round disc with levels
	b.raw(Color(0.8, 0.8, 0.78), 0.4, 0.3)
	b.lathe_on(Vector3.ZERO, Vector3.UP, PackedVector2Array([Vector2(0, 90.0), Vector2(5.0, 90.0), Vector2(9.0, 93.0),
		Vector2(11.0, 96.0), Vector2(11.2, 99.0), Vector2(10.0, 101.0), Vector2(10.5, 103.0), Vector2(8.0, 105.0),
		Vector2(0, 105.0)]), 20, true, 60.0)
	# glass band
	b.raw(Color(0.1, 0.25, 0.4), 0.15, 0.6, 0.25)
	b.cyl(Vector3(0, 96.5, 0), Vector3(0, 100.0, 0), 11.3, 20)
	# glowing ring lights
	b.lamp(Color(1.0, 0.55, 0.15), 2.5)
	b.cyl(Vector3(0, 95.0, 0), Vector3(0, 95.5, 0), 11.2, 20)
	b.lamp(CYAN, 2.5)
	b.cyl(Vector3(0, 101.5, 0), Vector3(0, 102.0, 0), 10.8, 20)
	b.lamp(PINK, 2.5)
	b.cyl(Vector3(0, 90.6, 0), Vector3(0, 91.1, 0), 7.0, 16)
	# the upper cap and the needle
	b.raw(CONCRETE, 0.6)
	b.cyl(Vector3(0, 105.0, 0), Vector3(0, 109.0, 0), 4.6, 12, true, 3.2)
	b.raw(Color(0.1, 0.25, 0.4), 0.15, 0.6, 0.3)
	b.cyl(Vector3(0, 106.0, 0), Vector3(0, 107.6, 0), 4.2, 12)
	b.raw(STEEL, 0.4, 0.8)
	b.cyl(Vector3(0, 109.0, 0), Vector3(0, 120.0, 0), 1.0, 8, true, 0.08)
	b.lamp(Color(1.0, 0.2, 0.2), 3.0)
	b.sphere(Vector3(0, 117.0, 0), 0.5, 6, 3)
	return b.commit("needle_tower")


static func _sign_mesh() -> ArrayMesh:
	var b := _new_mb()
	# two posts
	b.steel(0.5)
	for x in [-5.0, 5.0]:
		b.cyl(Vector3(x, 0, 0), Vector3(x, 8.5, 0), 0.45, 8, true, 0.35)
		b.box(Vector3(x, 0.4, 0), Vector3(1.4, 0.8, 1.4))
	# the board (a wide rounded hexagon) and its dark face
	var board := PackedVector3Array([Vector3(-7.4, 7.0, 0), Vector3(-6.2, 5.2, 0), Vector3(6.2, 5.2, 0), Vector3(7.4, 7.0, 0),
		Vector3(7.4, 11.0, 0), Vector3(6.2, 12.8, 0), Vector3(-6.2, 12.8, 0), Vector3(-7.4, 11.0, 0)])
	b.raw(Color(0.16, 0.08, 0.3), 0.5)
	b.plate(board, 0.7)
	# glowing border: strips along every edge
	b.lamp(Color(1.0, 0.3, 0.7), 2.5)
	for i in board.size():
		var p0: Vector3 = board[i]
		var p1: Vector3 = board[(i + 1) % board.size()]
		var mid := (p0 + p1) * 0.5
		var d := p1 - p0
		var q := Quaternion(Vector3.RIGHT, d.normalized()) if absf(d.normalized().dot(Vector3.RIGHT)) < 0.999 else Quaternion.IDENTITY
		b.push_at(mid, Basis(q))
		b.box(Vector3.ZERO, Vector3(d.length(), 0.35, 1.0))
		b.pop()
		# bulbs along it, front and back
		var cnt := maxi(2, int(d.length() / 1.1))
		for j in cnt:
			var p := p0.lerp(p1, (j + 0.5) / cnt)
			b.lamp(BULBS[(i + j) % 4], 3.0)
			b.sphere(p + Vector3(0, 0, -0.55), 0.26, 6, 3)
			b.sphere(p + Vector3(0, 0, 0.55), 0.26, 6, 3)
	# the diamond on top and a little glowing goat head in it
	b.lamp(Color(1.0, 0.8, 0.2), 2.2)
	b.plate(PackedVector3Array([Vector3(0, 12.6, 0), Vector3(2.8, 14.6, 0), Vector3(0, 16.4, 0), Vector3(-2.8, 14.6, 0)]), 0.8)
	b.raw(Color(0.16, 0.08, 0.3), 0.5)
	b.plate(PackedVector3Array([Vector3(0, 13.4, 0), Vector3(1.9, 14.6, 0), Vector3(0, 15.7, 0), Vector3(-1.9, 14.6, 0)]), 1.0)
	b.lamp(Color(1.0, 0.95, 0.7), 3.0)
	b.sphere(Vector3(0, 14.5, -0.55), 0.7, 8, 4, Vector3(0.9, 1.2, 0.6))
	b.sphere(Vector3(0, 13.9, -0.7), 0.35, 6, 3)
	b.raw(GOLD, 0.35, 0.8)
	for s in [-1.0, 1.0]:
		MS.horn(b, Vector3(s * 0.5, 14.9, -0.5), s, 1.6, 0.14, 1.0)
	# posts' lamps
	b.lamp(Color(1.0, 0.9, 0.5), 3.0)
	b.sphere(Vector3(-5, 8.9, 0), 0.4, 6, 3)
	b.sphere(Vector3(5, 8.9, 0), 0.4, 6, 3)
	return b.commit("neon_sign")


static func _casino_mesh() -> ArrayMesh:
	var b := _new_mb()
	var stripe_cols := [PINK, CYAN, GOLD]
	# podium
	b.raw(Color(0.42, 0.3, 0.45), 0.5, 0.2)
	b.stack_y(_ell(21.5, 14.5, 28), [[0.0, 0.0], [9.6, 0.0], [10.0, 0.8]])
	b.lamp(PINK, 2.5)
	b.push_at(Vector3.ZERO, Basis.from_scale(Vector3(1, 1, 13.5 / 20.0)))
	b.cyl(Vector3(0, 9.8, 0), Vector3(0, 10.3, 0), 20.0, 28)
	b.pop()
	# a marquee glow on the front of the podium
	b.lamp(GOLD, 2.5)
	b.box(Vector3(0, 6.0, -14.6), Vector3(18.0, 2.0, 0.5))
	b.lamp(CYAN, 2.5)
	b.box(Vector3(0, 3.0, -14.7), Vector3(8.0, 1.0, 0.4))
	# three stepped tiers of a curved tower
	var rx := 16.0
	var rz := 11.0
	var tiers := [[10.0, 40.0, 0.0], [40.0, 58.0, 2.0], [58.0, 70.0, 4.0]]
	for t in tiers:
		b.raw(Color(0.28, 0.2, 0.42), 0.4, 0.4)
		b.stack_y(_ell(rx, rz, 24), [[t[0], t[2]], [t[1], t[2]]])
		var d: float = t[2]
		# dark window bands
		b.raw(Color(0.08, 0.1, 0.25), 0.2, 0.6, 0.3)
		var y: float = t[0] + 2.5
		while y < t[1] - 2.0:
			b.stack_y(_ell(rx, rz, 24), [[y, d - 0.12], [y + 1.4, d - 0.12]], false, false)
			y += 4.0
		# neon stripes up the edge
		for i in 12:
			var a := TAU * i / 12.0
			var px := cos(a) * (rx - d + 0.15)
			var pz := sin(a) * (rz - d + 0.15)
			b.lamp(stripe_cols[i % 3], 2.8)
			b.box(Vector3(px, (t[0] + t[1]) * 0.5, pz), Vector3(0.7, t[1] - t[0], 0.7))
		b.lamp(stripe_cols[0] if t[0] == 40.0 else stripe_cols[1], 2.8)
		b.push_at(Vector3(0, t[1], 0), Basis.from_scale(Vector3(1, 1, (rz - d) / (rx - d))))
		b.cyl(Vector3.ZERO, Vector3(0, 0.6, 0), rx - d + 0.5, 24)
		b.pop()
	# glowing crown
	b.lamp(GOLD, 3.0)
	for i in 9:
		var a2 := TAU * i / 9.0
		b.cyl(Vector3(cos(a2) * 10.5, 70.0, sin(a2) * 5.5), Vector3(cos(a2) * 10.5, 74.0 + (i % 2) * 1.5, sin(a2) * 5.5), 0.9, 6, true, 0.1)
	b.lamp(PINK, 3.0)
	b.push_at(Vector3(0, 71.5, 0), Basis.from_scale(Vector3(1, 1, 0.55)))
	b.cyl(Vector3.ZERO, Vector3(0, 0.8, 0), 11.5, 24)
	b.pop()
	return b.commit("casino")


# ---------------------------------------------------------------- New York
static func _torch_mesh() -> ArrayMesh:
	var b := _new_mb()
	# the stone pedestal: square, stepped
	b.raw(Color(0.62, 0.58, 0.52), 0.85)
	b.bbox(Vector3(0, 1.5, 0), Vector3(27.0, 3.0, 27.0), 0.2)
	b.bbox(Vector3(0, 8.0, 0), Vector3(23.0, 10.0, 23.0), 0.2)
	b.raw(Color(0.55, 0.51, 0.46), 0.85)
	b.bbox(Vector3(0, 16.0, 0), Vector3(20.0, 6.0, 20.0), 0.2)
	b.bbox(Vector3(0, 20.5, 0), Vector3(23.0, 2.0, 23.0), 0.25)
	b.raw(Color(0.5, 0.47, 0.42), 0.9)
	for x in [-8.0, -4.0, 0.0, 4.0, 8.0]:
		b.box(Vector3(x, 9.0, -11.7), Vector3(1.2, 9.0, 0.4))
	b.raw(COPPER_DARK, 0.5, 0.3)
	b.bbox(Vector3(0, 21.8, 0), Vector3(13.0, 1.0, 13.0), 0.1)
	# the robed figure
	b.raw(COPPER, 0.5, 0.3)
	b.lathe_on(Vector3(0, 22.0, 0), Vector3.UP, PackedVector2Array([Vector2(0, 0), Vector2(6.2, 0), Vector2(5.8, 4.0),
		Vector2(5.2, 12.0), Vector2(4.2, 22.0), Vector2(3.6, 28.0), Vector2(3.0, 33.0), Vector2(2.5, 36.0), Vector2(0, 36.0)]), 12, false, 30.0, [], 0.0, true)
	b.raw(COPPER_DARK, 0.55, 0.3)
	for i in 5:   # folds
		var a := 0.3 + i * 0.55
		b.cyl(Vector3(cos(a) * 5.4, 23.0, sin(a) * 5.4 - 1.0), Vector3(cos(a) * 3.6, 44.0, sin(a) * 3.6 - 0.6), 0.45, 6, true, 0.2)
	b.raw(COPPER, 0.5, 0.3)
	# shoulders and neck
	b.sphere(Vector3(0, 56.0, 0), 3.4, 10, 5, Vector3(1.0, 0.55, 0.7))
	b.cyl(Vector3(0, 56.0, 0), Vector3(0, 59.0, 0), 1.2, 8)
	# head
	b.sphere(Vector3(0, 61.0, -0.2), 2.2, 10, 6, Vector3(0.9, 1.15, 1.0))
	# spiked crown
	b.raw(COPPER_DARK, 0.5, 0.4)
	for i in 7:
		var a3 := PI * (0.1 + 0.8 * i / 6.0)
		var dx := -cos(a3)
		var dz := -sin(a3) * 0.7
		b.cyl(Vector3(dx * 1.8, 62.5, dz * 1.8), Vector3(dx * 4.8, 65.0, dz * 4.8), 0.32, 5, true, 0.05)
	# the goats' golden horns, stuck on the head
	b.raw(GOLD, 0.3, 0.85)
	for s in [-1.0, 1.0]:
		MS.horn(b, Vector3(s * 1.7, 62.6, -0.4), s, 11.0, 0.8, 1.0)
	# raised right arm with the torch
	b.raw(COPPER, 0.5, 0.3)
	b.cyl(Vector3(3.2, 55.5, 0), Vector3(5.4, 64.0, 0.4), 1.15, 8, true, 0.9)
	b.sphere(Vector3(5.4, 64.5, 0.4), 1.0, 8, 4)
	b.raw(COPPER_DARK, 0.5, 0.4)
	b.cyl(Vector3(5.4, 64.0, 0.4), Vector3(5.5, 67.5, 0.4), 0.45, 8, true, 0.6)
	b.cyl(Vector3(5.5, 67.2, 0.4), Vector3(5.5, 68.2, 0.4), 1.5, 10, true, 1.7)
	b.lamp(Color(1.0, 0.7, 0.15), 3.5)
	b.sphere(Vector3(5.5, 69.4, 0.4), 1.2, 8, 5, Vector3(1.0, 1.7, 1.0))
	b.lamp(Color(1.0, 0.95, 0.5), 4.0)
	b.sphere(Vector3(5.5, 69.1, 0.4), 0.6, 6, 4, Vector3(1.0, 1.5, 1.0))
	# left arm holding the tablet
	b.raw(COPPER, 0.5, 0.3)
	b.cyl(Vector3(-3.3, 54.5, 0), Vector3(-4.3, 49.0, -3.0), 1.1, 8, true, 0.9)
	b.raw(COPPER_DARK, 0.55, 0.3)
	b.push_at(Vector3(-4.4, 49.6, -3.6), Basis(Vector3.RIGHT, -0.3))
	b.bbox(Vector3.ZERO, Vector3(4.0, 5.2, 0.8), 0.1)
	b.pop()
	return b.commit("torch_statue")


static func _spire_mesh() -> ArrayMesh:
	var b := _new_mb()
	var STONE_C := Color(0.66, 0.62, 0.55)
	var tiers := [[0.0, 40.0, 30.0], [40.0, 80.0, 24.0], [80.0, 115.0, 18.0], [115.0, 140.0, 12.0]]
	for t in tiers:
		var w: float = t[2]
		var y0: float = t[0]
		var y1: float = t[1]
		b.raw(STONE_C, 0.7)
		b.box(Vector3(0, (y0 + y1) * 0.5, 0), Vector3(w, y1 - y0, w))
		var h := w * 0.5
		# vertical piers (light) and warm window bands
		var n := int(w / 4.0)
		for face in 4:
			var rot := Basis(Vector3.UP, face * PI * 0.5)
			b.push_at(Vector3.ZERO, rot)
			b.raw(Color(0.85, 0.82, 0.74), 0.6)
			for i in n + 1:
				var x := -h + 0.6 + (w - 1.2) * i / n
				b.box(Vector3(x, (y0 + y1) * 0.5, -h - 0.25), Vector3(0.9, y1 - y0, 0.6))
			b.raw(Color(1.0, 0.8, 0.45), 0.3, 0.0, 1.6)
			var yy := y0 + 4.0
			while yy < y1 - 3.0:
				for i in n:
					var xa := -h + 0.6 + (w - 1.2) * i / n + 0.8
					b.box(Vector3(xa + (w - 1.2) / n * 0.5 - 0.4, yy, -h - 0.12), Vector3((w - 1.2) / n - 1.2, 1.6, 0.25))
				yy += 5.0
			b.pop()
		# a gold ledge at the setback
		b.raw(GOLD, 0.4, 0.7, 0.4)
		b.box(Vector3(0, y1 + 0.3, 0), Vector3(w + 0.8, 0.6, w + 0.8))
	# stepped crown, shiny steel
	b.raw(STEEL, 0.25, 0.9)
	b.bbox(Vector3(0, 145.0, 0), Vector3(10.0, 10.0, 10.0), 0.4)
	b.bbox(Vector3(0, 153.0, 0), Vector3(7.0, 6.0, 7.0), 0.4)
	b.bbox(Vector3(0, 158.0, 0), Vector3(4.2, 4.0, 4.2), 0.3)
	# sunburst arches of light on each crown face
	b.lamp(Color(1.0, 0.85, 0.4), 2.8)
	for face in 4:
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, face * PI * 0.5))
		for k in 5:
			var x2 := -3.6 + k * 1.8
			b.box(Vector3(x2, 145.0, -5.15), Vector3(0.5, 8.0, 0.3))
		for k in 3:
			b.box(Vector3((k - 1) * 1.6, 153.0, -3.65), Vector3(0.4, 4.4, 0.3))
		b.pop()
	b.raw(STEEL, 0.25, 0.9)
	b.cyl(Vector3(0, 160.0, 0), Vector3(0, 170.0, 0), 0.9, 8, true, 0.05)
	b.lamp(Color(1.0, 0.3, 0.2), 3.5)
	b.sphere(Vector3(0, 168.0, 0), 0.45, 6, 3)
	return b.commit("spire_tower")


# ---------------------------------------------------------------- Cairo
static func _sphinx_mesh() -> ArrayMesh:
	var b := _new_mb()
	b.raw(SAND, 0.92)
	# base slab
	b.bbox(Vector3(0, 0.6, 0), Vector3(19.0, 1.2, 52.0), 0.4)
	# the lion's body, haunches, chest
	b.bbox(Vector3(0, 5.5, 15.0), Vector3(11.0, 9.0, 22.0), 2.5)
	b.bbox(Vector3(0, 7.0, 20.0), Vector3(10.5, 10.0, 12.0), 3.0)
	b.bbox(Vector3(0, 6.5, -4.0), Vector3(9.5, 11.0, 14.0), 2.5)
	# front paws forward
	b.raw(SAND_DARK, 0.92)
	for s in [-1.0, 1.0]:
		b.bbox(Vector3(s * 3.6, 2.4, -17.0), Vector3(3.2, 2.8, 18.0), 0.7)
		for k in 3:   # claws
			b.box(Vector3(s * 3.6 + (k - 1) * 0.9, 1.5, -26.0), Vector3(0.5, 0.6, 0.8))
	# rear leg bumps
	for s in [-1.0, 1.0]:
		b.sphere(Vector3(s * 5.0, 3.5, 22.0), 3.3, 8, 4, Vector3(0.7, 1.0, 1.4))
	b.raw(SAND, 0.92)
	# neck and the goat head
	b.bbox(Vector3(0, 12.5, -7.5), Vector3(5.0, 8.0, 5.5), 0.8)
	b.sphere(Vector3(0, 16.5, -9.5), 2.7, 10, 6, Vector3(1.0, 1.2, 1.35))
	b.sphere(Vector3(0, 14.7, -13.5), 1.6, 9, 5, Vector3(0.9, 1.0, 2.1))
	b.raw(SAND_DARK, 0.9)
	b.sphere(Vector3(0, 14.4, -16.0), 0.9, 6, 4, Vector3(1.0, 0.8, 0.7))   # muzzle tip
	# the head-cloth flaps either side of the face
	b.raw(Color(0.55, 0.42, 0.28), 0.9)
	for s in [-1.0, 1.0]:
		b.bbox(Vector3(s * 3.3, 14.0, -8.5), Vector3(1.3, 6.5, 3.5), 0.3)
		b.sphere(Vector3(s * 3.5, 17.4, -9.8), 1.1, 6, 4, Vector3(0.5, 1.6, 0.9))   # goat ears
	# beard
	b.raw(SAND_DARK, 0.9)
	b.cyl(Vector3(0, 13.4, -13.6), Vector3(0, 8.8, -13.0), 0.9, 6, true, 0.12)
	# glowing green eyes
	b.lamp(Color(0.45, 1.0, 0.25), 2.5)
	for s in [-1.0, 1.0]:
		b.sphere(Vector3(s * 1.45, 16.4, -12.0), 0.4, 6, 3)
	# the goats' big curved horns
	b.raw(Color(0.9, 0.85, 0.7), 0.5)
	for s in [-1.0, 1.0]:
		MS.horn(b, Vector3(s * 1.9, 18.2, -9.6), s, 7.0, 0.9, 1.0)
	return b.commit("goat_sphinx")


static func _obelisk_mesh() -> ArrayMesh:
	var b := _new_mb()
	b.raw(Color(0.58, 0.52, 0.42), 0.88)
	b.bbox(Vector3(0, 0.5, 0), Vector3(5.8, 1.0, 5.8), 0.1)
	b.bbox(Vector3(0, 1.4, 0), Vector3(4.6, 0.8, 4.6), 0.1)
	b.raw(Color(0.74, 0.68, 0.56), 0.85)
	b.stack_y(MB.rect2(0, 0, 3.6, 3.6), [[1.8, 0.0], [29.0, 0.8]])
	# a bit of carved-looking glow
	b.raw(Color(0.5, 0.44, 0.34), 0.9)
	for face in 4:
		b.push_at(Vector3.ZERO, Basis(Vector3.UP, face * PI * 0.5))
		for k in 4:
			var y := 6.0 + k * 5.5
			var w := lerpf(2.2, 1.2, y / 29.0)
			b.box(Vector3(0, y, -lerpf(1.8, 1.0, y / 29.0) - 0.05), Vector3(w, 0.5, 0.2))
		b.pop()
	b.raw(GOLD, 0.25, 0.9, 0.5)
	b.stack_y(MB.rect2(0, 0, 2.0, 2.0), [[29.0, 0.0], [32.0, 0.95]])
	# the goats' joke: tiny golden horns on the tip
	b.raw(GOLD, 0.3, 0.85)
	for s in [-1.0, 1.0]:
		MS.horn(b, Vector3(s * 0.5, 29.6, 0), s, 3.0, 0.22, 1.0)
	return b.commit("obelisk")


# ---------------------------------------------------------------- street props
static func _bus_mesh() -> ArrayMesh:
	var b := _new_mb()
	var red := Color(0.75, 0.07, 0.06)
	b.raw(red, 0.35, 0.2)
	b.bbox(Vector3(0, 1.4, 0), Vector3(2.5, 1.9, 11.0), 0.15)       # lower deck 0.45..2.35
	b.bbox(Vector3(0, 3.35, 0.2), Vector3(2.46, 1.95, 10.4), 0.15)  # upper deck 2.38..4.33
	b.bbox(Vector3(0, 4.33, 0.2), Vector3(2.3, 0.14, 10.2), 0.04)   # roof
	b.raw(Color(0.95, 0.95, 0.92), 0.5)
	b.box(Vector3(0, 2.36, 0), Vector3(2.54, 0.2, 11.02))           # white stripe
	# windows (both sides, both decks) and the windscreens
	b.raw(Color(0.12, 0.2, 0.3), 0.15, 0.6, 0.12)
	for s in [-1.0, 1.0]:
		for k in 5:
			var z := -4.0 + k * 2.0
			b.box(Vector3(s * 1.26, 1.65, z), Vector3(0.06, 0.8, 1.5))
			b.box(Vector3(s * 1.24, 3.4, z + 0.2), Vector3(0.06, 0.9, 1.5))
	b.box(Vector3(0, 3.4, -4.96), Vector3(2.1, 1.0, 0.06))
	b.box(Vector3(0, 1.75, -5.52), Vector3(2.0, 0.9, 0.06))
	b.box(Vector3(0, 3.4, 5.28), Vector3(1.6, 0.9, 0.06))
	b.lamp(Color(1.0, 0.9, 0.5), 1.2)
	b.box(Vector3(0, 4.0, -5.0), Vector3(1.4, 0.3, 0.06))           # destination board
	for s in [-0.8, 0.8]:
		b.sphere(Vector3(s, 0.95, -5.52), 0.17, 6, 3)
	b.lamp(Color(1.0, 0.1, 0.1), 1.2)
	for s in [-0.9, 0.9]:
		b.sphere(Vector3(s, 0.95, 5.52), 0.14, 6, 3)
	# wheels
	b.rubber()
	for s in [-1.0, 1.0]:
		for z in [-3.4, 3.6]:
			b.cyl(Vector3(s * 1.0, 0.5, z), Vector3(s * 1.34, 0.5, z), 0.5, 10)
	b.steel(0.5)
	for s in [-1.0, 1.0]:
		for z in [-3.4, 3.6]:
			b.cyl(Vector3(s * 1.33, 0.5, z), Vector3(s * 1.36, 0.5, z), 0.22, 8)
	# a little golden horned grille on the front
	b.raw(GOLD, 0.3, 0.8)
	for s in [-1.0, 1.0]:
		MS.horn(b, Vector3(s * 0.6, 1.2, -5.55), s, 0.5, 0.05, 1.0)
	return b.commit("red_bus")


static func _bus_wreck_mesh() -> ArrayMesh:
	var b := _new_mb()
	b.raw(Color(0.1, 0.07, 0.06), 0.9)
	b.bbox(Vector3(0, 0.7, 0), Vector3(2.5, 1.2, 10.8), 0.2)
	b.raw(Color(0.2, 0.06, 0.05), 0.85)
	b.push_at(Vector3(0.3, 1.5, -1.5), Basis(Vector3.FORWARD, 0.2))
	b.bbox(Vector3.ZERO, Vector3(2.0, 0.5, 5.0), 0.1)
	b.pop()
	b.raw(Color(0.06, 0.05, 0.05), 0.9)
	b.push_at(Vector3(-0.4, 1.4, 3.0), Basis(Vector3.RIGHT, -0.25))
	b.bbox(Vector3.ZERO, Vector3(1.6, 0.4, 3.4), 0.1)
	b.pop()
	b.rubber()
	b.cyl(Vector3(-0.9, 0.5, -3.4), Vector3(-1.3, 0.5, -3.4), 0.5, 8)
	b.cyl(Vector3(1.0, 0.4, 3.6), Vector3(1.4, 0.4, 3.6), 0.5, 8)
	b.steel(0.2)
	b.cyl(Vector3(0.9, 0.9, -4.0), Vector3(-0.3, 2.0, -5.2), 0.1, 5)
	return b.commit("red_bus_wreck")


static func _phone_mesh() -> ArrayMesh:
	var b := _new_mb()
	var red := Color(0.8, 0.07, 0.06)
	b.raw(red, 0.35, 0.2)
	b.box(Vector3(0, 0.15, 0), Vector3(1.1, 0.3, 1.1))
	for x in [-0.46, 0.46]:
		for z in [-0.46, 0.46]:
			b.box(Vector3(x, 1.3, z), Vector3(0.1, 2.0, 0.1))
	b.box(Vector3(0, 2.3, 0), Vector3(1.0, 0.12, 1.0))
	b.box(Vector3(0, 1.3, 0.46), Vector3(0.9, 2.0, 0.08))     # solid back
	b.box(Vector3(-0.46, 1.3, 0), Vector3(0.08, 2.0, 0.9))
	b.box(Vector3(0.46, 1.3, 0), Vector3(0.08, 2.0, 0.9))
	# domed roof
	b.sphere(Vector3(0, 2.3, 0), 0.55, 8, 4, Vector3(1.0, 0.45, 1.0))
	# glass panes front, sides
	b.raw(Color(0.55, 0.75, 0.85), 0.1, 0.4, 0.15)
	for r in 3:
		var y := 0.75 + r * 0.55
		b.box(Vector3(0, y, -0.455), Vector3(0.76, 0.44, 0.04))
		b.box(Vector3(-0.49, y, 0), Vector3(0.04, 0.44, 0.76))
		b.box(Vector3(0.49, y, 0), Vector3(0.04, 0.44, 0.76))
	b.lamp(Color(1.0, 0.95, 0.7), 1.5)
	b.box(Vector3(0, 2.05, -0.48), Vector3(0.5, 0.14, 0.03))
	return b.commit("phone_box")


# ---------------------------------------------------------------- rubble
## A heap of broken blocks, slabs and twisted rods, inside half-extents (hx, hz), up to `high` metres tall.
static func _rubble_mesh(id: String, hx: float, hz: float, high: float, c1: Color, c2: Color, seed: int) -> ArrayMesh:
	var b := _new_mb()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var area := hx * hz
	var n := clampi(int(area * 0.35) + 14, 14, 70)
	var sz := clampf(sqrt(area) * 0.22, 0.5, 4.0)
	for i in n:
		var u := rng.randf_range(-1.0, 1.0)
		var v := rng.randf_range(-1.0, 1.0)
		var dist := clampf(sqrt(u * u + v * v), 0.0, 1.0)
		var h := high * (1.0 - dist) * rng.randf_range(0.3, 1.0)
		var s := sz * rng.randf_range(0.5, 1.4)
		b.raw(c1 if i % 3 else c2, 0.9, 0.1 if i % 3 == 0 else 0.0)
		var rot := Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU)
		b.push_at(Vector3(u * hx * 0.95, h * 0.55 + s * 0.2, v * hz * 0.95), rot)
		if i % 4 == 0:
			b.box(Vector3.ZERO, Vector3(s * 1.8, s * 0.35, s * 1.3))     # a slab
		else:
			b.box(Vector3.ZERO, Vector3(s, s * 0.7, s * 1.1))
		b.pop()
	# a low mound underneath
	b.raw(c2, 0.95)
	b.push_at(Vector3(0, 0, 0), Basis.from_scale(Vector3(hx * 0.8, high * 0.3, hz * 0.8)))
	b.sphere(Vector3.ZERO, 1.0, 10, 4)
	b.pop()
	# twisted metal
	b.steel(0.38)
	for i in clampi(n / 4, 3, 14):
		var p := Vector3(rng.randf_range(-hx, hx) * 0.7, rng.randf_range(0.2, high * 0.5), rng.randf_range(-hz, hz) * 0.7)
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1.0), rng.randf_range(-1, 1)).normalized() * sz * rng.randf_range(1.5, 3.5)
		b.cyl(p, p + d, 0.08 + sz * 0.04, 5)
	# a golden goat horn in the mess (the goats' mark)
	if id in ["torch_statue", "goat_sphinx", "needle_tower", "casino"]:
		b.raw(GOLD, 0.35, 0.8)
		MS.horn(b, Vector3(hx * 0.3, high * 0.4, -hz * 0.3), 1.0, sz * 2.0, sz * 0.15, 1.0)
	return b.commit(id + "_rubble")
