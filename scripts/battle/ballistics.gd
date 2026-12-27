extends Node3D
## Every round in flight: bullets, tank shells, flak, rockets, guided missiles, grenades and bombs.
## Real ballistics: rounds keep the speed they were fired with, gravity pulls them down, air drag slows
## them, and they take time to arrive (lead your target!). A hit checks the armour where it lands:
## the round goes through when its penetration beats the plate's thickness along its path, so angled
## plates are tougher and shallow hits bounce off (ricochet). Explosives also blast everything nearby.
##
## The host (or a game on its own) flies "real" rounds that do damage. Wi-Fi friends fly copies of the
## same rounds that only draw and make noise.

const GD := preload("res://scripts/data/game_data.gd")
const Arms := preload("res://scripts/battle/arms.gd")
const VehicleScript := preload("res://scripts/battle/vehicle.gd")

const G := 9.8
const MAX_TRACERS := 800
const RAY_MASK := 1 | 2 | 4 | 8 | 16 | 32     # world, vehicles, soldiers, trees, cover (sandbags, tank traps), monsters

var battle: Node
var shots: Array = []
var _tracers: MultiMeshInstance3D
var _tracer_n := 0
var _q := PhysicsRayQueryParameters3D.new()
var _meshes := {}
var _rng := RandomNumberGenerator.new()


func setup(b: Node) -> void:
	battle = b
	_rng.randomize()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var box := BoxMesh.new()
	box.size = Vector3(1, 1, 1)
	mm.mesh = box
	mm.instance_count = MAX_TRACERS
	mm.visible_instance_count = 0
	_tracers = MultiMeshInstance3D.new()
	_tracers.name = "Tracers"
	_tracers.multimesh = mm
	_tracers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat: Material = null
	if battle.fx and battle.fx.has_method("tracer_material"):
		mat = battle.fx.tracer_material()
	if mat == null:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(1.0, 0.75, 0.3)
		m.emission_enabled = true
		m.emission = Color(1.0, 0.6, 0.2)
		m.emission_energy_multiplier = 6.0
		mat = m
	_tracers.material_override = mat
	add_child(_tracers)
	_q.collision_mask = RAY_MASK
	_q.collide_with_areas = false
	_q.hit_back_faces = false


# ---------------------------------------------------------------- firing
## The host fires a real round from `unit` (a vehicle or soldier) with weapon state `s` out of muzzle `m`.
func fire(unit: Node, s: Dictionary, m: Node3D, slot: int) -> void:
	var w: Dictionary = s["w"]
	var kind := str(w.get("kind", "bullet"))
	var origin := m.global_position
	var dir := -m.global_basis.z
	if not unit.is_vehicle:
		var aim: Vector3 = unit.ctl.get("aim", origin + dir * 100.0)
		if kind == "satchel" and aim.distance_to(origin) > float(w.get("range", 20.0)):
			aim = origin + (aim - origin).normalized() * float(w.get("range", 20.0))     # a throw: only so far
		if aim.distance_to(origin) > 3.0 or kind == "satchel":
			dir = (aim - origin).normalized()
			if kind == "grenade" or kind == "rocket" or kind == "satchel":
				dir = VehicleScript.ballistic_dir(origin, aim, float(w.get("speed", 100.0)), G * float(w.get("grav", 1.0)))
	var computed := false
	if unit.is_vehicle and str(unit.data["kind"]) == "heli" and int(unit.owner_peer) != 0 and s.get("fixed", false) \
			and kind in ["rocket", "bullet", "shell"]:      # (never the guided missiles: they steer themselves)
		# a person's helicopter (2.0.12, the owner: the rockets "not hit anywhere where you're aiming unless you're
		# flying straight"): its fixed rockets and guns go to the crosshair when it's within 15 degrees of the nose,
		# and they don't carry the helicopter's sideways slide with them
		var aim2: Vector3 = unit.ctl.get("aim", origin + dir * 300.0)
		if aim2.distance_to(origin) > 20.0:
			var wantd := VehicleScript.ballistic_dir(origin, aim2, float(w.get("speed", 300.0)), G * float(w.get("grav", 1.0)))
			var ang := dir.angle_to(wantd)
			dir = dir.slerp(wantd, minf(1.0, deg_to_rad(15.0) / maxf(0.0001, ang))).normalized()
		computed = true
	elif unit.is_vehicle and unit.has_fire_computer() and not s.get("fixed", false) and not kind in ["atgm", "ir_missile", "bomb"]:
		# a person's turret (2.1.9): the round goes to the crosshair, and a helicopter's nose gun allows for the
		# helicopter's own speed (its rounds landed 8 m wide when it was moving)
		dir = unit.shot_dir(m, w, unit.ctl.get("aim", origin + dir * 300.0))
		computed = true
	var spread := float(w.get("spread", 0.0)) * float(unit.spread_mul())
	dir = _spread(dir, spread)
	if not dir.is_finite() or dir.length() < 0.5:
		dir = -m.global_basis.z          # whatever went wrong with the aim, a round always leaves along the barrel
	var vel := dir * float(w.get("speed", 300.0))
	if kind == "bomb":
		vel = unit.linear_velocity + Vector3(0, -2.0, 0)
	elif kind == "satchel":
		vel += Vector3(unit.linear_velocity.x, 0.0, unit.linear_velocity.z)
	elif unit.air and not unit.data.get("orbit", false) and not computed:     # the gunship's fire computer allows for its own speed
		vel += unit.linear_velocity
	var target := 0
	if kind == "ir_missile" and unit.has_method("locked_target"):
		target = unit.locked_target()
	var p := {"pos": origin, "vel": vel, "wid": str(s["id"]), "owner": int(unit.uid), "team": int(unit.team),
		"target": target, "dmg_mul": float(s["dmg_mul"]), "slot": slot}
	if battle.aim_test and int(unit.uid) == battle.my_uid():
		p["aim"] = unit.ctl.get("aim", origin)
	spawn(p, true)
	battle.net_shot(p, slot, int(s["mi"]) - 1)
	shot_effects(unit, m, w, s)
	if battle.cine and (float(w.get("fx", 0.0)) >= 1.5 or kind in ["atgm", "ir_missile", "rocket", "bomb"]):
		battle.cine_event.emit("fire", origin, origin + dir * 100.0, unit, null)
	# big guns push their vehicle back
	if unit.is_vehicle and not unit.air and float(w.get("fx", 0.0)) >= 2.0:
		unit.apply_impulse(-dir * unit.mass * 0.22, m.global_position - unit.global_position)


## Flash, smoke and sound at the muzzle (also used for copies of other people's shots).
func shot_effects(unit: Node, m: Node3D, w: Dictionary, s: Dictionary) -> void:
	if str(w.get("kind", "")) == "satchel":
		Sfx.play3d("monster_whoosh", m.global_position if m else unit.global_position, -14.0, 2.6)     # a throw: no flash
		return
	var size := float(w.get("fx", 0.5))
	if battle.fx and m:
		battle.fx.muzzle_flash(m, size)
	var rof := float(w.get("rof", 1.0))
	# fast guns: don't make a sound for every single round (the voices would run out)
	if s.is_empty() or rof <= 12.0 or s["snd_t"] <= 0.0:
		Sfx.play3d(str(w.get("snd", "rifle")), m.global_position if m else unit.global_position)
		if not s.is_empty():
			s["snd_t"] = 1.0 / 14.0


func _spread(dir: Vector3, deg: float) -> Vector3:
	if deg <= 0.0:
		return dir
	var side := dir.cross(Vector3.UP)
	if side.length() < 0.01:
		side = Vector3.RIGHT
	side = side.normalized()
	var upv := side.cross(dir).normalized()
	var r := deg_to_rad(deg) * sqrt(_rng.randf())
	var a := _rng.randf() * TAU
	return (dir + side * tan(r) * cos(a) + upv * tan(r) * sin(a)).normalized()


## Put a round in the air. `real` rounds do damage (host only).
func spawn(p: Dictionary, real: bool) -> void:
	if not (p["pos"] as Vector3).is_finite() or not (p["vel"] as Vector3).is_finite():
		return          # a round with a broken position or speed never flies (one bad round upset everything drawn after it)
	var w: Dictionary = GD.weapon(str(p["wid"]))
	var kind := str(w.get("kind", "bullet"))
	var speed := maxf(1.0, float(w.get("speed", 300.0)))
	var life := 4.0
	match kind:
		"bullet": life = minf(4.0, float(w.get("range", 500)) * 1.8 / speed + 0.4)
		"shell": life = 7.0
		"flak": life = float(w.get("fuze", 5.0))
		"rocket": life = 7.0
		"atgm", "ir_missile": life = float(w.get("burn", 8.0)) + 3.0
		"grenade": life = 9.0
		"satchel": life = 10.0
		"bomb": life = 40.0
		"boulder", "spit", "fireball": life = 12.0
	var s := {"pos": p["pos"], "vel": p["vel"], "w": w, "wid": str(p["wid"]), "kind": kind, "owner": int(p["owner"]),
		"team": int(p["team"]), "real": real, "life": life, "age": 0.0, "target": int(p.get("target", 0)),
		"dmg_mul": float(p.get("dmg_mul", 1.0)), "tracer": false, "node": null, "trail": null, "ric": 0, "cracked": false,
		"len": 0.0, "from": p["pos"]}
	if p.has("aim"):
		s["aim"] = p["aim"]
	var t := int(w.get("tracer", 0))
	if kind in ["bullet", "shell"] and int(p["owner"]) == battle.my_uid() and int(p["owner"]) != 0:
		t = 1 if t > 0 else 2          # your own rounds glow (2.0.13): you can see where your shots are going
	if t > 0 and _rng.randi() % t == 0:
		s["tracer"] = true
	if kind in ["rocket", "atgm", "ir_missile", "bomb", "grenade", "boulder", "spit", "fireball", "satchel"]:
		var n := Node3D.new()
		var mi := MeshInstance3D.new()
		mi.mesh = _projectile_mesh(kind)
		mi.rotation.x = -PI / 2.0     # the mesh's long axis (Y) along -Z
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if kind == "boulder" else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		n.add_child(mi)
		add_child(n)
		n.global_position = s["pos"]
		_orient(n, s["vel"])
		s["node"] = n
		if battle.fx and kind in ["rocket", "atgm", "ir_missile", "fireball"]:
			s["trail"] = battle.fx.attach_trail(n, {"rocket": "rocket", "atgm": "atgm", "ir_missile": "missile", "fireball": "rocket"}[kind])
	shots.append(s)
	battle.add_heat(s["pos"], 0.012 if kind == "bullet" else 0.06)


func _projectile_mesh(kind: String) -> Mesh:
	if _meshes.has(kind):
		return _meshes[kind]
	var m: Mesh
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.5
	mat.metallic = 0.4
	match kind:
		"bomb":
			var c := CapsuleMesh.new()
			c.radius = 0.2
			c.height = 2.2
			mat.albedo_color = Color(0.3, 0.33, 0.25)
			m = c
		"satchel":
			# a canvas demolition pack: olive bag, a strap round it
			m = satchel_mesh()
			_meshes[kind] = m
			return m
		"grenade":
			var sp := SphereMesh.new()
			sp.radius = 0.05
			sp.height = 0.12
			mat.albedo_color = Color(0.4, 0.4, 0.3)
			m = sp
		"boulder":
			# a lumpy rock (a monster throws it): a sphere pushed in and out by a little noise
			var sp := SphereMesh.new()
			sp.radius = 2.4
			sp.height = 4.4
			sp.radial_segments = 14
			sp.rings = 8
			var st := SurfaceTool.new()
			st.create_from(sp, 0)
			var arr := st.commit_to_arrays()
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var noise := FastNoiseLite.new()
			noise.seed = 77
			noise.frequency = 0.45
			for i in verts.size():
				var v := verts[i]
				verts[i] = v * (1.0 + 0.28 * noise.get_noise_3dv(v))
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_NORMAL] = null
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			var st2 := SurfaceTool.new()
			st2.create_from(am, 0)
			st2.generate_normals()
			m = st2.commit()
			mat.albedo_color = Color(0.36, 0.33, 0.3)
			mat.roughness = 0.95
			mat.metallic = 0.0
		"spit", "fireball":
			var sp := SphereMesh.new()
			sp.radius = 1.1 if kind == "spit" else 1.6
			sp.height = sp.radius * 2.0
			mat.albedo_color = Color(0.85, 0.55, 0.2) if kind == "spit" else Color(1.0, 0.45, 0.1)
			mat.emission_enabled = true
			mat.emission = Color(1.0, 0.5, 0.15) if kind == "spit" else Color(1.0, 0.4, 0.05)
			mat.emission_energy_multiplier = 3.0 if kind == "spit" else 6.0
			mat.metallic = 0.0
			m = sp
		_:
			var cy := CylinderMesh.new()
			cy.top_radius = 0.05 if kind == "rocket" else 0.08
			cy.bottom_radius = cy.top_radius
			cy.height = 1.4 if kind == "rocket" else 1.9
			mat.albedo_color = Color(0.85, 0.85, 0.82) if kind == "ir_missile" else Color(0.35, 0.38, 0.3)
			m = cy
	m.surface_set_material(0, mat)
	_meshes[kind] = m
	return m


## The satchel charge's look (in the air, and stuck where it landed: battle.gd uses it too).
static func satchel_mesh() -> Mesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bag := BoxMesh.new()
	bag.size = Vector3(0.34, 0.16, 0.24)
	st.append_from(bag, 0, Transform3D.IDENTITY)
	var strap := BoxMesh.new()
	strap.size = Vector3(0.36, 0.17, 0.05)
	st.append_from(strap, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.003, 0.05)))
	st.append_from(strap, 0, Transform3D(Basis.IDENTITY, Vector3(0, 0.003, -0.05)))
	var m := st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.33, 0.36, 0.22)
	mat.roughness = 0.95
	m.surface_set_material(0, mat)
	return m


func _orient(n: Node3D, vel: Vector3) -> void:
	if vel.length() < 0.1:
		return
	var f := vel.normalized()
	var upv := Vector3.UP if absf(f.y) < 0.98 else Vector3.RIGHT
	n.global_basis = Basis.looking_at(f, upv)


# ---------------------------------------------------------------- flight
func _physics_process(dt: float) -> void:
	var space := get_world_3d().direct_space_state
	var wl: float = battle.terrain.water_level
	var cam := get_viewport().get_camera_3d()
	var cam_p := cam.global_position if cam else Vector3(0, -9999, 0)
	for i in range(shots.size() - 1, -1, -1):
		var s: Dictionary = shots[i]
		s["age"] += dt
		var w: Dictionary = s["w"]
		var kind: String = s["kind"]
		_guide(s, dt)
		var v: Vector3 = s["vel"]
		var motor: bool = kind in ["atgm", "ir_missile"] and s["age"] < float(w.get("burn", 6.0))
		if not motor:
			v.y -= G * float(w.get("grav", 1.0)) * dt
			v -= v * float(w.get("drag", 0.0)) * dt
		var from: Vector3 = s["pos"]
		var to := from + v * dt
		s["vel"] = v
		_q.from = from
		_q.to = to
		var ex := []
		var owner_unit = battle.units.get(s["owner"])
		if owner_unit and is_instance_valid(owner_unit):
			ex.append(owner_unit.get_rid())
		_q.exclude = ex
		var hit := space.intersect_ray(_q)
		# into the water?
		if wl > -50.0 and from.y >= wl and to.y < wl:
			var t := (from.y - wl) / maxf(0.0001, from.y - to.y)
			var wp := from.lerp(to, t)
			var hit_first := not hit.is_empty() and from.distance_to(hit["position"]) < from.distance_to(wp)
			if not hit_first and battle.terrain.water_depth(wp.x, wp.z) > 0.15:
				_water_hit(s, wp)
				_drop(i)
				continue
		if not hit.is_empty():
			if _impact(s, hit["position"], hit["normal"], hit.get("collider"), hit.get("rid", RID()), int(hit.get("shape", 0))):
				_drop(i)
				continue
			to = s["pos"]    # it bounced off: carry on from the bounce
		else:
			s["pos"] = to
		# proximity fuzes: flak and anti-air missiles burst next to aircraft
		if s["real"] and (kind == "flak" or kind == "ir_missile"):
			var near = battle.air_unit_near(to, float(w.get("blast_r", 6.0)) * (0.7 if kind == "flak" else 0.9), int(s["team"]))
			if near:
				_airburst(s, to)
				_drop(i)
				continue
		# a supersonic crack when a round flies past your head
		if not s["cracked"] and kind in ["bullet", "shell"] and int(s["owner"]) != battle.my_uid():
			var seg := to - from
			var tt := clampf((cam_p - from).dot(seg) / maxf(0.0001, seg.length_squared()), 0.0, 1.0)
			var closest := from + seg * tt
			var miss := closest.distance_to(cam_p)
			if miss < 7.0:
				s["cracked"] = true
				Sfx.play3d("crack", closest, -4.0 if miss < 4.0 else -10.0, 1.0 if miss < 4.0 else 0.85)      # (a little further off: a duller zip)
		if s["age"] > float(s["life"]) or to.y < -200.0:
			if kind in ["flak", "ir_missile", "atgm"]:
				_airburst(s, to)
			_drop(i)
			continue
		var n = s["node"]
		if n and is_instance_valid(n):
			n.global_position = to
			_orient(n, v)
	_draw_tracers()


func _guide(s: Dictionary, dt: float) -> void:
	var kind: String = s["kind"]
	if kind == "bomb" and s["w"].get("guided", false):
		_guide_bomb(s, dt)
		return
	if kind != "atgm" and kind != "ir_missile":
		return
	var w: Dictionary = s["w"]
	var burn := float(w.get("burn", 6.0))
	if s["age"] > burn:
		return
	var v: Vector3 = s["vel"]
	var speed := float(w.get("speed", 300.0))
	var want := Vector3.ZERO
	if kind == "atgm":
		# follows the shooter's aim (the shooter must keep the target in the crosshair)
		var owner_unit = battle.units.get(s["owner"])
		if owner_unit and is_instance_valid(owner_unit) and owner_unit.alive:
			var aim: Vector3 = owner_unit.aim_point()
			want = aim - s["pos"]
	else:
		var tu = battle.units.get(s["target"]) if int(s["target"]) != 0 else null
		if tu and is_instance_valid(tu) and tu.alive:
			if tu.has_method("flare_decoy") and tu.flare_decoy(s):
				s["target"] = 0
			else:
				var tp: Vector3 = tu.global_position + Vector3(0, 1.5, 0)
				var tv: Vector3 = tu.linear_velocity if tu is RigidBody3D else Vector3.ZERO
				var t_go := tp.distance_to(s["pos"]) / speed
				want = tp + tv * t_go - s["pos"]
	if want.length() > 1.0:
		v = _turn_toward(v, want, float(w.get("turn", 2.0)) * dt)
	# the motor keeps it at full speed, and it gets there quickly
	var cur := v.length()
	v = v.normalized() * minf(speed, cur + speed * 2.0 * dt)
	s["vel"] = v


## A laser-guided bomb (2.0.8): if a teammate's laser dot is on the ground within reach, it glides onto it (keeps
## its speed, turns `turn` radians a second, falls a little slower); no dot = it falls like a plain bomb.
func _guide_bomb(s: Dictionary, dt: float) -> void:
	var spot: Vector3 = battle.laser_spot(int(s["team"]))
	if spot == Vector3.INF:
		return
	var v: Vector3 = s["vel"]
	var to: Vector3 = spot - (s["pos"] as Vector3)
	var flat := Vector2(to.x, to.z).length()
	if flat > float(s["w"].get("glide", 1400.0)) or to.y > 0.0:
		return
	var speed := maxf(v.length(), 60.0)
	v = _turn_toward(v, to, float(s["w"].get("turn", 0.8)) * dt).normalized() * speed
	v.y += G * 0.45 * dt          # its fins hold it up a little: half the gravity
	s["vel"] = v
	s["lased"] = true


static func _turn_toward(v: Vector3, desired: Vector3, max_ang: float) -> Vector3:
	var a := v.normalized()
	var b := desired.normalized()
	var ang := a.angle_to(b)
	if ang < 0.0001:
		return v
	if ang <= max_ang:
		return b * v.length()
	var axis := a.cross(b)
	if axis.length() < 0.0001:
		return v
	return a.rotated(axis.normalized(), max_ang) * v.length()


func _drop(i: int) -> void:
	var s: Dictionary = shots[i]
	var tr = s["trail"]
	if tr and is_instance_valid(tr) and battle.fx:
		battle.fx.detach_trail(tr)
	var n = s["node"]
	if n and is_instance_valid(n):
		n.queue_free()
	shots.remove_at(i)


# ---------------------------------------------------------------- hits
## Returns true when the round is used up, false when it bounced and keeps flying.
func _impact(s: Dictionary, pos: Vector3, normal: Vector3, collider: Object, rid: RID, shape: int) -> bool:
	if s.has("aim") and battle.aim_test:          # --aim-test: how far from the line of sight it came down
		var sight: Vector3 = s["aim"] - s["from"]
		var off := (pos - s["from"] as Vector3).cross(sight.normalized()).length()
		battle.aim_test.misses.append([off, rad_to_deg(atan2(off, (pos - s["from"] as Vector3).length()))])
	if Settings.arg("ditch-test") in ["rockets", "guns"] and s.get("real", false) and battle.get("rocket_aim") != null and int(s["owner"]) == battle.my_uid():
		# (the mark hangs 1.5 m over the ground for ground vehicles: a flat round goes through it and lands far behind)
		print("ROCKET %s landed %.0f m from the crosshair, went past it at %.1f m" % [str(s["wid"]), pos.distance_to(battle.rocket_aim),
			(battle.rocket_aim as Vector3).distance_to(Geometry3D.get_closest_point_to_segment(battle.rocket_aim, s["from"], pos))])
	var w: Dictionary = s["w"]
	var kind: String = s["kind"]
	var dir: Vector3 = (s["vel"] as Vector3).normalized()
	var unit = _unit_of(collider)
	var surface := "dirt"
	if unit:
		surface = "metal" if unit.is_vehicle else "soldier"
	elif rid == battle.terrain.tree_body_rid():
		surface = "wood"
	elif collider is StaticBody3D and collider.name != "GroundBody":
		surface = "concrete" if collider.name != "Rocks" else "rock"
	else:
		surface = battle.terrain.surface_at(pos)
	if kind == "satchel":
		# a thrown charge doesn't go off: it sticks where it lands (the host places it; friends get told)
		Sfx.play3d("impact_metal" if surface == "metal" else "impact_dirt", pos, -10.0)
		if s["real"]:
			battle.satchel_landed(s, pos, normal, collider)
		return true
	var explosive := Arms.is_explosive(w)
	var kinetic := kind == "bullet" or (kind == "shell" and float(w.get("blast_r", 0.0)) <= 1.5 and float(w.get("pen", 0.0)) >= 300.0)
	var result := "none"
	if unit and unit.alive and s["real"] and int(unit.team) != int(s["team"]):
		result = battle.hit_unit(unit, s, pos, normal, dir, shape, kinetic)
	elif unit and unit.is_vehicle and kinetic:
		result = _visual_armor_guess(unit, w, normal, dir)
	if result == "ricochet" and s["ric"] < 1:
		s["ric"] = 1
		if int(s["owner"]) == battle.my_uid():
			battle.hud.tip("ricochet", "BOUNCED OFF! The round hit the armour at an angle: shoot it straight on.", 4.5, 25.0)
		s["vel"] = (s["vel"] as Vector3).bounce(normal) * 0.55
		s["pos"] = pos + normal * 0.08
		if battle.fx:
			battle.fx.ricochet(pos, normal, (s["vel"] as Vector3).normalized())
		Sfx.play3d("ricochet", pos, -2.0)
		return false
	var size := float(w.get("fx", 0.5))
	if explosive and not kinetic:
		var ek := "he"
		if surface == "water":
			ek = "water"
		elif unit and unit.air:
			ek = "air"
		elif kind == "bomb" or w.has("boom"):          # (the gunship's 105 goes off like a bomb)
			ek = "bomb"
		elif kind == "boulder" or kind == "spit":
			ek = "he"
			if battle.fx and battle.fx.has_method("shockwave"):
				battle.fx.shockwave(pos, float(w.get("blast_r", 10.0)), surface if surface != "metal" and surface != "soldier" else battle.terrain.surface_at(pos))
		var bs := float(w.get("boom", size))
		_explode(s, pos, normal, bs, ek, unit, surface)
		if w.has("boom") and ek == "bomb" and battle.fx and battle.fx.has_method("shockwave"):
			battle.fx.shockwave(pos, float(w.get("blast_r", 10.0)), surface if surface != "metal" and surface != "soldier" else battle.terrain.surface_at(pos))      # the 105: dirt rolls out to the edge of its blast
	else:
		if battle.fx:
			battle.fx.impact(pos, normal, surface, size if kind != "bullet" else clampf(float(w.get("dmg", 30)) / 80.0, 0.25, 0.9))
		if surface == "metal":
			if kind == "bullet":
				Sfx.play3d("impact_metal", pos, -6.0)
			else:
				Sfx.play3d("penetrate" if result == "pen" else "armor_hit", pos, 0.0)
		elif kind != "bullet" or _rng.randf() < 0.25:
			Sfx.play3d("impact_water" if surface == "water" else "impact_dirt", pos, -8.0 if kind == "bullet" else 0.0)
		if kind == "shell" and battle.fx and surface != "metal" and surface != "water":
			battle.fx.scorch(pos, normal, size * 0.5)
		if s["real"] and explosive and float(w.get("blast_r", 0.0)) > 0.0:
			battle.blast_from = s["from"]
			battle.blast(pos, float(w.get("blast_r", 0.0)), float(w.get("blast_dmg", 0.0)) * float(s["dmg_mul"]), int(s["owner"]), str(s["wid"]), int(s["team"]), unit)
	return true


func _explode(s: Dictionary, pos: Vector3, normal: Vector3, size: float, ek: String, direct_unit, surface: String) -> void:
	if s["w"].get("guided", false) and Settings.has_arg("probe") and s.get("real", false):
		var dot: Vector3 = battle.laser_spot(int(s["team"]))
		print("LGB landed %s from the laser dot (guided=%s)" % [("%.0f m" % pos.distance_to(dot)) if dot != Vector3.INF else "- (no dot)", str(s.get("lased", false))])
	var w: Dictionary = s["w"]
	if battle.fx and s["kind"] in ["boulder", "spit"]:
		battle.fx.impact(pos, normal, "rock" if s["kind"] == "boulder" else "sand", size)    # dirt and dust, no fireball
	elif battle.fx:
		battle.fx.explosion(pos, normal, size, ek, surface if surface != "metal" and surface != "soldier" else "")
	var snd := "explosion_small" if size < 1.0 else ("explosion" if size < 2.5 else ("bomb" if ek == "bomb" else "explosion_big"))
	if ek == "water":
		snd = "splash_big"
	elif s["kind"] == "boulder" and Sfx.names().has("rock_smash"):
		snd = "rock_smash"
	elif s["kind"] == "spit" and Sfx.names().has("spit"):
		snd = "impact_dirt"
	Sfx.play3d(snd, pos)
	battle.shake_at(pos, size)
	if s["real"]:
		battle.blast_from = s["from"]
		battle.blast(pos, float(w.get("blast_r", 3.0)), float(w.get("blast_dmg", 0.0)) * float(s["dmg_mul"]), int(s["owner"]), str(s["wid"]), int(s["team"]), direct_unit)


func _airburst(s: Dictionary, pos: Vector3) -> void:
	var w: Dictionary = s["w"]
	var size := float(w.get("fx", 1.0))
	if battle.fx:
		battle.fx.explosion(pos, Vector3.UP, size, "air")
	Sfx.play3d("flak_burst" if s["kind"] == "flak" else "explosion", pos, -2.0)
	if s["real"]:
		battle.blast_from = s["from"]
		battle.blast(pos, float(w.get("blast_r", 5.0)), float(w.get("blast_dmg", 0.0)) * float(s["dmg_mul"]), int(s["owner"]), str(s["wid"]), int(s["team"]), null)


func _water_hit(s: Dictionary, pos: Vector3) -> void:
	var w: Dictionary = s["w"]
	if s["kind"] == "satchel":
		if battle.fx:
			battle.fx.impact(pos, Vector3.UP, "water", 0.4)
		Sfx.play3d("impact_water", pos, -6.0)
		if s["real"]:
			battle.satchel_sank(s)
		return
	var size := float(w.get("fx", 0.5))
	if Arms.is_explosive(w) and s["kind"] != "bullet" and float(w.get("blast_r", 0.0)) > 1.5:
		_explode(s, pos, Vector3.UP, size, "water", null, "water")
	else:
		if battle.fx:
			battle.fx.impact(pos, Vector3.UP, "water", size if s["kind"] != "bullet" else 0.35)
		if s["kind"] != "bullet" or _rng.randf() < 0.3:
			Sfx.play3d("impact_water", pos, -6.0)


## On a Wi-Fi friend's screen there's no damage, but a round should still look like it bounced or not.
func _visual_armor_guess(unit: Node, w: Dictionary, normal: Vector3, dir: Vector3) -> String:
	var cos_i := absf(dir.dot(normal))
	var armor := float(unit.data.get("armor", [50])[1])
	if float(w.get("pen", 0)) < armor / maxf(cos_i, 0.12):
		return "ricochet" if cos_i < 0.3 else "nopen"
	return "pen"


func _unit_of(o: Object) -> Node:
	if o == null:
		return null
	if o.has_method("take_damage"):
		return o
	return null


# ---------------------------------------------------------------- tracers
var _tracer_cam := Vector3.ZERO

func _draw_tracers() -> void:
	var mm := _tracers.multimesh
	var tc := get_viewport().get_camera_3d()
	var px := 0.0013          # how much of a metre one screen pixel covers, per metre of distance
	if tc:
		_tracer_cam = tc.global_position
		px = 2.0 * tan(deg_to_rad(tc.fov) * 0.5) / maxf(float(get_viewport().get_visible_rect().size.y), 400.0)
	var n := 0
	for s in shots:
		if not s["tracer"]:
			continue
		if n >= MAX_TRACERS:
			break
		var v: Vector3 = s["vel"]
		var sp := v.length()
		if sp < 5.0:
			continue
		var f := v / sp
		var w: Dictionary = s["w"]
		var dmg := float(w.get("dmg", 30.0))
		var width := clampf(0.05 + dmg / 1600.0, 0.05, 0.35)
		var length := clampf(sp * 0.014, 2.0, 16.0)
		# far away a tracer was thinner than a pixel and vanished: it keeps its size on screen out to 500 m
		var far_k := clampf((s["pos"] as Vector3).distance_to(_tracer_cam) / 120.0, 1.0, 4.0)
		width *= far_k
		length *= sqrt(far_k)
		# 2.1.3 (the owner, in the gunship: "you can't really see what the gunship is shooting at"): from 600 m up,
		# looking along its own rounds, a tracer was end-on and under a pixel wide. Never thinner than 3-6 pixels
		# (bigger rounds are fatter), however far.
		var dist := (s["pos"] as Vector3).distance_to(_tracer_cam)
		width = maxf(width, dist * px * clampf(3.0 + dmg / 150.0, 3.0, 6.0))
		length = maxf(length, width * 5.0)
		if s["age"] < 0.03:
			length *= 0.4
		var upv := Vector3.UP if absf(f.y) < 0.98 else Vector3.RIGHT
		var b := Basis.looking_at(f, upv)
		b.x *= width
		b.y *= width
		b.z *= length
		var p: Vector3 = s["pos"] - f * length * 0.5
		mm.set_instance_transform(n, Transform3D(b, p))
		n += 1
	mm.visible_instance_count = n
