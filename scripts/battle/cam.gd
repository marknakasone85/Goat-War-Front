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


func setup(b: Node) -> void:
	battle = b
	cam = Camera3D.new()
	cam.near = 0.12
	cam.far = 9000.0
	cam.fov = Settings.fov
	add_child(cam)
	cam.current = true
	_q.collision_mask = 1 | 2 | 4 | 8
	_q.collide_with_areas = false


func _unhandled_input(e: InputEvent) -> void:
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
	if u and is_instance_valid(u) and u.alive:
		if _following != u:
			if _following and is_instance_valid(_following) and _following.model:
				_following.model.visible = true
			_following = u
			sight_on = false
			yaw = u.global_rotation.y
			pitch = -0.12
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
			"jet": dist = box.z * 1.3 + 10.0
		if not ct:
			pivot = u.global_position + Vector3(0, float(u.data["box_y"]) + box.y, 0)
		if zoomed:
			first_person = true
			fov = Settings.fov / sight_mag() if str(u.data["kind"]) != "jet" else Settings.fov / 1.6
		# looking through the gunner's sight: hide your own vehicle so it doesn't block the view
		if u.model:
			u.model.visible = not (zoomed and str(u.data["kind"]) != "jet")
	var basis := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	var back := basis.z
	var want: Vector3
	if first_person:
		var g: Node3D = u.gun if u.get("gun") else null
		var eye: Vector3 = (g.global_position + Vector3(0, 0.45, 0) - basis.z * 0.9) if g else pivot
		if str(u.data["kind"]) == "jet":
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
	cam.global_transform = Transform3D(basis, want)
	cam.fov = lerpf(cam.fov, fov, minf(1.0, dt * 12.0))
	# the aim point: what's under the crosshair
	var f := -basis.z
	_q.from = cam.global_position + f * (0.5 if first_person else dist * 0.6)
	_q.to = cam.global_position + f * 4000.0
	_q.exclude = [u.get_rid()]
	_q.collision_mask = 1 | 2 | 4 | 8 | 16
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
