class_name Bike
extends RigidBody3D
## Bike + rider as one rigid body. Two raycast wheels with suspension, a
## friction-circle tyre model, lean-to-steer balance, pop (bunny hop), and
## in-air rider torques for whips, spins and flips. When the rider's torso or
## head touches the ground the rider is thrown off as a ragdoll.

signal crashed(reason: String)

# ---- geometry (bike local space, origin = midpoint between axles, -Z forward)
const R := 0.36
const HUB_REAR := Vector3(0, 0, 0.58)
const HUB_FRONT := Vector3(0, 0, -0.62)
const WHEELBASE := 1.2
const HEAD_AXIS := Vector3(0, 0.906, 0.423)          # 25 deg rake, points up/back
const HEAD_BOT := Vector3(0, 0.0, -0.62) + Vector3(0, 0.906, 0.423) * 0.44
const HEAD_TOP := Vector3(0, 0.0, -0.62) + Vector3(0, 0.906, 0.423) * 0.58
const BB := Vector3(0, -0.03, 0.06)
const SEAT_TOP := Vector3(0, 0.62, 0.30)
const SEAT_CLUSTER := Vector3(0, 0.45, 0.24)

# ---- full-suspension visual geometry (visual only, physics still uses the raycast wheels)
const MAIN_PIVOT := Vector3(0, 0.07, 0.10)
const SWING_LEN := 0.4851                              # |HUB_REAR - MAIN_PIVOT|
const SWING_REST := -0.1448                            # atan2(-0.07, 0.48)
const TT_REAR := Vector3(0, 0.40, 0.22)
const ROCKER_PIVOT := Vector3(0, 0.316, 0.19)
const ROCKER_REAR := Vector3(0, 0.05, 0.13)            # offsets from ROCKER_PIVOT at rest
const ROCKER_FRONT := Vector3(0, 0.04, -0.12)
const ROCKER_RATIO := 1.6
const SHOCK_FRONT := Vector3(0, 0.17, -0.10)
const DT_GUSSET := Vector3(0, 0.12, -0.113)
const SHOCK_BODY := 0.13
const FORK_LOWER := 0.30

# ---- suspension / tyres
const SUSP_UP := 0.12
const SUSP_DOWN := 0.10
const RAY_LEN := SUSP_UP + SUSP_DOWN + R
const K_SPRING := 12000.0
const C_COMP := 750.0
const C_REB := 950.0
const K_LAT := 3200.0
const MU := 1.05
const CRR := 0.015

# ---- drive
const POWER := 700.0
const DRIVE_MAX := 420.0
const BRAKE_F := 700.0
const CDA := 0.32

# ---- rider
const RIDER_MASS := 88.0
const RIDER_COM := Vector3(0, 0.55, 0.06)
const RIDER_INERTIA := Vector3(16, 11, 13)
const BIKE_MASS := 14.0
const BIKE_COM := Vector3(0, 0.12, 0.0)
const BIKE_INERTIA := Vector3(1.6, 1.4, 1.2)

# tunables (settings menu)
var steer_sensitivity := 1.0
var whip_strength := 1.0
var pop_strength := 1.0

# ---- inputs (written by Main every frame)
var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0
var in_pitch := 0.0      # +1 = lean back (nose up)
var in_whip := 0.0
var in_pop := false

# ---- state (readable)
var is_crashed := false
var steer := 0.0
var lean := 0.0
var lean_target := 0.0
var yaw_off := 0.0
var speed := 0.0
var fwd_speed := 0.0
var grounded := [false, false]
var since_ground := 0.0
var air_time := 0.0
var load_t := 0.0
var avg_normal := Vector3.UP

var _hub_y := [0.0, 0.0]
var _spin := [0.0, 0.0]
var _omega := [0.0, 0.0]
var _crank := 0.0
var _pop_was := false
var _upside_t := 0.0
var _vis_counter_roll := 0.0
var _vis_counter_yaw := 0.0
var _vis_body_lean := 0.0
var _vis_pitch := 0.0

var rider: Rider
var _torso_shape: CollisionShape3D
var _head_shape: CollisionShape3D

# visual nodes
var _wheel := [null, null]
var _steer_node: Node3D
var _crank_node: Node3D
var _fork := []
var _stays := []
var _rocker := []
var _shock_body: MeshInstance3D
var _shock_shaft: MeshInstance3D
var _shock_spring: MeshInstance3D
var _crown: MeshInstance3D
var _arch: MeshInstance3D


func _ready() -> void:
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	_set_rider_physics(true)
	contact_monitor = true
	max_contacts_reported = 8
	collision_layer = 2
	collision_mask = 1 | 4
	can_sleep = false
	continuous_cd = true
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.15
	var pm := PhysicsMaterial.new()
	pm.friction = 0.7
	pm.bounce = 0.05
	physics_material_override = pm
	_build_shapes()
	_build_visual()
	rider = Rider.new()
	add_child(rider)
	body_shape_entered.connect(_on_body_shape_entered)


func _set_rider_physics(on: bool) -> void:
	mass = RIDER_MASS + BIKE_MASS if on else BIKE_MASS
	center_of_mass = RIDER_COM if on else BIKE_COM
	inertia = RIDER_INERTIA if on else BIKE_INERTIA


func _build_shapes() -> void:
	var frame := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(0.1, 0.4, 0.85)
	frame.shape = fb
	frame.position = Vector3(0, 0.28, -0.05)
	add_child(frame)
	for hub: Vector3 in [HUB_REAR, HUB_FRONT]:
		var wc := CollisionShape3D.new()
		var cy := CylinderShape3D.new()
		cy.radius = 0.25
		cy.height = 0.07
		wc.shape = cy
		wc.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), hub)
		add_child(wc)
	_torso_shape = CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.15
	cap.height = 0.75
	_torso_shape.shape = cap
	var pel := Vector3(0, 0.66, 0.27)
	var neck := pel + Vector3(0, cos(0.52), -sin(0.52)) * 0.5
	U.place(_torso_shape, pel, neck)
	add_child(_torso_shape)
	_head_shape = CollisionShape3D.new()
	var sp := SphereShape3D.new()
	sp.radius = 0.13
	_head_shape.shape = sp
	_head_shape.position = neck + (neck - pel).normalized() * 0.19
	add_child(_head_shape)


# =====================================================================  physics

func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	var dt := st.step
	var xf := st.transform
	var b := xf.basis
	var up := b.y
	var fwd := -b.z
	var right := b.x
	var com := xf.origin + st.center_of_mass
	var lv := st.linear_velocity
	var av := st.angular_velocity
	var space := st.get_space_state()
	var ctrl := not is_crashed

	fwd_speed = lv.dot(fwd)
	speed = lv.length()
	lean = atan2(-right.y, up.y)
	var lean_rate := av.dot(fwd)

	# ---------------- steering from lean (balance by steering into the fall)
	var spd := absf(fwd_speed)
	var f_spd := clampf((spd - 1.0) / 5.0, 0.0, 1.0)
	var steer_cmd := clampf(in_steer * steer_sensitivity, -1.0, 1.0) if ctrl else 0.0
	var max_lean := deg_to_rad(36.0) * f_spd
	lean_target = move_toward(lean_target, steer_cmd * max_lean, dt * 2.0)
	var st_eq := atan(WHEELBASE * 9.81 * tan(lean_target) / maxf(fwd_speed * fwd_speed, 1.0))
	var st_cmd := st_eq * f_spd + steer_cmd * deg_to_rad(35.0) * (1.0 - f_spd)
	st_cmd += (0.6 * (lean - lean_target) + 0.07 * lean_rate) * f_spd
	if fwd_speed < -0.5:
		st_cmd = steer_cmd * deg_to_rad(20.0)
	var max_st := lerpf(deg_to_rad(38.0), deg_to_rad(8.0), clampf(spd / 16.0, 0.0, 1.0))
	# never ask the front tyre for more lateral grip than it has
	max_st = minf(max_st, atan(WHEELBASE * MU * 9.81 * 0.95 / maxf(spd * spd, 0.01)))
	if not ctrl:
		st_cmd = 0.0
	elif since_ground > 0.08:
		# in the air the rider centres the bars (a touch of bar turn with whips)
		st_cmd = in_whip * deg_to_rad(12.0)
	steer = move_toward(steer, clampf(st_cmd, -max_st, max_st), dt * 5.0)

	# ---------------- wheels
	var n_ground := 0
	var nsum := Vector3.ZERO
	# the tyre touches at the lowest point of the wheel disc: straight down within the wheel plane
	var down_w := -(Vector3.UP - right * Vector3.UP.dot(right))
	down_w = down_w.normalized() if down_w.length_squared() > 0.01 else -up
	for wi in 2:
		var front := wi == 1
		var hub: Vector3 = HUB_FRONT if front else HUB_REAR
		var origin := xf * (hub + Vector3(0, SUSP_UP, 0))
		var q := PhysicsRayQueryParameters3D.create(origin, origin + down_w * RAY_LEN, 1)
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			grounded[wi] = false
			_hub_y[wi] = move_toward(_hub_y[wi], -SUSP_DOWN, dt * 1.5)
			_omega[wi] *= 0.998
			if in_brake > 0.2 and ctrl:
				_omega[wi] = move_toward(_omega[wi], 0.0, dt * 60.0)
			continue
		grounded[wi] = true
		n_ground += 1
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		nsum += n
		var d := origin.distance_to(p)
		var x := RAY_LEN - d
		_hub_y[wi] = SUSP_UP + R - d
		var vc := lv + av.cross(p - com)
		var x_dot := vc.dot(down_w)
		var fs := K_SPRING * x + (C_COMP if x_dot > 0.0 else C_REB) * x_dot
		if x > 0.18:
			fs += 120000.0 * (x - 0.18)
		fs = maxf(fs, 0.0)
		# tyre frame
		var wdir := fwd.rotated(up, -steer) if front else fwd
		var f := wdir - n * wdir.dot(n)
		if f.length_squared() < 1e-4:
			continue
		f = f.normalized()
		var s := f.cross(n)
		var v_lat := vc.dot(s)
		var v_long := vc.dot(f)
		var m_eff := mass * 0.5
		var stop_cap := absf(v_long) * m_eff / dt
		var f_long := 0.0
		if not front and ctrl and in_throttle > 0.0:
			f_long += in_throttle * minf(DRIVE_MAX, POWER / maxf(absf(v_long), 0.8))
		var brake := (in_brake * BRAKE_F * (0.45 if front else 0.55)) if ctrl else 0.0
		f_long -= signf(v_long) * minf(brake + CRR * fs, stop_cap)
		var lat_cap := absf(v_lat) * m_eff / dt
		var f_lat := clampf(-v_lat * K_LAT, -lat_cap, lat_cap)
		var fv := Vector2(f_lat, f_long)
		var fmax := MU * fs
		if fv.length() > fmax:
			fv = fv.normalized() * fmax
		st.apply_force(n * fs + s * fv.x + f * fv.y, p - xf.origin)
		var locked := brake > 0.0 and absf(f_long) >= fmax * 0.98
		_omega[wi] = 0.0 if locked else v_long / R

	avg_normal = (nsum / float(n_ground)).normalized() if n_ground > 0 else Vector3.UP
	if n_ground > 0:
		since_ground = 0.0
		air_time = 0.0
	else:
		since_ground += dt
		air_time += dt
	var airborne := since_ground > 0.08

	# aero drag
	st.apply_central_force(-lv * lv.length() * CDA)

	# ---------------- yaw relative to direction of travel (for whips)
	var hv := Vector3(lv.x, 0, lv.z)
	var bf := Vector3(fwd.x, 0, fwd.z)
	yaw_off = 0.0
	if hv.length() > 1.0 and bf.length() > 0.2:
		yaw_off = -bf.normalized().signed_angle_to(hv.normalized(), Vector3.UP)

	if ctrl:
		if not airborne:
			# rider body english: hold the target lean
			var g := 1.0 if n_ground == 2 else 0.55
			var tq := clampf(1500.0 * (lean_target - lean) - 380.0 * lean_rate, -760.0, 760.0) * g
			st.apply_torque(fwd * tq)
			# weight shift fore/aft: lean back pulls the front up towards a balance point
			# (wheelies / manuals) - go past it and you loop out; lean forward pushes the nose down
			var pitch_g := asin(clampf(fwd.dot(avg_normal), -1.0, 1.0))
			var pitch_rate := av.dot(right)
			if in_pitch > 0.05:
				var tp := clampf(1500.0 * (in_pitch * deg_to_rad(32.0) - pitch_g) - 160.0 * pitch_rate, -450.0, 950.0)
				st.apply_torque(right * tp)
			elif in_pitch < -0.05:
				st.apply_torque(right * in_pitch * 380.0)
			# pop load_t: rider drives the bike into the ground
			if in_pop:
				load_t = minf(load_t + dt, 0.4)
				st.apply_central_force(-avg_normal * 650.0)
		else:
			_air_control(st, fwd, right, up, lv, av)
		# pop on release
		if _pop_was and not in_pop:
			if since_ground < 0.15 and load_t > 0.04:
				var k := clampf(load_t / 0.3, 0.4, 1.0) * pop_strength
				var pdir := (avg_normal + Vector3.UP).normalized()
				st.apply_central_impulse(pdir * mass * 4.6 * k)
				st.apply_torque_impulse(right * 12.0 * k)
			load_t = 0.0
		if not in_pop:
			load_t = 0.0
		_pop_was = in_pop
		# lying on the ground for a while counts as a crash too
		if up.y < 0.25 and speed < 2.5 and n_ground == 0:
			_upside_t += dt
			if _upside_t > 1.2:
				_do_crash.call_deferred("Hit the ground")
		else:
			_upside_t = 0.0


func _air_control(st: PhysicsDirectBodyState3D, fwd: Vector3, right: Vector3, up: Vector3, lv: Vector3, av: Vector3) -> void:
	# All rider torques act about the bike's own axes, so laying the bike over
	# never turns a whip into an unwanted flip.
	var w := whip_strength
	var roll_rate := av.dot(fwd)
	var yaw_rate := av.dot(up)
	var pitch_rate := av.dot(right)
	# whip: throw the bike over on its side...
	var target_roll := in_whip * deg_to_rad(72.0)
	var t_roll := clampf(1250.0 * w * (target_roll - lean) - 190.0 * roll_rate, -1100.0 * w, 1100.0 * w)
	# ...and kick the rear out (bike yaws away from the direction of travel)
	var t_yaw := 0.0
	if absf(in_steer) > 0.2:
		t_yaw = -in_steer * 420.0                     # spins
		if absf(yaw_rate) > 9.0 and signf(yaw_rate) == signf(-in_steer):
			t_yaw = 0.0
	elif absf(yaw_off) < deg_to_rad(85.0):
		var target_y := -in_whip * deg_to_rad(42.0)
		t_yaw = clampf(520.0 * w * (target_y - yaw_off) - 75.0 * yaw_rate, -480.0 * w, 480.0 * w)
	else:
		t_yaw = -40.0 * yaw_rate
	# pitch: rider holds the nose along the flight path unless leaning for a flip
	var t_pitch := 0.0
	if absf(in_pitch) > 0.1:
		t_pitch = in_pitch * 480.0
	else:
		var pitch := asin(clampf(fwd.y, -1.0, 1.0))
		var path := asin(clampf(lv.normalized().y, -1.0, 1.0)) if lv.length() > 2.0 else 0.0
		var hold := clampf(absf(up.y) * 1.5, 0.0, 1.0)  # no attitude hold once upside down
		t_pitch = clampf(260.0 * (path * 0.7 - pitch) - 45.0 * pitch_rate, -300.0, 300.0) * hold
	st.apply_torque(fwd * t_roll + up * t_yaw + right * t_pitch)


func _on_body_shape_entered(_rid: RID, body: Node, _bsi: int, local_shape_index: int) -> void:
	if is_crashed or not (body is StaticBody3D):
		return
	var node := shape_owner_get_owner(shape_find_owner(local_shape_index))
	if node == _torso_shape or node == _head_shape:
		_do_crash.call_deferred("Hit the ground")


func _do_crash(reason: String) -> void:
	if is_crashed:
		return
	is_crashed = true
	_torso_shape.disabled = true
	_head_shape.disabled = true
	crashed.emit(reason)
	# the rider is gone: what is left is a light bike with a low centre of mass
	_set_rider_physics(false)
	rider.visible = false


func reset_to(xf: Transform3D) -> void:
	is_crashed = false
	_set_rider_physics(true)
	_torso_shape.disabled = false
	_head_shape.disabled = false
	rider.visible = true
	steer = 0.0
	lean_target = 0.0
	load_t = 0.0
	_upside_t = 0.0
	_pop_was = false
	var t := xf
	t.origin += Vector3.UP * (R + 0.08)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	global_transform = t
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


# =====================================================================  visuals

func _process(delta: float) -> void:
	for wi in 2:
		_spin[wi] = wrapf(_spin[wi] - _omega[wi] * delta, -TAU, TAU)
	if in_throttle > 0.05 and grounded[0] and not is_crashed:
		_crank -= _omega[0] * delta * 0.45
	var airborne := since_ground > 0.08 and not is_crashed
	# upper body: counter-rotates against whips in the air, leans with input on the ground
	var k := 1.0 - exp(-10.0 * delta)
	_vis_counter_roll = lerpf(_vis_counter_roll, -lean * 0.55 if airborne else 0.0, k)
	_vis_counter_yaw = lerpf(_vis_counter_yaw, -yaw_off * 0.45 if airborne and absf(yaw_off) < 1.4 else 0.0, k)
	_vis_body_lean = lerpf(_vis_body_lean, in_steer * 0.12 if not airborne else 0.0, k)
	_vis_pitch = lerpf(_vis_pitch, in_pitch, k)
	rider.crouch = lerpf(rider.crouch, clampf(load_t / 0.25, 0.0, 1.0) if in_pop else 0.0, 1.0 - exp(-14.0 * delta))
	rider.lean_fb = _vis_pitch
	rider.body_lean = _vis_body_lean
	rider.counter_roll = _vis_counter_roll
	rider.counter_yaw = _vis_counter_yaw
	rider.steer = steer
	rider.crank = _crank
	if rider.visible:
		rider.update_pose()
	_update_bike_visual()


func _build_visual() -> void:
	var orange := U.mat(Color(0.96, 0.40, 0.06), 0.45)
	var black := U.mat(Color(0.05, 0.05, 0.05), 0.9)
	var grey := U.mat(Color(0.55, 0.55, 0.58), 0.35)
	var dark := U.mat(Color(0.15, 0.15, 0.16), 0.6)
	var silver := U.mat(Color(0.80, 0.80, 0.82), 0.25)
	# front triangle: chunky down tube, sloping top tube, seat tube, head tube
	_tube(BB, HEAD_BOT, 0.038, orange)
	_tube(TT_REAR, HEAD_TOP - HEAD_AXIS * 0.03, 0.028, orange)
	_tube(BB, SEAT_CLUSTER, 0.03, orange)
	_tube(HEAD_BOT - HEAD_AXIS * 0.01, HEAD_TOP + HEAD_AXIS * 0.01, 0.04, orange)
	_tube(SEAT_CLUSTER, SEAT_TOP, 0.016, grey)
	# shock mount gusset on the down tube, pivot boss at the BB
	_tube(SHOCK_FRONT, DT_GUSSET, 0.022, orange)
	var boss := U.cyl(0.035, orange, 10)
	boss.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5).scaled_local(Vector3(1, 0.16, 1)), MAIN_PIVOT)
	add_child(boss)
	var saddle := U.box(Vector3(0.13, 0.05, 0.26), black)
	saddle.position = SEAT_TOP + Vector3(0, 0.02, -0.02)
	add_child(saddle)
	# rear end (updated every frame with suspension): 2 chainstays, 2 seatstays, 2 rocker plates
	for i in 4:
		var c := U.cyl(0.018 if i < 2 else 0.015, orange, 6)
		add_child(c)
		_stays.append(c)
	for i in 2:
		var p := U.box(Vector3(0.02, 1.0, 0.05), orange)
		add_child(p)
		_rocker.append(p)
	# rear shock: body (fixed to the frame end), shaft + spring (to the rocker)
	_shock_body = U.cyl(0.028, dark, 10)
	add_child(_shock_body)
	_shock_shaft = U.cyl(0.011, silver, 8)
	add_child(_shock_shaft)
	_shock_spring = U.cyl(0.024, orange, 10)
	add_child(_shock_spring)
	# suspension fork: crown, arch, 2 stanchions, 2 lowers
	for i in 2:
		var s := U.cyl(0.018, silver, 8)
		add_child(s)
		_fork.append(s)
	for i in 2:
		var l := U.cyl(0.025, black, 8)
		add_child(l)
		_fork.append(l)
	_crown = U.box(Vector3(0.17, 0.035, 0.05), dark)
	add_child(_crown)
	_arch = U.box(Vector3(0.15, 0.025, 0.03), black)
	add_child(_arch)
	# bars
	_steer_node = Node3D.new()
	_steer_node.position = HEAD_TOP
	add_child(_steer_node)
	var stem_end := HEAD_AXIS * 0.05 + Vector3(0, 0.01, -0.07)
	var stem := U.cyl(0.02, dark, 6)
	U.place_scaled(stem, Vector3.ZERO, stem_end)
	_steer_node.add_child(stem)
	var bar := U.cyl(0.014, dark, 6)
	U.place_scaled(bar, stem_end + Vector3(-0.39, 0.02, 0), stem_end + Vector3(0.39, 0.02, 0))
	_steer_node.add_child(bar)
	for sx: float in [-1.0, 1.0]:
		var grip := U.cyl(0.02, black, 6)
		U.place_scaled(grip, stem_end + Vector3(0.29 * sx, 0.02, 0), stem_end + Vector3(0.39 * sx, 0.02, 0))
		_steer_node.add_child(grip)
	# cranks
	_crank_node = Node3D.new()
	_crank_node.position = BB
	add_child(_crank_node)
	var ring := U.cyl(0.08, dark, 12)
	ring.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5).scaled_local(Vector3(1, 0.01, 1)), Vector3(0.06, 0, 0))
	_crank_node.add_child(ring)
	for sx: float in [-1.0, 1.0]:
		var arm := U.cyl(0.014, dark, 6)
		var tip := Vector3(0.13 * sx, 0, 0.17 * sx)
		U.place_scaled(arm, Vector3(0.07 * sx, 0, 0), tip)
		_crank_node.add_child(arm)
		var pedal := U.box(Vector3(0.09, 0.02, 0.08), dark)
		pedal.position = tip + Vector3(0.04 * sx, 0, 0)
		_crank_node.add_child(pedal)
	for wi in 2:
		_wheel[wi] = _make_wheel(black, grey, dark)


func _tube(a: Vector3, b: Vector3, r: float, m: Material) -> void:
	var c := U.cyl(r, m, 8)
	U.place_scaled(c, a, b)
	add_child(c)


func _make_wheel(tyre_m: Material, rim_m: Material, hub_m: Material) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var spin := Node3D.new()
	spin.name = "Spin"
	root.add_child(spin)
	var lay := Basis(Vector3.BACK, PI * 0.5)
	var tyre := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = R - 0.06
	tm.outer_radius = R
	tm.rings = 32
	tm.ring_segments = 10
	tyre.mesh = tm
	tyre.material_override = tyre_m
	tyre.transform = Transform3D(lay, Vector3.ZERO)
	spin.add_child(tyre)
	var rim := MeshInstance3D.new()
	var rm := TorusMesh.new()
	rm.inner_radius = R - 0.085
	rm.outer_radius = R - 0.055
	rm.rings = 32
	rm.ring_segments = 6
	rim.mesh = rm
	rim.material_override = rim_m
	rim.transform = Transform3D(lay, Vector3.ZERO)
	spin.add_child(rim)
	for k in 12:
		var a := TAU * k / 12.0
		var sp := U.cyl(0.004, rim_m, 4)
		var side := 0.025 if k % 2 == 0 else -0.025
		U.place_scaled(sp, Vector3(side, 0, 0), Vector3(0, sin(a), cos(a)) * (R - 0.08))
		spin.add_child(sp)
	var hub := U.cyl(0.03, hub_m, 8)
	hub.transform = Transform3D(lay.scaled_local(Vector3(1, 0.1, 1)), Vector3.ZERO)
	spin.add_child(hub)
	return root


func _update_bike_visual() -> void:
	# rear: the swingarm pivots at MAIN_PIVOT with a fixed length, so the axle follows an arc
	var hy: float = _hub_y[0]
	var dy := hy - MAIN_PIVOT.y
	var dz := sqrt(maxf(SWING_LEN * SWING_LEN - dy * dy, 0.01))
	var rear := Vector3(0, hy, MAIN_PIVOT.z + dz)
	var swing := atan2(dy, dz) - SWING_REST
	var front: Vector3 = HUB_FRONT + Vector3(0, _hub_y[1], 0)
	var sb := Basis(HEAD_AXIS, -steer)
	(_wheel[0] as Node3D).transform = Transform3D(Basis(), rear)
	(_wheel[1] as Node3D).transform = Transform3D(sb, front)
	(_wheel[0] as Node3D).get_node("Spin").transform = Transform3D(Basis(Vector3.RIGHT, _spin[0]), Vector3.ZERO)
	(_wheel[1] as Node3D).get_node("Spin").transform = Transform3D(Basis(Vector3.RIGHT, _spin[1]), Vector3.ZERO)
	_steer_node.basis = sb
	_crank_node.basis = Basis(Vector3.RIGHT, _crank)
	# rocker turns with the swingarm and drives the shock
	var rb := Basis(Vector3.RIGHT, -swing * ROCKER_RATIO)
	var rr: Vector3 = ROCKER_PIVOT + rb * ROCKER_REAR
	var rf: Vector3 = ROCKER_PIVOT + rb * ROCKER_FRONT
	for i in 2:
		var sx := -1.0 if i == 0 else 1.0
		U.place_scaled(_stays[i], MAIN_PIVOT + Vector3(0.045 * sx, 0, 0), rear + Vector3(0.07 * sx, 0, 0))
		U.place_scaled(_stays[i + 2], rear + Vector3(0.07 * sx, 0, 0), rr + Vector3(0.04 * sx, 0, 0))
		U.place_scaled(_rocker[i], rf + Vector3(0.04 * sx, 0, 0), rr + Vector3(0.04 * sx, 0, 0))
	var sdir := (rf - SHOCK_FRONT).normalized()
	var body_end := SHOCK_FRONT + sdir * SHOCK_BODY
	U.place_scaled(_shock_body, SHOCK_FRONT, body_end)
	U.place_scaled(_shock_shaft, body_end - sdir * 0.02, rf)
	U.place_scaled(_shock_spring, SHOCK_FRONT + sdir * 0.03, rf - sdir * 0.025)
	# suspension fork: lowers ride on the axle, stanchions come down from the crown and slide inside
	var crown := HEAD_TOP + sb * (HEAD_BOT - HEAD_TOP)
	var fdir := (crown - front).normalized()
	_crown.transform = Transform3D(sb * U.basis_from_y(HEAD_AXIS), crown - fdir * 0.01)
	for i in 2:
		var off := sb * Vector3(-0.065 if i == 0 else 0.065, 0, 0)
		U.place_scaled(_fork[i], crown + off, front + off + fdir * (FORK_LOWER - 0.06))
		U.place_scaled(_fork[i + 2], front + off - fdir * 0.02, front + off + fdir * FORK_LOWER)
	var arch_c := front + fdir * (FORK_LOWER - 0.03) + sb * Vector3(0, 0, -0.03)
	_arch.transform = Transform3D(sb * U.basis_from_y(fdir), arch_c)
