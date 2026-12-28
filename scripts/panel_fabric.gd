extends RefCounted
## Small, body-relative fabric ripples over the skinned and sewn surfaces.
## Each 8 x 8 patch wraps a torso, sleeve or trouser leg. The OBJ triangle
## adjacency controls how strongly a wrinkle travels to the next patch node.
const ATLAS := preload("res://assets/garments/fabric_panels.res")
const STEP := 1.0 / 60.0
const B := RiderSkin.B
const LIMBS := [B.CHEST, B.UA_L, B.UA_R, B.TH_L, B.TH_R]
const TIPS := [B.PELVIS, B.FA_L, B.FA_R, B.SH_L, B.SH_R]
var edges: PackedVector3Array = ATLAS.get_meta("links")
var rest := RiderSkin.rest_poses()
var height := PackedFloat32Array()
var velocity := PackedFloat32Array()
var wave := PackedVector4Array()
var last_axis := PackedVector3Array()
var elapsed := 0.0
var carry := 0.0

func _init() -> void:
	height.resize(320)
	velocity.resize(320)
	wave.resize(80)
	last_axis.resize(5)

func advance(dt: float, sk: Skeleton3D, wind: Vector3, inertia: Vector3, upper: bool) -> bool:
	carry += clampf(dt, 0.0, STEP * 3.0)
	if carry + 0.000001 < STEP:
		return false
	var first := 0 if upper else 192
	while carry + 0.000001 >= STEP:
		carry -= STEP
		elapsed += STEP
		# Spring forces use the previous heights, so each link transfers
		# equal and opposite impulses independent of iteration order.
		for e in edges:
			var a := int(e.x)
			if a < first:
				continue
			var b := int(e.y)
			var dv := (height[b] - height[a]) * (55.0 + 8.0 * e.z) * STEP
			velocity[a] += dv
			velocity[b] -= dv
		for patch in range(first / 64, 5):
			var root: int = LIMBS[patch]
			var tip: int = TIPS[patch]
			var upper_basis := sk.get_bone_pose(root).basis * rest[root].basis.transposed()
			var lower_basis := sk.get_bone_pose(tip).basis * rest[tip].basis.transposed()
			var axis := lower_basis.y
			var kick := Vector3.ZERO
			if last_axis[patch] != Vector3.ZERO:
				kick = ((axis - last_axis[patch]) / STEP).limit_length(7.0)
			last_axis[patch] = axis
			var force := wind.limit_length(22.0) * 0.16 + inertia.limit_length(32.0) * 0.065 + kick * 0.28
			var flutter := minf(1.0, wind.length() / 14.0)
			for row in 8:
				var t := row / 7.0
				var freedom := smoothstep(0.0, 0.28, t)
				if patch != 0:
					freedom *= 1.0 - smoothstep(0.72, 1.0, t)
				var local := (upper_basis.transposed() * force).lerp(lower_basis.transposed() * force, smoothstep(0.35, 0.65, t))
				for col in 8:
					var i := patch * 64 + row * 8 + col
					var angle := TAU * col / 8.0
					var side := -1.0 if patch == 1 or patch == 3 else 1.0
					var load := local.x * sin(angle) * side + local.z * cos(angle)
					load += flutter * sin(elapsed * 18.0 - row * 1.1 + angle + patch)
					velocity[i] += (load * freedom - height[i] * 430.0 - velocity[i] * 19.0) * STEP
					height[i] = clampf(height[i] + velocity[i] * STEP, -0.006, 0.009) * freedom
					wave[i >> 2][i & 3] = height[i]
	return true
