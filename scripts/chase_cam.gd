class_name ChaseCam
extends Camera3D
## Third-person follow camera: trails the direction of travel, lags vertically.

var bike: Bike
var terrain: Terrain
var distance := 4.3
var height := 1.6
var _heading := Vector3.FORWARD


func snap() -> void:
	var t := _target()
	_heading = _bike_fwd()
	global_position = t - _heading * distance + Vector3.UP * height
	look_at(t + Vector3.UP * 0.35)
	reset_physics_interpolation()


func _target() -> Vector3:
	var xf := bike.get_global_transform_interpolated()
	return xf * (Vector3(0, 0.45, 0) if not bike.is_crashed else Vector3(0, 0.1, 0))


func _bike_fwd() -> Vector3:
	var f := -bike.get_global_transform_interpolated().basis.z
	f.y = 0.0
	return f.normalized() if f.length() > 0.1 else _heading


func _process(delta: float) -> void:
	if bike == null:
		return
	var t := _target()
	var lv := bike.linear_velocity
	var hv := Vector3(lv.x, 0, lv.z)
	var want_dir := _heading
	if hv.length() > 1.5 and (bike.is_crashed or hv.normalized().dot(_bike_fwd()) > -0.2):
		want_dir = hv.normalized()
	elif not bike.is_crashed:
		want_dir = _bike_fwd()
	_heading = _heading.slerp(want_dir, 1.0 - exp(-2.6 * delta)).normalized()
	var want := t - _heading * distance + Vector3.UP * height
	var p := global_position
	var kxz := 1.0 - exp(-9.0 * delta)
	var ky := 1.0 - exp(-3.2 * delta)
	p.x = lerpf(p.x, want.x, kxz)
	p.z = lerpf(p.z, want.z, kxz)
	p.y = lerpf(p.y, want.y, ky)
	# keep above the ground, but only when the bike is on the terrain (tests ride a pad far below it)
	if terrain and t.y > terrain.get_height(t.x, t.z) - 5.0:
		p.y = maxf(p.y, terrain.get_height(p.x, p.z) + 0.5)
	global_position = p
	if p.distance_to(t) > 0.1:
		look_at(t + Vector3.UP * 0.35)
