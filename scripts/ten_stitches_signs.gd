class_name TenStitchesSigns
extends Node3D
## Ten Stitches' timber: the start gate and its board, a numbered post where each section starts, a small arrow where
## an expert line leaves, a pair of white-topped stakes at each checkpoint, and the finish. Where they stand comes from
## the trail's file (tools/ten_stitches/signs.py finds spots clear of rocks, trees and every line).

const FAR := 90.0            # metres the timber is drawn to
const FAR_TEXT := 38.0
const TIMBER := Color(0.36, 0.26, 0.17)
const PLANK := Color(0.47, 0.36, 0.24)
const BOARD := Color(0.085, 0.10, 0.09)
const CREAM := Color(0.90, 0.87, 0.78)
const BLACK := Color(0.03, 0.03, 0.035)

var terrain: Terrain
var _st: SurfaceTool
var _mat: Material
var _solid: StaticBody3D


static func create(t: Terrain, mat: Material) -> TenStitchesSigns:
	var n := TenStitchesSigns.new()
	n.name = "Signs"
	n.terrain = t
	n._mat = mat
	n._build()
	return n


func _build() -> void:
	_solid = StaticBody3D.new()
	_solid.set_meta("surface", "wood")
	add_child(_solid)
	for s: Dictionary in TenStitches.data().get("signs", []):
		var p := Vector3(float(s["x"]), 0.0, float(s["z"]))
		p.y = terrain.get_height(p.x, p.z)
		var to := Vector3(float(s["hx"]), 0.0, float(s["hz"])).normalized()
		var root := Node3D.new()
		# (its own +z looks back up the trail at whoever's coming; +x is their right)
		root.transform = Transform3D(Basis.looking_at(to, Vector3.UP), p)
		add_child(root)
		_st = SurfaceTool.new()
		_st.begin(Mesh.PRIMITIVE_TRIANGLES)
		match str(s["kind"]):
			"gate":
				_gate(root, float(s["half"]))
			"finish":
				_finish(root, float(s["half"]))
			"board":
				_info(root)
			"bench":
				_bench(root)
			"post":
				_post(root, str(s["text"]))
			"arrow":
				_arrow(root, float(s["side"]))
			"check":
				_stake()
		_st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.mesh = _st.commit()
		mi.material_override = _mat
		mi.visibility_range_end = FAR
		root.add_child(mi)


# ---------------------------------------------------------------- what they are

func _gate(root: Node3D, half: float) -> void:
	# two peeled logs, a third across the top, braces, and the name hung under it
	var top := 3.55
	for q: float in [-1.0, 1.0]:
		var x := half * q
		var foot := _ground(root, x, 0.0)
		_log(Vector3(x, foot - 0.4, 0.0), Vector3(x * 0.985, top + 0.25, 0.0), 0.15, TIMBER)
		_log(Vector3(x * 0.99, top - 0.75, 0.0), Vector3(x * 0.62, top - 0.06, 0.0), 0.07, PLANK)
		_hit(root, Vector3(x, (foot + top) * 0.5, 0.0), 0.15, top - foot + 0.4)
	_log(Vector3(-half - 0.45, top, 0.02), Vector3(half + 0.45, top + 0.05, -0.02), 0.13, TIMBER)
	_box(Vector3(0.0, top - 0.50, 0.0), Vector3(2.15, 0.46, 0.05), BOARD, 0.0)
	for x: float in [-0.95, 0.95]:
		_box(Vector3(x, top - 0.18, 0.0), Vector3(0.03, 0.24, 0.03), BLACK, 0.0)
	_text(root, TenStitches.TITLE.to_upper(), Vector3(0.0, top - 0.50, 0.032), 0.30, true)
	for x: float in [-0.93, 0.93]:
		_diamond(Vector3(x, top - 0.50, 0.032), 0.12)


func _finish(root: Node3D, half: float) -> void:
	var top := 3.75
	for q: float in [-1.0, 1.0]:
		var x := half * q
		var foot := _ground(root, x, 0.0)
		_log(Vector3(x, foot - 0.4, 0.0), Vector3(x * 0.98, top + 0.2, 0.0), 0.16, TIMBER)
		_hit(root, Vector3(x, (foot + top) * 0.5, 0.0), 0.16, top - foot + 0.4)
		# a couple of cut rounds leaning on each post
		_log(Vector3(x + 0.38 * q, foot - 0.05, 0.25), Vector3(x + 0.38 * q, foot + 0.38, 0.22), 0.21, PLANK)
	_log(Vector3(-half - 0.4, top, 0.0), Vector3(half + 0.4, top + 0.06, 0.0), 0.13, TIMBER)
	_box(Vector3(0.0, top - 0.50, 0.0), Vector3(1.75, 0.50, 0.05), CREAM * 0.92, 0.0)
	for x: float in [-0.75, 0.75]:
		_box(Vector3(x, top - 0.18, 0.0), Vector3(0.03, 0.22, 0.03), BLACK, 0.0)
	_text(root, "FINISH", Vector3(0.0, top - 0.50, 0.032), 0.34, true, BLACK)


func _info(root: Node3D) -> void:
	for x: float in [-0.62, 0.62]:
		_box(Vector3(x, 0.75 + _ground(root, x, 0.0) * 0.5, 0.0), Vector3(0.10, 2.4, 0.10), TIMBER, 0.0)
	_box(Vector3(0.0, 1.36, 0.06), Vector3(1.40, 1.02, 0.04), BOARD, 0.0)
	_box(Vector3(0.0, 1.95, 0.05), Vector3(1.62, 0.07, 0.30), PLANK, 0.0)       # a little roof
	_diamond(Vector3(-0.11, 1.70, 0.085), 0.10)
	_diamond(Vector3(0.11, 1.70, 0.085), 0.10)
	var src := TenStitches.data()
	_text(root, TenStitches.TITLE.to_upper(), Vector3(0.0, 1.47, 0.085), 0.19, true)
	_text(root, "DOUBLE BLACK · EXPERTS ONLY", Vector3(0.0, 1.30, 0.085), 0.072, false)
	_text(root, "%.1f km · %d m down · %d sections" % [float(src.get("length", 0.0)) / 1000.0, roundi(float(src.get("drop", 0.0))), _sections()], Vector3(0.0, 1.17, 0.085), 0.062, false)
	_text(root, "Look before you ride it.\nArrows mark the harder lines.", Vector3(0.0, 0.99, 0.085), 0.058, false)


func _sections() -> int:
	return (TenStitches.data().get("signs", []) as Array).filter(func(s: Dictionary) -> bool: return str(s["kind"]) == "post" and not str(s["text"]).begins_with("|")).size()


func _bench(root: Node3D) -> void:
	# half a log on two rounds, for watching the last jump
	for x: float in [-0.7, 0.7]:
		var y := _ground(root, x, 0.0)
		_log(Vector3(x, y - 0.1, -0.22), Vector3(x, y + 0.36, -0.22), 0.17, TIMBER)
	_box(Vector3(0.0, _ground(root, 0.0, 0.0) + 0.41, -0.22), Vector3(2.0, 0.11, 0.36), PLANK, 0.0)


func _post(root: Node3D, what: String) -> void:
	var bits := what.split("|")
	_box(Vector3(0.0, 0.42, -0.04), Vector3(0.09, 1.5, 0.07), TIMBER, 0.0)
	_box(Vector3(0.0, 0.98, 0.015), Vector3(0.62, 0.36, 0.035), BOARD, 0.0)
	if bits[0] == "":            # (The Knot, after the tenth: no number)
		for x: float in [-0.075, 0.075]:
			_diamond(Vector3(x, 1.06, 0.036), 0.068)
	else:
		_text(root, bits[0], Vector3(0.0, 1.055, 0.036), 0.17, true)
	_text(root, bits[1].to_upper(), Vector3(0.0, 0.875, 0.036), 0.070, false)


func _arrow(root: Node3D, side: float) -> void:
	_box(Vector3(0.0, 0.32, -0.035), Vector3(0.07, 1.2, 0.06), TIMBER, 0.0)
	_box(Vector3(0.0, 0.78, 0.015), Vector3(0.44, 0.24, 0.03), CREAM * 0.9, 0.0)
	_diamond(Vector3(-0.12 * side - 0.055, 0.78, 0.034), 0.062)
	_diamond(Vector3(-0.12 * side + 0.055, 0.78, 0.034), 0.062)
	# the arrow, pointing the way the line leaves
	var a := Vector3(0.06 * side, 0.78, 0.034)
	_quad(a + Vector3(-0.02 * side, -0.018, 0.0), Vector3(0.07 * side, 0.0, 0.0), Vector3(0.0, 0.036, 0.0), BLACK, side < 0.0)
	_tri(a + Vector3(0.045 * side, 0.06, 0.0), a + Vector3(0.125 * side, 0.0, 0.0), a + Vector3(0.045 * side, -0.06, 0.0), BLACK, side < 0.0)


func _stake() -> void:
	_box(Vector3(0.0, 0.25, 0.0), Vector3(0.055, 1.0, 0.055), TIMBER, 0.0)
	_box(Vector3(0.0, 0.68, 0.0), Vector3(0.062, 0.16, 0.062), CREAM, 0.0)


# ---------------------------------------------------------------- the pieces

## How far the ground is above (or below) a sign's own foot, x across and z back up the trail.
func _ground(root: Node3D, x: float, z: float) -> float:
	var p := root.transform * Vector3(x, 0.0, z)
	return terrain.get_height(p.x, p.z) - root.transform.origin.y


func _hit(root: Node3D, at: Vector3, r: float, h: float) -> void:
	var c := CylinderShape3D.new()
	c.radius = r
	c.height = h
	var cs := CollisionShape3D.new()
	cs.shape = c
	cs.transform = root.transform * Transform3D(Basis.IDENTITY, at)
	_solid.add_child(cs)


func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color, flip := false) -> void:
	_st.set_smooth_group(-1)
	for v: Vector3 in ([a, c, b] if flip else [a, b, c]):
		_st.set_color(col)
		_st.add_vertex(v)


func _quad(o: Vector3, u: Vector3, v: Vector3, col: Color, flip := false) -> void:
	_tri(o, o + v, o + u + v, col, flip)
	_tri(o, o + u + v, o + u, col, flip)


func _box(c: Vector3, size: Vector3, col: Color, turn: float) -> void:
	var b := Basis(Vector3.BACK, turn)
	var x := b * Vector3(size.x, 0.0, 0.0)
	var y := b * Vector3(0.0, size.y, 0.0)
	var z := b * Vector3(0.0, 0.0, size.z)
	var o := c - (x + y + z) * 0.5
	_quad(o + z, x, y, col)
	_quad(o + x, -x, y, col.darkened(0.12))
	_quad(o, z, y, col.darkened(0.08))
	_quad(o + x + z, -z, y, col.darkened(0.08))
	_quad(o + y + z, x, -z, col.lightened(0.06))
	_quad(o, x, z, col.darkened(0.2))


## A peeled log from a to b, slightly thicker at the foot, with pale sawn ends.
func _log(a: Vector3, b: Vector3, r: float, col: Color) -> void:
	var along := (b - a).normalized()
	var u := along.cross(Vector3.BACK if absf(along.z) < 0.8 else Vector3.RIGHT).normalized()
	var w := along.cross(u)
	const N := 9
	for k in N:
		var p := u * cos(TAU * k / N) + w * sin(TAU * k / N)
		var q := u * cos(TAU * (k + 1) / N) + w * sin(TAU * (k + 1) / N)
		var c := col.darkened(0.10 * float((k * 7) % 3))
		_tri(a + p * r, a + q * r, b + q * r * 0.88, c, true)
		_tri(a + p * r, b + q * r * 0.88, b + p * r * 0.88, c, true)
		_tri(b, b + p * r * 0.88, b + q * r * 0.88, CREAM.darkened(0.25), true)
		_tri(a, a + q * r, a + p * r, CREAM.darkened(0.25), true)


## One black diamond with a cream edge.
func _diamond(c: Vector3, r: float) -> void:
	for ring: Array in [[r * 1.32, CREAM, 0.0], [r, BLACK, 0.002]]:
		var q := c + Vector3(0.0, 0.0, ring[2])
		var s: float = ring[0]
		_tri(q + Vector3(0, s, 0), q + Vector3(s, 0, 0), q + Vector3(0, -s, 0), ring[1])
		_tri(q + Vector3(0, s, 0), q + Vector3(0, -s, 0), q + Vector3(-s, 0, 0), ring[1])


func _text(root: Node3D, what: String, at: Vector3, size: float, heavy: bool, col := CREAM) -> void:
	var l := Label3D.new()
	l.text = what
	l.font = UiStyle.heavy_font() if heavy else UiStyle.bold_font()
	l.font_size = 64
	l.pixel_size = size / 64.0
	l.outline_size = 0
	l.modulate = col
	l.shaded = true
	l.double_sided = false
	l.position = at
	l.visibility_range_end = FAR_TEXT if size < 0.2 else FAR
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(l)
