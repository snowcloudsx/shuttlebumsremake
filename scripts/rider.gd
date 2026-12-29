class_name Rider
extends Node3D
## Rider posed procedurally in bike space. The visible body is one skinned character
## (RiderSkin) whose skeleton follows the segments below every frame.
## Exposes its segments so the crash ragdoll can be spawned in the exact same pose.


const L_TORSO := 0.50
const L_UA := 0.31
const L_FA := 0.31
# the wrist stops this far short of the grip: the palm (hand bone) wraps the bar
const GRIP_PALM := 0.065
const L_TH := 0.44
const L_SH := 0.45
const R_TORSO := 0.13
const R_HEAD := 0.12

# pose drivers (set by Bike every frame)
## The bike being ridden: grips, pedals, saddle (Bike.MODELS entry; Bike.set_model sets it).
var rig: Dictionary = Bike.MODELS[0]
## Where the bike's model sits against its rest place (a hardtail rises and pitches on the rear
## hub: Bike._update_bike_visual): grips and pedals move with it.
var frame_xf := Transform3D()
var crouch := 0.0        # 0..1 (pop preload)
var lean_fb := 0.0       # -1 forward .. +1 back
var body_lean := 0.0     # side lean of upper body relative to bike (rad)
var steer := 0.0
var crank := 0.0
var counter_roll := 0.0  # upper-body counter rotation vs bike (whips)
var counter_yaw := 0.0
var hip_shift := 0.0
var seat := 0.0          # 0..1 sat on the saddle (a pedalled wheelie)
var air_extension := 0.0
# separate rider body (RiderBody, driven by Bike): when on, the pelvis is moved by body_offset
# and the upper body takes body_basis (relative to the bike) instead of counter_roll / yaw / lean
var body_on := false
var body_offset := Vector3.ZERO
# Applied only during the visual IK solve, after physics places the body.
var stance_shift := Vector3.ZERO
var stance_basis := Basis.IDENTITY
var body_basis := Basis()
# look-only joint angles from the body pose (BodyPoses LOOK params, degrees; the defaults are the
# rest look): knees / elbows swing round the hip-ankle / shoulder-hand line
var knee_out := Vector2(8.0, 8.0)     # left, right
var elbow_out := Vector2(20.0, 20.0)
var head_turn := 0.0
# your own tweaks on top (Movesets.BODY, the tweak menu; take_tweaks): all zero as the game comes
var shrug := Vector2.ZERO             # m: shoulders up, forward
var wrists := Vector2.ZERO            # rad: left, right (+ dropped under the grip)
var hands_out := 0.0                  # m along the bar
var feet_fwd := Vector2.ZERO          # m: left, right, forward on the pedal
var back_curve := 0.0                 # rad
var head_add := Vector3.ZERO          # rad: down / up, turned, tilted
var heels := Vector2.ZERO             # rad: left, right (+ dropped)
var toes_out := Vector2.ZERO          # rad
# where the head looks (rider-local direction; ZERO = straight along the torso, as posed) and
# which way is world up (rider-local): the bike sets them each frame
var gaze := Vector3.ZERO
var gaze_up := Vector3.UP
var _pose_gaze := Vector3(INF, INF, INF)
## A button trick going on (Tricks.pose): hands / feet off the bike, the body somewhere else. {} = none.
var trick := {}
var _was_trick := false

var parts := {}          # name -> MeshInstance3D
var seg := {}            # name -> [a, b, radius] in local space
var mats := {}           # name -> Material


var skin: RiderSkin
var _pose_pending := false
var _pose_hips := Vector3(INF, INF, INF)
var _pose_shoulders := Vector3.ZERO
var _pose_contact := Vector3.ZERO
var _pose_body := Transform3D(Basis(), Vector3(INF, INF, INF))
var _pose_look := Vector4.ZERO
var _pose_head := INF


func _ready() -> void:
	# parts are invisible placeholders (no mesh) that keep the segment-node contract for the
	# ragdoll; the body itself is the skinned RiderSkin character
	for n in ["torso", "head", "ua_l", "fa_l", "hand_l", "th_l", "sh_l", "ua_r", "fa_r", "hand_r", "th_r", "sh_r"]:
		_add(n, MeshInstance3D.new(), RiderSkin.mat("shirt"))
	skin = RiderSkin.new()
	add_child(skin)
	update_pose()
	_process(0.0)


func _process(_dt: float) -> void:
	if gaze.distance_squared_to(_pose_gaze) > 0.00002:
		_pose_gaze = gaze
		skin.gaze = gaze
		skin.gaze_up = gaze_up
		_pose_pending = true
	if skin.head_settling:
		_pose_pending = true      # the head is still turning to its aim
	if _pose_pending and is_visible_in_tree():
		skin.head_turn = head_turn
		skin.head_add = head_add
		skin.back_curve = back_curve
		skin.heels = heels
		skin.toes_out = toes_out
		skin.pose_rider(seg)
		_pose_pending = false


func take_tweaks() -> void:
	var v := func(k: String) -> float: return Movesets.body_value(k)
	var two := func(k: String) -> Vector2: return Vector2(v.call(k + "_l"), v.call(k + "_r"))
	var rad := func(k: String) -> Vector2: return (two.call(k) as Vector2) * (PI / 180.0)
	shrug = Vector2(v.call("shoulder_up"), v.call("shoulder_fwd"))
	wrists = rad.call("wrist")
	hands_out = v.call("hands")
	feet_fwd = two.call("foot")
	back_curve = deg_to_rad(v.call("back"))
	head_add = Vector3(deg_to_rad(v.call("head_nod")), -deg_to_rad(v.call("head_turn")), -deg_to_rad(v.call("head_tilt")))
	heels = rad.call("heel")
	toes_out = rad.call("toe")
	_pose_hips = Vector3(INF, INF, INF)      # (posed again, moving or not)


## A skinned copy of the character that follows the ragdoll's bodies (called by Ragdoll).
func make_ragdoll_skin(bodies: Dictionary) -> RiderSkin:
	var rs := RiderSkin.new()
	rs.follow_bodies(bodies, seg)
	return rs


func _add(n: String, mi: MeshInstance3D, m: Material) -> void:
	parts[n] = mi
	mats[n] = m
	add_child(mi)


var droop := 0.0                   # one end of the bars turned down (rad, + the right one: Bike.droop_bars)

## turned: with a barspin's turn in it (where the grip really is); without, where it rests (what
## the body keeps its distance from).
func _grip(side: float, turned := false) -> Vector3:
	var pivot: Vector3 = rig["steer_pivot"]
	var g: Vector3 = rig["grip"] + Vector3((float(rig["grip_half"]) + hands_out) * side, 0, 0)
	if droop != 0.0 and signf(droop) == side:          # (career: that end of the bars is bent, or gone)
		var c := Vector3(Bike.DROOP_X * side, g.y, g.z)
		g = c + (Basis(Vector3.BACK, -droop) * (g - c) if absf(droop) < 0.6 else Vector3(0.05 * side, 0, 0))
	return frame_xf * (pivot + _bar_turn(turned) * (g - pivot))


func _bar_turn(turned: bool) -> Basis:
	var spun := float(trick["bars"]) if turned and not trick.is_empty() else 0.0
	return Basis((rig["steer_axis"] as Vector3).normalized(), -steer + spun)


func _pedal(side: float) -> Vector3:
	if rig.has("pegs"):                  # (a motorbike: both feet side by side, and they stay there)
		var peg: Vector3 = rig["pegs"]
		return frame_xf * Vector3(peg.x * side, peg.y, peg.z)
	var a := crank + (0.0 if side > 0.0 else PI)
	var p := (rig["bb"] as Vector3) + Vector3(0.13 * side, 0, 0) + Vector3(0, -sin(a), cos(a)) * float(rig["crank"])
	if not trick.is_empty() and float(trick["frame"]) != 0.0:
		var pivot: Vector3 = rig["steer_pivot"]       # tailwhip: the pedals go round with the frame
		p = pivot + Basis((rig["steer_axis"] as Vector3).normalized(), float(trick["frame"])) * (p - pivot)
	return frame_xf * p


## How far a hand / foot is off the grip / pedal (0 on it .. 1 where the trick wants it).
func _off(key: String, side: float) -> float:
	if trick.is_empty():
		return 0.0
	var v: Vector2 = trick[key]
	return v.x if side < 0.0 else v.y


func _hand(side: float) -> Vector3:
	var off := _off("hand_off", side)
	return _grip(side, true) if off <= 0.0 else _grip(side, true).lerp(trick["hand_at"][0 if side < 0.0 else 1], off)


func _foot(side: float) -> Vector3:
	var on := _pedal(side) + Vector3(0, 0.05, 0) + _foot_fwd(side)
	var off := _off("foot_off", side)
	return on if off <= 0.0 else on.lerp(trick["foot_at"][0 if side < 0.0 else 1], off)


func _foot_fwd(side: float) -> Vector3:
	return Vector3(0.0, 0.0, -(feet_fwd.x if side < 0.0 else feet_fwd.y))


## The shoulders off where the torso puts them (up it, and out of the chest).
func _shrug(tdir: Vector3, side_v: Vector3) -> Vector3:
	return Vector3.ZERO if shrug == Vector2.ZERO else tdir * shrug.x - side_v.cross(tdir) * shrug.y


func _trick_w() -> float:
	return 0.0 if trick.is_empty() else float(trick["w"])


## The riding ("attack") position of the pelvis in bike space, before limb reach.
func rest_pelvis() -> Vector3:
	# standing "attack position": hips over / behind the bottom bracket, knees and elbows bent
	# hips back and torso fairly upright: the head sits ~0.3 m behind the grips (day2video1, the
	# bars sit across the bottom of the helmet-cam frame)
	var pel: Vector3 = rig.get("stand", Vector3(0, 0.70, 0.40))
	pel += Vector3(0, -0.08 * crouch, 0.02 * crouch)        # a squat (knees and hips) down over the pedals, not back onto the tyre
	pel += Vector3(hip_shift, 0.035 * air_extension, -0.045 * air_extension)
	pel.z += 0.17 * lean_fb if lean_fb > 0.0 else 0.12 * lean_fb
	pel.y -= 0.05 * absf(lean_fb)
	pel += Vector3(0, -0.09, 0.03) * seat
	return pel


## Upper-body orientation relative to the bike.
func upper_basis() -> Basis:
	if body_on:
		return body_basis
	return Basis(Vector3.UP, counter_yaw) * Basis(Vector3.FORWARD, counter_roll + body_lean)


func _torso_dir(cb: Basis) -> Vector3:
	var alpha := deg_to_rad(38.0 + float(rig.get("stand_lean", 0.0)) + 5.0 * crouch - 12.0 * lean_fb - 8.0 * air_extension - 10.0 * seat)
	if not trick.is_empty():
		alpha = lerpf(alpha, float(trick["alpha"]), _trick_w())
	return cb * Vector3(0, cos(alpha), -sin(alpha))


## Moves a pelvis position until both hands reach the grips and both feet the pedals.
## Leaves some elbow bend so full-lock air poses don't straighten the arms.
## Keeps the body out of the bike (rider frame = bike frame): the seat bones stay above the
## saddle and the rear tyre unless the hips are hung off to the side, and the chest can't fold
## down onto the bars (shoulders at least SHOULDER_TO_GRIP from the grips).
const SEAT_CLEAR := 0.10              # seat bones below the pelvis point
const SHOULDER_TO_GRIP := 0.25
## How far back the saddle stops the hips (bike frame z). Body movement: 0.40, the saddle's real
## back end, so its forward stance can drop behind the saddle down to the tyre (Bike sets it).
var saddle_tip := 0.45
## m over which the saddle's floor slopes away behind its back end, 0 = a sharp edge. Bike opens it in the
## air: there the hips drift over that edge both ways, and a sharp one snapped them up to 25 cm in one step.
var saddle_slope := 0.0
const SADDLE_DROP := 0.34
## m the arms stop short of straight (Body movement on the ground: the elbows stay soft when
## standing tall, like the clips, instead of locking out. Not the legs: their stretch is the soak.)
var limb_soft := 0.0
## How high the saddle is at `z` (bike frame).
func saddle_top(z: float) -> float:
	if rig.has("seat_line"):
		var line: Array = rig["seat_line"]
		for i in line.size() - 1:
			if z <= line[i + 1].x:
				return lerpf(line[i].y, line[i + 1].y, clampf(inverse_lerp(float(line[i].x), float(line[i + 1].x), z), 0.0, 1.0))
	return (rig["saddle"] as Vector3).y


func clear_bike(pel: Vector3, cb: Basis) -> Vector3:
	var floor_y := -INF
	var edge := saddle_tip - minf(0.04, saddle_slope)
	if pel.z > -0.30 and pel.z < edge + saddle_slope:
		floor_y = (rig["saddle"] as Vector3).y + SEAT_CLEAR - (0.04 if pel.z < 0.05 else 0.0)   # saddle / top tube
		if saddle_slope > 0.0:
			floor_y -= SADDLE_DROP * smoothstep(edge, edge + saddle_slope, pel.z)
	if rig.has("seat_line"):             # (a motorbike's seat runs on into the mudguard: nothing to drop behind)
		var line: Array = rig["seat_line"]
		floor_y = -INF
		pel.z = minf(pel.z, 0.64)                # (the seat's back end)
		for i in line.size() - 1:
			if pel.z >= line[i].x and pel.z <= line[i + 1].x:
				floor_y = lerpf(line[i].y, line[i + 1].y, inverse_lerp(float(line[i].x), float(line[i + 1].x), pel.z)) + SEAT_CLEAR
	var tyre_r: float = rig["r"]
	var dz := pel.z - (rig["hub_rear"] as Vector3).z                          # rear tyre
	if absf(dz) < tyre_r + SEAT_CLEAR:
		floor_y = maxf(floor_y, sqrt(maxf(0.0, pow(tyre_r + SEAT_CLEAR, 2.0) - dz * dz)))
	# hung off to the side in a corner: the hips can go lower beside the bike
	floor_y -= smoothstep(0.14, 0.32, absf(pel.x)) * 0.6
	if pel.y < floor_y:
		pel.y = floor_y
	var tdir := _torso_dir(cb)
	var side_v := cb * Vector3.RIGHT
	for side: float in [-1.0, 1.0]:
		var shoulder := pel + tdir * (L_TORSO - 0.06) + side_v * 0.19 * side + _shrug(tdir, side_v)
		var to := shoulder - _grip(side)
		if to.length() < SHOULDER_TO_GRIP:
			pel += to.normalized() * (SHOULDER_TO_GRIP - to.length()) if to.length() > 0.001 else Vector3(0, 0.02, 0.02)
	return pel


## Keeps the head above the bars: a deep crouch with the chest down could fold it down through
## the stem. If the head is near / ahead of the grips and less than HEAD_OVER_BARS above them, the
## whole body comes up (the arms straighten).
const HEAD_OVER_BARS := 0.24
func _head_over_bars(pel: Vector3, cb: Basis) -> Vector3:
	var tdir := _torso_dir(cb)
	var head := pel + tdir * (L_TORSO + 0.19)
	var bars := (_grip(-1.0) + _grip(1.0)) * 0.5
	var near := 1.0 - smoothstep(0.30, 0.55, head.z - bars.z)     # +z = behind the bars
	var short := bars.y + HEAD_OVER_BARS - head.y
	if short > 0.0 and near > 0.0:
		pel.y += short * near
	return pel


func reach_pelvis(pel: Vector3, cb: Basis) -> Vector3:
	var tdir := _torso_dir(cb)
	var side_v := cb * Vector3.RIGHT
	for _pass_index in 2:
		for side: float in [-1.0, 1.0]:
			var shoulder := pel + tdir * (L_TORSO - 0.06) + side_v * 0.19 * side + _shrug(tdir, side_v)
			var reach := _grip(side) - shoulder
			pel += reach - reach.limit_length(L_UA + L_FA + GRIP_PALM - 0.02 - limb_soft + 3.0 * _off("hand_off", side))
		for side: float in [-1.0, 1.0]:
			var hip := pel + Vector3(0.1 * side, 0, 0)
			var reach := _pedal(side) + Vector3.UP * 0.05 + _foot_fwd(side) - hip
			pel += reach - reach.limit_length(L_TH + L_SH - 0.012 + 3.0 * _off("foot_off", side))
	return pel


func update_pose() -> void:
	var hips := Vector3(crouch, lean_fb + seat * 7.0, hip_shift)     # (seat folded in: a change in it re-poses)
	var shoulders := Vector3(counter_roll, counter_yaw, body_lean)
	var contact := Vector3(crank, steer, air_extension)
	var body := Transform3D(body_basis, body_offset) if body_on else Transform3D()
	body.origin += stance_shift
	body.basis = stance_basis * body.basis
	var look := Vector4(knee_out.x, knee_out.y, elbow_out.x, elbow_out.y)
	const POSE_EPSILON_SQUARED := 0.00000012
	if trick.is_empty() and not _was_trick and hips.distance_squared_to(_pose_hips) < POSE_EPSILON_SQUARED 			and shoulders.distance_squared_to(_pose_shoulders) < POSE_EPSILON_SQUARED 			and contact.distance_squared_to(_pose_contact) < POSE_EPSILON_SQUARED 			and body.is_equal_approx(_pose_body) and look.is_equal_approx(_pose_look) and is_equal_approx(head_turn, _pose_head):
		return
	_was_trick = not trick.is_empty()
	_pose_hips = hips
	_pose_shoulders = shoulders
	_pose_contact = contact
	_pose_body = body
	_pose_look = look
	_pose_head = head_turn
	_pose_pending = true
	var cb := stance_basis * upper_basis()
	var pel := rest_pelvis() + body.origin
	var tw := _trick_w()
	if tw > 0.0:
		cb = Basis(cb.orthonormalized().get_rotation_quaternion().slerp(
			Quaternion.from_euler(Vector3(0.0, float(trick["yaw"]), float(trick["roll"]))), minf(tw, 1.0)))
		pel = pel.lerp(trick["pel"], tw)
	pel = clear_bike(reach_pelvis(pel, cb), cb)
	if rig.has("seat_line"):
		for i in 2:                       # (lifted onto the seat, the arms may not reach any more: slide up it)
			pel = clear_bike(reach_pelvis(pel, cb), cb)
	if tw <= 0.0:
		pel = _head_over_bars(pel, cb)
	var tdir := _torso_dir(cb)
	var side_v := cb * Vector3.RIGHT
	var neck := pel + tdir * L_TORSO
	var head := neck + tdir * 0.19
	seg["torso"] = [pel, neck, R_TORSO]
	seg["head"] = [head, head, R_HEAD]
	U.place(parts["torso"], pel, neck)
	parts["head"].position = head
	for side: float in [-1.0, 1.0]:
		var sn := "l" if side < 0.0 else "r"
		var sh := neck - tdir * 0.06 + side_v * 0.19 * side + _shrug(tdir, side_v)
		var grip := _hand(side)
		var palm := (grip - sh).normalized()
		var w_turn: float = wrists.x if side < 0.0 else wrists.y
		if w_turn != 0.0:                 # (round the bar: the palm stays on it)
			palm = Basis((_bar_turn(true) * Vector3.RIGHT).normalized(), w_turn) * palm
		var wrist := grip - palm * GRIP_PALM
		var arm_pole := cb * Vector3(0.6 * side, -0.5, 0.5)
		var e_out: float = elbow_out.x if side < 0.0 else elbow_out.y
		# (-side: the elbow's pole points back, so turning it the knees' way swung "elbow out" IN;
		# every elbow_out above 20 tucked the elbows into the ribs. Fixed 2026-12-20.)
		arm_pole = _swing_pole(arm_pole, wrist - sh, -side * (e_out - 20.0))
		var arm := U.ik(sh, wrist, L_UA, L_FA, arm_pole)
		seg["ua_" + sn] = [sh, arm[0], 0.055]
		seg["fa_" + sn] = [arm[0], arm[1], 0.05]
		# the grip and the bar's direction there: RiderSkin aims the glove at it (fingers on the bar)
		var bar := _bar_turn(true) * Vector3.RIGHT
		# (third: how far the hand is off the bar: it opens out along the forearm)
		var loose := _off("hand_off", side)
		if not trick.is_empty() and int(trick["seat_hand"]) == int(side):
			loose = 0.0
		seg["grip_" + sn] = [grip, grip + bar * 0.1, loose]
		U.place(parts["ua_" + sn], sh, arm[0])
		U.place(parts["fa_" + sn], arm[0], arm[1])
		parts["hand_" + sn].position = arm[1]
		var hip := pel + Vector3(0.1 * side, 0, 0)
		var foot := _foot(side)
		var k_out: float = knee_out.x if side < 0.0 else knee_out.y
		var pole := Vector3(0.12 * side, 0.4, -1.0)
		var f_off := _off("foot_off", side)
		if f_off > 0.0:
			# off the pedals the knees bend toward the front of the body, whichever way it's lying
			var front := side_v.cross(tdir) * -1.0
			pole = pole.lerp(front + side_v * 0.12 * side, f_off)
		seg["toes_" + sn] = [Vector3.ZERO, Vector3.ZERO, f_off * float(trick["toes"]) if f_off > 0.0 else 0.0]
		# (+ swings the knee out: it was -side, which turned "knee out" knees IN, past the middle of
		# the bike at 40 deg; found 2026-12-20 matching the clips' knees-out stance)
		var leg_pole := _swing_pole(pole, foot - hip, side * (k_out - 8.0) * (1.0 - f_off * 0.6))
		var leg := U.ik(hip, foot, L_TH, L_SH, leg_pole)
		seg["th_" + sn] = [hip, leg[0], 0.075]
		seg["sh_" + sn] = [leg[0], leg[1], 0.062]
		U.place(parts["th_" + sn], hip, leg[0])
		U.place(parts["sh_" + sn], leg[0], leg[1])


## Turns a joint's bend direction round the limb line (degrees).
static func _swing_pole(pole: Vector3, limb: Vector3, deg: float) -> Vector3:
	if absf(deg) < 0.01 or limb.length_squared() < 1e-6:
		return pole
	return Basis(limb.normalized(), deg_to_rad(deg)) * pole


## Segment endpoints in world space: [a, b, radius].
func segment_global(n: String) -> Array:
	var s: Array = seg[n]
	var gt := global_transform
	return [gt * (s[0] as Vector3), gt * (s[1] as Vector3), s[2]]
