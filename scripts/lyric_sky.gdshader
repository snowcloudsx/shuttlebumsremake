shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, shadows_disabled;
uniform sampler2D lettering : source_color, filter_linear, repeat_disable;

void vertex() {
	// Reverse Z. Only cleared sky passes the ordinary depth test.
	POSITION = vec4(VERTEX.x, 0.6 * UV.y - 1.0, 0.0, 1.0);
}

void fragment() {
	vec4 ink = texture(lettering, UV);
	ALBEDO = ink.rgb / max(ink.a, 0.001);
	vec4 view_ray = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, 1.0, 1.0);
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX) * view_ray.xyz);
	ALPHA = ink.a * smoothstep(0.025, 0.12, ray.y);
}
