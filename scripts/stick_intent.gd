class_name StickIntent
extends RefCounted
## Settings > Riding > Consistent tricks (controller). Thumbs are never exact: the left stick is still
## steering or pulling back off the lip while the right one whips, and a push sideways is always a bit
## diagonal. This works out which trick is meant in the air and keeps the rest out of it:
## - unless pitch is split, whipping wins: the left stick can't start a 360 or a flip until it's been let go
## - a 360 takes a firm sideways push held for a moment, then keeps going until the stick is let go
## - a mostly sideways push is all sideways, a mostly forward / back one all lean
## - three quarters of a push is already a full whip (less is still a smaller one)
## step() runs after the inputs are read; main.gd only uses it for a controller. Preload, body throws
## and Classic air have their own rules for what starts a trick, so it stays out of those.

const WHIP_ON := 0.25          # this much whip is a whip ...
const WHIP_OFF := 0.12         # ... until it's back to this
const WHIP_FULL := 0.72        # a full whip from here
const SPIN_PUSH := 0.70        # how far over a 360 takes ...
const SPIN_HOLD := 0.10        # s held there ...
const SPIN_HOLD_LIP := 0.15    # ... or this long when the stick was already over at takeoff (a carved lip)
const SPIN_BACK := 0.25        # s in which starting a whip still takes a 360 back
const LEAN_HOLD_LIP := 0.18    # s a lean still held from the lip stays gentle
const LEAN_SOFT := 0.2         # up to here leaning trims the nose and leaves a whip alone
const LET_GO := 0.3

var whipping := false
var spin := 0.0                # -1 / 1: the 360 that's going (in_steer's sign)
var _air := false
var _held_lip := false         # the left stick was over at takeoff and hasn't been let go since
var _blocked := false          # ... or it was held while whipping
var _t := 0.0                  # s in the air
var _spin_t := 0.0
var _push_t := 0.0
var _side := false             # the left stick is a sideways one


func clear() -> void:
	whipping = false
	spin = 0.0
	_air = false
	_blocked = false
	_t = 0.0
	_push_t = 0.0


## one_stick: leaning is on the left stick, with the steering (else it's with the whip, on the right).
func step(bike: Bike, dt: float, one_stick: bool) -> void:
	bike.stick_spin = 0
	if bike.body_throw or bike.classic_air or bike.preload_tricks:
		clear()
		return
	if bike.since_ground <= 0.08 or bike.grinding or bike.is_crashed:
		bike.stick_spin = -1      # (already said at takeoff: the bike is in the air a tick before this knows)
		clear()
		return
	var steer := bike.in_steer
	var lean := bike.in_pitch
	var whip := bike.in_whip
	if not _air:
		_air = true
		_side = absf(steer) >= absf(lean)
		_held_lip = maxf(absf(steer), absf(lean)) > 0.5
	_t += dt
	var push := Vector2(steer, lean).length() if one_stick else absf(steer)
	if push < LET_GO:
		_held_lip = false
		_blocked = false
	# the stick's two directions: a firm push is one of them
	if one_stick:
		if _side and absf(lean) > absf(steer) * 1.25:
			_side = false
		elif not _side and absf(steer) > absf(lean) * 1.25:
			_side = true
		var keep := 1.0 - smoothstep(0.45, 0.7, push)
		if _side:
			lean *= keep
			steer = lerpf(minf(push, 1.0) * signf(steer), steer, keep)
		else:
			steer *= keep
			lean = lerpf(minf(push, 1.0) * signf(lean), lean, keep)
	if bike.flipping != 0.0:
		# going round: nothing to work out
		bike.stick_spin = -1
		bike.in_pitch = lean
		bike.in_steer = steer
		whipping = false
		return
	var whip_meant := absf(whip) > (WHIP_OFF if whipping else WHIP_ON) and (one_stick or whipping or absf(whip) >= absf(lean))
	# Split controls keep left-stick spin independent of right-stick whip.
	var split_whip := bike.split_pitch and whip_meant and bike._turndown_ask() == 0.0
	if split_whip:
		lean = clampf(lean, -LEAN_SOFT, LEAN_SOFT)
	if spin != 0.0:
		_spin_t += dt
		if whip_meant and not split_whip and not whipping and _spin_t < SPIN_BACK:
			spin = 0.0                    # the whip was what was meant
			_blocked = true
		elif push < LET_GO or steer * spin < 0.0:
			spin = 0.0
			_push_t = 0.0
	whipping = whip_meant
	if spin != 0.0:
		bike.stick_spin = 1
		bike.in_steer = spin
		bike.in_pitch = 0.0 if one_stick else lean
	elif whipping and not split_whip:
		_blocked = _blocked or push >= LET_GO
		bike.stick_spin = -1
		bike.in_pitch = clampf(lean, -LEAN_SOFT, LEAN_SOFT)
		# (still over from the lip it only counts half; pushed on purpose it's a tabletop or a turndown)
		var turndown := bike.steer_turndowns and steer * whip > 0.0 \
			or bike.hard_turndowns and bike.td_stick >= Bike.TD_STICK_FROM
		bike.in_steer = steer * 0.5 if _held_lip and not turndown else steer
	else:
		if (_side or split_whip) and absf(steer) >= SPIN_PUSH and not _blocked:
			_push_t += dt
		else:
			_push_t = 0.0
		if _push_t >= (SPIN_HOLD_LIP if _held_lip else SPIN_HOLD):
			spin = signf(steer)
			_spin_t = 0.0
		bike.stick_spin = -1 if spin == 0.0 else 1
		bike.in_steer = spin if spin != 0.0 else steer
		if _blocked and one_stick or _held_lip and _t < LEAN_HOLD_LIP:
			lean = clampf(lean, -LEAN_SOFT, LEAN_SOFT)
		bike.in_pitch = lean
	bike.in_whip = clampf(whip / WHIP_FULL, -1.0, 1.0)
