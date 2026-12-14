extends Node3D
## The ending of Goat War Front (after the Comet Crater): the camera rolls past a goat statue for every place we freed.
## Each one topples as its name stamps LIBERATED! and our flag goes up; fireworks all the way; then our army under
## "CONGRATULATIONS! You freed the world from the Goat World Order. HUMANS RULE!" and the credits.
## Esc, Space or a click: back to the menu. Test: godot --path . res://scenes/ending.tscn

const GD := preload("res://scripts/data/game_data.gd")
const Models := preload("res://scripts/battle/models.gd")
const Props := preload("res://scripts/battle/goat_props.gd")
const LOOK_PATH := "res://scripts/battle/look.gd"

const GAP := 46.0              # metres between the statues
const PER := 2.6               # seconds per place
const END_AT := 2.5            # the rolling starts after this

var cam: Camera3D
var statues: Array = []        # [statue node, flag node, place, toppled]
var _t := 0.0
var _ui: CanvasLayer
var _title: Label
var _sub: Label
var _stamp: Label
var _credits: Label
var _sparks: Array = []        # [node, velocity, life]
var _fw_t := 0.0
var _soldiers: Array = []
var _done := false


func _ready() -> void:
	var look = load(LOOK_PATH) if ResourceLoader.exists(LOOK_PATH) else null
	var we := WorldEnvironment.new()
	we.environment = look.make_environment("temperate", Settings.quality) if look else Environment.new()
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	if look:
		look.setup_sun(sun, "temperate", Settings.quality)
	sun.rotation = Vector3(deg_to_rad(-14), deg_to_rad(-70), 0)       # a golden sunset
	sun.light_color = Color(1.0, 0.78, 0.55)
	sun.directional_shadow_max_distance = 260.0
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(4000, 4000)
	g.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.44, 0.22)
	g.material_override = m
	add_child(g)
	var road := MeshInstance3D.new()
	var rp := PlaneMesh.new()
	rp.size = Vector2(GAP * 16.0, 12.0)
	road.mesh = rp
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.45, 0.37, 0.25)
	road.material_override = rm
	road.position = Vector3(GAP * 6.0, 0.02, 0)
	add_child(road)
	# a statue for every level, along the road, each with its goat flag
	for i in GD.GOAT_LEVELS.size():
		var lv: Dictionary = GD.GOAT_LEVELS[i]
		var st := Props.statue(1.0 if not lv.get("final", false) else 1.6)
		st.position = Vector3(i * GAP, 0, -24.0)
		st.rotation.y = 0.0
		add_child(st)
		var fl := Props.goat_flag()
		fl.position = Vector3(i * GAP + 12.0, 0, -14.0)
		add_child(fl)
		statues.append([st, fl, str(lv.get("place", lv["name"])), false])
	# our army waiting at the end of the road
	var classes := ["assault", "heavy", "scout", "engineer"]
	var end_x := (GD.GOAT_LEVELS.size() - 1) * GAP + 30.0
	for k in 12:
		var s := Models.build_soldier(classes[k % 4], 1, "woodland")
		s.position = Vector3(end_x + (k % 4) * 2.6, 0, 6.0 + (k / 4) * 2.4)
		s.rotation.y = PI * 0.75
		add_child(s)
		_soldiers.append([s, {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.6, "weapon": GD.CLASSES[classes[k % 4]]["weapons"][0],
			"sprint": false, "air": false, "firing": false, "dead": false, "ph": randf() * TAU}])
	var tank := Models.build_vehicle("mbt", 1, "woodland")
	tank.position = Vector3(end_x + 16.0, 0, 18.0)
	tank.rotation.y = PI * 0.8
	add_child(tank)
	cam = Camera3D.new()
	cam.fov = 55
	cam.far = 4000
	add_child(cam)
	cam.current = true
	_make_ui()
	if Sfx.has_method("music_play"):
		Sfx.music_play("menu")
	if Sfx.has_method("music_sting"):
		Sfx.music_sting("victory")


func _make_ui() -> void:
	_ui = CanvasLayer.new()
	add_child(_ui)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0, 0, 0, 0.0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.name = "Shade"
	_ui.add_child(shade)
	_title = _label(64, Color(1, 0.86, 0.45))
	_title.position = Vector2(0, 90)
	_sub = _label(26, Color(0.9, 0.95, 1))
	_sub.position = Vector2(0, 180)
	_stamp = _label(72, Color(0.5, 1.0, 0.45))
	_stamp.position = Vector2(0, 560)
	_credits = _label(22, Color(0.85, 0.88, 0.85))
	_credits.position = Vector2(0, 300)
	_title.text = "THE WORLD, CITY BY CITY"
	_sub.text = "Every statue smashed. Every hostage free."


func _label(size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 10)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.size = Vector2(1600, 120)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD
	_ui.add_child(l)
	return l


func _unhandled_input(e: InputEvent) -> void:
	if _t < 1.5:
		return
	if (e is InputEventKey and e.pressed and (e.keycode == KEY_ESCAPE or e.keycode == KEY_SPACE or e.keycode == KEY_ENTER)) \
			or (e is InputEventMouseButton and e.pressed):
		_leave()


func _leave() -> void:
	if _done:
		return
	_done = true
	get_tree().change_scene_to_file("res://scenes/menu.tscn")


func _process(dt: float) -> void:
	_t += dt
	if Settings.has_arg("shots") and int(_t / 6.0) != int((_t - dt) / 6.0):
		# --shots=<dir>: a picture every 6 s (tests), quit at the end
		get_viewport().get_texture().get_image().save_png("%s/ending_%02d.png" % [Settings.arg("shots"), int(_t / 6.0)])
		if _t > 48.0:
			Settings.quit_game()
	var n := statues.size()
	var roll := clampf((_t - END_AT) / PER, 0.0, float(n) + 1.2)
	# the camera rolls along the road, a little ahead of the statue whose turn it is
	var cx := roll * GAP - 30.0
	cam.position = Vector3(cx, 7.0 + 1.5 * sin(_t * 0.3), 34.0)
	cam.look_at(Vector3(cx + 30.0, 7.0, -20.0), Vector3.UP)
	var idx := int(floor(roll - 0.35))
	if idx >= 0 and idx < n and not statues[idx][3]:
		_liberate(idx)
	if idx >= 0 and idx < n:
		_stamp.text = "%s\nLIBERATED!" % str(statues[idx][2]).to_upper()
		var since := roll - 0.35 - float(idx)
		_stamp.modulate.a = clampf(since * 3.0, 0.0, 1.0) * clampf((1.0 - since) * 4.0, 0.0, 1.0)
		_stamp.scale = Vector2.ONE * (1.0 + 0.4 * maxf(0.0, 0.3 - since))
		_stamp.pivot_offset = Vector2(800, 60)
	elif roll >= float(n):
		_stamp.modulate.a = 0.0
	# the end: the army, the big words, the credits
	if roll >= float(n) + 0.2:
		_title.text = "CONGRATULATIONS!"
		_sub.text = "You freed the world from the GOAT WORLD ORDER.\nHUMANS RULE!   VICTORY!"
		_credits.text = "\n\n\n\nGOAT WAR FRONT\nJacob's War Front, part 2\n\nMade for Jacob, his friends and his family.\nThe goats started it (they headbutted the kids at the farm).\n\nGoat sounds: \"Herd of goats bleating\" by stephan (public domain)\nEverything else made in code with Godot\n\nPress SPACE or click to go back"
		_credits.modulate.a = clampf((roll - float(n) - 0.2) * 1.5, 0.0, 1.0)
		var shade: ColorRect = _ui.get_node("Shade")
		shade.color.a = clampf((roll - float(n) - 0.2) * 0.5, 0.0, 0.45)
	for e: Array in _soldiers:
		var st: Dictionary = e[1]
		st["aim_pitch"] = 0.7 + 0.25 * sin(_t * 4.0 + float(st["ph"]))       # cheering, rifles in the air
		st["firing"] = fmod(_t + float(st["ph"]), 2.5) < 0.15
		Models.animate_soldier(e[0], st, dt)
	# fireworks the whole way
	_fw_t -= dt
	if _fw_t <= 0.0:
		_fw_t = randf_range(0.18, 0.45)
		var p := cam.global_position + Vector3(randf_range(-10.0, 120.0), randf_range(35.0, 70.0), randf_range(-160.0, -60.0))
		_burst(p, [Color(1.0, 0.3, 0.25), Color(0.3, 0.6, 1.0), Color(1.0, 0.9, 0.3), Color(0.4, 1.0, 0.4), Color(1.0, 1.0, 1.0)][randi() % 5])
	for sp: Array in _sparks.duplicate():
		var nd: Node3D = sp[0]
		sp[2] = float(sp[2]) - dt
		if float(sp[2]) <= 0.0:
			nd.queue_free()
			_sparks.erase(sp)
			continue
		var v: Vector3 = sp[1]
		v.y -= 6.0 * dt
		v *= 1.0 - 0.9 * dt
		sp[1] = v
		nd.position += v * dt
		nd.scale = Vector3.ONE * clampf(float(sp[2]), 0.05, 1.0)


func _liberate(i: int) -> void:
	statues[i][3] = true
	var st: Node3D = statues[i][0]
	var top: Node3D = st.get_node("Top")
	var tw := create_tween()
	tw.tween_property(top, "rotation:x", -1.45, 1.1).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		Sfx.play3d("rock_smash", st.global_position + Vector3(0, 3, -6)))
	var fl: Node3D = statues[i][1]
	var ban: Node3D = fl.get_node("Banner")
	var ours: Node3D = fl.get_node("Ours")
	var tf := create_tween()
	tf.tween_property(ban, "position:y", 1.6, 0.8)
	tf.tween_callback(func() -> void:
		ban.visible = false
		ours.visible = true)
	tf.tween_property(ours, "position:y", 9.6, 1.0)
	Sfx.play2d("capture", -6.0)


func _burst(p: Vector3, col: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 6.0
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 3
	for i in 26:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = p
		add_child(mi)
		var dir := Vector3(randf_range(-1, 1), randf_range(-0.6, 1), randf_range(-1, 1)).normalized()
		_sparks.append([mi, dir * randf_range(16.0, 26.0), randf_range(1.4, 2.2)])
	Sfx.play3d("flak_burst", p, -10.0, randf_range(0.9, 1.2))
