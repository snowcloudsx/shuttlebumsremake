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
## Why it must not be a clean pulse train: identical clicks at a steady rate are heard as a PITCH
## at the click rate (~240 Hz at 35 km/h): an engine. So every tick is a tiny burst of
## high-passed noise (no two alike, no low-frequency content), loudness is random per tick (no
## repeating pawl pattern, which beats like engine cylinders), timing scatters, the rings are
## short and bright, and the whole output is high-passed. The click RATE is still physical.

const SR := 32000.0
const POE := 54                  # engagement points per wheel revolution (a loud 54T ratchet)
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

var _gen: AudioStreamGeneratorPlayback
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


func _ready() -> void:
	var st := AudioStreamGenerator.new()
	st.mix_rate = SR
	st.buffer_length = 0.12
	stream = st
	_rng.seed = 5402
	_setup()
	if is_inside_tree():
		play()
		_gen = get_stream_playback()


func _setup() -> void:
	if not _a1.is_empty():
		return
	for m: Array in MODES:
		var w := TAU * float(m[0]) / SR
		var r := pow(0.001, 1.0 / (float(m[1]) * SR))     # -60 dB after the decay time
		_a1.append(2.0 * r * cos(w))
		_a2.append(-r * r)
		_g.append(float(m[2]) * (1.0 - r))                 # roughly level-matched modes
		_y1.append(0.0)
		_y2.append(0.0)
	_env_k = exp(-1.0 / (BURST * SR / 3.0))
	var rc := 1.0 / (TAU * HP_HZ)
	_hp_a = rc / (rc + 1.0 / SR)


## click_rate: clicks per second (0 = silent); gain: 0..1 loudness.
func set_state(click_rate: float, gain: float) -> void:
	_rate = clampf(click_rate, 0.0, 1400.0)
	_gain = clampf(gain, 0.0, 1.5)


## For coasting: wheel angular speed (rad/s) -> clicks per second.
static func clicks_for(wheel_omega: float) -> float:
	return POE * absf(wheel_omega) / TAU


func _process(_delta: float) -> void:
	if _gen == null:
		return
	var n := _gen.get_frames_available()
	if n <= 0:
		return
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
	for i in n:
		_level += (_gain - _level) * 0.0012               # ~25 ms smoothing, no zipper noise
		if _rate > 0.0:
			_wob += (_rng.randf_range(-1.0, 1.0) - _wob * 0.002) * 0.0004
			_phase += _rate * (1.0 + clampf(_wob, -0.05, 0.05)) / SR
			if _phase >= _next:
				_phase -= _next
				_next = 1.0 + _rng.randf_range(-JITTER, JITTER)
				# every snap is different: random strength, the odd weak / missed-looking one
				var hit := _rng.randf_range(0.55, 1.0)
				if _rng.randf() < 0.12:
					hit *= 0.35
				_env = maxf(_env, hit * tick_gain)
		# the snap: high-passed white noise under a ~0.35 ms envelope
		var noise := _rng.randf_range(-1.0, 1.0)
		var hn := noise - _nx
		_nx = noise * 0.55 + _nx * 0.45
		var x := hn * _env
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
