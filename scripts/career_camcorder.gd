class_name CareerCamcorder
extends RefCounted
## The camcorder Lucas borrowed off his uncle (career/chapter2_location_tag.md, beat 3): a prosumer
## MiniDV with a top handle, no maker's name on it, gaffer tape round its screen. And what it films:
## a 4:3 picture with the tape's look and its counter burned in the corner.
##
##   build()      the thing: its body's middle at 0, the lens -z, up +y; right palm on x 0.058, the
##                handle's bar at y 0.095 (CareerCast.camcorder)
##   Tape         a picture of a clip or a still with the tape look, for the screen and the printout

const TAPE_SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform float age = 0.6;          // how worn the tape is
uniform float still = 0.0;        // 1: paused (a bar of torn lines near the bottom, no drift)
uniform float t = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 u = UV;
	float line = floor(u.y * 480.0);
	// the lines don't quite line up, and the bottom few tear where the heads switch
	float wob = (hash(vec2(line, floor(t * 30.0) * (1.0 - still))) - 0.5) * 0.0016 * age;
	float tear = smoothstep(0.962, 1.0, u.y);
	wob += tear * (0.012 + 0.02 * hash(vec2(floor(line * 0.5), floor(t * 24.0))));
	float bar = still * smoothstep(0.035, 0.0, abs(u.y - 0.80 - 0.012 * sin(t * 2.0)));
	wob += bar * 0.02 * (hash(vec2(line, floor(t * 12.0))) - 0.3);
	u.x += wob;
	// brightness is sharp enough, colour isn't: it's smeared along the line and lags behind
	vec3 c = texture(TEXTURE, u).rgb;
	vec3 far = vec3(0.0);
	for (int i = 0; i < 6; i++) { far += texture(TEXTURE, u - vec2(float(i) * 0.0042, 0.0)).rgb / 6.0; }
	float y = dot(c, vec3(0.299, 0.587, 0.114));
	float fy = dot(far, vec3(0.299, 0.587, 0.114));
	float soft = dot(texture(TEXTURE, u + vec2(0.0018, 0.0)).rgb, vec3(0.299, 0.587, 0.114));
	y += (y - soft) * 0.55;                       // (the sharpening it does by itself: thin pale edges)
	vec3 o = vec3(y) + (far - vec3(fy)) * 0.88;
	o = mix(vec3(0.055, 0.05, 0.06), vec3(0.97, 0.965, 0.93), clamp(o, 0.0, 1.0));   // blacks never black
	o *= 0.965 + 0.035 * step(0.5, fract(line * 0.5));
	o += (hash(vec2(u.x * 640.0, line) + fract(t) * 7.0 * (1.0 - still)) - 0.5) * 0.045 * age;
	o = mix(o, vec3(0.8), bar * step(0.86, hash(vec2(floor(u.x * 90.0), line))) * 0.6);
	COLOR = vec4(o, 1.0);
}
"""


const LAYER := 17                  # what the thing itself is drawn on: its own lens doesn't see it


static func build() -> Node3D:
	var n := Node3D.new()
	n.name = "CamcorderBody"
	var k := CareerKit.new()
	var body := Color("#2b2d30")
	var dark := Color("#17181a")
	var grey := Color("#6e7276")
	var tape := Color("#8c8f90")
	# ---- the body: a slab with a step down to the tape side, its back sloping in to the battery
	k.box("in_paint", body, Vector3(-0.044, -0.052, -0.100), Vector3(0.036, 0.048, 0.090))
	k.box("in_paint", body.lightened(0.05), Vector3(0.036, -0.046, -0.082), Vector3(0.056, 0.040, 0.076))        # the tape door
	k.box("in_paint", dark, Vector3(0.0562, -0.034, -0.060), Vector3(0.0572, 0.026, 0.052), false, "r")
	k.box("in_paint", dark, Vector3(-0.030, -0.040, 0.090), Vector3(0.024, 0.026, 0.126))                        # the battery
	k.box("in_paint", grey, Vector3(-0.0445, -0.030, 0.045), Vector3(-0.0440, 0.030, 0.082), false, "l")          # a strip of buttons
	for i in 5:
		k.rod("in_paint", dark, Vector3(-0.0440, 0.022 - i * 0.011, 0.064), Vector3(-0.0465, 0.022 - i * 0.011, 0.064), 0.0036, 10)
	# ---- the screen, folded shut against its side, and the gaffer tape that keeps it there
	k.box("in_paint", dark, Vector3(-0.054, -0.028, -0.070), Vector3(-0.0445, 0.036, 0.024))
	for z: float in [-0.048, 0.004]:
		k.box("in_wood", tape, Vector3(-0.0552, -0.054, z - 0.011), Vector3(-0.0541, 0.0505, z + 0.011))
		k.box("in_wood", tape, Vector3(-0.0545, 0.0484, z - 0.011), Vector3(0.022, 0.0496, z + 0.011))
		k.box("in_wood", tape.darkened(0.1), Vector3(-0.0545, -0.0536, z - 0.011), Vector3(0.008, -0.0525, z + 0.011))
	k.bar("in_wood", tape.lightened(0.05), Vector3(-0.0556, 0.018, -0.022), Vector3(0.0008, 0.020, 0.088), Basis(Vector3.RIGHT, 0.16))
	# ---- the lens: barrel, two ribbed rings, a square hood, glass
	k.rod("in_paint", dark, Vector3(-0.004, 0.0, -0.100), Vector3(-0.004, 0.0, -0.172), 0.0350, 28)
	for r: Array in [[-0.112, -0.130], [-0.140, -0.158]]:
		k.rod("in_paint", body, Vector3(-0.004, 0, r[0]), Vector3(-0.004, 0, r[1]), 0.0385, 28)
		for i in 28:
			var a := TAU * i / 28.0
			var o := Vector3(cos(a), sin(a), 0)
			k.bar("in_paint", dark, Vector3(-0.004, 0, (r[0] + r[1]) * 0.5) + o * 0.0390, Vector3(0.0036, 0.0022, 0.015), Basis(Vector3.BACK, a))
	for s: Array in [[Vector3(-0.048, 0.036, -0.215), Vector3(0.040, 0.040, -0.168)], [Vector3(-0.048, -0.040, -0.215), Vector3(0.040, -0.036, -0.168)],
			[Vector3(-0.052, -0.040, -0.215), Vector3(-0.048, 0.040, -0.168)], [Vector3(0.040, -0.040, -0.215), Vector3(0.044, 0.040, -0.168)]]:
		k.box("in_paint", dark, s[0], s[1])
	# ---- the handle: two posts, a bar with the grip on it, a mic slung under its front; the finder runs back over the battery
	k.bar("in_paint", body, Vector3(-0.004, 0.068, -0.076), Vector3(0.022, 0.050, 0.018), Basis(Vector3.RIGHT, -0.25))
	k.bar("in_paint", body, Vector3(-0.004, 0.068, 0.068), Vector3(0.022, 0.050, 0.018), Basis(Vector3.RIGHT, 0.2))
	k.rod("in_paint", dark, Vector3(-0.004, 0.095, -0.092), Vector3(-0.004, 0.095, 0.080), 0.0125, 16)
	k.rod("in_paint", dark, Vector3(-0.004, 0.103, -0.110), Vector3(-0.004, 0.103, -0.205), 0.0105, 16)
	k.rod("in_wood", Color("#1d1d1f"), Vector3(-0.004, 0.103, -0.150), Vector3(-0.004, 0.103, -0.222), 0.0150, 16, 0.0135)   # its foam
	k.rod("in_paint", body, Vector3(0.0, 0.050, 0.060), Vector3(0.0, 0.054, 0.165), 0.0185, 18)
	k.rod("in_paint", dark, Vector3(0.0, 0.054, 0.165), Vector3(0.0, 0.055, 0.190), 0.0225, 18, 0.0255)                       # the eyecup
	# ---- the strap on the tape side
	var last := Vector3(0.056, 0.022, -0.062)
	for i in 10:
		var u := (i + 1) / 10.0
		var p := Vector3(0.056 + 0.026 * sin(u * PI), 0.022 - 0.006 * u, lerpf(-0.062, 0.062, u))
		k.bar("in_wood", Color("#202124"), (last + p) * 0.5, Vector3(0.0035, 0.040, last.distance_to(p) + 0.002), Basis.looking_at(p - last))
		last = p
	k.finish(n, "Camcorder", Transform3D.IDENTITY, 60.0)
	# ---- glass, and the red light
	var glass := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.030
	gm.height = 0.014
	gm.radial_segments = 24
	gm.rings = 8
	glass.mesh = gm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#0c0f18")
	m.metallic = 0.6
	m.roughness = 0.04
	m.clearcoat_enabled = true
	glass.material_override = m
	glass.transform = Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3(-0.004, 0, -0.170))
	glass.visibility_range_end = 30.0
	n.add_child(glass)
	var lamp := MeshInstance3D.new()
	lamp.name = "Tally"
	var lm := SphereMesh.new()
	lm.radius = 0.0032
	lm.height = 0.0064
	lm.radial_segments = 10
	lm.rings = 5
	lamp.mesh = lm
	var red := StandardMaterial3D.new()
	red.albedo_color = Color("#5a0d0a")
	red.emission_enabled = true
	red.emission = Color("#ff2a1a")
	red.emission_energy_multiplier = 0.0
	lamp.material_override = red
	lamp.position = Vector3(-0.004, 0.1165, -0.120)
	lamp.visibility_range_end = 40.0
	n.add_child(lamp)
	for part in n.find_children("*", "GeometryInstance3D", true, false):
		(part as GeometryInstance3D).layers = 1 << (LAYER - 1)
	return n


## The light on the front: on while it's rolling.
static func rolling(body: Node3D, on: bool) -> void:
	var lamp := body.find_child("Tally", true, false) as MeshInstance3D
	if lamp:
		(lamp.material_override as StandardMaterial3D).emission_energy_multiplier = 3.0 if on else 0.0


static func tape_material(age := 0.6, still := 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = TAPE_SHADER
	m.set_shader_parameter("age", age)
	m.set_shader_parameter("still", still)
	return m


## "1:02:07:14": hours, minutes, seconds, frames.
static func code(secs: float) -> String:
	var f := int(secs * 30.0)
	return "%d:%02d:%02d:%02d" % [f / 108000, f / 1800 % 60, f / 30 % 60, f % 30]


## Lucas turns the camera round and shows you: the take running back in its little screen, then stopped
## on the frame he's picked. Freed when it's over (await over).
class Playback extends CanvasLayer:
	signal over
	var shots: Array[ImageTexture] = []
	var pick := 0                       # the frame he's picked
	var start := 0.0                    # the counter at the first of them (s)
	var _pic: TextureRect
	var _mat: ShaderMaterial
	var _count: Label
	var _mode: Label
	var _t := 0.0
	var _at := 0.0
	var _phase := 0
	var _box: Control
	var _snd: AudioStreamPlayer

	func _init(frames: Array[ImageTexture], picked: int, counter: float) -> void:
		shots = frames
		pick = clampi(picked, 0, maxi(frames.size() - 1, 0))
		start = counter
		layer = 9

	func _ready() -> void:
		_box = Control.new()
		_box.set_anchors_preset(Control.PRESET_FULL_RECT)
		_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box.modulate.a = 0.0
		add_child(_box)
		var dim := ColorRect.new()
		dim.color = Color(0.01, 0.01, 0.012, 0.55)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box.add_child(dim)
		var edge := PanelContainer.new()              # the screen's own frame, tape along its top
		var st := StyleBoxFlat.new()
		st.bg_color = Color("#141517")
		st.set_corner_radius_all(10)
		st.set_content_margin_all(16)
		st.shadow_color = Color(0, 0, 0, 0.5)
		st.shadow_size = 18
		edge.add_theme_stylebox_override("panel", st)
		edge.set_anchors_preset(Control.PRESET_CENTER)
		edge.offset_left = -316
		edge.offset_right = 316
		edge.offset_top = -270
		edge.offset_bottom = 206
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_box.add_child(edge)
		_pic = TextureRect.new()
		_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		_pic.custom_minimum_size = Vector2(600, 444)
		_pic.clip_contents = true
		_mat = CareerCamcorder.tape_material(0.7)
		_pic.material = _mat
		_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		edge.add_child(_pic)
		_mode = _burn(Vector2(22, 14), "PLAY")
		_count = _burn(Vector2(22, 402), "")
		_snd = AudioStreamPlayer.new()
		_snd.stream = CareerCamcorder.whir()
		_snd.volume_db = -20.0
		add_child(_snd)
		_snd.play()
		_at = maxf(shots.size() - 1.0, 0.0)
		create_tween().tween_property(_box, "modulate:a", 1.0, 0.25)

	func _burn(at: Vector2, t: String) -> Label:
		var l := Label.new()
		l.text = t
		l.add_theme_font_override("font", load("res://assets/fonts/BarlowCondensed-Bold.ttf"))
		l.add_theme_font_size_override("font_size", 26)
		l.add_theme_color_override("font_color", Color(0.94, 0.95, 0.92, 0.92))
		l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("shadow_offset_x", 2)
		l.add_theme_constant_override("shadow_offset_y", 2)
		l.position = at
		_pic.add_child(l)
		return l

	func _process(dt: float) -> void:
		_t += dt
		match _phase:
			0:                                        # back through it, fast
				_mode.text = "REW"
				_at = maxf(_at - dt * CareerClip.FPS * maxf(shots.size() / CareerClip.FPS / 1.6, 1.0), 0.0)
				if _at <= maxf(pick - CareerClip.FPS * 1.4, 0.0):
					_phase = 1
					_snd.stop()
			1:                                        # up to it, as it was
				_mode.text = "PLAY"
				_at += dt * CareerClip.FPS
				if _at >= pick:
					_at = pick
					_phase = 2
					_t = 0.0
					_mat.set_shader_parameter("still", 1.0)
			2:
				_mode.text = "PAUSE"
				if _t > 2.8:
					_phase = 3
					var tw := create_tween()
					tw.tween_property(_box, "modulate:a", 0.0, 0.3)
					tw.tween_callback(func() -> void:
						over.emit()
						queue_free())
		_mat.set_shader_parameter("t", _t)
		if not shots.is_empty():
			_pic.texture = shots[clampi(int(_at), 0, shots.size() - 1)]
		_count.text = CareerCamcorder.code(start + _at / CareerClip.FPS)


## A small motor winding tape.
static func whir() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var f := PackedFloat32Array()
	var lo := 0.0
	var ph := 0.0
	for i in 64000:
		var t := i / 32000.0
		ph += (210.0 + 60.0 * smoothstep(0.0, 1.4, t) + 4.0 * sin(TAU * 9.0 * t)) / 32000.0
		lo += (rng.randf_range(-1.0, 1.0) - lo) * 0.25
		f.append((0.35 * sin(TAU * ph) + 0.2 * sin(TAU * ph * 3.0) + 0.12 * sin(TAU * ph * 7.0) + lo * 0.35) * smoothstep(0.0, 0.12, t) * smoothstep(2.0, 1.85, t) * 0.6)
	return CareerWorld._wav(f)
