class_name UrbanCity
extends Node3D
## A real place to ride (user request): streets, squares, parks, water, trees and buildings from
## OpenStreetMap, baked by tools/osm_city.py into assets/urban/<id>.json. UrbanSpot builds one
## of these in place of its own floor when you pick a city; its piece editor works on top.
##
## Coordinates in the file are metres around the spot (x east, z south), the same as the spot's
## local frame, so the JSON drops straight in under UrbanSpot.ORIGIN. No height data: the city is
## flat (curbs, steps and ledges come from the editor's pieces).
##
## Map data © OpenStreetMap contributors, ODbL 1.0: shown on screen at each city.

const DIR := "res://assets/urban/"
## id -> menu title. The order is the menu's.
const CITIES := [["manhattan", "UNION SQUARE, NEW YORK"]]   # (MACBA / Southbank / Embarcadero: off, their data in assets_src/osm/)
const CREDIT := "Map data © OpenStreetMap contributors"

const FLOOR_H := 3.3            # a storey
const BAY := 3.0                # a window bay
# facade styles (one bay x one storey each): punched windows, brick with paired windows, stone with
# wide windows and a cornice line, a glass curtain wall (towers), and the shopfront ground floor
enum { FACADE_GRID, FACADE_BRICK, FACADE_STONE, FACADE_GLASS, FACADE_SHOP }
const SHOP_H := 4.2             # a shopfront ground floor (taller than an upper storey)
const STREET_DARK := 0.72       # walls this much darker at the street, back to full by STREET_DARK_H up
const STREET_DARK_H := 20.0
const ASPHALT := Color(0.22, 0.22, 0.23)
const PAVING := Color(0.62, 0.62, 0.61)
const PATH := Color(0.57, 0.57, 0.57)
const PLAZA := Color(0.68, 0.68, 0.67)
const GRASS := Color(0.30, 0.42, 0.17)
const PITCH := Color(0.36, 0.46, 0.22)
const LINE := Color(0.90, 0.88, 0.80)
const WATER := Color(0.11, 0.20, 0.25)

## building colours by city (picked per building from its id)
const PALETTES := {
	"barcelona": [Color(0.82, 0.74, 0.60), Color(0.88, 0.84, 0.76), Color(0.76, 0.62, 0.48), Color(0.93, 0.92, 0.88), Color(0.70, 0.56, 0.44)],
	"newyork": [Color(0.55, 0.32, 0.24), Color(0.66, 0.62, 0.56), Color(0.45, 0.47, 0.50), Color(0.74, 0.68, 0.58), Color(0.40, 0.46, 0.54)],
	"london": [Color(0.70, 0.66, 0.58), Color(0.60, 0.40, 0.30), Color(0.78, 0.76, 0.72), Color(0.52, 0.53, 0.55), Color(0.66, 0.60, 0.50)],
	"sanfrancisco": [Color(0.86, 0.85, 0.82), Color(0.70, 0.70, 0.68), Color(0.78, 0.72, 0.62), Color(0.50, 0.55, 0.60), Color(0.92, 0.90, 0.86)],
}
## flat layers sit a few cm apart so they don't fight; the floor collision is at 0
const Y_GRASS := 0.012
const Y_PLAZA := 0.018
const Y_PATH := 0.024
const Y_ROAD := 0.03
const Y_LINE := 0.036
const Y_WATER := -0.7

var id := ""
var title := ""
var half := 300.0
var spawn := Vector3.ZERO           # local; open ground nearest the centre
var spawn_yaw := 0.0
var _data: Dictionary
var _footprints: Array[PackedVector2Array] = []
var _mat_flat: StandardMaterial3D
var _mat_bld: Array[StandardMaterial3D] = []    # one per facade style (FACADE_*)
var _lakes: Array[PackedVector2Array] = []      # rivers / the bay (touch the edge), carried on out past it
var _ponds: Array[PackedVector2Array] = []      # small water inside the city: a pool on the paving
const GROUND_PAST := 450.0


## The spots tools/osm_spots.py laid out (UrbanSpot pieces), for a city with no save yet.
func start_pieces() -> Array:
	return _data.get("pieces", [])


static func exists(city: String) -> bool:
	return FileAccess.file_exists(DIR + city + ".json")


static func title_of(city: String) -> String:
	for c: Array in CITIES:
		if c[0] == city:
			return c[1]
	return city.to_upper()


func build(city: String, concrete: Material) -> void:
	var t0 := Time.get_ticks_msec()
	id = city
	name = "UrbanCity_" + city
	_data = JSON.parse_string(FileAccess.get_file_as_string(DIR + city + ".json"))
	title = title_of(city)
	half = float(_data["half"])
	_mat_flat = concrete as StandardMaterial3D
	_make_building_material()
	_fill_light()
	_sort_water()
	_ground()
	_flat_layers()
	_water()
	_bridges()
	_buildings()
	_trees()
	_detail()
	_edge_walls()
	_find_spawn()
	var sp: Variant = _data.get("spawn")
	if sp is Dictionary and (absf(float(sp["x"])) + absf(float(sp["z"]))) > 0.0:
		spawn = Vector3(float(sp["x"]), 0.0, float(sp["z"]))
		spawn_yaw = float(sp["r"])
	print("urban city %s: %d buildings, %d ms" % [city, _footprints.size(), Time.get_ticks_msec() - t0])


# ------------------------------------------------------------------ mesh builder

## Triangles with normals, colours and UVs; faces for collision when collide.
class Mesher:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var faces := PackedVector3Array()
	var collide := false

	## a, b, c facing out (Godot's front face is clockwise seen from outside)
	func tri(a: Vector3, b: Vector3, cc: Vector3, out: Vector3, col: Color,
			ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO) -> void:
		var fn := (b - a).cross(cc - a)
		if fn.length_squared() < 1e-12:
			return
		if fn.dot(out) < 0.0:
			var t := b; b = cc; cc = t
			var tu := ub; ub = uc; uc = tu
		var nn := out.normalized()
		v.append(a); v.append(cc); v.append(b)
		n.append(nn); n.append(nn); n.append(nn)
		c.append(col); c.append(col); c.append(col)
		uv.append(ua); uv.append(uc); uv.append(ub)
		if collide:
			faces.append(a); faces.append(cc); faces.append(b)

	func quad(a: Vector3, b: Vector3, cc: Vector3, d: Vector3, out: Vector3, col: Color,
			ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO, ud := Vector2.ZERO) -> void:
		tri(a, b, cc, out, col, ua, ub, uc)
		tri(a, cc, d, out, col, ua, uc, ud)

	## A flat polygon (x/z) at height y, facing up.
	func poly(pts: PackedVector2Array, y: float, col: Color) -> void:
		var idx := Geometry2D.triangulate_polygon(pts)
		for i in range(0, idx.size(), 3):
			var a := pts[idx[i]]
			var b := pts[idx[i + 1]]
			var d := pts[idx[i + 2]]
			tri(Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(d.x, y, d.y), Vector3.UP, col,
				a * 0.25, b * 0.25, d * 0.25)

	func mesh(mat: Material) -> ArrayMesh:
		if v.is_empty():
			return null
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		arr[Mesh.ARRAY_TEX_UV] = uv
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(0, mat)
		return m


func _pts(flat: Array) -> PackedVector2Array:
	var p := PackedVector2Array()
	for i in range(0, flat.size() - 1, 2):
		p.append(Vector2(float(flat[i]), float(flat[i + 1])))
	return p


func _add_mesh(m: Mesher, mat: Material, shadows := true) -> MeshInstance3D:
	var mesh := m.mesh(mat)
	if mesh == null:
		return null
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _add_body(faces: PackedVector3Array) -> void:
	if faces.is_empty():
		return
	var body := StaticBody3D.new()
	body.set_meta("audio_surface", "concrete")
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	cs.shape = shape
	body.add_child(cs)
	add_child(body)


# ------------------------------------------------------------------ ground

## One flat slab (the pavement everything sits on), out past the edge so the horizon isn't a cliff.
func _ground() -> void:
	var body := StaticBody3D.new()
	body.set_meta("audio_surface", "concrete")
	body.name = "CityFloor"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(half * 2.0 + 20.0, 2.0, half * 2.0 + 20.0)
	cs.shape = bs
	body.add_child(cs)
	body.position = Vector3(0, -1.0, 0)
	add_child(body)
	var g := Mesher.new()
	var big := half + GROUND_PAST
	var n := ceili(big * 2.0 / 50.0)
	var step := big * 2.0 / n
	for i in n:
		for j in n:
			var x0 := -big + i * step
			var z0 := -big + j * step
			var pieces: Array = [PackedVector2Array([Vector2(x0, z0), Vector2(x0 + step, z0),
				Vector2(x0 + step, z0 + step), Vector2(x0, z0 + step)])]
			for lake in _lakes:
				var next: Array = []
				for piece: PackedVector2Array in pieces:
					var res := Geometry2D.clip_polygons(piece, lake)
					var cw := 0
					for r: PackedVector2Array in res:
						cw += 1 if Geometry2D.is_polygon_clockwise(r) else 0
					for r: PackedVector2Array in res:
						# a hole comes back with the other winding: leave it out (water inside one tile)
						if cw == 0 or cw == res.size() or not Geometry2D.is_polygon_clockwise(r):
							next.append(r)
				pieces = next
			for piece: PackedVector2Array in pieces:
				g.poly(piece, 0.0, Color.WHITE)
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(null)
	var m := StandardMaterial3D.new()
	m.albedo_texture = _grey(UrbanSpot._slab_texture(), 0.85)  # the slab texture is warm: city pavement is grey
	m.albedo_color = Color(0.86, 0.87, 0.88)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(1.0 / 6.0, 1.0 / 6.0, 1.0 / 6.0)
	m.roughness = 0.92
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## The texture with most of its colour taken out (amount 1 = plain grey, keeping the light and dark).
static func _grey(tex: Texture2D, amount: float) -> ImageTexture:
	var img := tex.get_image()
	img.decompress()
	if img.has_mipmaps():
		img.clear_mipmaps()
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var l := c.r * 0.299 + c.g * 0.587 + c.b * 0.114
			img.set_pixel(x, y, Color(lerpf(c.r, l, amount), lerpf(c.g, l, amount), lerpf(c.b, l, amount), c.a))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Parks, squares, footpaths, roads and their centre lines: paint on the slab (it carries you).
func _flat_layers() -> void:
	var m := Mesher.new()
	for a: Array in _data["areas"]:
		var kind: String = a[0]
		var col: Color = {"grass": GRASS, "pitch": PITCH, "plaza": PLAZA, "pier": PLAZA}.get(kind, PLAZA)
		var y := Y_GRASS if kind in ["grass", "pitch"] else Y_PLAZA
		m.poly(_pts(a[1]), y, col)
	for p: Array in _data["paths"]:
		_ribbon(m, _pts(p[1]), float(p[0]), Y_PATH, PATH)
	for r: Array in _data["roads"]:
		_ribbon(m, _pts(r[1]), float(r[0]), Y_ROAD, ASPHALT)
	for r: Array in _data["roads"]:
		if float(r[0]) >= 9.0:
			_dashes(m, _pts(r[1]), Y_LINE)
	_add_mesh(m, _mat_flat, false)


## A strip of width w along a polyline, round joints so corners don't gap.
func _ribbon(m: Mesher, pts: PackedVector2Array, w: float, y: float, col: Color) -> void:
	var h := w * 0.5
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var d := b - a
		if d.length() < 0.05:
			continue
		var s := Vector2(-d.y, d.x).normalized() * h
		m.quad(Vector3(a.x + s.x, y, a.y + s.y), Vector3(b.x + s.x, y, b.y + s.y),
			Vector3(b.x - s.x, y, b.y - s.y), Vector3(a.x - s.x, y, a.y - s.y), Vector3.UP, col)
	for i in range(1, pts.size() - 1):          # joints
		var c := pts[i]
		var seg := 10
		for k in seg:
			var a0 := TAU * k / seg
			var a1 := TAU * (k + 1) / seg
			m.tri(Vector3(c.x, y, c.y), Vector3(c.x + cos(a0) * h, y, c.y + sin(a0) * h),
				Vector3(c.x + cos(a1) * h, y, c.y + sin(a1) * h), Vector3.UP, col)


## Dashed centre line: 3 m dashes, 6 m gaps.
func _dashes(m: Mesher, pts: PackedVector2Array, y: float) -> void:
	var carry := 0.0
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var len := a.distance_to(b)
		if len < 0.05:
			continue
		var d := (b - a) / len
		var s := Vector2(-d.y, d.x) * 0.07
		var t := carry
		while t < len:
			var t1 := minf(t + 3.0, len)
			var p0 := a + d * t
			var p1 := a + d * t1
			m.quad(Vector3(p0.x + s.x, y, p0.y + s.y), Vector3(p1.x + s.x, y, p1.y + s.y),
				Vector3(p1.x - s.x, y, p1.y - s.y), Vector3(p0.x - s.x, y, p0.y - s.y), Vector3.UP, LINE)
			t += 9.0
		carry = t - len


# ------------------------------------------------------------------ water

## Rivers / the bay sit below the pavement behind a quay wall and a railing you can't ride through.
func _water() -> void:
	var surf := Mesher.new()
	var quay := Mesher.new()
	var rail := Mesher.new()
	var walls := PackedVector3Array()
	if not _lakes.is_empty():       # one sheet under everything: it shows where the paving is cut away
		var big := half + GROUND_PAST
		surf.quad(Vector3(-big, Y_WATER, -big), Vector3(big, Y_WATER, -big), Vector3(big, Y_WATER, big),
			Vector3(-big, Y_WATER, big), Vector3.UP, WATER)
	for pond in _ponds:
		surf.poly(pond, Y_GRASS * 0.5, WATER.lightened(0.15))
	for flat: Array in _data["water"]:
		var p := _pts(flat)
		if not _touches_edge(p):
			continue
		var ccw := _area(p) > 0.0
		for e in _shore_bits(p):
			var a: Vector2 = e[0]
			var b: Vector2 = e[1]
			var d := b - a
			# out = toward the land (away from the water)
			var into := Vector2(-d.y, d.x) if ccw else Vector2(d.y, -d.x)
			var out3 := Vector3(-into.x, 0, -into.y).normalized()
			quay.quad(Vector3(a.x, Y_WATER - 0.5, a.y), Vector3(b.x, Y_WATER - 0.5, b.y),
				Vector3(b.x, 0.0, b.y), Vector3(a.x, 0.0, a.y), -out3, PAVING.darkened(0.25))
			# railing: top bar + posts every 2 m
			var len := d.length()
			var dn := d / len
			var sx := Vector2(-dn.y, dn.x) * 0.03
			for yy: float in [1.05, 0.55]:
				_bar(rail, a, b, yy, 0.03)
			var k := 0.0
			while k <= len:
				var q := a + dn * k
				_bar(rail, q - sx, q + sx, -1.0, 0.03)
				k += 2.0
			walls.append_array(PackedVector3Array([Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y), Vector3(b.x, 3.0, b.y),
				Vector3(a.x, 0, a.y), Vector3(b.x, 3.0, b.y), Vector3(a.x, 3.0, a.y)]))
	var wm := StandardMaterial3D.new()
	wm.albedo_color = WATER
	wm.roughness = 0.08
	wm.metallic = 0.2
	if surf.v.size() > 0:
		_add_mesh(surf, wm, false)
	_add_mesh(quay, _mat_flat, false)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.25, 0.27, 0.29)
	metal.metallic = 0.7
	metal.roughness = 0.4
	_add_mesh(rail, metal, false)
	var body := StaticBody3D.new()
	body.set_meta("audio_surface", "concrete")
	body.collision_layer = 1
	body.collision_mask = 0
	if not walls.is_empty():
		var cs := CollisionShape3D.new()
		var shape := ConcavePolygonShape3D.new()
		shape.backface_collision = true
		shape.set_faces(walls)
		cs.shape = shape
		body.add_child(cs)
	add_child(body)


## The water's edge in pieces of up to 2 m, leaving out the square's own edge and wherever a
## bridge leaves the bank (so the railing / wall doesn't block the bridge).
func _shore_bits(p: PackedVector2Array) -> Array:
	var out := []
	var bridges: Array = _data.get("bridges", [])
	for i in p.size():
		var a := p[i - 1]
		var b := p[i]
		if _on_edge(a) and _on_edge(b):
			continue
		var len := a.distance_to(b)
		if len < 0.1:
			continue
		var n := maxi(1, ceili(len / 2.0))
		for k in n:
			var q0 := a.lerp(b, float(k) / n)
			var q1 := a.lerp(b, float(k + 1) / n)
			var mid := (q0 + q1) * 0.5
			var open := false
			for br: Array in bridges:
				var bp := _pts(br[1])
				for j in range(1, bp.size()):
					var c := Geometry2D.get_closest_point_to_segment(mid, bp[j - 1], bp[j])
					if c.distance_to(mid) < float(br[0]) * 0.5 + 1.5:
						open = true
						break
				if open:
					break
			if not open:
				out.append([q0, q1])
	return out


## Bridge decks: a slab edge under the road (so it reads as a bridge over the water) and railings.
func _bridges() -> void:
	var deck := Mesher.new()
	var rail := Mesher.new()
	var water: Array[PackedVector2Array] = []
	for flat: Array in _data["water"]:
		water.append(_pts(flat))
	for br: Array in _data.get("bridges", []):
		var p := _pts(br[1])
		var h := float(br[0]) * 0.5 + 0.3
		for i in range(1, p.size()):
			var a := p[i - 1]
			var b := p[i]
			if a.distance_to(b) < 0.1:
				continue
			var over := false                   # only where it crosses the water
			for w in water:
				if Geometry2D.is_point_in_polygon((a + b) * 0.5, w):
					over = true
					break
			if not over:
				continue
			var d := (b - a).normalized()
			var s := Vector2(-d.y, d.x) * h
			for side: float in [1.0, -1.0]:
				var a2 := a + s * side
				var b2 := b + s * side
				var out := Vector3(s.x * side, 0, s.y * side)
				deck.quad(Vector3(a2.x, -1.2, a2.y), Vector3(b2.x, -1.2, b2.y), Vector3(b2.x, 0.04, b2.y),
					Vector3(a2.x, 0.04, a2.y), out, PAVING.darkened(0.2))
				_bar(rail, a2, b2, 1.05, 0.04)
			deck.quad(Vector3(a.x + s.x, -1.2, a.y + s.y), Vector3(b.x + s.x, -1.2, b.y + s.y),
				Vector3(b.x - s.x, -1.2, b.y - s.y), Vector3(a.x - s.x, -1.2, a.y - s.y), Vector3.DOWN, PAVING.darkened(0.4))
	_add_mesh(deck, _mat_flat)
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.25, 0.27, 0.29)
	metal.metallic = 0.7
	metal.roughness = 0.4
	_add_mesh(rail, metal, false)


## A thin square bar from a to b at height y (y < 0: a post from the ground to 1.05 m).
func _bar(m: Mesher, a: Vector2, b: Vector2, y: float, r: float) -> void:
	if y < 0.0:
		var c := (a + b) * 0.5
		var y0 := 0.0
		var y1 := 1.05
		for k in 4:
			var o0 := Vector2(r, r).rotated(PI * 0.5 * k)
			var o1 := Vector2(r, r).rotated(PI * 0.5 * (k + 1))
			var out := Vector3((o0 + o1).x, 0, (o0 + o1).y)
			m.quad(Vector3(c.x + o0.x, y0, c.y + o0.y), Vector3(c.x + o1.x, y0, c.y + o1.y),
				Vector3(c.x + o1.x, y1, c.y + o1.y), Vector3(c.x + o0.x, y1, c.y + o0.y), out, Color.WHITE)
		return
	var d := (b - a).normalized()
	var s := Vector2(-d.y, d.x) * r
	var A := Vector3(a.x, y, a.y)
	var B := Vector3(b.x, y, b.y)
	var S := Vector3(s.x, 0, s.y)
	var U := Vector3(0, r, 0)
	m.quad(A + S + U, B + S + U, B - S + U, A - S + U, Vector3.UP, Color.WHITE)
	m.quad(A + S - U, B + S - U, B + S + U, A + S + U, S, Color.WHITE)
	m.quad(A - S - U, B - S - U, B - S + U, A - S + U, -S, Color.WHITE)


func _touches_edge(p: PackedVector2Array) -> bool:
	for q in p:
		if _on_edge(q):
			return true
	return false


## Rivers and the bay run off the edge: push their edge points out so the water goes on past it.
func _sort_water() -> void:
	for flat: Array in _data["water"]:
		var p := _pts(flat)
		if p.size() < 3:
			continue
		if not _touches_edge(p):
			_ponds.append(p)
			continue
		var ext := PackedVector2Array()
		for q in p:
			var e := q
			if absf(absf(q.x) - half) < 0.5:
				e.x = signf(q.x) * (half + GROUND_PAST)
			if absf(absf(q.y) - half) < 0.5:
				e.y = signf(q.y) * (half + GROUND_PAST)
			ext.append(e)
		_lakes.append(ext)


func _on_edge(p: Vector2) -> bool:
	return absf(absf(p.x) - half) < 0.5 or absf(absf(p.y) - half) < 0.5


static func _area(p: PackedVector2Array) -> float:
	var a := 0.0
	for i in p.size():
		a += p[i - 1].x * p[i].y - p[i].x * p[i - 1].y
	return a * 0.5


# ------------------------------------------------------------------ buildings

## The facade styles, each one bay of wall (BAY wide, a storey tall) tinted per building by vertex
## colour. Roofs sample a plain wall texel (uv 0.03) of the building's style.
func _make_building_material() -> void:
	_mat_bld.clear()
	for style in 5:
		_mat_bld.append(_facade_material(style))


func _facade_material(style: int) -> StandardMaterial3D:
	var S := 64
	var img := Image.create_empty(S, S, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11 + style
	for y in S:
		for x in S:
			img.set_pixel(x, y, _facade_texel(style, (x + 0.5) / S, (y + 0.5) / S, rng))
	img.generate_mipmaps()
	var m := StandardMaterial3D.new()
	m.albedo_texture = ImageTexture.create_from_image(img)
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 0.35 if style == FACADE_GLASS else 0.85
	m.metallic_specular = 0.7 if style == FACADE_GLASS else 0.5
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


## One texel of a facade style; u across the bay, v down the storey (0 = top).
func _facade_texel(style: int, u: float, v: float, rng: RandomNumberGenerator) -> Color:
	var c := Color(0.86, 0.86, 0.86) * rng.randf_range(0.96, 1.03)
	var glass := func(top: float) -> Color:          # dark glass, a little sky in its top part
		var g := 0.16 + 0.10 * (1.0 - clampf((v - top) * 2.0, 0.0, 1.0))
		return Color(g * 0.8, g * 0.9, g * 1.1)
	match style:
		FACADE_GRID:
			if u > 0.2 and u < 0.8 and v > 0.18 and v < 0.78:
				c = Color(0.5, 0.5, 0.5) if absf(u - 0.5) < 0.02 else glass.call(0.18)
			elif v >= 0.78 and v < 0.84 and u > 0.17 and u < 0.83:
				c = Color(0.95, 0.95, 0.95)             # sill
		FACADE_BRICK:
			# courses every ~8 cm, staggered joints; two tall sash windows with stone lintels
			var row := floori(v * 40.0)
			var joint := fmod(u * 13.0 + (0.5 if row % 2 == 1 else 0.0), 1.0) < 0.08
			if fmod(v * 40.0, 1.0) < 0.16 or joint:
				c = Color(0.70, 0.70, 0.68)             # mortar
			else:
				c *= rng.randf_range(0.86, 1.04)
			for w0: float in [0.14, 0.58]:
				if u > w0 and u < w0 + 0.28:
					if v > 0.22 and v < 0.84:
						c = Color(0.92, 0.92, 0.9) if absf(v - 0.5) < 0.015 or absf(u - w0) < 0.02 or absf(u - w0 - 0.28) < 0.02 else glass.call(0.22)
					elif v > 0.15 and v <= 0.22:
						c = Color(0.97, 0.95, 0.9)      # lintel
					elif v >= 0.84 and v < 0.88:
						c = Color(0.95, 0.94, 0.9)      # sill
		FACADE_STONE:
			c *= 1.0 - 0.06 * float(floori(v * 6.0) % 2)   # coursed stone bands
			if v < 0.07:
				c = Color(0.97, 0.97, 0.95)             # cornice / string course
			elif v < 0.10:
				c = Color(0.62, 0.62, 0.62)             # its shadow line
			elif u > 0.1 and u < 0.9 and v > 0.26 and v < 0.80:
				var mull := absf(u - 0.367) < 0.015 or absf(u - 0.633) < 0.015
				c = Color(0.35, 0.35, 0.36) if mull else glass.call(0.26)
		FACADE_GLASS:
			if v > 0.80:
				c = Color(0.62, 0.64, 0.68)             # spandrel panel
			elif u < 0.03 or u > 0.97:
				c = Color(0.85, 0.86, 0.88)             # mullion
			else:
				var g := 0.62 + 0.28 * (1.0 - v) + 0.05 * sin(u * 6.0)
				c = Color(g * 0.78, g * 0.9, g * 1.08)  # sky in the glass (tinted steel blue by the building)
		FACADE_SHOP:
			if v < 0.20:
				c = Color(0.32, 0.30, 0.29)             # sign band
			elif u < 0.05 or u > 0.95 or v > 0.93:
				c = Color(0.25, 0.25, 0.26)             # frame, stall riser
			else:
				var g := 0.12 + 0.18 * smoothstep(0.85, 0.3, v)
				c = Color(g * 1.25, g * 1.1, g * 0.9)   # shop window: warm lit inside
				if absf(u - 0.5) < 0.012:
					c = Color(0.25, 0.25, 0.26)
	c.a = 1.0
	return c


## Footprints pushed up to their height (OSM height / levels, else a typical height for the city),
## chunked 120 m square so each piece of mesh / collision stays small.
func _buildings() -> void:
	var pal: Array = PALETTES.get(str(_data.get("palette", "")), PALETTES["london"])
	var ny := str(_data.get("palette")) == "newyork"
	var chunks := {}                                  # [chunk, style] -> Mesher
	var mesher := func(key: Vector2i, style: int) -> Mesher:
		var k := [key, style]
		if not chunks.has(k):
			var mm := Mesher.new()
			mm.collide = true
			chunks[k] = mm
		return chunks[k]
	var idx := 0
	for b: Array in _data["buildings"]:
		idx += 1
		var h: float = maxf(float(b[0]), 3.0)
		var p := _pts(b[1])
		if p.size() < 3:
			continue
		if _area(p) < 0.0:
			p.reverse()
		_footprints.append(p)
		var c := p[0]
		var key := Vector2i(floori(c.x / 120.0), floori(c.y / 120.0))
		var pi := (idx * 7919) % pal.size()
		var col: Color = pal[pi]
		# a style per building (the same all round it): towers glass; NY's red-brown is brick
		var style: int = [FACADE_GRID, FACADE_BRICK, FACADE_STONE][(idx * 13) % 3]
		if ny and pi == 0:
			style = FACADE_BRICK
		if h > 90.0 and ny:
			col = Color(0.46, 0.53, 0.60)               # towers: glass and steel
			style = FACADE_GLASS
		elif h > 60.0 and style == FACADE_BRICK:
			style = FACADE_STONE
		col = col * (0.93 + 0.12 * float((idx * 31) % 10) / 10.0)
		col.a = 1.0
		# most mid-rise blocks have shops along the street (not the towers, not small sheds)
		var shop := h >= 9.0 and style != FACADE_GLASS and idx % 4 != 0
		var g0 := SHOP_H if shop else 0.0
		var wall: Mesher = mesher.call(key, style)
		var shop_m: Mesher = mesher.call(key, FACADE_SHOP) if shop else null
		var run := 0.0
		for i in p.size():
			var a := p[i - 1]
			var e := p[i]
			var len := a.distance_to(e)
			if len < 0.01:
				continue
			var d := (e - a) / len
			var out := Vector3(d.y, 0, -d.x)            # ccw (area > 0) in x / z
			var u0 := run / BAY
			var u1 := (run + len) / BAY
			if shop:
				var su1 := u0 + len / (BAY * 1.4)       # wider shop bays
				_wall(shop_m, a, e, 0.0, g0, out, col.lightened(0.15), u0, su1, 1.0, 0.0)
			# upper wall: up to STREET_DARK_H shaded toward the street, the rest plain
			var mid := minf(h, maxf(STREET_DARK_H, g0))
			var dk := func(y: float) -> Color: return col * lerpf(STREET_DARK, 1.0, clampf(y / STREET_DARK_H, 0.0, 1.0))
			if mid > g0:
				_wall(wall, a, e, g0, mid, out, dk.call(g0), u0, u1, (h - g0) / FLOOR_H, (h - mid) / FLOOR_H, dk.call(mid))
			if h > mid:
				_wall(wall, a, e, mid, h, out, col, u0, u1, (h - mid) / FLOOR_H, 0.0)
			run += len
		# roof (plain wall texel, a bit darker)
		var idxs := Geometry2D.triangulate_polygon(p)
		var rc := col.darkened(0.3)
		var ruv := Vector2(0.03, 0.03) if style != FACADE_GLASS else Vector2(0.5, 0.9)
		for i in range(0, idxs.size(), 3):
			var a := p[idxs[i]]
			var e := p[idxs[i + 1]]
			var f := p[idxs[i + 2]]
			wall.tri(Vector3(a.x, h, a.y), Vector3(e.x, h, e.y), Vector3(f.x, h, f.y), Vector3.UP, rc, ruv, ruv, ruv)
	for k: Array in chunks:
		var m: Mesher = chunks[k]
		_add_mesh(m, _mat_bld[k[1]])
		_add_body(m.faces)


## One wall strip from y0 to y1 between footprint corners a and e; v0 / v1 the texture rows at the
## bottom / top, col at the bottom (col_top at the top, if given: a gradient up the wall).
func _wall(m: Mesher, a: Vector2, e: Vector2, y0: float, y1: float, out: Vector3, col: Color,
		u0: float, u1: float, v0: float, v1: float, col_top: Variant = null) -> void:
	var n0 := m.v.size()
	m.quad(Vector3(a.x, y0, a.y), Vector3(e.x, y0, e.y), Vector3(e.x, y1, e.y), Vector3(a.x, y1, a.y),
		out, col, Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1))
	if col_top is Color:
		for i in range(n0, m.v.size()):
			if m.v[i].y > (y0 + y1) * 0.5:
				m.c[i] = col_top


## The sun alone leaves the shaded side of a street black and every shaded wall the same: a soft
## light from the other way (no shadows) stands in for the sun bouncing off the facades opposite.
func _fill_light() -> void:
	# [yaw off the sun's, energy]: mostly from straight across the street, some from either side
	for f: Array in [[180.0, 0.45], [90.0, 0.25], [-90.0, 0.25]]:
		var fill := DirectionalLight3D.new()
		fill.name = "StreetBounce"
		fill.rotation_degrees = Vector3(-22.0, 35.0 + float(f[0]), 0.0)   # the sun: main.gd (-52, 35)
		fill.light_energy = f[1]
		fill.light_color = Color(1.0, 0.94, 0.86)                   # warm: off sunlit stone and brick
		fill.shadow_enabled = false
		fill.light_specular = 0.0
		fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
		add_child(fill)


# ------------------------------------------------------------------ trees, edge, start

func _trees() -> void:
	var list: Array = _data["trees"]
	if list.is_empty():
		return
	# the trail world's broadleaf trees (Trees.broadleaf: trunk, limbs, a crown of leaf clusters,
	# swaying in the wind), street-tree sized, each its own shape and green
	var trunks := TrailRocks.Geo.new()
	trunks.collide = false
	var foliage := TrailRocks.Geo.new()
	foliage.collide = false
	var body := StaticBody3D.new()
	body.set_meta("audio_surface", "concrete")
	body.name = "Trees"
	body.collision_layer = 1
	body.collision_mask = 0
	var rng := RandomNumberGenerator.new()
	for i in list.size():
		var t: Array = list[i]
		var p := Vector3(float(t[0]), 0, float(t[1]))
		rng.seed = hash(Vector2i(roundi(p.x * 10.0), roundi(p.z * 10.0)))
		var h := rng.randf_range(7.0, 11.0)
		Trees.broadleaf(trunks, foliage, rng, p, h)
		var cs := CollisionShape3D.new()
		var shape := CylinderShape3D.new()
		shape.radius = 0.08 + h * 0.025
		shape.height = 3.0
		cs.shape = shape
		cs.position = p + Vector3(0, 1.5, 0)
		body.add_child(cs)
	var mat := Trees.material()
	for g: TrailRocks.Geo in [trunks, foliage]:
		var mi := MeshInstance3D.new()
		mi.mesh = g.mesh(mat)
		add_child(mi)
	add_child(body)


## Invisible walls round the square, so you can't ride off the city.
func _edge_walls() -> void:
	var body := StaticBody3D.new()
	body.set_meta("audio_surface", "concrete")
	body.collision_layer = 1
	body.collision_mask = 0
	for k in 4:
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		var along := half * 2.0 + 2.0
		bs.size = Vector3(along, 8.0, 1.0) if k < 2 else Vector3(1.0, 8.0, along)
		cs.shape = bs
		cs.position = [Vector3(0, 4, -half - 0.5), Vector3(0, 4, half + 0.5),
			Vector3(-half - 0.5, 4, 0), Vector3(half + 0.5, 4, 0)][k]
		body.add_child(cs)
	add_child(body)


func inside_building(p: Vector2) -> bool:
	for f in _footprints:
		if Geometry2D.is_point_in_polygon(p, f):
			return true
	return false


## The start: the open ground nearest the centre (the famous spot is the centre), facing the
## longest clear run.
func _find_spawn() -> void:
	var best := Vector2.ZERO
	var found := false
	for r in range(0, 120, 2):
		for k in maxi(1, r * 2):
			var p := Vector2(r, 0).rotated(TAU * k / maxi(1, r * 2))
			if not _blocked(p, 6.0):       # room for the chase camera too
				best = p
				found = true
				break
		if found:
			break
	var best_yaw := 0.0
	var best_run := -1.0
	for k in 16:
		var yaw := TAU * k / 16.0
		var dir := Vector2(-sin(yaw), -cos(yaw))      # the bike faces -Z at yaw 0
		var run := 0.0
		while run < 60.0 and not _blocked(best + dir * run, 1.5):
			run += 2.0
		if run > best_run:
			best_run = run
			best_yaw = yaw
	spawn = Vector3(best.x, 0.0, best.y)
	spawn_yaw = rad_to_deg(best_yaw)


func _blocked(p: Vector2, r: float) -> bool:
	if absf(p.x) > half - 3.0 or absf(p.y) > half - 3.0:
		return true
	for o: Vector2 in [Vector2.ZERO, Vector2(r, 0), Vector2(-r, 0), Vector2(0, r), Vector2(0, -r)]:
		if inside_building(p + o):
			return true
	for t: Array in _data["trees"]:
		if p.distance_to(Vector2(float(t[0]), float(t[1]))) < r:
			return true
	return false


# ------------------------------------------------------------------ street detail
# Positions come from tools/osm_spots.py ("detail"); each kind is one MultiMesh (+ colliders).

func _detail() -> void:
	var d: Dictionary = _data.get("detail", {})
	if d.is_empty():
		return
	var body := StaticBody3D.new()
	body.set_meta("audio_surface", "concrete")
	body.name = "StreetFurniture"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	_lamps(d.get("lamps", []), body)
	_cars(d.get("cars", []), body)
	_bins(d.get("bins", []), body, false)
	_bins(d.get("hydrants", []), body, true)
	_crossings(d.get("crossings", []))
	_awnings(d.get("awnings", []))
	_roof_units(d.get("roof", []))
	_water_towers(d.get("towers", []))


func _mat(c: Color, rough := 0.8, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _multi(mesh: Mesh, xfs: Array[Transform3D], colors: Array[Color] = [], shadows := true) -> void:
	if xfs.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xfs.size()
	for i in xfs.size():
		mm.set_instance_transform(i, xfs[i])
		if mm.use_colors:
			mm.set_instance_color(i, colors[i])
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


## A mesh from boxes: [centre, size, surface] with one material per surface.
func _boxes(parts: Array, mats: Array) -> ArrayMesh:
	var st: Array[SurfaceTool] = []
	for m in mats:
		var t := SurfaceTool.new()
		t.begin(Mesh.PRIMITIVE_TRIANGLES)
		st.append(t)
	for p: Array in parts:
		var bm := BoxMesh.new()
		bm.size = p[1]
		var arr := bm.get_mesh_arrays()
		var t: SurfaceTool = st[int(p[2]) if p.size() > 2 else 0]
		var xf := Transform3D(p[3] if p.size() > 3 else Basis(), p[0])
		t.append_from(_mesh_of(arr), 0, xf)
	var out := ArrayMesh.new()
	for i in st.size():
		var a := st[i].commit_to_arrays()
		if (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).is_empty():
			continue
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		out.surface_set_material(out.get_surface_count() - 1, mats[i])
	return out


func _mesh_of(arr: Array) -> ArrayMesh:
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


func _lamps(list: Array, body: StaticBody3D) -> void:
	var dark := _mat(Color(0.16, 0.17, 0.18), 0.5, 0.6)
	var glow := _mat(Color(1.0, 0.95, 0.82), 0.4)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.9, 0.7)
	glow.emission_energy_multiplier = 0.6
	# arm reaches toward -Z (over the road)
	var mesh := _boxes([[Vector3(0, 3.1, 0), Vector3(0.14, 6.2, 0.14), 0], [Vector3(0, 6.15, -0.8), Vector3(0.08, 0.08, 1.7), 0],
		[Vector3(0, 6.05, -1.55), Vector3(0.32, 0.14, 0.6), 0], [Vector3(0, 5.97, -1.55), Vector3(0.26, 0.03, 0.5), 1],
		[Vector3(0, 0.3, 0), Vector3(0.26, 0.6, 0.26), 0]], [dark, glow])
	var xfs: Array[Transform3D] = []
	var shape := CylinderShape3D.new()
	shape.radius = 0.1
	shape.height = 6.0
	for l: Array in list:
		var p := Vector3(float(l[0]), 0, float(l[1]))
		var yaw := atan2(-float(l[2]), -float(l[3]))
		xfs.append(Transform3D(Basis(Vector3.UP, yaw), p))
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = p + Vector3(0, 3.0, 0)
		body.add_child(cs)
	_multi(mesh, xfs)


const CAR_COLOURS := [Color(0.75, 0.75, 0.76), Color(0.12, 0.12, 0.13), Color(0.92, 0.92, 0.90), Color(0.55, 0.08, 0.07),
	Color(0.10, 0.20, 0.42), Color(0.35, 0.37, 0.40), Color(0.85, 0.68, 0.10), Color(0.22, 0.32, 0.22)]


func _cars(list: Array, body: StaticBody3D) -> void:
	var paint := _mat(Color.WHITE, 0.35, 0.3)
	paint.vertex_color_use_as_albedo = true
	var glass := _mat(Color(0.08, 0.10, 0.12), 0.1, 0.2)
	var tyre := _mat(Color(0.05, 0.05, 0.05), 0.9)
	var mesh := _boxes([[Vector3(0, 0.62, 0), Vector3(1.78, 0.62, 4.3), 0], [Vector3(0, 1.17, 0.25), Vector3(1.6, 0.5, 2.2), 1],
		[Vector3(0, 1.43, 0.25), Vector3(1.5, 0.04, 2.0), 0],
		[Vector3(0.82, 0.33, 1.35), Vector3(0.24, 0.66, 0.66), 2], [Vector3(-0.82, 0.33, 1.35), Vector3(0.24, 0.66, 0.66), 2],
		[Vector3(0.82, 0.33, -1.35), Vector3(0.24, 0.66, 0.66), 2], [Vector3(-0.82, 0.33, -1.35), Vector3(0.24, 0.66, 0.66), 2]],
		[paint, glass, tyre])
	var xfs: Array[Transform3D] = []
	var cols: Array[Color] = []
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.78, 1.4, 4.3)
	for c: Array in list:
		var p := Vector3(float(c[0]), 0, float(c[1]))
		var b := Basis(Vector3.UP, deg_to_rad(float(c[2])))
		xfs.append(Transform3D(b, p))
		cols.append(CAR_COLOURS[int(c[3]) % CAR_COLOURS.size()])
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.transform = Transform3D(b, p + Vector3(0, 0.75, 0))
		body.add_child(cs)
	_multi(mesh, xfs, cols)


func _bins(list: Array, body: StaticBody3D, hydrant: bool) -> void:
	if list.is_empty():
		return
	var c := Color(0.62, 0.1, 0.08) if str(_data.get("palette")) == "newyork" else Color(0.85, 0.80, 0.20)
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 10
	mesh.rings = 1
	if hydrant:
		mesh.top_radius = 0.13
		mesh.bottom_radius = 0.16
		mesh.height = 0.75
		mesh.material = _mat(c, 0.5)
	else:
		mesh.top_radius = 0.3
		mesh.bottom_radius = 0.27
		mesh.height = 0.95
		mesh.material = _mat(Color(0.20, 0.26, 0.22), 0.6, 0.4)
	var xfs: Array[Transform3D] = []
	var shape := CylinderShape3D.new()
	shape.radius = mesh.top_radius
	shape.height = mesh.height
	for b: Array in list:
		var p := Vector3(float(b[0]), mesh.height * 0.5, float(b[1]))
		xfs.append(Transform3D(Basis(), p))
		var cs := CollisionShape3D.new()
		cs.shape = shape
		cs.position = p
		body.add_child(cs)
	_multi(mesh, xfs)


## Zebra stripes across the road, 3 m long, 0.5 m wide every metre.
func _crossings(list: Array) -> void:
	var m := Mesher.new()
	for c: Array in list:
		var p := Vector2(float(c[0]), float(c[1]))
		var yaw := deg_to_rad(float(c[2]))
		var along := Vector2(sin(yaw), cos(yaw))
		var across := Vector2(along.y, -along.x)
		var w := float(c[3]) - 1.0
		var k := -w * 0.5 + 0.25
		while k < w * 0.5:
			var q := p + across * k
			var a := q - along * 1.5 - across * 0.25
			var b := q + along * 1.5 - across * 0.25
			var e := q + along * 1.5 + across * 0.25
			var f := q - along * 1.5 + across * 0.25
			m.quad(Vector3(a.x, Y_LINE, a.y), Vector3(b.x, Y_LINE, b.y), Vector3(e.x, Y_LINE, e.y), Vector3(f.x, Y_LINE, f.y), Vector3.UP, LINE)
			k += 1.0
	_add_mesh(m, _mat_flat, false)


const AWNING_COLOURS := [Color(0.55, 0.12, 0.10), Color(0.12, 0.30, 0.20), Color(0.15, 0.22, 0.40), Color(0.78, 0.62, 0.20),
	Color(0.25, 0.25, 0.26), Color(0.80, 0.78, 0.72)]


## Shop awnings: a sloped canvas out from the facade over the pavement, with a valance.
func _awnings(list: Array) -> void:
	var m := Mesher.new()
	for a: Array in list:
		var p0 := Vector2(float(a[0]), float(a[1]))
		var p1 := Vector2(float(a[2]), float(a[3]))
		var d := (p1 - p0).normalized()
		var o := Vector2(d.y, -d.x) * 1.4            # outward (footprints are ccw)
		var col: Color = AWNING_COLOURS[int(a[4]) % AWNING_COLOURS.size()]
		var A := Vector3(p0.x, 3.4, p0.y) + Vector3(d.y, 0, -d.x) * 0.02
		var B := Vector3(p1.x, 3.4, p1.y) + Vector3(d.y, 0, -d.x) * 0.02
		var C := Vector3(p1.x + o.x, 2.85, p1.y + o.y)
		var D := Vector3(p0.x + o.x, 2.85, p0.y + o.y)
		var up := (B - A).cross(D - A).normalized()
		if up.y < 0.0:
			up = -up
		m.quad(A, B, C, D, up, col)
		m.quad(A, B, C, D, -up, col.darkened(0.3))
		var out := Vector3(o.x, 0, o.y).normalized()
		m.quad(D, C, C - Vector3(0, 0.3, 0), D - Vector3(0, 0.3, 0), out, col.darkened(0.1))
		m.quad(D, C, C - Vector3(0, 0.3, 0), D - Vector3(0, 0.3, 0), -out, col.darkened(0.4))
	var mat := _mat(Color.WHITE, 0.9)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	_add_mesh(m, mat)


func _roof_units(list: Array) -> void:
	var mesh := BoxMesh.new()
	mesh.material = _mat(Color(0.62, 0.62, 0.60), 0.6, 0.3)
	var xfs: Array[Transform3D] = []
	for r: Array in list:
		var size := Vector3(float(r[3]), float(r[5]), float(r[4]))
		xfs.append(Transform3D(Basis.from_scale(size), Vector3(float(r[0]), float(r[2]) + size.y * 0.5, float(r[1]))))
	_multi(mesh, xfs)


## New York water towers: a wooden tank on steel legs with a cone roof.
func _water_towers(list: Array) -> void:
	if list.is_empty():
		return
	var tank := CylinderMesh.new()
	tank.top_radius = 1.6
	tank.bottom_radius = 1.6
	tank.height = 3.2
	tank.radial_segments = 14
	tank.rings = 1
	tank.material = _mat(Color(0.42, 0.30, 0.20), 0.9)
	var roof := CylinderMesh.new()
	roof.top_radius = 0.05
	roof.bottom_radius = 1.75
	roof.height = 1.1
	roof.radial_segments = 14
	roof.rings = 1
	roof.material = _mat(Color(0.20, 0.20, 0.21), 0.6, 0.5)
	var legs := _boxes([[Vector3(1.0, 1.25, 1.0), Vector3(0.14, 2.5, 0.14)], [Vector3(-1.0, 1.25, 1.0), Vector3(0.14, 2.5, 0.14)],
		[Vector3(1.0, 1.25, -1.0), Vector3(0.14, 2.5, 0.14)], [Vector3(-1.0, 1.25, -1.0), Vector3(0.14, 2.5, 0.14)],
		[Vector3(0, 2.45, 0), Vector3(2.4, 0.1, 2.4)]], [_mat(Color(0.15, 0.15, 0.16), 0.5, 0.6)])
	var t: Array[Transform3D] = []
	var r: Array[Transform3D] = []
	var l: Array[Transform3D] = []
	for w: Array in list:
		var p := Vector3(float(w[0]), float(w[2]), float(w[1]))
		l.append(Transform3D(Basis(), p))
		t.append(Transform3D(Basis(), p + Vector3(0, 2.5 + 1.6, 0)))
		r.append(Transform3D(Basis(), p + Vector3(0, 2.5 + 3.2 + 0.55, 0)))
	_multi(tank, t)
	_multi(roof, r)
	_multi(legs, l)
