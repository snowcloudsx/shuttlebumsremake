extends RefCounted
## Builds the jump line the Forest map starts with (after foresttrailupdate) with the Workshop's own
## jump shapes, and writes it to Terrain.FOREST_START. Only needed to change that line:
##   godot --path . -- --autotest <folder> --tour --build-start
## (with Terrain.default_style set to FOREST for autotest runs in main.gd).

const Lines := preload("res://scripts/editor_lines.gd")
const AT := Vector2(90, 70)               # the first lip, on the ridge above the lake
## The line: [to the right, ahead, height of the bed], in metres from the first lip. In under the
## bank from the right, jump 1, down and left to jump 2, off it to the right into the clearing, left
## to jump 3, through the hollow and left again up to jump 4.
const ROUTE := [[31.0, -82.0, 37.5], [25.0, -67.0, 33.5], [17.5, -52.0, 29.6], [10.0, -37.0, 27.8], [4.8, -24.0, 27.2], [1.4, -14.0, 27.2], [0.2, -7.0, 27.8],
	[0.0, 0.0, 29.0], [-0.2, 5.0, 29.0], [0.2, 10.0, 28.2], [0.5, 15.0, 27.3], [0.2, 20.0, 26.9], [-1.2, 25.0, 27.1], [-3.2, 29.5, 28.0],
	[-4.8, 34.0, 28.6], [-5.8, 39.0, 28.4], [-4.8, 44.0, 27.2], [-1.6, 50.0, 26.0], [2.8, 55.0, 25.5], [6.0, 59.5, 25.2], [6.9, 64.0, 25.2],
	[6.0, 69.5, 25.6], [6.2, 74.0, 24.9], [8.6, 79.0, 22.9], [12.6, 84.5, 21.8], [15.6, 90.0, 21.6], [15.9, 94.5, 21.8],
	[14.8, 99.5, 22.2], [13.8, 104.5, 22.0], [13.2, 110.0, 20.2], [14.6, 117.0, 19.5], [19.0, 124.0, 19.2],
	# (Dec 17, after the clips) on along the ridge over a granite rollover, then down off a granite drop into the hollow
	[22.5, 129.0, 19.5], [25.0, 134.0, 19.5], [25.5, 140.0, 19.6], [24.0, 145.0, 19.3], [19.5, 149.0, 17.4], [14.5, 151.0, 15.2],
	[9.0, 152.5, 14.4], [4.0, 153.5, 14.8]]
## Jumps: [point of ROUTE the lip stands on, rise, lip angle, width, gap, landing width, landing turned right (degrees)];
## gap 0 = no built landing, you drop into the hollow
const LIPS := [[7, 2.2, 46.0, 3.0, 5.0, 3.6, 2.0], [14, 2.2, 46.0, 2.3, 4.8, 3.2, 24.0], [21, 1.7, 45.0, 1.9, 0.0, 0.0, 0.0], [27, 2.2, 47.0, 2.3, 4.8, 3.0, 0.0]]
const WIDTH := 2.4
const SIDE := 52.0
## Where the dirt opens out: [from, to (points of ROUTE), width]
const WIDE := [[4, 6, 5.0], [10, 12, 4.6], [16, 20, 7.0], [23, 26, 6.0]]
## Banks and mounds: [to the right, ahead, half size across, half size along, height, ridden dirt on it (0..1)]
const LUMPS := [[9.5, -4.0, 5.5, 9.0, 2.6, 0.0], [-11.0, 21.0, 4.5, 6.0, 2.8, 0.0], [-12.5, 48.0, 5.5, 8.0, 2.4, 0.0], [13.0, 61.0, 4.0, 8.0, 1.9, 0.0], [10.2, 64.5, 2.2, 3.2, 1.1, 1.0],
	[20.5, 86.0, 5.0, 9.0, 2.2, 0.0], [5.5, 86.0, 4.0, 7.0, 1.2, 0.0], [21.0, 104.0, 4.5, 5.0, 2.8, 0.0]]
## Things beside it: [type, to the right, ahead, turned (degrees), size]
const THINGS := [[4, 5.6, 9.0, 25.0, 1.0], [5, 4.8, 3.0, 0.0, 1.0], [5, 1.9, 26.5, -22.0, 1.0], [5, -0.9, 35.5, -14.0, 1.0], [7, 11.0, 24.0, 70.0, 0.5],
	[8, -8.8, 36.5, 0.0, 0.35], [8, -2.6, 37.4, 40.0, 0.3], [6, 0.2, 75.5, 0.0, 1.5], [7, 2.2, 81.0, 60.0, 0.9], [9, 2.6, 66.0, 0.0, 1.0], [9, -0.6, 73.5, 0.0, 1.1], [9, -2.4, 79.5, 0.0, 0.95],
	[5, 19.0, 97.0, 10.0, 1.0], [8, 20.0, 102.5, 0.0, 0.9], [8, 22.5, 105.0, 70.0, 1.1],
	[11, 24.6, 135.5, 15.0, 1.0], [12, 20.2, 148.4, -60.0, 1.0]]
## Single clumps of little pines: [to the right, ahead] (weeds and grass grow along the whole line)
const SAPLINGS := [[-4.6, -11.0], [-6.5, -4.0], [4.2, -5.0], [9.0, 15.0], [5.0, 20.5], [-6.0, 27.0], [-9.0, 33.0], [-9.5, 41.0], [1.2, 43.0], [0.0, 60.5], [2.0, 70.5], [9.5, 70.0], [10.5, 93.0], [19.5, 92.0]]

static var T: Terrain
static var _ran := false


static func flat(r: float, s: float) -> Vector2:
	return AT + Vector2(-r, s)                # the line runs along +z, so right is -x


static func at(r: float, s: float) -> Vector3:
	var p := flat(r, s)
	return Vector3(p.x, T.get_height(p.x, p.y), p.y)


static func _part(from: int, to: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k in range(from, to + 1):
		var p := flat(ROUTE[k][0], ROUTE[k][1])
		out.append(Vector3(p.x, ROUTE[k][2], p.y))
	return Lines.spline(out, 0.5)


static func route() -> PackedVector3Array:
	return _part(0, ROUTE.size() - 1)


static func _lump(l: Array) -> void:
	var c := flat(l[0], l[1])
	for j in range(floori(c.y - l[3]), ceili(c.y + l[3]) + 1):
		for i in range(floori(c.x - l[2]), ceili(c.x + l[2]) + 1):
			var q := Vector2((i - c.x) / l[2], (j - c.y) / l[3]).length()
			if q >= 1.0:
				continue
			var idx := (j + Terrain.N / 2) * Terrain.N + i + Terrain.N / 2
			var w := 1.0 - smoothstep(0.1, 1.0, q)
			if l[5] <= 0.0:                   # grass banks stay off the ridden dirt
				w *= 1.0 - smoothstep(0.03, 0.5, minf(T.dirt[idx], 1.0))
			if w > 0.01:
				T.set_cell(idx, T.heights[idx] + float(l[4]) * w, maxf(T.dirt[idx], float(l[5]) * 2.0 * smoothstep(0.2, 0.5, w)))


## Dirt out to `width` beside part of the line, level with it, easing into the ground.
static func _widen(part: PackedVector3Array, width: float) -> void:
	var todo := {}
	for k in range(1, part.size() - 1):
		var taper := smoothstep(0.0, 8.0, minf(k, part.size() - 1 - k))
		var c := part[k]
		var n := ceili(width * 0.5 + 3.0)
		for j in range(roundi(c.z) - n, roundi(c.z) + n + 1):
			for i in range(roundi(c.x) - n, roundi(c.x) + n + 1):
				var d := Vector2(i - c.x, j - c.z).length()
				var idx := (j + Terrain.N / 2) * Terrain.N + i + Terrain.N / 2
				if not todo.has(idx) or d < todo[idx][0]:
					todo[idx] = [d, c.y, taper]
	for idx: int in todo:
		var e: Array = todo[idx]
		var half := width * 0.5 * float(e[2])
		var w := 1.0 - smoothstep(half, half + 2.6, e[0])
		if w > 0.01:
			T.set_cell(idx, lerpf(T.heights[idx], e[1], w), maxf(T.dirt[idx], 2.0 * (1.0 - smoothstep(half - 0.4, half + 0.9, e[0]))))


static func run(m: Node) -> void:
	if _ran:
		return
	_ran = true
	T = m.terrain
	var old := T.singletrack_spawn()
	var line := route()
	var bed := BuildMode._even_heights(line, 2.5)
	for w: Array in WIDE:
		_widen(_part(w[0], w[1]), w[2])
	T.build_corridor(bed, WIDTH + 1.0, 2.0, 0.0)
	T.polish_line(bed, WIDTH + 1.0, 1.0, [], WIDTH + 1.0)
	for l: Array in LUMPS:
		_lump(l)
	var recs: Array = []
	for l: Array in LIPS:
		var here := flat(ROUTE[l[0]][0], ROUTE[l[0]][1])
		var k := 0
		for q in line.size():
			if Vector2(line[q].x, line[q].z).distance_squared_to(here) < Vector2(line[k].x, line[k].z).distance_squared_to(here):
				k = q
		var f := line[k] - line[k - 6]
		f.y = 0.0
		f = f.normalized()
		var items := [{"role": "kicker", "point": line[k], "forward": f, "height": l[1], "angle": l[2], "width": l[3], "deck": 0.35}]
		if l[4] > 0.0:
			items.append({"role": "landing", "point": line[k] + f * l[4], "forward": f.rotated(Vector3.UP, -deg_to_rad(l[6])), "height": l[1] * 0.9,
				"angle": clampf(l[2] - 14.0, 24.0, 40.0), "width": l[5], "deck": 1.2})
		for item: Dictionary in items:
			item.merge({"kind": "dirt", "fine": true, "side": SIDE})
			item["point"] = TerrainJumps.snap_point(item["point"], true)
			item["point"].y = T.get_height(item["point"].x, item["point"].z)
			recs.append(TerrainJumps.stamp(T, item, 2.0))
	T.editor_data["jumps"] = recs
	var objs: Array = []
	for o: Array in THINGS:
		objs.append({"kind": "prop", "type": o[0], "point": at(o[1], o[2]), "size": o[4], "yaw": -deg_to_rad(o[3])})
	T.editor_data["objects"] = objs
	var plots := {}
	var nz := FastNoiseLite.new()
	nz.seed = 77
	nz.frequency = 0.09
	for q in range(0, line.size(), 4):
		if line[q].z < AT.y - 22.0 or line[q].z > AT.y + 112.0:
			continue
		for a in range(-6, 7):
			for b in range(-6, 7):
				var c := Vector2(line[q].x + a * 2.0, line[q].z + b * 2.0)
				if Vector2(a, b).length() > 6.0:
					continue
				var v := nz.get_noise_2d(c.x, c.y)
				plots[ForestCover.plot_at(c.x, c.y)] = ForestCover.Grow.GRASS if v < -0.05 else (ForestCover.Grow.MIXED if v < 0.3 else ForestCover.Grow.BUSHES)
	for g: Array in SAPLINGS:
		var c := flat(g[0], g[1])
		plots[ForestCover.plot_at(c.x, c.y)] = ForestCover.Grow.SAPLINGS
	T.editor_data[ForestCover.KEY] = plots
	(m.build as BuildMode)._flush_geometry()
	var h := line[14] - line[4]
	h.y = 0.0
	var start := {"point": Vector3(line[4].x, T.get_height(line[4].x, line[4].z), line[4].z), "heading": h.normalized(), "speed": 0.0, "name": "Jump line"}
	T.editor_data["home"] = start
	T.editor_data["spawns"] = [start.duplicate(),
		{"point": old.origin, "heading": -old.basis.z, "speed": 0.0, "name": "Old singletrack"}]
	var gone := _clear_trees(m)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://assets/maps"))
	var ok := T.save_edits(ProjectSettings.globalize_path(Terrain.FOREST_START))
	print("forest line: saved %s, %d cells, %d lips and landings, %d things, %d trees cleared" % [ok, T._modified.size(), recs.size(), objs.size(), gone])
	m.get_tree().quit()


## Trees and shrubs that would stand on the line.
static func _clear_trees(m: Node) -> int:
	var line := route()
	var gone: Array = T.editor_data.get(SceneryPick.KEY, [])
	var sc: MapScenery = m.find_children("MapScenery", "", true, false)[0]
	for key: Vector2i in sc._chunks:
		for it: Dictionary in sc._chunks[key]["items"]:
			var p: Vector2 = it["p"]
			var near := 1e9
			for q in line:
				near = minf(near, Vector2(q.x, q.z).distance_squared_to(p))
			if near < (42.0 if it["kind"] in MapScenery.TREES else 4.0) and not gone.has(it["id"]):
				gone.append(it["id"])
	T.editor_data[SceneryPick.KEY] = gone
	return gone.size()
