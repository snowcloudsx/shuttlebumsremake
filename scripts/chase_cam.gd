class_name ChaseCam
extends Camera3D
## Third-person follow camera: trails the direction of travel, lags vertically.

var bike: Bike
var terrain: Terrain
var distance := 4.3
var height := 1.6
var base_fov := 70.0
var ride_motion := 0.8
var trail_look := 0.0
var accel_motion := 0.0
var speed_fov := 0.0
var helmet_stability := 0.0
var _trail_lift := 0.0
var _surge := 0.0
var _last_speed := -1.0
var _extra_fov := 0.0
var _heading := Vector3.FORWARD
var _swing_side := 0.0
var _back_off := 0.0             # close chase: further out when the front wheel's on this side
# looking at the rider from any side (the tweak menu): round it and up (rad), how far off, and how much
# of the screen's left is covered (the rider stays in the middle of the rest)
var orbit_on := false
var orbit := Vector2.ZERO
var orbit_dist := 3.0
var orbit_shift := 0.0

## Views: the classic chase cam, a GoPro on top of the helmet, one on the chin bar
## view, and a cinematic drone that films the rider from the side and cuts to a new
## spot when the rider gets away from it. V / D-pad up cycles (main.gd).
enum Mode { CHASE, HELMET, CHIN, DRONE, HIGH, CLOSE }
const MODE_NAMES := ["Chase", "Helmet cam", "Chin cam", "Drone", "High follow", "Close chase"]
var mode := Mode.CHASE
var _pov_basis := Basis()
var _head := HeadCam.new()
var _fisheye: MeshInstance3D
var _drone_pos := Vector3.ZERO
var _drone_look := Vector3.ZERO
var _drone_side := 1.0
var _drone_dir := Vector3.ZERO
var _drone_since_cut := 99.0
var _drone_t := 0.0
var _drone_ready := false
var _toast: Label
var _speed_effect := 0.0
var _brake_effect := 0.0
var _roughness := 0.0
var _bank := 0.0
var _impact := 0.0
var _impact_time := 0.0
var _motion_time := 0.0


func _ready() -> void:
	_fisheye = HeadCam.make_fisheye(self)
	# placed every rendered frame from interpolated transforms: interpolating it again would
	# make it trail the bike by up to one physics tick (0.3 m at speed, behind the rider's head)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	bike.landed.connect(func(compression: float) -> void:
		_kick(smoothstep(0.7, 10.0, compression)))
	bike.crashed.connect(func(_reason: String) -> void:
		_kick(0.45 + 0.45 * smoothstep(2.0, 18.0, bike.speed)))


func _kick(strength: float) -> void:
	_impact = maxf(strength, _impact * exp(-7.0 * _impact_time))
	_impact_time = 0.0


var walls := false                 # at home (main.gd): stay on this side of the walls
var _wall_ball := SphereShape3D.new()
var _wall_k := 1.0
var _free := Vector3.INF           # where it would be with no walls


## p is on (not far under or beside) the trail map, whose ground the camera keeps above.
func _over_map(p: Vector3) -> bool:
	return terrain != null and absf(p.x) < 700.0 and absf(p.z) < 700.0 and p.y > terrain.get_height(p.x, p.z) - 5.0


## Between the rider and p there's a wall (the workshop, the barn): come in front of it, and back out gently.
func _this_side(t: Vector3, p: Vector3, delta: float) -> Vector3:
	_wall_ball.radius = 0.18
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _wall_ball
	q.transform = Transform3D(Basis(), t + Vector3.UP * 0.35)
	q.motion = p - q.transform.origin
	q.collision_mask = 1
	var r := get_world_3d().direct_space_state.cast_motion(q)
	var k: float = r[0] if r.size() > 0 else 1.0
	_wall_k = k if k < _wall_k else lerpf(_wall_k, k, 1.0 - exp(-4.0 * delta))
	return q.transform.origin + q.motion * _wall_k


func snap() -> void:
	_head.reset()
	_last_speed = -1.0
	_trail_lift = 0.0
	_surge = 0.0
	_extra_fov = 0.0
	_drone_ready = false
	_free = Vector3.INF
	_wall_k = 1.0
	if bike:
		_pov_basis = bike.get_global_transform_interpolated().basis.orthonormalized()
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
	if _spectating():
		return spectate.bike_xf() * Vector3(0, 0.45, 0)
	if _crash_focus():
		return crash_focus.get_global_transform_interpolated().origin
	var xf := bike.get_global_transform_interpolated()
	return xf * (Vector3(0, 0.45, 0) if not bike.is_crashed else Vector3(0, 0.1, 0))


## After a crash the camera follows the rider's body (the ragdoll torso), not the empty bike.
var crash_focus: RigidBody3D
## Trains: down for this run, the camera follows another rider (a chase view) instead.
var spectate: RemoteRider
var _spec_pos := Vector3.INF
var _spec_vel := Vector3.ZERO


func _spectating() -> bool:
	return spectate != null and is_instance_valid(spectate) and spectate.visible


## The bike the camera is about: the rider being spectated, else our own.
func _subject_xf() -> Transform3D:
	return spectate.bike_xf() if _spectating() else bike.get_global_transform_interpolated()


## How far the followed bike is laid over (radians, right positive like Bike.lean).
func _subject_lean() -> float:
	if not _spectating():
		return bike.lean
	var b := spectate.bike_xf().basis
	return -asin(clampf(b.x.y, -1.0, 1.0))


## Spectating from their helmet or chin: their body goes onto the layer our onboard views
## leave out (layer 20), so the camera doesn't look out through the inside of their helmet.
var _spec_hidden: RemoteRider


func _hide_spectated(r: RemoteRider) -> void:
	if r == _spec_hidden:
		return
	for who: RemoteRider in [_spec_hidden, r]:
		if who == null or not is_instance_valid(who) or who._rider == null:
			continue
		for gi in who._rider.find_children("*", "GeometryInstance3D", true, false):
			var g := gi as GeometryInstance3D
			if g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				continue
			if who == r:
				g.set_meta("spec_layers", g.layers)
				g.layers = 1 << 19
			elif g.has_meta("spec_layers"):
				g.layers = int(g.get_meta("spec_layers"))
				g.remove_meta("spec_layers")
	_spec_hidden = r


func _crash_focus() -> bool:
	return bike.is_crashed and crash_focus != null and is_instance_valid(crash_focus) and crash_focus.is_inside_tree()


## What the camera follows moves at this velocity (the bike, or the rider once they've come off).
func _subject_velocity() -> Vector3:
	if _spectating():
		return _spec_vel
	return crash_focus.linear_velocity if _crash_focus() else bike.linear_velocity


func _bike_fwd() -> Vector3:
	var f := -(spectate.bike_xf().basis.z if _spectating() else bike.get_global_transform_interpolated().basis.z)
	f.y = 0.0
	return f.normalized() if f.length() > 0.1 else _heading


## The way to look: along the travel. Backwards too, in a fakie and half way round a spin; rolling
## back a metre off a tree it stays behind the bike.
func _travel_dir(hv: Vector3) -> Vector3:
	var v := hv.length()
	var f := _bike_fwd()
	if v < (0.8 if bike.fakie else 1.5):
		return f
	var d := hv / v
	if d.dot(f) > -0.2:
		return d
	if _spectating():
		return d if v > 3.5 else f
	return d if bike.fakie or bike.since_ground > 0.1 and v > 3.0 else f


## Turn the view's heading toward want. (nlerp, not slerp: slerp has no defined axis when the two
## are opposite.) From far round it goes one way at a steady pace instead of waiting and snapping.
func _swing_to(want: Vector3, rate: float, delta: float) -> void:
	var a := _heading.signed_angle_to(want, Vector3.UP)
	if absf(a) < 1.2:
		var h := _heading.lerp(want, 1.0 - exp(-rate * delta))
		if h.length() > 0.05:
			_heading = h.normalized()
		return
	if absf(a) < 2.8 or _swing_side == 0.0:
		_swing_side = signf(a)
	_heading = _heading.rotated(Vector3.UP, _swing_side * sin(1.2) * rate * delta).normalized()


## 1 with the bike pointing the way the view does, -1 backwards on it: its lean's side on screen.
func _facing() -> float:
	return clampf(_heading.dot(_bike_fwd()) * 3.0, -1.0, 1.0)


## Shows the view name for a moment after switching.
func show_mode_name() -> void:
	if _toast == null:
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		_toast = Label.new()
		_toast.add_theme_font_size_override("font_size", 20)
		_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		_toast.add_theme_constant_override("shadow_offset_x", 1)
		_toast.add_theme_constant_override("shadow_offset_y", 1)
		_toast.anchor_left = 0.5
		_toast.anchor_right = 0.5
		_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast.offset_top = 46
		layer.add_child(_toast)
	_toast.text = "CAMERA · " + String(MODE_NAMES[mode]).to_upper()
	_toast.modulate.a = 1.0
	var tw := create_tween()
	tw.tween_interval(1.4)
	tw.tween_property(_toast, "modulate:a", 0.0, 0.5)


func set_mode(m: int) -> void:
	mode = clampi(m, 0, Mode.size() - 1) as Mode
	_drone_ready = false
	_head.reset()
	_pov_basis = bike.get_global_transform_interpolated().basis.orthonormalized() if bike else Basis()
	h_offset = 0.0
	v_offset = 0.0
	near = 0.05
	if mode == Mode.CHASE or mode == Mode.DRONE or mode == Mode.HIGH or mode == Mode.CLOSE:
		snap()


## Chase views share the rider's cached lip and landing prediction. Limit the
## vertical framing change so the bike stays in view on steep transitions.
func _ride_framing(delta: float, riding: bool) -> void:
	var speed := bike.linear_velocity.length()
	var lift := 0.0
	var acceleration := 0.0
	if riding and mode in [Mode.CHASE, Mode.CLOSE]:
		if trail_look > 0.0 and not walls and _over_map(bike.global_position):
			var ahead := bike.look_target() - bike.global_position
			var slope := ahead.y / maxf(Vector2(ahead.x, ahead.z).length(), 3.0)
			lift = clampf(slope * 1.6, -0.64, 0.52) * smoothstep(2.0, 10.0, speed)
		if _last_speed >= 0.0 and delta > 0.0 and bike.since_ground < 0.08:
			acceleration = clampf((speed - _last_speed) / delta, -10.0, 10.0)
	_last_speed = speed if riding else -1.0
	_surge = lerpf(_surge, acceleration * accel_motion * 0.035, 1.0 - exp(-4.5 * delta))
	_trail_lift = lerpf(_trail_lift, lift * trail_look, 1.0 - exp(-5.0 * delta))
	var widen := 8.0 * smoothstep(6.0, 27.0, speed) * speed_fov if riding else 0.0
	_extra_fov = lerpf(_extra_fov, widen, 1.0 - exp(-3.5 * delta))


func _process(delta: float) -> void:
	if bike == null:
		return
	# spectating (trains): the other rider's speed, from how their bike moves
	var spec := _spectating()
	if spec:
		var sp := spectate.bike_xf().origin
		if _spec_pos != Vector3.INF and delta > 0.0 and sp.distance_to(_spec_pos) < 20.0:
			_spec_vel = _spec_vel.lerp((sp - _spec_pos) / delta, 1.0 - exp(-6.0 * delta))
		_spec_pos = sp
	else:
		_spec_pos = Vector3.INF
		_spec_vel = Vector3.ZERO
	# riding views need the rider on the bike: after a crash they fall back to the chase cam.
	# Spectating keeps your view, on the rider you're watching.
	var follow := bike.is_crashed and not spec
	var orbiting := orbit_on and not spec
	var onboard := mode in [Mode.HELMET, Mode.CHIN] and not follow and not spec and not orbiting
	_hide_spectated(spectate if spec and mode in [Mode.HELMET, Mode.CHIN] else null)
	set_cull_mask_value(20, not (onboard or (spec and mode in [Mode.HELMET, Mode.CHIN])))
	set_meta("onboard", 1.0 if onboard else 0.0)
	if _fisheye:
		_fisheye.visible = onboard and HeadCam.fisheye > 0.001
		if onboard:
			HeadCam.sync_fisheye(_fisheye)
	if bike.rider and bike.rider.skin:
		bike.rider.skin.set_pov(onboard, not bike.moto.is_empty())
	_ride_framing(delta, not (spec or follow or orbiting or bike.freeze))
	if not onboard:
		_head.reset()
	if orbiting:
		_orbit(delta)
		return
	if mode == Mode.CLOSE and not follow:
		_close(delta)
		return
	if mode == Mode.HIGH and not follow:
		_high(delta)
		return
	if mode == Mode.DRONE and not follow:
		_drone(delta)
		return
	if mode != Mode.CHASE and spec:
		_spectate_pov(delta, mode == Mode.HELMET)
		return
	if mode != Mode.CHASE and not follow:
		_point_of_view(delta, mode == Mode.HELMET)
		return
	var t := _target()
	var lv := _subject_velocity()
	var hv := Vector3(lv.x, 0, lv.z)
	var want_dir := _heading
	if hv.length() > 1.5 and follow:
		want_dir = hv.normalized()
	elif not follow or spec:
		want_dir = _travel_dir(hv)
	_swing_to(want_dir, 2.6, delta)
	var riding := not bike.is_crashed and not bike.freeze and not spec
	var speed_target := smoothstep(5.0, 23.0, hv.length()) if not bike.freeze else 0.0
	var brake_target := bike.brake_level() * smoothstep(1.5, 14.0, bike.contact_speed.length()) if riding else 0.0
	_speed_effect = lerpf(_speed_effect, speed_target, 1.0 - exp(-3.2 * delta))
	_brake_effect = lerpf(_brake_effect, brake_target, 1.0 - exp(-8.0 * delta))
	_roughness = lerpf(_roughness, bike.contact_roughness * _speed_effect, 1.0 - exp(-15.0 * delta))
	var bank_target := clampf(bike.lean, -0.66, 0.66) * _facing() * _speed_effect if riding else 0.0
	_bank = lerpf(_bank, bank_target, 1.0 - exp(-5.0 * delta))
	_impact_time += delta
	_motion_time = fposmod(_motion_time + delta, TAU)
	var thump := _impact * exp(-7.5 * _impact_time)
	var dip := sin(_impact_time * 20.0) * thump
	var pullback := (0.6 * _speed_effect - 0.24 * _brake_effect) * ride_motion
	var drop := (0.16 * _speed_effect + 0.16 * _brake_effect) * ride_motion
	var want := t - _heading * (distance + pullback + _surge) + Vector3.UP * (height - drop)
	var p := global_position if not walls or _free == Vector3.INF or _free.distance_to(global_position) > 6.0 else _free
	var kxz := 1.0 - exp(-9.0 * delta)
	var ky := 1.0 - exp(-3.2 * delta)
	p.x = lerpf(p.x, want.x, kxz)
	p.z = lerpf(p.z, want.z, kxz)
	p.y = lerpf(p.y, want.y, ky)
	# keep above the ground, but only when the bike is on the terrain (tests ride a pad far below it)
	if _over_map(t):
		p.y = maxf(p.y, terrain.get_height(p.x, p.z) + 0.5)
	_free = p if walls else Vector3.INF
	global_position = _this_side(t, p, delta) if walls else p
	if p.distance_to(t) > 0.1:
		var look_ahead := _heading * (0.65 * _speed_effect - 0.21 * _brake_effect) * ride_motion
		look_at(t + look_ahead + Vector3.UP * (0.35 + _trail_lift - 0.12 * _brake_effect * ride_motion))
		rotate_object_local(Vector3.BACK, -_bank * 0.085 * ride_motion)
	fov = base_fov + _extra_fov + (9.0 * _speed_effect - 2.5 * _brake_effect - 2.3 * thump) * ride_motion
	h_offset = sin(_motion_time * 41.0) * _roughness * 0.022 * ride_motion
	v_offset = (sin(_motion_time * 59.0) * _roughness * 0.035 - dip * 0.22) * ride_motion


## Round the rider at arm's length, turning with the bike.
func _orbit(delta: float) -> void:
	var t := _target() + Vector3.UP * 0.25
	var h := _heading.lerp(_bike_fwd(), 1.0 - exp(-6.0 * delta))
	if h.length() > 0.05:
		_heading = h.normalized()
	var back := (-_heading).rotated(Vector3.UP, orbit.x)
	var p := t + (back * cos(orbit.y) + Vector3.UP * sin(orbit.y)) * orbit_dist
	if _over_map(t):
		p.y = maxf(p.y, terrain.get_height(p.x, p.z) + 0.25)
	global_position = p
	look_at(t)
	fov = 50.0
	var win := get_viewport().get_visible_rect().size
	h_offset = -orbit_shift * tan(deg_to_rad(fov) * 0.5) * win.x / maxf(win.y, 1.0) * orbit_dist
	v_offset = 0.0


# ------------------------------------------------------------------ first-person views

static func mx_mount(head: Vector3, grip: Vector3) -> Vector3:
	var setback := clampf((head.y - grip.y) * 0.86, 0.40, 0.56)
	head.z = maxf(head.z, grip.z + setback)
	return head


func _point_of_view(delta: float, helmet: bool) -> void:
	# day2video1: the head is the camera. It looks down the trail / at the landing rather
	# than along the bike, stays within ~10° of level and sees ~100° with a slight fisheye;
	# the bike (bars, fork, arms) yaws and leans underneath it (HeadCam).
	var xf := bike.get_global_transform_interpolated()
	var eye: Vector3
	if bike.has_method("head_transform"):
		var hx: Transform3D = bike.call("head_transform")
		eye = hx.origin
	else:
		eye = xf * (bike.rider.seg["head"][0] as Vector3)
	var target: Variant = bike.call("look_target") if bike.has_method("look_target") else null
	_head.stability = helmet_stability
	_head.back_side = bike.fakie_side if bike.look_back else 0.0
	var look := _head.update(delta, eye, xf.basis, bike.linear_velocity, terrain, target)
	# The MX stance can put the head ahead of the bars. Keep the lens
	# behind them in bike space, retaining the head's rise and side shift.
	if not bike.moto.is_empty():
		var local_eye := xf.affine_inverse() * eye
		var grip: Vector3 = bike.rider.transform * (bike.rider.rig["grip"] as Vector3)
		eye = xf * mx_mount(local_eye, grip)
	if helmet:
		# eyes / top of the helmet: the video's view, bars along the bottom edge
		eye += look * Vector3(0, 0.06, -0.05)
		near = 0.05
	else:
		# chin bar: lower and further forward, tipped down onto the bars and the front wheel
		# (looking back in a fakie the chest is there: up over the shoulder instead)
		var b := _head.looking_back()
		eye += look * Vector3(0, -0.09, -0.16).lerp(Vector3(0, 0.10, -0.05), b)
		look = look * Basis(Vector3.RIGHT, deg_to_rad(-6.0 if not bike.moto.is_empty() else -14.0) * (1.0 - b))
		near = 0.12
	if not bike.moto.is_empty():
		near = 0.22
	_pov_basis = look
	global_transform = Transform3D(look, eye)
	fov = HeadCam.vfov(self) + _extra_fov
	h_offset = 0.0
	v_offset = 0.0


var _spec_look := Basis()


## Helmet / chin view from the rider being spectated: their head isn't sent, so the eye sits
## where a rider's head is on the bike, and the view follows their bike's heading, smoothed.
func _spectate_pov(delta: float, helmet: bool) -> void:
	var xf := spectate.bike_xf()
	var eye := xf * (Vector3(0, 1.55, 0.05) if helmet else Vector3(0, 1.38, -0.12))
	var fwd := -xf.basis.z
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	var hv := Vector3(_spec_vel.x, 0.0, _spec_vel.z)
	if hv.length() > 2.0 and hv.normalized().dot(flat.normalized()) > 0.0:
		flat = hv
	if flat.length() < 0.05:
		flat = _heading
	var up := Vector3.UP.lerp(xf.basis.y, 0.35).normalized()
	var want := Basis.looking_at(flat.normalized() + Vector3.DOWN * (0.12 if helmet else 0.3), up)
	_spec_look = _spec_look.slerp(want, 1.0 - exp(-7.0 * delta)).orthonormalized() if _spec_look != Basis() else want
	global_transform = Transform3D(_spec_look, eye)
	near = 0.05
	fov = base_fov + 6.0
	h_offset = 0.0
	v_offset = 0.0


# ------------------------------------------------------------------ drone

## High follow (day2video2 10.0-11.5 s): well above and a little behind, looking steeply down
## the trail ahead of the rider, so the rider sits in the lower middle of the frame.
## Close chase (day2video4 0-3 s): low and right behind the rider's hip, a little to the outside
## of the lean, looking down the line and rolling with the bike, so a hard carve fills the frame.
var _close_roll := 0.0


func _close(delta: float) -> void:
	var xf := _subject_xf()
	var sv := _subject_velocity()
	var hv := Vector3(sv.x, 0, sv.z)
	_swing_to(_travel_dir(hv), 6.0, delta)
	var side := _heading.cross(Vector3.UP).normalized()
	var lean := clampf(_subject_lean(), -1.2, 1.2) * _facing()
	_back_off = lerpf(_back_off, smoothstep(0.3, 0.9, -_heading.dot(_bike_fwd())), 1.0 - exp(-6.0 * delta))
	var hip := xf * Vector3(0, 0.95, 0.15)
	# behind the hip, nudged to the outside of the turn and down as the bike lays over
	var want := hip - _heading * (1.25 + _surge * 0.45 + _back_off * 0.9) + Vector3.UP * (0.3 - absf(lean) * 0.25) + side * (signf(lean) * 0.35 * smoothstep(0.1, 0.6, absf(lean)))
	var p := global_position
	if p.distance_to(want) > 6.0:
		p = want                      # respawn / teleport: cut, don't swoop
	p = p.lerp(want, 1.0 - exp(-11.0 * delta))
	if _over_map(xf.origin):
		p.y = maxf(p.y, terrain.get_height(p.x, p.z) + 0.3)
	global_position = p
	look_at(hip + _heading * 4.0 + Vector3.UP * (0.1 + _trail_lift))
	_close_roll = lerpf(_close_roll, -lean * 0.55, 1.0 - exp(-6.0 * delta))
	rotate_object_local(Vector3.BACK, _close_roll)
	fov = base_fov + 8.0 + _extra_fov
	h_offset = 0.0
	v_offset = 0.0


func _high(delta: float) -> void:
	var t := _target()
	var sv := _subject_velocity()
	var hv := Vector3(sv.x, 0, sv.z)
	_swing_to(hv.normalized() if hv.length() > 1.5 and bike.is_crashed else _travel_dir(hv), 2.2, delta)
	var want := t - _heading * 3.4 + Vector3.UP * 6.2
	var p := global_position
	p = p.lerp(want, 1.0 - exp(-5.0 * delta))
	if _over_map(t):
		p.y = maxf(p.y, terrain.get_height(p.x, p.z) + 2.0)
	global_position = p
	look_at(t + _heading * 2.6 + Vector3.UP * 0.2)
	fov = base_fov
	h_offset = 0.0
	v_offset = 0.0


func _drone(delta: float) -> void:
	var xf := _subject_xf()
	var down := bike.is_crashed and not _spectating()
	var target := xf.origin + Vector3.UP * (0.9 if not down else 0.3)
	if down and _crash_focus():
		target = _target()
	var vel := _subject_velocity()
	var hv := Vector3(vel.x, 0, vel.z)
	var raw := hv.normalized() if hv.length() > 1.0 else _bike_fwd()
	raw.y = 0.0
	# the direction of travel, smoothed (raw, it jumped with every wobble and at low speed)
	if _drone_dir == Vector3.ZERO or not _drone_ready:
		_drone_dir = raw.normalized()
	else:
		var d := _drone_dir.lerp(raw.normalized(), 1.0 - exp(-1.8 * delta))
		if d.length() > 0.05:
			_drone_dir = d.normalized()
	var dir := _drone_dir
	var side := dir.cross(Vector3.UP).normalized() * _drone_side
	_drone_t += delta
	_drone_since_cut += delta
	if not _drone_ready:
		_drone_cut(target, dir, side, hv)
	# hold a slowly drifting framing beside the rider: the drone glides toward its mark
	# with a soft lag, so the rider moves through the frame like a filmed shot
	var drift := sin(_drone_t * 0.17) * 0.5
	var mark := target + (side * cos(drift) + dir * sin(drift)) * 9.0 + Vector3.UP * 3.2
	if terrain:
		mark.y = maxf(mark.y, terrain.get_height(mark.x, mark.z) + 2.5)
	_drone_pos = _drone_pos.lerp(mark, 1.0 - exp(-0.9 * delta))
	if terrain:
		# climb over rising ground quickly but smoothly (a hard snap read as a jolt)
		var floor_y := terrain.get_height(_drone_pos.x, _drone_pos.z) + 1.5
		if _drone_pos.y < floor_y:
			_drone_pos.y = lerpf(_drone_pos.y, floor_y, 1.0 - exp(-12.0 * delta))
	_drone_look = _drone_look.lerp(target, 1.0 - exp(-5.0 * delta))
	var dist := _drone_pos.distance_to(target)
	# cut to a fresh angle when the rider has outrun the drone or the ground blocks the view
	# (never twice within 1.5 s: at speed a fresh cut used to land past 24 m already and the
	# drone flipped sides every frame)
	if _drone_since_cut > 1.5 and (dist > 24.0 or _drone_t > 9.0 and _blocked(_drone_pos, target)):
		_drone_side = -_drone_side
		_drone_cut(target, dir, -side, hv)
		dist = _drone_pos.distance_to(target)
	global_position = _drone_pos
	if _drone_pos.distance_to(_drone_look) > 0.1:
		look_at(_drone_look)
	# keep the rider a similar size in frame: narrow lens far away, wider up close
	fov = clampf(rad_to_deg(2.0 * atan(3.2 / maxf(dist, 1.0))), 22.0, base_fov)
	h_offset = 0.0
	v_offset = 0.0


func _drone_cut(target: Vector3, dir: Vector3, side: Vector3, hv: Vector3) -> void:
	# place the drone ahead of the rider on one side, so they ride into and past the shot
	var lead := (hv * 1.6).limit_length(12.0)     # (stays well inside the 24 m re-cut distance)
	_drone_pos = target + lead + side * 8.0 + dir * 4.0 + Vector3.UP * 3.0
	if terrain:
		_drone_pos.y = maxf(_drone_pos.y, terrain.get_height(_drone_pos.x, _drone_pos.z) + 2.5)
	_drone_look = target
	_drone_t = 0.0
	_drone_since_cut = 0.0
	_drone_ready = true
	global_position = _drone_pos
	look_at(target)
	reset_physics_interpolation()


func _blocked(from: Vector3, to: Vector3) -> bool:
	if terrain == null:
		return false
	for i in range(1, 8):
		var p := from.lerp(to, i / 8.0)
		if p.y < terrain.get_height(p.x, p.z) + 0.2:
			return true
	return false
