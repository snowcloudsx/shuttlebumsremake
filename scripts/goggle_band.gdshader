shader_type spatial;
render_mode cull_disabled;
// Goggle strap: the model's printed lettering as a mask, in the Garage goggle colour with a
// contrasting print (light print on a dark strap, dark print on a light one).
uniform sampler2D print_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(0.04, 0.04, 0.05, 1.0);

void fragment() {
	float ink = texture(print_tex, UV).r;
	vec3 base = albedo_color.rgb;
	float lum = dot(base, vec3(0.299, 0.587, 0.114));
	vec3 print_col = lum < 0.35 ? mix(base, vec3(0.9), 0.85) : base * 0.18;
	ALBEDO = mix(base, print_col, ink * 0.9);
	NORMAL_MAP = texture(normal_tex, UV).rgb;
	NORMAL_MAP_DEPTH = 0.6;
	ROUGHNESS = 0.8;
}
