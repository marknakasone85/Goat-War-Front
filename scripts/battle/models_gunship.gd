extends RefCounted
## The gunship: a big four-engine propeller plane that fires out of its LEFT (-X) side (original design).
## Origin on the ground under the middle, facing -Z. Nodes: "Body", "Turret" (yaw; turn it +90 degrees about Y to
## aim -Z out of the left side), "Turret/Gun" (pitch) with barrels and "Muzzle1" (105 mm), "Muzzle2" (40 mm),
## "Muzzle3" (30 mm), "Prop0".."Prop3" (spin about local Z), "Gear", "CamTarget", "Exhaust1".."Exhaust4".
## No preload of models_air.gd here (it will call this file), so the few shape helpers are copied.

const K := preload("res://scripts/battle/models_mats.gd")
const MB = K.MB

const DARK_GREY := Color(0.13, 0.135, 0.14)
const FUS_Y := 3.4          # fuselage centre height
const WING_Y := 5.75        # wing mid height
const ENGINE_X := [-11.5, -5.6, 5.6, 11.5]   # Prop0..3 (left outer, left inner, right inner, right outer)


static func sring(z: float, cy: float, a: float, b: float, n := 2.0, pts := 16, cx := 0.0) -> PackedVector3Array:
	var ring := PackedVector3Array()
	for i in pts:
		var t := TAU * i / pts
		var c := cos(t)
		var s := sin(t)
		ring.append(Vector3(cx + a * signf(c) * pow(absf(c), 2.0 / n), cy + b * signf(s) * pow(absf(s), 2.0 / n), z))
	return ring


static func airfoil(le: Vector3, chord: float, thick: float, tdir := Vector3.UP, cdir := Vector3.BACK) -> PackedVector3Array:
	var pts := [Vector2(0, 0), Vector2(0.05, 0.5), Vector2(0.25, 1.0), Vector2(0.6, 0.75), Vector2(1.0, 0.0),
		Vector2(0.6, -0.55), Vector2(0.25, -0.75), Vector2(0.05, -0.4)]
	var ring := PackedVector3Array()
	for p: Vector2 in pts:
		ring.append(le + cdir * p.x * chord + tdir * p.y * thick * 0.5)
	return ring


static func _wheel(b, c: Vector3, r: float, w: float) -> void:
	var s: Array = b.state()
	b.push(Transform3D(Basis(Vector3.BACK, -PI * 0.5), c))
	b.raw(Color(0.06, 0.06, 0.06), 0.8, 0.0)
	b.lathe(PackedVector2Array([Vector2(0, -w * 0.5), Vector2(r, -w * 0.45), Vector2(r, w * 0.45), Vector2(0, w * 0.5)]), 14, true)
	b.pop()
	b.restore(s)


static func build(d: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "gunship"
	var f := MB.new()
	f.dirt = 0.2
	f.paint(1.0, 0.55)
	# ---- fuselage: rounded nose, fat body, upswept tail
	var fus := [[-15.0, 3.2, 0.25, 0.25], [-14.4, 3.25, 1.0, 1.0], [-13.0, 3.3, 1.65, 1.8], [-11.0, 3.4, 2.05, 2.1], [-8.0, 3.4, 2.15, 2.15],
		[7.0, 3.4, 2.15, 2.15], [10.0, 3.7, 1.9, 1.95], [12.5, 4.3, 1.3, 1.45], [14.2, 4.9, 0.7, 0.85], [15.0, 5.2, 0.35, 0.45]]
	var rings := []
	for e: Array in fus:
		rings.append(sring(e[0], e[1], e[2], e[3], 2.6, 18))
	f.loft(rings, true, true, true)
	# team band behind the cockpit
	f.team()
	f.loft([sring(-9.5, 3.4, 2.17, 2.17, 2.6, 18), sring(-8.7, 3.4, 2.18, 2.18, 2.6, 18)], false, false, true)
	f.paint(1.0, 0.55)
	# ---- wing: high, straight, tapered
	for sx: float in [-1.0, 1.0]:
		f.paint(1.0, 0.55)
		f.loft([airfoil(Vector3(sx * 1.5, WING_Y, -3.6), 5.4, 0.7), airfoil(Vector3(sx * 12.5, WING_Y, -3.3), 4.2, 0.5),
			airfoil(Vector3(sx * 20.0, WING_Y + 0.05, -2.6), 2.6, 0.3)], true, true, true)
		f.team()
		f.loft([airfoil(Vector3(sx * 17.0, WING_Y + 0.02, -2.9), 3.0, 0.38), airfoil(Vector3(sx * 19.7, WING_Y + 0.05, -2.65), 2.65, 0.31)], false, false)
		f.paint(1.0, 0.55)
		# wing root fairing
		f.loft([airfoil(Vector3(sx * 1.2, WING_Y - 0.6, -4.4), 7.0, 1.0), airfoil(Vector3(sx * 3.2, WING_Y - 0.1, -3.8), 5.6, 0.7)], true, true, true)
		# tailplane (T-tail)
		f.loft([airfoil(Vector3(sx * 0.6, 11.9, 11.4), 3.4, 0.35), airfoil(Vector3(sx * 6.4, 11.9, 12.6), 1.9, 0.2)], true, true, true)
	# ---- tail fin
	f.paint(1.0, 0.55)
	f.stack_x(PackedVector2Array([Vector2(8.6, 4.9), Vector2(14.8, 5.0), Vector2(15.2, 11.9), Vector2(12.9, 12.3)]), [[-0.22, 0.04], [-0.15, 0.0], [0.15, 0.0], [0.22, 0.04]])
	f.team()
	f.stack_x(PackedVector2Array([Vector2(13.6, 9.9), Vector2(15.0, 9.9), Vector2(15.2, 11.9), Vector2(13.0, 12.3)]), [[-0.24, 0.0], [0.24, 0.0]])
	# ---- engines: nacelles ahead of the wing with intakes, exhausts behind
	f.paint(1.0, 0.55)
	for ex: float in ENGINE_X:
		var nr := []
		for zr: Vector2 in [Vector2(-7.0, 0.3), Vector2(-6.6, 0.62), Vector2(-5.2, 0.85), Vector2(0.0, 0.9), Vector2(2.4, 0.7), Vector2(3.6, 0.3)]:
			nr.append(sring(zr.x, 5.2, zr.y, zr.y * 0.95, 2.4, 12, ex))
		f.loft(nr, true, true, true)
		f.dark(0.05)
		f.box(Vector3(ex, 4.5, -6.3), Vector3(0.7, 0.3, 0.4))   # intake under the spinner
		f.raw(DARK_GREY, 0.5, 0.5)
		f.cyl(Vector3(ex, 5.2, 3.5), Vector3(ex, 5.2, 3.9), 0.28, 10)
		f.paint(1.0, 0.55)
		# strut from nacelle up to the wing
		f.bbox(Vector3(ex, 5.5, -1.5), Vector3(0.5, 0.5, 3.0), 0.05)
	# ---- cockpit windows (glass) and side details
	f.use("glass")
	for sx: float in [-1.0, 1.0]:
		f.box(Vector3(sx * 1.33, 4.45, -12.5), Vector3(0.25, 0.55, 0.9))
		f.box(Vector3(sx * 1.05, 4.5, -13.4), Vector3(0.25, 0.5, 0.7))
	f.box(Vector3(0, 4.55, -13.9), Vector3(1.4, 0.5, 0.15))
	f.use("paint")
	f.paint(1.0, 0.55)
	# ---- sensor ball under the nose
	f.raw(DARK_GREY, 0.4, 0.4)
	f.cyl(Vector3(0, 1.5, -12.0), Vector3(0, 1.0, -12.0), 0.3, 10)
	f.sphere(Vector3(0, 1.0, -12.0), 0.5, 12, 6)
	f.lamp(Color(0.2, 0.3, 0.5), 0.3)
	f.sphere(Vector3(0, 0.92, -12.38), 0.14, 8, 4)
	# ---- gear pods on the sides, and a hatch panel on the left behind the guns
	f.paint(0.92, 0.55)
	for sx: float in [-1.0, 1.0]:
		var pr := []
		for zr: Vector2 in [Vector2(0.0, 0.3), Vector2(1.0, 0.75), Vector2(4.5, 0.8), Vector2(7.0, 0.55), Vector2(7.8, 0.2)]:
			pr.append(sring(zr.x + 1.0, 2.0, zr.y * 0.9, zr.y * 0.85, 2.4, 10, sx * 2.2))
		f.loft(pr, true, true, true)
	# stub lights
	f.lamp(Color(0.9, 0.1, 0.05), 0.6)
	f.sphere(Vector3(-20.0, WING_Y + 0.05, -1.8), 0.1, 6, 3)
	f.lamp(Color(0.1, 0.9, 0.2), 0.6)
	f.sphere(Vector3(20.0, WING_Y + 0.05, -1.8), 0.1, 6, 3)
	K.mesh_node(root, "Body", f.commit("gunship_body"))

	# ---- the side gun mount and barrels
	var tpos: Vector3 = d["turret_pos"]
	var turret := K.node(root, "Turret", tpos)
	var t := MB.new()
	t.ground = tpos.y
	t.dirt = 0.0
	t.raw(DARK_GREY, 0.55, 0.3)
	t.sphere(Vector3.ZERO, 0.95, 14, 7)
	t.cyl(Vector3(0, -0.2, 0), Vector3(0, 0.2, 0), 1.35, 18)
	K.mesh_node(turret, "TurretMesh", t.commit("gunship_mount"))
	var gpos: Vector3 = d["gun_pos"]
	var gun := K.node(turret, "Gun", gpos)
	var g := MB.new()
	g.ground = tpos.y + gpos.y
	g.dirt = 0.0
	g.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
	# barrels side by side along local X (fore-aft once the turret faces left): 105 rear, 40 middle, 30 front
	var guns := [[-0.95, 0.0, 0.2, 3.3, "Muzzle1"], [0.0, 0.0, 0.1, 2.6, "Muzzle2"], [0.8, 0.0, 0.065, 2.1, "Muzzle3"]]
	g.bbox(Vector3(0, 0, 0.1), Vector3(2.3, 0.7, 0.9), 0.08)
	for e: Array in guns:
		var x: float = e[0]
		var r: float = e[2]
		var len: float = e[3]
		g.raw(Color(0.12, 0.12, 0.115), 0.45, 0.6)
		g.cyl(Vector3(x, 0, -0.3), Vector3(x, 0, -len + 0.4), r, 12)
		g.cyl(Vector3(x, 0, -len + 0.4), Vector3(x, 0, -len), r * 1.35, 12)   # muzzle brake
		g.raw(Color(0.2, 0.2, 0.19), 0.6, 0.3)
		g.cyl(Vector3(x, 0, -0.3), Vector3(x, 0, -0.9), r * 1.5, 12)         # recoil sleeve
	K.mesh_node(gun, "GunMesh", g.commit("gunship_guns"))
	for e: Array in guns:
		K.marker(gun, e[4], Vector3(e[0], e[1], -e[3]))

	# ---- propellers
	for i in 4:
		var ex: float = ENGINE_X[i]
		var pn := K.node(root, "Prop%d" % i, Vector3(ex, 5.2, -7.4))
		var pb := MB.new()
		pb.dirt = 0.0
		pb.raw(DARK_GREY, 0.5, 0.4)
		pb.lathe_on(Vector3(0, 0, 0.3), Vector3.FORWARD, PackedVector2Array([Vector2(0, 0), Vector2(0.28, 0.1), Vector2(0.3, 0.6), Vector2(0.1, 0.95), Vector2(0, 1.0)]), 12, true)
		for k in 4:
			pb.push(Transform3D(Basis(Vector3.BACK, TAU * k / 4.0 + 0.4), Vector3.ZERO))
			pb.bbox(Vector3(0, 1.6, 0), Vector3(0.26, 1.3, 0.05), 0.02)   # blade along local Y
			pb.raw(Color(0.8, 0.7, 0.15), 0.5, 0.2)
			pb.bbox(Vector3(0, 2.75, 0), Vector3(0.24, 0.28, 0.055), 0.01)  # yellow tip
			pb.raw(DARK_GREY, 0.5, 0.4)
			pb.pop()
		K.mesh_node(pn, "PropMesh", pb.commit("gunship_prop"))
		K.marker(root, "Exhaust%d" % (i + 1), Vector3(ex, 5.2, 4.0), K.facing(Vector3.BACK))
	K.marker(root, "CamTarget", Vector3(0, 6.0, 0))

	# ---- landing gear (hidden in flight)
	var gear := K.node(root, "Gear")
	var gb := MB.new()
	gb.dirt = 0.3
	gb.raw(Color(0.55, 0.55, 0.53), 0.45, 0.6)
	gb.cyl(Vector3(0, 1.8, -11.0), Vector3(0, 0.6, -11.0), 0.12, 8)
	_wheel(gb, Vector3(-0.28, 0.6, -11.0), 0.6, 0.3)
	_wheel(gb, Vector3(0.28, 0.6, -11.0), 0.6, 0.3)
	for sx: float in [-1.0, 1.0]:
		gb.raw(Color(0.55, 0.55, 0.53), 0.45, 0.6)
		for gz: float in [2.8, 5.2]:
			gb.cyl(Vector3(sx * 2.4, 1.9, gz), Vector3(sx * 2.4, 0.65, gz), 0.14, 8)
			_wheel(gb, Vector3(sx * 2.4, 0.65, gz), 0.65, 0.4)
	K.mesh_node(gear, "GearMesh", gb.commit("gunship_gear"))
	return root
