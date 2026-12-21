extends SceneTree
## Checks every bike in BikeCatalog before it goes in the game:
##   - the entry has every REQUIRED key, a unique id and tag, sane numbers
##   - its scene loads and has the shared rig (Bike.PART_PATHS + Frame, ForkUpper, Bars,
##     RearWheel, FrontWheel)
##   - the materials it lists under "paint" are in the model
##   - the reference bike's entry still matches bike.gd's constants
##   - the wheels in the model sit on the catalog's hubs and are about the catalog's size
##
##   godot --headless --path . --script tools/check_bikes.gd
## Prints one line per bike and exits 1 if anything is wrong. Warnings (a model's tyres a
## different size from the physics wheel) are printed but don't fail.

const RIG_NODES := ["Frame", "Steer/ForkUpper", "Steer/Bars", "Swingarm/RearWheel", "Steer/ForkLower/FrontWheel"]

var problems := 0
var warnings := 0


func _initialize() -> void:
	var ids := {}
	var tags := {}
	var refs := 0
	for i in BikeCatalog.count():
		var b: Dictionary = BikeCatalog.at(i)
		var who := "%d %s" % [i, str(b.get("id", "?"))]
		var before := problems
		for k: String in BikeCatalog.REQUIRED:
			if not b.has(k):
				_bad(who, "missing key \"%s\"" % k)
		if ids.has(b.get("id")):
			_bad(who, "id used twice")
		if tags.has(b.get("tag")):
			_bad(who, "tag used twice")
		ids[b.get("id")] = true
		tags[b.get("tag")] = true
		if b.get("reference", false):
			refs += 1
			_check_reference(who, b)
		if b.has("r") and not (float(b["r"]) > 0.2 and float(b["r"]) < 0.45):
			_bad(who, "wheel radius %.3f m looks wrong" % float(b["r"]))
		if b.has("hub_rear") and b.has("hub_front"):
			var wb: float = (b["hub_rear"] as Vector3).z - (b["hub_front"] as Vector3).z
			if wb < 0.9 or wb > 1.5:
				_bad(who, "wheelbase %.2f m looks wrong (rear hub +z, front -z)" % wb)
		if b.has("steer_axis") and absf((b["steer_axis"] as Vector3).length() - 1.0) > 0.01:
			_bad(who, "steer_axis isn't a unit vector")
		if b.get("hardtail", false) and not b.has("fork"):
			_bad(who, "a hardtail needs \"fork\" (fork travel, m)")
		if b.has("scene"):
			_check_scene(who, b)
		_check_facing(who, b)
		print("%-16s %s" % [who, "OK" if problems == before else "PROBLEMS"])
	if refs != 1:
		_bad("catalog", "needs exactly one \"reference\" bike (has %d)" % refs)
	print("bikes: %d, problems: %d, warnings: %d" % [BikeCatalog.count(), problems, warnings])
	quit(1 if problems > 0 else 0)


func _bad(who: String, what: String) -> void:
	problems += 1
	print("  %s: %s" % [who, what])


func _warn(who: String, what: String) -> void:
	warnings += 1
	print("  %s: warning: %s" % [who, what])


func _check_reference(who: String, b: Dictionary) -> void:
	var want := {"r": Bike.R, "hub_rear": Bike.HUB_REAR, "hub_front": Bike.HUB_FRONT, "down": Bike.SUSP_DOWN,
		"swing_pivot": Bike.V10_SWING_PIVOT, "steer_pivot": Bike.V10_STEER_PIVOT, "steer_axis": Bike.V10_STEER_AXIS,
		"bb": Bike.V10_BB, "crank": Bike.V10_CRANK_LEN, "grip": Bike.V10_GRIP_CENTER,
		"grip_half": Bike.V10_GRIP_HALF, "saddle": Bike.V10_SADDLE, "scene": Bike.V10_SCENE}
	for k: String in want:
		if b.get(k) != want[k]:
			_bad(who, "reference \"%s\" is %s, bike.gd has %s" % [k, str(b.get(k)), str(want[k])])
	if b.get("up") != [Bike.SUSP_UP, Bike.SUSP_UP]:
		_bad(who, "reference \"up\" doesn't match bike.gd SUSP_UP")


func _check_scene(who: String, b: Dictionary) -> void:
	var ps := load(str(b["scene"])) as PackedScene
	if ps == null:
		_bad(who, "can't load %s" % b["scene"])
		return
	var root := ps.instantiate() as Node3D
	for path: String in Bike.PART_PATHS + RIG_NODES:
		if root.get_node_or_null(path) == null:
			_bad(who, "model has no rig node %s" % path)
	# materials
	var mats := {}
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(s)
			if m:
				mats[m.resource_name] = true
	var paint: Dictionary = b.get("paint", {})
	for group: String in ["frame", "accents"]:
		for m: String in paint.get(group, {}):
			if not mats.has(m):
				_bad(who, "paint material %s isn't in the model" % m)
	if paint.get("frame", {}).is_empty():
		_bad(who, "no frame paint material: the Garage's frame colours won't show")
	# wheels: where the spinning parts' meshes are (model space, topped out: hubs at y 0)
	for w in 2:
		var path: String = ["Swingarm/RearWheel/RearSpin", "Steer/ForkLower/FrontWheel/FrontSpin"][w]
		var spin := root.get_node_or_null(path) as Node3D
		if spin == null:
			continue
		var box := _bounds(spin)
		if box.size == Vector3.ZERO:
			_bad(who, "%s has no mesh" % path)
			continue
		var hub: Vector3 = b["hub_rear"] if w == 0 else b["hub_front"]
		var c := box.get_center()
		if absf(c.z - hub.z) > 0.03 or absf(c.y) > 0.03:
			_bad(who, "%s wheel centre at (y %.3f, z %.3f), catalog hub at (0, %.3f)" % [["rear", "front"][w], c.y, c.z, hub.z])
		var rad := maxf(box.size.y, box.size.z) * 0.5
		# (the tyre's outside, knobs included; the physics wheel is "r": a tyre much bigger than it
		# sinks into the ground, a smaller one floats)
		if absf(rad - float(b["r"])) > 0.03:
			_warn(who, "%s tyre radius %.3f m in the model, physics r %.3f: it will look %s" % [["rear", "front"][w], rad, float(b["r"]),
				"sunk into the ground" if rad > float(b["r"]) else "to float above it"])
	root.free()


## The bounds of every mesh under `n`, in the scene root's space.
func _bounds(n: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false) + ([n] if n is MeshInstance3D else []):
		if mi.mesh == null:
			continue
		var xf := Transform3D()
		var p: Node = mi
		while p != null and p is Node3D and p.get_parent() != null:
			xf = (p as Node3D).transform * xf
			p = p.get_parent()
		var box: AABB = xf * mi.mesh.get_aabb()
		out = box if first else out.merge(box)
		first = false
	return out


## Models made by tools/prep_bike.gd: every surface faces out (a model drawn inside out looks
## nearly right, until something shows through its cover), and the linkage reaches full travel.
func _check_facing(who: String, b: Dictionary) -> void:
	if not b.get("parts") is String:
		return
	var n: Node3D = load(b["scene"]).instantiate()
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			var arrays := mi.mesh.surface_get_arrays(i)
			var v: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var nr: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var ix := PackedInt32Array(range(v.size()))
			if arrays[Mesh.ARRAY_INDEX] != null:
				ix = arrays[Mesh.ARRAY_INDEX]
			var out := 0.0
			var all := 0.0
			for t in range(0, ix.size(), 3):
				var c := (v[ix[t + 2]] - v[ix[t]]).cross(v[ix[t + 1]] - v[ix[t]])
				all += c.length()
				if c.dot(nr[ix[t]] + nr[ix[t + 1]] + nr[ix[t + 2]]) > 0.0:
					out += c.length()
			if out < all * 0.8 and (m as BaseMaterial3D).cull_mode != BaseMaterial3D.CULL_DISABLED:
				_bad(who, "%s/%s is inside out" % [mi.name, m.resource_name])
	if BikeLinkage.has(n):
		var top := (b["up"][0] as float) + (b["down"] as float)
		BikeLinkage.pose(n, 0.0)
		var hub0 := _hub(n)
		BikeLinkage.pose(n, top)
		if absf(_hub(n).y - hub0.y - top) > 0.003:
			_bad(who, "the linkage lifts the wheel %.0f mm of its %.0f" % [(_hub(n).y - hub0.y) * 1000.0, top * 1000.0])
	n.free()


func _hub(n: Node3D) -> Vector3:
	var m: Dictionary = n.get_meta("linkage")
	return (n.get_node("Swingarm") as Node3D).transform * Vector3(0, m["w"].y - m["a"].y, m["w"].x - m["a"].x)
