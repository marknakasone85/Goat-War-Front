extends Node3D
## The Goat War finale's show (2.0.9, the owner: "the camera needs to cut to the goat horde coming and show our air
## power bombing them... the goats and goat tanks need to be shown blowing up"). Every computer runs it:
## - cutscenes (cam.gd cut_to, hud._draw_cut): the Grand Billy demanding single combat; then the Horde's last
##   counterattack and our air power, shot by shot, with captions. SPACE skips.
## - the aircraft: four attack jets on a bombing run, two attack helicopters hunting the goat tanks with missiles and
##   rockets, the gunship circling high with its 105 mm; the bombs, missiles and shells in flight.
## The host decides what each round hits (`_host_air`) and sends "ord" events so friends draw the same rounds; the
## explosions travel as the usual "boom" events and the kills as kills.

const M := preload("res://scripts/battle/models.gd")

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
var _miss_t := 0.0
var _rock_t := 0.0
var _shell_t := 0.0
var _heli_k := 0

var cut := ""                      # the cutscene playing: "challenge", "horde" or ""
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


func _host_air(dt: float) -> void:
	var list := horde()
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
	_direct(dt)


# ---------------------------------------------------------------- the camera
func begin_cut(kind: String) -> void:
	if battle.cam_rig == null or Settings.has_arg("no-cutscenes"):
		return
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
		_caption("THE GRAND BILLY DEMANDS SINGLE COMBAT!", "\"PUT DOWN YOUR GUNS, HUMANS! FIGHT ME HORN TO HEAD!\"")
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
	if gw.won and _won_t < 0.0:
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
			_caption("THE WHOLE HORDE IS COMING!", "Their last charge: every goat and goat tank they have left")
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
			_caption("THEY'RE HEADING STRAIGHT FOR US!", "Our guns work again... but there are far too many of them!")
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
			cr.cut_to(p, m0 + Vector3(0, 2.0, 0), 55.0, hard)
			_caption("THE HORDE IS FINISHED!", "Not one goat is left standing")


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


## The show is over (leaving the battle): take everything down.
func clear() -> void:
	end_cut()
	for o: Dictionary in _ords:
		if is_instance_valid(o["n"]):
			(o["n"] as Node).queue_free()
	_ords.clear()
