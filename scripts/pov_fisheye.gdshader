shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, skip_vertex_transform, fog_disabled;
// Slight barrel ("action cam") distortion for the first-person head views. A quad drawn as
// a full-screen triangle pair after everything else re-samples the rendered frame: the
// centre is magnified a touch, the corners stay put (nothing is read from outside the frame).

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float strength = 0.16;

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.0, 1.0);    // QuadMesh 2x2 -> covers clip space
	// Only for the camera it hangs off (HeadCam.make_fisheye puts it 1 m in front). Written to
	// clip space it would otherwise cover the picture of EVERY camera while it's shown: a riding
	// camera left in helmet view under the Workshop's camera (the game pauses, so it never hides
	// it), or the replay camera's pass after an onboard replay, re-drew the frame over the brush
	// ring, build previews, co-editors' markers and riders' name tags (they draw before it and
	// its screen copy holds only solid things). Other cameras get a zero-size triangle pair.
	vec3 owner_cam = (MODEL_MATRIX * vec4(0.0, 0.0, 1.0, 1.0)).xyz;
	if (distance(owner_cam, CAMERA_POSITION_WORLD) > 0.05) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	}
}

void fragment() {
	vec2 d = SCREEN_UV - 0.5;
	float aspect = VIEWPORT_SIZE.x / VIEWPORT_SIZE.y;
	vec2 da = vec2(d.x * aspect, d.y);
	float r2 = dot(da, da);
	// scaled so the corners map onto the corners: every pixel then reads from inside the rendered
	// frame (scaling to the top / bottom edges read past the sides and smeared the edge pixels)
	float rmax2 = 0.25 * aspect * aspect + 0.25;
	vec2 s = d * (1.0 + strength * r2) / (1.0 + strength * rmax2);
	ALBEDO = textureLod(screen_tex, 0.5 + s, 0.0).rgb;
}
