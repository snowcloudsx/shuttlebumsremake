shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;

uniform float strength : hint_range(0.0, 1.0) = 0.43;

void fragment() {
	vec2 position = (UV - vec2(0.5)) * 2.0;
	ALBEDO = vec3(0.025, 0.029, 0.023);
	ALPHA = (1.0 - smoothstep(0.18, 1.0, dot(position, position))) * strength;
}
