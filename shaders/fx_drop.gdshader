// Draws the flying bits of fx_ballistic_process.gdshader that are not hot: water drops, mud, dirt, sand
// and snow. Each one is a small lit lump (stretched a little along its flight) with a ragged edge.
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled, world_vertex_coords;

uniform float min_pixel = 0.0012;

varying vec3 v_side;
varying vec3 v_ax;
varying vec3 v_cam;
varying float v_seed;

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
	vec3 vc = to_cam / dist;
	vec3 side = cross(axn, vc);
	float sl = length(side);
	side = sl > 1e-4 ? side / sl : INV_VIEW_MATRIX[0].xyz;
	vec2 k = vec2(UV.x - 0.5, 0.5 - UV.y);
	VERTEX = c + (ax * 0.5 + axn * w * 0.5) * (k.y * 2.0) + side * k.x * w * alive;
	NORMAL = vc;
	v_side = side;
	v_ax = axn;
	v_cam = vc;
	v_seed = INSTANCE_CUSTOM.z;
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float ang = atan(q.y, q.x);
	float rag = 1.0 + 0.18 * sin(ang * 3.0 + v_seed * 40.0) + 0.1 * sin(ang * 5.0 + v_seed * 17.0);
	float r = length(q) * rag;
	float blob = smoothstep(1.0, 0.7, r);
	vec3 wn = normalize(v_side * q.x - v_ax * q.y * 0.6 + v_cam * sqrt(max(1.0 - r * r, 0.05)));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.45;
	SPECULAR = 0.4;
	ALPHA = blob * COLOR.a;
}

void light() {
	// wrapped light: small bits (water drops above all) let light through, so they never go black
	float wrap = clamp((dot(NORMAL, LIGHT) + 0.7) / 1.7, 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * wrap / PI;
}
