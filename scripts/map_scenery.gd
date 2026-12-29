class_name MapScenery
extends Node3D
## Scenery for the generated maps beyond the trail-side dressing:
##  - Forest: pines and spruce over the whole map (clearings from noise, kept off trails and the
##    lake), low shrubs and ferns between them, a lake surface, islands out on the water.
##  - Badlands: dark junipers on the gentler clay, low grey-green scrub between them (Virgin
##    Ridges: a few small ones only).
##  - Both: a vista ring of the same ground running on from the map edge to the horizon.
##  - Ridgelands: only the vista ring (its grass and bushes are Undergrowth's): the ridges run
##    on past the edge, low at first (where the map's edge eases them down) and back to full
##    height further out.
##  - Green Hills: its ground rolls on past the edge into hills. (Flat Grass: level for another 100 m
##    past its edge, the hills are only its horizon.)
##  - Trees and bushes stand on the hills beyond the edge (_plant_far), most in the gullies and in
##    woods. The hills past the view distance are kept on the horizon with their trees (FarBackdrop).
## Trees are merged per 48 m chunk: a detailed mesh near, a simple cone mesh far, trunk
## collision on layer 1. Like Undergrowth, anything whose ground the Workshop edits is hidden
## (and comes back on undo).
##
## Hook-up (main.gd, after the terrain is generated):  add_child(MapScenery.create(terrain))

const SEED := 7717
const CHUNK := 48.0
const TREE_STEP := 6.5
const SHRUB_STEP := 3.2
const NEAR := 150.0          # detailed trees out to here, cones beyond
const FAR := 620.0
const SHRUB_RANGE := 75.0
const WEB_SCALE := 0.65
const POLL := 0.5
const TOL := 0.03
const RING_R := 1500.0       # vista ring reaches this far from the centre
const RING_STEP := 16.0

const JUNIPER := Color(0.16, 0.23, 0.12)
const JUNIPER_DRY := Color(0.30, 0.32, 0.18)
const SAGE := Color(0.33, 0.36, 0.25)
const SAGE_DRY := Color(0.46, 0.43, 0.32)
const CANOPY := Color(0.11, 0.19, 0.10)
const CANOPY_LIGHT := Color(0.18, 0.27, 0.12)

var terrain: Terrain
var _web := OS.has_feature("web")
var _chunks := {}            # Vector2i -> {items, valid, near, far, shrubs, shape}
var _keys: Array = []
var _tree_mat: Material
var _shrub_mat: StandardMaterial3D
var _poll_i := 0
var _poll_t := 0.0
var _seen_serial := -1
var _pass_left := 0
## Realistic / Real life Forest: instanced pines with bare trunks (ForestPlants) instead of the
## low-poly ones, with more of them between; ForestCover grows the ground plants.
var _rich := false
const RICH_NEAR := [0.0, 50.0, 75.0, 105.0]      # detailed pines out to here, by Graphics.forest_detail
var _rich_detail := 0
var _laptop := false
const COVER := ["fern", "heather", "bush"]
var _watch := SceneryPick.Watch.new()         # pieces deleted in the Workshop


static func create(t: Terrain) -> MapScenery:
	var m := MapScenery.new()
	m.name = "MapScenery"
	m.terrain = t
	m.build()
	return m


func build() -> void:
	if terrain.style == Terrain.Style.RIDGELANDS or terrain.style == Terrain.Style.GREEN_HILLS:
		process_mode = Node.PROCESS_MODE_ALWAYS        # (the horizon follows the camera in menus too)
		_build_ring()
		return
	if terrain.style != Terrain.Style.BADLANDS and terrain.style != Terrain.Style.FOREST:
		return
	var t0 := Time.get_ticks_msec()
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(SceneryPick.GROUP)
	_watch.changed(terrain)
	_tree_mat = Trees.material()
	_shrub_mat = StandardMaterial3D.new()
	_shrub_mat.vertex_color_use_as_albedo = true
	_shrub_mat.vertex_color_is_srgb = true
	_shrub_mat.roughness = 0.95
	_shrub_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	WeatherGround.register(_shrub_mat)
	_build_ring()
	_rich = ForestPlants.on()             # (only Forest and Badlands get this far)
	_rich_detail = Graphics.forest_detail
	if terrain.style == Terrain.Style.FOREST:
		_build_water()
		_scatter_forest()
	else:
		_scatter_junipers()
	_keys = _chunks.keys()
	var n := 0
	for key: Vector2i in _keys:
		_build_chunk(key)
		n += (_chunks[key]["items"] as Array).size()
	print("map scenery: %d items in %d chunks, %d ms" % [n, _keys.size(), Time.get_ticks_msec() - t0])


## Tree spots for CanopyLight's dappled shade: Vector3(x, z, crown radius).
func tree_points() -> Array:
	var out: Array = []
	for key: Vector2i in _keys:
		for it: Dictionary in _chunks[key]["items"]:
			if it["kind"] in TREES and (_rich or it["kind"] != "xpine") and not _watch.ids.has(it["id"]):
				var p: Vector2 = it["p"]
				out.append(Vector3(p.x, p.y, float(it["h"]) * 0.22))
	return out


# ---------------------------------------------------------------- placement

func _orig() -> Array:
	var dirt: PackedFloat32Array = terrain._original_dirt if terrain._original_dirt.size() == terrain.dirt.size() \
			else terrain.dirt
	var hs: PackedFloat32Array = terrain._original_heights if terrain._original_heights.size() == \
			terrain.heights.size() else terrain.heights
	return [dirt, hs]


## Index of the cell at p, or -1 if it is on / near a trail, in the water or off the map.
func _spot(p: Vector2, clear: float, dirt: PackedFloat32Array, hs: PackedFloat32Array) -> int:
	var i := roundi(p.x + Terrain.HALF)
	var j := roundi(p.y + Terrain.HALF)
	var r := ceili(clear)
	if i < r + 1 or j < r + 1 or i > Terrain.N - r - 2 or j > Terrain.N - r - 2:
		return -1
	var idx := j * Terrain.N + i
	if hs[idx] < terrain.water_level + 0.7:
		return -1
	if Terrain.career_map != "" and not CareerLand.grows(p.x, p.y, clear > 2.0):
		return -1                        # (the town, the clear-cut, mud season: CareerLand)
	for o: Vector2i in [Vector2i(0, 0), Vector2i(r, 0), Vector2i(-r, 0), Vector2i(0, r), Vector2i(0, -r)]:
		if dirt[idx + o.y * Terrain.N + o.x] > 0.05:
			return -1
	if terrain.is_stitches():            # its singletrack is narrow enough to slip between those five
		for dj in range(-r, r + 1):
			for di in range(-r, r + 1):
				if di * di + dj * dj <= r * r and dirt[idx + dj * Terrain.N + di] > 0.05:
					return -1
	return idx


func _add(p: Vector2, idx: int, hs: PackedFloat32Array, data: Dictionary) -> void:
	data["p"] = p
	data["idx"] = idx
	data["h0"] = hs[idx]
	data["id"] = SceneryPick.item_id("ms-" + str(data["kind"]), p)
	var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
	if not _chunks.has(key):
		_chunks[key] = {"items": [], "valid": PackedByteArray()}
	(_chunks[key]["items"] as Array).append(data)


func _slope(idx: int, hs: PackedFloat32Array) -> float:
	var gx := hs[idx + 1] - hs[idx - 1]
	var gz := hs[idx + Terrain.N] - hs[idx - Terrain.N]
	return sqrt(gx * gx + gz * gz) * 0.5


func _scatter_forest() -> void:
	var o := _orig()
	var dirt: PackedFloat32Array = o[0]
	var hs: PackedFloat32Array = o[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var clearing := FastNoiseLite.new()
	clearing.seed = SEED + 1
	clearing.frequency = 0.012
	clearing.fractal_octaves = 2
	var step := TREE_STEP * (1.25 if _web else 1.0)
	var y := -Terrain.HALF + 4.0
	while y < Terrain.HALF - 4.0:
		var x := -Terrain.HALF + 4.0
		while x < Terrain.HALF - 4.0:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * step
			var dense := smoothstep(-0.4, 0.2, clearing.get_noise_2d(p.x, p.y))
			var roll := rng.randf()
			var seed := rng.randi()
			var tall := rng.randf()
			x += step
			if roll > dense * 0.9:
				continue
			var idx := _spot(p, 2.5, dirt, hs)
			if idx < 0 or _slope(idx, hs) > 1.1:
				continue
			# near the shore and on open knobs they thin out and stay shorter
			var shore := smoothstep(terrain.water_level + 0.7, terrain.water_level + 5.0, hs[idx])
			var kind := "spruce" if tall < 0.35 else "pine"
			_add(p, idx, hs, {"kind": kind, "h": lerpf(9.0, 19.0, tall * tall) * lerpf(0.6, 1.0, shore), "seed": seed})
		y += step
	if terrain.is_stitches():
		_plant_stitches(hs, rng)
	_scatter_more(dirt, hs, clearing)
	# ground cover between the trees: shrubs, ferns, heather
	var sstep := SHRUB_STEP * (1.6 if _web else 1.0)
	y = -Terrain.HALF + 3.0
	while y < Terrain.HALF - 3.0:
		var x := -Terrain.HALF + 3.0
		while x < Terrain.HALF - 3.0:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5)) * sstep
			var roll := rng.randf()
			var pick := rng.randf()
			var size := rng.randf_range(0.5, 1.15)
			var seed := rng.randi()
			x += sstep
			if roll > 0.42:
				continue
			var idx := _spot(p, 1.5, dirt, hs)
			if idx < 0:
				continue
			var kind := "fern" if pick < 0.45 else ("heather" if pick < 0.75 else "bush")
			_add(p, idx, hs, {"kind": kind, "size": size, "seed": seed})
		y += sstep


## Ten Stitches: the trees that stand right beside the line, where its builder left them.
func _plant_stitches(hs: PackedFloat32Array, rng: RandomNumberGenerator) -> void:
	for t: Vector3 in TenStitches.data().get("trees", PackedVector3Array()):
		var p := Vector2(t.x, t.y)
		var idx := roundi(p.y + Terrain.HALF) * Terrain.N + roundi(p.x + Terrain.HALF)
		_add(p, idx, hs, {"kind": "spruce" if fposmod(t.z, 3.0) < 1.0 else "pine", "h": t.z, "seed": hash(Vector2(t.x, t.y))})


## Slimmer pines between the others, so it's a wood you look through rather than a few big trees.
## Their own list (the first ones keep their places and ids): only drawn with the ForestPlants
## trees, and never on or beside a trail somebody has painted or built.
func _scatter_more(dirt: PackedFloat32Array, hs: PackedFloat32Array, clearing: FastNoiseLite) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 40
	var step := 5.2
	var y := -Terrain.HALF + 5.0
	while y < Terrain.HALF - 5.0:
		var x := -Terrain.HALF + 5.0
		while x < Terrain.HALF - 5.0:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * step
			var roll := rng.randf()
			var tall := rng.randf()
			var seed := rng.randi()
			x += step
			if roll > smoothstep(-0.35, 0.3, clearing.get_noise_2d(p.x, p.y)) * 0.8:
				continue
			var idx := _spot(p, 3.0, dirt, hs)
			if idx < 0 or _slope(idx, hs) > 0.9 or hs[idx] < terrain.water_level + 1.5:
				continue
			_add(p, idx, hs, {"kind": "xpine", "h": lerpf(7.0, 15.0, tall), "seed": seed})
		y += step


func _scatter_junipers() -> void:
	var virgin := terrain.is_virgin()
	var o := _orig()
	var dirt: PackedFloat32Array = o[0]
	var hs: PackedFloat32Array = o[1]
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 5
	var patch := FastNoiseLite.new()
	patch.seed = SEED + 6
	patch.frequency = 0.02
	var step := 7.0
	var y := -Terrain.HALF + 4.0
	while y < Terrain.HALF - 4.0:
		var x := -Terrain.HALF + 4.0
		while x < Terrain.HALF - 4.0:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * step
			var roll := rng.randf()
			var size := rng.randf_range(1.1, 2.4)
			var seed := rng.randi()
			x += step
			# (Virgin Ridges: the real ridges are nearly bare: a few small ones on the gentle ground)
			if roll > smoothstep(-0.2, 0.4, patch.get_noise_2d(p.x, p.y)) * (0.18 if virgin else 0.8):
				continue
			var idx := _spot(p, 1.5, dirt, hs)
			if idx < 0 or _slope(idx, hs) > (0.3 if virgin else 0.8):
				continue
			_add(p, idx, hs, {"kind": "juniper", "size": size * (0.65 if virgin else 1.0), "seed": seed})
		y += step
	_scatter_sage(dirt, hs, patch, virgin)


## Low desert scrub (sage / blackbrush) dotted over the clay between the junipers: knee high, grey
## green, no collision, drawn near only (the shrubs layer).
func _scatter_sage(dirt: PackedFloat32Array, hs: PackedFloat32Array, patch: FastNoiseLite, virgin: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 9
	var step := 3.6
	var y := -Terrain.HALF + 3.0
	while y < Terrain.HALF - 3.0:
		var x := -Terrain.HALF + 3.0
		while x < Terrain.HALF - 3.0:
			var p := Vector2(x, y) + Vector2(rng.randf_range(-0.45, 0.45), rng.randf_range(-0.45, 0.45)) * step
			var roll := rng.randf()
			var size := rng.randf_range(0.45, 1.0)
			var seed := rng.randi()
			x += step
			if roll > smoothstep(-0.5, 0.3, patch.get_noise_2d(p.x * 1.7 + 90.0, p.y * 1.7)) * (0.22 if virgin else 0.5):
				continue
			var idx := _spot(p, 1.0, dirt, hs)
			if idx < 0 or _slope(idx, hs) > (0.55 if virgin else 0.75):
				continue
			_add(p, idx, hs, {"kind": "sage", "size": size, "seed": seed})
		y += step


# ---------------------------------------------------------------- meshes

func _build_chunk(key: Vector2i) -> void:
	var c: Dictionary = _chunks[key]
	var items: Array = c["items"]
	var valid := PackedByteArray()
	valid.resize(items.size())
	var trunks := TrailRocks.Geo.new()
	var foliage := TrailRocks.Geo.new()
	foliage.collide = false
	var cones := TrailRocks.Geo.new()
	cones.collide = false
	var shrubs := TrailRocks.Geo.new()
	shrubs.collide = false
	var trees := {}
	for n in items.size():
		var it: Dictionary = items[n]
		var ok := _ok(it)
		valid[n] = 1 if ok else 0
		if ok:
			if _rich and it["kind"] in TREES:
				_rich_tree(trees, it)
				trunks.faces.append_array(ForestPlants.trunk_faces(Vector3((it["p"] as Vector2).x, terrain.get_height(it["p"].x, it["p"].y), it["p"].y), it["h"]))
			elif _rich and it["kind"] == "juniper":
				var p: Vector2 = it["p"]
				var seed := int(it["seed"])
				var v := JUNIPER_KEY + seed % ForestPlants.VARIANTS
				if not trees.has(v):
					trees[v] = [[] as Array[Transform3D], PackedColorArray()]
				trees[v][0].append(ForestPlants.juniper_transform(Vector3(p.x, terrain.get_height(p.x, p.y), p.y), it["size"], seed))
				trees[v][1].append(ForestPlants.tree_tint(seed))
			elif not (_rich and it["kind"] in COVER) and it["kind"] != "xpine":
				_emit(trunks, foliage, cones, shrubs, it)
	c["valid"] = valid
	_show_rich(c, trees)
	var scale := WEB_SCALE if _web else 1.0
	if not c.has("near"):
		c["near"] = _node(NEAR * scale, 0.0, true)
		c["far"] = _node(FAR * scale, NEAR * scale - 10.0, true)
		c["trunk"] = _node(NEAR * scale, 0.0, true)
		c["shrubs"] = _node(SHRUB_RANGE * scale, 0.0, false)
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("surface", "wood")
		var cs := CollisionShape3D.new()
		body.add_child(cs)
		add_child(body)
		c["shape"] = cs
	(c["near"] as MeshInstance3D).mesh = foliage.mesh(_tree_mat)
	(c["trunk"] as MeshInstance3D).mesh = trunks.mesh(_tree_mat)
	(c["far"] as MeshInstance3D).mesh = cones.mesh(_tree_mat)
	(c["shrubs"] as MeshInstance3D).mesh = shrubs.mesh(_shrub_mat)
	var cs: CollisionShape3D = c["shape"]
	if trunks.faces.is_empty():
		cs.shape = null
		cs.disabled = true
	else:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(trunks.faces)
		cs.shape = shape
		cs.disabled = false


const JUNIPER_KEY := 100          # _rich_tree groups from here on are junipers
const TREES := ["pine", "spruce", "xpine"]


func _rich_tree(trees: Dictionary, it: Dictionary) -> void:
	var p: Vector2 = it["p"]
	var base := Vector3(p.x, terrain.get_height(p.x, p.y), p.y)
	var seed := int(it["seed"])
	var v := seed % ForestPlants.VARIANTS
	if not trees.has(v):
		trees[v] = [[] as Array[Transform3D], PackedColorArray()]
	trees[v][0].append(ForestPlants.tree_transform(base, it["h"], seed))
	trees[v][1].append(ForestPlants.tree_tint(seed))


func _show_rich(c: Dictionary, trees: Dictionary) -> void:
	for mi: Node in c.get("rich", []):
		mi.queue_free()
	var nodes := []
	var all: Array[Transform3D] = []
	var tints := PackedColorArray()
	for v: int in trees:
		if v >= JUNIPER_KEY:
			nodes.append(_rich_node(ForestPlants.multimesh(ForestPlants.juniper(v - JUNIPER_KEY), trees[v][0], trees[v][1], PackedColorArray()), 0.0, FAR, true))
			continue
		all.append_array(trees[v][0])
		tints.append_array(trees[v][1])
		# the detailed pine casts no shadow itself: drawing its ~640 triangles again into every
		# shadow cascade was half the Forest's frame (HD 620, High: 32 ms). The stand-in below does.
		nodes.append(_rich_node(ForestPlants.multimesh(ForestPlants.pine(v), trees[v][0], trees[v][1], PackedColorArray()), 0.0, RICH_NEAR[_rich_detail], false))
	if not all.is_empty():
		# shadow stand-in for the detailed pines: the 48-triangle far pine, invisible, shadow only
		var proxy := _rich_node(ForestPlants.multimesh(ForestPlants.far_pine(), all, tints, PackedColorArray()), 0.0, RICH_NEAR[_rich_detail], true)
		proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		nodes.append(proxy)
		nodes.append(_rich_node(ForestPlants.multimesh(ForestPlants.far_pine(), all, tints, PackedColorArray()), RICH_NEAR[_rich_detail], FAR, true))
	c["rich"] = nodes
	if _laptop:
		_tree_ranges(nodes)


func _rich_node(mm: MultiMesh, begin: float, end: float, shadows: bool) -> MultiMeshInstance3D:
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.visibility_range_begin = begin
	mi.visibility_range_end = end
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Shown: not deleted, and its ground not edited.
func _ok(it: Dictionary) -> bool:
	if it["kind"] == "xpine":
		if not _rich:
			return false
		var idx := int(it["idx"])
		for q in [0, 3, -3, 3 * Terrain.N, -3 * Terrain.N, 2 * Terrain.N + 2, 2 * Terrain.N - 2, -2 * Terrain.N + 2, -2 * Terrain.N - 2]:
			if terrain.dirt[idx + q] > 0.05 or absf(terrain.heights[idx + q] - terrain._original_heights[idx + q]) > 0.2:
				return false
	return absf(terrain.heights[int(it["idx"])] - float(it["h0"])) <= TOL and not _watch.ids.has(it["id"])


func _emit(trunks: TrailRocks.Geo, foliage: TrailRocks.Geo, cones: TrailRocks.Geo, shrubs: TrailRocks.Geo,
		it: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = it["seed"]
	var p: Vector2 = it["p"]
	var base := Vector3(p.x, terrain.get_height(p.x, p.y), p.y)
	match it["kind"]:
		"pine", "spruce", "xpine":
			var h: float = it["h"]
			Trees.pine(trunks, foliage, rng, base, h, Trees.Kind.SPRUCE if it["kind"] == "spruce" else Trees.Kind.PINE)
			if cones != null:
				_far_tree(cones, base, h, it["kind"] == "spruce", int(it["seed"]))
		"fern":
			Undergrowth.fern(shrubs, rng, base, it["size"])
		"heather":
			_heather(shrubs, rng, base, it["size"])
		"bush":
			TrailGround.bush(shrubs, rng, base, float(it["size"]) * 0.8)
		"juniper":
			_juniper(trunks, foliage, rng, base, it["size"])
		"sage":
			_sage(shrubs, rng, base, it["size"])


# ---------------------------------------------------------------- Workshop Delete (SceneryPick)

func pick(from: Vector3, dir: Vector3, reach: float, out: Array) -> void:
	var a := Vector2(from.x, from.z)
	var e := from + dir * reach
	var b := Vector2(e.x, e.z)
	for key: Vector2i in _keys:
		if SceneryPick.near_track((Vector2(key) + Vector2(0.5, 0.5)) * CHUNK, CHUNK * 0.5, a, b, 6.0):
			var c: Dictionary = _chunks[key]
			SceneryPick.collect(c["items"], c["valid"], from, dir, reach, terrain, _shape, self, out)


func item_geo(it: Dictionary) -> TrailRocks.Geo:
	var g := TrailRocks.Geo.new()
	g.collide = false
	if _rich and it["kind"] in TREES:
		var p: Vector2 = it["p"]
		var seed := int(it["seed"])
		return ForestPlants.geo(ForestPlants.pine(seed % ForestPlants.VARIANTS),
			ForestPlants.tree_transform(Vector3(p.x, terrain.get_height(p.x, p.y), p.y), it["h"], seed), Color.WHITE)
	_emit(g, g, null, g, it)
	return g


func _shape(it: Dictionary) -> Array:
	match it["kind"]:
		"pine", "spruce", "xpine":
			if _rich:
				return SceneryPick.tree_shape(it, ForestPlants.tree_height(it["h"]), false, "pine")
			return SceneryPick.tree_shape(it, float(it["h"]), it["kind"] == "spruce", it["kind"])
		"juniper":
			return [float(it["size"]) * 1.4, float(it["size"]) * 0.6, "juniper"]
	return [float(it["size"]) * 0.8, float(it["size"]) * 0.5, it["kind"]]


func _node(end: float, begin: float, shadows: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.visibility_range_begin = begin
	mi.visibility_range_end = end
	mi.visibility_range_end_margin = 12.0
	if begin > 0.0:
		mi.visibility_range_begin_margin = 12.0
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Distant stand-in for a conifer: one tall cone of foliage on a stub of trunk (~14 triangles).
func _far_tree(g: TrailRocks.Geo, base: Vector3, h: float, spruce: bool, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var green := Trees.PINE_BLUE.lerp(Trees.PINE_YELLOW, rng.randf()) * rng.randf_range(0.92, 1.1)
	var y0 := h * (0.15 if spruce else 0.35)
	var r := h * (0.2 if spruce else 0.27)
	var low := green.darkened(0.25)
	low.a = 0.0
	var high := green.lightened(0.05)
	high.a = 0.0
	TrailGround._cone(g, rng, base + Vector3.UP * y0, base + Vector3.UP * h, r, 6, low, high)
	var bark := Trees.BARK
	bark.a = 0.0
	TrailGround._prism(g, base, base + Vector3.UP * (y0 + 0.5), h * 0.025, h * 0.02, 4, bark, bark)


## Heather / low ground cover: a flat, dense mound of purple-pink and green.
func _heather(g: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3, size: float) -> void:
	var col := Color(0.42, 0.27, 0.36).lerp(Color(0.34, 0.38, 0.18), rng.randf() * 0.6)
	for n in rng.randi_range(2, 4):
		var off := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * size * 0.5
		TrailGround._blob(g, rng, base + off + Vector3.DOWN * 0.08, size * rng.randf_range(0.4, 0.65),
			size * rng.randf_range(0.25, 0.4), col * rng.randf_range(0.88, 1.1))


## Desert scrub: two or three low grey-green clumps.
func _sage(g: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3, size: float) -> void:
	var col := SAGE.lerp(SAGE_DRY, rng.randf())
	for n in rng.randi_range(2, 3):
		var off := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * size * 0.4
		TrailGround._blob(g, rng, base + off + Vector3.DOWN * 0.08, size * rng.randf_range(0.4, 0.6),
			size * rng.randf_range(0.5, 0.8), col * rng.randf_range(0.88, 1.1))


## A desert juniper: a short twisted trunk under a few dense, dark clumps.
func _juniper(trunks: TrailRocks.Geo, foliage: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3,
		size: float) -> void:
	var col := JUNIPER.lerp(JUNIPER_DRY, rng.randf() * 0.5)
	var top := base + Vector3(rng.randf_range(-0.3, 0.3), size * 0.9, rng.randf_range(-0.3, 0.3))
	var bark := Color(0.34, 0.29, 0.24)
	TrailGround._prism(trunks, base - Vector3.UP * 0.2, top, 0.1 * size, 0.05 * size, 5, bark, bark)
	for n in rng.randi_range(3, 6):
		var off := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(0.0, 1.0), rng.randf_range(-1.0, 1.0)) * size * 0.6
		TrailGround._blob(foliage, rng, top + off - Vector3.UP * size * 0.4, size * rng.randf_range(0.45, 0.75),
			size * rng.randf_range(0.6, 1.0), col * rng.randf_range(0.85, 1.12))


# ---------------------------------------------------------------- lake and horizon

func _build_water() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(RING_R * 2.2, RING_R * 2.2)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.10, 0.21, 0.25)
	mat.roughness = 0.08
	mat.metallic_specular = 0.8
	var nt := NoiseTexture2D.new()
	nt.seamless = true
	nt.as_normal_map = true
	nt.bump_strength = 2.0
	nt.width = 256
	nt.height = 256
	var fn := FastNoiseLite.new()
	fn.frequency = 0.03
	nt.noise = fn
	mat.normal_enabled = true
	mat.normal_texture = nt
	mat.normal_scale = 0.35
	mat.uv1_scale = Vector3(320.0, 320.0, 1.0)
	plane.material = mat
	var mi := MeshInstance3D.new()
	mi.name = "Lake"
	mi.mesh = plane
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0.0, terrain.water_level, 0.0)
	add_child(mi)


## Height of the distant ground: the map's own generator, plus islands on the lake (Forest) or
## flat-topped mesas on the horizon (Badlands). Nothing extra inside the map.
func _ring_height(x: float, z: float) -> float:
	if terrain.style == Terrain.Style.GREEN_HILLS:
		return _green_height(x, z)
	var h := terrain.far_height(x, z)
	if Terrain.career_map != "":           # (the town levelled the map's edge: start from what's there)
		var out := Vector2(maxf(absf(x) - Terrain.HALF, 0.0), maxf(absf(z) - Terrain.HALF, 0.0)).length()
		var e := terrain.get_height(clampf(x, -Terrain.HALF + 0.5, Terrain.HALF - 0.5), clampf(z, -Terrain.HALF + 0.5, Terrain.HALF - 0.5))
		h = lerpf(e, maxf(h, e - 30.0), smoothstep(10.0, 150.0, out))
	if terrain.is_virgin():
		return h          # (Virgin Ridges: the real ground round it, as it is)
	if terrain.style == Terrain.Style.RIDGELANDS:
		# far_height is the ridges at the map edge's eased height (0.35 x): grow them back to full
		# height away from the edge, so the horizon is ridgelines, not a flat skirt
		var out := maxf(absf(x), absf(z)) - Terrain.HALF
		return h * lerpf(1.0, 1.0 / 0.35, smoothstep(40.0, 420.0, out))
	if terrain.style == Terrain.Style.FOREST:
		for isl: Vector4 in [Vector4(720, -320, 130, 34), Vector4(940, 260, 190, 52), Vector4(1300, -60, 260, 70),
				Vector4(560, 520, 110, 26)]:
			var d := Vector2(x - isl.x, z - isl.y).length() / isl.z
			h = maxf(h, terrain.water_level - 4.0 + isl.w * exp(-d * d * 2.2))
	else:
		for mesa: Vector4 in [Vector4(-1050, -700, 260, 115), Vector4(1150, 500, 320, 95), Vector4(-300, 1250, 300, 125),
				Vector4(900, -1150, 240, 100)]:
			var d := Vector2(x - mesa.x, z - mesa.y).length()
			h = maxf(h, mesa.w * (1.0 - smoothstep(mesa.z * 0.75, mesa.z, d))) if terrain.style != Terrain.Style.BADLANDS else h
		if terrain.style == Terrain.Style.BADLANDS:
			# a wide flat basin, then long fluted ranges behind it
			var out := maxf(absf(x), absf(z)) - Terrain.HALF
			h = lerpf(h, 1.0 + h * 0.06, smoothstep(6.0, 120.0, out))
			var ridge := 1.0 - absf(terrain._n_col.get_noise_2d(x * 0.045 + 70.0, z * 0.045 - 20.0)) * 2.0
			# (0.25 was finer than the 16 m ring grid: spikes, seen once the backdrop showed the ranges)
			var gully := 1.0 - absf(terrain._n_col.get_noise_2d(x * 0.07, z * 0.07)) * 2.0
			# (near enough to be in sight with View distance on Far: 550 m)
			h += (smoothstep(190.0, 380.0, out) * (16.0 + 46.0 * maxf(ridge, 0.0)) + smoothstep(420.0, 900.0, out) * 60.0) * (0.6 + 0.4 * gully)
	return h


## Green Hills past its edge: the same rolling ground on from wherever the map's edge is, then round
## hills, and a long high one behind them.
func _green_height(x: float, z: float) -> float:
	var out := Vector2(maxf(absf(x) - Terrain.HALF, 0.0), maxf(absf(z) - Terrain.HALF, 0.0)).length()
	var flat := terrain.is_flat_grass()
	var h := terrain._raw_height(x, z) * (smoothstep(100.0, 400.0, out) if flat else 1.0)
	if out < 160.0:
		var e := terrain.get_height(clampf(x, -Terrain.HALF + 0.5, Terrain.HALF - 0.5), clampf(z, -Terrain.HALF + 0.5, Terrain.HALF - 0.5))
		h = lerpf(e, h, smoothstep(0.0, 160.0, out))
	if out > (100.0 if flat else 40.0):
		# (_n_big is ~180 m from hill to hill: read slower for bigger ones)
		var near := terrain._n_big.get_noise_2d(x * 0.42 + 900.0, z * 0.42 - 300.0)
		var back := terrain._n_big.get_noise_2d(x * 0.2 - 400.0, z * 0.2 + 700.0)
		h += smoothstep(100.0 if flat else 40.0, 420.0, out) * (18.0 + 95.0 * maxf(near + 0.12, 0.0))
		h += smoothstep(420.0, 1150.0, out) * (85.0 + 190.0 * maxf(back + 0.2, 0.0))
	return h


## 0 .. 1: how thick bushes grow at ring point (i, j): in the hollows and gullies, where the water runs.
func _bushy(hs: PackedFloat32Array, n: int, i: int, j: int) -> float:
	var h := hs[j * n + i]
	var round_ := (hs[j * n + mini(i + 3, n - 1)] + hs[j * n + maxi(i - 3, 0)] + hs[mini(j + 3, n - 1) * n + i] + hs[maxi(j - 3, 0) * n + i]) * 0.25
	var x := -RING_R + i * RING_STEP
	var z := -RING_R + j * RING_STEP
	return smoothstep(1.5, 5.5, round_ - h + 4.0 * terrain._n_col.get_noise_2d(x * 0.16 + 40.0, z * 0.16))


## ... and how dark that and the woods make the ground there, seen from afar.
func _shaded(hs: PackedFloat32Array, n: int, i: int, j: int) -> float:
	var x := -RING_R + i * RING_STEP
	var z := -RING_R + j * RING_STEP
	return maxf(_bushy(hs, n, i, j), 0.95 * _woods(x, z) * smoothstep(Terrain.HALF + 40.0, Terrain.HALF + 220.0, maxf(absf(x), absf(z))))


## 0 .. 1: how much of the hills at (x, z) is woods. Green Hills has more of it than the Ridgelands.
func _woods(x: float, z: float) -> float:
	return smoothstep(0.05, 0.3, terrain._n_col.get_noise_2d(x * 0.055 + 11.0, z * 0.055) + (0.1 if terrain.style == Terrain.Style.GREEN_HILLS else -0.06))


const BRUSH := Color(0.085, 0.15, 0.04)


func _ring_color(x: float, z: float, h: float, nrm: Vector3, bushy := 0.0) -> Color:
	var slope := clampf((1.0 - nrm.y) * 4.0, 0.0, 1.0)
	var v := terrain._n_col.get_noise_2d(x * 0.25, z * 0.25)
	if terrain.style == Terrain.Style.GREEN_HILLS:
		return Terrain.GRASS.lerp(Terrain.GRASS_DARK, clampf(0.35 + v * 0.6 + slope * 0.3, 0.0, 1.0) * 0.6).lerp(BRUSH, bushy * 0.75)
	if terrain.style == Terrain.Style.BADLANDS:
		return Terrain.badlands_color(h, v, slope)
	if terrain.style == Terrain.Style.RIDGELANDS:
		# the map's own grass (Terrain._vertex_color); the ring is drawn with the map's ground
		# material too (_build_ring), so it shades the same in every graphics style
		return Terrain.R_GRASS.lerp(Terrain.R_GRASS_DARK, clampf(0.3 + v * 0.8 + slope * 0.45, 0.0, 1.0) * 0.85).lerp(BRUSH, bushy * 0.8)
	# forest: tree canopy everywhere above the shore, darker on the shaded slopes
	var c := CANOPY.lerp(CANOPY_LIGHT, clampf(0.5 + v, 0.0, 1.0) * 0.7)
	if Terrain.career_map != "":           # (mud season: bare grey hardwoods, a dark stand of pine here and there)
		c = Color(0.33, 0.285, 0.25).lerp(Color(0.40, 0.355, 0.31), clampf(0.5 + v * 1.2, 0.0, 1.0)).lerp(CANOPY, smoothstep(0.25, 0.45, v) * 0.55)
		if CareerSeason.dry():             # (from far off the buds are a red haze over the hills)
			c = c.lerp(Color(0.45, 0.30, 0.24), 0.42 * (1.0 - smoothstep(0.25, 0.45, v)))
	c = c.lerp(Terrain.F_ROCK.darkened(0.2), smoothstep(0.7, 1.0, slope) * 0.5)
	if h < terrain.water_level + 2.0:
		c = c.lerp(Terrain.F_SHORE, smoothstep(terrain.water_level + 2.0, terrain.water_level + 0.5, h))
	return c


func _build_ring() -> void:
	var t0 := Time.get_ticks_msec()
	var n := int(RING_R * 2.0 / RING_STEP) + 1
	var inner := Terrain.HALF - 6.0
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	for j in n:
		for i in n:
			var x := -RING_R + i * RING_STEP
			var z := -RING_R + j * RING_STEP
			hs[j * n + i] = _ring_height(x, z) - ((0.8 if Terrain.career_map == "" else 0.25) if maxf(absf(x), absf(z)) < Terrain.HALF + RING_STEP else 0.0) \
				- (5.0 if Terrain.career_map != "" and maxf(absf(x), absf(z)) < Terrain.HALF - 1.0 else 0.0)
	var ground := terrain.style != Terrain.Style.FOREST       # drawn with the map's own ground material
	var grassy := terrain.style in [Terrain.Style.RIDGELANDS, Terrain.Style.GREEN_HILLS]
	var mat: Material = terrain._mat if ground and terrain._mat else null
	if mat == null:
		var plain := StandardMaterial3D.new()
		plain.vertex_color_use_as_albedo = true
		plain.vertex_color_is_srgb = true
		plain.roughness = 1.0
		mat = plain
	var total := 0
	# (in tiles: only the ones in sight are drawn)
	for tj in range(0, n - 1, RING_TILE):
		for ti in range(0, n - 1, RING_TILE):
			total += _ring_tile(hs, n, ti, tj, inner, ground, grassy, mat)
	if Terrain.career_map == "":
		if terrain.style != Terrain.Style.BADLANDS:
			# what the horizon shows of the map itself, past the view distance: its real ground
			for j in n:
				for i in n:
					var x := -RING_R + i * RING_STEP
					var z := -RING_R + j * RING_STEP
					if maxf(absf(x), absf(z)) < Terrain.HALF - 1.0:
						hs[j * n + i] = terrain.get_height(x, z) - 0.8
			_backdrop_on(hs, n)
		if not terrain.is_virgin():
			_plant_far(hs, n)
	if terrain.style == Terrain.Style.BADLANDS:
		_backdrop_on(hs, n)
	print("map scenery: vista ring %d verts, %d far trees and bushes, %d ms" % [total, _far_count, Time.get_ticks_msec() - t0])


const RING_TILE := 24             # ring quads a side (384 m)


func _ring_tile(hs: PackedFloat32Array, n: int, ti: int, tj: int, inner: float, ground: bool, grassy: bool, mat: Material) -> int:
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()            # the ground material's (dirt 0, colour noise)
	var idx := PackedInt32Array()
	var vid := PackedInt32Array()
	var side := RING_TILE + 1
	vid.resize(side * side)
	vid.fill(-1)
	for j in range(tj, mini(tj + RING_TILE, n - 1)):
		for i in range(ti, mini(ti + RING_TILE, n - 1)):
			var x0 := -RING_R + i * RING_STEP
			var z0 := -RING_R + j * RING_STEP
			var x1 := x0 + RING_STEP
			var z1 := z0 + RING_STEP
			# skip quads wholly under the map (the ring tucks under its edge by one step)
			if x0 >= -inner and x1 <= inner and z0 >= -inner and z1 <= inner:
				continue
			var q := PackedInt32Array()
			for c: Vector2i in [Vector2i(i, j), Vector2i(i + 1, j), Vector2i(i + 1, j + 1), Vector2i(i, j + 1)]:
				var at := (c.y - tj) * side + c.x - ti
				if vid[at] < 0:
					var x := -RING_R + c.x * RING_STEP
					var z := -RING_R + c.y * RING_STEP
					var h := hs[c.y * n + c.x]
					var hx := hs[c.y * n + mini(c.x + 1, n - 1)] - hs[c.y * n + maxi(c.x - 1, 0)]
					var hz := hs[mini(c.y + 1, n - 1) * n + c.x] - hs[maxi(c.y - 1, 0) * n + c.x]
					var nrm := Vector3(-hx, 2.0 * RING_STEP, -hz).normalized()
					vid[at] = verts.size()
					verts.append(Vector3(x, h, z))
					norms.append(nrm)
					cols.append(_ring_color(x, z, h, nrm, _shaded(hs, n, c.x, c.y) if grassy else 0.0))
					if ground:
						uvs.append(Vector2(0.0, terrain._n_col.get_noise_2d(x * 0.25, z * 0.25)))
				q.append(vid[at])
			idx.append_array([q[0], q[1], q[2], q[0], q[2], q[3]])
	if idx.is_empty():
		return 0
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	if ground:
		arr[Mesh.ARRAY_TEX_UV] = uvs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = "VistaRing_%d_%d" % [ti / RING_TILE, tj / RING_TILE]
	mi.mesh = am
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return verts.size()


## The hills past the view distance, kept on the horizon (far_backdrop.gdshader).
func _backdrop_on(hs: PackedFloat32Array, n: int) -> void:
	_backdrop_mat = ShaderMaterial.new()
	_backdrop_mat.shader = BACKDROP_SHADER
	_backdrop_mat.render_priority = 100       # (last of the solid things: what's hidden behind the map isn't shaded)
	if terrain.style != Terrain.Style.BADLANDS:
		_backdrop_mat.set_shader_parameter("tone", 0.85)
	_backdrop = MeshInstance3D.new()
	_backdrop.name = "FarBackdrop"
	_backdrop.mesh = _backdrop_mesh(hs, n, 1 if terrain.style == Terrain.Style.BADLANDS else 2)
	_on_horizon(_backdrop)
	_update_backdrop()


func _on_horizon(g: GeometryInstance3D) -> void:
	g.material_override = _backdrop_mat
	if g is MultiMeshInstance3D:
		g.set_instance_shader_parameter("planted", 1.0)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.custom_aabb = AABB(Vector3(-RING_R, -500.0, -RING_R), Vector3(RING_R * 2.0, 2000.0, RING_R * 2.0))
	add_child(g)
	_far_nodes.append(g)


# ---------------------------------------------------------------- trees on the hills beyond the edge

const FAR_STEP := 18.0            # m between places for one
const FAR_TILE := 187.5
const EDGE_TREES := 150.0         # m past the map's edge: the map's own kind of trees (you can ride right up to them)
enum { FAR_FIR, FAR_LEAF, FAR_BUSH }
var _far_count := 0
var _far_nodes: Array[Node3D] = []       # everything beyond the edge that's hidden away from the map


## Trees and bushes on the ring: woods and gullies on the grass hills, forest all over the Forest's, a
## few junipers on the Badlands. Instanced: drawn as they are within the view distance, by tile, and
## all of them again, simpler, on the backdrop.
func _plant_far(hs: PackedFloat32Array, n: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 5
	var tiles := {}                    # Vector3i(tile x, tile z, shape) -> [transforms, colours]
	var all := {}                      # kind, + 3 far off -> the same: all of them, for the horizon
	var step := FAR_STEP * (1.4 if _web else 1.0)
	var steps := int((RING_R * 2.0 - 60.0) / step)
	for b in steps:
		for a in steps:
			var x := -RING_R + 30.0 + (a + rng.randf()) * step
			var z := -RING_R + 30.0 + (b + rng.randf()) * step
			var roll := rng.randf()
			var pick := rng.randf()
			var tall := rng.randf()
			var turn := rng.randf() * TAU
			var inside := maxf(absf(x), absf(z)) < Terrain.HALF + 5.0
			if inside and terrain.style != Terrain.Style.FOREST:
				continue                   # (the map has its own)
			var fi := (x + RING_R) / RING_STEP
			var fj := (z + RING_R) / RING_STEP
			var i := int(fi)
			var j := int(fj)
			var k := j * n + i
			var y := lerpf(lerpf(hs[k], hs[k + 1], fi - i), lerpf(hs[k + n], hs[k + n + 1], fi - i), fj - j)
			var steep := maxf(absf(hs[k + 1] - hs[k]), absf(hs[k + n] - hs[k])) / RING_STEP
			var kind := FAR_FIR
			var size := 9.0 + 9.0 * tall
			var chance := 0.0
			match terrain.style:
				Terrain.Style.FOREST:
					chance = 0.85 if y > terrain.water_level + 1.5 and steep < 0.9 else 0.0
				Terrain.Style.BADLANDS:
					chance = 0.05 if steep < 0.3 else 0.0
					kind = FAR_BUSH
					size = 2.0 + 2.0 * tall
				_:
					var bushy := _bushy(hs, n, i, j)
					# (Ridgelands: open grass with scrub in its gullies. Green Hills: more of it is woods)
					var green := terrain.style == Terrain.Style.GREEN_HILLS
					var wood := _woods(x, z)
					chance = maxf(wood * (0.9 if green else 0.75), bushy * 0.85)
					chance = maxf(chance, 0.035)
					if bushy > wood:
						kind = FAR_BUSH if pick < 0.7 else FAR_LEAF
						size = 2.5 + 3.0 * tall if kind == FAR_BUSH else 6.0 + 5.0 * tall
					else:
						kind = FAR_FIR if pick < (0.7 if green else 0.35) else FAR_LEAF
						size = 9.0 + 9.0 * tall if kind == FAR_FIR else 7.0 + 6.0 * tall
			var off := maxf(absf(x), absf(z))
			var way_off := off > 950.0          # (a dot from anywhere on the map: fewer, bigger)
			if roll > chance * (0.62 if way_off else 1.0):
				continue
			var wide: float = size * float([0.36, 0.85, 1.7][kind]) * (0.85 + 0.3 * pick)
			var t := Transform3D(Basis(Vector3.UP, turn).scaled(Vector3(wide, size, wide) * (1.2 if way_off else 1.0)), Vector3(x, y - 0.4 - 0.3 * wide * steep, z))
			var c: Color = [Color(0.028, 0.075, 0.032).lerp(Color(0.05, 0.105, 0.035), pick), Color(0.075, 0.15, 0.03).lerp(Color(0.12, 0.17, 0.04), pick),
				Color(0.055, 0.105, 0.025).lerp(Color(0.10, 0.13, 0.035), pick)][kind]
			if terrain.style == Terrain.Style.BADLANDS:
				c = Color(0.045, 0.06, 0.03).lerp(Color(0.10, 0.11, 0.06), pick)
			_far_put(all, kind + (3 if way_off else 0), t, c)
			_far_count += 1
			if inside:
				continue
			var tile := Vector2i(floori(x / FAR_TILE), floori(z / FAR_TILE))
			if off < Terrain.HALF + EDGE_TREES and terrain.style != Terrain.Style.BADLANDS:
				# (10: one of the map's own, by variant; they're built 10 m high, bushes 1 m)
				var k10 := size / (1.0 if kind == FAR_BUSH else 10.0) * (0.6 if kind == FAR_BUSH else 1.0)
				_far_put(tiles, Vector3i(tile.x, tile.y, 10 + kind * EDGE_VARIANTS + int(turn * 7.0) % EDGE_VARIANTS),
					Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * k10), Vector3(x, y - 0.15 * k10 - 0.5 * steep, z)), Color.WHITE * (0.88 + 0.2 * tall))
			else:
				_far_put(tiles, Vector3i(tile.x, tile.y, kind), t, c)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	WeatherGround.register(mat)
	var close := {}
	for kind in 3:
		close[kind] = _far_shape(kind, 7, 3)
	for key: Vector3i in tiles:
		if not close.has(key.z):
			close[key.z] = _edge_shape((key.z - 10) / EDGE_VARIANTS, (key.z - 10) % EDGE_VARIANTS)
		var m := _instances(close[key.z], tiles[key][0], tiles[key][1])
		m.name = "FarTrees_%d_%d_%d" % [key.x, key.y, key.z]
		if key.z < 10:
			m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_far_nodes.append(m)
	if _backdrop:
		for key: int in all:
			var group := _instances(_far_shape(key % 3, 5, 1 if key >= 3 else 2), all[key][0], all[key][1])
			group.set_meta("full_mesh", group.multimesh.mesh)
			group.set_meta("light_mesh", _far_shape(key % 3, 3, 1))
			_on_horizon(group)


static func _far_put(into: Dictionary, key: Variant, t: Transform3D, c: Color) -> void:
	if not into.has(key):
		into[key] = [[], []]
	into[key][0].append(t)
	into[key][1].append(c)


const EDGE_VARIANTS := 3


## One of the trees (10 m high) or bushes (about 1 m) that grow on the map itself.
static func _edge_shape(kind: int, variant: int) -> ArrayMesh:
	var g := TrailRocks.Geo.new()
	g.collide = false
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED + 31 * kind + variant
	if kind == FAR_FIR:
		Trees.pine(g, g, rng, Vector3.ZERO, 10.0, Trees.Kind.SPRUCE if variant > 0 else Trees.Kind.PINE)
	elif kind == FAR_LEAF:
		Trees.broadleaf(g, g, rng, Vector3.ZERO, 10.0)
	else:
		for k in 3:
			var a := TAU * k / 3.0 + rng.randf()
			Trees._lump(g, rng, Vector3(cos(a) * 0.55, 0.4 + 0.15 * rng.randf(), sin(a) * 0.55) * (1.0 if k > 0 else 0.4), rng.randf_range(0.55, 0.75), Vector3(0, 0.6, 0),
				Trees.LEAF.lerp(Trees.LEAF_DRY, rng.randf() * 0.5).darkened(0.25))
	return g.mesh(Trees.material())


func _instances(mesh: Mesh, at: Array, cols: Array) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = at.size()
	for i in at.size():
		mm.set_instance_transform(i, at[i])
		mm.set_instance_color(i, cols[i])
	var m := MultiMeshInstance3D.new()
	m.multimesh = mm
	return m


## One of them, 1 m high and 1 m across the middle: a fir (`rings` cones on top of each other), or a
## round crown (an uneven lump, `rings` rings high).
static func _far_shape(kind: int, sides: int, rings: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ring := func(r: float, y: float, k: int, off: float) -> Vector3:
		var a := TAU * (k + off) / sides
		return Vector3(cos(a) * r, y, sin(a) * r)
	var tri := func(p: Array, shade: float) -> void:
		for v: Vector3 in p:
			# (soft: lit as one round thing, not as facets)
			st.set_color(Color.WHITE * (shade * (0.72 + 0.4 * v.y)))
			st.set_normal((Vector3(v.x, 0.0, v.z).normalized() + Vector3.UP * (0.45 if kind == FAR_FIR else 0.2 + v.y)).normalized())
			st.add_vertex(v)
	if kind == FAR_FIR:
		for c in rings:
			var low := 0.08 + 0.9 * c / rings if rings > 1 else 0.04
			var top := 1.0 if c == rings - 1 else low + 0.52
			var r := lerpf(0.5, 0.26, float(c) / maxf(rings - 1, 1)) if rings > 1 else 0.46
			for k in sides:
				tri.call([ring.call(r, low, k, 0.5 * c), Vector3(0, top, 0), ring.call(r, low, k + 1, 0.5 * c)], 0.85 + 0.3 * (k % 2))
	else:
		var hs: Array = [[0.0, 0.45, 1.0], [0.0, 0.4, 0.8, 1.0], [0.0, 0.25, 0.55, 0.84, 1.0]][rings - 1]
		if kind == FAR_LEAF and rings == 3:
			hs = [0.26, 0.42, 0.66, 0.88, 1.0]
			for k in 3:
				st.set_color(Color(0.5, 0.42, 0.7))         # (times its green: bark)
				for v: Vector3 in [Vector3(0.05, 0, 0), Vector3(0.03, 0.4, 0), Vector3(0.05, 0, 0).rotated(Vector3.UP, -TAU / 3), Vector3(0.05, 0, 0).rotated(Vector3.UP, -TAU / 3), Vector3(0.03, 0.4, 0), Vector3(0.03, 0.4, 0).rotated(Vector3.UP, -TAU / 3)]:
					st.set_normal(Vector3(v.x, 0.02, v.z).rotated(Vector3.UP, -TAU / 3 * k).normalized())
					st.add_vertex(v.rotated(Vector3.UP, -TAU / 3 * k))
		var rs: Array = [[0.38, 0.5, 0.0], [0.38, 0.5, 0.33, 0.0], [0.34, 0.47, 0.5, 0.31, 0.0]][rings - 1]
		var at := func(c: int, k: int) -> Vector3:
			k = k % sides
			var uneven := 0.82 + 0.36 * absf(fposmod(sin(k * 12.9 + c * 78.2) * 43758.5, 1.0))
			var v: Vector3 = ring.call(float(rs[c]) * uneven, float(hs[c]), k, 0.5 * c)
			return v if rs[c] > 0.0 and c > 0 else Vector3(v.x, hs[c], v.z)
		for c in hs.size() - 1:
			for k in sides:
				var a0: Vector3 = at.call(c, k)
				var a1: Vector3 = at.call(c, k + 1)
				var b0: Vector3 = at.call(c + 1, k)
				var b1: Vector3 = at.call(c + 1, k + 1)
				tri.call([a0, b0, a1], 0.92 + 0.16 * (k % 2))
				if rs[c + 1] > 0.0:
					tri.call([a1, b0, b1], 0.92 + 0.16 * ((k + 1) % 2))
	return st.commit()


## The backdrop's ground: the whole ring grid, the map's square included (so a direction across
## the map still has far ground behind the fog).
func _backdrop_mesh(fine: PackedFloat32Array, fine_n: int, every: int) -> ArrayMesh:
	var step := RING_STEP * every
	var n := (fine_n - 1) / every + 1
	var hs := PackedFloat32Array()
	hs.resize(n * n)
	var lake := terrain.style == Terrain.Style.FOREST
	var grassy := terrain.style in [Terrain.Style.RIDGELANDS, Terrain.Style.GREEN_HILLS]
	for j in n:
		for i in n:
			hs[j * n + i] = fine[j * every * fine_n + i * every]
			if lake:
				hs[j * n + i] = maxf(hs[j * n + i], terrain.water_level)       # (its water, seen from afar)
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	verts.resize(n * n)
	norms.resize(n * n)
	cols.resize(n * n)
	for j in n:
		for i in n:
			var k := j * n + i
			var x := -RING_R + i * step
			var z := -RING_R + j * step
			var hx := hs[j * n + mini(i + 1, n - 1)] - hs[j * n + maxi(i - 1, 0)]
			var hz := hs[mini(j + 1, n - 1) * n + i] - hs[maxi(j - 1, 0) * n + i]
			var nrm := Vector3(-hx, 2.0 * step, -hz).normalized()
			verts[k] = Vector3(x, hs[k], z)
			norms[k] = nrm
			cols[k] = _ring_color(x, z, hs[k], nrm, _shaded(fine, fine_n, i * every, j * every) if grassy else 0.0)
			if lake:
				cols[k] = cols[k].srgb_to_linear() if hs[k] > terrain.water_level + 0.01 else Color(0.03, 0.075, 0.10, 0.0)
	var idx := PackedInt32Array()
	idx.resize((n - 1) * (n - 1) * 6)
	var o := 0
	for j in n - 1:
		for i in n - 1:
			var a := j * n + i
			idx[o] = a
			idx[o + 1] = a + 1
			idx[o + 2] = a + n + 1
			idx[o + 3] = a
			idx[o + 4] = a + n + 1
			idx[o + 5] = a + n
			o += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return am


const BACKDROP_SHADER := preload("res://scripts/far_backdrop.gdshader")
var _backdrop: MeshInstance3D
var _backdrop_mat: ShaderMaterial


## The backdrop follows the camera's view distance and the haze; thick fog swallows it.
func _update_backdrop() -> void:
	if not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	# (at the house, the street spot or on a test pad: another place altogether)
	var at := cam.global_position
	var here := maxf(absf(at.x), absf(at.z)) < RING_R and at.y > -45.0
	var env := get_world_3d().environment
	var clay := terrain.style == Terrain.Style.BADLANDS
	var there := 0.4 if clay else FOG_THERE
	if here != _backdrop.visible:
		for g in _far_nodes:
			g.visible = here
		if env and not here:
			env.fog_density = 1.0
	if not here:
		return
	# (Graphics: far = view + 60. The Workshop's and the replay's cameras see further than the haze does)
	var view := maxf(minf(cam.far - 60.0, Graphics.view_now), 50.0)
	_backdrop_mat.set_shader_parameter("view", view)
	_backdrop_mat.set_shader_parameter("far_plane", cam.far)
	if env == null:
		return
	_backdrop_mat.set_shader_parameter("haze", env.fog_light_color)
	# weather fog pulls the fog's end in (it's 620 m at most on the Ridgelands: Weather)
	var clear := minf(view, 620.0) if terrain.style == Terrain.Style.RIDGELANDS else view
	var pulled := 1.0 - clampf(env.fog_depth_end / clear, 0.0, 1.0)
	var thick := smoothstep(0.05, 0.5, pulled)
	_backdrop_mat.set_shader_parameter("gone", smoothstep(0.32, 0.55, pulled))
	if env.fog_enabled:
		# the ground needn't be all fog where it stops: the horizon carries on from there, as hazy as
		# the last of it, so there's no white bank between them
		env.fog_density = lerpf(there, 1.0, thick)
	_backdrop_mat.set_shader_parameter("haze_near", lerpf(there, 1.0, thick))
	_backdrop_mat.set_shader_parameter("haze_far", lerpf(0.62 if clay else 0.67, 1.0, thick))


const FOG_THERE := 0.5           # how hazy it is at the view distance, on the maps with grass or forest hills


# ---------------------------------------------------------------- edits

# Change only what is drawn. Keep the same tree placement and trunk colliders.
func _tree_ranges(nodes: Array) -> void:
	for tree: MultiMeshInstance3D in nodes:
		if tree.visibility_range_begin > 0.0:
			tree.visibility_range_begin = 38.0 if _laptop else RICH_NEAR[_rich_detail]
		if tree.visibility_range_end >= 190.0:
			tree.visibility_range_end = 195.0 if _laptop else FAR
		else:
			tree.visibility_range_end = 38.0 if _laptop else RICH_NEAR[_rich_detail]


func _process(delta: float) -> void:
	if _laptop != Graphics.laptop:
		_laptop = Graphics.laptop
		for g in _far_nodes:
			if g.has_meta("full_mesh"):
				(g as MultiMeshInstance3D).multimesh.mesh = g.get_meta("light_mesh" if _laptop else "full_mesh")
			elif g is MultiMeshInstance3D:
				g.visibility_range_end = 240.0 if _laptop else 0.0
		for key: Vector2i in _keys:
			_tree_ranges(_chunks[key].get("rich", []))
	if _backdrop:
		_update_backdrop()
	if _keys.is_empty():
		return
	if terrain.style in [Terrain.Style.FOREST, Terrain.Style.BADLANDS] and (_rich != ForestPlants.on() or (_rich and _rich_detail != Graphics.forest_detail)):
		_rich = ForestPlants.on()         # the graphics style or detail was switched
		_rich_detail = Graphics.forest_detail
		for key: Vector2i in _keys:
			_build_chunk(key)
	if _watch.changed(terrain):          # a piece deleted or brought back: show it at once
		for key: Vector2i in _keys:
			if _stale(_chunks[key]):
				_build_chunk(key)
	# riding never moves the ground: only re-check (one full pass) after an edit / load
	if terrain.edit_serial != _seen_serial:
		_seen_serial = terrain.edit_serial
		_pass_left = _keys.size()
	if _pass_left <= 0:
		_poll_t = 0.0
		return
	var interval := POLL / _keys.size()
	_poll_t = minf(_poll_t + delta, POLL)
	while _poll_t >= interval and _pass_left > 0:
		_poll_t -= interval
		_pass_left -= 1
		var key: Vector2i = _keys[_poll_i % _keys.size()]
		_poll_i += 1
		if _stale(_chunks[key]):
			_build_chunk(key)


func _stale(c: Dictionary) -> bool:
	var items: Array = c["items"]
	var valid: PackedByteArray = c["valid"]
	for n in items.size():
		if (1 if _ok(items[n]) else 0) != valid[n]:
			return true
	return false
