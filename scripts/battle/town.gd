extends RefCounted
## The town of a City Assault map: where its streets, buildings, plaza, Red's vehicles and the animals go.
## terrain.gd calls plan() while it builds the map (flattens the town, paints the streets as roads, keeps trees
## and rocks out) and then place() to put the buildings up; battle.gd puts Red's defenders at the buildings'
## posts and its vehicles at `vehicle_spots`.
##
## Layout: a street grid STREETS x STREETS around the centre, about 420 m across, the plaza in the middle block.
## Every other block has four plots; about a third of them get a building that faces the nearest street.
## Buildings are city_buildings.gd (they crumble); while that file is missing, solid props houses stand in.

const GD := preload("res://scripts/data/game_data.gd")
const CITY_PATH := "res://scripts/battle/city_buildings.gd"
const PROPS_PATH := "res://scripts/battle/props.gd"

const LINES := [-175.0, -105.0, -35.0, 35.0, 105.0, 175.0]   # street centre lines (offsets from the centre)
const STREET_W := 12.0
const HALF := 210.0                                           # the town reaches this far from its centre
## Footprints (x, z) of each kind, as city_buildings.gd builds them (faces -Z = the street).
const FOOT := {"house_s": Vector2(10, 10), "house_m": Vector2(12, 14), "house_l": Vector2(16, 16),
	"shops": Vector2(24, 10), "tower": Vector2(12, 12), "hall": Vector2(20, 28)}
const KIND_WEIGHTS := {"house_s": 5, "house_m": 5, "house_l": 3, "shops": 3, "tower": 1}


## Plan a town around `center` (x, z). Returns a Dictionary:
##   center: Vector2, rect: Rect2 (x, z), streets: Array of PackedVector2Array,
##   plots: Array of {id, kind, pos: Vector2, yaw}, plaza: Vector2, vehicle_spots: Array of Vector2,
##   animal_spots: Array of [kind, Vector2]
## city = a downtown (Goat War Front's cities): more of the plots are full, and many more are towers.
## landmarks = ids from landmarks.gd (a city's famous buildings): each takes a whole block, in LM_BLOCKS order.
## Their spots go in t["landmarks"] = [{id, pos: Vector2, yaw}] (terrain.gd builds them).
const LM_BLOCKS := [Vector2i(1, 3), Vector2i(3, 1), Vector2i(3, 3), Vector2i(1, 1), Vector2i(2, 4), Vector2i(4, 2)]
static func plan(center: Vector2, biome: String, seed_value: int, city := false, landmarks: Array = []) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value * 31 + 7
	var t := {"center": center, "rect": Rect2(center - Vector2(HALF, HALF), Vector2(HALF * 2.0, HALF * 2.0)),
		"streets": [], "plots": [], "plaza": center, "vehicle_spots": [], "animal_spots": [], "empty": [], "landmarks": []}
	var lm_at := {}
	for i in mini(landmarks.size(), LM_BLOCKS.size()):
		lm_at[LM_BLOCKS[i]] = str(landmarks[i])
	# streets: the grid, each line a little longer than the town so they join the roads outside
	for o in LINES:
		var a := PackedVector2Array()
		var b := PackedVector2Array()
		var s := -HALF - 20.0
		while s <= HALF + 20.0:
			a.append(center + Vector2(o, s))
			b.append(center + Vector2(s, o))
			s += 8.0
		t["streets"].append(a)
		t["streets"].append(b)
	# blocks between the lines: four plots each
	var id := 0
	var nb := LINES.size() - 1
	var tower_left := 12 if city else 2
	for bx in range(nb):
		for bz in range(nb):
			var x0: float = LINES[bx] + STREET_W * 0.5
			var x1: float = LINES[bx + 1] - STREET_W * 0.5
			var z0: float = LINES[bz] + STREET_W * 0.5
			var z1: float = LINES[bz + 1] - STREET_W * 0.5
			var mid := center + Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			if bx == nb / 2 and bz == nb / 2:
				continue           # the plaza: open
			if lm_at.has(Vector2i(bx, bz)):
				# a landmark: the whole block, its front to the plaza side
				var to_c := center - mid
				var lyaw := 0.0 if absf(to_c.y) >= absf(to_c.x) and to_c.y < 0.0 else (PI if absf(to_c.y) >= absf(to_c.x) else (PI * 0.5 if to_c.x < 0.0 else -PI * 0.5))
				t["landmarks"].append({"id": lm_at[Vector2i(bx, bz)], "pos": mid, "yaw": lyaw})
				continue
			var hall_here := bx == nb / 2 and bz == nb / 2 - 1
			if hall_here:
				# the market hall faces the plaza across the street
				t["plots"].append({"id": id, "kind": "hall", "pos": mid, "yaw": PI})
				id += 1
				continue
			var edge := bx == 0 or bz == 0 or bx == nb - 1 or bz == nb - 1
			for q in range(4):
				var qx := 0 if q % 2 == 0 else 1
				var qz := 0 if q < 2 else 1
				var cx := lerpf(x0, x1, 0.25 + 0.5 * qx)
				var cz := lerpf(z0, z1, 0.25 + 0.5 * qz)
				var p := center + Vector2(cx, cz)
				var fill := (0.28 if edge else 0.48) if not city else (0.5 if edge else 0.8)
				if rng.randf() > fill:
					t["empty"].append(p)
					continue
				# face the street nearest this plot (front = -Z of the building)
				var dxs := [absf(cx - x0), absf(x1 - cx), absf(cz - z0), absf(z1 - cz)]
				var yaws := [PI * 0.5, -PI * 0.5, 0.0, PI]   # front (-Z) turned to the -x, +x, -z or +z street
				var bi := 0
				for k in range(4):
					if dxs[k] < dxs[bi]:
						bi = k
				var kind := _pick(rng, tower_left > 0 and not edge)
				if city and tower_left > 0 and not edge and rng.randf() < 0.45:
					kind = "tower"
				if kind == "tower":
					tower_left -= 1
				t["plots"].append({"id": id, "kind": kind, "pos": p, "yaw": yaws[bi]})
				id += 1
	# Red's vehicles: the plaza and street crossings near the middle
	var plaza: Vector2 = center
	t["vehicle_spots"] = [plaza + Vector2(-12, 8), plaza + Vector2(12, -8),
		center + Vector2(LINES[1], LINES[2]), center + Vector2(LINES[4], LINES[3]),
		center + Vector2(LINES[2], LINES[4]), center + Vector2(LINES[3], LINES[1])]
	# animals: in the plaza, the empty lots, and (camels / cows) grazing just outside the town
	var lots: Array = t["empty"].duplicate()
	lots.shuffle()
	var big := "camel" if biome == "desert" else "cow"
	var spots := []
	for i in range(mini(8, lots.size())):
		spots.append(["goat" if i % 2 == 0 else "chicken", lots[i]])
	for i in range(mini(4, maxi(0, lots.size() - 8))):
		spots.append(["donkey", lots[8 + i]])
	spots.append(["chicken", plaza + Vector2(6, 14)])
	spots.append(["donkey", plaza + Vector2(-16, -14)])
	for i in range(3):
		var a := rng.randf_range(-0.9, 0.9) + (PI if i == 1 else 0.0)
		spots.append([big, center + Vector2(cos(a), sin(a)) * (HALF + 60.0)])
	t["animal_spots"] = spots
	return t


static func _pick(rng: RandomNumberGenerator, tower_ok: bool) -> String:
	var total := 0.0
	for k in KIND_WEIGHTS:
		if k == "tower" and not tower_ok:
			continue
		total += float(KIND_WEIGHTS[k])
	var r := rng.randf() * total
	for k in KIND_WEIGHTS:
		if k == "tower" and not tower_ok:
			continue
		r -= float(KIND_WEIGHTS[k])
		if r <= 0.0:
			return str(k)
	return "house_s"


static func in_town(t: Dictionary, x: float, z: float, margin: float = 0.0) -> bool:
	if t.is_empty():
		return false
	return (t["rect"] as Rect2).grow(margin).has_point(Vector2(x, z))


static func has_crumbling() -> bool:
	return ResourceLoader.exists(CITY_PATH)


## Put the buildings up (called by terrain.gd under its "Buildings" node). Returns Array of
## {id, kind, node, pos: Vector3, yaw, city: bool} (city = a crumbling city_buildings.gd building).
static func place(t: Dictionary, root: Node3D, terrain: Node, biome: String, seed_value: int) -> Array:
	var out := []
	var C = load(CITY_PATH) if ResourceLoader.exists(CITY_PATH) else null
	if C != null and not C.can_instantiate():
		C = null
	var P = load(PROPS_PATH) if ResourceLoader.exists(PROPS_PATH) else null
	for plot in t["plots"]:
		var p: Vector2 = plot["pos"]
		var y: float = terrain.height_at(p.x, p.y)
		var node: Node3D = null
		var city := false
		if C != null:
			node = C.build(str(plot["kind"]), biome, seed_value * 100 + int(plot["id"]))
			city = node != null
		if node == null and P != null and P.has_method("building"):
			node = P.building("warehouse" if str(plot["kind"]) in ["hall", "shops"] else "house", biome)
		if node == null:
			continue
		node.position = Vector3(p.x, y - 0.05, p.y)
		node.rotation.y = float(plot["yaw"])
		node.name = "B%d" % int(plot["id"])
		node.set_meta("bid", int(plot["id"]))
		root.add_child(node)
		out.append({"id": int(plot["id"]), "kind": str(plot["kind"]), "node": node, "pos": node.position, "yaw": float(plot["yaw"]), "city": city})
	return out
