// Rivers, lakes and the sea: one flat plane at the water level.
// Moving normal-mapped waves (four layers), Fresnel sky reflection and sun glints from the PBR specular,
// light absorbed with depth (clear in the shallows, dark when deep), refraction of the ground below,
// soft shoreline foam where the water meets the ground, and ice floes for frozen lakes.
shader_type spatial;
render_mode blend_mix, depth_draw_always, cull_back, diffuse_burley, specular_schlick_ggx;

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
// RG = small ripples' slope, BA = bigger waves' slope (0.5 = flat)
uniform sampler2D wave_tex : filter_linear_mipmap_anisotropic, repeat_enable;
// R = fbm, G = fine fbm, B = cellular, A = cellular edges
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

uniform vec3 deep_color : source_color = vec3(0.04, 0.12, 0.14);   // the water's own colour where it is deep
uniform vec3 absorption = vec3(0.45, 0.12, 0.09);                   // light lost per metre (red goes first)
uniform float murk = 0.0;                                            // 0 clear .. 1 muddy (extra brown haze)
uniform vec3 murk_color : source_color = vec3(0.32, 0.25, 0.15);
uniform vec3 foam_color : source_color = vec3(0.9, 0.92, 0.92);
uniform float foam_amount = 1.0;
uniform float ripple_strength = 0.35;
uniform float wave_strength = 0.25;
uniform float wave_speed = 1.0;
uniform vec2 wind_dir = vec2(0.8, 0.6);
uniform float refraction = 0.04;
uniform float ice = 0.0;                                             // frozen-lake floes along the shore
uniform vec3 ice_color : source_color = vec3(0.78, 0.84, 0.88);

const mat2 ROT1 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
const mat2 ROT2 = mat2(vec2(0.28, -0.96), vec2(0.96, 0.28));

vec2 slope_of(vec2 t) {
	return (t - 0.5) * 2.0;
}

vec3 view_pos(vec2 uv, float raw, mat4 inv_proj) {
	vec4 p = inv_proj * vec4(uv * 2.0 - 1.0, raw, 1.0);
	return p.xyz / p.w;
}

void fragment() {
	vec3 wp = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 xz = wp.xz;
	float dist = length(VERTEX);
	float t = TIME * wave_speed;
	vec2 wd = normalize(wind_dir);
	vec2 wside = vec2(-wd.y, wd.x);
	float far = smoothstep(25.0, 600.0, dist);

	// ------------------------------------------------ waves: four layers drifting with the wind
	vec2 s1 = slope_of(texture(wave_tex, xz / 6.1 + wd * t * 0.045).rg);
	vec2 s2 = slope_of(texture(wave_tex, ROT2 * xz / 2.3 + wside * t * 0.07 + 0.3).rg);
	vec2 s3 = slope_of(texture(wave_tex, xz / 27.0 + wd * t * 0.016).ba);
	vec2 s4 = slope_of(texture(wave_tex, ROT1 * xz / 89.0 - wside * t * 0.005 + 0.6).ba);
	// gusts: patches where the wind ruffles the water more ("cat's paws")
	float gust = texture(noise_tex, ROT1 * xz / 370.0 + wd * t * 0.0025).r;
	gust = smoothstep(0.25, 0.8, gust);
	float ripple = ripple_strength * mix(0.35, 1.35, gust);
	vec2 slope = (s1 * 0.65 + s2 * 0.35 * (1.0 - far)) * ripple + (s3 * 0.6 + s4 * 0.55) * wave_strength;
	slope = mix(slope, s3 * 0.5 * wave_strength + s4 * 0.6 * wave_strength + s1 * 0.25 * ripple, far);

	// ------------------------------------------------ what lies below: depth of water along the view ray
	float raw = max(texture(depth_tex, SCREEN_UV).r, 1e-6);   // nothing behind (open sea past the map): very deep
	vec3 bpos = view_pos(SCREEN_UV, raw, INV_PROJECTION_MATRIX);
	vec3 bworld = (INV_VIEW_MATRIX * vec4(bpos, 1.0)).xyz;
	float vdepth = max(wp.y - bworld.y, 0.0);           // vertical depth to the ground below
	float edge = smoothstep(0.0, 0.25, vdepth);         // calm, flat right at the waterline
	slope *= mix(0.15, 1.0, edge);

	vec3 nW = normalize(vec3(-slope.x, 1.0, -slope.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(nW, 0.0)).xyz);

	// ------------------------------------------------ refraction: look through the water, bent by the waves
	vec2 off = slope * refraction * clamp(vdepth * 0.6, 0.0, 1.0) / (1.0 + dist * 0.04);
	vec2 ruv = clamp(SCREEN_UV + off, vec2(0.001), vec2(0.999));
	float raw2 = max(texture(depth_tex, ruv).r, 1e-6);
	vec3 b2 = view_pos(ruv, raw2, INV_PROJECTION_MATRIX);
	if (b2.z > VERTEX.z) {          // that point is in front of the water: don't bend
		ruv = SCREEN_UV;
		b2 = bpos;
	}
	float thick = length(b2 - VERTEX);
	vec3 b2w = (INV_VIEW_MATRIX * vec4(b2, 1.0)).xyz;
	float vdepth2 = max(wp.y - b2w.y, 0.0);
	vec3 behind = textureLod(screen_tex, ruv, 0.0).rgb;

	// light goes down to the bed and back up to the eye
	float path = thick + vdepth2;
	vec3 trans = exp(-absorption * path);
	float murk_t = exp(-murk * 1.6 * path);
	trans *= murk_t;
	float avg_t = dot(trans, vec3(0.3333));

	vec3 V = normalize(-VERTEX);
	float NdotV = clamp(dot(normalize(NORMAL), V), 0.0, 1.0);
	float fres = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);

	vec3 body = mix(deep_color, murk_color, clamp(murk * (1.0 - murk_t) * 1.2, 0.0, 1.0));
	vec3 albedo = body * (1.0 - avg_t);
	vec3 emission = behind * trans;
	float rough = mix(0.035, 0.11, far) + 0.04 * (1.0 - gust) * (1.0 - far);
	float spec = 0.36 * mix(0.2, 1.0, edge);

	// ------------------------------------------------ foam where the water meets the shore
	float shore = 1.0 - smoothstep(0.0, 0.7 + 0.5 * gust, vdepth);
	if (foam_amount > 0.0 && shore > 0.0) {
		vec4 fn = texture(noise_tex, xz / 3.1 + wd * t * 0.03);
		vec4 fn2 = texture(noise_tex, ROT2 * xz / 1.1 - wd * t * 0.05);
		float pulse = sin(t * 1.1 - vdepth * 7.0 + fn.r * 6.0) * 0.5 + 0.5;
		float bubbles = smoothstep(0.0, 0.45, fn2.b) * smoothstep(0.25, 0.65, fn.r * 0.6 + fn2.g * 0.4);
		float f = bubbles * (0.5 + 0.5 * pulse);
		// broken patches, not a line: big-scale noise decides where the water froths at all
		float patches = smoothstep(0.45, 0.7, texture(noise_tex, ROT1 * xz / 37.0 + wd * t * 0.01).r);
		float foam = smoothstep(0.55, 0.85, f * (0.6 + 0.4 * shore) + shore * 0.2) * shore * mix(patches, 1.0, clamp(foam_amount - 1.0, 0.0, 1.0));
		foam *= min(foam_amount, 1.0) * smoothstep(0.0, 0.05, vdepth);
		foam = clamp(foam, 0.0, 0.75);
		albedo = mix(albedo, foam_color, foam);
		emission *= 1.0 - foam;
		rough = mix(rough, 0.6, foam);
		spec = mix(spec, 0.2, foam);
	}

	// ------------------------------------------------ ice floes on a frozen lake
	if (ice > 0.0) {
		vec4 inz = texture(noise_tex, ROT1 * xz / 61.0);
		vec4 inz2 = texture(noise_tex, xz / 13.0 + 0.4);
		float reach = ice * (1.6 + 2.5 * inz.r);
		float floe = smoothstep(reach + 0.25, reach - 0.25, vdepth + (inz2.b - 0.5) * 1.5);
		floe = max(floe, smoothstep(0.66, 0.7, inz.r * 0.7 + inz2.r * 0.3) * ice);
		float crack = smoothstep(0.0, 0.05, inz2.a);
		floe *= crack;
		if (floe > 0.0) {
			vec3 icec = ice_color * (0.85 + 0.2 * inz2.g);
			albedo = mix(albedo, icec, floe);
			emission = mix(emission, emission * 0.1, floe);
			rough = mix(rough, 0.25 + 0.3 * inz2.r, floe);
			NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, floe));
		}
	}

	ALBEDO = albedo * (1.0 - fres);
	EMISSION = emission * (1.0 - fres);
	ROUGHNESS = rough;
	SPECULAR = spec;
	METALLIC = 0.0;
	ALPHA = 1.0;
}
