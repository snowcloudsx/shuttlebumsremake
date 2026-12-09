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
	for item: Dictionary in terrain.editor_data.get("objects", []):
		match item.get("kind", ""):
			"prop":
				_prop(item)
			"wood":
				_wood_path(item)
			"dirt":
				_objects.add_child(DirtShapes.from_item(terrain, item))
	for spawn: Dictionary in terrain.editor_data.get("spawns", []):
		_marker(_markers, spawn["point"])
	var race: Dictionary = terrain.editor_data.get("race", {})
	if race.has("start"):
		_gate_marker(race.start, Color("#f08a3c"))
	for c: Dictionary in race.get("checkpoints", []):
		_gate_marker(c, Color(1, 1, 1))
	if race.has("finish"):
		_gate_marker(race.finish, Color(0.1, 0.1, 0.12))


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
			var shape := SphereShape3D.new()
			shape.radius = size * 0.7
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
			_collision(body, shape, mesh.position)
		1:
			var trunk := CylinderShape3D.new()
			trunk.radius = 0.16 * size
			trunk.height = size * 3.0
			_collision(body, trunk, Vector3.UP * trunk.height * 0.5)
			_beam(body, Vector3.ZERO, Vector3.UP * (size * 3.2), trunk.radius * 2.0, _support)
			for i in 3:
				var cone := CylinderMesh.new()
				cone.top_radius = 0
				cone.bottom_radius = size * (0.83 - i * 0.14)
				cone.height = size * 1.55
				cone.radial_segments = 7
				var canopy := MeshInstance3D.new()
				canopy.mesh = cone
				canopy.material_override = _green
				canopy.position.y = size * (1.7 + i * 0.55)
				body.add_child(canopy)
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
