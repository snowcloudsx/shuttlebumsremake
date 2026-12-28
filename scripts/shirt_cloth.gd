extends RefCounted
## Low-resolution cloth in rider space. Each point follows a skinned rest
## target plus a simulated offset. Render vertices interpolate those offsets.
## Ring order (+Z back, +X right) must match garage_cloth.gdshader.
const STEP := 1.0 / 90.0
const SIDE := 12
const BODY := 60
const COUNT := 92
const B := RiderSkin.B
var rest := PackedVector3Array()
var target := PackedVector3Array()
var offset := PackedVector3Array()
var velocity := PackedVector3Array()
var freedom := PackedFloat32Array()
var edges := PackedVector2Array()
var lengths := PackedFloat32Array()
var stiffness := PackedFloat32Array()
var skin: Array[Transform3D] = []
var inverse_rest := RiderSkin.rest_poses()
var clock := 0.0
var carry := 0.0
var long_arm := false
var centres := PackedVector3Array()
var axes := PackedVector3Array()
var radius := PackedFloat32Array()

func _init(long_sleeves := false) -> void:
	long_arm = long_sleeves
	for i in inverse_rest.size():
		inverse_rest[i] = inverse_rest[i].affine_inverse()
	skin.resize(inverse_rest.size())
	offset.resize(COUNT)
	velocity.resize(COUNT)
	target.resize(COUNT)
	# Collar and upper shoulder are kinematic. Wider bottom ring leaves
	# room for the fabric to gather above the waistband.
	for row in 5:
		var y := 1.4 - 0.11 * row
		for i in SIDE:
			var a := TAU * i / SIDE
			rest.append(Vector3(sin(a) * (0.18 + 0.022 * float(row == 4)), y, cos(a) * 0.14))
			freedom.append(row / 4.0)
	_panel(0, SIDE, 5)
	for sign_x: float in [-1.0, 1.0]:
		var start := rest.size()
		for row in 4:
			var t := row / 3.0
			for i in 4:
				var a := TAU * i / 4
				var r := lerpf(0.071, 0.044 if long_arm else 0.076, t)
				rest.append(Vector3(sign_x * 0.19 + r * sin(a), lerpf(1.40, 0.89 if long_arm else 1.21, t), r * cos(a)))
				freedom.append(t)
		_panel(start, 4, 4)

func _link(a: int, b: int, k: float) -> void:
	edges.append(Vector2(a, b))
	lengths.append(rest[a].distance_to(rest[b]))
	stiffness.append(k)

func _panel(start: int, width: int, rows: int) -> void:
	for row in range(1, rows):
		for i in width:
			var a := start + row * width + i
			var b := start + row * width + (i + 1) % width
			_link(a, b, 0.58)
			_link(a, a - width, 0.72)
			_link(a, b - width, 0.19) # diagonal shear
			if row > 1:
				_link(a, a - 2 * width, 0.085) # flexion

func _body(p: Vector3) -> Vector3:
	var a := smoothstep(0.97, 1.15, p.y)
	var b := smoothstep(1.13, 1.33, p.y)
	return (skin[B.PELVIS] * p).lerp((skin[B.SPINE] * p).lerp(skin[B.CHEST] * p, b), a)

func _capsule(a: Vector3, b: Vector3, r: float) -> void:
	centres.append(a)
	axes.append(b - a)
	radius.append(r)

func _pose(skeleton: Skeleton3D) -> void:
	for i in skin.size():
		skin[i] = skeleton.get_bone_pose(i) * inverse_rest[i]
	centres.clear()
	axes.clear()
	radius.clear()
	for row in 5:
		var y := 1.4 - row * 0.11
		var half := 0.06 if row < 2 else 0.054
		_capsule(_body(Vector3(-half, y, 0)), _body(Vector3(half, y, 0)), 0.111 if row < 2 else 0.104)
	for side in 2:
		var x := -1.0 if side == 0 else 1.0
		var elbow := Vector3(x * 0.19, 1.14, 0)
		var upper := skin[B.UA_L + side * 3]
		var lower := skin[B.FA_L + side * 3]
		var leg := skin[B.TH_L + side * 3]
		_capsule(upper * Vector3(x * 0.19, 1.44, 0), upper * elbow, 0.056)
		_capsule(lower * elbow, lower * Vector3(x * 0.19, 0.84, 0), 0.043)
		_capsule(leg * Vector3(x * 0.1, 1, 0), leg * Vector3(x * 0.1, 0.69, 0), 0.082)
	for i in COUNT:
		var p := rest[i]
		if i < BODY:
			target[i] = _body(p)
		else:
			var j := B.UA_L if i < BODY + 16 else B.UA_R
			target[i] = (skin[j] * p).lerp(skin[j + 1] * p, smoothstep(1.19, 1.09, p.y))

func _contact(p: Vector3, c: int) -> Vector3:
	var axis := axes[c]
	var d := p - centres[c]
	d -= axis * clampf(d.dot(axis) / maxf(axis.length_squared(), 0.000001), 0.0, 1.0)
	if d.length_squared() < radius[c] * radius[c]:
		p += d.normalized() * (radius[c] - d.length())
	return p

func _step(wind: Vector3, gravity: Vector3, inertia: Vector3) -> void:
	clock += STEP
	var prev := offset.duplicate()
	var pressure := minf(wind.length_squared() / 225.0, 2.0)
	var flow := wind.normalized()
	for i in COUNT:
		var u := freedom[i]
		if u == 0.0:
			continue
		var axis := skin[B.SPINE].basis * Vector3(rest[i].x, 0, rest[i].z).normalized()
		var tail := maxf(axis.dot(flow), 0.0)
		var wave := sin(17.0 * clock + 24.0 * rest[i].x - u * 5.0) + 0.45 * sin(28.0 * clock + i * 0.9)
		var air := flow * (5.0 + tail * 12.0) + axis * wave * 5.0
		if i < BODY:
			air += skin[B.SPINE].basis.y * tail * (16.0 + wave * 7.0)
		var force := gravity + inertia + pressure * air
		# Let the last two torso rings swing independently of the hips.
		var spring := lerpf(185.0, 145.0, smoothstep(0.5, 1.0, u)) if i < BODY else 490.0
		velocity[i] += (u * force - spring * offset[i] - 13.0 * velocity[i]) * STEP
		offset[i] += STEP * velocity[i]
	for iteration in 2:
		for k in edges.size():
			var a := int(edges[k].x)
			var b := int(edges[k].y)
			var base := target[b] - target[a]
			var d := base + offset[b] - offset[a]
			# Allow the rig to bend at the elbow without pulling the cuff off.
			var goal := lerpf(lengths[k], base.length(), 0.72)
			var corr := d * ((1.0 - goal / maxf(d.length(), 0.0001)) * stiffness[k] / (freedom[a] + freedom[b]))
			offset[a] += corr * freedom[a]
			offset[b] -= corr * freedom[b]
		for i in COUNT:
			if freedom[i] == 0.0:
				continue
			var p := target[i] + offset[i]
			if i < BODY:
				var row := floori(float(i) / SIDE)
				for c in range(row - 1, mini(row + 2, 5)):
					p = _contact(p, c)
				if row >= 3:
					p = _contact(_contact(p, 7), 10)
			else:
				var c := 5 if i < BODY + 16 else 8
				p = _contact(_contact(p, c), c + 1)
			var travel := lerpf(0.122, 0.145, smoothstep(0.5, 1.0, freedom[i])) if i < BODY else 0.028
			offset[i] = (p - target[i]).limit_length(travel * freedom[i])
	for i in COUNT:
		velocity[i] = ((offset[i] - prev[i]) / STEP).limit_length(2.5)

func advance(dt: float, skeleton: Skeleton3D, wind: Vector3, gravity: Vector3, inertia: Vector3) -> void:
	carry += clampf(dt, 0.0, 0.067)
	if carry < STEP:
		return
	_pose(skeleton)
	while carry >= STEP:
		carry -= STEP
		_step(wind, gravity, inertia.limit_length(19.0))
