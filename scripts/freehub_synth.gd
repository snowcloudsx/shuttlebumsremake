class_name FreehubSynth
extends AudioStreamPlayer3D
## Coasting freehub, modelled like the real thing rather than a pitched loop. Every time a pawl
## drops into the ratchet it gives the hub a sharp tick; the tick rings the hub shell, the spokes
## and the rim, whose tones are FIXED - only the click rate follows the wheel (engagement points
## × wheel revs). So slow coasting is a crisp tick-tick-tick with a metallic ring, and at speed
## the overlapping rings become the familiar loud buzz, without the "chipmunk" shift a sped-up
## loop gives. Generated live into an AudioStreamGenerator (cheap: a few resonators per sample).
##
## Driven by set_state(click_rate, gain) every frame (RideAudio): click_rate = POE × rev/s.
##
## Hub choice (Garage > Bike > Hub, look key "hub"): use_profile(i) picks one of PROFILES.
## The high-engagement hub (690 POE, Industry Nine Hydra style) ticks so fast and so evenly that,
## unlike the stock hub, it SHOULD be heard as a pitch: the famous loud high whine / "angry bees"
## buzz, so its ticks are regular and its rings brighter.
##
## Why it must not be a clean pulse train: identical clicks at a steady rate are heard as a PITCH
## at the click rate (~240 Hz at 35 km/h): an engine. So every tick is a tiny burst of
## high-passed noise (no two alike, no low-frequency content), loudness is random per tick (no
## repeating pawl pattern, which beats like engine cylinders), timing scatters, the rings are
## short and bright, and the whole output is high-passed. The click RATE is still physical.

const SR := 32000.0
const POE := 54                  # engagement points per wheel revolution (a loud 54T ratchet)
## name, engagement points, ring modes, snap length, timing scatter, weak-tick chance, loudness
const PROFILES := [
	# REAL clicks: 32 single pawl strikes cut from a recording of a rear hub spinning down
	# (Freesound 433861, CC0), each with its own natural ring, fired at the wheel's click rate.
	# No pitch shifting, so it sounds like the hub at every speed.
	{"name": "Stock (54 POE)", "poe": 54, "modes": [], "burst": 0.00035, "jitter": 0.05, "weak": 0.05, "loud": 1.0,
		"tone": false, "grains": "res://assets/audio/hub_real_clicks.wav", "grain_len": 832},
	{"name": "Fart hub (690 POE)", "poe": 690,
		"modes": [[3150.0, 0.007, 0.7], [4820.0, 0.006, 1.0], [6600.0, 0.005, 0.95], [8900.0, 0.004, 0.7],
			[11300.0, 0.003, 0.45]],
		"burst": 0.00022, "jitter": 0.02, "weak": 0.0, "loud": 0.52, "tone": true},
	# a real recording (CREDITS.md): a loud BMX freewheel coasting, looped. It clicks ~188 times a
	# second as recorded; played at that speed at 25 km/h (= 63 POE), faster / slower with the wheel
	{"name": "Recorded BMX freewheel", "poe": 63, "modes": [], "burst": 0.00035, "jitter": 0.16,
		"weak": 0.12, "loud": 1.0, "sample": "res://assets/audio/hub_bmx_freewheel.wav", "sample_rate": 188.0},
]
## hub shell / spoke / rim modes: [frequency Hz, decay seconds (to -60 dB), gain]. All bright
## and short: a low or long ring sums into a steady tone (= motor) once the ticks overlap.
const MODES := [
	[2470.0, 0.012, 0.55],
	[3720.0, 0.010, 0.9],
	[5260.0, 0.008, 1.0],
	[6940.0, 0.006, 0.8],
	[9120.0, 0.004, 0.55],
]
const BURST := 0.00035           # s: length of one pawl snap (noise burst)
const HP_HZ := 1500.0            # output high-pass: nothing left at the click rate itself
const JITTER := 0.16             # +- share of a period each tick may land early / late

var poe := POE
var loudness := 1.0
var _modes: Array = MODES
var _burst := BURST
var _jitter := JITTER
var _weak := 0.12
var _tone := false                # every pawl strike the same sharp click (a pitched whine)
var _kick := 0.0
var profile := 0
var _profile_loaded := false     # the starting profile still has to load (its recorded clicks)
var _rec: AudioStreamPlayer3D     # sample profiles: the recording plays here instead of the synth
var _rec_rate := 0.0              # clicks per second in the recording as it is
var _gen: AudioStreamGeneratorPlayback
var _quiet := 0.0                 # s there's been nothing to hear
var _rate := 0.0                 # clicks per second wanted
var _gain := 0.0                 # target loudness 0..1
var _level := 0.0                # smoothed loudness
var _phase := 0.0
var _next := 1.0                 # phase at which the next tick fires (jittered)
var _rng := RandomNumberGenerator.new()
# resonator state: per mode [a1, a2, g] coefficients and [y1, y2] history
var _a1 := PackedFloat32Array()
var _a2 := PackedFloat32Array()
var _g := PackedFloat32Array()
var _y1 := PackedFloat32Array()
var _y2 := PackedFloat32Array()
var _env := 0.0                  # current tick's burst envelope
var _env_k := 0.0
var _hp_a := 0.0
var _nx := 0.0                   # noise high-pass memory
var _ox := 0.0                   # output high-pass memories
var _oy := 0.0
var _wob := 0.0                  # slow random wander of the rate (wheel is never perfectly steady)
# recorded-click profiles: the click bank and the clicks currently ringing
var _grains := PackedFloat32Array()
var _glen := 0
var _gcount := 0
var _last_grain := -1
var _v_at := PackedInt32Array()     # start of each ringing click in _grains
var _v_pos := PackedInt32Array()    # how far it has rung
var _v_gain := PackedFloat32Array()


func _ready() -> void:
	var st := AudioStreamGenerator.new()
	st.mix_rate = SR
	st.buffer_length = 0.12
	stream = st
	_rng.seed = 5402
	use_profile(profile)
	_setup()
	if is_inside_tree():
		play()
		_gen = get_stream_playback()


func _setup() -> void:
	if not _a1.is_empty():
		return
	for m: Array in _modes:
		var w := TAU * float(m[0]) / SR
		var r := pow(0.001, 1.0 / (float(m[1]) * SR))     # -60 dB after the decay time
		_a1.append(2.0 * r * cos(w))
		_a2.append(-r * r)
		_g.append(float(m[2]) * (1.0 - r))                 # roughly level-matched modes
		_y1.append(0.0)
		_y2.append(0.0)
	_env_k = exp(-1.0 / (_burst * SR / 3.0))
	var rc := 1.0 / (TAU * HP_HZ)
	_hp_a = rc / (rc + 1.0 / SR)


## click_rate: clicks per second (0 = silent); gain: 0..1 loudness.
func set_state(click_rate: float, gain: float) -> void:
	_rate = clampf(click_rate, 0.0, 9000.0)
	_gain = clampf(gain * loudness, 0.0, 2.0)
	if _glen > 0:
		# a real hub is loudest coasting slowly; at speed wind and tyres bury it, and a fast
		# buzz at full level just gets tiring, so it eases back
		_gain *= lerpf(1.0, 0.45, smoothstep(90.0, 450.0, _rate))
	if _rec:
		var g := _gain if _rate > 4.0 else 0.0
		_gain = 0.0                   # the synth stays quiet; the recording speaks
		if g < 0.002:
			if _rec.playing:
				_rec.stop()
			return
		_rec.pitch_scale = clampf(_rate / _rec_rate, 0.25, 3.0)
		_rec.volume_db = linear_to_db(g * 0.9)
		if not _rec.playing and _rec.is_inside_tree():
			_rec.play(randf() * 1.5)


## Switch hub (index into PROFILES); the sound carries on with the new ratchet and rings.
func use_profile(i: int) -> void:
	i = clampi(i, 0, PROFILES.size() - 1)
	if i == profile and _profile_loaded:
		return
	_profile_loaded = true
	profile = i
	var p: Dictionary = PROFILES[i]
	poe = int(p.poe)
	_modes = p.modes if not (p.modes as Array).is_empty() else MODES
	_burst = float(p.burst)
	_jitter = float(p.jitter)
	_weak = float(p.weak)
	loudness = float(p.loud)
	_tone = bool(p.get("tone", false))
	if _rec:
		_rec.queue_free()
		_rec = null
	_grains = PackedFloat32Array()
	_glen = 0
	_v_at.clear()
	_v_pos.clear()
	_v_gain.clear()
	if p.has("grains"):
		var bank := load(str(p.grains)) as AudioStreamWAV
		if bank:
			var data := bank.data
			_grains.resize(data.size() / 2)
			for k in _grains.size():
				_grains[k] = data.decode_s16(k * 2) / 32768.0
			_glen = int(p.grain_len)
			_gcount = _grains.size() / _glen
	if p.has("sample"):
		var st := load(str(p.sample)) as AudioStreamWAV
		if st:
			st = st.duplicate() as AudioStreamWAV
			st.loop_mode = AudioStreamWAV.LOOP_FORWARD
			st.loop_begin = 0
			st.loop_end = int(st.get_length() * st.mix_rate)
			_rec = AudioStreamPlayer3D.new()
			_rec.stream = st
			_rec.unit_size = unit_size
			_rec.max_distance = max_distance
			_rec.attenuation_model = attenuation_model
			_rec.bus = bus
			_rec_rate = float(p.sample_rate)
			add_child(_rec)
	_a1.clear()
	_a2.clear()
	_g.clear()
	_y1.clear()
	_y2.clear()
	_setup()


## For coasting: wheel angular speed (rad/s) -> clicks per second, for this hub.
func clicks(wheel_omega: float) -> float:
	return poe * absf(wheel_omega) / TAU


## The stock hub's rate (kept for callers that have no synth).
static func clicks_for(wheel_omega: float) -> float:
	return POE * absf(wheel_omega) / TAU


func _process(delta: float) -> void:
	if _rec:                          # follow RideAudio's on-board / chase-cam distance law
		_rec.unit_size = unit_size
		_rec.panning_strength = panning_strength
		_rec.max_db = max_db
	# Silence costs as much to make as sound (up to 4 ms a frame on a laptop): once the last tick has
	# rung out it stops, till there's something to hear. Pedalling, in the air, standing still, a
	# recorded hub, and always on the electric bike, which has no freehub.
	var silent := _gain < 0.0005 or _rate <= 0.0
	_quiet = _quiet + delta if silent else 0.0
	if _quiet > 0.6:
		if playing:
			stop()
		_gen = null
		return
	if _gen == null:
		if silent or not is_inside_tree():
			return
		play()
		_gen = get_stream_playback()
	var n := _gen.get_frames_available() if _gen else 0
	if n > 0:
		_gen.push_buffer(render(n))


## Generates n stereo frames at the current state (also used offline to audition the sound).
func render(n: int) -> PackedVector2Array:
	_setup()
	var buf := PackedVector2Array()
	buf.resize(n)
	var modes := _a1.size()
	# fast hubs blur into a buzz: shorter, quieter ticks keep that buzz a hiss of clicks, not a hum
	var busy := smoothstep(60.0, 400.0, _rate)
	var tick_gain := lerpf(1.0, 0.6, busy)
	if _glen > 0:
		return _render_grains(buf, n)
	for i in n:
		_level += (_gain - _level) * 0.0012               # ~25 ms smoothing, no zipper noise
		if _rate > 0.0:
			_wob += (_rng.randf_range(-1.0, 1.0) - _wob * 0.002) * 0.0004
			_phase += _rate * (1.0 + clampf(_wob, -0.05, 0.05)) / SR
			if _phase >= _next:
				_phase -= _next
				_next = 1.0 + _rng.randf_range(-_jitter, _jitter)
				# every snap is different: random strength, the odd weak / missed-looking one
				var hit := _rng.randf_range(0.55, 1.0)
				if _rng.randf() < _weak:
					hit *= 0.35
				_env = maxf(_env, hit * tick_gain)
				if _tone:
					_kick = (0.8 + 0.2 * hit) * 0.45     # near-identical strikes: the rings repeat = pitch
		# the snap: high-passed white noise under a ~0.35 ms envelope
		var noise := _rng.randf_range(-1.0, 1.0)
		var hn := noise - _nx
		_nx = noise * 0.55 + _nx * 0.45
		var x := hn * _env
		if _tone:
			x = _kick                     # a deterministic click: +, -, + ... decaying
			_kick *= -0.55
		_env *= _env_k
		var out := x * 0.35
		for k in modes:
			var y: float = _a1[k] * _y1[k] + _a2[k] * _y2[k] + _g[k] * x
			_y2[k] = _y1[k]
			_y1[k] = y
			out += y
		# high-pass the lot: the click RATE must not survive as a tone
		var hp := _hp_a * (_oy + out - _ox)
		_ox = out
		_oy = hp
		buf[i] = Vector2.ONE * clampf(hp * _level * 9.0, -1.0, 1.0)
	return buf


## Recorded clicks: each tick starts one of the real strikes (never the same one twice in a
## row, a little louder or softer each time); overlapping strikes simply add up, as they do on
## a real hub at speed.
func _render_grains(buf: PackedVector2Array, n: int) -> PackedVector2Array:
	for i in n:
		_level += (_gain - _level) * 0.0012
		if _rate > 0.0:
			_wob += (_rng.randf_range(-1.0, 1.0) - _wob * 0.002) * 0.0004
			_phase += _rate * (1.0 + clampf(_wob, -0.04, 0.04)) / SR
			if _phase >= _next:
				_phase -= _next
				_next = 1.0 + _rng.randf_range(-_jitter, _jitter)
				var g := _rng.randi_range(0, _gcount - 1)
				if g == _last_grain:
					g = (g + 1) % _gcount
				_last_grain = g
				var hit := _rng.randf_range(0.75, 1.0)
				if _rng.randf() < _weak:
					hit *= 0.5
				if _v_at.size() < 24:
					_v_at.append(g * _glen)
					_v_pos.append(0)
					_v_gain.append(hit)
		var out := 0.0
		var k := _v_at.size() - 1
		while k >= 0:
			out += _grains[_v_at[k] + _v_pos[k]] * _v_gain[k]
			_v_pos[k] += 1
			if _v_pos[k] >= _glen:
				_v_at.remove_at(k)
				_v_pos.remove_at(k)
				_v_gain.remove_at(k)
			k -= 1
		buf[i] = Vector2.ONE * clampf(out * _level * 0.55, -1.0, 1.0)
	return buf
