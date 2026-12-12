// A cloth flag waving from its pole. UV.x = 0 at the pole .. 1 at the fly end, UV.y = 0 top .. 1 bottom.
// The cloth ripples more the further it is from the pole. team_color is set by props set_flag().
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 team_color : source_color = vec3(0.9, 0.9, 0.88);
uniform vec3 emblem_color : source_color = vec3(0.95, 0.95, 0.92);
uniform float emblem = 1.0;
uniform float wind = 1.0;
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

// five-pointed star distance (negative inside)
float star(vec2 p, float r, float rf) {
	const vec2 k1 = vec2(0.809016994375, -0.587785252292);
	const vec2 k2 = vec2(-0.809016994375, -0.587785252292);
	p.x = abs(p.x);
	p -= 2.0 * max(dot(k1, p), 0.0) * k1;
	p -= 2.0 * max(dot(k2, p), 0.0) * k2;
	p.x = abs(p.x);
	p.y -= r;
	vec2 ba = rf * vec2(-k1.y, k1.x) - vec2(0.0, 1.0);
	float h = clamp(dot(p, ba) / dot(ba, ba), 0.0, r);
	return length(p - ba * h) * sign(p.y * ba.x - p.x * ba.y);
}

void vertex() {
	float x = UV.x;
	float t = TIME * 2.6 * wind;
	float wave = sin(x * 7.0 - t) * 0.16 + sin(x * 13.0 - t * 1.7 + UV.y * 3.0) * 0.06;
	VERTEX.z += wave * x * wind;
	VERTEX.y -= x * x * 0.05;
	float dz = (cos(x * 7.0 - t) * 7.0 * 0.16 + cos(x * 13.0 - t * 1.7 + UV.y * 3.0) * 13.0 * 0.06) * x;
	NORMAL = normalize(vec3(-dz, 0.0, 1.0));
}

void fragment() {
	vec3 col = team_color;
	vec2 p = (UV - vec2(0.5, 0.5)) * vec2(1.5, -1.0);
	if (emblem > 0.5 && star(p, 0.3, 0.45) < 0.0) {
		col = emblem_color;
	}
	float n = texture(noise_tex, UV * vec2(1.5, 1.0) * 2.0).g;
	col *= 0.85 + 0.2 * n;
	ALBEDO = col;
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	BACKLIGHT = col * 0.5;
}
