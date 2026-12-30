class_name Terrain
extends StaticBody3D
## Procedural rolling grassy hills (513x513 vertices, 1 m spacing, centred on the origin) with
## one looping dirt trail: berms on the turns, gap jumps and tabletops on the straights.
## Supports live sculpting by the trail builder (see build_mode.gd).

const N := 513
const HALF := 256.0
const CHUNK := 64
const WEB_CHUNK := 32
const DS := 0.5                      # trail sample spacing (m)
const SAVE_PATH := "user://terrain_edits.bin"
const SAVE_VERSION := 7
const WORKSHOP_SAVE := 6
const DENSE_SAVE := 4
const PATCH_LIMIT := 12000
## A sparse save is read up to this many cells (Dec 17: the Badlands start map's spine and gap took
## it past PATCH_LIMIT). Saves are still only written sparse up to PATCH_LIMIT, so every version
## can load what this one writes; past it they are written dense, as before.
const PATCH_READ_LIMIT := 60000
## Raised by the start-map builders only (tools/*_line.gd): the map they write ships with the game.
static var patch_write_limit := PATCH_LIMIT
const ROLLER_SAVE := 5
const LEGACY_GREEN_SAVE := 3
const RIDGE_SAVE := 4
const TRAIL_W := 9.0

const SPAWN := Vector2(0.0, 80.0)
const HILL := Vector2(-18.0, -55.0)
const RIDGE_START := Vector2(-175.0, 135.0)
const ROLLER_START := Vector2(172.0, 122.0)
const ROLLER_LENGTH := 108
const ROLLER_RADIUS := 20
# Distance down the lane, crest height, and half width in metres.
const ROLLERS := [
	Vector3(25, 0.78, 4.8), Vector3(39, 1.00, 4.8), Vector3(54, 1.17, 5.4),
	Vector3(70, 1.06, 5.4), Vector3(87, 1.17, 5.8),
]
# Distance along the ridge, height above the runout, and grade at each point.
const RIDGE_PROFILE := [
	Vector3(0, 51, -0.16), Vector3(10, 49, -0.24), Vector3(95, 23, -0.34),
	Vector3(109, 19, 0.08), Vector3(112, 19.25, 0.08), Vector3(116, 13, -0.12),
	Vector3(145, 8, -0.46), Vector3(169, 1, -0.12), Vector3(185, 0, 0),
]

const GRASS := Color(0.31, 0.50, 0.08)
const GRASS_DARK := Color(0.22, 0.40, 0.05)
const DIRT := Color(0.66, 0.50, 0.38)
const DIRT_DARK := Color(0.50, 0.37, 0.25)
const LOAM := Color(0.27, 0.23, 0.18)       # dark grey-brown loam round the trail (day2video3 #9)

enum Tool { RAISE, LOWER, SMOOTH, FLATTEN, TRAIL, ERASE, ROUGHEN, PAINT, CLEAR, RESTORE, PATH, LIP, JUMP, OBJECT, WOOD, SPAWN, BERM, GATE, BLOCKS, FREERIDE, DELETE, PLANTS, LINE, SELECT, NATURE, ROCKS }
## How far Clear sinks untouched ground. The map's own scenery (trees, shrubs, rocks, ferns) hides
## wherever the ground moved more than 3 cm from the generated height, so this clears it: undo,
## saving, co-editing and Restore (which brings it back) all come for free. 5 cm is not felt riding.
const CLEAR_SINK := 0.05

## Map styles. The style travels in the save file (flag STYLE_FLAG), so shared / co-edited /
## backed-up maps load on the right ground; the other style's edits wait in user://maps.
enum Style { GREEN_HILLS, RIDGELANDS, BADLANDS, FOREST }
const STYLE_NAMES := ["Green Hills", "Ridgelands", "Badlands", "Forest"]
const STYLE_KEYS := ["green_hills", "ridgelands", "badlands", "forest"]
const STYLE_FLAG := 8          # the style is stored as (style << 3) in the save's flags byte (8 = Ridgelands)
## Set in saves made since the 2026-12-14 Ridgelands (wider, lower ridges). A Ridgelands save
## without it holds heights edited on the old ridges: loading it moves each edit onto the new
## ground (see _migrate_ridge_edits). Older builds ignore the bit (style is read as & 3).
const RIDGE_GEN2_FLAG := 32
## The map you start on with no save file (a new player, or after a reset of the default map).
## Green Hills before 2026-12-12. Main sets it back to Green Hills for autotests.
static var default_style: int = Style.RIDGELANDS
# Badlands palette: pale clay in bands, grey and tan strata, orange dust stains
const B_CREAM := Color(0.80, 0.72, 0.58)
const B_GREY := Color(0.57, 0.53, 0.46)
const B_TAN := Color(0.76, 0.59, 0.42)
const B_STAIN := Color(0.72, 0.46, 0.25)
# Forest floor: needles, moss, heather, dry grass, rock, lake shore
const F_NEEDLES := Color(0.31, 0.26, 0.18)
const F_MOSS := Color(0.22, 0.32, 0.12)
const F_HEATHER := Color(0.42, 0.30, 0.35)
const F_DRY := Color(0.56, 0.51, 0.30)
const F_ROCK := Color(0.42, 0.41, 0.38)
const F_SHORE := Color(0.60, 0.55, 0.44)
# Ridgelands palette: warm olive grass, orange sandy dirt
const R_GRASS := Color(0.46, 0.55, 0.15)
const R_GRASS_DARK := Color(0.19, 0.31, 0.07)
const R_DIRT := Color(0.80, 0.53, 0.28)
const R_DIRT_DARK := Color(0.64, 0.40, 0.19)
const R_LOAM := Color(0.70, 0.47, 0.26)        # no dark band: grass runs right up to the dirt
## The jump line an untouched Forest map starts with: an ordinary Workshop save (tools/forest_line.gd
## builds it), so everything in it can be edited. Maps that already have edits never get it.
const FOREST_START := "res://assets/maps/forest_line.bin"
const BADLANDS_START := "res://assets/maps/badlands_line.bin"     # (tools/badlands_line.gd, after Download(16))
const START_LINES := {Style.FOREST: FOREST_START, Style.BADLANDS: BADLANDS_START}
var stock := false                # still the map as it came (ground only, or with FOREST_START)
const MAP_STASH := "user://maps/%s.bin"

## Trail control points (x, z), run through a Catmull-Rom spline.
const TRAIL_CTRL := [
	Vector2(24, 104), Vector2(28, 70), Vector2(40, 38), Vector2(36, 6), Vector2(52, -26),
	Vector2(84, -44), Vector2(116, -30), Vector2(128, 6), Vector2(112, 42), Vector2(122, 82),
	Vector2(100, 118), Vector2(60, 130), Vector2(22, 146), Vector2(-22, 140), Vector2(-62, 122),
	Vector2(-96, 96), Vector2(-122, 60), Vector2(-132, 18), Vector2(-118, -22), Vector2(-84, -40),
]

var heights := PackedFloat32Array()
var dirt := PackedFloat32Array()
var _coln := PackedFloat32Array()       # cached colour noise per vertex

var _n_big := FastNoiseLite.new()
var _n_mid := FastNoiseLite.new()
var _n_small := FastNoiseLite.new()
var _n_col := FastNoiseLite.new()

var _chunks := {}                        # Vector2i -> MeshInstance3D
var _dirty := {}
var _mat: ShaderMaterial
var _shape: HeightMapShape3D
var _collision_dirty := false
var _grid := PackedInt32Array()
var _lods := {}
var web_rendering := OS.has_feature("web")
var _chunk_size := CHUNK

var _spawn_h := 0.0
var style: int = Style.GREEN_HILLS
var trail_w := TRAIL_W                    # Ridgelands: narrow ridge singletrack
## Forest: the lake's surface height (MapScenery draws the water); -1e9 = no water.
var water_level := -1e9
const BAD_RELIEF := 48.0
var _b_lo := 0.0
var _b_hi := 1.0
var _b_sub := FastNoiseLite.new()
var _r_ridge := FastNoiseLite.new()
var _r_warp := FastNoiseLite.new()
var _r_spur := FastNoiseLite.new()
var _ridge_legacy := false          # _ridge_raw / _ridgelands_heights: the pre-2026-12-14 ridges
var _seed := 0
var _r_lo := 0.0
var _r_hi := 1.0
var _has_ridge := true
var has_roller_line := false
var editor_data: Dictionary = {}
var _original_heights := PackedFloat32Array()
var _original_dirt := PackedFloat32Array()
var _patch: Dictionary = {}
var _modified: Dictionary = {}
var _sparse_save := true
var _loaded_dense := false
var _editing := false
## Workshop co-editing (CoEdit): while net_collect is on, every cell changed here (not by a
## collaborator) is listed in net_changes for CoEdit to send.
var net_collect := false
var net_changes := {}
var _remote := false
var _trail := PackedVector2Array()
var _jumps: Array = []                   # [s0, type]


func generate(sd: int) -> void:
	_chunk_size = WEB_CHUNK if web_rendering else CHUNK
	collision_layer = 1
	collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.0
	physics_material_override = pm
	style = Style.FOREST if career_map != "" else saved_style()
	if career_map != "":
		CareerSeason.read()
	_seed = sd
	_init_noise(sd)
	_spawn_h = _raw_height(SPAWN.x, SPAWN.y)
	heights.resize(N * N)
	dirt.resize(N * N)
	dirt.fill(0.0)
	_coln.resize(N * N)
	var ridgelands := style == Style.RIDGELANDS
	# Ridgelands / Badlands / Forest: generated ground with a planned trail (no fixed loop)
	var planned := style != Style.GREEN_HILLS
	trail_w = [TRAIL_W, 2.6, 2.4, 2.8][style]
	water_level = -1e9
	if not _load_base_cache(sd, planned):
		for j in N:
			var z := float(j) - HALF
			for i in N:
				var x := float(i) - HALF
				heights[j * N + i] = 0.0 if planned else _base_height(x, z)
				_coln[j * N + i] = _n_col.get_noise_2d(x, z)
		_save_base_cache(sd, planned)
	if ridgelands:
		_ridgelands_heights(sd)
		_extra_trails()
		_carve_trail(_plan_ridge_trail(0, 2.5, 400.0), 120.0, 60.0, 30, true)
	elif style == Style.BADLANDS:
		_badlands_heights(sd)
		# a spine line from the top: no jumps, the Workshop's freeride tools are for building
		_carve_trail(_plan_ridge_trail(0, 4.0, 300.0), 1e9, 1e9, 8)
	elif style == Style.FOREST:
		_forest_heights(sd)
		if career_map != "":
			career_floor = CareerLand.carve(heights, dirt, water_level)
		else:
			_carve_trail(_plan_ridge_trail(0, 0.8, 320.0), 1e9, 1e9, 16)
	else:
		_carve_trail(TRAIL_CTRL)
	var green_heights := heights.duplicate()
	var green_dirt := dirt.duplicate()
	if not planned:
		_carve_ridge()
	_original_heights = heights.duplicate()
	_original_dirt = dirt.duplicate()
	_has_ridge = not planned
	has_roller_line = false
	editor_data = {}
	_modified.clear()
	_sparse_save = true
	_loaded_dense = false
	stock = false
	# (a career map is the game's own: nothing saved is read into it)
	var edited := career_map == "" and _load_edits(green_heights, green_dirt)
	if career_map != "":
		editor_data = {"home": CareerPit.home()}
	elif not _loaded_dense and _modified.is_empty() and editor_data.is_empty() and not has_roller_line:
		stock = true
		if START_LINES.has(style):
			edited = _load_start(green_heights, green_dirt)
	if edited:
		print("terrain: loaded saved trail edits")
	elif not planned:
		_carve_rollers()
	if not _has_ridge:
		_original_heights = green_heights
		_original_dirt = green_dirt
	if has_roller_line:
		var live_heights := heights
		var live_dirt := dirt
		heights = _original_heights
		dirt = _original_dirt
		_carve_rollers()
		_original_heights = heights
		_original_dirt = dirt
		heights = live_heights
		dirt = live_dirt
	if is_tutorial():
		# the tutorial's parts as start flags (Tutorial puts you on them; the start wheel has them too),
		# always the course's own (they move when the course is retuned)
		editor_data["spawns"] = TutorialCourse.start_flags(heights)
		editor_data["home"] = TutorialCourse.home()
	if is_virgin():
		# (also after a Workshop reset, which keeps only the template)
		if not editor_data.has("spawns"):
			editor_data["spawns"] = VIRGIN_STARTS.duplicate(true)
		if not editor_data.has("home"):
			editor_data["home"] = VIRGIN_HOME.duplicate()
	if is_stitches():
		water_level = TenStitches.water()
		TenStitches.fill(editor_data)
	if editor_data.has(TEMPLATE):
		# a flat / hillside project: that is its untouched ground (Restore brings it back), and the
		# generated trail, its jumps and the scenery along them aren't there
		var base := template_ground(str(editor_data[TEMPLATE]))
		_original_heights = base[0]
		_original_dirt = base[1]
		_trail = PackedVector2Array()
		_jumps = []
		_has_ridge = false
	if _loaded_dense:
		_index_saved_changes()
	_fine_sig = 0
	sync_fine()
	_build_mesh()
	_build_collision()
	_dirty.clear()


# ---------------------------------------------------------------- generation

const BASE_CACHE_DIR := "user://cache/terrain"


## The noise ground above is the same every launch but costs ~0.4 s of GDScript (more in the
## browser), so it is kept in user://. The file name holds a fingerprint of 64 points worked
## out fresh with the same functions: change the noise and the old file simply stops matching.
func _base_cache_path(sd: int, planned: bool) -> String:
	var probe := PackedFloat32Array()
	for k in 64:
		var x := float((k * 131 + 7) % N) - HALF
		var z := float((k * 197 + 3) % N) - HALF
		probe.append(0.0 if planned else _base_height(x, z))
		probe.append(_n_col.get_noise_2d(x, z))
	return "%s/base_%d_%d_%d_%d_%08x.bin" % [BASE_CACHE_DIR, style, sd, N, int(planned),
		hash(probe.to_byte_array()) & 0xffffffff]


func _load_base_cache(sd: int, planned: bool) -> bool:
	var path := _base_cache_path(sd, planned)
	if not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	var h := f.get_buffer(N * N * 4).to_float32_array()
	var c := f.get_buffer(N * N * 4).to_float32_array()
	if h.size() != N * N or c.size() != N * N:
		return false
	heights = h
	_coln = c
	return true


func _save_base_cache(sd: int, planned: bool) -> void:
	if DirAccess.make_dir_recursive_absolute(BASE_CACHE_DIR) != OK:
		return
	var path := _base_cache_path(sd, planned)
	var prefix := "base_%d_%d_%d_%d_" % [style, sd, N, int(planned)]
	for old in DirAccess.get_files_at(BASE_CACHE_DIR):
		if old.begins_with(prefix):
			DirAccess.remove_absolute(BASE_CACHE_DIR + "/" + old)
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f:
		f.store_buffer(heights.to_byte_array())
		f.store_buffer(_coln.to_byte_array())


func _init_noise(sd: int) -> void:
	for nz: FastNoiseLite in [_n_big, _n_mid, _n_small, _n_col]:
		nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		nz.fractal_type = FastNoiseLite.FRACTAL_FBM
	_n_big.seed = sd
	_n_big.frequency = 0.0055
	_n_big.fractal_octaves = 4
	_n_mid.seed = sd + 1
	_n_mid.frequency = 0.03
	_n_mid.fractal_octaves = 3
	_n_small.seed = sd + 2
	_n_small.frequency = 0.14
	_n_small.fractal_octaves = 1
	_n_col.seed = sd + 3
	_n_col.frequency = 0.06
	_n_col.fractal_octaves = 2


func _raw_height(x: float, z: float) -> float:
	var h := _n_big.get_noise_2d(x, z) * 22.0
	h += _n_mid.get_noise_2d(x, z) * 1.8
	h += _n_small.get_noise_2d(x, z) * 0.25
	var dx := x - HILL.x
	var dz := z - HILL.y
	h += 30.0 * exp(-(dx * dx + dz * dz) / (2.0 * 48.0 * 48.0))
	h += absf(_n_mid.get_noise_2d(x * 2.0 + 300.0, z * 2.0)) * 3.0 * exp(-(dx * dx + dz * dz) / (2.0 * 60.0 * 60.0))
	return h


func _base_height(x: float, z: float) -> float:
	var h := _raw_height(x, z)
	var dx := x - SPAWN.x
	var dz := z - SPAWN.y
	var w := 1.0 - smoothstep(8.0, 30.0, sqrt(dx * dx + dz * dz))
	return lerpf(h, _spawn_h + _n_small.get_noise_2d(x, z) * 0.2, w * 0.9)


# ---------------------------------------------------------------- Badlands

## Bare clay badlands (videos 16 / 17): sharp ridged spines and knife-edge crests over broad flat
## washes, faint terraces (strata), and fluted faces where rain cuts grooves down the fall line.
## No edge falloff: MapScenery carries the same ground on out to the horizon (far_height).
func _badlands_setup(sd: int) -> void:
	_r_ridge.seed = sd + 21
	_r_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_r_ridge.frequency = 0.0055
	_r_ridge.fractal_octaves = 1
	_r_warp.seed = sd + 22
	_r_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_warp.fractal_type = FastNoiseLite.FRACTAL_FBM
	_r_warp.frequency = 0.004
	_r_warp.fractal_octaves = 2
	_b_sub.seed = sd + 23
	_b_sub.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_b_sub.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_b_sub.frequency = 0.02
	_b_sub.fractal_octaves = 1


func _badlands_raw(x: float, z: float) -> float:
	var wx := x + _r_warp.get_noise_2d(x, z) * 45.0
	var wz := z + _r_warp.get_noise_2d(x + 517.0, z - 211.0) * 45.0
	var main := _r_ridge.get_noise_2d(wx, wz)
	# side spines only on the flanks, none on the wash floors or the very crest
	var flank := smoothstep(-0.5, 0.4, main) * (1.0 - smoothstep(0.85, 1.0, main))
	return main + 0.3 * flank * _b_sub.get_noise_2d(wx, wz) + 0.3 * _n_big.get_noise_2d(x, z)


## 0..1 noise -> height: squared (sharp tops, wide flat washes) with soft terrace steps.
func _badlands_shape(t: float) -> float:
	var s := pow(clampf(t, 0.0, 1.15), 1.5)
	var st := s * 9.0
	var terr := (floorf(st) + smoothstep(0.25, 0.75, st - floorf(st))) / 9.0
	return lerpf(s, terr, 0.35) * BAD_RELIEF


func _badlands_heights(sd: int) -> void:
	_badlands_setup(sd)
	var lo := INF
	var hi := -INF
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var h := _badlands_raw(float(i) - HALF, z)
			heights[j * N + i] = h
			lo = minf(lo, h)
			hi = maxf(hi, h)
	_b_lo = lo
	_b_hi = maxf(hi, lo + 0.001)
	for k in N * N:
		heights[k] = _badlands_shape((heights[k] - _b_lo) / (_b_hi - _b_lo))
	heights = _blur2d(heights, N, 2, 2)      # rounded hummocks; the spines stay as crisp ridges
	# flutes: ribs and grooves running straight down the steep faces
	var src := heights.duplicate()
	var flute := FastNoiseLite.new()
	flute.seed = sd + 24
	flute.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	flute.frequency = 1.0
	flute.fractal_octaves = 1
	for j in range(1, N - 1):
		for i in range(1, N - 1):
			var k := j * N + i
			var gx := src[k + 1] - src[k - 1]
			var gz := src[k + N] - src[k - N]
			var slope := sqrt(gx * gx + gz * gz) * 0.5
			if slope < 0.45:
				continue
			var dn := Vector2(gx, gz) / (slope * 2.0)
			var q := Vector2(float(i), float(j))
			var along := q.dot(dn)
			var across := q.dot(Vector2(-dn.y, dn.x))
			var rib := 1.0 - absf(flute.get_noise_2d(along * 0.05, across * 0.42))
			heights[k] += (rib - 0.62) * 1.1 * smoothstep(0.45, 1.3, slope)
	for j in N:
		var z := float(j) - HALF
		for i in N:
			heights[j * N + i] += _n_small.get_noise_2d(float(i) - HALF, z) * 0.12


static func badlands_color(y: float, v: float, slope: float) -> Color:
	var band := y / 6.5 + v * 0.8
	var f := band - floorf(band)
	var c := B_CREAM
	c = c.lerp(B_GREY, smoothstep(0.0, 0.1, f) * (1.0 - smoothstep(0.22, 0.34, f)) * 0.85)
	c = c.lerp(B_TAN, smoothstep(0.6, 0.68, f) * (1.0 - smoothstep(0.8, 0.9, f)) * 0.7)
	c = c.lerp(B_STAIN, smoothstep(0.35, 0.75, v) * (1.0 - slope) * 0.35)
	return c.lerp(B_GREY.darkened(0.15), slope * 0.25)


# ---------------------------------------------------------------- Forest

## Pine-forested hills falling east to a lake (videos 14 / 15): rolling ridges and spurs, the
## lowest fifth of the ground is under water, with a steepened shore. The trail is planned from
## the top summit down towards the water (it never enters it).
func _forest_setup(sd: int) -> void:
	_r_ridge.seed = sd + 31
	_r_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_r_ridge.frequency = 0.006
	_r_ridge.fractal_octaves = 2


func _forest_raw(x: float, z: float) -> float:
	var h := _n_big.get_noise_2d(x * 0.8, z * 0.8) * 24.0
	h += _r_ridge.get_noise_2d(x, z) * 9.0
	h += _n_mid.get_noise_2d(x, z) * 2.0
	# high ground in the west, falling away east to the lake
	h += 50.0 * (1.0 - smoothstep(-280.0, 320.0, x + z * 0.35))
	return h


func _forest_shore(h: float) -> float:
	var d := water_level + 1.0 - h
	return h - d * 0.8 if d > 0.0 else h


func _forest_heights(sd: int) -> void:
	_forest_setup(sd)
	for j in N:
		var z := float(j) - HALF
		for i in N:
			heights[j * N + i] = _forest_raw(float(i) - HALF, z)
	var sorted := heights.duplicate()
	sorted.sort()
	water_level = sorted[int(sorted.size() * 0.2)]
	for k in N * N:
		heights[k] = _forest_shore(heights[k])
	for j in N:
		var z := float(j) - HALF
		for i in N:
			heights[j * N + i] += _n_small.get_noise_2d(float(i) - HALF, z) * 0.25


func forest_color(y: float, v: float, v2: float, slope: float) -> Color:
	var c := F_NEEDLES.lerp(F_MOSS, smoothstep(-0.55, 0.3, v))
	c = c.lerp(F_HEATHER, smoothstep(0.4, 0.7, v2) * 0.35)
	c = c.lerp(F_DRY, smoothstep(0.35, 0.7, -v2) * 0.55)
	c = c.lerp(F_ROCK, smoothstep(0.55, 0.9, slope) * 0.6)
	if y < water_level + 1.6:
		c = c.lerp(F_SHORE, smoothstep(water_level + 1.6, water_level + 0.4, y))
		if y < water_level:
			c = c.lerp(F_SHORE.darkened(0.45), smoothstep(water_level, water_level - 3.0, y))
	return c


## Ground beyond the map edge for the distant scenery (MapScenery's vista ring).
func far_height(x: float, z: float) -> float:
	if is_virgin():
		return virgin_far(x, z)
	if is_stitches():
		return TenStitches.far_height(self, x, z)
	match style:
		Style.BADLANDS:
			return _badlands_shape((_badlands_raw(x, z) - _b_lo) / (_b_hi - _b_lo))
		Style.FOREST:
			return _forest_shore(_forest_raw(x, z))
		Style.RIDGELANDS:
			# the same ridges on past the edge, at the height the map's edge eases down to
			# (MapScenery's vista ring can grow them back toward full height further out)
			var t := clampf((_ridge_raw(x, z) - _r_lo) / maxf(_r_hi - _r_lo, 0.001), 0.0, 1.0)
			return pow(t, 1.5) * RIDGE_RELIEF * 0.35
	return 0.0


# ---------------------------------------------------------------- Ridgelands

## Big sweeping grass ridges: one broad ridged-noise layer for the main ridgelines, a finer one
## for the spurs (and the gullies between them) running down their flanks, domain-warped so they
## wander, lightly blurred so crests stay defined but round. Steep faces get bare dirt scars.
## The ridge field before scaling (also used past the map edge, see far_height).
func _ridge_raw(x: float, z: float) -> float:
	if _ridge_legacy:
		var lx := x + _r_warp.get_noise_2d(x, z) * 60.0
		var lz := z + _r_warp.get_noise_2d(x + 517.0, z - 211.0) * 60.0
		var lm := _r_ridge.get_noise_2d(lx, lz)
		var lf := smoothstep(-0.6, 0.2, lm) * (1.0 - smoothstep(0.75, 1.0, lm))
		return lm + 0.28 * lf * _r_spur.get_noise_2d(lx, lz) + 0.35 * _n_big.get_noise_2d(x, z)
	var wx := x + _r_warp.get_noise_2d(x, z) * 75.0
	var wz := z + _r_warp.get_noise_2d(x + 517.0, z - 211.0) * 75.0
	# ridged noise has knife crests: round them off (a soft max near the top) so the ridges are
	# broad shoulders rather than peaks
	var main := _r_ridge.get_noise_2d(wx, wz)
	main = main - 0.22 * smoothstep(0.35, 1.0, main) * (main - 0.35)
	# spurs only on the flanks: strongest part-way down, none on the valley floors
	var flank := smoothstep(-0.6, 0.2, main) * (1.0 - smoothstep(0.75, 1.0, main))
	return main + 0.2 * flank * _r_spur.get_noise_2d(wx, wz) + 0.35 * _n_big.get_noise_2d(x, z)


const RIDGE_RELIEF := 58.0        # (95 until 2026-12-14; user: "wider, less tall")

func _ridgelands_noise(sd: int) -> void:
	_r_ridge.seed = sd + 11
	_r_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_r_ridge.frequency = 0.0027 if _ridge_legacy else 0.0019    # broad ridges: ~525 m apart (was 0.0027)
	_r_ridge.fractal_octaves = 1
	_r_warp.seed = sd + 12
	_r_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_warp.fractal_type = FastNoiseLite.FRACTAL_FBM
	_r_warp.frequency = 0.0035 if _ridge_legacy else 0.0026
	_r_warp.fractal_octaves = 2
	var spur := _r_spur
	spur.seed = sd + 13
	spur.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	spur.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	spur.frequency = 0.0095 if _ridge_legacy else 0.0075
	spur.fractal_octaves = 2


func _ridgelands_heights(sd: int) -> void:
	_ridgelands_noise(sd)
	var lo := INF
	var hi := -INF
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			var h := _ridge_raw(x, z)
			heights[j * N + i] = h
			lo = minf(lo, h)
			hi = maxf(hi, h)
	_r_lo = lo
	_r_hi = hi
	for k in N * N:
		var t := clampf((heights[k] - lo) / maxf(hi - lo, 0.001), 0.0, 1.0)   # (float32 rounding can dip below lo)
		# valleys open out wide and flat-bottomed, the climb gets steeper toward the top
		heights[k] = pow(t, 1.3) * 95.0 if _ridge_legacy else pow(t, 1.5) * RIDGE_RELIEF
	heights = _blur2d(heights, N, 2, 2) if _ridge_legacy else _blur2d(heights, N, 3, 3)
	# the map edge: ease the ground down so the hills fall away into the haze instead of ending
	# in a cut-off cliff
	for j in N:
		for i in N:
			var e := mini(mini(i, j), mini(N - 1 - i, N - 1 - j))
			var k := smoothstep(0.0, 70.0, float(e))
			heights[j * N + i] = lerpf(heights[j * N + i] * 0.35, heights[j * N + i], k)
	# the ground between the ridges: rolling knolls and hollows, and gullies cut down the flanks
	# (deepest part-way down a slope, none on the crests or the valley floors)
	var roll := FastNoiseLite.new()
	roll.seed = sd + 15
	roll.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	roll.fractal_type = FastNoiseLite.FRACTAL_FBM
	roll.frequency = 0.011
	roll.fractal_octaves = 3
	var gully := FastNoiseLite.new()
	gully.seed = sd + 16
	gully.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	gully.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	gully.frequency = 0.011
	gully.fractal_octaves = 2
	var base := heights.duplicate()
	var detail := PackedFloat32Array()
	detail.resize(N * N)
	for j in range(1, N - 1 if not _ridge_legacy else 1):     # (none on the old ridges)
		var z := float(j) - HALF
		for i in range(1, N - 1):
			var x := float(i) - HALF
			var k := j * N + i
			var gx := (base[k + 1] - base[k - 1]) * 0.5
			var gz := (base[k + N] - base[k - N]) * 0.5
			var slope := sqrt(gx * gx + gz * gz)
			var mid := smoothstep(0.08, 0.3, slope) * (1.0 - smoothstep(0.75, 0.95, base[k] / RIDGE_RELIEF))
			# gullies run down the fall line: stretch the noise along the slope
			var dn := Vector2(gx, gz) / slope if slope > 0.01 else Vector2.RIGHT
			var q := Vector2(x, z)
			var g := gully.get_noise_2d(q.dot(dn) * 0.35, q.dot(Vector2(-dn.y, dn.x)))
			detail[k] = roll.get_noise_2d(x, z) * 2.2 * (1.0 - 0.6 * mid) - smoothstep(0.35, 1.0, g) * 2.6 * mid
	# soft-sided: gullies are rounded swales, not cracks
	detail = _blur2d(detail, N, 2, 2)
	for k in N * N:
		heights[k] += detail[k]
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			heights[j * N + i] += _n_mid.get_noise_2d(x, z) * 0.9 + _n_small.get_noise_2d(x, z) * 0.25
	if _ridge_legacy:
		return           # only the old shape is needed (_migrate_ridge_edits)
	# bare scars where the grass can't hold on: the steepest faces, in patches
	var scar := FastNoiseLite.new()
	scar.seed = sd + 14
	scar.frequency = 0.03
	scar.fractal_octaves = 3
	for j in range(1, N - 1):
		for i in range(1, N - 1):
			var k := j * N + i
			var gx := heights[k + 1] - heights[k - 1]
			var gz := heights[k + N] - heights[k - N]
			var slope := sqrt(gx * gx + gz * gz) * 0.5
			# streaks run down the fall line: sample the patch noise stretched along the slope
			var dn := Vector2(gx, gz).normalized() if slope > 0.01 else Vector2.RIGHT
			var q := Vector2(float(i), float(j))
			var along := q.dot(dn) * 0.25
			var across := q.dot(Vector2(-dn.y, dn.x))
			var patch := smoothstep(0.3, 0.6, scar.get_noise_2d(along, across))
			dirt[k] = smoothstep(0.5, 0.85, slope) * patch * 0.8     # (0.8..1.15 on the old, steeper ridges)


## Thin trails straight down the spines of the other peaks (the main one is carved after).
func _extra_trails() -> void:
	var keep_w := trail_w
	trail_w = 2.0
	for peak in range(1, 5):
		var c := _plan_ridge_trail(peak, 8.0, 150.0)
		if c.size() >= 6:
			_carve_trail(c, 1e9, 1e9, 10)
	trail_w = keep_w
	_jumps.clear()


## Box blur of a w*w grid (r cells, `passes` times), sliding sums so it's O(cells).
static func _blur2d(a: PackedFloat32Array, w: int, r: int, passes: int) -> PackedFloat32Array:
	var tmp := PackedFloat32Array()
	tmp.resize(w * w)
	var inv := 1.0 / float(2 * r + 1)
	for _p in passes:
		for j in w:
			var row := j * w
			var acc := 0.0
			for d in range(-r, r + 1):
				acc += a[row + clampi(d, 0, w - 1)]
			for i in w:
				tmp[row + i] = acc * inv
				acc += a[row + mini(i + r + 1, w - 1)] - a[row + maxi(i - r, 0)]
		for i in w:
			var acc := 0.0
			for d in range(-r, r + 1):
				acc += tmp[clampi(d, 0, w - 1) * w + i]
			for j in w:
				a[j * w + i] = acc * inv
				acc += tmp[mini(j + r + 1, w - 1) * w + i] - tmp[maxi(j - r, 0) * w + i]
	return a


## A* over a 4 m grid that likes ridge crests and going downhill: from the highest summit to a
## low point far away. Returns control points for the trail spline.
class RidgePlanner extends AStar2D:
	var h := PackedFloat32Array()
	var crest := PackedFloat32Array()
	var crest_w := 2.5

	func _compute_cost(a: int, b: int) -> float:
		var d := get_point_position(a).distance_to(get_point_position(b))
		var grade := (h[b] - h[a]) / d
		var c := d * (1.0 + crest_w * (1.0 - crest[b]))  # likes crests (low weight: contours round knobs)
		if grade > 0.0:
			c += d * grade * 120.0                                # climbing
		else:
			c += d * 200.0 * pow(maxf(-grade - 0.22, 0.0), 2.0)   # steeper than ~12 deg
		return c

	func _estimate_cost(a: int, b: int) -> float:
		return get_point_position(a).distance_to(get_point_position(b))


## `peak`: which summit to start from (0 = highest; others are local tops >= 110 m apart).
func _plan_ridge_trail(peak := 0, crest_w := 2.5, min_dist := 260.0) -> Array:
	const C := 4                      # grid step (m)
	var w := (N - 1) / C + 1          # 129
	var pl := RidgePlanner.new()
	pl.crest_w = crest_w
	pl.h.resize(w * w)
	for cj in w:
		for ci in w:
			pl.h[cj * w + ci] = heights[cj * C * N + ci * C]
	# crest: how far a cell stands above its 20 m surroundings, 0..1
	var blur := _blur2d(pl.h.duplicate(), w, 5, 2)
	pl.crest.resize(w * w)
	for k in w * w:
		pl.crest[k] = clampf((pl.h[k] - blur[k]) / 3.0, 0.0, 1.0)
	var margin := 12                  # cells (48 m) off the map edge
	var cells: Array[int] = []
	for cj in range(margin, w - margin):
		for ci in range(margin, w - margin):
			var k := cj * w + ci
			if pl.h[k] < water_level + 1.0:
				continue                  # Forest: keep the trail out of the lake
			pl.add_point(k, Vector2(ci * C, cj * C))
			cells.append(k)
	cells.sort_custom(func(a: int, b: int) -> bool: return pl.h[a] > pl.h[b])
	var peaks: Array[int] = []
	for k in cells:
		if peaks.size() > peak:
			break
		var far := true
		for q in peaks:
			if pl.get_point_position(q).distance_to(pl.get_point_position(k)) < 110.0:
				far = false
				break
		if far:
			peaks.append(k)
	if peaks.size() <= peak:
		return []
	var start: int = peaks[peak]
	for cj in range(margin, w - margin):
		for ci in range(margin, w - margin):
			var k := cj * w + ci
			if not pl.has_point(k):
				continue
			for o: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]:
				var x := ci + o.x
				var y := cj + o.y
				if x >= margin and y >= margin and x < w - margin and y < w - margin and pl.has_point(y * w + x):
					pl.connect_points(k, y * w + x)
	var sp := pl.get_point_position(start)
	# end candidates: the lowest ground in each 64 m block far enough away; keep the route that
	# climbs least (a trail that has to cross a valley to reach its end climbs out of it)
	var best_in := {}
	for k: int in pl.get_point_ids():
		var pos := pl.get_point_position(k)
		if pos.distance_to(sp) < min_dist:
			continue
		var cell := Vector2i(int(pos.x / 64.0), int(pos.y / 64.0))
		if not best_in.has(cell) or pl.h[k] < pl.h[best_in[cell]]:
			best_in[cell] = k
	var cands: Array = best_in.values()
	cands.sort_custom(func(a: int, b: int) -> bool: return pl.h[a] < pl.h[b])
	var path := PackedVector2Array()
	var best_score := INF
	for goal: int in cands.slice(0, 8):
		var ids := pl.get_id_path(start, goal)
		var climb := 0.0
		for k in range(1, ids.size()):
			climb += maxf(pl.h[ids[k]] - pl.h[ids[k - 1]], 0.0)
		var drop := pl.h[start] - pl.h[goal]
		var score := climb * 4.0 - drop - ids.size() * C * 0.05
		if score < best_score:
			best_score = score
			path = pl.get_point_path(start, goal)
	# every other grid point, relaxed so the 4 m grid's zig-zags go
	var pts: Array[Vector2] = []
	for k in range(0, path.size(), 2):
		pts.append(path[k] - Vector2(HALF, HALF))
	if path.size() > 0 and (path.size() - 1) % 2 != 0:
		pts.append(path[path.size() - 1] - Vector2(HALF, HALF))
	for _p in 4:
		var nx := pts.duplicate()
		for k in range(1, pts.size() - 1):
			nx[k] = pts[k] * 0.5 + (pts[k - 1] + pts[k + 1]) * 0.25
		pts = nx
	print("ridgelands: trail from peak %d, %d pts" % [peak, pts.size()])
	return pts


static func _cr(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _sample_trail(c: Array) -> void:
	var dense := PackedVector2Array()
	for k in c.size() - 1:
		var p0: Vector2 = c[maxi(k - 1, 0)]
		var p1: Vector2 = c[k]
		var p2: Vector2 = c[k + 1]
		var p3: Vector2 = c[mini(k + 2, c.size() - 1)]
		for s in 120:
			dense.append(_cr(p0, p1, p2, p3, float(s) / 120.0))
	dense.append(c[c.size() - 1])
	_trail = PackedVector2Array([dense[0]])
	var need := DS
	for k in range(1, dense.size()):
		var a := dense[k - 1]
		var b := dense[k]
		var seg := a.distance_to(b)
		if seg < 1e-6:
			continue
		var pos := 0.0
		while seg - pos >= need:
			pos += need
			_trail.append(a.lerp(b, pos / seg))
			need = DS
		need -= seg - pos


func _jump_h(s: float) -> float:
	for jd: Array in _jumps:
		var u: float = s - jd[0]
		if u < 0.0 or u > 22.0:
			continue
		if jd[1] == 0:
			# gap jump: kicker, dug gap, landing
			if u < 5.0:
				return 1.7 * pow(u / 5.0, 1.7)
			if u < 10.0:
				return lerpf(1.7, -0.5, smoothstep(5.0, 6.0, u)) + 1.9 * smoothstep(9.0, 10.0, u)
			return 1.4 * (1.0 - smoothstep(10.5, 21.0, u))
		else:
			# tabletop
			if u < 5.0:
				return 1.4 * pow(u / 5.0, 1.6)
			if u < 12.0:
				return 1.4
			return 1.4 * (1.0 - smoothstep(12.0, 21.0, u))
	return 0.0


## `jump_gap`: metres between generated jumps; `smooth_r`: how far (samples) the trail's height is
## averaged, i.e. how much it cuts humps and fills dips.
func _carve_trail(ctrl: Array, jump_gap := 55.0, first_jump := 45.0, smooth_r := 24, flow := false) -> void:
	_sample_trail(ctrl)
	var m := _trail.size()
	var tang := PackedVector2Array()
	tang.resize(m)
	for k in m:
		tang[k] = (_trail[mini(k + 1, m - 1)] - _trail[maxi(k - 1, 0)]).normalized()
	var curv := PackedFloat32Array()
	curv.resize(m)
	for k in m:
		var n := Vector2(-tang[k].y, tang[k].x)
		var kv := (tang[mini(k + 1, m - 1)] - tang[maxi(k - 1, 0)]) / (2.0 * DS)
		curv[k] = kv.dot(n)
	curv = _smooth(curv, 12, 2)
	var ht := PackedFloat32Array()
	ht.resize(m)
	for k in m:
		ht[k] = get_height(_trail[k].x, _trail[k].y)
	ht = _smooth(ht, smooth_r, 3)
	if flow:
		ht = _flow_profile(ht)
	_jumps.clear()
	var s := first_jump
	var jt := 0
	while s < m * DS - 40.0:
		var straight := true
		for k in range(int(s / DS), mini(int((s + 24.0) / DS), m)):
			if absf(curv[k]) > 0.025:
				straight = false
				break
		if straight:
			_jumps.append([s, jt % 2])
			jt += 1
			s += jump_gap
		else:
			s += 6.0
	var best_d := PackedFloat32Array()
	best_d.resize(N * N)
	best_d.fill(1e9)
	var best_k := PackedInt32Array()
	best_k.resize(N * N)
	best_k.fill(-1)
	var best_lat := PackedFloat32Array()
	best_lat.resize(N * N)
	const RAD := 10
	for k in m:
		var p := _trail[k]
		var nrm := Vector2(-tang[k].y, tang[k].x)
		var ci := int(round(p.x + HALF))
		var cj := int(round(p.y + HALF))
		for dj in range(-RAD, RAD + 1):
			var j := cj + dj
			if j < 0 or j >= N:
				continue
			var dz := float(j) - HALF - p.y
			for di in range(-RAD, RAD + 1):
				var i := ci + di
				if i < 0 or i >= N:
					continue
				var dx := float(i) - HALF - p.x
				var d2 := dx * dx + dz * dz
				var idx := j * N + i
				if d2 < best_d[idx]:
					best_d[idx] = d2
					best_k[idx] = k
					best_lat[idx] = dx * nrm.x + dz * nrm.y
	var core := trail_w * 0.5
	var dirt_edge := 2.5 if trail_w >= TRAIL_W else 0.5      # Ridgelands: a crisp narrow ribbon
	var ri := core + 7.0
	var banks := PackedInt32Array()
	for idx in N * N:
		var k := best_k[idx]
		if k < 0:
			continue
		var lat := best_lat[idx]
		var al := absf(lat)
		if (k == 0 or k == m - 1) and (style == Style.BADLANDS or style == Style.FOREST):
			al = sqrt(best_d[idx])       # past the ends: real distance, not the sideways offset
		if al > ri:
			continue
		var kc := curv[k]
		var berm := 0.0
		if absf(kc) > 0.004:
			var u := -lat * signf(kc)   # positive on the outside of the turn
			var bh := clampf(absf(kc) * 26.0, 0.0, 1.8)
			berm = bh * smoothstep(-0.5, core + 1.0, u) * (1.0 - smoothstep(core + 2.0, core + 6.0, u))
		var target := ht[k] + _jump_h(k * DS) + berm
		var blend := 1.0 - smoothstep(core + 0.5, ri, al)
		heights[idx] = lerpf(heights[idx], target, blend)
		# soft ~2.5-3 m ramp: the ground shader cuts a crisp edge at dirt ~0.56 (a steep ramp follows the 1 m triangles)
		dirt[idx] = maxf(dirt[idx], 1.0 - smoothstep(core - 0.5, core + dirt_edge, al))   # (keeps any scars)
		if al > core + 0.3:
			banks.append(idx)
	if style == Style.BADLANDS or style == Style.FOREST:
		_limit_banks(banks)


## Where the trail passes close to itself at another height (a switchback under its own start)
## the cells beside each pass are shaped to different levels: soften those walls to <= 45 deg.
## Only the banks move, never the tread. (New maps only: Green Hills / Ridgelands saves are
## diffs against their generator, which must not change.)
func _limit_banks(banks: PackedInt32Array) -> void:
	for _pass in 12:
		for idx in banks:
			var i := idx % N
			var j := idx / N
			if i < 1 or j < 1 or i > N - 2 or j > N - 2:
				continue
			var lo := minf(minf(heights[idx - 1], heights[idx + 1]), minf(heights[idx - N], heights[idx + N]))
			var hi := maxf(maxf(heights[idx - 1], heights[idx + 1]), maxf(heights[idx - N], heights[idx + N]))
			var h := heights[idx]
			if hi - 1.0 > lo + 1.0:
				heights[idx] = 0.5 * (lo + hi)
			else:
				heights[idx] = clampf(h, hi - 1.0, lo + 1.0)


## Ridgelands trail heights: never uphill, and the drop gathered into steeper rolls so there are
## long flat runs between them.
const FLOW_SEG := 48.0          # m per flat + roll
const FLOW_FLAT := 0.6          # share of each segment that's (nearly) flat, at most
const FLOW_MAX := 0.38          # steepest grade in a roll
const FLOW_DEV := 3.5           # most the trail may sit above / below the (smoothed) ground
static func _flow_profile(ht: PackedFloat32Array) -> PackedFloat32Array:
	var m := ht.size()
	if m < 4:
		return ht
	# monotone: halfway between "cut every hump" (running min) and "fill every dip" (running max
	# from the bottom), so it stays near the ground
	var lo := ht.duplicate()
	var hi := ht.duplicate()
	for k in range(1, m):
		lo[k] = minf(lo[k], lo[k - 1])
	for k in range(m - 2, -1, -1):
		hi[k] = maxf(hi[k], hi[k + 1])
	var mono := PackedFloat32Array()
	mono.resize(m)
	for k in m:
		mono[k] = 0.5 * (lo[k] + hi[k])
	# terraces: each segment keeps its start / end height, but its drop happens in the last part
	var seg := int(FLOW_SEG / DS)
	var out := mono.duplicate()
	var a := 0
	while a < m - 1:
		var b := mini(a + seg, m - 1)
		if m - 1 - b < seg / 2:
			b = m - 1
		var drop := mono[a] - mono[b]
		var length := float(b - a) * DS
		# the roll: steep enough to gather the drop, never past ~FLOW_MAX at its steepest
		var roll := clampf(drop * 1.5 / FLOW_MAX / maxf(length, 1.0), 1.0 - FLOW_FLAT, 1.0)
		for k in range(a, b + 1):
			var u := float(k - a) / float(maxi(b - a, 1))
			var f := u if roll >= 0.999 else 0.1 * u + 0.9 * smoothstep(1.0 - roll, 1.0, u)
			out[k] = clampf(mono[a] - drop * f, ht[k] - FLOW_DEV, ht[k] + FLOW_DEV)
		a = b
	return _smooth(out, 6, 2)      # round the lips of the rolls


static func _smooth(a: PackedFloat32Array, r: int, passes: int) -> PackedFloat32Array:
	var cur := a
	var m := a.size()
	for _p in passes:
		var out := PackedFloat32Array()
		out.resize(m)
		var acc := 0.0
		for k in range(-r, r + 1):
			acc += cur[clampi(k, 0, m - 1)]
		for k in m:
			out[k] = acc / float(2 * r + 1)
			acc += cur[clampi(k + r + 1, 0, m - 1)] - cur[clampi(k - r, 0, m - 1)]
		cur = out
	return cur


# ---------------------------------------------------------------- queries

## Dirt amount 0 (grass) .. 1 (trail). The stored value goes on up to 2 for packed sand (the
## Workshop's "packed sand" surface; terrain_ground.gdshader draws it); sand counts as dirt here.
func trail_surface(point: Vector3) -> float:
	var i := clampi(roundi(point.x + HALF), 0, N - 1)
	var j := clampi(roundi(point.z + HALF), 0, N - 1)
	return minf(dirt[j * N + i], 1.0)


## Packed sand amount 0..1 at a point (stored dirt above 1).
func trail_sand(point: Vector3) -> float:
	var i := clampi(roundi(point.x + HALF), 0, N - 1)
	var j := clampi(roundi(point.z + HALF), 0, N - 1)
	return clampf(dirt[j * N + i] - 1.0, 0.0, 1.0)


func get_height(x: float, z: float) -> float:
	var fx := clampf(x + HALF, 0.0, N - 1.001)
	var fz := clampf(z + HALF, 0.0, N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	if (_dry or not _fine_ring.is_empty()) and (_fine.has(j * N + i) or _smooth_c.has(j * N + i)):
		var c := j * N + i
		var p := mini(int(tx * 4.0), 3)
		var q := mini(int(tz * 4.0), 3)
		var ux := tx * 4.0 - p
		var uz := tz * 4.0 - q
		var b := _fine_point(c, p + 1, q)
		var d := _fine_point(c, p, q + 1)
		if ux + uz <= 1.0:
			var a := _fine_point(c, p, q)
			return a + (b - a) * ux + (d - a) * uz
		var e := _fine_point(c, p + 1, q + 1)
		return e + (d - e) * (1.0 - ux) + (b - e) * (1.0 - uz)
	var h10 := heights[j * N + i + 1]
	var h01 := heights[(j + 1) * N + i]
	# same triangle split as the render mesh and the Jolt heightmap: diagonal (i+1, j)-(i, j+1),
	# so anything placed with this sits exactly on the ground you see and ride
	if tx + tz <= 1.0:
		var h00 := heights[j * N + i]
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	var h11 := heights[(j + 1) * N + i + 1]
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


# ---------------------------------------------------------------- fine detail round built jumps

## The ground is a 1 m grid, which rounds off narrow lips and steep shoulders. Jumps remember
## their shape (editor_data "jumps"), so for records marked "fine" the exact shape between the
## grid points is worked out again from the record (TerrainJumps.fine_detail) and that ground is
## drawn and collided at 25 cm. Nothing extra is saved or sent: older builds just see the 1 m
## version. Where a brush reshapes the ground afterwards, the detail there wears off
## (editor_data "worn"), so Smooth and Flatten do what they say.
const WORN := "worn"
const FINE_BLOCK := 8                  # metres: fine collision and meshes are remade in blocks this big
const FINE_SINK := 1.5                 # the 1 m collision ducks this far under the fine one
var keep_fine := false                 # set while something moves the ground without reshaping it
var _fine := {}                        # cell -> 25 heights over the 1 m triangles
var _fine_ring := {}                   # those cells and their neighbours: drawn and collided fine
var _fine_sink := PackedInt32Array()   # grid points wholly under the fine ground
var _fine_recs := {}                   # record hash -> its fine_detail()
var _fine_sig := 0
var _fine_geo := {}                    # cell -> [key, verts, normals]
var _fine_blocks := {}                 # Vector2i -> CollisionShape3D
var _fine_block_cells := {}            # Vector2i -> cells
var _fine_block_dirty := {}
var _fine_mesh_dirty := {}             # Vector2i -> true: blocks whose fine mesh is out of date
var _fine_meshes := {}                 # Vector2i -> MeshInstance3D (fine cells drawn apart from the chunks,
                                       # 16 m a mesh: a brush then remakes only the pieces it touched)
## Smooth builds (user, 2026-12-19: "make all generated like builds as smooth as possible like 0
## bumps"): the 1 m grid is flat triangles, so a trail, berm or freeride shape crossing it at an
## angle rides over creases. Every grid point a Workshop build moves is remembered
## (editor_data "smooth": point -> true; mark_smooth is on while a build runs), and the cells
## round those points are drawn and collided at 25 cm as a Catmull-Rom surface through the grid
## (it passes through every grid point and its slope runs on smoothly from cell to cell). The
## smoothing fades to none at the edge of the built ground (a point counts only when it's marked
## and touches no jump cell), so it meets plain cells and jumps' exact shapes without a seam.
## Brushes keep working: the surface is worked out from the grid each time.
const SMOOTH := "smooth"
const TEMPLATE := "template"           # editor_data: "flat" / "hillside", the ground a project started from
                                       # (kept in the save, so shared and co-edited copies get it too)
const SMOOTH_PAINT := 0.3              # a build's point is smoothed when it's painted at least this much dirt
var mark_smooth := false
var capture: Variant = null            # a Dictionary: every point a build changes -> its value before (TrailRecords)
var _smooth_src: Variant = null        # the editor_data dictionary the sets below came from
var _smooth_n := -1
var _smooth_v := {}                    # grid point -> weight 1 (marked, and next to no jump cell)
var _smooth_c := {}                    # cells with a smoothed corner


func has_fine() -> bool:
	return not _fine_ring.is_empty()


## Brings the fine ground in step with the jump records. Cheap when nothing changed.
func sync_fine() -> void:
	var recs: Array = []
	for r: Variant in editor_data.get("jumps", []):
		if r is Dictionary and r.get("fine", false) and r.has("point") and r.has("forward"):
			recs.append(r)
	var worn: Dictionary = editor_data.get(WORN, {})
	var smooth: Dictionary = editor_data.get(SMOOTH, {})
	var smooth_changed := not is_same(smooth, _smooth_src) or smooth.size() != _smooth_n
	var baked := is_stitches()             # (the built-in trail's own 25 cm ground)
	var sig := 0 if recs.is_empty() and not baked else hash([recs, worn, baked])
	if sig == _fine_sig and not smooth_changed:
		return
	_fine_sig = sig
	var keep := {}
	var now := TenStitches.fine() if baked else {}
	for r: Dictionary in recs:
		var key := r.hash()
		var d: Dictionary = _fine_recs[key] if _fine_recs.has(key) else TerrainJumps.fine_detail(r)
		keep[key] = d
		for c: int in d:
			if not now.has(c):
				now[c] = d[c]
			else:
				var a: PackedFloat32Array = (now[c] as PackedFloat32Array).duplicate()
				var b: PackedFloat32Array = d[c]
				for k in 25:
					a[k] += b[k]
				now[c] = a
	_fine_recs = keep
	if not worn.is_empty():
		for c: int in now:
			var w00 := 0.0 if worn.has(c) else 1.0
			var w10 := 0.0 if worn.has(c + 1) else 1.0
			var w01 := 0.0 if worn.has(c + N) else 1.0
			var w11 := 0.0 if worn.has(c + N + 1) else 1.0
			if w00 + w10 + w01 + w11 > 3.5:
				continue
			var a: PackedFloat32Array = (now[c] as PackedFloat32Array).duplicate()
			for k in 25:
				a[k] *= lerpf(lerpf(w00, w10, (k % 5) * 0.25), lerpf(w01, w11, (k % 5) * 0.25), (k / 5) * 0.25)
			now[c] = a
	# smoothed points: weight 1 unless a jump cell touches them (the jump's own shape rules there)
	var old_c := _smooth_c
	var sv := {}
	var sc := {}
	for v: int in smooth:
		if now.has(v) or now.has(v - 1) or now.has(v - N) or now.has(v - N - 1):
			continue
		if v % N == 0 or v % N >= N - 1 or v / N == 0 or v / N >= N - 1:
			continue
		sv[v] = true
		for q in [0, -1, -N, -N - 1]:
			sc[v + q] = true
	if smooth_changed:
		# the surface in and round every cell whose smoothing changed is worked out again
		for set: Dictionary in [old_c, sc]:
			for c: int in set:
				if old_c.has(c) != sc.has(c) or _smooth_v.has(c) != sv.has(c):
					for dj in range(-2, 3):
						for di in range(-2, 3):
							var cc: int = c + dj * N + di
							_fine_geo.erase(cc)
							_fine_dirty(_fine_block(cc))
							_dirty[Vector2i((cc % N) / _chunk_size, (cc / N) / _chunk_size)] = true
	_smooth_src = smooth
	_smooth_n = smooth.size()
	_smooth_v = sv
	_smooth_c = sc
	var ring := {}
	for c: int in now:
		for q in [-N - 1, -N, -N + 1, -1, 0, 1, N - 1, N, N + 1]:
			ring[c + q] = true
	for c: int in sc:
		for q in [-N - 1, -N, -N + 1, -1, 0, 1, N - 1, N, N + 1]:
			ring[c + q] = true
	# redraw and re-collide what changed
	for set: Dictionary in [_fine_ring, ring]:
		for c: int in set:
			if _fine.get(c) != now.get(c) or _fine_ring.has(c) != ring.has(c):
				_fine_geo.erase(c)
				_dirty[Vector2i((c % N) / _chunk_size, (c / N) / _chunk_size)] = true
				_fine_dirty(_fine_block(c))
				# the normals next door lean on this cell
				for q in [-N, -1, 1, N]:
					if _fine_ring.has(c + q) or ring.has(c + q):
						_fine_geo.erase(c + q)
	_fine = now
	_fine_ring = ring
	_fine_block_cells.clear()
	var corners := {}
	for c: int in ring:
		var b := _fine_block(c)
		if not _fine_block_cells.has(b):
			_fine_block_cells[b] = PackedInt32Array()
		_fine_block_cells[b].append(c)
		for q in [0, 1, N, N + 1]:
			corners[c + q] = int(corners.get(c + q, 0)) + 1
	_fine_sink = PackedInt32Array()
	for v: int in corners:
		if corners[v] == 4:
			_fine_sink.append(v)
	edit_serial += 1
	_collision_dirty = true


## An 8 m block of fine ground changed: its collision and its mesh are made again.
func _fine_dirty(b: Vector2i) -> void:
	_fine_block_dirty[b] = true
	_fine_mesh_dirty[b / 2] = true       # (meshes are drawn in 2 x 2 collision blocks: fewer draw calls)


static func _fine_block(c: int) -> Vector2i:
	return Vector2i((c % N) / FINE_BLOCK, (c / N) / FINE_BLOCK)


## A brush or a build changed grid point `index`: the fine ground on it follows.
func _touch_fine(index: int, moved: bool) -> void:
	var on := false
	for q in [-N - 1, -N, -1, 0]:
		var c: int = index + q
		if _fine_ring.has(c):
			_fine_dirty(_fine_block(c))
			on = on or _fine.has(c)
	if not _smooth_c.is_empty():
		# a smoothed surface leans on the grid two points round it
		for dj in range(-2, 2):
			for di in range(-2, 2):
				var c: int = index + dj * N + di
				if _smooth_c.has(c):
					_fine_dirty(_fine_block(c))
					_dirty[Vector2i((c % N) / _chunk_size, (c / N) / _chunk_size)] = true
	if on and moved and not keep_fine and not _remote:
		var worn: Dictionary = editor_data.get(WORN, {})
		if not worn.has(index):
			worn[index] = true
			editor_data[WORN] = worn


## Height of the ground at sub-point (p, q) of a fine cell, p and q 0..4.
func _fine_point(c: int, p: int, q: int) -> float:
	var h10 := heights[c + 1]
	var h01 := heights[c + N]
	var h := 0.0
	if p + q <= 4:
		var h00 := heights[c]
		h = h00 + (h10 - h00) * p * 0.25 + (h01 - h00) * q * 0.25
	else:
		var h11 := heights[c + N + 1]
		h = h11 + (h01 - h11) * (1.0 - p * 0.25) + (h10 - h11) * (1.0 - q * 0.25)
	var d: Variant = _fine.get(c)
	if d != null:
		return h + (d as PackedFloat32Array)[q * 5 + p]
	if _smooth_c.has(c):
		var u := p * 0.25
		var t := q * 0.25
		var w00 := 1.0 if _smooth_v.has(c) else 0.0
		var w10 := 1.0 if _smooth_v.has(c + 1) else 0.0
		var w01 := 1.0 if _smooth_v.has(c + N) else 0.0
		var w11 := 1.0 if _smooth_v.has(c + N + 1) else 0.0
		var w := lerpf(lerpf(w00, w10, u), lerpf(w01, w11, u), t)
		if w > 0.0:
			h += (_cubic(c, u, t) - h) * w
	return h


## The Catmull-Rom surface through the grid at (u, t) in cell c (0..1 across it). (Written out:
## it runs for every 25 cm point of every smoothed cell when they're drawn.)
func _cubic(c: int, u: float, t: float) -> float:
	var i := c % N
	var j := c / N
	var u2 := u * u
	var u3 := u2 * u
	var a0 := 0.5 * (-u3 + 2.0 * u2 - u)
	var a1 := 0.5 * (3.0 * u3 - 5.0 * u2 + 2.0)
	var a2 := 0.5 * (-3.0 * u3 + 4.0 * u2 + u)
	var a3 := 0.5 * (u3 - u2)
	var t2 := t * t
	var t3 := t2 * t
	var b0 := 0.5 * (-t3 + 2.0 * t2 - t)
	var b1 := 0.5 * (3.0 * t3 - 5.0 * t2 + 2.0)
	var b2 := 0.5 * (-3.0 * t3 + 4.0 * t2 + t)
	var b3 := 0.5 * (t3 - t2)
	var x0 := maxi(i - 1, 0)
	var x2 := mini(i + 1, N - 1)
	var x3 := mini(i + 2, N - 1)
	var out := 0.0
	var bs := [b0, b1, b2, b3]
	for b in 4:
		var row := clampi(j + b - 1, 0, N - 1) * N
		out += (heights[row + x0] * a0 + heights[row + i] * a1 + heights[row + x2] * a2 + heights[row + x3] * a3) * float(bs[b])
	return out


## The 7 x 7 ground heights round cell c (rows of q, -0.25 .. 1.25 of it), the same as
## _fine_point at each, worked out together: the smooth surface over the whole patch at once, then
## per point the plain triangle height, the smoothing weight and any jump's own shape. The nine
## cells' weights and jump shapes are looked up once, not for every point.
func _cell_grid(c: int) -> PackedFloat32Array:
	if _smooth_inside(c):
		return _smooth_grid(c)
	var cub := _smooth_grid(c) if not _smooth_c.is_empty() else PackedFloat32Array()
	# per neighbour cell (dx, dy in -1..1): [w00, w10, w01, w11, smooth?, jump delta or null]
	var info := []
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var cc := c + dy * N + dx
			info.append([1.0 if _smooth_v.has(cc) else 0.0, 1.0 if _smooth_v.has(cc + 1) else 0.0,
				1.0 if _smooth_v.has(cc + N) else 0.0, 1.0 if _smooth_v.has(cc + N + 1) else 0.0,
				_smooth_c.has(cc), _fine.get(cc)])
	var g := PackedFloat32Array()
	g.resize(49)
	for q in range(-1, 6):
		var dy := -1 if q < 0 else (1 if q > 4 else 0)
		var qq := 3 if q < 0 else (1 if q > 4 else q)
		for p in range(-1, 6):
			var dx := -1 if p < 0 else (1 if p > 4 else 0)
			var pp := 3 if p < 0 else (1 if p > 4 else p)
			var cc := c + dy * N + dx
			var h10 := heights[cc + 1]
			var h01 := heights[cc + N]
			var h := 0.0
			if pp + qq <= 4:
				var h00 := heights[cc]
				h = h00 + (h10 - h00) * pp * 0.25 + (h01 - h00) * qq * 0.25
			else:
				var h11 := heights[cc + N + 1]
				h = h11 + (h01 - h11) * (1.0 - pp * 0.25) + (h10 - h11) * (1.0 - qq * 0.25)
			var e: Array = info[(dy + 1) * 3 + dx + 1]
			if e[5] != null:
				h += (e[5] as PackedFloat32Array)[qq * 5 + pp]
			elif e[4]:
				var u := pp * 0.25
				var t := qq * 0.25
				var w := lerpf(lerpf(e[0], e[1], u), lerpf(e[2], e[3], u), t)
				if w > 0.0:
					h += (cub[(q + 1) * 7 + p + 1] - h) * w
			g[(q + 1) * 7 + p + 1] = h
	return g


## Is cell c deep in smoothed ground (it and its 8 neighbours wholly smoothed, no jump)? Then its
## 7 x 7 points are the plain Catmull-Rom surface and _smooth_grid works them out in one go.
func _smooth_inside(c: int) -> bool:
	if _smooth_v.is_empty():
		return false
	for dj in range(-1, 3):
		for di in range(-1, 3):
			if not _smooth_v.has(c + dj * N + di):
				return false
	for dj in range(-1, 2):
		for di in range(-1, 2):
			if _fine.has(c + dj * N + di):
				return false
	return true


## Sub-point k (0..6, at -0.25 .. 1.25 of the cell): [first grid offset, its 4 Catmull-Rom weights].
static var _SUB := _sub_table()


static func _sub_table() -> Array:
	var out := []
	for k in 7:
		var s := -0.25 + 0.25 * k
		var first := -1
		var u := s
		if s < 0.0:
			first = -2
			u = s + 1.0
		elif s > 1.0:
			first = 0
			u = s - 1.0
		var u2 := u * u
		var u3 := u2 * u
		out.append([first, 0.5 * (-u3 + 2.0 * u2 - u), 0.5 * (3.0 * u3 - 5.0 * u2 + 2.0),
			0.5 * (-3.0 * u3 + 4.0 * u2 + u), 0.5 * (u3 - u2)])
	return out


## The 7 x 7 surface heights round cell c (rows of q, -0.25 .. 1.25), straight from the 6 x 6 grid.
func _smooth_grid(c: int) -> PackedFloat32Array:
	var i := c % N
	var j := c / N
	# along x first, for the six grid rows j-2 .. j+3
	var rows := []
	for r in range(-2, 4):
		var base := clampi(j + r, 0, N - 1) * N
		var vals := PackedFloat32Array()
		vals.resize(7)
		for k in 7:
			var e: Array = _SUB[k]
			var x0: int = i + int(e[0])
			vals[k] = heights[base + clampi(x0, 0, N - 1)] * e[1] + heights[base + clampi(x0 + 1, 0, N - 1)] * e[2] \
				+ heights[base + clampi(x0 + 2, 0, N - 1)] * e[3] + heights[base + clampi(x0 + 3, 0, N - 1)] * e[4]
		rows.append(vals)
	var g := PackedFloat32Array()
	g.resize(49)
	for q in 7:
		var e: Array = _SUB[q]
		var r0: int = int(e[0]) + 2
		var a: PackedFloat32Array = rows[r0]
		var b: PackedFloat32Array = rows[r0 + 1]
		var cc: PackedFloat32Array = rows[r0 + 2]
		var d: PackedFloat32Array = rows[r0 + 3]
		for k in 7:
			g[q * 7 + k] = a[k] * e[1] + b[k] * e[2] + cc[k] * e[3] + d[k] * e[4]
	return g


## [key, 25 positions, 25 normals] of a fine cell, kept until the ground round it changes.
func _fine_cell(c: int) -> Array:
	var key := 0
	if _smooth_c.is_empty():
		key = hash([heights[c - N], heights[c - N + 1], heights[c - 1], heights[c], heights[c + 1], heights[c + 2],
			heights[c + N - 1], heights[c + N], heights[c + N + 1], heights[c + N + 2], heights[c + 2 * N], heights[c + 2 * N + 1]])
	else:
		var near := PackedFloat32Array()
		for dj in range(-2, 4):
			var row := clampi(c / N + dj, 0, N - 1) * N
			for di in range(-2, 4):
				near.append(heights[row + clampi(c % N + di, 0, N - 1)])
		key = hash(near)
	var was: Variant = _fine_geo.get(c)
	if was != null and was[0] == key:
		return was
	var i := c % N
	var j := c / N
	# 7 x 7 heights: the cell and one step round it
	var g := _cell_grid(c)
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	v.resize(25)
	n.resize(25)
	for q in 5:
		for p in 5:
			var k := (q + 1) * 7 + p + 1
			v[q * 5 + p] = Vector3(i + p * 0.25 - HALF, g[k], j + q * 0.25 - HALF)
			n[q * 5 + p] = Vector3(g[k - 1] - g[k + 1], 0.5, g[k - 7] - g[k + 7]).normalized()
	var out := [key, v, n]
	_fine_geo[c] = out
	return out


func _build_fine_collision() -> void:
	for b: Vector2i in _fine_block_dirty:
		var cs: CollisionShape3D = _fine_blocks.get(b)
		if not _fine_block_cells.has(b):
			if cs:
				cs.queue_free()
				_fine_blocks.erase(b)
			continue
		var faces := PackedVector3Array()
		for c: int in _fine_block_cells[b]:
			var v: PackedVector3Array = _fine_cell(c)[1]
			for k: int in FINE_TRIS:
				faces.append(v[k])
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		if cs == null:
			cs = CollisionShape3D.new()
			add_child(cs)
			_fine_blocks[b] = cs
		cs.shape = shape
	_fine_block_dirty.clear()


static var FINE_TRIS := _fine_tris()


static func _fine_tris() -> PackedInt32Array:
	var out := PackedInt32Array()
	for q in 4:
		for p in 4:
			var a := q * 5 + p
			out.append_array([a, a + 1, a + 5, a + 1, a + 6, a + 5])
	return out


## March a ray against the live (possibly edited) heightfield. Returns null on a miss.
func raycast(from: Vector3, dir: Vector3, max_dist := 1500.0) -> Variant:
	if from.y - get_height(from.x, from.z) < 0.0:
		return null
	var t := 0.0
	var step := 1.0
	while t < max_dist:
		var nt := t + step
		var p := from + dir * nt
		if (p.x > HALF and dir.x >= 0.0) or (p.x < -HALF and dir.x <= 0.0) or (p.z > HALF and dir.z >= 0.0) or (p.z < -HALF and dir.z <= 0.0):
			return null
		var above := p.y - get_height(p.x, p.z)
		if above <= 0.0:
			var lo := t
			var hi := nt
			for _r in 12:
				var mid := (lo + hi) * 0.5
				var q := from + dir * mid
				if q.y - get_height(q.x, q.z) > 0.0:
					lo = mid
				else:
					hi = mid
			return from + dir * hi
		t = nt
		step = clampf(above * 0.5, 0.5, 8.0)
	return null


func _normal_at(i: int, j: int) -> Vector3:
	var hl := heights[j * N + maxi(i - 1, 0)]
	var hr := heights[j * N + mini(i + 1, N - 1)]
	var hd := heights[maxi(j - 1, 0) * N + i]
	var hu := heights[mini(j + 1, N - 1) * N + i]
	return Vector3(hl - hr, 2.0, hd - hu).normalized()


func _carve_ridge() -> void:
	var runout := get_height(RIDGE_START.x, RIDGE_START.y - 185.0)
	for s in range(-24, 186):
		var j := roundi(RIDGE_START.y + HALF) - s
		var height := runout + _ridge_height(maxf(s, 0.0))
		var blend := smoothstep(-24.0, -4.0, s) * (1.0 - smoothstep(168.0, 185.0, s))
		var width := lerpf(4.0, 8.0, smoothstep(111.0, 145.0, s))
		for dx in range(-65, 66):
			var idx := j * N + roundi(RIDGE_START.x + HALF) + dx
			var side := absf(dx)
			var shoulder := maxf(side - width, 0.0)
			var elevation := height - shoulder * smoothstep(0.0, 7.0, shoulder)
			var ridge_weight := blend * (1.0 - smoothstep(width + 34.0, 65.0, side))
			var target := lerpf(elevation, maxf(heights[idx], elevation), smoothstep(width, width + 6.0, side))
			heights[idx] = lerpf(heights[idx], target, ridge_weight)
			dirt[idx] = maxf(dirt[idx], blend * (1.0 - smoothstep(width - 1.0, width + 1.0, side)))


static func _ridge_height(s: float) -> float:
	for i in range(1, RIDGE_PROFILE.size()):
		var a: Vector3 = RIDGE_PROFILE[i - 1]
		var b: Vector3 = RIDGE_PROFILE[i]
		if s <= b.x:
			var length := b.x - a.x
			var t := (s - a.x) / length
			var t2 := t * t
			var t3 := t2 * t
			return lerpf(a.y, b.y, smoothstep(0.0, 1.0, t)) + length * (
				a.z * (t3 - 2.0 * t2 + t) + b.z * (t3 - t2))
	return 0.0


func spawn_transform() -> Transform3D:
	var home: Variant = editor_data.get("home")      # (FOREST_START: the top of the jump line)
	if home is Dictionary and home.has("point"):
		return BuildMode.start_xf(self, home)
	return singletrack_spawn()


func singletrack_spawn() -> Transform3D:
	if style != Style.GREEN_HILLS and _trail.size() > 30:
		var a := _trail[6]
		var d := _trail[30] - a
		var b := Basis.looking_at(Vector3(d.x, 0.0, d.y).normalized(), Vector3.UP)
		return Transform3D(b, Vector3(a.x, get_height(a.x, a.y), a.y))
	var p := RIDGE_START - Vector2(0.0, 2.0) if _has_ridge else SPAWN
	return Transform3D(Basis(), Vector3(p.x, get_height(p.x, p.y), p.y))


func roller_spawn_transform() -> Transform3D:
	var p := ROLLER_START - Vector2(0.0, 2.0)
	return Transform3D(Basis(), Vector3(p.x, get_height(p.x, p.y), p.y))


func _carve_rollers() -> void:
	var end_z := ROLLER_START.y - ROLLER_LENGTH
	var runout := get_height(ROLLER_START.x, end_z)
	for s in range(-14, ROLLER_LENGTH + 1):
		var height := runout + 0.09 * (ROLLER_LENGTH - s) + 7.0 * (1.0 - smoothstep(-20.0, 65.0, s))
		for roller: Vector3 in ROLLERS:
			var offset := absf(s - roller.x) / roller.z
			if offset < 1.0:
				height += roller.y * 0.5 * (1.0 + cos(PI * offset))
		var fade := smoothstep(-14.0, -3.0, s) * (1.0 - smoothstep(96.0, ROLLER_LENGTH, s))
		var row := (roundi(ROLLER_START.y + HALF) - s) * N + roundi(ROLLER_START.x + HALF)
		for dx in range(-ROLLER_RADIUS, ROLLER_RADIUS + 1):
			var side := absf(dx)
			var shoulder := maxf(side - 4.5, 0.0)
			var target := height - shoulder * smoothstep(0.0, 4.5, shoulder)
			heights[row + dx] = lerpf(heights[row + dx], target, fade * (1.0 - smoothstep(5.0, ROLLER_RADIUS, side)))
			dirt[row + dx] = maxf(dirt[row + dx], fade * (1.0 - smoothstep(4.0, 5.8, side)))
	has_roller_line = true


func _roller_area_clear(saved_heights: PackedFloat32Array, saved_dirt: PackedFloat32Array) -> bool:
	for s in range(-13, ROLLER_LENGTH):
		var row := (roundi(ROLLER_START.y + HALF) - s) * N + roundi(ROLLER_START.x + HALF)
		for dx in range(1 - ROLLER_RADIUS, ROLLER_RADIUS):
			var i := row + dx
			if absf(saved_heights[i] - heights[i]) > 0.0001 or absf(saved_dirt[i] - dirt[i]) > 0.0001:
				return false
	return true


# ---------------------------------------------------------------- editing

## Apply one brush step. strength is metres per second at the brush centre.
func apply_brush(center: Vector3, radius: float, strength: float, tool: int, dt: float, flat_h := 0.0,
		edge := 1.0, paint := 1.0, reverse := false) -> void:
	# On a 1 m grid a brush has to reach the four neighbours of the vertex under it or every dab is
	# a spike. From 1 m up the falloff reaches out to at least 1.5 m (a 1 m dab is a soft bump
	# about 3 m across). Below 1 m (down to 0.4 m, for detail work) the reach tightens to 1.15 m:
	# the neighbours still take a little, so it's a sharp, narrow bump (~2.3 m) but not a spike.
	if radius < 1.0:
		radius = lerpf(1.15, 1.5, clampf((radius - 0.4) / 0.6, 0.0, 1.0))
	else:
		radius += 0.5 * (1.0 - smoothstep(1.0, 2.6, radius))
	var i0 := maxi(int(floor(center.x - radius + HALF)), 1)
	var i1 := mini(int(ceil(center.x + radius + HALF)), N - 2)
	var j0 := maxi(int(floor(center.z - radius + HALF)), 1)
	var j1 := mini(int(ceil(center.z + radius + HALF)), N - 2)
	if i0 > i1 or j0 > j1:
		return
	# neighbourhood tools read a snapshot of just the brush window (plus a 1-cell border), not a
	# copy of the whole 263k-cell map every frame
	var reads := tool in [Tool.SMOOTH, Tool.TRAIL, Tool.ROUGHEN]
	var ww := i1 - i0 + 3
	var src := PackedFloat32Array()
	if reads:
		src.resize(ww * (j1 - j0 + 3))
		for j in range(j0 - 1, j1 + 2):
			for i in range(i0 - 1, i1 + 2):
				src[(j - j0 + 1) * ww + (i - i0 + 1)] = heights[j * N + i]
	# a hard rim on a 1 m grid carves stair-steps; keep at least a short soft shoulder
	# (a rim narrower than ~2.5 m can't be resolved and turns into a cliff)
	var soft := clampf(maxf(maxf(0.3, edge), 2.5 / maxf(radius, 0.1)), 0.0, 1.0)
	keep_fine = tool in [Tool.RAISE, Tool.LOWER, Tool.PAINT, Tool.ERASE]      # lifts or colours, shape kept
	for j in range(j0, j1 + 1):
		var z := float(j) - HALF
		for i in range(i0, i1 + 1):
			var x := float(i) - HALF
			var r := sqrt((x - center.x) * (x - center.x) + (z - center.z) * (z - center.z)) / radius
			if r >= 1.0:
				continue
			# round bell (1 - x²)² over the soft shoulder: flat-topped, no point in the middle
			var xw := clampf((r - (1.0 - soft)) / soft, 0.0, 1.0)
			var w := (1.0 - xw * xw) * (1.0 - xw * xw)
			var idx := j * N + i
			var si := (j - j0 + 1) * ww + (i - i0 + 1)
			var h := heights[idx]
			var d := dirt[idx]
			match tool:
				Tool.RAISE:
					h += strength * w * dt
				Tool.LOWER:
					h -= strength * w * dt
				Tool.SMOOTH:
					# 3x3 binomial blur: isotropic, no diamond-shaped bias
					var avg := (src[si] * 4.0 + (src[si - 1] + src[si + 1] + src[si - ww] + src[si + ww]) * 2.0
						+ src[si - ww - 1] + src[si - ww + 1] + src[si + ww - 1] + src[si + ww + 1]) / 16.0
					# frame-rate independent: holding it longer smooths more, one frame never wipes a crest
					h = lerpf(src[si], avg, 1.0 - exp(-w * strength * dt * 2.0))
				Tool.FLATTEN:
					# blend toward the target by the falloff from the height the stroke started on,
					# so the rim ramps into the surroundings instead of becoming a cliff
					var base := h
					if _editing and _patch.has(idx):
						base = (_patch[idx] as Vector4).x
					h = move_toward(h, lerpf(base, flat_h, w), strength * dt * 1.5)
				Tool.TRAIL:
					d = maxf(d, minf(1.0, d + w * dt * 4.0))    # packs to trail dirt, keeps sand
					var avg2 := (src[si - 1] + src[si + 1] + src[si - ww] + src[si + ww]) * 0.25
					h = lerpf(src[si], avg2, clampf(w * dt * 1.5, 0.0, 1.0))
				Tool.PAINT:
					d = move_toward(d, paint, w * strength * dt * 0.75)
				Tool.ERASE:
					d = move_toward(d, 0.0, w * strength * dt * 0.75)
				Tool.CLEAR:
					d = move_toward(d, 0.0, w * strength * dt * 0.75)
					if w > 0.01 and _original_heights.size() == heights.size():      # all inside the ring
						var o := _original_heights[idx]
						if absf(h - o) < CLEAR_SINK * 0.8:
							h = o - CLEAR_SINK
				Tool.RESTORE:
					h = move_toward(h, _original_heights[idx], strength * w * dt * 2.0)
					d = move_toward(d, _original_dirt[idx], w * strength * dt)
				Tool.ROUGHEN:
					var avg := (src[si - 1] + src[si + 1] + src[si - ww] + src[si + ww]) * 0.25
					if reverse:
						h = lerpf(h, avg + (h - avg) * 0.45, clampf(w * dt * strength, 0.0, 1.0))
					else:
						# natural lumps (noise), not a repeating sine grid
						var rough := _n_small.get_noise_2d(x * 1.6, z * 1.6) * 1.4
						h = lerpf(h, avg + rough * 0.46, clampf(w * dt * strength, 0.0, 1.0))
			_set_vertex(idx, Vector2(h, d))
	keep_fine = false


var _dry := false
## Goes up whenever the ground changes (an edit, a co-editor's change, a map load / reset).
## Scenery that hides items on edited ground only re-checks after it moves, not every frame.
var edit_serial := 0

## Runs `build` (any mix of brushes / build_* / set_cell) as a rehearsal: returns the patch it
## would make ({index: Vector4(old h, old dirt, new h, new dirt)}) and leaves the ground, undo,
## saving, co-editing and the meshes exactly as they were. Editor previews use it so a preview is
## always the real result, not a stand-in shape.
func dry_run(build: Callable, inspect_surface := Callable()) -> Dictionary:
	var keep_patch := _patch
	var keep_editing := _editing
	_patch = {}
	_editing = true
	_dry = true
	build.call()
	if inspect_surface.is_valid():
		# Let the preview read the same 25 cm smoothed tread as a committed
		# build without registering collision, streaming blocks or save edits.
		var vertices := []
		var cells := []
		if OS.get_environment("LOAM_NO_SMOOTH") != "1":
			for v: int in _patch:
				var change: Vector4 = _patch[v]
				if change.w <= SMOOTH_PAINT or absf(change.x - change.z) <= 0.0005 or _smooth_v.has(v):
					continue
				if v % N == 0 or v % N == N - 1 or v / N == 0 or v / N == N - 1:
					continue
				if _fine.has(v) or _fine.has(v-1) or _fine.has(v-N) or _fine.has(v-N-1):
					continue
				_smooth_v[v] = true
				vertices.append(v)
				for c: int in [v, v-1, v-N, v-N-1]:
					if not _smooth_c.has(c):
						_smooth_c[c] = true
						cells.append(c)
		inspect_surface.call()
		for v: int in vertices:
			_smooth_v.erase(v)
		for c: int in cells:
			_smooth_c.erase(c)
	_dry = false
	var out := _patch
	for index: int in out:
		var c: Vector4 = out[index]
		heights[index] = c.x
		dirt[index] = c.y
	_patch = keep_patch
	_editing = keep_editing
	return out


## See-through preview of a dry_run patch, coloured by the change at each corner: raised ground
## warm, dug ground blue, fading out where the ground barely moves. [0] is the whole new surface
## (depth tested), [1] just the dug part again, to be drawn faintly through the hill.
func patch_mesh(patch: Dictionary) -> Array[ArrayMesh]:
	var cells := {}
	for index: int in patch:
		var c: Vector4 = patch[index]
		if absf(c.z - c.x) < 0.03:
			continue
		var i := index % N
		var j := index / N
		for dj in [-1, 0]:
			for di in [-1, 0]:
				if i + di >= 0 and j + dj >= 0 and i + di < N - 1 and j + dj < N - 1:
					cells[(j + dj) * N + i + di] = true
	var all := SurfaceTool.new()
	var dug := SurfaceTool.new()
	all.begin(Mesh.PRIMITIVE_TRIANGLES)
	dug.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n_dug := 0
	for cell: int in cells:
		var corners := [cell, cell + 1, cell + N + 1, cell + N]
		var v: Array[Vector3] = []
		var col: Array[Color] = []
		var lowest := 0.0
		for k: int in corners:
			var h := heights[k]
			var dh := 0.0
			if patch.has(k):
				var c: Vector4 = patch[k]
				h = c.z
				dh = c.z - c.x
			lowest = minf(lowest, dh)
			var warm := Color(0.98, 0.6, 0.28)
			var cool := Color(0.4, 0.68, 0.98)
			var cc := warm.lerp(cool, smoothstep(0.05, -0.15, dh))
			cc.a = 0.6 * clampf(absf(dh) / 0.35, 0.12, 1.0)
			v.append(Vector3(float(k % N) - HALF, h + 0.05, float(k / N) - HALF))
			col.append(cc)
		for q: int in [0, 1, 2, 0, 2, 3]:
			all.set_color(col[q])
			all.add_vertex(v[q])
		if lowest < -0.1:
			n_dug += 1
			for q: int in [0, 1, 2, 0, 2, 3]:
				var cq := col[q]
				cq.a *= 0.5
				dug.set_color(cq)
				dug.add_vertex(v[q])
	var out: Array[ArrayMesh] = [null, null]
	if not cells.is_empty():
		all.generate_normals()
		out[0] = all.commit()
	if n_dug > 0:
		dug.generate_normals()
		out[1] = dug.commit()
	return out


## Trail polish: irons the short bumps out of a built trail without touching its shape. Each cell
## near the line is averaged with the ground up to 6 m ahead of and behind it ALONG the trail
## (never across it, so berms, crowns and shoulders keep their cross-section), and the average
## ignores ground that is much higher or lower (a lip edge, a knuckle, a drop), so features stay
## crisp. `skip` points (jump records) keep a 7 m circle untouched. strength 0..1. keep_tread > 0:
## the middle that wide is already exact (a drawn trail's own profile, with its rollers): only
## the shoulders are ironed.
func polish_line(line: PackedVector3Array, width: float, strength := 1.0, skip: Array = [], keep_tread := 0.0) -> void:
	if line.size() < 2 or strength <= 0.0:
		return
	var pts := PackedVector2Array([Vector2(line[0].x, line[0].z)])
	for k in range(1, line.size()):
		var a := Vector2(line[k - 1].x, line[k - 1].z)
		var b := Vector2(line[k].x, line[k].z)
		var n := maxi(1, ceili(a.distance_to(b) / 0.5))
		for m in range(1, n + 1):
			pts.append(a.lerp(b, float(m) / n))
	var count := pts.size()
	if count < 3:
		return
	var tang := PackedVector2Array()
	tang.resize(count)
	for k in count:
		var t := pts[mini(k + 2, count - 1)] - pts[maxi(k - 2, 0)]
		tang[k] = t.normalized() if t.length_squared() > 1e-6 else Vector2.RIGHT
	var core := width * 0.5 + 1.0
	var reach := core + 2.5
	# nearest line sample for every cell in reach
	var near := {}
	for k in count:
		var p := pts[k]
		for j in range(maxi(1, floori(p.y - reach + HALF)), mini(N - 2, ceili(p.y + reach + HALF)) + 1):
			for i in range(maxi(1, floori(p.x - reach + HALF)), mini(N - 2, ceili(p.x + reach + HALF)) + 1):
				var d := Vector2(i - HALF, j - HALF).distance_to(p)
				if d > reach:
					continue
				var idx := j * N + i
				var best: Vector2 = near.get(idx, Vector2(1e9, -1))
				if d < best.x:
					near[idx] = Vector2(d, k)
	var keep := []
	for s: Variant in skip:
		if s is Vector3:
			keep.append(Vector2(s.x, s.z))
	const SIGMA_H := 0.8         # height step that counts as a feature edge, not a bump
	const SIGMA_D := 2.6         # along-trail reach of the average
	for _pass in 2:
		var src := heights.duplicate()
		for idx: int in near:
			var nb: Vector2 = near[idx]
			var x := float(idx % N) - HALF
			var z := float(idx / N) - HALF
			var w_all := strength * (1.0 - smoothstep(core, reach, nb.x))
			if keep_tread > 0.0:
				w_all *= smoothstep(keep_tread * 0.5 - 0.5, keep_tread * 0.5 + 0.5, nb.x)
			for q: Vector2 in keep:
				w_all *= smoothstep(5.0, 7.0, q.distance_to(Vector2(x, z)))
			if w_all <= 0.001:
				continue
			var t: Vector2 = tang[int(nb.y)]
			var h0 := src[idx]
			var acc := h0
			var wsum := 1.0
			for step in range(1, 13):
				var d := step * 0.5
				var wd := exp(-d * d / (2.0 * SIGMA_D * SIGMA_D))
				for sgn: float in [-1.0, 1.0]:
					var fx := clampf(x + t.x * d * sgn + HALF, 0.0, N - 1.001)
					var fz := clampf(z + t.y * d * sgn + HALF, 0.0, N - 1.001)
					var si := int(fx)
					var sj := int(fz)
					var tx := fx - si
					var sk := sj * N + si
					var h := lerpf(lerpf(src[sk], src[sk + 1], tx), lerpf(src[sk + N], src[sk + N + 1], tx), fz - sj)
					var dh := h - h0
					var w := wd * exp(-dh * dh / (2.0 * SIGMA_H * SIGMA_H))
					acc += h * w
					wsum += w
			var target := acc / wsum
			_set_vertex(idx, Vector2(lerpf(h0, target, w_all), dirt[idx]))


func begin_edit() -> void:
	_patch = {}
	_editing = true


func end_edit() -> Dictionary:
	_editing = false
	var changes := _patch
	_patch = {}
	return changes


func restore_patch(patch: Dictionary, redo: bool) -> void:
	keep_fine = true          # "worn" goes back with the rest of the edit's data
	for index: int in patch:
		var change: Vector4 = patch[index]
		_set_vertex(index, Vector2(change.z, change.w) if redo else Vector2(change.x, change.y))
	keep_fine = false


## Public: set one grid vertex (index = j * N + i) to a height and dirt amount. Goes through the
## same path as the brushes, so undo / redo, saving and mesh / collision rebuilds all follow.
func set_cell(index: int, height: float, surface: float) -> void:
	if index >= 0 and index < N * N:
		_set_vertex(index, Vector2(height, surface))


## CoEdit: a collaborator's cells (indices + height, surface pairs). Kept out of undo and out
## of net_changes so they aren't sent back.
func apply_remote_cells(indices: PackedInt32Array, values: PackedFloat32Array) -> void:
	if values.size() != indices.size() * 2:
		return
	_remote = true
	for k in indices.size():
		var index := indices[k]
		var h := values[k * 2]
		var d := values[k * 2 + 1]
		if index >= 0 and index < N * N and is_finite(h) and is_finite(d):
			_set_vertex(index, Vector2(h, d))
	_remote = false


func _set_vertex(index: int, value: Vector2) -> void:
	var before := Vector2(heights[index], dirt[index])
	if before.is_equal_approx(value):
		return
	if _dry:      # preview: record and write (later steps of the build read it), nothing else
		var was: Vector4 = _patch.get(index, Vector4(before.x, before.y, before.x, before.y))
		_patch[index] = Vector4(was.x, was.y, value.x, value.y)
		heights[index] = value.x
		dirt[index] = value.y
		return
	if capture != null and not capture.has(index):
		capture[index] = before
	if net_collect and not _remote:
		net_changes[index] = true
	if _editing and not _remote:     # a collaborator's change is not part of your undo step
		var change: Vector4 = _patch.get(index, Vector4(before.x, before.y, before.x, before.y))
		_patch[index] = Vector4(change.x, change.y, value.x, value.y)
	heights[index] = value.x
	dirt[index] = value.y
	edit_serial += 1
	if _sparse_save:
		if _original_heights[index] == heights[index] and _original_dirt[index] == dirt[index]:
			_modified.erase(index)
		else:
			_track_modified(index, Vector2(heights[index], dirt[index]))
	_collision_dirty = _collision_dirty or not is_equal_approx(before.x, value.x)
	# (only the ridden part: what the build paints as its tread; the long blended shoulders stay 1 m)
	if mark_smooth and not _remote and absf(before.x - value.x) > 0.0005 and value.y > SMOOTH_PAINT:
		var sm: Dictionary = editor_data.get(SMOOTH, {})
		if not sm.has(index):
			sm[index] = true
			editor_data[SMOOTH] = sm
	if not _fine_ring.is_empty():
		_touch_fine(index, absf(before.x - value.x) > 0.001)
	var row := index / N
	var col := index % N
	for cj in range(maxi(row - 1, 0) / _chunk_size, mini(row + 1, N - 2) / _chunk_size + 1):
		for ci in range(maxi(col - 1, 0) / _chunk_size, mini(col + 1, N - 2) / _chunk_size + 1):
			_dirty[Vector2i(ci, cj)] = true


## `per` (optional, a saved trail's sections): "width", "bank", "surface" arrays, one value per
## point of `line`; `width` and `bank` are then the largest of them.
func build_corridor(line: PackedVector3Array, width: float, surface: float, bank: float, per := {}) -> void:
	var n0 := line.size()
	var first := line[0] if n0 > 0 else Vector3.ZERO
	line = _ease_ends(line)
	var count := line.size()
	if count < 2:
		return
	var pre := 0                          # points the eased start added in front
	while pre < count and line[pre] != first:
		pre += 1
	if pre >= count:
		pre = 0
	var per_w := PackedFloat32Array()
	var per_b := PackedFloat32Array()
	var per_s := PackedFloat32Array()
	for k in count:
		var src := clampi(k - pre, 0, maxi(n0 - 1, 0))
		if per.has("width"):
			per_w.append(float(per.width[src]) * 0.5)
		if per.has("bank"):
			per_b.append(float(per.bank[src]))
		if per.has("surface"):
			per_s.append(float(per.surface[src]))
	var core := width * 0.5
	var pts := PackedVector2Array()
	var tops := PackedFloat32Array()
	for p in line:
		pts.append(Vector2(p.x, p.z))
		tops.append(p.y)
	# shoulders: as wide as they must be for the cut / fill to meet the ground at about 26 degrees
	# (a trail cut into a steep hillside, or raised over a dip, gets a long bank, never a ledge)
	var shoulders := fill_runs(pts, tops, core, 0.0, 26.0, maxf(1.8, core * 0.55), 9.0)
	var reach := core + 4.0
	for sh in shoulders:
		reach = maxf(reach, core + sh)
	# how hard the line turns at each point (+ left), eased along it: the bank on the outside of a
	# bend grows and fades smoothly instead of stepping from one segment to the next
	var turn := PackedFloat32Array()
	turn.resize(count)
	if bank > 0.0:
		for k in count:
			var t0 := pts[mini(k + 1, count - 1)] - pts[maxi(k - 1, 0)]
			var t1 := pts[mini(k + 3, count - 1)] - pts[mini(k + 1, count - 1)]
			var t2 := pts[maxi(k - 1, 0)] - pts[maxi(k - 3, 0)]
			var c := 0.0
			if t0.length_squared() > 1e-6 and t1.length_squared() > 1e-6:
				c += t0.normalized().cross(t1.normalized())
			if t0.length_squared() > 1e-6 and t2.length_squared() > 1e-6:
				c += t2.normalized().cross(t0.normalized())
			turn[k] = clampf(c * 2.0, -1.0, 1.0)
		turn = _smooth(turn, 3, 3)
	var start_dir := (pts[1] - pts[0]).normalized()
	var end_dir := (pts[count - 1] - pts[count - 2]).normalized()
	var fade0 := end_run(pts[0], -start_dir, tops[0], 1.5, 9.0)
	var fade1 := end_run(pts[count - 1], end_dir, tops[count - 1], 1.5, 9.0)
	reach = maxf(reach, maxf(fade0, fade1) + 1.0)
	var best := line_cells(pts, reach)
	for index: int in best:
		var v: Vector4 = best[index]
		var k := int(v.y)
		var u := v.z
		var h := lerpf(line[k - 1].y, line[k].y, u)
		var core_k := lerpf(per_w[k - 1], per_w[k], u) if not per_w.is_empty() else core
		var bank_k := lerpf(per_b[k - 1], per_b[k], u) if not per_b.is_empty() else bank
		if bank > 0.0:
			var tn := lerpf(turn[k - 1], turn[k], u)
			var outer := maxf(0.0, -v.w * signf(tn))
			h += pow(clampf(outer / core_k, 0.0, 1.0), 2.0) * bank_k * absf(tn)
		# how far past the very start / end of the whole line this cell lies
		var cell := Vector2(index % N - HALF, index / N - HALF)
		var beyond := 0.0
		if k == 1:
			beyond = maxf(beyond, -(cell - pts[0]).dot(start_dir))
		if k == count - 1:
			beyond = maxf(beyond, (cell - pts[count - 1]).dot(end_dir))
		var shoulder := lerpf(shoulders[k - 1], shoulders[k], u)
		var blend := 1.0 - smoothstep(core_k * 0.75, core_k + shoulder, v.x)
		# no flat round cap past the ends: it cut a wall into rising ground (a ledge to ride off).
		# The eased end ramp already meets the ground, so just fade out (wider where it's higher).
		if beyond > 0.0:
			blend *= 1.0 - smoothstep(0.0, fade0 if k == 1 else fade1, beyond)
		# soft ~2.5-3 m ramp: the ground shader cuts a crisp edge at dirt ~0.56 (a steep ramp follows the 1 m triangles)
		var paint_blend := 1.0 - smoothstep(core_k - 0.9, core_k + 1.6, v.x)
		var surf := surface
		if not per_s.is_empty():
			surf = per_s[k - 1] if u < 0.5 else per_s[k]
			if per_s[k - 1] >= 0.0 and per_s[k] >= 0.0:
				surf = lerpf(per_s[k - 1], per_s[k], u)
		var paint := lerpf(dirt[index], surf, paint_blend) if surf >= 0.0 else dirt[index]
		_set_vertex(index, Vector2(lerpf(heights[index], h, blend), paint))


## Where the ground just past either end of a corridor sits well above or below the end point,
## a plain round cap cuts a short steep wall (a ledge you ride off) or a step. Continue the line
## straight on and ramp it back to the ground (about 1 in 5, at most 15 m) so it eases in.
func _ease_ends(line: PackedVector3Array) -> PackedVector3Array:
	if line.size() < 2:
		return line
	var out := line.duplicate()
	for end in 2:
		var p: Vector3 = out[0] if end == 0 else out[out.size() - 1]
		var q: Vector3 = out[1] if end == 0 else out[out.size() - 2]
		var dir := Vector3(p.x - q.x, 0.0, p.z - q.z)
		if dir.length_squared() < 0.0001:
			continue
		dir = dir.normalized()
		# how far the ground strays from the end height over the next few metres
		var probe := p + dir * 4.0
		var dh := get_height(probe.x, probe.z) - p.y
		if absf(dh) < 0.3:
			continue
		var length := clampf(absf(dh) * 6.0, 4.0, 15.0)
		var ext := PackedVector3Array()
		var steps := ceili(length)
		# Hermite curve: leaves the end with the line's own grade and meets the ground at the far
		# end with the ground's grade, so there is no kink at either end of the ramp
		var far := p + dir * length
		var h_far := get_height(far.x, far.z)
		var run := Vector2(p.x - q.x, p.z - q.z).length()
		var m0 := (p.y - q.y) / maxf(run, 0.01)
		var a1 := far - dir
		var b1 := far + dir
		var m1 := (get_height(b1.x, b1.z) - get_height(a1.x, a1.z)) * 0.5
		for k in range(1, steps + 1):
			var t := float(k) / steps
			var c := p + dir * (length * t)
			var t2 := t * t
			var t3 := t2 * t
			c.y = (2.0 * t3 - 3.0 * t2 + 1.0) * p.y + (t3 - 2.0 * t2 + t) * length * m0 				+ (-2.0 * t3 + 3.0 * t2) * h_far + (t3 - t2) * length * m1
			ext.append(c)
		if end == 0:
			ext.reverse()
			ext.append_array(out)
			out = ext
		else:
			out.append_array(ext)
	return out


## Shared by the line tools (berm, trail, bank wall). For every vertex within `reach` of the
## polyline `pts` (x, z): Vector4(distance, segment k (from 1), u on it, signed side). The side is
## measured against the line's smoothed tangent at the closest point, so it's continuous across
## segment joints (a per-segment tangent creases the ground at every bend).
func line_cells(pts: PackedVector2Array, reach: float) -> Dictionary:
	var count := pts.size()
	var tang := PackedVector2Array()
	tang.resize(count)
	for k in count:
		var t := pts[mini(k + 2, count - 1)] - pts[maxi(k - 2, 0)]
		tang[k] = t.normalized() if t.length_squared() > 1e-8 else Vector2.RIGHT
	var best := {}
	for k in range(1, count):
		var a := pts[k - 1]
		var b := pts[k]
		var run := b - a
		var length2 := run.length_squared()
		if length2 < 1e-6:
			continue
		for z in range(maxi(1, floori(minf(a.y, b.y) - reach + HALF)), mini(N - 2, ceili(maxf(a.y, b.y) + reach + HALF)) + 1):
			for x in range(maxi(1, floori(minf(a.x, b.x) - reach + HALF)), mini(N - 2, ceili(maxf(a.x, b.x) + reach + HALF)) + 1):
				var offset := Vector2(x - HALF, z - HALF) - a
				var u := clampf(offset.dot(run) / length2, 0.0, 1.0)
				var distance := (offset - run * u).length()
				var index := z * N + x
				if distance < ((best[index] as Vector4).x if best.has(index) else reach):
					best[index] = Vector4(distance, float(k), u, 0.0)
	for index: int in best:
		var v: Vector4 = best[index]
		var k := int(v.y)
		var tangent := tang[k - 1].lerp(tang[k], v.z).normalized()
		var cell := Vector2(index % N - HALF, index / N - HALF)
		var side := tangent.cross(cell - pts[k - 1].lerp(pts[k], v.z))
		v.w = v.x * (1.0 if side >= 0.0 else -1.0)
		best[index] = v
	return best


## Height of the ground blurred over about 2 m around one vertex: the base that back slopes and
## shoulders ease into, so a built feature doesn't copy every small bump at its edges.
func soft_height(index: int) -> float:
	var x := index % N
	var z := index / N
	var acc := 0.0
	var wsum := 0.0
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			var w := 3.0 - absf(dx) * 0.5 - absf(dz) * 0.5
			acc += heights[clampi(z + dz, 0, N - 1) * N + clampi(x + dx, 0, N - 1)] * w
			wsum += w
	return acc / wsum


## Per point of a line: how far a fill / cut slope must run from height `top[k]` (at `from`
## metres out on side `side`, +1 left of the line's direction, 0 both sides) so it meets the ground
## at about `angle` degrees, between `least` and `most` metres; eased along the line.
func fill_runs(pts: PackedVector2Array, top: PackedFloat32Array, from: float, side: float, angle: float,
		least: float, most: float) -> PackedFloat32Array:
	var count := pts.size()
	var out := PackedFloat32Array()
	out.resize(count)
	var slope := tan(deg_to_rad(angle))
	for k in count:
		var t := (pts[mini(k + 2, count - 1)] - pts[maxi(k - 2, 0)]).normalized()
		var left := Vector2(-t.y, t.x)
		var need := least
		for sgn: float in ([side] if side != 0.0 else [1.0, -1.0]):
			for probe: float in [0.5, 1.5, 3.0, 5.0, 7.5]:
				# a cell `probe` m beyond the edge, `drop` off the top, needs the run to reach
				# past it at that slope: run >= drop / slope (+ the probe distance it sits at,
				# since the slope starts at the edge, minus nothing: measured from the edge)
				var q := pts[k] + left * sgn * (from + probe)
				var drop := absf(top[k] - get_height(q.x, q.y))
				need = maxf(need, drop / slope + 1.0)
		out[k] = minf(need, most)
	return _smooth(out, 4, 2)


## How far past one end of a line its fade-out must run so the ground it leaves at height `top`
## meets the ground ahead (`dir`, pointing away from the line) at about 26 degrees: 3..12 m.
## One value per end, so neighbouring cells fade together (a per-cell length notches the corner).
func end_run(p: Vector2, dir: Vector2, top: float, least := 3.0, most := 12.0) -> float:
	var need := least
	for probe: float in [1.0, 2.5, 4.5, 7.0, 10.0]:
		var q := p + dir.normalized() * probe
		need = maxf(need, absf(top - get_height(q.x, q.y)) / tan(deg_to_rad(26.0)) + 1.0)
	return minf(need, most)


## A few soft passes over the target heights of a built footprint ({index: height}): irons the
## 1 m grid steps out without moving the outline (cells outside the footprint aren't read).
static func smooth_targets(targets: Dictionary, passes: int, self_w := 4.0) -> Dictionary:
	for _pass in passes:
		var next := targets.duplicate()
		for index: int in targets:
			var acc: float = targets[index] * self_w
			var wsum := self_w
			for off: int in [1, -1, N, -N]:
				if targets.has(index + off):
					acc += float(targets[index + off])
					wsum += 1.0
			next[index] = acc / wsum
		targets = next
	return targets


## Scooped berm along `line` (entry, apex, exit, any spacing), always smooth however the points
## were clicked. The centreline is resampled and eased (no kink at the apex), the floor follows the
## ground under it but heavily smoothed, and every cell is shaped by its true distance to that
## line, so the profile has no seams between segments. Across the trail the tread dishes slightly
## and curves up into a concave outside wall (`wall` metres at the apex) with a rounded crest;
## behind the crest the back slope runs down into a smoothed copy of the ground (cut into it where
## the hill is higher). The outside comes from the line's own curvature (`turn` only decides a
## straight line). Wall height eases in and out over the first and last third. A last masked
## smoothing pass irons the 1 m grid steps out of the whole footprint.
func build_berm(line: PackedVector3Array, width: float, wall: float, turn: float, surface: float) -> void:
	if line.size() < 2:
		return
	# centreline every 0.5 m, then eased (ends fixed) so the curvature has no kinks
	var pts := PackedVector2Array([Vector2(line[0].x, line[0].z)])
	for k in range(1, line.size()):
		var a := Vector2(line[k - 1].x, line[k - 1].z)
		var b := Vector2(line[k].x, line[k].z)
		var n := maxi(1, ceili(a.distance_to(b) / 0.5))
		for m in range(1, n + 1):
			pts.append(a.lerp(b, float(m) / n))
	var count := pts.size()
	if count < 4:
		return
	for _pass in 12:
		var sm := pts.duplicate()
		for k in range(1, count - 1):
			sm[k] = pts[k] * 0.5 + (pts[k - 1] + pts[k + 1]) * 0.25
		pts = sm
	var along := PackedFloat32Array([0.0])
	for k in range(1, count):
		along.append(along[k - 1] + pts[k].distance_to(pts[k - 1]))
	var total := maxf(along[count - 1], 0.01)
	# turn direction from the geometry: positive cross = turning toward +cross side (the inside)
	var bend := 0.0
	for k in range(1, count - 1):
		bend += (pts[k] - pts[k - 1]).cross(pts[k + 1] - pts[k])
	var inside_sign := signf(bend) if absf(bend) > 0.05 else -signf(turn)
	if inside_sign == 0.0:
		inside_sign = 1.0
	# floor: the ground under the line, smoothed along it (about 4 m each way, 4 passes)
	var floor_h := PackedFloat32Array()
	floor_h.resize(count)
	for k in count:
		floor_h[k] = get_height(pts[k].x, pts[k].y)
	for _pass in 4:
		var sm := floor_h.duplicate()
		for k in count:
			var acc := 0.0
			var wsum := 0.0
			for d in range(-8, 9):
				var q := clampi(k + d, 0, count - 1)
				var wq := 1.0 - absf(d) / 9.0
				acc += floor_h[q] * wq
				wsum += wq
			sm[k] = acc / wsum
		floor_h = sm
	var hw := width * 0.5
	var crest := maxf(0.8, wall * 0.4)                    # rounded top beyond the tread edge
	# the back slope runs as far as it must to meet the ground at about 24 degrees (a berm on a
	# falling hillside gets a long tail, never a cliff); the inside verge likewise
	var tops := PackedFloat32Array()
	tops.resize(count)
	for k in count:
		var t := along[k] / total
		tops[k] = floor_h[k] + wall * 1.12 * smoothstep(0.0, 0.33, t) * (1.0 - smoothstep(0.67, 1.0, t))
	var backs := fill_runs(pts, tops, hw + crest, -inside_sign, 24.0, wall / tan(deg_to_rad(30.0)) + 1.5, 16.0)
	var verges := fill_runs(pts, floor_h, hw, inside_sign, 24.0, 2.5, 10.0)
	var back_max := 0.0
	var verge_max := 0.0
	for k in count:
		back_max = maxf(back_max, backs[k])
		verge_max = maxf(verge_max, verges[k])
	var fade0 := end_run(pts[0], pts[0] - pts[1], floor_h[0])
	var fade1 := end_run(pts[count - 1], pts[count - 1] - pts[count - 2], floor_h[count - 1])
	var reach := hw + maxf(maxf(crest + back_max, verge_max), maxf(fade0, fade1)) + 1.5
	# every cell in reach: true distance to the line, which side, how far along
	var best := line_cells(pts, reach)
	var target_of := {}
	var blend_of := {}
	for index: int in best:
		var v: Vector4 = best[index]
		var k := int(v.y)
		var u := v.z
		var a := pts[k - 1]
		var b := pts[k]
		var cell := Vector2(index % N - HALF, index / N - HALF)
		var closest := a.lerp(b, u)
		var lat := -v.w * inside_sign                                # + toward the outside
		var t := lerpf(along[k - 1], along[k], u) / total
		var ramp := smoothstep(0.0, 0.33, t) * (1.0 - smoothstep(0.67, 1.0, t))
		var hgt := wall * ramp
		var fl := lerpf(floor_h[k - 1], floor_h[k], u)
		var ground := soft_height(index)
		var back := lerpf(backs[k - 1], backs[k], u)
		var verge := lerpf(verges[k - 1], verges[k], u)
		var target: float
		var blend := 1.0
		if lat <= -hw:
			# inside verge: ease from the tread back to the ground
			var d := (-lat - hw) / verge
			target = lerpf(fl, ground, smoothstep(0.0, 1.0, d))
			blend = 1.0 - smoothstep(0.75, 1.0, d)
		elif lat <= hw:
			# tread: slight dish, then a concave curve up the wall
			var q := (lat + hw) / (2.0 * hw)
			target = fl - 0.06 * hgt * sin(PI * q) + hgt * q * q * (3.0 - 2.0 * q) * 0.35 + hgt * 0.65 * pow(q, 2.4)
		elif lat <= hw + crest:
			# rounded crest: keeps rising a little and flattens (slope matches the wall at its foot)
			var c := (lat - hw) / crest
			target = fl + hgt * (1.0 + 0.12 * sin(c * PI * 0.5))
		else:
			# back slope down into the ground
			var top := fl + hgt * 1.12
			var d := (lat - hw - crest) / back
			target = lerpf(top, ground, smoothstep(0.0, 1.0, d))
			blend = 1.0 - smoothstep(0.75, 1.0, d)
		if lat > hw:
			target = maxf(target, minf(ground, fl + hgt * 1.12))   # cut into a higher hillside
		# beyond the first / last point: ease out to the ground
		var past := 0.0
		if (k == 1 and u <= 0.0) or (k == count - 1 and u >= 1.0):
			var end_dir := (pts[1] - pts[0]) if k == 1 else (pts[count - 2] - pts[count - 1])
			past = maxf(0.0, -(cell - closest).dot(end_dir.normalized()))
		# fade out past the ends over a run that suits the height there (no cliff at a tall end)
		blend *= 1.0 - smoothstep(0.0, fade0 if k == 1 else fade1, past)
		target_of[index] = target
		blend_of[index] = blend
	# a few soft passes over the footprint iron out the 1 m grid steps
	target_of = smooth_targets(target_of, 3)
	for index: int in target_of:
		var v: Vector4 = best[index]
		var blend: float = blend_of[index]
		var lat_abs := v.x
		var paint_blend := (1.0 - smoothstep(hw + crest - 1.0, hw + crest + 1.5, lat_abs)) * blend
		var paint := lerpf(dirt[index], surface, paint_blend) if surface >= 0.0 else dirt[index]
		_set_vertex(index, Vector2(lerpf(heights[index], float(target_of[index]), blend), paint))


func has_dirty() -> bool:
	return not _dirty.is_empty() or not _fine_mesh_dirty.is_empty()


## limit: at most this many chunks (0 = all). fine_budget_ms: stop remaking fine blocks after
## this long (0 = all); the rest are left for the next call (a brush over built ground spreads
## its 25 cm work over a few redraws instead of stalling one).
func rebuild_dirty(limit := 0, fine_budget_ms := 0.0) -> void:
	sync_fine()
	var keys := _dirty.keys()
	var count := mini(limit, keys.size()) if limit > 0 else keys.size()
	for i in count:
		var key: Vector2i = keys[i]
		var mi: MeshInstance3D = _chunks[key]
		mi.mesh = _chunk_mesh(key.x * _chunk_size, key.y * _chunk_size)
		_dirty.erase(key)
	_rebuild_fine_meshes(fine_budget_ms)


func commit_collision() -> void:
	sync_fine()
	if _collision_dirty:
		_shape.map_data = _coarse_collision()
		_build_fine_collision()
		_collision_dirty = false


## The 1 m heights for the physics, ducked under the ground that has its own finer collision.
func _coarse_collision() -> PackedFloat32Array:
	if _fine_sink.is_empty():
		return heights
	var out := heights.duplicate()
	for v in _fine_sink:
		out[v] -= FINE_SINK
	return out


func save_edits(to := SAVE_PATH) -> bool:
	if career_map != "":
		return false              # (the save is the player's own map, not this one)
	if to == SAVE_PATH:
		stock = false
	var pending := to + ".tmp"
	var f := FileAccess.open_compressed(pending, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("could not save terrain edits")
		return false
	f.store_32(SAVE_VERSION)
	f.store_32(N)
	f.store_8(int(_has_ridge) | (int(has_roller_line) << 1) | (0 if _sparse_save else DENSE_SAVE)
		| (style << 3) | RIDGE_GEN2_FLAG)
	if _sparse_save:
		var bytes := PackedByteArray()
		bytes.resize(_modified.size() * 12)
		var offset := 0
		for index: int in _modified:
			var value: Vector2 = _modified[index]
			bytes.encode_u32(offset, index)
			bytes.encode_float(offset + 4, value.x)
			bytes.encode_float(offset + 8, value.y)
			offset += 12
		f.store_32(_modified.size())
		f.store_buffer(bytes)
	else:
		f.store_buffer(heights.to_byte_array())
		f.store_buffer(dirt.to_byte_array())
	f.store_var(editor_data)
	f.close()
	return DirAccess.rename_absolute(pending, to) == OK


func _load_edits(green_heights: PackedFloat32Array, green_dirt: PackedFloat32Array) -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open_compressed(SAVE_PATH, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	var version := f.get_32()
	if version not in [SAVE_VERSION, WORKSHOP_SAVE, ROLLER_SAVE, RIDGE_SAVE, LEGACY_GREEN_SAVE] or f.get_32() != N:
		return false
	var flags := f.get_8() if version >= ROLLER_SAVE else int(version == RIDGE_SAVE)
	if version == SAVE_VERSION and (flags & DENSE_SAVE) == 0:
		return _load_sparse(f, flags, green_heights, green_dirt)
	var hb := f.get_buffer(N * N * 4).to_float32_array()
	var db := f.get_buffer(N * N * 4).to_float32_array()
	if hb.size() != N * N or db.size() != N * N:
		return false
	var add_rollers := version < ROLLER_SAVE and _roller_area_clear(hb, db)
	heights = hb
	dirt = db
	_loaded_dense = true
	_has_ridge = (flags & 1) != 0
	has_roller_line = (flags & 2) != 0
	if add_rollers:
		_carve_rollers()
	if version >= WORKSHOP_SAVE:
		var data: Variant = f.get_var()
		if data is Dictionary:
			editor_data = data
	return true


func _load_sparse(f: FileAccess, flags: int, green_heights: PackedFloat32Array,
		green_dirt: PackedFloat32Array) -> bool:
	var count := f.get_32()
	if count > PATCH_READ_LIMIT:
		return false
	var bytes := f.get_buffer(count * 12)
	if bytes.size() != count * 12:
		return false
	var changes := {}
	for offset in range(0, bytes.size(), 12):
		var index := bytes.decode_u32(offset)
		var height := bytes.decode_float(offset + 4)
		var surface := bytes.decode_float(offset + 8)
		if index >= N * N or not is_finite(height) or not is_finite(surface):
			return false
		changes[index] = Vector2(height, surface)
	var data: Variant = f.get_var()
	_has_ridge = (flags & 1) != 0
	if not _has_ridge:
		heights = green_heights.duplicate()
		dirt = green_dirt.duplicate()
	if (flags & 2) != 0:
		_carve_rollers()
	if data is Dictionary:
		editor_data = data
	if editor_data.has(TEMPLATE):
		var base := template_ground(str(editor_data[TEMPLATE]))
		heights = base[0]
		dirt = base[1]
	if style == Style.RIDGELANDS and (flags & RIDGE_GEN2_FLAG) == 0 and not changes.is_empty():
		_migrate_ridge_edits(changes)
	for index: int in changes:
		var value: Vector2 = changes[index]
		heights[index] = value.x
		dirt[index] = value.y
	_modified = changes
	if changes.size() > patch_write_limit:
		_sparse_save = false        # (saved dense from here on: older versions only read sparse saves up to PATCH_LIMIT)
	return true


func _load_start(green_heights: PackedFloat32Array, green_dirt: PackedFloat32Array) -> bool:
	if OS.get_cmdline_user_args().has("--build-start") or not FileAccess.file_exists(START_LINES[style]):
		return false
	var f := FileAccess.open_compressed(START_LINES[style], FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null or f.get_32() != SAVE_VERSION or f.get_32() != N:
		return false
	return _load_sparse(f, f.get_8(), green_heights, green_dirt)


## Edits saved on the old (taller, narrower) Ridgelands hold absolute heights. Rebuild the old
## ridge shape once, and move each edited cell by the same amount above / below it onto the new
## ground, so jumps and builds keep their shape. Saved with RIDGE_GEN2_FLAG afterwards.
func _migrate_ridge_edits(changes: Dictionary) -> void:
	var keep_h := heights
	var keep_d := dirt
	var keep_lo := _r_lo
	var keep_hi := _r_hi
	heights = PackedFloat32Array()
	heights.resize(N * N)
	dirt = PackedFloat32Array()
	dirt.resize(N * N)
	_ridge_legacy = true
	_ridgelands_heights(_seed)
	_ridge_legacy = false
	var old := heights
	heights = keep_h
	dirt = keep_d
	_r_lo = keep_lo
	_r_hi = keep_hi
	_ridgelands_noise(_seed)             # back to the new ridges' noise settings (far_height)
	for index: int in changes:
		var v: Vector2 = changes[index]
		changes[index] = Vector2(_original_heights[index] + (v.x - old[index]), v.y)
	print("terrain: moved %d Ridgelands edits onto the new ridges" % changes.size())


func _index_saved_changes() -> void:
	for index in heights.size():
		if heights[index] != _original_heights[index] or dirt[index] != _original_dirt[index]:
			_track_modified(index, Vector2(heights[index], dirt[index]))
			if not _sparse_save:
				break


func _track_modified(index: int, value: Vector2) -> void:
	_modified[index] = value
	if _modified.size() > patch_write_limit:
		_modified.clear()
		_sparse_save = false


static func clear_saved_edits() -> void:
	var st := saved_style()
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	if st != default_style:
		_write_blank(st)         # a reset keeps you on the same map


func map_title() -> String:
	if career_map != "":
		return "The Pit"
	if is_flat_grass():
		return "Flat Grass"
	if is_stitches():
		return TenStitches.TITLE
	return "Virgin Ridges" if is_virgin() else STYLE_NAMES[style]


## Which ground the current save is for (no save = Green Hills).
static func saved_style() -> int:
	return style_of_file(SAVE_PATH)


## Which ground a map save file is for.
static func style_of_file(path: String) -> int:
	if not FileAccess.file_exists(path):
		return default_style
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null or f.get_length() < 9:
		return default_style
	var version := f.get_32()
	if f.get_32() != N:
		return default_style
	if version < ROLLER_SAVE:
		return Style.GREEN_HILLS     # saves from before map styles existed are all Green Hills
	return clampi((f.get_8() >> 3) & 3, 0, Style.size() - 1)


## Puts the current map's save aside and brings back the other style's (or a fresh one).
## Reload the scene afterwards.
static func switch_style(to: int) -> void:
	var from := saved_style()
	if from == to:
		return
	DirAccess.make_dir_recursive_absolute("user://maps")
	var live := ProjectSettings.globalize_path(SAVE_PATH)
	var mine := ProjectSettings.globalize_path(MAP_STASH % STYLE_KEYS[from])
	var theirs := ProjectSettings.globalize_path(MAP_STASH % STYLE_KEYS[to])
	if FileAccess.file_exists(mine):
		DirAccess.remove_absolute(mine)
	if FileAccess.file_exists(live):
		DirAccess.rename_absolute(live, mine)
	if FileAccess.file_exists(theirs):
		DirAccess.rename_absolute(theirs, live)
	elif to != default_style:
		_write_blank(to)         # no file at all means the default map


## Snapshots: copies of the live save the Workshop takes as you build (when you start changing a
## map, then every few minutes), per project, newest kept. Restoring one first snapshots what's there.
const SNAP_DIR := "user://snapshots/%s"
const SNAP_KEEP := 20


static func _snap_dir() -> String:
	var st := saved_style()
	return (SNAP_DIR % STYLE_KEYS[st]) + "/" + Projects.active_id(st)      # (each project keeps its own)


## Copies the live save aside. why: "open" (as it was when you started), "auto", "restore".
static func take_snapshot(why: String) -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var dir := _snap_dir()
	DirAccess.make_dir_recursive_absolute(dir)
	var to := "%s/%d_%s.bin" % [dir, int(Time.get_unix_time_from_system() * 1000.0), why]
	if DirAccess.copy_absolute(ProjectSettings.globalize_path(SAVE_PATH), ProjectSettings.globalize_path(to)) != OK:
		return false
	var all := snapshots()
	for k in range(SNAP_KEEP, all.size()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(all[k].path))
	return true


## This world's snapshots, newest first: [{path, time (unix s), why}].
static func snapshots() -> Array:
	var out := []
	var dir := _snap_dir()
	for f: String in DirAccess.get_files_at(dir):
		var parts := f.get_basename().split("_", true, 1)
		if f.get_extension() != "bin" or parts.size() != 2 or not parts[0].is_valid_int():
			continue
		out.append({"path": dir + "/" + f, "time": int(parts[0]) / 1000.0, "why": parts[1]})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time > b.time)
	return out


## Puts a snapshot back as the live save (after snapshotting the live one). Reload the scene after.
static func restore_snapshot(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)      # (read first: snapshotting may prune it)
	if bytes.is_empty():
		return false
	take_snapshot("restore")
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true


## [heights, dirt] of a project template's ground. "flat": level at 0 m. "hillside": a long
## smooth slope falling to the north (the way a rider faces at the start) with a broad gully down
## the middle and slow rolls: about 5-10° down the middle, up to 16° far out on the sides. Room for a
## line from top to bottom.
static func template_ground(kind: String) -> Array:
	var h := PackedFloat32Array()
	h.resize(N * N)
	var d := PackedFloat32Array()
	d.resize(N * N)
	if kind == VIRGIN_TEMPLATE:
		var real := virgin_heights()
		if real.size() == N * N:
			return [real, d]
	if kind == STITCHES_TEMPLATE:
		var steep := TenStitches.ground()
		if not steep.is_empty():
			return steep
	if kind == TUTORIAL_TEMPLATE:
		if _tutorial_ground.is_empty():
			_tutorial_ground = TutorialCourse.ground()
		return [(_tutorial_ground[0] as PackedFloat32Array).duplicate(), (_tutorial_ground[1] as PackedFloat32Array).duplicate()]
	if kind == "hillside":
		for j in N:
			var z := float(j) - HALF
			for i in N:
				var x := float(i) - HALF
				h[j * N + i] = 0.14 * (z + HALF) + 0.00035 * x * x \
					+ 3.0 * sin(x * 0.021 + 0.7) * cos(z * 0.017) + 1.5 * sin(z * 0.031 + x * 0.006)
	return [h, d]


## Virgin Ridges: real ground near Virgin, Utah, a 512 m square (north up = -z, 1 m cells) from
## the USGS 3D Elevation Program (public domain; see CREDITS.md; rebuilt by tools/make_virgin_ridges.py).
## Heights above the box's lowest point. Empty if the file is missing.
const VIRGIN_TEMPLATE := "virgin"
## Career mode's map ("pit"; "" = not in career): set before the scene loads (CareerWorld.enter), built
## into the Forest world's land in memory. The player's own map save is neither read nor written.
static var career_map := ""
static var career_floor := 0.0      # the height of the Pit's floor
const VIRGIN_FILE := "res://assets/maps/virgin_ridges.bin"
const VIRGIN_HOME := {"point": Vector3(-230.0, 0.0, 56.0), "heading": Vector3(1.0, 0.0, 0.0), "name": "Top of the ridge"}
static var _virgin := PackedFloat32Array()
## More starts (Workshop start flags) on other ridge tops, each with a roll-in a few metres long, then
## 25-36 m of drop over 70 m without climbing (found by a search over the heights). Added once, to a
## Virgin Ridges map that has no start flags list yet.
const VIRGIN_STARTS := [
	{"point": Vector3(-98.0, 0.0, -80.0), "heading": Vector3(0.0, 0.0, -1.0), "speed": 0.0, "name": "West chute"},
	{"point": Vector3(100.0, 0.0, 178.0), "heading": Vector3(-0.259, 0.0, -0.966), "speed": 0.0, "name": "Southeast spine"},
	{"point": Vector3(-14.0, 0.0, 10.0), "heading": Vector3(0.259, 0.0, -0.966), "speed": 0.0, "name": "Centre ridge"},
	{"point": Vector3(-68.0, 0.0, 214.0), "heading": Vector3(0.966, 0.0, -0.259), "speed": 0.0, "name": "South face"},
]


## The real ground around it for the vista ring: 3.6 km square, 8 m cells, the same height base.
const VIRGIN_FAR_FILE := "res://assets/maps/virgin_ridges_far.bin"
static var _virgin_far := PackedFloat32Array()
static var _virgin_far_n := 0
static var _virgin_far_cell := 8.0


## The tutorial's course (TutorialCourse), a project on Green Hills.
const TUTORIAL_TEMPLATE := "tutorial"
static var _tutorial_ground: Array = []


func is_tutorial() -> bool:
	return str(editor_data.get(TEMPLATE, "")) == TUTORIAL_TEMPLATE


## Flat Grass (menu > Maps): level grass with nothing on it, to build on. A project on Green Hills.
## (Not "flat", the Workshop's own New project: maps people already made from that stay as they are.
## template_ground gives level ground for both, in older versions too.)
const GRASS_TEMPLATE := "grass"


func is_flat_grass() -> bool:
	return str(editor_data.get(TEMPLATE, "")) == GRASS_TEMPLATE


## Ten Stitches (menu > Maps): the built-in double-black trail, a project on the Forest world with its own
## steeper mountainside (TenStitches).
const STITCHES_TEMPLATE := "stitches"


func is_stitches() -> bool:
	return str(editor_data.get(TEMPLATE, "")) == STITCHES_TEMPLATE


func is_virgin() -> bool:
	return str(editor_data.get(TEMPLATE, "")) == VIRGIN_TEMPLATE


## Height of the real ground round Virgin Ridges at (x, z), metres (bilinear; held at the edge).
static func virgin_far(x: float, z: float) -> float:
	if _virgin_far.is_empty() and FileAccess.file_exists(VIRGIN_FAR_FILE):
		var b := FileAccess.get_file_as_bytes(VIRGIN_FAR_FILE)
		if b.size() > 12 and b.slice(0, 4).get_string_from_ascii() == "VRF1":
			var n := b.decode_u32(4)
			if b.size() == 12 + n * n * 4:
				_virgin_far_n = n
				_virgin_far_cell = b.decode_float(8)
				_virgin_far = b.slice(12).to_float32_array()
	if _virgin_far.is_empty():
		return 0.0
	var n := _virgin_far_n
	var c := float(n - 1) * 0.5
	var fx := clampf(c + x / _virgin_far_cell, 0.0, float(n - 1) - 0.001)
	var fz := clampf(c + z / _virgin_far_cell, 0.0, float(n - 1) - 0.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - float(i)
	var tz := fz - float(j)
	var a := lerpf(_virgin_far[j * n + i], _virgin_far[j * n + i + 1], tx)
	var b2 := lerpf(_virgin_far[(j + 1) * n + i], _virgin_far[(j + 1) * n + i + 1], tx)
	return lerpf(a, b2, tz)


static func virgin_heights() -> PackedFloat32Array:
	if _virgin.is_empty() and FileAccess.file_exists(VIRGIN_FILE):
		var b := FileAccess.get_file_as_bytes(VIRGIN_FILE)
		if b.size() == 8 + N * N * 4 and b.slice(0, 4).get_string_from_ascii() == "VRG1" and b.decode_u32(4) == N:
			_virgin = b.slice(8).to_float32_array()
	return _virgin


## An empty (no edits) save that only says which ground it's on.
static func _write_blank(st: int, data := {}) -> void:
	var f := FileAccess.open_compressed(SAVE_PATH, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return
	f.store_32(SAVE_VERSION)
	f.store_32(N)
	f.store_8((st << 3) | RIDGE_GEN2_FLAG)
	f.store_32(0)
	f.store_var(data)
	f.close()


# ---------------------------------------------------------------- build

func _vertex_color(idx: int, nrm: Vector3) -> Color:
	var v := _coln[idx]
	var slope := clampf((1.0 - nrm.y) * 4.0, 0.0, 1.0)
	if style == Style.RIDGELANDS:
		# olive grass, darker in the gullies and on steep shaded faces, patchy
		return R_GRASS.lerp(R_GRASS_DARK, clampf(0.3 + v * 0.8 + slope * 0.45, 0.0, 1.0) * 0.85)
	if style == Style.BADLANDS:
		return badlands_color(heights[idx], v, slope)
	if style == Style.FOREST:
		var x := float(idx % N) - HALF
		var z := float(idx / N) - HALF
		var fc := forest_color(heights[idx], v, _n_mid.get_noise_2d(x * 1.7 + 91.0, z * 1.7 - 33.0), slope)
		return CareerLand.ground_color(x, z, fc, v) if career_map != "" else fc
	var g := GRASS.lerp(GRASS_DARK, clampf(0.35 + v * 0.6 + slope * 0.3, 0.0, 1.0) * 0.6)
	# the dirt is mixed in per pixel by terrain_ground.gdshader (UV = dirt, noise)
	return g


## Editor: height contour lines on the ground (0 = off), every `step` metres.
func set_contours(alpha: float, step := 0.5) -> void:
	if _mat:
		_mat.set_shader_parameter("contour_alpha", alpha)
		_mat.set_shader_parameter("contour_step", step)


## Badlands: what the clay is at a spot, from editor_data["clay"] ([x, z, radius, rust, gravel], later
## ones over earlier ones): (rust, gravel), -1 = none here .. 0 = as the ground shader has it .. 1 = all.
func _clay_at(x: float, z: float) -> Vector2:
	var out := Vector2.ZERO
	for c: Array in editor_data.get("clay", []):
		var d := Vector2(x - float(c[0]), z - float(c[1])).length_squared()
		var r := float(c[2]) * 1.35
		if d < r * r:
			out = out.lerp(Vector2(c[3], c[4]), 1.0 - smoothstep(0.2, 1.0, sqrt(d) / r))
	return out


func _chunk_mesh(ci: int, cj: int) -> ArrayMesh:
	var side := _chunk_size + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	uvs.resize(side * side)
	verts.resize(side * side)
	norms.resize(side * side)
	cols.resize(side * side)
	var clay := false                  # any of the clay patches in this chunk?
	var paint := PackedVector2Array()
	if style == Style.BADLANDS:
		var box := Rect2(ci - HALF, cj - HALF, _chunk_size, _chunk_size)
		for c: Array in editor_data.get("clay", []):
			clay = clay or box.grow(float(c[2]) * 1.35).has_point(Vector2(c[0], c[1]))
		if clay:
			paint.resize(side * side)
	var vi := 0
	for j in range(cj, cj + side):
		for i in range(ci, ci + side):
			var idx := j * N + i
			var hh := heights[idx]
			var nrm := _normal_at(i, j)
			verts[vi] = Vector3(float(i) - HALF, hh, float(j) - HALF)
			norms[vi] = nrm
			cols[vi] = _vertex_color(idx, nrm)
			uvs[vi] = Vector2(dirt[idx], _coln[idx])
			if clay:
				paint[vi] = _clay_at(verts[vi].x, verts[vi].z)
			vi += 1
	var index := _grid
	var lods := _lods
	var fine := _fine_in_chunk(ci, cj)
	if not fine.is_empty():
		# built jumps in this chunk: their cells are drawn at 25 cm instead (and the chunk keeps
		# its full grid at any distance)
		lods = {}
		index = PackedInt32Array()
		for j in _chunk_size:
			for i in _chunk_size:
				if _fine_ring.has((cj + j) * N + ci + i):
					continue
				var s := j * side + i
				index.append_array([s, s + 1, s + side, s + 1, s + side + 1, s + side])
		# (the fine cells themselves are drawn by _fine_block_mesh)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	if clay:
		arr[Mesh.ARRAY_TEX_UV2] = paint
	arr[Mesh.ARRAY_INDEX] = index
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], lods)
	am.surface_set_material(0, _mat)
	return am


## Remakes the meshes of the fine blocks that changed.
func _rebuild_fine_meshes(budget_ms := 0.0) -> void:
	var until := Time.get_ticks_usec() + int(budget_ms * 1000.0)
	for b: Vector2i in _fine_mesh_dirty.keys():
		if budget_ms > 0.0 and Time.get_ticks_usec() > until:
			return
		_fine_mesh_dirty.erase(b)
		var mi: MeshInstance3D = _fine_meshes.get(b)
		var am := _fine_block_mesh(b)
		if am == null:
			if mi:
				mi.queue_free()
				_fine_meshes.erase(b)
			continue
		if mi == null:
			mi = MeshInstance3D.new()
			add_child(mi)
			_fine_meshes[b] = mi
		mi.mesh = am


## One 16 m piece's fine cells at 25 cm (its four 8 m blocks), coloured like the chunk under them.
func _fine_block_mesh(b: Vector2i) -> ArrayMesh:
	var cells := PackedInt32Array()
	for sub: Vector2i in [b * 2, b * 2 + Vector2i(1, 0), b * 2 + Vector2i(0, 1), b * 2 + Vector2i(1, 1)]:
		if _fine_block_cells.has(sub):
			cells.append_array(_fine_block_cells[sub])
	if cells.is_empty():
		return null
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var index := PackedInt32Array()
	var clay := style == Style.BADLANDS and not (editor_data.get("clay", []) as Array).is_empty()
	var paint := PackedVector2Array()
	var corner_col := {}
	# Ten Stitches: a tread narrower than the 1 m grid can show has its own 25 cm dirt, until it's painted over
	var own_dirt: PackedByteArray = TenStitches.data().get("fdirt", PackedByteArray()) if is_stitches() else PackedByteArray()
	for c: int in cells:
		var geo := _fine_cell(c)
		var first := verts.size()
		verts.append_array(geo[1])
		norms.append_array(geo[2])
		var cc := []
		var cu := []
		var cp := []
		for k: int in [c, c + 1, c + N, c + N + 1]:
			if not corner_col.has(k):
				var nrm := _normal_at(k % N, k / N)
				var pos := Vector2(float(k % N) - HALF, float(k / N) - HALF)
				corner_col[k] = [_vertex_color(k, nrm), Vector2(dirt[k], _coln[k]), _clay_at(pos.x, pos.y) if clay else Vector2.ZERO]
			cc.append(corner_col[k][0])
			cu.append(corner_col[k][1])
			cp.append(corner_col[k][2])
		var own := -1
		if not own_dirt.is_empty() and dirt[c] == _original_dirt[c] and dirt[c + 1] == _original_dirt[c + 1] \
				and dirt[c + N] == _original_dirt[c + N] and dirt[c + N + 1] == _original_dirt[c + N + 1]:
			own = TenStitches.dirt_index(c)
		for q in 5:
			for p in 5:
				var u := p * 0.25
				var t := q * 0.25
				cols.append((cc[0] as Color).lerp(cc[1], u).lerp((cc[2] as Color).lerp(cc[3], u), t))
				var uv := (cu[0] as Vector2).lerp(cu[1], u).lerp((cu[2] as Vector2).lerp(cu[3], u), t)
				if own >= 0:
					uv.x = own_dirt[own + q * 5 + p] / 127.5
				uvs.append(uv)
				if clay:
					paint.append((cp[0] as Vector2).lerp(cp[1], u).lerp((cp[2] as Vector2).lerp(cp[3], u), t))
		for k: int in FINE_TRIS:
			index.append(first + k)
	if verts.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	if clay:
		arr[Mesh.ARRAY_TEX_UV2] = paint
	arr[Mesh.ARRAY_INDEX] = index
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _mat)
	return am


func _fine_in_chunk(ci: int, cj: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	if _fine_ring.is_empty():
		return out
	for bj in range(cj / FINE_BLOCK, (cj + _chunk_size) / FINE_BLOCK):
		for bi in range(ci / FINE_BLOCK, (ci + _chunk_size) / FINE_BLOCK):
			if _fine_block_cells.has(Vector2i(bi, bj)):
				out.append_array(_fine_block_cells[Vector2i(bi, bj)])
	return out


func _build_mesh() -> void:
	edit_serial += 1
	_grid = _grid_indices(_chunk_size, 1)
	if true:   # all platforms; Graphics' "Level of detail" sets viewport.mesh_lod_threshold
		_lods = {0.07: _grid_indices(_chunk_size, 2), 0.22: _grid_indices(_chunk_size, 4),
			0.52: _grid_indices(_chunk_size, 8)}
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://scripts/terrain_ground.gdshader")
	Graphics.style_material(_mat)
	_mat.set_shader_parameter("noise_table", Graphics.noise_table())
	var rl := style == Style.RIDGELANDS
	_mat.set_shader_parameter("dirt_color", R_DIRT if rl else DIRT)
	_mat.set_shader_parameter("dirt_dark", R_DIRT_DARK if rl else DIRT_DARK)
	_mat.set_shader_parameter("loam_color", R_LOAM if rl else LOAM)
	if style == Style.BADLANDS:
		# ridden clay: a warm dusty line, no dark loam band (the verge is clay too)
		_mat.set_shader_parameter("dirt_color", Color(0.70, 0.56, 0.43))
		_mat.set_shader_parameter("dirt_dark", Color(0.56, 0.44, 0.33))
		_mat.set_shader_parameter("loam_color", Color(0.74, 0.66, 0.55))
	elif style == Style.FOREST:
		_mat.set_shader_parameter("dirt_color", Color(0.60, 0.54, 0.46))
		_mat.set_shader_parameter("dirt_dark", Color(0.45, 0.39, 0.32))
		_mat.set_shader_parameter("loam_color", Color(0.36, 0.30, 0.23))
	if career_map != "":
		# Vermont in mud season: dark, damp brown loam, not the forest world's grey-beige
		_mat.set_shader_parameter("dirt_color", Color(0.50, 0.39, 0.28))
		_mat.set_shader_parameter("dirt_dark", Color(0.36, 0.27, 0.19))
		_mat.set_shader_parameter("loam_color", Color(0.25, 0.20, 0.15))
		_mat.set_shader_parameter("ff_soil", Color(0.185, 0.152, 0.115))
		_mat.set_shader_parameter("ff_tread", Color(0.335, 0.27, 0.205))
		_mat.set_shader_parameter("ff_iron", 0.6)
		if CareerSeason.dry():             # chapter 2: it's dried out, pale and dusty
			_mat.set_shader_parameter("dirt_color", Color(0.64, 0.565, 0.465))
			_mat.set_shader_parameter("dirt_dark", Color(0.495, 0.425, 0.335))
			_mat.set_shader_parameter("loam_color", Color(0.40, 0.325, 0.24))
			_mat.set_shader_parameter("ff_soil", Color(0.325, 0.275, 0.212))
			_mat.set_shader_parameter("ff_tread", Color(0.530, 0.468, 0.385))
			_mat.set_shader_parameter("ff_iron", 0.85)
	_mat.set_shader_parameter("ground_kind", [0, 0, 1, 2][style])
	Graphics.style_material(_mat)          # again: the forest floor's photos depend on the kind
	for cj in range(0, N - 1, _chunk_size):
		for ci in range(0, N - 1, _chunk_size):
			var mi := MeshInstance3D.new()
			mi.mesh = _chunk_mesh(ci, cj)
			add_child(mi)
			_chunks[Vector2i(ci / _chunk_size, cj / _chunk_size)] = mi
	for b: Vector2i in _fine_block_cells:
		_fine_mesh_dirty[b / 2] = true
	_rebuild_fine_meshes()


## Keep the original 1 m vertices around every tile boundary. A neighboring
## tile can change detail independently without leaving cracks along the seam.
static func _grid_indices(chunk: int, step: int) -> PackedInt32Array:
	var side := chunk + 1
	var indices := PackedInt32Array()
	for row in range(0, chunk, step):
		for col in range(0, chunk, step):
			var start := row * side + col
			var top_right := start + step
			var bottom_left := start + step * side
			var bottom_right := bottom_left + step
			if step == 1 or (row > 0 and col > 0 and row < chunk - step and col < chunk - step):
				indices.append_array(PackedInt32Array([start, top_right, bottom_left, top_right, bottom_right, bottom_left]))
				continue
			var ring := PackedInt32Array()
			for n in range(0, step, 1 if row == 0 else step):
				ring.append(start + n)
			for n in range(0, step, 1 if col == chunk - step else step):
				ring.append(top_right + n * side)
			for n in range(0, step, 1 if row == chunk - step else step):
				ring.append(bottom_right - n)
			for n in range(0, step, 1 if col == 0 else step):
				ring.append(bottom_left - n * side)
			var center := start + (step / 2) * (side + 1)
			for n in ring.size():
				indices.append(center)
				indices.append(ring[n])
				indices.append(ring[(n + 1) % ring.size()])
	return indices


func _build_collision() -> void:
	_shape = HeightMapShape3D.new()
	_shape.map_width = N
	_shape.map_depth = N
	_shape.map_data = _coarse_collision()
	_build_fine_collision()
	_collision_dirty = false
	var cs := CollisionShape3D.new()
	cs.shape = _shape
	add_child(cs)
