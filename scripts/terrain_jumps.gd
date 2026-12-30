class_name TerrainJumps
extends RefCounted
## Dirt jumps shaped INTO the terrain (day2video3): the kicker and the landing are written into
## the heightmap, following the ground under them, so they are ordinary ground afterwards -
## Raise / Smooth / Flatten keep working on them and they blend into the hill like a dug lip.
## (DirtShapes still draws the see-through draft preview; nothing here is a separate object.)
##
## An item is the same dictionary the editor drafts: {role "kicker" | "landing", point (lip /
## knuckle), forward (travel direction), height, angle (deg: lip angle / landing slope), width,
## deck (flat top length)}.

const STEP := 0.1                 # profile resolution along the jump (m)
const BACK_SLOPE := 36.0          # degrees: back of a kicker / front of a landing (dirt at rest)
const SIDE_SLOPE := 38.0          # degrees: the shoulders
## Records with "fine" (every jump built since 2026-12-16) keep their exact shape between the 1 m
## grid points too: Terrain draws and collides them at 25 cm (see Terrain.sync_fine). "side" is how
## steep their shoulders are. Older records have neither and stay exactly as they were built.
const FINE_SNAP := 0.25
const LANDING_RUNOUT_R := 7.0     # radius of the concave bottom of a landing
const ROLL_MAX := 30.0            # degrees a lip / landing can lean sideways


## Height above the ground along the centreline, from u0 to u1 (u = metres along `forward` from
## the item's point; negative = before it). Returns [u0, PackedFloat32Array] sampled every STEP.
static func profile(item: Dictionary) -> Array:
	var h: float = item["height"]
	var ang := deg_to_rad(clampf(float(item["angle"]), 5.0, 70.0))
	var deck: float = item.get("deck", 0.0)
	if item["role"] == "kicker":
		# the wheel rides 1 m terrain facets: a deck under one cell lets the crest facet
		# straddle the lip and shave the take-off angle (see snap_point / the chord below)
		deck = maxf(deck, 0.35 if item.get("fine", false) else 1.0)
	var back := tan(deg_to_rad(clampf(side_slope(item), BACK_SLOPE, 50.0)))
	var raw: PackedFloat32Array
	var u0: float
	var u1: float
	# A table shares a join with the landing. Match its rounding on both faces.
	var smooth_r := 0.9 if item.get("tabletop", false) else 0.1
	if item["role"] == "kicker":
		# circular transition from flat to the lip angle, rising exactly `height`
		var r := h / maxf(1.0 - cos(ang), 0.01)
		var lt := r * sin(ang)
		u0 = -lt - 1.0
		u1 = deck + h / back + 1.0
		var chord := minf(0.4 if item.get("fine", false) else 1.2, lt * 0.5)
		var arc := func(u: float) -> float:
			var x := u + lt
			return r - sqrt(maxf(r * r - x * x, 0.0))
		# the arc lies above its own tangent: drop it by that gap so it meets the straight
		# last metre without a step
		var gap: float = arc.call(-chord) - (h - tan(ang) * chord)
		raw = _sample(u0, u1, func(u: float) -> float:
			if u <= -lt:
				return 0.0
			if u >= -chord and u <= 0.0:
				# last metre: the straight lip line, so the final 1 m facet has the full
				# requested angle (an arc's chord there would be a few degrees flatter)
				return h + tan(ang) * u
			if u < -chord:
				return maxf(float(arc.call(u)) - gap, 0.0)
			if u <= deck:
				return h
			return maxf(h - back * (u - deck), 0.0))
	else:
		# landing: steep front, flat deck, rounded knuckle, straight slope, concave run-out
		var slope := tan(ang)
		var down := h / slope
		u0 = -deck - h / back - 1.0
		u1 = down + LANDING_RUNOUT_R * sin(ang) + 2.0
		raw = _sample(u0, u1, func(u: float) -> float:
			if u < -deck:
				return maxf(h - back * (-deck - u), 0.0)
			if u <= 0.0:
				return h
			return maxf(h - slope * u, 0.0))
		smooth_r = 0.9           # knuckle and run-out are big, soft curves
	return [u0, _blur(raw, smooth_r, item["role"] == "kicker", 0.2 if item.get("fine", false) else 1.0)]


## Roll (degrees, + = the right side higher looking along `forward`): the riding surface leans
## sideways, flush with the ground where the lip starts and fully rolled at its top, so it kicks
## the rider a little to the low side. 0 on older records.
static func roll(item: Dictionary) -> float:
	return clampf(float(item.get("roll", 0.0)), -ROLL_MAX, ROLL_MAX)


## How steep the shoulders are (degrees).
static func side_slope(item: Dictionary) -> float:
	return clampf(float(item.get("side", SIDE_SLOPE)), 25.0, 65.0)


static func _sample(u0: float, u1: float, f: Callable) -> PackedFloat32Array:
	var n := int(ceil((u1 - u0) / STEP)) + 1
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = f.call(u0 + i * STEP)
	return out


## Gaussian blur of the profile (rounds lips, knuckles and run-outs). A kicker keeps its
## transition face exact: only the lip edge and the back get rounded, never the ramp itself.
static func _blur(a: PackedFloat32Array, radius: float, keep_peak: bool, edge := 1.0) -> PackedFloat32Array:
	var k := maxi(1, int(radius / STEP))
	var w := PackedFloat32Array()
	var ws := 0.0
	for i in range(-k, k + 1):
		var g := exp(-0.5 * pow(float(i) / (k * 0.5), 2.0))
		w.append(g)
		ws += g
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		var s := 0.0
		for j in range(-k, k + 1):
			s += a[clampi(i + j, 0, a.size() - 1)] * w[j + k]
		out[i] = s / ws
	if keep_peak:
		# the transition face stays exact up to just under the lip
		var peak := 0
		for i in a.size():
			if a[i] > a[peak]:
				peak = i
		# ...and so does the lip edge and the first deck cell (rounding it shaves the take-off)
		for i in range(0, mini(peak + int(edge / STEP), a.size())):
			out[i] = a[i]
	return out


static func _at(prof: Array, u: float) -> float:
	var u0: float = prof[0]
	var a: PackedFloat32Array = prof[1]
	var x := (u - u0) / STEP
	if x <= 0.0 or x >= a.size() - 1:
		return 0.0
	var i := int(x)
	return lerpf(a[i], a[i + 1], x - i)


## Frame of a (levelled) item: [profile, point, forward, side, core, reach, u0, u1].
static func _frame(item: Dictionary) -> Array:
	var prof := profile(item)
	var p: Vector3 = item["point"]
	var f: Vector3 = item["forward"]
	f = Vector3(f.x, 0, f.z).normalized()
	var side := Vector3(-f.z, 0, f.x)
	var h: float = item["height"]
	var core := float(item["width"]) * 0.5
	var side_tan := tan(deg_to_rad(side_slope(item)))
	var reach := core + 1.5 * h / side_tan + 2.0
	var u0: float = prof[0]
	var u1: float = u0 + (prof[1] as PackedFloat32Array).size() * STEP
	var roll_tan := tan(deg_to_rad(roll(item)))
	reach += absf(roll_tan) * core * 1.5 / side_tan          # the high side is taller: wider shoulder
	return [prof, p, f, side, core, reach, u0, u1, side_tan, bool(item.get("fine", false)), roll_tan, h]


## Height added over the ground at (x, z) and the dirt weight there: [add, dirt_w].
static func _add_at(fr: Array, x: float, z: float) -> Vector2:
	var p: Vector3 = fr[1]
	var d := Vector3(x - p.x, 0, z - p.z)
	var u := d.dot(fr[2])
	var ls := d.dot(fr[3])
	var l := absf(ls)
	if l > fr[5] or u < fr[6] or u > fr[7]:
		return Vector2.ZERO
	var core: float = fr[4]
	var ph := _at(fr[0], u)
	var roll_tan: float = fr[10]
	if roll_tan != 0.0 and ph > 0.0:
		# rolled: the height across the riding width tilts by the roll, scaled with how far up the
		# lip this is (flush at its foot); the shoulder beyond the edge falls from the edge height
		ph = maxf(ph * (1.0 + roll_tan * clampf(ls, -core, core) / maxf(float(fr[11]), 0.25)), 0.0)
	# rounded shoulders: full height across the riding width, then one soft fall-off whose
	# width grows with the local height (tall lips get wide, natural sides). A smoothstep is 1.5x
	# its average slope at the middle, so the run is 1.5x height / tan: the steepest point of the
	# side is SIDE_SLOPE, not steeper.
	var local_shoulder := 1.5 * ph / float(fr[8]) + (0.4 if fr[9] else 1.0)
	var s := 1.0 - smoothstep(core, core + local_shoulder, l)
	var dirt_w := 1.0 - smoothstep(core * 0.8, core + local_shoulder + 0.6, l) if ph > 0.01 else 0.0
	if fr[9]:
		# only the riding surface is dirt: plants grow right up the sides
		dirt_w = 1.0 - smoothstep(core - 0.1, core + 0.9, l) if ph > 0.01 else 0.0
	return Vector2(ph * s, dirt_w)


## The detail a "fine" record adds between the 1 m grid points: cell index -> 25 heights (5 x 5,
## 25 cm apart) over the flat triangles the grid alone would make. Zero on the grid points.
static func fine_detail(rec: Dictionary) -> Dictionary:
	var out := {}
	var fr := _frame(rec)
	var b := _bounds(fr)
	var n := Terrain.N
	var i0 := maxi(int(floor(b.position.x + Terrain.HALF)) - 1, 2)
	var i1 := mini(int(ceil(b.end.x + Terrain.HALF)), n - 5)
	var j0 := maxi(int(floor(b.position.y + Terrain.HALF)) - 1, 2)
	var j1 := mini(int(ceil(b.end.y + Terrain.HALF)), n - 5)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var a := PackedFloat32Array()
			a.resize(25)
			var most := 0.0
			for q in 5:
				for p in 5:
					var v := _add_at(fr, i + p * 0.25 - Terrain.HALF, j + q * 0.25 - Terrain.HALF).x
					a[q * 5 + p] = v
					most = maxf(most, v)
			if most < 0.002:
				continue
			var h00 := a[0]
			var h10 := a[4]
			var h01 := a[20]
			var h11 := a[24]
			for q in 5:
				for p in 5:
					var tx := p * 0.25
					var tz := q * 0.25
					var flat := h00 + (h10 - h00) * tx + (h01 - h00) * tz if tx + tz <= 1.0 \
						else h11 + (h01 - h11) * (1.0 - tx) + (h10 - h11) * (1.0 - tz)
					a[q * 5 + p] -= flat
			out[j * n + i] = a
	return out


static func _bounds(fr: Array) -> Rect2:
	var p: Vector3 = fr[1]
	var f: Vector3 = fr[2]
	var side: Vector3 = fr[3]
	var reach: float = fr[5]
	var r := Rect2(Vector2(p.x, p.z), Vector2.ZERO)
	for u: float in [fr[6], fr[7]]:
		for k: float in [-reach, reach]:
			var c := p + f * u + side * k
			r = r.expand(Vector2(c.x, c.z))
	return r


## Writes the item into the terrain: new height = ground + profile × rounded shoulder falloff
## (never lower than the ground), and packs dirt over it. Goes through Terrain.set_cell, so
## editor undo / redo and saving see every cell.
static func stamp(terrain: Terrain, item: Dictionary, surface: float) -> Dictionary:
	var rec := level_angle(terrain, item)
	apply(terrain, rec, 1.0, surface)
	return rec


## Adds (sign 1) or takes away (sign -1) a stamped record's shape. Re-editing a built jump is
## apply(old, -1) then apply(new, 1): whatever was brushed on top of it stays.
static func apply(terrain: Terrain, rec: Dictionary, sign: float, surface: float) -> void:
	terrain.keep_fine = true          # this moves the shape itself: it wears no detail away
	var fr := _frame(rec)
	var b := _bounds(fr)
	var n := Terrain.N
	var i0 := maxi(int(floor(b.position.x + Terrain.HALF)), 1)
	var i1 := mini(int(ceil(b.end.x + Terrain.HALF)), n - 2)
	var j0 := maxi(int(floor(b.position.y + Terrain.HALF)), 1)
	var j1 := mini(int(ceil(b.end.y + Terrain.HALF)), n - 2)
	for j in range(j0, j1 + 1):
		for i in range(i0, i1 + 1):
			var a := _add_at(fr, float(i) - Terrain.HALF, float(j) - Terrain.HALF)
			if a.x < 0.002 and (a.y <= 0.0 or sign < 0.0):
				continue
			var idx := j * n + i
			var paint: float = terrain.dirt[idx]
			if surface >= 0.0 and sign > 0.0:
				paint = lerpf(paint, surface, clampf(a.y, 0.0, 1.0))
			terrain.set_cell(idx, terrain.heights[idx] + a.x * sign, paint)
	terrain.keep_fine = false


## Preview of a record as it stands (no re-measuring): used for the re-edit ghost.
static func record_mesh(terrain: Terrain, rec: Dictionary) -> ArrayMesh:
	return _mesh(terrain, _frame(rec))


## See-through preview of what stamp() will build: the new surface on a 0.5 m grid, lifted a
## few cm so it shows over the ground (only where it actually adds height).
static func preview_mesh(terrain: Terrain, item: Dictionary) -> ArrayMesh:
	return _mesh(terrain, _frame(level_angle(terrain, item)))


static func _mesh(terrain: Terrain, fr: Array) -> ArrayMesh:
	var b := _bounds(fr)
	var cell := 0.25 if fr[9] else 0.5
	var nx := int(ceil(b.size.x / cell)) + 1
	var nz := int(ceil(b.size.y / cell)) + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pt := func(ix: int, iz: int) -> Vector3:
		var x := b.position.x + ix * cell
		var z := b.position.y + iz * cell
		var a := _add_at(fr, x, z)
		return Vector3(x, terrain.get_height(x, z) + a.x + 0.04, z)
	var add := func(ix: int, iz: int) -> float:
		return _add_at(fr, b.position.x + ix * cell, b.position.y + iz * cell).x
	for iz in nz - 1:
		for ix in nx - 1:
			if maxf(maxf(add.call(ix, iz), add.call(ix + 1, iz)), maxf(add.call(ix, iz + 1), add.call(ix + 1, iz + 1))) < 0.03:
				continue
			var a: Vector3 = pt.call(ix, iz)
			var bb: Vector3 = pt.call(ix + 1, iz)
			var c: Vector3 = pt.call(ix + 1, iz + 1)
			var d: Vector3 = pt.call(ix, iz + 1)
			for v: Vector3 in [a, bb, c, a, c, d]:
				st.add_vertex(v)
	st.generate_normals()
	return st.commit()


## Lip and landing angles are measured from HORIZONTAL (how riders and the flight think), but
## the profile is added on top of the ground: on a run-in that drops 15° a "30°" lip needs 45°
## over the ground. Returns a copy with `angle` turned into the angle over the local ground.
static func level_angle(terrain: Terrain, item: Dictionary) -> Dictionary:
	var p: Vector3 = item["point"]
	var f: Vector3 = item["forward"]
	f = Vector3(f.x, 0, f.z).normalized()
	var gt := 0.0
	if item["role"] == "kicker":
		# ground slope over the run-in just before the lip (positive = downhill)
		# measured where the last facet sits (the final metre or so before the lip)
		# (on the bare grid: detail of a jump already standing there is not ground)
		gt = (terrain.get_height(p.x - f.x * 1.5, p.z - f.z * 1.5) - terrain.get_height(p.x, p.z)) / 1.5
	else:
		# ground falling away below the landing already gives some of the slope
		gt = -(terrain.get_height(p.x, p.z) - terrain.get_height(p.x + f.x * 5.0, p.z + f.z * 5.0)) / 5.0
	var out := item.duplicate()
	out["asked"] = float(item.get("asked", item["angle"]))
	out["ground_tan"] = gt
	return relevel(out)


## Angle over the ground from the asked (horizontal) angle and the remembered ground slope:
## slopes add as tangents.
static func relevel(rec: Dictionary) -> Dictionary:
	var t := tan(deg_to_rad(float(rec["asked"]))) + float(rec["ground_tan"])
	if rec["role"] == "kicker":
		rec["angle"] = clampf(rad_to_deg(atan(t)), 8.0, 65.0)
	else:
		rec["angle"] = clampf(rad_to_deg(atan(maxf(t, 0.1))), 6.0, 60.0)
	return rec


## The lip / knuckle on a terrain vertex (integer x, z: the grid is 1 m from -HALF), so the
## take-off edge is a mesh edge and the last facet carries the full lip angle.
static func snap_point(p: Vector3, fine := false) -> Vector3:
	if fine:
		return Vector3(snappedf(p.x, FINE_SNAP), p.y, snappedf(p.z, FINE_SNAP))
	return Vector3(roundf(p.x), p.y, roundf(p.z))


## Centreline ride line over the item on the CURRENT ground (for the draft's flight preview).
static func line(terrain: Terrain, item: Dictionary) -> PackedVector3Array:
	item = level_angle(terrain, item)
	var prof := profile(item)
	var p: Vector3 = item["point"]
	var f: Vector3 = item["forward"]
	f = Vector3(f.x, 0, f.z).normalized()
	var u0: float = prof[0]
	var n := (prof[1] as PackedFloat32Array).size()
	var out := PackedVector3Array()
	var i := 0
	while i < n:
		var u := u0 + i * STEP
		var q := p + f * u
		out.append(Vector3(q.x, terrain.get_height(q.x, q.z) + _at(prof, u), q.z))
		i += 5          # every 0.5 m
	return out
