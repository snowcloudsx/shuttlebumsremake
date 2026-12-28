extends RefCounted
## Join the two existing trouser legs at the upper thigh. The two halves
## share a centre seam from the waistband down and around the inseam.
var pos: PackedVector3Array
var normals: PackedVector3Array
var bones: PackedInt32Array
var weights: PackedFloat32Array
var uv: PackedVector2Array
var parts: PackedVector2Array
var colors: PackedColorArray
var ids := PackedInt32Array()
var seam := {}
var ease := 0.0

func build(arr: Array, cut: int, fit: int) -> Array:
	pos = arr[Mesh.ARRAY_VERTEX]
	normals = arr[Mesh.ARRAY_NORMAL]
	bones = arr[Mesh.ARRAY_BONES]
	weights = arr[Mesh.ARRAY_WEIGHTS]
	uv = arr[Mesh.ARRAY_TEX_UV]
	parts = arr[Mesh.ARRAY_TEX_UV2]
	if arr[Mesh.ARRAY_COLOR] != null:
		colors = arr[Mesh.ARRAY_COLOR]
	var src: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var rings := [{}, {}]
	var weld := {}
	var first := pos.size()
	var width := 0.0
	for i in first:
		if pos[i].y < 0.71 or pos[i].y > 0.76:
			continue
		var side := RiderSkin.Garments._leg_of(arr, i)
		var ring: Dictionary = rings[0 if side < 0 else 1]
		var key := pos[i].snapped(Vector3.ONE * 0.0001)
		weld[i] = ring.get(key, i)
		ring[key] = weld[i]
		width = maxf(width, absf(pos[i].x))
	var count := 26 if cut == 1 else 22
	if rings[0].size() != count or rings[1].size() != count:
		return arr
	ease = clampf((width - 0.175) * 0.55 + (fit - 30) * 0.00012, -0.008, 0.048)
	for i in range(0, src.size(), 3):
		if maxf(pos[src[i]].y, maxf(pos[src[i+1]].y, pos[src[i+2]].y)) > 0.76:
			continue
		for j in 3:
			var k := src[i+j]
			ids.append(weld.get(k, k))
	for side in [-1, 1]:
		_half(rings[0 if side < 0 else 1].values(), side)
	# Average across shared vertices, including the junction with the old leg.
	normals.resize(pos.size())
	for i in weld:
		normals[i] = Vector3.ZERO
	for i in range(0, ids.size(), 3):
		var a := ids[i]
		var b := ids[i+1]
		var c := ids[i+2]
		var n := (pos[c] - pos[a]).cross(pos[b] - pos[a])
		for k in [a, b, c]:
			if k >= first or weld.has(k):
				normals[k] += n
	for i in range(first, pos.size()):
		normals[i] = normals[i].normalized()
	for i in weld:
		normals[i] = normals[i].normalized()
	# Compact unused vertices from the old seat and welded seams.
	var remap := PackedInt32Array()
	remap.resize(pos.size())
	remap.fill(-1)
	for i in ids:
		remap[i] = 0
	var used := 0
	for i in pos.size():
		if remap[i] < 0:
			continue
		remap[i] = used
		pos[used] = pos[i]
		normals[used] = normals[i]
		uv[used] = uv[i]
		parts[used] = parts[i]
		if not colors.is_empty():
			colors[used] = colors[i]
		for k in 4:
			bones[4*used+k] = bones[4*i+k]
			weights[4*used+k] = weights[4*i+k]
		used += 1
	for i in ids.size():
		ids[i] = remap[ids[i]]
	pos.resize(used)
	normals.resize(used)
	uv.resize(used)
	parts.resize(used)
	bones.resize(4 * used)
	weights.resize(4 * used)
	if not colors.is_empty():
		colors.resize(used)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = normals
	arr[Mesh.ARRAY_BONES] = bones
	arr[Mesh.ARRAY_WEIGHTS] = weights
	arr[Mesh.ARRAY_TEX_UV] = uv
	arr[Mesh.ARRAY_TEX_UV2] = parts
	arr[Mesh.ARRAY_INDEX] = ids
	if not colors.is_empty():
		arr[Mesh.ARRAY_COLOR] = colors
	arr[Mesh.ARRAY_TANGENT] = null
	return arr


func _point(p: Vector3) -> int:
	if absf(p.x) < 0.00001:
		p.x = 0.0
		if seam.has(p):
			return seam[p]
		seam[p] = pos.size()
	var b := RiderSkin.B
	# Each thigh pulls its own glute. The centre shares both, fading
	# into the same pelvis and spine weights used by the bare lower back.
	var leg := 1.0 - smoothstep(0.745, 0.995, p.y)
	var right := smoothstep(-0.070, 0.070, p.x)
	var spine := smoothstep(0.97, 1.15, p.y)
	var w := RiderSkin._wt([[b.TH_L, leg * (1.0 - right)], [b.TH_R, leg * right],
		[b.PELVIS, (1.0 - leg) * (1.0 - spine)], [b.SPINE, (1.0 - leg) * spine]])
	bones.append_array(w[0])
	weights.append_array(w[1])
	pos.append(p)
	uv.append(Vector2(p.x, p.y))
	parts.append(Vector2(p.z, 2.0 if p.y >= 0.835 else 3.0))
	if not colors.is_empty():
		colors.append(Color(1, 1, 1, 1))
	return pos.size() - 1


func _strip(low: Array, high: Array, side: int, closed: bool) -> void:
	for i in (high.size() if closed else high.size() - 1):
		var j := (i + 1) % high.size()
		var a: int = low[i]
		var b: int = high[i]
		var c: int = high[j]
		var d: int = low[j]
		ids.append_array([a,b,c,a,c,d] if side > 0 else [a,c,b,a,d,c])


func _half(ring: Array, side: int) -> void:
	var n := ring.size()
	var outer := 16 if n == 22 else 18
	# Start at the inner front and walk around the outside to the inner back.
	var phase := PI * outer / n + 0.5 * TAU / n
	var angle := func(i: int) -> float:
		return fposmod(atan2(parts[i].x, side * uv[i].x - 0.095) + phase, TAU)
	ring.sort_custom(func(i: int, j: int) -> bool: return angle.call(i) < angle.call(j))
	# Fitted meshes retain their original pattern coordinates. Use that
	# ordering even if the widest fit crosses the centre of the other leg.
	for i in ring:
		var radial := Vector2(side * pos[i].x - 0.095, pos[i].z)
		var direction := Vector2(side * uv[i].x - 0.095, parts[i].x).normalized()
		var r := minf(radial.length(), 0.115 + ease)
		pos[i] = Vector3(side * (0.095 + direction.x * r), pos[i].y, direction.y * r)
	var previous := ring
	# Height, half width, front depth, rear depth, glute definition.
	for row in [[0.855,0.176,0.092,0.117,0.016], [0.886,0.178,0.098,0.131,0.015],
			[0.923,0.176,0.107,0.139,0.013], [0.96,0.167,0.111,0.137,0.008],
			[0.997,0.155,0.107,0.123,0.003], [1.029,0.148,0.103,0.112,0.0],
			[1.044,0.145,0.100,0.107,0.0]]:
		var y: float = row[0]
		var room := ease * (1.0 - smoothstep(0.855, 1.044, y))
		var arc := []
		for j in outer + 1:
			var a := PI * (float(j) / outer - 0.5)
			var x := cos(a) * (float(row[1]) + room)
			var z := sin(a) * (float(row[3] if a > 0 else row[2]) + room * 0.72)
			if a > 0:
				z += float(row[4]) * (exp(-pow((x - 0.071) / 0.048, 2)) - 0.45 * exp(-pow(x / 0.029, 2)))
			arc.append(_point(Vector3(side * x, y, z)))
		if previous == ring:
			for j in range(outer + 1, n):
				var t := float(j - outer) / (n - outer)
				var p := pos[arc[outer]].lerp(pos[arc[0]], t)
				p.y -= 0.049 * sin(PI * t)
				arc.append(_point(p))
			for t in [0.25, 0.5, 0.75]:
				var loop := []
				for j in n:
					var p := pos[ring[j]].lerp(pos[arc[j]], t)
					p.z += smoothstep(0.0, 0.09, p.z) * 0.008 * sin(PI * t)
					loop.append(_point(p))
				_strip(previous, loop, side, true)
				previous = loop
			_strip(previous, arc, side, true)
		else:
			_strip(previous, arc, side, false)
		previous = arc
