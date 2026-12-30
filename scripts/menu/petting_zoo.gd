extends "res://scripts/menu/intro.gd"
## THE END: the petting zoo (2.3.0, the owner: "maybe it's not like goat genocide, but like the ending, the goats basically
## just go back to the petting zoo and domestication"). It comes after the globe and our army (ending.gd), on the same farm
## where it all began: the kids stroke the goats, the Grand Billy (an ordinary goat, his crown too big for him) gets a carrot
## from the soldier who headbutted him, and the goat that started it all gets an ice cream of his own. Then the credits.
## SPACE, Esc or a click: back to the menu.
## Tests: godot --path . res://scenes/petting_zoo.tscn -- --mute [--from=king] [--only] [--shots=<dir> [--shot-every=0.5]]

const TELL := [
	["gate", 5.4, "farm", "day", [[0.5, "The comet's glow was gone, and the goats were just goats again."]]],
	["pet", 5.2, "farm", "day", [[0.3, "They went home: to the PETTING ZOO.", "They went home: to the petting zoo."]]],
	["king", 6.6, "farm", "day", [[0.3, "Even the GRAND BILLY.", "Even the Grand Billy."], [3.6, "No hard feelings."]]],
	["cone", 7.6, "farm", "day", [[0.3, "This time, EVERYBODY was watching the goats...", "This time, everybody was watching the goats."], [4.4, "...and they got ice cream, too."]]],
	["end", 1.0e6, "farm", "dawn", []],
]
const GATE := Vector3(0, 0, 9.5)
const BILLY := Vector3(5.2, 0, 0.4)
const CREDITS := "GOAT WAR FRONT\nJacob's War Front, part 2\n\nMade for Jacob, his friends and his family.\nThe goats started it: they headbutted the kids at the farm.\n\nGoat sounds: \"Herd of goats bleating\" by stephan (public domain)\nEverything else made in code with Godot"

var _hero: Node3D
var _hero_st := {}
var _carrot: Node3D
var _billy: Node3D
var _billy_st := {}
var _more: Array = []          # the other goats: {n, st}
var _little: Array = []        # two little ones, chasing each other round the cart: {n, st, a}
var _credits: Label


func _init() -> void:
	shots = TELL
	places = ["farm"]
	lights = ["day", "dawn"]
	heading = ""


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	Engine.time_scale = 1.0
	Settings.apply_render_scale(get_viewport())
	Sfx.music_stop(0.6)
	_make_ui()
	cam = Camera3D.new()
	cam.near = 0.1
	cam.far = 3000
	add_child(cam)
	cam.current = true
	_jobs.append(WorkerThreadPool.add_task(func() -> void: _tune_wav = Tune.make(), true))
	_pick_voice()
	for step: Callable in [_make_world, _make_farm, _make_zoo]:
		await get_tree().process_frame
		if _done:
			return
		step.call()
	await get_tree().process_frame
	_on = true
	print("ZOO starts")
	var first := 0
	for i in shots.size():
		if shots[i][0] == Settings.arg("from", "gate"):
			first = i
	_go(first)


func _exit_tree() -> void:
	for j in _jobs:
		WorkerThreadPool.wait_for_task_completion(j)
	if _voice != "":
		DisplayServer.tts_stop()


func _leave() -> void:
	if _done:
		return
	_done = true
	if _tune:
		_tune.stop()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Net.go_to("res://scenes/menu.tscn")


# ---------------------------------------------------------------- the petting zoo
func _make_zoo() -> void:
	var f: Node3D = _sets["farm"]
	var gate := P.zoo_gate()
	gate.position = GATE
	f.add_child(gate)
	for s: float in [-1.0, 1.0]:
		f.add_child(P.fence(PackedVector3Array([Vector3(2.7 * s, 0, GATE.z), Vector3(25.0 * s, 0, GATE.z), Vector3(25.0 * s, 0, 4.0)])))
	var tr := P.trough()
	tr.position = Vector3(8.6, 0, -2.4)
	tr.rotation.y = 0.25
	f.add_child(tr)
	# round the trough, by the fence, in the grass
	var at := [Vector3(7.9, 0, -3.55), Vector3(9.2, 0, -3.6), Vector3(8.4, 0, -1.2), Vector3(-9.5, 0, -5.0), Vector3(-7.4, 0, 3.6), Vector3(12.5, 0, 4.0), Vector3(-12.0, 0, 1.0), Vector3(3.2, 0, -9.0)]
	var yaw := [PI - 0.1, PI + 0.3, 0.25, 1.2, -0.7, 2.2, 0.4, -1.1]
	for i in at.size():
		var g: Node3D = Animals.build("goat", (i * 3 + 1) % 4)
		g.position = at[i]
		g.rotation.y = yaw[i]
		f.add_child(g)
		_more.append({"n": g, "st": {"speed": 0.0, "graze": true, "graze_to": 0.42 if i < 3 else 1.0, "alarm": 0.0}})
	for i in 2:
		var g: Node3D = Animals.build("goat", [3, 0][i])
		g.scale = Vector3.ONE * 0.5
		f.add_child(g)
		_little.append({"n": g, "st": {"speed": 2.4, "graze": false, "alarm": 0.0}, "a": float(i) * 0.7})
	_billy = Animals.build("goat", 2)
	_billy.scale = Vector3.ONE * 1.12
	f.add_child(_billy)
	var crown := P.crown()
	crown.position = Vector3(0.015, 0.1, 0.0)
	crown.rotation = Vector3(0.12, 0.2, -0.26)
	_billy.get_node("Body/Neck/Head").add_child(crown)
	_hero = Models.build_soldier("assault", 1, "woodland")
	f.add_child(_hero)
	var hand := BoneAttachment3D.new()
	hand.bone_name = "ElbowR"
	_hero.get_node("Skeleton").add_child(hand)
	_carrot = P.carrot()
	_carrot.position = Vector3(0, -0.31, -0.03)
	_carrot.rotation = Vector3(-1.15, 0, 0)
	hand.add_child(_carrot)
	_hero_st = {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": -0.25, "weapon": "hands", "reach": 0.0}
	_billy_st = {"speed": 0.0, "graze": false, "graze_to": 0.2, "alarm": 0.0}
	_credits = _label(_cap.get_parent(), 22, Color(1, 1, 1))
	_credits.text = CREDITS
	_credits.visible = false
	_layout()


func _layout() -> void:
	super()
	if _credits:
		var sz := get_viewport().get_visible_rect().size
		_credits.size = Vector2(sz.x, 250)
		_credits.position = Vector2(0, sz.y - 250.0 - sz.y * 0.03)


## Everybody in their places, all of it a sunny afternoon.
func _places_please() -> void:
	_reset_farm(true)
	for i in 3:
		_kids[i]["how"] = ["pet", "eat", "pet"][i]
		(_cones[i]["n"] as Node3D).visible = i == 1
	# a kid on each side with a goat to stroke, the third with an ice cream
	_stand(0, Vector3(-2.6, 0, 2.2), PI - 0.15)
	_stand(1, Vector3(0.1, 0, 1.2), PI + 0.2)
	_stand(2, Vector3(-0.9, 0, 3.5), PI + 0.25)
	_stroke(0, 1, 1.0)
	_stroke(2, 2, -1.0)
	(_herd[0]["n"] as Node3D).position = Vector3(-1.4, 0, -3.4)
	(_herd[0]["n"] as Node3D).rotation.y = PI + 0.5
	(_herd[3]["n"] as Node3D).position = Vector3(3.6, 0, -4.8)
	_billy.position = BILLY
	_billy.rotation.y = PI * 0.5
	_hero.position = BILLY + Vector3(-1.62, 0, 0.0)
	_hero.rotation.y = -PI * 0.5
	_hero.visible = true
	_hero_st["reach"] = 0.0
	_carrot.visible = true
	_carrot.scale = Vector3.ONE


## Goat g stands across in front of kid i, who strokes its back (we see the kid's face over it).
func _stroke(i: int, g: int, side: float) -> void:
	var k: Node3D = _kids[i]["n"]
	var n: Node3D = _herd[g]["n"]
	var d := -k.basis.z.normalized()
	n.position = k.position + d * 0.52 + d.cross(Vector3.UP) * 0.12 * side
	n.rotation.y = k.rotation.y - PI * 0.5 * side
	_herd[g]["st"] = {"speed": 0.0, "graze": false, "alarm": 0.0}


func _stand(i: int, at: Vector3, yaw: float) -> void:
	(_kids[i]["n"] as Node3D).position = at
	(_kids[i]["n"] as Node3D).rotation = Vector3(0, yaw, 0)


func _zoo_life(dt: float) -> void:
	_farm_life(dt)
	for g: Dictionary in _more:
		Animals.animate(g["n"], g["st"], dt)
	for i in _little.size():
		# round the ice cream cart, now one in front, now the other
		var g: Dictionary = _little[i]
		var v := 2.3 + 0.7 * sin(_age * 0.9 + float(i) * PI)
		g["a"] = float(g["a"]) + v / 2.6 * dt
		var a: float = g["a"]
		var n: Node3D = g["n"]
		n.position = Vector3(-4.3 + cos(a) * 2.6, 0.16 * absf(sin(_age * 7.0 + i * 1.3)), -1.4 + sin(a) * 2.1)
		n.rotation.y = -a + PI
		g["st"]["speed"] = v
		Animals.animate(n, g["st"], dt)
	Animals.animate(_billy, _billy_st, dt)
	Models.animate_soldier(_hero, _hero_st, dt)


func _in_gate() -> void:
	_places_please()
	_music()


func _music() -> void:
	if _tune:
		return
	if _tune_wav == null and not _jobs.is_empty():
		WorkerThreadPool.wait_for_task_completion(_jobs[0])
		_jobs.clear()
	_tune = AudioStreamPlayer.new()
	_tune.stream = _tune_wav
	_tune.bus = &"Music"
	_tune.volume_db = -5.0
	add_child(_tune)
	_tune.finished.connect(_again)
	_tune.play()


func _again() -> void:
	if not _done:
		_tune.play()


func _do_gate(dt: float) -> void:
	_zoo_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 5.6)
	_see(Vector3(2.6, 3.4, 21.0).lerp(Vector3(0.5, 1.75, 11.4), u), Vector3(0.2, 3.5, 9.0).lerp(Vector3(0.0, 1.0, 1.0), smoothstep(0.25, 1.0, u)), 47.0)
	if _once("bleat", 1.4):
		_sfx("goat_bleat", -4.0)
	if _once("bleat2", 3.6):
		_sfx("goat_baah", -8.0, 1.1)


func _in_pet() -> void:
	_music()
	_places_please()


func _do_pet(dt: float) -> void:
	_zoo_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 5.2)
	_see(Vector3(-1.5, 1.25, 7.0).lerp(Vector3(-2.3, 1.05, 5.9), u), Vector3(-1.5, 0.72, 2.8).lerp(Vector3(-1.95, 0.75, 2.6), u), lerpf(42.0, 36.0, u))
	if _once("bleat", 1.8):
		_sfx("goat_bleat", -2.0, 1.15)


func _in_king() -> void:
	_music()
	_places_please()


func _do_king(dt: float) -> void:
	_hero_st["reach"] = smoothstep(0.3, 1.2, _t) if _t < 5.2 else 1.0
	_billy_st["graze"] = _t > 1.3
	_billy_st["graze_to"] = 0.16 + 0.05 * sin(_t * 6.0)
	# three bites, and it's gone
	for i in 3:
		if _once("bite%d" % i, 1.9 + 0.75 * i):
			_carrot.scale = Vector3(1, 1, [0.66, 0.36, 1.0][i])
			_carrot.visible = i < 2
			_sfx("ui_click", -8.0, 0.6)
	if _once("thanks", 4.3):
		_billy_st["graze"] = false
		_sfx("goat_baah", 0.0, 0.8)
	_zoo_life(dt)
	var u := smoothstep(0.0, 1.0, _t / 6.6)
	_see(BILLY + Vector3(-0.2, 1.3, 4.3).lerp(Vector3(-0.35, 1.2, 3.3), u), BILLY + Vector3(-0.75, 1.0, 0.0), 42.0)


func _in_cone() -> void:
	_music()
	_places_please()
	_hero.visible = false          # (he'd stand right in front of the camera)
	_kids[1]["how"] = "eat"
	_stand(1, KIDS[1], PI)
	_kids[0]["how"] = "stand"
	_kids[2]["how"] = "stand"
	_stand(0, KIDS[0] + Vector3(-0.2, 0, 0.5), 0.35)
	_stand(2, Vector3(-0.75, 0, 0.95), PI + 0.2 - PI)
	(_herd[0]["n"] as Node3D).position = Vector3(0.05, 0, -5.2)
	(_herd[0]["n"] as Node3D).rotation.y = PI
	(_herd[1]["n"] as Node3D).position = Vector3(-3.6, 0, -6.2)
	(_herd[2]["n"] as Node3D).position = Vector3(-6.5, 0, -8.0)
	_herd[0]["st"] = {"speed": 0.0, "graze": true, "alarm": 0.0}


## The goat that started it all: it looks up, just as it did on that day... and comes over nicely.
func _do_cone(dt: float) -> void:
	var g: Node3D = _herd[0]["n"]
	var st: Dictionary = _herd[0]["st"]
	var stop := -1.12
	st["graze"] = _t < 0.7
	if _t > 0.7:
		st["alarm"] = 0.12
	if _t > 1.9 and g.position.z < stop:
		st["speed"] = minf(1.5, (stop - g.position.z) * 2.5 + 0.15)
		g.position.z = minf(stop, g.position.z + float(st["speed"]) * dt)
		st["alarm"] = 0.0
	elif g.position.z >= stop:
		st["speed"] = 0.0
		st["graze"] = _marks.has("lick")
		st["graze_to"] = 0.13 + 0.05 * sin(_t * 7.0)
	if _once("turn", 2.6):
		_kids[1]["how"] = "feed"
	var k: Node3D = _kids[1]["n"]
	k.rotation.y = lerp_angle(k.rotation.y, 0.0 if _t > 2.6 else PI, minf(1.0, dt * 4.0))
	if _once("lick", 4.6):
		_pop("YUM!", g.position + Vector3(0, 1.3, 0.1), Color(1, 0.6, 0.75), 84)
		_sfx("goat_bleat", 2.0, 1.2)
		_kids[0]["how"] = "cheer"
		_kids[2]["how"] = "cheer"
	_zoo_life(dt)
	if _t < 2.3:
		var u := smoothstep(0.0, 1.0, _t / 2.3)
		_see(Vector3(1.3, 0.8, -2.0).lerp(Vector3(0.42, 0.98, -3.2), u), Vector3(0.05, 0.75, -5.4), lerpf(44.0, 30.0, u))
	else:
		var u := smoothstep(0.0, 1.0, (_t - 2.3) / 5.0)
		_see(Vector3(4.0, 1.3, 1.3).lerp(Vector3(3.1, 1.1, 1.0), u), Vector3(-0.1, 0.8, -0.6), lerpf(42.0, 38.0, u))


func _in_end() -> void:
	_music()
	_places_please()
	_kids[1]["how"] = "feed"
	_stand(1, KIDS[1], 0.0)
	(_herd[0]["n"] as Node3D).position = Vector3(0.05, 0, -1.12)
	(_herd[0]["n"] as Node3D).rotation.y = PI
	_herd[0]["st"] = {"speed": 0.0, "graze": true, "graze_to": 0.13, "alarm": 0.0}
	_carrot.visible = false
	_hero_st["reach"] = 0.8
	_sun.light_energy = 1.6          # (a soft evening: the white cart mustn't glare)
	_title.text = "THE END"
	_title.visible = true
	_credits.visible = true
	(_bars[1] as Control).visible = false          # (the credits need the room)
	(_bars[2] as Label).text = "SPACE or click: back to the menu"
	if Settings.has_arg("shots"):
		get_tree().create_timer(5.0).timeout.connect(Settings.quit_game)


func _do_end(dt: float) -> void:
	_zoo_life(dt)
	var u := 1.0 - exp(-_t * 0.12)
	_see(Vector3(1.6, 1.7, 7.4).lerp(Vector3(-1.2, 5.2, 9.2), u), Vector3(0.7, 0.6, -0.6).lerp(Vector3(0.9, -1.4, -1.6), u), lerpf(46.0, 56.0, u))
	_title.modulate.a = smoothstep(0.6, 1.6, _t)
	_title.scale = Vector2.ONE * (1.0 + 0.25 * exp(-maxf(0.0, _t - 0.6) * 5.0))
	_credits.modulate.a = smoothstep(2.2, 3.4, _t)
	if fmod(_t, 7.0) < dt:
		_sfx("goat_bleat", -8.0, randf_range(0.95, 1.2))
