extends Node3D
## The ending of Goat War Front (after the Comet Crater). 2.0.9, the owner: "the ending scene needs to show a world
## globe with the places and then the goats falling after each campaign".
## Out in space, the Earth (scripts/menu/world_map.gd, made in code) with a goat standing on every place the Horde
## held, by its red goat flag. The camera flies from place to place in the order they were won; at each one the goat
## topples and tumbles off into space, the flag turns to ours, the ground glows green and the name stamps
## LIBERATED! The Grand Billy falls last, from the Comet Crater. Then the whole world, fireworks, and our army
## cheering under "CONGRATULATIONS!" and the credits.
## Esc, Space or a click: back to the menu. Test: godot --path . res://scenes/ending.tscn (-- --shots=<dir>)

const GD := preload("res://scripts/data/game_data.gd")
const Models := preload("res://scripts/battle/models.gd")
const Props := preload("res://scripts/battle/goat_props.gd")
const World := preload("res://scripts/menu/world_map.gd")
const LOOK_PATH := "res://scripts/battle/look.gd"

const R := 10.0                # the globe's radius
const INTRO := 3.5             # seconds of the whole world before the first place
const PER := 3.0               # seconds per place
const FLY := 1.1               # of which flying there
const ARMY := Vector3(5000, 0, 0)     # the army's set, far from the globe (the credits)
## Where each level is on the globe [latitude, longitude] (made-up places where they could be).
const GEO := {
	"farm": [42.0, -93.5], "pitchfork": [38.5, -98.0], "stampede": [23.0, 48.0], "airstrike": [35.0, 71.0], "newyork": [40.7, -74.0],
	"london": [51.5, -0.1], "highlands": [57.2, -4.8], "amazon": [-3.5, -62.0], "cairo": [30.0, 31.2],
	"arctic": [78.0, 16.0], "moscow": [55.8, 37.6], "tokyo": [35.6, 139.8], "vegas": [36.2, -115.1],
	"crater": [-24.0, 133.0],
}

var cam: Camera3D
var globe: Node3D
var places: Array = []         # {n, goat, flag, glow, name, title, done, fall_t, spin}
var _t := 0.0
var _ui: CanvasLayer
var _title: Label
var _sub: Label
var _stamp: Label
var _small: Label
var _credits: Label
var _sparks: Array = []        # [node, velocity, life]
var _fw_t := 0.0
var _soldiers: Array = []
var _done := false
var _end_at := 0.0             # when the globe part ends (the army and the credits)
var _cam_dir := Vector3(0, 0.3, 1).normalized()
var _space_env: Environment
var _army_env: Environment
var _we: WorldEnvironment
var _sun: DirectionalLight3D
var _army_sun: DirectionalLight3D


func _ready() -> void:
	_we = WorldEnvironment.new()
	_space_env = _make_space()
	_we.environment = _space_env
	add_child(_we)
	cam = Camera3D.new()
	cam.fov = 50
	cam.near = 0.05
	cam.far = 9000
	add_child(cam)
	cam.current = true
	# the sun rides with the camera, a little up and to the left, so the side we look at is always in daylight
	_sun = DirectionalLight3D.new()
	_sun.light_energy = 1.25
	_sun.light_color = Color(1.0, 0.97, 0.9)
	_sun.shadow_enabled = true
	_sun.directional_shadow_max_distance = 60.0
	add_child(_sun)
	_build_globe()
	_build_army()
	_make_ui()
	_end_at = INTRO + PER * float(places.size()) + 3.5
	if Sfx.has_method("music_play"):
		Sfx.music_play("menu")
	if Sfx.has_method("music_sting"):
		Sfx.music_sting("victory")


func _make_space() -> Environment:
	var env := Environment.new()
	var img := Image.create(2048, 1024, false, Image.FORMAT_RGB8)
	img.fill(Color(0.004, 0.006, 0.02))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 2600:
		var x := rng.randi_range(0, 2047)
		var y := rng.randi_range(0, 1023)
		var b := rng.randf_range(0.25, 1.0)
		var tint := [Color(1, 1, 1), Color(0.8, 0.88, 1.0), Color(1.0, 0.9, 0.75)][rng.randi() % 3] as Color
		img.set_pixel(x, y, tint * b)
		if b > 0.9:
			for o: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				img.set_pixel(clampi(x + o.x, 0, 2047), clampi(y + o.y, 0, 1023), tint * b * 0.4)
	var sky_mat := PanoramaSkyMaterial.new()
	sky_mat.panorama = ImageTexture.create_from_image(img)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.36, 0.5)
	env.ambient_light_energy = 0.55
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_bloom = 0.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	return env


func _build_globe() -> void:
	globe = Node3D.new()
	add_child(globe)
	var earth := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = R
	sm.height = R * 2.0
	sm.radial_segments = 128
	sm.rings = 64
	earth.mesh = sm
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(World.make_image(1024, 512))
	m.roughness = 0.75
	m.metallic_specular = 0.3
	earth.material_override = m
	globe.add_child(earth)
	# a thin blue glow round the edge: the air
	var air := MeshInstance3D.new()
	var am := SphereMesh.new()
	am.radius = R * 1.035
	am.height = R * 2.07
	am.radial_segments = 96
	am.rings = 48
	air.mesh = am
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, blend_add, depth_draw_never, cull_back;\n" \
		+ "void fragment() {\n\tfloat rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);\n" \
		+ "\tALBEDO = vec3(0.3, 0.55, 1.0) * pow(rim, 4.0) * 1.2;\n}\n"
	var smat := ShaderMaterial.new()
	smat.shader = sh
	air.material_override = smat
	air.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	globe.add_child(air)
	# a goat, its red flag and a red glow on every place the Horde held, in the order they were won
	for i in GD.GOAT_LEVELS.size():
		var lv: Dictionary = GD.GOAT_LEVELS[i]
		var geo: Array = GEO.get(str(lv.get("id", "")), [0.0, float(i) * 27.0 - 160.0])
		var n := World.to_dir(float(geo[0]), float(geo[1]))
		var final: bool = lv.get("final", false)
		var base := _surface_basis(n)
		var p := n * R
		var glow := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.75 if not final else 1.1
		cm.bottom_radius = cm.top_radius
		cm.height = 0.03
		glow.mesh = cm
		var gm := StandardMaterial3D.new()
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.albedo_color = Color(1.0, 0.15, 0.1, 0.42)
		gm.emission_enabled = true
		gm.emission = Color(1.0, 0.2, 0.1)
		glow.material_override = gm
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		glow.transform = Transform3D(base, p + n * 0.02)
		globe.add_child(glow)
		var goat := Node3D.new()            # a pivot at its hooves: it tips over from there
		goat.transform = Transform3D(base, p)
		globe.add_child(goat)
		var gmdl := Models.build_soldier("goat_king" if final else "goat_grunt", 0, "desert")
		gmdl.scale = Vector3.ONE * (0.95 if not final else 1.15)
		gmdl.rotation.y = PI * 0.15
		goat.add_child(gmdl)
		var flag := Props.goat_flag()
		flag.transform = Transform3D(base, p + base.x * 1.0 + base.z * 0.35).scaled_local(Vector3.ONE * 0.14)
		globe.add_child(flag)
		var name_l := Label3D.new()
		name_l.text = str(lv.get("place", lv["name"])).to_upper()
		name_l.font_size = 64
		name_l.outline_size = 14
		name_l.pixel_size = 0.0045
		name_l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		name_l.modulate = Color(1, 0.75, 0.6)
		name_l.no_depth_test = false
		name_l.position = p + n * 2.4
		globe.add_child(name_l)
		places.append({"n": n, "goat": goat, "model": gmdl, "flag": flag, "glow": glow, "glow_mat": gm, "label": name_l,
			"name": str(lv.get("place", lv["name"])), "title": str(lv["name"]), "final": final, "done": false,
			"fall_t": -1.0, "spin": Vector3(randf_range(-2, 2), randf_range(-3, 3), randf_range(2, 4)),
			"anim": {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.0, "weapon": "slingshot", "sprint": false,
				"air": false, "firing": false, "dead": false}})


## Standing on the globe at n: up = n, the goat's "forward" round towards the south (so it faces our camera).
func _surface_basis(n: Vector3) -> Basis:
	var north := (Vector3.UP - n * n.y)
	if north.length() < 0.01:
		north = Vector3.FORWARD
	north = north.normalized()
	var x := n.cross(north).normalized()     # east... a right-handed basis with Y = n and Z = towards the north
	return Basis(x, n, north)


func _build_army() -> void:
	# our army waiting on a sunlit field for the credits (far from the globe: only seen at the end)
	_army_env = Environment.new()
	var look = load(LOOK_PATH) if ResourceLoader.exists(LOOK_PATH) else null
	if look:
		_army_env = look.make_environment("temperate", Settings.quality)
	_army_sun = DirectionalLight3D.new()
	add_child(_army_sun)
	if look:
		look.setup_sun(_army_sun, "temperate", Settings.quality)
	_army_sun.rotation = Vector3(deg_to_rad(-14), deg_to_rad(-70), 0)
	_army_sun.light_color = Color(1.0, 0.78, 0.55)
	_army_sun.directional_shadow_max_distance = 200.0
	_army_sun.visible = false
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2000, 2000)
	g.mesh = pm
	var mm := StandardMaterial3D.new()
	mm.albedo_color = Color(0.36, 0.44, 0.22)
	g.material_override = mm
	g.position = ARMY
	add_child(g)
	var classes := ["assault", "heavy", "scout", "engineer"]
	for k in 16:
		var s := Models.build_soldier(classes[k % 4], 1, "woodland")
		s.position = ARMY + Vector3((k % 4) * 2.6 - 4.0, 0, (k / 4) * 2.4)
		s.rotation.y = PI * 0.9 + randf_range(-0.2, 0.2)
		add_child(s)
		_soldiers.append([s, {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.6, "weapon": GD.CLASSES[classes[k % 4]]["weapons"][0],
			"sprint": false, "air": false, "firing": false, "dead": false, "ph": randf() * TAU}])
	for k in 2:
		var tank := Models.build_vehicle("mbt", 1, "woodland")
		tank.position = ARMY + Vector3(-16.0 + 32.0 * k, 0, 12.0)
		tank.rotation.y = PI * (0.85 + 0.3 * k)
		add_child(tank)
	var heli := Models.build_vehicle("attack_heli", 1, "woodland")
	heli.position = ARMY + Vector3(10, 14, -6)
	heli.rotation.y = PI
	heli.name = "Heli"
	add_child(heli)


func _make_ui() -> void:
	_ui = CanvasLayer.new()
	add_child(_ui)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0, 0, 0, 0.0)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.name = "Shade"
	_ui.add_child(shade)
	_title = _label(60, Color(1, 0.86, 0.45))
	_title.position = Vector2(0, 70)
	_sub = _label(26, Color(0.9, 0.95, 1))
	_sub.position = Vector2(0, 160)
	_stamp = _label(68, Color(0.5, 1.0, 0.45))
	_stamp.position = Vector2(0, 560)
	_small = _label(24, Color(0.92, 0.95, 1.0))
	_small.position = Vector2(0, 720)
	_credits = _label(22, Color(0.85, 0.88, 0.85))
	_credits.position = Vector2(0, 280)
	_title.text = "THE WORLD, PLACE BY PLACE"
	_sub.text = "Every statue smashed. Every hostage free."
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var sz := get_viewport().get_visible_rect().size
	for l: Label in [_title, _sub, _stamp, _small, _credits]:
		l.size.x = sz.x
	_stamp.position.y = sz.y * 0.62
	_small.position.y = sz.y * 0.62 + 170.0
	_stamp.pivot_offset = Vector2(sz.x * 0.5, 60)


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
	Net.go_to("res://scenes/menu.tscn")


func _process(dt: float) -> void:
	_t += dt
	if Settings.has_arg("shots") and int(_t / 2.5) != int((_t - dt) / 2.5):
		# --shots=<dir>: a picture every 2.5 s (tests), quit at the end
		get_viewport().get_texture().get_image().save_png("%s/ending_%02d.png" % [Settings.arg("shots"), int(_t / 2.5)])
		if _t > _end_at + 9.0:
			Settings.quit_game()
	if _t < _end_at:
		_globe_part(dt)
	else:
		_army_part(dt)
	_fireworks(dt)


func _globe_part(dt: float) -> void:
	var n := places.size()
	var k := (_t - INTRO) / PER             # which place, and how far through its turn
	var i := int(floor(k))
	var f := k - float(i)
	var want: Vector3
	var dist: float
	if _t < INTRO:
		want = places[0]["n"]
		dist = lerpf(38.0, 30.0, _t / INTRO)
		want = (want + Vector3(0, 0, 0.4)).normalized()
	elif i < n:
		var from: Vector3 = places[i - 1]["n"] if i > 0 else _cam_dir
		var to: Vector3 = places[i]["n"]
		var ff := smoothstep(0.0, FLY / PER, f)
		want = from.slerp(to, ff) if from.dot(to) > -0.98 else to
		var gap := from.angle_to(to)
		dist = lerpf(R + 7.0, R + 7.0 + gap * 9.0, sin(ff * PI)) if i > 0 else lerpf(30.0, R + 7.0, ff)
		if f * PER > FLY and not places[i]["done"]:
			_liberate(i)
		var since := f * PER - FLY - 0.2
		if since > 0.0:
			var final: bool = places[i]["final"]
			_stamp.text = "%s\n%s" % [str(places[i]["name"]).to_upper(), "THE GRAND BILLY IS BEATEN!" if final else "LIBERATED!"]
			_stamp.modulate.a = clampf(since * 3.0, 0.0, 1.0) * clampf((PER - FLY - 0.2 - since) * 3.0, 0.0, 1.0)
			_stamp.scale = Vector2.ONE * (1.0 + 0.4 * maxf(0.0, 0.3 - since))
			_small.text = str(places[i]["title"])
			_small.modulate.a = _stamp.modulate.a
		else:
			_stamp.modulate.a = 0.0
			_small.modulate.a = 0.0
	else:
		# the whole world, free: pull right back and turn round it
		var back := _t - (INTRO + PER * float(n))
		want = (places[n - 1]["n"] as Vector3).slerp(World.to_dir(28.0, 20.0), clampf(back / 2.5, 0.0, 1.0))
		want = want.rotated(Vector3.UP, back * 0.15)
		dist = lerpf(R + 7.0, 34.0, smoothstep(0.0, 2.5, back))
		_stamp.modulate.a = 0.0
		_small.modulate.a = 0.0
		_title.text = "THE WHOLE WORLD IS FREE!"
		_sub.text = "Not one goat is left standing."
	if _t < INTRO:
		_title.modulate.a = 1.0
	elif _t < _end_at - 3.5:
		_title.modulate.a = clampf(1.0 - (_t - INTRO) * 1.5, 0.0, 1.0)
	else:
		_title.modulate.a = clampf((_t - (_end_at - 3.5)) * 2.0, 0.0, 1.0)
	_sub.modulate.a = _title.modulate.a
	_cam_dir = _cam_dir.slerp(want.normalized(), minf(1.0, dt * 6.0)) if _t > 0.1 else want.normalized()
	# look at the place from a little to its south, so the goats stand up in the picture
	var north := (Vector3.UP - _cam_dir * _cam_dir.y)
	north = north.normalized() if north.length() > 0.01 else Vector3.FORWARD
	var eye := _cam_dir * dist - north * minf(3.2, (dist - R) * 0.45)
	cam.position = eye
	cam.look_at(_cam_dir * R * 0.97 if dist < R + 12.0 else Vector3.ZERO, north)
	_sun.global_basis = Basis.looking_at(-(eye.normalized() + cam.global_basis.x * 0.6 + north * 0.5).normalized(), Vector3.UP)
	# the goats: bobbing while they wait, tumbling into space once their place is free
	for j in n:
		var lab: Label3D = places[j]["label"]
		var now := j == i and _t >= INTRO
		lab.pixel_size = lerpf(lab.pixel_size, 0.006 if now else 0.003, minf(1.0, dt * 5.0))
		lab.modulate.a = 1.0 if now else 0.7
	for p: Dictionary in places:
		var g: Node3D = p["goat"]
		if float(p["fall_t"]) < 0.0:
			Models.animate_soldier(p["model"], p["anim"], dt)
			continue
		p["fall_t"] = float(p["fall_t"]) + dt
		var ft := float(p["fall_t"])
		if ft < 0.45:
			var b0 := _surface_basis(p["n"])
			g.basis = b0.rotated(b0.x, -ft / 0.45 * 1.4)
		else:
			# off it goes: away from the Earth, spinning, smaller and smaller
			var out: Vector3 = p["n"]
			g.position += out * (2.0 + ft * 6.0) * dt
			g.rotate(Vector3(p["spin"]).normalized(), dt * 5.0)
			g.scale = Vector3.ONE * clampf(1.6 - ft * 0.6, 0.02, 1.0)
			if ft > 3.0:
				g.visible = false


## A place is free: its goat topples off the globe, the flag turns to ours, the glow turns green.
func _liberate(i: int) -> void:
	var p: Dictionary = places[i]
	p["done"] = true
	p["fall_t"] = 0.0
	var gm: StandardMaterial3D = p["glow_mat"]
	var tw := create_tween()
	tw.tween_property(gm, "albedo_color", Color(0.3, 1.0, 0.35, 0.42), 0.6)
	tw.parallel().tween_property(gm, "emission", Color(0.2, 1.0, 0.3), 0.6)
	var lab: Label3D = p["label"]
	create_tween().tween_property(lab, "modulate", Color(0.6, 1.0, 0.6), 0.6)
	var fl: Node3D = p["flag"]
	var ban: Node3D = fl.get_node("Banner")
	var ours: Node3D = fl.get_node("Ours")
	var tf := create_tween()
	tf.tween_property(ban, "position:y", 1.6, 0.6)
	tf.tween_callback(func() -> void:
		ban.visible = false
		ours.visible = true)
	tf.tween_property(ours, "position:y", 9.6, 0.8)
	Sfx.play2d("capture", -6.0)
	Sfx.play2d("ui_click", -4.0)
	var gp: Vector3 = (p["n"] as Vector3) * R
	for c in 2:
		_burst(gp + (p["n"] as Vector3) * (2.0 + c * 0.8) + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)),
			[Color(0.4, 1.0, 0.4), Color(1.0, 0.9, 0.3), Color(0.3, 0.6, 1.0)][c], 0.07)
	if p["final"]:
		Sfx.play3d("goat_death", cam.global_position + cam.global_basis.z * -3.0, 6.0, 0.8)
	else:
		Sfx.play3d("goat_hurt", cam.global_position + cam.global_basis.z * -3.0, 0.0, randf_range(0.9, 1.2))


func _army_part(dt: float) -> void:
	if _we.environment != _army_env:
		_we.environment = _army_env
		_sun.visible = false
		_army_sun.visible = true
		globe.visible = false
		cam.fov = 55
		_stamp.modulate.a = 0.0
		_small.modulate.a = 0.0
	var at := _t - _end_at
	cam.position = ARMY + Vector3(-2.0 + at * 0.4, 2.0 + at * 0.1, 15.0 - at * 0.25)
	cam.look_at(ARMY + Vector3(0, 2.6, 2.0), Vector3.UP)
	_title.text = "CONGRATULATIONS!"
	_title.modulate.a = 1.0
	_sub.text = "You freed the world from the GOAT WORLD ORDER.\nHUMANS RULE!   VICTORY!"
	_sub.modulate.a = 1.0
	_credits.text = "\n\n\n\nGOAT WAR FRONT\nJacob's War Front, part 2\n\nMade for Jacob, his friends and his family.\nThe goats started it (they headbutted the kids at the farm).\n\nGoat sounds: \"Herd of goats bleating\" by stephan (public domain)\nEverything else made in code with Godot\n\nPress SPACE or click to go back"
	_credits.modulate.a = clampf(at * 0.8, 0.0, 1.0)
	var shade: ColorRect = _ui.get_node("Shade")
	shade.color.a = clampf(at * 0.4, 0.0, 0.45)
	for e: Array in _soldiers:
		var st: Dictionary = e[1]
		st["aim_pitch"] = 0.7 + 0.25 * sin(_t * 4.0 + float(st["ph"]))       # cheering, rifles in the air
		st["firing"] = fmod(_t + float(st["ph"]), 2.5) < 0.15
		Models.animate_soldier(e[0], st, dt)
	var heli: Node3D = get_node_or_null("Heli")
	if heli:
		Models.animate_vehicle(heli, {"rotor": 1.0, "throttle": 0.6}, dt)
		heli.position.y = ARMY.y + 14.0 + 0.6 * sin(_t * 1.1)


func _fireworks(dt: float) -> void:
	_fw_t -= dt
	if _fw_t <= 0.0 and (_t > _end_at - 3.5):
		_fw_t = randf_range(0.18, 0.45)
		var col: Color = [Color(1.0, 0.3, 0.25), Color(0.3, 0.6, 1.0), Color(1.0, 0.9, 0.3), Color(0.4, 1.0, 0.4), Color(1.0, 1.0, 1.0)][randi() % 5]
		if _t < _end_at:
			# round the free world
			var d := Vector3(randf_range(-1, 1), randf_range(-0.6, 1), randf_range(-1, 1)).normalized()
			_burst(d * R * randf_range(1.25, 1.6), col, 0.35)
		else:
			var p := ARMY + Vector3(randf_range(-60.0, 60.0), randf_range(30.0, 60.0), randf_range(-120.0, -50.0))
			_burst(p, col, 1.0)
	for sp: Array in _sparks.duplicate():
		var nd: Node3D = sp[0]
		sp[2] = float(sp[2]) - dt
		if float(sp[2]) <= 0.0:
			nd.queue_free()
			_sparks.erase(sp)
			continue
		var v: Vector3 = sp[1]
		if _t >= _end_at:
			v.y -= 6.0 * dt
		v *= 1.0 - 0.9 * dt
		sp[1] = v
		nd.position += v * dt
		nd.scale = Vector3.ONE * clampf(float(sp[2]), 0.05, 1.0) * float(sp[3])


## A firework: `k` scales it (1 = over the army's field, small round the globe).
func _burst(p: Vector3, col: Color, k: float) -> void:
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
		_sparks.append([mi, dir * randf_range(16.0, 26.0) * k, randf_range(1.4, 2.2), k])
	Sfx.play3d("flak_burst", p, -10.0, randf_range(0.9, 1.2))
