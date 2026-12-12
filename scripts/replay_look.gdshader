shader_type canvas_item;
// Replay camera looks (RideReplay.LOOKS) and the lens settings (RideReplay lens panel), as one
// full-screen pass over the rendered frame (so it is in photos and videos too).
// look: 0 clean, 1 modern digital, 2 action cam, 3 vintage camcorder, 4 VHS, 5 16 mm film,
//       6 super 8, 7 black & white

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform int look = 0;
uniform float distortion = 0.0;       // > 0 barrel / fisheye (corners go dark), < 0 old-cam curve (top / bottom bow in)
uniform float dist_scale = 1.0;       // zoom applied with the distortion (> 1 crops the dark edges away)
uniform float chroma = 0.0;           // chromatic aberration, 0..1
uniform float pixelate = 0.0;         // pixel size in 1080p pixels (0 = off)
uniform float sharpen = 0.0;          // unsharp mask, 0..2
uniform float vignette = 0.0;         // dark, soft edges, 0..1
uniform float frame_aspect = 0.0;     // 0 full screen, else width / height of the picture (9:16 phone)
uniform float clock = 0.0;            // replay time (grain, tape noise follow the playhead)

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

vec3 grab1(vec2 uv) { return textureLod(screen_tex, clamp(uv, vec2(0.001), vec2(0.999)), 0.0).rgb; }
vec3 grab(vec2 uv) {
	if (chroma <= 0.0) {
		return grab1(uv);
	}
	vec2 d = uv - 0.5;
	float s = 0.014 * chroma;
	return vec3(grab1(0.5 + d * (1.0 + s)).r, grab1(uv).g, grab1(0.5 + d * (1.0 - s)).b);
}

void fragment() {
	vec2 res = 1.0 / SCREEN_PIXEL_SIZE;
	float aspect = res.x / res.y;
	vec2 uv = SCREEN_UV;
	if (pixelate > 0.0) {
		vec2 px = vec2(max(pixelate * res.y / 1080.0, 1.0)) / res;
		uv = (floor(uv / px) + 0.5) * px;
	}
	float tf = floor(clock * 24.0);                  // film / tape frames
	// gate weave (film) and tape wobble move the picture a touch
	if (look == 5 || look == 6) {
		float w = look == 6 ? 0.0025 : 0.0009;
		uv += (vec2(hash(vec2(tf, 1.0)), hash(vec2(tf, 2.0))) - 0.5) * w;
	}
	if (look == 4) {
		float band = smoothstep(0.0, 0.04, abs(fract(uv.y * 0.7 - clock * 0.11) - 0.5) - 0.44);
		uv.x += (noise(vec2(uv.y * 40.0, clock * 9.0)) - 0.5) * 0.0028 + band * 0.008 * sin(uv.y * 300.0 + clock * 50.0);
	}
	// picture space: the phone frame is a 9:16 strip in the middle, the lens works inside it
	float pa = frame_aspect > 0.0 ? frame_aspect : aspect;
	float fx = (uv.x - 0.5) * aspect / pa + 0.5;
	vec2 fuv = vec2(fx, uv.y);
	if (distortion != 0.0 || dist_scale != 1.0) {
		fuv = lens(fuv, pa, distortion);
	}
	float inside = min(min(fuv.x, 1.0 - fuv.x), min(fuv.y, 1.0 - fuv.y));
	uv = vec2((fuv.x - 0.5) * pa / aspect + 0.5, fuv.y);
	vec3 c;
	if (look == 3 || look == 4) {
		// tape: fewer lines, smeared sideways, colour bleeding further than brightness
		float lines = look == 4 ? 240.0 : 400.0;
		vec2 q = vec2(uv.x, (floor(uv.y * lines) + 0.5) / lines);
		float smear = look == 4 ? 2.2 : 1.2;
		vec3 y = vec3(0.0);
		for (int i = -2; i <= 2; i++) {
			y += grab(q + vec2(float(i) * smear / res.x * 1.5, 0.0));
		}
		y /= 5.0;
		vec3 ch = vec3(0.0);
		for (int i = -3; i <= 3; i++) {
			ch += grab(q + vec2(float(i) * smear * 3.0 / res.x * 1.5 + (look == 4 ? 0.003 : 0.0012), 0.0));
		}
		ch /= 7.0;
		float luma = dot(y, vec3(0.299, 0.587, 0.114));
		vec3 chr = ch - vec3(dot(ch, vec3(0.299, 0.587, 0.114)));
		c = vec3(luma) + chr * (look == 4 ? 0.8 : 0.95);
	} else if (look == 1 || look == 2) {
		// clean glass and a touch of sharpening
		vec2 px = 1.0 / res;
		vec3 m = grab(uv);
		vec3 blur = (grab(uv + vec2(px.x, 0)) + grab(uv - vec2(px.x, 0)) + grab(uv + vec2(0, px.y)) + grab(uv - vec2(0, px.y))) * 0.25;
		c = m + (m - blur) * ((look == 2 ? 0.7 : 0.35) + sharpen);
	} else if (sharpen > 0.0) {
		vec2 px = 1.0 / res;
		vec3 m = grab(uv);
		vec3 blur = (grab(uv + vec2(px.x, 0)) + grab(uv - vec2(px.x, 0)) + grab(uv + vec2(0, px.y)) + grab(uv - vec2(0, px.y))) * 0.25;
		c = m + (m - blur) * sharpen;
	} else {
		c = grab(uv);
	}
	vec2 d = SCREEN_UV - 0.5;
	float vig = dot(d * vec2(aspect, 1.0), d * vec2(aspect, 1.0));
	float g = hash(SCREEN_UV * res + vec2(tf * 13.1, tf * 7.7)) - 0.5;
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
		c += vec3(g * 0.05, (hash(SCREEN_UV * res * 0.5 + tf) - 0.5) * 0.03, g * -0.04);
		c *= 1.0 - vig * 0.35;
	} else if (look == 4) {
		// VHS: washed out, soft, noisy, scanlines, tracking noise at the bottom
		c = sat(c, 0.7) * vec3(1.02, 0.98, 1.05) + vec3(0.05);
		c = mix(c, vec3(dot(c, vec3(0.33))), 0.1);
		float scan = 0.9 + 0.1 * sin(SCREEN_UV.y * res.y * 3.14159);
		c *= scan;
		c += g * 0.09;
		float bottom = smoothstep(0.93, 1.0, SCREEN_UV.y);
		c = mix(c, vec3(hash(vec2(SCREEN_UV.y * 200.0, tf))) * 0.8, bottom * step(0.55, noise(vec2(SCREEN_UV.x * 30.0, tf))));
		float sweep = smoothstep(0.004, 0.0, abs(fract(SCREEN_UV.y - clock * 0.08) - 0.5));
		c += sweep * 0.25 * hash(vec2(SCREEN_UV.x * 80.0, tf));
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
		float speck = step(0.99975, hash(floor(SCREEN_UV * res / 4.0) + tf * 3.7));
		c = mix(c, vec3(0.05), speck);
		c *= 1.0 - smoothstep(0.12, 0.42, vig) * 0.75;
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
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
