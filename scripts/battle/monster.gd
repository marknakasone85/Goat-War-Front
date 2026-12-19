extends CharacterBody3D
## A giant monster of the Monster Campaign (numbers: GD.MONSTERS, look: models_monster.gd).
## It is a unit like a vehicle: team 0, is_vehicle (bots, the HUD and the radio treat it as one big target) and
## is_monster for the few places that need to know. The host runs its brain, attacks and damage; Wi-Fi friends
## get its position, health and current action in the snapshot (pack/unpack) and play the same animation,
## effects and sounds from them.
## Its body is a set of capsules that follow the model's "Hit_" nodes, on physics layer 6 (bit 32): rounds and
## the camera's aim ray hit it, but vehicles and soldiers walk through its legs (a 30 m body moved every frame
## would fling them about). Hits on the glowing weak spot do weak_mul damage; bullets only do bullet_mul.
##
## Every attack has a wind-up ("wind" seconds, the model shows it, the HUD says DODGE) before the hit, so kids
## can see it coming and get away.

const GD := preload("res://scripts/data/game_data.gd")
const VehicleScript := preload("res://scripts/battle/vehicle.gd")
const MODELS_PATH := "res://scripts/battle/models_monster.gd"
const LAYER := 32
const G := 9.8
## Action codes for the Wi-Fi snapshot (append only).
const ACTIONS := ["", "swat", "pound", "throw", "leap", "roar", "breath", "tail", "stomp", "slam", "spit", "burst",
	"gust", "dust", "dive", "quake", "dig", "land", "takeoff", "fireball"]
## Seconds after the hit before the next action.
const RECOVER := {"swat": 1.0, "pound": 1.3, "throw": 1.0, "leap": 1.0, "roar": 0.6, "breath": 0.9, "tail": 0.9, "fireball": 0.8,
	"stomp": 1.0, "slam": 1.2, "spit": 0.8, "burst": 1.4, "gust": 1.0, "dust": 1.0, "dive": 1.0, "quake": 1.4}
const TURN := {"ape": 1.3, "lizard": 0.55, "worm": 1.6, "moth": 0.9, "golem": 0.45}
const FLY_H := 65.0              # Duskwing's cruising height over the ground
const PERCH_GAP := 300.0         # with nobody to chase it stops this far from Blue's base

# the unit interface (see CLAUDE.md "A unit")
var battle: Node
var uid := 0
var team := 0
var kind := "ape"
var cls := "monster"
var data: Dictionary = {}
var info: Dictionary = {}
var air := false
var is_vehicle := true
var is_monster := true
var hp := 1000.0
var max_hp := 1000.0
var alive := true
var remote := false
var owner_peer := 0
var pname := ""
var bot = null
var ctl := {"move": Vector2.ZERO, "up": 0.0, "aim": Vector3.ZERO, "fire": false, "slot": 0, "sprint": false, "jump": false, "flares": false}
var weapons: Array = []
var slot := 0
var upg := {}
var model: Node3D
var empty := false
var abandoned_t := 0.0
var spawn_safe := 0.0
var missile_warn := 0.0
var linear_velocity := Vector3.ZERO
var speed := 0.0
var last_attacker := 0

# what it's doing
var target: Node = null
var action := ""
var act_t := 0.0
var act_wind := 1.0
var act_len := 2.0
var act_point := Vector3.ZERO    # where the attack lands (or the breath / throw aims)
var rage := 0.0                  # 1 after half health: faster, angrier
var hurt_t := 9.0                # seconds since a big hit (the model flinches, the weak spot flashes)
var dead_t := 0.0
var flyer := false
var size_k := 1.0                # the model is drawn this many times bigger than it was built
var fly_h := 0.0                 # moth: height over the ground
var resting := false             # moth: landed to rest (everybody can hit it)
var rise := 1.0                  # worm: 0 under the ground .. 1 fully up
var under := false               # worm: hidden and swimming through the sand (can't be hurt)
var damage_by := {}              # attacker uid -> damage done (coins for everybody who helped)
var clouds: Array = []           # moth's glowing dust: {p, t, r}

var _cds := {}
var _fired := false
var _retarget_t := 0.0
var _think_t := 0.0
var _yaw_want := 0.0
var _move_speed := 0.0
var _detour_t := 0.0
var _rest_clock := 0.0
var _phase_t := 0.0              # worm: time up or under; moth: time resting
var _orbit := 0.0
var _leap_from := Vector3.ZERO
var _dive_from := Vector3.ZERO
var _tick_t := 0.0
var _hit_nodes: Array = []       # [Hit_ node, CollisionShape3D]
var _anim := {}
var _mouth: Node3D
var _hand: Node3D
var _cam_t: Node3D
var _snaps: Array = []
var _last_action := ""
var _hit_seen := false           # the visual "hit" moment of this action has been shown
var _breath_dir := Vector3.FORWARD
var _wing_t := 0.0
var _shake_t := 0.0
var _rng := RandomNumberGenerator.new()


func setup(b: Node, id: int, tm: int, monster_id: String, is_remote: bool) -> void:
	battle = b
	uid = id
	team = tm
	kind = monster_id if GD.MONSTERS.has(monster_id) else "ape"
	info = GD.MONSTERS[kind]
	remote = is_remote
	_rng.seed = id * 7919 + 17
	size_k = float(info.get("scale", 1.0))
	var h := float(info["height"])
	flyer = info.get("fly", false) == true
	data = {"name": str(info["name"]), "kind": "monster", "role": "monster", "box": Vector3(h * 0.5, h, h * 0.6),
		"box_y": h * 0.55, "armor": [0, 0, 0, 0], "max_speed": float(info["run"]), "min_speed": 0.0}
	if flyer:
		data["box"] = Vector3(float(info.get("span", 50.0)) * 0.6, 8.0, 16.0)
		data["box_y"] = 4.0
		fly_h = FLY_H
		air = true
	max_hp = float(info["hp"])
	if b.get("monster_stage") != null and int(b.monster_stage) >= 0:
		max_hp *= float(GD.monster_stage(int(b.monster_stage)).get("hp_mul", 1.0))
	hp = max_hp
	pname = str(info["name"])
	collision_layer = LAYER
	collision_mask = 0
	model = _build_model()
	add_child(model)
	if _real_model:
		model.scale = Vector3.ONE * size_k
	VehicleScript.set_render_layer(model, 2)       # tyre marks and scorches don't paint it
	_mouth = model.find_child("Mouth", true, false) as Node3D
	_hand = model.find_child("HandR", true, false) as Node3D
	_cam_t = model.find_child("CamTarget", true, false) as Node3D
	_bind_hitboxes()
	if kind == "worm":
		under = true
		rise = 0.0
	_rest_clock = float(info.get("rest_every", 55.0))
	_yaw_want = rotation.y


# ---------------------------------------------------------------- the model and its body
func _build_model() -> Node3D:
	var M = _models()
	if M and M.has_method("build"):
		var m: Node3D = M.build(kind)
		if m:
			m.name = "Model"
			_real_model = true
			return m
	return _placeholder()


var _real_model := false


static var _models_cache = null


static func _models():
	if _models_cache == null and ResourceLoader.exists(MODELS_PATH) and not Settings.has_arg("no-models"):
		var m = load(MODELS_PATH)
		_models_cache = m if m and m.can_instantiate() else false
	return _models_cache if _models_cache else null


## Simple shapes (while the real models are missing, or with --no-models): enough to fight and test.
func _placeholder() -> Node3D:
	var root := Node3D.new()
	root.name = "Model"
	var h := float(info["height"])
	var skin := StandardMaterial3D.new()
	skin.albedo_color = {"ape": Color(0.15, 0.14, 0.13), "lizard": Color(0.35, 0.08, 0.07), "worm": Color(0.62, 0.52, 0.35),
		"moth": Color(0.35, 0.3, 0.26), "golem": Color(0.42, 0.42, 0.44)}.get(kind, Color.GRAY)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.4, 0.8, 1.0) if kind == "golem" else Color(1.0, 0.45, 0.1)
	glow.emission_enabled = true
	glow.emission = glow.albedo_color
	glow.emission_energy_multiplier = 4.0
	# [name, pos, radius, capsule height (0 = sphere), weak]
	var parts := []
	match kind:
		"moth":
			parts = [["Body", Vector3(0, 6, 0), 3.5, 14.0, false], ["Head", Vector3(0, 7, -8), 3.0, 0.0, true],
				["WingL", Vector3(-14, 7, 0), 5.0, 22.0, false], ["WingR", Vector3(14, 7, 0), 5.0, 22.0, false]]
		"worm":
			parts = [["Body", Vector3(0, h * 0.4, 0), 4.0, h * 0.8, false], ["Mouth", Vector3(0, h * 0.92, -2.5), 3.2, 0.0, true]]
		"lizard":
			parts = [["Body", Vector3(0, h * 0.45, 0), h * 0.16, h * 0.55, false], ["Head", Vector3(0, h * 0.85, -4), h * 0.1, 0.0, false],
				["Spines", Vector3(0, h * 0.6, h * 0.14), h * 0.08, h * 0.3, true], ["Tail", Vector3(0, h * 0.15, h * 0.5), h * 0.08, h * 0.6, false]]
		_:
			parts = [["Body", Vector3(0, h * 0.5, 0), h * 0.17, h * 0.55, false], ["Head", Vector3(0, h * 0.88, -1), h * 0.09, 0.0, false],
				["Weak", Vector3(0, h * 0.62, -h * 0.16), h * 0.07, 0.0, true],
				["LegL", Vector3(-h * 0.12, h * 0.15, 0), h * 0.07, h * 0.3, false], ["LegR", Vector3(h * 0.12, h * 0.15, 0), h * 0.07, h * 0.3, false]]
	for p in parts:
		var mi := MeshInstance3D.new()
		var r: float = p[2]
		var hh: float = p[3]
		if hh > 0.0:
			var cm := CapsuleMesh.new()
			cm.radius = r
			cm.height = maxf(hh, r * 2.0)
			mi.mesh = cm
			if str(p[0]).begins_with("Wing") or str(p[0]) == "Tail" or (kind == "moth" and str(p[0]) == "Body"):
				mi.rotation = Vector3(PI / 2.0, 0, 0) if str(p[0]) != "WingL" and str(p[0]) != "WingR" else Vector3(0, 0, PI / 2.0)
		else:
			var sm := SphereMesh.new()
			sm.radius = r
			sm.height = r * 2.0
			mi.mesh = sm
		mi.material_override = glow if p[4] else skin
		mi.position = p[1]
		mi.name = "Mesh" + str(p[0])
		root.add_child(mi)
		var hb := Node3D.new()
		hb.name = "Hit_" + str(p[0])
		hb.position = p[1]
		hb.rotation = mi.rotation
		hb.set_meta("r", r)
		hb.set_meta("h", hh)
		hb.set_meta("weak", p[4])
		root.add_child(hb)
	for nm in ["Mouth", "HandR", "CamTarget"]:
		var mk := Marker3D.new()
		mk.name = nm
		mk.position = Vector3(0, h * 0.85, -h * 0.2) if nm == "Mouth" else (Vector3(h * 0.2, h * 0.6, -h * 0.1) if nm == "HandR" else Vector3(0, h * 0.7, 0))
		if kind == "moth":
			mk.position = Vector3(0, 7, -9)
		root.add_child(mk)
	return root


func _bind_hitboxes() -> void:
	for n in model.find_children("Hit_*", "", true, false):
		var hn := n as Node3D
		if hn == null:
			continue
		var k := size_k if _real_model else 1.0
		var r := maxf(0.5, float(hn.get_meta("r", 2.0)) * k)
		var hh := float(hn.get_meta("h", 0.0)) * k
		var cs := CollisionShape3D.new()
		if hh > r * 2.0:
			var cap := CapsuleShape3D.new()
			cap.radius = r
			cap.height = hh
			cs.shape = cap
		else:
			var sp := SphereShape3D.new()
			sp.radius = r
			cs.shape = sp
		cs.set_meta("weak", hn.get_meta("weak", false) == true)
		cs.set_meta("part", str(hn.name).substr(4))
		add_child(cs)
		_hit_nodes.append([hn, cs])
	_sync_hitboxes()


func _sync_hitboxes() -> void:
	var off := under or (kind == "worm" and rise < 0.25)
	for pair in _hit_nodes:
		var hn: Node3D = pair[0]
		var cs: CollisionShape3D = pair[1]
		if cs.disabled != off:
			cs.disabled = off
		if not off:
			cs.global_transform = hn.global_transform.orthonormalized()


## True when a ray's shape index on this body is a weak-spot capsule.
func is_weak_shape(shape: int) -> bool:
	var owner_id := shape_find_owner(shape)
	if owner_id < 0:
		return false
	var o = shape_owner_get_owner(owner_id)
	return o != null and o.get_meta("weak", false) == true


# ---------------------------------------------------------------- damage
## A round hit it (host): the weak spot, bullets that barely scratch it, everything else in full.
func hit_by(s: Dictionary, shape: int) -> String:
	var w: Dictionary = s["w"]
	var k := str(w.get("kind", "bullet"))
	var weak := is_weak_shape(shape)
	var mul := float(info["weak_mul"]) if weak else 1.0
	if k == "bullet":
		mul *= float(info["bullet_mul"])
	if flyer and not weak and not resting:
		mul *= 0.85
	var dmg := GD.hard_dmg(w) * float(s["dmg_mul"]) * mul
	if dmg <= 0.0:
		return "nopen"
	take_damage(dmg, int(s["owner"]), str(s["wid"]), "weak" if weak else "hit")
	return "weak" if weak else "pen"


## Splash damage from an explosion nearby (host).
func blast_damage(amount: float, attacker: int, wid: String) -> void:
	take_damage(amount * float(info["blast_mul"]), attacker, wid, "blast")


func take_damage(amount: float, attacker: int, weapon_id: String, how: String = "") -> void:
	if not alive or remote or amount <= 0.0 or under:
		return
	hp -= amount
	if attacker != 0:
		last_attacker = attacker
		damage_by[attacker] = float(damage_by.get(attacker, 0.0)) + amount
	if amount >= 120.0 or how == "weak":
		hurt_t = 0.0
	battle.on_damage(self, amount, attacker, weapon_id, how)
	if rage < 1.0 and hp < max_hp * 0.5 and hp > 0.0:
		rage = 1.0
		if battle.radio and battle.radio.has_method("on_monster"):
			battle.radio.on_monster(self, "rage")
		if action == "" and not under:
			_start("roar", global_position)
	if hp <= 0.0:
		hp = 0.0
		battle.unit_killed(self, attacker if attacker != 0 else last_attacker, weapon_id, how)


func wreck(_big: bool) -> void:
	if not alive:
		return
	alive = false
	dead_t = 0.0
	action = ""
	target = null
	_snd("monster_death", _top(), 4.0)
	if battle.fx:
		battle.fx.explosion(global_position + Vector3.UP * 4.0, Vector3.UP, 4.0, "he", battle.terrain.surface_at(global_position))


func spread_mul() -> float:
	return 1.0


func armor_mul() -> float:
	return 1.0


func aim_point() -> Vector3:
	return act_point


func gun_point(dist: float) -> Vector3:
	return _top() + (act_point - _top()).normalized() * dist


func nudge(_v: Vector3) -> void:
	pass


## Where its middle is (bots aim here, the HUD puts its marker above it).
func center() -> Vector3:
	return _cam_t.global_position if _cam_t else global_position + Vector3.UP * float(data["box_y"])


## Where the glowing weak spot is right now (bots aim here; the HUD can point at it).
func weak_point() -> Vector3:
	for pair in _hit_nodes:
		var cs: CollisionShape3D = pair[1]
		if cs.get_meta("weak", false) == true:
			return (pair[0] as Node3D).global_position
	return center()


## The attack it's winding up: [where it lands, radius] (empty when nothing is coming down). For bots and the HUD.
func danger_zone() -> Array:
	if action == "" or not alive:
		return []
	var atk: Dictionary = info["attacks"].get(action, {})
	match action:
		"swat", "pound", "stomp", "tail", "quake", "gust", "dive", "burst":
			return [_hit_center(action) if action != "dive" else _ground(act_point), float(atk.get("r", 20.0))]
		"slam":
			if kind == "worm":
				return [_ground(global_position + _fwd() * 24.0 * size_k), 26.0 * size_k]
			return [_hit_center(action), float(atk.get("r", 20.0))]
		"leap":
			return [_ground(act_point), float(atk.get("r", 26.0))]
		"breath":
			return [_ground(global_position + _fwd() * 50.0 * size_k), 45.0 * size_k]
		"throw", "spit", "fireball":
			return [_ground(act_point), 15.0]
		"dust":
			return [_ground(act_point), float(atk.get("r", 38.0))]
	return []


func _top() -> Vector3:
	return global_position + Vector3.UP * (float(info["height"]) * 0.8 if not flyer else 6.0)


# ---------------------------------------------------------------- every frame
func _physics_process(dt: float) -> void:
	hurt_t += dt
	if remote:
		_remote_step(dt)
	elif alive:
		_think(dt)
		_act(dt)
		_move(dt)
		_clouds(dt)
	else:
		_dead_step(dt)
	_animate(dt)
	_sync_hitboxes()
	_visuals(dt)


func _dead_step(dt: float) -> void:
	dead_t += dt
	air = false
	if flyer and fly_h > 0.0:
		fly_h = maxf(0.0, fly_h - (8.0 + dead_t * 14.0) * dt)
		global_position.y = battle.terrain.height_at(global_position.x, global_position.z) + fly_h
	if kind == "worm":
		rise = maxf(0.0, rise - dt * 0.12)
	linear_velocity = Vector3.ZERO
	speed = 0.0


# ---------------------------------------------------------------- the brain (host)
func _think(dt: float) -> void:
	for k in _cds:
		_cds[k] = float(_cds[k]) - dt
	# the worm's time up / under and the moth's time resting run on, whatever it's doing
	if kind == "worm" or resting:
		_phase_t += dt
	if flyer and not resting and action == "":
		_rest_clock -= dt
	_retarget_t -= dt
	if _retarget_t <= 0.0 or not _valid(target):
		_retarget_t = 1.5
		target = _pick_target()
	_think_t -= dt
	if _think_t > 0.0:
		return
	_think_t = 0.2
	match kind:
		"worm": _think_worm()
		"moth": _think_moth()
		_: _think_ground()


func _valid(t) -> bool:
	return t != null and is_instance_valid(t) and t.alive and float(t.spawn_safe) <= 0.0 and not (t.is_vehicle and t.empty)


## The nearest enemy it can get at (vehicles a little preferred: they're the big threat).
func _pick_target() -> Node:
	var best = null
	var bs := 1e9
	for id in battle.units:
		var u = battle.units[id]
		if not is_instance_valid(u) or u == self or int(u.team) == team or not _valid(u):
			continue
		if not battle.terrain.in_battle_area(u.global_position):
			continue
		var d: float = u.global_position.distance_to(global_position)
		if d > 900.0:
			continue
		if u.air:
			# jets are too fast and high to chase; ground monsters only bother with helicopters low enough to swat
			if u.is_vehicle and str(u.data.get("kind", "")) == "jet":
				continue
			var agl: float = u.global_position.y - battle.terrain.height_at(u.global_position.x, u.global_position.z)
			if not flyer and (kind == "worm" or agl > 35.0):
				continue
		var s := d * (0.8 if u.is_vehicle else 1.0)
		if u == target:
			s *= 0.7                                # don't flip-flop between targets
		if s < bs:
			bs = s
			best = u
	return best


func _goal() -> Vector3:
	if _valid(target):
		return target.global_position
	# nobody to chase: stomp towards Blue's base, but stop short of it (people spawn there)
	var b: Vector3 = battle.terrain.bases[1 - team]
	var to := global_position - b
	to.y = 0.0
	if to.length() < PERCH_GAP:
		return global_position
	return b + to.normalized() * (PERCH_GAP - 20.0)


func _flat_to(p: Vector3) -> Vector3:
	var d := p - global_position
	d.y = 0.0
	return d


func _facing_angle(p: Vector3) -> float:
	var d := _flat_to(p)
	if d.length() < 0.5:
		return 0.0
	var f := -global_basis.z
	f.y = 0.0
	return f.normalized().angle_to(d.normalized())


func _think_ground() -> void:
	if action != "":
		return
	var goal := _goal()
	var to := _flat_to(goal)
	var d := to.length()
	if d > 1.0:
		_yaw_want = atan2(-to.x, -to.z)
	var has_t := _valid(target)
	if has_t:
		var a := _choose_attack(d, _facing_angle(goal))
		if a != "":
			_start(a, target.global_position)
			return
	var keep := 16.0 if has_t else 2.0
	_move_speed = 0.0
	if d > keep:
		_move_speed = float(info["run"]) if d > 220.0 else float(info["walk"])
		_move_speed *= 1.0 + rage * 0.2


## Which attack fits now (by distance and facing, ready again, a little luck). "" = none, keep walking.
func _choose_attack(d: float, ang: float) -> String:
	var cands := []
	var atk: Dictionary = info["attacks"]
	for a in atk:
		if a == "burst":
			continue
		if float(_cds.get(a, 0.0)) > 0.0:
			continue
		var rg: Array = atk[a]["range"]
		if d < float(rg[0]) or d > float(rg[1]):
			continue
		var w := 1.0
		match a:
			"roar":
				w = 0.15 if d > 100.0 else 0.0
			"tail":
				if ang < deg_to_rad(70.0):
					continue
				w = 3.0
			"breath":
				if ang > deg_to_rad(30.0):
					continue
				w = 2.0
			"swat", "pound", "stomp", "slam":
				if ang > deg_to_rad(45.0):
					continue
				w = 2.0
			"quake":
				w = 1.2
			"leap":
				w = 0.9
			"throw", "spit", "fireball":
				if ang > deg_to_rad(40.0):
					continue
				w = 1.5
			"dive":
				w = 1.4
			"gust":
				w = 1.6
			"dust":
				w = 1.0
		if w > 0.0:
			cands.append([a, w])
	if cands.is_empty():
		return ""
	var total := 0.0
	for c in cands:
		total += float(c[1])
	var r := _rng.randf() * total
	for c in cands:
		r -= float(c[1])
		if r <= 0.0:
			return str(c[0])
	return str(cands[-1][0])


func _think_moth() -> void:
	if action != "":
		return
	if resting:
		_move_speed = 0.0
		if _phase_t >= float(info.get("rest_time", 14.0)):
			_start_plain("takeoff", 3.0)
		return
	if _rest_clock <= 0.0:
		_rest_clock = float(info.get("rest_every", 55.0))
		_start_plain("land", 3.0)
		return
	var goal := _goal()
	var d := _flat_to(goal).length()
	if _valid(target):
		var a := _choose_attack(d, 0.0)
		if a != "":
			_start(a, target.global_position)
			return
	# circle round the target, a wide lazy orbit
	_orbit += 0.2 * 0.18
	var c := goal + Vector3(cos(_orbit), 0.0, sin(_orbit)) * (140.0 if _valid(target) else 30.0)
	var to := _flat_to(c)
	if to.length() > 1.0:
		_yaw_want = atan2(-to.x, -to.z)
	_move_speed = float(info["run"]) * (1.0 + rage * 0.2) if to.length() > 8.0 else 4.0


func _think_worm() -> void:
	if action != "":
		return
	if under:
		var goal := _goal()
		var to := _flat_to(goal)
		if to.length() > 1.0:
			_yaw_want = atan2(-to.x, -to.z)
		_move_speed = float(info["walk"]) * (1.0 + rage * 0.2)
		var ready := _phase_t >= float(info.get("under_time", 9.0)) * 0.5
		if _valid(target) and ready and _flat_to(target.global_position).length() < 70.0:
			_start("burst", target.global_position)
		return
	_move_speed = 0.0
	if _valid(target):
		var to := _flat_to(target.global_position)
		_yaw_want = atan2(-to.x, -to.z)
	if _phase_t >= float(info.get("up_time", 16.0)):
		_start_plain("dig", 1.8)
		return
	if _valid(target):
		var a := _choose_attack(_flat_to(target.global_position).length(), _facing_angle(target.global_position))
		if a != "":
			_start(a, target.global_position)


# ---------------------------------------------------------------- attacks (host)
func _start(a: String, at: Vector3) -> void:
	var atk: Dictionary = info["attacks"].get(a, {})
	action = a
	act_t = 0.0
	_fired = false
	act_point = at
	act_wind = float(atk.get("wind", 1.0)) / (1.0 + rage * 0.25)
	act_len = act_wind + float(RECOVER.get(a, 1.0))
	match a:
		"breath":
			act_len += float(atk.get("time", 3.0))
			_breath_dir = (at + Vector3.UP * 1.5 - _mouth_pos()).normalized()
		"dust":
			act_len += 0.5
		"leap":
			_leap_from = global_position
			act_point = _safe_landing(at)        # never out of the battle area or into deep water
			var dist := _flat_to(act_point).length()
			act_len = act_wind + clampf(dist / 55.0, 1.2, 2.6) + 1.0
		"dive":
			_dive_from = global_position
			act_len = act_wind + 2.2 + 1.0
		"burst":
			act_point = Vector3(at.x, battle.terrain.height_at(at.x, at.z), at.z)
			if battle.radio and battle.radio.has_method("on_monster"):
				battle.radio.on_monster(self, "burst")
	_cds[a] = float(atk.get("cd", 5.0)) * (1.0 - rage * 0.2)
	_move_speed = 0.0
	if a == "roar" and battle.radio and battle.radio.has_method("on_monster"):
		battle.radio.on_monster(self, "roar")


## A movement-only action (moth landing or taking off, worm digging in).
func _start_plain(a: String, length: float) -> void:
	action = a
	act_t = 0.0
	_fired = true
	act_wind = length
	act_len = length
	_move_speed = 0.0
	if (a == "land" or a == "dig") and battle.radio and battle.radio.has_method("on_monster"):
		battle.radio.on_monster(self, a)


func _act(dt: float) -> void:
	if action == "":
		return
	var before := act_t
	act_t += dt
	var atk: Dictionary = info["attacks"].get(action, {})
	# keep aiming at a target that moves during the wind-up (not for the ground-shaking ones: those you dodge)
	if act_t < act_wind and _valid(target) and action in ["throw", "spit", "breath", "dive", "fireball"]:
		act_point = act_point.lerp(target.global_position, minf(1.0, dt * 1.5))
	if action in ["swat", "pound", "stomp", "slam", "breath", "throw", "spit", "tail", "fireball"] and _valid(target) and act_t < act_wind * 0.6:
		var to := _flat_to(target.global_position)
		if to.length() > 1.0 and action != "tail":
			_yaw_want = atan2(-to.x, -to.z)
	match action:
		"leap":
			_leap_step()
		"dive":
			_dive_step()
		"burst":
			# swims to the spot during the warning, comes up at the hit
			if act_t < act_wind:
				var to := _flat_to(act_point)
				var need := maxf(0.2, act_wind - act_t)
				global_position += to / need * dt * 0.9
				rise = 0.0
			else:
				under = false
				rise = clampf((act_t - act_wind) / 0.5, 0.0, 1.0)
		"dig":
			rise = clampf(1.0 - act_t / act_len, 0.0, 1.0)
			if act_t >= act_len:
				under = true
				rise = 0.0
				_phase_t = 0.0
		"land":
			fly_h = lerpf(FLY_H, 0.0, smoothstep(0.0, 1.0, act_t / act_len))
			if act_t >= act_len:
				resting = true
				air = false
				_phase_t = 0.0
		"takeoff":
			resting = false
			air = true
			fly_h = lerpf(0.0, FLY_H, smoothstep(0.0, 1.0, act_t / act_len))
		"breath":
			if act_t >= act_wind and act_t < act_len - float(RECOVER["breath"]):
				_breath_tick(dt, atk)
	if not _fired and before < act_wind and act_t >= act_wind and action != "leap" and action != "dive":
		_fired = true
		_hit(action, atk)
	if act_t >= act_len:
		if action == "burst":
			_phase_t = 0.0
		action = ""
		air = flyer and not resting
		if kind == "worm":
			rise = 0.0 if under else 1.0


## Where a leap aimed at `at` may land: pulled back towards the monster until it's inside the battle area and out of
## deep water (or right where it stands).
func _safe_landing(at: Vector3) -> Vector3:
	var t: Node = battle.terrain
	var from := global_position
	for k in 11:
		var q: Vector3 = at.lerp(from, k / 10.0)
		if t.in_battle_area(q) and t.water_depth(q.x, q.z) < 2.0:
			return Vector3(q.x, t.height_at(q.x, q.z), q.z)
	return from


func _leap_step() -> void:
	if act_t < act_wind:
		return
	var flight := act_len - act_wind - 1.0
	var t := clampf((act_t - act_wind) / flight, 0.0, 1.0)
	var p := _leap_from.lerp(act_point, t)
	var gy: float = battle.terrain.height_at(p.x, p.z)
	p.y = gy + sin(t * PI) * 28.0
	global_position = p
	air = t < 1.0
	if t >= 1.0 and not _fired:
		_fired = true
		global_position.y = gy
		_hit("leap", info["attacks"]["leap"])


func _dive_step() -> void:
	if act_t < act_wind:
		return
	var t := clampf((act_t - act_wind) / 2.2, 0.0, 1.0)
	var dir := _flat_to(act_point)
	var through := act_point + (dir.normalized() if dir.length() > 1.0 else -global_basis.z) * 120.0
	var p: Vector3
	if t < 0.5:
		p = _dive_from.lerp(act_point, t * 2.0)
	else:
		p = act_point.lerp(through, (t - 0.5) * 2.0)
	var gy: float = battle.terrain.height_at(p.x, p.z)
	fly_h = lerpf(FLY_H, 9.0, sin(t * PI))
	global_position = Vector3(p.x, gy + fly_h, p.z)
	if t >= 0.5 and not _fired:
		_fired = true
		_hit("dive", info["attacks"]["dive"])
	if t >= 1.0:
		fly_h = FLY_H


func _fwd() -> Vector3:
	var f := -global_basis.z
	f.y = 0.0
	return f.normalized()


func _ground(p: Vector3) -> Vector3:
	return Vector3(p.x, battle.terrain.height_at(p.x, p.z), p.z)


## Where an attack lands (shared by the host's damage and everybody's effects).
func _hit_center(a: String) -> Vector3:
	var f := _fwd() * size_k
	match a:
		"swat": return _ground(global_position + f * 14.0)
		"pound": return _ground(global_position + f * 10.0)
		"stomp": return _ground(global_position + f * 7.0)
		"slam": return _ground(global_position + f * (14.0 if kind == "golem" else 24.0))
		"tail": return _ground(global_position - f * 20.0)
		"quake", "leap": return _ground(global_position)
		"dive": return _ground(global_position)
		"gust", "burst", "dust": return _ground(act_point)
	return _ground(global_position)


func _hit(a: String, atk: Dictionary) -> void:
	var wid := str(atk.get("wid", "m_fist"))
	match a:
		"throw":
			_throw("m_boulder")
		"spit":
			_throw("m_spit")
		"fireball":
			_throw("m_fireball")
		"dust":
			clouds.append({"p": _hit_center(a), "t": float(atk.get("time", 10.0)), "r": float(atk.get("r", 38.0)), "tick": 0.0})
		"roar", "dig", "land", "takeoff":
			pass
		"slam":
			if kind == "worm":
				_line_hit(global_position, _fwd(), 45.0 * size_k, float(atk["r"]), float(atk["dmg"]), float(atk["push"]), wid)
			else:
				_area(_hit_center(a), float(atk["r"]), float(atk["dmg"]), float(atk["push"]), wid, a)
		_:
			if atk.has("dmg"):
				_area(_hit_center(a), float(atk["r"]), float(atk["dmg"]), float(atk["push"]), wid, a)


## Damage and throw everything (not its own side) within r of c. Ground attacks miss what flies high.
func _area(c: Vector3, r: float, dmg: float, push: float, wid: String, a: String) -> void:
	var reach_up := 60.0 if a in ["gust", "dive"] else 18.0 * size_k
	for u in battle.units_near(c, r + 12.0):
		if u == self or not u.alive or int(u.team) == team or u.get("is_monster") == true:
			continue
		var p: Vector3 = u.global_position
		if p.y - c.y > reach_up:
			continue
		var d := Vector2(p.x - c.x, p.z - c.z).length()
		if d > r:
			continue
		var f := 0.35 + 0.65 * (1.0 - d / r)
		_hurt(u, dmg * f, wid, c)
		var away := Vector3(p.x - c.x, 0.0, p.z - c.z)
		_knock(u, away.normalized() if away.length() > 0.5 else _fwd(), push * f)


func _line_hit(from: Vector3, dir: Vector3, length: float, r: float, dmg: float, push: float, wid: String) -> void:
	for u in battle.units_near(from + dir * length * 0.5, length * 0.5 + r + 8.0):
		if u == self or not u.alive or int(u.team) == team or u.get("is_monster") == true:
			continue
		var p: Vector3 = u.global_position
		var rel := Vector3(p.x - from.x, 0.0, p.z - from.z)
		var along := clampf(rel.dot(dir), 0.0, length)
		var d := (rel - dir * along).length()
		if d > r or p.y - from.y > 20.0:
			continue
		_hurt(u, dmg * (0.5 + 0.5 * (1.0 - d / r)), wid, from + dir * along)
		_knock(u, dir, push)


func _hurt(u: Node, amount: float, wid: String, from: Vector3) -> void:
	u.set_meta("last_shot", [from + Vector3.UP * 3.0, u.global_position, wid, battle.clock])
	u.take_damage(amount, uid, wid, "monster")


## Throw a vehicle (a shove and a little spin) or a soldier.
func _knock(u: Node, dir: Vector3, push: float) -> void:
	if push <= 0.0:
		return
	if u is RigidBody3D:
		var rb := u as RigidBody3D
		if rb.freeze or not u.alive:
			return
		var light := clampf(30000.0 / maxf(rb.mass, 1000.0), 0.4, 1.6)      # jeeps fly further than tanks
		rb.apply_central_impulse((dir * push + Vector3.UP * push * 0.45) * rb.mass * light * 0.6)
		rb.apply_torque_impulse(dir.cross(Vector3.UP) * -push * rb.mass * light * 0.25)
	else:
		u.nudge(dir * push + Vector3.UP * push * 0.4)


func _breath_tick(dt: float, atk: Dictionary) -> void:
	# the flame sweeps slowly after its target
	if _valid(target):
		var want: Vector3 = (target.global_position + Vector3.UP * 1.5 - _mouth_pos()).normalized()
		_breath_dir = _breath_dir.slerp(want, minf(1.0, dt * 0.8)).normalized()
	_tick_t -= dt
	if _tick_t > 0.0:
		return
	_tick_t = 0.1
	var m := _mouth_pos()
	var reach: float = atk["range"][1]
	var cone := deg_to_rad(float(atk.get("cone", 22.0)))
	for u in battle.units_near(m + _breath_dir * reach * 0.5, reach * 0.5 + 10.0):
		if u == self or not u.alive or int(u.team) == team or u.get("is_monster") == true:
			continue
		var to: Vector3 = u.global_position + Vector3.UP * 1.2 - m
		var d := to.length()
		if d > reach or _breath_dir.angle_to(to) > cone:
			continue
		_hurt(u, float(atk.get("dps", 400.0)) * 0.1 * (1.0 - d / reach * 0.4), "m_fire", m)


func _mouth_pos() -> Vector3:
	return _mouth.global_position if _mouth else _top() - global_basis.z * 4.0


func _throw(wid: String) -> void:
	var from: Vector3 = (_hand.global_position if _hand and wid == "m_boulder" else _mouth_pos())
	var tp := act_point
	if _valid(target):
		var tv: Vector3 = target.linear_velocity if "linear_velocity" in target else Vector3.ZERO
		var t_guess := clampf(from.distance_to(target.global_position) / 60.0, 1.0, 5.0)
		tp = target.global_position + tv * t_guess * 0.8
	var miss := 3.0 + from.distance_to(tp) * 0.02 * (1.0 - rage * 0.3)
	tp += Vector3(_rng.randf_range(-miss, miss), 0.0, _rng.randf_range(-miss, miss))
	var to := tp - from
	var flat := Vector3(to.x, 0.0, to.z)
	var t := clampf(flat.length() / 60.0, 1.0, 5.0)
	var vel := flat / t + Vector3.UP * (to.y / t + 0.5 * G * t)
	var p := {"pos": from, "vel": vel, "wid": wid, "owner": uid, "team": team, "target": 0}
	battle.ballistics.spawn(p, true)
	battle.net_shot(p, -1, 0)


## The moth's glowing dust clouds hurt whoever stands in them (host), and everybody sees them.
func _clouds(dt: float) -> void:
	for i in range(clouds.size() - 1, -1, -1):
		var c: Dictionary = clouds[i]
		c["t"] = float(c["t"]) - dt
		c["tick"] = float(c["tick"]) - dt
		if float(c["t"]) <= 0.0:
			clouds.remove_at(i)
			continue
		if float(c["tick"]) > 0.0:
			continue
		c["tick"] = 0.25
		var dps := float(info["attacks"]["dust"].get("dps", 70.0))
		for u in battle.units_near(c["p"], float(c["r"]) + 4.0):
			if u == self or not u.alive or int(u.team) == team or u.get("is_monster") == true:
				continue
			if (u.global_position.y - (c["p"] as Vector3).y) > 25.0:
				continue
			_hurt(u, dps * 0.25 * (1.0 if not u.is_vehicle else 0.5), "m_dust", c["p"])


# ---------------------------------------------------------------- moving (host)
func _move(dt: float) -> void:
	if action in ["leap", "dive"]:
		_after_move(dt)
		return
	var turn := float(TURN.get(kind, 1.0)) * (1.0 + rage * 0.2)
	if action == "" or act_t < act_wind * 0.6:
		rotation.y = rotate_toward(rotation.y, _yaw_want, turn * dt)
	var sp := _move_speed if action == "" else 0.0
	if resting or (kind == "worm" and not under):
		sp = 0.0
	var f := _fwd()
	# slow down while turning hard
	var diff := absf(angle_difference(rotation.y, _yaw_want))
	sp *= clampf(1.2 - diff, 0.2, 1.0)
	var next := global_position + f * sp * dt
	if sp > 0.0 and not flyer:
		if not battle.terrain.in_battle_area(next):
			var c := _flat_to(Vector3.ZERO)
			_yaw_want = atan2(-c.x, -c.z)
			# already outside (a shove, a leap): let it walk back in, never stand frozen out there
			if battle.terrain.in_battle_area(global_position) or Vector2(next.x, next.z).length() >= Vector2(global_position.x, global_position.z).length():
				sp = 0.0
		elif battle.terrain.water_depth(next.x, next.z) > (1.5 if kind == "worm" else 4.0):
			# don't walk into deep water: go round
			_detour_t = 2.5
			sp *= 0.2
	if _detour_t > 0.0:
		_detour_t -= dt
		_yaw_want += dt * 0.9
	next = global_position + f * sp * dt
	var gy: float = battle.terrain.height_at(next.x, next.z)
	if flyer:
		var want_h := fly_h
		next.y = move_toward(global_position.y, gy + want_h, (14.0 if action in ["land", "takeoff"] else 30.0) * dt)
		if action in ["land", "takeoff"]:
			next.y = gy + fly_h
	else:
		next.y = gy
	global_position = next
	_after_move(dt)
	speed = sp


func _after_move(dt: float) -> void:
	if dt > 0.0:
		linear_velocity = linear_velocity.lerp((global_position - _prev_pos) / dt, minf(1.0, dt * 10.0))
	_prev_pos = global_position
	speed = Vector2(linear_velocity.x, linear_velocity.z).length()


var _prev_pos := Vector3.ZERO


# ---------------------------------------------------------------- what everybody sees and hears
func _animate(dt: float) -> void:
	var M = _models()
	_anim["speed"] = speed / size_k          # the walk cycle was made for the model's built size
	_anim["turn"] = 0.0
	_anim["action"] = action if action in ACTIONS and not action in ["dig", "land", "takeoff", "burst", "fireball"] else ""
	if action == "fireball":
		_anim["action"] = "breath"
	_anim["t"] = act_t
	_anim["wind"] = act_wind
	_anim["length"] = act_len
	_anim["air"] = air or (action == "leap" and act_t >= act_wind)
	_anim["rest"] = resting or (action == "land" and act_t > act_len * 0.7)
	_anim["flap"] = 0.0 if resting else (1.0 if action in ["gust", "takeoff"] else 0.6)
	_anim["rise"] = rise
	_anim["rage"] = rage
	_anim["hurt"] = hurt_t
	_anim["dead"] = not alive
	_anim["dead_t"] = dead_t
	_anim["look"] = target.global_position if _valid(target) else global_position - global_basis.z * 50.0
	if M == null or not _real_model or not M.has_method("animate"):
		_placeholder_anim()
		return
	var ev: Array = M.animate(model, _anim, dt)
	for e in ev:
		match str(e):
			"step":
				_snd("monster_step", global_position, -2.0)
				battle.shake_at(global_position, 1.6 if kind != "ape" else 1.0)
				if battle.fx and not flyer:
					battle.fx.impact(global_position + _fwd().rotated(Vector3.UP, _rng.randf_range(-1.5, 1.5)) * 5.0 * size_k, Vector3.UP,
						battle.terrain.surface_at(global_position), 1.8)


func _placeholder_anim() -> void:
	if model == null:
		return
	model.visible = not (kind == "worm" and rise <= 0.01)
	if kind == "worm":
		model.position.y = (rise - 1.0) * float(info["height"])
	if not alive:
		model.rotation.z = lerpf(model.rotation.z, PI / 2.0 if kind != "moth" else 0.0, 0.03)


func _visuals(dt: float) -> void:
	var fx = battle.fx
	if action != _last_action:
		_last_action = action
		_hit_seen = false
		_on_action_start(action)
	if action != "" and not _hit_seen and act_t >= act_wind and action not in ["dig", "land", "takeoff"]:
		_hit_seen = true
		_on_action_hit(action)
	if not alive:
		return
	# fire breath
	if action == "breath" and act_t >= act_wind and act_t < act_len - float(RECOVER["breath"]):
		var dir := _breath_dir
		if remote:
			dir = (act_point + Vector3.UP * 1.5 - _mouth_pos()).normalized()
		if fx and fx.has_method("monster_fire"):
			fx.monster_fire(_mouth_pos(), dir, float(info["attacks"]["breath"]["range"][1]))
		_loop("fire%d" % uid, "fire_breath", _mouth_pos())
	# the worm swimming under the sand, and the ground shaking where it's about to come up
	if kind == "worm":
		if under and speed > 1.0 and action != "burst":
			if fx and fx.has_method("sand_trail"):
				fx.sand_trail(global_position, 1.0)
			_loop("burrow%d" % uid, "burrow_rumble", global_position)
		if action == "burst" and act_t < act_wind:
			_shake_t -= dt
			if _shake_t <= 0.0:
				_shake_t = 0.25
				if fx and fx.has_method("shake_ring"):
					fx.shake_ring(act_point, float(info["attacks"]["burst"]["r"]))
				battle.shake_at(act_point, 0.8)
			_loop("burrow%d" % uid, "burrow_rumble", global_position)
	# the moth's wing beats
	if flyer and not resting:
		_wing_t -= dt
		if _wing_t <= 0.0:
			_wing_t = 0.8 if action == "gust" else 1.15
			_snd("wing_beat", global_position, -3.0)


func _on_action_start(a: String) -> void:
	match a:
		"roar":
			_snd("roar_" + kind, _top(), 6.0)
			battle.shake_at(global_position, 1.2)
		"burst":
			_snd("shake_warning", act_point, 2.0)
		"dig":
			_snd("monster_emerge", global_position, -2.0)
		"swat", "tail", "dive":
			_snd("monster_whoosh", _top(), 2.0)
		"throw":
			_snd("rock_throw", _top(), 0.0)


func _on_action_hit(a: String) -> void:
	var fx = battle.fx
	var atk: Dictionary = info["attacks"].get(a, {})
	var c := _hit_center(a)
	var surf: String = battle.terrain.surface_at(c)
	match a:
		"swat", "pound", "stomp", "slam", "quake", "tail", "leap", "gust", "dive":
			var r := float(atk.get("r", 20.0))
			if fx and fx.has_method("shockwave"):
				fx.shockwave(c, r, surf)
			_snd("monster_slam" if a != "gust" else "wing_beat", c, 4.0)
			battle.shake_at(c, clampf(r / 6.0, 2.0, 7.0))
		"burst":
			if fx:
				fx.explosion(act_point, Vector3.UP, 4.5, "he", surf)
				if fx.has_method("shockwave"):
					fx.shockwave(act_point, float(atk.get("r", 18.0)), surf)
			_snd("monster_emerge", act_point, 6.0)
			battle.shake_at(act_point, 6.0)
		"dust":
			if fx and fx.has_method("glow_dust"):
				fx.glow_dust(c, float(atk.get("r", 38.0)), float(atk.get("time", 10.0)))
			_snd("dust_cloud", c, 2.0)
		"spit":
			_snd("spit", _mouth_pos(), 2.0)
		"fireball":
			_snd("roar_lizard", _mouth_pos(), -6.0)
			if battle.fx and battle.fx.has_method("monster_fire"):
				battle.fx.monster_fire(_mouth_pos(), (act_point - _mouth_pos()).normalized(), 25.0)
		"breath":
			_snd("roar_" + kind, _top(), -2.0)


static var _sound_names := {}


func _snd(nm: String, p: Vector3, vol: float = 0.0) -> void:
	if _sound_names.is_empty() and Sfx.has_method("names"):
		for n in Sfx.names():
			_sound_names[str(n)] = true
	if nm == "roar_billy":
		Sfx.play3d("goat_baah", p, vol + 10.0, 0.5)     # the Ram King: a real goat's BAAAH, deep and huge
		Sfx.play3d("goat_horn", p, vol, 0.8)
		return
	if _sound_names.has(nm):
		Sfx.play3d(nm, p, vol, (0.92 if kind == "golem" else 1.0))


func _loop(key: String, nm: String, p: Vector3) -> void:
	if Sfx.has_method("loop3d"):
		if _sound_names.is_empty() and Sfx.has_method("names"):
			for n in Sfx.names():
				_sound_names[str(n)] = true
		if _sound_names.has(nm):
			Sfx.loop3d(key, nm, p, 2.0)


# ---------------------------------------------------------------- Wi-Fi
const SNAP_BYTES := 39


func pack(b: StreamPeerBuffer) -> void:
	var p := global_position
	b.put_float(p.x)
	b.put_float(p.y)
	b.put_float(p.z)
	b.put_half(wrapf(rotation.y, -PI, PI))
	b.put_u16(int(clampf(hp / max_hp, 0.0, 1.0) * 65535.0))
	b.put_u8(maxi(0, ACTIONS.find(action)))
	b.put_half(clampf(act_t, 0.0, 60.0))
	b.put_half(clampf(act_wind, 0.0, 60.0))
	b.put_half(clampf(act_len, 0.0, 60.0))
	b.put_u8((0 if alive else 1) | (2 if air else 0) | (4 if resting else 0) | (8 if under else 0) | (16 if rage > 0.5 else 0) | (32 if hurt_t < 0.25 else 0))
	b.put_u8(int(clampf(rise, 0.0, 1.0) * 255.0))
	b.put_float(act_point.x)
	b.put_float(act_point.y)
	b.put_float(act_point.z)
	b.put_half(clampf(speed, 0.0, 200.0))


func unpack(b: StreamPeerBuffer, t: float) -> bool:
	var p := Vector3(b.get_float(), b.get_float(), b.get_float())
	var yaw := b.get_half()
	var h := b.get_u16()
	var ac := b.get_u8()
	var at := b.get_half()
	var aw := b.get_half()
	var al := b.get_half()
	var f := b.get_u8()
	var ri := b.get_u8()
	var ap := Vector3(b.get_float(), b.get_float(), b.get_float())
	var sp := b.get_half()
	if not p.is_finite() or not ap.is_finite() or not is_finite(yaw) or not is_finite(at) or not is_finite(aw) or not is_finite(al) or not is_finite(sp) or p.length() > 50000.0:
		return false
	_snaps.append([t, p, yaw])
	if _snaps.size() > 8:
		_snaps.pop_front()
	hp = float(h) / 65535.0 * max_hp
	var na: String = ACTIONS[ac] if ac < ACTIONS.size() else ""
	if na != action or absf(at - act_t) > 0.35:
		act_t = at
	action = na
	act_wind = maxf(0.01, aw)
	act_len = maxf(act_wind, al)
	air = (f & 2) != 0
	resting = (f & 4) != 0
	under = (f & 8) != 0
	rage = 1.0 if (f & 16) != 0 else 0.0
	if (f & 32) != 0:
		hurt_t = 0.0
	rise = float(ri) / 255.0
	act_point = ap
	speed = sp
	if (f & 1) != 0 and alive:
		wreck(false)
	return true


func _remote_step(dt: float) -> void:
	if action != "":
		act_t += dt
	if not alive:
		dead_t += dt
	if _snaps.is_empty():
		return
	var rt: float = battle.render_time()
	var a: Array = _snaps[0]
	var b: Array = _snaps[0]
	if rt >= float(_snaps[-1][0]):
		a = _snaps[maxi(0, _snaps.size() - 2)]      # later than the newest: carry on along the last step only, briefly
		b = _snaps[-1]
	for i in range(_snaps.size() - 1):
		if float(_snaps[i][0]) <= rt and float(_snaps[i + 1][0]) >= rt:
			a = _snaps[i]
			b = _snaps[i + 1]
			break
	var span := maxf(0.0001, float(b[0]) - float(a[0]))
	var t := clampf((rt - float(a[0])) / span, 0.0, 1.2)
	var np: Vector3 = (a[1] as Vector3).lerp(b[1], t)
	if dt > 0.0:
		linear_velocity = (np - global_position) / dt
	global_position = np
	rotation.y = lerp_angle(float(a[2]), float(b[2]), minf(t, 1.0))
	if action == "dust" and not _hit_seen and act_t >= act_wind:
		clouds.append({"p": _hit_center("dust"), "t": float(info["attacks"]["dust"].get("time", 10.0)), "r": float(info["attacks"]["dust"].get("r", 38.0)), "tick": 99.0})
	for i in range(clouds.size() - 1, -1, -1):
		clouds[i]["t"] = float(clouds[i]["t"]) - dt
		if float(clouds[i]["t"]) <= 0.0:
			clouds.remove_at(i)
