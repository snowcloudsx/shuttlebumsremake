extends Node3D
## Workshop "Blocks" tool: rough a shape out of 1 m block columns, one per terrain grid point,
## stacked in small steps (down to 5 cm), then "Smooth into ground" turns them into real terrain:
## the steps are filled along their edges into a straight slope, never cut below a block.
##
## A column is {base: ground height when it was started, h: metres of blocks on it}; the data
## lives in terrain.editor_data["blocks"] (BuildMode stores it), so blocks survive saving and
## leaving the editor, and undo / redo / co-editing see them like any other editor data.

const N := Terrain.N
const HALF := Terrain.HALF
const MAX_BOXES := 24000

var terrain: Terrain
var cols := {}                      # grid index -> Vector2(base, h)
var step := 0.25                    # block height (for drawing the layers)
var _mm := MultiMeshInstance3D.new()
var _hl_im := ImmediateMesh.new()
var _hl: MeshInstance3D
var _dirty := true


func _ready() -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.72)
	mat.emission_enabled = true
	mat.emission = Color(0.35, 0.16, 0.04)
	mat.roughness = 0.9
	box.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = box
	_mm.multimesh = mm
	_mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mm)
	_hl = MeshInstance3D.new()
	_hl.mesh = _hl_im
	var line := StandardMaterial3D.new()
	line.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line.vertex_color_use_as_albedo = true
	line.no_depth_test = true
	line.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_hl.material_override = line
	_hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_hl)


# ------------------------------------------------------------------ data

func load_data(d: Variant) -> void:
	cols.clear()
	if d is Dictionary:
		var idx: PackedInt32Array = d.get("idx", PackedInt32Array())
		var base: PackedFloat32Array = d.get("base", PackedFloat32Array())
		var h: PackedFloat32Array = d.get("h", PackedFloat32Array())
		for k in mini(idx.size(), mini(base.size(), h.size())):
			if h[k] > 0.001:
				cols[idx[k]] = Vector2(base[k], h[k])
	_dirty = true


## {} when there are no blocks (BuildMode then erases the key).
func to_data() -> Dictionary:
	if cols.is_empty():
		return {}
	var idx := PackedInt32Array()
	var base := PackedFloat32Array()
	var h := PackedFloat32Array()
	for k: int in cols:
		idx.append(k)
		base.append(cols[k].x)
		h.append(cols[k].y)
	return {"idx": idx, "base": base, "h": h}


func is_empty() -> bool:
	return cols.is_empty()


func clear() -> void:
	cols.clear()
	_dirty = true


static func index_at(p: Vector3) -> int:
	var i := clampi(roundi(p.x + HALF), 1, N - 2)
	var j := clampi(roundi(p.z + HALF), 1, N - 2)
	return j * N + i


static func center_of(index: int) -> Vector2:
	return Vector2(index % N - HALF, index / N - HALF)


func ground(index: int) -> float:
	return cols[index].x if cols.has(index) else terrain.heights[index]


func top(index: int) -> float:
	return ground(index) + (cols[index].y if cols.has(index) else 0.0)


func height_of(index: int) -> float:
	return cols[index].y if cols.has(index) else 0.0


## Sets a column's top to `level` (blocks never go below the ground they stand on).
func set_top(index: int, level: float) -> void:
	var base := ground(index)
	var h := snappedf(maxf(level - base, 0.0), 0.001)
	if h <= 0.001:
		cols.erase(index)
	else:
		cols[index] = Vector2(base, h)
	_dirty = true


## The columns a brush of size n (1..3) covers round the target column.
static func brush(index: int, n: int) -> Array[int]:
	var out: Array[int] = []
	var i0 := index % N - (n - 1) / 2
	var j0 := index / N - (n - 1) / 2
	for dj in n:
		for di in n:
			var i := clampi(i0 + di, 1, N - 2)
			var j := clampi(j0 + dj, 1, N - 2)
			if not out.has(j * N + i):
				out.append(j * N + i)
	return out


# ------------------------------------------------------------------ picking

## What the pointer is on: {index, level, face} where `index` is the column a click works on and
## `level` the height of the block face pointed at. A side face of a stack targets the column
## next to it (it gets built up to that layer, like placing a block against a wall).
func pick(from: Vector3, dir: Vector3, ground_hit: Variant) -> Dictionary:
	var best := INF
	var out := {}
	for k: int in cols:
		var c := center_of(k)
		var v: Vector2 = cols[k]
		var lo := Vector3(c.x - 0.5, v.x - 0.3, c.y - 0.5)
		var hi := Vector3(c.x + 0.5, v.x + v.y, c.y + 0.5)
		var hit := _ray_box(from, dir, lo, hi)
		if hit.is_empty() or hit.t >= best:
			continue
		best = hit.t
		var n: Vector3 = hit.normal
		if n.y > 0.5:
			out = {"index": k, "level": v.x + v.y, "face": "top", "point": from + dir * hit.t}
		elif absf(n.y) < 0.5:
			var p: Vector3 = from + dir * hit.t
			var next := index_at(Vector3(c.x + n.x, 0.0, c.y + n.z))
			# the layer the pointer is on, rounded up to a whole block of that stack
			var layer := v.x + ceilf(maxf(p.y - v.x, 0.001) / step) * step
			out = {"index": next, "level": minf(layer, v.x + v.y), "face": "side", "point": p}
	if ground_hit != null:
		var g: Vector3 = ground_hit
		if from.distance_to(g) < best:
			var k := index_at(g)
			out = {"index": k, "level": top(k), "face": "ground", "point": g}
	return out


static func _ray_box(o: Vector3, d: Vector3, lo: Vector3, hi: Vector3) -> Dictionary:
	var t0 := -INF
	var t1 := INF
	var normal := Vector3.ZERO
	for a in 3:
		if absf(d[a]) < 1e-8:
			if o[a] < lo[a] or o[a] > hi[a]:
				return {}
			continue
		var ta := (lo[a] - o[a]) / d[a]
		var tb := (hi[a] - o[a]) / d[a]
		var n := Vector3.ZERO
		n[a] = -signf(d[a])
		if ta > tb:
			var s := ta
			ta = tb
			tb = s
		if ta > t0:
			t0 = ta
			normal = n
		t1 = minf(t1, tb)
		if t0 > t1:
			return {}
	if t1 < 0.0 or t0 < 0.0:
		return {}
	return {"t": t0, "normal": normal}


# ------------------------------------------------------------------ smoothing into the ground

## Writes the blocks into the terrain, following them closely: nothing is ever cut below a block.
## 1. Hypotenuse fill: every point is raised half-way to its highest neighbour, so a staircase
##    becomes the straight slope along its step edges (the notches filled in), the toe ramps in
##    and the sides get a shoulder. A flat top stays exactly where it was built.
## 2. Smoothing (metres, optional): fill-only blur passes - a point only ever goes UP toward the
##    blur, so curves get rounder and the edges blend wider, but no block is lowered.
## surface < 0 keeps the ground's paint. Call inside an edit. Returns the points changed.
func bake(smoothing: float, surface: float) -> int:
	if cols.is_empty():
		return 0
	var i_min := N
	var i_max := 0
	var j_min := N
	var j_max := 0
	for k: int in cols:
		i_min = mini(i_min, k % N)
		i_max = maxi(i_max, k % N)
		j_min = mini(j_min, k / N)
		j_max = maxi(j_max, k / N)
	var passes := 0 if smoothing <= 0.01 else maxi(1, ceili(smoothing * smoothing * 0.5))
	var grow := ceili(smoothing) + 2
	i_min = maxi(i_min - grow, 1)
	j_min = maxi(j_min - grow, 1)
	i_max = mini(i_max + grow, N - 2)
	j_max = mini(j_max + grow, N - 2)
	var w := i_max - i_min + 1
	var hgt := j_max - j_min + 1
	# heights the blocks add above the ground (so a hillside's own slope isn't taken for a step)
	var top_h := PackedFloat32Array()
	top_h.resize(w * hgt)
	var ground_h := PackedFloat32Array()
	ground_h.resize(w * hgt)
	for y in hgt:
		for x in w:
			var k := (j_min + y) * N + (i_min + x)
			ground_h[y * w + x] = terrain.heights[k]
	for k: int in cols:
		var c := (k / N - j_min) * w + (k % N - i_min)
		var v: Vector2 = cols[k]
		top_h[c] = maxf(v.x + v.y - terrain.heights[k], 0.0)
	# 1. half-way to the highest of the four neighbours (the step edges' straight line)
	var fill := top_h.duplicate()
	for y in range(1, hgt - 1):
		for x in range(1, w - 1):
			var c := y * w + x
			var up := maxf(maxf(top_h[c - 1], top_h[c + 1]), maxf(top_h[c - w], top_h[c + w]))
			if up > top_h[c]:
				fill[c] = (top_h[c] + up) * 0.5
	# 2. fill-only smoothing
	for _p in passes:
		var src := fill.duplicate()
		for y in range(1, hgt - 1):
			for x in range(1, w - 1):
				var c := y * w + x
				var avg := (src[c] * 4.0 + (src[c - 1] + src[c + 1] + src[c - w] + src[c + w]) * 2.0
					+ src[c - w - 1] + src[c - w + 1] + src[c + w - 1] + src[c + w + 1]) / 16.0
				fill[c] = maxf(src[c], avg)
	# 3. with rounding on, one last gentle pass also softens the convex edges (tops of the tiers,
	# the outer rim), never taking more than 30% off a column, so the shape still reads
	if passes > 0:
		for _p in 2:
			var src2 := fill.duplicate()
			for y in range(1, hgt - 1):
				for x in range(1, w - 1):
					var c := y * w + x
					var avg := (src2[c] * 4.0 + (src2[c - 1] + src2[c + 1] + src2[c - w] + src2[c + w]) * 2.0
						+ src2[c - w - 1] + src2[c - w + 1] + src2[c + w - 1] + src2[c + w + 1]) / 16.0
					fill[c] = maxf(avg, src2[c] * 0.7)
	var written := 0
	for y in hgt:
		for x in w:
			var c := y * w + x
			var add := fill[c]
			if add < 0.002:
				continue
			var k := (j_min + y) * N + (i_min + x)
			var d := terrain.dirt[k]
			if surface >= 0.0:
				# paint what was built (fading out where it only just rises)
				d = lerpf(d, surface, clampf(add / 0.15, 0.0, 1.0))
			terrain.set_cell(k, ground_h[c] + add, d)
			written += 1
	cols.clear()
	_dirty = true
	return written


# ------------------------------------------------------------------ drawing

func _process(_delta: float) -> void:
	if _dirty:
		_dirty = false
		_rebuild_boxes()


func _rebuild_boxes() -> void:
	var xforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	var s := maxf(step, 0.05)
	for k: int in cols:
		var c := center_of(k)
		var v: Vector2 = cols[k]
		var n := ceili(v.y / s - 0.001)
		# columns sit on sloped ground: the first box reaches down to the low corner
		var skirt := 0.3
		for b in n:
			if xforms.size() >= MAX_BOXES:
				break
			var y0 := v.x + b * s - (skirt if b == 0 else 0.0)
			var y1 := minf(v.x + (b + 1) * s, v.x + v.y)
			var size := Vector3(0.96, maxf(y1 - y0 - 0.02, 0.01), 0.96)
			xforms.append(Transform3D(Basis.from_scale(size), Vector3(c.x, (y0 + y1) * 0.5, c.y)))
			var odd := (k % N + k / N + b) % 2 == 1
			var col := Color("#f08a3c") if not odd else Color("#d9732a")
			if b == n - 1:
				col = col.lightened(0.25)
			colors.append(col)
	var mm := _mm.multimesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		mm.set_instance_color(i, colors[i])


## Outlines where the next click goes (white: add, red: remove).
func show_target(target: Dictionary, n: int, add_h: float, removing: bool) -> void:
	_hl_im.clear_surfaces()
	if target.is_empty():
		return
	var color := Color("#ff6b5e") if removing else Color(1, 1, 1, 0.95)
	_hl_im.surface_begin(Mesh.PRIMITIVE_LINES)
	for k in brush(target.index, n):
		var c := center_of(k)
		var y0 := top(k)
		if not removing and target.face == "side":
			y0 = maxf(y0, float(target.level) - add_h)
		var y1 := y0 + (add_h if not removing else 0.0)
		if removing:
			y1 = top(k)
			y0 = maxf(top(k) - add_h, ground(k))
		_box_lines(Vector3(c.x - 0.5, y0, c.y - 0.5), Vector3(c.x + 0.5, maxf(y1, y0 + 0.02), c.y + 0.5), color)
	_hl_im.surface_end()


func _box_lines(lo: Vector3, hi: Vector3, color: Color) -> void:
	var p := [Vector3(lo.x, lo.y, lo.z), Vector3(hi.x, lo.y, lo.z), Vector3(hi.x, lo.y, hi.z), Vector3(lo.x, lo.y, hi.z),
		Vector3(lo.x, hi.y, lo.z), Vector3(hi.x, hi.y, lo.z), Vector3(hi.x, hi.y, hi.z), Vector3(lo.x, hi.y, hi.z)]
	for e: Vector2i in [Vector2i(0, 1), Vector2i(1, 2), Vector2i(2, 3), Vector2i(3, 0), Vector2i(4, 5), Vector2i(5, 6),
			Vector2i(6, 7), Vector2i(7, 4), Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7)]:
		_hl_im.surface_set_color(color)
		_hl_im.surface_add_vertex(p[e.x])
		_hl_im.surface_set_color(color)
		_hl_im.surface_add_vertex(p[e.y])
