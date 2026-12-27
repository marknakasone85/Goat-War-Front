extends Control
## GETTING THE GAME READY: the first thing the game opens. After an install the computer has to translate all of the
## game's shaders for its own graphics chip. It used to do that when the first battle appeared: on a Mac the window was
## frozen for most of a minute, it looked like a crash, and a host stuck in it couldn't answer a friend who joined.
## Now it happens here, once, one kind of surface at a time, with a bar. When it has been done before, this scene goes
## straight on to the menu.
##
## res://data/graphics.json lists every kind of surface the game draws (tools/make_graphics_list.sh makes it by playing
## every level). Each one is drawn here as one tiny triangle behind the screen, with the battle's own picture settings.
## The log says how long it took (READY lines). Tests: --get-ready does it even if it was done, --no-get-ready never.

const GD := preload("res://scripts/data/game_data.gd")
const LIST := "res://data/graphics.json"
const STAMP := "user://graphics_ready.cfg"
const MENU := "res://scenes/menu.tscn"
const LOOK_PATH := "res://scripts/battle/look.gd"
const SAY := ["Painting the tanks...", "Fuelling the jets...", "Combing the goats...", "Growing the forests...", "Filling the rivers...",
	"Building the cities...", "Hiding the hostages...", "Stacking the explosions...", "Polishing the statues..."]

static var kept: Array = []          # the materials and shapes: kept, so the first battle finds them ready
static var then := ""               # the menu page to open afterwards (another graphics setting was picked on the Settings page)

var _bar: ProgressBar
var _what: Label
var _stage: Node3D


func _ready() -> void:
	if not needed():
		_go_on.call_deferred()
		return
	_build()
	_run()


func _go_on() -> void:
	Net.go_to(MENU)


# ---------------------------------------------------------------- has it been done?
## What the computer's own store of translated shaders belongs to: this version of the game, where it is, the system,
## the graphics chip, and the graphics setting.
static func key() -> String:
	var exe := OS.get_executable_path()
	return "%s|%s|%s %s|%s|%d|q%d|%s" % [GD.GAME_VERSION, Engine.get_version_info()["string"], OS.get_name(), OS.get_version(),
		RenderingServer.get_video_adapter_name(), FileAccess.get_modified_time(exe), Settings.quality, exe.md5_text()]


static func needed() -> bool:
	if DisplayServer.get_name() == "headless" or not FileAccess.file_exists(LIST) or Settings.has_arg("no-get-ready"):
		return false
	if Settings.has_arg("get-ready"):
		return kept.is_empty()
	if not Settings.args.is_empty() or OS.has_feature("editor"):          # test copies go straight on
		return false
	var c := ConfigFile.new()
	return c.load(STAMP) != OK or not c.has_section_key("done", key().md5_text())


static func _mark() -> void:
	var c := ConfigFile.new()
	c.load(STAMP)
	if c.has_section("done") and c.get_section_keys("done").size() > 20:
		c.clear()
	c.set_value("done", key().md5_text(), true)
	c.save(STAMP)


# ---------------------------------------------------------------- the screen
func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.065, 0.05)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.custom_minimum_size = Vector2(760, 0)
	box.add_theme_constant_override("separation", 18)
	add_child(box)
	_line(box, "GOAT WAR FRONT", 64, Color(1, 0.86, 0.45))
	_line(box, "GETTING THE GAME READY", 32, Color(0.55, 1.0, 0.35))
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(760, 38)
	_bar.add_theme_font_size_override("font_size", 22)
	for s: Array in [["background", Color(0.13, 0.16, 0.12)], ["fill", Color(0.32, 0.62, 0.2)]]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = s[1]
		sb.set_corner_radius_all(8)
		_bar.add_theme_stylebox_override(s[0], sb)
	box.add_child(_bar)
	_what = _line(box, SAY[0], 22, Color(0.9, 0.92, 0.9))
	_line(box, "This happens once after you install a new version. It can take a minute or two. The bar moves in little jumps: that's fine.",
		18, Color(0.7, 0.74, 0.7))


func _line(box: Control, t: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	box.add_child(l)
	return l


# ---------------------------------------------------------------- the work
func _run() -> void:
	var t0 := Time.get_ticks_msec()
	for i in 3:
		await get_tree().process_frame          # the screen first
	var list = JSON.parse_string(FileAccess.get_file_as_string(LIST))
	if typeof(list) != TYPE_ARRAY or (list as Array).is_empty():
		_go_on()
		return
	# One step for each material (with every shape it's used on), one after the other. Starting the next ones early looks
	# faster but isn't (the Mac translates two at a time, whatever we ask for): it leaves a backlog, and the first battle
	# then waited 12 s behind it.
	var steps := {}
	for e: Dictionary in list:
		var k := JSON.stringify([e.get("mat", e.get("props", {})), e.get("process", {})])
		if not steps.has(k):
			steps[k] = []
		steps[k].append(e)
	_bar.max_value = steps.size() + 1
	Settings.apply_render_scale(get_viewport())
	_make_stage()
	await _drawn()
	var slow := 0
	var n := 0
	for k: String in steps:
		var t := Time.get_ticks_msec()
		var now: Array = []
		for e: Dictionary in steps[k]:
			var nd := _sample(e)
			if nd:
				now.append(nd)
		await _drawn()
		for nd: Node in now:
			nd.queue_free()
		n += 1
		_bar.value = n
		_what.text = SAY[mini(n * SAY.size() / (steps.size() + 1), SAY.size() - 1)]
		var ms := Time.get_ticks_msec() - t
		slow = maxi(slow, ms)
		if n == 12 and Settings.has_arg("ready-shot"):          # test: a picture of this screen
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(Settings.arg("ready-shot"))
		if Settings.has_arg("get-ready"):
			print("READY %d of %d: %d ms, %d shapes, %s" % [n, steps.size(), ms, now.size(), k.left(90)])
	_bar.value = _bar.max_value
	_stage.queue_free()
	print("READY graphics made ready: %d kinds in %.1f s, the slowest %.1f s %s" % [n, (Time.get_ticks_msec() - t0) / 1000.0, slow / 1000.0,
		OS.get_environment("GODOT_MTL_SHADER_LOAD_STRATEGY")])
	_mark()
	_go_on()


## Until the new things have really been drawn. A Mac doesn't draw a window that is covered or put away, and then nothing
## is made ready: wait for it to come back.
func _drawn() -> void:
	while not DisplayServer.window_can_draw():
		await get_tree().process_frame
	for i in 2:
		await get_tree().process_frame


## A sun, a camera and the battle's own air and sky, behind this screen.
func _make_stage() -> void:
	_stage = Node3D.new()
	add_child(_stage)
	var look = load(LOOK_PATH)
	var we := WorldEnvironment.new()
	we.environment = look.make_environment("temperate", Settings.quality)
	_stage.add_child(we)
	var sun := DirectionalLight3D.new()
	_stage.add_child(sun)
	look.setup_sun(sun, "temperate", Settings.quality)
	var lamp := OmniLight3D.new()          # explosions and muzzle flashes light things up
	lamp.position = Vector3(0, 1, -4)
	_stage.add_child(lamp)
	var cam := Camera3D.new()
	_stage.add_child(cam)
	cam.current = true


func _sample(e: Dictionary) -> Node:
	if str(e.get("kind", "")) == "label":          # writing in the world (neon signs, the ending's names)
		var l := Label3D.new()
		l.text = "GOAT"
		l.pixel_size = 0.0005
		for p: String in e.get("props", {}):
			var v = e["props"][p]
			l.set(p, int(v) if typeof(v) == TYPE_FLOAT else v)
		l.position = Vector3(0, 0, -5)
		_stage.add_child(l)
		return l
	var mat := _material(e.get("mat", {}))
	kept.append(mat)
	match str(e.get("kind", "")):
		"canvas":
			var c := ColorRect.new()
			c.material = mat
			c.size = Vector2(2, 2)
			add_child(c)
			move_child(c, 0)
			return c
		"sky":
			return null          # (the stage has it)
	var mesh := _shape(int(e.get("format", -1)), int(e.get("prim", 3)))
	kept.append(mesh)
	var g: GeometryInstance3D
	match str(e["kind"]):
		"particles":
			var p := GPUParticles3D.new()
			p.process_material = _material(e.get("process", {}))
			kept.append(p.process_material)
			p.amount = 4
			p.draw_pass_1 = mesh
			p.trail_enabled = e.get("trail", false) == true
			g = p
		"multi":
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = e.get("colors", false) == true
			mm.use_custom_data = e.get("custom", false) == true
			mm.mesh = mesh
			mm.instance_count = 1
			mm.set_instance_transform(0, Transform3D.IDENTITY)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			g = mi
		_:
			var m := MeshInstance3D.new()
			m.mesh = mesh
			g = m
	g.material_override = mat
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if e.get("shadow", true) == true else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if e.get("fade", false) == true:
		g.visibility_range_end = 500.0
		g.visibility_range_end_margin = 50.0
		g.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	g.custom_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))          # always "in view", wherever its shader puts it
	g.position = Vector3(0, 0, -5)
	_stage.add_child(g)
	return g


func _material(d: Dictionary) -> Material:
	if d.has("path") or d.has("code"):
		var sm := ShaderMaterial.new()
		if d.has("path"):
			sm.shader = load(str(d["path"]))
		else:
			sm.shader = Shader.new()
			sm.shader.code = str(d["code"])
		return sm
	if not d.has("class") or not ClassDB.is_parent_class(str(d["class"]), "Material"):
		return StandardMaterial3D.new()
	var m: Material = ClassDB.instantiate(str(d["class"]))
	for p: String in d.get("props", {}):
		var v = d["props"][p]
		m.set(p, int(v) if typeof(v) == TYPE_FLOAT else v)
	return m


## One tiny triangle with the same parts (colours, texture places, bones...) as the game's own model.
func _shape(format: int, prim: int) -> Mesh:
	if format < 0:
		var b := BoxMesh.new()
		b.size = Vector3(0.01, 0.01, 0.01)
		return b
	var n := 3
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3(0.01, 0, 0), Vector3(0, 0.01, 0)])
	if format & Mesh.ARRAY_FORMAT_NORMAL:
		a[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	if format & Mesh.ARRAY_FORMAT_TANGENT:
		a[Mesh.ARRAY_TANGENT] = PackedFloat32Array([1, 0, 0, 1, 1, 0, 0, 1, 1, 0, 0, 1])
	if format & Mesh.ARRAY_FORMAT_COLOR:
		a[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	if format & Mesh.ARRAY_FORMAT_TEX_UV:
		a[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN])
	if format & Mesh.ARRAY_FORMAT_TEX_UV2:
		a[Mesh.ARRAY_TEX_UV2] = PackedVector2Array([Vector2.ZERO, Vector2.RIGHT, Vector2.DOWN])
	for i in 4:
		if not format & (Mesh.ARRAY_FORMAT_CUSTOM0 << i):
			continue
		var kind := (format >> (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + i * Mesh.ARRAY_FORMAT_CUSTOM_BITS)) & Mesh.ARRAY_FORMAT_CUSTOM_MASK
		if kind >= Mesh.ARRAY_CUSTOM_R_FLOAT:
			var f := PackedFloat32Array()
			f.resize(n * (kind - Mesh.ARRAY_CUSTOM_R_FLOAT + 1))
			a[Mesh.ARRAY_CUSTOM0 + i] = f
		else:
			var b2 := PackedByteArray()
			b2.resize(n * (8 if kind in [Mesh.ARRAY_CUSTOM_RGBA_HALF] else 4))
			a[Mesh.ARRAY_CUSTOM0 + i] = b2
	if format & Mesh.ARRAY_FORMAT_BONES:
		var per := 8 if format & Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS else 4
		var bones := PackedInt32Array()
		bones.resize(n * per)
		var w := PackedFloat32Array()
		w.resize(n * per)
		for i in n:
			w[i * per] = 1.0
		a[Mesh.ARRAY_BONES] = bones
		a[Mesh.ARRAY_WEIGHTS] = w
	if format & Mesh.ARRAY_FORMAT_INDEX:
		a[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2]) if prim == Mesh.PRIMITIVE_TRIANGLES else PackedInt32Array([0, 1])
	var custom := 0
	for i in 4:
		custom |= format & (Mesh.ARRAY_FORMAT_CUSTOM_MASK << (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + i * Mesh.ARRAY_FORMAT_CUSTOM_BITS))
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(prim as Mesh.PrimitiveType, a, [], {}, custom | (format & (Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS)))
	return m
