extends Node3D
## The animals of a City Assault town: camels (cows in a green town), donkeys, goats and chickens. They wander
## and graze, and RUN AWAY from the fighting: shots and explosions near them (battle.add_heat / shake_at call
## scare()) and vehicles driving at them. They are never targets: they're on no physics layer, so rounds go
## straight through and nobody can hurt them. Every computer runs its own (they're only scenery).
## Models: models_animal.gd (simple shapes stand in while it's missing).

const MODELS_PATH := "res://scripts/battle/models_animal.gd"
## kind -> [how many in a group, walk m/s, run m/s, how far it spooks (m)]
const KINDS := {"camel": [2, 1.2, 8.0, 70.0], "cow": [2, 1.0, 5.5, 60.0], "donkey": [1, 1.1, 6.0, 60.0],
	"goat": [3, 1.0, 6.5, 55.0], "chicken": [4, 0.7, 4.0, 40.0]}
const ANIMATE_DIST := 260.0       # further than this from the camera they only move (no leg animation)
const SHOW_DIST := 600.0

var battle: Node
var herd: Array = []              # [{node, kind, home, yaw, speed, state, t, dir, alarm, variant}]
var _models = null
var _rng := RandomNumberGenerator.new()
var _check_t := 0.0
var _blds: Array = []             # [Vector2 centre, radius] of the town's buildings (to walk round)


func setup(b: Node) -> void:
	battle = b
	_rng.seed = int(b.map.get("seed", 81)) * 7 + 3
	if ResourceLoader.exists(MODELS_PATH) and not Settings.has_arg("no-models"):
		var m = load(MODELS_PATH)
		_models = m if m and m.can_instantiate() else null
	for e in b.terrain.town_buildings:
		var n: Node3D = e["node"]
		_blds.append([Vector2(n.global_position.x, n.global_position.z), float(n.get_meta("radius", 8.0)) * 0.85])
	for spot in b.terrain.town.get("animal_spots", []):
		var kind := str(spot[0])
		if not KINDS.has(kind):
			continue
		var c: Vector2 = spot[1]
		for i in range(int(KINDS[kind][0])):
			_add(kind, c + Vector2(_rng.randf_range(-5, 5), _rng.randf_range(-5, 5)))


func _add(kind: String, p: Vector2) -> void:
	var variant := _rng.randi() % 3
	var node: Node3D = null
	if _models and _models.has_method("build"):
		node = _models.build(kind, variant)
	if node == null:
		node = _stand_in(kind)
	add_child(node)
	var pos := Vector3(p.x, battle.terrain.height_at(p.x, p.y), p.y)
	node.global_position = pos
	var yaw := _rng.randf() * TAU
	node.rotation.y = yaw
	herd.append({"node": node, "kind": kind, "home": pos, "yaw": yaw, "speed": 0.0, "state": "graze",
		"t": _rng.randf_range(1.0, 6.0), "dir": Vector3.FORWARD, "alarm": 0.0, "goal": pos, "anim": {}})


func _stand_in(kind: String) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	var size: float = {"camel": 2.2, "cow": 1.5, "donkey": 1.3, "goat": 0.8, "chicken": 0.35}.get(kind, 1.0)
	cap.radius = size * 0.3
	cap.height = size * 1.4
	mi.mesh = cap
	mi.rotation.x = PI * 0.5
	mi.position.y = size * 0.7
	var mat := StandardMaterial3D.new()
	mat.albedo_color = {"camel": Color(0.76, 0.6, 0.38), "cow": Color(0.15, 0.13, 0.12), "donkey": Color(0.5, 0.48, 0.46),
		"goat": Color(0.9, 0.88, 0.84), "chicken": Color(0.95, 0.93, 0.9)}.get(kind, Color.GRAY)
	mi.material_override = mat
	root.add_child(mi)
	return root


## Something frightening happened at p: every animal within its spook distance (+ r) runs away from it.
func scare(p: Vector3, r: float) -> void:
	for a in herd:
		var n: Node3D = a["node"]
		var d := Vector2(n.global_position.x - p.x, n.global_position.z - p.z)
		var reach := float(KINDS[a["kind"]][3]) + r
		if d.length_squared() > reach * reach:
			continue
		var away := Vector3(d.x, 0.0, d.y)
		if away.length() < 0.5:
			away = Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1))
		# a little randomness so a herd scatters instead of running in a line
		a["dir"] = away.normalized().rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
		a["state"] = "flee"
		a["t"] = _rng.randf_range(6.0, 12.0)
		a["alarm"] = 1.0


func _process(dt: float) -> void:
	if herd.is_empty() or battle == null:
		return
	_check_t -= dt
	if _check_t <= 0.0:
		_check_t = 0.5
		_vehicles_near()
	var cam := get_viewport().get_camera_3d()
	var cam_p := cam.global_position if cam else Vector3.ZERO
	for a in herd:
		_step(a, dt, cam_p)


## Vehicles driving at the animals spook them too.
func _vehicles_near() -> void:
	for a in herd:
		var n: Node3D = a["node"]
		for u in battle.units_near(n.global_position, 35.0):
			if u.is_vehicle and u.alive and not u.air and (u.linear_velocity as Vector3).length() > 3.0:
				scare(u.global_position, 0.0)
				return


func _step(a: Dictionary, dt: float, cam_p: Vector3) -> void:
	var n: Node3D = a["node"]
	var p := n.global_position
	var info: Array = KINDS[a["kind"]]
	a["t"] = float(a["t"]) - dt
	a["alarm"] = maxf(0.0, float(a["alarm"]) - dt * 0.15)
	var want_speed := 0.0
	var dir: Vector3 = a["dir"]
	match str(a["state"]):
		"flee":
			want_speed = float(info[2])
			if float(a["t"]) <= 0.0:
				a["state"] = "graze"
				a["t"] = _rng.randf_range(4.0, 9.0)
				a["home"] = p          # settle down wherever it ended up
		"walk":
			want_speed = float(info[1])
			var to: Vector3 = (a["goal"] as Vector3) - p
			to.y = 0.0
			if to.length() < 1.5 or float(a["t"]) <= 0.0:
				a["state"] = "graze"
				a["t"] = _rng.randf_range(3.0, 10.0)
			else:
				dir = to.normalized()
		_:
			if float(a["t"]) <= 0.0:
				a["state"] = "walk"
				a["t"] = 12.0
				var home: Vector3 = a["home"]
				var g := home + Vector3(_rng.randf_range(-18, 18), 0, _rng.randf_range(-18, 18))
				a["goal"] = g
	# go round buildings, stay on the map
	var p2 := Vector2(p.x, p.z)
	for bl in _blds:
		var c: Vector2 = bl[0]
		var rr: float = bl[1] + 1.5
		var d := p2 - c
		if d.length() < rr + 4.0 and d.length() > 0.01:
			var push := (1.0 - (d.length() - rr) / 4.0)
			dir = (dir + Vector3(d.x, 0, d.y).normalized() * clampf(push, 0.0, 1.5) * 1.5).normalized()
	if absf(p.x) > 900.0 or absf(p.z) > 900.0:
		dir = (Vector3(-p.x, 0, -p.z)).normalized()
	a["dir"] = dir
	a["speed"] = move_toward(float(a["speed"]), want_speed, dt * (8.0 if want_speed > float(a["speed"]) else 4.0))
	var sp := float(a["speed"])
	if sp > 0.05:
		var yaw_want := atan2(-dir.x, -dir.z)
		a["yaw"] = rotate_toward(float(a["yaw"]), yaw_want, dt * (4.0 if a["state"] == "flee" else 1.5))
		var f := Vector3(-sin(float(a["yaw"])), 0, -cos(float(a["yaw"])))
		p += f * sp * dt
		var gy: float = battle.terrain.height_at(p.x, p.z)
		if battle.terrain.water_depth(p.x, p.z) > 0.5:
			p -= f * sp * dt         # don't wade into deep water: turn round next time
			a["dir"] = -dir
		else:
			p.y = gy
		n.global_position = p
		n.rotation.y = float(a["yaw"])
	var dc := p.distance_to(cam_p)
	n.visible = dc < SHOW_DIST
	if n.visible and dc < ANIMATE_DIST and _models and _models.has_method("animate"):
		var st: Dictionary = a["anim"]
		st["speed"] = sp
		st["graze"] = a["state"] == "graze"
		st["alarm"] = float(a["alarm"])
		st["turn"] = 0.0
		_models.animate(n, st, dt)
