extends SceneTree
## Compare the sliding cache with a clean reload from the same multiplayer chunks.
func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var field := RutField.new()
	root.add_child(field)
	var n := RutField._n
	for z in range(-6, 31):
		for x in range(-6, 31):
			if (x + 3 * z) % 7 != 0:
				continue
			var cells := RutField._blank()
			cells.fill(90 + posmod(x - z, 32))
			var key := Vector2i(x, z)
			field._apply(key + (RutField.DEEP_KEY if x % 2 == 0 else Vector2i.ZERO), cells)
	var at := Vector2i(n / 2, n / 2)
	for step: Vector2i in [Vector2i(17, 0), Vector2i(-40, 21), Vector2i(0, -31),
			Vector2i(-60, -64), Vector2i(17, -2), Vector2i(75, 53), Vector2i(32, 32),
			Vector2i(-17, 23), Vector2i(1200, 900), Vector2i(-1200, -900)]:
		at += step
		field._follow(Vector3(at.x + 0.25, 0.0, at.y + 0.25) * RutField.CELL)
		var shallow := RutField._h.duplicate()
		var deep := RutField._d.duplicate()
		var p := RutField._origin
		RutField._h.fill(128)
		RutField._d.fill(128)
		field._load_chunks(p.x, p.y, p.x + n, p.y + n)
		if shallow != RutField._h or deep != RutField._d:
			push_error("Rut window mismatch at %s" % p)
			quit(1)
			return
	# The texture repeats the last and first rows at each layer boundary.
	field._pack_layers()
	var expected := PackedByteArray()
	for layer: PackedByteArray in [RutField._h, RutField._d]:
		expected.append_array(layer.slice(n * (n - 1)))
		expected.append_array(layer)
		expected.append_array(layer.slice(0, n))
	if field._img.get_data() != expected:
		push_error("Rut texture differs from wrapped layers")
		quit(1)
		return
	print("Rut window OK")
	quit()
