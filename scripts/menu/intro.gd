extends Node3D
## HOW IT ALL BEGAN: the opening of Goat War (2.2.0, the owner: "a small cutscene in the beginning... goats trying to
## headbutt kids that are eating ice cream at the farm, and then transitions to enslavement of humanity across the globe...
## building barns and bases and drawing power from these giant goat statues, just so the people understand what it's
## about"). About 48 seconds, and SPACE, Esc or a click skips it:
##   the farm (ice cream, BONK!), the comet, the goats evolve, the globe turns red, the pens, the barns, the statues that
##   give the goats their power, and our army (with the kids, who want their ice cream back).
## It plays by itself before your first Goat War battle (Profile "intro_seen"); the Goat War page has WATCH THE STORY.
## Everything is made of the game's own models. The kids and the ice cream are in intro_props.gd, the tune in intro_tune.gd.
##   Intro.then = {...}      # the battle to start afterwards ({} = back to the menu's Goat War page)
## Tests: godot --path . res://scenes/intro.tscn -- --mute [--from=statue] [--only] [--shots=<dir> [--shot-every=0.5]]

const GD := preload("res://scripts/data/game_data.gd")
const GetReady := preload("res://scripts/menu/get_ready.gd")
const Ending := preload("res://scripts/menu/ending.gd")          # where every place is on the globe, and its night sky
const World := preload("res://scripts/menu/world_map.gd")
const Tune := preload("res://scripts/menu/intro_tune.gd")
const P := preload("res://scripts/menu/intro_props.gd")
const Radio := preload("res://scripts/battle/radio.gd")
const Models := preload("res://scripts/battle/models.gd")
const Animals := preload("res://scripts/battle/models_animal.gd")
const Goats := preload("res://scripts/battle/goat_props.gd")
const Farm := preload("res://scripts/battle/props.gd")
const Look := preload("res://scripts/battle/look.gd")
const Effects := preload("res://scripts/battle/effects.gd")

static var then := {}

## What is told, where, and in which lights. The petting zoo after the war (petting_zoo.gd) and the flash back to the farm in
## the last blow (flashback.gd) are made from this same script with other lists.
var shots: Array = SHOTS
var places: Array = ["farm", "camp", "army"]
var lights: Array = LIGHTS.keys()
var heading := "HOW IT ALL BEGAN"

## Every shot: its name (the functions _in_<name> and _do_<name>), seconds, where, which light, and what is said:
## [seconds into the shot, the caption, what the voice says when that's different].
const SHOTS := [
	["farm", 3.8, "farm", "day", [[0.5, "It all started on a farm, on a sunny day."]]],
	["stare", 2.4, "farm", "day", [[0.1, "Nobody was watching the goats..."]]],
	["bonk", 4.3, "farm", "day", [[1.5, "They HEADBUTTED the kids! For no reason at all!", "They headbutted the kids! For no reason at all!"]]],
	["lick", 3.0, "farm", "day", [[0.4, "And then they ate the ice cream."]]],
	["comet", 3.8, "farm", "night", [[0.3, "That night, a green comet fell on the farm."]]],
	["evolve", 4.4, "farm", "night", [[0.2, "The goats ate the glowing grass, and they EVOLVED.", "The goats ate the glowing grass, and they evolved."]]],
	["globe", 7.4, "globe", "space", [[0.2, "The HORNED HORDE marched out across the world.", "The Horned Horde marched out across the world."], [4.0, "City after city fell to the goats."]]],
	["pens", 3.6, "camp", "dusk", [[0.2, "They locked the people up in pens."]]],
	["barns", 3.6, "camp", "dusk", [[0.2, "They built big red barns, to raise an army."]]],
	["statue", 7.0, "camp", "dusk", [[0.2, "And they built giant GOAT STATUES.", "And they built giant goat statues."], [3.4, "The statues give the goats their POWER.", "The statues give the goats their power."]]],
	["army", 7.8, "army", "dawn", [[0.3, "But we still have an army."], [3.2, "Smash the statues. Free the people. And get our ice cream back!"]]],
]
const AT := {"farm": Vector3.ZERO, "camp": Vector3(320, 0, 0), "army": Vector3(-320, 0, 0), "globe": Vector3.ZERO}
const R := 10.0                        # the globe's radius
const CRATER := Vector3(-1, 0, -58)    # where the comet comes down, behind the farm
const G := 9.8
const GREEN := Color(0.4, 1.0, 0.25)
const KIDS := [Vector3(-1.35, 0, 0.1), Vector3(0.05, 0, -0.15), Vector3(1.4, 0, 0.15)]
const HERD := [Vector3(0.1, 0, -7.2), Vector3(-2.4, 0, -8.4), Vector3(2.6, 0, -8.9), Vector3(5.6, 0, -11.0)]

var cam: Camera3D
var fx: Node3D
var _sets := {}
var _airs := {}
var _we: WorldEnvironment
var _sun: DirectionalLight3D
var _shot := -1
var _t := 0.0                 # seconds into this shot
var _act := 0.0               # ... as the actors live it (slower during a slow-motion hit)
var _rate := 1.0
var _said := 0
var _on := false
var _done := false
var _age := 0.0               # since the opening began (a click that opened it mustn't skip it)
var _world_img: Image
var _tune_wav: AudioStreamWAV
var _jobs: Array[int] = []
var _tune: AudioStreamPlayer
var _voice := ""

var _kids: Array = []         # {n, how, v, spin, stars}
var _cones: Array = []        # {n, how: hand / fly / down / hat, v, t}
var _herd: Array = []         # {n, st, v}
var _splats: Array = []
var _comet_ball: Node3D
var _comet: Node3D
var _tail: Array = []
var _glow: Node3D
var _evolved: Array = []      # {quad, goat, at, done, st}
var _flash: MeshInstance3D
var _front: OmniLight3D
var _places: Array = []
var _stain: ShaderMaterial
var _guards: Array = []
var _pen: Node3D
var _barns: Array = []
var _march: Array = []
var _statue: Node3D
var _pray: Array = []
var _orbs: MultiMeshInstance3D
var _statue_light: OmniLight3D
var _ours: Array = []
var _tanks: Array = []
var _heli: Node3D
var _frames := 0
var _slow := 0.0
var _last_us := 0
var _marks := {}              # things that happen once in a shot

var _black: ColorRect
var _white: ColorRect
var _bars: Array = []
var _cap: Label
var _head: Label
var _title: Label
var _pops: Array = []         # [label, world position, age]


# ---------------------------------------------------------------- getting it on screen
func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Engine.time_scale = 1.0
	Settings.apply_render_scale(get_viewport())
	Sfx.music_stop(0.6)
	_make_ui()
	cam = Camera3D.new()
	cam.near = 0.1
	cam.far = 9000
	add_child(cam)
	cam.current = true
	# the globe's picture and the tune take a second to make: on worker threads, while the farm plays
	_jobs.append(WorkerThreadPool.add_task(func() -> void: _world_img = World.make_image(1024, 512)))
	_jobs.append(WorkerThreadPool.add_task(func() -> void: _tune_wav = Tune.make(), true))
	_pick_voice()
	# build the sets a piece at a time behind the title
	for step: Callable in [_make_world, _make_farm, _make_camp, _make_army]:
		await get_tree().process_frame
		await get_tree().process_frame
		if _done:
			return
		step.call()
	await get_tree().process_frame
	_on = true
	print("INTRO starts")
	var first := 0
	for i in shots.size():
		if shots[i][0] == Settings.arg("from", "farm"):
			first = i
	_go(first)


func _exit_tree() -> void:
	if not _done:
		print("INTRO left after %.1f s (the battle started)" % _age)
	for j in _jobs:
		WorkerThreadPool.wait_for_task_completion(j)
	if _voice != "":
		DisplayServer.tts_stop()


func _input(e: InputEvent) -> void:
	if _age < 0.7 or _done:
		return
	if (e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]) \
			or (e is InputEventMouseButton and e.pressed) or (e is InputEventJoypadButton and e.pressed):
		get_viewport().set_input_as_handled()
		_leave()


func _leave() -> void:
	if _done:
		return
	_done = true
	print("INTRO over after %.1f s (shot %s)" % [_age, shots[clampi(_shot, 0, shots.size() - 1)][0]])
	if not Profile.data.get("intro_seen", false):
		Profile.data["intro_seen"] = true
		Profile.save()
	if _tune:
		_tune.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var cfg := then
	then = {}
	if not cfg.is_empty() and not Net.is_online():
		Net.start_offline(cfg)
		return
	if not Net.is_online():          # (a friend waiting on Wi-Fi goes back to the lobby)
		GetReady.then = "goats"
	Net.go_to("res://scenes/menu.tscn")


func _go(i: int) -> void:
	if i >= shots.size() or (Settings.has_arg("only") and _shot >= 0):
		if Settings.has_arg("shots"):
			Settings.quit_game()
		else:
			_leave()
		return
	if Settings.has_arg("probe") and _shot >= 0:
		print("INTRO %s: %.0f pictures a second, the slowest took %.0f ms" % [shots[_shot][0], _frames / maxf(_t, 0.01), _slow])
	_frames = 0
	_slow = 0.0
	var s: Array = shots[i]
	var cut: bool = _shot < 0 or shots[_shot][3] != s[3]
	_shot = i
	_t = 0.0
	_act = 0.0
	_rate = 1.0
	_said = 0
	_marks.clear()
	_cap.text = ""
	if cut:
		for k: String in _sets:
			(_sets[k] as Node3D).visible = k == s[2] or (k == "ground" and s[2] != "globe")
		_light(str(s[3]))
	call("_in_" + str(s[0]))


func _process(dt: float) -> void:
	if Settings.has_arg("probe") and _on:          # test: is it smooth?
		_frames += 1
		_slow = maxf(_slow, (Time.get_ticks_usec() - _last_us) / 1000.0)
	_last_us = Time.get_ticks_usec()
	dt = minf(dt, 0.1)
	_age += dt
	if not _on or _done:
		return
	_head.visible = false
	_t += dt
	_act += dt * _rate
	var s: Array = shots[_shot]
	var secs: float = s[1]
	call("_do_" + str(s[0]), dt)
	var lines: Array = s[4]
	if _said < lines.size() and _t >= float(lines[_said][0]):
		var l: Array = lines[_said]
		_cap.text = str(l[1])
		_say(str(l[2]) if l.size() > 2 else str(l[1]))
		_said += 1
	# black between two places, and at the very end
	var after: bool = _shot + 1 >= shots.size() or shots[_shot + 1][3] != s[3]
	var before: bool = _shot == 0 or shots[_shot - 1][3] != s[3]
	_black.color.a = maxf(clampf(1.0 - _t / 0.4, 0.0, 1.0) if before else 0.0, clampf((_t - secs + 0.35) / 0.35, 0.0, 1.0) if after else 0.0)
	_white.color.a = move_toward(_white.color.a, 0.0, dt * 1.6)
	_update_pops(dt)
	if Settings.has_arg("shots"):
		var ev := float(Settings.arg("shot-every", "1.0"))
		if int(_age / ev) != int((_age - dt) / ev):
			get_viewport().get_texture().get_image().save_jpg("%s/%02d_%s_%03d.jpg" % [Settings.arg("shots"), _shot, s[0], int(_t * 10.0)])
	if _t >= secs:
		_go(_shot + 1)


# ---------------------------------------------------------------- words, voice, sounds
func _make_ui() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	_white = ColorRect.new()
	_white.color = Color(0.85, 1.0, 0.8, 0.0)
	ui.add_child(_white)
	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 1)
	ui.add_child(_black)
	for i in 2:
		var b := ColorRect.new()
		b.color = Color(0, 0, 0)
		ui.add_child(b)
		_bars.append(b)
	_cap = _label(ui, 36, Color(1, 0.88, 0.5))
	_head = _label(ui, 60, Color(1, 0.86, 0.45))
	_head.text = heading
	_title = _label(ui, 96, Color(1, 0.86, 0.45))
	_title.visible = false
	var skip := _label(ui, 18, Color(1, 1, 1, 0.55))
	skip.name = "Skip"
	skip.text = "SPACE or click: skip"
	skip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_bars.append(skip)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _label(ui: Node, size: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0))
	l.add_theme_constant_override("outline_size", 12)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(l)
	return l


func _layout() -> void:
	var sz := get_viewport().get_visible_rect().size
	var bar := sz.y * 0.115
	for r: ColorRect in [_white, _black]:
		r.size = sz
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	(_bars[0] as Control).size = Vector2(sz.x, bar)
	(_bars[1] as Control).size = Vector2(sz.x, bar)
	(_bars[1] as Control).position = Vector2(0, sz.y - bar)
	(_bars[2] as Control).size = Vector2(sz.x - 24.0, bar)
	_cap.size = Vector2(sz.x, bar)
	_cap.position = Vector2(0, sz.y - bar)
	_head.size = sz
	_title.size = Vector2(sz.x, 130)
	_title.position = Vector2(0, sz.y * 0.13)
	_title.pivot_offset = _title.size * 0.5


## The storyteller is the radio's HQ voice (the computer's own; Settings: the radio speaks English).
func _pick_voice() -> void:
	if not Settings.radio_english or DisplayServer.get_name() == "headless" or Settings.has_arg("mute") or Settings.has_arg("no-voice"):
		return
	for v in DisplayServer.tts_get_voices_for_language("en"):
		var low := str(v).to_lower()
		if not Radio.SILLY.any(func(w: String) -> bool: return w in low):
			_voice = str(v)
			return


func _say(text: String) -> void:
	if _voice != "":
		DisplayServer.tts_speak(text, _voice, int(clampf(Settings.master_volume * 100.0, 0.0, 100.0)), 1.0, 1.05, 0, true)


func _sfx(sound: String, db := 0.0, pitch := 1.0) -> void:
	Sfx.play3d(sound, cam.global_position - cam.global_basis.z * 3.0, db, pitch)


## Something that happens once in a shot, `at` seconds into it (as the actors live it).
func _once(key: String, at: float) -> bool:
	if _act < at or _marks.has(key):
		return false
	_marks[key] = true
	return true


## BONK! over a place in the world.
func _pop(text: String, at: Vector3, col := Color(1, 0.9, 0.2), size := 84) -> void:
	var l := _label(_cap.get_parent(), size, col)
	l.text = text
	l.size = Vector2(600, 120)
	l.pivot_offset = l.size * 0.5
	l.rotation = randf_range(-0.2, 0.12)
	_pops.append([l, at, 0.0])
	_update_pops(0.0)


func _update_pops(dt: float) -> void:
	for p: Array in _pops.duplicate():
		p[2] = float(p[2]) + dt
		var a: float = p[2]
		var l: Label = p[0]
		if a > 1.0 or cam.is_position_behind(p[1]):
			l.queue_free()
			_pops.erase(p)
			continue
		l.position = cam.unproject_position(p[1]) - l.size * 0.5 - Vector2(0, a * 40.0)
		l.scale = Vector2.ONE * (1.0 + 0.7 * exp(-a * 9.0) * cos(a * 24.0))
		l.modulate.a = clampf((1.0 - a) * 4.0, 0.0, 1.0)


# ---------------------------------------------------------------- light
## Four times of day over the same land, and space.
const LIGHTS := {
	"day": {"elev": 44.0, "az": 28.0, "sun": Color(1.0, 0.95, 0.84), "energy": 1.75, "clouds": 0.4},
	"night": {"elev": 38.0, "az": 60.0, "sun": Color(0.6, 0.75, 1.0), "energy": 0.6, "clouds": 0.25, "ambient": 1.5, "exposure": 1.3,
		"zenith_color": Color(0.04, 0.06, 0.16), "horizon_color": Color(0.12, 0.19, 0.3), "haze_color": Color(0.1, 0.17, 0.25),
		"ground_color": Color(0.03, 0.05, 0.05), "cloud_dark": Color(0.05, 0.07, 0.12)},
	"dusk": {"elev": 17.0, "az": 52.0, "sun": Color(1.0, 0.76, 0.6), "energy": 1.5, "clouds": 0.3, "ambient": 1.15,
		"zenith_color": Color(0.15, 0.14, 0.32), "horizon_color": Color(0.58, 0.36, 0.42), "haze_color": Color(0.46, 0.32, 0.4),
		"ground_color": Color(0.14, 0.11, 0.13), "cloud_dark": Color(0.2, 0.16, 0.28)},
	"dawn": {"elev": 17.0, "az": 42.0, "sun": Color(1.0, 0.84, 0.62), "energy": 2.4, "clouds": 0.4,
		"horizon_color": Color(0.94, 0.8, 0.66), "haze_color": Color(0.94, 0.82, 0.7)},
}


func _light(which: String) -> void:
	_we.environment = _airs[which]
	_sun.shadow_enabled = true
	if which == "space":
		_sun.light_energy = 1.25
		_sun.light_color = Color(1.0, 0.97, 0.9)
		return
	var l: Dictionary = LIGHTS[which]
	_sun.rotation = Vector3(-deg_to_rad(float(l["elev"])), deg_to_rad(float(l["az"])), 0)
	_sun.light_color = l["sun"]
	_sun.light_energy = float(l["energy"])


func _make_world() -> void:
	_we = WorldEnvironment.new()
	add_child(_we)
	for k: String in lights:
		var l: Dictionary = LIGHTS[k]
		var env: Environment = Look.make_environment("temperate", Settings.quality)
		var sky: ShaderMaterial = env.sky.sky_material.duplicate()          # (the battle's own stays as it is)
		sky.set_shader_parameter("cloud_coverage", l["clouds"])
		for p: String in ["zenith_color", "horizon_color", "haze_color", "ground_color", "cloud_dark"]:
			if l.has(p):
				sky.set_shader_parameter(p, l[p])
		env.sky.sky_material = sky
		env.ambient_light_energy = float(l.get("ambient", 1.0))
		env.tonemap_exposure = float(l.get("exposure", 1.0))
		if l.has("haze_color"):
			env.fog_light_color = l["haze_color"]
		_airs[k] = env
	if "camp" in places:
		_airs["space"] = Ending._make_space()
	_we.environment = _airs[lights[0]]
	_sun = DirectionalLight3D.new()
	add_child(_sun)
	Look.setup_sun(_sun, "temperate", Settings.quality)
	_sun.directional_shadow_max_distance = 160.0
	fx = _make_fx()
	add_child(fx)
	fx.biome = "temperate"
	for k: String in AT:
		var n := Node3D.new()
		n.name = k
		n.position = AT[k]
		n.visible = false
		add_child(n)
		_sets[k] = n
	var ground := Node3D.new()
	ground.name = "ground"
	add_child(ground)
	_sets["ground"] = ground
	# the land under all three places: the battlefield's own ground, with worn paths and trampled mud painted on
	var img := Image.create(512, 512, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for z in (512 if "camp" in places else 0):
		for x in 512:
			var w := Vector2(x, z) * 4.0 - Vector2(1024, 1024)
			var road := clampf(1.6 - absf(w.x - 9.0 - w.y * 0.1) / 3.0, 0.0, 1.0) if w.y < -12.0 and absf(w.x) < 150.0 else 0.0
			var mud := clampf(1.15 - (w - Vector2(320, -12)).length() / 46.0, 0.0, 0.75)
			road = maxf(road, clampf(1.2 - absf(w.x + 320.0) / 7.0, 0.0, 0.8) if absf(w.x + 320.0) < 12.0 else 0.0)
			if road > 0.0 or mud > 0.0:
				img.set_pixel(x, z, Color(mud, road, 0, 0))
	var mat: ShaderMaterial = Look.terrain_material("temperate", ImageTexture.create_from_image(img), 2048.0, -60.0)
	var plane := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2040, 2040)
	pm.subdivide_width = 20
	pm.subdivide_depth = 20
	plane.mesh = pm
	plane.material_override = mat
	ground.add_child(plane)
	for i in 16:          # hills all round
		var h := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 150.0 + 40.0 * (i % 4)
		sm.height = 70.0 + 26.0 * (i % 3)
		h.mesh = sm
		h.material_override = mat
		h.position = Vector3(-900 + i * 120, -6.0, -330 - 90 * (i % 3))
		ground.add_child(h)
	_plant(ground)


func _make_fx() -> Node3D:
	return Effects.new()


## Trees behind each place, and grass round where the camera is.
func _plant(root: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var kinds: int = Farm.tree_variants("temperate")
	var spots: Array = []
	for k in kinds:
		spots.append([])
	for a: String in places:
		var n := 0
		while n < 80:
			var p := Vector3(rng.randf_range(-130, 130), 0, rng.randf_range(-170, -42))
			if p.distance_to(CRATER) < 34.0 or (absf(p.x - 9.0 - p.z * 0.1) < 9.0) or (a == "camp" and p.length() < 75.0):
				n += 1
				continue
			spots[rng.randi() % kinds].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.8, 1.25)), (AT[a] as Vector3) + p))
			n += 1
	for k in kinds:
		_many(root, Farm.tree_mesh("temperate", k), spots[k], true)
	var tufts: Array = []
	for a: String in places:
		for i in 2600:
			var p := Vector3(rng.randf_range(-34, 34), 0, rng.randf_range(-48, 12))
			var near := Vector2(p.x, p.z - 1.0).length()
			var s := rng.randf_range(0.6, 1.1) * clampf((near - 1.5) / 6.0, 0.25, 1.0)          # short where the kids play
			if (a == "farm" and Vector2(p.x, p.z - 2.6).length() < 1.9) or (a == "army" and absf(p.x) < 6.0) or (a == "camp" and near < 38.0 and i % 3):
				continue
			tufts.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), (AT[a] as Vector3) + p))
	_many(root, Farm.grass_mesh("temperate"), tufts, false)


func _many(root: Node3D, mesh: Mesh, at: Array, shadow: bool) -> void:
	if mesh == null or at.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mi)


# ---------------------------------------------------------------- the farm
func _make_farm() -> void:
	var f: Node3D = _sets["farm"]
	var house: Node3D = Farm.building("house", "temperate")
	house.position = Vector3(-17, 0, -27)
	house.rotation.y = 0.5
	f.add_child(house)
	var barn: Node3D = Farm.building("barn", "temperate")
	barn.position = Vector3(20, 0, -34)
	barn.rotation.y = -0.45
	f.add_child(barn)
	f.add_child(P.fence(PackedVector3Array([Vector3(-24, 0, 4), Vector3(-24, 0, -16), Vector3(4, 0, -17.5), Vector3(24, 0, -16), Vector3(26, 0, 4)])))
	var cart := P.cart()
	cart.position = Vector3(-4.3, 0, -1.4)
	cart.rotation.y = 0.35
	f.add_child(cart)
	var bl := P.blanket()
	bl.position = Vector3(0, 0, 2.6)
	f.add_child(bl)
	for i in 3:
		var k := P.kid(i)
		f.add_child(k)
		var stars := Node3D.new()
		for j in 3:
			stars.add_child(P.star())
		stars.visible = false
		f.add_child(stars)
		_kids.append({"n": k, "how": "eat", "v": Vector3.ZERO, "stars": stars, "t": 0.0})
		var c := P.cone(i)
		f.add_child(c)
		_cones.append({"n": c, "how": "hand", "v": Vector3.ZERO, "t": 0.0})
		var sp := P.splat(i)
		sp.visible = false
		f.add_child(sp)
		_splats.append(sp)
	for i in HERD.size():
		var g: Node3D = Animals.build("goat", i)
		f.add_child(g)
		_herd.append({"n": g, "st": {"speed": 0.0, "graze": true, "alarm": 0.0, "turn": 0.0}})
	if "night" in lights:
		_make_comet(f)
	_reset_farm(false)


func _make_comet(f: Node3D) -> void:
	# the comet: a glowing ball with a tail while it falls, then the crystal rock in its crater
	_comet_ball = Node3D.new()
	f.add_child(_comet_ball)
	var gm := _glow_mat(GREEN, 2.2)
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 24
	ball.rings = 12
	for i in 30:
		var b := MeshInstance3D.new()
		b.mesh = ball
		b.material_override = gm
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		b.scale = Vector3.ONE * lerpf(1.9, 0.06, pow(i / 29.0, 0.7))
		_comet_ball.add_child(b)
		_tail.append(b)
	var fall_light := OmniLight3D.new()
	fall_light.light_color = GREEN
	fall_light.light_energy = 14.0
	fall_light.omni_range = 120.0
	_comet_ball.add_child(fall_light)
	_comet = Goats.comet()
	_comet.position = CRATER + Vector3(0, -0.6, 0)
	_comet.scale = Vector3.ONE * 0.38
	for c in _comet.get_children():
		if c is OmniLight3D:
			c.omni_range = 34.0
			c.light_energy = 5.0
	f.add_child(_comet)
	_glow = P.glow_grass(6.5, 21.0, 620)
	_glow.position = CRATER
	f.add_child(_glow)
	for i in 3:
		var q: Node3D = Animals.build("goat", i)
		f.add_child(q)
		var g := Models.build_soldier(["goat_gunner", "goat_bleater", "goat_grunt"][i], 0, "woodland")
		f.add_child(g)
		_evolved.append({"quad": q, "goat": g, "at": 1.5 + 0.55 * [1, 0, 2][i], "done": false, "p": CRATER + Vector3(2.4 + 1.9 * i, 0, 16.0 + 0.6 * (i % 2)),
			"qst": {"speed": 0.0, "graze": true, "alarm": 0.0}, "st": _goat_state(["goat_gunner", "goat_bleater", "goat_grunt"][i])})
	_front = OmniLight3D.new()          # so we see their faces, not just their outlines
	_front.light_color = Color(0.75, 1.0, 0.7)
	_front.light_energy = 3.2
	_front.omni_range = 11.0
	_front.position = CRATER + Vector3(4.0, 3.2, 21.0)
	f.add_child(_front)
	_flash = MeshInstance3D.new()
	_flash.mesh = ball
	_flash.material_override = _glow_mat(Color(0.6, 1.0, 0.5), 1.4, 0.3)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(_flash)


## Something that shines by itself: brighter than white, so it blooms.
func _glow_mat(col: Color, energy: float, alpha := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


func _goat_state(cls: String) -> Dictionary:
	return {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.05, "weapon": GD.CLASSES[cls]["weapons"][0], "sprint": false,
		"air": false, "firing": false, "dead": false}


## Everybody where they start. by_day: kids and grazing goats; at night only the farm and the things of the comet.
func _reset_farm(by_day: bool) -> void:
	for i in 3:
		var k: Dictionary = _kids[i]
		k["how"] = "eat"
		(k["n"] as Node3D).position = KIDS[i]
		(k["n"] as Node3D).rotation = Vector3(0, PI + [0.35, -0.05, -0.4][i], 0)
		(k["n"] as Node3D).visible = by_day
		(k["stars"] as Node3D).visible = false
		_cones[i]["how"] = "hand"
		(_cones[i]["n"] as Node3D).visible = by_day
		(_splats[i] as Node3D).visible = false
	for i in _herd.size():
		(_herd[i]["n"] as Node3D).position = HERD[i]
		(_herd[i]["n"] as Node3D).rotation = Vector3(0, PI + [0.0, 0.5, -0.6, 1.2][i], 0)
		_herd[i]["st"] = {"speed": 0.0, "graze": true, "alarm": 0.0, "turn": 0.0}
	if _comet == null:
		return
	_comet_ball.visible = false
	_comet.visible = false
	_glow.visible = false
	_flash.visible = false
	_front.visible = false
	for e: Dictionary in _evolved:
		(e["quad"] as Node3D).visible = false
		(e["goat"] as Node3D).visible = false


func _farm_life(dt: float) -> void:
	var sdt := dt * _rate
	for i in 3:
		var k: Dictionary = _kids[i]
		var n: Node3D = k["n"]
		k["t"] = float(k["t"]) + sdt
		P.pose(n, str(k["how"]), _act + float(i) * 0.3 if k["how"] != "sit" else _age, i)
		if k["how"] == "fly":
			var v: Vector3 = k["v"]
			v.y -= G * sdt
			k["v"] = v
			n.position += v * sdt
			var body: Node3D = n.get_node("Body")
			var u := clampf(float(k["t"]) / 0.95, 0.0, 1.0)
			body.rotation.x = -TAU * u          # head over heels, and down on the seat of the pants
			body.position.y = lerpf(P.HIP, 0.11, u)
			if n.position.y <= 0.0 and v.y < 0.0:
				n.position.y = 0.0
				k["how"] = "sit"
				(k["stars"] as Node3D).visible = true
				fx.impact(n.global_position, Vector3.UP, "grass", 0.6)
				_sfx("impact_dirt", 0.0, 0.8)
		var st: Node3D = k["stars"]
		if st.visible:
			st.global_position = (n.get_node("Body/Head") as Node3D).global_position + Vector3(0, 0.42, 0)
			for j in 3:
				var a := _age * 3.4 + TAU * j / 3.0
				(st.get_child(j) as Node3D).position = Vector3(cos(a) * 0.26, 0.03 * sin(_age * 7.0 + j), sin(a) * 0.26)
		var c: Dictionary = _cones[i]
		var cn: Node3D = c["n"]
		match str(c["how"]):
			"hand":
				cn.global_position = P.hand(n)
				cn.global_rotation = Vector3(-0.15, 0, 0)
				cn.scale = Vector3.ONE * 1.25
			"fly":
				c["t"] = float(c["t"]) + sdt
				var cv: Vector3 = c["v"]
				cv.y -= G * sdt
				c["v"] = cv
				cn.position += cv * sdt
				cn.rotation.x += sdt * 9.0
				if i == 1 and float(c["t"]) >= 1.05:
					c["how"] = "hat"
					_sfx("impact_dirt", -2.0, 1.6)
				elif cn.position.y <= 0.02 and cv.y < 0.0:
					c["how"] = "down"
					cn.visible = false
					(_splats[i] as Node3D).position = Vector3(cn.position.x, 0, cn.position.z)
					(_splats[i] as Node3D).visible = true
			"hat":          # stuck upside down on the first goat's head
				var h: Node3D = (_herd[0]["n"] as Node3D).get_node("Body/Neck/Head")
				cn.global_position = h.global_position + Vector3(0, 0.27, 0.03)
				cn.global_rotation = Vector3(PI, 0.0, 0.18)
	for g: Dictionary in _herd:
		Animals.animate(g["n"], g["st"], sdt)


func _in_farm() -> void:
	_reset_farm(true)
	if _tune == null:
		if _tune_wav == null:
			WorkerThreadPool.wait_for_task_completion(_jobs[1])
			_jobs.remove_at(1)
		_tune = AudioStreamPlayer.new()
		_tune.stream = _tune_wav
		_tune.bus = &"Music"
		_tune.volume_db = -5.0
		add_child(_tune)
		_tune.play()


func _do_farm(dt: float) -> void:
	_farm_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 4.0)
	_see(Vector3(3.9, 2.0, 9.6).lerp(Vector3(1.5, 1.35, 5.2), u), Vector3(-0.6, 1.15, -4.0).lerp(Vector3(-0.05, 0.95, -1.0), u), lerpf(50.0, 44.0, u))
	if _once("bleat", 1.6):
		_sfx("goat_bleat", -10.0)


func _in_stare() -> void:
	_reset_farm(true)


func _do_stare(dt: float) -> void:
	for i in _herd.size():
		if _act > 0.25 + 0.3 * i:
			_herd[i]["st"]["graze"] = false
			_herd[i]["st"]["alarm"] = 0.12
			(_herd[i]["n"] as Node3D).rotation.y = lerp_angle((_herd[i]["n"] as Node3D).rotation.y, PI + (HERD[i] as Vector3).x * 0.09, minf(1.0, dt * 5.0))
	_farm_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 2.4)
	_see(Vector3(1.4, 0.8, -3.7).lerp(Vector3(0.42, 0.98, -5.3), u), Vector3(0.05, 0.72, -7.4).lerp(Vector3(0.08, 0.9, -7.7), u), lerpf(44.0, 30.0, u))
	if _once("bleat", 1.1):
		_sfx("goat_baah", -4.0, 0.85)


func _in_bonk() -> void:
	_reset_farm(true)
	for g: Dictionary in _herd:
		g["st"]["graze"] = false
	for i in 3:
		(_herd[i]["n"] as Node3D).rotation.y = PI


func _do_bonk(dt: float) -> void:
	var sdt := dt * _rate
	# goat 0 goes for the kid in the middle, then 1 and 2 for the others
	for i in 3:
		var kid: int = [1, 0, 2][i]
		var g: Node3D = _herd[i]["n"]
		var st: Dictionary = _herd[i]["st"]
		var start: float = [0.0, 0.32, 0.55][i]
		var stop := (KIDS[kid] as Vector3) + Vector3(0, 0, -0.78)
		if _act < start:
			continue
		if not _marks.has("hit%d" % i):
			st["speed"] = 5.6
			st["alarm"] = 0.0
			var to := stop - g.position
			g.rotation.y = lerp_angle(g.rotation.y, atan2(-to.x, -to.z), minf(1.0, sdt * 10.0))
			g.position = g.position.move_toward(stop, sdt * 7.4)
			if g.position.distance_to(stop) < 0.05:
				_marks["hit%d" % i] = true
				_bonk(kid, i == 0)
		else:
			st["speed"] = move_toward(float(st["speed"]), 0.0, sdt * 14.0)
			g.position.z += float(st["speed"]) * sdt * 0.4
			st["alarm"] = 1.0
	# slow motion round the first hit
	var hit := _marks.has("hit0")
	if hit and not _marks.has("slow"):
		_marks["slow"] = _t
	_rate = 0.3 if hit and _t - float(_marks["slow"]) < 0.55 else 1.0
	_farm_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 4.0)
	_see(Vector3(4.9, 1.3, 5.3).lerp(Vector3(4.2, 1.2, 6.6), u), Vector3(0.1, 0.95, -2.0).lerp(Vector3(-0.1, 0.85, 1.0), smoothstep(0.6, 1.8, _t)), 41.0)


func _bonk(i: int, first: bool) -> void:
	var k: Dictionary = _kids[i]
	var n: Node3D = k["n"]
	k["how"] = "fly"
	k["t"] = 0.0
	k["v"] = Vector3([-0.35, 0.0, 0.35][i], 4.6, [2.7, 3.1, 2.6][i])
	n.rotation.y = PI
	var c: Dictionary = _cones[i]
	var cn: Node3D = c["n"]
	c["how"] = "fly"
	c["t"] = 0.0
	if i == 1:          # this one comes down on the goat's head
		var to := (KIDS[1] as Vector3) + Vector3(0.0, 1.12, -0.95)
		c["v"] = (to - cn.position) / 1.05 + Vector3(0, 0.5 * G * 1.05, 0)
	else:
		c["v"] = Vector3([-0.7, 0, 0.9][i], 5.0, [2.3, 0, 1.7][i])
	_pop("BONK!", n.global_position + Vector3(0, 1.75, 0), [Color(1, 0.9, 0.2), Color(1, 0.55, 0.2), Color(1, 0.75, 0.3)][i], 104 if first else 78)
	_sfx("headbutt", 4.0 if first else 1.0, [1.1, 0.9, 1.2][i])
	_sfx("goat_baah" if first else "goat_bleat", -2.0)
	fx.impact(n.global_position + Vector3(0, 0.2, -0.3), Vector3.UP, "grass", 0.7)
	if first and _tune and _tune.playing:          # the tune winds down like a record player whose plug was pulled
		var tw := create_tween()
		tw.tween_property(_tune, "pitch_scale", 0.25, 0.55)
		tw.tween_callback(_tune.stop)


func _in_lick() -> void:
	# (where the last shot left them, or put there when this one is played by itself)
	if (_kids[0]["n"] as Node3D).position.z < 1.0:
		_reset_farm(true)
	for i in 3:
		_kids[i]["how"] = "sit"
		(_kids[i]["n"] as Node3D).position = Vector3([-1.35, 0.0, 1.35][i], 0.03, [2.75, 3.0, 2.7][i])
		(_kids[i]["n"] as Node3D).rotation.y = PI + [0.25, 0.0, -0.25][i]
		(_kids[i]["stars"] as Node3D).visible = true
		_cones[i]["how"] = "hat" if i == 1 else "down"
		(_cones[i]["n"] as Node3D).visible = i == 1
	(_splats[0] as Node3D).position = Vector3(-2.35, 0, 3.0)
	(_splats[2] as Node3D).position = Vector3(2.4, 0, 2.9)
	(_splats[0] as Node3D).visible = true
	(_splats[2] as Node3D).visible = true
	var at := [Vector3(0.5, 0, 1.25), Vector3(-2.6, 0, 2.1), Vector3(2.65, 0, 2.0), Vector3(5.0, 0, -6.0)]
	for i in 4:
		(_herd[i]["n"] as Node3D).position = at[i]
		(_herd[i]["n"] as Node3D).rotation.y = PI + [0.15, -0.2, 0.2, 0.7][i]
		_herd[i]["st"] = {"speed": 0.0, "graze": i > 0, "alarm": 0.5 if i == 0 else 0.0}


func _do_lick(dt: float) -> void:
	_farm_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 3.0)
	_see(Vector3(0.7, 1.05, 7.6).lerp(Vector3(0.35, 0.95, 6.5), u), Vector3(0.05, 0.62, 1.9), 42.0)
	if _once("munch", 0.9):
		_sfx("goat_bleat", -3.0, 1.1)


func _in_comet() -> void:
	_reset_farm(false)
	for i in _herd.size():
		(_herd[i]["n"] as Node3D).position = [Vector3(1.0, 0, -4.5), Vector3(-1.8, 0, -6.5), Vector3(3.6, 0, -8.0), Vector3(5.6, 0, -11.0)][i]
		(_herd[i]["n"] as Node3D).rotation.y = [0.3, -0.5, 0.2, 1.2][i]
	Sfx.music_play("battle")
	Sfx.music_intensity(0.05)


func _do_comet(dt: float) -> void:
	var fall := 1.9
	var t0 := 0.5
	var hit := t0 + fall
	var u := clampf((_t - t0) / fall, 0.0, 1.0)
	var from := CRATER + Vector3(-95, 88, -70)
	_comet_ball.visible = _t > t0 and _t < hit
	if _comet_ball.visible:
		_comet_ball.position = from.lerp(CRATER, u)
		var back := (from - CRATER).normalized()
		for i in _tail.size():
			(_tail[i] as Node3D).position = back * float(i) * 1.25 + Vector3(sin(_t * 31.0 + i), cos(_t * 27.0 + i * 2.0), 0) * 0.02 * float(i)
		if not _marks.has("whoosh"):
			_marks["whoosh"] = true
			_sfx("jet_flyby", -4.0, 0.8)
	for i in _herd.size():
		_herd[i]["st"]["graze"] = _t < 0.7 + 0.1 * i
		_herd[i]["st"]["alarm"] = 1.0 if _t > 0.7 + 0.1 * i else 0.0
	if _t >= hit and not _marks.has("boom"):
		_marks["boom"] = true
		_comet.visible = true
		_glow.visible = true
		_white.color.a = 0.95
		fx.explosion(CRATER, Vector3.UP, 5.5, "he", "dirt")
		_sfx("explosion_big", 4.0, 0.8)
	_farm_life(dt)
	var shake := Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.16 * clampf(1.0 - (_t - hit) / 0.7, 0.0, 1.0) if _t > hit else Vector3.ZERO
	_see(Vector3(1.6, 1.4, 5.0) + shake, Vector3(-9.0, 19.0, -60.0).lerp(Vector3(-0.5, 5.5, -58.0), smoothstep(0.0, 1.0, u)) + shake * 6.0, 52.0)


func _in_evolve() -> void:
	_reset_farm(false)
	_comet.visible = true
	_glow.visible = true
	_front.visible = true
	for g: Dictionary in _herd:
		(g["n"] as Node3D).position = CRATER + Vector3(-40, 0, 30)
	for i in 3:
		var e: Dictionary = _evolved[i]
		e["done"] = false
		for w: String in ["quad", "goat"]:
			(e[w] as Node3D).position = e["p"]
			(e[w] as Node3D).rotation.y = PI + [0.7, -0.3, -0.8][i] if w == "quad" else PI + [0.2, 0.0, -0.2][i]
			(e[w] as Node3D).scale = Vector3.ONE
		(e["quad"] as Node3D).visible = true
	Sfx.music_play("battle")
	Sfx.music_intensity(0.3)


func _do_evolve(dt: float) -> void:
	_flash.visible = false
	for i in 3:
		var e: Dictionary = _evolved[i]
		var q: Node3D = e["quad"]
		var g: Node3D = e["goat"]
		var since: float = _t - float(e["at"])
		if since < 0.0:
			Animals.animate(q, e["qst"], dt)
			if since > -0.45:          # it swells and trembles first
				q.scale = Vector3.ONE * (1.0 + 0.3 * (since + 0.45) / 0.45 + 0.04 * sin(_t * 60.0))
				e["qst"]["graze"] = false
				e["qst"]["alarm"] = 1.0
			continue
		if not e["done"]:
			e["done"] = true
			q.visible = false
			g.visible = true
			_white.color.a = 0.35
			_sfx("goat_baah", 1.0, [0.8, 0.7, 0.95][i])
			_sfx("monster_whoosh", 0.0, 1.3)
		if since < 0.35:
			_flash.visible = true
			_flash.position = (e["p"] as Vector3) + Vector3(0, 0.9, 0)
			_flash.scale = Vector3.ONE * (0.4 + since * 3.2)
			(_flash.material_override as StandardMaterial3D).albedo_color.a = 0.3 * (1.0 - since / 0.35)
		# up on two legs, with a bounce
		var k := 1.0 - exp(-since * 9.0) * cos(since * 15.0)
		g.scale = Vector3(lerpf(1.35, 1.0, clampf(k, 0.0, 1.2)), lerpf(0.35, 1.0, k), lerpf(1.35, 1.0, clampf(k, 0.0, 1.2)))
		var st: Dictionary = e["st"]
		st["aim_pitch"] = 0.05 + 0.5 * clampf(since - 1.0, 0.0, 0.8) + 0.05 * sin(_t * 5.0 + i)
		Models.animate_soldier(g, st, dt)
	if _once("horn", 3.3):
		_sfx("goat_horn", -3.0)
	var u := smoothstep(0.0, 1.0, _t / 4.6)
	_see(CRATER + Vector3(5.6, 1.15, 22.6).lerp(Vector3(4.6, 0.95, 21.2), u), CRATER + Vector3(4.1, 0.9, 14.0).lerp(Vector3(4.0, 1.35, 14.0), u), 46.0)


# ---------------------------------------------------------------- the whole world
func _make_globe() -> void:
	if not _places.is_empty():
		return
	if _world_img == null:
		WorkerThreadPool.wait_for_task_completion(_jobs[0])
		_jobs.remove_at(0)
	var root: Node3D = _sets["globe"]
	root.add_child(World.earth(R, _world_img))
	# the Horde's land: red stains that grow round every place it takes
	var stain := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = R * 1.004
	sm.height = R * 2.008
	sm.radial_segments = 96
	sm.rings = 48
	stain.mesh = sm
	var sh := Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded, blend_mix, depth_draw_never, cull_back;\nuniform vec4 spots[16];\nvarying vec3 n;\n" \
		+ "void vertex() { n = NORMAL; }\nvoid fragment() {\n\tfloat a = 0.0;\n\tvec3 d = normalize(n);\n\tfor (int i = 0; i < 16; i++) {\n" \
		+ "\t\tfloat r = spots[i].w;\n\t\tif (r > 0.001) {\n\t\t\tfloat w = 0.025 * sin(d.x * 41.0 + d.y * 33.0) + 0.02 * sin(d.z * 57.0 - d.y * 29.0);\n" \
		+ "\t\t\ta = max(a, 1.0 - smoothstep(r * 0.86, r, acos(clamp(dot(d, spots[i].xyz), -1.0, 1.0)) + w));\n\t\t}\n\t}\n" \
		+ "\tALBEDO = vec3(0.36, 0.008, 0.006);\n\tALPHA = a * 0.9;\n}\n"
	_stain = ShaderMaterial.new()
	_stain.shader = sh
	stain.material_override = _stain
	stain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(stain)
	# from the farm outwards, round the world the way the camera turns (west to east)
	var order: Array = []
	for lv: Dictionary in GD.GOAT_LEVELS:
		var geo: Array = Ending.GEO.get(str(lv["id"]), [0.0, 0.0])
		order.append({"lat": float(geo[0]), "lon": float(geo[1]), "name": str(lv.get("place", "")).to_upper().trim_suffix(" BAY"), "id": str(lv["id"])})
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["lon"]) < float(b["lon"]))
	for i in order.size():
		var o: Dictionary = order[i]
		var n: Vector3 = World.to_dir(o["lat"], o["lon"])
		var basis: Basis = Ending._surface_basis(n)
		var goat := Node3D.new()
		goat.transform = Transform3D(basis, n * R)
		root.add_child(goat)
		var m := Models.build_soldier("goat_king" if o["id"] == "crater" else "goat_grunt", 0, "desert")
		m.rotation.y = PI * 0.15
		goat.add_child(m)
		var flag := Goats.goat_flag()
		flag.position = Vector3(0.95, 0, 0.3)
		flag.scale = Vector3.ONE * 0.14
		goat.add_child(flag)
		goat.visible = false
		_places.append({"n": n, "goat": goat, "m": m, "name": o["name"], "at": 0.7 + 5.2 * float(i) / order.size(), "up": false,
			"big": o["id"] in ["newyork", "london", "cairo", "tokyo", "vegas", "moscow"], "st": _goat_state("goat_grunt")})
	# the farm is where it starts, whatever its longitude
	for p: Dictionary in _places:
		if p["name"] == "COMET FARM":
			p["at"] = 0.3


func _in_globe() -> void:
	_make_globe()
	for p: Dictionary in _places:
		p["up"] = false
		(p["goat"] as Node3D).visible = false
	Sfx.music_play("battle")
	Sfx.music_intensity(0.6)


func _do_globe(dt: float) -> void:
	var spots := PackedVector4Array()
	spots.resize(16)
	for i in _places.size():
		var p: Dictionary = _places[i]
		var since: float = _t - float(p["at"])
		if since < 0.0:
			continue
		var g: Node3D = p["goat"]
		var n: Vector3 = p["n"]
		if not p["up"]:
			p["up"] = true
			g.visible = true
			_sfx("goat_bleat", -5.0, randf_range(0.8, 1.2))
			_sfx("headbutt", -8.0, 0.7)
			if p["big"]:
				_pop(p["name"], n * (R + 3.4), Color(1, 0.45, 0.3), 46)
		g.scale = Vector3.ONE * maxf(0.05, 1.7 * (1.0 - exp(-since * 8.0) * cos(since * 14.0)))
		Models.animate_soldier(p["m"], p["st"], dt)
		if i < 16:
			spots[i] = Vector4(n.x, n.y, n.z, 0.5 * (1.0 - exp(-since * 0.9)) + 0.012 * since)
	_stain.set_shader_parameter("spots", spots)
	var u := _t / 7.4
	var lon := lerpf(-118.0, 118.0, smoothstep(-0.05, 1.08, u))
	var dir: Vector3 = World.to_dir(33.0, lon)
	var dist := lerpf(30.0, 35.0, smoothstep(0.0, 1.0, u))
	cam.fov = 48.0
	cam.position = dir * dist
	cam.look_at(Vector3(0, 0.9, 0), Vector3.UP)
	_sun.global_basis = Basis.looking_at(-(dir + cam.global_basis.x * -0.6 + Vector3.UP * 0.5).normalized(), Vector3.UP)


# ---------------------------------------------------------------- what they built
func _make_camp() -> void:
	var c: Node3D = _sets["camp"]
	_pen = Goats.pen(8)
	_pen.position = Vector3(-17, 0, -7)
	_pen.rotation.y = PI
	c.add_child(_pen)
	for i in 2:
		var g := Models.build_soldier(["goat_grunt", "goat_gunner"][i], 0, "woodland")
		g.position = Vector3(-18.6 + 4.2 * i, 0, 0.9)
		g.rotation.y = [0.4, PI - 0.5][i]
		c.add_child(g)
		_guards.append([g, _goat_state(["goat_grunt", "goat_gunner"][i])])
	for i in 3:
		var b := Goats.barn()
		b.position = Vector3([15.0, 31.0, 48.0][i], 0, [-24.0, -30.0, -38.0][i])
		b.rotation.y = PI + [0.12, -0.05, -0.2][i]
		c.add_child(b)
		_barns.append(b)
	for i in 12:
		var cls: String = GD.GOAT_CLASSES[i % 4]
		var g := Models.build_soldier(cls, 0, "woodland")
		g.rotation.y = PI
		c.add_child(g)
		_march.append([g, _goat_state(cls), Vector3([15.0, 31.0][i / 6] - 1.0 + 2.0 * (i % 2), 0, -10.5 - 2.1 * ((i % 6) / 2) - 9.0 * (i / 6))])
	_statue = Goats.statue(1.6)
	_statue.position = Vector3(-6, 0, -46)
	_statue.rotation.y = PI          # it faces us
	c.add_child(_statue)
	for i in 14:
		var cls: String = GD.GOAT_CLASSES[[0, 0, 1, 0, 3, 0, 2][i % 7]]
		var g := Models.build_soldier(cls, 0, "woodland")
		var a := lerpf(-0.62, 0.62, (float(i % 7) + 0.5 * (i / 7)) / 6.5)
		var r := 18.5 + 3.6 * (i / 7)
		g.position = _statue.position + Vector3(sin(a) * r, 0, cos(a) * r)
		g.rotation.y = atan2(-(_statue.position.x - g.position.x), -(_statue.position.z - g.position.z))
		c.add_child(g)
		_pray.append([g, _goat_state(cls)])
	_statue_light = OmniLight3D.new()
	_statue_light.light_color = GREEN
	_statue_light.omni_range = 46.0
	_statue_light.position = _statue.position + Vector3(0, 17, 9)
	c.add_child(_statue_light)
	# the power: green sparks that stream from the comet stone between its horns down into the goats
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var s := SphereMesh.new()
	s.radius = 0.2
	s.height = 0.4
	s.radial_segments = 6
	s.rings = 3
	mm.mesh = s
	mm.instance_count = 14 * 14
	_orbs = MultiMeshInstance3D.new()
	_orbs.multimesh = mm
	_orbs.material_override = _glow_mat(GREEN, 2.4)
	_orbs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_orbs.custom_aabb = AABB(Vector3(-60, -5, -90), Vector3(120, 60, 120))
	c.add_child(_orbs)


func _camp_people() -> void:
	for p: Node3D in _pen.get_node("People").get_children():
		var k := float(p.get_index())
		(p.get_node("ArmL") as Node3D).rotation.z = 0.5 + 0.4 * sin(_age * 6.0 + k)
		(p.get_node("ArmR") as Node3D).rotation.z = -0.5 - 0.4 * sin(_age * 6.0 + k + 1.0)


## A ring of small puffs of earth round the foot of something that comes out of the ground.
func _dust(at: Vector3, hx: float, hz: float, n: int) -> void:
	for i in n:
		var a := TAU * (i + randf()) / n
		fx.impact(at + Vector3(clampf(cos(a) * 1.5, -1, 1) * hx, 0.1, clampf(sin(a) * 1.5, -1, 1) * hz), Vector3.UP, "dirt", 1.0)


func _in_pens() -> void:
	_orbs.visible = false
	_statue_light.light_energy = 0.0
	_statue.visible = false
	for b: Node3D in _barns:
		b.visible = false
	for e: Array in _march + _pray:
		(e[0] as Node3D).visible = false
	Sfx.music_play("battle")
	Sfx.music_intensity(0.35)


func _do_pens(dt: float) -> void:
	_camp_people()
	for e: Array in _guards:
		e[1]["aim_pitch"] = 0.05 + 0.05 * sin(_age * 2.0)
		Models.animate_soldier(e[0], e[1], dt)
	# the guard bonks somebody through the fence (cartoon: a wobble, nobody gets hurt)
	for k in 2:
		if _once("bonk%d" % k, 1.2 + 1.2 * k):
			var p: Node3D = _pen.get_node("People").get_child([1, 4][k])
			_pop("BONK!", p.global_position + Vector3(0, 2.4, 0), Color(1, 0.9, 0.2), 64)
			_sfx("headbutt", 0.0, 1.0 + 0.2 * k)
			_sfx("goat_bleat", -4.0, 0.85)
			var tw := create_tween()
			tw.tween_property(p, "scale", Vector3(1.2, 0.65, 1.2), 0.08)
			tw.tween_property(p, "scale", Vector3.ONE, 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var o: Vector3 = AT["camp"]
	var u := smoothstep(0.0, 1.0, _t / 3.6)
	_see(o + Vector3(-11.0, 3.2, 5.6).lerp(Vector3(-13.6, 2.9, 5.2), u), o + Vector3(-17.0, 1.35, -4.4), 50.0)


func _in_barns() -> void:
	_statue.visible = false
	for b: Node3D in _barns:
		b.visible = true
	for e: Array in _march:
		(e[0] as Node3D).visible = true
		(e[0] as Node3D).position = e[2]
	for e: Array in _pray:
		(e[0] as Node3D).visible = false
	Sfx.music_intensity(0.5)


func _do_barns(dt: float) -> void:
	# up they go, one after the other
	for i in 3:
		var b: Node3D = _barns[i]
		var since := _t - (0.15 + 0.5 * i)
		b.position.y = -13.0 if since < 0.0 else -13.0 * exp(-since * 7.0) * cos(since * 9.0)
		b.visible = since > 0.0
		if _once("barn%d" % i, 0.15 + 0.5 * i):
			_sfx("monster_slam", -3.0, 1.0 + 0.12 * i)
			_dust(b.global_position * Vector3(1, 0, 1), 6.4, 8.6, 8)
	for i in _march.size():
		var e: Array = _march[i]
		var st: Dictionary = e[1]
		var go := _t > (0.7 if i < 6 else 1.2)
		st["speed"] = 3.4 if go else 0.0
		st["move"] = Vector2(0, 1)
		(e[0] as Node3D).visible = go
		if go:
			(e[0] as Node3D).position.z += 3.4 * dt
		Models.animate_soldier(e[0], st, dt)
	if _once("baah", 1.4):
		_sfx("goat_baah", 0.0)
	if _once("horn", 2.2):
		_sfx("goat_horn", -4.0)
	var o: Vector3 = AT["camp"]
	var u := smoothstep(0.0, 1.0, _t / 3.6)
	_see(o + Vector3(10.0, 1.7, 5.5).lerp(Vector3(12.0, 2.6, 6.5), u), o + Vector3(21.0, 4.0, -26.0), 54.0)


func _in_statue() -> void:
	_statue.visible = true
	_orbs.visible = true
	for b: Node3D in _barns:
		b.visible = false          # (it would lean into the picture)
		b.position.y = 0.0
	for e: Array in _march:
		(e[0] as Node3D).visible = false
	for e: Array in _pray:
		(e[0] as Node3D).visible = true
		(e[0] as Node3D).scale = Vector3.ONE
	Sfx.music_intensity(0.8)


func _do_statue(dt: float) -> void:
	var rise := 2.4
	var u := clampf(_t / rise, 0.0, 1.0)
	_statue.position.y = -25.0 * (1.0 - u * u * (3.0 - 2.0 * u))
	var o: Vector3 = AT["camp"]
	if u < 1.0:
		if int(_t / 0.45) != int((_t - dt) / 0.45):
			_dust(o + _statue.position * Vector3(1, 0, 1), 7.6, 7.6, 10)
		if _once("rumble", 0.0):
			_sfx("monster_emerge", -2.0, 0.8)
	var on := clampf((_t - 2.7) / 0.5, 0.0, 1.0)
	if _once("light", 2.7):
		_white.color.a = 0.55
		_sfx("monster_whoosh", 2.0, 0.7)
	if _once("chant", 3.4):
		_sfx("goat_baah", 2.0, 0.8)
	if _once("chant2", 5.0):
		_sfx("goat_baah", 2.0, 0.65)
		_sfx("goat_horn", -6.0)
	_statue_light.light_energy = on * (9.0 + 3.0 * sin(_t * 5.0))
	# they bow to it; then the power comes, and they grow
	var stone := _statue.position + Vector3(0, 21.2, 6.2)
	var strong := clampf((_t - 4.0) / 2.4, 0.0, 1.0)
	var mm := _orbs.multimesh
	for i in _pray.size():
		var g: Node3D = _pray[i][0]
		var st: Dictionary = _pray[i][1]
		var bow := 0.5 + 0.5 * sin(_t * 2.6 + 0.35 * (i % 7))
		st["aim_pitch"] = lerpf(-1.1 * bow, 0.75 + 0.2 * sin(_t * 6.0 + i), smoothstep(0.1, 0.6, strong))
		g.rotation.x = lerpf(-0.3 * bow, 0.0, strong)
		g.scale = Vector3.ONE * (1.0 + 0.4 * strong + 0.05 * strong * sin(_t * 9.0 + i))
		Models.animate_soldier(g, st, dt)
		var chest := g.position + Vector3(0, 1.3 * g.scale.y, 0)
		for k in 14:
			var f := fposmod(_t * 0.62 + float(k) / 14.0 + float(i) * 0.37, 1.0)
			var p := stone.lerp(chest, f) + Vector3(0, sin(f * PI) * 3.4, 0) + Vector3(sin(f * 19.0 + i * 2.0), cos(f * 23.0 + i), sin(f * 17.0)) * 0.22
			var size := on * (0.65 + 0.5 * (1.0 - f)) if _t - 2.7 > f * 1.4 else 0.0
			mm.set_instance_transform(i * 14 + k, Transform3D(Basis.from_scale(Vector3.ONE * maxf(0.001, size)), p))
	var v := smoothstep(0.0, 1.0, _t / 3.0)
	var w := smoothstep(3.2, 6.6, _t)
	_see(o + Vector3(-3.0, 1.5, -15.0).lerp(Vector3(-2.2, 2.6, -14.0), v).lerp(Vector3(1.0, 4.2, -14.0), w),
		o + Vector3(-6.0, 3.0, -40.0).lerp(Vector3(-6.0, 10.5, -42.0), v).lerp(Vector3(-5.6, 10.2, -40.0), w), lerpf(62.0, 66.0, w))


# ---------------------------------------------------------------- us
func _make_army() -> void:
	var a: Node3D = _sets["army"]
	var classes := ["assault", "heavy", "scout", "engineer"]
	for k in 15:
		var s := Models.build_soldier(classes[k % 4], 1, "woodland")
		s.position = Vector3((k % 5) * 2.3 - 4.6 + 0.5 * (k / 5 % 2), 0, -1.6 - (k / 5) * 2.3)
		s.rotation.y = PI + randf_range(-0.12, 0.12)
		a.add_child(s)
		_ours.append([s, _goat_state(classes[k % 4]), randf() * TAU])
	for e: Array in [["mbt", Vector3(-9.6, 0, -5.0), PI + 0.22], ["mbt", Vector3(9.8, 0, -5.4), PI - 0.22], ["ifv", Vector3(-16.5, 0, -11.0), PI + 0.3], ["light_tank", Vector3(17.0, 0, -11.5), PI - 0.3]]:
		var v := Models.build_vehicle(e[0], 1, "woodland")
		v.position = e[1]
		v.rotation.y = e[2]
		a.add_child(v)
		_tanks.append(v)
	_heli = Models.build_vehicle("attack_heli", 1, "woodland")
	a.add_child(_heli)
	for x: float in [-6.4, 6.4]:
		var f := Goats.goat_flag()          # our banner on its pole
		(f.get_node("Banner") as Node3D).visible = false
		(f.get_node("Ours") as Node3D).visible = true
		(f.get_node("Ours") as Node3D).position.y = 9.6
		f.position = Vector3(x, 0, -9.0)
		f.scale = Vector3.ONE * 0.74
		a.add_child(f)


func _in_army() -> void:
	# the kids are here too, with new ice creams
	for i in 3:
		var n: Node3D = _kids[i]["n"]
		n.reparent(_sets["army"], false)
		n.position = Vector3(-1.05 + 1.05 * i, 0, 2.6 - 0.25 * (i % 2))
		n.rotation = Vector3(0, PI + [0.12, 0.0, -0.12][i], 0)
		n.visible = true
		(_cones[i]["n"] as Node3D).reparent(_sets["army"], false)
		(_cones[i]["n"] as Node3D).visible = true
	Sfx.music_play("battle")
	Sfx.music_intensity(1.0)


func _do_army(dt: float) -> void:
	var o: Vector3 = AT["army"]
	var cheer := _t > 3.0
	for i in 3:
		var n: Node3D = _kids[i]["n"]
		P.pose(n, "cheer" if cheer else "eat", _t, i)
		var c: Node3D = _cones[i]["n"]
		c.global_position = P.hand(n) + (Vector3(0, 0.05, 0) if cheer else Vector3.ZERO)
		c.global_rotation = Vector3(-0.1, 0, 0)
		c.scale = Vector3.ONE * 1.25
	for e: Array in _ours:
		var st: Dictionary = e[1]
		st["aim_pitch"] = (0.75 + 0.25 * sin(_t * 4.0 + float(e[2]))) if cheer else 0.03 * sin(_t + float(e[2]))
		Models.animate_soldier(e[0], st, dt)
	for v: Node3D in _tanks:
		Models.animate_vehicle(v, {"speed": 0.0}, dt)
	_heli.position = Vector3(17.0 - _t * 7.5, 9.5 + 0.4 * sin(_t * 1.3), -15.0 + _t * 1.2)
	_heli.rotation = Vector3(-0.12, PI * 0.5 + 0.15, 0.05 * sin(_t))
	Models.animate_vehicle(_heli, {"rotor": 1.0, "speed": 0.0}, dt)
	var u := smoothstep(1.5, 4.4, _t)
	_see(o + Vector3(0.5, 1.05, 6.1).lerp(Vector3(0.0, 2.5, 12.2), u) + Vector3(0, 0, -0.12) * _t, o + Vector3(0, 0.98, 2.0).lerp(Vector3(0, 3.7, -4.0), u), lerpf(42.0, 52.0, u))
	if _once("cheer", 3.1):
		_title.text = "TAKE BACK THE WORLD!"
		_sfx("cannon", -4.0)
		Sfx.music_sting("capture")
	var since := _t - 3.1
	_title.visible = since > 0.0
	_title.scale = Vector2.ONE * (1.0 + 0.6 * exp(-maxf(since, 0.0) * 9.0))


func _see(from: Vector3, to: Vector3, fov: float) -> void:
	cam.position = from
	cam.look_at(to, Vector3.UP)
	cam.fov = fov
