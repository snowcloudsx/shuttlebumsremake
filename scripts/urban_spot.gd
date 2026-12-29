class_name UrbanSpot
extends Node3D
## Urban spot (user request): a flat concrete street spot off the map, built only from pieces
## (no dirt to move): concrete ledges, stair sets with handrails, rails, banks, manual pads,
## jersey barriers, plazas, wooden kickers / quarter pipes / fun boxes / wallrides, street
## furniture and buildings round the edge. UrbanEditor (B while you're here) moves them.
##
## It sits off the map like the physics park (x = -700, y = -80: below the terrain's edge so the
## camera / audio ignore the terrain; falling off trips main.gd's reset below y = -120).
##
## Pieces are plain dictionaries {"t": key, "x", "y", "z" (local metres), "r" (yaw degrees),
## plus that piece's params}, saved as JSON in user://urban_spot.json. Each piece is its own
## StaticBody3D (meta "urban_i" = its index) so the editor can pick, move and rebuild one at a time.
## Local piece frame: you ride along -Z ("forward"); ramps rise toward -Z; long things (ledges,
## rails, benches) run along X.
##
## main.gd: urban = UrbanSpot.new(); urban.bike = bike; add_child(urban); urban.build();
##          test_requested(xf) -> ride from xf; editor_toggled(on).

signal test_requested(xf: Transform3D)
signal editor_toggled(on: bool)

const ORIGIN := Vector3(-700.0, -80.0, 0.0)
const HALF := 110.0                    # floor half size (m)
const SAVE_PATH := "user://urban_spot.json"
const SAVE_VERSION := 1
const RISE := 0.17                     # stair step height (m)
const RUN := 0.33                      # stair tread depth (m)

const CONCRETE := Color(0.64, 0.63, 0.60)
const CONCRETE_DARK := Color(0.52, 0.51, 0.49)
const WOOD := Color(0.76, 0.59, 0.40)
const WOOD_DARK := Color(0.50, 0.37, 0.24)
const METAL := Color(0.33, 0.35, 0.38)
const PAINT := Color(0.86, 0.70, 0.18)
const RED_PAINT := Color(0.66, 0.16, 0.12)
const GLASS := Color(0.15, 0.19, 0.24)
const SOIL := Color(0.25, 0.20, 0.15)
const GREEN := Color(0.27, 0.40, 0.13)
const ASPHALT := Color(0.24, 0.24, 0.25)
const WALLS := [Color(0.58, 0.31, 0.22), Color(0.70, 0.68, 0.63), Color(0.44, 0.47, 0.50), Color(0.78, 0.70, 0.55)]

## Surfaces: each gets its own material (texture); PLAIN never collides (windows, paint, soil).
enum S { CONCRETE, WOOD, METAL, PLAIN }

## key -> [title, group, {param: [default, min, max, step, label]}]
const CATALOG := {
	"ledge": ["Ledge", "Street", {"len": [4.0, 1.0, 16.0, 0.5, "Length"], "h": [0.45, 0.15, 1.2, 0.05, "Height"], "d": [0.5, 0.3, 2.0, 0.1, "Depth"]}],
	"manual_pad": ["Manual pad", "Street", {"len": [5.0, 2.0, 16.0, 0.5, "Length"], "h": [0.25, 0.1, 0.6, 0.05, "Height"], "d": [2.0, 1.0, 5.0, 0.25, "Width"]}],
	"stairs": ["Stair set", "Street", {"steps": [6, 2, 16, 1, "Steps"], "w": [4.0, 1.0, 12.0, 0.5, "Width"], "rails": [2, 0, 3, 1, "Rails (0 none 1 mid 2 sides 3 all)"], "top": [2.0, 0.0, 8.0, 0.5, "Top landing"]}],
	"hubba": ["Hubba ledge", "Street", {"steps": [6, 2, 16, 1, "Steps"], "w": [4.0, 2.0, 12.0, 0.5, "Width"], "top": [2.0, 0.0, 8.0, 0.5, "Top landing"]}],
	"rail": ["Flat rail", "Street", {"len": [5.0, 1.5, 16.0, 0.5, "Length"], "h": [0.4, 0.2, 1.0, 0.05, "Height"]}],
	"bank": ["Bank", "Street", {"len": [3.0, 1.0, 10.0, 0.25, "Length"], "h": [1.0, 0.3, 3.0, 0.1, "Height"], "w": [4.0, 1.0, 16.0, 0.5, "Width"]}],
	"plaza": ["Plaza block", "Street", {"w": [10.0, 2.0, 40.0, 0.5, "Width"], "d": [8.0, 2.0, 40.0, 0.5, "Depth"], "h": [1.02, 0.17, 4.0, 0.17, "Height"]}],
	"barrier": ["Jersey barrier", "Street", {"len": [4.0, 2.0, 12.0, 0.5, "Length"]}],
	"curb": ["Curb", "Street", {"len": [6.0, 1.0, 20.0, 0.5, "Length"], "h": [0.15, 0.08, 0.3, 0.01, "Height"]}],
	"kicker": ["Kicker", "Wood", {"h": [0.6, 0.2, 2.0, 0.05, "Height"], "len": [1.4, 0.6, 4.0, 0.1, "Length"], "w": [1.6, 0.8, 6.0, 0.2, "Width"]}],
	"quarter": ["Quarter pipe", "Wood", {"h": [1.6, 0.5, 3.5, 0.1, "Height"], "rad": [2.0, 1.0, 4.0, 0.1, "Radius"], "w": [4.0, 1.2, 12.0, 0.4, "Width"], "deck": [1.2, 0.6, 3.0, 0.1, "Deck"]}],
	"funbox": ["Fun box", "Wood", {"h": [0.6, 0.3, 1.5, 0.05, "Height"], "top": [2.4, 0.6, 8.0, 0.2, "Top"], "ramp": [1.6, 0.8, 4.0, 0.1, "Ramps"], "w": [2.4, 1.2, 8.0, 0.2, "Width"], "rail": [1, 0, 1, 1, "Rail on top"]}],
	"wallride": ["Wallride", "Wood", {"h": [2.2, 1.0, 4.0, 0.1, "Height"], "w": [4.0, 1.5, 10.0, 0.5, "Width"], "angle": [75.0, 50.0, 90.0, 5.0, "Angle"]}],
	"spine": ["Spine", "Wood", {"h": [1.0, 0.4, 2.5, 0.1, "Height"], "len": [1.6, 0.8, 4.0, 0.1, "Ramp length"], "w": [3.0, 1.2, 8.0, 0.2, "Width"]}],
	"bench": ["Bench", "Furniture", {"len": [1.8, 1.0, 4.0, 0.2, "Length"]}],
	"picnic": ["Picnic table", "Furniture", {}],
	"planter": ["Planter", "Furniture", {"w": [2.0, 1.0, 8.0, 0.5, "Width"], "d": [2.0, 1.0, 8.0, 0.5, "Depth"], "h": [0.5, 0.3, 1.0, 0.05, "Height"]}],
	"building": ["Building", "Buildings", {"w": [16.0, 4.0, 60.0, 1.0, "Width"], "d": [12.0, 4.0, 60.0, 1.0, "Depth"], "h": [12.0, 3.2, 40.0, 0.8, "Height"], "col": [0, 0, 3, 1, "Colour"]}],
}
const GROUPS := ["Street", "Wood", "Furniture", "Buildings"]

var bike: Node3D
var editor: UrbanEditor
var pieces: Array = []
## "" = the street spot; else a real city (urban_city.gd) under the pieces, saved separately.
var city := ""
var half := HALF
var _city: UrbanCity
var spawn := {"x": -4.5, "y": 1.02, "z": -26.0, "r": 180.0}
var _nodes: Array = []                 # StaticBody3D per piece, parallel to pieces
var _mats: Array = []                  # Material per S
var _hint: Label
var _active := false


static func param(d: Dictionary, key: String) -> float:
	if d.has(key):
		return float(d[key])
	var spec: Dictionary = CATALOG[d["t"]][2]
	return float(spec[key][0]) if spec.has(key) else 0.0


static func new_piece(key: String, pos: Vector3, yaw: float) -> Dictionary:
	var d := {"t": key, "x": pos.x, "y": pos.y, "z": pos.z, "r": yaw}
	var spec: Dictionary = CATALOG[key][2]
	for p: String in spec:
		d[p] = spec[p][0]
	return d


func build() -> void:
	var t0 := Time.get_ticks_msec()
	name = "UrbanSpot"
	_make_materials()
	if city != "" and UrbanCity.exists(city):
		_city = UrbanCity.new()
		add_child(_city)
		_city.position = ORIGIN
		_city.build(city, _mats[S.CONCRETE])
		half = _city.half
	else:
		city = ""
		_floor()
	if not _load():
		_default_layout()
	for i in pieces.size():
		_nodes.append(null)
		_rebuild(i)
	_build_hint()
	editor = UrbanEditor.new()
	editor.spot = self
	add_child(editor)
	print("urban spot: %d pieces, %d ms" % [pieces.size(), Time.get_ticks_msec() - t0])


## Where R / Ride put you: the spot's start.
func start_xf() -> Transform3D:
	var b := Basis(Vector3.UP, deg_to_rad(float(spawn["r"])))
	return Transform3D(b, ORIGIN + Vector3(float(spawn["x"]), float(spawn["y"]) + 0.05, float(spawn["z"])))


## The rider is at the spot (not the trail world).
func rider_here() -> bool:
	return _active


# ------------------------------------------------------------------ pieces

func piece_xf(d: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(float(d["r"]))),
		ORIGIN + Vector3(float(d["x"]), float(d["y"]), float(d["z"])))


func add_piece(d: Dictionary) -> int:
	pieces.append(d)
	_nodes.append(null)
	_rebuild(pieces.size() - 1)
	return pieces.size() - 1


func remove_piece(i: int) -> void:
	if i < 0 or i >= pieces.size():
		return
	if _nodes[i]:
		(_nodes[i] as Node).queue_free()
	pieces.remove_at(i)
	_nodes.remove_at(i)
	for k in range(i, _nodes.size()):
		if _nodes[k]:
			(_nodes[k] as Node).set_meta("urban_i", k)


## Moves a piece without rebuilding its mesh (dragging).
func move_piece(i: int) -> void:
	if _nodes[i]:
		(_nodes[i] as Node3D).global_transform = piece_xf(pieces[i])


## Rebuilds piece i after its params changed.
func refresh(i: int) -> void:
	_rebuild(i)


## Replaces every piece (undo, reset).
func set_all(list: Array) -> void:
	for n in _nodes:
		if n:
			(n as Node).queue_free()
	pieces = list
	_nodes.clear()
	for i in pieces.size():
		_nodes.append(null)
		_rebuild(i)


func reset_default() -> void:
	pieces = []
	_default_layout()
	set_all(pieces)


func piece_node(i: int) -> Node3D:
	return _nodes[i] if i >= 0 and i < _nodes.size() else null


## Just the look of a piece (the editor's placing ghost).
func visual(d: Dictionary) -> MeshInstance3D:
	var k := _kit(d)
	var mi := MeshInstance3D.new()
	mi.mesh = k.mesh(_mats)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _rebuild(i: int) -> void:
	if _nodes[i]:
		(_nodes[i] as Node).queue_free()
	var d: Dictionary = pieces[i]
	var k := _kit(d)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.set_meta("urban_i", i)
	body.set_meta("audio_surface", "wood" if not k.g[S.WOOD].faces.is_empty() else "concrete")
	var mi := MeshInstance3D.new()
	mi.mesh = k.mesh(_mats)
	body.add_child(mi)
	var faces := PackedVector3Array()
	for s in [S.CONCRETE, S.WOOD, S.METAL]:
		faces.append_array((k.g[s] as TrailRocks.Geo).faces)
	if not faces.is_empty():
		var cs := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true      # thin boards / rails collide from both sides
		shape.set_faces(faces)
		cs.shape = shape
		body.add_child(cs)
	add_child(body)
	body.global_transform = piece_xf(d)
	_nodes[i] = body


func _kit(d: Dictionary) -> Kit:
	var k := Kit.new()
	var p := func(key: String) -> float: return param(d, key)
	match str(d["t"]):
		"ledge": _ledge(k, p.call("len"), p.call("h"), p.call("d"), true)
		"manual_pad": _ledge(k, p.call("len"), p.call("h"), p.call("d"), true)
		"stairs": _stairs(k, int(p.call("steps")), p.call("w"), int(p.call("rails")), p.call("top"), false)
		"hubba": _stairs(k, int(p.call("steps")), p.call("w"), 0, p.call("top"), true)
		"rail": _flat_rail(k, p.call("len"), p.call("h"))
		"bank": _bank(k, p.call("len"), p.call("h"), p.call("w"))
		"plaza": _plaza(k, p.call("w"), p.call("d"), p.call("h"))
		"barrier": _barrier(k, p.call("len"))
		"curb": _ledge(k, p.call("len"), p.call("h"), 0.3, false)
		"kicker": _kicker(k, p.call("h"), p.call("len"), p.call("w"))
		"quarter": _quarter(k, p.call("h"), p.call("rad"), p.call("w"), p.call("deck"))
		"funbox": _funbox(k, p.call("h"), p.call("top"), p.call("ramp"), p.call("w"), int(p.call("rail")) == 1)
		"wallride": _wallride(k, p.call("h"), p.call("w"), p.call("angle"))
		"spine": _spine(k, p.call("h"), p.call("len"), p.call("w"))
		"bench": _bench(k, p.call("len"))
		"picnic": _picnic(k)
		"planter": _planter(k, p.call("w"), p.call("d"), p.call("h"))
		"building": _building(k, p.call("w"), p.call("d"), p.call("h"), int(p.call("col")))
	return k


# ------------------------------------------------------------------ piece shapes

## Concrete box along X with steel angle on its top edges (coping).
func _ledge(k: Kit, length: float, h: float, d: float, coping: bool) -> void:
	k.box(S.CONCRETE, Vector3(0, h * 0.5, 0), Vector3(length, h, d), CONCRETE)
	if coping:
		for side in [-1.0, 1.0]:
			k.box(S.METAL, Vector3(0, h + 0.004, side * (d * 0.5 - 0.025)), Vector3(length, 0.008, 0.05), METAL)
			k.box(S.METAL, Vector3(0, h - 0.025, side * (d * 0.5 + 0.004)), Vector3(length, 0.05, 0.008), METAL)


## Stairs going down toward -Z from a landing (z 0..top) at steps x RISE. A hubba has a ledge
## running down each side of the flight.
func _stairs(k: Kit, steps: int, w: float, rails: int, top: float, hubba: bool) -> void:
	var hh := steps * RISE
	if top > 0.01:
		k.box(S.CONCRETE, Vector3(0, hh * 0.5, top * 0.5), Vector3(w, hh, top), CONCRETE)
	for s in range(1, steps):
		var y := hh - s * RISE
		k.box(S.CONCRETE, Vector3(0, y * 0.5, -(s - 0.5) * RUN), Vector3(w, y, RUN), CONCRETE)
	var flight := (steps - 1) * RUN
	var slope := Vector2(-flight, -(steps - 1) * RISE)     # (z, y) from the top nosing to the last
	var xs: Array = []
	if rails == 1 or rails == 3:
		xs.append(0.0)
	if rails >= 2:
		xs.append_array([-(w * 0.5 - 0.2), w * 0.5 - 0.2])
	var dir := Vector3(0, slope.y, slope.x).normalized()
	for x: float in xs:
		var a := Vector3(x, hh + 0.85, 0.0) - dir * 0.5
		var b := Vector3(x, RISE + 0.85, -flight) + dir * 0.5
		k.cyl(S.METAL, a, b, 0.025, METAL)
		for t in [0.04, 0.5, 0.96]:
			var p := a.lerp(b, t)
			var ground := hh if p.z > 0.0 else (0.0 if p.z < -flight - 0.01 else _stair_y(-p.z, steps))
			k.cyl(S.METAL, Vector3(p.x, ground, p.z), p - Vector3(0, 0.02, 0), 0.022, METAL)
	if hubba:
		for side in [-1.0, 1.0]:
			var x: float = side * (w * 0.5 + 0.3)
			var hb := 0.55
			# a sloped concrete ledge alongside the flight: top line parallel to the nosings
			var prof := PackedVector2Array([Vector2(top, hh + hb), Vector2(0.0, hh + hb), Vector2(-flight - RUN, hb), Vector2(-flight - RUN, 0.0)])
			k.side_prism(S.CONCRETE, prof, x - 0.3, x + 0.3, CONCRETE_DARK)
			var t0 := Vector3(x, hh + hb + 0.004, top)
			var t1 := Vector3(x, hh + hb + 0.004, 0.0)
			var t2 := Vector3(x, hb + 0.004, -flight - RUN)
			k.box_between(S.METAL, t0, t1, 0.6, 0.008, METAL)
			k.box_between(S.METAL, t1, t2, 0.6, 0.008, METAL)


func _stair_y(depth: float, steps: int) -> float:
	var s := clampi(int(floor(depth / RUN)) + 1, 1, steps)
	return (steps - s) * RISE


func _flat_rail(k: Kit, length: float, h: float) -> void:
	k.cyl(S.METAL, Vector3(-length * 0.5, h, 0), Vector3(length * 0.5, h, 0), 0.03, METAL)
	for x in [-length * 0.5 + 0.3, length * 0.5 - 0.3]:
		k.cyl(S.METAL, Vector3(x, 0.0, 0), Vector3(x, h - 0.02, 0), 0.025, METAL)
		k.box(S.METAL, Vector3(x, 0.01, 0), Vector3(0.5, 0.02, 0.3), METAL)


func _bank(k: Kit, length: float, h: float, w: float) -> void:
	var prof := PackedVector2Array([Vector2(length * 0.5, 0.0), Vector2(-length * 0.5, h),
		Vector2(-length * 0.5 - 0.6, h), Vector2(-length * 0.5 - 0.6, 0.0)])
	k.extrude(S.CONCRETE, prof, w, CONCRETE, CONCRETE_DARK)


func _plaza(k: Kit, w: float, d: float, h: float) -> void:
	k.box(S.CONCRETE, Vector3(0, h * 0.5, 0), Vector3(w, h, d), CONCRETE)
	# steel edge on the four top edges (ride-off drops, grindable)
	k.box(S.METAL, Vector3(0, h + 0.004, d * 0.5 - 0.025), Vector3(w, 0.008, 0.05), METAL)
	k.box(S.METAL, Vector3(0, h + 0.004, -d * 0.5 + 0.025), Vector3(w, 0.008, 0.05), METAL)
	k.box(S.METAL, Vector3(w * 0.5 - 0.025, h + 0.004, 0), Vector3(0.05, 0.008, d), METAL)
	k.box(S.METAL, Vector3(-w * 0.5 + 0.025, h + 0.004, 0), Vector3(0.05, 0.008, d), METAL)


func _barrier(k: Kit, length: float) -> void:
	var prof := PackedVector2Array([Vector2(0.3, 0.0), Vector2(0.26, 0.08), Vector2(0.11, 0.33),
		Vector2(0.08, 0.81), Vector2(-0.08, 0.81), Vector2(-0.11, 0.33), Vector2(-0.26, 0.08), Vector2(-0.3, 0.0)])
	k.extrude_x(S.CONCRETE, prof, length, CONCRETE, CONCRETE_DARK)
	k.box(S.PLAIN, Vector3(0, 0.6, 0.0941), Vector3(length * 0.6, 0.08, 0.002), RED_PAINT, Basis(Vector3.RIGHT, -0.06))


## A circular-arc profile rising toward -Z: (z, y) from the bottom (z = z0) up to height h over
## length `run`.
func _arc(z0: float, h: float, run: float, n := 10) -> PackedVector2Array:
	var r := (h * h + run * run) / (2.0 * h)
	var th := asin(clampf(run / r, 0.0, 1.0))
	var out := PackedVector2Array()
	for i in n + 1:
		var s := th * i / n
		out.append(Vector2(z0 - r * sin(s), r * (1.0 - cos(s))))
	return out


func _kicker(k: Kit, h: float, length: float, w: float) -> void:
	var prof := _arc(length * 0.5, h, length)
	prof.append(Vector2(-length * 0.5 - 0.15, h))
	prof.append(Vector2(-length * 0.5 - 0.15, 0.0))
	k.extrude(S.WOOD, prof, w, WOOD, WOOD_DARK)
	k.box(S.METAL, Vector3(0, 0.003, length * 0.5 - 0.15), Vector3(w, 0.006, 0.3), METAL)   # steel lip plate at the bottom


func _quarter(k: Kit, h: float, r: float, w: float, deck: float) -> void:
	h = minf(h, r)
	var th := acos(clampf(1.0 - h / r, -1.0, 1.0))
	var run := r * sin(th)
	var prof := PackedVector2Array()
	for i in 13:
		var s := th * i / 12.0
		prof.append(Vector2(run - r * sin(s), r * (1.0 - cos(s))))
	prof.append(Vector2(-deck, h))
	prof.append(Vector2(-deck, 0.0))
	k.extrude(S.WOOD, prof, w, WOOD, WOOD_DARK)
	k.cyl(S.METAL, Vector3(-w * 0.5, h - 0.02, 0.02), Vector3(w * 0.5, h - 0.02, 0.02), 0.03, METAL)   # coping
	k.box(S.METAL, Vector3(0, 0.003, run - 0.15), Vector3(w, 0.006, 0.3), METAL)


func _funbox(k: Kit, h: float, top: float, ramp: float, w: float, rail: bool) -> void:
	var prof := PackedVector2Array([Vector2(top * 0.5 + ramp, 0.0), Vector2(top * 0.5, h),
		Vector2(-top * 0.5, h), Vector2(-top * 0.5 - ramp, 0.0)])
	k.extrude(S.WOOD, prof, w, WOOD, WOOD_DARK)
	if rail:
		var y := h + 0.32
		k.cyl(S.METAL, Vector3(0, y, top * 0.5), Vector3(0, y, -top * 0.5), 0.03, METAL)
		for z in [top * 0.5 - 0.2, -top * 0.5 + 0.2]:
			k.cyl(S.METAL, Vector3(0, h, z), Vector3(0, y - 0.02, z), 0.025, METAL)


func _wallride(k: Kit, h: float, w: float, angle: float) -> void:
	var lean := h / tan(deg_to_rad(clampf(angle, 45.0, 89.0)))
	var prof := PackedVector2Array([Vector2(0.55, 0.0), Vector2(0.05, 0.18), Vector2(-lean, h),
		Vector2(-lean - 0.12, h), Vector2(-0.25, 0.0)])
	k.extrude(S.WOOD, prof, w, WOOD, WOOD_DARK)
	for x in [-w * 0.5 + 0.2, w * 0.5 - 0.2]:     # back braces
		k.box_between(S.WOOD, Vector3(x, h * 0.75, -lean * 0.75 - 0.1), Vector3(x, 0.0, -lean - 1.2), 0.09, 0.09, WOOD_DARK)


func _spine(k: Kit, h: float, length: float, w: float) -> void:
	var up := _arc(length, h, length)
	var prof := PackedVector2Array(up)
	var back := _arc(length, h, length)
	for i in range(back.size() - 1, -1, -1):
		prof.append(Vector2(-back[i].x, back[i].y))
	k.extrude(S.WOOD, prof, w, WOOD, WOOD_DARK)
	k.cyl(S.METAL, Vector3(-w * 0.5, h, 0), Vector3(w * 0.5, h, 0), 0.03, METAL)


func _bench(k: Kit, length: float) -> void:
	for i in 3:
		k.box(S.WOOD, Vector3(0, 0.45, -0.14 + i * 0.14), Vector3(length, 0.04, 0.11), WOOD)
	for x in [-length * 0.5 + 0.15, length * 0.5 - 0.15]:
		k.box(S.METAL, Vector3(x, 0.215, 0), Vector3(0.06, 0.43, 0.42), METAL)


func _picnic(k: Kit) -> void:
	k.box(S.WOOD, Vector3(0, 0.74, 0), Vector3(1.9, 0.05, 0.8), WOOD)
	for z in [-0.72, 0.72]:
		k.box(S.WOOD, Vector3(0, 0.45, z), Vector3(1.9, 0.04, 0.3), WOOD)
	for x in [-0.75, 0.75]:
		k.box(S.WOOD, Vector3(x, 0.36, 0), Vector3(0.08, 0.72, 0.08), WOOD_DARK)
		k.box(S.WOOD, Vector3(x, 0.4, 0), Vector3(0.07, 0.07, 1.7), WOOD_DARK)


func _planter(k: Kit, w: float, d: float, h: float) -> void:
	k.box(S.CONCRETE, Vector3(0, h * 0.5, 0), Vector3(w, h, d), CONCRETE_DARK)
	k.box(S.PLAIN, Vector3(0, h + 0.002, 0), Vector3(w - 0.24, 0.004, d - 0.24), SOIL)
	var g := mini(int(w * d), 12)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(w * 100 + d * 10 + h)
	for i in g:    # shrubs: little boxes of green, no collision
		var s := rng.randf_range(0.25, 0.5)
		k.box(S.PLAIN, Vector3(rng.randf_range(-w * 0.5 + 0.4, w * 0.5 - 0.4), h + s * 0.5,
			rng.randf_range(-d * 0.5 + 0.4, d * 0.5 - 0.4)), Vector3(s, s, s), GREEN.lightened(rng.randf() * 0.15),
			Basis(Vector3.UP, rng.randf() * TAU))


func _building(k: Kit, w: float, d: float, h: float, col: int) -> void:
	var c: Color = WALLS[clampi(col, 0, WALLS.size() - 1)]
	k.box(S.CONCRETE, Vector3(0, h * 0.5, 0), Vector3(w, h, d), c)
	k.box(S.CONCRETE, Vector3(0, h + 0.3, 0), Vector3(w + 0.3, 0.6, d + 0.3), c.darkened(0.25))   # parapet
	var floors := maxi(int(h / 3.2), 1)
	for f in floors:
		var y := 1.4 + f * 3.2 if f > 0 else 1.5
		for face in 4:
			var span := w if face < 2 else d
			var n := maxi(int((span - 2.0) / 2.6), 1)
			for j in n:
				var u := (j - (n - 1) * 0.5) * (span - 2.0) / maxf(n, 1)
				var pos := [Vector3(u, y, d * 0.5 + 0.01), Vector3(u, y, -d * 0.5 - 0.01),
					Vector3(w * 0.5 + 0.01, y, u), Vector3(-w * 0.5 - 0.01, y, u)][face] as Vector3
				var size := Vector3(1.3, 1.7, 0.01) if face < 2 else Vector3(0.01, 1.7, 1.3)
				k.box(S.PLAIN, pos, size, GLASS if f > 0 else GLASS.lightened(0.1))


# ------------------------------------------------------------------ floor, materials

func _floor() -> void:
	var body := StaticBody3D.new()
	body.name = "UrbanFloor"
	body.set_meta("audio_surface", "concrete")
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(HALF * 2.0, 2.0, HALF * 2.0)
	cs.shape = bs
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs.size
	mi.mesh = bm
	var m := StandardMaterial3D.new()
	m.albedo_texture = _slab_texture()
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.0 / 6.0, 1.0 / 6.0, 1.0 / 6.0)      # 3 m slabs (texture holds 2 x 2)
	m.roughness = 0.92
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = m
	body.add_child(mi)
	body.position = ORIGIN + Vector3(0, -1.0, 0)
	add_child(body)
	# a road across the south side (paint only, the floor carries you)
	var k := Kit.new()
	k.box(S.PLAIN, Vector3(0, 0.003, 62.0), Vector3(HALF * 2.0, 0.004, 12.0), ASPHALT)
	for i in 22:
		k.box(S.PLAIN, Vector3(-HALF + 5.0 + i * 10.0, 0.006, 62.0), Vector3(4.0, 0.004, 0.15), PAINT)
	var road := MeshInstance3D.new()
	road.mesh = k.mesh(_mats)
	road.position = ORIGIN
	add_child(road)


func _make_materials() -> void:
	var concrete := StandardMaterial3D.new()
	concrete.vertex_color_use_as_albedo = true
	concrete.vertex_color_is_srgb = true
	concrete.albedo_texture = _noise_texture(0.10)
	concrete.uv1_triplanar = true
	concrete.uv1_world_triplanar = true
	concrete.uv1_scale = Vector3(0.5, 0.5, 0.5)
	concrete.roughness = 0.9
	var wood := StandardMaterial3D.new()
	wood.vertex_color_use_as_albedo = true
	wood.vertex_color_is_srgb = true
	wood.albedo_texture = _plank_texture()
	wood.uv1_triplanar = true
	wood.uv1_world_triplanar = true
	wood.uv1_scale = Vector3(0.8, 0.8, 0.8)
	wood.roughness = 0.85
	var metal := StandardMaterial3D.new()
	metal.vertex_color_use_as_albedo = true
	metal.vertex_color_is_srgb = true
	metal.metallic = 0.7
	metal.roughness = 0.38
	var plain := StandardMaterial3D.new()
	plain.vertex_color_use_as_albedo = true
	plain.vertex_color_is_srgb = true
	plain.roughness = 0.6
	for m: StandardMaterial3D in [concrete, wood]:
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_mats = [concrete, wood, metal, plain]


static func _noise_texture(amount: float) -> ImageTexture:
	var n := FastNoiseLite.new()
	n.frequency = 0.08
	n.fractal_octaves = 4
	var img := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for y in 128:
		for x in 128:
			var v := 1.0 - amount * 0.5 + n.get_noise_2d(x, y) * amount + rng.randf_range(-0.03, 0.03)
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 2 x 2 concrete slabs with joints.
static func _slab_texture() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.frequency = 0.04
	n.fractal_octaves = 4
	var img := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var tone := [0.0, 0.03, -0.025, 0.015]
	for y in 256:
		for x in 256:
			var slab := (x / 128) + 2 * (y / 128)
			var v: float = 0.60 + tone[slab] + n.get_noise_2d(x, y) * 0.06 + rng.randf_range(-0.025, 0.025)
			if x % 128 < 2 or y % 128 < 2:
				v -= 0.16
			img.set_pixel(x, y, Color(v, v * 0.99, v * 0.96))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Planks 15 cm wide with dark gaps and a little grain.
static func _plank_texture() -> ImageTexture:
	var n := FastNoiseLite.new()
	n.frequency = 0.05
	var img := Image.create_empty(128, 128, false, Image.FORMAT_RGBA8)
	for y in 128:
		for x in 128:
			var plank := y / 16
			var v := 0.93 + 0.06 * sin(float(plank) * 2.7) + n.get_noise_2d(x * 0.2, y * 3.0) * 0.08
			if y % 16 == 0:
				v = 0.45
			img.set_pixel(x, y, Color(v, v, v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


# ------------------------------------------------------------------ default spot

func _p(key: String, x: float, z: float, r := 0.0, y := 0.0, params := {}) -> void:
	var d := new_piece(key, Vector3(x, y, z), r)
	d.merge(params, true)
	pieces.append(d)


func _default_layout() -> void:
	if _city:        # a real city: its generated spots (tools/osm_spots.py), all editable
		spawn = {"x": _city.spawn.x, "y": 0.0, "z": _city.spawn.z, "r": _city.spawn_yaw}
		for d: Variant in _city.start_pieces():
			if d is Dictionary and CATALOG.has(str((d as Dictionary).get("t", ""))):
				pieces.append((d as Dictionary).duplicate())
		return
	# the plaza: a raised square with a 6-stair + rails down its south side, a hubba on the east,
	# ledges and planters on top
	_p("plaza", 0, -24, 0, 0, {"w": 22.0, "d": 12.0, "h": 1.02})
	_p("stairs", -3.5, -18, 180, 0, {"steps": 6, "w": 7.0, "rails": 2, "top": 0.0})
	_p("hubba", 7.0, -18, 180, 0, {"steps": 6, "w": 3.0, "top": 0.0})
	_p("ledge", -6, -27, 0, 1.02, {"len": 6.0})
	_p("ledge", 4, -28.5, 0, 1.02, {"len": 8.0, "h": 0.4})
	_p("planter", -9.5, -22, 0, 1.02, {"w": 2.0, "d": 2.0})
	_p("bench", 1.5, -21.5, 0, 1.02)
	# drop off the plaza's west end to a bank
	_p("bank", -16.5, -24, 90, 0, {"len": 3.0, "h": 1.0, "w": 6.0})
	# street section: manual pads, flat rails, ledges, barriers, banks
	_p("manual_pad", 0, 2, 0, 0, {"len": 6.0})
	_p("rail", 0, 10, 0, 0, {"len": 6.0, "h": 0.45})
	_p("ledge", -12, 6, 90, 0, {"len": 7.0})
	_p("ledge", 12, 6, 90, 0, {"len": 7.0, "h": 0.55})
	_p("barrier", -20, 16, 90)
	_p("barrier", -20, 20.5, 90)
	_p("bank", 22, 0, -90, 0, {"len": 3.5, "h": 1.4, "w": 8.0})
	_p("bank", 38, 0, 90, 0, {"len": 3.5, "h": 1.4, "w": 8.0})
	_p("curb", 0, 32, 0, 0, {"len": 30.0})
	_p("bench", 10, 30.5, 0)
	_p("bench", -10, 30.5, 0)
	_p("planter", 25, 30, 0, 0, {"w": 3.0, "d": 1.5})
	_p("picnic", -28, 28, 20)
	# wooden DIY corner (west): quarters facing each other, kicker, fun box with a rail, spine, wallride
	_p("quarter", -45, -12, 0, 0, {"h": 1.8, "rad": 2.2, "w": 6.0})
	_p("quarter", -45, 14, 180, 0, {"h": 1.8, "rad": 2.2, "w": 6.0})
	_p("funbox", -45, 1, 0, 0, {"h": 0.6, "top": 3.0, "ramp": 1.8, "w": 2.4})
	_p("kicker", -38, 6, 180, 0, {"h": 0.7})
	_p("kicker", -38, -4, 0, 0, {"h": 0.7})
	_p("spine", -54, 1, 90, 0, {"h": 1.1, "w": 4.0})
	_p("wallride", -62, -10, 90, 0, {"h": 2.4, "w": 5.0})
	# east: a gap over a manual pad off a kicker, and a big quarter
	_p("kicker", 50, 18, 90, 0, {"h": 0.9, "len": 1.8, "w": 2.0})
	_p("manual_pad", 44, 18, 90, 0, {"len": 3.0, "d": 2.0, "h": 0.3})
	_p("quarter", 62, -14, -90, 0, {"h": 2.6, "rad": 3.0, "w": 6.0})
	# buildings round the edge
	var bx := [-80.0, -56.0, -32.0, -6.0, 20.0, 46.0, 74.0]
	for i in bx.size():
		_p("building", bx[i], -86, 0, 0, {"w": 22.0, "d": 14.0, "h": 9.6 + (i % 3) * 6.4, "col": i % 4})
	for i in 4:
		_p("building", -92, -50 + i * 26.0, 0, 0, {"w": 14.0, "d": 22.0, "h": 12.8 + (i % 2) * 3.2, "col": (i + 2) % 4})
		_p("building", 92, -50 + i * 26.0, 0, 0, {"w": 14.0, "d": 22.0, "h": 9.6 + (i % 3) * 3.2, "col": (i + 1) % 4})
	for i in 6:
		_p("building", -75 + i * 30.0, 84, 0, 0, {"w": 24.0, "d": 12.0, "h": 6.4 + (i % 3) * 3.2, "col": (i + 3) % 4})
	spawn = {"x": -4.5, "y": 1.02, "z": -26.0, "r": 180.0}


# ------------------------------------------------------------------ save / load

func save() -> void:
	var f := FileAccess.open(_save_path(), FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"version": SAVE_VERSION, "spawn": spawn, "pieces": pieces}))


func _load() -> bool:
	if not FileAccess.file_exists(_save_path()):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(_save_path()))
	if not (data is Dictionary) or not (data as Dictionary).has("pieces"):
		return false
	pieces = []
	for d: Variant in data["pieces"]:
		if d is Dictionary and CATALOG.has(str((d as Dictionary).get("t", ""))):
			pieces.append(d)
	if (data as Dictionary).get("spawn") is Dictionary:
		spawn = data["spawn"]
	return true


func _save_path() -> String:
	return SAVE_PATH if city == "" else "user://urban_%s.json" % city


# ------------------------------------------------------------------ hint + where the rider is

func _build_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 17)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.position = Vector2(24, 18)
	_hint.hide()
	layer.add_child(_hint)


func _process(_delta: float) -> void:
	if bike == null:
		return
	var p := bike.global_position
	_active = absf(p.x - ORIGIN.x) < half + 40.0 and absf(p.z - ORIGIN.z) < half + 40.0 \
		and p.y < ORIGIN.y + 60.0 and p.y > ORIGIN.y - 40.0
	if _hint:
		_hint.visible = _active and not get_tree().paused and not (editor and editor.active)
		if _hint.visible:
			_hint.text = ("URBAN SPOT" if _city == null else _city.title) + "    B edit the spot    R back to the start" \
				+ ("" if _city == null else "\n" + UrbanCity.CREDIT)


# ------------------------------------------------------------------ geometry kit

## Triangles for one piece, one Geo per surface.
class Kit:
	var g: Array = []

	func _init() -> void:
		for i in 4:
			var geo := TrailRocks.Geo.new()
			geo.collide = i != S.PLAIN
			g.append(geo)

	func mesh(mats: Array) -> ArrayMesh:
		var m := ArrayMesh.new()
		for i in g.size():
			var geo: TrailRocks.Geo = g[i]
			if geo.v.is_empty():
				continue
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = geo.v
			arr[Mesh.ARRAY_NORMAL] = geo.n
			arr[Mesh.ARRAY_COLOR] = geo.c
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			m.surface_set_material(m.get_surface_count() - 1, mats[i])
		return m

	func quad(s: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out: Vector3, col: Color) -> void:
		var geo: TrailRocks.Geo = g[s]
		if (b - a).cross(c - a).length_squared() > 1e-10:
			geo.flat(a, b, c, out, col, col, col)
		if (c - a).cross(d - a).length_squared() > 1e-10:
			geo.flat(a, c, d, out, col, col, col)

	func box(s: int, centre: Vector3, size: Vector3, col: Color, basis := Basis()) -> void:
		var h := size * 0.5
		var c := [Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z),
			Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)]
		var faces := [[4, 5, 6, 7, Vector3.UP], [0, 1, 2, 3, Vector3.DOWN], [0, 1, 5, 4, Vector3.FORWARD],
			[1, 2, 6, 5, Vector3.RIGHT], [2, 3, 7, 6, Vector3.BACK], [3, 0, 4, 7, Vector3.LEFT]]
		for f: Array in faces:
			var p := []
			for i in 4:
				p.append(centre + basis * (c[f[i]] as Vector3))
			var shade := col if f[4] == Vector3.UP else col.darkened(0.06)
			quad(s, p[0], p[1], p[2], p[3], basis * (f[4] as Vector3), shade)

	## A box of width w (sideways) and thickness t whose centre line runs a -> b.
	func box_between(s: int, a: Vector3, b: Vector3, w: float, t: float, col: Color) -> void:
		var fwd := (b - a)
		var ln := fwd.length()
		if ln < 0.001:
			return
		var z := fwd / ln
		var x := z.cross(Vector3.UP)
		if x.length() < 0.01:
			x = Vector3.RIGHT
		x = x.normalized()
		var y := x.cross(z).normalized()
		if y.y < 0.0:
			y = -y
			x = -x
		box(s, (a + b) * 0.5, Vector3(w, t, ln), col, Basis(x, y, z))

	func cyl(s: int, a: Vector3, b: Vector3, r: float, col: Color, sides := 10) -> void:
		var axis := (b - a).normalized()
		var x := axis.cross(Vector3.UP)
		if x.length() < 0.01:
			x = axis.cross(Vector3.RIGHT)
		x = x.normalized()
		var y := axis.cross(x).normalized()
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var d0 := x * cos(a0) + y * sin(a0)
			var d1 := x * cos(a1) + y * sin(a1)
			quad(s, a + d0 * r, b + d0 * r, b + d1 * r, a + d1 * r, d0 + d1, col)

	## Extrudes a (z, y) profile (listed from +Z toward -Z) across x = -w/2..w/2: the top
	## surface, both sides down to the ground, and the end caps.
	func extrude(s: int, prof: PackedVector2Array, w: float, top: Color, side: Color) -> void:
		var hx := w * 0.5
		for i in prof.size() - 1:
			var p0 := prof[i]
			var p1 := prof[i + 1]
			var dz := p1.x - p0.x
			var dy := p1.y - p0.y
			var out := Vector3(0.0, -dz, dy)
			quad(s, Vector3(-hx, p0.y, p0.x), Vector3(hx, p0.y, p0.x), Vector3(hx, p1.y, p1.x), Vector3(-hx, p1.y, p1.x), out, top)
			for sx in [-hx, hx]:
				quad(s, Vector3(sx, 0.0, p0.x), Vector3(sx, 0.0, p1.x), Vector3(sx, p1.y, p1.x), Vector3(sx, p0.y, p0.x),
					Vector3(signf(sx), 0, 0), side)
		var f := prof[0]
		if f.y > 0.001:
			quad(s, Vector3(-hx, 0, f.x), Vector3(hx, 0, f.x), Vector3(hx, f.y, f.x), Vector3(-hx, f.y, f.x), Vector3.BACK, side)
		var l := prof[prof.size() - 1]
		if l.y > 0.001:
			quad(s, Vector3(-hx, 0, l.x), Vector3(hx, 0, l.x), Vector3(hx, l.y, l.x), Vector3(-hx, l.y, l.x), Vector3.FORWARD, side)

	## The same, for a (z, y) cross-section run along X (barriers).
	func extrude_x(s: int, prof: PackedVector2Array, length: float, top: Color, side: Color) -> void:
		var hx := length * 0.5
		for i in prof.size() - 1:
			var p0 := prof[i]
			var p1 := prof[i + 1]
			var out := Vector3(0.0, -(p1.x - p0.x), p1.y - p0.y)
			quad(s, Vector3(-hx, p0.y, p0.x), Vector3(hx, p0.y, p0.x), Vector3(hx, p1.y, p1.x), Vector3(-hx, p1.y, p1.x), out, top)
		# end caps as a fan (the section is convex)
		for sx in [-hx, hx]:
			var geo: TrailRocks.Geo = g[s]
			for i in range(1, prof.size() - 1):
				var a := Vector3(sx, prof[0].y, prof[0].x)
				var b := Vector3(sx, prof[i].y, prof[i].x)
				var c := Vector3(sx, prof[i + 1].y, prof[i + 1].x)
				if (b - a).cross(c - a).length_squared() > 1e-10:
					geo.flat(a, b, c, Vector3(signf(sx), 0, 0), side, side, side)

	## A (z, y) polygon (listed from +Z round to the ground) made solid between x0 and x1, for
	## sloped shapes like a hubba.
	func side_prism(s: int, prof: PackedVector2Array, x0: float, x1: float, col: Color) -> void:
		var w := x1 - x0
		var mid := (x0 + x1) * 0.5
		var shifted := PackedVector2Array(prof)
		var tmp := Kit.new()
		tmp.extrude(s, shifted, w, col, col)
		var src: TrailRocks.Geo = tmp.g[s]
		var dst: TrailRocks.Geo = g[s]
		for i in src.v.size():
			dst.v.append(src.v[i] + Vector3(mid, 0, 0))
			dst.n.append(src.n[i])
			dst.c.append(src.c[i])
		for p in src.faces:
			dst.faces.append(p + Vector3(mid, 0, 0))
