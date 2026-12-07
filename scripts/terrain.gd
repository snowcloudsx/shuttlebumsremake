class_name Terrain
extends StaticBody3D
## Procedural rolling-hill heightfield with a carved dirt trail (berms + jumps).
## 513x513 vertices at 1 m spacing, centred on the origin.

const N := 513
const HALF := 256.0
const CHUNK := 64
const TRAIL_W := 9.0
const DS := 0.5                      # trail sample spacing (m)

const SPAWN := Vector2(0.0, 80.0)
const HILL := Vector2(-18.0, -55.0)

const GRASS := Color(0.31, 0.50, 0.08)
const GRASS_DARK := Color(0.22, 0.40, 0.05)
const DIRT := Color(0.66, 0.50, 0.38)
const DIRT_DARK := Color(0.50, 0.37, 0.25)

## Trail control points (x, z), run through a Catmull-Rom spline.
const TRAIL_CTRL := [
	Vector2(24, 104), Vector2(28, 70), Vector2(40, 38), Vector2(36, 6), Vector2(52, -26),
	Vector2(84, -44), Vector2(116, -30), Vector2(128, 6), Vector2(112, 42), Vector2(122, 82),
	Vector2(100, 118), Vector2(60, 130), Vector2(22, 146), Vector2(-22, 140), Vector2(-62, 122),
	Vector2(-96, 96), Vector2(-122, 60), Vector2(-132, 18), Vector2(-118, -22), Vector2(-84, -40),
]

var heights := PackedFloat32Array()
var dirt := PackedFloat32Array()

var _n_big := FastNoiseLite.new()
var _n_mid := FastNoiseLite.new()
var _n_small := FastNoiseLite.new()
var _n_col := FastNoiseLite.new()
var _spawn_h := 0.0

var _trail := PackedVector2Array()
var _jumps: Array = []   # [s0, type]


func generate(sd: int) -> void:
	collision_layer = 1
	collision_mask = 0
	var pm := PhysicsMaterial.new()
	pm.friction = 0.9
	pm.bounce = 0.0
	physics_material_override = pm
	_init_noise(sd)
	_spawn_h = _raw_height(SPAWN.x, SPAWN.y)
	heights.resize(N * N)
	dirt.resize(N * N)
	dirt.fill(0.0)
	for j in N:
		var z := float(j) - HALF
		for i in N:
			heights[j * N + i] = _base_height(float(i) - HALF, z)
	_carve_trail()
	_build_mesh()
	_build_collision()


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
	# rough ridges on the big hill
	h += absf(_n_mid.get_noise_2d(x * 2.0 + 300.0, z * 2.0)) * 3.0 * exp(-(dx * dx + dz * dz) / (2.0 * 60.0 * 60.0))
	return h


func _base_height(x: float, z: float) -> float:
	var h := _raw_height(x, z)
	var dx := x - SPAWN.x
	var dz := z - SPAWN.y
	var w := 1.0 - smoothstep(8.0, 30.0, sqrt(dx * dx + dz * dz))
	return lerpf(h, _spawn_h + _n_small.get_noise_2d(x, z) * 0.2, w * 0.9)


# ---------------------------------------------------------------- trail

static func _cr(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _sample_trail() -> void:
	var dense := PackedVector2Array()
	var c: Array = TRAIL_CTRL
	for k in c.size() - 1:
		var p0: Vector2 = c[maxi(k - 1, 0)]
		var p1: Vector2 = c[k]
		var p2: Vector2 = c[k + 1]
		var p3: Vector2 = c[mini(k + 2, c.size() - 1)]
		for s in 120:
			dense.append(_cr(p0, p1, p2, p3, float(s) / 120.0))
	dense.append(c[c.size() - 1])
	# resample at uniform spacing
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


func _carve_trail() -> void:
	_sample_trail()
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
	# trail elevation = heavily smoothed terrain under the line
	var ht := PackedFloat32Array()
	ht.resize(m)
	for k in m:
		ht[k] = get_height(_trail[k].x, _trail[k].y)
	ht = _smooth(ht, 24, 3)
	# jumps on straight-ish sections
	_jumps.clear()
	var s := 45.0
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
			s += 55.0
		else:
			s += 6.0
	# rasterize nearest trail sample per vertex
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
	var core := TRAIL_W * 0.5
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
		dirt[idx] = 1.0 - smoothstep(core + 0.3, core + 2.2, al)


static func _smooth(a: PackedFloat32Array, r: int, passes: int) -> PackedFloat32Array:
	var cur := a
	var m := a.size()
	for _p in passes:
		var out := PackedFloat32Array()
		out.resize(m)
		var acc := 0.0
		# running-sum box filter with clamped edges
		for k in range(-r, r + 1):
			acc += cur[clampi(k, 0, m - 1)]
		for k in m:
			out[k] = acc / float(2 * r + 1)
			acc += cur[clampi(k + r + 1, 0, m - 1)] - cur[clampi(k - r, 0, m - 1)]
		cur = out
	return cur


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


func _normal_at(i: int, j: int) -> Vector3:
	var hl := heights[j * N + maxi(i - 1, 0)]
	var hr := heights[j * N + mini(i + 1, N - 1)]
	var hd := heights[maxi(j - 1, 0) * N + i]
	var hu := heights[mini(j + 1, N - 1) * N + i]
	return Vector3(hl - hr, 2.0, hd - hu).normalized()


func spawn_transform() -> Transform3D:
	var p := Vector3(SPAWN.x, get_height(SPAWN.x, SPAWN.y), SPAWN.y)
	return Transform3D(Basis(), p)


# ---------------------------------------------------------------- build

func _build_mesh() -> void:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mat.metallic_specular = 0.15
	for cj in range(0, N - 1, CHUNK):
		for ci in range(0, N - 1, CHUNK):
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var cols := PackedColorArray()
			var idxs := PackedInt32Array()
			var w := mini(CHUNK, N - 1 - ci) + 1
			var h := mini(CHUNK, N - 1 - cj) + 1
			for j in range(cj, cj + h):
				for i in range(ci, ci + w):
					var hh := heights[j * N + i]
					var x := float(i) - HALF
					var z := float(j) - HALF
					verts.append(Vector3(x, hh, z))
					var nrm := _normal_at(i, j)
					norms.append(nrm)
					var v := _n_col.get_noise_2d(x, z)
					var slope := clampf((1.0 - nrm.y) * 4.0, 0.0, 1.0)
					var g := GRASS.lerp(GRASS_DARK, clampf(0.35 + v * 0.6 + slope * 0.3, 0.0, 1.0) * 0.6)
					var dd := dirt[j * N + i]
					var dc := DIRT.lerp(DIRT_DARK, clampf(0.4 + v * 0.8 + (1.0 - dd) * 0.6, 0.0, 1.0))
					cols.append(g.lerp(dc, smoothstep(0.0, 0.6, dd)))
			for j in h - 1:
				for i in w - 1:
					var a := j * w + i
					var b := a + 1
					var c := a + w
					var d := c + 1
					idxs.append_array([a, b, c, b, d, c])
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_NORMAL] = norms
			arr[Mesh.ARRAY_COLOR] = cols
			arr[Mesh.ARRAY_INDEX] = idxs
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			am.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = am
			add_child(mi)


func _build_collision() -> void:
	var hs := HeightMapShape3D.new()
	hs.map_width = N
	hs.map_depth = N
	hs.map_data = heights
	var cs := CollisionShape3D.new()
	cs.shape = hs
	add_child(cs)
