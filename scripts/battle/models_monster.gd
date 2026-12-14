extends RefCounted
## The giant monsters of the Monster Campaign: the public API and the shared kit. Everything is made in code.
##   const MonsterModels := preload("res://scripts/battle/models_monster.gd")
##   var m: Node3D = MonsterModels.build("ape")               # ape, lizard, worm, moth, golem (null: not made yet)
##   var events: Array = MonsterModels.animate(m, st, delta)  # every frame; this frame's events (Strings)
##   var tris: int = MonsterModels.triangle_count(m)
## Each id is built once and kept as a PackedScene (copies share meshes and materials). Faces -Z, +Y up, metres;
## the origin is on the ground under the middle (moth: under its body when landed; worm: where it leaves the ground).
##
## Every model has one skinned mesh "Skeleton/Mesh" (two-bone smooth skinning) and, as direct children of the root,
## moved by animate() every frame to follow the bones:
##   CamTarget, Mouth (-Z points out of the mouth), HandR + Boulder (ape, golem: the boulder shows while one is held),
##   Hit_<part> Node3D hitboxes: meta "r" (radius m), "h" (capsule total height along local Y, 0 = sphere),
##   "weak" (bool: the glowing weak spot).
## st (missing keys = defaults): speed, turn, action, t, wind, length, time, air, rest, flap, rise (worm), rage, hurt,
## dead, dead_t, look (world point). Events: "hit" (t crosses wind: see HIT_ACTS), "release" (RELEASE_ACTS), "step"
## (a foot lands, a landing, the body hitting the ground when it dies); extras the game may ignore: "land" (after a
## leap or flight), "roar" (a roar's wind-up is over), "beat" (the ape beating its chest).
##
## ---- Adding a monster: scripts/battle/models_monster_<id>.gd (extends RefCounted, no class_name), loaded at run
## time by build() (a missing file makes build() return null). It preloads this file as M and has three static funcs:
##   build_tree() -> Node3D      the node tree: M.SB mesh builder (skinned = true), bones as [[name, parent, rest
##                               offset]] (rest rotations identity: +Y up, -Z forward), M.skin_mesh(), then M.mark()
##                               for CamTarget / Mouth / HandR, M.hit() for every Hit_ node, M.boulder() if it throws.
##   bind(a: Dictionary)         per-model setup in the anim dictionary a (e.g. a["limbs"] for M.limbs(); a["open_acts"]:
##                               actions the game ends itself, whose weight doesn't fade at length, e.g. the ape's leap).
##   pose(a, c, dt, ev)          pose the bones for this frame. c = M._ctx(): act, t, wind, len, time, speed, turn, air,
##                               rest, flap, rise, rage, hurt, dead, dead_t, aw (action weight), ly / lp (look yaw /
##                               pitch), flinch (0..1), clock. Append events to ev; set a["flare"] (extra glow),
##                               a["heat"] (mouth glow), a["holding"] (boulder shown), a["mouth_tilt"] (turns Mouth
##                               down by that many radians, e.g. half the jaw opening).
## The ape (models_monster_ape.gd) is the template: poses are Dictionaries of Vector3 / float keys mixed with M.mix(),
## keyframed with M.keys(), the body bones set with M.body(), arms and legs solved with the two-bone IK M.limbs()
## (targets and poles in root space), walk cycles from M.walk() + M.gait().
## Materials (STYLES): fur, skin, horn, scale, rock, plate, fuzz, wing, thin, pine, ice, glow. b.use("glow") parts pulse
## with the instance uniform "glow" (rage, hurt flash, death); b.raw(colour, roughness, 0, glow) lights eyes; skin
## with m2 = 1 glows with a["heat"].

const K := preload("res://scripts/battle/models_mats.gd")

const IDS := ["ape", "lizard", "worm", "moth", "golem", "billy"]
const HIT_ACTS := {"ape": ["swat", "pound"], "lizard": ["tail", "stomp"], "worm": ["slam", "burst"], "moth": ["gust"],
	"golem": ["slam", "quake"], "billy": ["swat", "pound"]}
const RELEASE_ACTS := {"ape": ["throw"], "worm": ["spit"], "golem": ["throw"], "billy": ["throw"]}
## Fallback wind-ups and hold times (the game passes them in st).
const DEF_WIND := {"swat": 0.9, "pound": 1.3, "throw": 1.6, "leap": 0.8, "roar": 2.2, "breath": 1.0, "tail": 0.7,
	"stomp": 1.0, "burst": 2.6, "slam": 1.2, "spit": 0.9, "gust": 1.5, "dust": 1.2, "dive": 1.0, "quake": 1.8}
const DEF_TIME := {"breath": 3.0, "dust": 10.0}
const RECOVER := 1.2

static var _templates := {}
static var _scripts := {}
static var _shaders := {}
static var _mats := {}


# ================================================================= API
## A new copy of monster id, or null when its model file doesn't exist (yet).
static func build(id: String) -> Node3D:
	var scr := _script(id)
	if scr == null:
		return null
	if not _templates.has(id):
		var tree: Node3D = scr.call("build_tree")
		if tree == null:
			return null
		_templates[id] = _pack(tree)
	var m: Node3D = (_templates[id] as PackedScene).instantiate()
	m.name = id
	_bind(m, id, scr)
	return m


## Call every frame. Returns this frame's events.
static func animate(m: Node3D, st: Dictionary, dt: float) -> Array:
	var ev: Array = []
	if m == null:
		return ev
	var a: Dictionary = m.get_meta("mon", {})
	if a.is_empty():
		return ev
	dt = clampf(dt, 0.0, 0.1)
	var c := _ctx(m, a, st, dt, ev)
	(a["script"] as GDScript).call("pose", a, c, dt, ev)
	_post(a, c, dt)
	return ev


## Triangles drawn for a built model (every visible mesh instance counted).
static func triangle_count(n: Node) -> int:
	if n == null:
		return 0
	var c := 0
	if n is MeshInstance3D and (n as MeshInstance3D).mesh and (n as MeshInstance3D).visible:
		c += int((n as MeshInstance3D).mesh.get_meta("tris", 0))
	for ch in n.get_children():
		c += triangle_count(ch)
	return c


## True when monster id has a model file.
static func has_model(id: String) -> bool:
	return _script(id) != null


static func _script(id: String) -> GDScript:
	if _scripts.has(id):
		return _scripts[id]
	var s: GDScript = null
	var path := "res://scripts/battle/models_monster_%s.gd" % id
	if id in IDS and ResourceLoader.exists(path):
		s = load(path) as GDScript
	_scripts[id] = s
	return s


static func _pack(tree: Node3D) -> PackedScene:
	_own(tree, tree)
	var ps := PackedScene.new()
	var err := ps.pack(tree)
	if err != OK:
		push_error("MonsterModels: could not pack %s (%d)" % [tree.name, err])
	tree.free()
	return ps


static func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		_own(c, root)


# ================================================================= mesh builder with smooth skinning
## K.MB plus: two-bone skin weights (pskin: per vertex position, fixed: for what follows), per-vertex colours
## (pcol) and shader masks (CUSTOM0.g / .b = m1 / m2, or per vertex in pmask), snow on faces looking up (up_m1).
class SB extends K.MB:
	var pskin := {}
	var pcol := {}
	var pmask := {}
	var fixed: Array = []
	var m1 := 0.0
	var m2 := 0.0
	var up_m1 := 0.0

	func _vert(p: Vector3, n: Vector3, lp: Vector3) -> void:
		_v.append(p)
		_n.append(n)
		var cc: Color = pcol.get(p, col) if not pcol.is_empty() else col
		_c.append(cc)
		_t.append(uv_fn.call(lp) if uv_fn.is_valid() else uv)
		var g := m1
		var bb := m2
		if not pmask.is_empty() and pmask.has(p):
			var mm: Vector2 = pmask[p]
			g = mm.x
			bb = mm.y
		g += up_m1 * clampf((n.y - 0.3) / 0.45, 0.0, 1.0)
		_x.append(int(clampf(prm.r, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(g, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(bb, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(prm.a, 0.0, 1.0) * 255.0))
		if skinned:
			var w: Array = pskin.get(p, fixed) if not pskin.is_empty() else fixed
			if w.is_empty():
				_bn.append(bone)
				_bn.append(0)
				_bw.append(1.0)
				_bw.append(0.0)
			else:
				_bn.append(int(w[0]))
				_bn.append(int(w[1]))
				_bw.append(1.0 - float(w[2]))
				_bw.append(float(w[2]))
			_bn.append(0)
			_bn.append(0)
			_bw.append(0.0)
			_bw.append(0.0)
			_rp.append(p.x)
			_rp.append(p.y)
			_rp.append(p.z)
			_rp.append(1.0)

	## Rigid on one bone from now on.
	func rigid(b: int) -> void:
		bone = b
		fixed = []

	func clear_maps() -> void:
		pskin = {}
		pcol = {}
		pmask = {}


# ================================================================= materials
const SHADER_HEAD := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx%RM%;

instance uniform float glow = 1.0;
instance uniform float heat = 0.0;
uniform float energy = 3.6;
uniform vec3 heat_col : source_color = vec3(1.0, 0.42, 0.1);

varying vec3 rp;
varying vec4 cm;
%NOISE%
void vertex() {
	rp = %REST%;
	cm = CUSTOM0;
}

void fragment() {
	vec3 base = lin(COLOR.rgb);
	float rough = cm.r;
	float h = 0.5;
	float bk = 0.0;
	float px = length(fwidth(rp));
%BODY%
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * bk);
	ALBEDO = base;
	ROUGHNESS = clamp(rough, 0.04, 1.0);
}
"""

const STYLES := {
	# charcoal fur: strands hanging down (rest pose), clumps, dark roots, rim sheen
	"fur": """
	float fine = 1.0 - smoothstep(0.05, 0.3, px);
	vec3 q = rp * vec3(2.4, 0.38, 2.4);
	float s = vnoise(q) * 0.5 + vnoise(q * 2.2 + 7.1) * 0.3 + vnoise(q * 4.7 + 3.3) * 0.2;
	float clump = fbm(rp * 0.32 + 2.0);
	float st = mix(0.5, s, fine);
	h = st * 0.8 + clump * 0.2;
	base *= (0.55 + 0.8 * st) * (0.78 + 0.44 * clump);
	bk = 0.06 * fine;
	rough = 0.86;
	RIM = 0.55;
	RIM_TINT = 0.45;
	SPECULAR = 0.22;
	EMISSION = lin(COLOR.rgb) * cm.a * 4.0;
""",
	# smooth leathery skin (faces, hands, mouths); mouth insides (m2) glow with heat
	"skin": """
	float fine = 1.0 - smoothstep(0.03, 0.2, px);
	float n1 = fbm(rp * 1.3);
	float n2 = vnoise(rp * vec3(7.0, 2.2, 7.0));
	h = n1 * 0.5 + n2 * 0.5 * fine;
	base *= 0.8 + 0.4 * n1;
	bk = 0.03;
	SPECULAR = 0.4;
	EMISSION = lin(COLOR.rgb) * cm.a * 4.0 + heat_col * heat * cm.b * 6.0;
""",
	# teeth, claws, horns, eyes (glossy; cm.a = glow)
	"horn": """
	float n = vnoise(rp * vec3(3.0, 12.0, 3.0));
	base *= 0.85 + 0.25 * n;
	h = n;
	bk = 0.01;
	SPECULAR = 0.55;
	EMISSION = lin(COLOR.rgb) * cm.a * 4.0;
""",
	# lizard scales: cells with dark grooves (bigger cells where m2 = belly)
	"scale": """
	float fine = 1.0 - smoothstep(0.05, 0.28, px);
	vec3 sp = rp * mix(1.05, 0.62, cm.b);
	vec3 ip = floor(sp);
	vec3 fp = fract(sp);
	float f1 = 9.0;
	float f2 = 9.0;
	float cid = 0.0;
	for (int z = -1; z <= 1; z++) {
		for (int y = -1; y <= 1; y++) {
			for (int x = -1; x <= 1; x++) {
				vec3 g = vec3(float(x), float(y), float(z));
				vec3 o = vec3(hash13(ip + g), hash13(ip + g + 19.19), hash13(ip + g + 47.7)) * 0.8 + 0.1;
				vec3 r = g + o - fp;
				float d = dot(r, r);
				if (d < f1) {
					f2 = f1;
					f1 = d;
					cid = hash13(ip + g + 3.3);
				} else if (d < f2) {
					f2 = d;
				}
			}
		}
	}
	float edge = sqrt(f2) - sqrt(f1);
	float groove = 1.0 - smoothstep(0.0, 0.14, edge);
	float dome = smoothstep(0.0, 0.55, edge);
	base *= mix(1.0, 0.78 + 0.45 * cid, fine);
	base = mix(base, base * 0.3, groove * fine);
	base *= 0.85 + 0.3 * fbm(rp * 0.25);
	h = mix(0.5, dome, fine);
	bk = 0.035 * fine;
	rough = mix(rough, 0.85, groove);
	SPECULAR = 0.5;
	EMISSION = lin(COLOR.rgb) * cm.a * 4.0;
""",
	# granite blocks: speckles, cracks, snow (m1) and moss (m2)
	"rock": """
	float fine = 1.0 - smoothstep(0.04, 0.25, px);
	float g = fbm(rp * 0.35);
	float sp1 = vnoise(rp * 9.0);
	float sp2 = vnoise(rp * 15.0 + 5.0);
	base *= 0.72 + 0.56 * g;
	base = mix(base, base * 0.2, smoothstep(0.7, 0.8, sp1) * fine * 0.85);
	base = mix(base, vec3(0.6), smoothstep(0.78, 0.86, sp2) * fine * 0.5);
	float cr = abs(fbm(rp * 0.5 + 3.0) - 0.5);
	float crack = 1.0 - smoothstep(0.0, 0.02 + px * 0.1, cr);
	base *= 1.0 - 0.65 * crack;
	float sn = smoothstep(0.5, 0.62, cm.g * (0.6 + 0.8 * fbm(rp * 0.7 + 11.0)));
	float ms = smoothstep(0.5, 0.64, cm.b * (0.55 + 0.9 * fbm(rp * 0.6 + 23.0)));
	vec3 moss = lin(vec3(0.27, 0.36, 0.12)) * (0.6 + 0.6 * vnoise(rp * 4.0));
	base = mix(base, moss, ms);
	base = mix(base, vec3(0.8, 0.84, 0.9) * (0.92 + 0.08 * vnoise(rp * 6.0)), sn);
	rough = mix(mix(0.88, 0.97, ms), 0.6, sn);
	h = g * 0.6 + sp1 * 0.15 * fine - crack * 0.5 + sn * 0.2;
	bk = 0.04;
	SPECULAR = mix(0.35, 0.55, sn);
	EMISSION = heat_col * heat * cm.a * 3.0;
""",
	# sandy armour plates of the worm (cm.g: worn plate edges)
	"plate": """
	float fine = 1.0 - smoothstep(0.04, 0.25, px);
	float grain = vnoise(rp * 10.0);
	float bl = fbm(rp * 0.3 + 4.0);
	float str = vnoise(rp * vec3(3.0, 0.22, 3.0));
	base *= 0.8 + 0.34 * bl + 0.18 * (grain - 0.5) * fine - 0.12 * smoothstep(0.6, 0.9, str);
	base = mix(base, base * 1.25 + 0.02, cm.g * 0.6);
	h = bl * 0.4 + grain * 0.3 * fine;
	bk = 0.03;
	rough = 0.85;
	SPECULAR = 0.3;
""",
	# fuzzy moth body
	"fuzz": """
	float fine = 1.0 - smoothstep(0.04, 0.25, px);
	float f = vnoise(rp * 3.0) * 0.5 + vnoise(rp * 7.5 + 2.0) * 0.5;
	base *= mix(1.0, 0.68 + 0.6 * f, fine);
	h = f;
	bk = 0.04 * fine;
	rough = 0.95;
	RIM = 0.85;
	RIM_TINT = 0.7;
	SPECULAR = 0.2;
""",
	# moth wings (UV = metres out along the span, back along the chord; m1 = hind wing)
	"wing": """
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	vec2 w = UV;
	float hind = cm.g;
	vec2 ec = hind > 0.5 ? vec2(10.5, 5.8) : vec2(16.5, 2.0);
	float er = hind > 0.5 ? 3.9 : 3.0;
	float fine = 1.0 - smoothstep(0.04, 0.3, px);
	float dust = fbm(vec3(w * 0.5, hind * 7.0));
	base *= 0.78 + 0.44 * dust;
	float bd = w.x - (hind > 0.5 ? 14.5 : 9.0) - 1.2 * sin(w.y * 0.6 + hind);
	base *= 1.0 - 0.5 * (1.0 - smoothstep(0.3, 1.0, abs(bd)));
	float bd2 = w.x - (hind > 0.5 ? 4.5 : 22.0) + 0.8 * sin(w.y * 0.9);
	base = mix(base, base * 1.7 + 0.03, (1.0 - smoothstep(0.2, 0.6, abs(bd2))) * 0.6);
	float ang = atan(w.y - 1.0, max(w.x, 0.1));
	float vn = abs(fract(ang * 4.2) - 0.5);
	float vein = (1.0 - smoothstep(0.03, 0.07, vn)) * smoothstep(1.5, 4.0, w.x) * fine;
	base *= 1.0 - 0.35 * vein;
	float d = length(w - ec) / er;
	float aa = max(fwidth(d), 0.01);
	vec3 cream = lin(vec3(0.88, 0.82, 0.68));
	vec3 ringc = lin(vec3(0.1, 0.075, 0.065));
	vec3 iris = lin(vec3(0.55, 0.31, 0.17));
	base = mix(base, ringc, 1.0 - smoothstep(1.0 - aa, 1.0 + aa, d));
	base = mix(base, cream, 1.0 - smoothstep(0.86 - aa, 0.86 + aa, d));
	base = mix(base, iris, 1.0 - smoothstep(0.55 - aa, 0.55 + aa, d));
	base = mix(base, ringc * 0.6, 1.0 - smoothstep(0.3 - aa, 0.3 + aa, d));
	float hl = length(w - ec - vec2(-0.22, -0.22) * er) / er;
	base = mix(base, cream * 1.1, 1.0 - smoothstep(0.09 - aa, 0.09 + aa, hl));
	h = dust * 0.5 + vein * 0.3;
	bk = 0.02;
	rough = 0.8;
	BACKLIGHT = base * 0.7;
	SPECULAR = 0.2;
""",
	# thin double-sided parts (antenna barbs)
	"thin": """
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	base *= 0.85 + 0.3 * vnoise(rp * 5.0);
	rough = 0.9;
	BACKLIGHT = base * 0.5;
""",
	# pine trees on the golem
	"pine": """
	float n = vnoise(rp * 2.5) * 0.6 + vnoise(rp * 7.0) * 0.4;
	base *= 0.6 + 0.7 * n;
	float sn = smoothstep(0.45, 0.6, cm.g * (0.6 + 0.8 * n));
	base = mix(base, vec3(0.8, 0.84, 0.9), sn);
	rough = 0.9;
	h = n;
	bk = 0.03;
""",
	# icicles
	"ice": """
	float n = vnoise(rp * 4.0);
	base *= 0.85 + 0.3 * n;
	rough = 0.12;
	SPECULAR = 0.7;
	EMISSION = base * 0.06;
""",
	# the glowing weak spots (instance glow: pulse, rage, hurt flash), ember crust where m1 = 1
	"glow": """
	float fl = fbm(rp * 0.9 + vec3(0.0, -TIME * 0.5, TIME * 0.21));
	float fl2 = vnoise(rp * 3.0 + vec3(TIME * 0.9, 0.0, 0.0));
	float k = 0.72 + 0.45 * fl + 0.2 * fl2;
	float crust = smoothstep(0.56, 0.7, fbm(rp * 1.1 + 9.0)) * cm.g;
	vec3 c = lin(COLOR.rgb);
	base = mix(c * 0.35, vec3(0.025, 0.02, 0.02), crust);
	EMISSION = c * energy * glow * k * (1.0 - 0.88 * crust);
	rough = mix(0.3, 0.9, crust);
	h = crust;
	bk = 0.02 * cm.g;
	SPECULAR = 0.6;
""",
}
## Glow energy and mouth-heat colour per monster.
const ENERGY := {"ape": 3.8, "lizard": 3.6, "worm": 3.6, "moth": 3.4, "golem": 4.0}
const HEAT_COL := {"golem": Color(0.35, 0.75, 1.0)}


static func _shader(style: String, skinned: bool) -> Shader:
	var key := "%s|%s" % [style, skinned]
	if _shaders.has(key):
		return _shaders[key]
	var rm := ""
	if style in ["wing", "thin"]:
		rm = ", cull_disabled"
	var code := SHADER_HEAD.replace("%RM%", rm).replace("%NOISE%", K.NOISE).replace("%BODY%", STYLES[style])
	code = code.replace("%REST%", "CUSTOM1.xyz" if skinned else "VERTEX")
	var s := Shader.new()
	s.code = code
	_shaders[key] = s
	return s


static func material(id: String, style: String, skinned: bool) -> ShaderMaterial:
	var key := "%s|%s|%s" % [id, style, skinned]
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = _shader(style, skinned)
	m.set_shader_parameter("energy", ENERGY.get(id, 3.6))
	m.set_shader_parameter("heat_col", HEAT_COL.get(id, Color(1.0, 0.42, 0.1)))
	_mats[key] = m
	return m


## Put the monster's materials on every surface of a built mesh (stored in the mesh, shared by every copy).
static func dress_mesh(mi: MeshInstance3D, id: String, skinned: bool) -> void:
	var mesh := mi.mesh as ArrayMesh
	var kinds: PackedStringArray = mesh.get_meta("kinds", PackedStringArray())
	for i in kinds.size():
		var k := kinds[i].trim_suffix("_skin")
		if not STYLES.has(k):
			k = "skin"
		mesh.surface_set_material(i, material(id, k, skinned))
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


# ================================================================= shape helpers
## Bones from [[name, parent, rest offset], ...] to K.skinned_mesh's format.
static func bones(spec: Array) -> Array:
	var out := []
	for s: Array in spec:
		out.append([s[0], s[1], Transform3D(Basis.IDENTITY, s[2])])
	return out


## Rest positions (model space) by bone name.
static func gpos(bl: Array) -> Dictionary:
	var g := K.bone_globals(bl)
	var d := {}
	for i in bl.size():
		d[bl[i][0]] = g[i].origin
	return d


static func bidx(bl: Array) -> Dictionary:
	var d := {}
	for i in bl.size():
		d[bl[i][0]] = i
	return d


static func h3(p: Vector3) -> float:
	var v := sin(p.dot(Vector3(12.9898, 78.233, 37.719))) * 43758.5453
	return v - floorf(v)


## Superellipse ring: x along ax (half-width rx), y along ay (ryp on the + side, ryn on the - side).
static func ring(c: Vector3, ax: Vector3, ay: Vector3, rx: float, ryp: float, ryn: float, n: int, sq := 2.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	var e := 2.0 / sq
	for i in n:
		var t := TAU * i / n
		var co := cos(t)
		var si := sin(t)
		var x := signf(co) * pow(absf(co), e) * rx
		var y := signf(si) * pow(absf(si), e) * (ryp if si >= 0.0 else ryn)
		out.append(c + ax * x + ay * y)
	return out


static func cr(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (p2 - p0) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (3.0 * p1 - p0 - 3.0 * p2 + p3) * t3)


## Skin weights along a chain: pts (rest, model space) with own[k] = the bone of segment k (pts[k] -> pts[k+1]) and
## own[last] = the bone beyond the last point. Joints blend 50/50, fading to one bone within wnd metres.
static func chain_w(pts: PackedVector3Array, own: PackedInt32Array, p: Vector3, wnd: float) -> Array:
	var n := pts.size()
	if n < 2:
		return [own[0], own[0], 0.0]
	var best := 1e30
	var bk := 0
	var bt := 0.0
	for k in n - 1:
		var ab := pts[k + 1] - pts[k]
		var tt := (p - pts[k]).dot(ab) / maxf(ab.length_squared(), 1e-8)
		var t := clampf(tt, 0.0, 1.0)
		if k == n - 2:
			t = maxf(tt, 0.0)
		var d := p.distance_squared_to(pts[k] + ab * t)
		if d < best - 1e-9:
			best = d
			bk = k
			bt = tt
	var L := pts[bk].distance_to(pts[bk + 1])
	var b0 := own[bk]
	if bt > 1.0:
		var w := 0.5 + 0.5 * smoothstep(0.0, wnd, (bt - 1.0) * L)
		return [b0, own[n - 1], w] if own[n - 1] != b0 else [b0, b0, 0.0]
	bt = clampf(bt, 0.0, 1.0)
	if bt < 0.5:
		if bk > 0 and own[bk - 1] != b0:
			return [b0, own[bk - 1], 0.5 * (1.0 - smoothstep(0.0, wnd, bt * L))]
		return [b0, b0, 0.0]
	var nb := own[bk + 1]
	if nb != b0:
		return [b0, nb, 0.5 * (1.0 - smoothstep(0.0, wnd, (1.0 - bt) * L))]
	return [b0, b0, 0.0]


## A smooth tube through path (Catmull-Rom, sub rings per span). rad[i] = Vector3(rx, ry on the up side, ry on the
## other side). up: the side ry_up faces. chain: [pts, own] for skinning (empty: rigid b.bone). paint: optional
## func(f: float (0..1 along), p: Vector3, out: Vector3 (unit, from the axis)[, up: Vector3 (the ring's up axis)])
## -> Color; mask: the same -> Vector2 (m1, m2). (The 4th argument is passed only to callables that take it.)
## round0/round1: rounded end caps of that length. Returns {"rings", "cent", "w"} (ring points, centres, weights).
static func tube(b: SB, path: PackedVector3Array, rad: PackedVector3Array, up: Vector3, n := 20, sub := 3, sq := 2.0,
		chain := [], wnd := 1.5, round0 := 0.0, round1 := 0.0, paint := Callable(), mask := Callable()) -> Dictionary:
	var P := PackedVector3Array()
	var R := PackedVector3Array()
	var np := path.size()
	for k in np - 1:
		var p0 := path[maxi(k - 1, 0)]
		var p1 := path[k]
		var p2 := path[k + 1]
		var p3 := path[mini(k + 2, np - 1)]
		if k == 0:
			p0 = p1 - (p2 - p1)
		if k == np - 2:
			p3 = p2 + (p2 - p1)
		for s in sub:
			var t := float(s) / sub
			P.append(cr(p0, p1, p2, p3, t))
			var ts := t * t * (3.0 - 2.0 * t)
			R.append(rad[k].lerp(rad[k + 1], lerpf(t, ts, 0.5)))
	P.append(path[np - 1])
	R.append(rad[np - 1])
	var cnt := P.size()
	var T := PackedVector3Array()
	for i in cnt:
		var d := P[mini(i + 1, cnt - 1)] - P[maxi(i - 1, 0)]
		T.append(d.normalized())
	# rounded ends: extra rings beyond the first and last points
	var rings := []
	var cents := PackedVector3Array()
	var radii := PackedVector3Array()
	var axes := []
	var fr := PackedFloat32Array()
	var lastx := Vector3.RIGHT
	var frames := []
	for i in cnt:
		var x := up.cross(T[i])
		if x.length_squared() < 1e-6:
			x = lastx
		x = x.normalized()
		lastx = x
		frames.append([x, T[i].cross(x).normalized()])
	if round0 > 0.0:
		for a in [80.0, 60.0, 35.0]:
			var r := deg_to_rad(a)
			cents.append(P[0] - T[0] * round0 * sin(r))
			radii.append(R[0] * cos(r))
			axes.append(frames[0])
			fr.append(0.0)
	for i in cnt:
		cents.append(P[i])
		radii.append(R[i])
		axes.append(frames[i])
		fr.append(float(i) / maxf(cnt - 1, 1))
	if round1 > 0.0:
		for a in [35.0, 60.0, 80.0]:
			var r := deg_to_rad(a)
			cents.append(P[cnt - 1] + T[cnt - 1] * round1 * sin(r))
			radii.append(R[cnt - 1] * cos(r))
			axes.append(frames[cnt - 1])
			fr.append(1.0)
	var ws := []
	b.clear_maps()
	for i in cents.size():
		var ax: Array = axes[i]
		var rr := radii[i]
		var rg := ring(cents[i], ax[0], ax[1], maxf(rr.x, 0.005), maxf(rr.y, 0.005), maxf(rr.z, 0.005), n, sq)
		rings.append(rg)
		var w: Array = []
		if chain.size() == 2:
			w = chain_w(chain[0], chain[1], cents[i], wnd)
		ws.append(w)
		for p in rg:
			var wp := b.xf * p
			if not w.is_empty():
				b.pskin[wp] = w
			var o := (p - cents[i]).normalized()
			if paint.is_valid():
				var cc: Color = paint.call(fr[i], wp, o, ax[1]) if paint.get_argument_count() >= 4 else paint.call(fr[i], wp, o)
				b.pcol[wp] = cc
			if mask.is_valid():
				var mm: Vector2 = mask.call(fr[i], wp, o, ax[1]) if mask.get_argument_count() >= 4 else mask.call(fr[i], wp, o)
				b.pmask[wp] = mm
	b.loft(rings, true, true, true)
	b.clear_maps()
	return {"rings": rings, "cent": cents, "w": ws}


## A scaled, rotated sphere.
static func blob(b: SB, c: Vector3, r: Vector3, bas := Basis.IDENTITY, segs := 16, rings := 9) -> void:
	b.push(Transform3D(bas * Basis.from_scale(r), c))
	b.sphere(Vector3.ZERO, 1.0, segs, rings)
	b.pop()


## A cone from base to tip (tip radius r2).
static func cone(b: SB, base: Vector3, tip: Vector3, r: float, segs := 7, r2 := 0.0) -> void:
	b.cyl(base, tip, r, segs, true, maxf(r2, 0.001))


## A curved horn or claw: a tube through pts tapering from r0 to r1.
static func horn(b: SB, pts: PackedVector3Array, r0: float, r1: float, segs := 8, up := Vector3.UP) -> void:
	var rad := PackedVector3Array()
	for i in pts.size():
		var r := lerpf(r0, r1, float(i) / (pts.size() - 1))
		rad.append(Vector3(r, r, r))
	tube(b, pts, rad, up, segs, 3, 2.0, [], 1.0, r0 * 0.6, 0.0)


## A jittered, faceted rock (a subdivided cube pushed towards a sphere). Flat shaded, snow on top faces (up_m1),
## moss on the sides (m2).
static func rock(b: SB, c: Vector3, size: Vector3, bas: Basis, sd: int, n := 2, rnd := 0.35, jit := 0.12,
		snow := 1.0, moss := 0.0, tint := Color(0.47, 0.47, 0.48)) -> void:
	var off := Vector3(sd * 1.37, sd * 2.91, sd * 0.73)
	var axes := [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD],
		[Vector3.UP, Vector3.BACK, Vector3.RIGHT], [Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT],
		[Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT]]
	var half := size * 0.5
	b.push(Transform3D(bas, c))
	var saved_up := b.up_m1
	var saved_m2 := b.m2
	b.up_m1 = snow
	for f in 6:
		var N: Vector3 = axes[f][0]
		var U: Vector3 = axes[f][1]
		var V: Vector3 = axes[f][2]
		var grid := []
		for i in n + 1:
			var row := PackedVector3Array()
			for j in n + 1:
				var q := N + U * (-1.0 + 2.0 * i / n) + V * (-1.0 + 2.0 * j / n)
				q = q.snapped(Vector3.ONE * 0.0001)
				var p := q.lerp(q.normalized() * 1.25, rnd)
				p += Vector3(h3(q + off) - 0.5, h3(q + off + Vector3(7.7, 1.3, 3.1)) - 0.5, h3(q + off + Vector3(2.2, 9.1, 5.5)) - 0.5) * 2.0 * jit
				row.append(p * half)
			grid.append(row)
		var wn := (b.xf.basis * N).normalized()
		var k := h3(off + N * 3.1)
		b.col = Color(tint.r * (0.85 + 0.3 * k), tint.g * (0.85 + 0.3 * k), tint.b * (0.86 + 0.28 * k), 1.0)
		b.m2 = moss * clampf(1.0 - absf(wn.y) * 1.2, 0.0, 1.0) * (0.7 + 0.3 * wn.z)
		for i in n:
			for j in n:
				var r0: PackedVector3Array = grid[i]
				var r1: PackedVector3Array = grid[i + 1]
				b.tri(r0[j], r1[j], r1[j + 1], N)
				b.tri(r0[j], r1[j + 1], r0[j + 1], N)
	b.pop()
	b.up_m1 = saved_up
	b.m2 = saved_m2


## A glowing ribbon along points on a surface: pts, nrm (outward normals), width; raised ridge in the middle.
static func ribbon(b: SB, pts: PackedVector3Array, nrm: PackedVector3Array, width: PackedFloat32Array, lift: float,
		core: Color, edge: Color, weights: Array) -> void:
	var n := pts.size()
	var L := PackedVector3Array()
	var M := PackedVector3Array()
	var Rr := PackedVector3Array()
	for i in n:
		var t := (pts[mini(i + 1, n - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var s := nrm[i].cross(t).normalized()
		L.append(pts[i] + s * width[i] * 0.5 + nrm[i] * lift * 0.4)
		M.append(pts[i] + nrm[i] * lift)
		Rr.append(pts[i] - s * width[i] * 0.5 + nrm[i] * lift * 0.4)
	b.clear_maps()
	for i in n:
		var w: Array = weights[i]
		for p: Vector3 in [L[i], M[i], Rr[i]]:
			b.pskin[b.xf * p] = w
		b.pcol[b.xf * L[i]] = edge
		b.pcol[b.xf * Rr[i]] = edge
		b.pcol[b.xf * M[i]] = core
	for i in n - 1:
		b.quad(L[i], M[i], M[i + 1], L[i + 1], nrm[i])
		b.quad(M[i], Rr[i], Rr[i + 1], M[i + 1], nrm[i])
	b.clear_maps()


# ================================================================= nodes the game uses
static func attach(root: Node3D, node: Node3D, bone: int, bone_rest: Vector3, xf: Transform3D) -> void:
	node.transform = xf
	node.set_meta("bone", bone)
	node.set_meta("local", Transform3D(Basis.IDENTITY, -bone_rest) * xf)
	root.add_child(node)


## A hitbox: capsule from p0 to p1 (radius r), or a sphere at p0 when p1 == p0. Rest positions, model space.
static func hit(root: Node3D, part: String, bone: int, bone_rest: Vector3, p0: Vector3, p1: Vector3, r: float, weak := false) -> void:
	var n := Node3D.new()
	n.name = "Hit_" + part
	var L := p0.distance_to(p1)
	n.set_meta("r", r)
	n.set_meta("h", (L + 2.0 * r) if L > 0.01 else 0.0)
	n.set_meta("weak", weak)
	var bas := K.MB.basis_y(p1 - p0) if L > 0.01 else Basis.IDENTITY
	attach(root, n, bone, bone_rest, Transform3D(bas, (p0 + p1) * 0.5))


static func mark(root: Node3D, nm: String, bone: int, bone_rest: Vector3, pos: Vector3, bas := Basis.IDENTITY) -> void:
	var mk := Marker3D.new()
	mk.name = nm
	mk.gizmo_extents = 1.0
	attach(root, mk, bone, bone_rest, Transform3D(bas, pos))


## A rough boulder (radius ~2.5 m) as its own MeshInstance3D "Boulder", hidden until held.
static func boulder(root: Node3D, id: String, tint: Color, moss: float) -> void:
	var b := SB.new()
	b.paint(1.0, 0.9)
	rock(b, Vector3.ZERO, Vector3(5.0, 4.4, 4.8), Basis(Vector3(0.3, 1, 0.2).normalized(), 0.6), 911, 3, 0.55, 0.16, 0.6, moss, tint)
	rock(b, Vector3(1.2, 0.9, -0.6), Vector3(2.4, 2.0, 2.2), Basis(Vector3.UP, 0.8), 912, 2, 0.4, 0.15, 0.6, moss, tint)
	var mi := K.mesh_node(root, "Boulder", b.commit("boulder"))
	dress_mesh(mi, id, false)
	mi.visible = false


## Finish a monster: the skinned mesh, its materials.
static func skin_mesh(root: Node3D, id: String, b: SB, bl: Array) -> Skeleton3D:
	var sk := K.skinned_mesh(root, "Skeleton", b.commit(id), bl)
	dress_mesh(sk.get_node("Mesh") as MeshInstance3D, id, true)
	return sk


# ================================================================= binding
static func _bind(m: Node3D, id: String, scr: GDScript) -> void:
	var sk: Skeleton3D = m.get_node("Skeleton")
	var a := {"id": id, "sk": sk, "script": scr, "node": m}
	var bi := {}
	var par := PackedInt32Array()
	var rest: Array[Vector3] = []
	var G: Array[Transform3D] = []
	for i in sk.get_bone_count():
		bi[sk.get_bone_name(i)] = i
		par.append(sk.get_bone_parent(i))
		rest.append(sk.get_bone_rest(i).origin)
		G.append(Transform3D.IDENTITY)
	a["bi"] = bi
	a["par"] = par
	a["rest"] = rest
	a["G"] = G
	var att := []
	for c in m.get_children():
		if c.has_meta("bone"):
			att.append([c, int(c.get_meta("bone")), c.get_meta("local")])
	a["att"] = att
	a["mesh"] = sk.get_node("Mesh")
	a["boulder"] = m.get_node_or_null("Boulder")
	a["handr"] = m.get_node_or_null("HandR")
	a["clock"] = randf() * 100.0
	a["ph"] = 0.0
	a["mv"] = 0.0
	a["run"] = 0.0
	a["pact"] = ""
	a["pt"] = -1.0
	a["air_w"] = 0.0
	a["was_air"] = false
	a["land_t"] = 99.0
	a["ly"] = 0.0
	a["lp"] = 0.0
	a["flare"] = 0.0
	a["heat"] = 0.0
	a["fell"] = false
	a["holding"] = false
	a["lph"] = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	a["hp"] = Vector3.ZERO
	a["mouth"] = m.get_node_or_null("Mouth")
	scr.call("bind", a)
	m.set_meta("mon", a)
	animate(m, {}, 0.0)


## Limb description for the IK: upper/lower/end bones, the parent, pose keys (target, pole, end), rest pole.
static func limb(a: Dictionary, upper: String, lower: String, end: String, tkey: String, pkey: String, fkey: String,
		pole_r: Vector3, flat: bool) -> Dictionary:
	var bi: Dictionary = a["bi"]
	var rest: Array[Vector3] = a["rest"]
	var par: PackedInt32Array = a["par"]
	var u: int = bi[upper]
	return {"u": u, "l": bi[lower], "e": bi[end], "p": par[u], "os": rest[u], "o1": rest[bi[lower]], "o2": rest[bi[end]],
		"pr": pole_r, "t": tkey, "pk": pkey, "f": fkey, "flat": flat}


# ================================================================= animation: shared
## Read st once; work out the action envelope and the "hit" / "release" / "roar" / landing events.
static func _ctx(m: Node3D, a: Dictionary, st: Dictionary, dt: float, ev: Array) -> Dictionary:
	var id: String = a["id"]
	var c := {}
	var act := str(st.get("action", ""))
	var t := float(st.get("t", 0.0))
	var wind := float(st.get("wind", DEF_WIND.get(act, 1.0)))
	var hold := float(st.get("time", DEF_TIME.get(act, 0.0)))
	var L := float(st.get("length", wind + hold + RECOVER + (0.6 if act == "roar" else 0.0)))
	c["act"] = act
	c["t"] = t
	c["wind"] = maxf(wind, 0.05)
	c["time"] = hold
	c["len"] = maxf(L, wind + 0.1)
	c["speed"] = float(st.get("speed", 0.0))
	c["turn"] = float(st.get("turn", 0.0))
	c["air"] = bool(st.get("air", false))
	c["rest"] = bool(st.get("rest", false))
	c["flap"] = clampf(float(st.get("flap", 1.0)), 0.0, 1.0)
	c["rise"] = clampf(float(st.get("rise", 1.0)), 0.0, 1.0)
	c["rage"] = clampf(float(st.get("rage", 0.0)), 0.0, 1.0)
	c["hurt"] = float(st.get("hurt", 99.0))
	c["dead"] = bool(st.get("dead", false))
	c["dead_t"] = float(st.get("dead_t", 0.0)) if c["dead"] else 0.0
	var aw := 0.0
	if act != "" and not c["dead"]:
		aw = smoothstep(0.0, minf(0.22, wind * 0.35), t) * (1.0 - smoothstep(c["len"] - 0.3, c["len"], t))
		if act in a.get("open_acts", []):
			aw = smoothstep(0.0, 0.2, t)
	c["aw"] = aw
	# look: a world point turned into yaw / pitch for the head (relative to the model)
	var ly := 0.0
	var lp := 0.0
	if st.has("look") and st["look"] is Vector3:
		var inv := (m.global_transform if m.is_inside_tree() else m.transform).affine_inverse()
		var d: Vector3 = inv * (st["look"] as Vector3) - (a["hp"] as Vector3)
		if d.length_squared() > 1.0:
			ly = clampf(atan2(-d.x, -d.z), -1.1, 1.1)
			lp = clampf(atan2(d.y, Vector2(d.x, d.z).length()), -0.6, 0.5)
	var k := 1.0 - exp(-dt * 3.0)
	a["ly"] = lerpf(a["ly"], ly, k)
	a["lp"] = lerpf(a["lp"], lp, k)
	c["ly"] = a["ly"]
	c["lp"] = a["lp"]
	# events
	var pt: float = a["pt"]
	if act != a["pact"] or t < pt - 1e-4:
		pt = -1.0
	if not c["dead"] and act != "":
		if act in HIT_ACTS.get(id, []) and pt < wind and t >= wind:
			ev.append("hit")
		if act in RELEASE_ACTS.get(id, []) and pt < wind and t >= wind:
			ev.append("release")
		if act == "roar" and pt < wind and t >= wind:
			ev.append("roar")
	a["pact"] = act
	a["pt"] = t
	# landing
	var air: bool = c["air"]
	if a["was_air"] and not air and not c["dead"]:
		ev.append("step")
		ev.append("land")
		a["land_t"] = 0.0
	a["was_air"] = air
	a["land_t"] = float(a["land_t"]) + dt
	a["air_w"] = move_toward(a["air_w"], 1.0 if air else 0.0, dt * 3.0)
	var rs := 1.0 + 0.15 * float(c["rage"])
	a["clock"] = float(a["clock"]) + dt * rs
	c["clock"] = a["clock"]
	# hurt flinch: a quick jerk that fades
	var hurt: float = c["hurt"]
	c["flinch"] = smoothstep(0.0, 0.05, hurt) * exp(-hurt * 6.0) if hurt < 1.0 else 0.0
	return c


## The glow (pulse, rage, hurt flash, death), mouth heat, the hitboxes and markers.
static func _post(a: Dictionary, c: Dictionary, dt: float) -> void:
	var clock: float = c["clock"]
	var g := (0.86 + 0.14 * sin(clock * 2.6)) * (1.0 + 0.7 * float(c["rage"])) * (1.0 + float(a["flare"]))
	var hurt: float = c["hurt"]
	if hurt < 0.2:
		g += 3.2 * (1.0 - hurt / 0.2)
	if c["dead"]:
		var fade := 1.0 - smoothstep(0.0, 1.6, float(c["dead_t"]))
		g *= fade if a["id"] == "golem" else maxf(fade, 0.12)
	var mesh: GeometryInstance3D = a["mesh"]
	mesh.set_instance_shader_parameter("glow", g)
	mesh.set_instance_shader_parameter("heat", float(a["heat"]))
	var sk: Skeleton3D = a["sk"]
	for e: Array in a["att"]:
		(e[0] as Node3D).transform = sk.get_bone_global_pose(e[1]) * (e[2] as Transform3D)
	if a["mouth"]:
		var mo := a["mouth"] as Node3D
		var tilt := float(a.get("mouth_tilt", 0.0))
		if tilt != 0.0:
			mo.transform.basis = mo.transform.basis * Basis(Vector3.RIGHT, -tilt)
		a["hp"] = mo.position
	var bd: Node3D = a["boulder"]
	if bd:
		bd.visible = a["holding"]
		if bd.visible and a["handr"]:
			bd.transform = (a["handr"] as Node3D).transform


static func mix(A: Dictionary, B: Dictionary, w: float) -> Dictionary:
	if w <= 0.0:
		return A
	var out := {}
	for k in A:
		var va = A[k]
		if not B.has(k):
			out[k] = va
			continue
		var vb = B[k]
		match typeof(va):
			TYPE_VECTOR3:
				out[k] = (va as Vector3).lerp(vb, w)
			TYPE_FLOAT:
				out[k] = lerpf(va, vb, w)
			TYPE_PACKED_VECTOR3_ARRAY:
				var pa: PackedVector3Array = va
				var pb: PackedVector3Array = vb
				var r := PackedVector3Array()
				r.resize(pa.size())
				for i in pa.size():
					r[i] = pa[i].lerp(pb[i], w)
				out[k] = r
			_:
				out[k] = vb if w > 0.5 else va
	for k in B:
		if not out.has(k):
			out[k] = B[k]
	return out


static func over(base: Dictionary, changes: Dictionary) -> Dictionary:
	var d := base.duplicate()
	d.merge(changes, true)
	return d


## Keyframes [[time, pose, ease], ...]: ease 0 smooth, 1 ease-in (strikes), 2 ease-out, 3 linear.
static func keys(ks: Array, t: float) -> Dictionary:
	var k0: Array = ks[0]
	if t <= float(k0[0]):
		return k0[1]
	for i in range(1, ks.size()):
		var k1: Array = ks[i]
		if t <= float(k1[0]):
			var kp: Array = ks[i - 1]
			var span := maxf(float(k1[0]) - float(kp[0]), 1e-4)
			var u := clampf((t - float(kp[0])) / span, 0.0, 1.0)
			var e: int = k1[2] if k1.size() > 2 else 0
			match e:
				1:
					u = u * u * u
				2:
					u = 1.0 - pow(1.0 - u, 3.0)
				3:
					pass
				_:
					u = u * u * (3.0 - 2.0 * u)
			return mix(kp[1], k1[1], u)
	return (ks[ks.size() - 1] as Array)[1]


static func pose_bone(a: Dictionary, b: int, pos: Vector3, q: Quaternion) -> void:
	var sk: Skeleton3D = a["sk"]
	sk.set_bone_pose_position(b, pos)
	sk.set_bone_pose_rotation(b, q)
	var G: Array[Transform3D] = a["G"]
	var p: int = (a["par"] as PackedInt32Array)[b]
	var local := Transform3D(Basis(q), pos)
	G[b] = G[p] * local if p >= 0 else local


## Pose the body bones: list of [bone name, position key ("" = rest), rotation key].
static func body(a: Dictionary, P: Dictionary, list: Array) -> void:
	var bi: Dictionary = a["bi"]
	var rest: Array[Vector3] = a["rest"]
	for e: Array in list:
		var b: int = bi[e[0]]
		var pos: Vector3 = rest[b] if e[1] == "" else P[e[1]]
		var r: Vector3 = P.get(e[2], Vector3.ZERO)
		pose_bone(a, b, pos, Quaternion.from_euler(r))


## Two-bone IK: joint s, target t, pole (the way the middle joint points), rest offsets o1, o2, rest pole pr; all in
## the parent's space. Returns [upper rotation, lower local rotation].
static func ik(s: Vector3, t: Vector3, pole: Vector3, o1: Vector3, o2: Vector3, pr: Vector3) -> Array:
	var l1 := o1.length()
	var l2 := o2.length()
	var dv := t - s
	var d := clampf(dv.length(), absf(l1 - l2) + 0.01, (l1 + l2) * 0.9995)
	var u := dv.normalized() if dv.length_squared() > 1e-8 else (o1 + o2).normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var v := pole - u * pole.dot(u)
	if v.length_squared() < 1e-8:
		v = pr - u * pr.dot(u)
	if v.length_squared() < 1e-8:
		v = u.cross(Vector3.RIGHT)
	v = v.normalized()
	var e := s + u * a + v * h
	var w := s + u * d
	var ur := (o1 + o2).normalized()
	var vr := pr - ur * pr.dot(ur)
	if vr.length_squared() < 1e-8:
		vr = ur.cross(Vector3.RIGHT)
	vr = vr.normalized()
	var nr := ur.cross(vr)
	var nt := u.cross(v)
	var R1 := _fr(e - s, nt) * _fr(o1, nr).transposed()
	var R2 := _fr(w - e, nt) * _fr(o2, nr).transposed()
	return [R1, R1.transposed() * R2]


static func _fr(dir: Vector3, n: Vector3) -> Basis:
	var y := dir.normalized()
	var x := n - y * n.dot(y)
	if x.length_squared() < 1e-10:
		x = y.cross(Vector3.FORWARD)
	x = x.normalized()
	return Basis(x, y, x.cross(y))


## Solve every limb of the model for pose P (targets and poles in root space).
static func limbs(a: Dictionary, P: Dictionary) -> void:
	var sk: Skeleton3D = a["sk"]
	var G: Array[Transform3D] = a["G"]
	var groot: Transform3D = G[0]
	for L: Dictionary in a["limbs"]:
		var par: Transform3D = G[L["p"]]
		var inv := par.affine_inverse()
		var tgt: Vector3 = inv * (groot * (P[L["t"]] as Vector3))
		var pole: Vector3 = inv.basis * (groot.basis * (P[L["pk"]] as Vector3))
		var r := ik(L["os"], tgt, pole, L["o1"], L["o2"], L["pr"])
		var R1: Basis = r[0]
		var R2: Basis = r[1]
		sk.set_bone_pose_rotation(L["u"], Quaternion(R1.orthonormalized()))
		sk.set_bone_pose_rotation(L["l"], Quaternion(R2.orthonormalized()))
		var f = P.get(L["f"], 0.0)
		if L["flat"]:
			var want := inv.basis * groot.basis * Basis(Vector3.RIGHT, float(f))
			sk.set_bone_pose_rotation(L["e"], Quaternion(((R1 * R2).transposed() * want).orthonormalized()))
		else:
			sk.set_bone_pose_rotation(L["e"], Quaternion.from_euler(f if f is Vector3 else Vector3.ZERO))


## Where a foot is in a walk cycle: lp = this limb's phase (0..1), duty = share on the ground, S = stride.
static func gait(n: Vector3, lp: float, duty: float, S: float, lift: float) -> Vector3:
	if lp < duty:
		var u := lp / duty
		return n + Vector3(0.0, 0.0, -S * duty * (0.5 - u))
	var u := (lp - duty) / (1.0 - duty)
	var e := u * u * (3.0 - 2.0 * u)
	return n + Vector3(0.0, lift * sin(PI * u), S * duty * (0.5 - e))


## Advance the walk phase; "step" when a limb touches down. offs: phase offset per limb. Returns the limb phases.
static func walk(a: Dictionary, c: Dictionary, dt: float, freq: float, offs: Array, ev: Array) -> PackedFloat32Array:
	var spd := absf(float(c["speed"]))
	var turning := absf(float(c["turn"])) > 0.15
	var moving := spd > 0.25 or turning
	if moving or float(a["mv"]) > 0.02:
		a["ph"] = fmod(float(a["ph"]) + freq * dt, 1.0)
	var lph: PackedFloat32Array = a["lph"]
	var out := PackedFloat32Array()
	for i in offs.size():
		var lp := fposmod(float(a["ph"]) - float(offs[i]), 1.0)
		if lp < lph[i] - 0.5 and float(a["mv"]) > 0.35 and not c["dead"] and float(a["air_w"]) < 0.5:
			ev.append("step")
		lph[i] = lp
		out.append(lp)
	a["lph"] = lph
	return out


static func jaw(a: Dictionary, bn: String, open: float) -> void:
	var bi: Dictionary = a["bi"]
	if bi.has(bn):
		var rest: Array[Vector3] = a["rest"]
		pose_bone(a, bi[bn], rest[bi[bn]], Quaternion(Vector3.RIGHT, -open))


## Additive look, flinch and turn lean on the neck / head / chest keys.
static func look(P: Dictionary, c: Dictionary, neck: String, head: String, k := 1.0) -> void:
	var ly: float = c["ly"]
	var lp: float = c["lp"]
	P[neck] = (P[neck] as Vector3) + Vector3(lp * 0.4, ly * 0.4, 0.0) * k
	P[head] = (P[head] as Vector3) + Vector3(lp * 0.6, ly * 0.6, 0.0) * k


static func flinch(P: Dictionary, c: Dictionary, chest: String, head: String) -> void:
	var f: float = c["flinch"]
	if f <= 0.001:
		return
	P[chest] = (P[chest] as Vector3) + Vector3(0.14, 0.06, 0.04) * f
	P[head] = (P[head] as Vector3) + Vector3(0.18, 0.25, 0.0) * f
	P["hips"] = (P["hips"] as Vector3) + Vector3(0.0, -0.2, 0.5) * f
	if P.has("jaw"):
		P["jaw"] = float(P["jaw"]) + 0.25 * f
