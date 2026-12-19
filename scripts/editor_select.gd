class_name EditorSelect
extends Node3D
## Workshop Select tool: pick what you built, then move, rotate, mirror, copy, paste or delete it.
##
## A click picks one placed thing (an object, a North Shore section, a start flag, a race gate, a
## dirt jump) or a trail (TrailRecords). Dragging on open ground draws a box: an AREA, which takes
## the ground you shaped inside it (height and paint against the map's own ground: carved trails,
## berms and freeride shapes only exist as ground) together with everything placed inside it.
##
## The clipboard (and a saved build, user://builds) is a captured area or item, in its own frame:
## {"size": Vector2, "w", "h" (lattice points, 1 m apart), "dh", "dirt", "paint" (how much of the
## dirt is the build's own), "records": [{"key", "rec"}] (points local, y above the ground),
## "smooth": PackedVector2Array (local), "ground": bool}.

const Features := preload("res://scripts/editor_features.gd")
const FEATHER := 1.0                 # m: an area's edge blends over this much
const MIN_BOX := 1.5                 # m: a smaller drag is a click
const ROT_STEP := 15.0
const BUILDS_DIR := "user://builds"
const CODE_PREFIX := "LOAMBUILD1:"

var editor                           # BuildMode
var terrain: Terrain
var sel := {}                        # {} | {kind "item", key, index} | {kind "area", c: Vector2, size: Vector2, angle}
var clip := {}
var pasting := false
var paste_angle := 0.0
var paste_mirror := false
var _press := Vector3.INF            # where the button went down
var _box := false                    # dragging out a box
var _moving := false                 # dragging the selection
var _move_to := Vector3.ZERO         # how far the drag has moved it (snapped to the 1 m grid)
var _im := ImmediateMesh.new()
var _mesh: MeshInstance3D
var _hl: Array = []
var _hl_sig := ""
var trail_section := -1              # the selected trail's picked stretch (its own settings), or -1
var trail_handle := -1               # the trail point being dragged / last picked
var handle_to := Vector3.INF
var _handle_drag := false


func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.no_depth_test = true
	mat.render_priority = 3
	mat.disable_fog = true
	_mesh = MeshInstance3D.new()
	_mesh.mesh = _im
	_mesh.material_override = mat
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)


func clear() -> void:
	sel = {}
	trail_section = -1
	trail_handle = -1
	_handle_drag = false
	pasting = false
	_moving = false
	_box = false
	_highlight([])
	_im.clear_surfaces()


func has_selection() -> bool:
	return not sel.is_empty()


# ------------------------------------------------------------------ pointer

func press(hit: Vector3, box_only: bool) -> void:
	_press = hit
	_box = false
	_moving = false
	_move_to = Vector3.ZERO
	if pasting:
		paste_at(hit)
		return
	if not box_only and sel.get("kind", "") == "trail":
		var r := TrailRecords.get_rec(terrain, sel.id)
		var pts: PackedVector3Array = r.get("points", PackedVector3Array())
		var best := -1
		var best_d := maxf(2.0, editor.cam.global_position.distance_to(hit) * 0.03)
		for k in pts.size():
			var d := Vector2(pts[k].x - hit.x, pts[k].z - hit.z).length()
			if d < best_d:
				best_d = d
				best = k
		if best >= 0:
			trail_handle = best
			_handle_drag = true
			handle_to = Vector3.INF
			editor.say("Point %d of %d: drag it, Backspace removes it." % [best + 1, pts.size()])
			return
		if Input.is_key_pressed(KEY_ALT) and TrailRecords.pick(terrain, hit) == sel.id:
			editor.begin_edit()
			trail_handle = TrailRecords.insert_point(terrain, sel.id, hit)
			editor.finish_edit("Trail: added a point")
			editor.after_change(false)
			editor.say("Point added: drag it to reshape the trail.")
			_press = Vector3.INF
			return
		if TrailRecords.pick(terrain, hit) == sel.id:
			var sec := TrailRecords.section_of(pts, Vector2(hit.x, hit.z))
			trail_section = -1 if sec == trail_section else sec
			trail_handle = -1
			_moving = true
			editor.say(("Section %d picked: its settings on the right change only this stretch. Click it again for the whole trail." % (sec + 1))
				if trail_section >= 0 else TrailRecords.describe(terrain, sel.id))
			editor.ui_sync()
			return
	if not box_only and _points_editable():
		var ipts := record_points(sel.key, _get_record(sel.key, sel.index))
		var ib := -1
		var ibd := maxf(1.2, editor.cam.global_position.distance_to(hit) * 0.025)
		for k in ipts.size():
			var d := Vector2(ipts[k].x - hit.x, ipts[k].z - hit.z).length()
			if d < ibd:
				ibd = d
				ib = k
		if ib >= 0:
			trail_handle = ib
			_handle_drag = true
			handle_to = Vector3.INF
			editor.say(("Point %d of %d: drag it or type its X / Z / height on the right%s." % [ib + 1, ipts.size(),
				", Backspace removes it" if ipts.size() > 2 else ""]) if ipts.size() > 1 else "Drag it, or type its X / Z / height on the right.")
			editor.ui_sync()
			return
	if not box_only and _inside_selection(hit):
		_moving = true
		return
	var picked: Dictionary = {} if box_only else _pick(hit)
	if not picked.is_empty():
		if picked != sel:
			trail_section = -1
			trail_handle = -1
		sel = picked
		_moving = true
		if _points_editable() and record_points(sel.key, _get_record(sel.key, sel.index)).size() == 1:
			trail_handle = 0               # one point: its X / Z / height show straight away
		editor.say(_describe())
		editor.ui_sync()
		return
	sel = {}
	trail_section = -1
	trail_handle = -1
	_box = true


func drag(hit: Vector3) -> void:
	if _press == Vector3.INF:
		return
	if _handle_drag:
		if Vector2(hit.x - _press.x, hit.z - _press.z).length() > 0.3:
			handle_to = Vector3(roundf(hit.x * 2.0) * 0.5, hit.y, roundf(hit.z * 2.0) * 0.5)
		return
	if _moving:
		var d := hit - _press
		_move_to = Vector3(roundf(d.x), 0.0, roundf(d.z))
	elif _box:
		pass                            # (drawn from _press to the pointer)


func release(hit: Vector3) -> void:
	if _press == Vector3.INF:
		return
	if _handle_drag:
		_handle_drag = false
		_press = Vector3.INF
		if handle_to != Vector3.INF and sel.get("kind", "") == "trail":
			editor.begin_edit()
			TrailRecords.move_point(terrain, sel.id, trail_handle, handle_to)
			editor.finish_edit("Trail: moved a point")
			editor.after_change(false)
			editor.say("Trail reshaped.")
		elif handle_to != Vector3.INF and _points_editable():
			var old := handle_point()
			var p := Vector3(handle_to.x, 0.0, handle_to.z)
			p.y = terrain.get_height(p.x, p.z) + (old.y - terrain.get_height(old.x, old.z))
			_set_item_point(trail_handle, p)
		handle_to = Vector3.INF
		editor.ui_sync()
		return
	if _box:
		var a := Vector2(_press.x, _press.z)
		var b := Vector2(hit.x, hit.z)
		var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)).round()
		var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)).round()
		if hi.x - lo.x >= MIN_BOX and hi.y - lo.y >= MIN_BOX:
			sel = {"kind": "area", "c": (lo + hi) * 0.5, "size": hi - lo, "angle": 0.0}
			editor.say(_describe())
		else:
			sel = {}
			editor.say("Click something you built, or drag a box over an area.")
	elif _moving and _move_to.length() > 0.01:
		transform_selection(Vector2(_move_to.x, _move_to.z), 0.0, false)
	_press = Vector3.INF
	_box = false
	_moving = false
	_move_to = Vector3.ZERO
	editor.ui_sync()


## What a click at `at` picks: a placed thing (BuildMode._placed_target), a jump, a trail.
func _pick(at: Vector3) -> Dictionary:
	var placed: Dictionary = editor._placed_target(at)
	var best := {}
	var best_d := 3.0
	if not placed.is_empty() and float(placed.d) < best_d:
		best = {"kind": "item", "key": placed.key, "index": int(placed.index)}
		best_d = float(placed.d)
	var jumps: Array = terrain.editor_data.get("jumps", [])
	for i in jumps.size():
		var p: Vector3 = jumps[i]["point"]
		var d := Vector2(p.x - at.x, p.z - at.z).length()
		if d < minf(best_d, 2.5):
			best = {"kind": "item", "key": "jumps", "index": i}
			best_d = d
	if best.is_empty() or best_d > 1.0:
		var t := TrailRecords.pick(terrain, at)
		if t != "":
			return {"kind": "trail", "id": t}
	return best


func _inside_selection(at: Vector3) -> bool:
	if sel.is_empty():
		return false
	if sel.kind == "area":
		var l := _to_local(Vector2(at.x, at.z), sel)
		var hs: Vector2 = sel.size * 0.5
		return absf(l.x) <= hs.x and absf(l.y) <= hs.y
	return _pick(at) == sel


# ------------------------------------------------------------------ geometry helpers

static func _rot(v: Vector2, a: float) -> Vector2:
	return v.rotated(a)


func _to_local(p: Vector2, area: Dictionary) -> Vector2:
	return (p - (area.c as Vector2)).rotated(-float(area.angle))


func _corners(area: Dictionary) -> PackedVector2Array:
	var hs: Vector2 = area.size * 0.5
	var out := PackedVector2Array()
	for s: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		out.append((area.c as Vector2) + (hs * s).rotated(float(area.angle)))
	return out


## Bilinear sample of a whole-grid array at world (x, z).
func _sample(arr: PackedFloat32Array, x: float, z: float) -> float:
	var fx := clampf(x + Terrain.HALF, 0.0, Terrain.N - 1.001)
	var fz := clampf(z + Terrain.HALF, 0.0, Terrain.N - 1.001)
	var i := int(fx)
	var j := int(fz)
	var tx := fx - i
	var tz := fz - j
	var k := j * Terrain.N + i
	return lerpf(lerpf(arr[k], arr[k + 1], tx), lerpf(arr[k + Terrain.N], arr[k + Terrain.N + 1], tx), tz)


func ground(x: float, z: float) -> float:
	return _sample(terrain.heights, x, z)


## The positions in a record (and its directions), for moving it as a whole.
static func record_points(key: String, rec: Dictionary) -> PackedVector3Array:
	if rec.has("points"):
		return rec["points"]
	return PackedVector3Array([rec.get("point", Vector3.ZERO)])


# ------------------------------------------------------------------ capture / place

## Takes the selection into a clipboard dictionary (nothing in the world changes).
func capture(what: Dictionary) -> Dictionary:
	if what.is_empty():
		return {}
	if what.kind == "trail":
		return TrailRecords.capture(self, what.id)
	if what.kind == "item":
		var rec := _get_record(what.key, what.index)
		if rec.is_empty():
			return {}
		var pts := record_points(what.key, rec)
		var c := Vector2.ZERO
		for p in pts:
			c += Vector2(p.x, p.z)
		c = (c / maxf(pts.size(), 1)).round()
		var area := {"c": c, "size": Vector2.ZERO, "angle": 0.0}
		return {"size": Vector2.ZERO, "w": 0, "h": 0, "ground": false, "smooth": PackedVector2Array(),
			"records": [{"key": _record_key(what.key), "rec": _localize(rec, area)}]}
	return capture_area(what)


func capture_area(area: Dictionary) -> Dictionary:
	var size: Vector2 = area.size
	var w := int(roundf(size.x)) + 1
	var h := int(roundf(size.y)) + 1
	var dh := PackedFloat32Array()
	var dirt := PackedFloat32Array()
	var paint := PackedFloat32Array()
	dh.resize(w * h)
	dirt.resize(w * h)
	paint.resize(w * h)
	var any := false
	for j in h:
		for i in w:
			var l := Vector2(i - (w - 1) * 0.5, j - (h - 1) * 0.5)
			var p := (area.c as Vector2) + l.rotated(float(area.angle))
			var d := _sample(terrain.heights, p.x, p.y) - _sample(terrain._original_heights, p.x, p.y)
			var cur := _sample(terrain.dirt, p.x, p.y)
			var orig := _sample(terrain._original_dirt, p.x, p.y)
			dh[j * w + i] = d
			dirt[j * w + i] = cur
			paint[j * w + i] = clampf(absf(cur - orig) * 4.0, 0.0, 1.0)
			any = any or absf(d) > 0.002 or paint[j * w + i] > 0.0
	var smooth := PackedVector2Array()
	var marks: Dictionary = terrain.editor_data.get(Terrain.SMOOTH, {})
	for idx: int in marks:
		var p := Vector2(idx % Terrain.N - Terrain.HALF, idx / Terrain.N - Terrain.HALF)
		var l := _to_local(p, area)
		if absf(l.x) <= size.x * 0.5 and absf(l.y) <= size.y * 0.5:
			smooth.append(l)
	var records: Array = []
	for r: Dictionary in _records_in(area):
		records.append({"key": _record_key(r.key), "rec": _localize(_get_record(r.key, r.index), area)})
	return {"size": size, "w": w, "h": h, "dh": dh, "dirt": dirt, "paint": paint, "ground": any,
		"smooth": smooth, "records": records}


## A record with its points in the area's frame (y: height above the ground there).
func _localize(rec: Dictionary, area: Dictionary) -> Dictionary:
	var out := rec.duplicate(true)
	var a := float(area.angle)
	var c: Vector2 = area.c
	var loc := func(p: Vector3) -> Vector3:
		var l := (Vector2(p.x, p.z) - c).rotated(-a)
		return Vector3(l.x, p.y - ground(p.x, p.z), l.y)
	if out.has("points"):
		var pts := PackedVector3Array()
		for p: Vector3 in out["points"]:
			pts.append(loc.call(p))
		out["points"] = pts
	if out.has("point"):
		out["point"] = loc.call(out["point"])
	for k in ["heading", "forward"]:
		if out.has(k):
			var v: Vector3 = out[k]
			var l := Vector2(v.x, v.z).rotated(-a)
			out[k] = Vector3(l.x, v.y, l.y)
	if out.has("yaw"):
		out["yaw"] = float(out["yaw"]) + a
	return out


## The reverse of _localize, with a mirror (left-right) and a turn on the way.
func _place_record(rec: Dictionary, c: Vector2, angle: float, mirror: bool) -> Dictionary:
	var out := rec.duplicate(true)
	var m := -1.0 if mirror else 1.0
	var world := func(p: Vector3) -> Vector3:
		var l := Vector2(p.x * m, p.z).rotated(angle) + c
		return Vector3(l.x, ground(l.x, l.y) + p.y, l.y)
	if out.has("points"):
		var pts := PackedVector3Array()
		for p: Vector3 in out["points"]:
			pts.append(world.call(p))
		out["points"] = pts
	if out.has("point"):
		out["point"] = world.call(out["point"])
	for k in ["heading", "forward"]:
		if out.has(k):
			var v: Vector3 = out[k]
			var l := Vector2(v.x * m, v.z).rotated(angle)
			out[k] = Vector3(l.x, v.y, l.y)
	if out.has("yaw"):
		# the yaw's forward is (-sin, -cos): mirror x, then turn
		var y := float(out["yaw"])
		var f := Vector2(-sin(y) * m, -cos(y)).rotated(angle)
		out["yaw"] = atan2(-f.x, -f.y)
	if mirror:
		if out.has("bank"):
			out["bank"] = -float(out["bank"])
		if out.has("point_banks"):
			var pb: PackedFloat32Array = (out["point_banks"] as PackedFloat32Array).duplicate()
			for i in pb.size():
				pb[i] = -pb[i]
			out["point_banks"] = pb
		if out.has("hip_angle"):
			out["hip_angle"] = -float(out["hip_angle"])
	return out


## Writes a clipboard into the world at centre `c`, turned by `angle` (and mirrored).
func place(cl: Dictionary, c: Vector2, angle: float, mirror: bool) -> int:
	var w := int(cl.get("w", 0))
	var h := int(cl.get("h", 0))
	var size: Vector2 = cl.get("size", Vector2.ZERO)
	var m := -1.0 if mirror else 1.0
	if bool(cl.get("ground", false)) and w > 1 and h > 1:
		var dh: PackedFloat32Array = cl.dh
		var src_dirt: PackedFloat32Array = cl.dirt
		var paint: PackedFloat32Array = cl.paint
		var area := {"c": c, "size": size, "angle": angle}
		var box := _bounds(area)
		for j in range(box[1], box[3] + 1):
			for i in range(box[0], box[2] + 1):
				var p := Vector2(i - Terrain.HALF, j - Terrain.HALF)
				var l := (p - c).rotated(-angle)
				l.x *= m
				var fx := l.x + (w - 1) * 0.5
				var fz := l.y + (h - 1) * 0.5
				if fx < 0.0 or fz < 0.0 or fx > w - 1 or fz > h - 1:
					continue
				var wt := _edge_weight(l, size)
				if wt <= 0.0:
					continue
				var idx := j * Terrain.N + i
				var d := _lattice(dh, w, h, fx, fz)
				var pa := _lattice(paint, w, h, fx, fz) * wt
				var cur_d: float = terrain.dirt[idx]
				var nd := lerpf(cur_d, _lattice(src_dirt, w, h, fx, fz), pa) if pa > 0.0 else cur_d
				terrain.set_cell(idx, terrain.heights[idx] + d * wt, nd)
	# smoothing marks follow the ground they belong to
	var sm: PackedVector2Array = cl.get("smooth", PackedVector2Array())
	if not sm.is_empty():
		var marks: Dictionary = (terrain.editor_data.get(Terrain.SMOOTH, {}) as Dictionary).duplicate()
		for l: Vector2 in sm:
			var p := Vector2(l.x * m, l.y).rotated(angle) + c
			var i := int(roundf(p.x + Terrain.HALF))
			var j := int(roundf(p.y + Terrain.HALF))
			if i > 0 and j > 0 and i < Terrain.N - 1 and j < Terrain.N - 1:
				marks[j * Terrain.N + i] = true
		terrain.editor_data[Terrain.SMOOTH] = marks
	if cl.get("trail") is Dictionary:
		TrailRecords.paste(self, cl.trail, c, angle, mirror)
	var placed := 0
	for r: Dictionary in cl.get("records", []):
		if _add_record(str(r.key), _place_record(r.rec, c, angle, mirror)):
			placed += 1
	return placed


static func _lattice(a: PackedFloat32Array, w: int, h: int, fx: float, fz: float) -> float:
	var i := clampi(int(fx), 0, w - 2)
	var j := clampi(int(fz), 0, h - 2)
	var tx := fx - i
	var tz := fz - j
	var k := j * w + i
	return lerpf(lerpf(a[k], a[k + 1], tx), lerpf(a[k + w], a[k + w + 1], tx), tz)


## 1 inside, easing to 0 over FEATHER at the box's edge (a box cut through a trail leaves a slope).
static func _edge_weight(l: Vector2, size: Vector2) -> float:
	var e := minf(size.x * 0.5 - absf(l.x), size.y * 0.5 - absf(l.y))
	return clampf((e + 0.001) / FEATHER, 0.0, 1.0) if size.x > FEATHER * 3.0 and size.y > FEATHER * 3.0 else (1.0 if e >= 0.0 else 0.0)


## Grid index bounds [i0, j0, i1, j1] around an area.
func _bounds(area: Dictionary) -> Array:
	var lo := Vector2(INF, INF)
	var hi := -lo
	for p in _corners(area):
		lo = lo.min(p)
		hi = hi.max(p)
	return [maxi(int(floor(lo.x + Terrain.HALF)), 1), maxi(int(floor(lo.y + Terrain.HALF)), 1),
		mini(int(ceil(hi.x + Terrain.HALF)), Terrain.N - 2), mini(int(ceil(hi.y + Terrain.HALF)), Terrain.N - 2)]


## Takes the selection out of the world: an area's ground goes back to the map's own (with its
## records and smoothing marks); an item is removed (a jump's shape comes out of the ground).
func remove(what: Dictionary) -> void:
	if what.is_empty():
		return
	if what.kind == "trail":
		TrailRecords.remove(self, what.id)
		return
	if what.kind == "item":
		_remove_records([{"key": what.key, "index": what.index}])
		return
	var size: Vector2 = what.size
	var box := _bounds(what)
	for j in range(box[1], box[3] + 1):
		for i in range(box[0], box[2] + 1):
			var p := Vector2(i - Terrain.HALF, j - Terrain.HALF)
			var l := _to_local(p, what)
			var wt := _edge_weight(l, size)
			if wt <= 0.0:
				continue
			var idx := j * Terrain.N + i
			terrain.set_cell(idx, lerpf(terrain.heights[idx], terrain._original_heights[idx], wt),
				lerpf(terrain.dirt[idx], terrain._original_dirt[idx], wt))
	var marks: Dictionary = terrain.editor_data.get(Terrain.SMOOTH, {})
	if not marks.is_empty():
		var keep := marks.duplicate()
		for idx: int in marks:
			var l := _to_local(Vector2(idx % Terrain.N - Terrain.HALF, idx / Terrain.N - Terrain.HALF), what)
			if _edge_weight(l, size) > 0.5:
				keep.erase(idx)
		terrain.editor_data[Terrain.SMOOTH] = keep
	# (jump records: their shape is in the ground that just went back; drop them without applying)
	_remove_records(_records_in(what), false)
	TrailRecords.forget_inside(self, what)


# ------------------------------------------------------------------ records

const RECORD_KEYS := ["objects", "spawns", "jumps", "checkpoint", "start", "finish"]


static func _record_key(key: String) -> String:
	return key


func _get_record(key: String, index: int) -> Dictionary:
	match key:
		"objects", "spawns", "jumps":
			var arr: Array = terrain.editor_data.get(key, [])
			return arr[index] if index >= 0 and index < arr.size() else {}
		"checkpoint":
			var cps: Array = terrain.editor_data.get("race", {}).get("checkpoints", [])
			return cps[index] if index >= 0 and index < cps.size() else {}
		"start", "finish":
			return terrain.editor_data.get("race", {}).get(key, {})
	return {}


## Every record inside an area: [{key, index}].
func _records_in(area: Dictionary) -> Array:
	var out: Array = []
	var hs: Vector2 = area.size * 0.5
	var inside := func(rec: Dictionary, key: String) -> bool:
		var pts := record_points(key, rec)
		if pts.is_empty():
			return false
		for p in pts:
			var l := _to_local(Vector2(p.x, p.z), area)
			if absf(l.x) > hs.x + 0.01 or absf(l.y) > hs.y + 0.01:
				return false
		return true
	for key in ["objects", "spawns", "jumps"]:
		var arr: Array = terrain.editor_data.get(key, [])
		for i in arr.size():
			if inside.call(arr[i], key):
				out.append({"key": key, "index": i})
	var race: Dictionary = terrain.editor_data.get("race", {})
	var cps: Array = race.get("checkpoints", [])
	for i in cps.size():
		if inside.call(cps[i], "checkpoint"):
			out.append({"key": "checkpoint", "index": i})
	for key in ["start", "finish"]:
		if race.has(key) and inside.call(race[key], key):
			out.append({"key": key, "index": 0})
	return out


## Removes records. `unstamp`: a jump's shape comes out of the ground too (an item on its own;
## an area's ground already went back with it).
func _remove_records(list: Array, unstamp := true) -> void:
	var by_key := {}
	for r: Dictionary in list:
		if not by_key.has(r.key):
			by_key[r.key] = []
		by_key[r.key].append(int(r.index))
	var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
	var race_changed := false
	for key: String in by_key:
		var idx: Array = by_key[key]
		idx.sort()
		idx.reverse()
		match key:
			"objects", "spawns", "jumps":
				var arr: Array = (terrain.editor_data.get(key, []) as Array).duplicate()
				if key == "spawns":
					for k in arr.size():
						var it: Dictionary = (arr[k] as Dictionary).duplicate()
						it["name"] = BuildMode.start_name(arr, k)
						arr[k] = it
				for i: int in idx:
					if i < arr.size():
						if key == "jumps" and unstamp:
							TerrainJumps.apply(terrain, arr[i], -1.0, -1.0)
						arr.remove_at(i)
				terrain.editor_data[key] = arr
			"checkpoint":
				var cps: Array = race.get("checkpoints", [])
				for i: int in idx:
					if i < cps.size():
						cps.remove_at(i)
				race["checkpoints"] = cps
				race_changed = true
			"start", "finish":
				race.erase(key)
				race_changed = true
	if race_changed:
		terrain.editor_data["race"] = race


func _add_record(key: String, rec: Dictionary) -> bool:
	match key:
		"objects":
			var arr: Array = (terrain.editor_data.get("objects", []) as Array).duplicate()
			if arr.size() >= 150:
				return false
			arr.append(rec)
			terrain.editor_data["objects"] = arr
		"spawns":
			var arr: Array = (terrain.editor_data.get("spawns", []) as Array).duplicate()
			if arr.size() >= 24:
				return false
			var used := {}
			for i in arr.size():
				used[BuildMode.start_name(arr, i)] = true
			var name := str(rec.get("name", ""))
			if name == "" or used.has(name):
				var n := 1
				while used.has("Start %d" % n):
					n += 1
				name = "Start %d" % n
			rec["name"] = name
			arr.append(rec)
			terrain.editor_data["spawns"] = arr
		"jumps":
			# a jump picked on its own carries its shape with it (an area's ground already has it)
			var arr: Array = (terrain.editor_data.get("jumps", []) as Array).duplicate()
			if rec.get("_stamp", false):
				rec.erase("_stamp")
				var paint := float(rec.get("_paint", -1.0))
				rec.erase("_paint")
				rec = TerrainJumps.stamp(terrain, rec, paint)      # (re-measures the ground's slope here)
			arr.append(rec)
			terrain.editor_data["jumps"] = arr
		"checkpoint":
			var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
			var cps: Array = race.get("checkpoints", [])
			if cps.size() >= 16:
				return false
			cps.append(rec)
			race["checkpoints"] = cps
			terrain.editor_data["race"] = race
		"start", "finish":
			var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
			race[key] = rec
			terrain.editor_data["race"] = race
		_:
			return false
	return true


# ------------------------------------------------------------------ operations (each one undo step)

## Moves by `shift` (m), turns by `turn` (radians) about the selection's centre, mirrors.
func transform_selection(shift: Vector2, turn: float, mirror: bool) -> void:
	if sel.is_empty():
		return
	if sel.kind == "trail":
		editor.begin_edit()
		TrailRecords.transform(self, sel.id, shift, turn, mirror)
		editor.finish_edit("Moved a trail" if turn == 0.0 and not mirror else ("Mirrored a trail" if mirror else "Turned a trail"))
		editor.say("Trail moved." if turn == 0.0 and not mirror else "Trail turned.")
		return
	var cl := _capture_for_move()
	if cl.is_empty():
		return
	var c: Vector2 = _centre(sel)
	var angle := float(sel.get("angle", 0.0))
	editor.begin_edit()
	remove(sel)
	var to := c + shift
	var placed_angle := angle + turn
	var count := place(cl, to, placed_angle, mirror)
	var what := "the area" if sel.kind == "area" else "a placed thing"
	editor.finish_edit(("Moved %s %.0f m" % [what, shift.length()]) if shift != Vector2.ZERO else ("Mirrored " + what if mirror else "Turned " + what))
	if sel.kind == "area":
		sel = {"kind": "area", "c": to, "size": sel.size, "angle": placed_angle}
	else:
		sel = _last_added(cl)
	editor.after_change(true)
	if shift != Vector2.ZERO:
		editor.say("Moved %.0f m." % shift.length())
	elif mirror:
		editor.say("Mirrored.")
	else:
		editor.say("Turned %.0f°." % rad_to_deg(turn))
	if count == 0 and sel.get("kind", "") == "item":
		sel = {}


## The clipboard for a move: an item keeps its own shape (a jump is lifted out and stamped again).
func _capture_for_move() -> Dictionary:
	var cl := capture(sel)
	if cl.is_empty():
		return cl
	if sel.kind == "item" and sel.key == "jumps":
		var r: Dictionary = cl.records[0].rec
		r["_stamp"] = true
		var p: Vector3 = _get_record("jumps", sel.index)["point"]
		r["_paint"] = terrain.dirt[int(roundf(p.z + Terrain.HALF)) * Terrain.N + int(roundf(p.x + Terrain.HALF))]
	# an area's frame is its own (angle 0 in the clipboard)
	if sel.kind == "area":
		cl["angle0"] = 0.0
	return cl


func _centre(what: Dictionary) -> Vector2:
	if what.kind == "area":
		return what.c
	var rec := _get_record(what.key, what.index)
	var pts := record_points(what.key, rec)
	var c := Vector2.ZERO
	for p in pts:
		c += Vector2(p.x, p.z)
	return (c / maxf(pts.size(), 1)).round()


func _last_added(cl: Dictionary) -> Dictionary:
	var recs: Array = cl.get("records", [])
	if recs.size() != 1:
		return {}
	var key := str(recs[0].key)
	match key:
		"objects", "spawns", "jumps":
			return {"kind": "item", "key": key, "index": (terrain.editor_data.get(key, []) as Array).size() - 1}
		"checkpoint":
			return {"kind": "item", "key": key, "index": (terrain.editor_data.get("race", {}).get("checkpoints", []) as Array).size() - 1}
		"start", "finish":
			return {"kind": "item", "key": key, "index": 0}
	return {}


func turn(direction: float) -> void:
	if pasting:
		paste_angle += deg_to_rad(ROT_STEP) * direction
		return
	transform_selection(Vector2.ZERO, deg_to_rad(ROT_STEP) * direction, false)


func mirror() -> void:
	if pasting:
		paste_mirror = not paste_mirror
		return
	transform_selection(Vector2.ZERO, 0.0, true)


func delete_selection() -> void:
	if sel.is_empty():
		return
	if _points_editable() and trail_handle >= 0:
		var rec := _get_record(sel.key, sel.index).duplicate(true)
		var pts: PackedVector3Array = rec.get("points", PackedVector3Array())
		if pts.size() > 2 and trail_handle < pts.size():
			pts.remove_at(trail_handle)
			rec["points"] = pts
			var pb: Variant = rec.get("point_banks")
			if pb is PackedFloat32Array and (pb as PackedFloat32Array).size() == pts.size() + 1:
				(pb as PackedFloat32Array).remove_at(trail_handle)
				rec["point_banks"] = pb
			editor.begin_edit()
			_write_record(sel.key, sel.index, rec)
			editor.finish_edit("Removed a point of the " + _item_name())
			editor.after_change(true)
			trail_handle = -1
			editor.say("Point removed.")
			return
	if sel.kind == "trail" and trail_handle >= 0:
		editor.begin_edit()
		var ok := TrailRecords.remove_point(terrain, sel.id, trail_handle)
		editor.finish_edit("Trail: removed a point")
		editor.after_change(false)
		trail_handle = -1
		editor.say("Point removed." if ok else "A trail needs at least two points.")
		return
	var what := _describe()
	editor.begin_edit()
	remove(sel)
	editor.finish_edit("Deleted " + (("the " + _item_name()) if sel.get("kind", "") == "item" else ("an area" if sel.get("kind", "") == "area" else "a trail")))
	sel = {}
	editor.after_change(true)
	editor.say("Deleted %s (Ctrl+Z brings it back)." % what.trim_suffix(".").to_lower())


func copy() -> bool:
	clip = capture(sel)
	if clip.is_empty():
		editor.say("Select something to copy first.")
		return false
	if sel.kind == "item" and sel.key == "jumps":
		var r: Dictionary = clip.records[0].rec
		r["_stamp"] = true
		var p: Vector3 = _get_record("jumps", sel.index)["point"]
		r["_paint"] = terrain.dirt[int(roundf(p.z + Terrain.HALF)) * Terrain.N + int(roundf(p.x + Terrain.HALF))]
	clip["angle0"] = float(sel.get("angle", 0.0))
	editor.say("Copied. Ctrl+V to paste.")
	return true


func start_paste(cl := {}) -> void:
	if not cl.is_empty():
		clip = cl
	if clip.is_empty():
		editor.say("Nothing copied yet: select something and press Ctrl+C.")
		return
	pasting = true
	paste_angle = float(clip.get("angle0", 0.0))
	paste_mirror = false
	editor.say("Click to place it. R turns it, M mirrors it, Esc stops.")


func paste_at(hit: Vector3) -> void:
	var c := Vector2(roundf(hit.x), roundf(hit.z))
	editor.begin_edit()
	var n := place(clip, c, paste_angle, paste_mirror)
	editor.finish_edit("Pasted")
	editor.after_change(true)
	var size: Vector2 = clip.get("size", Vector2.ZERO)
	if size.x > 0.0:
		sel = {"kind": "area", "c": c, "size": size, "angle": paste_angle}
	editor.say("Placed%s. Click again for another, Esc stops." % ("" if n == 0 else " (%d thing%s)" % [n, "" if n == 1 else "s"]))


func duplicate_selection() -> void:
	if copy():
		start_paste()


# ------------------------------------------------------------------ saved builds (Stage 3)

static func builds() -> Array:
	var out: Array = []
	var dir := DirAccess.open(BUILDS_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(".build"):
			out.append({"name": f.get_basename().uri_decode(), "path": BUILDS_DIR.path_join(f),
				"t": FileAccess.get_modified_time(BUILDS_DIR.path_join(f))})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.t > b.t)
	return out


func save_build(name: String) -> bool:
	var cl := capture(sel)
	if cl.is_empty():
		return false
	name = name.strip_edges().left(40)
	if name == "":
		name = "Build"
	DirAccess.make_dir_recursive_absolute(BUILDS_DIR)
	var f := FileAccess.open(BUILDS_DIR.path_join(name.uri_encode() + ".build"), FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(_pack(cl))
	return true


static func load_build(path: String) -> Dictionary:
	var bytes := FileAccess.get_file_as_bytes(path)
	return _unpack(bytes)


static func delete_build(path: String) -> void:
	DirAccess.remove_absolute(path)


static func _pack(cl: Dictionary) -> PackedByteArray:
	# heights to 5 mm and dirt / paint to a byte each: a share code is text people paste in chat
	cl = cl.duplicate()
	if cl.has("dh"):
		var dh: PackedFloat32Array = cl.dh
		var q := PackedByteArray()
		q.resize(dh.size() * 2)
		for i in dh.size():
			q.encode_s16(i * 2, clampi(roundi(dh[i] * 200.0), -32767, 32767))
		var dq := PackedByteArray()
		var pq := PackedByteArray()
		for v in (cl.dirt as PackedFloat32Array):
			dq.append(clampi(roundi((v + 1.0) * 70.0), 0, 255))
		for v in (cl.paint as PackedFloat32Array):
			pq.append(clampi(roundi(v * 255.0), 0, 255))
		cl.erase("dh")
		cl.erase("dirt")
		cl.erase("paint")
		cl["q"] = [q, dq, pq]
	var raw := var_to_bytes(cl)
	var z := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := PackedByteArray()
	out.resize(4)
	out.encode_u32(0, raw.size())
	out.append_array(z)
	return out


static func _unpack(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 5:
		return {}
	var n := bytes.decode_u32(0)
	if n == 0 or n > 64 * 1024 * 1024:
		return {}
	var raw := bytes.slice(4).decompress(n, FileAccess.COMPRESSION_ZSTD)
	var v: Variant = bytes_to_var(raw)          # (never with objects)
	if v is not Dictionary:
		return {}
	var d: Dictionary = v
	var q: Variant = d.get("q")
	if q is Array and (q as Array).size() == 3 and q[0] is PackedByteArray and q[1] is PackedByteArray and q[2] is PackedByteArray:
		var hq: PackedByteArray = q[0]
		var dh := PackedFloat32Array()
		var dirt := PackedFloat32Array()
		var paint := PackedFloat32Array()
		for i in hq.size() / 2:
			dh.append(hq.decode_s16(i * 2) / 200.0)
		for b in (q[1] as PackedByteArray):
			dirt.append(b / 70.0 - 1.0)
		for b in (q[2] as PackedByteArray):
			paint.append(b / 255.0)
		d["dh"] = dh
		d["dirt"] = dirt
		d["paint"] = paint
	return _clean(d)


## A shared build is someone else's data: keep only the fields and types the Select tool uses.
static func _clean(v: Dictionary) -> Dictionary:
	var out := {}
	out["size"] = v.get("size") if v.get("size") is Vector2 else Vector2.ZERO
	var size: Vector2 = out.size
	if size.x > 200.0 or size.y > 200.0:
		return {}
	out["w"] = clampi(int(v.get("w", 0)), 0, 201)
	out["h"] = clampi(int(v.get("h", 0)), 0, 201)
	var n: int = out.w * out.h
	for k in ["dh", "dirt", "paint"]:
		var a: Variant = v.get(k)
		out[k] = a if a is PackedFloat32Array and (a as PackedFloat32Array).size() == n else PackedFloat32Array()
	out["ground"] = bool(v.get("ground", false)) and (out.dh as PackedFloat32Array).size() == n and n > 0
	if out.ground:
		for k in ["dh", "dirt", "paint"]:
			for x in (out[k] as PackedFloat32Array):
				if not is_finite(x):
					return {}
	out["smooth"] = v.get("smooth") if v.get("smooth") is PackedVector2Array else PackedVector2Array()
	var recs: Array = []
	for r: Variant in v.get("records", []):
		if r is Dictionary and str(r.get("key", "")) in RECORD_KEYS and r.get("rec") is Dictionary:
			recs.append({"key": str(r.key), "rec": r.rec})
		if recs.size() >= 150:
			break
	out["records"] = recs
	out["angle0"] = 0.0
	if v.get("trail") is Dictionary:
		out["trail"] = v.trail
	return out


## A build as text to paste in chat (and back).
func share_code() -> String:
	var cl := capture(sel)
	if cl.is_empty():
		return ""
	return CODE_PREFIX + Marshalls.raw_to_base64(_pack(cl))


static func from_code(text: String) -> Dictionary:
	text = text.strip_edges()
	if not text.begins_with(CODE_PREFIX):
		return {}
	return _unpack(Marshalls.base64_to_raw(text.trim_prefix(CODE_PREFIX)))


# ------------------------------------------------------------------ drawing

func _describe() -> String:
	if sel.is_empty():
		return ""
	match str(sel.kind):
		"area":
			var n := _records_in(sel).size()
			return "Area %.0f × %.0f m selected%s. Drag it to move; R turns, M mirrors, Delete removes, Ctrl+C copies." % [
				sel.size.x, sel.size.y, "" if n == 0 else " (%d placed thing%s)" % [n, "" if n == 1 else "s"]]
		"trail":
			return TrailRecords.describe(terrain, sel.id)
	return "The %s is selected. Drag it to move; R turns, M mirrors, Delete removes, Ctrl+C copies." % _item_name()


## A short name for the picked placed thing ("North Shore section", "wallride", "landing").
func _item_name() -> String:
	var names := {"objects": "object", "spawns": "start flag", "jumps": "jump", "checkpoint": "checkpoint",
		"start": "race start", "finish": "race finish"}
	var what: String = names.get(sel.get("key", ""), "thing")
	var rec := _get_record(sel.get("key", ""), int(sel.get("index", -1)))
	if sel.get("key", "") == "objects":
		match str(rec.get("kind", "")):
			"prop": what = String(Features.PROP_NAMES[clampi(int(rec.get("type", 0)), 0, Features.PROP_NAMES.size() - 1)]).to_lower()
			"wood": what = ["North Shore section", "ladder bridge", "wallride", "skinny", "drop deck"][clampi(int(rec.get("style", 0)), 0, 4)]
			"teeter": what = "teeter-totter"
			"garden": what = "rock garden" if int(rec.get("style", 0)) == 0 else "roots"
			"bankfence": what = "bank fence"
	elif sel.get("key", "") == "jumps":
		what = "lip" if rec.get("role", "") == "kicker" else "landing"
	return what


func describe() -> String:
	return _describe()


## The selection outline, the box being dragged, the paste ghost; outlines on picked things.
## With Select: a placed thing whose points can be moved one by one (decks, wallrides, rock
## gardens, teeter-totters, props, start flags, gates; not jumps: those move whole).
func _points_editable() -> bool:
	return sel.get("kind", "") == "item" and str(sel.key) != "jumps" and not _get_record(sel.key, sel.index).is_empty()


## The picked point (trail or placed thing) in world space, or INF.
func handle_point() -> Vector3:
	if trail_handle < 0:
		return Vector3.INF
	if sel.get("kind", "") == "trail":
		var pts: PackedVector3Array = TrailRecords.get_rec(terrain, sel.id).get("points", PackedVector3Array())
		if trail_handle < pts.size():
			var q := pts[trail_handle]
			return Vector3(q.x, terrain.get_height(q.x, q.z), q.z)
	elif _points_editable():
		var pts := record_points(sel.key, _get_record(sel.key, sel.index))
		if trail_handle < pts.size():
			return pts[trail_handle]
	return Vector3.INF


## Moves the picked point to p (world): one undo step.
func move_handle(p: Vector3) -> void:
	if sel.get("kind", "") == "trail" and trail_handle >= 0:
		editor.begin_edit()
		TrailRecords.move_point(terrain, sel.id, trail_handle, Vector3(p.x, 0.0, p.z))
		editor.finish_edit("Trail: moved a point")
		editor.after_change(false)
	elif _points_editable() and trail_handle >= 0:
		_set_item_point(trail_handle, p)


func _set_item_point(k: int, p: Vector3) -> void:
	var rec := _get_record(sel.key, sel.index).duplicate(true)
	if rec.has("points"):
		var pts: PackedVector3Array = rec["points"]
		if k >= pts.size():
			return
		pts[k] = p
		rec["points"] = pts
	else:
		rec["point"] = p
	editor.begin_edit()
	_write_record(sel.key, sel.index, rec)
	editor.finish_edit("Moved a point of the " + _item_name())
	editor.after_change(true)


func _write_record(key: String, index: int, rec: Dictionary) -> void:
	match key:
		"objects", "spawns":
			var arr: Array = (terrain.editor_data.get(key, []) as Array).duplicate()
			if index >= 0 and index < arr.size():
				arr[index] = rec
				terrain.editor_data[key] = arr
		"checkpoint":
			var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
			var cps: Array = race.get("checkpoints", [])
			if index >= 0 and index < cps.size():
				cps[index] = rec
				race["checkpoints"] = cps
				terrain.editor_data["race"] = race
		"start", "finish":
			var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
			race[key] = rec
			terrain.editor_data["race"] = race


func draw(hit: Variant) -> void:
	_im.clear_surfaces()
	var cyan := Color("#5fe3ff")
	var hl: Array = []
	if pasting and hit != null:
		var c := Vector2(roundf((hit as Vector3).x), roundf((hit as Vector3).z))
		var size: Vector2 = clip.get("size", Vector2.ZERO)
		if size.x > 0.0:
			_outline({"c": c, "size": size, "angle": paste_angle}, Color("#ffd166"))
		for r: Dictionary in clip.get("records", []):
			for p in record_points(r.key, _place_record(r.rec, c, paste_angle, paste_mirror)):
				_ring(p, 1.0, Color("#ffd166"))
		if clip.get("trail") is Dictionary:
			var m := -1.0 if paste_mirror else 1.0
			var prev := Vector3.INF
			for p: Vector3 in clip.trail.get("points", PackedVector3Array()):
				var l := Vector2(p.x * m, p.z).rotated(paste_angle) + c
				var q := Vector3(l.x, 0.0, l.y)
				_ring(q, 1.0, Color("#ffd166"))
				if prev != Vector3.INF:
					line(prev, q, Color("#ffd166"))
				prev = q
	elif _box and hit != null and _press != Vector3.INF:
		var a := Vector2(_press.x, _press.z)
		var b := Vector2((hit as Vector3).x, (hit as Vector3).z)
		var lo := a.min(b).round()
		var hi := a.max(b).round()
		_outline({"c": (lo + hi) * 0.5, "size": hi - lo, "angle": 0.0}, Color(cyan, 0.8))
	if not sel.is_empty():
		var shift := Vector2(_move_to.x, _move_to.z)
		match str(sel.kind):
			"area":
				_outline(sel, cyan)
				if shift != Vector2.ZERO:
					_outline({"c": (sel.c as Vector2) + shift, "size": sel.size, "angle": sel.angle}, Color("#ffd166"))
				for r: Dictionary in _records_in(sel):
					hl.append(r)
			"item":
				hl.append({"key": sel.key, "index": sel.index})
				var rec := _get_record(sel.key, sel.index)
				var rp := record_points(sel.key, rec)
				for k in rp.size():
					var p := rp[k]
					_ring(p, 1.2, Color("#ffd166") if k == trail_handle else cyan)
					if _points_editable():
						_ring(p, 0.45, Color.WHITE)          # a handle: drag it
					if shift != Vector2.ZERO:
						_ring(p + Vector3(shift.x, 0.0, shift.y), 1.2, Color("#ffd166"))
				if trail_handle >= 0 and trail_handle < rp.size() and handle_to != Vector3.INF:
					_ring(handle_to, 1.2, Color("#ffd166"))
					line(rp[trail_handle], handle_to, Color("#ffd166"))
			"trail":
				TrailRecords.draw_selected(self, sel.id, shift)
	_highlight(hl)


func _highlight(list: Array) -> void:
	var sig := str(list)
	if sig == _hl_sig:
		return
	_hl_sig = sig
	for n: Variant in _hl:
		if is_instance_valid(n):
			(n as GeometryInstance3D).material_overlay = null
	_hl.clear()
	for r: Dictionary in list:
		if r.key == "jumps":
			continue
		for n: Variant in editor.features.nodes_for(r.key, int(r.index)):
			(n as GeometryInstance3D).material_overlay = SceneryPick.highlight_material()
			_hl.append(n)


func _outline(area: Dictionary, color: Color) -> void:
	var cs := _corners(area)
	for k in 4:
		line(Vector3(cs[k].x, 0, cs[k].y), Vector3(cs[(k + 1) % 4].x, 0, cs[(k + 1) % 4].y), color, true)


## A ground-hugging band from a to b (y ignored when `drape`).
func line(a: Vector3, b: Vector3, color: Color, drape := true, w := -1.0) -> void:
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	if length < 0.01:
		return
	if w < 0.0:
		w = clampf(editor.cam.global_position.distance_to(a) * 0.006, 0.08, 1.5)
	var dir := Vector2(b.x - a.x, b.z - a.z) / length
	var side := Vector3(-dir.y, 0.0, dir.x) * w * 0.5
	var steps := clampi(int(length / 0.75), 1, 400)
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for k in steps + 1:
		var p := a.lerp(b, float(k) / steps)
		if drape:
			p.y = ground(p.x, p.z) + 0.12
		for s: float in [-1.0, 1.0]:
			_im.surface_set_color(color)
			_im.surface_add_vertex(p + side * s)
	_im.surface_end()


func _ring(p: Vector3, r: float, color: Color) -> void:
	var prev := Vector3.INF
	for k in 25:
		var a := TAU * k / 24.0
		var q := p + Vector3(cos(a), 0.0, sin(a)) * r
		if prev != Vector3.INF:
			line(prev, q, color)
		prev = q
