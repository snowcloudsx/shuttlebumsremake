class_name Bike
extends RigidBody3D
## Bike + rider as one rigid body. Two raycast wheels with suspension, a
## friction-circle tyre model, lean-to-steer balance, pop (bunny hop), and
## in-air rider torques for whips, spins and flips. When the rider's torso or
## head touches the ground the rider is thrown off as a ragdoll.

signal crashed(reason: String)
signal landed(compression_speed: float)

const TireDust := preload("res://scripts/tire_dust.gd")
const RideShadow := preload("res://scripts/ride_shadow.gd")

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

# ---- V10 visual model (visual only; physics still uses the raycast wheels above)
# assets/v10/v10.glb is baked (topped out, both wheels fully extended) with its hubs on
# HUB_REAR / HUB_FRONT in *model* space. The suspension tops out at _hub_y = -SUSP_DOWN, so the
# model is mounted V10_DROP lower in bike space; at ride sag (~-0.06) the fork/shock are ~20%
# into their travel and the lowers never slide out of the stanchions.
# Rig nodes: Frame, Swingarm/RearWheel/RearSpin, Steer/{ForkUpper, Bars, ForkLower/FrontWheel/FrontSpin}, Cranks/{PedalL, PedalR}
# Model credit: "Santa Cruz V10 DH bicycle" (Sketchfab, CC-BY), see CREDITS.md
const V10_SCENE := "res://assets/v10/v10.glb"
const V10_DROP := 0.10                                   # = SUSP_DOWN
# contact points below are in BIKE space (model space minus V10_DROP in y)
const V10_SWING_PIVOT := Vector3(0, -0.06, 0.18)
const V10_STEER_PIVOT := Vector3(0, 0.497, -0.284)
const V10_STEER_AXIS := Vector3(0, 0.871, 0.490)        # head-tube axis, ~29 deg rake
const V10_BB := Vector3(0, -0.10, 0.161)
const V10_CRANK_LEN := 0.169
const V10_GRIP_CENTER := Vector3(0, 0.56, -0.28)
const V10_GRIP_HALF := 0.33
const V10_SADDLE := Vector3(0, 0.42, 0.26)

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

const AIR_FLIP_RATE := 4.1             # rad/s at full pitch input
const AIR_SPIN_RATE := 3.4             # rad/s at full steer input
const AIR_WHIP_RATE := 4.4

# ---- drive
const POWER := 700.0
const DRIVE_MAX := 420.0
const BRAKE_F := 700.0
const CDA := 0.32

# ---- rider
const RIDER_MASS := 88.0
const RIDER_COM := Vector3(0, 0.60, 0.08)
const RIDER_INERTIA := Vector3(16, 11, 13)
const BIKE_MASS := 14.0
const BIKE_COM := Vector3(0, 0.12, 0.0)
const BIKE_INERTIA := Vector3(1.6, 1.4, 1.2)

# tunables (settings menu)
var steer_sensitivity := 1.0
var whip_strength := 1.0
var pop_strength := 1.0
var beta_whip := false

# ---- inputs (written by Main every frame)
var in_throttle := 0.0
var in_brake := 0.0
var in_steer := 0.0
var in_pitch := 0.0      # +1 = lean back (nose up)
var in_whip := 0.0
var in_rear_whip := 0.0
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
var peak_impact := 0.0     # highest suspension compression speed seen (m/s), for tests
var bottom_outs := 0
var contact_speed := Vector2.ZERO             # rear / front, metres per second
var contact_skid := Vector2.ZERO
var contact_position := [Vector3.ZERO, Vector3.ZERO]
var contact_roughness := 0.0
var landing_bottomed := false
var _landing_window := 0.0
var _landing_load := 0.0
var _landing_normal_speed := 0.0
var _landing_crouch := 0.0
var _bottomed := [false, false]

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
var terrain: Terrain
var _shadow: RideShadow
var _torso_shape: CollisionShape3D
var _head_shape: CollisionShape3D

# visual nodes (V10 rig)
var _v10: Node3D
var _swing: Node3D
var _rear_spin: Node3D
var _steer: Node3D
var _fork_lower: Node3D
var _front_spin: Node3D
var _cranks: Node3D
var _pedals := []
var _dust: TireDust
var _dust_contacts: Array[TireDust.Sample] = [TireDust.Sample.new(), TireDust.Sample.new()]
var _dust_landings: Array[TireDust.Sample] = [null, null]
var _dust_recorded_landings: Array[TireDust.Sample] = [null, null]
var _wheel_air := Vector2.ZERO
var _wheel_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)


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
	if terrain:   # contact-shadow quad; used whenever sun shadows are off (Graphics settings)
		_shadow = RideShadow.new()
		add_child(_shadow)
	_dust = TireDust.new()
	add_child(_dust)
	rider = Rider.new()
	add_child(rider)
	body_shape_entered.connect(_on_body_shape_entered)


func _eff_mass(inverse_mass: float, inverse_inertia: Basis, r: Vector3, dir: Vector3) -> float:
	var rc := r.cross(dir)
	return 1.0 / (inverse_mass + rc.dot(inverse_inertia * rc))


func _set_rider_physics(on: bool) -> void:
	mass = RIDER_MASS + BIKE_MASS if on else BIKE_MASS
	# while ridden, the hard wheel / frame shapes are only backstops for bottoming out: the tyre
	# model does the grip, so they must not add their own Coulomb friction (it would snag
	# the wheels on every hard compression). A riderless bike slides and tumbles with friction.
	if physics_material_override:
		physics_material_override.friction = 0.1 if on else 0.7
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
	var pel := Vector3(0, 0.70, 0.30)
	var neck := pel + Vector3(0, cos(0.84), -sin(0.84)) * 0.5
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
	var inverse_mass := st.inverse_mass
	var inverse_inertia := st.inverse_inertia_tensor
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
		# The beta front input steers the actual fork without the ground grip limit.
		if beta_whip:
			max_st = deg_to_rad(28.0)
			st_cmd = steer_cmd * max_st + in_whip * deg_to_rad(10.0)
		else:
			st_cmd = in_whip * deg_to_rad(12.0)
	steer = move_toward(steer, clampf(st_cmd, -max_st, max_st), dt * 5.0)

	# ---------------- wheels
	var n_ground := 0
	var nsum := Vector3.ZERO
	var compression_speed := 0.0
	var landing_start := ctrl and since_ground > 0.12
	var landing_contact := landing_start or _landing_window > 0.0
	var landing_load := 0.0
	var landing_normal_speed := 0.0
	var bottomed_on_landing := false
	var harsh_bottom_out := false
	contact_speed = Vector2.ZERO
	contact_skid = Vector2.ZERO
	# the tyre touches where the ground is perpendicular to the hub: cast along the last
	# ground normal, projected into the wheel plane (straight down on flat ground)
	var gn := avg_normal if since_ground < 0.25 else Vector3.UP
	var down_w := -(gn - right * gn.dot(right))
	down_w = down_w.normalized() if down_w.length_squared() > 0.01 else -up
	for wi in 2:
		var dust := _dust_contacts[wi]
		var previous_dust := dust.strength
		dust.strength = 0.0
		var front := wi == 1
		var hub: Vector3 = HUB_FRONT if front else HUB_REAR
		var origin := xf * (hub + Vector3(0, SUSP_UP, 0))
		_wheel_ray.from = origin
		_wheel_ray.to = origin + down_w * RAY_LEN
		var hit := space.intersect_ray(_wheel_ray)
		if hit.is_empty():
			grounded[wi] = false
			_wheel_air[wi] += dt
			_hub_y[wi] = move_toward(_hub_y[wi], -SUSP_DOWN, dt * 1.5)
			_omega[wi] *= 0.998
			if in_brake > 0.2 and ctrl and (not beta_whip or since_ground <= 0.08):
				_omega[wi] = move_toward(_omega[wi], 0.0, dt * 60.0)
			continue
		grounded[wi] = true
		var wheel_air := _wheel_air[wi]
		_wheel_air[wi] = 0.0
		n_ground += 1
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal
		nsum += n
		var d := origin.distance_to(p)
		var x := RAY_LEN - d
		_hub_y[wi] = SUSP_UP + R - d
		var vc := lv + av.cross(p - com)
		var x_dot := vc.dot(down_w)
		compression_speed = maxf(compression_speed, x_dot)
		var normal_speed := maxf(-vc.dot(n), 0.0)
		var matched_landing := 0.0
		var compression_damping := C_COMP
		if landing_contact:
			var grade := smoothstep(0.05, 0.40, -fwd.y)
			var alignment := smoothstep(0.65, 0.97, up.dot(n))
			var pitch_match := 1.0 - smoothstep(0.08, 0.40, absf(fwd.dot(n)))
			matched_landing = grade * alignment * pitch_match
			compression_damping += 500.0 * matched_landing * smoothstep(0.02, 0.13, x)
			landing_load = maxf(landing_load, normal_speed * lerpf(1.12, 0.72, matched_landing))
			landing_normal_speed = maxf(landing_normal_speed, normal_speed)
		var fs := K_SPRING * x + (compression_damping if x_dot > 0.0 else C_REB) * x_dot
		if x > 0.18:
			fs += 120000.0 * (x - 0.18)
		peak_impact = maxf(peak_impact, x_dot)
		var bo := x > 0.2
		if bo and not _bottomed[wi]:
			bottom_outs += 1
		if bo and landing_contact:
			bottomed_on_landing = true
			var peak_normal := maxf(_landing_normal_speed if _landing_window > 0.0 else 0.0, landing_normal_speed)
			landing_load = maxf(landing_load, peak_normal * 0.85 + 1.0)
			harsh_bottom_out = harsh_bottom_out or (peak_normal > lerpf(10.4, 14.0, matched_landing)
				and (matched_landing < 0.35 or absf(fwd.dot(n)) > 0.45))
		_bottomed[wi] = bo
		fs = maxf(fs, 0.0)
		# tyre frame
		var wdir := fwd.rotated(up.normalized(), -steer) if front else fwd
		var f := wdir - n * wdir.dot(n)
		if f.length_squared() < 1e-4:
			continue
		f = f.normalized()
		var s := f.cross(n)
		var v_lat := vc.dot(s)
		var v_long := vc.dot(f)
		# effective mass seen at the contact patch along each tyre direction (the body can roll
		# and pitch about its centre of mass, so this is far less than the full mass), shared by
		# both wheels: never remove more than that much slip velocity in one tick
		var r := p - com
		var stop_cap := absf(v_long) * 0.5 * _eff_mass(inverse_mass, inverse_inertia, r, f) / dt
		var f_long := 0.0
		if not front and ctrl and in_throttle > 0.0:
			f_long += in_throttle * minf(DRIVE_MAX, POWER / maxf(absf(v_long), 0.8))
		var brake := (in_brake * BRAKE_F * (0.45 if front else 0.55)) if ctrl else 0.0
		f_long -= signf(v_long) * minf(brake + CRR * fs, stop_cap)
		var lat_cap := absf(v_lat) * 0.5 * _eff_mass(inverse_mass, inverse_inertia, r, s) / dt
		var f_lat := clampf(-v_lat * K_LAT, -lat_cap, lat_cap)
		var fv := Vector2(f_lat, f_long)
		var fmax := MU * fs
		if fv.length() > fmax:
			fv = fv.normalized() * fmax
		st.apply_force(n * fs + s * fv.x + f * fv.y, p - xf.origin)
		var locked := brake > 0.0 and absf(f_long) >= fmax * 0.98
		_omega[wi] = 0.0 if locked else v_long / R
		if fs > 30.0:
			contact_position[wi] = p
			contact_speed[wi] = absf(v_long)
			var slip := absf(v_lat) + (absf(v_long) * 0.4 if locked else 0.0)
			contact_skid[wi] = smoothstep(0.15, 2.5, slip) * smoothstep(0.8, 5.0, absf(v_long))
		if ctrl and fs > 30.0:
			var surface := hit.collider as Terrain
			dust.dirt = surface.trail_surface(p) if surface else 1.0
			dust.point = p + n * 0.055
			dust.direction = (n * 0.33 - f * signf(v_long) + s * clampf(v_lat * 0.34, -0.75, 0.75)).normalized()
			var side_load := smoothstep(0.22, 0.85, absf(fv.x) / maxf(fmax, 1.0))
			var pressure := smoothstep(100.0, 920.0, fs)
			var carve := smoothstep(0.11, 0.57, absf(lean)) * smoothstep(0.18, 0.75, absf(steer_cmd))
			var scrub := maxf(maxf(side_load * 0.84, carve * 0.60), maxf(contact_skid[wi], in_brake * 0.55))
			dust.strength = smoothstep(2.2, 12.0, absf(v_long)) * pressure * scrub
			if wi == 1:
				dust.strength *= 0.66
			if absf(v_long) > 2.2:
				dust.strength = maxf(dust.strength, previous_dust * exp(-11.0 * dt))
			if wheel_air > 0.11 and normal_speed > 0.7:
				var landing := dust.copy()
				landing.direction = (n * 0.68 - f * signf(v_long) * 0.48).normalized()
				landing.strength = lerpf(0.28, 1.0, smoothstep(0.7, 10.5, normal_speed))
				_dust_landings[wi] = landing
				_dust_recorded_landings[wi] = landing

	contact_roughness = smoothstep(0.35, 3.0, compression_speed)
	avg_normal = (nsum / float(n_ground)).normalized() if n_ground > 0 else Vector3.UP
	if landing_start and n_ground > 0 and _landing_window <= 0.0 and landing_load > 0.8:
		_landing_window = 0.065
		_landing_load = 0.0
		_landing_normal_speed = 0.0
		landing_bottomed = false
	if _landing_window > 0.0:
		_landing_load = maxf(_landing_load, landing_load)
		_landing_normal_speed = maxf(_landing_normal_speed, landing_normal_speed)
		landing_bottomed = landing_bottomed or bottomed_on_landing
		_landing_crouch = maxf(_landing_crouch, smoothstep(0.8, 9.0, _landing_load))
		_landing_window -= dt
		if _landing_window <= 0.0 or harsh_bottom_out:
			_landing_window = 0.0
			landed.emit(_landing_load)
	if ctrl and harsh_bottom_out:
		_do_crash.call_deferred("Hard landing")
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


func air_pitch_input() -> float:
	if beta_whip:
		return clampf(in_brake - in_throttle + in_pitch * 0.55, -1.0, 1.0)
	return in_pitch


func _air_control(st: PhysicsDirectBodyState3D, fwd: Vector3, right: Vector3, up: Vector3, lv: Vector3, av: Vector3) -> void:
	# The sticks request angular speed. Bounded torque builds momentum into a trick
	# and actively slows it when the player eases off or changes direction.
	var pitch_command := air_pitch_input()
	var pitch_input := signf(pitch_command) * smoothstep(0.1, 1.0, absf(pitch_command))
	var spin_mix := smoothstep(0.2, 0.45, absf(in_steer))
	var spin_input := signf(in_steer) * smoothstep(0.2, 1.0, absf(in_steer))
	var settle_beta := beta_whip and maxf(absf(in_steer), maxf(absf(in_whip), absf(in_rear_whip))) < 0.10
	var wanted_roll := in_whip * deg_to_rad(68.0)
	var wanted_yaw := -in_whip * deg_to_rad(40.0)
	if beta_whip:
		# Front and rear can countersteer or work together. Holding them on
		# opposite sides deliberately blends into the normal capped spin.
		wanted_roll += deg_to_rad(in_rear_whip * 55.0 - in_steer * 13.0)
		wanted_yaw += deg_to_rad(in_rear_whip * 48.0 - in_steer * 18.0)
		wanted_roll = clampf(wanted_roll, -deg_to_rad(72.0), deg_to_rad(72.0))
		wanted_yaw = clampf(wanted_yaw, -deg_to_rad(65.0), deg_to_rad(65.0))
		spin_mix = smoothstep(0.65, 0.98, -in_steer * in_rear_whip)
	var pitch := asin(clampf(fwd.y, -1.0, 1.0))
	var path := asin(clampf(lv.normalized().y, -1.0, 1.0)) if lv.length() > 2.0 else 0.0
	var upright := smoothstep(-0.05, 0.35, up.y)
	var hold_pitch := clampf((path * 0.7 - pitch) * 4.5, -1.9, 1.9) * upright
	var pitch_goal := lerpf(hold_pitch, pitch_input * AIR_FLIP_RATE,
		smoothstep(0.1, 0.35, absf(pitch_command)))

	# Fade angle-based assistance through a flip. The projected vertical is
	# degenerate when the nose points straight up or down, but rate damping is valid there.
	var level_up := Vector3.UP - fwd * fwd.y
	var whip_assist := upright * smoothstep(0.12, 0.5, level_up.length())
	var flip_blend := smoothstep(0.2, 0.65, absf(pitch_command))
	whip_assist *= 1.0 - flip_blend * (0.45 if beta_whip else 1.0)
	var roll_goal := 0.0
	if level_up.length_squared() > 0.01:
		var roll := level_up.normalized().signed_angle_to(up, fwd)
		roll_goal = clampf((wanted_roll - roll) * 8.0 * whip_strength,
			-AIR_WHIP_RATE, AIR_WHIP_RATE) * whip_assist
	var yaw_goal := 0.0
	if absf(yaw_off) < deg_to_rad(85.0):
		var yaw_gain := 8.0 if settle_beta else 6.0
		yaw_goal = clampf((wanted_yaw - yaw_off) * yaw_gain * whip_strength, -3.0, 3.0) * whip_assist
	yaw_goal = lerpf(yaw_goal, -spin_input * AIR_SPIN_RATE, spin_mix)

	var goal := Vector3(pitch_goal, yaw_goal, roll_goal).limit_length(4.7)
	var t_pitch := clampf((goal.x - av.dot(right)) * 155.0, -235.0, 235.0)
	var yaw_torque := 192.0 if settle_beta else 150.0
	var t_yaw := clampf((goal.y - av.dot(up)) * (132.0 if settle_beta else 105.0), -yaw_torque, yaw_torque)
	var t_roll := clampf((goal.z - av.dot(fwd)) * 180.0, -365.0, 365.0)
	st.apply_torque(right * t_pitch + up * t_yaw + fwd * t_roll)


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


func reset_to(xf: Transform3D, initial_velocity := Vector3.ZERO) -> void:
	is_crashed = false
	_set_rider_physics(true)
	_torso_shape.disabled = false
	_head_shape.disabled = false
	rider.visible = true
	steer = 0.0
	speed = 0.0
	fwd_speed = 0.0
	air_time = 0.0
	since_ground = 0.0
	contact_speed = Vector2.ZERO
	contact_skid = Vector2.ZERO
	contact_roughness = 0.0
	_landing_window = 0.0
	_landing_load = 0.0
	_landing_normal_speed = 0.0
	_landing_crouch = 0.0
	landing_bottomed = false
	_omega = [0.0, 0.0]
	lean_target = 0.0
	load_t = 0.0
	_upside_t = 0.0
	_pop_was = false
	_wheel_air = Vector2.ZERO
	for wi in 2:
		_dust_contacts[wi].strength = 0.0
		_dust_landings[wi] = null
		_dust_recorded_landings[wi] = null
	_dust.clear()
	var t := xf
	t.origin += Vector3.UP * (R + 0.08)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, initial_velocity)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	global_transform = t
	linear_velocity = initial_velocity
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


# =====================================================================  visuals

func suspension_travel() -> Vector2:
	return (Vector2(_hub_y[1], _hub_y[0]) + Vector2.ONE * SUSP_DOWN) / (SUSP_UP + SUSP_DOWN)


func rear_wheel_rate() -> float:
	return _omega[0]


func replay_parts() -> Array[Node3D]:
	return [_swing, _rear_spin, _steer, _fork_lower, _front_spin, _cranks, _pedals[0], _pedals[1]]


func warmup_dust() -> void:
	_dust.warmup(global_position + Vector3.UP * 0.38)


func capture_dust() -> TireDust.Frame:
	var frame := TireDust.Frame.new()
	for wi in 2:
		frame.contacts.append(_dust_contacts[wi].copy())
		frame.landings.append(_dust_recorded_landings[wi])
		_dust_recorded_landings[wi] = null
	return frame


func _process(delta: float) -> void:
	if freeze:
		_dust.show_contacts(_dust_contacts, false)
		return
	for wi in 2:
		_spin[wi] = wrapf(_spin[wi] - _omega[wi] * delta, -TAU, TAU)
		if not freeze:
			_dust.burst(wi, _dust_landings[wi])
		_dust_landings[wi] = null
	_dust.show_contacts(_dust_contacts, not freeze and not is_crashed)
	if _shadow:
		_update_shadow()
	if in_throttle > 0.05 and grounded[0] and not is_crashed:
		_crank -= _omega[0] * delta * 0.45
	var airborne := since_ground > 0.08 and not is_crashed
	# The rider stays closer to upright as the bike tips and swings through a whip.
	# Fade that counter-motion through vertical and inverted tricks.
	var k := 1.0 - exp(-12.0 * delta)
	var whip_pose := 0.0
	if airborne:
		whip_pose = smoothstep(0.04, 0.40, global_basis.y.y)
		whip_pose *= 1.0 - smoothstep(0.52, 0.93, absf(global_basis.z.y))
	var roll := clampf(-lean * 0.79, -0.82, 0.82) * whip_pose
	var yaw_pose := 1.0 - smoothstep(0.82, 1.56, absf(yaw_off))
	var yaw := clampf(-yaw_off * 0.67, -0.53, 0.53) * whip_pose * yaw_pose
	_vis_counter_roll = lerpf(_vis_counter_roll, roll, k)
	_vis_counter_yaw = lerpf(_vis_counter_yaw, yaw, k)
	_vis_body_lean = lerpf(_vis_body_lean, in_steer * 0.12 if not airborne else 0.0, k)
	_vis_pitch = lerpf(_vis_pitch, air_pitch_input() if airborne else in_pitch, k)
	_landing_crouch *= exp(-5.5 * delta)
	var pop_crouch := clampf(load_t / 0.25, 0.0, 1.0) if in_pop else 0.0
	rider.crouch = lerpf(rider.crouch, maxf(pop_crouch, _landing_crouch), 1.0 - exp(-22.0 * delta))
	rider.lean_fb = _vis_pitch
	rider.body_lean = _vis_body_lean
	rider.counter_roll = _vis_counter_roll
	rider.counter_yaw = _vis_counter_yaw
	rider.hip_shift = lerpf(rider.hip_shift, clampf(_vis_counter_roll * 0.16, -0.12, 0.12), k)
	var extension := smoothstep(0.08, 0.30, since_ground) * (1.0 - pop_crouch) if airborne else 0.0
	rider.air_extension = lerpf(rider.air_extension, extension * maxf(whip_pose, 0.25), k)
	rider.steer = steer
	rider.crank = _crank
	if rider.visible:
		rider.update_pose()
	_update_bike_visual()


func _update_shadow() -> void:
	var pose := get_global_transform_interpolated()
	var position := pose.origin
	var ground := terrain.get_height(position.x, position.z)
	var normal := Vector3.UP
	if grounded[0] or grounded[1]:
		var patch: Vector3 = contact_position[0 if grounded[0] else 1]
		normal = avg_normal
		ground = patch.y - ((position.x - patch.x) * normal.x + (position.z - patch.z) * normal.z) / maxf(normal.y, 0.25)
	_shadow.place_shadow(position, ground, normal, -pose.basis.z)


## Graphics settings: show the cheap contact shadow only when sun shadows are off.
func set_contact_shadow(on: bool) -> void:
	if _shadow:
		_shadow.enabled = on
		if not on:
			_shadow.visible = false


func _build_visual() -> void:
	_v10 = (load(V10_SCENE) as PackedScene).instantiate()
	add_child(_v10)
	_v10.position = Vector3(0, -V10_DROP, 0)
	_swing = _v10.get_node("Swingarm")
	_rear_spin = _v10.get_node("Swingarm/RearWheel/RearSpin")
	_steer = _v10.get_node("Steer")
	_fork_lower = _v10.get_node("Steer/ForkLower")
	_front_spin = _v10.get_node("Steer/ForkLower/FrontWheel/FrontSpin")
	_cranks = _v10.get_node("Cranks")
	_pedals = [_v10.get_node("Cranks/PedalL"), _v10.get_node("Cranks/PedalR")]
	for mi: MeshInstance3D in _v10.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	if OS.has_feature("web"):
		_batch_static_rig_parts()
	GarageLook.apply_all(self)


# ------------------------------------------------------------------ Garage paint

const PAINT_SHADER := preload("res://scripts/garage_paint.gdshader")
## V10 material -> stock hue of its paint (frame red; fork/shock orange accents)
const PAINTABLE := {"M_Frame": 0.0, "M_Fox40_1": 0.08, "M_FoxDHX2": 0.08}
var _paint := {}          # material name -> ShaderMaterial


## Garage bike look: frame paint / dark accents / decals / fork accents and finish.
## Works on the imported parts and on the web build's batched meshes alike.
func apply_paint(look: Dictionary) -> void:
	if _v10 == null:
		return
	var finish: float = GarageLook.FINISH_ROUGH[clampi(int(look.get("finish", 0)), 0, 3)]
	for mi: MeshInstance3D in _v10.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(i)
			if base == null and mi.get_surface_override_material(i) == null:
				continue
			var name_key := base.resource_name if base else ""
			if not PAINTABLE.has(name_key):
				continue
			var sm := _paint_material(name_key, base as StandardMaterial3D)
			var frame := name_key == "M_Frame"
			var custom := false
			if frame:
				sm.set_shader_parameter("swap_paint", bool(look["frame_on"]))
				sm.set_shader_parameter("paint", GarageLook.col(look, "frame"))
				sm.set_shader_parameter("swap_dark", bool(look["accent_on"]))
				sm.set_shader_parameter("dark", GarageLook.col(look, "accent"))
				sm.set_shader_parameter("swap_light", bool(look["decal_on"]))
				sm.set_shader_parameter("light", GarageLook.col(look, "decal"))
				sm.set_shader_parameter("finish", finish)
				custom = bool(look["frame_on"]) or bool(look["accent_on"]) or bool(look["decal_on"]) or finish >= 0.0
			else:
				sm.set_shader_parameter("swap_paint", bool(look["fork_on"]))
				sm.set_shader_parameter("paint", GarageLook.col(look, "fork"))
				custom = bool(look["fork_on"])
			mi.set_surface_override_material(i, sm if custom else null)


func _paint_material(key: String, base: StandardMaterial3D) -> ShaderMaterial:
	if _paint.has(key):
		return _paint[key]
	var sm := ShaderMaterial.new()
	sm.shader = PAINT_SHADER
	if base:
		sm.set_shader_parameter("albedo_tex", base.albedo_texture)
		sm.set_shader_parameter("albedo_color", base.albedo_color)
		sm.set_shader_parameter("has_mr", base.roughness_texture != null)
		sm.set_shader_parameter("mr_tex", base.roughness_texture)
		sm.set_shader_parameter("metallic_value", base.metallic)
		sm.set_shader_parameter("roughness_value", base.roughness)
		sm.set_shader_parameter("has_normal", base.normal_enabled and base.normal_texture != null)
		sm.set_shader_parameter("normal_tex", base.normal_texture)
		sm.set_shader_parameter("normal_depth", base.normal_scale)
	sm.set_shader_parameter("ref_hue", PAINTABLE[key])
	_paint[key] = sm
	return sm


## Submit one surface per material and moving rig part instead of submitting
## each spoke, fastener and component separately in WebGL.
func _batch_static_rig_parts() -> void:
	var anchors := replay_parts()
	anchors.append(_v10)
	var groups := {}
	for source: MeshInstance3D in _v10.find_children("*", "MeshInstance3D", true, false):
		if not source.mesh is ArrayMesh or source.skin != null:
			continue
		var anchor: Node3D = source.get_parent_node_3d()
		while anchor not in anchors:
			anchor = anchor.get_parent_node_3d()
		var relative := anchor.global_transform.affine_inverse() * source.global_transform
		if relative.basis.determinant() <= 0.0:
			continue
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
	for anchor: Node3D in groups:
		var combined := ArrayMesh.new()
		for surface: SurfaceTool in groups[anchor].values():
			surface.commit(combined)
		var instance := MeshInstance3D.new()
		instance.mesh = combined
		anchor.add_child(instance)


func _update_bike_visual() -> void:
	# work in model space (bike space + V10_DROP); travel 0 = topped out
	var drop := Vector3(0, V10_DROP, 0)
	var tr_r: float = _hub_y[0] + V10_DROP
	var tr_f: float = _hub_y[1] + V10_DROP
	# rear: swingarm swings about the pivot so the axle sits at the physics hub height
	var piv := V10_SWING_PIVOT + drop
	var arm := HUB_REAR - piv
	var arm_len := Vector2(arm.y, arm.z).length()
	var rest := atan2(arm.y, arm.z)
	var want := asin(clampf((HUB_REAR.y + tr_r - piv.y) / arm_len, -1.0, 1.0))
	_swing.basis = Basis(Vector3.RIGHT, -(want - rest))
	_rear_spin.basis = Basis(Vector3.RIGHT, _spin[0])
	# front: steer about the V10 head axis; lowers + wheel slide along it with fork travel
	_steer.basis = Basis(V10_STEER_AXIS.normalized(), -steer)
	_fork_lower.position = (HUB_FRONT - (V10_STEER_PIVOT + drop)) + V10_STEER_AXIS * (maxf(tr_f, 0.0) / V10_STEER_AXIS.y)
	_front_spin.basis = Basis(Vector3.RIGHT, _spin[1])
	# cranks (same phase as Rider._pedal); pedals stay level
	_cranks.basis = Basis(Vector3.RIGHT, _crank + PI)
	for p: Node3D in _pedals:
		p.basis = Basis(Vector3.RIGHT, -(_crank + PI))
