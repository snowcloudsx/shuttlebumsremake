class_name CareerShop
extends Node3D
## Evan's bike shop on Main Street (career/chapter1_slash_pile.md, beat 2): a real room you walk into
## off the sidewalk. The bell over the door is an old brake caliper on a bungee; the truing stand is
## on the bench at the back, under an old bike cleaner than anything else in here with one purple bar
## end; the prices are on a whiteboard behind the counter. Local space: CareerMap.lot("shop"), the
## front toward -z.

const W := 6.42                    # half the width
const FRONT := -6.5
const BACK := 2.9                  # the room's back wall (the rest of the building is his)
const HIGH := 3.7
const DOOR := [2.5, 3.95]          # its hole in the front wall
const DOOR_H := 2.3
const GLASS := [-5.3, 1.5]         # the shop window's
const BENCH_Z := 2.2
const STAND := Vector3(2.3, 0.93, BENCH_Z)          # the truing stand on the bench
const BOARD := Vector3(-3.5, 2.12, BACK - 0.05)     # the whiteboard's middle
const PURPLE := Color("#6b2fa0")
const EVAN := {"stand": [Vector3(2.3, 0, 1.56), PI], "counter": [Vector3(-3.4, 0, 1.04), 0.0], "bench": [Vector3(2.3, 0, 1.56), PI]}

var world: CareerWorld
var _door: Node3D
var _door_open := 0.0
var _lock: CollisionShape3D
var _bell: Node3D
var _swing := Vector2.ZERO         # the bell's: angle, speed
var _swing_v := Vector2.ZERO
var _ring: AudioStreamPlayer3D
var _wheel: Node3D
var _shovel: Node3D
var _near: Node3D                  # what's only drawn close by
var _lights: Array[OmniLight3D] = []
var _tubes: StandardMaterial3D
var _sign: Label3D
var _was_in := false
var caller: Node3D                 # somebody else coming or going (Nora): the door and its bell know them too
var _caller_in := false
var slid := false                  # Evan has taken the shovel up, or it's on the counter
var _t := 0.0
var _hooked: Career
var bag: Node3D                    # the feed store bag on the counter (chapter 2, Monday)
var repair: CareerRepair           # the repair stand, when there's something in it to fix
var _writing: Node3D               # what's on the whiteboard now
var _wrote := []
var _lol: Array[Label3D] = []       # somebody else's handwriting, a letter at a time
var _smear: ShaderMaterial
var _old_bike: Node3D
var _drawer: Node3D
var _drawer_end: Node3D            # the bar end, once it's in there
var _new_wheel: Node3D             # the wheel he's building for you, while he builds it


static func create(w: CareerWorld) -> CareerShop:
	var s := CareerShop.new()
	s.name = "CareerShop"
	s.world = w
	s.transform = CareerMap.lot("shop")
	s._build()
	return s


## Where he stands (world) for one of the story's evan_at words.
func evan_spot(id: String) -> Transform3D:
	var e: Array = EVAN[id]
	return transform * Transform3D(Basis(Vector3.UP, e[1]), e[0])


func inside(p: Vector3) -> bool:
	var l := transform.affine_inverse() * p
	return absf(l.x) < W and l.z > FRONT + 0.15 and l.z < BACK and l.y > -0.8 and l.y < 3.5


## From chapter 2 on he's always open: there's work here any time you want it, and your own bike to see to.
func is_open() -> bool:
	return evan_at() in ["stand", "counter", "bench"] or not Career.running() or Career.instance.chapter > 1


## Where he is: where the story has him, and from chapter 2 on behind his counter when it doesn't say.
## ("away": it does say. He's nowhere.)
static func evan_at() -> String:
	var at := str(Career.flag("evan_at", ""))
	if at == "" and Career.running() and Career.instance.chapter > 1:
		return "counter"
	return "" if at == "away" else at


# ------------------------------------------------------------------ building it

func _build() -> void:
	_shell()
	_room()
	_things()
	_board()
	_lamps()
	_make_drawer()
	_make_bag()
	_make_door()
	_make_bell()


func _ready() -> void:
	repair = CareerRepair.new(self)
	add_child(repair)


## Once the career's there (it comes after the map).
func _hook() -> void:
	_hooked = Career.instance
	_hooked.world_changed.connect(_read_flags)
	_read_flags()
	repair.sync()


## Clapboard, painted a green that's nearly given up, with a flat front taller than the roof.
func _shell() -> void:
	var k := CareerKit.new()
	var col := Color("#5f7466")
	var trim := Color("#d3c9b0")
	var x := W + 0.06
	k.wall("clap_old", col, -x, x, 0.0, HIGH + 0.2, FRONT, FRONT + 0.22,
		[[GLASS[0], GLASS[1], 0.72, 3.0], [DOOR[0], DOOR[1], 0.0, DOOR_H]], "in_paint", Color("#b9b49c"))
	k.box("clap_old", col, Vector3(-x, HIGH + 0.2, FRONT), Vector3(x, 7.4, FRONT + 0.22), true)
	k.box("stone", Color("#6f6b65"), Vector3(-x, -0.8, FRONT + 0.02), Vector3(x, 0.0, 6.5), true, "fblr")
	for s: float in [-1.0, 1.0]:
		var a := minf(s * x, s * W)
		k.box("clap_old", col, Vector3(a, 0, FRONT + 0.22), Vector3(maxf(s * x, s * W), 6.6, 6.5), true, "rt" if s > 0.0 else "lt")
	k.box("clap_old", col, Vector3(-x, 0, 6.4), Vector3(x, 6.6, 6.5), true, "b")
	k.box("stone", Color("#45443f"), Vector3(-x, 6.5, FRONT + 0.2), Vector3(x, 6.6, 6.5), false, "t")
	# the sign board, the cornice, frames round the glass and the door
	k.box("paint", Color("#2d3a35"), Vector3(-x + 0.3, 3.35, FRONT - 0.10), Vector3(x - 0.3, 4.15, FRONT), false, "flrtd")
	k.box("paint", trim, Vector3(-x - 0.03, 7.2, FRONT - 0.34), Vector3(x + 0.03, 7.45, FRONT + 0.4))
	k.box("paint", trim.darkened(0.12), Vector3(-x, 6.9, FRONT - 0.13), Vector3(x, 7.2, FRONT), false, "flrd")
	for b in 9:
		var cx := lerpf(-x + 0.35, x - 0.35, b / 8.0)
		k.box("paint", trim.darkened(0.05), Vector3(cx - 0.06, 6.92, FRONT - 0.29), Vector3(cx + 0.06, 7.2, FRONT - 0.1), false, "flrd")
	for r: Array in [[GLASS[0], GLASS[1], 0.72, 3.0], [DOOR[0], DOOR[1], 0.0, DOOR_H]]:
		k.box("paint", trim, Vector3(r[0] - 0.12, r[2], FRONT - 0.05), Vector3(r[0], r[3] + 0.12, FRONT + 0.24))
		k.box("paint", trim, Vector3(r[1], r[2], FRONT - 0.05), Vector3(r[1] + 0.12, r[3] + 0.12, FRONT + 0.24))
		k.box("paint", trim, Vector3(r[0], r[3], FRONT - 0.05), Vector3(r[1], r[3] + 0.12, FRONT + 0.24))
	k.box("paint", trim, Vector3(GLASS[0] - 0.2, 0.62, FRONT - 0.12), Vector3(GLASS[1] + 0.2, 0.72, FRONT + 0.3))
	for b in [1, 2]:
		var cx := lerpf(GLASS[0], GLASS[1], b / 3.0)
		k.box("paint", trim, Vector3(cx - 0.035, 0.72, FRONT + 0.05), Vector3(cx + 0.035, 3.0, FRONT + 0.13), false, "fblr")
	k.block(Vector3(GLASS[0], 0.72, FRONT + 0.06), Vector3(GLASS[1], 3.0, FRONT + 0.12))
	for i in 4:                                            # his windows upstairs
		k.window(-4.6 + i * 3.05, 4.85, 1.0, 1.65, FRONT, i == 2, trim, Vector2i(1, 2))
	for s: int in [1, 3]:
		k.xf = Transform3D(Basis(Vector3.UP, -PI / 2 if s == 1 else PI / 2), Vector3(x if s == 1 else -x, 0, 0))
		for i in 3:
			k.window(-3.6 + i * 3.6, 4.3, 0.95, 1.5, 0.0, false, trim, Vector2i(1, 2))
	k.xf = Transform3D.IDENTITY
	k.chimney(-3.0, 4.0, 6.3, 7.9)
	# out front: a rack with nobody's bike in it, a bucket of sand
	for i in 7:
		var rx := -4.6 + i * 0.32
		k.rod("in_paint", Color("#5a6164"), Vector3(rx, 0, FRONT - 0.95), Vector3(rx, 0.62, FRONT - 0.75), 0.013, 6)
		k.rod("in_paint", Color("#5a6164"), Vector3(rx, 0.62, FRONT - 0.75), Vector3(rx, 0, FRONT - 0.5), 0.013, 6)
	for z: float in [-0.95, -0.5]:
		k.rod("in_paint", Color("#5a6164"), Vector3(-4.75, 0.02, FRONT + z), Vector3(-2.5, 0.02, FRONT + z), 0.018, 6)
	k.rod("tin", Color("#8d9496"), Vector3(4.55, 0, FRONT - 0.4), Vector3(4.55, 0.36, FRONT - 0.4), 0.14, 12, 0.17)
	var root := k.finish(self, "Shell")
	CareerTown.sign_text(root, "BICYCLE REPAIR", Vector3(0, 3.75, FRONT - 0.115), 0.5, Color("#ddd3b8"))
	# the glass itself, thin and see-through
	var g := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(GLASS[1] - GLASS[0], 2.28, 0.01)
	g.mesh = bm
	g.material_override = _glass()
	g.position = Vector3((GLASS[0] + GLASS[1]) * 0.5, 1.86, FRONT + 0.09)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(g)


static func _glass() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.55, 0.62, 0.62, 0.14)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.metallic_specular = 0.7
	return m


## Floorboards, plaster with a dark wainscot, the ceiling.
func _room() -> void:
	var k := CareerKit.new()
	var wall := Color("#b9b49c")
	var low := Color("#5d6a5c")
	k.box("in_wood", Color("#7d6146"), Vector3(-W, -0.2, FRONT + 0.05), Vector3(W, 0.0, BACK), true, "t")
	k.box("in_paint", Color("#c9c4b2"), Vector3(-W, HIGH, FRONT + 0.2), Vector3(W, HIGH + 0.1, BACK), true, "d")
	# (each wall faces in: a box's outside, seen from the room)
	for s: float in [-1.0, 1.0]:
		var f := "l" if s > 0.0 else "r"
		k.box("in_paint", wall, Vector3(minf(s * W, s * (W + 0.02)), 1.1, FRONT + 0.2), Vector3(maxf(s * W, s * (W + 0.02)), HIGH, BACK), false, f)
		k.box("in_wood", low, Vector3(minf(s * W, s * (W - 0.03)), 0.0, FRONT + 0.2), Vector3(maxf(s * W, s * (W - 0.03)), 1.1, BACK), false, f + "t")
	k.box("in_paint", wall, Vector3(-W, 1.1, BACK), Vector3(W, HIGH, BACK + 0.12), true, "f")
	k.box("in_wood", low, Vector3(-W, 0.0, BACK - 0.03), Vector3(W, 1.1, BACK + 0.12), true, "ft")
	# the door to the back, shut
	k.box("in_oak", Color("#6b553f"), Vector3(-0.95, 0, BACK - 0.08), Vector3(0.05, 2.15, BACK - 0.03), false, "flrt")
	k.bar("in_paint", Color("#a08a52"), Vector3(-0.08, 1.02, BACK - 0.12), Vector3(0.05, 0.05, 0.08))
	for bx: float in [-1.05, 0.05]:
		k.box("in_paint", Color("#8b8672"), Vector3(bx, 0, BACK - 0.1), Vector3(bx + 0.1, 2.25, BACK - 0.03), false, "flrt")
	k.box("in_paint", Color("#8b8672"), Vector3(-1.05, 2.15, BACK - 0.1), Vector3(0.15, 2.27, BACK - 0.03), false, "flrtd")
	# the mat inside the door, muddy
	k.box("in_paint", Color("#2d2621"), Vector3(DOOR[0] - 0.1, 0.0, FRONT + 0.45), Vector3(DOOR[1] + 0.1, 0.018, FRONT + 1.4), false, "tflrb")
	k.finish(self, "Room", Transform3D.IDENTITY, 70.0)


## Everything he's got in here.
func _things() -> void:
	var k := CareerKit.new()
	var oak := Color("#8a6844")
	var steel := Color("#8b9092")
	var black := Color("#1c1d1f")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	# ---- the bench along the back wall, its drawers, the vise
	k.box("in_oak", oak, Vector3(0.35, 0.85, BENCH_Z - 0.38), Vector3(W - 0.05, 0.93, BACK - 0.03), true)
	k.box("in_oak", oak.darkened(0.35), Vector3(0.45, 0.0, BENCH_Z - 0.22), Vector3(W - 0.08, 0.85, BACK - 0.03), true, "flr")
	for i in 5:
		for j in 3:
			var x := 0.6 + i * 1.12
			if i == 1 and j == 2:                         # (this one opens: _make_drawer)
				continue
			k.box("in_oak", oak.darkened(0.18), Vector3(x, 0.10 + j * 0.25, BENCH_Z - 0.245), Vector3(x + 1.0, 0.32 + j * 0.25, BENCH_Z - 0.22), false, "flrt")
			k.bar("in_paint", steel, Vector3(x + 0.5, 0.21 + j * 0.25, BENCH_Z - 0.262), Vector3(0.14, 0.02, 0.02))
	k.box("in_paint", Color("#39505c"), Vector3(5.55, 0.93, BENCH_Z - 0.36), Vector3(5.85, 1.12, BENCH_Z - 0.05), true)
	k.box("in_paint", Color("#39505c"), Vector3(5.5, 1.12, BENCH_Z - 0.44), Vector3(5.9, 1.22, BENCH_Z - 0.3))
	k.rod("in_paint", steel, Vector3(5.7, 1.05, BENCH_Z - 0.6), Vector3(5.7, 1.05, BENCH_Z - 0.3), 0.018)
	k.rod("in_paint", steel, Vector3(5.56, 1.05, BENCH_Z - 0.58), Vector3(5.84, 1.05, BENCH_Z - 0.58), 0.01)
	for i in 14:                                           # what's lying on it
		var p := Vector3(rng.randf_range(0.6, 5.3), 0.945, rng.randf_range(BENCH_Z - 0.28, BENCH_Z + 0.5))
		if absf(p.x - STAND.x) < 0.75:
			continue
		if i % 3 == 0:
			k.ring("in_paint", steel.darkened(rng.randf() * 0.5), p, Vector3.UP, rng.randf_range(0.04, 0.10), 0.007, 14, 4)
		else:
			k.bar("in_paint", [steel, black, Color("#8f2f22"), Color("#375a7a")][i % 4], p, Vector3(rng.randf_range(0.03, 0.05), 0.022, rng.randf_range(0.12, 0.24)), Basis(Vector3.UP, rng.randf() * 3.0))
	k.rod("in_paint", Color("#b5482d"), Vector3(1.25, 0.93, 2.6), Vector3(1.25, 1.05, 2.6), 0.045, 12)      # a mug
	# ---- the truing stand (the wheel in it turns: _wheel)
	var s := STAND
	k.box("in_paint", Color("#2a3c63"), s + Vector3(-0.17, 0, -0.10), s + Vector3(0.17, 0.035, 0.12))
	for a: float in [-1.0, 1.0]:
		k.rod("in_paint", Color("#2a3c63"), s + Vector3(0.0, 0.02, a * 0.075), s + Vector3(0.0, 0.40, a * 0.075), 0.017, 8)
	k.rod("in_paint", steel, s + Vector3(0.0, 0.04, 0.0), s + Vector3(-0.17, 0.08, 0.0), 0.012, 6)
	# ---- the pegboard over the bench's right end, a tool on every hook
	k.box("in_paint", Color("#94794f"), Vector3(4.35, 1.35, BACK - 0.05), Vector3(6.3, 2.75, BACK - 0.03), false, "flrtd")
	for r in 3:
		for c in 8:
			var p := Vector3(4.5 + c * 0.235, 2.66 - r * 0.45, BACK - 0.065)
			var l := rng.randf_range(0.14, 0.32)
			k.rod("in_paint", [steel, black, Color("#9c3a26"), Color("#c0a13a"), Color("#33566e")][(r * 3 + c) % 5], p, p - Vector3(0, l * 0.55, 0), 0.013, 6)
			k.rod("in_paint", steel, p - Vector3(0, l * 0.5, 0), p - Vector3(0, l, 0), 0.007, 6)
			if (r + c) % 3 == 0:
				k.ring("in_paint", steel, p - Vector3(0, l + 0.02, 0), Vector3.FORWARD, 0.024, 0.006, 10, 4)
	# ---- the counter, the till, a jar of valve caps, his stool
	k.box("in_oak", oak.darkened(0.1), Vector3(-5.6, 0.0, 0.0), Vector3(-1.7, 0.98, 0.62), true, "fblr")
	k.box("in_oak", oak.lightened(0.08), Vector3(-5.7, 0.98, -0.08), Vector3(-1.6, 1.04, 0.70), true)
	for i in 5:
		k.box("in_oak", oak.darkened(0.25), Vector3(-5.45 + i * 0.75, 0.12, -0.015), Vector3(-4.85 + i * 0.75, 0.86, 0.0), false, "f")
	k.box("in_paint", Color("#4b4a45"), Vector3(-5.35, 1.04, 0.12), Vector3(-4.9, 1.24, 0.55), true)
	k.bar("in_paint", Color("#3c3b37"), Vector3(-5.12, 1.31, 0.36), Vector3(0.40, 0.18, 0.10), Basis(Vector3.RIGHT, 0.5))
	k.rod("in_paint", Color("#7f9aa0"), Vector3(-4.45, 1.04, 0.25), Vector3(-4.45, 1.20, 0.25), 0.055, 12)
	k.rod("in_paint", Color("#a33a2a"), Vector3(-4.45, 1.20, 0.25), Vector3(-4.45, 1.23, 0.25), 0.058, 12)
	k.bar("in_paint", Color("#cfc6ae"), Vector3(-1.95, 1.045, 0.36), Vector3(0.21, 0.012, 0.29), Basis(Vector3.UP, 0.25))
	k.rod("in_oak", Color("#6d4d33"), Vector3(-5.0, 0.62, 1.5), Vector3(-5.0, 0.67, 1.5), 0.18, 16)
	for a in 4:
		var d := Vector3(cos(a * PI / 2 + 0.7), 0, sin(a * PI / 2 + 0.7))
		k.rod("in_paint", steel, Vector3(-5.0, 0.62, 1.5) + d * 0.1, Vector3(-5.0, 0, 1.5) + d * 0.23, 0.012, 6)
	k.block(Vector3(-5.2, 0, 1.3), Vector3(-4.8, 0.67, 1.7))
	# ---- tyres on pegs down the right-hand wall, rims over them
	for i in 7:
		var z := FRONT + 1.3 + i * 0.88
		for j in 3:
			k.ring("in_paint", black.lightened(0.03 * ((i + j) % 3)), Vector3(-W + 0.10 + j * 0.06, 1.72, z + j * 0.05), Vector3(1, 0, 0.12), 0.335, 0.030, 26, 7)
		if i % 2 == 0:
			k.ring("in_paint", steel if i % 4 == 0 else black, Vector3(-W + 0.09, 2.72, z + 0.3), Vector3.RIGHT, 0.30, 0.013, 26, 5)
			_spokes(k, Vector3(-W + 0.09, 2.72, z + 0.3), Vector3.RIGHT, 0.295, steel)
		k.rod("in_paint", steel, Vector3(-W, 2.04, z), Vector3(-W + 0.26, 2.06, z), 0.012, 6)
	# ---- shelves of boxes on the left-hand wall
	for r in 4:
		var y := 0.55 + r * 0.62
		k.box("in_oak", oak.darkened(0.2), Vector3(W - 0.46, y - 0.03, -3.9), Vector3(W - 0.02, y, 0.9), true)
		var z := -3.8
		while z < 0.6:
			var l := rng.randf_range(0.16, 0.42)
			var h := rng.randf_range(0.12, 0.42)
			if rng.randf() < 0.85:
				k.box("in_paint", [Color("#8c7350"), Color("#a08458"), Color("#6d3a2d"), Color("#38505e"), Color("#b0a88f"), Color("#3e4a3c")][rng.randi() % 6],
					Vector3(W - rng.randf_range(0.36, 0.44), y, z), Vector3(W - 0.05, y + h, z + l), false, "flrbt")
			z += l + rng.randf_range(0.01, 0.07)
	for z: float in [-3.88, 0.84]:
		k.box("in_oak", oak.darkened(0.3), Vector3(W - 0.46, 0, z), Vector3(W - 0.40, 2.75, z + 0.05), true)
	# ---- the repair stand in the middle of the floor, a floor pump by it, rags in a bucket
	k.rod("in_paint", steel, Vector3(-0.4, 0.02, -2.6), Vector3(-0.4, 1.5, -2.6), 0.024, 10)
	for a in 3:
		var d := Vector3(cos(a * TAU / 3), 0, sin(a * TAU / 3))
		k.rod("in_paint", black, Vector3(-0.4, 0.32, -2.6), Vector3(-0.4, 0.02, -2.6) + d * 0.52, 0.016, 6)
	k.bar("in_paint", black, Vector3(-0.32, 1.5, -2.6), Vector3(0.34, 0.06, 0.06))
	k.bar("in_paint", steel.darkened(0.3), Vector3(-0.14, 1.52, -2.6), Vector3(0.045, 0.11, 0.05))
	k.bar("in_paint", steel.darkened(0.3), Vector3(-0.14, 1.44, -2.6), Vector3(0.045, 0.03, 0.05))
	k.block(Vector3(-0.5, 0, -2.7), Vector3(-0.3, 1.5, -2.5))
	k.rod("in_paint", Color("#a33a2a"), Vector3(0.35, 0.02, -2.2), Vector3(0.35, 0.55, -2.2), 0.024, 10)
	k.bar("in_paint", black, Vector3(0.35, 0.72, -2.2), Vector3(0.28, 0.03, 0.03))
	k.rod("in_paint", steel, Vector3(0.35, 0.55, -2.2), Vector3(0.35, 0.72, -2.2), 0.007, 6)
	k.rod("in_paint", Color("#3f5866"), Vector3(-1.3, 0, 1.9), Vector3(-1.3, 0.34, 1.9), 0.13, 14, 0.16)
	# ---- the display in the window: a low platform, tyres stacked on it
	k.box("in_oak", oak, Vector3(GLASS[0] + 0.1, 0.0, FRONT + 0.35), Vector3(GLASS[1] - 0.1, 0.5, FRONT + 1.35), true)
	for i in 4:
		k.ring("in_paint", black, Vector3(-4.6, 0.54 + i * 0.062, FRONT + 0.85), Vector3.UP, 0.335, 0.031, 26, 7)
	# ---- a radiator under nothing, a clock
	for i in 9:
		k.box("in_paint", Color("#b6b1a1"), Vector3(-2.6 + i * 0.075, 0.12, BACK - 0.2), Vector3(-2.55 + i * 0.075, 0.72, BACK - 0.05), false, "flrt")
	k.rod("in_paint", Color("#e6e1d2"), Vector3(-0.45, 2.75, BACK - 0.06), Vector3(-0.45, 2.75, BACK - 0.03), 0.17, 24)
	k.ring("in_paint", black, Vector3(-0.45, 2.75, BACK - 0.06), Vector3.FORWARD, 0.17, 0.014, 24, 5)
	k.bar("in_paint", black, Vector3(-0.485, 2.785, BACK - 0.066), Vector3(0.10, 0.014, 0.004), Basis(Vector3.BACK, -0.6))
	k.bar("in_paint", black, Vector3(-0.45, 2.815, BACK - 0.067), Vector3(0.010, 0.13, 0.004))
	_near = k.finish(self, "Things", Transform3D.IDENTITY, 45.0)
	# ---- the wheel in the stand
	_wheel = Node3D.new()
	_wheel.position = STAND + Vector3(0, 0.40, 0)
	add_child(_wheel)
	var wk := CareerKit.new()
	wk.ring("in_paint", black, Vector3.ZERO, Vector3.BACK, 0.292, 0.013, 32, 6)
	wk.ring("in_paint", steel, Vector3.ZERO, Vector3.BACK, 0.281, 0.009, 32, 5)
	_spokes(wk, Vector3.ZERO, Vector3.BACK, 0.285, steel.lightened(0.2))
	wk.finish(_wheel, "Wheel", Transform3D.IDENTITY, 45.0)
	# ---- the shovel, leaning on his side of the counter (while the story says so)
	_shovel = Node3D.new()
	_shovel.transform = CareerEvan.shovel_lean()
	add_child(_shovel)
	shovel(_shovel)
	_shovel.visible = false
	_wall_bike()


static func _spokes(k: CareerKit, at: Vector3, axis: Vector3, r: float, col: Color) -> void:
	var d := axis.normalized()
	var u := d.cross(Vector3.UP).normalized()
	var v := d.cross(u)
	for i in 16:
		var a := TAU * i / 16
		var side := 0.028 if i % 2 else -0.028
		k.rod("in_paint", col, at + d * side + (u * cos(a + 0.35) + v * sin(a + 0.35)) * 0.022, at + (u * cos(a) + v * sin(a)) * r, 0.0016, 3)
	k.rod("in_paint", col.darkened(0.4), at - d * 0.05, at + d * 0.05, 0.02, 10)


## A flat shovel, blade down at the origin, 1.35 m tall.
static func shovel(to: Node3D) -> Node3D:
	var k := CareerKit.new()
	var ash := Color("#a07b4e")
	var steel := Color("#7d8385")
	k.bar("in_paint", steel, Vector3(0, 0.15, 0), Vector3(0.235, 0.30, 0.006))
	k.bar("in_paint", steel.darkened(0.2), Vector3(0, 0.302, 0.008), Vector3(0.235, 0.01, 0.022))
	k.rod("in_paint", steel.darkened(0.15), Vector3(0, 0.27, 0.004), Vector3(0, 0.45, 0.012), 0.021, 10)
	k.rod("in_oak", ash, Vector3(0, 0.44, 0.012), Vector3(0, 1.2, 0.012), 0.0165, 10)
	k.rod("in_oak", ash, Vector3(0, 1.2, 0.012), Vector3(-0.055, 1.31, 0.012), 0.011, 8)
	k.rod("in_oak", ash, Vector3(0, 1.2, 0.012), Vector3(0.055, 1.31, 0.012), 0.011, 8)
	k.rod("in_oak", ash, Vector3(-0.065, 1.31, 0.012), Vector3(0.065, 1.31, 0.012), 0.015, 8)
	return k.finish(to, "Shovel", Transform3D.IDENTITY, 60.0)


## The old bike on the wall over the stand: spotless, and one purple bar end. The other's missing.
func _wall_bike() -> void:
	var at := Node3D.new()
	at.name = "OldBike"
	_old_bike = at
	# side on to the room, a hand off the wall, on two hooks
	at.transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(STAND.x, 2.52, BACK - 0.42))
	add_child(at)
	var which := 0
	for i in Bike.MODELS.size():
		if str(Bike.MODELS[i].get("id", "")).begins_with("dj") or str(Bike.MODELS[i].get("name", "")).to_lower().contains("dirt"):
			which = i
	var b := Bike.visual_copy(which)
	at.add_child(b)
	var bars := AABB()
	for mi: MeshInstance3D in b.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 30.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for q in mi.mesh.get_surface_count():          # (not this year's colours: bare metal and old blue)
			var m := mi.get_active_material(q) as BaseMaterial3D
			if m and m.albedo_texture == null and m.albedo_color.s > 0.2:
				m = m.duplicate()
				m.albedo_color = Color("#1e2b45") if m.albedo_color.r < 0.1 else Color("#1d1e20")
				m.roughness = 0.28
				mi.set_surface_override_material(q, m)
		var x := Transform3D()
		var n: Node3D = mi
		while n != at:
			x = n.transform * x
			n = n.get_parent()
		var box := x * mi.get_aabb()
		var id := str(mi.name).to_lower()
		if id.contains("bar") or id.contains("grip"):
			bars = box if bars.size == Vector3.ZERO else bars.merge(box)
	var k := CareerKit.new()
	if bars.size != Vector3.ZERO:
		# on the end toward the room, so it's the one you see
		var tip := Vector3(bars.size.x * 0.5 + bars.get_center().x, bars.get_center().y, bars.get_center().z)
		k.rod("in_paint", PURPLE, tip + Vector3(-0.012, 0.0, 0.03), tip + Vector3(0.006, 0.015, -0.015), 0.016, 10)
		k.rod("in_paint", PURPLE, tip + Vector3(0.006, 0.0, 0.0), tip + Vector3(0.006, 0.065, -0.11), 0.0145, 10, 0.012)
	k.finish(at, "BarEnd", Transform3D.IDENTITY, 45.0)
	k = CareerKit.new()                               # (the hooks stay on the wall when he turns it round)
	for z: float in [-0.35, 0.35]:
		k.rod("in_paint", Color("#1c1d1f"), Vector3(0.33, 0.22, z), Vector3(-0.05, 0.22, z), 0.012, 6)
	k.finish(self, "Hooks", at.transform, 45.0)


## The whiteboard, word for word, "in his handwriting".
func _board() -> void:
	var k := CareerKit.new()
	k.box("in_paint", Color("#b9bcb8"), BOARD + Vector3(-1.12, -0.82, 0.0), BOARD + Vector3(1.12, 0.82, 0.03))
	k.box("in_paint", Color("#eef0ec"), BOARD + Vector3(-1.07, -0.77, -0.008), BOARD + Vector3(1.07, 0.77, 0.0), false, "f")
	k.box("in_paint", Color("#9ea19d"), BOARD + Vector3(-0.8, -0.87, -0.07), BOARD + Vector3(0.8, -0.84, 0.0))
	k.rod("in_paint", Color("#23407a"), BOARD + Vector3(-0.3, -0.83, -0.04), BOARD + Vector3(-0.16, -0.83, -0.045), 0.009, 6)
	var root := k.finish(self, "Whiteboard", Transform3D.IDENTITY, 60.0)
	var sm := MeshInstance3D.new()                 # where the rag went over the marker
	var q := QuadMesh.new()
	q.size = Vector2(0.92, 0.105)
	sm.mesh = q
	_smear = ShaderMaterial.new()
	_smear.shader = Shader.new()
	_smear.shader.code = SMEAR
	_smear.set_shader_parameter("k", 0.0)
	sm.material_override = _smear
	sm.transform = Transform3D(Basis(Vector3.UP, PI), BOARD + Vector3(LOL_X - 0.36, LOL_Y, -0.0105))
	sm.visibility_range_end = 30.0
	root.add_child(sm)
	_write()


const LOL_X := 0.93                # where "wheres the pit lol" starts, and how high it is, from BOARD
const LOL_Y := -0.735
const LOL_W := 0.78
const SMEAR := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
uniform float k = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
void fragment() {
	vec2 u = UV;
	// strokes of a rag: long thin streaks that bow a little, thicker where the letters were
	float y = u.y + 0.10 * sin(u.x * 5.0);
	float streak = noise(vec2(u.x * 5.0, y * 34.0)) * 0.6 + noise(vec2(u.x * 14.0, y * 80.0)) * 0.4;
	float body = smoothstep(0.02, 0.30, y) * smoothstep(0.98, 0.62, y) * smoothstep(0.0, 0.08, u.x) * smoothstep(1.0, 0.80, u.x);
	ALBEDO = mix(vec3(0.03, 0.10, 0.46), vec3(0.13, 0.26, 0.66), streak);
	ROUGHNESS = 0.35;
	ALPHA = body * smoothstep(0.30, 0.95, streak + 0.12) * 0.62 * (1.0 - smoothstep(k * 1.1 - 0.08, k * 1.1, u.x + 0.001));
}
"""


## What's on the board, word for word (chapter 1's until the story changes it).
func _write() -> void:
	var oos := bool(Career.flag("board_oos", false)) if Career.running() else false
	var fund := int(Career.flag("pit_fund", 0)) if Career.running() else 0
	var lol := str(Career.flag("board_lol", "")) if Career.running() else ""
	if _wrote == [oos, fund, lol]:
		return
	_wrote = [oos, fund, lol]
	if _writing:
		_writing.queue_free()
	_writing = Node3D.new()
	add_child(_writing)
	var pen := SystemFont.new()
	pen.font_names = PackedStringArray(["Segoe Print", "Bradley Hand ITC", "Bradley Hand", "Ink Free", "Comic Neue", "Comic Sans MS"])
	pen.fallbacks = [UiStyle.bold_font()]
	var rows := [["SPOKES", "$4"], ["TUBE", "$9"], ["RIM", "$60 USED / $140 NEW"], ["TIRE", "$35"], ["PADS", "$18"], ["CHAIN", "$22"]]
	var gap := 0.205
	if oos:
		rows.insert(1, ["SPOKES (OUT OF STATE)", "$9"])
		gap = 0.174
	var ink := Color("#1d3466")
	for i in rows.size():
		var y := 0.60 - i * gap
		var long := str(rows[i][0]).length() > 12
		_pen(_writing, pen, rows[i][0], BOARD + Vector3(0.99, y, -0.012), 0.104 if oos else 0.118, ink, 0.02 * sin(i * 2.1))
		_pen(_writing, pen, rows[i][1], BOARD + Vector3(-0.62 if long else 0.42, y + 0.012 * sin(i * 1.7), -0.012), 0.098 if oos else 0.106, ink, 0.025 * sin(i * 3.3))
	_pen(_writing, pen, "PIT FUND  $%d" % fund, BOARD + Vector3(0.98, -0.66, -0.012), 0.078, Color("#7a2a22"), 0.015)
	_lol.clear()
	if lol == "up":
		var hand := SystemFont.new()
		hand.font_names = PackedStringArray(["Ink Free", "Segoe Script", "Comic Sans MS", "Bradley Hand"])
		hand.fallbacks = [UiStyle.bold_font()]
		var x := 0.0
		var t := "wheres the pit lol"
		for i in t.length():
			if t[i] != " ":
				_lol.append(_pen(_writing, hand, t[i], BOARD + Vector3(LOL_X - x, LOL_Y + 0.004 * sin(i * 1.9), -0.0125), 0.088, Color("#143fa6"), 0.05 * sin(i * 2.7)))
			x += hand.get_string_size(t[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 96).x * 0.088 / 96.0
	_smear.set_shader_parameter("k", 1.0 if lol == "wiped" else 0.0)


## The rag across "wheres the pit lol": 0 not yet .. 1 gone. (Then set the flag board_lol to "wiped".)
func wipe(k: float) -> void:
	_smear.set_shader_parameter("k", k)
	for l in _lol:
		if is_instance_valid(l):
			l.visible = (BOARD.x + LOL_X - l.position.x) / LOL_W > k * 1.1 - 0.04


## Where the rag is then (world).
func wipe_at(k: float) -> Vector3:
	return global_transform * (BOARD + Vector3(LOL_X - LOL_W * k, LOL_Y + 0.022 * sin(k * 19.0), -0.012))


func _read_flags() -> void:
	_write()
	if Career.running():
		turn_bike(1.0 if bool(Career.flag("old_bike_turned", false)) else 0.0)
		_drawer_end.visible = bool(Career.flag("bar_end_drawer", false))
		bag.visible = bool(Career.flag("bag", false))


## The old bike on the wall: 0 as it always hung .. 1 round to face the other way.
func turn_bike(k: float) -> void:
	var out := sin(clampf(k, 0.0, 1.0) * PI)             # (off its hooks and out from the wall to turn)
	_old_bike.transform = Transform3D(Basis(Vector3.UP, PI / 2 + PI * k), Vector3(STAND.x, 2.52 - 0.10 * out, BACK - 0.42 - 0.75 * out))


## The drawer with the good tools, under the bench: 0 shut .. 1 open.
func pull_drawer(k: float) -> void:
	_drawer.position.z = DRAWER.z - 0.30 * clampf(k, 0.0, 1.0)


func drawer_at() -> Vector3:
	return _drawer.global_transform * Vector3(0.5, 0.11, -0.05)


const DRAWER := Vector3(1.72, 0.60, BENCH_Z - 0.245)      # its lower left (in the row the bench has them)

func _make_drawer() -> void:
	_drawer = Node3D.new()
	_drawer.name = "GoodTools"
	_drawer.position = DRAWER
	add_child(_drawer)
	var k := CareerKit.new()
	var oak := Color("#8a6844")
	var steel := Color("#a9adb0")
	k.box("in_oak", oak.darkened(0.18), Vector3(0, 0, 0), Vector3(1.0, 0.22, 0.02))
	k.box("in_oak", oak.darkened(0.05), Vector3(0.03, 0.02, 0.02), Vector3(0.045, 0.17, 0.36))
	k.box("in_oak", oak.darkened(0.05), Vector3(0.955, 0.02, 0.02), Vector3(0.97, 0.17, 0.36))
	k.box("in_oak", oak.darkened(0.05), Vector3(0.045, 0.02, 0.345), Vector3(0.955, 0.17, 0.36))
	k.box("in_oak", oak.darkened(0.25), Vector3(0.045, 0.02, 0.02), Vector3(0.955, 0.03, 0.345))
	k.bar("in_paint", Color("#8b9092"), Vector3(0.5, 0.11, -0.017), Vector3(0.14, 0.02, 0.02))
	# a roll of felt, and what he's had for forty years on it
	k.box("in_wood", Color("#4d2020"), Vector3(0.08, 0.03, 0.05), Vector3(0.62, 0.036, 0.32))
	for i in 6:
		var x := 0.12 + i * 0.085
		var l := 0.12 + 0.012 * i
		k.rod("in_paint", steel, Vector3(x, 0.044, 0.08), Vector3(x, 0.044, 0.08 + l), 0.0055, 8)
		k.ring("in_paint", steel, Vector3(x, 0.044, 0.08 + l + 0.011), Vector3.UP, 0.012, 0.004, 14, 5)
	k.rod("in_wood", Color("#6b4226"), Vector3(0.68, 0.052, 0.10), Vector3(0.68, 0.052, 0.20), 0.016, 10, 0.012)
	k.rod("in_paint", steel, Vector3(0.68, 0.052, 0.20), Vector3(0.68, 0.052, 0.31), 0.004, 8)
	k.finish(_drawer, "Drawer", Transform3D.IDENTITY, 30.0)
	_drawer_end = bar_end()
	_drawer_end.transform = Transform3D(Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, PI / 2), Vector3(0.82, 0.046, 0.14))
	_drawer_end.visible = false
	_drawer.add_child(_drawer_end)


## A paper bag from the feed store, stood on the counter, its top rolled over once.
func _make_bag() -> void:
	bag = Node3D.new()
	bag.name = "FeedBag"
	bag.transform = Transform3D(Basis(Vector3.UP, 0.22), Vector3(-2.75, 1.042, 0.28))
	add_child(bag)
	var k := CareerKit.new()
	var kraft := Color("#a98a62")
	# rings of six points up it, none of them quite where they'd be if it were new
	var rng := RandomNumberGenerator.new()
	rng.seed = 41
	var rows: Array = []
	for j in 7:
		var u := j / 6.0
		var ring: Array[Vector3] = []
		for q: Vector2 in [Vector2(-0.095, -0.055), Vector2(0.0, -0.058), Vector2(0.095, -0.055), Vector2(0.095, 0.055), Vector2(0.0, 0.058), Vector2(-0.095, 0.055)]:
			var pinch := lerpf(1.0, 0.42, smoothstep(0.55, 1.0, u))
			ring.append(Vector3(q.x * (1.0 + 0.05 * u) + rng.randf_range(-0.005, 0.005) * minf(u * 4.0, 1.0), u * 0.235,
				q.y * pinch + rng.randf_range(-0.006, 0.006) * minf(u * 4.0, 1.0)))
		rows.append(ring)
	for j in 6:
		for i in 6:
			var a: Vector3 = rows[j][i]
			var b: Vector3 = rows[j][(i + 1) % 6]
			var c: Vector3 = rows[j + 1][(i + 1) % 6]
			var d: Vector3 = rows[j + 1][i]
			var col := kraft.darkened(0.05 + 0.10 * rng.randf())
			k.tri("in_wood", col, b, a, d)
			k.tri("in_wood", col, b, d, c)
	k.bar("in_wood", kraft.darkened(0.12), Vector3(0, 0.236, -0.012), Vector3(0.205, 0.030, 0.042), Basis(Vector3.RIGHT, 0.25))      # the roll
	k.bar("in_wood", kraft.darkened(0.22), Vector3(0, 0.249, -0.008), Vector3(0.200, 0.010, 0.036), Basis(Vector3.RIGHT, 0.25))
	k.finish(bag, "Bag", Transform3D.IDENTITY, 30.0)
	bag.visible = false


## The bent purple bar end itself, the right size (like the one in the berm): for a hand, a bag, a drawer.
## Its clamp's at the origin, the horn up y.
static func bar_end(dirt := 0.7) -> Node3D:
	var n := Node3D.new()
	var k := CareerKit.new()
	var c := PURPLE.lerp(Color("#5a4632"), dirt * 0.25)
	k.rod("in_paint", c, Vector3(-0.013, 0, 0), Vector3(0.013, 0, 0), 0.0165, 18)
	k.rod("in_paint", Color("#141210"), Vector3(-0.0134, 0, 0), Vector3(0.0134, 0, 0), 0.0115, 14)
	k.rod("in_paint", Color("#9a9c9e"), Vector3(-0.004, -0.012, 0.012), Vector3(-0.004, -0.018, 0.018), 0.004, 6)
	var last := Vector3(0, 0.012, 0)
	for i in 10:                               # straight, then the bend it got that day
		var u := (i + 1) / 10.0
		var p := Vector3(0.004 * u, 0.012 + 0.085 * u - 0.016 * maxf(u - 0.45, 0.0), -0.050 * pow(maxf(u - 0.35, 0.0) / 0.65, 1.4) - 0.006 * u)
		k.rod("in_paint", c.darkened(0.25 * dirt * absf(sin(i * 2.3))), last, p, lerpf(0.0125, 0.0115, u), 14, lerpf(0.0125, 0.0115, u + 0.1))
		last = p
	k.rod("in_wood", Color("#4a3826"), last + Vector3(0, -0.004, 0.002), last + Vector3(0, 0.0015, -0.001), 0.0105, 12)     # packed with the berm
	for q: Array in [[0.030, 0.4], [0.058, 2.6], [0.012, 4.2]]:
		k.rod("in_wood", Color("#5a4632"), Vector3(cos(q[1]) * 0.009, q[0], sin(q[1]) * 0.009 - 0.004), Vector3(cos(q[1]) * 0.0125, q[0] + 0.012, sin(q[1]) * 0.0125 - 0.005), 0.005, 6, 0.002)
	k.finish(n, "BarEnd", Transform3D.IDENTITY, 25.0)
	return n


func _pen(to: Node3D, f: Font, t: String, at: Vector3, high: float, col: Color, tilt: float) -> Label3D:
	var l := Label3D.new()
	l.text = t
	l.font = f
	l.font_size = 96
	l.pixel_size = high / 96.0
	l.outline_size = 0
	l.modulate = col
	l.shaded = false
	l.double_sided = false
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.visibility_range_end = 30.0
	l.transform = Transform3D(Basis(Vector3.UP, PI) * Basis(Vector3.BACK, tilt), at)
	to.add_child(l)
	return l


func _lamps() -> void:
	_tubes = StandardMaterial3D.new()
	_tubes.albedo_color = Color("#e8e4d6")
	_tubes.emission_enabled = true
	_tubes.emission = Color("#fff0d2")
	for p: Vector3 in [Vector3(-3.0, HIGH - 0.35, -2.6), Vector3(2.6, HIGH - 0.35, -2.6), Vector3(-3.0, HIGH - 0.35, 0.9), Vector3(2.9, HIGH - 0.35, 0.9)]:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(1.3, 0.05, 0.14)
		m.mesh = b
		m.material_override = _tubes
		m.position = p
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.visibility_range_end = 70.0
		add_child(m)
		var l := OmniLight3D.new()
		l.position = p - Vector3(0, 0.25, 0)
		l.omni_range = 6.5
		l.omni_attenuation = 1.2
		l.light_color = Color("#ffe2b4")
		l.light_specular = 0.3
		l.distance_fade_enabled = true
		l.distance_fade_begin = 45.0
		l.distance_fade_length = 15.0
		add_child(l)
		_lights.append(l)


## The front door: it opens in when you come up to it. Locked, it stays shut.
func _make_door() -> void:
	_door = Node3D.new()
	_door.position = Vector3(DOOR[1] - 0.01, 0.0, FRONT + 0.14)
	add_child(_door)
	var w: float = DOOR[1] - DOOR[0] - 0.02
	var k := CareerKit.new()
	var red := Color("#7a3328")
	for r: Array in [[0.0, 0.12, 0.0, DOOR_H], [w - 0.12, w, 0.0, DOOR_H], [0.12, w - 0.12, 0.0, 0.85], [0.12, w - 0.12, DOOR_H - 0.14, DOOR_H]]:
		k.box("in_paint", red, Vector3(-r[1], r[2] + 0.01, -0.022), Vector3(-r[0], r[3] - 0.01, 0.022))
	for s: float in [-1.0, 1.0]:
		k.rod("in_paint", Color("#a08a52"), Vector3(-w + 0.06, 1.0, 0.022 * s), Vector3(-w + 0.06, 1.0, 0.075 * s), 0.026, 10)
	var root := k.finish(_door, "Leaf", Transform3D.IDENTITY, 90.0)
	var g := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w - 0.24, DOOR_H - 1.0, 0.008)
	g.mesh = bm
	g.material_override = _glass()
	g.position = Vector3(-w * 0.5, 0.85 + (DOOR_H - 1.0) * 0.5, 0)
	g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(g)
	_sign = CareerTown.sign_text(root, "OPEN", Vector3(-w * 0.5, 1.72, -0.012), 0.12, Color("#efe6d0"))
	_sign.visibility_range_end = 45.0
	CareerTown.sign_text(root, "OPENS AT 8", Vector3(-w * 0.5, 1.08, -0.012), 0.055, Color("#efe6d0")).visibility_range_end = 25.0
	var body := StaticBody3D.new()
	body.collision_layer = 1
	add_child(body)
	_lock = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(DOOR[1] - DOOR[0], DOOR_H, 0.08)
	_lock.shape = bs
	_lock.position = Vector3((DOOR[0] + DOOR[1]) * 0.5, DOOR_H * 0.5, FRONT + 0.14)
	body.add_child(_lock)


## "The bell over the door is an old brake caliper on a bungee cord."
func _make_bell() -> void:
	_bell = Node3D.new()
	_bell.position = Vector3((DOOR[0] + DOOR[1]) * 0.5 - 0.25, HIGH - 0.02, FRONT + 0.75)
	add_child(_bell)
	var k := CareerKit.new()
	for i in 16:
		var y := -float(i) * 0.045
		k.rod("in_paint", Color("#b3452e") if i % 4 else Color("#d8c15a"), Vector3(0, y, 0), Vector3(0, y - 0.045, 0), 0.006, 6)
	var c := Vector3(0, -0.78, 0)
	k.rod("in_paint", Color("#3a3c3e"), Vector3(0, -0.70, 0), Vector3(0, -0.75, 0), 0.010, 6)
	k.bar("in_paint", Color("#24272a"), c, Vector3(0.075, 0.062, 0.030))
	k.bar("in_paint", Color("#24272a"), c + Vector3(0, -0.024, 0.028), Vector3(0.060, 0.036, 0.022))
	k.rod("in_paint", Color("#8d9395"), c + Vector3(-0.018, 0, -0.017), c + Vector3(-0.018, 0, -0.021), 0.013, 12)
	k.rod("in_paint", Color("#8d9395"), c + Vector3(0.018, 0, -0.017), c + Vector3(0.018, 0, -0.021), 0.013, 12)
	k.rod("in_paint", Color("#b08a3a"), c + Vector3(0.03, 0.03, 0), c + Vector3(0.05, 0.05, 0), 0.006, 6)
	k.finish(_bell, "Caliper", Transform3D.IDENTITY, 30.0)
	_ring = AudioStreamPlayer3D.new()
	_ring.stream = _clank()
	_ring.position = Vector3(0, -0.78, 0)
	_ring.unit_size = 5.0
	_ring.max_distance = 40.0
	_bell.add_child(_ring)


## A caliper knocking on its own bolt: two dull clanks with a thin ring on them.
static func _clank() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	for i in 22000:
		var t := i / 32000.0
		var v := 0.0
		for h: Array in [[0.0, 1.0], [0.13, 0.6], [0.31, 0.4], [0.44, 0.2]]:
			var u: float = t - h[0]
			if u >= 0.0:
				v += float(h[1]) * (sin(TAU * 1890.0 * u) * exp(-u * 16.0) * 0.34 + sin(TAU * 3140.0 * u) * exp(-u * 24.0) * 0.26
					+ sin(TAU * 790.0 * u) * exp(-u * 60.0) * 0.5)
		f.append(v * 0.6)
	return CareerWorld._wav(f)


## Knock it: k 1 the door, 0.25 the wind.
func ring_bell(k: float) -> void:
	_swing_v += Vector2(2.6, 1.1) * k
	_ring.volume_db = linear_to_db(clampf(k, 0.05, 1.0)) - 4.0
	_ring.pitch_scale = randf_range(0.97, 1.03)
	_ring.play()


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	_t += dt
	if Career.instance and Career.instance != _hooked:
		_hook()
	var p := world.where()
	var far := p.distance_to(global_position)
	if far > 90.0:
		return
	var l := transform.affine_inverse() * p
	var in_now := inside(p)
	var open := is_open()
	# the door: in when you're at it, unless he's shut; always out
	var door_mid := Vector2((DOOR[0] + DOOR[1]) * 0.5, FRONT + 0.1)
	var at_door := Vector2(l.x - door_mid.x, l.z - door_mid.y).length() < 1.9
	if is_instance_valid(caller) and caller.visible:
		var c := transform.affine_inverse() * caller.global_position
		at_door = at_door or Vector2(c.x - door_mid.x, c.z - door_mid.y).length() < 1.7
		var c_in := inside(caller.global_position)
		if c_in != _caller_in:
			_caller_in = c_in
			ring_bell(1.0 if c_in else 0.6)
	else:
		_caller_in = false
	var want := 1.0 if at_door and (open or in_now) else 0.0
	_door_open = move_toward(_door_open, want, dt * 2.2)
	_door.rotation.y = 1.75 * smoothstep(0.0, 1.0, _door_open)
	_lock.disabled = open or in_now
	_sign.text = "OPEN" if open else "CLOSED"
	if in_now != _was_in:
		_was_in = in_now
		ring_bell(1.0 if in_now else 0.6)
		if in_now:
			Career.set_place("shop")
		elif Career.instance and Career.instance.place == "shop":
			Career.instance.place = ""
	# the bell on its bungee
	_swing_v += (-_swing * 13.0 - _swing_v * 0.9) * dt
	_swing += _swing_v * dt
	_bell.rotation = Vector3(_swing.x, 0, _swing.y)
	_bell.scale.y = 1.0 + 0.03 * absf(_swing.x) + 0.02 * sin(_t * 9.0) * minf(_swing.length(), 0.4)
	# his lights, the wheel he's turning, the shovel
	var on := 1.0 if open else 0.0
	for o in _lights:
		o.visible = open
		o.light_energy = 0.85
	_tubes.emission_energy_multiplier = 1.6 * on + 0.02
	var lent := bool(Career.flag("shovel_on_counter", false))
	if lent and not _shovel.visible:
		slid = false
	if lent and not slid:
		_shovel.transform = CareerEvan.shovel_lean()
	if _shovel.visible and not lent and slid and world.dig:           # you take it off the counter
		world.dig.take_shovel(_shovel.global_transform)
	_shovel.visible = lent
