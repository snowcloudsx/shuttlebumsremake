shader_type spatial;
render_mode cull_disabled;
uniform sampler2D decal : source_color, filter_linear_mipmap;
uniform vec4 ink : source_color;
uniform bool original = true;
void fragment() {
	vec4 tex = texture(decal, UV);
	ALBEDO = original ? tex.rgb : ink.rgb;
	ALPHA = tex.a;
	ROUGHNESS = 0.32;
}
