extends Node3D
## Dev showcase for the city landmarks (landmarks.gd): one landmark at a time, a 3/4 view and a low view of each,
## and its rubble. Run windowed:
##   godot --path . res://scenes/dev/landmarks_showcase.tscn -- --shot=<folder> [--ids=a,b|all]

const LM := preload("res://scripts/battle/landmarks.gd")

var cam: Camera3D
var sun: DirectionalLight3D


func _arg(n: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + n + "="):
			return a.substr(n.length() + 3)
		if a == "--" + n:
			return "1"
	return fallback


func _ready() -> void:
	_environment()
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 4000
	add_child(cam)
	cam.current = true
	_shoot.call_deferred()


func _shoot() -> void:
	var shot := _arg("shot", "/tmp/landmarks").trim_suffix("/")
	var want := _arg("ids", "all").split(",")
	for i in 10:
		await get_tree().process_frame
	for id in LM.ids():
		if not (want.has("all") or want.has(id)):
			continue
		var n: Node3D = LM.build(id)
		add_child(n)
		var h := float(n.get_meta("height", 20.0))
		var foot: Vector2 = n.get_meta("foot", Vector2(20, 20))
		var d := maxf(h, maxf(foot.x, foot.y)) * 1.6 + 6.0
		var views := [["a", Vector3(d * 0.6, h * 0.35 + 2.0, -d * 0.85), Vector3(0, h * 0.45, 0)],
			["b", Vector3(-d * 0.9, h * 0.15 + 1.5, -d * 0.4), Vector3(0, h * 0.5, 0)]]
		for v in views:
			cam.global_position = v[1]
			cam.look_at(v[2], Vector3.UP)
			for i in 8:
				await get_tree().process_frame
			var path := "%s/%s_%s.png" % [shot, id, v[0]]
			get_viewport().get_texture().get_image().save_png(path)
			print("saved ", path)
		# its rubble
		(n.get_node("Whole") as Node3D).visible = false
		var rb := n.get_node_or_null("Rubble")
		if rb:
			rb.visible = true
		cam.global_position = Vector3(d * 0.45, maxf(6.0, d * 0.25), -d * 0.45)
		cam.look_at(Vector3.ZERO, Vector3.UP)
		for i in 8:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png("%s/%s_rubble.png" % [shot, id])
		n.queue_free()
		await get_tree().process_frame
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
	sun.directional_shadow_max_distance = 600.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2000, 2000)
	ground.mesh = pm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.42, 0.5, 0.3)
	ground.material_override = gm
	add_child(ground)
