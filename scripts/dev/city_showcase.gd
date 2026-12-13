extends Node3D
## Dev showcase for city_buildings.gd: every building kind in both styles on a ground plane (fronts on a street at
## z = 0, facing -Z), a blast sequence that knocks holes and brings floors down, screenshots and a headless check.
##   godot --path . res://scenes/dev/city_showcase.tscn -- [--style=desert|temperate] [--blast]
##       [--screenshot=<file.png or folder> --shot-delay=S --quit-after-shot] [--views=a,b,c@S,...]
##   godot --headless --path . res://scenes/dev/city_showcase.tscn -- --check
## Views (d = desert, t = temperate): close_ houses_ shops_ tower_ hall_ roof_ rubble_ + d/t, mid, far.
## "name@S" takes that view S seconds after the start (otherwise one after another from --shot-delay).
## Keys 1-9 switch views, Esc quits. The mouse is never captured.

const CB := preload("res://scripts/battle/city_buildings.gd")
const Look := preload("res://scripts/battle/look.gd")

var cam: Camera3D
var sun: DirectionalLight3D
var buildings := {}            # "desert:house_s" -> Node3D
var styles: Array = []
var t := 0.0
var blasts: Array = []         # [time, key, local point, radius, dmg]
var fx: Array = []             # {n, age, life, size, m, a, rise}
var view_keys: Array = []


func _arg(n: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + n + "="):
			return a.substr(n.length() + 3)
		if a == "--" + n:
			return "1"
	return fallback


func _ready() -> void:
	if _arg("check") != "":
		_check.call_deferred()
		return
	var only := _arg("style", "")
	styles = [only] if only in ["desert", "temperate"] else ["desert", "temperate"]
	_environment(styles[0] if styles.size() == 1 else "temperate")
	var t0 := Time.get_ticks_usec()
	for si in styles.size():
		var st: String = styles[si]
		var x := -150.0 if styles.size() == 2 and si == 0 else (10.0 if styles.size() == 2 else -72.0)
		for ki in CB.KIND_ORDER.size():
			var kind: String = CB.KIND_ORDER[ki]
			var kd: Dictionary = CB.KINDS[kind]
			var b := CB.build(kind, st, 3 + ki)
			b.position = Vector3(x + float(kd["w"]) * 0.5, 0, float(kd["d"]) * 0.5)
			add_child(b)
			buildings[st + ":" + kind] = b
			x += float(kd["w"]) + 10.0
	print("built %d buildings in %.1f ms" % [buildings.size(), (Time.get_ticks_usec() - t0) / 1000.0])
	_measure()
	cam = Camera3D.new()
	cam.fov = 55
	cam.near = 0.1
	cam.far = 4000
	add_child(cam)
	cam.current = true
	view_keys = _views().keys()
	_set_view(_views().get("close_" + String(styles[0]).substr(0, 1)))
	if _arg("blast") != "":
		_plan_blasts()
	if _arg("screenshot") != "":
		_shots.call_deferred()


func _environment(biome: String) -> void:
	var we := WorldEnvironment.new()
	we.environment = Look.make_environment(biome, 1)
	add_child(we)
	sun = DirectionalLight3D.new()
	add_child(sun)
	Look.setup_sun(sun, biome, 1)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1400, 1400)
	ground.mesh = pm
	var gm := ShaderMaterial.new()
	var gs := Shader.new()
	gs.code = """
shader_type spatial;
uniform int mode = 0;
varying vec3 wp;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float a = n(wp.xz * 0.15) * 0.6 + n(wp.xz * 0.9) * 0.3 + n(wp.xz * 6.0) * 0.1;
	vec3 sand = mix(vec3(0.60, 0.50, 0.37), vec3(0.70, 0.60, 0.45), a);
	vec3 grass = mix(vec3(0.12, 0.17, 0.06), vec3(0.21, 0.24, 0.10), a);
	float d = mode == 1 ? 1.0 : (mode == 2 ? 0.0 : 1.0 - smoothstep(-8.0, 8.0, wp.x));
	vec3 col = mix(grass, sand, d);
	float street = step(-14.0, wp.z) * step(wp.z, 0.5);
	vec3 paving = mix(vec3(0.40, 0.39, 0.37), vec3(0.64, 0.57, 0.46), d) * (0.85 + 0.25 * n(wp.xz * 2.0));
	ALBEDO = mix(col, paving, street);
	ROUGHNESS = 0.95;
}
"""
	gm.shader = gs
	gm.set_shader_parameter("mode", 0 if styles.size() == 2 else (1 if styles[0] == "desert" else 2))
	ground.material_override = gm
	add_child(ground)


func _vp(key: String, off: Vector3, at: Vector3, fov: float) -> Array:
	var b: Node3D = buildings.get(key)
	var o := b.position if b else Vector3.ZERO
	return [o + off, o + at, fov]


func _views() -> Dictionary:
	var v := {}
	for st: String in styles:
		var s := st.substr(0, 1)
		v["close_" + s] = _vp(st + ":house_m", Vector3(-13, 6.5, -30), Vector3(6, 4, 0), 55)
		v["houses_" + s] = _vp(st + ":house_s", Vector3(-6, 3.5, -22), Vector3(4, 3, 0), 60)
		v["shops_" + s] = _vp(st + ":shops", Vector3(-8, 4.5, -20), Vector3(2, 3.5, 0), 55)
		v["tower_" + s] = _vp(st + ":tower", Vector3(-16, 11, -38), Vector3(6, 9, 0), 55)
		v["hall_" + s] = _vp(st + ":hall", Vector3(20, 10, -40), Vector3(-2, 5, 0), 55)
		v["fall_" + s] = _vp(st + ":tower", Vector3(-14, 12, -34), Vector3(2, 10, 0), 55)
		v["half_" + s] = _vp(st + ":tower", Vector3(-12, 9, -30), Vector3(2, 7, 0), 55)
		v["holes_" + s] = _vp(st + ":house_s", Vector3(2, 5, -24), Vector3(10, 3, 0), 55)
		v["debris_" + s] = _vp(st + ":shops", Vector3(-12, 3, -18), Vector3(-4, 3, 0), 55)
		v["roof_" + s] = _vp(st + ":house_l", Vector3(-26, 40, -42), Vector3(10, 0, 4), 55)
		v["rubble_" + s] = _vp(st + ":house_l", Vector3(-12, 6, -24), Vector3(0, 1, 0), 55)
		v["bomb_" + s] = _vp(st + ":house_l", Vector3(-16, 9, -34), Vector3(0, 4, 0), 55)
	var c := Vector3.ZERO
	for k in buildings:
		c += (buildings[k] as Node3D).position
	c /= maxf(1.0, buildings.size())
	v["mid"] = [c + Vector3(-30, 30, -150), c + Vector3(0, 6, 0), 45]
	v["far"] = [c + Vector3(-60, 50, -260), c + Vector3(0, 6, 0), 40]
	return v


func _set_view(v: Array) -> void:
	if v.is_empty():
		return
	cam.fov = v[2]
	cam.global_position = v[0]
	cam.look_at(v[1], Vector3.UP)


func _unhandled_input(ev: InputEvent) -> void:
	if ev is InputEventKey and ev.pressed:
		var k := (ev as InputEventKey).keycode
		if k == KEY_ESCAPE:
			get_tree().quit()
		elif k >= KEY_1 and k <= KEY_9 and k - KEY_1 < view_keys.size():
			_set_view(_views()[view_keys[k - KEY_1]])


# ---------------------------------------------------------------- blasts and effects
func _plan_blasts() -> void:
	for st: String in styles:
		var k := st + ":"
		blasts.append([1.0, k + "house_s", Vector3(-3.33, 1.7, -5.0), 1.5, 500.0])
		blasts.append([1.3, k + "house_s", Vector3(3.33, 1.7, -5.0), 1.5, 500.0])
		blasts.append([1.6, k + "house_m", Vector3(-1.5, 5.4, -7.0), 4.0, 700.0])
		blasts.append([1.9, k + "house_m", Vector3(4.5, 1.8, -7.0), 3.0, 600.0])
		blasts.append([2.2, k + "shops", Vector3(-6.9, 1.8, -5.0), 3.0, 600.0])
		blasts.append([2.5, k + "shops", Vector3(10.3, 5.3, -5.0), 4.0, 700.0])
		var y3 := 0.15 + 3.0 * 3.5 + 1.7
		var pts := [Vector3(-4, y3, -6), Vector3(0, y3, -6), Vector3(4, y3, -6), Vector3(6, y3, -3.7), Vector3(6, y3, 0),
			Vector3(6, y3, 3.7), Vector3(-6, y3, 0)]
		for i in pts.size():
			blasts.append([2.8 + i * 0.25, k + "tower", pts[i], 3.0, 600.0])
		blasts.append([6.0, k + "house_l", Vector3(1.0, 1.0, -9.0), 12.0, 2500.0])
		blasts.append([6.8, k + "hall", Vector3(-4, 3.0, -14.0), 4.0, 700.0])
		blasts.append([7.1, k + "hall", Vector3(4, 3.0, -14.0), 4.0, 700.0])
		blasts.append([7.4, k + "hall", Vector3(0, 10.8, -8.0), 4.0, 700.0])
		blasts.append([7.7, k + "hall", Vector3(10, 3.0, 2.0), 4.0, 700.0])
	blasts.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))


func _fire(bl: Array) -> void:
	var b: Node3D = buildings.get(bl[1])
	if b == null:
		return
	var wp := b.to_global(bl[2])
	var r := CB.damage(b, wp, bl[3], bl[4])
	_puff(wp, float(bl[3]) * 0.45, Color(1.0, 0.6, 0.2, 0.9), 0.3, true)
	_puff(wp, float(bl[3]) * 0.9, Color(0.55, 0.5, 0.45, 0.7), 2.5, false)
	var cf: int = r["collapse_from"]
	print("t=%.1f %s r=%.1f dmg=%d -> broke %d panels, collapse_from %d, integrity %.2f" % [t, bl[1], bl[3], bl[4],
		(r["broken"] as PackedInt32Array).size(), cf, CB.integrity(b)])
	if cf >= 0:
		CB.collapse(b, cf)


func _puff(p: Vector3, size: float, col: Color, life: float, flash: bool) -> void:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.0
	sm.height = 2.0
	sm.radial_segments = 14
	sm.rings = 7
	mi.mesh = sm
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	m.roughness = 1.0
	if flash:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.emission_enabled = true
		m.emission = Color(1.0, 0.55, 0.15)
		m.emission_energy_multiplier = 4.0
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = p
	mi.scale = Vector3.ONE * size * 0.3
	add_child(mi)
	fx.append({"n": mi, "age": 0.0, "life": life, "size": size, "m": m, "a": col.a, "rise": 0.0 if flash else 1.2})


func _process(delta: float) -> void:
	if styles.is_empty():
		return
	t += delta
	while not blasts.is_empty() and float(blasts[0][0]) <= t:
		_fire(blasts.pop_front())
	for k in buildings:
		var b: Node3D = buildings[k]
		for ev: Dictionary in CB.update(b, delta):
			if ev["e"] == "dust":
				_puff(ev["p"], 6.0, Color(0.66, 0.6, 0.52, 0.75), 3.5, false)
			elif ev["e"] == "rumble":
				print("t=%.1f rumble: %s collapses from floor %d" % [t, k, CB.floors_standing(b)])
	var i := 0
	while i < fx.size():
		var f: Dictionary = fx[i]
		f["age"] = float(f["age"]) + delta
		var k := float(f["age"]) / float(f["life"])
		var mi: MeshInstance3D = f["n"]
		if k >= 1.0:
			mi.queue_free()
			fx.remove_at(i)
			continue
		mi.scale = Vector3.ONE * float(f["size"]) * (0.3 + 0.7 * sqrt(k))
		mi.position.y += float(f["rise"]) * delta
		var m: StandardMaterial3D = f["m"]
		m.albedo_color.a = float(f["a"]) * (1.0 - k)
		i += 1


# ---------------------------------------------------------------- screenshots
func _shots() -> void:
	var path := _arg("screenshot")
	var tt := float(_arg("shot-delay", "2"))
	var plan := []
	for item in _arg("views", "close_" + String(styles[0]).substr(0, 1)).split(","):
		var parts := item.split("@")
		var at := float(parts[1]) if parts.size() > 1 else tt
		plan.append([at, parts[0]])
		tt = at + 0.4
	plan.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for e: Array in plan:
		while t < float(e[0]):
			await get_tree().process_frame
		var vs := _views()
		if not vs.has(e[1]):
			print("no view ", e[1])
			continue
		_set_view(vs[e[1]])
		for f in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var out := path
		if path.ends_with(".png"):
			if plan.size() > 1:
				out = path.get_basename() + "_" + String(e[1]) + ".png"
		else:
			out = path.trim_suffix("/") + "/" + String(e[1]) + ".png"
		img.save_png(out)
		print("saved ", out, " at t=%.1f" % t)
	if _arg("quit-after-shot") != "":
		get_tree().quit()


## A test building off to the side: how long breaking a panel and starting a collapse take, and whether the mesh's
## index buffer really changed (read back from the renderer).
func _measure() -> void:
	var b := CB.build("tower", "temperate", 99)
	add_child(b)
	b.position = Vector3(0, -200, 0)
	var st: Dictionary = b.get_meta("cb_state")
	var e: Dictionary = st["e"]
	var pd: Dictionary = (e["panels"] as Array)[20]
	var t0 := Time.get_ticks_usec()
	CB.break_panels(b, PackedInt32Array([20]), true)
	var us := Time.get_ticks_usec() - t0
	var mesh: ArrayMesh = st["mesh"]
	var ok := true
	for r: Array in pd["ranges"]:
		var idx: PackedInt32Array = mesh.surface_get_arrays(r[0])[Mesh.ARRAY_INDEX]
		for j in range(r[1], int(r[1]) + int(r[2])):
			if idx[j] != 0:
				ok = false
		if int(r[1]) > 0 and idx[int(r[1]) - 1] == 0 and idx[0] == 0:
			pass
	t0 = Time.get_ticks_usec()
	var ids := PackedInt32Array()
	for j in range(30, 60):
		ids.append(j)
	CB.break_panels(b, ids, true)
	var us30 := Time.get_ticks_usec() - t0
	t0 = Time.get_ticks_usec()
	CB.collapse(b, 0)
	var cus := Time.get_ticks_usec() - t0
	print("measure: break 1 panel %d us, 30 panels %d us, start collapse of a 5-floor tower %.2f ms, index blank read back: %s"
		% [us, us30, cus / 1000.0, "ok" if ok else "FAILED"])
	b.queue_free()


# ---------------------------------------------------------------- headless check
func _box_dist(pd: Dictionary, lp: Vector3) -> float:
	var q: Vector3 = (pd["dti"] as Transform3D) * lp
	var hh: Vector3 = pd["dh"]
	return Vector3(maxf(absf(q.x) - hh.x, 0.0), maxf(absf(q.y) - hh.y, 0.0), maxf(absf(q.z) - hh.z, 0.0)).length()


func _sim(b: Node3D, secs: float) -> Dictionary:
	var out := {"dust": 0, "rumble": 0, "us": 0, "frames": 0}
	var n := int(secs * 30.0)
	for i in n:
		var t0 := Time.get_ticks_usec()
		var ev := CB.update(b, 1.0 / 30.0)
		out["us"] = int(out["us"]) + Time.get_ticks_usec() - t0
		out["frames"] = int(out["frames"]) + 1
		for e: Dictionary in ev:
			out[e["e"]] = int(out[e["e"]]) + 1
			if not (e["p"] is Vector3):
				out["bad_event"] = true
	return out


func _count_named(b: Node3D, prefix: String) -> int:
	var n := 0
	for c in b.get_children():
		if String(c.name).begins_with(prefix):
			n += 1
	return n


func _check() -> void:
	var fails: Array[String] = []
	var all: Array = []
	var i := 0
	for st: String in ["desert", "temperate"]:
		for kind: String in CB.KIND_ORDER:
			var t0 := Time.get_ticks_usec()
			var b := CB.build(kind, st, 7)
			var ms := (Time.get_ticks_usec() - t0) / 1000.0
			b.position = Vector3(i * 80.0, 0, 0)
			b.rotation.y = i * 0.37
			add_child(b)
			all.append({"b": b, "kind": kind, "style": st, "ms": ms})
			i += 1
	await get_tree().physics_frame
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var all_bodies: Array[RID] = []
	for a: Dictionary in all:
		all_bodies.append(((a["b"] as Node3D).get_node("Body") as CollisionObject3D).get_rid())
	print("kind      style      panels walls posts boxes surf  tris   build_ms")
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.8
	for a: Dictionary in all:
		var b: Node3D = a["b"]
		var tag := "%s/%s" % [a["style"], a["kind"]]
		# nodes and metas
		var mi := b.get_node_or_null("Mesh") as MeshInstance3D
		var body := b.get_node_or_null("Body") as StaticBody3D
		if mi == null or body == null:
			fails.append(tag + ": Mesh or Body missing")
			continue
		if body.collision_layer != 1 or body.collision_mask != 0:
			fails.append(tag + ": Body layers")
		for m in ["radius", "size", "floors", "city_building"]:
			if not b.has_meta(m):
				fails.append(tag + ": meta " + m)
		var kd: Dictionary = CB.KINDS[a["kind"]]
		if b.get_meta("size") != Vector2(kd["w"], kd["d"]) or int(b.get_meta("floors")) != int(kd["floors"]):
			fails.append(tag + ": size/floors meta")
		var st: Dictionary = b.get_meta("cb_state")
		var e: Dictionary = st["e"]
		if not e["contiguous"]:
			fails.append(tag + ": floor geometry not contiguous")
		var tris: int = e["tris"]
		if tris < 1200 or tris > 9000:
			fails.append(tag + ": %d triangles (want about 1.2k-9k)" % tris)
		if CB.triangles(b) != tris:
			fails.append(tag + ": triangles() %d != %d" % [CB.triangles(b), tris])
		var walls := 0
		for w: Array in e["wall_ids"]:
			walls += w.size()
		print("%-9s %-10s %6d %5d %5d %5d %4d %5d %8.1f" % [a["kind"], a["style"], (e["panels"] as Array).size(), walls,
			(e["posts"] as Array).size(), body.get_child_count(), mi.mesh.get_surface_count(), tris, a["ms"]])
		# posts: solid floor, room for a 1.8 m soldier, a clear view out
		var others: Array[RID] = []
		for r in all_bodies:
			if r != body.get_rid():
				others.append(r)
		var bad := 0
		var ps := CB.posts(b)
		if ps.size() < 4:
			fails.append(tag + ": only %d posts" % ps.size())
		var floors_seen := {}
		for post: Dictionary in ps:
			var wp := b.to_global(post["pos"])
			var nw: Vector3 = b.global_basis * (post["normal"] as Vector3)
			floors_seen[post["floor"]] = true
			var why := ""
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(wp + Vector3.UP * 0.4, wp - Vector3.UP * 0.4, 1, others))
			if down.is_empty() or down["collider"] != body or absf((down["position"] as Vector3).y - wp.y) > 0.03:
				why += " no-floor"
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = cap
			q.collision_mask = 1
			q.exclude = others
			q.transform = Transform3D(Basis(), wp + Vector3(0, 0.96, 0))
			if not space.intersect_shape(q, 4).is_empty():
				why += " no-room"
			var eye := wp + Vector3.UP * 1.45
			var out := space.intersect_ray(PhysicsRayQueryParameters3D.create(eye, eye + nw * 30.0, 1, others))
			if not out.is_empty():
				why += " blocked"
			if why != "":
				bad += 1
				if bad <= 3:
					fails.append("%s: post %d (%s floor %d)%s" % [tag, post["id"], post["at"], post["floor"], why])
		if bad > 3:
			fails.append("%s: %d bad posts in all" % [tag, bad])
		for k in int(kd["floors"]):
			if not floors_seen.has(k):
				fails.append("%s: no posts on floor %d" % [tag, k])
	# the same kind + seed gives the same panels in both styles
	for ki in CB.KIND_ORDER.size():
		var ea: Dictionary = (all[ki]["b"] as Node3D).get_meta("cb_state")["e"]
		var eb: Dictionary = (all[ki + CB.KIND_ORDER.size()]["b"] as Node3D).get_meta("cb_state")["e"]
		var pa: Array = ea["panels"]
		var pb: Array = eb["panels"]
		var same := pa.size() == pb.size() and (ea["posts"] as Array).size() == (eb["posts"] as Array).size()
		if same:
			for j in pa.size():
				if pa[j]["type"] != pb[j]["type"] or pa[j]["floor"] != pb[j]["floor"]:
					same = false
					break
		if not same:
			fails.append("%s: panel ids differ between styles" % CB.KIND_ORDER[ki])
	# damage, replay, collapse
	var stats := []
	i = 0
	for a: Dictionary in all:
		var kind: String = a["kind"]
		var stl: String = a["style"]
		var tag := "%s/%s" % [stl, kind]
		var b2 := CB.build(kind, stl, 7)
		b2.position = Vector3(i * 80.0, 0, 400.0)
		b2.rotation.y = -0.5 + i * 0.21
		add_child(b2)
		var b3 := CB.build(kind, stl, 7)
		b3.position = Vector3(i * 80.0, 0, 800.0)
		add_child(b3)
		i += 1
		await get_tree().physics_frame
		await get_tree().physics_frame
		var st2: Dictionary = b2.get_meta("cb_state")
		var e: Dictionary = st2["e"]
		var panels: Array = e["panels"]
		var body2: StaticBody3D = b2.get_node("Body")
		var pid := -1
		for pd: Dictionary in panels:
			if pd["type"] == "wall_open" and int(pd["floor"]) == 0 and (pd["n"] as Vector3).is_equal_approx(Vector3(0, 0, -1)):
				pid = pd["id"]
				break
		var pd0: Dictionary = panels[pid]
		var n: Vector3 = pd0["n"]
		var hit := (pd0["dt"] as Transform3D).origin + n * float(e["t"]) * 0.5
		var bc: Vector3 = ((pd0["boxes"] as Array)[0][0] as Transform3D).origin
		var excl: Array[RID] = []
		var ray := PhysicsRayQueryParameters3D.create(b2.to_global(bc + n * 3.0), b2.to_global(bc), 1, excl)
		var before := space.intersect_ray(ray)
		if before.is_empty() or before["collider"] != body2:
			fails.append(tag + ": probe ray did not hit the wall before")
		var hp0: Array = (st2["hp"] as Array).duplicate()
		var shapes0 := body2.get_child_count()
		var res := CB.damage(b2, b2.to_global(hit), 1.5, 600.0)
		var broken: PackedInt32Array = res["broken"]
		var expect := PackedInt32Array()
		var nboxes := 0
		for pd: Dictionary in panels:
			if pd["type"] == "base":
				continue
			var d := _box_dist(pd, hit)
			if d < 1.5 and float(hp0[pd["id"]]) - 600.0 * (1.0 - d / 1.5) <= 0.0:
				expect.append(pd["id"])
		for p2 in broken:
			nboxes += (panels[p2]["boxes"] as Array).size()
		var bs := broken.duplicate()
		bs.sort()
		expect.sort()
		if not broken.has(pid) or bs != expect:
			fails.append("%s: damage broke %s, expected %s" % [tag, bs, expect])
		if not (st2["cols"][pid] as Array).is_empty() or body2.get_child_count() != shapes0 - nboxes:
			fails.append(tag + ": collision not removed")
		await get_tree().physics_frame
		await get_tree().physics_frame
		var after := space.intersect_ray(ray)
		if not after.is_empty() and after["collider"] == body2:
			fails.append(tag + ": the probe ray still hits after the break")
		# replay on another copy
		CB.break_panels(b3, broken)
		var st3: Dictionary = b3.get_meta("cb_state")
		if st3["alive"] != st2["alive"] or (b3.get_node("Body") as Node).get_child_count() != body2.get_child_count() \
				or CB.triangles(b3) != CB.triangles(b2):
			fails.append(tag + ": break_panels() differs from damage()")
		# half the ground floor's walls gone: the whole building comes down
		var walls0: Array = e["wall_ids"][0]
		var ids := PackedInt32Array()
		for j in ceili(walls0.size() * 0.5):
			ids.append(walls0[j])
		CB.break_panels(b3, ids)
		var uf := CB.unsupported_floor(b3)
		if uf != 0:
			fails.append("%s: unsupported_floor %d after half the ground floor (want 0)" % [tag, uf])
		var t0 := Time.get_ticks_usec()
		CB.collapse(b3, 0)
		var col_ms := (Time.get_ticks_usec() - t0) / 1000.0
		var sim := _sim(b3, 10.0)
		var body3: StaticBody3D = b3.get_node("Body")
		var rub := b3.get_node_or_null("Rubble") as MeshInstance3D
		if not CB.is_down(b3) or rub == null or not rub.visible or _count_named(b3, "Fall") > 0 or CB.busy(b3):
			fails.append(tag + ": collapse did not finish with a rubble heap")
		elif body3.get_child_count() != 1 or not body3.get_child(0).name.begins_with("RubbleShape"):
			fails.append(tag + ": after the collapse Body has %d shapes" % body3.get_child_count())
		if int(sim["rumble"]) != 1 or int(sim["dust"]) < 1 or sim.has("bad_event"):
			fails.append(tag + ": collapse events %s" % sim)
		if CB.integrity(b3) > 0.0 or not CB.posts(b3).is_empty():
			fails.append(tag + ": integrity %.2f / posts left after a full collapse" % CB.integrity(b3))
		var rh: float = rub.get_meta("height", 0.0) if rub else 0.0
		# a late joiner gets the same end state at once
		var b6 := CB.build(kind, stl, 7)
		add_child(b6)
		CB.set_state(b6, CB.get_state(b3))
		if (b6.get_meta("cb_state") as Dictionary)["alive"] != st3["alive"] or not CB.is_down(b6) or b6.get_node_or_null("Rubble") == null:
			fails.append(tag + ": set_state() differs")
		b6.queue_free()
		# an upper floor giving way leaves the floors below standing
		var part := "-"
		if int(e["floors"]) >= 2:
			var b5 := CB.build(kind, stl, 7)
			b5.position = Vector3(i * 80.0, 0, 1200.0)
			add_child(b5)
			var walls1: Array = e["wall_ids"][1]
			var ids1 := PackedInt32Array()
			for j in ceili(walls1.size() * 0.5):
				ids1.append(walls1[j])
			CB.break_panels(b5, ids1)
			if CB.unsupported_floor(b5) != 1:
				fails.append(tag + ": unsupported_floor after floor 1 %d" % CB.unsupported_floor(b5))
			CB.collapse(b5, 1)
			_sim(b5, 8.0)
			var st5: Dictionary = b5.get_meta("cb_state")
			var ok := CB.floors_standing(b5) == 1 and not CB.is_down(b5) and b5.get_node_or_null("Rubble") != null
			for p0: int in e["floor_panels"][0]:
				if int(st5["alive"][p0]) != 1 or ((panels[p0]["boxes"] as Array).size() > 0 and (st5["cols"][p0] as Array).is_empty()):
					ok = false
			for post: Dictionary in CB.posts(b5):
				if int(post["floor"]) != 0:
					ok = false
			if CB.posts(b5).is_empty():
				ok = false
			CB.break_panels(b5, PackedInt32Array(walls0))
			CB.collapse(b5, 0)
			_sim(b5, 8.0)
			if _count_named(b5, "Rubble") != 1 or not CB.is_down(b5) or _count_named(b5, "Fall") > 0:
				ok = false
			if not ok:
				fails.append(tag + ": partial collapse (floor 1 up) went wrong")
			part = "ok" if ok else "FAIL"
			b5.queue_free()
		# timing: breaking panels one by one
		var b7 := CB.build(kind, stl, 7)
		add_child(b7)
		var np: int = panels.size()
		t0 = Time.get_ticks_usec()
		var nb := 0
		for j in range(1, np, maxi(1, int(np / 25.0))):
			CB.break_panels(b7, PackedInt32Array([j]), true)
			nb += 1
		var brk_us := float(Time.get_ticks_usec() - t0) / maxf(1, nb)
		b7.queue_free()
		stats.append("%-9s %-10s broke %d (%s) | panel break %.0f us | collapse start %.2f ms | update %.0f us/frame | rubble %.1f m | partial %s"
			% [kind, stl, broken.size(), "ok" if broken.has(pid) else "?", brk_us, col_ms,
			float(sim["us"]) / maxf(1, int(sim["frames"])), rh, part])
	for s in stats:
		print(s)
	if fails.is_empty():
		print("CHECK OK")
		get_tree().quit(0)
	else:
		for f in fails:
			print("FAIL: ", f)
		print("CHECK FAILED (%d)" % fails.size())
		get_tree().quit(1)
