// Boulders scattered on the map: world-space triplanar stone (the same noise as the ground's cliffs),
// lichen and moss on top, snow on top in cold biomes, dusty and darker where they sit in the ground.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 rock_color : source_color = vec3(0.50, 0.48, 0.45);
uniform vec3 rock_color2 : source_color = vec3(0.36, 0.34, 0.31);
uniform vec3 moss_color : source_color = vec3(0.26, 0.32, 0.12);
uniform vec3 dirt_color : source_color = vec3(0.43, 0.34, 0.25);
uniform vec3 snow_color : source_color = vec3(0.92, 0.94, 0.97);
uniform float moss = 0.4;
uniform float snow = 0.0;
uniform float strata = 0.2;

varying vec3 v_wpos;
varying vec3 v_wnrm;
varying float v_h;
varying vec3 v_inst;

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	v_inst = MODEL_MATRIX[3].xyz;
	v_h = v_wpos.y - v_inst.y;
}

vec2 slope_of(vec2 t) {
	return (t - 0.5) * 2.0;
}

void fragment() {
	vec3 N = normalize(v_wnrm);
	vec3 wp = v_wpos;
	vec3 bw = pow(abs(N), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z);
	vec3 p = wp / 3.1;
	vec4 a = texture(noise_map, p.zy) * bw.x + texture(noise_map, p.xz + 0.5) * bw.y + texture(noise_map, p.xy + 0.25) * bw.z;
	vec3 p2 = wp / 0.9;
	vec4 b = texture(noise_map, p2.zy + 0.4) * bw.x + texture(noise_map, p2.xz + 0.1) * bw.y + texture(noise_map, p2.xy + 0.8) * bw.z;
	float h = fract(sin(dot(v_inst.xz, vec2(12.9898, 78.233))) * 43758.5453);
	vec3 col = mix(rock_color2, rock_color, smoothstep(0.2, 0.8, a.r * 0.6 + b.g * 0.25 + h * 0.3));
	col *= 1.0 - strata * 0.25 * (sin(wp.y * 3.0 + a.r * 5.0) * 0.5 + 0.5);
	col *= mix(0.65, 1.0, smoothstep(0.0, 0.06, a.a));
	col *= 0.85 + 0.3 * b.r;
	// lichen speckles and moss on top
	float lichen = smoothstep(0.62, 0.7, b.g * 0.6 + a.b * 0.4) * 0.35;
	col = mix(col, vec3(0.62, 0.62, 0.52), lichen * (1.0 - snow));
	float top = smoothstep(0.25, 0.85, N.y + (b.b - 0.5) * 0.5);
	col = mix(col, moss_color * (0.8 + 0.4 * b.r), top * moss * 0.85);
	// sitting in the ground: dusty foot
	float foot = 1.0 - smoothstep(0.0, 0.45, v_h + (a.g - 0.5) * 0.3);
	col = mix(col, dirt_color * 0.8, foot * 0.7);
	// normal detail (whiteout triplanar)
	vec2 tx = slope_of(texture(normal_map, p.zy).ba) + slope_of(texture(normal_map, p2.zy + 0.4).ba) * 0.5;
	vec2 ty = slope_of(texture(normal_map, p.xz + 0.5).ba) + slope_of(texture(normal_map, p2.xz + 0.1).ba) * 0.5;
	vec2 tz = slope_of(texture(normal_map, p.xy + 0.25).ba) + slope_of(texture(normal_map, p2.xy + 0.8).ba) * 0.5;
	float rs = 0.8;
	vec3 nx = vec3(N.x, N.y - tx.y * rs, N.z - tx.x * rs);
	vec3 ny = vec3(N.x - ty.x * rs, N.y, N.z - ty.y * rs);
	vec3 nz = vec3(N.x - tz.x * rs, N.y - tz.y * rs, N.z);
	vec3 n2 = normalize(nx * bw.x + ny * bw.y + nz * bw.z);
	float s = 0.0;
	if (snow > 0.0) {
		s = snow * smoothstep(0.35, 0.65, N.y + (b.g - 0.5) * 0.3);
		col = mix(col, snow_color, s);
		n2 = normalize(mix(n2, N, s));
	}
	ALBEDO = col;
	ROUGHNESS = mix(0.78 + 0.15 * b.r, 0.7, s);
	SPECULAR = 0.42;
	AO = mix(0.6, 1.0, smoothstep(0.0, 0.08, a.a)) * mix(0.7, 1.0, smoothstep(0.0, 0.4, v_h));
	AO_LIGHT_AFFECT = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(n2, 0.0)).xyz);
}
