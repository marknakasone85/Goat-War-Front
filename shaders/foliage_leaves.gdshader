// Leaves, needles, palm fronds and bush foliage: alpha-scissor cards with a leaf texture made in code.
// Wind: the whole tree sways (UV2.x = how much, grows with height) and leaves flutter (UV2.y).
// The bark shader uses the same sway, so leaves never come off their branches.
// Vertex COLOR: r = ambient occlusion (inner leaves darker), g = per-card brightness, b = how much the card faces up (snow).
// Normals point out of the crown (soft, round lighting); light shines through leaves from behind (BACKLIGHT).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx, alpha_to_coverage;

uniform sampler2D leaf_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform vec3 tint_var : source_color = vec3(1.0, 0.92, 0.7);   // some trees lean this way (drier, yellower)
uniform float variation = 0.35;
uniform float translucency = 0.55;
uniform float snow = 0.0;
uniform vec3 snow_color : source_color = vec3(0.92, 0.94, 0.98);
uniform float wind = 1.0;
uniform float alpha_cut = 0.5;
uniform float leaf_roughness = 0.72;
uniform float leaf_specular = 0.32;
// distance LOD: far trees drop their inner cards (CUSTOM0.w = rank) and grow the rest (CUSTOM0.xyz = card centre)
uniform float lod_near = 30.0;
uniform float lod_far = 220.0;
uniform float lod_keep = 0.35;
uniform float lod_grow = 1.35;
uniform float shadow_keep = 0.5;
// far away the whole crown becomes one camera-facing card (CUSTOM0.w < 0 marks it)
uniform float imp_near = 210.0;
uniform float imp_far = 290.0;

varying vec3 v_inst;
varying vec3 v_wpos;

vec3 wind_offset(vec3 inst, float sway, float flutter, vec3 wpos, float t) {
	float ph = dot(inst.xz, vec2(0.137, 0.071));
	float gust = sin(t * 0.37 + inst.x * 0.011 + inst.z * 0.007) * 0.5 + 0.5;
	float s = sin(t * 1.15 + ph) * 0.55 + sin(t * 1.93 + ph * 1.7) * 0.25 + gust * 0.6;
	vec3 off = vec3(0.8, 0.0, 0.6) * s * sway * wind * 0.22;
	off += vec3(sin(t * 6.3 + wpos.x * 2.1 + ph), sin(t * 8.1 + wpos.y * 2.7) * 0.6, cos(t * 7.2 + wpos.z * 2.3))
		* flutter * wind * (0.025 + 0.03 * gust);
	return off;
}

void vertex() {
	vec3 inst = MODEL_MATRIX[3].xyz;
	v_inst = inst;
	bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;     // orthographic = the sun's shadow pass
	// how far away the tree LOOKS: looking through a sight brings it nearer (1.43 = no zoom, a 70 degree view), so a
	// tree seen at x10 has its leaves and isn't a flat card. (Same vertices either way; only a few more pixels.)
	float dist = distance(CAMERA_POSITION_WORLD, inst) / max(1.0, abs(PROJECTION_MATRIX[1][1]) / 1.43);
	if (CUSTOM0.w > 0.0) {
		float k;
		if (shadow_pass) {
			k = shadow_keep;
		} else {
			k = mix(1.0, lod_keep, smoothstep(lod_near, lod_far, dist));
			k *= 1.0 - smoothstep(imp_near, imp_far, dist);
		}
		vec3 c = CUSTOM0.xyz;
		if (CUSTOM0.w > k) {
			VERTEX = c;
		} else {
			VERTEX = c + (VERTEX - c) * mix(lod_grow, 1.0, clamp((k - lod_keep) / (1.0 - lod_keep), 0.0, 1.0));
		}
	} else if (CUSTOM0.w < 0.0) {
		// the impostor: turned to face the camera round the vertical axis, grown in with distance
		vec3 c = CUSTOM0.xyz;
		float g = shadow_pass ? 0.0 : smoothstep(imp_near, imp_far, dist);
		vec3 cam_local = transpose(mat3(MODEL_MATRIX)) * (CAMERA_POSITION_WORLD - inst);
		vec2 f = normalize(cam_local.xz + vec2(1e-4));
		vec3 off = VERTEX - c;
		vec3 r = vec3(f.y, 0.0, -f.x);
		VERTEX = c + (r * off.x + vec3(0.0, off.y, 0.0)) * g;
		NORMAL = normalize(vec3(f.x * 0.35, 1.0, f.y * 0.35));
	}
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 off = wind_offset(inst, UV2.x, UV2.y, wpos, TIME);
	VERTEX += (transpose(mat3(MODEL_MATRIX)) * off) / dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz);
	v_wpos = wpos + off;
}

void fragment() {
	vec4 t = texture(leaf_tex, UV);
	float h = fract(sin(dot(v_inst.xz, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = t.rgb * tint;
	col = mix(col, col * tint_var, clamp(h * variation * 1.6, 0.0, 1.0));
	col *= 0.82 + 0.36 * COLOR.g;
	float ao = mix(0.35, 1.0, COLOR.r);
	float s = 0.0;
	if (snow > 0.0) {
		float n = texture(noise_tex, v_wpos.xz / 1.6).g * 0.6 + texture(noise_tex, v_wpos.xz / 5.3).r * 0.4;
		// snow lies on the tops of branches: only where the card faces up, and only seen from above
		vec3 nv = FRONT_FACING ? NORMAL : -NORMAL;
		float from_above = smoothstep(-0.05, 0.25, dot(VIEW, nv));
		s = snow * 0.9 * smoothstep(0.55, 0.85, COLOR.b + (n - 0.5) * 1.3) * smoothstep(0.25, 0.6, COLOR.r + 0.2) * mix(0.08, 1.0, from_above);
		col = mix(col, snow_color, s);
		ao = mix(ao, 1.0, s * 0.6);
	}
	ALBEDO = col * mix(0.75, 1.0, ao);
	ALPHA = t.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_cut;
	ALPHA_ANTIALIASING_EDGE = 0.25;
	ROUGHNESS = mix(leaf_roughness, 0.8, s);
	SPECULAR = leaf_specular;
	BACKLIGHT = col * translucency * (1.0 - s) * ao;
	AO = ao;
	AO_LIGHT_AFFECT = 0.35;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
}
