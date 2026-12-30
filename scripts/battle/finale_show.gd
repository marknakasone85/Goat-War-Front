extends Node3D
## The Goat War finale's show (2.0.9, the owner: "the camera needs to cut to the goat horde coming and show our air
## power bombing them... the goats and goat tanks need to be shown blowing up"). Every computer runs it:
## - cutscenes (cam.gd cut_to, hud._draw_cut): the Horde's last charge and our air power, shot by shot, with captions; the
##   Grand Billy, all alone now, demanding single combat; and the last blow (2.3.0): the knife, a flash back to the goats
##   headbutting the kids, our soldier's headbutt, and every goat turning back into an ordinary goat. SPACE skips.
## - the aircraft: four attack jets on a bombing run, two attack helicopters hunting the goat tanks with missiles and
##   rockets, the gunship circling high with its 105 mm; the bombs, missiles and shells in flight.
## The host decides what each round hits (`_host_air`) and sends "ord" events so friends draw the same rounds; the
## explosions travel as the usual "boom" events and the kills as kills.

const M := preload("res://scripts/battle/models.gd")
const Animals := preload("res://scripts/battle/models_animal.gd")
const Kit := preload("res://scripts/menu/intro_props.gd")
const Vehicle := preload("res://scripts/battle/vehicle.gd")
const Flashback := preload("res://scripts/menu/flashback.gd")
const GD := preload("res://scripts/data/game_data.gd")

const JET_SPEED := 170.0
const LANES := [-66.0, -22.0, 22.0, 66.0]        # the jets' lanes, metres to the side of the line to the Horde
const ORD_BOMB := 0
const ORD_MISSILE := 1
const ORD_SHELL := 2
const ORD_ROCKET := 3
const ORD_TIME := [1.0, 1.1, 0.85, 0.7]          # seconds in flight
const GS_R := 430.0                              # the gunship's circle
const GS_H := 330.0
const GS_V := 75.0

var gw: Node
var battle: Node
var arena := Vector3.ZERO          # where we stand (the duel)
var dir := Vector3(1, 0, 0)        # from us towards the Horde (flat)
var side := Vector3(0, 0, 1)
var mid0 := Vector3.ZERO           # the Horde's middle when the strike began
var air_t := -1.0                  # seconds since the strike began (-1: no strike)
var _jet_alt := 0.0
var _jets: Array = []
var _helis: Array = []
var _gunship: Node3D = null
var _ords: Array = []              # rounds in flight (dictionaries)
var _aimed := {}                   # host: uid -> air_t when a round was sent at it
var _wave := {}                    # host: uid -> 0 (the front of the Horde) or 1 (the back)
var _spared := {}                  # host: uid -> true: the goats nobody aims at: they turn and run when the charge breaks
var _miss_t := 0.0
var _rock_t := 0.0
var _shell_t := 0.0
var _heli_k := 0

var cut := ""                      # the cutscene playing: "horde", "challenge", "last" or ""
var cut_t := 0.0
var _shot := -1
var _last_mid := Vector3.ZERO
var _won_t := -1.0
var _flashed := false


func setup(g: Node, b: Node) -> void:
	gw = g
	battle = b


# ---------------------------------------------------------------- the Horde, seen from any computer
## The goats still standing in the finale's counterattack (every goat but the Grand Billy).
func horde() -> Array:
	var out := []
	for uid in battle.units:
		var u = battle.units[uid]
		if is_instance_valid(u) and u.alive and int(u.team) == int(battle.goats_team) and str(u.cls) != "goat_king" \
				and u.get("is_monster") != true:
			if gw._phase == "counter" and gw._arena != Vector3.ZERO and u.global_position.distance_to(gw._arena) < 90.0:
				continue          # the Royal Guard, just leaving (a friend's copies of it last a moment longer)
			out.append(u)
	return out


func horde_mid(list: Array = []) -> Vector3:
	if list.is_empty():
		list = horde()
	if list.is_empty():
		return _last_mid
	var m := Vector3.ZERO
	for u in list:
		m += u.global_position
	_last_mid = m / float(list.size())
	return _last_mid


## The back of the Horde (further than its middle): what the gunship shoots at.
func back_mid() -> Vector3:
	var list := horde()
	if list.is_empty():
		return _last_mid
	var m := horde_mid(list)
	var back := []
	for u in list:
		if _along(u.global_position) >= _along(m):
			back.append(u)
	if back.is_empty():
		return m
	var b := Vector3.ZERO
	for u in back:
		b += u.global_position
	return b / float(back.size())


func _along(p: Vector3) -> float:
	var f := p - arena
	f.y = 0.0
	return f.dot(dir)


func _side_of(p: Vector3) -> float:
	var f := p - arena
	f.y = 0.0
	return f.dot(side)


func _ground(p: Vector3, up: float) -> Vector3:
	return Vector3(p.x, battle.terrain.height_at(p.x, p.z) + up, p.z)


# ---------------------------------------------------------------- the strike (every computer)
func begin_strike(a: Vector3, d: Vector3, m: Vector3) -> void:
	if air_t >= 0.0:
		return
	arena = a
	d.y = 0.0
	dir = d.normalized() if d.length() > 0.5 else Vector3(1, 0, 0)
	side = dir.cross(Vector3.UP).normalized()
	mid0 = m
	_last_mid = m
	air_t = 0.0
	# one height for the whole run, over the highest ground on the way
	_jet_alt = 0.0
	for i in 30:
		var p := arena + dir * (-420.0 + 50.0 * i)
		_jet_alt = maxf(_jet_alt, battle.terrain.height_at(p.x, p.z))
	_jet_alt += 62.0
	var ours := 1 - int(battle.goats_team)
	for k in 4:
		_jets.append(_aircraft(M.build_vehicle("attack_jet", ours, "grey"), "jet", 1.0))
	for k in 2:
		var h := _aircraft(M.build_vehicle("attack_heli", ours, "grey"), "heli", 0.8)
		h.visible = false
		_helis.append(h)
	_gunship = _aircraft(M.build_vehicle("gunship", ours, "grey"), "heli", 0.35)
	_gunship.visible = false
	if battle.host:
		var cut_at := _along(m)
		for u in horde():
			_wave[u.uid] = 1 if _along(u.global_position) > cut_at + 10.0 else 0
		var foot := horde().filter(func(x) -> bool: return not x.is_vehicle)
		foot.sort_custom(func(x, y) -> bool: return _along(x.global_position) > _along(y.global_position))
		for k in mini(9, foot.size()):
			_spared[foot[k].uid] = true
	_fly(0.0)


func _aircraft(model: Node3D, eng: String, rpm: float) -> Node3D:
	add_child(model)
	var snd := Sfx.engine(eng)
	model.add_child(snd)
	snd.play()
	Sfx.set_engine(snd, rpm, 1.0)
	return model


func _jet_along(k: int) -> float:
	return -420.0 + air_t * JET_SPEED - 30.0 * float(k)


func jet_pos(k: int) -> Vector3:
	var a := _jet_along(k)
	var p: Vector3 = arena + dir * a + side * float(LANES[k])
	var past: float = maxf(0.0, a - (_along(mid0) + 250.0))
	p.y = _jet_alt + 5.0 * float(k) + past * 0.45      # pull up and away once past the Horde
	return p


func heli_pos(k: int) -> Vector3:
	var s := -1.0 if k == 0 else 1.0
	var f := smoothstep(3.0, 7.5, air_t)
	var p: Vector3 = (arena - dir * 260.0 + side * s * 70.0).lerp(arena + dir * 45.0 + side * s * 55.0, f)
	return _ground(p, 26.0 + 1.5 * sin(air_t * 1.3 + float(k) * 2.0))


func _gs_angle() -> float:
	return atan2(-dir.z, -dir.x) - air_t * GS_V / GS_R


func gunship_pos() -> Vector3:
	var a := _gs_angle()
	return Vector3(mid0.x + cos(a) * GS_R, mid0.y + GS_H, mid0.z + sin(a) * GS_R)


func _fly(dt: float) -> void:
	for k in _jets.size():
		if not is_instance_valid(_jets[k]):
			continue
		var j: Node3D = _jets[k]
		var p := jet_pos(k)
		var ahead := jet_pos(k) + dir * 10.0
		ahead.y += 10.0 * 0.45 if _jet_along(k) > _along(mid0) + 250.0 else 0.0
		j.global_position = p
		j.look_at(ahead, Vector3.UP)
		M.animate_vehicle(j, {"throttle": 1.0, "afterburner": 1.0, "gear": false}, dt)
		if _jet_along(k) > 1500.0:
			j.queue_free()
	for k in _helis.size():
		var h: Node3D = _helis[k]
		h.visible = air_t > 2.5
		var p := heli_pos(k)
		var look := horde_mid()
		look.y = p.y - 8.0
		h.global_position = p
		if look.distance_to(p) > 2.0:
			h.look_at(look, Vector3.UP)
		h.rotate_object_local(Vector3.RIGHT, -0.18 * (1.0 - smoothstep(6.5, 7.5, air_t)))     # nose down while it flies in
		M.animate_vehicle(h, {"rotor": 1.0, "throttle": 0.8}, dt)
	if _gunship and is_instance_valid(_gunship):
		_gunship.visible = air_t > 1.0
		var a := _gs_angle()
		var t := Vector3(sin(a), 0, -cos(a))           # turning left round the Horde, the left wing in
		var p := gunship_pos()
		_gunship.global_basis = Basis(t, deg_to_rad(-22.0)) * Basis.looking_at(t, Vector3.UP)
		_gunship.global_position = p
		for i in 4:
			var pr: Node3D = _gunship.get_node_or_null("Prop%d" % i)
			if pr:
				pr.rotate_object_local(Vector3.FORWARD, dt * 38.0)
		var tur: Node3D = _gunship.get_node_or_null("Turret")
		if tur:
			var gun: Node3D = tur.get_node_or_null("Gun")
			var to_mid := _gunship.global_transform.affine_inverse() * mid0
			tur.rotation.y = atan2(-to_mid.x, -to_mid.z)
			if gun:
				gun.rotation.x = atan2(to_mid.y, Vector2(to_mid.x, to_mid.z).length())


# ---------------------------------------------------------------- rounds in flight
## A bomb, missile, shell or rocket from `from` to `to` (or chasing unit `uid`). Every computer draws it; on the host it
## also hits when it gets there.
func launch(kind: int, from: Vector3, to: Vector3, uid: int) -> void:
	if kind < 0 or kind > ORD_ROCKET or not from.is_finite() or not to.is_finite():
		return
	var n := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	match kind:
		ORD_BOMB:
			var cm := CapsuleMesh.new()
			cm.radius = 0.28
			cm.height = 2.0
			n.mesh = cm
			mat.albedo_color = Color(0.26, 0.29, 0.22)
			Sfx.play3d("bomb_drop", from, -2.0)
		ORD_MISSILE, ORD_ROCKET:
			var cm := CapsuleMesh.new()
			cm.radius = 0.12 if kind == ORD_MISSILE else 0.08
			cm.height = 1.6 if kind == ORD_MISSILE else 1.1
			n.mesh = cm
			mat.albedo_color = Color(0.85, 0.85, 0.8)
			Sfx.play3d("missile" if kind == ORD_MISSILE else "rocket", from)
		ORD_SHELL:
			var sm := SphereMesh.new()
			sm.radius = 0.45
			sm.height = 0.9
			n.mesh = sm
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = Color(1.0, 0.75, 0.35)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.6, 0.2)
			mat.emission_energy_multiplier = 8.0
			Sfx.play3d("cannon_big", from)
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(n)
	n.global_position = from
	var trail = null
	if battle.fx and battle.fx.has_method("attach_trail"):
		trail = battle.fx.attach_trail(n, ["bomb", "missile", "rocket", "rocket"][kind])
	_ords.append({"n": n, "from": from, "to": to, "t": 0.0, "dur": float(ORD_TIME[kind]), "kind": kind, "uid": uid, "trail": trail, "last": from})


func _move_ords(dt: float) -> void:
	for o: Dictionary in _ords.duplicate():
		o["t"] = float(o["t"]) + dt
		var u = battle.units.get(int(o["uid"])) if int(o["uid"]) >= 0 else null
		if u and is_instance_valid(u) and u.alive:
			o["to"] = u.global_position + Vector3(0, 1.2, 0)         # missiles and shells home in
		var f := clampf(float(o["t"]) / float(o["dur"]), 0.0, 1.0)
		var from: Vector3 = o["from"]
		var to: Vector3 = o["to"]
		var p := from.lerp(to, f)
		match int(o["kind"]):
			ORD_BOMB:
				p = Vector3(from.x, 0, from.z).lerp(Vector3(to.x, 0, to.z), f)
				p.y = lerpf(from.y, to.y, f * f)                      # it falls faster and faster
			ORD_MISSILE:
				p.y += sin(f * PI) * 6.0
		var n: Node3D = o["n"]
		var last: Vector3 = o["last"]
		if is_instance_valid(n):
			n.global_position = p
			if p.distance_to(last) > 0.05:
				n.look_at(p + (p - last), Vector3.UP if absf((p - last).normalized().y) < 0.98 else Vector3.FORWARD)
				n.rotate_object_local(Vector3.RIGHT, -PI * 0.5)       # capsules stand on Y: lay them along the flight
		o["last"] = p
		if f >= 1.0:
			_ords.erase(o)
			if o["trail"] and battle.fx:
				battle.fx.detach_trail(o["trail"])
			if is_instance_valid(n):
				n.queue_free()
			if battle.host:
				_impact(int(o["kind"]), p, int(o["uid"]))


# ---------------------------------------------------------------- the host: what each round hits
func _fire(kind: int, from: Vector3, to: Vector3, uid: int) -> void:
	launch(kind, from, to, uid)
	battle.net_event("ord", [kind, from, to, uid])
	if uid >= 0:
		_aimed[uid] = air_t


func _boom(p: Vector3, size: float, kind: int) -> void:
	battle.net_event("boom", [p, size, kind])
	battle._boom_fx(p, size, kind)


func _impact(kind: int, p: Vector3, uid: int) -> void:
	var ours := 1 - int(battle.goats_team)
	var t = battle.units.get(uid) if uid >= 0 else null
	if t != null and (not is_instance_valid(t) or not t.alive):
		t = null
	match kind:
		ORD_BOMB:
			battle.blast(p, 13.0, 900.0, 0, "bombs", ours, null, false, false)
			_boom(p, 9.0, battle.BOOM_LAST_STAND)
			Sfx.play3d("bomb", p)
		ORD_MISSILE:
			if t and t.is_vehicle and t.global_position.distance_to(p) < 10.0:
				t.take_damage(1.0e6, 0, "heli_atgm", "ammo")       # straight through: the turret goes up in the air
			battle.blast(p, 7.0, 400.0, 0, "heli_atgm", ours, null, false, false)
			_boom(p, 4.0, battle.BOOM_LAST_STAND)
		ORD_SHELL:
			if t and t.is_vehicle and t.global_position.distance_to(p) < 8.0:
				t.take_damage(1.0e6, 0, "gun105", "ammo")
			battle.blast(p, 12.0, 800.0, 0, "gun105", ours, null, true, false)
			_boom(p, 6.0, battle.BOOM_LAST_STAND)
		ORD_ROCKET:
			battle.blast(p, 7.0, 350.0, 0, "rocket", ours, null, false, false)
			_boom(p, 2.4, battle.BOOM_SATCHEL)


func _recent(uid: int, secs: float) -> bool:
	return _aimed.has(uid) and air_t - float(_aimed[uid]) < secs


## The charge is broken (host): only the goats that were spared are left, and they run for the hills.
func broken() -> bool:
	for u in horde():
		if not _spared.has(u.uid):
			return false
	return true


func _host_air(dt: float) -> void:
	var list := horde().filter(func(x) -> bool: return not _spared.has(x.uid))
	# the jets: a bomb for every goat at the front as its lane's jet comes over (they fall for a second)
	for u in list:
		if u.is_vehicle or int(_wave.get(u.uid, 0)) != 0 or _recent(u.uid, 2.5):
			continue
		var sd := _side_of(u.global_position)
		var k := 0
		for i in LANES.size():
			if absf(sd - float(LANES[i])) < absf(sd - float(LANES[k])):
				k = i
		var al := _along(u.global_position)
		var lead := JET_SPEED * float(ORD_TIME[ORD_BOMB])
		var ja := _jet_along(k)
		if ja >= al - lead - 25.0 and ja < al - lead + 40.0:
			var v: Vector3 = u.velocity if "velocity" in u else Vector3.ZERO
			_fire(ORD_BOMB, jet_pos(k) - Vector3(0, 2.0, 0), _ground(u.global_position + v, 0.0), -1)
			_aimed[u.uid] = air_t
			for o in list:         # the goats right next to it get this bomb too
				if o != u and o.global_position.distance_to(u.global_position) < 7.0:
					_aimed[o.uid] = air_t
	# the helicopters: a missile for each goat tank at the front, rockets for the goats round them
	_miss_t -= dt
	if air_t > 7.0 and _miss_t <= 0.0:
		var best = null
		for u in list:
			if u.is_vehicle and not _recent(u.uid, 4.0) and (int(_wave.get(u.uid, 0)) == 0 or air_t > 12.0):
				if best == null or _along(u.global_position) < _along(best.global_position):
					best = u
		if best:
			_miss_t = 0.6
			_heli_k = 1 - _heli_k
			_fire(ORD_MISSILE, heli_pos(_heli_k) + Vector3(0, -1.5, 0), best.global_position + Vector3(0, 1.2, 0), int(best.uid))
	_rock_t -= dt
	if air_t > 7.5 and air_t < 11.5 and _rock_t <= 0.0:
		var front := []
		for u in list:
			if not u.is_vehicle and int(_wave.get(u.uid, 0)) == 0:
				front.append(u)
		if not front.is_empty():
			_rock_t = 0.22
			var u = front[randi() % front.size()]
			var j := Vector3(randf_range(-5, 5), 0, randf_range(-5, 5))
			_fire(ORD_ROCKET, heli_pos(randi() % 2) + Vector3(0, -1.5, 0), _ground(u.global_position + j, 0.0), -1)
	# the gunship: 105 mm on the back of the Horde, then anything still standing
	_shell_t -= dt
	if air_t > 11.0 and _shell_t <= 0.0:
		var pick = null
		for u in list:
			if _recent(u.uid, 2.0):
				continue
			if pick == null or int(_wave.get(u.uid, 0)) > int(_wave.get(pick.uid, 0)) \
					or (u.is_vehicle and not pick.is_vehicle and int(_wave.get(u.uid, 0)) == int(_wave.get(pick.uid, 0))):
				pick = u
		if pick:
			_shell_t = 0.3
			_fire(ORD_SHELL, gunship_pos() + Vector3(0, -3.0, 0), pick.global_position + Vector3(0, 1.0, 0), int(pick.uid))


func _process(dt: float) -> void:
	if battle == null:
		return
	if air_t >= 0.0:
		air_t += dt
		_fly(dt)
		if battle.host and gw._phase == "strike":
			_host_air(dt)
	if not _ords.is_empty():
		_move_ords(dt)
	for p: Array in _pets:
		if is_instance_valid(p[0]):
			Animals.animate(p[0], p[1], dt)
	_direct(dt)


# ---------------------------------------------------------------- the camera
func begin_cut(kind: String) -> void:
	if battle.cam_rig == null or Settings.has_arg("no-cutscenes"):
		return
	if cut == "last":
		_settle()          # (an older host, 2.2.1, sends the Horde now: this one is over)
	cut = kind
	cut_t = 0.0
	_shot = -1
	_won_t = -1.0
	_flashed = false
	battle.cam_rig.cut_skip = false


func end_cut() -> void:
	var was := cut
	cut = ""
	if battle.cam_rig:
		battle.cam_rig.end_cut()
		var me = battle.my_unit()
		if was == "challenge" and me and is_instance_valid(me) and gw.king and is_instance_valid(gw.king):
			# into the duel facing him (every computer: your camera, and so your soldier, turn to him)
			var to: Vector3 = gw.king.global_position - me.global_position
			battle.cam_rig.yaw = atan2(-to.x, -to.z)
			battle.cam_rig.pitch = -0.08
			battle.cam_rig.aim = gw.king.global_position + Vector3(0, 1.2, 0)
	battle.hud.cut_caption = ""
	battle.hud.cut_sub = ""
	if was == "last":
		_settle()


func _caption(a: String, b: String) -> void:
	battle.hud.cut_caption = a
	battle.hud.cut_sub = b


func _direct(dt: float) -> void:
	if cut == "":
		return
	if battle.cam_rig.cut_skip or battle.state != "playing":
		end_cut()
		return
	cut_t += dt
	if cut == "challenge":
		_cut_challenge()
	elif cut == "last":
		_cut_last(dt)
	else:
		_cut_horde(dt)


## The Grand Billy throws down the challenge: close on him, the comet's white flash, then the ring.
func _cut_challenge() -> void:
	var k = gw.king
	if k == null or not is_instance_valid(k):
		end_cut()
		return
	var kp: Vector3 = k.global_position
	var fwd: Vector3 = -k.global_basis.z          # the way he faces (models face -Z): we see his face
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3(1, 0, 0)
	var sd := fwd.cross(Vector3.UP)
	var shot := 0 if cut_t < 2.2 else 1
	if cut_t > 1.6 and not _flashed:
		_flashed = true
		battle.hud.flash_t = 1.3                 # his crown flares: the comet's glow (every gun jams)
		Sfx.play3d("goat_horn", kp + Vector3(0, 2, 0), 4.0, 0.8)
	if shot == 0:
		battle.cam_rig.cut_to(kp + fwd * 5.0 + sd * 1.4 + Vector3(0, 0.9, 0), kp + Vector3(0, 2.3, 0), 48.0, _shot != 0)
		_caption("THE GRAND BILLY DEMANDS SINGLE COMBAT!", "\"MY WHOLE HORDE! NOW PUT DOWN YOUR GUNS AND FIGHT ME HORN TO HEAD!\"")
	else:
		battle.cam_rig.cut_to(kp + fwd * 9.0 + sd * 4.5 + Vector3(0, 2.6, 0), kp + Vector3(0, 1.5, 0), 55.0, _shot != 1)
		_caption("HIS CROWN BLAZES... AND EVERY GUN JAMS!", "Hand to hand: KNIFE (1) and HEADBUTT (2). Only a HEADBUTT can finish him!")
	_shot = shot
	if cut_t > 4.8:
		end_cut()


## The Horde's last counterattack and our air power, shot by shot (cut_t 0 = the counterattack; the strike at 9 s).
const HORDE_SHOTS := [0.0, 3.5, 6.5, 9.0, 12.2, 16.5, 20.0, 23.5]


func _cut_horde(_dt: float) -> void:
	var cr: Node = battle.cam_rig
	if _won_t < 0.0 and (gw.won or (air_t > 14.0 and (gw._routed or horde().is_empty()))):
		_won_t = cut_t
		cut_t = maxf(cut_t, HORDE_SHOTS[7])
	if (_won_t >= 0.0 and cut_t - maxf(_won_t, HORDE_SHOTS[7]) > 3.5) or cut_t > 40.0:
		end_cut()
		return
	var shot := 0
	for i in HORDE_SHOTS.size():
		if cut_t >= float(HORDE_SHOTS[i]):
			shot = i
	var hard := shot != _shot
	_shot = shot
	var a: Vector3 = arena if arena != Vector3.ZERO else gw._arena
	if a == Vector3.ZERO and battle.my_unit():
		a = battle.my_unit().global_position
	var list := horde()
	var mid := horde_mid(list)
	if mid == Vector3.ZERO:
		mid = a + Vector3(-250, 0, 0)
	var d: Vector3 = (mid0 if air_t >= 0.0 else mid) - a
	d.y = 0.0
	d = d.normalized() if d.length() > 1.0 else Vector3(-1, 0, 0)
	var sd := d.cross(Vector3.UP)
	var st := cut_t - float(HORDE_SHOTS[shot])
	var fm := _front_mid(list, a, d)
	match shot:
		0:
			# low, right in front of the charge, backing away as it comes
			cr.cut_to(_ground(fm - d * (26.0 + st * 3.0) + sd * 9.0, 1.8), fm + Vector3(0, 1.3, 0), 50.0, hard)
			_caption("THE WHOLE HORDE IS COMING!", "The Grand Billy has called every goat and goat tank he has left")
		1:
			var v = null
			for u in list:
				if u.is_vehicle and (v == null or _along2(u.global_position, a, d) < _along2(v.global_position, a, d)):
					v = u
			var vp: Vector3 = v.global_position if v else fm
			cr.cut_to(_ground(vp + sd * 14.0 - d * 9.0, 3.0), vp + Vector3(0, 1.6, 0), 50.0, hard)
			_caption("GOAT TANKS!", "Horns on the turrets and the goat flag flying")
		2:
			# from above and behind the charge, looking where it's going: at us
			var hm := horde_mid(list)
			cr.cut_to(_ground(hm + d * 70.0 + sd * 20.0, 32.0), hm - d * 80.0, 50.0, hard)
			_caption("THEY'RE HEADING STRAIGHT FOR US!", "There are far too many of them for us alone!")
		3:
			if air_t >= 0.0:
				# riding beside the lead jet as it comes in low over our heads
				var jp := jet_pos(1)
				cr.cut_to(jp - dir * 34.0 + side * 14.0 + Vector3(0, 6.0, 0), jp + dir * 90.0 + Vector3(0, -18.0, 0), 60.0, true)
			else:
				cr.cut_to(_ground(fm + d * 70.0 + sd * 20.0, 32.0), fm - d * 80.0, 50.0, hard)
			_caption("AIR SUPPORT: CLEARED HOT!", "Four attack jets, right over our heads")
		4:
			# from the side, as the bombs walk through the front of the Horde
			var p := fm + sd * 80.0 - d * 12.0
			p.y = maxf(battle.terrain.height_at(p.x, p.z), fm.y) + 12.0
			cr.cut_to(p, fm + Vector3(0, 2.0, 0), 52.0, hard)
			_caption("BOMBS AWAY!", "")
		5:
			var hp: Vector3 = heli_pos(0) if air_t >= 0.0 else a
			var look2 := fm
			var best := 1e9
			for u in list:
				if u.is_vehicle and u.global_position.distance_to(hp) < best:
					best = u.global_position.distance_to(hp)
					look2 = u.global_position
			cr.cut_to(hp - d * 13.0 - sd * 6.0 + Vector3(0, 3.0, 0), look2 + Vector3(0, 1.5, 0), 42.0, hard)
			_caption("ATTACK HELICOPTERS: TANK HUNTERS!", "One missile for every goat tank")
		6:
			# through the gunship's sight
			var gp: Vector3 = gunship_pos() if air_t >= 0.0 else a + Vector3(0, 300, 0)
			var bm := back_mid()
			cr.cut_to(gp + (bm - gp).normalized() * 14.0 + Vector3(0, -5.0, 0), bm, 13.0, hard)
			_caption("THE GUNSHIP", "105 mm from 330 m up")
		7:
			var m0: Vector3 = mid0 if air_t >= 0.0 else fm
			var p := _ground(m0 - d * 75.0 - sd * 35.0, 15.0)
			if list.is_empty():
				cr.cut_to(p, m0 + Vector3(0, 2.0, 0), 55.0, hard)
			else:
				# right behind the ones that turned round: there they go
				var fm2 := _front_mid(list, a, d)
				cr.cut_to(_ground(fm2 - d * (17.0 + st * 2.0) + sd * 5.0, 4.2), fm2 + d * 6.0 + Vector3(0, 1.0, 0), 50.0, hard)
			_caption("THE CHARGE IS BROKEN!", "The goats that are left turn round and run for the hills")


## The middle of the nearest dozen goats (the front of the charge).
func _front_mid(list: Array, a: Vector3, d: Vector3) -> Vector3:
	if list.is_empty():
		return _last_mid if _last_mid != Vector3.ZERO else a + d * 200.0
	var s := list.duplicate()
	s.sort_custom(func(x, y): return _along2(x.global_position, a, d) < _along2(y.global_position, a, d))
	var m := Vector3.ZERO
	var n := mini(12, s.size())
	for k in n:
		m += s[k].global_position
	return m / float(n)


func _along2(p: Vector3, a: Vector3, d: Vector3) -> float:
	var f := p - a
	f.y = 0.0
	return f.dot(d)


# ---------------------------------------------------------------- the last blow (2.3.0)
## The owner: "show like the knife stabbing and the soldier actually headbutting the final goat... you just play that flash
## of the goats headbutting the kids, and then you see the soldier headbutting the Grand Billy, and then it's over... not
## like goat genocide: the goats basically just go back to the petting zoo and domestication."
## Actors play it (the same models as the soldier who landed the blow and the Grand Billy): the real ones step out of the
## picture. At the end he's an ordinary goat with a crown that's too big for him, and so are all the others.
const LAST_SHOTS := [0.0, 2.7, 4.3, 7.2, 10.6, 14.8]      # knife, wind-up, the flash back, the headbutt, he shrinks, the others
const LAST_END := 18.8
const GREEN := Color(0.4, 1.0, 0.25)

var last_uid := 0                  # who landed it (host: unit_killed; friends: event "last")
var last_at := Vector3.ZERO        # where the Grand Billy stood
var last_dir := Vector3.ZERO       # from that soldier towards him
var _fb: Node = null               # the flash back (flashback.gd)
var _set: Node3D = null            # the actors
var _hero: Node3D
var _hero_st := {}
var _billy: Node3D
var _billy_st := {}
var _goat: Node3D                  # him, afterwards
var _others: Array = []            # {two, quad, st, qst, at, done}
var _pets: Array = []              # [ordinary goat, its state]: they graze here from now on
var _halo: Node3D                  # dizzy stars
var _ball: MeshInstance3D          # the green flash when one turns back
var _glow: OmniLight3D
var _motes: Array = []             # the comet's light leaving him
var _hid: Array = []               # real units out of the picture
var _did := {}
var _act := 0.0                    # seconds into the shot as the actors live it (slow motion)
var _side := 1.0                   # which side of the fight the camera is on: the sunny one
var _fill: OmniLight3D             # a soft light by the camera, so we see faces even in a shadow
var _low := false                  # the main picture is switched off (only the flash back is seen)


## In the challenge's cutscene (every computer): build what the last blow needs, so it starts without a hitch.
func prepare_last() -> void:
	if _set or quick():
		return
	var t0 := Time.get_ticks_msec()
	_fb = Flashback.make(self)
	var t1 := Time.get_ticks_msec()
	_build_last("assault")
	if Settings.has_arg("probe"):
		print("FINALE prepared the last blow: the farm %d ms, the actors %d ms" % [t1 - t0, Time.get_ticks_msec() - t1])


## What the host tells everybody about the last blow: [who, where the Grand Billy stood, from them towards him].
func last_blow() -> Array:
	var k = gw.king
	var at: Vector3 = k.global_position if k and is_instance_valid(k) else gw._arena
	var who = null
	if k and is_instance_valid(k):
		who = battle.units.get(int(k.last_attacker))
	if who == null or not is_instance_valid(who) or who.is_vehicle or who.global_position.distance_to(at) > 12.0:
		who = _nearest_of_ours(at)
	var d: Vector3 = at - who.global_position if who else -gw._face
	d.y = 0.0
	return [int(who.uid) if who else 0, at, d.normalized() if d.length() > 0.2 else -gw._face]


func set_last(a: Array) -> void:
	last_uid = int(a[0])
	last_at = a[1]
	last_dir = (a[2] as Vector3)
	last_dir.y = 0.0
	last_dir = last_dir.normalized() if last_dir.length() > 0.1 else Vector3(1, 0, 0)


## No cutscenes on this computer (tests, or no window).
func quick() -> bool:
	return Settings.has_arg("no-cutscenes") or battle.cam_rig == null \
			or (DisplayServer.get_name() == "headless" and not Settings.has_arg("list-graphics"))


func _nearest_of_ours(at: Vector3) -> Node:
	var best: Node = null
	for uid in battle.units:
		var u = battle.units[uid]
		if is_instance_valid(u) and u.alive and not u.is_vehicle and int(u.team) != int(battle.goats_team):
			if best == null or u.global_position.distance_to(at) < best.global_position.distance_to(at):
				best = u
	return best


func _actor(m: Node3D) -> Node3D:
	_set.add_child(m)
	Vehicle.set_render_layer(m, 3)
	return m


func _build_last(cls: String) -> void:
	if _set:
		_set.queue_free()
	_set = Node3D.new()
	_set.visible = false
	add_child(_set)
	_others.clear()
	_motes.clear()
	_hero = _actor(M.build_soldier(cls, 1 - int(battle.goats_team), str(battle.camo_by_team[1 - int(battle.goats_team)])))
	_hero.set_meta("cls", cls)
	_billy = _actor(M.build_soldier("goat_king", int(battle.goats_team), "woodland"))
	_billy.scale = Vector3.ONE * 1.25
	(_billy.get_meta("anim") as Dictionary)["dead_dir"] = 1.0          # he goes down on his back
	_goat = _actor(Animals.build("goat", 2))
	_goat.scale = Vector3.ONE * 1.1
	_goat.visible = false
	crown_on(_goat)
	for i in 9:
		var c: String = ["goat_grunt", "goat_gunner", "goat_bazooka", "goat_grunt", "goat_bleater", "goat_grunt", "goat_gunner", "goat_grunt", "goat_bazooka"][i]
		var two := _actor(M.build_soldier(c, int(battle.goats_team), "woodland"))
		var q := _actor(Animals.build("goat", [0, 1, 2, 3][i % 4]))
		q.visible = false
		_others.append({"two": two, "quad": q, "done": -1.0, "st": {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": -0.1, "weapon": GD.CLASSES[c]["weapons"][0]},
			"qst": {"speed": 0.0, "graze": false, "alarm": 0.6}})
	_halo = Node3D.new()
	_set.add_child(_halo)
	for i in 5:
		var s := Kit.star()
		s.scale = Vector3.ONE * 2.2
		_halo.add_child(s)
	_halo.visible = false
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 24
	sm.rings = 12
	_ball = MeshInstance3D.new()
	_ball.mesh = sm
	_ball.material_override = _shine(Color(0.6, 1.0, 0.5), 1.4, 0.3)
	_ball.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ball.visible = false
	_set.add_child(_ball)
	var mm := _shine(GREEN, 2.2, 1.0)
	for i in 26:
		var mt := MeshInstance3D.new()
		mt.mesh = sm
		mt.material_override = mm
		mt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mt.visible = false
		_set.add_child(mt)
		_motes.append(mt)
	_fill = OmniLight3D.new()
	_fill.light_color = Color(1.0, 0.95, 0.86)
	_fill.omni_range = 13.0
	_fill.omni_attenuation = 0.7
	_fill.light_energy = 1.5
	_fill.light_specular = 0.2
	_set.add_child(_fill)
	_glow = OmniLight3D.new()
	_glow.light_color = GREEN
	_glow.omni_range = 7.0
	_glow.light_energy = 0.0
	_set.add_child(_glow)


static func _shine(col: Color, energy: float, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, alpha)
	if alpha < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


## The Grand Billy's crown on an ordinary goat: too big, and crooked.
static func crown_on(goat: Node3D) -> void:
	var head: Node3D = goat.get_node("Body/Neck/Head")
	var c := Kit.crown()
	c.position = Vector3(0.015, 0.1, 0.0)
	c.rotation = Vector3(0.12, 0.2, -0.26)
	head.add_child(c)


## The last blow begins (every computer, phase "down").
func begin_last() -> void:
	if quick():
		return
	if last_at == Vector3.ZERO:
		set_last(last_blow())          # (a friend of an older host: nobody told us, so work it out)
	var who = battle.units.get(last_uid)
	var cls: String = str(who.cls) if who and is_instance_valid(who) and not who.is_vehicle else "assault"
	if _fb == null:
		_fb = Flashback.make(self)          # (a friend who joined after the challenge)
	if _set == null or str(_hero.get_meta("cls", "")) != cls:
		_build_last(cls)
	_did.clear()
	_set.visible = true
	_pick_stage()
	_hero_st = {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.0, "weapon": "knife", "wind": 0.0, "hit": 0.0}
	_billy_st = {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.0, "weapon": "slingshot", "dizzy": 0.6, "butt": 0.0, "dead": false}
	_billy.global_position = _ground(last_at, 0.0)
	_billy.rotation.y = atan2(last_dir.x, last_dir.z)          # facing the soldier (models face -Z)
	_hero.global_position = _ground(last_at - last_dir * 1.5, 0.0)
	_hero.rotation.y = atan2(-last_dir.x, -last_dir.z)
	for i in _others.size():
		var o: Dictionary = _others[i]
		var a := lerpf(-1.05, 1.05, float(i) / float(_others.size() - 1))
		var r := 4.6 + 2.3 * float(i % 3)
		var p := _ground(last_at + last_dir * 3.4 + last_dir.rotated(Vector3.UP, a) * r, 0.0)
		for n: String in ["two", "quad"]:
			(o[n] as Node3D).global_position = p
			(o[n] as Node3D).rotation.y = atan2(last_dir.x, last_dir.z) + a + 0.3 * sin(float(i) * 2.1)
		(o["two"] as Node3D).visible = false          # (they come out of the hills in the last shot)
	# the real ones step out of the picture
	for uid in battle.units:
		var u = battle.units[uid]
		if is_instance_valid(u) and not u.is_vehicle and u.visible and (str(u.cls) == "goat_king" or u.global_position.distance_to(last_at) < 9.0):
			u.visible = false
			_hid.append(u)
	begin_cut("last")


## The best way to play it from where he stands: nothing solid in the picture, in the sun, and the camera on the sunny side.
func _pick_stage() -> void:
	var sun: Vector3 = battle._sun.global_basis.z if battle.get("_sun") else Vector3(0.3, 0.8, 0.3)       # towards the sun
	var space := battle.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
	var best := -1e9
	var pick := last_dir
	var clear := func(a: Vector3, b: Vector3) -> bool:
		return space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1)).is_empty()
	for i in 12:
		var d := last_dir.rotated(Vector3.UP, TAU * i / 12.0)
		for s: float in [1.0, -1.0]:
			var sd := d.cross(Vector3.UP) * s
			var score := -0.15 * float(mini(i, 12 - i))          # near the way it really was
			for k: float in [-1.5, 0.0, 3.0, 7.0, 11.0]:
				var p := _ground(last_at + d * k, 1.2)
				score += 1.0 if clear.call(p, p + sun * 60.0) else 0.0
				score -= 0.25 * absf(p.y - 1.2 - last_at.y)
			for q: Array in [[0.0, 5.6, 0.0, 0.0], [-3.5, 3.0, 0.0, 0.0], [-7.0, 3.4, 3.0, 0.0], [0.0, 0.0, 14.0, 0.0], [3.0, 3.0, 3.0, 0.0]]:
				# from each camera to what it looks at
				if clear.call(_ground(last_at + d * float(q[0]) + sd * float(q[1]), 1.5), _ground(last_at + d * float(q[2]) + sd * float(q[3]), 1.5)):
					score += 1.6
			score += 1.5 * sd.dot(Vector3(sun.x, 0, sun.z).normalized())
			if score > best:
				best = score
				pick = d
				_side = s
	last_dir = pick


func _once(key: String, at: float) -> bool:
	if _act < at or _did.has(key):
		return false
	_did[key] = true
	return true


## 0..1 between a and b seconds.
static func _ramp(t: float, a: float, b: float) -> float:
	return smoothstep(a, b, t)


## A blow at `at`: up in 0.08 s, held a moment, and back.
static func _strike(t: float, at: float, stay := 0.1, back := 0.35) -> float:
	return smoothstep(at - 0.08, at, t) * (1.0 - smoothstep(at + stay, at + stay + back, t))


func _cut_last(dt: float) -> void:
	var shot := 0
	for i in LAST_SHOTS.size():
		if cut_t >= float(LAST_SHOTS[i]):
			shot = i
	var hard := shot != _shot
	if hard:
		_act = 0.0
		_did.clear()
	_shot = shot
	var t := cut_t - float(LAST_SHOTS[shot])
	var cr: Node = battle.cam_rig
	var d := last_dir
	var sd := d.cross(Vector3.UP) * _side
	var bp := _ground(last_at, 0.0)                    # his hooves
	var hp := _ground(last_at - d * 1.5, 0.0)          # the soldier's boots
	var rate := 1.0
	match shot:
		0:
			# two stabs with the knife; he's out on his feet
			_act += dt
			var w := maxf(_ramp(_act, 0.25, 0.6) * (1.0 - _ramp(_act, 0.62, 0.72)), _ramp(_act, 1.3, 1.65) * (1.0 - _ramp(_act, 1.67, 1.77)))
			var h := maxf(_strike(_act, 0.72), _strike(_act, 1.77, 0.3, 0.5))
			_hero_st["wind"] = w
			_hero_st["hit"] = h
			_hero.global_position = _ground(hp + d * 0.36 * h, 0.0)
			_billy_st["butt"] = -0.9 * maxf(_strike(_act, 0.76, 0.05, 0.5), _strike(_act, 1.81, 0.1, 0.6))
			_billy.global_position = _ground(bp + d * (0.12 * _ramp(_act, 0.7, 0.85) + 0.12 * _ramp(_act, 1.75, 1.9)), 0.0)
			for k in 2:
				if _once("stab%d" % k, 0.72 + 1.05 * k):
					var at := bp + Vector3(0, 1.4, 0) - d * 0.12
					Sfx.play3d("impact_metal", at, -2.0, 0.8)
					Sfx.play3d("goat_hurt", at, 3.0, 0.75)
					if battle.fx:
						battle.fx.impact(at, -d, "soldier", 0.7)
			cr.cut_to(hp + sd * (3.1 - 0.12 * t) + d * 0.3 + Vector3(0, 1.45, 0), bp - d * 0.75 + Vector3(0, 1.42, 0), 44.0, hard)
			_caption("HE'S WOBBLING...", "")
		1:
			# over his shoulder: our soldier grabs him by the horns and leans right back
			rate = 0.6
			_act += dt * rate
			_hero_st["weapon"] = "headbutt_h"
			_hero_st["hit"] = 0.0
			_hero_st["wind"] = _ramp(_act, 0.05, 0.75)
			_billy_st["butt"] = 0.18
			_billy_st["dizzy"] = 0.35
			cr.cut_to(bp + d * 0.35 + sd * 1.05 + Vector3(0, 2.02, 0), hp + Vector3(0, 1.62, 0), lerpf(46.0, 30.0, _ramp(t, 0.0, 1.5)), hard)
			_caption("REMEMBER THE FARM?", "")
			if t > 1.35 and not _did.has("flash"):
				_did["flash"] = true
				battle.hud.flash_t = 1.0
				Sfx.play3d("monster_whoosh", hp, 2.0, 0.6)
		2:
			# the farm, the day it started
			if _fb and not _did.has("fb"):
				_did["fb"] = true
				_fb.play()
				battle.hud.cut_picture = _fb.picture
				battle.get_viewport().disable_3d = true          # (nothing of the battle is seen now)
				_low = true
			_caption("THE DAY IT ALL STARTED", "")
			if t > 2.75 and not _did.has("flash"):
				_did["flash"] = true
				battle.hud.flash_t = 0.95
		3:
			# ... and this is for the kids
			_farm_over()
			var hit := 0.95
			rate = 0.24 if _act > hit - 0.14 and _act < hit + 0.16 else 1.0          # slow motion: his helmet comes down...
			_act += dt * rate
			_hero_st["wind"] = 1.0 - _ramp(_act, hit - 0.16, hit - 0.02)
			_hero_st["hit"] = _strike(_act, hit, 0.5, 0.9)
			_hero.global_position = _ground(hp - d * 0.06 * _ramp(_act, hit - 0.16, hit), 0.6 * sin(PI * clampf((_act - hit + 0.2) / 0.42, 0.0, 1.0)))
			var f := maxf(0.0, _act - hit)
			_billy_st["dizzy"] = 0.0
			_billy_st["butt"] = lerpf(0.2, 0.5, _ramp(_act, 0.3, hit)) if f <= 0.0 else -1.0 * (1.0 - _ramp(f, 0.0, 0.2))
			_billy_st["dead"] = f > 0.06
			var fly := clampf(f / 0.7, 0.0, 1.0)
			_billy.global_position = _ground(bp + d * 3.0 * (1.0 - pow(1.0 - fly, 2.0)), 0.75 * sin(PI * fly) * (1.0 - fly * 0.3) - 0.16 * fly)
			if _once("bonk", hit):
				var at := bp - d * 0.45 + Vector3(0, 1.95, 0)
				battle.hud.flash_t = 0.22
				battle.hud.cut_pops = [["BONK!", at + Vector3(0, 0.42, 0) + d * 0.1, 0.0]]
				cr.shake(1.2)
				Sfx.play3d("headbutt", at, 8.0, 0.8)
				Sfx.play3d("goat_death", at, 5.0, 0.8)
				_stars_fly(at, d)
			if _once("thud", hit + 0.68):
				Sfx.play3d("impact_dirt", _billy.global_position, 6.0, 0.6)
				if battle.fx:
					battle.fx.impact(_billy.global_position + d * 0.8, Vector3.UP, "dirt", 1.5)
				cr.shake(0.7)
			var go := _ramp(_act, hit + 0.02, hit + 0.75)
			cr.cut_to(bp - d * 0.7 + sd * lerpf(4.3, 7.0, go) + d * 2.0 * go + Vector3(0, lerpf(1.55, 1.9, go), 0), bp - d * 0.6 + d * 2.5 * go + Vector3(0, lerpf(1.62, 1.0, go), 0), 42.0, hard)
			_caption("THAT'S FOR THE KIDS!" if _act > hit else "", "")
		4:
			# the comet's light leaves him, and he's a goat again
			_farm_over()
			_act += dt
			var lie := _ground(bp + d * 3.0, 0.0)
			var gone := 2.1
			_hero_st["weapon"] = "hands"
			_hero.global_position = _ground(hp, 0.0)
			_billy.global_position = lie - Vector3(0, 0.16, 0)
			_halo.visible = _act < gone
			_halo.global_position = lie + d * 1.85 + Vector3(0, 0.95, 0)
			_glow.global_position = lie + d * 0.9 + Vector3(0, 0.9, 0)
			_glow.light_energy = 5.0 * _ramp(_act, 0.5, 1.2) * (1.0 - _ramp(_act, gone, gone + 0.5))
			for i in _motes.size():
				var a0 := 0.5 + 1.5 * float(i) / _motes.size()
				var u := clampf((_act - a0) / 1.5, 0.0, 1.0)
				var mt: MeshInstance3D = _motes[i]
				mt.visible = u > 0.0 and u < 1.0
				mt.global_position = lie + d * lerpf(0.2, 1.9, fmod(float(i) * 0.37, 1.0)) + sd * 0.35 * sin(float(i) * 2.4 + u * 5.0) * (0.4 + u) + Vector3(0, 0.3 + 3.6 * u * u, 0)
				mt.scale = Vector3.ONE * 0.055 * sin(PI * u)
			if _once("back", gone):
				_billy.visible = false
				_goat.visible = true
				_goat.global_position = lie + d * 0.8
				_goat.rotation.y = atan2(d.x, d.z) - 0.75          # looking back at us
				battle.hud.flash_t = 0.25
				Sfx.play3d("monster_whoosh", lie, 3.0, 1.4)
				_pets.append([_goat, {"speed": 0.0, "graze": false, "alarm": 0.5}])
			if _once("meh", gone + 0.8):
				Sfx.play3d("goat_bleat", _goat.global_position + Vector3(0, 0.7, 0), 6.0, 1.25)
				_pets[0][1]["alarm"] = 0.0
			if _once("eat", gone + 1.5):
				_pets[0][1]["graze"] = true
			_turn_back(_goat, _act - gone, 1.1, lie + d * 0.8)
			var close := _ramp(_act, gone - 0.6, gone + 0.9)
			cr.cut_to(lie - d * lerpf(1.7, 1.35, close) + sd * lerpf(3.0, 1.5, close) + Vector3(0, lerpf(1.35, 0.85, close), 0), lie + d * 0.9 + Vector3(0, lerpf(0.35, 0.62, close), 0), lerpf(46.0, 40.0, close), hard)
			if _act < gone:
				_caption("THE GRAND BILLY IS DOWN!", "And the comet's glow is leaving him...")
			else:
				_caption("HE'S JUST A GOAT AGAIN.", "")
		5:
			# and so are all the others, one after another
			_act += dt
			_halo.visible = false
			for i in _others.size():
				var o: Dictionary = _others[i]
				var at := 0.7 + 0.21 * float((i * 4) % _others.size())
				var since := _act - at
				if since < 0.0:
					(o["two"] as Node3D).visible = true
					continue
				if float(o["done"]) < 0.0:
					o["done"] = at
					(o["two"] as Node3D).visible = false
					(o["quad"] as Node3D).visible = true
					_pets.append([o["quad"], o["qst"]])
					Sfx.play3d("goat_bleat", (o["quad"] as Node3D).global_position + Vector3(0, 0.6, 0), 3.0, randf_range(0.95, 1.3))
				_turn_back(o["quad"], since, 1.0, (o["quad"] as Node3D).global_position)
				if since > 0.9:
					o["qst"]["alarm"] = 0.0
					o["qst"]["graze"] = i % 4 != 1
			var u := _ramp(t, 0.0, 3.6)
			cr.cut_to(hp - d * lerpf(1.6, 3.6, u) + sd * lerpf(2.6, 3.4, u) + Vector3(0, lerpf(2.1, 3.7, u), 0), bp + d * 5.6 + Vector3(0, 0.6, 0), 50.0, hard)
			_caption("AND SO ARE ALL THE OTHERS.", "No more Horde. Just goats.")
	for p: Array in battle.hud.cut_pops:
		p[2] = float(p[2]) + dt * lerpf(1.0, rate, 0.6)
	_fill.global_position = bp + d * (0.0 if shot < 4 else 2.6) + sd * 3.6 + Vector3(0, 3.2, 0)
	var sdt := dt * rate
	if _halo.visible:
		for j in _halo.get_child_count():
			var a := cut_t * 3.4 + TAU * j / 5.0
			(_halo.get_child(j) as Node3D).position = Vector3(cos(a) * 0.55, 0.06 * sin(cut_t * 7.0 + j), sin(a) * 0.55)
	M.animate_soldier(_hero, _hero_st, sdt)
	if _billy.visible:
		M.animate_soldier(_billy, _billy_st, sdt)
	for o: Dictionary in _others:
		if (o["two"] as Node3D).visible:
			M.animate_soldier(o["two"], o["st"], sdt)
	if cut_t > LAST_END:
		end_cut()


## An ordinary goat pops out of the green flash: squashed at first, then a bounce.
func _turn_back(g: Node3D, since: float, size: float, at: Vector3) -> void:
	if since < 0.0:
		return
	var k := 1.0 - exp(-since * 9.0) * cos(since * 15.0)
	g.scale = Vector3(lerpf(1.5, 1.0, clampf(k, 0.0, 1.2)), lerpf(0.4, 1.0, k), lerpf(1.5, 1.0, clampf(k, 0.0, 1.2))) * size
	if since < 0.35:
		_ball.visible = true
		_ball.global_position = at + Vector3(0, 0.6, 0)
		_ball.scale = Vector3.ONE * (0.4 + since * 3.2)
		(_ball.material_override as StandardMaterial3D).albedo_color.a = 0.3 * (1.0 - since / 0.35)
	elif _ball.visible and _ball.global_position.distance_to(at + Vector3(0, 0.6, 0)) < 0.1:
		_ball.visible = false


## Little yellow stars fly out of the blow.
func _stars_fly(at: Vector3, d: Vector3) -> void:
	for i in 14:
		var s := Kit.star()
		s.scale = Vector3.ONE * randf_range(1.6, 3.0)
		_set.add_child(s)
		s.global_position = at
		var to := at + (Vector3(randf_range(-1, 1), randf_range(-0.2, 1.2), randf_range(-1, 1)) + d * 0.5).normalized() * randf_range(1.2, 2.6)
		var tw := create_tween()
		tw.tween_property(s, "global_position", to, 1.2).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUINT)
		tw.parallel().tween_property(s, "rotation", Vector3(randf() * 9.0, randf() * 9.0, randf() * 9.0), 1.2)
		tw.tween_property(s, "scale", Vector3.ONE * 0.01, 0.3)
		tw.tween_callback(s.queue_free)


func _farm_over() -> void:
	battle.hud.cut_picture = null
	if _low:
		_low = false
		battle.get_viewport().disable_3d = false
	if _fb:
		_fb.stop()


## The end of it (also when it was skipped): the goats stay, grazing where they stood; our soldiers are back.
func _settle() -> void:
	_farm_over()
	battle.hud.cut_pops = []
	if _set == null:
		return
	_hero.visible = false
	_billy.visible = false
	_halo.visible = false
	_ball.visible = false
	_glow.light_energy = 0.0
	_fill.light_energy = 0.0
	for mt: Node3D in _motes:
		mt.visible = false
	if not _goat.visible:
		_goat.visible = true
		_goat.global_position = _ground(last_at + last_dir * 3.8, 0.0)
		_goat.rotation.y = atan2(last_dir.x, last_dir.z) - 0.75
		_pets.append([_goat, {"speed": 0.0, "graze": true, "alarm": 0.0}])
	_goat.scale = Vector3.ONE * 1.1
	for o: Dictionary in _others:
		(o["two"] as Node3D).visible = false
		if float(o["done"]) < 0.0:
			o["done"] = 0.0
			(o["quad"] as Node3D).visible = true
			_pets.append([o["quad"], o["qst"]])
		(o["quad"] as Node3D).scale = Vector3.ONE
		o["qst"]["alarm"] = 0.0
		o["qst"]["graze"] = true
	for u in _hid:
		if is_instance_valid(u) and str(u.cls) != "goat_king":          # (he's a goat now: the big one doesn't come back)
			u.visible = true
	_hid.clear()
	if _fb and is_instance_valid(_fb):
		_fb.view.queue_free()
		_fb = null


## The show is over (leaving the battle): take everything down.
func clear() -> void:
	end_cut()
	for o: Dictionary in _ords:
		if is_instance_valid(o["n"]):
			(o["n"] as Node).queue_free()
	_ords.clear()
