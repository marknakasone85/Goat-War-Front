extends Node3D
## Where ammo comes from, besides your base and the flags (or liberated sectors) your team holds:
## - AMMO CARRIERS: your team's armoured cars and infantry fighting vehicles carry ammo; stand (or park) next to
##   one (CARRIER_R) and it refills you.
## - AIRDROPS: press G (action "airdrop") and a crate comes down by parachute in front of you a few seconds later
##   (one per person every DROP_COOLDOWN s). On the ground it glows green and refills everyone on your team next
##   to it (DROP_R) for DROP_LIFE s.
## The host runs the rules (battle.in_resupply asks source_for()); friends get "drop" events and draw the crates.
## The HUD asks nearest_refill() to point you to the closest place to reload.

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB

const CARRIERS := ["apc", "ifv"]
const CARRIER_R := 14.0
const DROP_R := 11.0
const DROP_COOLDOWN := 90.0
const DROP_LIFE := 120.0
const DROP_HEIGHT := 160.0
const FALL_SPEED := 9.0
const MAX_DROPS := 24

var battle: Node
var drops := {}                  # id -> {team, pos (landing), y, node, landed_t}
var _next := 1
var _cool := {}                  # peer id -> game clock when they may call the next drop
static var _meshes := []


func setup(b: Node) -> void:
	battle = b
	name = "Resupply"


# ---------------------------------------------------------------- rules (host)
## Where a unit is being refilled right now ("" = nowhere besides the base and flags).
func source_for(u: Node) -> String:
	var p: Vector3 = u.global_position
	if u.air:
		return ""
	for id in drops:
		var d: Dictionary = drops[id]
		if int(d["team"]) == int(u.team) and float(d["landed_t"]) >= 0.0 and (d["pos"] as Vector3).distance_to(p) < DROP_R:
			return "the airdrop"
	for c in battle.units_near(p, CARRIER_R):
		if c != u and c.alive and c.is_vehicle and int(c.team) == int(u.team) and str(c.kind) in CARRIERS:
			return "the " + str(c.data.get("name", "armoured car")).to_lower()
	return ""


## Seconds before this person can call another airdrop (0 = ready). Host: the player's own clock; friends ask
## their own copy (cool_left_local), which the host keeps in step with "drop_cool" events.
func cool_left(pid: int) -> float:
	return maxf(0.0, float(_cool.get(pid, -999.0)) - float(battle.clock))


## Someone pressed G (host). Returns "" or why not.
func request_drop(pid: int) -> String:
	if not battle.players.has(pid) or drops.size() >= MAX_DROPS:
		return "No airdrop right now."
	var u = battle.units.get(int(battle.players[pid]["uid"]))
	if u == null or not is_instance_valid(u) or not u.alive:
		return ""
	if u.air:
		return "Land first: airdrops are for units on the ground."
	var left := cool_left(pid)
	if left > 0.0:
		return "The next airdrop is ready in %d s." % int(ceilf(left))
	var fwd: Vector3 = -u.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
	var at: Vector3 = u.global_position + fwd * 14.0
	if battle.terrain.water_depth(at.x, at.z) > 0.3:
		at = u.global_position
	at = battle.terrain.ground_point(at.x, at.z)
	_cool[pid] = float(battle.clock) + DROP_COOLDOWN
	var id := _next
	_next += 1
	_add(id, int(u.team), at)
	battle.net_event("drop", [id, int(u.team), at])
	if pid != int(battle.me) and battle.online:
		battle.tell_drop_cool(pid, DROP_COOLDOWN)
	if battle.radio:
		battle.radio.say("HQ", "Ammo drop on its way! Look for the green smoke.", -1, 3, "", 0.0, 0.6)
	return ""


## The best place for a unit to reload: [position, label] (label "" = nothing found). Bases and held flags,
## ammo carriers, landed airdrops.
func nearest_refill(u: Node) -> Array:
	var p: Vector3 = u.global_position
	var team := int(u.team)
	var best: Array = [battle.terrain.bases[team], "BASE"]
	var bd: float = p.distance_to(battle.terrain.bases[team])
	if u.is_vehicle and str(u.data["kind"]) == "jet":
		return best
	for i in range(battle.flag_owner.size()):
		if int(battle.flag_owner[i]) == team:
			var f: Vector3 = battle.terrain.flags[i]
			var d := p.distance_to(f)
			if d < bd:
				bd = d
				best = [f, "AMMO (sector)" if battle.goat_war else "AMMO (flag %s)" % "ABCDE"[i]]
	if not u.air:
		for id in drops:
			var dr: Dictionary = drops[id]
			if int(dr["team"]) == team and float(dr["landed_t"]) >= 0.0:
				var d2 := p.distance_to(dr["pos"])
				if d2 < bd:
					bd = d2
					best = [dr["pos"], "AMMO DROP"]
		for uid in battle.units:
			var c = battle.units[uid]
			if c != u and is_instance_valid(c) and c.alive and c.is_vehicle and int(c.team) == team and str(c.kind) in CARRIERS:
				var d3: float = p.distance_to(c.global_position)
				if d3 < bd:
					bd = d3
					best = [c.global_position, "AMMO CARRIER"]
	return best


# ---------------------------------------------------------------- what everybody sees
func on_drop_event(args: Array) -> void:
	if args.size() == 3 and typeof(args[0]) == TYPE_INT and typeof(args[1]) == TYPE_INT and typeof(args[2]) == TYPE_VECTOR3 \
			and (args[2] as Vector3).is_finite() and not drops.has(int(args[0])) and drops.size() < MAX_DROPS:
		_add(int(args[0]), clampi(int(args[1]), 0, 1), args[2])


func _add(id: int, team: int, at: Vector3) -> void:
	var n := _crate()
	n.position = at + Vector3(0, DROP_HEIGHT, 0)
	add_child(n)
	drops[id] = {"team": team, "pos": at, "node": n, "landed_t": -1.0}
	Sfx.play3d("jet_flyby", at + Vector3(0, DROP_HEIGHT + 60.0, 0), -6.0)


func _process(dt: float) -> void:
	if battle == null:
		return
	var gone := []
	var t := Time.get_ticks_msec() / 1000.0
	for id in drops:
		var d: Dictionary = drops[id]
		var n: Node3D = d["node"]
		if float(d["landed_t"]) < 0.0:
			var ground: float = (d["pos"] as Vector3).y
			n.position.y = maxf(ground, n.position.y - FALL_SPEED * dt)
			n.rotation.y += dt * 0.4
			n.get_node("Chute").rotation.z = 0.08 * sin(t * 1.7)
			if n.position.y <= ground + 0.01:
				d["landed_t"] = 0.0
				n.get_node("Chute").visible = false
				if Settings.has_arg("probe"):
					print("DROP landed at %s" % str((d["pos"] as Vector3).snapped(Vector3.ONE)))
				Sfx.play3d("debris", d["pos"])
				if battle.fx and battle.fx.has_method("explosion"):
					battle.fx.explosion(d["pos"], Vector3.UP, 0.4, "he", "dirt")
		else:
			d["landed_t"] = float(d["landed_t"]) + dt
			var beam: Node3D = n.get_node("Beam")
			beam.scale.y = 1.0 + 0.08 * sin(t * 3.0)
			if float(d["landed_t"]) > DROP_LIFE:
				gone.append(id)
	for id in gone:
		(drops[id]["node"] as Node3D).queue_free()
		drops.erase(id)


## A crate under a parachute, and a glowing green beam (it shows from far away once it's down).
static func _crate() -> Node3D:
	if _meshes.is_empty():
		var b := MB.new()
		b.raw(Color(0.24, 0.29, 0.17), 0.85)
		b.bbox(Vector3(0, 0.55, 0), Vector3(1.6, 1.1, 1.1), 0.05)
		b.raw(Color(0.9, 0.9, 0.85), 0.8)
		for z: float in [-0.56, 0.56]:
			b.box(Vector3(0, 0.55, z), Vector3(1.0, 0.18, 0.01))
		b.raw(Color(0.15, 0.15, 0.13), 0.7)
		for x: float in [-0.7, 0.7]:
			b.box(Vector3(x, 0.55, 0), Vector3(0.06, 1.12, 1.12))
		var crate := b.commit("crate")
		var c := MB.new()
		c.raw(Color(0.85, 0.85, 0.8), 0.9)
		c.lathe_on(Vector3(0, 9.0, 0), Vector3.UP, PackedVector2Array([Vector2(0.0, 2.2), Vector2(2.6, 1.2), Vector2(3.6, 0.0), Vector2(3.5, -0.2), Vector2(2.4, 0.95), Vector2(0.0, 1.95)]), 16)
		c.raw(Color(0.3, 0.3, 0.28), 0.8)
		for i in 8:
			var a := TAU * i / 8.0
			c.cyl(Vector3(0, 1.1, 0), Vector3(cos(a) * 3.5, 9.0, sin(a) * 3.5), 0.015, 3)
		var chute := c.commit("chute")
		var g := MB.new()
		g.raw(Color(0.4, 1.0, 0.45), 0.2, 0.0, 0.28)
		g.cyl(Vector3(0, 1.2, 0), Vector3(0, 45.0, 0), 0.12, 8, false, 0.03)
		var beam := g.commit("beam")
		_meshes = [crate, chute, beam]
	var root := Node3D.new()
	root.name = "AmmoDrop"
	for i in 3:
		var mi := K.mesh_node(root, ["Crate", "Chute", "Beam"][i], _meshes[i])
		var kinds: PackedStringArray = (_meshes[i] as Mesh).get_meta("kinds", PackedStringArray())
		for k in kinds.size():
			mi.set_surface_override_material(k, K.for_kind(kinds[k], "woodland", -1, "ground"))
		if i == 2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var light := OmniLight3D.new()
	light.light_color = Color(0.4, 1.0, 0.45)
	light.light_energy = 1.4
	light.omni_range = 12.0
	light.position = Vector3(0, 2.0, 0)
	root.add_child(light)
	return root
