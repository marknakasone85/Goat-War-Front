extends RigidBody3D
## Every vehicle: tanks, armoured cars and jeeps (ground), helicopters (heli) and jets (jet).
##
## Ground vehicles ride on a spring for every road wheel (a ray down from each wheel), so they tilt and
## bounce over the ground; tracks skid-steer, wheels steer like a car; mud slows them and makes them slide,
## deep water floods engines that can't swim. Helicopters hover and turn towards where you look; jets
## fly towards where you aim. Turrets turn at their real speed and the gun lifts for the range, so shells
## land where the crosshair is, if the turret has caught up.
##
## Wi-Fi friends see a "remote" copy (frozen body moved by the host's snapshots).

const GD := preload("res://scripts/data/game_data.gd")
const Arms := preload("res://scripts/battle/arms.gd")
const GoatProps := preload("res://scripts/battle/goat_props.gd")
const MODELS_PATH := "res://scripts/battle/models.gd"
const G := 9.8

var battle: Node
var uid := 0
var team := 0
var kind := "mbt"
var cls := "assault"            # the driver's soldier class (who climbs out)
var data: Dictionary = {}
var air := false
var is_vehicle := true
var hp := 100.0
var max_hp := 100.0
var alive := true
var remote := false
var owner_peer := 0             # 0 = a bot, otherwise the person driving (1 = the host)
var pname := ""
var bot = null
var empty := false              # nobody inside (someone got out)
var ctl := {"move": Vector2.ZERO, "up": 0.0, "aim": Vector3.ZERO, "fire": false, "slot": 0, "flares": false, "boom": false}
var weapons: Array = []
var slot := 0
var upg := {"armor": 0, "engine": 0, "guns": 0}
var model: Node3D
var turret: Node3D
var gun: Node3D
var turret_cs: CollisionShape3D
var wheel_offsets: Array = []
var grounded := 0.0
var speed := 0.0
var last_attacker := 0
var lock_target := 0
var lock_t := 0.0
var flare_t := 0.0
var flare_cd := 0.0
var oob_t := 0.0
var wreck_t := 0.0
var spawn_safe := 10.0          # protected after spawning until it leaves its base, fires, or 10 s pass (jets 4 s)
var abandoned_t := 0.0
var jet_speed := 0.0
var jet_set := 0.0
var rotor := 0.0
var missile_warn := 0.0         # >0 while a missile is chasing this vehicle (shown to its driver)
var boom_t := 0.0               # how long B has been held for a last stand (see can_last_stand)
var _ram_seen := {}             # other vehicle's uid -> when we last rammed it (one crash, one bill)
var _jet_last := Vector3.INF    # jets: where it was last frame, and how long it has been stuck (see _jet)
var _jet_blocked := 0.0

var _wheel_hits: Array = []     # last contact point (or null) per wheel
var _track_d := [0.0, 0.0]
var _prev_vel := Vector3.ZERO
var _engine_snd: AudioStreamPlayer3D
var _spray: Array = []
var _exhaust = null
var _wake = null
var _q := PhysicsRayQueryParameters3D.new()
var _snaps: Array = []          # remote: [time, pos, quat, yaw, pitch]
var _tree_t := 0.0
var _runover_t := 0.0
var _anim := {}


func setup(b: Node, id: int, tm: int, k: String, driver_class: String, upgrades: Dictionary, is_remote: bool, camo: String) -> void:
	battle = b
	uid = id
	team = tm
	kind = k
	cls = driver_class
	data = GD.vehicle(k)
	upg = upgrades
	remote = is_remote
	air = str(data["kind"]) != "ground"
	max_hp = float(data["hp"]) * (1.0 + 0.12 * int(upg.get("armor", 0)))
	hp = max_hp
	mass = float(data["mass"])
	collision_layer = 2
	collision_mask = 1 | 2 | 8
	can_sleep = false
	# no engine-wide drag: rolling resistance and the flight controllers are modelled in code
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 1.2 if not air else 2.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	var box: Vector3 = data["box"]
	center_of_mass = Vector3(0, float(data["box_y"]) * (0.55 if not air else 1.0), 0)
	if air:
		continuous_cd = true
	if not remote:
		# crashes: aircraft into anything, and any vehicle into an enemy vehicle (ramming)
		contact_monitor = true
		max_contacts_reported = 6
		body_entered.connect(_on_body_entered)
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box
	cs.shape = shape
	cs.position = Vector3(0, float(data["box_y"]), 0)
	add_child(cs)
	if data.has("turret_box"):
		turret_cs = CollisionShape3D.new()
		var ts := BoxShape3D.new()
		ts.size = data["turret_box"]
		turret_cs.shape = ts
		var tp: Vector3 = data["turret_pos"]
		turret_cs.position = Vector3(tp.x, float(data["turret_y"]), tp.z)
		add_child(turret_cs)
	model = _build_model(camo)
	add_child(model)
	if battle.get("goat_war") and team == int(battle.goats_team) and str(data["kind"]) == "ground":
		# Goat War Front: the Horde welds horns on the nose and flies its flag
		model.add_child(GoatProps.vehicle_decor(kind, data))
	set_render_layer(model, 2)     # track marks and scorches don't paint on vehicles
	turret = model.get_node_or_null("Turret")
	gun = turret.get_node_or_null("Gun") if turret else null
	weapons = Arms.make_states(data["weapons"], model, upg)
	for s in weapons:
		var ms: Array = s["muzzles"]
		s["fixed"] = ms.is_empty() or gun == null or not gun.is_ancestor_of(ms[0])
		# a "gun" that can't turn or lift is fixed too (the scout helicopter's pods: it never dipped its nose to aim them,
		# so its rockets flew a kilometre over the target; 2.1.1)
		var el: Array = data.get("elev", [0.0, 1.0])
		if float(data.get("turret_speed", 1.0)) <= 0.0 and float(el[0]) == float(el[1]):
			s["fixed"] = true
	var wl: Array = data.get("wheels", [])
	wheel_offsets.resize(wl.size())
	wheel_offsets.fill(0.0)
	_wheel_hits.resize(wl.size())
	_q.collision_mask = 1    # wheels ride on the ground, rocks and buildings (trees are pushed over or block the hull)
	if remote:
		freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		freeze = true
	if str(data["kind"]) == "jet":
		spawn_safe = 4.0
		gravity_scale = 0.0
		jet_speed = float(data["cruise"])
		jet_set = jet_speed
		linear_velocity = -global_basis.z * jet_speed
	_make_sounds_and_fx()


func _build_model(camo: String) -> Node3D:
	var M = _models_script()
	if M:
		if M.has_method("build_vehicle"):
			var m: Node3D = M.build_vehicle(kind, team, camo)
			if m:
				m.name = "Model"
				return m
	# a plain stand-in until the real models exist
	var root := Node3D.new()
	root.name = "Model"
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = data["box"]
	mi.mesh = bm
	mi.position.y = float(data["box_y"])
	var mat := StandardMaterial3D.new()
	mat.albedo_color = GD.TEAM_COLORS[team].darkened(0.4)
	mi.material_override = mat
	root.add_child(mi)
	if data.has("turret_pos"):
		var t := Node3D.new()
		t.name = "Turret"
		t.position = data["turret_pos"]
		root.add_child(t)
		var g := Node3D.new()
		g.name = "Gun"
		g.position = data["gun_pos"]
		t.add_child(g)
		var barrel := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.1
		cm.bottom_radius = 0.12
		cm.height = float(data.get("gun_len", 3.0))
		barrel.mesh = cm
		barrel.rotation.x = -PI / 2.0
		barrel.position.z = -cm.height * 0.5
		barrel.material_override = mat
		g.add_child(barrel)
		for i in range(data["weapons"].size()):
			var mz := Marker3D.new()
			mz.name = "Muzzle%d" % (i + 1)
			mz.position = Vector3(0, 0, -cm.height)
			g.add_child(mz)
	else:
		for i in range(data["weapons"].size()):
			var mz := Marker3D.new()
			mz.name = "Muzzle%d" % (i + 1)
			mz.position = Vector3(0, float(data["box_y"]), -float(data["box"].z) * 0.6)
			root.add_child(mz)
	return root


func _make_sounds_and_fx() -> void:
	var ek := "tank"
	if str(data["kind"]) == "heli":
		ek = "heli"
	elif str(data["kind"]) == "jet":
		ek = "jet"
	elif not data.get("tracked", false):
		ek = "jeep" if kind == "jeep" else "wheeled"
	_engine_snd = Sfx.engine(ek)
	if _engine_snd:
		add_child(_engine_snd)
		_engine_snd.position = Vector3(0, float(data["box_y"]), 0)
		_engine_snd.play()
	var fx = battle.fx
	if fx == null:
		return
	var box: Vector3 = data["box"]
	if not air:
		for side in [-1.0, 1.0]:
			var m := Marker3D.new()
			m.position = Vector3(side * box.x * 0.42, 0.25, box.z * 0.45)
			add_child(m)
			_spray.append(fx.spray_emitter(m))
		var w := Marker3D.new()
		w.position = Vector3(0, 0.3, -box.z * 0.5)
		add_child(w)
		_wake = fx.wake_emitter(w)
	var ex: Node3D = model.get_node_or_null("EngineFire")
	if ex == null:
		ex = model.get_node_or_null("Exhaust")
	if ex == null:
		ex = Marker3D.new()
		ex.position = Vector3(0, float(data["box_y"]) + box.y * 0.5, box.z * 0.35)
		model.add_child(ex)
	_exhaust = fx.exhaust_emitter(ex)


# ---------------------------------------------------------------- the frame
func _physics_process(dt: float) -> void:
	if remote:
		_remote_step(dt)
		_animate(dt)
		return
	if not alive:
		_wreck_step(dt)
		return
	spawn_safe = maxf(0.0, spawn_safe - dt)
	if spawn_safe > 0.0 and (ctl.get("fire", false) or not battle.in_own_base(self)):
		spawn_safe = 0.0
	flare_t = maxf(0.0, flare_t - dt)
	flare_cd = maxf(0.0, flare_cd - dt)
	missile_warn = maxf(0.0, missile_warn - dt)
	if empty:
		ctl["move"] = Vector2.ZERO
		ctl["up"] = -1.0 if str(data["kind"]) == "heli" else 0.0
		ctl["fire"] = false
	match str(data["kind"]):
		"ground": _ground(dt)
		"heli": _heli(dt)
		"jet": _jet(dt)
	_aim_turret(dt)
	Arms.tick(weapons, dt)
	slot = clampi(int(ctl.get("slot", 0)), 0, weapons.size() - 1)
	_update_lock(dt)
	if slot != _slot_was:
		_slot_was = slot
		for s in weapons:
			s["burst"] = 0          # changing guns ends a burst (its last shells used to go off when you came back)
	if not empty and Arms.burst_on(weapons[slot], ctl.get("fire", false)):
		_fire(slot, dt)
	if ctl.get("flares", false) and air and flare_cd <= 0.0:
		_pop_flares()
	_boom_step(dt)
	if not alive:
		return
	_bounds(dt)
	if not air:
		_knock_trees(dt)
		_run_over(dt)
	_prev_vel = linear_velocity
	_animate(dt)


func _fire(s_i: int, _dt: float) -> void:
	if battle.goat_war and battle.goat_war.guns_jammed and team != int(battle.goats_team):
		return          # the comet's glow jams our guns (the Goat War finale): get out and fight hand to hand
	var s: Dictionary = weapons[s_i]
	var w: Dictionary = s["w"]
	var n := Arms.shots_now(s)
	for k in range(n):
		var m := Arms.next_muzzle(s)
		if m == null:
			continue
		battle.ballistics.fire(self, s, m, s_i)
	if n > 0 and str(w.get("kind", "")) == "shell" and int(w.get("mag", 1)) == 1:
		# a method (not a lambda): Godot drops it by itself if this vehicle is gone by then
		get_tree().create_timer(minf(1.2, float(w.get("reload", 3.0)) * 0.5)).timeout.connect(_reload_sound)


func _reload_sound() -> void:
	if is_inside_tree():
		Sfx.play3d("reload_tank", global_position, -6.0)


func spread_mul() -> float:
	var bot_mul: float = 1.0 + (1.0 - float(bot.skill)) * 0.9 if bot else 1.0     # bots aren't sharpshooters
	if air or int(owner_peer) != 0:
		return bot_mul          # (people's guns are stabilised: as straight on the move as standing still)
	return (1.0 + clampf(absf(speed) / 12.0, 0.0, 1.5)) * bot_mul    # bots' moving tanks shoot less straight


# ---------------------------------------------------------------- ground driving
func _ground(dt: float) -> void:
	var space := get_world_3d().direct_space_state
	var b := global_basis
	var upv := b.y
	var wl: Array = data["wheels"]
	var n_w := wl.size()
	var susp := float(data["susp"])
	var wr := float(data["wheel_r"])
	var m_per := mass / float(n_w)
	var k := mass * G / (float(n_w) * susp)
	var c := 2.0 * sqrt(k * m_per) * 0.5
	var mv: Vector2 = ctl.get("move", Vector2.ZERO)
	var thr := clampf(mv.y, -1.0, 1.0)
	var steer := clampf(mv.x, -1.0, 1.0)
	var eng := 1.0 + 0.08 * int(upg.get("engine", 0))
	var vmax := float(data["max_speed"]) * eng
	var fwd_body := -b.z
	var v_long := linear_velocity.dot(fwd_body)
	speed = v_long
	var contacts := 0
	var n_sum := Vector3.ZERO
	var loads: Array = []
	loads.resize(n_w)
	_q.exclude = [get_rid()]
	for i in range(n_w):
		var wp: Vector3 = wl[i]
		var origin := global_transform * (wp + Vector3(0, susp, 0))
		var ray_len := 2.0 * susp + wr
		_q.from = origin
		_q.to = origin - upv * ray_len
		var hit := space.intersect_ray(_q)
		loads[i] = 0.0
		if hit.is_empty():
			wheel_offsets[i] = lerpf(float(wheel_offsets[i]), -susp, minf(1.0, dt * 10.0))
			_wheel_hits[i] = null
			continue
		contacts += 1
		var hp_: Vector3 = hit["position"]
		var dist := origin.distance_to(hp_)
		var comp := clampf(ray_len - dist, 0.0, 2.0 * susp)
		wheel_offsets[i] = comp - susp
		var r := hp_ - global_position
		var pv := linear_velocity + angular_velocity.cross(r)
		var fs := maxf(0.0, k * comp - c * pv.dot(upv))
		if comp > 1.9 * susp:
			fs += k * 3.0 * (comp - 1.9 * susp)     # bump stop
		apply_force(upv * fs, r)
		loads[i] = fs
		n_sum += hit["normal"]
		_wheel_hits[i] = hp_
	grounded = float(contacts) / float(n_w)
	var tp := global_position
	var mud: float = battle.terrain.mud_at(tp.x, tp.z)
	var surf: String = battle.terrain.surface_at(tp) if contacts > 0 else "dirt"
	var depth: float = battle.terrain.water_level - (tp.y + 0.3)
	var in_water: bool = battle.terrain.water_level > -50.0 and depth > 0.0 and battle.terrain.water_depth(tp.x, tp.z) > 0.2
	# pull = power / speed (a real engine through its gears): strong when slow, so hills and sand are climbable
	var pull := float(data["power"]) * eng / maxf(absf(v_long), 1.5)
	var drive := 0.0
	if thr > 0.05:
		drive = pull * thr * clampf((vmax - v_long) / (vmax * 0.15), 0.0, 1.0)
	elif thr < -0.05:
		var rv := float(data["reverse"])
		drive = pull * thr * 0.7 * clampf((rv + v_long) / (rv * 0.2), 0.0, 1.0)
	var flooded: bool = in_water and depth > flood_depth() and not data.get("amphibious", false)
	if flooded:
		drive *= 0.35     # the engine is drowning: it can still crawl out
	# kids' helper: pushing the throttle but not moving for a moment = a strong extra shove to climb out
	if absf(thr) > 0.5 and absf(v_long) < 1.0:
		stuck_t += dt
	else:
		stuck_t = maxf(0.0, stuck_t - dt * 2.0)
	if stuck_t > 1.2:
		drive *= 3.0
		if contacts > 0:
			apply_central_force(Vector3.UP * mass * 2.5)
		# hung up on a steep bank, tilted and with wheels in the air: tip it back level and shove it along
		if upv.y < 0.9:
			apply_torque(upv.cross(Vector3.UP).normalized() * mass * 9.0 * (1.0 - upv.y) * 4.0)
		if grounded < 0.8:
			var push_dir := fwd_body.slide(Vector3.UP).normalized() * signf(thr)
			apply_central_force(push_dir * mass * (4.0 if stuck_t < 3.0 else 8.0))
		if stuck_t > 3.0:
			apply_central_force(Vector3.UP * mass * 4.0)          # still stuck: lift it off whatever it's caught on
	if contacts > 0:
		var n := (n_sum / contacts).normalized()
		var mu := float(data["grip"]) * (1.0 - 0.35 * mud)
		if surf == "snow":
			mu *= 0.8
		elif surf == "sand":
			mu *= 0.85
		var max_f := mu * mass * G * (maxf(grounded, 0.8) if stuck_t > 1.2 else grounded)
		var fwd := fwd_body.slide(n).normalized()
		var side := fwd.cross(n).normalized()
		var braking := absf(thr) < 0.05 or (signf(thr) != signf(v_long) and absf(v_long) > 0.6)
		var brake := 0.0
		if braking:
			var decel := 2.2 if absf(thr) < 0.05 else 6.0
			brake = -signf(v_long) * minf(absf(v_long) * mass / dt * 0.5, mass * decel)
		if data.get("tracked", false):
			var f_long := clampf(drive + brake, -max_f, max_f)
			apply_central_force(fwd * f_long)
			var v_lat := linear_velocity.dot(side)
			var f_lat := clampf(-v_lat * mass / dt * 0.3, -max_f, max_f)
			apply_central_force(side * f_lat)
			# skid steering: turn the hull at the track's turn rate (a car's way round when reversing)
			var rev := -1.0 if (v_long < -0.5 and thr < 0.0) else 1.0
			var rate := -steer * float(data["turn"]) * rev * (1.0 - 0.35 * minf(1.0, absf(v_long) / vmax)) * (1.0 - 0.3 * mud)
			var cur := angular_velocity.dot(n)
			var box: Vector3 = data["box"]
			var inertia := mass * (box.z * box.z + box.x * box.x) / 12.0
			var tq := clampf((rate - cur) * inertia / dt * 0.25, -max_f * box.z * 0.35, max_f * box.z * 0.35)
			apply_torque(n * tq)
		else:
			var axles := int(data.get("steer_axles", 1))
			var steer_ang := -steer * deg_to_rad(32.0) * (1.0 - 0.55 * minf(1.0, absf(v_long) / vmax))
			for i in range(n_w):
				if _wheel_hits[i] == null:
					continue
				var wp: Vector3 = wl[i]
				var axle := i / 2
				var wf := fwd_body
				if axle < axles:
					wf = wf.rotated(upv, steer_ang * (1.0 if axle == 0 else 0.6))
				wf = wf.slide(n).normalized()
				var ws := wf.cross(n).normalized()
				var hp_: Vector3 = _wheel_hits[i]
				var r := hp_ - global_position
				var pv := linear_velocity + angular_velocity.cross(r)
				var lim := mu * (maxf(float(loads[i]), m_per * G * 0.8) if stuck_t > 1.2 else float(loads[i]))
				var f_lat := clampf(-pv.dot(ws) * m_per / dt * 0.35, -lim, lim)
				var f_long := clampf((drive + brake) / float(contacts), -lim * 1.2, lim * 1.2)
				# push at the height of the centre of mass so it corners without rolling over
				var r2 := r - upv * (r.dot(upv) - center_of_mass.y)
				apply_force(ws * f_lat + wf * f_long, r2)
		# rolling resistance (about the same at any speed): light on firm ground, heavier in sand, mud sucks at the wheels
		var vg := linear_velocity.slide(n)
		if vg.length() > 0.2:
			var crr := 0.03 + 0.12 * mud + (0.03 if surf == "sand" or surf == "snow" else 0.0)
			apply_central_force(-vg.normalized() * minf(crr * mass * G * grounded, vg.length() * mass / dt * 0.5))
	if Settings.has_arg("drive-debug") and owner_peer != 0:
		_dbg_t += dt
		if _dbg_t > 1.0:
			_dbg_t = 0.0
			print("FORCES v=%.1f drive=%.0fkN mud=%.2f surf=%s contacts=%d/%d comp=%s depth=%.2f flooded=%s" % [v_long, drive / 1000.0, mud, surf, contacts, n_w,
				str(wheel_offsets.slice(0, 4).map(func(x): return snappedf(x, 0.01))), depth, str(flooded)])
	# water: amphibious vehicles float and paddle along, others wade and flood
	if in_water:
		var sub := clampf(depth / maxf(0.5, (data["box"] as Vector3).y), 0.0, 1.0)
		var lift := 1.12 if data.get("amphibious", false) else 0.35
		apply_central_force(Vector3.UP * mass * G * lift * sub)
		apply_central_force(-linear_velocity * mass * 0.6 * sub)
		if data.get("amphibious", false) and contacts == 0:
			apply_central_force(fwd_body.slide(Vector3.UP).normalized() * thr * mass * 1.2)
			apply_torque(Vector3.UP * -steer * mass * 4.0)
		if flooded:
			_flood_t += dt
			if _flood_t > 4.0:
				take_damage(max_hp * 0.04 * dt, 0, "water", "flood")
	else:
		_flood_t = 0.0
	# a vehicle on its roof slowly rolls back over (the crew pushes it, game-style)
	if upv.y < 0.35 and linear_velocity.length() < 3.0:
		apply_torque(upv.cross(Vector3.UP) * mass * 12.0)
	_ground_fx(dt, surf, mud, in_water, depth, thr)


var _flood_t := 0.0
## How deep the water can get before the engine floods (2.0.8: the garage's snorkel lets tanks ford deep rivers).
func flood_depth() -> float:
	return GD.SNORKEL_DEPTH if int(upg.get("snorkel", 0)) > 0 else GD.FLOOD_DEPTH


## Deep water ahead / around (for the HUD's warning): how deep it is where the vehicle stands.
func water_depth_here() -> float:
	return battle.terrain.water_level - battle.terrain.height_at(global_position.x, global_position.z)


var stuck_t := 0.0              # seconds of throttle without moving (the HUD offers U to get unstuck)
var _dbg_t := 0.0


func _ground_fx(dt: float, surf: String, mud: float, in_water: bool, depth: float, thr: float) -> void:
	var fx = battle.fx
	var v := absf(speed)
	if fx:
		var amount := clampf(v / 14.0, 0.0, 1.0) * grounded
		if absf(thr) > 0.5 and v < 2.0 and grounded > 0.3:
			amount = maxf(amount, 0.5)    # wheels spinning in place
		var s_kind := "water" if in_water and depth > -0.2 else surf
		for e in _spray:
			fx.set_spray(e, amount, s_kind)
		if _wake:
			fx.set_wake(_wake, clampf(v / 8.0, 0.0, 1.0) if in_water else 0.0)
		if _exhaust:
			fx.set_exhaust(_exhaust, absf(thr), 1.0 - hp / max_hp)
		# tracks and tyre marks behind the last wheels
		if grounded > 0.3 and not in_water:
			var wl: Array = data["wheels"]
			var tracked: bool = data.get("tracked", false)
			for side in range(2):
				var best := -1
				var bz := -1e9
				for i in range(side, wl.size(), 2):
					if _wheel_hits[i] != null and (wl[i] as Vector3).z > bz:
						bz = (wl[i] as Vector3).z
						best = i
				if best < 0:
					continue
				_track_d[side] += v * dt
				if _track_d[side] >= 1.1:
					_track_d[side] = 0.0
					var hp_: Vector3 = _wheel_hits[best]
					var n: Vector3 = battle.terrain.normal_at(hp_.x, hp_.z)
					var width := 0.62 if tracked else 0.36
					fx.track_mark(hp_ + n * 0.05, n, -global_basis.z, width, "track" if tracked else "tire", mud, surf)
	if _engine_snd:
		var rpm := 0.22 + 0.78 * clampf(v / float(data["max_speed"]), 0.0, 1.0)
		Sfx.set_engine(_engine_snd, rpm, absf(thr))


# ---------------------------------------------------------------- helicopters
func _heli(dt: float) -> void:
	var eng := 1.0 + 0.08 * int(upg.get("engine", 0))
	var vmax := float(data["max_speed"]) * eng
	var mv: Vector2 = ctl.get("move", Vector2.ZERO)
	var lift := clampf(float(ctl.get("up", 0.0)), -1.0, 1.0)
	var aim: Vector3 = ctl.get("aim", global_position - global_basis.z * 100.0)
	var to_aim := aim - global_position
	var nose := -global_basis.z
	var cur_yaw := atan2(-nose.x, -nose.z) if Vector2(nose.x, nose.z).length() > 0.05 else global_rotation.y
	var want_yaw := atan2(-to_aim.x, -to_aim.z) if Vector2(to_aim.x, to_aim.z).length() > 5.0 else cur_yaw
	var dy := wrapf(want_yaw - cur_yaw, -PI, PI)
	var yaw_rate := deg_to_rad(float(data["yaw_rate"]))
	# _steer_to closes a gap at 5/s, so aim 1/5 s of turning ahead: it then turns at yaw_rate
	var yaw := cur_yaw + clampf(dy, -yaw_rate * 0.2, yaw_rate * 0.2)
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var desired := fwd * mv.y * vmax + right * mv.x * vmax * 0.45 + Vector3.UP * lift * float(data["climb"]) * eng
	# hold height when nobody touches up/down; never below 2 m over the ground in flight
	var gh: float = battle.terrain.height_at(global_position.x, global_position.z)
	var agl := global_position.y - maxf(gh, battle.terrain.water_level)
	if absf(lift) < 0.05:
		desired.y = 0.0
	if oob_t > 0.0:
		# past the edge of the map: it flies itself back in (it used to be destroyed after ten seconds out there)
		var home := Vector3(-global_position.x, 0, -global_position.z).normalized()
		desired = home * vmax * 0.8 + Vector3.UP * desired.y
	# the last 20 m down are slow by themselves: holding SHIFT to land used to hit the ground too hard, every time
	if agl < 20.0:
		desired.y = maxf(desired.y, -maxf(1.5, agl * 0.5))
	# people: it climbs over a hill ahead by itself instead of flying into it (bots mind their own height)
	if bot == null and lift > -0.05:
		var hv := Vector3(linear_velocity.x, 0, linear_velocity.z)
		if hv.length() > 8.0:
			var ahead := global_position + hv * 2.0
			var floor_y := maxf(gh, maxf(battle.terrain.height_at(ahead.x, ahead.z), battle.terrain.water_level)) + 8.0
			if global_position.y < floor_y:
				desired.y = maxf(desired.y, minf(float(data["climb"]) * eng, (floor_y - global_position.y) * 1.2))
	if agl > 1800.0:
		desired.y = minf(desired.y, 0.0)
	var dv := desired - linear_velocity
	var acc := dv * 1.6
	var a_h := Vector3(acc.x, 0, acc.z).limit_length(float(data["accel"]) * eng)
	var a_v := clampf(acc.y, -float(data["climb"]) * 1.5, float(data["climb"]) * 1.5)
	rotor = minf(1.0, rotor + dt * 0.5)
	apply_central_force((Vector3(a_h.x, a_v, a_h.z) + Vector3(0, G, 0)) * mass * rotor)
	# lean into the way it's moving, like a real helicopter
	var tilt := deg_to_rad(float(data["tilt"]))
	var lv := Vector3(linear_velocity.dot(right), 0, linear_velocity.dot(fwd))
	var pitch := -tilt * clampf(lv.z / vmax + a_h.dot(fwd) / float(data["accel"]) * 0.35, -1.0, 1.0)
	var roll := -tilt * clampf(lv.x / (vmax * 0.45) * 0.6 + a_h.dot(right) / float(data["accel"]) * 0.35, -1.0, 1.0)
	# fixed guns and rocket pods: the pilot dips the nose onto the target
	if slot < weapons.size() and weapons[slot].get("fixed", false):
		var flat_d := Vector2(to_aim.x, to_aim.z).length()
		var aim_pitch := clampf(atan2(to_aim.y, maxf(1.0, flat_d)), deg_to_rad(-35.0), deg_to_rad(15.0))
		pitch = lerpf(pitch, aim_pitch, 0.8)
	var target := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch) * Basis(Vector3.BACK, roll)
	_steer_to(target, 5.0, dt)
	if battle.fx and agl < 40.0:
		var gp := Vector3(global_position.x, maxf(gh, battle.terrain.water_level), global_position.z)
		battle.fx.rotor_wash(gp, (1.0 - agl / 40.0) * rotor, battle.terrain.surface_at(gp))
	if _exhaust and battle.fx:
		battle.fx.set_exhaust(_exhaust, 0.6, 1.0 - hp / max_hp)
	if _engine_snd:
		Sfx.set_engine(_engine_snd, 0.6 + 0.4 * clampf(linear_velocity.length() / vmax, 0.0, 1.0), clampf(0.4 + lift * 0.4 + absf(mv.y) * 0.3, 0.0, 1.0))
	speed = linear_velocity.dot(fwd)


## Turn the body towards a target orientation through its angular velocity (keeps physics honest).
func _steer_to(target: Basis, strength: float, dt: float) -> void:
	var q := (target.orthonormalized() * global_basis.orthonormalized().inverse()).get_rotation_quaternion()
	var ang := q.get_angle()
	if ang > PI:
		ang -= TAU
	var axis := q.get_axis()
	var want := Vector3.ZERO
	if absf(ang) > 0.0001 and axis.is_finite():
		want = axis.normalized() * ang * strength
	angular_velocity = angular_velocity.lerp(want, minf(1.0, dt * 10.0))


# ---------------------------------------------------------------- the gunship (2.0.8)
## It flies itself: round a circle orbit_r wide, orbit_h above the ground, left wing towards the middle (the guns
## stick out of the left side). W slides the circle towards where you aim; the mouse aims the guns.
var orbit_center := Vector3.INF
var _orbit_v := Vector3.ZERO      # how fast the circle is sliding
var _orbit_gh := INF              # the ground height the circle is flown above ...
var _orbit_goal := 0.0            # ... and where it's heading
var _orbit_look := 0.0
func _gunship_fly(dt: float) -> void:
	var t: Node = battle.terrain
	if orbit_center == Vector3.INF:
		orbit_center = Vector3(global_position.x * 0.45, 0.0, global_position.z * 0.45)
	var mv: Vector2 = ctl.get("move", Vector2.ZERO)
	var aim: Vector3 = ctl.get("aim", Vector3.ZERO)
	# HOLD W: the circle slides to where you aim. It gathers speed and slows down again gently, so the guns and
	# the sight don't jerk (2.1.8)
	var slide := Vector3.ZERO
	if mv.y > 0.1 and aim != Vector3.ZERO:
		var to_aim := Vector3(aim.x - orbit_center.x, 0.0, aim.z - orbit_center.z)
		if to_aim.length() > 5.0:
			slide = to_aim.normalized() * minf(32.0 * mv.y, to_aim.length() * 0.8)
	_orbit_v = _orbit_v.move_toward(slide, 18.0 * dt)
	orbit_center += _orbit_v * dt
	var lim := GD.BATTLE_SIZE * 0.5 - 60.0
	orbit_center.x = clampf(orbit_center.x, -lim, lim)
	orbit_center.z = clampf(orbit_center.z, -lim, lim)
	var r := float(data.get("orbit_r", 520.0))
	var spd := float(data["cruise"]) * (1.0 + 0.05 * int(upg.get("engine", 0)))
	var rel := global_position - orbit_center
	rel.y = 0.0
	if rel.length() < 1.0:
		rel = Vector3(r, 0, 0)
	var radial := rel.normalized()
	var tangent := Vector3.UP.cross(radial)
	var err := rel.length() - r
	var dir := tangent - radial * clampf(err / 160.0, -0.7, 0.7)
	var fwd := -global_basis.z
	# one steady height for the whole circle (2.1.8, the owner: "the gun ship should be able to circle more stable"):
	# it used to follow the ground under it, up and down over every hill. The average ground of the circle, but
	# never less than 200 m over its highest hill.
	_orbit_look -= dt
	if _orbit_look <= 0.0 or not is_finite(_orbit_gh):
		_orbit_look = 0.5
		var sum := 0.0
		var top := -1e9
		for k in 16:
			var a := TAU * k / 16.0
			var gk: float = maxf(t.height_at(orbit_center.x + cos(a) * r, orbit_center.z + sin(a) * r), t.water_level)
			sum += gk
			top = maxf(top, gk)
		_orbit_goal = maxf(sum / 16.0, top + 200.0 - float(data.get("orbit_h", 420.0)))
		if not is_finite(_orbit_gh):
			_orbit_gh = _orbit_goal
	_orbit_gh = move_toward(_orbit_gh, _orbit_goal, 6.0 * dt)
	var want_y := _orbit_gh + float(data.get("orbit_h", 420.0))
	dir.y = clampf((want_y - global_position.y) / 180.0, -0.2, 0.3)
	dir = dir.normalized()
	# _steer_to closes a gap at 3/s, so aim 1/3 s of turning ahead: it then turns at `rate` (the circle needs ~8 deg/s)
	var rate := deg_to_rad(float(data.get("pitch_rate", 12.0)) * 1.4)
	var new_fwd := fwd.slerp(dir, clampf(rate / 3.0 / maxf(0.001, fwd.angle_to(dir)), 0.0, 1.0)).normalized()
	var target := Basis.looking_at(new_fwd, Vector3.UP)
	target = Basis(new_fwd, -deg_to_rad(22.0)) * target      # left wing down, towards the middle
	_steer_to(target, 3.0, dt)
	if Settings.has_arg("gunship-debug") and Engine.get_physics_frames() % 120 == 0:
		print("GSDBG fwd=%s dir=%s ang=%.1f angvel=%s err=%.0f" % [str(fwd.snapped(Vector3.ONE * 0.01)), str(dir.snapped(Vector3.ONE * 0.01)), rad_to_deg(fwd.angle_to(dir)), str(angular_velocity.snapped(Vector3.ONE * 0.01)), err])
	linear_velocity = -global_basis.z * spd
	jet_speed = spd
	jet_set = spd
	speed = spd
	if model:
		for i in 4:
			var pr: Node3D = model.get_node_or_null("Prop%d" % i)
			if pr:
				pr.rotate_object_local(Vector3.FORWARD, dt * 38.0)
	if _engine_snd:
		Sfx.set_engine(_engine_snd, 0.55, 0.6)
	if _exhaust and battle.fx:
		battle.fx.set_exhaust(_exhaust, 0.5, 1.0 - hp / max_hp)


# ---------------------------------------------------------------- jets
func _jet(dt: float) -> void:
	if data.get("orbit", false):
		_gunship_fly(dt)
		return
	# Stuck: the engine pushes it at full speed every frame, but something (the ground under its nose, a
	# building) stops it. A jet that hit the ground slowly survived the bump, so it stood there on its nose,
	# frozen, for good. Not moving for half a second at flying speed is a crash.
	if _jet_last != Vector3.INF:
		if global_position.distance_to(_jet_last) < jet_speed * dt * 0.25:
			_jet_blocked += dt
			if _jet_blocked > 0.5:
				_jet_blocked = 0.0
				spawn_safe = 0.0
				if bot == null:
					_jet_bounce(0.25)
					return
				if Settings.has_arg("probe"):
					print("JET STUCK %s %s: crashed" % [pname, kind])
				take_damage(max_hp * 10.0, last_attacker, "crash", "crash")
				if not alive:
					return
		else:
			_jet_blocked = 0.0
	_jet_last = global_position
	var eng := 1.0 + 0.08 * int(upg.get("engine", 0))
	var mv: Vector2 = ctl.get("move", Vector2.ZERO)
	var vmin := float(data["min_speed"])
	var vmax := float(data["max_speed"]) * eng
	# S is a strong air brake: slow right down to aim (2.0.6, the owner: "decelerate a lot, more controlled")
	var brake := mv.y < -0.1
	jet_set = clampf(jet_set + mv.y * float(data["accel"]) * (2.5 if brake else 1.0) * dt, vmin, vmax)
	var fwd := -global_basis.z
	# diving speeds you up, climbing slows you down
	var acc := float(data["accel"]) * (1.6 if brake or jet_speed > jet_set + 5.0 else 0.6)
	jet_speed = move_toward(jet_speed, jet_set, acc * dt) - fwd.y * G * 0.7 * dt
	jet_speed = clampf(jet_speed, vmin * 0.6, vmax * 1.08)
	var aim: Vector3 = ctl.get("aim", global_position + fwd * 500.0)
	var want := (aim - global_position).normalized() if aim.distance_to(global_position) > 30.0 else fwd
	# never fly into the ground: check the path for the next few seconds (bots pull up; people get a warning)
	ground_clear = 1e9
	# people: 2.2 s ahead (it was 3.5: the pull-up began 600-800 m from a target you dived at and lifted the nose
	# off it, so a jet's guns and rockets couldn't hit the ground from close; 2.1.2). Bots keep the long look.
	for k in ([0.0, 0.5, 1.0, 1.6, 2.2] if bot == null else [0.0, 0.5, 1.0, 2.0, 3.5]):
		var q: Vector3 = global_position + linear_velocity * float(k)
		var gq: float = maxf(battle.terrain.height_at(q.x, q.z), battle.terrain.water_level)
		ground_clear = minf(ground_clear, q.y - gq)
	if bot != null and not has_meta("boss") and oob_t > 0.0:
		# a bot's jet past the edge of the map comes back (2.1.0, the owner: aircraft "shouldn't be able to fly so far out")
		var home := Vector3(0, global_position.y, 0) - global_position
		want = (want * 0.3 + home.normalized()).normalized()
	if has_meta("boss"):
		# the Goat Ace stays over the battle (a bot's jet with nothing to chase wandered kilometres away, out of reach)
		if Vector2(global_position.x, global_position.z).length() > 950.0 or global_position.y > 520.0:
			want = (Vector3(0, 240.0, 0) - global_position).normalized()
	auto_pull = false
	if bot != null and ground_clear < 140.0:
		want = (want + Vector3.UP * (2.5 - ground_clear / 70.0)).normalized()
		want.y = maxf(want.y, 0.3)
	elif bot == null:
		# people: SPACE climbs, SHIFT dives (no mouse needed), and the jet pulls itself up before the ground
		# (2.0.6, the owner: kids steering with a Mac trackpad flew into the ground)
		var up_in := float(ctl.get("up", 0.0))
		if absf(up_in) > 0.1:
			want = (want + Vector3.UP * up_in * 0.35).normalized()          # (the view swings too: cam._jet_help)
		if absf(up_in) <= 0.1 and absf(want.y) < 0.04:
			want.y = 0.0          # looking about level = flying level (it always drifted up or down a little)
			want = want.normalized()
	# a stall: the nose drops. People get a margin: after braking with S the jet sits AT its slowest speed, and any
	# climb took it a hair under, so the "stall" pushed the nose down every frame and it couldn't climb (2.0.12)
	if jet_speed < vmin * (0.85 if bot == null else 1.0):
		want = (want + Vector3.DOWN * 0.6).normalized()
	if global_position.y > 2200.0:
		want.y = minf(want.y, -0.05)
	if bot == null:
		# Looking behind you: go round to the side. The shortest way from "forward" to "back" can be straight down, and the
		# jet flew into the ground under it (2.2.0).
		var fh := Vector2(fwd.x, fwd.z)
		var wh := Vector2(want.x, want.z)
		if fh.length() > 0.1 and wh.length() > 0.1 and absf(fh.angle_to(wh)) > 1.6:
			var h := fh.normalized().rotated(signf(fh.angle_to(wh)) * 1.6) * wh.length()
			want = Vector3(h.x, want.y, h.y)
	var low_now := -INF          # the lowest slope the autopilot allows right now
	if bot == null and armed <= 0.0:
		# the autopilot (2.1.8, the owner: "getting to 30 m would be cool"): the nose never goes lower than what
		# levels out JET_FLOOR over the ground and whatever stands on it. B switches it off (an attack dive).
		var low := jet_floor(global_position, linear_velocity if linear_velocity.length() > 5.0 else fwd, jet_speed)
		low_now = low
		var run := Vector2(want.x, want.z).length()
		if want.y < low * run or run < 0.001:
			if run < 0.05:
				want = Vector3(fwd.x, 0.0, fwd.z) if Vector2(fwd.x, fwd.z).length() > 0.05 else global_basis.y
				want.y = 0.0
				want = want.normalized()
				run = 1.0
			want.y = low * run
			want = want.normalized()
			auto_pull = true
	# turns best near cruising speed; slower when crawling or flat out
	var cr := float(data["cruise"])
	var rate := deg_to_rad(float(data["pitch_rate"])) * clampf(1.25 - absf(jet_speed - cr) / cr, 0.45 if bot != null else 0.7, 1.0)
	var hard := bot == null and (absf(mv.x) > 0.5 or absf(float(ctl.get("up", 0.0))) > 0.5)          # an arrow key held: pull Gs
	if bot == null:
		rate = turn_rate(jet_speed, hard)
		if hard:
			jet_speed = move_toward(jet_speed, minf(jet_speed, cr * 0.6), 16.0 * dt)          # a hard turn costs speed
	if auto_pull:
		rate *= 1.5
	# A/D: a little rudder (the mouse does the real turning, banking by itself)
	if absf(mv.x) > 0.1 and bot != null:      # (a person's A/D turn the view, and the jet follows: cam.gd)
		want = want.rotated(Vector3.UP, -mv.x * deg_to_rad(float(data["yaw_rate"])) * 0.6).normalized()
	# _steer_to closes a gap at 6/s, so aim 1/6 s of turning ahead: it then turns at `rate`
	var new_fwd := (fwd.slerp(want, clampf(rate / 6.0 / maxf(0.001, fwd.angle_to(want)), 0.0, 1.0))).normalized()
	var nrun := Vector2(new_fwd.x, new_fwd.z).length()
	if new_fwd.y < low_now * nrun and new_fwd.y < fwd.y and nrun > 0.05:
		new_fwd = Vector3(new_fwd.x, low_now * nrun, new_fwd.z).normalized()          # ... on the way round, too
	# bank into the turn (and roll on A/D)
	var right := global_basis.x
	var lat := want.dot(right)
	var bank := clampf(lat * 4.0, -1.0, 1.0) * deg_to_rad(78.0)
	if hard and absf(mv.x) > 0.5:
		bank = lerpf(bank, signf(mv.x) * deg_to_rad(86.0), 0.8)          # right over on its wing
	var up0 := Vector3.UP if absf(new_fwd.y) < 0.97 else global_basis.y
	var target := Basis.looking_at(new_fwd, up0)
	target = Basis(new_fwd, bank) * target      # + about the nose = right wing down
	_steer_to(target, 6.0, dt)
	linear_velocity = -global_basis.z * jet_speed
	speed = jet_speed
	if _engine_snd:
		Sfx.set_engine(_engine_snd, clampf(jet_set / vmax, 0.3, 1.0), clampf((jet_set - vmin) / (vmax - vmin), 0.0, 1.0))
	if _exhaust and battle.fx:
		battle.fx.set_exhaust(_exhaust, clampf(jet_set / vmax, 0.0, 1.0), 1.0 - hp / max_hp)


## How fast a person's jet can turn, in radians a second (2.2.0, the owner: "it's kind of hard to get the planes to go
## even if you slow down"; "left right arrow could be tighter turn pulling Gs... the gun ship turns the slowest, a10 ground
## attack is tighter, but the fighter is the more manuverable"). `turn` in the data is the rate at cruising speed; a slow
## jet turns quicker (it used to turn worst exactly then: 90 degrees took a slow attack jet 4.8 s), a very fast one wider,
## and an arrow key held pulls harder than the mouse. The camera swings at the same rate. Bots keep pitch_rate.
func turn_rate(spd: float, hard: bool) -> float:
	var cr := float(data["cruise"])
	var k := remap(clampf(spd, float(data["min_speed"]), cr), float(data["min_speed"]), cr, 1.3, 1.0) if spd < cr \
		else remap(clampf(spd, cr, float(data["max_speed"])), cr, float(data["max_speed"]), 1.0, 0.7)
	return deg_to_rad(float(data.get("turn", 60.0))) * k * (1.25 if hard else 1.0)


## A person's jet hit the ground (or a building): it bounces back up, nose high, and loses some health
## (2.0.6, the owner: "maybe they can bounce off the ground somehow"). Bots still crash.
var _bounce_at := -9.0
func _jet_bounce(dmg_frac: float) -> void:
	if battle.clock - _bounce_at < 1.0:
		return
	_bounce_at = battle.clock
	var gp := global_position
	var gh: float = maxf(battle.terrain.height_at(gp.x, gp.z), battle.terrain.water_level)
	gp.y = maxf(gp.y, gh) + 14.0
	var f := -global_basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.1 else Vector3.FORWARD
	var nf := (f + Vector3.UP * 0.7).normalized()
	global_transform = Transform3D(Basis.looking_at(nf, Vector3.UP), gp)
	angular_velocity = Vector3.ZERO
	jet_speed = maxf(jet_speed, float(data["min_speed"]) * 1.4)
	jet_set = maxf(jet_set, float(data["cruise"]) * 0.7)
	linear_velocity = nf * jet_speed
	_jet_last = Vector3.INF
	if Settings.has_arg("probe"):
		print("JET BOUNCE %s %s hp=%d -%d%%" % [pname, kind, int(hp), int(dmg_frac * 100.0)])
	take_damage(max_hp * dmg_frac, last_attacker, "crash", "crash")
	if alive and battle.has_method("jet_bounced"):
		battle.jet_bounced(self, dmg_frac)


var _roll := 0.0
var ground_clear := 1e9          # jets: lowest height over the ground along the next 3.5 s of flight
var auto_pull := false           # a person's jet is pulling itself up (the HUD says AUTOPILOT)
const JET_FLOOR := 30.0          # the autopilot of a person's jet levels out this high over the ground (it was about 70)
const FLOOR_LOOK := 1.2          # seconds: how gently it rounds out (a shorter look gets closer to what you dive at)


## The lowest slope (metres up per metre forward; negative = down) a person's jet may fly at from `pos`, so that it
## rounds out JET_FLOOR over the ground and clears hills, buildings and landmarks ahead. The camera asks the same
## question (cam._jet_help), so the view and the jet agree, on a Wi-Fi friend's computer too.
var _fq := PhysicsRayQueryParameters3D.new()
func jet_floor(pos: Vector3, vel: Vector3, spd: float) -> float:
	var t: Node = battle.terrain
	var f := Vector3(vel.x, 0.0, vel.z)
	if f.length() < 0.01:
		f = Vector3(-global_basis.z.x, 0.0, -global_basis.z.z)
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	var side := Vector3(-f.z, 0.0, f.x) * (float((data["box"] as Vector3).x) * 0.5 + 2.0)
	spd = maxf(spd, 40.0)
	var near := spd * FLOOR_LOOK
	var far := spd * 2.6
	var space := get_world_3d().direct_space_state
	_fq.collision_mask = 1
	var low := -10.0
	var d := 0.0
	while d <= far:
		var q := pos + f * d
		var g: float = maxf(t.height_at(q.x, q.z), t.water_level)
		if g + 420.0 > pos.y:          # (nothing we build is taller than this)
			for k in [-1.0, 0.0, 1.0]:
				var p: Vector3 = q + side * float(k)
				var g1: float = maxf(t.height_at(p.x, p.z), t.water_level)
				_fq.from = Vector3(p.x, g1 + 400.0, p.z)
				_fq.to = Vector3(p.x, g1 + 0.5, p.z)
				var hit := space.intersect_ray(_fq)
				g = maxf(g, g1 if hit.is_empty() else float((hit["position"] as Vector3).y))
		var rise := g + JET_FLOOR - pos.y
		if d <= near or rise > 0.0:      # low ground far ahead isn't a reason to stop diving yet
			low = maxf(low, rise / maxf(d, near if rise <= 0.0 else 40.0))
		d += maxf(12.0, spd * 0.13)
	return clampf(low, -10.0, 1.2)


func _on_body_entered(other: Node) -> void:
	if not alive or remote:
		return
	if armed > 0.0 and is_jet():
		battle.last_stand(self, other)          # an attack dive: whatever it hits
		return
	if other != self and other.get("is_vehicle") == true and other.get("is_monster") != true and other.get("alive") == true \
			and int(other.team) != team:
		_ram(other)
		return
	if not air:
		return
	var hit_speed := _prev_vel.length()
	if str(data["kind"]) == "heli":
		# a helicopter: how hard it comes DOWN is what counts; sliding along the ground on its skids hurts less
		hit_speed = absf(_prev_vel.y) + Vector2(_prev_vel.x, _prev_vel.z).length() * 0.4
	if other is RigidBody3D:
		hit_speed = (_prev_vel - (other as RigidBody3D).linear_velocity).length()
	var safe := 30.0 if str(data["kind"]) == "jet" else 11.0
	if str(data["kind"]) == "jet" and bot == null and hit_speed > safe:
		# a person's jet bounces off the ground instead of blowing up (kids learning to fly; it still hurts)
		_jet_bounce(0.2 + 0.2 * clampf(hit_speed / 300.0, 0.0, 1.0))
		return
	if hit_speed > safe and Settings.has_arg("probe"):
		print("BUMP %s %s hit %s (%s) at %.0f m/s agl=%.0f" % [pname, kind, other.name, other.get_class(), hit_speed, global_position.y - battle.terrain.height_at(global_position.x, global_position.z)])
	if hit_speed > safe:
		take_damage((hit_speed - safe) * (60.0 if str(data["kind"]) == "jet" else 35.0), last_attacker, "crash", "crash")


## Crashed into an enemy vehicle. Each vehicle works out its own share: the crash changes its speed by the
## closing speed times the OTHER one's share of the two masses, so the heavier one wins (a tank barely notices
## a jeep; the jeep is crushed). Above RAM_SAFE m/s of that change it takes damage, all of it at RAM_SAFE +
## RAM_FULL. The other one's driver gets the credit. Both vehicles get this call from the physics engine.
func _ram(o: Node) -> void:
	var now: float = battle.clock
	if now - float(_ram_seen.get(int(o.uid), -9.0)) < 1.0:
		return
	_ram_seen[int(o.uid)] = now
	var ov: Vector3 = o.get("_prev_vel") if o.get("_prev_vel") != null else o.linear_velocity
	var n: Vector3 = o.global_position - global_position     # (3D: an aircraft diving into a tank counts too)
	if n.length() < 0.01:
		return
	n = n.normalized()
	var closing := (_prev_vel - ov).dot(n)
	if closing <= 0.0:
		return
	var om := float(o.mass)
	var dv := closing * om / (mass + om) * 1.2
	if dv <= GD.RAM_SAFE:
		return
	var share := clampf(pow((dv - GD.RAM_SAFE) / GD.RAM_FULL, 2.0), 0.0, 1.6)
	var before := hp
	set_meta("last_shot", [o.global_position, global_position, "ram", now])
	take_damage(max_hp * share, int(o.uid), "ram", "ram")
	battle.rammed(self, o, maxf(0.0, before - hp) / max_hp, closing, global_position.lerp(o.global_position, 0.5) + Vector3(0, float(data["box_y"]), 0))


## A bot's last stand is possible: a ground vehicle with someone inside, badly damaged.
func can_last_stand() -> bool:
	return alive and not air and not empty and hp <= max_hp * GD.LAST_STAND_HP


## People (2.1.8): B, then B again blows up any vehicle they're in; in a jet B switches the autopilot off (an attack
## dive) and on again. Not the gunship: it flies itself.
func can_boom() -> bool:
	return alive and not empty and not data.get("orbit", false) and not (battle.goat_war and battle.goat_war.people_safe())


func is_jet() -> bool:
	return str(data["kind"]) == "jet" and not data.get("orbit", false)


var armed := 0.0                 # seconds left to press B again (a jet: 1 while its autopilot is off). Friends' copies: from the host
var armed_for := 0.0             # how long it has been armed
var _boom_was := false
var _slot_was := 0


func _boom_step(dt: float) -> void:
	var b: bool = ctl.get("boom", false)
	if bot != null:
		boom_t = boom_t + dt if b and can_last_stand() else 0.0
		if boom_t >= GD.LAST_STAND_HOLD:
			boom_t = 0.0
			battle.last_stand(self)
		return
	var press := b and not _boom_was
	_boom_was = b
	if not can_boom():
		armed = 0.0
		return
	if armed <= 0.0:
		if press:
			armed = 1.0 if is_jet() else GD.ARM_TIME
			armed_for = 0.0
			if Settings.has_arg("probe"):
				print("ARMED %s %s" % [pname, kind])
		return
	armed_for += dt
	if is_jet():
		if press:
			armed = 0.0          # the autopilot is back on
		else:
			_dive_fuse(dt)
		return
	armed -= dt
	if press and armed_for >= GD.ARM_MIN:
		armed = 0.0
		battle.last_stand(self)


## An attack dive goes off at whatever is right in front of the nose this frame (a jet moves 5 m a frame, so a
## collision alone would come late), or when it passes within DIVE_FUSE of an enemy vehicle or monster: a near miss
## on a trackpad still counts.
func _dive_fuse(dt: float) -> void:
	var v := linear_velocity
	if v.length() < 5.0:
		return
	var nose := v.normalized() * (float((data["box"] as Vector3).z) * 0.5 + v.length() * dt * 1.5)
	var mid := global_position + Vector3(0, float(data["box_y"]), 0)
	_fq.collision_mask = 1 | 2 | 32
	_fq.exclude = [get_rid()]
	_fq.from = mid
	_fq.to = mid + nose
	var hit := get_world_3d().direct_space_state.intersect_ray(_fq)
	_fq.exclude = []
	var g: float = maxf(battle.terrain.height_at(global_position.x, global_position.z), battle.terrain.water_level)
	if not hit.is_empty():
		var c = hit.get("collider")
		if not (c and c.get("team") != null and int(c.team) == team and c.get("alive") == true):      # (never a teammate)
			battle.last_stand(self, c, (hit["position"] as Vector3) - v.normalized() * 0.5)
			return
	if mid.y < g + 2.5:
		battle.last_stand(self)
		return
	for u in battle.units_near(global_position, 60.0):
		if u == self or not u.alive or int(u.team) == team or not u.is_vehicle:
			continue
		var c2: Vector3 = u.center() if u.get("is_monster") == true else u.global_position + Vector3(0, float(u.data["box_y"]), 0)
		var near := Geometry3D.get_closest_point_to_segment(c2, mid, mid + nose)
		if near.distance_to(c2) < GD.DIVE_FUSE + (u.data["box"] as Vector3).length() * 0.25:
			battle.last_stand(self, u)
			return


# ---------------------------------------------------------------- the turret
## Point the turret and gun at ctl.aim, lifting the gun for the shell's drop.
## People's guns are stabilised (2.1.9, the owner: "those guns move a lot and should stay where you look... modern vehicles
## don't really do that"): they turn at least GUN_FAST degrees a second, much faster than the vehicle can tilt or turn under
## them, so the barrel stays on the crosshair over bumps. (A tank's gun used to rise at 8 degrees a second: driving, it
## was up to 27 degrees off.) Bots keep the slow, real turrets.
const GUN_FAST := 150.0          # degrees a second, round and up / down
const GUN_HELP := 10.0           # degrees: a person's shot goes to the crosshair when the barrel is this close to it


func _aim_turret(dt: float) -> void:
	if turret == null or gun == null:
		return
	if float(data.get("turret_speed", 0.0)) <= 0.0:
		return
	var aim: Vector3 = ctl.get("aim", Vector3.ZERO)
	if aim == Vector3.ZERO:
		return
	var pivot := gun.global_position
	if (aim - pivot).length() < 2.0:
		return
	var w: Dictionary = weapons[slot]["w"] if slot < weapons.size() else {}
	var local := global_basis.inverse() * wanted_dir(pivot, aim, w)
	var yaw := atan2(-local.x, -local.z)
	var fast := GUN_FAST if int(owner_peer) != 0 else 0.0
	var tr := deg_to_rad(maxf(float(data["turret_speed"]), fast)) * dt
	if str(data["kind"]) == "heli":
		yaw = clampf(yaw, -deg_to_rad(110.0), deg_to_rad(110.0))
	elif data.get("orbit", false):
		yaw = clampf(yaw, deg_to_rad(15.0), deg_to_rad(165.0))      # the gunship's guns only fire out of its left side
	turret.rotation.y = wrapf(turret.rotation.y + clampf(wrapf(yaw - turret.rotation.y, -PI, PI), -tr, tr), -PI, PI)
	# elevation in the turret's own frame
	var tl := turret.transform.basis.inverse() * local
	var pitch := atan2(tl.y, Vector2(tl.x, tl.z).length())
	var el: Array = data["elev"]
	pitch = clampf(pitch, deg_to_rad(float(el[0])), deg_to_rad(float(el[1])))
	var er := deg_to_rad(maxf(float(data["elev_speed"]), fast)) * dt
	gun.rotation.x = gun.rotation.x + clampf(pitch - gun.rotation.x, -er, er)
	if turret_cs:
		turret_cs.rotation.y = turret.rotation.y


## The way a round of `w` has to leave `from` to come down on `aim`.
static func wanted_dir(from: Vector3, aim: Vector3, w: Dictionary) -> Vector3:
	var spd := float(w.get("speed", 0.0))
	if spd > 1.0 and float(w.get("grav", 0.0)) > 0.0 and str(w.get("kind", "")) != "atgm":
		return ballistic_dir(from, aim, spd, G * float(w.get("grav", 1.0)))
	return (aim - from).normalized()


## The way a round leaves this muzzle now. A person's turret has a fire computer: once the barrel is within GUN_HELP of
## the crosshair, the round goes to the crosshair (from the muzzle itself, which sits beside or below the sight).
func shot_dir(m: Node3D, w: Dictionary, aim: Vector3, help := GUN_HELP) -> Vector3:
	var along := -m.global_basis.z
	if aim.distance_to(m.global_position) < 5.0 or str(w.get("kind", "")) in ["atgm", "ir_missile", "bomb"]:
		return along
	var want := wanted_dir(m.global_position, aim, w)
	var ang := along.angle_to(want)
	return want if ang <= deg_to_rad(help) else along.slerp(want, deg_to_rad(help) / ang).normalized()


func has_fire_computer() -> bool:
	return int(owner_peer) != 0 and turret != null and float(data.get("turret_speed", 0.0)) > 0.0


## For the ring on the HUD: where the round would come down, at the crosshair's distance. (It showed where the barrel
## points, and a barrel is lifted for the drop: with the gunship's 105 mm the ring hung far above the crosshair for ever.)
func hit_point(aim: Vector3) -> Vector3:
	var ms: Array = weapons[slot]["muzzles"] if slot < weapons.size() else []
	var pods: bool = int(owner_peer) != 0 and str(data["kind"]) == "heli" and slot < weapons.size() and weapons[slot].get("fixed", false)
	if ms.is_empty() or not is_instance_valid(ms[0]) or not (pods or has_fire_computer()):
		return gun_point(maxf(50.0, global_position.distance_to(aim)))
	var m: Node3D = ms[0]
	var w: Dictionary = weapons[slot]["w"]
	var want := wanted_dir(m.global_position, aim, w)
	var out := shot_dir(m, w, aim, 15.0 if pods else GUN_HELP)          # (a helicopter's rocket pods: ballistics.fire)
	if want.angle_to(out) < 0.0005:
		return aim
	return m.global_position + Quaternion(want, out) * (aim - m.global_position)


## The direction to fire at `speed` from `from` so gravity brings the round down on `to` (the low arc).
static func ballistic_dir(from: Vector3, to: Vector3, spd: float, g: float) -> Vector3:
	var d := to - from
	var flat := Vector2(d.x, d.z)
	var x := flat.length()
	if x < 1.0:
		return d.normalized()
	var y := d.y
	var v2 := spd * spd
	if g < 0.001 or spd < 1.0:
		return d.normalized()          # no gravity on it (guided missiles): straight at the point. (It divided by zero: 2.1.1)
	var disc := v2 * v2 - g * (g * x * x + 2.0 * y * v2)
	var ang := 0.0
	if disc < 0.0:
		ang = PI / 4.0
	else:
		ang = atan((v2 - sqrt(disc)) / (g * x))
	var h := flat.normalized()
	return Vector3(h.x * cos(ang), sin(ang), h.y * cos(ang)).normalized()


## Where the gun is pointing right now (for the second crosshair on the HUD), out to `dist` metres.
func gun_point(dist: float) -> Vector3:
	if slot < weapons.size():
		var ms: Array = weapons[slot]["muzzles"]
		if not ms.is_empty() and is_instance_valid(ms[0]):
			var m: Node3D = ms[0]
			return m.global_position - m.global_basis.z * dist
	return global_position - global_basis.z * dist


func aim_point() -> Vector3:
	return ctl.get("aim", global_position - global_basis.z * 100.0)


func turret_basis() -> Basis:
	if turret:
		return turret.global_basis
	return global_basis


func is_turret_shape(shape_idx: int) -> bool:
	if turret_cs == null:
		return false
	return shape_owner_get_owner(shape_find_owner(shape_idx)) == turret_cs


func armor_mul() -> float:
	return 1.0 + 0.12 * int(upg.get("armor", 0))


# ---------------------------------------------------------------- missiles, locks and flares
func _update_lock(dt: float) -> void:
	if slot >= weapons.size():
		return
	var w: Dictionary = weapons[slot]["w"]
	if str(w.get("kind", "")) != "ir_missile":
		lock_target = 0
		lock_t = 0.0
		return
	var aim: Vector3 = ctl.get("aim", Vector3.ZERO)
	var cand = battle.lock_candidate(self, aim, float(w.get("range", 3000.0)))
	var cid: int = cand.uid if cand else 0
	if cid != 0 and cid == lock_target:
		lock_t += dt
	else:
		lock_target = cid
		lock_t = 0.0


func locked_target() -> int:
	if lock_target != 0 and slot < weapons.size() and lock_t >= float(weapons[slot]["w"].get("lock", 1.0)):
		return lock_target
	return 0


func lock_state() -> int:
	if lock_target == 0:
		return 0
	return 2 if locked_target() != 0 else 1


func _pop_flares() -> void:
	flare_cd = 9.0
	flare_t = 3.0
	if battle.fx:
		battle.fx.flares(model)
	battle.net_event("flares", [uid])


## A missile chasing this aircraft: flares fool most of them (checked once per missile).
func flare_decoy(s: Dictionary) -> bool:
	missile_warn = 0.5
	if flare_t <= 0.0 or s.get("flare_checked", false):
		return false
	s["flare_checked"] = true
	return randf() < 0.8


# ---------------------------------------------------------------- damage
func take_damage(amount: float, attacker: int, weapon_id: String, how: String = "") -> void:
	if not alive or remote or amount <= 0.0:
		return
	if spawn_safe > 0.0 and how != "flood":
		return
	if has_meta("boss") and how in ["crash", "bounds", "flood", "ram"]:
		# a boss can't beat itself: it has to be shot down (the Goat Ace bounces off the ground like a person's jet)
		if how == "crash" and str(data["kind"]) == "jet":
			_jet_bounce(0.0)
		return
	if owner_peer != 0 and battle.goat_war and battle.goat_war.people_safe():
		return          # the finale's show: people are watching the cutscene, nothing can hurt them
	if owner_peer != 0 and how != "flood" and how != "fall" and how != "bounds":
		amount *= float(battle.people_damage)      # people take less than bots: kids get time to react
	if battle.goat_war:
		amount *= battle.goat_war.damage_mul(self, attacker)       # evolved goats are tougher and hit harder
	hp -= amount
	if attacker != 0:
		last_attacker = attacker
	if hp > 0.0:
		_crew_bleat()
	battle.on_damage(self, amount, attacker, weapon_id, how)
	if hp <= 0.0:
		hp = 0.0
		battle.unit_killed(self, last_attacker if attacker == 0 else attacker, weapon_id, how)


## The goats inside complain when their vehicle is hit and survives (the owner: "when it's getting shot by the 30 mm...
## they start making sounds too, because that would be funny"). Only sound, so every computer does its own.
var _bleat_snd_t := 0.0

func _crew_bleat() -> void:
	if battle.goat_war == null or team != int(battle.goats_team) or empty:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now < _bleat_snd_t:
		return
	_bleat_snd_t = now + randf_range(0.9, 1.6)
	var p := global_position + Vector3(0, float(data["box_y"]) + 1.0, 0)
	var badly := hp < max_hp * 0.4
	Sfx.play3d("goat_baah" if badly and randf() < 0.5 else "goat_hurt", p, 3.0, randf_range(0.85, 1.2))
	if randf() < 0.5:
		Sfx.play3d("goat_bleat", p + Vector3(0.5, 0, 0.5), 2.0, randf_range(1.0, 1.25))      # a second goat in there


## Blow it up (host and Wi-Fi copies alike: `big` = the ammunition went up and threw the turret off).
var _quiet_wreck := false


func wreck(big: bool) -> void:
	if not alive and wreck_t > 0.0:
		return
	alive = false
	wreck_t = 0.01
	ctl["fire"] = false
	if _engine_snd:
		_engine_snd.stop()
	if _models_script():
		var M = _models_script()
		if M.has_method("set_wrecked"):
			M.set_wrecked(model)
	var p := global_position + Vector3(0, float(data["box_y"]), 0)
	if battle.fx and not _quiet_wreck:
		battle.fx.explosion(p, Vector3.UP, 4.0 if not big else 5.0, "vehicle")     # it leaves a burning wreck by itself
	if battle.fx:
		for e in _spray:
			battle.fx.set_spray(e, 0.0, "dirt")
		if _exhaust:
			battle.fx.set_exhaust(_exhaust, 0.0, 1.0)
	if not _quiet_wreck:
		Sfx.play3d("vehicle_explode", p)
		battle.shake_at(p, 4.0)
	if big and turret and not air:
		_toss_turret()
	if remote:
		return
	if air:
		gravity_scale = 1.0
		angular_damp = 0.3
		angular_velocity += Vector3(randf_range(-1, 1), randf_range(1.5, 3.0), randf_range(-1, 1))
	else:
		linear_velocity *= 0.3


func _toss_turret() -> void:
	var t := turret
	var xf := t.global_transform
	var body := RigidBody3D.new()
	body.mass = mass * 0.3
	body.collision_layer = 2
	body.collision_mask = 1 | 2
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = data.get("turret_box", Vector3(2, 0.8, 2.5))
	cs.shape = bs
	cs.position.y = 0.4
	body.add_child(cs)
	battle.add_child(body)
	body.global_transform = xf
	t.get_parent().remove_child(t)
	body.add_child(t)
	t.transform = Transform3D.IDENTITY
	body.linear_velocity = Vector3(randf_range(-4, 4), randf_range(12, 18), randf_range(-4, 4))
	body.angular_velocity = Vector3(randf_range(-3, 3), randf_range(-5, 5), randf_range(-3, 3))
	if turret_cs:
		turret_cs.disabled = true
	turret = null
	gun = null
	get_tree().create_timer(45.0).timeout.connect(body.queue_free)


func _wreck_step(dt: float) -> void:
	wreck_t += dt
	if air and wreck_t < 30.0:
		# a falling aircraft explodes when it hits the ground
		var gh: float = battle.terrain.height_at(global_position.x, global_position.z)
		if global_position.y < maxf(gh, battle.terrain.water_level) + 2.0 and not get_meta("crashed", false):
			set_meta("crashed", true)
			var p := global_position
			if battle.fx:
				battle.fx.explosion(p, Vector3.UP, 4.0, "water" if p.y < battle.terrain.water_level + 1.0 else "he")
				battle.fx.wreck_fire(p, 2.0, 40.0)
			Sfx.play3d("explosion_big", p)
			battle.wreck_crashed(self, p)
	if wreck_t > 50.0:
		queue_free()


func _bounds(dt: float) -> void:
	var lim := GD.BATTLE_SIZE * 0.5 + (650.0 if str(data["kind"]) == "jet" else 150.0)
	var p := global_position
	if absf(p.x) > lim or absf(p.z) > lim:
		oob_t += dt
		if oob_t > 10.0 and not air:      # (2.1.0: aircraft are never destroyed for leaving: they're turned back, see _jet / _heli)
			take_damage(max_hp * 2.0, 0, "bounds", "bounds")
	else:
		oob_t = 0.0


## Heavy vehicles flatten trees in their way (a jeep just crashes into them).
func _knock_trees(dt: float) -> void:
	_tree_t -= dt
	if _tree_t > 0.0 or mass < 15000.0 or absf(speed) < 1.5:
		return
	_tree_t = 0.1
	var box: Vector3 = data["box"]
	var near: Array = battle.terrain.trees_near(global_position, box.z * 0.5 + 2.0)
	var inv := global_transform.affine_inverse()
	for ti in near:
		var tp: Vector3 = battle.terrain.trees[ti]["p"]
		var l := inv * tp
		var r := float(battle.terrain.trees[ti]["r"])
		if absf(l.x) < box.x * 0.5 + r + 0.7 and absf(l.z) < box.z * 0.5 + r + 0.9:
			if battle.terrain.knock_tree(ti, linear_velocity):
				battle.net_event("tree", [battle.terrain.trees[ti]["p"], linear_velocity])


## Driving over an enemy soldier.
func _run_over(dt: float) -> void:
	_runover_t -= dt
	if _runover_t > 0.0 or absf(speed) < 3.0 or empty:
		return
	_runover_t = 0.15
	var box: Vector3 = data["box"]
	var inv := global_transform.affine_inverse()
	for u in battle.units_near(global_position, box.z * 0.6 + 1.0):
		if u.is_vehicle or not u.alive or u == self:
			continue
		var l: Vector3 = inv * u.global_position
		if absf(l.x) < box.x * 0.5 + 0.3 and absf(l.z) < box.z * 0.5 + 0.3 and l.y < 2.5:
			if int(u.team) != team:
				u.take_damage(999.0, uid, "roadkill", "roadkill")
			else:
				u.nudge(global_basis.x * signf(l.x if absf(l.x) > 0.01 else 1.0) * 6.0)


# ---------------------------------------------------------------- Wi-Fi copies
## The host's snapshot of this vehicle, packed small (42 bytes): position, rotation, turret, gun, health,
## speed, flags (wrecked, empty, missile coming, lock), where it aims, weapon slot, rotor.
const SNAP_BYTES := 42


func pack(b: StreamPeerBuffer) -> void:
	var p := global_position
	var q := global_basis.get_rotation_quaternion()
	b.put_float(p.x)
	b.put_float(p.y)
	b.put_float(p.z)
	b.put_half(q.x)
	b.put_half(q.y)
	b.put_half(q.z)
	b.put_half(q.w)
	b.put_half(wrapf(turret.rotation.y, -PI, PI) if turret else 0.0)
	b.put_half(gun.rotation.x if gun else 0.0)
	b.put_u8(int(clampf(hp / max_hp, 0.0, 1.0) * 255.0))
	b.put_half(clampf(speed, -400.0, 400.0))
	var flags := 0
	if not alive:
		flags |= 1
	if empty:
		flags |= 2
	if missile_warn > 0.0:
		flags |= 4
	flags |= lock_state() << 3
	if spawn_safe > 0.0:
		flags |= 32
	if armed > 0.0:
		flags |= 64          # (2.1.8; older versions ignore it)
	b.put_u8(flags)
	var a := aim_point()
	b.put_float(a.x)
	b.put_float(a.y)
	b.put_float(a.z)
	b.put_u8(slot)
	b.put_u8(int(clampf(rotor, 0.0, 1.0) * 255.0))


## A friend's copy reads the host's snapshot. Returns false if the numbers make no sense.
func unpack(b: StreamPeerBuffer, t: float) -> bool:
	var p := Vector3(b.get_float(), b.get_float(), b.get_float())
	var q := Quaternion(b.get_half(), b.get_half(), b.get_half(), b.get_half())
	var ty := b.get_half()
	var gp := b.get_half()
	var h := b.get_u8()
	var sp := b.get_half()
	var flags := b.get_u8()
	var a := Vector3(b.get_float(), b.get_float(), b.get_float())
	var sl := b.get_u8()
	var ro := b.get_u8()
	if not p.is_finite() or not a.is_finite() or not is_finite(ty) or not is_finite(gp) or not is_finite(sp) or q.length() < 0.5 or not q.is_finite():
		return false
	if p.length() > 50000.0:
		return false
	_snaps.append([t, p, q.normalized(), ty, gp])
	if _snaps.size() > 8:
		_snaps.pop_front()
	var hp_was := hp
	hp = float(h) / 255.0 * max_hp
	speed = sp
	empty = (flags & 2) != 0
	if hp < hp_was - 1.0 and hp > 0.0 and (flags & 1) == 0 and _snaps.size() > 1:
		_crew_bleat()          # a friend's copy: the same complaint
	missile_warn = 0.5 if (flags & 4) != 0 else 0.0
	_remote_lock = (flags >> 3) & 3
	spawn_safe = 1.0 if (flags & 32) != 0 else 0.0
	if (flags & 64) == 0:
		armed = 0.0
	elif armed <= 0.0:
		armed = 1.0 if is_jet() else GD.ARM_TIME
		armed_for = 0.0
	ctl["aim"] = a
	slot = clampi(sl, 0, maxi(0, weapons.size() - 1))
	rotor = float(ro) / 255.0
	if (flags & 1) != 0 and alive:
		if _snaps.size() == 1:
			global_position = p          # a wreck that was there before I joined: where it lies, not the map's middle
			_quiet_wreck = true          # ... and no bang for it
		wreck(false)
		_quiet_wreck = false
	return true


var _remote_lock := 0


func remote_lock_state() -> int:
	return _remote_lock


func _remote_step(_dt: float) -> void:
	if armed > 0.0:          # the countdown on a friend's screen (the host decides)
		armed_for += _dt
		if not is_jet():
			armed = maxf(0.05, armed - _dt)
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
	var t := clampf((rt - float(a[0])) / span, 0.0, 2.5)
	var pos: Vector3 = (a[1] as Vector3).lerp(b[1], t)
	var rot: Quaternion = (a[2] as Quaternion).slerp(b[2], minf(t, 1.0))
	global_transform = Transform3D(Basis(rot), pos)
	if has_fire_computer() and battle.my_unit() == self and battle.cam_rig:
		# your own gun on a friend's screen: it follows your mouse at once, as it does at the host's, not a moment later
		ctl["aim"] = battle.cam_rig.aim
		slot = clampi(battle.my_slot, 0, weapons.size() - 1)
		_aim_turret(_dt)
	else:
		if turret:
			turret.rotation.y = lerp_angle(float(a[3]), float(b[3]), minf(t, 1.0))
		if gun:
			gun.rotation.x = lerpf(float(a[4]), float(b[4]), minf(t, 1.0))
	if turret_cs and turret:
		turret_cs.rotation.y = turret.rotation.y
	if _engine_snd:
		Sfx.set_engine(_engine_snd, 0.25 + 0.75 * clampf(absf(speed) / float(data["max_speed"]), 0.0, 1.0), 0.5)


func _animate(dt: float) -> void:
	if model == null:
		return
	_anim["speed"] = speed
	_anim["turn"] = angular_velocity.y
	_anim["steer"] = float((ctl.get("move", Vector2.ZERO) as Vector2).x)
	_anim["wheel_offsets"] = wheel_offsets
	_anim["steer_axles"] = int(data.get("steer_axles", 1))
	_anim["rotor"] = rotor if alive else maxf(0.0, rotor - dt * 0.3)
	_anim["throttle"] = absf(float((ctl.get("move", Vector2.ZERO) as Vector2).y))
	_anim["afterburner"] = clampf((jet_set - float(data.get("cruise", 200.0))) / 80.0, 0.0, 1.0) if str(data["kind"]) == "jet" else 0.0
	_anim["gear"] = false
	if str(data["kind"]) == "heli" and alive:
		rotor = 1.0 if remote else rotor
	var M = _models_script()
	if M:
		if M.has_method("animate_vehicle"):
			M.animate_vehicle(model, _anim, dt)


static var _models_cache = null


## The models script, or null while it's missing or broken (then plain boxes stand in). --no-models for tests.
static func _models_script():
	if _models_cache == null and ResourceLoader.exists(MODELS_PATH) and not Settings.has_arg("no-models"):
		var m = load(MODELS_PATH)
		_models_cache = m if m and m.can_instantiate() else false
	return _models_cache if _models_cache else null


func nudge(_v: Vector3) -> void:
	pass


static func set_render_layer(n: Node, layer: int) -> void:
	if n is VisualInstance3D:
		(n as VisualInstance3D).layers = 1 << (layer - 1)
	for c in n.get_children():
		set_render_layer(c, layer)
