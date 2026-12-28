class_name HomeYard
extends Node3D
## The yard you ride in at home (house.gd owns it, the same space: the house's floor is y = 0, the front
## faces +Z, the lawn is HouseBuild.LAWN): a pump track by the workshop, the loop (a start hill, three
## jumps, a berm, whoops and one big table for the motocross bike), a barn with ramps in it, a trampoline, a
## ball and a goal, a fence round it all, and the road out to the trails. It times laps and measures jumps,
## and keeps the home list (things to do here) on the chalkboard by the drive.
##
## A track is a strip of dirt: a middle line with a height at every step, banked where it bends. What you
## see is exactly what the wheels roll on (one mesh for both).

signal off_to_trails                      # rode (or walked) out through the arch on the road

const LAWN := HouseBuild.LAWN
const SAVE := "user://home.cfg"
const EDGE := 106.0                       # the fence round the property, m from (0, 4)
const STEP := 0.25                        # m between a track's stations
const DIRT := Color("#8c6a4a")
const DIRT_DARK := Color("#6b4f37")
const EDGE_GRASS := Color("#7b9c4c")
const RED := Color("#8f332a")
const CREAM := HouseBuild.CREAM
const BARN := Rect2(52, 6, 24, 14)        # x, z
const TRAMP := Vector3(10.6, LAWN, 1.2)
const TRAMP_R := 1.75
const TRAMP_H := 0.55
const BALL_AT := Vector3(9.5, LAWN + 0.2, 25.0)
const GOAL := Vector3(17.5, LAWN, 26.0)   # its mouth faces -X
const BOARD := Vector3(8.7, LAWN, 13.2)
const GATE_X := 2.5                       # the loop's start line, on top of the hill

## What the wheels are on (bike.gd's dust): grass kicks up little, dirt a lot, the floors none.
const GRASS := "grass"

## The home list: [key, what it says].
const LIST := [
	["pump", "Pump track under %d s"], ["loop", "The loop under %d s"], ["jumps", "Clear all 3 jumps in a row"],
	["air", "Jump 8 metres"], ["barn", "Drop into the barn's quarter"], ["goal", "Score a goal"],
	["flip", "Flip on the trampoline"], ["cow", "Make a cow run"]]
const PUMP_PAR := 14
const LOOP_PAR := 32

var house: House
var bike: Bike
var map_name := ""
var tracks: Array[Dictionary] = []        # {key, title, pts, n, len, half, gate, best, ...}
var jumps: Array[Dictionary] = []         # the loop's three: {lip, land} (m along it)
var road: Array[Vector3] = []
var arch := Transform3D()
var done := {}
var best_air := 0.0
var lap := {}                             # {track, t, prog, at, off}: the lap you're on
var ball: RigidBody3D

var _mats := {}
var _urban_mats: Array = []
var _labels := {}                         # what's written on the boards
var _air_from := Vector3.INF
var _air_s := -1.0
var _air_t := 0.0
var _land := {}                           # the last jump, until it's clear you rode it away
var _clean := 0                           # of the three jumps, cleared since the start hill
var _goal_t := 0.0
var _lights: Array[OmniLight3D] = []
var _bulbs: StandardMaterial3D
var _bell: AudioStreamPlayer3D
var _bell_t := 0.0
var _ui: CanvasLayer
var _lap_box: PanelContainer
var _lap_text: Label
var _lap_best: Label
var _note: PanelContainer
var _note_text: Label
var _note_t := 0.0


# ---------------------------------------------------------------- where things are (HouseBuild asks too)

## 1 where the ground is kept level for the tracks, 0 out on the rolling meadow.
static func level(x: float, z: float) -> float:
	var dx := maxf(absf(x - 33.0) - 51.0, 0.0)
	var dz := maxf(absf(z - 30.0) - 34.0, 0.0)
	return 1.0 - smoothstep(0.0, 18.0, Vector2(dx, dz).length())


## Nothing of the yard's at x, z (with `m` to spare)? Flowers, boulders and trees ask.
static func clear_at(x: float, z: float, m := 0.0) -> bool:
	if x > -27.0 - m and x < 94.0 + m and z > 31.0 - m and z < 61.0 + m:
		# inside the loop there's room
		return x > -8.0 + m and x < 75.0 - m and z > 40.5 + m and z < 51.0 - m
	if x > 11.0 - m and x < 47.0 + m and z > -2.0 - m and z < 21.0 + m:
		return false
	if BARN.grow(3.0 + m).has_point(Vector2(x, z)):
		return false
	if absf(x - 4.4) < 2.2 + m and z > 5.0 and z < 27.0:
		return false
	if x > 7.0 - m and x < 20.0 + m and z > -2.0 - m and z < 30.0 + m:
		return false                                      # (the trampoline, the board, the ball)
	for i in range(0, 61, 4):
		var p := HouseBuild.track_at(i / 60.0)
		if Vector2(p.x - x, p.z - z).length() < 3.4 + m:
			return false
	return true


# ---------------------------------------------------------------- building it

func build(h: House, mats: Dictionary) -> void:
	house = h
	_mats = mats.duplicate()
	_mats["dirt"] = _dirt()
	_load()
	_make_loop()
	_make_pump()
	var k := HouseKit.new()
	_barn(k)
	_props(k)
	_signs(k)
	_fence(k)
	_add(k)
	_ramps()
	_ball()
	_sounds()
	_ui_build()
	_write_boards()
	_light_up()


func _dirt() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.95
	m.metallic_specular = 0.2
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if Graphics.has_photos():
		m.albedo_texture = Graphics.real_more("sand")
		# the photo's light and dark, but our own colour: its average is divided out
		var avg := HouseBuild.average(m.albedo_texture)
		m.albedo_color = Color(1.0 / maxf(avg.r, 0.02), 1.0 / maxf(avg.g, 0.02), 1.0 / maxf(avg.b, 0.02)).linear_to_srgb()
		m.normal_enabled = true
		m.normal_texture = Graphics.real_more("sand_n")
		m.uv1_scale = Vector3.ONE * 0.42
	else:
		m.albedo_texture = UrbanSpot._noise_texture(0.16)
		m.uv1_scale = Vector3.ONE * 0.6
	return m


func _add(k: HouseKit) -> void:
	var mi := MeshInstance3D.new()
	mi.name = "YardThings"
	mi.mesh = k.mesh(_mats)
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "YardSolid"
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("surface", "rock")                     # (boards and concrete: no dust off them)
	for e: Array in k.solids:
		var cs := CollisionShape3D.new()
		cs.shape = e[0]
		cs.transform = e[1]
		body.add_child(cs)
	add_child(body)


# ---------------------------------------------------------------- the tracks

## A jump's height `d` m past where its lip starts: a curved lip to `h` leaving at `lip` degrees, a flat
## table you can roll over, a landing about `down` degrees steep. Its whole length is _jump_len.
static func _jump_h(d: float, h: float, lip: float, table: float, down: float) -> float:
	var th := deg_to_rad(lip)
	var r := h / (1.0 - cos(th))
	var run := r * sin(th)
	if d <= 0.0:
		return 0.0
	if d < run:
		return r - sqrt(maxf(r * r - d * d, 0.0))
	d -= run + table
	if d <= 0.0:
		return h
	var t := d / (1.3 * h / tan(deg_to_rad(down)))
	return h * (1.0 - lerpf(t, smoothstep(0.0, 1.0, t), 0.6)) if t < 1.0 else 0.0


static func _lip_run(h: float, lip: float) -> float:
	var th := deg_to_rad(lip)
	return h / (1.0 - cos(th)) * sin(th)


## The loop: out along z = 36 (the hill, three jumps), round a berm, back along z = 56 (whoops, the big
## table) and round another to the hill.
func _make_loop() -> void:
	const X0 := -12.0
	const X1 := 79.0
	const R := 10.0
	var straight := X1 - X0
	var bend := PI * R
	var total := (straight + bend) * 2.0
	var n := roundi(total / STEP)
	var three := [[17.0, 0.9, 26.0, 3.0, 22.0], [34.0, 1.0, 27.0, 3.5, 23.0], [52.0, 1.1, 28.0, 4.0, 23.0]]
	for j: Array in three:
		var lip: float = float(j[0]) + _lip_run(j[1], j[2]) - X0
		jumps.append({"lip": lip, "land": lip + float(j[3])})
	var pts := PackedVector3Array()
	for i in n:
		var s := total * i / n
		var p := Vector3.ZERO
		var h := 0.0
		if s < straight:
			var x := X0 + s
			p = Vector3(x, 0, 36.0)
			# (downhill all the way along the jumps, so a bicycle keeps its speed)
			var base := 1.9 * (1.0 - clampf((x - 13.5) / 62.0, 0.0, 1.0)) * smoothstep(X0, 1.0, x)
			h = base + 1.9 * (smoothstep(X0, 1.0, x) - smoothstep(4.0, 13.5, x))
			for j: Array in three:
				h = maxf(h, base + _jump_h(x - float(j[0]), j[1], j[2], j[3], j[4]))
		elif s < straight + bend:
			var a := (s - straight) / R - PI * 0.5
			p = Vector3(X1 + cos(a) * R, 0, 46.0 + sin(a) * R)
		elif s < straight * 2.0 + bend:
			var d := s - straight - bend
			p = Vector3(X1 - d, 0, 56.0)
			h = _jump_h(d - 34.0, 2.4, 31.0, 13.0, 26.0)
			if d > 5.0 and d < 26.0:
				h = 0.34 * (0.5 - 0.5 * cos(TAU * (d - 5.0) / 4.2))
		else:
			var a := (s - straight * 2.0 - bend) / R + PI * 0.5
			p = Vector3(X0 + cos(a) * R, 0, 46.0 + sin(a) * R)
		p.y = h
		pts.append(p)
	_strip("loop", "The loop", pts, 1.7, 1.15, GATE_X - X0)


## The pump track: rollers on the straights, berms at the ends and a bend back in the middle.
func _make_pump() -> void:
	var c := [Vector2(20, 3.4), Vector2(26, 3.0), Vector2(32, 3.0), Vector2(38, 3.6), Vector2(42.4, 8.2), Vector2(39.6, 14.2),
		Vector2(34, 15.0), Vector2(29, 13.3), Vector2(24, 15.0), Vector2(18.4, 14.2), Vector2(15.6, 8.2)]
	var fine: Array[Vector2] = []
	for i in c.size():
		for j in 40:
			fine.append((c[i] as Vector2).cubic_interpolate(c[(i + 1) % c.size()], c[posmod(i - 1, c.size())], c[(i + 2) % c.size()], j / 40.0))
	var total := 0.0
	for i in fine.size():
		total += fine[i].distance_to(fine[(i + 1) % fine.size()])
	var n := roundi(total / STEP)
	var flat: Array[Vector2] = []
	var i := 0
	var gone := 0.0
	for j in n:                                           # evenly spaced along it
		var want := total * j / n
		while gone + fine[i % fine.size()].distance_to(fine[(i + 1) % fine.size()]) < want:
			gone += fine[i % fine.size()].distance_to(fine[(i + 1) % fine.size()])
			i += 1
		var a := fine[i % fine.size()]
		var b := fine[(i + 1) % fine.size()]
		flat.append(a.lerp(b, (want - gone) / maxf(a.distance_to(b), 1e-4)))
	var bends := _bends(flat, 6)
	var waves := roundi(total / 3.5)
	var pts := PackedVector3Array()
	for j in n:
		var roll := 1.0 - smoothstep(0.05, 0.13, absf(bends[j]))
		pts.append(Vector3(flat[j].x, 0.06 + 0.44 * roll * (0.5 - 0.5 * cos(TAU * waves * j / n)), flat[j].y))
	_strip("pump", "Pump track", pts, 1.1, 1.0, 1.75)


## How sharply a closed line bends at each station (1 / m, + to the right), smoothed over `w` either way.
static func _bends(p: Array[Vector2], w: int) -> PackedFloat32Array:
	var n := p.size()
	var raw := PackedFloat32Array()
	raw.resize(n)
	for i in n:
		var a := p[i] - p[posmod(i - 1, n)]
		var b := p[(i + 1) % n] - p[i]
		raw[i] = a.angle_to(b) / maxf(b.length(), 1e-4)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := 0.0
		for j in range(-w, w + 1):
			t += raw[posmod(i + j, n)]
		out[i] = t / (2 * w + 1)
	return out


## A closed strip of dirt along `pts` (y: its height over the lawn), `half` wide each side, its bends banked
## up to `bank` m on the outside. gate: m along it to its start line.
func _strip(key: String, title: String, pts: PackedVector3Array, half: float, bank: float, gate: float) -> void:
	const ACROSS := [-1.0, -0.72, -0.44, -0.18, 0.0, 0.18, 0.44, 0.72, 1.0]
	var n := pts.size()
	var flat: Array[Vector2] = []
	for p in pts:
		flat.append(Vector2(p.x, p.z))
	var bends := _bends(flat, 10)
	var m := ACROSS.size() + 6
	var v := PackedVector3Array()
	var col := PackedColorArray()
	v.resize(n * m)
	col.resize(n * m)
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	for i in n:
		var p := pts[i]
		var t := (pts[(i + 1) % n] - pts[posmod(i - 1, n)])
		var side := Vector3(t.x, 0, t.z).normalized().cross(Vector3.UP)
		var up := bank * smoothstep(0.045, 0.10, absf(bends[i]))
		var out := -signf(bends[i])                       # the outside of the bend
		var row: Array[Vector3] = []
		var tone: Array[Color] = []
		var spot := 0.05 * sin(i * 0.11) + rng.randf_range(-0.02, 0.02)
		for u: float in ACROSS:
			var lift := up * pow(clampf((u * out + 0.25) / 1.25, 0.0, 1.0), 1.8) if out != 0.0 else 0.0
			row.append(p + side * u * half + Vector3.UP * lift)
			# worn smooth and pale down the middle
			tone.append(DIRT.lerp(DIRT_DARK, clampf(absf(u) * 0.75 - 0.1, 0.0, 1.0)).lightened(maxf(spot, 0.0)).darkened(maxf(-spot, 0.0)))
		for e: Array in [[0, -1.0], [ACROSS.size() - 1, 1.0]]:
			var top: Vector3 = row[e[0]] if e[1] < 0.0 else row[row.size() - 1]
			var fall := top.y + 0.05
			var run := 0.30 + fall * 1.15
			var skirt: Array[Vector3] = []
			for f: float in [0.22, 0.62, 1.0]:            # rounded over the edge, then down to the grass
				skirt.append(Vector3(top.x, top.y - fall * (f * f * 0.45 + f * 0.55), top.z) + side * float(e[1]) * run * f)
			var tints: Array[Color] = [DIRT_DARK, DIRT_DARK.lerp(EDGE_GRASS, 0.45), EDGE_GRASS]
			if e[1] < 0.0:
				skirt.reverse()
				tints.reverse()
				row = skirt + row
				tone = tints + tone
			else:
				row = row + skirt
				tone = tone + tints
		for j in m:
			v[i * m + j] = row[j] + Vector3(0, LAWN, 0)
			col[i * m + j] = tone[j]
	var idx := PackedInt32Array()
	var nor := PackedVector3Array()
	nor.resize(n * m)
	for i in n:
		var i2 := (i + 1) % n
		for j in m - 1:
			var a := i * m + j
			var b := i2 * m + j
			for tri: Array in [[a, a + 1, b + 1], [a, b + 1, b]]:
				var fn := (v[tri[2]] - v[tri[0]]).cross(v[tri[1]] - v[tri[0]])
				if fn.y < 0.0:
					fn = -fn
					tri = [tri[0], tri[2], tri[1]]
				idx.append_array(tri)
				for q: int in tri:
					nor[q] += fn
	for i in nor.size():
		nor[i] = nor[i].normalized()
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = v
	arr[Mesh.ARRAY_NORMAL] = nor
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0, _mats["dirt"])
	var mi := MeshInstance3D.new()
	mi.name = "Track_" + key
	mi.mesh = mesh
	add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TrackSolid_" + key
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)
	var box := AABB(v[0], Vector3.ZERO)
	for p in v:
		box = box.expand(p)
	var length := 0.0
	for i in n:
		length += flat[i].distance_to(flat[(i + 1) % n])
	tracks.append({"key": key, "title": title, "pts": v, "m": m, "mid": 3 + ACROSS.size() / 2, "n": n, "len": length,
		"half": half, "gate": gate, "box": box.grow(3.0), "i": -1})


## The middle of a track at station i (house space).
func mid(t: Dictionary, i: int) -> Vector3:
	return (t["pts"] as PackedVector3Array)[posmod(i, int(t["n"])) * int(t["m"]) + int(t["mid"])]


## A place to start on a track, `at` m along it, facing the way it's ridden (house space).
func track_xf(key: String, at: float) -> Transform3D:
	for t in tracks:
		if t["key"] == key:
			var i := roundi(at / float(t["len"]) * int(t["n"]))
			var d := mid(t, i + 3) - mid(t, i)
			return Transform3D(Basis.looking_at(Vector3(d.x, 0, d.z).normalized()), mid(t, i))
	return Transform3D()


# ---------------------------------------------------------------- the barn

func _barn(k: HouseKit) -> void:
	var x0 := BARN.position.x
	var x1 := BARN.end.x
	var z0 := BARN.position.y
	var z1 := BARN.end.y
	var zm := (z0 + z1) * 0.5
	const EAVE := 4.6
	const RIDGE := 8.2
	var y0 := LAWN
	k.xf = Transform3D(Basis(), Vector3(0, y0, 0))
	# the floor, a hand's breadth out of the walls
	k.box("stone", Vector3((x0 + x1) * 0.5, -0.05, zm), Vector3(x1 - x0 + 0.4, 0.14, z1 - z0 + 0.4), HouseBuild.CONCRETE.lightened(0.12))
	k.solid(Vector3((x0 + x1) * 0.5, -0.08, zm), Vector3(x1 - x0 + 0.4, 0.20, z1 - z0 + 0.4))
	# walls: [from, to, y0, y1]; doors: the west end, and one in the long side toward the loop
	var wall := func(a: Vector2, b: Vector2, lo: float, hi: float) -> void:
		var c := Vector3((a.x + b.x) * 0.5, (lo + hi) * 0.5, (a.y + b.y) * 0.5)
		var s := Vector3(maxf(absf(b.x - a.x), 0.14), hi - lo, maxf(absf(b.y - a.y), 0.14))
		k.box("planks", c, s, RED)
		k.solid(c, s)
	wall.call(Vector2(x0, z0), Vector2(x1, z0), 0.0, EAVE)
	wall.call(Vector2(x1, z0), Vector2(x1, z1), 0.0, EAVE)
	wall.call(Vector2(x0, z1), Vector2(60, z1), 0.0, EAVE)
	wall.call(Vector2(67, z1), Vector2(x1, z1), 0.0, EAVE)
	wall.call(Vector2(60, z1), Vector2(67, z1), 3.4, EAVE)
	wall.call(Vector2(x0, z0), Vector2(x0, zm - 3.4), 0.0, EAVE)
	wall.call(Vector2(x0, zm + 3.4), Vector2(x0, z1), 0.0, EAVE)
	wall.call(Vector2(x0, zm - 3.4), Vector2(x0, zm + 3.4), 3.8, EAVE)
	# gables, cream trim, the doors rolled aside
	for e: Array in [[x0, -1.0], [x1, 1.0]]:
		var n := Vector3(e[1], 0, 0)
		var x: float = float(e[0]) + float(e[1]) * 0.07
		k.tri("planks", Vector3(x, EAVE, z0), Vector3(x, EAVE, z1), Vector3(x, RIDGE, zm), n, n, n, RED)
		k.tri("planks", Vector3(x - n.x * 0.14, EAVE, z0), Vector3(x - n.x * 0.14, EAVE, z1), Vector3(x - n.x * 0.14, RIDGE, zm), -n, -n, -n, RED.darkened(0.15))
		for z: float in [z0, z1]:
			k.box("wood", Vector3(e[0], EAVE * 0.5, z), Vector3(0.26, EAVE, 0.26), CREAM)
	for z: float in [zm - 3.4, zm + 3.4]:
		k.box("wood", Vector3(x0, 1.9, z), Vector3(0.24, 3.8, 0.18), CREAM)
	k.box("wood", Vector3(x0, 3.85, zm), Vector3(0.24, 0.18, 7.1), CREAM)
	for x: float in [60.0, 67.0]:
		k.box("wood", Vector3(x, 1.7, z1), Vector3(0.18, 3.4, 0.24), CREAM)
	k.box("wood", Vector3(63.5, 3.45, z1), Vector3(7.3, 0.18, 0.24), CREAM)
	for e: Array in [[zm - 5.25, 3.4], [zm + 5.25, 3.4]]:              # the two halves of the big door, crossed
		var c := Vector3(x0 - 0.16, 1.85, e[0])
		k.box("planks", c, Vector3(0.08, 3.6, e[1]), RED.darkened(0.12))
		for s: float in [-1.0, 1.0]:
			k.box("wood", c + Vector3(-0.06, 0, 0), Vector3(0.05, 0.16, 4.7), CREAM, Basis(Vector3.RIGHT, s * 0.80))
			k.box("wood", c + Vector3(-0.06, s * 1.72, 0), Vector3(0.05, 0.16, 3.4), CREAM)
	# the roof: two slopes, seen from under too, and the beams that hold it
	var half := (z1 - z0) * 0.5
	var slope := atan2(RIDGE - EAVE, half)
	var l := Vector2(half, RIDGE - EAVE).length() + 0.7
	for s: float in [-1.0, 1.0]:
		var b := Basis(Vector3.RIGHT, s * slope)
		var c := Vector3((x0 + x1) * 0.5, RIDGE, zm) + b * Vector3(0, 0.06, s * l * 0.5)
		k.box("planks", c, Vector3(x1 - x0 + 1.2, 0.12, l), Color("#45403d"), b)
		k.solid(c, Vector3(x1 - x0 + 1.2, 0.16, l), b)
	for x: float in [56.0, 61.0, 66.0, 71.0]:
		k.box("timber", Vector3(x, EAVE - 0.1, zm), Vector3(0.2, 0.24, z1 - z0), Color("#b08a62"))
		for s: float in [-1.0, 1.0]:
			k.box("timber", Vector3(x, 0, zm) + Vector3(0, (EAVE + RIDGE) * 0.5 - 0.15, s * half * 0.5), Vector3(0.18, 0.2, l - 0.8), Color("#b08a62"), Basis(Vector3.RIGHT, s * slope))
	# hay along the back wall, and a rail of old tyres
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	for i in 5:
		for row in 2 if i < 4 else 1:
			var c := Vector3(54.0 + i * 1.25 + row * 0.5, 0.28 + row * 0.5, z0 + 0.62)
			k.rbox("fabric", c, Vector3(1.18, 0.5, 0.72), 0.05, Color("#c9ad5e").darkened(rng.randf() * 0.14), Basis(), 1)
	k.solid(Vector3(56.8, 0.5, z0 + 0.62), Vector3(6.7, 1.0, 0.74))
	k.xf = Transform3D()
	# strings of bulbs under the beams (they come on when the home list is done)
	_bulbs = StandardMaterial3D.new()
	_bulbs.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bulbs.vertex_color_use_as_albedo = true
	_bulbs.vertex_color_is_srgb = true
	_mats["bulbs"] = _bulbs
	var tints: Array[Color] = [Color("#ff5a4d"), Color("#ffd24a"), Color("#5fd38a"), Color("#5aa9ff"), Color("#ff8ad0")]
	var strung := func(a: Vector3, b: Vector3, count: int, sag: float) -> void:
		var last := a
		for i in count + 1:
			var t := float(i) / count
			var p := a.lerp(b, t) - Vector3(0, sag * 4.0 * t * (1.0 - t), 0)
			if i > 0:
				k.cyl("plain", last, p, 0.008, 0.008, Color("#1a1a1a"), 4, false)
			if i > 0 and i < count:
				k.ball("bulbs", p - Vector3(0, 0.06, 0), Vector3.ONE * 0.05, tints[i % tints.size()], 4, 6)
			last = p
	for z: float in [zm - 4.0, zm + 4.0]:
		strung.call(Vector3(x0 + 0.2, y0 + EAVE - 0.3, z), Vector3(x1 - 0.2, y0 + EAVE - 0.3, z), 26, 0.35)
	strung.call(Vector3(x0 - 0.3, y0 + EAVE, z0), Vector3(x0 - 0.3, y0 + RIDGE - 0.2, zm), 9, 0.25)
	strung.call(Vector3(x0 - 0.3, y0 + RIDGE - 0.2, zm), Vector3(x0 - 0.3, y0 + EAVE, z1), 9, 0.25)
	for x: float in [58.0, 70.0]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(x, y0 + EAVE - 0.5, zm)
		lamp.light_color = Color("#ffdcae")
		lamp.light_energy = 4.5
		lamp.omni_range = 15.0
		lamp.light_specular = 0.2
		lamp.light_cull_mask = 0xFFFFF & ~HouseBuild.UP
		add_child(lamp)
		_lights.append(lamp)
		k.cyl("metal", Vector3(x, y0 + EAVE - 0.42, zm), Vector3(x, y0 + EAVE - 0.22, zm), 0.22, 0.05, Color("#26302c"), 14, false)
		k.ball("glow", Vector3(x, y0 + EAVE - 0.42, zm), Vector3.ONE * 0.08, Color("#ffe8c0"), 5, 8)


## The barn's ramps are the street spot's (UrbanSpot): what they're made of and how they collide.
func _ramps() -> void:
	var u := UrbanSpot.new()
	u._make_materials()
	var zm := BARN.get_center().y
	var east := Basis(Vector3.UP, -PI * 0.5)              # (a piece is ridden along its -Z)
	var list := [
		[{"t": "quarter", "h": 1.9, "rad": 2.4, "w": 9.0, "deck": 1.2}, Transform3D(east, Vector3(BARN.end.x - 1.35, LAWN, zm))],
		[{"t": "funbox", "h": 0.85, "top": 2.4, "ramp": 2.0, "w": 3.2, "rail": 0}, Transform3D(east, Vector3(63.0, LAWN, zm - 0.4))],
		[{"t": "wallride", "h": 2.6, "w": 8.0, "angle": 70.0}, Transform3D(Basis(), Vector3(67.5, LAWN, BARN.position.y + 1.2))],
	]
	for e: Array in list:
		var k: UrbanSpot.Kit = u._kit(e[0])
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("surface", "rock")
		if e[0]["t"] == "wallride":
			body.set_meta("wallride", true)
		var mi := MeshInstance3D.new()
		mi.mesh = k.mesh(u._mats)
		body.add_child(mi)
		var faces := PackedVector3Array()
		for s in [UrbanSpot.S.CONCRETE, UrbanSpot.S.WOOD, UrbanSpot.S.METAL]:
			faces.append_array((k.g[s] as TrailRocks.Geo).faces)
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		body.transform = e[1]
		add_child(body)
	u.free()


# ---------------------------------------------------------------- the rest of the yard

func _props(k: HouseKit) -> void:
	# the trampoline, and a step up to it
	k.xf = Transform3D(Basis(), TRAMP)
	var pad := Color("#2f5f8a")
	const SIDES := 28
	for i in SIDES:
		var a := TAU * i / SIDES
		var b := TAU * (i + 1) / SIDES
		var p := Vector3(cos(a), 0, sin(a))
		var q := Vector3(cos(b), 0, sin(b))
		var up := Vector3(0, TRAMP_H, 0)
		k.quad("fabric", p * TRAMP_R + up, q * TRAMP_R + up, q * (TRAMP_R + 0.34) + up, p * (TRAMP_R + 0.34) + up, Vector3.UP, pad)
		k.quad("fabric", p * (TRAMP_R + 0.34) + up, q * (TRAMP_R + 0.34) + up, q * (TRAMP_R + 0.34) + up * 0.86, p * (TRAMP_R + 0.34) + up * 0.86, p, pad.darkened(0.2))
		k.tri("plain", up * 0.98, p * TRAMP_R + up * 0.98, q * TRAMP_R + up * 0.98, Vector3.UP, Vector3.UP, Vector3.UP, Color("#17181b"))
		if i % 4 == 0:
			k.cyl("metal", p * (TRAMP_R + 0.2), p * (TRAMP_R + 0.2) + up * 0.94, 0.028, 0.028, HouseBuild.STEEL, 7)
	k.solid_cyl(Vector3(0, TRAMP_H * 0.5, 0), TRAMP_R + 0.34, TRAMP_H)
	k.box("wood", Vector3(0, TRAMP_H * 0.25, TRAMP_R + 0.62), Vector3(0.9, TRAMP_H * 0.5, 0.5), HouseBuild.OAK)
	var up_b := Basis(Vector3.RIGHT, atan2(TRAMP_H, 1.5))
	k.solid(Vector3(0, TRAMP_H * 0.5 - 0.1, TRAMP_R + 0.34 + 0.72) , Vector3(0.95, 0.2, 1.62), up_b)
	# the goal: posts, a bar, a net you can see through
	k.xf = Transform3D(Basis(), GOAL)
	const W := 3.4
	const H := 2.0
	const D := 1.1
	for s: float in [-1.0, 1.0]:
		k.cyl("paint", Vector3(0, 0, s * W * 0.5), Vector3(0, H, s * W * 0.5), 0.05, 0.05, Color.WHITE, 10)
		k.cyl("paint", Vector3(0, H, s * W * 0.5), Vector3(D, 0, s * W * 0.5), 0.03, 0.03, Color.WHITE, 8)
		k.solid(Vector3(0.05, H * 0.5, s * W * 0.5), Vector3(0.12, H, 0.12))
	k.cyl("paint", Vector3(0, H, -W * 0.5), Vector3(0, H, W * 0.5), 0.05, 0.05, Color.WHITE, 10)
	k.cyl("paint", Vector3(D, 0.03, -W * 0.5), Vector3(D, 0.03, W * 0.5), 0.03, 0.03, Color.WHITE, 8)
	for i in 14:
		var z := -W * 0.5 + W * (i + 0.5) / 14.0
		k.cyl("plain", Vector3(0, H, z), Vector3(D, 0, z), 0.006, 0.006, Color("#e8e8e4"), 4, false)
	for i in 8:
		var t := (i + 0.5) / 8.0
		k.cyl("plain", Vector3(D * t, H * (1.0 - t), -W * 0.5), Vector3(D * t, H * (1.0 - t), W * 0.5), 0.006, 0.006, Color("#e8e8e4"), 4, false)
	k.solid(Vector3(D * 0.5 + 0.05, H * 0.5, 0), Vector3(0.05, Vector2(H, D).length(), W), Basis(Vector3.BACK, atan2(D, H)))
	k.xf = Transform3D()
	# straw bales on the outside of the loop's far berm and by the pump track
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	for a: float in [-0.9, -0.45, 0.0, 0.45, 0.9]:
		var p := Vector3(79.0 + cos(a) * 15.6, LAWN + 0.3, 46.0 + sin(a) * 15.6)
		k.rbox("fabric", p, Vector3(0.75, 0.6, 1.5), 0.06, Color("#c9ad5e").darkened(rng.randf() * 0.15), Basis(Vector3.UP, -a), 1)
		k.xf = Transform3D(Basis(Vector3.UP, -a), p)
		k.solid(Vector3.ZERO, Vector3(0.75, 0.6, 1.5))
		k.xf = Transform3D()


## Posts and boards; the words are Label3Ds (they change).
func _signs(k: HouseKit) -> void:
	# over the loop's start line, on the hill
	var gate := Vector3(GATE_X, LAWN + 3.1, 36.0)
	for s: float in [-1.0, 1.0]:
		k.box("timber", Vector3(gate.x, LAWN + 3.1, gate.z + s * 2.35), Vector3(0.2, 6.2, 0.2), Color("#b08a62"))
		k.solid(Vector3(gate.x, LAWN + 3.1, gate.z + s * 2.35), Vector3(0.2, 6.2, 0.2))
	k.box("paint", gate + Vector3(0, 2.75, 0), Vector3(0.1, 0.72, 4.9), Color("#1d1a17"))
	for i in 12:                                          # a checkered strip under it, and across the ground
		for r in 2:
			var c := Color.WHITE if (i + r) % 2 == 0 else Color("#141414")
			k.box("paint", gate + Vector3(-0.06, 2.30 - r * 0.12, -2.2 + i * 0.4), Vector3(0.02, 0.12, 0.4), c)
			k.box("paint", gate + Vector3(-0.15 + r * 0.3, 0.008, -1.6 + (i + 0.5) * 3.2 / 12.0), Vector3(0.3, 0.012, 3.2 / 12.0), c)
	_text("gate", gate + Vector3(-0.07, 2.75, 0), Basis(Vector3.UP, -PI * 0.5), 150, CREAM)
	# the pump track's line
	var pl := track_xf("pump", 1.75)
	for i in 8:
		for r in 2:
			var c := Color.WHITE if (i + r) % 2 == 0 else Color("#141414")
			k.xf = pl
			k.box("paint", Vector3(-0.96 + i * 0.274, 0.012, -0.12 + r * 0.24), Vector3(0.274, 0.014, 0.24), c)
	k.xf = Transform3D()
	_board(k, "pump", Vector3(10.6, LAWN, 20.8), deg_to_rad(215.0), 2.3, 1.15)
	_board(k, "loop", Vector3(-13.6, LAWN, 31.6), deg_to_rad(155.0), 2.3, 1.15)
	_board(k, "list", BOARD, deg_to_rad(228.0), 1.62, 1.62, 0.32)
	# the arch over the road
	road.assign(HouseBuild.track())
	var at := road[47]
	var d := road[50] - road[44]
	arch = Transform3D(Basis.looking_at(Vector3(d.x, 0, d.z).normalized()), at)
	k.xf = arch
	for s: float in [-1.0, 1.0]:
		k.box("timber", Vector3(s * 2.5, 2.1, 0), Vector3(0.26, 4.2, 0.26), Color("#b08a62"))
		k.solid(Vector3(s * 2.5, 2.1, 0), Vector3(0.26, 4.2, 0.26))
		k.box("timber", Vector3(s * 2.05, 3.75, 0), Vector3(1.2, 0.14, 0.14), Color("#b08a62"), Basis(Vector3.BACK, s * -0.7))
	k.box("timber", Vector3(0, 4.25, 0), Vector3(5.9, 0.24, 0.24), Color("#b08a62"))
	k.box("planks", Vector3(0, 3.62, 0), Vector3(3.3, 0.86, 0.08), Color("#3a2a1e"))
	k.xf = Transform3D()
	_text("arch", arch * Vector3(0, 3.79, 0.06), arch.basis, 104, CREAM)
	_text("arch_map", arch * Vector3(0, 3.40, 0.06), arch.basis, 70, Color("#f08a80"))
	_text("arch_back", arch * Vector3(0, 3.62, -0.06), arch.basis * Basis(Vector3.UP, PI), 130, CREAM)
	# finger posts where the road leaves the drive
	var post := Vector3(1.6, LAWN, 21.6)
	k.box("timber", post + Vector3(0, 1.15, 0), Vector3(0.13, 2.3, 0.13), Color("#b08a62"))
	k.solid(post + Vector3(0, 1.15, 0), Vector3(0.13, 2.3, 0.13))
	for e: Array in [["f_loop", 2.05, Vector3(-9.0, 0, 34.0)], ["f_trails", 1.72, road[30]], ["f_barn", 1.39, Vector3(52, 0, 13)]]:
		var to := (e[2] as Vector3) - post
		var yaw := atan2(-to.x, -to.z) + PI * 0.5         # (the board's long way, +X or -X, points there)
		var right := (Basis(Vector3.UP, yaw) * Vector3.RIGHT).dot(Vector3(to.x, 0, to.z)) > 0.0
		var b := Basis(Vector3.UP, yaw)
		var s := 1.0 if right else -1.0
		# read from the house side
		if (b * Vector3.BACK).z > 0.0:
			b = b * Basis(Vector3.UP, PI)
			s = -s
		var c := post + Vector3(0, e[1], 0) + b * Vector3(s * 0.55, 0, 0.09)
		k.box("wood", c, Vector3(1.25, 0.25, 0.035), CREAM, b)
		k.tri("wood", c + b * Vector3(s * 0.625, 0.125, 0.017), c + b * Vector3(s * 0.625, -0.125, 0.017), c + b * Vector3(s * 0.80, 0, 0.017), b.z, b.z, b.z, CREAM)
		k.tri("wood", c + b * Vector3(s * 0.625, 0.125, -0.017), c + b * Vector3(s * 0.625, -0.125, -0.017), c + b * Vector3(s * 0.80, 0, -0.017), -b.z, -b.z, -b.z, CREAM)
		_text(e[0], c + b * Vector3(0, 0, 0.022), b, 46, Color("#2b2522"))


## A board on two posts, read from the side its +Z faces; `lean`: how far it leans back (a chalkboard).
func _board(k: HouseKit, key: String, at: Vector3, yaw: float, w: float, h: float, lean := 0.0) -> void:
	k.xf = Transform3D(Basis(Vector3.UP, yaw), at)
	if lean > 0.0:                                        # an A-frame on the ground
		for s: float in [-1.0, 1.0]:
			k.box("wood", Vector3(0, h * 0.5 + 0.06, s * 0.27), Vector3(w + 0.12, h + 0.12, 0.05), HouseBuild.OAK, Basis(Vector3.RIGHT, -s * 0.24))
		k.solid(Vector3(0, h * 0.5, 0), Vector3(w + 0.12, h, 0.7))
		for s: float in [-1.0, 1.0]:                      # the same on both sides
			var b := Basis(Vector3.UP, 0.0 if s > 0.0 else PI) * Basis(Vector3.RIGHT, -0.24)
			k.box("paint", Vector3(0, h * 0.5 + 0.08, s * 0.302), Vector3(w, h, 0.01), Color("#2c3f38"), b)
			_text(key if s > 0.0 else key + "_back", k.xf * (Vector3(0, h * 0.5 + 0.08, s * 0.302) + b * Vector3(-w * 0.5 + 0.12, 0, 0.012)), k.xf.basis * b, 30, CREAM)
	else:
		for s: float in [-1.0, 1.0]:
			k.box("timber", Vector3(s * (w * 0.5 - 0.1), 0.95, -0.06), Vector3(0.11, 1.9, 0.11), Color("#b08a62"))
		k.box("planks", Vector3(0, 1.5, 0), Vector3(w, h, 0.05), Color("#3a2a1e"))
		k.solid(Vector3(0, 1.0, 0), Vector3(w, 2.0, 0.16))
		_text(key, k.xf * Vector3(0, 1.5, 0.032), k.xf.basis, 72, CREAM)
	k.xf = Transform3D()


func _text(key: String, at: Vector3, b: Basis, px: int, col: Color) -> void:
	var l := Label3D.new()
	l.font = UiStyle.heavy_font()
	l.font_size = px * 2
	l.pixel_size = 0.0021
	l.modulate = col
	l.outline_size = 0
	l.double_sided = false
	l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	l.visibility_range_end = 70.0
	l.transform = Transform3D(b, at)
	add_child(l)
	_labels[key] = l


## Split rails round the whole property. You can lean on it but not leave.
func _fence(k: HouseKit) -> void:
	var n := 200
	var wood := Color("#8d6c4a")
	var last := Vector3.ZERO
	for i in n + 1:
		var a := TAU * i / n
		var p := Vector3(cos(a) * EDGE, 0, 4.0 + sin(a) * EDGE)
		p.y = LAWN + HouseBuild.ground(p.x, p.z)
		if i > 0:
			k.box("timber", p + Vector3(0, 0.55, 0), Vector3(0.12, 1.15, 0.12), wood, Basis(Vector3.UP, -a))
			var d := p - last
			var b := Basis.looking_at(d.normalized())
			for y: float in [0.45, 0.88]:
				k.box("timber", (p + last) * 0.5 + Vector3(0, y, 0), Vector3(0.05, 0.11, d.length()), wood.lightened(0.05), b)
			k.solid((p + last) * 0.5 + Vector3(0, 4.0, 0), Vector3(0.3, 10.0, d.length() + 0.1), b)
		last = p


func _ball() -> void:
	ball = RigidBody3D.new()
	ball.name = "Ball"
	ball.collision_layer = 0
	ball.collision_mask = 1
	ball.mass = 0.5
	ball.linear_damp = 0.35
	ball.angular_damp = 0.8
	ball.continuous_cd = true
	ball.physics_material_override = PhysicsMaterial.new()
	ball.physics_material_override.bounce = 0.62
	ball.physics_material_override.friction = 0.6
	var cs := CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 0.17
	cs.shape = sp
	ball.add_child(cs)
	var k := HouseKit.new()
	k.ball("paint", Vector3.ZERO, Vector3.ONE * 0.17, Color("#f4f1ea"), 10, 16)
	for i in 12:                                          # its dark patches
		var y := 1.0 - 2.0 * (i + 0.5) / 12.0
		var a := i * 2.39996
		var d := Vector3(cos(a) * sqrt(1.0 - y * y), y, sin(a) * sqrt(1.0 - y * y))
		k.cyl("plain", d * 0.155, d * 0.1735, 0.052, 0.045, Color("#1c1c1f"), 5)
	var mi := MeshInstance3D.new()
	mi.mesh = k.mesh(_mats)
	ball.add_child(mi)
	ball.position = BALL_AT
	add_child(ball)


# ---------------------------------------------------------------- what's written up

func _load() -> void:
	var c := ConfigFile.new()
	c.load(SAVE)
	for e: Array in LIST:
		if bool(c.get_value("done", e[0], false)):
			done[e[0]] = true
	best_air = float(c.get_value("best", "air", 0.0))


func _best(key: String) -> float:
	var c := ConfigFile.new()
	c.load(SAVE)
	return float(c.get_value("best", "%s_%s" % [key, "mx" if _mx() else "bike"], 0.0))


func _keep(section: String, key: String, v: Variant) -> void:
	var c := ConfigFile.new()
	c.load(SAVE)
	c.set_value(section, key, v)
	c.save(SAVE)


func _mx() -> bool:
	return bike != null and not bike.moto.is_empty()


static func clock(t: float) -> String:
	return "%.2f s" % t if t < 60.0 else "%d:%05.2f" % [int(t / 60.0), fmod(t, 60.0)]


func _write_boards() -> void:
	var on := " on the MX" if _mx() else ""
	for t in tracks:
		var b := _best(t["key"])
		var more := "\nLongest jump %.1f m" % best_air if t["key"] == "loop" and best_air > 0.0 else ""
		(_labels[t["key"]] as Label3D).text = "%s\n%s%s" % [String(t["title"]).to_upper(),
			("Best%s  %s" % [on, clock(b)]) if b > 0.0 else "No time yet%s" % on, more]
	(_labels["gate"] as Label3D).text = "THE LOOP"
	(_labels["arch"] as Label3D).text = "TO THE TRAILS"
	(_labels["arch_map"] as Label3D).text = map_name
	(_labels["arch_back"] as Label3D).text = "HOME"
	(_labels["f_loop"] as Label3D).text = "THE LOOP"
	(_labels["f_trails"] as Label3D).text = "TRAILS"
	(_labels["f_barn"] as Label3D).text = "BARN RAMPS"
	var lines := ["HOME LIST   %d / %d" % [done.size(), LIST.size()], ""]
	for e: Array in LIST:
		var what: String = e[1]
		if what.contains("%d"):
			what = what % (PUMP_PAR if e[0] == "pump" else LOOP_PAR)
		lines.append("%s  %s" % ["[x]" if done.has(e[0]) else "[  ]", what])
	for key: String in ["list", "list_back"]:
		var l: Label3D = _labels[key]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.font = UiStyle.caps_font()
		l.font_size = 54
		l.line_spacing = 14.0
		l.text = "\n".join(lines)


func set_map(title: String) -> void:
	map_name = title
	_write_boards()


## Something on the home list, done (once).
func tick_off(key: String) -> void:
	if done.has(key):
		return
	done[key] = true
	_keep("done", key, true)
	_write_boards()
	var what := ""
	for e: Array in LIST:
		if e[0] == key:
			what = e[1]
	if what.contains("%d"):
		what = what % (PUMP_PAR if key == "pump" else LOOP_PAR)
	say("%s   %d / %d" % [what, done.size(), LIST.size()] if done.size() < LIST.size() else "Home list done! The barn's lit up", true)
	_light_up()


func _light_up() -> void:
	var all := done.size() >= LIST.size()
	_bulbs.albedo_color = Color.WHITE if all else Color(0.42, 0.42, 0.42)


# ---------------------------------------------------------------- on the screen

func _ui_build() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 5
	add_child(_ui)
	var root := Control.new()
	root.theme = UiStyle.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(root)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.offset_top = 22
	col.add_theme_constant_override("separation", 12)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	_lap_box = PanelContainer.new()
	_lap_box.add_theme_stylebox_override("panel", UiStyle.glass(18.0, 6.0))
	_lap_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_lap_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_lap_box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", -2)
	_lap_box.add_child(v)
	_lap_text = UiStyle.slanted("", 32, UiStyle.CREAM)
	_lap_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lap_text.custom_minimum_size.x = 170
	v.add_child(_lap_text)
	_lap_best = UiStyle.caption("", 12)
	_lap_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_lap_best)
	_note = PanelContainer.new()
	_note.add_theme_stylebox_override("panel", UiStyle.sticker(UiStyle.STICKER_INK, 18.0, 4.0, 0.0))
	_note.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_note)
	_note_text = UiStyle.slanted("", 24, UiStyle.CREAM)
	_note.add_child(_note_text)
	_lap_box.hide()
	_note.hide()


## A line at the top of the screen for a moment; `big`: something achieved (gold).
func say(what: String, big := false) -> void:
	_note_text.text = what.to_upper()
	_note_text.add_theme_color_override("font_color", Color("#f3c64b") if big else UiStyle.CREAM)
	_note_t = 4.0 if big else 2.6


func _ui_frame(dt: float, on: bool) -> void:
	_ui.visible = on
	_note_t -= dt
	_note.visible = _note_t > 0.0
	_note.modulate.a = clampf(_note_t * 3.0, 0.0, 1.0)
	_lap_box.visible = not lap.is_empty()
	if not lap.is_empty():
		_lap_text.text = clock(lap["t"])
		var b := float(lap["best"])
		_lap_best.text = ("%s   BEST %s" % [String(lap["track"]["title"]).to_upper(), clock(b).to_upper()]) if b > 0.0 else String(lap["track"]["title"]).to_upper()


# ---------------------------------------------------------------- sound

func _sounds() -> void:
	# a cow bell: two dull partials of a folded sheet of iron
	const RATE := 22050
	var n := int(RATE * 0.5)
	var data := PackedByteArray()
	data.resize(n * 2)
	for s in n:
		var t := float(s) / RATE
		var v := (signf(sin(TAU * 540.0 * t)) * 0.5 + signf(sin(TAU * 800.0 * t)) * 0.4) * exp(-t * 15.0) + sin(TAU * 540.0 * t) * 0.3 * exp(-t * 6.0)
		data.encode_s16(s * 2, int(clampf(v * minf(t * 1500.0, 1.0) * 0.5, -1.0, 1.0) * 16000.0))
	_bell = AudioStreamPlayer3D.new()
	_bell.stream = House._wav(data, RATE, false)
	_bell.unit_size = 5.0
	_bell.max_distance = 60.0
	add_child(_bell)


func bell(at: Vector3) -> void:
	_bell.position = at
	_bell.pitch_scale = randf_range(0.82, 1.2)
	_bell.volume_db = linear_to_db(maxf(house.volume, 0.0001)) - 8.0
	_bell.play()


# ---------------------------------------------------------------- riding round it (from House)

## You got on (or were put back): whatever lap or jump there was is over.
func fresh() -> void:
	lap = {}
	_clean = 0
	_land = {}
	_air_from = Vector3.INF
	for t in tracks:
		t["i"] = -1


func frame(dt: float, riding: bool, ui: bool) -> void:
	_ui_frame(dt, ui)
	var me := house.to_local(bike.global_position if riding else house.walker.global_position)
	_cows(dt, me, riding)
	if riding:
		var out := arch.affine_inverse() * me
		if absf(out.x) < 2.6 and out.z < -0.4 and out.z > -4.0 and out.y < 5.0 and bike.fwd_speed > 0.5 and not bike.is_crashed:
			off_to_trails.emit()


## The nearest station of a track to p: [station, m off its middle].
func _near(t: Dictionary, p: Vector3) -> Array:
	var n: int = t["n"]
	var was: int = t["i"]
	var best := INF
	var at := 0
	if was >= 0:                                          # (still on it: only round where it was)
		for i in range(was - 14, was + 15):
			var q := mid(t, i)
			var d := Vector2(q.x - p.x, q.z - p.z).length_squared()
			if d < best:
				best = d
				at = posmod(i, n)
		if sqrt(best) < float(t["half"]) + 2.0:
			return [at, sqrt(best)]
		best = INF
	for i in range(0, n, 12):
		var q := mid(t, i)
		var d := Vector2(q.x - p.x, q.z - p.z).length_squared()
		if d < best:
			best = d
			at = i
	var c := at
	for i in range(c - 12, c + 13):
		var q := mid(t, i)
		var d := Vector2(q.x - p.x, q.z - p.z).length_squared()
		if d < best:
			best = d
			at = posmod(i, n)
	return [at, sqrt(best)]


## Every physics step while you ride here: laps, jumps, the ball.
func ride_step(dt: float) -> void:
	var p := house.to_local(bike.global_position)
	if bike.is_crashed:
		if not lap.is_empty() or not _land.is_empty():
			fresh()
		return
	for t in tracks:
		if not (t["box"] as AABB).grow(4.0).has_point(p):
			t["i"] = -1
			continue
		var near := _near(t, p)
		var on: bool = near[1] < float(t["half"]) + 1.3
		var was: int = t["i"]
		t["i"] = near[0] if on else -1
		if on and was >= 0:
			_lap_step(t, was, near[0])
	if not lap.is_empty():
		lap["t"] += dt
		lap["off"] = 0.0 if int(lap["track"]["i"]) >= 0 else float(lap["off"]) + dt
		if float(lap["off"]) > 2.0 or float(lap["t"]) > 240.0:
			lap = {}
	_jump_step(dt, p)
	_kick(bike.global_position + bike.linear_velocity * 0.03, bike.linear_velocity, 1.05, 1.25)
	if BARN.has_point(Vector2(p.x, p.z)) and p.x > BARN.end.x - 3.4 and p.y > LAWN + 1.75 and bike.since_ground < 0.1:
		tick_off("barn")


func _lap_step(t: Dictionary, was: int, now: int) -> void:
	var n: int = t["n"]
	var gate := roundi(float(t["gate"]) / float(t["len"]) * n)
	var a := posmod(was - gate, n)
	var b := posmod(now - gate, n)
	var step := wrapi(b - a, -(n / 2), n - n / 2)         # (n can be odd)
	if not lap.is_empty() and is_same(lap["track"], t):
		lap["prog"] = int(lap["prog"]) + step
	if step > 0 and b < a:                                # over the line, the right way
		if not lap.is_empty() and is_same(lap["track"], t) and int(lap["prog"]) > n * 0.94:
			_lap_done(t, lap["t"])
		lap = {"track": t, "t": 0.0, "prog": b, "off": 0.0, "best": _best(t["key"])}
		if t["key"] == "loop":
			_clean = 0


func _lap_done(t: Dictionary, time: float) -> void:
	var key: String = t["key"]
	var b := _best(key)
	var new := b <= 0.0 or time < b
	say("%s  %s%s" % [t["title"], clock(time), "   new best" if new and b > 0.0 else ""], new and b > 0.0)
	if new:
		_keep("best", "%s_%s" % [key, "mx" if _mx() else "bike"], snappedf(time, 0.01))
		_write_boards()
	if time < (PUMP_PAR if key == "pump" else LOOP_PAR):
		tick_off(key)


## Jumps: how far, and over which of the loop's three.
func _jump_step(dt: float, p: Vector3) -> void:
	var up := bike.since_ground > 0.06
	var loop: Dictionary = tracks[0]
	var s := int(loop["i"]) * float(loop["len"]) / int(loop["n"]) if int(loop["i"]) >= 0 else -1.0
	if up:
		_air_t += dt
	else:
		if _air_from != Vector3.INF and _air_t > 0.35:
			_land = {"d": Vector2(p.x - _air_from.x, p.z - _air_from.z).length(), "from": _air_s, "to": s, "t": 0.5}
		_air_from = p
		_air_s = s
		_air_t = 0.0
	if _land.is_empty():
		return
	_land["t"] = float(_land["t"]) - dt
	if float(_land["t"]) > 0.0:
		return
	var l := _land                                        # ridden away: it counts
	_land = {}
	var d: float = l["d"]
	for i in jumps.size():
		var j := jumps[i]
		if float(l["from"]) >= 0.0 and float(l["from"]) < float(j["lip"]) + 2.5 and float(l["from"]) > float(j["lip"]) - 3.0 and float(l["to"]) > float(j["land"]) - 0.6:
			_clean = i + 1 if _clean == i else 0
			if _clean == 3:
				tick_off("jumps")
			elif _clean > 0:
				say("%d of 3 cleared" % _clean)
	if d > best_air + 0.05 and d > 4.0:
		var had := best_air > 0.0
		best_air = d
		_keep("best", "air", snappedf(d, 0.1))
		_write_boards()
		if had and _note_t < 1.5:
			say("Longest jump here   %.1f m" % d, true)
	if d >= 8.0:
		tick_off("air")


## The ball: kicked by whoever runs or rides into it, a goal when it's in.
func _kick(at: Vector3, v: Vector3, reach: float, power: float) -> void:
	var to := ball.global_position - at
	var flat := Vector3(to.x, 0, to.z)
	if to.y > 0.9 or to.y < -1.6 or flat.length() > reach:
		return
	var d := flat.normalized()
	var push := Vector3(v.x, 0, v.z).dot(d) * power - ball.linear_velocity.dot(d)
	if push > 0.3:
		ball.apply_central_impulse((d * push + Vector3.UP * minf(push * 0.32, 3.0)) * ball.mass)


func walk_step(_dt: float) -> void:
	var w := house.walker
	_kick(w.global_position, w.velocity, 0.52, 1.7)
	var l := house.to_local(w.global_position) - TRAMP
	w.spring = Vector2(l.x, l.z).length() < TRAMP_R + 0.1 and l.y < TRAMP_H + 0.25


func ball_step(dt: float) -> void:
	var g := ball.position - GOAL
	if _goal_t > 0.0:
		_goal_t -= dt
		if _goal_t <= 0.0:
			_ball_home()
	elif g.x > 0.1 and g.x < 1.2 and absf(g.z) < 1.65 and g.y < 1.9:
		_goal_t = 2.0
		say("Goal!", true)
		tick_off("goal")
	elif ball.position.y < LAWN - 3.0 or Vector2(ball.position.x, ball.position.z - 4.0).length() > EDGE - 2.0:
		_ball_home()


func _ball_home() -> void:
	ball.linear_velocity = Vector3.ZERO
	ball.angular_velocity = Vector3.ZERO
	ball.position = BALL_AT
	ball.reset_physics_interpolation()


## The cows trot off when you come close on the bike (or run at one), bells and all.
func _cows(dt: float, me: Vector3, riding: bool) -> void:
	_bell_t -= dt
	var close := 7.0 if riding and bike.speed > 1.5 else (2.2 if not riding and house.walker.velocity.length() > 3.2 else 0.0)
	for c in house.cows:
		var n: Node3D = c["n"]
		var left := float(c["run"])
		var to := n.position - me
		to.y = 0.0
		if close > 0.0 and to.length() < close and absf(n.position.y - me.y) < 3.0:
			if left <= 0.0:
				house.cow_play(c, "Armature|Run")
				if riding:
					tick_off("cow")
			left = 2.4
			c["dir"] = to.normalized().rotated(Vector3.UP, 0.35 * float(c["turn"]))
		if left <= 0.0:
			continue
		left -= dt
		c["run"] = left
		var d: Vector3 = c["dir"]
		var p := n.position + d * dt * 5.2 * clampf(left * 1.5, 0.15, 1.0)
		if Vector2(p.x, p.z - 4.0).length() > EDGE - 5.0 or not clear_at(p.x, p.z):
			c["dir"] = d.rotated(Vector3.UP, 2.2 * dt * 3.0 * float(c["turn"]))      # (round the tracks and the fence, not over them)
		p.y = LAWN + HouseBuild.ground(p.x, p.z)
		n.position = p
		n.rotation.y = lerp_angle(n.rotation.y, atan2(-d.x, -d.z), 1.0 - exp(-6.0 * dt))
		if _bell_t <= 0.0:
			_bell_t = randf_range(0.18, 0.4)
			bell(n.position + Vector3.UP)
		if left <= 0.0:
			house.cow_rest(c)
