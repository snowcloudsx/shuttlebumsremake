class_name ChaseCam
extends Camera3D
## Third-person follow camera: trails the direction of travel, lags vertically.

var bike: Bike
var terrain: Terrain
var distance := 4.3
var height := 1.6
var base_fov := 70.0
var ride_motion := 0.8
var _heading := Vector3.FORWARD
var _speed_effect := 0.0
var _brake_effect := 0.0
var _roughness := 0.0
var _bank := 0.0
var _impact := 0.0
var _impact_time := 0.0
var _motion_time := 0.0


func _ready() -> void:
	bike.landed.connect(func(compression: float) -> void:
		_kick(smoothstep(0.7, 10.0, compression)))
	bike.crashed.connect(func(_reason: String) -> void:
		_kick(0.45 + 0.45 * smoothstep(2.0, 18.0, bike.speed)))


func _kick(strength: float) -> void:
	_impact = maxf(strength, _impact * exp(-7.0 * _impact_time))
	_impact_time = 0.0


func snap() -> void:
	_speed_effect = 0.0
	_brake_effect = 0.0
	_roughness = 0.0
	_bank = 0.0
	_impact = 0.0
	fov = base_fov
	h_offset = 0.0
	v_offset = 0.0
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
	# nlerp, not slerp: slerp has no defined axis when the two headings are opposite
	var h := _heading.lerp(want_dir, 1.0 - exp(-2.6 * delta))
	if h.length() > 0.05:
		_heading = h.normalized()
	var riding := not bike.is_crashed and not bike.freeze
	var speed_target := smoothstep(5.0, 23.0, hv.length()) if not bike.freeze else 0.0
	var brake_target := bike.in_brake * smoothstep(1.5, 14.0, bike.contact_speed.length()) if riding else 0.0
	_speed_effect = lerpf(_speed_effect, speed_target, 1.0 - exp(-3.2 * delta))
	_brake_effect = lerpf(_brake_effect, brake_target, 1.0 - exp(-8.0 * delta))
	_roughness = lerpf(_roughness, bike.contact_roughness * _speed_effect, 1.0 - exp(-15.0 * delta))
	var bank_target := clampf(bike.lean, -0.66, 0.66) * _speed_effect if riding else 0.0
	_bank = lerpf(_bank, bank_target, 1.0 - exp(-5.0 * delta))
	_impact_time += delta
	_motion_time = fposmod(_motion_time + delta, TAU)
	var thump := _impact * exp(-7.5 * _impact_time)
	var dip := sin(_impact_time * 20.0) * thump
	var pullback := (0.6 * _speed_effect - 0.24 * _brake_effect) * ride_motion
	var drop := (0.16 * _speed_effect + 0.16 * _brake_effect) * ride_motion
	var want := t - _heading * (distance + pullback) + Vector3.UP * (height - drop)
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
		var look_ahead := _heading * (0.65 * _speed_effect - 0.21 * _brake_effect) * ride_motion
		look_at(t + look_ahead + Vector3.UP * (0.35 - 0.12 * _brake_effect * ride_motion))
		rotate_object_local(Vector3.BACK, -_bank * 0.085 * ride_motion)
	fov = base_fov + (9.0 * _speed_effect - 2.5 * _brake_effect - 2.3 * thump) * ride_motion
	h_offset = sin(_motion_time * 41.0) * _roughness * 0.022 * ride_motion
	v_offset = (sin(_motion_time * 59.0) * _roughness * 0.035 - dip * 0.22) * ride_motion
