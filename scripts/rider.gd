class_name Rider
extends Node3D
## Rider posed procedurally in bike space. The visible body is one skinned character
## (RiderSkin) whose skeleton follows the segments below every frame.
## Exposes its segments so the crash ragdoll can be spawned in the exact same pose.


const L_TORSO := 0.50
const L_UA := 0.30
const L_FA := 0.30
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

var parts := {}          # name -> MeshInstance3D
var seg := {}            # name -> [a, b, radius] in local space
var mats := {}           # name -> Material


var skin: RiderSkin
var _pose_pending := false
var _pose_hips := Vector3(INF, INF, INF)
var _pose_shoulders := Vector3.ZERO
var _pose_contact := Vector3.ZERO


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
	if _pose_pending and is_visible_in_tree():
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


func update_pose() -> void:
	var hips := Vector3(crouch, lean_fb, hip_shift)
	var shoulders := Vector3(counter_roll, counter_yaw, body_lean)
	var contact := Vector3(crank, steer, air_extension)
	const POSE_EPSILON_SQUARED := 0.00000012
	if hips.distance_squared_to(_pose_hips) < POSE_EPSILON_SQUARED \
			and shoulders.distance_squared_to(_pose_shoulders) < POSE_EPSILON_SQUARED \
			and contact.distance_squared_to(_pose_contact) < POSE_EPSILON_SQUARED:
		return
	_pose_hips = hips
	_pose_shoulders = shoulders
	_pose_contact = contact
	_pose_pending = true
	# standing "attack position": hips over / behind the bottom bracket, knees and elbows bent
	var pel := Vector3(0, 0.70, 0.30)
	pel += Vector3(0, -0.16 * crouch, 0.05 * crouch)
	pel += Vector3(hip_shift, 0.035 * air_extension, -0.045 * air_extension)
	pel.z += 0.17 * lean_fb if lean_fb > 0.0 else 0.12 * lean_fb
	pel.y -= 0.05 * absf(lean_fb)
	var alpha := deg_to_rad(48.0 + 18.0 * crouch - 12.0 * lean_fb - 8.0 * air_extension)
	var cb := Basis(Vector3.UP, counter_yaw) * Basis(Vector3.FORWARD, counter_roll + body_lean)
	var tdir := cb * Vector3(0, cos(alpha), -sin(alpha))
	var side_v := cb * Vector3.RIGHT
	# Shift the hips within reach of the grips as the shoulders counter-rotate.
	# Leave some elbow bend so full-lock air poses don't straighten the arms.
	for _pass_index in 2:
		for side: float in [-1.0, 1.0]:
			var shoulder := pel + tdir * (L_TORSO - 0.06) + side_v * 0.19 * side
			var reach := _grip(side) - shoulder
			pel += reach - reach.limit_length(L_UA + L_FA - 0.028)
		for side: float in [-1.0, 1.0]:
			var hip := pel + Vector3(0.1 * side, 0, 0)
			var reach := _pedal(side) + Vector3.UP * 0.05 - hip
			pel += reach - reach.limit_length(L_TH + L_SH - 0.012)
	var neck := pel + tdir * L_TORSO
	var head := neck + tdir * 0.19
	seg["torso"] = [pel, neck, R_TORSO]
	seg["head"] = [head, head, R_HEAD]
	U.place(parts["torso"], pel, neck)
	parts["head"].position = head
	for side: float in [-1.0, 1.0]:
		var sn := "l" if side < 0.0 else "r"
		var sh := neck - tdir * 0.06 + side_v * 0.19 * side
		var arm := U.ik(sh, _grip(side), L_UA, L_FA, cb * Vector3(0.6 * side, -0.5, 0.5))
		seg["ua_" + sn] = [sh, arm[0], 0.055]
		seg["fa_" + sn] = [arm[0], arm[1], 0.05]
		U.place(parts["ua_" + sn], sh, arm[0])
		U.place(parts["fa_" + sn], arm[0], arm[1])
		parts["hand_" + sn].position = arm[1]
		var hip := pel + Vector3(0.1 * side, 0, 0)
		var foot := _pedal(side) + Vector3(0, 0.05, 0)
		var leg := U.ik(hip, foot, L_TH, L_SH, Vector3(0.12 * side, 0.4, -1.0))
		seg["th_" + sn] = [hip, leg[0], 0.075]
		seg["sh_" + sn] = [leg[0], leg[1], 0.062]
		U.place(parts["th_" + sn], hip, leg[0])
		U.place(parts["sh_" + sn], leg[0], leg[1])


## Segment endpoints in world space: [a, b, radius].
func segment_global(n: String) -> Array:
	var s: Array = seg[n]
	var gt := global_transform
	return [gt * (s[0] as Vector3), gt * (s[1] as Vector3), s[2]]
