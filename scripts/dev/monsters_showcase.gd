extends Node3D
## Dev showcase for models_monster.gd: every monster that has a model file, on a field, cycling through its moves.
##   godot --path . res://scenes/dev/monsters_showcase.tscn -- [--monster=ape] [--action=throw]
##       --monster=ID: only that monster, the camera on it; --action=NAME: loop that action (else cycle everything)
##       --screenshot=path.png --shot-delay=S --quit-after-shot   one screenshot after S seconds
##       --shots=<folder> [--views=a,b,...]   a batch of posed screenshots (see _views()), then quit
##       --perf   triangles, build time and animate() cost per monster, then quit
##   godot --headless --path . res://scenes/dev/monsters_showcase.tscn -- --check
##       builds every monster, runs every action, walking, flying, resting, rising, rage, hurt and death through
##       animate(), checks node names, Hit_ metas and events; exit code 0 = pass, 1 = fail.

const MonsterModels := preload("res://scripts/battle/models_monster.gd")

const SPOT := {"ape": Vector3(-240, 0, 0), "lizard": Vector3(-120, 0, 0), "worm": Vector3(0, 0, 0), "moth": Vector3(120, 0, 0), "golem": Vector3(240, 0, 0), "billy": Vector3(360, 0, 0)}
const ACTIONS := {"ape": ["swat", "pound", "throw", "leap", "roar"], "lizard": ["breath", "tail", "stomp", "roar"],
	"worm": ["slam", "spit", "roar"], "moth": ["gust", "dust", "dive", "roar"], "golem": ["slam", "throw", "quake", "roar"],
	"billy": ["swat", "pound", "throw", "leap", "roar"]}
const WALK := {"ape": 6.0, "lizard": 4.5, "worm": 0.0, "moth": 3.0, "golem": 3.5, "billy": 5.0}
const RUN := {"ape": 10.0, "lizard": 7.5, "worm": 0.0, "moth": 0.0, "golem": 5.0, "billy": 9.0}
const HEIGHT := {"ape": 18.0, "lizard": 30.0, "worm": 24.0, "moth": 8.0, "golem": 22.0, "billy": 20.0}
const NEED := {"ape": ["CamTarget", "Mouth", "HandR", "Boulder"], "lizard": ["CamTarget", "Mouth"], "worm": ["CamTarget", "Mouth"],
	"moth": ["CamTarget", "Mouth"], "golem": ["CamTarget", "Mouth", "HandR", "Boulder"],
	"billy": ["CamTarget", "Mouth", "HandR", "Boulder"]}

var cam: Camera3D
var sun: DirectionalLight3D
var mons := {}            # id -> {"m": Node3D, "seq": Array, "i": int, "t": float, "st": Dictionary}
var only := ""
var loop_action := ""
var clock := 0.0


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
	get_window().unfocusable = true
	_environment()
	only = _arg("monster")
	loop_action = _arg("action")
	for id: String in MonsterModels.IDS:
		if only != "" and id != only:
			continue
		if not MonsterModels.has_model(id):
			print("no model yet: ", id)
			continue
		var m := MonsterModels.build(id)
		m.position = SPOT[id] if only == "" else Vector3.ZERO
		add_child(m)
		mons[id] = {"m": m, "seq": _cycle(id), "i": 0, "t": 0.0, "st": {}, "base": m.position}
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 4000
	add_child(cam)
	cam.current = true
	_frame_camera()
	if _arg("perf") != "":
		_perf.call_deferred()
	elif _arg("shots") != "":
		_shots.call_deferred()
	elif _arg("screenshot") != "":
		get_tree().create_timer(float(_arg("shot-delay", "6")), true).timeout.connect(func() -> void:
			get_viewport().get_texture().get_image().save_png(_arg("screenshot"))
			print("saved ", _arg("screenshot"))
			if _arg("quit-after-shot") != "":
				get_tree().quit())


func _frame_camera() -> void:
	if mons.is_empty():
		cam.position = Vector3(0, 30, 120)
		cam.look_at(Vector3.ZERO)
		return
	if mons.size() == 1:
		var id: String = mons.keys()[0]
		var h: float = HEIGHT[id]
		cam.position = Vector3(-h * 1.6, h * 0.7, -h * 2.4)
		cam.look_at(Vector3(0, h * 0.5, 0))
	else:
		cam.position = Vector3(0, 70, -330)
		cam.look_at(Vector3(0, 15, 0))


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
	env.ssao_enabled = true
	env.ssao_radius = 3.0
	env.ssao_intensity = 1.4
	env.glow_enabled = true
	env.glow_intensity = 0.35
	env.glow_hdr_threshold = 1.2
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.75, 0.8)
	env.fog_density = 0.0005
	env.fog_aerial_perspective = 0.5
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-42), deg_to_rad(-150), 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.96, 0.9)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 600.0
	add_child(sun)
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(3000, 3000)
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
	float a = n(wp.xz * 0.05) * 0.6 + n(wp.xz * 0.4) * 0.3 + n(wp.xz * 3.0) * 0.1;
	vec3 grass = mix(vec3(0.10, 0.14, 0.05), vec3(0.2, 0.22, 0.09), a);
	vec3 dirt = vec3(0.22, 0.18, 0.13) * (0.8 + 0.4 * n(wp.xz * 1.5));
	float m = smoothstep(0.5, 0.62, n(wp.xz * 0.02 + 3.0) * 0.7 + n(wp.xz * 0.2) * 0.3);
	ALBEDO = mix(grass, dirt, m);
	ROUGHNESS = 0.95;
}
"""
	gm.shader = gs
	ground.material_override = gm
	add_child(ground)


# ---------------------------------------------------------------- the moves each monster cycles through
## [label, st, seconds]. An action's seconds = its length.
func _cycle(id: String) -> Array:
	var seq := []
	var acts: Array = ACTIONS[id]
	if loop_action != "":
		acts = [loop_action]
		seq.append(["idle", {}, 1.5])
		if id == "moth" and loop_action != "roar":
			seq = [["fly", {"air": true, "flap": 1.0}, 1.5]]
		if id == "worm":
			seq = [["up", {"rise": 1.0}, 1.0]]
		for a: String in acts:
			seq.append(_act(id, a))
		return seq
	match id:
		"worm":
			seq.append(["rise", {"rise": -1.0}, 4.0])
			seq.append(["idle", {}, 3.0])
			for a: String in acts:
				seq.append(_act(id, a))
			seq.append(["dig", {"rise": -2.0}, 4.0])
			seq.append(["under", {"rise": 0.0}, 2.0])
		"moth":
			seq.append(["rest", {"rest": true}, 6.0])
			seq.append(["walk", {"speed": 3.0}, 3.0])
			seq.append(["fly", {"air": true, "flap": 1.0}, 5.0])
			for a: String in ["gust", "dust", "dive"]:
				var s := _act(id, a)
				(s[1] as Dictionary)["air"] = true
				seq.append(s)
			seq.append(["fly", {"air": true, "flap": 0.6}, 3.0])
			seq.append(_act(id, "roar"))
		_:
			seq.append(["idle", {}, 3.0])
			seq.append(["walk", {"speed": WALK[id]}, 5.0])
			if RUN[id] > 0.0:
				seq.append(["run", {"speed": RUN[id]}, 4.0])
			seq.append(["idle", {}, 1.5])
			for a: String in acts:
				seq.append(_act(id, a))
				seq.append(["idle", {}, 1.0])
	return seq


func _act(id: String, a: String) -> Array:
	var w: float = MonsterModels.DEF_WIND.get(a, 1.0)
	var hold: float = MonsterModels.DEF_TIME.get(a, 0.0)
	if a == "dust":
		hold = 3.0
	var L := w + hold + MonsterModels.RECOVER + (0.6 if a == "roar" else 0.0)
	if a == "leap":
		L = w + 1.4 + 1.2
	return [a, {"action": a, "wind": w, "length": L, "time": hold}, L]


## The st for a step of the cycle at time t into it.
func _st(id: String, step: Array, t: float) -> Dictionary:
	var st: Dictionary = (step[1] as Dictionary).duplicate()
	if st.has("action"):
		st["t"] = t
		if st["action"] == "leap":
			var w: float = st["wind"]
			st["air"] = t >= w and t < w + 1.4
	if id == "worm":
		var r := float(st.get("rise", 1.0))
		if r == -1.0:
			r = clampf(t / float(step[2]), 0.0, 1.0)
		elif r == -2.0:
			r = clampf(1.0 - t / float(step[2]), 0.0, 1.0)
		st["rise"] = r
	return st


func _process(delta: float) -> void:
	if _arg("shots") != "" or _arg("perf") != "":
		return
	clock += delta
	for id: String in mons:
		var d: Dictionary = mons[id]
		var seq: Array = d["seq"]
		d["t"] = float(d["t"]) + delta
		var step: Array = seq[d["i"]]
		if float(d["t"]) > float(step[2]):
			d["t"] = 0.0
			d["i"] = (int(d["i"]) + 1) % seq.size()
			step = seq[d["i"]]
		var st := _st(id, step, d["t"])
		var m: Node3D = d["m"]
		if id == "moth":
			var fly := bool(st.get("air", false))
			var base: Vector3 = d["base"]
			var target := base + Vector3(0, 28.0 if fly else 0.0, 0)
			m.position = m.position.move_toward(target, delta * 9.0)
			st["air"] = m.position.y > base.y + 0.3 or fly
		if id in ["ape", "billy"] and st.get("action", "") == "leap":
			var w: float = st["wind"]
			var u := clampf((float(d["t"]) - w) / 1.4, 0.0, 1.0)
			var base: Vector3 = d["base"]
			m.position = base + Vector3(0, 30.0 * u * (1.0 - u) * 4.0 * 0.5, 0)
		st["look"] = cam.global_position
		MonsterModels.animate(m, st, delta)


# ---------------------------------------------------------------- headless check
func _check() -> void:
	var fails := 0
	var checked := 0
	print("---- monster check ----")
	for id: String in MonsterModels.IDS:
		if not MonsterModels.has_model(id):
			print("SKIP %-7s no model file yet (the game uses its placeholder shapes)" % id)
			continue
		checked += 1
		var errs: Array[String] = []
		var notes: Array[String] = []
		var t0 := Time.get_ticks_usec()
		var m := MonsterModels.build(id)
		var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
		t0 = Time.get_ticks_usec()
		var m2 := MonsterModels.build(id)
		var copy_ms := (Time.get_ticks_usec() - t0) / 1000.0
		m2.free()
		if m == null:
			print("FAIL %s: build() returned null" % id)
			fails += 1
			continue
		add_child(m)
		for need: String in NEED[id]:
			var n := m.get_node_or_null(need)
			if n == null:
				errs.append("no " + need)
			elif need == "Boulder" and not n is MeshInstance3D:
				errs.append("Boulder is not a MeshInstance3D")
			elif need != "Boulder" and not n is Marker3D:
				errs.append(need + " is not a Marker3D")
		var hits: Array[Node3D] = []
		var weak := 0
		for c in m.find_children("Hit_*", "", true, false):
			var h := c as Node3D
			hits.append(h)
			for k: String in ["r", "h", "weak"]:
				if not h.has_meta(k):
					errs.append("%s has no meta %s" % [h.name, k])
			if h.has_meta("r") and float(h.get_meta("r")) <= 0.0:
				errs.append("%s r <= 0" % h.name)
			if h.has_meta("h") and float(h.get_meta("h")) != 0.0 and float(h.get_meta("h")) < 2.0 * float(h.get_meta("r")):
				errs.append("%s h < 2r" % h.name)
			if h.has_meta("weak") and bool(h.get_meta("weak")):
				weak += 1
		if hits.size() < 6 or hits.size() > 14:
			errs.append("%d hitboxes (want 6-14)" % hits.size())
		if weak == 0:
			errs.append("no weak hitbox")
		var tris := MonsterModels.triangle_count(m)
		if tris < 15000 or tris > 65000:
			notes.append("triangles %d outside 20k-60k" % tris)
		# the scripted run
		var seq := _check_seq(id)
		var anim_us := 0
		var calls := 0
		var rest_pos := {}
		for h in hits:
			rest_pos[h.name] = h.global_position
		for step: Array in seq:
			var label: String = step[0]
			var dur: float = step[2]
			var got := {}
			var t := 0.0
			var vis_ok := true
			var boulder_seen := false
			var boulder_after := false
			var dt := 1.0 / 30.0
			while t < dur:
				var st := _check_st(id, step, t)
				var a0 := Time.get_ticks_usec()
				var ev := MonsterModels.animate(m, st, dt)
				anim_us += Time.get_ticks_usec() - a0
				calls += 1
				for e: String in ev:
					got[e] = int(got.get(e, 0)) + 1
				if id == "worm" and st.has("rise"):
					if float(st["rise"]) <= 0.0 and m.get_node("Skeleton").visible:
						vis_ok = false
				var bd := m.get_node_or_null("Boulder") as Node3D
				if bd and st.has("action") and st["action"] == "throw":
					var w: float = st["wind"]
					if t > 0.35 * w and t < w - 0.05 and bd.visible:
						boulder_seen = true
					if t > w + 0.1 and bd.visible:
						boulder_after = true
				t += dt
			for h in hits:
				if not h.global_transform.origin.is_finite() or not h.global_transform.basis.x.is_finite():
					errs.append("%s not finite after %s" % [h.name, label])
					break
			var want: Dictionary = step[3]
			for e: String in want:
				var n := int(got.get(e, 0))
				var w2: Array = want[e]
				if n < int(w2[0]) or n > int(w2[1]):
					errs.append("%s: %d '%s' events (want %d-%d)" % [label, n, e, w2[0], w2[1]])
			if not vis_ok:
				errs.append("%s: worm visible at rise 0" % label)
			if label == "throw":
				if not boulder_seen:
					errs.append("throw: boulder not shown during the wind-up")
				if boulder_after:
					errs.append("throw: boulder still shown after release")
			notes.append("%s %s" % [label, _evs(got)])
		var moved := 0
		for h in hits:
			if h.global_position.distance_to(rest_pos[h.name]) > 0.5:
				moved += 1
		if moved < hits.size() / 2:
			errs.append("only %d of %d hitboxes followed the animation" % [moved, hits.size()])
		# weak spot placement, at idle
		var m3 := MonsterModels.build(id)
		add_child(m3)
		for pose_name: String in ["idle", "roar"]:
			var tt := 0.0
			while tt < (2.0 if pose_name == "idle" else 2.9):
				var st := {"rise": 1.0, "rest": id == "moth"}
				if pose_name == "roar":
					st.merge({"action": "roar", "t": tt, "wind": 2.2, "length": 4.6})
				MonsterModels.animate(m3, st, 1.0 / 30.0)
				tt += 1.0 / 30.0
			var wk := _weak_check(id, m3)
			if wk != "":
				if pose_name == "idle":
					notes.append("weak spot at idle: " + wk)
				else:
					errs.append("weak spot while roaring: " + wk)
		m3.free()
		var names := []
		for h in hits:
			names.append("%s(r%.1f h%.1f%s)" % [str(h.name).substr(4), float(h.get_meta("r")), float(h.get_meta("h")), " WEAK" if h.get_meta("weak") else ""])
		print("%s %-7s %6d tris  build %.0f ms (copy %.1f ms)  animate %.0f us/frame" % ["PASS" if errs.is_empty() else "FAIL", id, tris,
			build_ms, copy_ms, float(anim_us) / maxf(calls, 1)])
		print("     hitboxes %d: %s" % [hits.size(), " ".join(names)])
		print("     events: " + " | ".join(notes))
		for e in errs:
			print("     ERROR " + e)
		fails += 0 if errs.is_empty() else 1
		m.free()
	print("---- %s (%d checked) ----" % ["ALL PASS" if fails == 0 else "%d FAILED" % fails, checked])
	get_tree().quit(0 if fails == 0 else 1)


func _evs(got: Dictionary) -> String:
	var parts := []
	for k in got:
		parts.append("%s x%d" % [k, got[k]])
	return "{" + ", ".join(parts) + "}"


## [label, st, seconds, {event: [min, max]}]
func _check_seq(id: String) -> Array:
	var seq := []
	var none := {"hit": [0, 0], "release": [0, 0]}
	match id:
		"worm":
			seq.append(["rise", {"rise": -1.0}, 4.0, none])
			seq.append(["idle", {}, 2.0, none])
		"moth":
			seq.append(["rest", {"rest": true}, 4.0, none])
			seq.append(["walk", {"speed": 3.0}, 4.0, {"step": [2, 99]}])
			seq.append(["fly", {"air": true, "flap": 1.0}, 4.0, {"step": [0, 0]}])
			seq.append(["land", {"rest": true}, 2.0, {"step": [1, 2], "land": [1, 1]}])
			seq.append(["fly2", {"air": true, "flap": 0.4}, 2.0, none])
		_:
			seq.append(["idle", {}, 3.0, {"step": [0, 0]}])
			seq.append(["walk", {"speed": WALK[id]}, 5.0, {"step": [3, 99]}])
			seq.append(["run", {"speed": RUN[id]}, 4.0, {"step": [3, 99]}])
			seq.append(["turn", {"turn": 0.5}, 3.0, none])
	for a: String in ACTIONS[id]:
		var s := _act(id, a)
		var want := {"hit": [0, 0], "release": [0, 0]}
		if a in MonsterModels.HIT_ACTS.get(id, []):
			want["hit"] = [1, 1]
		if a in MonsterModels.RELEASE_ACTS.get(id, []):
			want["release"] = [1, 1]
		if a == "leap":
			want["step"] = [1, 3]
			want["land"] = [1, 1]
		if a == "roar":
			want["roar"] = [1, 1]
		if id == "moth" and a != "roar":
			(s[1] as Dictionary)["air"] = true
		seq.append([a, s[1], s[2], want])
		# an action restarted straight away must fire again
		if a in MonsterModels.HIT_ACTS.get(id, []):
			seq.append([a + "-again", s[1], s[2], want])
	if id == "lizard":
		# the fireball: a short breath
		seq.append(["fireball", {"action": "breath", "wind": 1.0, "length": 1.8}, 1.8, none])
	seq.append(["rage", {"rage": 1.0, "speed": WALK[id]}, 2.0, none])
	seq.append(["hurt", {"hurt": -1.0}, 1.0, none])
	if id == "worm":
		seq.append(["dig", {"rise": -2.0}, 4.0, none])
		seq.append(["under", {"rise": 0.0}, 1.0, none])
		seq.append(["rise2", {"rise": -1.0}, 4.0, none])
	seq.append(["dead", {"dead": true, "dead_t": -1.0}, 4.5, {"step": [0 if id in ["worm", "moth"] else 1, 1], "hit": [0, 0]}])
	return seq


func _check_st(id: String, step: Array, t: float) -> Dictionary:
	var st := _st(id, step, t)
	if float(st.get("hurt", 99.0)) < 0.0:
		st["hurt"] = fmod(t, 0.5)
	if st.has("dead_t"):
		st["dead_t"] = t
	return st


## The weak hitbox must be the first one a shot meets from the side the HOW TO BEAT IT text says: rays from
## shooters around the monster at the weak spot. Returns errors ("" = fine).
func _weak_check(id: String, m: Node3D) -> String:
	var weak: Array[Node3D] = []
	for c in m.find_children("Hit_*", "", true, false):
		if bool(c.get_meta("weak")):
			weak.append(c)
	if weak.is_empty():
		return "no weak hitbox"
	var out := []
	for wk in weak:
		var p := wk.global_position
		var froms: Array[Vector3] = []
		match id:
			"ape", "golem", "moth", "worm", "billy":
				froms = [p + Vector3(0, 0, -80), p + Vector3(-30, -p.y + 2.0, -60), p + Vector3(25, 10, -70)]
			"lizard":
				froms = [p + Vector3(0, 40, 50), p + Vector3(30, 60, 20), p + Vector3(-20, 15, 70)]
		var names := []
		for w2 in weak:
			names.append(str(w2.name))
		for f in froms:
			var first := _first_hit(m, f, p)
			if not first in names:
				out.append("%s blocked by %s from %s" % [wk.name, first, (f - p).round()])
	return "; ".join(out)


## The first hitbox a ray from a towards b enters (marching 5 cm steps).
func _first_hit(m: Node3D, a: Vector3, b: Vector3) -> String:
	var caps := []
	for c in m.find_children("Hit_*", "", true, false):
		var n := c as Node3D
		var r := float(n.get_meta("r"))
		var h := float(n.get_meta("h"))
		var half := maxf(h * 0.5 - r, 0.0)
		var y := n.global_transform.basis.y.normalized()
		caps.append([str(n.name), n.global_position - y * half, n.global_position + y * half, r])
	var d := b - a
	var L := d.length()
	var s := 0.0
	while s <= L + 5.0:
		var q := a + d / L * s
		for cp: Array in caps:
			var p0: Vector3 = cp[1]
			var p1: Vector3 = cp[2]
			var seg := p1 - p0
			var t := clampf((q - p0).dot(seg) / maxf(seg.length_squared(), 1e-6), 0.0, 1.0)
			if q.distance_to(p0 + seg * t) <= float(cp[3]):
				return cp[0]
		s += 0.05
	return "nothing"


# ---------------------------------------------------------------- performance
func _perf() -> void:
	for id: String in MonsterModels.IDS:
		if not MonsterModels.has_model(id):
			print("PERF %-7s no model yet" % id)
			continue
		var m: Node3D = mons[id]["m"] if mons.has(id) else MonsterModels.build(id)
		var t0 := Time.get_ticks_usec()
		for i in 200:
			MonsterModels.animate(m, {"speed": WALK[id], "rise": 1.0, "air": id == "moth", "flap": 1.0}, 1.0 / 60.0)
		var us := (Time.get_ticks_usec() - t0) / 200.0
		print("PERF %-7s %6d triangles, %d draw surfaces, animate %.0f us" % [id, MonsterModels.triangle_count(m),
			(m.get_node("Skeleton/Mesh") as MeshInstance3D).mesh.get_surface_count(), us])
	get_tree().quit()


# ---------------------------------------------------------------- batch screenshots
## Each view: monster, the st to pose it with (simulated for "sim" seconds from t = 0), camera offset from the
## monster (in its own frame), the point to look at, fov.
func _views() -> Array:
	var out := []
	for id: String in mons:
		var h: float = HEIGHT[id]
		out.append({"name": id + "_front", "id": id, "st": {}, "sim": 2.0, "cam": Vector3(-h * 0.9, h * 0.55, -h * 1.5), "at": Vector3(0, h * 0.55, 0), "fov": 50})
		out.append({"name": id + "_back", "id": id, "st": {}, "sim": 2.0, "cam": Vector3(h * 1.1, h * 0.9, h * 1.3), "at": Vector3(0, h * 0.5, 0), "fov": 50})
		out.append({"name": id + "_side", "id": id, "st": {"speed": WALK[id]}, "sim": 2.3, "cam": Vector3(-h * 2.0, h * 0.4, 0.0), "at": Vector3(0, h * 0.45, 0), "fov": 50})
		out.append({"name": id + "_150m", "id": id, "st": {"speed": WALK[id]}, "sim": 2.0, "cam": Vector3(-60, 6, -140), "at": Vector3(0, h * 0.5, 0), "fov": 60})
		out.append({"name": id + "_350m", "id": id, "st": {}, "sim": 2.0, "cam": Vector3(-120, 8, -330), "at": Vector3(0, h * 0.5, 0), "fov": 60})
		for a: String in ACTIONS[id]:
			var s := _act(id, a)
			var w: float = (s[1] as Dictionary)["wind"]
			var st: Dictionary = (s[1] as Dictionary).duplicate()
			var tt := 0.85 * w
			if a == "leap":
				tt = w + 0.6
				st["air"] = true
			if a == "breath":
				tt = w + 1.0
			out.append({"name": "%s_%s" % [id, a], "id": id, "st": st, "sim": tt, "cam": Vector3(-h * 1.3, h * 0.5, -h * 1.9), "at": Vector3(0, h * 0.6, 0), "fov": 55})
		out.append({"name": id + "_dead", "id": id, "st": {"dead": true}, "sim": 3.5, "cam": Vector3(-h * 1.2, h * 0.6, -h * 1.5), "at": Vector3(0, h * 0.15, 0), "fov": 55})
	return out


func _shots() -> void:
	var dir := _arg("shots")
	DirAccess.make_dir_recursive_absolute(dir)
	var want := _arg("views", "all").split(",")
	for i in 20:
		await get_tree().process_frame
	for v: Dictionary in _views():
		var nm: String = v["name"]
		var ok := want.has("all")
		for w in want:
			if w != "" and (nm == w or (w.ends_with("*") and nm.begins_with(w.trim_suffix("*")))):
				ok = true
		if not ok:
			continue
		var id: String = v["id"]
		for k: String in mons:
			(mons[k]["m"] as Node3D).visible = k == id
		var m: Node3D = mons[id]["m"]
		var base: Vector3 = mons[id]["base"]
		m.position = base + (Vector3(0, 24, 0) if id == "moth" and bool((v["st"] as Dictionary).get("air", false)) else Vector3.ZERO)
		# replay the pose from t = 0 so the smoothing settles
		var st0: Dictionary = v["st"]
		var sim: float = v["sim"]
		var t := 0.0
		MonsterModels.animate(m, {"dead": false}, 0.1)
		while t < sim:
			var st := st0.duplicate()
			if st.has("action"):
				st["t"] = t
			if st.has("dead"):
				st["dead_t"] = t
			MonsterModels.animate(m, st, 1.0 / 30.0)
			t += 1.0 / 30.0
		var mb := m.global_transform.basis
		cam.fov = v["fov"]
		cam.global_position = m.global_position + mb * (v["cam"] as Vector3)
		cam.look_at(m.global_position + mb * (v["at"] as Vector3), Vector3.UP)
		for i in 4:
			await get_tree().process_frame
		RenderingServer.force_draw(false)
		var path := dir.trim_suffix("/") + "/" + nm + ".png"
		get_viewport().get_texture().get_image().save_png(path)
		print("saved ", path)
	get_tree().quit()
