extends Node3D
## Do the graphics settings change what a player can see? A striped board stands behind fog, then behind smoke, on Low,
## High and Ultra; each number is how much of the board's contrast still gets through (100 = clear, 0 = hidden).
## The rule (CLAUDE.md): the three columns must stay close together.
##   godot --path . --resolution 1280x720 --fixed-fps 60 --disable-vsync res://scenes/dev/fair_test.tscn -- [--only=fog|smoke] [--shots=<dir>]

const Look := preload("res://scripts/battle/look.gd")
const Effects := preload("res://scripts/battle/effects.gd")
const NAMES := ["Low", "High", "Ultra"]

var cam := Camera3D.new()
var env_node := WorldEnvironment.new()
var sun: DirectionalLight3D
var board := MeshInstance3D.new()
var fog_ref := 1.0


func _ready() -> void:
	get_window().always_on_top = true        # a covered window isn't drawn on a Mac, and the test would wait for ever
	add_child(cam)
	add_child(env_node)
	cam.global_position = Vector3(0, 6, 0)
	cam.far = 4000.0
	cam.current = true
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6000, 6000)
	g.mesh = pm
	add_child(g)
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	board.mesh = q
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, cull_disabled;\nvoid fragment() { ALBEDO = vec3(step(0.5, fract(UV.x * 12.0)) * 0.5); }"
	var m := ShaderMaterial.new()
	m.shader = sh
	board.material_override = m
	add_child(board)
	_run()


## The board fills the same part of the picture at every distance (so only the air in between changes).
func _place(dist: float) -> void:
	board.position = Vector3(0, 6.0 + dist * 0.12, -dist)
	board.scale = Vector3(dist * 0.6, dist * 0.2, 1.0)
	cam.fov = 40.0


func _environment(biome: String, q: int) -> void:
	var e: Environment = Look.make_environment(biome, q)
	e.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	e.tonemap_exposure = 1.0
	e.adjustment_enabled = false
	e.glow_enabled = false
	env_node.environment = e
	if sun:
		sun.queue_free()
	sun = DirectionalLight3D.new()
	add_child(sun)
	Look.setup_sun(sun, biome, q)


## White stripes minus black stripes, in light (not screen) values.
func _contrast(save := "") -> float:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	if save != "":
		img.save_png(save)
	var w := 0.0
	var b := 0.0
	var n := 0
	var px := Vector2(img.get_size()) / get_viewport().get_visible_rect().size
	for i in 12:
		for j in 24:
			for half in 2:
				var u := (i + 0.25 + 0.5 * half) / 12.0 - 0.5
				var p := board.global_transform * Vector3(u, (j + 0.5) / 24.0 - 0.5, 0)
				var s := cam.unproject_position(p) * px
				var c := img.get_pixel(clampi(int(s.x), 0, img.get_width() - 1), clampi(int(s.y), 0, img.get_height() - 1)).srgb_to_linear().get_luminance()
				if half == 0:
					b += c
				else:
					w += c
			n += 1
	return (w - b) / n


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	var shots := Settings.arg("shots")
	await _frames(10)
	_environment("temperate", 0)
	env_node.environment.fog_enabled = false
	_place(100.0)
	await _frames(20)
	fog_ref = await _contrast()
	print("FAIR reference contrast %.3f" % fog_ref)
	if Settings.arg("only") == "fire":
		# no board: explosions and burning wrecks in the jungle's haze (look for pale octagons round the fire)
		seed(3)
		board.visible = false
		env_node.environment = Look.make_environment("jungle", Settings.quality)
		cam.fov = 30.0
		var fx := Effects.new()
		add_child(fx)
		for z in [120.0, 420.0]:
			cam.fov = 30.0 if z < 200.0 else 9.0
			cam.look_at(Vector3(0, 8, -z))
			fx.explosion(Vector3(-22, 0, -z), Vector3.UP, 5.0, "vehicle")
			fx.explosion(Vector3(14, 0, -z), Vector3.UP, 5.0, "bomb")
			await _frames(26)
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/fire_%d.png" % [shots, int(z)])
			await _frames(30)
		get_tree().quit()
		return
	if Settings.arg("only") != "smoke":
		for biome in ["temperate", "desert", "jungle", "snow", "mountains", "island"]:
			for d in [100.0, 250.0, 1000.0]:
				var row := []
				for q in 3:
					_environment(biome, q)
					_place(d)
					await _frames(24)
					row.append(100.0 * await _contrast() / fog_ref)
				print("FAIR fog   %-9s %5d m   Low %3.0f   High %3.0f   Ultra %3.0f   spread %.0f" % [biome, int(d), row[0], row[1], row[2], row.max() - row.min()])
	if Settings.arg("only") != "fog":
		for d in [70.0, 300.0]:
			var row := []
			for q in 3:
				Settings.quality = q
				_environment("temperate", q)
				env_node.environment.fog_enabled = false
				_place(d)
				var fx := Effects.new()
				add_child(fx)
				for k in 5:
					fx.wreck_fire(Vector3((k - 2) * d * 0.12, 0, -d * 0.8), 3.0)
				await _frames(60 * 7)
				var sum := 0.0
				for k in 12:
					await _frames(30)
					sum += await _contrast("%s/smoke_%d_%s.png" % [shots, int(d), NAMES[q]] if shots != "" and k == 0 else "")
				row.append(100.0 * sum / 12.0 / fog_ref)
				fx.queue_free()
				await _frames(5)
			print("FAIR smoke behind five burning wrecks, %d m   Low %.0f   High %.0f   Ultra %.0f   spread %.0f" % [int(d), row[0], row[1], row[2], row.max() - row.min()])
	get_tree().quit()
