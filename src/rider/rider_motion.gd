class_name RiderMotion
extends RefCounted
## Moves the rider on the bike. Owned by Bike (bike.rider_motion); visual only, the physics
## never reads it (except the whip lay-over in Bike._air_control, from pose_target).
##
## Each physics tick (step_body):
##   - picks the body pose for what's happening (BodyPoses: ground, preload, landing, air, tuck)
##     and the stick direction, and blends body_pose toward it;
##   - steps the rider's body on its springs (RiderBody), so the bike can pitch, lean and whip
##     under the rider instead of the rider being glued to it.
## Each rendered frame (update):
##   - hands the result to the Rider node (rider.gd), which places the limbs and the skin;
##   - turns the head toward where the rider would look (look_target).
## Also holds the pose editor's preview (Garage > Body), which hangs the bike still in the air.

var bike: Bike
var rider: Rider
## Off = the rider is fixed to the bike in the old rigid pose.
var use_body := true
var body := RiderBody.new()

## The current body pose (BodyPoses keys -> values), smoothed toward pose_target.
var body_pose := {}
## The pose blended from the stick this tick.
var pose_target := {}
## The pose context: "ground", "preload", "landing", "air", "tuck" ("fp_" in front in first person).
var pose_state := ""
var _pose_rev := -1
var _pose_stick := Vector2.ZERO

## The rider frame the body was last stepped against: the bike's transform one tick ahead.
## (The node only reaches it when the physics server syncs at the start of the next tick, so
## measuring against global_transform put the rider one tick of travel ahead of the bike.)
var _body_frame := Transform3D()
var _body_frame_ok := false

# Pose editor preview: the bike hangs still, the body holds pose _preview_id exactly.
var _preview_id := ""
var _preview_xf := Transform3D()
var _preview_freeze := false

# The body's pose at the last two physics ticks, so each rendered frame can blend between them
# (like Godot does for the bike body). Without this the rider moved in 120 Hz steps: a judder.
var _ip_lp := [Vector3.ZERO, Vector3.ZERO]        # pelvis in the rider frame: previous, current
var _ip_lb := [Quaternion(), Quaternion()]        # upper body relative to the frame
var _ip_body_ok := false

var _lt_frame := -1                 # look_target() cache: one per rendered frame
var _lt_point := Vector3.ZERO
var _lt_yaw_rate := 0.0
var _gaze_dir := Vector3.ZERO       # smoothed head look direction, world

# smoothed values handed to the Rider each frame
var _counter_roll := 0.0
var _counter_yaw := 0.0
var _body_lean := 0.0
var _lean_fb := 0.0


func _init(the_bike: Bike) -> void:
	bike = the_bike
	rider = the_bike.rider


## Back to a fresh body (respawn, end of the pose preview).
func reset() -> void:
	body = RiderBody.new()
	_body_frame_ok = false


# ------------------------------------------------------------------ every physics tick

## Called from Bike._physics_process, before the physics step.
func step_body(delta: float) -> void:
	if not use_body or bike.freeze or bike.is_crashed:
		_ip_body_ok = false
		return
	# this runs before the physics step: compare the body with where the bike will be after it
	var com := bike.global_transform * bike.center_of_mass
	var now := bike.global_transform
	var spin_angle := bike.angular_velocity.length() * delta
	var next_basis := (Basis(bike.angular_velocity.normalized(), spin_angle) * now.basis) if spin_angle > 1e-7 else now.basis
	var next_com := com + bike.linear_velocity * delta
	var next := Transform3D(next_basis, next_com - next_basis * bike.center_of_mass)
	var frame := next * rider.transform
	_update_pose_target(delta)
	# hang / lower / forward are measured in the body's frame (lower = down along the body)
	var pose_off := _pose_offset(body_pose, body.local_basis(frame) if body.is_primed() else Basis())
	var rest := rider.rest_pelvis() + pose_off
	var point := frame * rest
	var point_vel := bike.linear_velocity + bike.angular_velocity.cross(point - next_com)
	var travel := Vector3(bike.linear_velocity.x, 0.0, bike.linear_velocity.z)
	travel = travel.normalized() if travel.length() > 2.0 else Vector3.ZERO
	var air_pose := pose_state == "air" or pose_state == "tuck"
	var roll_w := smoothstep(0.05, 0.6, absf(_pose_stick.x)) if air_pose and BodyPoses.use_whips_in_air else 0.0
	_body_frame = frame
	_body_frame_ok = true
	var side := signf(bike.lean) if absf(bike.lean) > 0.02 else signf(_pose_stick.x)
	body.step(delta, frame, rest, point_vel, bike.angular_velocity, travel, bike.since_ground > 0.08,
		_pose_rel(body_pose, side), roll_w)
	# the limbs set the limits: hands on the grips, feet on the pedals
	var cb := body.local_basis(frame)
	var pel := rest + body.local_offset(frame, rest)
	var reached := rider.clear_bike(rider.reach_pelvis(pel, cb), cb)
	if reached.distance_squared_to(pel) > 0.000001:
		body.apply_reach(frame, reached, point_vel)
	var lp := frame.affine_inverse() * body.pos
	var lb := Quaternion(body.local_basis(frame).orthonormalized())
	_ip_lp = [_ip_lp[1] if _ip_body_ok else lp, lp]
	_ip_lb = [_ip_lb[1] if _ip_body_ok else lb, lb]
	_ip_body_ok = true


## Which pose context the rider is in: ground, preload, landing, air, tuck.
func _body_pose_state() -> String:
	var airborne := bike.since_ground > 0.08
	if not airborne and BodyPoses.start_on_lip and bike.grounded[0] and not bike.grounded[1] \
			and bike.fwd_speed > 4.0 and absf(bike.in_whip) > 0.2:
		airborne = true     # "Start on the lip": whip poses begin as the front wheel leaves
	if airborne:
		return "tuck" if bike.in_pop else "air"
	if bike.in_pop:
		return "preload"
	if bike.landing_crouch > 0.3:
		return "landing"
	return "ground"


func _update_pose_target(delta: float) -> void:
	var stick := Vector2(bike.in_whip, -bike.in_pitch).limit_length(1.0)
	var state := _body_pose_state()
	# first-person views keep the plain body (the view looked wrong with poses on)
	var cam := bike.get_viewport().get_camera_3d() if bike.is_inside_tree() else null
	if cam and bool(cam.get_meta("onboard", false)):
		state = "fp_" + state
		stick = Vector2.ZERO
	if stick.distance_squared_to(_pose_stick) > 0.0004 or state != pose_state or _pose_rev != BodyPoses.revision \
			or pose_target.is_empty():
		_pose_stick = stick
		pose_state = state
		_pose_rev = BodyPoses.revision
		pose_target = _neutral_pose() if state.begins_with("fp_") else BodyPoses.blend(stick, state)
	if body_pose.is_empty():
		body_pose = pose_target.duplicate()
		return
	# carving on the ground: the body blends into the CARVE pose of that side
	var target := pose_target
	if state == "ground":
		var carve := smoothstep(0.22, 0.55, absf(bike.lean)) * smoothstep(4.0, 8.0, bike.fwd_speed)
		if carve > 0.01:
			var cp := BodyPoses.pose("carve_right" if bike.lean > 0.0 else "carve_left")
			target = pose_target.duplicate()
			for key: String in target:
				target[key] = lerpf(float(target[key]), float(cp.get(key, target[key])), carve)
	var k := 1.0 - exp(-9.0 * delta)
	for key: String in target:
		body_pose[key] = lerpf(float(body_pose.get(key, 0.0)), float(target[key]), k)


## Pose rotation relative to the bike (euler YXZ: x chest, y hip twist, z lay-over roll).
## side: which way the bike is laid over (sign of lean).
static func _pose_rel(p: Dictionary, side: float) -> Vector3:
	return Vector3(deg_to_rad(float(p["chest"])), deg_to_rad(float(p["hip_twist"])),
		side * deg_to_rad(float(p["lay_over"])))


## Pelvis offset of a pose in bike space: hang (side), lower (down), fwd (back +) along body_rel
## (the body's orientation relative to the bike, without the chest bend).
static func _pose_offset(p: Dictionary, body_rel: Basis) -> Vector3:
	var e := body_rel.get_euler(EULER_ORDER_YXZ)
	var upright := Basis(Vector3.BACK, e.z) * Basis(Vector3.UP, e.y)
	return upright * Vector3(float(p["hang"]), -float(p["lower"]), float(p["fwd"]))


## All physics values zero, look values at rest: the body moves only as the physics makes it.
static func _neutral_pose() -> Dictionary:
	var out := {}
	for p: String in BodyPoses.PHYSICS:
		out[p] = 0.0
	for p: String in BodyPoses.LOOK:
		out[p] = float(BodyPoses.LOOK[p][2])
	return out


# ------------------------------------------------------------------ every rendered frame

## Called from Bike._process: hands the body to the Rider node and aims the head.
func update(delta: float) -> void:
	var airborne := bike.since_ground > 0.08 and not bike.is_crashed
	# In the air the rider stays closer to upright as the bike tips and swings through a whip.
	# Fade that counter-motion out through vertical and upside-down tricks.
	var k := 1.0 - exp(-12.0 * delta)
	var whip_pose := 0.0
	if airborne:
		whip_pose = smoothstep(0.04, 0.40, bike.global_basis.y.y)
		whip_pose *= 1.0 - smoothstep(0.52, 0.93, absf(bike.global_basis.z.y))
	var roll := clampf(-bike.lean * 0.79, -0.82, 0.82) * whip_pose
	var yaw_pose := 1.0 - smoothstep(0.82, 1.56, absf(bike.yaw_off))
	var yaw := clampf(-bike.yaw_off * 0.67, -0.53, 0.53) * whip_pose * yaw_pose
	_counter_roll = lerpf(_counter_roll, roll, k)
	_counter_yaw = lerpf(_counter_yaw, yaw, k)
	_body_lean = lerpf(_body_lean, bike.in_steer * 0.12 if not airborne else 0.0, k)
	_lean_fb = lerpf(_lean_fb, bike.air_pitch_input() if airborne else bike.in_pitch, k)
	var pop_crouch := clampf(bike.load_t / 0.25, 0.0, 1.0) if bike.in_pop else 0.0
	rider.crouch = lerpf(rider.crouch, maxf(pop_crouch, bike.landing_crouch), 1.0 - exp(-22.0 * delta))
	rider.lean_fb = _lean_fb
	rider.body_lean = _body_lean
	rider.counter_roll = _counter_roll
	rider.counter_yaw = _counter_yaw
	rider.hip_shift = lerpf(rider.hip_shift, clampf(_counter_roll * 0.16, -0.12, 0.12), k)
	var extension := smoothstep(0.08, 0.30, bike.since_ground) * (1.0 - pop_crouch) if airborne else 0.0
	rider.air_extension = lerpf(rider.air_extension, extension * maxf(whip_pose, 0.25), k)
	rider.steer = bike.steer_interpolated()
	rider.crank = bike.model.crank
	if airborne and not body_pose.is_empty():   # in the air the feet level the cranks as the pose says
		bike.model.crank = lerp_angle(bike.model.crank, deg_to_rad(float(body_pose["cranks"])), 1.0 - exp(-6.0 * delta))
	_apply_body_to_rider()
	if rider.visible:
		rider.update_pose()
	_update_gaze(delta)


func _apply_body_to_rider() -> void:
	rider.body_on = use_body and body.is_primed() and not bike.is_crashed
	if rider.body_on:
		var frame := _body_frame if _body_frame_ok else bike.global_transform * rider.transform
		var rest := rider.rest_pelvis()
		var f := bike.ip_fraction()
		if _ip_body_ok and f < 1.0:
			rider.body_offset = (_ip_lp[0] as Vector3).lerp(_ip_lp[1], f) - rest
			rider.body_basis = Basis((_ip_lb[0] as Quaternion).slerp(_ip_lb[1], f))
		else:
			rider.body_offset = body.local_offset(frame, rest)
			rider.body_basis = body.local_basis(frame)
	if not body_pose.is_empty():
		rider.knee_out = Vector2(float(body_pose["knee_out_l"]), float(body_pose["knee_out_r"]))
		rider.elbow_out = Vector2(float(body_pose["elbow_out_l"]), float(body_pose["elbow_out_r"]))
		rider.head_turn = float(body_pose["head_turn"])


# ------------------------------------------------------------------ head and eyes

## The rider's head in world space, smoothed for rendering (for first-person cameras):
## -z looks forward along the upper body, which follows the rider's body, not the bike.
func head_transform() -> Transform3D:
	var bike_xf := bike.get_global_transform_interpolated() * rider.transform
	var head: Vector3 = rider.seg["head"][0]
	return Transform3D((bike_xf.basis * rider.upper_basis()).orthonormalized(), bike_xf * head)


## Where the rider is looking. On the ground: along the line the bike is turning on (through a
## berm to its exit), at the trail's skyline ahead: the highest-looking point from the eyes (the
## lip on a jump face, the far trail on flat ground, the edge before a drop). In the air: the
## ground ahead where the landing is. Worked out once per rendered frame.
func look_target() -> Vector3:
	var frame := Engine.get_process_frames()
	if frame == _lt_frame:
		return _lt_point
	_lt_frame = frame
	var xf := bike.get_global_transform_interpolated()
	var travel := Vector3(bike.linear_velocity.x, 0.0, bike.linear_velocity.z)
	var dir := travel.normalized() if travel.length() > 1.5 else Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z).normalized()
	var p := xf.origin + dir * clampf(bike.speed * 1.1, 5.0, 22.0)
	if bike.terrain == null or bike.is_crashed:
		_lt_point = p
		return p
	if bike.since_ground > 0.08:
		# in the air: trace the flight forward and look just past where it comes down
		var q := xf.origin
		var qv := bike.linear_velocity
		var t := 0.0
		while t < 2.5:
			qv.y -= 9.8 * 0.05
			q += qv * 0.05
			t += 0.05
			if q.y < _ground_at(q, xf.origin.y) + 0.4:
				break
		var land_dir := Vector3(qv.x, 0.0, qv.z)
		land_dir = land_dir.normalized() if land_dir.length() > 1.0 else dir
		p = q + land_dir * clampf(bike.speed * 0.4, 2.0, 8.0)
		p.y = _ground_at(p, q.y) + 0.3
		_lt_point = p
		return p
	var eye_y := xf.origin.y + 1.5
	# turn rate low-passed: the line through a turn, not every twitch of the bars
	var dt := bike.get_process_delta_time()
	_lt_yaw_rate = lerpf(_lt_yaw_rate, clampf(bike.angular_velocity.y, -2.5, 2.5), 1.0 - exp(-4.0 * dt))
	var v := maxf(bike.speed, 2.0)
	var far := clampf(bike.speed * 1.6, 9.0, 30.0)     # ~1.6 s ahead: the eyes are already on what's next
	# The trail's skyline: of the points ahead, the ones that rise highest in view (a lip, a berm
	# wall, the far trail). A soft maximum, so the look slides between them instead of jumping.
	var pts: Array[Vector3] = []
	var slopes: Array[float] = []
	var top := -INF
	var s := 3.0
	while s <= far + 0.01:
		# chord of the arc the bike is on: half the heading change over that distance
		var q := xf.origin + dir.rotated(Vector3.UP, clampf(_lt_yaw_rate * s / v * 0.5, -1.0, 1.0)) * s
		q.y = _ground_at(q, xf.origin.y) + 0.3
		var slope := (q.y - eye_y) / s
		pts.append(q)
		slopes.append(slope)
		top = maxf(top, slope)
		s += 1.0
	var sum := Vector3.ZERO
	var wsum := 0.0
	for i in pts.size():
		var w := exp((slopes[i] - top) / 0.04)
		sum += pts[i] * w
		wsum += w
	p = sum / wsum
	_lt_point = p
	return p


## Terrain height under p; level with ref - 0.4 where the bike isn't on the terrain (test pads).
func _ground_at(p: Vector3, ref_y: float) -> float:
	var g: float = bike.terrain.get_height(p.x, p.z)
	return g if absf(g - ref_y) < 12.0 else ref_y - 0.4


## Turns the head (third-person views) smoothly toward look_target().
func _update_gaze(delta: float) -> void:
	if bike.is_crashed or not rider.visible or HeadCam.look_mode == 0:
		rider.gaze = Vector3.ZERO
		_gaze_dir = Vector3.ZERO
		return
	var head := head_transform().origin
	var want := look_target() - head
	if want.length_squared() < 0.01:
		return
	want = want.normalized()
	if _gaze_dir == Vector3.ZERO:
		_gaze_dir = want
	else:
		_gaze_dir = _gaze_dir.slerp(want, 1.0 - exp(-7.0 * delta)).normalized()
	var inv := (bike.get_global_transform_interpolated() * rider.transform).basis.orthonormalized().inverse()
	rider.gaze = inv * _gaze_dir
	rider.gaze_up = inv * Vector3.UP


# ------------------------------------------------------------------ pose editor preview

## Pose editor: hang the bike still where it is and hold the rider exactly in pose `id`, laid
## over as the pose says, with the body upright. Call again to switch poses; end_preview() resumes.
## at: optional transform to hold the bike at (the Garage shows it upright in the sky).
func preview_pose(id: String, at: Variant = null) -> void:
	if _preview_id == "":
		var yaw := Vector3(-bike.global_basis.z.x, 0.0, -bike.global_basis.z.z)
		yaw = yaw.normalized() if yaw.length_squared() > 0.01 else Vector3.FORWARD
		_preview_xf = Transform3D(Basis.looking_at(yaw, Vector3.UP), bike.global_position + Vector3.UP * 0.4)
		if at is Transform3D:
			_preview_xf = at
		_preview_freeze = bike.freeze
		bike.freeze = true
		bike.linear_velocity = Vector3.ZERO
		bike.angular_velocity = Vector3.ZERO
	_preview_id = id
	update_preview()


func end_preview() -> void:
	if _preview_id == "":
		return
	_preview_id = ""
	bike.freeze = _preview_freeze
	reset()


func is_previewing() -> bool:
	return _preview_id != ""


## Holds the previewed pose (every frame while previewing: the world is paused meanwhile).
func update_preview() -> void:
	var p := BodyPoses.pose(_preview_id)
	body_pose = p
	pose_target = p
	var info := BodyPoses.pose_info(_preview_id)
	var side := signf((info[4] as Vector2).x)
	if side == 0.0:
		side = 1.0
	var pr := _pose_rel(p, side)
	var rel := RiderBody.pose_relative(Basis(), pr, 1.0)
	# body upright: the bike lies over and twists under it; the chest angle only bends the
	# torso, so it doesn't tip the bike
	var frame_rel := RiderBody.pose_relative(Basis(), Vector3(0.0, pr.y, pr.z), 1.0)
	var bike_basis := (_preview_xf.basis * frame_rel.inverse()).orthonormalized()
	var bike_xf := Transform3D(bike_basis, _preview_xf.origin)
	bike.global_transform = bike_xf
	var frame := bike_xf * rider.transform
	var rest := rider.rest_pelvis() + _pose_offset(p, frame_rel)
	var reached := rider.reach_pelvis(rest, rel)
	body.hold(frame, reached, rel)
	_body_frame_ok = false
	bike.model.crank = deg_to_rad(float(p["cranks"]))
	_apply_body_to_rider()
	rider.update_pose()
	rider._process(0.0)     # push to the skin now: the world is paused while the editor is open
	bike.update_model()
