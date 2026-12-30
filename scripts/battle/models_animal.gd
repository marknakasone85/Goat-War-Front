extends RefCounted
## Town animals for City Assault: camel, donkey, goat, chicken, cow. Life-size, built in code, no files.
##   const Animals := preload("res://scripts/battle/models_animal.gd")
##   var m: Node3D = Animals.build("goat", 2)                 # kind, variant (wraps around: any int is fine)
##   Animals.animate(m, {"speed": 1.2, "graze": false, "alarm": 0.0, "turn": 0.0}, delta)   # every frame
##   Animals.kinds()  -> ["camel", "donkey", "goat", "chicken", "cow"]
##   Animals.variants("cow") -> how many colour variants; Animals.triangle_count(m) -> triangles.
## Faces -Z, +Y up, metres, origin on the ground under the middle. Each kind+variant is built once and kept as a
## PackedScene (copies share meshes and the one material). The model is plain rigid parts on pivot Nodes (no skeleton):
##   quadruped: Body (Torso, Neck > Head > EarL/EarR, Tail, LegFL/FR/HL/HR > Knee), chicken: Body (Torso, Neck > Head,
##   WingL/R, Tail, LegL/R > Knee). animate() only touches those pivots; nodes are looked up once in build().
## st keys (all optional): speed (m/s), graze (bool: head down eating / chickens peck, only while standing),
## alarm (0..1: head, ears and tail up, ready to bolt; chickens flap), turn (rad/s: the body leans into it).
## Gaits: cow, donkey, goat walk -> trot -> gallop with speed; camel always paces (both legs of one side together);
## chickens hop-walk with a bobbing head and flap their wings when scared or fast.

const KINDS := ["camel", "donkey", "goat", "chicken", "cow"]
const NVAR := {"camel": 3, "donkey": 3, "goat": 4, "chicken": 4, "cow": 3}
## Whole-animal size change per variant (a little, so a herd isn't clones).
const SIZE := {"camel": [1.0, 0.94, 1.05], "donkey": [1.0, 1.06, 0.94], "goat": [1.0, 0.92, 1.06, 0.97],
	"chicken": [1.0, 1.08, 0.94, 1.02], "cow": [1.0, 0.95, 1.06]}

## Per-kind numbers. ul/ll: upper and lower leg (m), pdy: leg pivot below the body centre, lx/fz/hz: leg pivot
## x and z (front/hind), amp0/amp1: leg swing (rad) at standing / top speed, vmax: top speed, fmax: stride limit (Hz),
## lift: knee fold, walk_v/trot_v/gal_v: speeds where the gait changes. n_*/h_*: neck / head pitch changes for graze,
## alarm and run. t_alarm: tail raise. ear: [tilt, length] is built in, ear_al: ear tilt in alarm.
const SP := {
	"cow": {"ul": 0.40, "ll": 0.40, "pdy": -0.22, "lx": 0.2, "fz": -0.55, "hz": 0.6, "bh": 1.02, "amp0": 0.3, "amp1": 0.55,
		"vmax": 6.0, "fmax": 3.2, "lift": 0.9, "walk_v": 1.3, "trot_v": 3.0, "gal_v": 4.8, "camel": false,
		"n_graze": -1.0, "h_graze": -0.2, "n_alarm": 0.35, "h_alarm": 0.3, "n_run": -0.2, "nod": 0.05,
		"t_rest": 0.0, "t_alarm": 1.1, "r_up": 0.085, "r_lo": 0.05, "hu": 0.28, "hl": -0.56,
		"neck_r": 0.21, "neck_r2": 0.14,
		"neck_at": Vector3(0, 0.12, -0.85), "ear_tilt": 1.3, "tail_len": 0.85},
	"donkey": {"ul": 0.42, "ll": 0.41, "pdy": -0.12, "lx": 0.17, "fz": -0.42, "hz": 0.45, "bh": 0.95, "amp0": 0.3, "amp1": 0.55,
		"vmax": 6.0, "fmax": 3.4, "lift": 0.9, "walk_v": 1.3, "trot_v": 3.0, "gal_v": 4.8, "camel": false,
		"n_graze": -2.0, "h_graze": -0.25, "n_alarm": 0.3, "h_alarm": 0.3, "n_run": -0.3, "nod": 0.05,
		"t_rest": 0.0, "t_alarm": 0.9, "r_up": 0.07, "r_lo": 0.042, "hu": 0.28, "hl": -0.56,
		"neck_r": 0.17, "neck_r2": 0.1, "neck_at": Vector3(0, 0.14, -0.6), "ear_tilt": 0.3, "tail_len": 0.7},
	"goat": {"ul": 0.26, "ll": 0.26, "pdy": -0.06, "lx": 0.1, "fz": -0.24, "hz": 0.28, "bh": 0.58, "amp0": 0.35, "amp1": 0.6,
		"vmax": 6.0, "fmax": 3.8, "lift": 1.0, "walk_v": 1.2, "trot_v": 2.6, "gal_v": 4.2, "camel": false,
		"n_graze": -1.85, "h_graze": -0.2, "n_alarm": 0.3, "h_alarm": 0.35, "n_run": -0.25, "nod": 0.06,
		"t_rest": 0.0, "t_alarm": 0.0, "r_up": 0.045, "r_lo": 0.03, "hu": 0.28, "hl": -0.56,
		"neck_r": 0.09, "neck_r2": 0.055, "neck_at": Vector3(0, 0.1, -0.38), "ear_tilt": 1.2, "tail_len": 0.1},
	"camel": {"ul": 0.6, "ll": 0.58, "pdy": -0.15, "lx": 0.2, "fz": -0.6, "hz": 0.7, "bh": 1.33, "amp0": 0.3, "amp1": 0.5,
		"vmax": 9.0, "fmax": 2.8, "lift": 0.8, "walk_v": 1.3, "trot_v": 3.0, "gal_v": 4.8, "camel": true,
		"n_graze": -2.0, "h_graze": 0.0, "n_alarm": 0.3, "h_alarm": 0.2, "n_run": -0.25, "nod": 0.07,
		"t_rest": 0.0, "t_alarm": 0.5, "r_up": 0.105, "r_lo": 0.065, "hu": 0.1, "hl": -0.2,
		"neck_r": 0.18, "neck_r2": 0.1, "neck_at": Vector3(0, 0.18, -0.98), "ear_tilt": 0.5, "tail_len": 0.5},
}

static var _tpl := {}
static var _mat: StandardMaterial3D


# ================================================================= mesh builder
class MB:
	var P := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	var I := PackedInt32Array()
	var col := Color(0.8, 0.8, 0.8)
	var belly := Color(0, 0, 0, 0)
	var patch := Color(0, 0, 0, 0)
	var stripe := Color(0, 0, 0, 0)
	var stripe_z := 0.0
	var pfreq := 2.0
	var pthr := 0.1
	var jit := 0.035
	var noise := FastNoiseLite.new()

	func _init(sd: int = 1) -> void:
		noise.seed = sd
		noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
		noise.frequency = 1.0

	func vcol(p: Vector3, n: Vector3) -> Color:
		var c: Color = col
		if belly.a > 0.0:
			c = c.lerp(belly, 1.0 - smoothstep(-0.75, -0.1, n.y))
		if patch.a > 0.0:
			var t := smoothstep(pthr - 0.04, pthr + 0.04, noise.get_noise_3d(p.x * pfreq, p.y * pfreq, p.z * pfreq))
			c = c.lerp(patch, t)
		if stripe.a > 0.0:
			var d := absf(p.z - stripe_z)
			var t2 := (1.0 - smoothstep(0.03, 0.07, d)) * smoothstep(-0.1, 0.5, n.y)
			var t3 := smoothstep(0.82, 0.96, n.y) * 0.9
			c = c.lerp(stripe, maxf(t2, t3))
		var j := noise.get_noise_3d(p.x * 17.0 + 3.0, p.y * 17.0, p.z * 17.0) * jit
		return Color(c.r + j, c.g + j, c.b + j)

	func _v(p: Vector3, n: Vector3, colr: Color) -> void:
		P.append(p)
		N.append(n)
		C.append(colr if colr.a > 0.0 else vcol(p, n))

	func _tri(a: int, b: int, c: int) -> void:
		var cr := (P[b] - P[a]).cross(P[c] - P[a])
		var nn := N[a] + N[b] + N[c]
		if cr.dot(nn) > 0.0:
			var t := b
			b = c
			c = t
		I.append(a)
		I.append(b)
		I.append(c)

	## An ellipsoid: centre, radii, euler rotation, optional fixed colour.
	func ell(c: Vector3, r: Vector3, segs: int = 12, rings: int = 7, rot: Vector3 = Vector3.ZERO,
			colr: Color = Color(0, 0, 0, 0)) -> void:
		var bs := Basis.from_euler(rot)
		var base := P.size()
		for i in range(rings + 1):
			var v := PI * float(i) / rings
			var sy := cos(v)
			var ry := sin(v)
			for j in range(segs + 1):
				var u := TAU * float(j) / segs
				var un := Vector3(ry * cos(u), sy, ry * sin(u))
				var p := c + bs * (un * r)
				var n := (bs * (un / r)).normalized()
				_v(p, n, colr)
		for i in range(rings):
			for j in range(segs):
				var a := base + i * (segs + 1) + j
				var b := a + 1
				var c2 := a + segs + 1
				var d := c2 + 1
				if i > 0:
					_tri(a, c2, b)
				if i < rings - 1:
					_tri(b, c2, d)

	## A tapered tube along a path (rx / ry: elliptical radii per point). r = 0 at the end makes a point.
	func path(pts: PackedVector3Array, rx: PackedFloat32Array, ry: PackedFloat32Array, segs: int = 8,
			cap_end: bool = true, cap_start: bool = false, colr: Color = Color(0, 0, 0, 0),
			ref: Vector3 = Vector3.RIGHT) -> void:
		var n := pts.size()
		var base := P.size()
		var u := Vector3.ZERO
		var tans := []
		for i in n:
			var t := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
			tans.append(t)
		var rr := ref
		for i in n:
			var t: Vector3 = tans[i]
			if i == 0:
				if absf(rr.dot(t)) > 0.95:
					rr = Vector3.UP
				u = (rr - t * rr.dot(t)).normalized()
			else:
				u = (u - t * u.dot(t)).normalized()
			var v := t.cross(u)
			for j in range(segs + 1):
				var a := TAU * float(j) / segs
				var d := u * cos(a) + v * sin(a)
				var p := pts[i] + u * (cos(a) * rx[i]) + v * (sin(a) * ry[i])
				_v(p, d, colr)
		for i in range(n - 1):
			for j in range(segs):
				var a := base + i * (segs + 1) + j
				var c2 := a + segs + 1
				_tri(a, c2, a + 1)
				_tri(a + 1, c2, c2 + 1)
		if cap_end:
			var t: Vector3 = tans[n - 1]
			var ci := P.size()
			_v(pts[n - 1], t, colr)
			for j in range(segs):
				var a := base + (n - 1) * (segs + 1) + j
				_tri(ci, a, a + 1)
		if cap_start:
			var t: Vector3 = -(tans[0] as Vector3)
			var ci := P.size()
			_v(pts[0], t, colr)
			for j in range(segs):
				_tri(ci, base + j, base + j + 1)

	## A cone / thin tube between two points.
	func cone(a: Vector3, b: Vector3, r0: float, r1: float, segs: int = 6, colr: Color = Color(0, 0, 0, 0)) -> void:
		path(PackedVector3Array([a, b]), PackedFloat32Array([r0, r1]), PackedFloat32Array([r0, r1]), segs, true, false, colr)

	func make(mat: Material, nm: String) -> MeshInstance3D:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = P
		arrays[Mesh.ARRAY_NORMAL] = N
		arrays[Mesh.ARRAY_COLOR] = C
		arrays[Mesh.ARRAY_INDEX] = I
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.name = nm
		return mi


# ================================================================= API
static func kinds() -> Array:
	return KINDS.duplicate()


static func variants(kind: String) -> int:
	return int(NVAR.get(kind, 1))


static func build(kind: String, variant: int) -> Node3D:
	if not NVAR.has(kind):
		push_error("Animals: unknown kind '%s'" % kind)
		return null
	var v := posmod(variant, int(NVAR[kind]))
	var key := "%s:%d" % [kind, v]
	if not _tpl.has(key):
		var tree := _make(kind, v)
		_own(tree, tree)
		var ps := PackedScene.new()
		var err := ps.pack(tree)
		if err != OK:
			push_error("Animals: could not pack %s (%d)" % [key, err])
		tree.free()
		_tpl[key] = ps
	var m: Node3D = (_tpl[key] as PackedScene).instantiate()
	m.name = kind
	_bind(m, kind)
	return m


static func triangle_count(n: Node) -> int:
	var c := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var me := (n as MeshInstance3D).mesh
		for s in me.get_surface_count():
			c += me.surface_get_array_index_len(s) / 3
	for ch in n.get_children():
		c += triangle_count(ch)
	return c


static func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_own(c, root)


static func _material() -> StandardMaterial3D:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.92
		_mat.metallic_specular = 0.25
		_mat.rim_enabled = true
		_mat.rim = 0.25
		_mat.rim_tint = 0.5
	return _mat


static func _pv(parent: Node3D, nm: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = pos
	parent.add_child(n)
	return n


## Point in head space: d along the muzzle (pitched down by a), side, up.
static func _hp(a: float, d: float, side: float, up: float) -> Vector3:
	return Vector3(side, -sin(a) * d + cos(a) * up, -cos(a) * d - sin(a) * up)


static func _pa(list: Array) -> PackedVector3Array:
	var o := PackedVector3Array()
	for p in list:
		o.append(p as Vector3)
	return o


static func _fa(list: Array) -> PackedFloat32Array:
	var o := PackedFloat32Array()
	for f in list:
		o.append(float(f))
	return o


# ================================================================= palettes
static func _pal(kind: String, v: int) -> Dictionary:
	match kind:
		"cow":
			var hoof := Color(0.16, 0.13, 0.12)
			match v:
				0: return {"base": Color(0.93, 0.92, 0.88), "patch": Color(0.1, 0.1, 0.11), "pthr": 0.06, "pfreq": 1.7,
					"head": Color(0.12, 0.12, 0.13), "muzzle": Color(0.9, 0.62, 0.6), "horn": Color(0.9, 0.86, 0.72),
					"tail": Color(0.93, 0.92, 0.88), "tuft": Color(0.1, 0.1, 0.11), "hoof": hoof, "ear": Color(0.12, 0.12, 0.13)}
				1: return {"base": Color(0.46, 0.27, 0.14), "patch": Color(0.84, 0.74, 0.6), "pthr": 0.3, "pfreq": 1.5,
					"head": Color(0.44, 0.26, 0.13), "muzzle": Color(0.82, 0.65, 0.55), "horn": Color(0.9, 0.86, 0.72),
					"tail": Color(0.4, 0.23, 0.12), "tuft": Color(0.25, 0.14, 0.08), "hoof": hoof, "ear": Color(0.4, 0.23, 0.12)}
			return {"base": Color(0.12, 0.11, 0.11), "patch": Color(0.92, 0.91, 0.87), "pthr": 0.22, "pfreq": 1.9,
				"head": Color(0.12, 0.11, 0.11), "muzzle": Color(0.55, 0.42, 0.4), "horn": Color(0.9, 0.86, 0.72),
				"tail": Color(0.12, 0.11, 0.11), "tuft": Color(0.92, 0.91, 0.87), "hoof": hoof, "ear": Color(0.12, 0.11, 0.11)}
		"donkey":
			var hoof := Color(0.14, 0.12, 0.11)
			match v:
				0: return {"base": Color(0.5, 0.48, 0.46), "belly": Color(0.82, 0.8, 0.76), "muzzle": Color(0.86, 0.83, 0.78),
					"stripe": Color(0.2, 0.18, 0.17), "hoof": hoof, "tail": Color(0.42, 0.4, 0.38), "tuft": Color(0.15, 0.14, 0.13),
					"ear": Color(0.4, 0.38, 0.36), "ear_in": Color(0.85, 0.8, 0.75), "mane": Color(0.18, 0.17, 0.16)}
				1: return {"base": Color(0.44, 0.34, 0.27), "belly": Color(0.76, 0.69, 0.6), "muzzle": Color(0.82, 0.76, 0.66),
					"stripe": Color(0.2, 0.15, 0.12), "hoof": hoof, "tail": Color(0.38, 0.29, 0.23), "tuft": Color(0.14, 0.1, 0.08),
					"ear": Color(0.36, 0.28, 0.22), "ear_in": Color(0.82, 0.72, 0.62), "mane": Color(0.16, 0.12, 0.1)}
			return {"base": Color(0.3, 0.28, 0.28), "belly": Color(0.62, 0.58, 0.54), "muzzle": Color(0.74, 0.7, 0.64),
				"stripe": Color(0.1, 0.1, 0.1), "hoof": hoof, "tail": Color(0.25, 0.23, 0.23), "tuft": Color(0.08, 0.08, 0.08),
				"ear": Color(0.22, 0.21, 0.21), "ear_in": Color(0.7, 0.64, 0.6), "mane": Color(0.09, 0.09, 0.09)}
		"goat":
			var hoof := Color(0.2, 0.17, 0.15)
			var horn := Color(0.62, 0.55, 0.42)
			match v:
				0: return {"base": Color(0.86, 0.85, 0.8), "muzzle": Color(0.9, 0.78, 0.74), "hoof": hoof, "horn": horn,
					"beard": Color(0.88, 0.86, 0.8), "ear": Color(0.9, 0.84, 0.8)}
				1: return {"base": Color(0.5, 0.3, 0.16), "belly": Color(0.7, 0.55, 0.38), "muzzle": Color(0.3, 0.2, 0.15),
					"hoof": hoof, "horn": horn, "beard": Color(0.28, 0.17, 0.1), "ear": Color(0.42, 0.25, 0.13)}
				2: return {"base": Color(0.13, 0.12, 0.12), "muzzle": Color(0.3, 0.26, 0.25), "hoof": hoof, "horn": horn,
					"beard": Color(0.1, 0.09, 0.09), "ear": Color(0.16, 0.14, 0.14)}
			return {"base": Color(0.93, 0.92, 0.88), "patch": Color(0.52, 0.31, 0.16), "pthr": 0.0, "pfreq": 3.2,
				"muzzle": Color(0.88, 0.74, 0.7), "hoof": hoof, "horn": horn, "beard": Color(0.85, 0.82, 0.75), "ear": Color(0.55, 0.34, 0.18)}
		"camel":
			var hoof := Color(0.3, 0.24, 0.2)
			match v:
				0: return {"base": Color(0.72, 0.55, 0.34), "belly": Color(0.8, 0.66, 0.46), "head": Color(0.68, 0.5, 0.3),
					"lip": Color(0.45, 0.33, 0.25), "hoof": hoof, "tuft": Color(0.45, 0.32, 0.2)}
				1: return {"base": Color(0.82, 0.7, 0.5), "belly": Color(0.88, 0.78, 0.6), "head": Color(0.78, 0.64, 0.44),
					"lip": Color(0.5, 0.38, 0.3), "hoof": hoof, "tuft": Color(0.58, 0.45, 0.3)}
			return {"base": Color(0.55, 0.38, 0.22), "belly": Color(0.66, 0.5, 0.32), "head": Color(0.5, 0.34, 0.2),
				"lip": Color(0.35, 0.25, 0.2), "hoof": hoof, "tuft": Color(0.3, 0.2, 0.12)}
		"chicken":
			var shank := Color(0.9, 0.7, 0.2)
			match v:
				0: return {"base": Color(0.9, 0.89, 0.85), "wing": Color(0.84, 0.83, 0.79), "tail": Color(0.88, 0.87, 0.83),
					"beak": Color(0.95, 0.72, 0.2), "red": Color(0.85, 0.12, 0.1), "shank": shank}
				1: return {"base": Color(0.62, 0.38, 0.18), "wing": Color(0.5, 0.29, 0.13), "tail": Color(0.25, 0.17, 0.1),
					"beak": Color(0.9, 0.65, 0.2), "red": Color(0.85, 0.12, 0.1), "shank": shank}
				2: return {"base": Color(0.58, 0.22, 0.1), "wing": Color(0.45, 0.16, 0.07), "tail": Color(0.07, 0.09, 0.08),
					"beak": Color(0.85, 0.62, 0.2), "red": Color(0.9, 0.12, 0.1), "shank": Color(0.85, 0.6, 0.2),
					"neckc": Color(0.8, 0.5, 0.15)}
			return {"base": Color(0.84, 0.77, 0.64), "patch": Color(0.28, 0.23, 0.2), "pthr": 0.05, "pfreq": 34.0,
				"wing": Color(0.5, 0.42, 0.34), "tail": Color(0.2, 0.17, 0.15), "beak": Color(0.8, 0.62, 0.3),
				"red": Color(0.8, 0.12, 0.1), "shank": Color(0.8, 0.65, 0.3)}
	return {}


static func _setup(b: MB, P: Dictionary, base_key: String = "base") -> void:
	b.col = P[base_key]
	if P.has("belly"):
		b.belly = P["belly"]
	if P.has("patch"):
		b.patch = P["patch"]
		b.pthr = float(P.get("pthr", 0.1))
		b.pfreq = float(P.get("pfreq", 2.0))
	if P.has("stripe"):
		b.stripe = P["stripe"]


# ================================================================= building
static func _make(kind: String, v: int) -> Node3D:
	var root := Node3D.new()
	root.name = kind
	var P := _pal(kind, v)
	if kind == "chicken":
		_make_chicken(root, P, v)
	else:
		_make_quad(root, kind, P, v)
	var sz: float = (SIZE[kind] as Array)[v]
	root.scale = Vector3(sz, sz, sz)
	return root


static func _ear(head: Node3D, nm: String, pos: Vector3, side: float, tilt: float, len: float, wid: float, colr: Color,
		inner: Color = Color(0, 0, 0, 0)) -> void:
	var e := _pv(head, nm, pos)
	var b := MB.new(5)
	b.col = colr
	b.ell(Vector3(0, len * 0.5, 0), Vector3(0.016, len * 0.5, wid), 8, 5, Vector3.ZERO, colr)
	if inner.a > 0.0:
		b.ell(Vector3(side * -0.006, len * 0.45, 0.0), Vector3(0.012, len * 0.4, wid * 0.7), 8, 4, Vector3.ZERO, inner)
	e.add_child(b.make(_material(), "M"))
	e.set_meta("tilt", tilt)
	e.set_meta("side", side)
	e.rotation.z = -side * tilt


static func _make_quad(root: Node3D, kind: String, P: Dictionary, v: int) -> void:
	var S: Dictionary = SP[kind]
	var bh: float = S["bh"]
	var body := _pv(root, "Body", Vector3(0, bh, 0))
	var hoof: Color = P["hoof"]
	# ---- torso
	var tb := MB.new(11 + v)
	_setup(tb, P)
	tb.stripe_z = -0.42
	var torso := _pv(body, "Torso", Vector3.ZERO)
	var hump := false
	match kind:
		"cow":
			tb.ell(Vector3(0, -0.02, -0.5), Vector3(0.3, 0.38, 0.48), 16, 10)
			tb.ell(Vector3(0, 0.0, 0.0), Vector3(0.34, 0.4, 0.62), 18, 12)
			tb.ell(Vector3(0, 0.02, 0.52), Vector3(0.31, 0.38, 0.42), 16, 10)
			for sx in [-1.0, 1.0]:
				tb.ell(Vector3(sx * 0.2, 0.3, 0.72), Vector3(0.11, 0.1, 0.14), 8, 5)
			tb.ell(Vector3(0, -0.38, 0.45), Vector3(0.11, 0.09, 0.15), 8, 5, Vector3.ZERO, Color(0.9, 0.65, 0.62))
		"donkey":
			tb.stripe_z = -0.5
			tb.ell(Vector3(0, 0.0, -0.4), Vector3(0.2, 0.33, 0.4), 14, 9)
			tb.ell(Vector3(0, -0.01, 0.0), Vector3(0.23, 0.32, 0.5), 14, 9)
			tb.ell(Vector3(0, 0.0, 0.42), Vector3(0.2, 0.3, 0.34), 14, 9)
		"goat":
			tb.ell(Vector3(0, 0.0, -0.2), Vector3(0.15, 0.2, 0.26), 12, 8)
			tb.ell(Vector3(0, 0.0, 0.0), Vector3(0.17, 0.2, 0.34), 12, 8)
			tb.ell(Vector3(0, 0.01, 0.26), Vector3(0.15, 0.19, 0.22), 12, 8)
		"camel":
			tb.ell(Vector3(0, -0.05, -0.6), Vector3(0.28, 0.4, 0.5), 14, 9)
			tb.ell(Vector3(0, 0.0, 0.0), Vector3(0.3, 0.42, 0.7), 14, 9)
			tb.ell(Vector3(0, 0.0, 0.65), Vector3(0.28, 0.4, 0.45), 14, 9)
			tb.ell(Vector3(0, 0.4, 0.05), Vector3(0.28, 0.3, 0.36), 14, 9, Vector3.ZERO)
			tb.ell(Vector3(0, -0.4, -0.78), Vector3(0.16, 0.08, 0.18), 8, 5, Vector3.ZERO, (P["lip"] as Color).lerp(P["base"], 0.5))
			hump = true
	torso.add_child(tb.make(_material(), "M"))
	# ---- legs
	var names := ["LegFL", "LegFR", "LegHL", "LegHR"]
	var ul: float = S["ul"]
	var ll: float = S["ll"]
	var hu: float = S["hu"]
	var hl: float = S["hl"]
	var leg_h := ul + ll
	var ul_h := (leg_h - ll * cos(hu + hl)) / cos(hu)
	for i in 4:
		var front := i < 2
		var sx := -1.0 if i % 2 == 0 else 1.0
		var pv := _pv(body, names[i], Vector3(sx * float(S["lx"]), float(S["pdy"]), float(S["fz"]) if front else float(S["hz"])))
		var u := ul if front else ul_h
		var r0: float = float(S["r_up"]) * (1.0 if front else 1.12)
		var r1: float = float(S["r_lo"])
		var lb := MB.new(31 + i)
		lb.col = (P["base"] as Color)
		if P.has("belly") and kind != "donkey":
			lb.col = (P["base"] as Color).lerp(P["belly"], 0.35)
		if kind == "cow" and v == 0:
			lb.col = Color(0.88, 0.87, 0.83)
		lb.path(_pa([Vector3.ZERO, Vector3(0, -u * 0.5, 0), Vector3(0, -u, 0)]), _fa([r0, r0 * 0.7, r1 * 1.15]),
			_fa([r0 * 1.05, r0 * 0.75, r1 * 1.15]), 8, false)
		lb.ell(Vector3(0, 0, 0), Vector3(r0 * 1.0, r0 * 1.1, r0 * 1.15), 8, 5)
		pv.add_child(lb.make(_material(), "Upper"))
		var kn := _pv(pv, "Knee", Vector3(0, -u, 0))
		var kb := MB.new(41 + i)
		kb.col = lb.col
		var hf := 0.07 if kind != "camel" else 0.06
		var lo_len := ll - hf
		kb.path(_pa([Vector3.ZERO, Vector3(0, -lo_len * 0.5, 0), Vector3(0, -lo_len, 0)]), _fa([r1 * 1.15, r1 * 0.85, r1]),
			_fa([r1 * 1.15, r1 * 0.85, r1]), 8, false)
		kb.ell(Vector3.ZERO, Vector3(r1 * 1.3, r1 * 1.2, r1 * 1.4), 8, 5)
		if kind == "camel":
			kb.ell(Vector3(0, -lo_len - 0.02, -0.01), Vector3(r1 * 1.8, 0.05, r1 * 2.3), 8, 5, Vector3.ZERO, P["lip"] as Color)
		else:
			kb.path(_pa([Vector3(0, -lo_len, 0), Vector3(0, -ll, -0.005)]), _fa([r1 * 1.05, r1 * 1.35]),
				_fa([r1 * 1.05, r1 * 1.25]), 8, true, false, hoof)
		kn.add_child(kb.make(_material(), "Lower"))
		pv.set_meta("hind", not front)
	# ---- neck and head
	var nat: Vector3 = S["neck_at"]
	var neck := _pv(body, "Neck", nat)
	var npts: PackedVector3Array
	var nr0: float = S["neck_r"]
	var nr1: float = S["neck_r2"]
	match kind:
		"cow":
			npts = _pa([Vector3(0, -0.02, 0.1), Vector3(0, 0.06, -0.2), Vector3(0, 0.12, -0.45), Vector3(0, 0.12, -0.62)])
		"donkey":
			npts = _pa([Vector3(0, -0.08, 0.1), Vector3(0, 0.15, -0.1), Vector3(0, 0.3, -0.2), Vector3(0, 0.42, -0.3)])
		"goat":
			npts = _pa([Vector3(0, -0.05, 0.06), Vector3(0, 0.1, -0.07), Vector3(0, 0.2, -0.15), Vector3(0, 0.26, -0.2)])
		_:
			npts = _pa([Vector3(0, -0.1, 0.12), Vector3(0, 0.12, -0.1), Vector3(0, 0.38, -0.25), Vector3(0, 0.6, -0.3),
				Vector3(0, 0.78, -0.4), Vector3(0, 0.9, -0.58)])
	var nn := npts.size()
	var nrx := PackedFloat32Array()
	var nry := PackedFloat32Array()
	for i in nn:
		var f := float(i) / (nn - 1)
		var rr := lerpf(nr0, nr1, pow(f, 0.8))
		nrx.append(rr * (0.8 if kind != "cow" else 0.95))
		nry.append(rr)
	var nb := MB.new(51 + v)
	_setup(nb, P)
	nb.stripe = Color(0, 0, 0, 0)
	if P.has("head") and kind == "camel":
		nb.col = P["base"]
	nb.path(npts, nrx, nry, 10, false, false)
	if kind == "donkey":
		var mc: Color = P["mane"]
		for i in range(1, nn):
			var p := npts[i]
			nb.cone(p + Vector3(0, nry[i] * 0.9, 0.0), p + Vector3(0, nry[i] + 0.06, 0.04), 0.025, 0.0, 5, mc)
	if kind == "camel":
		var cc: Color = P["tuft"]
		for i in range(2, nn - 1):
			var p := npts[i]
			nb.cone(p + Vector3(0, -nry[i] * 0.8, 0.0), p + Vector3(0, -nry[i] - 0.08, 0.05), 0.03, 0.0, 5, cc)
	neck.add_child(nb.make(_material(), "M"))
	var head := _pv(neck, "Head", npts[nn - 1])
	_make_head(head, kind, P, v)
	# ---- tail
	var tl: float = S["tail_len"]
	var tail := _pv(body, "Tail", Vector3(0, 0.22 if kind != "goat" else 0.15, 0.88 if kind == "cow" else (0.74 if kind == "camel" else (0.78 if kind == "donkey" else 0.46))))
	var tb2 := MB.new(61)
	var tcol: Color = P.get("tail", P["base"])
	tb2.col = tcol
	if kind == "goat":
		tb2.cone(Vector3(0, -0.02, 0.0), Vector3(0, 0.1, 0.07), 0.035, 0.012, 6, tcol)
	else:
		var tpts := _pa([Vector3.ZERO, Vector3(0, -tl * 0.33, 0.04), Vector3(0, -tl * 0.66, 0.05), Vector3(0, -tl, 0.04)])
		tb2.path(tpts, _fa([0.035, 0.025, 0.02, 0.016]), _fa([0.035, 0.025, 0.02, 0.016]), 6, true, false, tcol)
		var tuft: Color = P.get("tuft", tcol)
		tb2.ell(Vector3(0, -tl - 0.05, 0.04), Vector3(0.05, 0.1 if kind != "camel" else 0.07, 0.05), 8, 5, Vector3.ZERO, tuft)
	tail.add_child(tb2.make(_material(), "M"))


static func _make_head(head: Node3D, kind: String, P: Dictionary, v: int) -> void:
	var hb := MB.new(71 + v)
	var eye := Color(0.04, 0.03, 0.03)
	var a := 0.6
	var hcol: Color = P.get("head", P["base"])
	hb.col = hcol
	if P.has("belly") and kind != "cow":
		hb.belly = P["belly"]
	if P.has("patch") and kind == "goat":
		hb.patch = P["patch"]
		hb.pthr = float(P["pthr"])
		hb.pfreq = float(P["pfreq"]) * 2.0
	match kind:
		"cow":
			a = 0.75
			var mz: Color = P["muzzle"]
			hb.ell(_hp(a, 0.1, 0, 0), Vector3(0.14, 0.15, 0.21), 14, 9, Vector3(-a, 0, 0))
			hb.ell(_hp(a, 0.33, 0, -0.02), Vector3(0.105, 0.095, 0.12), 12, 8, Vector3(-a, 0, 0), mz)
			for sx in [-1.0, 1.0]:
				hb.ell(_hp(a, 0.12, sx * 0.125, 0.06), Vector3(0.024, 0.024, 0.024), 6, 4, Vector3.ZERO, eye)
				hb.ell(_hp(a, 0.44, sx * 0.04, 0.0), Vector3(0.016, 0.014, 0.014), 6, 4, Vector3.ZERO, Color(0.3, 0.18, 0.17))
				var hc: Color = P["horn"]
				var p0 := _hp(a, 0.03, sx * 0.1, 0.13)
				hb.path(_pa([p0, p0 + Vector3(sx * 0.06, 0.05, 0.0), p0 + Vector3(sx * 0.1, 0.12, -0.03)]),
					_fa([0.03, 0.022, 0.008]), _fa([0.03, 0.022, 0.008]), 6, true, false, hc)
			_ear(head, "EarL", _hp(a, 0.0, -0.13, 0.1), -1.0, float(SP["cow"]["ear_tilt"]), 0.12, 0.05, P["ear"])
			_ear(head, "EarR", _hp(a, 0.0, 0.13, 0.1), 1.0, float(SP["cow"]["ear_tilt"]), 0.12, 0.05, P["ear"])
		"donkey":
			a = 0.55
			var mz: Color = P["muzzle"]
			hb.ell(_hp(a, 0.1, 0, 0), Vector3(0.1, 0.13, 0.2), 12, 8, Vector3(-a, 0, 0))
			hb.ell(_hp(a, 0.34, 0, -0.01), Vector3(0.078, 0.082, 0.17), 12, 8, Vector3(-a, 0, 0))
			hb.ell(_hp(a, 0.47, 0, -0.01), Vector3(0.07, 0.07, 0.07), 10, 6, Vector3(-a, 0, 0), mz)
			for sx in [-1.0, 1.0]:
				hb.ell(_hp(a, 0.13, sx * 0.095, 0.05), Vector3(0.022, 0.022, 0.022), 6, 4, Vector3.ZERO, eye)
			var pe: Color = P["ear"]
			var pin: Color = P["ear_in"]
			_ear(head, "EarL", _hp(a, 0.0, -0.065, 0.12), -1.0, float(SP["donkey"]["ear_tilt"]), 0.3, 0.05, pe, pin)
			_ear(head, "EarR", _hp(a, 0.0, 0.065, 0.12), 1.0, float(SP["donkey"]["ear_tilt"]), 0.3, 0.05, pe, pin)
		"goat":
			a = 0.6
			var mz: Color = P["muzzle"]
			hb.ell(_hp(a, 0.07, 0, 0), Vector3(0.06, 0.07, 0.1), 10, 7, Vector3(-a, 0, 0))
			hb.ell(_hp(a, 0.19, 0, -0.01), Vector3(0.042, 0.045, 0.075), 10, 7, Vector3(-a, 0, 0), mz)
			hb.cone(_hp(a, 0.19, 0, -0.04), _hp(a, 0.17, 0, -0.17), 0.02, 0.0, 5, P["beard"] as Color)
			for sx in [-1.0, 1.0]:
				hb.ell(_hp(a, 0.07, sx * 0.055, 0.03), Vector3(0.014, 0.014, 0.014), 6, 4, Vector3.ZERO, eye)
				var p0 := _hp(a, 0.02, sx * 0.035, 0.07)
				hb.path(_pa([p0, p0 + Vector3(sx * 0.02, 0.08, 0.05), p0 + Vector3(sx * 0.035, 0.14, 0.14)]),
					_fa([0.018, 0.014, 0.004]), _fa([0.018, 0.014, 0.004]), 5, true, false, P["horn"] as Color)
			_ear(head, "EarL", _hp(a, 0.0, -0.065, 0.04), -1.0, float(SP["goat"]["ear_tilt"]), 0.1, 0.03, P["ear"])
			_ear(head, "EarR", _hp(a, 0.0, 0.065, 0.04), 1.0, float(SP["goat"]["ear_tilt"]), 0.1, 0.03, P["ear"])
		_:
			a = 0.5
			var lip: Color = P["lip"]
			hb.ell(_hp(a, 0.1, 0, 0), Vector3(0.1, 0.12, 0.18), 12, 8, Vector3(-a, 0, 0))
			hb.ell(_hp(a, 0.3, 0, -0.02), Vector3(0.078, 0.088, 0.15), 12, 8, Vector3(-a, 0, 0))
			hb.ell(_hp(a, 0.42, 0, -0.05), Vector3(0.07, 0.05, 0.07), 8, 5, Vector3(-a, 0, 0), lip)
			for sx in [-1.0, 1.0]:
				hb.ell(_hp(a, 0.12, sx * 0.09, 0.05), Vector3(0.026, 0.024, 0.026), 6, 4, Vector3.ZERO, eye)
				hb.ell(_hp(a, 0.12, sx * 0.09, 0.075), Vector3(0.032, 0.014, 0.034), 6, 4, Vector3.ZERO, (hcol as Color).darkened(0.1))
			_ear(head, "EarL", _hp(a, 0.0, -0.075, 0.1), -1.0, float(SP["camel"]["ear_tilt"]), 0.09, 0.035, hcol)
			_ear(head, "EarR", _hp(a, 0.0, 0.075, 0.1), 1.0, float(SP["camel"]["ear_tilt"]), 0.09, 0.035, hcol)
	head.add_child(hb.make(_material(), "M"))


static func _make_chicken(root: Node3D, P: Dictionary, v: int) -> void:
	var body := _pv(root, "Body", Vector3(0, 0.2, 0))
	var tb := MB.new(81 + v)
	_setup(tb, P)
	var torso := _pv(body, "Torso", Vector3.ZERO)
	tb.ell(Vector3(0, 0, 0.02), Vector3(0.1, 0.1, 0.15), 12, 8, Vector3(0.15, 0, 0))
	tb.ell(Vector3(0, 0.03, -0.09), Vector3(0.085, 0.095, 0.09), 10, 7)
	tb.ell(Vector3(0, 0.02, 0.1), Vector3(0.08, 0.085, 0.1), 10, 7)
	torso.add_child(tb.make(_material(), "M"))
	# wings
	for sx in [-1.0, 1.0]:
		var w := _pv(body, "WingL" if sx < 0 else "WingR", Vector3(sx * 0.085, 0.08, -0.03))
		var wb := MB.new(91)
		var wc: Color = P["wing"]
		wb.col = wc
		wb.ell(Vector3(sx * 0.1, 0, 0.03), Vector3(0.11, 0.012, 0.075), 10, 5, Vector3(0, 0, 0), wc)
		wb.ell(Vector3(sx * 0.17, 0, 0.05), Vector3(0.06, 0.01, 0.045), 8, 4, Vector3(0, 0, 0), (wc as Color).darkened(0.12))
		w.add_child(wb.make(_material(), "M"))
		w.rotation.z = -sx * 1.3
	# tail
	var tail := _pv(body, "Tail", Vector3(0, 0.04, 0.12))
	var tlb := MB.new(95)
	var tc: Color = P["tail"]
	tlb.col = tc
	for z in [-0.45, 0.0, 0.45]:
		tlb.ell(Vector3(sin(z) * 0.07, 0.07, 0.05 + absf(z) * 0.02), Vector3(0.014, 0.1, 0.035), 6, 4, Vector3(0.55, 0, -z), tc)
	tail.add_child(tlb.make(_material(), "M"))
	# neck and head
	var neck := _pv(body, "Neck", Vector3(0, 0.07, -0.11))
	var nb := MB.new(97)
	_setup(nb, P)
	if P.has("neckc"):
		nb.col = P["neckc"]
	nb.path(_pa([Vector3(0, -0.02, 0.03), Vector3(0, 0.05, -0.01), Vector3(0, 0.12, -0.025)]), _fa([0.055, 0.04, 0.026]),
		_fa([0.055, 0.04, 0.026]), 8, false)
	neck.add_child(nb.make(_material(), "M"))
	var head := _pv(neck, "Head", Vector3(0, 0.13, -0.03))
	var hb := MB.new(99)
	hb.col = P["base"]
	if P.has("neckc"):
		hb.col = P["neckc"]
	var red: Color = P["red"]
	var beak: Color = P["beak"]
	hb.ell(Vector3(0, 0.0, -0.01), Vector3(0.031, 0.036, 0.043), 10, 7)
	hb.cone(Vector3(0, -0.003, -0.045), Vector3(0, -0.012, -0.095), 0.016, 0.0, 6, beak)
	for sx in [-1.0, 1.0]:
		hb.ell(Vector3(sx * 0.028, 0.008, -0.022), Vector3(0.009, 0.009, 0.009), 6, 4, Vector3.ZERO, Color(0.05, 0.03, 0.02))
	for k in 3:
		hb.ell(Vector3(0, 0.04 + (0.012 if k == 1 else 0.0), -0.03 + k * 0.022), Vector3(0.008, 0.02 + (0.008 if k == 1 else 0.0), 0.013), 6, 4, Vector3.ZERO, red)
	hb.ell(Vector3(0, -0.04, -0.05), Vector3(0.011, 0.022, 0.011), 6, 4, Vector3.ZERO, red)
	head.add_child(hb.make(_material(), "M"))
	# legs
	for sx in [-1.0, 1.0]:
		var pv := _pv(body, "LegL" if sx < 0 else "LegR", Vector3(sx * 0.05, -0.05, 0.01))
		var lb := MB.new(101)
		lb.col = P["base"]
		lb.ell(Vector3(0, -0.02, 0), Vector3(0.04, 0.055, 0.05), 8, 5)
		pv.add_child(lb.make(_material(), "Upper"))
		var kn := _pv(pv, "Knee", Vector3(0, -0.07, 0))
		var kb := MB.new(103)
		var sh: Color = P["shank"]
		kb.col = sh
		kb.cone(Vector3.ZERO, Vector3(0, -0.075, 0), 0.011, 0.009, 5, sh)
		for ang in [-0.45, 0.0, 0.45]:
			kb.cone(Vector3(0, -0.075, 0), Vector3(sin(ang) * 0.03, -0.083, -0.04), 0.007, 0.004, 4, sh)
		kb.cone(Vector3(0, -0.075, 0), Vector3(0, -0.082, 0.03), 0.006, 0.004, 4, sh)
		kn.add_child(kb.make(_material(), "Lower"))


# ================================================================= animation
static func _bind(m: Node3D, kind: String) -> void:
	var a := {"kind": kind, "t": randf() * 20.0, "seed": randf() * 6.28, "ph": randf(), "mw": 0.0, "gz": 0.0, "al": 0.0,
		"g": 0.0, "run": 0.0, "lean": 0.0, "look": 0.0, "fl": 0.0}
	var body := m.get_node("Body") as Node3D
	a["body"] = body
	a["body0"] = body.position
	a["torso"] = body.get_node("Torso")
	a["neck"] = body.get_node("Neck")
	a["head"] = body.get_node("Neck/Head")
	a["tail"] = body.get_node("Tail")
	if kind == "chicken":
		a["chicken"] = true
		a["neck0"] = (a["neck"] as Node3D).position
		a["wl"] = body.get_node("WingL")
		a["wr"] = body.get_node("WingR")
		var legs := []
		for nm in ["LegL", "LegR"]:
			var up := body.get_node(nm) as Node3D
			legs.append([up, up.get_node("Knee")])
		a["legs"] = legs
	else:
		a["chicken"] = false
		a["sp"] = SP[kind]
		var S: Dictionary = SP[kind]
		a["L"] = float(S["ul"]) + float(S["ll"])
		var legs := []
		for nm in ["LegFL", "LegFR", "LegHL", "LegHR"]:
			var up := body.get_node(nm) as Node3D
			legs.append([up, up.get_node("Knee")])
		a["legs"] = legs
		a["earL"] = body.get_node("Neck/Head/EarL")
		a["earR"] = body.get_node("Neck/Head/EarR")
	m.set_meta("an", a)


const OFF_WALK := [0.25, 0.75, 0.0, 0.5]
const OFF_TROT := [0.0, 0.5, 0.5, 0.0]
const OFF_GAL := [0.0, 0.08, 0.5, 0.58]
const OFF_PACE := [0.0, 0.5, 0.0, 0.5]


static func animate(model: Node3D, st: Dictionary, dt: float) -> void:
	if model == null or not model.has_meta("an"):
		return
	var a: Dictionary = model.get_meta("an")
	dt = clampf(dt, 0.0, 0.1)
	if bool(a["chicken"]):
		_anim_chicken(a, st, dt)
	else:
		_anim_quad(a, st, dt)


static func _anim_quad(a: Dictionary, st: Dictionary, dt: float) -> void:
	var S: Dictionary = a["sp"]
	var sp := absf(float(st.get("speed", 0.0)))
	var turn := float(st.get("turn", 0.0))
	var alarm := clampf(float(st.get("alarm", 0.0)), 0.0, 1.0)
	var graze := bool(st.get("graze", false)) and sp < 0.3
	var sd: float = a["seed"]
	var t: float = a["t"] + dt
	a["t"] = t
	var k := 1.0 - exp(-dt * 6.0)
	var mw: float = lerpf(float(a["mw"]), clampf(sp / 0.6, 0.0, 1.0), k)
	var gz: float = lerpf(float(a["gz"]), float(st.get("graze_to", 1.0)) if graze else 0.0, 1.0 - exp(-dt * 2.5))
	var al: float = lerpf(float(a["al"]), alarm, 1.0 - exp(-dt * 7.0))
	var run: float = lerpf(float(a["run"]), clampf(sp / float(S["vmax"]), 0.0, 1.0), k)
	var lean: float = lerpf(float(a["lean"]), clampf(turn * sp * 0.02, -0.15, 0.15), k)
	a["mw"] = mw
	a["gz"] = gz
	a["al"] = al
	a["run"] = run
	a["lean"] = lean
	# gait: g 0 walk, 1 trot, 2 gallop (camels always pace)
	var is_camel: bool = S["camel"]
	var g_t := 0.0
	if not is_camel:
		g_t = clampf((sp - float(S["walk_v"])) / (float(S["trot_v"]) - float(S["walk_v"])), 0.0, 1.0) \
			+ clampf((sp - float(S["trot_v"])) / (float(S["gal_v"]) - float(S["trot_v"])), 0.0, 1.0)
	var g: float = lerpf(float(a["g"]), g_t, 1.0 - exp(-dt * 4.0))
	a["g"] = g
	var amp := lerpf(float(S["amp0"]), float(S["amp1"]), run)
	var L: float = a["L"]
	var f := clampf(sp / (4.0 * L * sin(amp)), 0.0, float(S["fmax"]))
	var ph: float = fposmod(float(a["ph"]) + f * dt, 1.0)
	a["ph"] = ph
	var legs: Array = a["legs"]
	var lift_k: float = S["lift"]
	var c0 := 0.0
	for i in 4:
		var o: float
		if is_camel:
			o = OFF_PACE[i]
		elif g <= 1.0:
			o = lerpf(OFF_WALK[i], OFF_TROT[i], g)
		else:
			o = lerpf(OFF_TROT[i], OFF_GAL[i], g - 1.0)
		var c := TAU * (ph + o)
		if i == 0:
			c0 = c
		var hind := i >= 2
		var r_up: float = float(S["hu"]) if hind else 0.0
		var r_lo: float = float(S["hl"]) if hind else 0.0
		var swing := mw * amp
		var lift := maxf(0.0, cos(c))
		var upn: Node3D = (legs[i] as Array)[0]
		var kn: Node3D = (legs[i] as Array)[1]
		# rest pose blends into stiff alarm stance a little
		upn.rotation.x = r_up + swing * sin(c)
		kn.rotation.x = r_lo - mw * lift_k * lift * (0.6 + 0.4 * run)
		# front legs fold their knees forward-ish less: keep feet from dragging
		if graze and not hind and i == 0:
			upn.rotation.x += 0.0
	# body
	var body: Node3D = a["body"]
	var b0: Vector3 = a["body0"]
	var bob := L * (1.0 - cos(amp)) * 0.9 * mw
	body.position = b0 + Vector3(0, -bob * 0.5 * (1.0 - cos(2.0 * c0)) - 0.03 * al - 0.015 * gz, 0)
	var g2 := clampf(g - 1.0, 0.0, 1.0)
	var pitch := 0.07 * sin(c0 + 0.6) * g2 * mw + 0.04 * al - 0.02 * run
	var roll := lean
	if is_camel:
		roll += 0.05 * sin(c0) * mw
	else:
		roll += 0.015 * sin(c0) * mw
	body.rotation = Vector3(pitch, 0.0, roll)
	var torso: Node3D = a["torso"]
	var br := 1.0 + 0.012 * sin(t * 1.9 + sd)
	torso.scale = Vector3(br, br, 1.0)
	# neck and head
	var nod := 0.06 * sin(2.0 * c0 + 0.8) * mw
	var idle := 1.0 - maxf(maxf(mw, al), gz)
	var lk := sin(t * 0.45 + sd * 3.0) * 0.45 * idle + sin(t * 0.17 + sd) * 0.15 * idle
	var neck: Node3D = a["neck"]
	var head: Node3D = a["head"]
	var chew := sin(t * 9.0 + sd) * 0.05 * gz
	var rock := 0.0
	if gz > 0.2:
		rock = 0.04 * sin(t * 1.2 + sd * 2.0) * gz
	neck.rotation = Vector3(nod + al * float(S["n_alarm"]) + gz * float(S["n_graze"]) + run * float(S["n_run"]) + 0.015 * sin(t * 0.8 + sd) + rock,
		lk + clampf(turn * 0.12, -0.3, 0.3), 0.0)
	head.rotation = Vector3(-nod * 0.8 + al * float(S["h_alarm"]) + gz * float(S["h_graze"]) + chew - run * 0.1, lk * 0.4, 0.0)
	# ears
	var ear_flick := sin(t * 2.3 + sd * 5.0)
	var flick_on := smoothstep(0.85, 1.0, sin(t * 0.7 + sd * 2.0))
	for side in [-1.0, 1.0]:
		var e: Node3D = a["earL"] if side < 0 else a["earR"]
		var tilt: float = e.get_meta("tilt")
		var up_t := tilt * (1.0 - 0.55 * al) - 0.2 * run * 0.5
		e.rotation.z = -side * (up_t + 0.12 * flick_on * ear_flick * (1.0 - al))
		e.rotation.x = -0.45 * al + 0.35 * run + 0.1 * sin(t * 1.7 + sd + side) * (1.0 - al)
	# tail
	var tail: Node3D = a["tail"]
	var tr: float = S["t_rest"]
	var ta: float = S["t_alarm"]
	tail.rotation = Vector3(tr - ta * (al * 0.7 + run * 0.5), 0.0, 0.3 * sin(t * (3.0 + 5.0 * mw) + sd) * (0.4 + 0.6 * mw))


static func _anim_chicken(a: Dictionary, st: Dictionary, dt: float) -> void:
	var sp := absf(float(st.get("speed", 0.0)))
	var turn := float(st.get("turn", 0.0))
	var alarm := clampf(float(st.get("alarm", 0.0)), 0.0, 1.0)
	var graze := bool(st.get("graze", false)) and sp < 0.3
	var sd: float = a["seed"]
	var t: float = a["t"] + dt
	a["t"] = t
	var k := 1.0 - exp(-dt * 8.0)
	var mw: float = lerpf(float(a["mw"]), clampf(sp / 0.5, 0.0, 1.0), k)
	var gz: float = lerpf(float(a["gz"]), float(st.get("graze_to", 1.0)) if graze else 0.0, 1.0 - exp(-dt * 4.0))
	var al: float = lerpf(float(a["al"]), alarm, 1.0 - exp(-dt * 8.0))
	var run: float = lerpf(float(a["run"]), clampf(sp / 4.0, 0.0, 1.0), k)
	var lean: float = lerpf(float(a["lean"]), clampf(turn * sp * 0.04, -0.25, 0.25), k)
	a["mw"] = mw
	a["gz"] = gz
	a["al"] = al
	a["run"] = run
	a["lean"] = lean
	var amp := lerpf(0.5, 0.85, run)
	var f := clampf(sp / (4.0 * 0.15 * sin(amp)), 0.0, 8.5)
	var ph: float = fposmod(float(a["ph"]) + f * dt, 1.0)
	a["ph"] = ph
	var legs: Array = a["legs"]
	var c0 := TAU * ph
	for i in 2:
		var c := c0 + PI * float(i)
		var upn: Node3D = (legs[i] as Array)[0]
		var kn: Node3D = (legs[i] as Array)[1]
		upn.rotation.x = mw * amp * sin(c) - 0.1 * (1.0 - mw)
		kn.rotation.x = -mw * (0.9 + 0.5 * run) * maxf(0.0, cos(c)) + 0.2 * (1.0 - mw)
	var body: Node3D = a["body"]
	var b0: Vector3 = a["body0"]
	var hop := absf(sin(c0)) * (0.012 + 0.03 * run) * mw
	body.position = b0 + Vector3(0, hop - 0.012 * gz, 0)
	# peck pulses
	var pk := pow(maxf(0.0, sin(t * 6.5 + sd)), 3.0) * gz
	var peck_gap := smoothstep(-0.2, 0.3, sin(t * 0.9 + sd * 2.0))
	pk *= peck_gap
	body.rotation = Vector3(-0.2 * run - 0.42 * gz - 0.25 * pk + 0.12 * al, 0.0, lean + 0.04 * sin(c0) * mw)
	# head bob: the head thrusts forward and holds while the body moves
	var neck: Node3D = a["neck"]
	var n0: Vector3 = a["neck0"]
	var thrust := 0.03 * sin(c0 + 0.7) * mw
	neck.position = n0 + Vector3(0, 0.012 * al, thrust)
	var idle := 1.0 - maxf(maxf(mw, al), gz)
	var lk := sin(t * 1.1 + sd * 3.0) * 0.6 * idle * (0.5 + 0.5 * sin(t * 0.37 + sd))
	neck.rotation = Vector3(0.45 * al - 0.15 * gz - 0.5 * pk + 0.04 * sin(t * 2.0 + sd) * idle, lk + clampf(turn * 0.1, -0.3, 0.3), 0.0)
	(a["head"] as Node3D).rotation = Vector3(-0.4 * gz + 0.2 * al - 0.1 * pk, 0.0, 0.0)
	# wings: folded, flutter, flap when scared or sprinting
	var fa := clampf(al * 0.9 + clampf((sp - 2.5) / 1.5, 0.0, 1.0) * 0.85, 0.0, 1.0)
	var flap := sin(t * 30.0 + sd) * 0.5 + 0.5
	for side in [-1.0, 1.0]:
		var w: Node3D = a["wl"] if side < 0 else a["wr"]
		var ang := 1.3 - fa * (1.2 + 0.7 * flap) + 0.05 * sin(t * 3.0 + sd) * (1.0 - fa)
		w.rotation = Vector3(0.0, 0.0, -side * ang)
	var tail: Node3D = a["tail"]
	tail.rotation = Vector3(-0.25 * al - 0.2 * run + 0.05 * sin(t * 2.0 + sd), 0.0, 0.08 * sin(t * 4.0 + sd) * mw)
