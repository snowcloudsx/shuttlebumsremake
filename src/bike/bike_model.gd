class_name BikeModel
extends RefCounted
## The visible bike: the Santa Cruz V10 model (assets/v10/v10.glb) and its moving parts.
##
## Visual only. The physics (bike.gd) uses two invisible raycast wheels; every frame
## Bike._process calls update() to pose this model to match them: the swingarm follows the
## rear suspension, the fork slides with the front, the bars turn, the wheels and cranks spin.
##
## Model rig (node names inside v10.glb):
##   Frame
##   Swingarm / RearWheel / RearSpin
##   Steer / {ForkUpper, Bars, ForkLower / FrontWheel / FrontSpin}
##   Cranks / {PedalL, PedalR}
## Model credit: "Santa Cruz V10 DH bicycle" (Sketchfab, CC-BY), see CREDITS.md.

const SCENE := "res://assets/v10/v10.glb"

## The model was exported with both wheels fully extended (suspension topped out), so it hangs
## this far below the bike's origin: at ride sag the fork and shock then sit ~20% into travel.
## Equal to Bike.SUSP_DOWN.
const DROP := 0.10

# Points on the model, in BIKE space (model space moved down by DROP). Rider.gd reads these to
# put the hands on the grips and the feet on the pedals.
const SWING_PIVOT := Vector3(0, -0.06, 0.18)        # swingarm pivot
const STEER_PIVOT := Vector3(0, 0.497, -0.284)      # a point on the head tube axis
const STEER_AXIS := Vector3(0, 0.871, 0.490)        # head tube direction (~29 deg rake)
const BB := Vector3(0, -0.10, 0.161)                # bottom bracket (crank axle)
const CRANK_LEN := 0.169
const GRIP_CENTER := Vector3(0, 0.571, -0.274)      # middle of the bars, measured from the grip mesh
const GRIP_HALF := 0.33                             # centre of the bars to each grip
const SADDLE := Vector3(0, 0.42, 0.26)

## The model's root node (a child of the Bike called "V10").
var root: Node3D
## Wheel rotation in radians (rear, front); Bike advances these from the wheel speeds.
var wheel_spin := [0.0, 0.0]
## Crank rotation in radians. Pedalling turns it; in the air the rider's pose levels it.
var crank := 0.0

var _swing: Node3D
var _rear_spin: Node3D
var _steer: Node3D
var _fork_lower: Node3D
var _front_spin: Node3D
var _cranks: Node3D
var _pedals := []
var _paint_cache := {}


## Finds the model under `bike` (bike.tscn has it as child "V10", so it shows in the editor),
## or loads a copy if it isn't there, then prepares it for drawing.
func _init(bike: Node3D) -> void:
	root = bike.get_node_or_null("V10")
	if root == null:
		root = (load(SCENE) as PackedScene).instantiate()
		bike.add_child(root)
	root.position = Vector3(0, -DROP, 0)
	_swing = root.get_node("Swingarm")
	_rear_spin = root.get_node("Swingarm/RearWheel/RearSpin")
	_steer = root.get_node("Steer")
	_fork_lower = root.get_node("Steer/ForkLower")
	_front_spin = root.get_node("Steer/ForkLower/FrontWheel/FrontSpin")
	_cranks = root.get_node("Cranks")
	_pedals = [root.get_node("Cranks/PedalL"), root.get_node("Cranks/PedalR")]
	_fix_stanchions()
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_merge_meshes()


## The parts that move relative to the frame. Replays, races and online riders record and copy
## these (in this order) to pose their own copies of the model.
func moving_parts() -> Array[Node3D]:
	return [_swing, _rear_spin, _steer, _fork_lower, _front_spin, _cranks, _pedals[0], _pedals[1]]


## Applies a Garage look (frame / fork paint) to this model.
func paint(look: Dictionary) -> void:
	BikePaint.paint_tree(root, look, _paint_cache)


## Poses the moving parts. steer: fork angle (rad). rear_travel / front_travel: how far each
## hub is above its fully extended position (Bike's hub height + DROP, in metres).
func update(steer: float, rear_travel: float, front_travel: float) -> void:
	var drop := Vector3(0, DROP, 0)
	# rear: swing the swingarm about its pivot until the axle is at the hub height
	var piv := SWING_PIVOT + drop
	var arm := Bike.HUB_REAR - piv
	var arm_len := Vector2(arm.y, arm.z).length()
	var rest := atan2(arm.y, arm.z)
	var want := asin(clampf((Bike.HUB_REAR.y + rear_travel - piv.y) / arm_len, -1.0, 1.0))
	_swing.basis = Basis(Vector3.RIGHT, -(want - rest))
	_rear_spin.basis = Basis(Vector3.RIGHT, wheel_spin[0])
	# front: turn the bars about the head tube; the fork lowers and wheel slide up it with travel
	_steer.basis = Basis(STEER_AXIS.normalized(), -steer)
	_fork_lower.position = (Bike.HUB_FRONT - (STEER_PIVOT + drop)) + STEER_AXIS * (maxf(front_travel, 0.0) / STEER_AXIS.y)
	_front_spin.basis = Basis(Vector3.RIGHT, wheel_spin[1])
	# cranks (same phase as Rider._pedal); the pedals counter-rotate to stay level
	_cranks.basis = Basis(Vector3.RIGHT, crank + PI)
	for p: Node3D in _pedals:
		p.basis = Basis(Vector3.RIGHT, -(crank + PI))


## The model's fork stanchions join their end rings with a twist, so they render as an
## hourglass. Rebuilds each as a straight tube between the original end rings, keeping its material.
func _fix_stanchions() -> void:
	var src := root.get_node_or_null("Steer/ForkUpper/1Circle_003_M_Fox40_1_0") as MeshInstance3D
	if src == null or src.mesh == null:
		return
	var parent := src.get_parent_node_3d()
	var src_arrays := src.mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = src_arrays[Mesh.ARRAY_VERTEX]
	# keep to the part of the texture the original tubes used
	var uv_lo := Vector2(INF, INF)
	var uv_hi := -uv_lo
	if src_arrays[Mesh.ARRAY_TEX_UV] != null:
		for t: Vector2 in src_arrays[Mesh.ARRAY_TEX_UV]:
			uv_lo = uv_lo.min(t)
			uv_hi = uv_hi.max(t)
	if not uv_lo.is_finite():
		uv_lo = Vector2.ZERO
		uv_hi = Vector2.ONE
	var axis := STEER_AXIS.normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	var out_uv := PackedVector2Array()
	var out_i := PackedInt32Array()
	for side: float in [-1.0, 1.0]:   # left tube, right tube
		var pts: Array[Vector3] = []
		for v in verts:
			var q := src.transform * v
			if signf(q.x) == side:
				pts.append(q)
		if pts.size() < 8:
			return
		var lo := INF
		var hi := -INF
		for q in pts:
			lo = minf(lo, q.dot(axis))
			hi = maxf(hi, q.dot(axis))
		# centres and radius of the two end rings
		var ends: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
		var counts := [0, 0]
		for q in pts:
			var t := q.dot(axis)
			if t < lo + 0.01:
				ends[0] += q
				counts[0] += 1
			elif t > hi - 0.01:
				ends[1] += q
				counts[1] += 1
		if counts[0] == 0 or counts[1] == 0:
			return
		var a: Vector3 = ends[0] / counts[0]
		var b: Vector3 = ends[1] / counts[1]
		var radius := 0.0
		for q in pts:
			var t := q.dot(axis)
			if t < lo + 0.01:
				radius += (q - a).length()
		radius /= counts[0]
		# a 20-sided tube from a to b
		var dir := (b - a).normalized()
		var u := dir.cross(Vector3.RIGHT if absf(dir.x) < 0.9 else Vector3.UP).normalized()
		var w := dir.cross(u)
		const SEGS := 20
		var base := out_v.size()
		for i in SEGS + 1:
			var ang := TAU * i / SEGS
			var n := u * cos(ang) + w * sin(ang)
			out_v.append(a + n * radius)
			out_v.append(b + n * radius)
			out_n.append(n)
			out_n.append(n)
			var tu := lerpf(uv_lo.x, uv_hi.x, float(i) / SEGS)
			out_uv.append(Vector2(tu, uv_hi.y))
			out_uv.append(Vector2(tu, uv_lo.y))
		for i in SEGS:
			var k := base + i * 2
			out_i.append_array([k, k + 2, k + 1, k + 1, k + 2, k + 3])
	arrays[Mesh.ARRAY_VERTEX] = out_v
	arrays[Mesh.ARRAY_NORMAL] = out_n
	arrays[Mesh.ARRAY_TEX_UV] = out_uv
	arrays[Mesh.ARRAY_INDEX] = out_i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, src.get_active_material(0))
	var fixed := MeshInstance3D.new()
	fixed.name = src.name
	fixed.mesh = mesh
	parent.remove_child(src)
	src.free()
	parent.add_child(fixed)


## Speed: the model is ~170 separate meshes (every spoke and bolt), each a draw call and drawn
## again into the shadow maps. Merges them into one mesh per material for each moving part
## (frame, swingarm, wheels...), and hides the originals (RemoteRider copies those).
func _merge_meshes() -> void:
	var anchors := moving_parts()
	anchors.append(root)
	var groups := {}
	for source: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if not source.mesh is ArrayMesh or source.skin != null:
			continue
		# the moving part this mesh rides on
		var anchor: Node3D = source.get_parent_node_3d()
		while anchor not in anchors:
			anchor = anchor.get_parent_node_3d()
		var relative := anchor.global_transform.affine_inverse() * source.global_transform
		if relative.basis.determinant() <= 0.0:
			continue   # mirrored: merging would flip its faces inside out
		if not groups.has(anchor):
			groups[anchor] = {}
		var by_material: Dictionary = groups[anchor]
		for i in source.mesh.get_surface_count():
			var material := source.get_active_material(i)
			if not by_material.has(material):
				var buffer := SurfaceTool.new()
				buffer.begin(Mesh.PRIMITIVE_TRIANGLES)
				buffer.set_material(material)
				by_material[material] = buffer
			var surface: SurfaceTool = by_material[material]
			surface.append_from(source.mesh, i, relative)
		source.hide()
		source.set_meta("batch_hidden", true)
	for anchor: Node3D in groups:
		# merging drops the importer's LODs (the wheels alone are ~30k triangles), so rebuild
		# them: far away and in the outer shadow cascades the bike then costs a fraction of that
		var importer := ImporterMesh.new()
		var by_material: Dictionary = groups[anchor]
		for material: Material in by_material:
			importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, (by_material[material] as SurfaceTool).commit_to_arrays(),
				[], {}, material)
		importer.generate_lods(25.0, 60.0, [])
		var instance := MeshInstance3D.new()
		instance.mesh = importer.get_mesh()
		instance.set_meta("batched", true)       # RemoteRider rebuilds from the originals
		anchor.add_child(instance)
