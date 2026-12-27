extends RefCounted
## Goat War Front scenery, built in code: the goats' giant worship statues, hostage pens and the people in them.
##   var st: Node3D = GoatProps.statue(big)     # "Top" (the part that topples), "Pedestal", a StaticBody3D "Body"
##   var pen: Node3D = GoatProps.pen(n)          # "Gate" (falls open), "People/P0..": the hostages
##   var who: Node3D = GoatProps.person(seed)    # a single person, arms up waving for help
## Everything faces -Z, origin on the ground at the middle. Plain colours through the shared paint shader
## (raw colours, glowing parts with glow > 0).

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB
const MS := preload("res://scripts/battle/models_soldier.gd")

const STONE := Color(0.42, 0.39, 0.36)
const STONE_DARK := Color(0.27, 0.25, 0.23)
const GOLD := Color(0.85, 0.66, 0.22)
const GLOW := Color(0.45, 1.0, 0.25)
const WOOD := Color(0.42, 0.3, 0.18)
const WOOD_DARK := Color(0.3, 0.21, 0.13)
const STATUE_H := 15.0                    # a sector statue: pedestal and goat, metres (the HQ's is 1.6 times bigger)

static var _cache := {}


static func _mesh_node(parent: Node, n: String, mesh: Mesh, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := K.mesh_node(parent, n, mesh, pos)
	var kinds: PackedStringArray = mesh.get_meta("kinds", PackedStringArray())
	for i in kinds.size():
		mi.set_surface_override_material(i, K.for_kind(kinds[i], "grey", -1, "ground"))
	return mi


# ---------------------------------------------------------------- the statue
## The goat statue: a stone pedestal with steps, and a proud goat standing on it, golden horns curling back,
## glowing green eyes and a glowing comet stone between its horns. k scales it (goat_war.gd: 1.45 a sector, 2.1 the HQ).
static func statue(k := 1.0) -> Node3D:
	var root := Node3D.new()
	root.name = "GoatStatue"
	var key := "statue"
	if not _cache.has(key):
		_cache[key] = [_pedestal_mesh(), _goat_mesh(), _rubble_mesh()]
	var meshes: Array = _cache[key]
	var ped := K.node(root, "Pedestal")
	_mesh_node(ped, "M", meshes[0])
	# the part above the pedestal topples over when destroyed: its pivot is the pedestal's front edge
	var pivot := K.node(root, "Top", Vector3(0, 4.0, -3.2))
	_mesh_node(pivot, "M", meshes[1], Vector3(0, 0, 3.2))
	var rub := _mesh_node(root, "Rubble", meshes[2])
	rub.visible = false
	root.scale = Vector3.ONE * k
	# what rounds hit (the world layer): the pedestal and the goat's body
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	for b: Array in [[Vector3(0, 2.0, 0), Vector3(9.0, 4.0, 9.0)], [Vector3(0, 8.0, 0.4), Vector3(3.6, 4.4, 8.4)],
			[Vector3(0, 11.6, -3.6), Vector3(2.6, 3.6, 3.0)]]:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = b[1]
		cs.shape = bs
		cs.position = b[0]
		body.add_child(cs)
	return root


static func _pedestal_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.4
	b.raw(STONE_DARK, 0.9)
	b.bbox(Vector3(0, 0.4, 0), Vector3(9.0, 0.8, 9.0), 0.1)
	b.raw(STONE, 0.85)
	b.bbox(Vector3(0, 1.1, 0), Vector3(8.0, 0.6, 8.0), 0.08)
	b.bbox(Vector3(0, 2.6, 0), Vector3(6.6, 2.6, 7.4), 0.12)
	b.raw(STONE_DARK, 0.85)
	b.bbox(Vector3(0, 3.95, 0), Vector3(7.0, 0.3, 7.8), 0.06)
	# a golden hoof print on each side, and glowing comet runes
	for s: float in [-1.0, 1.0]:
		b.raw(GOLD, 0.35, 0.8)
		for t: float in [-1.0, 1.0]:
			b.push_at(Vector3(s * 3.32, 2.7, t * 0.35), Basis(Vector3.BACK, s * PI * 0.5))
			b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.4, 0.0), Vector2(0.38, 0.05), Vector2(0.0, 0.06)]), 12)
			b.pop()
		b.raw(GLOW, 0.3, 0.0, 1.6)
		for i in 5:
			b.box(Vector3(s * 3.32, 1.8, -2.4 + i * 1.2), Vector3(0.06, 0.5, 0.18))
	# glowing comet braziers at the four corners
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			b.raw(STONE_DARK, 0.8)
			b.cyl(Vector3(x * 4.1, 0.8, z * 4.1), Vector3(x * 4.1, 2.2, z * 4.1), 0.28, 10)
			b.raw(Color(0.25, 0.22, 0.2), 0.5, 0.6)
			b.lathe_on(Vector3(x * 4.1, 2.2, z * 4.1), Vector3.UP, PackedVector2Array([Vector2(0.15, 0.0), Vector2(0.55, 0.35), Vector2(0.6, 0.45), Vector2(0.0, 0.45)]), 12)
			b.raw(GLOW, 0.2, 0.0, 3.0)
			b.sphere(Vector3(x * 4.1, 2.75, z * 4.1), 0.38, 10, 6, Vector3(1.0, 0.8, 1.0))
	return b.commit("pedestal")


## The goat itself, on all fours, chin up, about 11 m tall to the horn tips (origin = the pedestal top).
static func _goat_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.0
	b.raw(STONE, 0.85)
	# legs (front legs straight, back legs a little bent)
	for s: float in [-1.0, 1.0]:
		b.cyl(Vector3(s * 1.0, 0.0, -2.4), Vector3(s * 1.05, 3.6, -2.5), 0.42, 10, true, 0.55)
		b.cyl(Vector3(s * 1.0, 0.0, 2.6), Vector3(s * 1.05, 2.0, 2.9), 0.42, 10, true, 0.55)
		b.cyl(Vector3(s * 1.05, 2.0, 2.9), Vector3(s * 1.1, 3.8, 2.4), 0.55, 10, true, 0.8)
		b.raw(STONE_DARK, 0.8)
		b.bbox(Vector3(s * 1.0, 0.25, -2.5), Vector3(0.75, 0.5, 0.95), 0.1)
		b.bbox(Vector3(s * 1.0, 0.25, 2.5), Vector3(0.75, 0.5, 0.95), 0.1)
		b.raw(STONE, 0.85)
	# body and chest
	b.sphere(Vector3(0, 4.4, 0.2), 2.0, 16, 10, Vector3(0.95, 0.95, 2.05))
	b.sphere(Vector3(0, 4.7, -2.2), 1.6, 14, 8, Vector3(1.0, 1.15, 1.0))
	# shaggy stone fur hanging under the belly
	b.raw(STONE_DARK, 0.9)
	for i in 14:
		var z := -2.6 + i * 0.4
		for s: float in [-1.0, 1.0]:
			MS.strip(b, Vector3(s * 1.55, 3.6, z), Vector3(s * 0.15, -0.9 - 0.25 * float(i % 3), 0.0), 0.5, Vector3(0, 0, 1))
	b.raw(STONE, 0.85)
	# the tail sticking up
	b.push_at(Vector3(0, 5.6, 3.9), Basis(Vector3.RIGHT, 0.7))
	b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.4, 0.0), Vector2(0.35, 0.6), Vector2(0.0, 1.1)]), 10)
	b.pop()
	# neck and head, chin up proudly
	b.cyl(Vector3(0, 5.4, -2.6), Vector3(0, 7.8, -3.5), 1.0, 12, false, 0.75)
	b.sphere(Vector3(0, 8.2, -3.7), 0.95, 14, 8, Vector3(0.95, 1.0, 1.1))
	b.push_at(Vector3(0, 8.0, -4.3), Basis(Vector3.RIGHT, 0.55))
	b.lathe(PackedVector2Array([Vector2(0.0, 0.0), Vector2(0.72, 0.0), Vector2(0.66, -0.7), Vector2(0.48, -1.5), Vector2(0.3, -1.85), Vector2(0.0, -1.9)]), 14)
	b.pop()
	# the beard
	b.raw(STONE_DARK, 0.9)
	b.push_at(Vector3(0, 7.0, -5.0), Basis(Vector3.RIGHT, 0.3))
	b.lathe(PackedVector2Array([Vector2(0.0, 0.3), Vector2(0.35, 0.2), Vector2(0.25, -0.6), Vector2(0.0, -1.3)]), 10)
	b.pop()
	# ears
	b.raw(STONE, 0.85)
	for s: float in [-1.0, 1.0]:
		b.push_at(Vector3(s * 0.95, 8.4, -3.5), Basis(Vector3.BACK, s * -1.2))
		b.sphere(Vector3(0, 0.45, 0), 0.25, 8, 4, Vector3(0.6, 2.0, 0.4))
		b.pop()
	# golden horns, curling back
	b.raw(GOLD, 0.3, 0.85)
	for s: float in [-1.0, 1.0]:
		MS.horn(b, Vector3(s * 0.4, 8.9, -3.7), s, 3.4, 0.36, 1.15)
	# glowing eyes, and the comet stone between the horns
	b.raw(GLOW, 0.2, 0.0, 3.5)
	for s: float in [-1.0, 1.0]:
		b.sphere(Vector3(s * 0.72, 8.35, -4.15), 0.2, 8, 5, Vector3(0.6, 0.9, 1.0))
	b.sphere(Vector3(0, 9.25, -3.85), 0.42, 10, 6, Vector3(1.0, 1.25, 1.0))
	return b.commit("goat_statue")


## What's left when it falls: broken stone blocks and a cracked comet stone.
static func _rubble_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.6
	var rng := RandomNumberGenerator.new()
	rng.seed = 404
	for i in 22:
		var a := rng.randf() * TAU
		var d := rng.randf_range(2.0, 9.0)
		var p := Vector3(cos(a) * d, rng.randf_range(0.2, 0.7), sin(a) * d - 3.0)
		var s := rng.randf_range(0.6, 1.9)
		b.raw(STONE if i % 3 else STONE_DARK, 0.9)
		b.push_at(p, Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf() * TAU))
		b.bbox(Vector3.ZERO, Vector3(s, s * 0.7, s * 1.2), 0.08)
		b.pop()
	b.raw(GOLD, 0.35, 0.8)
	MS.horn(b, Vector3(2.5, 0.4, -8.0), 1.0, 3.0, 0.32, 1.0)
	b.raw(Color(0.2, 0.35, 0.15), 0.4)
	b.sphere(Vector3(-1.5, 0.4, -6.0), 0.45, 8, 5)
	return b.commit("statue_rubble")


# ---------------------------------------------------------------- the hostage pen
## A pen of rough wooden posts and planks (about 12 x 12 m) with a gate at the front (-Z), and n people inside.
static func pen(n: int) -> Node3D:
	var root := Node3D.new()
	root.name = "HostagePen"
	if not _cache.has("pen"):
		_cache["pen"] = [_fence_mesh(), _gate_mesh()]
	var meshes: Array = _cache["pen"]
	_mesh_node(root, "Fence", meshes[0])
	var gate := K.node(root, "Gate", Vector3(-2.0, 0, -6.0))
	_mesh_node(gate, "M", meshes[1])
	var people := K.node(root, "People")
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + n
	for i in n:
		var p := person(i * 7 + 3)
		p.name = "P%d" % i
		p.position = Vector3(rng.randf_range(-4.0, 4.0), 0, rng.randf_range(-3.5, 4.0))
		p.rotation.y = rng.randf_range(-0.6, 0.6)
		people.add_child(p)
	# a hand-painted sign: HELP!
	return root


static func _fence_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 1.0
	var h := 6.0
	for side in 4:
		var basis := Basis(Vector3.UP, side * PI * 0.5)
		for i in 7:
			var x := -h + i * 2.0
			if side == 0 and x > -3.5 and x < -0.5:
				continue          # the gate's gap
			b.raw(WOOD_DARK if i % 2 else WOOD, 0.95)
			var p := basis * Vector3(x, 0, -h)
			b.cyl(p + Vector3(0, -0.2, 0), p + Vector3(0, 2.4 + 0.15 * float(i % 3), 0), 0.13, 6, true, 0.1)
		b.raw(WOOD, 0.95)
		for y: float in [0.6, 1.4, 2.1]:
			if side == 0:
				b.box(basis * Vector3(-4.75, y, -h - 0.05), Vector3(2.5, 0.16, 0.06))
				b.box(basis * Vector3(2.75, y, -h - 0.05), Vector3(6.5, 0.16, 0.06))
			else:
				var c := basis * Vector3(0, y, -h - 0.05)
				var sz := Vector3(12.0, 0.16, 0.06) if side % 2 == 0 else Vector3(0.06, 0.16, 12.0)
				b.box(c, sz)
	# a tall pole with a white HELP flag the hostages put up (so the pen can be seen from far away)
	b.raw(WOOD_DARK, 0.9)
	b.cyl(Vector3(-5.6, -0.3, 5.6), Vector3(-5.6, 8.5, 5.6), 0.12, 6)
	b.raw(Color(0.95, 0.95, 0.92), 0.9)
	b.box(Vector3(-4.5, 7.6, 5.6), Vector3(2.2, 1.4, 0.04))
	b.raw(Color(0.8, 0.1, 0.08), 0.8)
	for i in 4:
		# H E L P in simple strokes, for somebody who walks up to the gate (they look towards +Z, so +X is on their left:
		# it was written backwards until 2.2.1)
		var x := -3.7 - i * 0.52
		b.box(Vector3(x, 7.6, 5.57), Vector3(0.07, 0.8, 0.02))
		match i:
			0:
				b.box(Vector3(x - 0.15, 7.6, 5.57), Vector3(0.3, 0.07, 0.02))
				b.box(Vector3(x - 0.3, 7.6, 5.57), Vector3(0.07, 0.8, 0.02))
			1:
				for y: float in [7.25, 7.6, 7.95]:
					b.box(Vector3(x - 0.14, y, 5.57), Vector3(0.28, 0.07, 0.02))
			2:
				b.box(Vector3(x - 0.14, 7.25, 5.57), Vector3(0.28, 0.07, 0.02))
			3:
				b.box(Vector3(x - 0.12, 7.95, 5.57), Vector3(0.24, 0.07, 0.02))
				b.box(Vector3(x - 0.12, 7.62, 5.57), Vector3(0.24, 0.07, 0.02))
				b.box(Vector3(x - 0.24, 7.79, 5.57), Vector3(0.07, 0.3, 0.02))
	# straw on the ground, a trough, and the goats' sign
	b.raw(Color(0.75, 0.62, 0.3), 0.95)
	b.box(Vector3(2.0, 0.03, 2.0), Vector3(5.0, 0.06, 4.0))
	b.raw(WOOD_DARK, 0.9)
	b.bbox(Vector3(4.6, 0.35, -2.0), Vector3(0.8, 0.5, 2.4), 0.05)
	b.raw(WOOD, 0.9)
	b.box(Vector3(3.6, 1.6, -6.3), Vector3(2.6, 1.0, 0.08))
	b.cyl(Vector3(3.6, -0.2, -6.32), Vector3(3.6, 1.2, -6.32), 0.08, 6)
	b.raw(Color(0.75, 0.1, 0.08), 0.8)
	# "NO HUMANS" in goat letters: a crossed-out stick person
	b.box(Vector3(3.6, 1.75, -6.36), Vector3(0.08, 0.5, 0.02))
	b.box(Vector3(3.6, 1.55, -6.36), Vector3(0.4, 0.06, 0.02))
	b.push_at(Vector3(3.6, 1.6, -6.37), Basis(Vector3.BACK, 0.8))
	b.box(Vector3.ZERO, Vector3(1.0, 0.07, 0.02))
	b.pop()
	return b.commit("pen_fence")


static func _gate_mesh() -> ArrayMesh:
	var b := MB.new()
	b.raw(WOOD, 0.95)
	# hinged at its left end (x = 0), 3 m wide
	for y: float in [0.6, 1.4, 2.1]:
		b.box(Vector3(1.5, y, 0), Vector3(3.0, 0.16, 0.07))
	b.push_at(Vector3(1.5, 1.35, 0.0), Basis(Vector3.BACK, 0.55))
	b.box(Vector3.ZERO, Vector3(0.12, 3.2, 0.06))
	b.pop()
	b.raw(Color(0.3, 0.3, 0.32), 0.4, 0.8)
	b.box(Vector3(2.9, 1.3, -0.08), Vector3(0.25, 0.35, 0.12))
	return b.commit("pen_gate")


# ---------------------------------------------------------------- people
const SHIRTS := [Color(0.8, 0.2, 0.2), Color(0.2, 0.45, 0.8), Color(0.95, 0.8, 0.25), Color(0.3, 0.6, 0.3), Color(0.85, 0.85, 0.85),
	Color(0.55, 0.3, 0.6), Color(0.95, 0.5, 0.15)]
const TROUSERS := [Color(0.2, 0.25, 0.4), Color(0.25, 0.22, 0.2), Color(0.4, 0.35, 0.3), Color(0.15, 0.15, 0.17)]
const SKINS := [Color(0.92, 0.75, 0.62), Color(0.74, 0.55, 0.42), Color(0.5, 0.35, 0.25), Color(0.85, 0.68, 0.52)]
const HAIR := [Color(0.1, 0.08, 0.06), Color(0.45, 0.3, 0.15), Color(0.85, 0.7, 0.4), Color(0.6, 0.6, 0.6), Color(0.3, 0.15, 0.08)]


## A person (about 1.75 m), arms up waving. "ArmL"/"ArmR" are nodes the pen waves (rotate about Z).
static func person(seed: int) -> Node3D:
	var key := "person%d" % (seed % 12)
	if not _cache.has(key):
		_cache[key] = _person_meshes(seed % 12)
	var meshes: Array = _cache[key]
	var root := Node3D.new()
	root.name = "Person"
	_mesh_node(root, "Body", meshes[0])
	for s: float in [-1.0, 1.0]:
		var arm := K.node(root, "ArmL" if s < 0.0 else "ArmR", Vector3(s * 0.2, 1.42, 0))
		_mesh_node(arm, "M", meshes[1 if s < 0.0 else 2])
	return root


static func _person_meshes(v: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7000 + v
	var shirt: Color = SHIRTS[rng.randi() % SHIRTS.size()]
	var trou: Color = TROUSERS[rng.randi() % TROUSERS.size()]
	var skin: Color = SKINS[rng.randi() % SKINS.size()]
	var hair: Color = HAIR[rng.randi() % HAIR.size()]
	var b := MB.new()
	b.raw(Color(0.12, 0.1, 0.09), 0.8)
	for s: float in [-1.0, 1.0]:
		b.bbox(Vector3(s * 0.1, 0.05, -0.04), Vector3(0.11, 0.1, 0.26), 0.03)
	b.raw(trou, 0.9)
	for s: float in [-1.0, 1.0]:
		b.cyl(Vector3(s * 0.1, 0.08, 0.0), Vector3(s * 0.1, 0.95, 0.0), 0.075, 8, true, 0.09)
	b.raw(shirt, 0.9)
	MS.limb(b, [[1.5, 0.19, 0.12], [1.3, 0.18, 0.11], [1.0, 0.17, 0.11], [0.88, 0.17, 0.11]])
	b.raw(skin, 0.6)
	b.cyl(Vector3(0, 1.48, 0), Vector3(0, 1.58, 0), 0.05, 8)
	b.sphere(Vector3(0, 1.68, 0), 0.105, 12, 7, Vector3(0.9, 1.1, 1.0))
	b.raw(Color(0.05, 0.04, 0.03), 0.5)
	for s: float in [-1.0, 1.0]:
		b.sphere(Vector3(s * 0.035, 1.7, -0.095), 0.012, 6, 4)
	b.box(Vector3(0, 1.62, -0.098), Vector3(0.04, 0.025, 0.01))       # an "O": calling for help
	b.raw(hair, 0.9)
	b.sphere(Vector3(0, 1.74, 0.015), 0.108, 12, 6, Vector3(0.95, 0.7, 1.0))
	var body := b.commit("person_body")
	var arms := []
	for s: float in [-1.0, 1.0]:
		var a := MB.new()
		a.raw(shirt, 0.9)
		a.cyl(Vector3.ZERO, Vector3(s * 0.08, 0.3, 0.0), 0.06, 8)
		a.raw(skin, 0.6)
		a.cyl(Vector3(s * 0.08, 0.3, 0.0), Vector3(s * 0.12, 0.55, -0.02), 0.045, 8)
		a.sphere(Vector3(s * 0.12, 0.6, -0.02), 0.045, 8, 4)
		arms.append(a.commit("person_arm"))
	return [body, arms[0], arms[1]]


# ---------------------------------------------------------------- flags
## A flagpole (10 m) with the Horned Horde's banner: black and toxic green, a white goat skull with curling horns.
## "Banner" (the cloth, origin at the top of the pole side) can be lowered; "Ours" is our army's blue banner,
## hidden until the sector is liberated (goat_war.gd raises it).
static func goat_flag() -> Node3D:
	if not _cache.has("flag"):
		_cache["flag"] = [_pole_mesh(), _goat_banner_mesh(), _our_banner_mesh()]
	var meshes: Array = _cache["flag"]
	var root := Node3D.new()
	root.name = "GoatFlag"
	_mesh_node(root, "Pole", meshes[0])
	var ban := K.node(root, "Banner", Vector3(0, 9.6, 0))
	_mesh_node(ban, "M", meshes[1])
	var ours := K.node(root, "Ours", Vector3(0, 1.2, 0))
	_mesh_node(ours, "M", meshes[2])
	ours.visible = false
	return root


static func _pole_mesh() -> ArrayMesh:
	var b := MB.new()
	b.raw(Color(0.25, 0.24, 0.22), 0.5, 0.6)
	b.cyl(Vector3(0, -0.4, 0), Vector3(0, 10.0, 0), 0.08, 8)
	b.raw(GOLD, 0.3, 0.8)
	MS.horn(b, Vector3(-0.05, 10.0, 0), -1.0, 0.7, 0.07, 1.1)
	MS.horn(b, Vector3(0.05, 10.0, 0), 1.0, 0.7, 0.07, 1.1)
	b.raw(STONE_DARK, 0.9)
	b.bbox(Vector3(0, 0.15, 0), Vector3(1.0, 0.3, 1.0), 0.04)
	return b.commit("flag_pole")


## The cloth hangs from (0, 0) out to +X, 3.2 m wide and 2 m tall, with ragged ends.
static func _goat_banner_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.0          # the cloth hangs below its own zero, so it counted as "near the ground": brown with mud all over (2.2.0)
	b.raw(Color(0.06, 0.07, 0.05), 0.9)
	b.box(Vector3(1.6, -1.0, 0), Vector3(3.2, 2.0, 0.03))
	b.raw(Color(0.35, 0.85, 0.2), 0.6, 0.0, 0.15)
	b.box(Vector3(1.6, -0.12, 0), Vector3(3.2, 0.16, 0.035))
	b.box(Vector3(1.6, -1.88, 0), Vector3(3.2, 0.16, 0.035))
	for i in 5:
		b.push_at(Vector3(3.25, -0.2 - i * 0.4, 0), Basis(Vector3.BACK, 0.8))
		b.box(Vector3.ZERO, Vector3(0.22, 0.22, 0.03))
		b.pop()
	# the goat skull on both sides
	for z: float in [-0.03, 0.03]:
		b.raw(Color(0.92, 0.9, 0.84), 0.8)
		b.push_at(Vector3(1.6, -1.05, z), Basis.IDENTITY)
		b.box(Vector3(0, 0.0, 0), Vector3(0.5, 0.55, 0.01))
		b.box(Vector3(0, -0.4, 0), Vector3(0.3, 0.35, 0.01))
		b.raw(Color(0.92, 0.9, 0.84), 0.8)
		for sx: float in [-1.0, 1.0]:
			for k in 5:
				var a := float(k) / 5.0 * PI * 1.1
				b.box(Vector3(sx * (0.22 + 0.32 * sin(a)), 0.25 + 0.3 * cos(a) - 0.05, 0), Vector3(0.13, 0.13, 0.01))
		b.raw(Color(0.35, 0.95, 0.2), 0.4, 0.0, 0.6)
		for sx: float in [-1.0, 1.0]:
			b.box(Vector3(sx * 0.12, 0.02, 0), Vector3(0.12, 0.1, 0.012))
		b.raw(Color(0.05, 0.05, 0.05), 0.8)
		b.box(Vector3(0, -0.5, 0), Vector3(0.14, 0.05, 0.012))
		b.pop()
	return b.commit("goat_banner")


## Our army's banner: blue with a white star and gold edge.
static func _our_banner_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.0          # the cloth hangs below its own zero, so it counted as "near the ground": brown with mud all over (2.2.0)
	b.raw(Color(0.12, 0.3, 0.75), 0.8)
	b.box(Vector3(1.6, -1.0, 0), Vector3(3.2, 2.0, 0.03))
	b.raw(Color(0.9, 0.75, 0.3), 0.4, 0.6)
	b.box(Vector3(1.6, -0.06, 0), Vector3(3.2, 0.1, 0.035))
	b.box(Vector3(1.6, -1.94, 0), Vector3(3.2, 0.1, 0.035))
	b.raw(Color(0.97, 0.97, 0.95), 0.7)
	for z: float in [-0.025, 0.025]:
		for k in 5:
			var a := TAU * k / 5.0 - PI * 0.5
			b.push_at(Vector3(1.6 + cos(a) * 0.32, -1.0 - sin(a) * 0.32, z), Basis(Vector3.BACK, a + PI * 0.5))
			b.box(Vector3.ZERO, Vector3(0.18, 0.5, 0.012))
			b.pop()
		b.box(Vector3(1.6, -1.0, z), Vector3(0.36, 0.36, 0.012))
	return b.commit("our_banner")



# ---------------------------------------------------------------- the goats' vehicles
## What the Horde welds onto a stolen vehicle: two big golden ram's horns on the nose, and the goat-skull flag on a
## pole at the back. Sized from the vehicle's data (box, box_y). Origin = the vehicle's origin.
static func vehicle_decor(kind: String, d: Dictionary) -> Node3D:
	var key := "decor_" + kind
	if not _cache.has(key):
		var box: Vector3 = d["box"]
		var top := float(d["box_y"]) + box.y * 0.5
		var b := MB.new()
		var k := clampf(box.x / 3.0, 0.6, 1.3)
		b.raw(GOLD, 0.3, 0.85)
		for sx: float in [-1.0, 1.0]:
			# pointing forward (-Z): a horn built curling back, turned round
			b.push_at(Vector3(sx * box.x * 0.3, top - 0.15, -box.z * 0.5 + 0.3), Basis(Vector3.UP, PI))
			MS.horn(b, Vector3.ZERO, -sx, 1.7 * k, 0.17 * k, 0.9)
			b.pop()
		b.raw(Color(0.25, 0.24, 0.22), 0.5, 0.6)
		b.cyl(Vector3(-box.x * 0.38, top, box.z * 0.42), Vector3(-box.x * 0.38, top + 3.2, box.z * 0.42), 0.04, 6)
		_cache[key] = [b.commit("goat_decor"), top]
		if not _cache.has("flag"):
			_cache["flag"] = [_pole_mesh(), _goat_banner_mesh(), _our_banner_mesh()]
	var c: Array = _cache[key]
	var root := Node3D.new()
	root.name = "GoatDecor"
	_mesh_node(root, "M", c[0])
	var box2: Vector3 = d["box"]
	var ban := K.node(root, "Flag", Vector3(-box2.x * 0.38, float(c[1]) + 3.15, box2.z * 0.42))
	ban.scale = Vector3.ONE * 0.45
	ban.rotation.y = PI * 0.5
	_mesh_node(ban, "M", (_cache["flag"] as Array)[1])
	return root


# ---------------------------------------------------------------- landmarks
## A great stepped stone pyramid (Cairo): base about 84 m across and 52 m high at size 1, with a goat flag planted on
## top (the goats took it). Solid: every step is a collision box, so tanks can't drive through it.
static func pyramid(size := 1.0) -> Node3D:
	var steps := 14
	var base := 84.0
	var h := 52.0
	if not _cache.has("pyramid"):
		var b := MB.new()
		b.dirt = 0.6
		for i in steps:
			var w := base * (1.0 - float(i) / steps)
			var y := h * float(i) / steps
			var shade := 0.92 + 0.08 * float(i % 2)
			b.raw(Color(0.78, 0.66, 0.45) * shade, 0.95)
			b.bbox(Vector3(0, y + h / steps * 0.5, 0), Vector3(w, h / steps, w), 0.15)
		# the capstone, gold
		b.raw(Color(0.85, 0.68, 0.28), 0.35, 0.8)
		b.lathe_on(Vector3(0, h, 0), Vector3.UP, PackedVector2Array([Vector2(base / steps * 0.6, 0.0), Vector2(0.0, 4.0)]), 4, false)
		_cache["pyramid"] = b.commit("pyramid")
	var root := Node3D.new()
	root.name = "Pyramid"
	_mesh_node(root, "M", _cache["pyramid"])
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	for i in range(0, steps, 2):
		var w := base * (1.0 - float(i) / steps)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(w, h / steps * 2.0, w)
		cs.shape = bs
		cs.position = Vector3(0, h * float(i) / steps + h / steps, 0)
		body.add_child(cs)
	var fl := goat_flag()
	fl.position = Vector3(0, h + 3.0, 0)
	root.add_child(fl)
	root.scale = Vector3.ONE * size
	return root


## The comet that started it all, half buried in its crater, still glowing green (the Comet Crater).
static func comet() -> Node3D:
	if not _cache.has("comet"):
		var b := MB.new()
		var rng := RandomNumberGenerator.new()
		rng.seed = 2026
		# the scorched crater rim
		b.raw(Color(0.18, 0.16, 0.14), 0.95)
		for i in 28:
			var a := TAU * i / 28.0
			var r := rng.randf_range(20.0, 26.0)
			b.push_at(Vector3(cos(a) * r, 0.5, sin(a) * r), Basis(Vector3.UP, -a))
			b.bbox(Vector3.ZERO, Vector3(rng.randf_range(4.0, 7.0), rng.randf_range(1.5, 4.0), rng.randf_range(3.0, 5.0)), 0.3)
			b.pop()
		# the comet: dark rock with glowing green crystals bursting out of it
		b.raw(Color(0.1, 0.12, 0.1), 0.8, 0.2)
		b.sphere(Vector3(0, 5.0, 0), 9.0, 16, 10, Vector3(1.0, 0.8, 1.1))
		b.raw(Color(0.45, 1.0, 0.3), 0.2, 0.0, 1.0)
		for i in 22:
			var dir := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.1, 1), rng.randf_range(-1, 1)).normalized()
			var p := Vector3(0, 5.0, 0) + dir * 7.5
			b.cyl(p, p + dir * rng.randf_range(3.0, 7.0), rng.randf_range(0.6, 1.4), 6, true, 0.05)
		_cache["comet"] = b.commit("comet")
	var root := Node3D.new()
	root.name = "Comet"
	_mesh_node(root, "M", _cache["comet"])
	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.3)
	light.light_energy = 6.0
	light.omni_range = 90.0
	light.position = Vector3(0, 12, 0)
	root.add_child(light)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	root.add_child(body)
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 9.0
	cs.shape = sp
	cs.position = Vector3(0, 5, 0)
	body.add_child(cs)
	return root


# ---------------------------------------------------------------- the goat barn
const BARN_RED := Color(0.55, 0.12, 0.09)
const BARN_TRIM := Color(0.86, 0.83, 0.76)
const BARN_ROOF := Color(0.2, 0.19, 0.18)

## The Horde's reinforcement barn: where new goats (and their tanks) come from. A big red barn, 12 m wide, 16 m
## deep, the roof ridge 10 m up, its doors on -Z, a golden goat skull with curling horns over them and a glowing
## comet window. "Whole" (the barn), "Rubble" (hidden: what's left once it's smashed), a StaticBody3D "Body".
static func barn() -> Node3D:
	if not _cache.has("barn"):
		_cache["barn"] = [_barn_mesh(), _barn_rubble_mesh()]
	var meshes: Array = _cache["barn"]
	var root := Node3D.new()
	root.name = "GoatBarn"
	var whole := K.node(root, "Whole")
	_mesh_node(whole, "M", meshes[0])
	var fl := goat_flag()
	fl.position = Vector3(0, 9.6, 6.5)
	fl.scale = Vector3.ONE * 0.6
	whole.add_child(fl)
	var rub := _mesh_node(root, "Rubble", meshes[1])
	rub.visible = false
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	root.add_child(body)
	for bx: Array in [[Vector3(0, 3.5, 0), Vector3(12.4, 7.0, 16.4)], [Vector3(0, 8.0, 0), Vector3(8.0, 3.0, 16.4)]]:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = bx[1]
		cs.shape = bs
		cs.position = bx[0]
		body.add_child(cs)
	return root


static func _barn_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.5
	# a stone footing and the red walls
	b.raw(STONE_DARK, 0.9)
	b.bbox(Vector3(0, 0.3, 0), Vector3(12.6, 0.8, 16.6), 0.1)
	b.raw(BARN_RED, 0.8)
	b.box(Vector3(0, 3.6, 0), Vector3(12.0, 5.6, 16.0))
	# the gable ends (front and back)
	for z: float in [-8.0, 8.0]:
		b.tri(Vector3(-6.0, 6.4, z), Vector3(6.0, 6.4, z), Vector3(0, 10.2, z), Vector3(0, 0, signf(z)))
	# planks: dark lines down the walls
	b.raw(BARN_RED.darkened(0.35), 0.85)
	for i in 11:
		var x := -5.0 + i * 1.0
		for z: float in [-8.03, 8.03]:
			b.box(Vector3(x, 3.6, z), Vector3(0.08, 5.6, 0.04))
	for i in 15:
		var z2 := -7.0 + i * 1.0
		for x2: float in [-6.03, 6.03]:
			b.box(Vector3(x2, 3.6, z2), Vector3(0.04, 5.6, 0.08))
	# white trim: corners, eaves, the gable edges
	b.raw(BARN_TRIM, 0.7)
	for x: float in [-6.05, 6.05]:
		for z: float in [-8.05, 8.05]:
			b.box(Vector3(x, 3.6, z), Vector3(0.35, 5.8, 0.35))
		b.box(Vector3(x, 6.45, 0), Vector3(0.3, 0.3, 16.4))
	var slope := atan2(3.8, 6.0)
	for z: float in [-8.1, 8.1]:
		for s: float in [-1.0, 1.0]:
			b.push_at(Vector3(s * 3.0, 8.3, z), Basis(Vector3.BACK, -s * slope))
			b.box(Vector3.ZERO, Vector3(7.3, 0.3, 0.2))
			b.pop()
	# the roof: two slanted sheets and a ridge
	b.raw(BARN_ROOF, 0.6, 0.4)
	for s: float in [-1.0, 1.0]:
		b.push_at(Vector3(s * 3.05, 8.45, 0), Basis(Vector3.BACK, -s * slope))
		b.box(Vector3.ZERO, Vector3(7.6, 0.25, 17.2))
		b.pop()
	b.box(Vector3(0, 10.3, 0), Vector3(0.5, 0.3, 17.2))
	# the big doors (front, -Z): dark red with white X braces
	b.raw(BARN_RED.darkened(0.2), 0.8)
	b.box(Vector3(0, 2.7, -8.08), Vector3(6.4, 5.0, 0.1))
	b.raw(BARN_TRIM, 0.7)
	b.box(Vector3(0, 5.25, -8.15), Vector3(6.8, 0.3, 0.12))
	for x: float in [-3.3, 0.0, 3.3]:
		b.box(Vector3(x, 2.7, -8.15), Vector3(0.3, 5.0, 0.12))
	var dg := atan2(5.0, 3.2)
	for x: float in [-1.6, 1.6]:
		for s: float in [-1.0, 1.0]:
			b.push_at(Vector3(x, 2.7, -8.17), Basis(Vector3.BACK, s * dg))
			b.box(Vector3.ZERO, Vector3(5.8, 0.25, 0.1))
			b.pop()
	# a glowing comet window up in the gable, and the golden goat skull with curling horns over the doors
	b.raw(GLOW, 0.2, 0.0, 2.0)
	b.box(Vector3(0, 8.3, -8.12), Vector3(1.4, 1.0, 0.1))
	b.raw(Color(0.92, 0.88, 0.78), 0.6)
	b.sphere(Vector3(0, 6.6, -8.45), 0.55, 12, 8, Vector3(1.0, 1.1, 0.8))
	b.sphere(Vector3(0, 6.15, -8.6), 0.35, 10, 6, Vector3(0.8, 1.0, 0.8))
	b.raw(Color(0.05, 0.05, 0.05), 0.5)
	for s: float in [-1.0, 1.0]:
		b.sphere(Vector3(s * 0.22, 6.7, -8.85), 0.13, 8, 5)
	b.raw(GOLD, 0.3, 0.8)
	for s: float in [-1.0, 1.0]:
		b.push_at(Vector3(s * 0.4, 6.95, -8.5), Basis(Vector3.UP, PI))
		MS.horn(b, Vector3.ZERO, -s, 1.8, 0.16, 1.2)
		b.pop()
	# hay bales stacked by the doors
	b.raw(Color(0.8, 0.68, 0.32), 0.95)
	for p: Vector3 in [Vector3(-5.0, 0.5, -9.6), Vector3(-3.7, 0.5, -9.8), Vector3(-4.4, 1.5, -9.7), Vector3(5.0, 0.5, -9.5)]:
		b.bbox(p, Vector3(1.2, 1.0, 0.8), 0.15)
	return b.commit("goat_barn")


static func _barn_rubble_mesh() -> ArrayMesh:
	var b := MB.new()
	b.dirt = 0.8
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	b.raw(STONE_DARK, 0.9)
	b.bbox(Vector3(0, 0.3, 0), Vector3(12.6, 0.8, 16.6), 0.1)
	for i in 34:
		var c: Color = [BARN_RED.darkened(0.4), BARN_ROOF, Color(0.12, 0.1, 0.09), BARN_TRIM.darkened(0.5)][i % 4]
		b.raw(c, 0.9)
		var p := Vector3(rng.randf_range(-6.5, 6.5), rng.randf_range(0.5, 1.6), rng.randf_range(-8.5, 8.5))
		b.push_at(p, Basis.from_euler(Vector3(rng.randf_range(-0.6, 0.6), rng.randf_range(-PI, PI), rng.randf_range(-0.6, 0.6))))
		b.box(Vector3.ZERO, Vector3(rng.randf_range(2.0, 6.0), rng.randf_range(0.15, 0.4), rng.randf_range(0.5, 2.5)))
		b.pop()
	# one corner still standing, burnt
	b.raw(BARN_RED.darkened(0.55), 0.9)
	b.box(Vector3(-5.6, 2.0, 7.0), Vector3(0.8, 4.0, 2.4))
	b.raw(Color(0.1, 0.09, 0.08), 0.95)
	b.box(Vector3(-5.5, 3.4, 5.6), Vector3(0.5, 2.0, 0.4))
	return b.commit("goat_barn_rubble")
