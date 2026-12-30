extends CharacterBody3D
## A soldier on foot. The class sets the trade between armour and speed: the Heavy Trooper's full body
## armour soaks bullets but he plods; the Scout is fast and fragile. Soldiers capture flags, climb into
## empty friendly vehicles (E) and fire rockets and guided missiles at tanks.

const GD := preload("res://scripts/data/game_data.gd")
const Arms := preload("res://scripts/battle/arms.gd")
const VehicleScript := preload("res://scripts/battle/vehicle.gd")
const MODELS_PATH := "res://scripts/battle/models.gd"
const G := 9.8

var battle: Node
var uid := 0
var team := 0
var kind := "soldier"
var cls := "assault"
var data: Dictionary = {}
var air := false
var is_vehicle := false
var hp := 100.0
var max_hp := 100.0
var alive := true
var remote := false
var owner_peer := 0
var pname := ""
var bot = null
var ctl := {"move": Vector2.ZERO, "up": 0.0, "aim": Vector3.ZERO, "fire": false, "slot": 0, "sprint": false, "jump": false, "boom": false}
var weapons: Array = []
var slot := 0
var upg := {"armor": 0, "engine": 0, "guns": 0}
var model: Node3D
var last_attacker := 0
var spawn_safe := 10.0          # protected after spawning until leaving the base or flag area, firing, or 10 s
var aim_pitch := 0.0
var linear_velocity := Vector3.ZERO      # same name as vehicles, for leading targets
var speed := 0.0
var dead_t := 0.0
var missile_warn := 0.0
var _snaps: Array = []
var _anim := {}
var _push := Vector3.ZERO
var _kt := 0.0
var _kt_from := Vector3.ZERO
const PUSH_FADE := 14.0          # m/s a shove loses every second: 11 m/s (the Grand Billy) carries you about 4 m
var _step_t := 0.0
var _firing_t := 0.0
var _swing_t := 9.0               # seconds since the last stab or headbutt (yours or a goat's): drives the animation
var _fire_seen := false           # a friend's copy: it was firing in the last snapshot
var _fire_was := false          # the fire button last frame (a satchel charge is thrown, then set off, on a press)
var _boom_was := false
var goat := false                # one of the Horned Horde's goats (Goat War Front): bleats, headbutts
var _bleat_t := 0.0
var _hurt_snd_t := 0.0
var _butt_t := 0.0
const BUTT_DMG := 55.0           # a Billy Grunt's headbutt (and it knocks you back)
const BUTT_R := 2.6


func setup(b: Node, id: int, tm: int, class_id: String, upgrades: Dictionary, is_remote: bool, camo: String) -> void:
	battle = b
	uid = id
	team = tm
	cls = class_id if GD.CLASSES.has(class_id) else "assault"
	data = GD.CLASSES[cls]
	goat = cls.begins_with("goat")
	_bleat_t = randf_range(1.0, 8.0)
	upg = upgrades
	remote = is_remote
	max_hp = float(data["hp"])
	hp = max_hp
	collision_layer = 4
	collision_mask = 1 | 2 | 8 | 16     # + sandbags and tank traps (cover)
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	model = _build_model(camo)
	add_child(model)
	if cls == "goat_king":
		model.scale = Vector3.ONE * 1.25        # the Grand Billy: a goat as big as a man, and then some
	VehicleScript.set_render_layer(model, 3)
	weapons = Arms.make_states(data["weapons"], model, upg)
	# an engineer carries a guided missile and a satchel charge too (two slots are enough for the others)
	if cls == "engineer":
		weapons.append_array(Arms.make_states(["atgm_man", "satchel"], model, upg))
		weapons[2]["muzzles"] = weapons[0]["muzzles"]
		weapons[3]["muzzles"] = weapons[0]["muzzles"]


func _build_model(camo: String) -> Node3D:
	var M = _models_script()
	if M:
		if M.has_method("build_soldier"):
			var m: Node3D = M.build_soldier(cls, team, camo)
			if m:
				m.name = "Model"
				return m
	var root := Node3D.new()
	root.name = "Model"
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.32
	cm.height = 1.8
	mi.mesh = cm
	mi.position.y = 0.9
	var mat := StandardMaterial3D.new()
	mat.albedo_color = GD.TEAM_COLORS[team]
	mi.material_override = mat
	root.add_child(mi)
	for i in range(2):
		var mz := Marker3D.new()
		mz.name = "Muzzle%d" % (i + 1)
		mz.position = Vector3(0.25, 1.4, -0.7)
		root.add_child(mz)
	var ct := Marker3D.new()
	ct.name = "CamTarget"
	ct.position = Vector3(0.35, 1.6, 0)
	root.add_child(ct)
	return root


func _physics_process(dt: float) -> void:
	if remote:
		_remote_step(dt)
		_animate(dt)
		return
	if not alive:
		dead_t += dt
		velocity.y -= G * dt
		velocity.x *= 0.9
		velocity.z *= 0.9
		move_and_slide()
		_animate(dt)
		if dead_t > 12.0 and cls != "goat_king":      # the Grand Billy stays where he fell (the finale)
			queue_free()
		return
	spawn_safe = maxf(0.0, spawn_safe - dt)
	if spawn_safe > 0.0 and (ctl.get("fire", false) or get_meta("left_spawn", false)):
		spawn_safe = 0.0
	if spawn_safe > 0.0 and global_position.distance_to(get_meta("spawn_at", global_position)) > 45.0:
		set_meta("left_spawn", true)
	var aim: Vector3 = ctl.get("aim", global_position - global_basis.z * 50.0)
	var eye := global_position + Vector3(0, 1.55, 0)
	var to := aim - eye
	var flat := Vector2(to.x, to.z)
	var yaw := atan2(-to.x, -to.z) if flat.length() > 0.3 else rotation.y
	aim_pitch = atan2(to.y, maxf(0.1, flat.length()))
	rotation.y = lerp_angle(rotation.y, yaw, minf(1.0, dt * 14.0))
	var mv: Vector2 = ctl.get("move", Vector2.ZERO)
	if mv.length() > 1.0:
		mv = mv.normalized()
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var sprinting: bool = ctl.get("sprint", false) and mv.y > 0.3 and not ctl.get("fire", false)
	var spd := float(data["sprint"] if sprinting else data["speed"])
	var depth: float = battle.terrain.water_level - global_position.y
	var swimming: bool = depth > 1.2 and battle.terrain.water_depth(global_position.x, global_position.z) > 1.2
	if swimming:
		spd *= 0.35
	elif depth > 0.3:
		spd *= 0.65
	var mud: float = battle.terrain.mud_at(global_position.x, global_position.z)
	spd *= 1.0 - 0.25 * mud
	var want := (fwd * mv.y + right * mv.x) * spd
	var accel := 30.0 if is_on_floor() else 5.0
	velocity.x = move_toward(velocity.x, want.x, accel * dt)
	velocity.z = move_toward(velocity.z, want.z, accel * dt)
	if swimming:
		velocity.y = move_toward(velocity.y, (depth - 1.35) * 2.0, 6.0 * dt)
	elif is_on_floor():
		if ctl.get("jump", false):
			velocity.y = float(data["jump"])
		else:
			velocity.y = -0.5
	else:
		velocity.y -= G * dt
	# a shove (headbutt, monster hit) rides on top of the walking speed while it fades, and is taken off again
	# after the move. (2.0.7: it used to be ADDED every frame until it faded, so the Grand Billy's headbutt
	# built up to over 100 m/s and threw people halfway across the map.)
	if Settings.has_arg("knock-test") and owner_peer == int(battle.me) and owner_peer != 0:
		_kt += dt
		if _kt > 3.0 and _kt - dt <= 3.0:
			_kt_from = global_position
			nudge(-global_basis.z * -11.0 + Vector3.UP * 3.0)      # the Grand Billy's headbutt, from the front
		if _kt > 3.0 and _kt < 6.0 and fmod(_kt, 0.5) < dt:
			print("KNOCK t=%.1f moved=%.1f m height=%.1f speed=%.1f" % [_kt - 3.0, Vector2(global_position.x - _kt_from.x, global_position.z - _kt_from.z).length(),
				global_position.y - battle.terrain.height_at(global_position.x, global_position.z), velocity.length()])
	var shove := _push
	velocity += shove
	_push = _push.move_toward(Vector3.ZERO, PUSH_FADE * dt)
	move_and_slide()
	velocity.x -= shove.x
	velocity.z -= shove.z
	velocity.y -= minf(shove.y, maxf(0.0, velocity.y))
	linear_velocity = velocity
	speed = Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and speed > 1.0:
		_step_t -= dt * speed
		if _step_t <= 0.0:
			_step_t = 1.6
			Sfx.play3d("footstep", global_position, -14.0 if cls != "heavy" else -9.0)
	# weapons
	Arms.tick(weapons, dt)
	slot = clampi(int(ctl.get("slot", 0)), 0, weapons.size() - 1)
	_firing_t = maxf(0.0, _firing_t - dt)
	var firing: bool = ctl.get("fire", false)
	if firing:
		_fire(dt, not _fire_was)
	_fire_was = firing
	# B: set off your satchel charge from wherever you are
	var boom: bool = ctl.get("boom", false)
	if boom and not _boom_was:
		battle.satchel_detonate(self)
	_boom_was = boom
	if cls == "goat_grunt" or cls == "goat_king":
		_headbutt(dt)
	if global_position.y < -150.0:
		if Settings.has_arg("probe"):
			print("FELL %s %s spawned at %s" % [pname, cls, str(get_meta("spawn_at", Vector3.ZERO))])
		take_damage(9999.0, 0, "fall", "fall")
	_animate(dt)


func _fire(dt: float, pressed: bool) -> void:
	var s: Dictionary = weapons[slot]
	var w: Dictionary = s["w"]
	if battle.goat_war and battle.goat_war.guns_jammed and str(w.get("kind", "")) != "melee":
		return          # the comet's glow jams every gun (the Goat War finale)
	if str(w.get("kind", "")) == "satchel":
		# one press throws it; with one already out, the next press sets it off
		if not pressed:
			return
		if battle.has_satchel(uid):
			battle.satchel_detonate(self)
			return
		if Arms.shots_now(s) > 0:
			var sm := Arms.next_muzzle(s)
			if sm:
				battle.ballistics.fire(self, s, sm, slot)
				_firing_t = 0.3
		return
	if str(w.get("kind", "")) == "melee":
		# Goat War's finale: the knife (quick) and your own headbutt (slow, knocks back)
		if s["cool"] <= 0.0:
			s["cool"] = 1.0 / float(w.get("rof", 2.0))
			_firing_t = 0.35
			_swing_t = 0.0
			_melee(w, str(s["id"]))
		return
	if str(w.get("kind", "")) == "laser":
		# the laser designator: hold fire to mark a spot for our jets' guided bombs (battle.lase)
		_firing_t = 0.1
		battle.lase(self, dt)
		return
	if str(w.get("kind", "")) == "repair":
		if s["cool"] <= 0.0:
			s["cool"] = 1.0 / float(w.get("rof", 10.0))
			_firing_t = 0.2
			battle.repair_from(self, float(w.get("heal", 6.0)))
			if s["snd_t"] <= 0.0:
				s["snd_t"] = 0.3
				Sfx.play3d("torch", global_position, -6.0)
		return
	var n := Arms.shots_now(s)
	for k in range(n):
		var m := Arms.next_muzzle(s)
		if m:
			battle.ballistics.fire(self, s, m, slot)
			_firing_t = 0.15
	var _u := dt


func spread_mul() -> float:
	var moving := clampf(speed / 4.0, 0.0, 1.0)
	var bot_mul: float = 1.0 + (1.0 - float(bot.skill)) * 0.9 if bot else 1.0
	return (1.0 + moving * 1.6 + (2.0 if not is_on_floor() else 0.0)) * bot_mul


func aim_point() -> Vector3:
	return ctl.get("aim", global_position - global_basis.z * 100.0)


func gun_point(dist: float) -> Vector3:
	return global_position + Vector3(0, 1.5, 0) + (aim_point() - global_position - Vector3(0, 1.5, 0)).normalized() * dist


func armor_mul() -> float:
	return 1.0


func nudge(v: Vector3) -> void:
	_push += v


func take_damage(amount: float, attacker: int, weapon_id: String, how: String = "") -> void:
	if not alive or remote or amount <= 0.0:
		return
	if spawn_safe > 0.0 and how != "fall":
		return
	if owner_peer != 0 and battle.goat_war and battle.goat_war.people_safe():
		return          # the finale's show: people are watching the cutscene, nothing can hurt them
	if owner_peer != 0 and how != "flood" and how != "fall" and how != "bounds":
		amount *= float(battle.people_damage)      # people take less than bots: kids get time to react
	if battle.goat_war:
		amount *= battle.goat_war.damage_mul(self, attacker)       # evolved goats are tougher and hit harder
		if cls == "goat_king":
			amount = battle.goat_war.king_hit(self, amount)       # half his strength by guns, then single combat
			if amount <= 0.0:
				return
	hp -= amount
	if attacker != 0:
		last_attacker = attacker
	if cls == "goat_king" and hp <= 0.0 and weapon_id != "headbutt_h":
		hp = 1.0             # the Grand Billy won't go down to anything but a headbutt (the finale)
		if battle.goat_war:
			battle.goat_war.king_last_hp()
	if goat and hp > 0.0 and Time.get_ticks_msec() / 1000.0 > _hurt_snd_t:
		_hurt_snd_t = Time.get_ticks_msec() / 1000.0 + 0.8
		Sfx.play3d("goat_hurt", global_position + Vector3(0, 1.5, 0))
	battle.on_damage(self, amount, attacker, weapon_id, how)
	if hp <= 0.0:
		hp = 0.0
		battle.unit_killed(self, attacker if attacker != 0 else last_attacker, weapon_id, how)


func wreck(_big: bool) -> void:
	if not alive:
		return
	if goat:
		Sfx.play3d("goat_death", global_position + Vector3(0, 1.4, 0))
	alive = false
	dead_t = 0.0
	collision_layer = 0
	if Settings.blood and is_inside_tree() and cls != "goat_king":      # (the Grand Billy has his own: goat_war._bloody)
		_blood_pool()


## A pool spreading under the fallen (Settings.blood); it goes when the body does.
static var _pool_mat: StandardMaterial3D = null

func _blood_pool() -> void:
	if _pool_mat == null:
		_pool_mat = StandardMaterial3D.new()
		_pool_mat.albedo_color = Color(0.36, 0.02, 0.02)
		_pool_mat.roughness = 0.2
		_pool_mat.metallic_specular = 0.8
	var pool := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = randf_range(0.55, 0.85)
	cm.bottom_radius = cm.top_radius
	cm.height = 0.015
	cm.radial_segments = 14
	pool.mesh = cm
	pool.material_override = _pool_mat
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pool.top_level = true          # flat on the ground, whatever way the body falls
	add_child(pool)
	var gp := global_position
	var ground: float = battle.terrain.height_at(gp.x, gp.z)
	gp.y = (ground if gp.y - ground < 1.5 else gp.y) + 0.03          # (upstairs in a building: on that floor)
	pool.global_transform = Transform3D(Basis.IDENTITY.scaled(Vector3(0.15, 1.0, 0.15)), gp)
	create_tween().tween_property(pool, "scale", Vector3(1, 1, 1), 2.5)


const SNAP_BYTES := 33


func pack(b: StreamPeerBuffer) -> void:
	var p := global_position
	b.put_float(p.x)
	b.put_float(p.y)
	b.put_float(p.z)
	b.put_half(wrapf(rotation.y, -PI, PI))
	b.put_half(aim_pitch)
	b.put_u8(int(clampf(hp / max_hp, 0.0, 1.0) * 255.0))
	b.put_half(clampf(speed, 0.0, 100.0))
	b.put_u8((0 if alive else 1) | (2 if _firing_t > 0.0 else 0) | (4 if not is_on_floor() else 0) | (8 if spawn_safe > 0.0 else 0))
	var a := aim_point()
	b.put_float(a.x)
	b.put_float(a.y)
	b.put_float(a.z)
	b.put_u8(slot)


func unpack(b: StreamPeerBuffer, t: float) -> bool:
	var p := Vector3(b.get_float(), b.get_float(), b.get_float())
	var yaw := b.get_half()
	var pitch := b.get_half()
	var h := b.get_u8()
	var sp := b.get_half()
	var f := b.get_u8()
	var a := Vector3(b.get_float(), b.get_float(), b.get_float())
	var sl := b.get_u8()
	if not p.is_finite() or not a.is_finite() or not is_finite(yaw) or not is_finite(pitch) or not is_finite(sp) or p.length() > 50000.0:
		return false
	_snaps.append([t, p, yaw, pitch])
	if _snaps.size() > 8:
		_snaps.pop_front()
	if goat and alive and float(h) / 255.0 * max_hp < hp - 1.0 and (f & 1) == 0 and _snaps.size() > 1 and Time.get_ticks_msec() / 1000.0 > _hurt_snd_t:
		_hurt_snd_t = Time.get_ticks_msec() / 1000.0 + 0.8
		Sfx.play3d("goat_hurt", global_position + Vector3(0, 1.5, 0))      # a friend's copy bleats when hit too
	hp = float(h) / 255.0 * max_hp
	speed = sp
	_firing_t = 0.15 if (f & 2) != 0 else 0.0
	var firing_now := (f & 2) != 0
	if firing_now and (not _fire_seen or _swing_t > 0.6) and _hand_to_hand():
		_swing_t = 0.0          # a stab or a headbutt began (the snapshot only says "firing")
	_fire_seen = firing_now
	_remote_air = (f & 4) != 0
	spawn_safe = 1.0 if (f & 8) != 0 else 0.0
	ctl["aim"] = a
	slot = clampi(sl, 0, maxi(0, weapons.size() - 1))
	if (f & 1) != 0 and alive:
		if _snaps.size() == 1:
			global_position = p          # fell before I joined: lies where it fell, silently
			alive = false
			collision_layer = 0
		wreck(false)
	return true


var _remote_air := false


var _dt_last := 0.0


func _remote_step(_dt: float) -> void:
	_dt_last = _dt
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
	var np: Vector3 = (a[1] as Vector3).lerp(b[1], t)
	if _dt_last > 0.0:
		linear_velocity = (np - global_position) / _dt_last
	global_position = np
	rotation.y = lerp_angle(float(a[2]), float(b[2]), minf(t, 1.0))
	aim_pitch = lerpf(float(a[3]), float(b[3]), minf(t, 1.0))


## A friend's copy: is what it does now a blow, not a shot? (One of ours in the finale; a goat butting somebody next to it.)
func _hand_to_hand() -> bool:
	if get_meta("melee", false):
		return true
	if cls != "goat_grunt" and cls != "goat_king":
		return false
	for u in battle.units_near(global_position, BUTT_R + 1.0):
		if u.alive and int(u.team) != team and not u.is_vehicle:
			return true
	return false


## How far a blow is at `t` seconds (0..1): out in a flash (the damage is done at once), a moment there, and back.
static func _blow(t: float, out: float, stay: float, back: float) -> float:
	if t < out:
		return smoothstep(0.0, out, t)
	return 1.0 - smoothstep(out + stay, out + stay + back, t)


func _animate(dt: float) -> void:
	var M = _models_script()
	if M == null or not M.has_method("animate_soldier"):
		return
	var local := global_basis.inverse() * linear_velocity
	_anim["speed"] = speed
	_anim["move"] = Vector2(local.x, -local.z) / maxf(1.0, speed) if speed > 0.2 else Vector2.ZERO
	_anim["aim_pitch"] = aim_pitch
	_anim["sprint"] = speed > float(data["speed"]) + 0.5
	_anim["air"] = _remote_air if remote else (not is_on_floor() and alive)
	_anim["firing"] = _firing_t > 0.0
	_anim["dead"] = not alive
	_anim["weapon"] = str(weapons[slot]["id"]) if slot < weapons.size() else ""
	if _anim["weapon"] == "atgm_man" or _anim["weapon"] == "satchel":
		_anim["weapon"] = str(data["weapons"][0])
	_swing_t += dt
	if goat:
		_anim["butt"] = _blow(_swing_t, 0.1, 0.12, 0.35)
	elif _anim["weapon"] == "knife":
		_anim["hit"] = _blow(_swing_t, 0.07, 0.07, 0.24)
	elif _anim["weapon"] == "headbutt_h":
		_anim["hit"] = _blow(_swing_t, 0.1, 0.12, 0.42)
	M.animate_soldier(model, _anim, dt)
	if goat and alive:
		_goat_voice(dt)


## Goats bleat now and then, and charge with a "BAAAH!" (every computer on its own: it's only sound).
func _goat_voice(dt: float) -> void:
	_bleat_t -= dt
	if _bleat_t > 0.0:
		return
	var cam := get_viewport().get_camera_3d()
	var near := cam != null and cam.global_position.distance_to(global_position) < 220.0
	var charging := speed > float(data["speed"]) + 0.5
	_bleat_t = randf_range(2.0, 5.0) if charging else randf_range(4.0, 10.0)      # (2.0.13: a bit more often, and louder)
	if near:
		var p := global_position + Vector3(0, 1.6, 0)
		if charging and randf() < 0.6:
			Sfx.play3d("goat_baah", p, 3.0, randf_range(0.92, 1.08))
		else:
			Sfx.play3d("goat_bleat", p, 3.0, randf_range(0.9, 1.1))


## A Billy Grunt next to one of us on foot butts them with its horns (host): damage and a shove.
## One of ours swings the knife or headbutts (host): whoever is right in front takes it. A headbutt shoves them
## back. The Grand Billy can only be finished off with a headbutt (goat_war.gd: the finale).
func _melee(w: Dictionary, wid: String) -> void:
	var reach := float(w.get("range", 2.6))
	var fwd := -global_basis.z
	var best = null
	var bd := reach + 0.8
	for u in battle.units_near(global_position, reach + 1.0):
		if not u.alive or int(u.team) == team or u.is_vehicle:
			continue
		var to: Vector3 = u.global_position - global_position
		to.y = 0.0
		if to.length() > reach + 0.4 or (to.length() > 0.6 and fwd.dot(to.normalized()) < 0.35):
			continue
		if to.length() < bd:
			bd = to.length()
			best = u
	var head := wid == "headbutt_h"
	if best == null:
		Sfx.play3d("monster_whoosh", global_position + Vector3(0, 1.3, 0), -14.0, 1.8)
		return
	var dmg := float(w.get("dmg", 40.0)) * float(upg.get("guns", 0) * 0.1 + 1.0)
	best.set_meta("last_shot", [global_position + Vector3(0, 1.3, 0), best.global_position + Vector3(0, 1.2, 0), wid, battle.clock])
	best.take_damage(dmg, uid, wid, "melee")
	var away: Vector3 = (best.global_position - global_position)
	away.y = 0.0
	best.nudge(away.normalized() * (9.0 if head else 2.5) + Vector3.UP * (3.0 if head else 0.5))
	var at: Vector3 = best.global_position + Vector3(0, 1.4, 0)
	Sfx.play3d("headbutt" if head else "impact_metal", at, 0.0 if head else -6.0)
	battle.net_event("sfx", ["headbutt", at])
	if int(owner_peer) == int(battle.me):
		battle.hud.hit_marker(true)


func _headbutt(dt: float) -> void:
	_butt_t -= dt
	if _butt_t > 0.0:
		return
	var fwd := -global_basis.z
	for u in battle.units_near(global_position, BUTT_R + 0.6):
		if not u.alive or int(u.team) == team or u.is_vehicle or u.get("is_monster") == true:
			continue
		var to: Vector3 = u.global_position - global_position
		to.y = 0.0
		if to.length() > BUTT_R or (to.length() > 0.5 and fwd.dot(to.normalized()) < 0.3):
			continue
		var king := cls == "goat_king"
		_butt_t = 1.6 if not king else 1.25
		_firing_t = 0.4
		_swing_t = 0.0
		var dir := to.normalized() if to.length() > 0.1 else fwd
		u.set_meta("last_shot", [global_position + Vector3(0, 1.2, 0), u.global_position + Vector3(0, 1.0, 0), "headbutt_g", battle.clock])
		u.take_damage(BUTT_DMG * (2.0 if king else 1.0) * (1.0 - float(GD.CLASSES[u.cls]["armor"]) * 0.5), uid, "headbutt_g", "headbutt")
		u.nudge(dir * (11.0 if king else 7.5) + Vector3.UP * 3.0)
		var hp_at: Vector3 = u.global_position + Vector3(0, 1.4, 0)
		Sfx.play3d("headbutt", hp_at)
		if Settings.has_arg("probe"):
			print("HEADBUTT %s -> %s hp=%d" % [pname, u.pname, int(u.hp)])
		battle.net_event("sfx", ["headbutt", hp_at])
		if int(u.owner_peer) == int(battle.me):
			battle.hud.tip("headbutt", "HEADBUTTED! Billy Grunts charge and butt you up close: shoot them before they reach you, or jump into a vehicle.", 5.0, 120.0)
		return


static var _models_cache = null


## The models script, or null while it's missing or broken (then plain boxes stand in). --no-models for tests.
static func _models_script():
	if _models_cache == null and ResourceLoader.exists(MODELS_PATH) and not Settings.has_arg("no-models"):
		var m = load(MODELS_PATH)
		_models_cache = m if m and m.can_instantiate() else false
	return _models_cache if _models_cache else null
