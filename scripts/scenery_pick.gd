class_name SceneryPick
## Deleting single pieces of a map's own scenery (trail rocks, roots, gravel, plants, trees) with
## the Workshop's Delete tool, and the red outline on whatever Delete points at.
##
## A deleted piece is remembered by id in terrain.editor_data["removed"]: "<group>@<x cm>,<z cm>",
## where it stands. editor_data is saved with the map, shared with it and synced by CoEdit, and
## Ctrl+Z restores it like any other edit. Each scenery system (TrailRocks, Undergrowth,
## TrailGround, MapScenery) keeps a Watch, leaves out what is listed and rebuilds as soon as
## the list changes. The Restore brush takes ids back out of the list.
##
## The systems are found through the "scenery_pick" group and offer:
##   pick(from: Vector3, dir: Vector3, reach: float, out: Array)   (shortlists pieces, see collect())
##   item_geo(item: Dictionary) -> TrailRocks.Geo                      (that piece alone, for the outline)

const KEY := "removed"
const GROUP := "scenery_pick"


static func item_id(group: String, p: Vector2) -> String:
	return "%s@%d,%d" % [group, roundi(p.x * 100.0), roundi(p.y * 100.0)]


## Where a removed piece stood (x, z), or Vector2.INF for an id it can't read.
static func id_point(id: String) -> Vector2:
	var at := id.rfind("@")
	if at < 0:
		return Vector2.INF
	var xz := id.substr(at + 1).split(",")
	if xz.size() != 2 or not xz[0].is_valid_int() or not xz[1].is_valid_int():
		return Vector2.INF
	return Vector2(xz[0].to_int(), xz[1].to_int()) / 100.0


## One scenery system's view of the removed list. changed() is true once after each change
## (and on the first call), with `ids` brought up to date.
class Watch:
	var ids := {}
	var _hash := 0
	var _first := true

	func changed(terrain: Terrain) -> bool:
		var list: Array = terrain.editor_data.get(KEY, [])
		var h := list.hash()
		if h == _hash and not _first:
			return false
		_first = false
		_hash = h
		ids.clear()
		for id: Variant in list:
			ids[str(id)] = true
		return true


## How an upright piece (a vertical capsule from `base`, `height` tall, `radius` wide) sits on
## the pointer ray: Vector2(how far the ray misses it, 0 when it passes through; distance along
## the ray to it).
static func ray_miss(from: Vector3, dir: Vector3, base: Vector3, height: float, radius: float) -> Vector2:
	var w0 := from - base
	var b := dir.y
	var denom := 1.0 - b * b
	var h := 0.0
	if denom > 1e-6:
		h = (w0.y - b * dir.dot(w0)) / denom
	h = clampf(h, 0.0, height)
	var t := maxf(0.0, (base + Vector3.UP * h - from).dot(dir))
	h = clampf((from + dir * t - base).y, 0.0, height)
	t = maxf(0.0, (base + Vector3.UP * h - from).dot(dir))
	var d := (from + dir * t).distance_to(base + Vector3.UP * h)
	return Vector2(maxf(0.0, d - radius), t)


## Rough picking shape of a Trees.pine (spruce: the crown starts lower), see collect(): wide
## enough to hold the whole crown, resolve() then tests the real triangles.
static func tree_shape(it: Dictionary, h: float, spruce: bool, name: String) -> Array:
	return [h, h * (0.26 if spruce else 0.35), name, it["p"],
			Vector2(h * (0.15 if spruce else 0.33), 0.1 + h * 0.025)]


## Whether a chunk centred at `c` (half size `half`) is near the ray's flat track from `a` to `b`.
static func near_track(c: Vector2, half: float, a: Vector2, b: Vector2, margin: float) -> bool:
	var ab := b - a
	var t := clampf((c - a).dot(ab) / maxf(ab.length_squared(), 1e-4), 0.0, 1.0)
	return c.distance_to(a + ab * t) < half * 1.42 + margin


## Is a better pick than b? Through the piece beats a near miss; then the nearer to the camera.
static func better(a: Dictionary, b: Dictionary) -> bool:
	if b.is_empty():
		return true
	var am := float(a.miss) <= 0.0
	var bm := float(b.miss) <= 0.0
	if am != bm:
		return am
	if am:
		return float(a.t) < float(b.t)
	return float(a.miss) < float(b.miss)


## Shortlists the pieces in `items` (a chunk's or section's list, with its `valid` flags) whose
## rough shape the pointer ray passes through or near, into `out`. `shape` gives [height,
## radius, name] for an item, plus its centre (x, z) when that isn't item.p, and for a tree
## Vector2(trunk height, trunk radius): a thin trunk with the crown (radius) above.
## reach: how far along the ray the ground is.
static func collect(items: Array, valid: PackedByteArray, from: Vector3, dir: Vector3, reach: float,
		terrain: Terrain, shape: Callable, src: Object, out: Array) -> void:
	for n in items.size():
		if n < valid.size() and valid[n] == 0:
			continue
		var it: Dictionary = items[n]
		var s: Array = shape.call(it)
		var p: Vector2 = s[3] if s.size() > 3 else it["p"]
		var base := Vector3(p.x, terrain.get_height(p.x, p.y), p.y)
		var r: Vector2
		if s.size() > 4:
			var trunk: Vector2 = s[4]
			var a := ray_miss(from, dir, base, trunk.x, trunk.y)
			var c := ray_miss(from, dir, base + Vector3.UP * trunk.x, float(s[0]) - trunk.x, s[1])
			r = a if a.x < c.x or (a.x == c.x and a.y < c.y) else c
		else:
			r = ray_miss(from, dir, base, s[0], s[1])
		# a little slack for the small pieces, more further away; never past the ground hit
		if r.y > reach + float(s[1]) or r.x > 0.12 + r.y * 0.006:
			continue
		out.append({"id": it["id"], "name": s[2], "miss": r.x, "t": r.y, "item": it, "src": src,
				"size": float(s[0]) + float(s[1])})


static var _tris := {}               # id -> the piece's triangles (PackedVector3Array), a few kept


## The shortlisted piece the ray actually lands on (its real triangles, nearest first), or failing
## that the nearest near miss (small pieces are easier to point at with a little slack).
## {} or {"id", "name", "miss", "t", "item", "src"}; miss is 0 for a real hit.
static func resolve(cands: Array, from: Vector3, dir: Vector3, reach: float) -> Dictionary:
	cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.t) < float(b.t))
	var hit := {}
	var near := {}
	for c: Dictionary in cands:
		if not hit.is_empty() and float(c.t) - float(c.size) > float(hit.t):
			break                    # everything further on starts behind what the ray already hit
		var tris := _triangles(c)
		var best_t := INF
		for i in range(0, tris.size() - 2, 3):
			var at: Variant = Geometry3D.ray_intersects_triangle(from, dir, tris[i], tris[i + 1], tris[i + 2])
			if at != null:
				best_t = minf(best_t, from.distance_to(at))
		if best_t <= reach and (hit.is_empty() or best_t < float(hit.t)):
			hit = c.duplicate()
			hit.t = best_t
			hit.miss = 0.0
		elif best_t == INF and (near.is_empty() or float(c.miss) + float(c.t) * 0.001 < float(near.miss) + float(near.t) * 0.001):
			near = c.duplicate()
			near.miss = float(c.miss) + 0.02      # never ties with a real hit
	return hit if not hit.is_empty() else near


static func _triangles(c: Dictionary) -> PackedVector3Array:
	var id: String = c.id
	if _tris.has(id):
		return _tris[id]
	if _tris.size() > 64:
		_tris.clear()
	var g: TrailRocks.Geo = c.src.item_geo(c.item)
	_tris[id] = g.v
	return g.v


# ---------------------------------------------------------------- outline

static var _mat: ShaderMaterial

const TINT_SHADER := """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled;
uniform vec4 colour : source_color = vec4(1.0, 0.29, 0.24, 1.0);

void vertex() {
	// the same surface, a hair towards the camera (scaling a view-space point moves it along its
	// own sight line, so it lands on the same pixel): no fighting with the piece underneath
	vec4 v = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = PROJECTION_MATRIX * vec4(v.xyz * 0.997, 1.0);
}

void fragment() {
	float rim = 1.0 - abs(dot(normalize(NORMAL), normalize(VIEW)));
	ALBEDO = colour.rgb;
	ALPHA = 0.16 + 0.45 * rim * rim;
}
"""

const OUTLINE_SHADER := """
shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
uniform vec4 colour : source_color = vec4(1.0, 0.29, 0.24, 1.0);
uniform float width = 3.0;      // pixels

void vertex() {
	// the back faces pushed out along their normals by a fixed number of pixels on screen
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 vn = mat3(MODELVIEW_MATRIX) * NORMAL;
	vec2 d = (PROJECTION_MATRIX * vec4(vn, 0.0)).xy;
	float l = length(d);
	if (l > 1e-5) {
		clip.xy += d / l * width * 2.0 / VIEWPORT_SIZE * clip.w;
	}
	POSITION = clip;
}

void fragment() {
	ALBEDO = colour.rgb;
}
"""


## A see-through red tint with a solid red outline (material_overlay or material_override).
static func highlight_material() -> ShaderMaterial:
	if _mat == null:
		var tint := Shader.new()
		tint.code = TINT_SHADER
		var line := Shader.new()
		line.code = OUTLINE_SHADER
		_mat = ShaderMaterial.new()
		_mat.shader = tint
		_mat.render_priority = 1
		var second := ShaderMaterial.new()
		second.shader = line
		_mat.next_pass = second
	return _mat


## The piece as one mesh for the outline: normals averaged where faces meet, so the pushed-out
## outline closes around sharp edges instead of splitting at them.
static func outline_mesh(g: TrailRocks.Geo) -> ArrayMesh:
	if g.v.is_empty():
		return null
	var sums := {}
	for i in g.v.size():
		var k := Vector3i((g.v[i] * 200.0).round())
		sums[k] = (sums.get(k, Vector3.ZERO) as Vector3) + g.n[i]
	var nrm := PackedVector3Array()
	nrm.resize(g.v.size())
	for i in g.v.size():
		var s: Vector3 = sums[Vector3i((g.v[i] * 200.0).round())]
		nrm[i] = s.normalized() if s.length() > 0.1 else g.n[i]
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = g.v
	arr[Mesh.ARRAY_NORMAL] = nrm
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
