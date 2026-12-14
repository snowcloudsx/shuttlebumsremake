shader_type spatial;
render_mode cull_disabled;    // (the finger tubes' end caps face inward)
// Riding gloves (RiderSkin._glove). The mesh carries its rest-pose position in UV (x, y) and
// UV2.x (z), so the glove's panels are drawn on the hand itself and follow the fingers as they bend.
// Rest space: the wrist at y = WR_Y over x = +-SH_X, the grip (bar centre) GRIP_DROP below it,
// the bar along X, knuckles facing -Z, the palm +Z.
// Panels (like a real trail / DH glove): stretch fabric back of the hand with a padded knuckle
// strip, accordion ribs over each finger's knuckle, silicone dots on the fingertips, a suede palm
// with perforations, a ribbed elastic wrist, seams, and dark creases between the fingers.

uniform vec4 albedo_color : source_color = vec4(0.06, 0.06, 0.06, 1.0);   // Garage > gloves

const float SH_X = 0.19;
const float WR_Y = 0.84;
const float GRIP_DROP = 0.065;
const float FINGERS[3] = float[](0.017, -0.001, -0.0185);   // creases between the four fingers (along the bar, + = inside)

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

void fragment() {
	vec3 p = vec3(UV.x, UV.y, UV2.x);
	float s = p.x < 0.0 ? -1.0 : 1.0;
	vec3 g = vec3(SH_X * s, WR_Y - GRIP_DROP, 0.0);
	vec3 q = p - g;
	float along = -s * q.x;                         // along the bar, + toward the stem
	float phi = degrees(atan(-q.z, q.y));           // round the bar: 0 top, 90 front (knuckles), 180 under, -90 back (palm)
	float phi360 = phi < 0.0 ? phi + 360.0 : phi;
	float r = length(q.yz);
	bool finger = r < 0.034 && q.y < 0.022;          // the four fingers (and thumb) wrapped round the grip
	float palm_side = smoothstep(-0.004, 0.006, q.z);    // 1 on the palm (+Z), 0 on the back of the hand

	vec3 base = albedo_color.rgb;
	float lum = dot(base, vec3(0.3, 0.55, 0.15));
	// the contrast trim: grey on dark gloves, darker on light ones
	vec3 accent = lum < 0.25 ? mix(base, vec3(0.32), 0.75) : base * 0.42;
	vec3 suede = lum < 0.25 ? vec3(0.085, 0.08, 0.077) : mix(base, vec3(0.55, 0.52, 0.48), 0.35);

	vec3 c = base;
	float rough = 0.78;
	float h = 0.0;                                   // height for the bump (m-ish, scaled below)

	// fine fabric weave everywhere
	h += (vnoise(vec2(along, p.y) * 2600.0) - 0.5) * 0.25;

	if (!finger) {
		// back of the hand: padded knuckle strip across, a seam either side, a stretch panel above
		float knuckle = band(0.010, 0.026, q.y) * (1.0 - palm_side);
		c = mix(c, accent, knuckle * 0.85);
		h += knuckle * (0.6 + 0.4 * sin(along * 900.0));         // the pad, ridged per finger
		float seam = (band(0.0085, 0.0105, q.y) + band(0.0255, 0.0275, q.y)) * (1.0 - palm_side);
		c *= 1.0 - 0.35 * seam;
		h -= seam * 0.6;
		// stretch panel: a diagonal mesh texture over the back of the hand
		float mesh = band(0.028, 0.06, q.y) * (1.0 - palm_side);
		h += mesh * 0.35 * sin((along + q.y) * 1400.0) * sin((along - q.y) * 1400.0);
		// palm: suede, perforated, matte
		c = mix(c, suede, palm_side);
		rough = mix(rough, 0.93, palm_side);
		vec2 pc = fract(vec2(along, q.y) * 260.0) - 0.5;
		float perf = (1.0 - smoothstep(0.12, 0.2, length(pc))) * palm_side * band(0.01, 0.05, q.y);
		c *= 1.0 - 0.45 * perf;
		h -= perf * 0.7;
		// wrist: ribbed elastic cuff, the glove's own colour
		float wrist = smoothstep(0.052, 0.06, q.y);
		h += wrist * 0.5 * sin(q.y * 2200.0);
		rough = mix(rough, 0.7, wrist);
	} else {
		// fingers: accordion ribs over the knuckle (top / front of the curl)
		float ribs = band(20.0, 75.0, phi);
		h += ribs * 0.7 * sin(phi * 0.62);
		c = mix(c, accent, ribs * 0.35);
		// fingertips under the bar: silicone grip dots, lighter and glossier
		float tip = band(165.0, 225.0, phi360);
		vec2 dc = fract(vec2(along * 520.0, phi * 0.11)) - 0.5;
		float dot_ = (1.0 - smoothstep(0.14, 0.2, length(dc))) * tip;
		c = mix(c, lum < 0.25 ? vec3(0.2) : base * 0.6, dot_ * 0.7);
		rough = mix(rough, 0.35, dot_);
		h += dot_ * 0.6;
		// palm side of the fingers (round the back of the bar): suede like the palm
		float under = band(250.0, 330.0, phi360);
		c = mix(c, suede, under * 0.7);
		rough = mix(rough, 0.93, under);
	}
	// dark creases between the fingers
	for (int i = 0; i < 3; i++) {
		float crease = 1.0 - smoothstep(0.0, 0.0022, abs(along - FINGERS[i]));
		float on = finger ? 1.0 : band(-0.01, 0.012, q.y);
		c *= 1.0 - 0.55 * crease * on;
		h -= crease * on * 1.2;
	}

	// bump from the height field (screen-space derivatives: no tangents needed on this mesh)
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
	// fabric catches light softly at grazing angles
	RIM = 0.25;
	RIM_TINT = 0.5;
}
