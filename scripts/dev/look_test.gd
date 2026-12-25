extends Node3D
## Dev scene for the world's look: builds a small test battlefield (hills, a river with a ford, mud, a dirt road,
## forest, a mesa with cliffs, a beach for the island), lights it, scatters props, saves screenshots and quits.
##   godot --path . res://scenes/dev/look_test.tscn -- --biome=temperate --shot=/path/name.png [--views=ground,air] [--perf]
## Views: ground river air high village bunker base props defence box forest beach mesa.
## --perf prints median frame times (run with --always-on-top --disable-vsync); extra flags for profiling:
## --pviews=a,b --onemm (one MultiMesh per species, like terrain.gd) --notrees --nograss --nowater --noshadow
## --nossao --nossil --nossr --noglow --empty --atlas=N --shadowdist=M --pcf=N --cards=0.5 --quality=0..2
## Each view is saved as name_<view>.png. --perf prints frame times instead (vsync off).

const Look := preload("res://scripts/battle/look.gd")
const PROPS_PATH := "res://scripts/battle/props.gd"

const SIZE := 1024.0          # the test map is SIZE metres across
const CELL := 4.0
const N := 257                # vertices per side
const SPLAT := 256            # one splat pixel per cell, like the real map

var biome := "temperate"
var quality := 2
var water_level := 4.0
var heights := PackedFloat32Array()
var splat_img: Image
var props = null
var cam: Camera3D
var sun: DirectionalLight3D
var env_node: WorldEnvironment
var n_hills := FastNoiseLite.new()
var n_detail := FastNoiseLite.new()
var n_ridge := FastNoiseLite.new()
var n_forest := FastNoiseLite.new()
var n_mud := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var road := PackedVector2Array()
var places := []              # [Vector3 position, radius] kept clear of trees
var timings := {}


func _args() -> Dictionary:
	var out := {}
	for a in OS.get_cmdline_user_args():
		var s: String = a
		if s.begins_with("--"):
			var eq := s.find("=")
			if eq >= 0:
				out[s.substr(2, eq - 2)] = s.substr(eq + 1)
			else:
				out[s.substr(2)] = "1"
	return out


func _ready() -> void:
	var args := _args()
	biome = str(args.get("biome", "temperate"))
	quality = int(args.get("quality", "2"))
	rng.seed = 1234
	match biome:
		"desert": water_level = -60.0
		"jungle": water_level = 5.0
		"island": water_level = 2.0
		_: water_level = 4.0
	var t0 := Time.get_ticks_msec()
	if ResourceLoader.exists(PROPS_PATH):
		props = load(PROPS_PATH)
		if args.has("cards"):
			props.Trees.card_scale = float(args["cards"])
	_noises()
	_heights()
	_splat()
	var t1 := Time.get_ticks_msec()
	_lighting()
	var t2 := Time.get_ticks_msec()
	_ground()
	_water()
	var t3 := Time.get_ticks_msec()
	_props()
	var t4 := Time.get_ticks_msec()
	print("test world: heights+splat %d ms, environment %d ms, ground+water material %d ms, props %d ms" % [t1 - t0, t2 - t1, t3 - t2, t4 - t3])
	for k in timings:
		print("  ", k, ": ", timings[k], " ms")
	cam = Camera3D.new()
	cam.fov = 70.0
	cam.far = 6000.0
	cam.near = 0.1
	add_child(cam)
	cam.current = true
	if args.has("ab"):
		_ab.call_deferred()
	elif args.has("perf"):
		_perf.call_deferred()
	else:
		_shots.call_deferred(str(args.get("shot", "/tmp/look.png")), str(args.get("views", "ground,air")).split(","))


# ---------------------------------------------------------------- the test terrain
func _noises() -> void:
	n_hills.seed = 7
	n_hills.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_hills.frequency = 1.0 / 420.0
	n_hills.fractal_octaves = 5
	n_detail.seed = 8
	n_detail.frequency = 1.0 / 60.0
	n_detail.fractal_octaves = 3
	n_ridge.seed = 9
	n_ridge.frequency = 1.0 / 300.0
	n_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_ridge.fractal_octaves = 5
	n_forest.seed = 10
	n_forest.frequency = 1.0 / 160.0
	n_forest.fractal_octaves = 3
	n_mud.seed = 11
	n_mud.frequency = 1.0 / 70.0
	n_mud.fractal_octaves = 3


func river_x(z: float) -> float:
	return -60.0 + 70.0 * sin(z / 190.0) + 18.0 * sin(z / 63.0 + 1.0)


func _heights() -> void:
	heights.resize(N * N)
	var hills := 18.0
	var edge_mount := 160.0
	if biome == "mountains":
		hills = 30.0
		edge_mount = 320.0
	elif biome == "desert":
		hills = 14.0
	for zi in N:
		var z := -SIZE * 0.5 + zi * CELL
		for xi in N:
			var x := -SIZE * 0.5 + xi * CELL
			var h := 14.0 + hills * n_hills.get_noise_2d(x, z) + 2.5 * n_detail.get_noise_2d(x, z)
			if biome == "desert":
				# dunes: long ridges across the wind
				var dn := n_ridge.get_noise_2d(x * 1.8 + z * 0.6, z * 0.9)
				h += maxf(dn, -0.2) * 9.0
			# a mesa with cliffs north-east of the river
			var md := Vector2(x - 210.0, z + 170.0).length()
			h += (1.0 - smoothstep(70.0, 95.0, md + 12.0 * n_detail.get_noise_2d(x * 2.0, z * 2.0))) * 34.0
			# mountains around the edge for the skyline
			var r := maxf(absf(x), absf(z))
			var e := smoothstep(330.0, 500.0, r)
			h += e * edge_mount * (0.55 + 0.45 * n_ridge.get_noise_2d(x, z))
			# the island: the east side runs down into the sea
			if biome == "island":
				var sea := smoothstep(120.0, 300.0, x + 25.0 * n_detail.get_noise_2d(x, z))
				h = lerpf(h, -9.0, sea)
				h -= e * edge_mount * sea
			# the river (dry in the desert) with flat banks
			var dx := absf(x - river_x(z))
			var half := 14.0 + 5.0 * sin(z / 90.0)
			if dx < half + 30.0:
				var bed := water_level - 2.6 if water_level > -50.0 else 5.0
				var bank := (water_level + 0.7) if water_level > -50.0 else 8.0
				var t := smoothstep(half * 0.45, half + 30.0, dx)
				var target := lerpf(bed, maxf(bank, h), t)
				h = lerpf(target, h, smoothstep(half + 10.0, half + 30.0, dx))
			heights[zi * N + xi] = h
	# a road from the south-west to the north-east, through a ford
	road.clear()
	var z := -SIZE * 0.5 + 60.0
	while z < SIZE * 0.5 - 60.0:
		var x := -200.0 + 150.0 * sin(z / 260.0) + z * 0.35
		road.append(Vector2(x, z))
		z += 3.0
	# road heights come from the untouched ground, smoothed along the road (never from a stamp before it)
	var raw := PackedFloat32Array()
	for p in road:
		var h0 := height_at(p.x, p.y)
		raw.append(maxf(h0, water_level - 0.5) if water_level > -50.0 else h0)
	for i in road.size():
		var s := 0.0
		var c := 0
		for j in range(maxi(0, i - 6), mini(road.size(), i + 7)):
			s += raw[j]
			c += 1
		_flatten(road[i].x, road[i].y, 5.0, 5.0, s / c)
	# a flat village spot and a bunker spot
	places = [[Vector3(110, 0, 120), 34.0], [Vector3(-170, 0, -40), 20.0], [Vector3(-330, 0, 170), 62.0]]
	for pl in places:
		var c: Vector3 = pl[0]
		_flatten(c.x, c.z, pl[1], 16.0, maxf(height_at(c.x, c.z), water_level + 4.0))


func _flatten(cx: float, cz: float, r: float, blend: float, target: float) -> void:
	var tgt := target
	if tgt < -0.5:
		tgt = height_at(cx, cz)
		if water_level > -50.0:
			tgt = maxf(tgt, water_level - 0.5)
	var x0 := clampi(int((cx - r - blend + SIZE * 0.5) / CELL), 0, N - 1)
	var x1 := clampi(int((cx + r + blend + SIZE * 0.5) / CELL) + 1, 0, N - 1)
	var z0 := clampi(int((cz - r - blend + SIZE * 0.5) / CELL), 0, N - 1)
	var z1 := clampi(int((cz + r + blend + SIZE * 0.5) / CELL) + 1, 0, N - 1)
	for zi in range(z0, z1 + 1):
		for xi in range(x0, x1 + 1):
			var d := Vector2(-SIZE * 0.5 + xi * CELL - cx, -SIZE * 0.5 + zi * CELL - cz).length()
			var t := 1.0 - smoothstep(r, r + blend, d)
			var k := zi * N + xi
			heights[k] = lerpf(heights[k], tgt, t)


func height_at(x: float, z: float) -> float:
	var fx := clampf((x + SIZE * 0.5) / CELL, 0.0, N - 1.001)
	var fz := clampf((z + SIZE * 0.5) / CELL, 0.0, N - 1.001)
	var xi := int(fx)
	var zi := int(fz)
	var tx := fx - xi
	var tz := fz - zi
	var a := lerpf(heights[zi * N + xi], heights[zi * N + xi + 1], tx)
	var b := lerpf(heights[(zi + 1) * N + xi], heights[(zi + 1) * N + xi + 1], tx)
	return lerpf(a, b, tz)


func normal_at(x: float, z: float) -> Vector3:
	var e := CELL
	return Vector3(height_at(x - e, z) - height_at(x + e, z), 2.0 * e, height_at(x, z - e) - height_at(x, z + e)).normalized()


func _splat() -> void:
	var data := PackedByteArray()
	data.resize(SPLAT * SPLAT * 4)
	var mud_amt := 0.55
	match biome:
		"jungle": mud_amt = 1.0
		"desert": mud_amt = 0.0
		"snow": mud_amt = 0.35
		"island": mud_amt = 0.25
	var cut := {"jungle": -0.05, "desert": 0.6, "snow": 0.12, "mountains": 0.1, "island": 0.15}.get(biome, 0.18) as float
	for zi in SPLAT:
		var z := -SIZE * 0.5 + (zi + 0.5) * CELL
		for xi in SPLAT:
			var x := -SIZE * 0.5 + (xi + 0.5) * CELL
			var h := height_at(x, z)
			var mud := 0.0
			var sand := 0.0
			if water_level > -50.0:
				var above := h - water_level
				if above < 3.5 and above > -0.6:
					mud = maxf(mud, (1.0 - above / 3.5) * mud_amt)
					if biome == "island" or biome == "desert":
						sand = maxf(sand, 1.0 - above / 3.5)
				if above <= -0.6:
					sand = maxf(sand, 0.8)
			var lowness := 1.0 - smoothstep(water_level + 2.0, water_level + 25.0, h)
			mud = maxf(mud, clampf((n_mud.get_noise_2d(x, z) - 0.15) * 3.0, 0.0, 1.0) * mud_amt * (0.35 + 0.65 * lowness))
			if biome == "desert" and absf(x - river_x(z)) < 38.0:
				sand = 1.0
			if biome == "island" and h < water_level + 4.0:
				sand = maxf(sand, 1.0 - smoothstep(water_level + 2.0, water_level + 4.0, h))
			var forest := clampf((n_forest.get_noise_2d(x, z) - cut) * 4.0, 0.0, 1.0)
			var k := (zi * SPLAT + xi) * 4
			data[k] = int(clampf(mud, 0.0, 1.0) * 255.0)
			data[k + 1] = 0
			data[k + 2] = int(clampf(sand, 0.0, 1.0) * 255.0)
			data[k + 3] = int(forest * 255.0)
	for p in road:
		_stamp(data, p.x, p.y, 4.5, 1, 1.0)
	# churned mud where tanks have been fighting near the ford
	var ford := _ford()
	if mud_amt > 0.0:
		_stamp(data, ford.x + 25.0, ford.y - 10.0, 18.0, 0, 0.6 * mud_amt + 0.25)
	for pl in places:
		var c: Vector3 = pl[0]
		_stamp(data, c.x, c.z, pl[1] * 0.6, 1, 0.55)
	splat_img = Image.create_from_data(SPLAT, SPLAT, false, Image.FORMAT_RGBA8, data)


func _stamp(data: PackedByteArray, cx: float, cz: float, r: float, ch: int, amount: float) -> void:
	var x0 := clampi(int((cx - r + SIZE * 0.5) / CELL), 0, SPLAT - 1)
	var x1 := clampi(int((cx + r + SIZE * 0.5) / CELL) + 1, 0, SPLAT - 1)
	var z0 := clampi(int((cz - r + SIZE * 0.5) / CELL), 0, SPLAT - 1)
	var z1 := clampi(int((cz + r + SIZE * 0.5) / CELL) + 1, 0, SPLAT - 1)
	for zi in range(z0, z1 + 1):
		for xi in range(x0, x1 + 1):
			var d := Vector2(-SIZE * 0.5 + (xi + 0.5) * CELL - cx, -SIZE * 0.5 + (zi + 0.5) * CELL - cz).length()
			var t := (1.0 - smoothstep(r * 0.6, r, d)) * amount
			if t <= 0.0:
				continue
			var k := (zi * SPLAT + xi) * 4 + ch
			data[k] = maxi(data[k], int(t * 255.0))
			if ch == 1:
				data[(zi * SPLAT + xi) * 4 + 3] = int(data[(zi * SPLAT + xi) * 4 + 3] * (1.0 - t))


## Where the road crosses the river.
func _ford() -> Vector2:
	var best := Vector2.ZERO
	var bd := 1e9
	for p in road:
		var d := absf(p.x - river_x(p.y))
		if d < bd:
			bd = d
			best = p
	return best


# ---------------------------------------------------------------- building the scene
func _lighting() -> void:
	env_node = WorldEnvironment.new()
	env_node.environment = Look.make_environment(biome, quality)
	add_child(env_node)
	sun = DirectionalLight3D.new()
	add_child(sun)
	Look.setup_sun(sun, biome, quality)


func _ground() -> void:
	var tex := ImageTexture.create_from_image(splat_img)
	var mat := Look.terrain_material(biome, tex, SIZE, water_level)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	verts.resize(N * N)
	norms.resize(N * N)
	uvs.resize(N * N)
	for zi in N:
		for xi in N:
			var x := -SIZE * 0.5 + xi * CELL
			var z := -SIZE * 0.5 + zi * CELL
			var k := zi * N + xi
			verts[k] = Vector3(x, heights[k], z)
			norms[k] = normal_at(x, z)
			uvs[k] = Vector2(x / SIZE + 0.5, z / SIZE + 0.5)
	for zi in N - 1:
		for xi in N - 1:
			var a := zi * N + xi
			idx.append_array([a, a + 1, a + N, a + 1, a + N + 1, a + N])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	add_child(mi)
	# a tank-sized box to check shadows sit right under things
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(3.6, 2.2, 7.4)
	box.mesh = bm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = Color(0.33, 0.36, 0.26)
	sm.roughness = 0.7
	box.material_override = sm
	var f := _ford()
	var bp := Vector3(f.x + 30.0, 0.0, f.y - 22.0)
	bp.y = height_at(bp.x, bp.z) + 1.1
	box.position = bp
	box.rotation.y = 0.5
	add_child(box)


func _water() -> void:
	if water_level < -50.0 or _args().has("nowater"):
		return
	var mi := MeshInstance3D.new()
	mi.mesh = Look.water_plane_mesh()
	mi.material_override = Look.water_material(biome)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, water_level, 0)
	if biome == "island":
		mi.scale = Vector3(3, 1, 3)
	add_child(mi)


func _clear(x: float, z: float, r: float) -> bool:
	for pl in places:
		var c: Vector3 = pl[0]
		if Vector2(x - c.x, z - c.z).length() < float(pl[1]) + r:
			return false
	for i in range(0, road.size(), 2):
		if road[i].distance_to(Vector2(x, z)) < 7.0 + r:
			return false
	return true


func _splat_at(x: float, z: float) -> Color:
	var px := clampi(int((x + SIZE * 0.5) / CELL), 0, SPLAT - 1)
	var pz := clampi(int((z + SIZE * 0.5) / CELL), 0, SPLAT - 1)
	return splat_img.get_pixel(px, pz)


func _props() -> void:
	if props == null:
		return
	var t := Time.get_ticks_msec()
	# trees
	var tv: int = props.tree_variants(biome)
	var lists := []
	for v in tv:
		lists.append([])
	var cut := {"jungle": -0.05, "desert": 0.6, "snow": 0.12, "mountains": 0.1, "island": 0.15}.get(biome, 0.18) as float
	var step := 8.0 if biome == "jungle" else 11.0
	var z := -SIZE * 0.5 + 20.0
	while z < SIZE * 0.5 - 20.0:
		var x := -SIZE * 0.5 + 20.0
		while x < SIZE * 0.5 - 20.0:
			var jx := x + rng.randf_range(-step * 0.45, step * 0.45)
			var jz := z + rng.randf_range(-step * 0.45, step * 0.45)
			var dense := clampf((n_forest.get_noise_2d(jx, jz) - cut) * 4.0, 0.0, 1.0)
			var chance := 0.85 * dense + 0.015
			if biome == "desert":
				chance = 0.004 + (0.3 if absf(jx - river_x(jz)) < 60.0 else 0.0)
			if rng.randf() < chance:
				var h := height_at(jx, jz)
				if h > water_level + 0.8 and normal_at(jx, jz).y > 0.78 and _clear(jx, jz, 4.0) and _splat_at(jx, jz).g < 0.25:
					var s := rng.randf_range(0.8, 1.25)
					lists[rng.randi() % tv].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(jx, h - 0.15, jz)))
			x += step
		z += step
	var tm := Time.get_ticks_msec()
	var total := 0
	for v in tv:
		var mesh: Mesh = props.tree_mesh(biome, v)
		_mm(mesh, lists[v], true)
		total += lists[v].size()
	timings["tree meshes"] = Time.get_ticks_msec() - tm
	print("trees: ", total)
	# bushes
	tm = Time.get_ticks_msec()
	var bv: int = props.bush_variants(biome)
	lists = []
	for v in bv:
		lists.append([])
	for i in 2400:
		var x := rng.randf_range(-SIZE * 0.45, SIZE * 0.45)
		var zz := rng.randf_range(-SIZE * 0.45, SIZE * 0.45)
		if n_forest.get_noise_2d(x, zz) < cut - 0.15 and rng.randf() > 0.2:
			continue
		var h := height_at(x, zz)
		if h < water_level + 0.6 or normal_at(x, zz).y < 0.8 or not _clear(x, zz, 2.0):
			continue
		var s := rng.randf_range(0.7, 1.4)
		lists[rng.randi() % bv].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, h - 0.1, zz)))
	for v in bv:
		_mm(props.bush_mesh(biome, v), lists[v], true)
	timings["bush meshes"] = Time.get_ticks_msec() - tm
	# rocks
	tm = Time.get_ticks_msec()
	var rv: int = props.rock_variants()
	lists = []
	for v in rv:
		lists.append([])
	var placed := 0
	for i in 3000:
		if placed > 220:
			break
		var x := rng.randf_range(-SIZE * 0.45, SIZE * 0.45)
		var zz := rng.randf_range(-SIZE * 0.45, SIZE * 0.45)
		var h := height_at(x, zz)
		if h < water_level + 0.5 or not _clear(x, zz, 4.0):
			continue
		var steep := 1.0 - normal_at(x, zz).y
		if rng.randf() > 0.12 + steep * 3.0:
			continue
		var s := rng.randf_range(0.6, 1.6)
		var basis := Basis(Vector3(rng.randf(), 1.0, rng.randf()).normalized(), rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.6, 1.0), s))
		lists[rng.randi() % rv].append(Transform3D(basis, Vector3(x, h - 0.3 * s, zz)))
		placed += 1
	# a few boulders right by the ford for the close-up
	var f := _ford()
	for k in 5:
		var x := f.x + 18.0 + k * 7.0
		var zz := f.y + 14.0 + rng.randf_range(-6, 6)
		var s := rng.randf_range(0.5, 1.2)
		lists[k % rv].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * 0.8, s)), Vector3(x, height_at(x, zz) - 0.3 * s, zz)))
	for v in rv:
		_mm(props.rock_mesh(v), lists[v], true)
	timings["rock meshes"] = Time.get_ticks_msec() - tm
	# grass near the ford and the village (a fixed patch: the real map follows the camera)
	tm = Time.get_ticks_msec()
	var gm = props.grass_mesh(biome)
	if gm != null:
		var gl := []
		for c in [Vector2(f.x + 10.0, f.y - 30.0), Vector2(110, 120), Vector2(-170, -40)]:
			var g := 2.2
			for zi in 64:
				for xi in 64:
					var gx: float = c.x - 70.0 + xi * g + rng.randf() * g
					var gz: float = c.y - 70.0 + zi * g + rng.randf() * g
					var sp := _splat_at(gx, gz)
					if sp.g > 0.3 or sp.b > 0.5 or sp.r > 0.6:
						continue
					var h := height_at(gx, gz)
					if h < water_level + 0.3:
						continue
					var s := rng.randf_range(0.7, 1.3)
					gl.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(gx, h, gz)))
		_mm(gm, gl, false)
		print("grass clumps: ", gl.size())
	timings["grass"] = Time.get_ticks_msec() - tm
	# buildings and base props
	tm = Time.get_ticks_msec()
	var vc: Vector3 = places[0][0]
	var kinds := ["house", "barn", "house", "warehouse", "ruin"]
	for i in kinds.size():
		var a := float(i) / kinds.size() * TAU + 0.3
		var p := Vector3(vc.x + cos(a) * 24.0, 0, vc.z + sin(a) * 24.0)
		_put(props.building(kinds[i], biome), p, a + PI * 0.5)
	_put(props.flag_pole(0), vc, 0.0)
	var bc: Vector3 = places[1][0]
	_put(props.building("bunker", biome), bc + Vector3(-6, 0, 4), 0.4)
	_put(props.building("watchtower", biome), bc + Vector3(12, 0, -10), 0.0)
	var fl: Node3D = props.flag_pole(1)
	_put(fl, bc + Vector3(4, 0, 10), 0.0)
	props.set_flag(fl, 1, 0.6)
	for k in 3:
		_put(props.sandbag_wall(8.0), bc + Vector3(-14 + k * 9, 0, 16), 0.0)
	for k in 4:
		_put(props.tank_trap(), bc + Vector3(-18 + k * 6, 0, 24), rng.randf() * TAU)
	# a base corner in the far west: hangar, helipad, fuel tanks, camo net
	var base := Vector3(-330, 0, 170)
	_put(props.building("hangar", biome), base, 0.0)
	_put(props.helipad(), base + Vector3(45, 0, -10), 0.0)
	_put(props.fuel_tanks(), base + Vector3(-40, 0, 30), 0.3)
	_put(props.camo_net(), base + Vector3(40, 0, 30), 0.2)
	timings["buildings"] = Time.get_ticks_msec() - tm
	timings["props total"] = Time.get_ticks_msec() - t


func _put(n: Node3D, p: Vector3, yaw: float) -> void:
	if n == null:
		return
	p.y = height_at(p.x, p.z) - 0.1
	n.position = p
	n.rotation.y = yaw
	add_child(n)


func _mm(mesh: Mesh, ts: Array, shadows: bool) -> void:
	if mesh == null or ts.is_empty():
		return
	if not _args().has("onemm"):
		# split into 256 m chunks so the camera and each shadow cascade only draw the chunks they see
		var cells := {}
		for t in ts:
			var o: Vector3 = (t as Transform3D).origin
			var key := Vector2i(floori(o.x / 256.0), floori(o.z / 256.0))
			if not cells.has(key):
				cells[key] = []
			cells[key].append(t)
		for key in cells:
			_mm_one(mesh, cells[key], shadows)
		return
	_mm_one(mesh, ts, shadows)


func _mm_one(mesh: Mesh, ts: Array, shadows: bool) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = ts.size()
	for i in ts.size():
		mm.set_instance_transform(i, ts[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


# ---------------------------------------------------------------- views and screenshots
func _view(name: String) -> void:
	var f := _ford()
	match name:
		"ground":
			# a tank's view on the bank: over the churned mud, across the ford and down the river
			var p := Vector3(f.x + 42.0, 0, f.y - 30.0)
			p.y = height_at(p.x, p.z) + 3.0
			var look := Vector3(river_x(f.y + 120.0), water_level if water_level > -50.0 else height_at(f.x, f.y), f.y + 120.0)
			cam.global_position = p
			cam.look_at(look + Vector3(0, 6.0, 0))
		"river":
			var p := Vector3(river_x(f.y - 60.0) + 22.0, 0, f.y - 60.0)
			p.y = maxf(height_at(p.x, p.z), water_level) + 2.5
			cam.global_position = p
			cam.look_at(Vector3(river_x(f.y + 60.0), p.y - 2.0, f.y + 60.0))
		"air":
			cam.global_position = Vector3(f.x - 160.0, 150.0 + height_at(f.x, f.y), f.y - 220.0)
			cam.look_at(Vector3(f.x + 60.0, height_at(f.x, f.y), f.y + 60.0))
		"high":
			cam.global_position = Vector3(-420, 420, -420)
			cam.look_at(Vector3(60, 0, 60))
		"village":
			var c: Vector3 = places[0][0]
			var p := c + Vector3(-55, 0, -40)
			p.y = height_at(p.x, p.z) + 6.0
			cam.global_position = p
			cam.look_at(c + Vector3(0, height_at(c.x, c.z) + 4.0, 0))
		"bunker":
			var c: Vector3 = places[1][0]
			var p := c + Vector3(30, 0, 40)
			p.y = height_at(p.x, p.z) + 3.0
			cam.global_position = p
			cam.look_at(c + Vector3(0, height_at(c.x, c.z) + 3.0, 0))
		"base":
			var c := Vector3(-330, 0, 170)
			var p := c + Vector3(62, 0, -58)
			p.y = height_at(p.x, p.z) + 9.0
			cam.global_position = p
			cam.look_at(c + Vector3(0, height_at(c.x, c.z) + 6.0, 0))
		"box":
			# shadow check: the tank-sized box seen from the sun's side, close
			var f2 := _ford()
			var bp := Vector3(f2.x + 30.0, 0.0, f2.y - 22.0)
			bp.y = height_at(bp.x, bp.z)
			var to_sun := -sun.global_transform.basis.z
			var side := Vector3(to_sun.x, 0, to_sun.z).normalized()
			var p := bp + side.rotated(Vector3.UP, 2.0) * 12.0 + Vector3(0, 5.0, 0)
			cam.global_position = p
			cam.look_at(bp + Vector3(0, 0.5, 0))
		"props":
			# the base's corner: camo net, fuel tanks
			var c := Vector3(-330, 0, 170)
			var p := c + Vector3(62, 0, 52)
			p.y = height_at(p.x, p.z) + 4.0
			cam.global_position = p
			cam.look_at(c + Vector3(30, height_at(c.x, c.z) + 1.0, 28))
		"defence":
			# sandbags, tank traps and the bunker from a soldier's height
			var c: Vector3 = places[1][0]
			var p := c + Vector3(-4, 0, 34)
			p.y = height_at(p.x, p.z) + 1.8
			cam.global_position = p
			cam.look_at(c + Vector3(-4, height_at(c.x, c.z) + 1.0, 8))
		"forest":
			# into the woods from the edge of a clearing
			var best := Vector3.ZERO
			for i in 400:
				var x := rng.randf_range(-300, 300)
				var z := rng.randf_range(-300, 300)
				if n_forest.get_noise_2d(x, z) > 0.35 and height_at(x, z) > water_level + 1.0:
					best = Vector3(x, 0, z)
					break
			var p := best + Vector3(40, 0, 40)
			p.y = height_at(p.x, p.z) + 2.0
			cam.global_position = p
			cam.look_at(best + Vector3(0, height_at(best.x, best.z) + 6.0, 0))
		"beach":
			# looking out to sea over the beach (island), or east over the plain
			var p := Vector3(150, 0, 60)
			p.y = maxf(height_at(p.x, p.z), water_level) + 3.0
			cam.global_position = p
			cam.look_at(Vector3(420, maxf(water_level, 0.0) - 6.0, 140))
		"mesa":
			var p := Vector3(150, 0, -60)
			p.y = height_at(p.x, p.z) + 4.0
			cam.global_position = p
			cam.look_at(Vector3(210, height_at(210, -170) - 10.0, -170))


func _shots(path: String, views: Array) -> void:
	if _args().has("aa"):                 # --aa=msaa|smaa: the picture as High draws it, with both edge smoothers or only SMAA
		var vp := get_viewport()
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
		vp.scaling_3d_scale = 0.7
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		vp.msaa_3d = Viewport.MSAA_2X if _args()["aa"] == "msaa" else Viewport.MSAA_DISABLED
	for i in 4:
		await get_tree().process_frame
	for v in views:
		_view(v)
		if _args().has("fov"):
			cam.fov = float(_args()["fov"])          # as through a gunner's sight
		for i in 45:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var out: String = path.get_basename() + "_" + str(v) + ".png"
		img.save_png(out)
		print("saved ", out, " ", img.get_size())
	get_tree().quit()


## --ab: what each effect costs. Everything on, then one thing off, back and forth in ONE run, so a Mac that slows down as
## it gets warm slows both sides (separate runs of the same test differ by 6 ms).
func _ab() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var env := env_node.environment
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_2X if quality >= 1 else Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if quality >= 1 else Viewport.SCREEN_SPACE_AA_FXAA
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR
	vp.scaling_3d_scale = [0.6, 0.7, 0.8][quality]
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)
	var saa := vp.screen_space_aa
	var tests := {
		"ssao": func(on: bool) -> void: env.ssao_enabled = on,
		"glow": func(on: bool) -> void: env.glow_enabled = on,
		"shadows": func(on: bool) -> void: sun.shadow_enabled = on,
		"msaa": func(on: bool) -> void: vp.msaa_3d = Viewport.MSAA_2X if on else Viewport.MSAA_DISABLED,
		"smaa": func(on: bool) -> void: vp.screen_space_aa = saa if on else Viewport.SCREEN_SPACE_AA_DISABLED,
	}
	if quality >= 2:
		tests["ssil"] = func(on: bool) -> void: env.ssil_enabled = on
		tests["ssr"] = func(on: bool) -> void: env.ssr_enabled = on
	_view(str(_args().get("pviews", "ground")))
	for i in 60:
		await get_tree().process_frame
	for t in tests:
		var got := {true: [], false: []}
		for turn in 10:
			for on in [true, false]:
				tests[t].call(on)
				for i in 8:
					await get_tree().process_frame
				for i in 12:
					await get_tree().process_frame
					got[on].append(RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid()))
		tests[t].call(true)
		for on in got:
			got[on].sort()
		var a: float = got[true][got[true].size() / 2]
		var b: float = got[false][got[false].size() / 2]
		print("AB quality %d  %-9s on %.1f ms  off %.1f ms  costs %.1f ms" % [quality, t, a, b, a - b])
	get_tree().quit()


func _perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var a := _args()
	var env := env_node.environment
	if a.has("nossil"):
		env.ssil_enabled = false
	if a.has("nossr"):
		env.ssr_enabled = false
	if a.has("nossao"):
		env.ssao_enabled = false
	if a.has("noshadow"):
		sun.shadow_enabled = false
	if a.has("noglow"):
		env.glow_enabled = false
	if a.has("pcf"):
		RenderingServer.directional_soft_shadow_filter_set_quality(int(a["pcf"]))
	if a.has("atlas"):
		RenderingServer.directional_shadow_atlas_set_size(int(a["atlas"]), true)
	if a.has("shadowdist"):
		sun.directional_shadow_max_distance = float(a["shadowdist"])
	if a.has("empty"):
		for n in get_children():
			if n is GeometryInstance3D or (n is Node3D and not (n is Camera3D or n is DirectionalLight3D or n is WorldEnvironment)):
				n.visible = false
	for n in get_children():
		if n is MultiMeshInstance3D:
			if a.has("notrees"):
				n.visible = false
			if a.has("nograss") and (n as MultiMeshInstance3D).cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				n.visible = false
			if a.has("notreeshadow"):
				(n as MultiMeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	for v in str(a.get("pviews", "ground,air,forest,village")).split(","):
		_view(v)
		for i in 30:
			await get_tree().process_frame
		var times := []
		var cpu := []
		var gpu := []
		var last := Time.get_ticks_usec()
		var t0 := last
		while Time.get_ticks_usec() - t0 < 3000000:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			times.append((now - last) / 1000.0)
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			last = now
		cpu.sort()
		gpu.sort()
		print("   render cpu median %.2f ms, gpu median %.2f ms" % [cpu[cpu.size() / 2], gpu[gpu.size() / 2]])
		times.sort()
		var med: float = times[times.size() / 2]
		var p10: float = times[times.size() / 10]
		print("%s: median %.2f ms (%.0f fps), best10%% %.2f ms, %d draw calls, %.2f M triangles" % [v, med, 1000.0 / med, p10,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1e6])
	get_tree().quit()
