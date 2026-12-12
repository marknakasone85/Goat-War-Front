extends RefCounted
## The 3D models of every vehicle and soldier, built in code (no files, no downloads).
##   const Models := preload("res://scripts/battle/models.gd")
##   var tank := Models.build_vehicle("mbt", 0, "woodland")       # team 0 red, 1 blue, -1 neutral
##   Models.animate_vehicle(tank, {"speed": 6.0, "turn": 0.2, "wheel_offsets": [...]}, delta)
##   var man := Models.build_soldier("assault", 1, "desert")
##   Models.animate_soldier(man, {"speed": 4.0, "move": Vector2(0, 1), "weapon": "rifle"}, delta)
##   Models.set_wrecked(tank)
## Each vehicle id is built once and kept as a PackedScene: later copies share every Mesh, and materials are
## shared per (camo, team). Node names the game uses: Turret, Turret/Gun, Muzzle1.., Wheel0.., CamTarget,
## Exhaust.., EngineFire, Rotor, TailRotor, Afterburner.., Gear (see README of the API in models_*.gd).

const GD := preload("res://scripts/data/game_data.gd")
const K := preload("res://scripts/battle/models_mats.gd")
const Ground := preload("res://scripts/battle/models_ground.gd")
const Air := preload("res://scripts/battle/models_air.gd")
const Soldier := preload("res://scripts/battle/models_soldier.gd")

const CAMOS := ["woodland", "desert", "jungle", "winter", "grey", "black"]
const MAX_STEER := 0.52          # about 30 degrees at steer = 1

static var _templates := {}


# ---------------------------------------------------------------- building
static func build_vehicle(id: String, team: int, camo: String) -> Node3D:
	if not GD.VEHICLES.has(id):
		push_warning("Models: unknown vehicle '%s', using mbt" % id)
		id = "mbt"
	var d: Dictionary = GD.VEHICLES[id]
	var key := "v|" + id
	if not _templates.has(key):
		var tree: Node3D = Ground.build(id, d) if d["kind"] == "ground" else Air.build(id, d)
		_templates[key] = _pack(tree)
	var m: Node3D = (_templates[key] as PackedScene).instantiate()
	m.name = id
	_dress(m, team, camo, "ground" if d["kind"] == "ground" else "air")
	_bind_vehicle(m, d)
	return m


static func build_soldier(class_id: String, team: int, camo: String) -> Node3D:
	if not GD.CLASSES.has(class_id):
		push_warning("Models: unknown class '%s', using assault" % class_id)
		class_id = "assault"
	var key := "s|" + class_id
	if not _templates.has(key):
		_templates[key] = _pack(Soldier.build(class_id, GD.CLASSES[class_id]))
	var m: Node3D = (_templates[key] as PackedScene).instantiate()
	m.name = class_id
	_dress(m, team, camo, "soldier")
	Soldier.bind(m, GD.CLASSES[class_id])
	return m


## Triangles drawn for a built model (every mesh instance counted).
static func triangle_count(n: Node) -> int:
	var c := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh and (n as MeshInstance3D).visible:
		c += int((n as MeshInstance3D).mesh.get_meta("tris", 0))
	for ch in n.get_children():
		c += triangle_count(ch)
	return c


static func _pack(tree: Node3D) -> PackedScene:
	_own(tree, tree)
	var ps := PackedScene.new()
	var err := ps.pack(tree)
	if err != OK:
		push_error("Models: could not pack %s (%d)" % [tree.name, err])
	tree.free()
	return ps


static func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_own(c, root)


static func _dress(n: Node, team: int, camo: String, use: String) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var kinds: PackedStringArray = mi.mesh.get_meta("kinds", PackedStringArray()) if mi.mesh else PackedStringArray()
		var shadow := false
		for i in kinds.size():
			mi.set_surface_override_material(i, K.for_kind(kinds[i], camo, team, use))
			if not kinds[i] in ["canopy", "disc", "flame"]:
				shadow = true
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_dress(c, team, camo, use)


## Look up every animated part once and keep it in the model's meta "anim" (no node searches per frame).
static func _bind_vehicle(m: Node3D, d: Dictionary) -> void:
	var a := {"kind": d["kind"], "wrecked": false}
	var wheels: Array[Node3D] = []
	var rest := PackedVector3Array()
	var i := 0
	while m.has_node("Wheel%d" % i):
		var w: Node3D = m.get_node("Wheel%d" % i)
		wheels.append(w)
		rest.append(w.position)
		i += 1
	var sk := m.get_node_or_null("Body") as Skeleton3D
	a["sk"] = sk
	var wb := PackedInt32Array()
	for k in wheels.size():
		wb.append(sk.find_bone("Wheel%d" % k) if sk else -1)
	a["wheels"] = wheels
	a["wb"] = wb
	a["rest"] = rest
	a["wheel_r"] = float(d.get("wheel_r", 0.5))
	a["tracked"] = bool(d.get("tracked", false))
	a["wheel_angle"] = 0.0
	a["angle_l"] = 0.0
	a["angle_r"] = 0.0
	# axles front to back, for steering
	var zs: Array = []
	for p in rest:
		if not zs.has(snappedf(p.z, 0.01)):
			zs.append(snappedf(p.z, 0.01))
	zs.sort()
	var axle := PackedInt32Array()
	for p in rest:
		axle.append(zs.find(snappedf(p.z, 0.01)))
	a["axle"] = axle
	a["steer_axles"] = int(d.get("steer_axles", 1))
	a["half_w"] = absf(rest[0].x) if rest.size() > 0 else 1.0
	if m.has_node("TrackL"):
		a["track_l"] = m.get_node("TrackL")
		a["track_r"] = m.get_node("TrackR")
		a["link"] = float((m.get_node("TrackL") as MeshInstance3D).mesh.get_meta("link", 0.165))
		a["scroll_l"] = 0.0
		a["scroll_r"] = 0.0
		a["sprl"] = [sk.find_bone("SprocketL"), sk.find_bone("SprocketR"), sk.find_bone("IdlerL"), sk.find_bone("IdlerR")]
		a["spra"] = [0.0, 0.0, 0.0, 0.0]
		var left: Array[int] = []
		var right: Array[int] = []
		for k in rest.size():
			if rest[k].x < 0.0:
				left.append(k)
			else:
				right.append(k)
		left.sort_custom(func(p: int, q: int) -> bool: return rest[p].z < rest[q].z)
		right.sort_custom(func(p: int, q: int) -> bool: return rest[p].z < rest[q].z)
		a["side_l"] = left
		a["side_r"] = right
	if m.has_node("Turret/Radar"):
		a["radar"] = m.get_node("Turret/Radar")
	for rn in ["Rotor", "TailRotor"]:
		if m.has_node(rn):
			var r: Node3D = m.get_node(rn)
			a[rn] = [r, r.get_node("Blades"), r.get_node("Disc"), r.get_node("Broken")]
	var burners: Array[GeometryInstance3D] = []
	for c in m.get_children():
		if c.name.begins_with("Afterburner"):
			burners.append(c)
	a["burners"] = burners
	a["gear"] = m.get_node_or_null("Gear")
	m.set_meta("anim", a)


# ---------------------------------------------------------------- animation
## st: speed (m/s, + forward), turn (yaw rate rad/s, + = left), steer (-1..1, + = right), wheel_offsets (m, + up),
## steer_axles, rotor (0..1), throttle (0..1), afterburner (0..1), gear (bool). Missing keys = sensible defaults.
static func animate_vehicle(model: Node3D, st: Dictionary, delta: float) -> void:
	if model == null:
		return
	var a: Dictionary = model.get_meta("anim", {})
	if a.is_empty() or a["wrecked"]:
		return
	var speed := float(st.get("speed", 0.0))
	var turn := float(st.get("turn", 0.0))
	var offs: Array = st.get("wheel_offsets", [])
	var wheels: Array[Node3D] = a["wheels"]
	var n := wheels.size()
	if n > 0:
		var sk: Skeleton3D = a["sk"]
		var wb: PackedInt32Array = a["wb"]
		var rest: PackedVector3Array = a["rest"]
		var wr: float = a["wheel_r"]
		if a["tracked"]:
			var hw: float = a["half_w"]
			var vl := speed - turn * hw
			var vr := speed + turn * hw
			var rv := maxf(wr - 0.07, 0.1)
			a["angle_l"] = wrapf(a["angle_l"] - vl / rv * delta, -PI, PI)
			a["angle_r"] = wrapf(a["angle_r"] - vr / rv * delta, -PI, PI)
			var ql := Quaternion(Vector3.RIGHT, a["angle_l"])
			var qr := Quaternion(Vector3.RIGHT, a["angle_r"])
			for i in n:
				var o := float(offs[i]) if i < offs.size() else 0.0
				var p := rest[i] + Vector3(0, o, 0)
				wheels[i].position = p
				sk.set_bone_pose_position(wb[i], p)
				sk.set_bone_pose_rotation(wb[i], ql if rest[i].x < 0.0 else qr)
			var link: float = a["link"]
			a["scroll_l"] = fmod(a["scroll_l"] + vl * delta / link, 4096.0)
			a["scroll_r"] = fmod(a["scroll_r"] + vr * delta / link, 4096.0)
			_track(a["track_l"], a["scroll_l"], a["side_l"], offs)
			_track(a["track_r"], a["scroll_r"], a["side_r"], offs)
			var bones: Array = a["sprl"]
			var ang: Array = a["spra"]
			var radius := [0.29, 0.29, 0.25, 0.25]
			for k in 4:
				ang[k] = wrapf(ang[k] - (vl if k % 2 == 0 else vr) / radius[k] * delta, -PI, PI)
				sk.set_bone_pose_rotation(bones[k], Quaternion(Vector3.RIGHT, ang[k]))
		else:
			a["wheel_angle"] = wrapf(a["wheel_angle"] - speed / wr * delta, -PI, PI)
			var spin := Quaternion(Vector3.RIGHT, a["wheel_angle"])
			var steer := clampf(float(st.get("steer", 0.0)), -1.0, 1.0) * MAX_STEER
			var axle: PackedInt32Array = a["axle"]
			var n_steer := int(st.get("steer_axles", a["steer_axles"]))
			for i in n:
				var o := float(offs[i]) if i < offs.size() else 0.0
				var p := rest[i] + Vector3(0, o, 0)
				var s := 0.0
				if axle[i] < n_steer:
					s = -steer * (1.0 - 0.45 * axle[i])         # the second axle turns less
				wheels[i].position = p
				wheels[i].rotation = Vector3(0.0, s, 0.0)
				sk.set_bone_pose_position(wb[i], p)
				sk.set_bone_pose_rotation(wb[i], Quaternion(Vector3.UP, s) * spin)
	if a.has("radar"):
		var r: Node3D = a["radar"]
		r.rotation.y = wrapf(r.rotation.y + TAU * 0.9 * delta, -PI, PI)
	if a.has("Rotor"):
		var rot := clampf(float(st.get("rotor", 1.0)), 0.0, 1.0)
		var fade := 1.0 - smoothstep(0.45, 0.85, rot)
		var al := smoothstep(0.3, 0.8, rot)
		var rates := {"Rotor": 3.1, "TailRotor": 7.0}
		for rn: String in rates:
			if not a.has(rn):
				continue
			var parts: Array = a[rn]
			var node: Node3D = parts[0]
			var blades: GeometryInstance3D = parts[1]
			var disc: GeometryInstance3D = parts[2]
			if rn == "Rotor":
				node.rotation.y = wrapf(node.rotation.y + rot * TAU * rates[rn] * delta, -PI, PI)
			else:
				node.rotation.x = wrapf(node.rotation.x + rot * TAU * rates[rn] * delta, -PI, PI)
			blades.set_instance_shader_parameter("fade", fade)
			blades.visible = fade > 0.01
			disc.set_instance_shader_parameter("alpha", al)
			disc.visible = al > 0.01
	var burners: Array[GeometryInstance3D] = a["burners"]
	if burners.size() > 0:
		var thr := clampf(float(st.get("throttle", 0.5)), 0.0, 1.0)
		var ab := clampf(float(st.get("afterburner", 0.0)), 0.0, 1.0)
		for f in burners:
			f.set_instance_shader_parameter("power", thr)
			f.set_instance_shader_parameter("burner", ab)
			f.scale = Vector3(1.0, 1.0, 0.35 + thr * 0.25 + ab * 1.2)
			f.visible = thr > 0.02 or ab > 0.02
	var gear: Node3D = a["gear"]
	if gear:
		gear.visible = bool(st.get("gear", true))


static func _track(mi: GeometryInstance3D, scroll: float, side: Array, offs: Array) -> void:
	mi.set_instance_shader_parameter("scroll", scroll)
	var v := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for k in mini(side.size(), 8):
		var i: int = side[k]
		v[k] = float(offs[i]) if i < offs.size() else 0.0
	mi.set_instance_shader_parameter("offs_a", Vector4(v[0], v[1], v[2], v[3]))
	mi.set_instance_shader_parameter("offs_b", Vector4(v[4], v[5], v[6], v[7]))


static func animate_soldier(model: Node3D, st: Dictionary, delta: float) -> void:
	if model != null:
		Soldier.animate(model, st, delta)


# ---------------------------------------------------------------- wrecks
## Burnt-out look: every surface charred, glass and canopies gone, rotor blades broken, tyres burnt flat.
static func set_wrecked(model: Node3D) -> void:
	if model == null:
		return
	var a: Dictionary = model.get_meta("anim", {})
	a["wrecked"] = true
	model.set_meta("anim", a)
	_char(model)
	for rn in ["Rotor", "TailRotor"]:
		if a.has(rn):
			var parts: Array = a[rn]
			(parts[1] as Node3D).visible = false
			(parts[2] as Node3D).visible = false
			(parts[3] as Node3D).visible = true
	for f: Node3D in a.get("burners", []):
		f.visible = false
	var sk: Skeleton3D = a.get("sk")
	if sk and not a.get("tracked", true):
		for b in (a["wb"] as PackedInt32Array):
			sk.set_bone_pose_scale(b, Vector3(0.94, 0.88, 0.88))


static func _char(n: Node) -> void:
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var kinds: PackedStringArray = mi.mesh.get_meta("kinds", PackedStringArray()) if mi.mesh else PackedStringArray()
		var keep := false
		for i in kinds.size():
			match kinds[i]:
				"canopy", "glass", "disc", "flame", "visor":
					mi.set_surface_override_material(i, K.simple("hidden"))
				_:
					mi.set_surface_override_material(i, K.simple("char_skin" if kinds[i].ends_with("_skin") else "char"))
					keep = true
		if not keep:
			mi.visible = false
	for c in n.get_children():
		_char(c)
