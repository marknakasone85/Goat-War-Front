extends Node3D
## Goat War Front: one level of the campaign (battle.goat_war; cfg mode "goat", "level" = GD.GOAT_LEVELS index).
## The level is a line of SECTORS from our landing zone to the goats' HQ. Each sector has a giant goat STATUE
## (the goats worship it; while it stands they EVOLVE) and a PEN of human HOSTAGES. Smash the statue and free
## the hostages and the sector is LIBERATED: our soldiers can deploy there, and the goats fall back to the next
## one. Liberate the HQ (the last sector, by the goats' base) to win. People are Blue; the Horde is Red.
##
## The host runs the rules (statue damage, freeing, liberation, evolution) and sends the state to friends
## (battle._rpc_goat, state()/apply_state()); everybody draws the statues falling and the hostages running.

const GD := preload("res://scripts/data/game_data.gd")
const Props := preload("res://scripts/battle/goat_props.gd")

const FREE_TIME := 4.0           # seconds of standing by the pen (with no goat close) to break it open
const PEN_R := 11.0              # our soldiers within this of the pen's middle free the hostages
const PEN_R_VEHICLE := 24.0      # ...vehicles from a little further (they can't squeeze in among the people)
const PEN_GOAT_R := 12.0         # ...but not while a goat is this close to it
const EVO_RATE := 1.0 / 150.0    # evolution levels a second while the current sector's statue stands
const EVO_MAX := 3.0
const FALL_TIME := 2.6           # a statue's topple
const RUN_TIME := 14.0           # freed hostages run towards our lines for this long, then they're safe

var battle: Node
var level := {}
var sectors: Array = []          # see _add_sector
var current := 0                 # the first sector not liberated yet (= sectors.size() when all are)
var evo := 0.0                   # 0..EVO_MAX: the Horde's evolution (whole levels make goats tougher)
var won := false
var freed := 0
var total := 0
var _runners: Array = []         # [node, dir (Vector3), t]
var _sync_t := 0.0
var _changed := false
var _probe_t := 0.0
var _party_t := 0.0              # the victory celebration: seconds of fireworks left
var _fw_t := 0.0
var _sparks: Array = []          # [node, velocity, life]


func setup(b: Node, lv: Dictionary) -> void:
	battle = b
	level = lv
	name = "GoatWar"
	var t: Node = b.terrain
	var idx: Array = lv["sectors"]
	for k in idx.size():
		var at: Vector3 = t.flags[int(idx[k])]
		if k == int(lv.get("plaza_sector", -1)) and not t.town.is_empty():
			# a city: this sector's statue stands in the central plaza (its flag stays the place to deploy)
			var pz: Vector2 = t.town["plaza"]
			at = t.ground_point(pz.x, pz.y)
		_add_sector(at, int(idx[k]), false, int(lv.get("hostages", 6)))
	# the HQ: in front of the goats' base (Red's base faces +X, towards the battle)
	var hq: Vector3 = t.bases[0] + Vector3(85.0, 0, 0)
	_add_sector(t.ground_point(hq.x, hq.z), -1, true, int(lv.get("hostages", 6)) + 2)
	if lv.get("pyramids", false):
		_place_landmarks("pyramid", 3)
	if lv.get("comet", false):
		var cp: Vector3 = t.bases[0] + Vector3(-40.0, 0, 70.0)
		var comet := Props.comet()
		comet.position = t.ground_point(cp.x, cp.z) + Vector3(0, -2.0, 0)
		add_child(comet)
	for s in sectors:
		total += int(s["n"])
		if int(s["flag"]) >= 0:
			b.flag_owner[int(s["flag"])] = b.goats_team
			b.flag_prog[int(s["flag"])] = -1.0


## Big landmarks (Cairo's pyramids) on open ground: away from the flags, the bases, the town and each other.
func _place_landmarks(kind: String, count: int) -> void:
	var t: Node = battle.terrain
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var placed: Array = []
	for attempt in 200:
		if placed.size() >= count:
			break
		var p := Vector3(rng.randf_range(-520.0, 520.0), 0, rng.randf_range(-560.0, 560.0))
		var ok: bool = absf(p.z) > 380.0          # out on the flanks, clear of the fighting lanes
		for f in t.flags:
			if Vector2(p.x - f.x, p.z - f.z).length() < 160.0:
				ok = false
		for b in t.bases:
			if Vector2(p.x - b.x, p.z - b.z).length() < 220.0:
				ok = false
		for q in placed:
			if q.distance_to(p) < 170.0:
				ok = false
		if not t.town.is_empty() and t.town["rect"].grow(60.0).has_point(Vector2(p.x, p.z)):
			ok = false
		if not ok:
			continue
		placed.append(p)
		var size := 1.0 - 0.2 * placed.size() + 0.2
		var n: Node3D = Props.pyramid(size)
		n.position = t.ground_point(p.x, p.z) + Vector3(0, -3.0, 0)
		n.rotation.y = rng.randf_range(-0.2, 0.2)
		add_child(n)


func _add_sector(pos: Vector3, flag: int, hq: bool, n: int) -> void:
	var t: Node = battle.terrain
	var k := 2.1 if hq else 1.45
	var st := Props.statue(k)
	st.position = t.ground_point(pos.x, pos.z) + Vector3(0, -0.3, 0)
	st.rotation.y = -PI * 0.5            # the goat looks towards our side (+X)
	add_child(st)
	# the pen beside it, gate facing our side
	var side := 1.0 if pos.z < 0.0 else -1.0
	var pp := pos + Vector3(-6.0, 0, side * (23.0 if not hq else 40.0))      # on the flattened ground round the statue
	var pen := Props.pen(n)
	pen.position = t.ground_point(pp.x, pp.z)
	pen.rotation.y = -PI * 0.5
	add_child(pen)
	var hp := float(level.get("statue_hp", 3200.0)) * (2.5 if hq else 1.0)
	# the Horde's flag beside the statue (lowered when we liberate it, and ours goes up)
	var fp := pos + Vector3(10.0 * k, 0, -side * 14.0 * k)
	var banner := Props.goat_flag()
	banner.position = t.ground_point(fp.x, fp.z)
	banner.rotation.y = randf_range(-0.4, 0.4)
	add_child(banner)
	sectors.append({"flag_node": banner, "bonk_t": randf_range(3.0, 6.0), "pos": st.position, "flag": flag, "hq": hq, "k": k, "statue": st, "top": st.get_node("Top"),
		"hp": hp, "max": hp, "up": true, "fall_t": -1.0, "pen": pen, "pen_pos": pen.position, "n": n,
		"prog": 0.0, "open": false, "liberated": false})


# ---------------------------------------------------------------- what other code asks
func cur() -> Dictionary:
	return sectors[current] if current < sectors.size() else {}


## The sector the goats defend: the first one whose statue still stands (when a statue falls they lose heart and
## fall back to the next one, leaving the hostages to us).
func guard() -> Dictionary:
	for i in range(current, sectors.size()):
		if sectors[i]["up"]:
			return sectors[i]
	return cur()


func guard_pos() -> Vector3:
	var s := guard()
	return battle.terrain.bases[0] if s.is_empty() else s["pos"]


## A Bleater blows its war horn (host): every goat within 70 m charges for 9 seconds, some with a "BAAAH!".
func horn(u: Node) -> void:
	var p: Vector3 = u.global_position + Vector3(0, 1.8, 0)
	Sfx.play3d("goat_horn", p)
	battle.net_event("sfx", ["goat_horn", p])
	var n := 0
	for g in battle.units_near(u.global_position, 70.0):
		if g.alive and not g.is_vehicle and int(g.team) == int(battle.goats_team):
			g.set_meta("charge_until", float(battle.clock) + 9.0)
			n += 1
	if battle.radio and battle.radio.has_method("on_goat"):
		battle.radio.on_goat("horn", p)
	if Settings.has_arg("probe"):
		print("HORN %s: %d goats charge" % [u.pname, n])


func statue_center(s: Dictionary) -> Vector3:
	return (s["pos"] as Vector3) + Vector3(0, 8.0 * float(s["k"]), 0)


func level_now() -> int:
	return int(floorf(evo))


## Damage scaling from evolution: goats take less and hit harder at each level.
func damage_mul(u: Node, attacker: int) -> float:
	var lv := level_now()
	if lv <= 0:
		return 1.0
	if int(u.team) == int(battle.goats_team):
		return 1.0 - 0.1 * lv
	var au = battle.units.get(attacker)
	if au and is_instance_valid(au) and int(au.team) == int(battle.goats_team):
		return 1.0 + 0.12 * lv
	return 1.0


## Where the goats' soldiers and vehicles appear: behind the sector they hold (on their side, -X).
func goat_spawn(vehicle: bool, rng: RandomNumberGenerator) -> Transform3D:
	var t: Node = battle.terrain
	var s := guard()
	var c: Vector3 = t.bases[0] if s.is_empty() or s["hq"] else s["pos"]
	var back := 95.0 if vehicle else 70.0
	if not s.is_empty() and s["hq"]:
		back = 20.0
	for i in 16:
		var x: float = c.x - back - rng.randf_range(0.0, 40.0)
		var z: float = c.z + rng.randf_range(-60.0, 60.0)
		if t.water_depth(x, z) < 0.3 and t.in_battle_area(Vector3(x, 0, z)):
			var p: Vector3 = t.ground_point(x, z) + Vector3(0, 1.0 if not vehicle else 0.6, 0)
			if vehicle:
				var clear := true
				for u in battle.units_near(p, 7.0):
					if u.is_vehicle and u.alive:
						clear = false
						break
				if not clear:
					continue
			return Transform3D(Basis(Vector3.UP, t.base_yaw[0]), p)
	return Transform3D(Basis(Vector3.UP, t.base_yaw[0]), t.ground_point(c.x - back, c.z) + Vector3(0, 1.0, 0))


## Where a bot goes: goats guard their sector; our side goes for the statue and the hostages.
func bot_goal(u: Node) -> Vector3:
	if int(u.team) == int(battle.goats_team):
		return goat_goal(u.global_position)
	return objective_for(u)


## True when this bot of ours is on its way to free hostages (it should go right up to the pen).
func goal_is_pen(u: Node) -> bool:
	if int(u.team) == int(battle.goats_team):
		return false
	var s := cur()
	return not s.is_empty() and not s["open"] and (not u.is_vehicle or not s["up"])


## Where our bots head: the statue (vehicles stand off and shell it), or the pen (soldiers go and free them).
func objective_for(u: Node) -> Vector3:
	var s := cur()
	if s.is_empty():
		return battle.terrain.bases[0]
	var sp: Vector3 = s["pos"]
	if not s["open"] and (not u.is_vehicle or not s["up"]):
		return s["pen_pos"]
	if s["up"] and u.is_vehicle:
		var off: Vector3 = u.global_position - sp
		off.y = 0.0
		if off.length() < 1.0:
			off = Vector3(1, 0, 0)
		# stand off far enough to aim at it (a tank gun can't lift 20 degrees to a statue right next to it)
		return sp + off.normalized() * (clampf(off.length(), 55.0, 120.0) if not u.air else minf(off.length(), 200.0))
	return sp


## Where the goats' bots go: the nearest of us close to what they guard, or their sector.
func goat_goal(p: Vector3) -> Vector3:
	var s := guard()
	var home: Vector3 = battle.terrain.bases[0] if s.is_empty() else s["pos"]
	var best := home
	var bd := 260.0
	for uid in battle.units:
		var e = battle.units[uid]
		if is_instance_valid(e) and e.alive and int(e.team) != int(battle.goats_team) and not e.air:
			var d: float = (e.global_position as Vector3).distance_to(home)
			if d < bd:
				bd = d
				best = e.global_position
	if best == home:
		var off: Vector3 = p - home
		off.y = 0.0
		if off.length() > 45.0:
			return home + off.normalized() * 30.0
	return best


## The current statue's middle (for aircraft at any distance), or ZERO when it's down.
func statue_point() -> Vector3:
	var s := cur()
	if s.is_empty() or not s["up"]:
		return Vector3.ZERO
	return statue_center(s)


## What a bot shells when it can't see a goat: the statue (or ZERO).
func statue_aim(u: Node) -> Vector3:
	var s := cur()
	if s.is_empty() or not s["up"]:
		return Vector3.ZERO
	var c := statue_center(s)
	if c.distance_to(u.global_position) > 500.0:
		return Vector3.ZERO
	return c + Vector3(0, -2.0, 0)


# ---------------------------------------------------------------- the rules (host)
## An explosion: does it hit a statue? Shells and rockets that strike it do their full damage; bullets
## don't explode, so they only chip it (nothing).
func blast(pos: Vector3, r: float, dmg: float, owner_uid: int, wid: String, team: int) -> void:
	if not battle.host or team == int(battle.goats_team):
		return
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		if not s["up"]:
			continue
		var k := float(s["k"])
		var base: Vector3 = s["pos"]
		var flat := Vector2(pos.x - base.x, pos.z - base.z).length()
		if pos.y < base.y - 2.0 or pos.y > base.y + 16.0 * k:
			continue
		var d := maxf(0.0, flat - 4.8 * k)
		var amount := 0.0
		if d < 1.2:
			var w: Dictionary = GD.weapon(wid)
			amount = float(w.get("dmg", 0.0)) + dmg
		elif d < r:
			var f := 1.0 - d / r
			amount = dmg * f * f
		if amount <= 0.0:
			continue
		s["hp"] = maxf(0.0, float(s["hp"]) - amount)
		_changed = true
		var au = battle.units.get(owner_uid)
		if au and is_instance_valid(au) and int(au.owner_peer) > 1 and battle.online:
			battle._rpc_hit.rpc_id(int(au.owner_peer))       # a friend's hit marker
		if au and is_instance_valid(au) and int(au.owner_peer) == int(battle.me):
			battle.hud.hit_marker(true)
			battle.hud.tip("statue_hit", "STATUE HIT! %d%% left. Keep shooting it!" % int(ceilf(100.0 * float(s["hp"]) / float(s["max"]))), 3.0, 0.0)
		if float(s["hp"]) <= 0.0:
			_statue_down(i, owner_uid)


func _statue_down(i: int, owner_uid: int) -> void:
	var s: Dictionary = sectors[i]
	if not s["up"]:
		return
	s["up"] = false
	evo = maxf(0.0, evo - 1.0)
	_topple(i)
	var au = battle.units.get(owner_uid)
	if au and is_instance_valid(au):
		battle._reward(au, "statue")
	_announce("statue", s)
	_sync_now()
	_check_sector(i)


func _process_pens(dt: float) -> void:
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		if s["open"]:
			continue
		var pp: Vector3 = s["pen_pos"]
		var ours := 0
		var goats := 0
		var who: Array = []
		for u in battle.units_near(pp, PEN_R_VEHICLE):
			if not u.alive or (u.is_vehicle and u.get("empty") == true):
				continue        # (an empty vehicle is nobody)
			if u.air and not _heli_low(u):
				continue        # aircraft don't count, except a helicopter landing its troops right by the pen
			if int(u.team) == int(battle.goats_team):
				if (u.global_position as Vector3).distance_to(pp) < PEN_GOAT_R:
					goats += 1
			elif (u.global_position as Vector3).distance_to(pp) < (PEN_R_VEHICLE if u.is_vehicle else PEN_R):
				ours += 1
				who.append(u)
		var before := float(s["prog"])
		if ours > 0 and goats == 0:
			s["prog"] = minf(1.0, before + dt / FREE_TIME * (1.0 + 0.25 * mini(ours - 1, 3)))
		elif ours == 0:
			s["prog"] = maxf(0.0, before - dt / (FREE_TIME * 3.0))
		if float(s["prog"]) != before:
			_changed = true
		if float(s["prog"]) >= 1.0:
			_open_pen(i, who)


## A helicopter hovering (or landed) under 20 m above the ground: it can drop soldiers at a pen.
func _heli_low(u: Node) -> bool:
	if not u.is_vehicle or str(u.data.get("kind", "")) != "heli":
		return false
	var p: Vector3 = u.global_position
	return p.y - float(battle.terrain.height_at(p.x, p.z)) < 20.0


func _open_pen(i: int, who: Array) -> void:
	var s: Dictionary = sectors[i]
	if s["open"]:
		return
	s["open"] = true
	s["prog"] = 1.0
	freed += int(s["n"])
	_release(i)
	for u in who:
		battle._reward(u, "hostages")
	_announce("freed", s)
	_sync_now()
	_check_sector(i)


func _check_sector(i: int) -> void:
	var s: Dictionary = sectors[i]
	if s["liberated"] or s["up"] or not s["open"]:
		return
	s["liberated"] = true
	if int(s["flag"]) >= 0:
		battle.flag_owner[int(s["flag"])] = 1 - int(battle.goats_team)
		battle.flag_prog[int(s["flag"])] = 1.0
	while current < sectors.size() and sectors[current]["liberated"]:
		current += 1
	_swap_flag(s)
	if current >= sectors.size():
		won = true
		_announce("won", s)
	else:
		_announce("liberated", s)
		for p in battle.players.values():
			var pu = battle.units.get(int(p["uid"]))
			if pu and is_instance_valid(pu) and pu.alive:
				battle._reward(pu, "sector")
	_sync_now()


## The banner and radio call for something that just happened (the host, and friends from apply_state).
func _announce(what: String, s: Dictionary) -> void:
	var r = battle.radio if battle.radio and battle.radio.has_method("on_goat") else null
	match what:
		"statue":
			battle.hud.message("GOAT STATUE DESTROYED! The goats are losing their glow!", 4.0)
			if r:
				r.on_goat("statue", s["pos"])
		"freed":
			battle.hud.message("HOSTAGES FREED! %d people are safe." % int(s["n"]), 4.0)
			if r:
				r.on_goat("freed", s["pen_pos"])
		"liberated":
			battle.hud.message("SECTOR LIBERATED! You can deploy at %s now." % flag_name(int(s["flag"])), 4.5)
			if r:
				r.on_goat("liberated", s["pos"])
		"won":
			if level.get("final", false):
				battle.hud.message("THE HORNED HORDE IS BEATEN! HUMANITY IS FREE!", 8.0)
				battle.hud.message("The comet's glow fades... the goats are just goats again.", 8.0)
				_party_t = 30.0
			else:
				battle.hud.message("%s IS FREE! HUMANITY STRIKES BACK!" % str(level.get("place", "THE VALLEY")).to_upper(), 6.0)
			celebrate()
		"evolved":
			battle.hud.message("THE GOATS EVOLVED! EVOLUTION %d: they're tougher now. Smash the statue!" % level_now(), 4.0)
			if r:
				r.on_goat("evolved", s["pos"])


func flag_name(f: int) -> String:
	return "FLAG " + "ABCDE"[f] if f >= 0 and f < 5 else "the HQ"


func _physics_process(dt: float) -> void:
	if battle == null:
		return
	if Settings.has_arg("skip-sectors") and battle.host and float(battle.clock) > 1.0 and not get_meta("skipped", false):
		# --skip-sectors=N: the first N sectors are liberated at once (to test later ones)
		set_meta("skipped", true)
		for i in mini(int(Settings.arg("skip-sectors", "1")), sectors.size() - 1):
			_statue_down(i, 0)
			_open_pen(i, [])
	if Settings.has_arg("win-test") and battle.host and not won and float(battle.clock) > 6.0:
		# --win-test: every statue falls and every pen opens 6 s in (to see the victory)
		for i in sectors.size():
			_statue_down(i, 0)
			_open_pen(i, [])
	if battle.host and battle.state == "playing":
		var s := cur()
		if not s.is_empty() and s["up"]:
			var before := level_now()
			evo = minf(EVO_MAX, evo + EVO_RATE * float(level.get("evo_rate", 1.0)) * dt)
			if level_now() > before:
				_announce("evolved", s)
				_changed = true
		_process_pens(dt)
		_sync_t -= dt
		if _sync_t <= 0.0 or _changed:
			if _changed or _sync_t <= 0.0:
				_send_state()
			_sync_t = 1.0
			_changed = false


func _process(dt: float) -> void:
	if battle == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	for s in sectors:
		if float(s["fall_t"]) >= 0.0:
			_animate_fall(s, dt)
		if not s["open"]:
			_bonk(s, dt)
			var people: Node = (s["pen"] as Node3D).get_node_or_null("People")
			if people:
				for p in people.get_children():
					var kk := float(p.get_index())
					(p.get_node("ArmL") as Node3D).rotation.z = 0.5 + 0.4 * sin(t * 6.0 + kk)
					(p.get_node("ArmR") as Node3D).rotation.z = -0.5 - 0.4 * sin(t * 6.0 + kk + 1.0)
	if _party_t > 0.0:
		_party(dt)
	for r: Array in _runners.duplicate():
		var n: Node3D = r[0]
		r[2] = float(r[2]) + dt
		if not is_instance_valid(n) or float(r[2]) > RUN_TIME:
			if is_instance_valid(n):
				n.queue_free()
			_runners.erase(r)
			continue
		var dir: Vector3 = r[1]
		var p := n.position + dir * 4.2 * dt
		p.y = battle.terrain.height_at(p.x, p.z) + absf(sin(float(r[2]) * 9.0)) * 0.12
		n.position = p
		(n.get_node("ArmL") as Node3D).rotation.z = 0.9 + 0.5 * sin(float(r[2]) * 9.0)
		(n.get_node("ArmR") as Node3D).rotation.z = -0.9 - 0.5 * sin(float(r[2]) * 9.0 + 1.0)


# ---------------------------------------------------------------- what everybody sees
## The goats' banner slides down the pole; ours goes up.
func _swap_flag(s: Dictionary) -> void:
	var f: Node3D = s.get("flag_node")
	if f == null or f.get_meta("ours", false):
		return
	f.set_meta("ours", true)
	var ban: Node3D = f.get_node("Banner")
	var ours: Node3D = f.get_node("Ours")
	var tw := create_tween()
	tw.tween_property(ban, "position:y", 1.6, 2.0)
	tw.tween_callback(func() -> void:
		ban.visible = false
		ours.visible = true)
	tw.tween_property(ours, "position:y", 9.6, 2.5).set_trans(Tween.TRANS_SINE)


## Post two goats to guard each pen (host, at the start): they stand at the gate and don't come back.
## While a guard is near, the goats bonk the hostages on the head now and then (cartoon-style).
func post_guards() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for s in sectors:
		var pen: Node3D = s["pen"]
		for k in (3 if s["hq"] else 2):
			var local := Vector3(-2.6 + 2.4 * k, 0, -8.0)
			var gp: Vector3 = pen.global_transform * local
			gp = battle.terrain.ground_point(gp.x, gp.z) + Vector3(0, 0.1, 0)
			var cls := "goat_grunt" if k != 1 else "goat_gunner"
			var nm: String = battle.BOT_NAMES[rng.randi() % battle.BOT_NAMES.size()]
			var u = battle.spawn_unit(battle.goats_team, "soldier", cls, {}, 0, nm, -1, float(battle.skill_by_team[battle.goats_team]))
			u.global_position = gp
			u.spawn_safe = 0.0
			var out: Vector3 = (gp - (s["pen_pos"] as Vector3))
			out.y = 0.0
			u.rotation.y = atan2(-out.x, -out.z)
			u.set_meta("post", gp)
			u.set_meta("look", gp + out.normalized() * 60.0 + Vector3(0, 1.5, 0))
			u.set_meta("guard", true)
			battle.garrison.append(u.uid)


func _guard_near(pp: Vector3) -> Node:
	for u in battle.units_near(pp, PEN_GOAT_R + 2.0):
		if u.alive and not u.is_vehicle and int(u.team) == int(battle.goats_team):
			return u
	return null


## Cartoon menace: a goat by a closed pen bonks a hostage on the head every few seconds (BONK! and a wobble).
func _bonk(s: Dictionary, dt: float) -> void:
	s["bonk_t"] = float(s["bonk_t"]) - dt
	if float(s["bonk_t"]) > 0.0:
		return
	s["bonk_t"] = randf_range(4.0, 7.0)
	var g := _guard_near(s["pen_pos"])
	if g == null:
		return
	var people: Node = (s["pen"] as Node3D).get_node_or_null("People")
	if people == null or people.get_child_count() == 0:
		return
	var p: Node3D = people.get_child(randi() % people.get_child_count())
	Sfx.play3d("headbutt", p.global_position + Vector3(0, 1.6, 0), -3.0)
	Sfx.play3d("goat_bleat", g.global_position + Vector3(0, 1.6, 0), -2.0, 0.85)
	var tw := create_tween()
	tw.tween_property(p, "scale", Vector3(1.15, 0.7, 1.15), 0.08)
	tw.tween_property(p, "scale", Vector3.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var me = battle.my_unit()
	if me and me.alive and int(me.team) != int(battle.goats_team) and (me.global_position as Vector3).distance_to(s["pen_pos"]) < 260.0:
		battle.hud.tip("bonk", "The goats are BONKING the hostages on the head! Take out the guards at the gate and free them!", 6.0, 90.0)


func _topple(i: int) -> void:
	var s: Dictionary = sectors[i]
	if float(s["fall_t"]) >= 0.0:
		return
	s["fall_t"] = 0.0
	var body := (s["statue"] as Node3D).get_node_or_null("Body")
	if body:
		body.queue_free()
	var c := statue_center(s)
	if battle.fx and battle.fx.has_method("explosion"):
		battle.fx.explosion(c, Vector3.UP, 4.0 * float(s["k"]), "he")
	Sfx.play3d("explosion_big", c)
	Sfx.play3d("rock_smash", c)


func _animate_fall(s: Dictionary, dt: float) -> void:
	var ft := float(s["fall_t"]) + dt
	s["fall_t"] = ft
	var top: Node3D = s["top"]
	var e := clampf(ft / FALL_TIME, 0.0, 1.0)
	top.rotation.x = -1.45 * e * e
	if ft >= FALL_TIME and ft - dt < FALL_TIME:
		var k := float(s["k"])
		var st: Node3D = s["statue"]
		var land: Vector3 = st.global_transform * Vector3(0, 1.0, -9.0)
		if battle.fx:
			if battle.fx.has_method("shockwave"):
				battle.fx.shockwave(land, 18.0 * k, "dirt")
			battle.fx.explosion(land, Vector3.UP, 3.0 * k, "he", "dirt")
		Sfx.play3d("monster_slam", land)
		battle.shake_at(land, 2.0)
	if ft > FALL_TIME + 1.2:
		(s["top"] as Node3D).visible = false
		var rub: Node3D = (s["statue"] as Node3D).get_node("Rubble")
		rub.visible = true
		s["fall_t"] = -1.0


func _release(i: int) -> void:
	var s: Dictionary = sectors[i]
	var pen: Node3D = s["pen"]
	var gate: Node3D = pen.get_node("Gate")
	var tw := create_tween()
	tw.tween_property(gate, "rotation:y", -1.6, 0.6).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	var people: Node = pen.get_node_or_null("People")
	if people == null:
		return
	var home := Vector3(1, 0, 0)
	for p in people.get_children():
		var gp: Vector3 = (p as Node3D).global_position
		people.remove_child(p)
		add_child(p)
		p.global_position = gp
		var dir := (home + Vector3(0, 0, randf_range(-0.35, 0.35))).normalized()
		p.rotation.y = atan2(-dir.x, -dir.z)
		_runners.append([p, dir, -randf_range(0.0, 0.8)])
	Sfx.play3d("debris", pen.global_position)


# ---------------------------------------------------------------- Wi-Fi
## [current, evo, freed, then per sector: hp, prog, flags (1 up, 2 open, 4 liberated)]
func state() -> PackedFloat32Array:
	var a := PackedFloat32Array([float(current), evo, float(freed)])
	for s in sectors:
		a.append(float(s["hp"]))
		a.append(float(s["prog"]))
		a.append(float(int(s["up"]) | (int(s["open"]) << 1) | (int(s["liberated"]) << 2)))
	return a


func _sync_now() -> void:
	_changed = true


func _send_state() -> void:
	if battle.online and battle.host:
		battle.send_goat_state(state())


## A friend: the host's state (checked: size, finite numbers). Starts the falls and releases it hadn't seen.
func apply_state(a: PackedFloat32Array) -> void:
	if a.size() != 3 + sectors.size() * 3:
		return
	for v in a:
		if is_nan(v) or is_inf(v):
			return
	current = clampi(int(a[0]), 0, sectors.size())
	var lv_before := level_now()
	evo = clampf(a[1], 0.0, EVO_MAX)
	if level_now() > lv_before and current < sectors.size():
		_announce("evolved", sectors[current])
	freed = clampi(int(a[2]), 0, total)
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		s["hp"] = clampf(a[3 + i * 3], 0.0, float(s["max"]))
		s["prog"] = clampf(a[4 + i * 3], 0.0, 1.0)
		var f := int(a[5 + i * 3])
		var up := (f & 1) != 0
		var open := (f & 2) != 0
		var lib := (f & 4) != 0
		if s["up"] and not up:
			s["up"] = false
			_topple(i)
			_announce("statue", s)
		if not s["open"] and open:
			s["open"] = true
			_release(i)
			_announce("freed", s)
		if lib and not s["liberated"] and current < sectors.size():
			_announce("liberated", s)
		s["liberated"] = lib
		if s["liberated"] and int(s["flag"]) >= 0:
			battle.flag_owner[int(s["flag"])] = 1 - int(battle.goats_team)
		if s["liberated"]:
			_swap_flag(s)
	var was_won := won
	won = current >= sectors.size()
	if won and not was_won and not sectors.is_empty():
		_announce("won", sectors.back())
	if Settings.has_arg("probe") and Time.get_ticks_msec() / 1000.0 > _probe_t:
		_probe_t = Time.get_ticks_msec() / 1000.0 + 8.0
		print("CLIENT " + probe_line())


## --probe: one line of the level's state.
func probe_line() -> String:
	var parts := []
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		parts.append("%s%d:statue=%d%% pen=%d%%%s" % ["HQ" if s["hq"] else "S", i + 1, int(100.0 * float(s["hp"]) / float(s["max"])),
			int(100.0 * float(s["prog"])), " LIBERATED" if s["liberated"] else ""])
	var near := [0, 0, 0]       # our vehicles within 150 / 300 / 500 m of the current statue
	var s0 := cur()
	if not s0.is_empty():
		for uid in battle.units:
			var e = battle.units[uid]
			if is_instance_valid(e) and e.alive and e.is_vehicle and int(e.team) != int(battle.goats_team):
				var d: float = (e.global_position as Vector3).distance_to(s0["pos"])
				for k in 3:
					if d < [150.0, 300.0, 500.0][k]:
						near[k] += 1
	var pen_info := ""
	if not s0.is_empty() and not s0["open"]:
		var ours := 0
		var goats := 0
		var closest := 9999.0
		for uid in battle.units:
			var e = battle.units[uid]
			if is_instance_valid(e) and e.alive and not e.air:
				var d: float = (e.global_position as Vector3).distance_to(s0["pen_pos"])
				if int(e.team) == int(battle.goats_team):
					if d < PEN_GOAT_R:
						goats += 1
				else:
					closest = minf(closest, d)
					if d < PEN_R:
						ours += 1
		pen_info = " pen: ours=%d goats=%d closest=%dm" % [ours, goats, int(closest)]
	return "GOAT t=%d current=%d evo=%.2f freed=%d/%d won=%s near=%s%s | %s" % [int(battle.clock), current, evo, freed, total, won, str(near), pen_info, " ".join(parts)]


# ---------------------------------------------------------------- victory: fireworks over the liberated land
func celebrate() -> void:
	_party_t = maxf(_party_t, 14.0)
	if Sfx.has_method("music_sting"):
		Sfx.music_sting("victory")


func _party(dt: float) -> void:
	_party_t -= dt
	_fw_t -= dt
	var cam := get_viewport().get_camera_3d()
	if _fw_t <= 0.0 and cam:
		_fw_t = randf_range(0.25, 0.55)
		# bursts in the sky in front of whoever is watching
		var fwd := -cam.global_basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
		var p := cam.global_position + fwd * randf_range(120.0, 260.0) + fwd.cross(Vector3.UP) * randf_range(-140.0, 140.0)
		p.y = battle.terrain.height_at(p.x, p.z) + randf_range(70.0, 130.0)
		_burst(p, [Color(1.0, 0.3, 0.25), Color(0.3, 0.6, 1.0), Color(1.0, 0.9, 0.3), Color(0.4, 1.0, 0.4), Color(1.0, 1.0, 1.0)][randi() % 5])
	for sp: Array in _sparks.duplicate():
		var n: Node3D = sp[0]
		sp[2] = float(sp[2]) - dt
		if float(sp[2]) <= 0.0 or not is_instance_valid(n):
			if is_instance_valid(n):
				n.queue_free()
			_sparks.erase(sp)
			continue
		var v: Vector3 = sp[1]
		v.y -= 6.0 * dt
		v *= 1.0 - 0.9 * dt
		sp[1] = v
		n.position += v * dt
		n.scale = Vector3.ONE * clampf(float(sp[2]), 0.05, 1.0)


func _burst(p: Vector3, col: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 6.0
	var mesh := SphereMesh.new()
	mesh.radius = 0.7
	mesh.height = 1.4
	mesh.radial_segments = 6
	mesh.rings = 3
	for i in 28:
		var m := MeshInstance3D.new()
		m.mesh = mesh
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = p
		add_child(m)
		var dir := Vector3(randf_range(-1, 1), randf_range(-0.6, 1), randf_range(-1, 1)).normalized()
		_sparks.append([m, dir * randf_range(22.0, 34.0), randf_range(1.6, 2.4)])
	var light := OmniLight3D.new()
	light.light_color = col
	light.light_energy = 6.0
	light.omni_range = 120.0
	light.position = p
	add_child(light)
	get_tree().create_timer(0.5).timeout.connect(light.queue_free)
	Sfx.play3d("flak_burst", p, -4.0, randf_range(0.9, 1.2))
