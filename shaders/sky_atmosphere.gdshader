// The sky: a blue gradient with horizon haze, a glow around the sun, the sun's disk and a layer of
// clouds lit from the sun's side (with silver linings). Cheap enough for the radiance map.
// The sun comes from the scene's DirectionalLight3D (LIGHT0).
shader_type sky;

uniform vec3 zenith_color : source_color = vec3(0.24, 0.43, 0.78);
uniform vec3 horizon_color : source_color = vec3(0.70, 0.80, 0.90);
uniform vec3 haze_color : source_color = vec3(0.78, 0.82, 0.86);
uniform vec3 ground_color : source_color = vec3(0.32, 0.33, 0.30);
uniform float sky_energy = 1.0;
uniform float horizon_falloff = 4.0;
uniform float haze = 0.4;
uniform float mie = 0.5;
uniform float mie_g = 0.8;
uniform float sun_disk_scale = 1.0;
uniform float sun_disk_energy = 40.0;

uniform sampler2D cloud_tex : filter_linear_mipmap, repeat_enable;
uniform float cloud_coverage = 0.4;
uniform float cloud_softness = 0.22;
uniform float cloud_opacity = 0.95;
uniform float cloud_scale = 1.0;
uniform float cloud_height = 1600.0;
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.98, 0.95);
uniform vec3 cloud_dark : source_color = vec3(0.52, 0.57, 0.66);
uniform float cloud_brightness = 1.6;
uniform vec2 cloud_offset = vec2(0.0);
uniform float overcast = 0.0;
uniform vec3 overcast_color : source_color = vec3(0.78, 0.80, 0.83);

float hg(float c, float g) {
	float g2 = g * g;
	return (1.0 - g2) / (12.566 * pow(max(1.0 + g2 - 2.0 * g * c, 1e-4), 1.5));
}

float cloud_field(vec2 p) {
	vec4 a = texture(cloud_tex, p);
	vec4 b = texture(cloud_tex, p * 3.3 + vec2(0.37, 0.11));
	vec4 c = texture(cloud_tex, p * 9.1 + vec2(0.71, 0.53));
	return (a.r * 0.5 + a.b * 0.5) * 0.8 + b.g * 0.14 + c.g * 0.06;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 sun = LIGHT0_ENABLED ? normalize(LIGHT0_DIRECTION) : normalize(vec3(0.4, 0.6, 0.3));
	vec3 sun_col = LIGHT0_ENABLED ? LIGHT0_COLOR * LIGHT0_ENERGY : vec3(1.0);
	float cs = dot(d, sun);
	float up = max(d.y, 0.0);

	// ------------------------------------------------ clear sky: gradient, sun-side glow, haze
	float hor = pow(1.0 - up, horizon_falloff);
	vec3 col = mix(zenith_color, horizon_color, hor);
	col *= 0.86 + 0.28 * (cs * 0.5 + 0.5);
	col *= 0.92 + 0.08 * (1.0 + cs * cs);
	col += sun_col * (hg(cs, mie_g) * 0.18 + hg(cs, 0.35) * 0.35) * mie * (0.35 + 0.65 * hor);
	col = mix(col, haze_color * (0.92 + 0.2 * max(cs, 0.0)), clamp(haze * exp(-up * 10.0), 0.0, 1.0));

	// ------------------------------------------------ below the horizon (only seen past the map's edge)
	if (d.y < 0.0) {
		float below = smoothstep(0.0, -0.15, d.y);
		// past the map's edge: distant hazy land, close to the horizon's colour
		vec3 hz = mix(horizon_color, haze_color, clamp(haze, 0.0, 1.0));
		col = mix(hz, mix(hz * 0.8, ground_color, 0.5), below);
	}

	// ------------------------------------------------ clouds
	float cover = 0.0;
	if (cloud_coverage > 0.001 && d.y > 0.0) {
		float tt = cloud_height / max(d.y, 0.05);
		vec2 p = d.xz * tt / 16000.0 / cloud_scale + cloud_offset;
		float n = cloud_field(p);
		float thr = 1.0 - cloud_coverage;
		float dens = smoothstep(thr - cloud_softness * 0.35, thr + cloud_softness, n);
		// how much cloud lies toward the sun: thinner that way = lit
		vec2 sdir = normalize(sun.xz + vec2(1e-4));
		float n2 = cloud_field(p + sdir * 0.006);
		float n3 = cloud_field(p + sdir * 0.016);
		float shade = clamp(0.62 + (n - n2) * 5.0 + (n - n3) * 2.0 - dens * 0.25, 0.0, 1.0);
		vec3 lit = cloud_lit * sun_col * cloud_brightness;
		vec3 amb = cloud_dark * (zenith_color * 0.6 + horizon_color * 0.6) * 1.2;
		vec3 ccol = mix(amb, lit * 0.85 + amb * 0.3, shade);
		// silver lining: thin edges glow near the sun
		ccol += sun_col * hg(cs, 0.72) * (1.0 - dens) * 1.2;
		// far clouds fade into the haze
		float fade = smoothstep(0.0, 0.16, d.y);
		ccol = mix(col, ccol, 0.35 + 0.65 * fade);
		cover = dens * cloud_opacity * smoothstep(0.03, 0.14, d.y);
		col = mix(col, ccol, cover);
	}
	if (overcast > 0.0) {
		vec2 p = d.xz * (900.0 / max(d.y, 0.05)) / 9000.0 + cloud_offset * 0.5;
		float o = texture(cloud_tex, p).r * 0.6 + texture(cloud_tex, p * 2.7).g * 0.4;
		vec3 oc = overcast_color * (0.82 + 0.3 * o) * (0.85 + 0.25 * up);
		oc += sun_col * hg(cs, 0.6) * 0.12;
		float ow = overcast * smoothstep(-0.02, 0.12, d.y);
		col = mix(col, oc, ow);
		cover = max(cover, ow * 0.9);
	}

	// ------------------------------------------------ the sun's disk (not in reflections: the light does that)
	if (!AT_CUBEMAP_PASS) {
		float r = 0.0085 * sun_disk_scale;
		float ang = acos(clamp(cs, -1.0, 1.0));
		float disk = 1.0 - smoothstep(r * 0.85, r, ang);
		float limb = 0.75 + 0.25 * sqrt(max(1.0 - (ang / r) * (ang / r), 0.0));
		col += sun_col * sun_disk_energy * disk * limb * (1.0 - cover);
	}

	COLOR = col * sky_energy;
}
