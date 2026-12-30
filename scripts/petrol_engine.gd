class_name PetrolEngine
extends RefCounted
## A four-stroke motocross engine with its clutch and gearbox (BikeCatalog "moto" with "gears"):
## what it can push the rear wheel with now, how fast it's turning, which gear it's in.
##
##   "curve"    [rpm, Nm] flat out, measured at the rear wheel and counted back to the crank (a dyno's
##              figure), so nothing's lost to the chain after it
##   "gears"    engine turns for one turn of the rear wheel, gear by gear: primary x gear x sprockets
##   "idle", "limiter"   rpm
##   "shift"    rpm it changes up at, off the gas and flat out, and down at, the same
##   "launch"   rpm the clutch is slipped at to get going, flat out
##   "drag"     Nm the engine holds back with, off the gas: at a standstill, and more for every 1000 rpm
##   "crank"    kg m^2 of crankshaft, flywheel and clutch. In a low gear spinning them up takes a good
##              part of the push: a 450 in first pulls as if it were 45 kg heavier
##
## By hand (`manual`, the Gears setting) the player changes gear, on the ground or in the air: change().
## Automatic, the rider does it by themselves, never in the air. Either way it's a short cut of the
## ignition going up, no clutch, as they do; the optional clutch overrides the launch assist.

const RPM := 60.0 / TAU
const CUT := 0.075              # s without drive, changing up
const CUT_DOWN := 0.11          # ... and down
const REST := 0.24              # s between two changes
const OVER := 1.06              # x the limiter: by hand it won't go down into a gear that turns it faster than this

const BOG := [1.0, 0.8, 0.5, 0.36, 0.28]      # of the "launch" revs held on the clutch, gear by gear, by hand

var spec := {}
var gears: Array = []
var wheel_r := 0.34
var gear := 0                   # 0: first
var rpm := 0.0
var load := 0.0                 # how hard it's working: 0..1 driving, 0..-1 holding back (its sound)
var cut := 0.0                  # s left of a change
var locked := 0.0               # rpm the wheel would turn it at with the clutch out
var _gas := 0.0
var _wheel := 0.0               # the wheel's speed without its flutter (a tyre slips and bites tick by tick)
var _since := 9.0
var _new := true                # just set down, maybe already rolling: any gear will do
var manual := false             # the player changes gear (not in tests, or for other riders)
var rolling := 0.0              # rad/s the wheel turns, or would once it's back on the ground
var hand_clutch := false
var pulled := false
var coupling := 1.0
var stalled := false
var restart := 0.0
var kick := 0.0             # stored crank speed released into first/second gear
var _bog_time := 0.0
var _armed := false
var limiting := 0.0             # s it's been held on the limiter


func _init(moto: Dictionary, r: float) -> void:
	spec = moto
	gears = moto["gears"]
	wheel_r = r
	rest()


## Stood still, in first, ticking over.
func rest() -> void:
	gear = 0
	rpm = float(spec["idle"])
	load = 0.0
	cut = 0.0
	locked = 0.0
	_gas = 0.0
	_since = 9.0
	_new = true
	rolling = 0.0
	limiting = 0.0
	pulled = false
	coupling = 1.0
	stalled = false
	restart = 0.0
	kick = 0.0
	_bog_time = 0.0
	_armed = false


## The lever opens quickly and feeds torque back through the friction zone.
## At spawn the rider holds the bite point until the first launch.
func clutch_step(dt: float, enabled: bool, lever: bool, gas: float) -> void:
	hand_clutch = enabled
	if not enabled:
		if stalled:
			rpm = float(spec["idle"])
		stalled = false
		restart = 0.0
		_armed = false
		_bog_time = 0.0
		kick = 0.0
		coupling = 1.0
		pulled = false
		return
	if stalled:
		restart = restart + dt if lever else 0.0
		if restart >= 0.55:
			stalled = false
			rpm = float(spec["idle"])
			restart = 0.0
			_armed = false
			_bog_time = 0.0
	if lever:
		kick = 0.0
	elif pulled and not stalled:
		var excess := maxf(rpm - locked, 0.0)
		kick = smoothstep(1800.0, 7000.0, excess) * gas * (1.0 - coupling)
		_armed = true
	else:
		kick = move_toward(kick, 0.0, dt / 0.33)
	pulled = lever
	coupling = move_toward(coupling, 0.0 if lever else 1.0, dt / (0.035 if lever else 0.115))


## Nm at the crank, flat out at that rpm.
static func torque_at(curve: Array, at: float) -> float:
	if at <= float(curve[0][0]):
		return float(curve[0][1])
	for i in range(1, curve.size()):
		if at <= float(curve[i][0]):
			return lerpf(float(curve[i - 1][1]), float(curve[i][1]), inverse_lerp(float(curve[i - 1][0]), float(curve[i][0]), at))
	return float(curve[-1][1])


## 0 ticking over .. 1 on the limiter.
func revs() -> float:
	return clampf(inverse_lerp(float(spec["idle"]), float(spec["limiter"]), rpm), 0.0, 1.0)


func ratio() -> float:
	return float(gears[gear])


## One step. wheel: how fast the rear wheel turns, rad/s; ground: how fast it would, rolling (a locked
## or spinning one is no reason to change gear); gas 0..1: what of its push is being used.
func turn(dt: float, wheel: float, ground: float, gas: float, shift := true) -> void:
	_gas = lerpf(_gas, clampf(gas, 0.0, 1.0), 1.0 - exp(-dt / 0.10))
	cut = maxf(cut - dt, 0.0)
	_since += dt
	_wheel = lerpf(_wheel, wheel, 1.0 - exp(-dt / 0.05))
	var limiter := float(spec["limiter"])
	if _new:
		_new = false
		_wheel = wheel
		while gear < gears.size() - 1 and ground * ratio() * RPM > float(spec["shift"][1]) * 0.8:
			gear += 1
	if shift and not manual and not pulled and not stalled and _since > REST:
		var at := ground * ratio() * RPM
		var s: Array = spec["shift"]
		var up := lerpf(s[0], s[1], smoothstep(0.10, 0.85, _gas))
		var down := lerpf(s[2], s[3], smoothstep(0.35, 1.0, _gas))
		if gear < gears.size() - 1 and (at > up or _wheel * ratio() * RPM > limiter * 0.985):
			_change(1, CUT)
		elif gear > 0 and at < down and at * float(gears[gear - 1]) / ratio() < up * 0.9:
			_change(-1, CUT_DOWN)
	locked = _wheel * ratio() * RPM
	if stalled:
		rpm = 0.0
		load = 0.0
		limiting = 0.0
		return
	if hand_clutch:
		var idle := float(spec["idle"])
		if locked > idle or gas > 0.15:
			_armed = true
		var bog := _armed and coupling >= 0.99 and locked < idle * 0.58 and cut <= 0.0
		_bog_time = _bog_time + dt if bog else 0.0
		if _bog_time >= 0.22:
			stalled = true
			rpm = 0.0
			load = 0.0
			limiting = 0.0
			kick = 0.0
			return
		if pulled or coupling < 1.0 or bog:
			var free := lerpf(idle, limiter, sqrt(clampf(gas, 0.0, 1.0)))
			var target := lerpf(free, minf(locked, limiter), coupling)
			rpm = move_toward(rpm, target, dt * (32500.0 if target > rpm else 16000.0 + 23000.0 * coupling))
			limiting = limiting + dt if rpm > limiter - 130.0 else 0.0
			return
	var bite := 1.0 if gear == 0 else 0.8
	if manual and gear > 1:                # (pulling away in too high a gear, the clutch can't keep it up on the boil)
		bite = BOG[mini(gear, BOG.size() - 1)]
	var slip := lerpf(float(spec["idle"]), float(spec["launch"]) * bite, maxf(_gas, gas * 0.7))
	var to := minf(maxf(locked, slip if cut <= 0.0 else float(spec["idle"])), limiter)
	rpm = lerpf(rpm, to, 1.0 - exp(-dt / (0.022 if locked > slip else 0.07)))
	limiting = limiting + dt if manual and gas > 0.3 and cut <= 0.0 and rpm > limiter - 130.0 else 0.0


## The ignition cutting in and out on the limiter: true while it's cut (its stutter is the sign to change up).
func stutters() -> bool:
	return limiting > 0.05 and fposmod(limiting * 13.0, 1.0) < 0.45


## By hand: a gear up (1) or down (-1). False if there isn't one, or it would turn the engine too fast.
func change(by: int) -> bool:
	var to := gear + by
	if to < 0 or to >= gears.size():
		return false
	if by < 0 and rolling * float(gears[to]) * RPM > float(spec["limiter"]) * OVER:
		return false
	_new = false
	_change(by, CUT if by > 0 else CUT_DOWN)
	return true


func _change(by: int, time: float) -> void:
	gear += by
	cut = time
	_since = 0.0


## N it can push at the tyre with now, flat out, on a bike and rider of `mass` kg.
func force(mass: float) -> float:
	if stalled or cut > 0.0:
		return 0.0
	var limiter := float(spec["limiter"])
	var pull := torque_at(spec["curve"], rpm)
	if manual:                             # (below the bottom of the dyno's run it chugs)
		pull *= clampf(rpm / float(spec["curve"][0][0]), 0.25, 1.0)
	var f := pull * (1.0 - smoothstep(limiter - 160.0, limiter, locked)) * ratio() / wheel_r
	# (its own weight to spin up too, once the clutch is out)
	return f * coupling / (1.0 + heavier() / mass * clampf(locked / maxf(rpm, 1.0), 0.0, 1.0))


## kg the turning crank adds to what the engine has to push, in this gear.
func heavier() -> float:
	return float(spec["crank"]) * pow(ratio() / wheel_r, 2.0)


## Nm at the crank it holds back with, off the gas.
func drag() -> float:
	var d: Array = spec["drag"]
	return float(d[0]) + float(d[1]) * rpm / 1000.0


## N it brakes the rear wheel with, off the gas (the clutch is in below a fast tick-over).
func brake(mass: float) -> float:
	if stalled or cut > 0.0:
		return 0.0
	var idle := float(spec["idle"])
	return coupling * drag() * ratio() / wheel_r / (1.0 + heavier() / mass) * smoothstep(idle, idle * 1.5, locked)
