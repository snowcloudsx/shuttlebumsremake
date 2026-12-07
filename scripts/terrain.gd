class_name Terrain
extends StaticBody3D
## Procedural desert ridgeline heightfield (513x513 vertices, 1 m spacing, centred on
## the origin) with a ridge-top trail, a valley trail, strata-banded rock colouring and
## boulders. Supports live sculpting by the trail builder (see build_mode.gd).

const N := 513
const HALF := 256.0
const CHUNK := 64
const DS := 0.5                      # trail sample spacing (m)
const SAVE_PATH := "user://terrain_edits.bin"
const SAVE_VERSION := 2

# palette (sRGB vertex colours, measured from the reference video)
const ROCK_LIT := Color(0.68, 0.62, 0.55)
const ROCK_BAND := Color(0.58, 0.50, 0.43)
const ROCK_DARK := Color(0.27, 0.25, 0.24)
const GROUND := Color(0.57, 0.46, 0.40)
const DIRT := Color(0.70, 0.49, 0.36)
const DIRT_DARK := Color(0.55, 0.38, 0.28)

enum Tool { RAISE, LOWER, SMOOTH, FLATTEN, TRAIL, ERASE }

## Trails: control points (x, z); "spine" trails ride on a ridge that is built under them.
const TRAILS := [
	{"spine": true, "top": 50.0, "grade": 0.035, "w": 4.2, "pts": [
		Vector2(-178, -196), Vector2(-150, -160), Vector2(-112, -132), Vector2(-100, -92),
		Vector2(-70, -58), Vector2(-34, -46), Vector2(-4, -16), Vector2(8, 26),
		Vector2(42, 52), Vector2(82, 58), Vector2(104, 94), Vector2(132, 128),
		Vector2(164, 168), Vector2(196, 204)]},
	{"spine": false, "w": 5.0, "pts": [
		Vector2(-214, 110), Vector2(-170, 84), Vector2(-128, 112), Vector2(-90, 150),
		Vector2(-44, 166), Vector2(-6, 200), Vector2(40, 214)]},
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
var _mat: StandardMaterial3D
var _shape: HeightMapShape3D
var _spawn := Transform3D()
var _has_spawn := false

# trail samples (all trails stored back to back)
var _px := PackedFloat32Array()
var _pz := PackedFloat32Array()
var _nx := PackedFloat32Array()
var _nz := PackedFloat32Array()
var _ht := PackedFloat32Array()
var _curv := PackedFloat32Array()
var _s := PackedFloat32Array()
var _tstart := PackedInt32Array()
var _spine := PackedByteArray()
var _width := PackedFloat32Array()
var _jumps: Array = []                   # [trail_start_index, s0, type]


func generate(sd: int) -> void:
	collision_layer = 1
	collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	physics_material_override = pm
	_init_noise(sd)
	heights.resize(N * N)
	dirt.resize(N * N)
	dirt.fill(0.0)
	_coln.resize(N * N)
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var x := float(i) - HALF
			heights[j * N + i] = _base_height(x, z)
			_coln[j * N + i] = _n_col.get_noise_2d(x, z)
	_build_trails()
	_carve()
	if load_edits():
		print("terrain: loaded saved trail edits")
	_build_mesh()
	_build_collision()
	_scatter_rocks(sd)


func _init_noise(sd: int) -> void:
	for nz: FastNoiseLite in [_n_big, _n_mid, _n_small, _n_col]:
		nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		nz.fractal_type = FastNoiseLite.FRACTAL_FBM
	_n_big.seed = sd
	_n_big.frequency = 0.0045
	_n_big.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_n_big.fractal_octaves = 3
	_n_mid.seed = sd + 1
	_n_mid.frequency = 0.022
	_n_mid.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_n_mid.fractal_octaves = 3
	_n_small.seed = sd + 2
	_n_small.frequency = 0.16
	_n_small.fractal_octaves = 2
	_n_col.seed = sd + 3
	_n_col.frequency = 0.045
	_n_col.fractal_octaves = 3


func _base_height(x: float, z: float) -> float:
	var r := (_n_big.get_noise_2d(x, z) + 1.0) * 0.5
	var h := pow(clampf(r, 0.0, 1.0), 1.7) * 52.0
	var m := (_n_mid.get_noise_2d(x, z) + 1.0) * 0.5
	h += m * m * 1.8 * clampf(h / 12.0, 0.2, 1.0)
	h += _n_small.get_noise_2d(x, z) * 0.35
	return h


static func _smax(a: float, b: float, k: float) -> float:
	var t := clampf(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
	return lerpf(a, b, t) + k * t * (1.0 - t)


# ---------------------------------------------------------------- trails

static func _cr(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


static func _sample_path(c: Array) -> PackedVector2Array:
	var dense := PackedVector2Array()
	for k in c.size() - 1:
		var p0: Vector2 = c[maxi(k - 1, 0)]
		var p1: Vector2 = c[k]
		var p2: Vector2 = c[k + 1]
		var p3: Vector2 = c[mini(k + 2, c.size() - 1)]
		for s in 120:
			dense.append(_cr(p0, p1, p2, p3, float(s) / 120.0))
	dense.append(c[c.size() - 1])
	var out := PackedVector2Array([dense[0]])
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
			out.append(a.lerp(b, pos / seg))
			need = DS
		need -= seg - pos
	return out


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


func _build_trails() -> void:
	for td: Dictionary in TRAILS:
		var pts := _sample_path(td["pts"])
		var m := pts.size()
		var start := _px.size()
		var spine: bool = td["spine"]
		var tang := PackedVector2Array()
		tang.resize(m)
		for k in m:
			tang[k] = (pts[mini(k + 1, m - 1)] - pts[maxi(k - 1, 0)]).normalized()
		var curv := PackedFloat32Array()
		curv.resize(m)
		for k in m:
			var n := Vector2(-tang[k].y, tang[k].x)
			curv[k] = ((tang[mini(k + 1, m - 1)] - tang[maxi(k - 1, 0)]) / (2.0 * DS)).dot(n)
		curv = _smooth(curv, 12, 2)
		var ht := PackedFloat32Array()
		ht.resize(m)
		for k in m:
			var s := k * DS
			if spine:
				# descending ridge with rolling undulations
				ht[k] = float(td["top"]) - s * float(td["grade"]) + sin(s * 0.045) * 3.0 + sin(s * 0.13 + 1.0) * 0.8
			else:
				ht[k] = _base_height(pts[k].x, pts[k].y)
		ht = _smooth(ht, 6 if spine else 24, 3)
		for k in m:
			_px.append(pts[k].x)
			_pz.append(pts[k].y)
			_nx.append(-tang[k].y)
			_nz.append(tang[k].x)
			_ht.append(ht[k])
			_curv.append(curv[k])
			_s.append(k * DS)
			_tstart.append(start)
			_spine.append(1 if spine else 0)
			_width.append(float(td["w"]))
		# jumps on straight-ish sections
		var s0 := 50.0
		var jt := 0
		while s0 < m * DS - 40.0:
			var straight := true
			for k in range(int(s0 / DS), mini(int((s0 + 24.0) / DS), m)):
				if absf(curv[k]) > 0.025:
					straight = false
					break
			if straight:
				_jumps.append([start, s0, jt % 2])
				jt += 1
				s0 += 70.0
			else:
				s0 += 6.0
		if spine and not _has_spawn:
			_has_spawn = true
			var p := Vector3(pts[8].x, 0, pts[8].y)
			var f := Vector3(tang[8].x, 0, tang[8].y)
			_spawn = Transform3D(Basis.looking_at(f, Vector3.UP), p)


func _feature_h(k: int) -> float:
	var s := _s[k]
	for jd: Array in _jumps:
		if jd[0] != _tstart[k]:
			continue
		var u: float = s - jd[1]
		if u < 0.0 or u > 22.0:
			continue
		if jd[2] == 0:
			if u < 5.0:
				return 1.6 * pow(u / 5.0, 1.7)
			if u < 10.0:
				return lerpf(1.6, -0.4, smoothstep(5.0, 6.0, u)) + 1.8 * smoothstep(9.0, 10.0, u)
			return 1.4 * (1.0 - smoothstep(10.5, 21.0, u))
		if u < 5.0:
			return 1.3 * pow(u / 5.0, 1.6)
		if u < 12.0:
			return 1.3
		return 1.3 * (1.0 - smoothstep(12.0, 21.0, u))
	return 0.0


func _carve() -> void:
	# nearest trail sample per vertex via two-pass nearest-seed propagation
	var seed_k := PackedInt32Array()
	seed_k.resize(N * N)
	seed_k.fill(-1)
	var d2 := PackedFloat32Array()
	d2.resize(N * N)
	d2.fill(1e12)
	for k in _px.size():
		var i := int(round(_px[k] + HALF))
		var j := int(round(_pz[k] + HALF))
		if i < 0 or j < 0 or i >= N or j >= N:
			continue
		var idx := j * N + i
		var dx := float(i) - HALF - _px[k]
		var dz := float(j) - HALF - _pz[k]
		var dd := dx * dx + dz * dz
		if dd < d2[idx]:
			d2[idx] = dd
			seed_k[idx] = k
	for pass_i in 2:
		var dirn := 1 if pass_i == 0 else -1
		var jj := 0 if pass_i == 0 else N - 1
		for _jn in N:
			var z := float(jj) - HALF
			var ii := 0 if pass_i == 0 else N - 1
			for _in in N:
				var idx := jj * N + ii
				var best := d2[idx]
				var bk := seed_k[idx]
				var x := float(ii) - HALF
				for o in 4:
					var ni := ii
					var nj := jj
					if o == 0:
						ni -= dirn
					elif o == 1:
						nj -= dirn
					elif o == 2:
						ni -= dirn
						nj -= dirn
					else:
						ni += dirn
						nj -= dirn
					if ni < 0 or nj < 0 or ni >= N or nj >= N:
						continue
					var k := seed_k[nj * N + ni]
					if k < 0 or k == bk:
						continue
					var dx := x - _px[k]
					var dz := z - _pz[k]
					var dd := dx * dx + dz * dz
					if dd < best:
						best = dd
						bk = k
				d2[idx] = best
				seed_k[idx] = bk
				ii += dirn
			jj += dirn
	for j in N:
		var z := float(j) - HALF
		for i in N:
			var idx := j * N + i
			var k := seed_k[idx]
			if k < 0:
				continue
			var x := float(i) - HALF
			var d := sqrt(d2[idx])
			var lat := (x - _px[k]) * _nx[k] + (z - _pz[k]) * _nz[k]
			var al := absf(lat)
			var core := _width[k] * 0.5
			var h := heights[idx]
			if _spine[k] == 1:
				var e := maxf(d - core - 0.8, 0.0)
				# rocky ridge shoulders: steep, broken up by the ridged detail noise
				var rough := (_n_mid.get_noise_2d(x * 2.3, z * 2.3) + 0.3) * minf(e, 10.0) * 0.55
				h = _smax(h, _ht[k] - (0.85 * e + 0.016 * e * e) + rough, 2.0)
			var reach := core + (2.5 if _spine[k] == 1 else 6.0)
			if al < reach + 0.5 and d < reach + 4.0:
				var kc := _curv[k]
				var berm := 0.0
				if absf(kc) > 0.004:
					var u := -lat * signf(kc)
					berm = clampf(absf(kc) * 22.0, 0.0, 1.4) * smoothstep(-0.5, core + 0.8, u) * (1.0 - smoothstep(core + 1.2, core + 3.5, u))
				var target := _ht[k] + _feature_h(k) + berm
				var blend := 1.0 - smoothstep(core + 0.3, reach, al)
				h = lerpf(h, target, blend)
				dirt[idx] = maxf(dirt[idx], 1.0 - smoothstep(core - 0.2, core + 1.4, al))
			heights[idx] = h


# ---------------------------------------------------------------- queries

func get_height(x: float, z: float) -> float:
	var fx := clampf(x + HALF, 0.0, N - 1.001)
	var fz := clampf(z + HALF, 0.0, N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var h00 := heights[j * N + i]
	var h10 := heights[j * N + i + 1]
	var h01 := heights[(j + 1) * N + i]
	var h11 := heights[(j + 1) * N + i + 1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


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


func spawn_transform() -> Transform3D:
	var t := _spawn
	t.origin.y = get_height(t.origin.x, t.origin.z)
	return t


# ---------------------------------------------------------------- editing

## Apply one brush step. strength is metres per second at the brush centre.
func apply_brush(center: Vector3, radius: float, strength: float, tool: int, dt: float, flat_h := 0.0) -> void:
	var i0 := maxi(int(floor(center.x - radius + HALF)), 1)
	var i1 := mini(int(ceil(center.x + radius + HALF)), N - 2)
	var j0 := maxi(int(floor(center.z - radius + HALF)), 1)
	var j1 := mini(int(ceil(center.z + radius + HALF)), N - 2)
	if i0 > i1 or j0 > j1:
		return
	var src := heights.duplicate() if tool == Tool.SMOOTH or tool == Tool.TRAIL else heights
	for j in range(j0, j1 + 1):
		var z := float(j) - HALF
		for i in range(i0, i1 + 1):
			var x := float(i) - HALF
			var r := sqrt((x - center.x) * (x - center.x) + (z - center.z) * (z - center.z)) / radius
			if r >= 1.0:
				continue
			var w := 0.5 + 0.5 * cos(r * PI)          # smooth falloff
			var idx := j * N + i
			match tool:
				Tool.RAISE:
					heights[idx] += strength * w * dt
				Tool.LOWER:
					heights[idx] -= strength * w * dt
				Tool.SMOOTH:
					var avg := (src[idx - 1] + src[idx + 1] + src[idx - N] + src[idx + N] + src[idx] * 4.0) / 8.0
					heights[idx] = lerpf(src[idx], avg, clampf(w * strength * dt * 2.0, 0.0, 1.0))
				Tool.FLATTEN:
					heights[idx] = move_toward(heights[idx], flat_h, strength * w * dt * 1.5)
				Tool.TRAIL:
					dirt[idx] = minf(1.0, dirt[idx] + w * dt * 4.0)
					var avg2 := (src[idx - 1] + src[idx + 1] + src[idx - N] + src[idx + N]) * 0.25
					heights[idx] = lerpf(src[idx], avg2, clampf(w * dt * 1.5, 0.0, 1.0))
				Tool.ERASE:
					dirt[idx] = maxf(0.0, dirt[idx] - w * dt * 4.0)
	for cj in range(maxi(j0 - 1, 0) / CHUNK, mini(j1 + 1, N - 2) / CHUNK + 1):
		for ci in range(maxi(i0 - 1, 0) / CHUNK, mini(i1 + 1, N - 2) / CHUNK + 1):
			_dirty[Vector2i(ci, cj)] = true


func has_dirty() -> bool:
	return not _dirty.is_empty()


func rebuild_dirty() -> void:
	for key: Vector2i in _dirty:
		var mi: MeshInstance3D = _chunks[key]
		mi.mesh = _chunk_mesh(key.x * CHUNK, key.y * CHUNK)
	_dirty.clear()


func commit_collision() -> void:
	_shape.map_data = heights


func save_edits() -> void:
	var f := FileAccess.open_compressed(SAVE_PATH, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		push_warning("could not save terrain edits")
		return
	f.store_32(SAVE_VERSION)
	f.store_32(N)
	f.store_buffer(heights.to_byte_array())
	f.store_buffer(dirt.to_byte_array())


func load_edits() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false
	var f := FileAccess.open_compressed(SAVE_PATH, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null or f.get_32() != SAVE_VERSION or f.get_32() != N:
		return false
	var hb := f.get_buffer(N * N * 4).to_float32_array()
	var db := f.get_buffer(N * N * 4).to_float32_array()
	if hb.size() != N * N or db.size() != N * N:
		return false
	heights = hb
	dirt = db
	return true


static func clear_saved_edits() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))


# ---------------------------------------------------------------- build

func _vertex_color(idx: int, h: float, nrm: Vector3) -> Color:
	var v := _coln[idx]
	var slope := 1.0 - nrm.y
	var band := sin(h * 0.62 + v * 3.0) * 0.5 + 0.5
	var c := ROCK_LIT.lerp(ROCK_BAND, band * 0.7)
	c = c.lerp(GROUND, (1.0 - smoothstep(0.03, 0.14, slope)) * 0.8)
	c = c.lerp(ROCK_DARK, smoothstep(0.22, 0.65, slope) * clampf(0.55 + v * 0.9, 0.0, 1.0))
	var dd := dirt[idx]
	if dd > 0.0:
		var dc := DIRT.lerp(DIRT_DARK, clampf(0.35 + v * 0.8 + (1.0 - dd) * 0.5, 0.0, 1.0))
		c = c.lerp(dc, smoothstep(0.0, 0.6, dd))
	return c


func _chunk_mesh(ci: int, cj: int) -> ArrayMesh:
	var w := mini(CHUNK, N - 1 - ci) + 1
	var h := mini(CHUNK, N - 1 - cj) + 1
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var idxs := PackedInt32Array()
	verts.resize(w * h)
	norms.resize(w * h)
	cols.resize(w * h)
	var vi := 0
	for j in range(cj, cj + h):
		for i in range(ci, ci + w):
			var idx := j * N + i
			var hh := heights[idx]
			var nrm := _normal_at(i, j)
			verts[vi] = Vector3(float(i) - HALF, hh, float(j) - HALF)
			norms[vi] = nrm
			cols[vi] = _vertex_color(idx, hh, nrm)
			vi += 1
	idxs.resize((w - 1) * (h - 1) * 6)
	var ii := 0
	for j in h - 1:
		for i in w - 1:
			var a := j * w + i
			idxs[ii] = a
			idxs[ii + 1] = a + 1
			idxs[ii + 2] = a + w
			idxs[ii + 3] = a + 1
			idxs[ii + 4] = a + w + 1
			idxs[ii + 5] = a + w
			ii += 6
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idxs
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _mat)
	return am


func _build_mesh() -> void:
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 1.0
	_mat.metallic_specular = 0.1
	for cj in range(0, N - 1, CHUNK):
		for ci in range(0, N - 1, CHUNK):
			var mi := MeshInstance3D.new()
			mi.mesh = _chunk_mesh(ci, cj)
			add_child(mi)
			_chunks[Vector2i(ci / CHUNK, cj / CHUNK)] = mi


func _build_collision() -> void:
	_shape = HeightMapShape3D.new()
	_shape.map_width = N
	_shape.map_depth = N
	_shape.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = _shape
	add_child(cs)


func _scatter_rocks(sd: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = sd + 77
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.56, 0.51, 0.47)
	rock_mat.roughness = 1.0
	var meshes: Array[ArrayMesh] = []
	for _v in 6:
		meshes.append(_rock_mesh(rng))
	var placed := 0
	var tries := 0
	while placed < 140 and tries < 4000:
		tries += 1
		var x := rng.randf_range(-HALF + 8.0, HALF - 8.0)
		var z := rng.randf_range(-HALF + 8.0, HALF - 8.0)
		var i := int(x + HALF)
		var j := int(z + HALF)
		var near := false
		for dj in range(-8, 9, 4):
			for di in range(-8, 9, 4):
				if dirt[clampi(j + dj, 0, N - 1) * N + clampi(i + di, 0, N - 1)] > 0.02:
					near = true
		if near:
			continue
		var s := rng.randf_range(0.5, 2.6)
		var sc := Vector3(s, s * rng.randf_range(0.55, 0.9), s)
		var mesh: ArrayMesh = meshes[rng.randi() % meshes.size()]
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = rock_mat
		mi.scale = sc
		var cs := CollisionShape3D.new()
		cs.shape = _scaled_convex(mesh, sc)
		body.add_child(mi)
		body.add_child(cs)
		body.transform = Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(x, get_height(x, z) - sc.y * 0.2, z))
		add_child(body)
		placed += 1


func _rock_mesh(rng: RandomNumberGenerator) -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 8
	sm.rings = 5
	var arr := sm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var jitter := {}
	for k in v.size():
		var key := Vector3i(roundi(v[k].x * 100.0), roundi(v[k].y * 100.0), roundi(v[k].z * 100.0))
		if not jitter.has(key):
			jitter[key] = rng.randf_range(0.75, 1.2)
		v[k] *= float(jitter[key])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	for k in idx:
		st.add_vertex(v[k])
	st.generate_normals()
	return st.commit()


static func _scaled_convex(mesh: ArrayMesh, s: Vector3) -> ConvexPolygonShape3D:
	var pts := PackedVector3Array()
	for p in (mesh.create_convex_shape() as ConvexPolygonShape3D).points:
		pts.append(p * s)
	var c := ConvexPolygonShape3D.new()
	c.points = pts
	return c
