extends RefCounted
## What only the opening (intro.gd) needs, built in code: the three kids, their ice creams, the ice cream cart, a farm
## fence, a picnic blanket, glowing grass and a dizzy star. Everything faces -Z, origin on the ground.
##   var k: Node3D = P.kid(0)            # "Body" (at the hips) > Head > Smile / Ouch, ArmL / ArmR > Fore, LegL / LegR
##   var c: Node3D = P.cone(0)           # an ice cream, its origin where a hand holds it

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB
const MS := preload("res://scripts/battle/models_soldier.gd")

const HIP := 0.5                       # how high a kid's hips are
const ICE := [Color(1.0, 0.55, 0.68), Color(0.93, 0.84, 0.6), Color(0.5, 0.85, 0.66)]          # strawberry, vanilla, mint
const LOOKS := [
	{"skin": Color(0.93, 0.74, 0.6), "hair": Color(0.36, 0.2, 0.09), "shirt": Color(0.86, 0.16, 0.13), "legs": Color(0.18, 0.28, 0.52), "style": 0, "k": 1.05},
	{"skin": Color(0.62, 0.42, 0.29), "hair": Color(0.07, 0.05, 0.04), "shirt": Color(0.98, 0.78, 0.15), "legs": Color(0.5, 0.2, 0.5), "style": 1, "k": 0.98},
	{"skin": Color(0.95, 0.79, 0.66), "hair": Color(0.9, 0.68, 0.3), "shirt": Color(0.2, 0.6, 0.85), "legs": Color(0.32, 0.27, 0.2), "style": 2, "k": 0.86},
]

static var _cache := {}


static func _mesh(parent: Node, n: String, key: String, make: Callable, pos := Vector3.ZERO) -> MeshInstance3D:
	if not _cache.has(key):
		_cache[key] = make.call()
	var mesh: ArrayMesh = _cache[key]
	var mi := K.mesh_node(parent, n, mesh, pos)
	var kinds: PackedStringArray = mesh.get_meta("kinds", PackedStringArray())
	for i in kinds.size():
		mi.set_surface_override_material(i, K.for_kind(kinds[i], "grey", -1, "ground"))
	return mi


static func _new() -> Object:
	var b := MB.new()
	b.dirt = 0.0
	return b


# ---------------------------------------------------------------- the kids
static func kid(i: int) -> Node3D:
	var look: Dictionary = LOOKS[i % LOOKS.size()]
	var root := Node3D.new()
	root.name = "Kid%d" % i
	root.scale = Vector3.ONE * float(look["k"])
	var body := K.node(root, "Body", Vector3(0, HIP, 0))
	_mesh(body, "Torso", "torso%d" % i, _torso.bind(look))
	var head := K.node(body, "Head", Vector3(0, 0.4, 0))
	_mesh(head, "M", "head%d" % i, _head.bind(look))
	_mesh(head, "Smile", "smile", _mouth.bind(true))
	_mesh(head, "Ouch", "ouch", _mouth.bind(false)).visible = false
	for s: float in [-1.0, 1.0]:
		var side := "L" if s < 0.0 else "R"
		var arm := K.node(body, "Arm" + side, Vector3(s * 0.155, 0.33, 0))
		_mesh(arm, "M", "arm%d" % i, _upper_arm.bind(look))
		var fore := K.node(arm, "Fore", Vector3(0, -0.17, 0))
		_mesh(fore, "M", "fore%d" % i, _forearm.bind(look))
		var leg := K.node(body, "Leg" + side, Vector3(s * 0.075, 0.0, 0))
		_mesh(leg, "M", "leg%d" % i, _leg.bind(look))
	return root


static func _torso(look: Dictionary) -> ArrayMesh:
	var b = _new()
	b.raw(look["legs"], 0.9)
	MS.limb(b, [[0.06, 0.135, 0.095], [-0.02, 0.14, 0.1], [-0.08, 0.12, 0.09]])
	b.raw(look["shirt"], 0.85)
	MS.limb(b, [[0.38, 0.09, 0.07], [0.35, 0.145, 0.09], [0.2, 0.15, 0.105], [0.03, 0.14, 0.1]])
	# a white stripe across the shirt
	b.raw(Color(0.95, 0.95, 0.92), 0.85)
	MS.limb(b, [[0.235, 0.152, 0.107], [0.19, 0.153, 0.108]])
	b.raw(look["skin"], 0.6)
	b.cyl(Vector3(0, 0.36, 0), Vector3(0, 0.44, 0), 0.05, 8)
	return b.commit("kid_torso")


## A big round cartoon head (its origin is the neck).
static func _head(look: Dictionary) -> ArrayMesh:
	var b = _new()
	var c := Vector3(0, 0.17, 0)
	b.raw(look["skin"], 0.6)
	b.sphere(c, 0.165, 18, 11, Vector3(0.95, 1.0, 0.95))
	b.sphere(c + Vector3(0, -0.02, -0.16), 0.024, 8, 5)                 # the nose
	for s: float in [-1.0, 1.0]:
		b.sphere(c + Vector3(s * 0.158, -0.01, 0.0), 0.035, 8, 5, Vector3(0.5, 1.0, 0.8))
	for s: float in [-1.0, 1.0]:
		b.raw(Color(0.98, 0.98, 0.98), 0.3)
		b.sphere(c + Vector3(s * 0.058, 0.028, -0.133), 0.038, 10, 6, Vector3(0.85, 1.1, 0.5))
		b.raw(Color(0.05, 0.04, 0.04), 0.2)
		b.sphere(c + Vector3(s * 0.056, 0.026, -0.149), 0.021, 8, 5, Vector3(0.9, 1.1, 0.5))
		b.raw(Color(0.95, 0.5, 0.45), 0.8)
		b.sphere(c + Vector3(s * 0.098, -0.048, -0.115), 0.024, 8, 4, Vector3(1.0, 0.7, 0.35))          # rosy cheeks
	b.raw(look["hair"], 0.9)
	match int(look["style"]):
		0:          # short, sticking up a little, and a baseball cap the wrong way round
			b.sphere(c + Vector3(0, 0.04, 0.03), 0.17, 16, 9, Vector3(1.0, 0.9, 0.98))
			b.raw(Color(0.12, 0.35, 0.75), 0.8)
			b.sphere(c + Vector3(0, 0.075, 0.012), 0.172, 16, 9, Vector3(1.0, 0.75, 1.0))
			b.bbox(c + Vector3(0, 0.06, 0.2), Vector3(0.2, 0.016, 0.13), 0.005)
		1:          # curly, in two puffs
			b.sphere(c + Vector3(0, 0.05, 0.025), 0.17, 16, 9, Vector3(1.0, 0.9, 0.97))
			for s: float in [-1.0, 1.0]:
				b.sphere(c + Vector3(s * 0.16, 0.14, 0.03), 0.078, 10, 6)
				b.raw(Color(0.95, 0.3, 0.5), 0.6)
				b.sphere(c + Vector3(s * 0.125, 0.105, 0.02), 0.03, 8, 5)
				b.raw(look["hair"], 0.9)
		_:          # a blond mop
			b.sphere(c + Vector3(0, 0.05, 0.022), 0.174, 16, 9, Vector3(1.02, 0.92, 0.98))
			for k in 7:
				var a := -1.1 + 2.2 * k / 6.0
				b.sphere(c + Vector3(sin(a) * 0.13, 0.115, -cos(a) * 0.125), 0.045, 8, 5)
	return b.commit("kid_head")


static func _mouth(smile: bool) -> ArrayMesh:
	var b = _new()
	var c := Vector3(0, 0.17, 0)
	b.raw(Color(0.45, 0.08, 0.08), 0.5)
	if smile:
		for k in 7:
			var a := -0.75 + 1.5 * k / 6.0
			b.sphere(c + Vector3(sin(a) * 0.052, -0.062 - 0.024 * cos(a * 1.6), -0.147 + 0.012 * absf(a)), 0.011, 6, 4)
	else:
		b.sphere(c + Vector3(0, -0.078, -0.138), 0.036, 10, 6, Vector3(0.9, 1.25, 0.6))
	return b.commit("kid_mouth")


static func _upper_arm(look: Dictionary) -> ArrayMesh:
	var b = _new()
	b.raw(look["shirt"], 0.85)
	b.cyl(Vector3(0, 0.02, 0), Vector3(0, -0.12, 0), 0.05, 8, true, 0.054)
	b.raw(look["skin"], 0.6)
	b.cyl(Vector3(0, -0.1, 0), Vector3(0, -0.18, 0), 0.034, 8)
	return b.commit("kid_arm")


static func _forearm(look: Dictionary) -> ArrayMesh:
	var b = _new()
	b.raw(look["skin"], 0.6)
	b.sphere(Vector3.ZERO, 0.036, 8, 5)
	b.cyl(Vector3.ZERO, Vector3(0, -0.14, 0), 0.034, 8, true, 0.03)
	b.sphere(Vector3(0, -0.165, 0), 0.042, 10, 6)
	return b.commit("kid_forearm")


static func _leg(look: Dictionary) -> ArrayMesh:
	var b = _new()
	b.raw(look["legs"], 0.9)
	b.cyl(Vector3(0, 0.0, 0), Vector3(0, -0.24, 0), 0.07, 9, true, 0.074)
	b.raw(look["skin"], 0.6)
	b.cyl(Vector3(0, -0.22, 0), Vector3(0, -0.44, 0), 0.043, 8, true, 0.036)
	b.raw(Color(0.95, 0.95, 0.95), 0.8)
	b.cyl(Vector3(0, -0.38, 0), Vector3(0, -0.45, 0), 0.044, 8)
	b.raw(look["shirt"], 0.6)
	b.bbox(Vector3(0, -0.465, -0.03), Vector3(0.095, 0.07, 0.19), 0.025)
	return b.commit("kid_leg")


## Pose a kid. `how`: "eat" (standing, licking an ice cream), "fly" (arms and legs all over the place), "sit" (on the
## grass, dizzy), "cheer" (jumping, arms up) or "stand". t = seconds, i = which kid (so they don't move together).
static func pose(k: Node3D, how: String, t: float, i: int) -> void:
	var body: Node3D = k.get_node("Body")
	var head: Node3D = body.get_node("Head")
	var ph := float(i) * 1.7
	var al: Node3D = body.get_node("ArmL")
	var ar: Node3D = body.get_node("ArmR")
	var ll: Node3D = body.get_node("LegL")
	var lr: Node3D = body.get_node("LegR")
	var fl: Node3D = al.get_node("Fore")
	var fr: Node3D = ar.get_node("Fore")
	(head.get_node("Smile") as Node3D).visible = how in ["eat", "cheer", "stand", "pet", "feed"]
	(head.get_node("Ouch") as Node3D).visible = how in ["fly", "sit"]
	body.position.y = HIP
	match how:
		"eat":
			var lick := 0.5 + 0.5 * sin(t * 3.2 + ph)
			ar.rotation = Vector3(0.62 + 0.1 * lick, 0, -0.12)
			fr.rotation = Vector3(1.75 + 0.18 * lick, 0, 0.35)
			al.rotation = Vector3(0.1 * sin(t * 1.6 + ph), 0, -0.12)
			fl.rotation = Vector3(0.25, 0, 0)
			head.rotation = Vector3(-0.1 - 0.13 * lick, 0.12 * sin(t * 0.9 + ph), 0.05 * sin(t * 1.3 + ph))
			ll.rotation = Vector3.ZERO
			lr.rotation = Vector3.ZERO
			body.rotation = Vector3(0, 0, 0.03 * sin(t * 1.6 + ph))
		"fly":
			ar.rotation = Vector3(2.4 + 0.6 * sin(t * 21.0 + ph), 0, 0.7)
			al.rotation = Vector3(2.4 - 0.6 * sin(t * 21.0 + ph), 0, -0.7)
			fr.rotation = Vector3(0.3, 0, 0)
			fl.rotation = Vector3(0.3, 0, 0)
			ll.rotation = Vector3(0.7 * sin(t * 17.0 + ph), 0, -0.25)
			lr.rotation = Vector3(-0.7 * sin(t * 17.0 + ph), 0, 0.25)
			head.rotation = Vector3(0.25, 0, 0)
		"sit":
			body.position.y = 0.11
			body.rotation = Vector3(0.12 + 0.03 * sin(t * 2.6 + ph), 0, 0.07 * sin(t * 2.1 + ph))
			ll.rotation = Vector3(1.42, 0.3, 0)
			lr.rotation = Vector3(1.42, -0.3, 0)
			al.rotation = Vector3(-0.35, 0, -0.45)
			ar.rotation = Vector3(-0.35, 0, 0.45)
			fl.rotation = Vector3(0.1, 0, 0)
			fr.rotation = Vector3(0.1, 0, 0)
			head.rotation = Vector3(0.05 * sin(t * 2.6 + ph), 0.2 * sin(t * 2.2 + ph), 0.2 * cos(t * 2.2 + ph))
		"cheer":
			body.position.y = HIP + 0.16 * absf(sin(t * 4.4 + ph))
			body.rotation = Vector3.ZERO
			ar.rotation = Vector3(2.7 + 0.12 * sin(t * 4.4 + ph), 0, 0.2)
			fr.rotation = Vector3(0.1, 0, 0)
			al.rotation = Vector3(2.7 + 0.3 * sin(t * 8.0 + ph), 0, -0.35)
			fl.rotation = Vector3(0.2, 0, 0)
			ll.rotation = Vector3(0.12 * sin(t * 4.4 + ph), 0, 0)
			lr.rotation = Vector3(-0.12 * sin(t * 4.4 + ph), 0, 0)
			head.rotation = Vector3(0.12, 0.1 * sin(t * 2.0 + ph), 0)
		"pet":          # stroking a goat next to it (its right hand goes along the goat's back)
			var rub := sin(t * 2.4 + ph)
			ar.rotation = Vector3(1.0 + 0.16 * rub, 0, 0.1)
			fr.rotation = Vector3(0.25 - 0.12 * rub, 0, 0)
			al.rotation = Vector3(0.08 * sin(t * 1.4), 0, -0.12)
			fl.rotation = Vector3(0.2, 0, 0)
			head.rotation = Vector3(-0.28, 0.1 * sin(t * 0.8 + ph), 0.08 * sin(t * 1.1 + ph))
			ll.rotation = Vector3.ZERO
			lr.rotation = Vector3.ZERO
			body.rotation = Vector3(-0.1, 0, 0.02 * rub)
		"feed":          # holding something out in front
			ar.rotation = Vector3(1.05 + 0.03 * sin(t * 2.0 + ph), 0, -0.1)
			fr.rotation = Vector3(0.45, 0, 0.1)
			al.rotation = Vector3(0.1 * sin(t * 1.6 + ph), 0, -0.14)
			fl.rotation = Vector3(0.3, 0, 0)
			head.rotation = Vector3(-0.16, 0.05 * sin(t * 0.9 + ph), 0.07 * sin(t * 1.3 + ph))
			ll.rotation = Vector3.ZERO
			lr.rotation = Vector3.ZERO
			body.rotation = Vector3(-0.05, 0, 0.02 * sin(t * 1.6 + ph))
		_:
			for n: Node3D in [ar, al, ll, lr, head, body]:
				n.rotation = Vector3.ZERO
			fr.rotation = Vector3(0.2, 0, 0)
			fl.rotation = Vector3(0.2, 0, 0)


## Where a kid's right hand is (for the ice cream), in the world.
static func hand(k: Node3D) -> Vector3:
	return (k.get_node("Body/ArmR/Fore") as Node3D).global_transform * Vector3(0, -0.165, -0.02)


# ---------------------------------------------------------------- the ice cream
static func cone(i: int) -> Node3D:
	var root := Node3D.new()
	root.name = "Cone%d" % i
	_mesh(root, "M", "cone%d" % (i % 3), _cone.bind(i % 3))
	return root


static func _cone(i: int) -> ArrayMesh:
	var b = _new()
	var col: Color = ICE[i]
	b.raw(Color(0.85, 0.6, 0.3), 0.8)
	b.cyl(Vector3(0, -0.1, 0), Vector3(0, 0.07, 0), 0.008, 12, true, 0.052)
	b.raw(Color(0.65, 0.42, 0.18), 0.8)
	b.cyl(Vector3(0, 0.055, 0), Vector3(0, 0.08, 0), 0.056, 12)
	b.raw(col, 0.35)
	b.sphere(Vector3(0, 0.12, 0), 0.066, 14, 8)
	b.sphere(Vector3(0, 0.19, 0), 0.052, 12, 7)
	for k in 5:
		var a := TAU * k / 5.0
		b.sphere(Vector3(cos(a) * 0.05, 0.085 - 0.012 * float(k % 2), sin(a) * 0.05), 0.02, 8, 5, Vector3(1, 1.3, 1))
	b.raw(Color(0.8, 0.05, 0.08), 0.25)
	b.sphere(Vector3(0.0, 0.25, 0.0), 0.02, 8, 5)
	return b.commit("ice_cream")


## A splat of ice cream on the grass.
static func splat(i: int) -> Node3D:
	var root := Node3D.new()
	_mesh(root, "M", "splat%d" % (i % 3), func() -> ArrayMesh:
		var b = _new()
		b.raw(ICE[i % 3], 0.35)
		b.sphere(Vector3(0, 0.03, 0), 0.13, 14, 6, Vector3(1.0, 0.35, 0.85))
		for k in 6:
			var a := TAU * k / 6.0 + 0.4
			b.sphere(Vector3(cos(a) * 0.15, 0.015, sin(a) * 0.14), 0.045, 8, 4, Vector3(1, 0.4, 1))
		return b.commit("splat"))
	return root


# ---------------------------------------------------------------- round the farm
## The ice cream cart: white and pink on two wheels, with a striped umbrella and a giant cone on it.
static func cart() -> Node3D:
	var root := Node3D.new()
	root.name = "IceCreamCart"
	_mesh(root, "M", "cart", func() -> ArrayMesh:
		var b = _new()
		b.raw(Color(0.96, 0.95, 0.92), 0.5)
		b.bbox(Vector3(0, 0.85, 0), Vector3(1.7, 0.8, 0.9), 0.05)
		b.raw(Color(0.98, 0.5, 0.62), 0.5)
		for k in 5:
			b.box(Vector3(-0.68 + k * 0.34, 0.85, 0.455), Vector3(0.15, 0.78, 0.02))
			b.box(Vector3(-0.68 + k * 0.34, 0.85, -0.455), Vector3(0.15, 0.78, 0.02))
		b.bbox(Vector3(0, 1.28, 0), Vector3(1.8, 0.08, 1.0), 0.02)
		b.raw(Color(0.3, 0.3, 0.32), 0.4, 0.8)
		for z: float in [-0.52, 0.52]:
			b.cyl(Vector3(-0.35, 0.38, z - 0.03), Vector3(-0.35, 0.38, z + 0.03), 0.38, 18)
		b.raw(Color(0.95, 0.8, 0.3), 0.5)
		for z: float in [-0.56, 0.56]:
			b.cyl(Vector3(-0.35, 0.38, z - 0.02), Vector3(-0.35, 0.38, z + 0.02), 0.3, 18)
		b.raw(Color(0.6, 0.6, 0.62), 0.3, 0.8)
		b.cyl(Vector3(0.6, 0.0, 0), Vector3(0.6, 0.5, 0), 0.03, 8)
		b.cyl(Vector3(0.25, 1.25, 0), Vector3(0.25, 2.75, 0), 0.025, 8)
		b.cyl(Vector3(-0.85, 1.05, -0.3), Vector3(-1.2, 1.12, -0.3), 0.025, 8)
		b.cyl(Vector3(-0.85, 1.05, 0.3), Vector3(-1.2, 1.12, 0.3), 0.025, 8)
		b.cyl(Vector3(-1.2, 1.12, -0.36), Vector3(-1.2, 1.12, 0.36), 0.03, 8)
		# the umbrella: red and white, eight slices (both sides drawn)
		var top := Vector3(0.25, 2.95, 0)
		for k in 8:
			var a := TAU * k / 8.0
			var c := TAU * (k + 1) / 8.0
			var p := Vector3(0.25 + cos(a) * 1.35, 2.42, sin(a) * 1.35)
			var q := Vector3(0.25 + cos(c) * 1.35, 2.42, sin(c) * 1.35)
			b.raw(Color(0.95, 0.94, 0.9) if k % 2 else Color(0.93, 0.25, 0.3), 0.7)
			b.tri(top, p, q, Vector3.UP)
			b.tri(top, p, q, Vector3.DOWN)
		# the giant cone on the counter
		b.push_at(Vector3(-0.5, 1.62, 0), Basis.from_scale(Vector3.ONE * 3.0))
		b.raw(Color(0.85, 0.6, 0.3), 0.8)
		b.cyl(Vector3(0, -0.1, 0), Vector3(0, 0.07, 0), 0.008, 14, true, 0.052)
		b.raw(ICE[0], 0.35)
		b.sphere(Vector3(0, 0.12, 0), 0.066, 14, 8)
		b.raw(ICE[2], 0.35)
		b.sphere(Vector3(0, 0.2, 0), 0.052, 12, 7)
		b.pop()
		return b.commit("cart"))
	return root


## A white farm fence through the points of `line` (posts every 2.5 m, two rails).
static func fence(line: PackedVector3Array) -> Node3D:
	var root := Node3D.new()
	root.name = "Fence"
	var b = _new()
	b.dirt = 0.6
	b.raw(Color(0.88, 0.87, 0.82), 0.85)
	for i in line.size() - 1:
		var a := line[i]
		var d := line[i + 1] - a
		var n := maxi(1, int(round(d.length() / 2.5)))
		var turn := Basis(Vector3.UP, atan2(-d.z, d.x))
		for k in n + 1:
			b.push_at(a + d * float(k) / n, turn)
			b.box(Vector3(0, 0.55, 0), Vector3(0.12, 1.2, 0.12))
			b.pop()
		for y: float in [0.45, 0.9]:
			b.push_at(a + d * 0.5 + Vector3(0, y, 0), turn)
			b.box(Vector3.ZERO, Vector3(d.length(), 0.13, 0.05))
			b.pop()
	var mesh: ArrayMesh = b.commit("fence")
	var mi := K.mesh_node(root, "M", mesh)
	mi.set_surface_override_material(0, K.for_kind("paint", "grey", -1, "ground"))
	return root


static func blanket() -> Node3D:
	var root := Node3D.new()
	root.name = "Blanket"
	_mesh(root, "M", "blanket", func() -> ArrayMesh:
		var b = _new()
		for x in 7:
			for z in 6:
				b.raw(Color(0.88, 0.16, 0.16) if (x + z) % 2 else Color(0.95, 0.93, 0.88), 0.95)
				b.box(Vector3((x - 3) * 0.42, 0.03, (z - 2.5) * 0.42), Vector3(0.42, 0.03, 0.42))
		return b.commit("blanket"))
	return root


## Grass that ate comet light: a ring of glowing green blades between r0 and r1 from the middle.
static func glow_grass(r0: float, r1: float, n: int) -> Node3D:
	var root := Node3D.new()
	root.name = "GlowGrass"
	var b = _new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in n:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf_range(r0 * r0, r1 * r1))
		var p := Vector3(cos(a) * r, 0, sin(a) * r)
		var fade := 1.0 - 0.75 * (r - r0) / (r1 - r0)
		b.raw(Color(0.3, 1.0, 0.22), 0.6, 0.0, 0.9 * fade)
		for k in 4:
			var q := p + Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
			var h := rng.randf_range(0.18, 0.42)
			var w := Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1)).normalized() * 0.022
			var tip := q + Vector3(rng.randf_range(-0.12, 0.12), h, rng.randf_range(-0.12, 0.12))
			var side := w.cross(Vector3.UP)
			b.tri(q - w, q + w, tip, side)
			b.tri(q - w, q + w, tip, -side)
	var mesh: ArrayMesh = b.commit("glow_grass")
	var mi := K.mesh_node(root, "M", mesh)
	mi.set_surface_override_material(0, K.for_kind("paint", "grey", -1, "ground"))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root


## A little yellow star (they go round a dizzy kid's head).
static func star() -> Node3D:
	var root := Node3D.new()
	_mesh(root, "M", "star", func() -> ArrayMesh:
		var b = _new()
		b.raw(Color(1.0, 0.82, 0.12), 0.4, 0.0, 0.22)
		for k in 5:
			var a := TAU * k / 5.0
			var tip := Vector3(sin(a), cos(a), 0) * 0.075
			var l := Vector3(sin(a - TAU * 0.1), cos(a - TAU * 0.1), 0) * 0.032
			var r := Vector3(sin(a + TAU * 0.1), cos(a + TAU * 0.1), 0) * 0.032
			for z: float in [-0.012, 0.012]:
				b.tri(tip, l, r, Vector3(0, 0, z))
				b.tri(Vector3.ZERO, l, r, Vector3(0, 0, z))
		return b.commit("star"))
	return root


# ---------------------------------------------------------------- after the war (2.3.0): the petting zoo
## The Grand Billy's crown, small enough for an ordinary goat. Its stone has gone dull: no more comet. (For a goat's head:
## put it on Body/Neck/Head.)
static func crown() -> Node3D:
	var root := Node3D.new()
	root.name = "Crown"
	_mesh(root, "M", "crown", func() -> ArrayMesh:
		var b = _new()
		b.raw(Color(0.85, 0.68, 0.22), 0.25, 0.9)
		b.lathe(PackedVector2Array([Vector2(0.078, 0.0), Vector2(0.084, 0.0), Vector2(0.09, 0.055), Vector2(0.084, 0.055), Vector2(0.078, 0.0)]), 16)
		for i in 7:
			var t := TAU * (i + 0.5) / 7.0
			b.cyl(Vector3(cos(t) * 0.087, 0.05, sin(t) * 0.087), Vector3(cos(t) * 0.1, 0.13, sin(t) * 0.1), 0.015, 6, true, 0.002)
		b.raw(Color(0.42, 0.44, 0.43), 0.6)
		b.sphere(Vector3(0, 0.03, -0.088), 0.022, 8, 5)
		return b.commit("crown"))
	return root


## The gate of the petting zoo: two posts, a board across with the name on both sides, and a painted goat's head.
static func zoo_gate() -> Node3D:
	var root := Node3D.new()
	root.name = "ZooGate"
	_mesh(root, "M", "zoo_gate", func() -> ArrayMesh:
		var b = _new()
		b.raw(Color(0.5, 0.33, 0.19), 0.85)
		for x: float in [-2.5, 2.5]:
			b.bbox(Vector3(x, 1.75, 0), Vector3(0.24, 3.5, 0.24), 0.04)
			b.push_at(Vector3(x * 0.82, 3.0, 0), Basis(Vector3.BACK, 0.8 * signf(x)))
			b.bbox(Vector3.ZERO, Vector3(0.12, 1.1, 0.12), 0.02)
			b.pop()
		b.bbox(Vector3(0, 3.4, 0), Vector3(5.6, 0.2, 0.2), 0.04)
		b.raw(Color(0.96, 0.93, 0.84), 0.7)
		b.bbox(Vector3(0, 4.05, 0), Vector3(4.7, 1.05, 0.12), 0.04)
		b.raw(Color(0.86, 0.2, 0.22), 0.7)
		for y: float in [3.53, 4.57]:
			b.box(Vector3(0, y, 0), Vector3(4.7, 0.09, 0.16))
		for x: float in [-2.36, 2.36]:
			b.box(Vector3(x, 4.05, 0), Vector3(0.09, 1.05, 0.16))
		return b.commit("zoo_gate"))
	for back in 2:
		var l := Label3D.new()
		l.text = "PETTING ZOO"
		l.font_size = 190
		l.outline_size = 34
		l.pixel_size = 0.0038
		l.modulate = Color(0.2, 0.5, 0.85)
		l.outline_modulate = Color(1, 1, 1)
		l.position = Vector3(0, 4.05, 0.075 * (1.0 if back == 0 else -1.0))
		l.rotation.y = PI * back
		l.double_sided = false
		root.add_child(l)
	return root


## A wooden trough full of hay.
static func trough() -> Node3D:
	var root := Node3D.new()
	root.name = "Trough"
	_mesh(root, "M", "trough", func() -> ArrayMesh:
		var b = _new()
		b.raw(Color(0.48, 0.32, 0.18), 0.85)
		for z: float in [-0.26, 0.26]:
			b.push_at(Vector3(0, 0.36, z), Basis(Vector3.RIGHT, 0.25 * signf(z)))
			b.bbox(Vector3.ZERO, Vector3(1.7, 0.34, 0.05), 0.01)
			b.pop()
		b.bbox(Vector3(0, 0.2, 0), Vector3(1.7, 0.05, 0.44), 0.01)
		for x: float in [-0.84, 0.84]:
			b.bbox(Vector3(x, 0.33, 0), Vector3(0.05, 0.4, 0.6), 0.01)
			for z: float in [-0.22, 0.22]:
				b.bbox(Vector3(x * 0.92, 0.12, z), Vector3(0.08, 0.26, 0.08), 0.01)
		b.raw(Color(0.88, 0.74, 0.34), 0.95)
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		b.sphere(Vector3(0, 0.36, 0), 0.4, 14, 6, Vector3(1.95, 0.42, 0.58))
		for i in 70:
			var p := Vector3(rng.randf_range(-0.78, 0.78), rng.randf_range(0.42, 0.53), rng.randf_range(-0.2, 0.2))
			var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.1, 0.7), rng.randf_range(-1, 1)).normalized() * 0.17
			b.cyl(p - d * 0.5, p + d, 0.006, 4)
		return b.commit("trough"))
	return root


static func carrot() -> Node3D:
	var root := Node3D.new()
	root.name = "Carrot"
	_mesh(root, "M", "carrot", func() -> ArrayMesh:
		var b = _new()
		b.raw(Color(0.96, 0.46, 0.1), 0.6)
		b.cyl(Vector3(0, 0, 0), Vector3(0, 0, -0.24), 0.03, 10, true, 0.006)
		b.raw(Color(0.25, 0.62, 0.2), 0.8)
		for k in 5:
			var a := TAU * k / 5.0
			b.cyl(Vector3(0, 0, 0), Vector3(cos(a) * 0.05, sin(a) * 0.05, 0.13), 0.008, 5, true, 0.003)
		return b.commit("carrot"))
	return root
