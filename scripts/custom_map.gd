class_name CustomMap
extends Node3D
## Custom maps (user request): maps you have from elsewhere, converted by
## tools/convert_mashbox_map.py into user://maps/<name>/ (map.glb + map.json + terrain files),
## loaded here at runtime. Main menu > CUSTOM MAPS. Nothing of them is in the repo or the builds.
##
## map.json (all transforms are Godot Transform3D as 12 floats: basis x, y, z columns, origin):
##   instances  [[mesh, xf...]]          glTF mesh index -> node "m<i>" in map.glb
##   meshcols   [[mesh, xf...]]          collision meshes, node "c<i>"
##   boxes      [xf...]                  a unit box under xf (scale = size)
##   capsules   [[radius, height, axis, xf...]]
##   walls      [xf...]                  border walls: unit boxes, invisible
##   spawn      xf or null; terrain {res, size, pos, height, layers, splats} or null
##   bounds     [[lo], [hi]]
##
## The map sits far from the trail world (ORIGIN), lifted so its lowest point is at y = 0
## (main.gd's fall reset below y = -120 still works).

signal loaded
signal spawn_found              # the start is settled (it's found with physics rays, a frame or two after build)

const DIR := "user://maps/"
const ORIGIN := Vector3(0.0, 0.0, 5000.0)
const CHUNK := 64.0             # metres: instances / collision grouped per cell so far ones cull

var folder := ""
var title := ""
var bike: Node3D
var _data: Dictionary
var _meshes := {}               # glTF mesh index -> Mesh
var _offset := Vector3.ZERO     # map space -> world
var _spawn := Transform3D()
var _hint: Label
var _active := false
var spawn_ready := false


## Maps that come with the game: [folder (res:// path), title, blurb]. Photo scans turned into maps by
## tools/convert_scan_map.py (credits in credits.gd / CREDITS.md).
const BUILT_IN := [
	["res://assets/maps/danfeng", "Danfeng Mountain", "A real trail, photo-scanned in Taiwan"],
]


## BUILT_IN as this build has them: not on the web (each is tens of MB: the web build leaves them out).
static func built_in() -> Array:
	return [] if OS.has_feature("web") else BUILT_IN


## [[folder, title]] of the maps that come with the game, then the converted ones in user://maps/.
static func list() -> Array:
	var out := []
	for b: Array in built_in():
		out.append([b[0], b[1]])
	var d := DirAccess.open(DIR)
	if d == null:
		return out
	for f in d.get_directories():
		var p := DIR + f + "/map.json"
		if not FileAccess.file_exists(p):
			continue
		var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
		if j is Dictionary:
			out.append([f, str((j as Dictionary).get("title", f))])
	var mine := out.slice(built_in().size())
	mine.sort_custom(func(a: Array, b: Array) -> bool: return str(a[1]) < str(b[1]))
	return out.slice(0, built_in().size()) + mine


static func maps_folder() -> String:
	return ProjectSettings.globalize_path(DIR)


func build(name_: String) -> bool:
	var t0 := Time.get_ticks_msec()
	folder = name_
	name = "CustomMap"
	var base := (folder.trim_suffix("/") + "/") if folder.begins_with("res://") else DIR + folder + "/"
	var j: Variant = JSON.parse_string(FileAccess.get_file_as_string(base + "map.json"))
	if not (j is Dictionary):
		push_warning("custom map %s: no map.json" % folder)
		return false
	_data = j
	title = str(_data.get("title", folder))
	var lo: Array = _data["bounds"][0]
	_offset = ORIGIN + Vector3(0, -float(lo[1]), 0)
	position = _offset
	if not _load_glb(base + "map.glb"):
		return false
	_instances()
	var body := StaticBody3D.new()
	body.name = "Colliders"
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	_mesh_colliders(body)
	_boxes(body, _data.get("boxes", []), false)
	_boxes(body, _data.get("walls", []), true)
	_capsules(body)
	if _data.get("terrain") is Dictionary:
		_terrain(base, _data["terrain"], body)
	_find_spawn()
	_build_hint()
	print("custom map %s: %d instances, %d ms" % [title, (_data["instances"] as Array).size(), Time.get_ticks_msec() - t0])
	return true


## World transform to start from.
func start_xf() -> Transform3D:
	return _spawn


func rider_here() -> bool:
	return _active


# ------------------------------------------------------------------ glb

func _load_glb(path: String) -> bool:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(path, state)
	if err != OK:
		push_warning("custom map %s: can't read map.glb (%d)" % [folder, err])
		return false
	var root := doc.generate_scene(state)
	if root == null:
		return false
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		var nm := String(mi.name)
		if nm.length() > 1 and (nm[0] == "m" or nm[0] == "c") and nm.substr(1).is_valid_int():
			_meshes[nm] = mi.mesh
			if nm[0] == "m":
				_fix_materials(mi.mesh)
	root.free()
	return true


## The converter marks world-tiled materials "TRIPLANAR<metres>|name": tile them in world space.
func _fix_materials(mesh: Mesh) -> void:
	for i in mesh.get_surface_count():
		var m := mesh.surface_get_material(i) as BaseMaterial3D
		if m == null or not m.resource_name.begins_with("TRIPLANAR"):
			continue
		var tile := maxf(m.resource_name.substr(9).get_slice("|", 0).to_float(), 0.05)
		m.uv1_triplanar = true
		m.uv1_world_triplanar = true
		m.uv1_scale = Vector3.ONE / tile
		m.uv1_offset = Vector3.ZERO
		m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC


func _xf(a: Array, from: int) -> Transform3D:
	return Transform3D(Vector3(a[from], a[from + 1], a[from + 2]), Vector3(a[from + 3], a[from + 4], a[from + 5]),
		Vector3(a[from + 6], a[from + 7], a[from + 8]), Vector3(a[from + 9], a[from + 10], a[from + 11]))


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / CHUNK), floori(p.z / CHUNK))


## Models: one MultiMesh per (mesh, 64 m cell) when it's used a lot, else plain instances.
func _instances() -> void:
	var groups := {}
	for inst: Array in _data["instances"]:
		var key := "m%d" % int(inst[0])
		if not _meshes.has(key):
			continue
		var xf := _xf(inst, 1)
		var g := [key, _cell(xf.origin)]
		if not groups.has(g):
			groups[g] = []
		(groups[g] as Array).append(xf)
	for g: Array in groups:
		var list: Array = groups[g]
		var mesh: Mesh = _meshes[g[0]]
		if list.size() < 4:
			for xf: Transform3D in list:
				var mi := MeshInstance3D.new()
				mi.mesh = mesh
				mi.transform = xf
				add_child(mi)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = list.size()
		for i in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		add_child(mmi)


## Mesh colliders: every face moved into map space and baked into one trimesh per 64 m cell
## (non-uniformly scaled instances are fine that way).
func _mesh_colliders(body: StaticBody3D) -> void:
	var faces_of := {}
	var chunks := {}
	for c: Array in _data.get("meshcols", []):
		var key := "c%d" % int(c[0])
		if not _meshes.has(key):
			continue
		if not faces_of.has(key):
			faces_of[key] = (_meshes[key] as Mesh).get_faces()
		var xf := _xf(c, 1)
		if (faces_of[key] as PackedVector3Array).size() > 30000:
			_trimesh(body, xf * (faces_of[key] as PackedVector3Array))    # already a tile (converter)
			continue
		var cell := _cell(xf.origin)
		if not chunks.has(cell):
			chunks[cell] = PackedVector3Array()
		chunks[cell] = (chunks[cell] as PackedVector3Array) + (xf * (faces_of[key] as PackedVector3Array))
	for cell: Vector2i in chunks:
		_trimesh(body, chunks[cell])


## Shapes go on a run of StaticBodies, at most SHAPES_PER_BODY each: Jolt can't build one
## compound out of hundreds of trimeshes ("Compound hierarchy is too deep") and then the whole
## body silently stops colliding.
const SHAPES_PER_BODY := 48
var _shape_body: StaticBody3D
var _shape_count := 0


func _add_shape(first: StaticBody3D, cs: CollisionShape3D) -> void:
	if _shape_body == null:
		_shape_body = first
	if _shape_count >= SHAPES_PER_BODY:
		_shape_body = StaticBody3D.new()
		_shape_body.name = "Colliders"
		_shape_body.collision_layer = first.collision_layer
		_shape_body.collision_mask = 0
		first.get_parent().add_child(_shape_body, true)
		_shape_count = 0
	_shape_body.add_child(cs)
	_shape_count += 1


func _trimesh(body: StaticBody3D, faces: PackedVector3Array) -> void:
	if faces.is_empty():
		return
	var cs := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	cs.shape = shape
	_add_shape(body, cs)


## Unit boxes under a (scaled) transform -> a box of that size, unscaled transform.
func _boxes(body: StaticBody3D, list: Array, _walls: bool) -> void:
	for b: Array in list:
		var xf := _xf(b, 0)
		var size := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length())
		if size.x < 1e-4 or size.y < 1e-4 or size.z < 1e-4:
			continue
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		cs.shape = bs
		cs.transform = Transform3D(xf.basis.orthonormalized(), xf.origin)
		_add_shape(body, cs)


func _capsules(body: StaticBody3D) -> void:
	for c: Array in _data.get("capsules", []):
		var xf := _xf(c, 3)
		var sc := Vector3(xf.basis.x.length(), xf.basis.y.length(), xf.basis.z.length())
		var axis := int(c[2])
		var along: float = [sc.x, sc.y, sc.z][axis]
		var across: float = maxf([sc.y, sc.x, sc.x][axis], [sc.z, sc.z, sc.y][axis])
		var r := float(c[0]) * across
		var h := maxf(float(c[1]) * along, r * 2.0)
		var cs := CollisionShape3D.new()
		var sh := CapsuleShape3D.new()
		sh.radius = maxf(r, 0.01)
		sh.height = h
		cs.shape = sh
		var b := xf.basis.orthonormalized()
		if axis == 0:
			b = b * Basis(Vector3.BACK, PI * 0.5)
		elif axis == 2:
			b = b * Basis(Vector3.RIGHT, PI * 0.5)
		cs.transform = Transform3D(b, xf.origin)
		_add_shape(body, cs)


# ------------------------------------------------------------------ terrain

const TERRAIN_SHADER := """
shader_type spatial;
render_mode cull_back;
uniform sampler2D splat0 : hint_default_black, filter_linear;
uniform sampler2D splat1 : hint_default_black, filter_linear;
uniform sampler2D layer0 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer1 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer2 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer3 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer4 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer5 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer6 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D layer7 : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tile_a = vec4(10.0);
uniform vec4 tile_b = vec4(10.0);
uniform int layers = 1;
varying vec2 world_xz;
void vertex() {
	world_xz = VERTEX.xz;
}
void fragment() {
	vec4 a = texture(splat0, UV);
	vec4 b = texture(splat1, UV);
	vec2 p = vec2(world_xz.x, -world_xz.y);     // Unity's +z is our -z
	vec3 c = texture(layer0, p / tile_a.x).rgb * a.r;
	if (layers > 1) c += texture(layer1, p / tile_a.y).rgb * a.g;
	if (layers > 2) c += texture(layer2, p / tile_a.z).rgb * a.b;
	if (layers > 3) c += texture(layer3, p / tile_a.w).rgb * a.a;
	if (layers > 4) c += texture(layer4, p / tile_b.x).rgb * b.r;
	if (layers > 5) c += texture(layer5, p / tile_b.y).rgb * b.g;
	if (layers > 6) c += texture(layer6, p / tile_b.z).rgb * b.b;
	if (layers > 7) c += texture(layer7, p / tile_b.w).rgb * b.a;
	float w = dot(a, vec4(1.0)) + (layers > 4 ? dot(b, vec4(1.0)) : 0.0);
	ALBEDO = c / max(w, 0.001);
	ROUGHNESS = 0.92;
}
"""


## Unity terrain: heights (rows = Unity z, cols = x) -> a grid mesh in 64-quad chunks, a trimesh
## per chunk, and the splat shader for its painted layers.
func _terrain(base: String, t: Dictionary, body: StaticBody3D) -> void:
	var res := int(t["res"])
	var size: Array = t["size"]
	var pos: Array = t["pos"]
	var raw := FileAccess.get_file_as_bytes(base + str(t["height"]))
	if raw.size() < res * res * 4:
		return
	var h := raw.to_float32_array()
	var dx := float(size[0]) / (res - 1)
	var dz := float(size[2]) / (res - 1)
	var ox := float(pos[0])
	var oy := float(pos[1])
	var oz := float(pos[2])          # Unity z of row 0; Godot z = -(oz + r dz)
	var stock := bool(t.get("stock", false))
	var mat := ShaderMaterial.new()
	if stock:
		mat = _stock_material()
	var sh := Shader.new()
	sh.code = TERRAIN_SHADER
	if not stock:
		mat.shader = sh
	var splats: Array = t["splats"]
	for i in mini(splats.size(), 2):
		var img := Image.load_from_file(base + str(splats[i]))
		if img:
			mat.set_shader_parameter("splat%d" % i, ImageTexture.create_from_image(img))
	var layers: Array = t["layers"]
	var tiles := [10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0, 10.0]
	for i in mini(layers.size(), 8):
		var L: Dictionary = layers[i]
		tiles[i] = maxf(float((L["tile"] as Array)[0]), 0.1)
		if L.get("tex") != null:
			var img := Image.load_from_file(base + str(L["tex"]))
			if img:
				img.generate_mipmaps()
				mat.set_shader_parameter("layer%d" % i, ImageTexture.create_from_image(img))
	mat.set_shader_parameter("tile_a", Vector4(tiles[0], tiles[1], tiles[2], tiles[3]))
	mat.set_shader_parameter("tile_b", Vector4(tiles[4], tiles[5], tiles[6], tiles[7]))
	mat.set_shader_parameter("layers", mini(layers.size(), 8))
	var step := 64
	var r0 := 0
	while r0 < res - 1:
		var c0 := 0
		while c0 < res - 1:
			var r1 := mini(r0 + step, res - 1)
			var c1 := mini(c0 + step, res - 1)
			var verts := PackedVector3Array()
			var norms := PackedVector3Array()
			var uvs := PackedVector2Array()
			var cols := PackedColorArray()
			var idx := PackedInt32Array()
			var w := c1 - c0 + 1
			for r in range(r0, r1 + 1):
				for c in range(c0, c1 + 1):
					var y := oy + h[r * res + c]
					verts.append(Vector3(ox + c * dx, y, -(oz + r * dz)))
					var hl := h[r * res + maxi(c - 1, 0)]
					var hr := h[r * res + mini(c + 1, res - 1)]
					var hd := h[maxi(r - 1, 0) * res + c]
					var hu := h[mini(r + 1, res - 1) * res + c]
					norms.append(Vector3((hl - hr) / (2.0 * dx), 1.0, -(hd - hu) / (2.0 * dz)).normalized())
					if stock:
						# the trail world's ground: grass colour per vertex, UV = (dirt, colour noise)
						var wx := ox + c * dx
						var wz := -(oz + r * dz)
						var n := _noise.get_noise_2d(wx, wz)
						var steep := 1.0 - norms[norms.size() - 1].y
						cols.append(Terrain.GRASS.lerp(Terrain.GRASS_DARK, clampf(0.5 + n, 0.0, 1.0)))
						uvs.append(Vector2(clampf(steep * 1.6 - 0.2 + n * 0.25, 0.0, 0.42), 0.5 + 0.5 * _noise.get_noise_2d(wx * 3.1, wz * 3.1)))
					else:
						uvs.append(Vector2(float(c) / (res - 1), 1.0 - float(r) / (res - 1)))
			for r in range(r1 - r0):
				for c in range(c1 - c0):
					var i0 := r * w + c
					# rows run toward -z in Godot: (i0, i0+1, i0+w) is clockwise from above
					idx.append_array([i0, i0 + w, i0 + 1, i0 + 1, i0 + w, i0 + w + 1])
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = verts
			arr[Mesh.ARRAY_NORMAL] = norms
			arr[Mesh.ARRAY_TEX_UV] = uvs
			if stock:
				arr[Mesh.ARRAY_COLOR] = cols
			arr[Mesh.ARRAY_INDEX] = idx
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			am.surface_set_material(0, mat)
			var mi := MeshInstance3D.new()
			mi.mesh = am
			add_child(mi)
			_trimesh(body, am.get_faces())
			c0 = c1
		r0 = mini(r0 + step, res - 1)


## Built-in scan maps fill the air round the scan with hills (tools/convert_scan_map.py): drawn
## like the trail world's own ground (Terrain._mat), Green Hills colours.
var _noise: FastNoiseLite


func _stock_material() -> ShaderMaterial:
	_noise = FastNoiseLite.new()
	_noise.frequency = 0.03
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/terrain_ground.gdshader")
	Graphics.style_material(mat)
	mat.set_shader_parameter("noise_table", Graphics.noise_table())
	mat.set_shader_parameter("dirt_color", Terrain.DIRT)
	mat.set_shader_parameter("dirt_dark", Terrain.DIRT_DARK)
	mat.set_shader_parameter("loam_color", Terrain.LOAM)
	mat.set_shader_parameter("ground_kind", 0)
	Graphics.style_material(mat)
	return mat


# ------------------------------------------------------------------ start, hint

func _find_spawn() -> void:
	var sp: Variant = _data.get("spawn")
	if sp is Array and (sp as Array).size() >= 12:
		var xf := _xf(sp, 0)
		var f := -xf.basis.z
		f.y = 0.0
		var yaw := atan2(-f.x, -f.z) if f.length() > 0.01 else 0.0
		_spawn = Transform3D(Basis(Vector3.UP, yaw), _offset + xf.origin + Vector3(0, 0.3, 0))
		_then_ready(_settle_spawn)
		return
	# no spawn marker: the middle of what you can ride on (the median collider, not the bounds:
	# a far backdrop stretches those), on the lowest floor with headroom (under a roof, not on it)
	var xs: Array[float] = []
	var zs: Array[float] = []
	for c: Array in _data.get("meshcols", []) + _data.get("boxes", []).map(func(b: Array) -> Array: return [0] + b):
		xs.append(float(c[10]))
		zs.append(float(c[12]))
	var hi: Array = _data["bounds"][1]
	var mid := Vector3.ZERO
	if not xs.is_empty():
		xs.sort()
		zs.sort()
		mid = Vector3(xs[xs.size() / 2], 0, zs[zs.size() / 2])
	mid.y = float(hi[1]) + 5.0
	_spawn = Transform3D(Basis(), _offset + mid)
	_then_ready(_drop_spawn)


func _then_ready(search: Callable) -> void:
	await get_tree().physics_frame
	await search.call()
	spawn_ready = true
	spawn_found.emit()


## The start, once it's settled (await this rather than start_xf() right after build()).
func wait_spawn() -> Transform3D:
	if not spawn_ready:
		await spawn_found
	return _spawn


## Spawn markers can sit a little under the ground (MashBox drops you onto it): stand on the
## first surface within a few metres above the marker, or under it.
func _settle_spawn() -> void:
	await get_tree().physics_frame
	var from := _spawn.origin + Vector3.UP * 4.0
	var q := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 60.0)
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit:
		_spawn.origin = (hit["position"] as Vector3) + Vector3(0, 0.3, 0)


## No spawn marker: spiral out from the middle until a spot is flat for 2 m around (on its
## lowest floor with headroom) with 10 m of clear riding ahead in one of 8 directions.
func _drop_spawn() -> void:
	await get_tree().physics_frame
	var space := get_world_3d().direct_space_state
	var mid := _spawn.origin
	for ring in 25:
		var steps := maxi(1, ring * 6)
		for k in steps:
			var ang := TAU * k / steps
			var p := mid + Vector3(cos(ang), 0, sin(ang)) * ring * 3.0
			var y: float = _floor_at(space, p)
			if is_nan(y):
				continue
			var flat := true
			for j in 8:
				var q := Vector3(p.x, 0, p.z) + Vector3(cos(TAU * j / 8.0), 0, sin(TAU * j / 8.0)) * 2.0
				var yq: float = _ray_y(space, Vector3(q.x, y + 1.5, q.z), 3.0)
				if is_nan(yq) or absf(yq - y) > 0.08:
					flat = false
					break
			if not flat:
				continue
			for j in 8:
				var yaw := TAU * j / 8.0
				var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
				var o := Vector3(p.x, y + 0.35, p.z)
				if not space.intersect_ray(PhysicsRayQueryParameters3D.create(o, o + fwd * 10.0)).is_empty():
					continue
				if absf(_ray_y(space, o + fwd * 8.0 + Vector3.UP, 3.0) - y) > 0.3:
					continue
				_spawn = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, y + 0.3, p.z))
				return
	var y0: float = _floor_at(space, mid)
	if not is_nan(y0):
		_spawn.origin.y = y0 + 0.3


## First hit going down from `from` within `reach`, or NAN.
func _ray_y(space: PhysicsDirectSpaceState3D, from: Vector3, reach: float) -> float:
	var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * reach))
	return (hit["position"] as Vector3).y if hit else NAN


## The lowest floor under p with at least 3 m of headroom (inside a hall, not on its roof).
func _floor_at(space: PhysicsDirectSpaceState3D, p: Vector3) -> float:
	var hi: Array = _data["bounds"][1]
	var from := Vector3(p.x, _offset.y + float(hi[1]) + 5.0, p.z)
	var hits: Array[float] = []
	for i in 12:
		var y := _ray_y(space, from, 3000.0)
		if is_nan(y):
			break
		hits.append(y)
		from.y = y - 0.05
	for i in range(hits.size() - 1, -1, -1):
		var above := hits[i - 1] if i > 0 else INF
		if above - hits[i] > 3.0:
			return hits[i]
	return NAN


func _build_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 17)
	_hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_hint.add_theme_constant_override("outline_size", 6)
	_hint.position = Vector2(24, 18)
	_hint.text = "%s    R back to the start\nCustom map (%s)" % [title.to_upper(), str(_data.get("source", "converted"))]
	_hint.hide()
	layer.add_child(_hint)


func _process(_delta: float) -> void:
	if bike == null:
		return
	var lo: Array = _data["bounds"][0]
	var hi: Array = _data["bounds"][1]
	var p := bike.global_position - _offset
	_active = p.x > float(lo[0]) - 60.0 and p.x < float(hi[0]) + 60.0 and p.z > float(lo[2]) - 60.0 and p.z < float(hi[2]) + 60.0
	if _hint:
		_hint.visible = _active and not get_tree().paused
