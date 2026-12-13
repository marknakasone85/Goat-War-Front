extends RefCounted
## City Assault buildings: town houses, a row of shops, an apartment tower and a market hall that break apart.
## Two styles: "desert" (sun-baked plaster, flat roofs with parapets, arched openings, painted shutters and doors,
## beam ends, striped cloth awnings, water tanks and laundry on the roofs) and "temperate" (plaster and brick, framed
## windows with shutters and flower boxes, shop signs, cornices, chimneys). Made in code with the materials and helpers
## of props_buildings.gd (building_surface.gdshader); only the striped awning cloth has its own small shader.
##
## Every building is made of PANELS: wall pieces (one floor high, ~3 m wide, solid or with a real opening), floor and
## roof slabs, parapets, vault pieces, gables and props. A panel's decorations (shutters, awnings, beam ends, roof
## clutter...) go when it goes. Panel ids depend only on kind + seed (not on the style), so the host and Wi-Fi friends
## agree.
##
## API (all static):
##   build(kind, biome, seed) -> Node3D   kinds: KIND_ORDER. biome "desert"/"island" = desert style, else temperate.
##       Children "Mesh" (all standing panels) and "Body" (StaticBody3D, layer 1, mask 0, boxes per panel); metas
##       radius, size (Vector2 footprint), floors, height, kind, style, city_building, cb_state (the panel state).
##   posts(b) -> Array of {pos, normal, floor, roof, id, slab, wall, at}: where defenders stand (local; pos = feet).
##   damage(b, world_pos, radius, dmg) -> {"broken": PackedInt32Array, "collapse_from": int}
##   break_panels(b, ids, quiet = false)       replay the host's breaks (quiet: no debris, for late joiners)
##   collapse(b, from_floor, instant = false)   start the crumble (instant: rubble at once, for late joiners)
##   update(b, dt) -> Array of {"e": "dust"/"rumble", "p": Vector3 world}: call every frame (cheap when idle)
##   integrity(b), is_down(b), unsupported_floor(b), floors_standing(b), panels_on_floor(b, f), get_state(b),
##   set_state(b, st), busy(b), triangles(b)
##
## Floors: floor k's walls stand on level k (y = BASE_Y + k * FLOOR_H). The slab on top of them (the floor of k + 1,
## or the roof) and the roof's parapets and clutter belong to floor k: when floor k collapses everything from it up
## comes down, and the floors below keep their ceiling (the rubble lies on it). Roof posts have floor = floors.
## Call damage()/collapse() from _process or _physics_process, not from inside a physics signal callback (they remove
## collision shapes).

const PB := preload("res://scripts/battle/props_buildings.gd")
const Trees := preload("res://scripts/battle/props_trees.gd")
const Look := preload("res://scripts/battle/look.gd")
const MB := Trees.MB

const KIND_ORDER := ["house_s", "house_m", "house_l", "shops", "tower", "hall"]
## w (x, along the street) by d (z, depth); t = wall thickness; pw = wanted wall panel width
const KINDS := {
	"house_s": {"w": 10.0, "d": 10.0, "floors": 1, "t": 0.4, "pw": 3.2},
	"house_m": {"w": 12.0, "d": 14.0, "floors": 2, "t": 0.4, "pw": 3.2},
	"house_l": {"w": 16.0, "d": 16.0, "floors": 3, "t": 0.4, "pw": 3.2},
	"shops": {"w": 24.0, "d": 10.0, "floors": 2, "t": 0.4, "pw": 3.4},
	"tower": {"w": 12.0, "d": 12.0, "floors": 5, "t": 0.4, "pw": 3.8},
	"hall": {"w": 20.0, "d": 28.0, "floors": 1, "t": 0.6, "pw": 4.0},
}
const FLOOR_H := 3.5
const HALL_H := 7.0
const BASE_Y := 0.15           # top of the plinth = the ground floor
const SLAB_T := 0.3
const PARAPET_H := 1.0
const POST_IN := 0.6           # a post stands this far inside the inner wall face
const HP := {"base": 1.0e12, "wall": 500.0, "wall_open": 350.0, "slab": 800.0, "roof": 800.0, "parapet": 250.0,
	"gable": 500.0, "prop": 250.0}
const SUPPORT_LOSS := 0.5      # a floor that has lost this share of its walls comes down with everything above it
const SQUASH := 0.15           # a pancaked floor ends this thin (share of its height)
const SHAKE_T := 0.35          # seconds of shaking before a collapse drops
const DEBRIS_MAX := 160
const DEBRIS_PER_MAT := 64
const VAULT_RISE := 4.0
const VAULT_T := 0.25
const OVERHANG := 2.1          # awnings and balconies stick out this far past the footprint (front)

const AWNING_CODE := """
shader_type spatial;
render_mode diffuse_burley;
uniform vec3 col_a : source_color = vec3(0.8, 0.2, 0.15);
uniform vec3 col_b : source_color = vec3(0.95, 0.93, 0.88);
uniform float stripe = 0.32;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
void fragment() {
	float x = UV.x / (2.0 * stripe);
	float tri = abs(fract(x) * 2.0 - 1.0);
	float w = fwidth(x) * 1.5 + 0.002;
	float s = smoothstep(0.5 - w, 0.5 + w, tri);
	s = mix(s, 0.5, smoothstep(0.25, 0.6, fwidth(x)));
	vec3 c = mix(col_a, col_b, s);
	float n = texture(noise_tex, UV / 1.7).r;
	ALBEDO = c * (0.86 + 0.18 * n);
	ROUGHNESS = 0.92;
	SPECULAR = 0.3;
}
"""

static var _cache := {}
static var _chunk: ArrayMesh
static var _awn_shader: Shader
static var _awn_mats := {}


# ================================================================ geometry builder
## Geometry per material, recorded per panel: each panel's triangles are one index range per material, so a panel can
## be blanked out of the merged mesh without rebuilding it.
class Builder:
	var parts := {}            # Material -> MB
	var panels: Array = []
	var cur: Dictionary = {}
	var snap := {}

	func mb(m: Material) -> MB:
		if not parts.has(m):
			parts[m] = MB.new()
		return parts[m]

	func begin(kind: String, fl: int, hp: float) -> Dictionary:
		snap = {}
		for m in parts:
			var b: MB = parts[m]
			snap[m] = Vector2i(b.v.size(), b.i.size())
		cur = {"id": panels.size(), "type": kind, "floor": fl, "hp": hp, "boxes": [], "ranges": [], "mat": null,
			"n": Vector3.UP, "dt": Transform3D(), "dh": Vector3(0.5, 0.5, 0.5), "rect": Rect2(), "level": -1}
		panels.append(cur)
		return cur

	func finish() -> void:
		var rg: Array = cur["ranges"]
		for m in parts:
			var b: MB = parts[m]
			var s: Vector2i = snap.get(m, Vector2i.ZERO)
			if b.i.size() > s.y:
				rg.append([m, s.y, b.i.size() - s.y, s.x, b.v.size() - s.x])
		cur = {}

	## A collision box for the current panel (building-local).
	func col(c: Vector3, size: Vector3, basis: Basis = Basis()) -> void:
		(cur["boxes"] as Array).append([Transform3D(basis, c), size])

	## The panel's own box for damage (distance from a blast is measured to it).
	func bounds(c: Vector3, size: Vector3, basis: Basis = Basis()) -> void:
		cur["dt"] = Transform3D(basis, c)
		cur["dh"] = size * 0.5


static func _arrays(v: PackedVector3Array, n: PackedVector3Array, t: PackedFloat32Array, uv: PackedVector2Array, idx: PackedInt32Array) -> Array:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = n
	arr[Mesh.ARRAY_TANGENT] = t
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


static func _mesh_from(parts: Dictionary) -> ArrayMesh:
	var out := ArrayMesh.new()
	for m in parts:
		var b: MB = parts[m]
		if b.i.is_empty():
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(b.v, b.n, b.t, b.uv, b.i))
		out.surface_set_material(out.get_surface_count() - 1, m)
	return out


## A quad with its own normal per corner (curved surfaces), UVs given.
static func _quad_n(m: MB, p: Array, n: Array, uv: Array, tg: Vector3) -> void:
	var ids := []
	for k in 4:
		ids.append(m.add(p[k], n[k], uv[k], Vector2.ZERO, Color.WHITE, tg))
	m.tri(ids[0], ids[1], ids[2])
	m.tri(ids[0], ids[2], ids[3])


# ================================================================ materials
static func style_of(biome: String) -> String:
	return "desert" if biome in ["desert", "island"] else "temperate"


static func _awning_mat(a: Color, b: Color) -> ShaderMaterial:
	var key := a.to_html() + b.to_html()
	if _awn_mats.has(key):
		return _awn_mats[key]
	if _awn_shader == null:
		_awn_shader = Shader.new()
		_awn_shader.code = AWNING_CODE
	var m := ShaderMaterial.new()
	m.shader = _awn_shader
	m.set_shader_parameter("col_a", a)
	m.set_shader_parameter("col_b", b)
	m.set_shader_parameter("noise_tex", Look.noise_texture())
	_awn_mats[key] = m
	return m


static func _pick(rc: RandomNumberGenerator, list: Array) -> Variant:
	return list[rc.randi() % list.size()]


## One building's colours (seeded): walls, trim, paint for doors and shutters, awnings, flowers...
static func _palette(style: String, kind: String, rc: RandomNumberGenerator) -> Dictionary:
	var base := PB.palette(style)
	var p := {}
	var paints: Array
	var wc: Color
	if style == "desert":
		wc = _pick(rc, [Color(0.87, 0.75, 0.57), Color(0.86, 0.67, 0.45), Color(0.94, 0.91, 0.84), Color(0.90, 0.76, 0.67),
			Color(0.84, 0.63, 0.48), Color(0.92, 0.83, 0.62)])
		p["wall"] = PB.mat(0 if rc.randf() < 0.65 else 6, wc, wc.darkened(0.1), 0.4, 0.12)
		p["wall0"] = p["wall"]
		var lc := wc.lerp(Color(0.97, 0.95, 0.9), 0.5)
		p["trim"] = PB.mat(0, lc, lc.darkened(0.06), 0.25, 0.08)
		p["roof"] = PB.mat(0, wc.lerp(Color(0.9, 0.86, 0.78), 0.5), wc, 0.3, 0.1)
		p["floor"] = PB.mat(5, Color(0.72, 0.66, 0.56), Color(0.62, 0.56, 0.47), 0.15, 0.3)
		p["base"] = PB.mat(5, wc.darkened(0.2), wc.darkened(0.3), 0.6, 0.5)
		p["beam"] = PB.mat(2, Color(0.40, 0.28, 0.18), Color(0.30, 0.21, 0.14), 0.3, 0.15)
		paints = [Color(0.12, 0.36, 0.68), Color(0.15, 0.52, 0.36), Color(0.10, 0.55, 0.60), Color(0.22, 0.30, 0.66),
			Color(0.62, 0.20, 0.18)]
		p["tank"] = PB.mat(7, Color(0.92, 0.92, 0.9) if rc.randf() < 0.5 else Color(0.15, 0.15, 0.16), Color(0.5, 0.5, 0.5), 0.3, 0.2)
		p["vault"] = PB.mat(0, Color(0.95, 0.93, 0.88), Color(0.86, 0.83, 0.76), 0.3, 0.08)
		p["ceiling"] = p["vault"]
	else:
		wc = _pick(rc, [Color(0.92, 0.87, 0.74), Color(0.94, 0.84, 0.58), Color(0.90, 0.68, 0.56), Color(0.73, 0.79, 0.83),
			Color(0.76, 0.85, 0.73), Color(0.93, 0.92, 0.88), Color(0.93, 0.78, 0.76)])
		var plaster := PB.mat(0, wc, wc.darkened(0.1), 0.4, 0.1)
		var bc: Color = _pick(rc, [Color(0.62, 0.30, 0.20), Color(0.56, 0.27, 0.19), Color(0.66, 0.38, 0.26)])
		var brick := PB.mat(1, bc, bc.darkened(0.2), 0.35, 0.3)
		var r := rc.randf()
		if kind == "hall" or r < 0.15:
			p["wall"] = brick
			p["wall0"] = brick
		elif r < 0.5:
			p["wall"] = plaster
			p["wall0"] = brick if rc.randf() < 0.5 else base["stone"]
		else:
			p["wall"] = plaster
			p["wall0"] = plaster
		p["trim"] = PB.mat(0, Color(0.95, 0.94, 0.9), Color(0.86, 0.85, 0.8), 0.3, 0.05)
		p["roof"] = PB.mat(5, Color(0.47, 0.46, 0.44), Color(0.38, 0.37, 0.36), 0.4, 0.4)
		p["floor"] = PB.mat(2, Color(0.56, 0.41, 0.27), Color(0.45, 0.32, 0.21), 0.1, 0.3)
		p["base"] = base["stone"]
		p["beam"] = base["darkwood"]
		paints = [Color(0.20, 0.42, 0.28), Color(0.30, 0.43, 0.56), Color(0.52, 0.20, 0.15), Color(0.14, 0.36, 0.40),
			Color(0.74, 0.56, 0.16)]
		p["tank"] = PB.mat(7, Color(0.55, 0.57, 0.58), Color(0.4, 0.4, 0.4), 0.4, 0.3)
		p["vault"] = PB.mat(3, Color(0.66, 0.30, 0.20), Color(0.52, 0.24, 0.16), 0.3, 0.4)
		p["ceiling"] = p["floor"]
	var pc: Color = _pick(rc, paints)
	p["paint"] = PB.mat(2, pc, pc.darkened(0.25), 0.25, 0.2)
	p["metal"] = base["metal"]
	p["concrete"] = base["concrete"]
	p["brick"] = PB.mat(1, Color(0.58, 0.29, 0.20), Color(0.45, 0.22, 0.16), 0.4, 0.3)
	p["dark"] = PB.mat(7, Color(0.12, 0.12, 0.13), Color(0.3, 0.3, 0.3), 0.1, 0.1)
	p["face"] = PB.mat(0, Color(0.97, 0.95, 0.88), Color(0.9, 0.88, 0.8), 0.0, 0.0)
	var rcol := wc.lerp(Color(0.52, 0.5, 0.47), 0.4).darkened(0.08)
	p["rubble"] = PB.mat(6, rcol, rcol.darkened(0.25), 0.3, 0.8)
	var awns := [[Color(0.80, 0.16, 0.14), Color(0.95, 0.93, 0.88)], [Color(0.14, 0.34, 0.72), Color(0.95, 0.93, 0.88)],
		[Color(0.16, 0.55, 0.32), Color(0.93, 0.88, 0.70)], [Color(0.92, 0.50, 0.12), Color(0.96, 0.82, 0.30)],
		[Color(0.10, 0.55, 0.58), Color(0.95, 0.93, 0.88)], [Color(0.62, 0.18, 0.48), Color(0.95, 0.88, 0.80)]]
	var aw: Array = _pick(rc, awns)
	p["awn"] = _awning_mat(aw[0], aw[1])
	var aw2: Array = _pick(rc, awns)
	p["awn2"] = _awning_mat(aw2[0], aw2[1])
	var fc: Color = _pick(rc, [Color(0.85, 0.12, 0.16), Color(0.92, 0.36, 0.62), Color(0.62, 0.26, 0.78), Color(0.96, 0.62, 0.10)])
	p["flower"] = PB.mat(0, fc, fc.darkened(0.2), 0.0, 0.0)
	p["leaf"] = PB.mat(0, Color(0.24, 0.48, 0.18), Color(0.16, 0.36, 0.12), 0.0, 0.0)
	p["pot"] = PB.mat(0, Color(0.72, 0.38, 0.22), Color(0.6, 0.3, 0.18), 0.2, 0.1)
	var sc: Color = _pick(rc, [Color(0.15, 0.30, 0.22), Color(0.42, 0.12, 0.14), Color(0.12, 0.20, 0.40), Color(0.20, 0.20, 0.22)])
	p["sign"] = PB.mat(7, sc, sc.lightened(0.3), 0.1, 0.1)
	var cc: Color = _pick(rc, [Color(0.95, 0.80, 0.20), Color(0.30, 0.70, 0.90), Color(0.95, 0.95, 0.95), Color(0.95, 0.55, 0.65)])
	p["cloth"] = PB.mat(0, cc, cc.darkened(0.15), 0.0, 0.0)
	return p


# ================================================================ wall helpers
## The four walls of a w x d box: front (-z), east (+x), back (+z), west (-x). Front and back run the full width
## (they cover the corners), east and west run between them. dir = along the wall (left to right seen from outside).
static func _sides(w: float, d: float, t: float) -> Array:
	var out := []
	var ns := [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(-1, 0, 0)]
	for k in 4:
		var n: Vector3 = ns[k]
		var dist := (d if k % 2 == 0 else w) * 0.5 - t * 0.5
		var ln := w if k % 2 == 0 else d - t * 2.0
		out.append({"k": k, "n": n, "dir": Vector3.UP.cross(n), "o": n * dist, "len": ln, "t": t})
	return out


## A point on a wall's middle plane: u along the wall (0 = its middle), y height.
static func _wp(sd: Dictionary, u: float, y: float) -> Vector3:
	return (sd["o"] as Vector3) + (sd["dir"] as Vector3) * u + Vector3(0, y, 0)


static func _bs(sd: Dictionary) -> Basis:
	return Basis(sd["dir"] as Vector3, Vector3.UP, sd["n"] as Vector3)


## A decoration box on the outside of a wall: centred at u, y, `out` metres in front of the outer face (to its middle),
## size along (the wall, up, out). The back face (against the wall) is skipped by default.
static func _deco(cb: Builder, mat: Material, sd: Dictionary, u: float, y: float, out: float, size: Vector3, skip: int = 32) -> void:
	var n: Vector3 = sd["n"]
	var c := _wp(sd, u, y) + n * (float(sd["t"]) * 0.5 + out)
	PB.box(cb.mb(mat), c, size, _bs(sd), skip)


## A band along the outside of wall panel i of np (string course, cornice; centred = a cap on top of the wall that
## sticks out on both sides). The end panels reach round the corners without overlapping the neighbouring wall's band.
static func _band(cb: Builder, mat: Material, sd: Dictionary, u0: float, u1: float, i: int, np: int, y: float, hh: float, depth: float, centred: bool = false) -> void:
	var t: float = sd["t"]
	var ext: float
	if int(sd["k"]) % 2 == 0:
		ext = depth
	else:
		ext = -depth if centred else t
	var a := u0 - (ext if i == 0 else 0.0)
	var b := u1 + (ext if i == np - 1 else 0.0)
	if centred:
		PB.box(cb.mb(mat), _wp(sd, (a + b) * 0.5, y), Vector3(b - a, hh, t + depth * 2.0), _bs(sd), 0)
	else:
		_deco(cb, mat, sd, (a + b) * 0.5, y, depth * 0.5, Vector3(b - a, hh, depth))


## The wall over an arched opening: from the spring line (c = its middle, in the wall's middle plane) up `top` metres,
## as wide as the opening (2r), with a half-round cut underneath.
static func _arch_head(m: MB, c: Vector3, dir: Vector3, n: Vector3, r: float, top: float, t: float, segs: int) -> void:
	var up := Vector3.UP
	var half := segs >> 1
	for sg: float in [1.0, -1.0]:
		var fn := n * sg
		var tg := dir * sg
		var off := n * (t * 0.5 * sg)
		var ids := PackedInt32Array()
		for k in segs + 1:
			var a := PI * float(k) / segs
			var p := c + off + dir * (r * cos(a)) + up * (r * sin(a))
			ids.append(m.add(p, fn, Vector2(p.dot(tg), p.y), Vector2.ZERO, Color.WHITE, tg))
		var ptr := c + off + dir * r + up * top
		var ptl := c + off - dir * r + up * top
		var itr := m.add(ptr, fn, Vector2(ptr.dot(tg), ptr.y), Vector2.ZERO, Color.WHITE, tg)
		var itl := m.add(ptl, fn, Vector2(ptl.dot(tg), ptl.y), Vector2.ZERO, Color.WHITE, tg)
		for k in half:
			m.tri(itr, ids[k], ids[k + 1])
		for k in range(half, segs):
			m.tri(itl, ids[k], ids[k + 1])
		m.tri(itr, ids[half], itl)
	var h := n * (t * 0.5)
	for k in segs:
		var a0 := PI * float(k) / segs
		var a1 := PI * float(k + 1) / segs
		var d0 := dir * cos(a0) + up * sin(a0)
		var d1 := dir * cos(a1) + up * sin(a1)
		var p0 := c + d0 * r
		var p1 := c + d1 * r
		_quad_n(m, [p0 + h, p1 + h, p1 - h, p0 - h], [-d0, -d1, -d1, -d0],
			[Vector2(a0 * r, t), Vector2(a1 * r, t), Vector2(a1 * r, 0.0), Vector2(a0 * r, 0.0)], dir)
	var hr := c + dir * r + up * top
	var hl := c - dir * r + up * top
	PB.quad_face(m, hr + h, hl + h, hl - h, hr - h, up)


## One wall panel of floor k (u0..u1 along the wall, y0..y0+h), solid or with an opening `op` ({k, u, w, s, top,
## arch}: centre, width, sill height, top or spring line). Opens the panel; the caller dresses it and calls finish().
static func _wall(cb: Builder, sd: Dictionary, u0: float, u1: float, y0: float, h: float, op: Dictionary, k: int, wm: Material) -> Dictionary:
	var n: Vector3 = sd["n"]
	var dir: Vector3 = sd["dir"]
	var t: float = sd["t"]
	var bs := _bs(sd)
	var kind := "wall" if op.is_empty() else "wall_open"
	var pan := cb.begin(kind, k, HP[kind])
	var m := cb.mb(wm)
	var uc := (u0 + u1) * 0.5
	var bot := 1 if k == 0 else 0
	if op.is_empty():
		var c := _wp(sd, uc, y0 + h * 0.5)
		PB.box(m, c, Vector3(u1 - u0, h, t), bs, bot)
		cb.col(c, Vector3(u1 - u0, h, t), bs)
	else:
		var ou: float = op["u"]
		var hw: float = float(op["w"]) * 0.5
		var s: float = op["s"]
		var tp: float = op["top"]
		for pr: Vector2 in [Vector2(u0, ou - hw), Vector2(ou + hw, u1)]:
			if pr.y - pr.x < 0.01:
				continue
			var c := _wp(sd, (pr.x + pr.y) * 0.5, y0 + h * 0.5)
			PB.box(m, c, Vector3(pr.y - pr.x, h, t), bs, bot)
			cb.col(c, Vector3(pr.y - pr.x, h, t), bs)
		if s > 0.0:
			var c := _wp(sd, ou, y0 + s * 0.5)
			PB.box(m, c, Vector3(hw * 2.0, s, t), bs, 4 | 8 | bot)
			cb.col(c, Vector3(hw * 2.0, s, t), bs)
		if op["arch"]:
			_arch_head(m, _wp(sd, ou, y0 + tp), dir, n, hw, h - tp, t, 10 if hw > 1.0 else 6)
			var hy := tp + hw * 0.85
			cb.col(_wp(sd, ou, y0 + (hy + h) * 0.5), Vector3(hw * 2.0, h - hy, t), bs)
		else:
			var c := _wp(sd, ou, y0 + (tp + h) * 0.5)
			PB.box(m, c, Vector3(hw * 2.0, h - tp, t), bs, 4 | 8)
			cb.col(c, Vector3(hw * 2.0, h - tp, t), bs)
	cb.bounds(_wp(sd, uc, y0 + h * 0.5), Vector3(u1 - u0, h, t), bs)
	pan["n"] = n
	pan["mat"] = wm
	return pan


## Openings: window / door / wide_door / shop / balcony / arch (hall). Desert openings are arched.
static func _opening(ok: String, style: String) -> Dictionary:
	var ar := style == "desert"
	match ok:
		"window":
			return {"k": ok, "w": 1.0 if ar else 1.1, "s": 0.9, "top": 1.95 if ar else 2.3, "arch": ar}
		"door":
			return {"k": ok, "w": 1.2, "s": 0.0, "top": 2.05 if ar else 2.45, "arch": ar}
		"wide_door":
			return {"k": ok, "w": 1.8, "s": 0.0, "top": 1.9 if ar else 2.6, "arch": ar}
		"shop":
			return {"k": ok, "w": 2.4, "s": 0.0, "top": 2.0 if ar else 2.7, "arch": ar}
		"balcony":
			return {"k": ok, "w": 1.1, "s": 0.0, "top": 1.9 if ar else 2.4, "arch": ar}
		"arch":
			return {"k": ok, "w": 2.8, "s": 0.0, "top": 4.0, "arch": true}
	return {}


## Which opening a wall panel gets (structure only: one random number per panel, so ids never depend on the style).
static func _opening_kind(kind: String, k: int, side: int, i: int, np: int, rs: RandomNumberGenerator) -> String:
	var mid := np >> 1
	var r := rs.randf()
	match kind:
		"house_s":
			if side == 0:
				return "door" if i == mid else "window"
			if side == 2:
				return "door" if i == 0 else ("window" if r < 0.6 else "")
			return "window" if i == mid or r < 0.35 else ""
		"house_m":
			if side == 0:
				if k == 0:
					return "door" if i == 1 else "window"
				return "balcony" if i == 2 and r < 0.7 else "window"
			if side == 2:
				if k == 0 and i == np - 2:
					return "door"
				return "window" if r < 0.75 else ""
			return "window" if r < 0.6 or i == mid else ""
		"house_l":
			if side == 0:
				if k == 0:
					return "door" if i == mid else "window"
				return "balcony" if i == mid or r < 0.2 else "window"
			if side == 2:
				if k == 0 and i == 1:
					return "door"
				return "window" if r < 0.75 else ""
			return "window" if r < 0.6 or i == mid else ""
		"shops":
			if side == 0:
				if k == 0:
					return "door" if i == mid else "shop"
				return "balcony" if i % 2 == 1 and r < 0.6 else "window"
			if side == 2:
				if k == 0 and (i == 1 or i == np - 2):
					return "door"
				return "window" if r < 0.6 else ""
			return "window" if i == mid else ""
		"tower":
			if side == 0:
				if k == 0:
					return "wide_door" if i == mid else "shop"
				return "balcony" if i == mid else "window"
			return "window" if r < 0.82 or i == mid else ""
		"hall":
			return "arch"
	return ""


static func _add_post(ctx: Dictionary, sd: Dictionary, op: Dictionary, pan: Dictionary, y0: float, k: int) -> void:
	if op.is_empty() or not (String(op["k"]) in ["window", "balcony", "shop", "arch"]):
		return
	var n: Vector3 = sd["n"]
	var pos := _wp(sd, float(op["u"]), y0) - n * (float(sd["t"]) * 0.5 + POST_IN)
	(ctx["posts"] as Array).append({"pos": pos, "normal": n, "floor": k, "roof": false, "wall": int(pan["id"]), "at": op["k"]})


# ================================================================ dressing
static func _pot(cb: Builder, p: Dictionary, at: Vector3) -> void:
	PB.box(cb.mb(p["pot"]), at + Vector3(0, 0.13, 0), Vector3(0.28, 0.26, 0.28), Basis(), 1)
	PB.box(cb.mb(p["leaf"]), at + Vector3(0, 0.38, 0), Vector3(0.38, 0.26, 0.38), Basis(), 1)
	PB.box(cb.mb(p["flower"]), at + Vector3(0, 0.55, 0), Vector3(0.22, 0.1, 0.22), Basis(), 1)


static func _dress(cb: Builder, ctx: Dictionary, sd: Dictionary, u0: float, u1: float, y0: float, op: Dictionary, k: int, i: int, np: int) -> void:
	var p: Dictionary = ctx["pal"]
	var desert: bool = ctx["style"] == "desert"
	var nfl: int = ctx["floors"]
	if not op.is_empty():
		match String(op["k"]):
			"window":
				_dress_window(cb, ctx, sd, op, y0, k)
			"door", "wide_door":
				_dress_door(cb, ctx, sd, op, y0, k)
			"shop":
				_dress_shop(cb, ctx, sd, op, y0, i)
			"balcony":
				_dress_balcony(cb, ctx, sd, op, y0)
	if desert:
		if k == nfl - 1:
			# a row of roof beam ends (vigas) just under the parapet
			var pw := u1 - u0
			var nb := maxi(2, roundi(pw / 1.1))
			for j in nb:
				_deco(cb, p["beam"], sd, u0 + pw * (j + 0.5) / nb, y0 + FLOOR_H - 0.14, 0.2, Vector3(0.15, 0.15, 0.4))
	elif k >= 1:
		_band(cb, p["trim"], sd, u0, u1, i, np, y0 + 0.08, 0.16, 0.06)


static func _dress_window(cb: Builder, ctx: Dictionary, sd: Dictionary, op: Dictionary, y0: float, k: int) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var n: Vector3 = sd["n"]
	var t: float = sd["t"]
	var ou: float = op["u"]
	var w: float = op["w"]
	var s: float = op["s"]
	var tp: float = op["top"]
	if ctx["style"] == "desert":
		_deco(cb, p["trim"], sd, ou, y0 + s - 0.04, 0.07, Vector3(w + 0.2, 0.08, 0.14))
		var r := rc.randf()
		if r < 0.55:
			var hh := tp - s + w * 0.3
			for sg: float in [-1.0, 1.0]:
				_deco(cb, p["paint"], sd, ou + sg * (w * 0.75 + 0.06), y0 + s + hh * 0.5, 0.03, Vector3(w * 0.5, hh, 0.05))
		elif r < 0.8:
			for sg: float in [-1.0, 1.0]:
				_deco(cb, p["paint"], sd, ou + sg * (w * 0.5 + 0.05), y0 + s + (tp - s) * 0.5, 0.015, Vector3(0.1, tp - s, 0.03))
		if rc.randf() < 0.3:
			_pot(cb, p, _wp(sd, ou + w * 0.22, y0 + s) + n * (t * 0.5 + 0.12))
	else:
		var trm: Material = p["trim"]
		for sg: float in [-1.0, 1.0]:
			_deco(cb, trm, sd, ou + sg * (w * 0.5 + 0.06), y0 + (s + tp) * 0.5, 0.03, Vector3(0.12, tp - s, 0.06), 32 | 3)
		_deco(cb, trm, sd, ou, y0 + tp + 0.09, 0.045, Vector3(w + 0.36, 0.18, 0.09))
		_deco(cb, trm, sd, ou, y0 + s - 0.05, 0.09, Vector3(w + 0.34, 0.1, 0.18))
		if rc.randf() < 0.65:
			for sg: float in [-1.0, 1.0]:
				_deco(cb, p["paint"], sd, ou + sg * (w * 0.75 + 0.13), y0 + (s + tp) * 0.5, 0.03, Vector3(w * 0.5, tp - s, 0.05))
		if rc.randf() < (0.35 if k >= 1 else 0.25):
			_deco(cb, p["pot"], sd, ou, y0 + s + 0.1, 0.12, Vector3(w - 0.05, 0.2, 0.22), 32 | 1)
			_deco(cb, p["flower"], sd, ou, y0 + s + 0.27, 0.12, Vector3(w - 0.15, 0.14, 0.16), 32 | 1)


static func _dress_door(cb: Builder, ctx: Dictionary, sd: Dictionary, op: Dictionary, y0: float, k: int) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var n: Vector3 = sd["n"]
	var t: float = sd["t"]
	var bs := _bs(sd)
	var ou: float = op["u"]
	var w: float = op["w"]
	var tp: float = op["top"]
	var arched: bool = op["arch"]
	var wide: bool = op["k"] == "wide_door"
	var leaf_h := tp - (0.02 if arched else 0.05)
	# the door stands open, swung inwards against the jamb
	var leaves: Array = [-1.0, 1.0] if wide else [-1.0]
	var lw := w * 0.5 if wide else w
	for sg: float in leaves:
		var c := _wp(sd, ou + sg * (w * 0.5 - 0.03), y0 + leaf_h * 0.5) - n * (t * 0.5 + lw * 0.5)
		PB.box(cb.mb(p["paint"]), c, Vector3(0.05, leaf_h, lw - 0.04), bs, 0)
	var top_y := y0 + tp + (w * 0.5 if arched else 0.0)
	if ctx["style"] == "desert":
		for sg: float in [-1.0, 1.0]:
			_deco(cb, p["paint"], sd, ou + sg * (w * 0.5 + 0.06), y0 + tp * 0.5, 0.015, Vector3(0.12, tp, 0.03))
		if wide or rc.randf() < 0.35:
			_deco(cb, p["beam"], sd, ou, top_y + 0.3, 0.45, Vector3(w + 0.9, 0.08, 0.9))
		if k == 0 and rc.randf() < 0.6:
			_pot(cb, p, _wp(sd, ou + w * 0.5 + 0.5, 0.0) + n * (t * 0.5 + 0.3))
	else:
		var trm: Material = p["trim"]
		for sg: float in [-1.0, 1.0]:
			_deco(cb, trm, sd, ou + sg * (w * 0.5 + 0.07), y0 + tp * 0.5, 0.035, Vector3(0.14, tp, 0.07), 32 | 1)
		_deco(cb, trm, sd, ou, y0 + tp + 0.1, 0.045, Vector3(w + 0.42, 0.2, 0.09))
		if wide:
			_deco(cb, trm, sd, ou, y0 + tp + 0.45, 0.75, Vector3(w + 1.4, 0.16, 1.5))
		elif rc.randf() < 0.5:
			for sg: float in [-1.0, 1.0]:
				_deco(cb, p["dark"], sd, ou + sg * (w * 0.5 + 0.4), y0 + tp + 0.1, 0.08, Vector3(0.14, 0.26, 0.16))


static func _dress_shop(cb: Builder, ctx: Dictionary, sd: Dictionary, op: Dictionary, y0: float, i: int) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var n: Vector3 = sd["n"]
	var dir: Vector3 = sd["dir"]
	var t: float = sd["t"]
	var ou: float = op["u"]
	var w: float = op["w"]
	var tp: float = op["top"]
	var aw: Material = p["awn"] if i % 2 == 0 else p["awn2"]
	var desert: bool = ctx["style"] == "desert"
	if desert or rc.randf() < 0.6:
		# a striped cloth awning (on poles in the desert)
		var depth := 2.0 if desert else 1.4
		var drop := 0.5 if desert else 0.55
		var yw := y0 + FLOOR_H - 0.22
		var ang := atan2(drop, depth)
		var bs := Basis(dir, ang) * _bs(sd)
		var c := _wp(sd, ou, yw - drop * 0.5) + n * (t * 0.5 + depth * 0.5)
		PB.box(cb.mb(aw), c, Vector3(w + 0.8, 0.04, sqrt(depth * depth + drop * drop)), bs, 0)
		var yf := yw - drop
		_deco(cb, aw, sd, ou, yf - 0.13, depth - 0.01, Vector3(w + 0.8, 0.26, 0.02), 0)
		if desert:
			for sg: float in [-1.0, 1.0]:
				_deco(cb, p["beam"], sd, ou + sg * (w * 0.5 + 0.34), yf * 0.5, depth - 0.08, Vector3(0.08, yf, 0.08), 0)
			if rc.randf() < 0.7:
				var cu := ou + (w * 0.5 - 0.4) * (1.0 if rc.randf() < 0.5 else -1.0)
				_deco(cb, p["beam"], sd, cu, 0.2, 0.45, Vector3(0.62, 0.4, 0.46), 32 | 1)
				_deco(cb, p["flower"] if rc.randf() < 0.5 else p["leaf"], sd, cu, 0.46, 0.45, Vector3(0.54, 0.12, 0.38), 32 | 1)
	else:
		var sy := y0 + tp + (FLOOR_H - tp) * 0.5
		_deco(cb, p["sign"], sd, ou, sy, 0.04, Vector3(w + 0.5, 0.5, 0.08))
		var nl := 3 + rc.randi() % 4
		for j in nl:
			_deco(cb, p["trim"], sd, ou + (j - (nl - 1) * 0.5) * 0.34, sy, 0.09, Vector3(0.22, 0.28, 0.02))
	if not desert:
		for sg: float in [-1.0, 1.0]:
			_deco(cb, p["paint"], sd, ou + sg * (w * 0.5 + 0.07), y0 + tp * 0.5, 0.03, Vector3(0.14, tp, 0.06), 32 | 1)


static func _dress_balcony(cb: Builder, ctx: Dictionary, sd: Dictionary, op: Dictionary, y0: float) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var n: Vector3 = sd["n"]
	var t: float = sd["t"]
	var ou: float = op["u"]
	var w: float = op["w"]
	var tp: float = op["top"]
	var bw := w + 1.2
	var desert: bool = ctx["style"] == "desert"
	_deco(cb, p["wall"] if desert else p["trim"], sd, ou, y0 - 0.08, 0.45, Vector3(bw, 0.16, 0.9))
	if desert:
		_deco(cb, p["wall"], sd, ou, y0 + 0.45, 0.86, Vector3(bw, 0.9, 0.08), 0)
		for sg: float in [-1.0, 1.0]:
			_deco(cb, p["wall"], sd, ou + sg * (bw * 0.5 - 0.04), y0 + 0.45, 0.41, Vector3(0.08, 0.9, 0.82))
		_deco(cb, p["beam"], sd, ou, y0 + 0.93, 0.86, Vector3(bw + 0.04, 0.06, 0.12), 0)
		if rc.randf() < 0.6:
			for sg: float in [-1.0, 1.0]:
				_deco(cb, p["paint"], sd, ou + sg * (w * 0.75 + 0.06), y0 + tp * 0.5 + 0.2, 0.03, Vector3(w * 0.5, tp + 0.4, 0.05))
	else:
		var iron: Material = p["dark"]
		_deco(cb, iron, sd, ou, y0 + 1.0, 0.86, Vector3(bw, 0.05, 0.05), 0)
		_deco(cb, iron, sd, ou, y0 + 0.12, 0.86, Vector3(bw, 0.04, 0.04), 0)
		for j in 5:
			_deco(cb, iron, sd, ou - bw * 0.5 + 0.03 + j * (bw - 0.06) / 4.0, y0 + 0.56, 0.86, Vector3(0.035, 0.88, 0.035), 3)
		for sg: float in [-1.0, 1.0]:
			_deco(cb, iron, sd, ou + sg * (bw * 0.5 - 0.03), y0 + 1.0, 0.43, Vector3(0.05, 0.05, 0.86), 32)
		var trm: Material = p["trim"]
		for sg: float in [-1.0, 1.0]:
			_deco(cb, trm, sd, ou + sg * (w * 0.5 + 0.06), y0 + tp * 0.5, 0.03, Vector3(0.12, tp, 0.06), 32 | 1)
		_deco(cb, trm, sd, ou, y0 + tp + 0.09, 0.045, Vector3(w + 0.36, 0.18, 0.09))
		if rc.randf() < 0.6:
			_pot(cb, p, _wp(sd, ou + bw * 0.5 - 0.3, y0) + n * (t * 0.5 + 0.55))


static func _dress_arch(cb: Builder, ctx: Dictionary, sd: Dictionary, op: Dictionary, y0: float) -> void:
	var p: Dictionary = ctx["pal"]
	var ou: float = op["u"]
	var r: float = float(op["w"]) * 0.5
	var tp: float = op["top"]
	_deco(cb, p["trim"], sd, ou, y0 + tp + r + 0.12, 0.06, Vector3(0.45, 0.5, 0.12))
	for sg: float in [-1.0, 1.0]:
		_deco(cb, p["trim"], sd, ou + sg * (r + 0.2), y0 + tp - 0.08, 0.05, Vector3(0.4, 0.16, 0.1))


# ================================================================ building kinds
## The plinth: never breaks, the ground floor's floor.
static func _base(cb: Builder, ctx: Dictionary) -> void:
	var p: Dictionary = ctx["pal"]
	var w: float = ctx["w"]
	var d: float = ctx["d"]
	var pan := cb.begin("base", 0, HP["base"])
	var c := Vector3(0, (BASE_Y - 0.8) * 0.5, 0)
	var size := Vector3(w + 0.3, BASE_Y + 0.8, d + 0.3)
	PB.box(cb.mb(p["base"]), c, size, Basis(), 1)
	cb.col(c, size)
	cb.bounds(c, size)
	pan["mat"] = p["base"]
	cb.finish()


## Houses, shops and the tower: walls floor by floor, each floor's ceiling slab, then the parapets on top.
static func _block(cb: Builder, ctx: Dictionary) -> void:
	var kind: String = ctx["kind"]
	var kd: Dictionary = KINDS[kind]
	var p: Dictionary = ctx["pal"]
	var rs: RandomNumberGenerator = ctx["rs"]
	var nfl: int = ctx["floors"]
	var levels: PackedFloat32Array = ctx["levels"]
	var sides := _sides(ctx["w"], ctx["d"], ctx["t"])
	var pw: float = kd["pw"]
	ctx["roof_items"] = _plan_roof(ctx)
	for k in nfl:
		var y0: float = levels[k]
		var wm: Material = p["wall0"] if k == 0 else p["wall"]
		for sd: Dictionary in sides:
			var ln: float = sd["len"]
			var np := maxi(1, roundi(ln / pw))
			var pwid := ln / np
			for i in np:
				var u0 := -ln * 0.5 + i * pwid
				var op := _opening(_opening_kind(kind, k, int(sd["k"]), i, np, rs), ctx["style"])
				if not op.is_empty():
					op["u"] = u0 + pwid * 0.5
				var pan := _wall(cb, sd, u0, u0 + pwid, y0, FLOOR_H, op, k, wm)
				_dress(cb, ctx, sd, u0, u0 + pwid, y0, op, k, i, np)
				_add_post(ctx, sd, op, pan, y0, k)
				cb.finish()
		_slabs(cb, ctx, k)
		if k == nfl - 1:
			_parapets(cb, ctx, sides, k)
	_roof_posts(ctx, sides)


## The ceiling of floor k (level k + 1): a grid of slab pieces between the walls; the roof carries its clutter.
static func _slabs(cb: Builder, ctx: Dictionary, k: int) -> void:
	var p: Dictionary = ctx["pal"]
	var nfl: int = ctx["floors"]
	var lvl := k + 1
	var roof := lvl == nfl
	var y: float = (ctx["levels"] as PackedFloat32Array)[lvl]
	var w: float = ctx["w"]
	var d: float = ctx["d"]
	var t: float = ctx["t"]
	var x0 := -w * 0.5 + t
	var z0 := -d * 0.5 + t
	var nx := maxi(1, ceili((w - t * 2.0) / 5.6))
	var nz := maxi(1, ceili((d - t * 2.0) / 5.6))
	var sx := (w - t * 2.0) / nx
	var sz := (d - t * 2.0) / nz
	var mat: Material = p["roof"] if roof else p["floor"]
	var items: Array = ctx["roof_items"] if roof else []
	for iz in nz:
		for ix in nx:
			var rx := x0 + ix * sx
			var rz := z0 + iz * sz
			var c := Vector3(rx + sx * 0.5, y - SLAB_T * 0.5, rz + sz * 0.5)
			var pan := cb.begin("slab", k, HP["slab"])
			PB.box(cb.mb(mat), c, Vector3(sx, SLAB_T, sz), Basis(), 0)
			cb.col(c, Vector3(sx, SLAB_T, sz))
			cb.bounds(c, Vector3(sx, SLAB_T, sz))
			var rect := Rect2(rx, rz, sx, sz)
			pan["rect"] = rect
			pan["level"] = lvl
			pan["mat"] = mat
			for it: Dictionary in items:
				if rect.has_point(it["p"]):
					_clutter(cb, ctx, it, y)
			cb.finish()


static func _parapets(cb: Builder, ctx: Dictionary, sides: Array, k: int) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var y: float = (ctx["levels"] as PackedFloat32Array)[int(ctx["floors"])]
	var desert: bool = ctx["style"] == "desert"
	for sd: Dictionary in sides:
		var ln: float = sd["len"]
		var t: float = sd["t"]
		var npp := maxi(1, roundi(ln / 4.0))
		var pl := ln / npp
		var bs := _bs(sd)
		for i in npp:
			var u0 := -ln * 0.5 + i * pl
			var u1 := u0 + pl
			var uc := (u0 + u1) * 0.5
			var pan := cb.begin("parapet", k, HP["parapet"])
			var c := _wp(sd, uc, y + PARAPET_H * 0.5)
			PB.box(cb.mb(p["wall"]), c, Vector3(pl, PARAPET_H, t), bs, 1)
			_band(cb, p["trim"], sd, u0, u1, i, npp, y + PARAPET_H + 0.04, 0.08, 0.06, true)
			if desert:
				if rc.randf() < 0.4:
					_deco(cb, p["beam"], sd, uc + rc.randf_range(-pl * 0.3, pl * 0.3), y + 0.14, 0.25, Vector3(0.14, 0.12, 0.5))
				if int(sd["k"]) % 2 == 0 and (i == 0 or i == npp - 1):
					var mu := u0 + 0.3 if i == 0 else u1 - 0.3
					PB.box(cb.mb(p["wall"]), _wp(sd, mu, y + PARAPET_H + 0.26), Vector3(0.6, 0.36, t + 0.1), bs, 1)
			else:
				_band(cb, p["trim"], sd, u0, u1, i, npp, y + 0.12, 0.24, 0.14)
			cb.col(_wp(sd, uc, y + (PARAPET_H + 0.08) * 0.5), Vector3(pl, PARAPET_H + 0.08, t), bs)
			cb.bounds(c, Vector3(pl, PARAPET_H, t), bs)
			pan["n"] = sd["n"]
			pan["mat"] = p["wall"]
			cb.finish()


## Defenders on the roof: behind the parapet along every side, a step in from the corners.
static func _roof_posts(ctx: Dictionary, sides: Array) -> void:
	var nfl: int = ctx["floors"]
	var y: float = (ctx["levels"] as PackedFloat32Array)[nfl]
	var t: float = ctx["t"]
	var plist: Array = ctx["posts"]
	for sd: Dictionary in sides:
		var ln: float = sd["len"]
		var inner := ln - 2.0 * t if int(sd["k"]) % 2 == 0 else ln
		var span := inner - 2.4
		var cnt := maxi(1, floori(span / 3.2) + 1)
		var n: Vector3 = sd["n"]
		for j in cnt:
			var u := 0.0 if cnt == 1 else -span * 0.5 + span * j / (cnt - 1)
			plist.append({"pos": _wp(sd, u, y) - n * (t * 0.5 + POST_IN), "normal": n, "floor": nfl, "roof": true, "wall": -1, "at": "roof"})


## Roof clutter, placed clear of the parapet walkway (where the roof posts are).
static func _plan_roof(ctx: Dictionary) -> Array:
	var kind: String = ctx["kind"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var w: float = ctx["w"]
	var d: float = ctx["d"]
	var t: float = ctx["t"]
	var x0 := -w * 0.5 + t + 1.5
	var x1 := w * 0.5 - t - 1.5
	var z0 := -d * 0.5 + t + 1.5
	var z1 := d * 0.5 - t - 1.5
	var wants: Array
	if ctx["style"] == "desert":
		wants = {"house_s": ["hut", "pots", "tank"], "house_m": ["hut", "tank", "laundry", "dish"],
			"house_l": ["hut", "tank", "tank", "laundry", "dish", "pots"], "shops": ["hut", "tank", "tank", "dish", "laundry", "pots"],
			"tower": ["clock", "tank", "tank", "dish", "dish"]}.get(kind, [])
	else:
		wants = {"house_s": ["pergola", "pots", "chimney"], "house_m": ["hatch", "chimney", "chimney", "pots"],
			"house_l": ["hatch", "chimney", "chimney", "pots", "laundry"], "shops": ["hatch", "chimney", "chimney", "chimney", "vent", "vent"],
			"tower": ["clock", "tank", "antenna", "hatch"]}.get(kind, [])
	var radii := {"hut": 1.75, "clock": 2.5, "pergola": 1.9, "tank": 0.8, "dish": 0.6, "laundry": 1.6, "pots": 0.6,
		"chimney": 0.5, "hatch": 0.75, "antenna": 0.75, "vent": 0.6}
	var items := []
	for wnt: String in wants:
		var r: float = radii[wnt]
		for attempt in 30:
			var pt := Vector2.ZERO
			if wnt != "clock":
				pt = Vector2(rc.randf_range(x0 + r, maxf(x0 + r, x1 - r)), rc.randf_range(z0 + r, maxf(z0 + r, z1 - r)))
			var ok := pt.x + r <= x1 + 0.01 and pt.y + r <= z1 + 0.01
			for it: Dictionary in items:
				if pt.distance_to(it["p"]) < r + float(it["r"]) + 0.2:
					ok = false
			if ok:
				items.append({"k": wnt, "p": pt, "r": r, "rot": (rc.randi() % 4) * PI * 0.5})
				break
	return items


static func _clutter(cb: Builder, ctx: Dictionary, it: Dictionary, y: float) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	var desert: bool = ctx["style"] == "desert"
	var ip: Vector2 = it["p"]
	var o := Vector3(ip.x, y, ip.y)
	var rb := Basis(Vector3.UP, float(it["rot"]))
	match String(it["k"]):
		"hut":
			PB.box(cb.mb(p["wall"]), o + Vector3(0, 1.15, 0), Vector3(2.4, 2.3, 2.4), rb, 1)
			PB.box(cb.mb(p["trim"]), o + Vector3(0, 2.34, 0), Vector3(2.6, 0.08, 2.6), rb, 0)
			PB.box(cb.mb(p["paint"]), o + rb * Vector3(0, 1.0, 1.22), Vector3(0.9, 1.9, 0.04), rb, 32)
			cb.col(o + Vector3(0, 1.15, 0), Vector3(2.4, 2.3, 2.4), rb)
		"clock":
			var hh := 3.4
			PB.box(cb.mb(p["wall"]), o + Vector3(0, hh * 0.5, 0), Vector3(3.2, hh, 3.2), Basis(), 1)
			PB.box(cb.mb(p["trim"]), o + Vector3(0, hh + 0.06, 0), Vector3(3.5, 0.12, 3.5), Basis(), 0)
			if desert:
				for cx: float in [-1.45, 1.45]:
					for cz: float in [-1.45, 1.45]:
						PB.box(cb.mb(p["wall"]), o + Vector3(cx, hh + 0.32, cz), Vector3(0.5, 0.4, 0.5), Basis(), 1)
			else:
				var a := o + Vector3(0, hh + 1.9, 0)
				var e := 1.8
				var cs := [o + Vector3(-e, hh + 0.12, -e), o + Vector3(e, hh + 0.12, -e), o + Vector3(e, hh + 0.12, e), o + Vector3(-e, hh + 0.12, e)]
				for j in 4:
					var c0: Vector3 = cs[j]
					var c1: Vector3 = cs[(j + 1) % 4]
					var fn := (c1 - c0).cross(a - c0).normalized()
					if fn.y < 0.0:
						fn = -fn
					PB.tri_face(cb.mb(p["vault"]), c0, c1, a, fn)
				PB.cylinder(cb.mb(p["dark"]), a, a + Vector3(0, 1.2, 0), 0.03, 4, false)
			for sg: float in [-1.0, 1.0]:
				_clock(cb, p, o + Vector3(0, hh * 0.55, sg * 1.6), Vector3(0, 0, sg), 1.05)
			cb.col(o + Vector3(0, hh * 0.5, 0), Vector3(3.2, hh, 3.2))
		"tank":
			if desert:
				PB.box(cb.mb(p["metal"]), o + Vector3(0, 0.15, 0), Vector3(1.3, 0.3, 1.3), rb, 1)
				PB.cylinder(cb.mb(p["tank"]), o + Vector3(0, 0.3, 0), o + Vector3(0, 1.4, 0), 0.55, 10, true)
			else:
				for lx: float in [-0.65, 0.65]:
					for lz: float in [-0.65, 0.65]:
						PB.box(cb.mb(p["metal"]), o + Vector3(lx, 0.8, lz), Vector3(0.1, 1.6, 0.1), Basis(), 1)
				PB.cylinder(cb.mb(p["tank"]), o + Vector3(0, 1.6, 0), o + Vector3(0, 3.0, 0), 0.8, 12, true)
		"dish":
			var c := o + Vector3(0, 1.0, 0)
			PB.cylinder(cb.mb(p["metal"]), o, c, 0.04, 5, false)
			var dn := (rb * Vector3(0, 0.6, -0.8)).normalized()
			PB.cylinder(cb.mb(p["face"]), c, c + dn * 0.08, 0.45, 10, true)
		"laundry":
			for sg: float in [-1.0, 1.0]:
				PB.box(cb.mb(p["beam"]), o + rb * Vector3(sg * 1.5, 0.9, 0), Vector3(0.07, 1.8, 0.07), rb, 1)
			PB.box(cb.mb(p["dark"]), o + rb * Vector3(0, 1.76, 0), Vector3(3.0, 0.02, 0.02), rb, 0)
			var mats := [p["awn"], p["cloth"], p["flower"], p["awn2"]]
			for j in 4:
				PB.box(cb.mb(mats[j]), o + rb * Vector3(-1.05 + j * 0.7, 1.43, 0), Vector3(0.5, 0.62, 0.02), rb, 0)
		"pots":
			for j in 3:
				_pot(cb, p, o + rb * Vector3(-0.35 + j * 0.35, 0.0, (j % 2) * 0.3 - 0.15))
		"pergola":
			for px: float in [-1.5, 1.5]:
				for pz: float in [-1.1, 1.1]:
					PB.box(cb.mb(p["beam"]), o + rb * Vector3(px, 1.15, pz), Vector3(0.1, 2.3, 0.1), rb, 1)
			for pz: float in [-1.1, 1.1]:
				PB.box(cb.mb(p["beam"]), o + rb * Vector3(0, 2.36, pz), Vector3(3.3, 0.12, 0.12), rb, 0)
			for j in 6:
				PB.box(cb.mb(p["beam"]), o + rb * Vector3(-1.25 + j * 0.5, 2.46, 0), Vector3(0.08, 0.08, 2.6), rb, 0)
			if rc.randf() < 0.5:
				PB.box(cb.mb(p["awn"]), o + rb * Vector3(0, 2.53, 0), Vector3(3.2, 0.03, 2.4), rb, 0)
			PB.box(cb.mb(p["beam"]), o + Vector3(0, 0.75, 0), Vector3(1.0, 0.06, 0.7), rb, 0)
			PB.box(cb.mb(p["beam"]), o + Vector3(0, 0.36, 0), Vector3(0.1, 0.72, 0.1), rb, 1)
		"chimney":
			PB.box(cb.mb(p["brick"] if not desert else p["wall"]), o + Vector3(0, 0.7, 0), Vector3(0.7, 1.4, 0.55), rb, 1)
			PB.box(cb.mb(p["concrete"]), o + Vector3(0, 1.45, 0), Vector3(0.85, 0.1, 0.7), rb, 0)
		"hatch":
			PB.box(cb.mb(p["metal"]), o + Vector3(0, 0.22, 0), Vector3(1.0, 0.44, 1.0), rb, 1)
		"antenna":
			PB.cylinder(cb.mb(p["metal"]), o, o + Vector3(0, 3.2, 0), 0.035, 5, false)
			for ay: float in [2.6, 3.0]:
				PB.box(cb.mb(p["metal"]), o + Vector3(0, ay, 0), Vector3(1.4, 0.03, 0.03), rb, 0)
		"vent":
			PB.box(cb.mb(p["metal"]), o + Vector3(0, 0.35, 0), Vector3(1.0, 0.7, 0.6), rb, 1)
			PB.cylinder(cb.mb(p["dark"]), o + rb * Vector3(0, 0.38, -0.3), o + rb * Vector3(0, 0.38, -0.32), 0.24, 10, true)


## A clock face (cream, dark rim, hands at ten past ten) on a wall facing n.
static func _clock(cb: Builder, p: Dictionary, c: Vector3, n: Vector3, r: float) -> void:
	PB.cylinder(cb.mb(p["dark"]), c, c + n * 0.06, r + 0.12, 16, true)
	PB.cylinder(cb.mb(p["face"]), c + n * 0.06, c + n * 0.1, r, 16, true)
	var bs := Basis(Vector3.UP.cross(n), Vector3.UP, n)
	for hand: Vector3 in [Vector3(r * 0.55, 0.09, deg_to_rad(60.0)), Vector3(r * 0.85, 0.06, deg_to_rad(-60.0))]:
		var rot := Basis(n, hand.z)
		PB.box(cb.mb(p["dark"]), c + n * 0.12 + (rot * Vector3.UP) * hand.x * 0.5, Vector3(hand.y, hand.x, 0.03), rot * bs, 32)
	for j in 4:
		var rot := Basis(n, j * PI * 0.5)
		PB.box(cb.mb(p["dark"]), c + n * 0.11 + (rot * Vector3.UP) * r * 0.82, Vector3(0.08, 0.2, 0.02), rot * bs, 32)


## The market hall: arcades of big arches all round, gables front and back (a clock on the front one), a vaulted roof
## of tiles (temperate) or whitewash (desert) and market stalls inside.
static func _hall(cb: Builder, ctx: Dictionary) -> void:
	var p: Dictionary = ctx["pal"]
	var w: float = ctx["w"]
	var d: float = ctx["d"]
	var t: float = ctx["t"]
	var l0 := BASE_Y
	var l1 := BASE_Y + HALL_H
	var sides := _sides(w, d, t)
	for sd: Dictionary in sides:
		var ln: float = sd["len"]
		var np := maxi(1, roundi(ln / 4.0))
		var pw := ln / np
		for i in np:
			var u0 := -ln * 0.5 + i * pw
			var op := _opening("arch", ctx["style"])
			op["u"] = u0 + pw * 0.5
			var pan := _wall(cb, sd, u0, u0 + pw, l0, HALL_H, op, 0, p["wall0"])
			_dress_arch(cb, ctx, sd, op, l0)
			if int(sd["k"]) % 2 == 1:
				_band(cb, p["trim"], sd, u0, u0 + pw, i, np, l1 - 0.15, 0.3, 0.18)
			_add_post(ctx, sd, op, pan, l0, 0)
			cb.finish()
	var xs := w * 0.5 - t * 0.5
	var big_r := (xs * xs + VAULT_RISE * VAULT_RISE) / (2.0 * VAULT_RISE)
	var cy := l1 + VAULT_RISE - big_r
	for sk: int in [0, 2]:
		var sd: Dictionary = sides[sk]
		var ln: float = sd["len"]
		for i in 3:
			var u0 := -ln * 0.5 + i * ln / 3.0
			var pan := cb.begin("gable", 0, HP["gable"])
			_gable_piece(cb, ctx, sd, u0, u0 + ln / 3.0, l1, big_r + VAULT_T + 0.3, cy)
			if sk == 0 and i == 1:
				_clock(cb, p, _wp(sd, 0.0, l1 + 2.3) + (sd["n"] as Vector3) * t * 0.5, sd["n"], 1.0)
			pan["n"] = sd["n"]
			pan["mat"] = p["wall0"]
			cb.finish()
	var alpha := asin(xs / big_r)
	var zl := d * 0.5 - t
	var nz := 7
	for iz in nz:
		var z0 := -zl + iz * zl * 2.0 / nz
		var z1 := z0 + zl * 2.0 / nz
		for ia in 4:
			var a0 := -alpha + ia * alpha * 0.5
			var pan := cb.begin("roof", 0, HP["roof"])
			_vault_piece(cb, ctx, big_r, cy, a0, a0 + alpha * 0.5, z0, z1)
			pan["mat"] = p["vault"]
			cb.finish()
	for sp: Vector2 in [Vector2(-3.6, -7.5), Vector2(3.6, -7.5), Vector2(-3.6, 0.0), Vector2(3.6, 0.0), Vector2(-3.6, 7.5), Vector2(3.6, 7.5)]:
		var pan := cb.begin("prop", 0, HP["prop"])
		_stall(cb, ctx, Vector3(sp.x, l0, sp.y))
		pan["mat"] = p["beam"]
		cb.finish()


## A gable piece over the front or back wall: from y0 up to the circle of radius rg round (0, cy) (the vault's curve).
static func _gable_piece(cb: Builder, ctx: Dictionary, sd: Dictionary, u0: float, u1: float, y0: float, rg: float, cy: float) -> void:
	var p: Dictionary = ctx["pal"]
	var m := cb.mb(p["wall0"])
	var tm := cb.mb(p["trim"])
	var n: Vector3 = sd["n"]
	var dir: Vector3 = sd["dir"]
	var t: float = sd["t"]
	var hn := n * t * 0.5
	var cols := 4
	var ymax := 0.0
	for j in cols:
		var ua := lerpf(u0, u1, float(j) / cols)
		var ub := lerpf(u0, u1, float(j + 1) / cols)
		var ya := cy + sqrt(maxf(rg * rg - ua * ua, 0.0))
		var yb := cy + sqrt(maxf(rg * rg - ub * ub, 0.0))
		ymax = maxf(ymax, maxf(ya, yb))
		var pa := _wp(sd, ua, y0)
		var pb := _wp(sd, ub, y0)
		var qa := _wp(sd, ua, ya)
		var qb := _wp(sd, ub, yb)
		PB.quad_face(m, pa + hn, pb + hn, qb + hn, qa + hn, n)
		PB.quad_face(m, pa - hn, pb - hn, qb - hn, qa - hn, -n)
		var tn := (qb - qa).cross(n).normalized()
		if tn.y < 0.0:
			tn = -tn
		PB.quad_face(tm, qa + hn * 1.3, qb + hn * 1.3, qb - hn * 1.3, qa - hn * 1.3, tn)
	for e: Vector2 in [Vector2(u0, -1.0), Vector2(u1, 1.0)]:
		var ye := cy + sqrt(maxf(rg * rg - e.x * e.x, 0.0))
		var a := _wp(sd, e.x, y0)
		var b := _wp(sd, e.x, ye)
		PB.quad_face(m, a + hn, a - hn, b - hn, b + hn, dir * e.y)
	var bs := _bs(sd)
	var um := (u0 + u1) * 0.5
	for hv: Vector2 in [Vector2(u0, um), Vector2(um, u1)]:
		var ylo := minf(cy + sqrt(maxf(rg * rg - hv.x * hv.x, 0.0)), cy + sqrt(maxf(rg * rg - hv.y * hv.y, 0.0)))
		cb.col(_wp(sd, (hv.x + hv.y) * 0.5, (y0 + ylo) * 0.5), Vector3(hv.y - hv.x, ylo - y0, t), bs)
	cb.bounds(_wp(sd, um, (y0 + ymax) * 0.5), Vector3(u1 - u0, ymax - y0, t), bs)


## One piece of the barrel vault: angles a0..a1 (from straight up) round (0, cy), z0..z1 along the hall.
static func _vault_piece(cb: Builder, ctx: Dictionary, r: float, cy: float, a0: float, a1: float, z0: float, z1: float) -> void:
	var p: Dictionary = ctx["pal"]
	var mo := cb.mb(p["vault"])
	var mi := cb.mb(p["ceiling"])
	var ro := r + VAULT_T
	var segs := 3
	var ctr0 := Vector3(0, cy, z0)
	var ctr1 := Vector3(0, cy, z1)
	var zt := Vector3(0, 0, 1)
	for s in segs:
		var aa := lerpf(a0, a1, float(s) / segs)
		var ab := lerpf(a0, a1, float(s + 1) / segs)
		var da := Vector3(sin(aa), cos(aa), 0)
		var db := Vector3(sin(ab), cos(ab), 0)
		_quad_n(mo, [ctr0 + da * ro, ctr0 + db * ro, ctr1 + db * ro, ctr1 + da * ro], [da, db, db, da],
			[Vector2(z0, aa * ro), Vector2(z0, ab * ro), Vector2(z1, ab * ro), Vector2(z1, aa * ro)], zt)
		_quad_n(mi, [ctr0 + da * r, ctr0 + db * r, ctr1 + db * r, ctr1 + da * r], [-da, -db, -db, -da],
			[Vector2(z0, aa * r), Vector2(z0, ab * r), Vector2(z1, ab * r), Vector2(z1, aa * r)], zt)
		for ze: Vector2 in [Vector2(z0, -1.0), Vector2(z1, 1.0)]:
			var cz := Vector3(0, cy, ze.x)
			PB.quad_face(mi, cz + da * r, cz + db * r, cz + db * ro, cz + da * ro, Vector3(0, 0, ze.y))
	for ae: Vector2 in [Vector2(a0, -1.0), Vector2(a1, 1.0)]:
		var dv := Vector3(sin(ae.x), cos(ae.x), 0)
		var tn := Vector3(cos(ae.x), -sin(ae.x), 0) * ae.y
		PB.quad_face(mi, ctr0 + dv * r, ctr1 + dv * r, ctr1 + dv * ro, ctr0 + dv * ro, tn)
	# collision and damage box along the chord
	var rm := r + VAULT_T * 0.5
	var pa := Vector3(sin(a0), cos(a0), 0) * rm + Vector3(0, cy, 0)
	var pb := Vector3(sin(a1), cos(a1), 0) * rm + Vector3(0, cy, 0)
	var am := (a0 + a1) * 0.5
	var radial := Vector3(sin(am), cos(am), 0)
	var sag := rm * (1.0 - cos((a1 - a0) * 0.5))
	var x := (pb - pa).normalized()
	var bs := Basis(x, radial, x.cross(radial))
	var c := (pa + pb) * 0.5 + radial * sag * 0.5 + Vector3(0, 0, (z0 + z1) * 0.5)
	var size := Vector3(pa.distance_to(pb), VAULT_T + sag, z1 - z0)
	cb.col(c, size, bs)
	cb.bounds(c, size, bs)
	cb.cur["n"] = radial


static func _stall(cb: Builder, ctx: Dictionary, c: Vector3) -> void:
	var p: Dictionary = ctx["pal"]
	var rc: RandomNumberGenerator = ctx["rc"]
	PB.box(cb.mb(p["beam"]), c + Vector3(0, 0.45, 0), Vector3(1.1, 0.9, 2.6), Basis(), 1)
	var goods := [p["flower"], p["leaf"], p["pot"]]
	for j in 3:
		PB.box(cb.mb(goods[(j + rc.randi() % 3) % 3]), c + Vector3(0, 1.01, -0.85 + j * 0.85), Vector3(0.8, 0.22, 0.7), Basis(), 1)
	var sx := -1.0 if c.x < 0.0 else 1.0
	for pz: float in [-1.3, 1.3]:
		PB.box(cb.mb(p["beam"]), c + Vector3(sx * 0.7, 1.15, pz), Vector3(0.07, 2.3, 0.07), Basis(), 1)
	PB.box(cb.mb(p["awn"] if rc.randf() < 0.5 else p["awn2"]), c + Vector3(sx * 0.05, 2.33, 0), Vector3(1.7, 0.04, 3.0), Basis(Vector3(0, 0, 1), sx * 0.12), 0)
	cb.col(c + Vector3(0, 0.45, 0), Vector3(1.1, 0.9, 2.6))
	cb.bounds(c + Vector3(0, 1.2, 0), Vector3(1.7, 2.4, 3.0))


# ================================================================ the cached building data
static func _entry(kind: String, style: String, bseed: int) -> Dictionary:
	var key := "%s|%s|%d" % [kind, style, bseed]
	if _cache.has(key):
		return _cache[key]
	var kd: Dictionary = KINDS[kind]
	var ki := KIND_ORDER.find(kind)
	var rs := RandomNumberGenerator.new()
	rs.seed = bseed * 7919 + ki * 104729 + 17
	var rc := RandomNumberGenerator.new()
	rc.seed = bseed * 31337 + ki * 977 + (5 if style == "desert" else 11)
	var nfl: int = kd["floors"]
	var fh := HALL_H if kind == "hall" else FLOOR_H
	var levels := PackedFloat32Array()
	for k in nfl + 1:
		levels.append(BASE_Y + k * fh)
	var ctx := {"kind": kind, "style": style, "w": kd["w"], "d": kd["d"], "t": kd["t"], "floors": nfl, "levels": levels,
		"pal": _palette(style, kind, rc), "rs": rs, "rc": rc, "posts": [], "roof_items": []}
	var cb := Builder.new()
	_base(cb, ctx)
	if kind == "hall":
		_hall(cb, ctx)
	else:
		_block(cb, ctx)
	var e := _finalize(cb, ctx)
	e["seed"] = bseed
	e["fh"] = fh
	_cache[key] = e
	return e


static func _finalize(cb: Builder, ctx: Dictionary) -> Dictionary:
	var mats: Array = cb.parts.keys()
	var smap := {}
	var surfaces: Array = []
	var tris := 0
	for s in mats.size():
		var m: Material = mats[s]
		smap[m] = s
		var b: MB = cb.parts[m]
		surfaces.append({"mat": m, "arrays": _arrays(b.v, b.n, b.t, b.uv, PackedInt32Array()), "index": b.i,
			"vcount": b.v.size(), "stride": 2 if b.v.size() <= 65536 else 4})
		tris += int(b.i.size() / 3.0)
	var nfl: int = ctx["floors"]
	var panels: Array = cb.panels
	var centres := PackedVector3Array()
	var radii := PackedFloat32Array()
	var floor_panels: Array = []
	var wall_ids: Array = []
	for k in nfl:
		floor_panels.append([])
		wall_ids.append([])
	var height := 0.0
	var slabs_by_level := {}
	for pd: Dictionary in panels:
		var ptris := 0
		for r: Array in pd["ranges"]:
			r[0] = smap[r[0]]
			ptris += int(int(r[2]) / 3.0)
		pd["tris"] = ptris
		for bx: Array in pd["boxes"]:
			var sh := BoxShape3D.new()
			sh.size = bx[1]
			bx.append(sh)
		var dt: Transform3D = pd["dt"]
		var dh: Vector3 = pd["dh"]
		pd["dti"] = dt.affine_inverse()
		centres.append(dt.origin)
		radii.append(dh.length())
		height = maxf(height, dt.origin.y + dh.length())
		pd["wall"] = pd["type"] == "wall" or pd["type"] == "wall_open"
		if pd["type"] == "base":
			continue
		var f: int = pd["floor"]
		(floor_panels[f] as Array).append(pd["id"])
		if pd["wall"]:
			(wall_ids[f] as Array).append(pd["id"])
		if pd["type"] == "slab":
			if not slabs_by_level.has(pd["level"]):
				slabs_by_level[pd["level"]] = []
			(slabs_by_level[pd["level"]] as Array).append(pd["id"])
	# each floor's triangles are one block per surface (built floor by floor): keep them with local indices for the
	# falling pieces of a collapse
	var floor_ranges: Array = []
	var contiguous := true
	for k in nfl:
		var fr := []
		fr.resize(surfaces.size())
		for pid: int in floor_panels[k]:
			for r: Array in panels[pid]["ranges"]:
				var s: int = r[0]
				var i0: int = r[1]
				var i1: int = i0 + int(r[2])
				var v0: int = r[3]
				var v1: int = v0 + int(r[4])
				if fr[s] == null:
					fr[s] = [i0, i1, v0, v1, int(r[2])]
				else:
					var a: Array = fr[s]
					a[0] = mini(a[0], i0)
					a[1] = maxi(a[1], i1)
					a[2] = mini(a[2], v0)
					a[3] = maxi(a[3], v1)
					a[4] = int(a[4]) + int(r[2])
		for s in fr.size():
			if fr[s] == null:
				continue
			var a: Array = fr[s]
			if int(a[4]) != int(a[1]) - int(a[0]):
				contiguous = false
			var src: PackedInt32Array = surfaces[s]["index"]
			var loc := src.slice(a[0], a[1])
			var v0: int = a[2]
			for j in loc.size():
				loc[j] -= v0
			a.append(loc)
		floor_ranges.append(fr)
	# posts: which slab each stands on, which panel it looks out of
	var plist: Array = ctx["posts"]
	for j in plist.size():
		var post: Dictionary = plist[j]
		post["id"] = j
		post["slab"] = -1
		var pos: Vector3 = post["pos"]
		var lvl: int = nfl if post["roof"] else int(post["floor"])
		if lvl > 0:
			for sid: int in slabs_by_level.get(lvl, []):
				var rect: Rect2 = panels[sid]["rect"]
				if rect.has_point(Vector2(pos.x, pos.z)):
					post["slab"] = sid
					break
		if post["roof"]:
			var n: Vector3 = post["normal"]
			var probe := pos + n * (float(ctx["t"]) * 0.5 + POST_IN) + Vector3(0, 0.5, 0)
			for pd: Dictionary in panels:
				if pd["type"] != "parapet":
					continue
				var q: Vector3 = (pd["dti"] as Transform3D) * probe
				var dh: Vector3 = pd["dh"]
				if absf(q.x) <= dh.x + 0.01 and absf(q.y) <= dh.y + 0.01 and absf(q.z) <= dh.z + 0.01:
					post["wall"] = pd["id"]
					break
	var floor_mats := []
	for k in nfl:
		floor_mats.append((ctx["pal"] as Dictionary)["wall0" if k == 0 else "wall"])
	return {"kind": ctx["kind"], "style": ctx["style"], "w": ctx["w"], "d": ctx["d"], "t": ctx["t"], "floors": nfl,
		"levels": ctx["levels"], "height": height, "surfaces": surfaces, "panels": panels, "centres": centres, "radii": radii,
		"floor_panels": floor_panels, "wall_ids": wall_ids, "floor_ranges": floor_ranges, "posts": plist, "tris": tris,
		"pal": ctx["pal"], "floor_mats": floor_mats, "contiguous": contiguous}


static func _new_mesh(e: Dictionary) -> ArrayMesh:
	var m := ArrayMesh.new()
	for sd: Dictionary in e["surfaces"]:
		var arr: Array = (sd["arrays"] as Array).duplicate()
		arr[Mesh.ARRAY_INDEX] = sd["index"]
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(m.get_surface_count() - 1, sd["mat"])
	return m


# ================================================================ public API
## A new building of `kind` (KIND_ORDER) for `biome`; `bseed` varies colours and details (same kind + seed = same
## panel ids). Origin = the middle of the footprint at ground level, front (street side) towards -Z.
static func build(kind: String, biome: String, bseed: int) -> Node3D:
	if not KINDS.has(kind):
		push_warning("city_buildings: unknown kind %s" % kind)
		kind = "house_m"
	var style := style_of(biome)
	var e := _entry(kind, style, bseed)
	var root := Node3D.new()
	root.name = "City_" + kind
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	var mesh := _new_mesh(e)
	mi.mesh = mesh
	root.add_child(mi)
	var body := StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	var cols: Array = []
	var hp: Array = []
	var alive: Array = []
	for pd: Dictionary in e["panels"]:
		var list: Array = []
		for bx: Array in pd["boxes"]:
			var cs := CollisionShape3D.new()
			cs.shape = bx[2]
			cs.transform = bx[0]
			body.add_child(cs)
			list.append(cs)
		cols.append(list)
		hp.append(float(pd["hp"]))
		alive.append(1)
	root.add_child(body)
	var rng := RandomNumberGenerator.new()
	rng.seed = bseed * 13 + 1
	var strides := []
	for sd: Dictionary in e["surfaces"]:
		strides.append(sd["stride"])
	var st := {"e": e, "mesh": mesh, "strides": strides, "body": body, "cols": cols, "hp": hp, "alive": alive,
		"debris": [], "mm": {}, "anim": {}, "collapse_from": -1, "active": false, "rubble": null, "rubble_cols": [], "rng": rng}
	var w: float = e["w"]
	var d: float = e["d"]
	root.set_meta("cb_state", st)
	root.set_meta("city_building", true)
	root.set_meta("kind", kind)
	root.set_meta("style", style)
	root.set_meta("radius", Vector2(w, d).length() * 0.5)
	root.set_meta("size", Vector2(w, d))
	root.set_meta("floors", int(e["floors"]))
	root.set_meta("floor_h", float(e["fh"]))
	root.set_meta("height", mesh.get_aabb().end.y)
	root.set_meta("overhang", OVERHANG)
	return root


## Where defenders stand (local to the building): just inside window, balcony, shop and arch openings on every floor,
## and behind the roof parapet. pos = the soldier's feet (on the floor), normal = outwards (where he looks), floor
## (roof posts: floor = floors), roof, id (stable), slab (the panel under him, -1 = plinth), wall (the opening or the
## parapet in front of him), at (window/balcony/shop/arch/roof). Only posts still standing are returned.
static func posts(b: Node3D) -> Array:
	var st := _state(b)
	if st.is_empty():
		return []
	var e: Dictionary = st["e"]
	var alive: Array = st["alive"]
	var cf: int = st["collapse_from"]
	var out := []
	for post: Dictionary in e["posts"]:
		if cf >= 0 and int(post["floor"]) >= cf:
			continue
		var sl: int = post["slab"]
		if sl >= 0 and int(alive[sl]) != 1:
			continue
		out.append(post.duplicate())
	return out


## A blast: panels within `radius` of world_pos lose dmg x (1 - distance / radius) (distance to the panel's box, so a
## panel hit right at the point takes it all). Broken panels vanish (mesh and collision) and fly off as debris.
## collapse_from = the lowest floor that has lost its support (-1 = none): call collapse() with it.
static func damage(b: Node3D, world_pos: Vector3, radius: float, dmg: float) -> Dictionary:
	var out := {"broken": PackedInt32Array(), "collapse_from": -1}
	var st := _state(b)
	if st.is_empty() or radius <= 0.0 or dmg <= 0.0:
		return out
	var e: Dictionary = st["e"]
	var lp := _local(b, world_pos)
	if absf(lp.x) > float(e["w"]) * 0.5 + radius + 1.0 or absf(lp.z) > float(e["d"]) * 0.5 + radius + 1.0 \
			or lp.y < -radius - 1.0 or lp.y > float(e["height"]) + radius:
		return out
	var centres: PackedVector3Array = e["centres"]
	var radii: PackedFloat32Array = e["radii"]
	var panels: Array = e["panels"]
	var alive: Array = st["alive"]
	var hp: Array = st["hp"]
	var broken := PackedInt32Array()
	for pid in centres.size():
		if int(alive[pid]) != 1 or centres[pid].distance_to(lp) > radius + radii[pid]:
			continue
		var pd: Dictionary = panels[pid]
		if pd["type"] == "base":
			continue
		var q: Vector3 = (pd["dti"] as Transform3D) * lp
		var hh: Vector3 = pd["dh"]
		var dist := Vector3(maxf(absf(q.x) - hh.x, 0.0), maxf(absf(q.y) - hh.y, 0.0), maxf(absf(q.z) - hh.z, 0.0)).length()
		if dist >= radius:
			continue
		hp[pid] = float(hp[pid]) - dmg * (1.0 - dist / radius)
		if float(hp[pid]) <= 0.0:
			broken.append(pid)
	for pid in broken:
		_break(st, pid, lp, true, true)
	out["broken"] = broken
	out["collapse_from"] = unsupported_floor(b)
	return out


## Apply known breaks (Wi-Fi friends replay the host's; late joiners with quiet = true: no debris).
static func break_panels(b: Node3D, ids: PackedInt32Array, quiet: bool = false) -> void:
	var st := _state(b)
	if st.is_empty():
		return
	var n: int = (st["alive"] as Array).size()
	var panels: Array = (st["e"] as Dictionary)["panels"]
	for pid in ids:
		if pid < 0 or pid >= n or panels[pid]["type"] == "base":
			continue
		_break(st, pid, Vector3.ZERO, false, not quiet)


## The lowest floor (still standing) that has lost SUPPORT_LOSS or more of its walls, or -1.
static func unsupported_floor(b: Node3D) -> int:
	var st := _state(b)
	if st.is_empty():
		return -1
	var e: Dictionary = st["e"]
	var alive: Array = st["alive"]
	var cf: int = st["collapse_from"]
	var lim: int = e["floors"] if cf < 0 else cf
	for k in lim:
		var ids: Array = e["wall_ids"][k]
		if ids.is_empty():
			continue
		var lost := 0
		for pid: int in ids:
			if int(alive[pid]) != 1:
				lost += 1
		if float(lost) >= float(ids.size()) * SUPPORT_LOSS:
			return k
	return -1


## Start the crumble: floors from_floor and up drop and pancake down over ~2-3 s (run by update()), ending as a rubble
## heap with its own low collision. Their panels' collision goes at once. instant = straight to the rubble.
static func collapse(b: Node3D, from_floor: int, instant: bool = false) -> void:
	var st := _state(b)
	if st.is_empty():
		return
	var e: Dictionary = st["e"]
	var nfl: int = e["floors"]
	var f := clampi(from_floor, 0, nfl - 1)
	var cur: int = st["collapse_from"]
	if cur >= 0 and f >= cur:
		return
	if not (st["anim"] as Dictionary).is_empty():
		_finish_collapse(b, st)
	var top := (nfl if cur < 0 else cur) - 1
	var alive: Array = st["alive"]
	var levels: PackedFloat32Array = e["levels"]
	var rng: RandomNumberGenerator = st["rng"]
	var mesh: ArrayMesh = st["mesh"]
	var strides: Array = st["strides"]
	var groups := []
	for k in range(f, top + 1):
		var node: Node3D = null
		if not instant:
			var fm := _floor_mesh(e, st, k)
			if fm.get_surface_count() > 0:
				node = Node3D.new()
				node.name = "Fall%d" % k
				node.position = Vector3(0, levels[k], 0)
				var mi := MeshInstance3D.new()
				mi.mesh = fm
				mi.position = Vector3(0, -levels[k], 0)
				node.add_child(mi)
				b.add_child(node)
		for pid: int in e["floor_panels"][k]:
			if int(alive[pid]) == 1:
				alive[pid] = 2
				_free_cols(st, pid)
		var fr: Array = e["floor_ranges"][k]
		for s in fr.size():
			if fr[s] != null:
				_blank(mesh, strides[s], s, fr[s][0], int(fr[s][1]) - int(fr[s][0]))
		groups.append({"node": node, "k": k, "y": levels[k], "v": 0.0, "landed": false, "sq": 0.0,
			"spin": Vector3(rng.randf_range(-0.06, 0.06), 0.0, rng.randf_range(-0.06, 0.06)),
			"drift": Vector2(rng.randf_range(-0.4, 0.4), rng.randf_range(-0.4, 0.4))})
	# the rubble of an earlier collapse rides down on the top floor
	var old: Node3D = st["rubble"]
	_free_rubble_cols(st)
	st["rubble"] = null
	if old != null and is_instance_valid(old):
		var top_node: Node3D = groups.back()["node"] if not groups.is_empty() else null
		b.remove_child(old)
		if instant or top_node == null:
			old.queue_free()
		else:
			top_node.add_child(old)
			old.position -= top_node.position
	if f == 0 and int(alive[0]) == 1:
		# the plinth goes under the heap
		alive[0] = 2
		_free_cols(st, 0)
		for r: Array in (e["panels"][0] as Dictionary)["ranges"]:
			_blank(mesh, strides[r[0]], r[0], r[1], r[2])
	st["collapse_from"] = f
	if instant:
		var rub := _make_rubble(b, st, f)
		st["rubble"] = rub
		_add_rubble_cols(st, rub)
		return
	st["anim"] = {"t": 0.0, "groups": groups, "pile": levels[f], "rumbled": false, "phase": 0, "pt": 0.0, "from": f, "last": 0.0}
	st["active"] = true
	# bits falling off the edges as it starts to go
	var w: float = e["w"]
	var d: float = e["d"]
	for j in 10:
		var lvl: float = levels[rng.randi_range(f, top)] + rng.randf_range(0.5, float(e["fh"]))
		var edge := _edge_point(rng, w, d)
		_add_chunk(st, Vector3(edge.x, lvl, edge.y), Vector3(edge.x, 0, edge.y).normalized() * rng.randf_range(1.0, 3.0),
			Vector3(rng.randf_range(0.3, 0.7), rng.randf_range(0.2, 0.5), rng.randf_range(0.3, 0.6)), e["floor_mats"][f])


## Run debris and collapses: call every frame. Returns events {"e": "dust" | "rumble", "p": world position}.
static func update(b: Node3D, dt: float) -> Array:
	var st := _state(b)
	if st.is_empty() or not st["active"]:
		return []
	var ev := []
	if not (st["anim"] as Dictionary).is_empty():
		_update_collapse(b, st, dt, ev)
	if not (st["debris"] as Array).is_empty() or not (st["mm"] as Dictionary).is_empty():
		_update_debris(b, st, dt)
	st["active"] = not (st["anim"] as Dictionary).is_empty() or not (st["debris"] as Array).is_empty()
	return ev


## Share of panels still standing (0..1; the plinth does not count).
static func integrity(b: Node3D) -> float:
	var st := _state(b)
	if st.is_empty():
		return 0.0
	var alive: Array = st["alive"]
	var up := 0
	for i in range(1, alive.size()):
		if int(alive[i]) == 1:
			up += 1
	return float(up) / maxf(1.0, float(alive.size() - 1))


## The whole building has come down (its collapse has started from the ground floor).
static func is_down(b: Node3D) -> bool:
	var st := _state(b)
	return not st.is_empty() and int(st["collapse_from"]) == 0


## Floors still standing (= floors until a collapse).
static func floors_standing(b: Node3D) -> int:
	var st := _state(b)
	if st.is_empty():
		return 0
	var cf: int = st["collapse_from"]
	return int((st["e"] as Dictionary)["floors"]) if cf < 0 else cf


## Ids of the standing panels of floor f (walls, its ceiling slab, the parapets for the top floor).
static func panels_on_floor(b: Node3D, f: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var st := _state(b)
	if st.is_empty():
		return out
	var e: Dictionary = st["e"]
	if f < 0 or f >= int(e["floors"]):
		return out
	var alive: Array = st["alive"]
	for pid: int in e["floor_panels"][f]:
		if int(alive[pid]) == 1:
			out.append(pid)
	return out


## Everything a late joiner needs: {"broken": ids, "collapse_from": floor or -1}. set_state() applies it quietly.
static func get_state(b: Node3D) -> Dictionary:
	var out := {"broken": PackedInt32Array(), "collapse_from": -1}
	var st := _state(b)
	if st.is_empty():
		return out
	var alive: Array = st["alive"]
	var br := PackedInt32Array()
	for i in alive.size():
		if int(alive[i]) == 0:
			br.append(i)
	out["broken"] = br
	out["collapse_from"] = st["collapse_from"]
	return out


static func set_state(b: Node3D, s: Dictionary) -> void:
	break_panels(b, PackedInt32Array(s.get("broken", PackedInt32Array())), true)
	var cf := int(s.get("collapse_from", -1))
	if cf >= 0:
		collapse(b, cf, true)


## Debris or a collapse still moving (update() has work to do).
static func busy(b: Node3D) -> bool:
	var st := _state(b)
	return not st.is_empty() and bool(st["active"])


## Triangles of the standing panels (the whole building as built: get_meta("cb_state")["e"]["tris"]).
static func triangles(b: Node3D) -> int:
	var st := _state(b)
	if st.is_empty():
		return 0
	var alive: Array = st["alive"]
	var panels: Array = (st["e"] as Dictionary)["panels"]
	var n := 0
	for i in alive.size():
		if int(alive[i]) == 1:
			n += int(panels[i]["tris"])
	return n


# ================================================================ breaking
static func _state(b: Node3D) -> Dictionary:
	if b == null or not is_instance_valid(b) or not b.has_meta("cb_state"):
		return {}
	return b.get_meta("cb_state")


static func _local(b: Node3D, wp: Vector3) -> Vector3:
	var xf: Transform3D = b.global_transform if b.is_inside_tree() else b.transform
	return xf.affine_inverse() * wp


static func _world(b: Node3D, lp: Vector3) -> Vector3:
	var xf: Transform3D = b.global_transform if b.is_inside_tree() else b.transform
	return xf * lp


## Turn triangles i0..i0+cnt of surface s into nothing (all indices 0) without rebuilding the mesh.
static func _blank(mesh: ArrayMesh, stride: int, s: int, i0: int, cnt: int) -> void:
	if cnt <= 0 or mesh == null:
		return
	var z := PackedByteArray()
	z.resize(cnt * stride)
	RenderingServer.mesh_surface_update_index_region(mesh.get_rid(), s, i0 * stride, z)


static func _free_cols(st: Dictionary, pid: int) -> void:
	var cols: Array = st["cols"]
	for cs in cols[pid]:
		if is_instance_valid(cs):
			(cs as Node).free()
	cols[pid] = []


static func _break(st: Dictionary, pid: int, from: Vector3, has_from: bool, fx: bool) -> void:
	var alive: Array = st["alive"]
	if int(alive[pid]) != 1:
		return
	alive[pid] = 0
	(st["hp"] as Array)[pid] = 0.0
	var pd: Dictionary = (st["e"] as Dictionary)["panels"][pid]
	var mesh: ArrayMesh = st["mesh"]
	var strides: Array = st["strides"]
	for r: Array in pd["ranges"]:
		_blank(mesh, strides[r[0]], r[0], r[1], r[2])
	_free_cols(st, pid)
	if fx:
		_debris_from(st, pd, from, has_from)


# ================================================================ debris (no physics: animated here)
static func _chunk_mesh() -> ArrayMesh:
	if _chunk:
		return _chunk
	var m := MB.new()
	PB.box(m, Vector3.ZERO, Vector3.ONE, Basis(), 0)
	var v := m.v
	for i in v.size():
		var p := v[i]
		var hx := fposmod(sin(p.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453, 1.0)
		var hy := fposmod(sin(p.dot(Vector3(39.346, 11.135, 83.155))) * 24634.6345, 1.0)
		var hz := fposmod(sin(p.dot(Vector3(73.156, 52.235, 9.151))) * 63546.2345, 1.0)
		v[i] = p + (Vector3(hx, hy, hz) - Vector3(0.5, 0.5, 0.5)) * 0.3
	_chunk = ArrayMesh.new()
	_chunk.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _arrays(v, m.n, m.t, m.uv, m.i))
	return _chunk


static func _edge_point(rng: RandomNumberGenerator, w: float, d: float) -> Vector2:
	var side := rng.randi() % 4
	var u := rng.randf_range(-0.5, 0.5)
	match side:
		0:
			return Vector2(u * w, -d * 0.5)
		1:
			return Vector2(w * 0.5, u * d)
		2:
			return Vector2(u * w, d * 0.5)
	return Vector2(-w * 0.5, u * d)


static func _add_chunk(st: Dictionary, p: Vector3, v: Vector3, size: Vector3, mat: Material) -> void:
	var list: Array = st["debris"]
	if list.size() >= DEBRIS_MAX or mat == null:
		return
	var rng: RandomNumberGenerator = st["rng"]
	var a := rng.randf() * TAU
	var c := rng.randf_range(-1.0, 1.0)
	var s := sqrt(1.0 - c * c)
	list.append({"p": p, "v": v, "s": size, "m": mat, "ax": Vector3(cos(a) * s, c, sin(a) * s), "a": rng.randf() * TAU,
		"w": rng.randf_range(-7.0, 7.0), "life": rng.randf_range(2.4, 3.2)})
	st["active"] = true


static func _debris_from(st: Dictionary, pd: Dictionary, from: Vector3, has_from: bool) -> void:
	var rng: RandomNumberGenerator = st["rng"]
	var dt: Transform3D = pd["dt"]
	var dh: Vector3 = pd["dh"]
	var n: Vector3 = pd["n"]
	var kind: String = pd["type"]
	var cnt := 3 if kind == "parapet" or kind == "prop" else (5 if kind == "slab" or kind == "roof" else 4)
	for k in cnt:
		var lp := dt * Vector3(rng.randf_range(-dh.x, dh.x), rng.randf_range(-dh.y, dh.y), rng.randf_range(-dh.z, dh.z))
		var away: Vector3 = (lp - from).normalized() if has_from and lp.distance_to(from) > 0.05 else n
		var dv := (away * 0.6 + n * 0.5 + Vector3.UP * rng.randf_range(0.1, 0.6)).normalized()
		_add_chunk(st, lp, dv * rng.randf_range(2.5, 8.0),
			Vector3(rng.randf_range(0.3, 0.8), rng.randf_range(0.2, 0.55), rng.randf_range(0.25, 0.7)), pd["mat"])


static func _mm_for(b: Node3D, st: Dictionary, mat: Material) -> MultiMeshInstance3D:
	var mm: Dictionary = st["mm"]
	if mm.has(mat):
		return mm[mat]
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Debris%d" % mm.size()
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.mesh = _chunk_mesh()
	m.instance_count = DEBRIS_PER_MAT
	m.visible_instance_count = 0
	mmi.multimesh = m
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.add_child(mmi)
	mm[mat] = mmi
	return mmi


static func _update_debris(b: Node3D, st: Dictionary, dt: float) -> void:
	var list: Array = st["debris"]
	var i := 0
	while i < list.size():
		var c: Dictionary = list[i]
		var life: float = float(c["life"]) - dt
		if life <= 0.0:
			list[i] = list[list.size() - 1]
			list.pop_back()
			continue
		c["life"] = life
		var v: Vector3 = c["v"]
		v.y -= 9.8 * dt
		var p: Vector3 = (c["p"] as Vector3) + v * dt
		var s: Vector3 = c["s"]
		var floor_y := s.y * 0.4 - 0.05
		if p.y < floor_y:
			p.y = floor_y
			if v.y < 0.0:
				v = Vector3(v.x * 0.55, -v.y * 0.25, v.z * 0.55)
				c["w"] = float(c["w"]) * 0.5
		c["p"] = p
		c["v"] = v
		c["a"] = float(c["a"]) + float(c["w"]) * dt
		i += 1
	var counts := {}
	for c: Dictionary in list:
		var mmi := _mm_for(b, st, c["m"])
		var n: int = counts.get(mmi, 0)
		if n >= DEBRIS_PER_MAT:
			continue
		var k := clampf(float(c["life"]) / 0.4, 0.02, 1.0)
		var basis := Basis(c["ax"] as Vector3, float(c["a"])) * Basis.from_scale((c["s"] as Vector3) * k)
		mmi.multimesh.set_instance_transform(n, Transform3D(basis, c["p"] as Vector3))
		counts[mmi] = n + 1
	var mm: Dictionary = st["mm"]
	for mat in mm:
		var mmi: MultiMeshInstance3D = mm[mat]
		mmi.multimesh.visible_instance_count = counts.get(mmi, 0)
	if list.is_empty():
		for mat in mm:
			(mm[mat] as Node).queue_free()
		mm.clear()


# ================================================================ collapsing
## The standing panels of floor k as their own mesh (local indices kept from the build), for the falling piece.
static func _floor_mesh(e: Dictionary, st: Dictionary, k: int) -> ArrayMesh:
	var out := ArrayMesh.new()
	var fr: Array = e["floor_ranges"][k]
	var surfs: Array = e["surfaces"]
	var gmap := {}
	for s in fr.size():
		if fr[s] == null:
			continue
		var a: Array = fr[s]
		var src: Array = surfs[s]["arrays"]
		var v0: int = a[2]
		var v1: int = a[3]
		var arr := _arrays((src[Mesh.ARRAY_VERTEX] as PackedVector3Array).slice(v0, v1),
			(src[Mesh.ARRAY_NORMAL] as PackedVector3Array).slice(v0, v1),
			(src[Mesh.ARRAY_TANGENT] as PackedFloat32Array).slice(v0 * 4, v1 * 4),
			(src[Mesh.ARRAY_TEX_UV] as PackedVector2Array).slice(v0, v1), a[5])
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, surfs[s]["mat"])
		gmap[s] = out.get_surface_count() - 1
	var alive: Array = st["alive"]
	for pid: int in e["floor_panels"][k]:
		if int(alive[pid]) == 1:
			continue
		for r: Array in e["panels"][pid]["ranges"]:
			var s: int = r[0]
			if gmap.has(s):
				_blank(out, 2, gmap[s], int(r[1]) - int(fr[s][0]), r[2])
	return out


static func _update_collapse(b: Node3D, st: Dictionary, dt: float, ev: Array) -> void:
	var a: Dictionary = st["anim"]
	var e: Dictionary = st["e"]
	var rng: RandomNumberGenerator = st["rng"]
	var fh: float = e["fh"]
	a["t"] = float(a["t"]) + dt
	var t: float = a["t"]
	if not a["rumbled"]:
		a["rumbled"] = true
		ev.append({"e": "rumble", "p": _world(b, Vector3(0, float((e["levels"] as PackedFloat32Array)[int(a["from"])]) + 2.0, 0))})
	if st["rubble"] == null and t >= 0.12:
		_ensure_rubble(b, st)       # a few frames after the start, so the two costs don't land in one frame
	var groups: Array = a["groups"]
	if int(a["phase"]) == 0:
		var all_down := true
		for g: Dictionary in groups:
			var node: Node3D = g["node"]
			if not g["landed"]:
				all_down = false
				if t < SHAKE_T:
					if node:
						node.position = Vector3(rng.randf_range(-0.05, 0.05), g["y"], rng.randf_range(-0.05, 0.05))
					continue
				g["v"] = float(g["v"]) + 9.0 * dt
				g["y"] = float(g["y"]) - float(g["v"]) * dt
				if float(g["y"]) <= float(a["pile"]):
					g["y"] = a["pile"]
					g["landed"] = true
					a["pile"] = float(a["pile"]) + fh * SQUASH
					a["last"] = t
					_land(b, st, float(g["y"]), ev)
				if node:
					var fall := clampf((t - SHAKE_T) * 0.5, 0.0, 1.0)
					var dr: Vector2 = g["drift"]
					node.position = Vector3(dr.x * fall, g["y"], dr.y * fall)
					node.rotation += (g["spin"] as Vector3) * dt
			else:
				g["sq"] = float(g["sq"]) + dt
				if node:
					node.scale.y = lerpf(1.0, SQUASH, ease(clampf(float(g["sq"]) / 0.35, 0.0, 1.0), 0.4))
		if all_down and t - float(a["last"]) > 0.45:
			a["phase"] = 1
			a["pt"] = 0.0
			_ensure_rubble(b, st)
			var rub: Node3D = st["rubble"]
			if rub:
				rub.visible = true
				rub.scale.y = 0.15
	else:
		a["pt"] = float(a["pt"]) + dt
		var k := clampf(float(a["pt"]) / 0.6, 0.0, 1.0)
		var rub: Node3D = st["rubble"]
		if rub:
			rub.scale.y = lerpf(0.15, 1.0, ease(k, 0.5))
		for g: Dictionary in groups:
			var node: Node3D = g["node"]
			if node:
				node.scale.y = lerpf(SQUASH, 0.02, k)
		if k >= 1.0:
			ev.append({"e": "dust", "p": _world(b, Vector3(0, float((e["levels"] as PackedFloat32Array)[int(a["from"])]) + 1.0, 0))})
			_finish_collapse(b, st)


## A floor hit the pile: dust and bits thrown out.
static func _land(b: Node3D, st: Dictionary, y: float, ev: Array) -> void:
	var e: Dictionary = st["e"]
	var rng: RandomNumberGenerator = st["rng"]
	var w: float = e["w"]
	var d: float = e["d"]
	ev.append({"e": "dust", "p": _world(b, Vector3(0, y + 0.6, 0))})
	for j in 2:
		ev.append({"e": "dust", "p": _world(b, Vector3((1.0 if rng.randf() < 0.5 else -1.0) * w * 0.45, y + 0.3,
			(1.0 if rng.randf() < 0.5 else -1.0) * d * 0.45))})
	var mat: Material = e["floor_mats"][0]
	for j in 10:
		var edge := _edge_point(rng, w, d)
		var out := Vector3(edge.x, 0, edge.y).normalized()
		_add_chunk(st, Vector3(edge.x, y + 0.5, edge.y), out * rng.randf_range(3.0, 7.0) + Vector3.UP * rng.randf_range(1.0, 4.0),
			Vector3(rng.randf_range(0.3, 0.9), rng.randf_range(0.2, 0.6), rng.randf_range(0.3, 0.8)), mat)


static func _finish_collapse(b: Node3D, st: Dictionary) -> void:
	var a: Dictionary = st["anim"]
	for g: Dictionary in a.get("groups", []):
		var node: Node3D = g["node"]
		if node and is_instance_valid(node):
			b.remove_child(node)
			node.queue_free()
	_ensure_rubble(b, st)
	var rub: Node3D = st["rubble"]
	if rub:
		rub.visible = true
		rub.scale = Vector3.ONE
		_add_rubble_cols(st, rub)
	st["anim"] = {}


static func _ensure_rubble(b: Node3D, st: Dictionary) -> void:
	if st["rubble"] != null or int(st["collapse_from"]) < 0:
		return
	var rub := _make_rubble(b, st, st["collapse_from"])
	rub.visible = false
	st["rubble"] = rub


static func _add_rubble_cols(st: Dictionary, rub: Node3D) -> void:
	var body: StaticBody3D = st["body"]
	var list: Array = st["rubble_cols"]
	if not list.is_empty():
		return
	for sh: Array in rub.get_meta("shapes", []):
		var cs := CollisionShape3D.new()
		cs.name = "RubbleShape%d" % list.size()
		cs.shape = sh[0]
		cs.transform = sh[1]
		body.add_child(cs)
		list.append(cs)


static func _free_rubble_cols(st: Dictionary) -> void:
	for cs in st["rubble_cols"]:
		if is_instance_valid(cs):
			(cs as Node).free()
	st["rubble_cols"] = []


static func _mound(x: float, z: float, hw: float, hd: float, hh: float, ph: Vector3, lumps: Array) -> float:
	var e := pow(pow(absf(x) / hw, 4.0) + pow(absf(z) / hd, 4.0), 0.25)
	if e >= 1.0:
		return -0.2
	var h := hh * (1.0 - pow(e, 2.2)) * (0.78 + 0.14 * sin(x * 1.7 + ph.x) * sin(z * 1.3 + ph.y) + 0.08 * sin(x * 3.1 + z * 2.3 + ph.z))
	for l: Vector4 in lumps:
		var d2 := (x - l.x) * (x - l.x) + (z - l.y) * (z - l.y)
		h += l.w * exp(-d2 / (l.z * l.z)) * (1.0 - e)
	return h - 0.2 * pow(e, 8.0)


## The rubble heap of a collapse from floor f: a lumpy mound of broken blocks, tilted slabs, beams and a few jagged
## wall stubs (full: on the ground, about the footprint; partial: on the stump's roof, with bits spilled round the
## foot). Seeded: the same on every machine.
static func _make_rubble(b: Node3D, st: Dictionary, f: int) -> MeshInstance3D:
	var e: Dictionary = st["e"]
	var pal: Dictionary = e["pal"]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(e["seed"]) * 7919 + f * 131 + 3
	var nfl: int = e["floors"]
	var full := f == 0
	var w: float = e["w"]
	var d: float = e["d"]
	var t: float = e["t"]
	var base_y: float = (e["levels"] as PackedFloat32Array)[f]
	var hw: float
	var hd: float
	var hh: float
	if full:
		hw = w * 0.5 + 1.2
		hd = d * 0.5 + 1.2
		hh = 2.0 if e["kind"] == "hall" else clampf(0.6 + 0.36 * nfl, 1.0, 2.4)
	else:
		hw = w * 0.5 - t
		hd = d * 0.5 - t
		hh = clampf(0.4 + 0.28 * (nfl - f), 0.7, 1.5)
	var cb := Builder.new()
	var ph := Vector3(rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU)
	var lumps := []
	for k in rng.randi_range(3, 6):
		lumps.append(Vector4(rng.randf_range(-hw * 0.5, hw * 0.5), rng.randf_range(-hd * 0.5, hd * 0.5),
			rng.randf_range(1.5, 3.2), hh * rng.randf_range(0.2, 0.45)))
	# the mound (heights relative to base_y: the node sits at base_y so it can rise from there)
	var mm := cb.mb(pal["rubble"])
	var gn := 12
	var hs := PackedFloat32Array()
	for j in gn + 1:
		for i in gn + 1:
			hs.append(_mound(lerpf(-hw, hw, float(i) / gn), lerpf(-hd, hd, float(j) / gn), hw, hd, hh, ph, lumps))
	var sx := hw * 2.0 / gn
	var sz := hd * 2.0 / gn
	var base := mm.v.size()
	for j in gn + 1:
		for i in gn + 1:
			var x := lerpf(-hw, hw, float(i) / gn)
			var z := lerpf(-hd, hd, float(j) / gn)
			var hx0 := hs[j * (gn + 1) + maxi(i - 1, 0)]
			var hx1 := hs[j * (gn + 1) + mini(i + 1, gn)]
			var hz0 := hs[maxi(j - 1, 0) * (gn + 1) + i]
			var hz1 := hs[mini(j + 1, gn) * (gn + 1) + i]
			var nrm := Vector3((hx0 - hx1) / sx, 2.0, (hz0 - hz1) / sz).normalized()
			mm.add(Vector3(x, hs[j * (gn + 1) + i], z), nrm, Vector2(x, z), Vector2.ZERO, Color.WHITE, Vector3.RIGHT)
	for j in gn:
		for i in gn:
			var i0 := base + j * (gn + 1) + i
			mm.tri(i0, i0 + 1, i0 + gn + 2)
			mm.tri(i0, i0 + gn + 2, i0 + gn + 1)
	# broken blocks: more and bigger near the middle
	var mats := [pal["wall"], pal["wall0"], pal["floor"], pal["trim"], pal["paint"], pal["roof"], pal["rubble"]]
	var nb := clampi(int(hw * hd * (0.9 if full else 0.6)), 30, 120)
	for k in nb:
		var x := rng.randf_range(-hw * 0.85, hw * 0.85)
		var z := rng.randf_range(-hd * 0.85, hd * 0.85)
		var mid := 1.0 - maxf(absf(x) / hw, absf(z) / hd)
		var sc := rng.randf_range(0.5, 1.0) + mid * rng.randf_range(0.0, 0.9)
		var size := Vector3(rng.randf_range(0.4, 1.3), rng.randf_range(0.25, 0.7), rng.randf_range(0.4, 1.1)) * sc
		var r := rng.randf()
		var m: Material = mats[0] if r < 0.35 else (mats[1] if r < 0.55 else (mats[2] if r < 0.68 else (mats[6] if r < 0.8 else (mats[3] if r < 0.88 else (mats[4] if r < 0.94 else mats[5])))))
		var y := maxf(_mound(x, z, hw, hd, hh, ph, lumps), 0.0) - size.y * 0.2
		PB.box(cb.mb(m), Vector3(x, y, z), size, _rand_basis(rng, 1.0), 1)
	# broken floor slabs sticking up, and beams
	for k in mini(4 + nfl * 2, 11) if full else 3 + mini(nfl - f, 3):
		var x := rng.randf_range(-hw * 0.6, hw * 0.6)
		var z := rng.randf_range(-hd * 0.6, hd * 0.6)
		var y := maxf(_mound(x, z, hw, hd, hh, ph, lumps), 0.0) - 0.1
		PB.box(cb.mb(pal["floor"] if k % 2 == 0 else pal["roof"]), Vector3(x, y, z),
			Vector3(rng.randf_range(1.8, 3.4), 0.24, rng.randf_range(1.3, 2.6)), _rand_basis(rng, 0.8), 0)
	for k in rng.randi_range(4, 8):
		var x := rng.randf_range(-hw * 0.7, hw * 0.7)
		var z := rng.randf_range(-hd * 0.7, hd * 0.7)
		var y := maxf(_mound(x, z, hw, hd, hh, ph, lumps), 0.0)
		PB.box(cb.mb(pal["beam"]), Vector3(x, y, z), Vector3(0.16, 0.16, rng.randf_range(2.4, 4.4)), _rand_basis(rng, 0.8), 0)
	if full:
		# a few jagged stubs of wall still standing round the edge
		for k in rng.randi_range(3, 5):
			var edge := _edge_point(rng, w * 0.9, d * 0.9)
			var on_front := absf(absf(edge.y) - d * 0.45) < 0.01
			var bs := Basis(Vector3.UP, 0.0 if on_front else PI * 0.5) * Basis(Vector3(1, 0, 0), rng.randf_range(-0.12, 0.12))
			var ln := rng.randf_range(1.4, 3.0)
			var ht := rng.randf_range(1.4, 2.6)
			var sm: Material = pal["wall0"]
			var o := Vector3(edge.x, -0.2, edge.y)
			var off := rng.randf_range(-0.3, 0.3)
			PB.box(cb.mb(sm), o + bs * Vector3(0, ht * 0.25, 0), Vector3(ln, ht * 0.5, t), bs, 1)
			PB.box(cb.mb(sm), o + bs * Vector3(off * ln, ht * 0.65, 0), Vector3(ln * 0.6, ht * 0.3, t), bs, 1)
			PB.box(cb.mb(sm), o + bs * Vector3(off * ln * 1.6, ht * 0.9, 0), Vector3(ln * 0.28, ht * 0.2, t), bs, 1)
	else:
		for k in 14:
			var edge := _edge_point(rng, w, d)
			var out := Vector3(edge.x, 0, edge.y).normalized() * rng.randf_range(0.3, 2.5)
			var size := Vector3(rng.randf_range(0.3, 0.9), rng.randf_range(0.2, 0.5), rng.randf_range(0.3, 0.8))
			PB.box(cb.mb(mats[rng.randi() % 3]), Vector3(edge.x, size.y * 0.3 - base_y, edge.y) + out, size, _rand_basis(rng, 1.0), 1)
	var mi := MeshInstance3D.new()
	mi.name = "Rubble"
	mi.mesh = _mesh_from(cb.parts)
	mi.position = Vector3(0, base_y, 0)
	var hull := ConvexPolygonShape3D.new()
	var pts := PackedVector3Array()
	for sxx: float in [-1.0, 1.0]:
		for szz: float in [-1.0, 1.0]:
			pts.append(Vector3(sxx * hw, base_y - 0.3, szz * hd))
			pts.append(Vector3(sxx * hw * 0.45, base_y + hh * 0.8, szz * hd * 0.45))
	hull.points = pts
	mi.set_meta("shapes", [[hull, Transform3D()]])
	mi.set_meta("height", hh)
	b.add_child(mi)
	return mi


static func _rand_basis(rng: RandomNumberGenerator, tilt: float) -> Basis:
	var yaw := Basis(Vector3.UP, rng.randf() * TAU)
	var ax := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0))
	if ax.length() < 0.05:
		ax = Vector3.RIGHT
	return Basis(ax.normalized(), rng.randf_range(-tilt, tilt)) * yaw
