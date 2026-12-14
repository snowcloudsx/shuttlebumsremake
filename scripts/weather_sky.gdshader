shader_type sky;
// Weather sky: time-of-day gradient, sun disc + glow, drifting fbm clouds, stars, haze
// and lightning flashes. All colours and amounts come from weather.gd.

uniform vec3 top_color : source_color = vec3(0.30, 0.48, 0.76);
uniform vec3 horizon_color : source_color = vec3(0.86, 0.98, 0.99);
uniform vec3 ground_color : source_color = vec3(0.80, 0.91, 0.96);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.88);
uniform float sun_size = 0.035;
uniform float sun_visible = 1.0;
uniform float cloud_cover = 0.15;
uniform vec3 cloud_lit : source_color = vec3(1.0);
uniform vec3 cloud_dark : source_color = vec3(0.6, 0.65, 0.72);
uniform vec2 cloud_offset = vec2(0.0);
uniform float stars = 0.0;
uniform float haze = 0.0;
uniform float flash = 0.0;
// Graphics style Real life: a brighter, whiter band along the horizon (the long path through the
// air), the sun a blinding disc in a wide halo (the bloom spreads it), not a painted dot
uniform float real = 0.0;
// Real life: photographed skies (Poly Haven HDRIs, CC0; Weather picks the two that fit the
// weather and time and blends them). Each is turned so its sun's bearing is the game sun's; its
// own sun is painted over (it sits at the wrong height) and its glare capped; the game draws the
// real sun on top. info = (sun u, sun v, gain, average luminance)
uniform float hdri_amt = 0.0;
uniform float hdri_mix = 0.0;
uniform sampler2D hdri_a : filter_linear, repeat_enable;
uniform sampler2D hdri_b : filter_linear, repeat_enable;
uniform vec4 hdri_info_a = vec4(0.6, 0.26, 1.0, 0.5);
uniform vec4 hdri_info_b = vec4(0.6, 0.26, 1.0, 0.5);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p, int octaves) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < octaves; i++) {
		v += a * noise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

vec3 hdri_at(sampler2D t, vec3 d, vec4 info, float game_az) {
	float sun_az = (info.x - 0.5) * TAU;
	float sun_el = (0.5 - info.y) * PI;
	float az = atan(d.x, -d.z) - game_az + sun_az;
	float el = asin(clamp(d.y, -1.0, 1.0));
	vec2 uv = vec2(az / TAU + 0.5, 0.5 - el / PI);
	vec3 c = textureLod(t, uv, 0.0).rgb;
	// its sun: patched with the sky a little to the side at the same height
	float da = az - sun_az;
	da -= TAU * round(da / TAU);
	float dist = length(vec2(da * cos(el), el - sun_el));
	float r = 0.13;
	float patch = 1.0 - smoothstep(r * 0.55, r, dist);
	if (patch > 0.0) {
		float shift = r * 1.7 / max(cos(el), 0.25) * (da >= 0.0 ? 1.0 : -1.0);
		c = mix(c, textureLod(t, vec2((az + shift) / TAU + 0.5, uv.y), 0.0).rgb, patch);
	}
	// and what's left of its glare, capped at a few times the sky's average
	float l = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float lim = info.w * 2.6;
	c *= lim / max(l, lim);
	return c * info.z;
}

void sky() {
	vec3 d = EYEDIR;
	float h = d.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), mix(0.45, 0.6, real)));
	} else {
		col = mix(horizon_color, ground_color, clamp(-h * 6.0, 0.0, 1.0));
	}
	vec3 sd = LIGHT0_DIRECTION;
	float sa = acos(clamp(dot(sd, d), -1.0, 1.0));
	float clear_sky = 1.0 - cloud_cover * 0.9;
	vec3 sun_add = vec3(0.0);
	if (LIGHT0_ENABLED) {
		float disk = 1.0 - smoothstep(sun_size * 0.75, sun_size, sa);
		float glow = exp(-sa * 7.0) * 0.45 + exp(-sa * 1.8) * 0.12;
		sun_add += sun_color * (disk * 3.0 + glow) * sun_visible * clear_sky;
		// forward scattering off haze and dust: a bright, wide aureole around the sun
		// (not in the sky-light cubemap: the sun already lights everything directly, and counted
		// again as sky light it filled every shadow in)
		if (!AT_CUBEMAP_PASS) {
			sun_add += sun_color * real * (disk * 40.0 + exp(-sa * 14.0) * 1.1 + exp(-sa * 3.0) * 0.18) * sun_visible
				* mix(clear_sky, 0.45, 0.35);
		}
	}
	if (stars > 0.001 && h > 0.0) {
		vec2 sp = d.xz / (h + 0.35) * 140.0;
		float s = step(0.9965, hash(floor(sp)));
		float twinkle = 0.6 + 0.4 * hash(floor(sp) + vec2(cloud_offset.x * 3.0));
		col += vec3(s * twinkle) * stars * smoothstep(0.0, 0.25, h) * clear_sky;
	}
	if (!AT_CUBEMAP_PASS && h > 0.0 && cloud_cover > 0.001 && hdri_amt < 0.999) {
		vec2 uv = d.xz / (h + 0.12) * 1.5 + cloud_offset;
		float n = fbm(uv, 4);
		float lo = 0.70 - cloud_cover * 0.62;
		float c = smoothstep(lo, lo + 0.22, n);
		c = max(c, smoothstep(0.78, 1.0, cloud_cover) * 0.95);
		// self-shadowing: denser parts and the side away from the sun are darker
		float lit = clamp(1.0 - (fbm(uv + sd.xz * 0.12, 2) - fbm(uv, 2)) * 4.0 - (n - lo) * 0.8, 0.0, 1.0);
		vec3 cc = mix(cloud_dark, cloud_lit, lit);
		cc += sun_color * exp(-sa * 3.0) * 0.35 * sun_visible;
		c *= smoothstep(0.0, 0.14, h);
		col = mix(col, cc, c);
	}
	if (hdri_amt > 0.001 && h > -0.06) {
		float gaz = atan(sd.x, -sd.z);
		vec3 hc = mix(hdri_at(hdri_a, d, hdri_info_a, gaz), hdri_at(hdri_b, d, hdri_info_b, gaz), hdri_mix);
		col = mix(col, hc, hdri_amt * smoothstep(-0.06, 0.01, h));
	}
	col += sun_add;
	col = mix(col, horizon_color, haze * pow(1.0 - clamp(abs(h), 0.0, 1.0), 2.0));
	col += horizon_color * real * 0.2 * exp(-abs(h) * 9.0) * (1.0 - hdri_amt);      // the same either side: no seam
	col += vec3(0.75, 0.8, 1.0) * flash;
	COLOR = col;
}
