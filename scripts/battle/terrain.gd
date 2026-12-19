extends Node3D
## The battlefield: a 2 km heightmap with hills, a river with fords, mud, dirt roads, forests, villages,
## the two team bases (Red in the west, Blue in the east) and five capture flags A-E across the middle.
## Everything comes from the map's seed, so every computer on the Wi-Fi builds the same map.
##
## Looks come from look.gd (sky, terrain and water materials) and props.gd (trees, rocks, buildings), made by
## code too. Heights live in `heights` (N x N, 4 m apart) for quick look-ups by bots and spawns;
## the physics uses a HeightMapShape3D of the same numbers.

const GD := preload("res://scripts/data/game_data.gd")
const LOOK_PATH := "res://scripts/battle/look.gd"
const PROPS_PATH := "res://scripts/battle/props.gd"
const Town := preload("res://scripts/battle/town.gd")

const N := 513                    # vertices per side
const CELL := 4.0                 # metres between vertices
const HALF := 1024.0              # MAP_SIZE / 2
const CHUNK := 32                 # quads per mesh chunk side
const SPLAT := 512                # splat image size (one pixel per cell)
const CHUNK_M := 256.0            # trees, rocks and bushes are grouped in squares this big
const TREE_VIEW := 1300.0         # trees fade out beyond this (the haze hides them anyway)

var biome := "temperate"
var seed_value := 7
var heights := PackedFloat32Array()
var water_level := -100.0         # below everything = no water on this map
var splat_img: Image
var splat_tex: ImageTexture
var bases := [Vector3.ZERO, Vector3.ZERO]          # team -> base centre
var base_yaw := [0.0, 0.0]                         # the way each base faces the battle (radians)
var flags := []                                    # Vector3 for A..E
var roads := []                                    # Array of PackedVector2Array (x, z)
var trees := []                                    # [{p: Vector3, v: variant, mm: index into tree_mms, i: instance, r: radius, down: bool}]
var tree_mms := []                                 # MultiMeshInstance3D per variant
var _tree_grid := {}                               # Vector2i cell -> Array of tree indices
var _tree_body: RID
var _fall := []                                    # trees falling: [{t, idx, axis, base}]
var _grass: MultiMeshInstance3D
var _grass_center := Vector2(1e9, 1e9)
var _grass_seen := Vector2.ZERO
var _look = null
var _props = null
var _rng := RandomNumberGenerator.new()
var _n_base: FastNoiseLite
var _n_detail: FastNoiseLite
var _n_ridge: FastNoiseLite
var _n_forest: FastNoiseLite
var _n_mud: FastNoiseLite
var _river_off := 0.0
var _river_ph := [0.0, 0.0]
var has_river := true
var town := {}                                      # City Assault maps: the town's plan (town.gd), else empty
var _shape := {}
const LANDMARKS_PATH := "res://scripts/battle/landmarks.gd"
var landmarks := []                                 # a city's landmark nodes (landmarks.gd)
var breakable_props := []                           # [kind, node]: watchtowers, houses, hangars, landmarks (breakables.gd)
var town_buildings := []                            # [{id, kind, node, pos, yaw, city}] (town.gd place())


func build(map: Dictionary) -> void:
	biome = str(map.get("biome", "temperate"))
	_shape = map.get("shape", {})
	seed_value = int(map.get("seed", 7))
	_rng.seed = seed_value
	_look = load(LOOK_PATH) if ResourceLoader.exists(LOOK_PATH) else null
	_props = load(PROPS_PATH) if ResourceLoader.exists(PROPS_PATH) else null
	_make_noises()
	_layout()
	if _shape.get("river", true) == false:
		has_river = false
	if map.get("town", false) == true:
		has_river = false
		town = Town.plan(Vector2(-260.0, _rng.randf_range(-50.0, 50.0)), biome, seed_value, map.get("city", false) == true, map.get("landmarks", []))
		town["street_props"] = map.get("street_props", {})
	_gen_heights()
	_flatten_places()
	_paint_splat()
	_build_mesh()
	_build_collision()
	_build_water()
	_scatter_trees()
	_scatter_rocks_and_bushes()
	_place_buildings()
	_setup_grass()


# ---------------------------------------------------------------- noise and layout
func _make_noises() -> void:
	_n_base = FastNoiseLite.new()
	_n_base.seed = seed_value
	_n_base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_n_base.frequency = 1.0 / 650.0
	_n_base.fractal_type = FastNoiseLite.FRACTAL_FBM
	_n_base.fractal_octaves = 5
	_n_detail = FastNoiseLite.new()
	_n_detail.seed = seed_value + 11
	_n_detail.frequency = 1.0 / 90.0
	_n_detail.fractal_octaves = 3
	_n_ridge = FastNoiseLite.new()
	_n_ridge.seed = seed_value + 23
	_n_ridge.frequency = 1.0 / 420.0
	_n_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_n_ridge.fractal_octaves = 4
	_n_forest = FastNoiseLite.new()
	_n_forest.seed = seed_value + 37
	_n_forest.frequency = 1.0 / 260.0
	_n_forest.fractal_octaves = 3
	_n_mud = FastNoiseLite.new()
	_n_mud.seed = seed_value + 51
	_n_mud.frequency = 1.0 / 70.0
	_n_mud.fractal_octaves = 3


## Bases, flags and the river's path.
func _layout() -> void:
	bases = [Vector3(-640, 0, _rng.randf_range(-120, 120)), Vector3(640, 0, _rng.randf_range(-120, 120))]
	base_yaw = [-PI / 2.0, PI / 2.0]    # Red faces +X (east), Blue faces -X (west); forward is -Z
	flags = []
	var xs := [-380.0, -190.0, 0.0, 190.0, 380.0]
	for i in range(5):
		var z := _rng.randf_range(-330.0, 330.0)
		if i == 2:
			z = _rng.randf_range(-80.0, 80.0)
		flags.append(Vector3(xs[i] + _rng.randf_range(-40, 40), 0, z))
	_river_off = _rng.randf_range(-120.0, 120.0)
	_river_ph = [_rng.randf() * TAU, _rng.randf() * TAU]
	has_river = biome != "island"
	match biome:
		"desert": water_level = -60.0          # a dry riverbed (wadi): no water
		"island": water_level = 0.0
		"jungle": water_level = 3.0
		_: water_level = 2.0
	# keep flags off the river: push them sideways onto the bank
	for i in range(flags.size()):
		var f: Vector3 = flags[i]
		var rx := river_x(f.z)
		if has_river and absf(f.x - rx) < 70.0:
			f.x = rx + (70.0 if f.x >= rx else -70.0)
			flags[i] = f


## The river's centre line runs north-south between the bases.
func river_x(z: float) -> float:
	return _river_off + 130.0 * sin(z / 270.0 + _river_ph[0]) + 55.0 * sin(z / 95.0 + _river_ph[1])


func river_width(z: float) -> float:
	var w := 34.0 + 14.0 * sin(z / 160.0 + _river_ph[1])
	if biome == "jungle":
		w *= 1.6
	return w


## Riverbed depth below the water: shallow fords where roads cross and in places, deep pools elsewhere.
func river_depth(z: float) -> float:
	var d := 1.6 + 1.4 * _n_detail.get_noise_2d(500.0, z * 0.6)
	return clampf(d, 0.7, 3.2)


# ---------------------------------------------------------------- heights
func _gen_heights() -> void:
	heights.resize(N * N)
	# 2.0.8 (the owner: "some of the maps seem repeated and very mountainous"): gentler hills and low ridges at the
	# edges instead of a wall of mountains round every map; only the mountain maps keep real mountains.
	var hills := 28.0
	var mount := 90.0
	var base_h := 12.0
	var ridge_amp := 0.0
	match biome:
		"desert":
			hills = 18.0; mount = 70.0; ridge_amp = 22.0; base_h = 16.0
		"jungle":
			hills = 18.0; mount = 110.0; base_h = 8.0
		"snow":
			hills = 24.0; mount = 130.0; base_h = 10.0
		"mountains":
			hills = 70.0; mount = 380.0; ridge_amp = 90.0; base_h = 22.0
		"island":
			hills = 40.0; mount = 0.0; base_h = 10.0
	# a map's own shape (GD.MAPS "shape"): the Highlands' rolling hills, the Comet Plateau (2.0.6: fewer deep valleys)
	hills = float(_shape.get("hills", hills))
	mount = float(_shape.get("mount", mount))
	ridge_amp = float(_shape.get("ridge", ridge_amp))
	if not town.is_empty():
		# a town sits in open country: no rocky ridges or steep hills between the armies and it, no mountain walls
		ridge_amp *= 0.2
		hills *= 0.6
		mount *= 0.3
	_plan_features()
	for zi in range(N):
		var z := -HALF + zi * CELL
		for xi in range(N):
			var x := -HALF + xi * CELL
			var h := base_h + hills * _n_base.get_noise_2d(x, z) + 4.0 * _n_detail.get_noise_2d(x, z)
			if ridge_amp > 0.0:
				var r := _n_ridge.get_noise_2d(x, z)
				h += ridge_amp * maxf(0.0, r - 0.1)
			if biome == "desert":
				# long dune ridges across the wind (low ones round a town: armies drive across them)
				h += (2.0 if not town.is_empty() else 4.0) * sin((x * 0.8 + z * 0.35) / 38.0 + 3.0 * _n_detail.get_noise_2d(z, x))
			var rn := maxf(absf(x), absf(z)) / HALF          # 0 centre .. 1 edge (square)
			var rr := Vector2(x, z).length() / HALF
			if biome == "island":
				# an island: ground falls into the sea past ~70% of the map
				var fall := smoothstep(0.55, 0.85, rr)
				h = lerpf(maxf(h, 3.0), -25.0, fall)
			else:
				h += mount * pow(smoothstep(0.66, 1.0, rn), 1.6) * (0.75 + 0.5 * _n_detail.get_noise_2d(x * 0.3, z * 0.3))
			if has_river:
				var dx := absf(x - river_x(z))
				var w := river_width(z)
				var bed := water_level - river_depth(z)
				var bank_h := water_level + 0.8
				if biome == "desert":
					bed = h - 6.0     # a dry wadi (shallow enough to drive through: the owner wants vehicles to get about)
					bank_h = h - 2.0
				# the banks slope down to the water's edge, then the channel drops to the bed
				var near := 1.0 - smoothstep(w * 0.5, w * 0.5 + 110.0, dx)      # wide, gentle river valleys (2.0.8)
				if near > 0.0:
					h = lerpf(h, minf(h, bank_h), smoothstep(0.0, 1.0, near))
				# the channel's sides: long enough that tanks climb out (about 15-20 degrees at most)
				var inside := 1.0 - smoothstep(w * 0.12, w * 0.5 + (14.0 if biome == "desert" else 6.0), dx)
				if inside > 0.0:
					h = lerpf(h, bed, inside)
			h = _features_at(x, z, h)
			heights[zi * N + xi] = h


# ---------------------------------------------------------------- map features (2.0.8): lakes and desert mesas
## GD.MAPS "shape": "lake": true (a big lake out on a flank), "mesas": N (flat-topped rock buttes on the flanks).
var _lakes: Array = []          # [Vector2 centre, radius]
var _mesas: Array = []          # [Vector2 centre, radius, height]
func _plan_features() -> void:
	_lakes = []
	_mesas = []
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 7 + 3
	if _shape.get("lake", false) == true and water_level > -50.0:
		var side := -1.0 if rng.randf() < 0.5 else 1.0
		_lakes.append([Vector2(rng.randf_range(-160.0, 160.0), side * rng.randf_range(470.0, 540.0)), rng.randf_range(120.0, 150.0)])
	for i in int(_shape.get("mesas", 0)):
		for attempt in 30:
			var c := Vector2(rng.randf_range(-560.0, 560.0), (1.0 if rng.randf() < 0.5 else -1.0) * rng.randf_range(400.0, 620.0))
			var ok := true
			for m in _mesas:
				if (m[0] as Vector2).distance_to(c) < 200.0:
					ok = false
			for b in bases:
				if Vector2(b.x, b.z).distance_to(c) < 260.0:
					ok = false
			if ok:
				_mesas.append([c, rng.randf_range(38.0, 70.0), rng.randf_range(24.0, 42.0)])
				break


func _features_at(x: float, z: float, h: float) -> float:
	var p := Vector2(x, z)
	for m in _mesas:
		var d := p.distance_to(m[0]) * (1.0 + 0.12 * _n_detail.get_noise_2d(x * 2.0, z * 2.0))
		var t := 1.0 - smoothstep(float(m[1]), float(m[1]) + 14.0, d)
		if t > 0.0:
			h = maxf(h, lerpf(h, h + float(m[2]), t))
	for lk in _lakes:
		var d2 := p.distance_to(lk[0])
		var r := float(lk[1]) * (1.0 + 0.15 * _n_detail.get_noise_2d(x, z))
		var t2 := 1.0 - smoothstep(r * 0.55, r + 40.0, d2)
		if t2 > 0.0:
			h = lerpf(h, minf(h, water_level - 5.0), t2)
	return h


func _flatten_places() -> void:
	# bases: flat, well above the water
	for b in range(2):
		var c: Vector3 = bases[b]
		var target := maxf(height_at(c.x, c.z), water_level + 6.0)
		_flatten(c.x, c.z, 95.0, 70.0, target)
		bases[b] = Vector3(c.x, target, c.z)
	# the town: one big flat square (and the flags, which a town battle doesn't use, are left alone)
	if not town.is_empty():
		var tc: Vector2 = town["center"]
		var th := maxf(_avg_height(tc.x, tc.y, 120.0), water_level + 4.0)
		_flatten(tc.x, tc.y, Town.HALF * 1.45, 90.0, th)
		for i in range(flags.size()):
			var f0: Vector3 = flags[i]
			flags[i] = Vector3(f0.x, height_at(f0.x, f0.z), f0.z)
		_make_roads()
		return
	# flags: gentler
	for i in range(flags.size()):
		var f: Vector3 = flags[i]
		var target := maxf(height_at(f.x, f.z), water_level + 2.5)
		_flatten(f.x, f.z, 26.0, 40.0, target)
		flags[i] = Vector3(f.x, height_at(f.x, f.z), f.z)
	_make_roads()


## Pull heights inside `r` to `target`, blending out over `blend` metres.
func _flatten(cx: float, cz: float, r: float, blend: float, target: float) -> void:
	var reach := r + blend
	var x0 := clampi(int((cx - reach + HALF) / CELL), 0, N - 1)
	var x1 := clampi(int((cx + reach + HALF) / CELL) + 1, 0, N - 1)
	var z0 := clampi(int((cz - reach + HALF) / CELL), 0, N - 1)
	var z1 := clampi(int((cz + reach + HALF) / CELL) + 1, 0, N - 1)
	for zi in range(z0, z1 + 1):
		for xi in range(x0, x1 + 1):
			var x := -HALF + xi * CELL
			var z := -HALF + zi * CELL
			var d := Vector2(x - cx, z - cz).length()
			var t := 1.0 - smoothstep(r, reach, d)
			if t > 0.0:
				var k := zi * N + xi
				heights[k] = lerpf(heights[k], target, t)


## Dirt roads: base -> flags in order -> other base, wiggling a little. They smooth the ground they pass
## and make a shallow ford where they cross the river.
func _make_roads() -> void:
	roads = []
	if not town.is_empty():
		# the town's streets, and a road from each base to the town's main street
		for st in town["streets"]:
			roads.append(st)
		var tc: Vector2 = town["center"]
		for b in range(2):
			var bp := Vector2(bases[b].x, bases[b].z)
			var gate := tc + Vector2(Town.HALF + 25.0 if b == 1 else -Town.HALF - 25.0, 35.0 if b == 1 else -35.0)
			var ln := PackedVector2Array()
			var steps := int(bp.distance_to(gate) / 8.0) + 1
			for k in range(steps + 1):
				var tt := float(k) / steps
				ln.append(bp.lerp(gate, tt) + (gate - bp).normalized().orthogonal() * 20.0 * sin(tt * PI) * _n_detail.get_noise_2d(bp.x + tt * 90.0, gate.y))
			roads.append(ln)
		for road in roads:
			for p in road:
				if Town.in_town(town, p.x, p.y, 30.0):
					continue
				_flatten(p.x, p.y, 9.0, 16.0, _avg_height(p.x, p.y, 18.0))     # a wide, gentle cut: no trench to get stuck in
		return
	var pts: Array = [Vector2(bases[0].x, bases[0].z)]
	for f in flags:
		pts.append(Vector2(f.x, f.z))
	pts.append(Vector2(bases[1].x, bases[1].z))
	var line := PackedVector2Array()
	for i in range(pts.size() - 1):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var steps := int(a.distance_to(b) / 8.0) + 1
		var side := (b - a).normalized().orthogonal()
		for s in range(steps):
			var t := float(s) / steps
			var p := a.lerp(b, t) + side * 25.0 * sin(t * PI) * _n_detail.get_noise_2d(a.x + t * 100.0, b.y)
			line.append(p)
	line.append(pts[-1])
	roads.append(line)
	# a second road along the river side, north to south through the middle flag
	var line2 := PackedVector2Array()
	var c: Vector3 = flags[2]
	for s in range(0, 160):
		var z := -700.0 + s * 8.75
		var x := c.x + 60.0 * sin(z / 210.0 + _river_ph[0])
		line2.append(Vector2(x, z))
	roads.append(line2)
	# smooth the ground along the roads (a road cut), and lift the riverbed where they cross: a ford
	for road in roads:
		for p in road:
			var h := _avg_height(p.x, p.y, 10.0)
			if has_river and absf(p.x - river_x(p.y)) < river_width(p.y) * 0.5 + 10.0 and biome != "desert":
				h = maxf(h, water_level - 0.55)
			_flatten(p.x, p.y, 4.0, 7.0, h)


func _avg_height(x: float, z: float, r: float) -> float:
	var s := 0.0
	for o in [Vector2(0, 0), Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		s += height_at(x + o.x, z + o.y)
	return s / 5.0


# ---------------------------------------------------------------- look-ups (used everywhere)
func height_at(x: float, z: float) -> float:
	var fx := clampf((x + HALF) / CELL, 0.0, N - 1.001)
	var fz := clampf((z + HALF) / CELL, 0.0, N - 1.001)
	var xi := int(fx)
	var zi := int(fz)
	var tx := fx - xi
	var tz := fz - zi
	var k := zi * N + xi
	var h00 := heights[k]
	var h10 := heights[k + 1]
	var h01 := heights[k + N]
	var h11 := heights[k + N + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


func normal_at(x: float, z: float) -> Vector3:
	var hl := height_at(x - CELL, z)
	var hr := height_at(x + CELL, z)
	var hd := height_at(x, z - CELL)
	var hu := height_at(x, z + CELL)
	return Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()


func ground_point(x: float, z: float) -> Vector3:
	return Vector3(x, height_at(x, z), z)


## How deep the water is here (0 on dry land).
func water_depth(x: float, z: float) -> float:
	return maxf(0.0, water_level - height_at(x, z))


## 0..1 how muddy the ground is here (from the splat's red channel).
func mud_at(x: float, z: float) -> float:
	if splat_img == null:
		return 0.0
	var px := clampi(int((x + HALF) / CELL), 0, SPLAT - 1)
	var pz := clampi(int((z + HALF) / CELL), 0, SPLAT - 1)
	return splat_img.get_pixel(px, pz).r


## What the ground is made of here, for impacts, dust and sounds: mud, dirt, grass, sand, snow, rock, water.
func surface_at(p: Vector3) -> String:
	if water_level > -50.0 and p.y < water_level + 0.15 and water_depth(p.x, p.z) > 0.05:
		return "water"
	if splat_img == null:
		return "dirt"
	var px := clampi(int((p.x + HALF) / CELL), 0, SPLAT - 1)
	var pz := clampi(int((p.z + HALF) / CELL), 0, SPLAT - 1)
	var c := splat_img.get_pixel(px, pz)
	if normal_at(p.x, p.z).y < 0.72:
		return "rock"
	if c.r > 0.45:
		return "mud"
	if c.g > 0.45:
		return "dirt"
	if c.b > 0.45:
		return "sand"
	match biome:
		"desert": return "sand"
		"snow": return "snow"
		"island": return "grass" if p.y > water_level + 3.0 else "sand"
	return "grass"


func in_battle_area(p: Vector3) -> bool:
	return absf(p.x) < GD.BATTLE_SIZE * 0.5 + 60.0 and absf(p.z) < GD.BATTLE_SIZE * 0.5 + 60.0


# ---------------------------------------------------------------- splat (what covers the ground)
func _paint_splat() -> void:
	var data := PackedByteArray()
	data.resize(SPLAT * SPLAT * 4)
	var mud_amt := 0.55
	match biome:
		"jungle": mud_amt = 1.0
		"desert": mud_amt = 0.0
		"snow": mud_amt = 0.35
		"island": mud_amt = 0.25
	var forest_cut := _forest_threshold()
	for zi in range(SPLAT):
		var z := -HALF + zi * CELL
		for xi in range(SPLAT):
			var x := -HALF + xi * CELL
			var h := heights[zi * N + xi]
			var mud := 0.0
			var sand := 0.0
			# wet, muddy banks along water, and mud patches in low flat ground
			if water_level > -50.0:
				var above := h - water_level
				if above < 3.5 and above > -0.6:
					mud = maxf(mud, (1.0 - above / 3.5) * mud_amt)
					if biome == "island" or biome == "desert":
						sand = maxf(sand, 1.0 - above / 3.5)
				if above <= -0.6:
					sand = maxf(sand, 0.8)   # the riverbed: gravel
			var mn := _n_mud.get_noise_2d(x, z)
			var lowness := 1.0 - smoothstep(water_level + 2.0, water_level + 25.0, h)
			mud = maxf(mud, clampf((mn - 0.15) * 3.0, 0.0, 1.0) * mud_amt * (0.35 + 0.65 * lowness))
			if biome == "desert" and has_river and absf(x - river_x(z)) < river_width(z) * 0.5 + 20.0:
				sand = 1.0
			var f := _n_forest.get_noise_2d(x, z)
			var forest := clampf((f - forest_cut) * 4.0, 0.0, 1.0)
			var k := (zi * SPLAT + xi) * 4
			data[k] = int(clampf(mud, 0.0, 1.0) * 255.0)
			data[k + 1] = 0
			data[k + 2] = int(clampf(sand, 0.0, 1.0) * 255.0)
			data[k + 3] = int(forest * 255.0)
	# roads (G), with churned mud around the flags and the bases' motor pools
	for road in roads:
		for p in road:
			_stamp(data, p.x, p.y, 4.5, 1, 1.0)
	for f in flags:
		_stamp(data, f.x, f.z, 18.0, 1, 0.55)
		if mud_amt > 0.0:
			_stamp(data, f.x + 8.0, f.z - 6.0, 14.0, 0, 0.6 * mud_amt + 0.2)
	for b in bases:
		_stamp(data, b.x, b.z, 60.0, 1, 0.75)
	splat_img = Image.create_from_data(SPLAT, SPLAT, false, Image.FORMAT_RGBA8, data)
	splat_tex = ImageTexture.create_from_image(splat_img)


func _stamp(data: PackedByteArray, cx: float, cz: float, r: float, ch: int, amount: float) -> void:
	var x0 := clampi(int((cx - r + HALF) / CELL), 0, SPLAT - 1)
	var x1 := clampi(int((cx + r + HALF) / CELL) + 1, 0, SPLAT - 1)
	var z0 := clampi(int((cz - r + HALF) / CELL), 0, SPLAT - 1)
	var z1 := clampi(int((cz + r + HALF) / CELL) + 1, 0, SPLAT - 1)
	for zi in range(z0, z1 + 1):
		for xi in range(x0, x1 + 1):
			var d := Vector2(-HALF + xi * CELL - cx, -HALF + zi * CELL - cz).length()
			var t := (1.0 - smoothstep(r * 0.6, r, d)) * amount
			if t <= 0.0:
				continue
			var k := (zi * SPLAT + xi) * 4 + ch
			data[k] = maxi(data[k], int(t * 255.0))
			if ch == 1:   # roads push the forest floor away
				data[(zi * SPLAT + xi) * 4 + 3] = int(data[(zi * SPLAT + xi) * 4 + 3] * (1.0 - t))


func _forest_threshold() -> float:
	match biome:
		"jungle": return -0.05
		"desert": return 0.6
		"snow": return 0.12
		"mountains": return 0.1
		"island": return 0.15
	return 0.18


# ---------------------------------------------------------------- the ground mesh
func _build_mesh() -> void:
	var mat: Material
	if _look and _look.has_method("terrain_material"):
		mat = _look.terrain_material(biome, splat_tex, GD.MAP_SIZE, water_level)
	else:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.32, 0.42, 0.2) if biome != "desert" else Color(0.75, 0.62, 0.42)
		m.roughness = 0.95
		mat = m
	var root := Node3D.new()
	root.name = "Ground"
	add_child(root)
	var chunks := (N - 1) / CHUNK
	for cz in range(chunks):
		for cx in range(chunks):
			var mi := MeshInstance3D.new()
			mi.mesh = _chunk_mesh(cx * CHUNK, cz * CHUNK)
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			root.add_child(mi)


func _chunk_mesh(x0: int, z0: int) -> ArrayMesh:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var side := CHUNK + 1
	verts.resize(side * side)
	norms.resize(side * side)
	uvs.resize(side * side)
	var i := 0
	for zi in range(z0, z0 + side):
		for xi in range(x0, x0 + side):
			var x := -HALF + xi * CELL
			var z := -HALF + zi * CELL
			verts[i] = Vector3(x, heights[zi * N + xi], z)
			var hl := heights[zi * N + maxi(xi - 1, 0)]
			var hr := heights[zi * N + mini(xi + 1, N - 1)]
			var hd := heights[maxi(zi - 1, 0) * N + xi]
			var hu := heights[mini(zi + 1, N - 1) * N + xi]
			norms[i] = Vector3(hl - hr, 2.0 * CELL, hd - hu).normalized()
			uvs[i] = Vector2(x / GD.MAP_SIZE + 0.5, z / GD.MAP_SIZE + 0.5)
			i += 1
	idx.resize(CHUNK * CHUNK * 6)
	var j := 0
	for zi in range(CHUNK):
		for xi in range(CHUNK):
			var a := zi * side + xi
			var b := a + 1
			var c := a + side
			var d := c + 1
			idx[j] = a; idx[j + 1] = b; idx[j + 2] = c
			idx[j + 3] = b; idx[j + 4] = d; idx[j + 5] = c
			j += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _build_collision() -> void:
	var body := StaticBody3D.new()
	body.name = "GroundBody"
	body.collision_layer = 1
	body.collision_mask = 0
	var shape := HeightMapShape3D.new()
	shape.map_width = N
	shape.map_depth = N
	shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.scale = Vector3(CELL, 1.0, CELL)
	body.add_child(cs)
	add_child(body)


func _build_water() -> void:
	if water_level < -50.0:
		return
	var mi := MeshInstance3D.new()
	mi.name = "Water"
	if _look and _look.has_method("water_plane_mesh"):
		mi.mesh = _look.water_plane_mesh()
	else:
		var pm := PlaneMesh.new()
		pm.size = Vector2(GD.MAP_SIZE, GD.MAP_SIZE)
		pm.subdivide_width = 64
		pm.subdivide_depth = 64
		mi.mesh = pm
	if biome == "island":
		mi.scale = Vector3(3.0, 1.0, 3.0)    # the sea reaches the horizon
	if _look and _look.has_method("water_material"):
		mi.material_override = _look.water_material(biome)
	else:
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.12, 0.22, 0.25, 0.85)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.roughness = 0.05
		m.metallic = 0.3
		mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, water_level, 0)
	add_child(mi)


# ---------------------------------------------------------------- trees (can be knocked down by heavy vehicles)
func _tree_ok(x: float, z: float, h: float) -> bool:
	if h < water_level + 0.8:
		return false
	if Town.in_town(town, x, z, 25.0):
		return false
	if normal_at(x, z).y < 0.78:
		return false
	for b in bases:
		if Vector2(x - b.x, z - b.z).length() < 120.0:
			return false
	for f in flags:
		if Vector2(x - f.x, z - f.z).length() < 34.0:
			return false
	var px := clampi(int((x + HALF) / CELL), 0, SPLAT - 1)
	var pz := clampi(int((z + HALF) / CELL), 0, SPLAT - 1)
	return splat_img.get_pixel(px, pz).g < 0.25


func _scatter_trees() -> void:
	var variants := 1
	if _props and _props.has_method("tree_variants"):
		variants = maxi(1, _props.tree_variants(biome))
	var per_variant: Array = []
	for v in range(variants):
		per_variant.append([])
	var cut := _forest_threshold()
	var spacing := 11.0 if biome != "jungle" else 8.0
	var max_trees := 4200 if biome == "jungle" else 3200
	var step := spacing
	var z := -HALF + 40.0
	while z < HALF - 40.0:
		var x := -HALF + 40.0
		while x < HALF - 40.0:
			var jx := x + _rng.randf_range(-step * 0.45, step * 0.45)
			var jz := z + _rng.randf_range(-step * 0.45, step * 0.45)
			var f := _n_forest.get_noise_2d(jx, jz)
			var dense := clampf((f - cut) * 4.0, 0.0, 1.0)
			var chance := 0.85 * dense + 0.015      # forests, plus the odd lone tree in the open
			if biome == "desert":
				chance = 0.004 + (0.25 if water_level < -50.0 and has_river and absf(jx - river_x(jz)) < 60.0 else 0.0)
			if _rng.randf() < chance:
				var h := height_at(jx, jz)
				if _tree_ok(jx, jz, h):
					var v := _rng.randi() % variants
					per_variant[v].append(Vector3(jx, h - 0.15, jz))
			x += step
		z += step
	var total := 0
	for v in range(variants):
		total += per_variant[v].size()
	var keep := minf(1.0, float(max_trees) / maxf(1.0, total))
	_tree_body = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(_tree_body, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(_tree_body, get_world_3d().space)
	PhysicsServer3D.body_set_collision_layer(_tree_body, 8)    # layer 4: trees
	PhysicsServer3D.body_set_collision_mask(_tree_body, 0)
	for v in range(variants):
		var mesh: Mesh
		var radius := 0.35
		if _props and _props.has_method("tree_mesh"):
			mesh = _props.tree_mesh(biome, v)
			radius = float(_props.tree_trunk_radius(biome, v))
		else:
			var cm := CylinderMesh.new()
			cm.top_radius = 0.0
			cm.bottom_radius = 2.5
			cm.height = 10.0
			mesh = cm
		var shape := CylinderShape3D.new()
		shape.radius = radius
		shape.height = 8.0
		set_meta("tree_shape_%d" % v, shape)    # keep the shape resource alive
		# trees go into 256 m squares, one MultiMesh each: squares off screen or beyond the shadow distance
		# are skipped (one map-wide MultiMesh would be drawn whole in every shadow cascade)
		var cells := {}
		for p in per_variant[v]:
			if _rng.randf() > keep:
				continue
			var key := Vector2i(floori(p.x / CHUNK_M), floori(p.z / CHUNK_M))
			if not cells.has(key):
				cells[key] = []
			cells[key].append(p)
		for key in cells:
			var pts: Array = cells[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = pts.size()
			var mi_index := tree_mms.size()
			for i in range(pts.size()):
				var p: Vector3 = pts[i]
				var s := _rng.randf_range(0.8, 1.25)
				var t := Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), p)
				mm.set_instance_transform(i, t)
				var ti := trees.size()
				trees.append({"p": p, "mm": mi_index, "i": i, "r": radius * s, "down": false, "t": t, "shape": -1})
				PhysicsServer3D.body_add_shape(_tree_body, shape.get_rid(), Transform3D(Basis(), p + Vector3(0, 4.0, 0)))
				trees[ti]["shape"] = PhysicsServer3D.body_get_shape_count(_tree_body) - 1
				var cell := Vector2i(floori(p.x / 16.0), floori(p.z / 16.0))
				if not _tree_grid.has(cell):
					_tree_grid[cell] = []
				_tree_grid[cell].append(ti)
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "Trees%d_%d_%d" % [v, key.x, key.y]
			mmi.multimesh = mm
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mmi.visibility_range_end = TREE_VIEW
			mmi.visibility_range_end_margin = 120.0
			mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			add_child(mmi)
			tree_mms.append(mmi)


func tree_body_rid() -> RID:
	return _tree_body


func _exit_tree() -> void:
	if _tree_body.is_valid():
		PhysicsServer3D.free_rid(_tree_body)


## Trees whose trunk is within `r` of p (bots, vehicles knocking them down).
func trees_near(p: Vector3, r: float) -> Array:
	var out := []
	var c0 := Vector2i(floori((p.x - r) / 16.0), floori((p.z - r) / 16.0))
	var c1 := Vector2i(floori((p.x + r) / 16.0), floori((p.z + r) / 16.0))
	for cz in range(c0.y, c1.y + 1):
		for cx in range(c0.x, c1.x + 1):
			for ti in _tree_grid.get(Vector2i(cx, cz), []):
				var t: Dictionary = trees[ti]
				if not t["down"] and Vector2(t["p"].x - p.x, t["p"].z - p.z).length() < r + t["r"]:
					out.append(ti)
	return out


## A heavy vehicle (or a big explosion) pushes a tree over in direction `dir`. Returns true if it fell.
func knock_tree(ti: int, dir: Vector3) -> bool:
	var t: Dictionary = trees[ti]
	if t["down"]:
		return false
	t["down"] = true
	PhysicsServer3D.body_set_shape_disabled(_tree_body, int(t["shape"]), true)
	var d := Vector3(dir.x, 0, dir.z)
	if d.length() < 0.01:
		d = Vector3(1, 0, 0)
	d = d.normalized()
	var axis := Vector3.UP.cross(d).normalized()   # fall away from the push
	_fall.append({"t": 0.0, "idx": ti, "axis": axis})
	Sfx.play3d("tree_fall", t["p"], -2.0)
	return true


func _process(delta: float) -> void:
	for k in range(_fall.size() - 1, -1, -1):
		var f: Dictionary = _fall[k]
		f["t"] += delta
		var tr: Dictionary = trees[int(f["idx"])]
		var a := minf(1.0, f["t"] / 1.6)
		var ang := (PI * 0.5 - 0.08) * a * a           # speeds up as it falls, like gravity
		var base: Transform3D = tr["t"]
		var rot := Basis(f["axis"], ang)
		var t := Transform3D(rot * base.basis, base.origin)
		tree_mms[int(tr["mm"])].multimesh.set_instance_transform(int(tr["i"]), t)
		if a >= 1.0:
			_fall.remove_at(k)
	_update_grass()


# ---------------------------------------------------------------- rocks, bushes, grass
func _scatter_rocks_and_bushes() -> void:
	var rock_count := 260 if biome in ["mountains", "desert", "snow"] else 140
	if _props and _props.has_method("rock_mesh"):
		var rv := maxi(1, _props.rock_variants() if _props.has_method("rock_variants") else 1)
		var body := StaticBody3D.new()
		body.name = "Rocks"
		body.collision_layer = 1
		body.collision_mask = 0
		add_child(body)
		var lists := []
		for v in range(rv):
			lists.append([])
		var placed := 0
		var tries := 0
		while placed < rock_count and tries < rock_count * 8:
			tries += 1
			var x := _rng.randf_range(-HALF + 60, HALF - 60)
			var z := _rng.randf_range(-HALF + 60, HALF - 60)
			var h := height_at(x, z)
			if h < water_level + 0.5 or not _clear_of_places(x, z, 30.0):
				continue
			var steep := 1.0 - normal_at(x, z).y
			if _rng.randf() > 0.25 + steep * 3.0:
				continue
			var v := _rng.randi() % rv
			var s := _rng.randf_range(0.6, 1.6)
			var t := Transform3D(Basis(Vector3(_rng.randf(), 1.0, _rng.randf()).normalized(), _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.6, 1.0), s)), Vector3(x, h - 0.3 * s, z))
			lists[v].append(t)
			if in_battle_area(Vector3(x, 0, z)):
				var cs := CollisionShape3D.new()
				var sph := SphereShape3D.new()
				sph.radius = float(_props.rock_radius(v)) * s * 0.85
				cs.shape = sph
				cs.position = Vector3(x, h, z)
				body.add_child(cs)
			placed += 1
		for v in range(rv):
			_multimesh(_props.rock_mesh(v), lists[v], "Rocks%d" % v, true)
	if _props and _props.has_method("bush_mesh"):
		var bv := maxi(1, _props.bush_variants(biome) if _props.has_method("bush_variants") else 1)
		var lists := []
		for v in range(bv):
			lists.append([])
		var n := 2200 if biome == "jungle" else (300 if biome == "desert" else 1400)
		var cut := _forest_threshold() - 0.15
		var count := 0
		for i in range(n * 3):
			if count >= n:
				break
			var x := _rng.randf_range(-HALF + 40, HALF - 40)
			var z := _rng.randf_range(-HALF + 40, HALF - 40)
			if _n_forest.get_noise_2d(x, z) < cut and _rng.randf() > 0.25:
				continue
			var h := height_at(x, z)
			if not _tree_ok(x, z, h):
				continue
			var s := _rng.randf_range(0.7, 1.4)
			lists[_rng.randi() % bv].append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s, s)), Vector3(x, h - 0.1, z)))
			count += 1
		for v in range(bv):
			_multimesh(_props.bush_mesh(biome, v), lists[v], "Bushes%d" % v, true)


func _clear_of_places(x: float, z: float, r: float) -> bool:
	if Town.in_town(town, x, z, 20.0 + r):
		return false
	for b in bases:
		if Vector2(x - b.x, z - b.z).length() < 110.0 + r:
			return false
	for f in flags:
		if Vector2(x - f.x, z - f.z).length() < r + 10.0:
			return false
	for road in roads:
		for i in range(0, road.size(), 3):
			if road[i].distance_to(Vector2(x, z)) < r * 0.5 + 6.0:
				return false
	return true


func _multimesh(mesh: Mesh, ts: Array, nm: String, shadows: bool) -> void:
	var cells := {}
	for t in ts:
		var key := Vector2i(floori(t.origin.x / CHUNK_M), floori(t.origin.z / CHUNK_M))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(t)
	for key in cells:
		var list: Array = cells[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in range(list.size()):
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "%s_%d_%d" % [nm, key.x, key.y]
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 350.0 if nm.begins_with("Bush") else 700.0
		mmi.visibility_range_end_margin = 60.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		add_child(mmi)


## Grass clumps follow the camera (only the nearest ~70 m are drawn). Placed from a hash of each 2 m cell,
## so moving doesn't make them jump around.
func _setup_grass() -> void:
	if _props == null or not _props.has_method("grass_mesh"):
		return
	var mesh = _props.grass_mesh(biome)
	if mesh == null:
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = 9000
	mm.visible_instance_count = 0
	_grass = MultiMeshInstance3D.new()
	_grass.name = "Grass"
	_grass.multimesh = mm
	_grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_grass)


func _update_grass() -> void:
	if _grass == null:
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var cp := cam.global_position
	var ground := height_at(cp.x, cp.z)
	if cp.y - ground > 90.0:
		_grass.visible = false
		return
	var c := Vector2(cp.x, cp.z)
	# flying low and fast, the grass was rebuilt up to ten times a second (a stutter): above 60 m/s it's a blur anyway
	var fast := c.distance_to(_grass_seen) > 60.0 * maxf(0.004, get_process_delta_time())
	_grass_seen = c
	if fast:
		_grass.visible = false
		return
	_grass.visible = true
	if c.distance_to(_grass_center) < 14.0:
		return
	_grass_center = c
	var mm := _grass.multimesh
	var n := 0
	var r := 64.0
	var g := 2.2
	var x0 := floorf((c.x - r) / g)
	var z0 := floorf((c.y - r) / g)
	var cells := int(2.0 * r / g)
	for zi in range(cells):
		for xi in range(cells):
			if n >= mm.instance_count:
				break
			var gx := (x0 + xi) * g
			var gz := (z0 + zi) * g
			var hsh := absi(hash(Vector2i(int(x0 + xi), int(z0 + zi))))
			var jx := gx + float(hsh % 997) / 997.0 * g
			var jz := gz + float((hsh / 997) % 991) / 991.0 * g
			if Vector2(jx - c.x, jz - c.y).length() > r:
				continue
			var px := clampi(int((jx + HALF) / CELL), 0, SPLAT - 1)
			var pz := clampi(int((jz + HALF) / CELL), 0, SPLAT - 1)
			var sp := splat_img.get_pixel(px, pz)
			if sp.g > 0.3 or sp.b > 0.5 or sp.r > 0.6:
				continue
			if Town.in_town(town, jx, jz, 4.0):
				continue      # no grass through the town's floors and streets
			var h := height_at(jx, jz)
			if h < water_level + 0.3:
				continue
			var s := 0.7 + float((hsh / 7) % 100) / 160.0
			mm.set_instance_transform(n, Transform3D(Basis(Vector3.UP, float(hsh % 628) / 100.0).scaled(Vector3(s, s, s)), Vector3(jx, h, jz)))
			n += 1
	mm.visible_instance_count = n


# ---------------------------------------------------------------- buildings: villages at some flags, the two bases
func _place_buildings() -> void:
	if _props == null or not _props.has_method("building"):
		return
	var root := Node3D.new()
	root.name = "Buildings"
	add_child(root)
	if not town.is_empty():
		town_buildings = Town.place(town, root, self, biome, seed_value)
		_place_landmarks(root)
	# villages around flags B and D, a bunker line at C
	for fi in ([] if not town.is_empty() else [1, 3]):
		var f: Vector3 = flags[fi]
		var n := 4 + _rng.randi() % 3
		for k in range(n):
			var ang := _rng.randf() * TAU
			var d := _rng.randf_range(32.0, 58.0)
			var x := f.x + cos(ang) * d
			var z := f.z + sin(ang) * d
			if height_at(x, z) < water_level + 1.0 or normal_at(x, z).y < 0.9 or _on_road(x, z, 9.0):
				continue
			var kind: String = ["house", "house", "barn", "ruin", "warehouse"][_rng.randi() % 5]
			_put_building(root, kind, x, z, ang + PI * 0.5)
	var c: Vector3 = flags[2]
	if town.is_empty():
		_put_building(root, "bunker", c.x + 22.0, c.z + 14.0, _rng.randf() * TAU)
		_put_building(root, "watchtower", c.x - 20.0, c.z - 18.0, 0.0)
	for fi in ([] if not town.is_empty() else [0, 4]):
		var f: Vector3 = flags[fi]
		_put_building(root, "ruin", f.x + 25.0, f.z - 15.0, _rng.randf() * TAU)
	# bases: a hangar, helipads, fuel tanks, sandbags and tank traps facing the enemy
	for team in range(2):
		var b: Vector3 = bases[team]
		var face := 1.0 if team == 0 else -1.0       # +X for Red, -X for Blue
		_put_building(root, "hangar", b.x - face * 55.0, b.z + 40.0, 0.0)
		_put_building(root, "warehouse", b.x - face * 45.0, b.z - 45.0, PI * 0.5)
		_put_building(root, "watchtower", b.x + face * 70.0, b.z + 55.0, 0.0)
		_put_building(root, "watchtower", b.x + face * 70.0, b.z - 55.0, 0.0)
		if _props.has_method("helipad"):
			for k in range(3):
				var hp: Node3D = _props.helipad()
				hp.position = Vector3(b.x - face * 20.0, b.y, b.z - 55.0 + k * 0.0 + (k - 1) * 28.0 - 10.0)
				hp.position.y = height_at(hp.position.x, hp.position.z)
				root.add_child(hp)
		if _props.has_method("fuel_tanks"):
			var ft: Node3D = _props.fuel_tanks()
			ft.position = ground_point(b.x - face * 75.0, b.z - 5.0)
			root.add_child(ft)
			breakable_props.append(["fuel_tanks", ft])
		if _props.has_method("sandbag_wall"):
			for k in range(4):
				var sb: Node3D = _props.sandbag_wall(10.0)
				sb.position = ground_point(b.x + face * 88.0, b.z - 45.0 + k * 30.0)
				sb.rotation.y = PI * 0.5
				root.add_child(sb)
				_cover_only(sb)
		if _props.has_method("tank_trap"):
			for k in range(6):
				var tt: Node3D = _props.tank_trap()
				tt.position = ground_point(b.x + face * 110.0, b.z - 80.0 + k * 32.0 + _rng.randf_range(-4, 4))
				root.add_child(tt)
				_cover_only(tt)


## Sandbags and tank traps: soldiers take cover behind them and they stop bullets, but vehicles roll over
## them (physics layer 5, which vehicles and their wheels ignore), so nobody gets stuck leaving the base.
const COVER_LAYER := 16


func _cover_only(n: Node) -> void:
	if n is CollisionObject3D:
		(n as CollisionObject3D).collision_layer = COVER_LAYER
	for c in n.get_children():
		_cover_only(c)


## A city's landmarks (landmarks.gd: the clock tower, the onion domes...) on their blocks, and its street props
## (London's buses and phone boxes) on empty lots. All of them can be blown up (breakables.gd).
func _place_landmarks(root: Node3D) -> void:
	var LM = load(LANDMARKS_PATH) if ResourceLoader.exists(LANDMARKS_PATH) else null
	if LM == null:
		return
	for e in town.get("landmarks", []):
		var n: Node3D = LM.build(str(e["id"]))
		if n == null:
			continue
		var p: Vector2 = e["pos"]
		var foot: Vector2 = n.get_meta("foot", Vector2(20, 20))
		var r := maxf(foot.x, foot.y) * 0.4
		var h := minf(minf(height_at(p.x - r, p.y - r), height_at(p.x + r, p.y + r)), minf(height_at(p.x - r, p.y + r), height_at(p.x + r, p.y - r)))
		n.position = Vector3(p.x, h - 0.1, p.y)
		n.rotation.y = float(e["yaw"])
		n.name = "LM_" + str(e["id"])
		root.add_child(n)
		landmarks.append(n)
		breakable_props.append([str(e["id"]), n])
	var sp: Dictionary = town.get("street_props", {})
	var lots: Array = town.get("empty", []).duplicate()
	var prng := RandomNumberGenerator.new()
	prng.seed = seed_value * 13 + 5
	for i in range(lots.size() - 1, 0, -1):
		var j := prng.randi() % (i + 1)
		var tmp = lots[i]
		lots[i] = lots[j]
		lots[j] = tmp
	var li := 0
	for id in sp:
		for k in int(sp[id]):
			if li >= lots.size():
				break
			var n2: Node3D = LM.build(str(id))
			if n2 == null:
				break
			var q: Vector2 = lots[li]
			li += 1
			n2.position = Vector3(q.x, height_at(q.x, q.y) - 0.05, q.y)
			n2.rotation.y = prng.randf_range(-0.3, 0.3) + (PI * 0.5 if prng.randf() < 0.5 else 0.0)
			root.add_child(n2)
			breakable_props.append([str(id), n2])


func _put_building(root: Node3D, kind: String, x: float, z: float, yaw: float) -> void:
	var b: Node3D = _props.building(kind, biome)
	if b == null:
		return
	breakable_props.append([kind, b])
	var r := float(b.get_meta("radius", 8.0))
	# sit it on the lowest corner so it never floats, sunk a little
	var h := minf(minf(height_at(x - r * 0.6, z - r * 0.6), height_at(x + r * 0.6, z + r * 0.6)),
		minf(height_at(x - r * 0.6, z + r * 0.6), height_at(x + r * 0.6, z - r * 0.6)))
	b.position = Vector3(x, h - 0.2, z)
	b.rotation.y = yaw
	root.add_child(b)
	# no trees inside buildings
	for ti in trees_near(Vector3(x, 0, z), r + 2.0):
		var t: Dictionary = trees[ti]
		t["down"] = true
		PhysicsServer3D.body_set_shape_disabled(_tree_body, int(t["shape"]), true)
		tree_mms[int(t["mm"])].multimesh.set_instance_transform(int(t["i"]), Transform3D(Basis().scaled(Vector3(0.001, 0.001, 0.001)), t["p"]))


func _on_road(x: float, z: float, r: float) -> bool:
	for road in roads:
		for i in range(0, road.size(), 2):
			if road[i].distance_to(Vector2(x, z)) < r:
				return true
	return false


# ---------------------------------------------------------------- spawns
## Where a team's vehicles appear at its base: rows in the motor pool. `slot` spreads them out.
func base_spawn(team: int, slot: int) -> Transform3D:
	var b: Vector3 = bases[team]
	var face := 1.0 if team == 0 else -1.0
	var row := slot / 6
	var col := slot % 6
	var x := b.x + face * (10.0 + row * 14.0)
	var z := b.z - 40.0 + col * 16.0
	var p := ground_point(x, z) + Vector3(0, 0.6, 0)
	return Transform3D(Basis(Vector3.UP, base_yaw[team]), p)


func heli_spawn(team: int, slot: int) -> Transform3D:
	var b: Vector3 = bases[team]
	var face := 1.0 if team == 0 else -1.0
	var z := b.z - 65.0 + (slot % 3) * 28.0
	var x := b.x - face * 20.0
	return Transform3D(Basis(Vector3.UP, base_yaw[team]), ground_point(x, z) + Vector3(0, 0.4, 0))


## Jets start in the air behind their base, flying towards the battle.
func jet_spawn(team: int, slot: int) -> Transform3D:
	var b: Vector3 = bases[team]
	var face := 1.0 if team == 0 else -1.0
	var k := slot % 6
	var p := Vector3(b.x - face * (380.0 + (k / 3) * 160.0), 0, b.z + (k % 3 - 1) * 150.0)
	p.y = maxf(height_at(p.x, p.z), water_level) + 320.0 + k * 35.0
	return Transform3D(Basis(Vector3.UP, base_yaw[team]), p)


## Soldiers appear at their base, or at a flag their team holds.
func soldier_spawn(team: int, at_flag: int, rng: RandomNumberGenerator) -> Transform3D:
	var c: Vector3 = bases[team] if at_flag < 0 else flags[at_flag]
	var r := 30.0 if at_flag < 0 else 16.0
	for i in range(12):
		var a := rng.randf() * TAU
		var d := rng.randf_range(r * 0.3, r)
		var x := c.x + cos(a) * d
		var z := c.z + sin(a) * d
		if water_depth(x, z) < 0.4:
			return Transform3D(Basis(Vector3.UP, base_yaw[team]), ground_point(x, z) + Vector3(0, 1.0, 0))
	return Transform3D(Basis(Vector3.UP, base_yaw[team]), ground_point(c.x, c.z) + Vector3(0, 1.0, 0))
