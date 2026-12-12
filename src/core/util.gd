class_name U
extends RefCounted
## Small helpers for building primitive geometry in code.

static func mat(c: Color, rough := 0.8) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


## Orthonormal basis whose Y axis points along dir.
static func basis_from_y(dir: Vector3) -> Basis:
	var y := dir.normalized()
	if y.length_squared() < 0.5:
		return Basis()
	var ref := Vector3.BACK if absf(y.dot(Vector3.BACK)) < 0.95 else Vector3.RIGHT
	var x := y.cross(ref).normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


## Position a Y-aligned mesh node so it spans from a to b.
static func place(n: Node3D, a: Vector3, b: Vector3) -> void:
	n.transform = Transform3D(basis_from_y(b - a), (a + b) * 0.5)


## Same, but stretches the node along Y to cover |b - a| (for unit-height cylinders).
static func place_scaled(n: Node3D, a: Vector3, b: Vector3) -> void:
	var l := maxf(a.distance_to(b), 0.001)
	n.transform = Transform3D(basis_from_y(b - a).scaled_local(Vector3(1, l, 1)), (a + b) * 0.5)


static func capsule(r: float, length: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = r
	cm.height = length + 2.0 * r
	cm.radial_segments = 12
	cm.rings = 4
	mi.mesh = cm
	mi.material_override = m
	return mi


static func sphere(r: float, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = r
	sm.height = 2.0 * r
	sm.radial_segments = 16
	sm.rings = 8
	mi.mesh = sm
	mi.material_override = m
	return mi


## Unit-height cylinder (use place_scaled to stretch it).
static func cyl(r: float, m: Material, segs := 8) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = r
	c.bottom_radius = r
	c.height = 1.0
	c.radial_segments = segs
	c.rings = 1
	mi.mesh = c
	mi.material_override = m
	return mi


static func box(size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	mi.mesh = b
	mi.material_override = m
	return mi


## Two-bone IK. Returns [joint, end]. pole is a direction hint for the joint.
static func ik(a: Vector3, t: Vector3, l1: float, l2: float, pole: Vector3) -> Array:
	var d := t - a
	var dist := clampf(d.length(), 0.02, l1 + l2 - 0.001)
	var dir := d.normalized() if d.length() > 0.001 else Vector3.DOWN
	var cos_a := clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var ang := acos(cos_a)
	var pp := pole - dir * pole.dot(dir)
	if pp.length_squared() < 1e-6:
		pp = dir.cross(Vector3.RIGHT)
	pp = pp.normalized()
	var joint := a + dir * cos(ang) * l1 + pp * sin(ang) * l1
	var end := joint + (a + dir * dist - joint).normalized() * l2
	return [joint, end]
