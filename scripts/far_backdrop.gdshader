shader_type spatial;
// MapScenery's far backdrop: the vista ring's ground again (and the map's, coarse), past the view
// distance. Each vertex keeps its direction from the camera but is pulled in to the view distance, so the
// distant ranges keep their true outline at any View distance (the real ring stops at the far
// plane, in full fog). It is drawn behind everything that is really there, fades into the
// haze itself (depth fog would hide it completely), and only shows where the real ground is
// already gone (past `view`).
render_mode world_vertex_coords, fog_disabled, shadows_disabled, cull_back;

uniform float view = 320.0;          // m: where the depth fog is full (Graphics view distance)
uniform float far_plane = 380.0;     // m: the camera's far plane
uniform vec3 haze : source_color = vec3(0.7, 0.78, 0.88);
uniform float haze_near = 0.3;       // haze over the backdrop at `view`...
uniform float haze_far = 0.62;       // ...and at 1.5 km
uniform float tone = 0.62;           // (full sun on far pale clay reads as snow: darker)
uniform float gone = 0.0;            // 1: thick weather, there's nothing to see out there
global uniform float weather_snow;
instance uniform float planted = 0.0;        // 1: a tree standing on it (MultiMesh): there or not as a whole

varying float real_d;
varying float from_d;

void vertex() {
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 d = VERTEX - cam;
	real_d = length(d);
	from_d = mix(real_d, length(MODEL_MATRIX[3].xyz - cam), planted);
	// past `view`: squeezed into the few metres just inside it, in order. In front of the real
	// ground between there and the far plane, which is all fog colour (a pale strip otherwise),
	// behind anything nearer.
	float t = clamp((real_d - view) / 2000.0, 0.0, 1.0);
	float to = mix(view - 12.0, view - 2.0, t);
	VERTEX = cam + d * (to / max(real_d, 0.001));
}

void fragment() {
	if (from_d < view || (gone > 0.0 && fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) < gone)) {
		discard;
	}
	float h = mix(haze_near, haze_far, smoothstep(view, 1500.0, real_d));
	vec3 c = mix(COLOR.rgb, vec3(0.8, 0.83, 0.88), 0.75 * smoothstep(0.15, 0.7, weather_snow));
	// (the haze a touch under the sky's)
	ALBEDO = c * (1.0 - h) * tone;
	float lake = 1.0 - step(0.05, COLOR.a);          // (far water is the sky's colour over again)
	ALBEDO *= 1.0 - lake;
	h = mix(h, mix(0.83, 1.03, smoothstep(view, view * 3.5, real_d)), lake);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = haze * h * mix(0.92, 1.0, h * h * h * h);
}
