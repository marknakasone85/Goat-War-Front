// Ground-cover grass clumps near the camera: crossed alpha-scissor cards of blades.
// Each clump takes the ground's own grass colour at its spot (the same noise and palette as terrain_ground),
// so the clumps melt into the terrain. They shrink into the ground between fade_start and fade_end,
// and bend in the wind (COLOR.a = how far up the blade a vertex is).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx, alpha_to_coverage;

uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 grass_lush : source_color = vec3(0.34, 0.41, 0.19);
uniform vec3 grass_dry : source_color = vec3(0.54, 0.51, 0.31);
uniform vec3 grass_dark : source_color = vec3(0.21, 0.28, 0.12);
uniform float dryness = 0.35;
uniform float brightness = 1.0;
uniform float fade_start = 34.0;
uniform float fade_end = 60.0;
uniform float wind = 1.0;

const mat2 ROT1 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
const mat2 ROT2 = mat2(vec2(0.28, -0.96), vec2(0.96, 0.28));
const mat2 ROT3 = mat2(vec2(-0.5, 0.866), vec2(-0.866, -0.5));

varying vec3 v_col;

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	vec2 xz = inst.xz;
	// the terrain's grass colour here (same formulas as terrain_ground.gdshader, minus the fine detail)
	vec4 mA = textureLod(noise_tex, ROT1 * xz / 911.0 + vec2(0.13, 0.71), 0.0);
	vec4 mB = textureLod(noise_tex, ROT2 * xz / 233.0 + vec2(0.37, 0.05), 0.0);
	vec4 mC = textureLod(noise_tex, ROT3 * xz / 61.0 + vec2(0.71, 0.29), 0.0);
	vec4 d3 = textureLod(noise_tex, ROT1 * xz / 19.0 + 0.3, 0.0);
	float macro = mA.r * 0.5 + mB.r * 0.33 + mC.r * 0.17;
	float dry = smoothstep(0.22, 0.85, macro + (dryness - 0.5) * 0.7);
	vec3 g = mix(grass_lush, grass_dry, dry);
	g = mix(g, grass_dark, smoothstep(0.38, 0.72, mB.g * 0.55 + mC.r * 0.45) * 0.55);
	g = mix(g, mix(grass_dry, grass_lush, 0.35) * 1.06, smoothstep(0.55, 0.8, mC.g * 0.6 + d3.g * 0.4) * 0.4);
	float h = fract(sin(dot(xz, vec2(12.9898, 78.233))) * 43758.5453);
	v_col = g * (0.9 + 0.2 * h) * brightness;

	// shrink away with distance
	float d = distance(inst, CAMERA_POSITION_WORLD);
	float k = 1.0 - smoothstep(fade_start, fade_end, d);
	VERTEX.y *= k;
	VERTEX.xz *= mix(0.5, 1.0, k);

	// wind: blades bend, tips the most
	float up = COLOR.a;
	float t = TIME;
	float ph = dot(xz, vec2(0.21, 0.13));
	float gust = sin(t * 0.37 + xz.x * 0.011 + xz.y * 0.007) * 0.5 + 0.5;
	float s = (sin(t * 1.7 + ph) * 0.6 + sin(t * 2.9 + ph * 1.3) * 0.3 + gust * 0.7) * wind;
	vec3 off = vec3(0.8, 0.0, 0.6) * s * up * up * 0.12;
	off.y -= abs(s) * up * up * 0.03;
	VERTEX += (transpose(mat3(MODEL_MATRIX)) * off) / dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz);
	// light the blades like the ground under them (no dark backs)
	NORMAL = normalize(transpose(mat3(MODEL_MATRIX)) * vec3(0.0, 1.0, 0.0) + NORMAL * 0.25);
}

void fragment() {
	vec4 t = texture(grass_tex, UV);
	vec3 col = v_col * t.rgb * 1.4;
	ALBEDO = col;
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.25;
	ROUGHNESS = 0.8;
	SPECULAR = 0.3;
	BACKLIGHT = col * 0.22;
	AO = mix(0.45, 1.0, COLOR.r);
	AO_LIGHT_AFFECT = 0.5;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
