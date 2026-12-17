extends RefCounted
## A bot's brain: it fills in the same controls a person's keys and mouse would (ctl), so bots drive,
## fly and shoot with exactly the same physics and weapons as people.
## skill 0..1: how well it leads moving targets and how steady its aim is (factions differ).

const GD := preload("res://scripts/data/game_data.gd")
const VehicleScript := preload("res://scripts/battle/vehicle.gd")

var battle: Node
var unit: Node
var skill := 0.5
var goal := Vector3.ZERO
var goal_flag := -1
var target: Node = null
var _think_t := 0.0
var _offset := Vector3.ZERO
var _last_pos := Vector3.ZERO
var _stuck_t := 0.0
var _unstick_t := 0.0
var _prog_d := 1e9        # the closest this vehicle has come to its goal lately, and when it last got closer
var _prog_t := 0.0
var _unstick_steer := 1.0
var _err := Vector3.ZERO
var _err_goal := Vector3.ZERO
var _err_t := 0.0
var _burst_t := 0.0
var _strafe := 1.0
var _strafe_t := 0.0
var _jet_break := 0.0
var _orbit := 0.0
var _repair: Node = null
var _react := 0.0
var _avoid_t := 0.0
var _avoid_dir := Vector3.FORWARD
var _rng := RandomNumberGenerator.new()
var _weak_pref := false          # against a monster: aim at its glowing weak spot (better bots more often)
var _ram: Node = null            # a badly damaged heavy vehicle drives straight into a lighter enemy one
var _last_stand := false         # surrounded and nearly done for: hold B (vehicle.gd counts the 2 seconds)
var _boom_was := false


func setup(b: Node, u: Node, sk: float) -> void:
	battle = b
	unit = u
	skill = clampf(sk, 0.05, 1.0)
	_rng.randomize()
	_offset = Vector3(_rng.randf_range(-8, 8), 0, _rng.randf_range(-8, 8))
	_orbit = _rng.randf() * TAU
	_last_pos = u.global_position


func update(dt: float) -> void:
	if unit == null or not is_instance_valid(unit) or not unit.alive:
		return
	_think_t -= dt
	_shell_t -= dt          # (always counts down, so a bot shelling a statue between fights fires as soon as it's aimed)
	if _think_t <= 0.0:
		_think_t = _rng.randf_range(0.35, 0.65)
		_think()
	_err_t -= dt
	if _err_t <= 0.0:
		_err_t = _rng.randf_range(0.5, 1.1)
		_err_goal = Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-0.5, 1), _rng.randf_range(-1, 1))
	_err = _err.lerp(_err_goal, minf(1.0, dt * 2.0))
	unit.ctl["boom"] = false
	if not unit.is_vehicle:
		_soldier(dt)
	else:
		match str(unit.data["kind"]):
			"ground": _ground(dt)
			"heli": _heli(dt)
			"jet": _jet(dt)
		if _last_stand and unit.can_last_stand():
			unit.ctl["boom"] = true


# ---------------------------------------------------------------- deciding
func _think() -> void:
	if unit.has_meta("post"):
		# City Assault defender: hold this window, roof or street corner (until the floor under it is gone)
		goal_flag = -1
		goal = unit.get_meta("post")
		if unit.global_position.y < goal.y - 3.0:
			unit.remove_meta("post")      # fell out of the building: fight on from the street
	elif battle.goat_war:
		# Goat War: our side goes for the statue and the hostages (fighting goats on the way); goats guard them
		goal_flag = -1
		goal = battle.goat_war.bot_goal(unit)
		# to free hostages you have to be right by the pen: no wandering off to the side there
		goal += _offset * (0.1 if battle.goat_war.goal_is_pen(unit) else 1.0)
	elif battle.force:
		# Force on Force: head for the nearest enemy (the front line), or their base
		goal_flag = -1
		goal = battle.front_goal(int(unit.team), unit.global_position) + _offset
	else:
		goal_flag = battle.pick_flag(unit.team, unit.global_position, goal_flag)
		goal = battle.flag_pos(goal_flag) + _offset
	# main gun empty: drive back to a flag we hold, or the base, to reload
	if unit.weapons.size() > 0 and battle.out_of_ammo(unit.weapons[0]) and not unit.air:
		# the nearest base, held flag, ammo carrier or airdrop
		goal = battle.resupply.nearest_refill(unit)[0] if battle.resupply else battle.terrain.bases[int(unit.team)]
	var rng := _range()
	var before := target
	target = battle.find_target(unit, rng)
	if target != before and target != null:
		_react = 0.5 + (1.0 - skill) * 1.4     # seconds to react to a new target (people get a chance to see it coming)
		_weak_pref = target.get("is_monster") == true and _rng.randf() < 0.25 + skill * 0.5
	_repair = null
	if not unit.is_vehicle and unit.cls == "engineer" and target == null:
		_repair = battle.damaged_friend_near(unit, 60.0)
	if unit.is_vehicle and not unit.air:
		_last_ditch()
	_pick_slot()


## Ground vehicles in a bad way: ram a much lighter enemy vehicle close by, or, nearly destroyed with enemies
## all round, make a last stand (not often: it costs the vehicle).
func _last_ditch() -> void:
	if _ram and (not is_instance_valid(_ram) or not _ram.alive or unit.global_position.distance_to(_ram.global_position) > 90.0):
		_ram = null
	var share: float = unit.hp / unit.max_hp
	if share < 0.45 and _ram == null and target and is_instance_valid(target) and target.is_vehicle and not target.air \
			and target.get("is_monster") != true and float(target.mass) < float(unit.mass) * 0.6 \
			and unit.global_position.distance_to(target.global_position) < 70.0 and _rng.randf() < 0.3 + skill * 0.4:
		_ram = target
	if _last_stand or not unit.can_last_stand() or share > 0.25:
		return
	var r: float = float(GD.last_stand_blast(float(unit.mass))[0]) * 0.75
	var score := 0
	for e in battle.units_near(unit.global_position, r):
		if e.alive and int(e.team) != int(unit.team) and e.get("is_monster") != true:
			score += 2 if e.is_vehicle else 1
	if score >= 3 and _rng.randf() < 0.2 + skill * 0.3:
		_last_stand = true


func _range() -> float:
	if unit.has_meta("post"):
		var base := 280.0 if not unit.is_vehicle else 1100.0
		return base * (3.0 if not unit.is_vehicle and unit.cls == "scout" else 1.0)
	if not unit.is_vehicle:
		return 140.0 if unit.cls != "scout" else 420.0
	match str(unit.data["kind"]):
		"jet": return 3500.0
		"heli": return 1500.0
	return 1100.0 if unit.data.get("role", "") != "aa" else 2600.0


func _pick_slot() -> void:
	var s := 0
	var t := target
	if t == null or not is_instance_valid(t):
		unit.ctl["slot"] = 0
		return
	var d: float = unit.global_position.distance_to(t.global_position)
	var t_heavy: bool = t.is_vehicle and float(t.data.get("armor", [0])[0]) >= 100.0
	var t_veh: bool = t.is_vehicle
	var t_air: bool = t.air
	if not unit.is_vehicle:
		match unit.cls:
			"heavy": s = 1 if t_veh and d < 350.0 else 0
			"assault": s = 1 if (t_veh and not t_air and d < 250.0) else 0
			"scout": s = 1 if d < 80.0 else 0
			"engineer":
				s = 2 if t_veh and d < 900.0 else 0
				if t_veh and not t_air and d < 18.0 and unit.weapons.size() > 3 and not _out_of_ammo(3) and not battle.has_satchel(int(unit.uid)):
					s = 3     # close enough to throw a satchel charge
		if s < unit.weapons.size() and _out_of_ammo(s):
			s = 0
	else:
		match str(unit.kind):
			"mbt": s = 0 if t_veh else (1 if d > 250.0 else 2)
			"light_tank": s = 0 if t_veh or d > 300.0 else 1
			"ifv": s = 1 if t_heavy and not _out_of_ammo(1) else (0 if t_veh or d > 300.0 else 2)
			"apc", "jeep": s = 0
			"spaag": s = 1 if t_air and d > 1200.0 and not _out_of_ammo(1) else 0
			"attack_heli": s = 2 if t_heavy and not _out_of_ammo(2) else (1 if t_veh else 0)
			"scout_heli": s = 1 if t_veh and not t_air else 0
			"fighter": s = 1 if t_air and d > 600.0 and not _out_of_ammo(1) else 0
			"attack_jet": s = 0
	unit.ctl["slot"] = clampi(s, 0, unit.weapons.size() - 1)


func _out_of_ammo(s: int) -> bool:
	if s >= unit.weapons.size():
		return true
	var st: Dictionary = unit.weapons[s]
	return int(st["mag"]) <= 0 and int(st["reserve"]) == 0


## Where to aim at the target: its middle, led by how long the round takes to get there, plus an aiming
## error that shrinks with skill and grows with distance.
func _aim_at(t: Node) -> Vector3:
	var tp: Vector3 = t.global_position + Vector3(0, float(t.data.get("box_y", 1.0)) if t.is_vehicle else 1.2, 0)
	if t.get("is_monster") == true:
		tp = t.weak_point() if _weak_pref else t.center()
	var me: Vector3 = unit.global_position
	var d := me.distance_to(tp)
	var w: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]["w"]
	var spd := maxf(50.0, float(w.get("speed", 800.0)))
	var guided := str(w.get("kind", "")) in ["atgm", "ir_missile"]
	if not guided:
		var tv: Vector3 = t.linear_velocity
		var mv: Vector3 = unit.linear_velocity if unit.air else Vector3.ZERO
		tp += (tv - mv) * (d / spd) * (0.45 + 0.55 * skill)
	var err := d * (0.03 * (1.25 - skill)) + (1.0 - skill) * 1.5
	if guided:
		err *= 0.2
	return tp + _err * err


## True when the gun points close enough to where the round has to go.
func _aligned(aim: Vector3, tol_deg: float) -> bool:
	var s: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]
	var ms: Array = s["muzzles"]
	if ms.is_empty() or not is_instance_valid(ms[0]):
		return true
	var m: Node3D = ms[0]
	var w: Dictionary = s["w"]
	var want := (aim - m.global_position).normalized()
	if float(w.get("grav", 0.0)) > 0.0 and str(w.get("kind", "")) in ["shell", "bullet", "flak", "rocket", "grenade"]:
		want = VehicleScript.ballistic_dir(m.global_position, aim, maxf(50.0, float(w.get("speed", 800.0))), 9.8 * float(w.get("grav", 1.0)))
	return rad_to_deg((-m.global_basis.z).angle_to(want)) < tol_deg


## (--probe-statue) degrees between where the gun points and where it should point.
func _aim_err(aim: Vector3) -> float:
	var s: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]
	var ms: Array = s["muzzles"]
	if ms.is_empty() or not is_instance_valid(ms[0]) or aim == Vector3.ZERO:
		return -1.0
	var m: Node3D = ms[0]
	var w: Dictionary = s["w"]
	var want := VehicleScript.ballistic_dir(m.global_position, aim, maxf(50.0, float(w.get("speed", 800.0))), 9.8 * float(w.get("grav", 1.0)))
	return rad_to_deg((-m.global_basis.z).angle_to(want))


## Nothing solid (ground, rocks, buildings) between our gun and this point (the last 6 m don't count).
func _los_clear(aim: Vector3) -> bool:
	if aim == Vector3.ZERO:
		return false
	var from: Vector3 = unit.global_position + Vector3(0, 2.5, 0)
	var dir := aim - from
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * maxf(0.0, 1.0 - 6.0 / maxf(dir.length(), 6.0)), 1)
	return battle.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _can_fire() -> bool:
	var s: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]
	var w: Dictionary = s["w"]
	if str(w.get("kind", "")) == "ir_missile":
		return unit.has_method("locked_target") and unit.locked_target() != 0
	return true


func _fire_control(aim: Vector3, tol: float, dt: float) -> void:
	var fire := false
	if _react > 0.0:
		_react -= dt
		unit.ctl["fire"] = false
		return
	if target and is_instance_valid(target) and target.alive and _can_fire():
		var d: float = unit.global_position.distance_to(target.global_position)
		var w: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]["w"]
		if d <= float(w.get("range", 800.0)) * 1.05 and _aligned(aim, tol):
			fire = true
	# short bursts for automatic weapons, like a person would
	if fire:
		_burst_t += dt
		if _burst_t > 1.4:
			fire = false
			if _burst_t > 1.9:
				_burst_t = 0.0
	unit.ctl["fire"] = fire


## Fire at a place, not a unit (City Assault: a building with defenders inside): a round every few seconds.
var _shell_t := 0.0
var _los_t := 0.0
var _blocked := 0


func _fire_at_point(aim: Vector3, tol: float, dt: float) -> void:
	var fire := false
	if _shell_t <= 0.0 and _can_fire():
		var w: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]["w"]
		if unit.global_position.distance_to(aim) <= float(w.get("range", 800.0)) and _aligned(aim, tol):
			fire = true
			_shell_t = _rng.randf_range(2.0, 4.5) * (1.6 - skill)
	unit.ctl["fire"] = fire


# ---------------------------------------------------------------- soldiers
## A scout with a laser designator marks a ground vehicle, a statue or a barn for our bombers (a jet with guided
## bombs, or the gunship) when one is up: it stands still and holds the dot on it for a while.
var _lase_t := 0.0
var _lase_cool := 0.0
func _lase(dt: float, engaging: bool) -> bool:
	_lase_cool -= dt
	var ls := _slot_of("laser")
	if ls < 0:
		return false
	if _lase_t <= 0.0:
		if int(unit.ctl.get("slot", 0)) == ls:
			unit.ctl["slot"] = 0
		if _lase_cool > 0.0 or not battle.has_bomber(int(unit.team)):
			return false
		_lase_cool = 10.0
		var tp := Vector3.ZERO
		if engaging and not target.air and target.get("is_monster") != true \
				and unit.global_position.distance_to(target.global_position) < 900.0:
			tp = target.global_position
		elif battle.goat_war and int(unit.team) != int(battle.goats_team) and battle.goat_war.statue_point() != Vector3.ZERO:
			var sp: Vector3 = battle.goat_war.statue_point()
			if unit.global_position.distance_to(sp) < 800.0:
				tp = sp
		if tp == Vector3.ZERO:
			return false
		_lase_t = 12.0
		set_meta("lase_at", tp)
	_lase_t -= dt
	var at: Vector3 = get_meta("lase_at", Vector3.ZERO)
	if engaging and not target.air and target.get("is_monster") != true and unit.global_position.distance_to(target.global_position) < 900.0:
		at = target.global_position + Vector3(0, 1.0, 0)
	unit.ctl["slot"] = ls
	unit.ctl["aim"] = at
	unit.ctl["move"] = Vector2.ZERO
	unit.ctl["fire"] = true
	return true


func _soldier(dt: float) -> void:
	var p: Vector3 = unit.global_position
	var dest := goal
	var aim := Vector3.ZERO
	if _repair and is_instance_valid(_repair) and _repair.alive:
		dest = _repair.global_position
		unit.ctl["slot"] = 1
		if p.distance_to(dest) < 5.5:
			aim = _repair.global_position + Vector3(0, 1.0, 0)
			unit.ctl["aim"] = aim
			unit.ctl["move"] = Vector2.ZERO
			unit.ctl["fire"] = true
			return
	var engaging: bool = target != null and is_instance_valid(target) and target.alive
	if _lase(dt, engaging):
		return
	var charge: Vector3 = battle.satchel_pos(int(unit.uid))
	if charge != Vector3.INF:
		# a charge is out: back off to a safe distance, then set it off (B)
		var r_safe := float(GD.weapon("satchel")["blast_r"]) + 1.5
		var away := Vector3(p.x - charge.x, 0.0, p.z - charge.z)
		var boom: bool = away.length() >= r_safe or battle.satchel_age(int(unit.uid)) > 7.0
		unit.ctl["boom"] = boom and not _boom_was
		_boom_was = boom
		if not unit.has_meta("post") and away.length() < r_safe:
			dest = p + (away.normalized() if away.length() > 0.3 else Vector3.RIGHT) * 12.0
	else:
		_boom_was = false
	if engaging:
		aim = _aim_at(target)
	else:
		aim = Vector3(dest.x, battle.terrain.height_at(dest.x, dest.z) + 1.5, dest.z)
	unit.ctl["aim"] = aim
	# the goats' own ways of fighting (Goat War Front)
	var goat_charge := false
	var hold := false
	if battle.goat_war and str(unit.cls).begins_with("goat") and not unit.has_meta("post"):
		var gw = battle.goat_war
		if unit.hp < unit.max_hp * 0.3 and not unit.has_meta("post"):
			dest = gw.guard_pos()            # losing heart: back to the statue
		elif engaging and not target.is_vehicle and not target.air \
				and (str(unit.cls) in ["goat_grunt", "goat_king"] or float(unit.get_meta("charge_until", -1.0)) > float(battle.clock)) \
				and target.global_position.distance_to(p) < 55.0:
			dest = target.global_position    # CHARGE! (Grunts butt with their horns up close)
			goat_charge = true
		elif engaging and str(unit.cls) == "goat_gunner" and target.global_position.distance_to(p) < 260.0:
			hold = true                      # a Gunner plants itself and pins you down
		if str(unit.cls) == "goat_bleater" and engaging and float(battle.clock) > float(unit.get_meta("horn_t", 0.0)):
			unit.set_meta("horn_t", float(battle.clock) + _rng.randf_range(22.0, 34.0))
			gw.horn(unit)
	# knife and headbutt only (the Goat War finale): run right up to them; the headbutt once he's wobbling
	if unit.get_meta("melee", false) and engaging and not target.is_vehicle and target.global_position.distance_to(p) < 70.0 \
			and (battle.goat_war == null or battle.goat_war.duel_open()):
		dest = target.global_position
		goat_charge = true
		unit.ctl["slot"] = 1 if float(target.hp) <= 1.5 else 0
	var to_dest := dest - p
	to_dest.y = 0
	var dist := to_dest.length()
	var want := to_dest.normalized() if dist > (4.0 if not goat_charge else 0.5) else Vector3.ZERO
	if hold:
		want = Vector3.ZERO
	if unit.has_meta("post"):
		# hold the post: step back onto it if pushed off, never strafe
		want = to_dest.normalized() if dist > 0.8 else Vector3.ZERO
		var fh := Vector3(aim.x - p.x, 0, aim.z - p.z).normalized()
		var rh := Vector3(-fh.z, 0, fh.x)
		unit.ctl["move"] = Vector2(want.dot(rh), want.dot(fh)) * (0.5 if dist < 3.0 else 1.0)
		unit.ctl["sprint"] = false
		unit.ctl["jump"] = false
		if not engaging:
			var look: Vector3 = unit.get_meta("look", Vector3.ZERO)
			if look != Vector3.ZERO:
				unit.ctl["aim"] = look
		_fire_control(aim, 6.0, dt)
		return
	if engaging and not goat_charge and not hold:
		_strafe_t -= dt
		if _strafe_t <= 0.0:
			_strafe_t = _rng.randf_range(0.8, 2.0)
			_strafe = -_strafe
		var to_t: Vector3 = target.global_position - p
		to_t.y = 0
		var side := Vector3(-to_t.z, 0, to_t.x).normalized() * _strafe
		want = (want * 0.4 + side * 0.6).normalized() if dist > 4.0 else side
	var f := Vector3(aim.x - p.x, 0, aim.z - p.z).normalized()
	var r := Vector3(-f.z, 0, f.x)
	unit.ctl["move"] = Vector2(want.dot(r), want.dot(f))
	unit.ctl["sprint"] = (not engaging and dist > 30.0) or (goat_charge and dist > 10.0)
	unit.ctl["jump"] = _stuck(dt, 1.0) or (_rng.randf() < 0.003)
	if goat_charge and dist > 10.0:
		unit.ctl["aim"] = Vector3(dest.x, p.y + 1.4, dest.z)
		unit.ctl["fire"] = false             # running flat out (sprinting means not shooting)
		return
	_fire_control(aim, 6.0, dt)


# ---------------------------------------------------------------- tanks, cars, anti-air
func _ground(dt: float) -> void:
	var p: Vector3 = unit.global_position
	var engaging: bool = target != null and is_instance_valid(target) and target.alive
	var aim: Vector3 = _aim_at(target) if engaging else goal + Vector3(0, 2.0, 0)
	unit.ctl["aim"] = aim
	var dest := goal
	var ramming: bool = _ram != null and is_instance_valid(_ram) and _ram.alive
	if ramming:
		dest = _ram.global_position + _ram.linear_velocity * 0.6
	var threat := _monster_threat(p)
	if threat != Vector3.ZERO:
		dest = p + threat * 60.0         # a monster's slam is coming down here: get out of the way
	var to := dest - p
	to.y = 0
	var dist := to.length()
	var thr := 1.0
	var fp: Vector3 = battle.flag_pos(goal_flag) if goal_flag >= 0 else goal
	if dist < 10.0 or Vector2(fp.x - p.x, fp.z - p.z).length() < 9.0:
		thr = 0.0
	elif threat != Vector3.ZERO or ramming:
		thr = 1.0
	elif engaging:
		var td: float = p.distance_to(target.global_position)
		thr = 0.35 if td < 900.0 else 0.8
		if unit.data.get("role", "") == "aa":
			thr = 0.0 if target.air else 0.4
	# picking a way round water and cliffs takes many look-ups: redo it 4 times a second
	_avoid_t -= dt
	if _avoid_t <= 0.0:
		_avoid_t = 0.25
		_avoid_dir = _avoid(p, to.normalized() if dist > 0.1 else -unit.global_basis.z)
	var dir := _avoid_dir
	var local: Vector3 = unit.global_basis.inverse() * dir
	var steer := clampf(local.x * 2.5, -1.0, 1.0)
	if local.z > 0.2:      # behind us: turn hard
		steer = 1.0 if local.x >= 0.0 else -1.0
		thr = minf(thr, 0.4)
	thr *= 1.0 - 0.45 * absf(steer)
	# no closer to the goal for 15 s while trying to drive there (a wadi bank, a dune hollow): hop out of it,
	# the same "get unstuck" a person gets with U
	if engaging or ramming or dist < 40.0 or unit.air:
		_prog_d = 1e9
		_prog_t = 0.0
	elif dist < _prog_d - 8.0:
		_prog_d = dist
		_prog_t = 0.0
	else:
		_prog_t += dt
		if _prog_t > 15.0:
			_prog_t = 0.0
			_prog_d = 1e9
			battle.unstick_unit(unit, dest)
	if _unstick_t > 0.0:
		_unstick_t -= dt
		unit.ctl["move"] = Vector2(_unstick_steer, -1.0)
	else:
		if thr > 0.3 and _stuck(dt, 2.5):
			_unstick_t = 2.2
			_unstick_steer = -1.0 if _rng.randf() < 0.5 else 1.0
		unit.ctl["move"] = Vector2(steer, thr)
	var tol := 1.2 if str(unit.weapons[int(unit.ctl.get("slot", 0))]["w"].get("kind", "")) == "shell" else 4.0
	# Goat War: even mid-fight, our vehicles take turns (6 s in every 18) shelling the statue they're near
	# (every other turn once the goats have stopped coming: then the statue is all that's left to do)
	var statue_turn: bool = battle.goat_war != null and int(battle.clock / 6.0 + float(unit.uid)) % (2 if battle.goat_war.goats_stopped() else 3) == 0
	if (not engaging or statue_turn) and (battle.assault or battle.goat_war) and int(unit.team) == 1:
		var bp: Vector3 = battle.assault_aim(unit)
		if Settings.has_arg("probe-statue") and battle.goat_war and fmod(battle.clock + float(unit.uid) * 0.37, 5.0) < dt:
			var sp0: Vector3 = battle.goat_war.cur().get("pos", Vector3.ZERO)
			if sp0.distance_to(p) < 200.0:
				print("STATUEBOT %s d=%d dy=%.1f eng=%s turn=%s bp=%s aligned=%s can=%s slot=%d shell_t=%.1f err=%.1f los=%s" % [unit.kind, int(sp0.distance_to(p)), sp0.y - p.y,
					str(engaging), str(statue_turn), str(bp != Vector3.ZERO), str(_aligned(bp, tol * 2.0)) if bp != Vector3.ZERO else "-", str(_can_fire()), int(unit.ctl.get("slot", 0)), _shell_t, _aim_err(bp), str(_los_clear(bp))])
		if bp != Vector3.ZERO:
			# nobody in sight: knock the walls down where the defenders are hiding (HE if there is one)
			aim = bp
			unit.ctl["aim"] = aim
			if str(unit.kind) == "mbt" and unit.weapons.size() > 1 and not _out_of_ammo(1):
				unit.ctl["slot"] = 1
			if battle.goat_war:
				# a hill or rocks between us and the statue / barn for a few seconds: drive in close and shoot from there
				_los_t -= dt
				if _los_t <= 0.0:
					_los_t = 1.0
					_blocked = _blocked + 1 if not _los_clear(bp) else 0
					if _blocked >= 4:
						_blocked = 0
						unit.set_meta("close_in", float(battle.clock) + 30.0)
			_fire_at_point(aim, tol * 2.0, dt)
			return
	_fire_control(aim, tol, dt)


## A monster winding up an attack that will land on us: the way out (or ZERO). Better bots notice more often.
func _monster_threat(p: Vector3) -> Vector3:
	for m in battle.monsters:
		if not is_instance_valid(m) or not m.alive or m.action == "" or m.act_t >= m.act_wind:
			continue
		var z: Array = m.danger_zone()
		if z.is_empty():
			continue
		var c: Vector3 = z[0]
		var away := Vector3(p.x - c.x, 0.0, p.z - c.z)
		if away.length() < float(z[1]) + 6.0 and fmod(float(unit.uid) * 0.37, 1.0) < 0.35 + skill * 0.5:
			return away.normalized() if away.length() > 0.5 else Vector3.RIGHT
	return Vector3.ZERO


## Steer around deep water, cliffs and woods by testing a few headings ahead.
func _avoid(p: Vector3, want: Vector3) -> Vector3:
	var best := want
	var best_cost := 1e9
	var heavy: bool = unit.mass >= 15000.0
	var swim: bool = unit.data.get("amphibious", false)
	for ang in [0.0, -0.45, 0.45, -0.9, 0.9, -1.4, 1.4]:
		var d := want.rotated(Vector3.UP, ang)
		var cost := absf(ang) * 3.0
		for dist in [12.0, 26.0]:
			var q: Vector3 = p + d * dist
			var depth: float = battle.terrain.water_depth(q.x, q.z)
			if depth > 1.1 and not swim:
				cost += 40.0
			var h0: float = battle.terrain.height_at(p.x, p.z)
			var h1: float = battle.terrain.height_at(q.x, q.z)
			if absf(h1 - h0) / dist > 0.6:
				cost += 25.0
			if not heavy and battle.terrain.trees_near(q, 3.0).size() > 0:
				cost += 8.0
		if cost < best_cost:
			best_cost = cost
			best = d
	return best


func _stuck(dt: float, after: float) -> bool:
	var p: Vector3 = unit.global_position
	if p.distance_to(_last_pos) > 1.5:
		_last_pos = p
		_stuck_t = 0.0
		return false
	_stuck_t += dt
	if _stuck_t > after:
		_stuck_t = 0.0
		_last_pos = p
		return true
	return false


# ---------------------------------------------------------------- helicopters
func _heli(dt: float) -> void:
	var p: Vector3 = unit.global_position
	var gh: float = maxf(battle.terrain.height_at(p.x, p.z), battle.terrain.water_level)
	var ahead: Vector3 = p + Vector3(unit.linear_velocity.x, 0, unit.linear_velocity.z) * 3.0
	var gh2: float = maxf(battle.terrain.height_at(ahead.x, ahead.z), battle.terrain.water_level)
	var want_alt := maxf(gh, gh2) + 55.0
	var engaging: bool = target != null and is_instance_valid(target) and target.alive
	var aim: Vector3
	var fwd := 0.0
	var side := 0.0
	if engaging:
		aim = _aim_at(target)
		var flat := Vector2(target.global_position.x - p.x, target.global_position.z - p.z).length()
		fwd = 0.7 if flat > 950.0 else (-0.4 if flat < 380.0 else 0.0)
		_strafe_t -= dt
		if _strafe_t <= 0.0:
			_strafe_t = _rng.randf_range(2.0, 4.0)
			_strafe = -_strafe
		side = 0.5 * _strafe
		if target.air:
			want_alt = maxf(want_alt, target.global_position.y)
	elif battle.goat_war and battle.goat_war.goal_is_pen(unit):
		# Goat War: fly down to the hostage pen and hover low beside it (dropping our soldiers)
		var to2 := goal - p
		to2.y = 0
		var d2 := to2.length()
		aim = Vector3(goal.x, gh + 6.0, goal.z)
		fwd = 1.0 if d2 > 120.0 else (0.5 if d2 > 25.0 else 0.0)
		if d2 < 160.0:
			want_alt = maxf(gh, gh2) + 12.0
	else:
		var to := goal - p
		to.y = 0
		var dist := to.length()
		aim = Vector3(goal.x, want_alt, goal.z)
		if dist < 200.0:
			_orbit += dt * 0.15
			aim = goal + Vector3(cos(_orbit), 0, sin(_orbit)) * 260.0
			aim.y = want_alt
		fwd = 1.0 if dist > 150.0 else 0.4
	# Goat War: nothing to shoot at? hover off the goat statue and rocket it
	var statue: Vector3 = battle.goat_war.statue_point() if battle.goat_war and int(unit.team) != int(battle.goats_team) else Vector3.ZERO
	if not engaging and statue != Vector3.ZERO:
		var sd := Vector2(statue.x - p.x, statue.z - p.z).length()
		aim = statue
		fwd = 0.6 if sd > 420.0 else (-0.4 if sd < 200.0 else 0.0)
		side = 0.0
	unit.ctl["aim"] = aim
	unit.ctl["move"] = Vector2(side, fwd)
	unit.ctl["up"] = clampf((want_alt - p.y) / 10.0, -1.0, 1.0)
	var s: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]
	var tol := 6.0 if str(s["w"].get("kind", "")) == "rocket" else 4.0
	if not engaging and statue != Vector3.ZERO:
		_fire_at_point(aim, tol * 2.0, dt)
		return
	_fire_control(aim, tol, dt)


# ---------------------------------------------------------------- jets
var _lgb_t := 0.0
func _slot_of(wid: String) -> int:
	for i in unit.weapons.size():
		if str(unit.weapons[i]["id"]) == wid:
			return i
	return -1


## The gunship flies itself round its circle (vehicle.gd): the crew only moves the circle towards the fight and
## picks a gun: the 105 for vehicles, statues and barns, the 40 and 30 for soldiers.
var _gs_pick_t := 0.0
func _gunship(dt: float) -> void:
	var c: Vector3 = unit.orbit_center
	var goal_p: Vector3 = goal
	var tgt = target if target != null and is_instance_valid(target) and target.alive and not target.air else null
	var aim := Vector3.ZERO
	if tgt:
		aim = tgt.global_position + Vector3(0, 1.0, 0)
		if _gs_pick_t <= 0.0:
			_gs_pick_t = 4.0
			unit.ctl["slot"] = 0 if tgt.is_vehicle else (1 if _rng.randf() < 0.5 else 2)
	elif battle.goat_war and int(unit.team) != int(battle.goats_team) and battle.goat_war.statue_point() != Vector3.ZERO:
		var sa: Vector3 = battle.goat_war.statue_aim(unit)
		aim = sa if sa != Vector3.ZERO else battle.goat_war.statue_point()
		unit.ctl["slot"] = 0
	_gs_pick_t -= dt
	var dot: Vector3 = battle.laser_spot(int(unit.team))
	if dot != Vector3.INF:
		aim = dot
		unit.ctl["slot"] = 0
	# slide the circle towards the fight
	var want_c: Vector3 = aim if aim != Vector3.ZERO else goal_p
	unit.ctl["move"] = Vector2(0, 1.0 if Vector2(want_c.x - c.x, want_c.z - c.z).length() > 150.0 else 0.0)
	unit.ctl["aim"] = aim if aim != Vector3.ZERO else want_c
	if aim == Vector3.ZERO:
		unit.ctl["fire"] = false
		return
	if tgt and int(unit.ctl.get("slot", 0)) > 0:
		_fire_control(aim, 8.0, dt)
	else:
		_fire_at_point(aim, 30.0, dt)


func _jet(dt: float) -> void:
	var p: Vector3 = unit.global_position
	var fwd: Vector3 = -unit.global_basis.z
	var gh: float = maxf(battle.terrain.height_at(p.x, p.z), battle.terrain.water_level)
	var agl := p.y - gh
	var engaging: bool = target != null and is_instance_valid(target) and target.alive
	var aim: Vector3
	var speed_want := float(unit.data["cruise"])
	_jet_break = maxf(0.0, _jet_break - dt)
	if unit.data.get("orbit", false):
		_gunship(dt)
		return
	# a teammate's laser dot and guided bombs on board (2.0.8): fly over high and let them go; they glide onto it
	var lgb := _slot_of("lgb")
	var dot: Vector3 = battle.laser_spot(int(unit.team)) if lgb >= 0 else Vector3.INF
	if dot != Vector3.INF and not (engaging and target.air) and unit.weapons[lgb]["mag"] > 0:
		var dflat := Vector2(dot.x - p.x, dot.z - p.z).length()
		aim = dot + Vector3(0, 450.0, 0)
		unit.ctl["slot"] = lgb
		unit.ctl["aim"] = aim
		unit.ctl["move"] = Vector2(0.0, clampf((speed_want - float(unit.jet_set)) / 20.0, -1.0, 1.0))
		unit.ctl["fire"] = dflat < 1000.0 and dflat > 150.0 and agl > 140.0 and _lgb_t <= 0.0
		if unit.ctl["fire"]:
			_lgb_t = 2.5
		_lgb_t -= dt
		return
	if lgb >= 0 and int(unit.ctl.get("slot", 0)) == lgb:
		unit.ctl["slot"] = 0
	if _jet_break > 0.0:
		aim = p + (fwd * Vector3(1, 0, 1)).normalized() * 600.0 + Vector3(0, 260.0, 0)
		speed_want = float(unit.data["max_speed"])
	elif engaging and target.air:
		aim = _aim_at(target)
		speed_want = float(unit.data["max_speed"]) * 0.85
	elif engaging:
		var tp: Vector3 = target.global_position
		var flat := Vector2(tp.x - p.x, tp.z - p.z).length()
		if flat > 2400.0:
			aim = tp + Vector3(0, 380.0, 0)
		else:
			aim = _aim_at(target)
		if agl < 170.0 or flat < 320.0:
			_jet_break = 5.0      # pull out of the dive and come round again
		if unit.kind == "attack_jet" and flat < 700.0 and flat > 250.0 and agl > 120.0:
			unit.ctl["slot"] = 1
	elif battle.goat_war and int(unit.team) != int(battle.goats_team) and battle.goat_war.statue_point() != Vector3.ZERO:
		# Goat War: dive on the goat statue like a ground target (bombs for the ground-attack jet)
		var sp: Vector3 = battle.goat_war.statue_point()
		var sflat := Vector2(sp.x - p.x, sp.z - p.z).length()
		aim = sp + Vector3(0, 380.0, 0) if sflat > 2400.0 else sp
		if agl < 170.0 or sflat < 320.0:
			_jet_break = 5.0
		if unit.kind == "attack_jet" and sflat < 700.0 and sflat > 250.0 and agl > 120.0:
			unit.ctl["slot"] = 1
		unit.ctl["aim"] = aim
		unit.ctl["move"] = Vector2(0.0, clampf((speed_want - float(unit.jet_set)) / 20.0, -1.0, 1.0))
		if _jet_break > 0.0:
			unit.ctl["fire"] = false
		else:
			_fire_at_point(aim, 25.0 if unit.ctl.get("slot", 0) == 1 and unit.kind == "attack_jet" else 6.0, dt)
		return
	else:
		_orbit += dt * 0.12
		var c := goal
		aim = c + Vector3(cos(_orbit), 0, sin(_orbit)) * 500.0
		aim.x = clampf(aim.x, -600.0, 600.0)
		aim.z = clampf(aim.z, -600.0, 600.0)
		aim.y = maxf(battle.terrain.height_at(aim.x, aim.z), 60.0) + 420.0
	unit.ctl["aim"] = aim
	unit.ctl["move"] = Vector2(0.0, clampf((speed_want - float(unit.jet_set)) / 20.0, -1.0, 1.0))
	var w: Dictionary = unit.weapons[int(unit.ctl.get("slot", 0))]["w"]
	var tol := 3.5 if str(w.get("kind", "")) != "bomb" else 25.0
	if _jet_break > 0.0:
		unit.ctl["fire"] = false
	else:
		_fire_control(aim, tol, dt)
	unit.ctl["flares"] = unit.missile_warn > 0.0 and _rng.randf() < 0.3 * skill
