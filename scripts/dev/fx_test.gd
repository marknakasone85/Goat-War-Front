extends Node3D
## Test bench for the visual effects (scripts/battle/effects.gd). Builds a small world (ground with grass, dirt,
## mud, sand and snow, a pond, sun and sky, a box "tank"), fires the effects of one case and saves screenshots.
## Run WINDOWED (headless can't render):
##   godot --path . res://scenes/dev/fx_test.tscn -- --case=explosion --shot=/some/folder/x.png
## Cases: explosion, kinds, bomb, vehicle, water, air, impacts, sparks, muzzle, tracks, trails, wreck, vehicles,
## tracers, stress. Screenshots are saved as <shot>_<case>_<n>.png; the stress case prints frame times.

const Effects := preload("res://scripts/battle/effects.gd")

var fx: Effects
var cam: Camera3D
var sun: DirectionalLight3D
var tank: Node3D
var muzzle: Node3D
var shot_base := ""
var case_name := "explosion"
var shots: Array = []
var elapsed := 0.0
var movers: Array[Callable] = []
var gen_ms := 0.0


func _ready() -> void:
	# Other test windows may be closed by their scripts while this one runs: finish the pictures, then quit ourselves.
	get_tree().auto_accept_quit = false
	var a := _args()
	case_name = str(a.get("case", "explosion"))
	shot_base = str(a.get("shot", "/private/tmp/fx/x.png")).trim_suffix(".png")
	_build_world()
	var t0 := Time.get_ticks_usec()
	fx = Effects.new()
	fx.name = "Effects"
	add_child(fx)
	gen_ms = (Time.get_ticks_usec() - t0) / 1000.0
	print("effects ready in %.1f ms" % gen_ms)
	for i in 3:
		await get_tree().process_frame
	var fn := Callable(self, "case_" + case_name)
	if has_method("case_" + case_name):
		print("case ", case_name, " start")
		await fn.call()
		print("case ", case_name, " done after %.2f s, %d shots" % [elapsed, shots.size()])
	else:
		push_error("no case " + case_name)
	_save_all()
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		print("close request at %.2f s (ignored until the pictures are done)" % elapsed)


func _process(dt: float) -> void:
	elapsed += dt
	for m in movers:
		m.call(dt)


func _args() -> Dictionary:
	var d := {}
	for s: String in OS.get_cmdline_user_args():
		if s.begins_with("--"):
			var e := s.find("=")
			if e > 0:
				d[s.substr(2, e - 2)] = s.substr(e + 1)
			else:
				d[s.substr(2)] = "1"
	return d


func _wait(seconds: float) -> void:
	var until := elapsed + seconds
	while elapsed < until:
		await get_tree().process_frame


func _shot(tag: String = "") -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var n := shots.size() + 1
	var path := "%s_%s_%d%s.png" % [shot_base, case_name, n, ("_" + tag) if tag != "" else ""]
	shots.append([path, img])


func _save_all() -> void:
	for s in shots:
		var img: Image = s[1]
		img.save_png(s[0])
		print("saved ", s[0])


func _look(from: Vector3, at: Vector3, fov: float = 70.0) -> void:
	cam.fov = fov
	cam.look_at_from_position(from, at)


# ================================================================ the world
func _ground_h(x: float, z: float) -> float:
	var h := 0.0
	var dp := Vector2(x - 55.0, z + 40.0).length()
	h -= 2.6 * (1.0 - smoothstep(10.0, 24.0, dp))
	h += 0.15 * sin(x * 0.11) * cos(z * 0.13)
	return h


func _ground_col(x: float, z: float, n: float) -> Color:
	var c := Color(0.3, 0.37, 0.18)   # grass
	if z > 60.0 and z < 150.0 and absf(x) < 40.0:
		if x < -20.0:
			c = Color(0.88, 0.9, 0.94)          # snow
		elif x < 0.0:
			c = Color(0.25, 0.19, 0.13)         # mud
		elif x < 20.0:
			c = Color(0.3, 0.38, 0.17)          # grass
		else:
			c = Color(0.74, 0.64, 0.46)         # sand
	elif Vector2(x, z).length() < 45.0:
		c = Color(0.4, 0.33, 0.24).lerp(Color(0.3, 0.37, 0.18), smoothstep(25.0, 45.0, Vector2(x, z).length() + n * 8.0))
	var dp := Vector2(x - 55.0, z + 40.0).length()
	if dp < 26.0:
		c = c.lerp(Color(0.3, 0.27, 0.2), 1.0 - smoothstep(18.0, 26.0, dp))
	return c * (0.88 + 0.24 * n)


func _build_world() -> void:
	# sun and sky
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, -40.0, 0.0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 300.0
	add_child(sun)
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.28, 0.45, 0.72)
	sky_mat.sky_horizon_color = Color(0.68, 0.74, 0.8)
	sky_mat.ground_horizon_color = Color(0.6, 0.62, 0.62)
	sky_mat.ground_bottom_color = Color(0.25, 0.24, 0.22)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 1.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_enabled = true
	env.fog_light_color = Color(0.66, 0.72, 0.8)
	env.fog_density = 0.0009
	env.fog_aerial_perspective = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.far = 5000.0
	cam.near = 0.05
	add_child(cam)
	cam.current = true
	# ground: a grid with a pond dip, coloured by zone
	var size := 420.0
	var cells := 210
	var step := size / cells
	var noise := FastNoiseLite.new()
	noise.frequency = 0.06
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for j in cells + 1:
		for i in cells + 1:
			var x := -size * 0.5 + i * step
			var z := -size * 0.5 + 60.0 + j * step
			verts.append(Vector3(x, _ground_h(x, z), z))
			cols.append(_ground_col(x, z, noise.get_noise_2d(x, z) * 0.5 + 0.5))
			uvs.append(Vector2(x, z) / 6.0)
	for j in cells:
		for i in cells:
			var a := j * (cells + 1) + i
			idx.append_array([a, a + 1, a + cells + 1, a + 1, a + cells + 2, a + cells + 1])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var st := SurfaceTool.new()
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(am, 0)
	st.generate_normals()
	st.generate_tangents()
	var gm := st.commit()
	var gmat := StandardMaterial3D.new()
	gmat.vertex_color_use_as_albedo = true
	gmat.vertex_color_is_srgb = true
	gmat.roughness = 0.95
	var detail := NoiseTexture2D.new()
	detail.seamless = true
	detail.width = 256
	detail.height = 256
	var dn := FastNoiseLite.new()
	dn.frequency = 0.04
	detail.noise = dn
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.72, 0.72, 0.72))
	ramp.set_color(1, Color(1.1, 1.1, 1.1))
	detail.color_ramp = ramp
	gmat.albedo_texture = detail
	var nrm := NoiseTexture2D.new()
	nrm.seamless = true
	nrm.as_normal_map = true
	nrm.bump_strength = 4.0
	nrm.width = 256
	nrm.height = 256
	nrm.noise = dn
	gmat.normal_enabled = true
	gmat.normal_texture = nrm
	var ground := MeshInstance3D.new()
	ground.mesh = gm
	ground.material_override = gmat
	add_child(ground)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var cs := CollisionShape3D.new()
	cs.shape = gm.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)
	# pond
	var water := MeshInstance3D.new()
	var wp := PlaneMesh.new()
	wp.size = Vector2(56, 56)
	water.mesh = wp
	water.position = Vector3(55, -1.0, -40)
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.08, 0.2, 0.24, 0.82)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.roughness = 0.04
	wm.metallic = 0.2
	water.material_override = wm
	add_child(water)
	# box tank
	tank = Node3D.new()
	add_child(tank)
	var hull := _box(Vector3(3.4, 1.3, 6.8), Vector3(0, 1.05, 0), Color(0.29, 0.31, 0.2))
	tank.add_child(hull)
	tank.add_child(_box(Vector3(2.4, 0.8, 3.0), Vector3(0, 2.1, 0.3), Color(0.29, 0.31, 0.2)))
	var gun := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.1
	cyl.bottom_radius = 0.12
	cyl.height = 4.6
	gun.mesh = cyl
	gun.rotation_degrees = Vector3(-90, 0, 0)
	gun.position = Vector3(0, 2.1, -3.5)
	gun.material_override = _mat(Color(0.25, 0.27, 0.18))
	tank.add_child(gun)
	muzzle = Node3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = Vector3(0, 2.1, -5.85)
	tank.add_child(muzzle)
	var tb := StaticBody3D.new()
	tb.collision_layer = 2
	var tcs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(3.4, 1.3, 6.8)
	tcs.shape = bs
	tcs.position = Vector3(0, 1.05, 0)
	tb.add_child(tcs)
	tank.add_child(tb)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.65
	m.metallic = 0.25
	return m


func _box(sz: Vector3, pos: Vector3, c: Color) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = sz
	m.mesh = b
	m.position = pos
	m.material_override = _mat(c)
	return m


func _gh(x: float, z: float) -> Vector3:
	return Vector3(x, _ground_h(x, z), z)


# ================================================================ cases
func case_explosion() -> void:
	tank.position = Vector3(-14, _ground_h(-14, -6), -6)
	tank.rotation_degrees.y = 30.0
	_look(Vector3(4, 3.5, 24), Vector3(0, 4.5, 0))
	await _wait(0.5)
	var start := elapsed
	fx.explosion(_gh(0, 0), Vector3.UP, 3.0, "he")
	for tt in [0.03, 0.18, 0.33, 0.48, 0.63, 0.78, 2.0, 5.0, 10.0]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


func case_kinds() -> void:
	tank.position = Vector3(28, _ground_h(28, 0), 0)
	_look(Vector3(0, 16, 125), Vector3(5, 10, 0))
	await _wait(0.5)
	var start := elapsed
	fx.explosion(_gh(-45, 0), Vector3.UP, 1.0, "he")
	fx.explosion(_gh(-22, 5), Vector3.UP, 3.0, "he")
	fx.explosion(_gh(2, -15), Vector3.UP, 6.0, "bomb")
	fx.explosion(_gh(28, 0), Vector3.UP, 4.0, "vehicle")
	fx.explosion(Vector3(-20, 38, 10), Vector3.UP, 2.0, "air")
	fx.explosion(Vector3(55, -1.0, -38), Vector3.UP, 3.0, "water")
	for tt in [0.25, 0.8, 2.5, 6.0]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


func case_bomb() -> void:
	tank.position = Vector3(30, _ground_h(30, 10), 10)
	_look(Vector3(10, 14, 110), Vector3(0, 18, 0))
	await _wait(0.5)
	var start := elapsed
	fx.explosion(_gh(0, 0), Vector3.UP, 6.0, "bomb")
	for tt in [0.12, 0.5, 1.5, 4.0, 9.0]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


func case_vehicle() -> void:
	tank.position = _gh(0, 0)
	_look(Vector3(16, 5, 24), Vector3(0, 3, 0))
	await _wait(0.5)
	var start := elapsed
	fx.explosion(_gh(0, 0) + Vector3.UP * 1.05, Vector3.UP, 4.0, "vehicle")
	fx.wreck_fire(_gh(0, 0) + Vector3.UP * 1.05, 2.5, 60.0)
	for c in tank.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = _mat(Color(0.06, 0.055, 0.05))
	for tt in [0.1, 0.4, 1.0, 2.5, 6.0, 15.0]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


func case_water() -> void:
	_look(Vector3(55, 5, -8), Vector3(55, 4, -40))
	await _wait(0.5)
	var start := elapsed
	fx.explosion(Vector3(52, -1.0, -42), Vector3.UP, 3.0, "water")
	for i in 6:
		fx.impact(Vector3(62 + i * 0.7, -1.0, -30 - i * 0.5), Vector3.UP, "water", 0.6)
	await _wait(0.1)
	fx.impact(Vector3(64, -1.0, -36), Vector3.UP, "water", 2.5)
	for tt in [0.3, 0.9, 2.0, 4.0]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


func case_air() -> void:
	_look(Vector3(0, 2, 40), Vector3(0, 60, -60), 75.0)
	await _wait(0.5)
	var start := elapsed
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 8:
		fx.explosion(Vector3(rng.randf_range(-60, 60), rng.randf_range(60, 120), rng.randf_range(-120, -60)), Vector3.UP, 1.2, "air")
		await _wait(0.12)
	fx.explosion(Vector3(10, 80, -80), Vector3.UP, 2.5, "air")
	for tt in [1.2, 2.0, 5.0]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


const SURF := ["dirt", "mud", "grass", "sand", "snow", "rock", "concrete", "metal", "wood", "water", "soldier"]
const SURF_COL := [Color(0.4, 0.32, 0.23), Color(0.22, 0.16, 0.1), Color(0.3, 0.38, 0.17), Color(0.74, 0.64, 0.46),
	Color(0.9, 0.92, 0.96), Color(0.45, 0.44, 0.42), Color(0.62, 0.62, 0.6), Color(0.35, 0.37, 0.38), Color(0.5, 0.36, 0.22),
	Color(0.1, 0.22, 0.27), Color(0.35, 0.38, 0.28)]


func case_impacts() -> void:
	tank.visible = false
	for i in SURF.size():
		var x := -25.0 + i * 5.0
		var pad := _box(Vector3(4.6, 0.4, 12.0), Vector3(x, 0.0, -1.0), SURF_COL[i])
		add_child(pad)
	var views := [
		[Vector3(-17.5, 3.2, 10.5), Vector3(-17.5, 0.8, -1.0)],
		[Vector3(-2.5, 3.2, 10.5), Vector3(-2.5, 0.8, -1.0)],
		[Vector3(12.5, 3.2, 10.5), Vector3(12.5, 0.8, -1.0)],
		[Vector3(22.5, 2.6, 8.0), Vector3(22.5, 0.8, -1.0)]]
	_look(views[0][0], views[0][1], 50.0)
	await _wait(0.6)
	var start := elapsed
	for r in 4:
		for i in SURF.size():
			var x := -25.0 + i * 5.0 + randf_range(-0.6, 0.6)
			fx.impact(Vector3(x, 0.2, 2.5 + randf_range(-0.5, 0.5)), Vector3.UP, SURF[i], 0.6)
		await _wait(0.07)
	for i in SURF.size():
		fx.impact(Vector3(-25.0 + i * 5.0, 0.2, -4.0), Vector3.UP, SURF[i], 2.0)
	for tt in [0.36, 0.7, 1.6]:
		await _wait(start + tt - elapsed)
		for v in views.size():
			_look(views[v][0], views[v][1], 50.0)
			await _shot("%.2fs_v%d" % [tt, v])


func case_sparks() -> void:
	tank.position = Vector3.ZERO
	_look(Vector3(9, 2.4, 3), Vector3(1.7, 1.2, -0.5))
	await _wait(0.5)
	var start := elapsed
	var side := Vector3.RIGHT
	for i in 6:
		fx.impact(Vector3(1.71, randf_range(0.7, 1.5), randf_range(-2.5, 2.0)), side, "metal", 0.6)
	fx.impact(Vector3(1.71, 1.1, -1.0), side, "metal", 1.2)
	fx.impact(Vector3(1.71, 1.3, 1.2), side, "metal", 3.0)
	fx.ricochet(Vector3(1.71, 1.0, 2.5), side, Vector3(-1, -0.2, -0.6))
	fx.ricochet(Vector3(1.71, 1.4, -2.0), side, Vector3(-1, 0.1, 0.4))
	for tt in [0.03, 0.1, 0.25, 0.6]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)


func case_muzzle() -> void:
	tank.position = Vector3.ZERO
	var rifle := Node3D.new()
	add_child(rifle)
	rifle.position = Vector3(4, 1.4, -3)
	rifle.rotation_degrees.y = 20.0
	_look(Vector3(12, 3.0, -2), Vector3(0, 2.0, -8))
	await _wait(0.5)
	fx.muzzle_flash(muzzle, 3.0)
	fx.muzzle_flash(rifle, 0.5)
	await _shot("flash")
	var start := elapsed
	for tt in [0.1, 0.4, 1.0, 2.5]:
		await _wait(start + tt - elapsed)
		await _shot("%.2fs" % tt)
	# close-ups of small flashes, held for a picture
	_look(Vector3(5.5, 1.6, -1.2), Vector3(4, 1.4, -3.5), 50.0)
	await _wait(0.6)
	fx.muzzle_flash(rifle, 0.5)
	await _shot("rifle")
	fx.muzzle_flash(rifle, 1.2)
	await _shot("autocannon")


## a box vehicle driving along a curve, laying marks every metre for its two tracks/wheel rows, with spray
func _driver(x0: float, kind: String, surface: String, mud: float, speed: float, width: float, gauge: float) -> Node3D:
	var v := _box(Vector3(gauge + width, 1.6, 6.5), Vector3.ZERO, Color(0.3, 0.32, 0.22))
	add_child(v)
	var s1 := fx.spray_emitter(v) as Node3D
	var s2 := fx.spray_emitter(v) as Node3D
	s1.position = Vector3(-gauge * 0.5, -0.8, 3.0)
	s2.position = Vector3(gauge * 0.5, -0.8, 3.0)
	var ex := fx.exhaust_emitter(v) as Node3D
	ex.position = Vector3(0.6, 0.9, 3.1)
	var st := {"d": 0.0, "lastmark": 0.0}
	var path := func(d: float) -> Vector3:
		var z := 140.0 - d
		var x := x0 + 4.0 * sin(d * 0.06)
		return Vector3(x, _ground_h(x, z), z)
	movers.append(func(dt: float) -> void:
		st.d += speed * dt
		var p: Vector3 = path.call(st.d)
		var p2: Vector3 = path.call(st.d + 0.5)
		var fwd := (p2 - p).normalized()
		v.global_transform = Transform3D(Basis.looking_at(fwd, Vector3.UP), p + Vector3.UP * 0.8)
		fx.set_spray(s1, 0.85, surface)
		fx.set_spray(s2, 0.85, surface)
		fx.set_exhaust(ex, 0.6, 0.0)
		while st.d - st.lastmark >= 1.0:
			st.lastmark += 1.0
			var mp: Vector3 = path.call(st.lastmark)
			var mf: Vector3 = (path.call(st.lastmark + 0.5) - mp).normalized()
			var right := mf.cross(Vector3.UP).normalized()
			for sd: float in [-1.0, 1.0]:
				fx.track_mark(mp + right * sd * gauge * 0.5, Vector3.UP, mf, width, kind, mud, surface))
	return v


func case_tracks() -> void:
	tank.visible = false
	_driver(-30.0, "track", "snow", 0.0, 7.0, 0.7, 2.7)
	_driver(-10.0, "track", "mud", 0.9, 7.0, 0.7, 2.7)
	_driver(10.0, "tire", "grass", 0.2, 9.0, 0.38, 2.2)
	_driver(30.0, "tire", "sand", 0.0, 9.0, 0.38, 2.2)
	_look(Vector3(0, 30, 160), Vector3(0, 0, 100))
	await _wait(6.0)
	await _shot("overview")
	_look(Vector3(-4, 3.5, 142), Vector3(-10, 0, 128), 60.0)
	await _wait(0.1)
	await _shot("mud")
	_look(Vector3(-24, 3.5, 142), Vector3(-30, 0, 128), 60.0)
	await _wait(0.1)
	await _shot("snow")
	_look(Vector3(36, 3.5, 142), Vector3(30, 0, 126), 60.0)
	await _wait(0.1)
	await _shot("sand")
	_look(Vector3(16, 3.5, 142), Vector3(10, 0, 126), 60.0)
	await _wait(0.1)
	await _shot("grass")
	_look(Vector3(-2, 7, 105), Vector3(-10, 0.5, 92), 65.0)
	await _wait(0.1)
	await _shot("spray")


func case_trails() -> void:
	tank.visible = false
	_look(Vector3(0, 3, 80), Vector3(0, 45, -40), 75.0)
	await _wait(0.4)
	var specs := [
		[Vector3(-150, 20, -60), Vector3(1, 0.35, 0.1), 260.0, "missile"],
		[Vector3(150, 15, -120), Vector3(-1, 0.45, 0.15), 220.0, "missile"],
		[Vector3(-80, 1.5, 20), Vector3(0.6, 0.02, -1), 160.0, "atgm"],
		[Vector3(60, 60, -200), Vector3(-0.5, -0.12, 1), 300.0, "rocket"],
		[Vector3(-20, 90, -250), Vector3(0.2, 0.2, 1), 400.0, "missile"],
		[Vector3(90, 2, 10), Vector3(-1, 0.06, -0.8), 200.0, "atgm"]]
	var handles := []
	var nodes := []
	for sp in specs:
		var n := Node3D.new()
		add_child(n)
		n.global_position = sp[0]
		var vel: Vector3 = (sp[1] as Vector3).normalized() * float(sp[2])
		n.look_at(n.global_position + vel)
		var h := fx.attach_trail(n, sp[3])
		handles.append(h)
		nodes.append(n)
		var t0 := elapsed
		var nid := n.get_instance_id()
		movers.append(func(dt: float) -> void:
			var nn := instance_from_id(nid) as Node3D
			if nn:
				var age := elapsed - t0
				var curve := Vector3(0, sin(age * 1.3) * 25.0, cos(age * 0.9) * 20.0) * dt
				nn.global_position += vel * dt + curve)
		await _wait(0.18)
	await _wait(1.0)
	await _shot("flight")
	fx.detach_trail(handles[0])
	nodes[1].queue_free()
	await _wait(1.0)
	await _shot("after")
	_look(Vector3(-60, 22, -30), Vector3(-20, 40, -60), 60.0)
	await _wait(0.1)
	await _shot("close")
	await _wait(2.5)
	await _shot("fading")


func case_wreck() -> void:
	tank.position = Vector3.ZERO
	for c in tank.get_children():
		if c is MeshInstance3D:
			(c as MeshInstance3D).material_override = _mat(Color(0.05, 0.045, 0.04))
	fx.wreck_fire(Vector3(0, 1.2, 0), 2.5, 60.0)
	_look(Vector3(75, 10, 70), Vector3(0, 22, 0), 60.0)
	await _wait(8.0)
	await _shot("100m")
	await _wait(8.0)
	await _shot("100m_later")
	_look(Vector3(14, 4, 16), Vector3(0, 3, 0), 65.0)
	await _wait(0.1)
	await _shot("close")
	_look(Vector3(400, 30, 420), Vector3(0, 40, 0), 50.0)
	await _wait(0.1)
	await _shot("600m")


func case_vehicles() -> void:
	tank.visible = false
	var boxes := []
	for i in 3:
		var b := _box(Vector3(3.2, 1.6, 6.5), Vector3(-12 + i * 12, 1.0, 0), Color(0.3, 0.32, 0.22))
		add_child(b)
		var ex := fx.exhaust_emitter(b) as Node3D
		ex.position = Vector3(0.5, 0.9, 2.0)
		boxes.append([b, ex, [0.0, 0.6, 0.9][i]])
	movers.append(func(dt: float) -> void:
		for e in boxes:
			var b: Node3D = e[0]
			b.position.z -= 2.0 * dt
			var thr := 0.9 if fmod(elapsed, 2.0) < 0.6 else 0.15
			fx.set_exhaust(e[1], thr, e[2]))
	# boat in the pond
	var boat := _box(Vector3(2.4, 1.0, 6.0), Vector3(40, -0.7, -30), Color(0.35, 0.37, 0.33))
	add_child(boat)
	var wk := fx.wake_emitter(boat) as Node3D
	wk.position = Vector3(0, -0.3, -3.0)
	movers.append(func(dt: float) -> void:
		boat.position.x += 7.0 * dt
		boat.rotation_degrees.y = -90.0
		fx.set_wake(wk, 0.9))
	# helicopter hovering over sand, and a jet popping flares
	var heli := _box(Vector3(2.5, 2.5, 9.0), Vector3(30, 9, 100), Color(0.3, 0.32, 0.25))
	add_child(heli)
	movers.append(func(_dt: float) -> void:
		fx.rotor_wash(Vector3(heli.position.x, 0.0, heli.position.z), 0.9, "sand"))
	var jet := Node3D.new()
	add_child(jet)
	jet.position = Vector3(-200, 70, -60)
	jet.look_at(jet.position + Vector3(1, 0, 0))
	movers.append(func(dt: float) -> void:
		jet.position += Vector3(140, 0, 0) * dt)
	_look(Vector3(0, 5, 22), Vector3(0, 3, -4), 65.0)
	await _wait(1.0)
	fx.flares(jet)
	await _wait(2.5)
	await _shot("exhaust")
	_look(boat.position + Vector3(-6, 6, 12), boat.position + Vector3(-8, -1, 0), 60.0)
	await _wait(0.1)
	await _shot("wake")
	_look(Vector3(30, 6, 125), Vector3(30, 3, 100), 65.0)
	await _wait(0.1)
	await _shot("rotorwash")
	_look(Vector3(0, 40, 40), Vector3(20, 60, -60), 60.0)
	await _wait(0.1)
	await _shot("flares")


func case_tracers() -> void:
	tank.visible = false
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var q := QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = 40
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = fx.tracer_material()
	add_child(mmi)
	_look(Vector3(0, 3, 30), Vector3(0, 6, -40), 65.0)
	for i in 40:
		var p := Vector3(randf_range(-30, 30), randf_range(2, 20), randf_range(-80, 0))
		var d := Vector3(randf_range(-0.3, 0.3), randf_range(-0.1, 0.2), -1).normalized()
		var ln := randf_range(6.0, 12.0)
		var to_cam := (cam.global_position - p).normalized()
		var x := d.cross(to_cam).normalized()
		var b := Basis(x * 0.12, d * ln, d.cross(x))
		mm.set_instance_transform(i, Transform3D(b, p))
		mm.set_instance_color(i, Color(1, 1, 1, 1) if i % 3 else Color(0.4, 1.4, 0.5, 1.0))
	await _wait(0.3)
	await _shot()


func _measure(frames: int, label: String, vp: RID) -> void:
	var wall := 0.0
	var worst := 0.0
	var fx_ms := 0.0
	var fx_max := 0.0
	var emitted := 0
	var times := PackedFloat32Array()
	fx.stats()
	var last := Time.get_ticks_usec()
	for i in frames:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		var ft := (now - last) / 1000.0
		last = now
		times.append(ft)
		wall += ft
		worst = maxf(worst, ft)
		var st := fx.stats()
		fx_ms += float(st.cpu_ms)
		fx_max = maxf(fx_max, float(st.cpu_ms))
		emitted += int(st.emitted)
	times.sort()
	print("STRESS %-9s median frame %.2f ms, avg %.2f ms (%.0f fps), worst %.2f ms | effects CPU avg %.2f ms, max %.2f ms | %.0f particles emitted/frame" % [
		label, times[times.size() >> 1], wall / frames, 1000.0 * frames / wall, worst, fx_ms / frames, fx_max, float(emitted) / frames])
	if vp.is_valid() and RenderingServer.viewport_get_measured_render_time_gpu(vp) > 0.0:
		print("STRESS gpu %.2f ms" % RenderingServer.viewport_get_measured_render_time_gpu(vp))


func case_stress() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var vp := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(vp, true)
	tank.visible = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_look(Vector3(0, 35, 170), Vector3(0, 5, 0), 70.0)
	await _wait(0.3)
	await _measure(120, "baseline", vp)
	var surfaces := ["dirt", "mud", "sand", "snow", "grass", "water"]
	for i in 30:
		var v := _box(Vector3(3, 1.5, 6), Vector3.ZERO, Color(0.3, 0.32, 0.22))
		add_child(v)
		var a := fx.spray_emitter(v)
		(a as Node3D).position = Vector3(0, -0.7, 3)
		var ex := fx.exhaust_emitter(v)
		(ex as Node3D).position = Vector3(0, 0.8, 3)
		var r := rng.randf_range(20, 110)
		var ph := [rng.randf() * TAU]
		var surf: String = surfaces[i % surfaces.size()]
		var dmg := 0.9 if i % 7 == 0 else (0.6 if i % 5 == 0 else 0.0)
		movers.append(func(dt: float) -> void:
			ph[0] += dt * 8.0 / r
			var a0: float = ph[0]
			var p := Vector3(cos(a0) * r, 0.0, sin(a0) * r)
			v.position = Vector3(p.x, _ground_h(p.x, p.z) + 0.75, p.z)
			v.rotation.y = -a0
			fx.set_spray(a, 0.8, surf)
			fx.set_exhaust(ex, 0.7, dmg)
			if randf() < dt * 1.0:
				fx.track_mark(Vector3(p.x, 0, p.z), Vector3.UP, Vector3(-sin(a0), 0, cos(a0)), 0.7, "track", 0.5))
	for i in 20:
		var n := Node3D.new()
		add_child(n)
		var kind: String = ["missile", "atgm", "rocket"][i % 3]
		var start := Vector3(rng.randf_range(-200, 200), rng.randf_range(5, 80), rng.randf_range(-250, 50))
		var vel := Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.1, 0.4), rng.randf_range(-1, 1)).normalized() * rng.randf_range(150, 300)
		n.position = start
		fx.attach_trail(n, kind)
		movers.append(func(dt: float) -> void:
			n.position += vel * dt
			if n.position.length() > 400.0:
				n.position = start)
	movers.append(func(dt: float) -> void:
		for j in rng.randi_range(0, 2):
			var p := Vector3(rng.randf_range(-100, 100), 0, rng.randf_range(-100, 60))
			p.y = _ground_h(p.x, p.z)
			fx.impact(p, Vector3.UP, ["dirt", "metal", "sand", "concrete"][j % 4], 0.6)
		if randf() < dt * 6.0:
			fx.muzzle_flash(muzzle, 1.2))
	await _wait(1.0)
	await _measure(120, "emitters", vp)
	for i in 30:
		var p := Vector3(rng.randf_range(-110, 110), 0, rng.randf_range(-120, 60))
		p.y = _ground_h(p.x, p.z)
		var kinds := ["he", "he", "he", "air", "vehicle", "bomb"]
		var kd: String = kinds[i % kinds.size()]
		if kd == "air":
			p.y += rng.randf_range(40, 90)
		fx.explosion(p, Vector3.UP, [1.0, 3.0, 3.0, 2.0, 4.0, 6.0][i % 6], kd)
		await get_tree().process_frame
	for i in 4:
		fx.wreck_fire(_gh(rng.randf_range(-80, 80), rng.randf_range(-80, 40)) + Vector3.UP, 2.5, 60.0)
	await _measure(60, "all-in", vp)
	await _shot("stress")
	await _measure(180, "settled", vp)
	print("STRESS live ", fx.stats())
	if _args().has("breakdown"):
		var pools: Array = fx.get("_em")
		var names := ["smoke", "trails", "fire", "sparks", "bits", "debris"]
		for i in pools.size():
			(pools[i] as GPUParticles3D).visible = false
			await _measure(90, "no " + names[i], vp)
			(pools[i] as GPUParticles3D).visible = true
		for pi in [0, 1]:
			(pools[pi] as GPUParticles3D).draw_order = GPUParticles3D.DRAW_ORDER_INDEX
		await _measure(90, "no sort", vp)
		for pi in [0, 1]:
			(pools[pi] as GPUParticles3D).draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
		for d in fx.get_children():
			if d is Decal:
				(d as Decal).visible = false
		await _measure(90, "no decals", vp)
		for c in fx.get_children():
			if c is GPUParticles3D:
				(c as GPUParticles3D).visible = false
		await _measure(90, "no fx", vp)
	print("STRESS draw calls %d  primitives %d  video mem %.0f MB" % [
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0])
	print("STRESS viewport ", get_viewport().get_visible_rect().size, " window ", DisplayServer.window_get_size(),
		" screen scale ", DisplayServer.screen_get_scale())


func case_textures() -> void:
	var Gen := preload("res://scripts/battle/effects_gen.gd")
	for k in ["smoke", "fire", "flash", "track_albedo", "track_normal", "tire_albedo", "tire_normal", "scorch_albedo",
			"scorch_normal", "hole_albedo", "hole_normal"]:
		var img := Gen.tex(k).get_image()
		img.clear_mipmaps()
		if k == "smoke":
			# show density and normals side by side
			var a := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGB8)
			for y in img.get_height():
				for x in img.get_width():
					var c := img.get_pixel(x, y)
					a.set_pixel(x, y, Color(c.a, c.a, c.a))
			a.save_png("%s_tex_smoke_density.png" % shot_base)
		img.save_png("%s_tex_%s.png" % [shot_base, k])
	print("textures saved")


func case_missile() -> void:
	tank.visible = false
	var m := Node3D.new()
	add_child(m)
	m.position = Vector3(-60, 6, -10)
	var body := _box(Vector3(0.16, 0.16, 1.6), Vector3.ZERO, Color(0.8, 0.8, 0.78))
	m.add_child(body)
	var vel := Vector3(70, 1.5, 0)
	m.look_at(m.position + vel)
	fx.attach_trail(m, "missile")
	var a := Node3D.new()
	add_child(a)
	a.position = Vector3(-50, 2, 8)
	var abody := _box(Vector3(0.12, 0.12, 1.0), Vector3.ZERO, Color(0.4, 0.42, 0.35))
	a.add_child(abody)
	var avel := Vector3(45, 0.3, -3)
	a.look_at(a.position + avel)
	fx.attach_trail(a, "atgm")
	movers.append(func(dt: float) -> void:
		m.position += vel * dt
		a.position += avel * dt)
	_look(Vector3(0, 4, 22), Vector3(0, 4, -5), 60.0)
	await _wait(0.9)
	await _shot("pass")
	await _wait(0.5)
	await _shot("trail")
	_look(m.position + Vector3(-4, 1.0, 3), m.position, 50.0)
	await _shot("flame")
