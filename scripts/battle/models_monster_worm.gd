extends RefCounted
## The Burrower, the giant sand worm (models_monster.gd loads this file; see its header for the API).
## A worm as long as a train: ~57 m of body in the model, about 27 m of it standing out of the ground, ~8 m thick,
## curving forward at the top. Sandy armour rings (a sawtooth radius along the body, dark grooves, rust bands),
## dorsal plates and spikes, a paler belly, a big round head with a flared collar, and a round mouth: a bowl with
## a ring of ivory teeth on eight lip bones (they flare out to open the mouth) and a GLOWING orange throat
## (Hit_Mouth, the weak spot, reachable from the front and above when it's up).
## Skeleton (rest = a straight column, +Y = the way the body goes, the dorsal plates on +Z, the belly on -Z):
##   Root > S0 (y = -30) > S1 ... S18 (y = 24, 3 m apart) > Head (y = 27) > Lip0..Lip7 (on the rim, radius 4)
## The pose is a curve: pitch of the body as a function of the distance v from where it leaves the ground
## (0 = straight up, + = leaning forward towards -Z), integrated bone by bone. Pose = Dictionary of floats:
##   adv (extra metres of body above the ground), u0 / lc (where the bend starts / how long it is), th (pitch of the
##   front end), lean (lean of the base: - = rearing back), hx (extra head pitch), open (mouth 0..1), heat, flare,
##   sink (metres down), wa / ya (idle undulation: pitch / sway), jit (head shake).
## Actions (t = seconds since start, w = wind): slam (rears back to 0.7 w, crashes its head down ~30 m ahead at w =
## "hit", lies there a moment, rises again), spit (rears up with the mouth opening, thrusts forward at w = "release"),
## roar (rears up and back, mouth wide, shakes). rise 0..1 sinks the body into the hole (hidden at 0); dead: jerks
## up, crashes forward ("step"), then sinks over ~3 s.

const M := preload("res://scripts/battle/models_monster.gd")

const SEG := 3.0
const NB := 19                  # spine bones S0..S18
const SY0 := -30.0              # y of S0 at rest
const HEAD := 20                # bone index of the head
const LIP0 := 21                # first lip bone
const NLIP := 8
const RIM_Y := 6.9
const RIM_R := 4.0
const RING_LEN := 1.5
const DET_Y0 := -24.0           # the detailed (ringed) part of the body starts here
const SINK_ALL := 48.0

const SAND := Color(0.73, 0.54, 0.31)
const SAND_LT := Color(0.84, 0.68, 0.43)
const BELLY := Color(0.88, 0.75, 0.52)
const GROOVE := Color(0.4, 0.26, 0.15)
const RUST := Color(0.74, 0.4, 0.2)
const IVORY := Color(0.94, 0.89, 0.76)
const THROAT := Color(1.0, 0.5, 0.1)


static func _bones() -> Array:
	var spec := [["Root", -1, Vector3.ZERO], ["S0", 0, Vector3(0, SY0, 0)]]
	for k in range(1, NB):
		spec.append(["S%d" % k, k, Vector3(0, SEG, 0)])
	spec.append(["Head", NB, Vector3(0, SEG, 0)])
	for i in NLIP:
		var ph := TAU * i / NLIP
		spec.append(["Lip%d" % i, HEAD, Vector3(RIM_R * cos(ph), RIM_Y, RIM_R * sin(ph))])
	return M.bones(spec)


static func _body_r(y: float) -> float:
	return lerpf(4.35, 3.85, smoothstep(-5.0, 26.0, y))


## Radius multiplier along one armour ring (phi 0..1): a sharp step down at the end, like telescoped plates.
static func _ridge(phi: float) -> float:
	return 0.925 + 0.075 * smoothstep(0.0, 0.4, phi) + 0.022 * sin(PI * phi)


static func _paint(_f: float, p: Vector3, o: Vector3) -> Color:
	var yy := p.y - DET_Y0
	var phi := fposmod(yy, RING_LEN) / RING_LEN
	var idx := int(floor(yy / RING_LEN))
	var sh := 0.9 + 0.2 * M.h3(Vector3(float(idx), 3.0, 1.0))
	var c := SAND.lerp(SAND_LT, smoothstep(0.1, 0.9, 0.5 + 0.5 * o.z)).darkened(1.0 - sh)
	if posmod(idx, 4) == 0:
		c = c.lerp(RUST, 0.38)
	c = c.lerp(GROOVE, (1.0 - smoothstep(0.0, 0.22, phi)) * 0.8)
	return c.lerp(BELLY, smoothstep(0.12, 0.62, -o.z))


static func _mask(_f: float, p: Vector3, _o: Vector3) -> Vector2:
	var phi := fposmod(p.y - DET_Y0, RING_LEN) / RING_LEN
	return Vector2(smoothstep(0.0, 0.15, phi) * (1.0 - smoothstep(0.2, 0.5, phi)) * 0.9, 0.0)


## A flat plate: centre c, along = its long axis, scale (tangent half, thickness half, length half).
static func _flat(b: M.SB, c: Vector3, along: Vector3, tang: Vector3, sc: Vector3, segs := 7, rings := 4) -> void:
	var w := along.normalized()
	var t := (tang - w * tang.dot(w)).normalized()
	var n := w.cross(t)
	M.blob(b, c, sc, Basis(t, n, w), segs, rings)


static func build_tree() -> Node3D:
	var root := Node3D.new()
	root.name = "worm"
	var bones := _bones()
	var g := M.gpos(bones)
	var bi := M.bidx(bones)
	var b := M.SB.new()
	b.skinned = true
	b.dirt = 0.0
	# ---- the body: one smooth tube through every ring, skinned along the spine
	var cpts := PackedVector3Array()
	var own := PackedInt32Array()
	for k in NB:
		cpts.append(g["S%d" % k])
		own.append(bi["S%d" % k])
	cpts.append(g["Head"])
	own.append(HEAD)
	var path := PackedVector3Array()
	var rad := PackedVector3Array()
	var ys := PackedFloat32Array([-30.0, -27.0])
	var y := DET_Y0
	while y <= 27.6 + 1e-4:
		ys.append(y)
		y += 0.3
	for yy in ys:
		path.append(Vector3(0, yy, 0))
		var phi := fposmod(yy - DET_Y0, RING_LEN) / RING_LEN
		var r := _body_r(yy) * (_ridge(phi) if yy >= DET_Y0 - 0.01 else 0.93)
		rad.append(Vector3(r, r * 0.95, r * 1.04))
	b.use("plate")
	b.paint(1.0, 0.86)
	var tb := M.tube(b, path, rad, Vector3.FORWARD, 32, 1, 2.0, [cpts, own], 1.5, 0.0, 0.0,
		func(f: float, p: Vector3, o: Vector3) -> Color: return _paint(f, p, o),
		func(f: float, p: Vector3, o: Vector3) -> Vector2: return _mask(f, p, o))
	# ---- dorsal plates and spikes on every armour ring
	var rings: Array = tb["rings"]
	var cents: PackedVector3Array = tb["cent"]
	var ws: Array = tb["w"]
	for ri in rings.size():
		if ri < 2 or (ri - 2) % 5 != 2:
			continue
		var ring: PackedVector3Array = rings[ri]
		var cen := cents[ri]
		var jn := ring.size()
		b.fixed = ws[ri]
		var idx := (ri - 2) / 5
		b.use("plate")
		b.m1 = 0.7
		for j in range(0, jn, 3):
			var p := ring[j]
			var nn := (p - cen).normalized()
			if nn.z < -0.3:
				continue
			var tang := Vector3.UP.cross(nn).normalized()
			var hv := M.h3(Vector3(float(idx), float(j), 5.0))
			b.col = SAND_LT.lerp(RUST, 0.15 + 0.35 * hv).lerp(SAND, 0.2)
			var s := 0.85 + 0.3 * hv
			M.blob(b, p + nn * 0.12, Vector3(0.78 * s, 0.24, 0.62), Basis(tang, nn, -Vector3.UP), 6, 4)
		# the spike along the back
		var top := cen + Vector3(0, 0, _body_r(cen.y) * 1.04)
		b.col = RUST.lerp(SAND, 0.25)
		M.cone(b, top - Vector3(0, 0.3, 0.1), top + Vector3(0, 0.3, 1.05 + 0.3 * M.h3(Vector3(float(idx), 1.0, 2.0))), 0.5, 5)
		b.m1 = 0.0
	b.m1 = 0.0
	# ---- the head
	var H: Vector3 = g["Head"]
	b.rigid(HEAD)
	b.use("plate")
	b.paint(1.0, 0.82)
	var hull := PackedVector2Array([Vector2(0, -5.6), Vector2(3.6, -5.4), Vector2(4.3, -4.4), Vector2(4.75, -2.5), Vector2(5.05, 0.0),
		Vector2(5.05, 2.0), Vector2(4.85, 4.0), Vector2(4.65, 5.6), Vector2(4.5, 6.6), Vector2(4.2, 7.1), Vector2(3.8, 7.15), Vector2(3.6, 6.95)])
	var mats := []
	for i in hull.size() - 1:
		var cc := RUST.lerp(SAND, smoothstep(0.0, 5.0, float(i))).lerp(SAND_LT, smoothstep(6.0, 10.0, float(i)))
		mats.append([cc, Color(0.85, 0.0, 0.0, 0.0)])
	b.push_at(H)
	b.m1 = 0.25
	b.lathe(hull, 40, true, 50.0, mats)
	b.m1 = 0.0
	b.pop()
	# the inside of the mouth: a dark bowl that glows with the mouth heat (m2 = 1)
	b.use("skin")
	b.raw(Color(0.4, 0.14, 0.08), 0.6)
	b.m2 = 1.0
	b.push_at(H)
	b.lathe(PackedVector2Array([Vector2(0, 1.0), Vector2(1.8, 1.3), Vector2(3.0, 2.6), Vector2(3.5, 4.5), Vector2(3.6, RIM_Y), Vector2(4.0, RIM_Y),
		Vector2(4.0, 0.5), Vector2(0, 0.5)]), 32, true, 60.0)
	b.pop()
	b.m2 = 0.0
	# the glowing throat: a dome in the bowl (the weak spot)
	b.use("glow")
	b.raw(THROAT, 0.4)
	b.m1 = 0.35
	b.push_at(H)
	b.lathe(PackedVector2Array([Vector2(2.9, 2.3), Vector2(3.05, 3.2), Vector2(2.7, 4.1), Vector2(1.9, 4.7), Vector2(0.9, 5.0), Vector2(0, 5.1)]), 32, true, 80.0)
	b.pop()
	b.m1 = 0.0
	# eyes: amber and a little stern, not scary
	b.use("horn")
	for sx: float in [-1.0, 1.0]:
		b.raw(Color(0.36, 0.26, 0.15), 0.5)
		M.blob(b, H + Vector3(sx * 3.75, 2.9, 3.1), Vector3(1.0, 0.55, 0.95), Basis(Vector3.BACK, sx * 0.5), 12, 6)
		b.raw(Color(1.0, 0.72, 0.18), 0.15, 0.0, 0.14)
		M.blob(b, H + Vector3(sx * 3.95, 2.75, 3.2), Vector3(0.55, 0.5, 0.5), Basis.IDENTITY, 10, 5)
		b.raw(Color(0.04, 0.03, 0.02), 0.2)
		M.blob(b, H + Vector3(sx * 4.2, 2.65, 3.45), Vector3(0.2, 0.28, 0.2), Basis.IDENTITY, 6, 4)
	# the collar: big armoured fins flaring back from behind the head
	b.use("plate")
	b.paint(1.0, 0.85)
	b.rigid(HEAD)
	for i in 10:
		var ph := TAU * (float(i) + 0.5) / 10.0
		var rd := Vector3(cos(ph), 0.0, sin(ph))
		var dirv := (rd * 0.55 + Vector3(0, -0.84, 0)).normalized()
		var base := H + rd * 4.55 + Vector3(0, -2.2, 0)
		b.col = SAND.lerp(RUST, 0.25 + 0.2 * float(i % 2))
		b.m1 = 0.5
		_flat(b, base + dirv * 2.9, dirv, rd.cross(Vector3.UP), Vector3(1.3, 0.33, 3.2), 8, 5)
		b.col = SAND_LT
		_flat(b, base + dirv * 0.8 + rd * 0.15, dirv, rd.cross(Vector3.UP), Vector3(1.05, 0.36, 1.2), 6, 4)
	b.m1 = 0.0
	# the lip bones: petals (plates flaring out of the rim) and the teeth
	for i in NLIP:
		var lb := LIP0 + i
		var ph := TAU * i / NLIP
		var rd := Vector3(cos(ph), 0.0, sin(ph))
		var tg := Vector3.UP.cross(rd)
		b.rigid(lb)
		b.use("plate")
		b.col = SAND_LT.lerp(RUST, 0.2)
		b.m1 = 0.6
		var rim := H + Vector3(0, RIM_Y, 0) + rd * RIM_R
		var wdir := (rd * 0.42 + Vector3.UP * 0.9).normalized()
		_flat(b, rim + wdir * 1.35 + rd * 0.35, wdir, tg, Vector3(0.8, 0.3, 1.5), 8, 5)
		b.m1 = 0.0
		b.use("horn")
		b.raw(IVORY, 0.38)
		for sgn: float in [-1.0, 1.0]:
			var ph2 := ph + sgn * TAU / NLIP * 0.25
			var rd2 := Vector3(cos(ph2), 0.0, sin(ph2))
			var tb0 := H + Vector3(0, RIM_Y - 0.15, 0) + rd2 * 3.45
			var tip := tb0 + Vector3(0, 1.9, 0) - rd2 * 0.95
			M.cone(b, tb0, tip, 0.8, 6)
	var sk := M.skin_mesh(root, "worm", b, bones)
	sk.name = "Skeleton"
	# ---- the game's nodes
	M.mark(root, "CamTarget", HEAD, H, H + Vector3(0, 1.5, 0))
	M.mark(root, "Mouth", HEAD, H, H + Vector3(0, RIM_Y + 0.6, 0), Basis(Vector3.RIGHT, PI / 2.0))
	for e: Array in [["Base", 11, 3.0, 4.4], ["Low", 13, 9.0, 4.4], ["Mid", 15, 15.0, 4.3], ["High", 17, 21.0, 4.2]]:
		var bn := "S%d" % int(e[1])
		var yc: float = e[2]
		M.hit(root, str(e[0]), bi[bn], g[bn], Vector3(0, yc - 3.0, 0), Vector3(0, yc + 3.0, 0), float(e[3]))
	M.hit(root, "Neck", HEAD, H, H + Vector3(0, -3.2, 0), H + Vector3(0, 0.5, 0), 4.6)
	M.hit(root, "Head", HEAD, H, H + Vector3(0, 0.2, 0), H + Vector3(0, 0.2, 0), 4.3)
	M.hit(root, "Mouth", HEAD, H, H + Vector3(0, 4.9, 0), H + Vector3(0, 4.9, 0), 3.4, true)
	return root


static func bind(a: Dictionary) -> void:
	a["jt"] = 0.0
	a["wasdead"] = false


# ================================================================= poses
static func _idle(c: Dictionary) -> Dictionary:
	var clock: float = c["clock"]
	var sp := clampf(absf(float(c["speed"])) / 15.0, 0.0, 1.0)
	return {"adv": 0.0, "u0": 10.0, "lc": 15.0, "th": 1.5, "lean": 0.0, "hx": 0.12, "open": 0.14 + 0.07 * sin(clock * 1.3),
		"heat": 0.0, "flare": 0.0, "sink": 0.0, "wa": 0.03 + 0.04 * sp, "ya": 0.035 + 0.05 * sp, "jit": 0.0}


static func _action(_a: Dictionary, c: Dictionary, P0: Dictionary) -> Dictionary:
	var act: String = c["act"]
	var t: float = c["t"]
	var w: float = c["wind"]
	var L: float = c["len"]
	match act:
		"slam":
			var rear := M.over(P0, {"lean": -0.3, "u0": 8.0, "lc": 20.0, "th": 0.5, "hx": -0.15, "open": 0.75, "heat": 0.5, "adv": 1.0, "wa": 0.0, "ya": 0.0})
			var crash := M.over(P0, {"adv": 14.0, "u0": 0.0, "lc": 26.0, "th": 2.2, "lean": 0.0, "hx": 0.0, "open": 0.35, "heat": 0.6, "flare": 0.5, "wa": 0.0, "ya": 0.0})
			var bounce := M.over(crash, {"adv": 13.2, "th": 2.1, "hx": 0.05})
			return M.keys([[0.0, P0], [0.7 * w, rear], [w, crash, 1], [w + 0.18, bounce, 2], [w + 0.4, crash], [maxf(L - 0.9, w + 0.5), crash], [L, P0]], t)
		"spit":
			var rear := M.over(P0, {"lean": -0.22, "u0": 8.0, "lc": 18.0, "th": 0.85, "hx": -0.1, "open": 0.7, "heat": 0.6, "flare": 0.3, "wa": 0.0, "ya": 0.0})
			var peak := M.over(rear, {"th": 0.75, "open": 0.9, "heat": 1.0, "flare": 0.6, "lean": -0.28})
			var thrust := M.over(P0, {"lean": -0.02, "u0": 9.0, "lc": 14.0, "th": 1.65, "hx": 0.22, "open": 1.0, "heat": 1.0, "flare": 0.9, "adv": 2.0, "wa": 0.0, "ya": 0.0})
			return M.keys([[0.0, P0], [0.6 * w, rear], [0.92 * w, peak], [w, thrust, 1], [w + 0.35, thrust, 2], [L, P0]], t)
		"roar":
			var up := M.over(P0, {"lean": -0.12, "u0": 10.0, "lc": 16.0, "th": 1.2, "open": 0.35, "heat": 0.3, "wa": 0.0, "ya": 0.0})
			var roar := M.over(P0, {"lean": -0.26, "u0": 9.0, "lc": 18.0, "th": 0.95, "hx": -0.2, "open": 1.0, "heat": 1.0, "flare": 0.9, "wa": 0.0, "ya": 0.0, "adv": 1.5})
			var P := M.keys([[0.0, P0], [0.5, up], [w - 0.15, up], [w + 0.25, roar, 2], [L - 0.6, roar], [L, P0]], t)
			if t > w and t < L - 0.5:
				P["jit"] = 0.05 + 0.03 * sin(t * 6.0)
			return P
	return P0


static func _dead(c: Dictionary, P0: Dictionary) -> Dictionary:
	var calm := M.over(P0, {"wa": 0.0, "ya": 0.0, "open": 0.2})
	var jerk := M.over(calm, {"lean": -0.35, "u0": 8.0, "lc": 18.0, "th": 0.7, "open": 1.0, "heat": 1.0, "flare": 0.8})
	var fall := M.over(calm, {"adv": 14.0, "u0": 0.0, "lc": 26.0, "th": 2.2, "lean": 0.0, "hx": 0.05, "open": 0.5, "heat": 0.4})
	var bounce := M.over(fall, {"adv": 13.2, "th": 2.1})
	var under := M.over(fall, {"sink": 38.0, "open": 0.3, "heat": 0.0})
	return M.keys([[0.0, calm], [0.4, jerk], [1.25, fall, 1], [1.48, bounce, 2], [1.75, fall], [3.4, under]], float(c["dead_t"]))


## Pitch of the body at distance v along it from where it leaves the ground.
static func _theta(v: float, P: Dictionary, ph: float) -> float:
	if v <= 0.0:
		return 0.0
	var u0: float = P["u0"]
	var s := smoothstep(u0, u0 + float(P["lc"]), v)
	var t := lerpf(float(P["lean"]) * smoothstep(0.0, 8.0, v), float(P["th"]), s)
	return t + float(P["wa"]) * sin(ph - v * 0.22) * smoothstep(0.0, 10.0, v)


static func pose(a: Dictionary, c: Dictionary, _dt: float, ev: Array) -> void:
	var P := _idle(c)
	if float(c["aw"]) > 0.0:
		P = M.mix(P, _action(a, c, P), float(c["aw"]))
	var dead: bool = c["dead"]
	if dead:
		P = _dead(c, P)
		if float(c["dead_t"]) >= 1.25 and not a["wasdead"]:
			a["wasdead"] = true
			ev.append("step")
	else:
		a["wasdead"] = false
	# a hit makes it recoil
	var f: float = c["flinch"]
	if f > 0.001:
		P["lean"] = float(P["lean"]) - 0.3 * f
		P["hx"] = float(P["hx"]) - 0.25 * f
		P["open"] = float(P["open"]) + 0.45 * f
		P["heat"] = float(P["heat"]) + 0.4 * f
	var rise: float = c["rise"]
	var sk: Skeleton3D = a["sk"]
	sk.visible = rise > 0.004
	var kb := smoothstep(0.25, 0.95, rise)
	var sink: float = float(P["sink"]) + SINK_ALL * (1.0 - rise) * (1.0 - rise)
	for k: String in ["adv", "th", "lean", "hx", "wa", "ya"]:
		P[k] = float(P[k]) * kb
	var adv: float = P["adv"]
	var ph: float = float(c["clock"]) * 1.5
	var ly: float = clampf(float(c["ly"]), -0.9, 0.9)
	var jit: float = P["jit"]
	var ya: float = P["ya"]
	var rest: Array[Vector3] = a["rest"]
	var G: Array[Transform3D] = a["G"]
	M.pose_bone(a, 0, Vector3.ZERO, Quaternion.IDENTITY)
	for k in NB + 1:
		var v := SY0 + SEG * k + adv
		var th := _theta(v, P, ph)
		if k == NB:
			th += float(P["hx"])
		var psi := 0.0
		if v > 0.0:
			psi = ya * sin(ph * 0.8 - v * 0.2 + 1.0) * smoothstep(0.0, 12.0, v) + ly * 0.85 * smoothstep(6.0, 30.0, v)
			psi += jit * sin(float(c["clock"]) * 17.0) * smoothstep(15.0, 30.0, v)
		var d := Vector3(0.0, cos(th), -sin(th)).rotated(Vector3.UP, psi)
		var x0 := Vector3.RIGHT.rotated(Vector3.UP, psi)
		var xx := (x0 - d * d.dot(x0)).normalized()
		var bas := Basis(xx, d, xx.cross(d))
		var par := k  # bone index of the parent (S0's parent is Root = 0, S(k)'s is bone k)
		var q := Quaternion((G[par].basis.inverse() * bas).orthonormalized())
		var pos: Vector3 = rest[1 + k]
		if k == 0:
			pos = Vector3(0.0, SY0 + adv - sink, 0.0)
		M.pose_bone(a, 1 + k, pos, q)
	# the lips flare out to open the mouth
	var open: float = clampf(float(P["open"]), 0.0, 1.2)
	for i in NLIP:
		var ph2 := TAU * i / NLIP
		var axis := Vector3(sin(ph2), 0.0, -cos(ph2))
		M.pose_bone(a, LIP0 + i, rest[LIP0 + i], Quaternion(axis, open * 0.7 + 0.05 * jit * sin(float(c["clock"]) * 23.0 + i)))
	a["flare"] = float(P["flare"])
	a["heat"] = clampf(float(P["heat"]) + 0.3 * float(c["rage"]) + 0.18 * open, 0.0, 1.0)
