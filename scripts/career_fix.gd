class_name CareerFix
extends Node3D
## One kind of repair, done by hand at Evan's stand, on your own bike or on a customer's: the bike is always
## r.up(), never r.world.bike. `spoiled`: say so when something breaks in your hands (it's out of your pay).
## One file each:
## career_fix_<job>.gd, extending this. Put its name in JOBS below if it isn't there; nothing else to do.
##
##   static func problems(d: BikeDamage) -> Array      what's wrong that this puts right, for the list at the
##        stand (career_bench.gd): [{"name": "Back brake", "what": "The pads are worn.", "wheel": "r" or "f"
##        if it matters, "cost": dollars, "for": what the money's for, "no": why it can't be done by hand
##        (then it's only told)}]
##   begin()              the bike's in the stand: put your things out (children of this node; shop space)
##   place()              where you stand and look: [feet, facing, eye, look at, fov, stoop], shop space.
##                        Asked again at every go()
##   tick(on, dt)         every frame. What the hand does is what you do, not a button held down:
##                          through(r.swing(4))    a ratchet, back and forth, four strokes
##                          through(r.haul(1))     pulled toward you (-1: pushed away)
##                          r.pump()               up and down: how far down it went; r._rod is where it is
##                          r.moving(), r._mx      across; r._my toward you
##                        `on`: the button (E), only to choose something. Pose the hands here: r._hands(...)
##   words()              [[how, what it does], ...]: see CareerRepair.wants()
##   finish()             it's done: put bike.damage right. The money's taken for you
##   away()               you stepped away before it was: leave the damage as far as you got
##
## go("name") for the next step (`step` holds it, `hold` starts at 0), done() after the last one.
## Sounds: r._play(id): ratchet clunk pop rubber flop snick tink scuff squeak pump knock snap spoke; r._creak(k).
## x is across the bike (its right is +x), y up, and it faces -z.

const FILE := "res://scripts/career_fix_%s.gd"
const JOBS := ["pads", "bars", "hanger", "chain", "spokes", "bleed"]

var r: CareerRepair
var wheel := "r"
var step := ""
var spoiled := false
var hold := 0.0                    # 0..1 through what the button does


static func problems(_d: BikeDamage) -> Array:
	return []


func begin() -> void:
	pass


func place() -> Array:
	return [Vector3(0.9, 0, -2.6), Vector3(-1, 0, 0), Vector3(0.8, 1.6, -2.6), Vector3(0, 1.0, -2.6), 60.0, 0.1]


func tick(_on: bool, _dt: float) -> void:
	pass


func words() -> Array:
	return []


func finish() -> void:
	pass


func away() -> void:
	pass


## Where its sounds come from.
func where() -> Vector3:
	return place()[3]


func go(to: String) -> void:
	step = to
	hold = 0.0
	r._need_up = true
	r._fresh()
	r._place_you()


func done() -> void:
	r.fixed()


func damage() -> BikeDamage:
	return r.up().damage


## That much further (r.swing, r.haul). True when it's through.
func through(by: float) -> bool:
	hold = minf(hold + by, 1.0)
	return hold >= 1.0


## The middle of a part (BikeParts id) of your bike within `reach` of a point; shop space. INF: hasn't got one there.
func part_at(id: String, near: Vector3, reach := 0.35) -> Vector3:
	var n := BikeParts.number(id)
	var lo := Vector3.INF
	var hi := -Vector3.INF
	var to := r._x().affine_inverse()
	for mi: MeshInstance3D in r.up()._v10.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var nums: PackedInt32Array = mi.mesh.get_meta("bike_parts", PackedInt32Array())
		var x := to * mi.global_transform
		for q in nums.size():
			if nums[q] != n:
				continue
			var v: PackedVector3Array = mi.mesh.surface_get_arrays(q)[Mesh.ARRAY_VERTEX]
			for i in range(0, v.size(), maxi(v.size() / 200, 1)):
				var p := x * v[i]
				if p.distance_to(near) < reach:
					lo = lo.min(p)
					hi = hi.max(p)
	return (lo + hi) * 0.5 if lo.x < 1e6 else Vector3.INF


## Where all this is laid out (shop space, to the world).
func at() -> Transform3D:
	return r._x() if r.has_method("_x") else r.shop.global_transform


## A part of your bike by itself, hung from `pivot`, to move about: what of it is within `reach` of `near`.
## The bike's drawn without it while this is (it's all merged: the part's number is in the vertices' colour,
## BikeParts.stamp), and has it back when this repair's gone.
func lift_off(id: String, near: Vector3, reach: float, pivot: Vector3) -> Node3D:
	var n := BikeParts.number(id)
	var to := Node3D.new()
	add_child(to)
	to.position = pivot
	var inv := at().affine_inverse()
	for mi: MeshInstance3D in r.up()._v10.find_children("*", "MeshInstance3D", true, false):
		var parts: Array = mi.mesh.get_meta("parts_in", []) if mi.mesh else []
		if not parts.any(func(p: Array) -> bool: return n in p):
			continue
		var x := inv * mi.global_transform
		var rest := ArrayMesh.new()
		var got := false
		for q in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(q)
			if q < parts.size() and n in parts[q]:
				var mine := _sort(a, n, x, near, reach)
				if not mine.is_empty():
					got = true
					var c := MeshInstance3D.new()
					var m := ArrayMesh.new()
					var b := a.duplicate()
					b[Mesh.ARRAY_INDEX] = mine
					m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, b)
					c.mesh = m
					c.material_override = mi.get_active_material(q)
					to.add_child(c)
					c.global_transform = mi.global_transform
			rest.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			rest.surface_set_material(q, mi.mesh.surface_get_material(q))
		if got:
			rest.set_meta("parts_in", parts)
			_off.append([mi, rest, mi.mesh])
			mi.mesh = rest
	return to


## Take a part's triangles near a place out of a surface; they're what's returned.
static func _sort(a: Array, n: int, x: Transform3D, near: Vector3, reach: float) -> PackedInt32Array:
	var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var col: PackedColorArray = a[Mesh.ARRAY_COLOR]
	var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
	var mine := PackedInt32Array()
	var rest := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		var i := idx[t]
		if roundi(col[i].a * 255.0) == n and (x * ((v[i] + v[idx[t + 1]] + v[idx[t + 2]]) / 3.0)).distance_to(near) < reach:
			mine.append_array([i, idx[t + 1], idx[t + 2]])
		else:
			rest.append_array([i, idx[t + 1], idx[t + 2]])
	if rest.is_empty():
		rest = PackedInt32Array([0, 0, 0])
	a[Mesh.ARRAY_INDEX] = rest
	return mine


var _off: Array = []               # [what it's drawn by, without the part, as it was]

func _exit_tree() -> void:
	for o: Array in _off:
		if is_instance_valid(o[0]) and (o[0] as MeshInstance3D).mesh == o[1]:
			(o[0] as MeshInstance3D).mesh = o[2]
	_off.clear()


## The end of the bars on one side (1 the right one), shop space.
func bar_end(side: float) -> Vector3:
	var b: Variant = r.up()
	return r._in(b.global_transform * ((b.rig["grip"] as Vector3) + Vector3(float(b.rig["grip_half"]) * side, 0, 0)))


func hub(front: bool) -> Vector3:
	var b: Variant = r.up()
	return r._in((b._front_spin if front else b._rear_spin).global_position)
