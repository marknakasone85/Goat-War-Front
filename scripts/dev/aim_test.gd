extends Node
## Does the gun point where you look? --aim-test (with --solo --autodeploy --no-bots --vehicle=X [--test-slot=N] [--sight]).
## It turns the VIEW as a mouse does (cam.yaw / pitch) and measures the barrel against the direction that would hit the
## crosshair: how long a big and a small swing take, how far the gun is off while the vehicle drives over the ground, weaves,
## tilts and flies, how much the crosshair slides with nobody on the mouse, and how far from the crosshair every round lands.
## AIMTEST lines. battle._local_controls() calls step() once a physics tick. Dev only (not in the exported game).

const VehicleScript := preload("res://scripts/battle/vehicle.gd")

var battle: Node
var t := 0.0
var _phase := 0
var _t0 := 0.0
var _took := -1.0
var _errs: Array = []
var _slides: Array = []
var _barrels: Array = []
var _host_off: Array = []
var _tilt := 0.0
var _last_aim := Vector3.INF
var _mark := Vector3.INF          # a point on the ground 300 m away, in plain sight
var misses: Array = []          # filled by ballistics._impact: [metres off, degrees off]


func step(u: Node, ctl: Dictionary, dt: float) -> void:
	if u == null or not u.is_vehicle or u.turret == null:
		return
	t += dt
	var cr = battle.cam_rig
	var orbit: bool = u.data.get("orbit", false)
	var slot := int(Settings.arg("test-slot", "0"))
	battle.my_slot = slot
	ctl["slot"] = slot
	if _phase == 0:
		_phase = 1
		u.spawn_safe = 0.0
		if not orbit:
			_place(u, cr)
	if u.air and not orbit:
		var agl: float = u.global_position.y - battle.terrain.height_at(u.global_position.x, u.global_position.z)
		ctl["up"] = clampf((70.0 - agl) * 0.1, -1.0, 1.0)
	var m: Node3D = u.weapons[slot]["muzzles"][0]
	var w: Dictionary = u.weapons[slot]["w"]
	var guided: bool = str(w.get("kind", "")) in ["atgm", "ir_missile"]
	var need := VehicleScript.ballistic_dir(m.global_position, cr.aim, float(w.get("speed", 300.0)), 9.8 * float(w.get("grav", 1.0)))
	var err := rad_to_deg((u.shot_dir(m, w, cr.aim) if u.has_method("shot_dir") else -m.global_basis.z).angle_to(need))          # the round
	var barrel := rad_to_deg((-m.global_basis.z).angle_to(need))
	if u.remote and not u._snaps.is_empty() and t > 4.0:          # a friend on Wi-Fi: is the host's gun where this screen shows it?
		var hs: Array = u._snaps[-1]
		_host_off.append(rad_to_deg(maxf(absf(wrapf(float(hs[3]) - u.turret.rotation.y, -PI, PI)), absf(float(hs[4]) - u.gun.rotation.x))))
	match _phase:
		1:          # settle, then a big swing
			if t > 6.0:
				_swing(cr, -20.0 if orbit else 60.0, -3.0, 2)
		2:
			if _took < 0.0 and err < 0.5 and t - _t0 > 0.03:
				_took = t - _t0
			if t - _t0 > 5.0:
				_say("big swing", _took)
				_swing(cr, 7.0, 1.5, 3)
		3:
			if _took < 0.0 and err < 0.3 and t - _t0 > 0.03:
				_took = t - _t0
			if t - _t0 > 3.0:
				_say("small swing", _took)
				if _mark != Vector3.INF:
					var to: Vector3 = _mark - cr.cam.global_position
					cr.yaw = atan2(-to.x, -to.z)
					cr.pitch = atan2(to.y, Vector2(to.x, to.z).length())
				_phase = 4
				_t0 = t
		4:          # on the move, nobody on the mouse
			var s := t - _t0
			ctl["move"] = Vector2(0.7 * sin(s * 1.3), 1.0) if not u.air else Vector2(sin(s * 0.8), 0.6 * cos(s * 0.5))
			if orbit:
				ctl["move"] = Vector2.ZERO
			if s > 1.5 and cr.aim_hit:
				_errs.append(err)
				_barrels.append(barrel)
				_tilt = maxf(_tilt, rad_to_deg(u.global_basis.y.angle_to(Vector3.UP)))
				if _last_aim != Vector3.INF:
					_slides.append(cr.aim.distance_to(_last_aim) / dt)
				ctl["fire"] = fmod(s, 2.0) < 0.5
			if Settings.has_arg("aim-trace") and Engine.get_physics_frames() % 30 == 0:
				print("TRACE %.1f s: aim %.0f m away (%s), slides %.1f m/s, shot %.2f deg off, barrel %.2f, tilt %.0f, speed %.0f" % [s, u.global_position.distance_to(cr.aim), "ground" if cr.aim_hit else "sky",
					cr.aim.distance_to(_last_aim) / dt if _last_aim != Vector3.INF else 0.0, err, barrel, rad_to_deg(u.global_basis.y.angle_to(Vector3.UP)), float(u.speed)])
			_last_aim = cr.aim if cr.aim_hit else Vector3.INF
			if s > 15.0:
				_phase = 5
				_t0 = t
		5:
			if t - _t0 > 4.0:
				_phase = 6
				_errs.sort()
				_slides.sort()
				_barrels.sort()
				var ms := misses.map(func(x): return x[0])
				var ds := misses.map(func(x): return x[1])
				ms.sort()
				ds.sort()
				print("AIMTEST %s %s moving: gun off by %.2f deg (middle), %.2f (95%%), %.2f (most), barrel %.2f / %.2f; crosshair slides %.1f m/s; tilted up to %.0f deg; %s %d rounds landed %.1f m from the crosshair (middle), %.1f (95%%), %.2f deg" % [
					u.kind, str(u.weapons[slot]["id"]), _at(_errs, 0.5), _at(_errs, 0.95), _at(_errs, 1.0), _at(_barrels, 0.5), _at(_barrels, 1.0), _at(_slides, 0.5), _tilt, "(guided)" if guided else "", ms.size(), _at(ms, 0.5), _at(ms, 0.95), _at(ds, 0.5)])
				if not _host_off.is_empty():
					_host_off.sort()
					print("AIMTEST the host's gun and this screen's differ by %.2f deg (middle), %.2f (95%%)" % [_at(_host_off, 0.5), _at(_host_off, 0.95)])
				Settings.quit_game()


func _at(a: Array, q: float) -> float:
	return -1.0 if a.is_empty() else float(a[mini(a.size() - 1, int(a.size() * q))])


func _swing(cr: Node, yaw: float, pitch: float, next: int) -> void:
	cr.yaw -= deg_to_rad(yaw)
	cr.pitch += deg_to_rad(pitch)
	_phase = next
	_t0 = t
	_took = -1.0


func _say(what: String, secs: float) -> void:
	print("AIMTEST %s: the gun was on it after %s" % [what, "%.2f s" % secs if secs >= 0.0 else "never"])


## Open ground: a clear line 300 m long, the vehicle standing across it (it drives past what it looks at).
func _place(u: Node, cr: Node) -> void:
	var ter: Node = battle.terrain
	for gx in range(-500, 501, 100):
		for gz in range(-500, 501, 100):
			for k in 8:
				var d := Vector3(cos(k * TAU / 8.0), 0, sin(k * TAU / 8.0))
				var p0 := Vector3(gx, ter.height_at(gx, gz), gz)
				var p1 := p0 + d * 300.0
				p1.y = ter.height_at(p1.x, p1.z)
				var ok: bool = p0.y > ter.water_level + 1.0 and p1.y > ter.water_level + 1.0
				for s in range(10, 300, 10):
					var q := p0 + d * float(s)
					var h: float = ter.height_at(q.x, q.z)
					ok = ok and h < lerpf(p0.y + 1.2, p1.y + 1.5, s / 300.0) and h > ter.water_level
				if not ok:
					continue
				u.global_transform = Transform3D(Basis.looking_at(d.rotated(Vector3.UP, 1.0), Vector3.UP), p0 + Vector3(0, 0.8 if not u.air else 70.0, 0))
				u.linear_velocity = Vector3.ZERO
				_mark = p1
				var to: Vector3 = p1 - (u.global_position + Vector3(0, 2.0, 0))
				# (the big swing comes 60 degrees to the right and 3 down: start that far off, so it ends on the open line)
				cr.yaw = atan2(-to.x, -to.z) + deg_to_rad(60.0)
				cr.pitch = atan2(to.y, Vector2(to.x, to.z).length()) + deg_to_rad(3.0)
				return
	print("AIMTEST no open ground")
