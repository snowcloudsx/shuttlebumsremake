extends Node3D
## Persistent rideable structures and scenery authored by the in-game editor.

const Lines := preload("res://scripts/editor_lines.gd")
const PROP_NAMES := ["Boulder", "Pine", "Log", "Trail marker"]
const WOOD_STYLES := ["Deck", "Ladder", "Wall ride"]
var terrain: Terrain
var _objects: Node3D
var _markers: Node3D
var _wood := U.mat(Color("#ab7950"))
var _support := U.mat(Color("#5b422d"))
var _stone := U.mat(Color("#747870"))
var _green := U.mat(Color("#315d49"))
var _flag := U.mat(Color("#51dbc1"))


func _ready() -> void:
	WeatherGround.register(_stone)        # placed boulders get wet and take snow too
	_objects = Node3D.new()
	_markers = Node3D.new()
	add_child(_objects)
	add_child(_markers)
	_markers.hide()
	rebuild()


func show_spawns(show_markers: bool) -> void:
	_markers.visible = show_markers


func rebuild() -> void:
	for group in [_objects, _markers]:
		for child in group.get_children():
			group.remove_child(child)
			child.queue_free()
	var objects: Array = terrain.editor_data.get("objects", [])
	for i in objects.size():
		var item: Dictionary = objects[i]
		var before := _objects.get_child_count()
		match item.get("kind", ""):
			"prop":
				_prop(item)
			"wood":
				_wood_path(item)
			"dirt":
				_objects.add_child(DirtShapes.from_item(terrain, item))
			"bankfence":
				_objects.add_child(BankWall.fence_node(item["points"]))
		_tag(_objects, before, "objects:%d" % i)
	var spawns: Array = terrain.editor_data.get("spawns", [])
	for i in spawns.size():
		var before := _markers.get_child_count()
		_start_flag(spawns, i)
		_tag(_markers, before, "spawns:%d" % i)
	var race: Dictionary = terrain.editor_data.get("race", {})
	if race.has("start"):
		var before := _markers.get_child_count()
		_gate_marker(race.start, Color("#f08a3c"))
		_tag(_markers, before, "start:0")
	var cps: Array = race.get("checkpoints", [])
	for i in cps.size():
		var before := _markers.get_child_count()
		_gate_marker(cps[i], Color(1, 1, 1))
		_tag(_markers, before, "checkpoint:%d" % i)
	if race.has("finish"):
		var before := _markers.get_child_count()
		_gate_marker(race.finish, Color(0.1, 0.1, 0.12))
		_tag(_markers, before, "finish:0")


## Marks the nodes added to `group` since `from` as one Workshop item ("<key>:<index>", the
## Delete tool's names), so nodes_for() can find them for the outline.
func _tag(group: Node3D, from: int, tag: String) -> void:
	for k in range(from, group.get_child_count()):
		group.get_child(k).set_meta("item", tag)


## The drawn parts (GeometryInstance3D) of one Workshop item: key is "objects", "spawns",
## "start", "finish" or "checkpoint".
func nodes_for(key: String, index: int) -> Array:
	var tag := "%s:%d" % [key, index]
	var out: Array = []
	for group: Node3D in [_objects, _markers]:
		for child in group.get_children():
			if child.get_meta("item", "") == tag:
				_geometry(child, out)
	return out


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
		var taper := minf(1.0, minf(i, line.size() - 1 - i) / 5.0)
		var local_bank := bank + (point_banks[i] if i < point_banks.size() else 0.0)
		right = right.rotated(heading, deg_to_rad(clampf(local_bank, -65.0, 65.0)) * taper)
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
