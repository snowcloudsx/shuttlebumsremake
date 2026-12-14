shader_type spatial;
// Terrain ground (Terrain._mat). Grass colour comes per vertex (COLOR, sRGB); the dirt amount
// and the colour noise come in UV (x = dirt 0..1, y = noise). Everything is mixed per pixel:
//  - the tread edge is a worn, ragged line (world-space noise moves the cut-off), not a painted
//    stripe; grass clumps creep into the tread near the edge and kicked-out loose dirt speckles
//    the verge; the dark loam band breaks up the same way (day2video3 #9)
//  - the tread has darker compacted patches, a smoother riding line, fine grain and pebbles
//  - grass gets a little large-scale mottling
// Fine detail fades out with distance (metres per pixel), so nothing shimmers far away.
// Packed sand (day2video3 dirt-jump park, editor #5): UV.x above 1 is dirt -> sand (2 = all
// sand), painted by the Workshop's "packed sand" surface. Pale beige with darker compressed
// patches and fine grain, ending in a worn darker band where it meets the dirt / loam.
// Works on gl_compatibility / web (only fwidth, no textures).

uniform vec3 dirt_color : source_color = vec3(0.66, 0.50, 0.38);
uniform vec3 dirt_dark : source_color = vec3(0.50, 0.37, 0.25);
uniform vec3 loam_color : source_color = vec3(0.27, 0.23, 0.18);
uniform vec3 sand_color : source_color = vec3(0.76, 0.68, 0.54);
uniform vec3 sand_dark : source_color = vec3(0.63, 0.54, 0.42);
uniform float sand_edge = 0.3;     // sand amount (UV.x - 1) where the sand surface starts
uniform float edge = 0.56;         // dirt amount where the pale tread starts
// editor: height contour lines every contour_step metres (bold every 5th); 0 = off
// dappled canopy light (CanopyLight): shade mask under trees (2 m texels over the terrain),
// strength from the sun (0 = off), leaf sway speed from the wind
uniform sampler2D canopy_tex : filter_linear, hint_default_black, repeat_disable;
uniform float canopy_amt = 0.0;
uniform float canopy_time = 0.0;
uniform float canopy_wind = 0.4;
uniform float contour_alpha = 0.0;
uniform float contour_step = 0.5;
// map ground: 0 grass (Green Hills / Ridgelands), 1 badlands clay, 2 forest floor
uniform int ground_kind = 0;
uniform float realism = 0.0;       // Graphics style: 1 = Realistic (surface bumps, grass breakup)
// Graphics style Real life: photo-scanned ground (Poly Haven, CC0; Graphics.REAL_TEX). The map's
// own colours still steer them a little, so each map keeps its look
uniform float photo = 0.0;
uniform float grass_field = 0.0;   // RealGrass is on (1): darken the ground under its blades
uniform float grass_radius = 20.0;
uniform sampler2D ph_grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_grass_b : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_dirt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_loam : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_grass_a_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_grass_b_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_dirt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ph_loam_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D noise_table : filter_linear, repeat_enable;     // Graphics.noise_table()
uniform sampler2D bump_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;   // sharp at low angles (trail ahead)   // Graphics.bump_texture()
// WeatherGround: how wet the ground is, how far the puddles have filled, settled snow, rain now
global uniform float weather_wet;
global uniform float weather_puddle;
global uniform float weather_snow;
global uniform float weather_rain;
// WeatherField: waves on the puddles near the rider, and how packed the snow is (ruts)
global uniform sampler2D weather_wave_tex : filter_linear, repeat_enable;    // 64 x 64, 0.2 m cells, wrapped
global uniform sampler2D weather_pack_tex : filter_linear, repeat_enable;    // 128 x 128, 0.25 m cells, wrapped
global uniform vec2 weather_field_at;
global uniform vec2 weather_pack_origin;
varying float world_y;
varying vec2 world_xz;
varying vec3 world_n;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// value noise from one bilinear read of a 256x256 table of random values (Graphics.noise_table):
// sampling at the cell corner plus the smoothstep-shaped offset gives the same smooth value
// noise the four-hash version made, at a fraction of the cost (it was most of this shader's time)
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return textureLod(noise_table, (i + u + 0.5) * (1.0 / 256.0), 0.0).r;
}

// rotated lookups: value noise sits on a square lattice; turning each layer hides it
float rnoise(vec2 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vnoise(vec2(c * p.x - s * p.y, s * p.x + c * p.y));
}

// where water collects (WeatherGround.puddle_noise() is the same sum on the CPU: keep in step)
float puddle_noise(vec2 p) {
	return 0.65 * vnoise(p * 0.31 + vec2(13.0, 47.0)) + 0.35 * vnoise(p * 0.93 + vec2(71.0, 5.0));
}

float fbm(vec2 p) {
	return 0.62 * rnoise(p, 0.5) + 0.38 * rnoise(p * 2.13 + vec2(17.3, 9.1), 1.9);
}

// small round pebbles at random spots in a `cells`-per-metre grid; `amount` = share of cells
float pebbles(vec2 p, float cells, float amount) {
	vec2 q = p * cells;
	vec2 c = floor(q);
	vec2 o = vec2(hash12(c + 3.1), hash12(c + 7.7)) * 0.5 + 0.25;
	float r = 0.12 + 0.1 * hash12(c + 1.3);
	float d = length(fract(q) - o);
	return (1.0 - smoothstep(r * 0.6, r, d)) * step(1.0 - amount, hash12(c + 5.9));
}

// a photo texture tiled every `s` metres, with a second, larger and turned copy blended in by a
// slow noise so the repeat never lines up
vec3 ptex(sampler2D t, vec2 p, float s, float mixer) {
	vec3 a = texture(t, p / s).rgb;
	vec2 q = mat2(vec2(0.454, 0.891), vec2(-0.891, 0.454)) * p / (s * 2.3) + vec2(0.31, 0.77);
	vec3 b = texture(t, q).rgb;
	return mix(a, b, smoothstep(0.3, 0.7, mixer) * 0.65);
}

// its average colour (the smallest mip)
vec3 pavg(sampler2D t) {
	return textureLod(t, vec2(0.5), 12.0).rgb;
}

// photo detail in the map's colour: `keep` of the map's own palette, the rest the photo's colour
vec3 photo_tint(vec3 tex, vec3 avg, vec3 palette, float keep) {
	vec3 tinted = tex * palette / max(avg, vec3(0.02));
	return mix(tex, tinted, keep);
}

void vertex() {
	vec4 w = MODEL_MATRIX * vec4(VERTEX, 1.0);
	world_y = w.y;
	world_xz = w.xz;
	world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

// distance to the nearest edge of a jittered cell pattern (0 on a crack), cells ~1/scale m
float cracks(vec2 p) {
	vec2 c = floor(p);
	vec2 f = fract(p);
	float d1 = 8.0;
	float d2 = 8.0;
	for (int j = -1; j <= 1; j++) {
		for (int i = -1; i <= 1; i++) {
			vec2 o = vec2(float(i), float(j));
			vec2 r = o + vec2(hash12(c + o), hash12(c + o + 19.7)) * 0.8 + 0.1 - f;
			float d = dot(r, r);
			if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
		}
	}
	return sqrt(d2) - sqrt(d1);
}

void fragment() {
	vec3 grass = COLOR.rgb;
	float dd = min(UV.x, 1.0);
	float sd = clamp(UV.x - 1.0, 0.0, 1.0);
	float v = UV.y;
	vec2 wp = world_xz;
	// metres per pixel: fade detail smaller than a few pixels
	float mpp = max(length(fwidth(wp)), 1e-4);
	float fade_mid = 1.0 - smoothstep(0.08, 0.35, mpp);    // ~25 cm features
	float fade_fine = 1.0 - smoothstep(0.02, 0.08, mpp);   // ~5-10 cm grain, pebbles
	// grass: soft large-scale mottling
	grass *= 0.9 + 0.2 * fbm(wp * 0.21);
	if (realism > 0.0) {
		// clumpy, a little olive and uneven, instead of one flat lawn green
		float clump = rnoise(wp * 1.35 + vec2(7.0, 2.0), 0.4);
		float blades = mix(0.5, rnoise(wp * 7.5, 1.7), fade_mid);
		float lum = dot(grass, vec3(0.3, 0.55, 0.15));
		vec3 olive = vec3(lum) * vec3(1.06, 1.0, 0.72);
		vec3 g2 = mix(grass, olive, 0.18 + 0.22 * smoothstep(0.55, 0.8, clump));
		g2 *= 0.8 + 0.3 * clump + 0.16 * (blades - 0.5);
		grass = mix(grass, g2, realism);
	}
	float flat_g = smoothstep(0.75, 0.95, world_n.y);
	float mixer = fbm(wp * 0.06 + vec2(5.0, 9.0));
	float gmix = smoothstep(0.5, 0.8, fbm(wp * 0.035 + vec2(3.0, 1.0))) * 0.7;   // mostly the green one
	float tread_k = 0.0;                                  // 0 grass .. 1 ridden dirt (for the normals)
	if (photo > 0.0 && ground_kind != 1) {
		vec3 g;
		vec3 ga;
		if (ground_kind == 2) {
			g = ptex(ph_loam, wp, 2.2, mixer);
			ga = pavg(ph_loam);
		} else {
			g = mix(ptex(ph_grass_a, wp, 2.4, mixer), ptex(ph_grass_b, wp, 3.2, mixer), gmix);
			ga = mix(pavg(ph_grass_a), pavg(ph_grass_b), gmix);
		}
		// the photo's detail, in a living green: the map's colour, a little calmer than the
		// cartoon palette (the photos alone read as dry, leaf-littered ground)
		float gl = dot(grass, vec3(0.3, 0.55, 0.15));
		vec3 calm = mix(vec3(gl), grass, 0.8) * vec3(0.92, 1.0, 0.85);
		grass = mix(grass, photo_tint(g, ga, calm, 0.75), photo);
		if (ground_kind == 0) {
			// a hillside isn't one lawn: big patches of lusher and drier grass (~80 m and ~25 m)
			float m1 = fbm(wp * 0.012 + vec2(17.0, 3.0));
			float m2 = fbm(wp * 0.04 + vec2(2.0, 29.0));
			float dryness = smoothstep(0.35, 0.75, m1 * 0.65 + m2 * 0.35) * 0.7;
			float gl2 = dot(grass, vec3(0.3, 0.55, 0.15));
			vec3 lush = grass * vec3(0.74, 0.9, 0.62);
			vec3 dried = mix(grass, vec3(gl2) * vec3(1.1, 1.02, 0.76), 0.35);
			grass = mix(grass, mix(lush, dried, dryness), photo);
			// steep faces: the turf thins and earth shows through
			float steep = (1.0 - smoothstep(0.62, 0.86, world_n.y)) * (0.45 + 0.55 * m2);
			vec3 earth = photo_tint(ptex(ph_loam, wp, 2.2, mixer), pavg(ph_loam), vec3(0.30, 0.25, 0.19), 0.5);
			grass = mix(grass, earth, steep * 0.6 * photo);
			// the grass photo once more at a large scale: texture that still reads from far away
			vec3 big = texture(ph_grass_b, wp / 23.0).rgb;
			float bl = dot(big, vec3(0.3, 0.55, 0.15)) / max(dot(pavg(ph_grass_b), vec3(0.3, 0.55, 0.15)), 0.02);
			grass *= mix(1.0, clamp(bl, 0.6, 1.4), 0.45 * photo);
			// terracettes: steep grass hillsides creep into narrow steps along the contours (the
			// sheep-track lines on real hills), wavering, broken up, darker on the risers
			float tsteep = smoothstep(0.93, 0.8, world_n.y) * smoothstep(0.5, 0.62, world_n.y);
			if (tsteep > 0.0) {
				float th = world_y * 1.25 + fbm(wp * 0.07 + vec2(41.0, 7.0)) * 2.2;
				float riser = smoothstep(0.55, 0.92, fract(th)) * smoothstep(0.35, 0.6, fbm(wp * 0.05 + vec2(3.0, 61.0)));
				grass *= 1.0 - 0.22 * riser * tsteep * photo;
			}
			// under the grass blades round the camera (RealGrass): the shaded ground between
			// them, darker and deeper green, fading out with the blades
			float gd = length(wp - CAMERA_POSITION_WORLD.xz);
			float under = (1.0 - smoothstep(grass_radius * 0.3, grass_radius, gd)) * grass_field;
			grass = mix(grass, grass * vec3(0.55, 0.62, 0.5), under * photo);
		}
	}
	if (ground_kind == 1) {
		// badlands clay: thin strata lines, rain streaks down the steep faces, cracked mud on flats
		float strata = rnoise(vec2(world_y * 2.6, fbm(wp * 0.05) * 3.0), 0.0);
		grass *= 0.95 + 0.08 * strata;
		vec2 hn = world_n.xz;
		float hl = length(hn);
		vec2 dn = hl > 0.05 ? hn / hl : vec2(1.0, 0.0);
		float across = dot(wp, vec2(-dn.y, dn.x));
		float streak = fbm(vec2(across * 1.6, world_y * 0.12));
		grass *= mix(1.0, 0.88 + 0.22 * streak, (1.0 - flat_g) * fade_mid);
		// warp the lattice so the plates are irregular, and only crack where the patch noise says
		vec2 cw = wp * 2.6 + vec2(fbm(wp * 0.9), fbm(wp * 0.9 + 7.3)) * 1.2;
		float cr = cracks(cw);
		float where = smoothstep(0.35, 0.6, fbm(wp * 0.08 + vec2(3.0, 11.0)));
		float crack = (1.0 - smoothstep(0.0, 0.05 + 0.04 * (1.0 - fade_fine), cr)) * flat_g * fade_fine * where;
		grass = mix(grass, grass * 0.74, crack * 0.6);
		grass *= 1.0 + 0.04 * (1.0 - smoothstep(0.0, 0.25, cr)) * flat_g * where;   // cupped plates catch light
	} else if (ground_kind == 2) {
		// forest floor: needle litter grain, dark twigs and pale specks
		float g1 = mix(0.5, rnoise(wp * 9.0, 1.2), fade_fine);
		grass *= 0.86 + 0.28 * g1;
		float twig = pebbles(wp * vec2(1.0, 3.0) + 7.1, 3.0, 0.25) * fade_fine;
		grass = mix(grass, grass * 0.55, twig * 0.6);
		float speck = pebbles(wp + vec2(3.3, 1.9), 6.0, 0.08) * fade_fine;
		grass = mix(grass, vec3(0.62, 0.58, 0.48), speck * 0.5);
	}
	vec3 col = grass;
	// near 0 the field is exactly zero on whole triangles: keep every transition at mid values
	if (dd > 0.001) {
		float n_big = fbm(wp * 0.85);                       // ~1 m wander of the edge
		float n_mid = rnoise(wp * 3.9 + vec2(5.2, 1.7), 2.4);    // ~25 cm raggedness
		float e = edge + (n_big - 0.5) * 0.24 + (n_mid - 0.5) * 0.10 * fade_mid;
		// loam band: shares the wander so it hugs the ragged edge, breaks into patches outward
		float loam_in = 0.20 + (n_big - 0.5) * 0.16 + (rnoise(wp * 2.3, 0.9) - 0.5) * 0.10;
		vec3 loam = mix(loam_color, dirt_dark, v * 0.3 + 0.25 * rnoise(wp * 1.7, 1.3));
		if (photo > 0.0) {
			vec3 pl = photo_tint(ptex(ph_loam, wp, 2.0, mixer), pavg(ph_loam), loam, 0.2);
			loam = mix(loam, mix(vec3(dot(pl, vec3(0.3, 0.55, 0.15))), pl, 0.75) * 0.9, photo);   // dark soil, not orange
		}
		// grass ends at a crisp, tufty line (not a smear across the 2.5 m dirt ramp)
		float g_edge = dd - (loam_in + (n_mid - 0.5) * 0.07 * fade_mid);
		float g_aa = max(fwidth(g_edge), 0.004) * 1.4;
		vec3 verge = mix(grass, loam, smoothstep(-g_aa, g_aa, g_edge));
		// kicked-out loose dirt on the verge, thinning away from the tread
		float speck = smoothstep(0.6, 0.82, rnoise(wp * 6.5 + vec2(3.1, 8.4), 0.7));
		speck *= smoothstep(0.06, e, dd) * fade_mid;
		vec3 crumbs = mix(dirt_dark, dirt_color, 0.35);
		crumbs = mix(crumbs, mix(vec3(dot(crumbs, vec3(0.3, 0.55, 0.15))), crumbs, 0.6) * 0.85, photo);
		verge = mix(verge, crumbs, speck * mix(0.75, 0.5, photo));
		// tread: base, compacted darker patches, smoother riding line, grain, pebbles
		vec3 tread = mix(dirt_color, dirt_dark, clamp(0.2 + v * 0.7 + (1.0 - dd) * 0.35, 0.0, 1.0));
		float packed = smoothstep(0.5, 0.78, fbm(wp * 0.33 + vec2(41.0, 7.0)));
		tread = mix(tread, tread * 0.86, packed * 0.6);
		float line = smoothstep(0.86, 1.0, dd);
		float grain = mix(0.5, rnoise(wp * 13.0, 2.9), fade_fine);
		tread *= mix(0.93 + 0.14 * grain, 0.96 + 0.06 * grain, line);
		tread = mix(tread, tread * 0.93, line * 0.5);
		float peb = pebbles(wp, 9.0, 0.22) * fade_fine * (1.0 - line * 0.7) * (1.0 - photo);   // the photo has its own stones
		tread = mix(tread, mix(vec3(0.80, 0.76, 0.69), tread * 0.7, step(0.5, hash12(floor(wp * 9.0) + 2.2))), peb * 0.6);
		float lip = smoothstep(e, e + 0.12, dd) * (1.0 - smoothstep(e + 0.12, e + 0.3, dd));
		tread *= 1.0 - 0.10 * lip;                          // worn, slightly darker edge
		if (photo > 0.0) {
			vec3 pd = photo_tint(ptex(ph_dirt, wp, 1.8, mixer), pavg(ph_dirt), tread, 0.3);
			pd = mix(vec3(dot(pd, vec3(0.3, 0.55, 0.15))), pd, 0.72) * vec3(1.0, 0.97, 0.93);   // dusty, not paint
			tread = mix(tread, pd, photo);
		}
		// grass clumps creeping into the tread near the edge
		float tuft = smoothstep(0.64, 0.76, rnoise(wp * 4.6 + vec2(11.0, 3.0), 1.1));
		tuft *= 1.0 - smoothstep(e, e + 0.2, dd);
		float t = dd - e;
		float aa = max(fwidth(t), 0.004) * 1.2;            // about a pixel of anti-aliasing
		float tread_w = smoothstep(-aa, aa, t) * (1.0 - tuft * 0.9 * fade_mid);
		col = mix(verge, tread, tread_w);
		tread_k = tread_w;
		if (sd > 0.001) {
			// ragged sand edge: wanders with its own noise, ~1 m and ~20 cm
			// only a little wander: partly painted sand (stamped jumps blend their paint) must
			// fade evenly, not break into camo patches across the whole feature
			float se = sand_edge + (fbm(wp * 0.7 + vec2(23.0, 5.0)) - 0.5) * 0.08
				+ (rnoise(wp * 4.8 + vec2(2.0, 13.0), 0.3) - 0.5) * 0.04 * fade_mid;
			float st = sd - se;
			float saa = max(fwidth(st), 0.004) * 2.0 + 0.18;     // soft blend, not a hard cut
			float sand_w = smoothstep(-saa, saa, st);
			// base: pale, a touch darker where the paint thins (shoulders) and with the noise
			vec3 sand = mix(sand_color, sand_dark, clamp(v * 0.45 + (1.0 - sd) * 0.3, 0.0, 1.0));
			// big compressed (ridden, damp) patches, slightly darker and warmer
			float comp = smoothstep(0.48, 0.78, fbm(wp * 0.42 + vec2(9.0, 31.0)));
			sand = mix(sand, sand_dark * vec3(0.97, 0.95, 0.92), comp * 0.75);
			// fine grain + the odd dark crumb
			float sg = mix(0.5, rnoise(wp * 17.0 + vec2(4.0, 4.0), 0.8), fade_fine);
			sand *= 0.95 + 0.1 * sg;
			float crumb = pebbles(wp + vec2(0.37, 0.71), 11.0, 0.12) * fade_fine;
			sand = mix(sand, sand_dark * 0.78, crumb * 0.45);
			// worn darker rim where sand runs out into the dirt
			float rim = 1.0 - smoothstep(0.0, 0.14, st);
			vec3 under = mix(col, col * 0.88, smoothstep(-0.25, 0.0, st));
			col = mix(under, sand * (1.0 - 0.07 * rim), sand_w);
		}
	}
	// ---- weather on the ground: wet, puddles, settled snow
	float rough = 1.0;
	float spec = 0.1;
	vec2 ripple = vec2(0.0);
	float trail_k = smoothstep(0.3, 0.6, dd);
	if (weather_wet > 0.001) {
		// soil darkens as it soaks (bare dirt most, grass a little) and gets a damp sheen
		float soak = weather_wet * mix(0.55, 1.0, trail_k);
		// wet soil: darker and a little richer in colour
		vec3 wet_c = col * 0.55;
		float lum = dot(wet_c, vec3(0.3, 0.55, 0.15));
		wet_c = mix(vec3(lum), wet_c, 1.18);
		col = mix(col, wet_c, soak);
		rough = mix(1.0, 0.5, soak);
		spec = mix(0.1, 0.35, soak);
		if (weather_puddle > 0.001 && trail_k > 0.0) {
			float thr = 1.0 - 0.28 * weather_puddle;
			float pn = puddle_noise(wp);
			float flat_p = smoothstep(0.93, 0.985, world_n.y);
			float pd = smoothstep(thr, thr + 0.05, pn) * flat_p * trail_k;
			if (pd > 0.001) {
				// muddy water: dark, brown, mirror-smooth; a darker wet rim where it soaks out
				float rim = smoothstep(thr - 0.06, thr, pn) * flat_p * trail_k;
				col = mix(col, col * 0.72, rim * (1.0 - pd));
				col = mix(col, vec3(0.11, 0.085, 0.06), pd * 0.9);
				rough = mix(rough, 0.04, pd);
				spec = mix(spec, 0.32, pd);
				// rain rings: two drifting layers of noise as a wobble on the water's normal
				if (weather_rain > 0.01) {
					float tt = TIME;
					vec2 r1 = vec2(vnoise(wp * 6.0 + vec2(tt * 2.1, 0.0)), vnoise(wp * 6.0 + vec2(5.0, tt * 1.7))) - 0.5;
					vec2 r2 = vec2(vnoise(wp * 13.0 - vec2(tt * 2.9, 1.0)), vnoise(wp * 13.0 + vec2(3.0, -tt * 3.3))) - 0.5;
					ripple = (r1 * 0.7 + r2 * 0.5) * weather_rain * pd * fade_mid * 0.6;
				}
				// wakes and rings from the wave simulation, near the rider only
				vec2 rel = wp - weather_field_at;
				float near_w = 1.0 - smoothstep(4.6, 5.5, max(abs(rel.x), abs(rel.y)));
				if (near_w > 0.0) {
					vec2 uv = wp / 12.8;
					float e = 1.0 / 64.0;
					float hx = textureLod(weather_wave_tex, uv + vec2(e, 0.0), 0.0).r - textureLod(weather_wave_tex, uv - vec2(e, 0.0), 0.0).r;
					float hz = textureLod(weather_wave_tex, uv + vec2(0.0, e), 0.0).r - textureLod(weather_wave_tex, uv - vec2(0.0, e), 0.0).r;
					ripple += vec2(hx, hz) * 9.0 * pd * near_w;
					// crests catch the light, troughs go dark: reads even when the sky's flat
					float hc = textureLod(weather_wave_tex, uv, 0.0).r - 0.5;
					col *= 1.0 + clamp(hc * 3.0, -0.35, 0.5) * pd * near_w;
				}
			}
		}
	}
	if (weather_snow > 0.001) {
		// snow settles on what faces up first; the ridden line is packed down to grey slush
		float lump = fbm(wp * 0.6 + vec2(31.0, 3.0));
		// it whitens over the first part of the build-up (weather_snow 0 .. 0.45), patchy at first
		float s_cov = clamp(weather_snow / 0.45, 0.0, 1.0);
		float s_depth = smoothstep(0.3, 1.0, weather_snow);
		float cover = smoothstep(0.55, 0.85, world_n.y + (lump - 0.5) * 0.35 - (1.0 - s_cov) * 0.9);
		float sparkle = mix(0.5, rnoise(wp * 11.0, 0.3), fade_fine);
		vec3 snow_c = vec3(0.90, 0.94, 1.0) * (0.97 + 0.08 * sparkle);   // a cool white: warm sun on it reads as sand otherwise
		vec3 slush = mix(col * 0.8 + vec3(0.12), vec3(0.62, 0.62, 0.64), 0.55);
		float packed_line = trail_k * smoothstep(0.75, 1.0, dd);
		// a thin layer shows the line through it; a deep one hides it until it's ridden in
		snow_c = mix(snow_c, slush, packed_line * mix(0.7, 0.25, s_depth));
		// ruts the tyres packed (WeatherField): grey compressed snow, a shaded wall on one side
		vec2 rut_n = vec2(0.0);
		vec2 rel_s = wp - weather_field_at;
		float near_s = 1.0 - smoothstep(12.0, 14.0, max(abs(rel_s.x), abs(rel_s.y)));
		if (near_s > 0.0 && s_depth > 0.01) {
			vec2 uv = wp / 32.0;
			float e = 1.0 / 128.0;
			float pk = textureLod(weather_pack_tex, uv, 0.0).r * near_s;
			float gx = textureLod(weather_pack_tex, uv + vec2(e, 0.0), 0.0).r - textureLod(weather_pack_tex, uv - vec2(e, 0.0), 0.0).r;
			float gz = textureLod(weather_pack_tex, uv + vec2(0.0, e), 0.0).r - textureLod(weather_pack_tex, uv - vec2(0.0, e), 0.0).r;
			float rut = sqrt(pk) * s_depth;
			// packed snow: greyer and a little blue, with a shaded wall where the rut cuts in
			snow_c = mix(snow_c, snow_c * vec3(0.62, 0.66, 0.76), rut * 0.85);
			snow_c *= 1.0 - 0.45 * clamp((gx + gz) * 1.4, 0.0, 1.0) * s_depth * near_s;
			snow_c *= 1.0 + 0.15 * clamp(-(gx + gz) * 1.4, 0.0, 1.0) * s_depth * near_s;
			rut_n = -vec2(gx, gz) * 1.6 * s_depth * near_s;
		}
		col = mix(col, snow_c, cover);
		rough = mix(rough, mix(0.75, 0.55, packed_line), cover);
		spec = mix(spec, 0.25, cover);
		ripple = ripple * (1.0 - cover) + rut_n * cover;
	}
	if (canopy_amt > 0.001) {
		float shade = texture(canopy_tex, (wp + 256.0) / 512.0).r * canopy_amt;
		if (shade > 0.002) {
			// two leaf layers drifting and swaying at different speeds; gaps = sun flecks
			float tt = canopy_time * canopy_wind;
			vec2 sway = vec2(sin(tt * 1.3), cos(tt * 1.1)) * 0.35;
			float l1 = fbm(wp * 1.7 + sway + vec2(tt * 0.12, tt * 0.05));
			float l2 = rnoise(wp * 4.8 - sway * 1.6 + vec2(-tt * 0.2, tt * 0.17), 0.8);
			float leaves = l1 * 0.65 + l2 * 0.35;
			float fleck_aa = max(fwidth(leaves), 0.01);
			float fleck = smoothstep(0.58 - fleck_aa, 0.58 + fleck_aa, leaves);   // sunlit gap in the leaves
			col *= mix(1.0, mix(0.78, 1.02, fleck), shade);
		}
	}
	if (contour_alpha > 0.0) {
		float h = world_y / contour_step;
		float fw = max(fwidth(h), 1e-4);
		float f = abs(fract(h - 0.5) - 0.5);                 // 0 on a contour
		float cl = 1.0 - smoothstep(0.0, fw * 1.1, f);
		float major = abs(fract(h / 5.0 - 0.5) - 0.5) * 5.0;  // 0 on every 5th
		float bold = 1.0 - smoothstep(0.0, fw * 2.0, major);
		// minor lines fade out where they crowd together (steep or far), majors last longer
		float minor_a = cl * 0.4 * (1.0 - smoothstep(0.07, 0.2, fw));
		float major_a = bold * 0.85 * (1.0 - smoothstep(0.35, 0.9, fw));
		float a = contour_alpha * max(minor_a, major_a);
		col = mix(col, vec3(0.02, 0.02, 0.02), a);
	}
	ALBEDO = col;
	// Realistic: lumps, clods and grain from a tiling normal map (two reads, a coarse and a fine
	// scale, so the repeat never shows); the fine one only on the ridden dirt and up close
	// (water lies flat: the bumps fade out under a puddle, its ripples take over)
	float water = 1.0 - smoothstep(0.03, 0.4, rough);
	if (photo > 0.0) {
		// the photos' own relief: blades, clods, stones (the scale each colour was read at)
		vec2 ng = ground_kind == 2 ? texture(ph_loam_n, wp / 2.2).xy
			: mix(texture(ph_grass_a_n, wp / 2.4).xy, texture(ph_grass_b_n, wp / 3.2).xy, gmix);
		vec2 nd = texture(ph_dirt_n, wp / 1.8).xy;
		vec2 slope = (mix(ng, nd, tread_k) * 2.0 - 1.0) * vec2(1.0, -1.0) * 1.1 * (1.0 - water) + ripple;
		vec2 b1 = texture(bump_tex, wp * 0.11).xy * 2.0 - 1.0;     // and the big lumps
		slope += b1 * 0.8 * (1.0 - water);
		// far hills: the fine relief has blurred away there, so big swells and runnels (~50 m and
		// ~180 m) keep them from reading as smooth plastic
		float far_k = smoothstep(30.0, 140.0, length(wp - CAMERA_POSITION_WORLD.xz));
		if (far_k > 0.0) {
			vec2 f1 = texture(bump_tex, wp * 0.019 + vec2(0.13, 0.57)).xy * 2.0 - 1.0;
			vec2 f2 = texture(bump_tex, wp * 0.0056 + vec2(0.71, 0.29)).xy * 2.0 - 1.0;
			slope += (f1 * 0.45 + f2 * 0.3) * far_k * (1.0 - water);
		}
		vec3 n = normalize(world_n + vec3(slope.x, 0.0, slope.y));
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	} else if (realism > 0.0 && fade_mid > 0.0) {
		vec2 b1 = texture(bump_tex, wp * 0.11).xy * 2.0 - 1.0;
		vec2 b2 = texture(bump_tex, wp * 0.43 + vec2(0.37, 0.71)).xy * 2.0 - 1.0;
		vec2 slope = (b1 * 1.2 + b2 * mix(0.5, 1.1, dd) * fade_fine) * (1.0 - water) + ripple;
		vec3 n = normalize(world_n + vec3(slope.x, 0.0, slope.y) * realism * fade_mid);
		NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	} else if (ripple != vec2(0.0)) {
		NORMAL = normalize((VIEW_MATRIX * vec4(normalize(world_n + vec3(ripple.x, 0.0, ripple.y)), 0.0)).xyz);
	}
	ROUGHNESS = rough;
	SPECULAR = spec;
}
