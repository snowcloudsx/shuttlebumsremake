shader_type canvas_item;
// Graphics style Real life, while riding: what a real camera adds to a picture. A faint vignette,
// fine grain that moves every frame (as sensor noise does), a touch of colour fringing toward
// the edges (lens). Drawn under the HUD (Graphics._real_camera).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float vignette = 0.16;
uniform float grain = 0.022;
uniform float fringe = 0.0016;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 c = uv - 0.5;
	float r2 = dot(c, c);
	vec2 off = c * fringe * r2 * 4.0;
	vec3 col;
	col.r = texture(screen_tex, uv + off).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - off).b;
	col *= 1.0 - vignette * smoothstep(0.08, 0.5, r2);
	// grain: strongest in the mid-tones, as on film / a sensor
	float n = hash(FRAGCOORD.xy + fract(TIME * 37.0) * 311.0) - 0.5;
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col += n * grain * (1.0 - abs(lum - 0.5) * 1.4);
	COLOR = vec4(col, 1.0);
}
