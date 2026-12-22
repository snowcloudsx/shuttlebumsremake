class_name TrailRocks
extends Node3D
## Rock gardens, loose stones and roots along the Green Hills trails (day2video1 item 7).
##
## Pale limestone slabs half sunk in the tread, gravel patches, edge stones, and roots that
## cross the line from cut stumps beside the trail. Everything comes from a fixed seed, so every
## player gets the same rocks. Geometry is merged per 32 m chunk (one mesh for rocks/roots/stumps,
## one for gravel) with trimesh collision on layer 1, which the bike's raycast wheels hit.
## Jump run-ins and landings, tight berms, the spawn and the ridge gap are kept clean.
## Anything whose ground the Trail Workshop changes is hidden, and comes back on undo.
##
## Big gardens (day2video3 16-20.5 s): long bands of huge jagged limestone boulders (2-4 m) on
## both sides of the loop trail, with a line of rideable slabs threading through the middle,
## and a boulder band lining the steep ridge chute outside the tread.
##
## Hook-up (main.gd, after the terrain is generated):  add_child(TrailRocks.create(terrain))

const SEED := 7177
const CHUNK := 32.0
const POLL := 0.5            # seconds for one full pass of the edit check
const TOL := 0.03            # metres of height change that hides an item
const BIG_RANGE := 150.0     # visibility range of rocks / roots / stumps (web: WEB_SCALE x)
const SMALL_RANGE := 45.0    # gravel
const HUGE_RANGE := 320.0    # big-garden boulders
const WEB_SCALE := 0.65

enum Kind { ROCK, GRAVEL, ROOT, STUMP, BOULDER }
enum Layer { BIG, SMALL, HUGE }      # which merged mesh an item goes in

const LIME := Color(0.86, 0.85, 0.80)
const LIME_WARM := Color(0.84, 0.80, 0.72)
const STAIN := Color(0.55, 0.44, 0.34)
const BARK := Color(0.27, 0.20, 0.14)
const BARK_WORN := Color(0.52, 0.42, 0.32)
const WOOD := Color(0.66, 0.53, 0.36)
const GREY := Color(0.88, 0.88, 0.86)

## Big gardens on the loop: wanted lengths (m), each centred in the longest stretch still free
## of jumps, bermed turns and other big gardens.
const LOOP_BIG := [34.0, 30.0]
const RIDGE_BAND := Vector2(24.0, 82.0)   # ridge s range lined with boulders (outside the tread)

var terrain: Terrain
var _web := OS.has_feature("web")
var _chunks := {}            # Vector2i -> Dictionary (items, valid, big, small, body, shape)
var _keys: Array = []
var _poll_i := 0
var _poll_t := 0.0
var _seen_serial := -1
var _pass_left := 0
var _mat: StandardMaterial3D
var _rng := RandomNumberGenerator.new()
var _big_rng := RandomNumberGenerator.new()   # own stream, so the small gardens keep their places
var _watch := SceneryPick.Watch.new()         # pieces deleted in the Workshop
## Loop-trail big gardens: {"start": Vector3 on the line 12 m before, "dir": Vector3, "length": m}
var big_sites: Array = []


static func create(t: Terrain) -> TrailRocks:
	var r := TrailRocks.new()
	r.name = "TrailRocks"
	r.terrain = t
	r.build()
	return r


func build() -> void:
	var t0 := Time.get_ticks_msec()
	process_mode = Node.PROCESS_MODE_ALWAYS     # keeps up with Workshop edits made while paused
	add_to_group(SceneryPick.GROUP)
	_watch.changed(terrain)
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true       # same convention as the terrain's colours
	_mat.roughness = 0.92
	Graphics.style_material(_mat)       # Realistic: triplanar grain and bump
	WeatherGround.register(_mat)        # darker when wet, snow on top
	_rng.seed = SEED
	_big_rng.seed = SEED + 1
	var loop := _loop_line()
	if terrain.is_tutorial() or terrain.is_flat_grass() or Terrain.career_map != "":
		pass                     # (the tutorial's course: its lanes, no ridge rock gardens across them)
	elif terrain.style == Terrain.Style.GREEN_HILLS:    # Ridgelands / Badlands: a clean line
		var ridge := _ridge_line()
		_big_gardens(loop, false)
		_big_gardens(ridge, true)
		_scatter_line(loop, true)
		_scatter_line(ridge, false)
	elif terrain.style == Terrain.Style.FOREST:      # rock gardens and stones on the singletrack
		_big_gardens(loop, false)
		_scatter_line(loop, true)
	_keys = _chunks.keys()
	var n := 0
	for key: Vector2i in _keys:
		var c: Dictionary = _chunks[key]
		c["valid"] = _validity(c["items"])
		_build_chunk(key)
		n += (c["items"] as Array).size()
	print("trail rocks: %d items in %d chunks, %d ms" % [n, _keys.size(), Time.get_ticks_msec() - t0])


# ---------------------------------------------------------------- trail lines

## A ridable line: points (x, z) every DS metres, unit tangents, tread half width per point,
## and distance ranges [a, b] where nothing may go in the tread.
func _loop_line() -> Dictionary:
	var pts: PackedVector2Array = terrain._trail
	var m := pts.size()
	var tang := PackedVector2Array()
	tang.resize(m)
	for k in m:
		tang[k] = (pts[mini(k + 1, m - 1)] - pts[maxi(k - 1, 0)]).normalized()
	var half := PackedFloat32Array()
	half.resize(m)
	half.fill(terrain.trail_w * 0.5)
	var keep_out: Array = []
	var hard: Array = []         # big gardens only avoid jumps and properly bermed turns
	for jd: Array in terrain._jumps:
		keep_out.append(Vector2(float(jd[0]) - 10.0, float(jd[0]) + 28.0))
		hard.append(Vector2(float(jd[0]) - 10.0, float(jd[0]) + 28.0))
	# turns are bermed: rocks there would wreck the carve
	var w := 8
	var in_turn := false
	var start := 0.0
	var peak := 0.0
	for k in m:
		var a := tang[maxi(k - w, 0)]
		var b := tang[mini(k + w, m - 1)]
		var kv := absf(a.angle_to(b)) / (2.0 * w * Terrain.DS)
		var turn := kv > 0.02
		if turn and not in_turn:
			start = k * Terrain.DS
			peak = 0.0
		if turn:
			peak = maxf(peak, kv)
		elif in_turn:
			keep_out.append(Vector2(start - 4.0, k * Terrain.DS + 4.0))
			if peak > 0.04:
				hard.append(Vector2(start - 4.0, k * Terrain.DS + 4.0))
		in_turn = turn
	keep_out.append(Vector2(-1.0, 6.0))
	keep_out.append(Vector2((m - 1) * Terrain.DS - 6.0, 1e9))
	hard.append_array([Vector2(-1.0, 10.0), Vector2((m - 1) * Terrain.DS - 10.0, 1e9)])
	return {"pts": pts, "tang": tang, "half": half, "keep_out": keep_out, "hard": hard}


func _ridge_line() -> Dictionary:
	var pts := PackedVector2Array()
	var tang := PackedVector2Array()
	var half := PackedFloat32Array()
	var s := 0.0
	while s <= 182.0:
		pts.append(Vector2(Terrain.RIDGE_START.x, Terrain.RIDGE_START.y - s))
		tang.append(Vector2(0.0, -1.0))
		half.append(lerpf(4.0, 8.0, smoothstep(111.0, 145.0, s)))
		s += Terrain.DS
	# spawn, the step-up kicker / gap / landing and its flat-bottom transition, end of the runout
	var keep_out := [Vector2(-1.0, 16.0), Vector2(88.0, 168.0), Vector2(176.0, 1e9)]
	return {"pts": pts, "tang": tang, "half": half, "keep_out": keep_out}


static func _blocked_hard(line: Dictionary, a: float, b: float) -> bool:
	for r: Vector2 in line.get("hard", line["keep_out"]):
		if b > r.x and a < r.y:
			return true
	for g: Vector2 in line.get("garden_list", []):
		if b > g.x - 20.0 and a < g.y + 20.0:
			return true
	return false


static func _blocked(line: Dictionary, a: float, b: float) -> bool:
	for r: Vector2 in line["keep_out"]:
		if b > r.x and a < r.y:
			return true
	return false


## World point at distance s along the line, `lat` metres to the left (+) of the centre.
static func _at(line: Dictionary, s: float, lat: float) -> Vector2:
	var pts: PackedVector2Array = line["pts"]
	var k := clampi(int(s / Terrain.DS), 0, pts.size() - 1)
	var t: Vector2 = (line["tang"] as PackedVector2Array)[k]
	return pts[k] + Vector2(-t.y, t.x) * lat


static func _tangent(line: Dictionary, s: float) -> Vector2:
	var tang: PackedVector2Array = line["tang"]
	return tang[clampi(int(s / Terrain.DS), 0, tang.size() - 1)]


static func _half(line: Dictionary, s: float) -> float:
	var half: PackedFloat32Array = line["half"]
	return half[clampi(int(s / Terrain.DS), 0, half.size() - 1)]


# ---------------------------------------------------------------- scattering

func _scatter_line(line: Dictionary, roots: bool) -> void:
	var length := ((line["pts"] as PackedVector2Array).size() - 1) * Terrain.DS
	# rock gardens
	var s := _rng.randf_range(20.0, 45.0)
	while s < length:
		var span := _rng.randf_range(7.0, 16.0)
		if _blocked(line, s - 2.0, s + span + 2.0):
			s += 4.0
			continue
		_garden(line, s, span)
		s += span + _rng.randf_range(40.0, 85.0)
	# roots from stumps beside the line
	if roots:
		s = _rng.randf_range(30.0, 60.0)
		while s < length:
			if _blocked(line, s - 4.0, s + 4.0) or _near_garden(line, s):
				s += 5.0
				continue
			_root_group(line, s)
			s += _rng.randf_range(55.0, 110.0)
	# loose stones on the edges and the odd flat one in the tread, small gravel
	s = 4.0
	while s < length:
		s += _rng.randf_range(2.5, 6.5)
		var half := _half(line, s)
		var blocked := _blocked(line, s - 1.0, s + 1.0)
		var side := 1.0 if _rng.randf() < 0.5 else -1.0
		if blocked or _rng.randf() < 0.5:
			# off the tread entirely near jumps and the spawn
			var lat := side * _rng.randf_range(half + 0.4 if blocked else half * 0.8, half + 1.6)
			var r := _rng.randf_range(0.12, 0.42)
			_add_rock(_at(line, s, lat), r, r * _rng.randf_range(0.35, 0.7), false)
		if not blocked and _rng.randf() < 0.18:
			var r := _rng.randf_range(0.15, 0.3)
			_add_rock(_at(line, s, _rng.randf_range(-half, half) * 0.6), r, _rng.randf_range(0.03, 0.06), true)
		if _rng.randf() < 0.35:
			_add_gravel(line, s, side * half * _rng.randf_range(0.55, 0.95), 2.5, 1.2, 2.5)


## Long boulder gardens. On the loop the trail threads between two banks of boulders over a line
## of low slabs; on the ridge only the sides of the chute are lined (the tread keeps its slabs).
func _big_gardens(line: Dictionary, flank_only: bool) -> void:
	var length := ((line["pts"] as PackedVector2Array).size() - 1) * Terrain.DS
	var sites: Array = []
	if flank_only:
		sites.append(RIDGE_BAND)
	else:
		for want: float in LOOP_BIG:
			var best := Vector2.ZERO
			var s := 0.0
			while s < length:
				if _blocked_hard(line, s, s + 1.0):
					s += 1.0
					continue
				var e := s
				while e < length and not _blocked_hard(line, e, e + 1.0):
					e += 1.0
				if e - s > best.y - best.x:
					best = Vector2(s, e)
				s = e
			var span := minf(want, best.y - best.x - 8.0)
			if span < 16.0:
				break
			var mid := (best.x + best.y) * 0.5
			var site := Vector2(mid - span * 0.5, mid + span * 0.5)
			sites.append(site)
			if not line.has("garden_list"):
				line["garden_list"] = []
			(line["garden_list"] as Array).append(site)
	for site: Vector2 in sites:
		_big_garden(line, site.x, site.y, flank_only)
		if not flank_only:
			(line["keep_out"] as Array).append(Vector2(site.x - 3.0, site.y + 3.0))
			var t := _tangent(line, site.x - 12.0)
			big_sites.append({"start": _ground(_at(line, site.x - 12.0, 0.0)), "dir": Vector3(t.x, 0.0, t.y),
					"length": site.y - site.x})
		else:
			if not line.has("garden_list"):
				line["garden_list"] = []
			(line["garden_list"] as Array).append(site)


func _big_garden(line: Dictionary, s0: float, s1: float, flank_only: bool) -> void:
	var r := _big_rng
	# banks of boulders on both sides; bigger and taller in the middle of the garden
	for side: float in [-1.0, 1.0]:
		var s := s0 + r.randf_range(0.0, 1.5)
		while s < s1:
			var u := (s - s0) / (s1 - s0)
			var swell := sin(PI * u)
			var half := _half(line, s)
			var rad := r.randf_range(0.6, 1.4) + swell * r.randf_range(0.0, 0.9)
			var lat := side * (half + rad * r.randf_range(0.45, 0.8) + (0.4 if flank_only else 0.0)
					+ r.randf_range(0.0, 0.8))
			_add_boulder(_at(line, s, lat), rad, rad * r.randf_range(0.6, 1.25) * lerpf(0.75, 1.15, swell))
			# now and then a huge block set further back
			if r.randf() < 0.12:
				var big := r.randf_range(2.0, 2.7)
				_add_boulder(_at(line, s + r.randf_range(-1.5, 1.5), side * (half + rad + big * 0.9)), big,
						big * r.randf_range(0.7, 1.0))
			# second row further out, half the time
			if r.randf() < 0.55:
				var rad2 := r.randf_range(1.1, 2.0)
				_add_boulder(_at(line, s + r.randf_range(-1.0, 1.0), side * (half + rad + rad2 * 0.8)), rad2,
						rad2 * r.randf_range(0.6, 1.0))
			s += rad * r.randf_range(0.8, 1.6)
			if r.randf() < 0.2:
				s += r.randf_range(2.0, 5.0)     # break the bank up into clusters
	if flank_only:
		return
	# the line through it: low flat slabs to roll over, the odd step towards the sides
	var s := s0
	while s < s1:
		var ramp := smoothstep(0.0, 4.0, s - s0) * smoothstep(0.0, 4.0, s1 - s)
		var half := _half(line, s)
		for i in r.randi_range(1, 2):
			var rad := r.randf_range(0.7, 1.4)
			var h := lerpf(0.05, r.randf_range(0.1, 0.22), ramp)
			_add_slab(_at(line, s, r.randf_range(-0.65, 0.65) * half), rad, h)
		if r.randf() < 0.35:
			var lat := (1.0 if r.randf() < 0.5 else -1.0) * r.randf_range(0.5, 0.8) * half
			_add_slab(_at(line, s, lat), r.randf_range(0.7, 1.1), lerpf(0.08, r.randf_range(0.15, 0.24), ramp))
		s += r.randf_range(0.9, 1.6)


func _add_boulder(p: Vector2, rad: float, h: float) -> void:
	var cells := [p]
	var n := ceili(rad)
	for dj in range(-n, n + 1):
		for di in range(-n, n + 1):
			if Vector2(di, dj).length() <= rad:
				cells.append(p + Vector2(di, dj))
	_add_item(Kind.BOULDER, p, {"r": rad, "h": h, "yaw": _big_rng.randf() * TAU}, cells, Layer.HUGE)


func _add_slab(p: Vector2, rad: float, h: float) -> void:
	var cells := [p, p + Vector2(rad, rad), p + Vector2(-rad, rad), p + Vector2(rad, -rad), p + Vector2(-rad, -rad)]
	_add_item(Kind.ROCK, p, {"r": rad, "h": h, "yaw": _big_rng.randf() * TAU, "smooth": true}, cells, Layer.BIG)


func _near_garden(line: Dictionary, s: float) -> bool:
	for g: Vector2 in line.get("garden_list", []):
		if s > g.x - 8.0 and s < g.y + 8.0:
			return true
	return false


func _garden(line: Dictionary, s0: float, span: float) -> void:
	if not line.has("garden_list"):
		line["garden_list"] = []
	(line["garden_list"] as Array).append(Vector2(s0, s0 + span))
	var count := int(span * _rng.randf_range(1.8, 2.6))
	for i in count:
		var s := s0 + _rng.randf() * span
		var half := _half(line, s)
		var u := _rng.randf_range(-1.0, 1.0)
		var lat := u * half * 0.92
		var edge := absf(u)
		# flat-topped slabs in the line, chunkier blocks towards the edges
		var r := _rng.randf_range(0.18, 0.5) * lerpf(1.0, 1.5, edge * edge)
		var h := _rng.randf_range(0.04, 0.11) + edge * edge * _rng.randf_range(0.0, 0.16)
		_add_rock(_at(line, s, lat), r, h, true)
	# a couple of bigger, half-buried boulders framing the garden
	for i in _rng.randi_range(1, 3):
		var s := s0 + _rng.randf() * span
		var half := _half(line, s)
		var lat := (1.0 if _rng.randf() < 0.5 else -1.0) * _rng.randf_range(half + 0.4, half + 2.2)
		var r := _rng.randf_range(0.55, 0.95)
		_add_rock(_at(line, s, lat), r, r * _rng.randf_range(0.35, 0.6), false)
	# gravel washed through it
	var gs := s0
	while gs < s0 + span:
		_add_gravel(line, gs, _rng.randf_range(-1.0, 1.0) * _half(line, gs) * 0.6, 3.0, 2.2, 6.0)
		gs += 3.0


func _root_group(line: Dictionary, s: float) -> void:
	var half := _half(line, s)
	var side := 1.0 if _rng.randf() < 0.5 else -1.0
	var stump := _at(line, s, side * _rng.randf_range(half + 1.5, half + 2.6))
	var sr := _rng.randf_range(0.22, 0.32)
	_add_item(Kind.STUMP, stump, {"r": sr, "h": _rng.randf_range(0.3, 0.6)}, [stump], Layer.BIG)
	var t := _tangent(line, s)
	# roots across the line
	for i in _rng.randi_range(1, 3):
		var ds := _rng.randf_range(-2.5, 2.5)
		var end := _at(line, s + ds, -side * _rng.randf_range(half + 0.3, half + 1.8))
		var start := stump + (end - stump).normalized() * sr * 0.8
		_add_root(start, end, _rng.randf_range(0.065, 0.1), true)
	# short ones into the grass
	for i in _rng.randi_range(2, 3):
		var a := _rng.randf() * TAU
		var dir := Vector2(cos(a), sin(a))
		if dir.dot(Vector2(-t.y, t.x) * -side) > 0.5:
			dir = -dir
		_add_root(stump + dir * sr * 0.8, stump + dir * _rng.randf_range(0.7, 1.4), _rng.randf_range(0.05, 0.08), false)


func _add_rock(p: Vector2, r: float, h: float, in_tread: bool) -> void:
	if in_tread and _orig_dirt(p) < 0.6:
		return
	var cells := [p, p + Vector2(r, r), p + Vector2(-r, r), p + Vector2(r, -r), p + Vector2(-r, -r)]
	_add_item(Kind.ROCK, p, {"r": r, "h": h, "yaw": _rng.randf() * TAU}, cells, Layer.BIG)


func _add_gravel(line: Dictionary, s: float, lat: float, along: float, across: float, density: float) -> void:
	var p := _at(line, s, lat)
	if _orig_dirt(p) < 0.5:
		return
	var t := _tangent(line, s)
	var cells := [p, p + t * along * 0.5, p - t * along * 0.5]
	var count := int(along * across * density * _rng.randf_range(0.7, 1.2))
	_add_item(Kind.GRAVEL, p, {"t": t, "along": along, "across": across, "count": count}, cells, Layer.SMALL)


func _add_root(a: Vector2, b: Vector2, r: float, crossing: bool) -> void:
	var cells := []
	var n := maxi(2, ceili(a.distance_to(b)))
	for i in n + 1:
		cells.append(a.lerp(b, float(i) / n))
	_add_item(Kind.ROOT, a, {"b": b, "r": r, "wig": _rng.randf_range(0.08, 0.22),
			"dip": _rng.randf() < 0.4 if crossing else false}, cells, Layer.BIG)


func _add_item(kind: int, p: Vector2, data: Dictionary, cells: Array, layer: int) -> void:
	data["k"] = kind
	data["p"] = p
	data["seed"] = _rng.randi()
	data["layer"] = layer
	data["id"] = SceneryPick.item_id("rock%d" % kind, p)
	# the ground each item was made for: if the live heightfield moves away from it, hide the item
	var idx := PackedInt32Array()
	var hs := PackedFloat32Array()
	var orig: PackedFloat32Array = terrain._original_heights
	for c: Vector2 in cells:
		var i := clampi(roundi(c.x + Terrain.HALF), 0, Terrain.N - 1)
		var j := clampi(roundi(c.y + Terrain.HALF), 0, Terrain.N - 1)
		var id := j * Terrain.N + i
		if idx.has(id):
			continue
		idx.append(id)
		hs.append(orig[id] if orig.size() == terrain.heights.size() else terrain.heights[id])
	data["cells"] = idx
	data["hs"] = hs
	var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
	if not _chunks.has(key):
		_chunks[key] = {"items": []}
	(_chunks[key]["items"] as Array).append(data)


func _orig_dirt(p: Vector2) -> float:
	var i := clampi(roundi(p.x + Terrain.HALF), 0, Terrain.N - 1)
	var j := clampi(roundi(p.y + Terrain.HALF), 0, Terrain.N - 1)
	var d: PackedFloat32Array = terrain._original_dirt
	return (d if d.size() == terrain.dirt.size() else terrain.dirt)[j * Terrain.N + i]


# ---------------------------------------------------------------- edits

func _validity(items: Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(items.size())
	var live := terrain.heights
	for k in items.size():
		var it: Dictionary = items[k]
		var idx: PackedInt32Array = it["cells"]
		var hs: PackedFloat32Array = it["hs"]
		var ok := 1
		if _watch.ids.has(it["id"]):         # deleted in the Workshop
			ok = 0
		else:
			for c in idx.size():
				if absf(live[idx[c]] - hs[c]) > TOL:
					ok = 0
					break
		out[k] = ok
	return out


func _process(delta: float) -> void:
	if _keys.is_empty():
		return
	if _watch.changed(terrain):          # a piece deleted or brought back: show it at once
		for key: Vector2i in _keys:
			var ch: Dictionary = _chunks[key]
			var vv := _validity(ch["items"])
			if vv != ch["valid"]:
				ch["valid"] = vv
				_build_chunk(key)
	# riding never moves the ground: only re-check (one full pass) after an edit / load
	if terrain.edit_serial != _seen_serial:
		_seen_serial = terrain.edit_serial
		_pass_left = _keys.size()
	if _pass_left <= 0:
		_poll_t = 0.0
		return
	# one full pass over all chunks every POLL seconds
	var interval := POLL / _keys.size()
	_poll_t = minf(_poll_t + delta, POLL)
	while _poll_t >= interval and _pass_left > 0:
		_poll_t -= interval
		_pass_left -= 1
		var key: Vector2i = _keys[_poll_i % _keys.size()]
		_poll_i += 1
		var c: Dictionary = _chunks[key]
		var v := _validity(c["items"])
		if v != c["valid"]:
			c["valid"] = v
			_build_chunk(key)


# ---------------------------------------------------------------- meshes

class Geo:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var faces := PackedVector3Array()
	var collide := true

	## Triangle with outward normals; emitted clockwise (Godot's front face) seen from outside.
	func tri(a: Vector3, b: Vector3, cc: Vector3, na: Vector3, nb: Vector3, nc: Vector3,
			ca: Color, cb: Color, ccol: Color) -> void:
		var fn := (b - a).cross(cc - a)
		if fn.dot(na + nb + nc) < 0.0:
			var t := b; b = cc; cc = t
			var tn := nb; nb = nc; nc = tn
			var tc := cb; cb = ccol; ccol = tc
		v.append(a); v.append(cc); v.append(b)
		n.append(na); n.append(nc); n.append(nb)
		c.append(ca); c.append(ccol); c.append(cb)
		if collide:
			faces.append(a); faces.append(cc); faces.append(b)

	func flat(a: Vector3, b: Vector3, cc: Vector3, outward: Vector3, ca: Color, cb: Color, ccol: Color) -> void:
		var fn := (b - a).cross(cc - a)
		if fn.dot(outward) < 0.0:
			fn = -fn
		fn = fn.normalized()
		tri(a, b, cc, fn, fn, fn, ca, cb, ccol)

	func mesh(material: Material) -> ArrayMesh:
		if v.is_empty():
			return null
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = v
		arr[Mesh.ARRAY_NORMAL] = n
		arr[Mesh.ARRAY_COLOR] = c
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		m.surface_set_material(0, material)
		return m


func _build_chunk(key: Vector2i) -> void:
	var c: Dictionary = _chunks[key]
	var big := Geo.new()
	var small := Geo.new()
	small.collide = false
	var huge := Geo.new()
	var items: Array = c["items"]
	var valid: PackedByteArray = c["valid"]
	for k in items.size():
		if valid[k] == 0:
			continue
		var it: Dictionary = items[k]
		var layer: int = it["layer"]
		_emit(small if layer == Layer.SMALL else (huge if layer == Layer.HUGE else big), it)
	var range_scale := WEB_SCALE if _web else 1.0
	c["big"] = _swap_mesh(c.get("big"), big.mesh(_mat), BIG_RANGE * range_scale, true)
	c["small"] = _swap_mesh(c.get("small"), small.mesh(_mat), SMALL_RANGE * range_scale, false)
	c["huge"] = _swap_mesh(c.get("huge"), huge.mesh(_mat), HUGE_RANGE * range_scale, true)
	var faces := big.faces
	faces.append_array(huge.faces)
	# collision
	if c.get("body") == null:
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("surface", "rock")
		var pm := PhysicsMaterial.new()
		pm.friction = 0.8
		body.physics_material_override = pm
		var cs := CollisionShape3D.new()
		body.add_child(cs)
		add_child(body)
		c["body"] = body
		c["shape"] = cs
	var cs: CollisionShape3D = c["shape"]
	if faces.is_empty():
		cs.shape = null
		cs.disabled = true
	else:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		cs.shape = shape
		cs.disabled = false


func _emit(g: Geo, it: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = it["seed"]
	match int(it["k"]):
		Kind.ROCK:
			var p: Vector2 = it["p"]
			_rock(g, rng, p, it["r"], it["h"], it["yaw"], false, it.get("smooth", false))
		Kind.GRAVEL:
			_gravel(g, rng, it)
		Kind.ROOT:
			_root(g, rng, it)
		Kind.STUMP:
			_stump(g, rng, it)
		Kind.BOULDER:
			_boulder(g, rng, it)


# ---------------------------------------------------------------- Workshop Delete (SceneryPick)

func pick(from: Vector3, dir: Vector3, reach: float, out: Array) -> void:
	var a := Vector2(from.x, from.z)
	var e := from + dir * reach
	var b := Vector2(e.x, e.z)
	for key: Vector2i in _keys:
		if SceneryPick.near_track((Vector2(key) + Vector2(0.5, 0.5)) * CHUNK, CHUNK * 0.5, a, b, 6.0):
			var c: Dictionary = _chunks[key]
			SceneryPick.collect(c["items"], c["valid"], from, dir, reach, terrain, _shape, self, out)


func item_geo(it: Dictionary) -> Geo:
	var g := Geo.new()
	g.collide = false
	_emit(g, it)
	return g


## [height, radius, name(, centre)] of a piece, for picking.
func _shape(it: Dictionary) -> Array:
	match int(it["k"]):
		Kind.ROCK:
			return [float(it["h"]), maxf(float(it["r"]), 0.15), "rock slab" if it.get("smooth", false) else "rock"]
		Kind.BOULDER:
			return [float(it["h"]), float(it["r"]), "boulder"]
		Kind.STUMP:
			return [float(it["h"]), maxf(float(it["r"]), 0.2), "stump"]
		Kind.GRAVEL:
			return [0.06, float(it["across"]) * 0.45, "gravel patch"]
		Kind.ROOT:
			var a: Vector2 = it["p"]
			var b: Vector2 = it["b"]
			return [0.12, maxf(a.distance_to(b) * 0.5, 0.2), "root", (a + b) * 0.5]
	return [0.2, 0.2, "rock"]


func _swap_mesh(mi: Variant, mesh: ArrayMesh, view: float, shadows: bool) -> MeshInstance3D:
	var node: MeshInstance3D = mi
	if node == null:
		node = MeshInstance3D.new()
		node.visibility_range_end = view
		node.visibility_range_end_margin = 10.0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	node.mesh = mesh
	return node


func _ground(p: Vector2) -> Vector3:
	return Vector3(p.x, terrain.get_height(p.x, p.y), p.y)


func _normal(p: Vector2) -> Vector3:
	var e := 0.5
	var dx := terrain.get_height(p.x + e, p.y) - terrain.get_height(p.x - e, p.y)
	var dz := terrain.get_height(p.x, p.y + e) - terrain.get_height(p.x, p.y - e)
	return Vector3(-dx, 2.0 * e, -dz).normalized()


## A faceted limestone slab: buried ring, waist, flattish top. `tiny` skips the buried part.
## `smooth`: a rideable slab that rises straight out of the ground (no lip at the rim).
func _rock(g: Geo, rng: RandomNumberGenerator, p: Vector2, r: float, h: float, yaw: float, tiny: bool,
		smooth := false) -> void:
	var o := _ground(p)
	var up := _normal(p).slerp(Vector3.UP, 0.3)
	var fwd := Vector3(cos(yaw), 0.0, sin(yaw))
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var b := Basis(fwd, up, fwd.cross(up))
	var sides := rng.randi_range(4, 5) if tiny else rng.randi_range(5, 8)
	var el := rng.randf_range(0.55, 1.0)
	var depth := maxf(0.12, h * 0.9 + r * 0.3)
	var tilt := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * h * 0.25
	var base := LIME.lerp(LIME_WARM, rng.randf()) * rng.randf_range(0.88, 1.06)
	if smooth:
		base = base.lerp(STAIN, rng.randf_range(0.25, 0.4)) * 0.92   # ridden-over slabs carry dirt
	base.a = 1.0
	var bot := PackedVector3Array()
	var mid := PackedVector3Array()
	var top := PackedVector3Array()
	var a0 := rng.randf() * TAU
	var top_y := 0.0
	for i in sides:
		var a := a0 + TAU * (i + rng.randf_range(-0.3, 0.3)) / sides
		var d := Vector2(cos(a), sin(a) * el)
		var rm := r * rng.randf_range(0.82, 1.08)
		bot.append(Vector3(d.x * rm * 0.9, -depth, d.y * rm * 0.9))
		var my := -0.01 if tiny else h * rng.randf_range(0.35, 0.6)
		if smooth:
			my = -0.03
		mid.append(Vector3(d.x * rm, my, d.y * rm))
		var rt := rm * (rng.randf_range(0.35, 0.55) if smooth else rng.randf_range(0.45, 0.72))
		var ty := maxf(h * rng.randf_range(0.82, 1.0) + d.x * tilt.x + d.y * tilt.y, my + 0.01)
		top.append(Vector3(d.x * rt, ty, d.y * rt))
		top_y += ty
	var apex := Vector3(rng.randf_range(-0.12, 0.12) * r, top_y / sides + h * 0.04, rng.randf_range(-0.12, 0.12) * r)
	var w := func(q: Vector3) -> Vector3: return o + b * q
	var col := func(q: Vector3, face_up: float) -> Color:
		var cc: Color = base * lerpf(0.78, 1.06, clampf(face_up, 0.0, 1.0))
		cc = cc.lerp(STAIN, 0.55 * (1.0 - smoothstep(-0.02, h * 0.45 + 0.02, q.y)))
		cc.a = 1.0
		return cc
	for i in sides:
		var j := (i + 1) % sides
		var out := b * Vector3(mid[i].x + mid[j].x, 0.0, mid[i].z + mid[j].z)
		if not tiny:
			_quad(g, w, col, bot[i], bot[j], mid[j], mid[i], out)
		_quad(g, w, col, mid[i], mid[j], top[j], top[i], out + up * h)
		var cu: Color = col.call(apex, 1.0)
		g.flat(w.call(top[i]), w.call(top[j]), w.call(apex), up, col.call(top[i], 0.95), col.call(top[j], 0.95), cu)


## A big weathered limestone boulder: a lumpy rounded dome (7 rings x 13-15 sides, smooth
## normals with a touch of faceting left in), darker in its crevices and stained earthy where it
## meets the ground. Reads as rock next to the Realistic style instead of a faceted gem.
func _boulder(g: Geo, rng: RandomNumberGenerator, it: Dictionary) -> void:
	var p: Vector2 = it["p"]
	var r: float = it["r"]
	var h: float = it["h"]
	var yaw: float = it["yaw"]
	var o := _ground(p)
	var up := (Vector3.UP + Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * 0.18).normalized()
	var fwd := Vector3(cos(yaw), 0.0, sin(yaw))
	fwd = (fwd - up * fwd.dot(up)).normalized()
	var b := Basis(fwd, up, fwd.cross(up))
	var sides := rng.randi_range(13, 15)
	var el := rng.randf_range(0.62, 1.0)
	var ys := [-0.3, 0.0, 0.25, 0.5, 0.7, 0.85, 0.95]
	var rads := [0.9, 1.0, 1.0, 0.93, 0.76, 0.52, 0.24]
	# a few big lumps around the rock and up it, plus fine grit, so no two boulders match
	var ph := [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
	var lumps := func(a: float, t: float) -> float:
		return 0.11 * sin(2.0 * a + ph[0] + t * 2.0) + 0.07 * sin(3.0 * a + ph[1] - t * 3.0) + 0.05 * sin(5.0 * a + ph[2])
	var grid: Array = []          # rings of local positions
	var a0 := rng.randf() * TAU
	for k in ys.size():
		var ring := PackedVector3Array()
		var t := float(k) / (ys.size() - 1)
		for i in sides:
			var a := a0 + TAU * (i + rng.randf_range(-0.12, 0.12)) / sides
			var rr: float = r * rads[k] * (1.0 + lumps.call(a, t) + rng.randf_range(-0.04, 0.04))
			var y: float = h * (ys[k] + rng.randf_range(-0.03, 0.03))
			ring.append(Vector3(cos(a) * rr, y, sin(a) * rr * el))
		grid.append(ring)
	var apex := Vector3(rng.randf_range(-0.12, 0.12) * r, h * rng.randf_range(0.98, 1.04), rng.randf_range(-0.12, 0.12) * r)
	# smooth normals: each vertex averages the faces around it
	var nk := ys.size()
	var nrm: Array = []           # flat: ring k, side i -> k * sides + i
	nrm.resize(nk * sides)
	nrm.fill(Vector3.ZERO)
	var apex_n := Vector3.ZERO
	var add_face := func(ka: int, ia: int, kb: int, ib: int, kc: int, ic: int) -> void:
		var pa: Vector3 = apex if ka < 0 else grid[ka][ia]
		var pb: Vector3 = apex if kb < 0 else grid[kb][ib]
		var pc: Vector3 = apex if kc < 0 else grid[kc][ic]
		var fn := (pb - pa).cross(pc - pa)
		var cen := (pa + pb + pc) / 3.0
		if fn.dot(Vector3(cen.x, cen.y - h * 0.3, cen.z)) < 0.0:
			fn = -fn
		for e: Array in [[ka, ia], [kb, ib], [kc, ic]]:
			if e[0] < 0:
				apex_n += fn
			else:
				nrm[int(e[0]) * sides + int(e[1])] += fn
	var tris: Array = []
	for k in nk - 1:
		for i in sides:
			var jn := (i + 1) % sides
			tris.append([k, i, k, jn, k + 1, jn])
			tris.append([k, i, k + 1, jn, k + 1, i])
	for i in sides:
		tris.append([nk - 1, i, nk - 1, (i + 1) % sides, -1, 0])
	for t3: Array in tris:
		add_face.call(t3[0], t3[1], t3[2], t3[3], t3[4], t3[5])
	var base := GREY * rng.randf_range(0.92, 1.05)
	var colour := func(q: Vector3, n: Vector3) -> Color:
		var wn := (b * n).normalized()
		var col: Color = base * lerpf(0.62, 1.06, clampf(wn.y * 0.5 + 0.5, 0.0, 1.0))
		# crevices: where the surface dips inward between lumps, it's darker
		var radial := Vector2(q.x, q.z).length()
		col *= lerpf(0.78, 1.0, smoothstep(r * 0.55, r * 0.95, radial) if q.y < h * 0.6 else 1.0)
		col = col.lerp(STAIN, 0.6 * (1.0 - smoothstep(-0.05, h * 0.28, q.y)))
		col.a = 1.0
		return col
	for t3: Array in tris:
		var pts: Array = []
		var ns: Array = []
		for e in 3:
			var kk: int = t3[e * 2]
			var ii: int = t3[e * 2 + 1]
			pts.append(apex if kk < 0 else grid[kk][ii])
			var vn: Vector3 = apex_n if kk < 0 else nrm[kk * sides + ii]
			ns.append(vn.normalized())
		# keep a hint of the facet so it still reads as stone, not clay
		var fn: Vector3 = ((pts[1] as Vector3) - pts[0]).cross((pts[2] as Vector3) - pts[0]).normalized()
		if fn.dot(ns[0] + ns[1] + ns[2]) < 0.0:
			fn = -fn
		var wn: Array = []
		for e in 3:
			wn.append((b * ((ns[e] as Vector3).lerp(fn, 0.25))).normalized())
		g.tri(o + b * pts[0], o + b * pts[1], o + b * pts[2], wn[0], wn[1], wn[2],
			colour.call(pts[0], ns[0]), colour.call(pts[1], ns[1]), colour.call(pts[2], ns[2]))


func _quad(g: Geo, w: Callable, col: Callable, a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
	var fn := (b - a).cross(d - a)
	if fn.dot(outward) < 0.0:
		fn = -fn
	var u := fn.normalized().y
	var wa: Vector3 = w.call(a)
	var wb: Vector3 = w.call(b)
	var wc: Vector3 = w.call(c)
	var wd: Vector3 = w.call(d)
	g.flat(wa, wb, wc, outward, col.call(a, u), col.call(b, u), col.call(c, u))
	g.flat(wa, wc, wd, outward, col.call(a, u), col.call(c, u), col.call(d, u))


func _gravel(g: Geo, rng: RandomNumberGenerator, it: Dictionary) -> void:
	var p: Vector2 = it["p"]
	var t: Vector2 = it["t"]
	var nrm := Vector2(-t.y, t.x)
	var along: float = it["along"]
	var across: float = it["across"]
	for i in int(it["count"]):
		# clumped towards the middle of the patch
		var u := (rng.randf() + rng.randf() - 1.0) * along * 0.5
		var v := (rng.randf() + rng.randf() - 1.0) * across * 0.5
		var r := rng.randf_range(0.03, 0.085)
		_rock(g, rng, p + t * u + nrm * v, r, r * rng.randf_range(0.4, 0.75), rng.randf() * TAU, true)


## A root: a tapering tube that rises out of the ground, lies across the tread and dives back in.
func _root(g: Geo, rng: RandomNumberGenerator, it: Dictionary) -> void:
	var a: Vector2 = it["p"]
	var bb: Vector2 = it["b"]
	var r0: float = it["r"]
	var dir := (bb - a).normalized()
	var side := Vector2(-dir.y, dir.x)
	var length := a.distance_to(bb)
	var n := maxi(4, ceili(length / 0.25))
	var phase := rng.randf() * TAU
	var wig: float = it["wig"]
	var dip_at := rng.randf_range(0.35, 0.7)
	var pts := PackedVector3Array()
	var rad := PackedFloat32Array()
	var worn := PackedFloat32Array()
	for i in n + 1:
		var t := float(i) / n
		var q := a + dir * length * t + side * sin(phase + t * length * 1.7) * wig * sin(PI * t)
		var r := lerpf(r0, r0 * 0.4, t)
		var y := -r * 0.25 + r * 0.6 * (1.0 - smoothstep(0.0, 0.12, t)) - r * 1.6 * smoothstep(0.82, 1.0, t)
		if it["dip"]:
			y -= r * 1.2 * (1.0 - smoothstep(0.0, 0.1, absf(t - dip_at)))
		pts.append(_ground(q) + Vector3(0.0, y, 0.0))
		rad.append(r)
		worn.append(smoothstep(0.5, 0.75, _orig_dirt(q)))
	_tube(g, pts, rad, worn, 6)


func _tube(g: Geo, pts: PackedVector3Array, rad: PackedFloat32Array, worn: PackedFloat32Array, sides: int) -> void:
	var rings: Array = []
	var norms: Array = []
	for i in pts.size():
		var t := (pts[mini(i + 1, pts.size() - 1)] - pts[maxi(i - 1, 0)]).normalized()
		var x := t.cross(Vector3.UP).normalized()
		var y := x.cross(t).normalized()
		var ring := PackedVector3Array()
		var nr := PackedVector3Array()
		for s in sides:
			var a := TAU * s / sides
			var d := x * cos(a) + y * sin(a) * 0.8
			ring.append(pts[i] + d * rad[i])
			nr.append(d.normalized())
		rings.append(ring)
		norms.append(nr)
	for i in pts.size() - 1:
		var r0: PackedVector3Array = rings[i]
		var r1: PackedVector3Array = rings[i + 1]
		var n0: PackedVector3Array = norms[i]
		var n1: PackedVector3Array = norms[i + 1]
		for s in sides:
			var k := (s + 1) % sides
			var c00 := _bark(n0[s], worn[i])
			var c01 := _bark(n0[k], worn[i])
			var c10 := _bark(n1[s], worn[i + 1])
			var c11 := _bark(n1[k], worn[i + 1])
			g.tri(r0[s], r0[k], r1[k], n0[s], n0[k], n1[k], c00, c01, c11)
			g.tri(r0[s], r1[k], r1[s], n0[s], n1[k], n1[s], c00, c11, c10)


static func _bark(n: Vector3, worn: float) -> Color:
	# tyres polish the top of a root where it crosses the tread
	return BARK.lerp(BARK_WORN, worn * smoothstep(0.3, 0.9, n.y))


func _stump(g: Geo, rng: RandomNumberGenerator, it: Dictionary) -> void:
	var p: Vector2 = it["p"]
	var r: float = it["r"]
	var h: float = it["h"]
	var o := _ground(p)
	var sides := 9
	var tilt := Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * r * 0.25
	var low := PackedVector3Array()
	var hi := PackedVector3Array()
	for i in sides:
		var a := TAU * i / sides
		var d := Vector3(cos(a), 0.0, sin(a))
		var rr := r * rng.randf_range(0.9, 1.08)
		low.append(o + d * rr * 1.15 + Vector3(0.0, -0.2, 0.0))
		hi.append(o + d * rr + Vector3(0.0, h + d.x * tilt.x + d.z * tilt.y, 0.0))
	var centre := o + Vector3(0.0, h, 0.0)
	var heart := WOOD.darkened(0.25)
	for i in sides:
		var j := (i + 1) % sides
		var out := (low[i] + low[j]) * 0.5 - o
		out.y = 0.0
		var cb := BARK * rng.randf_range(0.85, 1.1)
		cb.a = 1.0
		g.flat(low[i], low[j], hi[j], out, cb, cb, cb)
		g.flat(low[i], hi[j], hi[i], out, cb, cb, cb)
		g.flat(hi[i], hi[j], centre, Vector3.UP, WOOD, WOOD, heart)


# ---------------------------------------------------------------- queries

## Number of items currently shown (for tests / the overlay).
func visible_count() -> int:
	var n := 0
	for key: Vector2i in _keys:
		for b in (_chunks[key]["valid"] as PackedByteArray):
			n += b
	return n
