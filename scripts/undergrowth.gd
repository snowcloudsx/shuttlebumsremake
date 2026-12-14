class_name Undergrowth
extends Node3D
## Forest undergrowth beside the trails (day2video2 6.9 s): ferns and low bushes the camera and
## the rider pass straight through (no collision). Fixed seed; merged per 32 m chunk; short view
## range (it is small); hidden where the Workshop edits the ground, back on undo.
## The loop trail's jump sections are left to TrailGround (scrub and pines there).
##
## Hook-up (main.gd, after the terrain is generated):  add_child(Undergrowth.create(terrain))

const SEED := 9151
const CHUNK := 32.0
const STEP := 0.85            # metres along a line between plants (per side)
const STEP_WEB := 1.5
const NEAR := 1.3             # first plants this far past the tread edge ...
const FAR := 11.0             # ... out to this far
const RANGE := 75.0
const WEB_SCALE := 0.65
const POLL := 0.5
const TOL := 0.03

const FROND := Color(0.20, 0.40, 0.11)
const FROND_TIP := Color(0.42, 0.55, 0.18)
const FROND_DRY := Color(0.50, 0.46, 0.22)

var terrain: Terrain
var _web := OS.has_feature("web")
var _chunks := {}             # Vector2i -> {items, valid, node}
var _keys: Array = []
var _mat: StandardMaterial3D
var _poll_i := 0
var _poll_t := 0.0
var _seen_serial := -1
var _pass_left := 0
var _watch := SceneryPick.Watch.new()         # plants deleted in the Workshop


static func create(t: Terrain) -> Undergrowth:
	var u := Undergrowth.new()
	u.name = "Undergrowth"
	u.terrain = t
	u.build()
	return u


func build() -> void:
	var t0 := Time.get_ticks_msec()
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(SceneryPick.GROUP)
	_watch.changed(terrain)
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.roughness = 0.95
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED     # thin fronds are seen from both sides
	# thin leaves let light through: with the sun behind them they glow instead of going black
	_mat.backlight_enabled = true
	_mat.backlight = Color(0.32, 0.36, 0.12)
	WeatherGround.register(_mat)
	if terrain.style == Terrain.Style.BADLANDS:
		return                   # bare clay: MapScenery puts the odd juniper out there instead
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	# loop trail, minus the jump sections (TrailGround plants those)
	var pts: PackedVector2Array = terrain._trail
	var skip: Array = []
	for jd: Array in terrain._jumps:
		skip.append(Vector2(float(jd[0]) - TrailGround.BEFORE, float(jd[0]) + TrailGround.AFTER))
	_scatter(pts, terrain.trail_w * 0.5, skip, rng)
	# the ridge descent (Green Hills only)
	if terrain._has_ridge:
		var ridge := PackedVector2Array()
		var s := 0.0
		while s <= 182.0:
			ridge.append(Vector2(Terrain.RIDGE_START.x, Terrain.RIDGE_START.y - s))
			s += Terrain.DS
		_scatter(ridge, 5.0, [], rng)
	_keys = _chunks.keys()
	var n := 0
	for key: Vector2i in _keys:
		_build_chunk(key)
		n += (_chunks[key]["items"] as Array).size()
	print("undergrowth: %d plants in %d chunks, %d ms" % [n, _keys.size(), Time.get_ticks_msec() - t0])


func _scatter(pts: PackedVector2Array, half: float, skip: Array, rng: RandomNumberGenerator) -> void:
	var m := pts.size()
	if m < 2:
		return
	var length := (m - 1) * Terrain.DS
	var dirt: PackedFloat32Array = terrain._original_dirt if terrain._original_dirt.size() == terrain.dirt.size() \
			else terrain.dirt
	var orig: PackedFloat32Array = terrain._original_heights if terrain._original_heights.size() == \
			terrain.heights.size() else terrain.heights
	var step := STEP_WEB if _web else STEP
	for side: float in [-1.0, 1.0]:
		var s := rng.randf() * step
		while s < length:
			s += step * rng.randf_range(0.6, 1.4)
			var skipped := false
			for r: Vector2 in skip:
				if s > r.x and s < r.y:
					skipped = true
					break
			if skipped:
				continue
			var k := clampi(int(s / Terrain.DS), 0, m - 1)
			var t := (pts[mini(k + 1, m - 1)] - pts[maxi(k - 1, 0)]).normalized()
			# denser close to the trail edge, thinning out into the forest
			var u := rng.randf()
			var lat := side * (half + NEAR + (FAR - NEAR) * u * u)
			var p := pts[k] + Vector2(-t.y, t.x) * lat + t * rng.randf_range(-0.5, 0.5)
			var i := clampi(roundi(p.x + Terrain.HALF), 0, Terrain.N - 1)
			var j := clampi(roundi(p.y + Terrain.HALF), 0, Terrain.N - 1)
			var idx := j * Terrain.N + i
			if dirt[idx] > 0.05:
				continue                       # keep off any trail
			var item := {"p": p, "idx": idx, "h0": orig[idx], "seed": rng.randi(),
					"fern": rng.randf() < 0.78, "size": rng.randf_range(0.55, 1.15)}
			item["id"] = SceneryPick.item_id("plant", p)
			var key := Vector2i(floori(p.x / CHUNK), floori(p.y / CHUNK))
			if not _chunks.has(key):
				_chunks[key] = {"items": [], "valid": PackedByteArray()}
			(_chunks[key]["items"] as Array).append(item)


func _build_chunk(key: Vector2i) -> void:
	var c: Dictionary = _chunks[key]
	var items: Array = c["items"]
	var valid := PackedByteArray()
	valid.resize(items.size())
	var g := TrailRocks.Geo.new()
	g.collide = false
	for n in items.size():
		var it: Dictionary = items[n]
		var ok := _ok(it)
		valid[n] = 1 if ok else 0
		if ok:
			_emit(g, it)
	c["valid"] = valid
	var node: MeshInstance3D = c.get("node")
	if node == null:
		node = MeshInstance3D.new()
		node.visibility_range_end = RANGE * (WEB_SCALE if _web else 1.0)
		node.visibility_range_end_margin = 8.0
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		c["node"] = node
	node.mesh = g.mesh(_mat)


## A clump of tall grass: 10-16 thin blades leaning out from one spot, dark at the root.
## Shown: not deleted, and its ground not edited.
func _ok(it: Dictionary) -> bool:
	return absf(terrain.heights[int(it["idx"])] - float(it["h0"])) <= TOL and not _watch.ids.has(it["id"])


func _emit(g: TrailRocks.Geo, it: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = it["seed"]
	var p: Vector2 = it["p"]
	var base := Vector3(p.x, terrain.get_height(p.x, p.y), p.y)
	if terrain.style == Terrain.Style.RIDGELANDS:
		tuft(g, rng, base, float(it["size"]) * 0.9)     # open grass ridges: tall grass clumps
	elif it["fern"]:
		fern(g, rng, base, it["size"])
	else:
		TrailGround.bush(g, rng, base, float(it["size"]) * 0.8)


# ---------------------------------------------------------------- Workshop Delete (SceneryPick)

func pick(from: Vector3, dir: Vector3, reach: float, out: Array) -> void:
	var a := Vector2(from.x, from.z)
	var e := from + dir * reach
	var b := Vector2(e.x, e.z)
	for key: Vector2i in _keys:
		if SceneryPick.near_track((Vector2(key) + Vector2(0.5, 0.5)) * CHUNK, CHUNK * 0.5, a, b, 4.0):
			var c: Dictionary = _chunks[key]
			SceneryPick.collect(c["items"], c["valid"], from, dir, reach, terrain, _shape, self, out)


func item_geo(it: Dictionary) -> TrailRocks.Geo:
	var g := TrailRocks.Geo.new()
	g.collide = false
	_emit(g, it)
	return g


func _shape(it: Dictionary) -> Array:
	var size: float = it["size"]
	if terrain.style == Terrain.Style.RIDGELANDS:
		return [size * 0.9, size * 0.4, "grass clump"]
	return [size * 0.8, size * 0.5, "fern" if it["fern"] else "bush"]


## A grass clump: many thin blades from one crown, each bending out under its own weight, dark
## and green at the base, paler toward the tip, the odd dead straw-coloured one among them.
static func tuft(g: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3, size: float) -> void:
	var dry := rng.randf() * rng.randf()
	var tint := Color(0.33, 0.45, 0.15).lerp(Color(0.58, 0.55, 0.30), dry)
	var straw := Color(0.66, 0.60, 0.40)
	for b in rng.randi_range(34, 48):
		var a := rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-out.z, 0.0, out.x) * size * rng.randf_range(0.007, 0.014)
		var root := base + out * rng.randf_range(0.0, 0.12) * size - Vector3.UP * 0.05
		var h := size * rng.randf_range(0.4, 0.95)
		var lean := rng.randf_range(0.12, 0.55)
		# two segments: straight-ish up, then arching out (taller blades bend more)
		var mid := root + Vector3.UP * h * 0.55 + out * h * lean * 0.25
		var tip := root + Vector3.UP * h * (1.0 - lean * 0.35) + out * h * lean
		var nrm := (Vector3.UP + out * 0.6).normalized()
		var dead := rng.randf() < 0.12
		var c_tip := (straw if dead else tint.lightened(rng.randf_range(0.05, 0.2)).lerp(straw, 0.2))
		var c_mid := (straw.darkened(0.15) if dead else tint)
		var c_root := tint.darkened(0.45)
		c_tip.a = 1.0
		c_mid.a = 1.0
		c_root.a = 1.0
		g.tri(root - side, mid - side * 0.7, root + side, nrm, nrm, nrm, c_root, c_mid, c_root)
		g.tri(root + side, mid - side * 0.7, mid + side * 0.7, nrm, nrm, nrm, c_root, c_mid, c_mid)
		g.tri(mid - side * 0.7, tip, mid + side * 0.7, nrm, nrm, nrm, c_mid, c_tip, c_mid)


## A fern: 6-9 arching fronds from one crown, each a tapering strip that rises then droops.
static func fern(g: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3, size: float) -> void:
	var fronds := rng.randi_range(6, 9)
	var a0 := rng.randf() * TAU
	var tint := FROND.lerp(FROND_DRY, rng.randf() * rng.randf() * 0.7)
	for f in fronds:
		var a := a0 + TAU * (f + rng.randf_range(-0.3, 0.3)) / fronds
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-out.z, 0.0, out.x)
		var length := size * rng.randf_range(0.75, 1.1)
		var rise := rng.randf_range(0.55, 0.9)
		var segs := 4
		var prev_l := base
		var prev_r := base
		for sgm in segs:
			var t := float(sgm + 1) / segs
			# arc: up and out, then the tip droops back down
			var along := out * length * t
			var up := Vector3.UP * length * (rise * sin(t * PI * 0.75) - 0.25 * t * t)
			var centre := base + along + up
			var w := length * 0.16 * sin(PI * minf(t * 1.1, 1.0)) * (1.0 - 0.6 * t)
			var l := centre + side * w
			var r := centre - side * w
			var c0 := tint.lerp(FROND_TIP, (t - 1.0 / segs) * 0.8)
			var c1 := tint.lerp(FROND_TIP, t * 0.8)
			c0.a = 1.0
			c1.a = 1.0
			var nrm := (Vector3.UP - out * 0.3).normalized()
			g.tri(prev_l, l, r, nrm, nrm, nrm, c0, c1, c1)
			if sgm > 0:
				g.tri(prev_l, r, prev_r, nrm, nrm, nrm, c0, c1, c0)
			prev_l = l
			prev_r = r


func _process(delta: float) -> void:
	if _keys.is_empty():
		return
	if _watch.changed(terrain):          # a plant deleted or brought back: show it at once
		for key: Vector2i in _keys:
			if _stale(_chunks[key]):
				_build_chunk(key)
	# riding never moves the ground: only re-check (one full pass) after an edit / load
	if terrain.edit_serial != _seen_serial:
		_seen_serial = terrain.edit_serial
		_pass_left = _keys.size()
	if _pass_left <= 0:
		_poll_t = 0.0
		return
	var interval := POLL / _keys.size()
	_poll_t = minf(_poll_t + delta, POLL)
	while _poll_t >= interval and _pass_left > 0:
		_poll_t -= interval
		_pass_left -= 1
		var key: Vector2i = _keys[_poll_i % _keys.size()]
		_poll_i += 1
		if _stale(_chunks[key]):
			_build_chunk(key)


func _stale(c: Dictionary) -> bool:
	var items: Array = c["items"]
	var valid: PackedByteArray = c["valid"]
	for n in items.size():
		if (1 if _ok(items[n]) else 0) != valid[n]:
			return true
	return false
