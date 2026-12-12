// Things that fly and fall in effects.gd: sparks, embers, water drops, mud, dirt, sand and snow bits.
// Fed with emit_particle(). Emitted transform columns:
//   column x = (life s, drag 1/s, share of gravity)
//   column y = (width m, stretch s (length = speed * stretch), shortest length m)
//   column z = (ground height y, bounce 0..1 (0 = gone when it lands), glow)
// COLOR = linear colour + opacity. CUSTOM = (-, -, random 0..1, -).
// For the drawing shaders: transform x = width, y = direction * length; CUSTOM = (-, age 0..1, random, glow now).
shader_type particles;
render_mode disable_force;

void start() {
	USERDATA1 = vec4(TRANSFORM[0].xyz, COLOR.a);    // life, drag, gravity, opacity
	USERDATA2 = vec4(TRANSFORM[1].xyz, 0.0);        // width, stretch, min length
	USERDATA3 = vec4(TRANSFORM[2].xyz, 0.0);        // floor, bounce, glow
	CUSTOM.y = 0.0;
	CUSTOM.w = USERDATA3.z;
	float spd = length(VELOCITY);
	vec3 dir = spd > 0.01 ? VELOCITY / spd : vec3(0.0, 1.0, 0.0);
	TRANSFORM[0] = vec4(USERDATA2.x, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(dir * max(USERDATA2.z, spd * USERDATA2.y), 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, USERDATA2.x, 0.0);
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
	VELOCITY.y -= 9.8 * USERDATA1.z * DELTA;
	VELOCITY *= exp(-USERDATA1.y * DELTA);
	if (TRANSFORM[3].y < USERDATA3.x && VELOCITY.y < 0.0) {
		if (USERDATA3.y > 0.0) {
			VELOCITY.y = -VELOCITY.y * USERDATA3.y;
			VELOCITY.xz *= 0.55;
			TRANSFORM[3].y = USERDATA3.x;
			if (abs(VELOCITY.y) < 0.6) {
				VELOCITY.y = 0.0;
				VELOCITY.xz *= 0.8;
			}
		} else {
			ACTIVE = false;
		}
	}
	float spd = length(VELOCITY);
	vec3 dir = spd > 0.01 ? VELOCITY / spd : normalize(TRANSFORM[1].xyz + vec3(0.0, 1e-4, 0.0));
	float len = max(USERDATA2.z, spd * USERDATA2.y);
	TRANSFORM[0] = vec4(USERDATA2.x, 0.0, 0.0, 0.0);
	TRANSFORM[1] = vec4(dir * len, 0.0);
	TRANSFORM[2] = vec4(0.0, 0.0, USERDATA2.x, 0.0);
	CUSTOM.w = USERDATA3.z * pow(1.0 - t, 1.6);
	COLOR.a = USERDATA1.w * (1.0 - smoothstep(0.65, 1.0, t));
}
