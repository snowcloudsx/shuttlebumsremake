class_name EngineSynth
extends MotorSynth
## The 450 four-strokes' engine (BikeCatalog "moto" with "gears"), generated live like the electric
## motor. One big cylinder, so it fires once every two turns: 17 times a second ticking over, 90 flat
## out, and every one of them is heard.
##   pulse     the exhaust valve opening: a hard edge under load, a soft puff off the gas. No two are
##             quite the same, least of all at a tick-over.
##   pipe      the pulse runs down the exhaust and back, upside down: a short echo of itself that
##             gives it its hollow bark
##   rasp      gas rushing out after each pulse
##   intake    the same cylinder breathing in, half way round: a honk with the throttle open
##   valves    a light ticking from the top end and the chain
## Off the gas at speed it pops now and then. It idles at a standstill, so it only stops when it's
## told to be quiet.

const PIPE := 88                # samples there and back: 0.9 m of pipe, at the speed of sound in hot gas
const BACK := -0.52             # what comes back up it
const LOUD_ENGINE := 0.80

## Its voice, bike by bike: how bright, how much bark, how much intake.
var tone := 1.0

var _cyc := 0.0                 # 0..1 of two turns
var _e1 := 0.0                  # the pulse: a fast rise, a slower fall
var _e2 := 0.0
var _rise := 0.0
var _size := 1.0                # this firing's own strength
var _in := 0.0
var _pipe := PackedFloat32Array()
var _at := 0
var _damp := 0.0
var _hp := 0.0
var _hp_x := 0.0
var _pop := 0.0
var _a := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])      # what the last block ended on: pulse, rasp, intake, valves


func _ready() -> void:
	super()
	_pipe.resize(PIPE)
	_rng.seed = 450


func render(n: int) -> PackedVector2Array:
	if _pipe.is_empty():
		_pipe.resize(PIPE)
	var buf := PackedVector2Array()
	buf.resize(n)
	var i := 0
	while i < n:
		var m := mini(BLOCK, n - i)
		var dt := m / SR
		var r0 := _rate
		_rate += (_want_rate - _rate) * (1.0 - exp(-dt / RATE_T))
		_load += (_want_load - _load) * (1.0 - exp(-dt / LOAD_T))
		_gain += (_want_gain - _gain) * (1.0 - exp(-dt / GAIN_T))
		var drive := maxf(_load, 0.0)
		var held := maxf(-_load, 0.0)
		var fast := clampf(_rate / 1180.0, 0.0, 1.1)              # 0..1 up to 11300 rpm
		var alive := smoothstep(20.0, 120.0, _rate)
		var out := _gain * LOUD_ENGINE * alive
		# (more firings a second carry more; the ear's had enough before the limiter)
		var level := lerpf(0.62, 0.50, fast) * (0.34 + 0.66 * pow(drive, 0.8) + 0.10 * held)
		var to := [out * level * 2.1, out * level * (0.10 + 0.34 * drive) * tone, out * (0.05 + 0.40 * drive) * smoothstep(0.1, 0.6, fast), out * (0.012 + 0.030 * fast)]
		var q := 1.0 / m
		var inc := r0 / TAU * 0.5 / SR
		var inc_d := (_rate / TAU * 0.5 / SR - inc) * q
		var hz := maxf(_rate / TAU * 0.5, 8.0)
		# the pulse is a share of the turn: long and round ticking over, a crack flat out
		var k1 := exp(-hz * 34.0 / SR)
		var k2 := exp(-hz * lerpf(120.0, 260.0, drive) / SR)
		var k_in := exp(-hz * 14.0 / SR)
		var k_damp := 1.0 - exp(-TAU * lerpf(1100.0, 2600.0, drive) / SR)
		var open := 1.0 - exp(-TAU * (lerpf(900.0, 3400.0, 0.35 * fast + 0.65 * drive) * tone) / SR)
		var a0 := _a[0]
		var a1 := _a[1]
		var a2 := _a[2]
		var a3 := _a[3]
		var d0: float = (to[0] - a0) * q
		var d1: float = (to[1] - a1) * q
		var d2: float = (to[2] - a2) * q
		var d3: float = (to[3] - a3) * q
		for j in m:
			inc += inc_d
			a0 += d0
			a1 += d1
			a2 += d2
			a3 += d3
			var was := _cyc
			_cyc += inc
			if _cyc >= 1.0:
				_cyc -= 1.0
				# (uneven: a big single hunts at a tick-over, and evens out as it's worked)
				var loose := lerpf(0.30, 0.07, maxf(drive, minf(fast * 2.0, 0.8)))
				_size = 1.0 + _rng.randf_range(-loose, loose)
				if held > 0.15 and fast > 0.35 and _rng.randf() < 0.035:
					_size *= 2.6                  # unburnt fuel going off down the pipe
				_e1 = _size
				_e2 = _size
			elif was < 0.5 and _cyc >= 0.5:
				_in = 1.0
			_e1 *= k1
			_e2 *= k2
			_in *= k_in
			var noise := _rng.randf_range(-1.0, 1.0)
			var x := (_e1 - _e2) * a0 + noise * _e1 * a1
			# down the pipe and back
			var back := _pipe[_at]
			_damp += (back - _damp) * k_damp
			var v := x + BACK * _damp
			_pipe[_at] = v
			_at += 1
			if _at == PIPE:
				_at = 0
			v += a2 * _in * (0.55 * sin(TAU * 5.5 * _cyc) + 0.12 * noise) + a3 * (noise - _n1)
			_n1 = noise
			_lp += (v - _lp) * open
			_lp2 += (_lp - _lp2) * open
			# no push of air that just stands there
			_hp = 0.992 * (_hp + _lp2 - _hp_x)
			_hp_x = _lp2
			var s := _hp / (1.0 + absf(_hp) * 0.9)
			buf[i + j] = Vector2(s, s)
		for k in 4:
			_a[k] = to[k]
		i += m
	return buf
