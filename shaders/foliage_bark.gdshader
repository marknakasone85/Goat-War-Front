// Tree trunks and branches. UV.x runs round the trunk (whole repeats, so no seam), UV.y is metres along it.
// Styles: 0 furrowed (oak), 1 birch (white with dark marks), 2 pine (plates, orange high up), 3 palm (leaf-scar rings),
// 4 smooth (tropical, pale), 5 dead (bleached, cracked). Same wind sway as the leaves (UV2.x).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 bark_a : source_color = vec3(0.36, 0.30, 0.24);
uniform vec3 bark_b : source_color = vec3(0.18, 0.14, 0.11);
uniform int style = 0;
uniform float moss = 0.0;
uniform vec3 moss_color : source_color = vec3(0.26, 0.32, 0.12);
uniform float snow = 0.0;
uniform vec3 snow_color : source_color = vec3(0.92, 0.94, 0.98);
uniform float wind = 1.0;

varying vec3 v_inst;
varying vec3 v_wnrm;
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
	vec3 wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 off = wind_offset(inst, UV2.x, 0.0, wpos, TIME);
	VERTEX += (transpose(mat3(MODEL_MATRIX)) * off) / dot(MODEL_MATRIX[0].xyz, MODEL_MATRIX[0].xyz);
	v_wpos = wpos + off;
	v_wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

void fragment() {
	vec2 uv = UV;
	vec3 col;
	vec2 slope = vec2(0.0);
	float rough = 0.9;
	if (style == 1) {
		// birch: chalky white, dark lenticels across the trunk, dark rough base
		float n = texture(noise_tex, vec2(uv.x * 0.5, uv.y * 0.9)).g;
		float marks = smoothstep(0.62, 0.7, texture(noise_tex, vec2(uv.x * 1.3, uv.y * 4.0)).r);
		float bands = smoothstep(0.7, 0.78, texture(noise_tex, vec2(uv.x * 0.25, uv.y * 2.5) + 0.3).g);
		col = mix(bark_a, bark_a * 0.85, n);
		col = mix(col, bark_b, max(marks * 0.85, bands * 0.6));
		col = mix(bark_b * 1.3, col, smoothstep(0.6, 2.2, uv.y + n));
		slope = (texture(normal_tex, vec2(uv.x * 0.6, uv.y * 2.0)).rg - 0.5) * 0.8;
		rough = 0.8;
	} else if (style == 3) {
		// palm: grey trunk with rings of old leaf scars
		float n = texture(noise_tex, vec2(uv.x * 0.7, uv.y * 0.6)).g;
		float ring = fract(uv.y * 2.6 + n * 0.25);
		float scar = smoothstep(0.0, 0.18, ring) * (1.0 - smoothstep(0.75, 1.0, ring));
		col = mix(bark_b, bark_a, (0.55 + 0.45 * scar) * (0.85 + 0.3 * n));
		slope = vec2(0.0, (smoothstep(0.7, 1.0, ring) - smoothstep(0.0, 0.2, ring)) * 0.9);
		slope += (texture(normal_tex, vec2(uv.x * 1.2, uv.y * 3.0)).rg - 0.5) * 0.6;
	} else {
		// furrowed / plated / smooth / dead: noise stretched along the trunk
		float stretch = style == 2 ? 0.45 : (style == 4 ? 0.12 : 0.22);
		vec4 n = texture(noise_tex, vec2(uv.x * 1.0, uv.y * stretch));
		vec4 n2 = texture(noise_tex, vec2(uv.x * 2.3, uv.y * stretch * 2.1) + 0.37);
		float ridge = smoothstep(0.3, 0.7, n.g * 0.6 + n2.g * 0.4);
		if (style == 2) {
			// pine: flaky plates separated by dark cracks, orange bark high up
			float plates = smoothstep(0.0, 0.12, n.a);
			col = mix(bark_b, bark_a, plates * (0.7 + 0.3 * n2.r));
			col = mix(col, vec3(0.55, 0.36, 0.24), smoothstep(8.0, 14.0, uv.y + n.r * 3.0) * 0.55);
			slope = (texture(normal_tex, vec2(uv.x, uv.y * stretch)).ba - 0.5) * 1.6;
		} else if (style == 4) {
			col = mix(bark_b, bark_a, 0.55 + 0.45 * ridge);
			col *= 0.9 + 0.2 * n2.r;
			slope = (texture(normal_tex, vec2(uv.x, uv.y * stretch)).rg - 0.5) * 0.5;
			rough = 0.75;
		} else if (style == 5) {
			col = mix(bark_b, bark_a, ridge);
			col = mix(col, bark_b * 0.6, (1.0 - smoothstep(0.0, 0.06, n.a)) * 0.7);
			slope = (texture(normal_tex, vec2(uv.x, uv.y * stretch)).ba - 0.5) * 1.4;
			rough = 0.85;
		} else {
			// furrowed: deep vertical grooves between corky ridges
			float furrow = smoothstep(0.35, 0.65, texture(noise_tex, vec2(uv.x * 3.0, uv.y * 0.05) + 0.11).g);
			col = mix(bark_b, bark_a, ridge * 0.5 + furrow * 0.5);
			col *= 0.85 + 0.3 * n2.r;
			float fx = texture(noise_tex, vec2(uv.x * 3.0 + 0.01, uv.y * 0.05) + 0.11).g - texture(noise_tex, vec2(uv.x * 3.0 - 0.01, uv.y * 0.05) + 0.11).g;
			slope = vec2(fx * 30.0, 0.0) + (texture(normal_tex, vec2(uv.x * 2.0, uv.y * 0.3)).rg - 0.5) * 0.7;
		}
	}
	vec3 wn = normalize(v_wnrm);
	// moss on the shady side and near the ground, snow on what faces up
	if (moss > 0.0) {
		float m = smoothstep(0.35, 0.75, texture(noise_tex, vec2(uv.x * 0.8, uv.y * 0.08) + 0.5).r) * moss;
		m *= 0.4 + 0.6 * (1.0 - smoothstep(0.5, 3.0, uv.y));
		col = mix(col, moss_color * (0.8 + 0.4 * texture(noise_tex, uv * 3.0).g), clamp(m, 0.0, 0.6));
	}
	float s = 0.0;
	if (snow > 0.0) {
		s = snow * smoothstep(0.1, 0.5, wn.y + (texture(noise_tex, v_wpos.xz / 2.0).g - 0.5) * 0.4);
		col = mix(col, snow_color, s);
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	vec3 nm = normalize(vec3(-slope.x, -slope.y, 1.0));
	NORMAL_MAP = nm * 0.5 + 0.5;
	NORMAL_MAP_DEPTH = 1.0 - s;
	AO = mix(0.6, 1.0, smoothstep(0.0, 1.5, uv.y));
	AO_LIGHT_AFFECT = 0.2;
}
