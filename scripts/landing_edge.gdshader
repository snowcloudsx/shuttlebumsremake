shader_type canvas_item;
render_mode unshaded;

uniform float impact : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 center = abs(UV - vec2(0.5, 0.44)) * vec2(1.65, 1.75);
	float edge = smoothstep(0.43, 1.0, length(center));
	float harshness = smoothstep(0.18, 0.85, impact);
	vec3 tint = mix(vec3(0.18, 0.13, 0.10), vec3(0.16, 0.047, 0.022), harshness);
	COLOR = vec4(tint, edge * impact * 0.78);
}
