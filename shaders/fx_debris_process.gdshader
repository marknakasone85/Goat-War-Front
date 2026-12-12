// Debris chunks of effects.gd (rocks, clods, metal bits, splinters): small tumbling meshes with gravity
// that bounce on the ground where they were thrown from, settle and shrink away. Emitted transform columns:
//   column x = (life s, drag 1/s, share of gravity)
//   column y = (size x, size y, size z) in metres
//   column z = (ground height y, bounce 0..1, spin rad/s)
// COLOR = linear colour. CUSTOM = (-, -, random 0..1, -).
shader_type particles;
render_mode disable_force;

vec3 hash3(float n) {
	return fract(sin(vec3(n, n + 1.7, n + 3.1) * vec3(43758.5453, 22578.1459, 19642.3490))) * 2.0 - 1.0;
}

mat3 axis_angle(vec3 axis, float ang) {
	float c = cos(ang);
	float s = sin(ang);
	float k = 1.0 - c;
	vec3 a = axis;
	return mat3(
		vec3(a.x * a.x * k + c, a.x * a.y * k + a.z * s, a.x * a.z * k - a.y * s),
		vec3(a.x * a.y * k - a.z * s, a.y * a.y * k + c, a.y * a.z * k + a.x * s),
		vec3(a.x * a.z * k + a.y * s, a.y * a.z * k - a.x * s, a.z * a.z * k + c));
}

void start() {
	USERDATA1 = vec4(TRANSFORM[0].xyz, 0.0);   // life, drag, gravity
	USERDATA2 = vec4(TRANSFORM[1].xyz, 0.0);   // size
	USERDATA3 = vec4(TRANSFORM[2].xyz, 0.0);   // floor, bounce, spin
	CUSTOM.y = 0.0;
	CUSTOM.w = fract(CUSTOM.z * 7.31) * 6.2831;   // angle
	TRANSFORM[0] = vec4(USERDATA2.x, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(0.0, USERDATA2.y, 0.0, 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, USERDATA2.z, 0.0);
	if (USERDATA1.x <= 0.0) {
		ACTIVE = false;
	}
}

void process() {
	float life = max(USERDATA1.x, 0.001);
	CUSTOM.y += DELTA / life;
	if (CUSTOM.y >= 1.0) {
		ACTIVE = false;
	}
	float t = clamp(CUSTOM.y, 0.0, 1.0);
	bool resting = USERDATA3.z == 0.0 && abs(VELOCITY.y) < 0.01 && TRANSFORM[3].y <= USERDATA3.x + 0.001;
	if (!resting) {
		VELOCITY.y -= 9.8 * USERDATA1.z * DELTA;
	}
	VELOCITY *= exp(-USERDATA1.y * DELTA);
	if (TRANSFORM[3].y < USERDATA3.x && VELOCITY.y < 0.0) {
		VELOCITY.y = -VELOCITY.y * USERDATA3.y;
		VELOCITY.xz *= 0.5;
		USERDATA3.z *= 0.5;
		TRANSFORM[3].y = USERDATA3.x;
		if (VELOCITY.y < 1.0) {
			VELOCITY = vec3(0.0);
			USERDATA3.z = 0.0;
		}
	}
	CUSTOM.w += USERDATA3.z * DELTA;
	vec3 axis = normalize(hash3(CUSTOM.z * 91.7) + vec3(0.0, 0.0, 0.001));
	float shrink = 1.0 - smoothstep(0.8, 1.0, t);
	mat3 r = axis_angle(axis, CUSTOM.w);
	TRANSFORM[0] = vec4(r[0] * USERDATA2.x * shrink, 0.0);
	TRANSFORM[1] = vec4(r[1] * USERDATA2.y * shrink, 0.0);
	TRANSFORM[2] = vec4(r[2] * USERDATA2.z * shrink, 0.0);
}
