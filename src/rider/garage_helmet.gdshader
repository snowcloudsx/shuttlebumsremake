shader_type spatial;
// Full-face helmet re-paint. Same inputs as the imported StandardMaterial3D, but the stock
// texture is split into shell (dark), mud splatter (browns), accent (the lime visor / laurel)
// and sponsor stickers, each of which can be recoloured or removed; the texture's own
// shading is kept. Hand-painted artwork (GarageLook "helmet" layer) is wrapped round the
// lid: u goes round the head (0.5 = front, rider's left towards 0.75), v from the crown down.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D mr_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform bool has_mr = false;
uniform float metallic_value = 0.0;
uniform float roughness_value = 1.0;
uniform sampler2D normal_tex : hint_roughness_normal, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform float normal_depth = 1.0;

uniform bool swap_shell = false;
uniform vec3 shell : source_color = vec3(0.1);
uniform bool swap_accent = false;
uniform vec3 accent : source_color = vec3(0.6, 0.8, 0.2);
uniform bool clean_mud = false;
uniform bool hide_stickers = false;
uniform float finish = -1.0;

uniform sampler2D art_tex : source_color, filter_nearest, repeat_enable;
uniform bool has_art = false;
uniform vec3 art_center = vec3(0.0);
uniform vec3 art_half = vec3(1.0);

varying vec3 v_local;

const vec3 STOCK_SHELL = vec3(0.075, 0.115, 0.125);   // sRGB average of the stock shell

vec3 rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	float e = 1.0e-10;
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + e)), d / (q.x + e), q.x);
}

float in_box(vec2 uv, vec4 b) {
	return step(b.x, uv.x) * step(uv.x, b.z) * step(b.y, uv.y) * step(uv.y, b.w);
}

void vertex() {
	v_local = VERTEX;
}

void fragment() {
	vec4 tex = texture(albedo_tex, UV) * albedo_color;
	vec3 s = pow(max(tex.rgb, vec3(0.0)), vec3(1.0 / 2.2));      // work in sRGB-ish space
	vec3 hsv = rgb2hsv(s);
	float hue_g = abs(fract(hsv.x - 0.22 + 0.5) - 0.5);
	float m_accent = smoothstep(0.35, 0.5, hsv.y) * (1.0 - smoothstep(0.07, 0.12, hue_g)) * smoothstep(0.2, 0.3, hsv.z);
	float brown = smoothstep(0.02, 0.05, hsv.x) * (1.0 - smoothstep(0.14, 0.18, hsv.x));
	float boxes = max(in_box(UV, vec4(0.045, 0.085, 0.225, 0.245)), in_box(UV, vec4(0.49, 0.125, 0.66, 0.25)));
	float m_sticker = boxes * max(smoothstep(0.3, 0.45, hsv.y), smoothstep(0.4, 0.55, hsv.z)) * (1.0 - m_accent);
	// mud = the brown splatter plus any light dried patches; every other pixel is shell
	float m_mud = max(brown * smoothstep(0.12, 0.22, hsv.y) * smoothstep(0.12, 0.2, hsv.z), smoothstep(0.26, 0.4, hsv.z))
		* (1.0 - m_accent) * (1.0 - m_sticker);
	float m_shell = (1.0 - m_accent) * (1.0 - m_mud) * (1.0 - m_sticker);

	vec3 base_shell = swap_shell ? shell : STOCK_SHELL;
	// keep only a little of the stock texture's light/dark variation, so a new colour reads clean
	float shade = clamp(mix(1.0, hsv.z / 0.14, 0.3), 0.82, 1.12);
	vec3 o = s;
	if (swap_shell) {
		o = mix(o, shell * shade, m_shell);
	}
	if (clean_mud) {
		o = mix(o, base_shell * shade, m_mud);
	} else if (swap_shell) {
		// keep the mud, but let it sit on the new shell colour a little
		o = mix(o, mix(s, shell * shade, 0.25), m_mud);
	}
	if (hide_stickers) {
		o = mix(o, base_shell, m_sticker);
	}
	if (swap_accent) {
		o = mix(o, accent * clamp(mix(1.0, hsv.z / 0.62, 0.5), 0.75, 1.12), m_accent);
	}
	vec3 c = pow(o, vec3(2.2));
	// how much of this pixel is new paint (the stock texture is metallic; paint is not)
	float painted = 0.0;
	if (swap_shell) painted = max(painted, m_shell);
	if (swap_accent) painted = max(painted, m_accent);
	if (clean_mud) painted = max(painted, m_mud);
	if (hide_stickers) painted = max(painted, m_sticker);
	if (has_art) {
		vec3 q = (v_local - art_center) / art_half;
		float u = 0.5 + atan(q.x, q.z) / 6.2831853;
		float v = acos(clamp(q.y / max(length(q), 1e-4), -1.0, 1.0)) / (0.8 * 3.14159265);
		if (v <= 1.0) {
			vec4 a = texture(art_tex, vec2(u, v));
			c = mix(c, a.rgb, a.a);
			m_shell = max(m_shell, a.a);
			painted = max(painted, a.a);
		}
	}
	ALBEDO = c;
	float rough = roughness_value;
	float metal = metallic_value;
	if (has_mr) {
		vec4 mr = texture(mr_tex, UV);
		rough *= mr.g;
		metal *= mr.b;
	}
	metal *= 1.0 - painted;
	if (finish >= 0.0) {
		rough = mix(rough, finish, max(m_shell, m_accent));
	}
	ROUGHNESS = rough;
	METALLIC = metal;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth;
	}
}
