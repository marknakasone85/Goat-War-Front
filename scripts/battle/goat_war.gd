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
const Arms := preload("res://scripts/battle/arms.gd")

const FREE_TIME := 4.0           # seconds of standing by the pen (with no goat close) to break it open
const PEN_R := 11.0              # our soldiers within this of the pen's middle free the hostages
const PEN_R_VEHICLE := 24.0      # ...vehicles from a little further (they can't squeeze in among the people)
const PEN_GOAT_R := 12.0         # ...but not while a goat is this close to it
const EVO_RATE := 1.0 / 150.0    # evolution levels a second while the current sector's statue stands
const EVO_MAX := 3.0
const FALL_TIME := 2.6           # a statue's topple
const RUN_TIME := 14.0           # freed hostages run towards our lines for this long, then they're safe
const BARN_HP := 1800.0          # the reinforcement barn (the HQ's is 1.5 times tougher)
const RESERVE := 36              # goats a sector can bring in before it runs out (the HQ: RESERVE_HQ)
const RESERVE_HQ := 50
const BARN_BOX := Vector3(12.4, 10.4, 16.4)     # the barn's size (its own axes), for explosions
const STATUE_LIVES := 10         # lives our army gets back for smashing a statue
const HOSTAGE_LIVES := 2         # ...and for every hostage freed (they join the army)

var battle: Node
var level := {}
var sectors: Array = []          # see _add_sector
var current := 0                 # the first sector not liberated yet (= sectors.size() when all are)
var evo := 0.0                   # 0..EVO_MAX: the Horde's evolution (whole levels make goats tougher)
var won := false
var freed := 0
var total := 0
var beaten := 0                  # goats our side has knocked out this battle (the GOATS BEATEN count)
var _told_back := false          # the "they keep coming back" help was shown (every computer)
var _runners: Array = []         # [node, dir (Vector3), t]
var _sync_t := 0.0
var _changed := false
var _probe_t := 0.0
var boss: Node = null            # the level's boss goat (a monster.gd unit), once it has come out
var boss_out := false
var _boss_lost_t := 0.0          # seconds the boss has been somewhere it can't be reached
var finale := false              # the Grand Billy duel (the final level): guns jammed, knives and headbutts
var guns_jammed := false
var king: Node = null
var _finale_t := 0.0
var _king_low := false
var _arena := Vector3.ZERO
var _face := Vector3(1, 0, 0)          # from the Grand Billy towards where we stand (the Horde comes from -_face)
var _party_t := 0.0              # the victory celebration: seconds of fireworks left
var _fw_t := 0.0
var _sparks: Array = []          # [node, velocity, life]


func setup(b: Node, lv: Dictionary) -> void:
	battle = b
	level = lv
	name = "GoatWar"
	if battle.goat_diff.get("evolved", false):
		evo = EVO_MAX          # AFTER THE WAR: the Horde starts fully evolved
	show = load("res://scripts/battle/finale_show.gd").new()
	show.name = "FinaleShow"
	add_child(show)
	show.setup(self, b)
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
	# the Horde's reinforcement barn, behind the sector (on their side): new goats and tanks come from it
	var bp := _barn_spot(pos, side, hq, pp)
	var barn := Props.barn()
	barn.position = bp
	barn.rotation.y = -PI * 0.5          # doors towards our side (+X)
	add_child(barn)
	var bhp := BARN_HP * (1.5 if hq else 1.0)
	var res := roundi(float(level.get("reserve_hq" if hq else "reserve", RESERVE_HQ if hq else RESERVE)) * float(battle.goat_diff.get("reserve", 1.0)))
	sectors.append({"barn": barn, "barn_pos": bp, "barn_hp": bhp, "barn_max": bhp, "barn_up": true, "reserve": res, "reserve_max": res,
		"flag_node": banner, "bonk_t": randf_range(3.0, 6.0), "pos": st.position, "flag": flag, "hq": hq, "k": k, "statue": st, "top": st.get_node("Top"),
		"hp": hp, "max": hp, "up": true, "fall_t": -1.0, "pen": pen, "pen_pos": pen.position, "n": n,
		"prog": 0.0, "open": false, "liberated": false})


## Where a sector's barn goes: behind it (-X, on the goats' side), on dry, fairly flat ground, clear of the town's
## buildings, the statue and the pen. Returns the barn's origin (on the ground).
func _barn_spot(pos: Vector3, side: float, hq: bool, pen_pos: Vector3) -> Vector3:
	var t: Node = battle.terrain
	var plots: Array = (t.town.get("plots", []) + t.town.get("landmarks", [])) if not t.town.is_empty() else []
	var first := Vector3.INF
	for back: float in ([35.0, 48.0, 62.0, 78.0, 95.0] if hq else [55.0, 70.0, 85.0, 100.0, 120.0, 140.0]):
		for dz: float in [-side * 30.0, -side * 14.0, 0.0, -side * 48.0, side * 18.0, side * 40.0]:
			var x: float = pos.x - back
			var z: float = pos.z + dz
			var c := Vector3(x, 0, z)
			if t.water_depth(x, z) > 0.1 or not t.in_battle_area(c):
				continue
			var lo := INF
			var hi := -INF
			for o: Vector2 in [Vector2(-9, -7), Vector2(9, -7), Vector2(-9, 7), Vector2(9, 7), Vector2.ZERO]:
				var h: float = t.height_at(x + o.x, z + o.y)
				lo = minf(lo, h)
				hi = maxf(hi, h)
			var gp := Vector3(x, lo - 0.25, z)
			if first == Vector3.INF:
				first = gp
			if hi - lo > 3.0:
				continue
			var ok := Vector2(x - pen_pos.x, z - pen_pos.z).length() > 24.0 and Vector2(x - pos.x, z - pos.z).length() > 26.0
			for pl in plots:
				var pv: Vector2 = pl["pos"]
				if pv.distance_to(Vector2(x, z)) < (44.0 if typeof(pl.get("id")) == TYPE_STRING else 30.0):
					ok = false
					break
			if ok:
				return gp
	if first == Vector3.INF:
		first = t.ground_point(pos.x - 60.0, pos.z)
	return first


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


## May the goats bring in one more goat (host: a goat bot is about to respawn)? Not when the sector they guard has
## its barn smashed or its reinforcements used up, or (the HQ) once its statue is down: they lose heart.
func reinforce() -> bool:
	var s := guard()
	if s.is_empty() or (s["hq"] and not s["up"]) or not s["barn_up"] or int(s["reserve"]) <= 0:
		return false
	s["reserve"] = int(s["reserve"]) - 1
	_changed = true
	if int(s["reserve"]) == 0:
		_announce("no_reserve", s)
	return true


## A goat bot's wait before it comes back (host): longer the more their statue is cracked (they lose heart).
func respawn_time(base: float) -> float:
	var s := guard()
	if s.is_empty() or not s["up"]:
		return base
	return base * (1.0 + 1.5 * (1.0 - float(s["hp"]) / maxf(1.0, float(s["max"]))))


## True when no more goats will come for the sector they guard now (the HUD and the help say so).
func goats_stopped() -> bool:
	var s := guard()
	return s.is_empty() or (s["hq"] and not s["up"]) or not s["barn_up"] or int(s["reserve"]) <= 0


func barn_center(s: Dictionary) -> Vector3:
	return (s["barn_pos"] as Vector3) + Vector3(0, 4.5, 0)


## A goat of the Horde was knocked out by one of us (host): the count.
func goat_beaten() -> void:
	beaten += 1
	if beaten % 10 == 0:
		_changed = true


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
	if finale and int(u.team) == int(battle.goats_team) and _phase in ["counter", "strike"] and u != king:
		if _routed:                  # the charge is broken: back over the hill, as fast as their hooves go
			return u.global_position + (u.global_position - _arena).normalized() * 200.0
		return _arena                # the Horde's last charge: straight at us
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
	if finale and king and is_instance_valid(king) and king.alive and _phase == "guard":
		# shoot him: soldiers close in, vehicles stand off, aircraft circle
		var gp: Vector3 = king.global_position
		var go: Vector3 = u.global_position - gp
		go.y = 0.0
		if go.length() < 1.0:
			go = Vector3(1, 0, 0)
		return gp + go.normalized() * (30.0 if not u.is_vehicle else (110.0 if not u.air else 200.0))
	if finale and king and is_instance_valid(king) and king.alive:
		var kp: Vector3 = king.global_position
		if _phase == "duel" and _phase_t > 90.0 and not u.is_vehicle:
			return kp                # they've waited long enough: everybody in
		var off2: Vector3 = u.global_position - kp
		off2.y = 0.0
		if off2.length() < 1.0:
			off2 = Vector3(1, 0, 0)
		return kp + off2.normalized() * 28.0     # a ring round the duel (they cheer)
	if boss_alive():
		# everybody on the boss: keep a little way off so it can't stomp everyone at once
		var bp: Vector3 = boss_unit().global_position
		var off: Vector3 = u.global_position - bp
		off.y = 0.0
		if off.length() < 1.0:
			off = Vector3(1, 0, 0)
		return bp + off.normalized() * (110.0 if not u.air else 200.0)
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
		if not u.air:
			# a firing spot: open ground about level with the statue, with a clear view of it
			var spots := _firing_spots(current)
			var blocked: bool = float(u.get_meta("close_in", -1.0)) > float(battle.clock)
			if not spots.is_empty():
				if blocked:          # its view was blocked there after all (bot.gd): try another spot
					return spots[(int(u.uid) + int(float(battle.clock) / 30.0)) % spots.size()]
				var best: Vector3 = spots[0]
				var bd := INF
				for q: Vector3 in spots:
					var dq := q.distance_squared_to(u.global_position)
					if dq < bd:
						bd = dq
						best = q
				return best
			if blocked:
				return sp + off.normalized() * 30.0     # nowhere better found: come in close
		# stand off far enough to aim at it (a tank gun can't lift 20 degrees to a statue right next to it)
		return sp + off.normalized() * (clampf(off.length(), 55.0, 120.0) if not u.air else minf(off.length(), 200.0))
	return sp


## Places our vehicles can shell sector i's statue from (worked out once): 60-120 m away, dry, not steep, within 14 m
## of its height, and nothing solid (ground, rocks, buildings) in the way of the pedestal.
func _firing_spots(i: int) -> Array:
	var s: Dictionary = sectors[i]
	if s.has("spots"):
		return s["spots"]
	var t: Node = battle.terrain
	var sp: Vector3 = s["pos"]
	var target: Vector3 = sp + Vector3(0, 2.6 * float(s["k"]), 0)
	var space := get_world_3d().direct_space_state
	var out: Array = []
	for ring: float in [60.0, 75.0, 90.0, 105.0, 120.0]:
		for kk in 28:
			var a := TAU * kk / 28.0
			var x := sp.x + cos(a) * ring
			var z := sp.z + sin(a) * ring
			if t.water_depth(x, z) > 0.2 or not t.in_battle_area(Vector3(x, 0, z)):
				continue
			var h: float = t.height_at(x, z)
			if absf(h - sp.y) > 14.0:
				continue
			var steep := false
			for o: Vector2 in [Vector2(4, 0), Vector2(-4, 0), Vector2(0, 4), Vector2(0, -4)]:
				if absf(t.height_at(x + o.x, z + o.y) - h) > 1.9:
					steep = true
					break
			if steep:
				continue
			var from := Vector3(x, h + 2.6, z)
			var dir := target - from
			var to := from + dir * (1.0 - 9.0 * float(s["k"]) / maxf(dir.length(), 1.0))     # stop short of the statue itself
			var q := PhysicsRayQueryParameters3D.create(from, to, 1)
			if not space.intersect_ray(q).is_empty():
				continue
			out.append(Vector3(x, h, z))
	s["spots"] = out
	if Settings.has_arg("probe"):
		print("SPOTS sector %d: %d firing spots" % [i + 1, out.size()])
	return out


## Where the goats' bots go: the nearest of us close to what they guard, or their sector.
func goat_goal(p: Vector3) -> Vector3:
	var s := guard()
	var home: Vector3 = battle.terrain.bases[0] if s.is_empty() else s["pos"]
	if finale:
		home = king.global_position if king and is_instance_valid(king) and king.alive else _arena    # the Royal Guard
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
	if s.is_empty():
		return Vector3.ZERO
	var g := guard()
	var c := Vector3.ZERO
	# a third of our gunners (and everyone once the statue is down) shell the barn the goats come from
	if not g.is_empty() and g["barn_up"] and not goats_stopped() and (not s["up"] or int(u.uid) % 3 == 0):
		c = barn_center(g)
	elif s["up"]:
		# ground guns aim at the pedestal (a hit there counts in full): the goat's head can be higher than a tank
		# gun lifts when the statue stands up a slope
		c = (s["pos"] as Vector3) + Vector3(0, 2.6 * float(s["k"]), 0) if not u.air else statue_center(s) + Vector3(0, -2.0, 0)
	if c == Vector3.ZERO or c.distance_to(u.global_position) > 500.0:
		return Vector3.ZERO
	return c


# ---------------------------------------------------------------- the rules (host)
## An explosion: does it hit a statue? Shells and rockets that strike it do their full damage; bullets
## don't explode, so they only chip it (nothing).
func blast(pos: Vector3, r: float, dmg: float, owner_uid: int, wid: String, team: int) -> void:
	if not battle.host or team == int(battle.goats_team):
		return
	_blast_barns(pos, r, dmg, owner_uid, wid)
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		if not s["up"]:
			continue
		var k := float(s["k"])
		var base: Vector3 = s["pos"]
		var flat := Vector2(pos.x - base.x, pos.z - base.z).length()
		if Settings.has_arg("probe-statue") and i == current and flat < 80.0:
			print("STATUEBLAST flat=%.1f dy=%.1f wid=%s" % [flat, pos.y - base.y, wid])     # where shells land round it
		if pos.y < base.y - 2.0 or pos.y > base.y + 16.0 * k:
			continue
		var d := maxf(0.0, flat - 4.8 * k)
		var amount := 0.0
		if d < (r * 0.5 if wid == "last_stand" else 1.2):          # (a last stand or an attack dive: close beside it is a hit)
			var w: Dictionary = GD.weapon(wid)
			amount = GD.hard_dmg(w) + dmg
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


## An explosion by a barn (host): a shell or rocket that strikes it does its full damage, a near miss some.
func _blast_barns(pos: Vector3, r: float, dmg: float, owner_uid: int, wid: String) -> void:
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		if not s["barn_up"] or s["liberated"]:
			continue
		var bn: Node3D = s["barn"]
		var lp: Vector3 = bn.global_transform.affine_inverse() * pos
		var h := BARN_BOX * 0.5
		var out := Vector3(maxf(0.0, absf(lp.x) - h.x), maxf(0.0, absf(lp.y - h.y) - h.y), maxf(0.0, absf(lp.z) - h.z))
		var d := out.length()
		if d > r:
			continue
		var amount := 0.0
		if d < (r * 0.5 if wid == "last_stand" else 1.5):
			amount = GD.hard_dmg(GD.weapon(wid)) + dmg
		else:
			var f := 1.0 - d / r
			amount = dmg * f * f
		if amount <= 0.0:
			continue
		s["barn_hp"] = maxf(0.0, float(s["barn_hp"]) - amount)
		_changed = true
		var au = battle.units.get(owner_uid)
		if au and is_instance_valid(au) and int(au.owner_peer) > 1 and battle.online:
			battle._rpc_hit.rpc_id(int(au.owner_peer))
		if au and is_instance_valid(au) and int(au.owner_peer) == int(battle.me):
			battle.hud.hit_marker(true)
			battle.hud.tip("barn_hit", "GOAT BARN HIT! %d%% left. Smash it and no more goats come!" % int(ceilf(100.0 * float(s["barn_hp"]) / float(s["barn_max"]))), 3.0, 0.0)
		if float(s["barn_hp"]) <= 0.0:
			_barn_down(i, owner_uid)


func _barn_down(i: int, owner_uid: int) -> void:
	var s: Dictionary = sectors[i]
	if not s["barn_up"]:
		return
	s["barn_up"] = false
	_smash_barn(s)
	var au = battle.units.get(owner_uid)
	if au and is_instance_valid(au):
		battle._reward(au, "statue")
	_announce("barn", s)
	_sync_now()


## The barn falls in (every computer): rubble, a big bang, fire and smoke.
func _smash_barn(s: Dictionary) -> void:
	var bn: Node3D = s["barn"]
	if not is_instance_valid(bn):
		return
	var whole := bn.get_node_or_null("Whole")
	if whole:
		whole.visible = false
	var rub := bn.get_node_or_null("Rubble")
	if rub:
		rub.visible = true
	var body := bn.get_node_or_null("Body")
	if body:
		body.queue_free()
	var c := barn_center(s)
	if battle.fx:
		battle.fx.explosion(c, Vector3.UP, 7.0, "he")
		if battle.fx.has_method("wreck_fire"):
			battle.fx.wreck_fire((s["barn_pos"] as Vector3) + Vector3(0, 1.5, 0), 2.5, 150.0)     # the rubble burns for a while
		if battle.fx.has_method("shockwave"):
			battle.fx.shockwave(c - Vector3(0, 4.0, 0), 22.0, "dirt")
	Sfx.play3d("explosion_big", c)
	Sfx.play3d("debris", c)
	Sfx.play3d("goat_baah", c)
	battle.shake_at(c, 1.6)


## Our army gets lives back (host): the tickets are sent to friends with the rest of the battle.
func _add_lives(n: int) -> void:
	var ours := 1 - int(battle.goats_team)
	battle.tickets[ours] = float(battle.tickets[ours]) + float(n)


func _statue_down(i: int, owner_uid: int) -> void:
	var s: Dictionary = sectors[i]
	if not s["up"]:
		return
	s["up"] = false
	evo = maxf(0.0, evo - 1.0)
	_add_lives(STATUE_LIVES)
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


# ---------------------------------------------------------------- the finale: the Grand Billy, hand to hand
## The last sector is ours (host): the Grand Billy steps out by the comet with his Royal Guard, and we can shoot him.
## Knocked down to half his strength (CHALLENGE_HP), he demands single combat: his crown blazes, every gun jams,
## everybody is brought to a ring round him, and it's knives (1) and headbutts (2); the last blow must be a headbutt.
const CHALLENGE_HP := 0.5         # of his health: below this, only the duel
const KING_HIT_MAX := 0.06        # of his health, the most one shot takes before the duel (he doesn't drop at once)
const GUARD_MAX_T := 150.0        # seconds: he demands the duel anyway (nobody managed to hurt him)


func _start_finale() -> void:
	finale = true
	guns_jammed = false
	_phase = "guard"
	_phase_t = 0.0
	var t: Node = battle.terrain
	var cp: Vector3 = t.bases[0] + Vector3(-40.0, 0, 70.0)
	# the rest of the Horde runs away (no more goats come)
	for b in battle.bots:
		if int(b["team"]) == int(battle.goats_team):
			b["retire"] = true
	for uid in battle.units.keys():
		var u = battle.units[uid]
		if is_instance_valid(u) and u.alive and int(u.team) == int(battle.goats_team) and not u.get("is_monster") == true:
			u.alive = false
			u.queue_free()
	# the arena: 120 m from the comet towards our base; we stand on one side of him and the Horde comes from the
	# other, so the comet's glow is off to the side of the picture
	var home: Vector3 = t.bases[1] - cp
	home.y = 0.0
	home = home.normalized() if home.length() > 1.0 else Vector3(1, 0, 0)
	# the flattest spot 100-140 m from the comet (a duel on a steep hillside hides him above the camera)
	var ka: Vector3 = cp + home * 120.0
	var best := 1e9
	for i in 16:
		for r: float in [100.0, 120.0, 140.0]:
			var q: Vector3 = cp + home.rotated(Vector3.UP, TAU * i / 16.0) * r
			var h0: float = t.height_at(q.x, q.z)
			var bump := 0.0
			for o: Vector3 in [Vector3(14, 0, 0), Vector3(-14, 0, 0), Vector3(0, 0, 14), Vector3(0, 0, -14), Vector3(10, 0, 10), Vector3(-10, 0, -10)]:
				bump = maxf(bump, absf(t.height_at(q.x + o.x, q.z + o.z) - h0))
			var score := bump + 0.02 * float(i if i <= 8 else 16 - i)     # flat first, then towards our base
			if t.has_method("water_at") and t.water_at(q.x, q.z):
				continue
			if score < best:
				best = score
				ka = q
	home = ka - cp
	home.y = 0.0
	home = home.normalized()
	_face = home.cross(Vector3.UP).normalized()
	var kp: Vector3 = t.ground_point(ka.x, ka.z) + Vector3(0, 1.0, 0)
	_arena = kp
	king = battle.spawn_unit(battle.goats_team, "soldier", "goat_king", {}, 0, "The Grand Billy", -1, 0.9)
	king.global_position = kp
	king.max_hp *= float(battle.goat_diff.get("boss", 1.0))
	king.hp = king.max_hp
	king.spawn_safe = 0.0
	king.rotation.y = atan2(-_face.x, -_face.z)      # facing us (models face -Z)
	_royal_guard(kp)
	battle.hud.message("THE GRAND BILLY STEPS OUT WITH HIS ROYAL GUARD! OPEN FIRE!", 7.0)
	battle.hud.message("Shoot him with everything you've got!", 6.0)
	if battle.radio:
		battle.radio.say("HQ", "That's him! The Grand Billy himself, by the comet! All units, everything you've got!", -1, 4, "", 0.0, 1.0)
	_changed = true


## The Grand Billy's Royal Guard: goats and two goat tanks round him (host; they never come back).
func _royal_guard(kp: Vector3) -> void:
	var t: Node = battle.terrain
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var cls := ["goat_gunner", "goat_bazooka", "goat_grunt", "goat_gunner", "goat_bleater", "goat_bazooka", "goat_grunt", "goat_gunner"]
	var sk := float(battle.skill_by_team[battle.goats_team])
	for i in cls.size():
		var a := TAU * float(i) / float(cls.size())
		var p: Vector3 = kp + Vector3(cos(a), 0, sin(a)) * rng.randf_range(9.0, 16.0) - _face * 6.0
		var u = battle.spawn_unit(battle.goats_team, "soldier", cls[i], {}, 0, battle.bot_name(battle.goats_team, rng), -1, sk)
		u.global_position = t.ground_point(p.x, p.z) + Vector3(0, 1.0, 0)
		u.spawn_safe = 0.0
		battle.garrison.append(u.uid)
	for k in 2:
		var p: Vector3 = kp - _face * 40.0 + _face.cross(Vector3.UP) * (30.0 if k == 0 else -30.0)
		var v = battle.spawn_unit(battle.goats_team, "mbt", "goat_grunt", {}, 0, "Royal Guard", -1, sk)
		v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-_face.x, -_face.z)), t.ground_point(p.x, p.z) + Vector3(0, 0.6, 0))
		v.spawn_safe = 0.0
		battle.garrison.append(v.uid)


## What the Grand Billy takes from a hit (soldier.gd, host): before the duel no shot takes more than KING_HIT_MAX of
## him, and at half strength he stops taking damage and demands single combat.
func king_hit(k: Node, amount: float) -> float:
	match _phase:
		"guard":
			amount = minf(amount, float(k.max_hp) * KING_HIT_MAX)
			var floor_hp := float(k.max_hp) * CHALLENGE_HP
			if float(k.hp) - amount <= floor_hp:
				amount = maxf(0.0, float(k.hp) - floor_hp)
				_challenge_due = true
			return amount
		"challenge", "counter", "strike":
			return 0.0          # (while his Horde charges, nobody gets through to him)
	return amount


## Every person is brought to the duel on foot, in a ring 10-14 m round the Grand Billy, facing him (host).
func _to_arena(kp: Vector3) -> void:
	var t: Node = battle.terrain
	var pids: Array = battle.players.keys()
	for k in pids.size():
		var pid: int = int(pids[k])
		var p: Dictionary = battle.players[pid]
		var u = battle.units.get(int(p.get("uid", 0)))
		if u == null or not is_instance_valid(u) or not u.alive or int(u.team) == int(battle.goats_team):
			continue
		if u.is_vehicle:
			u.empty = true          # out you get: the guns don't work anyway
			u.owner_peer = 0
			u.ctl["fire"] = false
			var s2 = battle.spawn_unit(int(u.team), "soldier", str(p["cls"]), {}, pid, str(p["name"]), -1, 0.5)
			p["uid"] = s2.uid
			if pid != int(battle.me) and battle.online:
				battle._rpc_deployed.rpc_id(pid, s2.uid)
			u = s2
		_into_ring(u, pid, kp, k, pids.size())


## One of our soldiers into the duel ring, facing the Grand Billy, with knife and headbutt.
func _into_ring(u: Node, pid: int, kp: Vector3, k: int, n: int) -> void:
	var spot: Vector3 = kp + _face.rotated(Vector3.UP, (float(k) - float(n - 1) * 0.5) * 0.45) * (11.0 + 2.0 * float(k % 2))
	spot.y = battle.terrain.height_at(spot.x, spot.z) + 0.6
	u.global_position = spot
	u.velocity = Vector3.ZERO
	var to: Vector3 = kp - spot
	u.rotation.y = atan2(-to.x, -to.z)
	u.set_meta("cam_yaw", u.rotation.y)            # the camera turns to him too (cam.gd), not where you aimed before
	if pid == int(battle.me) and battle.cam_rig:
		battle.cam_rig.yaw = u.rotation.y          # look at him
		battle.cam_rig.aim = kp + Vector3(0, 1.2, 0)
		battle.cam_rig.pitch = clampf(atan2(kp.y - spot.y, maxf(1.0, Vector2(to.x, to.z).length())), -0.4, 0.4) - 0.04
	arm_for_melee(u)


## Someone who deploys during the duel (they were down when it began, or he got them): back into the ring.
func join_duel(u: Node, pid: int) -> void:
	var kp: Vector3 = king.global_position if king and is_instance_valid(king) and king.alive else _arena
	var pids: Array = battle.players.keys()
	_into_ring(u, pid, kp, maxi(0, pids.find(pid)), pids.size())


## The cutscenes can't turn into a defeat, and once the Grand Billy is down the battle is won.
func no_defeat() -> bool:
	return finale and _phase in ["counter", "strike", "challenge", "down", "won"]


## Knife and headbutt in place of guns (soldiers, the finale; also friends' copies, so their screens match).
func arm_for_melee(u: Node) -> void:
	if u.is_vehicle or u.get_meta("melee", false):
		return
	u.set_meta("melee", true)
	u.weapons = Arms.make_states(["knife", "headbutt_h"], u.model, u.upg)
	u.slot = 0
	if int(u.owner_peer) == int(battle.me):
		battle.my_slot = 0


## The finale, step by step (host; 2.3.0, the owner: "...the soldier headbutting the Grand Billy, and then it's over"):
## guard (shoot him) -> counter (at half his strength he calls the whole Horde over the hill) -> strike (our air power: the
## charge breaks and runs) -> challenge (all alone, he demands single combat) -> duel (hand to hand) -> down (the last blow:
## he and every other goat are ordinary goats again) -> won.
var _phase := "guard"
var _phase_t := 0.0
var _counter: Array = []          # the counterattacking goats (uids)
var _challenge_due := false
var _routed := false              # the Horde's charge is broken: the goats that are left run
var _routed_t := 0.0
var show: Node = null             # finale_show.gd: the cutscenes, the aircraft and their rounds


func _finale_steps(dt: float) -> void:
	_phase_t += dt
	match _phase:
		"guard":
			if Settings.has_arg("finale-from") and _phase_t > 1.0:
				_set_phase("challenge")          # --finale-from=duel (tests): without the Horde's charge
			elif _challenge_due or _phase_t > GUARD_MAX_T:
				# his Royal Guard falls back to the Horde (behind the first picture of the charge)...
				for uid in battle.units.keys():
					var u = battle.units[uid]
					if is_instance_valid(u) and u.alive and int(u.team) == int(battle.goats_team) and u != king \
							and u.get("is_monster") != true:
						u.alive = false
						u.queue_free()
				# ... and here it comes
				_counterattack()
				battle.net_event("horde", [_arena, _face])
				_set_phase("counter")
		"challenge":
			if _phase_t > 2.0 and not guns_jammed:
				# under the white flash: the Royal Guard is gone, he's in the ring, we're round him, guns jammed
				guns_jammed = true
				for uid in battle.units.keys():
					var u = battle.units[uid]
					if is_instance_valid(u) and u.alive and int(u.team) == int(battle.goats_team) and u != king \
							and u.get("is_monster") != true:
						u.alive = false
						u.queue_free()
				if king and is_instance_valid(king) and king.alive:
					king.global_position = _arena
					king.velocity = Vector3.ZERO
					king.rotation.y = atan2(-_face.x, -_face.z)
				for uid in battle.units:
					var u = battle.units[uid]
					if is_instance_valid(u) and u.alive and not u.is_vehicle and int(u.team) != int(battle.goats_team):
						arm_for_melee(u)
				_to_arena(_arena)
				_changed = true
			if _phase_t > 4.8:
				_set_phase("duel")
		"duel":
			if king == null or not is_instance_valid(king) or not king.alive:
				var lb: Array = show.last_blow()
				show.set_last(lb)
				battle.net_event("last", lb)
				_set_phase("down")
		"down":
			# until the cutscene is over (offline: or skipped; on Wi-Fi everybody gets to see all of it)
			if _phase_t > show.LAST_END or (_phase_t > 4.0 and show.cut == "" and (not battle.online or show.quick())):
				guns_jammed = false
				_set_phase("won")
				won = true
				_announce("won", sectors.back())
		"counter":
			if _phase_t > 9.0:
				var list: Array = show.horde()
				var mid: Vector3 = show.horde_mid(list) if not list.is_empty() else _arena - _face * 250.0
				var d: Vector3 = mid - _arena
				d.y = 0.0
				_set_phase("strike")
				show.begin_strike(_arena, d, mid)
				battle.net_event("airstrike", [_arena, d, mid])
		"strike":
			var left: Array = show.horde()
			if not _routed and ((show.broken() and show.air_t > 14.0) or show.air_t > 19.0):
				_routed = true
				_routed_t = 0.0
				for u in left:
					if u.is_vehicle:
						u.take_damage(1.0e6, 0, "gun105", "ammo")
			elif _routed:
				_routed_t += dt
				if _routed_t > (3.8 if not show.quick() else 0.2):
					_set_phase("challenge")


## Our bots may join the duel (it's the kids' fight for its first 90 s).
func duel_open() -> bool:
	return not finale or _phase != "duel" or _phase_t > 90.0


## The finale's show is playing: people can't be hurt.
func people_safe() -> bool:
	return finale and _phase in ["counter", "strike", "challenge", "down", "won"]


func _set_phase(ph: String) -> void:
	_phase = ph
	_phase_t = 0.0
	_phase_msg(ph)
	_changed = true


## What everybody sees and hears when the finale moves on (host and friends: the phase travels in state()).
const PHASES := ["guard", "challenge", "duel", "down", "counter", "strike", "won"]


func _phase_msg(ph: String) -> void:
	match ph:
		"challenge":
			show.begin_cut("challenge")
			show.prepare_last()
			battle.hud.message("THE GRAND BILLY DEMANDS SINGLE COMBAT! EVERY GUN JAMS!", 7.0)
			battle.hud.message("HAND TO HAND: KNIFE (1) and HEADBUTT (2)! Finish him with a headbutt!", 8.0)
			if battle.radio:
				battle.radio.say("HQ", "He wants single combat! Our guns are jammed! Hand to hand, soldiers: knives and headbutts! Finish him off with a headbutt!", -1, 4, "", 0.0, 1.0)
		"down":
			show.begin_last()
			battle.hud.message("THE GRAND BILLY IS DOWN! YOU DID IT!", 4.0)
			if battle.radio:
				battle.radio.say("HQ", "He's down! The Grand Billy is down! Outstanding!", -1, 4, "", 0.0, 1.0)
		"counter":
			show.begin_cut("horde")
			battle.hud.message("THE GRAND BILLY CALLS THE WHOLE HORDE! LOOK, OVER THE HILL!", 5.0)
			if battle.radio:
				battle.radio.say("HQ", "He's calling the whole Horde! Here they come, and tanks! Hold on, help is coming!", -1, 4, "", 0.0, 1.0)
		"strike":
			battle.hud.message("AIR SUPPORT INBOUND! KEEP YOUR HEADS DOWN!", 4.0)
			if battle.radio:
				battle.radio.say("HQ", "Cleared hot! Jets, helicopters and the gunship, all on the Horde! Heads down!", -1, 4, "", 0.0, 1.0)


## The Horde's last counterattack (host): two crowds of goats and goat tanks pour over the hill towards us, crying
## BAAAH (the front ones for the jets and the helicopters, the back ones for the gunship).
func _counterattack() -> void:
	var t: Node = battle.terrain
	var c: Vector3 = _arena
	var away: Vector3 = -_face
	var side: Vector3 = away.cross(Vector3.UP)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31337
	var classes := GD.GOAT_CLASSES
	var sk := float(battle.skill_by_team[battle.goats_team])
	# [soldiers, tanks, carriers, nearest m, furthest m]
	for wave: Array in [[24, 3, 0, 210.0, 255.0], [14, 2, 2, 370.0, 410.0]]:
		for i in int(wave[0]):
			var p: Vector3 = c + away * rng.randf_range(wave[3], wave[4]) + side * rng.randf_range(-55.0, 55.0)
			var u = battle.spawn_unit(battle.goats_team, "soldier", classes[i % classes.size()], {}, 0, "Horde", -1, 0.5)
			u.global_position = t.ground_point(p.x, p.z) + Vector3(0, 1.0, 0)
			u.spawn_safe = 0.0
			u.set_meta("charge_until", float(battle.clock) + 60.0)
			battle.garrison.append(u.uid)      # their brains run, and nobody respawns them
			_counter.append(u.uid)
		for i in int(wave[1]) + int(wave[2]):
			var p: Vector3 = c + away * (float(wave[3]) - 15.0 + 12.0 * float(i % 2)) + side * (-45.0 + 90.0 * float(i) / maxf(1.0, float(wave[1]) + float(wave[2]) - 1.0))
			var kind := "mbt" if i < int(wave[1]) else "ifv"
			var v = battle.spawn_unit(battle.goats_team, kind, "goat_grunt", {}, 0, "Horde", -1, sk)
			v.global_transform = Transform3D(Basis(Vector3.UP, atan2(-_face.x, -_face.z)), t.ground_point(p.x, p.z) + Vector3(0, 0.6, 0))
			v.spawn_safe = 0.0
			battle.garrison.append(v.uid)
			_counter.append(v.uid)
	Sfx.play3d("goat_baah", c + away * 120.0 + Vector3(0, 2, 0), 6.0, 0.9)
	Sfx.play3d("goat_horn", c + away * 140.0 + Vector3(0, 2, 0), 4.0)
	battle.net_event("sfx", ["goat_horn", c + away * 140.0 + Vector3(0, 2, 0)])



## The Grand Billy, flat on his back: cartoon stars spinning round his head (every computer).
var _stars: Node3D = null


func _knocked_out(dt: float) -> void:
	if king == null or not is_instance_valid(king):
		for uid in battle.units:
			var u = battle.units[uid]
			if is_instance_valid(u) and str(u.cls) == "goat_king":
				king = u
		if king == null or not is_instance_valid(king):
			return
	if king.alive or show._set != null:          # (the last blow's cutscene has its own: finale_show.gd)
		return
	if _stars == null:
		_stars = Node3D.new()
		add_child(_stars)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.9, 0.25)
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.85, 0.2)
		mat.emission_energy_multiplier = 3.0
		var pm := PrismMesh.new()
		pm.size = Vector3(0.35, 0.35, 0.08)
		for i in 5:
			var a := TAU * i / 5.0
			for flip in 2:
				var mi := MeshInstance3D.new()
				mi.mesh = pm
				mi.material_override = mat
				mi.position = Vector3(cos(a) * 0.9, 0, sin(a) * 0.9)
				mi.rotation.z = PI * flip          # two triangles: a little star
				_stars.add_child(mi)
		Sfx.play3d("goat_hurt", king.global_position + Vector3(0, 1, 0), 4.0, 0.7)
		if Settings.blood:
			_bloody(king)
	var head: Vector3 = king.global_position + Vector3(0, 1.1, 0)
	if king.model and king.model.find_child("Head", true, false):
		head = (king.model.find_child("Head", true, false) as Node3D).global_position + Vector3(0, 0.7, 0)
	_stars.global_position = head
	_stars.rotation.y += dt * 3.0
	for c in _stars.get_children():
		c.rotation.y = -_stars.rotation.y


## The beaten Grand Billy: blood on his fur and a pool under him (Settings.blood).
func _bloody(k: Node) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.42, 0.02, 0.02)
	mat.roughness = 0.25
	mat.metallic_specular = 0.8
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 9:
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = rng.randf_range(0.08, 0.16)
		sm.height = sm.radius * 0.5
		mi.mesh = sm
		mi.material_override = mat
		mi.position = Vector3(rng.randf_range(-0.3, 0.3), rng.randf_range(0.9, 2.1), rng.randf_range(-0.25, 0.25))
		mi.rotation = Vector3(rng.randf() * TAU, rng.randf() * TAU, 0)
		(k.model if k.model else k).add_child(mi)
	var pool := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.4
	cm.bottom_radius = 1.4
	cm.height = 0.02
	pool.mesh = cm
	pool.material_override = mat
	add_child(pool)
	pool.global_position = k.global_position + Vector3(0, 0.03, 0)
	pool.scale = Vector3(0.1, 1, 0.1)
	create_tween().tween_property(pool, "scale", Vector3(1, 1, 1.4), 4.0)


func king_last_hp() -> void:
	if _king_low:
		return
	_king_low = true
	battle.hud.message("HE'S WOBBLING! FINISH HIM WITH A HEADBUTT (press 2)!", 6.0)
	if battle.radio:
		battle.radio.say("HQ", "He's done for! Headbutt him! Show that goat how it feels!", -1, 4, "", 0.0, 1.0)


## The level's boss comes out of the goats' base (host): the level is won only when it's down.
func _spawn_boss() -> void:
	boss_out = true
	var id := str(level["boss"])
	var b: Vector3 = battle.terrain.bases[0]
	var p: Vector3 = battle.terrain.ground_point(b.x + 40.0, b.z)
	var info: Dictionary = boss_info()
	if GD.GOAT_BOSSES.has(id):
		# a boss in a vehicle: an ordinary goat tank or jet, made huge and very tough
		boss = battle.spawn_unit(int(battle.goats_team), str(info["veh"]), "goat_gunner", {}, 0, str(info["name"]), -1, float(info["skill"]))
		if not boss.air:
			boss.global_position = p + Vector3(0, 1.0, 0)
		boss.max_hp = float(info["hp"]) * float(battle.goat_diff.get("boss", 1.0))
		boss.hp = boss.max_hp
		boss.spawn_safe = 0.0
		for st in boss.weapons:
			st["dmg_mul"] = float(st.get("dmg_mul", 1.0)) * float(info["dmg"])
		battle.garrison.append(int(boss.uid))          # its brain runs with the garrison's (it never comes back)
		_boss_dress(boss)
	else:
		boss = battle.spawn_monster(id, p, Vector3(1, 0, 0))
		boss.max_hp *= float(battle.goat_diff.get("boss", 1.0))
		boss.hp = boss.max_hp
	battle.hud.message("%s IS HERE! %s" % [str(info["name"]).to_upper(), str(info.get("how", "")).split(".")[0] + "!"], 6.0)
	if battle.radio:
		battle.radio.say("HQ", "All units! %s, %s, is coming out of their base! Hit %s!" % [str(info["name"]), str(info["title"]), str(info.get("weak_name", "it"))], -1, 4, "", 0.0, 1.0)
	_changed = true


## What the HUD and the radio say about this level's boss: the Ram King's monster data, or a vehicle boss's.
func boss_info() -> Dictionary:
	var id := str(level.get("boss", ""))
	return GD.GOAT_BOSSES[id] if GD.GOAT_BOSSES.has(id) else GD.MONSTERS.get(id, {})


## A vehicle boss looks the part: everything about it bigger (the model, and what rounds hit). Every computer does
## this to its own copy (friends know it by its name).
func _boss_dress(u: Node) -> void:
	if u.has_meta("boss"):
		return
	u.set_meta("boss", true)
	var k := float(boss_info().get("scale", 1.5))
	if u.model:
		u.model.scale = Vector3.ONE * k
	for c in u.get_children():
		if c is CollisionShape3D and (c as CollisionShape3D).shape is BoxShape3D:
			var bs: BoxShape3D = ((c as CollisionShape3D).shape as BoxShape3D).duplicate()
			bs.size *= k
			(c as CollisionShape3D).shape = bs
			(c as CollisionShape3D).position *= k


## The boss on this computer (the host's, or a friend's copy), or null.
func boss_unit() -> Node:
	if boss and is_instance_valid(boss):
		return boss
	if GD.GOAT_BOSSES.has(str(level.get("boss", ""))):
		var nm := str(boss_info()["name"])
		for uid in battle.units:
			var u = battle.units[uid]
			if is_instance_valid(u) and u.is_vehicle and str(u.pname) == nm and int(u.team) == int(battle.goats_team):
				boss = u
				_boss_dress(u)
				return u
		return null
	for m in battle.monsters:
		if is_instance_valid(m) and str(m.kind) == str(level.get("boss", "")):
			boss = m
			return m
	return null


func boss_alive() -> bool:
	var b2 := boss_unit()
	return b2 != null and b2.alive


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
	_add_lives(int(s["n"]) * HOSTAGE_LIVES)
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
		if level.get("final", false) and not finale:
			_start_finale()          # the Comet Crater: the Grand Billy steps out
		elif str(level.get("boss", "")) != "" and not boss_info().is_empty() and not boss_out:
			_spawn_boss()            # the HQ is ours... and here comes the boss
		elif boss == null or not is_instance_valid(boss) or not boss.alive:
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
			battle.hud.message("GOAT STATUE DESTROYED! The goats are losing their glow!  +%d LIVES" % STATUE_LIVES, 4.0)
			if r:
				r.on_goat("statue", s["pos"])
		"freed":
			battle.hud.message("HOSTAGES FREED! %d people are safe and join your army: +%d LIVES" % [int(s["n"]), int(s["n"]) * HOSTAGE_LIVES], 4.0)
			if r:
				r.on_goat("freed", s["pen_pos"])
		"liberated":
			battle.hud.message("SECTOR LIBERATED! You can deploy at %s now." % flag_name(int(s["flag"])), 4.5)
			if r:
				r.on_goat("liberated", s["pos"])
		"won":
			if level.get("final", false):
				battle.hud.message("THE HORNED HORDE IS BEATEN! HUMANITY IS FREE!", 8.0)
				battle.hud.message("The comet's glow is gone. The goats are just goats again.", 8.0)
				_party_t = 30.0
			else:
				battle.hud.message("%s IS FREE! HUMANITY STRIKES BACK!" % str(level.get("place", "THE VALLEY")).to_upper(), 6.0)
			celebrate()
		"barn":
			battle.hud.message("GOAT BARN SMASHED! No more goats or tanks come from it!", 5.0)
			if r:
				r.on_goat("barn", s["barn_pos"])
		"no_reserve":
			battle.hud.message("THE GOATS RAN OUT! No more are coming here. Finish them off!", 5.0)
			if r:
				r.on_goat("no_reserve", s["pos"])
		"evolved":
			battle.hud.message("THE GOATS EVOLVED! EVOLUTION %d: they're tougher now. Smash the statue!" % level_now(), 4.0)
			if r:
				r.on_goat("evolved", s["pos"])


func flag_name(f: int) -> String:
	return "FLAG " + "ABCDE"[f] if f >= 0 and f < 5 else "the HQ"


func _physics_process(dt: float) -> void:
	if battle == null:
		return
	if Settings.has_arg("boss-test") and battle.host and float(battle.clock) > 4.0 and not boss_out and not boss_info().is_empty():
		_spawn_boss()          # --boss-test: the level's boss comes out at once
		print("BOSS out: %s hp=%d" % [str(boss.pname), int(boss.max_hp)])
	if Settings.has_arg("boss-test") and Settings.has_arg("screenshot") and boss and is_instance_valid(boss) and float(battle.clock) > 6.0 and not has_meta("parked"):
		# for a picture: you, 45 m in front of the boss, looking at it
		set_meta("parked", true)
		var mu = battle.my_unit()
		if mu:
			var bp2: Vector3 = boss.global_position
			var at := bp2 + Vector3(70, 0, 70)
			at.y = battle.terrain.height_at(at.x, at.z) + 1.0
			mu.global_position = at
			mu.spawn_safe = 99.0
			mu.max_hp = 1e9
			mu.hp = 1e9          # (the picture, not the fight)
			battle.cam_rig.yaw = atan2(-(bp2.x - at.x), -(bp2.z - at.z))
			battle.cam_rig.pitch = 0.02
	if Settings.has_arg("boss-test") and boss and is_instance_valid(boss) and int(float(battle.clock)) % 8 == 0 and Engine.get_physics_frames() % 60 == 0:
		print("BOSS %s alive=%s hp=%d pos=%s speed=%.0f" % [str(boss.pname), str(boss.alive), int(boss.hp), str(boss.global_position.snapped(Vector3.ONE)), float(boss.get("speed") if boss.get("speed") != null else 0.0)])
	if Settings.has_arg("skip-sectors") and battle.host and float(battle.clock) > 1.0 and not get_meta("skipped", false):
		# --skip-sectors=N: the first N sectors are liberated at once (to test later ones)
		set_meta("skipped", true)
		for i in mini(int(Settings.arg("skip-sectors", "1")), sectors.size() - 1):
			_statue_down(i, 0)
			_open_pen(i, [])
	if Settings.has_arg("finale-test") and battle.host and finale and king and is_instance_valid(king) and king.alive \
			and fmod(_finale_t, 0.5) < dt:
		# --finale-test (with --win-test on the final level): shoot him down to half (the challenge), then knife him
		# and finish him with a headbutt
		if _phase == "guard" and _finale_t > 6.0:
			king.take_damage(300.0, 0, "cannon120", "")
		elif _phase == "duel" and _phase_t > 3.0:
			king.take_damage(400.0, 0, "knife", "melee")
			if king.hp <= 1.0:
				king.take_damage(400.0, 0, "headbutt_h", "melee")
	if Settings.has_arg("smash-barns") and battle.host and float(battle.clock) > 12.0 and not get_meta("barns", false):
		set_meta("barns", true)         # --smash-barns: every barn falls 12 s in (to see the rubble and the messages)
		for i in sectors.size():
			_barn_down(i, 0)
	if Settings.has_arg("win-test") and battle.host and not won and float(battle.clock) > float(Settings.arg("win-at", "6")):
		# --win-test: every statue falls and every pen opens 6 s in (to see the victory)
		for i in sectors.size():
			_statue_down(i, 0)
			_open_pen(i, [])
	if battle.host and battle.state == "playing" and finale and not won:
		_finale_steps(dt)
	if battle.host and battle.state == "playing" and boss_alive():
		# the boss must never end up where nobody can reach it (out at sea, off the map): back to its base
		var bp: Vector3 = boss.global_position
		var t: Node = battle.terrain
		if not boss.air and (not t.in_battle_area(bp) or t.water_depth(bp.x, bp.z) > 3.0):
			_boss_lost_t += dt
			if _boss_lost_t > 6.0:
				_boss_lost_t = 0.0
				var b0: Vector3 = t.bases[0]
				boss.global_position = t.ground_point(b0.x + 40.0, b0.z)
				battle.hud.message("%s STOMPS BACK TO HIS BASE!" % str(boss.pname).to_upper(), 4.0)
		else:
			_boss_lost_t = 0.0
	if battle.host and battle.state == "playing" and boss_out and not won and boss and is_instance_valid(boss) and not boss.alive:
		won = true          # the boss is down: the level is won
		_announce("won", sectors.back())
		_changed = true
	if finale:
		_finale_t += dt
		_knocked_out(dt)
	if battle.host and battle.state == "playing":
		var s := cur()
		if not s.is_empty() and s["up"]:
			var before := level_now()
			evo = minf(EVO_MAX, evo + EVO_RATE * float(level.get("evo_rate", 1.0)) * float(battle.goat_diff.get("evo", 1.0)) * dt)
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
	if not _told_back and not finale and battle.hud and float(battle.clock) > 40.0 and battle.state == "playing":
		_told_back = true          # the goats keep coming: say how to stop them (once, on every computer)
		battle.hud.message("THE GOATS KEEP COMING BACK from their RED BARN!", 6.0)
		battle.hud.tip("goats_back", "You can't stop the goats just by shooting them: they come back from their big RED BARN. SMASH THE BARN (tank shells, rockets, bombs) or beat the number of goats shown at the top, and no more come. Then smash the statue and free the hostages!", 12.0, 600.0)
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
## [current, evo, freed, won/finale/phase, beaten, then per sector: hp, prog, flags (1 up, 2 open, 4 liberated,
## 8 barn up), barn hp, reserve]
const STATE_HEAD := 5
const STATE_PER := 5


func state() -> PackedFloat32Array:
	var a := PackedFloat32Array([float(current), evo, float(freed), (1.0 if won else 0.0) + (2.0 if finale else 0.0) + 4.0 * float(maxi(0, PHASES.find(_phase))), float(beaten)])
	for s in sectors:
		a.append(float(s["hp"]))
		a.append(float(s["prog"]))
		a.append(float(int(s["up"]) | (int(s["open"]) << 1) | (int(s["liberated"]) << 2) | (int(s["barn_up"]) << 3)))
		a.append(float(s["barn_hp"]))
		a.append(float(s["reserve"]))
	return a


func _sync_now() -> void:
	_changed = true


func _send_state() -> void:
	if battle.online and battle.host:
		battle.send_goat_state(state())


## A friend: the host's state (checked: size, finite numbers). Starts the falls and releases it hadn't seen.
func apply_state(a: PackedFloat32Array) -> void:
	if a.size() != STATE_HEAD + sectors.size() * STATE_PER:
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
	beaten = clampi(int(a[4]), 0, 1000000)
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		var o := STATE_HEAD + i * STATE_PER
		s["hp"] = clampf(a[o], 0.0, float(s["max"]))
		s["prog"] = clampf(a[o + 1], 0.0, 1.0)
		var f := int(a[o + 2])
		var up := (f & 1) != 0
		var open := (f & 2) != 0
		var lib := (f & 4) != 0
		var barn_up := (f & 8) != 0
		s["barn_hp"] = clampf(a[o + 3], 0.0, float(s["barn_max"]))
		var res := clampi(int(a[o + 4]), 0, int(s["reserve_max"]))
		if int(s["reserve"]) > 0 and res == 0 and s["barn_up"] and barn_up:
			_announce("no_reserve", s)
		s["reserve"] = res
		if s["barn_up"] and not barn_up:
			s["barn_up"] = false
			_smash_barn(s)
			_announce("barn", s)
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
	var flags := int(a[3])
	won = (flags & 1) != 0
	var ph_i := clampi(flags >> 2, 0, PHASES.size() - 1)
	if (flags & 2) != 0 and not finale:
		finale = true
		battle.hud.message("THE GRAND BILLY STEPS OUT WITH HIS ROYAL GUARD! OPEN FIRE!", 7.0)
	if finale and PHASES[ph_i] != _phase:
		_phase = PHASES[ph_i]
		guns_jammed = _phase in ["challenge", "duel", "down"]
		if guns_jammed:
			for uid in battle.units:
				var u = battle.units[uid]
				if is_instance_valid(u) and not u.is_vehicle and int(u.team) != int(battle.goats_team):
					arm_for_melee(u)
		_phase_msg(_phase)
	if won and not was_won and not sectors.is_empty():
		_announce("won", sectors.back())
	if Settings.has_arg("probe") and Time.get_ticks_msec() / 1000.0 > _probe_t:
		_probe_t = Time.get_ticks_msec() / 1000.0 + 8.0
		print("CLIENT " + probe_line())


## --probe: one line of the level's state.
func probe_line() -> String:
	var parts := []
	parts.append("lv=%s" % str(level.get("id", "?")))
	if not cur().is_empty():
		parts.append("at=%s" % str((cur()["pos"] as Vector3).snapped(Vector3(1, 1, 1))))
	if finale:
		parts.append("FINALE phase=%s king=%s horde=%d jammed=%s cut=%s air=%.1f rounds=%d" % [_phase, str(int(king.hp)) if king and is_instance_valid(king) else "gone", show.horde().size() if _phase in ["counter", "strike", "won"] else 0, str(guns_jammed), show.cut, show.air_t, show._ords.size()])
	for i in sectors.size():
		var s: Dictionary = sectors[i]
		parts.append("%s%d:statue=%d%% pen=%d%% barn=%d%% res=%d%s" % ["HQ" if s["hq"] else "S", i + 1, int(100.0 * float(s["hp"]) / float(s["max"])),
			int(100.0 * float(s["prog"])), int(100.0 * float(s["barn_hp"]) / float(s["barn_max"])), int(s["reserve"]), " LIBERATED" if s["liberated"] else ""])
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
	return "GOAT t=%d current=%d evo=%.2f freed=%d/%d won=%s beaten=%d stopped=%s near=%s%s | %s" % [int(battle.clock), current, evo, freed, total, won, beaten, str(goats_stopped()), str(near), pen_info, " ".join(parts)]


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
