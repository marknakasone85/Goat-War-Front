extends Node3D
## The camera: the mouse turns it freely around your unit (the turret, the helicopter and the jet follow
## where it looks), and it works out the aim point: whatever is under the crosshair, up to 4 km away.
## Right mouse (or Z) zooms: over the shoulder / a scope on foot, the gunner's sight in a vehicle.

const GD := preload("res://scripts/data/game_data.gd")

var battle: Node
var cam: Camera3D
var yaw := 0.0
var pitch := -0.12
var zoomed := false
var aim := Vector3.ZERO
var aim_hit := false
var _shake := 0.0
var _dist := 8.0
var _q := PhysicsRayQueryParameters3D.new()
var _orbit_t := 0.0
var _pos_smooth := Vector3.ZERO
var _following = null
const SIGHT_MAG := [3.0, 6.0, 10.0]   # the gunner's sight: Z steps through these
var mag_i := 1
var sight_on := false                 # looking through the optics (Q or right click switches it)
var aim_unit: Node = null             # the vehicle or soldier under the crosshair (or null)
var aim_dist := 0.0                   # rangefinder: metres to what's under the crosshair
var kc := {}                          # the killcam playing now (see start_killcam)
var kc_t := 0.0
var _kc_last := 0
var _kc_node: Node3D
var _kc_trail = null
var _kc_boom := false
var _kc_pos := Vector3.ZERO
var cut_on := false                   # a cutscene shot is playing (goat_war's finale show): cut_to / end_cut
var cut_skip := false                 # SPACE pressed during the cutscene: the show lets go of the camera
var _cut_pos := Vector3.ZERO
var _cut_look := Vector3.ZERO
var _cut_goal := [Vector3.ZERO, Vector3.ZERO]
var _cut_fov := 55.0
const KC_REPLAY := 2.8                # seconds of slow-motion replay of the shot
const KC_KILLER := 3.2                # seconds looking at whoever did it


func setup(b: Node) -> void:
	battle = b
	cam = Camera3D.new()
	cam.near = 0.12
	cam.far = 9000.0
	cam.fov = Settings.fov
	add_child(cam)
	cam.current = true
	_q.collision_mask = 1 | 2 | 4 | 8 | 32
	_q.collide_with_areas = false


func _unhandled_input(e: InputEvent) -> void:
	if cut_on:
		if (e is InputEventKey and e.pressed and not e.echo and e.keycode == KEY_SPACE) or (e is InputEventJoypadButton and e.pressed):
			cut_skip = true
		return
	# Q or right click: optics on / off. A press, not a hold: on a Mac trackpad you can't hold a two-finger
	# click and click to fire at the same time.
	if e.is_action_pressed("zoom") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and battle.hud.playing_input():
		sight_on = not sight_on
		Sfx.play2d("ui_click", -10.0)
	if e.is_action_pressed("zoom_step"):
		mag_i = (mag_i + 1) % SIGHT_MAG.size()
		Sfx.play2d("ui_click", -8.0)
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var sens := Settings.mouse_sensitivity * ((1.1 / sight_mag()) if zoomed else 1.0)
		yaw -= e.relative.x * sens
		pitch -= e.relative.y * sens * (-1.0 if Settings.invert_y else 1.0)
		pitch = clampf(pitch, -1.35, 1.1)


func _process(dt: float) -> void:
	# controller right stick turns the camera too
	var jx := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
	var jy := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
	if absf(jx) > 0.15:
		yaw -= jx * dt * 2.6
	if absf(jy) > 0.15:
		pitch = clampf(pitch - jy * dt * 2.0, -1.35, 1.1)
	zoomed = (sight_on and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED) or (Settings.has_arg("sight") and battle.my_unit() != null)
	var u = battle.my_unit()
	if cut_on:
		_cut(dt)
	elif not kc.is_empty() and (u == null or not u.alive):
		_killcam()
	elif u and is_instance_valid(u) and u.alive:
		if _following != u:
			if _following and is_instance_valid(_following) and _following.model:
				_following.model.visible = true
			_following = u
			sight_on = false
			_lean = 0.0
			yaw = float(u.get_meta("cam_yaw", u.global_rotation.y))
			if u.has_meta("cam_yaw"):
				u.remove_meta("cam_yaw")
			pitch = 0.0 if _jetlike(u) else -0.12      # a jet starts level (it used to start in a shallow dive)
			_hold = Vector3.INF
			if _gunship(u):
				# the gunship: start looking down at the middle of its circle, where its guns point
				# (vehicle._gunship_fly picks the same middle; a friend's computer doesn't know it, so it's worked out here)
				var gp: Vector3 = u.global_position
				_hold = Vector3(gp.x * 0.45, 0.0, gp.z * 0.45)
				_hold.y = maxf(battle.terrain.height_at(_hold.x, _hold.z), battle.terrain.water_level)
				_hold_yaw = yaw
				_hold_pitch = pitch
		jet_low = false
		if u.is_vehicle and str(u.data["kind"]) == "jet" and not u.data.get("orbit", false):
			_jet_help(u, dt)
		_follow(u, dt)
	else:
		_watch(dt)
	_shake = maxf(0.0, _shake - dt * 2.5)
	if _shake > 0.0:
		cam.h_offset = randf_range(-1, 1) * _shake * 0.12
		cam.v_offset = randf_range(-1, 1) * _shake * 0.12
	else:
		cam.h_offset = 0.0
		cam.v_offset = 0.0


## A cutscene shot (the Goat War finale, `finale_show.gd`): the camera goes to `pos`, looking at `look`. `hard` = a
## cut to a new shot; otherwise the camera glides after a moving shot. Your own controls stop while it plays
## (hud.playing_input) and the HUD draws only the black bars and a caption.
func cut_to(pos: Vector3, look: Vector3, fov: float, hard: bool) -> void:
	if not pos.is_finite() or not look.is_finite():
		return
	if hard or not cut_on:
		_cut_pos = pos
		_cut_look = look
		cam.fov = fov
		if pos.distance_to(look) > 0.5 and cam.is_inside_tree():          # there at once: not one picture from the old place
			cam.global_position = pos
			cam.look_at(look, Vector3.UP if absf((look - pos).normalized().y) < 0.98 else Vector3.FORWARD)
	cut_on = true
	_cut_goal = [pos, look]
	_cut_fov = fov


func end_cut() -> void:
	if not cut_on:
		return
	cut_on = false
	cut_skip = false
	cam.fov = Settings.fov
	if _following and is_instance_valid(_following) and _following.model:
		_following.model.visible = true


func _cut(dt: float) -> void:
	var k := minf(1.0, dt * 6.0)
	_cut_pos = _cut_pos.lerp(_cut_goal[0], k)
	_cut_look = _cut_look.lerp(_cut_goal[1], minf(1.0, dt * 8.0))
	cam.fov = lerpf(cam.fov, _cut_fov, minf(1.0, dt * 3.0))
	cam.global_position = _cut_pos
	var to := _cut_look - _cut_pos
	if to.length() > 0.5:
		var up := Vector3.UP if absf(to.normalized().y) < 0.98 else Vector3.FORWARD
		cam.look_at(_cut_look, up)
	if _following and is_instance_valid(_following) and _following.model:
		_following.model.visible = true      # your own soldier is in the picture too


## Jets for kids on a trackpad (2.0.6): the arrow keys (or SPACE / SHIFT) tilt the view up and down (the jet flies where you look),
## and when the ground is coming the view lifts with the jet's own pull-up, so it doesn't fight the mouse.
var jet_low := false
var _jet_lifted := false
var _low_t := 0.0
const NOSE_MOUSE := 0.8           # radians: how steeply the mouse can point a jet, up or down
const NOSE_DOWN := -1.2           # ... and the keys (about 70 degrees down, 60 up)
const NOSE_UP := 1.05
var _nose_t := 0.0                # how long the arrow has been held
var _side_t := 0.0
var _lean := 0.0                  # the picture leans into a hard turn
var _nose_was := 0.0
func _jet_help(u: Node, dt: float) -> void:
	var nose := 0.0
	if (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and battle.hud.playing_input()) or Settings.has_arg("ditch-test"):
		# the up and down arrows move the nose (2.2.0; they used to be W and S here too), and so do SPACE and SHIFT:
		# a tap moves it a little, holding it swings it fast
		nose = clampf(Input.get_axis("nose_down", "nose_up") + Input.get_axis("down", "up"), -1.0, 1.0)
		_nose_t = _nose_t + dt if absf(nose) > 0.1 else 0.0
		var side := Input.get_axis("left", "right")          # A / D and the left and right arrows: a hard turn (2.2.0)
		_side_t = _side_t + dt if absf(side) > 0.1 else 0.0
		var swing := float(u.turn_rate(absf(float(u.speed)), true)) * 0.92          # as fast as the jet itself can follow
		pitch += nose * dt * lerpf(0.5, swing, clampf(_nose_t / 0.3, 0.0, 1.0))
		yaw -= side * dt * lerpf(0.5, swing, clampf(_side_t / 0.3, 0.0, 1.0))
		_lean = lerpf(_lean, side * 0.22, minf(1.0, dt * 4.0))
	else:
		_lean = lerpf(_lean, 0.0, minf(1.0, dt * 4.0))
	var diving: bool = float(u.armed) > 0.0      # B: an attack dive, the autopilot is off
	# No straight-down dives from one swipe of the trackpad: the mouse stops at NOSE_MOUSE. The keys go on to NOSE_DOWN,
	# and the view then stays there until you bring it back.
	var lo := NOSE_DOWN if nose < 0.0 else clampf(_nose_was, NOSE_DOWN, -NOSE_MOUSE)
	var hi := NOSE_UP if nose > 0.0 else clampf(_nose_was, NOSE_MOUSE, NOSE_UP)
	pitch = clampf(pitch, lo if not diving else -1.35, hi)
	_nose_was = pitch
	# off the edge of the map: the view (and so the jet) comes round to the middle by itself
	if float(u.oob_t) > 0.0:
		var home: Vector3 = -u.global_position
		yaw = rotate_toward(yaw, atan2(-home.x, -home.z), dt * 1.6)
		pitch = move_toward(pitch, 0.0, dt * 0.8)
	_low_t = maxf(0.0, _low_t - dt)
	if diving:
		jet_low = false
		_low_t = 0.0
		_jet_lifted = false
		return
	# the view never points lower than the jet itself will fly (vehicle.jet_floor: it rounds out 30 m up and climbs
	# over hills and buildings), so the crosshair stays where the jet is really going
	var low := atan(float(u.jet_floor(u.global_position, -u.global_basis.z, absf(float(u.speed)))))
	if pitch < low:
		if low - pitch > 0.004:
			_low_t = 0.7
		pitch = move_toward(pitch, low, dt * 2.2)
		_jet_lifted = _jet_lifted or low > 0.02
	elif _jet_lifted:
		# over the hill: ease back to level (it used to keep climbing for ever after a pull-up)
		pitch = move_toward(pitch, maxf(0.0, low), dt * 0.5)
		if pitch <= 0.005 or absf(nose) > 0.1:
			_jet_lifted = false
	jet_low = _low_t > 0.0 or (pitch < low + 0.03 and u.global_position.y - maxf(battle.terrain.height_at(u.global_position.x, u.global_position.z), battle.terrain.water_level) < 60.0)


## A jet you steer (not the gunship, whose camera works like a tank's: Q = the gunner's sight).
func _jetlike(u: Node) -> bool:
	return u.is_vehicle and str(u.data["kind"]) == "jet" and not u.data.get("orbit", false)


func _gunship(u: Node) -> bool:
	return u.is_vehicle and u.data.get("orbit", false)


## The gunship's steady sight (2.1.8, the owner: "more stable when on the sites"): it flies round at 72 m/s, and the view
## used to keep its compass direction, so the crosshair slid over the ground all the time. Now the view stays on the
## spot you're looking at while the plane circles; the mouse moves it from there. Works with and without the sight.
var _hold := Vector3.INF          # the spot on the ground
var _hold_yaw := 0.0              # the view as we left it last frame: a difference = the mouse (or the stick) moved
var _hold_pitch := 0.0


func _steady(eye: Vector3) -> bool:
	var dy := wrapf(yaw - _hold_yaw, -PI, PI)
	var dp := pitch - _hold_pitch
	var d := _hold - eye
	if d.length() > 20.0:
		yaw = atan2(-d.x, -d.z) + dy
		pitch = clampf(atan2(d.y, Vector2(d.x, d.z).length()) + dp, -1.35, 1.1)          # (the mouse's own limits: _unhandled_input)
	return absf(dy) > 0.00001 or absf(dp) > 0.00001


func _follow(u: Node, dt: float) -> void:
	var pivot: Vector3
	var ct: Node3D = u.model.get_node_or_null("CamTarget") if u.model else null
	pivot = ct.global_position if ct else u.global_position + Vector3(0, 2.0, 0)
	var dist := 8.0
	var fov := Settings.fov
	var first_person := false
	if not u.is_vehicle:
		dist = 2.8
		if zoomed:
			var w: Dictionary = u.weapons[u.slot]["w"] if u.slot < u.weapons.size() else {}
			dist = 1.2
			fov = Settings.fov / float(w.get("zoom", 1.6))
	else:
		var box: Vector3 = u.data["box"]
		match str(u.data["kind"]):
			"ground": dist = box.z * 1.1 + 5.0
			"heli": dist = box.z * 1.2 + 8.0
			"jet": dist = box.z * 1.3 + 10.0 if not u.data.get("orbit", false) else 70.0
		if not ct:
			pivot = u.global_position + Vector3(0, float(u.data["box_y"]) + box.y, 0)
		if zoomed:
			first_person = true
			fov = Settings.fov / sight_mag() if not _jetlike(u) else Settings.fov / 1.6
		# looking through the gunner's sight: hide your own vehicle so it doesn't block the view
		if u.model:
			u.model.visible = not (zoomed and not _jetlike(u))
	# (2.1.9) the gunner's sight of every turret holds its spot too: the vehicle drives, tilts and slides under it
	var steady: bool = _gunship(u) or (first_person and u.has_fire_computer())
	if not steady:
		_hold = Vector3.INF
	elif _hold != Vector3.INF and not _gunship(u) and Vector2(_hold.x - u.global_position.x, _hold.z - u.global_position.z).length() < (60.0 if u.air else 15.0):
		_hold = Vector3.INF          # driving or flying over the spot: let go of it, or the view would spin round
	var moved := true
	if steady and _hold != Vector3.INF:
		var gn: Node3D = u.gun if first_person and u.get("gun") else null
		moved = _steady(gn.global_position + Vector3(0, 0.45, 0) if gn else pivot)
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var back := basis.z
	var want: Vector3
	if first_person:
		var g: Node3D = u.gun if u.get("gun") else null
		var eye: Vector3 = (g.global_position + Vector3(0, 0.45, 0) - basis.z * 0.9) if g else pivot
		if _jetlike(u):
			eye = pivot + Vector3(0, 0.5, 0) - u.global_basis.z * 4.0
		want = eye
	else:
		want = pivot + back * dist
		# keep the camera out of hills and walls
		_q.from = pivot
		_q.to = want
		_q.exclude = [u.get_rid()]
		_q.collision_mask = 1
		var hit := get_world_3d().direct_space_state.intersect_ray(_q)
		if not hit.is_empty():
			want = (hit["position"] as Vector3) + (pivot - want).normalized() * 0.4
		var gh: float = battle.terrain.height_at(want.x, want.z)
		want.y = maxf(want.y, gh + 0.6)
	cam.global_transform = Transform3D(basis * Basis(Vector3.FORWARD, _lean) if absf(_lean) > 0.001 and _jetlike(u) else basis, want)
	cam.fov = lerpf(cam.fov, fov, minf(1.0, dt * 12.0))
	# the aim point: what's under the crosshair
	var f := -basis.z
	_q.from = cam.global_position + f * (0.5 if first_person else dist * 0.6)
	_q.to = cam.global_position + f * 4000.0
	_q.exclude = [u.get_rid()]
	_q.collision_mask = 1 | 2 | 4 | 8 | 16 | 32
	var ah := get_world_3d().direct_space_state.intersect_ray(_q)
	aim_unit = null
	if ah.is_empty():
		aim = cam.global_position + f * 4000.0
		aim_hit = false
		aim_dist = 0.0
	else:
		aim = ah["position"]
		aim_hit = true
		aim_dist = u.global_position.distance_to(aim)
		var col = ah.get("collider")
		if col and is_instance_valid(col) and col.has_method("take_damage") and col.alive:
			aim_unit = col
	if steady:
		if moved or _hold == Vector3.INF:
			_hold = aim if aim_hit else Vector3.INF
		_hold_yaw = yaw
		_hold_pitch = pitch


func sight_mag() -> float:
	return float(SIGHT_MAG[mag_i])


## Dead or choosing: a slow look over the battle from above your base.
func _watch(dt: float) -> void:
	if _following and is_instance_valid(_following) and _following.model:
		_following.model.visible = true
	_following = null
	aim_unit = null
	sight_on = false
	_orbit_t += dt * 0.05
	var team: int = battle.my_team()
	var c: Vector3 = battle.terrain.bases[maxi(team, 0)] if team >= 0 else Vector3.ZERO
	var mid := Vector3(0, battle.terrain.height_at(0, 0), 0)
	var p := c.lerp(mid, 0.35) + Vector3(cos(_orbit_t) * 160.0, 150.0, sin(_orbit_t) * 160.0)
	var look := mid.lerp(c, 0.3)
	_pos_smooth = p if _pos_smooth == Vector3.ZERO else _pos_smooth.lerp(p, minf(1.0, dt * 0.8))
	cam.global_position = _pos_smooth
	cam.look_at(look, Vector3.UP)
	cam.fov = Settings.fov


func shake(strength: float) -> void:
	_shake = clampf(maxf(_shake, strength), 0.0, 2.5)


## Where a world point is on screen, and whether it's in front of the camera.
func to_screen(p: Vector3) -> Vector2:
	return cam.unproject_position(p)


func in_front(p: Vector3) -> bool:
	return not cam.is_position_behind(p)


# ---------------------------------------------------------------- the killcam
## When you're destroyed: a slow-motion replay of the round that got you (the camera rides beside it), then a
## zoomed look at whoever fired it. On your own the whole world slows down during the replay; on Wi-Fi only
## your view does (the battle carries on for everyone else).
func start_killcam(d: Dictionary) -> void:
	stop_killcam()
	kc = d
	kc_t = 0.0
	_kc_last = Time.get_ticks_usec()
	_kc_boom = false
	_kc_pos = cam.global_position
	if kc.get("has_shot", false):
		_kc_node = Node3D.new()
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.18
		sm.height = 0.36
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1, 0.8, 0.4)
		m.emission_enabled = true
		m.emission = Color(1, 0.6, 0.2)
		m.emission_energy_multiplier = 8.0
		mi.material_override = m
		mi.mesh = sm
		_kc_node.add_child(mi)
		battle.add_child(_kc_node)
		_kc_node.global_position = kc["from"]
		var kind := str(GD.weapon(str(kc["wid"])).get("kind", ""))
		var trail := "rocket"
		if kind == "ir_missile":
			trail = "missile"
		elif kind == "atgm":
			trail = "atgm"
		if battle.fx:
			_kc_trail = battle.fx.attach_trail(_kc_node, trail)
		if not battle.online:
			Engine.time_scale = 0.3


func killcam_length() -> float:
	if kc.is_empty():
		return 2.5
	return (KC_REPLAY if kc.get("has_shot", false) else 0.0) + KC_KILLER


func in_replay() -> bool:
	return not kc.is_empty() and kc.get("has_shot", false) and kc_t < KC_REPLAY


func stop_killcam() -> void:
	Engine.time_scale = 1.0
	if _kc_trail and is_instance_valid(_kc_trail) and battle.fx:
		battle.fx.detach_trail(_kc_trail)
	_kc_trail = null
	if _kc_node and is_instance_valid(_kc_node):
		_kc_node.queue_free()
	_kc_node = null
	kc = {}


func killer() -> Node:
	var k = battle.units.get(int(kc.get("killer_uid", 0)))
	return k if k and is_instance_valid(k) else null


func _killcam() -> void:
	var now := Time.get_ticks_usec()
	var rdt := clampf((now - _kc_last) / 1000000.0, 0.0, 0.1)   # real seconds (the world may be in slow motion)
	_kc_last = now
	kc_t += rdt
	var vpos: Vector3 = kc.get("victim_pos", cam.global_position)
	if kc.get("has_shot", false) and kc_t < KC_REPLAY:
		var from: Vector3 = kc["from"]
		var to: Vector3 = kc["to"]
		var f := clampf(kc_t / (KC_REPLAY * 0.78), 0.0, 1.0)
		var p := from.lerp(to, f)
		if _kc_node and is_instance_valid(_kc_node):
			_kc_node.global_position = p
		var dir := (to - from).normalized() if from.distance_to(to) > 0.5 else Vector3.FORWARD
		var side := dir.cross(Vector3.UP)
		side = side.normalized() if side.length() > 0.01 else Vector3.RIGHT
		var want := p - dir * 7.0 + side * 2.6 + Vector3.UP * 1.4
		var gh: float = battle.terrain.height_at(want.x, want.z)
		want.y = maxf(want.y, gh + 1.0)
		cam.global_position = want
		cam.look_at(p + dir * 10.0, Vector3.UP)
		cam.fov = 55.0
		if f >= 1.0 and not _kc_boom:
			_kc_boom = true
			var w: Dictionary = GD.weapon(str(kc["wid"]))
			if battle.fx:
				battle.fx.explosion(to, Vector3.UP, maxf(1.0, float(w.get("fx", 1.0))), "he")
			shake(1.5)
		return
	# then the killer, from where you were, zooming in on them
	Engine.time_scale = 1.0
	var own: bool = battle.hud.own_stand()
	var k := killer() if not own else null          # your own blast: from well back, not a close-up of the fire
	var target: Vector3 = vpos
	if k:
		target = k.global_position + Vector3(0, 2.0 if k.is_vehicle else 1.4, 0)
		if k.get("is_monster") == true:
			target = k.center()
	var eye := vpos + Vector3(0, 3.0, 0)
	if not k:
		var a := kc_t * 0.4
		eye = vpos + (Vector3(cos(a) * 18.0, 9.0, sin(a) * 18.0) if not own else Vector3(cos(a) * 42.0, 20.0, sin(a) * 42.0))
	var gh2: float = battle.terrain.height_at(eye.x, eye.z)
	eye.y = maxf(eye.y, gh2 + 1.5)
	_kc_pos = _kc_pos.lerp(eye, minf(1.0, rdt * 3.0))
	cam.global_position = _kc_pos
	if _kc_pos.distance_to(target) > 0.5:
		cam.look_at(target, Vector3.UP)
	var dist := _kc_pos.distance_to(target)
	var frame := 48.0 if k and k.get("is_monster") == true else 14.0      # how much of the killer fills the view
	var want_fov := clampf(rad_to_deg(2.0 * atan(frame / maxf(1.0, dist))), 5.0, 60.0) if k else 55.0
	cam.fov = lerpf(cam.fov, want_fov, minf(1.0, rdt * 2.5))
