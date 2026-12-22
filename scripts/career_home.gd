class_name CareerHome
extends Node3D
## Inside your house on Main Street (career mode): the front door opens when you walk up to it, at any
## time. A kitchen with a woodstove at the front, your room at the back with the bed that ends a day.
## The outside is CareerTown's; this is the rooms, the door, the lamps. Local space:
## CareerMap.lot("home"), the front toward -z.

const HX := 4.85                   # the rooms' half width
const HZ := 5.35                   # and half depth
const Y := 0.56                    # the floor
const TOP := 3.12                  # the ceiling
const DOOR_X := -3.3
const DOOR := [-3.8, -2.8]         # its hole in the front wall
const DOOR_H := 2.1
const MID := 1.2                   # the wall between the kitchen and your room (its front)
const WAY := [1.55, 2.6]           # the opening in it
const ROOM_X := -0.35              # your room's left wall
const BED := Vector3(4.2, Y, 3.55)

var world: CareerWorld
var _door: Node3D
var _open := 0.0
var _lock: CollisionShape3D
var _lamps: Array[OmniLight3D] = []
var _shades: StandardMaterial3D
var _panes: StandardMaterial3D
var _box: Node3D                   # the wheel you ordered, left at the front door
var _creak: AudioStreamPlayer3D
var _was := 0.0


static func create(w: CareerWorld) -> CareerHome:
	var h := CareerHome.new()
	h.name = "CareerHome"
	h.world = w
	h.transform = CareerMap.lot("home")
	h._build()
	return h


func inside(p: Vector3) -> bool:
	var l := transform.affine_inverse() * p
	return absf(l.x) < HX and absf(l.z) < HZ and l.y > 0.0 and l.y < TOP


## Where to go for something in here, from p: through the doors in between.
func way_to(thing: String, p: Vector3) -> Vector3:
	var l := transform.affine_inverse() * p
	if not inside(p):
		return transform * Vector3(DOOR_X, Y + 1.5, -5.0)
	if thing == "bed":
		if l.z < MID - 0.2:
			return transform * Vector3((WAY[0] + WAY[1]) * 0.5, Y + 1.5, MID + 0.6)
		return transform * (BED + Vector3(-0.5, 1.2, 0))
	return transform * Vector3(DOOR_X, Y + 1.5, -3.5)


# ------------------------------------------------------------------ building it

func _build() -> void:
	_rooms()
	_kitchen()
	_bedroom()
	_lights()
	_make_door()
	_make_box()


func _rooms() -> void:
	var k := CareerKit.new()
	var wall := Color("#c9bea2")
	var yours := Color("#8f9ea0")
	var trim := Color("#ddd6c4")
	k.box("in_wood", Color("#8a6a4a"), Vector3(-HX, Y - 0.14, -HZ - 0.1), Vector3(HX, Y, HZ), true, "t")
	k.box("in_paint", Color("#d8d3c4"), Vector3(-HX, TOP, -HZ), Vector3(HX, TOP + 0.1, HZ), true, "d")
	# the front wall round the door (its outside is the house's own), the sides, the back
	for r: Array in [[-HX, DOOR[0], Y, TOP], [DOOR[1], HX, Y, TOP], [DOOR[0], DOOR[1], Y + DOOR_H, TOP]]:
		k.box("in_paint", wall, Vector3(r[0], r[2], -HZ - 0.02), Vector3(r[1], r[3], -HZ), false, "b")
	k.box("in_paint", wall, Vector3(HX, Y, -HZ), Vector3(HX + 0.02, TOP, MID), false, "l")
	k.box("in_paint", yours, Vector3(HX, Y, MID), Vector3(HX + 0.02, TOP, HZ), false, "l")
	k.box("in_paint", wall, Vector3(-HX - 0.02, Y, -HZ), Vector3(-HX, TOP, MID), false, "r")
	k.box("in_paint", yours, Vector3(ROOM_X, Y, HZ), Vector3(HX, TOP, HZ + 0.02), false, "f")
	# the wall across the middle, with the opening to your room; past it the shut half of the house
	k.wall("in_paint", wall, -HX, HX, Y, TOP, MID, MID + 0.12, [[WAY[0], WAY[1], Y, Y + 2.05]], "in_paint", yours)
	k.box("in_paint", yours, Vector3(ROOM_X - 0.12, Y, MID + 0.12), Vector3(ROOM_X, TOP, HZ), true, "r")
	for x: float in [WAY[0] - 0.09, WAY[1]]:
		k.box("in_paint", trim, Vector3(x, Y, MID - 0.03), Vector3(x + 0.09, Y + 2.14, MID + 0.15))
	k.box("in_paint", trim, Vector3(WAY[0], Y + 2.05, MID - 0.03), Vector3(WAY[1], Y + 2.14, MID + 0.15))
	# the door to upstairs, shut
	k.box("in_oak", Color("#755a3e"), Vector3(-3.0, Y, MID - 0.04), Vector3(-2.15, Y + 2.03, MID), false, "flrt")
	k.bar("in_paint", Color("#a08a52"), Vector3(-2.25, Y + 0.98, MID - 0.08), Vector3(0.05, 0.05, 0.07))
	for x: float in [-3.09, -2.15]:
		k.box("in_paint", trim, Vector3(x, Y, MID - 0.05), Vector3(x + 0.09, Y + 2.12, MID))
	k.box("in_paint", trim, Vector3(-3.09, Y + 2.03, MID - 0.05), Vector3(-2.06, Y + 2.12, MID))
	# baseboards
	for r: Array in [[Vector3(-HX, Y, MID - 0.02), Vector3(-3.09, Y + 0.11, MID)], [Vector3(-2.06, Y, MID - 0.02), Vector3(WAY[0] - 0.09, Y + 0.11, MID)],
			[Vector3(-HX, Y, -HZ), Vector3(-HX + 0.02, Y + 0.11, MID)], [Vector3(ROOM_X, Y, HZ - 0.02), Vector3(HX, Y + 0.11, HZ)],
			[Vector3(ROOM_X, Y, MID + 0.12), Vector3(ROOM_X + 0.02, Y + 0.11, HZ)]]:
		k.box("in_paint", trim, r[0], r[1])
	# the windows' insides: frames and curtains (the panes: _pane)
	for x: float in [0.3, 2.7]:
		_window(k, Vector3(x, 1.30, -HZ), 0.0, 0.95, 1.45, Color("#a8483a"))
	for z: float in [-3.7, 0.0]:
		_window(k, Vector3(HX, 1.35, z), -PI / 2, 0.85, 1.35, Color("#a8483a"))
		_window(k, Vector3(-HX, 1.35, z), PI / 2, 0.85, 1.35, Color("#a8483a"))
	_window(k, Vector3(HX, 1.35, 3.7), -PI / 2, 0.85, 1.35, Color("#3d4a5e"))
	_window(k, Vector3(2.4, 1.35, HZ), PI, 0.85, 1.35, Color("#3d4a5e"))
	k.finish(self, "Rooms", Transform3D.IDENTITY, 45.0)
	# the house's own walls, solid all round but for the door
	var b := StaticBody3D.new()
	b.collision_layer = 1
	add_child(b)
	for r: Array in [[Vector3(-5.0, 0.5, -5.5), Vector3(DOOR[0], 5.3, -HZ)], [Vector3(DOOR[1], 0.5, -5.5), Vector3(5.0, 5.3, -HZ)],
			[Vector3(DOOR[0], Y + DOOR_H, -5.5), Vector3(DOOR[1], 5.3, -HZ)], [Vector3(-5.0, 0.5, -5.5), Vector3(-HX, 5.3, 5.5)],
			[Vector3(HX, 0.5, -5.5), Vector3(5.0, 5.3, 5.5)], [Vector3(-5.0, 0.5, HZ), Vector3(5.0, 5.3, 5.5)]]:
		var cs := CollisionShape3D.new()
		var s := BoxShape3D.new()
		s.size = ((r[1] as Vector3) - (r[0] as Vector3)).abs()
		cs.shape = s
		cs.position = ((r[0] as Vector3) + (r[1] as Vector3)) * 0.5
		b.add_child(cs)


## A window seen from inside: `at` its sill's middle on the wall, `yaw` turning the room's side to +z.
func _window(k: CareerKit, at: Vector3, yaw: float, w: float, h: float, cloth: Color) -> void:
	var was := k.xf
	k.xf = Transform3D(Basis(Vector3.UP, yaw), at)
	var c := Color("#ddd6c4")
	for x: float in [-w * 0.5 - 0.08, w * 0.5]:
		k.box("in_paint", c, Vector3(x, -0.08, 0), Vector3(x + 0.08, h + 0.08, 0.04))
	k.box("in_paint", c, Vector3(-w * 0.5, h, 0), Vector3(w * 0.5, h + 0.08, 0.04))
	k.box("in_paint", c, Vector3(-w * 0.5 - 0.14, -0.08, 0), Vector3(w * 0.5 + 0.14, -0.02, 0.10))
	k.box("in_paint", c, Vector3(-0.015, 0, 0.012), Vector3(0.015, h, 0.03))
	k.box("in_paint", c, Vector3(-w * 0.5, h * 0.5 - 0.02, 0.012), Vector3(w * 0.5, h * 0.5 + 0.02, 0.032))
	k.rod("in_paint", Color("#3a3632"), Vector3(-w * 0.5 - 0.22, h + 0.14, 0.08), Vector3(w * 0.5 + 0.22, h + 0.14, 0.08), 0.012, 8)
	for s: float in [-1.0, 1.0]:
		for i in 5:                               # each curtain in folds, drawn back
			var x: float = s * (w * 0.5 + 0.17 - i * 0.055)
			k.rod("in_paint", cloth.darkened(0.12 * (i % 2)), Vector3(x, -0.16, 0.075), Vector3(x, h + 0.13, 0.08), 0.034, 7, 0.026)
	k.xf = was
	if _panes == null:
		_panes = StandardMaterial3D.new()
		_panes.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var m := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(w, h)
	m.mesh = q
	m.material_override = _panes
	m.transform = Transform3D(Basis(Vector3.UP, yaw), at) * Transform3D(Basis(), Vector3(0, h * 0.5, 0.008))
	m.visibility_range_end = 40.0
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(m)


func _kitchen() -> void:
	var k := CareerKit.new()
	var wood := Color("#7f6243")
	var green := Color("#6f8272")
	var steel := Color("#9aa0a1")
	var iron := Color("#25272a")
	# ---- the counter down the right-hand wall, the sink under the window, the stove, the fridge
	k.box("in_wood", green, Vector3(HX - 0.60, Y, -HZ + 0.02), Vector3(HX, Y + 0.88, -2.35), true, "flbr")
	k.box("in_oak", Color("#a5835a"), Vector3(HX - 0.64, Y + 0.88, -HZ + 0.02), Vector3(HX, Y + 0.92, -2.33), true)
	for i in 5:
		var z := -HZ + 0.10 + i * 0.58
		k.box("in_wood", green.lightened(0.08), Vector3(HX - 0.625, Y + 0.10, z), Vector3(HX - 0.60, Y + 0.80, z + 0.52), false, "lftbd")
		k.bar("in_paint", steel, Vector3(HX - 0.64, Y + 0.66, z + 0.45), Vector3(0.02, 0.12, 0.02))
	k.box("in_paint", Color("#d9dbd6"), Vector3(HX - 0.54, Y + 0.921, -4.05), Vector3(HX - 0.12, Y + 0.935, -3.35))
	k.box("in_paint", Color("#8f9492"), Vector3(HX - 0.50, Y + 0.936, -4.01), Vector3(HX - 0.16, Y + 0.938, -3.39), false, "t")
	k.rod("in_paint", steel, Vector3(HX - 0.10, Y + 0.92, -3.7), Vector3(HX - 0.10, Y + 1.18, -3.7), 0.014, 8)
	k.rod("in_paint", steel, Vector3(HX - 0.10, Y + 1.18, -3.7), Vector3(HX - 0.30, Y + 1.14, -3.7), 0.012, 8)
	k.box("in_paint", Color("#e4e2da"), Vector3(HX - 0.64, Y, -2.31), Vector3(HX, Y + 0.92, -1.62), true)
	k.box("in_paint", Color("#e4e2da"), Vector3(HX - 0.08, Y + 0.92, -2.31), Vector3(HX, Y + 1.12, -1.62))
	k.box("in_paint", iron, Vector3(HX - 0.648, Y + 0.22, -2.22), Vector3(HX - 0.64, Y + 0.62, -1.71), false, "l")
	k.rod("in_paint", steel, Vector3(HX - 0.67, Y + 0.72, -2.22), Vector3(HX - 0.67, Y + 0.72, -1.71), 0.012, 8)
	for p: Array in [[0.46, -2.14], [0.46, -1.80], [0.20, -2.14], [0.20, -1.80]]:
		k.ring("in_paint", iron, Vector3(HX - p[0], Y + 0.93, p[1]), Vector3.UP, 0.075, 0.010, 14, 4)
	k.rod("in_paint", Color("#a33a2a"), Vector3(HX - 0.20, Y + 0.93, -2.14), Vector3(HX - 0.20, Y + 1.08, -2.14), 0.085, 14, 0.07)      # the kettle
	k.box("in_paint", Color("#dfe0dc"), Vector3(HX - 0.70, Y, -1.50), Vector3(HX, Y + 1.70, -0.80), true)
	k.box("in_paint", Color("#c9cbc7"), Vector3(HX - 0.706, Y + 1.14, -1.50), Vector3(HX - 0.70, Y + 1.155, -0.80), false, "l")
	for y: float in [0.85, 1.30]:
		k.rod("in_paint", steel, Vector3(HX - 0.725, Y + y, -1.44), Vector3(HX - 0.725, Y + y + 0.22, -1.44), 0.012, 8)
	for r: Array in [[1.36, -1.30, "#e8d9a0"], [1.22, -1.10, "#a9c0c9"], [0.96, -1.02, "#d8cfc0"]]:       # what's stuck on it
		k.box("in_paint", Color(str(r[2])), Vector3(HX - 0.709, Y + r[0], r[1]), Vector3(HX - 0.706, Y + r[0] + 0.13, r[1] + 0.10), false, "l")
	# cupboards over it, either side of the window
	for z: Array in [[-HZ + 0.02, -4.42], [-2.98, -2.35]]:
		k.box("in_wood", green, Vector3(HX - 0.34, Y + 1.42, z[0]), Vector3(HX, Y + 2.15, z[1]), true)
		k.box("in_wood", green.lightened(0.08), Vector3(HX - 0.36, Y + 1.46, float(z[0]) + 0.04), Vector3(HX - 0.34, Y + 2.11, float(z[1]) - 0.04), false, "lftbd")
	for i in 4:                                  # mugs, a jar, a loaf
		k.rod("in_paint", [Color("#b5482d"), Color("#dcd6c6"), Color("#4d6a78"), Color("#dcd6c6")][i], Vector3(HX - 0.18 - 0.05 * (i % 2), Y + 0.92, -3.05 + i * 0.12), Vector3(HX - 0.18 - 0.05 * (i % 2), Y + 1.01, -3.05 + i * 0.12), 0.04, 12)
	k.bar("in_paint", Color("#b98a50"), Vector3(HX - 0.36, Y + 0.98, -4.6), Vector3(0.13, 0.11, 0.27), Basis(Vector3.UP, 0.3))
	# ---- the table and three chairs
	var t := Vector3(1.55, Y, -2.95)
	k.box("in_oak", Color("#94704a"), t + Vector3(-0.70, 0.71, -0.45), t + Vector3(0.70, 0.75, 0.45))
	for x: float in [-0.62, 0.62]:
		for z: float in [-0.37, 0.37]:
			k.rod("in_oak", Color("#80603f"), t + Vector3(x, 0, z), t + Vector3(x, 0.71, z), 0.030, 8, 0.036)
	k.block(t + Vector3(-0.70, 0, -0.45), t + Vector3(0.70, 0.75, 0.45))
	_chair(k, t + Vector3(-0.98, 0, 0.05), -PI / 2 + 0.12)
	_chair(k, t + Vector3(0.30, 0, 0.74), PI + 0.08)
	_chair(k, t + Vector3(0.20, 0, -0.80), -0.1)
	k.rod("in_paint", Color("#dcd6c6"), t + Vector3(0.28, 0.75, 0.16), t + Vector3(0.28, 0.77, 0.16), 0.12, 18)
	k.rod("in_paint", Color("#4d6a78"), t + Vector3(-0.30, 0.75, -0.10), t + Vector3(-0.30, 0.84, -0.10), 0.04, 12)
	for i in 3:                                  # the mail
		k.bar("in_paint", [Color("#ded9cc"), Color("#c9d2d6"), Color("#e6e0c9")][i], t + Vector3(-0.05 + i * 0.03, 0.754 + i * 0.004, -0.22 + i * 0.02), Vector3(0.23, 0.003, 0.11), Basis(Vector3.UP, 0.3 - i * 0.22))
	# ---- the woodstove on its bricks, the pipe up through the ceiling, wood beside it
	var s := Vector3(-4.05, Y, -1.75)
	k.box("in_stone", Color("#7c5145"), s + Vector3(-0.72, 0, -0.65), s + Vector3(0.62, 0.05, 0.65), true)
	k.box("in_paint", iron, s + Vector3(-0.34, 0.26, -0.33), s + Vector3(0.28, 0.80, 0.33), true)
	k.box("in_paint", iron.lightened(0.04), s + Vector3(-0.38, 0.80, -0.37), s + Vector3(0.33, 0.84, 0.37))
	for x: float in [-0.28, 0.22]:
		for z: float in [-0.27, 0.27]:
			k.rod("in_paint", iron, s + Vector3(x, 0.04, z), s + Vector3(x, 0.27, z), 0.028, 8)
	k.box("in_paint", iron.lightened(0.07), s + Vector3(0.28, 0.34, -0.22), s + Vector3(0.305, 0.72, 0.22))
	k.rod("in_paint", steel, s + Vector3(0.33, 0.50, 0.15), s + Vector3(0.33, 0.58, 0.15), 0.013, 8)
	k.rod("in_paint", iron, s + Vector3(-0.12, 0.84, 0), Vector3(s.x - 0.12, TOP, s.z), 0.075, 14)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	for y in 4:
		for n in 5 - y:
			var p := s + Vector3(-0.55, 0.13 + y * 0.135, 0.86 + n * 0.15 + y * 0.075)
			k.rod("in_oak", Color("#a5855c").lerp(Color("#6d5a47"), rng.randf()), p + Vector3(-0.2, 0, 0), p + Vector3(0.2, 0, 0), 0.066, 7)
	k.block(s + Vector3(-0.78, 0, 0.76), s + Vector3(-0.32, 0.6, 1.6))
	# ---- an armchair by it, a rag rug
	var a := Vector3(-1.85, Y, -0.35)
	var was := k.xf
	k.xf = Transform3D(Basis(Vector3.UP, 1.15), a)
	var cloth := Color("#6c4a3a")
	k.box("in_paint", cloth, Vector3(-0.42, 0.12, -0.38), Vector3(0.42, 0.42, 0.38), true)
	k.box("in_paint", cloth.lightened(0.05), Vector3(-0.29, 0.42, -0.36), Vector3(0.29, 0.52, 0.24))
	k.bar("in_paint", cloth, Vector3(0, 0.66, 0.36), Vector3(0.84, 0.86, 0.19), Basis(Vector3.RIGHT, 0.16))
	for x: float in [-0.37, 0.37]:
		k.box("in_paint", cloth.darkened(0.06), Vector3(x - 0.08, 0.30, -0.38), Vector3(x + 0.08, 0.64, 0.36))
	k.block(Vector3(-0.42, 0.4, 0.25), Vector3(0.42, 1.0, 0.45))
	k.xf = was
	for i in 7:
		k.ring("in_paint", [Color("#8c3f33"), Color("#c3b591"), Color("#46586a"), Color("#7e7a5c")][i % 4], Vector3(-2.5, Y + 0.004, -1.95), Vector3.UP, 0.10 + i * 0.105, 0.055, 26, 4)
	# ---- by the door: hooks and coats, boots on a tray, the mat
	k.box("in_oak", wood, Vector3(-HX, Y + 1.62, -5.15), Vector3(-HX + 0.03, Y + 1.74, -4.45))
	for i in 3:
		var z := -5.02 + i * 0.22
		var c: Color = [Color("#51603f"), Color("#93402f"), Color("#31404f")][i]
		k.rod("in_paint", steel, Vector3(-HX + 0.03, Y + 1.68, z), Vector3(-HX + 0.11, Y + 1.70, z), 0.008, 6)
		k.rod("in_paint", c, Vector3(-HX + 0.12, Y + 0.86 + 0.08 * (i % 2), z), Vector3(-HX + 0.09, Y + 1.64, z), 0.115, 10, 0.05)
		k.rod("in_paint", c.darkened(0.08), Vector3(-HX + 0.15, Y + 0.98, z + 0.10), Vector3(-HX + 0.09, Y + 1.56, z + 0.05), 0.045, 8, 0.04)
	k.box("in_paint", iron, Vector3(-HX + 0.02, Y, -4.36), Vector3(-HX + 0.40, Y + 0.02, -4.02 + 0.30))
	for i in 2:
		var z := -4.24 + i * 0.30
		for d: float in [0.0, 0.11]:
			k.rod("in_paint", [Color("#5c4128"), Color("#2f3a33")][i], Vector3(-HX + 0.12, Y + 0.02, z + d), Vector3(-HX + 0.12, Y + 0.27, z + d), 0.048, 10, 0.055)
			k.bar("in_paint", [Color("#5c4128"), Color("#2f3a33")][i], Vector3(-HX + 0.21, Y + 0.06, z + d), Vector3(0.24, 0.08, 0.088))
	k.box("in_paint", Color("#3a322a"), Vector3(DOOR[0] + 0.05, Y, -HZ + 0.12), Vector3(DOOR[1] - 0.05, Y + 0.015, -HZ + 0.75), false, "tflrb")
	k.finish(self, "Kitchen", Transform3D.IDENTITY, 40.0)


static func _chair(k: CareerKit, at: Vector3, yaw: float) -> void:
	var was := k.xf
	var c := Color("#7a5a3a")
	k.xf = Transform3D(Basis(Vector3.UP, yaw), at)       # (its back at +z)
	k.box("in_oak", c, Vector3(-0.21, 0.43, -0.20), Vector3(0.21, 0.465, 0.21))
	for x: float in [-0.18, 0.18]:
		k.rod("in_oak", c, Vector3(x, 0, -0.17), Vector3(x, 0.43, -0.17), 0.018, 7)
		k.rod("in_oak", c, Vector3(x, 0, 0.18), Vector3(x, 0.92, 0.22), 0.018, 7)
	for y: float in [0.62, 0.76, 0.88]:
		k.bar("in_oak", c, Vector3(0, y, 0.207), Vector3(0.36, 0.055, 0.016))
	k.block(Vector3(-0.21, 0, -0.20), Vector3(0.21, 0.9, 0.22))
	k.xf = was


func _bedroom() -> void:
	var k := CareerKit.new()
	var pine := Color("#a98457")
	var iron := Color("#232527")
	# ---- the bed in the corner, not made
	var x0 := HX - 1.08
	k.box("in_oak", pine, Vector3(x0, Y + 0.16, 2.35), Vector3(HX - 0.04, Y + 0.34, 4.55), true)
	k.box("in_oak", pine, Vector3(x0, Y, 4.55), Vector3(HX - 0.04, Y + 0.92, 4.61), true)
	k.box("in_oak", pine, Vector3(x0, Y, 2.29), Vector3(HX - 0.04, Y + 0.52, 2.35), true)
	k.box("in_paint", Color("#d9d6cc"), Vector3(x0 + 0.03, Y + 0.34, 2.38), Vector3(HX - 0.07, Y + 0.52, 4.53), true)
	k.bar("in_paint", Color("#e8e5db"), Vector3(HX - 0.56, Y + 0.58, 4.25), Vector3(0.62, 0.13, 0.40), Basis(Vector3.UP, 0.09))
	for i in 9:                                  # the quilt, pushed back
		var z := 2.45 + i * 0.155
		k.box("in_paint", [Color("#3f5570"), Color("#8a4436"), Color("#b9a67a")][i % 3], Vector3(x0 - 0.02, Y + 0.30 + 0.004 * (i % 2), z), Vector3(HX - 0.05, Y + 0.555 + 0.012 * sin(i * 1.9), z + 0.16))
	# ---- the desk by the back window: a laptop, a lamp, wrenches, a chair
	var d := Vector3(1.40, Y, HZ - 0.32)
	k.box("in_oak", pine.darkened(0.1), d + Vector3(-0.85, 0.70, -0.30), d + Vector3(0.62, 0.74, 0.30))
	for x: float in [-0.80, 0.57]:
		k.box("in_oak", pine.darkened(0.2), d + Vector3(x - 0.03, 0, -0.28), d + Vector3(x + 0.03, 0.70, 0.28))
	k.block(d + Vector3(-0.85, 0, -0.30), d + Vector3(0.62, 0.74, 0.30))
	k.box("in_paint", Color("#83888b"), d + Vector3(-0.38, 0.74, -0.14), d + Vector3(-0.04, 0.755, 0.10))
	k.bar("in_paint", Color("#2c3034"), d + Vector3(-0.21, 0.865, 0.135), Vector3(0.34, 0.22, 0.010), Basis(Vector3.RIGHT, 0.28))
	k.rod("in_paint", iron, d + Vector3(0.44, 0.74, 0.12), d + Vector3(0.44, 0.76, 0.12), 0.07, 14)
	k.rod("in_paint", iron, d + Vector3(0.44, 0.76, 0.12), d + Vector3(0.36, 1.10, 0.10), 0.009, 7)
	for i in 3:
		k.bar("in_paint", Color("#8b9092"), d + Vector3(0.12 + i * 0.05, 0.745, -0.12), Vector3(0.016, 0.008, 0.15 + i * 0.02), Basis(Vector3.UP, 0.2 * i))
	_chair(k, Vector3(1.20, Y, 4.35), 0.25 + PI)
	# ---- a shelf of things over the bed's foot, posters with no words on them
	k.box("in_oak", pine.darkened(0.1), Vector3(3.0, Y + 1.60, MID + 0.12), Vector3(4.5, Y + 1.63, MID + 0.36))
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var x := 3.06
	while x < 4.0:
		var w := rng.randf_range(0.025, 0.05)
		k.box("in_paint", [Color("#7a3328"), Color("#38505e"), Color("#b19a55"), Color("#3e4a3c"), Color("#cfc6ae")][rng.randi() % 5], Vector3(x, Y + 1.63, MID + 0.14), Vector3(x + w, Y + 1.63 + rng.randf_range(0.17, 0.25), MID + 0.31))
		x += w + 0.003
	k.ring("in_paint", iron, Vector3(4.27, Y + 1.76, MID + 0.24), Vector3(0, 0.2, 1), 0.10, 0.014, 20, 5)
	var px := ROOM_X + 0.012
	for r: Array in [[2.05, 1.05, 0.60, 0.84, "#b8653a", "#26343a"], [3.05, 1.18, 0.46, 0.62, "#4d6a78", "#d8cba6"]]:
		k.box("in_paint", Color(str(r[4])), Vector3(ROOM_X, Y + r[1], r[0]), Vector3(px, Y + r[1] + r[3], float(r[0]) + float(r[2])), false, "rtdfb")
		var c := Vector3(px + 0.002, Y + float(r[1]), float(r[0]))          # a hill, a sun
		k.tri("in_paint", Color(str(r[5])), c + Vector3(0, 0, r[2]), c, c + Vector3(0, float(r[3]) * 0.55, float(r[2]) * 0.62))
		k.rod("in_paint", Color("#e2c58a"), c + Vector3(-0.001, float(r[3]) * 0.72, float(r[2]) * 0.3), c + Vector3(0.001, float(r[3]) * 0.72, float(r[2]) * 0.3), 0.06, 18)
	# ---- bald tyres in the corner, a wheel with no tyre leaning on them, clothes where they fell
	for i in 4:
		k.ring("in_paint", Color("#1c1d1f"), Vector3(ROOM_X + 0.42, Y + 0.035 + i * 0.062, HZ - 0.42), Vector3.UP, 0.335, 0.031, 26, 7)
	k.block(Vector3(ROOM_X + 0.06, Y, HZ - 0.78), Vector3(ROOM_X + 0.78, Y + 0.28, HZ - 0.06))
	var wheel := Vector3(ROOM_X + 0.14, Y + 0.31, 4.05)
	k.ring("in_paint", Color("#8b9092"), wheel, Vector3(1, 0.18, 0), 0.292, 0.013, 32, 6)
	CareerShop._spokes(k, wheel, Vector3(1, 0.18, 0), 0.285, Color("#aab0b1"))
	k.bar("in_paint", Color("#44546a"), Vector3(2.55, Y + 0.03, 3.55), Vector3(0.52, 0.05, 0.36), Basis(Vector3.UP, 0.5))
	k.bar("in_paint", Color("#c9c3b4"), Vector3(2.75, Y + 0.05, 3.72), Vector3(0.34, 0.05, 0.30), Basis(Vector3.UP, -0.4))
	k.finish(self, "Bedroom", Transform3D.IDENTITY, 40.0)


func _lights() -> void:
	_shades = StandardMaterial3D.new()
	_shades.albedo_color = Color("#e9dcc0")
	_shades.emission_enabled = true
	_shades.emission = Color("#ffdba6")
	for p: Array in [[Vector3(1.2, TOP - 0.42, -2.8), 6.4, 1.15], [Vector3(-2.7, TOP - 0.20, -2.6), 5.0, 0.75], [Vector3(2.1, TOP - 0.18, 3.4), 5.2, 0.95]]:
		var m := MeshInstance3D.new()
		var s := SphereMesh.new()
		s.radius = 0.15
		s.height = 0.20
		m.mesh = s
		m.material_override = _shades
		m.position = p[0]
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = 40.0
		add_child(m)
		var l := OmniLight3D.new()
		l.position = p[0] - Vector3(0, 0.22, 0)
		l.omni_range = p[1]
		l.omni_attenuation = 1.1
		l.light_color = Color("#ffd9a4")
		l.light_energy = p[2]
		l.light_specular = 0.25
		l.distance_fade_enabled = true
		l.distance_fade_begin = 25.0
		l.distance_fade_length = 10.0
		add_child(l)
		_lamps.append(l)


func _make_door() -> void:
	_door = Node3D.new()
	_door.position = Vector3(DOOR[0] + 0.01, Y, -HZ - 0.09)
	add_child(_door)
	var w: float = DOOR[1] - DOOR[0] - 0.02
	var k := CareerKit.new()
	var col := Color("#2c4a46")
	k.box("in_paint", col, Vector3(0, 0.01, -0.022), Vector3(w, DOOR_H - 0.01, 0.022))
	for s: float in [-1.0, 1.0]:
		for r: Array in [[0.12, 0.45, 0.16, 0.92], [0.53, w - 0.12, 0.16, 0.92]]:
			k.bar("in_paint", col.lightened(0.07), Vector3((r[0] + r[1]) * 0.5, (r[2] + r[3]) * 0.5, s * 0.025), Vector3(r[1] - r[0], r[3] - r[2], 0.008))
		k.bar("in_paint", Color("#20282c"), Vector3(w * 0.5, 1.48, s * 0.024), Vector3(w - 0.26, 0.74, 0.006))
		k.rod("in_paint", Color("#a08a52"), Vector3(w - 0.07, 1.0, 0.022 * s), Vector3(w - 0.07, 1.0, 0.075 * s), 0.026, 10)
	k.finish(_door, "Leaf", Transform3D.IDENTITY, 90.0)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	_lock = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(DOOR[1] - DOOR[0], DOOR_H, 0.08)
	_lock.shape = bs
	_lock.position = Vector3(DOOR_X, Y + DOOR_H * 0.5, -HZ - 0.09)
	body.add_child(_lock)
	_creak = AudioStreamPlayer3D.new()
	_creak.stream = _latch()
	_creak.position = Vector3(DOOR_X, Y + 1.0, -HZ)
	_creak.unit_size = 4.0
	_creak.volume_db = -8.0
	_creak.max_distance = 30.0
	add_child(_creak)
	world.add_use({"at": transform * (BED + Vector3(-0.7, 0.9, -0.1)), "label": "Go to bed", "use": "bed", "near": 1.7,
		"when": func() -> bool: return world.waits_what() == "bed"})


## The latch, and the wood of it shutting.
static func _latch() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var lp := 0.0
	for i in 9600:
		var t := i / 32000.0
		lp = lerpf(lp, rng.randf_range(-1.0, 1.0), 0.12)
		var v := sin(TAU * 1450.0 * t) * exp(-t * 130.0) * 0.4
		if t > 0.07:
			v += lp * 1.6 * exp(-(t - 0.07) * 42.0) + sin(TAU * 96.0 * (t - 0.07)) * 0.5 * exp(-(t - 0.07) * 36.0)
		f.append(v * 0.7)
	return CareerWorld._wav(f)


## "Delivered: Rear wheel, complete. Left at the front door.": it's there, flat box against the wall.
func _make_box() -> void:
	_box = Node3D.new()
	_box.transform = Transform3D(Basis(Vector3.RIGHT, 0.16), Vector3(-1.9, 0.52, -5.78))
	add_child(_box)
	var k := CareerKit.new()
	k.box("in_paint", Color("#a98458"), Vector3(-0.36, 0, -0.09), Vector3(0.36, 0.72, 0.09))
	k.box("in_paint", Color("#c9b083"), Vector3(-0.365, 0.33, -0.093), Vector3(0.365, 0.39, 0.093))
	k.box("in_paint", Color("#e4e1d8"), Vector3(-0.28, 0.48, -0.094), Vector3(-0.08, 0.62, -0.09), false, "f")
	k.finish(_box, "Box", Transform3D.IDENTITY, 60.0)
	_box.visible = false


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	var p := world.where()
	var d := p.distance_to(global_position)
	if d > 70.0:
		return
	var l := transform.affine_inverse() * p
	var at_door := world.foot.active and Vector2(l.x - DOOR_X, l.z + HZ + 0.1).length() < 1.7 and l.y > -0.3
	_open = move_toward(_open, 1.0 if at_door else 0.0, dt * 2.4)
	_door.rotation.y = -1.65 * smoothstep(0.0, 1.0, _open)          # (in, against the wall)
	_lock.disabled = _open > 0.25
	if _open > 0.0 and _was == 0.0 or _open == 0.0 and _was > 0.0:
		_creak.pitch_scale = randf_range(0.95, 1.05)
		_creak.play()
	_was = _open
	var dusk: bool = world._sky_now() == CareerWorld.SKIES["dusk"]
	var on := dusk or inside(p)
	for o in _lamps:
		o.visible = on and d < 40.0
	_shades.emission_energy_multiplier = 1.5 if on else 0.05
	_panes.albedo_color = Color("#1a2333") if dusk else Color("#c3ced6")
	_box.visible = bool(Career.flag("wheel_delivered", false))
	if inside(p) and world.foot.active and l.z > -HZ + 0.7 and world.waits_what() == "home_door":
		world._raise("used", {"thing": "home_door"})
