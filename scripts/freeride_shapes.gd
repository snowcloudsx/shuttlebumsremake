class_name FreerideShapes
extends RefCounted
## Workshop freeride features (videos 16 / 17): spines, chutes, drops and benches written into
## the heightmap along a clicked line. Like TerrainJumps they become plain ground afterwards, so
## every brush keeps working on them. (Hips are dirt kicker + landing pairs: TerrainJumps.)
##
## An item: {shape, points (clicked, PackedVector3Array), height, top, width, depth, side (deg)}.
## Each shape is a centreline height c(u) plus a cross-section: flat across `hw`, then a side
## slope with a rounded shoulder. Spine / drop only add ground, chute only takes it away, bench
## does both (cut into the hill above, fill below).

enum Shape { SPINE, CHUTE, DROP, BENCH, HIP }
const NAMES := ["Spine", "Chute", "Drop", "Bench", "Hip"]
const STEP := 0.5                 # centreline sample spacing (m)
const SHOULDER := 0.8             # m: rounded top edge of the side slopes
const FACE := 72.0                # deg: front face of a drop
const Lines := preload("res://scripts/editor_lines.gd")


static func _mode(shape: int) -> int:
	# 1 = add only, -1 = take away only, 0 = both
	match shape:
		Shape.CHUTE: return -1
		Shape.BENCH: return 0
	return 1


static func half_width(item: Dictionary) -> float:
	if int(item["shape"]) == Shape.SPINE:
		return float(item["top"]) * 0.5
	return float(item["width"]) * 0.5


## Centreline samples with y = the shape's centre height (the ridden line over the feature).
static func centre(terrain: Terrain, item: Dictionary) -> PackedVector3Array:
	var pts: PackedVector3Array = item["points"]
	if pts.size() < 2:
		return PackedVector3Array()
	var shape := int(item["shape"])
	var line := PackedVector3Array()
	var edge_u := 0.0
	if shape == Shape.DROP:
		var a := Vector3(pts[0].x, 0, pts[0].z)
		var b := Vector3(pts[1].x, 0, pts[1].z)
		edge_u = a.distance_to(b)
		var dir := (b - a) / maxf(edge_u, 0.01)
		var face_len := (float(item["height"]) + 3.0) / tan(deg_to_rad(FACE)) + 1.0
		var n := int(ceil((edge_u + face_len) / STEP))
		for i in n + 1:
			line.append(a + dir * minf(i * STEP, edge_u + face_len))
	else:
		line = Lines.spline(pts, STEP)
	var n := line.size()
	if n < 2:
		return PackedVector3Array()
	var us := PackedFloat32Array()
	us.resize(n)
	var g := PackedFloat32Array()
	g.resize(n)
	for i in n:
		g[i] = terrain.get_height(line[i].x, line[i].z)
		if i > 0:
			us[i] = us[i - 1] + Vector2(line[i].x - line[i - 1].x, line[i].z - line[i - 1].z).length()
	# the ground smoothed along the line (~3 m) so the crest / floor doesn't copy every bump
	var gs := _smooth(g, 6, 2)
	var total := us[n - 1]
	var h := float(item.get("height", 0.0))
	var depth := float(item.get("depth", 0.0))
	var out := PackedVector3Array()
	out.resize(n)
	for i in n:
		var u := us[i]
		var c := gs[i]
		match shape:
			Shape.SPINE:
				var ramp_in := maxf(2.0, h / tan(deg_to_rad(28.0)))
				var ramp_out := maxf(1.5, h / tan(deg_to_rad(45.0)))
				c += h * smoothstep(0.0, ramp_in, u) * smoothstep(0.0, ramp_out, total - u)
			Shape.CHUTE:
				var ramp := maxf(2.0, depth * 2.5)
				c -= depth * smoothstep(0.0, ramp, u) * smoothstep(0.0, ramp, total - u)
			Shape.DROP:
				var deck := _at(gs, us, edge_u) + h
				if u <= edge_u:
					var ramp := minf(edge_u * 0.7, maxf(2.0, h / tan(deg_to_rad(25.0))))
					c = lerpf(gs[i], deck, smoothstep(0.0, ramp, u))
				else:
					c = deck - (u - edge_u) * tan(deg_to_rad(FACE))
		out[i] = Vector3(line[i].x, c, line[i].z)
	return out


const TOE := 0.7                  # m: how wide the rounded foot / top of a side slope is


## Smooth max / min (polynomial): exactly max / min once a and b are `k` apart, rounded between.
static func _smax(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (a - b) / k, 0.0, 1.0)
	return lerpf(b, a, h) + k * h * (1.0 - h) * 0.5


static func _smin(a: float, b: float, k: float) -> float:
	var h := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(b, a, h) - k * h * (1.0 - h) * 0.5


static func _at(a: PackedFloat32Array, us: PackedFloat32Array, u: float) -> float:
	for i in range(1, us.size()):
		if us[i] >= u:
			var t := (u - us[i - 1]) / maxf(us[i] - us[i - 1], 0.001)
			return lerpf(a[i - 1], a[i], clampf(t, 0.0, 1.0))
	return a[a.size() - 1]


static func _smooth(a: PackedFloat32Array, r: int, passes: int) -> PackedFloat32Array:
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


## The new ground: {"idx": PackedInt32Array, "h": heights, "w": paint weight} for every
## cell the feature changes.
static func compute(terrain: Terrain, item: Dictionary) -> Dictionary:
	var line := centre(terrain, item)
	var idxs := PackedInt32Array()
	var hs := PackedFloat32Array()
	var ws := PackedFloat32Array()
	if line.size() < 2:
		return {"idx": idxs, "h": hs, "w": ws}
	var shape := int(item["shape"])
	var mode := _mode(shape)
	var hw := half_width(item)
	var tan_s := tan(deg_to_rad(clampf(float(item["side"]), 15.0, 85.0)))
	var extra := 6.0
	match shape:
		Shape.SPINE, Shape.DROP: extra = float(item["height"]) + 4.0
		Shape.CHUTE: extra = float(item["depth"]) + 4.0
	var reach := minf(hw + extra / tan_s + 1.5, hw + 25.0)
	var n := Terrain.N
	var best := {}          # idx -> Vector2(lateral distance, centre height)
	for k in line.size() - 1:
		var a := Vector2(line[k].x, line[k].z)
		var b := Vector2(line[k + 1].x, line[k + 1].z)
		var ab := b - a
		var len2 := maxf(ab.length_squared(), 0.0001)
		var i0 := maxi(int(floor(minf(a.x, b.x) - reach + Terrain.HALF)), 1)
		var i1 := mini(int(ceil(maxf(a.x, b.x) + reach + Terrain.HALF)), n - 2)
		var j0 := maxi(int(floor(minf(a.y, b.y) - reach + Terrain.HALF)), 1)
		var j1 := mini(int(ceil(maxf(a.y, b.y) + reach + Terrain.HALF)), n - 2)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var p := Vector2(i - Terrain.HALF, j - Terrain.HALF)
				var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
				var l := p.distance_to(a + ab * t)
				if l > reach:
					continue
				var idx := j * n + i
				var prev: Variant = best.get(idx)
				if prev == null or l < (prev as Vector2).x:
					best[idx] = Vector2(l, lerpf(line[k].y, line[k + 1].y, t))
	for idx: int in best:
		var v: Vector2 = best[idx]
		var d := v.x - hw
		var f := 0.0
		if d > 0.0:
			f = tan_s * (d * d / (2.0 * SHOULDER) if d < SHOULDER else d - SHOULDER * 0.5)
		var ground: float = terrain.heights[idx]
		var nh := ground
		# the side slope meets the ground with a rounded toe (a plain max / min folds it sharply)
		match mode:
			1: nh = _smax(ground, v.y - f, TOE)
			-1: nh = _smin(ground, v.y + f, TOE)
			_: nh = _smin(_smax(ground, v.y - f, TOE), v.y + f, TOE)
		var w := 1.0 - smoothstep(hw * 0.7, hw + 0.8, v.x)
		if absf(nh - ground) < 0.005 and w <= 0.0:
			continue
		idxs.append(idx)
		hs.append(nh)
		ws.append(w)
	return {"idx": idxs, "h": hs, "w": ws}


## Writes the feature into the terrain through Terrain.set_cell (undo / save / co-edit see it).
static func apply(terrain: Terrain, item: Dictionary, surface: float) -> int:
	var r := compute(terrain, item)
	var idxs: PackedInt32Array = r["idx"]
	var hs: PackedFloat32Array = r["h"]
	var ws: PackedFloat32Array = r["w"]
	for k in idxs.size():
		var idx := idxs[k]
		var paint: float = terrain.dirt[idx]
		if surface >= 0.0:
			paint = lerpf(paint, surface, clampf(ws[k], 0.0, 1.0))
		terrain.set_cell(idx, hs[k], paint)
	return idxs.size()


## See-through preview of the new ground on the 1 m grid, lifted a few cm.
static func preview_mesh(terrain: Terrain, item: Dictionary) -> ArrayMesh:
	var r := compute(terrain, item)
	var idxs: PackedInt32Array = r["idx"]
	var hs: PackedFloat32Array = r["h"]
	var n := Terrain.N
	var newh := {}
	var quads := {}
	for k in idxs.size():
		var idx := idxs[k]
		if absf(hs[k] - terrain.heights[idx]) < 0.03:
			continue
		newh[idx] = hs[k]
		var i := idx % n
		var j := idx / n
		for dj in [-1, 0]:
			for di in [-1, 0]:
				if i + di >= 0 and j + dj >= 0 and i + di < n - 1 and j + dj < n - 1:
					quads[(j + dj) * n + i + di] = true
	if quads.is_empty():
		return null
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var vert := func(idx: int) -> Vector3:
		var y: float = newh.get(idx, terrain.heights[idx])
		return Vector3(idx % n - Terrain.HALF, y + 0.04, idx / n - Terrain.HALF)
	for q: int in quads:
		var a: Vector3 = vert.call(q)
		var b: Vector3 = vert.call(q + 1)
		var c: Vector3 = vert.call(q + n + 1)
		var d: Vector3 = vert.call(q + n)
		for v: Vector3 in [a, b, c, a, c, d]:     # same winding as TerrainJumps._mesh
			st.add_vertex(v)
	st.generate_normals()
	return st.commit()
