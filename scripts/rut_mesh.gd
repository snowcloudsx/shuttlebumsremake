extends Node3D
## The motocross bike's deep ruts as the ground's real shape (RutField owns this): round the camera, each
## 2.4 m chunk with one in it gets its own piece of ground at the ruts' own 7.5 cm, made once from the
## terrain under it and pushed down (and up into the lips) by the ground shader from the same rut map the
## wheels ride. The terrain's own coarse triangles are left out where it's dug (the shader's rut_rows says
## which chunks), so you look into a rut and the tyre stands in it. Further off, ruts are only shaded.
## Leaving pixels out costs the whole piece of ground some speed, so only the terrain's pieces with a
## deep rut in them are drawn with that version of the shader (_cut).
##
## A piece is a few ms of work, so it's made over some frames, the one ahead of the front wheel first.

const CELL := 0.075
const CHUNK := 32
const SIDE := CHUNK + 1
const SIZE := CELL * CHUNK

var field: Node
var _marked := {}                 # chunks with a deep rut: Vector2i -> true
var _made := {}                   # those with their piece of ground: Vector2i -> MeshInstance3D
var _job := {}
var _serial := -1
var _for: Terrain
var _rows := PackedInt32Array()
var _look := 0.0
var _cut: ShaderMaterial          # the terrain's material, with what's dug left out (not on the web: see the shader)
var _cut_on := {}                 # the terrain's pieces drawn with it: MeshInstance3D -> true
var _warm: MeshInstance3D
static var _index := PackedInt32Array()


func _init(f: Node = null) -> void:
	field = f


func _ready() -> void:
	_rows.resize(24)
	if _index.is_empty():
		for z in CHUNK:
			for x in CHUNK:
				var s := z * SIDE + x
				_index.append_array([s, s + 1, s + SIDE, s + 1, s + SIDE + 1, s + SIDE])


## Ground cells x0..x1, z0..z1 (world cells) have a deep rut in them.
func mark(x0: int, z0: int, x1: int, z1: int) -> void:
	for kz in range(floori(float(z0) / CHUNK), floori(float(z1) / CHUNK) + 1):
		for kx in range(floori(float(x0) / CHUNK), floori(float(x1) / CHUNK) + 1):
			_marked[Vector2i(kx, kz)] = true


func clear() -> void:
	_marked.clear()
	_drop_all()


func _drop_all() -> void:
	_job = {}
	for k: Vector2i in _made:
		(_made[k] as Node).queue_free()
	_made.clear()
	_push()


## Tell the ground which chunks are drawn here.
func _push() -> void:
	_rows.fill(0)
	var w: int = RutField._n / CHUNK
	for k: Vector2i in _made:
		_rows[posmod(k.y, w)] |= 1 << posmod(k.x, w)
	if _for == null or not is_instance_valid(_for) or _for._mat == null:
		_cut_on.clear()
		return
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_for._mat.set_shader_parameter("rut_rows", _rows)
		return
	if _cut == null:
		_make_cut()
	_cut.set_shader_parameter("rut_rows", _rows)
	var want := {}
	for k: Vector2i in _made:
		for c: Vector2i in [k, k + Vector2i(1, 0), k + Vector2i(0, 1), k + Vector2i(1, 1)]:
			var at := Vector2i(floori(c.x * SIZE + Terrain.HALF), floori(c.y * SIZE + Terrain.HALF))
			for piece: Variant in [_for._chunks.get(at / _for._chunk_size), _for._fine_meshes.get(at / 16)]:
				if piece is MeshInstance3D:
					want[piece] = true
	for m: Variant in _cut_on:
		if is_instance_valid(m) and not want.has(m):
			(m as MeshInstance3D).material_override = null
	for m: MeshInstance3D in want:
		m.material_override = _cut
	_cut_on = want
	_match()


func _make_cut() -> void:
	var sh := Shader.new()
	sh.code = "#define RUT_CUT\n" + _for._mat.shader.code
	_cut = ShaderMaterial.new()
	_cut.shader = sh
	_match()
	# one triangle far under the ground: the graphics card gets it ready now, not at the first rut
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3(0.01, 0, 0), Vector3(0, 0, 0.01)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP])
	arr[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _cut)
	_warm = MeshInstance3D.new()
	_warm.mesh = am
	_warm.position = Vector3(0, -900, 0)
	add_child(_warm)


## Everything set on the terrain's material (Graphics, the Workshop's contours, the season), on ours too.
func _match() -> void:
	for u: Dictionary in _for._mat.shader.get_shader_uniform_list():
		if u["name"] != "rut_rows":
			_cut.set_shader_parameter(u["name"], _for._mat.get_shader_parameter(u["name"]))


func _process(delta: float) -> void:
	var bike: Bike = field.bike
	if bike == null or not is_instance_valid(bike) or bike.terrain == null or not is_instance_valid(bike.terrain):
		return
	if bike.terrain != _for or bike.terrain.edit_serial != _serial:
		_drop_all()                       # (another map, or it was dug in the Workshop)
		_for = bike.terrain
		_serial = _for.edit_serial
		_push()
	if WeatherGround.snow > 0.2:
		if not _made.is_empty():
			_drop_all()                   # (WeatherField packs snow its own way)
		return
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else bike.global_position
	var web: bool = RutField._n <= 512
	var far := 12.0 if web else 20.0
	_look -= delta
	if _look <= 0.0:
		_look = 0.1
		if not _cut_on.is_empty():
			_match()
		if not bike.moto.is_empty() and bike.grounded[1] and bike.contact_terrain[1] and bike.speed > 1.0:
			var ahead: Vector3 = bike.contact_position[1] + bike.linear_velocity * 0.3
			_marked[Vector2i(floori(ahead.x / SIZE), floori(ahead.z / SIZE))] = true
		var gone := false
		for k: Vector2i in _made.keys():
			if _away(k, eye) > far + 4.0:
				(_made[k] as Node).queue_free()
				_made.erase(k)
				gone = true
		if gone:
			_push()
	var until := Time.get_ticks_usec() + (3000 if web else 2500)
	while Time.get_ticks_usec() < until:
		if _job.is_empty():
			var best := far
			var at := Vector2i.ZERO
			# (nearest the bike first: that's where one's opening)
			var from := bike.global_position if bike.global_position.distance_to(eye) < far else eye
			for k: Vector2i in _marked:
				if not _made.has(k) and _away(k, eye) < far:
					var d := _away(k, from)
					if d < best:
						best = d
						at = k
			if best >= far:
				return
			_job = _start(at)
			if _job.is_empty():
				_marked.erase(at)             # (off the edge of the map)
				continue
		_row(_job)
		if int(_job["z"]) == SIDE:
			_finish(_job)
			_job = {}


static func _away(k: Vector2i, p: Vector3) -> float:
	return Vector2((k.x + 0.5) * SIZE - p.x, (k.y + 0.5) * SIZE - p.z).length()


## The terrain's own corners under a chunk, once each.
func _start(k: Vector2i) -> Dictionary:
	const N := Terrain.N
	var i0 := floori(k.x * SIZE + Terrain.HALF)
	var j0 := floori(k.y * SIZE + Terrain.HALF)
	var i1 := floori((k.x + 1) * SIZE + Terrain.HALF) + 1
	var j1 := floori((k.y + 1) * SIZE + Terrain.HALF) + 1
	if i0 < 1 or j0 < 1 or i1 > N - 2 or j1 > N - 2:
		return {}
	var clay := _for.style == Terrain.Style.BADLANDS and not (_for.editor_data.get("clay", []) as Array).is_empty()
	var job := {"k": k, "z": 0, "i0": i0, "j0": j0, "w": i1 - i0 + 1, "low": INF, "high": -INF, "clay": clay,
		"ch": PackedFloat32Array(), "cn": PackedVector3Array(), "cc": PackedColorArray(), "cu": PackedVector2Array(), "cp": PackedVector2Array(),
		"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "u": PackedVector2Array(), "p": PackedVector2Array()}
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var c := j * N + i
			var nrm := _for._normal_at(i, j)
			var col := _for._vertex_color(c, nrm)
			col.a = 0.0                       # (what tells the shader this is one of ours)
			job["ch"].append(_for.heights[c])
			job["cn"].append(nrm)
			job["cc"].append(col)
			job["cu"].append(Vector2(_for.dirt[c], _for._coln[c]))
			job["cp"].append(_for._clay_at(i - Terrain.HALF, j - Terrain.HALF) if clay else Vector2.ZERO)
	return job


## One row of a chunk's points, on the very triangles the terrain draws.
func _row(job: Dictionary) -> void:
	const N := Terrain.N
	var k: Vector2i = job["k"]
	var ch: PackedFloat32Array = job["ch"]
	var cn: PackedVector3Array = job["cn"]
	var cc: PackedColorArray = job["cc"]
	var cu: PackedVector2Array = job["cu"]
	var cp: PackedVector2Array = job["cp"]
	var w: int = job["w"]
	var i0: int = job["i0"]
	var z := (k.y * CHUNK + int(job["z"])) * CELL
	var fz := z + Terrain.HALF
	var j := int(fz)
	var tz := fz - j
	var jr: int = (j - int(job["j0"])) * w
	var fine: Dictionary = _for._fine_ring
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	var cs := PackedColorArray()
	var us := PackedVector2Array()
	var ps := PackedVector2Array()
	for a in SIDE:
		var x := (k.x * CHUNK + a) * CELL
		var fx := x + Terrain.HALF
		var i := int(fx)
		var tx := fx - i
		var s := jr + i - i0
		# the same split as Terrain.get_height: the diagonal from (i + 1, j) to (i, j + 1)
		var q := s if tx + tz <= 1.0 else s + w + 1
		var w0 := 1.0 - tx - tz if tx + tz <= 1.0 else tx + tz - 1.0
		var w1 := tx if tx + tz <= 1.0 else 1.0 - tz
		var w2 := 1.0 - w0 - w1
		var h := ch[q] * w0 + ch[s + 1] * w1 + ch[s + w] * w2
		var n := cn[q] * w0 + cn[s + 1] * w1 + cn[s + w] * w2
		if not fine.is_empty() and fine.has(j * N + i):       # a built jump: its cells are drawn at 25 cm
			var g: Array = _for._fine_cell(j * N + i)
			var p4 := mini(int(tx * 4.0), 3)
			var q4 := mini(int(tz * 4.0), 3)
			var ux := tx * 4.0 - p4
			var uz := tz * 4.0 - q4
			var f := q4 * 5 + p4
			var o := f if ux + uz <= 1.0 else f + 6
			var f0 := 1.0 - ux - uz if ux + uz <= 1.0 else ux + uz - 1.0
			var f1 := ux if ux + uz <= 1.0 else 1.0 - uz
			var f2 := 1.0 - f0 - f1
			h = g[1][o].y * f0 + g[1][f + 1].y * f1 + g[1][f + 5].y * f2
			n = g[2][o] * f0 + g[2][f + 1] * f1 + g[2][f + 5] * f2
		vs.append(Vector3(x, h, z))
		ns.append(n.normalized())
		cs.append(cc[q] * w0 + cc[s + 1] * w1 + cc[s + w] * w2)
		us.append(cu[q] * w0 + cu[s + 1] * w1 + cu[s + w] * w2)
		if job["clay"]:
			ps.append(cp[q] * w0 + cp[s + 1] * w1 + cp[s + w] * w2)
		job["low"] = minf(job["low"], h)
		job["high"] = maxf(job["high"], h)
	job["v"].append_array(vs)
	job["n"].append_array(ns)
	job["c"].append_array(cs)
	job["u"].append_array(us)
	job["p"].append_array(ps)
	job["z"] = int(job["z"]) + 1


func _finish(job: Dictionary) -> void:
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = job["v"]
	arr[Mesh.ARRAY_NORMAL] = job["n"]
	arr[Mesh.ARRAY_COLOR] = job["c"]
	arr[Mesh.ARRAY_TEX_UV] = job["u"]
	if job["clay"]:
		arr[Mesh.ARRAY_TEX_UV2] = job["p"]
	arr[Mesh.ARRAY_INDEX] = _index
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _for._mat)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	var k: Vector2i = job["k"]
	mi.custom_aabb = AABB(Vector3(k.x * SIZE, float(job["low"]) - 0.35, k.y * SIZE), Vector3(SIZE, float(job["high"]) - float(job["low"]) + 0.5, SIZE))
	add_child(mi)
	_made[k] = mi
	_push()
