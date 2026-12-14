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
# HUB_REAR / HUB_FRONT in *model* space. The suspension tops out at _hub_y = -susp_down, so the
# model is mounted V10_DROP lower in bike space; at ride sag (fork ~9%, shock ~17%) the fork/shock
# are only that far into their travel and the lowers never slide out of the stanchions.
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
const V10_GRIP_CENTER := Vector3(0, 0.571, -0.274)   # measured from the grip mesh: hands wrap the real grip
const V10_GRIP_HALF := 0.33
const V10_SADDLE := Vector3(0, 0.42, 0.26)

# ---- suspension / tyres
const SUSP_UP := 0.12
const SUSP_DOWN := 0.10
const RAY_LEN := SUSP_UP + SUSP_DOWN + R

# ---- the bikes (Garage > Bike > Bike: GarageLook.BIKE_MODELS, look["bike_model"], set_model)
# The consts above are the V10's. Code that rides reads the per-bike values below instead
# (wheel_r, hub_rear, hub_front, wheelbase, susp_up, susp_down, rig).
# Rig points are in BIKE space: model space minus "drop" in y (the model is mounted topped out,
# its hubs at _hub_y = -susp_down). Each model uses the same rig node names (see above).
# "up" / "down": travel per wheel [rear, fork] above / below the top-out-to-origin line; the
# spring, damping and bumper are scaled to the stroke so the bike sags the same share of it
# (travel_scale). The dirt jumper's numbers are measured from its model by
# tools/prep_dirt_jumper.gd; its travel / springs are a starting point for tuning.
const DJ_SCENE := "res://assets/dj/dirt_jumper.scn"
const PART_PATHS := ["Swingarm", "Swingarm/RearWheel/RearSpin", "Steer", "Steer/ForkLower",
	"Steer/ForkLower/FrontWheel/FrontSpin", "Cranks", "Cranks/PedalL", "Cranks/PedalR"]
const MODELS := [
	{"name": "V10", "scene": V10_SCENE, "r": R, "hub_rear": HUB_REAR, "hub_front": HUB_FRONT,
		"up": [SUSP_UP, SUSP_UP], "down": SUSP_DOWN, "hardtail": false,
		"swing_pivot": V10_SWING_PIVOT, "steer_pivot": V10_STEER_PIVOT, "steer_axis": V10_STEER_AXIS,
		"bb": V10_BB, "crank": V10_CRANK_LEN, "grip": V10_GRIP_CENTER, "grip_half": V10_GRIP_HALF,
		"saddle": V10_SADDLE},
	# 26" hardtail, 68.5 deg head angle, 100 mm fork ("fork": what the model shows).
	# The physics travel is the V10's: on a hardtail the rider's legs are the rear suspension
	# (bike + rider are one body here). A short stiff rear (tyre only) bounced the rear tyre off
	# the ground in corners and it stepped out: you fell over (user, Dec 14). The model rides
	# the rear hub instead (_update_bike_visual): the frame rises and pitches under the rider.
	{"name": "Dirt jumper", "scene": DJ_SCENE, "r": 0.342, "hub_rear": Vector3(0, 0, 0.521),
		"hub_front": Vector3(0, 0, -0.521), "up": [SUSP_UP, SUSP_UP], "down": SUSP_DOWN, "hardtail": true, "fork": 0.10,
		# measured in model space (tools/prep_dirt_jumper.gd), minus "down" (0.10) for bike space
		"swing_pivot": Vector3(0, -0.1155, 0.1355), "steer_pivot": Vector3(0, 0.323, -0.3207),
		"steer_axis": Vector3(0, 0.9307, 0.3658), "bb": Vector3(0, -0.1155, 0.1355), "crank": 0.156,
		"grip": Vector3(0, 0.528, -0.261), "grip_half": 0.362, "saddle": Vector3(0, 0.257, 0.251)},
]
var model := -1                  # index into MODELS; -1 until _ready picks the Garage one
var rig: Dictionary = MODELS[0]
var wheel_r := R
var hub_rear := HUB_REAR
var hub_front := HUB_FRONT
var wheelbase := WHEELBASE
var susp_up: Array[float] = [SUSP_UP, SUSP_UP]              # [rear, fork] (doubles: the V10 stays exact)
var susp_down := SUSP_DOWN                                  # both wheels: the model is mounted this low
var travel_scale: Array[float] = [1.0, 1.0]                 # stroke / the V10's
var _wheel_shapes: Array[CollisionShape3D] = []
## The tyre's leading edge: extra feelers fanned forward from the hub (degrees from straight
## down, in the wheel plane). A rock face or square step is met where the tyre really touches
## it, and the wheel rolls up it, instead of the tyre sinking in until the hub is over the edge.
const EDGE_FEELERS := [30.0, 52.0, 74.0]
static var edge_feelers_on := true      # test switch
var edge_ticks := 0                     # physics ticks a wheel rode on an edge contact (telemetry)
var edge_lean_ticks := 0                # ... of them while leaned past 15 deg
## Stock suspension, chosen in Settings > Riding > Suspension (the garage tuning multiplies it):
##  k: spring rate at the top of the stroke (N/m per wheel)
##  prog: progression, the rate climbs through the stroke (like a DH frame's rising leverage)
##    and ends (1 + prog) x stiffer at full travel than at the top
##  comp: compression damping; bottom_x: where the bottom-out bumper starts (m of travel)
## Firm (Dec 12): ~9 / 17 % ride sag (fork / shock), 4-12 cm rocks use ~20-25 % of the travel.
## Original: the softer setup before it (~12 / 26 % sag; small rocks ~30-40 %).
## Stiff: the least sag and firmest over small rocks, harsher on square edges.
const SUSP_PRESETS := [
	{"name": "Original", "k": 12000.0, "prog": 0.0, "comp": 750.0, "bottom_x": 0.18},
	{"name": "Firm", "k": 16000.0, "prog": 1.5, "comp": 1000.0, "bottom_x": 0.20},
	{"name": "Stiff", "k": 17000.0, "prog": 2.0, "comp": 900.0, "bottom_x": 0.20},
]
const SUSP_DEFAULT := 1
var k_spring := 16000.0
var k_prog := 1.5
var c_comp := 1000.0
var bottom_x0 := 0.20
const C_REB := 950.0
const K_BOTTOM := 120000.0         # bottom-out bumper past bottom_x0 of travel
## After a landing from real air the rider's legs soak up the rebound: for LAND_SOAK_TIME the
## rebound damping is up to LAND_SOAK_REB × stronger (the light trail rebound sprang the bike back
## off the landing: 5.5 m/s in, 1.8 m/s out, airborne again for 0.15 s; user video Dec 13).
const LAND_SOAK_TIME := 0.5
const LAND_SOAK_REB := 2.5


func set_suspension_preset(i: int) -> void:
	var sp: Dictionary = SUSP_PRESETS[clampi(i, 0, SUSP_PRESETS.size() - 1)]
	k_spring = sp["k"]
	k_prog = sp["prog"]
	c_comp = sp["comp"]
	bottom_x0 = sp["bottom_x"]

## Garage suspension tuning, per wheel (0 = rear shock, 1 = fork): multipliers on the stock
## spring, compression / rebound damping and bottom-out resistance.
var susp_spring := PackedFloat32Array([1.0, 1.0])
var susp_comp := PackedFloat32Array([1.0, 1.0])
var susp_reb := PackedFloat32Array([1.0, 1.0])
var susp_bottom := PackedFloat32Array([1.0, 1.0])
## How hard a bottomed-out landing can be before it throws you off (x the stock limit): a firmer
## spring and more bottom-out resistance take more, a soft setup less.
var susp_capacity := PackedFloat32Array([1.0, 1.0])


func apply_suspension(look: Dictionary) -> void:
	for wi in 2:
		var p := "fork_" if wi == 1 else "shock_"
		susp_spring[wi] = clampf(float(look.get(p + "spring", 100)) / 100.0, 0.5, 2.0)
		susp_comp[wi] = clampf(float(look.get(p + "comp", 100)) / 100.0, 0.25, 3.0)
		susp_reb[wi] = clampf(float(look.get(p + "reb", 100)) / 100.0, 0.25, 3.0)
		susp_bottom[wi] = clampf(float(look.get(p + "bottom", 100)) / 100.0, 0.25, 4.0)
		susp_capacity[wi] = pow(0.4 * susp_spring[wi] + 0.6 * susp_bottom[wi], 0.35)
const K_LAT := 3200.0
const MU := 1.05
const LEAN_FLAT := 44.0         # deg, ground lean cap on flat ground (grip limit with margin; was 36 before CORNER_GRIP)
const LEAN_MAX := 85.0          # deg, ground lean cap on the steepest berm walls (bank adds to LEAN_FLAT;
                                # video4 wall: bike laid ~80 deg, flush with the wall)
const SLIDE_EXTRA := 28.0       # deg past the grip cap a shlarp lays the bike (flat: 64, steep berm: 85;
                                # Download(14) flat-turn skid laid ~75-80 deg and saved)
const SLIDE_LEAN := 85.0        # deg, most a shlarp lays it over (world)
const SLIDE_MIN_SPEED := 6.0    # m/s
const SLIDE_RETURN := 1.1       # /s: how fast the slide fades once you let go (~0.9 s)
const SLIDE_LIFT_RATE := 0.8    # rad/s the bike is lifted back up out of a shlarp (normal lean: LEAN_IN_RATE)
const LEAN_IN_RATE := 4.4       # rad/s the asked-for lean moves (user: ~30% quicker than 3.4; was 5.0, 3.4, 2.0)
## Turn-in assist (user: "make the turning faster"): a yaw torque about the ground normal that
## brings the turn rate up to what the asked-for lean will hold (g tan(lean) / v), while the
## bike is still rolling in, so it starts turning straight away instead of after the lean.
const TURN_ASSIST := 1.0
## Cornering grip: the tyres hold this much more sideways than along (an elliptic friction
## circle), so a carve can lean further and turn tighter without washing out. A shlarp keeps
## the plain grip (the slide still breaks loose).
const CORNER_GRIP := 1.40      # user: more sideways grip (was 1.28)
const TURN_ASSIST_GAIN := 110.0  # N m per rad/s short of the wanted turn rate
const TURN_ASSIST_MAX := 140.0   # N m
const TURN_MATCH := 0.35        # extra steer per rad of (asked lean - lean the real turn needs)
const CS_GAIN := 0.8           # countersteer per rad of rear step-out
const CRR := 0.015

const AIR_FLIP_RATE := 4.1             # rad/s at full pitch input
const AIR_SPIN_RATE := 3.4             # rad/s at full steer input
const AIR_WHIP_RATE := 4.4
const AIR_FORK_WHIP := 25.0         # deg the fork turns into a whip (visual: air)
const AIR_FORK_PULLBACK := 18.0     # deg it turns the other way on the pullback
const AIR_WHIP_RETURN_RATE := 2.4   # rad/s roll back to straight after a whip (out: 4.4)
const AIR_YAW_RETURN_RATE := 1.85   # rad/s yaw back (out: 3.0)
const WHIP_ROLL_PER_LAY := 68.0 / 39.0    # bike roll (world) per degree of pose lay-over

# ---- drive
const POWER := 700.0
const DRIVE_MAX := 420.0
const BRAKE_F := 700.0
const CDA := 0.32

# ---- rider
const RIDER_MASS := 88.0
# manual / wheelie feel (see the weight-shift block in _physics_process)
const MANUAL_LIFT_RATE := 1.5       # rad/s nose-up rate asked for low down
const MANUAL_TOP_RATE := 0.35       # rad/s near and past the balance point (slow, catchable loop-out)
const MANUAL_RATE_GAIN := 700.0     # N·m per rad/s of rate error
const MANUAL_SAVE_TQ := 260.0       # most the rider can hold back a nose that rises too fast
const MANUAL_DAMP := 170.0          # N·m per rad/s, passive, while the front is up
# nose manual (weight forward with the front wheel down): the same controller about the front axle
const NOSE_LIFT_RATE := 1.1         # rad/s tail-up rate asked for low down
const NOSE_TOP_RATE := 0.3          # near the balance point (front axle under the combined mass)
const NOSE_TQ := 700.0              # most it drives the tail up with
const NOSE_SAVE_TQ := 110.0         # most the rider can hold a tail that's going over (less than a manual:
                                    # arms locked out over the bars have little to give)
const NOSE_OVER := 28.0             # deg past the nose balance point: over the bars
const RIDER_COM := Vector3(0, 0.60, 0.08)
const RIDER_INERTIA := Vector3(16, 11, 13)
const BIKE_MASS := 14.0
const BIKE_COM := Vector3(0, 0.12, 0.0)
const BIKE_INERTIA := Vector3(1.6, 1.4, 1.2)
const RIDERLESS_SCALE := BIKE_MASS / (BIKE_MASS + RIDER_MASS)   # suspension rates once the rider is off

# tunables (settings menu)
var steer_sensitivity := 1.0
var whip_strength := 1.0
var pop_strength := 1.0
var beta_whip := false
## Settings > Riding > Legacy turning: the pre-December-11 handling (36 deg lean cap, the old
## slow lean-in, the old countersteer and rider lean stiffness, no turn-in assist, plain grip).
## The constants above are the current (fast) values. With all of it the bike holds a shlarp on
## flat ground again (the shlarp_flat test fails with any one of the Dec 11 changes left in).
var legacy_turning := false
## Settings > Riding > Analog whips: in the air, how far the whip stick is pushed sets how far
## the bike lays over (off: any push past the deadzone lays it the whole way, the pose's lay-over).
var analog_whips := false
## Settings: steer turndowns. In the air, steering hard the same way as the front whip turns the
## nose down with the lay-over (a turndown) instead of making the whip deeper. Works with both
## air control schemes (simple: the steer spin then only comes from steering the other way).
var steer_turndowns := false
const TURNDOWN_ROLL := 85.0      # deg laid over in a turndown
const TURNDOWN_DROP := 65.0      # deg the front drops toward the ground once laid over
var _td_basis := Basis.IDENTITY   # the turndown pose wanted this step (world)
var _td_k := 0.0                 # how much of it (0 = no turndown this step)
## Settings > Riding (each off / 100% = the handling as it was before them):
## Lip-loaded whips: a whip started on the lip (the last ~0.25 s on the ground) throws the bike
## into it at takeoff and keeps full authority in the air; started in the air, a whip has about
## half the lay-over.
var lip_whips := false
## Air assist 0..1: how much the bike rights itself in the air once you let go (nose back toward
## the flight path, whips and spins swinging back). Lower: it keeps the rotation you gave it.
var air_assist := 1.0
## Landing assist 0..1: how much a crooked landing is snapped straight, and how wide that window
## is. Lower: crossed-up landings wobble and wash out, and casing a landing costs speed.
var landing_assist := 1.0
## Pump & pop: holding pop (pressing into the ground) on a downslope pumps speed (and costs a
## little going up), compressing the suspension into a lip makes a bigger pop, and leaning back /
## forward as the wheels leave sets the nose.
var pump_pop := false
## Weight shift: on the ground the rider moves their weight fore / aft (moving the real centre
## of mass up to WEIGHT_COM): forward loads the front tyre (the rear steps out in hard turns, a
## pop lifts the rear), back loads the rear (front light, easier manuals). Input: in_weight
## (controller left stick up / down) plus the lean keys / stick.
var weight_shift := false
## Grip assist (Settings > Riding, the fix for sliding out): the lean you can ask for is capped at
## what the tyres hold right now (wet, snow, puddles, and the grip pedalling or braking is using),
## with a margin. Dry and coasting it changes nothing (the usual cap is lower). Off: lean past it
## and the tyres wash out.
var grip_assist := false
## Side weight (setting): on the ground the whip input (Q / E, arrows, right stick) moves the
## rider's hips side to side. Hips out of a turn (against the steer): the bike is pushed down under
## an upright rider, lays over further and bites, so flat turns go tighter. No bars: the hips alone
## lean it into a gentle carve. Held into the pop, it preloads a flat whip.
var side_weight := false
var _side := 0.0                 # the hips now (-1 left .. 1 right), eased
var _td_air := false             # a turndown was thrown this air (it snaps back quickly when let go)
var _hips_out := 0.0             # 0..1 hips out of the turn now (more sideways grip: weight on the outside pedal)
const WEIGHT_COM := 0.16          # m the centre of mass moves at full weight forward / back
var in_weight := 0.0              # +1 = forward
var weight := 0.0                 # smoothed weight shift on the ground, +1 = forward (read by the HUD)
var last_landing_clean := false   # the last landing was square to the ground (for a feedback pulse)
var _lip_whip := Vector2.ZERO     # (front, rear) whip held on the lip, fading
var _air_lip := Vector2.ZERO      # what was held on the lip at this jump's takeoff
var _was_airborne := false
var _susp_peak := 0.0             # recent deepest suspension compression (m), fading
var _com_set := RIDER_COM
var _slide_lay := 0.0             # how much of the slide lays the bike further over (not a weight-only slide)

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
## 0..1: how far into a "shlarp" (day2 videos): steer + body lean (arrows) into the turn at speed lays the
## bike past the tyres' grip (up to SLIDE_LEAN), the rear steps out and scrubs speed; let go and
## it stands back up. Read by the body pose / dust.
var slide := 0.0
var _nose_manual := false          # rolling on the front wheel only (nose manual)
var _prev_lv := Vector3.ZERO
var _whip_pitch_lock := INF   # world pitch held while a whip swings back (INF = not holding)
var _turn_lean := 0.0     # lean the bike's actual turn needs (from its sideways acceleration), smoothed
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
## Crossed-up landing (user replay: transfer + whip, landed 22 deg crossed, rear tyre bit at full
## grip sideways and high-sided the bike to 79 deg in 0.2 s). For LAND_ASSIST_TIME after an
## air landing the tyres scrub instead of biting (side grip LAND_SCRUB of normal), their side
## force acts near the centre of mass (no flip-over roll torque) and the rider snaps the bike
## straight to where it's going, like the videos. Off for landings crossed more than ~55 deg.
const LAND_ASSIST_TIME := 0.45
const LAND_SCRUB := 0.6
const LAND_ROLL_ABSORB := 0.85
const LAND_YAW_GAIN := 260.0
const LAND_YAW_DAMP := 40.0
const LAND_YAW_MAX := 520.0
var _land_assist := 0.0
var _land_k := 0.0
var _land_soak := 0.0
var _landing_load := 0.0
var _landing_normal_speed := 0.0
var _landing_crouch := 0.0
var _bottomed := [false, false]

var _hub_y := [0.0, 0.0]
# Values the physics tick sets, kept from the tick before so each rendered frame can blend
# between the two (Engine.get_physics_interpolation_fraction), as Godot does for the bike body.
# Without this, above 120 fps the bars, fork and the rider's upper body (so the helmet cam)
# moved in 120 Hz steps against the smoothly interpolated bike: a judder.
var _ip_steer := 0.0
var _ip_hub := [0.0, 0.0]
var _ip_lp := [Vector3.ZERO, Vector3.ZERO]        # rider pelvis in the rider frame: previous, current tick
var _ip_lb := [Quaternion(), Quaternion()]        # rider upper body relative to the frame
var _ip_body_ok := false
var _lt_frame := -1                 # look_target() cache (one per rendered frame)
var _lt_point := Vector3.ZERO
var _lt_yaw_rate := 0.0
var _gaze_dir := Vector3.ZERO       # smoothed head look direction, world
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
## The rider's body moves on its own springs, so the bike can pitch, lean and whip under it
## (RiderBody). Off = the old rigid pose.
var use_rider_body := true
var _rider_body := RiderBody.new()
## The rider frame the body was last stepped against: the bike's transform one tick ahead. The
## node itself only reaches it when the physics server syncs at the start of the next tick, so
## measuring the body against global_transform put the rider (and the first-person eye) one
## tick of travel ahead of the bike: ~0.3 m forward at 70 km/h.
var _body_frame := Transform3D()
var _body_frame_ok := false
## Body pose (BodyPoses) the rider is blending toward, smoothed; pose_target is this tick's blend.
var body_pose := {}
var _pose_target := {}
var _pose_rev := -1
var _pose_stick := Vector2.ZERO
var _last_pose_off := Vector3.ZERO
var _pose_state := ""
## Pose editor preview: the bike hangs still mid-air, the body holds pose _preview_id exactly.
var _preview_id := ""
var _preview_xf := Transform3D()
var _preview_freeze := false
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
	_use_model(clampi(int(GarageLook.get_look().get("bike_model", 0)), 0, MODELS.size() - 1))
	_build_shapes()
	_build_visual()
	if terrain:   # contact-shadow quad; used whenever sun shadows are off (Graphics settings)
		_shadow = RideShadow.new()
		add_child(_shadow)
	_dust = TireDust.new()
	add_child(_dust)
	rider = Rider.new()
	rider.rig = rig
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
		physics_material_override.friction = 0.1 if on else 0.45
	center_of_mass = RIDER_COM if on else BIKE_COM
	inertia = RIDER_INERTIA if on else BIKE_INERTIA


func _build_shapes() -> void:
	var frame := CollisionShape3D.new()
	var fb := BoxShape3D.new()
	fb.size = Vector3(0.1, 0.4, 0.85)
	frame.shape = fb
	frame.position = Vector3(0, 0.28, -0.05)
	add_child(frame)
	_wheel_shapes.clear()
	for hub: Vector3 in [hub_rear, hub_front]:
		var wc := CollisionShape3D.new()
		var cy := CylinderShape3D.new()
		# well inside the 0.36 m tyre: laid over (berm carves, shlarps) the rim must not touch
		# down before the tyre does, or it lifts the tyres off and the bike spins on its hubs
		cy.radius = 0.21
		cy.height = 0.07
		wc.shape = cy
		wc.transform = Transform3D(Basis(Vector3.BACK, PI * 0.5), hub)
		add_child(wc)
		_wheel_shapes.append(wc)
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
	# Ground lean cap (day2 berm videos: 40-55 deg carves in berms, held clean): what the tyres
	# hold on flat ground plus the bank of the ground leaning into the turn, so a berm lets the
	# bike lay right over and flat ground cannot be leaned past its grip.
	var hips_out := 0.0        # 0..1: hips pushed out of the turn (bike laid down under the rider)
	if side_weight and ctrl and since_ground < 0.25:
		if absf(steer_cmd) < 0.2:
			steer_cmd += _side * 0.45 * (1.0 - absf(steer_cmd) / 0.2)    # hip steering: a gentle carve
		else:
			hips_out = clampf(-_side * signf(steer_cmd), 0.0, 1.0)
	_hips_out = hips_out
	var turn_side := signf(steer_cmd) if absf(steer_cmd) > 0.05 else signf(lean)
	var flat_right := Vector3(right.x, 0.0, right.z)
	var bank := 0.0
	if since_ground < 0.25 and flat_right.length_squared() > 0.01:
		bank = asin(clampf(avg_normal.dot(flat_right.normalized()), -1.0, 1.0)) * turn_side
	var lean_flat := deg_to_rad(36.0 if legacy_turning else LEAN_FLAT)
	var lean_cap := clampf(lean_flat + maxf(bank, 0.0) * 0.9, lean_flat, deg_to_rad(LEAN_MAX))
	# shlarp: throw it in past the grip with the brake on (rear tyre's grip goes to braking, so
	# the back steps out); scales in over ~0.25 s, out over ~0.4 s
	# triggered on purpose: steer + body lean (arrows / whip input) toward the turn. Braking in a
	# turn on its own just brakes (with keys both are always full on, so brake + steer alone
	# would throw every braked corner into a slide)
	var body_in := maxf(in_whip * signf(steer_cmd), in_rear_whip * signf(steer_cmd))
	# (Weight shift: weight forward over the front is the other way to throw the rear out. That
	# slide steps the rear out without laying the bike down further: the weight is on the front
	# tyre, not thrown over it)
	var by_weight := weight_shift and weight > 0.5 and body_in <= 0.5
	if weight_shift:
		body_in = maxf(body_in, weight)
	var want_slide := ctrl and since_ground < 0.1 and absf(steer_cmd) > 0.6 and body_in > 0.5 and spd > SLIDE_MIN_SPEED
	slide = move_toward(slide, 1.0 if want_slide else 0.0, dt * (4.0 if want_slide else SLIDE_RETURN))
	_slide_lay = move_toward(_slide_lay, 0.0 if by_weight else slide, dt * 4.0)
	lean_cap = lerpf(lean_cap, minf(lean_cap + deg_to_rad(SLIDE_EXTRA), deg_to_rad(SLIDE_LEAN)), minf(slide, _slide_lay))
	if grip_assist and slide < 0.05:
		# what the tyres hold sideways now: weather under them, less what pedalling / braking uses
		var mu_side := MU * WeatherGround.grip() * _corner_grip()
		if WeatherGround.active() and since_ground < 0.25:
			mu_side = MU * minf(WeatherGround.grip_at(contact_position[0]), WeatherGround.grip_at(contact_position[1])) * _corner_grip()
		var used := clampf(maxf(in_brake * 0.75, in_throttle * 0.35), 0.0, 0.9)
		mu_side *= sqrt(1.0 - used * used) * 0.85              # (0.85: margin for bumps)
		lean_cap = minf(lean_cap, atan(mu_side + tan(clampf(maxf(bank, 0.0), 0.0, deg_to_rad(LEAN_MAX)))))
	var max_lean := lean_cap * f_spd
	# coming back up out of a shlarp the rider lifts the bike slowly (user: slower return)
	var lean_in_rate := 2.0 if legacy_turning else LEAN_IN_RATE
	var lean_rate_max := lean_in_rate
	if slide > 0.0 and absf(steer_cmd * max_lean) < absf(lean_target):
		lean_rate_max = lerpf(lean_in_rate, SLIDE_LIFT_RATE, smoothstep(0.0, 0.3, slide))
	lean_target = move_toward(lean_target, steer_cmd * max_lean, dt * lean_rate_max)
	# laid over relative to the ground, the fork's steer turns the bike less along the ground
	# (by ~cos of that lean): steer more to match, or the bike leans a lot but turns wide
	# (user: "leaning a lot in the berms but not turning as much as I should")
	var rel_now := atan2(-right.dot(avg_normal), up.dot(avg_normal)) if since_ground < 0.25 else lean
	var rel_cos := maxf(cos(rel_now), 0.45)
	var st_eq := atan(wheelbase * 9.81 * tan(lean_target) / (maxf(fwd_speed * fwd_speed, 1.0) * rel_cos))
	var st_cmd := st_eq * f_spd + steer_cmd * deg_to_rad(35.0) * (1.0 - f_spd)
	# the tyres slip, so the fork angle alone turns the bike less than its lean asks: measure the
	# real turn and steer in until it matches the lean (user: "leaning a lot in the berms but not
	# turning as much as I should")
	if since_ground < 0.1 and spd > 4.0 and dt > 0.0:
		var flat_r := Vector3(right.x, 0.0, right.z)
		if flat_r.length_squared() > 0.01:
			var a_lat := ((lv - _prev_lv) / dt).dot(flat_r.normalized())
			_turn_lean = lerpf(_turn_lean, atan(a_lat / 9.81), 1.0 - exp(-dt / 0.12))
		st_cmd += clampf(lean_target - _turn_lean, -0.5, 0.5) * TURN_MATCH * f_spd * absf(steer_cmd) * (1.0 - slide)
	else:
		_turn_lean = lerpf(_turn_lean, lean, 0.2)
	_prev_lv = lv
	st_cmd += ((0.6 if legacy_turning else 0.75) * (lean - lean_target) + 0.07 * lean_rate) * f_spd   # countersteer kick (was 0.6: snappier turn-in)
	# rear stepped out (shlarp, washed-out carve): steer toward where the bike is going, like the
	# riders hold the drift in the videos, so it slides and comes back instead of spinning round
	# (rear out = nose turned in past the travel: yaw_off has the opposite sign to the lean)
	if since_ground < 0.1 and spd > 3.0 and yaw_off * lean < 0.0:
		st_cmd += clampf(yaw_off, -0.6, 0.6) * smoothstep(0.08, 0.3, absf(yaw_off)) * CS_GAIN
	if fwd_speed < -0.5:
		st_cmd = steer_cmd * deg_to_rad(20.0)
	var max_st := lerpf(deg_to_rad(38.0), deg_to_rad(8.0), clampf(spd / 16.0, 0.0, 1.0))
	# never ask the front tyre for more lateral grip than it has
	# (a banked berm holds far more turn than flat ground: count the bank's support too, or at
	# speed the fork is clamped to ~4 deg and the bike can neither bite into the berm nor flick
	# from one lean to the other)
	var grip_acc := 9.81 * (MU * WeatherGround.grip() * lerpf(_corner_grip(), 1.0, slide) * 0.95 + tan(clampf(absf(bank), 0.0, deg_to_rad(LEAN_MAX))))
	max_st = minf(max_st, atan(wheelbase * grip_acc / (maxf(spd * spd, 0.01) * rel_cos)))
	if not ctrl:
		st_cmd = 0.0
	elif since_ground > 0.08:
		# (user) the fork points into the whip, and swings the other way on the pullback,
		# fading to straight as the bike comes back level. Both air schemes: in the beta one the
		# left stick steers the fork on top of that.
		var lvl := Vector3.UP - fwd * fwd.y
		var air_roll := lvl.normalized().signed_angle_to(up, fwd) if lvl.length_squared() > 0.01 else 0.0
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

	# ---------------- wheels
	var n_ground := 0
	var nsum := Vector3.ZERO
	var compression_speed := 0.0
	var landing_start := ctrl and since_ground > 0.12
	# crossed-up landing assist: armed at the first touchdown after real air time
	if ctrl and since_ground > 0.25 and _land_assist <= 0.0:
		_land_assist = -1.0                  # armed: starts on contact
	if not ctrl:
		_land_assist = 0.0                   # the landing assists are the rider's arms and legs
	_land_k = 0.0
	if _land_assist > 0.0:
		_land_assist = maxf(_land_assist - dt, 0.0)
		_land_k = clampf(_land_assist / LAND_ASSIST_TIME, 0.0, 1.0)
		_land_k = _land_k * _land_k * (3.0 - 2.0 * _land_k)
	var landing_contact := landing_start or _landing_window > 0.0
	_susp_peak = maxf(_susp_peak - dt * 0.6, 0.0)     # remembers the last ~0.15 s of compression
	_land_soak = maxf(_land_soak - dt, 0.0)
	var soak := 1.0 + (LAND_SOAK_REB - 1.0) * smoothstep(0.0, LAND_SOAK_TIME * 0.5, _land_soak) if ctrl else 1.0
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
		var hub: Vector3 = hub_front if front else hub_rear
		var up_w: float = susp_up[wi]
		var ts: float = travel_scale[wi]
		var ray_len := up_w + susp_down + wheel_r
		var origin := xf * (hub + Vector3(0, up_w, 0))
		_wheel_ray.from = origin
		_wheel_ray.to = origin + down_w * ray_len
		var hit := space.intersect_ray(_wheel_ray)
		# contact direction (hub -> touch point) and the surface normal for the ground average
		var cdir := down_w
		var x_best := ray_len - origin.distance_to(hit.position) if not hit.is_empty() else -1.0
		var ground_n: Vector3 = hit.normal if not hit.is_empty() else Vector3.ZERO
		var edge_n := Vector3.ZERO
		if ctrl and edge_feelers_on:
			var travel := fwd if lv.dot(fwd) >= -0.3 else -fwd
			var axis := right if travel == fwd else -right
			var hub_w := xf * hub
			for deg: float in EDGE_FEELERS:
				var dir := down_w.rotated(axis, deg_to_rad(deg)) if axis.length_squared() > 0.5 else down_w
				_wheel_ray.from = hub_w
				_wheel_ray.to = hub_w + dir * (wheel_r + susp_down)
				var eh := space.intersect_ray(_wheel_ray)
				if eh.is_empty():
					continue
				var xe := wheel_r + susp_down - hub_w.distance_to(eh.position)
				if xe > x_best + 0.004:
					x_best = xe
					hit = eh
					cdir = dir
					edge_n = -dir
			_wheel_ray.from = origin
		if hit.is_empty():
			grounded[wi] = false
			_wheel_air[wi] += dt
			_hub_y[wi] = move_toward(_hub_y[wi], -susp_down, dt * 1.5)
			_omega[wi] *= 0.998
			if in_brake > 0.2 and ctrl and (not beta_whip or since_ground <= 0.08):
				_omega[wi] = move_toward(_omega[wi], 0.0, dt * 60.0)
			continue
		grounded[wi] = true
		var wheel_air := _wheel_air[wi]
		_wheel_air[wi] = 0.0
		n_ground += 1
		var p: Vector3 = hit.position
		var n: Vector3 = hit.normal if edge_n == Vector3.ZERO else edge_n
		if edge_n != Vector3.ZERO:
			edge_ticks += 1
			if absf(lean) > deg_to_rad(15.0):
				edge_lean_ticks += 1
		if not ctrl and up.dot(n) < 0.45:
			# riderless and on its side: the wheel feeler grazes the ground and would read a
			# huge compression. The frame / wheel collision shapes slide and tumble it instead.
			grounded[wi] = false
			n_ground -= 1
			continue
		nsum += ground_n if ground_n != Vector3.ZERO else n
		var x := x_best
		_susp_peak = maxf(_susp_peak, x)
		var d := ray_len - x
		_hub_y[wi] = up_w + wheel_r - d
		var vc := lv + av.cross(p - com)
		var x_dot := vc.dot(cdir)
		compression_speed = maxf(compression_speed, x_dot)
		var normal_speed := maxf(-vc.dot(n), 0.0)
		var matched_landing := 0.0
		# a shorter stroke (ts < 1): stiffer, so the bike sags the same share of it, with damping
		# raised to keep the same damping ratio (exactly the V10's numbers at ts = 1)
		var damp_s := 1.0 / sqrt(ts)
		var compression_damping := c_comp * susp_comp[wi] * damp_s
		if landing_contact:
			var grade := smoothstep(0.05, 0.40, -fwd.y)
			var alignment := smoothstep(0.65, 0.97, up.dot(n))
			var pitch_match := 1.0 - smoothstep(0.08, 0.40, absf(fwd.dot(n)))
			matched_landing = grade * alignment * pitch_match
			compression_damping += 500.0 * damp_s * matched_landing * smoothstep(0.02 * ts, 0.13 * ts, x)
			landing_load = maxf(landing_load, normal_speed * lerpf(1.12, 0.72, matched_landing))
			landing_normal_speed = maxf(landing_normal_speed, normal_speed)
		# progression stops climbing at full travel: laid over, the feeler can read past it, and
		# an ever-rising rate there catapults the bike (past full travel the bumper takes over)
		var stroke := up_w + susp_down
		var prog := 1.0 + k_prog * 0.5 * minf(x, stroke) / stroke
		var fs := k_spring / ts * susp_spring[wi] * x * prog + (compression_damping if x_dot > 0.0 else C_REB * damp_s * susp_reb[wi] * soak) * x_dot
		# bottom-out resistance: a firmer bumper that also starts a little earlier in the travel
		var bottom_x := (bottom_x0 - 0.03 * clampf(susp_bottom[wi] - 1.0, 0.0, 1.0)) * ts
		if ctrl and x > bottom_x:
			fs += K_BOTTOM / ts * susp_bottom[wi] * (x - bottom_x)
		if not ctrl:
			# a riderless bike: the same spring / damping ratio scaled to its own weight (the
			# rates for bike + rider fired the 14 kg bike off at 7 g), capped below a catapult
			fs = minf(fs * RIDERLESS_SCALE, BIKE_MASS * 9.81 * 6.0)
		peak_impact = maxf(peak_impact, x_dot)
		var bo := x > 0.2 * ts
		if bo and not _bottomed[wi]:
			bottom_outs += 1
		if bo and landing_contact:
			bottomed_on_landing = true
			var peak_normal := maxf(_landing_normal_speed if _landing_window > 0.0 else 0.0, landing_normal_speed)
			landing_load = maxf(landing_load, peak_normal * 0.85 + 1.0)
			# (was 10.4 / 14.0 m/s: big flat landings threw you off too readily)
			harsh_bottom_out = harsh_bottom_out or (peak_normal > lerpf(15.0, 18.0, matched_landing) * susp_capacity[wi]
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
		# weather: wet dirt, puddles and snow grip less, snow and puddles drag (1 when dry)
		var w_grip := 1.0
		var w_drag := 1.0
		if WeatherGround.active():
			w_grip = WeatherGround.grip_at(p)
			w_drag = WeatherGround.drag_at(p)
		var stop_cap := absf(v_long) * 0.5 * _eff_mass(inverse_mass, inverse_inertia, r, f) / dt
		var f_long := 0.0
		# no pedalling through an edge contact: it would drive the wheel straight up the rock face
		if not front and ctrl and in_throttle > 0.0 and edge_n == Vector3.ZERO:
			f_long += in_throttle * minf(DRIVE_MAX, POWER / maxf(absf(v_long), 0.8))
		# in a shlarp the brake is the back one: the rear slides, the front keeps steering
		# (eased off: a laid-over tyre dragging behind pulls the nose out of the turn; the scrub
		# comes from both tyres sliding sideways)
		var sl := maxf(slide, 1.0 if want_slide else 0.0)     # rear-only from the first tick (no stoppie)
		var brake_share := lerpf(0.45, 0.04, sl) if front else lerpf(0.55, 0.3, sl)
		var brake := (in_brake * BRAKE_F * brake_share) if ctrl else 0.0
		f_long -= signf(v_long) * minf(brake + CRR * fs * w_drag, stop_cap)
		var lat_cap := absf(v_lat) * 0.5 * _eff_mass(inverse_mass, inverse_inertia, r, s) / dt
		var f_lat := clampf(-v_lat * K_LAT, -lat_cap, lat_cap)
		if _land_assist < 0.0:
			_land_assist = LAND_ASSIST_TIME      # first contact after the air
			_land_k = 1.0
		var crossed := absf(Vector2(lv.x, lv.z).angle_to(Vector2(fwd.x, fwd.z))) if Vector2(lv.x, lv.z).length() > 2.0 else 0.0
		var assist := _land_k * landing_assist * (1.0 - smoothstep(deg_to_rad(lerpf(12.0, 40.0, landing_assist)),
			deg_to_rad(lerpf(30.0, 60.0, landing_assist)), crossed))
		var fv := Vector2(f_lat * lerpf(1.0, LAND_SCRUB, assist), f_long)
		var fmax := MU * fs * w_grip
		var cg := lerpf(_corner_grip(), 1.0, sl)
		var fe := Vector2(fv.x / cg, fv.y)
		if fe.length() > fmax:
			fe = fe.normalized() * fmax
		fv = Vector2(fe.x * cg, fe.y)
		var force := n * fs + s * fv.x + f * fv.y
		st.apply_force(force, p - xf.origin)
		if assist > 0.0:
			# the rider's legs and arms take the sideways part of the landing: the impact and
			# the tyre scrub don't lever the bike over (without this a hard landing a few
			# degrees off the ground's tilt flicked the bike flat in 0.1 s)
			var roll_tq := (p - com).cross(force).dot(fwd)
			st.apply_torque(-fwd * roll_tq * LAND_ROLL_ABSORB * assist)
		var locked := brake > 0.0 and absf(f_long) >= fmax * 0.98
		_omega[wi] = 0.0 if locked else v_long / wheel_r
		if fs > 30.0:
			contact_position[wi] = p
			contact_speed[wi] = absf(v_long)
			var slip := absf(v_lat) + (absf(v_long) * 0.4 if locked else 0.0)
			contact_skid[wi] = smoothstep(0.15, 2.5, slip) * smoothstep(0.8, 5.0, absf(v_long))
		if ctrl and fs > 30.0:
			var surface := hit.collider as Terrain
			if surface:
				dust.dirt = surface.trail_surface(p)
			else:   # rocks (TrailRocks) throw no dust
				dust.dirt = 0.0 if hit.collider is Object and (hit.collider as Object).get_meta("surface", "") == "rock" else 1.0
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
	if _land_k > 0.0 and n_ground > 0:
		# the rider swings the bike straight under them (nose to the direction of travel)
		var vg := lv - avg_normal * lv.dot(avg_normal)
		var fg := fwd - avg_normal * fwd.dot(avg_normal)
		if vg.length() > 2.0 and fg.length_squared() > 0.01:
			var ang := fg.normalized().signed_angle_to(vg.normalized(), avg_normal)
			if absf(ang) < deg_to_rad(60.0):
				var rate := av.dot(avg_normal)
				st.apply_torque(avg_normal * clampf(ang * LAND_YAW_GAIN - rate * LAND_YAW_DAMP,
					-LAND_YAW_MAX, LAND_YAW_MAX) * _land_k * landing_assist)
	if ctrl and n_ground > 0 and since_ground > 0.25:
		_land_soak = LAND_SOAK_TIME             # down from real air: the legs soak up the rebound
	if landing_start and n_ground > 0 and _landing_window <= 0.0 and landing_load > 0.8:
		# square to the ground and going its way: a clean landing (feedback pulse)
		var lv_n := lv.normalized() if lv.length() > 0.5 else fwd
		last_landing_clean = up.dot(avg_normal) > 0.94 and absf(fwd.dot(avg_normal)) < 0.2 and absf(yaw_off) < deg_to_rad(12.0)
		if landing_assist < 0.999:
			# cased it: came down onto flat or rising ground (not a down-slope landing): the impact
			# eats speed, more the harder it was
			var down_slope := smoothstep(0.05, 0.3, avg_normal.dot(Vector3(lv_n.x, 0.0, lv_n.z)))
			var cased := (1.0 - down_slope) * smoothstep(3.5, 9.0, landing_normal_speed)
			var hv_l := Vector3(lv.x, 0.0, lv.z)
			if cased > 0.0 and hv_l.length() > 1.0:
				st.apply_central_impulse(-hv_l.normalized() * mass * minf(hv_l.length() * 0.22, 3.0) * cased * (1.0 - landing_assist))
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
		# what's held on the lip (Lip-loaded whips): follows the input up at once, fades in ~0.25 s
		if not airborne:
			var wv := Vector2(in_whip, in_rear_whip)
			for c in 2:
				if absf(wv[c]) >= absf(_lip_whip[c]) or signf(wv[c]) != signf(_lip_whip[c]):
					_lip_whip[c] = wv[c]
				else:
					_lip_whip[c] = move_toward(_lip_whip[c], 0.0, dt * 4.0)
		elif not _was_airborne:
			# takeoff
			_air_lip = _lip_whip if lip_whips else Vector2.ZERO
			if lip_whips and _air_lip.length() > 0.1:
				# thrown into the whip off the lip: the same way the air controls lay it over
				var roll_dir := _air_lip.x + _air_lip.y * (55.0 / 68.0)
				var yaw_dir := -_air_lip.x + _air_lip.y * 1.2
				st.apply_torque_impulse((fwd * clampf(roll_dir, -1.0, 1.0) * 9.0 + up * clampf(yaw_dir, -1.0, 1.0) * 5.0) * whip_strength)
			if side_weight and not lip_whips and absf(_side) > 0.3:
				# hips held to one side into the pop: the bike leaves the ground already tipping over
				st.apply_torque_impulse(fwd * _side * 4.5 * whip_strength)
			if pump_pop:
				# body english at takeoff: lean back lifts the nose, forward keeps it down
				st.apply_torque_impulse(right * clampf(in_pitch - in_weight, -1.0, 1.0) * 7.0)
		_was_airborne = airborne
		if not airborne:
			_td_air = false
		var s_cmd := clampf(in_whip + in_rear_whip, -1.0, 1.0) if side_weight and not airborne else 0.0
		_side = move_toward(_side, s_cmd, dt * 5.0)
		var w_cmd := clampf(in_weight - in_pitch, -1.0, 1.0) if weight_shift and not airborne else 0.0
		weight = move_toward(weight, w_cmd, dt * 5.0)
		if not airborne:
			_whip_pitch_lock = INF
			# rider body english: hold the target lean
			var g := 1.0 if n_ground == 2 else 0.55
			# past the target (tyres saturated, bike falling in) the rider picks it up harder:
			# a carve or shlarp past grip slides instead of lowsiding
			var over := (absf(lean) - absf(lean_target)) if signf(lean) == signf(lean_target) or absf(lean_target) < 0.05 else 0.0
			# (only riding on both wheels, roughly level fore-aft: not in wheelies / loop-outs)
			var riding := 1.0 if n_ground == 2 and absf(fwd.dot(avg_normal)) < 0.45 else 0.0
			var pick := smoothstep(0.02, 0.25, over) * riding
			# (user: more nimble) rider body lean ~40% stiffer, damping scaled to match so it doesn't
			# wobble; only riding on both wheels (in a wheelie / loop-out it would hold the bike up)
			var nimble := 0.0 if legacy_turning else riding      # legacy: the old, softer body lean
			var tq_cap := lerpf(760.0, 1000.0, nimble) + 2200.0 * pick
			var tq := clampf((lerpf(1500.0, 2100.0, nimble) + 4000.0 * pick) * (lean_target - lean)
					- (lerpf(380.0, 450.0, nimble) + 450.0 * pick) * lean_rate,
					-tq_cap, tq_cap) * g
			# hard guard: never lay it down far enough for the rider to touch (torso ~75 deg)
			# (relative to the ground: on a berm wall the bike can lie much further over)
			var rel_lean := atan2(-right.dot(avg_normal), up.dot(avg_normal)) if n_ground > 0 else lean
			# (a shlarp lays it further: the torso only meets flat ground at ~82 deg)
			var guard := smoothstep(deg_to_rad(lerpf(50.0, 62.0, slide)), deg_to_rad(lerpf(58.0, 68.0, slide)),
					absf(rel_lean)) * riding
			tq -= signf(rel_lean) * guard * (2600.0 + 500.0 * maxf(lean_rate * signf(lean), 0.0))
			st.apply_torque(fwd * tq)
			# turn-in assist: on both wheels, steering, not sliding
			if not legacy_turning and TURN_ASSIST > 0.0 and riding > 0.0 and slide < 0.05 and spd > 2.0:
				var want_yaw := -9.81 * tan(lean_target) / maxf(spd, 3.0)
				var have_yaw := av.dot(avg_normal)
				var t_turn := clampf((want_yaw - have_yaw) * TURN_ASSIST_GAIN, -TURN_ASSIST_MAX, TURN_ASSIST_MAX)
				st.apply_torque(avg_normal * t_turn * TURN_ASSIST * absf(steer_cmd) * f_spd)
			# weight shift fore/aft (wheelies / manuals). No angle limit: leaning back drives the
			# nose up at a rate, quick off the ground and slow near the balance point (combined
			# mass over the rear axle, ~40°), so tapping / feathering can hold it there. Keep
			# holding past it and gravity takes over: you loop out. Lean forward to save it.
			var pitch_g := asin(clampf(fwd.dot(avg_normal), -1.0, 1.0))
			var pitch_rate := av.dot(right)
			var com_b := center_of_mass - hub_rear
			var balance := atan2(-com_b.z, maxf(com_b.y + wheel_r, 0.1))
			var com_f := center_of_mass - hub_front
			# nose manual balance: the combined mass straight over the front contact patch
			var nose_balance := atan2(maxf(com_f.z, 0.02), maxf(com_f.y + wheel_r, 0.1))
			var on_back: bool = pitch_g > deg_to_rad(4.0) and grounded[0] and not grounded[1]
			var on_nose: bool = pitch_g < deg_to_rad(-4.0) and grounded[1] and not grounded[0]
			if pitch_g > deg_to_rad(4.0) or on_nose:
				# the rider's own hips / arms soak up pitch motion while on one wheel
				st.apply_torque(right * -MANUAL_DAMP * pitch_rate)
			if on_back or on_nose:
				# the wheel ray runs along the bike's down axis, so on one wheel it meets the ground
				# R·sin(pitch) off the real contact patch: put back the moment that loses, or the
				# balance point never arrives (same sign both ways)
				st.apply_torque(right * mass * 9.81 * wheel_r * sin(pitch_g))
			_nose_manual = on_nose
			# (the front ray runs along the bike's down axis: well past vertical-ish it loses the
			# ground, so don't ask for contact, just that the rear's up and it was down a moment ago)
			if not grounded[0] and since_ground < 0.25 and -pitch_g > nose_balance + deg_to_rad(NOSE_OVER):
				_do_crash.call_deferred("Over the bars")
			if in_pitch > 0.05:
				var near := smoothstep(0.0, balance, pitch_g)
				var want_rate := in_pitch * lerpf(MANUAL_LIFT_RATE, MANUAL_TOP_RATE, near)
				var tp := clampf(MANUAL_RATE_GAIN * (want_rate - pitch_rate), -MANUAL_SAVE_TQ, 950.0)
				st.apply_torque(right * tp)
			elif in_pitch < -0.05 and grounded[1] and fwd_speed > 0.5:
				# nose manual: the mirror of the manual, about the front axle. Weight forward lifts
				# the rear at a rate, quick at first and slow near the balance point so it can be
				# feathered there; hold on past it and you go over the bars. Ease off to set it down.
				var nd := -pitch_g
				var near_n := smoothstep(0.0, nose_balance, nd)
				var want_n := in_pitch * lerpf(NOSE_LIFT_RATE, NOSE_TOP_RATE, near_n)    # (negative: nose down)
				var tn := clampf(MANUAL_RATE_GAIN * (want_n - pitch_rate), -NOSE_TQ, NOSE_SAVE_TQ)
				st.apply_torque(right * tn)
			elif in_pitch < -0.05:
				st.apply_torque(right * in_pitch * 380.0)
			# pop load_t: rider drives the bike into the ground
			if in_pop:
				load_t = minf(load_t + dt, 0.4)
				st.apply_central_force(-avg_normal * 650.0)
				if pump_pop and n_ground > 0 and fwd_speed > 1.0:
					# pumping: pressing into a down-slope drives the bike forward (into a rise
					# costs a little)
					var slope := clampf(avg_normal.dot(fwd), -0.5, 0.5)
					st.apply_central_force(fwd * 650.0 * slope * (1.3 if slope > 0.0 else 0.45))
		else:
			_air_control(st, fwd, right, up, lv, av)
		# pop on release
		if _pop_was and not in_pop:
			if since_ground < 0.15 and load_t > 0.04:
				var k := clampf(load_t / 0.3, 0.4, 1.0) * pop_strength
				if pump_pop:
					# compressed into the lip: the suspension gives it back
					k *= 1.0 + 0.3 * smoothstep(0.04, 0.14, _susp_peak)
				var pdir := (avg_normal + Vector3.UP).normalized()
				# Weight shift: weight forward pops the rear up (nose stays down), back lifts the nose
				var fw := smoothstep(0.3, 0.9, weight) if weight_shift else 0.0
				var bw := smoothstep(0.3, 0.9, -weight) if weight_shift else 0.0
				st.apply_central_impulse(pdir * mass * 4.6 * k * lerpf(1.0, 0.4, fw))
				st.apply_torque_impulse(right * (12.0 + 6.0 * bw - 36.0 * fw) * k)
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


func _corner_grip() -> float:
	return (1.0 if legacy_turning else CORNER_GRIP) * (1.0 + 0.15 * _hips_out)


func _air_control(st: PhysicsDirectBodyState3D, fwd: Vector3, right: Vector3, up: Vector3, lv: Vector3, av: Vector3) -> void:
	# The sticks request angular speed. Bounded torque builds momentum into a trick
	# and actively slows it when the player eases off or changes direction.
	var pitch_command := air_pitch_input()
	var pitch_input := signf(pitch_command) * smoothstep(0.1, 1.0, absf(pitch_command))
	var spin_mix := smoothstep(0.2, 0.45, absf(in_steer))
	var spin_input := signf(in_steer) * smoothstep(0.2, 1.0, absf(in_steer))
	var settle_beta := beta_whip and maxf(absf(in_steer), maxf(absf(in_whip), absf(in_rear_whip))) < 0.10
	var wanted_roll := in_whip * deg_to_rad(68.0)
	# Lip-loaded whips: a whip the same way as the one held on the lip keeps full authority
	var auth := 1.0
	if lip_whips:
		var same := maxf(_air_lip.x * signf(in_whip) if absf(in_whip) > 0.1 else 0.0,
			_air_lip.y * signf(in_rear_whip) if absf(in_rear_whip) > 0.1 else 0.0)
		auth = lerpf(0.5, 1.0, clampf(same, 0.0, 1.0))
	if BodyPoses.use_whips_in_air and not _pose_target.is_empty() and not _pose_state.begins_with("fp_"):
		# the pose's lay-over sets how far the whip lays the bike down (39° -> the classic 68°)
		var lay := clampf(float(_pose_target.get("lay_over", 0.0)) * WHIP_ROLL_PER_LAY, 0.0, 85.0)
		wanted_roll = (in_whip if analog_whips else signf(in_whip)) * deg_to_rad(lay)
	var wanted_yaw := -in_whip * deg_to_rad(40.0)
	if beta_whip:
		# Front and rear can countersteer or work together. Holding them on
		# opposite sides deliberately blends into the normal capped spin.
		# Analog whips (setting): off, any push of the rear whip lays it all the way, like the front
		var rear := in_rear_whip if analog_whips else signf(in_rear_whip)
		wanted_roll += deg_to_rad(rear * 55.0 - in_steer * 13.0)
		wanted_yaw += deg_to_rad(rear * 48.0 - in_steer * 18.0)
		wanted_roll = clampf(wanted_roll, -deg_to_rad(72.0), deg_to_rad(72.0))
		wanted_yaw = clampf(wanted_yaw, -deg_to_rad(65.0), deg_to_rad(65.0))
		spin_mix = smoothstep(0.65, 0.98, -in_steer * in_rear_whip)
	if steer_turndowns and absf(in_whip) > 0.2 and signf(in_steer) == signf(in_whip):
		# bars pushed down the way it's laid over: the nose swings round with the lay-over
		# (simple air controls: steering the same way as the whip turns down instead of spinning;
		# steering the other way still spins)
		# (user's reference clip: laid flat first, ~85-90 deg, then the front wheel drops toward
		# the ground until the bike is nearly upright on its nose from behind, rear wheel up)
		var td := smoothstep(0.35, 0.9, absf(in_steer))
		_td_air = _td_air or td > 0.5
		var lvl_td := Vector3.UP - fwd * fwd.y
		var roll_td := absf(lvl_td.normalized().signed_angle_to(up, fwd)) if lvl_td.length_squared() > 0.01 else 0.0
		var drop := smoothstep(deg_to_rad(35.0), deg_to_rad(75.0), roll_td)     # the turn-down follows the lay-over
		# The pose itself, not roll / heading targets: laid flat, the front dropping barely changes
		# the heading the yaw control measures, so it kept turning and flipped the rider round
		# (user). Target: along the flight path, rolled over, then the nose turned toward the ground
		# about the bike's own up axis.
		var path_h := Vector3(lv.x, 0.0, lv.z)
		if path_h.length_squared() < 1.0:
			path_h = Vector3(fwd.x, 0.0, fwd.z)
		if path_h.length_squared() > 0.0001:
			path_h = path_h.normalized()
			var t_up := Vector3.UP.rotated(path_h, signf(in_whip) * deg_to_rad(TURNDOWN_ROLL))     # the way a whip lays it
			var down_a := deg_to_rad(TURNDOWN_DROP) * drop
			var t_fwd := path_h.rotated(t_up, down_a)
			if t_fwd.y > 0.0:
				t_fwd = path_h.rotated(t_up, -down_a)          # whichever way points the front down
			_td_basis = Basis(t_fwd.cross(t_up).normalized(), t_up, -t_fwd)
			_td_k = td
		if not beta_whip:
			spin_mix *= 1.0 - td
	wanted_roll *= auth
	wanted_yaw *= auth
	var pitch := asin(clampf(fwd.y, -1.0, 1.0))
	var path := asin(clampf(lv.normalized().y, -1.0, 1.0)) if lv.length() > 2.0 else 0.0
	var upright := smoothstep(-0.05, 0.35, up.y)
	var hold_pitch := clampf((path * 0.7 - pitch) * 4.5, -1.9, 1.9) * upright * air_assist
	# whip swinging back (input let go, bike still rolled / yawed off): keep the nose exactly where
	# it was when the whip was let go: no lift from the swing, no pull toward the flight path (user)
	var whip_in := maxf(absf(in_whip), absf(in_rear_whip))
	var level_now := Vector3.UP - fwd * fwd.y
	var roll_now := level_now.normalized().signed_angle_to(up, fwd) if level_now.length_squared() > 0.01 else 0.0
	var whipped_off := absf(roll_now) > deg_to_rad(6.0) or absf(yaw_off) > deg_to_rad(6.0)
	if whip_in < 0.1 and whipped_off and absf(pitch_command) < 0.1 and upright > 0.5:
		# the hold follows the nose down while it is still settling (whip momentum) and never
		# lets it rise again: "stays at whatever angle it was at"
		_whip_pitch_lock = minf(_whip_pitch_lock, pitch)
		hold_pitch = 0.0         # held below in the world frame (laid over, the bike's own pitch
								 # axis points nearly straight up and cannot hold the nose)
	else:
		_whip_pitch_lock = INF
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
		# swinging back toward straight (input eased off) is slower than whipping out (user)
		var roll_rate := AIR_WHIP_RATE if absf(wanted_roll) >= absf(roll) - 0.02 else (AIR_WHIP_RATE if _td_air else AIR_WHIP_RETURN_RATE)
		roll_goal = clampf((wanted_roll - roll) * 8.0 * whip_strength,
			-roll_rate, roll_rate) * whip_assist
	var yaw_goal := 0.0
	if absf(yaw_off) < deg_to_rad(85.0):
		var yaw_gain := 8.0 if settle_beta else 6.0
		var yaw_rate := 3.0 if absf(wanted_yaw) >= absf(yaw_off) - 0.02 else (3.0 if _td_air else AIR_YAW_RETURN_RATE)
		yaw_goal = clampf((wanted_yaw - yaw_off) * yaw_gain * whip_strength, -yaw_rate, yaw_rate) * whip_assist
	yaw_goal = lerpf(yaw_goal, -spin_input * AIR_SPIN_RATE, spin_mix)

	var goal := Vector3(pitch_goal, yaw_goal, roll_goal).limit_length(4.7)
	if _td_k > 0.0:
		# turndown: turn straight toward the target pose (rotation from now to it, in bike axes)
		var q := (_td_basis * global_basis.inverse()).orthonormalized().get_rotation_quaternion()
		var ang := q.get_angle()
		var ax := q.get_axis() if ang > 0.001 else Vector3.ZERO
		if ang > PI:
			ang -= TAU
		var w := ax * ang * 6.0 * whip_strength
		var td_goal := Vector3(w.dot(right), w.dot(up), w.dot(fwd)).limit_length(4.5)
		goal = goal.lerp(td_goal, _td_k)
		_td_k = 0.0
	var t_pitch := clampf((goal.x - av.dot(right)) * 155.0, -235.0, 235.0)
	var yaw_torque := 192.0 if settle_beta else 150.0
	var t_yaw := clampf((goal.y - av.dot(up)) * (132.0 if settle_beta else 105.0), -yaw_torque, yaw_torque)
	var t_roll := clampf((goal.z - av.dot(fwd)) * 180.0, -365.0, 365.0)
	# Air assist: with nothing held on an axis, how hard the bike is brought back / held still
	# (lower: it carries on turning the way you threw it)
	if air_assist < 0.999:
		var idle_k := lerpf(0.3, 1.0, air_assist)     # (0%: the rider's body still damps it a little)
		if absf(pitch_command) < 0.1:
			t_pitch *= idle_k
		if whip_in < 0.1 and absf(in_steer) < 0.15:
			t_roll *= idle_k
			t_yaw *= idle_k
	if _whip_pitch_lock != INF:
		t_pitch = 0.0
		var flat_fwd := Vector3(fwd.x, 0.0, fwd.z)
		if flat_fwd.length_squared() > 0.04:
			var nose_axis := fwd.cross(Vector3.UP).normalized()     # + = nose up (world)
			var want := clampf((_whip_pitch_lock - pitch) * 7.0, -2.5, 0.0)
			st.apply_torque(nose_axis * clampf((want - av.dot(nose_axis)) * 520.0, -800.0, 800.0) * lerpf(0.3, 1.0, air_assist))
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
	# the rider is gone: what is left is a light bike with a low centre of mass. The body's
	# velocity is its centre of mass's: move it to the bike's own (spinning bodies move
	# differently at the frame than at the rider's chest)
	var old_com := global_transform.basis * center_of_mass
	var new_com := global_transform.basis * BIKE_COM
	linear_velocity += angular_velocity.cross(new_com - old_com)
	_set_rider_physics(false)
	rider.visible = false


func reset_to(xf: Transform3D, initial_velocity := Vector3.ZERO) -> void:
	is_crashed = false
	slide = 0.0
	_rider_body = RiderBody.new()
	_body_frame_ok = false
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
	t.origin += Vector3.UP * (wheel_r + 0.08)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, t)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, initial_velocity)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	global_transform = t
	linear_velocity = initial_velocity
	angular_velocity = Vector3.ZERO
	reset_physics_interpolation()


# =====================================================================  visuals

# ------------------------------------------------------------------ rider body

func _physics_process(delta: float) -> void:
	# Weight shift: the rider's weight fore / aft moves the centre of mass (only re-set on change)
	if not is_crashed and not freeze:
		var want_com := RIDER_COM + Vector3(0.0, 0.0, -weight * WEIGHT_COM)
		if want_com.distance_squared_to(_com_set) > 1e-6:
			center_of_mass = want_com
			_com_set = want_com
	else:
		_com_set = Vector3.INF          # crashed: the riderless bike's own centre (set on reset)
	_ip_steer = steer
	_ip_hub = _hub_y.duplicate()
	if not use_rider_body or freeze or is_crashed or rider == null:
		_ip_body_ok = false
		return
	# this runs before the physics step: compare the body with where the bike will be after it
	var com := global_transform * center_of_mass
	var now := global_transform
	var spin_angle := angular_velocity.length() * delta
	var next_basis := (Basis(angular_velocity.normalized(), spin_angle) * now.basis) if spin_angle > 1e-7 else now.basis
	var next_com := com + linear_velocity * delta
	var next := Transform3D(next_basis, next_com - next_basis * center_of_mass)
	var frame := next * rider.transform
	_update_pose_target(delta)
	# hang / lower / forward are measured in the body's frame (lower = down along the body)
	var pose_off := _pose_offset(body_pose, _rider_body.local_basis(frame) if _rider_body.is_primed() else Basis())
	_last_pose_off = pose_off
	var rest := rider.rest_pelvis() + pose_off
	var point := frame * rest
	var point_vel := linear_velocity + angular_velocity.cross(point - next_com)
	var travel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	travel = travel.normalized() if travel.length() > 2.0 else Vector3.ZERO
	var air_pose := _pose_state == "air" or _pose_state == "air_land" or _pose_state == "tuck"
	var roll_w := smoothstep(0.05, 0.6, absf(_pose_stick.x)) if air_pose and BodyPoses.use_whips_in_air else 0.0
	_body_frame = frame
	_body_frame_ok = true
	_rider_body.step(delta, frame, rest, point_vel, angular_velocity, travel, since_ground > 0.08,
		_pose_rel(body_pose, signf(lean) if absf(lean) > 0.02 else signf(_pose_stick.x)), roll_w)
	# the limbs set the limits: hands on the grips, feet on the pedals
	var cb := _rider_body.local_basis(frame)
	var pel := rest + _rider_body.local_offset(frame, rest)
	var reached := rider.clear_bike(rider.reach_pelvis(pel, cb), cb)
	if reached.distance_squared_to(pel) > 0.000001:
		_rider_body.apply_reach(frame, reached, point_vel)
	var lp := frame.affine_inverse() * _rider_body.pos
	var lb := Quaternion(_rider_body.local_basis(frame).orthonormalized())
	_ip_lp = [_ip_lp[1] if _ip_body_ok else lp, lp]
	_ip_lb = [_ip_lb[1] if _ip_body_ok else lb, lb]
	_ip_body_ok = true


## Pose rotation relative to the bike (euler YXZ: x chest, y hip twist, z lay-over roll).
## side: which way the bike is laid over (sign of lean).
static func _pose_rel(p: Dictionary, side: float) -> Vector3:
	return Vector3(deg_to_rad(float(p["chest"])), deg_to_rad(float(p["hip_twist"])),
		side * deg_to_rad(float(p["lay_over"])))


## Pelvis offset of a pose in bike space: hang (side), lower (down), fwd (back +) along body_rel
## (the body's orientation relative to the bike, without the chest bend).
static func _pose_offset(p: Dictionary, body_rel: Basis) -> Vector3:
	var e := body_rel.get_euler(EULER_ORDER_YXZ)
	var upright := Basis(Vector3.BACK, e.z) * Basis(Vector3.UP, e.y)
	return upright * Vector3(float(p["hang"]), -float(p["lower"]), float(p["fwd"]))


## Which pose context the rider is in: ground, preload, landing, air, air_land, tuck.
func _body_pose_state() -> String:
	var airborne := since_ground > 0.08
	if not airborne and BodyPoses.start_on_lip and grounded[0] and not grounded[1] and fwd_speed > 4.0 			and absf(in_whip) > 0.2:
		airborne = true     # "Start on the lip": whip positions begin as the front wheel leaves
	if airborne:
		if in_pop:
			return "tuck"
		return "air_land" if _landing_soon() else "air"
	if in_pop:
		return "preload"
	if _landing_crouch > 0.3:
		return "landing"
	return "ground"


## Seconds of flight ahead the rider starts reaching for the landing (ABOUT TO LAND pose).
const LAND_REACH_TIME := 0.35

## Coming down and the ground is less than LAND_REACH_TIME of flight away: one ray along the fall
## from the bike to where it will be then (plus the wheels' reach below the frame). Called from
## _physics_process, so the physics space can be read.
func _landing_soon() -> bool:
	if linear_velocity.y > -0.5 or since_ground < 0.15:
		return false
	var t := LAND_REACH_TIME
	var from := global_position
	var to := from + linear_velocity * t + Vector3(0.0, -4.9 * t * t - 0.6, 0.0)
	_reach_ray.from = from
	_reach_ray.to = to
	_reach_ray.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_ray(_reach_ray).is_empty()

var _reach_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)


func _update_pose_target(delta: float) -> void:
	var pitch_in := in_pitch - (weight if weight_shift and since_ground < 0.08 else 0.0)
	var stick := Vector2(in_whip, -pitch_in).limit_length(1.0)
	var state := _body_pose_state()
	# first-person views keep the old pose-free body (the view looked wrong with poses on)
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam and bool(cam.get_meta("onboard", false)):
		state = "fp_" + state
		stick = Vector2.ZERO
	if stick.distance_squared_to(_pose_stick) > 0.0004 or state != _pose_state or _pose_rev != BodyPoses.revision 			or _pose_target.is_empty():
		_pose_stick = stick
		_pose_state = state
		_pose_rev = BodyPoses.revision
		_pose_target = _neutral_pose() if state.begins_with("fp_") else BodyPoses.blend(stick, state)
	if body_pose.is_empty():
		body_pose = _pose_target.duplicate()
		return
	# carve (day2video4): on hard ground lean the body blends into the CARVE pose of that side
	var target := _pose_target
	if state == "ground":
		var carve := smoothstep(0.22, 0.55, absf(lean)) * smoothstep(4.0, 8.0, fwd_speed)
		if carve > 0.01:
			var cp := BodyPoses.pose("carve_right" if lean > 0.0 else "carve_left")
			target = _pose_target.duplicate()
			for key: String in target:
				target[key] = lerpf(float(target[key]), float(cp.get(key, target[key])), carve)
	var k := 1.0 - exp(-9.0 * delta)
	for key: String in target:
		body_pose[key] = lerpf(float(body_pose.get(key, 0.0)), float(target[key]), k)


## All physics params zero, look params at rest: the body moves only as the physics makes it.
static func _neutral_pose() -> Dictionary:
	var out := {}
	for p: String in BodyPoses.PHYSICS:
		out[p] = 0.0
	for p: String in BodyPoses.LOOK:
		out[p] = float(BodyPoses.LOOK[p][2])
	return out


## Pose editor: hang the bike still where it is and hold the rider exactly in pose id, laid over
## as the pose says, with the body upright. Call again to switch poses; end_preview() resumes.
## at: optional transform to hold the bike at (the Garage shows it upright in the sky).
func preview_pose(id: String, at: Variant = null) -> void:
	if _preview_id == "":
		var yaw := Vector3(-global_basis.z.x, 0.0, -global_basis.z.z)
		yaw = yaw.normalized() if yaw.length_squared() > 0.01 else Vector3.FORWARD
		_preview_xf = Transform3D(Basis.looking_at(yaw, Vector3.UP), global_position + Vector3.UP * 0.4)
		if at is Transform3D:
			_preview_xf = at
		_preview_freeze = freeze
		freeze = true
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	_preview_id = id
	_update_preview()


func end_preview() -> void:
	if _preview_id == "":
		return
	_preview_id = ""
	freeze = _preview_freeze
	_rider_body = RiderBody.new()
	_body_frame_ok = false


func is_previewing() -> bool:
	return _preview_id != ""


func _update_preview() -> void:
	var p := BodyPoses.pose(_preview_id)
	body_pose = p
	_pose_target = p
	var info := BodyPoses.pose_info(_preview_id)
	var side := signf((info[4] as Vector2).x)
	if side == 0.0:
		side = 1.0
	var pr := _pose_rel(p, side)
	var rel := RiderBody.pose_relative(Basis(), pr, 1.0)
	# body upright (View: Body upright): the bike lies over and twists under it; the chest angle
	# only bends the torso, so it doesn't tip the bike
	var frame_rel := RiderBody.pose_relative(Basis(), Vector3(0.0, pr.y, pr.z), 1.0)
	var bike_basis := (_preview_xf.basis * frame_rel.inverse()).orthonormalized()
	var bike_xf := Transform3D(bike_basis, _preview_xf.origin)
	global_transform = bike_xf
	var frame := bike_xf * rider.transform
	var rest := rider.rest_pelvis() + _pose_offset(p, frame_rel)
	var reached := rider.reach_pelvis(rest, rel)
	_rider_body.hold(frame, reached, rel)
	_body_frame_ok = false
	_crank = deg_to_rad(float(p["cranks"]))
	_apply_body_to_rider()
	rider.update_pose()
	rider._process(0.0)     # push to the skin now: the world is paused while the editor is open
	_update_bike_visual()


func _apply_body_to_rider() -> void:
	rider.body_on = use_rider_body and _rider_body.is_primed() and not is_crashed
	if rider.body_on:
		var frame := _body_frame if _body_frame_ok else global_transform * rider.transform
		var rest := rider.rest_pelvis()
		var f := _ip_fraction()
		if _ip_body_ok and f < 1.0:
			rider.body_offset = (_ip_lp[0] as Vector3).lerp(_ip_lp[1], f) - rest
			rider.body_basis = Basis((_ip_lb[0] as Quaternion).slerp(_ip_lb[1], f))
		else:
			rider.body_offset = _rider_body.local_offset(frame, rest)
			rider.body_basis = _rider_body.local_basis(frame)
	if not body_pose.is_empty():
		rider.knee_out = Vector2(float(body_pose["knee_out_l"]), float(body_pose["knee_out_r"]))
		rider.elbow_out = Vector2(float(body_pose["elbow_out_l"]), float(body_pose["elbow_out_r"]))
		rider.head_turn = float(body_pose["head_turn"])


## The rider's head in world space, smoothed for rendering (for first-person cameras):
## -z looks forward along the upper body, which follows the rider's body, not the bike.
func head_transform() -> Transform3D:
	var bike_xf := get_global_transform_interpolated() * rider.transform
	var head: Vector3 = rider.seg["head"][0]
	# the camera follows the body's own motion without the body pose (as before the pose system)
	return Transform3D((bike_xf.basis * rider.upper_basis()).orthonormalized(), bike_xf * head)


## Where the rider is looking. On the ground: along the line the bike is turning on (so through
## a berm to its exit), at the trail's skyline ahead: the highest-looking point from the eyes
## (the lip on a jump face, the far trail on flat ground, the edge before a drop). In the air:
## the ground ahead, where the landing is. Worked out once per rendered frame.
func look_target() -> Vector3:
	var frame := Engine.get_process_frames()
	if frame == _lt_frame:
		return _lt_point
	_lt_frame = frame
	var xf := get_global_transform_interpolated()
	var travel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var dir := travel.normalized() if travel.length() > 1.5 else Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z).normalized()
	var p := xf.origin + dir * clampf(speed * 1.1, 5.0, 22.0)
	if terrain == null:
		_lt_point = p
		return p
	if is_crashed:
		_lt_point = p
		return p
	if since_ground > 0.08:
		# in the air: trace the flight forward and look just past where it comes down
		var q := xf.origin
		var qv := linear_velocity
		var t := 0.0
		while t < 2.5:
			qv.y -= 9.8 * 0.05
			q += qv * 0.05
			t += 0.05
			if q.y < _ground_at(q, xf.origin.y) + 0.4:
				break
		var land_dir := Vector3(qv.x, 0.0, qv.z)
		land_dir = land_dir.normalized() if land_dir.length() > 1.0 else dir
		p = q + land_dir * clampf(speed * 0.4, 2.0, 8.0)
		p.y = _ground_at(p, q.y) + 0.3
		_lt_point = p
		return p
	var eye_y := xf.origin.y + 1.5
	# turn rate low-passed: the line through a turn, not every twitch of the bars
	var dt := get_process_delta_time()
	_lt_yaw_rate = lerpf(_lt_yaw_rate, clampf(angular_velocity.y, -2.5, 2.5), 1.0 - exp(-4.0 * dt))
	var yaw_rate := _lt_yaw_rate
	var v := maxf(speed, 2.0)
	var far := clampf(speed * 1.6, 9.0, 30.0)     # ~1.6 s ahead: the eyes are already on what's next
	# the trail's skyline: of the points ahead, the ones that rise highest in view (a lip, a berm
	# wall, the far trail). A soft maximum, so the look slides between them instead of jumping.
	var pts: Array[Vector3] = []
	var slopes: Array[float] = []
	var top := -INF
	var s := 3.0
	while s <= far + 0.01:
		# chord of the arc the bike is on: half the heading change over that distance
		var q := xf.origin + dir.rotated(Vector3.UP, clampf(yaw_rate * s / v * 0.5, -1.0, 1.0)) * s
		q.y = _ground_at(q, xf.origin.y) + 0.3
		var slope := (q.y - eye_y) / s
		pts.append(q)
		slopes.append(slope)
		top = maxf(top, slope)
		s += 1.0
	var sum := Vector3.ZERO
	var wsum := 0.0
	for i in pts.size():
		var w := exp((slopes[i] - top) / 0.04)
		sum += pts[i] * w
		wsum += w
	p = sum / wsum
	_lt_point = p
	return p


## Terrain height under p; level with ref - 0.4 where the bike isn't on the terrain (test pads).
func _ground_at(p: Vector3, ref_y: float) -> float:
	var g: float = terrain.get_height(p.x, p.z)
	return g if absf(g - ref_y) < 12.0 else ref_y - 0.4


## Smoothed world direction the rider's head looks (third-person head aim).
func _update_gaze(delta: float) -> void:
	if is_crashed or not rider.visible or HeadCam.look_mode == 0:
		rider.gaze = Vector3.ZERO
		_gaze_dir = Vector3.ZERO
		return
	var head := head_transform().origin
	var want := look_target() - head
	if want.length_squared() < 0.01:
		return
	want = want.normalized()
	if _gaze_dir == Vector3.ZERO:
		_gaze_dir = want
	else:
		_gaze_dir = _gaze_dir.slerp(want, 1.0 - exp(-7.0 * delta)).normalized()
	var inv := (get_global_transform_interpolated() * rider.transform).basis.orthonormalized().inverse()
	rider.gaze = inv * _gaze_dir
	rider.gaze_up = inv * Vector3.UP


func suspension_travel() -> Vector2:
	return Vector2((_hub_y[1] + susp_down) / (susp_up[1] + susp_down), (_hub_y[0] + susp_down) / (susp_up[0] + susp_down))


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
	if _preview_id != "":
		_update_preview()
		return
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
	_vis_body_lean = lerpf(_vis_body_lean, (in_steer * 0.12 + _side * 0.2) if not airborne else 0.0, k)
	_vis_pitch = lerpf(_vis_pitch, air_pitch_input() if airborne else in_pitch, k)
	_landing_crouch *= exp(-5.5 * delta)
	var pop_crouch := clampf(load_t / 0.25, 0.0, 1.0) if in_pop else 0.0
	var life := _rider_life(delta, airborne)
	rider.crouch = lerpf(rider.crouch, maxf(pop_crouch, _landing_crouch) + life.y, 1.0 - exp(-22.0 * delta))
	rider.lean_fb = _vis_pitch
	rider.body_lean = _vis_body_lean
	rider.counter_roll = _vis_counter_roll
	rider.counter_yaw = _vis_counter_yaw
	rider.hip_shift = lerpf(rider.hip_shift, clampf(_vis_counter_roll * 0.16, -0.12, 0.12) + life.x, k)
	var extension := smoothstep(0.08, 0.30, since_ground) * (1.0 - pop_crouch) if airborne else 0.0
	rider.air_extension = lerpf(rider.air_extension, extension * maxf(whip_pose, 0.25), k)
	rider.steer = lerpf(_ip_steer, steer, _ip_fraction())
	rider.crank = _crank
	if airborne and not body_pose.is_empty():   # feet level the cranks the way the pose says
		_crank = lerp_angle(_crank, deg_to_rad(float(body_pose["cranks"])), 1.0 - exp(-6.0 * delta))
	elif not body_pose.is_empty() and not is_crashed and in_throttle <= 0.05:
		# coasting: the feet bring the pedals level (physicsExampleB: standing on level cranks),
		# whichever foot is nearer the front stays in front
		var want := deg_to_rad(float(body_pose["cranks"]))
		if absf(angle_difference(_crank, want + PI)) < absf(angle_difference(_crank, want)):
			want += PI
		_crank = lerp_angle(_crank, want, 1.0 - exp(-4.0 * delta))
	_apply_body_to_rider()
	if rider.visible:
		rider.update_pose()
	_update_gaze(delta)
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
	_make_visual()
	GarageLook.apply_all(self)


## Garage > Bike > Bike (GarageLook.apply_bike): ride another bike. Cheap when unchanged.
func set_model(i: int) -> void:
	i = clampi(i, 0, MODELS.size() - 1)
	if i == model:
		return
	_use_model(i)
	for w in 2:
		_hub_y[w] = clampf(_hub_y[w], -susp_down, susp_up[w])
		_ip_hub[w] = _hub_y[w]
	for w in mini(_wheel_shapes.size(), 2):
		_wheel_shapes[w].position = hub_rear if w == 0 else hub_front
	if rider:
		rider.rig = rig
		rider.frame_xf = Transform3D()
	if _v10:
		_make_visual()
		apply_paint(GarageLook.get_look())


func _use_model(i: int) -> void:
	model = i
	rig = MODELS[i]
	wheel_r = rig["r"]
	hub_rear = rig["hub_rear"]
	hub_front = rig["hub_front"]
	wheelbase = hub_rear.z - hub_front.z
	susp_down = rig["down"]
	for w in 2:
		susp_up[w] = rig["up"][w]
		travel_scale[w] = 1.0 if i == 0 else (susp_up[w] + susp_down) / (SUSP_UP + SUSP_DOWN)


## Rig nodes and the nodes leading to them ("" = the root): kept across bike swaps.
static func _rig_path(path: String) -> bool:
	if path == "":
		return true
	for p: String in PART_PATHS:
		if p == path or p.begins_with(path + "/"):
			return true
	return false


## Make `old` look like `fresh`: same transforms on the rig nodes, fresh's meshes moved in.
static func _swap_rig(old: Node3D, fresh: Node3D, path: String) -> void:
	old.transform = fresh.transform
	for c in old.get_children():
		var cp := str(c.name) if path == "" else path + "/" + str(c.name)
		if not _rig_path(cp):
			old.remove_child(c)
			c.queue_free()
	for c in fresh.get_children():
		var cp := str(c.name) if path == "" else path + "/" + str(c.name)
		if _rig_path(cp):
			var keep := old.get_node_or_null(NodePath(c.name)) as Node3D
			if keep:
				_swap_rig(keep, c as Node3D, cp)
				continue
		fresh.remove_child(c)
		old.add_child(c)


static var _templates := {}       # model -> its scene, prepared (not in the tree): copies share its meshes


## A fresh copy of a bike's model with the rig nodes (PART_PATHS), unbatched: this bike and
## other riders' (RemoteRider) are built from it.
static func visual_copy(i: int) -> Node3D:
	i = clampi(i, 0, MODELS.size() - 1)
	if not _templates.has(i):
		var t := (load(MODELS[i]["scene"]) as PackedScene).instantiate() as Node3D
		if i == 0:
			_fix_stanchions(t)
		_templates[i] = t
	var c := (_templates[i] as Node3D).duplicate(0) as Node3D
	c.position = Vector3(0, -float(MODELS[i]["down"]), 0)
	return c


func _make_visual() -> void:
	var fresh := visual_copy(model)
	if _v10 == null:
		_v10 = fresh
		add_child(_v10)
	else:
		# switching bikes: keep the rig nodes themselves (the replay recorder, Net and the race
		# ghost hold on to replay_parts()) and swap what hangs off them
		_swap_rig(_v10, fresh, "")
		fresh.free()
	_swing = _v10.get_node("Swingarm")
	_rear_spin = _v10.get_node("Swingarm/RearWheel/RearSpin")
	_steer = _v10.get_node("Steer")
	_fork_lower = _v10.get_node("Steer/ForkLower")
	_front_spin = _v10.get_node("Steer/ForkLower/FrontWheel/FrontSpin")
	_cranks = _v10.get_node("Cranks")
	_pedals = [_v10.get_node("Cranks/PedalL"), _v10.get_node("Cranks/PedalR")]
	for mi: MeshInstance3D in _v10.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	# one draw per material per moving part instead of ~170 (each also drawn into both shadow splits)
	_batch_static_rig_parts()


# ------------------------------------------------------------------ Garage paint

const PAINT_SHADER := preload("res://scripts/garage_paint.gdshader")
## V10 material -> stock hue of its paint (frame red; fork/shock orange accents)
const PAINTABLE := {"M_Frame": 0.0, "M_Fox40_1": 0.08, "M_FoxDHX2": 0.08, "M_DJ_Frame": 0.5}
const PAINT_FRAMES := ["M_Frame", "M_DJ_Frame"]     # frame paint + accents + decals; the rest: fork accents
var _paint := {}          # material name -> ShaderMaterial
const BIKE_KEYS_DEFAULTS := ["frame_on", "frame", "accent_on", "accent", "decal_on", "decal", "fork_on", "fork", "finish"]


## Garage bike look: frame paint / dark accents / decals / fork accents and finish.
## Works on the imported parts and on the web build's batched meshes alike.
func apply_paint(look: Dictionary) -> void:
	if _v10 == null:
		return
	paint_tree(_v10, look, _paint)


## Paint every V10 surface under `root` (this bike, or another rider's copy of it) with its
## own materials from `cache` (material name -> ShaderMaterial).
static func paint_tree(root: Node, look: Dictionary, cache: Dictionary) -> void:
	for k: String in BIKE_KEYS_DEFAULTS:
		if not look.has(k):
			look = look.duplicate()
			look[k] = GarageLook.DEFAULT[k]
	var finish: float = GarageLook.FINISH_ROUGH[clampi(int(look.get("finish", 0)), 0, 3)]
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(i)
			if base == null and mi.get_surface_override_material(i) == null:
				continue
			var name_key := base.resource_name if base else ""
			if not PAINTABLE.has(name_key):
				continue
			var sm := _paint_material(cache, name_key, base as StandardMaterial3D)
			var frame := name_key in PAINT_FRAMES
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


static func _paint_material(cache: Dictionary, key: String, base: StandardMaterial3D) -> ShaderMaterial:
	if cache.has(key):
		return cache[key]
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
	cache[key] = sm
	return sm


## Submit one surface per material and moving rig part instead of submitting
## each spoke, fastener and component separately in WebGL.
## The model's stanchion tubes join their end rings with a twist, so they render as an
## hourglass. Rebuild each as a straight tube between the original end rings, keeping its material.
static func _fix_stanchions(root: Node3D) -> void:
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
	var axis := V10_STEER_AXIS.normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	var out_uv := PackedVector2Array()
	var out_i := PackedInt32Array()
	for side: float in [-1.0, 1.0]:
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
		source.set_meta("batch_hidden", true)
	for anchor: Node3D in groups:
		# merging drops the importer's LODs (wheels alone are ~30k triangles), so rebuild them:
		# far away and in the outer shadow cascades the bike then costs a fraction of that
		var importer := ImporterMesh.new()
		var by_material: Dictionary = groups[anchor]
		for material: Material in by_material:
			importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, (by_material[material] as SurfaceTool).commit_to_arrays(),
				[], {}, material)
		importer.generate_lods(25.0, 60.0, [])
		var combined := importer.get_mesh()
		var instance := MeshInstance3D.new()
		instance.mesh = combined
		instance.set_meta("batched", true)       # RemoteRider rebuilds from the originals
		anchor.add_child(instance)


## How far this rendered frame is between the last two physics ticks (1 = at the latest one:
## paused, frozen, or physics interpolation off).
func _ip_fraction() -> float:
	if freeze or not is_inside_tree() or get_tree().paused or not get_tree().physics_interpolation:
		return 1.0
	return clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)


## Small moves that keep the rider from looking frozen (inspiration clips: a rider is never still).
## Returns (hip sway m, extra crouch 0..1):
##  - pedalling: the hips swing side to side with each stroke and dip twice per turn of the cranks
##  - riding along: slow, small weight shifts and knee bend, so the stance is never a statue
## None of it in the air or in a first-person view (it would bob the camera).
var _pedal_amt := 0.0
var _life_t := 0.0
func _rider_life(delta: float, airborne: bool) -> Vector2:
	var pedalling: bool = in_throttle > 0.05 and grounded[0] and not is_crashed and not airborne
	_pedal_amt = lerpf(_pedal_amt, in_throttle if pedalling else 0.0, 1.0 - exp(-6.0 * delta))
	_life_t += delta
	var cam := get_viewport().get_camera_3d()
	if airborne or is_crashed or (cam and bool(cam.get_meta("onboard", false))):
		return Vector2.ZERO
	var sway := sin(_crank) * 0.035 * _pedal_amt
	var dip := (0.5 - 0.5 * cos(2.0 * _crank)) * 0.14 * _pedal_amt
	var t := _life_t
	var idle := 1.0 - 0.6 * _pedal_amt
	sway += (sin(t * 1.9) * 0.6 + sin(t * 3.1 + 1.3) * 0.4) * 0.012 * idle
	dip += (0.5 + 0.5 * sin(t * 1.3 + 0.7)) * 0.08 * idle
	return Vector2(sway, dip)


func _update_bike_visual() -> void:
	# work in model space (bike space + V10_DROP); travel 0 = topped out
	var drop := Vector3(0, susp_down, 0)
	var f := _ip_fraction()
	var tr_r: float = lerpf(_ip_hub[0], _hub_y[0], f) + susp_down
	var tr_f: float = lerpf(_ip_hub[1], _hub_y[1], f) + susp_down
	# hardtail: the rear wheel is part of the frame, so the whole model rides the rear hub and
	# pitches about it to meet the front; the fork takes what's left, up to its real travel
	if rig["hardtail"]:
		var fork_c := clampf(tr_f - tr_r, 0.0, float(rig["fork"]))
		var lift_f := tr_f - fork_c
		var pitch := atan2(lift_f - tr_r, hub_rear.z - hub_front.z)
		var lift := Transform3D(Basis(Vector3.RIGHT, pitch), Vector3(0, (tr_r + lift_f) * 0.5, 0))
		_v10.transform = Transform3D(Basis(), Vector3(0, -susp_down, 0)) * lift
		if rider:
			rider.frame_xf = lift
		tr_f = fork_c
	else:
		var piv: Vector3 = rig["swing_pivot"] + drop
		var arm := hub_rear - piv
		var arm_len := Vector2(arm.y, arm.z).length()
		var rest := atan2(arm.y, arm.z)
		var want := asin(clampf((hub_rear.y + tr_r - piv.y) / arm_len, -1.0, 1.0))
		_swing.basis = Basis(Vector3.RIGHT, -(want - rest))
	_rear_spin.basis = Basis(Vector3.RIGHT, _spin[0])
	# front: steer about the head-tube axis; lowers + wheel slide up the stanchions along it
	var axis: Vector3 = rig["steer_axis"]
	_steer.basis = Basis(axis.normalized(), -lerpf(_ip_steer, steer, f))
	_fork_lower.position = (hub_front - (rig["steer_pivot"] + drop)) + axis * (maxf(tr_f, 0.0) / axis.y)
	_front_spin.basis = Basis(Vector3.RIGHT, _spin[1])
	# cranks (same phase as Rider._pedal); pedals stay level
	_cranks.basis = Basis(Vector3.RIGHT, _crank + PI)
	for p: Node3D in _pedals:
		p.basis = Basis(Vector3.RIGHT, -(_crank + PI))
