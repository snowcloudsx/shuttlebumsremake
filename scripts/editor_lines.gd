extends RefCounted


static func spline(points: PackedVector3Array, spacing := 1.0) -> PackedVector3Array:
	var result := PackedVector3Array()
	if points.is_empty():
		return result
	for i in range(points.size() - 1):
		var a := points[maxi(i - 1, 0)]
		var b := points[i]
		var c := points[i + 1]
		var d := points[mini(i + 2, points.size() - 1)]
		var count := maxi(1, ceili(Vector2(b.x, b.z).distance_to(Vector2(c.x, c.z)) / spacing))
		for j in count:
			var t := float(j) / count
			var t2 := t * t
			result.append((2.0 * b + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2
				+ (-a + 3.0 * b - 3.0 * c + d) * t2 * t) * 0.5)
	result.append(points[-1])
	return result


static func trail(terrain: Terrain, points: PackedVector3Array, depth: float, smooth_radius: int,
		max_grade: float) -> PackedVector3Array:
	var line := spline(points)
	for i in line.size():
		var p := line[i]
		p.x = clampf(p.x, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
		p.z = clampf(p.z, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
		p.y = terrain.get_height(p.x, p.z)
		line[i] = p
	# three box passes (close to a gaussian, so no corners at the window edges); about the same
	# overall reach as the old single +-smooth_radius box
	var hs := PackedFloat32Array()
	hs.resize(line.size())
	for i in line.size():
		hs[i] = line[i].y
	var r := maxi(1, roundi(smooth_radius * 0.75)) if smooth_radius > 0 else 0
	if r > 0:
		hs = _box(hs, r, 3)
	for i in line.size():
		hs[i] -= depth
	if max_grade > 0.0:
		# both ways, so a limit that engages going down meets one coming back up without a kink
		for _sweep in 2:
			for i in range(1, line.size()):
				var run := Vector2(line[i].x - line[i - 1].x, line[i].z - line[i - 1].z).length()
				hs[i] = clampf(hs[i], hs[i - 1] - run * max_grade, hs[i - 1] + run * max_grade)
			for i in range(line.size() - 2, -1, -1):
				var run := Vector2(line[i].x - line[i + 1].x, line[i].z - line[i + 1].z).length()
				hs[i] = clampf(hs[i], hs[i + 1] - run * max_grade, hs[i + 1] + run * max_grade)
		hs = _box(hs, 1, 2)          # round the corners where the limit engages
	for i in line.size():
		line[i].y = hs[i]
	return line


static func _box(a: PackedFloat32Array, r: int, passes: int) -> PackedFloat32Array:
	var cur := a
	for _p in passes:
		var nxt := PackedFloat32Array()
		nxt.resize(cur.size())
		for i in cur.size():
			var s := 0.0
			var c := 0
			for j in range(maxi(0, i - r), mini(cur.size(), i + r + 1)):
				s += cur[j]
				c += 1
			nxt[i] = s / c
		cur = nxt
	return cur


static func feature(terrain: Terrain, anchors: PackedVector3Array, jump: bool, rise: float,
		top: float, cut: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	if anchors.size() < 2:
		return anchors.duplicate()
	var start := anchors[0]
	var lip := anchors[1]
	var approach := Vector3(lip.x - start.x, 0.0, lip.z - start.z)
	if approach.length() < 3.0:
		return anchors.duplicate()
	lip.y += rise
	var direction := approach.normalized()
	var samples := maxi(4, ceili(approach.length()))
	for i in samples + 1:
		var t := float(i) / samples
		var p := start + approach * t
		p.y = lerpf(start.y, lip.y, t * t)
		result.append(p)
	if jump and anchors.size() >= 3:
		var landing := anchors[2]
		var gap := Vector3(landing.x - lip.x, 0.0, landing.z - lip.z)
		if gap.length() < 3.0:
			return result
		var landing_direction := gap.normalized()
		var steps := maxi(5, ceili(gap.length()))
		for i in range(1, steps + 1):
			var t := float(i) / steps
			var p := lip + gap * t
			var ground := terrain.get_height(p.x, p.z)
			p.y = lerpf(ground - cut, landing.y + rise * 0.50, smoothstep(0.72, 1.0, t))
			p.y = lerpf(lip.y, p.y, smoothstep(0.0, minf(0.38, (top + 1.0) / gap.length()), t))
			result.append(p)
		land_tail(terrain, result, landing_direction, clampf(gap.length() * 0.65, 4.0, 17.0))
	else:
		if top > 0.1:
			result.append(lip + direction * top)
		land_tail(terrain, result, direction, maxf(4.0, rise * 3.0))
	return result


static func land_tail(terrain: Terrain, line: PackedVector3Array, heading: Vector3, length: float) -> void:
	var start := line[-1]
	var steps := maxi(4, ceili(length))
	for i in range(1, steps + 1):
		var t := float(i) / steps
		var p := start + heading * length * t
		p.y = lerpf(start.y, terrain.get_height(p.x, p.z), smoothstep(0.0, 1.0, t))
		line.append(p)


static func grade_color(grade: float) -> Color:
	return Color("#55dbc2").lerp(Color("#f3c975"), smoothstep(0.06, 0.32, absf(grade))).lerp(
		Color("#ff745a"), smoothstep(0.32, 0.70, absf(grade)))
