extends Node
## Things that can be blown up, in every mode (2.0.6, the owner: "some of the structures and buildings definitely
## should get blown up, like the guard towers"): the map's watchtowers, houses, barns, ruins, warehouses, hangars,
## bunkers and fuel tanks (terrain._put_building), and a city's landmarks and street props (landmarks.gd).
## (A city's crumbling buildings are city_buildings.gd's, the goats' statues and barns are goat_war.gd's.)
##
## The host works out the damage: blast() from battle.blast (explosions only, never bullets). A direct hit
## (within 1.5 m of its box) does the weapon's full "hard" damage, a near miss some. At 0 it comes down on every
## computer: event "brk" [index, fall yaw]; a friend who joins late gets "brk_all" [indexes] (no animation).
## Tall slender things (towers, a landmark with meta topple) fall over away from the blast and stay lying there;
## the rest collapse into a heap of rubble. Whatever falls stops being solid.

const GD := preload("res://scripts/data/game_data.gd")
const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB
const Props := preload("res://scripts/battle/goat_props.gd")

## Health per kind of map building (landmarks carry their own "hp" meta).
const HP := {"watchtower": 300.0, "house": 900.0, "barn": 1000.0, "ruin": 600.0, "warehouse": 1300.0,
	"hangar": 2200.0, "bunker": 2600.0, "fuel_tanks": 350.0}
const TOPPLE := ["watchtower"]
const FALL_TIME := 2.6

var battle: Node
var items: Array = []          # {node, whole, kind, hp, max, up, title, topple, box: AABB (local), fall: {}}
var _falling: Array = []       # indexes of items toppling now
static var _rubble_cache: ArrayMesh


func setup(b: Node) -> void:
	battle = b
	for e in b.terrain.breakable_props:
		_register(str(e[0]), e[1])
	if Settings.has_arg("probe"):
		print("BREAKABLES %d (%s)" % [items.size(), ", ".join(_kinds())])


func _kinds() -> PackedStringArray:
	var seen := {}
	for it in items:
		seen[it["kind"]] = int(seen.get(it["kind"], 0)) + 1
	var out := PackedStringArray()
	for k in seen:
		out.append("%s x%d" % [k, seen[k]])
	return out


func _register(kind: String, n: Node3D) -> void:
	if n == null or not is_instance_valid(n):
		return
	var whole: Node3D = n.get_node_or_null("Whole")
	if whole == null:
		# a map building (props_buildings.gd): gather its meshes under a "Whole" so they can fall together
		whole = Node3D.new()
		whole.name = "Whole"
		for c in n.get_children():
			if c is StaticBody3D:
				continue
			n.remove_child(c)
			whole.add_child(c)
		n.add_child(whole)
	var box := _local_box(n, whole)
	if box.size == Vector3.ZERO:
		return
	var hp := float(n.get_meta("hp", HP.get(kind, 1000.0)))
	items.append({"node": n, "whole": whole, "kind": kind, "hp": hp, "max": hp, "up": true,
		"title": str(n.get_meta("title", "")), "topple": n.get_meta("topple", kind in TOPPLE) == true, "box": box,
		"height": float(n.get_meta("height", box.end.y))})


## The meshes' bounds in the node's own space.
func _local_box(n: Node3D, whole: Node3D) -> AABB:
	var out := AABB()
	var first := true
	var inv := n.global_transform.affine_inverse() if n.is_inside_tree() else Transform3D.IDENTITY
	for mi in whole.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		if m.mesh == null:
			continue
		var t: Transform3D = (inv * m.global_transform) if n.is_inside_tree() else _rel(n, m)
		var bb: AABB = t * m.get_aabb()
		out = bb if first else out.merge(bb)
		first = false
	return out


func _rel(root: Node3D, n: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var x: Node = n
	while x != null and x != root:
		if x is Node3D:
			t = (x as Node3D).transform * t
		x = x.get_parent()
	return t


## An explosion (host): damage whatever stands in it.
func blast(pos: Vector3, r: float, dmg: float, owner_uid: int, wid: String) -> void:
	if not battle.host:
		return
	for i in items.size():
		var it: Dictionary = items[i]
		if not it["up"]:
			continue
		var n: Node3D = it["node"]
		if not is_instance_valid(n):
			continue
		var lp: Vector3 = n.global_transform.affine_inverse() * pos
		var bx: AABB = it["box"]
		var out := Vector3(maxf(0.0, maxf(bx.position.x - lp.x, lp.x - bx.end.x)), maxf(0.0, maxf(bx.position.y - lp.y, lp.y - bx.end.y)),
			maxf(0.0, maxf(bx.position.z - lp.z, lp.z - bx.end.z)))
		var d := out.length()
		if d > r:
			continue
		var amount := 0.0
		if d < 1.5:
			amount = GD.hard_dmg(GD.weapon(wid)) + dmg
		else:
			var f := 1.0 - d / r
			amount = dmg * f * f
		if amount <= 0.0:
			continue
		it["hp"] = float(it["hp"]) - amount
		var au = battle.units.get(owner_uid)
		var mine: bool = au != null and is_instance_valid(au) and int(au.owner_peer) == int(battle.me)
		if mine and it["title"] != "" and float(it["max"]) >= 1000.0:
			battle.hud.tip("lm_hit", "%s HIT! %d%% left. Keep shooting and it comes down!" % [it["title"], int(ceilf(100.0 * maxf(0.0, float(it["hp"])) / float(it["max"])))], 2.5, 0.0)
		if float(it["hp"]) <= 0.0:
			var c: Vector3 = n.global_position
			var yaw := atan2(c.x - pos.x, c.z - pos.z)          # fall away from the blast
			knock_down(i, yaw, false)
			battle.net_event("brk", [i, yaw])
			if au and is_instance_valid(au) and it["title"] != "" and float(it["max"]) >= 1000.0:
				battle._reward(au, "clear_building")


## Bring item i down (every computer). instant: a friend joining late (no dust, no sound, no falling).
func knock_down(i: int, yaw: float, instant: bool) -> void:
	if i < 0 or i >= items.size():
		return
	var it: Dictionary = items[i]
	if not it["up"]:
		return
	it["up"] = false
	var n: Node3D = it["node"]
	if not is_instance_valid(n):
		return
	var body := n.get_node_or_null("Body")
	if body:
		body.queue_free()
	var bx: AABB = it["box"]
	var base: Vector3 = n.global_position
	var top_h := float(it["height"])
	if it["topple"]:
		# fall over: turn about the foot of the side it falls to
		var wd := Vector3(sin(yaw), 0.0, cos(yaw))
		var ld: Vector3 = (n.global_basis.inverse() * wd)
		ld.y = 0.0
		ld = ld.normalized() if ld.length() > 0.01 else Vector3.BACK
		var half := maxf(1.0, minf(absf(bx.size.x), absf(bx.size.z)) * 0.35)
		var pivot := Vector3(bx.get_center().x, 0.0, bx.get_center().z) + ld * half
		var axis := Vector3.UP.cross(ld).normalized()
		it["fall"] = {"t": 0.0, "pivot": pivot, "axis": axis, "orig": (it["whole"] as Node3D).transform, "dir": wd, "landed": false}
		if instant:
			it["fall"]["t"] = FALL_TIME
			_pose_fall(it, 1.0)
			it["fall"]["landed"] = true
		else:
			_falling.append(i)
	else:
		(it["whole"] as Node3D).visible = false
	_show_rubble(n, it)
	if instant:
		return
	var c := base + Vector3(0, minf(top_h * 0.3, 12.0), 0)
	var big := clampf(maxf(bx.size.x, bx.size.z) / 12.0, 0.6, 4.0)
	if battle.fx:
		battle.fx.explosion(c, Vector3.UP, 2.0 * big, "he", "concrete")
		if battle.fx.has_method("shockwave"):
			battle.fx.shockwave(base + Vector3(0, 0.5, 0), 8.0 * big, "dirt")
		if it["kind"] == "fuel_tanks" and battle.fx.has_method("wreck_fire"):
			battle.fx.explosion(c, Vector3.UP, 6.0, "he")
			battle.fx.wreck_fire(base + Vector3(0, 1.5, 0), 3.0, 90.0)
	Sfx.play3d("rock_smash" if Sfx.names().has("rock_smash") else "explosion_big", base, 4.0 + big)
	if it["kind"] == "fuel_tanks":
		Sfx.play3d("explosion_big", base, 8.0)
	battle.shake_at(base, 2.0 + big)
	if it["title"] != "" and float(it["max"]) >= 1000.0:
		battle.hud.message("%s %s!" % [it["title"], "IS FALLING" if it["topple"] else "COMES CRASHING DOWN"], 3.0)
	if battle.cine:
		battle.cine_event.emit("collapse", base, base, null, null)


func _show_rubble(n: Node3D, it: Dictionary) -> void:
	var rb: Node3D = n.get_node_or_null("Rubble")
	if rb:
		rb.visible = true
		return
	var bx: AABB = it["box"]
	var mi := MeshInstance3D.new()
	mi.name = "Rubble"
	mi.mesh = _rubble_mesh()
	var kinds: PackedStringArray = mi.mesh.get_meta("kinds", PackedStringArray())
	for s in kinds.size():
		mi.set_surface_override_material(s, K.for_kind(kinds[s], "grey", -1, "ground"))
	var sx := clampf(absf(bx.size.x) / 10.0, 0.3, 5.0)
	var sz := clampf(absf(bx.size.z) / 10.0, 0.3, 5.0)
	mi.scale = Vector3(sx, clampf(float(it["height"]) / 25.0, 0.3, 1.6), sz)
	mi.position = Vector3(bx.get_center().x, 0.0, bx.get_center().z)
	n.add_child(mi)


## A heap of broken blocks and planks 10 m across (scaled to each footprint).
func _rubble_mesh() -> ArrayMesh:
	if _rubble_cache:
		return _rubble_cache
	var b := MB.new()
	b.dirt = 0.7
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for k in 26:
		var c := Color(0.45, 0.42, 0.38) * rng.randf_range(0.6, 1.1)
		if k % 5 == 0:
			c = Color(0.35, 0.25, 0.17)
		b.raw(c, 0.95)
		var a := rng.randf() * TAU
		var d := sqrt(rng.randf()) * 4.6
		var s := Vector3(rng.randf_range(0.8, 3.2), rng.randf_range(0.4, 1.6), rng.randf_range(0.8, 2.6))
		var y := s.y * 0.4 + (4.6 - d) * 0.35
		b.push_at(Vector3(cos(a) * d, y, sin(a) * d), Basis(Vector3(rng.randf(), rng.randf(), rng.randf()).normalized(), rng.randf_range(-0.6, 0.6)))
		b.bbox(Vector3.ZERO, s, 0.1)
		b.pop()
	_rubble_cache = b.commit("rubble")
	return _rubble_cache


func _pose_fall(it: Dictionary, f: float) -> void:
	var fl: Dictionary = it["fall"]
	var ang := f * f * deg_to_rad(88.0)
	var piv: Vector3 = fl["pivot"]
	var t := Transform3D(Basis.IDENTITY, piv) * Transform3D(Basis(fl["axis"], ang), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -piv)
	(it["whole"] as Node3D).transform = t * (fl["orig"] as Transform3D)


var _test_t := 0.0
var _test_i := 0
func _process(dt: float) -> void:
	_spin_wheels(dt)
	# --break-test=S: from S seconds in, a bomb lands on one building after another (host), every 0.7 s
	if Settings.has_arg("break-test") and battle.host and _test_i < items.size():
		_test_t += dt
		if _test_t > float(Settings.arg("break-test", "10")):
			_test_t -= 0.7
			var it: Dictionary = items[_test_i]
			var n: Node3D = it["node"]
			var bx: AABB = it["box"]
			var c: Vector3 = n.global_transform * (bx.get_center() + Vector3(bx.size.x * 0.5 + 1.0, 0, 0))
			c.y = n.global_position.y + 2.0
			battle.blast(c, 12.0, float(it["max"]) + 3000.0, -1, "bombs", 1, null, true)
			print("BREAKTEST %d %s %s up=%s" % [_test_i, it["kind"], it["title"], str(it["up"])])
			_test_i += 1
	if _falling.is_empty():
		return
	for i in _falling.duplicate():
		var it: Dictionary = items[i]
		var fl: Dictionary = it["fall"]
		var n: Node3D = it["node"]
		if not is_instance_valid(n):
			_falling.erase(i)
			continue
		fl["t"] = float(fl["t"]) + dt
		var f := clampf(float(fl["t"]) / FALL_TIME, 0.0, 1.0)
		_pose_fall(it, f)
		if f >= 1.0 and not fl["landed"]:
			fl["landed"] = true
			_falling.erase(i)
			# the top hits the ground: dust all along where it lies
			var h := float(it["height"])
			var dir: Vector3 = fl["dir"]
			for k in range(1, 5):
				var p: Vector3 = n.global_position + dir * h * float(k) / 4.0
				p.y = battle.terrain.height_at(p.x, p.z) + 1.0
				if battle.fx:
					battle.fx.impact(p, Vector3.UP, "concrete", 3.0 + h / 20.0)
					if battle.fx.has_method("shockwave") and k == 4:
						battle.fx.shockwave(p, 6.0 + h / 8.0, "dirt")
			var tip_p: Vector3 = n.global_position + dir * h
			Sfx.play3d("rock_smash" if Sfx.names().has("rock_smash") else "explosion_big", tip_p, 6.0)
			battle.shake_at(tip_p, 3.0 + h / 25.0)


## Big wheels keep turning, slowly (a child "Spin" turns about its own Z), until they come down.
var _wheels: Array = []
var _wheels_found := false
func _spin_wheels(dt: float) -> void:
	if not _wheels_found:
		_wheels_found = true
		for it in items:
			var s: Node3D = (it["whole"] as Node3D).find_child("Spin", true, false)
			if s:
				_wheels.append([s, it])
	for w in _wheels:
		if (w[1] as Dictionary)["up"] and is_instance_valid(w[0]):
			(w[0] as Node3D).rotate_object_local(Vector3.FORWARD, dt * 0.05)


## Indexes of everything that is down (for a friend joining late).
func down_list() -> PackedInt32Array:
	var out := PackedInt32Array()
	for i in items.size():
		if not items[i]["up"]:
			out.append(i)
	return out


func probe_line() -> String:
	var down := 0
	for it in items:
		if not it["up"]:
			down += 1
	return "BREAK items=%d down=%d" % [items.size(), down]
