class_name RiderBody
extends RefCounted
## The rider's upper body as its own sprung mass, hanging off the bike through the arms and
## legs (day2video1: the bike pitches, drops, leans and whips *under* a steady rider).
##
## State is the pelvis position / velocity and the upper-body orientation / spin in world
## space, stepped at the physics rate. The bike drags it along with soft springs, so:
##  - a dip or a landing moves the bike first; the body follows a beat later and the legs and
##    arms stretch or fold in between (absorption)
##  - in corners the body leans only part of the way the bike does
##  - through a whip the body keeps facing the direction of travel while the bike swings
## Limits are the reach of the limbs: rider.gd clamps the pelvis within reach of the grips and
## pedals, and the body takes that correction (its relative speed into the limit is removed).
##
## The bike's handling physics still carry the rider's mass; this is the rider's own motion
## on top of it.

# linear spring per rider-frame axis (x side, y up, z back): natural frequency (Hz), damping
const FREQ := Vector3(2.4, 1.7, 2.6)        # (y 2.0 -> 1.7, user 2026-12-18: the arms and legs soak more, the chest stays stiller)
const ZETA := 0.62
# how far the pelvis may move from its riding position (m), rider frame
const MIN_OFF := Vector3(-0.40, -0.48, -0.34)
const MAX_OFF := Vector3(0.40, 0.14, 0.34)
# orientation spring
const ROT_FREQ := 2.0                        # (2.3 -> 2.0: the body flows a beat behind the bike)
const ROT_ZETA := 0.72
# how much of the bike's lean / pitch the body takes (0 = stays upright, 1 = rigid with bike)
const LEAN_SHARE_GROUND := 0.5
const LEAN_SHARE_AIR := 0.3
# how much the body turns toward the direction of travel instead of where the bike points
const YAW_TO_TRAVEL_GROUND := 0.45
const YAW_TO_TRAVEL_AIR := 0.7
# orientation limits relative to the bike (rad): yaw, pitch, roll
const MAX_REL := Vector3(1.2, 1.0, 1.6)

var pos := Vector3.ZERO          # pelvis, world
var vel := Vector3.ZERO
var basis := Basis()             # upper body, world
var spin := Vector3.ZERO         # angular velocity, world
var look_basis := Basis()        # the body's motion WITHOUT the body pose (first-person cameras)
var look_spin := Vector3.ZERO
var _bike_spin := Vector3.ZERO   # low-passed bike angular velocity (what the body damps against)
var _primed := false
var trail_motion := false
var bump_response := 1.0


var hip_lead := 0.0
var turn_lead := 0.0
var air_turn_share := 0.0
var loose := 1.0                  # Movesets style: > 1 trails further behind the bike, < 1 sits tighter
## Body movement beta (setting): the arms and legs get about twice the room, and the height spring
## is stiff so the hips follow Bike's level-head target (which moves them against the bumps) closely
## (reference clips: bike pitches 15-20 deg over rollers, the head barely moves).
var beta := false
var _sky_vel := Vector3.ZERO
const BETA_FREQ_Y := 2.4          # (firmer than 1.7: the hips follow the level-head target from Bike, which is already smooth)
const BETA_MIN_Y := -0.55
const BETA_MAX_Y := 0.30


## Puts the body exactly in its riding position on the bike, moving with it.
func reset(frame: Transform3D, rest_local: Vector3, point_vel: Vector3, bike_spin: Vector3) -> void:
	pos = frame * rest_local
	vel = point_vel
	basis = frame.basis.orthonormalized()
	spin = bike_spin
	look_basis = basis
	look_spin = bike_spin
	_bike_spin = bike_spin
	_sky_vel = point_vel
	_primed = true


func is_primed() -> bool:
	return _primed


## One physics step.
## frame: the rider frame in world space (the bike's transform); rest_local: the riding-position
## pelvis in that frame (body pose offset included); point_vel: the bike's velocity at that point;
## travel: horizontal travel direction (unit) or zero; airborne: both wheels off the ground.
## pose_rel: body-pose rotation relative to the bike as euler YXZ (x chest pitch, y hip twist,
## z roll); roll_w: how much the pose roll replaces the natural one (0..1; whips in the air).
## lead / lead_w: in a 360 the shoulders turn `lead` rad ahead of the bike instead of staying with
## the travel (which hung back against the spin, then snapped round past sideways).
func step(dt: float, frame: Transform3D, rest_local: Vector3, point_vel: Vector3, bike_spin: Vector3,
		travel: Vector3, airborne: bool, pose_rel := Vector3.ZERO, roll_w := 0.0, lead := 0.0, lead_w := 0.0) -> void:
	var fb := frame.basis.orthonormalized()
	if not _primed or pos.distance_to(frame * rest_local) > 1.5:
		reset(frame, rest_local, point_vel, bike_spin)
		return
	# ---- position: anisotropic spring-damper toward the riding position, in the rider frame
	var w := (Vector3(FREQ.x, BETA_FREQ_Y, FREQ.z) if beta else FREQ) * TAU / loose
	# frame is where the bike will be after this tick and pos is where the body is before it:
	# compare like with like (the target as of now), or at steady speed the body settles one
	# tick of travel ahead of the bike (the rider - and the first-person eye - crept forward
	# with speed)
	var e := fb.transposed() * (frame * rest_local - point_vel * dt - pos)
	var vr := fb.transposed() * (vel - point_vel)
	if beta:
		# skyhook: up/down is damped against the bike's *smoothed* speed, so quick bumps (a rough
		# lane, roots) go into the arms and legs instead of through the damper into the body
		_sky_vel = _sky_vel.lerp(point_vel, 1.0 - exp(-dt / 0.12))
		var response := 1.0 if airborne else bump_response
		vr.y = lerpf(vr.y, (fb.transposed() * (vel - _sky_vel)).y, minf(response, 1.0))

		w.y *= 1.0 + 0.75 * maxf(1.0 - response, 0.0) - 0.4 * maxf(response - 1.0, 0.0) * (1.0 - smoothstep(0.06, 0.16, absf(e.y)))
	else:
		_sky_vel = point_vel
	if trail_motion and not airborne:
		# The hips lead by up to 4 cm, then settle as the bike catches up.
		var across := clampf(hip_lead + fb.x.y, -1.0, 1.0)
		e.x += 0.04 * across * absf(hip_lead)
		w.x *= 1.0 + 0.55 * absf(across * hip_lead)
		# Let the bike move vertically under the rider over small chatter.
		# Keep normal support for big hits.
		var soften := bump_response * (1.0 - smoothstep(0.04, 0.14, absf(e.y)))
		w.y *= 1.0 - 0.12 * soften
		vr.y *= 1.0 - 0.10 * soften
	var a := Vector3(w.x * w.x * e.x - 2.0 * ZETA * w.x * vr.x,
		w.y * w.y * e.y - 2.0 * ZETA * w.y * vr.y,
		w.z * w.z * e.z - 2.0 * ZETA * w.z * vr.z)
	vel += fb * a * dt
	pos += vel * dt
	_limit_offset(frame, rest_local, point_vel)

	# ---- orientation: lean part of the way with the bike, face the direction of travel
	_bike_spin = _bike_spin.lerp(bike_spin, 1.0 - exp(-dt / 0.25))
	var share := lerpf(LEAN_SHARE_AIR, LEAN_SHARE_GROUND, air_turn_share) if airborne else LEAN_SHARE_GROUND
	var bike_tilt := acos(clampf(fb.y.y, -1.0, 1.0))
	# big rotations (flips, crashes in progress) have to be followed; a whip laid over on its side
	# (nose still near level) in the air doesn't: the body stays up over the bike (reference clips).
	# Following it rolled the body down onto the bike as a whip was let go (shoulders 47 deg over).
	if airborne and fb.y.y > 0.0:
		bike_tilt = minf(bike_tilt, asin(clampf(absf(fb.z.y), 0.0, 1.0)))
	share = lerpf(share, 1.0, smoothstep(0.9, 1.6, bike_tilt))
	var up_t := Vector3.UP.slerp(fb.y, share).normalized()
	var bike_fwd := -fb.z
	var fwd_t := bike_fwd
	if travel.length_squared() > 0.25:
		var to_travel := YAW_TO_TRAVEL_AIR if airborne else YAW_TO_TRAVEL_GROUND
		var flat := Vector3(bike_fwd.x, 0.0, bike_fwd.z)
		if flat.length_squared() > 0.01 and flat.normalized().dot(travel) > -0.2:
			fwd_t = bike_fwd + (travel - flat.normalized()) * to_travel * flat.length()
	if lead_w > 0.0:
		fwd_t = fwd_t.lerp(bike_fwd.rotated(fb.y, lead), lead_w)
	fwd_t = (fwd_t - up_t * fwd_t.dot(up_t))
	if fwd_t.length_squared() < 0.0001:
		fwd_t = bike_fwd - up_t * bike_fwd.dot(up_t)
	fwd_t = fwd_t.normalized()
	var target := Basis(fwd_t.cross(up_t).normalized(), up_t, -fwd_t)   # x = right, -z = forward
	# the camera body keeps the old, pose-free motion
	var lb := _spring(look_basis, look_spin, target, dt)
	look_basis = lb[0]
	look_spin = lb[1]
	var lrel := (fb.transposed() * look_basis).get_euler(EULER_ORDER_YXZ)
	var llim := Vector3(0.6, 1.0, 0.75)
	if lrel.clamp(-llim, llim) != lrel:
		look_basis = fb * Basis.from_euler(lrel.clamp(-llim, llim), EULER_ORDER_YXZ)
		look_spin = bike_spin
	if pose_rel != Vector3.ZERO or roll_w > 0.0:
		target = fb * pose_relative(fb.transposed() * target, pose_rel, roll_w)
	# Apply after the camera target. Leave pitch and yaw on their usual springs.
	var roll_axis := -fb.z
	var drive := turn_lead * air_turn_share if airborne else turn_lead
	if drive != 0.0:
		var margin := 1.0 - smoothstep(0.75, 1.15, bike_tilt)
		# Lead across the bike on direction changes, then fade back to the held lean.
		var opposite := smoothstep(0.0, 0.6, fb.x.y * drive)
		var extra_angle := deg_to_rad(13.0) * margin + deg_to_rad(17.0) * opposite
		target = target.rotated(roll_axis, extra_angle * drive)
	var dq := (target * basis.inverse()).get_rotation_quaternion()
	var err := dq.get_axis() * dq.get_angle() if dq.get_angle() > 0.00001 else Vector3.ZERO
	if dq.get_angle() > PI:
		err = -dq.get_axis() * (TAU - dq.get_angle())
	var wr := ROT_FREQ * TAU / loose
	var accel := err * wr * wr - (spin - _bike_spin) * 2.0 * ROT_ZETA * wr
	if drive != 0.0:
		var faster := wr * (1.0 + 1.6 * absf(drive))
		var roll_accel := err.dot(roll_axis) * faster * faster - (spin - _bike_spin).dot(roll_axis) * 2.0 * ROT_ZETA * faster
		accel += roll_axis * (roll_accel - accel.dot(roll_axis))
	spin += accel * dt
	if spin.length_squared() > 0.0001:
		basis = Basis(spin.normalized(), spin.length() * dt) * basis
	basis = basis.orthonormalized()
	_limit_rotation(fb, bike_spin)


func _spring(b: Basis, w: Vector3, target: Basis, dt: float) -> Array:
	var dq := (target * b.inverse()).get_rotation_quaternion()
	var err := dq.get_axis() * dq.get_angle() if dq.get_angle() > 0.00001 else Vector3.ZERO
	if dq.get_angle() > PI:
		err = -dq.get_axis() * (TAU - dq.get_angle())
	var wr := ROT_FREQ * TAU
	w += (err * wr * wr - (w - _bike_spin) * 2.0 * ROT_ZETA * wr) * dt
	if w.length_squared() > 0.0001:
		b = Basis(w.normalized(), w.length() * dt) * b
	return [b.orthonormalized(), w]


## Pose-free body orientation relative to the rider frame (first-person cameras).
func look_local_basis(frame: Transform3D) -> Basis:
	return frame.basis.orthonormalized().transposed() * look_basis


## Applies a body pose (see step) to a natural body orientation relative to the bike.
static func pose_relative(natural_rel: Basis, pose_rel: Vector3, roll_w: float) -> Basis:
	# body = bike * rel, rel = roll(z) * twist(y) * chest(x): the body un-rolls from the laid-over
	# bike, twists about its own upright axis, then bends at the chest
	var e := natural_rel.get_euler(EULER_ORDER_YXZ)
	var w := clampf(roll_w, 0.0, 1.0)
	var roll := lerpf(e.z, pose_rel.z, w)
	# in a whip the bike lies on its side, so turning to face the way you fly (about the world's
	# up) comes out as a bend about the bike's own cross axis: that folded the chest down onto
	# the bike (70 deg) as the whip's yaw built up. There the pose's chest bend is the body's.
	var pitch := e.x * (1.0 - w)
	return Basis(Vector3.BACK, roll) * Basis(Vector3.UP, e.y + pose_rel.y) * Basis(Vector3.RIGHT, pitch + pose_rel.x)


## Holds the body exactly in a pose on a frozen bike (pose editor preview).
func hold(frame: Transform3D, rest_local: Vector3, rel: Basis) -> void:
	pos = frame * rest_local
	vel = Vector3.ZERO
	basis = (frame.basis.orthonormalized() * rel).orthonormalized()
	spin = Vector3.ZERO
	look_basis = basis
	look_spin = Vector3.ZERO
	_bike_spin = Vector3.ZERO
	_primed = true


## Upper-body orientation relative to the rider frame.
func local_basis(frame: Transform3D) -> Basis:
	return frame.basis.orthonormalized().transposed() * basis


## Pelvis displacement from the riding position, in the rider frame.
func local_offset(frame: Transform3D, rest_local: Vector3) -> Vector3:
	return frame.affine_inverse() * pos - rest_local


## Moves the pelvis to where the limbs allow (rider frame) and drops its relative speed along
## the correction, as if the arms or legs had hit their reach.
func apply_reach(frame: Transform3D, pelvis_local: Vector3, point_vel: Vector3) -> void:
	var target := frame * pelvis_local
	var corr := target - pos
	if corr.length_squared() < 0.000001:
		return
	pos = target
	var n := corr.normalized()
	var vr := (vel - point_vel).dot(n)
	if vr < 0.0:
		vel -= n * vr


func _limit_offset(frame: Transform3D, rest_local: Vector3, point_vel: Vector3) -> void:
	var fb := frame.basis.orthonormalized()
	var off := frame.affine_inverse() * pos - rest_local
	var lo := Vector3(MIN_OFF.x, BETA_MIN_Y, MIN_OFF.z) if beta else MIN_OFF
	var hi := Vector3(MAX_OFF.x, BETA_MAX_Y, MAX_OFF.z) if beta else MAX_OFF
	var clamped := off.clamp(lo, hi)
	if clamped == off:
		return
	pos = frame * (rest_local + clamped)
	# hitting a limit kills the relative speed into it (legs fully folded / arms straight)
	var vr := fb.transposed() * (vel - point_vel)
	for i in 3:
		if (off[i] < lo[i] and vr[i] < 0.0) or (off[i] > hi[i] and vr[i] > 0.0):
			vr[i] = 0.0
	vel = point_vel + fb * vr


func _limit_rotation(fb: Basis, bike_spin: Vector3) -> void:
	var rel := (fb.transposed() * basis).get_euler(EULER_ORDER_YXZ)
	var lim := Vector3(MAX_REL.y, MAX_REL.x, MAX_REL.z)    # euler is (x pitch, y yaw, z roll)
	var c := rel.clamp(-lim, lim)
	if c == rel:
		return
	basis = fb * Basis.from_euler(c, EULER_ORDER_YXZ)
	spin = bike_spin
