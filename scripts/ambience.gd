class_name Ambience
extends Node3D
## The world around the rider (immersion): songbirds calling from the trees during the day,
## crickets and the odd owl at night, wind moving through the leaves with the weather's gusts, a
## woodpecker drumming somewhere far off, and pollen / dust drifting in the sunlight around the
## camera. Everything follows Weather (time of day, rain, snow, wind) and goes quiet in heavy rain.
## All sounds are synthesized once a launch, one a frame while the loading screen's up.

const RATE := 32000
const BIRD_KINDS := 7

var weather: Weather
var volume := 0.7                          # Settings > Ambience volume
var indoors := 0.0                         # 0 outside .. 1 in the house: the outdoors is muffled
static var _sounds := {}                   # name -> AudioStreamWAV (kept for the next map: 1-2 s of work)
var _todo: Array[String] = []
var _rng := RandomNumberGenerator.new()
var _callers: Array[AudioStreamPlayer3D] = []
var _gust := 1.0
var _gust_to := 1.0
var _gust_next := 0.0
var _leaves: AudioStreamPlayer
var _night: AudioStreamPlayer
var _exposure: AudioStreamPlayer
var _roof: AudioStreamPlayer
var _wet_leaves: AudioStreamPlayer
var terrain: Terrain
var _next_call := 2.0
var _next_far := 18.0
var _motes: CPUParticles3D
var _mote_mat: StandardMaterial3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS     # the title screen gets the forest too
	_rng.randomize()
	for i in BIRD_KINDS:
		_todo.append("bird%d" % i)
	_todo.append_array(["exposure", "roof", "leaves", "crickets", "owl", "woodpecker"])
	_todo = _todo.filter(func(n: String) -> bool: return not _sounds.has(n))
	for i in 4:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 14.0
		p.max_distance = 90.0
		p.attenuation_filter_cutoff_hz = 9000.0
		add_child(p)
		_callers.append(p)
	_leaves = AudioStreamPlayer.new()
	_leaves.volume_db = -80.0
	add_child(_leaves)
	_night = AudioStreamPlayer.new()
	_night.volume_db = -80.0
	add_child(_night)
	_exposure = AudioStreamPlayer.new()
	_roof = AudioStreamPlayer.new()
	_wet_leaves = AudioStreamPlayer.new()
	for bed in [_exposure, _roof, _wet_leaves]:
		bed.volume_db = -80.0
		add_child(bed)
	_build_motes()


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if not _todo.is_empty():
		var name: String = _todo.pop_front()
		_sounds[name] = _make(name)
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null or weather == null:
		return
	var s := weather.state()
	var rain := maxf(float(s["w_rain"]), float(s["w_snow"]) * 0.6)
	var wind := float(s["w_wind"])
	var t := weather.time
	var day := smoothstep(5.0, 7.0, t) * (1.0 - smoothstep(19.5, 21.0, t))
	var dawn_chorus := 1.0 + 0.8 * exp(-pow((t - 7.0) / 1.5, 2.0))   # birds are loudest at dawn
	var calm := 1.0 - smoothstep(0.2, 0.75, rain)
	var v := volume * lerpf(1.0, 0.22, indoors)
	var city := cam.global_position.distance_to(UrbanSpot.ORIGIN) < 190.0
	var desert := terrain != null and terrain.style == Terrain.Style.BADLANDS and weather.house_sky.is_empty()
	var trees := 0.12 if city or desert else 1.0
	_loop(_wet_leaves, "leaves", v * float(s["w_rain"]) * 0.29, 1.48, delta)
	var exposure := 0.14 if city else (0.35 if desert else 0.09)
	_loop(_exposure, "exposure", v * (exposure * wind + (0.085 if city else 0.0)), 0.56 if city else 0.95, delta)
	_loop(_roof, "roof", volume * indoors * float(s["w_rain"]) * 0.47, 1.0, delta)
	# wind in the leaves: always there a little, swells with the weather's wind and its gusts
	var gust := 0.55 + 0.45 * sin(Time.get_ticks_msec() * 0.00037) * sin(Time.get_ticks_msec() * 0.00011 + 1.3)
	# plus random gusts in level and pitch, so the 6 s loop doesn't repeat the same way
	_gust_next -= delta
	if _gust_next <= 0.0:
		_gust_to = _rng.randf_range(0.75, 1.2)
		_gust_next = _rng.randf_range(0.8, 3.0)
	_gust = lerpf(_gust, _gust_to, 1.0 - exp(-1.2 * delta))
	_loop(_leaves, "leaves", v * trees * (0.10 + 0.55 * wind) * gust * _gust,
		(0.9 + 0.25 * wind) * (1.0 + (_gust - 1.0) * 0.1), delta)
	# night: crickets under everything
	_loop(_night, "crickets", v * trees * 0.22 * (1.0 - day) * calm, 1.0, delta)
	# calls from the trees around the camera
	_next_call -= delta
	if _next_call <= 0.0:
		var birds := trees * day * calm * (1.0 - smoothstep(0.45, 0.9, wind))
		if birds > 0.05 and _rng.randf() < birds * 0.55:
			_call(cam, "bird%d" % _rng.randi_range(0, BIRD_KINDS - 1), v * 0.4 * minf(dawn_chorus, 1.5), _rng.randf_range(14.0, 42.0))
		elif trees > 0.5 and day < 0.3 and calm > 0.5 and _rng.randf() < 0.12:
			_call(cam, "owl", v * 0.5, _rng.randf_range(35.0, 70.0))
		# user (twice): birds less common. Roughly one call every 15-40 s by day (busier at dawn),
		# and only about half of those chances actually call
		_next_call = _rng.randf_range(15.0, 40.0) / maxf(dawn_chorus * day + 0.25, 0.25)
	_next_far -= delta
	if _next_far <= 0.0:
		if trees > 0.5 and day > 0.5 and calm > 0.7:
			_call(cam, "woodpecker", v * 0.45, _rng.randf_range(45.0, 80.0))
		_next_far = _rng.randf_range(25.0, 60.0)
	# pollen / dust in the sun: follow the camera, drift with the wind, gone in rain and at night
	_motes.global_position = cam.global_position + (-cam.global_basis.z) * 4.0
	_motes.emitting = day * calm > 0.2
	var wd := Vector3(0.8, 0.0, 0.6) * (0.15 + wind * 0.9)
	_motes.gravity = Vector3(wd.x, -0.02, wd.z)
	_mote_mat.albedo_color.a = 0.55 * day * calm


func _loop(p: AudioStreamPlayer, name: String, gain: float, pitch: float, delta: float) -> void:
	if not _sounds.has(name):
		return
	if p.stream == null:
		p.stream = _sounds[name]
	var target := linear_to_db(maxf(gain, 0.0001))
	if not p.playing and gain > 0.003:
		p.play(_rng.randf() * 2.0)
	p.volume_db = lerpf(p.volume_db, target, 1.0 - exp(-2.0 * delta))
	p.pitch_scale = lerpf(p.pitch_scale, pitch, 1.0 - exp(-1.0 * delta))
	if gain <= 0.003 and p.volume_db < -60.0:
		p.stop()


## One call from a random spot `dist` metres away, up in the trees.
func _call(cam: Camera3D, name: String, gain: float, dist: float) -> void:
	if not _sounds.has(name) or gain <= 0.01:
		return
	for p in _callers:
		if p.playing:
			continue
		var a := _rng.randf() * TAU
		p.global_position = cam.global_position + Vector3(cos(a) * dist, _rng.randf_range(3.0, 11.0), sin(a) * dist)
		p.stream = _sounds[name]
		p.volume_db = linear_to_db(gain)
		p.pitch_scale = _rng.randf_range(0.93, 1.08)
		p.play()
		return


# ------------------------------------------------------------------ pollen / dust motes

func _build_motes() -> void:
	_motes = CPUParticles3D.new()
	_motes.amount = 70
	_motes.lifetime = 9.0
	_motes.preprocess = 9.0
	_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_motes.emission_box_extents = Vector3(9, 4, 9)
	_motes.direction = Vector3(0, 1, 0)
	_motes.spread = 180.0
	_motes.initial_velocity_min = 0.02
	_motes.initial_velocity_max = 0.12
	_motes.gravity = Vector3(0.1, -0.02, 0.08)
	_motes.scale_amount_min = 0.5
	_motes.scale_amount_max = 1.0
	_motes.local_coords = false
	var q := QuadMesh.new()
	q.size = Vector2(0.035, 0.035)
	_mote_mat = StandardMaterial3D.new()
	_mote_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mote_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mote_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mote_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mote_mat.albedo_color = Color(1.0, 0.95, 0.78, 0.55)
	_mote_mat.albedo_texture = soft_dot()          # round specks (a bare quad read as little squares)
	_mote_mat.disable_receive_shadows = true
	q.material = _mote_mat
	_motes.mesh = q
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	_motes.color_ramp = fade
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_motes)


## A small round dot that fades out to its edge, for particles that should read as specks.
static func soft_dot() -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.45, Color(1, 1, 1, 0.85))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 32
	t.height = 32
	return t


# ------------------------------------------------------------------ synthesis

func _make(name: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var data: PackedFloat32Array
	var loop := false
	if name.begins_with("bird"):
		data = _bird(rng, int(name.substr(4)))
	else:
		match name:
			"exposure", "roof":
				data = _shelter_loop(rng, name == "roof")
				loop = true
			"leaves":
				data = _leaves_loop(rng)
				loop = true
			"crickets":
				data = _crickets(rng)
				loop = true
			"owl":
				data = _owl()
			"woodpecker":
				data = _woodpecker(rng)
	return _wav(data, loop)


## Songbird calls: a few phrases of fast FM chirps / trills / whistles, each kind its own pattern.
func _bird(rng: RandomNumberGenerator, kind: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var base := rng.randf_range(2600.0, 4600.0)
	var notes := rng.randi_range(3, 9)
	var style := kind % 4
	for n in notes:
		var dur := rng.randf_range(0.04, 0.16) if style != 2 else rng.randf_range(0.18, 0.35)
		var f0 := base * rng.randf_range(0.8, 1.25)
		var f1 := f0 * (rng.randf_range(1.2, 1.8) if style == 0 else rng.randf_range(0.6, 0.9))
		var trill := rng.randf_range(25.0, 60.0) if style == 1 else 0.0
		var phase := 0.0
		var count := int(dur * RATE)
		for i in count:
			var x := float(i) / count
			var f := lerpf(f0, f1, x) * (1.0 + 0.08 * sin(TAU * trill * x * dur)) if trill > 0.0 else lerpf(f0, f1, x * x)
			phase += TAU * f / RATE
			var env := sin(PI * x) * (0.6 + 0.4 * sin(PI * x))
			out.append(env * (sin(phase) + 0.18 * sin(phase * 2.0)) * 0.5)
		# gap between notes
		var gap := int(rng.randf_range(0.03, 0.12) * RATE)
		for i in gap:
			out.append(0.0)
	return out


## Open-air low rush or the resonant taps heard under a roof.
func _shelter_loop(rng: RandomNumberGenerator, roof: bool) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(RATE * 4)
	var low := 0.0
	var body := 0.0
	for i in out.size():
		var noise := rng.randf_range(-1.0, 1.0)
		low += (noise - low) * 0.013
		body += (noise - body) * 0.085
		out[i] = body * 0.42 if roof else low * 1.6 + body * 0.24
	if roof:
		for drop in 260:
			var start := rng.randi_range(0, out.size() - 800)
			var hz := rng.randf_range(280.0, 1400.0)
			var gain := rng.randf_range(0.03, 0.26)
			for j in 800:
				var t := float(j) / RATE
				out[start + j] += gain * sin(TAU * hz * t) * exp(-245.0 * t)
	return _seam(out)


## Wind moving through leaves: band-limited noise with a slow rustle envelope (seamless loop).
func _leaves_loop(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := RATE * 6
	var out := PackedFloat32Array()
	out.resize(n)
	var lp1 := 0.0
	var lp2 := 0.0
	var slow := 0.0
	for i in n:
		var r := rng.randf_range(-1.0, 1.0)
		lp1 += (r - lp1) * 0.35
		lp2 += (r - lp2) * 0.06
		slow += (rng.randf_range(-1.0, 1.0) - slow) * 0.0004
		var t := float(i) / n
		var rustle := 0.55 + 0.45 * sin(TAU * 3.0 * t + slow * 4.0) * sin(TAU * 5.0 * t)
		out[i] = (lp1 - lp2) * rustle * 0.9
	return _seam(out)


func _crickets(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var n := RATE * 4
	var out := PackedFloat32Array()
	out.resize(n)
	var voices := []
	for v in 4:
		voices.append([rng.randf_range(4200.0, 5600.0), rng.randf_range(2.0, 3.5), rng.randf() * TAU, rng.randf_range(0.3, 1.0)])
	for i in n:
		var t := float(i) / RATE
		var s := 0.0
		for v: Array in voices:
			# chirps: a fast pulsed tone, a few pulses per chirp, chirps a few times a second
			var chirp := maxf(0.0, sin(TAU * float(v[1]) * t + float(v[2])))
			var pulse := maxf(0.0, sin(TAU * 34.0 * t))
			s += sin(TAU * float(v[0]) * t) * pow(chirp, 6.0) * pulse * float(v[3])
		out[i] = s * 0.18
	return _seam(out)


func _owl() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for hoot: Array in [[0.0, 0.35], [0.55, 0.18], [0.8, 0.6]]:
		var start := int(float(hoot[0]) * RATE)
		var dur := int(float(hoot[1]) * RATE)
		while out.size() < start + dur:
			out.append(0.0)
		for i in dur:
			var x := float(i) / dur
			var f := 380.0 - 40.0 * x
			out[start + i] += sin(TAU * f * float(i) / RATE) * sin(PI * x) * 0.6
	return out


func _woodpecker(rng: RandomNumberGenerator) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var hits := rng.randi_range(12, 20)
	for h in hits:
		var gap := int(RATE * (0.045 + 0.002 * h))      # drumming slows a touch at the end
		for i in gap:
			var t := float(i) / RATE
			out.append(sin(TAU * 1450.0 * t) * exp(-t * 180.0) * 0.6 + rng.randf_range(-1, 1) * exp(-t * 600.0) * 0.3)
	return out


## Crossfades the end into the start so a loop has no click.
func _seam(a: PackedFloat32Array) -> PackedFloat32Array:
	var k := 2000
	var n := a.size() - k
	var out := a.slice(0, n)
	for i in k:
		var w := float(i) / k
		out[i] = out[i] * w + a[n + i] * (1.0 - w)
	return out


func _wav(data: PackedFloat32Array, loop: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(data.size() * 2)
	for i in data.size():
		bytes.encode_s16(i * 2, int(clampf(data[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = bytes
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = data.size()
	return w
