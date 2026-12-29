shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;

uniform vec3 weights;
uniform vec3 sun_dir;
uniform vec3 sun_tint : source_color;
uniform vec3 mist_tint : source_color;
uniform vec3 drift;
varying vec4 tint;
varying float phase;
varying float beam;

void vertex() {
	vec3 p = MODEL_MATRIX[3].xyz;
	vec3 eye = CAMERA_POSITION_WORLD - p;
	float dist = length(eye);
	float fade = smoothstep(5.0, 14.0, dist) * (1.0 - smoothstep(39.0, 63.0, dist));
	float power = dot(weights, INSTANCE_CUSTOM.rgb) * fade;
	phase = INSTANCE_CUSTOM.a * 6.283185;
	beam = INSTANCE_CUSTOM.b;
	tint = vec4(0.0);
	if (power < 0.001) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		float h = VERTEX.y + 0.5;
		if (beam > 0.5) {
			vec3 side = cross(sun_dir, eye / dist);
			p += sun_dir * h * (10.0 + phase);
			p += side * VERTEX.x * (3.8 - h * 2.0);
			tint = vec4(sun_tint * vec3(1.0, 0.94, 0.76), power * 0.28);
		} else {
			float dust = INSTANCE_CUSTOM.g;
			vec3 side = normalize(vec3(eye.z, 0.0, -eye.x) + vec3(0.0001));
			vec3 travel = sin(drift * 0.15 + vec3(phase)) * vec3(1.0, 0.0, 1.0);
			p += side * (VERTEX.x * mix(24.0, 9.0, dust)) + travel * mix(1.0, 3.0, dust);
			p.y += h * mix(4.4, 1.9, dust) - mix(0.95, 0.32, dust);
			tint = vec4(mix(mist_tint, vec3(0.84, 0.63, 0.39) * sun_tint, dust), power * mix(0.32, 0.23, dust));
		}
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p, 1.0);
	}
}

void fragment() {
	vec2 q = UV * 2.0 - 1.0;
	float shape;
	if (beam > 0.5) {
		float streak = 0.69 + 0.21 * sin(11.0 * q.x + phase) + 0.10 * sin(25.0 * q.x + TIME * 0.45);
		shape = streak * pow(max(0.0, 1.0 - q.x * q.x), 3.0) * (1.0 - q.y * q.y);
	} else {
		q.y += 0.13 * sin(q.x * 5.0 + phase - TIME * 0.55);
		float edge = max(0.0, 1.0 - dot(q, q));
		shape = edge * edge * (0.8 + 0.2 * sin(q.x * 8.0 + phase - TIME * 0.8));
	}
	ALBEDO = tint.rgb;
	ALPHA = tint.a * shape;
}
