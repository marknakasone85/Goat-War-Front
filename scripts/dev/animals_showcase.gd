extends Node3D
## Dev showcase for models_animal.gd: every kind and variant standing, walking, running, grazing and alarmed.
##   godot --headless --path . res://scenes/dev/animals_showcase.tscn -- --check        (builds + animates everything, exit 0/1)
##   godot --path . res://scenes/dev/animals_showcase.tscn -- --screenshot=<file.png> --shot-delay=1 --quit-after-shot
##       [--views=a,b,c]   (one png per view: <file>_<view>.png; views: overview, close_<kind>, var_<kind>, far)
## Layout: one block per variant (x), one row per kind (z), the five states side by side, all facing left (-X).

const Animals := preload("res://scripts/battle/models_animal.gd")

const STATES := {
	"stand": {},
	"walk": {"speed": 1.3},
	"run": {"speed": 6.0},
	"graze": {"graze": true},
	"alarm": {"alarm": 1.0},
}
const STATE_ORDER := ["stand", "walk", "run", "graze", "alarm"]
const ROW := 4.5
const COL := 3.4
const BLOCK := 19.0

var cam: Camera3D
var entries: Array = []  # [model, kind, state]


func _arg(n: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + n + "="):
			return a.substr(n.length() + 3)
		if a == "--" + n:
			return "1"
	return fallback


func _speed_for(kind: String, state: String) -> float:
	if state == "walk":
		return 1.3
	if state == "run":
		return {"camel": 9.0, "chicken": 4.0}.get(kind, 6.0)
	return 0.0


func _st(kind: String, state: String) -> Dictionary:
	var d: Dictionary = (STATES[state] as Dictionary).duplicate()
	d["speed"] = _speed_for(kind, state)
	return d


func _ready() -> void:
	if _arg("check") != "":
		_check()
		return
	_environment()
	var kinds := Animals.kinds()
	for vi in 4:
		for ki in kinds.size():
			var kind: String = kinds[ki]
			if vi >= Animals.variants(kind):
				continue
			for si in STATE_ORDER.size():
				var m := Animals.build(kind, vi)
				m.position = Vector3(vi * BLOCK + si * COL, 0, ki * ROW)
				m.rotation.y = PI * 0.5
				add_child(m)
				entries.append([m, kind, STATE_ORDER[si]])
	# warm the animation up
	for i in 60:
		_tick(1.0 / 30.0)
	if _arg("screenshot") != "":
		_shots.call_deferred()


func _tick(dt: float) -> void:
	for e in entries:
		Animals.animate(e[0], _st(e[1], e[2]), dt)


func _process(dt: float) -> void:
	_tick(dt)


func _environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var pm := ProceduralSkyMaterial.new()
	pm.sky_top_color = Color(0.35, 0.55, 0.85)
	pm.sky_horizon_color = Color(0.75, 0.82, 0.88)
	pm.ground_horizon_color = Color(0.7, 0.68, 0.6)
	sky.sky_material = pm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pl := PlaneMesh.new()
	pl.size = Vector2(400, 400)
	ground.mesh = pl
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.5, 0.45, 0.32)
	gm.roughness = 1.0
	pl.material = gm
	ground.position = Vector3(40, 0, 10)
	add_child(ground)
	cam = Camera3D.new()
	cam.fov = 40.0
	add_child(cam)


func _view(name: String) -> void:
	var tgt := Vector3.ZERO
	var pos := Vector3.ZERO
	for e in entries:
		(e[0] as Node3D).visible = true
	var kinds := Animals.kinds()
	if name == "overview":
		tgt = Vector3(7.0, 0.6, 9.0)
		pos = Vector3(8.0, 9.0, 36.0)
		cam.fov = 50.0
	elif name == "far":
		tgt = Vector3(7.0, 0.5, 9.0)
		pos = Vector3(8.0, 3.0, 66.0)
		cam.fov = 28.0
	elif name.begins_with("close_") or name.begins_with("var_"):
		var parts := name.split("_")
		var ki := kinds.find(parts[1])
		var vi := 0
		if name.begins_with("var_"):
			vi = int(parts[2]) if parts.size() > 2 else 0
		tgt = Vector3(vi * BLOCK + 6.8, 1.0, ki * ROW)
		for e in entries:
			(e[0] as Node3D).visible = (e[1] == kinds[ki] and absf((e[0] as Node3D).position.x - tgt.x) < 9.0)
		pos = tgt + Vector3(0.5, 0.9, {"chicken": 3.6, "goat": 6.5}.get(kinds[ki], 9.5))
		if kinds[ki] == "chicken":
			tgt.y = 0.25
		cam.fov = 40.0
	cam.global_position = pos
	cam.look_at(tgt, Vector3.UP)


func _shots() -> void:
	await get_tree().create_timer(float(_arg("shot-delay", "1"))).timeout
	var base := _arg("screenshot")
	var views := _arg("views", "overview").split(",")
	for v in views:
		_view(v)
		for i in 4:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		var path := base if views.size() == 1 else base.get_basename() + "_" + v + ".png"
		img.save_png(path)
		print("saved ", path)
	if _arg("quit-after-shot") != "":
		get_tree().quit()


func _finite(n: Node) -> bool:
	if n is Node3D:
		var t := (n as Node3D).transform
		for v in [t.origin, t.basis.x, t.basis.y, t.basis.z]:
			if not (is_finite(v.x) and is_finite(v.y) and is_finite(v.z)):
				return false
	for c in n.get_children():
		if not _finite(c):
			return false
	return true


func _bounds(n: Node, bb: Array) -> void:
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		var mi := n as MeshInstance3D
		var box := mi.global_transform * mi.get_aabb()
		bb[0] = box if bb[0] == null else (bb[0] as AABB).merge(box)
	for c in n.get_children():
		_bounds(c, bb)


func _check() -> void:
	var ok := true
	var states := {"stand": {}, "walk": {"speed": 1.2}, "trot": {"speed": 3.5}, "run": {"speed": 6.0}, "sprint": {"speed": 9.0},
		"graze": {"graze": true}, "alarm": {"alarm": 1.0, "speed": 0.0}, "turn": {"speed": 2.0, "turn": 1.5}}
	print("kind variant tris  size(LxHxW m)  groundY")
	for kind: String in Animals.kinds():
		for v in Animals.variants(kind) + 2:
			var m := Animals.build(kind, v)
			if m == null:
				ok = false
				print("FAIL build ", kind, v)
				continue
			add_child(m)
			for sn: String in states:
				for i in 90:
					Animals.animate(m, states[sn], 1.0 / 30.0)
					if i % 15 == 0 and not _finite(m):
						ok = false
						print("FAIL non-finite ", kind, v, sn)
			for i in 60:
				Animals.animate(m, {}, 1.0 / 30.0)
			var bb := [null]
			_bounds(m, bb)
			var b: AABB = bb[0]
			if v < Animals.variants(kind):
				print("%-8s %d  %5d  %.2f x %.2f x %.2f   %.3f" % [kind, v, Animals.triangle_count(m), b.size.z, b.end.y, b.size.x, b.position.y])
			if b.position.y < -0.08 or b.position.y > 0.08:
				ok = false
				print("FAIL feet not on ground ", kind, v, b.position.y)
			m.queue_free()
	print("Animals check: ", "OK" if ok else "FAILED")
	get_tree().quit(0 if ok else 1)
