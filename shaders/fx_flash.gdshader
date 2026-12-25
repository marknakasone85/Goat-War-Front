// Muzzle flashes and rocket motor flames of effects.gd. The mesh (made in code) is a star facing along the
// barrel plus two crossed flame quads stretching forward. Each part fades when seen edge-on, so the flash looks
// round from the front and like a flame tongue from the side. The texture holds 2 stars and 2 flames.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;   // (fog_disabled and haze: see fx_fire.gdshader)

uniform float haze = 0.0;

uniform sampler2D flash_tex : filter_linear_mipmap, repeat_disable;
uniform vec3 core_col = vec3(1.0, 0.88, 0.62);
uniform vec3 edge_col = vec3(1.0, 0.42, 0.08);
instance uniform float energy = 6.0;
instance uniform float seed = 0.0;

void vertex() {
	UV.x += fract(seed * 7.13) > 0.5 ? 0.25 : 0.0;
}

void fragment() {
	float tx = texture(flash_tex, UV).r;
	float facing = smoothstep(0.08, 0.6, abs(dot(NORMAL, VIEW)));
	vec3 col = mix(edge_col, core_col, clamp(tx * tx * 1.4, 0.0, 1.0));
	ALBEDO = col * tx * energy * facing * exp(-length(VERTEX) * haze);
}
