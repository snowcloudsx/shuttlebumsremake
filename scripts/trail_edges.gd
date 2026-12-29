extends Node3D
## Rough trail edges and trailside clutter on the Forest map (physicsexampleimportant 4.5-13 s):
##  - small stones bedded in the tread and gravel / loose stones crowding its worn edges
##  - loose rocks just off the edge, boulders (some you hit) a few metres out
##  - roots crossing the edge band, the odd fallen log lying along the trail
##  - thick ferns and grass up to the edge, never over it (Realistic / Real life only: ForestPlants cards)
## Worked out from the live ground a 24 m square at a time near the camera (like ForestCover, which
## owns this node): pack a new trail in the Workshop and its edges go rough by themselves.
## Placement comes only from the ground and fixed seeds, so every player gets the same rocks. Only
## boulders and logs are solid (layer 1, surface "rock" for the boulders); stones, roots and ferns
## are too small to matter and are not.

const SQUARE := 24.0
const STEP := 0.5                # sample spacing (m)
const RANGE := 80.0
const TREAD := 1.0               # Terrain.dirt at / above this: the ridden tread (it steps 0 -> ~2 in a metre)
const EDGE := 0.9                # metres either side of the tread's edge: the worn, stony band
const NEAR := 4.5                # boulders / logs / ferns: within this far of the tread

var terrain: Terrain
var _built := {}                 # Vector2i -> {node, sig}
var _serial := -1
var _laptop := false
var _settle := 0.0
var _check: Array = []
var _patch := FastNoiseLite.new()
const MARGIN := 6                # cells of ground looked at round a square for the distance fields
const FAR := 99.0
var _i0 := 0                     # the fields' first cell (terrain grid) and width
var _j0 := 0
var _fw := 0
var _to_t := PackedFloat32Array()    # metres to the nearest tread cell
var _to_w := PackedFloat32Array()    # metres to the nearest wild (not ridden) cell
static var _stones: Array[ArrayMesh] = []
static var _stone_mat: StandardMaterial3D
static var _root_mat: StandardMaterial3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_patch.seed = 9311
	_patch.frequency = 0.12
	_patch.fractal_octaves = 2


func _on() -> bool:
	return terrain != null and terrain.style == Terrain.Style.FOREST


func _draw_range(node: Node) -> void:
	for child in node.get_children():
		if child is GeometryInstance3D:
			if not child.has_meta("full_range"):
				child.set_meta("full_range", child.visibility_range_end)
			child.visibility_range_end = 38.0 if _laptop else child.get_meta("full_range")


# Resume the same seeded scatter loop next frame instead of creating an
# entire 24 m square in one tick. Never publish half a square or mix edits.
signal _resume_square(cancel: bool)
var _streaming := false
const SLICE_US := 1600


func _exit_tree() -> void:
	if _streaming:
		_resume_square.emit(true)


func _process(delta: float) -> void:
	if _laptop != Graphics.laptop:
		_laptop = Graphics.laptop
		for item: Dictionary in _built.values():
			if item.node:
				_draw_range(item.node)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _streaming:
		_resume_square.emit(not _on() or terrain.edit_serial != _serial)
		return
	if not _on():
		if not _built.is_empty():
			for key: Vector2i in _built.keys():
				_drop(key)
		return
	if terrain.edit_serial != _serial:
		_serial = terrain.edit_serial
		_settle = 0.3
	elif _settle > 0.0:
		_settle -= delta
		if _settle <= 0.0:
			_check = _built.keys()
	for k in mini(2, _check.size()):
		var key: Vector2i = _check.pop_back()
		if _built.has(key) and _built[key].sig != _signature(key):
			_build(key)
	var p := cam.global_position
	var here := Vector2i(floori(p.x / SQUARE), floori(p.z / SQUARE))
	var reach := ceili(RANGE / SQUARE)
	var best := Vector2i.MAX
	var best_d := RANGE + SQUARE * 0.7
	for j in range(-reach, reach + 1):
		for i in range(-reach, reach + 1):
			var key := here + Vector2i(i, j)
			if _built.has(key):
				continue
			var d := ((Vector2(key) + Vector2(0.5, 0.5)) * SQUARE).distance_to(Vector2(p.x, p.z))
			if d < best_d:
				best_d = d
				best = key
	# (every other frame: ForestCover builds its squares on the same frames otherwise)
	if best != Vector2i.MAX and Engine.get_process_frames() % 2 == 0:
		_build(best, true)
	if _built.size() > 120:
		for key: Vector2i in _built.keys():
			if ((Vector2(key) + Vector2(0.5, 0.5)) * SQUARE).distance_to(Vector2(p.x, p.z)) > RANGE * 1.8:
				_drop(key)


func _drop(key: Vector2i) -> void:
	if _built[key].node:
		_built[key].node.queue_free()
	_built.erase(key)


func _signature(key: Vector2i) -> int:
	var i0 := clampi(int(key.x * SQUARE + Terrain.HALF) - 5, 0, Terrain.N - 1)
	var j0 := clampi(int(key.y * SQUARE + Terrain.HALF) - 5, 0, Terrain.N - 1)
	var i1 := clampi(i0 + int(SQUARE) + 11, 0, Terrain.N)
	var j1 := clampi(j0 + int(SQUARE) + 11, 0, Terrain.N)
	var h := 0
	for j in range(j0, j1):
		h = hash([h, terrain.heights.slice(j * Terrain.N + i0, j * Terrain.N + i1), terrain.dirt.slice(j * Terrain.N + i0, j * Terrain.N + i1)])
	return h


## Terrain.dirt, bilinear (0 wild ground .. 2 the ridden tread).
func _dirt(x: float, z: float) -> float:
	var fx := clampf(x + Terrain.HALF, 0.0, Terrain.N - 1.001)
	var fz := clampf(z + Terrain.HALF, 0.0, Terrain.N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var d := terrain.dirt
	var a := lerpf(d[j * Terrain.N + i], d[j * Terrain.N + i + 1], tx)
	var b := lerpf(d[(j + 1) * Terrain.N + i], d[(j + 1) * Terrain.N + i + 1], tx)
	return lerpf(a, b, tz)


## Distances to the tread and to wild ground over the square and its margin, on the 1 m grid
## (two-pass chamfer). False if there is no tread anywhere near (nothing to build).
func _fields(key: Vector2i) -> bool:
	_i0 = floori(key.x * SQUARE + Terrain.HALF) - MARGIN
	_j0 = floori(key.y * SQUARE + Terrain.HALF) - MARGIN
	_fw = int(SQUARE) + MARGIN * 2 + 2
	var n := _fw * _fw
	_to_t.resize(n)
	_to_w.resize(n)
	var any := false
	var dirt := terrain.dirt
	for j in _fw:
		var gj := _j0 + j
		for i in _fw:
			var gi := _i0 + i
			var d := 0.0
			if gi >= 0 and gj >= 0 and gi < Terrain.N and gj < Terrain.N:
				d = dirt[gj * Terrain.N + gi]
			var tread := d >= TREAD
			any = any or tread
			_to_t[j * _fw + i] = 0.0 if tread else FAR
			_to_w[j * _fw + i] = 0.0 if d < 0.4 else FAR
	if not any:
		return false
	_chamfer(_to_t)
	_chamfer(_to_w)
	return true


func _chamfer(f: PackedFloat32Array) -> void:
	var w := _fw
	const D := 1.4142
	for j in w:
		for i in w:
			var k := j * w + i
			var v := f[k]
			if i > 0: v = minf(v, f[k - 1] + 1.0)
			if j > 0:
				v = minf(v, f[k - w] + 1.0)
				if i > 0: v = minf(v, f[k - w - 1] + D)
				if i < w - 1: v = minf(v, f[k - w + 1] + D)
			f[k] = v
	for j in range(w - 1, -1, -1):
		for i in range(w - 1, -1, -1):
			var k := j * w + i
			var v := f[k]
			if i < w - 1: v = minf(v, f[k + 1] + 1.0)
			if j < w - 1:
				v = minf(v, f[k + w] + 1.0)
				if i < w - 1: v = minf(v, f[k + w + 1] + D)
				if i > 0: v = minf(v, f[k + w - 1] + D)
			f[k] = v


## A field at a world point (bilinear between cells). Cells are 1 m, so the edge itself reads
## ~0.5 m: take that off so 0 is the edge.
func _field(f: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf(x + Terrain.HALF - _i0, 0.0, _fw - 1.001)
	var fz := clampf(z + Terrain.HALF - _j0, 0.0, _fw - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var a := lerpf(f[j * _fw + i], f[j * _fw + i + 1], tx)
	var b := lerpf(f[(j + 1) * _fw + i], f[(j + 1) * _fw + i + 1], tx)
	return maxf(lerpf(a, b, tz) - 0.5, 0.0)


func _build(key: Vector2i, stream := false) -> void:
	var deadline := Time.get_ticks_usec() + SLICE_US
	var sig := _signature(key)
	if _built.has(key):
		_drop(key)
	if not _fields(key):
		_built[key] = {"node": null, "sig": sig}           # no trail near: nothing here
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([key, 5521])
	var stones: Array = [[], [], []]           # per variant: [Transform3D, Color]
	var ferns_xf: Array[Transform3D] = []
	var ferns_tint := PackedColorArray()
	var ferns_cell := PackedColorArray()
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "rock")
	var roots := TrailRocks.Geo.new()
	roots.collide = false
	var lush := ForestPlants.on()
	# Ten Stitches brings its own gravel, boulders and logs, laid by hand: only edge stones, roots and ferns here (and
	# nothing solid, which could land on one of its narrow lines)
	var own := terrain.is_stitches()
	var n := int(SQUARE / STEP)
	var water := terrain.water_level
	for j in n:
		if stream and Time.get_ticks_usec() >= deadline:
			_streaming = true
			var cancelled: bool = await _resume_square
			_streaming = false
			if cancelled:
				body.free()
				return
			deadline = Time.get_ticks_usec() + SLICE_US
		for i in n:
			var x := key.x * SQUARE + (i + rng.randf()) * STEP
			var z := key.y * SQUARE + (j + rng.randf()) * STEP
			var r1 := rng.randf()
			var r2 := rng.randf()
			var r3 := rng.randf()
			var r4 := rng.randf()
			if absf(x) > Terrain.HALF - 3.0 or absf(z) > Terrain.HALF - 3.0:
				continue
			var d := _dirt(x, z)
			var near := 0.0 if d >= TREAD else _field(_to_t, x, z)
			if near > NEAR:
				continue                                   # (most of the square: cheap way out)
			var edge := d >= TREAD and _field(_to_w, x, z) <= EDGE
			if d >= TREAD and not edge and r1 >= 0.14:
				continue
			var y := terrain.get_height(x, z)
			if y < water + 0.3:
				continue
			var pn := _patch.get_noise_2d(x, z) * 0.5 + 0.5      # stony patches
			# (stone sizes are the stone's width; each shows about its top half or less)
			if d >= TREAD:
				if edge and r1 < (0.45 + 0.4 * pn) * (0.4 if own else 1.0):
					# the inside of the worn edge: small stones the tyres pushed aside (on the trail:
					# kept small, the big ones are off it)
					var s := lerpf(0.04, 0.11, r2 * r2)
					_stone(stones, rng, x, y, z, Vector3(s, s * lerpf(0.5, 0.75, r3), s * lerpf(0.8, 1.2, r4)), 0.25, r3)
				elif r1 < 0.04 + 0.1 * pn:
					# bedded stones in the tread: small, flat, flush (more in stony patches)
					var s := lerpf(0.03, 0.07, r2 * r2)
					_stone(stones, rng, x, y, z, Vector3(s * 1.3, s * 0.45, s), 0.6, r3)
				if edge and not own:
					_gravel(stones, rng, x, y, z, 1 + int(pn * 2.5))
				if edge and r4 > 0.988:
					_root(roots, rng, x, z)
			else:
				if near <= EDGE and not own:
					_gravel(stones, rng, x, y, z, 1 + int(pn * 3.0))
				if near <= EDGE and r1 < (0.5 + 0.4 * pn) * (0.5 if own else 1.0):
					# the outside of the worn edge: stones and gravel crowding it, the odd bigger one
					var s := lerpf(0.06, 0.2, r2 * r2) * (1.6 if r4 < 0.1 and near > 0.4 else 1.0)
					_stone(stones, rng, x, y, z, Vector3(s, s * lerpf(0.55, 0.8, r3), s * lerpf(0.8, 1.2, r4)), 0.2, r3)
				elif near <= 1.5 and r1 < 0.1 + 0.1 * pn:
					# loose rocks spilled just off the edge
					var s := lerpf(0.18, 0.5, r2 * r2)
					_stone(stones, rng, x, y, z, Vector3(s, s * 0.7, s * 1.1), 0.2, r3)
				elif near >= 3.0 and r1 < 0.006 + 0.01 * pn and not own:
					# boulders a few metres out, solid
					var s := lerpf(0.7, 1.8, r2 * r2)
					_stone(stones, rng, x, y, z, Vector3(s * 1.2, s * 0.8, s), 0.25, r3)
					var sh := SphereShape3D.new()
					sh.radius = s * 0.42
					var cs := CollisionShape3D.new()
					cs.shape = sh
					cs.position = Vector3(x, y + s * 0.4 * 0.75 - sh.radius * 0.6, z)
					body.add_child(cs)
				elif near >= 2.0 and r1 > 0.9995 and not own:
					_log(roots, body, rng, x, z)
				# ferns and grass up to the edge, never on the tread: only on wild ground, and no
				# wider than their gap to the tread (a card is ~0.75 x size either side)
				if lush and d < 0.05 and near > 0.5 and r3 < lerpf(0.55, 0.2, near / NEAR):
					var size := minf(lerpf(0.35, 0.75, r4), (near - 0.6) / 0.75)
					if size < 0.2:
						continue
					var fern := r2 < 0.55
					var b := Basis(Vector3.UP, r1 * 41.0).scaled(Vector3(size * 1.5, size * (1.1 if fern else 1.25), size * 1.5))
					ferns_xf.append(Transform3D(b, Vector3(x, y - 0.03, z)))
					var tint := Color(0.95, 0.95, 0.85) * lerpf(0.8, 1.15, r3)
					tint.a = 1.0
					ferns_tint.append(tint)
					var cell := ForestPlants.FERN if fern else (ForestPlants.GREEN_GRASS if r4 < 0.5 else ForestPlants.LEAFY)
					ferns_cell.append(Color(cell.position.x, cell.position.y, cell.size.x, cell.size.y))
	var node := Node3D.new()
	for v in 3:
		if (stones[v] as Array).is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = _stone_mesh(v)
		mm.instance_count = (stones[v] as Array).size()
		for k in mm.instance_count:
			mm.set_instance_transform(k, stones[v][k][0])
			mm.set_instance_color(k, stones[v][k][1])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.visibility_range_end = RANGE
		mi.visibility_range_end_margin = 8.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # (thousands of chips: not worth a shadow pass)
		node.add_child(mi)
	var rm := roots.mesh(_roots_material())
	if rm:
		var mi := MeshInstance3D.new()
		mi.mesh = rm
		mi.visibility_range_end = RANGE
		node.add_child(mi)
	if not ferns_xf.is_empty():
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = ForestPlants.multimesh(ForestPlants.cards(), ferns_xf, ferns_tint, ferns_cell)
		mi.visibility_range_end = minf(RANGE, 60.0)
		mi.visibility_range_end_margin = 8.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.add_child(mi)
	if body.get_child_count() > 0:
		node.add_child(body)
	else:
		body.free()
	if _laptop:
		_draw_range(node)
	add_child(node)
	_built[key] = {"node": node, "sig": sig}


## One stone of `size` (width, height, depth) at the ground point x, y, z, `sink` of its height
## buried; pale grey granite, some stained brown with earth.
func _stone(out: Array, rng: RandomNumberGenerator, x: float, y: float, z: float, size: Vector3, sink: float, tone: float) -> void:
	var b := Basis(Vector3.UP, rng.randf() * TAU).rotated(Vector3.RIGHT, rng.randf_range(-0.2, 0.2)).scaled(size)
	# the mesh's base sits at -0.15, its top at +0.5 (x the height)
	var at := Vector3(x, y + size.y * (0.15 - sink * 0.65), z)
	var c := Color(0.74, 0.73, 0.70).lerp(Color(0.56, 0.50, 0.43), tone * tone)
	c = c * rng.randf_range(0.88, 1.08)
	c.a = 1.0
	(out[rng.randi() % 3] as Array).append([Transform3D(b, at), c])


## Fine gravel: `count` chips of 2-6 cm scattered round x, z.
func _gravel(out: Array, rng: RandomNumberGenerator, x: float, y: float, z: float, count: int) -> void:
	for k in count:
		var gx := x + rng.randf_range(-0.25, 0.25)
		var gz := z + rng.randf_range(-0.25, 0.25)
		var s := rng.randf_range(0.015, 0.045)
		_stone(out, rng, gx, terrain.get_height(gx, gz), gz, Vector3(s, s * 0.6, s * 1.2), 0.3, rng.randf())


## A root snaking out from the wild ground across the edge band, lying on the ground.
func _root(g: TrailRocks.Geo, rng: RandomNumberGenerator, x: float, z: float) -> void:
	# head away from the tread: the way the dirt falls off
	var gx := _dirt(x + 1.2, z) - _dirt(x - 1.2, z)
	var gz := _dirt(x, z + 1.2) - _dirt(x, z - 1.2)
	if Vector2(gx, gz).length() < 0.3:
		return                                    # (no clear edge here to grow out of)
	var out := Vector2(-gx, -gz).normalized()
	var dir := out.rotated(rng.randf_range(-0.4, 0.4))
	var p := Vector2(x, z) - out * 0.25         # from just inside the edge, out into the wild
	var r := rng.randf_range(0.025, 0.045)
	var prev := Vector3(p.x, terrain.get_height(p.x, p.y) + r * 0.1, p.y)
	var col := Color(0.30, 0.22, 0.15)
	for k in 6:
		dir = (dir.rotated(rng.randf_range(-0.35, 0.35)) + out * 0.3).normalized()
		p += dir * 0.4
		var nxt := Vector3(p.x, terrain.get_height(p.x, p.y) + r * 0.2, p.y)
		Trees._trunk(g, prev, nxt, r, r * 0.92, 5, col, col.lightened(0.1), 0.0, 0.0)
		prev = nxt
		r *= 1.08


## A fallen log lying roughly along the trail, solid.
func _log(g: TrailRocks.Geo, body: StaticBody3D, rng: RandomNumberGenerator, x: float, z: float) -> void:
	var gx := _dirt(x + 0.5, z) - _dirt(x - 0.5, z)
	var gz := _dirt(x, z + 0.5) - _dirt(x, z - 0.5)
	var along := Vector2(gz, -gx).normalized() if Vector2(gx, gz).length() > 0.01 else Vector2.UP
	along = along.rotated(rng.randf_range(-0.4, 0.4))
	var length := rng.randf_range(3.0, 6.0)
	var r := rng.randf_range(0.14, 0.24)
	var a2 := Vector2(x, z) - along * length * 0.5
	var b2 := Vector2(x, z) + along * length * 0.5
	var a := Vector3(a2.x, terrain.get_height(a2.x, a2.y) + r * 0.8, a2.y)
	var b := Vector3(b2.x, terrain.get_height(b2.x, b2.y) + r * 0.7, b2.y)
	var bark := Color(0.33, 0.26, 0.19)
	Trees._trunk(g, a, b, r, r * 0.8, 8, bark, bark.lightened(0.15), 0.0, 0.0)
	var cap := CapsuleShape3D.new()
	cap.radius = r
	cap.height = length + r * 2.0
	var cs := CollisionShape3D.new()
	cs.shape = cap
	var mid := (a + b) * 0.5
	var axis := (b - a).normalized()
	var side := axis.cross(Vector3.UP).normalized()
	cs.transform = Transform3D(Basis(side, axis, side.cross(axis)), mid)
	body.add_child(cs)


## Low-poly stones (three shapes): a squashed, jittered icosphere-ish lump with a flat-ish base.
static func _stone_mesh(v: int) -> ArrayMesh:
	if _stones.is_empty():
		for k in 3:
			var rng := RandomNumberGenerator.new()
			rng.seed = 700 + k
			var st := SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			var rings := 5
			var segs := 9
			var pts: Array[Vector3] = []
			for ri in rings + 1:
				var phi := PI * ri / rings
				for si in segs:
					var th := TAU * si / segs
					var p := Vector3(sin(phi) * cos(th), cos(phi), sin(phi) * sin(th)) * 0.5
					p *= rng.randf_range(0.78, 1.12)
					if p.y < -0.15:
						p.y = -0.15 + (p.y + 0.15) * 0.3
					pts.append(p)
			for ri in rings:
				for si in segs:
					var a := pts[ri * segs + si]
					var b := pts[ri * segs + (si + 1) % segs]
					var c := pts[(ri + 1) * segs + (si + 1) % segs]
					var d := pts[(ri + 1) * segs + si]
					for tri: Array in [[a, c, b], [a, d, c]]:
						var nrm: Vector3 = ((tri[2] as Vector3) - (tri[0] as Vector3)).cross((tri[1] as Vector3) - (tri[0] as Vector3)).normalized()
						if nrm.dot((tri[0] as Vector3) + (tri[1] as Vector3) + (tri[2] as Vector3)) < 0.0:
							nrm = -nrm
							tri = [tri[0], tri[2], tri[1]]
						for q: Vector3 in tri:
							# half smooth, half faceted: a worn stone, not a gem
							st.set_normal((nrm + q.normalized()).normalized())
							st.set_color(Color(1, 1, 1).darkened(clampf(-q.y, 0.0, 0.5) * 0.6))
							st.add_vertex(q)
			var m := st.commit()
			m.surface_set_material(0, _stone_material())
			_stones.append(m)
	return _stones[v]


static func _stone_material() -> StandardMaterial3D:
	if _stone_mat == null:
		_stone_mat = StandardMaterial3D.new()
		_stone_mat.vertex_color_use_as_albedo = true
		_stone_mat.vertex_color_is_srgb = true
		_stone_mat.roughness = 0.9
		Graphics.style_material(_stone_mat)
		WeatherGround.register(_stone_mat)
	return _stone_mat


static func _roots_material() -> StandardMaterial3D:
	if _root_mat == null:
		_root_mat = StandardMaterial3D.new()
		_root_mat.vertex_color_use_as_albedo = true
		_root_mat.vertex_color_is_srgb = true
		_root_mat.roughness = 0.85
		Graphics.style_material(_root_mat)
		WeatherGround.register(_root_mat)
	return _root_mat
