extends Node3D
## Workshop "Trace test rides": the line a test ride took, drawn on the map.
##
## While tracing is on, every test-ride attempt draws its own line behind the bike (white,
## the live attempt). Press Keep line (K / D-pad left) on the attempt you like and you're back
## in the Workshop with that line laid out: a ribbon on the ground, orange where you were in
## the air, with a dot at each take-off and landing. The kept line stays (in the Workshop and
## on later test rides, to compare against) until you keep another or clear it.

const STEP := 0.05                      # s between recorded points
const KEPT_W := 0.6
const LIVE_W := 0.28
const GROUND := Color("#4fd6c4")
const AIR := Color("#f08a3c")
const LIVE := Color(1, 1, 1, 0.45)

var terrain: Terrain
var kept := PackedVector3Array()
var kept_air := PackedByteArray()
var kept_info := ""
var _live := PackedVector3Array()
var _live_air := PackedByteArray()
var _speed_max := 0.0
var _airs := 0
var _t := 0.0
var _lift := 0.45
var _mesh_kept := ImmediateMesh.new()
var _mesh_live := ImmediateMesh.new()
var _kept_node: MeshInstance3D
var _live_node: MeshInstance3D
var _live_dirty := 0


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.render_priority = 1
	for mesh: ImmediateMesh in [_mesh_kept, _mesh_live]:
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.material_override = mat
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(node)
		if mesh == _mesh_kept:
			_kept_node = node
		else:
			_live_node = node


## A new attempt (a test-ride start or restart).
func begin_attempt() -> void:
	_live.clear()
	_live_air.clear()
	_speed_max = 0.0
	_airs = 0
	_t = 0.0
	_mesh_live.clear_surfaces()


## Called every physics tick of a traced test ride.
func record(bike: Bike, delta: float) -> void:
	if bike.is_crashed:
		return
	_t += delta
	if _t < STEP and not _live.is_empty():
		return
	_t = 0.0
	var p := bike.global_position
	var g := terrain.get_height(p.x, p.z)
	var on_ground: bool = bike.grounded[0] or bike.grounded[1]
	if on_ground:
		_lift = lerpf(_lift, clampf(p.y - g, 0.2, 1.2), 0.3)
		p.y = g
	else:
		p.y = maxf(p.y - _lift, g)
	var air := 0 if on_ground else 1
	if air == 1 and (_live_air.is_empty() or _live_air[-1] == 0):
		_airs += 1
	_live.append(p)
	_live_air.append(air)
	_speed_max = maxf(_speed_max, bike.speed * 3.6)
	_live_dirty += 1
	if _live_dirty >= 3:
		_live_dirty = 0
		_draw(_mesh_live, _live, _live_air, LIVE_W, true)


func attempt_points() -> int:
	return _live.size()


## Keeps the current attempt as the traced line. Returns false if there's nothing to keep.
func keep() -> bool:
	if _live.size() < 4:
		return false
	kept = _live.duplicate()
	kept_air = _live_air.duplicate()
	var length := 0.0
	for i in range(1, kept.size()):
		length += Vector2(kept[i].x - kept[i - 1].x, kept[i].z - kept[i - 1].z).length()
	kept_info = "%.0f m · %d jump%s · top %.0f km/h" % [length, _airs, "" if _airs == 1 else "s", _speed_max]
	_draw(_mesh_kept, kept, kept_air, KEPT_W, false)
	_mesh_live.clear_surfaces()
	return true


func clear_kept() -> void:
	kept.clear()
	kept_air.clear()
	kept_info = ""
	_mesh_kept.clear_surfaces()


func has_kept() -> bool:
	return kept.size() > 1


## Ground ribbons follow the ground again after an edit (call after reshaping the map).
func refresh() -> void:
	if has_kept():
		for i in kept.size():
			if kept_air[i] == 0:
				kept[i].y = terrain.get_height(kept[i].x, kept[i].z)
		_draw(_mesh_kept, kept, kept_air, KEPT_W, false)


func show_kept(on: bool) -> void:
	_kept_node.visible = on


func show_live(on: bool) -> void:
	_live_node.visible = on
	if not on:
		_mesh_live.clear_surfaces()


## A flat ribbon along the points (lifted off the ground a little), coloured by ground / air.
func _draw(mesh: ImmediateMesh, pts: PackedVector3Array, air: PackedByteArray, width: float, live: bool) -> void:
	mesh.clear_surfaces()
	if pts.size() < 2:
		return
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, pts.size()):
		var a := pts[i - 1] + Vector3.UP * 0.12
		var b := pts[i] + Vector3.UP * 0.12
		var d := b - a
		d.y = 0.0
		if d.length_squared() < 1e-6:
			continue
		var side := d.normalized().cross(Vector3.UP) * width * 0.5
		var c := LIVE if live else (AIR if air[i] == 1 or air[i - 1] == 1 else GROUND)
		for v: Vector3 in [a - side, a + side, b + side, a - side, b + side, b - side]:
			mesh.surface_set_color(c)
			mesh.surface_add_vertex(v)
	# take-off / landing dots on the kept line
	if not live:
		for i in range(1, pts.size()):
			if air[i] != air[i - 1]:
				_dot(mesh, pts[i] + Vector3.UP * 0.14, 0.45, AIR.lightened(0.3))
	mesh.surface_end()


func _dot(mesh: ImmediateMesh, c: Vector3, r: float, color: Color) -> void:
	for k in 8:
		var a0 := TAU * k / 8.0
		var a1 := TAU * (k + 1) / 8.0
		for v: Vector3 in [c, c + Vector3(cos(a0), 0, sin(a0)) * r, c + Vector3(cos(a1), 0, sin(a1)) * r]:
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(v)
