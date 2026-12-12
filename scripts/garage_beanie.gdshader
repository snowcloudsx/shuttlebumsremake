shader_type spatial;
render_mode cull_disabled;
// Knit beanie (RiderSkin._beanie). UV = (round the head: 0.5 at the front, seam at the back;
// down from the crown: 0 top, 1 the bottom edge of the cuff). UV2.x = part: 0 crown, 1 cuff,
// 2 pom-pom. Rib knit in the normal, a soft fuzzy sheen, patterns, and the Garage artwork
// (GarageLook "beanie" layer) wrapped round in the same UV.

uniform vec3 color_a : source_color = vec3(0.12);           // body
uniform vec3 color_b : source_color = vec3(0.85, 0.3, 0.1); // cuff / stripes / pom
uniform int pattern = 0;        // 0 solid, 1 contrast cuff, 2 stripes, 3 cuff stripe
uniform sampler2D art_tex : source_color, filter_linear, repeat_enable;
uniform bool has_art = false;

const float CUFF_V = 0.70;      // where the turned-up cuff starts (matches RiderSkin._beanie)

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
float band(float lo, float hi, float v) {
	float w = fwidth(v) * 0.75 + 1e-4;
	return smoothstep(lo - w, lo + w, v) * (1.0 - smoothstep(hi - w, hi + w, v));
}

void fragment() {
	float part = UV2.x;
	vec2 uv = UV;
	vec3 c = color_a;
	if (part > 1.5) {
		c = color_b;                                  // pom-pom
	} else {
		if (pattern == 1 && uv.y > CUFF_V) c = color_b;
		if (pattern == 2) {
			float s = band(0.36, 0.44, uv.y) + band(0.52, 0.60, uv.y) + band(0.80, 0.88, uv.y);
			c = mix(c, color_b, clamp(s, 0.0, 1.0));
		}
		if (pattern == 3) c = mix(c, color_b, band(0.80, 0.90, uv.y));
	}
	// knit: vertical ribs on the cuff (2x2 rib), finer stocking stitch on the crown
	float ribs = part > 0.5 && part < 1.5 ? 96.0 : 130.0;
	float rx = uv.x * ribs;
	float rib = sin(rx * 6.2831853);
	float row = sin(uv.y * (part > 0.5 ? 70.0 : 120.0) * 6.2831853 + (fract(rx) > 0.5 ? 1.5 : 0.0));
	float fuzz = noise(uv * vec2(900.0, 500.0));
	if (part > 1.5) {
		rib = (noise(uv * 300.0) - 0.5) * 2.0;        // pom: fluffy, no ribs
		row = (noise(uv * 260.0 + 7.0) - 0.5) * 2.0;
	}
	if (has_art && part < 1.5) {
		vec4 a = texture(art_tex, uv);
		c = mix(c, a.rgb, a.a);
	}
	float shade = 0.86 + 0.10 * rib * (part > 1.5 ? 0.6 : 1.0) + 0.05 * row + 0.06 * (fuzz - 0.5);
	ALBEDO = c * shade;
	ROUGHNESS = 0.97;
	SPECULAR = 0.2;
	// rib and stitch bumps in the normal
	vec3 n = NORMAL;
	vec3 t = normalize(TANGENT);
	vec3 b = normalize(BINORMAL);
	n = normalize(n + t * cos(rx * 6.2831853) * 0.22 + b * row * 0.08);
	NORMAL = n;
	// fibres catching the light at glancing angles
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	ALBEDO += c * rim * 0.25;
}
