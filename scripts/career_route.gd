class_name CareerRoute
extends CanvasLayer
## The way to go in career mode: a small marker on screen, ahead of you along the road, the woods
## road or the Pit's climb-out, with how far is left. CareerWorld says where to (goal, "" = none).

const AHEAD := 38.0                # m along the way the marker is ahead of you

var main: Node
var goal := ""                     # a CareerMap.PLACES id, "stepdown", "point" (that spot), or ""
var point := Vector3.ZERO
var _pts := PackedVector3Array()   # street (north end) -> gate -> woods road -> the Pit -> rim -> Unit Nine
var _len := PackedFloat32Array()
var _climb := PackedVector3Array() # the bowl's floor -> its top
var _dot: Panel
var _dist: Label
var _root: Control
var _a := 0.0


func _init(m: Node) -> void:
	main = m
	name = "CareerRoute"
	layer = 5


func _ready() -> void:
	var road := CareerMap.line(CareerMap.ROAD)
	var g := Vector2(CareerMap.WOODS[0][0], CareerMap.WOODS[0][1])
	for p in road:
		_pts.append(p)
		if Vector2(p.x, p.z).distance_to(g) < 1.5:
			break
	_pts.append_array(CareerMap.line(CareerMap.WOODS))
	_pts.append_array(CareerMap.line(CareerLand.rim()))
	_climb = CareerMap.line(CareerLand.CLIMB)
	var s := 0.0
	for k in _pts.size():
		if k > 0:
			s += Vector2(_pts[k].x - _pts[k - 1].x, _pts[k].z - _pts[k - 1].z).length()
		_len.append(s)
	_root = Control.new()
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_root)
	_dot = Panel.new()
	_dot.size = Vector2(13, 13)
	_dot.pivot_offset = Vector2(6.5, 6.5)
	_dot.rotation = PI / 4
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#d4743c")
	sb.border_color = Color(0.05, 0.045, 0.04, 0.85)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(2)
	_dot.add_theme_stylebox_override("panel", sb)
	_root.add_child(_dot)
	_dist = UiStyle.shadow(UiStyle.label("", 16))
	_dist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_dist)


## Index of the route's point nearest p, and how far off it p is.
static func _near(pts: PackedVector3Array, p: Vector3) -> Array:
	var best := 0
	var bd := INF
	for k in range(0, pts.size(), 2):
		var d := Vector2(pts[k].x - p.x, pts[k].z - p.z).length_squared()
		if d < bd:
			bd = d
			best = k
	return [best, sqrt(bd)]


## [the point to show, metres left] for somebody at p going to `goal`.
func ahead(p: Vector3) -> Array:
	var to := Vector3.ZERO
	if goal == "point":
		return [point, Vector2(p.x - point.x, p.z - point.z).length()]
	if goal == "stepdown":
		var a := CareerPit.at(float(CareerPit.jump("pit_stepdown")["foot"]) - 1.0)
		to = Vector3(a.x, 0, a.y)
		if CareerPit._outside(p.x, p.z) <= 0.0:              # (in the Pit you can see it)
			return [to, Vector2(p.x - to.x, p.z - to.z).length()]
		to = Vector3(CareerPit.X, 0, CareerPit.Z0)
	else:
		var pl: Array = CareerMap.PLACES[goal]
		to = Vector3(pl[0], 0, pl[1])
	var left := Vector2(p.x - to.x, p.z - to.z).length()
	# down in the bowl: out by the climb first
	var deep := CareerPit._outside(p.x, p.z) <= 0.0 and p.y < Terrain.career_floor + float(CareerPit.layout()["top"]) - 3.0
	if deep and goal != "stepdown":
		var c := _near(_climb, p)
		var k: int = c[0]
		if float(c[1]) > 9.0:
			k = 0                                  # (not on it: to its foot, not up the wall under it)
		else:
			k = mini(k + 24, _climb.size() - 1)
		return [_climb[k], left + (_climb.size() - k) * 0.6]
	if left < 14.0:
		return [to, left]
	var i: int = _near(_pts, p)[0]
	var j: int = _near(_pts, to)[0]
	var way := 1 if j > i else -1
	var k := i
	while k != j and absf(_len[k] - _len[i]) < AHEAD:
		k += way
	var at := _pts[k] if k != j else to
	return [at, absf(_len[j] - _len[i]) + Vector2(p.x - _pts[i].x, p.z - _pts[i].z).length()]


func _process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var world: CareerWorld = main.career_world
	var show_it: bool = goal != "" and cam != null and main.hud.visible and not main.hud.is_menu_open() and not main.hud.is_main_menu_open() \
		and not main.replay.active and not world.busy()
	if not show_it:
		_a = 0.0
		_root.modulate.a = 0.0
		return
	var me := world.where()
	var got := ahead(me)
	var at: Vector3 = got[0]
	if goal != "point":
		at.y = main.terrain.get_height(at.x, at.z) + 1.9
	var left := float(got[1])
	var vs := _root.size
	var q := cam.unproject_position(at)
	var behind := cam.is_position_behind(at)
	if behind or q.x < 60.0 or q.x > vs.x - 60.0 or q.y < 90.0 or q.y > vs.y - 200.0:
		# off screen: to the side it's on
		var l := cam.global_transform.affine_inverse() * at
		if behind:
			q = Vector2(60.0 if l.x < 0.0 else vs.x - 60.0, vs.y * 0.5)
		q = Vector2(clampf(q.x, 60.0, vs.x - 60.0), clampf(q.y, 90.0, vs.y - 200.0))
	_a = move_toward(_a, (smoothstep(1.2, 2.4, left) if goal == "point" else smoothstep(5.0, 11.0, left)) * 0.92, dt * 2.0)
	_root.modulate.a = _a
	_dot.position = q - Vector2(6.5, 6.5)
	_dist.text = "%d m" % (roundi(left / 5.0) * 5) if left > 20.0 else ""
	_dist.position = q + Vector2(-_dist.size.x * 0.5, 14)
