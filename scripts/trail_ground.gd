class_name TrailGround
extends Node3D
## Dirt-jump park look for the loop trail's jump sections (day2video3 0-15 s): pale beige packed
## dirt on the line, darker loam around it, scrub bushes and small pines between the lines.
##
## The sand is an overlay mesh on the terrain's own 1 m grid (same triangle diagonal), drawn
## with a small pull towards the camera so it never z-fights the ground or sinks under a coarser
## terrain LOD in the distance. It follows the live heightfield: Workshop edits re-mesh it.
## Bushes and pines are hidden where their ground is edited (back on undo), like TrailRocks.
## Pine trunks collide (layer 1); foliage and bushes do not.
##
## Hook-up (main.gd, after the terrain is generated):  add_child(TrailGround.create(terrain))
## pine() and bush() are static so other scatterers (Undergrowth) can reuse them.

const SEED := 4243
const BEFORE := 16.0          # metres of sand before a jump's start ...
const AFTER := 32.0           # ... and after it
const FADE := 6.0             # sand fades in / out over this many metres at the ends
const LOAM_OUT := 3.5         # loam band reaches this far past the tread edge
const POLL := 0.5
const TOL := 0.03
const SAND_RANGE := 170.0
const PLANT_RANGE := 220.0
const WEB_SCALE := 0.65

const SAND := Color(0.80, 0.76, 0.67)
const SAND_DARK := Color(0.70, 0.65, 0.56)
const LOAM := Color(0.45, 0.36, 0.27)
const NEEDLES := Color(0.15, 0.27, 0.12)
const NEEDLES_LIGHT := Color(0.24, 0.38, 0.15)
const TRUNK := Color(0.33, 0.23, 0.16)
const SCRUB := Color(0.36, 0.41, 0.17)
const SCRUB_DRY := Color(0.52, 0.50, 0.28)

const OVERLAY_SHADER := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, world_vertex_coords;

void vertex() {
	// pull towards the camera: no z-fighting, and no sinking under coarser terrain LODs
	vec3 to_cam = CAMERA_POSITION_WORLD - VERTEX;
	float d = length(to_cam);
	VERTEX += to_cam / max(d, 0.001) * (0.03 + d * 0.004);
}

void fragment() {
	vec3 c = COLOR.rgb;   // sRGB vertex colours, like the terrain's
	ALBEDO = mix(pow((c + 0.055) / 1.055, vec3(2.4)), c / 12.92, lessThan(c, vec3(0.04045)));
	ALPHA = COLOR.a;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
"""

var terrain: Terrain
var _web := OS.has_feature("web")
var _sections: Array = []      # Dictionary: idx, cols, hs, mesh (sand), plants: Array, valid, nodes...
var _sand_mat: ShaderMaterial
var _plant_mat: Material
var _poll_i := 0
var _poll_t := 0.0
var _seen_serial := -1
var _pass_left := 0
var _watch := SceneryPick.Watch.new()         # plants deleted in the Workshop


static func create(t: Terrain) -> TrailGround:
	var g := TrailGround.new()
	g.name = "TrailGround"
	g.terrain = t
	g.build()
	return g


func build() -> void:
	var t0 := Time.get_ticks_msec()
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group(SceneryPick.GROUP)
	_watch.changed(terrain)
	var sh := Shader.new()
	sh.code = OVERLAY_SHADER
	_sand_mat = ShaderMaterial.new()
	_sand_mat.shader = sh
	_plant_mat = Trees.material()          # vertex colours + wind sway
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var pts: PackedVector2Array = terrain._trail
	var m := pts.size()
	if m < 2:
		return
	var tang := PackedVector2Array()
	tang.resize(m)
	for k in m:
		tang[k] = (pts[mini(k + 1, m - 1)] - pts[maxi(k - 1, 0)]).normalized()
	for jd: Array in terrain._jumps:
		var s0 := float(jd[0]) - BEFORE
		var s1 := float(jd[0]) + AFTER
		var sec := _make_section(pts, tang, s0, s1)
		_scatter_plants(sec, pts, tang, s0, s1, rng)
		_sections.append(sec)
		_build_sand(sec)
		_build_plants(sec)
	print("trail ground: %d jump sections, %d ms" % [_sections.size(), Time.get_ticks_msec() - t0])


# ---------------------------------------------------------------- sand overlay

func _make_section(pts: PackedVector2Array, tang: PackedVector2Array, s0: float, s1: float) -> Dictionary:
	var half := terrain.trail_w * 0.5
	var reach := half + LOAM_OUT
	var gather := reach + 1.5      # past the fade, so edge triangles are whole
	var rad := ceili(gather) + 1
	var k0 := clampi(int(s0 / Terrain.DS), 0, pts.size() - 1)
	var k1 := clampi(int(s1 / Terrain.DS), 0, pts.size() - 1)
	# nearest line sample for every grid vertex near the section
	var best := {}      # vertex index -> Vector3(dist2, lat, s)
	for k in range(k0, k1 + 1):
		var p := pts[k]
		var nrm := Vector2(-tang[k].y, tang[k].x)
		var ci := roundi(p.x + Terrain.HALF)
		var cj := roundi(p.y + Terrain.HALF)
		for dj in range(-rad, rad + 1):
			var j := cj + dj
			if j < 0 or j >= Terrain.N:
				continue
			for di in range(-rad, rad + 1):
				var i := ci + di
				if i < 0 or i >= Terrain.N:
					continue
				var dx := float(i) - Terrain.HALF - p.x
				var dz := float(j) - Terrain.HALF - p.y
				var d2 := dx * dx + dz * dz
				if d2 > gather * gather:
					continue
				var idx := j * Terrain.N + i
				var cur: Variant = best.get(idx)
				if cur == null or d2 < (cur as Vector3).x:
					best[idx] = Vector3(d2, dx * nrm.x + dz * nrm.y, k * Terrain.DS)
	var idx_arr := PackedInt32Array()
	var cols := PackedColorArray()
	var hs := PackedFloat32Array()
	var noise := FastNoiseLite.new()
	noise.seed = SEED
	noise.frequency = 0.35
	for idx: int in best:
		var b: Vector3 = best[idx]
		var al := absf(b.y)
		var u := minf(b.z - s0, s1 - b.z)
		var ends := smoothstep(0.0, FADE, u)
		var x := float(idx % Terrain.N) - Terrain.HALF
		var z := float(idx / Terrain.N) - Terrain.HALF
		var nv := noise.get_noise_2d(x, z) * 0.5 + 0.5
		var sand := SAND.lerp(SAND_DARK, nv * 0.8)
		# packed sand on the line, loam around it, fading into the grass
		var c := sand.lerp(LOAM, smoothstep(half - 0.8, half + 1.4, al) * 0.85)
		c.a = ends * (1.0 - smoothstep(half + 0.6, reach, al))
		idx_arr.append(idx)
		cols.append(c)
		hs.append(terrain.heights[idx])
	return {"idx": idx_arr, "cols": cols, "hs": hs, "plants": [], "valid": PackedByteArray()}


func _build_sand(sec: Dictionary) -> void:
	var idx_arr: PackedInt32Array = sec["idx"]
	var cols: PackedColorArray = sec["cols"]
	var local := {}
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	verts.resize(idx_arr.size())
	norms.resize(idx_arr.size())
	var hs: PackedFloat32Array = sec["hs"]
	for n in idx_arr.size():
		var idx := idx_arr[n]
		local[idx] = n
		var i := idx % Terrain.N
		var j := idx / Terrain.N
		verts[n] = Vector3(float(i) - Terrain.HALF, terrain.heights[idx], float(j) - Terrain.HALF)
		norms[n] = terrain._normal_at(i, j)
		hs[n] = terrain.heights[idx]
	# same quad split as Terrain._grid_indices: (i,j) (i+1,j) (i,j+1) / (i+1,j) (i+1,j+1) (i,j+1)
	var tri := PackedInt32Array()
	for n in idx_arr.size():
		var idx := idx_arr[n]
		if idx % Terrain.N == Terrain.N - 1:
			continue
		var a: Variant = local.get(idx + 1)
		var b: Variant = local.get(idx + Terrain.N)
		var c: Variant = local.get(idx + Terrain.N + 1)
		if a == null or b == null or c == null:
			continue
		if cols[n].a + cols[a].a + cols[b].a + cols[c].a < 0.01:
			continue
		tri.append_array(PackedInt32Array([n, a, b, a, c, b]))
	var node: MeshInstance3D = sec.get("sand_node")
	if node == null:
		node = MeshInstance3D.new()
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = SAND_RANGE * (WEB_SCALE if _web else 1.0)
		node.visibility_range_end_margin = 10.0
		add_child(node)
		sec["sand_node"] = node
	if tri.is_empty():
		node.mesh = null
		return
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = tri
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	am.surface_set_material(0, _sand_mat)
	node.mesh = am


## Pines as [Vector3(x, z, crown radius)] for CanopyLight (dappled shade under the trees).
func tree_points() -> Array:
	var out: Array = []
	for sec: Dictionary in _sections:
		for it: Dictionary in sec["plants"]:
			if it["kind"] != "bush" and not _watch.ids.has(it["id"]):
				var p: Vector2 = it["p"]
				out.append(Vector3(p.x, p.y, float(it["h"]) * 0.55))
	return out


# ---------------------------------------------------------------- scrub and pines

func _scatter_plants(sec: Dictionary, pts: PackedVector2Array, tang: PackedVector2Array, s0: float, s1: float,
		rng: RandomNumberGenerator) -> void:
	if terrain.style in [Terrain.Style.RIDGELANDS, Terrain.Style.BADLANDS]:
		return                   # open grass ridges / bare clay: no pines or scrub
	var half := terrain.trail_w * 0.5
	var plants: Array = sec["plants"]
	for side: float in [-1.0, 1.0]:
		# small pines, set back from the line
		var s := s0 + rng.randf_range(0.0, 6.0)
		while s < s1:
			var lat := side * rng.randf_range(half + 4.0, half + 14.0)
			# mostly pines and spruce, now and then a broadleaf
			var pick := rng.randf()
			var kind := "pine" if pick < 0.55 else "spruce" if pick < 0.8 else "leaf"
			_add_plant(plants, pts, tang, s, lat, {"kind": kind, "h": rng.randf_range(3.5, 7.5) if kind != "leaf"
				else rng.randf_range(4.0, 6.5), "seed": rng.randi()})
			s += rng.randf_range(5.0, 11.0)
		# scrub between the lines and along the loam
		s = s0 + rng.randf_range(0.0, 2.0)
		while s < s1:
			var lat := side * rng.randf_range(half + 1.8, half + 9.0)
			_add_plant(plants, pts, tang, s, lat, {"kind": "bush", "size": rng.randf_range(0.5, 1.1), "seed": rng.randi()})
			s += rng.randf_range(1.6, 4.0)


func _add_plant(plants: Array, pts: PackedVector2Array, tang: PackedVector2Array, s: float, lat: float,
		data: Dictionary) -> void:
	var k := clampi(int(s / Terrain.DS), 0, pts.size() - 1)
	var p := pts[k] + Vector2(-tang[k].y, tang[k].x) * lat
	var i := clampi(roundi(p.x + Terrain.HALF), 0, Terrain.N - 1)
	var j := clampi(roundi(p.y + Terrain.HALF), 0, Terrain.N - 1)
	var idx := j * Terrain.N + i
	# keep off any trail (this one further along, the ridge, the roller lane)
	var dirt: PackedFloat32Array = terrain._original_dirt if terrain._original_dirt.size() == terrain.dirt.size() \
			else terrain.dirt
	if dirt[idx] > 0.05:
		return
	data["p"] = p
	data["idx"] = idx
	data["id"] = SceneryPick.item_id("tg-" + str(data["kind"]), p)
	var orig: PackedFloat32Array = terrain._original_heights
	data["h0"] = orig[idx] if orig.size() == terrain.heights.size() else terrain.heights[idx]
	plants.append(data)


func _build_plants(sec: Dictionary) -> void:
	var plants: Array = sec["plants"]
	var valid := PackedByteArray()
	valid.resize(plants.size())
	var foliage := TrailRocks.Geo.new()
	foliage.collide = false
	var trunks := TrailRocks.Geo.new()
	for n in plants.size():
		var it: Dictionary = plants[n]
		var ok := _ok(it)
		valid[n] = 1 if ok else 0
		if ok:
			_emit(trunks, foliage, it)
	sec["valid"] = valid
	var node: MeshInstance3D = sec.get("plant_node")
	if node == null:
		node = MeshInstance3D.new()
		node.visibility_range_end = PLANT_RANGE * (WEB_SCALE if _web else 1.0)
		node.visibility_range_end_margin = 12.0
		add_child(node)
		sec["plant_node"] = node
		var tn := MeshInstance3D.new()
		tn.visibility_range_end = node.visibility_range_end
		tn.visibility_range_end_margin = 12.0
		add_child(tn)
		sec["trunk_node"] = tn
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		body.set_meta("surface", "wood")
		var cs := CollisionShape3D.new()
		body.add_child(cs)
		add_child(body)
		sec["shape"] = cs
	node.mesh = foliage.mesh(_plant_mat)
	(sec["trunk_node"] as MeshInstance3D).mesh = trunks.mesh(_plant_mat)
	var cs: CollisionShape3D = sec["shape"]
	if trunks.faces.is_empty():
		cs.shape = null
		cs.disabled = true
	else:
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(trunks.faces)
		cs.shape = shape
		cs.disabled = false


## Shown: not deleted, and its ground not edited.
func _ok(it: Dictionary) -> bool:
	return absf(terrain.heights[int(it["idx"])] - float(it["h0"])) <= TOL and not _watch.ids.has(it["id"])


func _emit(trunks: TrailRocks.Geo, foliage: TrailRocks.Geo, it: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = it["seed"]
	var p: Vector2 = it["p"]
	var base := Vector3(p.x, terrain.get_height(p.x, p.y), p.y)
	if it["kind"] == "pine" or it["kind"] == "spruce":
		Trees.pine(trunks, foliage, rng, base, it["h"], Trees.Kind.SPRUCE if it["kind"] == "spruce" else Trees.Kind.PINE)
	elif it["kind"] == "leaf":
		Trees.broadleaf(trunks, foliage, rng, base, it["h"])
	else:
		bush(foliage, rng, base, it["size"])


# ---------------------------------------------------------------- Workshop Delete (SceneryPick)

func pick(from: Vector3, dir: Vector3, reach: float, out: Array) -> void:
	for sec: Dictionary in _sections:
		SceneryPick.collect(sec["plants"], sec["valid"], from, dir, reach, terrain, _shape, self, out)


func item_geo(it: Dictionary) -> TrailRocks.Geo:
	var g := TrailRocks.Geo.new()
	g.collide = false
	_emit(g, g, it)
	return g


func _shape(it: Dictionary) -> Array:
	match it["kind"]:
		"pine", "spruce":
			return SceneryPick.tree_shape(it, float(it["h"]), it["kind"] == "spruce", it["kind"])
		"leaf":
			var h: float = it["h"]
			return [h, h * 0.3, "tree", it["p"], Vector2(h * 0.35, 0.1 + h * 0.025)]
	return [float(it["size"]) * 0.8, float(it["size"]) * 0.55, "bush"]


## A pine (Trees.pine; kept for the physics park and other callers).
static func pine(trunks: TrailRocks.Geo, foliage: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3,
		height: float) -> void:
	Trees.pine(trunks, foliage, rng, base, height)


## A scrub bush: a few squashed, faceted clumps of olive leaves.
static func bush(foliage: TrailRocks.Geo, rng: RandomNumberGenerator, base: Vector3, size: float) -> void:
	var col := SCRUB.lerp(SCRUB_DRY, rng.randf() * 0.7)
	for n in rng.randi_range(3, 5):
		var off := Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)) * size * 0.45
		var r := size * rng.randf_range(0.35, 0.6)
		var h := size * rng.randf_range(0.45, 0.85)
		_blob(foliage, rng, base + off + Vector3.DOWN * 0.05, r, h, col * rng.randf_range(0.85, 1.1))


static func _prism(g: TrailRocks.Geo, a: Vector3, b: Vector3, ra: float, rb: float, sides: int, ca: Color,
		cb: Color) -> void:
	var axis := (b - a).normalized()
	var x := axis.cross(Vector3.FORWARD if absf(axis.z) < 0.9 else Vector3.RIGHT).normalized()
	var y := axis.cross(x)
	for s in sides:
		var a0 := TAU * s / sides
		var a1 := TAU * (s + 1) / sides
		var d0 := x * cos(a0) + y * sin(a0)
		var d1 := x * cos(a1) + y * sin(a1)
		var out := d0 + d1
		g.flat(a + d0 * ra, a + d1 * ra, b + d1 * rb, out, ca, ca, cb)
		g.flat(a + d0 * ra, b + d1 * rb, b + d0 * rb, out, ca, cb, cb)


static func _cone(g: TrailRocks.Geo, rng: RandomNumberGenerator, c: Vector3, tip: Vector3, r: float, sides: int,
		low: Color, high: Color) -> void:
	var ring := PackedVector3Array()
	var a0 := rng.randf() * TAU
	for s in sides:
		var a := a0 + TAU * (s + rng.randf_range(-0.2, 0.2)) / sides
		var rr := r * rng.randf_range(0.8, 1.1)
		# drooping branch tips
		ring.append(c + Vector3(cos(a) * rr, -r * 0.18 * rng.randf_range(0.6, 1.2), sin(a) * rr))
	for s in sides:
		var p0 := ring[s]
		var p1 := ring[(s + 1) % sides]
		var out := (p0 + p1) * 0.5 - c
		out.y = r * 0.6
		g.flat(p0, p1, tip, out, low, low, high)
		# underside, so the cone reads from below and keeps its silhouette
		g.flat(p0, c + Vector3.UP * r * 0.12, p1, Vector3.DOWN, low.darkened(0.35), low.darkened(0.35), low.darkened(0.35))


static func _blob(g: TrailRocks.Geo, rng: RandomNumberGenerator, o: Vector3, r: float, h: float, col: Color) -> void:
	var sides := 6
	var mid := PackedVector3Array()
	var top := PackedVector3Array()
	var a0 := rng.randf() * TAU
	for s in sides:
		var a := a0 + TAU * (s + rng.randf_range(-0.25, 0.25)) / sides
		var rr := r * rng.randf_range(0.8, 1.15)
		mid.append(o + Vector3(cos(a) * rr, h * rng.randf_range(0.25, 0.45), sin(a) * rr))
		top.append(o + Vector3(cos(a) * rr * 0.6, h * rng.randf_range(0.7, 0.9), sin(a) * rr * 0.6))
	var apex := o + Vector3(0.0, h, 0.0)
	var dark := col.darkened(0.3)
	dark.a = 0.0                   # sway weight (Trees wind shader): base still, top moves a little
	col.a = 0.35
	for s in sides:
		var k := (s + 1) % sides
		var out := (mid[s] + mid[k]) * 0.5 - o
		out.y = 0.0
		g.flat(o + (mid[s] - o) * 0.7 - Vector3(0, h * 0.3, 0), o + (mid[k] - o) * 0.7 - Vector3(0, h * 0.3, 0),
				mid[k], out, dark, dark, col)
		g.flat(o + (mid[s] - o) * 0.7 - Vector3(0, h * 0.3, 0), mid[k], mid[s], out, dark, col, col)
		g.flat(mid[s], mid[k], top[k], out + Vector3.UP * h, col, col, col.lightened(0.08))
		g.flat(mid[s], top[k], top[s], out + Vector3.UP * h, col, col.lightened(0.08), col.lightened(0.08))
		g.flat(top[s], top[k], apex, Vector3.UP, col.lightened(0.08), col.lightened(0.08), col.lightened(0.12))


# ---------------------------------------------------------------- edits

func _process(delta: float) -> void:
	if _sections.is_empty():
		return
	if _watch.changed(terrain):          # a plant deleted or brought back: show it at once
		for sec: Dictionary in _sections:
			if _stale(sec):
				_build_plants(sec)
	# riding never moves the ground: only re-check (one full pass) after an edit / load
	if terrain.edit_serial != _seen_serial:
		_seen_serial = terrain.edit_serial
		_pass_left = _sections.size()
	if _pass_left <= 0:
		_poll_t = 0.0
		return
	var interval := POLL / _sections.size()
	_poll_t = minf(_poll_t + delta, POLL)
	while _poll_t >= interval and _pass_left > 0:
		_poll_t -= interval
		_pass_left -= 1
		var sec: Dictionary = _sections[_poll_i % _sections.size()]
		_poll_i += 1
		# sand: re-mesh when any of its vertices moved
		var idx_arr: PackedInt32Array = sec["idx"]
		var hs: PackedFloat32Array = sec["hs"]
		for n in idx_arr.size():
			if absf(terrain.heights[idx_arr[n]] - hs[n]) > 0.005:
				_build_sand(sec)
				break
		# plants: rebuild when one's ground changed state
		if _stale(sec):
			_build_plants(sec)


func _stale(sec: Dictionary) -> bool:
	var plants: Array = sec["plants"]
	var valid: PackedByteArray = sec["valid"]
	for n in plants.size():
		if (1 if _ok(plants[n]) else 0) != valid[n]:
			return true
	return false
