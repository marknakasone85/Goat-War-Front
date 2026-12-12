// Smoke, dust, steam, mist and foam puffs of effects.gd. The particles are fed one at a time with
// emit_particle(); the emitted transform's columns carry each puff's settings:
//   column x = (start size m, end size m, life s)
//   column y = (rise m/s, drag 1/s, heat glow)
//   column z = (spin rad/s, growth power (+100 = lies flat, for foam), wind share)
// COLOR = linear albedo + peak opacity. CUSTOM = (angle, -, random 0..1, -).
// What the drawing shader (fx_puff.gdshader) gets: size in the transform, CUSTOM = (angle, age 0..1,
// random (+2 if flat), glow now) and COLOR.a = opacity now.
shader_type particles;
render_mode disable_force;

uniform vec3 wind = vec3(2.5, 0.0, 1.2);
uniform float swirl = 0.5;

void start() {
	vec3 a = TRANSFORM[0].xyz;
	vec3 b = TRANSFORM[1].xyz;
	vec3 c = TRANSFORM[2].xyz;
	bool lies_flat = c.y >= 100.0;
	float growth = lies_flat ? c.y - 100.0 : c.y;
	USERDATA1 = vec4(a, b.x);                       // s0, s1, life, rise
	USERDATA2 = vec4(b.y, b.z, c.x, c.z);           // drag, heat, spin, wind share
	USERDATA3 = vec4(COLOR.a, max(growth, 1.0), 0.0, 0.0);
	TRANSFORM[0] = vec4(a.x, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(0.0, a.x, 0.0, 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, a.x, 0.0);
	CUSTOM.y = 0.0;
	CUSTOM.z = fract(CUSTOM.z) * 0.999 + (lies_flat ? 2.0 : 0.0);
	CUSTOM.w = b.z;
	COLOR.a = 0.0;
	if (a.z <= 0.0) {
		ACTIVE = false;
	}
}

void process() {
	float life = max(USERDATA1.z, 0.001);
	CUSTOM.y += DELTA / life;
	if (CUSTOM.y >= 1.0) {
		ACTIVE = false;
	}
	float t = clamp(CUSTOM.y, 0.0, 1.0);
	float age = t * life;
	float wshare = USERDATA2.w;
	// Every puff relaxes towards the wind plus its own rise; a slow random swirl keeps them from moving in lockstep.
	vec3 target = wind * wshare + vec3(0.0, USERDATA1.w, 0.0);
	float ph = fract(CUSTOM.z) * 6.2831 + age * 0.45;
	target += vec3(sin(ph), 0.3 * sin(ph * 1.7), cos(ph * 1.3)) * swirl * (0.4 + 0.3 * length(wind)) * wshare;
	VELOCITY = target + (VELOCITY - target) * exp(-USERDATA2.x * DELTA);
	float g = 1.0 - pow(1.0 - t, USERDATA3.y);
	float s = mix(USERDATA1.x, USERDATA1.y, g);
	TRANSFORM[0] = vec4(s, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(0.0, s, 0.0, 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, s, 0.0);
	CUSTOM.x += USERDATA2.z * DELTA / (1.0 + age * 0.6);
	CUSTOM.w = max(USERDATA2.y * exp(-age * 10.0) - 0.02, 0.0);
	float fade_in = clamp(age * 12.0, 0.0, 1.0);
	float fade_out = 1.0 - smoothstep(0.3, 1.0, t);
	COLOR.a = USERDATA3.x * fade_in * fade_out;
}
