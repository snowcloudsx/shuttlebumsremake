class_name Rider
extends Node3D
## Primitive rider (blue capsules, white head, tan hands) posed procedurally in bike space.
## Exposes its segments so the crash ragdoll can be spawned in the exact same pose.

const BLUE := Color(0.10, 0.33, 0.95)
const SKIN := Color(0.93, 0.80, 0.50)
const WHITE := Color(0.97, 0.97, 0.97)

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

var parts := {}          # name -> MeshInstance3D
var seg := {}            # name -> [a, b, radius] in local space
var mats := {}           # name -> Material


func _ready() -> void:
	var mb := U.mat(BLUE, 0.75)
	var ms := U.mat(SKIN, 0.7)
	var mw := U.mat(WHITE, 0.5)
	_add("torso", U.capsule(R_TORSO, L_TORSO, mb), mb)
	_add("head", U.sphere(R_HEAD, mw), mw)
	for s in ["l", "r"]:
		_add("ua_" + s, U.capsule(0.055, L_UA, mb), mb)
		_add("fa_" + s, U.capsule(0.05, L_FA, mb), mb)
		_add("hand_" + s, U.sphere(0.05, ms), ms)
		_add("th_" + s, U.capsule(0.075, L_TH, mb), mb)
		_add("sh_" + s, U.capsule(0.062, L_SH, mb), mb)
	update_pose()


func _add(n: String, mi: MeshInstance3D, m: Material) -> void:
	parts[n] = mi
	mats[n] = m
	add_child(mi)


func _grip(side: float) -> Vector3:
	var top := Bike.HEAD_TOP
	var center := top + Bike.HEAD_AXIS * 0.05 + Vector3(0, 0.01, -0.07)
	var g := center + Vector3(0.34 * side, 0, 0)
	return top + Basis(Bike.HEAD_AXIS, -steer) * (g - top)


func _pedal(side: float) -> Vector3:
	var a := crank + (0.0 if side > 0.0 else PI)
	return Bike.BB + Vector3(0.13 * side, 0, 0) + Vector3(0, -sin(a), cos(a)) * 0.17


func update_pose() -> void:
	var pel := Vector3(0, 0.66, 0.27)
	pel += Vector3(0, -0.13 * crouch, 0.05 * crouch)
	pel.z += 0.17 * lean_fb if lean_fb > 0.0 else 0.12 * lean_fb
	pel.y -= 0.05 * absf(lean_fb)
	var alpha := deg_to_rad(30.0 + 25.0 * crouch - 14.0 * lean_fb)
	var cb := Basis(Vector3.UP, counter_yaw) * Basis(Vector3.FORWARD, counter_roll + body_lean)
	var tdir := cb * Vector3(0, cos(alpha), -sin(alpha))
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
