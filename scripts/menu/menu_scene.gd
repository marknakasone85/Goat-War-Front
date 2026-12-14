extends Node3D
## The living picture behind the main menu: our army (a tank, a helicopter, soldiers) facing the Horned Horde
## (a glowing goat statue, a squad of goat soldiers, a pen of hostages) on a grassy field at golden hour.
## The camera drifts slowly; the helicopter hovers, the goats sway and the hostages wave.

const GD := preload("res://scripts/data/game_data.gd")
const Models := preload("res://scripts/battle/models.gd")
const Props := preload("res://scripts/battle/goat_props.gd")
const LOOK_PATH := "res://scripts/battle/look.gd"

var cam: Camera3D
var heli: Node3D
var jet: Node3D
var tank: Node3D
var pen: Node3D
var _soldiers: Array = []        # [model, state]
var _t := 0.0
var _bleat_t := 3.0
var _goats: Array = []


func _ready() -> void:
	var look = load(LOOK_PATH) if ResourceLoader.exists(LOOK_PATH) else null
	var we := WorldEnvironment.new()
	if look:
		we.environment = look.make_environment("temperate", Settings.quality)
	else:
		we.environment = Environment.new()
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	if look:
		look.setup_sun(sun, "temperate", Settings.quality)
	sun.rotation = Vector3(deg_to_rad(-22), deg_to_rad(-60), 0)      # low evening sun from the right
	sun.light_color = Color(1.0, 0.86, 0.68)
	sun.directional_shadow_max_distance = 220.0
	_ground()
	# ---- the goats' side (right): the statue, the squad, the pen
	var st := Props.statue(1.7)
	st.position = Vector3(24, 0, -70)
	st.rotation.y = 0.55
	add_child(st)
	pen = Props.pen(6)
	pen.position = Vector3(40, 0, -44)
	pen.rotation.y = 0.9
	add_child(pen)
	var goat_spots := [Vector3(9, 0, -33), Vector3(13, 0, -37), Vector3(16.5, 0, -31), Vector3(11, 0, -27.5), Vector3(19, 0, -40), Vector3(6.5, 0, -40)]
	for i in goat_spots.size():
		var cid: String = GD.GOAT_CLASSES[i % 4] if i != 3 else "goat_bleater"
		var g := Models.build_soldier(cid, 0, "woodland")
		g.position = goat_spots[i]
		g.rotation.y = -1.25 + randf_range(-0.2, 0.2)       # facing our side (left)
		add_child(g)
		_goats.append(g)
		_soldiers.append([g, {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.05, "weapon": GD.CLASSES[cid]["weapons"][0],
			"sprint": false, "air": false, "firing": false, "dead": false, "phase": randf() * TAU}])
	# ---- our side (left): a tank, an armoured car, soldiers, a helicopter overhead, a jet now and then
	tank = Models.build_vehicle("mbt", 1, "woodland")
	tank.position = Vector3(-13, 0, -34)
	tank.rotation.y = -0.55
	add_child(tank)
	var turret: Node3D = tank.find_child("Turret", true, false)
	if turret:
		turret.rotation.y = -0.75        # the gun swings towards the goats
	var ifv := Models.build_vehicle("ifv", 1, "woodland")
	ifv.position = Vector3(-24, 0, -52)
	ifv.rotation.y = -0.9
	add_child(ifv)
	var men := [["heavy", Vector3(-5.5, 0, -21)], ["assault", Vector3(-3.0, 0, -24.5)], ["engineer", Vector3(-8.5, 0, -25)], ["scout", Vector3(-1.2, 0, -19.5)]]
	for m: Array in men:
		var s := Models.build_soldier(m[0], 1, "woodland")
		s.position = m[1]
		s.rotation.y = -1.9 + randf_range(-0.15, 0.15)     # facing the goats (right)
		add_child(s)
		_soldiers.append([s, {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.08, "weapon": GD.CLASSES[m[0]]["weapons"][0],
			"sprint": false, "air": false, "firing": false, "dead": false, "phase": randf() * TAU}])
	heli = Models.build_vehicle("attack_heli", 1, "woodland")
	heli.position = Vector3(-2, 17, -60)
	heli.rotation = Vector3(-0.08, -1.2, 0.05)
	add_child(heli)
	jet = Models.build_vehicle("fighter", 1, "woodland")
	jet.visible = false
	add_child(jet)
	cam = Camera3D.new()
	cam.fov = 58
	cam.far = 4000
	add_child(cam)
	cam.current = true
	_place_cam(0.0)


func _ground() -> void:
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(3000, 3000)
	g.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.36, 0.44, 0.22)
	m.roughness = 0.95
	g.material_override = m
	add_child(g)
	# a dirt track between the armies, and low hills far away
	var track := MeshInstance3D.new()
	var tp := PlaneMesh.new()
	tp.size = Vector2(14, 260)
	track.mesh = tp
	var tm := StandardMaterial3D.new()
	tm.albedo_color = Color(0.45, 0.36, 0.24)
	tm.roughness = 1.0
	track.material_override = tm
	track.position = Vector3(2, 0.02, -60)
	track.rotation.y = 0.3
	add_child(track)
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(0.3, 0.38, 0.22)
	hm.roughness = 1.0
	for i in 9:
		var h := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 90.0 + 30.0 * (i % 3)
		sm.height = sm.radius * 0.9
		h.mesh = sm
		h.material_override = hm
		h.position = Vector3(-500 + i * 130, -sm.radius * 0.25, -480 - 60 * (i % 2))
		add_child(h)


func _place_cam(t: float) -> void:
	var sway := sin(t * 0.07)
	cam.position = Vector3(-12.0 + 3.0 * sway, 3.4 + 0.4 * sin(t * 0.11), -8.0)
	cam.look_at(Vector3(5.0 + 2.0 * sway, 9.0, -52.0), Vector3.UP)


func _process(dt: float) -> void:
	_t += dt
	_place_cam(_t)
	for e: Array in _soldiers:
		var st: Dictionary = e[1]
		st["aim_pitch"] = 0.06 + 0.04 * sin(_t * 0.8 + float(st["phase"]))
		Models.animate_soldier(e[0], st, dt)
	# the goats bleat now and then (quietly: it's the menu)
	_bleat_t -= dt
	if _bleat_t <= 0.0 and not _goats.is_empty():
		_bleat_t = randf_range(4.0, 9.0)
		var g: Node3D = _goats[randi() % _goats.size()]
		Sfx.play3d("goat_baah" if randf() < 0.2 else "goat_bleat", g.global_position + Vector3(0, 1.6, 0), -6.0, randf_range(0.9, 1.1))
	heli.position = Vector3(-2 + 3.0 * sin(_t * 0.2), 17 + 1.2 * sin(_t * 0.5), -60 + 2.0 * cos(_t * 0.23))
	heli.rotation.z = 0.05 * sin(_t * 0.4)
	Models.animate_vehicle(heli, {"rotor": 1.0, "speed": 0.0}, dt)
	Models.animate_vehicle(tank, {"speed": 0.0}, dt)
	# a jet streaks across the sky every 14 seconds
	var jt := fmod(_t, 14.0)
	jet.visible = jt < 4.0
	if jet.visible:
		jet.position = Vector3(-260 + jt * 150.0, 70, -170)
		jet.rotation = Vector3(0, -PI * 0.5, -0.25)
		Models.animate_vehicle(jet, {"throttle": 1.0, "afterburner": 1.0, "gear": false}, dt)
	if pen:
		var people: Node = pen.get_node_or_null("People")
		if people:
			for p in people.get_children():
				var k := float(p.get_index())
				(p.get_node("ArmL") as Node3D).rotation.z = 0.5 + 0.4 * sin(_t * 6.0 + k)
				(p.get_node("ArmR") as Node3D).rotation.z = -0.5 - 0.4 * sin(_t * 6.0 + k + 1.0)
