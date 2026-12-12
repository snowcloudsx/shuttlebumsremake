class_name Bike
extends RigidBody3D
## The bike and rider, simulated as ONE rigid body (the rider's weight is part of its mass).
##
## How it rides:
##   - Two invisible raycast "wheels" look down from the hubs. Where they hit the ground, a
##     spring + damper (the suspension) pushes up, and a tyre model (grip limited to MU x load,
##     the "friction circle") pushes sideways and along the ground. See _wheel().
##   - It balances like a real bike: the rider asks for a lean, and the fork steers into the
##     fall to get there. See _update_lean_target() and _update_fork().
##   - The rider adds torques: holding the lean on the ground, wheelies and manuals, the pop
##     (bunny hop), and in the air whips, spins and flips. See _ride_control() and _air_control().
##   - If the rider's torso or head shape touches the ground, they crash (_do_crash) and the
##     bike carries on as a light riderless body while Main shows a ragdoll.
##
## The physics runs in _integrate_forces, 120 times a second (Project Settings > Physics).
## Main writes the in_* inputs before each tick.
##
## Other files:
##   bike.tscn                 the node: collision shapes + the V10 model (open it in the editor)
##   bike_model.gd             poses the visible V10 model to match the physics
##   bike_paint.gd             Garage paint jobs
##   ../rider/rider_motion.gd  moves the rider's body on the bike (visual)
##   ../rider/rider.gd         the rider's skeleton and skin

signal crashed(reason: String)
signal landed(compression_speed: float)

const TireDust := preload("res://src/bike/tire_dust.gd")
const RideShadow := preload("res://src/bike/ride_shadow.gd")


# =================================================================================  tuning

# ---- geometry. Bike space: origin halfway between the axles, -Z is forward, metres.
const R := 0.36                                       # wheel radius
const HUB_REAR := Vector3(0, 0, 0.58)
const HUB_FRONT := Vector3(0, 0, -0.62)
const WHEELBASE := 1.2
const HEAD_AXIS := Vector3(0, 0.906, 0.423)           # head tube, 25 deg rake, points up/back
const HEAD_BOT := Vector3(0, 0.0, -0.62) + Vector3(0, 0.906, 0.423) * 0.44
const HEAD_TOP := Vector3(0, 0.0, -0.62) + Vector3(0, 0.906, 0.423) * 0.58
const BB := Vector3(0, -0.03, 0.06)                   # bottom bracket
const SEAT_TOP := Vector3(0, 0.62, 0.30)
const SEAT_CLUSTER := Vector3(0, 0.45, 0.24)

# ---- suspension (per wheel; the Garage multiplies these, see apply_suspension)
const SUSP_UP := 0.12                 # travel above the ride height
const SUSP_DOWN := 0.10               # travel below it (fully extended)
const RAY_LEN := SUSP_UP + SUSP_DOWN + R
const K_SPRING := 12000.0             # N/m
const C_COMP := 750.0                 # compression damping, N per m/s
const C_REB := 950.0                  # rebound damping
const K_BOTTOM := 120000.0            # bottom-out bumper, past BOTTOM_X of travel
const BOTTOM_X := 0.18

# ---- tyres and steering
const K_LAT := 3200.0                 # sideways tyre stiffness, N per m/s of sideways slip
const MU := 1.05                      # grip: most force a tyre gives = MU x its load
const CRR := 0.015                    # rolling resistance
const LEAN_FLAT := 36.0               # deg, most lean on flat ground (the grip limit with margin)
const LEAN_MAX := 85.0                # deg, most lean on the steepest berm walls (the bank adds to LEAN_FLAT)
const LEAN_IN_RATE := 3.4             # rad/s the asked-for lean moves (how quick the turn-in is)
const TURN_MATCH := 0.35              # extra steer per rad of (asked lean - lean the real turn needs)
const CS_GAIN := 0.8                  # countersteer per rad of the rear stepping out
# "Shlarp": steer + lean the body into a turn at speed to lay the bike past its grip; the rear
# steps out and scrubs speed, and the bike stands back up when you let go.
const SLIDE_EXTRA := 28.0             # deg past the grip limit a shlarp lays the bike
const SLIDE_LEAN := 85.0              # deg, most a shlarp lays it over
const SLIDE_MIN_SPEED := 6.0          # m/s
const SLIDE_RETURN := 1.1             # /s: how fast the slide fades once you let go (~0.9 s)
const SLIDE_LIFT_RATE := 0.8          # rad/s the bike is lifted back up out of a shlarp

# ---- in the air
const AIR_FLIP_RATE := 4.1            # rad/s at full pitch input
const AIR_SPIN_RATE := 3.4            # rad/s at full steer input
const AIR_WHIP_RATE := 4.4            # rad/s rolling out into a whip
const AIR_WHIP_RETURN_RATE := 2.4     # rad/s rolling back to straight after one
const AIR_YAW_RETURN_RATE := 1.85     # rad/s yawing back (out: 3.0)
const AIR_FORK_WHIP := 25.0           # deg the fork turns into a whip (looks right)
const AIR_FORK_PULLBACK := 18.0       # deg it turns the other way on the pullback
const WHIP_ROLL_PER_LAY := 68.0 / 39.0   # bike roll per degree of the body pose's lay-over

# ---- landing a whip crossed up: for LAND_ASSIST_TIME after landing from the air, the tyres
# scrub instead of biting (sideways grip x LAND_SCRUB), the landing can't lever the bike over,
# and the rider swings it straight. Off for landings crossed more than ~55 deg.
const LAND_ASSIST_TIME := 0.45
const LAND_SCRUB := 0.6
const LAND_ROLL_ABSORB := 0.85
const LAND_YAW_GAIN := 260.0
const LAND_YAW_DAMP := 40.0
const LAND_YAW_MAX := 520.0

# ---- pedalling, brakes, air drag
const POWER := 700.0                  # W
const DRIVE_MAX := 420.0              # N, most drive force (at low speed)
const BRAKE_F := 700.0                # N, full brakes (shared front / rear)
const CDA := 0.32                     # air drag

# ---- mass. Ridden: bike + rider; crashed: the bike alone (see _set_rider_physics).
const RIDER_MASS := 88.0
const RIDER_COM := Vector3(0, 0.60, 0.08)
const RIDER_INERTIA := Vector3(16, 11, 13)
const BIKE_MASS := 14.0
const BIKE_COM := Vector3(0, 0.12, 0.0)
const BIKE_INERTIA := Vector3(1.6, 1.4, 1.2)
const RIDERLESS_SCALE := BIKE_MASS / (BIKE_MASS + RIDER_MASS)   # suspension rates once the rider is off

# ---- wheelies and manuals (see _manual)
const MANUAL_LIFT_RATE := 1.5         # rad/s nose-up rate asked for low down
const MANUAL_TOP_RATE := 0.35         # rad/s near and past the balance point (slow, catchable loop-out)
const MANUAL_RATE_GAIN := 700.0       # N·m per rad/s of rate error
const MANUAL_SAVE_TQ := 260.0         # most the rider can hold back a nose that rises too fast
const MANUAL_DAMP := 170.0            # N·m per rad/s, passive, while the front is up


# =================================================================================  settings

# Settings menu
var steer_sensitivity := 1.0
var whip_strength := 1.0
var pop_strength := 1.0
var beta_whip := false                # the alternative air controls (Settings > Controls)

# Garage suspension tuning, per wheel (0 = rear shock, 1 = fork): multipliers on the stock
# spring, compression / rebound damping and bottom-out resistance. Set by apply_suspension.
var susp_spring := PackedFloat32Array([1.0, 1.0])
var susp_comp := PackedFloat32Array([1.0, 1.0])
var susp_reb := PackedFloat32Array([1.0, 1.0])
var susp_bottom := PackedFloat32Array([1.0, 1.0])
## How hard a bottomed-out landing can be before it throws you off (x the stock limit): a firmer
## spring and more bottom-out resistance take more, a soft setup less.
var susp_capacity := PackedFloat32Array([1.0, 1.0])


# =================================================================================  inputs
# Written by Main (src/game/main.gd) before every physics tick.

var in_throttle := 0.0      # 0..1
var in_brake := 0.0         # 0..1
var in_steer := 0.0         # -1 (left) .. 1 (right)
var in_pitch := 0.0         # +1 = lean back (nose up)
var in_whip := 0.0          # -1..1, body lean / whip
var in_rear_whip := 0.0     # -1..1, rear whip (beta air controls)
var in_pop := false
var in_tailwhip := false


# =================================================================================  state
# Read by the HUD, cameras, sounds, replays and tests.

var is_crashed := false
var steer := 0.0            # fork angle, rad
var lean := 0.0             # roll, rad
var lean_target := 0.0      # the lean the rider is asking for
## 0..1: how far into a shlarp (see SLIDE_EXTRA). Read by the body pose and dust.
var slide := 0.0
var yaw_off := 0.0          # how far the bike points away from where it's going, rad
var speed := 0.0            # m/s
var fwd_speed := 0.0        # m/s along the bike (negative rolling backwards)
var grounded := [false, false]       # rear, front tyre touching
var since_ground := 0.0     # s since either tyre last touched (> 0.08 counts as in the air)
var air_time := 0.0
var load_t := 0.0           # s the pop has been held (preload)
var avg_normal := Vector3.UP         # ground normal under the tyres
var landing_crouch := 0.0   # 0..1 how hard the rider is soaking up a landing (fades out)
var landing_bottomed := false
var peak_impact := 0.0      # highest suspension compression speed seen (m/s), for tests
var bottom_outs := 0
var contact_speed := Vector2.ZERO    # rear / front tyre speed along the ground, m/s
var contact_skid := Vector2.ZERO     # rear / front 0..1 how much each tyre is skidding
var contact_position := [Vector3.ZERO, Vector3.ZERO]
var contact_roughness := 0.0

var terrain: Terrain        # set by Main
var rider: Rider            # the rider's skeleton + skin (child node)
var rider_motion: RiderMotion        # moves the rider's body on the bike
var model: BikeModel        # the visible V10


# ---- internal
var _hub_y := [0.0, 0.0]             # hub height relative to the ride height, m (rear, front)
var _omega := [0.0, 0.0]             # wheel spin rate, rad/s
var _wheel_air := Vector2.ZERO       # s each wheel has been off the ground
var _bottomed := [false, false]
var _prev_lv := Vector3.ZERO
var _turn_lean := 0.0       # the lean the bike's actual turn needs (from its sideways acceleration)
var _whip_pitch_lock := INF # world pitch held while a whip swings back (INF = not holding)
var _pop_was := false
var _upside_t := 0.0
var _land_assist := 0.0     # > 0: seconds of crossed-up landing help left; -1: armed for the next touchdown
var _land_k := 0.0
var _landing_window := 0.0  # a landing is measured over a few ticks, then `landed` is emitted
var _landing_load := 0.0
var _landing_normal_speed := 0.0
# Values from the tick before, so each rendered frame can blend between the last two ticks (like
# Godot does for the body itself). Without this, above 120 fps the bars and fork moved in steps.
var _ip_steer := 0.0
var _ip_hub := [0.0, 0.0]

var _torso_shape: CollisionShape3D
var _head_shape: CollisionShape3D
var _shadow: RideShadow
var _dust: TireDust
var _dust_contacts: Array[TireDust.Sample] = [TireDust.Sample.new(), TireDust.Sample.new()]
var _dust_landings: Array[TireDust.Sample] = [null, null]
var _dust_recorded_landings: Array[TireDust.Sample] = [null, null]
var _wheel_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)


# =================================================================================  setup

## Builds this node's contents. Called once by Main during loading (src/game/main.gd), after
## the fields it needs are set: this node sits Disabled in main.tscn until then.
func setup() -> void:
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
	if has_node("TorsoShape"):    # bike.tscn has the shapes (made by _build_shapes, saved)
		_torso_shape = $TorsoShape
		_head_shape = $HeadShape
	else:
		_build_shapes()
	model = BikeModel.new(self)
	GarageLook.apply_all(self)
	if terrain:   # contact-shadow quad; used whenever sun shadows are off (Graphics settings)
		_shadow = RideShadow.new()
		add_child(_shadow)
	_dust = TireDust.new()
	add_child(_dust)
	rider = Rider.new()
	add_child(rider)
	rider_motion = RiderMotion.new(self)
	body_shape_entered.connect(_on_body_shape_entered)


## The collision shapes: frame box, two wheel discs, and the rider's torso and head (touching
## the ground with those is a crash). bike.tscn holds a saved copy of these; change both.
func _build_shapes() -> void:
	var frame := CollisionShape3D.new()
	frame.name = "FrameShape"
	var fb := BoxShape3D.new()
	fb.size = Vector3(0.1, 0.4, 0.85)
	frame.shape = fb
	frame.position = Vector3(0, 0.28, -0.05)
	add_child(frame)
	for hub: Vector3 in [HUB_REAR, HUB_FRONT]:
		var wc := CollisionShape3D.new()
		wc.name = "RearWheelShape" if hub == HUB_REAR else "FrontWheelShape"
		var cy := CylinderShape3D.new()
		# well inside the 0.36 m tyre: laid over (berm carves, shlarps) the rim must not touch
		# down before the tyre does, or it lifts the tyres off and the bike spins on its hubs
		cy.radius = 0.21
		cy.height = 0.07
		wc.shape = cy
		wc.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), hub)
		add_child(wc)
	_torso_shape = CollisionShape3D.new()
	_torso_shape.name = "TorsoShape"
	var cap := CapsuleShape3D.new()
	cap.radius = 0.15
	cap.height = 0.75
	_torso_shape.shape = cap
	var pel := Vector3(0, 0.70, 0.30)
	var neck := pel + Vector3(0, cos(0.84), -sin(0.84)) * 0.5
	U.place(_torso_shape, pel, neck)
	add_child(_torso_shape)
	_head_shape = CollisionShape3D.new()
	_head_shape.name = "HeadShape"
	var sp := SphereShape3D.new()
	sp.radius = 0.13
	_head_shape.shape = sp
	_head_shape.position = neck + (neck - pel).normalized() * 0.19
	add_child(_head_shape)


## Ridden: bike + rider mass, centre of mass and inertia. Crashed: the light bike alone.
func _set_rider_physics(on: bool) -> void:
	mass = RIDER_MASS + BIKE_MASS if on else BIKE_MASS
	# while ridden, the hard wheel / frame shapes are only backstops for bottoming out: the tyre
	# model does the grip, so they must not add their own friction (it would snag the wheels on
	# every hard compression). A riderless bike slides and tumbles with friction.
	if physics_material_override:
		physics_material_override.friction = 0.1 if on else 0.45
	center_of_mass = RIDER_COM if on else BIKE_COM
	inertia = RIDER_INERTIA if on else BIKE_INERTIA


## Garage suspension settings (GarageLook): "shock_" / "fork_" + spring, comp, reb, bottom, in %.
func apply_suspension(look: Dictionary) -> void:
	for wi in 2:
		var p := "fork_" if wi == 1 else "shock_"
		susp_spring[wi] = clampf(float(look.get(p + "spring", 100)) / 100.0, 0.5, 2.0)
		susp_comp[wi] = clampf(float(look.get(p + "comp", 100)) / 100.0, 0.25, 3.0)
		susp_reb[wi] = clampf(float(look.get(p + "reb", 100)) / 100.0, 0.25, 3.0)
		susp_bottom[wi] = clampf(float(look.get(p + "bottom", 100)) / 100.0, 0.25, 4.0)
		susp_capacity[wi] = pow(0.4 * susp_spring[wi] + 0.6 * susp_bottom[wi], 0.35)


## Garage paint (GarageLook).
func apply_paint(look: Dictionary) -> void:
	if model:
		model.paint(look)


# =================================================================================  physics tick

## What one physics tick works out once, shared by the steps below.
class Tick:
	var st: PhysicsDirectBodyState3D
	var dt: float
	var xf: Transform3D
	var up: Vector3
	var fwd: Vector3
	var right: Vector3
	var com: Vector3              # centre of mass, world
	var lv: Vector3               # linear velocity
	var av: Vector3               # angular velocity
	var inverse_mass: float
	var inverse_inertia: Basis
	var space: PhysicsDirectSpaceState3D
	var lean_rate: float
	var ctrl: bool                # the rider is on (not crashed)
	# steering
	var spd: float                # |forward speed|
	var f_spd: float              # 0 at walking pace .. 1 from 6 m/s: how much the bike balances itself
	var steer_cmd: float          # the steer input after sensitivity, -1..1
	var bank: float               # how much the ground is banked into the turn, rad
	var want_slide: bool          # the rider is asking for a shlarp
	# wheels
	var down_w: Vector3           # direction the wheel rays look
	var n_ground := 0             # tyres touching
	var nsum := Vector3.ZERO
	var compression_speed := 0.0
	var landing_start := false    # first touchdown after air
	var landing_contact := false
	var landing_load := 0.0
	var landing_normal_speed := 0.0
	var bottomed_on_landing := false
	var harsh_bottom_out := false # a landing too hard for the suspension: crash
	var airborne: bool


## One tyre's contact with the ground this tick.
class Contact:
	var wi: int                   # 0 rear, 1 front
	var front: bool
	var p: Vector3                # contact point
	var n: Vector3                # ground normal
	var vc: Vector3               # velocity of the bike at the contact point
	var x: float                  # suspension compression, m
	var x_dot: float              # compression speed
	var normal_speed: float       # speed into the ground
	var wheel_air: float          # s this wheel was in the air before touching
	var fs: float                 # suspension force, N
	var f: Vector3                # tyre's rolling direction along the ground
	var s: Vector3                # tyre's sideways direction
	var v_long: float
	var v_lat: float
	var fv: Vector2               # tyre force: x sideways, y along
	var fmax: float               # grip limit
	var locked: bool              # wheel locked by the brake


func _integrate_forces(st: PhysicsDirectBodyState3D) -> void:
	var t := _begin_tick(st)
	_update_lean_target(t)
	_update_fork(t)
	_wheels(t)
	_crossed_landing_yaw(t)
	_update_landing(t)
	_update_air_time(t)
	st.apply_central_force(-t.lv * t.lv.length() * CDA)   # air drag
	_measure_yaw_off(t)
	if t.ctrl:
		if not t.airborne:
			_ride_control(t)
		else:
			_air_control(t)
		_pop_release(t)
		_check_lying_down(t)


func _begin_tick(st: PhysicsDirectBodyState3D) -> Tick:
	var t := Tick.new()
	t.st = st
	t.dt = st.step
	t.xf = st.transform
	var b := t.xf.basis
	t.up = b.y
	t.fwd = -b.z
	t.right = b.x
	t.com = t.xf.origin + st.center_of_mass
	t.lv = st.linear_velocity
	t.av = st.angular_velocity
	t.inverse_mass = st.inverse_mass
	t.inverse_inertia = st.inverse_inertia_tensor
	t.space = st.get_space_state()
	t.ctrl = not is_crashed
	fwd_speed = t.lv.dot(t.fwd)
	speed = t.lv.length()
	lean = atan2(-t.right.y, t.up.y)
	t.lean_rate = t.av.dot(t.fwd)
	t.spd = absf(fwd_speed)
	t.f_spd = clampf((t.spd - 1.0) / 5.0, 0.0, 1.0)
	t.steer_cmd = clampf(in_steer * steer_sensitivity, -1.0, 1.0) if t.ctrl else 0.0
	return t


# ---------------------------------------------------------------------------  steering

## The lean the rider asks for: steer input x how far the tyres allow at this speed.
func _update_lean_target(t: Tick) -> void:
	# The lean limit is what the tyres hold on flat ground plus the bank of the ground leaning
	# into the turn, so a berm lets the bike lay right over and flat ground can't be leaned past grip.
	var turn_side := signf(t.steer_cmd) if absf(t.steer_cmd) > 0.05 else signf(lean)
	var flat_right := Vector3(t.right.x, 0.0, t.right.z)
	t.bank = 0.0
	if since_ground < 0.25 and flat_right.length_squared() > 0.01:
		t.bank = asin(clampf(avg_normal.dot(flat_right.normalized()), -1.0, 1.0)) * turn_side
	var lean_cap := clampf(deg_to_rad(LEAN_FLAT) + maxf(t.bank, 0.0) * 0.9, deg_to_rad(LEAN_FLAT), deg_to_rad(LEAN_MAX))
	# Shlarp: steer hard + lean the body into the turn (whip input) at speed. It scales in over
	# ~0.25 s and out over ~0.4 s. (Brake + steer alone just brakes: with keys both are always
	# full on, so that would throw every braked corner into a slide.)
	var body_in := maxf(in_whip * signf(t.steer_cmd), in_rear_whip * signf(t.steer_cmd))
	t.want_slide = t.ctrl and since_ground < 0.1 and absf(t.steer_cmd) > 0.6 and body_in > 0.5 and t.spd > SLIDE_MIN_SPEED
	slide = move_toward(slide, 1.0 if t.want_slide else 0.0, t.dt * (4.0 if t.want_slide else SLIDE_RETURN))
	lean_cap = lerpf(lean_cap, minf(lean_cap + deg_to_rad(SLIDE_EXTRA), deg_to_rad(SLIDE_LEAN)), slide)
	var max_lean := lean_cap * t.f_spd
	# coming back up out of a shlarp the rider lifts the bike slowly
	var lean_rate_max := LEAN_IN_RATE
	if slide > 0.0 and absf(t.steer_cmd * max_lean) < absf(lean_target):
		lean_rate_max = lerpf(LEAN_IN_RATE, SLIDE_LIFT_RATE, smoothstep(0.0, 0.3, slide))
	lean_target = move_toward(lean_target, t.steer_cmd * max_lean, t.dt * lean_rate_max)


## The fork angle: on the ground, what balances the bike at lean_target (steering into the
## fall); in the air, a little into a whip for looks.
func _update_fork(t: Tick) -> void:
	var dt := t.dt
	var right := t.right
	var spd := t.spd
	var f_spd := t.f_spd
	var steer_cmd := t.steer_cmd
	# Laid over relative to the ground, the fork turns the bike less along the ground (by ~cos
	# of that lean): steer more to match, or the bike leans a lot in a berm but turns wide.
	var rel_now := atan2(-right.dot(avg_normal), t.up.dot(avg_normal)) if since_ground < 0.25 else lean
	var rel_cos := maxf(cos(rel_now), 0.45)
	# the steady-turn steer angle for this lean and speed
	var st_eq := atan(WHEELBASE * 9.81 * tan(lean_target) / (maxf(fwd_speed * fwd_speed, 1.0) * rel_cos))
	var st_cmd := st_eq * f_spd + steer_cmd * deg_to_rad(35.0) * (1.0 - f_spd)
	# The tyres slip, so the fork angle alone turns the bike less than its lean asks: measure the
	# real turn and steer in until it matches the lean.
	if since_ground < 0.1 and spd > 4.0 and dt > 0.0:
		var flat_r := Vector3(right.x, 0.0, right.z)
		if flat_r.length_squared() > 0.01:
			var a_lat := ((t.lv - _prev_lv) / dt).dot(flat_r.normalized())
			_turn_lean = lerpf(_turn_lean, atan(a_lat / 9.81), 1.0 - exp(-dt / 0.12))
		st_cmd += clampf(lean_target - _turn_lean, -0.5, 0.5) * TURN_MATCH * f_spd * absf(steer_cmd) * (1.0 - slide)
	else:
		_turn_lean = lerpf(_turn_lean, lean, 0.2)
	_prev_lv = t.lv
	# countersteer: steer out of the turn first to fall into it
	st_cmd += (0.75 * (lean - lean_target) + 0.07 * t.lean_rate) * f_spd
	# Rear stepped out (shlarp, washed-out carve): steer toward where the bike is going, holding
	# the drift, so it slides and comes back instead of spinning round.
	# (rear out = nose turned in past the travel: yaw_off has the opposite sign to the lean)
	if since_ground < 0.1 and spd > 3.0 and yaw_off * lean < 0.0:
		st_cmd += clampf(yaw_off, -0.6, 0.6) * smoothstep(0.08, 0.3, absf(yaw_off)) * CS_GAIN
	if fwd_speed < -0.5:
		st_cmd = steer_cmd * deg_to_rad(20.0)       # rolling backwards: plain steering
	var max_st := lerpf(deg_to_rad(38.0), deg_to_rad(8.0), clampf(spd / 16.0, 0.0, 1.0))
	# Never ask the front tyre for more sideways grip than it has. A banked berm holds far more
	# turn than flat ground, so count the bank's support too.
	var grip_acc := 9.81 * (MU * 0.95 + tan(clampf(absf(t.bank), 0.0, deg_to_rad(LEAN_MAX))))
	max_st = minf(max_st, atan(WHEELBASE * grip_acc / (maxf(spd * spd, 0.01) * rel_cos)))
	if not t.ctrl:
		st_cmd = 0.0
	elif since_ground > 0.08:
		# In the air the fork points into a whip, and swings the other way on the pullback,
		# straightening as the bike comes back level. With the beta air controls the left stick
		# steers the fork on top of that.
		var lvl := Vector3.UP - t.fwd * t.fwd.y
		var air_roll := lvl.normalized().signed_angle_to(t.up, t.fwd) if lvl.length_squared() > 0.01 else 0.0
		var whip_in := clampf(in_whip + in_rear_whip, -1.0, 1.0)
		var whip_fork := 0.0
		if absf(whip_in) > 0.1:
			whip_fork = whip_in * deg_to_rad(AIR_FORK_WHIP)
		else:
			whip_fork = -signf(air_roll) * deg_to_rad(AIR_FORK_PULLBACK) * smoothstep(deg_to_rad(4.0), deg_to_rad(30.0), absf(air_roll))
		if beta_whip:
			max_st = deg_to_rad(maxf(28.0, AIR_FORK_WHIP))
			st_cmd = steer_cmd * deg_to_rad(28.0) + whip_fork
		else:
			max_st = deg_to_rad(AIR_FORK_WHIP)
			st_cmd = whip_fork
	steer = move_toward(steer, clampf(st_cmd, -max_st, max_st), dt * 5.0)


# ---------------------------------------------------------------------------  wheels

func _wheels(t: Tick) -> void:
	t.landing_start = t.ctrl and since_ground > 0.12
	# crossed-up landing assist: armed in the air, starts at the first touchdown
	if t.ctrl and since_ground > 0.25 and _land_assist <= 0.0:
		_land_assist = -1.0
	if not t.ctrl:
		_land_assist = 0.0                   # the landing assists are the rider's arms and legs
	_land_k = 0.0
	if _land_assist > 0.0:
		_land_assist = maxf(_land_assist - t.dt, 0.0)
		_land_k = clampf(_land_assist / LAND_ASSIST_TIME, 0.0, 1.0)
		_land_k = _land_k * _land_k * (3.0 - 2.0 * _land_k)
	t.landing_contact = t.landing_start or _landing_window > 0.0
	contact_speed = Vector2.ZERO
	contact_skid = Vector2.ZERO
	# The tyre touches where the ground is perpendicular to the hub: cast along the last ground
	# normal, flattened into the wheel's plane (straight down on flat ground).
	var gn := avg_normal if since_ground < 0.25 else Vector3.UP
	var down_w := -(gn - t.right * gn.dot(t.right))
	t.down_w = down_w.normalized() if down_w.length_squared() > 0.01 else -t.up
	for wi in 2:
		_wheel(t, wi)
	contact_roughness = smoothstep(0.35, 3.0, t.compression_speed)
	avg_normal = (t.nsum / float(t.n_ground)).normalized() if t.n_ground > 0 else Vector3.UP


## One wheel: raycast to the ground, suspension force, tyre force, dust.
func _wheel(t: Tick, wi: int) -> void:
	var dust := _dust_contacts[wi]
	var previous_dust := dust.strength
	dust.strength = 0.0
	var c := Contact.new()
	c.wi = wi
	c.front = wi == 1
	var hub: Vector3 = HUB_FRONT if c.front else HUB_REAR
	var origin := t.xf * (hub + Vector3(0, SUSP_UP, 0))
	_wheel_ray.from = origin
	_wheel_ray.to = origin + t.down_w * RAY_LEN
	var hit := t.space.intersect_ray(_wheel_ray)
	if hit.is_empty():
		_wheel_in_air(t, wi)
		return
	grounded[wi] = true
	c.wheel_air = _wheel_air[wi]
	_wheel_air[wi] = 0.0
	t.n_ground += 1
	c.p = hit.position
	c.n = hit.normal
	if not t.ctrl and t.up.dot(c.n) < 0.45:
		# Riderless and on its side: the wheel ray grazes the ground and would read a huge
		# compression. The frame / wheel collision shapes slide and tumble it instead.
		grounded[wi] = false
		t.n_ground -= 1
		return
	t.nsum += c.n
	var d := origin.distance_to(c.p)
	c.x = RAY_LEN - d
	_hub_y[wi] = SUSP_UP + R - d
	c.vc = t.lv + t.av.cross(c.p - t.com)
	c.x_dot = c.vc.dot(t.down_w)
	t.compression_speed = maxf(t.compression_speed, c.x_dot)
	c.normal_speed = maxf(-c.vc.dot(c.n), 0.0)
	c.fs = _suspension_force(t, c)
	if not _tyre_force(t, c):
		return
	_record_contact(t, c, hit, dust, previous_dust)


func _wheel_in_air(t: Tick, wi: int) -> void:
	grounded[wi] = false
	_wheel_air[wi] += t.dt
	_hub_y[wi] = move_toward(_hub_y[wi], -SUSP_DOWN, t.dt * 1.5)   # suspension extends
	_omega[wi] *= 0.998
	if in_brake > 0.2 and t.ctrl and (not beta_whip or since_ground <= 0.08):
		_omega[wi] = move_toward(_omega[wi], 0.0, t.dt * 60.0)


## Spring + damper + bottom-out bumper. Also measures how hard a landing is.
func _suspension_force(t: Tick, c: Contact) -> float:
	var wi := c.wi
	var x := c.x
	var matched_landing := 0.0
	var compression_damping := C_COMP * susp_comp[wi]
	if t.landing_contact:
		# Landing on a downslope that matches the bike's angle is soft (like a real landing);
		# flat to flat is hard.
		var grade := smoothstep(0.05, 0.40, -t.fwd.y)
		var alignment := smoothstep(0.65, 0.97, t.up.dot(c.n))
		var pitch_match := 1.0 - smoothstep(0.08, 0.40, absf(t.fwd.dot(c.n)))
		matched_landing = grade * alignment * pitch_match
		compression_damping += 500.0 * matched_landing * smoothstep(0.02, 0.13, x)
		t.landing_load = maxf(t.landing_load, c.normal_speed * lerpf(1.12, 0.72, matched_landing))
		t.landing_normal_speed = maxf(t.landing_normal_speed, c.normal_speed)
	var fs := K_SPRING * susp_spring[wi] * x + (compression_damping if c.x_dot > 0.0 else C_REB * susp_reb[wi]) * c.x_dot
	# bottom-out resistance: a firmer bumper that also starts a little earlier in the travel
	var bottom_x := BOTTOM_X - 0.03 * clampf(susp_bottom[wi] - 1.0, 0.0, 1.0)
	if t.ctrl and x > bottom_x:
		fs += K_BOTTOM * susp_bottom[wi] * (x - bottom_x)
	if not t.ctrl:
		# a riderless bike: the same spring / damping ratio scaled to its own weight (the rates
		# for bike + rider fired the 14 kg bike off at 7 g), capped below a catapult
		fs = minf(fs * RIDERLESS_SCALE, BIKE_MASS * 9.81 * 6.0)
	peak_impact = maxf(peak_impact, c.x_dot)
	var bo := x > 0.2
	if bo and not _bottomed[wi]:
		bottom_outs += 1
	if bo and t.landing_contact:
		t.bottomed_on_landing = true
		var peak_normal := maxf(_landing_normal_speed if _landing_window > 0.0 else 0.0, t.landing_normal_speed)
		t.landing_load = maxf(t.landing_load, peak_normal * 0.85 + 1.0)
		t.harsh_bottom_out = t.harsh_bottom_out or (peak_normal > lerpf(15.0, 18.0, matched_landing) * susp_capacity[wi]
			and (matched_landing < 0.35 or absf(t.fwd.dot(c.n)) > 0.45))
	_bottomed[wi] = bo
	return maxf(fs, 0.0)


## Tyre grip: drive, brakes and sideways grip, limited to MU x load. Applies the force.
## Returns false if the wheel is edge-on to the ground (no tyre force).
func _tyre_force(t: Tick, c: Contact) -> bool:
	var dt := t.dt
	var wdir := t.fwd.rotated(t.up.normalized(), -steer) if c.front else t.fwd
	var f := wdir - c.n * wdir.dot(c.n)
	if f.length_squared() < 1e-4:
		return false
	f = f.normalized()
	var s := f.cross(c.n)
	c.f = f
	c.s = s
	c.v_lat = c.vc.dot(s)
	c.v_long = c.vc.dot(f)
	var v_lat := c.v_lat
	var v_long := c.v_long
	var fs := c.fs
	# The body can roll and pitch about its centre of mass, so a tyre "feels" far less than the
	# full mass. Never remove more than that much slip velocity in one tick, or it jitters.
	var r := c.p - t.com
	var stop_cap := absf(v_long) * 0.5 * _eff_mass(t.inverse_mass, t.inverse_inertia, r, f) / dt
	var f_long := 0.0
	if not c.front and t.ctrl and in_throttle > 0.0:
		f_long += in_throttle * minf(DRIVE_MAX, POWER / maxf(absf(v_long), 0.8))
	# In a shlarp the brake is mostly the back one: the rear slides, the front keeps steering.
	var sl := maxf(slide, 1.0 if t.want_slide else 0.0)     # rear-only from the first tick (no stoppie)
	var brake_share := lerpf(0.45, 0.04, sl) if c.front else lerpf(0.55, 0.3, sl)
	var brake := (in_brake * BRAKE_F * brake_share) if t.ctrl else 0.0
	f_long -= signf(v_long) * minf(brake + CRR * fs, stop_cap)
	var lat_cap := absf(v_lat) * 0.5 * _eff_mass(t.inverse_mass, t.inverse_inertia, r, s) / dt
	var f_lat := clampf(-v_lat * K_LAT, -lat_cap, lat_cap)
	# crossed-up landing: the tyres scrub sideways for a moment instead of biting
	if _land_assist < 0.0:
		_land_assist = LAND_ASSIST_TIME      # first contact after the air
		_land_k = 1.0
	var flat_v := Vector2(t.lv.x, t.lv.z)
	var crossed := absf(flat_v.angle_to(Vector2(t.fwd.x, t.fwd.z))) if flat_v.length() > 2.0 else 0.0
	var assist := _land_k * (1.0 - smoothstep(deg_to_rad(40.0), deg_to_rad(60.0), crossed))
	var fv := Vector2(f_lat * lerpf(1.0, LAND_SCRUB, assist), f_long)
	var fmax := MU * fs
	if fv.length() > fmax:
		fv = fv.normalized() * fmax          # the friction circle
	var force := c.n * fs + s * fv.x + f * fv.y
	t.st.apply_force(force, c.p - t.xf.origin)
	if assist > 0.0:
		# the rider's legs and arms take the sideways part of the landing: the impact and the
		# tyre scrub don't lever the bike over
		var roll_tq := (c.p - t.com).cross(force).dot(t.fwd)
		t.st.apply_torque(-t.fwd * roll_tq * LAND_ROLL_ABSORB * assist)
	c.fv = fv
	c.fmax = fmax
	c.locked = brake > 0.0 and absf(f_long) >= fmax * 0.98
	_omega[c.wi] = 0.0 if c.locked else v_long / R
	return true


## How much of the body's mass a push at offset r along dir moves (less than the full mass,
## because the push also turns the body).
func _eff_mass(inverse_mass: float, inverse_inertia: Basis, r: Vector3, dir: Vector3) -> float:
	var rc := r.cross(dir)
	return 1.0 / (inverse_mass + rc.dot(inverse_inertia * rc))


## Contact info for sounds / tracks, and the tyre dust.
func _record_contact(t: Tick, c: Contact, hit: Dictionary, dust: TireDust.Sample, previous_dust: float) -> void:
	var wi := c.wi
	var fs := c.fs
	var v_long := c.v_long
	if fs > 30.0:
		contact_position[wi] = c.p
		contact_speed[wi] = absf(v_long)
		var slip := absf(c.v_lat) + (absf(v_long) * 0.4 if c.locked else 0.0)
		contact_skid[wi] = smoothstep(0.15, 2.5, slip) * smoothstep(0.8, 5.0, absf(v_long))
	if not (t.ctrl and fs > 30.0):
		return
	var surface := hit.collider as Terrain
	if surface:
		dust.dirt = surface.trail_surface(c.p)
	else:   # rocks (TrailRocks) throw no dust
		dust.dirt = 0.0 if hit.collider is Object and (hit.collider as Object).get_meta("surface", "") == "rock" else 1.0
	dust.point = c.p + c.n * 0.055
	dust.direction = (c.n * 0.33 - c.f * signf(v_long) + c.s * clampf(c.v_lat * 0.34, -0.75, 0.75)).normalized()
	var side_load := smoothstep(0.22, 0.85, absf(c.fv.x) / maxf(c.fmax, 1.0))
	var pressure := smoothstep(100.0, 920.0, fs)
	var carve := smoothstep(0.11, 0.57, absf(lean)) * smoothstep(0.18, 0.75, absf(t.steer_cmd))
	var scrub := maxf(maxf(side_load * 0.84, carve * 0.60), maxf(contact_skid[wi], in_brake * 0.55))
	dust.strength = smoothstep(2.2, 12.0, absf(v_long)) * pressure * scrub
	if wi == 1:
		dust.strength *= 0.66
	if absf(v_long) > 2.2:
		dust.strength = maxf(dust.strength, previous_dust * exp(-11.0 * t.dt))
	if c.wheel_air > 0.11 and c.normal_speed > 0.7:
		# a puff where the tyre lands
		var landing := dust.copy()
		landing.direction = (c.n * 0.68 - c.f * signf(v_long) * 0.48).normalized()
		landing.strength = lerpf(0.28, 1.0, smoothstep(0.7, 10.5, c.normal_speed))
		_dust_landings[wi] = landing
		_dust_recorded_landings[wi] = landing


# ---------------------------------------------------------------------------  landings

## Just after landing crossed up, the rider swings the bike straight under them (nose to the
## direction of travel).
func _crossed_landing_yaw(t: Tick) -> void:
	if _land_k <= 0.0 or t.n_ground == 0:
		return
	var vg := t.lv - avg_normal * t.lv.dot(avg_normal)
	var fg := t.fwd - avg_normal * t.fwd.dot(avg_normal)
	if vg.length() > 2.0 and fg.length_squared() > 0.01:
		var ang := fg.normalized().signed_angle_to(vg.normalized(), avg_normal)
		if absf(ang) < deg_to_rad(60.0):
			var rate := t.av.dot(avg_normal)
			t.st.apply_torque(avg_normal * clampf(ang * LAND_YAW_GAIN - rate * LAND_YAW_DAMP,
				-LAND_YAW_MAX, LAND_YAW_MAX) * _land_k)


## A landing is measured over a short window (both wheels, the suspension soaking it up), then
## `landed` is emitted with how hard it was. Bottoming out too hard is a crash.
func _update_landing(t: Tick) -> void:
	if t.landing_start and t.n_ground > 0 and _landing_window <= 0.0 and t.landing_load > 0.8:
		_landing_window = 0.065
		_landing_load = 0.0
		_landing_normal_speed = 0.0
		landing_bottomed = false
	if _landing_window > 0.0:
		_landing_load = maxf(_landing_load, t.landing_load)
		_landing_normal_speed = maxf(_landing_normal_speed, t.landing_normal_speed)
		landing_bottomed = landing_bottomed or t.bottomed_on_landing
		landing_crouch = maxf(landing_crouch, smoothstep(0.8, 9.0, _landing_load))
		_landing_window -= t.dt
		if _landing_window <= 0.0 or t.harsh_bottom_out:
			_landing_window = 0.0
			landed.emit(_landing_load)
	if t.ctrl and t.harsh_bottom_out:
		_do_crash.call_deferred("Hard landing")


func _update_air_time(t: Tick) -> void:
	if t.n_ground > 0:
		since_ground = 0.0
		air_time = 0.0
	else:
		since_ground += t.dt
		air_time += t.dt
	t.airborne = since_ground > 0.08


## yaw_off: the angle between where the bike points and where it's going (for whips and slides).
func _measure_yaw_off(t: Tick) -> void:
	var hv := Vector3(t.lv.x, 0, t.lv.z)
	var bf := Vector3(t.fwd.x, 0, t.fwd.z)
	yaw_off = 0.0
	if hv.length() > 1.0 and bf.length() > 0.2:
		yaw_off = -bf.normalized().signed_angle_to(hv.normalized(), Vector3.UP)


# ---------------------------------------------------------------------------  rider on the ground

func _ride_control(t: Tick) -> void:
	_whip_pitch_lock = INF
	_hold_lean(t)
	_manual(t)
	# pop preload: the rider drives the bike into the ground
	if in_pop:
		load_t = minf(load_t + t.dt, 0.4)
		t.st.apply_central_force(-avg_normal * 650.0)


## The rider's body holds the bike at lean_target.
func _hold_lean(t: Tick) -> void:
	var right := t.right
	var lean_rate := t.lean_rate
	var g := 1.0 if t.n_ground == 2 else 0.55
	# Past the target (tyres saturated, bike falling in) the rider picks it up harder, so a carve
	# or shlarp past grip slides instead of falling over.
	var over := (absf(lean) - absf(lean_target)) if signf(lean) == signf(lean_target) or absf(lean_target) < 0.05 else 0.0
	# only riding on both wheels, roughly level: in a wheelie or loop-out it would hold the bike up
	var riding := 1.0 if t.n_ground == 2 and absf(t.fwd.dot(avg_normal)) < 0.45 else 0.0
	var pick := smoothstep(0.02, 0.25, over) * riding
	var tq_cap := lerpf(760.0, 1000.0, riding) + 2200.0 * pick
	var tq := clampf((lerpf(1500.0, 2100.0, riding) + 4000.0 * pick) * (lean_target - lean)
			- (lerpf(380.0, 450.0, riding) + 450.0 * pick) * lean_rate,
			-tq_cap, tq_cap) * g
	# Hard guard: never lay it down far enough for the rider to touch (torso ~75 deg), measured
	# from the ground, so on a berm wall the bike can lie much further over. A shlarp lays it
	# further: the torso only meets flat ground at ~82 deg.
	var rel_lean := atan2(-right.dot(avg_normal), t.up.dot(avg_normal)) if t.n_ground > 0 else lean
	var guard := smoothstep(deg_to_rad(lerpf(50.0, 62.0, slide)), deg_to_rad(lerpf(58.0, 68.0, slide)),
			absf(rel_lean)) * riding
	tq -= signf(rel_lean) * guard * (2600.0 + 500.0 * maxf(lean_rate * signf(lean), 0.0))
	t.st.apply_torque(t.fwd * tq)


## Wheelies and manuals: shifting weight back lifts the nose at a rate, quick low down and slow
## near the balance point (~40 deg), so tapping / feathering can hold it there. Keep holding past
## it and gravity takes over: you loop out. Lean forward to save it.
func _manual(t: Tick) -> void:
	var st := t.st
	var right := t.right
	var pitch_g := asin(clampf(t.fwd.dot(avg_normal), -1.0, 1.0))
	var pitch_rate := t.av.dot(right)
	var com_b := center_of_mass - HUB_REAR
	var balance := atan2(-com_b.z, maxf(com_b.y + R, 0.1))
	if pitch_g > deg_to_rad(4.0):
		# the rider's hips and arms soak up pitch motion while on the back wheel
		st.apply_torque(right * -MANUAL_DAMP * pitch_rate)
		if grounded[0] and not grounded[1]:
			# The wheel ray runs along the bike's down axis, so nose-up it meets the ground
			# R·sin(pitch) ahead of the real contact patch: put back the moment that loses, or
			# the balance point never arrives.
			st.apply_torque(right * mass * 9.81 * R * sin(pitch_g))
	if in_pitch > 0.05:
		var near := smoothstep(0.0, balance, pitch_g)
		var want_rate := in_pitch * lerpf(MANUAL_LIFT_RATE, MANUAL_TOP_RATE, near)
		var tp := clampf(MANUAL_RATE_GAIN * (want_rate - pitch_rate), -MANUAL_SAVE_TQ, 950.0)
		st.apply_torque(right * tp)
	elif in_pitch < -0.05:
		st.apply_torque(right * in_pitch * 380.0)


## The pop (bunny hop) fires when the button is let go after a preload.
func _pop_release(t: Tick) -> void:
	if _pop_was and not in_pop:
		if since_ground < 0.15 and load_t > 0.04:
			var k := clampf(load_t / 0.3, 0.4, 1.0) * pop_strength
			var pdir := (avg_normal + Vector3.UP).normalized()
			t.st.apply_central_impulse(pdir * mass * 4.6 * k)
			t.st.apply_torque_impulse(t.right * 12.0 * k)
		load_t = 0.0
	if not in_pop:
		load_t = 0.0
	_pop_was = in_pop


## Lying on the ground for a while counts as a crash too.
func _check_lying_down(t: Tick) -> void:
	if t.up.y < 0.25 and speed < 2.5 and t.n_ground == 0:
		_upside_t += t.dt
		if _upside_t > 1.2:
			_do_crash.call_deferred("Hit the ground")
	else:
		_upside_t = 0.0


# ---------------------------------------------------------------------------  rider in the air

## Air pitch input: the stick, or with the beta air controls the triggers as well.
func air_pitch_input() -> float:
	if beta_whip:
		return clampf(in_brake - in_throttle + in_pitch * 0.55, -1.0, 1.0)
	return in_pitch


## Whips, spins and flips. The sticks ask for a rate of turn; a limited torque builds speed into
## the trick and actively slows it when the player eases off or changes direction.
func _air_control(t: Tick) -> void:
	var st := t.st
	var fwd := t.fwd
	var right := t.right
	var up := t.up
	var lv := t.lv
	var av := t.av
	var pitch_command := air_pitch_input()
	var pitch_input := signf(pitch_command) * smoothstep(0.1, 1.0, absf(pitch_command))
	var spin_mix := smoothstep(0.2, 0.45, absf(in_steer))
	var spin_input := signf(in_steer) * smoothstep(0.2, 1.0, absf(in_steer))
	var settle_beta := beta_whip and maxf(absf(in_steer), maxf(absf(in_whip), absf(in_rear_whip))) < 0.10
	# how far a whip lays the bike over (roll) and turns it (yaw)
	var wanted_roll := in_whip * deg_to_rad(68.0)
	var pose_target := rider_motion.pose_target
	if BodyPoses.use_whips_in_air and not pose_target.is_empty() and not rider_motion.pose_state.begins_with("fp_"):
		# the body pose's lay-over sets how far the whip lays the bike down (39 deg -> the classic 68)
		var lay := clampf(float(pose_target.get("lay_over", 0.0)) * WHIP_ROLL_PER_LAY, 0.0, 85.0)
		wanted_roll = signf(in_whip) * deg_to_rad(lay)
	var wanted_yaw := -in_whip * deg_to_rad(40.0)
	if beta_whip:
		# Front and rear whips can counter each other or work together. Holding them on opposite
		# sides blends into the normal capped spin.
		wanted_roll += deg_to_rad(in_rear_whip * 55.0 - in_steer * 13.0)
		wanted_yaw += deg_to_rad(in_rear_whip * 48.0 - in_steer * 18.0)
		wanted_roll = clampf(wanted_roll, -deg_to_rad(72.0), deg_to_rad(72.0))
		wanted_yaw = clampf(wanted_yaw, -deg_to_rad(65.0), deg_to_rad(65.0))
		spin_mix = smoothstep(0.65, 0.98, -in_steer * in_rear_whip)
	# pitch: with no input, hold the nose a little above the flight path
	var pitch := asin(clampf(fwd.y, -1.0, 1.0))
	var path := asin(clampf(lv.normalized().y, -1.0, 1.0)) if lv.length() > 2.0 else 0.0
	var upright := smoothstep(-0.05, 0.35, up.y)
	var hold_pitch := clampf((path * 0.7 - pitch) * 4.5, -1.9, 1.9) * upright
	# A whip swinging back (input let go, bike still rolled / yawed off): keep the nose where it
	# was when the whip was let go: no lift from the swing, no pull toward the flight path.
	var whip_in := maxf(absf(in_whip), absf(in_rear_whip))
	var level_now := Vector3.UP - fwd * fwd.y
	var roll_now := level_now.normalized().signed_angle_to(up, fwd) if level_now.length_squared() > 0.01 else 0.0
	var whipped_off := absf(roll_now) > deg_to_rad(6.0) or absf(yaw_off) > deg_to_rad(6.0)
	if whip_in < 0.1 and whipped_off and absf(pitch_command) < 0.1 and upright > 0.5:
		# follows the nose down while it is still settling and never lets it rise again
		_whip_pitch_lock = minf(_whip_pitch_lock, pitch)
		hold_pitch = 0.0         # held below in the world frame (laid over, the bike's own pitch
								 # axis points nearly straight up and can't hold the nose)
	else:
		_whip_pitch_lock = INF
	var pitch_goal := lerpf(hold_pitch, pitch_input * AIR_FLIP_RATE,
		smoothstep(0.1, 0.35, absf(pitch_command)))

	# Fade the angle-based help out through a flip: "level" means nothing with the nose straight
	# up or down, but rate damping still works there.
	var level_up := Vector3.UP - fwd * fwd.y
	var whip_assist := upright * smoothstep(0.12, 0.5, level_up.length())
	var flip_blend := smoothstep(0.2, 0.65, absf(pitch_command))
	whip_assist *= 1.0 - flip_blend * (0.45 if beta_whip else 1.0)
	var roll_goal := 0.0
	if level_up.length_squared() > 0.01:
		var roll := level_up.normalized().signed_angle_to(up, fwd)
		# swinging back toward straight is slower than whipping out
		var roll_rate := AIR_WHIP_RATE if absf(wanted_roll) >= absf(roll) - 0.02 else AIR_WHIP_RETURN_RATE
		roll_goal = clampf((wanted_roll - roll) * 8.0 * whip_strength,
			-roll_rate, roll_rate) * whip_assist
	var yaw_goal := 0.0
	if absf(yaw_off) < deg_to_rad(85.0):
		var yaw_gain := 8.0 if settle_beta else 6.0
		var yaw_rate := 3.0 if absf(wanted_yaw) >= absf(yaw_off) - 0.02 else AIR_YAW_RETURN_RATE
		yaw_goal = clampf((wanted_yaw - yaw_off) * yaw_gain * whip_strength, -yaw_rate, yaw_rate) * whip_assist
	yaw_goal = lerpf(yaw_goal, -spin_input * AIR_SPIN_RATE, spin_mix)

	# torques that turn the bike toward the asked-for rates (x pitch, y yaw, z roll)
	var goal := Vector3(pitch_goal, yaw_goal, roll_goal).limit_length(4.7)
	var t_pitch := clampf((goal.x - av.dot(right)) * 155.0, -235.0, 235.0)
	var yaw_torque := 192.0 if settle_beta else 150.0
	var t_yaw := clampf((goal.y - av.dot(up)) * (132.0 if settle_beta else 105.0), -yaw_torque, yaw_torque)
	var t_roll := clampf((goal.z - av.dot(fwd)) * 180.0, -365.0, 365.0)
	if _whip_pitch_lock != INF:
		t_pitch = 0.0
		var flat_fwd := Vector3(fwd.x, 0.0, fwd.z)
		if flat_fwd.length_squared() > 0.04:
			var nose_axis := fwd.cross(Vector3.UP).normalized()     # + = nose up (world)
			var want := clampf((_whip_pitch_lock - pitch) * 7.0, -2.5, 0.0)
			st.apply_torque(nose_axis * clampf((want - av.dot(nose_axis)) * 520.0, -800.0, 800.0))
	st.apply_torque(right * t_pitch + up * t_yaw + fwd * t_roll)


# =================================================================================  crash and respawn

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
	# The rider is gone: what's left is a light bike with a low centre of mass. The body's
	# velocity is its centre of mass's, so move it to the bike's own (a spinning body moves
	# differently at the frame than at the rider's chest).
	var old_com := global_transform.basis * center_of_mass
	var new_com := global_transform.basis * BIKE_COM
	linear_velocity += angular_velocity.cross(new_com - old_com)
	_set_rider_physics(false)
	rider.visible = false


## Puts the bike back on its wheels at xf (rider on, everything reset).
func reset_to(xf: Transform3D, initial_velocity := Vector3.ZERO) -> void:
	is_crashed = false
	slide = 0.0
	rider_motion.reset()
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
	landing_crouch = 0.0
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


# =================================================================================  every frame

func _physics_process(delta: float) -> void:
	# keep this tick's values: each rendered frame blends from them to the next tick's
	_ip_steer = steer
	_ip_hub = _hub_y.duplicate()
	if rider_motion:
		rider_motion.step_body(delta)


func _process(delta: float) -> void:
	if rider_motion and rider_motion.is_previewing():
		rider_motion.update_preview()
		return
	if freeze:
		_dust.show_contacts(_dust_contacts, false)
		return
	for wi in 2:
		model.wheel_spin[wi] = wrapf(model.wheel_spin[wi] - _omega[wi] * delta, -TAU, TAU)
		_dust.burst(wi, _dust_landings[wi])
		_dust_landings[wi] = null
	_dust.show_contacts(_dust_contacts, not is_crashed)
	if _shadow:
		_update_shadow()
	if in_throttle > 0.05 and grounded[0] and not is_crashed:
		model.crank -= _omega[0] * delta * 0.45     # pedalling
	landing_crouch *= exp(-5.5 * delta)
	rider_motion.update(delta)
	update_model()


## Poses the visible bike (wheels, suspension, bars, cranks) for this rendered frame.
func update_model() -> void:
	var f := ip_fraction()
	model.update(lerpf(_ip_steer, steer, f),
		lerpf(_ip_hub[0], _hub_y[0], f) + BikeModel.DROP,
		lerpf(_ip_hub[1], _hub_y[1], f) + BikeModel.DROP)


## The fork angle for this rendered frame (blended between physics ticks).
func steer_interpolated() -> float:
	return lerpf(_ip_steer, steer, ip_fraction())


## How far this rendered frame is between the last two physics ticks (1 = at the latest one:
## paused, frozen, or physics interpolation off).
func ip_fraction() -> float:
	if freeze or not is_inside_tree() or get_tree().paused or not get_tree().physics_interpolation:
		return 1.0
	return clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)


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


# ---- for other systems

## 0..1 suspension travel used (front, rear), for the HUD and replays.
func suspension_travel() -> Vector2:
	return (Vector2(_hub_y[1], _hub_y[0]) + Vector2.ONE * SUSP_DOWN) / (SUSP_UP + SUSP_DOWN)


func rear_wheel_rate() -> float:
	return _omega[0]


func warmup_dust() -> void:
	_dust.warmup(global_position + Vector3.UP * 0.38)


## This frame's dust, for the replay recorder.
func capture_dust() -> TireDust.Frame:
	var frame := TireDust.Frame.new()
	for wi in 2:
		frame.contacts.append(_dust_contacts[wi].copy())
		frame.landings.append(_dust_recorded_landings[wi])
		_dust_recorded_landings[wi] = null
	return frame
