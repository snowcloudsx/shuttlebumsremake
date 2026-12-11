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
var crouch := 0.0        # 0..1 (pop preload)
var lean_fb := 0.0       # -1 forward .. +1 back
var body_lean := 0.0     # side lean of upper body relative to bike (rad)
var steer := 0.0
var crank := 0.0
var counter_roll := 0.0  # upper-body counter rotation vs bike (whips)
var counter_yaw := 0.0
var hip_shift := 0.0
var air_extension := 0.0
# separate rider body (RiderBody, driven by Bike): when on, the pelvis is moved by body_offset
# and the upper body takes body_basis (relative to the bike) instead of counter_roll / yaw / lean
var body_on := false
var body_offset := Vector3.ZERO
var body_basis := Basis()
# look-only joint angles from the body pose (BodyPoses LOOK params, degrees; the defaults are the
# rest look): knees / elbows swing round the hip-ankle / shoulder-hand line
var knee_out := Vector2(8.0, 8.0)     # left, right
var elbow_out := Vector2(20.0, 20.0)
var head_turn := 0.0
## Tricks (beta, Tricks node): which trick and how far each hand / foot is off the bike, 0..1.
## kind: "no_hander", "tuck", "canacan_l/r", "one_foot_l/r"; hands / feet: x = left, y = right.
var trick := {}
# where the head looks (rider-local direction; ZERO = straight along the torso, as posed) and
# which way is world up (rider-local): the bike sets them each frame
var gaze := Vector3.ZERO
var gaze_up := Vector3.UP
var _pose_gaze := Vector3(INF, INF, INF)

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
	if _pose_pending and is_visible_in_tree():
		skin.head_turn = head_turn
		skin.pose_rider(seg)
		_pose_pending = false


## A skinned copy of the character that follows the ragdoll's bodies (called by Ragdoll).
func make_ragdoll_skin(bodies: Dictionary) -> RiderSkin:
	var rs := RiderSkin.new()
	rs.follow_bodies(bodies, seg)
	return rs


func _add(n: String, mi: MeshInstance3D, m: Material) -> void:
	parts[n] = mi
	mats[n] = m
	add_child(mi)


func _grip(side: float) -> Vector3:
	var pivot := Bike.V10_STEER_PIVOT
	var g := Bike.V10_GRIP_CENTER + Vector3(Bike.V10_GRIP_HALF * side, 0, 0)
	return pivot + Basis(Bike.V10_STEER_AXIS.normalized(), -steer) * (g - pivot)


func _pedal(side: float) -> Vector3:
	var a := crank + (0.0 if side > 0.0 else PI)
	return Bike.V10_BB + Vector3(0.13 * side, 0, 0) + Vector3(0, -sin(a), cos(a)) * Bike.V10_CRANK_LEN


## The riding ("attack") position of the pelvis in bike space, before limb reach.
func rest_pelvis() -> Vector3:
	# standing "attack position": hips over / behind the bottom bracket, knees and elbows bent
	# hips back and torso fairly upright: the head sits ~0.3 m behind the grips (day2video1, the
	# bars sit across the bottom of the helmet-cam frame)
	var pel := Vector3(0, 0.70, 0.40)
	pel += Vector3(0, -0.16 * crouch, 0.05 * crouch)
	pel += Vector3(hip_shift, 0.035 * air_extension, -0.045 * air_extension)
	pel.z += 0.17 * lean_fb if lean_fb > 0.0 else 0.12 * lean_fb
	pel.y -= 0.05 * absf(lean_fb)
	return pel


## Upper-body orientation relative to the bike.
func upper_basis() -> Basis:
	if body_on:
		return body_basis
	return Basis(Vector3.UP, counter_yaw) * Basis(Vector3.FORWARD, counter_roll + body_lean)


func _torso_dir(cb: Basis) -> Vector3:
	var alpha := 38.0 + 18.0 * crouch - 12.0 * lean_fb - 8.0 * air_extension
	var tr_amt := float(trick.get("amount", 0.0))
	if tr_amt > 0.0:
		match str(trick.get("kind", "")):
			"no_hander": alpha = lerpf(alpha, 12.0, tr_amt)       # stands tall, chest up
			"tuck": alpha = lerpf(alpha, 18.0, tr_amt)            # compact and upright over the bars
			_: alpha = lerpf(alpha, alpha - 10.0, tr_amt)          # foot tricks: sit up a little for balance
	alpha = deg_to_rad(alpha)
	return cb * Vector3(0, cos(alpha), -sin(alpha))


## Moves a pelvis position until both hands reach the grips and both feet the pedals.
## Leaves some elbow bend so full-lock air poses don't straighten the arms.
## Keeps the body out of the bike (rider frame = bike frame): the seat bones stay above the
## saddle and the rear tyre unless the hips are hung off to the side, and the chest can't fold
## down onto the bars (shoulders at least SHOULDER_TO_GRIP from the grips).
const SEAT_CLEAR := 0.10              # seat bones below the pelvis point
const SADDLE_TOP := 0.42              # Bike.V10_SADDLE.y
const SHOULDER_TO_GRIP := 0.25
func clear_bike(pel: Vector3, cb: Basis) -> Vector3:
	var floor_y := -INF
	if pel.z > -0.30 and pel.z < 0.45:
		floor_y = SADDLE_TOP + SEAT_CLEAR - (0.04 if pel.z < 0.05 else 0.0)   # saddle / top tube
	var dz := pel.z - 0.58                                                     # rear tyre (hub z, R 0.36)
	if absf(dz) < 0.36 + SEAT_CLEAR:
		floor_y = maxf(floor_y, sqrt(maxf(0.0, pow(0.36 + SEAT_CLEAR, 2.0) - dz * dz)))
	# hung off to the side in a corner: the hips can go lower beside the bike
	floor_y -= smoothstep(0.14, 0.32, absf(pel.x)) * 0.6
	if pel.y < floor_y:
		pel.y = floor_y
	var tdir := _torso_dir(cb)
	var side_v := cb * Vector3.RIGHT
	for side: float in [-1.0, 1.0]:
		var shoulder := pel + tdir * (L_TORSO - 0.06) + side_v * 0.19 * side
		var to := shoulder - _grip(side)
		if to.length() < SHOULDER_TO_GRIP:
			pel += to.normalized() * (SHOULDER_TO_GRIP - to.length()) if to.length() > 0.001 else Vector3(0, 0.02, 0.02)
	return pel


func reach_pelvis(pel: Vector3, cb: Basis) -> Vector3:
	var tdir := _torso_dir(cb)
	var side_v := cb * Vector3.RIGHT
	for _pass_index in 2:
		for side: float in [-1.0, 1.0]:
			var shoulder := pel + tdir * (L_TORSO - 0.06) + side_v * 0.19 * side
			var reach := _grip(side) - shoulder
			pel += reach - reach.limit_length(L_UA + L_FA + GRIP_PALM - 0.02)
		for side: float in [-1.0, 1.0]:
			var hip := pel + Vector3(0.1 * side, 0, 0)
			var reach := _pedal(side) + Vector3.UP * 0.05 - hip
			pel += reach - reach.limit_length(L_TH + L_SH - 0.012)
	return pel


func update_pose() -> void:
	var hips := Vector3(crouch, lean_fb, hip_shift)
	var shoulders := Vector3(counter_roll, counter_yaw, body_lean)
	var contact := Vector3(crank, steer, air_extension)
	var body := Transform3D(body_basis, body_offset) if body_on else Transform3D()
	var look := Vector4(knee_out.x, knee_out.y, elbow_out.x, elbow_out.y)
	var tr_h: Vector2 = trick.get("hands", Vector2.ZERO)
	var tr_f: Vector2 = trick.get("feet", Vector2.ZERO)
	look += Vector4(tr_h.x, tr_h.y, tr_f.x, tr_f.y) * 1000.0   # a trick moving also re-poses
	const POSE_EPSILON_SQUARED := 0.00000012
	if hips.distance_squared_to(_pose_hips) < POSE_EPSILON_SQUARED 			and shoulders.distance_squared_to(_pose_shoulders) < POSE_EPSILON_SQUARED 			and contact.distance_squared_to(_pose_contact) < POSE_EPSILON_SQUARED 			and body.is_equal_approx(_pose_body) and look.is_equal_approx(_pose_look) and is_equal_approx(head_turn, _pose_head):
		return
	_pose_hips = hips
	_pose_shoulders = shoulders
	_pose_contact = contact
	_pose_body = body
	_pose_look = look
	_pose_head = head_turn
	_pose_pending = true
	var cb := upper_basis()
	var pel := rest_pelvis() + (body_offset if body_on else Vector3.ZERO)
	pel = clear_bike(reach_pelvis(pel, cb), cb)
	# tricks move the body too: a tuck drops it low and forward over the bars, a no-hander sits
	# up and back a little (the knees hold the seat)
	var tr_amt := float(trick.get("amount", 0.0))
	if tr_amt > 0.0:
		match str(trick.get("kind", "")):
			"tuck": pel = pel.lerp(Vector3(0.0, 0.52, 0.17), tr_amt)    # bars in the lap (Wikipedia: "bars in your lap, legs pinching top tube")
			"no_hander": pel += Vector3(0.0, 0.015, -0.02) * tr_amt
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
		var sh := neck - tdir * 0.06 + side_v * 0.19 * side
		var grip := _grip(side)
		var wrist := grip - (grip - sh).normalized() * GRIP_PALM
		# trick: the hand leaves the bar for a free position (spring-timed by Tricks)
		var hand_off: float = tr_h.x if side < 0.0 else tr_h.y
		if hand_off > 0.001:
			var up_v := cb * Vector3.UP
			var fwd_v := cb * Vector3.FORWARD
			# no-hander (reference photo): arms nearly straight, out to the sides at shoulder height
			var free := sh + side_v * side * 0.58 + up_v * 0.07 + fwd_v * 0.06
			if str(trick.get("kind", "")) == "tuck":
				free = sh + side_v * side * 0.50 - up_v * 0.22 - fwd_v * 0.10     # tuck: arms out low and a little back
			wrist = wrist.lerp(free, hand_off)
		var arm_pole := cb * Vector3(0.6 * side, -0.5, 0.5)
		var e_out: float = elbow_out.x if side < 0.0 else elbow_out.y
		arm_pole = _swing_pole(arm_pole, wrist - sh, side * (e_out - 20.0))
		var arm := U.ik(sh, wrist, L_UA, L_FA, arm_pole)
		seg["ua_" + sn] = [sh, arm[0], 0.055]
		seg["fa_" + sn] = [arm[0], arm[1], 0.05]
		# the grip and the bar's direction there: RiderSkin aims the glove at it (fingers on the bar)
		if hand_off < 0.35:
			var bar := Basis(Bike.V10_STEER_AXIS.normalized(), -steer) * Vector3.RIGHT
			seg["grip_" + sn] = [grip, grip + bar * 0.1, 0.0]
		else:
			seg.erase("grip_" + sn)          # off the bar: the hand follows the forearm
		U.place(parts["ua_" + sn], sh, arm[0])
		U.place(parts["fa_" + sn], arm[0], arm[1])
		parts["hand_" + sn].position = arm[1]
		var hip := pel + Vector3(0.1 * side, 0, 0)
		var foot := _pedal(side) + Vector3(0, 0.05, 0)
		var foot_off: float = tr_f.x if side < 0.0 else tr_f.y
		var k_pinch := 0.0
		match str(trick.get("kind", "")):
			"tuck", "no_hander": k_pinch = 14.0 * float(trick.get("amount", 0.0))   # knees squeeze the frame / seat
		if foot_off > 0.001:
			var kind := str(trick.get("kind", ""))
			# one-footer: leg kicked straight out to the side, a little back
			var free := hip + Vector3(side * 0.74, -0.36, 0.18)
			if kind.begins_with("canacan"):
				# can-can (Foster 1987 photo): the leg goes over the top tube and kicks forward and
				# down on the other side, foot out ahead of the down tube
				free = Vector3(-side * 0.50, 0.0, -0.58)
			free = hip + (free - hip).limit_length(L_TH + L_SH - 0.03)
			foot = foot.lerp(free, foot_off)
			if kind.begins_with("canacan"):
				foot.y += sin(PI * foot_off) * 0.32          # lift the leg up and over the top tube on the way
		var k_out: float = (knee_out.x if side < 0.0 else knee_out.y) - k_pinch
		var leg_pole := _swing_pole(Vector3(0.12 * side, 0.4, -1.0), foot - hip, -side * (k_out - 8.0))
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
