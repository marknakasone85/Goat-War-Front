extends RefCounted
## Trees, bushes and grass clumps, built in code: bark tubes plus alpha-scissor leaf cards whose leaf, needle
## and frond textures are painted here pixel by pixel. Used by props.gd (reach everything through props.gd).
## Meshes have two surfaces (bark, leaves) with shared materials, origin at the trunk's foot, facing doesn't matter.
## Wind sway lives in the shaders (foliage_*.gdshader): UV2.x = sway weight (grows with height), UV2.y = flutter.

const Look := preload("res://scripts/battle/look.gd")
const LEAF_SHADER := preload("res://shaders/foliage_leaves.gdshader")
const BARK_SHADER := preload("res://shaders/foliage_bark.gdshader")
const GRASS_SHADER := preload("res://shaders/foliage_grass.gdshader")

static var _tex := {}
static var _mats := {}
static var _meshes := {}
static var card_scale := 1.0     # share of leaf cards to build (testing / tuning)


# ================================================================ mesh building
class MB:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var t := PackedFloat32Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c := PackedColorArray()
	var i := PackedInt32Array()
	var custom := PackedFloat32Array()
	var use_custom := false
	var cc := Vector4.ZERO      # CUSTOM0 for the next vertices: the card's centre and its LOD rank

	func add(p: Vector3, nn: Vector3, tex: Vector2, tex2: Vector2, col: Color, tan: Vector3 = Vector3.RIGHT) -> int:
		if use_custom:
			custom.append_array([cc.x, cc.y, cc.z, cc.w])
		v.append(p)
		n.append(nn)
		uv.append(tex)
		uv2.append(tex2)
		c.append(col)
		t.append(tan.x)
		t.append(tan.y)
		t.append(tan.z)
		t.append(1.0)
		return v.size() - 1

	## A triangle whose front faces the way its vertex normals point.
	func tri(a: int, b: int, d: int) -> void:
		var g := (v[d] - v[a]).cross(v[b] - v[a])
		if g.dot(n[a] + n[b] + n[d]) < 0.0:
			i.append_array([a, d, b])
		else:
			i.append_array([a, b, d])

	func raw_tri(a: int, b: int, d: int) -> void:
		i.append_array([a, b, d])

	func tris() -> int:
		return i.size() / 3

	func arrays() -> Array:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_TANGENT] = t
		arr[Mesh.ARRAY_TEX_UV] = uv
		arr[Mesh.ARRAY_TEX_UV2] = uv2
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_INDEX] = i
		if use_custom:
			arr[Mesh.ARRAY_CUSTOM0] = custom
		return arr

	func flags() -> int:
		return (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) if use_custom else 0


static func _leaf_mb() -> MB:
	var m := MB.new()
	m.use_custom = true
	return m


static func sway(y: float, h: float) -> float:
	var k := clampf(y / maxf(h, 0.1), 0.0, 1.0)
	return k * k


## A tapered tube along a path (trunks and branches). UV.x wraps round `u_rep` whole times, UV.y = metres along.
static func tube(m: MB, pts: Array, radii: Array, sides: int, tree_h: float, u_rep: float = 1.0, v0: float = 0.0, ao0: float = 1.0) -> void:
	var count := pts.size()
	var base := m.v.size()
	var nref := Vector3.ZERO
	var acc := v0
	for k in count:
		var tg: Vector3
		if k == 0:
			tg = (pts[1] - pts[0]).normalized()
		elif k == count - 1:
			tg = (pts[k] - pts[k - 1]).normalized()
		else:
			tg = (pts[k + 1] - pts[k - 1]).normalized()
		if k == 0:
			nref = tg.cross(Vector3.UP if absf(tg.y) < 0.95 else Vector3.RIGHT).normalized()
		else:
			nref = (nref - tg * nref.dot(tg)).normalized()
			acc += (pts[k] as Vector3).distance_to(pts[k - 1])
		var bn := tg.cross(nref)
		var r: float = radii[k]
		var ao := lerpf(ao0, 1.0, float(k) / maxf(count - 1, 1))
		for s in sides + 1:
			var a := float(s) / sides * TAU
			var dir := nref * cos(a) + bn * sin(a)
			var p: Vector3 = pts[k] + dir * r
			var td := -nref * sin(a) + bn * cos(a)
			m.add(p, dir, Vector2(float(s) / sides * u_rep, acc), Vector2(sway(p.y, tree_h), 0.0), Color(ao, 0.5, 0.0, 1.0), td)
	for k in count - 1:
		for s in sides:
			var a := base + k * (sides + 1) + s
			m.tri(a, a + 1, a + sides + 1)
			m.tri(a + 1, a + sides + 2, a + sides + 1)


## One leaf card: a quad around `c` (half-extents `rt` and `up`), normals bent out of the crown.
static func card(m: MB, c: Vector3, rt: Vector3, up: Vector3, crown: Vector3, tree_h: float, ao: float, bright: float,
		uvr: Rect2 = Rect2(0, 0, 1, 1), radial_mix: float = 0.7, flutter: float = 1.0, dry: float = 0.0) -> void:
	var fn := rt.cross(up).normalized()
	if m.use_custom:
		m.cc = Vector4(c.x, c.y, c.z, clampf((1.0 - ao) * 0.75 + bright * 0.3, 0.02, 1.0))
	var corners := [c - rt + up, c + rt + up, c + rt - up, c - rt - up]
	var uvs := [uvr.position, Vector2(uvr.end.x, uvr.position.y), uvr.end, Vector2(uvr.position.x, uvr.end.y)]
	var ids := []
	for k in 4:
		var p: Vector3 = corners[k]
		var rad := p - crown
		rad = rad.normalized() if rad.length() > 0.01 else Vector3.UP
		var f := fn if fn.dot(rad) >= 0.0 else -fn
		var nn := (f * (1.0 - radial_mix) + rad * radial_mix).normalized()
		var fl := flutter * (1.0 if k < 2 else 0.45)
		ids.append(m.add(p, nn, uvs[k], Vector2(sway(p.y, tree_h), fl), Color(ao, bright, absf(fn.y), 1.0 - dry)))
	m.raw_tri(ids[0], ids[1], ids[2])
	m.raw_tri(ids[0], ids[2], ids[3])


## The far-away stand-in: one quad (in the XY plane, centre `c`, size w x h) that the leaf shader turns to face
## the camera and shows only beyond imp_near (CUSTOM0.w = -1 marks it).
static func impostor(m: MB, c: Vector3, w: float, h: float, tree_h: float, uvr: Rect2 = Rect2(0, 0, 1, 1)) -> void:
	m.cc = Vector4(c.x, c.y, c.z, -1.0)
	var corners := [Vector3(-w * 0.5, h * 0.5, 0), Vector3(w * 0.5, h * 0.5, 0), Vector3(w * 0.5, -h * 0.5, 0), Vector3(-w * 0.5, -h * 0.5, 0)]
	var uvs := [uvr.position, Vector2(uvr.end.x, uvr.position.y), uvr.end, Vector2(uvr.position.x, uvr.end.y)]
	var ids := []
	for k in 4:
		var p: Vector3 = c + (corners[k] as Vector3)
		ids.append(m.add(p, Vector3(0, 1, 0), uvs[k], Vector2(sway(p.y, tree_h) * 0.5, 0.0), Color(1.0, 0.65, 0.72, 1.0)))
	m.raw_tri(ids[0], ids[1], ids[2])
	m.raw_tri(ids[0], ids[2], ids[3])


## A bendy strip (fronds, big leaves, conifer branches): along `path`, `side` vectors give the half-width at
## each point, `lift` raises the edges (V-fold; negative droops them). UV.x 0..1 across, UV.y 1 (base) .. 0 (tip).
static func strip(m: MB, path: Array, sides: Array, lift: Array, crown: Vector3, tree_h: float, ao: float, bright: float,
		nrm_up: float = 0.6, dry: float = 0.0, u0: float = 0.0, u1: float = 1.0, rank: float = -1.0) -> void:
	var count := path.size()
	var base := m.v.size()
	if m.use_custom:
		var midp: Vector3 = (path[count / 2] as Vector3)
		var r := rank if rank >= 0.0 else (1.0 - ao) * 0.75 + bright * 0.3
		m.cc = Vector4(midp.x, midp.y, midp.z, clampf(r, 0.02, 1.0))
	for k in count:
		var p: Vector3 = path[k]
		var sd: Vector3 = sides[k]
		var dir: Vector3
		if k < count - 1:
			dir = (path[k + 1] - p).normalized()
		else:
			dir = (p - path[k - 1]).normalized()
		var pn := sd.cross(dir).normalized()
		if pn.y < 0.0:
			pn = -pn
		var vv := 1.0 - float(k) / (count - 1)
		var rad := (p - crown)
		rad = rad.normalized() if rad.length() > 0.01 else Vector3.UP
		var nn := (pn * nrm_up + rad * (1.0 - nrm_up)).normalized()
		var lf: float = lift[k]
		var fl := 0.3 + 0.7 * (1.0 - vv)
		var ak := lerpf(ao, 1.0, 1.0 - vv)
		m.add(p - sd + pn * lf, nn, Vector2(u0, vv), Vector2(sway((p - sd).y, tree_h), fl), Color(ak, bright, absf(pn.y), 1.0 - dry))
		m.add(p, nn, Vector2((u0 + u1) * 0.5, vv), Vector2(sway(p.y, tree_h), fl * 0.6), Color(ak, bright, absf(pn.y), 1.0 - dry))
		m.add(p + sd + pn * lf, nn, Vector2(u1, vv), Vector2(sway((p + sd).y, tree_h), fl), Color(ak, bright, absf(pn.y), 1.0 - dry))
	for k in count - 1:
		var a := base + k * 3
		m.raw_tri(a, a + 3, a + 1)
		m.raw_tri(a + 1, a + 3, a + 4)
		m.raw_tri(a + 1, a + 4, a + 2)
		m.raw_tri(a + 2, a + 4, a + 5)


static func _finish(bark: MB, leaves: MB, bark_mat: Material, leaf_mat: Material) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	if bark != null and bark.i.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, bark.arrays())
		mesh.surface_set_material(mesh.get_surface_count() - 1, bark_mat)
	if leaves != null and leaves.i.size() > 0:
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, leaves.arrays(), [], {}, leaves.flags())
		mesh.surface_set_material(mesh.get_surface_count() - 1, leaf_mat)
	return mesh


static func triangles(mesh: Mesh) -> int:
	var n := 0
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		n += (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return n


# ================================================================ painted textures
class Canvas:
	var w: int
	var h: int
	var d: PackedByteArray

	func _init(width: int, height: int, bg: Color) -> void:
		w = width
		h = height
		var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
		img.fill(Color(bg.r, bg.g, bg.b, 0.0))
		d = img.get_data()

	func put(x: int, y: int, col: Color, a: float) -> void:
		if x < 0 or y < 0 or x >= w or y >= h or a <= 0.0:
			return
		var k := (y * w + x) * 4
		var da := d[k + 3] / 255.0
		var na := a + da * (1.0 - a)
		var f := a / maxf(na, 0.001)
		if da <= 0.0:
			f = 1.0
		d[k] = int(lerpf(d[k], col.r * 255.0, f))
		d[k + 1] = int(lerpf(d[k + 1], col.g * 255.0, f))
		d[k + 2] = int(lerpf(d[k + 2], col.b * 255.0, f))
		d[k + 3] = int(minf(na, 1.0) * 255.0)

	## A leaf from (x0, y0) pointing along `ang`, `ln` px long, half-width `wd` px.
	## shape: 0 ovate, 1 narrow, 2 lobed, 3 needle, 4 fat. Rasterised row by row (only the leaf's own strip).
	func leaf(x0: float, y0: float, ang: float, ln: float, wd: float, col: Color, shape: int = 0, rib: float = 0.12) -> void:
		var prof: PackedFloat32Array = Canvas.profile(shape)
		var dx := cos(ang)
		var dy := sin(ang)
		var ya := maxi(int(minf(y0, y0 + dy * ln) - wd - 1.0), 0)
		var yb := mini(int(maxf(y0, y0 + dy * ln) + wd + 1.0), h - 1)
		var cr := col.r * 255.0
		var cg := col.g * 255.0
		var cb := col.b * 255.0
		var inv_ln := 1.0 / ln
		var inv_wd := 1.0 / wd
		for py in range(ya, yb + 1):
			var ry := py + 0.5 - y0
			# x range where 0 <= u <= 1 and |v| <= 1 (u = (rx dx + ry dy) / ln, v = (ry dx - rx dy) / wd)
			var lo := -1e9
			var hi := 1e9
			if absf(dx) > 1e-4:
				var u0 := (0.0 - ry * dy) / dx
				var u1 := (ln - ry * dy) / dx
				lo = maxf(lo, minf(u0, u1))
				hi = minf(hi, maxf(u0, u1))
			elif ry * dy < 0.0 or ry * dy > ln:
				continue
			if absf(dy) > 1e-4:
				var v0 := (ry * dx - wd) / dy
				var v1 := (ry * dx + wd) / dy
				lo = maxf(lo, minf(v0, v1))
				hi = minf(hi, maxf(v0, v1))
			elif absf(ry * dx) > wd:
				continue
			var xa := maxi(int(floorf(x0 + lo - 0.5)), 0)
			var xb := mini(int(ceilf(x0 + hi + 0.5)), w - 1)
			var row := py * w
			for px in range(xa, xb + 1):
				var rx := px + 0.5 - x0
				var u := (rx * dx + ry * dy) * inv_ln
				if u < 0.0 or u > 1.0:
					continue
				var vv := absf(ry * dx - rx * dy) * inv_wd
				var pr: float = prof[int(u * 63.0)]
				var e := pr - vv
				if e <= 0.0:
					continue
				var a := minf(e * wd * 1.2, 1.0)
				var sh := (0.78 + 0.22 * (1.0 - vv / maxf(pr, 0.01))) * (0.88 + 0.16 * u)
				if vv < rib and shape != 3:
					sh *= 1.12
				var k := (row + px) * 4
				if a >= 0.999 or d[k + 3] == 0:
					d[k] = mini(int(cr * sh), 255)
					d[k + 1] = mini(int(cg * sh), 255)
					d[k + 2] = mini(int(cb * sh), 255)
					d[k + 3] = maxi(d[k + 3], int(a * 255.0))
				else:
					d[k] = int(lerpf(d[k], minf(cr * sh, 255.0), a))
					d[k + 1] = int(lerpf(d[k + 1], minf(cg * sh, 255.0), a))
					d[k + 2] = int(lerpf(d[k + 2], minf(cb * sh, 255.0), a))
					d[k + 3] = maxi(d[k + 3], int(a * 255.0))

	static var _profiles := {}

	static func profile(shape: int) -> PackedFloat32Array:
		if _profiles.has(shape):
			return _profiles[shape]
		var out := PackedFloat32Array()
		out.resize(64)
		for k in 64:
			var u := (k + 0.5) / 64.0
			var pr: float
			match shape:
				1: pr = pow(sin(PI * u), 0.8)
				2: pr = sin(PI * pow(u, 0.8)) * (0.72 + 0.28 * absf(sin(u * PI * 5.0)))
				3: pr = minf(1.0, (1.0 - u) * 6.0) * minf(1.0, u * 10.0 + 0.3)
				4: pr = pow(sin(PI * u), 0.45)
				_: pr = sin(PI * pow(u, 0.75))
			out[k] = pr
		_profiles[shape] = out
		return out

	## A tapered stroke (twigs, ribs, grass blades).
	func line(x0: float, y0: float, x1: float, y1: float, w0: float, w1: float, col: Color, col1: Color = Color(-1, 0, 0)) -> void:
		var c1 := col if col1.r < 0.0 else col1
		var lx := x1 - x0
		var ly := y1 - y0
		var ll := maxf(sqrt(lx * lx + ly * ly), 0.001)
		var wm := maxf(w0, w1)
		var xa := int(minf(x0, x1) - wm - 1.0)
		var xb := int(maxf(x0, x1) + wm + 1.0)
		var ya := int(minf(y0, y1) - wm - 1.0)
		var yb := int(maxf(y0, y1) + wm + 1.0)
		for py in range(maxi(ya, 0), mini(yb, h - 1) + 1):
			for px in range(maxi(xa, 0), mini(xb, w - 1) + 1):
				var rx := px + 0.5 - x0
				var ry := py + 0.5 - y0
				var u := clampf((rx * lx + ry * ly) / (ll * ll), 0.0, 1.0)
				var qx := rx - lx * u
				var qy := ry - ly * u
				var dd := sqrt(qx * qx + qy * qy)
				var ww := lerpf(w0, w1, u) * 0.5
				var a := clampf(ww - dd + 0.5, 0.0, 1.0)
				if a > 0.0:
					put(px, py, col.lerp(c1, u), a)

	## A mipmapped image whose mips keep the leaves' coverage (so trees don't thin out far away).
	func image(cut: float = 0.5) -> Image:
		var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, d)
		img.generate_mipmaps()
		var data := img.get_data()
		var thr := int(cut * 255.0)
		var cov := 0
		for k in w * h:
			if d[k * 4 + 3] >= thr:
				cov += 1
		var frac := float(cov) / (w * h)
		for lv in range(1, img.get_mipmap_count() + 1):
			var off := img.get_mipmap_offset(lv)
			var lw := maxi(1, w >> lv)
			var lh := maxi(1, h >> lv)
			var cnt := lw * lh
			var hist := PackedInt32Array()
			hist.resize(256)
			for p in cnt:
				hist[data[off + p * 4 + 3]] += 1
			var target := frac * cnt
			var acc := 0
			var tt := 255
			while tt > 1 and acc + hist[tt] < target:
				acc += hist[tt]
				tt -= 1
			var sc := float(thr) / float(maxi(tt, 1))
			if sc > 1.0:
				for p in cnt:
					var k := off + p * 4 + 3
					data[k] = mini(255, int(data[k] * sc))
		return Image.create_from_data(w, h, true, Image.FORMAT_RGBA8, data)


static func leaf_texture(kind: String) -> ImageTexture:
	if _tex.has(kind):
		return _tex[kind]
	var tex := Look.cached_texture("leaf_" + kind, func() -> Image: return _paint(kind))
	_tex[kind] = tex
	return tex


static func _paint(kind: String) -> Image:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(kind)
	match kind:
		"broad": return _paint_cluster(rng, 512, Color(0.30, 0.40, 0.15), 640, 30.0, 46.0, 0.4, 2, 0.12)
		"tropical": return _paint_cluster(rng, 512, Color(0.20, 0.36, 0.10), 260, 52.0, 80.0, 0.38, 0, 0.10)
		"birch": return _paint_cluster(rng, 512, Color(0.42, 0.52, 0.18), 800, 22.0, 30.0, 0.46, 0, 0.12)
		"acacia": return _paint_cluster(rng, 256, Color(0.36, 0.42, 0.20), 520, 6.0, 9.0, 0.45, 0, 0.0)
		"scrub": return _paint_cluster(rng, 256, Color(0.45, 0.48, 0.32), 260, 8.0, 13.0, 0.4, 1, 0.0)
		"bush": return _paint_cluster(rng, 256, Color(0.26, 0.38, 0.13), 320, 15.0, 23.0, 0.4, 0, 0.1)
		"needle": return _paint_spray(rng, Color(0.17, 0.27, 0.15))
		"pine": return _paint_tufts(rng, Color(0.24, 0.34, 0.17))
		"palm": return _paint_frond(rng, Color(0.38, 0.47, 0.20), 0)
		"fern": return _paint_frond(rng, Color(0.28, 0.44, 0.12), 1)
		"bigleaf": return _paint_bigleaf(rng, Color(0.26, 0.46, 0.12))
		"grass": return _paint_grass(rng, false)
		"drygrass": return _paint_grass(rng, true)
	return _paint_cluster(rng, 256, Color(0.3, 0.4, 0.15), 200, 20.0, 30.0, 0.36, 0, 0.1)


static func _vary(rng: RandomNumberGenerator, c: Color, amt: float) -> Color:
	var b := rng.randf_range(1.0 - amt, 1.0 + amt)
	var hue := rng.randf_range(-amt, amt) * 0.4
	return Color(clampf(c.r * b * (1.0 + hue), 0, 1), clampf(c.g * b, 0, 1), clampf(c.b * b * (1.0 - hue), 0, 1))


## A twig with a cluster of leaves, filling most of a round card.
static func _paint_cluster(rng: RandomNumberGenerator, sz: int, col: Color, count: int, lmin: float, lmax: float,
		wratio: float, shape: int, rib: float) -> Image:
	var cv := Canvas.new(sz, sz, col)
	var c := sz * 0.5
	var twig := Color(0.28, 0.22, 0.16)
	var tips := []
	for k in 6:
		var a := -PI * 0.5 + rng.randf_range(-1.1, 1.1)
		var r := sz * rng.randf_range(0.28, 0.42)
		var tx := c + cos(a) * r
		var ty := c + sin(a) * r + sz * 0.06
		cv.line(c + rng.randf_range(-sz * 0.05, sz * 0.05), sz * 0.97, tx, ty, sz * 0.016, sz * 0.005, twig)
		tips.append(Vector2(tx, ty))
	var leaves := []
	for k in count:
		var a := rng.randf() * TAU
		var r := pow(rng.randf(), 0.65) * sz * 0.43
		var x := c + cos(a) * r
		var y := c + sin(a) * r * 0.92
		if rng.randf() < 0.35 and tips.size() > 0:
			var tp: Vector2 = tips[rng.randi() % tips.size()]
			x = lerpf(x, tp.x, 0.5)
			y = lerpf(y, tp.y, 0.5)
		var depth := rng.randf()
		leaves.append([depth, x, y, a])
	leaves.sort_custom(func(p, q): return p[0] < q[0])
	for lf in leaves:
		var depth: float = lf[0]
		var ln := rng.randf_range(lmin, lmax) * sz / 512.0 * (2.0 if sz < 512 else 1.0)
		var ang: float = lf[3] + rng.randf_range(-0.9, 0.9)
		var cc := _vary(rng, col, 0.16) * (0.72 + 0.4 * depth)
		cv.leaf(lf[1], lf[2], ang, ln, ln * wratio, cc, shape, rib)
	return cv.image(0.5)


## A flat fir/spruce branch: a twig from the bottom edge (the trunk) up to the top (the tip), densely covered
## in needles (dark underneath, lighter new growth at the tips), filling a long triangle like a real fir spray.
static func _paint_spray(rng: RandomNumberGenerator, col: Color) -> Image:
	var w := 256
	var h := 512
	var cv := Canvas.new(w, h, col * 0.8)
	var twig := Color(0.30, 0.24, 0.17)
	var mid := w * 0.5
	var twigs := [[mid, float(h), mid + rng.randf_range(-6, 6), h * 0.02, 7.0]]
	var y := h - 22.0
	var side := 1.0
	while y > h * 0.1:
		var env := pow(y / h, 0.8)
		var ln := w * 0.5 * env * rng.randf_range(0.85, 1.05) + 14.0
		var ang := -PI * 0.5 + side * rng.randf_range(0.6, 0.9)
		twigs.append([mid, y, mid + cos(ang) * ln, y + sin(ang) * ln, 4.0])
		y -= rng.randf_range(16.0, 24.0)
		side = -side
	for tw in twigs:
		cv.line(tw[0], tw[1], tw[2], tw[3], tw[4], 1.5, twig)
	for pass_i in 2:
		for tw in twigs:
			var x0: float = tw[0]
			var y0: float = tw[1]
			var dx: float = tw[2] - x0
			var dy: float = tw[3] - y0
			var ll := sqrt(dx * dx + dy * dy)
			var base_ang := atan2(dy, dx)
			var s := 0.0
			while s < ll:
				var px := x0 + dx * s / ll
				var py := y0 + dy * s / ll
				var tip := s / ll
				for sd in [-1.0, 1.0]:
					var a: float = base_ang + sd * rng.randf_range(0.6, 1.2)
					var nl := rng.randf_range(18.0, 28.0) * (1.0 - 0.3 * tip)
					var shade := (0.62 + 0.25 * rng.randf()) if pass_i == 0 else (0.85 + 0.3 * rng.randf() + 0.25 * tip)
					var cc := _vary(rng, col, 0.12) * shade
					if pass_i == 1 and tip > 0.75:
						cc = cc.lerp(Color(0.36, 0.48, 0.22), 0.35)
					cv.leaf(px, py, a, nl, 2.3 if pass_i == 0 else 1.8, cc, 3)
				s += 3.0 if pass_i == 0 else 4.2
	return cv.image(0.5)


## Pine tufts: bursts of long needles round the tips of twigs.
static func _paint_tufts(rng: RandomNumberGenerator, col: Color) -> Image:
	var sz := 256
	var cv := Canvas.new(sz, sz, col)
	var twig := Color(0.36, 0.26, 0.17)
	for k in 10:
		var a := -PI * 0.5 + rng.randf_range(-1.3, 1.3)
		var r := sz * rng.randf_range(0.1, 0.32)
		var cx := sz * 0.5 + cos(a) * r
		var cy := sz * 0.55 + sin(a) * r
		cv.line(sz * 0.5, sz * 0.98, cx, cy, 4.0, 2.0, twig)
		for j in 110:
			var na := rng.randf() * TAU
			var nl := rng.randf_range(26.0, 46.0)
			cv.leaf(cx, cy, na, nl, 1.3, _vary(rng, col, 0.15) * rng.randf_range(0.75, 1.15), 3)
	return cv.image(0.5)


## A palm or fern frond: rib up the middle (base at the bottom), leaflets on both sides.
static func _paint_frond(rng: RandomNumberGenerator, col: Color, kind: int) -> Image:
	var w := 256 if kind == 0 else 128
	var h := 512 if kind == 0 else 256
	var cv := Canvas.new(w, h, col)
	var rib := col.lerp(Color(0.55, 0.52, 0.30), 0.5)
	var c := w * 0.5
	var y := h - 6.0
	var step := 7.0 if kind == 0 else 3.2
	while y > 8.0:
		var t := 1.0 - y / h
		var env := pow(sin(PI * (0.04 + 0.96 * t)), 0.55) * (1.0 - 0.25 * t)
		for sd in [-1.0, 1.0]:
			if kind == 0 and rng.randf() < 0.08:
				continue
			var ang: float
			if kind == 0:
				ang = -PI * 0.5 + sd * lerpf(1.05, 0.55, t) + rng.randf_range(-0.08, 0.08)
			else:
				ang = -PI * 0.5 + sd * lerpf(1.35, 1.0, t) + rng.randf_range(-0.05, 0.05)
			var ln := w * 0.5 * env / maxf(absf(cos(ang)), 0.35) * rng.randf_range(0.85, 1.0)
			ln = minf(ln, w * 0.52 / maxf(absf(cos(ang)), 0.2))
			var cc := _vary(rng, col, 0.1) * (0.9 + 0.2 * t)
			if kind == 0:
				cv.leaf(c, y, ang, ln, 5.5, cc, 1, 0.14)
			else:
				cv.leaf(c, y, ang, ln, ln * 0.2, cc, 2, 0.1)
		y -= step * rng.randf_range(0.85, 1.15)
	cv.line(c, h, c, 4, 7.0, 2.0, rib)
	return cv.image(0.5)


## One big banana-like leaf: wide blade, pale midrib, parallel veins and a few tears.
static func _paint_bigleaf(rng: RandomNumberGenerator, col: Color) -> Image:
	var w := 256
	var h := 512
	var cv := Canvas.new(w, h, col)
	var tears := []
	for k in 40:
		tears.append(rng.randf())
	for py in h:
		var t := 1.0 - (py + 0.5) / h
		var prof := pow(sin(PI * clampf(t * 1.02, 0.0, 1.0)), 0.55) * 0.95
		for px in w:
			var u := (px + 0.5 - w * 0.5) / (w * 0.5)
			var au := absf(u)
			var e := prof - au
			if e <= 0.0:
				continue
			var seg := (t - au * 0.3) * 40.0
			var si := clampi(int(seg), 0, 39)
			var fr := seg - floorf(seg)
			if tears[si] < 0.22 and au > 0.18 + tears[(si + 7) % 40] * 0.5 and fr > 0.42 and fr < 0.58:
				continue
			var sh := 0.82 + 0.18 * (1.0 - au)
			if fr < 0.08:
				sh *= 1.08
			if au < 0.035:
				sh *= 1.3
			var cc := col * sh * (0.9 + 0.15 * t)
			cv.put(px, py, Color(minf(cc.r, 1.0), minf(cc.g, 1.0), minf(cc.b, 1.0)), clampf(e * w * 0.5, 0.0, 1.0))
	return cv.image(0.5)


## Grass blades growing from the bottom edge (grey-green: the grass shader tints them like the ground).
static func _paint_grass(rng: RandomNumberGenerator, dry: bool) -> Image:
	var w := 512
	var h := 128
	var base := Color(0.62, 0.58, 0.40) if dry else Color(0.80, 0.92, 0.74)
	var cv := Canvas.new(w, h, base)
	for k in (60 if dry else 150):
		var x0 := rng.randf_range(10.0, w - 10.0)
		var ht := rng.randf_range(0.45, 0.98) * h
		var bend := rng.randf_range(-0.45, 0.45) * ht
		var tint := rng.randf_range(0.8, 1.12)
		var yellow := rng.randf() < 0.15
		var segs := 7
		var px := x0
		var py := float(h)
		for s in segs:
			var t0 := float(s) / segs
			var t1 := float(s + 1) / segs
			var nx := x0 + bend * t1 * t1
			var ny := h - ht * t1
			var c0 := base * lerpf(0.62, 1.0, t0) * tint
			var c1 := base * lerpf(0.62, 1.0, t1) * tint
			if yellow:
				c0 = c0 * Color(1.15, 1.05, 0.7)
				c1 = c1 * Color(1.15, 1.05, 0.7)
			cv.line(px, py, nx, ny, lerpf(5.5, 0.8, t0), lerpf(5.5, 0.8, t1), c0, c1)
			px = nx
			py = ny
	return cv.image(0.45)


# ================================================================ materials
static func leaf_material(kind: String, tint: Color, snow: float, translucency: float = 0.55, variation: float = 0.35, bush := false) -> ShaderMaterial:
	var key := "leaf|%s|%s|%.2f|%.2f|%.2f|%s" % [kind, tint.to_html(), snow, translucency, variation, str(bush)]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = LEAF_SHADER
	m.set_shader_parameter("leaf_tex", leaf_texture(kind))
	m.set_shader_parameter("noise_tex", Look.noise_texture())
	m.set_shader_parameter("tint", tint)
	m.set_shader_parameter("snow", snow)
	m.set_shader_parameter("translucency", translucency)
	m.set_shader_parameter("variation", variation)
	# Bushes hide goats, so they thin out and vanish at the same distance on every graphics setting (on Low they were gone
	# from 170 m, on Ultra from 290 m). Trees never vanish: they become a flat card.
	if not bush:
		_apply_quality(m)
	_mats[key] = m
	return m


## Foliage distance LOD by the player's quality setting (Settings autoload, if there is one): low thins sooner.
static func _apply_quality(m: ShaderMaterial) -> void:
	var q := 2
	var tree := Engine.get_main_loop() as SceneTree
	if tree and tree.root.has_node("Settings"):
		q = int(tree.root.get_node("Settings").get("quality"))
	match q:
		0:
			m.set_shader_parameter("lod_near", 18.0)
			m.set_shader_parameter("lod_far", 140.0)
			m.set_shader_parameter("lod_keep", 0.3)
			m.set_shader_parameter("shadow_keep", 0.35)
			m.set_shader_parameter("imp_near", 120.0)
			m.set_shader_parameter("imp_far", 170.0)
		1:
			m.set_shader_parameter("lod_near", 25.0)
			m.set_shader_parameter("lod_far", 180.0)
			m.set_shader_parameter("lod_keep", 0.33)
			m.set_shader_parameter("shadow_keep", 0.45)
			m.set_shader_parameter("imp_near", 160.0)
			m.set_shader_parameter("imp_far", 230.0)


static func bark_material(style: int, a: Color, b: Color, moss: float, snow: float) -> ShaderMaterial:
	var key := "bark|%d|%s|%s|%.2f|%.2f" % [style, a.to_html(), b.to_html(), moss, snow]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = BARK_SHADER
	m.set_shader_parameter("noise_tex", Look.noise_texture())
	m.set_shader_parameter("normal_tex", Look.normal_texture())
	m.set_shader_parameter("style", style)
	m.set_shader_parameter("bark_a", a)
	m.set_shader_parameter("bark_b", b)
	m.set_shader_parameter("moss", moss)
	m.set_shader_parameter("snow", snow)
	_mats[key] = m
	return m


# ================================================================ the species
## Every tree kind a biome uses, in variant order. Each: [builder, params].
const SPECIES := {
	"temperate": ["oak", "oak_wide", "birch", "pine"],
	"jungle": ["emergent", "jungle_tree", "palm_jungle", "banana"],
	"snow": ["spruce_snow", "fir_snow", "spruce_tall_snow"],
	"mountains": ["spruce", "pine_mtn", "fir"],
	"desert": ["acacia", "dead_tree", "date_palm"],
	"island": ["coco_palm", "coco_palm_tall", "island_tree"],
}

const TRUNK_R := {
	"oak": 0.45, "oak_wide": 0.5, "birch": 0.2, "pine": 0.32, "emergent": 0.75, "jungle_tree": 0.4,
	"palm_jungle": 0.28, "banana": 0.16, "spruce_snow": 0.32, "fir_snow": 0.3, "spruce_tall_snow": 0.36,
	"spruce": 0.32, "pine_mtn": 0.3, "fir": 0.3, "acacia": 0.3, "dead_tree": 0.3, "date_palm": 0.34,
	"coco_palm": 0.26, "coco_palm_tall": 0.26, "island_tree": 0.38,
}


static func species(biome: String) -> Array:
	return SPECIES.get(biome, SPECIES["temperate"])


static func tree_mesh(biome: String, variant: int) -> Mesh:
	var list := species(biome)
	var sp: String = list[posmod(variant, list.size())]
	if _meshes.has(sp):
		return _meshes[sp]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(sp) & 0x7fffffff
	var mesh: ArrayMesh
	match sp:
		"oak": mesh = _broadleaf(rng, {"h": 15.0, "r": 0.45, "fork": 4.2, "crown": Vector3(0, 10.0, 0), "cr": Vector3(6.2, 4.6, 6.2),
			"limbs": 5, "cards": 144, "size": [2.6, 3.6], "leaf": "broad", "tint": Color(1, 1, 1), "bark": 0,
			"bark_a": Color(0.42, 0.38, 0.33), "bark_b": Color(0.20, 0.17, 0.14), "moss": 0.5})
		"oak_wide": mesh = _broadleaf(rng, {"h": 13.0, "r": 0.5, "fork": 3.0, "crown": Vector3(0.6, 8.5, 0), "cr": Vector3(7.5, 4.0, 6.8),
			"limbs": 6, "cards": 156, "size": [2.6, 3.8], "leaf": "broad", "tint": Color(0.92, 0.98, 0.9), "bark": 0,
			"bark_a": Color(0.40, 0.36, 0.31), "bark_b": Color(0.19, 0.16, 0.13), "moss": 0.6})
		"birch": mesh = _broadleaf(rng, {"h": 17.0, "r": 0.2, "fork": 7.0, "crown": Vector3(0, 12.0, 0), "cr": Vector3(3.2, 5.2, 3.2),
			"limbs": 4, "cards": 102, "size": [2.2, 3.0], "leaf": "birch", "tint": Color(1, 1, 1), "bark": 1,
			"bark_a": Color(0.86, 0.85, 0.80), "bark_b": Color(0.12, 0.11, 0.10), "moss": 0.0, "leader": 0.9})
		"pine": mesh = _broadleaf(rng, {"h": 20.0, "r": 0.32, "fork": 11.0, "crown": Vector3(0, 15.8, 0), "cr": Vector3(4.6, 4.4, 4.6),
			"limbs": 7, "cards": 126, "size": [2.4, 3.4], "leaf": "pine", "tint": Color(1.05, 1.08, 1.0), "bark": 2,
			"bark_a": Color(0.40, 0.33, 0.28), "bark_b": Color(0.17, 0.14, 0.12), "moss": 0.2, "leader": 1.0})
		"emergent": mesh = _emergent(rng)
		"jungle_tree": mesh = _broadleaf(rng, {"h": 15.0, "r": 0.4, "fork": 6.0, "crown": Vector3(0, 11.5, 0), "cr": Vector3(5.5, 3.6, 5.5),
			"limbs": 5, "cards": 126, "size": [2.8, 3.8], "leaf": "tropical", "tint": Color(1, 1, 1), "bark": 4,
			"bark_a": Color(0.46, 0.42, 0.36), "bark_b": Color(0.27, 0.25, 0.21), "moss": 0.35})
		"palm_jungle": mesh = _palm(rng, {"h": 13.0, "lean": 0.18, "fronds": 14, "flen": 5.0, "fw": 0.9, "r": 0.26, "leaf": "palm",
			"tint": Color(0.85, 0.95, 0.8), "dead": 1, "nuts": true})
		"banana": mesh = _banana(rng, 4.5, 9)
		"spruce_snow": mesh = _conifer(rng, {"h": 15.0, "r": 0.32, "base": 1.2, "len": 3.4, "gap": 0.72, "per": 6, "snow": 1.0, "tint": Color(1, 1, 1)})
		"fir_snow": mesh = _conifer(rng, {"h": 12.0, "r": 0.28, "base": 0.8, "len": 2.8, "gap": 0.62, "per": 6, "snow": 1.0, "tint": Color(0.9, 1.0, 0.95)})
		"spruce_tall_snow": mesh = _conifer(rng, {"h": 21.0, "r": 0.38, "base": 2.2, "len": 3.6, "gap": 0.85, "per": 6, "snow": 1.0, "tint": Color(0.95, 1, 1)})
		"spruce": mesh = _conifer(rng, {"h": 17.0, "r": 0.34, "base": 1.4, "len": 3.5, "gap": 0.78, "per": 6, "snow": 0.0, "tint": Color(1, 1, 1)})
		"fir": mesh = _conifer(rng, {"h": 13.0, "r": 0.3, "base": 0.9, "len": 2.9, "gap": 0.66, "per": 6, "snow": 0.0, "tint": Color(0.92, 1.0, 0.95)})
		"pine_mtn": mesh = _broadleaf(rng, {"h": 18.0, "r": 0.3, "fork": 8.5, "crown": Vector3(0, 13.8, 0), "cr": Vector3(4.2, 4.6, 4.2),
			"limbs": 7, "cards": 120, "size": [2.4, 3.2], "leaf": "pine", "tint": Color(1.0, 1.05, 1.0), "bark": 2,
			"bark_a": Color(0.40, 0.33, 0.28), "bark_b": Color(0.17, 0.14, 0.12), "moss": 0.1, "leader": 1.0})
		"acacia": mesh = _acacia(rng)
		"dead_tree": mesh = _dead_tree(rng)
		"date_palm": mesh = _palm(rng, {"h": 11.0, "lean": 0.05, "fronds": 18, "flen": 4.2, "fw": 0.7, "r": 0.34, "leaf": "palm",
			"tint": Color(0.84, 0.84, 0.70), "dead": 4, "nuts": false, "stiff": true})
		"coco_palm": mesh = _palm(rng, {"h": 11.0, "lean": 0.35, "fronds": 15, "flen": 5.2, "fw": 0.95, "r": 0.26, "leaf": "palm",
			"tint": Color(1, 1, 1), "dead": 1, "nuts": true})
		"coco_palm_tall": mesh = _palm(rng, {"h": 15.0, "lean": 0.16, "fronds": 14, "flen": 5.0, "fw": 0.9, "r": 0.25, "leaf": "palm",
			"tint": Color(0.95, 1, 0.92), "dead": 2, "nuts": true})
		"island_tree": mesh = _broadleaf(rng, {"h": 11.0, "r": 0.38, "fork": 3.5, "crown": Vector3(0, 7.8, 0), "cr": Vector3(5.5, 3.2, 5.5),
			"limbs": 5, "cards": 120, "size": [2.6, 3.4], "leaf": "tropical", "tint": Color(1.08, 1.08, 1.0), "bark": 4,
			"bark_a": Color(0.58, 0.54, 0.46), "bark_b": Color(0.32, 0.29, 0.25), "moss": 0.3})
		_: mesh = _broadleaf(rng, {"h": 14.0, "r": 0.4, "fork": 4.0, "crown": Vector3(0, 9.5, 0), "cr": Vector3(5.5, 4.2, 5.5),
			"limbs": 5, "cards": 90, "size": [2.2, 3.2], "leaf": "broad", "tint": Color(1, 1, 1), "bark": 0,
			"bark_a": Color(0.42, 0.38, 0.33), "bark_b": Color(0.20, 0.17, 0.14), "moss": 0.5})
	_meshes[sp] = mesh
	return mesh


static func trunk_radius(biome: String, variant: int) -> float:
	var list := species(biome)
	return float(TRUNK_R.get(list[posmod(variant, list.size())], 0.35))


static func _wobble(rng: RandomNumberGenerator, p: Vector3, amt: float) -> Vector3:
	return p + Vector3(rng.randf_range(-amt, amt), 0.0, rng.randf_range(-amt, amt))


## A point on an ellipsoid shell (r01: 0 centre .. 1 surface), upper part favoured.
static func _shell(rng: RandomNumberGenerator, c: Vector3, rad: Vector3, r01: float, ymin: float = -0.55) -> Vector3:
	var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(ymin, 1), rng.randf_range(-1, 1))
	if d.length() < 0.01:
		d = Vector3.UP
	d = d.normalized() * r01
	return c + Vector3(d.x * rad.x, d.y * rad.y, d.z * rad.z)


static func _random_frame(rng: RandomNumberGenerator, out_dir: Vector3, tilt: float) -> Array:
	# a card roughly facing `out_dir`, spun at random round it, tilted by up to `tilt`
	var nrm := (out_dir.normalized() + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * tilt).normalized()
	var ref := Vector3.UP if absf(nrm.y) < 0.9 else Vector3.RIGHT
	var rt := nrm.cross(ref).normalized()
	var up := rt.cross(nrm).normalized()
	var a := rng.randf() * TAU
	var rt2 := rt * cos(a) + up * sin(a)
	var up2 := nrm.cross(rt2).normalized()
	return [rt2, up2]


## Oak, birch, Scots pine, tropical trees: a trunk that forks into limbs, twigs, and leaf-cluster cards in a crown.
static func _broadleaf(rng: RandomNumberGenerator, p: Dictionary) -> ArrayMesh:
	var H: float = p["h"]
	var R: float = p["r"]
	var fork: float = p["fork"]
	var cc: Vector3 = p["crown"]
	var cr: Vector3 = p["cr"]
	var bark := MB.new()
	var leaves := _leaf_mb()
	# trunk: flared foot, gentle wobble, a leader up into the crown
	var top_y: float = lerpf(fork, cc.y + cr.y * 0.7, float(p.get("leader", 0.45)))
	var pts := [Vector3(0, -0.4, 0), Vector3(0, 0.0, 0), Vector3(0, 0.6, 0)]
	var radii := [R * 1.5, R * 1.35, R * 1.05]
	var segs := 5
	for k in range(1, segs + 1):
		var t := float(k) / segs
		var y := lerpf(0.6, top_y, t)
		var lean := Vector3(cc.x, 0, cc.z) * t
		pts.append(_wobble(rng, Vector3(0, y, 0) + lean, 0.12 * t * H / 10.0))
		radii.append(lerpf(R, R * 0.18, pow(t, 0.9)) if y > fork else lerpf(R * 1.05, R * 0.8, y / fork))
	tube(bark, pts, radii, 8, H, 2.0, 0.0, 0.6)
	# limbs from the fork out to the crown, then twigs
	var limbs: int = p["limbs"]
	var ends := []
	for k in limbs:
		var a := k * 2.39996 + rng.randf_range(-0.3, 0.3)
		var start_y := fork + rng.randf_range(-0.3, 1.0) * (top_y - fork) * 0.6
		var start := Vector3(cc.x * start_y / top_y, start_y, cc.z * start_y / top_y)
		var out := Vector3(cos(a), 0, sin(a))
		var reach := rng.randf_range(0.55, 0.8)
		var tip := cc + Vector3(out.x * cr.x * reach, rng.randf_range(-0.1, 0.55) * cr.y, out.z * cr.z * reach)
		var mid := start.lerp(tip, 0.5) + Vector3(0, rng.randf_range(0.2, 0.9), 0)
		var lr := R * rng.randf_range(0.42, 0.55)
		tube(bark, [start, mid, tip], [lr, lr * 0.55, lr * 0.18], 5, H, 1.0, start_y)
		ends.append(tip)
		for j in 2:
			var tw_tip := _shell(rng, cc, cr, rng.randf_range(0.75, 0.95))
			tw_tip = tw_tip.lerp(tip, 0.25)
			var tw_start := mid.lerp(tip, rng.randf_range(0.2, 0.7))
			tube(bark, [tw_start, tw_start.lerp(tw_tip, 0.5) + Vector3(0, 0.25, 0), tw_tip], [lr * 0.3, lr * 0.18, 0.025], 4, H, 1.0, start_y)
			ends.append(tw_tip)
	# leaf clusters: on twig ends and over the crown's shell, denser outside
	var count: int = int(float(p["cards"]) * card_scale)
	var sz: Array = p["size"]
	var shrink := 1.0
	for k in count:
		var pos: Vector3
		if k < ends.size() * 2:
			pos = (ends[k % ends.size()] as Vector3) + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(-0.4, 0.8), rng.randf_range(-0.8, 0.8))
		else:
			pos = _shell(rng, cc, cr, pow(rng.randf_range(0.35, 1.0), 0.6), -0.45)
		var rel := pos - cc
		var depth := Vector3(rel.x / cr.x, rel.y / cr.y, rel.z / cr.z).length()
		var s := rng.randf_range(sz[0], sz[1]) * 0.5 * shrink
		var fr := _random_frame(rng, rel + Vector3(0, 0.6 * cr.y, 0), 0.9)
		var ao := clampf(0.25 + depth * 0.75 + (rel.y / cr.y) * 0.15, 0.2, 1.0)
		card(leaves, pos, fr[0] * s, fr[1] * s, cc, H, ao, rng.randf())
	impostor(leaves, cc + Vector3(0, cr.y * 0.1, 0), cr.x * 2.6, cr.y * 2.6, H)
	var leaf_mat := leaf_material(p["leaf"], p["tint"], 0.0)
	var bark_mat := bark_material(p["bark"], p["bark_a"], p["bark_b"], p.get("moss", 0.0), 0.0)
	return _finish(bark, leaves, bark_mat, leaf_mat)


## Spruce and fir: whorls of drooping needle sprays round a straight trunk (snow on them when snow > 0).
static func _conifer(rng: RandomNumberGenerator, p: Dictionary) -> ArrayMesh:
	var H: float = p["h"]
	var R: float = p["r"]
	var base: float = p["base"]
	var max_len: float = p["len"]
	var gap: float = p["gap"]
	var per: int = p["per"]
	var snow: float = p["snow"]
	var bark := MB.new()
	var leaves := _leaf_mb()
	var pts := [Vector3(0, -0.4, 0), Vector3(0, 0, 0)]
	var radii := [R * 1.4, R * 1.25]
	for k in range(1, 7):
		var t := float(k) / 6.0
		pts.append(_wobble(rng, Vector3(0, H * t, 0), 0.05))
		radii.append(lerpf(R, 0.03, pow(t, 0.85)))
	tube(bark, pts, radii, 7, H, 2.0, 0.0, 0.5)
	var crown := Vector3(0, H * 0.45, 0)
	var y := base
	var whorl := 0
	while y < H - 0.5:
		var t := (y - base) / (H - base)
		var ln := max_len * pow(1.0 - t, 0.9) + 0.45
		var n := (per - 1) if t < 0.6 else per - 2
		for k in n:
			var a := (float(k) + rng.randf_range(-0.2, 0.2)) / n * TAU + whorl * 0.9
			var out := Vector3(cos(a), 0, sin(a))
			var side := Vector3(-out.z, 0, out.x)
			var trunk_r: float = lerpf(R, 0.03, t)
			var start := Vector3(0, y, 0) + out * trunk_r * 0.8
			var droop := lerpf(0.55, 0.15, t) + rng.randf_range(-0.08, 0.1)
			var ao := clampf(0.35 + 0.65 * t + rng.randf_range(-0.1, 0.1), 0.25, 1.0)
			var bright := rng.randf()
			# the flat spray, bending down toward its tip
			var path := [start]
			var dir := (out + Vector3(0, 0.12, 0)).normalized()
			for s in 3:
				var pt: Vector3 = path[-1] + dir * (ln / 3.0)
				path.append(pt)
				dir = (dir + Vector3(0, -droop * 0.6, 0)).normalized()
			var w := ln * 0.58
			var sides := [side * w * 0.4, side * w * 0.95, side * w * 0.8, side * w * 0.4]
			var lift := [0.0, -w * 0.12, -w * 0.25, -w * 0.3]
			strip(leaves, path, sides, lift, crown, H, ao, bright, 0.55, 0.0, 0.0, 1.0, bright * 0.3)
			# a second, steeper spray under it so the tree looks full from the side (lower crown, every other branch)
			if t > 0.5 or k % 2 == 1:
				continue
			var path2 := []
			var dir2 := (out + Vector3(0, -0.45, 0)).normalized()
			path2.append(start + Vector3(0, -0.05, 0))
			for s in 2:
				path2.append(path2[-1] + dir2 * (ln * 0.4))
				dir2 = (dir2 + Vector3(0, -droop * 0.5, 0)).normalized()
			var up2 := Vector3(0, 1, 0).cross(out).normalized()
			strip(leaves, path2, [up2 * w * 0.3, up2 * w * 0.7, up2 * w * 0.5], [0.0, 0.0, 0.0], crown, H, ao * 0.9, bright, 0.5, 0.0, 0.1, 0.9, 0.55 + bright * 0.45)
		y += gap * rng.randf_range(0.95, 1.3)
		whorl += 1
	# the leader at the very top
	for k in 3:
		var a := k * PI / 3.0
		var rt := Vector3(cos(a), 0, sin(a)) * 0.45
		card(leaves, Vector3(0, H - 0.35, 0), rt, Vector3(0, 0.75, 0), crown, H, 1.0, 0.5, Rect2(0.0, 0.0, 1.0, 0.5), 0.4, 1.0)
	impostor(leaves, Vector3(0, (base + H) * 0.5 - 0.2, 0), max_len * 2.0 + 0.9, H - base + 0.6, H)
	var leaf_mat := leaf_material("needle", p["tint"], snow, 0.35, 0.25)
	leaf_mat.set_shader_parameter("lod_keep", 0.45)
	leaf_mat.set_shader_parameter("lod_grow", 1.25)
	var bark_mat := bark_material(0, Color(0.36, 0.30, 0.26), Color(0.17, 0.14, 0.12), 0.2 if snow == 0.0 else 0.0, snow)
	return _finish(bark, leaves, bark_mat, leaf_mat)


## Coconut and date palms: a curved ringed trunk and a crown of arching fronds.
static func _palm(rng: RandomNumberGenerator, p: Dictionary) -> ArrayMesh:
	var H: float = p["h"]
	var lean: float = p["lean"]
	var R: float = p["r"]
	var bark := MB.new()
	var leaves := _leaf_mb()
	var la := rng.randf() * TAU
	var ldir := Vector3(cos(la), 0, sin(la))
	var pts := [Vector3(0, -0.4, 0)]
	var radii := [R * 1.5]
	var segs := 10
	for k in segs + 1:
		var t := float(k) / segs
		var y := H * t
		var off := ldir * H * lean * pow(t, 1.7)
		pts.append(_wobble(rng, Vector3(0, y, 0) + off, 0.04))
		var r := lerpf(R * 1.3, R, smoothstep(0.0, 0.12, t))
		r = lerpf(r, R * 0.78, t)
		radii.append(r)
	tube(bark, pts, radii, 8, H, 2.0, 0.0, 0.7)
	var top: Vector3 = pts[-1]
	var crown := top + Vector3(0, 0.3, 0)
	# coconuts round the top
	if p.get("nuts", false):
		for k in 5:
			var a := k * 1.3 + rng.randf()
			var cpos := top + Vector3(cos(a) * 0.32, -0.35 - rng.randf() * 0.25, sin(a) * 0.32)
			_ball(bark, cpos, 0.17, H)
	var fronds: int = p["fronds"]
	var flen: float = p["flen"]
	var fw: float = p["fw"]
	var stiff: bool = p.get("stiff", false)
	var dead: int = p.get("dead", 0)
	for k in fronds + dead:
		var is_dead := k >= fronds
		var az := k * 2.39996 + rng.randf_range(-0.2, 0.2)
		var elev: float
		if is_dead:
			elev = rng.randf_range(-1.2, -0.9)
		else:
			elev = lerpf(0.9, -0.25, float(k) / fronds) + rng.randf_range(-0.12, 0.12)
		var out := Vector3(cos(az), 0, sin(az))
		var dir := (out * cos(elev) + Vector3(0, sin(elev), 0)).normalized()
		var path := [top + out * 0.15]
		var sides := []
		var lift := []
		var n := 7
		var ln := flen * rng.randf_range(0.85, 1.1) * (0.8 if is_dead else 1.0)
		var gravity := 0.12 if stiff else 0.24
		for s in n:
			var t := float(s) / (n - 1)
			if s > 0:
				path.append(path[-1] + dir * (ln / (n - 1)))
				dir = (dir + Vector3(0, -gravity * (0.4 + t), 0)).normalized()
			var side := dir.cross(Vector3.UP)
			if side.length() < 0.01:
				side = out.cross(Vector3.UP)
			side = side.normalized()
			var wid := fw * pow(sin(PI * (0.05 + 0.95 * t)), 0.6) * (1.0 - 0.3 * t) * (0.6 if is_dead else 1.0)
			sides.append(side * wid)
			lift.append(-wid * (0.55 if not stiff else 0.2))
		strip(leaves, path, sides, lift, crown, H, 0.75 if not is_dead else 0.6, rng.randf(), 0.65, 0.85 if is_dead else 0.0)
	var leaf_mat := leaf_material(p["leaf"], p["tint"], 0.0, 0.6, 0.3)
	var bark_mat := bark_material(3, Color(0.38, 0.34, 0.29), Color(0.23, 0.20, 0.17), 0.0, 0.0)
	return _finish(bark, leaves, bark_mat, leaf_mat)


## A small low-poly ball (coconuts).
static func _ball(m: MB, c: Vector3, r: float, H: float) -> void:
	var base := m.v.size()
	var rings := 3
	var segs := 6
	for a in rings + 1:
		var phi := PI * float(a) / rings
		for b in segs + 1:
			var th := TAU * float(b) / segs
			var d := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th))
			m.add(c + d * r, d, Vector2(float(b) / segs, float(a) / rings * 0.3), Vector2(sway(c.y, H), 0), Color(0.8, 0.5, 0, 1))
	for a in rings:
		for b in segs:
			var i0 := base + a * (segs + 1) + b
			m.tri(i0, i0 + 1, i0 + segs + 1)
			m.tri(i0 + 1, i0 + segs + 2, i0 + segs + 1)


## Banana / elephant-ear plant: a soft stem and big arching leaves.
static func _banana(rng: RandomNumberGenerator, H: float, count: int) -> ArrayMesh:
	var bark := MB.new()
	var leaves := _leaf_mb()
	var stem_h := H * 0.55
	tube(bark, [Vector3(0, -0.3, 0), Vector3(0, 0.0, 0), Vector3(0.05, stem_h * 0.5, 0), Vector3(0, stem_h, 0.04)], [0.2, 0.18, 0.15, 0.11], 7, H, 1.0)
	var top := Vector3(0, stem_h, 0)
	var crown := top + Vector3(0, 0.6, 0)
	for k in count:
		var az := k * 2.39996 + rng.randf_range(-0.2, 0.2)
		var elev := lerpf(1.2, 0.1, float(k) / count) + rng.randf_range(-0.1, 0.1)
		var out := Vector3(cos(az), 0, sin(az))
		var dir := (out * cos(elev) + Vector3(0, sin(elev), 0)).normalized()
		var ln := H * rng.randf_range(0.45, 0.6)
		var path := [top + out * 0.1 - Vector3(0, rng.randf_range(0, 0.6), 0)]
		# a short stalk first
		path.append(path[0] + dir * 0.35)
		var sides := [Vector3.ZERO, Vector3.ZERO]
		var lift := [0.0, 0.0]
		var n := 5
		for s in range(1, n + 1):
			var t := float(s) / n
			path.append(path[-1] + dir * (ln / n))
			dir = (dir + Vector3(0, -0.22 * t, 0)).normalized()
			var side := dir.cross(Vector3.UP)
			side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
			var wid := ln * 0.2 * pow(sin(PI * clampf(t * 1.02, 0.0, 1.0)), 0.5)
			sides.append(side * maxf(wid, 0.02))
			lift.append(-wid * 0.25)
		sides[1] = sides[2] * 0.1
		strip(leaves, path, sides, lift, crown, H, 0.8, rng.randf(), 0.7)
	var leaf_mat := leaf_material("bigleaf", Color(1, 1, 1), 0.0, 0.7, 0.3)
	var bark_mat := bark_material(4, Color(0.42, 0.48, 0.28), Color(0.28, 0.32, 0.18), 0.0, 0.0)
	return _finish(bark, leaves, bark_mat, leaf_mat)


## Acacia: a forked trunk holding up a flat, layered umbrella crown.
static func _acacia(rng: RandomNumberGenerator) -> ArrayMesh:
	var H := 8.0
	var bark := MB.new()
	var leaves := _leaf_mb()
	var fork := 2.2
	tube(bark, [Vector3(0, -0.4, 0), Vector3(0, 0, 0), Vector3(0.1, 1.2, 0), Vector3(0.05, fork, 0.05)], [0.42, 0.34, 0.3, 0.27], 7, H, 2.0)
	var cc := Vector3(0.3, 6.6, 0)
	var cr := Vector3(5.2, 0.8, 4.6)
	var tips := []
	for k in 4:
		var a := k * TAU / 4.0 + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(a), 0, sin(a))
		var tip := cc + out * cr.x * rng.randf_range(0.45, 0.7) + Vector3(0, -0.3, 0)
		var start := Vector3(0.05, fork, 0.05)
		var mid := start.lerp(tip, 0.45) + out * 0.4
		tube(bark, [start, mid, tip], [0.2, 0.13, 0.05], 5, H, 1.0, fork)
		tips.append(tip)
		for j in 3:
			var t2 := cc + Vector3(rng.randf_range(-1, 1) * cr.x, rng.randf_range(-0.3, 0.4), rng.randf_range(-1, 1) * cr.z) * 0.85
			t2 = t2.lerp(tip, 0.3)
			var s2 := mid.lerp(tip, rng.randf_range(0.3, 0.8))
			tube(bark, [s2, s2.lerp(t2, 0.5) + Vector3(0, 0.2, 0), t2], [0.06, 0.04, 0.015], 4, H, 1.0, fork)
	for k in 110:
		var d := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1))
		if d.length() > 1.0:
			d = d.normalized() * rng.randf()
		var layer := float(rng.randi() % 3) - 1.0
		var pos := cc + Vector3(d.x * cr.x, layer * cr.y * 0.6 + rng.randf_range(-0.15, 0.15) + (1.0 - d.length()) * 0.4, d.y * cr.z)
		var s := rng.randf_range(1.0, 1.5)
		var fr := _random_frame(rng, Vector3.UP, 0.45)
		var ao := clampf(0.45 + 0.4 * d.length() + layer * 0.2, 0.25, 1.0)
		card(leaves, pos, fr[0] * s, fr[1] * s, cc - Vector3(0, 1.5, 0), H, ao, rng.randf(), Rect2(0, 0, 1, 1), 0.5)
	var leaf_mat := leaf_material("acacia", Color(1, 1, 1), 0.0, 0.4, 0.4)
	var bark_mat := bark_material(0, Color(0.38, 0.34, 0.30), Color(0.17, 0.15, 0.13), 0.0, 0.0)
	return _finish(bark, leaves, bark_mat, leaf_mat)


## A dead, bleached tree: bare branches only.
static func _dead_tree(rng: RandomNumberGenerator) -> ArrayMesh:
	var H := 9.0
	var bark := MB.new()
	var pts := [Vector3(0, -0.4, 0), Vector3(0, 0, 0)]
	var radii := [0.42, 0.34]
	for k in range(1, 5):
		var t := k / 4.0
		pts.append(_wobble(rng, Vector3(0, H * 0.75 * t, 0), 0.25))
		radii.append(lerpf(0.3, 0.06, t))
	tube(bark, pts, radii, 7, H, 2.0)
	_branches(rng, bark, pts, radii, H, 0, 4)
	var bark_mat := bark_material(5, Color(0.62, 0.58, 0.52), Color(0.36, 0.33, 0.30), 0.0, 0.0)
	return _finish(bark, null, bark_mat, null)


static func _branches(rng: RandomNumberGenerator, m: MB, pts: Array, radii: Array, H: float, depth: int, count: int) -> void:
	if depth > 2:
		return
	for k in count:
		var idx := rng.randi_range(maxi(1, pts.size() / 3), pts.size() - 2)
		var start: Vector3 = pts[idx]
		var r0: float = radii[idx] * 0.6
		if r0 < 0.015:
			continue
		var a := rng.randf() * TAU
		var dir := (Vector3(cos(a), rng.randf_range(0.3, 1.1), sin(a))).normalized()
		var ln := H * 0.35 / (depth + 1) * rng.randf_range(0.7, 1.2)
		var bp := [start]
		var br := [r0]
		for s in 3:
			bp.append(_wobble(rng, bp[-1] + dir * ln / 3.0, 0.15))
			br.append(r0 * (1.0 - (s + 1) / 3.5))
			dir = (dir + Vector3(rng.randf_range(-0.3, 0.3), 0.1, rng.randf_range(-0.3, 0.3))).normalized()
		tube(m, bp, br, 4 if depth > 0 else 5, H, 1.0)
		_branches(rng, m, bp, br, H, depth + 1, 2 if depth == 0 else 2)


## A jungle giant: buttress roots, a tall straight trunk, an umbrella crown and hanging vines.
static func _emergent(rng: RandomNumberGenerator) -> ArrayMesh:
	var H := 26.0
	var bark := MB.new()
	var leaves := _leaf_mb()
	var top := 19.0
	var pts := [Vector3(0, -0.5, 0), Vector3(0, 0, 0)]
	var radii := [0.95, 0.85]
	for k in range(1, 6):
		var t := k / 5.0
		pts.append(_wobble(rng, Vector3(0, top * t, 0), 0.15))
		radii.append(lerpf(0.72, 0.4, t))
	tube(bark, pts, radii, 9, H, 3.0, 0.0, 0.6)
	# buttress roots: curved fins that flare out from the trunk and run down into the ground
	for k in 5:
		var a := k * TAU / 5.0 + rng.randf_range(-0.25, 0.25)
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x)
		var reach := rng.randf_range(2.0, 2.9)
		var hgt := rng.randf_range(3.0, 4.4)
		var steps := 5
		var rows := []
		for j in steps + 1:
			var t := float(j) / steps
			var y := hgt * pow(1.0 - t, 2.0) - 0.25
			var r_out := 0.55 + (reach - 0.55) * t
			var th := 0.2 * (1.0 - 0.65 * t)
			var o := out * r_out + Vector3(0, y, 0)
			var i := out * 0.35 + Vector3(0, minf(y, hgt * 0.6) - 0.3, 0)
			rows.append([i - side * th, o - side * th, o + side * th, i + side * th, t])
		for j in steps:
			var r0: Array = rows[j]
			var r1: Array = rows[j + 1]
			var t0: float = r0[4]
			var t1: float = r1[4]
			for f in 3:
				var nrm: Vector3
				var q := []
				if f == 0:
					nrm = -side
					q = [r0[0], r0[1], r1[1], r1[0]]
				elif f == 1:
					nrm = side
					q = [r0[3], r0[2], r1[2], r1[3]]
				else:
					var e: Vector3 = (r1[1] as Vector3) - (r0[1] as Vector3)
					nrm = e.cross(side).normalized()
					if nrm.dot(out) < 0.0:
						nrm = -nrm
					q = [r0[1], r0[2], r1[2], r1[1]]
				var ids := []
				for vi in 4:
					var pv: Vector3 = q[vi]
					var tt := t0 if vi < 2 else t1
					ids.append(bark.add(pv, nrm, Vector2(float(vi % 2) * 0.3 + tt * 0.5, pv.y), Vector2(0, 0), Color(lerpf(0.75, 0.45, tt), 0.5, 0, 1), out))
				bark.tri(ids[0], ids[1], ids[2])
				bark.tri(ids[0], ids[2], ids[3])
	var cc := Vector3(0, 22.5, 0)
	var cr := Vector3(8.5, 3.0, 8.5)
	var ends := []
	for k in 6:
		var a := k * TAU / 6.0 + rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(a), 0, sin(a))
		var start := Vector3(0, top - rng.randf_range(0, 2.0), 0)
		var tip := cc + out * cr.x * rng.randf_range(0.55, 0.8) + Vector3(0, rng.randf_range(-0.5, 1.2), 0)
		var mid := start.lerp(tip, 0.5) + Vector3(0, 1.2, 0)
		tube(bark, [start, mid, tip], [0.32, 0.18, 0.06], 5, H, 1.0, top)
		ends.append(tip)
	for k in int(110 * card_scale):
		var pos: Vector3
		if k < ends.size() * 3:
			pos = (ends[k % ends.size()] as Vector3) + Vector3(rng.randf_range(-1.2, 1.2), rng.randf_range(-0.3, 1.0), rng.randf_range(-1.2, 1.2))
		else:
			pos = _shell(rng, cc, cr, pow(rng.randf_range(0.4, 1.0), 0.6), -0.6)
		var rel := pos - cc
		var depth := Vector3(rel.x / cr.x, rel.y / cr.y, rel.z / cr.z).length()
		var s := rng.randf_range(1.5, 2.1)
		var fr := _random_frame(rng, rel + Vector3(0, cr.y * 1.2, 0), 0.8)
		card(leaves, pos, fr[0] * s, fr[1] * s, cc, H, clampf(0.25 + depth * 0.75, 0.2, 1.0), rng.randf())
	# hanging vines: long narrow strips cut from the leaf texture
	for k in 5:
		var a := rng.randf() * TAU
		var p0 := cc + Vector3(cos(a) * cr.x * 0.6, -cr.y * 0.4, sin(a) * cr.z * 0.6)
		var ln := rng.randf_range(6.0, 10.0)
		var rt := Vector3(-sin(a), 0, cos(a)) * 0.28
		card(leaves, p0 - Vector3(0, ln * 0.5, 0), rt, Vector3(0, ln * 0.5, 0), cc, H, 0.55, rng.randf(), Rect2(0.42, 0.05, 0.16, 0.9), 0.3, 0.6)
	impostor(leaves, cc + Vector3(0, 0.3, 0), cr.x * 2.5, cr.y * 2.9, H)
	var leaf_mat := leaf_material("tropical", Color(0.95, 1.0, 0.95), 0.0)
	var bark_mat := bark_material(4, Color(0.50, 0.47, 0.41), Color(0.30, 0.28, 0.24), 0.35, 0.0)
	return _finish(bark, leaves, bark_mat, leaf_mat)


# ================================================================ bushes and grass
const BUSHES := {
	"temperate": ["leafy", "fern", "hazel"],
	"jungle": ["fern", "bigleaf_low", "jungle_shrub"],
	"snow": ["juniper_snow", "sapling_snow"],
	"mountains": ["juniper", "heather"],
	"desert": ["scrub", "dry_tuft"],
	"island": ["fern_tropic", "beach_tuft", "island_shrub"],
}


static func bush_variants(biome: String) -> int:
	return (BUSHES.get(biome, BUSHES["temperate"]) as Array).size()


static func bush_mesh(biome: String, variant: int) -> Mesh:
	var list: Array = BUSHES.get(biome, BUSHES["temperate"])
	var kind: String = list[posmod(variant, list.size())]
	var key := "bush_" + kind
	if _meshes.has(key):
		return _meshes[key]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key) & 0x7fffffff
	var mesh: ArrayMesh
	match kind:
		"leafy": mesh = _dome(rng, 1.6, Vector3(1.4, 1.0, 1.4), 46, [1.0, 1.4], "bush", Color(1, 1, 1), 0.0)
		"hazel": mesh = _dome(rng, 2.6, Vector3(1.8, 1.4, 1.8), 56, [1.2, 1.7], "broad", Color(0.95, 1.02, 0.92), 0.0, true)
		"jungle_shrub": mesh = _dome(rng, 2.2, Vector3(1.8, 1.2, 1.8), 50, [1.4, 2.0], "tropical", Color(1, 1, 1), 0.0, true)
		"island_shrub": mesh = _dome(rng, 1.8, Vector3(1.6, 1.0, 1.6), 44, [1.2, 1.7], "tropical", Color(1.08, 1.1, 1.0), 0.0)
		"juniper": mesh = _dome(rng, 1.3, Vector3(1.5, 0.9, 1.5), 50, [1.0, 1.4], "pine", Color(0.85, 0.95, 0.9), 0.0)
		"juniper_snow": mesh = _dome(rng, 1.3, Vector3(1.5, 0.9, 1.5), 50, [1.0, 1.4], "pine", Color(0.85, 0.95, 0.9), 1.0)
		"heather": mesh = _dome(rng, 0.7, Vector3(1.2, 0.55, 1.2), 30, [0.7, 1.0], "scrub", Color(0.95, 0.85, 0.95), 0.0)
		"scrub": mesh = _scrub(rng, Color(1, 1, 1))
		"dry_tuft": mesh = _tuft(rng, "drygrass", 1.1, 7, Color(1, 1, 1))
		"beach_tuft": mesh = _tuft(rng, "drygrass", 1.2, 8, Color(0.95, 1.05, 0.85))
		"fern": mesh = _fern(rng, 12, 1.3, "fern", Color(1, 1, 1))
		"fern_tropic": mesh = _fern(rng, 10, 1.6, "fern", Color(1.0, 1.08, 0.95))
		"bigleaf_low": mesh = _banana(rng, 1.8, 7)
		"sapling_snow": mesh = _conifer(rng, {"h": 3.2, "r": 0.06, "base": 0.3, "len": 1.1, "gap": 0.55, "per": 4, "snow": 1.0, "tint": Color(1, 1, 1)})
		_: mesh = _dome(rng, 1.5, Vector3(1.3, 1.0, 1.3), 40, [1.0, 1.4], "bush", Color(1, 1, 1), 0.0)
	_meshes[key] = mesh
	return mesh


## A round bush: leaf cards over a half-dome, a few stems inside.
static func _dome(rng: RandomNumberGenerator, H: float, rad: Vector3, count: int, size: Array, leaf: String, tint: Color, snow: float, stems: bool = false) -> ArrayMesh:
	var bark := MB.new()
	var leaves := _leaf_mb()
	var cc := Vector3(0, rad.y * 0.55, 0)
	if stems:
		for k in 4:
			var a := k * 1.7 + rng.randf()
			var tip := Vector3(cos(a) * rad.x * 0.5, H * 0.75, sin(a) * rad.z * 0.5)
			tube(bark, [Vector3(0, -0.1, 0), tip * 0.5, tip], [0.05, 0.035, 0.015], 4, H, 1.0)
	for k in count:
		var pos := _shell(rng, cc, rad, pow(rng.randf_range(0.35, 1.0), 0.5), -0.2)
		pos.y = maxf(pos.y, 0.25)
		var rel := pos - cc
		var depth := Vector3(rel.x / rad.x, rel.y / rad.y, rel.z / rad.z).length()
		var s := rng.randf_range(size[0], size[1]) * 0.5
		var fr := _random_frame(rng, rel + Vector3(0, rad.y, 0), 0.9)
		card(leaves, pos, fr[0] * s, fr[1] * s, cc - Vector3(0, rad.y * 0.5, 0), H, clampf(0.3 + depth * 0.7, 0.25, 1.0), rng.randf(), Rect2(0, 0, 1, 1), 0.75, 0.6)
	var leaf_mat := leaf_material(leaf, tint, snow, 0.5, 0.3, true)
	var bark_mat := bark_material(0, Color(0.36, 0.30, 0.24), Color(0.18, 0.14, 0.11), 0.0, snow)
	return _finish(bark, leaves, bark_mat, leaf_mat)


## Fern: fronds arching out from the ground.
static func _fern(rng: RandomNumberGenerator, count: int, ln0: float, leaf: String, tint: Color) -> ArrayMesh:
	var leaves := _leaf_mb()
	var crown := Vector3(0, 0.2, 0)
	for k in count:
		var az := k * 2.39996 + rng.randf_range(-0.2, 0.2)
		var elev := rng.randf_range(0.45, 1.15)
		var out := Vector3(cos(az), 0, sin(az))
		var dir := (out * cos(elev) + Vector3(0, sin(elev), 0)).normalized()
		var ln := ln0 * rng.randf_range(0.75, 1.15)
		var path := [Vector3(out.x * 0.05, 0.02, out.z * 0.05)]
		var sides := []
		var lift := []
		var n := 5
		for s in n:
			var t := float(s) / (n - 1)
			if s > 0:
				path.append(path[-1] + dir * (ln / (n - 1)))
				dir = (dir + Vector3(0, -0.45 * (0.3 + t), 0)).normalized()
			var side := dir.cross(Vector3.UP)
			side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
			var wid := ln * 0.22 * pow(sin(PI * (0.05 + 0.95 * t)), 0.6)
			sides.append(side * wid)
			lift.append(-wid * 0.25)
		strip(leaves, path, sides, lift, crown, 1.2, 0.6, rng.randf(), 0.7)
	return _finish(null, leaves, null, leaf_material(leaf, tint, 0.0, 0.6, 0.3, true))


## Desert scrub: grey twigs and sparse small leaves.
static func _scrub(rng: RandomNumberGenerator, tint: Color) -> ArrayMesh:
	var bark := MB.new()
	var leaves := _leaf_mb()
	var H := 1.1
	var cc := Vector3(0, 0.55, 0)
	for k in 9:
		var a := k * 2.39996
		var tip := Vector3(cos(a) * rng.randf_range(0.5, 1.0), rng.randf_range(0.6, 1.1), sin(a) * rng.randf_range(0.5, 1.0))
		tube(bark, [Vector3(0, -0.05, 0), tip * 0.5 + Vector3(0, 0.1, 0), tip], [0.035, 0.022, 0.008], 3, H, 1.0)
	for k in 30:
		var pos := _shell(rng, cc, Vector3(1.0, 0.55, 1.0), rng.randf_range(0.5, 1.0), -0.1)
		var s := rng.randf_range(0.4, 0.6)
		var fr := _random_frame(rng, pos - cc, 1.0)
		card(leaves, pos, fr[0] * s, fr[1] * s, cc, H, 0.7, rng.randf(), Rect2(0, 0, 1, 1), 0.6, 0.5)
	return _finish(bark, leaves, bark_material(5, Color(0.55, 0.50, 0.44), Color(0.30, 0.27, 0.24), 0.0, 0.0), leaf_material("scrub", tint, 0.0, 0.35, 0.3, true))


## A tuft of tall grass (dunes, beaches, dry ground).
static func _tuft(rng: RandomNumberGenerator, leaf: String, H: float, cards: int, tint: Color) -> ArrayMesh:
	var leaves := _leaf_mb()
	for k in cards:
		var a := float(k) / cards * PI + rng.randf_range(-0.2, 0.2)
		var rt := Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.45, 0.6)
		var hh := H * rng.randf_range(0.75, 1.05) * 0.5
		var lean := Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
		var c := Vector3(rng.randf_range(-0.12, 0.12), hh, rng.randf_range(-0.12, 0.12))
		card(leaves, c + lean, rt, Vector3(0, hh, 0) + lean, Vector3(0, -1.0, 0), H, 0.85, rng.randf(), Rect2(0, 0, 1, 1), 0.5, 1.0)
	return _finish(null, leaves, null, leaf_material(leaf, tint, 0.0, 0.5, 0.25))


## Ground-cover grass for the MultiMesh near the camera. Colour comes from the ground (foliage_grass shader).
static func grass_mesh(biome: String) -> Mesh:
	if biome == "desert" or biome == "snow":
		return null
	var key := "grass_" + biome
	if _meshes.has(key):
		return _meshes[key]
	var h := 0.55
	var wd := 1.5
	match biome:
		"jungle": h = 0.85
		"mountains": h = 0.4
		"island": h = 0.6
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var m := MB.new()
	# seven cards spread over ~2.6 m so neighbouring clumps (2.2 m apart) overlap into a meadow
	var cards := 7
	for k in cards:
		var a := float(k) / cards * PI + rng.randf_range(-0.25, 0.25)
		var rt := Vector3(cos(a), 0, sin(a)) * wd * rng.randf_range(0.5, 0.65)
		var ch := h * rng.randf_range(0.7, 1.15)
		var off := Vector3(rng.randf_range(-0.7, 0.7), 0, rng.randf_range(-0.7, 0.7))
		var lean := Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12)) * ch
		var nrm := rt.cross(Vector3.UP).normalized()
		var base := m.v.size()
		var u0 := rng.randf_range(0.0, 0.5)
		for row in 3:
			var t := row / 2.0
			var y := ch * t
			var p := off + lean * t * t + Vector3(0, y, 0)
			var col := Color(t, 0.5, 0.0, t)
			m.add(p - rt, nrm, Vector2(u0, 1.0 - t), Vector2(t * t, 0), col)
			m.add(p + rt, nrm, Vector2(u0 + 0.5, 1.0 - t), Vector2(t * t, 0), col)
		for row in 2:
			var i0 := base + row * 2
			m.raw_tri(i0, i0 + 2, i0 + 1)
			m.raw_tri(i0 + 1, i0 + 2, i0 + 3)
	var mat := ShaderMaterial.new()
	mat.shader = GRASS_SHADER
	var t: Dictionary = Look.biome_data(biome)["terrain"]
	mat.set_shader_parameter("grass_tex", leaf_texture("grass"))
	mat.set_shader_parameter("noise_tex", Look.noise_texture())
	mat.set_shader_parameter("grass_lush", t["grass_lush"])
	mat.set_shader_parameter("grass_dry", t["grass_dry"])
	mat.set_shader_parameter("grass_dark", t["grass_dark"])
	mat.set_shader_parameter("dryness", t["dryness"])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, m.arrays())
	mesh.surface_set_material(0, mat)
	mesh.custom_aabb = AABB(Vector3(-1.5, -0.2, -1.5), Vector3(3.0, 2.0, 3.0))
	_meshes[key] = mesh
	return mesh
