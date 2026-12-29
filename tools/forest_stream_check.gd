extends SceneTree
## A narrow trail through a flat patch. Compare every plant and stone transform
## and every obstacle with the synchronous build used by the Workshop.
var failed := false


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		failed = true


func snapshot(node: Node) -> Array:
	var data := []
	for mi: MultiMeshInstance3D in node.find_children("*", "MultiMeshInstance3D", true, false):
		var mm := mi.multimesh
		for k in mm.instance_count:
			data.append(mm.get_instance_transform(k))
	for shape: CollisionShape3D in node.find_children("*", "CollisionShape3D", true, false):
		data.append(shape.transform)
	return data


func run() -> void:
	var terrain := Terrain.new()
	terrain.style = Terrain.Style.FOREST
	terrain.heights.resize(Terrain.N * Terrain.N)
	terrain._original_heights = terrain.heights.duplicate()
	terrain.dirt.resize(Terrain.N * Terrain.N)
	for z in Terrain.N:
		for x in range(266, 271):
			terrain.dirt[z * Terrain.N + x] = 2.0
	Graphics.realism = 1.0
	Graphics.forest_detail = 1
	var cover := ForestCover.create(terrain)
	root.add_child(cover)
	for source in [cover, cover.get_node("TrailEdges")]:
		var key := Vector2i.ZERO
		source._build(key)
		var original := snapshot(source)
		check(not original.is_empty(), "missing test geometry")
		source._drop(key)
		await process_frame
		source._build(key, true)
		for i in 100:
			if not source._streaming:
				break
			check(not source._built.has(key), "partial square visible")
			source._resume_square.emit(false)
		check(source._built.has(key) and snapshot(source) == original, "streamed geometry differs")
		source._drop(key)
		await process_frame
		source._build(key, true)
		if source._streaming:
			source._resume_square.emit(true)
			check(not source._streaming and not source._built.has(key), "cancelled square published")
	cover.free()
	terrain.free()
	print("Forest stream check ", "FAILED" if failed else "OK")
	quit(int(failed))
