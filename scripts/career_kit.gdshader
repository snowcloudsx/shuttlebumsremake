shader_type spatial;
// Career mode's buildings (career_kit.gd): one shader for every wall, roof and window. UV is metres
// on the surface, COLOR the paint (sRGB), `kind` what it's made of. Patterns fade out once they're
// finer than a pixel, so far walls don't shimmer.

uniform int kind = 0;      // 0 paint, 1 clapboard, 2 brick, 3 shingles, 4 glass, 5 corrugated metal, 6 boards, 7 concrete, 8 lit glass
uniform float wear : hint_range(0.0, 1.0) = 0.3;
uniform float glow = 0.0;

float hash(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

vec3 lin(vec3 c) {
	return mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, vec3(lessThan(c, vec3(0.04045))));
}

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = UV;
	vec2 fw = fwidth(uv) + 1e-5;
	vec3 c = lin(COLOR.rgb);
	float rough = 0.85;
	float metal = 0.0;
	float spec = 0.35;
	float bump_y = 0.0;
	float dirt = noise(uv * 0.7) * 0.6 + noise(uv * 3.1) * 0.4;
	vec3 em = vec3(0.0);
	if (kind == 1) {
		float w = 0.13;
		float y = uv.y / w;
		float f = fract(y);
		float a = 1.0 - smoothstep(0.15, 0.6, fw.y / w);
		float line = smoothstep(0.90, 1.0, f) * a;
		c *= mix(1.0, 0.93 + 0.1 * hash(vec2(floor(y), floor(uv.x / 3.1 + hash(vec2(floor(y), 3.0)) * 5.0))), a);
		c *= 1.0 - 0.55 * line;
		bump_y = (f < 0.90 ? 0.12 : -0.8) * a;
		// paint gone thin: grey wood under it
		float peel = smoothstep(0.62, 0.72, noise(uv * vec2(1.4, 7.0) + 3.0) * 0.6 + dirt * 0.4 + (wear - 0.5) * 0.5);
		c = mix(c, vec3(0.19, 0.175, 0.155), peel * wear * 0.9);
	} else if (kind == 2) {
		vec2 b = vec2(0.215, 0.075);
		vec2 q = uv / b;
		q.x += mod(floor(q.y), 2.0) * 0.5;
		vec2 f = fract(q);
		vec2 e = smoothstep(vec2(0.0), vec2(0.04, 0.10) + fw / b, f) * smoothstep(vec2(0.0), vec2(0.04, 0.10) + fw / b, 1.0 - f);
		float a = 1.0 - smoothstep(0.2, 0.7, fw.y / b.y);
		float m = mix(0.82, e.x * e.y, a);
		float h = hash(floor(q));
		c *= mix(1.0, 0.72 + 0.5 * h, a);
		c = mix(vec3(0.30, 0.28, 0.25), c, m);
		c *= 0.82 + 0.3 * dirt;
		rough = 0.92;
	} else if (kind == 3) {
		vec2 b = vec2(0.30, 0.14);
		vec2 q = uv / b;
		q.x += hash(vec2(floor(q.y), 7.0));
		vec2 f = fract(q);
		float a = 1.0 - smoothstep(0.2, 0.7, fw.y / b.y);
		float edge = smoothstep(0.86, 1.0, f.y) + (1.0 - smoothstep(0.0, 0.05, f.x)) * 0.6;
		c *= mix(1.0, 0.78 + 0.42 * hash(floor(q)), a);
		c *= 1.0 - 0.45 * clamp(edge, 0.0, 1.0) * a;
		c = mix(c, vec3(0.05, 0.065, 0.03), smoothstep(0.66, 0.86, dirt) * wear * 0.8);     // moss
		rough = 0.95;
	} else if (kind == 4 || kind == 8) {
		// a room behind it: dark, a paler blind or curtain, and the sky on the glass
		c *= 0.7 + 0.5 * noise(uv * 0.9 + floor(wpos.xz * 0.21));
		rough = 0.06 + 0.12 * dirt;
		spec = 0.75;
		if (kind == 8) {
			// a lit room: brightest up by the lamp, shelves and what's on them dark against it
			float shelf = hash(floor(vec2(uv.x * 5.3, uv.y * 2.3)) + 4.0);
			float item = step(0.42, shelf) * step(fract(uv.y * 2.3), 0.35 + 0.6 * shelf) * step(0.10, fract(uv.x * 5.3));
			float low = 1.0 - smoothstep(0.9, 1.7, uv.y);
			em = c * glow * mix(0.55, 1.15, smoothstep(0.0, 2.2, uv.y)) * (1.0 - 0.62 * item * low);
			c *= 0.35;
		}
	} else if (kind == 5) {
		float s = 0.5 + 0.5 * cos(uv.x * 6.2831853 / 0.09);
		float a = 1.0 - smoothstep(0.2, 0.7, fw.x / 0.09);
		c *= mix(0.85, 0.65 + 0.42 * s, a);
		float r = noise(vec2(uv.x * 2.3, uv.y * 0.35)) * 0.55 + noise(uv * 1.1 + 20.0) * 0.45;
		r = r * 0.7 + noise(uv * vec2(9.0, 1.6) + 7.0) * 0.3;
		float rust = smoothstep(0.52 - wear * 0.45, 0.98 - wear * 0.35, r);      // (it creeps: no hard edge)
		c = mix(c, vec3(0.150, 0.082, 0.052) * (0.6 + 0.9 * dirt), rust * 0.9);
		metal = 0.45 * (1.0 - rust);
		rough = mix(0.5, 0.95, rust);
	} else if (kind == 6) {
		float w = 0.14;
		float x = uv.x / w;
		float a = 1.0 - smoothstep(0.15, 0.6, fw.x / w);
		float f = fract(x);
		float gap = (1.0 - smoothstep(0.0, 0.05 + fw.x / w, f)) * a;
		float grain = noise(vec2(uv.x * 34.0 + floor(x) * 17.0, uv.y * 1.8));
		c *= mix(1.0, 0.8 + 0.35 * hash(vec2(floor(x), 2.0)), a) * (0.8 + 0.35 * grain);
		c *= 1.0 - 0.55 * gap;
		rough = 0.8;
	} else if (kind == 9) {
		// planed and varnished: long soft grain, no gaps
		float g = noise(vec2(uv.x * 3.0, uv.y * 42.0)) * 0.6 + noise(vec2(uv.x * 9.0, uv.y * 120.0)) * 0.4;
		c *= 0.84 + 0.26 * g;
		rough = 0.5;
	} else if (kind == 7) {
		c *= 0.82 + 0.3 * dirt + 0.08 * noise(uv * 28.0);
		rough = 0.95;
	} else {
		c *= 0.92 + 0.14 * dirt;
		rough = 0.7;
	}
	if (kind != 4 && kind != 8) {
		// splashed mud and damp up from the ground (UV2.y: metres over it)
		float low = 1.0 - smoothstep(0.05, 0.75, UV2.y + dirt * 0.35);
		c = mix(c, vec3(0.075, 0.055, 0.04), low * 0.7 * step(-50.0, UV2.y) * min(wear * 2.0, 1.0));
	}
	if (bump_y != 0.0) {
		NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(0.0, -bump_y * 0.5, 0.0, 0.0)).xyz);
	}
	c = mix(vec3(dot(c, vec3(0.3, 0.55, 0.15))), c, 0.70);     // (weathered: nothing here was painted lately)
	ALBEDO = c;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = spec;
	EMISSION = em;
}
