extends Node3D
## Persistent rideable structures and scenery authored by the in-game editor.

const Lines := preload("res://scripts/editor_lines.gd")
const Slabs := preload("res://scripts/rock_slabs.gd")
const PROP_NAMES := ["Boulder", "Pine", "Log", "Trail marker", "Picnic table", "Rope line", "White post", "Fallen trunk", "Limestone rocks", "Tall pine", "Juniper", "Granite rollover", "Granite drop"]
const WOOD_STYLES := ["Deck", "Ladder", "Wall ride"]
var terrain: Terrain
var _objects: Node3D
var _markers: Node3D
var _wood := U.mat(Color("#ab7950"))
var _support := U.mat(Color("#5b422d"))
var _stone := U.mat(Color("#747870"))
var _green := U.mat(Color("#315d49"))
var _pale := U.mat(Color("#c9ac7c"))
var _rope := U.mat(Color("#3a3128"))
var _white := U.mat(Color("#e6e2d8"))
var _bleached := StandardMaterial3D.new()
var _flag := U.mat(Color("#51dbc1"))


func _ready() -> void:
	_bleached.vertex_color_use_as_albedo = true
	_bleached.vertex_color_is_srgb = true
	_bleached.roughness = 0.9
	Graphics.style_material(_bleached)
	WeatherGround.register(_bleached)
	WeatherGround.register(_stone)        # placed boulders get wet and take snow too
	_objects = Node3D.new()
	_markers = Node3D.new()
	add_child(_objects)
	add_child(_markers)
	_markers.hide()
	rebuild()


func show_spawns(show_markers: bool) -> void:
	_markers.visible = show_markers


# There is no limit on how many things a map has, so one change must not remake them all. Every
# placed thing is a piece: {tag, payload, area, nodes, box}. A rebuild keeps the pieces whose
# record is the same and whose ground hasn't moved, and makes only the rest.
var revision := 0                     # goes up with every rebuild (outlines are put on again)
var _pieces := {}                     # tag ("<key>:<index>") -> piece
var _placed: Array[Dictionary] = []   # the pieces of editor_data "objects", in that order
var _was := {}                        # during a rebuild: payload hash -> pieces not used again yet
var _seen := PackedFloat32Array()     # the ground as it was at the last rebuild
var _moved := {}                      # grid row -> Vector2i(first, last) column that moved since
var _moved_before := {}               # the same for the rebuild before (the fine ground lags one)


func rebuild() -> void:
	revision += 1
	_find_moved_ground()
	_was = {}
	for tag: String in _pieces:
		var piece: Dictionary = _pieces[tag]
		var h: int = piece.hash
		if _was.has(h):
			(_was[h] as Array).append(piece)
		else:
			_was[h] = [piece]
	_pieces = {}
	_placed = []
	var objects: Array = terrain.editor_data.get("objects", [])
	for i in objects.size():
		var item: Dictionary = objects[i]
		_placed.append(_piece(_objects, "objects:%d" % i, ["object", item], _reach(item), _make_object.bind(item)))
	var trails: Dictionary = terrain.editor_data.get(TrailRecords.KEY, {})
	for id: String in trails:
		_piece(_objects, "trail:" + id, ["trail", trails[id]], 12.0, _trail_sign.bind(trails[id]))
	var spawns: Array = terrain.editor_data.get("spawns", [])
	for i in spawns.size():
		# (its name can come from its place in the list)
		_piece(_markers, "spawns:%d" % i, ["spawn", spawns[i], BuildMode.start_name(spawns, i)], 6.0, _start_flag.bind(spawns, i))
	var race: Dictionary = terrain.editor_data.get("race", {})
	if race.has("start"):
		_gate_piece("start:0", race.start, Color("#f08a3c"))
	var cps: Array = race.get("checkpoints", [])
	for i in cps.size():
		_gate_piece("checkpoint:%d" % i, cps[i], Color(1, 1, 1))
	if race.has("finish"):
		_gate_piece("finish:0", race.finish, Color(0.1, 0.1, 0.12))
	for h: int in _was:
		for piece: Dictionary in _was[h]:
			for n: Node in piece.nodes:
				n.get_parent().remove_child(n)
				n.queue_free()
	_was = {}


func _gate_piece(tag: String, gate: Dictionary, colour: Color) -> void:
	_piece(_markers, tag, ["gate", gate, colour], float(gate.get("width", 14.0)) * 0.5 + 6.0, _gate_marker.bind(gate, colour))


## The piece for one record: the one from before if nothing about it changed, else made now by
## `make` (which adds its nodes to `group`). `reach`: how far from its points it touches the ground.
func _piece(group: Node3D, tag: String, payload: Array, reach: float, make: Callable) -> Dictionary:
	var h := payload.hash()
	var old: Array = _was.get(h, [])
	for k in old.size():
		var piece: Dictionary = old[k]
		if piece.payload == payload and not _ground_moved(piece.area):
			old.remove_at(k)
			piece.tag = tag
			_pieces[tag] = piece
			return piece
	var from := group.get_child_count()
	make.call()
	var nodes: Array[Node] = []
	for k in range(from, group.get_child_count()):
		nodes.append(group.get_child(k))
	var made := {"tag": tag, "hash": h, "payload": payload.duplicate(true), "area": _area(payload[1], reach), "nodes": nodes}
	_pieces[tag] = made
	return made


func _make_object(item: Dictionary) -> void:
	match item.get("kind", ""):
		"prop":
			_prop(item)
		"wood":
			_wood_path(item)
		"dirt":
			_objects.add_child(DirtShapes.from_item(terrain, item))
		"bankfence":
			_objects.add_child(BankWall.fence_node(item["points"]))
		"garden":
			_garden(item)
		"scatter":
			_scatter(item)
		"teeter":
			_teeter(item)


## How far from its points a placed thing can touch the ground (generous).
static func _reach(item: Dictionary) -> float:
	if item.get("kind", "") == "prop":
		return 2.0 + 7.0 * float(item.get("size", 1.0))
	return 12.0 + float(item.get("width", 4.0)) + 3.0 * float(item.get("height", 0.0))


static func _points_of(rec: Dictionary) -> PackedVector3Array:
	if rec.has("points"):
		return rec["points"]
	if rec.has("line"):
		return rec["line"]
	return PackedVector3Array([rec["point"]]) if rec.has("point") else PackedVector3Array()


## The ground cells a record stands on: grid columns x, rows y.
static func _area(rec: Dictionary, reach: float) -> Rect2i:
	var pts := _points_of(rec)
	if pts.is_empty():
		return Rect2i()
	var lo := Vector2(pts[0].x, pts[0].z)
	var hi := lo
	for p in pts:
		lo = lo.min(Vector2(p.x, p.z))
		hi = hi.max(Vector2(p.x, p.z))
	var r := Vector2(reach, reach)
	var half := Vector2(Terrain.HALF, Terrain.HALF)
	var a := Vector2i((lo - r + half).floor())
	return Rect2i(a, Vector2i((hi + r + half).ceil()) - a)


func _find_moved_ground() -> void:
	_moved_before = _moved
	_moved = {}
	var n := Terrain.N
	if _seen.size() != terrain.heights.size():
		_seen = terrain.heights.duplicate()
		return
	if _seen == terrain.heights:
		return
	for j in n:
		var now := terrain.heights.slice(j * n, (j + 1) * n)
		var before := _seen.slice(j * n, (j + 1) * n)
		if now == before:
			continue
		var a := 0
		while now[a] == before[a]:
			a += 1
		var b := n - 1
		while now[b] == before[b]:
			b -= 1
		_moved[j] = Vector2i(a, b)
	_seen = terrain.heights.duplicate()


func _ground_moved(area: Rect2i) -> bool:
	for rows: Dictionary in [_moved, _moved_before]:
		if rows.is_empty():
			continue
		for j in range(area.position.y, area.end.y + 1):
			if rows.has(j):
				var span: Vector2i = rows[j]
				if span.x <= area.end.x and span.y >= area.position.x:
					return true
	return false


## The drawn parts (GeometryInstance3D) of one Workshop item: key is "objects", "spawns",
## "start", "finish" or "checkpoint".
func nodes_for(key: String, index: int) -> Array:
	var out: Array = []
	var piece: Dictionary = _pieces.get("%s:%d" % [key, index], {})
	for n: Node in piece.get("nodes", []):
		_geometry(n, out)
	return out


## The placed things (indices into editor_data "objects") that can be within `reach` metres of
## `at` or on the pointer's ray (from = Vector3.INF: no ray). The rest needn't be looked at.
func near(at: Vector3, reach: float, from: Vector3, dir: Vector3) -> PackedInt32Array:
	var out := PackedInt32Array()
	var ray := from != Vector3.INF
	for i in _placed.size():
		var piece := _placed[i]
		if not piece.has("box"):
			piece["box"] = _box_of(piece)
		var box: AABB = piece.box
		if at.x > box.position.x - reach and at.x < box.end.x + reach and at.z > box.position.z - reach and at.z < box.end.z + reach:
			out.append(i)
		elif ray and box.intersects_ray(from, dir) != null:
			out.append(i)
	return out


## Everything a piece draws and its points, a metre to spare (a teeter-totter tips).
func _box_of(piece: Dictionary) -> AABB:
	var box := AABB()
	var first := true
	for p in _points_of(piece.payload[1]):
		box = AABB(p, Vector3.ZERO) if first else box.expand(p)
		first = false
	var parts: Array = []
	for n: Node in piece.nodes:
		_geometry(n, parts)
	for g: GeometryInstance3D in parts:
		var b := g.global_transform * g.get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box.grow(1.0)


static func _geometry(n: Node, out: Array) -> void:
	if n is GeometryInstance3D and not (n is Label3D):
		out.append(n)
	for c in n.get_children():
		_geometry(c, out)


func get_nearest_spawn(point: Vector3) -> Dictionary:
	var best := INF
	var result := {}
	for spawn: Dictionary in terrain.editor_data.get("spawns", []):
		var position: Vector3 = spawn["point"]
		var range_squared := Vector2(position.x - point.x, position.z - point.z).length_squared()
		if range_squared < best:
			best = range_squared
			result = spawn
	return result


func _prop(item: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = Transform3D(Basis(Vector3.UP, float(item.get("yaw", 0.0))), item["point"])
	_objects.add_child(body)
	var size: float = item.get("size", 1.0)
	match int(item.get("type", 0)):
		0:
			var rock := SphereMesh.new()
			rock.radius = size * 0.7
			rock.height = size
			rock.radial_segments = 6
			rock.rings = 3
			var mesh := MeshInstance3D.new()
			mesh.mesh = rock
			mesh.material_override = _stone
			mesh.position.y = size * 0.28
			body.add_child(mesh)
			# the hitbox is the squashed rock you see (a round ball stood ~20 cm proud of its top)
			_collision(body, rock.create_convex_shape(), mesh.position)
		1:
			var trunk := CylinderShape3D.new()
			trunk.radius = 0.16 * size
			trunk.height = size * 3.0
			_collision(body, trunk, Vector3.UP * trunk.height * 0.5)
			# a proper tree (Trees.pine), the same look as the trail-side pines; its own
			# variation from where it stands
			var rng := RandomNumberGenerator.new()
			var p: Vector3 = item["point"]
			rng.seed = hash(Vector2i(roundi(p.x * 10.0), roundi(p.z * 10.0)))
			var trunks := TrailRocks.Geo.new()
			trunks.collide = false
			var foliage := TrailRocks.Geo.new()
			foliage.collide = false
			Trees.pine(trunks, foliage, rng, Vector3.ZERO, size * 4.4,
				Trees.Kind.SPRUCE if rng.randf() < 0.4 else Trees.Kind.PINE)
			for g: TrailRocks.Geo in [trunks, foliage]:
				var mi := MeshInstance3D.new()
				mi.mesh = g.mesh(Trees.material())
				body.add_child(mi)
		2:
			var shape := BoxShape3D.new()
			shape.size = Vector3(0.4, 0.36, 2.4) * size
			var mesh := U.box(shape.size, _support)
			mesh.position.y = shape.size.y * 0.44
			body.add_child(mesh)
			_collision(body, shape, mesh.position)
		3:
			_marker(body, Vector3.ZERO)
		4:
			# picnic table: top, two benches, splayed legs
			for part: Array in [[Vector3(0.8, 0.05, 1.8), Vector3(0, 0.74, 0)], [Vector3(0.28, 0.04, 1.8), Vector3(0.62, 0.44, 0)],
					[Vector3(0.28, 0.04, 1.8), Vector3(-0.62, 0.44, 0)], [Vector3(1.4, 0.07, 0.07), Vector3(0, 0.39, 0.62)],
					[Vector3(1.4, 0.07, 0.07), Vector3(0, 0.39, -0.62)]]:
				var m := U.box((part[0] as Vector3) * size, _pale)
				m.position = (part[1] as Vector3) * size
				body.add_child(m)
			for sx: float in [-1.0, 1.0]:
				for sz: float in [-0.66, 0.66]:
					_beam(body, Vector3(0.55 * sx, 0.0, sz) * size, Vector3(0.25 * sx, 0.73, sz) * size, 0.07 * size, _pale)
			var box := BoxShape3D.new()
			box.size = Vector3(1.45, 0.76, 1.8) * size
			_collision(body, box, Vector3.UP * 0.38 * size)
		5:
			# 10 m of thin rope on knee-high stakes, along the way it faces, up and down with the ground
			var prev := Vector3.INF
			var to_local := body.transform.affine_inverse()
			for k in 5:
				var w := body.transform * Vector3(0, 0, (k - 2) * 2.5 * size)
				w.y = terrain.get_height(w.x, w.z)
				var foot := to_local * w
				_beam(body, foot - Vector3.UP * 0.15, foot + Vector3.UP * 0.75, 0.045, _support)
				var top := foot + Vector3.UP * 0.68
				if prev != Vector3.INF:
					for q in 4:
						var a := prev.lerp(top, q / 4.0) - Vector3.UP * 0.5 * (q / 4.0) * (1.0 - q / 4.0)
						var b := prev.lerp(top, (q + 1) / 4.0) - Vector3.UP * 0.5 * ((q + 1) / 4.0) * (1.0 - (q + 1) / 4.0)
						_beam(body, a, b, 0.018, _rope)
				prev = top
		6:
			_beam(body, Vector3.DOWN * 0.2, Vector3.UP * 1.1 * size, 0.1 * size, _white)
			var post := CylinderShape3D.new()
			post.radius = 0.06 * size
			post.height = 1.1 * size
			_collision(body, post, Vector3.UP * 0.55 * size)
		7:
			_fallen(body, item["point"], size)
		8:
			_limestone(body, item["point"], size)
		9:
			var pine := MeshInstance3D.new()
			var at: Vector3 = item["point"]
			var tall := 15.0 * size
			var pick := absi(hash(Vector2i(roundi(at.x * 10.0), roundi(at.z * 10.0))))
			if Graphics.has_photos():
				pine.mesh = ForestPlants.pine(pick)
				pine.scale = Vector3.ONE * tall / ForestPlants.TALL
			else:                         # browser: no bark photo, so the low-poly pine
				var rng := RandomNumberGenerator.new()
				rng.seed = pick
				var g := TrailRocks.Geo.new()
				g.collide = false
				Trees.pine(g, g, rng, Vector3.ZERO, tall)
				pine.mesh = g.mesh(Trees.material())
			body.add_child(pine)
			var stem := CylinderShape3D.new()
			stem.radius = tall * ForestPlants.TRUNK
			stem.height = 6.0
			_collision(body, stem, Vector3.UP * 2.9)
		10:
			var bush := MeshInstance3D.new()
			var at: Vector3 = item["point"]
			var pick := absi(hash(Vector2i(roundi(at.x * 10.0), roundi(at.z * 10.0))))
			if Graphics.has_photos():
				bush.mesh = ForestPlants.juniper(pick)
				bush.scale = Vector3.ONE * 1.8 * size
			else:
				var rng := RandomNumberGenerator.new()
				rng.seed = pick
				var g := TrailRocks.Geo.new()
				for k in 4:
					TrailGround._blob(g, rng, Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(0.3, 0.9), rng.randf_range(-0.4, 0.4)) * size,
						size * rng.randf_range(0.4, 0.7), size * rng.randf_range(0.6, 0.9), Color(0.16, 0.22, 0.13) * rng.randf_range(0.85, 1.15))
				bush.mesh = g.mesh(Trees.material())
			body.add_child(bush)
		11:
			Slabs.build(body, terrain, Slabs.ROLLOVER, size)
		12:
			Slabs.build(body, terrain, Slabs.DROP, size)


## A bleached trunk lying on the ground, bark gone, a few broken branches left on it.
func _fallen(body: StaticBody3D, at: Vector3, size: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(roundi(at.x * 10.0), roundi(at.z * 10.0)))
	var inv := body.transform.affine_inverse()
	var length := 5.5 * size
	var ends: Array[Vector3] = []
	for s: float in [-0.5, 0.5]:
		var w := body.transform * Vector3(0, 0, s * length)
		w.y = terrain.get_height(w.x, w.z) + 0.12 * size
		ends.append(inv * w)
	var g := TrailRocks.Geo.new()
	var c := Color(0.66, 0.60, 0.52, 0.0)
	Trees._trunk(g, ends[0], ends[1], 0.17 * size, 0.09 * size, 8, c, c.lightened(0.08), 0.0, 0.0)
	for k in rng.randi_range(4, 7):
		var o := ends[0].lerp(ends[1], rng.randf_range(0.35, 0.97))
		var d := Vector3(rng.randf_range(-1, 1), rng.randf_range(0.15, 1.0), rng.randf_range(0.1, 0.9)).normalized()
		Trees._trunk(g, o, o + d * rng.randf_range(0.4, 1.3) * size, 0.035 * size, 0.01, 5, c, c.lightened(0.1), 0.0, 0.0)
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(_bleached)
	body.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(g.faces)
	_collision(body, shape, Vector3.ZERO)


## A jagged outcrop of pale limestone you can ride over, longer the way it faces: one broken-up
## sheet of flat faces that sinks into the ground at its edge.
func _limestone(body: StaticBody3D, at: Vector3, size: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(roundi(at.x * 10.0), roundi(at.z * 10.0)))
	var nz := FastNoiseLite.new()
	nz.seed = rng.randi() % 100000
	nz.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	nz.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	nz.fractal_octaves = 2
	nz.frequency = 0.22
	var wide := 2.3 * size
	var long := 4.1 * size
	const NX := 13
	const NZ := 21
	var inv := body.transform.affine_inverse()
	var grid := PackedVector3Array()
	for j in NZ:
		for i in NX:
			var u := (i / float(NX - 1)) * 2.0 - 1.0
			var v := (j / float(NZ - 1)) * 2.0 - 1.0
			var edge := (i == 0 or j == 0 or i == NX - 1 or j == NZ - 1)
			var w := body.transform * Vector3((u + (0.0 if edge else rng.randf_range(-0.05, 0.05))) * wide, 0.0, (v + (0.0 if edge else rng.randf_range(-0.03, 0.03))) * long)
			var d := sqrt(u * u + v * v) + 0.18 * nz.get_noise_2d(w.x * 1.7 + 50.0, w.z * 1.7)
			var rise := 1.0 - smoothstep(0.35, 1.0, d)
			var up := (0.55 + 0.6 * (nz.get_noise_2d(w.x, w.z) * 0.5 + 0.5) + rng.randf_range(-0.09, 0.09)) * size * rise
			w.y = terrain.get_height(w.x, w.z) + (up if rise > 0.02 else 0.0) - 0.22 * (1.0 - rise)
			grid.append(inv * w)
	var g := TrailRocks.Geo.new()
	for j in NZ - 1:
		for i in NX - 1:
			var a := grid[j * NX + i]
			var b := grid[j * NX + i + 1]
			var c := grid[(j + 1) * NX + i + 1]
			var d := grid[(j + 1) * NX + i]
			for tri: Array in ([[a, b, c], [a, c, d]] if rng.randf() < 0.5 else [[a, b, d], [b, c, d]]):
				var n: Vector3 = (tri[1] - tri[0]).cross(tri[2] - tri[0]).normalized()
				var tone := Color(0.60, 0.62, 0.65).lerp(Color(0.86, 0.87, 0.88), clampf(absf(n.y) * 1.1 - 0.15 + rng.randf_range(-0.14, 0.14), 0.0, 1.0))
				g.flat(tri[0], tri[1], tri[2], Vector3.UP, tone, tone, tone)
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(_bleached)
	body.add_child(mi)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(g.faces)
	_collision(body, shape, Vector3.ZERO)
	body.set_meta("surface", "rock")


func _wood_path(item: Dictionary) -> void:
	var points: PackedVector3Array = item["points"]
	if points.size() < 2:
		return
	var line := Lines.spline(points, 0.30)
	var width: float = item["width"]
	var bank: float = item["bank"]
	var anchors: PackedFloat32Array = item.get("point_banks", PackedFloat32Array())
	var point_banks := PackedFloat32Array()
	if anchors.size() == points.size():
		for k in range(1, points.size()):
			var d := points[k] - points[k - 1]
			var count := maxi(1, ceili(Vector2(d.x, d.z).length() / 0.30))
			for j in count:
				point_banks.append(lerpf(anchors[k - 1], anchors[k], float(j) / count))
		point_banks.append(anchors[-1])
	var style: int = item["style"]
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	_objects.add_child(body)
	if style == 2:
		body.set_meta("wallride", true)          # Bike holds its lean square to it
	var plank_depth := 0.12
	var planks := MultiMesh.new()
	planks.transform_format = MultiMesh.TRANSFORM_3D
	planks.use_colors = true
	var mesh := BoxMesh.new()
	_wood.vertex_color_use_as_albedo = true
	mesh.material = _wood
	planks.mesh = mesh
	planks.instance_count = line.size() - 1
	var faces := PackedVector3Array()
	var edges: Array[Vector3] = []
	var supports := bool(item.get("supports", true))
	for i in line.size():
		var p := line[i]
		var heading := (line[mini(i + 1, line.size() - 1)] - line[maxi(i - 1, 0)]).normalized()
		var right := heading.cross(Vector3.UP).normalized()
		# (a banked deck eases flat at its ends to meet the ground; a wallride is a wall to its very
		# ends: tapered, its ends twisted flat)
		var taper := 1.0 if style == 2 else minf(1.0, minf(i, line.size() - 1 - i) / 5.0)
		var local_bank := bank + (point_banks[i] if i < point_banks.size() else 0.0)
		var bank_cap := 85.0 if style == 2 else 65.0
		right = right.rotated(heading, deg_to_rad(clampf(local_bank, -bank_cap, bank_cap)) * taper)
		edges.append(p - right * width * 0.5)
		edges.append(p + right * width * 0.5)
		if i == 0:
			continue
		var back := p - line[i - 1]
		var forward := back.normalized()
		var up := right.cross(forward).normalized()
		var center := p - back * 0.5 - up * plank_depth * 0.5
		var gap := minf(float(item.get("gap", 0.018)) * (2.4 if style == 1 else 1.0), back.length() * 0.32)
		var basis := Basis(right * width, up * plank_depth, -forward * maxf(0.04, back.length() - gap))
		planks.set_instance_transform(i - 1, Transform3D(basis, center))
		var tone := 0.72 + 0.24 * (sin(i * 4.231) * 0.5 + 0.5)
		planks.set_instance_color(i - 1, Color(tone, tone * 0.96, tone * 0.89))
		var j := i * 2
		for index in [j - 2, j, j - 1, j - 1, j, j + 1]:
			faces.append(edges[index])
		var support_spacing := 7 if style == 1 else 11
		if supports and (i % support_spacing == 0 or i == line.size() - 1):
			var previous := maxi(0, (i - 1) / support_spacing * support_spacing)
			for side: float in [-1, 1]:
				var top := p + right * width * side * 0.41 - up * 0.09
				var ground := Vector3(top.x, terrain.get_height(top.x, top.z), top.z)
				if top.y > ground.y + 0.20:
					_beam(body, ground, top, 0.14 if style == 1 else 0.21, _support)
				var beam_end := edges[previous * 2].lerp(edges[previous * 2 + 1], 0.5 + side * 0.41) - Vector3.UP * 0.14
				_beam(body, beam_end, top, 0.15, _support)
			_beam(body, edges[j] - up * 0.17, edges[j + 1] - up * 0.17, 0.16, _support)
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = planks
	body.add_child(visual)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	_collision(body, shape, Vector3.ZERO)


## Workshop start flag: the marker, an arrow the way it starts, and its name and run-in speed.
func _start_flag(spawns: Array, i: int) -> void:
	var s: Dictionary = spawns[i]
	var p: Vector3 = s["point"]
	_marker(_markers, p)
	var h: Vector3 = s.get("heading", Vector3.FORWARD)
	h.y = 0.0
	if h.length_squared() > 1e-4:
		h = h.normalized()
		var tip := p + h * 2.2
		tip.y = terrain.get_height(tip.x, tip.z) + 0.15
		_beam(_markers, p + Vector3.UP * 0.15, tip, 0.12, _flag)
		var side := h.cross(Vector3.UP) * 0.45
		_beam(_markers, tip, tip - h * 0.6 + side, 0.1, _flag)
		_beam(_markers, tip, tip - h * 0.6 - side, 0.1, _flag)
	var tag := Label3D.new()
	var kmh := float(s.get("speed", 0.0))
	tag.text = "%s · %s" % [BuildMode.start_name(spawns, i), "%.0f km/h" % kmh if kmh >= 1.0 else "standing"]
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.fixed_size = true
	tag.pixel_size = 0.0008
	tag.font_size = 26
	tag.outline_size = 10
	tag.modulate = Color(1, 1, 1, 0.92)
	tag.visibility_range_end = 220.0      # far flags keep their marker, not a label
	tag.no_depth_test = true
	tag.position = p + Vector3.UP * 1.65
	_markers.add_child(tag)


## A saved trail's sign at its top (name and difficulty: green circle, blue square, black diamond,
## two black diamonds) and, for a timed trail, a finish post at the bottom. Scenery: no collision.
func _trail_sign(rec: Dictionary) -> void:
	var line: PackedVector3Array = rec.get("line", PackedVector3Array())
	if line.size() < 2 or bool(rec.get("built_in", false)):      # (Ten Stitches has its own gate and signs)
		return
	var w := float(rec.get("settings", {}).get("width", 4.0))
	var a := line[0]
	var dir := Vector3(line[1].x - a.x, 0.0, line[1].z - a.z).normalized()
	if dir.length_squared() < 0.5:
		return
	var right := dir.cross(Vector3.UP).normalized()
	var p := a + right * (w * 0.5 + 1.6) - dir * 1.0
	p.y = terrain.get_height(p.x, p.z)
	var root := Node3D.new()
	root.transform = Transform3D(Basis.looking_at(dir, Vector3.UP), p)    # the board faces riders coming up to it
	_objects.add_child(root)
	for x: float in [-0.55, 0.55]:
		var post := U.box(Vector3(0.1, 2.2, 0.1), _support)
		post.position = Vector3(x, 1.1, 0.0)
		root.add_child(post)
	var board := U.box(Vector3(1.5, 0.95, 0.06), _pale)
	board.position = Vector3(0.0, 1.75, 0.0)
	root.add_child(board)
	var diff := clampi(int(rec.get("diff", 0)), 0, 3)
	var sym := StandardMaterial3D.new()
	sym.albedo_color = TrailRecords.DIFF_COLORS[diff]
	var shapes: Array = []
	match diff:
		0:
			var disc := CylinderMesh.new()
			disc.top_radius = 0.22
			disc.bottom_radius = 0.22
			disc.height = 0.02
			var m := MeshInstance3D.new()
			m.mesh = disc
			m.rotation = Vector3(PI * 0.5, 0.0, 0.0)
			shapes.append(m)
		1:
			shapes.append(U.box(Vector3(0.38, 0.38, 0.02), sym))
		_:
			for k in (1 if diff == 2 else 2):
				var d := U.box(Vector3(0.3, 0.3, 0.02), sym)
				d.rotation = Vector3(0.0, 0.0, PI * 0.25)
				d.position.x = 0.0 if diff == 2 else (-0.24 + 0.48 * k)
				shapes.append(d)
	for m: MeshInstance3D in shapes:
		m.material_override = sym
		m.position += Vector3(0.0, 2.0, 0.04)
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(m)
	var label := Label3D.new()
	label.text = str(rec.get("name", "Trail"))
	label.font_size = 40
	label.pixel_size = 0.004
	label.outline_size = 0
	label.modulate = Color("#2a2119")
	label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	label.position = Vector3(0.0, 1.76, 0.04)
	label.width = 340.0
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.visibility_range_end = 90.0
	root.add_child(label)
	if bool(rec.get("timed", true)):
		var e := line[line.size() - 1]
		var ed := Vector3(e.x - line[line.size() - 2].x, 0.0, e.z - line[line.size() - 2].z).normalized()
		var er := ed.cross(Vector3.UP).normalized()
		var f := e + er * (w * 0.5 + 1.2)
		f.y = terrain.get_height(f.x, f.z)
		var fin := Node3D.new()
		fin.transform = Transform3D(Basis.looking_at(ed, Vector3.UP), f)
		_objects.add_child(fin)
		var post := U.box(Vector3(0.1, 2.0, 0.1), _support)
		post.position = Vector3(0.0, 1.0, 0.0)
		fin.add_child(post)
		var chk := StandardMaterial3D.new()
		chk.albedo_color = Color("#1b1d22")
		var flag := U.box(Vector3(0.7, 0.4, 0.03), chk)
		flag.position = Vector3(-0.38, 1.75, 0.0)
		fin.add_child(flag)
		var fl := Label3D.new()
		fl.text = "FINISH"
		fl.font_size = 48
		fl.pixel_size = 0.004
		fl.modulate = Color.WHITE
		fl.position = Vector3(-0.38, 1.75, 0.02)
		fl.visibility_range_end = 70.0
		fin.add_child(fl)


## Rock garden (style 0: rocks scattered across the line) or root section (style 1: roots lying
## across it), from a seed so it comes out the same every time. Solid: ridden over.
func _garden(item: Dictionary) -> void:
	var pts: PackedVector3Array = item.get("points", PackedVector3Array())
	if pts.size() < 2:
		return
	var line := Lines.spline(pts, 0.5)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(item.get("seed", 1))
	var width := float(item.get("width", 4.0))
	var size := float(item.get("size", 1.0))
	var density := float(item.get("density", 1.0))
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	_objects.add_child(body)
	var length := 0.0
	for k in range(1, line.size()):
		length += line[k - 1].distance_to(line[k])
	if int(item.get("style", 0)) == 0:
		body.set_meta("surface", "rock")
		var n := clampi(roundi(length * 1.1 * density), 1, 300)
		for i in n:
			var at := _along(line, rng.randf() * length)
			var p: Vector3 = at[0] + (at[1] as Vector3) * rng.randf_range(-0.5, 0.5) * width
			_rock(body, p, size * rng.randf_range(0.2, 0.55), rng)
	else:
		body.set_meta("surface", "wood")
		var s := rng.randf_range(0.4, 1.0)
		while s < length:
			var at := _along(line, s)
			var side: Vector3 = (at[1] as Vector3).rotated(Vector3.UP, deg_to_rad(rng.randf_range(-28.0, 28.0)))
			var half := width * 0.5 + rng.randf_range(0.3, 1.2)
			var c: Vector3 = at[0] + (at[1] as Vector3) * rng.randf_range(-0.4, 0.4)
			_root(body, c - side * half, c + side * half, size * rng.randf_range(0.07, 0.12))
			s += rng.randf_range(1.0, 2.4) / density


## [point, sideways] at `s` metres along a line.
static func _along(line: PackedVector3Array, s: float) -> Array:
	for k in range(1, line.size()):
		var d := line[k - 1].distance_to(line[k])
		if s <= d or k == line.size() - 1:
			var p := line[k - 1].lerp(line[k], clampf(s / maxf(d, 0.001), 0.0, 1.0))
			var f := Vector3(line[k].x - line[k - 1].x, 0.0, line[k].z - line[k - 1].z).normalized()
			return [p, Vector3(-f.z, 0.0, f.x)]
		s -= d
	return [line[0], Vector3.RIGHT]


## A half-buried rock: a lumpy low shape, collided as a sphere sunk into the ground.
func _rock(body: StaticBody3D, p: Vector3, r: float, rng: RandomNumberGenerator) -> void:
	p.y = terrain.get_height(p.x, p.z)
	var mesh := SphereMesh.new()
	mesh.radius = r
	mesh.height = r * 1.3
	mesh.radial_segments = 7
	mesh.rings = 4
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = _stone
	m.rotation = Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, rng.randf_range(-0.3, 0.3))
	m.scale = Vector3(rng.randf_range(0.8, 1.3), 1.0, rng.randf_range(0.8, 1.3))
	m.position = p + Vector3.UP * (r * 0.05)
	body.add_child(m)
	var shape := SphereShape3D.new()
	shape.radius = r * 0.85
	_collision(body, shape, p - Vector3.UP * r * 0.35)


## A root lying across the trail, its middle a little proud of the ground.
func _root(body: StaticBody3D, a: Vector3, b: Vector3, r: float) -> void:
	var steps := 4
	var prev := Vector3.INF
	for k in steps + 1:
		var p := a.lerp(b, float(k) / steps)
		p.y = terrain.get_height(p.x, p.z) + r * 0.35
		if prev != Vector3.INF:
			_beam(body, prev, p, r * 2.0, _support)
			var cap := CapsuleShape3D.new()
			cap.radius = r
			cap.height = prev.distance_to(p) + r * 2.0
			var node := CollisionShape3D.new()
			node.shape = cap
			body.add_child(node)
			U.place(node, prev, p)
		prev = p


## Naturalize: the small rocks and roots it scattered (kinds: 0 rock, 1 root).
func _scatter(item: Dictionary) -> void:
	var pts: PackedVector3Array = item.get("points", PackedVector3Array())
	var kinds: PackedByteArray = item.get("kinds", PackedByteArray())
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "rock")
	_objects.add_child(body)
	for i in pts.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(Vector2i(roundi(pts[i].x * 10.0), roundi(pts[i].z * 10.0)))
		if i < kinds.size() and kinds[i] == 1:
			var side := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU) * rng.randf_range(0.6, 1.3)
			_root(body, pts[i] - side, pts[i] + side, rng.randf_range(0.05, 0.08))
		else:
			_rock(body, pts[i], rng.randf_range(0.12, 0.3), rng)


## Teeter-totter: a plank on a pivot. It tips the way the rider's weight is (TeeterBody).
func _teeter(item: Dictionary) -> void:
	var pts: PackedVector3Array = item.get("points", PackedVector3Array())
	if pts.size() < 2:
		return
	var a := pts[0]
	var b := pts[pts.size() - 1]
	var mid := (a + b) * 0.5
	var lift := float(item.get("lift", 0.6))
	mid.y = terrain.get_height(mid.x, mid.z) + lift
	var f := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var half := f.length() * 0.5
	if half < 1.0:
		return
	f = f.normalized()
	var stand := Node3D.new()
	_objects.add_child(stand)
	var g := Vector3(mid.x, terrain.get_height(mid.x, mid.z), mid.z)
	var side := Vector3(-f.z, 0.0, f.x)
	for s: float in [-0.45, 0.45]:
		_beam(stand, g + side * s, mid + side * s - Vector3.UP * 0.08, 0.14, _support)
	var plank := TeeterBody.new()
	plank.collision_layer = 1
	plank.collision_mask = 0
	plank.set_meta("surface", "wood")
	plank.pivot = Transform3D(Basis.looking_at(f, Vector3.UP), mid)
	plank.half = half
	plank.max_tilt = atan2(lift - 0.05, half)
	plank.transform = plank.pivot.rotated_local(Vector3.RIGHT, plank.max_tilt)
	var width := float(item.get("width", 0.6))
	var board := U.box(Vector3(width, 0.1, half * 2.0), _wood)
	plank.add_child(board)
	var shape := BoxShape3D.new()
	shape.size = Vector3(width, 0.1, half * 2.0)
	_collision(plank, shape, Vector3.ZERO)
	_objects.add_child(plank)


class TeeterBody extends AnimatableBody3D:
	var pivot: Transform3D
	var half := 3.0
	var max_tilt := 0.2
	var tilt := 0.0

	func _ready() -> void:
		tilt = max_tilt
		sync_to_physics = true

	func _physics_process(delta: float) -> void:
		var scene := get_tree().current_scene
		var bike: Node3D = scene.get("bike") as Node3D if scene else null
		var goal := tilt
		if bike and is_instance_valid(bike):
			var local := pivot.affine_inverse() * bike.global_position
			# on the plank: its far end goes down once the rider is past the pivot
			if absf(local.x) < 1.2 and absf(local.z) < half + 0.3 and local.y > -0.6 and local.y < 2.0:
				goal = max_tilt if local.z > 0.0 else -max_tilt
		tilt = move_toward(tilt, goal, delta * 1.6)
		transform = pivot.rotated_local(Vector3.RIGHT, tilt)


func _marker(parent: Node3D, p: Vector3) -> void:
	_beam(parent, p, p + Vector3.UP * 1.15, 0.045, _support)
	var flag := U.box(Vector3(0.42, 0.28, 0.04), _flag)
	flag.position = p + Vector3(0.20, 1.0, 0.0)
	parent.add_child(flag)


## Workshop preview of a race gate: two posts, a bar between them and an arrow the way you ride.
func _gate_marker(g: Dictionary, colour: Color) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	var h: Vector3 = g.get("heading", Vector3.FORWARD)
	var right := h.cross(Vector3.UP).normalized()
	var half := float(g.get("width", 14.0)) * 0.5
	var ends: Array[Vector3] = []
	for side in [-1.0, 1.0]:
		var p: Vector3 = g.point + right * half * side
		p.y = terrain.get_height(p.x, p.z)
		_beam(_markers, p, p + Vector3.UP * 3.0, 0.15, mat)
		ends.append(p + Vector3.UP * 3.0)
	_beam(_markers, ends[0], ends[1], 0.15, mat)
	var tip: Vector3 = g.point + h * 3.0
	tip.y = terrain.get_height(tip.x, tip.z) + 0.3
	var tail: Vector3 = g.point
	tail.y = terrain.get_height(tail.x, tail.z) + 0.3
	_beam(_markers, tail, tip, 0.25, mat)


func _beam(parent: Node3D, a: Vector3, b: Vector3, width: float, material: Material) -> void:
	var beam := U.box(Vector3(width, a.distance_to(b), width), material)
	parent.add_child(beam)
	U.place(beam, a, b)


func _collision(body: StaticBody3D, shape: Shape3D, at: Vector3) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.position = at
	body.add_child(node)
