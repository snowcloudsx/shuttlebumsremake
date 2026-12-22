class_name MotorSynth
extends AudioStreamPlayer3D
## The electric motocross bike's motor (BikeCatalog "moto"), generated live like FreehubSynth.
## Everything is locked to how fast the motor turns, so it climbs and falls with the wheel:
##   whine   the motor's own torque ripple (6 and 12 a turn) and the gears it drives (19 a turn),
##           pulsing a little with each turn. Under load it's louder and gets an edge; regen is
##           softer and rounder; coasting is only gears.
##   hum     the current at a crawl, before there's a whine to hear
##   chain   the links dropping onto the front sprocket: a soft ticking that blurs into a rustle
## There is no idle: standing still it is silent, and then costs nothing (it stops itself).
## The top end is kept down on purpose (LOW_PASS, _shade): it's in your ears all day.
##
## Driven by set_state(rate, load, gain) every frame (RideAudio).

const SR := 24000.0
const BLOCK := 48                  # samples between looks at the state; everything glides across one
const MAX_RATE := 1900.0           # rad/s
const RIPPLE := 6.0                # torque ripple, a motor turn (its double too)
const GEAR := 19.0                 # teeth on the motor's gear
const LINKS := 14.0 / 3.29         # chain links a motor turn: front sprocket teeth / first reduction
const LOW_PASS := 4200.0           # Hz
const RATE_T := 0.016              # s the pitch takes to follow
const LOAD_T := 0.030              # ... the load
const GAIN_T := 0.030              # ... the loudness
const LOUD := 0.15                 # out of the synth at full load and gain 1: ~10 dB over the stock hub coasting

var chain := 1.0                   # the chain on its own (0 = none)
var _want_rate := 0.0
var _want_load := 0.0
var _want_gain := 0.0
var _rate := 0.0                   # smoothed: rad/s, -1..1, 0..1
var _load := 0.0
var _gain := 0.0
# what the last block ended on, so the next starts there: whine, second harmonic, gear, edge, hum, chain
var _g := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
var _turn := 0.0                   # 0..1 of a motor turn
var _hum := 0.0                    # hum's phase
var _link := 0.0
var _tick := 0.0                   # the current link's envelope
var _n1 := 0.0
var _lp := 0.0
var _lp2 := 0.0
var _quiet := 0.0
var _gen: AudioStreamGeneratorPlayback
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	var st := AudioStreamGenerator.new()
	st.mix_rate = SR
	st.buffer_length = 0.14 if OS.has_feature("web") else 0.10
	stream = st
	_rng.seed = 938


## rate: the motor's speed, rad/s; load: 0..1 driving, 0..-1 braking the wheel; gain: 0..1.
func set_state(rate: float, load: float, gain: float) -> void:
	_want_rate = clampf(absf(rate), 0.0, MAX_RATE)
	_want_load = clampf(load, -1.0, 1.0)
	_want_gain = clampf(gain, 0.0, 1.5)


## Quitting (or the scene going) with the stream still running crashed the game on its way out: a
## stopped generator is still read for one more block (its fade out) by the sound thread, which
## doesn't keep the stream alive itself. So: stop, let that block go by, and only then be freed.
func _exit_tree() -> void:
	if _gen == null and not playing:
		return
	stop()
	OS.delay_msec(60)
	_gen = null


func _process(delta: float) -> void:
	var silent := _want_gain <= 0.0 or _want_rate < 0.5
	_quiet = _quiet + delta if silent else 0.0
	if _quiet > 0.6:
		if playing:
			stop()
			_gen = null
		_rate = 0.0
		return
	if not playing or _gen == null:
		if silent or not is_inside_tree():
			return
		play()
		_gen = get_stream_playback()
	var n := _gen.get_frames_available() if _gen else 0
	if n > 0:
		_gen.push_buffer(render(n))


## How much of a tone at `hz` is let through: full to about 1.2 kHz, easing off above.
static func _shade(hz: float) -> float:
	return 1.0 / (1.0 + pow(hz / 2300.0, 2.0))


## n stereo frames at the current state (also used offline to measure and audition it).
func render(n: int) -> PackedVector2Array:
	var buf := PackedVector2Array()
	buf.resize(n)
	var lp_k := 1.0 - exp(-TAU * LOW_PASS / SR)
	var tick_k := exp(-1.0 / (0.0016 * SR))
	var i := 0
	while i < n:
		var m := mini(BLOCK, n - i)
		var dt := m / SR
		var r0 := _rate
		_rate += (_want_rate - _rate) * (1.0 - exp(-dt / RATE_T))
		_load += (_want_load - _load) * (1.0 - exp(-dt / LOAD_T))
		_gain += (_want_gain - _gain) * (1.0 - exp(-dt / GAIN_T))
		var rev := _rate / TAU                          # turns a second
		var drive := pow(maxf(_load, 0.0), 0.7)
		var regen := maxf(-_load, 0.0)
		var going := smoothstep(6.0, 130.0, _rate)
		# (fast, wind and tyres carry the ride: it doesn't keep getting louder)
		var out := _gain * LOUD * lerpf(1.0, 0.88, smoothstep(600.0, 1300.0, _rate))
		var whine := going * (0.16 + 0.84 * drive + 0.30 * regen)
		var to := [
			out * 0.62 * whine * _shade(rev * RIPPLE),
			out * 0.30 * going * (0.05 + 0.95 * drive + 0.15 * regen) * _shade(rev * RIPPLE * 2.0),
			out * 0.52 * going * (0.24 + 0.60 * drive + 0.34 * regen) * _shade(rev * GEAR),
			0.9 * drive + 0.15 * regen,
			out * 0.55 * smoothstep(1.0, 14.0, _rate) * (1.0 - smoothstep(60.0, 300.0, _rate)) * (0.10 + 0.90 * drive + 0.3 * regen),
			out * chain * 0.62 * smoothstep(8.0, 260.0, _rate) * (0.55 + 0.45 * maxf(drive, regen)),
		]
		var q := 1.0 / m
		var inc := r0 / TAU / SR
		var inc_d := (_rate / TAU / SR - inc) * q
		var a0 := _g[0]
		var a1 := _g[1]
		var a2 := _g[2]
		var a3 := _g[3]
		var a4 := _g[4]
		var a5 := _g[5]
		var d0: float = (to[0] - a0) * q
		var d1: float = (to[1] - a1) * q
		var d2: float = (to[2] - a2) * q
		var d3: float = (to[3] - a3) * q
		var d4: float = (to[4] - a4) * q
		var d5: float = (to[5] - a5) * q
		var hum_inc := (84.0 + rev * 3.0) / SR
		for j in m:
			inc += inc_d
			a0 += d0
			a1 += d1
			a2 += d2
			a3 += d3
			a4 += d4
			a5 += d5
			_turn += inc
			if _turn >= 1.0:
				_turn -= 1.0
			var a := TAU * _turn
			var turn := sin(a)
			var two := sin(RIPPLE * 2.0 * a)
			# (the edge: the ripple bent by its own double, as the current does under load)
			var v := (a0 * sin(RIPPLE * a + a3 * two) + a1 * two) * (1.0 + 0.16 * turn) \
				+ a2 * sin(GEAR * a + 0.35 * turn) * (1.0 - 0.22 * turn)
			if a4 > 0.0004:
				_hum += hum_inc
				if _hum >= 1.0:
					_hum -= 1.0
				v += a4 * sin(TAU * _hum + 0.5 * sin(TAU * 2.0 * _hum))
			_link += inc * LINKS
			if _link >= 1.0:
				_link -= 1.0
				_tick = _rng.randf_range(0.45, 1.0)     # no two links alike, or it would be a tone
			_tick *= tick_k
			var noise := _rng.randf_range(-1.0, 1.0)
			v += (noise - _n1) * a5 * (_tick + 0.05)
			_n1 = noise
			_lp += (v - _lp) * lp_k
			_lp2 += (_lp - _lp2) * lp_k
			buf[i + j] = Vector2(_lp2, _lp2)
		for k in 6:
			_g[k] = to[k]
		i += m
	return buf
