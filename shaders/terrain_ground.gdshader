// The battlefield ground: grass, dirt, mud with puddles, dirt roads, sand and gravel, forest floor,
// rock on steep slopes (triplanar) and snow, blended from the splat map + slope + height.
// Everything is procedural: two small noise textures made in look.gd at many scales and rotations.
// World-space everything: the splat's UV is (x / map_size + 0.5, z / map_size + 0.5).
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// R = mud / wet ground, G = dirt road / tracks, B = sand / gravel, A = forest floor
uniform sampler2D splat_map : filter_linear, repeat_disable;
// R = fbm, G = fine fbm, B = cellular distance (stones), A = cellular edges (cracks)
uniform sampler2D noise_map : filter_linear_mipmap_anisotropic, repeat_enable;
// RG = ground detail slope, BA = rock slope (0.5 = flat)
uniform sampler2D normal_map : filter_linear_mipmap_anisotropic, repeat_enable;

uniform float map_size = 2048.0;
uniform float water_level = 0.0;
uniform float base_sand = 0.0;       // 1: bare ground is sand (desert)
uniform float base_snow = 0.0;       // 1: snow lies everywhere flat enough (snow biome)
uniform float snow_line = 9000.0;    // peaks above this get snow
uniform float rock_slope = 0.74;     // normal.y below this turns to rock
uniform float dryness = 0.35;        // how much dry grass shows
uniform float dirt_patches = 0.25;   // bare earth showing through the grass
uniform float ripples = 0.0;         // wind ripples in the sand
uniform float moss = 0.0;            // moss on rocks and the forest floor
uniform float strata = 0.3;          // layered rock bands

uniform vec3 grass_lush : source_color = vec3(0.29, 0.38, 0.14);
uniform vec3 grass_dry : source_color = vec3(0.47, 0.46, 0.22);
uniform vec3 grass_dark : source_color = vec3(0.18, 0.27, 0.10);
uniform vec3 dirt_color : source_color = vec3(0.42, 0.33, 0.24);
uniform vec3 mud_color : source_color = vec3(0.24, 0.18, 0.12);
uniform vec3 road_color : source_color = vec3(0.50, 0.42, 0.32);
uniform vec3 sand_color : source_color = vec3(0.66, 0.58, 0.44);
uniform vec3 sand_color2 : source_color = vec3(0.60, 0.50, 0.38);
uniform vec3 gravel_color : source_color = vec3(0.52, 0.49, 0.45);
uniform vec3 forest_color : source_color = vec3(0.25, 0.20, 0.13);
uniform vec3 leaf_color : source_color = vec3(0.45, 0.30, 0.14);
uniform vec3 rock_color : source_color = vec3(0.46, 0.44, 0.41);
uniform vec3 rock_color2 : source_color = vec3(0.34, 0.32, 0.30);
uniform vec3 moss_color : source_color = vec3(0.25, 0.30, 0.12);
uniform vec3 snow_color : source_color = vec3(0.92, 0.94, 0.97);
uniform vec3 bed_color : source_color = vec3(0.30, 0.27, 0.22);

varying vec3 v_wpos;
varying vec3 v_wnrm;

const mat2 ROT1 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
const mat2 ROT2 = mat2(vec2(0.28, -0.96), vec2(0.96, 0.28));
const mat2 ROT3 = mat2(vec2(-0.5, 0.866), vec2(-0.866, -0.5));

void vertex() {
	v_wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

vec4 cubic_w(float v) {
	vec4 n = vec4(1.0, 2.0, 3.0, 4.0) - v;
	vec4 s = n * n * n;
	float x = s.x;
	float y = s.y - 4.0 * s.x;
	float z = s.z - 4.0 * s.y + 6.0 * s.x;
	float w = 6.0 - x - y - z;
	return vec4(x, y, z, w) * (1.0 / 6.0);
}

// Smooth (B-spline) sampling: 4 m splat pixels never show as blocks or diamonds.
vec4 bicubic(sampler2D s, vec2 uv) {
	vec2 size = vec2(textureSize(s, 0));
	vec2 inv = 1.0 / size;
	uv = uv * size - 0.5;
	vec2 f = fract(uv);
	uv -= f;
	vec4 xc = cubic_w(f.x);
	vec4 yc = cubic_w(f.y);
	vec4 c = uv.xxyy + vec2(-0.5, 1.5).xyxy;
	vec4 sm = vec4(xc.xz + xc.yw, yc.xz + yc.yw);
	vec4 off = (c + vec4(xc.yw, yc.yw) / sm) * inv.xxyy;
	vec4 s0 = texture(s, off.xz);
	vec4 s1 = texture(s, off.yz);
	vec4 s2 = texture(s, off.xw);
	vec4 s3 = texture(s, off.yw);
	float sx = sm.x / (sm.x + sm.y);
	float sy = sm.z / (sm.z + sm.w);
	return mix(mix(s3, s2, sx), mix(s1, s0, sx), sy);
}

// Height-aware blend: where w is half way, the layer with the higher "h" wins, so edges look natural.
float hblend(float w, float h, float spread, float edge) {
	float m = w + (h - 0.5) * spread;
	return smoothstep(0.5 - edge, 0.5 + edge, m);
}

vec2 slope_of(vec2 t) {
	return (t - 0.5) * 2.0;
}

void fragment() {
	vec3 wp = v_wpos;
	vec3 N = normalize(v_wnrm);
	vec2 xz = wp.xz;
	vec3 to_cam = CAMERA_POSITION_WORLD - wp;
	float dist = length(to_cam);
	float near = 1.0 - smoothstep(40.0, 220.0, dist);   // close-up detail fades out with distance

	// ------------------------------------------------ large-scale variation (never repeats visibly)
	vec4 mA = texture(noise_map, ROT1 * xz / 911.0 + vec2(0.13, 0.71));
	vec4 mB = texture(noise_map, ROT2 * xz / 233.0 + vec2(0.37, 0.05));
	vec4 mC = texture(noise_map, ROT3 * xz / 61.0 + vec2(0.71, 0.29));
	float macro = mA.r * 0.5 + mB.r * 0.33 + mC.r * 0.17;

	// ------------------------------------------------ the splat, warped a little so no edge is straight
	vec2 suv = xz / map_size + 0.5;
	suv += (vec2(mC.g, mB.g) - 0.5) * (6.0 / map_size);
	vec4 sp = clamp(bicubic(splat_map, suv), 0.0, 1.0);

	// ------------------------------------------------ detail noise at three scales
	vec4 d1 = texture(noise_map, xz / 5.3);
	vec4 d2 = texture(noise_map, ROT2 * xz / 1.37 + 0.5);
	vec4 d3 = texture(noise_map, ROT1 * xz / 19.0 + 0.3);
	vec2 g1 = slope_of(texture(normal_map, xz / 2.9).rg);
	vec2 g2 = slope_of(texture(normal_map, ROT3 * xz / 0.83).rg);
	g2 = ROT3 * g2;   // keep the slope in world axes after the rotated lookup (approximate)

	float height_above = wp.y - water_level;

	// ------------------------------------------------ grass
	float moist = 1.0 - smoothstep(0.5, 14.0, height_above);
	float dry = smoothstep(0.22, 0.85, macro + (dryness - 0.5) * 0.7 - moist * 0.3 + (1.0 - N.y) * 0.7);
	vec3 grass = mix(grass_lush, grass_dry, dry);
	// patches of darker, denser grass and of paler, thinner grass at several sizes
	float patch_a = smoothstep(0.38, 0.72, mB.g * 0.55 + mC.r * 0.45);
	grass = mix(grass, grass_dark, patch_a * 0.55);
	float patch_b = smoothstep(0.55, 0.8, mC.g * 0.6 + d3.g * 0.4);
	grass = mix(grass, mix(grass_dry, grass_lush, 0.35) * 1.06, patch_b * 0.4);
	grass = mix(grass, grass_dark, moist * 0.3);
	// fine mottling: dark gaps between the blades, sunlit tips
	float clump = d1.g * 0.5 + d2.g * 0.3 + d3.b * 0.2;
	grass *= 0.74 + 0.5 * clump;
	// dead thatch shows through in soft patches
	float thatch = smoothstep(0.55, 0.8, d1.r * 0.6 + d3.b * 0.4);
	grass = mix(grass, mix(grass_dry, dirt_color, 0.3) * (0.85 + 0.3 * d2.g), thatch * 0.3);
	vec3 albedo = grass;
	float rough = 0.93;
	float spec = 0.3;
	float ao = 0.82 + 0.18 * clump;
	float bump = 0.55;
	float h_here = clump;

	// bare earth patches in the grass
	vec3 dirt = dirt_color * (0.8 + 0.36 * d1.g) * (0.9 + 0.2 * mB.b);
	float stones = 1.0 - smoothstep(0.06, 0.24, d2.b);
	dirt = mix(dirt, gravel_color * (0.8 + 0.4 * d2.r), stones * 0.5);
	float dirt_h = d1.g * 0.6 + stones * 0.4;
	float bare = clamp((mC.r - 0.62 + dirt_patches * 0.35) * 3.5, 0.0, 1.0) * dirt_patches * 2.0;
	float w = hblend(bare, dirt_h, 0.8, 0.12);
	albedo = mix(albedo, dirt, w);
	rough = mix(rough, 0.9, w);
	bump = mix(bump, 0.8, w);

	// ------------------------------------------------ base sand (desert): dunes, ripples, darker hardpan
	vec3 sand = mix(sand_color, sand_color2, smoothstep(0.3, 0.75, macro));
	sand *= 0.9 + 0.16 * d1.r + 0.06 * d2.g;
	float sw = clamp(base_sand, 0.0, 1.0);
	if (sw > 0.0) {
		float hard = smoothstep(0.55, 0.7, mB.r * 0.6 + d3.r * 0.4) * (1.0 - smoothstep(0.85, 0.95, N.y) * 0.3);
		vec3 hardpan = mix(dirt, gravel_color, 0.35) * (0.85 + 0.25 * d1.g);
		vec3 desert = mix(sand, hardpan, hard * 0.8);
		// scrubby dry grass survives in hollows
		desert = mix(desert, grass, smoothstep(0.62, 0.8, mC.b * 0.5 + d3.g * 0.5) * 0.45);
		albedo = mix(albedo, desert, sw);
		rough = mix(rough, 0.95, sw);
		bump = mix(bump, 0.35 + hard * 0.5, sw);
		h_here = mix(h_here, d1.r, sw);
	}

	// ------------------------------------------------ forest floor (A): leaf litter, needles, moss
	float fw = hblend(sp.a, d1.r * 0.5 + d2.g * 0.5, 0.9, 0.1);
	if (fw > 0.001) {
		vec3 forest = forest_color * (0.7 + 0.5 * d1.g);
		float litter = smoothstep(0.5, 0.75, d2.g * 0.7 + d2.r * 0.3);
		vec3 leaves = leaf_color * (0.7 + 0.6 * d2.b);
		forest = mix(forest, leaves, litter * 0.7);
		float mossy = smoothstep(0.55, 0.75, mC.b * 0.5 + d3.g * 0.5) * (0.3 + moss);
		forest = mix(forest, moss_color * (0.8 + 0.4 * d1.r), clamp(mossy, 0.0, 0.85));
		forest = mix(forest, grass * 0.85, 0.5 * (1.0 - sp.a) + 0.15);
		albedo = mix(albedo, forest, fw);
		rough = mix(rough, 0.92, fw);
		bump = mix(bump, 0.9, fw);
		ao = mix(ao, 0.75 + 0.25 * litter, fw);
	}

	// ------------------------------------------------ sand and gravel (B): beaches, riverbeds
	float bw = hblend(sp.b, d1.r * 0.6 + d2.b * 0.4, 0.7, 0.1);
	if (bw > 0.001) {
		float gravelly = (1.0 - sw) * (1.0 - smoothstep(0.45, 0.75, macro)) * 0.8;
		vec3 pebbles = gravel_color * (0.65 + 0.55 * d1.r) * (0.75 + 0.4 * d2.r);
		float pebble_edge = smoothstep(0.0, 0.35, d2.b);
		vec3 gravel = mix(sand * 0.8, pebbles * (0.7 + 0.3 * pebble_edge), 0.85);
		vec3 shore = mix(sand, gravel, gravelly);
		albedo = mix(albedo, shore, bw);
		rough = mix(rough, mix(0.9, 0.8, gravelly), bw);
		bump = mix(bump, mix(0.4, 1.1, gravelly), bw);
		ao = mix(ao, mix(1.0, 0.7 + 0.3 * pebble_edge, gravelly), bw);
		h_here = mix(h_here, d1.r, bw);
	}

	// ------------------------------------------------ dirt roads and tracks (G)
	float rw = hblend(sp.g, d1.g * 0.5 + d2.b * 0.5, 0.55, 0.07);
	float rut_wet = 0.0;
	if (rw > 0.001) {
		// which way does the road run? across = the splat's gradient
		vec2 px = 1.0 / vec2(textureSize(splat_map, 0));
		float gx = texture(splat_map, suv + vec2(px.x, 0.0)).g - texture(splat_map, suv - vec2(px.x, 0.0)).g;
		float gz = texture(splat_map, suv + vec2(0.0, px.y)).g - texture(splat_map, suv - vec2(0.0, px.y)).g;
		vec2 across = vec2(gx, gz);
		float glen = length(across);
		across = glen > 0.001 ? across / glen : vec2(1.0, 0.0);
		if (across.x < 0.0) across = -across;
		vec2 along = vec2(-across.y, across.x);
		// long streaks along the road: wheel ruts and tyre grooves
		vec2 q = vec2(dot(xz, along) / 23.0, dot(xz, across) / 1.9);
		float streak = texture(noise_map, q).g;
		float streak2 = texture(noise_map, vec2(dot(xz, along) / 7.0, dot(xz, across) / 0.55) + 0.31).g;
		float rut = smoothstep(0.52, 0.68, streak) * smoothstep(0.25, 0.75, glen * 6.0 + 0.5);
		vec3 road = road_color * (0.8 + 0.35 * d1.g) * (0.92 + 0.16 * streak2);
		road = mix(road, gravel_color * (0.8 + 0.4 * d2.r), stones * 0.35);
		road = mix(road, mud_color * 1.1, rut * 0.45);
		rut_wet = rut * 0.6;
		// a little grass survives at the edges and down the middle of quiet tracks
		float edge_grass = (1.0 - smoothstep(0.35, 0.6, sp.g)) * smoothstep(0.45, 0.6, d2.g);
		road = mix(road, grass * 0.85, edge_grass * 0.6);
		albedo = mix(albedo, road, rw);
		rough = mix(rough, 0.86, rw);
		bump = mix(bump, 0.75, rw);
		g1 += (streak - 0.5) * across * 1.2 * rw;
		ao = mix(ao, 0.9, rw);
	}

	// ------------------------------------------------ mud (R): worn grass -> wet dirt -> dark glossy mud -> puddles
	float mh = d1.r * 0.45 + d3.r * 0.35 + d2.g * 0.2;
	float worn = hblend(clamp((sp.r - 0.12) * 2.2, 0.0, 1.0), mh, 0.9, 0.16);
	float mw = hblend(clamp((sp.r - 0.22) * 1.7, 0.0, 1.0), mh, 0.7, 0.1);
	float puddle = 0.0;
	float wet = rut_wet * rw;
	if (worn > 0.001) {
		vec3 trampled = mix(dirt * 0.85, albedo * 0.85, smoothstep(0.3, 0.7, d1.g * 0.5 + d2.g * 0.5) * (1.0 - worn * 0.6));
		albedo = mix(albedo, trampled, worn * (1.0 - rw * 0.5));
		rough = mix(rough, 0.8, worn);
		bump = mix(bump, 0.75, worn);
		wet = max(wet, worn * 0.3);
	}
	if (mw > 0.001) {
		vec3 mud = mud_color * (0.78 + 0.4 * d1.g) * (0.88 + 0.25 * d3.g);
		// churned: clods, tracks and wetter hollows
		float clods = smoothstep(0.45, 0.7, d2.g);
		mud = mix(mud * 0.78, mud * 1.18, clods);
		albedo = mix(albedo, mud, mw);
		rough = mix(rough, 0.55 - 0.15 * (1.0 - clods), mw);
		spec = mix(spec, 0.5, mw);
		bump = mix(bump, 0.75, mw);
		wet = max(wet, mw * 0.8);
		// standing water collects where it is muddiest and lowest
		// small puddles in the ruts and hollows (high-frequency noise: never big sheets)
		float hollow = (0.5 - d1.r) * 0.8 + (0.5 - d2.g) * 0.5 + (0.5 - d3.r) * 0.35;
		puddle = smoothstep(0.0, 0.03, sp.r - 0.97 + hollow * 1.1) * mw;
	}

	// ------------------------------------------------ under the water and the wet shore band
	if (height_above < 0.0) {
		float deep = smoothstep(0.0, 2.5, -height_above);
		vec3 bed = mix(bed_color, sand, 0.25 * sp.b) * (0.75 + 0.45 * d1.g);
		bed = mix(bed, gravel_color * (0.6 + 0.6 * d1.r), stones * 0.4 * (1.0 - sw));
		albedo = mix(albedo, bed, deep);
		wet = 1.0;
	}
	float shore = 1.0 - smoothstep(0.0, 1.1 + 0.6 * d3.g, height_above);
	wet = max(wet, shore * 0.9);

	// ------------------------------------------------ rock on steep slopes (triplanar, so cliffs don't stretch)
	float slope_noise = (mC.r - 0.5) * 0.12 + (d3.b - 0.5) * 0.06;
	float rock_w = 1.0 - smoothstep(rock_slope - 0.07, rock_slope + 0.05, N.y + slope_noise);
	if (rock_w > 0.001) {
		vec3 bw3 = pow(abs(N), vec3(4.0));
		bw3 /= (bw3.x + bw3.y + bw3.z);
		vec3 p = wp / 11.0;
		vec4 rx = texture(noise_map, p.zy);
		vec4 ry = texture(noise_map, p.xz + 0.5);
		vec4 rz = texture(noise_map, p.xy + 0.25);
		vec4 rn = rx * bw3.x + ry * bw3.y + rz * bw3.z;
		vec3 p2 = wp / 2.7;
		vec4 sx = texture(noise_map, p2.zy + 0.4);
		vec4 sy = texture(noise_map, p2.xz + 0.1);
		vec4 sz = texture(noise_map, p2.xy + 0.8);
		vec4 rn2 = sx * bw3.x + sy * bw3.y + sz * bw3.z;
		vec3 p3 = wp / 57.0;
		vec4 rn3 = texture(noise_map, p3.zy + 0.3) * bw3.x + texture(noise_map, p3.xz + 0.6) * bw3.y + texture(noise_map, p3.xy + 0.9) * bw3.z;
		// colour: big patches of lighter and darker stone, warm iron stains, dark gullies
		vec3 rock = mix(rock_color2, rock_color, smoothstep(0.2, 0.8, rn3.r * 0.45 + rn.r * 0.35 + rn2.g * 0.2));
		rock *= 0.8 + 0.4 * smoothstep(0.2, 0.8, mB.r);
		rock = mix(rock, rock * vec3(1.1, 0.96, 0.84), smoothstep(0.45, 0.75, mC.b * 0.6 + rn.g * 0.4) * 0.7);
		float band = sin(wp.y * 1.3 + rn.r * 5.0 + mB.r * 9.0) * 0.5 + 0.5;
		rock *= 1.0 - strata * 0.3 * band;
		// erosion: gullies and rain streaks running down the faces, at two sizes
		float wx = bw3.x / max(bw3.x + bw3.z, 1e-3);
		float streak = mix(texture(noise_map, vec2(wp.x / 5.0, wp.y / 400.0) + 0.17).g, texture(noise_map, vec2(wp.z / 5.0, wp.y / 400.0) + 0.43).g, wx);
		float gully = mix(texture(noise_map, vec2(wp.x / 23.0, wp.y / 1400.0) + 0.61).r, texture(noise_map, vec2(wp.z / 23.0, wp.y / 1400.0) + 0.29).r, wx);
		float steep = 1.0 - bw3.y;
		rock *= mix(1.0, 0.8 + 0.3 * streak, steep);
		rock *= mix(1.0, 0.66 + 0.55 * smoothstep(0.2, 0.8, gully), steep * 0.9);
		// lighter weathered ledges where the slope eases off, darker overhangs where it is steepest
		rock *= 0.8 + 0.35 * smoothstep(0.15, 0.65, N.y);
		// thin cracks and fine grain
		float crack = smoothstep(0.0, 0.05, rn.a);
		rock *= mix(0.72, 1.0, crack);
		rock *= 0.86 + 0.26 * rn2.r;
		// moss and lichen on the tops of rocks
		float up = smoothstep(0.35, 0.8, N.y + (rn2.b - 0.5) * 0.4);
		rock = mix(rock, moss_color * (0.8 + 0.3 * rn2.g), up * moss * 0.7);
		// triplanar detail normal (whiteout blend)
		vec2 tx = slope_of(texture(normal_map, p.zy).ba) + slope_of(texture(normal_map, p2.zy + 0.4).ba) * 0.5;
		vec2 ty = slope_of(texture(normal_map, p.xz + 0.5).ba) + slope_of(texture(normal_map, p2.xz + 0.1).ba) * 0.5;
		vec2 tz = slope_of(texture(normal_map, p.xy + 0.25).ba) + slope_of(texture(normal_map, p2.xy + 0.8).ba) * 0.5;
		float rs = 0.9;
		vec3 nx = vec3(N.x, N.y - tx.y * rs, N.z - tx.x * rs);
		vec3 ny = vec3(N.x - ty.x * rs, N.y, N.z - ty.y * rs);
		vec3 nz = vec3(N.x - tz.x * rs, N.y - tz.y * rs, N.z);
		vec3 rock_n = normalize(nx * bw3.x + ny * bw3.y + nz * bw3.z);
		float rwgt = rock_w * (1.0 - shore * 0.5);
		albedo = mix(albedo, rock, rwgt);
		rough = mix(rough, 0.76 + 0.16 * rn2.r, rwgt);
		spec = mix(spec, 0.45, rwgt);
		ao = mix(ao, mix(0.7, 1.0, crack), rwgt);
		N = normalize(mix(N, rock_n, rwgt));
		bump *= 1.0 - rwgt;
		puddle *= 1.0 - rwgt;
	}

	// ------------------------------------------------ the ground's own detail normal (world axes)
	vec2 slope = (g1 + g2 * 0.7 * (0.4 + 0.6 * near)) * bump;
	// wind ripples in sand
	if (ripples > 0.0) {
		float rip_w = max(sw * (1.0 - rock_w), bw * 0.5) * ripples;
		vec2 wdir = normalize(vec2(0.8, 0.35) + (vec2(mC.r, mB.g) - 0.5) * 0.8);
		float ph = dot(xz, wdir) * 6.2832 / 0.42 + d3.r * 14.0 + d1.r * 3.0;
		float rip = cos(ph) * (0.6 + 0.4 * d1.g);
		slope += wdir * rip * 0.35 * rip_w * (0.3 + 0.7 * near);
		albedo *= 1.0 + rip * 0.04 * rip_w;
	}
	vec3 T = normalize(vec3(1.0, 0.0, 0.0) - N * N.x);
	vec3 B = normalize(vec3(0.0, 0.0, 1.0) - N * N.z);
	N = normalize(N - (T * slope.x + B * slope.y) * 0.9);

	// ------------------------------------------------ snow: the snow biome, and high peaks elsewhere
	float peak = smoothstep(snow_line - 25.0, snow_line + 30.0, wp.y + (mA.r - 0.5) * 60.0);
	float snow_amt = max(base_snow * (1.0 - 0.7 * rw - 0.5 * mw), peak);
	float flat_lo = mix(0.62, 0.42, peak);
	float flat_enough = smoothstep(flat_lo, flat_lo + 0.2, N.y + (d3.r - 0.5) * 0.25 + (mC.g - 0.5) * 0.15);
	float snow_w = clamp(snow_amt * flat_enough, 0.0, 1.0);
	snow_w = hblend(snow_w, d1.r * 0.4 + d3.r * 0.6, 0.5, 0.08) * step(0.001, snow_w);
	snow_w *= 1.0 - smoothstep(0.0, -0.3, height_above) ;
	if (snow_w > 0.001) {
		vec3 snow = snow_color * (0.92 + 0.06 * d1.r + 0.04 * d3.g);
		// dirty, trodden snow on roads and in mud
		snow = mix(snow, snow * vec3(0.78, 0.74, 0.70), clamp(rw * 0.8 + mw * 0.6, 0.0, 1.0));
		albedo = mix(albedo, snow, snow_w);
		rough = mix(rough, 0.72 - 0.1 * d2.g, snow_w);
		spec = mix(spec, 0.5, snow_w);
		ao = mix(ao, 1.0, snow_w);
		wet *= 1.0 - snow_w;
		puddle *= 1.0 - snow_w;
		// soft drifts instead of sharp grit
		vec3 Ns = normalize(v_wnrm);
		vec2 drift = slope_of(texture(normal_map, ROT1 * xz / 13.0).rg) * 0.45 + g1 * 0.12;
		vec3 Ts = normalize(vec3(1.0, 0.0, 0.0) - Ns * Ns.x);
		vec3 Bs = normalize(vec3(0.0, 0.0, 1.0) - Ns * Ns.z);
		Ns = normalize(Ns - (Ts * drift.x + Bs * drift.y));
		N = normalize(mix(N, Ns, snow_w));
	}

	// ------------------------------------------------ wetness: darker, shinier
	wet = clamp(wet, 0.0, 1.0);
	albedo *= mix(1.0, 0.66, wet);
	rough = mix(rough, min(rough, 0.45), wet);
	spec = mix(spec, 0.5, wet);

	// ------------------------------------------------ puddles: still water that reflects the sky
	puddle = clamp(puddle, 0.0, 1.0);
	if (puddle > 0.001) {
		albedo = mix(albedo, albedo * 0.5 + vec3(0.03, 0.022, 0.012), puddle);
		rough = mix(rough, 0.07, puddle);
		spec = mix(spec, 0.35, puddle);
		vec3 flatN = normalize(vec3(g2.x * 0.06 + g1.x * 0.03, 1.0, g2.y * 0.06 + g1.y * 0.03));
		N = normalize(mix(N, flatN, smoothstep(0.0, 0.6, puddle)));
		ao = mix(ao, 1.0, puddle);
	}

	ALBEDO = clamp(albedo, 0.0, 1.0);
	ROUGHNESS = clamp(rough, 0.02, 1.0);
	SPECULAR = spec;
	AO = clamp(ao, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.15;
	NORMAL = normalize((VIEW_MATRIX * vec4(N, 0.0)).xyz);
}
