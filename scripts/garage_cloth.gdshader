shader_type spatial;
render_mode cull_disabled;
// Rider clothing with designable patterns. The mesh carries its rest-pose position in
// UV (x, y) and UV2.x (z), and a part id in UV2.y (0 torso, 1 sleeve, 2 seat, 3 leg), so
// patterns are drawn in body space and follow the skin as it bends.

uniform vec3 color_a : source_color = vec3(0.94);
uniform vec3 color_b : source_color = vec3(0.1);
uniform vec3 color_c : source_color = vec3(0.9, 0.4, 0.1);
uniform int pattern = 0;
uniform bool pants = false;
uniform float cuff_y = 1.295;        // bottom of the sleeve (short tee vs long jersey)
uniform float roughness_value = 0.92;
// hand-painted artwork over the pattern: front of the body in the left half of the
// texture, back in the right half; art_rect = (half width, bottom y, top y) in rest space
uniform sampler2D art_tex : source_color, filter_nearest, repeat_disable;
uniform bool has_art = false;
uniform vec3 art_rect = vec3(0.34, 0.84, 1.56);

const float SH_Y = 1.44;
const float KNEE_Y = 0.56;
const float PEL_Y = 1.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// anti-aliased step: 1 where v > edge
float st(float edge, float v) {
	float w = fwidth(v) * 0.75 + 1e-5;
	return smoothstep(edge - w, edge + w, v);
}
float band(float lo, float hi, float v) { return st(lo, v) * (1.0 - st(hi, v)); }

vec3 shirt(vec3 p, float part) {
	vec3 c = color_a;
	float sleeve = step(0.5, part);
	if (pattern == 1) {            // chest band with pinlines
		c = mix(c, color_b, band(1.24, 1.34, p.y) * (1.0 - sleeve));
		c = mix(c, color_c, (band(1.225, 1.24, p.y) + band(1.34, 1.355, p.y)) * (1.0 - sleeve));
	} else if (pattern == 2) {     // hoops
		c = mix(c, color_b, st(0.5, fract(p.y / 0.09)));
	} else if (pattern == 3) {     // contrast sleeves + cuffs
		c = mix(c, color_b, sleeve);
		c = mix(c, color_c, sleeve * (1.0 - st(cuff_y, p.y)));
		c = mix(c, color_c, (1.0 - sleeve) * st(PEL_Y + 0.46, p.y));
	} else if (pattern == 4) {     // shoulder yoke
		c = mix(c, color_b, st(1.35, p.y));
		c = mix(c, color_c, band(1.335, 1.355, p.y));
	} else if (pattern == 5) {     // side panels
		float side = max(st(0.12, abs(p.x)) * (1.0 - sleeve), sleeve);
		c = mix(c, color_b, side);
		c = mix(c, color_c, band(0.105, 0.12, abs(p.x)) * (1.0 - sleeve));
	} else if (pattern == 6) {     // diagonal sash
		float d = p.x * 0.85 - (p.y - 1.22);
		c = mix(c, color_b, band(-0.06, 0.06, d) * (1.0 - sleeve));
		c = mix(c, color_c, (band(-0.075, -0.06, d) + band(0.06, 0.075, d)) * (1.0 - sleeve));
	} else if (pattern == 7) {     // pinstripes
		c = mix(c, color_b, band(0.0, 0.18, fract((p.x + 1.0) / 0.045)));
	} else if (pattern == 8) {     // split
		c = mix(c, color_b, st(0.0, p.x));
	} else if (pattern == 9) {     // camo
		vec2 q = vec2(p.x + p.z * 0.7, p.y) * 9.0;
		float n = noise(q) * 0.65 + noise(q * 2.3 + 7.0) * 0.35;
		c = mix(c, color_b, st(0.52, n));
		c = mix(c, color_c, st(0.66, noise(q * 1.3 + 31.0)));
	} else if (pattern == 10) {    // fade (top colour into bottom colour)
		c = mix(color_b, color_a, smoothstep(PEL_Y - 0.1, SH_Y + 0.05, p.y));
	}
	return c;
}

vec3 trousers(vec3 p, float part) {
	vec3 c = color_a;
	float leg = step(2.5, part);
	if (pattern == 1) {            // outside-seam stripe
		float outer = abs(p.x) - 0.095;
		c = mix(c, color_c, band(0.045, 0.075, outer + (1.0 - leg) * 0.06));
	} else if (pattern == 2) {     // knee panels
		c = mix(c, color_b, leg * band(KNEE_Y - 0.07, KNEE_Y + 0.11, p.y));
	} else if (pattern == 3) {     // two-tone (lower legs)
		c = mix(c, color_b, leg * (1.0 - st(KNEE_Y - 0.02, p.y)));
		c = mix(c, color_c, leg * band(KNEE_Y - 0.035, KNEE_Y - 0.01, p.y));
	} else if (pattern == 4) {     // camo
		vec2 q = vec2(p.x + p.z * 0.7, p.y) * 8.0;
		float n = noise(q) * 0.65 + noise(q * 2.1 + 3.0) * 0.35;
		c = mix(c, color_b, st(0.52, n));
		c = mix(c, color_c, st(0.68, noise(q * 1.4 + 17.0)));
	}
	return c;
}

vec4 art(vec3 p) {
	float u = clamp((p.x + art_rect.x) / (2.0 * art_rect.x), 0.0, 1.0);
	// front (z < 0) is seen face-on, so the rider's right is on the left of that half
	u = p.z < 0.0 ? 0.5 * (1.0 - u) : 0.5 + 0.5 * u;
	float v = (art_rect.z - p.y) / (art_rect.z - art_rect.y);
	return texture(art_tex, vec2(clamp(u, 0.0005, 0.9995), clamp(v, 0.0, 1.0)));
}

void fragment() {
	vec3 p = vec3(UV.x, UV.y, UV2.x);
	vec3 c = pants ? trousers(p, UV2.y) : shirt(p, UV2.y);
	if (has_art) {
		vec4 a = art(p);
		c = mix(c, a.rgb, a.a);
	}
	ALBEDO = c;
	ROUGHNESS = roughness_value;
}
