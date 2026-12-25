// Bullet tracer material (effects.gd tracer_material()). For quads or boxes stretched along the bullet's path,
// UV.x across, UV.y along. A white-hot core inside an orange-red glow, bright enough to bloom. Premultiplied
// blending: the glow adds light and also hides a little of the sky behind it, so the colour still shows in
// daylight. The MultiMesh's instance colour tints it (white = the standard orange-red) and its alpha dims it.
shader_type spatial;
render_mode blend_premul_alpha, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled;   // (fog_disabled and haze: see fx_fire.gdshader)

uniform float haze = 0.0;

uniform vec3 color = vec3(1.0, 0.26, 0.05);
uniform vec3 core = vec3(1.0, 0.6, 0.28);
uniform float energy = 5.0;

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float y = UV.y;
	// Far away the glow fills more of the card, so it's as wide as before fog_disabled (2.1.7: the fog's pale band used to
	// do that). Measured by fair_test --only=tracer.
	float far = smoothstep(80.0, 1000.0, length(VERTEX));
	float across = exp(-x * x * 3.5 * mix(1.0, 0.45, far)) * smoothstep(1.0, 0.8, abs(x));
	float along = smoothstep(0.0, 0.12, y) * smoothstep(1.0, 0.82, y);
	float hot = exp(-x * x * 30.0);
	vec3 c = mix(color * COLOR.rgb, mix(core, core * COLOR.rgb, 0.6), hot);
	float a = across * along * COLOR.a;
	ALBEDO = c * a * energy * exp(-length(VERTEX) * haze);
	ALPHA = clamp(a * 0.8, 0.0, 1.0);
}
