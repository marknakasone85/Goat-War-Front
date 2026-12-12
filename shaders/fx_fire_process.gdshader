// Flames, fireballs and flashes of effects.gd, fed with emit_particle(). Emitted transform columns:
//   column x = (start size m, end size m, life s)
//   column y = (rise m/s, drag 1/s, brightness)
//   column z = (spin rad/s, start temperature 0..1, wind share)
// COLOR = tint + how much it hides what is behind it. CUSTOM = (angle, -, random 0..1, -).
// For fx_fire.gdshader: CUSTOM = (angle, age 0..1, random + 2 * whole temperature steps, brightness now).
shader_type particles;
render_mode disable_force;

uniform vec3 wind = vec3(2.5, 0.0, 1.2);

void start() {
	vec3 a = TRANSFORM[0].xyz;
	vec3 b = TRANSFORM[1].xyz;
	vec3 c = TRANSFORM[2].xyz;
	USERDATA1 = vec4(a, b.x);                // s0, s1, life, rise
	USERDATA2 = vec4(b.y, b.z, c.x, c.z);    // drag, brightness, spin, wind share
	USERDATA3 = vec4(clamp(c.y, 0.0, 1.0), COLOR.a, 0.0, 0.0);
	TRANSFORM[0] = vec4(a.x, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(0.0, a.x, 0.0, 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, a.x, 0.0);
	CUSTOM.y = 0.0;
	CUSTOM.z = fract(CUSTOM.z) * 0.99;
	CUSTOM.w = 0.0;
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
	vec3 target = wind * USERDATA2.w + vec3(0.0, USERDATA1.w, 0.0);
	VELOCITY = target + (VELOCITY - target) * exp(-USERDATA2.x * DELTA);
	float g = 1.0 - (1.0 - t) * (1.0 - t);
	float s = mix(USERDATA1.x, USERDATA1.y, g);
	TRANSFORM[0] = vec4(s, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(0.0, s, 0.0, 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, s, 0.0);
	CUSTOM.x += USERDATA2.z * DELTA;
	float temp = USERDATA3.x * (1.0 - 0.7 * pow(t, 0.8));
	CUSTOM.z = fract(CUSTOM.z) + 2.0 * floor(clamp(temp, 0.0, 1.0) * 250.0);
	CUSTOM.w = USERDATA2.y * smoothstep(0.0, 0.06, t) * (1.0 - smoothstep(0.35, 1.0, t));
	COLOR.a = USERDATA3.y * (1.0 - smoothstep(0.1, 0.65, t));
}
