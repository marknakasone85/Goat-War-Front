// Every building surface, drawn procedurally from UV in metres (vertical faces: UV.y = height).
// kind: 0 plaster, 1 brick, 2 wood planks, 3 roof tiles, 4 corrugated metal, 5 concrete, 6 adobe, 7 painted metal,
//       8 glass, 9 stone, 10 sandbags, 11 snow, 12 helipad (concrete + markings), 13 rusty steel, 14 log wall,
//       15 camo-painted canvas/wood
// Weathering: grime at the foot of walls, rain streaks down them, wear.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D noise_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform int kind = 0;
uniform vec3 color_a : source_color = vec3(0.8, 0.78, 0.72);
uniform vec3 color_b : source_color = vec3(0.6, 0.58, 0.52);
uniform float grime = 0.5;
uniform float wear = 0.4;
uniform bool swap_uv = false;     // turn the pattern 90 degrees (roller doors: horizontal ribs)

varying vec3 v_obj;
varying vec3 v_onrm;

void vertex() {
	v_obj = VERTEX;
	v_onrm = NORMAL;
}

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 uv = swap_uv ? UV.yx : UV;
	// how much of a metre one pixel covers: fine patterns fade out before they shimmer
	float fw = max(length(vec2(dFdx(uv.x), dFdy(uv.x))), length(vec2(dFdx(uv.y), dFdy(uv.y))));
	vec4 n1 = texture(noise_tex, uv / 3.7);
	vec4 n2 = texture(noise_tex, uv / 0.83 + 0.3);
	vec4 n3 = texture(noise_tex, uv / 11.0 + 0.6);
	vec3 col = color_a;
	float rough = 0.9;
	float metal = 0.0;
	float spec = 0.45;
	vec2 slope = (texture(normal_tex, uv / 1.3).rg - 0.5) * 0.25;
	float ao = 1.0;
	float streaks = 1.0;

	if (kind == 0) {            // plaster / stucco
		col = mix(color_a, color_b, smoothstep(0.3, 0.75, n1.r * 0.6 + n3.g * 0.4) * 0.6);
		col *= 0.92 + 0.12 * n2.g;
		float chip = smoothstep(0.74, 0.78, n3.r * 0.6 + n1.b * 0.4) * wear;
		col = mix(col, vec3(0.55, 0.36, 0.28) * (0.8 + 0.3 * n2.r), chip);
		slope += (texture(normal_tex, uv / 0.5).rg - 0.5) * 0.35;
	} else if (kind == 1) {     // brick
		float bh = 0.075;
		float bw = 0.24;
		float row = floor(uv.y / bh);
		float off = mod(row, 2.0) * 0.5;
		float bx = fract(uv.x / bw + off);
		float by = fract(uv.y / bh);
		float id = hash2(vec2(row, floor(uv.x / bw + off)));
		float aa = 1.0 - smoothstep(0.012, 0.04, fw);
		float mortar = max(1.0 - smoothstep(0.02, 0.06, bx), 1.0 - smoothstep(0.06, 0.16, by));
		vec3 brick = mix(color_a, color_b, mix(0.5, id, aa)) * (0.85 + 0.25 * n2.g);
		col = mix(brick, vec3(0.62, 0.6, 0.55) * (0.8 + 0.2 * n2.r), mix(0.18, mortar, aa));
		mortar *= aa;
		slope = vec2((smoothstep(0.0, 0.06, bx) - smoothstep(0.94, 1.0, bx)) * 0.0, (smoothstep(0.06, 0.16, by) - 0.5) * 0.0);
		slope += vec2(0.0, -mortar * 0.4) + (n2.gb - 0.5) * 0.3;
		ao = mix(1.0, 0.7, mortar);
	} else if (kind == 2) {     // vertical wooden planks
		float bw = 0.19;
		float board = floor(uv.x / bw);
		float bx = fract(uv.x / bw);
		float id = hash2(vec2(board, 3.1));
		float grain = texture(noise_tex, vec2(uv.x * 2.5, uv.y * 0.12) + id).g;
		col = mix(color_a, color_b, id * 0.6 + grain * 0.4);
		col = mix(col, vec3(0.5, 0.5, 0.48) * (0.8 + 0.3 * grain), wear * smoothstep(0.3, 0.8, n3.r));
		float gap = (1.0 - smoothstep(0.0, 0.05, bx) * smoothstep(1.0, 0.96, bx)) * (1.0 - smoothstep(0.03, 0.09, fw));
		col *= mix(1.0, 0.35, gap);
		slope = vec2((grain - 0.5) * 0.6 + (bx < 0.5 ? 0.3 : -0.3) * gap, 0.0);
		ao = mix(1.0, 0.6, gap);
	} else if (kind == 3) {     // roof tiles (rows run across UV.y)
		float rh = 0.26;
		float tw = 0.22;
		float row = floor(uv.y / rh);
		float by = fract(uv.y / rh);
		float off = mod(row, 2.0) * 0.5;
		float bx = fract(uv.x / tw + off);
		float id = hash2(vec2(row, floor(uv.x / tw + off)));
		float aa = 1.0 - smoothstep(0.04, 0.12, fw);
		col = mix(color_a, color_b, mix(0.35, id * 0.7, aa) + n1.r * 0.3) * mix(0.92, 0.75 + 0.35 * by, aa);
		float lichen = smoothstep(0.62, 0.72, n2.g * 0.5 + n1.b * 0.5) * wear;
		col = mix(col, vec3(0.45, 0.47, 0.3), lichen * 0.6);
		slope = vec2(sin(bx * 6.2832) * 0.35, (by - 0.5) * 0.9) * aa;
		ao = mix(1.0, mix(0.6, 1.0, by), aa);
		rough = 0.75;
	} else if (kind == 4) {     // corrugated metal (ridges run along UV.y)
		float ph = uv.x / 0.076 * 6.2832;
		float aa = 1.0 - smoothstep(0.015, 0.045, fw);
		slope = vec2(cos(ph) * 0.65 * aa, 0.0);
		// rust runs down the ribs in streaks from the top edge and from fixings, heavier low down
		float runs = texture(noise_tex, vec2(uv.x / 1.3, uv.y / 30.0) + 0.27).g;
		float rust = smoothstep(0.6, 0.85, runs * 0.75 + n3.r * 0.25) * wear * (0.6 + 0.4 * n1.b);
		col = mix(color_a, color_b, smoothstep(0.3, 0.7, n3.g) * 0.6) * (0.9 + 0.12 * n2.g);
		col = mix(col, vec3(0.42, 0.22, 0.11) * (0.7 + 0.5 * n2.r), rust);
		metal = mix(0.3, 0.05, rust);
		rough = mix(0.58, 0.88, rust);
		ao = 0.85 + 0.15 * sin(ph) * aa;
	} else if (kind == 5) {     // concrete
		col = color_a * (0.85 + 0.2 * n1.r + 0.08 * n2.g);
		col = mix(col, color_b, smoothstep(0.55, 0.8, n3.g) * 0.5);
		float form = 1.0 - smoothstep(0.0, 0.025, abs(fract(uv.y / 1.2) - 0.5) - 0.475);
		col *= 1.0 - form * 0.1;
		float pits = 1.0 - smoothstep(0.0, 0.12, n2.b);
		col *= 1.0 - pits * 0.25;
		slope += (texture(normal_tex, uv / 0.6).rg - 0.5) * 0.5;
		rough = 0.92;
	} else if (kind == 6) {     // adobe
		col = mix(color_a, color_b, smoothstep(0.3, 0.75, n1.r * 0.5 + n3.r * 0.5));
		col *= 0.9 + 0.15 * n2.g;
		float crack = 1.0 - smoothstep(0.0, 0.03, texture(noise_tex, uv / 2.2).a);
		col *= 1.0 - crack * 0.35 * wear;
		slope += (texture(normal_tex, uv / 0.9).rg - 0.5) * 0.6;
		rough = 0.97;
	} else if (kind == 7) {     // painted metal
		col = color_a * (0.92 + 0.1 * n1.r);
		float scratch = smoothstep(0.7, 0.75, texture(noise_tex, vec2(uv.x * 4.0, uv.y * 0.6)).g) * wear;
		col = mix(col, color_b, scratch);
		float rust = smoothstep(0.7, 0.85, n3.r * 0.6 + n2.b * 0.4) * wear;
		col = mix(col, vec3(0.4, 0.22, 0.12), rust);
		metal = 0.3;
		rough = mix(0.45, 0.8, rust);
	} else if (kind == 8) {     // glass
		col = vec3(0.03, 0.035, 0.04) + n1.r * 0.02;
		rough = 0.06 + 0.1 * smoothstep(0.6, 0.8, n2.g);
		spec = 0.5;
		slope = vec2(0.0);
		streaks = 0.0;
	} else if (kind == 9) {     // stone masonry
		vec4 c = texture(noise_tex, uv / 2.6);
		float joint = 1.0 - smoothstep(0.0, 0.06, c.a);
		float id = c.b;
		col = mix(color_a, color_b, id * 0.6 + n2.g * 0.4) * (0.85 + 0.25 * n1.r);
		col = mix(col, col * 0.5, joint);
		slope = (texture(normal_tex, uv / 2.6).ba - 0.5) * 1.2;
		ao = mix(1.0, 0.55, joint);
	} else if (kind == 10) {    // sandbags (burlap)
		float weave = sin(uv.x * 420.0) * sin(uv.y * 420.0) * 0.5 + 0.5;
		col = color_a * (0.85 + 0.15 * weave) * (0.85 + 0.25 * n2.g);
		col = mix(col, color_b, smoothstep(0.5, 0.8, n1.r) * 0.5);
		slope = vec2(weave - 0.5) * 0.15 + (n2.rg - 0.5) * 0.3;
		rough = 1.0;
		streaks = 0.0;
	} else if (kind == 11) {    // snow
		col = color_a * (0.94 + 0.06 * n1.r);
		slope = (texture(normal_tex, uv / 3.0).rg - 0.5) * 0.25;
		rough = 0.7;
		streaks = 0.0;
	} else if (kind == 12) {    // helipad: concrete with an H in a circle (UV = metres from the centre)
		col = color_a * (0.85 + 0.2 * n1.r + 0.08 * n2.g);
		float r = length(uv);
		float ring = step(6.3, r) * step(r, 6.8);
		vec2 a = abs(uv);
		float h = (step(a.x, 2.6) * step(1.8, a.x) * step(a.y, 3.6)) + step(a.x, 1.8) * step(a.y, 0.42);
		float edge = step(7.6, max(a.x, a.y)) * step(max(a.x, a.y), 7.85);
		float paint = clamp(ring + h, 0.0, 1.0) * smoothstep(0.25, 0.5, n2.g + 0.25);
		col = mix(col, vec3(0.86, 0.86, 0.82), paint * 0.9);
		col = mix(col, vec3(0.85, 0.66, 0.12), edge * smoothstep(0.2, 0.5, n2.r + 0.2));
		float tyre = smoothstep(0.6, 0.75, texture(noise_tex, uv / 4.0).g) * 0.3;
		col *= 1.0 - tyre;
		rough = mix(0.9, 0.7, paint);
		streaks = 0.0;
	} else if (kind == 13) {    // rusty steel
		col = mix(color_a, color_b, smoothstep(0.3, 0.7, n2.r * 0.6 + n1.g * 0.4));
		col *= 0.85 + 0.25 * n2.g;
		metal = 0.5;
		rough = 0.75;
		slope += (n2.gb - 0.5) * 0.4;
	} else if (kind == 14) {    // log wall (logs run along UV.x)
		float lh = 0.28;
		float ly = fract(uv.y / lh);
		float id = hash2(vec2(floor(uv.y / lh), 7.0));
		float grain = texture(noise_tex, vec2(uv.x * 0.15, uv.y * 3.0) + id).g;
		col = mix(color_a, color_b, id * 0.5 + grain * 0.5);
		float round_ = sin(ly * 3.14159);
		col *= 0.55 + 0.45 * round_;
		slope = vec2(0.0, cos(ly * 3.14159) * 0.9) + vec2((grain - 0.5) * 0.4, 0.0);
		ao = 0.6 + 0.4 * round_;
	} else if (kind == 15) {    // camo paint
		float a = smoothstep(0.45, 0.5, texture(noise_tex, uv / 4.0).r);
		float b = smoothstep(0.55, 0.6, texture(noise_tex, uv / 3.0 + 0.5).g);
		col = mix(mix(color_a, color_b, a), color_a * 0.55, b);
		rough = 0.85;
	}

	// weathering: rain streaks down vertical faces, grime at the foot
	float vertical = 1.0 - abs(v_onrm.y);
	float rain = texture(noise_tex, vec2(uv.x / 1.7, uv.y / 18.0) + 0.21).g;
	col *= mix(1.0, 0.8 + 0.3 * rain, grime * vertical * streaks);
	float foot = 1.0 - smoothstep(0.0, 0.8 + n1.r * 0.8, v_obj.y);
	col = mix(col, col * vec3(0.62, 0.56, 0.48), foot * grime * vertical);

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	NORMAL_MAP = normalize(vec3(-slope, 1.0)) * 0.5 + 0.5;
	AO = ao;
	AO_LIGHT_AFFECT = 0.3;
}
