shader_type spatial;
render_mode cull_disabled, specular_disabled;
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
// cloth: trousers 0 riding pants, 1 denim jeans, 2 canvas work pants, 3 nylon shorts;
// tops 0 cotton tee, 1 mesh jersey, 2 fleece (hoodie)
uniform int fabric = 0;
uniform bool top_long = false;
// hand-painted artwork over the pattern: front of the body in the left half of the
// texture, back in the right half; art_rect = (half width, bottom y, top y) in rest space
uniform sampler2D art_tex : source_color, filter_nearest, repeat_disable;
uniform bool has_art = false;
uniform vec3 art_rect = vec3(0.34, 0.84, 1.56);

// moving cloth (RiderSkin._cloth): air flowing past (m/s) and the inertial swing of the loose
// parts (m), both in the mesh's own space; the hem, sleeve ends and trouser legs move, the
// shoulders and waistband stay put
uniform vec3 hem_motion = vec3(0.0);
uniform vec3 cloth_wind = vec3(0.0);
uniform vec3 cloth_lag = vec3(0.0);
uniform bool simulated = false;
uniform vec3 drape[92];
uniform float drape_fit = 0.3;
uniform float cloth_amount = 1.0;
uniform sampler2D panel_folds : filter_linear_mipmap, repeat_enable;
uniform vec4 panel_wave[80];
uniform bool panel_live = false;
// modelled clothes (rider_garments.gd): how loose each point is was painted by hand (COLOR.a, 1 pinned),
// and COLOR.r is the way up from the open end, 0 .. 10 cm; give scales how much they move
uniform bool anchored = false;
uniform float give = 1.0;
uniform bool in_boots = false;       // trouser legs inside tall boots: held still
varying float end_up;
varying vec2 sewn_uv;
uniform bool has_sewn_skin = false;
uniform bool black_trim = false;
uniform sampler2D sewn_skin : source_color, filter_linear_mipmap, repeat_disable;

// Graphics style Real life: a photographed weave (Poly Haven, CC0): cotton jersey for tops and
// most trousers, denim for jeans, in body space (~6 cm a repeat)
uniform float photo = 0.0;
uniform sampler2D weave_jersey : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D weave_denim : hint_normal, filter_linear_mipmap, repeat_enable;

const float SH_Y = 1.44;
const float KNEE_Y = 0.56;
const float PEL_Y = 1.0;
const float ANK_Y = 0.11;
const float NECK_Y = 1.5;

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
	float sleeve = step(0.5, part) * step(part, 1.5);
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

// thin stitched line at distance d from an edge (0 on the line)
float stitch(float d, float along) {
	float line = 1.0 - st(0.0022, abs(d));
	return line * st(0.35, fract(along * 160.0));
}

// Fabric detail over the pattern colour: weave, wear, folds, seams. Returns the shaded colour;
// rough gets the fabric's roughness.
vec3 trouser_detail(vec3 c, vec3 p, float part, inout float rough) {
	float leg = step(2.5, part);
	float fine = noise(p.xy * vec2(300.0, 300.0) + p.z * 90.0);
	float big = noise(vec2(p.x * 7.0 + p.z * 5.0, p.y * 5.0));
	float front = smoothstep(0.02, -0.04, p.z);
	if (fabric == 1) {
		// denim: diagonal twill, faded thigh fronts and knees, stacked creases at the hem,
		// gold stitching down the side seams, back pockets
		float tw = st(0.5, fract((p.y + p.x * 0.7 + p.z * 0.7) * 170.0));
		c *= 0.86 + 0.16 * tw + 0.08 * (fine - 0.5);
		float fade = front * leg * (smoothstep(KNEE_Y - 0.12, KNEE_Y + 0.06, p.y) * (1.0 - smoothstep(PEL_Y - 0.05, PEL_Y + 0.02, p.y))) * (0.55 + 0.45 * big);
		fade += front * leg * (1.0 - smoothstep(0.04, 0.10, abs(p.y - KNEE_Y))) * 0.6;
		c = mix(c, c * 1.55 + vec3(0.05, 0.06, 0.08), clamp(fade, 0.0, 1.0) * 0.45);
		float stack = leg * (1.0 - smoothstep(ANK_Y + 0.02, ANK_Y + 0.22, p.y));
		float ring = 0.5 + 0.5 * sin(p.y * 210.0 + noise(p.xz * 30.0) * 5.0);
		c *= 1.0 - stack * 0.32 * smoothstep(0.55, 1.0, ring);
		c = mix(c, c * 1.25, stack * 0.25 * smoothstep(0.0, 0.3, ring) * (1.0 - smoothstep(0.3, 0.6, ring)));
		vec3 thread = vec3(0.78, 0.58, 0.25);
		float seam = leg * (stitch(p.z - 0.004, p.y) + stitch(p.z + 0.004, p.y));
		float back = step(0.0, p.z) * (1.0 - leg);
		float px = abs(p.x) - 0.075;
		float pocket = back * step(abs(px), 0.052) * band(PEL_Y - 0.06, PEL_Y + 0.05, p.y);
		float pocket_edge = back * (stitch(abs(px) - 0.052, p.y) * band(PEL_Y - 0.06, PEL_Y + 0.05, p.y)
			+ stitch(p.y - (PEL_Y + 0.05), p.x) * step(abs(px), 0.052)
			+ stitch(p.y - (PEL_Y - 0.06), p.x) * step(abs(px), 0.052));
		c *= 1.0 - pocket * 0.06;
		float waist = (1.0 - leg) * st(PEL_Y + 0.045, p.y);
		c *= 1.0 - waist * 0.1;
		c = mix(c, thread, clamp(seam + pocket_edge + waist * stitch(p.y - (PEL_Y + 0.05), p.x), 0.0, 1.0) * 0.85);
		rough = 0.95;
	} else if (fabric == 2) {
		// canvas work pants: duck weave, double-knee panels, side pocket, tonal stitching
		float weave = st(0.5, fract(p.y * 260.0)) * 0.5 + st(0.5, fract((p.x + p.z) * 260.0)) * 0.5;
		c *= 0.9 + 0.1 * weave + 0.08 * (fine - 0.5) + 0.06 * (big - 0.5);
		float panel = leg * front * band(KNEE_Y - 0.14, KNEE_Y + 0.17, p.y);
		c *= 1.0 - panel * 0.08;
		vec3 thread = c * 0.62;
		float edges = leg * front * (stitch(p.y - (KNEE_Y + 0.17), p.x) + stitch(p.y - (KNEE_Y - 0.14), p.x));
		float side = leg * step(0.0, p.x * sign(p.x)) * band(KNEE_Y + 0.14, KNEE_Y + 0.34, p.y)
			* (1.0 - st(0.02, abs(p.z + 0.01)));
		float pocket = leg * (stitch(p.y - (KNEE_Y + 0.34), p.z) + stitch(p.y - (KNEE_Y + 0.14), p.z)) * (1.0 - st(0.03, abs(p.z + 0.01)));
		c *= 1.0 - side * 0.05;
		float seam = leg * (stitch(p.z - 0.003, p.y) + stitch(p.z + 0.003, p.y));
		c = mix(c, thread, clamp(edges + pocket + seam, 0.0, 1.0) * 0.8);
		float crease = leg * (1.0 - smoothstep(0.0, 0.05, abs(p.y - (KNEE_Y + 0.02)))) * (0.5 + 0.5 * sin(p.x * 90.0 + p.z * 70.0));
		c *= 1.0 - crease * 0.12;
		rough = 0.9;
	} else {
		// riding pants / nylon shorts: smooth stretch weave, knee darts, soft creases
		c *= 0.95 + 0.07 * (fine - 0.5) + 0.04 * (big - 0.5);
		float crease = leg * (1.0 - smoothstep(0.0, 0.07, abs(p.y - KNEE_Y))) * (0.5 + 0.5 * sin(p.x * 80.0 + p.z * 60.0 + p.y * 40.0));
		c *= 1.0 - crease * 0.14;
		c *= 1.0 - leg * stitch(p.z, p.y) * 0.4;
		rough = fabric == 3 ? 0.7 : roughness_value;
	}
	if (anchored)
		c *= 1.0 - 0.35 * leg * stitch(end_up * 0.1 - 0.022, p.x + p.z);      // the hem
	return c;
}

vec3 shirt_detail(vec3 c, vec3 p, float part, inout float rough) {
	float sleeve = step(0.5, part) * step(part, 1.5);
	float fine = noise(p.xy * vec2(260.0, 520.0) + p.z * 80.0);
	if (top_long) {
		// mesh jersey: tiny perforation grid, a little sheen
		vec2 g = fract(vec2(p.x + p.z, p.y) * 190.0) - 0.5;
		c *= 1.0 - 0.07 * (1.0 - smoothstep(0.12, 0.22, length(g)));
		rough = 0.55;
	} else {
		// cotton tee: slub grain, folds where it bunches at the waist and under the arms
		float slub = noise(vec2(p.x * 40.0 + p.z * 30.0, p.y * 600.0));
		c *= 0.95 + 0.06 * (fine - 0.5) + 0.05 * (slub - 0.5);
		float waist = (1.0 - sleeve) * (1.0 - smoothstep(PEL_Y - 0.05, PEL_Y + 0.12, p.y));
		float fold = 0.5 + 0.5 * sin(p.y * 70.0 + noise(vec2(p.x, p.z) * 12.0) * 6.0 + p.x * 20.0);
		c *= 1.0 - waist * 0.13 * smoothstep(0.6, 1.0, fold);
		float pit = (1.0 - sleeve) * (1.0 - smoothstep(0.0, 0.05, abs(p.y - (SH_Y - 0.12)))) * smoothstep(0.13, 0.18, abs(p.x));
		c *= 1.0 - pit * 0.1;
		rough = roughness_value;
	}
	if (anchored) {
		float up = end_up * 0.1;                 // from the hem or the cuff
		if (fabric == 2) {
			// fleece: soft and matte, ribbed at the waist and the cuffs
			c *= 0.96 + 0.08 * (noise(p.xy * 420.0 + p.z * 130.0) - 0.5);
			float rib = 1.0 - st(0.045, up);
			c *= 1.0 - rib * 0.22 * st(0.5, fract((abs(p.x) > 0.1 && sleeve < 0.5 ? p.z : p.x + p.z * sleeve) * 150.0));
			c *= 1.0 - 0.3 * band(0.044, 0.048, up);
			rough = 0.96;
		} else {
			c *= 1.0 - 0.35 * stitch(up - 0.018, p.x + p.z);
		}
		return c;
	}
	// hem, cuff and collar stitching
	float hem = (1.0 - sleeve) * stitch(p.y - (PEL_Y - (top_long ? 0.105 : 0.155)), p.x + p.z);
	float cuff = sleeve * stitch(p.y - (cuff_y + 0.014), p.x + p.z);
	float collar = (1.0 - sleeve) * st(NECK_Y - 0.008, p.y);
	c *= 1.0 - collar * 0.12 * st(0.5, fract((p.x + p.z) * 220.0));
	c *= 1.0 - (hem + cuff) * 0.35;
	return c;
}

vec4 art(vec3 p) {
	float u = clamp((p.x + art_rect.x) / (2.0 * art_rect.x), 0.0, 1.0);
	// front (z < 0) is seen face-on, so the rider's right is on the left of that half
	u = p.z < 0.0 ? 0.5 * (1.0 - u) : 0.5 + 0.5 * u;
	float v = (art_rect.z - p.y) / (art_rect.z - art_rect.y);
	return texture(art_tex, vec2(clamp(u, 0.0005, 0.9995), clamp(v, 0.0, 1.0)));
}

// how free this bit of cloth is to move (0 pinned .. 1 loose)
float looseness(vec3 p, float part, float pin) {
	if (anchored)
		return (1.0 - pin) * give;
	if (pants) {
		if (part < 2.5)
			return 0.0;                                              // seat / waistband
		float loose = fabric == 0 ? 0.35 : (fabric == 1 ? 1.0 : (fabric == 2 ? 0.7 : 0.85));
		float down = fabric == 3 ? clamp((PEL_Y - 0.1 - p.y) / 0.35, 0.0, 1.0)
				: clamp((PEL_Y - 0.05 - p.y) / (PEL_Y - ANK_Y), 0.0, 1.0);
		float ankle = 1.0 - 0.55 * smoothstep(ANK_Y + 0.14, ANK_Y + 0.02, p.y);   // the hem hugs the shoe
		return loose * down * sqrt(down) * ankle;
	}
	float loose = fabric == 1 ? 1.0 : 0.8;
	if (part > 0.5 && part < 1.5) {                                // sleeves: the open end
		// the open end, fading out toward the armpit seam (where it joins the body)
		float end = smoothstep(SH_Y - 0.02, cuff_y, p.y) * smoothstep(0.2, 0.28, abs(p.x));
		return loose * end * (top_long ? 0.25 : 0.9);
	}
	float hem = smoothstep(PEL_Y + 0.38, PEL_Y - 0.06, p.y);       // the lower back and hem
	return loose * hem * (0.55 + 0.45 * smoothstep(-0.12, 0.12, p.z));
}

// Posed-space offsets from shirt_cloth.gd. Rest-space UVs keep the
// sample fixed on the cloth across joint motion and artwork seams.
vec3 panel(int start, int width, float column, float row) {
	int j = int(floor(row));
	int i = int(floor(column)) % width;
	int a = start + j * width + i;
	int b = start + j * width + (i + 1) % width;
	return mix(mix(drape[a], drape[b], fract(column)),
		mix(drape[a + width], drape[b + width], fract(column)), fract(row));
}

// Match the OBJ bake in the unposed rider frame. Keeping the artwork UVs
// separate lets all cuts, boot fits and custom designs use the same fabric.
vec4 panel_coords(vec3 p, float part) {
	float k = 0.0;
	float row = 0.0;
	float x = p.x;
	float weight = 0.0;
	if (pants && part > 2.5) {
		k = p.x > 0.0 ? 4.0 : 3.0;
		x = abs(p.x) - 0.095;
		row = (1.0 - p.y) / (fabric == 3 ? 0.50 : 0.90);
		weight = smoothstep(0.06, 0.25, row) * (1.0 - smoothstep(0.87, 1.0, row));
		if (in_boots) weight *= smoothstep(0.44, 0.60, p.y);
	} else if (!pants && (top_long || fabric == 2) && part < 1.5) {
		if (part > 0.5) {
			k = p.x > 0.0 ? 2.0 : 1.0;
			x = abs(p.x) - 0.19;
			row = (1.44 - p.y) / 0.55;
			weight = smoothstep(0.04, 0.26, row) * (1.0 - smoothstep(0.83, 1.0, row));
		} else {
			row = (1.51 - p.y) / 0.56;
			weight = smoothstep(0.06, 0.27, row) * (1.0 - smoothstep(0.91, 1.0, row));
		}
	}
	return vec4(fract(atan(x, p.z + 0.00001) / 6.2831853), clamp(row, 0.0, 1.0), k, weight);
}

float panel_height(vec4 q, float lod) {
	vec2 st = vec2(q.x, (q.z + (q.y * 127.0 + 0.5) / 128.0) / 5.0);
	return (textureLod(panel_folds, st, lod).r - 0.5) * 2.0;
}

float ripple(int base, int c, int r) {
	int i = base + r * 8 + (c % 8);
	return panel_wave[i / 4][i % 4];
}

float sample_wave(vec4 q) {
	int base = int(q.z) * 64;
	vec2 grid = q.xy * vec2(8.0, 6.9999);
	int c = int(grid.x);
	int r = int(grid.y);
	vec2 f = fract(grid);
	return mix(mix(ripple(base,c,r), ripple(base,c+1,r), f.x),
		mix(ripple(base,c,r+1), ripple(base,c+1,r+1), f.x), f.y);
}

uniform vec4 body_flex = vec4(0.0);
uniform float body_compression = 0.0;

// Compressed fabric gathers behind the knee and in front of the elbow.
// Use the original pattern coordinates so folds stay sewn to each limb.
float gather(vec3 p, float part) {
	float across = abs(p.x);
	if ((!pants && part > 0.5 && part < 1.5) || (pants && part > 2.5 && part < 3.5)) {
		vec2 bends = pants ? body_flex.zw : body_flex.xy;
		float bend = p.x < 0.0 ? bends.x : bends.y;
		float d = p.y - (pants ? KNEE_Y : SH_Y - 0.30);
		float inner = smoothstep(-0.06, 0.05, pants ? p.z : -p.z);
		float wave = d * (105.0 + 34.0 * bend) + across * 19.0 + p.z * 9.0;
		return bend * (1.0 - smoothstep(0.015, 0.115, abs(d))) *
			(0.0015 + inner * 0.005 * sin(wave));
	}
	if (pants && part < 2.5) {
		float bend = mix(body_flex.z, body_flex.w, smoothstep(-0.06, 0.06, p.x));
		float hip = 1.0 - smoothstep(0.01, 0.085, abs(p.y - 0.89));
		float crease = sin(115.0 * p.y + 35.0 * abs(p.x) - bend * 2.0);
		return 0.004 * hip * bend * crease * (1.0 - smoothstep(-0.05, 0.07, p.z));
	}
	if (!pants && part < 0.5) {
		float waist = 1.0 - smoothstep(0.02, 0.14, abs(p.y - PEL_Y - 0.075));
		return body_compression * waist * (1.0 - smoothstep(0.0, 0.16, p.z)) *
			0.006 * sin(p.y * 103.0 + across * 18.0 + p.z * 7.0);
	}
	return 0.0;
}

void vertex() {
	vec3 p = vec3(UV.x, UV.y, UV2.x);
	// (user: "the pockets go through" the shirt in crouches and whips) the trousers' seat and the
	// tops of the legs are always under the shirt: tuck them in, and let the shirt's lower half
	// hang a little looser, so the bent pose doesn't push the seat out through it
	bool welded = UV2.y >= 10.0 && COLOR.b > 0.5;
	if (!welded && body_compression > 0.0) {
		float fold = gather(p, mod(UV2.y, 10.0));
		VERTEX += NORMAL * fold * (UV2.y >= 10.0 ? 1.0 : -1.0);
	}
	end_up = COLOR.r;
	sewn_uv = COLOR.rg;
	vec4 patch_uv = panel_coords(p, mod(UV2.y, 10.0));
	if (!welded && patch_uv.w > 0.0) {
		float moving = panel_live ? sample_wave(patch_uv) : 0.0;
		float detail = panel_height(patch_uv, 1.0) * 0.0045;
		float pinned = anchored && UV2.y < 10.0 ? COLOR.a : 0.0;
		VERTEX += NORMAL * patch_uv.w * (detail + moving * (1.0 - pinned) * cloth_amount);
	}
	// UV2.y 10/11 marks the independently simulated sewing mesh.
	if (UV2.y < 10.0) {
	if (anchored && !pants) {
		// (modelled long enough to cover the waistband)
	} else if (pants) {
		// (+NORMAL is inward on these meshes) the legs' tops swing out of the shirt's sides in a
		// whip, so they tuck in deeper than the seat
		float under = UV2.y > 2.5 ? -0.045 * smoothstep(PEL_Y - 0.16, PEL_Y - 0.04, p.y)
				: 0.03 * smoothstep(PEL_Y + 0.0, PEL_Y + 0.08, p.y) * (1.0 - smoothstep(0.02, 0.08, p.z));   // (only the part under the shirt: the seat shows below its hem)
		VERTEX += NORMAL * under;
	} else if (UV2.y < 0.5) {
		VERTEX -= NORMAL * 0.02 * smoothstep(PEL_Y + 0.22, PEL_Y + 0.02, p.y);
	}
	float w = looseness(p, UV2.y, COLOR.a) * cloth_amount;
	if (in_boots)
		w *= smoothstep(0.44, 0.6, p.y);
	if (simulated && !pants) {
		bool sleeve = UV2.y > 0.5 && UV2.y < 1.5;
		float pin = anchored ? COLOR.a : 0.0;
		float strength = (1.0 - pin) * cloth_amount * mix(0.55, 1.24, sqrt(drape_fit));
		if (sleeve) {
			float end_y = (top_long || fabric == 2) ? 0.89 : 1.21;
			float row = clamp((1.4 - p.y) / (1.4 - end_y), 0.0, 0.99999) * 3.0;
			float col = fract(atan(p.x - sign(p.x) * 0.19, p.z + 0.00001) / 6.2831853) * 4.0;
			VERTEX += panel(p.x < 0.0 ? 60 : 76, 4, col, row) * strength;
		} else if (UV2.y < 0.5 && p.y < 1.4) {
			float row = clamp((1.4 - p.y) / 0.11, 0.0, 3.9999);
			float col = fract(atan(p.x * 0.76, p.z + 0.00001) / 6.2831853) * 12.0;
			vec3 shift = panel(0, 12, col, row);
			// Release the lower band all around, including the modeled hoodie.
			float lower = 1.0 - smoothstep(1.0, 1.24, p.y);
			strength = mix(strength, cloth_amount * mix(0.55, 1.24, sqrt(drape_fit)), lower);
			VERTEX += shift * strength;
			vec3 across = panel(0, 12, mod(col + 0.5, 12.0), row) - panel(0, 12, mod(col + 11.5, 12.0), row);
			vec3 down = panel(0, 12, col, min(3.9999, row + 0.5)) - panel(0, 12, col, max(0.0, row - 0.5));
			vec3 tilt = cross(across, down);
			NORMAL = normalize(NORMAL + tilt * (sign(dot(NORMAL, tilt)) * 14.0 * strength));
		}
	} else if (w > 0.001) {
		float spd = length(cloth_wind);
		vec3 flow = spd > 0.05 ? cloth_wind / spd : vec3(0.0);
		// pushed downwind, then a flutter that travels with the flow and quickens with speed
		vec3 disp = flow * min(spd, 22.0) * 0.0011;
		float phase = dot(p, vec3(7.0, 15.0, 9.0)) - TIME * (5.0 + spd * 1.3);
		float flap = clamp(spd / 11.0, 0.0, 1.0) * 0.011;
		// out from the limb / body axis (rest space; the flutter is ~1 cm, so the pose's bend
		// doesn't matter): one smooth direction field, so seams with split normals don't tear
		vec3 axis = pants ? vec3(sign(p.x) * 0.1, p.y, 0.0)
				: (UV2.y > 0.5 && UV2.y < 1.5 ? vec3(sign(p.x) * 0.24, p.y, 0.0) : vec3(0.0, p.y, 0.0));
		vec3 out_rest = p - axis;
		out_rest = length(out_rest) > 1e-4 ? normalize(out_rest) : vec3(0.0, 0.0, 1.0);
		disp += out_rest * (sin(phase) + 0.45 * sin(phase * 2.31 + 1.7)) * flap;
		disp += cloth_lag;
		VERTEX += disp * w;
	}
	}
	// Gather the back panel toward the waist. Fade to zero before the
	// side seams and shoulder blades, leaving the front and sleeves alone.
	if (!pants && mod(UV2.y, 10.0) < 0.5 && p.y < 1.31) {
		float rear = smoothstep(0.005, 0.105, p.z);
		float edge = clamp(1.115 - p.y, 0.0, 0.28);
		float gather_up = edge * 0.84 + 0.026 * (1.0 - smoothstep(1.0, 1.29, p.y));
		// The heavier hoodie already billows in the spring simulation.
		if (fabric == 2) gather_up *= 0.76;
		float ripple = 0.92 + 0.08 * sin(TIME * 6.0 + p.x * 17.0);
		VERTEX += hem_motion * rear * gather_up * ripple * clamp(cloth_amount, 0.0, 1.0);
	}
}

void fragment() {
	vec3 p = vec3(UV.x, UV.y, UV2.x);
	// Perspective interpolation can turn a constant torso ID of 10 into 9.999999.
	float garment_id = round(UV2.y);
	float part = mod(garment_id, 10.0);
	vec3 c = pants ? trousers(p, part) : shirt(p, part);
	if (!pants && part > 4.5)
		c = color_b;                                               // a hoodie's cords
	if (has_art) {
		vec4 a = art(p);
		c = mix(c, a.rgb, a.a);
	}
	if (garment_id >= 10.0 && has_sewn_skin) {
		ivec2 dims = textureSize(sewn_skin, 0);
		float ratio = float(dims.x) / float(dims.y);
		if (garment_id < 20.0) {
			vec2 coord = sewn_uv;
			// Leave room for the white margin on older square hoodie artwork.
			if (fabric == 2 && dims.x == dims.y && part < 0.5 && all(greaterThan(textureLod(sewn_skin, vec2(0.01), 0.0), vec4(0.85)))) {
				coord.y = mix(0.255, coord.y, 0.91);
			}
			vec4 custom_skin = texture(sewn_skin, coord * vec2(1.0, ratio));
			c = mix(c, custom_skin.rgb, custom_skin.a);
		} else {
			vec2 swatch = black_trim ? vec2(0.25, 0.75) : vec2(0.25, 0.30);
			vec4 base = textureLod(sewn_skin, swatch * vec2(1.0, ratio), 4.0);
			c = mix(c, base.rgb * (part > 4.5 ? 0.42 : 1.0), base.a);
			if (dims.y > dims.x) {
				vec4 detail = texture(sewn_skin, sewn_uv);
				c = mix(c, detail.rgb, detail.a);
			}
		}
	}
	float rough = roughness_value;
	c = pants ? trouser_detail(c, p, part, rough) : shirt_detail(c, p, part, rough);
	// matte: no fabric is whiter than ~0.85 (pure white blows out in the sun and reads as gloss),
	// and cloth hardly reflects (the default 0.5 specular is for hard surfaces)
	// Rest-space weave fades before it aliases at riding distance.
	vec2 yarn = vec2(p.x + p.z * 0.68, p.y) * vec2(260.0, 340.0);
	vec2 fade = 1.0 - smoothstep(vec2(0.2), vec2(0.55), fwidth(yarn));
	c *= 0.99 + 0.018 * dot(sin(yarn * 6.283185), fade);
	ALBEDO = min(c, vec3(0.85));
	ROUGHNESS = max(rough, 0.98);
	SPECULAR = 0.0;
	if (photo > 0.0) {
		vec2 wuv = vec2(p.x + p.z * 0.8, p.y) * 16.0;
		vec3 wn = (pants && fabric == 1) ? texture(weave_denim, wuv * 0.8).rgb : texture(weave_jersey, wuv).rgb;
		NORMAL_MAP = mix(vec3(0.5, 0.5, 1.0), wn, photo);
		NORMAL_MAP_DEPTH = 0.45;
	}
	// Reconstruct fine wrinkle slopes even between the simulation points.
	vec4 q = panel_coords(p, part);
	if (pants || top_long || fabric == 2) {
		float h = panel_height(q, 0.5) * 0.005 * q.w;
		vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
		vec3 a = cross(dy, NORMAL), b = cross(NORMAL, dx);
		float det = dot(dx, a);
		vec3 slope = (dFdx(h) * a + dFdy(h) * b) * sign(det) / max(abs(det), 0.0000001);
		NORMAL = normalize(NORMAL - slope / max(1.0, length(slope) * 1.8));
	}
}
