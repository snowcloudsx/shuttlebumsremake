shader_type spatial;
render_mode cull_disabled;
// RealGrass: one grass clump per instance. INSTANCE_CUSTOM.xy = its cell's offset from the grid
// centre (the node sits at the camera, snapped to whole cells). Everything else is worked out
// here from the cell's world position: where in the cell (hash), turn, size, the ground height
// and dirt under it (field: R height, G dirt), the ground's grass colour (tint).

uniform sampler2D field : filter_linear, repeat_disable;
uniform sampler2D tint : source_color, filter_linear, repeat_disable;
uniform float radius = 20.0;
uniform float inner = 0.0;          // this ring's part of the field
uniform float outer = 20.0;
uniform float cell = 0.4;
uniform float spread = 1.0;         // clump width (bigger in the sparse outer rings)
uniform float height_scale = 0.3;
uniform float half = 256.0;
uniform float n = 513.0;
uniform float wind = 0.5;
global uniform sampler2D rut_tex : filter_linear, repeat_enable;       // RutField's ruts (see terrain_ground.gdshader)
global uniform vec3 rut_window;

varying vec3 base_col;
varying float tip;
varying float shade;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	vec2 cw = floor((NODE_POSITION_WORLD.xz + INSTANCE_CUSTOM.xy) / cell + 0.5);   // the cell, in whole cells
	float h1 = hash(cw);
	float h2 = hash(cw + 17.3);
	float h3 = hash(cw + 41.9);
	vec2 p = (cw + vec2(h1, h2) - 0.5) * cell;
	vec4 f = textureLod(field, (p + half + 0.5) / n, 0.0);
	float dist = length(p - CAMERA_POSITION_WORLD.xz);
	// thinner and shorter toward the edge of the field (the ground texture takes over), none on
	// the dirt, clumpy (some ground bare-ish, some thick)
	float edge = 1.0 - smoothstep(radius * 0.3, radius, dist);
	float in_ring = step(inner, dist) * step(dist, outer);
	float clump = smoothstep(0.2, 0.75, vnoise(p * 0.35) * 0.7 + vnoise(p * 1.3) * 0.3);
	float on_grass = 1.0 - smoothstep(0.12, 0.3, f.g);
	float keep = step(h3, mix(0.8, 1.0, clump) * mix(0.3, 1.0, edge)) * on_grass * in_ring;
	// torn out where a tyre dug deep
	vec2 rr = p - rut_window.xy;
	if (rr.x > 0.5 && rr.y > 0.5 && rr.x < rut_window.z - 0.5 && rr.y < rut_window.z - 0.5) {
		float rn = float(textureSize(rut_tex, 0).x);
		float rh = textureLod(rut_tex, vec2(p.x / rut_window.z, (1.0 + fract(p.y / rut_window.z) * rn) / (2.0 * rn + 4.0)), 0.0).r;
		keep *= smoothstep(0.32, 0.42, rh);          // (gone from 3 cm down)
	}
	float size = height_scale * (0.55 + 0.9 * h2 * h2) * mix(0.7, 1.25, clump) * mix(0.15, 1.0, edge) * keep;
	float a = h1 * 6.2832 + h3 * 3.0;
	mat2 rot = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	vec3 v = VERTEX;
	v.xz = rot * v.xz;
	v *= size;                                // (the clump mesh is about one unit tall)
	v.xz *= mix(1.0, 1.5, clump) * spread;
	// wind: tips sway in slow gusts that roll across the field
	float bend = UV.y * UV.y;
	float gust = sin(TIME * 1.3 + p.x * 0.21 + p.y * 0.13) * 0.5 + 0.5;
	float flutter = sin(TIME * 4.7 + h1 * 30.0) * 0.25;
	v.xz += vec2(0.8, 0.45) * (gust * 0.8 + flutter) * wind * bend * size * 0.55;
	VERTEX = vec3(p.x, f.r - 0.03, p.y) - NODE_POSITION_WORLD + v;
	NORMAL = normalize(mix(vec3(0.0, 1.0, 0.0), NORMAL, 0.35));   // lit like the ground it grows from
	float cn = float(textureSize(tint, 0).x);
	base_col = textureLod(tint, ((p + half) * 0.5 + 0.5) / cn, 0.0).rgb;
	tip = UV.y;
	shade = COLOR.r;
}

void fragment() {
	// the ground's green, a little varied per blade; dark down in the clump, lighter and a touch
	// straw-coloured at the tips; the odd dead blade
	// (the same calmer, lighter green the photo ground is tinted to)
	vec3 g = base_col;
	g = mix(vec3(dot(g, vec3(0.3, 0.55, 0.15))), g, 0.72) * vec3(1.0, 1.06, 0.9) * 1.2;
	vec3 c = g * (0.85 + 0.3 * shade);
	float lum = dot(c, vec3(0.3, 0.55, 0.15));
	c = mix(c, vec3(lum) * vec3(1.15, 1.05, 0.7), 0.25 * tip + step(0.9, shade) * 0.6);
	ALBEDO = c * mix(0.35, 1.05, tip);
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
	BACKLIGHT = c * 0.45;                // thin leaves: light comes through with the sun behind them
	AO = mix(0.4, 1.0, tip);
	AO_LIGHT_AFFECT = 0.5;
}
