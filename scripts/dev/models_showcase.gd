extends Node3D
## Dev showcase for models.gd: every vehicle and soldier class on a flat field, a node check (pass/fail list
## with triangle counts) and screenshots. Run windowed (headless can't render):
##   godot --path . res://scenes/dev/models_showcase.tscn -- --shot=<folder or file.png> [--views=a,b|all]
##       [--camo=woodland] [--team=0] [--keep]   (--keep: stay open, no screenshots)

const GD := preload("res://scripts/data/game_data.gd")
const Models := preload("res://scripts/battle/models.gd")

const GROUND_ROW := {"mbt": -32.0, "light_tank": -21.0, "ifv": -11.0, "apc": -1.0, "jeep": 8.0, "spaag": 17.0}
const AIR_ROW := {"attack_heli": -26.0, "scout_heli": -9.0, "fighter": 8.0, "attack_jet": 30.0}

var cam: Camera3D
var vehicles := {}          # id -> Node3D
var soldiers: Array[Node3D] = []
var soldier_st: Array[Dictionary] = []
var hover_heli: Node3D
var flying_jet: Node3D
var wreck: Node3D
var sun: DirectionalLight3D
var t := 0.0


func _arg(n: String, fallback := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + n + "="):
			return a.substr(n.length() + 3)
		if a == "--" + n:
			return "1"
	return fallback


func _ready() -> void:
	_environment()
	if _arg("perf") != "":
		_perf.call_deferred()
		return
	var camo := _arg("camo", "woodland")
	var team := int(_arg("team", "0"))
	var t0 := Time.get_ticks_msec()
	for id in GROUND_ROW:
		var v := Models.build_vehicle(id, team, camo)
		v.position = Vector3(GROUND_ROW[id], 0, 0)
		add_child(v)
		vehicles[id] = v
	for id in AIR_ROW:
		var v := Models.build_vehicle(id, 1 - team if team >= 0 else team, camo)
		v.position = Vector3(AIR_ROW[id], 0, 26)
		v.rotation.y = PI * 0.15
		add_child(v)
		vehicles[id] = v
	print("built 10 vehicles in %d ms" % (Time.get_ticks_msec() - t0))
	t0 = Time.get_ticks_msec()
	var copy := Models.build_vehicle("mbt", 1, camo)
	print("second mbt (cached) in %d ms" % (Time.get_ticks_msec() - t0))
	copy.queue_free()
	wreck = Models.build_vehicle("mbt", 1 - team, camo)
	wreck.position = Vector3(32, 0, 2)
	wreck.rotation.y = -0.5
	add_child(wreck)
	Models.set_wrecked(wreck)
	hover_heli = Models.build_vehicle("attack_heli", team, camo)
	hover_heli.position = Vector3(-14, 9, 52)
	hover_heli.rotation = Vector3(-0.06, 0.7, 0.03)
	add_child(hover_heli)
	flying_jet = Models.build_vehicle("fighter", team, camo)
	flying_jet.position = Vector3(25, 14, 60)
	flying_jet.rotation = Vector3(0.08, -0.6, -0.25)
	add_child(flying_jet)
	var classes := ["assault", "heavy", "scout", "engineer"]
	var goats := _arg("goats") != ""          # --goats: the Horned Horde's goat soldiers instead of people
	var as_goat := {"assault": "goat_bleater", "heavy": "goat_gunner", "scout": "goat_grunt", "engineer": "goat_bazooka"}
	if goats:
		classes = GD.GOAT_CLASSES.duplicate()
	for i in 8:
		var cid: String = classes[i % 4]
		var s := Models.build_soldier(cid, (i >> 2) if team >= 0 else -1, camo)
		s.position = Vector3(-4.5 + (i % 4) * 3.0, 0, -10.0 - (i >> 2) * 4.0)
		add_child(s)
		soldiers.append(s)
		var w: Array = GD.CLASSES[cid]["weapons"]
		soldier_st.append({"speed": 1.6 if i < 4 else 0.0, "move": Vector2(0, 1), "weapon": w[0] if i < 4 else w[1],
			"aim_pitch": 0.0 if i < 4 else 0.3, "sprint": false, "air": false, "firing": false, "dead": false})
	# a row of pose tests
	var poses := [
		["assault", {"speed": 0.0, "dead": true, "weapon": "rifle"}],
		["heavy", {"speed": 0.0, "dead": true, "weapon": "lmg"}],
		["scout", {"speed": 8.5, "move": Vector2(0, 1), "sprint": true, "weapon": "sniper"}],
		["engineer", {"speed": 4.0, "move": Vector2(0, 1), "air": true, "weapon": "carbine"}],
		["assault", {"speed": 0.0, "aim_pitch": 0.9, "firing": true, "weapon": "gl40"}],
		["heavy", {"speed": 0.0, "aim_pitch": -0.6, "weapon": "at_rocket", "firing": true}],
		["scout", {"speed": 3.0, "move": Vector2(1, 0), "weapon": "smg"}],
		["engineer", {"speed": 2.5, "move": Vector2(0, -1), "weapon": "repair", "firing": true}],
	]
	for i in poses.size():
		var s := Models.build_soldier(as_goat[poses[i][0]] if goats else poses[i][0], i % 2, camo)
		s.position = Vector3(-10.5 + i * 3.0, 0, -22.0)
		if i < 2:
			s.rotation.y = 0.6
		add_child(s)
		soldiers.append(s)
		var st: Dictionary = {"speed": 0.0, "move": Vector2.ZERO, "aim_pitch": 0.0, "sprint": false, "air": false, "firing": false, "dead": false}
		st.merge(poses[i][1], true)
		soldier_st.append(st)
	_verify()
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 3000
	add_child(cam)
	cam.current = true
	if _arg("keep") == "":
		_shoot.call_deferred()


func _environment() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.32, 0.5, 0.78)
	psm.sky_horizon_color = Color(0.68, 0.74, 0.8)
	psm.ground_horizon_color = Color(0.6, 0.62, 0.62)
	psm.ground_bottom_color = Color(0.25, 0.24, 0.22)
	psm.sun_angle_max = 20.0
	sky.sky_material = psm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.6
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.75, 0.8)
	env.fog_density = 0.0006
	env.fog_aerial_perspective = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42), deg_to_rad(-38), 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	sun.shadow_blur = 1.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(600, 600)
	pm.subdivide_width = 4
	pm.subdivide_depth = 4
	ground.mesh = pm
	var gm := ShaderMaterial.new()
	var gs := Shader.new()
	gs.code = """
shader_type spatial;
varying vec3 wp;
float h(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float n(vec2 p) { vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h(i), h(i + vec2(1, 0)), f.x), mix(h(i + vec2(0, 1)), h(i + vec2(1, 1)), f.x), f.y); }
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float a = n(wp.xz * 0.15) * 0.6 + n(wp.xz * 0.9) * 0.3 + n(wp.xz * 6.0) * 0.1;
	vec3 grass = mix(vec3(0.10, 0.14, 0.05), vec3(0.2, 0.22, 0.09), a);
	vec3 dirt = vec3(0.22, 0.18, 0.13) * (0.8 + 0.4 * n(wp.xz * 3.0));
	float m = smoothstep(0.5, 0.62, n(wp.xz * 0.05 + 3.0) * 0.7 + n(wp.xz * 0.4) * 0.3);
	ALBEDO = mix(grass, dirt, m);
	ROUGHNESS = 0.95;
}
"""
	gm.shader = gs
	ground.material_override = gm
	add_child(ground)


func _process(delta: float) -> void:
	if hover_heli == null:
		return
	t += delta
	for id in vehicles:
		var d: Dictionary = GD.VEHICLES[id]
		var offs := []
		for i in (d.get("wheels", []) as Array).size():
			offs.append(sin(t * 2.0 + i * 0.9) * 0.05)
		Models.animate_vehicle(vehicles[id], {"speed": 2.5, "turn": 0.0, "steer": 0.5, "wheel_offsets": offs,
			"steer_axles": d.get("steer_axles", 1), "rotor": 0.3, "throttle": 0.2, "afterburner": 0.0, "gear": true}, delta)
	Models.animate_vehicle(hover_heli, {"rotor": 1.0}, delta)
	Models.animate_vehicle(flying_jet, {"throttle": 1.0, "afterburner": 1.0, "gear": false}, delta)
	for i in soldiers.size():
		Models.animate_soldier(soldiers[i], soldier_st[i], delta)


# ---------------------------------------------------------------- performance
## --perf: 32 vehicles (every kind) and 32 soldiers spread over 300 m, all animating, vsync off; prints fps,
## draw calls and triangles for a close third-person view and a wide view.
var perf_units: Array[Node3D] = []
var perf_ids: Array[String] = []


func _perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	print("vsync mode %d, screen refresh %.1f Hz, max_fps %d" % [DisplayServer.window_get_vsync_mode(), DisplayServer.screen_get_refresh_rate(), Engine.max_fps])
	cam = Camera3D.new()
	cam.fov = 70
	cam.far = 3000
	add_child(cam)
	cam.current = true
	var ids := ["mbt", "light_tank", "ifv", "apc", "jeep", "spaag", "mbt", "ifv", "attack_heli", "scout_heli", "fighter", "attack_jet"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var t0 := Time.get_ticks_usec()
	var only := _arg("only", "")
	if _arg("noshadow") != "":
		for c in get_children():
			if c is DirectionalLight3D:
				(c as DirectionalLight3D).shadow_enabled = false
	for i in 32:
		var id: String = ids[i % ids.size()]
		if only != "" and not (GD.VEHICLES[id]["kind"] in only.split("+")):
			continue
		var v := Models.build_vehicle(id, i % 2, Models.CAMOS[i % 6])
		v.position = Vector3(rng.randf_range(-150, 150), 0, rng.randf_range(-40, 260))
		if GD.VEHICLES[id]["kind"] != "ground":
			v.position.y = rng.randf_range(20, 80)
		v.rotation.y = rng.randf_range(-PI, PI)
		add_child(v)
		perf_units.append(v)
		perf_ids.append(id)
	for i in (32 if only == "" or "soldier" in only else 0):
		var cid: String = GD.CLASS_ORDER[i % 4]
		var s := Models.build_soldier(cid, i % 2, Models.CAMOS[i % 6])
		s.position = Vector3(rng.randf_range(-40, 40), 0, rng.randf_range(-5, 120))
		add_child(s)
		perf_units.append(s)
		perf_ids.append("soldier:" + cid)
	print("built 64 units in %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))
	for view in [[Vector3(0, 4.0, -14.0), Vector3(0, 1.5, 10.0), "third-person"], [Vector3(0, 60, -90), Vector3(0, 0, 120), "wide"]]:
		cam.global_position = view[0]
		cam.look_at(view[1], Vector3.UP)
		for i in 40:
			await get_tree().process_frame
		var frames := 0
		var start := Time.get_ticks_usec()
		var anim_us := 0
		var vp := get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(vp, true)
		var cpu_ms := 0.0
		var gpu_ms := 0.0
		while Time.get_ticks_usec() - start < 4000000:
			var a0 := Time.get_ticks_usec()
			_perf_animate(1.0 / 60.0)
			anim_us += Time.get_ticks_usec() - a0
			await get_tree().process_frame
			frames += 1
			cpu_ms += RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
			gpu_ms += RenderingServer.viewport_get_measured_render_time_gpu(vp)
		var secs := (Time.get_ticks_usec() - start) / 1000000.0
		var dc := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var prims := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		print("PERF %-12s %.1f fps (%.2f ms/frame), render cpu %.2f ms, gpu %.2f ms, animate %.3f ms/frame, draw calls %d, primitives %d" % [view[2], frames / secs, secs * 1000.0 / frames, cpu_ms / frames, gpu_ms / frames, anim_us / 1000.0 / frames, dc, prims])
	get_tree().quit()


func _perf_animate(delta: float) -> void:
	t += delta
	for i in perf_units.size():
		var id := perf_ids[i]
		if id.begins_with("soldier:"):
			Models.animate_soldier(perf_units[i], {"speed": 4.5, "move": Vector2(0, 1), "aim_pitch": 0.1, "weapon": GD.CLASSES[id.substr(8)]["weapons"][0]}, delta)
		else:
			var d: Dictionary = GD.VEHICLES[id]
			var offs := []
			for k in (d.get("wheels", []) as Array).size():
				offs.append(sin(t * 3.0 + k) * 0.08)
			Models.animate_vehicle(perf_units[i], {"speed": 8.0, "turn": 0.1, "steer": sin(t), "wheel_offsets": offs, "steer_axles": d.get("steer_axles", 1),
				"rotor": 1.0, "throttle": 0.8, "afterburner": 0.5, "gear": false}, delta)


# ---------------------------------------------------------------- checks
func _verify() -> void:
	var fails := 0
	print("---- node check ----")
	for id in GD.VEHICLE_ORDER:
		var v: Node3D = vehicles[id]
		var d: Dictionary = GD.VEHICLES[id]
		var errs: Array[String] = []
		var slots: int = (d["weapons"] as Array).size()
		if d["kind"] != "jet":
			var tur := v.get_node_or_null("Turret") as Node3D
			if tur == null:
				errs.append("no Turret")
			else:
				if not tur.position.is_equal_approx(d["turret_pos"]):
					errs.append("Turret at %s, data %s" % [tur.position, d["turret_pos"]])
				var gun := tur.get_node_or_null("Gun") as Node3D
				if gun == null:
					errs.append("no Turret/Gun")
				elif not gun.position.is_equal_approx(d["gun_pos"]):
					errs.append("Gun at %s, data %s" % [gun.position, d["gun_pos"]])
		for s in range(1, slots + 1):
			var ms := v.find_children("Muzzle%d*" % s, "", true, false)
			if ms.is_empty():
				errs.append("no Muzzle%d" % s)
			for mk in ms:
				if not mk is Marker3D:
					errs.append("%s not a Marker3D" % mk.name)
		var extra := v.find_children("Muzzle%d*" % (slots + 1), "", true, false)
		if not extra.is_empty():
			errs.append("extra Muzzle%d" % (slots + 1))
		var wheels: Array = d.get("wheels", [])
		var n := 0
		while v.has_node("Wheel%d" % n):
			var w: Node3D = v.get_node("Wheel%d" % n)
			if n < wheels.size() and not w.position.is_equal_approx(wheels[n]):
				errs.append("Wheel%d at %s, data %s" % [n, w.position, wheels[n]])
			n += 1
		if n != wheels.size():
			errs.append("%d wheels, data %d" % [n, wheels.size()])
		for need in ["CamTarget", "EngineFire", "Exhaust"]:
			if not v.has_node(need):
				errs.append("no " + need)
		if d["kind"] == "heli":
			for need in ["Rotor", "TailRotor"]:
				if not v.has_node(need):
					errs.append("no " + need)
		if d["kind"] == "jet":
			if not v.has_node("Gear"):
				errs.append("no Gear")
			if v.find_children("Afterburner*", "", false, false).is_empty():
				errs.append("no Afterburner")
		if d.get("tracked", false):
			for need in ["TrackL", "TrackR"]:
				if not v.has_node(need):
					errs.append("no " + need)
			var sk := v.get_node_or_null("Body") as Skeleton3D
			for need in ["SprocketL", "SprocketR", "IdlerL", "IdlerR"]:
				if sk == null or sk.find_bone(need) < 0:
					errs.append("no bone " + need)
		var muz := []
		for mk in v.find_children("Muzzle*", "", true, false):
			muz.append(str(mk.name))
		muz.sort()
		var tris := Models.triangle_count(v)
		var aabb := _aabb(v, Transform3D.IDENTITY)
		print("%s %-12s %6d tris  size %.1f x %.1f x %.1f  muzzles %s %s" % ["PASS" if errs.is_empty() else "FAIL", id, tris,
			aabb.size.x, aabb.size.y, aabb.size.z, ",".join(muz), "" if errs.is_empty() else str(errs)])
		fails += 0 if errs.is_empty() else 1
	for s in soldiers.slice(0, 4):
		var errs: Array[String] = []
		for need in ["CamTarget"]:
			if s.find_child(need, true, false) == null:
				errs.append("no " + need)
		for mz in ["Muzzle1", "Muzzle2"]:
			if s.find_child(mz, true, false) == null:
				errs.append("no " + mz)
		print("%s soldier %-9s %6d tris %s" % ["PASS" if errs.is_empty() else "FAIL", s.name, Models.triangle_count(s), "" if errs.is_empty() else str(errs)])
		fails += 0 if errs.is_empty() else 1
	print("---- %s ----" % ("ALL PASS" if fails == 0 else "%d FAILED" % fails))


func _aabb(n: Node, xf: Transform3D) -> AABB:
	var box := AABB()
	var first := true
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		box = xf * (n as MeshInstance3D).mesh.get_aabb()
		first = false
	for c in n.get_children():
		if c is Node3D:
			var b := _aabb(c, xf * (c as Node3D).transform)
			if b.size != Vector3.ZERO:
				box = b if first else box.merge(b)
				first = false
	return box


# ---------------------------------------------------------------- screenshots
func _views() -> Array:
	var out := []
	out.append({"name": "lineup", "pos": Vector3(-8, 26, -48), "at": Vector3(0, 0, 12), "fov": 55})
	for id in GROUND_ROW:
		var p: Vector3 = vehicles[id].position
		var s := 1.0 if id != "jeep" else 0.7
		out.append({"name": id + "_34", "pos": p + Vector3(-6.5, 3.0, -7.5) * s, "at": p + Vector3(0, 1.2 * s, 0), "fov": 50})
		out.append({"name": id + "_rear", "pos": p + Vector3(6.0, 3.6, 7.0) * s, "at": p + Vector3(0, 1.1 * s, 0), "fov": 50})
	for id in AIR_ROW:
		var p: Vector3 = vehicles[id].position
		var s: float = {"attack_heli": 1.4, "scout_heli": 1.0, "fighter": 1.6, "attack_jet": 1.9}[id]
		var b: Basis = vehicles[id].transform.basis
		out.append({"name": id + "_34", "pos": p + b * (Vector3(-6.0, 2.8, -7.0) * s), "at": p + Vector3(0, 1.4, 0), "fov": 50})
		out.append({"name": id + "_rear", "pos": p + b * (Vector3(6.5, 3.5, 6.5) * s), "at": p + Vector3(0, 1.2, 0), "fov": 50})
	out.append({"name": "mbt_gear", "pos": vehicles["mbt"].position + Vector3(-4.2, 1.0, -1.5), "at": vehicles["mbt"].position + Vector3(-1.4, 0.6, 0.6), "fov": 50})
	out.append({"name": "apc_wheels", "pos": vehicles["apc"].position + Vector3(-3.6, 1.2, -2.6), "at": vehicles["apc"].position + Vector3(-1.2, 0.7, 0.4), "fov": 50})
	out.append({"name": "soldiers", "pos": Vector3(-1.5, 1.7, -17.5), "at": Vector3(0, 1.0, -11.5), "fov": 42})
	for i in 8:
		var sp: Vector3 = soldiers[i].position
		var cn: String = ["assault", "heavy", "scout", "engineer"][i % 4]
		out.append({"name": "%s_close%d" % [cn, i >> 2], "pos": sp + Vector3(-1.4, 1.5, -1.9), "at": sp + Vector3(0, 1.1, 0), "fov": 45})
		out.append({"name": "%s_side%d" % [cn, i >> 2], "pos": sp + Vector3(2.3, 1.3, -0.3), "at": sp + Vector3(0, 1.05, 0), "fov": 45})
	out.append({"name": "soldiers_side", "pos": Vector3(6.5, 1.5, -12.5), "at": Vector3(0, 1.0, -11.0), "fov": 45})
	out.append({"name": "soldier_poses", "pos": Vector3(0, 2.6, -31.5), "at": Vector3(0, 0.8, -22.0), "fov": 62})
	out.append({"name": "soldier_poses_l", "pos": Vector3(-6.5, 1.8, -27.0), "at": Vector3(-6.0, 0.7, -22.0), "fov": 50})
	out.append({"name": "soldier_poses_r", "pos": Vector3(6.0, 1.8, -27.0), "at": Vector3(6.0, 0.9, -22.0), "fov": 50})
	out.append({"name": "heli_rotor_top", "pos": hover_heli.position + Vector3(-9, 9, -12), "at": hover_heli.position + Vector3(0, 0.5, 0), "fov": 50})
	out.append({"name": "heli_rotor", "pos": hover_heli.position + Vector3(-10, 3, -14), "at": hover_heli.position + Vector3(0, 0.5, 0), "fov": 50})
	out.append({"name": "jet_ab", "pos": flying_jet.position + Vector3(14, 2.5, 18), "at": flying_jet.position, "fov": 45})
	out.append({"name": "wreck", "pos": wreck.position + Vector3(-6, 3.5, -8), "at": wreck.position + Vector3(0, 1.0, 0), "fov": 50})
	# hero shots: the sun behind the camera's shoulder
	var front := -142.0
	for id in GROUND_ROW:
		var p: Vector3 = vehicles[id].position
		var k := 1.0 if id != "jeep" else 0.72
		out.append({"name": "hero_" + id, "pos": p + Vector3(-6.8, 2.3, -7.2) * k, "at": p + Vector3(0.4, 1.15 * k, 0.6), "fov": 44, "sun": front})
	out.append({"name": "hero_lineup", "pos": Vector3(-14, 9, -34), "at": Vector3(2, 1.0, 6), "fov": 52, "sun": front})
	out.append({"name": "hero_heli", "pos": hover_heli.position + Vector3(-11, 1.5, -12), "at": hover_heli.position + Vector3(0, 0.3, 0), "fov": 46, "sun": front})
	out.append({"name": "hero_scout_heli", "pos": vehicles["scout_heli"].position + Vector3(-4.5, 2.4, -7.5), "at": vehicles["scout_heli"].position + Vector3(0, 1.2, 0), "fov": 46, "sun": front})
	out.append({"name": "hero_jet", "pos": flying_jet.position + Vector3(16, 3.0, 14), "at": flying_jet.position + Vector3(0, 0, 1), "fov": 40, "sun": 38.0})
	out.append({"name": "hero_attack_jet", "pos": vehicles["attack_jet"].position + Vector3(-12, 4.5, -9), "at": vehicles["attack_jet"].position + Vector3(0, 1.4, 0), "fov": 48, "sun": front})
	out.append({"name": "hero_fighter", "pos": vehicles["fighter"].position + Vector3(-11, 3.5, -10), "at": vehicles["fighter"].position + Vector3(0, 1.6, 0), "fov": 46, "sun": front})
	out.append({"name": "hero_soldiers", "pos": Vector3(-2.0, 1.75, -16.6), "at": Vector3(0.5, 1.0, -11.0), "fov": 44, "sun": front})
	out.append({"name": "hero_wreck", "pos": wreck.position + Vector3(-7.5, 3.0, -5.5), "at": wreck.position + Vector3(0, 1.0, 0), "fov": 46, "sun": front})
	return out


func _shoot() -> void:
	var shot := _arg("shot", "/tmp/models")
	var want := _arg("views", "all").split(",")
	var all := _views()
	var list := []
	for v in all:
		if want.has("all") or want.has(v["name"]):
			list.append(v)
	for i in 30:
		await get_tree().process_frame
	var default_sun := sun.rotation
	for v in list:
		sun.rotation = Vector3(deg_to_rad(-42), deg_to_rad(v["sun"]), 0) if v.has("sun") else default_sun
		cam.fov = v["fov"]
		cam.global_position = v["pos"]
		cam.look_at(v["at"], Vector3.UP)
		for i in 6:
			await get_tree().process_frame
		RenderingServer.force_draw(false)
		var path := shot
		if not (shot.ends_with(".png") and list.size() == 1):
			path = shot.trim_suffix("/") + "/" + v["name"] + ".png"
		var img := get_viewport().get_texture().get_image()
		img.save_png(path)
		print("saved ", path)
	get_tree().quit()
