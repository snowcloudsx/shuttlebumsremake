class_name RealGrass
extends Node3D
## Graphics style Real life: a field of real grass blades round the camera (the photo ground alone
## reads as flat felt from a rider's eye height). One MultiMesh of grass clumps on a grid that
## moves with the camera in whole cells, so every clump keeps its spot in the world; the GPU puts
## each one on the ground (height / dirt / colour textures baked from the terrain), keeps it off
## the dirt, sways it in the wind, and shortens and thins it toward the edge so it melts into the
## ground texture. Rebakes when the Workshop edits the ground.
##
## Hook-up: Graphics.apply (only in Real life, desktop, grassy maps).

const RADIUS := 40.0          # m: blades out to here (Low quality: NEAR_RADIUS)
const NEAR_RADIUS := 20.0
## rings: dense and detailed close to the camera, sparser and simpler further out, where a blade is
## a few pixels tall (cell size, inner and outer radius, blades per clump, segments per blade)
## (past 9 m a blade is a few pixels: one triangle, half the cost of the two-segment ones)
const RINGS := [[0.28, 0.0, 9.0, 9, 2], [0.45, 9.0, 20.0, 8, 1], [0.8, 20.0, RADIUS, 9, 1]]
## each ring is cut into square tiles of this many metres, so what's behind the camera is culled
const TILES := [4.5, 8.0, 13.5]
const HEIGHT := 0.3           # m: typical blade height
const COLOR_STEP := 2         # terrain vertices per colour texel

var terrain: Terrain
var radius := RADIUS
var _rings: Array[Node3D] = []
var _cells: Array[float] = []
var _mats: Array[ShaderMaterial] = []
var _serial := -1
var _poll := 0.0
var _seen := -1               # the edit serial last poll: rebake once the edits stop (the bake takes ~80 ms)


static func create(t: Terrain, r := RADIUS) -> RealGrass:
	var g := RealGrass.new()
	g.name = "RealGrass"
	g.terrain = t
	g.radius = r
	return g


func _ready() -> void:
	for r: Array in RINGS:
		if r[2] > radius + 0.1:
			break
		var cell: float = r[0]
		var mesh := _clump_mesh(int(r[3]), int(r[4]))
		var mat := ShaderMaterial.new()
		mat.shader = preload("res://scripts/real_grass.gdshader")
		mat.set_shader_parameter("radius", radius)
		mat.set_shader_parameter("inner", float(r[1]))
		mat.set_shader_parameter("outer", float(r[2]))
		mat.set_shader_parameter("cell", cell)
		mat.set_shader_parameter("spread", cell / 0.3)       # wider clumps where they're further apart
		mat.set_shader_parameter("height_scale", HEIGHT)
		mat.set_shader_parameter("half", Terrain.HALF)
		mat.set_shader_parameter("n", float(Terrain.N))
		var outer: float = r[2]
		var inner: float = r[1]
		var tile: float = TILES[_rings.size()]
		var side := int(ceil(outer * 2.0 / cell)) + 2
		var tiles := {}                       # Vector2i -> Array of cell offsets
		for j in side:
			for i in side:
				var o := Vector2((i - side / 2) * cell, (j - side / 2) * cell)
				if o.length() <= outer + cell and o.length() >= inner - cell:
					var key := Vector2i(floori(o.x / tile), floori(o.y / tile))
					if not tiles.has(key):
						tiles[key] = []
					tiles[key].append(o)
		var ring := Node3D.new()
		ring.top_level = true
		add_child(ring)
		for key: Vector2i in tiles:
			var cells: Array = tiles[key]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_custom_data = true
			mm.mesh = mesh
			mm.instance_count = cells.size()
			for k in cells.size():
				mm.set_instance_transform(k, Transform3D.IDENTITY)
				mm.set_instance_custom_data(k, Color(cells[k].x, cells[k].y, 0.0, 0.0))
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED   # not baked into SDFGI (it moves with you)
			# the blades are put on the ground in the shader: the box spans any height they could be at
			var pad := 1.0 + cell
			# (the ring sits at the camera's height; ground within 40 m is well inside -60..+40 m of it)
			mi.custom_aabb = AABB(Vector3(key.x * tile - pad, -60.0, key.y * tile - pad), Vector3(tile + pad * 2.0, 100.0, tile + pad * 2.0))
			ring.add_child(mi)
		_rings.append(ring)
		_cells.append(cell)
		_mats.append(mat)
	_bake()


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam:
		var p := cam.global_position
		# whole cells only: the clumps stay put in the world as the grid follows you
		for k in _rings.size():
			_rings[k].global_position = Vector3(snappedf(p.x, _cells[k]), p.y, snappedf(p.z, _cells[k]))
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.5
		if terrain and terrain.edit_serial != _serial:
			if terrain.edit_serial == _seen:
				_bake()
			_seen = terrain.edit_serial


## Height + dirt (1 m, float) and the ground's grass colour (2 m) as textures for the shader.
func _bake() -> void:
	if terrain == null or terrain.heights.size() != Terrain.N * Terrain.N:
		return
	_serial = terrain.edit_serial
	var n := Terrain.N
	var data := PackedFloat32Array()
	data.resize(n * n * 2)
	for idx in n * n:
		data[idx * 2] = terrain.heights[idx]
		data[idx * 2 + 1] = terrain.dirt[idx] if idx < terrain.dirt.size() else 0.0
	var field := Image.create_from_data(n, n, false, Image.FORMAT_RGF, data.to_byte_array())
	var field_tex := ImageTexture.create_from_image(field)
	var cn := (n - 1) / COLOR_STEP + 1
	var col := Image.create(cn, cn, false, Image.FORMAT_RGB8)
	for j in cn:
		for i in cn:
			var gi := mini(i * COLOR_STEP, n - 1)
			var gj := mini(j * COLOR_STEP, n - 1)
			col.set_pixel(i, j, terrain._vertex_color(gj * n + gi, terrain._normal_at(gi, gj)))
	var tint_tex := ImageTexture.create_from_image(col)
	for m in _mats:
		m.set_shader_parameter("field", field_tex)
		m.set_shader_parameter("tint", tint_tex)


## One clump, about one unit tall (the shader sizes it): 12 blades from a small crown, each a tapering two-segment strip (UV.y 0 root .. 1
## tip, COLOR.r a random per blade). The shader turns, sizes and bends each clump.
static func _clump_mesh(blades: int, segs: int) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for b in blades:
		var a := rng.randf() * TAU
		var out := Vector3(cos(a), 0.0, sin(a))
		var side := Vector3(-out.z, 0.0, out.x)
		var root := out * rng.randf_range(0.0, 0.3) + side * rng.randf_range(-0.15, 0.15)
		var h := rng.randf_range(0.6, 1.25)
		var lean := rng.randf_range(0.1, 0.45)
		var w := rng.randf_range(0.022, 0.038) * (1.0 if segs == 2 else 1.8)   # far blades: one wider triangle
		var r := rng.randf()
		var pts := [root, root + Vector3.UP * h * 0.55 + out * h * lean * 0.3, root + Vector3.UP * h * (1.0 - lean * 0.3) + out * h * lean]
		var ws := [w, w * 0.7, 0.0]
		var vs := [0.0, 0.55, 1.0]
		var nrm := (Vector3.UP * 2.0 + out).normalized()
		if segs == 1:
			for v: Array in [[root - side * w, 0.0], [pts[2], 1.0], [root + side * w, 0.0]]:
				st.set_color(Color(r, 0.0, 0.0))
				st.set_normal(nrm)
				st.set_uv(Vector2(0.0, float(v[1])))
				st.add_vertex(v[0])
			continue
		for s in 2:
			var a0: Vector3 = pts[s] - side * float(ws[s])
			var a1: Vector3 = pts[s] + side * float(ws[s])
			var b0: Vector3 = pts[s + 1] - side * float(ws[s + 1])
			var b1: Vector3 = pts[s + 1] + side * float(ws[s + 1])
			var tri := [[a0, vs[s]], [b0, vs[s + 1]], [a1, vs[s]], [a1, vs[s]], [b0, vs[s + 1]], [b1, vs[s + 1]]]
			if s == 1:
				tri = [[a0, vs[s]], [b0, vs[s + 1]], [a1, vs[s]]]       # the tip: one triangle
			for v: Array in tri:
				st.set_color(Color(r, 0.0, 0.0))
				st.set_normal(nrm)
				st.set_uv(Vector2(0.0, float(v[1])))
				st.add_vertex(v[0])
	st.index()                    # shared corners: about half the vertices to transform
	return st.commit()
