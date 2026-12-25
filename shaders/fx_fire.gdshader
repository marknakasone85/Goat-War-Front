// Draws the flames of fx_fire_process.gdshader: glowing fire puffs coloured by temperature (white-hot,
// yellow, orange, deep red), bright enough to bloom. Premultiplied blending: the hot core adds light and also
// hides a little of what is behind it, so fire reads as solid in daylight. 4 flame shapes in a 2x2 texture.
// No engine fog: it paints the haze over the whole card, its see-through corners too (a pale octagon round every
// fireball). haze dims the glow with distance instead, as the fog did (effects.gd sets it from the level's fog).
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled, world_vertex_coords;

uniform float haze = 0.0;

uniform sampler2D fire_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float soft_scale = 0.25;

varying vec4 v_misc;   // temperature, brightness, size, near fade

vec3 heat_ramp(float x) {
	vec3 c = mix(vec3(0.0), vec3(0.5, 0.04, 0.0), smoothstep(0.0, 0.22, x));
	c = mix(c, vec3(1.0, 0.22, 0.02), smoothstep(0.18, 0.45, x));
	c = mix(c, vec3(1.0, 0.55, 0.12), smoothstep(0.4, 0.7, x));
	c = mix(c, vec3(1.0, 0.86, 0.6), smoothstep(0.66, 0.95, x));
	return c;
}

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	float s = length(MODEL_MATRIX[0].xyz);
	float ang = INSTANCE_CUSTOM.x;
	float ca = cos(ang);
	float sa = sin(ang);
	vec3 r = INV_VIEW_MATRIX[0].xyz;
	vec3 u = INV_VIEW_MATRIX[1].xyz;
	vec3 tr = r * ca + u * sa;
	vec3 tu = u * ca - r * sa;
	vec2 k = vec2(UV.x - 0.5, 0.5 - UV.y);
	float dist = length(INV_VIEW_MATRIX[3].xyz - c);
	float near = smoothstep(0.25 * s, 0.8 * s + 0.3, dist);
	VERTEX = c + (tr * k.x + tu * k.y) * s * step(0.001, near);
	NORMAL = INV_VIEW_MATRIX[2].xyz;
	float f = floor(fract(INSTANCE_CUSTOM.z) * 4.0);
	UV = UV * 0.5 + vec2(mod(f, 2.0), floor(f * 0.5)) * 0.5;
	float temp = floor(INSTANCE_CUSTOM.z * 0.5) / 250.0;
	v_misc = vec4(temp, INSTANCE_CUSTOM.w, s, near);
}

void fragment() {
	float tx = texture(fire_tex, UV).r;
	float temp = clamp(v_misc.x * (0.3 + 0.85 * tx), 0.0, 1.0);
	vec3 col = heat_ramp(temp) * v_misc.y * COLOR.rgb;
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 sp = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	sp.xyz /= sp.w;
	float soft = clamp((VERTEX.z - sp.z) / max(v_misc.z * soft_scale, 0.1), 0.0, 1.0);
	float a = tx * soft * v_misc.w;
	ALBEDO = col * a * exp(-length(VERTEX) * haze);
	ALPHA = clamp(a * COLOR.a, 0.0, 1.0);
}
