extends RefCounted
## Makes every texture and mesh of effects.gd in code (no image files, nothing downloaded):
## smoke and fire puffs, muzzle flash shapes, track, tyre, scorch and bullet-hole decals, debris rocks and the
## flash mesh. Each is made once per run and kept in a static cache, so a second battle starts instantly.
##   const Gen := preload("res://scripts/battle/effects_gen.gd")
##   Gen.tex("smoke"), Gen.mesh("rock") ...

static var _cache := {}


static func tex(key: String) -> Texture2D:
	if not _cache.has(key):
		_cache[key] = _make_tex(key)
	return _cache[key]


static func mesh(key: String) -> Mesh:
	var k := "mesh:" + key
	if not _cache.has(k):
		match key:
			"rock": _cache[k] = _rock_mesh()
			"flash": _cache[k] = _flash_mesh()
			"octagon": _cache[k] = _octagon()
			_: _cache[k] = _quad()
	return _cache[k]


static func _make_tex(key: String) -> Texture2D:
	match key:
		"smoke": return _smoke_atlas(128)
		"fire": return _fire_atlas(128)
		"flash": return _flash_atlas(128)
		"track_albedo", "track_normal", "track_orm_dry", "track_orm_wet":
			_track_set("track")
			return _cache[key]
		"tire_albedo", "tire_normal", "tire_orm_dry", "tire_orm_wet":
			_track_set("tire")
			return _cache[key]
		"scorch_albedo", "scorch_normal":
			_crater_set("scorch", 256)
			return _cache[key]
		"hole_albedo", "hole_normal":
			_crater_set("hole", 64)
			return _cache[key]
	push_warning("effects_gen: unknown texture " + key)
	return _smoke_atlas(16)


static func _noise(seed_value: int, freq: float, octaves: int = 4, kind: int = FastNoiseLite.FRACTAL_FBM) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = kind
	n.fractal_octaves = octaves
	n.frequency = freq
	n.seed = seed_value
	return n


static func _finish(img: Image) -> ImageTexture:
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Height field -> tangent-space normal (x right, y up in the picture, z out), packed 0..255.
static func _normal_at(h: PackedFloat32Array, w: int, hgt: int, x: int, y: int, strength: float) -> Vector3:
	var xl := h[y * w + maxi(x - 1, 0)]
	var xr := h[y * w + mini(x + 1, w - 1)]
	var yu := h[maxi(y - 1, 0) * w + x]
	var yd := h[mini(y + 1, hgt - 1) * w + x]
	return Vector3(-(xr - xl) * 0.5 * strength, (yd - yu) * 0.5 * strength, 1.0).normalized()


# ---------------------------------------------------------------- smoke
## 4 puffs in a 2x2 grid. RGB = surface normal of the puff, A = density. Each puff is a ball with a noise-bent
## outline; billowy noise raises lumps on it (the sun shades them) and thins the density towards wispy edges.
static func _smoke_atlas(cell: int) -> ImageTexture:
	var w := cell * 2
	var data := PackedByteArray()
	data.resize(w * w * 4)
	var half := cell * 0.5
	for v in 4:
		var warp := _noise(17 + v * 31, 1.7 / cell, 3)
		var warp2 := _noise(57 + v * 11, 1.7 / cell, 3)
		var billow := _noise(77 + v * 5, 3.4 / cell, 2)
		var fine := _noise(101 + v * 7, 6.0 / cell, 3)
		var hn := PackedFloat32Array()
		hn.resize(cell * cell)
		var dens := PackedFloat32Array()
		dens.resize(cell * cell)
		for y in cell:
			for x in cell:
				var wx := x + 0.5 + warp.get_noise_2d(x, y) * cell * 0.13
				var wy := y + 0.5 + warp2.get_noise_2d(x, y) * cell * 0.13
				var r := Vector2(wx - half, wy - half).length() / (cell * 0.43)
				var sphere := sqrt(maxf(0.0, 1.0 - r * r))
				var nb := billow.get_noise_2d(x, y)
				var fb := smoothstep(-0.45, 0.45, nb)                   # rounded lumps, 0..1, no creases
				var ff := fine.get_noise_2d(x, y) * 0.5 + 0.5
				var i := y * cell + x
				hn[i] = sphere * (0.78 + 0.3 * fb)
				var e := Vector2(x + 0.5 - half, y + 0.5 - half).length() / half
				var edge := 1.0 - smoothstep(0.86, 0.99, e)
				var raw := pow(sphere, 1.1) * (0.5 + 0.65 * fb) + (ff - 0.5) * 0.14 - 0.05
				dens[i] = smoothstep(0.0, 1.0, raw) * edge
		var ox := (v % 2) * cell
		var oy := (v >> 1) * cell
		for y in cell:
			for x in cell:
				var i := y * cell + x
				var n := _normal_at(hn, cell, cell, x, y, cell * 0.22)
				var d := dens[i]
				if d <= 0.0:
					n = Vector3(0, 0, 1)
				var o := ((oy + y) * w + ox + x) * 4
				data[o] = int(clampf(n.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
				data[o + 1] = int(clampf(n.y * 0.5 + 0.5, 0.0, 1.0) * 255.0)
				data[o + 2] = int(clampf(n.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
				data[o + 3] = int(d * 255.0)
	return _finish(Image.create_from_data(w, w, false, Image.FORMAT_RGBA8, data))


# ---------------------------------------------------------------- fire
## 4 flame puffs in a 2x2 grid (one channel: how hot/bright). Ragged tongues with a dense core.
static func _fire_atlas(cell: int) -> ImageTexture:
	var w := cell * 2
	var data := PackedByteArray()
	data.resize(w * w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var half := cell * 0.5
	for v in 4:
		var noise := _noise(300 + v * 13, 4.5 / cell, 4, FastNoiseLite.FRACTAL_RIDGED)
		var soft := _noise(500 + v * 17, 2.5 / cell, 3)
		var hf := PackedFloat32Array()
		hf.resize(cell * cell)
		for b in 7:
			var r := cell * (rng.randf_range(0.2, 0.26) if b == 0 else rng.randf_range(0.1, 0.19))
			var ang := rng.randf() * TAU
			var dd := 0.0 if b == 0 else sqrt(rng.randf()) * (half * 0.85 - r)
			var cx := half + cos(ang) * dd
			var cy := half + sin(ang) * dd
			var r2 := r * r
			for y in range(maxi(0, int(cy - r)), mini(cell, int(cy + r) + 2)):
				var dy := y + 0.5 - cy
				for x in range(maxi(0, int(cx - r)), mini(cell, int(cx + r) + 2)):
					var dx := x + 0.5 - cx
					var d2 := dx * dx + dy * dy
					if d2 < r2:
						var hh := sqrt(1.0 - d2 / r2)
						var i := y * cell + x
						hf[i] = maxf(hf[i], hh)
		var ox := (v % 2) * cell
		var oy := (v >> 1) * cell
		for y in cell:
			for x in cell:
				var e := Vector2(x + 0.5 - half, y + 0.5 - half).length() / half
				var edge := 1.0 - smoothstep(0.75, 0.98, e)
				var nz := noise.get_noise_2d(x, y) * 0.5 + 0.5
				var ns := soft.get_noise_2d(x, y)
				var val := clampf((hf[y * cell + x] * 0.95 + (nz - 0.45) * 0.9 + ns * 0.25 - 0.08) / 0.75, 0.0, 1.0)
				val = pow(val, 1.25) * edge
				data[(oy + y) * w + ox + x] = int(val * 255.0)
	return _finish(Image.create_from_data(w, w, false, Image.FORMAT_L8, data))


# ---------------------------------------------------------------- muzzle flash
## 512 x 128, one channel: [star A][star B][flame A][flame B]. Stars are the flash seen from the front,
## flames are the tongue of fire seen from the side (muzzle at the top row, tip at the bottom).
static func _flash_atlas(cell: int) -> ImageTexture:
	var w := cell * 4
	var data := PackedByteArray()
	data.resize(w * cell)
	var half := cell * 0.5
	for v in 2:
		var noise := _noise(700 + v * 3, 6.0 / cell, 3)
		var spikes := 5 + v
		var phase := 0.4 * v
		for y in cell:
			for x in cell:
				var px := (x + 0.5 - half) / half
				var py := (y + 0.5 - half) / half
				var r := sqrt(px * px + py * py)
				var a := atan2(py, px)
				var nz := noise.get_noise_2d(x, y)
				var sp := pow(absf(cos(a * spikes * 0.5 + phase)), 10.0)
				var val := exp(-r / 0.09) + 0.45 * exp(-r / 0.28) + sp * exp(-r / (0.28 + 0.2 * nz)) * 0.9
				val *= (0.85 + 0.3 * nz) * (1.0 - smoothstep(0.75, 1.0, r))
				data[y * w + v * cell + x] = int(clampf(val, 0.0, 1.0) * 255.0)
	for v in 2:
		var noise := _noise(900 + v * 5, 5.0 / cell, 4)
		for y in cell:
			for x in cell:
				var u := (x + 0.5 - half) / half
				var t := (y + 0.5) / cell
				var nz := noise.get_noise_2d(x, y * 0.6)
				var width := (0.16 + 0.75 * sqrt(t)) * (1.0 - pow(t, 2.5)) * (0.85 + 0.35 * nz) + 0.02
				var val := exp(-(u * u) / (width * width) * 2.2) * pow(1.0 - t, 0.9) * (0.8 + 0.45 * nz)
				val += exp(-t * 7.0) * exp(-u * u * 18.0) * 0.8
				val *= (1.0 - smoothstep(0.85, 1.0, absf(u))) * (1.0 - smoothstep(0.92, 1.0, t))
				data[y * w + (2 + v) * cell + x] = int(clampf(val, 0.0, 1.0) * 255.0)
	return _finish(Image.create_from_data(w, cell, false, Image.FORMAT_L8, data))


# ---------------------------------------------------------------- track and tyre marks
## Albedo (dark churned soil, alpha = where the ground was pressed), normal (pads/grooves pressed in, soil
## squeezed up between them and pushed into low walls at the sides) and two ORM maps: dry, and wet (shiny
## water in the ruts). Both ends fade out so marks laid one after another blend together.
static func _track_set(kind: String) -> void:
	var tw := 128 if kind == "track" else 64
	var th := 256
	var h := PackedFloat32Array()
	h.resize(tw * th)
	var depth := PackedFloat32Array()
	depth.resize(tw * th)
	var alpha := PackedFloat32Array()
	alpha.resize(tw * th)
	var mott := PackedFloat32Array()
	mott.resize(tw * th)
	var noise := _noise(1300 if kind == "track" else 1400, 0.045, 4)
	var fine := _noise(1500, 0.2, 2)
	var wob := _noise(1600, 0.03, 2)
	for y in th:
		var v := (y + 0.5) / th
		var ends := smoothstep(0.0, 0.16, v) * (1.0 - smoothstep(0.84, 1.0, v))
		for x in tw:
			var u := (x + 0.5) / tw
			var cu := absf(u - 0.5) * 2.0
			var nz := noise.get_noise_2d(x, y)
			var nf := fine.get_noise_2d(x, y)
			var rut := 1.0 - smoothstep(0.66 + nz * 0.12, 0.9 + nz * 0.08, cu)
			var berm := exp(-pow((cu - 0.93 - nz * 0.05) / 0.09, 2.0))
			var press := 0.0
			if kind == "track":
				var pitch := th / 6.0
				var pv := fposmod(y + wob.get_noise_2d(x, y) * 10.0, pitch) / pitch
				var ridge := smoothstep(0.0, 0.12, pv) * (1.0 - smoothstep(0.2, 0.34, pv))
				var horn := exp(-pow(cu / 0.06, 2.0))
				press = 0.8 - 0.38 * ridge * (0.8 + 0.4 * nf) - 0.12 * horn
			else:
				var sv := fposmod(cu * 0.45 + v * 9.0 + wob.get_noise_2d(x, y) * 0.15, 1.0)
				var groove := smoothstep(0.0, 0.12, sv) * (1.0 - smoothstep(0.3, 0.45, sv))
				var rib := exp(-pow(cu / 0.08, 2.0))
				press = 0.72 - 0.35 * groove - 0.2 * rib
			var i := y * tw + x
			h[i] = -rut * press + berm * 0.55 + nz * 0.12 + nf * 0.06
			depth[i] = rut * press
			mott[i] = nz
			alpha[i] = clampf(maxf(rut * (0.78 + 0.25 * press), berm * 0.65) + nf * 0.15, 0.0, 1.0) * ends
	var alb := PackedByteArray()
	alb.resize(tw * th * 4)
	var nrm := PackedByteArray()
	nrm.resize(tw * th * 3)
	var dry := PackedByteArray()
	dry.resize(tw * th * 3)
	var wet := PackedByteArray()
	wet.resize(tw * th * 3)
	var strength := 6.0 if kind == "track" else 5.0
	for y in th:
		for x in tw:
			var i := y * tw + x
			var d := depth[i]
			var n := _normal_at(h, tw, th, x, y, strength)
			var shade := (0.72 + 0.28 * (1.0 - d)) * (0.85 + 0.3 * mott[i])
			alb[i * 4] = int(clampf(255.0 * 0.36 * shade, 0.0, 255.0))
			alb[i * 4 + 1] = int(clampf(255.0 * 0.28 * shade, 0.0, 255.0))
			alb[i * 4 + 2] = int(clampf(255.0 * 0.2 * shade, 0.0, 255.0))
			alb[i * 4 + 3] = int(255.0 * alpha[i])
			nrm[i * 3] = int(clampf(n.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			nrm[i * 3 + 1] = int(clampf(n.y * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			nrm[i * 3 + 2] = int(clampf(n.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			var ao := 1.0 - 0.4 * d
			dry[i * 3] = int(255.0 * ao)
			dry[i * 3 + 1] = int(255.0 * 0.95)
			dry[i * 3 + 2] = 0
			# wet: the deepest parts hold a little water (shiny patches), the rest is damp
			var puddle := smoothstep(0.55, 0.85, d + mott[i] * 0.35)
			wet[i * 3] = int(255.0 * ao)
			wet[i * 3 + 1] = int(255.0 * lerpf(0.86, 0.5, puddle))
			wet[i * 3 + 2] = 0
	_cache[kind + "_albedo"] = _finish(Image.create_from_data(tw, th, false, Image.FORMAT_RGBA8, alb))
	_cache[kind + "_normal"] = _finish(Image.create_from_data(tw, th, false, Image.FORMAT_RGB8, nrm))
	_cache[kind + "_orm_dry"] = _finish(Image.create_from_data(tw, th, false, Image.FORMAT_RGB8, dry))
	_cache[kind + "_orm_wet"] = _finish(Image.create_from_data(tw, th, false, Image.FORMAT_RGB8, wet))


# ---------------------------------------------------------------- scorch marks and bullet holes
## A blast scorch with a shallow crater and rim (kind "scorch") or a small bullet crater (kind "hole").
static func _crater_set(kind: String, sz: int) -> void:
	var h := PackedFloat32Array()
	h.resize(sz * sz)
	var alb := PackedByteArray()
	alb.resize(sz * sz * 4)
	var noise := _noise(1700 if kind == "scorch" else 1800, 5.0 / sz, 4)
	var fine := _noise(1900, 20.0 / sz, 2)
	var half := sz * 0.5
	var crater_r := 0.3 if kind == "scorch" else 0.28
	for y in sz:
		for x in sz:
			var px := (x + 0.5 - half) / half
			var py := (y + 0.5 - half) / half
			var nz := noise.get_noise_2d(x, y)
			var nf := fine.get_noise_2d(x, y)
			var r := sqrt(px * px + py * py) * (1.0 + nz * 0.12)
			var a := atan2(py, px)
			var rays := pow(absf(sin(a * 7.0 + nz * 4.0)), 5.0) * pow(absf(sin(a * 3.0 + 1.3)), 2.0)
			var bowl := 1.0 - pow(minf(r / crater_r, 1.0), 2.0)
			var rim := exp(-pow((r - crater_r * 1.15) / (crater_r * 0.25), 2.0))
			var i := y * sz + x
			h[i] = -bowl * 0.9 + rim * 0.4 + nz * 0.12 + nf * 0.05 * (1.0 - r)
			var al: float
			var col: Color
			if kind == "scorch":
				al = clampf(1.0 - smoothstep(0.3, 0.92, r - rays * 0.25 + nf * 0.08), 0.0, 1.0)
				var burn := clampf(1.0 - r * 1.3 + nz * 0.3, 0.0, 1.0)
				col = Color(0.11, 0.085, 0.065).lerp(Color(0.025, 0.022, 0.02), burn)
			else:
				al = clampf(1.0 - smoothstep(0.35, 0.85, r + nf * 0.1), 0.0, 1.0)
				col = Color(0.16, 0.13, 0.1).lerp(Color(0.03, 0.025, 0.02), clampf(bowl * 1.2, 0.0, 1.0))
			alb[i * 4] = int(col.r * 255.0)
			alb[i * 4 + 1] = int(col.g * 255.0)
			alb[i * 4 + 2] = int(col.b * 255.0)
			alb[i * 4 + 3] = int(al * 255.0)
	var nrm := PackedByteArray()
	nrm.resize(sz * sz * 3)
	var strength := sz * 0.05
	for y in sz:
		for x in sz:
			var n := _normal_at(h, sz, sz, x, y, strength)
			var i := (y * sz + x) * 3
			nrm[i] = int(clampf(n.x * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			nrm[i + 1] = int(clampf(n.y * 0.5 + 0.5, 0.0, 1.0) * 255.0)
			nrm[i + 2] = int(clampf(n.z * 0.5 + 0.5, 0.0, 1.0) * 255.0)
	_cache[kind + "_albedo"] = _finish(Image.create_from_data(sz, sz, false, Image.FORMAT_RGBA8, alb))
	_cache[kind + "_normal"] = _finish(Image.create_from_data(sz, sz, false, Image.FORMAT_RGB8, nrm))


# ---------------------------------------------------------------- meshes
static func _quad() -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	return q


## The billboard for puffs and flames: an octagon around the round picture instead of a square, so the GPU
## fills about 17% fewer empty pixels. UV 0..1 as on a quad (the shaders place corners from the UV).
static func _octagon() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.5 / cos(PI / 8.0)
	var pts: Array[Vector2] = []
	for i in 8:
		var a := PI / 8.0 + i * PI / 4.0
		pts.append(Vector2(cos(a), sin(a)) * r)
	for i in 8:
		for p: Vector2 in [Vector2.ZERO, pts[i], pts[(i + 1) % 8]]:
			var uv := Vector2(clampf(p.x + 0.5, 0.0, 1.0), clampf(0.5 - p.y, 0.0, 1.0))
			st.set_normal(Vector3(0, 0, 1))
			st.set_uv(uv)
			st.add_vertex(Vector3(uv.x - 0.5, 0.5 - uv.y, 0.0))
	return st.commit()


## A lumpy low-poly rock, about 1 m across, flat shaded (debris, clods, chips, splinters when stretched).
static func _rock_mesh() -> ArrayMesh:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var vs: Array[Vector3] = [
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
	var faces := [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5],
		[2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]]
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in vs.size():
		vs[i] = vs[i].normalized() * 0.5 * rng.randf_range(0.7, 1.15) * Vector3(1.0, 0.8, 1.1)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in faces:
		var a: Vector3 = vs[f[0]]
		var b: Vector3 = vs[f[1]]
		var c: Vector3 = vs[f[2]]
		var n := (c - a).cross(b - a).normalized()
		if n.dot(a + b + c) < 0.0:
			n = -n
			var tmp := b
			b = c
			c = tmp
		st.set_normal(n)
		st.add_vertex(a)
		st.set_normal(n)
		st.add_vertex(c)
		st.set_normal(n)
		st.add_vertex(b)
	return st.commit()


## Muzzle flash: a star quad across the barrel at the muzzle plus two crossed flame quads stretching forward
## along -Z (1 m long, 0.7 m wide before scaling). UV.x: star in 0..0.25, flame in 0.5..0.75 (the shader
## shifts to the second picture of each).
static func _flash_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads := [
		# corners (4), normal, uv rect (u0, u1)
		[Vector3(-0.5, 0.5, -0.05), Vector3(0.5, 0.5, -0.05), Vector3(0.5, -0.5, -0.05), Vector3(-0.5, -0.5, -0.05), Vector3(0, 0, -1), 0.0, 0.25],
		[Vector3(0, 0.35, 0.0), Vector3(0, -0.35, 0.0), Vector3(0, -0.35, -1.0), Vector3(0, 0.35, -1.0), Vector3(1, 0, 0), 0.5, 0.75],
		[Vector3(-0.35, 0, 0.0), Vector3(0.35, 0, 0.0), Vector3(0.35, 0, -1.0), Vector3(-0.35, 0, -1.0), Vector3(0, 1, 0), 0.5, 0.75]]
	for q in quads:
		var n: Vector3 = q[4]
		var u0: float = q[5]
		var u1: float = q[6]
		var uvs: Array[Vector2] = [Vector2(u0, 0), Vector2(u1, 0), Vector2(u1, 1), Vector2(u0, 1)]
		for idx: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(n)
			st.set_uv(uvs[idx])
			st.add_vertex(q[idx])
	return st.commit()
