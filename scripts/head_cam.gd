class_name HeadCam
extends RefCounted
## First-person head camera (day2video1, item 3). The rider's head is stabilised and aimed
## down the trail, not along the bike: it looks at a point ~8 m ahead on the line of travel
## (leading into turns by the turn rate), dips toward drops and landings, stays within about
## ±10° of level however far the bike leans, and only turns so far from the bike (neck
## limit). In the video the bike yaws 25–60° under the head in tight corners while the fork
## itself is only steered ~5–10°. Shared by the live ChaseCam and the replay camera.

const HFOV := 130.0              # rendered HFOV; the barrel pass squeezes the sides so it reads like a ~100° action cam whose bottom edge still reaches the bars
const FISHEYE := 0.3            # default barrel strength of the post pass (Settings > Helmet cam fisheye)
const LOOK_DIST := 5.0           # metres ahead on the ground the head looks at
const MAX_ROLL := deg_to_rad(10.0)
const FRAME_DOWN := 40.0         # deg below the bike's pitch the view rests at: bars along the bottom
## deg every look mode is tipped up from that: an action cam looks down the trail, with the
## bars just across the bottom edge, not down at the ground in front of the wheel
const GOPRO_UP := 10.0           # default tilt up of the mount, degrees (Settings > Camera > Helmet cam angle)
static var gopro_up := GOPRO_UP
const FLAT_GAZE := -6.0          # deg: where the eyes look on flat trail (the far trail, below level)
const LIFT_MAX := 26.0           # how far the head lifts / dips from rest after the eyes
const DIP_MAX := 22.0
const NECK_YAW := deg_to_rad(75.0)
const BACK_YAW := deg_to_rad(155.0)     # looking back in a fakie: neck, shoulders and eyes
const PITCH_MIN := deg_to_rad(-70.0)
const PITCH_MAX := deg_to_rad(10.0)
## Settings > Helmet cam head: 0 Steady (the head locked to the classic framing: bars at the
## bottom, a little lead into turns), 1 Look ahead, 2 Realistic (the eyes lead: through berms, up
## to the lip, onto the landing).
const LOOK_MODES := ["Steady", "Look ahead", "Realistic"]
const LOOK_AMOUNT := [0.0, 0.5, 1.0]
static var look_mode := 1
const FISHEYE_SHADER := preload("res://scripts/pov_fisheye.gdshader")

var stability := 0.0
## Fakie, riding backwards: the shoulder to look back over (+ left, 0 none). NAN: worked out here (replays).
var back_side := NAN
var _back := 0.0                 # 0..1, eased
var _back_t := 0.0
var _back_way := -1.0
var _yaw := 0.0
var _pitch := deg_to_rad(-20.0)
var _roll := 0.0
var _heading := 0.0              # smoothed travel heading (radians)
var _turn_rate := 0.0
var _vel := Vector3.ZERO
var _last_eye := Vector3.INF
var _ready := false
var _yaw_v := 0.0               # head angular speeds (the neck is a damped spring)
var _pitch_v := 0.0
var _bike_pitch := 0.0           # low-passed bike pitch: the head rides out small bumps
var _flip := 0.0                 # 0 = stabilised head, 1 = pitching round with the bike (flip)
var _bp_u := 0.0                 # bike pitch, unwrapped: keeps counting past ±180° through flips
var _bp_last := 0.0


func reset() -> void:
	_ready = false
	_back = 0.0
	_back_t = 0.0
	_last_eye = Vector3.INF
	_vel = Vector3.ZERO
	_flip = 0.0


## 0..1: how far round it is to looking back (fakie).
func looking_back() -> float:
	return smoothstep(0.0, 1.0, _back)


## World basis for the head. eye: world position; bike_basis: the bike's world basis;
## vel: world velocity (pass Vector3.INF to derive it from eye motion, e.g. in replays);
## target: optional world look point (Bike.look_target()); null = work it out here.
func update(delta: float, eye: Vector3, bike_basis: Basis, vel: Vector3, terrain: Node, target: Variant = null) -> Basis:
	delta = maxf(delta, 1e-4)
	if _last_eye != Vector3.INF and eye.distance_to(_last_eye) > 4.0:
		reset()                      # respawn, replay scrub or cut: settle instantly
	var b := bike_basis.orthonormalized()
	var bike_fwd := -b.z
	# heading that survives flips: past vertical the nose points backwards and the bike's up
	# points down, so plain fwd.xz turns 180° mid-flip (the old snap). For a pitch of θ,
	# fwd.xz * cosθ - up.xz * sinθ is the true heading at any θ, upside down included.
	var fwd_h := Vector3(bike_fwd.x, 0, bike_fwd.z) * b.y.y - Vector3(b.y.x, 0, b.y.z) * bike_fwd.y
	fwd_h = fwd_h.normalized() if fwd_h.length_squared() > 1e-4 else Vector3.FORWARD
	if vel == Vector3.INF:
		# replay: velocity from how the eye moved (ignore cuts / scrubs)
		if _last_eye != Vector3.INF and eye.distance_to(_last_eye) < 4.0:
			_vel = _vel.lerp((eye - _last_eye) / delta, 1.0 - exp(-10.0 * delta))
		vel = _vel
	_last_eye = eye
	var vh := Vector3(vel.x, 0, vel.z)
	var speed := vh.length()
	# laid on its side (whips, turndowns) vs turning end over end (flips): in a flip the bars stay
	# level and square to the travel; laid over they stand up or swing round. Laid over, the
	# heading above points off to the side (turndowns: the nose drops about the bike's up axis),
	# so the travel stands in for it.
	var side_dir := Vector3(-fwd_h.z, 0.0, fwd_h.x)
	if speed > 1.5:
		var vn := vh / speed
		side_dir = Vector3(-vn.z, 0.0, vn.x)
	# (only when it IS tipped over: an upright bike across the travel is a 360, and taking that for
	# laid over turned the view up to the sky half way round)
	var sideways := smoothstep(0.35, 0.75, 1.0 - absf(b.x.dot(side_dir))) * smoothstep(0.2, 0.35, 1.0 - b.y.y)
	if sideways > 0.0 and speed > 1.5:
		fwd_h = fwd_h.slerp(vh / speed, sideways) if fwd_h.dot(vh / speed) > -0.95 else vh / speed
	# travel direction, falling back to where the bike points when slow or rolling backwards
	var travel := fwd_h
	var along := vh.normalized().dot(fwd_h) if speed > 1.5 else 0.0
	if along > 0.3:                  # (further round than that is a 360: the head goes with the bike)
		travel = fwd_h.slerp(vh.normalized(), smoothstep(1.5, 4.0, speed) * smoothstep(0.3, 0.7, along))
	var behind := false
	if is_nan(back_side):
		# (a 360 is only backwards for a moment)
		_back_t = _back_t + delta if along < -0.75 and speed > 1.5 and b.y.y > 0.5 else 0.0
		behind = _back_t > 0.3
	else:
		behind = back_side != 0.0 and speed > 0.5
		if behind:
			_back_way = back_side
	_back = lerpf(_back, 1.0 if behind else 0.0, 1.0 - exp(-7.0 * delta))
	var h := atan2(-travel.x, -travel.z)
	if not _ready:
		_heading = h
		_yaw = h
		_turn_rate = 0.0
	var dh := wrapf(h - _heading, -PI, PI)
	# Differentiate the actual heading step, not the entire outstanding
	# angle. The latter made the eyes swing farther ahead at higher FPS.
	var step_yaw := dh * (1.0 - exp(-12.0 * delta))
	_heading = wrapf(_heading + step_yaw, -PI, PI)
	_turn_rate = lerpf(_turn_rate, clampf(step_yaw / delta, -3.0, 3.0), 1.0 - exp(-7.0 * delta))

	# Use the path through a slide. A quick swing of the rear wheel can
	# point the fork well inside the actual exit.
	var slip := smoothstep(0.03, 0.18, 1.0 - along) * smoothstep(0.35, 0.7, along)
	var preview := lerpf(0.30, 0.48, smoothstep(3.0, 16.0, speed))
	var lead := clampf(_turn_rate * preview, -deg_to_rad(35.0), deg_to_rad(35.0))
	var path_yaw := _heading + lead
	var look_yaw: float
	var look_pitch: float
	var amount: float = LOOK_AMOUNT[clampi(look_mode, 0, LOOK_AMOUNT.size() - 1)]
	if target is Vector3:
		var d: Vector3 = (target as Vector3) - eye
		# the target already follows the turn (Bike.look_target); Steady keeps the classic lead
		var target_yaw := atan2(-d.x, -d.z)
		look_yaw = lerp_angle(path_yaw, target_yaw, amount * (1.0 - 0.7 * slip))
		look_pitch = atan2(d.y, maxf(Vector2(d.x, d.z).length(), 0.5))
	else:
		look_yaw = path_yaw
		var dir := Vector3(-sin(look_yaw), 0, -cos(look_yaw))
		var t := clampf(LOOK_DIST / maxf(speed, 0.1), 0.35, 1.1)
		var ahead := eye + dir * maxf(speed * t, LOOK_DIST * 0.6)
		var ground_here := _ground(terrain, eye, eye.y - 1.65)
		var gy := _ground(terrain, ahead, ground_here + vel.y * t)
		var airborne := eye.y - ground_here > 2.3
		if airborne:
			# in the air the head finds the landing: where the fall meets the ground
			var fall := eye.y + vel.y * t - 0.5 * Bike.air_gravity(vel.y - 5.0 * t) * t * t - 1.6
			gy = minf(gy, fall) if fall > gy else gy
		look_pitch = atan2(gy - eye.y, maxf(Vector2(ahead.x - eye.x, ahead.z - eye.z).length(), 0.5))
	# Pitch: look_pitch is where the eyes look (the lip on a jump face, the landing in the air).
	var eyes_pitch := look_pitch
	var bike_pitch := clampf(asin(clampf(bike_fwd.y, -1.0, 1.0)), deg_to_rad(-35.0), deg_to_rad(35.0))
	# laid on its side, the nose pointing down is the lay-over, not the bike pitching: the head
	# keeps looking at the landing (user: turndowns made first person look straight down)
	bike_pitch *= 1.0 - sideways
	if not _ready:
		_bike_pitch = bike_pitch
	_bike_pitch = lerpf(_bike_pitch, bike_pitch, 1.0 - exp(-lerpf(12.0, 5.0, stability) * delta))
	var raw_pitch := bike_pitch
	# Keep terrain slope, but let the fork pitch underneath the gaze.
	bike_pitch = lerpf(raw_pitch, _bike_pitch, maxf(amount, stability))
	var path_pitch := atan2(vel.y, maxf(speed, 0.5))
	var tracking := smoothstep(2.0, 9.0, speed) * amount * (1.0 - _back)
	bike_pitch += clampf(path_pitch - bike_pitch, -0.32, 0.32) * tracking * 0.48
	# Steady (classic): ~42° under the bike's pitch, only ever dipping further (a drop)
	var drop := clampf(look_pitch - (raw_pitch - deg_to_rad(14.0)), deg_to_rad(-30.0), 0.0)
	var classic_pitch := raw_pitch - deg_to_rad(42.0) + drop * 0.5
	# rests with the bars across the bottom; lifts when the eyes go above the usual far-trail
	# look (a lip, a berm wall, a climb) and dips when they go below it (a drop, a landing)
	# (on a downhill the eyes are expected down the slope, so only a real drop dips the view)
	var expect := deg_to_rad(FLAT_GAZE) + minf(bike_pitch, 0.0)
	var lift := clampf(look_pitch - expect, -deg_to_rad(DIP_MAX), deg_to_rad(LIFT_MAX))
	look_pitch = lerpf(classic_pitch, bike_pitch - deg_to_rad(FRAME_DOWN) + lift, amount) + deg_to_rad(gopro_up)
	# neck: the head can only turn so far from the bike
	var rel := clampf(wrapf(look_yaw - atan2(-fwd_h.x, -fwd_h.z), -PI, PI), -NECK_YAW, NECK_YAW)
	if behind:
		# no bars to frame back there: just where it's going, over the same shoulder all the way
		rel = wrapf(atan2(-vh.x, -vh.z) - atan2(-fwd_h.x, -fwd_h.z), -PI, PI)
		if rel * _back_way < 0.0 and absf(rel) > PI * 0.5:
			rel += TAU * _back_way
		rel = clampf(rel, -BACK_YAW, BACK_YAW)
	look_pitch = lerpf(look_pitch, clampf(eyes_pitch, deg_to_rad(-35.0), deg_to_rad(20.0)) - deg_to_rad(6.0) + deg_to_rad(gopro_up - GOPRO_UP), _back)
	look_yaw = atan2(-fwd_h.x, -fwd_h.z) + rel
	look_pitch = clampf(look_pitch, PITCH_MIN, PITCH_MAX + deg_to_rad(maxf(gopro_up - GOPRO_UP, 0.0)))
	# flips: far over in the air the head pitches round with the bike (the world turns over
	# in view, like a helmet cam) instead of trying to stay level. The bike's pitch is
	# tracked unwrapped (past 180°, 360°...) so the head's pitch stays one continuous angle
	# and the view never jumps; heading comes from fwd_h, which already survives the flip.
	var bp := atan2(bike_fwd.y, bike_fwd.dot(fwd_h))
	if not _ready:
		_bp_u = bp
		_bp_last = bp
	_bp_u += wrapf(bp - _bp_last, -PI, PI)
	_bp_last = bp
	var ground_y := _ground(terrain, eye, eye.y - 1.65)
	var in_air := eye.y - ground_y > 2.0
	var over := 1.0 - b.y.y                     # 0 level, 1 on its nose / tail, 2 upside down
	# a flip turns over end to end with the bars level; laid on its side it's a whip / turndown
	var flip_want := smoothstep(0.35, 0.7, over) * (1.0 - sideways) if in_air else 0.0
	_flip = lerpf(_flip, flip_want, 1.0 - exp(-(10.0 if flip_want > _flip else 4.0) * delta))
	# the level view, counted in the same whole turns as the flip (so easing back after a
	# full rotation carries on forward rather than unwinding the turn)
	look_pitch += roundf(_bp_u / TAU) * TAU
	# fully with the bike near upside down, where the turn count above rolls over
	var w := maxf(_flip, smoothstep(1.4, 1.8, over) * (1.0 - sideways) if in_air else 0.0)
	look_pitch = lerpf(look_pitch, _bp_u - deg_to_rad(38.0), w)
	if _flip < 0.02 and absf(_bp_u) > PI:
		# flip done and settled: take the whole turns back out (same view, smaller numbers)
		var turns := roundf(_bp_u / TAU) * TAU
		_bp_u -= turns
		_pitch -= turns
		look_pitch -= turns
	# roll: a little of the bike's lean, never more than ±10° off level
	var lean := asin(clampf(-b.x.y, -1.0, 1.0))
	var want_roll := clampf(lean * 0.3, -MAX_ROLL, MAX_ROLL) * (1.0 - 0.85 * stability) * (1.0 - 2.0 * _back)
	if not _ready:
		_yaw = look_yaw
		_pitch = look_pitch
		_roll = want_roll
		_flip = 0.0
		_yaw_v = 0.0
		_pitch_v = 0.0
		_ready = true
	# a real neck: quick but damped (no tick jitter, no lag on direction changes)
	# critically damped springs: the head eases into a move and out of it, no snaps or kinks
	# (quick enough that the view keeps up with the steering: settles in ~0.3 s)
	var ys := _spring(_yaw, _yaw_v, _yaw + wrapf(look_yaw - _yaw, -PI, PI), 13.0, delta)
	_yaw = wrapf(ys.x, -PI, PI)
	_yaw_v = ys.y
	var ps := _spring(_pitch, _pitch_v, look_pitch, lerpf(11.0 - 3.0 * stability, 24.0, _flip), delta)
	_pitch = ps.x
	_pitch_v = ps.y
	_roll = lerpf(_roll, want_roll, 1.0 - exp(-7.0 * delta))
	return Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch) * Basis(Vector3.BACK, _roll)


## One step of a critically damped spring toward target (implicit, stable at any delta).
## Returns (position, velocity).
static func _spring(x: float, v: float, target: float, w: float, dt: float) -> Vector2:
	var f := 1.0 + 2.0 * dt * w
	var hoo := dt * w * w
	var inv := 1.0 / (f + dt * hoo)
	return Vector2((f * x + dt * v + dt * hoo * target) * inv, (v + hoo * (target - x)) * inv)


static func _ground(terrain: Node, p: Vector3, fallback: float) -> float:
	if terrain and terrain.has_method("get_height"):
		var g: float = terrain.get_height(p.x, p.z)
		# tests ride a pad far below the terrain: trust it only near the rider
		if absf(g - fallback) < 12.0:
			return g
	return fallback


## Vertical FOV for HFOV on this viewport (Camera3D's fov is vertical by default).
static func vfov(cam: Camera3D) -> float:
	var s := cam.get_viewport().get_visible_rect().size
	var aspect := s.x / maxf(s.y, 1.0)
	return rad_to_deg(2.0 * atan(tan(deg_to_rad(hfov() * 0.5)) / maxf(aspect, 0.3)))


## The player's fisheye strength (0 = none). The rendered width goes with it: the barrel pass
## squeezes a wide render back to an action-cam look, so no fisheye means a plain 100° view
## (HFOV at the default strength).
static var fisheye := FISHEYE


static func hfov() -> float:
	return clampf(100.0 + 100.0 * fisheye, 100.0, 140.0)


## Keep a fisheye pass in step with the setting (call while it is shown).
static func sync_fisheye(mi: MeshInstance3D) -> void:
	var m := mi.material_override as ShaderMaterial
	if m and not is_equal_approx(float(m.get_shader_parameter("strength")), fisheye):
		m.set_shader_parameter("strength", fisheye)


## A full-screen barrel-distortion pass parented to cam (show it only in head views).
static func make_fisheye(cam: Camera3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "Fisheye"
	var q := QuadMesh.new()
	q.size = Vector2(2, 2)
	mi.mesh = q
	var m := ShaderMaterial.new()
	m.shader = FISHEYE_SHADER
	m.set_shader_parameter("strength", fisheye)
	m.render_priority = Material.RENDER_PRIORITY_MAX - 1    # rain and snow draw after it (weather.gd): the
	# screen copy it warps holds only solid things, so anything see-through drawn before it is lost
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0
	mi.ignore_occlusion_culling = true
	mi.position = Vector3(0, 0, -1)
	mi.visible = false
	cam.add_child(mi)
	return mi
