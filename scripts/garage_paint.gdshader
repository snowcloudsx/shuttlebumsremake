shader_type spatial;
// Re-paint for the V10's textured parts. Same inputs as the imported StandardMaterial3D
// (albedo, glTF metal/rough texture, normal map), but the texture is split into
// paint (saturated pixels near ref_hue), dark accents and light decals, and each can be
// swapped for a new colour while the texture's shading is kept.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D mr_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_mr = false;
uniform float metallic_value = 0.0;
uniform float roughness_value = 1.0;
uniform sampler2D normal_tex : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform float normal_depth = 1.0;

uniform float ref_hue = 0.0;          // hue of the stock paint (0 = red)
uniform bool swap_paint = false;
uniform vec3 paint : source_color = vec3(0.8, 0.1, 0.1);
uniform bool swap_dark = false;
uniform vec3 dark : source_color = vec3(0.05);
uniform bool swap_light = false;
uniform vec3 light : source_color = vec3(1.0);
uniform float finish = -1.0;          // >= 0 overrides roughness of painted areas (gloss .. matte)

// Part colours (BikeParts): the vertex colour's alpha holds the part's number, part_col its colour.
// alpha 0 = stock, 1 = painted, 0.75 = painted, but logos and coloured accents stay
uniform vec4 part_col[32] : source_color;
uniform bool vertex_tint = false;     // the colour is in the vertices (RemoteRider's plain parts)
varying flat int part;

void vertex() {
	if (vertex_tint && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
	part = int(COLOR.a * 255.0 + 0.5);
	if (part > 31) {
		part = 0;
	}
}

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	vec3 c = vertex_tint ? COLOR.rgb : tex.rgb;
	vec3 hsv = rgb2hsv(c);
	float hue_d = abs(fract(hsv.x - ref_hue + 0.5) - 0.5);
	float m_paint = smoothstep(0.30, 0.50, hsv.y) * (1.0 - smoothstep(0.06, 0.12, hue_d));
	float grey = 1.0 - smoothstep(0.18, 0.35, hsv.y);
	float m_dark = grey * (1.0 - smoothstep(0.06, 0.16, hsv.z));
	float m_light = grey * smoothstep(0.45, 0.7, hsv.z);
	vec3 o = c;
	float solid = 0.0;
	vec4 pc = part_col[part];
	if (pc.a > 0.5) {
		solid = pc.a > 0.9 ? 1.0 : (1.0 - m_paint) * (1.0 - m_light);
		// the texture's fine detail (seams, knurling), not its own colour
		vec3 lum = vec3(0.3, 0.6, 0.1);
		float here = dot(c, lum);
		float around = vertex_tint ? here : dot((textureLod(albedo_tex, UV, 5.0) * albedo_color).rgb, lum);
		o = mix(o, pc.rgb * clamp((here + 0.25) / (around + 0.25), 0.7, 1.25), solid);
	}
	if (swap_paint) {
		// keep the paint's own light/dark variation relative to its average value
		o = mix(o, paint * clamp(hsv.z / 0.55, 0.5, 1.4), m_paint);
	}
	if (swap_dark) {
		o = mix(o, dark * clamp(hsv.z / 0.06, 0.6, 1.6), m_dark);
	}
	if (swap_light) {
		o = mix(o, light * clamp(hsv.z / 0.85, 0.7, 1.1), m_light);
	}
	ALBEDO = o;
	float rough = roughness_value;
	float metal = metallic_value;
	if (has_mr) {
		vec4 mr = texture(mr_tex, UV);
		rough *= mr.g;
		metal *= mr.b;
	}
	if (finish >= 0.0) {
		rough = mix(rough, finish, m_paint + m_dark * 0.5);
	}
	metal *= 1.0 - 0.6 * solid;      // (bare metal would show mostly the sky, not the colour)
	ROUGHNESS = rough;
	METALLIC = metal;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
}
