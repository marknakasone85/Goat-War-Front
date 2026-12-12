extends RefCounted
## Everything scattered on the maps, made in code: trees, bushes, grass, rocks, buildings, flags and base props.
## Reach it by preload (no class_name):  const Props := preload("res://scripts/battle/props.gd")
##
## Vegetation (MultiMesh-friendly: one mesh, shared materials, wind in the shaders):
##   tree_variants(biome) -> int;  tree_mesh(biome, variant) -> Mesh (origin at the trunk's foot);  tree_trunk_radius(biome, variant)
##   bush_variants(biome) -> int;  bush_mesh(biome, variant) -> Mesh (no collision)
##   grass_mesh(biome) -> Mesh or null (null in the desert and snow): a clump ~2.5 m across for the ground cover near the camera
## Rocks:  rock_variants() -> int;  rock_mesh(variant, biome = "") -> Mesh;  rock_radius(variant) -> float
## Buildings (with their own StaticBody3D, layer 1, meta "radius"):  building(kind, biome) -> Node3D
##   kinds: house, barn, bunker, watchtower, ruin, warehouse, hangar
## Base props:  flag_pole(team), set_flag(node, team, height01), sandbag_wall(length), tank_trap(), helipad(), fuel_tanks(), camo_net()
## Meshes and materials are cached in static vars: asking twice is free.

const Look := preload("res://scripts/battle/look.gd")
const Trees := preload("res://scripts/battle/props_trees.gd")
const Buildings := preload("res://scripts/battle/props_buildings.gd")
const ROCK_SHADER := preload("res://shaders/terrain_rock.gdshader")

const ROCK_KINDS := 6
static var _last_biome := "temperate"
static var _rock_arrays := {}
static var _rock_radius := {}
static var _rock_meshes := {}
static var _rock_mats := {}


# ---------------------------------------------------------------- trees, bushes, grass
static func tree_variants(biome: String) -> int:
	_last_biome = biome
	return Trees.species(biome).size()


static func tree_mesh(biome: String, variant: int) -> Mesh:
	_last_biome = biome
	return Trees.tree_mesh(biome, variant)


static func tree_trunk_radius(biome: String, variant: int) -> float:
	return Trees.trunk_radius(biome, variant)


static func bush_variants(biome: String) -> int:
	_last_biome = biome
	return Trees.bush_variants(biome)


static func bush_mesh(biome: String, variant: int) -> Mesh:
	_last_biome = biome
	return Trees.bush_mesh(biome, variant)


static func grass_mesh(biome: String) -> Mesh:
	_last_biome = biome
	return Trees.grass_mesh(biome)


# ---------------------------------------------------------------- rocks
static func rock_variants() -> int:
	return ROCK_KINDS


## Irregular boulders 1-6 m. `biome` picks the stone's colour; left out, it follows the last biome asked about.
static func rock_mesh(variant: int, biome: String = "") -> Mesh:
	var b := biome if biome != "" else _last_biome
	var v := posmod(variant, ROCK_KINDS)
	var key := "%d|%s" % [v, b]
	if _rock_meshes.has(key):
		return _rock_meshes[key]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _rock_geometry(v))
	mesh.surface_set_material(0, rock_material(b))
	_rock_meshes[key] = mesh
	return mesh


static func rock_radius(variant: int) -> float:
	var v := posmod(variant, ROCK_KINDS)
	if not _rock_radius.has(v):
		_rock_geometry(v)
	return _rock_radius[v]


static func rock_material(biome: String) -> ShaderMaterial:
	if _rock_mats.has(biome):
		return _rock_mats[biome]
	var t: Dictionary = Look.biome_data(biome)["terrain"]
	var m := ShaderMaterial.new()
	m.shader = ROCK_SHADER
	m.set_shader_parameter("noise_map", Look.noise_texture())
	m.set_shader_parameter("normal_map", Look.normal_texture())
	m.set_shader_parameter("rock_color", (t["rock_color"] as Color).lightened(0.05))
	m.set_shader_parameter("rock_color2", t["rock_color2"])
	m.set_shader_parameter("moss_color", t["moss_color"])
	m.set_shader_parameter("dirt_color", t["dirt_color"])
	m.set_shader_parameter("snow_color", t["snow_color"])
	m.set_shader_parameter("moss", minf(float(t["moss"]) * 0.8, 0.7))
	m.set_shader_parameter("snow", 1.0 if float(t["base_snow"]) > 0.5 else 0.0)
	m.set_shader_parameter("strata", t["strata"])
	_rock_mats[biome] = m
	return m


## An icosphere pushed about by noise, cut by a few planes (fractured faces), flattened underneath.
static func _rock_geometry(v: int) -> Array:
	if _rock_arrays.has(v):
		return _rock_arrays[v]
	var rng := RandomNumberGenerator.new()
	rng.seed = 9100 + v * 77
	var noise := FastNoiseLite.new()
	noise.seed = 300 + v
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 4
	noise.frequency = 0.55
	var scale: Vector3 = [Vector3(1.6, 1.15, 1.3), Vector3(2.4, 1.5, 2.0), Vector3(2.6, 0.8, 2.0), Vector3(1.3, 2.2, 1.2),
		Vector3(3.2, 2.0, 2.6), Vector3(1.0, 0.75, 0.9)][v]
	var cuts: int = [3, 7, 5, 6, 8, 4][v]
	var rough: float = [0.16, 0.12, 0.1, 0.2, 0.13, 0.18][v]
	var ico := _icosphere(3)
	var verts: PackedVector3Array = ico[0]
	var idx: PackedInt32Array = ico[1]
	var planes := []
	for k in cuts:
		var n := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.4, 1), rng.randf_range(-1, 1)).normalized()
		planes.append([n, rng.randf_range(0.62, 0.85)])
	var rsum := 0.0
	for k in verts.size():
		var d := verts[k]
		var r := 1.0 + noise.get_noise_3dv(d * 1.3) * rough * 2.0 + noise.get_noise_3dv(d * 4.0) * rough * 0.5
		var p := d * r
		for pl in planes:
			var pn: Vector3 = pl[0]
			var off: float = pl[1]
			var dd := p.dot(pn)
			if dd > off:
				p -= pn * (dd - off)
		p = Vector3(p.x * scale.x, p.y * scale.y, p.z * scale.z) * 0.5
		if p.y < -scale.y * 0.22:
			p.y = lerpf(p.y, -scale.y * 0.22, 0.7)
		verts[k] = p
		rsum += Vector2(p.x, p.z).length()
	_rock_radius[v] = rsum / verts.size() * 1.05
	# smooth normals
	var nrm := PackedVector3Array()
	nrm.resize(verts.size())
	for k in range(0, idx.size(), 3):
		var a := verts[idx[k]]
		var b := verts[idx[k + 1]]
		var c := verts[idx[k + 2]]
		var fnm := (c - a).cross(b - a)
		nrm[idx[k]] += fnm
		nrm[idx[k + 1]] += fnm
		nrm[idx[k + 2]] += fnm
	for k in nrm.size():
		nrm[k] = nrm[k].normalized()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_INDEX] = idx
	_rock_arrays[v] = arr
	return arr


static func _icosphere(subdiv: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var verts := PackedVector3Array([
		Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
		Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
		Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)])
	for k in verts.size():
		verts[k] = verts[k].normalized()
	var faces := [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2],
		[10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11],
		[6, 2, 10], [8, 6, 7], [9, 8, 1]]
	for s in subdiv:
		var mids := {}
		var nf := []
		for f in faces:
			var m := []
			for e in 3:
				var a: int = f[e]
				var b: int = f[(e + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not mids.has(key):
					verts.append(((verts[a] + verts[b]) * 0.5).normalized())
					mids[key] = verts.size() - 1
				m.append(mids[key])
			nf.append([f[0], m[0], m[2]])
			nf.append([f[1], m[1], m[0]])
			nf.append([f[2], m[2], m[1]])
			nf.append([m[0], m[1], m[2]])
		faces = nf
	var idx := PackedInt32Array()
	for f in faces:
		# Godot's front faces wind clockwise seen from outside
		idx.append_array([f[0], f[2], f[1]])
	return [verts, idx]


# ---------------------------------------------------------------- buildings and base props
static func building(kind: String, biome: String) -> Node3D:
	_last_biome = biome
	return Buildings.building(kind, biome)


static func flag_pole(team: int) -> Node3D:
	return Buildings.flag_pole(team)


static func set_flag(node: Node3D, team: int, height01: float) -> void:
	Buildings.set_flag(node, team, height01)


static func sandbag_wall(length: float) -> Node3D:
	return Buildings.sandbag_wall(length, _last_biome)


static func tank_trap() -> Node3D:
	return Buildings.tank_trap()


static func helipad() -> Node3D:
	return Buildings.helipad()


static func fuel_tanks() -> Node3D:
	return Buildings.fuel_tanks()


static func camo_net() -> Node3D:
	return Buildings.camo_net(_last_biome)
