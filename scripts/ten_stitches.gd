class_name TenStitches
extends Node3D
## Ten Stitches: the built-in double-black trail, on its own steep side of the Forest world's mountain (a project on
## the Forest world, template "stitches", opened from the main menu's MAPS like Virgin Ridges). Nobody's Forest map
## is touched by it.
##
## The whole trail is one file, assets/maps/ten_stitches.bin, made by tools/ten_stitches/make.sh:
##  - the ground at 1 m (template_ground), and 25 cm heights for every cell near the trail. Terrain adds those to the
##    fine ground it already draws and collides for built jumps (sync_fine), so tyres, ruts, dust, plants and
##    get_height() all know them, and a Workshop brush wears them off like a jump's (editor_data "worn")
##  - the rocks, slabs, roots and logs, as finished meshes in 16 m squares. What you see is what you hit: each
##    square's collision is made from the same triangles
##  - the trees that stand right beside the line (MapScenery plants them with its own), signs, the start gate and the
##    finish, start flags and checkpoints for every section

const FILE := "res://assets/maps/ten_stitches.bin"
const TITLE := "Ten Stitches"
const TRAIL_ID := "stitches"

const CHUNK := 16.0
const NEAR := 110.0          # metres the rocks and wood are drawn to
const NEAR_SMALL := 32.0     # thrown gravel

static var _data: Dictionary = {}

var terrain: Terrain
var _mat: StandardMaterial3D
var _wood: StandardMaterial3D


static func data() -> Dictionary:
	if _data.is_empty() and FileAccess.file_exists(FILE):
		var f := FileAccess.open_compressed(FILE, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
		if f:
			var v: Variant = f.get_var()
			if v is Dictionary and (v as Dictionary).get("version", 0) == 1:
				_data = v
	return _data


static func available() -> bool:
	return FileAccess.file_exists(FILE)


static func water() -> float:
	return float(data().get("water", 0.0))


## [heights, dirt] of the untouched map, or [] without the file.
static func ground() -> Array:
	var d := data()
	if d.is_empty():
		return []
	return [(d["heights"] as PackedFloat32Array).duplicate(), (d["dirt"] as PackedFloat32Array).duplicate()]


## The mountain past the map's edge: the Forest world's hills on a bigger slope.
static func far_height(t: Terrain, x: float, z: float) -> float:
	var d := data()
	x += float(d.get("slide", 0.0))                # (tools/ten_stitches/route.py: the same hills, a little further west)
	var down := (x + z * 0.35 + 280.0) / 600.0
	var u := clampf(down, 0.0, 1.0)
	var soft := smoothstep(0.0, 1.0, u)
	var slope := 1.0 - lerpf(soft, u, float(d.get("even", 0.0))) - minf(maxf(down - 1.0, 0.0) * 0.4, 0.16)
	return t._forest_shore(t._forest_raw(x, z) - 50.0 * (1.0 - soft) + float(d.get("steep", 222.0)) * slope)


## The 25 cm shape of the trail: cell -> its 25 heights over the plain 1 m triangles.
static func fine() -> Dictionary:
	var out := {}
	var d := data()
	if d.is_empty():
		return out
	var cells: PackedInt32Array = d["cells"]
	var delta: PackedFloat32Array = d["delta"]
	for k in cells.size():
		out[cells[k]] = delta.slice(k * 25, k * 25 + 25)
	return out


static var _dirt_at := {}


## Where cell c's own 25 dirt values start in data()["fdirt"], or -1.
static func dirt_index(c: int) -> int:
	if _dirt_at.is_empty() and not data().is_empty():
		var cells: PackedInt32Array = data()["cells"]
		for k in cells.size():
			_dirt_at[cells[k]] = k * 25
	return _dirt_at.get(c, -1)


## What a fresh Ten Stitches map starts with: the top, a start flag for every section, the timed trail.
static func fill(d: Dictionary) -> void:
	var src := data()
	if src.is_empty():
		return
	if not d.has("home"):
		d["home"] = (src["home"] as Dictionary).duplicate(true)
	if not d.has("spawns"):
		d["spawns"] = (src["spawns"] as Array).duplicate(true)
	# (always the file's own: nothing in the Workshop changes this one)
	var trails: Dictionary = (d.get(TrailRecords.KEY, {}) as Dictionary).duplicate()
	trails[TRAIL_ID] = (src["trail"] as Dictionary).duplicate(true)
	d[TrailRecords.KEY] = trails


# ---------------------------------------------------------------- the rocks, wood and signs in the world

static func create(t: Terrain) -> TenStitches:
	var n := TenStitches.new()
	n.name = "TenStitches"
	n.terrain = t
	n._build()
	return n


func _build() -> void:
	var src := data()
	if src.is_empty():
		return
	var t0 := Time.get_ticks_msec()
	_mat = _material(0.9)
	_wood = _material(0.85)
	var grip := PhysicsMaterial.new()
	grip.friction = 0.8
	var bodies := {}
	for m: Array in src["mesh"]:
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = m[4]
		arr[Mesh.ARRAY_NORMAL] = m[5]
		arr[Mesh.ARRAY_COLOR] = m[6]
		arr[Mesh.ARRAY_INDEX] = m[7]
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], m[8])
		mesh.surface_set_material(0, _wood if m[2] == 1 else _mat)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.visibility_range_end = NEAR if m[3] == 1 else NEAR_SMALL
		if m[3] == 0:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		if m[3] == 0:
			continue
		var kind := "wood" if m[2] == 1 else "rock"
		if not bodies.has(kind):
			var b := StaticBody3D.new()
			b.set_meta("surface", kind)
			b.physics_material_override = grip
			add_child(b)
			bodies[kind] = b
		var v: PackedVector3Array = m[4]
		var ix: PackedInt32Array = m[7]
		var faces := PackedVector3Array()
		faces.resize(ix.size())
		for k in ix.size():
			faces[k] = v[ix[k]]
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		(bodies[kind] as StaticBody3D).add_child(cs)
	add_child(TenStitchesSigns.create(terrain, _wood))
	print("ten stitches: %d meshes, %d ms" % [(src["mesh"] as Array).size(), Time.get_ticks_msec() - t0])


func _material(rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	Graphics.style_material(m)
	WeatherGround.register(m)
	return m
