extends Node3D
## Dev showcase for Goat War Front's scenery and goats: a sector statue, the HQ statue, a hostage pen, a toppled
## statue and a squad of goat soldiers. Run windowed:
##   godot --path . res://scenes/dev/goat_showcase.tscn -- --shot=<folder> [--views=a,b|all] [--keep]

const GD := preload("res://scripts/data/game_data.gd")
const Models := preload("res://scripts/battle/models.gd")
const Props := preload("res://scripts/battle/goat_props.gd")

var cam: Camera3D
var sun: DirectionalLight3D
var pen: Node3D


func _arg(n: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + n + "="):
			return a.substr(n.length() + 3)
		if a == "--" + n:
			return "1"
	return fallback


func _ready() -> void:
	_environment()
	var st := Props.statue(1.0)
	add_child(st)
	var hq := Props.statue(1.6)
	hq.position = Vector3(-40, 0, 30)
	add_child(hq)
	var down := Props.statue(1.0)
	down.position = Vector3(40, 0, 20)
	add_child(down)
	(down.get_node("Top") as Node3D).rotation.x = -1.45
	pen = Props.pen(6)
	pen.position = Vector3(22, 0, -18)
	pen.rotation.y = 0.4
	add_child(pen)
	for i in 6:
		var cid: String = GD.GOAT_CLASSES[i % 4]
		var s := Models.build_soldier(cid, 0, "woodland")
		s.position = Vector3(-6.0 + i * 2.4, 0, -12.0 + (i % 2) * 1.5)
		s.rotation.y = PI
		add_child(s)
		Models.animate_soldier(s, {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.1, "weapon": GD.CLASSES[cid]["weapons"][0]}, 0.1)
	# the Horde's vehicles: junkyard paint, horns and flag
	var vx := -22.0
	for vid in ["mbt", "light_tank", "jeep", "apc"]:
		var v := Models.build_vehicle(vid, 0, "goat")
		v.add_child(Props.vehicle_decor(vid, GD.VEHICLES[vid]))
		v.position = Vector3(vx, 0, -24)
		v.rotation.y = PI + 0.5
		add_child(v)
		vx += 11.0
	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 3000
	add_child(cam)
	cam.current = true
	if _arg("keep") == "":
		_shoot.call_deferred()


func _process(_dt: float) -> void:
	# the hostages wave
	var t := Time.get_ticks_msec() / 1000.0
	for p in pen.get_node("People").get_children():
		var k := float(p.get_index())
		(p.get_node("ArmL") as Node3D).rotation.z = 0.5 + 0.35 * sin(t * 6.0 + k)
		(p.get_node("ArmR") as Node3D).rotation.z = -0.5 - 0.35 * sin(t * 6.0 + k + 1.0)


func _views() -> Array:
	return [
		{"name": "statue", "pos": Vector3(14, 6, -26), "at": Vector3(0, 7, 0)},
		{"name": "squad", "pos": Vector3(3, 2.2, -22), "at": Vector3(0, 4, 0)},
		{"name": "pen", "pos": Vector3(22, 6, -34), "at": Vector3(22, 1, -18)},
		{"name": "overview", "pos": Vector3(10, 30, -70), "at": Vector3(0, 5, 10)},
		{"name": "goat_vehicles", "pos": Vector3(-4, 5, -42), "at": Vector3(-6, 1.5, -24)},
	]


func _shoot() -> void:
	var shot := _arg("shot", "/tmp/goats")
	var want := _arg("views", "all").split(",")
	for i in 30:
		await get_tree().process_frame
	for v in _views():
		if not (want.has("all") or want.has(v["name"])):
			continue
		cam.global_position = v["pos"]
		cam.look_at(v["at"], Vector3.UP)
		for i in 6:
			await get_tree().process_frame
		RenderingServer.force_draw(false)
		var path: String = shot.trim_suffix("/") + "/" + str(v["name"]) + ".png"
		get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
	get_tree().quit()


func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.32, 0.5, 0.78)
	psm.sky_horizon_color = Color(0.68, 0.74, 0.8)
	sky.sky_material = psm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	env.glow_enabled = true
	env.glow_intensity = 0.4
	env.glow_hdr_threshold = 1.2
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42), deg_to_rad(-38), 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 200.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(600, 600)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.5, 0.3)
	ground.material_override = gm
	add_child(ground)
