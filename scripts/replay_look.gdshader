shader_type canvas_item;
// Replay camera looks (RideReplay.LOOKS) and the lens settings (RideReplay lens panel), as one
// pass that draws the replay picture. The replay renders into its own buffer (a SubViewport,
// `src`), `supersample` times the picture's size when a lens enlarges the centre, so lenses stay
// sharp; this pass shrinks it back with a 4-tap filter. The rect is the picture (the full screen,
// or the phone / square strip), so it is in photos and videos too.
// look: 0 clean, 1 modern digital, 2 action cam, 3 vintage camcorder, 4 VHS, 5 16 mm film,
//       6 super 8, 7 black & white

uniform sampler2D src : filter_linear, repeat_disable;
uniform vec2 out_size = vec2(1920.0, 1080.0);  // the picture on screen, in pixels
uniform float supersample = 1.0;               // buffer size / out_size
uniform int look = 0;
uniform float distortion = 0.0;       // > 0 barrel / fisheye (corners go dark), < 0 old-cam curve (top / bottom bow in)
uniform float dist_scale = 1.0;       // zoom applied with the distortion (> 1 crops the dark edges away)
uniform float chroma = 0.0;           // chromatic aberration, 0..1
uniform float sharpen = 0.0;          // unsharp mask, 0..1
uniform float vignette = 0.0;         // dark, soft edges, 0..1
uniform float clock = 0.0;            // replay time (grain, tape noise follow the playhead)
// clip transitions (RideReplay._transition_state)
uniform sampler2D prev_tex : filter_linear, repeat_disable;  // the frame the last clip ended on
uniform float xfade = 0.0;            // crossfade: how much of prev_tex shows
uniform vec4 fade_color = vec4(0.0);  // dip to black / white: rgb, amount
uniform float whip = 0.0;             // whip pan: sideways smear, 0..1

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
vec3 sat(vec3 c, float s) { return mix(vec3(dot(c, vec3(0.299, 0.587, 0.114))), c, s); }
vec3 scurve(vec3 c, float k) { return mix(c, c * c * (3.0 - 2.0 * c), k); }

// The lens in picture space: the left and right edges stay put, so a barrel (k > 0) pushes the
// corners off the picture (a dark oval, like a full-frame fisheye) and k < 0 bows the top and
// bottom edges in (an old camcorder lens).
vec2 lens(vec2 uv, float aspect, float k) {
	vec2 d = uv - 0.5;
	vec2 da = vec2(d.x * aspect, d.y);
	float r2 = dot(da, da);
	float edge2 = 0.25 * aspect * aspect;
	// both stay monotonic (no fold-over) and keep the left / right edges where they are
	float f = k >= 0.0 ? (1.0 + k * r2) / (1.0 + k * edge2) : (1.0 - k * edge2) / (1.0 - k * r2);
	return 0.5 + d * f / dist_scale;
}

// Every read of the picture goes through one line of code inside plain loops (and textureLod, which
// lets the loops stay loops). Written out per look, browsers on Windows took 7 seconds to compile this,
// with the whole page frozen when the replay opened.
vec3 grab0(vec2 uv) {
	uv = clamp(uv, vec2(0.0005), vec2(0.9995));
	int n = supersample > 1.01 ? 4 : 1;
	vec2 q = n == 4 ? 0.25 / out_size : vec2(0.0);
	vec3 c = vec3(0.0);
	for (int i = 0; i < n; i++) {
		c += textureLod(src, uv + q * vec2((i & 1) == 0 ? -1.0 : 1.0, i < 2 ? -1.0 : 1.0), 0.0).rgb;
	}
	c /= float(n);
	if (xfade > 0.0) {
		c = mix(c, textureLod(prev_tex, uv, 0.0).rgb, xfade);
	}
	return c;
}
// the picture with the whip pan (smeared sideways and a little pushed along) and colour fringes
vec3 grab(vec2 uv) {
	int smear = whip > 0.0 ? 8 : 1;
	int fringe = chroma > 0.0 ? 3 : 1;         // red, green and blue each at their own size
	vec3 c = vec3(0.0);
	for (int i = 0; i < smear * fringe; i++) {
		int k = i % fringe;
		vec2 at = uv;
		vec3 part = vec3(1.0);
		if (fringe == 3) {
			at = 0.5 + (uv - 0.5) * (1.0 + 0.014 * chroma * float(1 - k));
			part = vec3(k == 0 ? 1.0 : 0.0, k == 1 ? 1.0 : 0.0, k == 2 ? 1.0 : 0.0);
		}
		if (smear == 8) {
			at.x += (float(i / fringe) / 7.0 - 0.5) * whip * 0.09 + whip * 0.03;
		}
		c += grab0(at) * part;
	}
	return c / float(smear);
}

void fragment() {
	vec2 res = out_size;
	float aspect = res.x / res.y;
	vec2 uv = UV;
	float tf = floor(clock * 24.0);                  // film / tape frames
	// gate weave (film) and a gentle tape wobble move the picture a touch
	if (look == 5 || look == 6) {
		float w = look == 6 ? 0.0018 : 0.0007;
		uv += (vec2(hash(vec2(tf, 1.0)), hash(vec2(tf, 2.0))) - 0.5) * w;
	}
	if (look == 4) {
		uv.x += (noise(vec2(uv.y * 6.0, clock * 3.0)) - 0.5) * 0.0012;
	}
	float pa = aspect;
	vec2 fuv = uv;
	if (distortion != 0.0 || dist_scale != 1.0) {
		fuv = lens(fuv, pa, distortion);
	}
	float inside = min(min(fuv.x, 1.0 - fuv.x), min(fuv.y, 1.0 - fuv.y));
	uv = fuv;
	vec3 c;
	// the taps each look needs: tape 3 + 5 in a row, sharpening / softening a cross of 5, else 1
	bool tape = look == 3 || look == 4;
	int taps = tape ? 8 : ((look == 1 || look == 2 || look == 8 || sharpen > 0.0) ? 5 : 1);
	vec2 px = 1.0 / res;
	float smear = look == 4 ? 1.4 : 0.8;
	float shift = look == 4 ? 0.0012 : 0.0005;
	vec3 m = vec3(0.0);                         // the picture (tape: its brightness)
	vec3 blur = vec3(0.0);                      // its surroundings (tape: its colour)
	for (int i = 0; i < taps; i++) {
		vec2 o = vec2(0.0);
		float wm = i == 0 ? 1.0 : 0.0;
		float wb = i == 0 ? 0.0 : 0.25;
		if (tape) {
			wm = i == 1 ? 0.5 : (i < 3 ? 0.25 : 0.0);
			wb = i < 3 ? 0.0 : 0.2;
			o.x = i < 3 ? px.x * smear * float(i - 1) : px.x * smear * 2.5 * float(i - 5) + shift;
		} else if (i > 0) {
			float way = (i & 1) == 0 ? -1.0 : 1.0;
			o = i < 3 ? vec2(px.x * way, 0.0) : vec2(0.0, px.y * way);
		}
		vec3 s = grab(uv + o);
		m += s * wm;
		blur += s * wb;
	}
	if (tape) {
		// tape: a little softer sideways, colour bleeding further than brightness (no blocky lines)
		float luma = dot(m, vec3(0.299, 0.587, 0.114));
		vec3 chr = blur - vec3(dot(blur, vec3(0.299, 0.587, 0.114)));
		c = vec3(luma) + chr * (look == 4 ? 0.85 : 0.95);
	} else if (look == 8) {
		// VX1000: a very little gaussian blur softens the picture
		c = m + (mix(m, blur, 0.45) - m) * (1.0 - sharpen);
	} else if (look == 1 || look == 2) {
		// clean glass and a touch of sharpening
		c = m + (m - blur) * ((look == 2 ? 0.3 : 0.15) + sharpen);
	} else if (sharpen > 0.0) {
		c = m + (m - blur) * sharpen;
	} else {
		c = m;
	}
	vec2 d = UV - 0.5;
	float vig = dot(d * vec2(aspect, 1.0), d * vec2(aspect, 1.0));
	float g = hash(floor(UV * res) + vec2(tf * 13.1, tf * 7.7)) - 0.5;
	if (look == 1) {
		// modern cinema / mirrorless: gentle filmic curve, teal shadows, warm skin and highlights
		c = scurve(c, 0.35);
		float l = dot(c, vec3(0.299, 0.587, 0.114));
		c += mix(vec3(-0.01, 0.012, 0.03), vec3(0.03, 0.012, -0.02), smoothstep(0.2, 0.75, l)) * 0.8;
		c = sat(c, 1.06);
		c *= 1.0 - vig * 0.25;
	} else if (look == 2) {
		// action cam: punchy, saturated, bright
		c = scurve(c * 1.05, 0.5);
		c = sat(c, 1.35);
		c *= 1.0 - vig * 0.12;
	} else if (look == 3) {
		// Hi8 camcorder: warm, lifted blacks, blooming whites, chroma noise
		c = sat(c, 0.85) * vec3(1.06, 1.0, 0.86) + vec3(0.04, 0.035, 0.03);
		c += smoothstep(0.7, 1.0, c) * 0.18;
		c += vec3(g * 0.04, (hash(floor(UV * res) + tf * 3.1) - 0.5) * 0.02, g * -0.03);
		c *= 1.0 - vig * 0.35;
	} else if (look == 4) {
		// VHS: washed out, a touch soft, light noise and scanlines, a thin tracking band at the bottom
		c = sat(c, 0.72) * vec3(1.02, 0.98, 1.05) + vec3(0.045);
		c = mix(c, vec3(dot(c, vec3(0.33))), 0.08);
		c *= 0.975 + 0.025 * sin(UV.y * res.y * 3.14159);
		c += g * 0.06;
		float bottom = smoothstep(0.965, 1.0, UV.y);
		c = mix(c, c * 0.6 + vec3(hash(vec2(floor(UV.y * res.y), tf))) * 0.35, bottom * step(0.6, noise(vec2(UV.x * 12.0, tf))));
		float sweep = smoothstep(0.003, 0.0, abs(fract(UV.y - clock * 0.08) - 0.5));
		c += sweep * 0.1;
		c *= 1.0 - vig * 0.3;
	} else if (look == 5) {
		// 16 mm: warm, soft roll-off, fine grain
		c = scurve(c, 0.25) * vec3(1.05, 1.0, 0.9);
		c = mix(c, vec3(0.09, 0.07, 0.05) + c * 0.92, 0.5);
		c += g * 0.07;
		c *= 1.0 - vig * 0.45;
	} else if (look == 6) {
		// super 8: heavy grain, warm, faded, flickering, round dark corners and dust
		c = sat(c, 0.8) * vec3(1.12, 1.0, 0.78) + vec3(0.06, 0.04, 0.0);
		c *= 0.94 + 0.06 * hash(vec2(tf, 5.0));
		c += g * 0.14;
		float speck = step(0.99985, hash(floor(UV * res / 2.0) + tf * 3.7));
		c = mix(c, vec3(0.05), speck);
		c *= 1.0 - smoothstep(0.12, 0.42, vig) * 0.75;
	} else if (look == 8) {
		// VX1000 (90s skate / BMX videos), the classic edit recipe: desaturated a bit, a little film
		// grain, a touch more yellow (LAB "more yellow"), a very little sepia; 4:3 and the wide
		// "spherize" come from the VX fisheye lens
		c = sat(c, 0.82);
		c += vec3(0.022, 0.016, -0.03);
		float l8 = dot(c, vec3(0.299, 0.587, 0.114));
		c = mix(c, vec3(l8) * vec3(1.07, 0.98, 0.8), 0.12);
		c = scurve(c, 0.15);
		c += g * 0.045;
		c *= 1.0 - vig * 0.2;
	} else if (look == 7) {
		// black & white: contrasty, a little grain
		float l = dot(c, vec3(0.3, 0.59, 0.11));
		l = mix(l, l * l * (3.0 - 2.0 * l), 0.6);
		c = vec3(l) + g * 0.06;
		c *= 1.0 - vig * 0.35;
	}
	if (vignette > 0.0) {
		// darkens towards the picture's edge (with a fisheye: towards its dark oval)
		vec2 q = (fuv - 0.5) * vec2(pa, 1.0);
		float rr = dot(q, q) / (0.25 * pa * pa + 0.25);
		c *= 1.0 - vignette * smoothstep(0.25, 1.0, rr) * 0.75;
		c *= mix(1.0, smoothstep(0.0, 0.09, inside), vignette);
	}
	// off the lens / outside the phone frame: black, with a soft edge
	c *= smoothstep(0.0, 0.004, inside);
	c = mix(c, fade_color.rgb, fade_color.a);
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
