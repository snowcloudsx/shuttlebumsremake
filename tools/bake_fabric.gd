extends SceneTree

func _initialize() -> void:
	var raw := FileAccess.get_file_as_bytes("res://build/cloth_bake/cloth_height.raw")
	assert(raw.size() == 192 * 128 * 5)
	var img := Image.create_from_data(192, 640, false, Image.FORMAT_R8, raw)
	img.generate_mipmaps()
	var folds := ImageTexture.create_from_image(img)
	var links := PackedVector3Array()
	for edge: Array in JSON.parse_string(FileAccess.get_file_as_string("res://build/cloth_bake/cloth_links.json")):
		links.append(Vector3(edge[0], edge[1], edge[2]))
	folds.set_meta("links", links)
	quit(ResourceSaver.save(folds, "res://assets/garments/fabric_panels.res", ResourceSaver.FLAG_COMPRESS))
