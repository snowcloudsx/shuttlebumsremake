class_name ForestCover
extends Node3D
## Weeds, bushes, grass, ferns and little pines on the ground (day2video3: everything that isn't
## ridden is overgrown, right up the sides of the jumps). Worked out from the ground as it is now,
## a square at a time near the camera: build a jump and the plants grow back over its shoulders by
## themselves, pack or paint a trail and they keep off it. Nothing here can be bumped into.
##
## On the Forest map they grow everywhere; on any map the Workshop's Plants brush decides
## (editor_data "plants": 2 m square -> what grows there), saved, shared and undone with the map.

const TrailEdges := preload("res://scripts/trail_edges.gd")
const KEY := "plants"
enum Grow { NATURAL, MIXED, BUSHES, SAPLINGS, GRASS, NONE }
const SQUARE := 24.0             # metres per built square
const STEP := 0.55               # one chance of a plant every so many metres
const RANGE := 70.0
const RANGES := [35.0, 50.0, 70.0, 95.0]      # by Graphics.forest_detail
const PLOT := 2.0                # size of a painted square
const PLOTS := 256

var terrain: Terrain
var _built := {}                 # Vector2i -> {mi, sig}
var _serial := -1
var _settle := 0.0
var _check: Array = []
var _patch := FastNoiseLite.new()
var _kind := FastNoiseLite.new()
var _range := RANGE
var _painted_sig := 0


static func create(t: Terrain) -> ForestCover:
	var c := ForestCover.new()
	c.name = "ForestCover"
	c.terrain = t
	return c


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# rough trail edges and trailside clutter (Forest map): its own streaming, same squares
	var edges := TrailEdges.new()
	edges.name = "TrailEdges"
	edges.terrain = terrain
	add_child(edges)
	_patch.seed = 411
	_patch.frequency = 0.09           # clumps a few metres across with bare ground between
	_patch.fractal_octaves = 3
	_kind.seed = 412
	_kind.frequency = 0.03


static func plot_at(x: float, z: float) -> int:
	return clampi(int((z + Terrain.HALF) / PLOT), 0, PLOTS - 1) * PLOTS + clampi(int((x + Terrain.HALF) / PLOT), 0, PLOTS - 1)


func _wild() -> bool:
	return terrain.style == Terrain.Style.FOREST and ForestPlants.on()


# Resume the same seeded scatter loop next frame instead of creating an
# entire 24 m square in one tick. Never publish half a square or mix edits.
signal _resume_square(cancel: bool)
var _streaming := false
const SLICE_US := 1600


func _exit_tree() -> void:
	if _streaming:
		_resume_square.emit(true)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var painted: Dictionary = terrain.editor_data.get(KEY, {})
	var wild := _wild()
	var want: float = 32.0 if Graphics.laptop else RANGES[Graphics.forest_detail]
	var psig := hash([painted.hash(), wild])
	if _streaming:
		_resume_square.emit(want != _range or terrain.edit_serial != _serial or psig != _painted_sig)
		return
	if not wild and painted.is_empty():
		if not _built.is_empty():
			_drop_all()
		return
	if want != _range:
		_range = want
		_drop_all()
	if terrain.edit_serial != _serial or psig != _painted_sig:
		_serial = terrain.edit_serial
		_painted_sig = psig
		_settle = 0.25                # once the brush rests: look at what changed
	elif _settle > 0.0:
		_settle -= delta
		if _settle <= 0.0:
			_check = _built.keys()
	for k in mini(2, _check.size()):
		var key: Vector2i = _check.pop_back()
		if _built.has(key) and _built[key].sig != _signature(key):
			_build(key)
	# nearest missing square, one a frame
	var p := cam.global_position
	if Engine.get_process_frames() % 8 == 3:
		_thin_far(p)
	var here := Vector2i(floori(p.x / SQUARE), floori(p.z / SQUARE))
	var reach := ceili(_range / SQUARE)
	var best := Vector2i.MAX
	var best_d := _range + SQUARE * 0.7
	for j in range(-reach, reach + 1):
		for i in range(-reach, reach + 1):
			var key := here + Vector2i(i, j)
			if _built.has(key):
				continue
			var d := ((Vector2(key) + Vector2(0.5, 0.5)) * SQUARE).distance_to(Vector2(p.x, p.z))
			if d < best_d:
				best_d = d
				best = key
	if best != Vector2i.MAX and (Engine.get_process_frames() % 2 == 1 or terrain.style != Terrain.Style.FOREST):
		_build(best, true)
	if _built.size() > 140:
		for key: Vector2i in _built.keys():
			if ((Vector2(key) + Vector2(0.5, 0.5)) * SQUARE).distance_to(Vector2(p.x, p.z)) > _range * 1.8:
				_drop(key)


## Ten Stitches on the Laptop preset: a steep hillside shows several times the plants flat ground does, so the squares
## further off draw only part of theirs (they're in no order, _build shuffles them). All of them within THIN_FROM.
const THIN_FROM := 16.0
const THIN_TO := 40.0
const THIN_LEFT := 0.35

func _thins() -> bool:
	return Graphics.laptop and terrain.is_stitches()


func _thin_far(p: Vector3) -> void:
	var thin := _thins()
	for key: Vector2i in _built:
		var mi: MultiMeshInstance3D = _built[key].mi
		if mi == null:
			continue
		var n := mi.multimesh.instance_count
		var want := n
		if thin:
			# to the square's nearest corner or side
			var x := clampf(p.x, key.x * SQUARE, (key.x + 1) * SQUARE) - p.x
			var z := clampf(p.z, key.y * SQUARE, (key.y + 1) * SQUARE) - p.z
			want = ceili(n * lerpf(1.0, THIN_LEFT, smoothstep(THIN_FROM, THIN_TO, sqrt(x * x + z * z) + SQUARE * 0.35)))
		if mi.multimesh.visible_instance_count != want and (mi.multimesh.visible_instance_count >= 0 or want != n):
			mi.multimesh.visible_instance_count = want


## The same plants in no order, so that any first part of them is spread over the whole square.
func _shuffle(xf: Array[Transform3D], tint: PackedColorArray, cells: PackedColorArray, rng: RandomNumberGenerator) -> void:
	for k in range(xf.size() - 1, 0, -1):
		var q := rng.randi_range(0, k)
		var a := xf[k]
		xf[k] = xf[q]
		xf[q] = a
		var b := tint[k]
		tint[k] = tint[q]
		tint[q] = b
		b = cells[k]
		cells[k] = cells[q]
		cells[q] = b


func _drop(key: Vector2i) -> void:
	if _built[key].mi:
		_built[key].mi.queue_free()
	_built.erase(key)


func _drop_all() -> void:
	for key: Vector2i in _built.keys():
		_drop(key)


## Changes when the ground or the painting in this square does.
func _signature(key: Vector2i) -> int:
	var i0 := clampi(int(key.x * SQUARE + Terrain.HALF), 0, Terrain.N - 1)
	var j0 := clampi(int(key.y * SQUARE + Terrain.HALF), 0, Terrain.N - 1)
	var i1 := clampi(i0 + int(SQUARE) + 1, 0, Terrain.N)
	var j1 := clampi(j0 + int(SQUARE) + 1, 0, Terrain.N)
	var h := hash(_wild())
	for j in range(j0, j1):
		h = hash([h, terrain.heights.slice(j * Terrain.N + i0, j * Terrain.N + i1), terrain.dirt.slice(j * Terrain.N + i0, j * Terrain.N + i1)])
	var painted: Dictionary = terrain.editor_data.get(KEY, {})
	if not painted.is_empty():
		for j in range(j0 / 2, j1 / 2 + 1):
			for i in range(i0 / 2, i1 / 2 + 1):
				h = hash([h, painted.get(j * PLOTS + i, 0)])
	return h


## Ridden dirt within ~0.9 m (a plant here would spread over the tread).
func _by_tread(x: float, z: float) -> bool:
	const OFFSETS := [Vector2(0.9, 0), Vector2(-0.9, 0), Vector2(0, 0.9), Vector2(0, -0.9), Vector2(0.6, 0.6), Vector2(-0.6, 0.6), Vector2(0.6, -0.6), Vector2(-0.6, -0.6)]
	for o: Vector2 in OFFSETS:
		var i := clampi(roundi(x + o.x + Terrain.HALF), 0, Terrain.N - 1)
		var j := clampi(roundi(z + o.y + Terrain.HALF), 0, Terrain.N - 1)
		if terrain.dirt[j * Terrain.N + i] > 0.5:
			return true
	return false


func _build(key: Vector2i, stream := false) -> void:
	var deadline := Time.get_ticks_usec() + SLICE_US
	var sig := _signature(key)
	if _built.has(key):
		_drop(key)
	var xf: Array[Transform3D] = []
	var tint := PackedColorArray()
	var cells := PackedColorArray()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var painted: Dictionary = terrain.editor_data.get(KEY, {})
	var wild := _wild()
	var n := int(SQUARE / STEP)
	var orig := terrain._original_heights
	for j in n:
		if stream and Time.get_ticks_usec() >= deadline:
			_streaming = true
			var cancelled: bool = await _resume_square
			_streaming = false
			if cancelled:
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
			var grow := int(painted.get(plot_at(x, z), Grow.NATURAL)) if not painted.is_empty() else Grow.NATURAL
			if grow == Grow.NONE or (grow == Grow.NATURAL and not wild):
				continue
			var pn := _patch.get_noise_2d(x, z)
			if grow == Grow.NATURAL and r1 > lerpf(0.1, 0.85, smoothstep(-0.2, 0.2, pn)):
				continue
			var idx := roundi(z + Terrain.HALF) * Terrain.N + roundi(x + Terrain.HALF)
			var d := terrain.dirt[idx]
			if d > 0.3 or (d > 0.05 and r2 < 0.4):
				continue
			if _by_tread(x, z):
				continue                      # (its leaves would hang over the trail)
			var y := terrain.get_height(x, z)
			if y < terrain.water_level + 0.5:
				continue
			if Terrain.career_map != "" and not CareerLand.grows(x, z, false):
				continue                      # (the town, the clear-cut, mud season)
			if grow == Grow.NATURAL and absf(terrain.heights[idx] - orig[idx] + Terrain.CLEAR_SINK) < 0.004:
				continue                      # the Clear brush was here
			var kn := _kind.get_noise_2d(x, z)
			var cell := ForestPlants.LEAFY
			var size := lerpf(0.2, 0.52, r3 * r3) * lerpf(0.8, 1.25, smoothstep(0.0, 0.35, pn))
			var tall := 0.85
			var c := Color(1, 1, 1)
			var pick := r4
			match grow:
				Grow.BUSHES:
					pick = 0.35 + r4 * 0.35
					size *= 1.5
				Grow.SAPLINGS:
					if r1 > 0.2:
						continue
					pick = 0.0
				Grow.GRASS:
					pick = 0.75 + r4 * 0.2
				_:
					pick = r4
			if pick < 0.011 and d < 0.02:
				cell = ForestPlants.SAPLING          # a little pine, knee to head high
				size = lerpf(0.4, 1.0, r3 * r3)
				c = Color(0.78, 0.8, 0.82)
				tall = 2.0
			elif pick < 0.42 + kn * 0.3:
				var g := lerpf(0.75, 1.15, r2)       # yellow-green weeds, the odd rusty one
				c = Color(1.15, 1.0, 0.8) * g if r2 < 0.88 else Color(1.5, 0.72, 0.5)
			elif pick < 0.62:
				cell = ForestPlants.DARK
				size *= 1.15
				c = Color(1, 1, 1) * lerpf(0.8, 1.2, r2)
			elif pick < 0.9:
				cell = ForestPlants.DRY_GRASS if kn > -0.1 else ForestPlants.GREEN_GRASS
				tall = 0.95
				c = Color(1, 1, 1) * lerpf(0.75, 1.1, r2)
			elif pick < 0.925:
				cell = ForestPlants.FERN
				size *= 1.3
				c = Color(0.95, 0.9, 0.8)
			else:
				cell = ForestPlants.TWIGS
				size *= 1.2
				tall = 0.6
			if Terrain.career_map != "":         # (mud season: last year's grass and bare twigs, nothing green)
				var woods := CareerLand.road_off(x, z) > 2.5 and CareerPit._outside(x, z) > 4.0
				var cut := CareerPit._outside(x, z) <= 0.0
				if cut and absf(x - CareerPit.X) > 7.5 and CareerPitScenery._kept(Vector2(x, z)) > 3.5 \
						and CareerLand.road_off(x, z) > 2.5 and CareerPitScenery.clear_of_dig(Vector2(x, z)) and r3 < 0.7:
					cell = ForestPlants.TWIGS            # the cut's thicket: bare birch, popple and raspberry, head high
					size = lerpf(1.1, 1.9, r4)
					tall = 1.35
				elif cell == ForestPlants.LEAFY or cell == ForestPlants.DARK:
					cell = ForestPlants.TWIGS if r2 < 0.55 else ForestPlants.DRY_GRASS
					tall = 1.5 if cell == ForestPlants.TWIGS and woods else 0.8      # (maple whips)
				elif cell == ForestPlants.GREEN_GRASS or cell == ForestPlants.FERN:
					cell = ForestPlants.DRY_GRASS
				if woods and kn > 0.3 and r3 < 0.45:
					cell = ForestPlants.SAPLING          # a stand of spruce and hemlock: green all winter
					size = lerpf(0.45, 1.05, r4)
					tall = 2.0
				if cell == ForestPlants.SAPLING:
					c = Color(0.50, 0.62, 0.56) * lerpf(0.8, 1.05, r2)     # dark blue-green, not lit-through yellow
				if cell != ForestPlants.SAPLING:
					c = (Color(1.0, 0.9, 0.8) if cell == ForestPlants.TWIGS else Color(1.45, 1.35, 2.3)) * lerpf(0.7, 1.1, r2)
					if CareerSeason.dry():       # new grass coming up through the old; twigs with their buds on
						if cell == ForestPlants.DRY_GRASS and r3 < (0.5 if not cut else 0.22):
							cell = ForestPlants.GREEN_GRASS
							c = Color(1.0, 1.05, 0.72) * lerpf(0.8, 1.1, r2)
						elif cell == ForestPlants.TWIGS:
							c = Color(1.06, 0.89, 0.80) * lerpf(0.8, 1.12, r2)
			c.a = 1.0
			var w := size * 1.25
			var b := Basis(Vector3.UP, r1 * 37.0).scaled(Vector3(w, size * tall * 1.25, w))
			xf.append(Transform3D(b, Vector3(x, y - 0.03, z)))
			tint.append(c)
			cells.append(Color(cell.position.x, cell.position.y, cell.size.x, cell.size.y))
	var mi: MultiMeshInstance3D = null
	if not xf.is_empty():
		mi = MultiMeshInstance3D.new()
		if _thins():
			_shuffle(xf, tint, cells, rng)
		mi.multimesh = ForestPlants.multimesh(ForestPlants.cards(), xf, tint, cells)
		mi.visibility_range_end = _range
		mi.visibility_range_end_margin = 10.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	_built[key] = {"mi": mi, "sig": sig}
