extends SceneTree
## The hidden bunny (rider_bunny.gd): the edited model (its tee made longer, the strap and the body under its
## clothes taken off, turned to face -z, on the game's bones) into one mesh the game loads as it is.
## First tools/bunny, in this order, on the model as downloaded: edit.py <glb> <dir>, edit2.py <dir>, tex.py <glb> <dir>, pad.py <dir>, export.py <dir> <glb>.
##   godot --headless --path . -s tools/bake_bunny.gd -- <folder with bunny.bin and bunny.png>

func _init() -> void:
	var dir := OS.get_cmdline_user_args()[0]
	var f := FileAccess.open(dir.path_join("bunny.bin"), FileAccess.READ)
	var head: Dictionary = JSON.parse_string(f.get_buffer(f.get_32()).get_string_from_utf8())
	var img := Image.load_from_file(dir.path_join("bunny.png"))
	img.resize(1024, 1024, Image.INTERPOLATE_LANCZOS)
	img.generate_mipmaps()
	var tex := PortableCompressedTexture2D.new()
	tex.keep_compressed_buffer = true          # (or it saves an empty one)
	tex.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSY, false, 0.92)
	var mat := StandardMaterial3D.new()
	mat.resource_name = "bunny"
	mat.albedo_texture = tex
	mat.roughness = 0.88
	mat.metallic_specular = 0.25
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED      # (you can see up into the tee's edge)
	var am := ArrayMesh.new()
	for s: Array in head["surf"]:
		var n := int(s[0])
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = _v3(f, n)
		arr[Mesh.ARRAY_NORMAL] = _v3(f, n)
		var uv := f.get_buffer(n * 8).to_float32_array()
		var uvs := PackedVector2Array()
		for i in n:
			uvs.append(Vector2(uv[i * 2], uv[i * 2 + 1]))
		arr[Mesh.ARRAY_TEX_UV] = uvs
		arr[Mesh.ARRAY_BONES] = f.get_buffer(n * 16).to_int32_array()
		arr[Mesh.ARRAY_WEIGHTS] = f.get_buffer(n * 16).to_float32_array()
		arr[Mesh.ARRAY_INDEX] = f.get_buffer(int(s[1]) * 4).to_int32_array()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		am.surface_set_material(am.get_surface_count() - 1, mat)
	am.surface_set_name(0, "body")
	am.surface_set_name(1, "head")
	var names := PackedStringArray()
	var parents := PackedInt32Array()
	var rests: Array[Transform3D] = []
	for b: Array in head["bones"]:
		var r: Array = b[2]
		names.append(b[0])
		parents.append(int(b[1]))
		rests.append(Transform3D(Vector3(r[0], r[1], r[2]), Vector3(r[3], r[4], r[5]), Vector3(r[6], r[7], r[8]), Vector3(r[9], r[10], r[11])))
	am.set_meta("names", names)
	am.set_meta("parents", parents)
	am.set_meta("rests", rests)
	print("BAKED ", error_string(ResourceSaver.save(am, "res://assets/bunny/bunny.res", ResourceSaver.FLAG_COMPRESS)), " ", names.size(), " bones")
	quit()


func _v3(f: FileAccess, n: int) -> PackedVector3Array:
	var a := f.get_buffer(n * 12).to_float32_array()
	var o := PackedVector3Array()
	for i in n:
		o.append(Vector3(a[i * 3], a[i * 3 + 1], a[i * 3 + 2]))
	return o
