extends RefCounted
## Builds the natural line the Badlands map starts with (after Download(16)): along a high clay spine
## over a fin-shaped lip, a broad crest, a cracked bowl, a pointed lip, a narrow tongue and the fluted
## shelves beside the rock tower, then down the old trail to the basin. Nothing is a built jump to look
## at: the spine itself is shaped. Only needed to change that line:
##   godot --path . -- --autotest <folder> --tour --build-start
## (with Terrain.default_style set to BADLANDS for autotest runs in main.gd).

## Height of the spine along the line: [metres from the start, height, half width of the rounded top,
## how far the top is rounded off (m lower at its edge)]
const SPINE := [[-8.0, 50.2, 5.0, 0.5], [0.0, 50.0, 5.0, 0.4], [5.0, 49.0, 4.0, 0.4], [16.0, 43.8, 3.5, 0.5], [26.0, 39.2, 4.0, 0.3], [33.0, 38.2, 4.5, 0.2], [39.0, 39.2, 4.0, 0.3],
	[44.0, 41.0, 3.6, 0.5], [47.0, 42.1, 3.4, 0.6], [48.6, 42.5, 3.3, 0.6],
	[51.0, 38.6, 3.0, 0.8], [54.0, 39.0, 4.0, 0.8], [56.5, 39.0, 4.5, 0.8], [63.0, 37.0, 5.0, 0.8], [70.0, 35.2, 6.0, 0.8],
	[78.0, 34.9, 7.0, 1.2], [86.0, 35.2, 7.0, 1.4], [94.0, 33.8, 6.5, 0.8], [102.0, 31.2, 6.5, 0.1], [108.0, 30.4, 6.5, -0.2], [114.0, 31.4, 5.0, 0.2],
	[119.0, 33.1, 3.4, 0.6], [122.0, 34.2, 3.2, 0.7], [123.6, 34.6, 3.0, 0.7],
	[126.0, 30.8, 3.0, 0.8], [129.0, 31.1, 4.5, 1.0], [131.5, 31.0, 4.5, 1.0], [138.0, 29.0, 4.0, 0.8], [145.0, 27.5, 3.4, 0.5], [152.0, 27.2, 3.2, 0.4], [156.0, 27.7, 3.0, 0.4], [158.4, 28.1, 2.8, 0.5],
	[161.0, 24.4, 2.5, 0.6], [164.0, 24.9, 4.0, 0.7], [166.5, 24.8, 4.5, 0.7], [176.0, 22.2, 4.5, 0.6], [190.0, 20.6, 4.0, 0.4], [215.0, 19.4, 3.5, 0.2], [245.0, 18.6, 3.0, 0.0], [262.0, 17.0, 3.0, 0.0]]
## The crisp edge at the top of each lip (0.25 m detail): [metres along, rise, angle, half-width of the flat top]
const LIPS := [[48.0, 1.3, 38.0, 3.4], [123.0, 1.3, 38.0, 3.0], [157.8, 0.9, 30.0, 2.8]]
## Lumps that shape the skyline: [along, to the right, radius along, radius across, height]
const LUMPS := [[42.0, 4.6, 8.0, 4.4, 1.7], [121.2, 4.2, 6.5, 4.0, 3.6], [90.0, -8.0, 7.0, 4.0, 1.8], [96.0, 9.0, 6.0, 4.0, 1.4], [60.0, -8.5, 5.0, 4.0, 1.6],
	[132.0, -7.0, 5.0, 4.0, 1.2], [172.0, -9.0, 7.0, 4.5, 3.6], [183.0, -10.0, 7.0, 5.0, 5.5], [194.0, -13.0, 8.0, 6.0, 5.0], [167.0, 7.0, 5.0, 3.0, 0.9]]
## Junipers: [along, to the right, size]
const BUSHES := [[49.0, 5.6, 1.0], [43.0, -6.5, 1.3], [58.0, -8.0, 0.9], [66.0, 9.0, 1.2], [74.0, -10.5, 1.5], [77.0, -12.0, 1.2], [88.0, -10.5, 1.4], [92.0, -11.5, 1.0], [99.0, 10.5, 0.7],
	[121.5, 4.6, 1.15], [112.0, 8.5, 0.9], [116.0, 9.5, 1.0], [125.0, 7.0, 0.8], [132.0, -8.5, 0.8], [154.5, -1.9, 0.45], [146.0, 7.0, 1.0], [152.0, 6.0, 0.8],
	[171.0, -8.0, 1.2], [174.0, -9.5, 1.6], [177.0, -7.5, 1.7], [179.0, -10.0, 1.9], [182.0, -8.0, 1.8], [184.0, -11.0, 1.6], [187.0, -9.0, 1.9], [190.0, -12.0, 1.7], [194.0, -10.0, 1.5],
	[181.0, 9.0, 1.4], [186.0, 8.0, 1.2], [168.0, 10.0, 0.9]]
const END := 258.0

static var T: Terrain
static var _ran := false
static var _path := PackedVector2Array()      # 0.5 m apart, from 8 m behind the start


## The middle of the old ridge trail, smoothed: the spine follows it.
static func path() -> PackedVector2Array:
	if _path.is_empty():
		var raw := T._trail.duplicate()
		for n in 700:
			var nxt := raw.duplicate()
			for k in range(1, raw.size() - 1):
				nxt[k] = (raw[k - 1] + raw[k] * 2.0 + raw[k + 1]) * 0.25
			raw = nxt
		var d := (raw[6] - raw[0]).normalized()
		_path.append(raw[0] - d * 8.0)
		var from := _path[0]
		var left := 0.5
		for q in raw:
			while from.distance_to(q) >= left:
				from = from.move_toward(q, left)
				_path.append(from)
				left = 0.5
			left -= from.distance_to(q)
			from = q
	return _path


static func at2(s: float, r := 0.0) -> Vector2:
	var p := path()
	var k := clampf((s + 8.0) * 2.0, 1.0, p.size() - 2.0)
	var i := int(k)
	var f := (p[i + 1] - p[i - 1]).normalized()
	return p[i].lerp(p[i + 1], k - i) + Vector2(-f.y, f.x) * r


static func at(s: float, r := 0.0) -> Vector3:
	var p := at2(s, r)
	return Vector3(p.x, T.get_height(p.x, p.y), p.y)


static func fwd(s: float) -> Vector3:
	var d := at2(s + 1.0) - at2(s - 1.0)
	return Vector3(d.x, 0, d.y).normalized()


## The ridden line, for the test rider and the pictures.
static func route() -> PackedVector3Array:
	var out := PackedVector3Array()
	var k := 0.0
	while k * 0.5 - 8.0 < 300.0 and k < path().size() - 2:
		out.append(at(k * 0.5 - 8.0))
		k += 1.0
	return out


static func _spine(s: float) -> Array:
	var k := 1
	while k < SPINE.size() - 2 and s > SPINE[k + 1][0]:
		k += 1
	var a: Array = SPINE[k]
	var b: Array = SPINE[k + 1]
	var f := clampf((s - a[0]) / (b[0] - a[0]), 0.0, 1.0)
	var out := []
	for c in [1, 2, 3]:
		# monotone slopes: the shape never swings past the numbers above
		var m0: float = _slope(k, c) * (b[0] - a[0])
		var m1: float = _slope(k + 1, c) * (b[0] - a[0])
		var f2 := f * f
		var f3 := f2 * f
		out.append((2.0 * f3 - 3.0 * f2 + 1.0) * a[c] + (f3 - 2.0 * f2 + f) * m0 + (3.0 * f2 - 2.0 * f3) * b[c] + (f3 - f2) * m1)
	return out


static func _slope(k: int, c: int) -> float:
	if k <= 0 or k >= SPINE.size() - 1:
		return 0.0
	var u: float = (SPINE[k][c] - SPINE[k - 1][c]) / (SPINE[k][0] - SPINE[k - 1][0])
	var v: float = (SPINE[k + 1][c] - SPINE[k][c]) / (SPINE[k + 1][0] - SPINE[k][0])
	return 0.0 if u * v <= 0.0 else 2.0 * u * v / (u + v)


static func run(m: Node) -> void:
	if _ran:
		return
	_ran = true
	T = m.terrain
	var old := T.singletrack_spawn()
	var p := path()
	var nz := FastNoiseLite.new()
	nz.seed = 1604
	nz.frequency = 0.11
	var todo := {}                            # cell -> [height, dirt]
	for j in range(1, Terrain.N - 1):
		for i in range(1, Terrain.N - 1):
			var q := Vector2(i - Terrain.HALF, j - Terrain.HALF)
			if q.x < -185.0 or q.x > -25.0 or q.y < -62.0 or q.y > 205.0:
				continue
			var best := 1e9
			var bk := 0
			for k in range(0, mini(p.size(), int((END + 8.0) * 2.0)), 3):
				var d := p[k].distance_squared_to(q)
				if d < best:
					best = d
					bk = k
			if best > 26.0 * 26.0:
				continue
			for k in range(maxi(bk - 2, 1), mini(bk + 3, p.size() - 1)):
				if p[k].distance_squared_to(q) < best:
					best = p[k].distance_squared_to(q)
					bk = k
			var f := (p[mini(bk + 1, p.size() - 1)] - p[maxi(bk - 1, 0)]).normalized()
			var s := bk * 0.5 - 8.0 + (q - p[bk]).dot(f)
			var r := (q - p[bk]).dot(Vector2(-f.y, f.x))
			var idx := j * Terrain.N + i
			var h0 := T.heights[idx]
			var sp := _spine(s)
			var top: float = sp[0]
			for l: Array in LUMPS:
				var d := Vector2((s - l[0]) / l[2], (r - l[1]) / l[3]).length()
				if d < 1.0:
					top += float(l[4]) * (1.0 - smoothstep(0.0, 1.0, d))
			var half: float = sp[1]
			var wide := half + (1.5 if half > 4.0 else 0.0) + nz.get_noise_2d(s * 0.6, signf(r) * 40.0) * 1.6
			for l: Array in LUMPS:                # (the top is wide enough to carry its lumps)
				if signf(l[1]) == signf(r) and absf(s - l[0]) < l[2]:
					wide = maxf(wide, lerpf(wide, absf(l[1]) + float(l[3]) * 0.6, 1.0 - smoothstep(0.3, 1.0, absf(s - l[0]) / l[2])))
			var a := absf(r)
			top -= float(sp[2]) * minf(a * a / (half * half), 2.0)
			var side := 3.5 + absf(top - h0) * 0.85
			var w := 1.0 - smoothstep(0.0, 1.0, (a - wide) / side)
			w *= 1.0 - smoothstep(END - 16.0, END, s)
			w *= smoothstep(-8.0, -4.0, s) if bk > 0 else 0.0
			if w <= 0.004:
				continue
			var h := lerpf(h0, top, w)
			# rain flutes running down the sides
			h += (nz.get_noise_2d(s * 2.2, r * 0.35) * 1.3) * w * (1.0 - w) * 4.0 * clampf(absf(top - h0) * 0.2, 0.2, 1.0)
			var paint := 0.9 * (1.0 - smoothstep(1.2, 3.0, a))
			todo[idx] = [h, maxf(minf(T.dirt[idx], paint), paint)]
	for idx: int in todo:
		T.set_cell(idx, todo[idx][0], todo[idx][1])
	var recs: Array = []
	for l: Array in LIPS:
		var c := TerrainJumps.snap_point(at(l[0]), true)
		c.y = T.get_height(c.x, c.z)
		recs.append(TerrainJumps.stamp(T, {"kind": "dirt", "role": "kicker", "point": c, "forward": fwd(l[0] - 2.0), "height": l[1], "angle": l[2],
			"width": l[3], "deck": 0.25, "fine": true, "side": 46.0}, 0.9))
	T.editor_data["jumps"] = recs
	var objs: Array = []
	for b: Array in BUSHES:
		objs.append({"kind": "prop", "type": 10, "point": at(b[0], b[1]), "size": b[2], "yaw": fmod(float(b[0]) * 1.7, TAU)})
	var deck := PackedVector3Array()             # the little platform on the right of the shelves
	for s: float in [176.0, 178.0, 180.0]:
		deck.append(at(177.0, 6.5) + Vector3.UP * 0.55 + fwd(177.0) * (s - 178.0))
	objs.append({"kind": "wood", "points": deck, "width": 2.6, "bank": 0.0, "point_banks": PackedFloat32Array([0.0, 0.0, 0.0]), "style": 0, "supports": true})
	T.editor_data["objects"] = objs
	var start := {"point": at(0.0), "heading": fwd(1.0), "speed": 0.0, "name": "Clay spine"}
	T.editor_data["home"] = start
	T.editor_data["bare"] = true              # no marker posts, ropes or logs from the old trail
	T.editor_data["spawns"] = [start.duplicate(), {"point": Vector3(old.origin.x, T.get_height(old.origin.x, old.origin.z), old.origin.z), "heading": -old.basis.z, "speed": 0.0, "name": "Old singletrack"}]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/maps"))
	var ok := T.save_edits(ProjectSettings.globalize_path(Terrain.BADLANDS_START))
	print("badlands line: saved %s, %d cells, %d things" % [ok, T._modified.size(), objs.size()])
	m.get_tree().quit()
