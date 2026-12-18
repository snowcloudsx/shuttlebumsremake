extends RefCounted
## Big pale granite slabs you ride on (physicsexampleimportant 13-15 s and 20.5-23 s; downlaod8
## 20-27 s): smooth, cracked, lichen-spotted rock half sunk in the hillside.
##   ROLLOVER: a whaleback you roll up and over, then straight down its rounded face (~30 deg).
##   DROP: rides on from the back, a gently domed top, then a ~1 m square edge you drop off.
## Built on the ground under it (it follows the slope), solid (trimesh, layer 1, surface "rock":
## no dust, rock grip). Used by the Workshop's Object tool (types 11 / 12, editor_features.gd);
## the slab's +z is the way you ride over it.

enum { ROLLOVER, DROP }

const CELL := 0.3                 # metres between grid points
const LENGTH := 11.0              # along the ride, x size
const WIDTH := 6.5                # across, x size
const ROLL_HEIGHT := 1.8          # crest of a rollover above the ground, x size
const DROP_HEIGHT := 1.15         # top of a drop's edge above the ground in front, x size

static var _material: StandardMaterial3D


## Fill `body` (already placed: its transform's origin on the ground, +z the riding way).
static func build(body: StaticBody3D, terrain: Terrain, kind: int, size: float) -> void:
	var rng := RandomNumberGenerator.new()
	var o := body.transform.origin
	rng.seed = hash(Vector3i(roundi(o.x * 10.0), roundi(o.z * 10.0), kind))
	var nz := FastNoiseLite.new()
	nz.seed = rng.randi() % 100000
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.frequency = 0.35
	var outline := FastNoiseLite.new()
	outline.seed = nz.seed + 7
	outline.frequency = 0.5
	var long := LENGTH * size
	var wide := WIDTH * size
	var nx := maxi(8, ceili(wide / CELL)) + 1
	var nzc := maxi(12, ceili(long / CELL)) + 1
	var inv := body.transform.affine_inverse()
	var pts := PackedVector3Array()
	var tone := PackedColorArray()
	pts.resize(nx * nzc)
	tone.resize(nx * nzc)
	for j in nzc:
		for i in nx:
			var u := i / float(nx - 1) * 2.0 - 1.0          # -1 left .. 1 right
			var t := j / float(nzc - 1)                     # 0 back .. 1 front
			var local := Vector3(u * wide * 0.5, 0.0, (t - 0.5) * long)
			var w := body.transform * local
			var ground := terrain.get_height(w.x, w.z)
			# the outline wobbles so it never reads as a box
			var rim := absf(u) + 0.12 * outline.get_noise_2d(w.x, w.z)
			var side := 1.0 - smoothstep(0.62, 1.0, rim)
			var h := _profile(kind, t) * size
			# rounded shoulders down the sides into the ground
			h *= sqrt(clampf(side, 0.0, 1.0))
			# small rideable bumps and dips, a little bigger on the shoulders
			h += (0.06 + 0.06 * (1.0 - side)) * size * nz.get_noise_2d(w.x * 1.3, w.z * 1.3)
			# the rim sinks into the ground (half buried, no gap under it)
			var y := ground + h - 0.35 * (1.0 - side) * size
			if kind == DROP and t > 0.86:
				y = minf(y, ground - 0.25 * size)
			pts[j * nx + i] = inv * Vector3(w.x, y, w.z)
			# pale grey granite, lichen patches, earth-stained low down
			var lichen := smoothstep(0.25, 0.7, nz.get_noise_2d(w.x * 0.4 + 90.0, w.z * 0.4))
			var c := Color(0.60, 0.61, 0.63).lerp(Color(0.46, 0.49, 0.42), lichen * 0.7)
			c = c.lerp(Color(0.52, 0.47, 0.40), (1.0 - smoothstep(0.0, 0.35 * size, h)) * 0.55)
			c = c * rng.randf_range(0.95, 1.05)
			c.a = 1.0
			tone[j * nx + i] = c
	var g := TrailRocks.Geo.new()
	var normals := PackedVector3Array()
	normals.resize(pts.size())
	for j in nzc:
		for i in nx:
			var l := pts[j * nx + maxi(i - 1, 0)]
			var r := pts[j * nx + mini(i + 1, nx - 1)]
			var b := pts[maxi(j - 1, 0) * nx + i]
			var f := pts[mini(j + 1, nzc - 1) * nx + i]
			var nrm := (f - b).cross(r - l).normalized()
			normals[j * nx + i] = nrm if nrm.y > 0.0 else -nrm
	for j in nzc - 1:
		for i in nx - 1:
			var a := j * nx + i
			var b := a + 1
			var c := a + nx + 1
			var d := a + nx
			g.tri(pts[a], pts[b], pts[c], normals[a], normals[b], normals[c], tone[a], tone[b], tone[c])
			g.tri(pts[a], pts[c], pts[d], normals[a], normals[c], normals[d], tone[a], tone[c], tone[d])
	if kind == DROP:
		_edge_face(g, pts, normals, tone, nx, nzc)
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(material())
	body.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(g.faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	body.set_meta("surface", "rock")


## Height above the ground (x size) along the ride, t = 0 back .. 1 front.
static func _profile(kind: int, t: float) -> float:
	if kind == ROLLOVER:
		# rolls on gently, a broad crest at ~55 %, then a long rounded face down (~30 deg at most)
		var up := smoothstep(0.0, 0.5, t)
		var down := 1.0 - smoothstep(0.58, 1.0, t)
		return ROLL_HEIGHT * minf(up, down) * (0.92 + 0.08 * sin(t * PI))
	# DROP: on from the back, a slightly domed top, square edge at 86 %
	if t > 0.86:
		return 0.0
	var up := smoothstep(0.0, 0.32, t)
	return DROP_HEIGHT * up * (0.97 + 0.06 * sin(t * PI * 1.4)) + 0.08 * smoothstep(0.7, 0.86, t)


## A drop's square front: the slab's top row joined straight down to the ground in front.
static func _edge_face(g: TrailRocks.Geo, pts: PackedVector3Array, normals: PackedVector3Array,
		tone: PackedColorArray, nx: int, nzc: int) -> void:
	var top := 0
	for j in nzc:
		var t := j / float(nzc - 1)
		if t <= 0.86:
			top = j
	var low := mini(top + 1, nzc - 1)
	var dark := Color(0.58, 0.58, 0.56)
	for i in nx - 1:
		var a := pts[top * nx + i]
		var b := pts[top * nx + i + 1]
		var c := pts[low * nx + i + 1]
		var d := pts[low * nx + i]
		g.flat(a, b, c, Vector3.BACK, tone[top * nx + i], tone[top * nx + i + 1], dark)
		g.flat(a, c, d, Vector3.BACK, tone[top * nx + i], dark, dark)


## Granite: fine grain and dark crack lines (world triplanar) over the vertex colour.
static func material() -> StandardMaterial3D:
	if _material:
		return _material
	var n := 256
	var grain := FastNoiseLite.new()
	grain.seed = 31
	grain.frequency = 0.35
	var shade := PackedFloat32Array()
	shade.resize(n * n)
	for y in n:
		for x in n:
			var v := 0.93 + 0.07 * grain.get_noise_2d(x, y)
			# speckles: dark mica and pale feldspar
			var s := grain.get_noise_2d(x * 3.1 + 500.0, y * 3.1)
			if s > 0.55:
				v *= 0.72
			elif s < -0.6:
				v *= 1.06
			shade[y * n + x] = v
	# crack lines: wandering dark lines (wrapping, so the tiles join), a few branching
	var rng := RandomNumberGenerator.new()
	rng.seed = 57
	for c in 9:
		var p := Vector2(rng.randf() * n, rng.randf() * n)
		var dir := Vector2.RIGHT.rotated(rng.randf() * TAU)
		var steps := rng.randi_range(60, 200)
		for k in steps:
			dir = dir.rotated(rng.randf_range(-0.25, 0.25))
			p += dir
			for oy in range(-1, 2):
				for ox in range(-1, 2):
					var q := Vector2i(posmod(int(p.x) + ox, n), posmod(int(p.y) + oy, n))
					var dark := 0.42 if ox == 0 and oy == 0 else 0.75
					shade[q.y * n + q.x] = minf(shade[q.y * n + q.x], shade[q.y * n + q.x] * dark)
			if k % 40 == 39 and rng.randf() < 0.5:
				dir = dir.rotated(rng.randf_range(-1.2, 1.2))
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGB8)
	for y in n:
		for x in n:
			var v := shade[y * n + x]
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.16
	m.roughness = 0.82
	# (not Graphics.style_material: it swaps the albedo texture, and the cracks are the look)
	if Graphics.realism > 0.5:
		m.normal_enabled = true
		m.normal_texture = Graphics.bump_texture()
		m.normal_scale = 0.6
	WeatherGround.register(m)
	_material = m
	return m
