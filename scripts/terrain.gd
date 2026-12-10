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

enum Tool { RAISE, LOWER, SMOOTH, FLATTEN, TRAIL, ERASE, ROUGHEN, PAINT, CLEAR, RESTORE, PATH, LIP, JUMP, OBJECT, WOOD, SPAWN, BERM, GATE, BLOCKS }

## Map styles. The style travels in the save file (flag STYLE_FLAG), so shared / co-edited /
## backed-up maps load on the right ground; the other style's edits wait in user://maps.
enum Style { GREEN_HILLS, RIDGELANDS }
const STYLE_NAMES := ["Green Hills", "Ridgelands"]
const STYLE_KEYS := ["green_hills", "ridgelands"]
const STYLE_FLAG := 8
# Ridgelands palette: warm olive grass, orange sandy dirt
const R_GRASS := Color(0.36, 0.50, 0.10)
const R_GRASS_DARK := Color(0.26, 0.40, 0.07)
const R_DIRT := Color(0.80, 0.53, 0.28)
const R_DIRT_DARK := Color(0.64, 0.40, 0.19)
const R_LOAM := Color(0.52, 0.38, 0.22)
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
var _r_ridge := FastNoiseLite.new()
var _r_warp := FastNoiseLite.new()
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
	style = saved_style()
	_init_noise(sd)
	_spawn_h = _raw_height(SPAWN.x, SPAWN.y)
	heights.resize(N * N)
	dirt.resize(N * N)
	dirt.fill(0.0)
	_coln.resize(N * N)
	var ridgelands := style == Style.RIDGELANDS
	trail_w = 4.5 if ridgelands else TRAIL_W
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			heights[j * N + i] = 0.0 if ridgelands else _base_height(x, z)
			_coln[j * N + i] = _n_col.get_noise_2d(x, z)
	if ridgelands:
		_ridgelands_heights(sd)
		_carve_trail(_plan_ridge_trail(), 120.0, 60.0, 30, true)
	else:
		_carve_trail(TRAIL_CTRL)
	var green_heights := heights.duplicate()
	var green_dirt := dirt.duplicate()
	if not ridgelands:
		_carve_ridge()
	_original_heights = heights.duplicate()
	_original_dirt = dirt.duplicate()
	_has_ridge = not ridgelands
	has_roller_line = false
	editor_data = {}
	_modified.clear()
	_sparse_save = true
	_loaded_dense = false
	if _load_edits(green_heights, green_dirt):
		print("terrain: loaded saved trail edits")
	elif not ridgelands:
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
	if _loaded_dense:
		_index_saved_changes()
	_build_mesh()
	_build_collision()


# ---------------------------------------------------------------- generation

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


# ---------------------------------------------------------------- Ridgelands

## Tall, rounded grass hills joined by long ridgelines: ridged noise (crests where the noise
## crosses zero), domain-warped so the ridges wander, blurred so the tops are round.
const RIDGE_RELIEF := 78.0

func _ridgelands_heights(sd: int) -> void:
	_r_ridge.seed = sd + 11
	_r_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_r_ridge.frequency = 0.0036
	_r_ridge.fractal_octaves = 2
	_r_ridge.fractal_gain = 0.35
	_r_warp.seed = sd + 12
	_r_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_r_warp.fractal_type = FastNoiseLite.FRACTAL_FBM
	_r_warp.frequency = 0.004
	_r_warp.fractal_octaves = 2
	var lo := INF
	var hi := -INF
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			var wx := x + _r_warp.get_noise_2d(x, z) * 40.0
			var wz := z + _r_warp.get_noise_2d(x + 517.0, z - 211.0) * 40.0
			var h := _r_ridge.get_noise_2d(wx, wz) + 0.45 * _n_big.get_noise_2d(x, z)
			heights[j * N + i] = h
			lo = minf(lo, h)
			hi = maxf(hi, h)
	for k in N * N:
		var t := clampf((heights[k] - lo) / maxf(hi - lo, 0.001), 0.0, 1.0)   # (float32 rounding can dip below lo)
		heights[k] = pow(t, 1.5) * RIDGE_RELIEF
	heights = _blur2d(heights, N, 4, 2)
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			heights[j * N + i] += _n_mid.get_noise_2d(x, z) * 1.2 + _n_small.get_noise_2d(x, z) * 0.25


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

	func _compute_cost(a: int, b: int) -> float:
		var d := get_point_position(a).distance_to(get_point_position(b))
		var grade := (h[b] - h[a]) / d
		var c := d * (1.0 + 2.5 * (1.0 - crest[b]))     # likes crests, but will contour round knobs
		if grade > 0.0:
			c += d * grade * 120.0                                # climbing
		else:
			c += d * 200.0 * pow(maxf(-grade - 0.22, 0.0), 2.0)   # steeper than ~12 deg
		return c

	func _estimate_cost(a: int, b: int) -> float:
		return get_point_position(a).distance_to(get_point_position(b))


func _plan_ridge_trail() -> Array:
	const C := 4                      # grid step (m)
	var w := (N - 1) / C + 1          # 129
	var pl := RidgePlanner.new()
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
	var start := -1
	for cj in range(margin, w - margin):
		for ci in range(margin, w - margin):
			var k := cj * w + ci
			pl.add_point(k, Vector2(ci * C, cj * C))
			if start < 0 or pl.h[k] > pl.h[start]:
				start = k
	for cj in range(margin, w - margin):
		for ci in range(margin, w - margin):
			var k := cj * w + ci
			for o: Vector2i in [Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(-1, 1)]:
				var x := ci + o.x
				var y := cj + o.y
				if x >= margin and y >= margin and x < w - margin and y < w - margin:
					pl.connect_points(k, y * w + x)
	var sp := pl.get_point_position(start)
	# end candidates: the lowest ground in each 64 m block far enough away; keep the route that
	# climbs least (a trail that has to cross a valley to reach its end climbs out of it)
	var best_in := {}
	for k: int in pl.get_point_ids():
		var pos := pl.get_point_position(k)
		if pos.distance_to(sp) < 260.0:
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
	print("ridgelands: trail %d pts" % pts.size())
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
	var dirt_edge := 2.5 if trail_w >= TRAIL_W else 1.0      # Ridgelands: a crisp narrow ribbon
	var ri := core + 7.0
	for idx in N * N:
		var k := best_k[idx]
		if k < 0:
			continue
		var lat := best_lat[idx]
		var al := absf(lat)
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
		dirt[idx] = 1.0 - smoothstep(core - 0.5, core + dirt_edge, al)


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
	var h10 := heights[j * N + i + 1]
	var h01 := heights[(j + 1) * N + i]
	# same triangle split as the render mesh and the Jolt heightmap: diagonal (i+1, j)-(i, j+1),
	# so anything placed with this sits exactly on the ground you see and ride
	if tx + tz <= 1.0:
		var h00 := heights[j * N + i]
		return h00 + (h10 - h00) * tx + (h01 - h00) * tz
	var h11 := heights[(j + 1) * N + i + 1]
	return h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)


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
	if style == Style.RIDGELANDS and _trail.size() > 30:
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
	# a spike. Small sizes (down to 1 m) keep shrinking, but the falloff reaches out to at least
	# 1.5 m so the neighbours always take part: a 1 m dab is a soft bump about 3 m across.
	radius = maxf(radius, 1.0)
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
				Tool.ERASE, Tool.CLEAR:
					d = move_toward(d, 0.0, w * strength * dt * 0.75)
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


func begin_edit() -> void:
	_patch = {}
	_editing = true


func end_edit() -> Dictionary:
	_editing = false
	var changes := _patch
	_patch = {}
	return changes


func restore_patch(patch: Dictionary, redo: bool) -> void:
	for index: int in patch:
		var change: Vector4 = patch[index]
		_set_vertex(index, Vector2(change.z, change.w) if redo else Vector2(change.x, change.y))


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
	if net_collect and not _remote:
		net_changes[index] = true
	if _editing and not _remote:     # a collaborator's change is not part of your undo step
		var change: Vector4 = _patch.get(index, Vector4(before.x, before.y, before.x, before.y))
		_patch[index] = Vector4(change.x, change.y, value.x, value.y)
	heights[index] = value.x
	dirt[index] = value.y
	if _sparse_save:
		if _original_heights[index] == heights[index] and _original_dirt[index] == dirt[index]:
			_modified.erase(index)
		else:
			_track_modified(index, Vector2(heights[index], dirt[index]))
	_collision_dirty = _collision_dirty or not is_equal_approx(before.x, value.x)
	var row := index / N
	var col := index % N
	for cj in range(maxi(row - 1, 0) / _chunk_size, mini(row + 1, N - 2) / _chunk_size + 1):
		for ci in range(maxi(col - 1, 0) / _chunk_size, mini(col + 1, N - 2) / _chunk_size + 1):
			_dirty[Vector2i(ci, cj)] = true


func build_corridor(line: PackedVector3Array, width: float, surface: float, bank: float) -> void:
	line = _ease_ends(line)
	var core := width * 0.5
	var shoulder := maxf(1.8, core * 0.55)
	var reach := core + shoulder
	var best := {}
	for k in range(1, line.size()):
		var a := line[k - 1]
		var b := line[k]
		var start := Vector2(a.x, a.z)
		var run := Vector2(b.x - a.x, b.z - a.z)
		var length := run.length()
		if length < 0.001:
			continue
		var tangent := run / length
		var prev := line[maxi(k - 2, 0)]
		var next := line[mini(k + 1, line.size() - 1)]
		var first := Vector2(a.x - prev.x, a.z - prev.z).normalized()
		var last := Vector2(next.x - b.x, next.z - b.z).normalized()
		var turn := clampf((first.cross(tangent) + tangent.cross(last)) * 4.0, -1.0, 1.0)
		for z in range(maxi(1, floori(minf(a.z, b.z) - reach + HALF)), mini(N - 2, ceili(maxf(a.z, b.z) + reach + HALF)) + 1):
			for x in range(maxi(1, floori(minf(a.x, b.x) - reach + HALF)), mini(N - 2, ceili(maxf(a.x, b.x) + reach + HALF)) + 1):
				var offset := Vector2(x - HALF, z - HALF) - start
				var u := clampf(offset.dot(tangent) / length, 0.0, 1.0)
				var distance := (offset - run * u).length()
				var index := z * N + x
				var existing: Vector3 = best.get(index, Vector3(reach, 0.0, 0.0))
				if distance < existing.x:
					var outer := maxf(0.0, -tangent.cross(offset) * signf(turn))
					var berm := pow(clampf(outer / core, 0.0, 1.0), 2.0) * bank * absf(turn)
					# how far past the very start / end of the whole line this cell lies
					var beyond := 0.0
					if k == 1:
						beyond = maxf(beyond, -offset.dot(tangent))
					if k == line.size() - 1:
						beyond = maxf(beyond, offset.dot(tangent) - length)
					best[index] = Vector3(distance, lerpf(a.y, b.y, u) + berm, beyond)
	for index: int in best:
		var sample: Vector3 = best[index]
		var blend := 1.0 - smoothstep(core * 0.75, reach, sample.x)
		# no flat round cap past the ends: it cut a wall into rising ground (a ledge to ride off).
		# The eased end ramp already meets the ground, so just fade out over 1.5 m.
		blend *= 1.0 - smoothstep(0.0, 1.5, sample.z)
		# soft ~2.5-3 m ramp: the ground shader cuts a crisp edge at dirt ~0.56 (a steep ramp follows the 1 m triangles)
		var paint_blend := 1.0 - smoothstep(core - 0.9, core + 1.6, sample.x)
		var paint := lerpf(dirt[index], surface, paint_blend) if surface >= 0.0 else dirt[index]
		_set_vertex(index, Vector2(lerpf(heights[index], sample.y, blend), paint))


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


## Scooped berm along `line` (entry, apex, exit, any spacing). The floor follows the ground
## under the line (smoothed), never a straight ramp between clicks, so it sits in the hillside
## instead of standing out of it. Across the trail the tread dishes slightly and curves up into a
## tall concave outside wall (`wall` metres at the apex) with a rounded crest; behind the crest
## the back slope runs down into the existing ground, and where the hill is higher than the wall
## the wall is cut into it. The outside of the turn comes from the line's own curvature (`turn`
## only decides a straight line). Wall height eases in over the first and last quarter.
func build_berm(line: PackedVector3Array, width: float, wall: float, turn: float, surface: float) -> void:
	if line.size() < 2:
		return
	# resample the line every 0.5 m so curvature and the floor profile are smooth
	var pts := PackedVector3Array([line[0]])
	for k in range(1, line.size()):
		var a := line[k - 1]
		var b := line[k]
		var n := maxi(1, ceili(Vector2(b.x - a.x, b.z - a.z).length() / 0.5))
		for m in range(1, n + 1):
			pts.append(a.lerp(b, float(m) / n))
	var count := pts.size()
	if count < 3:
		return
	var along := PackedFloat32Array([0.0])
	for k in range(1, count):
		along.append(along[k - 1] + Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z).length())
	var total := maxf(along[count - 1], 0.01)
	# turn direction from the geometry: positive cross = turning toward +cross side (the inside)
	var bend := 0.0
	for k in range(1, count - 1):
		var t1 := Vector2(pts[k].x - pts[k - 1].x, pts[k].z - pts[k - 1].z)
		var t2 := Vector2(pts[k + 1].x - pts[k].x, pts[k + 1].z - pts[k].z)
		bend += t1.cross(t2)
	var inside_sign := signf(bend) if absf(bend) > 0.05 else -signf(turn)
	if inside_sign == 0.0:
		inside_sign = 1.0
	# floor: ground under the line, smoothed along it (2.5 m window)
	var floor_h := PackedFloat32Array()
	floor_h.resize(count)
	for k in count:
		floor_h[k] = get_height(pts[k].x, pts[k].z)
	for _pass in 3:
		var sm := floor_h.duplicate()
		for k in count:
			var acc := 0.0
			var wsum := 0.0
			for d in range(-5, 6):
				var q := clampi(k + d, 0, count - 1)
				var wq := 1.0 - absf(d) / 6.0
				acc += floor_h[q] * wq
				wsum += wq
			sm[k] = acc / wsum
		floor_h = sm
	var hw := width * 0.5
	var crest := maxf(0.6, wall * 0.35)                   # rounded top beyond the tread edge
	var back := wall / tan(deg_to_rad(34.0)) + 1.0
	var reach := hw + crest + back + 1.5
	var best := {}
	for k in range(1, count):
		var a := pts[k - 1]
		var b := pts[k]
		var start := Vector2(a.x, a.z)
		var run := Vector2(b.x - a.x, b.z - a.z)
		var length := run.length()
		if length < 0.001:
			continue
		var tangent := run / length
		for z in range(maxi(1, floori(minf(a.z, b.z) - reach + HALF)), mini(N - 2, ceili(maxf(a.z, b.z) + reach + HALF)) + 1):
			for x in range(maxi(1, floori(minf(a.x, b.x) - reach + HALF)), mini(N - 2, ceili(maxf(a.x, b.x) + reach + HALF)) + 1):
				var offset := Vector2(x - HALF, z - HALF) - start
				var u := clampf(offset.dot(tangent) / length, 0.0, 1.0)
				var distance := (offset - run * u).length()
				var index := z * N + x
				var limit: float = (best[index] as Vector4).x if best.has(index) else reach
				if distance < limit:
					var lateral := -tangent.cross(offset) * inside_sign     # + toward the outside
					best[index] = Vector4(distance, lateral, (along[k - 1] + length * u) / total,
						lerpf(floor_h[k - 1], floor_h[k], u))
	for index: int in best:
		var v: Vector4 = best[index]
		var t := v.z
		var ramp := smoothstep(0.0, 0.3, t) * (1.0 - smoothstep(0.7, 1.0, t))
		var hgt := wall * ramp
		var lat := clampf(v.y, -reach, reach)
		var fl := v.w
		var ground := heights[index]
		var target: float
		var blend := 1.0
		if lat <= -hw:
			# inside verge: ease from the tread back to the ground
			target = fl
			blend = 1.0 - smoothstep(0.0, 2.0, -lat - hw)
		elif lat <= hw:
			# tread: slight dish, then a concave curve up the wall
			var q := (lat + hw) / (2.0 * hw)
			target = fl - 0.08 * hgt * sin(PI * q) + hgt * pow(q, 2.2)
		elif lat <= hw + crest:
			# rounded crest: keeps rising a little and flattens
			var c := (lat - hw) / crest
			target = fl + hgt * (1.0 + 0.12 * sin(c * PI * 0.5))
		else:
			# back slope down into the ground
			var top := fl + hgt * 1.12
			var d := (lat - hw - crest) / back
			target = lerpf(top, ground, smoothstep(0.0, 1.0, d))
			blend = 1.0 - smoothstep(0.85, 1.0, d)
		if lat > hw:
			target = maxf(target, minf(ground, fl + hgt * 1.12))   # cut into a higher hillside
		# the round end caps (beyond the first / last point) blend out to the ground
		if t <= 0.0 or t >= 1.0:
			blend *= 1.0 - smoothstep(0.0, 1.0, maxf(0.0, v.x - absf(lat)) / 2.0)
		var paint_blend := (1.0 - smoothstep(hw + crest - 1.0, hw + crest + 1.5, absf(lat))) * blend
		var paint := lerpf(dirt[index], surface, paint_blend) if surface >= 0.0 else dirt[index]
		_set_vertex(index, Vector2(lerpf(ground, target, blend), paint))


func has_dirty() -> bool:
	return not _dirty.is_empty()


func rebuild_dirty(limit := 0) -> void:
	var keys := _dirty.keys()
	var count := mini(limit, keys.size()) if limit > 0 else keys.size()
	for i in count:
		var key: Vector2i = keys[i]
		var mi: MeshInstance3D = _chunks[key]
		mi.mesh = _chunk_mesh(key.x * _chunk_size, key.y * _chunk_size)
		_dirty.erase(key)


func commit_collision() -> void:
	if _collision_dirty:
		_shape.map_data = heights
		_collision_dirty = false


func save_edits() -> bool:
	var pending := SAVE_PATH + ".tmp"
	var f := FileAccess.open_compressed(pending, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("could not save terrain edits")
		return false
	f.store_32(SAVE_VERSION)
	f.store_32(N)
	f.store_8(int(_has_ridge) | (int(has_roller_line) << 1) | (0 if _sparse_save else DENSE_SAVE)
		| (STYLE_FLAG if style == Style.RIDGELANDS else 0))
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
	return DirAccess.rename_absolute(pending, SAVE_PATH) == OK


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
	if count > PATCH_LIMIT:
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
	for index: int in changes:
		var value: Vector2 = changes[index]
		heights[index] = value.x
		dirt[index] = value.y
	_modified = changes
	return true


func _index_saved_changes() -> void:
	for index in heights.size():
		if heights[index] != _original_heights[index] or dirt[index] != _original_dirt[index]:
			_track_modified(index, Vector2(heights[index], dirt[index]))
			if not _sparse_save:
				break


func _track_modified(index: int, value: Vector2) -> void:
	_modified[index] = value
	if _modified.size() > PATCH_LIMIT:
		_modified.clear()
		_sparse_save = false


static func clear_saved_edits() -> void:
	var st := saved_style()
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	if st != Style.GREEN_HILLS:
		_write_blank(st)         # a reset keeps you on the same map


func map_title() -> String:
	return STYLE_NAMES[style]


## Which ground the current save is for (no save = Green Hills).
static func saved_style() -> int:
	if not FileAccess.file_exists(SAVE_PATH):
		return Style.GREEN_HILLS
	var f := FileAccess.open_compressed(SAVE_PATH, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null or f.get_length() < 9:
		return Style.GREEN_HILLS
	var version := f.get_32()
	if f.get_32() != N or version < ROLLER_SAVE:
		return Style.GREEN_HILLS
	return Style.RIDGELANDS if (f.get_8() & STYLE_FLAG) != 0 else Style.GREEN_HILLS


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
	elif to != Style.GREEN_HILLS:
		_write_blank(to)


## An empty (no edits) save that only says which ground it's on.
static func _write_blank(st: int) -> void:
	var f := FileAccess.open_compressed(SAVE_PATH, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return
	f.store_32(SAVE_VERSION)
	f.store_32(N)
	f.store_8(STYLE_FLAG if st == Style.RIDGELANDS else 0)
	f.store_32(0)
	f.store_var({})
	f.close()


# ---------------------------------------------------------------- build

func _vertex_color(idx: int, nrm: Vector3) -> Color:
	var v := _coln[idx]
	var slope := clampf((1.0 - nrm.y) * 4.0, 0.0, 1.0)
	var g := (R_GRASS if style == Style.RIDGELANDS else GRASS).lerp(R_GRASS_DARK if style == Style.RIDGELANDS else GRASS_DARK, clampf(0.35 + v * 0.6 + slope * 0.3, 0.0, 1.0) * 0.6)
	# the dirt is mixed in per pixel by terrain_ground.gdshader (UV = dirt, noise)
	return g


## Editor: height contour lines on the ground (0 = off), every `step` metres.
func set_contours(alpha: float, step := 0.5) -> void:
	if _mat:
		_mat.set_shader_parameter("contour_alpha", alpha)
		_mat.set_shader_parameter("contour_step", step)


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
			vi += 1
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = _grid
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], _lods)
	am.surface_set_material(0, _mat)
	return am


func _build_mesh() -> void:
	_grid = _grid_indices(_chunk_size, 1)
	if true:   # all platforms; Graphics' "Level of detail" sets viewport.mesh_lod_threshold
		_lods = {0.07: _grid_indices(_chunk_size, 2), 0.22: _grid_indices(_chunk_size, 4),
			0.52: _grid_indices(_chunk_size, 8)}
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://scripts/terrain_ground.gdshader")
	var rl := style == Style.RIDGELANDS
	_mat.set_shader_parameter("dirt_color", R_DIRT if rl else DIRT)
	_mat.set_shader_parameter("dirt_dark", R_DIRT_DARK if rl else DIRT_DARK)
	_mat.set_shader_parameter("loam_color", R_LOAM if rl else LOAM)
	for cj in range(0, N - 1, _chunk_size):
		for ci in range(0, N - 1, _chunk_size):
			var mi := MeshInstance3D.new()
			mi.mesh = _chunk_mesh(ci, cj)
			add_child(mi)
			_chunks[Vector2i(ci / _chunk_size, cj / _chunk_size)] = mi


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
	_shape.map_data = heights
	_collision_dirty = false
	var cs := CollisionShape3D.new()
	cs.shape = _shape
	add_child(cs)
