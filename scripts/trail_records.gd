class_name TrailRecords
extends RefCounted
## Trails as things you keep editing (Workshop update, Stage 2).
##
## A trail drawn with the Trail tool is remembered in editor_data["trails"] (id -> record), so
## the Select tool can pick it again: drag its points, change its width, berms, rollers and
## surface (for the whole trail or one section between two points), give it a name and a
## difficulty. A change takes the trail's own ground back out and lays it again.
##
## record: {name, diff (0 green, 1 blue, 2 black, 3 double black), timed (start/finish timing),
##   points (the clicked points), settings {width, depth, smoothing, max_grade, berm, roller_h,
##   roller_gap, polish, surface}, sections [{key: value}] (one per stretch between two points:
##   overrides of width / berm / roller_h / surface), line (the built centreline, ~2 m apart),
##   idx / before / after (every grid point the trail moved: its height and dirt before and after,
##   two floats each; taking the trail out puts back before + whatever was changed on top since)}

const KEY := "trails"
const DIFF_NAMES := ["Green", "Blue", "Black", "Double black"]
const DIFF_COLORS := [Color("#3fae49"), Color("#2f6fd6"), Color("#15171a"), Color("#15171a")]
const SECTION_KEYS := ["width", "berm", "roller_h", "surface"]
const SURFACES := [2.0, 1.0, 0.58, 0.0, -1.0]
const DEFAULTS := {"width": 4.0, "depth": 0.0, "smoothing": 4.0, "max_grade": 0.0, "berm": 0.8,
	"roller_h": 0.0, "roller_gap": 7.0, "polish": true, "surface": 1}
const BLEND := 6.0                   # m: a section's settings ease into the next one's over this


static func all(t: Terrain) -> Dictionary:
	return t.editor_data.get(KEY, {})


static func get_rec(t: Terrain, id: String) -> Dictionary:
	return all(t).get(id, {})


static func _put(t: Terrain, id: String, rec: Dictionary) -> void:
	var d: Dictionary = all(t).duplicate()
	if rec.is_empty():
		d.erase(id)
	else:
		d[id] = rec
	if d.is_empty():
		t.editor_data.erase(KEY)
	else:
		t.editor_data[KEY] = d


static func new_id(t: Terrain) -> String:
	var d := all(t)
	var n := d.size() + 1
	while d.has("t%d" % n):
		n += 1
	return "t%d" % n


static func default_name(t: Terrain) -> String:
	var used := {}
	for r: Dictionary in all(t).values():
		used[str(r.get("name", ""))] = true
	var n := 1
	while used.has("Trail %d" % n):
		n += 1
	return "Trail %d" % n


## Every timed trail's gates, for Race: [{id, name, diff, start, finish, checkpoints}] (start/finish
## gates are {point, heading, width}, at the two ends of the built line; checkpoints only on a trail
## that comes with some; own_gates: it has a real gate, finish and stakes, so Race draws no arches).
static func timed(t: Terrain) -> Array:
	var out: Array = []
	var d := all(t)
	var ids := d.keys()
	ids.sort()
	for id: String in ids:
		var r: Dictionary = d[id]
		var line: PackedVector3Array = r.get("line", PackedVector3Array())
		if not bool(r.get("timed", true)) or line.size() < 3:
			continue
		var w := float(r.get("settings", {}).get("width", 4.0)) + 8.0
		out.append({"id": id, "name": str(r.get("name", "Trail")), "diff": int(r.get("diff", 0)),
			"start": _gate(line, 0, w), "finish": _gate(line, line.size() - 1, w),
			"checkpoints": r.get("checkpoints", []), "own_gates": bool(r.get("built_in", false))})
	return out


static func _gate(line: PackedVector3Array, i: int, w: float) -> Dictionary:
	var a := line[clampi(i - 1, 0, line.size() - 1)] if i > 0 else line[0]
	var b := line[clampi(i + 1, 0, line.size() - 1)] if i == 0 else line[i]
	var h := Vector3(b.x - a.x, 0.0, b.z - a.z)
	if h.length_squared() < 0.0001:
		h = Vector3.FORWARD
	# the start a little way in (riders roll up to it), the finish a little before the end
	var p := line[i]
	if i == 0 and line.size() > 3:
		p = line[1]
	elif i > 0 and line.size() > 3:
		p = line[line.size() - 2]
	return {"point": p, "heading": h.normalized(), "width": w}


# ------------------------------------------------------------------ building

## The Trail tool just built `points` with `settings`: the changes it made are in `changes`
## (Terrain.capture: index -> value before). Makes the record and returns its id.
static func remember(t: Terrain, points: PackedVector3Array, settings: Dictionary, changes: Dictionary,
		line: PackedVector3Array) -> String:
	var id := new_id(t)
	var rec := {"name": default_name(t), "diff": 0, "timed": true, "points": points.duplicate(),
		"settings": settings.duplicate(), "sections": []}
	_store_changes(t, rec, changes, line)
	_put(t, id, rec)
	return id


static func _store_changes(t: Terrain, rec: Dictionary, changes: Dictionary, line: PackedVector3Array) -> void:
	var idx := PackedInt32Array()
	var before := PackedFloat32Array()
	var after := PackedFloat32Array()
	for i: int in changes:
		var b: Vector2 = changes[i]
		if is_equal_approx(b.x, t.heights[i]) and is_equal_approx(b.y, t.dirt[i]):
			continue
		idx.append(i)
		before.append(b.x)
		before.append(b.y)
		after.append(t.heights[i])
		after.append(t.dirt[i])
	rec["idx"] = idx
	rec["before"] = before
	rec["after"] = after
	var thin := PackedVector3Array()
	var last := Vector3.INF
	for k in line.size():
		var p := line[k]
		if last == Vector3.INF or Vector2(p.x - last.x, p.z - last.z).length() >= 2.0 or k == line.size() - 1:
			thin.append(Vector3(p.x, t.get_height(p.x, p.z), p.z))
			last = p
	rec["line"] = thin


## Takes the trail's own ground out: every point goes back to its height before the trail plus
## whatever was changed on top of it since (a jump dug into it, a brush stroke over it).
static func _take_out(t: Terrain, rec: Dictionary) -> void:
	var idx: PackedInt32Array = rec.get("idx", PackedInt32Array())
	var before: PackedFloat32Array = rec.get("before", PackedFloat32Array())
	var after: PackedFloat32Array = rec.get("after", PackedFloat32Array())
	if before.size() != idx.size() * 2 or after.size() != idx.size() * 2:
		return
	for k in idx.size():
		var i := idx[k]
		var h := before[k * 2] + (t.heights[i] - after[k * 2])
		var d := t.dirt[i]
		if absf(d - after[k * 2 + 1]) < 0.02:
			d = before[k * 2 + 1]
		t.set_cell(i, h, d)


## Jump records sitting on the line (or near it): lifted out before the trail is relaid, put
## back after, so they ride on the new ground.
static func _jumps_near(t: Terrain, lines: Array, reach: float) -> Array:
	var out: Array = []
	var recs: Array = t.editor_data.get("jumps", [])
	for i in recs.size():
		var p: Vector3 = recs[i].get("point", Vector3.INF)
		for line: PackedVector3Array in lines:
			if _dist_to_line(Vector2(p.x, p.z), line) < reach:
				out.append(i)
				break
	return out


static func _dist_to_line(p: Vector2, line: PackedVector3Array) -> float:
	var best := INF
	for k in range(1, line.size()):
		var a := Vector2(line[k - 1].x, line[k - 1].z)
		var b := Vector2(line[k].x, line[k].z)
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	if line.size() == 1:
		best = p.distance_to(Vector2(line[0].x, line[0].z))
	return best


## Lays the trail again from its record (after its points or settings changed).
static func relay(t: Terrain, id: String, mark_smooth := true) -> bool:
	var rec: Dictionary = get_rec(t, id).duplicate(true)
	if rec.is_empty():
		return false
	var pts: PackedVector3Array = rec.points
	if pts.size() < 2:
		return false
	var s: Dictionary = rec.settings
	var reach := float(s.get("width", 4.0)) * 0.5 + 6.0
	var near := _jumps_near(t, [rec.get("line", PackedVector3Array()), Lines.trail_curve(pts, 2.0)], reach)
	var jumps: Array = t.editor_data.get("jumps", [])
	for i: int in near:
		TerrainJumps.apply(t, jumps[i], -1.0, -1.0)
	_take_out(t, rec)
	t.capture = {}
	t.mark_smooth = mark_smooth and OS.get_environment("LOAM_NO_SMOOTH") != "1"
	var line := lay(t, rec)
	t.mark_smooth = false
	var changes: Dictionary = t.capture
	t.capture = null
	_store_changes(t, rec, changes, line)
	for i: int in near:
		TerrainJumps.apply(t, jumps[i], 1.0, -1.0)
	_put(t, id, rec)
	t.sync_fine()
	return true


const Lines := preload("res://scripts/editor_lines.gd")


## Builds the trail into the ground (no record keeping). Returns the built centreline.
static func lay(t: Terrain, rec: Dictionary) -> PackedVector3Array:
	var s: Dictionary = DEFAULTS.duplicate()
	s.merge(rec.get("settings", {}), true)
	var pts: PackedVector3Array = rec.points
	var line := Lines.trail(t, pts, float(s.depth), int(s.smoothing), float(s.max_grade) / 100.0)
	var sections: Array = rec.get("sections", [])
	var rollers := _section_values(line, pts, sections, "roller_h", float(s.roller_h))
	var any_roller := false
	for v in rollers:
		any_roller = any_roller or v > 0.0
	if any_roller:
		line = _rollers(line, rollers, float(s.roller_gap))
	var widths := _section_values(line, pts, sections, "width", float(s.width))
	var berms := _section_values(line, pts, sections, "berm", float(s.berm))
	var surf := _section_values(line, pts, sections, "surface", float(int(s.surface)), true)
	for k in surf.size():
		surf[k] = SURFACES[clampi(int(surf[k]), 0, SURFACES.size() - 1)]
	var wmax := 0.0
	var bmax := 0.0
	for v in widths:
		wmax = maxf(wmax, v)
	for v in berms:
		bmax = maxf(bmax, v)
	t.build_corridor(line, wmax, SURFACES[clampi(int(s.surface), 0, 4)], bmax,
		{"width": widths, "bank": berms, "surface": surf})
	if bool(s.polish):
		var skip: Array = []
		for r: Variant in t.editor_data.get("jumps", []):
			if r is Dictionary and r.has("point"):
				skip.append(r["point"])
		t.polish_line(line, wmax, 1.0, skip, wmax)
	return line


## One value per line point: the setting of the section the point is in (a section's override,
## else the trail's own), eased over BLEND metres where sections meet. `step`: no easing
## (the surface: packed sand and loose dirt don't mix into something in between).
static func _section_values(line: PackedVector3Array, pts: PackedVector3Array, sections: Array, key: String,
		base: float, step := false) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(line.size())
	var vals := PackedFloat32Array()
	var any := false
	for k in pts.size() - 1:
		var sec: Dictionary = sections[k] if k < sections.size() and sections[k] is Dictionary else {}
		any = any or sec.has(key)
		vals.append(float(sec.get(key, base)))
	if not any:
		out.fill(base)
		return out
	var dist := PackedFloat32Array()
	dist.resize(line.size())
	var total := 0.0
	for i in line.size():
		if i > 0:
			total += Vector2(line[i].x - line[i - 1].x, line[i].z - line[i - 1].z).length()
		dist[i] = total
		out[i] = vals[section_of(pts, Vector2(line[i].x, line[i].z))]
	if step:
		return out
	# ease: average over a window BLEND long
	var eased := PackedFloat32Array()
	eased.resize(out.size())
	var lo := 0
	var hi := 0
	var sum := 0.0
	for i in out.size():
		while hi < out.size() and dist[hi] <= dist[i] + BLEND * 0.5:
			sum += out[hi]
			hi += 1
		while dist[lo] < dist[i] - BLEND * 0.5:
			sum -= out[lo]
			lo += 1
		eased[i] = sum / maxf(hi - lo, 1)
	return eased


## Which stretch between two clicked points `p` is nearest to.
static func section_of(pts: PackedVector3Array, p: Vector2) -> int:
	var best := INF
	var k_best := 0
	for k in range(1, pts.size()):
		var a := Vector2(pts[k - 1].x, pts[k - 1].z)
		var b := Vector2(pts[k].x, pts[k].z)
		var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
		if d < best - 0.01:
			best = d
			k_best = k - 1
	return k_best


## Rollers with a height per point (see BuildMode._rollers): resampled every 0.5 m.
static func _rollers(line: PackedVector3Array, amps: PackedFloat32Array, gap: float) -> PackedVector3Array:
	gap = maxf(gap, 2.0)
	var total := 0.0
	var cum := PackedFloat32Array([0.0])
	for i in range(1, line.size()):
		total += line[i - 1].distance_to(line[i])
		cum.append(total)
	if total < gap:
		return line
	var out := PackedVector3Array()
	var seg := 1
	var s := 0.0
	while s <= total:
		while seg < line.size() - 1 and cum[seg] < s:
			seg += 1
		var a := line[seg - 1]
		var b := line[seg]
		var u := clampf((s - cum[seg - 1]) / maxf(cum[seg] - cum[seg - 1], 0.001), 0.0, 1.0)
		var p := a.lerp(b, u)
		var amp := lerpf(amps[seg - 1], amps[seg], u)
		var ease := smoothstep(0.0, gap, s) * smoothstep(0.0, gap, total - s)
		p.y += amp * 0.5 * (1.0 - cos(TAU * s / gap)) * ease
		out.append(p)
		s += 0.5
	if out[-1].distance_to(line[-1]) > 0.05:
		out.append(line[-1])
	else:
		out[-1] = line[-1]
	return out


# ------------------------------------------------------------------ Select tool

## The trail whose built line passes within its width (+1 m) of `at`, or "".
static func pick(t: Terrain, at: Vector3) -> String:
	var best := ""
	var best_d := INF
	var d := all(t)
	for id: String in d:
		var r: Dictionary = d[id]
		if bool(r.get("built_in", false)):       # (Ten Stitches: baked ground and rocks, not a drawn trail to drag)
			continue
		var reach := float(r.get("settings", {}).get("width", 4.0)) * 0.5 + 1.0
		var dd := _dist_to_line(Vector2(at.x, at.z), r.get("line", PackedVector3Array()))
		if dd < reach and dd < best_d:
			best_d = dd
			best = id
	return best


static func describe(t: Terrain, id: String) -> String:
	var r := get_rec(t, id)
	if r.is_empty():
		return ""
	var line: PackedVector3Array = r.get("line", PackedVector3Array())
	var length := 0.0
	for k in range(1, line.size()):
		length += line[k - 1].distance_to(line[k])
	var drop := line[0].y - line[line.size() - 1].y if line.size() > 1 else 0.0
	return "%s (%s, %.0f m, %+.0f m). Drag a point to reshape it, Alt+click the line to add one; change it on the right." % [
		r.get("name", "Trail"), DIFF_NAMES[clampi(int(r.get("diff", 0)), 0, 3)].to_lower(), length, -drop]


static func capture(sel, id: String) -> Dictionary:
	var r := get_rec(sel.terrain, id)
	if r.is_empty():
		return {}
	var pts: PackedVector3Array = r.points
	var c := Vector2.ZERO
	for p in pts:
		c += Vector2(p.x, p.z)
	c = (c / pts.size()).round()
	var loc := PackedVector3Array()
	for p in pts:
		loc.append(Vector3(p.x - c.x, p.y - sel.ground(p.x, p.z), p.z - c.y))
	var keep := r.duplicate(true)
	for k in ["idx", "before", "after", "line"]:
		keep.erase(k)
	keep["points"] = loc
	return {"size": Vector2.ZERO, "w": 0, "h": 0, "ground": false, "smooth": PackedVector2Array(), "records": [],
		"trail": keep, "angle0": 0.0}


## Pastes a copied trail: laid fresh at the new place (and editable like any other).
static func paste(sel, rec: Dictionary, c: Vector2, angle: float, mirror: bool) -> String:
	var t: Terrain = sel.terrain
	var m := -1.0 if mirror else 1.0
	var pts := PackedVector3Array()
	for p: Vector3 in rec.get("points", PackedVector3Array()):
		var l := Vector2(p.x * m, p.z).rotated(angle) + c
		pts.append(Vector3(l.x, sel.ground(l.x, l.y) + p.y, l.y))
	if pts.size() < 2:
		return ""
	var id := new_id(t)
	var r := rec.duplicate(true)
	r["points"] = pts
	var name := str(rec.get("name", "Trail"))
	for x: Dictionary in all(t).values():
		if str(x.get("name", "")) == name:
			name += " copy"
			break
	r["name"] = name
	r["idx"] = PackedInt32Array()
	r["before"] = PackedFloat32Array()
	r["after"] = PackedFloat32Array()
	r["line"] = PackedVector3Array()
	_put(t, id, r)
	relay(t, id)
	return id


static func transform(sel, id: String, shift: Vector2, turn: float, mirror: bool) -> void:
	var t: Terrain = sel.terrain
	var r := get_rec(t, id).duplicate(true)
	if r.is_empty():
		return
	var pts: PackedVector3Array = r.points
	var c := Vector2.ZERO
	for p in pts:
		c += Vector2(p.x, p.z)
	c = (c / pts.size()).round()
	var m := -1.0 if mirror else 1.0
	var out := PackedVector3Array()
	for p in pts:
		var l := Vector2((p.x - c.x) * m, p.z - c.y).rotated(turn) + c + shift
		out.append(Vector3(l.x, p.y, l.y))
	r["points"] = out
	_put(t, id, r)
	relay(t, id)


static func remove(sel, id: String) -> void:
	var t: Terrain = sel.terrain
	var r := get_rec(t, id)
	if r.is_empty():
		return
	var near := _jumps_near(t, [r.get("line", PackedVector3Array())], float(r.settings.get("width", 4.0)) * 0.5 + 6.0)
	var jumps: Array = t.editor_data.get("jumps", [])
	for i: int in near:
		TerrainJumps.apply(t, jumps[i], -1.0, -1.0)
	_take_out(t, r)
	for i: int in near:
		TerrainJumps.apply(t, jumps[i], 1.0, -1.0)
	_put(t, id, {})


## An area's ground just went back to the map's own: trails wholly inside are gone, the others
## forget the points inside (there's nothing of theirs left to take out there).
static func forget_inside(sel, area: Dictionary) -> void:
	var t: Terrain = sel.terrain
	var d := all(t)
	for id: String in d.keys():
		var r: Dictionary = d[id]
		if bool(r.get("built_in", false)):
			continue
		var line: PackedVector3Array = r.get("line", PackedVector3Array())
		var hs: Vector2 = area.size * 0.5
		var inside := func(p: Vector2) -> bool:
			var l: Vector2 = sel._to_local(p, area)
			return absf(l.x) <= hs.x and absf(l.y) <= hs.y
		var all_in := not line.is_empty()
		for p in line:
			all_in = all_in and inside.call(Vector2(p.x, p.z))
		if all_in:
			_put(t, id, {})
			continue
		var idx: PackedInt32Array = r.get("idx", PackedInt32Array())
		var keep := PackedInt32Array()
		var kb := PackedFloat32Array()
		var ka := PackedFloat32Array()
		var before: PackedFloat32Array = r.before
		var after: PackedFloat32Array = r.after
		for k in idx.size():
			var i := idx[k]
			if inside.call(Vector2(i % Terrain.N - Terrain.HALF, i / Terrain.N - Terrain.HALF)):
				continue
			keep.append(i)
			kb.append_array([before[k * 2], before[k * 2 + 1]])
			ka.append_array([after[k * 2], after[k * 2 + 1]])
		if keep.size() != idx.size():
			var nr := r.duplicate()
			nr["idx"] = keep
			nr["before"] = kb
			nr["after"] = ka
			_put(t, id, nr)


## The selected trail: its line, its points (handles), the picked section brighter.
static func draw_selected(sel, id: String, shift: Vector2) -> void:
	var r := get_rec(sel.terrain, id)
	if r.is_empty():
		return
	var pts: PackedVector3Array = r.points
	var line: PackedVector3Array = r.get("line", PackedVector3Array())
	var cyan := Color("#5fe3ff")
	var section: int = sel.trail_section
	for k in range(1, line.size()):
		var on := section >= 0 and section_of(pts, Vector2(line[k].x, line[k].z)) == section
		sel.line(line[k - 1], line[k], Color("#ffd166") if on else Color(cyan, 0.75))
	for k in pts.size():
		var p := pts[k]
		if sel.trail_handle == k and sel.handle_to != Vector3.INF:
			p = sel.handle_to
		p += Vector3(shift.x, 0.0, shift.y)
		sel._ring(Vector3(p.x, 0.0, p.z), 1.4, Color("#ffd166") if k == sel.trail_handle else Color.WHITE)
		sel._ring(Vector3(p.x, 0.0, p.z), 0.5, Color.WHITE)
	if sel.trail_handle >= 0 and sel.handle_to != Vector3.INF:
		var k: int = sel.trail_handle
		for n in [k - 1, k + 1]:
			if n >= 0 and n < pts.size():
				sel.line(pts[n], sel.handle_to, Color("#ffd166"))


## Settings shown for the selected trail (or the picked section): value of `key`.
static func value(t: Terrain, id: String, section: int, key: String) -> Variant:
	var r := get_rec(t, id)
	var s: Dictionary = DEFAULTS.duplicate()
	s.merge(r.get("settings", {}), true)
	var secs: Array = r.get("sections", [])
	if section >= 0 and section < secs.size() and (secs[section] as Dictionary).has(key):
		return secs[section][key]
	return s.get(key)


## Changes a setting (of the whole trail, or of one section) and relays the trail.
static func set_value(t: Terrain, id: String, section: int, key: String, v: Variant) -> void:
	var r := get_rec(t, id).duplicate(true)
	if r.is_empty():
		return
	if key in ["name", "diff", "timed"]:
		r[key] = v
		_put(t, id, r)
		return
	if section >= 0 and key in SECTION_KEYS:
		var secs: Array = r.get("sections", [])
		while secs.size() < (r.points as PackedVector3Array).size() - 1:
			secs.append({})
		var sec: Dictionary = (secs[section] as Dictionary).duplicate()
		sec[key] = v
		secs[section] = sec
		r["sections"] = secs
	else:
		var s: Dictionary = r.get("settings", {}).duplicate()
		s[key] = v
		r["settings"] = s
	_put(t, id, r)
	relay(t, id)


static func clear_section(t: Terrain, id: String, section: int) -> void:
	var r := get_rec(t, id).duplicate(true)
	var secs: Array = r.get("sections", [])
	if section < 0 or section >= secs.size() or (secs[section] as Dictionary).is_empty():
		return
	secs[section] = {}
	r["sections"] = secs
	_put(t, id, r)
	relay(t, id)


## Moves / adds / removes one of the trail's points and relays it.
static func move_point(t: Terrain, id: String, k: int, to: Vector3) -> void:
	var r := get_rec(t, id).duplicate(true)
	var pts: PackedVector3Array = (r.get("points", PackedVector3Array()) as PackedVector3Array).duplicate()
	if k < 0 or k >= pts.size():
		return
	pts[k] = to
	r["points"] = pts
	_put(t, id, r)
	relay(t, id)


static func insert_point(t: Terrain, id: String, at: Vector3) -> int:
	var r := get_rec(t, id).duplicate(true)
	var pts: PackedVector3Array = (r.get("points", PackedVector3Array()) as PackedVector3Array).duplicate()
	if pts.size() < 2 or pts.size() >= 64:
		return -1
	var k := section_of(pts, Vector2(at.x, at.z)) + 1
	pts.insert(k, at)
	var secs: Array = r.get("sections", [])
	if k - 1 < secs.size():
		secs.insert(k, (secs[k - 1] as Dictionary).duplicate())     # the split stretch keeps its settings
	r["points"] = pts
	r["sections"] = secs
	_put(t, id, r)
	relay(t, id)
	return k


static func remove_point(t: Terrain, id: String, k: int) -> bool:
	var r := get_rec(t, id).duplicate(true)
	var pts: PackedVector3Array = (r.get("points", PackedVector3Array()) as PackedVector3Array).duplicate()
	if pts.size() <= 2 or k < 0 or k >= pts.size():
		return false
	pts.remove_at(k)
	var secs: Array = r.get("sections", [])
	if not secs.is_empty():
		secs.remove_at(clampi(k if k < secs.size() else k - 1, 0, secs.size() - 1))
	r["points"] = pts
	r["sections"] = secs
	_put(t, id, r)
	relay(t, id)
	return true
