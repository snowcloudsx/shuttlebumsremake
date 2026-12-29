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

uniform float ref_hue = 0.0;          // hue of the stock paint (0 = red; below 0: it's white)
uniform bool swap_paint = false;
uniform vec3 paint : source_color = vec3(0.8, 0.1, 0.1);
uniform bool swap_dark = false;
uniform vec3 dark : source_color = vec3(0.05);
uniform bool swap_light = false;
uniform vec3 light : source_color = vec3(1.0);
uniform float finish = -1.0;          // >= 0 overrides roughness of painted areas (gloss .. matte)

// Chrome: which of the frame's (paint, dark, light) is plated, and what it mirrors under the sky.
uniform vec3 chrome_of = vec3(0.0);
uniform vec3 mirror_ground = vec3(0.20, 0.14, 0.09);
uniform vec3 mirror_trees = vec3(0.05, 0.06, 0.04);

// Part colours (BikeParts): the vertex colour's alpha holds the part's number, part_col its colour.
// alpha 0 = stock, 1 = painted, 0.75 = painted, but logos and coloured accents stay;
// 0.6 = chrome, 0.53 = chrome, but logos and coloured accents stay
uniform vec4 part_col[32] : source_color;
uniform bool vertex_tint = false;     // the colour is in the vertices (RemoteRider's plain parts)
varying flat int part;

// Bent or snapped bars (career, BikeDamage): one end of them, with its grip and lever, turned down about
// a point just outside the stem. droop = how far (rad), droop_at = that point in the steering's space
// (its x tells which end), droop_parts = the part numbers that go with it.
uniform float droop = 0.0;
uniform vec3 droop_at = vec3(0.0);
uniform ivec3 droop_parts = ivec3(-1);

void vertex() {
	if (vertex_tint && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(pow((COLOR.rgb + vec3(0.055)) / 1.055, vec3(2.4)), COLOR.rgb / 12.92, lessThan(COLOR.rgb, vec3(0.04045)));
	}
	part = int(COLOR.a * 255.0 + 0.5);
	if (part > 31) {
		part = 0;
	}
	if (droop > 0.0 && any(equal(ivec3(part), droop_parts)) && VERTEX.x * sign(droop_at.x) > abs(droop_at.x)) {
		float a = -droop * sign(droop_at.x);
		mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
		VERTEX.xy = droop_at.xy + turn * (VERTEX.xy - droop_at.xy);
		NORMAL.xy = turn * NORMAL.xy;
		TANGENT.xy = turn * TANGENT.xy;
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

float hash(vec2 p) {
	p = fract(p * vec2(0.1031, 0.1030));
	p += dot(p, p.yx + 33.33);
	return fract((p.x + p.y) * p.x);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

// What's around the bike in direction r (world) from p: the ground it rolls over, going by underneath
// as it rides, darker right below where the bike shades it, and a line of trees. a = 0: open sky,
// which the renderer mirrors by itself.
vec4 around_it(vec3 r, vec3 p) {
	float az = atan(r.x, r.z);
	float top = 0.05 + 0.10 * noise(vec2(az * 5.0 + 9.0, 1.0)) + 0.05 * noise(vec2(az * 23.0, 4.0));
	float trees = 1.0 - smoothstep(top - 0.02, top + 0.03, r.y);
	float down = max(-r.y, 0.0);
	vec2 at = p.xz + r.xz * (0.55 / max(down, 0.045));
	float soil = 0.72 + 0.38 * noise(at * 2.3) + 0.22 * noise(at * 9.0) * smoothstep(0.1, 0.5, down);
	vec3 ground = mirror_ground * soil * mix(1.0, 0.42, smoothstep(0.55, 0.98, down));
	// plating greys what it mirrors, and the ground pales away toward the horizon
	ground = mix(ground, vec3(dot(ground, vec3(0.3, 0.55, 0.15))) * vec3(0.98, 1.0, 1.05), 0.55);
	ground *= 1.0 + 1.5 * (1.0 - smoothstep(0.05, 0.45, down));
	vec3 col = mix(mirror_trees, ground, smoothstep(0.0, 0.07, down));
	return vec4(col, trees);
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
	float full = 0.55;
	if (ref_hue < 0.0) {
		m_paint = m_light;
		m_light = 0.0;
		full = 0.88;
	}
	vec3 o = c;
	float solid = 0.0;
	float plated = 0.0;
	vec4 pc = part_col[part];
	if (pc.a > 0.5) {
		solid = pc.a > 0.9 || (pc.a < 0.7 && pc.a > 0.565) ? 1.0 : (1.0 - m_paint) * (1.0 - m_light);
		plated = pc.a < 0.7 ? solid : 0.0;
		// the texture's fine detail (seams, knurling), not its own colour
		vec3 lum = vec3(0.3, 0.6, 0.1);
		float here = dot(c, lum);
		float around = vertex_tint ? here : dot((textureLod(albedo_tex, UV, 5.0) * albedo_color).rgb, lum);
		o = mix(o, pc.rgb * clamp((here + 0.25) / (around + 0.25), 0.7, 1.25), solid);
	}
	if (swap_paint) {
		// keep the paint's own light/dark variation relative to its average value
		o = mix(o, paint * clamp(hsv.z / full, 0.5, 1.4), m_paint);
	}
	if (swap_dark) {
		o = mix(o, dark * clamp(hsv.z / 0.06, 0.6, 1.6), m_dark);
	}
	if (swap_light) {
		o = mix(o, light * clamp(hsv.z / 0.85, 0.7, 1.1), m_light);
	}
	plated = max(plated, clamp(dot(chrome_of, vec3(m_paint, m_dark, m_light)), 0.0, 1.0));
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
	if (plated > 0.0) {
		// a mirror with a breath of blue in it; seams and prints only just show through the plating
		o = mix(o, vec3(0.90, 0.915, 0.935) * mix(1.0, clamp(dot(o, vec3(0.3, 0.6, 0.1)) / 0.85, 0.75, 1.05), 0.25), plated);
		rough = mix(rough, 0.045, plated);
		metal = mix(metal, 1.0, plated);
		vec3 r = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		// a frame's sides are flatter than real tubes: seen from riding height they'd mirror nothing but
		// dirt. Tipped up a little, and never quite flat, the horizon runs along them as it does on chrome
		vec3 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float wave = noise(UV * 26.0) - 0.5;
		r = normalize(normalize(r) + vec3(0.0, 0.24 + 0.16 * wave, 0.0));
		vec4 env = around_it(r, at);
		RADIANCE = vec4(env.rgb, env.a * plated);
	}
	ALBEDO = o;
	ROUGHNESS = rough;
	METALLIC = metal;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_depth * (1.0 - 0.7 * plated);
	}
}
