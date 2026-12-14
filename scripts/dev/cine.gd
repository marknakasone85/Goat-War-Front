extends Node
## Dev tool, left out of the exported game (export_presets.cfg excludes scripts/dev): a film director for the
## README's screenshots. `--cine=<folder>` runs the battle with the HUD hidden and the sound off; the camera
## jumps to the action as it happens (a big gun firing, an explosion, a vehicle destroyed, a building coming
## down, a monster's attack, an aircraft low over the ground) and saves JPGs there. Use the usual battle flags
## (--solo --map=dunes --fight=force, --monster=N, --fight=assault --map=dunetown) and a window (not --headless):
##   --cine-mode=armor|air|monster|town|all   what to film (default all)
##   --cine-count=N    stop after N shots (40)      --cine-gap=S    seconds between shots (2.0)
##   --cine-start=S    no shots before this (15)    --cine-quit     quit after the last shot
##   --cine-seed=N     the same camera choices again
##   --cine-sun=E,A    the sun E degrees up from azimuth A, warm (an evening look; the map's own sun without it)
##   --cine-stage=S    at S seconds (and every --cine-stage-every=75 after), line up to 7 ground vehicles of each
##                     team 300 m apart on open ground, facing each other: a tank battle right there
## battle.gd sends cine_event(kind, pos, src, who, victim): "fire" (big guns, missiles, rockets, bombs),
## "blast" (every explosion), "kill" (any unit), "collapse" (a building floor coming down).

const UP := Vector3.UP

var battle: Node
var cam: Camera3D
var dir := ""
var mode := "all"
var count := 40
var gap := 2.0
var start := 15.0
var shots := 0
var t := 0.0
var _last := -99.0
var _shot := {}                 # the shot being taken now (see _run)
var _rng := RandomNumberGenerator.new()
var _q := PhysicsRayQueryParameters3D.new()
var _used := {}                 # uid -> times it was the star (spread the shots around)
var _kinds := {}                # shot kind -> how many taken
var _mon_act := {}              # monster uid -> the action it was doing last frame
var _chase_t := 0.0
var _convoy_t := 0.0
var _stage_next := INF


func setup(b: Node) -> void:
	battle = b
	cam = b.cam_rig.cam
	b.cam_rig.set_process(false)
	b.cam_rig.set_process_unhandled_input(false)
	b.hud.visible = false
	if b.fx and "full_detail" in b.fx:
		b.fx.full_detail = true
	AudioServer.set_bus_mute(0, true)
	dir = Settings.arg("cine")
	mode = Settings.arg("cine-mode", "all")
	count = int(Settings.arg("cine-count", "40"))
	gap = float(Settings.arg("cine-gap", "2.0"))
	start = float(Settings.arg("cine-start", "15"))
	_rng.seed = int(Settings.arg("cine-seed", str(Time.get_ticks_usec())))
	DirAccess.make_dir_recursive_absolute(dir)
	if Settings.has_arg("cine-stage"):
		_stage_next = float(Settings.arg("cine-stage", "6"))
	_q.collision_mask = 1 | 8
	b.cine_event.connect(_on_event)
	if Settings.has_arg("cine-sun") and b.get("_sun"):
		var ea := Settings.arg("cine-sun").split(",")
		var sun: DirectionalLight3D = b._sun
		sun.rotation = Vector3(-deg_to_rad(float(ea[0])), deg_to_rad(float(ea[1]) if ea.size() > 1 else 40.0), 0.0)
		sun.light_color = Color(1.0, 0.78, 0.55)
		sun.light_energy = 1.25
	print("CINE ready mode=%s dir=%s" % [mode, dir])


func _process(dt: float) -> void:
	t += dt
	if t >= _stage_next:
		_stage_next = t + float(Settings.arg("cine-stage-every", "75"))
		_stage_clash()
	if not _shot.is_empty():
		_run(dt)
		return
	if shots >= count or t < start:
		return
	if mode in ["monster", "all"]:
		_watch_monsters()
	if mode in ["air", "all"] and t - _last > gap:
		_chase_t += dt
		if _chase_t > (5.0 if mode == "air" else 14.0):
			_chase_t = 0.0
			_chase_any()
	if mode in ["armor", "all", "town"] and t - _last > gap and _shot.is_empty():
		_convoy_t += dt
		if _convoy_t > 8.0:
			_convoy_t = 0.0
			_convoy()


# ---------------------------------------------------------------- events from the battle
func _on_event(kind: String, pos: Vector3, src: Vector3, who: Node, victim: Node) -> void:
	if not _shot.is_empty() or shots >= count or t < start:
		return
	var since := t - _last
	if since < gap * (0.5 if kind == "kill" or kind == "collapse" else 1.0):
		return
	var w: Node = who if who != null and is_instance_valid(who) else null
	var v: Node = victim if victim != null and is_instance_valid(victim) else null
	if not _fits(kind, pos, w, v):
		return
	var s := {}
	match kind:
		"fire":
			if w == null or w.get("is_monster") == true or _rng.randf() > 0.55:
				return
			if w.air:
				s = _chase(w, [0.12, 0.45], "launch")
			elif w.is_vehicle:
				var m := _monster_near(pos, 400.0)
				s = _versus(w, m) if m and _rng.randf() < 0.6 else _shooter(w, src)
			else:
				return
		"blast":
			if _rng.randf() > 0.5 or pos.y - _ground(pos) > 12.0:     # not the flak bursts up in the sky
				return
			var m := _monster_near(pos, 60.0)
			if m and w and w.is_vehicle and not w.air and _rng.randf() < 0.6:
				s = _versus(w, m)
				if not s.is_empty():
					s["times"] = [0.2, 0.5]
			if s.is_empty():
				# only explosions next to something worth seeing: a vehicle, a monster, a town building
				var tgt: Node = v if v != null and v.is_vehicle else _unit_near(pos, 14.0)
				if tgt == null and not (mode == "town" and _building_near(pos, 6.0)):
					return
				var shooter: Vector3 = src if src != Vector3.INF else (w.global_position if w else Vector3.INF)
				s = _impact(pos, shooter, tgt, 16.0, 34.0, [0.28, 0.6])
			s["kind"] = "blast"
		"kill":
			if v == null or not v.is_vehicle:
				if v == null or _rng.randf() > 0.05:
					return
			var r: float = 10.0
			if v.is_vehicle:
				r = (v.data["box"] as Vector3).length() * 2.0 + 8.0
			if v.get("is_monster") == true:
				r = float(v.info["height"]) * 2.2
			var shooter: Vector3 = w.global_position if w else Vector3.INF
			if v.air and v.global_position.y - _ground(v.global_position) > 30.0:
				s = _chase(v, [0.25, 0.9], "shot down")
			else:
				s = _impact(_center(v), shooter, v, r * 0.7, r * 1.2, [0.3, 0.75, 1.3])
			s["kind"] = "kill"
		"collapse":
			var c := pos + UP * 6.0
			s = _impact(c, src, null, 34.0, 60.0, [0.4, 1.3, 2.4])
			s["kind"] = "collapse"
	if s.is_empty() or not s.has("times"):
		return
	_begin(s, w if kind != "kill" else v)


## Whether this event is what we're filming (--cine-mode).
func _fits(kind: String, pos: Vector3, w: Node, v: Node) -> bool:
	match mode:
		"armor":
			if kind == "fire" or kind == "blast":
				return w != null and w.is_vehicle and not w.air and w.get("is_monster") != true
			return v != null and v.is_vehicle and not v.air
		"air":
			return (w != null and w.air) or (v != null and v.air)
		"monster":
			return _monster_near(pos, 180.0) != null or (w != null and w.get("is_monster") == true)
		"town":
			return battle.assault and (kind != "fire" or (w != null and w.is_vehicle))
	return true


func _begin(s: Dictionary, star: Node) -> void:
	if star:
		var uid := int(star.uid)
		_used[uid] = int(_used.get(uid, 0)) + 1
	s["t"] = 0.0
	s["star"] = (str(star.kind) if star else "")
	_shot = s
	_place()          # now, so the very next frame is already the shot


# ---------------------------------------------------------------- shots
## Low, beside the explosion (or the wreck), looking at it; the shooter's side of it most of the time.
func _impact(p: Vector3, shooter: Vector3, v: Node, r0: float, r1: float, times: Array) -> Dictionary:
	var d := Vector3.FORWARD.rotated(UP, _rng.randf() * TAU)
	if shooter != Vector3.INF:
		var dd := p - shooter
		dd.y = 0.0
		if dd.length() > 1.0:
			d = dd.normalized()
	var angles := [110.0, -110.0, 150.0, -150.0, 70.0, -70.0, 180.0, 30.0, -30.0, 0.0]
	_shuffle_front(angles, 4)
	var look := p + UP * _rng.randf_range(0.6, 2.0)
	if v and is_instance_valid(v):
		look = _center(v).lerp(look, 0.35) if _center(v).distance_to(p) > 2.0 else _center(v)
	for a in angles:
		var r := _rng.randf_range(r0, r1)
		var c: Vector3 = p + d.rotated(UP, deg_to_rad(float(a))) * r
		c.y = _ground(c) + _rng.randf_range(1.6, 4.0)
		if c.y < p.y - 6.0:
			c.y = p.y - 3.0
		if _clear(c, look) and _open(c, look):
			return {"pos": c, "look": look, "fov": _rng.randf_range(42.0, 55.0), "times": times, "kind": "impact"}
	return {}


## A big gun or a missile firing: either from behind and beside the vehicle (the target ahead) or from in
## front, off to one side (the muzzle blast coming towards us).
func _shooter(u: Node, aim: Vector3) -> Dictionary:
	var gp: Vector3 = u.global_position
	var d := -(u.global_basis.z as Vector3)
	if aim != Vector3.INF and aim.distance_to(gp) > 5.0:
		d = aim - gp
	var tm: Node3D = u.model.get_node_or_null("Turret") if u.model else null
	if tm:
		d = -tm.global_basis.z
	d.y = 0.0
	d = d.normalized()
	var size: float = (u.data["box"] as Vector3).length() if u.is_vehicle else 2.0
	var side_s := 1.0 if _rng.randf() < 0.5 else -1.0
	var front := _rng.randf() < 0.55
	for k in range(6):
		var off: Vector3
		var look: Vector3
		if front:
			var a := deg_to_rad(_rng.randf_range(28.0, 55.0)) * side_s
			off = d.rotated(UP, a) * (size * 1.5 + _rng.randf_range(5.0, 10.0))
			look = _center(u) + d * size * 0.15
		else:
			var side := d.cross(UP).normalized() * side_s
			off = -d * (size * 1.3 + _rng.randf_range(4.0, 8.0)) + side * (size * 0.5 + _rng.randf_range(1.5, 4.0))
			look = _center(u) + d * _rng.randf_range(25.0, 60.0)
		var c: Vector3 = gp + off
		c.y = _ground(c) + _rng.randf_range(1.1, 2.6)
		if _clear(c, _center(u)):
			return {"anchor": u, "off": c - gp, "look_node": u if front else null, "look_off": look - gp,
				"look": look, "fov": _rng.randf_range(44.0, 56.0), "times": [0.03, 0.12], "kind": "fire_front" if front else "fire_rear"}
		front = not front
		side_s = -side_s
	return {}


## A ground vehicle and a monster in one frame: low behind the vehicle, looking up at the monster.
func _versus(u: Node, m: Node) -> Dictionary:
	if m == null:
		return {}
	var gp: Vector3 = u.global_position
	var mc: Vector3 = m.center()
	var d := mc - gp
	d.y = 0.0
	var dist := d.length()
	if dist < 15.0 or dist > 450.0:
		return {}
	d = d.normalized()
	var size: float = (u.data["box"] as Vector3).length() if u.is_vehicle else 2.0
	var h := float(m.info["height"])
	for k in range(4):
		var side_s := 1.0 if k % 2 == 0 else -1.0
		var off := -d * (size * 1.1 + _rng.randf_range(3.0, 7.0)) + d.cross(UP).normalized() * side_s * (size * 0.45 + _rng.randf_range(1.0, 3.0))
		var c: Vector3 = gp + off
		c.y = _ground(c) + _rng.randf_range(1.0, 2.2)
		if _clear(c, mc):
			var cd := c.distance_to(mc)
			var fov := clampf(rad_to_deg(2.0 * atan(h * 0.85 / cd)), 26.0, 62.0)
			var look := mc.lerp(_center(u), 0.12)
			return {"anchor": u, "off": c - gp, "look_node": m, "look_off": look - m.global_position, "look": look,
				"fov": fov, "times": [0.04, 0.2], "kind": "versus"}
	return {}


## Riding along with an aircraft: behind and beside it, looking past it.
func _chase(u: Node, times: Array, why: String) -> Dictionary:
	var size: float = (u.data["box"] as Vector3).length() if u.is_vehicle else 4.0
	var side_s := 1.0 if _rng.randf() < 0.5 else -1.0
	var heli := str(u.data.get("kind", "")) == "heli"
	var local := Vector3(side_s * size * _rng.randf_range(0.45, 0.8), size * _rng.randf_range(0.12, 0.3), size * _rng.randf_range(1.0, 1.5))
	var look_local := Vector3(0, 0, -size * (2.5 if heli else 4.0))
	if _rng.randf() < 0.3:
		local = Vector3(side_s * size * 0.9, -size * 0.05, -size * _rng.randf_range(0.6, 1.0))     # ahead and to the side, looking back at it
		look_local = Vector3(0, 0, size * 0.25)
	return {"anchor": u, "local": local, "look_node": u, "look_local": look_local,
		"look": u.global_position, "fov": _rng.randf_range(48.0, 60.0), "times": times, "kind": "chase_" + why.replace(" ", "_")}


## Every now and then (air mode): ride along with an aircraft low over the ground.
func _chase_any() -> void:
	var best: Node = null
	var best_score := -1.0
	for uid in battle.units:
		var u = battle.units[uid]
		if not is_instance_valid(u) or not u.alive or not u.air or u.get("is_monster") == true:
			continue
		var agl: float = u.global_position.y - _ground(u.global_position)
		if agl > 260.0 or u.linear_velocity.length() < 15.0:
			continue
		var score := 300.0 - agl - 60.0 * float(_used.get(int(u.uid), 0)) + _rng.randf() * 80.0
		if score > best_score:
			best_score = score
			best = u
	if best:
		_begin(_chase(best, [0.35], "low pass"), best)


## A monster's attack: film its wind-up and the moment it lands, from beside a tank near it.
func _watch_monsters() -> void:
	for m in battle.monsters:
		if not is_instance_valid(m) or not m.alive:
			continue
		var was := str(_mon_act.get(int(m.uid), ""))
		var now := str(m.action)
		_mon_act[int(m.uid)] = now
		if now == "" or now == was or t - _last < gap or not _shot.is_empty():
			continue
		var land := maxf(0.05, float(m.act_wind) - float(m.act_t))
		var s := {}
		var u := _vehicle_near(m.global_position, 320.0)
		if u and _rng.randf() < 0.7:
			s = _versus(u, m)
		if s.is_empty():
			var h := float(m.info["height"])
			s = _impact(m.center(), Vector3.INF, m, h * 1.6, h * 2.6, [])
		if s.is_empty():
			continue
		s["times"] = [land * 0.55, land + 0.12, land + 0.6]
		s["kind"] = "monster_" + now
		_begin(s, m)


func _run(dt: float) -> void:
	_shot["t"] = float(_shot["t"]) + dt
	_place()
	var times: Array = _shot["times"]
	if times.is_empty():
		_shot = {}
		return
	if float(_shot["t"]) >= float(times[0]):
		times.pop_front()
		_save()
		if times.is_empty():
			_shot = {}
			_last = t
			if shots >= count:
				print("CINE done: %d shots %s" % [shots, str(_kinds)])
				if Settings.has_arg("cine-quit"):
					Settings.quit_game()


func _place() -> void:
	var s := _shot
	var a = s.get("anchor")
	var p: Vector3
	if a != null and is_instance_valid(a):
		if s.has("local"):
			p = (a as Node3D).global_transform * (s["local"] as Vector3)
		else:
			p = (a as Node3D).global_position + (s["off"] as Vector3)
	elif s.has("pos"):
		p = s["pos"]
	elif cam:
		p = cam.global_position
	var g := _ground(p)
	if p.y < g + 0.8:
		p.y = g + 0.8
	var l: Vector3 = s["look"]
	var ln = s.get("look_node")
	if ln != null and is_instance_valid(ln):
		if s.has("look_local"):
			l = (ln as Node3D).global_transform * (s["look_local"] as Vector3)
		elif s.has("look_off"):
			l = (ln as Node3D).global_position + (s["look_off"] as Vector3)
	cam.global_position = p
	if p.distance_to(l) > 0.5:
		cam.look_at(l, UP)
	cam.fov = float(s["fov"])
	cam.h_offset = 0.0
	cam.v_offset = 0.0


func _save() -> void:
	shots += 1
	var k := str(_shot.get("kind", "shot"))
	_kinds[k] = int(_kinds.get(k, 0)) + 1
	var path := "%s/%03d_%s_%s.jpg" % [dir, shots, k, str(_shot.get("star", "")).replace("/", "_")]
	var img := get_viewport().get_texture().get_image()
	if img and not img.is_empty():
		img.save_jpg(path, 0.92)
	print("CINE %s t=%.1f" % [path, t])


# ---------------------------------------------------------------- helpers
func _ground(p: Vector3) -> float:
	return float(battle.terrain.height_at(p.x, p.z))


func _center(u: Node) -> Vector3:
	if u.get("is_monster") == true:
		return u.center()
	if u.is_vehicle:
		return (u as Node3D).global_position + UP * (float(u.data.get("box_y", 0.0)) + (u.data["box"] as Vector3).y * 0.5)
	return (u as Node3D).global_position + UP * 1.0


## Nothing (ground, buildings, trees) between the camera and what it looks at.
func _clear(a: Vector3, b: Vector3) -> bool:
	_q.from = a
	_q.to = b
	_q.exclude = []
	var hit: Dictionary = battle.get_world_3d().direct_space_state.intersect_ray(_q)
	return hit.is_empty() or (hit["position"] as Vector3).distance_to(b) < 5.0


## Not staring into a hillside: the ground a little past what we look at is below the line of sight.
func _open(a: Vector3, b: Vector3) -> bool:
	var d := b - a
	for k in [1.4, 2.2]:
		var q: Vector3 = a + d * float(k)
		if _ground(q) > q.y + 1.0:
			return false
	return true


## A vehicle or monster (alive or a wreck) within r of p.
func _unit_near(p: Vector3, r: float) -> Node:
	for u in battle.units_near(p, r + 4.0):
		if is_instance_valid(u) and u.is_vehicle:
			return u
	return _monster_near(p, r)


func _building_near(p: Vector3, r: float) -> bool:
	var blds = battle.get("_blds")
	if blds == null:
		return false
	for bid in blds:
		var node: Node3D = blds[bid]["node"]
		if Vector2(p.x - node.global_position.x, p.z - node.global_position.z).length() < float(node.get_meta("radius", 10.0)) + r:
			return true
	return false


## The army on the move: low, ahead of a group of vehicles driving together.
func _convoy() -> void:
	var best: Node = null
	var best_n := 0.0
	for uid in battle.units:
		var u = battle.units[uid]
		if not is_instance_valid(u) or not u.alive or not u.is_vehicle or u.air or u.get("is_monster") == true:
			continue
		if u.linear_velocity.length() < 3.0:
			continue
		var n := 0.0
		for o in battle.units_near(u.global_position, 70.0):
			if o != u and o.alive and o.is_vehicle and not o.air and int(o.team) == int(u.team):
				n += 1.0
		n -= 1.5 * float(_used.get(int(u.uid), 0))
		n += _rng.randf()
		if n > best_n:
			best_n = n
			best = u
	if best == null or best_n < 1.5:
		return
	var gp: Vector3 = best.global_position
	var d: Vector3 = best.linear_velocity
	d.y = 0.0
	d = d.normalized()
	var mid := gp
	var k := 1.0
	for o in battle.units_near(gp, 70.0):
		if o.alive and o.is_vehicle and not o.air and int(o.team) == int(best.team):
			mid += o.global_position
			k += 1.0
	mid /= k
	for tries in range(6):
		var side := d.cross(UP).normalized() * (1.0 if _rng.randf() < 0.5 else -1.0)
		var c: Vector3 = gp + d * _rng.randf_range(24.0, 42.0) + side * _rng.randf_range(6.0, 16.0)
		c.y = _ground(c) + _rng.randf_range(1.7, 3.0)
		var look: Vector3 = gp.lerp(mid, 0.4) + UP * 1.8
		if _clear(c, _center(best)) and _open(c, look):
			_begin({"pos": c, "look": look, "fov": _rng.randf_range(36.0, 48.0), "times": [0.15], "kind": "convoy"}, best)
			return


## Line up both teams' ground vehicles on open ground, 300 m apart and facing each other.
func _stage_clash() -> void:
	var tr: Node = battle.terrain
	var b0: Vector3 = tr.bases[0]
	var b1: Vector3 = tr.bases[1]
	var d := b0 - b1          # from Blue's side towards Red's
	d.y = 0.0
	d = d.normalized()
	var side := d.cross(UP).normalized()
	var best := Vector3.INF
	var best_score := INF
	for i in range(60):
		var c := b0.lerp(b1, 0.5) + Vector3(_rng.randf_range(-450.0, 450.0), 0.0, _rng.randf_range(-450.0, 450.0))
		var lo := INF
		var hi := -INF
		var wet := false
		for a in range(-4, 5):
			for b in range(-2, 3):
				var q := c + d * a * 45.0 + side * b * 32.0
				var h := _ground(q)
				lo = minf(lo, h)
				hi = maxf(hi, h)
				if h < float(tr.water_level) + 1.5:
					wet = true
		if not wet and hi - lo < best_score:
			best_score = hi - lo
			best = c
	if best == Vector3.INF:
		return
	var placed := [0, 0]
	for uid in battle.units:
		var u = battle.units[uid]
		if not is_instance_valid(u) or not u.alive or not u.is_vehicle or u.air or u.get("is_monster") == true or u.remote:
			continue
		var team := int(u.team)
		if team < 0 or team > 1 or placed[team] >= 7:
			continue
		var k: int = placed[team]
		placed[team] = k + 1
		var face := d if team == 1 else -d
		var lat := (float(k) - 3.0) * 17.0 + _rng.randf_range(-3.0, 3.0)
		var p: Vector3 = best - face * 150.0 + side * lat - face * _rng.randf_range(-10.0, 10.0)
		p.y = _ground(p) + 0.6
		var rb := u as RigidBody3D
		rb.linear_velocity = Vector3.ZERO
		rb.angular_velocity = Vector3.ZERO
		rb.global_transform = Transform3D(Basis.looking_at(face, UP), p)
	print("CINE stage clash at %s flatness=%.1f blue=%d red=%d" % [str(best.snapped(Vector3.ONE)), best_score, placed[1], placed[0]])


func _monster_near(p: Vector3, r: float) -> Node:
	for m in battle.monsters:
		if is_instance_valid(m) and m.alive and m.global_position.distance_to(p) < r + float(m.info["height"]):
			return m
	return null


## A Blue ground vehicle near p, the least filmed first.
func _vehicle_near(p: Vector3, r: float) -> Node:
	var best: Node = null
	var best_score := INF
	for uid in battle.units:
		var u = battle.units[uid]
		if not is_instance_valid(u) or not u.alive or not u.is_vehicle or u.air or u.get("is_monster") == true:
			continue
		var d: float = u.global_position.distance_to(p)
		if d > r or d < 40.0:
			continue
		var score := d + 120.0 * float(_used.get(int(u.uid), 0)) + _rng.randf() * 60.0
		if score < best_score:
			best_score = score
			best = u
	return best


func _shuffle_front(a: Array, n: int) -> void:
	for i in range(mini(n, a.size())):
		var j := _rng.randi_range(i, mini(n, a.size()) - 1)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp
