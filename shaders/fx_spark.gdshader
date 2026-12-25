// Draws sparks and embers of fx_ballistic_process.gdshader: glowing streaks stretched along their flight,
// white-hot at the head, cooling to orange and red. Added on top of the picture so they bloom.
shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled, fog_disabled, world_vertex_coords;   // (fog_disabled and haze: see fx_fire.gdshader)

uniform float haze = 0.0;

uniform float min_pixel = 0.0011;   // never thinner than about one pixel, however far away

varying float v_glow;
varying float v_heat;

void vertex() {
	vec3 c = MODEL_MATRIX[3].xyz;
	vec3 ax = MODEL_MATRIX[1].xyz;
	float w = length(MODEL_MATRIX[0].xyz);
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - c;
	float dist = max(length(to_cam), 0.001);
	float alive = step(1e-6, w);
	w = max(w, dist * min_pixel) * alive;
	float al = length(ax);
	vec3 axn = al > 1e-6 ? ax / al : INV_VIEW_MATRIX[1].xyz;
	vec3 side = cross(axn, to_cam / dist);
	float sl = length(side);
	side = sl > 1e-4 ? side / sl : INV_VIEW_MATRIX[0].xyz;
	vec2 k = vec2(UV.x - 0.5, 0.5 - UV.y);
	// The head sits on the particle and the tail trails behind it; a little extra at both ends keeps it round.
	VERTEX = c + (ax + axn * w) * (k.y - 0.5) + axn * w * 0.5 + side * k.x * w * alive;
	NORMAL = to_cam / dist;
	v_glow = INSTANCE_CUSTOM.w;
	v_heat = clamp(INSTANCE_CUSTOM.w * 0.12, 0.0, 1.0);
}

void fragment() {
	float x = (UV.x - 0.5) * 2.0;
	float y = UV.y;
	float across = exp(-x * x * 5.0);
	float along = (1.0 - y * 0.75) * smoothstep(0.0, 0.06, y + 0.02);
	vec3 hot = mix(COLOR.rgb, vec3(1.0, 0.95, 0.85), v_heat * exp(-x * x * 14.0));
	ALBEDO = hot * v_glow * across * along * COLOR.a * exp(-length(VERTEX) * haze);
}
