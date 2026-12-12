class_name PoseCodec
extends RefCounted
## One frame of a rider's pose, packed small: used by race ghosts (many frames, compressed)
## and by multiplayer (one frame per packet). A frame is [bike, rider, parts[], bones[]]:
## the bike's global transform, the rider skin's global transform, the bike's moving parts
## (BikeModel.moving_parts) and the skeleton's bone poses, all as local transforms.
##
## Bytes per frame: bike position (3 f32) + rotation (4 s16), then rider (relative to the
## bike), parts and bones as local mm positions (3 s16) + rotation (4 s16): 20 + 14 * (1 + parts + bones).

## The live pose of `bike` (parts: its model.moving_parts(), cached by the caller).
static func sample(bike: Bike, parts: Array[Node3D]) -> Array:
	var skin: RiderSkin = bike.rider.skin
	var xs: Array[Transform3D] = []
	for part in parts:
		xs.append(part.transform)
	var bones: Array[Transform3D] = []
	for i in skin.skeleton.get_bone_count():
		bones.append(skin.skeleton.get_bone_pose(i))
	return [bike.model.root.global_transform, skin.global_transform, xs, bones]


static func frame_size(n_parts: int, n_bones: int) -> int:
	return 20 + 14 * (1 + n_parts + n_bones)


static func write_frame(b: StreamPeerBuffer, fr: Array) -> void:
	var bp: Transform3D = fr[0]
	b.put_float(bp.origin.x)
	b.put_float(bp.origin.y)
	b.put_float(bp.origin.z)
	put_quat(b, bp.basis)
	put_local(b, bp.affine_inverse() * (fr[1] as Transform3D))
	for x: Transform3D in fr[2]:
		put_local(b, x)
	for x: Transform3D in fr[3]:
		put_local(b, x)


static func read_frame(b: StreamPeerBuffer, n_parts: int, n_bones: int) -> Array:
	var o := Vector3(b.get_float(), b.get_float(), b.get_float())
	var bike_pose := Transform3D(Basis(get_quat(b)), o)
	var rider := bike_pose * get_local(b)
	var parts: Array[Transform3D] = []
	for k in n_parts:
		parts.append(get_local(b))
	var bones: Array[Transform3D] = []
	for k in n_bones:
		bones.append(get_local(b))
	return [bike_pose, rider, parts, bones]


## Blend two frames (w 0..1). A jump of more than `snap` metres (a respawn) is not blended.
static func blend(a: Array, b: Array, w: float, snap := 12.0) -> Array:
	if (a[0] as Transform3D).origin.distance_squared_to((b[0] as Transform3D).origin) > snap * snap:
		return b if w >= 0.5 else a
	var parts: Array[Transform3D] = []
	for k in mini((a[2] as Array).size(), (b[2] as Array).size()):
		parts.append((a[2][k] as Transform3D).interpolate_with(b[2][k], w))
	var bones: Array[Transform3D] = []
	for k in mini((a[3] as Array).size(), (b[3] as Array).size()):
		bones.append((a[3][k] as Transform3D).interpolate_with(b[3][k], w))
	return [(a[0] as Transform3D).interpolate_with(b[0], w), (a[1] as Transform3D).interpolate_with(b[1], w),
		parts, bones]


static func put_quat(b: StreamPeerBuffer, basis: Basis) -> void:
	var q := basis.orthonormalized().get_rotation_quaternion()
	if q.w < 0.0:
		q = -q
	for c in [q.x, q.y, q.z, q.w]:
		b.put_16(clampi(roundi(c * 32767.0), -32767, 32767))


static func put_local(b: StreamPeerBuffer, x: Transform3D) -> void:
	for c in [x.origin.x, x.origin.y, x.origin.z]:
		b.put_16(clampi(roundi(c * 1000.0), -32767, 32767))
	put_quat(b, x.basis)


static func get_quat(b: StreamPeerBuffer) -> Quaternion:
	var q := Quaternion(b.get_16() / 32767.0, b.get_16() / 32767.0, b.get_16() / 32767.0, b.get_16() / 32767.0)
	return q.normalized() if q.length_squared() > 0.0001 else Quaternion.IDENTITY


static func get_local(b: StreamPeerBuffer) -> Transform3D:
	var o := Vector3(b.get_16() / 1000.0, b.get_16() / 1000.0, b.get_16() / 1000.0)
	return Transform3D(Basis(get_quat(b)), o)
