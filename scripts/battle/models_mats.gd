extends RefCounted
## Shared kit for the vehicle and soldier models (models.gd preloads it). Nothing is loaded from disk.
##  - Materials: ONE paint shader draws every painted, metal, rubber and lamp part (vertex colour alpha picks
##    camouflage / team colour / plain colour; CUSTOM0 holds roughness, metallic, mud and glow), so a whole
##    hull is a single draw call. Camouflage is computed from the mesh-space position (no textures).
##    Also: glass, canopy glass, moving tracks, rotor blades and their blur disc, jet flames, burnt wreck.
##    Materials are cached per (camo, team, use), shared by every vehicle of that look.
##  - MB: a small mesh builder for flat-shaded armour plates, bevelled boxes, lofts, lathes and cylinders.

const GD := preload("res://scripts/data/game_data.gd")

## a, b, c, d: camouflage colours (a is the base), cover: how much of b, c, d shows (higher = less, 2 = none),
## dirt: mud on the lower hull and the tracks, dust: on top faces, vest/kit/jute: soldier gear.
const CAMOS := {
	"woodland": {"a": Color(0.27, 0.32, 0.19), "b": Color(0.31, 0.25, 0.17), "c": Color(0.075, 0.075, 0.065), "d": Color(0.30, 0.33, 0.21),
		"cover": Vector3(0.5, 0.6, 2.0), "dirt": Color(0.24, 0.18, 0.12), "dust": Color(0.47, 0.42, 0.33),
		"vest": Color(0.26, 0.28, 0.19), "kit": Color(0.20, 0.21, 0.15), "jute": [Color(0.31, 0.33, 0.18), Color(0.37, 0.31, 0.2), Color(0.22, 0.26, 0.14)]},
	"desert": {"a": Color(0.70, 0.60, 0.44), "b": Color(0.56, 0.45, 0.31), "c": Color(0.78, 0.70, 0.55), "d": Color(0.70, 0.60, 0.44),
		"cover": Vector3(0.55, 0.62, 2.0), "dirt": Color(0.62, 0.52, 0.37), "dust": Color(0.76, 0.67, 0.51),
		"vest": Color(0.55, 0.46, 0.33), "kit": Color(0.47, 0.39, 0.28), "jute": [Color(0.66, 0.57, 0.41), Color(0.55, 0.46, 0.32), Color(0.72, 0.64, 0.48)]},
	"jungle": {"a": Color(0.20, 0.26, 0.15), "b": Color(0.31, 0.31, 0.17), "c": Color(0.24, 0.18, 0.12), "d": Color(0.055, 0.065, 0.05),
		"cover": Vector3(0.5, 0.58, 0.66), "dirt": Color(0.2, 0.15, 0.1), "dust": Color(0.36, 0.31, 0.23),
		"vest": Color(0.22, 0.25, 0.16), "kit": Color(0.17, 0.19, 0.12), "jute": [Color(0.2, 0.27, 0.12), Color(0.29, 0.29, 0.15), Color(0.16, 0.2, 0.1)]},
	"winter": {"a": Color(0.77, 0.78, 0.79), "b": Color(0.36, 0.38, 0.30), "c": Color(0.58, 0.60, 0.61), "d": Color(0.83, 0.84, 0.85),
		"cover": Vector3(0.63, 0.6, 2.0), "dirt": Color(0.38, 0.35, 0.32), "dust": Color(0.92, 0.94, 0.97),
		"vest": Color(0.80, 0.81, 0.82), "kit": Color(0.62, 0.63, 0.62), "jute": [Color(0.8, 0.81, 0.82), Color(0.7, 0.72, 0.72), Color(0.5, 0.52, 0.46)]},
	"grey": {"a": Color(0.48, 0.50, 0.52), "b": Color(0.37, 0.39, 0.41), "c": Color(0.58, 0.60, 0.62), "d": Color(0.48, 0.50, 0.52),
		"cover": Vector3(0.53, 0.66, 2.0), "dirt": Color(0.3, 0.27, 0.22), "dust": Color(0.55, 0.53, 0.49),
		"vest": Color(0.36, 0.38, 0.38), "kit": Color(0.28, 0.29, 0.29), "jute": [Color(0.42, 0.44, 0.4), Color(0.35, 0.36, 0.33), Color(0.5, 0.5, 0.46)]},
	"black": {"a": Color(0.11, 0.115, 0.12), "b": Color(0.18, 0.18, 0.19), "c": Color(0.055, 0.055, 0.06), "d": Color(0.11, 0.115, 0.12),
		"cover": Vector3(0.53, 0.63, 2.0), "dirt": Color(0.21, 0.18, 0.14), "dust": Color(0.36, 0.34, 0.31),
		"vest": Color(0.1, 0.1, 0.1), "kit": Color(0.08, 0.08, 0.08), "jute": [Color(0.16, 0.17, 0.14), Color(0.12, 0.12, 0.1), Color(0.22, 0.22, 0.19)]},
	# the Horned Horde's junkyard paint (Goat War Front): rust, old hay, soot and splashes of toxic green
	"goat": {"a": Color(0.40, 0.26, 0.15), "b": Color(0.58, 0.48, 0.24), "c": Color(0.08, 0.075, 0.07), "d": Color(0.26, 0.45, 0.12),
		"cover": Vector3(0.48, 0.62, 0.7), "dirt": Color(0.3, 0.22, 0.14), "dust": Color(0.55, 0.47, 0.33),
		"vest": Color(0.36, 0.25, 0.15), "kit": Color(0.25, 0.18, 0.11), "jute": [Color(0.55, 0.45, 0.22), Color(0.4, 0.28, 0.16), Color(0.3, 0.45, 0.15)]},
}
const NEUTRAL_MARK := Color(0.78, 0.78, 0.72)
## Camouflage size (pattern frequency per metre), dust and paint wear for each use.
const USES := {
	"ground": {"scale": 0.34, "dust": 0.26, "wear": 1.0},
	"air": {"scale": 0.3, "dust": 0.1, "wear": 0.4, "panel": 1.0},
	"soldier": {"scale": 2.4, "dust": 0.15, "wear": 0.0},
}

static var _shaders := {}
static var _mats := {}


static func camo_of(camo: String) -> Dictionary:
	return CAMOS.get(camo, CAMOS["woodland"])


static func team_color(team: int) -> Color:
	if team < 0 or team >= GD.TEAM_COLORS.size():
		return NEUTRAL_MARK
	return GD.TEAM_COLORS[team]


# ---------------------------------------------------------------- shaders
const NOISE := """
float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * (3.0 - 2.0 * f);
	float a = mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), u.x);
	float b = mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), u.x);
	float c = mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), u.x);
	float d = mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), u.x);
	return mix(mix(a, b, u.y), mix(c, d, u.y), u.z);
}
float fbm(vec3 p) {
	return vnoise(p) * 0.6 + vnoise(p * 2.13 + 7.31) * 0.28 + vnoise(p * 4.37 + 1.73) * 0.12;
}
vec3 lin(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}
"""

const PAINT_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 col_a : source_color = vec3(0.3, 0.33, 0.21);
uniform vec3 col_b : source_color = vec3(0.33, 0.26, 0.17);
uniform vec3 col_c : source_color = vec3(0.07);
uniform vec3 col_d : source_color = vec3(0.3, 0.33, 0.21);
uniform vec3 cover = vec3(0.53, 0.63, 2.0);
uniform float scale = 0.42;
uniform vec3 team_col : source_color = vec3(0.86, 0.18, 0.16);
uniform vec3 dirt_col : source_color = vec3(0.24, 0.18, 0.12);
uniform vec3 dust_col : source_color = vec3(0.47, 0.42, 0.33);
uniform float dust_amt = 0.38;
uniform float wear_amt = 1.0;
uniform float panel_amt = 0.0;

varying vec3 opos;
varying vec3 onrm;
varying vec4 mat;
%NOISE%
float blot(float n, float t) {
	float w = max(fwidth(n) * 0.75, 0.002);
	return smoothstep(t - w, t + w, n);
}

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
	mat = CUSTOM0;
}

void fragment() {
	float mode = COLOR.a;
	vec3 base = lin(COLOR.rgb);
	float painted = step(0.25, mode);
	float px = length(fwidth(opos));
	float near = 1.0 - smoothstep(0.012, 0.035, px);
	if (mode > 0.75 && UV.y > 50.0) {
		base *= col_a;
	} else if (mode > 0.75) {
		vec3 p = opos * scale;
		vec3 c = col_a;
		c = mix(c, col_b, blot(fbm(p + vec3(3.1, 0.0, 1.7)), cover.x));
		c = mix(c, col_c, blot(fbm(p * 1.17 + vec3(11.3, 5.1, 2.2)), cover.y));
		c = mix(c, col_d, blot(fbm(p * 0.93 + vec3(-6.7, 13.0, 8.4)), cover.z));
		base *= c;
	} else if (mode > 0.25) {
		base *= team_col;
	}
	float rough = mat.r;
	float metal = mat.g;
	float fine = mix(0.5, vnoise(opos * 23.0), near);
	base *= 0.93 + 0.14 * fine;
	// panel lines (aircraft): planes of constant x, y and z, faded where the plane runs along the surface
	if (panel_amt > 0.0 && painted > 0.5) {
		vec3 q = opos * vec3(1.05, 1.3, 0.72);
		vec3 dq = abs(fract(q + 0.5) - 0.5);
		vec3 fw = fwidth(q) + 0.0001;
		vec3 ln = 1.0 - smoothstep(vec3(0.004), vec3(0.004) + fw * 1.2, dq);
		vec3 an = abs(normalize(onrm));
		ln *= (1.0 - smoothstep(0.55, 0.8, an)) * vec3(1.0, 1.0, 1.0);
		float line = max(ln.x, max(ln.y, ln.z)) * near;
		base *= 1.0 - 0.35 * panel_amt * line;
	}
	// rain and grime streaks running down the sides
	float side = 1.0 - abs(onrm.y);
	float streak = vnoise(opos * vec3(9.0, 0.55, 9.0) + 4.0);
	base *= 1.0 - 0.16 * smoothstep(0.55, 0.92, streak) * side * painted;
	// chipped paint showing bare metal
	float chip = smoothstep(0.785, 0.8, vnoise(opos * 7.0 + 2.0) * 0.6 + vnoise(opos * 29.0) * 0.4) * wear_amt * painted * near;
	base = mix(base, vec3(0.085, 0.08, 0.075), chip * 0.85);
	metal = mix(metal, 0.65, chip);
	rough = mix(rough, 0.5, chip);
	// dust settles on the top faces
	float up = smoothstep(0.45, 0.95, onrm.y);
	base = mix(base, dust_col, up * dust_amt * smoothstep(0.32, 0.72, fbm(opos * 1.7 + 5.0)));
	// mud splashed up from the ground (amount baked per vertex from its height) broken up by noise
	float mud = mat.b * (0.45 + 1.15 * fbm(opos * vec3(2.3, 4.5, 2.3) + 1.3)) - 0.28;
	mud = smoothstep(0.05, 0.5, mud);
	base = mix(base, dirt_col, mud);
	rough = mix(rough, 0.96, mud);
	metal *= 1.0 - mud;
	ALBEDO = base;
	ROUGHNESS = clamp(rough + (fine - 0.5) * 0.14, 0.04, 1.0);
	METALLIC = metal;
	EMISSION = lin(COLOR.rgb) * mat.a * 10.0;
}
"""

const TRACK_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

instance uniform float scroll = 0.0;
instance uniform vec4 offs_a = vec4(0.0);
instance uniform vec4 offs_b = vec4(0.0);
uniform vec3 mud_col : source_color = vec3(0.24, 0.18, 0.12);
uniform float mud_amt = 0.9;

varying vec3 opos;
%NOISE%
float pick(int i) {
	vec4 v = i < 4 ? offs_a : offs_b;
	int j = i < 4 ? i : i - 4;
	return j == 0 ? v.x : (j == 1 ? v.y : (j == 2 ? v.z : v.w));
}

void vertex() {
	int ia = int(CUSTOM0.r * 15.0 + 0.5);
	int ib = int(CUSTOM0.g * 15.0 + 0.5);
	VERTEX.y += mix(pick(ia), pick(ib), CUSTOM0.b) * CUSTOM0.a;
	opos = VERTEX;
}

void fragment() {
	float face = UV.y;
	float u = UV.x - scroll;
	float cu = fract(u);
	float fw = clamp(fwidth(UV.x) * 2.5, 0.0, 1.0);
	float h;
	vec3 c;
	float met;
	float rough;
	if (face < 1.5) {
		float v = face;
		float pu = smoothstep(0.06, 0.13, cu) * (1.0 - smoothstep(0.74, 0.81, cu));
		float pv = smoothstep(0.07, 0.11, v) * (1.0 - smoothstep(0.43, 0.47, v)) + smoothstep(0.53, 0.57, v) * (1.0 - smoothstep(0.89, 0.93, v));
		float pad = pu * pv;
		float gap = 1.0 - smoothstep(0.0, 0.05, cu) * (1.0 - smoothstep(0.9, 0.97, cu));
		h = 0.45 + 0.55 * pad - 0.45 * gap;
		c = mix(vec3(0.05, 0.048, 0.045), vec3(0.022, 0.022, 0.022), pad);
		c *= 1.0 - 0.7 * gap;
		met = mix(0.45, 0.0, pad);
		rough = mix(0.62, 0.9, pad);
	} else if (face < 3.5) {
		float v = face - 2.0;
		float horn = smoothstep(0.41, 0.45, v) * (1.0 - smoothstep(0.55, 0.59, v)) * smoothstep(0.12, 0.2, cu) * (1.0 - smoothstep(0.62, 0.7, cu));
		float gap = 1.0 - smoothstep(0.0, 0.05, cu) * (1.0 - smoothstep(0.9, 0.96, cu));
		float polish = smoothstep(0.1, 0.18, v) * (1.0 - smoothstep(0.36, 0.41, v)) + smoothstep(0.59, 0.64, v) * (1.0 - smoothstep(0.82, 0.9, v));
		h = 0.35 + 0.65 * horn - 0.35 * gap;
		c = mix(vec3(0.04, 0.038, 0.035), vec3(0.11, 0.105, 0.1), polish * 0.6);
		c *= 1.0 - 0.6 * gap;
		met = 0.3;
		rough = mix(0.8, 0.55, polish);
	} else {
		float pin = smoothstep(0.28, 0.33, cu) * (1.0 - smoothstep(0.5, 0.55, cu));
		h = 0.5 + 0.4 * pin;
		c = vec3(0.05, 0.047, 0.044) * (1.0 + 0.8 * pin);
		met = 0.5;
		rough = 0.6;
	}
	h = mix(h, 0.5, fw);
	// mud stuck in the links (moves with the track)
	float m = vnoise(vec3(u * 0.55, face * 1.7, 3.0)) * 0.65 + vnoise(vec3(u * 2.3, face * 5.0, 7.0)) * 0.35;
	float edge = face > 4.5 ? 1.0 : (face < 1.5 ? 0.75 : 0.35);
	float mud = smoothstep(0.42, 0.62, m * mud_amt * (0.75 + edge * 0.5));
	c = mix(c, mud_col * 0.8, mud * 0.9);
	rough = mix(rough, 0.95, mud);
	met *= 1.0 - mud;
	h += mud * 0.4;
	// bump from the link pattern (surface gradient, no tangents needed)
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dFdx(h) * r1 + dFdy(h) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * 0.02);
	ALBEDO = c;
	METALLIC = met;
	ROUGHNESS = rough;
}
"""

const BLADE_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

instance uniform float fade = 1.0;
const float BAYER[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

vec3 lin(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

void fragment() {
	ivec2 q = ivec2(FRAGCOORD.xy) % 4;
	float t = (BAYER[q.y * 4 + q.x] + 0.5) / 16.0;
	if (t > fade) {
		discard;
	}
	ALBEDO = lin(COLOR.rgb);
	ROUGHNESS = 0.55;
	METALLIC = 0.1;
}
"""

const DISC_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

instance uniform float alpha = 0.0;
uniform float blades = 4.0;
uniform vec3 tip_col : source_color = vec3(0.55, 0.53, 0.45);

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);
	float ghost = pow(abs(cos(ang * blades * 0.5 + TIME * 1.7)), 24.0);
	float body = smoothstep(0.05, 0.25, r) * (1.0 - smoothstep(0.97, 1.0, r));
	float tip = smoothstep(0.9, 0.92, r) * (1.0 - smoothstep(0.96, 0.98, r));
	ALBEDO = mix(vec3(0.03), tip_col, tip * 0.6);
	ALPHA = clamp(alpha * body * (0.26 + 0.24 * ghost + 0.1 * tip) * mix(0.55, 1.0, r), 0.0, 1.0);
	ROUGHNESS = 0.7;
}
"""

const FLAME_SHADER := """
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

instance uniform float power = 0.0;
instance uniform float burner = 0.0;

void fragment() {
	float t = UV.y;
	float facing = pow(clamp(abs(dot(NORMAL, VIEW)), 0.0, 1.0), 1.4);
	float diamonds = 0.6 + 0.4 * pow(abs(sin(t * 21.0 - 0.6)), 5.0) * (1.0 - t);
	vec3 hot = mix(vec3(1.0, 0.92, 0.8), vec3(1.0, 0.45, 0.12), smoothstep(0.05, 0.6, t));
	vec3 c = mix(vec3(0.45, 0.55, 1.0), hot, burner);
	float fade = (1.0 - smoothstep(0.15, 1.0, t)) * smoothstep(0.0, 0.03, t);
	float k = (power * 0.45 + burner * 1.8) * fade * facing * diamonds;
	ALBEDO = c * k * 2.5;
	ALPHA = clamp(k, 0.0, 1.0);
}
"""

const CHAR_SHADER := """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

varying vec3 opos;
varying vec3 onrm;
%NOISE%
void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
}

void fragment() {
	float n = fbm(opos * 1.4);
	float rust = smoothstep(0.6, 0.8, fbm(opos * 3.6 + 3.0)) * (0.6 + 0.4 * vnoise(opos * 11.0));
	vec3 c = mix(vec3(0.01, 0.009, 0.008), vec3(0.036, 0.031, 0.027), n);
	c = mix(c, vec3(0.055, 0.025, 0.012), rust * 0.75);
	float ash = smoothstep(0.65, 0.95, onrm.y) * smoothstep(0.5, 0.76, fbm(opos * 3.1 + 9.0));
	c = mix(c, vec3(0.1, 0.096, 0.09), ash * 0.65);
	float fine = vnoise(opos * 27.0);
	ALBEDO = c * (0.8 + 0.4 * fine);
	ROUGHNESS = 0.95;
	METALLIC = 0.08;
	SPECULAR = 0.3;
}
"""


static func _shader(id: String) -> Shader:
	if _shaders.has(id):
		return _shaders[id]
	var src: String = {"paint": PAINT_SHADER, "paint_skin": PAINT_SHADER, "track": TRACK_SHADER, "blade": BLADE_SHADER, "disc": DISC_SHADER,
		"flame": FLAME_SHADER, "char": CHAR_SHADER, "char_skin": CHAR_SHADER}[id]
	var s := Shader.new()
	s.code = src.replace("%NOISE%", NOISE)
	if id.ends_with("_skin"):
		# skinned meshes: the pattern follows the rest position (CUSTOM1), so it doesn't slide over moving parts
		s.code = s.code.replace("opos = VERTEX;", "opos = CUSTOM1.xyz;")
	_shaders[id] = s
	return s


## The camouflage paint for (camo, team, use): use = "ground", "air" or "soldier". skin: for skinned meshes.
static func paint_mat(camo: String, team: int, use: String, skin := false) -> ShaderMaterial:
	var key := "paint|%s|%d|%s|%s" % [camo, team, use, skin]
	if _mats.has(key):
		return _mats[key]
	var c := camo_of(camo)
	var u: Dictionary = USES.get(use, USES["ground"])
	var m := ShaderMaterial.new()
	m.shader = _shader("paint_skin" if skin else "paint")
	m.set_shader_parameter("col_a", c["a"])
	m.set_shader_parameter("col_b", c["b"])
	m.set_shader_parameter("col_c", c["c"])
	m.set_shader_parameter("col_d", c["d"])
	m.set_shader_parameter("cover", c["cover"])
	m.set_shader_parameter("scale", u["scale"])
	m.set_shader_parameter("team_col", team_color(team))
	m.set_shader_parameter("dirt_col", c["dirt"])
	m.set_shader_parameter("dust_col", c["dust"])
	m.set_shader_parameter("dust_amt", u["dust"])
	m.set_shader_parameter("wear_amt", u["wear"])
	m.set_shader_parameter("panel_amt", u.get("panel", 0.0))
	_mats[key] = m
	return m


static func track(camo: String) -> ShaderMaterial:
	var key := "track|" + camo
	if _mats.has(key):
		return _mats[key]
	var m := ShaderMaterial.new()
	m.shader = _shader("track")
	m.set_shader_parameter("mud_col", camo_of(camo)["dirt"])
	_mats[key] = m
	return m


static func simple(id: String) -> Material:
	if _mats.has(id):
		return _mats[id]
	var m: Material
	match id:
		"glass":
			var g := StandardMaterial3D.new()
			g.albedo_color = Color(0.035, 0.05, 0.055)
			g.metallic = 0.55
			g.metallic_specular = 0.9
			g.roughness = 0.05
			m = g
		"canopy":
			var g := StandardMaterial3D.new()
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.albedo_color = Color(0.13, 0.17, 0.2, 0.32)
			g.metallic = 0.35
			g.metallic_specular = 1.0
			g.roughness = 0.03
			g.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			m = g
		"visor":
			var g := StandardMaterial3D.new()
			g.albedo_color = Color(0.05, 0.04, 0.02)
			g.metallic = 0.85
			g.metallic_specular = 1.0
			g.roughness = 0.08
			m = g
		"blade", "disc", "flame":
			var s := ShaderMaterial.new()
			s.shader = _shader(id)
			m = s
		"char", "char_skin":
			var s := ShaderMaterial.new()
			s.shader = _shader(id)
			m = s
		"hidden":
			var s := ShaderMaterial.new()
			var sh := Shader.new()
			sh.code = "shader_type spatial;\nrender_mode unshaded, shadows_disabled;\nvoid vertex() {\n\tPOSITION = vec4(2.0, 2.0, 2.0, 1.0);\n}\n"
			s.shader = sh
			m = s
		_:
			m = StandardMaterial3D.new()
	_mats[id] = m
	return m


## A skinned mesh on a new Skeleton3D: bones = [[name, parent index, rest Transform3D], ...]. Returns the skeleton
## (child of parent) with a "Mesh" MeshInstance3D under it.
static func skinned_mesh(parent: Node, n: String, mesh: Mesh, bones: Array) -> Skeleton3D:
	var sk := Skeleton3D.new()
	sk.name = n
	for b: Array in bones:
		var i := sk.add_bone(b[0])
		sk.set_bone_parent(i, b[1])
		sk.set_bone_rest(i, b[2])
	sk.reset_bone_poses()
	parent.add_child(sk)
	var mi := MeshInstance3D.new()
	mi.name = "Mesh"
	mi.mesh = mesh
	sk.add_child(mi)
	mi.skeleton = NodePath("..")
	mi.skin = sk.create_skin_from_rest_transforms()
	return sk


## Global (skeleton-space) rest transforms of a bone list as given to skinned_mesh().
static func bone_globals(bones: Array) -> Array[Transform3D]:
	var g: Array[Transform3D] = []
	for b: Array in bones:
		var p: int = b[1]
		g.append((g[p] * (b[2] as Transform3D)) if p >= 0 else (b[2] as Transform3D))
	return g


## The material for one surface kind of a cached mesh.
static func for_kind(kind: String, camo: String, team: int, use: String) -> Material:
	match kind:
		"paint":
			return paint_mat(camo, team, use)
		"paint_skin":
			return paint_mat(camo, team, use, true)
		"track":
			return track(camo)
		_:
			return simple(kind)


# ---------------------------------------------------------------- the mesh builder
## MB collects triangles per surface kind ("paint", "glass", "canopy", "track", "blade", "disc", "flame", "visor")
## and commits them as one ArrayMesh (one surface per kind; mesh meta "kinds" lists them in order).
## Material state: paint() camouflage, team() team colour, raw() a plain colour. Everything added goes through
## the transform stack (push / pop). Faces are oriented automatically (each primitive knows its outside).
class MB extends RefCounted:
	var tris := 0
	var col := Color(1, 1, 1, 1)
	var prm := Color(0.62, 0.0, 0.0, 0.0)     # roughness, metallic, (mud is computed), glow
	var dirt := 1.0                            # mud multiplier for what is added now
	var dirt_top := 1.5                        # mud fades out at this height above the ground
	var ground := 0.0                          # height of the mesh origin above the ground at rest
	var uv := Vector2.ZERO
	var uv_fn := Callable()                    # optional: func(local_point) -> Vector2
	var xf := Transform3D.IDENTITY
	var _nb := Basis.IDENTITY
	var _stack: Array[Transform3D] = []
	var _kind := "paint"
	var _store := {}
	var _order: Array[String] = ["paint"]
	var _v := PackedVector3Array()
	var _n := PackedVector3Array()
	var _c := PackedColorArray()
	var _t := PackedVector2Array()
	var _x := PackedByteArray()
	## Skinning: set skinned = true before adding anything, then bone = the bone index for what follows.
	var skinned := false
	var bone := 0
	var _bn := PackedInt32Array()
	var _bw := PackedFloat32Array()
	var _rp := PackedFloat32Array()

	# ------------------------------------------------ state
	func use(k: String) -> void:
		if k == _kind:
			return
		_store[_kind] = [_v, _n, _c, _t, _x, _bn, _bw, _rp]
		_kind = k
		if _store.has(k):
			var a: Array = _store[k]
			_v = a[0]
			_n = a[1]
			_c = a[2]
			_t = a[3]
			_x = a[4]
			_bn = a[5]
			_bw = a[6]
			_rp = a[7]
		else:
			_v = PackedVector3Array()
			_n = PackedVector3Array()
			_c = PackedColorArray()
			_t = PackedVector2Array()
			_x = PackedByteArray()
			_bn = PackedInt32Array()
			_bw = PackedFloat32Array()
			_rp = PackedFloat32Array()
			_order.append(k)

	func paint(tint := 1.0, rough := 0.6, metal := 0.0) -> void:
		col = Color(tint, tint, tint, 1.0)
		prm = Color(rough, metal, 0.0, 0.0)
		uv = Vector2.ZERO

	## Paint in the plain base colour of the scheme (no blotches): wheels, small parts.
	func base(tint := 1.0, rough := 0.6, metal := 0.0) -> void:
		paint(tint, rough, metal)
		uv = Vector2(0.0, 99.0)

	func team(rough := 0.5) -> void:
		col = Color(1, 1, 1, 0.5)
		prm = Color(rough, 0.0, 0.0, 0.0)
		uv = Vector2.ZERO

	func raw(c: Color, rough := 0.7, metal := 0.0, glow := 0.0) -> void:
		col = Color(c.r, c.g, c.b, 0.0)
		prm = Color(rough, metal, 0.0, glow)
		uv = Vector2.ZERO

	func rubber() -> void:
		raw(Color(0.06, 0.06, 0.06), 0.88)

	func steel(shade := 0.42) -> void:
		raw(Color(shade, shade, shade * 0.96), 0.4, 0.85)

	func dark(shade := 0.1) -> void:
		raw(Color(shade, shade, shade), 0.55, 0.35)

	func lamp(c: Color, glow := 1.0) -> void:
		raw(c, 0.15, 0.0, glow)

	func state() -> Array:
		return [col, prm, dirt, _kind, uv]

	func restore(s: Array) -> void:
		col = s[0]
		prm = s[1]
		dirt = s[2]
		use(s[3])
		uv = s[4]

	func push(t: Transform3D) -> void:
		_stack.append(xf)
		xf = xf * t
		_nb = xf.basis.inverse().transposed()

	func push_at(pos: Vector3, b := Basis.IDENTITY) -> void:
		push(Transform3D(b, pos))

	func pop() -> void:
		xf = _stack.pop_back()
		_nb = xf.basis.inverse().transposed()

	# ------------------------------------------------ raw output
	func _vert(p: Vector3, n: Vector3, lp: Vector3) -> void:
		_v.append(p)
		_n.append(n)
		_c.append(col)
		_t.append(uv_fn.call(lp) if uv_fn.is_valid() else uv)
		var d := dirt * clampf((dirt_top - p.y - ground) / dirt_top, 0.0, 1.0)
		_x.append(int(clampf(prm.r, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(prm.g, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(d, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(prm.a, 0.0, 1.0) * 255.0))
		if skinned:
			_skin(p)

	func _skin(p: Vector3) -> void:
		_bn.append(bone)
		_bn.append(0)
		_bn.append(0)
		_bn.append(0)
		_bw.append(1.0)
		_bw.append(0.0)
		_bw.append(0.0)
		_bw.append(0.0)
		_rp.append(p.x)
		_rp.append(p.y)
		_rp.append(p.z)
		_rp.append(1.0)

	## One vertex with everything given (mesh space, no transform): used by the track belt.
	func vert_raw(p: Vector3, n: Vector3, t: Vector2, custom: Color) -> void:
		_v.append(p)
		_n.append(n)
		_c.append(col)
		_t.append(t)
		_x.append(int(clampf(custom.r, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(custom.g, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(custom.b, 0.0, 1.0) * 255.0))
		_x.append(int(clampf(custom.a, 0.0, 1.0) * 255.0))
		if skinned:
			_skin(p)

	## A triangle of raw vertices (mesh space): p, n, t, c are 3-element arrays; it faces hint.
	func tri_raw(p: Array, n: Array, t: Array, c: Array, hint: Vector3) -> void:
		var fn: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
		if fn.length_squared() < 1e-16:
			return
		var order := [0, 2, 1] if fn.dot(hint) > 0.0 else [0, 1, 2]
		for i in order:
			vert_raw(p[i], n[i], t[i], c[i])
		tris += 1

	func quad_raw(p: Array, n: Array, t: Array, c: Array, hint: Vector3) -> void:
		tri_raw([p[0], p[1], p[2]], [n[0], n[1], n[2]], [t[0], t[1], t[2]], [c[0], c[1], c[2]], hint)
		tri_raw([p[0], p[2], p[3]], [n[0], n[2], n[3]], [t[0], t[2], t[3]], [c[0], c[2], c[3]], hint)

	## A flat triangle. hint: a direction (local) the face should look towards (zero: keep the given order,
	## counter-clockwise seen from outside).
	func tri(a: Vector3, b: Vector3, c: Vector3, hint := Vector3.ZERO) -> void:
		var wa := xf * a
		var wb := xf * b
		var wc := xf * c
		var n := (wb - wa).cross(wc - wa)
		if n.length_squared() < 1e-16:
			return
		var flip := n.dot(_nb * hint) < 0.0 if hint != Vector3.ZERO else xf.basis.determinant() < 0.0
		if flip:
			n = -n.normalized()
			_emit(wa, wc, wb, n, n, n, a, c, b)
		else:
			n = n.normalized()
			_emit(wa, wb, wc, n, n, n, a, b, c)

	## A smooth triangle with per-vertex normals (local).
	func tri_s(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, hint := Vector3.ZERO) -> void:
		var wa := xf * a
		var wb := xf * b
		var wc := xf * c
		var n := (wb - wa).cross(wc - wa)
		if n.length_squared() < 1e-16:
			return
		var h := hint if hint != Vector3.ZERO else (na + nb + nc)
		var tna := (_nb * na).normalized()
		var tnb := (_nb * nb).normalized()
		var tnc := (_nb * nc).normalized()
		if n.dot(_nb * h) < 0.0:
			_emit(wa, wc, wb, tna, tnc, tnb, a, c, b)
		else:
			_emit(wa, wb, wc, tna, tnb, tnc, a, b, c)

	## (b - a) x (c - a) is the outside. Godot draws clockwise triangles as the front, so b and c swap.
	func _emit(a: Vector3, b: Vector3, c: Vector3, na: Vector3, nb: Vector3, nc: Vector3, la: Vector3, lb: Vector3, lc: Vector3) -> void:
		_vert(a, na, la)
		_vert(c, nc, lc)
		_vert(b, nb, lb)
		tris += 1

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, hint := Vector3.ZERO) -> void:
		tri(a, b, c, hint)
		tri(a, c, d, hint)

	# ------------------------------------------------ primitives
	func box(c: Vector3, s: Vector3) -> void:
		var h := s * 0.5
		var p := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z),
			c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
		quad(p[0], p[1], p[2], p[3], Vector3.FORWARD)
		quad(p[4], p[5], p[6], p[7], Vector3.BACK)
		quad(p[0], p[1], p[5], p[4], Vector3.DOWN)
		quad(p[3], p[2], p[6], p[7], Vector3.UP)
		quad(p[0], p[3], p[7], p[4], Vector3.LEFT)
		quad(p[1], p[2], p[6], p[5], Vector3.RIGHT)

	## A box with chamfered edges (b = chamfer size).
	func bbox(c: Vector3, s: Vector3, b := 0.02) -> void:
		var h := s * 0.5
		b = minf(b, minf(h.x, minf(h.y, h.z)) * 0.9)
		if b <= 0.001:
			box(c, s)
			return
		var rings := [
			_crect(c, h.x - b, h.z - b, b * 0.5, -h.y),
			_crect(c, h.x, h.z, b, -h.y + b),
			_crect(c, h.x, h.z, b, h.y - b),
			_crect(c, h.x - b, h.z - b, b * 0.5, h.y)]
		loft(rings)

	func _crect(c: Vector3, hx: float, hz: float, ch: float, y: float) -> PackedVector3Array:
		ch = minf(ch, minf(hx, hz) * 0.95)
		return PackedVector3Array([c + Vector3(hx - ch, y, -hz), c + Vector3(hx, y, -hz + ch), c + Vector3(hx, y, hz - ch), c + Vector3(hx - ch, y, hz),
			c + Vector3(-hx + ch, y, hz), c + Vector3(-hx, y, hz - ch), c + Vector3(-hx, y, -hz + ch), c + Vector3(-hx + ch, y, -hz)])

	## Connect closed rings (same point count) with quads; optional end caps. Rings must be (nearly) planar.
	func loft(rings: Array, cap0 := true, cap1 := true, smooth := false) -> void:
		var nr := rings.size()
		if nr < 2:
			return
		var n: int = (rings[0] as PackedVector3Array).size()
		var cen: Array[Vector3] = []
		var nor: Array[Vector3] = []
		for r in rings:
			cen.append(MB.centroid(r))
			nor.append(MB.newell(r))
		var last_ok := Vector3.ZERO
		for k in nr:
			if nor[k].length_squared() > 1e-12:
				last_ok = nor[k]
				break
		for k in nr:
			if nor[k].length_squared() < 1e-12:
				nor[k] = last_ok
			else:
				last_ok = nor[k]
		var grid := []
		if smooth:
			for k in nr:
				var rk: PackedVector3Array = rings[k]
				var ra: PackedVector3Array = rings[mini(k + 1, nr - 1)]
				var rb: PackedVector3Array = rings[maxi(k - 1, 0)]
				var row := PackedVector3Array()
				for j in n:
					var t1 := rk[(j + 1) % n] - rk[(j - 1 + n) % n]
					var t2 := ra[j] - rb[j]
					var o := t1.cross(nor[k])
					var nv := t1.cross(t2)
					if nv.length_squared() < 1e-14:
						nv = o
					if nv.dot(o) < 0.0:
						nv = -nv
					row.append(nv.normalized())
				grid.append(row)
		for k in nr - 1:
			var r0: PackedVector3Array = rings[k]
			var r1: PackedVector3Array = rings[k + 1]
			var nn := nor[k].normalized() + nor[k + 1].normalized()
			for j in n:
				var j1 := (j + 1) % n
				var e := (r0[j1] - r0[j]) + (r1[j1] - r1[j])
				var h := e.cross(nn)
				if smooth:
					var g0: PackedVector3Array = grid[k]
					var g1: PackedVector3Array = grid[k + 1]
					tri_s(r0[j], r0[j1], r1[j1], g0[j], g0[j1], g1[j1], h)
					tri_s(r0[j], r1[j1], r1[j], g0[j], g1[j1], g1[j], h)
				else:
					quad(r0[j], r0[j1], r1[j1], r1[j], h)
		if cap0:
			_cap(rings[0], cen[0] - cen[1] if cen[0].distance_to(cen[1]) > 1e-5 else -nor[0])
		if cap1:
			_cap(rings[nr - 1], cen[nr - 1] - cen[nr - 2] if cen[nr - 1].distance_to(cen[nr - 2]) > 1e-5 else nor[nr - 1])

	func _cap(ring: PackedVector3Array, hint: Vector3) -> void:
		var n := ring.size()
		var c := MB.centroid(ring)
		var pn := MB.newell(ring)
		if pn.length_squared() < 1e-12:
			return
		pn = pn.normalized()
		var u := (Vector3.UP if absf(pn.y) < 0.9 else Vector3.RIGHT).cross(pn).normalized()
		var w := pn.cross(u)
		var p2 := PackedVector2Array()
		for p in ring:
			p2.append(Vector2((p - c).dot(u), (p - c).dot(w)))
		var idx := Geometry2D.triangulate_polygon(p2)
		if idx.is_empty():
			for j in n:
				tri(c, ring[j], ring[(j + 1) % n], hint)
		else:
			for t in range(0, idx.size(), 3):
				tri(ring[idx[t]], ring[idx[t + 1]], ring[idx[t + 2]], hint)

	## Extrude a polygon through levels. stack_y: poly in (x, z), levels [[y, inset], ...];
	## stack_x: poly in (z, y), levels [[x, inset], ...]; stack_z: poly in (x, y), levels [[z, inset], ...].
	func stack_y(poly: PackedVector2Array, levels: Array, cap0 := true, cap1 := true, smooth := false) -> void:
		var rings := []
		for L in levels:
			var ring := PackedVector3Array()
			for p in MB.inset(poly, L[1]):
				ring.append(Vector3(p.x, L[0], p.y))
			rings.append(ring)
		loft(rings, cap0, cap1, smooth)

	func stack_x(poly: PackedVector2Array, levels: Array, cap0 := true, cap1 := true, smooth := false) -> void:
		var rings := []
		for L in levels:
			var ring := PackedVector3Array()
			for p in MB.inset(poly, L[1]):
				ring.append(Vector3(L[0], p.y, p.x))
			rings.append(ring)
		loft(rings, cap0, cap1, smooth)

	func stack_z(poly: PackedVector2Array, levels: Array, cap0 := true, cap1 := true, smooth := false) -> void:
		var rings := []
		for L in levels:
			var ring := PackedVector3Array()
			for p in MB.inset(poly, L[1]):
				ring.append(Vector3(p.x, p.y, L[0]))
			rings.append(ring)
		loft(rings, cap0, cap1, smooth)

	## Revolve a profile of (radius, height) points about the local +Y axis. Give the profile counter-clockwise
	## in the (r, h) plane (out along the bottom, up the outside, back in along the top); open ends are fine.
	## mats: optional per-segment [colour, params] (null = current). flat: faceted around the axis.
	func lathe(prof: PackedVector2Array, segs := 16, smooth := true, crease := 38.0, mats := [], phase := 0.0, flat := false) -> void:
		var np := prof.size()
		if np < 2:
			return
		var area := 0.0
		var closed := PackedVector2Array(prof)
		closed.append(Vector2(0.0, prof[np - 1].y))
		closed.append(Vector2(0.0, prof[0].y))
		for i in closed.size():
			var a := closed[i]
			var b := closed[(i + 1) % closed.size()]
			area += a.x * b.y - b.x * a.y
		var sgn := 1.0 if area >= 0.0 else -1.0
		var sn: Array[Vector2] = []
		for i in np - 1:
			var d := prof[i + 1] - prof[i]
			sn.append(Vector2(d.y, -d.x).normalized() * sgn)
		var cos_c := cos(deg_to_rad(crease))
		var saved := [col, prm]
		for i in np - 1:
			if mats.size() > i and mats[i] != null:
				col = mats[i][0]
				prm = mats[i][1]
			else:
				col = saved[0]
				prm = saved[1]
			var n0 := sn[i]
			var n1 := sn[i]
			if smooth:
				if i > 0 and sn[i - 1].dot(sn[i]) > cos_c:
					n0 = (sn[i - 1] + sn[i]).normalized()
				if i < np - 2 and sn[i + 1].dot(sn[i]) > cos_c:
					n1 = (sn[i + 1] + sn[i]).normalized()
			var p0 := prof[i]
			var p1 := prof[i + 1]
			if p0.x < 1e-6 and p1.x < 1e-6:
				continue
			for j in segs:
				var a0 := phase + TAU * j / segs
				var a1 := phase + TAU * (j + 1) / segs
				var am := (a0 + a1) * 0.5
				var c0 := Vector3(cos(a0), 0.0, sin(a0))
				var c1 := Vector3(cos(a1), 0.0, sin(a1))
				var cm := Vector3(cos(am), 0.0, sin(am))
				var r0 := cm if flat else c0
				var r1 := cm if flat else c1
				var A := c0 * p0.x + Vector3(0, p0.y, 0)
				var B := c1 * p0.x + Vector3(0, p0.y, 0)
				var C := c1 * p1.x + Vector3(0, p1.y, 0)
				var D := c0 * p1.x + Vector3(0, p1.y, 0)
				var nA := r0 * n0.x + Vector3(0, n0.y, 0)
				var nB := r1 * n0.x + Vector3(0, n0.y, 0)
				var nC := r1 * n1.x + Vector3(0, n1.y, 0)
				var nD := r0 * n1.x + Vector3(0, n1.y, 0)
				var hint := cm * sn[i].x + Vector3(0, sn[i].y, 0)
				if p0.x < 1e-6:
					tri_s(A, C, D, Vector3(0, n0.y, 0) if absf(n0.y) > 0.99 else nA, nC, nD, hint)
				elif p1.x < 1e-6:
					tri_s(A, B, C, nA, nB, Vector3(0, n1.y, 0) if absf(n1.y) > 0.99 else nC, hint)
				else:
					tri_s(A, B, C, nA, nB, nC, hint)
					tri_s(A, C, D, nA, nC, nD, hint)
		col = saved[0]
		prm = saved[1]

	## lathe() about an axis from point o along dir.
	func lathe_on(o: Vector3, dir: Vector3, prof: PackedVector2Array, segs := 16, smooth := true, crease := 38.0, mats := [], phase := 0.0, flat := false) -> void:
		push(Transform3D(MB.basis_y(dir), o))
		lathe(prof, segs, smooth, crease, mats, phase, flat)
		pop()

	## A cylinder (or cone when r2 >= 0) from a to b.
	func cyl(a: Vector3, b: Vector3, r: float, segs := 12, caps := true, r2 := -1.0, flat := false) -> void:
		if r2 < 0.0:
			r2 = r
		var L := a.distance_to(b)
		if L < 1e-6:
			return
		var prof := PackedVector2Array()
		if caps:
			prof.append(Vector2(0, 0))
		prof.append(Vector2(r, 0))
		prof.append(Vector2(r2, L))
		if caps:
			prof.append(Vector2(0, L))
		lathe_on(a, b - a, prof, segs, true, 50.0, [], 0.0, flat)

	func sphere(c: Vector3, r: float, segs := 12, rings := 6, scale := Vector3.ONE) -> void:
		var prof := PackedVector2Array()
		for i in rings + 1:
			var a := -PI * 0.5 + PI * i / rings
			prof.append(Vector2(cos(a) * r, sin(a) * r))
		prof[0] = Vector2(0, -r)
		prof[rings] = Vector2(0, r)
		push(Transform3D(Basis.from_scale(scale), c))
		lathe(prof, segs, true, 80.0)
		pop()

	## A flat plate given by its outline (any convex or concave polygon, in order) and thickness along its normal.
	func plate(pts: PackedVector3Array, thick: float) -> void:
		var nrm := MB.newell(pts).normalized() * thick * 0.5
		var a := PackedVector3Array()
		var b := PackedVector3Array()
		for p in pts:
			a.append(p - nrm)
			b.append(p + nrm)
		loft([a, b])

	# ------------------------------------------------ output
	func commit(name := "") -> ArrayMesh:
		_store[_kind] = [_v, _n, _c, _t, _x, _bn, _bw, _rp]
		var mesh := ArrayMesh.new()
		var kinds := PackedStringArray()
		var fmt := Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
		if skinned:
			fmt |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
		for k in _order:
			var a: Array = _store[k]
			if (a[0] as PackedVector3Array).is_empty():
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = a[0]
			arrays[Mesh.ARRAY_NORMAL] = a[1]
			arrays[Mesh.ARRAY_COLOR] = a[2]
			arrays[Mesh.ARRAY_TEX_UV] = a[3]
			arrays[Mesh.ARRAY_CUSTOM0] = a[4]
			if skinned:
				arrays[Mesh.ARRAY_BONES] = a[5]
				arrays[Mesh.ARRAY_WEIGHTS] = a[6]
				arrays[Mesh.ARRAY_CUSTOM1] = a[7]
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, fmt)
			kinds.append(k + "_skin" if skinned and (k == "paint") else k)
		mesh.set_meta("kinds", kinds)
		mesh.set_meta("tris", tris)
		mesh.resource_name = name
		return mesh

	# ------------------------------------------------ geometry helpers
	static func centroid(r: PackedVector3Array) -> Vector3:
		var c := Vector3.ZERO
		for p in r:
			c += p
		return c / maxf(r.size(), 1)

	static func newell(r: PackedVector3Array) -> Vector3:
		var nv := Vector3.ZERO
		var n := r.size()
		for i in n:
			var a := r[i]
			var b := r[(i + 1) % n]
			nv.x += (a.y - b.y) * (a.z + b.z)
			nv.y += (a.z - b.z) * (a.x + b.x)
			nv.z += (a.x - b.x) * (a.y + b.y)
		return nv

	## Move every corner of a polygon inwards by d (outwards if negative), keeping the corner count.
	static func inset(poly: PackedVector2Array, d: float) -> PackedVector2Array:
		if absf(d) < 1e-7:
			return poly
		var n := poly.size()
		var area := 0.0
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			area += a.x * b.y - b.x * a.y
		var s := 1.0 if area > 0.0 else -1.0
		var out := PackedVector2Array()
		for i in n:
			var p0 := poly[(i - 1 + n) % n]
			var p1 := poly[i]
			var p2 := poly[(i + 1) % n]
			var e0 := (p1 - p0).normalized()
			var e1 := (p2 - p1).normalized()
			var n0 := Vector2(-e0.y, e0.x) * s
			var n1 := Vector2(-e1.y, e1.x) * s
			var m := n0 + n1
			if m.length_squared() < 1e-8:
				m = n0
			m = m.normalized()
			out.append(p1 + m * (d / maxf(m.dot(n0), 0.35)))
		return out

	## A right-handed basis whose +Y points along dir.
	static func basis_y(dir: Vector3) -> Basis:
		var y := dir.normalized()
		var ref := Vector3.UP if absf(y.y) < 0.95 else Vector3.BACK
		var x := y.cross(ref).normalized()
		var z := x.cross(y)
		return Basis(x, y, z)

	## Polygon helpers for the profiles.
	static func rect2(cx: float, cy: float, w: float, h: float) -> PackedVector2Array:
		return PackedVector2Array([Vector2(cx - w * 0.5, cy - h * 0.5), Vector2(cx + w * 0.5, cy - h * 0.5), Vector2(cx + w * 0.5, cy + h * 0.5), Vector2(cx - w * 0.5, cy + h * 0.5)])

	static func circle2(r: float, n: int, cx := 0.0, cy := 0.0, phase := 0.0) -> PackedVector2Array:
		var out := PackedVector2Array()
		for i in n:
			var a := phase + TAU * i / n
			out.append(Vector2(cx + cos(a) * r, cy + sin(a) * r))
		return out


# ---------------------------------------------------------------- node helpers
static func node(parent: Node, n: String, pos := Vector3.ZERO, b := Basis.IDENTITY) -> Node3D:
	var x := Node3D.new()
	x.name = n
	x.transform = Transform3D(b, pos)
	parent.add_child(x)
	return x


static func mesh_node(parent: Node, n: String, mesh: Mesh, pos := Vector3.ZERO, b := Basis.IDENTITY) -> MeshInstance3D:
	var x := MeshInstance3D.new()
	x.name = n
	x.mesh = mesh
	x.transform = Transform3D(b, pos)
	parent.add_child(x)
	return x


static func marker(parent: Node, n: String, pos := Vector3.ZERO, b := Basis.IDENTITY) -> Marker3D:
	var x := Marker3D.new()
	x.name = n
	x.transform = Transform3D(b, pos)
	x.gizmo_extents = 0.15
	parent.add_child(x)
	return x


## Basis that turns -Z (a marker's forward) towards dir.
static func facing(dir: Vector3) -> Basis:
	var z := -dir.normalized()
	var up := Vector3.UP if absf(z.y) < 0.95 else Vector3.BACK
	var x := up.cross(z).normalized()
	return Basis(x, z.cross(x), z)
