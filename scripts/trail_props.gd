class_name TrailProps
extends Node3D
## Small trailside props seen in day2video3: rope lines on short stakes along the jump lines,
## white trail-marker posts, fallen logs and wooden picnic tables. Everything is merged into one
## vertex-coloured mesh; tables and logs get simple box collision (layer 1), the rope does not.
## Fixed seed, so every player and replay sees the same props.

const SEED := 9183
const ROPE := Color(0.06, 0.06, 0.06)
const STAKE := Color(0.42, 0.33, 0.22)
const MARKER := Color(0.92, 0.92, 0.90)
const BARK := Color(0.30, 0.22, 0.15)
const WOOD := Color(0.62, 0.48, 0.32)
const RANGE := 140.0

var terrain: Terrain
var _st := SurfaceTool.new()
var _rng := RandomNumberGenerator.new()


static func create(t: Terrain) -> TrailProps:
	var p := TrailProps.new()
	p.terrain = t
	p.name = "TrailProps"
	return p


func _ready() -> void:
	build()


func build() -> void:
	if terrain == null or terrain._trail.size() < 4 or terrain.editor_data.has("bare"):     # (bare: a natural line, no posts)
		return
	_rng.seed = SEED
	_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: PackedVector2Array = terrain._trail
	var n := pts.size()
	var half := terrain.trail_w * 0.5
	var total := (n - 1) * Terrain.DS
	# rope lines along both sides of every jump section (lip run-in to past the landing)
	for jd: Array in terrain._jumps:
		var s0 := float(jd[0]) - 14.0
		var s1 := float(jd[0]) + 30.0
		for side: float in [-1.0, 1.0]:
			_rope_line(s0, s1, side * (half + 1.3))
	# white marker posts and logs at intervals, picnic tables now and then
	var s := 20.0
	while s < total - 20.0:
		_marker(s, (half + 0.8) * (1.0 if _rng.randf() < 0.5 else -1.0))
		s += _rng.randf_range(55.0, 80.0)
	s = 35.0
	while s < total - 20.0:
		if not _near_jump(s):
			_log(s, (half + _rng.randf_range(2.0, 4.5)) * (1.0 if _rng.randf() < 0.5 else -1.0))
		s += _rng.randf_range(40.0, 70.0)
	s = 60.0
	while s < total - 30.0:
		_table(s, (half + _rng.randf_range(5.0, 8.0)) * (1.0 if _rng.randf() < 0.5 else -1.0))
		s += _rng.randf_range(140.0, 220.0)
	var mi := MeshInstance3D.new()
	_st.generate_normals()
	mi.mesh = _st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	WeatherGround.register(mat)
	mi.material_override = mat
	mi.visibility_range_end = RANGE * (0.65 if OS.has_feature("web") else 1.0)
	add_child(mi)
	print("trail props: %d verts, %d bodies" % [(mi.mesh as ArrayMesh).surface_get_array_len(0), get_child_count() - 1])


func _near_jump(s: float) -> bool:
	for jd: Array in terrain._jumps:
		if s > float(jd[0]) - 16.0 and s < float(jd[0]) + 32.0:
			return true
	return false


## World position (on the ground) at distance s along the trail, lat metres to the left.
func _ground(s: float, lat: float) -> Vector3:
	var pts: PackedVector2Array = terrain._trail
	var k := clampi(int(s / Terrain.DS), 0, pts.size() - 1)
	var t := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
	var p := pts[k] + Vector2(-t.y, t.x) * lat
	return Vector3(p.x, terrain.get_height(p.x, p.y), p.y)


func _dir(s: float) -> Vector3:
	var a := _ground(s - 1.0, 0.0)
	var b := _ground(s + 1.0, 0.0)
	var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
	return d.normalized() if d.length_squared() > 1e-4 else Vector3.FORWARD


func _rope_line(s0: float, s1: float, lat: float) -> void:
	const SPACING := 3.2
	var prev := Vector3.INF
	var s := s0
	while s <= s1:
		var g := _ground(s, lat)
		_box(g + Vector3(0, 0.3, 0), Vector3(0.05, 0.6, 0.05), Basis(), STAKE)
		var top := g + Vector3(0, 0.55, 0)
		if prev != Vector3.INF:
			# sagging rope between stakes, 4 straight pieces
			for i in 4:
				var a := _sag(prev, top, i / 4.0)
				var b := _sag(prev, top, (i + 1) / 4.0)
				_segment(a, b, 0.012, ROPE)
		prev = top
		s += SPACING


static func _sag(a: Vector3, b: Vector3, t: float) -> Vector3:
	return a.lerp(b, t) - Vector3(0, 0.12 * 4.0 * t * (1.0 - t), 0)


func _marker(s: float, lat: float) -> void:
	var g := _ground(s, lat)
	_box(g + Vector3(0, 0.55, 0), Vector3(0.09, 1.1, 0.09), Basis(Vector3.UP, _rng.randf() * TAU), MARKER)


func _log(s: float, lat: float) -> void:
	var g := _ground(s, lat)
	var d := _dir(s).rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
	var length := _rng.randf_range(3.0, 5.5)
	var r := _rng.randf_range(0.13, 0.22)
	var a := g - d * length * 0.5
	var b := g + d * length * 0.5
	a.y = terrain.get_height(a.x, a.z) + r * 0.8
	b.y = terrain.get_height(b.x, b.z) + r * 0.8
	_segment(a, b, r, BARK)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(r * 1.6, r * 1.6, length)
	cs.shape = box
	body.add_child(cs)
	body.transform = Transform3D(Basis.looking_at(b - a, Vector3.UP), (a + b) * 0.5)
	add_child(body)


func _table(s: float, lat: float) -> void:
	var g := _ground(s, lat)
	var bs := Basis(Vector3.UP, _rng.randf() * TAU)
	var o := g
	_box(o + bs * Vector3(0, 0.74, 0), Vector3(0.8, 0.05, 1.8), bs, WOOD)              # top
	for sx: float in [-1.0, 1.0]:
		_box(o + bs * Vector3(0.62 * sx, 0.44, 0), Vector3(0.28, 0.04, 1.8), bs, WOOD)  # benches
		for sz: float in [-1.0, 1.0]:
			_box(o + bs * Vector3(0.3 * sx, 0.37, 0.7 * sz), Vector3(0.06, 0.74, 0.06), bs, WOOD)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.5, 0.76, 1.8)
	cs.shape = box
	body.add_child(cs)
	body.transform = Transform3D(bs, o + Vector3(0, 0.38, 0))
	add_child(body)


## Square-section beam from a to b.
func _segment(a: Vector3, b: Vector3, r: float, c: Color) -> void:
	var d := b - a
	if d.length_squared() < 1e-6:
		return
	var bs := Basis.looking_at(d, Vector3.UP if absf(d.normalized().y) < 0.95 else Vector3.RIGHT)
	_box((a + b) * 0.5, Vector3(r * 2.0, r * 2.0, d.length()), bs, c)


func _box(center: Vector3, size: Vector3, bs: Basis, c: Color) -> void:
	var h := size * 0.5
	var corners: Array[Vector3] = []
	for i in 8:
		var v := Vector3(h.x * (1 if i & 1 else -1), h.y * (1 if i & 2 else -1), h.z * (1 if i & 4 else -1))
		corners.append(center + bs * v)
	const FACES := [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	_st.set_color(c)
	for f: Array in FACES:
		var q: Array[Vector3] = [corners[f[0]], corners[f[1]], corners[f[2]], corners[f[3]]]
		_st.add_vertex(q[0]); _st.add_vertex(q[1]); _st.add_vertex(q[2])
		_st.add_vertex(q[0]); _st.add_vertex(q[2]); _st.add_vertex(q[3])
