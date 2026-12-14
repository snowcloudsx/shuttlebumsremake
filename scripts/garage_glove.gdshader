shader_type spatial;
render_mode cull_disabled;    // the cuff is open at the forearm
// Riding gloves on the real (MakeHuman) hands: assets/rider/rider_hands.res, baked by
// tools/bake_rider_hands.gd. COLOR marks the parts: r = finger / thumb (1) or hand (0), g = palm
// side (1) or back (0), b = finger segment (0.33 / 0.66 / 1.0), a = thumb. UV / UV2.x hold the
// rest-pose position, so the panels stay put on the hand as it moves.
// Rest space: the wrist at y = WR_Y over x = +-SH_X, the bar (along X) GRIP_DROP below it.
// Panels, like a real trail / DH glove: stretch back with a padded knuckle strip, accordion ribs
// over the finger knuckles, silicone grip dots on the fingertips, a suede perforated palm, and a
// ribbed elastic cuff.

uniform vec4 albedo_color : source_color = vec4(0.06, 0.06, 0.06, 1.0);   // Garage > gloves

const float SH_X = 0.19;
const float WR_Y = 0.84;
const float GRIP_DROP = 0.065;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// anti-aliased band: 1 inside [lo, hi]
float band(float lo, float hi, float v) {
	float w = fwidth(v) * 0.75 + 1e-6;
	return smoothstep(lo - w, lo + w, v) * (1.0 - smoothstep(hi - w, hi + w, v));
}

varying vec4 part;
void vertex() {
	part = COLOR;
}

void fragment() {
	vec3 p = vec3(UV.x, UV.y, UV2.x);
	float s = p.x < 0.0 ? -1.0 : 1.0;
	vec3 q = p - vec3(SH_X * s, WR_Y - GRIP_DROP, 0.0);
	float along = -s * q.x;                         // along the bar, + toward the stem
	float phi = atan(-q.z, q.y);                     // round the bar
	float rad = length(q.yz);                        // distance from the bar's axis
	float finger = step(0.5, part.r);
	float palm = smoothstep(0.3, 0.7, part.g);
	float seg = part.b;

	vec3 base = albedo_color.rgb;
	float lum = dot(base, vec3(0.3, 0.55, 0.15));
	// trim: grey on dark gloves, darker on light ones
	vec3 accent = lum < 0.25 ? mix(base, vec3(0.30), 0.7) : base * 0.45;
	vec3 suede = lum < 0.25 ? vec3(0.085, 0.08, 0.077) : mix(base, vec3(0.55, 0.52, 0.48), 0.35);

	vec3 c = base;
	float rough = 0.78;
	float h = (vnoise(vec2(along, p.y + p.z) * 2400.0) - 0.5) * 0.25;   // fine weave

	// palm (the hand and the inside of the fingers): suede, matte, perforated on the hand
	c = mix(c, suede, palm);
	rough = mix(rough, 0.93, palm);
	vec2 pc = fract(vec2(along, p.y) * 240.0) - 0.5;
	float perf = (1.0 - smoothstep(0.12, 0.2, length(pc))) * palm * (1.0 - finger);
	c *= 1.0 - 0.45 * perf;
	h -= perf * 0.7;

	// back of the hand: a padded strip over the knuckles, a seam above it, a stretch panel
	float back = (1.0 - palm) * (1.0 - finger);
	float kn = band(0.0, 0.03, q.y) * back;
	c = mix(c, accent, kn * 0.85);
	h += kn * (0.6 + 0.4 * sin(along * 900.0));
	float seam = band(0.03, 0.033, q.y) * back;
	c *= 1.0 - 0.4 * seam;
	h -= seam * 0.7;
	float mesh = back * step(0.033, q.y);
	h += mesh * 0.12 * sin((along + p.y) * 1800.0) * sin((along - p.y) * 1800.0);

	// backs of the fingers: a few accordion ribs over the middle knuckle
	float ribs = finger * (1.0 - palm) * step(0.5, seg) * step(seg, 0.7) * (1.0 - part.a);
	h += ribs * 0.35 * sin(phi * 70.0);
	c = mix(c, accent, ribs * 0.15);
	// fingertips: silicone grip dots
	float tip = finger * step(0.9, seg);
	vec2 dc = fract(vec2(along * 520.0, phi * 9.0)) - 0.5;
	float dots = (1.0 - smoothstep(0.14, 0.2, length(dc))) * tip;
	c = mix(c, lum < 0.25 ? vec3(0.22) : base * 0.6, dots * 0.75);
	rough = mix(rough, 0.35, dots);
	h += dots * 0.6;

	// cuff: ribbed elastic above the wrist in the glove's own colour, a contrast band at the edge
	float cuff = smoothstep(WR_Y + 0.025, WR_Y + 0.035, p.y);
	c = mix(c, base, cuff);
	h = mix(h, 0.5 * sin(p.y * 2200.0), cuff);
	c = mix(c, accent, band(WR_Y + 0.05, WR_Y + 0.058, p.y) * 0.9);
	rough = mix(rough, 0.7, cuff);

	// bump from the height field (screen-space derivatives: no tangents needed)
	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	float dhx = dFdx(h);
	float dhy = dFdy(h);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * 0.0009);

	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = 0.35;
	RIM = 0.25;
	RIM_TINT = 0.5;
}
