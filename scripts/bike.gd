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

# ---- the bikes: BikeCatalog (bike_catalog.gd) lists them, with how to add one.
# The consts above are the reference (downhill) bike's. Code that rides reads the per-bike values
# below instead (wheel_r, hub_rear, hub_front, wheelbase, susp_up, susp_down, rig).
# Rig points are in BIKE space: model space minus "down" in y (the model is mounted topped out,
# its hubs at _hub_y = -susp_down). Each model uses the same rig node names (PART_PATHS).
# "up" / "down": travel per wheel [rear, fork] above / below the top-out-to-origin line; the
# spring, damping and bumper are scaled to the stroke so the bike sags the same share of it
# (travel_scale).
const DJ_SCENE := "res://assets/dj/dirt_jumper.scn"
const PART_PATHS := ["Swingarm", "Swingarm/RearWheel/RearSpin", "Steer", "Steer/ForkLower",
	"Steer/ForkLower/FrontWheel/FrontSpin", "Cranks", "Cranks/PedalL", "Cranks/PedalR"]
const MODELS := BikeCatalog.BIKES
# handling now (set by _use_model from MODELS; defaults = the V10's constants)
var h_bike_mass := BIKE_MASS
var h_rider_com := RIDER_COM
var h_inertia := RIDER_INERTIA
var h_pop := 1.0
var h_lean_rate := LEAN_IN_RATE
var h_steer_low := 38.0          # deg of steer at walking pace
var h_countersteer := 0.75
var h_power := POWER
var h_top_speed := 0.0           # m/s the drive fades out by (0: none)
var h_air: Array[float] = [1.0, 1.0, 1.0]        # flip / spin / whip rate multipliers
## A motor instead of pedals (BikeCatalog "moto"; empty on a bicycle).
var moto := {}
var mx_tyre := 0
var mx_exhaust := 0
var motor_hp := 80.0             # tweak menu > Ride: power ...
var motor_regen := 0.3           # ... and motor braking, 0..1
var motor_slide := 0.4           # ... and how long the gas in a turn breaks the rear loose, s (0: never)
var engine: PetrolEngine          # ... a petrol one, with gears ("moto" has "gears"); null: electric
var in_clutch := false
var manual_clutch := false
var mx_air_control := false
var manual_gears := false:        # the player changes gear (main.gd: Settings, not in tests)
	set(v):
		manual_gears = v
		if engine:
			engine.manual = v
var motor_load := 0.0            # how hard it's working now: 0..1 driving, 0..-1 braking the wheel (sound)
var _wrist := 0.0                # how far the rider has the throttle open (it takes a moment, also with a key)
var _air_twist := false          # the throttle's been let go since the wheels left the ground
var _wheel_pitch := 0.0          # rad/s the bike's nose is being turned up by the spinning rear wheel (in the air)
const REGEN_F := 500.0           # N at the rear wheel, motor braking at 100 %
const WHEEL_SPIN := 0.9          # kg m^2: a motocross rear wheel with its tyre
const WRIST_GRIP := 0.82         # share of the rear tyre's grip the rider uses for driving, laid over
const WRIST_GRIP_UP := 0.97      # and with the bike upright
## Power slide: the gas in a turn takes the rear tyre's hold on the ground away, so the back runs on
## straight while the front turns in, out to POWER_SLIDE_OUT at full gas; past that it bites again.
const POWER_SLIDE_OUT := 28.0     # deg
const POWER_SLIDE_HOLD := 0.45    # share of what the turn asks of the rear tyre that's left, sliding
const POWER_SLIDE_RATE := 4.0     # /s towards that angle
const MxTraction := preload("res://scripts/mx_traction.gd")
const POWER_SLIDE_EASE := 0.4      # the front turns in this much less than the lean asks for, sliding
const POWER_SLIDE_PUSH := 0.85     # share of the rear tyre's grip the motor may use, sliding
const POWER_SLIDE_GAIN := 600.0   # N m per rad/s off that
const POWER_SLIDE_MAX := 1400.0   # N m
var _slide_was := 0.0
var _slide_out := 0.0            # rad the back's meant to hang out now
var _slide_left := 0.0           # s of it left in this turn (motor_slide), then the tyre hooks up again
var _slide_done := false
var _slide_rest := 0.0           # s off the gas or upright
var _slide_side := 0.0           # which way that turn leans
var _slide_ride := 0.0           # 0..1: the rider holding it, till it's straight again
var power_slide := 0.0           # 0..1: how loose the rear is now
# Cornering like the clips (snow, 2026-12-28): laid over further than a bicycle, driving out on the gas, the front
# light as it stands up. (The rear still only breaks loose for motor_slide seconds.)
const MX_LEAN_FLAT := 50.0        # deg, on flat ground (LEAN_FLAT is a bicycle's)
# the gas while it's still rolling backwards: the engine can't turn the wheel that way, so with enough of it the
# tyre lets go, spins forwards against the ground and throws dirt, until the bike's going the same way and it bites
const SPIN_FROM := 0.5            # m/s backwards
const SPIN_WEIGHT := 16.0         # kg at the tread: the wheel and what turns with it
const SPIN_HOLD := 0.74           # share of the tyre's grip a spinning one has
const SPIN_MOST := Vector2(3.0, 11.0)      # m/s the tread gets to: a little gas, flat out
const SPIN_HOOK := 0.32           # s to bite again, flat out (sooner with less)
const SPIN_SIDE := 0.5            # share of its side grip left: the back steps about
const SPIN_DIG := 1.1             # s of spinning till it's dug through to firm ground and holds like a rolling one
var _spinout := 0.0               # m/s the tread goes faster than the ground, let go like that
var _spin_dug := 0.0              # 0..1: how far down it's dug
# Leaning forwards up a steep climb, on the gas or the pedals (snow, 2026-12-29): the weight's up over the bars, so the
# front stays down, more of the drive can be used and the rear tyre bites. (Anywhere else it lifts the back wheel.)
const CLIMB_FROM := 9.0           # deg uphill: it starts to count ...
const CLIMB_FULL := 18.0          # ... and all of it does
const CLIMB_PEDAL := Vector2(4.0, 10.0)      # the same two, pedalling: that's steep sooner
const CLIMB_LEGS := 0.12          # pedalling grips anyway: standing over the bars puts this much more into it
const CLIMB_LINK := 2.5           # x the spring's load: the most the chain's pull adds (more tops the shock out and the wheel hops)
const CLIMB_GRIP := 0.28          # more grip at the rear
const CLIMB_REACH := 0.30         # m further forward the weight can go, against the front coming up
const CLIMB_SEE := 0.9            # s: a face that ends sooner than this is a jump's, not a climb
const CLIMB_FRONT := 0.09         # share of the weight they keep on the front wheel: no further forward than that takes
var _climb := 0.0                 # 0..1: how much of that there is now
var _climb_out := 0.0             # 0..1: how far forward they've had to go
var _climb_front := 0.0           # the front's share, smoothed
var _climb_flip := false          # (with the stick that flips in the air)
var _climb_on := false            # leaning forwards since a climb: until it's let go that doesn't lift the back or flip it over the top
const MX_GRIP_HOOK := 0.95        # WRIST_GRIP once the rear's hooked up: the knobs dig in
const MX_DRIVE_OUT := 0.55        # share of the rear tyre's grip full gas always gets out of a turn (0.3 at none): it squats and pushes a little wide
const MX_EXIT_TIME := 0.9         # s after the turn the front stays light
const MX_EXIT_LIFT := 1.18        # x what would just lift it
const MX_EXIT_NOSE := Vector2(5.0, 12.0)    # deg up: from here they ease off, here it stops
var _mx_exit := 0.0               # 0..1: driving out of a turn
# Sitting (the Sit button, motorbikes, on the ground): down on the saddle and up to the tank. The rider's
# weight is low and stays put, so the bike leans further, holds its line and keeps its back in; but the
# legs aren't there to soak up rough ground or to push off a lip.
const SIT_DOWN := 5.0             # /s
const SIT_UP := 7.0
const SIT_LEAN := 10.0            # deg further over on flat ground
const SIT_GRIP := 0.21            # more side grip on smooth ground ...
const SIT_ROUGH := 0.34           # ... less this over rough ground
const SIT_FRONT := 0.25           # more steering, up to what the front tyre holds
const SIT_SLIDE := 0.45           # of the power slide's angle kept
const SIT_POP := 0.55             # of a pop's height kept
const SIT_LOW := 0.17             # m the body's weight comes down
const SIT_CALM := 0.8             # x how quickly it's laid over
var in_sit := false
var sit := 0.0                    # 0..1: how far they're down
var _sit_rough := 0.0             # contact_roughness, smoothed over the last few bumps
var sit_button := 0               # the trick button on the same input as Sit (0: none, see _trick_step)
const FRONT_LIGHT := 0.93        # share of what would lift the front wheel they use (leaning back: more)
## How much more bike the rider's got under them than the 102 kg the handling was tuned with: every
## push of theirs that's a plain number of N or Nm is this much bigger. 1 on every bicycle.
var h_heft := 1.0
var h_bike_com := BIKE_COM       # the bike's own, once the rider's off
var h_bike_inertia := BIKE_INERTIA
var h_capacity := 1.0            # x how hard a bottomed-out landing can be


## The motor's own turning speed (rad/s, 0 on a bicycle).
func motor_rate() -> float:
	if engine:
		return engine.rpm / PetrolEngine.RPM
	return absf(_omega[0]) * float(moto["reduction"]) if not moto.is_empty() else 0.0


static func scrub_lip(rise: float, speed_along: float, lay: float) -> float:
	return clampf(rise * 0.27, 0.0, 1.65) * smoothstep(4.0, 11.0, speed_along) * smoothstep(0.12, 1.0, absf(lay))


func compound_grip() -> float:
	if mx_tyre == 1:
		return lerpf(0.97, 1.12, WeatherGround.wet)
	if mx_tyre == 2:
		return lerpf(1.035, 0.89, WeatherGround.wet)
	return 1.0


## Tweak menu > Ride > Motor (GarageLook.apply_bike): look "motor_hp", "motor_regen", "motor_slide" (hundredths of a second).
func apply_motor(look: Dictionary) -> void:
	mx_tyre = clampi(int(look.get("mx_tyre", 0)), 0, 2) if not moto.is_empty() else 0
	mx_exhaust = clampi(int(look.get("mx_exhaust", 0)), 0, 2) if engine else 0
	if moto.is_empty():
		return
	motor_hp = clampf(float(look.get(moto.get("hp_key", "motor_hp"), moto["hp"])), float(moto["hp_min"]), float(moto["hp_max"]))
	motor_regen = clampf(float(look.get("motor_regen", moto["regen"])) / 100.0, 0.0, 1.0)
	motor_slide = clampf(float(look.get("motor_slide", moto["slide"])) / 100.0, 0.0, 3.0)
var model := -1                  # index into MODELS; -1 until _ready picks the Garage one
var rig: Dictionary = MODELS[0]
var wheel_r := R
var hub_rear := HUB_REAR
var hub_front := HUB_FRONT
var wheelbase := WHEELBASE
var susp_up: Array[float] = [SUSP_UP, SUSP_UP]              # [rear, fork] (doubles: the V10 stays exact)
var susp_down := SUSP_DOWN                                  # both wheels: the model is mounted this low
var travel_scale: Array[float] = [1.0, 1.0]                 # stroke / the V10's
var spring_k: Array[float] = [1.0, 1.0]                     # per-bike spring / damping on top (MODELS "spring" / "damp")
var damp_k: Array[float] = [1.0, 1.0]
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
##  rear_k / rear_prog: the shock's spring / progression x the fork's (a DH shock sags more)
## Trail (Dec 17, the default; matched to the reference telemetry clip, "telementry readings"):
##   sag ~16 / 31 % (fork / shock), rough trail up to ~18 / 38 %, a normal jump landing
##   ~55 / 75 %, flat drops and casings bottom out. The rear works about twice as hard as the fork.
## Original: the softer setup before Firm (~12 / 26 % sag; small rocks ~30-40 %).
## Stiff: the least sag and firmest over small rocks, harsher on square edges.
## Firm: the Dec 12 default (~9 / 17 % sag, 4-12 cm rocks use ~20-25 % of the travel).
const SUSP_PRESETS := [
	{"name": "Original", "k": 12000.0, "prog": 0.0, "comp": 750.0, "bottom_x": 0.18},
	{"name": "Trail", "k": 9000.0, "prog": 4.0, "comp": 1300.0, "bottom_x": 0.20, "rear_k": 0.6, "rear_prog": 1.0},
	{"name": "Stiff", "k": 17000.0, "prog": 2.0, "comp": 900.0, "bottom_x": 0.20},
	{"name": "Firm", "k": 16000.0, "prog": 1.5, "comp": 1000.0, "bottom_x": 0.20},
	{"name": "Rollers"},
]
const SUSP_DEFAULT := 1
const SUSP_ROLLERS := 4
var roller_tune := false
# Per end: compression relief, rebound relief and extra deep-stroke support.
# Rear first. The hardtail's rear leg proxy and the MX keep their usual rates.
const ROLLER_SETUP := {
	"v10": [Vector3(0.23,0.10,0.04), Vector3(0.31,0.16,0.04)],
	"dh27": [Vector3(0.38,0.18,0.04), Vector3(0.43,0.24,0.05)],
	"fr29": [Vector3(0.31,0.15,0.16), Vector3(0.39,0.21,0.12)],
}
var _roller_setup: Array = ROLLER_SETUP["v10"]
var k_spring := 9000.0
var k_prog := 4.0
var rear_k := 0.6                  # preset: the shock's spring x the fork's (a DH shock sags more)
var rear_prog := 1.0               # preset: the shock's progression x the fork's
var c_comp := 1300.0
var bottom_x0 := 0.20
const C_REB := 950.0
var c_reb := C_REB              # rebound damping (presets may set "reb")
const K_BOTTOM := 120000.0         # bottom-out bumper past bottom_x0 of travel
## Hydraulic bottom-out: extra compression damping (N per m/s) that comes in over the last half of
## the travel, as in a real downhill shock and fork (player: "I bottom out on almost every jump").
## Without it 2 m to flat used all of the shock on every bike; small bumps don't get this deep.
## Per bike: BikeCatalog "hbo". The tweak menu's Bottom-out scale it.
const HBO := [2200.0, 1000.0]      # rear, fork
const HBO_FROM := 0.45             # share of the travel where it starts ...
const HBO_FULL := 0.95             # ... and where all of it is there
const BOTTOMED := 0.98             # share of the travel that counts as bottomed out (sound, landing jolt)
## After a landing from real air the rider's legs soak up the rebound: for LAND_SOAK_TIME the
## rebound damping is up to LAND_SOAK_REB × stronger (the light trail rebound sprang the bike back
## off the landing: 5.5 m/s in, 1.8 m/s out, airborne again for 0.15 s; user video Dec 13).
const LAND_SOAK_TIME := 0.5
const LAND_SOAK_REB := 2.5


func set_suspension_preset(i: int) -> void:
	# Rollers shares Trail's static sag. Only rigs with a profile change.
	roller_tune = i == SUSP_ROLLERS
	var sp: Dictionary = SUSP_PRESETS[SUSP_DEFAULT if roller_tune else clampi(i, 0, SUSP_PRESETS.size() - 1)]
	k_spring = sp["k"]
	k_prog = sp["prog"]
	rear_k = float(sp.get("rear_k", 1.0))
	rear_prog = float(sp.get("rear_prog", 1.0))
	c_comp = sp["comp"]
	bottom_x0 = sp["bottom_x"]
	c_reb = float(sp.get("reb", C_REB))
	# dev only (-- --susp-set k,prog,comp[,reb]): try a tune without editing the presets
	var args := OS.get_cmdline_user_args()
	var at := args.find("--susp-set")
	if at >= 0 and at + 1 < args.size():
		var v := args[at + 1].split_floats(",")
		k_spring = v[0]
		k_prog = v[1]
		c_comp = v[2]
		if v.size() > 3:
			c_reb = v[3]
		if v.size() > 5:
			rear_k = v[4]
			rear_prog = v[5]


## Suspension tuning (tweak menu), per wheel (0 = rear shock, 1 = fork): multipliers on the stock
## spring, compression / rebound damping and bottom-out resistance.
var susp_spring := PackedFloat32Array([1.0, 1.0])
var susp_comp := PackedFloat32Array([1.0, 1.0])
var susp_reb := PackedFloat32Array([1.0, 1.0])
var susp_bottom := PackedFloat32Array([1.0, 1.0])
## How hard a bottomed-out landing can be before it throws you off (x the stock limit): a firmer
## spring and more bottom-out resistance take more, a soft setup less.
var susp_capacity := PackedFloat32Array([1.0, 1.0])


const TRAVEL_MIN := 0.6            # shortest a fork / shock can be set, x the bike's own travel


func apply_suspension(look: Dictionary) -> void:
	for wi in 2:
		var p := "fork_" if wi == 1 else "shock_"
		# less travel: the stroke ends sooner, the spring and damping scale with it (travel_scale).
		# (a hardtail's rear "travel" is the rider's legs: not adjustable)
		var tr := clampf(float(look.get(p + "travel", 100)) / 100.0, TRAVEL_MIN, 1.0)
		if wi == 0 and rig.get("hardtail", false):
			tr = 1.0
		var full: float = rig["up"][wi] + susp_down
		susp_up[wi] = rig["up"][wi] if tr == 1.0 else full * tr - susp_down
		travel_scale[wi] = 1.0 if rig.get("reference", false) and tr == 1.0 else (susp_up[wi] + susp_down) / (SUSP_UP + SUSP_DOWN)
		susp_spring[wi] = clampf(float(look.get(p + "spring", 100)) / 100.0, 0.5, 2.0)
		susp_comp[wi] = clampf(float(look.get(p + "comp", 100)) / 100.0, 0.25, 3.0)
		susp_reb[wi] = clampf(float(look.get(p + "reb", 100)) / 100.0, 0.25, 3.0)
		susp_bottom[wi] = clampf(float(look.get(p + "bottom", 100)) / 100.0, 0.25, 4.0)
		susp_capacity[wi] = pow((0.4 * susp_spring[wi] + 0.6 * susp_bottom[wi]) * tr, 0.35) * h_capacity


## The preset's per-end spring / progression (0 = rear shock, 1 = fork).
func _end_k(wi: int) -> float:
	return rear_k if wi == 0 else 1.0


func _end_prog(wi: int) -> float:
	return rear_prog if wi == 0 else 1.0


## The shock's real curve on bikes that have one (BikeCatalog "rear"): x the preset's force, by share
## of the stroke. The presets are one generic curve (Trail: 3 x stiffer at the end than at the
## top, near an air shock on a modern frame). A real rear end is the shock's own spring (a coil is a
## straight line; air is firm early, soft in the middle and ramps up at the end) behind a leverage
## ratio that drops through the stroke. Equal to the preset at the bike's sag, so the presets and the
## Garage's tuning keep their meaning: only the shape round it changes.
const CURVE_STEPS := 40
## Real springs (BikeCatalog "springs"): the force at the wheel is worked out from the bike's own
## spring rates, preload and linkage instead of a preset's curve: N by share of the travel, per
## wheel [rear, fork]. The presets still make it softer or firmer (_preset_k), the Garage too.
##   rear {"rate": the shock's spring, N/mm, "preload": mm, "stroke_mm": the shock's stroke at even
##        steps of wheel travel (tools/prep_bike.gd prints it), "unsprung": kg}
##   fork {"rate": both legs, N/mm, "preload": mm, "air": N of the air trapped in the legs at rest,
##        "air_share": how much of it is gone at full travel, "unsprung": kg}
## unsprung: the wheel's own weight stands on the ground, not on the spring.
var _springs: Array[PackedFloat32Array] = [PackedFloat32Array(), PackedFloat32Array()]


## With real springs the dampers are like real ones too: past VALVE_V (m/s of wheel) going in, the
## shims open and each further m/s adds only this share. (A plain damper stops a big landing dead with
## travel to spare; the last of the stroke is the bottoming cone's and the bumper's.)
const VALVE_V := 1.3
const VALVE_OPEN := 0.38


static func spring_force(sp: Dictionary, u: float, travel: float) -> float:
	var f := 0.0
	if sp.has("stroke_mm"):
		var t: Array = sp["stroke_mm"]
		var at := clampf(u, 0.0, 1.0) * (t.size() - 1)
		var i := mini(int(at), t.size() - 2)
		# (a smooth curve through the points, so the leverage has no steps)
		var s := cubic_interpolate(float(t[i]), float(t[i + 1]), float(t[i - 1]) if i > 0 else 2.0 * float(t[0]) - float(t[1]),
			float(t[i + 2]) if i + 2 < t.size() else 2.0 * float(t[i + 1]) - float(t[i]), at - i)
		var l0 := float(t[i - 1]) if i > 0 else 2.0 * float(t[0]) - float(t[1])
		var l3 := float(t[i + 2]) if i + 2 < t.size() else 2.0 * float(t[i + 1]) - float(t[i])
		var per := lerpf((float(t[i + 1]) - l0) * 0.5, (l3 - float(t[i])) * 0.5, at - i)          # mm of shock per step
		f = float(sp["rate"]) * (s + float(sp["preload"])) * per * (t.size() - 1) / (travel * 1000.0)
	else:
		f = float(sp["rate"]) * (u * travel * 1000.0 + float(sp["preload"]))
		f += float(sp["air"]) * (pow(1.0 / (1.0 - u * float(sp["air_share"])), 1.2) - 1.0)
	return f + float(sp["unsprung"]) * GRAVITY


func _make_springs(all: Dictionary) -> void:
	for wi in 2:
		var t := PackedFloat32Array()
		if not all.is_empty():
			for i in CURVE_STEPS + 1:
				t.append(spring_force(all["fork" if wi == 1 else "rear"], float(i) / CURVE_STEPS, float(rig["up"][wi]) + susp_down))
		_springs[wi] = t


## The suspension preset, on a bike with real springs: x their force (Trail, the default: as they are).
func _preset_k(wi: int) -> float:
	const U := 0.35
	var k := k_spring * _end_k(wi) * (1.0 + k_prog * _end_prog(wi) * 0.5 * U)
	var trail: Dictionary = SUSP_PRESETS[SUSP_DEFAULT]
	var t := float(trail["k"]) * (float(trail["rear_k"]) if wi == 0 else 1.0) * (1.0 + float(trail["prog"]) * 0.5 * U)
	return clampf(pow(k / t, 0.6), 0.75, 1.4)


## The spring's push at the wheel (N) with it `x` m up its stroke (real springs).
func _spring_at(wi: int, x: float) -> float:
	var t := _springs[wi]
	var f := clampf(x / (float(rig["up"][wi]) + susp_down), 0.0, 1.0) * CURVE_STEPS
	var i := mini(int(f), CURVE_STEPS - 1)
	# (topped out it holds nothing up: the first few mm take the preload)
	return lerpf(t[i], t[i + 1], f - i) * _preset_k(wi) * susp_spring[wi] * minf(x / 0.012, 1.0)
var _rear_curve := PackedFloat32Array()          # empty: the preset's curve as it is
var _anti_squat := [0.0, 0.0]                    # top / end of the stroke, 1 = pedalling doesn't squat the bike
var _anti_rise := [0.0, 0.0]                     # ..., 1 = the rear brake doesn't let the back end rise


static func rear_shape(rear: Dictionary, u: float) -> float:
	var l0 := float(rear["lr"][0])
	var l1 := float(rear["lr"][1])
	var lr := lerpf(l0, l1, u)
	var s := log(l0 / lr) / log(l0 / l1)          # the shock's share of its stroke (it moves 1 / lr as fast)
	var f := s
	if rear["spring"] == "air":
		f = pow(1.0 - 0.62 * s, -1.25) - pow(1.0 + 2.5 * s, -1.25)      # the main air chamber less the negative one
	return f / lr


func _make_rear_curve(rear: Dictionary) -> void:
	_rear_curve = PackedFloat32Array()
	_anti_squat = rear.get("anti_squat", [0.0, 0.0])
	_anti_rise = rear.get("anti_rise", [0.0, 0.0])
	if rear.is_empty():
		return
	var sag := float(rear["sag"])
	var base := func(u: float) -> float: return u * (1.0 + 2.0 * u)
	var at_sag: float = rear_shape(rear, sag) / base.call(sag)
	for i in CURVE_STEPS + 1:
		var u := maxf(float(i) / CURVE_STEPS, 0.01)
		_rear_curve.append(rear_shape(rear, u) / base.call(u) / at_sag)


func _curve(wi: int, u: float) -> float:
	if wi != 0 or _rear_curve.is_empty():
		return 1.0
	var f := clampf(u, 0.0, 1.0) * CURVE_STEPS
	var i := mini(int(f), CURVE_STEPS - 1)
	return lerpf(_rear_curve[i], _rear_curve[i + 1], f - i)


## Wheel travel (m) as it's tuned.
func susp_travel(wi: int) -> float:
	return susp_up[wi] + susp_down


## Spring rate at the wheel, at the top of the stroke (N/m).
func susp_rate(wi: int) -> float:
	if not _springs[wi].is_empty():
		return (_spring_at(wi, 0.06) - _spring_at(wi, 0.02)) / 0.04
	return k_spring * _end_k(wi) / travel_scale[wi] * spring_k[wi] * susp_spring[wi] * _curve(wi, 0.0)


## How far this wheel sinks with the rider stood on the bike on flat ground (m).
func susp_sag(wi: int) -> float:
	var front := (hub_rear.z - h_rider_com.z) / wheelbase       # the front wheel's share of the weight
	var load := (RIDER_MASS + h_bike_mass) * GRAVITY * (front if wi == 1 else 1.0 - front)
	if not _springs[wi].is_empty():
		var top := 0.0
		var low := susp_travel(wi)
		for it in 20:
			var at := (top + low) * 0.5
			if _spring_at(wi, at) < load:
				top = at
			else:
				low = at
		return top
	var k := susp_rate(wi)
	var a := k_prog * _end_prog(wi) * 0.5 / susp_travel(wi)
	if wi == 0 and not _rear_curve.is_empty():
		k /= _curve(0, 0.0)
		var lo := 0.0
		var hi := susp_travel(0)
		for it in 20:
			var x := (lo + hi) * 0.5
			if k * x * (1.0 + a * x) * _curve(0, x / susp_travel(0)) < load:
				lo = x
			else:
				hi = x
		return lo
	return load / k if a < 0.001 else (sqrt(1.0 + 4.0 * a * load / k) - 1.0) / (2.0 * a)
const LINK_COM_HEIGHT := 1.1    # m off the ground, rider and bike: what anti-squat figures are quoted for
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
const SLIDE_LAY_RATE := 2.0    # rad/s the bike is laid down into a shlarp (normal turn-in: LEAN_IN_RATE)
const SLIDE_LIFT_RATE := 0.8    # rad/s the bike is lifted back up out of a shlarp (normal lean: LEAN_IN_RATE)
## Nimble on the ground (playtester: "too heavy and slow, not nimble like a real bike"). The lean
## controller damped every lean toward standing still, so the bike trailed ~0.2 s behind the asked
## lean; now it damps toward the speed that lean is moving at (LEAN_FOLLOW). Flicked that fast, bike
## + rider rolling as one 102 kg lump threw itself up off its tyres halfway across; on a real bike
## the legs and arms take that up while the light bike flicks under you (FLICK_SOAK).
## Left-right flick at 25 km/h, to 30 deg the other way: 0.78 -> 0.53 s (0.49 felt a touch too quick).
const LEAN_FOLLOW := 0.65        # 0 = damp toward still (the old, heavy feel), 1 = follow the lean fully
const LEAN_STIFF := 2400.0       # N m per rad (was 2100)
const LEAN_TORQUE := 1450.0      # N m, most the rider leans it with (was 1000)
const FLICK_SOAK := 1.0          # share of the roll's upward throw the legs take
const FLICK_SOAK_MAX := 16.0     # m/s^2
const FLICK_COM_H := 0.9         # m, bike + rider centre above the tyres
## Leaning does work, and with the fork turned it comes out as speed (wiggling from 24 km/h coasted
## up to 40). This share of it goes back out as drag: wiggling gains no more than it used to. Only
## while it's being flicked over (FLICK_RATE): held turns and berms aren't charged.
const FLICK_WORK_SHARE := 0.37
const FLICK_RATE := 0.6          # rad/s of lean where it starts to count (all of it by 2.5x)
const FLICK_BLEED := 4.0         # 1/s
const LEAN_EASE_ACCEL := 60.0    # rad/s^2: how fast the lean speeds up / slows down (was 30; 0 = old dead start/stop)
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
## Ground-riding feel (reference clips): the asked-for turn rate follows the lean the bike has
## (TURN_ASSIST_LEAD of the way to the asked-for lean), the arms soak the nose bobbing on both
## wheels, the body stays up as the bike lays over, and the drawn bars turn less at speed.
const TURN_ASSIST_LEAD := 1.0      # (was 0.7: the turn trailed the lean)
const GROUND_PITCH_SOAK := 60.0      # N m per rad/s of world pitch rate (0 = off)
const HIPS_STEER := 0.07              # m the hips slide out of the turn at full steer (visual)
const HIPS_SIDE := 0.13               # m at full side weight (visual)
# The right stick side to side shows in the body (drawn only, after the physics; user 2026-12-20:
# "show more movement with the right stick, don't change the physics"): the hips slide that way
# and the chest leans with them, on the ground and in the air.
const STICK_HIPS_VIS := 0.07          # m at a full push
const STICK_LEAN_VIS := 0.16          # rad (~9 deg) at a full push
# The start of a whip, drawn only (user 2026-12-20: "straighter legs when beginning to throw it and
# make the arms start the whip more, don't change the end"): for the first moments of a push the hips
# rise (legs long, pushing the bike out), the drawn bars are already most of the way across (the
# arms turn them first) and the pulling arm's elbow lifts out. Gone by WHIP_START_FADE[1] s: the held
# whip and its end look as before.
const WHIP_START_RISE := 0.06         # s to come in
const WHIP_START_FADE := [0.22, 0.50] # s: starts going, gone
const WHIP_START_LEGS := 0.08         # m the hips rise (the feet stay on the pedals: legs straighten)
const WHIP_START_CENTER := 0.06       # m the hips come back over the bike from the whip side
const WHIP_START_CRANK := 35.0        # deg the cranks turn so the back pedal drops (the back leg goes long)
const WHIP_START_TWIST := 14.0        # deg the chest turns with the bars (the arms throw it)
const WHIP_START_ROLL := 0.12         # rad the chest rolls away from the whip side (the arms push)
const STICK_AIR := 0.0                # of the stick's hips / chest look kept in the air (the whip poses show it there)
const WHIP_START_BARS := 0.7          # of the way from the bars now to a held whip's
const SADDLE_SLOPE := 0.44       # m the saddle's back edge slopes away over in the air (Rider.saddle_slope)
const WHIP_START_ELBOW := 22.0        # deg the pulling elbow goes out
const GROUND_BODY_UPRIGHT := 0.5     # of the lean past 15 deg the rider's body stays up (max 20 deg)
const GROUND_BARS_VIS_FAST := 0.6    # drawn bars / real bars at speed on the ground (looks only)
const TURN_MATCH := 0.35        # extra steer per rad of (asked lean - lean the real turn needs)
const CS_GAIN := 0.8           # countersteer per rad of rear step-out
const CRR := 0.015

const AIR_FLIP_RATE := 4.1             # rad/s at full pitch input
const AIR_SPIN_RATE := 3.4             # rad/s at full steer input
const AIR_WHIP_RATE := 4.4
## 360s (user: "look purposeful and natural"), see _spin_plan: thrown off at SPIN_THROW, faster as
## the rider tucks (SPIN_PEAK), eased out over the last part so it arrives straight. The shoulders
## and bars lead the turn, the bike banks a little into it, the eyes find the landing.
const SPIN_THROW := 3.8             # rad/s
const SPIN_PEAK := 5.2
const SPIN_MAX := 6.0               # hurried: only when that still makes it round before landing
const SPIN_BANK := 13.0             # deg
const SPIN_BARS := 14.0
const SPIN_LEAD := 32.0             # deg the shoulders are ahead of the bike
const SPIN_LOOK := 75.0             # deg the eyes are ahead of it until the landing comes into view
const SPIN_HALF := 85.0             # let go past here: a 180, settles pointing back up the trail
const SPIN_COLD := 0.65             # Preload on: spin speed when it wasn't wound up on the lip ...
const SPIN_LOADED := 1.1            # ... and when it was
const SPIN_KICK := 3.2              # rad/s thrown into it at takeoff, fully wound
const SPIN_WIND_TIME := 0.3         # s of holding pop + the spin to wind all the way up
const SPIN_WIND_TWIST := 34.0       # deg the shoulders wind back the other way
const SPIN_CARRY := 215.0           # ... past here: it carries on round to straight (if there's time)
const AIR_FORK_WHIP := 25.0         # deg the fork turns into a whip (visual: air)
const AIR_WHIP_BARS_VIS := 48.0     # deg the bars are DRAWN crossed in a held whip (looks only)
const AIR_FORK_PULLBACK := 18.0     # deg it turns the other way on the pullback
const AIR_WHIP_RETURN_RATE := 2.4   # rad/s roll back to straight after a whip (out: 4.4)
const AIR_YAW_RETURN_RATE := 1.85   # rad/s yaw back (out: 3.0)
const WHIP_BODY_UNROLL := 22.0     # deg the body stays more upright than a whip pose's lay-over (looks)
const WHIP_ROLL_PER_LAY := 68.0 / 39.0    # bike roll (world) per degree of pose lay-over

## Less floaty air (user): real gravity hangs at the top of a jump and drops slowly. In the air
## the bike falls FALL_GRAVITY x as hard, blended in from just before the top, so the takeoff is
## unchanged and nothing on the ground is (sag, grip and cornering are tuned for 9.81).
const GRAVITY := 9.81
const FALL_GRAVITY := 1.5
const FALL_SPEED := 1.2247      # sqrt(FALL_GRAVITY): how much faster the same drop lands (crash limits)
## Settings > Misc > Gravity: x all of that, in the air only (on the ground nothing changes: the springs, the
## grip and the balance are tuned for 9.81). What's laid out for everybody (jumps in the Workshop, the
## lessons, the story's riders) stays at stock_gravity. Off 1.0 a race is a test run (Race._apart).
static var gravity := 1.0
static var real_fall := false      # its "Real life": 9.81 all the way, no FALL_GRAVITY (gravity stays 1.0)
const FALL_FROM := 2.0          # m/s still rising where the extra pull starts
const FALL_FULL := -1.0         # m/s (falling) where all of it is there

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
const NOSE_ALIGN := 260.0           # N·m: bars keeping a nose manual pointed down its line
const NOSE_YAW_DAMP := 60.0         # N·m per rad/s
const RIDER_COM := Vector3(0, 0.60, 0.08)
const RIDER_INERTIA := Vector3(16, 11, 13)
const BIKE_MASS := 14.0
const BIKE_COM := Vector3(0, 0.12, 0.0)
const BIKE_INERTIA := Vector3(1.6, 1.4, 1.2)
const RIDERLESS_SCALE := BIKE_MASS / (BIKE_MASS + RIDER_MASS)   # suspension rates once the rider is off

# ---- brakes (tweak menu > Ride)
## Combined: one control works both brakes, BRAKE_F shared out by brake_bias (stock 45 % front).
## Separate: in_brake is the rear brake and in_brake_front the front one, each with its own power.
const BRAKE_BIAS := 0.45
const BRAKE_FRONT_F := 450.0     # N, separate front brake at 100 %
const BRAKE_REAR_F := 385.0      # N, separate rear brake at 100 % (= its share of the combined one)
var brake_split := false
var brake_bias := BRAKE_BIAS     # front's share of the combined brake, 0..1
var brake_power := 1.0           # combined
var brake_front_power := 1.0     # separate
var brake_rear_power := 1.0


func apply_brakes(look: Dictionary) -> void:
	brake_split = int(look.get("brake_mode", 0)) == 1
	brake_bias = clampf(float(look.get("brake_bias", 45)) / 100.0, 0.0, 1.0)
	brake_power = clampf(float(look.get("brake_power", 100)) / 100.0, 0.5, 1.5)
	brake_front_power = clampf(float(look.get("brake_front", 100)) / 100.0, 0.5, 1.5)
	brake_rear_power = clampf(float(look.get("brake_rear", 100)) / 100.0, 0.5, 1.5)


## How hard the rider is braking at all, 0..1 (camera, sound, gauges).
func brake_level() -> float:
	return maxf(in_brake, in_brake_front) if brake_split else in_brake


## How far one wheel's brake is pulled, 0..1.
func wheel_brake(front: bool) -> float:
	if brake_split:
		return in_brake_front if front else in_brake
	return in_brake if (brake_bias if front else 1.0 - brake_bias) > 0.01 else 0.0


## Brake force (N) at one wheel. sl: how much of a shlarp it is (the front lets go, the rear drags).
func _brake_force(front: bool, sl: float) -> float:
	var ease_off := lerpf(1.0, 0.04 / 0.45, sl) if front else lerpf(1.0, 0.3 / 0.55, sl)
	if damage:
		ease_off *= float(damage.brake[int(front)])
	if brake_split:
		return h_heft * ease_off * (in_brake_front * BRAKE_FRONT_F * brake_front_power if front else in_brake * BRAKE_REAR_F * brake_rear_power)
	return h_heft * ease_off * in_brake * BRAKE_F * brake_power * (brake_bias if front else 1.0 - brake_bias)


# tunables (settings menu)
var steer_sensitivity := 1.0
var whip_strength := 1.0
## Settings > Riding > Whip speed (controller): how fast a whip lays over and crosses back, x the
## normal speed. main.gd keeps it at 1 for the keyboard (Hold-to-build does that) and Classic air.
var whip_speed := 1.0
var pop_strength := 1.0
var beta_whip := false
## Consistent tricks (StickIntent): what the left stick is for right now. 0: worked out here from how far
## it's pushed, 1: a 360, -1: not a 360.
var stick_spin := 0
## Consistent tricks: a pop is nearly the same height however long the button was held.
var even_pops := false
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
## Without that setting, on a controller: a turndown is its own stick move. Whip with the right
## stick, then roll it down into the bottom corner: how far down is how much it turns down.
## (2026-12-19, user: "there's still only turndowns, make it require a custom stick movement".
## It used to be the steer stick at its edge the same way as the whip, and a full steer into
## a whip, which everyone does, turned every whip down.)
const TD_STICK_FROM := 0.45      # the whip stick pushed down from here...
const TD_STICK_FULL := 0.85      # ...to here blends into the turndown
var hard_turndowns := false      # (Main: on while a controller is in use)
var td_stick := 0.0              # (Main) how far the whip stick is pushed down, 0..1
var front_sat := 0      # (tests) ticks the front tyre was past its grip above 15 km/h
var front_ticks := 0
## Realistic spins (Settings > Riding > Air, on by default): in the air there's nothing to push
## against, so the spin you leave the lip with is the spin you have. A 360 starts at takeoff (or
## from a wind-up on the lip) and keeps its direction; pushing the other way opens the body up and
## slows it (to about half), it never turns it round; otherwise steering only nudges the bike
## (up to REAL_NUDGE). Off: the older controls (swap direction or start a 360 any time).
var real_spins := true
const REAL_SPIN_COMMIT := 0.3      # s after leaving the ground a 360 can still start without a wind-up
const REAL_NUDGE := 35.0           # deg: how far steering turns the bike in the air without a 360
const REAL_OPEN_SLOW := 0.75       # spin speed with the body fully opened up (x the held speed)
## Lean pumping (Settings > Riding, off by default): pumping comes from leaning, as on a real pump
## track. Leaning forward presses the front wheel into the ground, back the rear: pressed into a
## backside (ground falling away ahead of it) the ground's push has a forward part and drives the
## bike on; into a face it slows it. A push lasts as long as arms / legs reach (PUMP_STROKE), then
## let up (PUMP_RECOVER) before the next. A short lean only presses; held past PUMP_LIFT_DELAY it
## lifts into a manual / nose manual as always. Tuck doesn't pump while this is on.
var lean_pump := false
var air_lean := true
var _lip_lean := 0.0
var _lip_steer := 0.0
var _lip_lead := 0.0
var _bank_blend := 0.0
var _rear_release := 0.0

## ---- Body drive (the Body movement setting): the rider's body drives the bike.
## The rider's core (pelvis, torso, head: DRIVE_CORE_MASS of the whole) moves over the bike on the
## arms and legs, and the bike answers each move: every change in how fast the body moves over
## the bike pushes the bike the other way, at the body (equal and opposite: the rider and bike's
## shared momentum never changes from it), and the centre of mass sits wherever the body is, so
## where the rider puts their weight is what loads each wheel. Pumping, popping, soaking bumps
## with a level head (the light bike pushed about under the heavy body) and weighting a manual
## all come out of that.
## The bike's own rigid body keeps the whole mass (ground contact, tyres and suspension are
## worked out on the pair, as before), so the body's moves are the only thing that changes.
const DRIVE_CORE_MASS := 78.0
const DRIVE_REST_COM := Vector3(0.0, 0.28, 0.04)     # bike frame: the bike's and the limbs' centre of mass (the rest of the whole)
const DRIVE_STANCE_T := 0.6                          # s: a held stance settles back (see _drive_step)
const DRIVE_MASS_REACH := Vector3(1.0, 1.0, 1.0)     # the core's centre of mass moves this much of the pelvis's moves
const DRIVE_FREQ := 5.0                              # Hz: how quickly the body's mass follows the body's moves
const DRIVE_MANUAL_BACK := 0.18                      # m the hips go back for a manual
const DRIVE_NOSE_FWD := 0.12                         # m forward for a nose manual
const DRIVE_MANUAL_T := 0.12                         # s for the hips to get there
const DRIVE_POP_CROUCH := 0.13                       # m the body sinks loading a pop
const DRIVE_PUMP_EXT := 0.18                         # m the arms and legs straighten pushing the bike down (tuck, on the ground)
const DRIVE_PUMP_SOAK := 0.15                        # m the body sinks as the push is let go (the bike comes up into it)
const DRIVE_PUMP_WORK := 5.0                         # x that work goes into speed (1 is the plain physics: the game's rollers are gentler than a pump track's, and pumping them made almost nothing. Flat ground and steady hills still give nothing: no curve to push against)
const DRIVE_PUMP_HOLD := 1.2                         # s it stays low before standing back up
const DRIVE_PUMP_PUSH := 0.9                         # m/s the arms and legs straighten while pushing
const DRIVE_PUMP_FOLD := 1.4                         # m/s they fold, let go
const DRIVE_MAX_DV := 0.6                            # m/s a tick: the most the body's speed over the bike changes
var _bdrive := false             # body drive on now
var _dr_ok := false
var _dr_off := Vector3.ZERO      # rider frame: the core's offset from DRIVE_NEUTRAL
var _dr_vel := Vector3.ZERO      # rider frame: its speed over the bike
var _dr_stance := Vector3.ZERO   # rider frame: the stance held (slow average of the pose moves)
var _dr_age := 0.0               # s since the body drive started
var _dr_crouch := 0.0
var _dr_ground_t := 1.0          # s since the wheels touched down
var _dr_pump_t := 9.0            # s since tuck (the pump push) was let go
var _dr_pump_y := 0.0            # m: where the pump has the body (up = arms and legs straight)
var _dr_pump_prev := 0.0
var _dr_man := 0.0               # m: the manual's hips back (+) / nose manual's forward (-)
var _dr_arrive := 1.0            # 0..1 how far they've got (what lets the bike lift)
var _dr_pop_v := 0.0             # m/s: a pop's push off the ground, for the next drive step
var _dr_pump_rate := 0.0         # m/s
var _dr_seat := 0.0
var _dr_imp := Vector3.ZERO      # N s on the bike next tick (world), at _dr_at
var _dr_at := Vector3.ZERO       # world
var _drive_log := OS.get_environment("LOAM_DRIVE_LOG") != ""     # (tuning trace)
var _drive_log_every := maxi(1, OS.get_environment("LOAM_DRIVE_LOG").to_int())
const PUMP_LEAN_FORCE := 1200.0    # N per unit of slope (sin) under a fully pressed wheel
const PUMP_STROKE := 0.4           # s of push in a full arm / leg extension
const PUMP_RECOVER := 0.3          # s to get it back, not pressing
const PUMP_LIFT_DELAY := 0.5       # s of lean before it starts lifting a wheel
var contact_normal := [Vector3.UP, Vector3.UP]
var _pump_reach := [1.0, 1.0]      # rear (legs), front (arms): what's left of this push
var _pump_p := [0.0, 0.0]          # how hard the last push pressed
var _lean_hold := 0.0              # s the lean has been held one way (+ back, - forward)
const TURNDOWN_ROLL := 85.0      # deg laid over in a turndown
# flips: once thrown they're set. Leaning the other way (or pedalling, with the front / rear air
# controls) can't pull you out of one: hold it to keep it quick, let go to open up and slow down
const FLIP_SET := 55.0              # deg turned since takeoff with the flip still held: it's set
const FLIP_OPEN := 0.62             # speed with the flip let go
const FLIP_HURRY := 1.25            # Landing assist: the most it's sped up to get round in time
const FLIP_COLD := 0.85             # Preload on: speed when it wasn't wound up on the lip ...
const FLIP_LOADED := 1.12           # ... and when it was
const FLIP_KICK := 1.6              # rad/s thrown into it at takeoff, fully wound
const FLIP_LIP := 2.5               # m/s up at takeoff before a wound up flip goes (not a bunny hop)
# wheelies / manuals: the rider stays back over the rear wheel
const WHEELIE_SET := 0.25           # s on the back wheel
const WHEELIE_HOP := 0.35           # s off the ground that's still the same wheelie
const WHEELIE_SAVE_TQ := 750.0      # most it takes to do it (beats hard pedalling, so it always saves a loop-out in time)
const WHEELIE_STROKE := 0.6        # how much the pedal strokes pulse the lift (0 smooth .. 1)
const WHEELIE_BRAKE_TQ := 420.0     # N·m the rear brake brings the front down with
const WHEELIE_ROCK := 14.0          # N·m side rock per pedal stroke
const WHEELIE_EASE := 0.9           # rad/s the front is let down at with lean forward
## The motocross bike coming down (user 2026-12-22, from a video of theirs, 30 fps: lands ~45 deg sideways
## and drives straight in 0.3 s; the front stays up after a rear wheel landing). All of it is off on a
## bicycle. (Quicker whips, past flat, were in for an hour: the user took them out again.)
const MX_SIDE_GAS := 0.35        # throttle that drives it straight from a sideways landing
const MX_SIDE_TIME := 0.75       # s
const MX_SIDE_YAW := 2.4         # x LAND_YAW_*
const MX_SIDE_SCRUB := 0.34      # of the tyres' side grip then
const MX_NOSE_UP := 24.0         # deg the nose comes in above the ground on the gas: rear wheel first
const MX_FRONT_TIME := 1.0       # s the front's carried after that
const MX_FRONT_UP := 22.0        # deg
const MX_FRONT_TQ := 900.0
const MX_FRONT_SOAK := 0.9       # of the rear spring's kick
const MX_SQUAT := 1.9            # x the crouch of a landing (looks only): nearly down on the seat
var _mx_front := 0.0             # s of carrying the front left
const TD_RECOVER_RATE := 3.2     # rad/s the nose lifts back after a turndown is let go
const TURNDOWN_DROP := 65.0     # deg the front drops toward the ground once laid over
var _td_basis := Basis.IDENTITY   # the turndown pose wanted this step (world)
var flipping := 0.0               # the flip that's set: +1 back, -1 front, 0 none
var flip_count := 0               # flips finished this air
var _flip_turn := 0.0             # rad turned that way
var _flip_rate := 0.0             # rad/s wanted now
var _flip_head := Vector3.ZERO    # the way it was travelling when it was set
var _flip_power := 1.0
var _flip_wait := false           # just came round: lean input counts again once it's been let go
var _flip_wind := 0.0             # Preload: wound up on the lip, -1..1 (+ = back)
var _flip_wind_t := 0.0
var _flip_tg := 3.0               # s until touchdown
var _flip_check := 0
var _air_turn := 0.0              # rad pitched since takeoff (+ = back)
var _lean_wait := false           # lean forward held since a wheelie / flip: ignored until it's let go
# A manual can briefly touch the front tyre on the uphill face.
var _manual_recent := 0.0
var _manual_skip := false
var _roller_time := 0.0
var _coast_hop := false
var _jump_recent := 0.0
var _carve_hold := 0.0   # signed time steering the same way on the ground
var _manual_pitch := 0.0
var _wheelie_t := 0.0             # s on the back wheel
var _td_k := 0.0                 # how much of it (0 = no turndown this step)
## Settings > Riding (each off / 100% = the handling as it was before them):
## Preload (one setting for everything set up on the ground):
## - whips: started on the lip (the last ~0.25 s on the ground) they throw the bike into it at
##   takeoff and keep full authority; started in the air a whip has about half the lay-over.
## - 360s: hold pop and the spin up the lip and the rider winds up the other way, then is thrown
##   round at takeoff (_spin_wind); started in the air the spin is slower (SPIN_COLD).
## - flips: hold pop and the lean up a lip (_flip_wind): the flip is set as the wheels leave.
## - button tricks: hold pop and the trick button up the lip to wind up (_trick_wind). Still held at
##   takeoff, the trick goes by itself; started in the air it's slower (Tricks.COLD).
## - pops: holding pop on a downslope pumps speed (and costs a little going up), compressing the
##   suspension into a lip makes a bigger pop, leaning back / forward as the wheels leave sets the nose.
var preload_tricks := false
## Body throws (setting, separate from Preload): flips and 360s have to be thrown with the body off
## the lip. Load one way (backflip: lean forward; left 360: steer right), then flick to the other as the
## wheels leave. The time the flick takes to cross over is how fast it goes round. Without one,
## leaning / steering in the air only trims the bike. Takes over from Preload for flips and 360s.
var body_throw := false
const THROW_LOAD := 0.5             # input that counts as loaded ...
const THROW_OVER := 0.6             # ... and the other way: the flick is done
const THROW_LOAD_MIN := 0.08        # s loaded before it counts
const THROW_LOAD_FULL := 0.25       # s for all of it
const THROW_FAST := 0.05            # s the flick takes: this or quicker is full speed ...
const THROW_SLOW := 0.40            # ... and slower than this is no flick at all
const THROW_POWER := Vector2(0.72, 1.30)     # rotation speed, slowest .. fastest flick
const THROW_KEEP := 0.45            # s a finished flick waits for the wheels to leave
const THROW_LATE := 0.15            # s after takeoff it can still be finished
const THROW_SEE := 0.8              # s ahead a lip is looked for, for keeping it straight
const THROW_SEE_STEPS := 8
const THROW_STEADY := 0.85          # how much (a little carve is left)
const THROW_TRIM := 35.0            # deg the bars swing the bike in the air without a throw
# per axis [fore / aft (+ = back), sideways (+ = steer right)]
var _thr_side: Array[float] = [0.0, 0.0]      # the side it's loaded on
var _thr_load: Array[float] = [0.0, 0.0]      # s loaded
var _thr_gap: Array[float] = [0.0, 0.0]       # s since it left that side
var _thr_dir: Array[float] = [0.0, 0.0]       # flicked this way ...
var _thr_pow: Array[float] = [0.0, 0.0]       # ... this hard
var _thr_age: Array[float] = [9.0, 9.0]       # ... s ago
var _thr_open := false                        # this takeoff can still take a throw
var _thr_spin := 0.0                          # the 360 thrown this air (+ = left)
var _thr_spin_pow := 1.0
var _thr_twist := 0.0                         # shoulders turned away while loading (visual)
var _lip_near := false                        # about to leave the ground (_lip_ahead)
var _lip_check := 0
var throw_power := 0.0                        # the last throw (telemetry / tests)
## Air assist 0..1: how much the bike rights itself in the air once you let go (nose back toward
## the flight path, whips and spins swinging back). Lower: it keeps the rotation you gave it.
var air_assist := 1.0
## Landing assist 0..1: how much a crooked landing is snapped straight, and how wide that window
## is. Lower: crossed-up landings wobble and wash out, and casing a landing costs speed.
var landing_assist := 1.0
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
## lean it into a gentle carve.
var side_weight := false
var _side := 0.0                 # the hips now (-1 left .. 1 right), eased
## (Progress scores it as a TURNDOWN)
var _td_air := false             # a turndown was thrown this air (it snaps back quickly when let go)
## Whips past flat (F3 > Ride > Motor), motocross bike only: how many degrees past laid flat a held
## whip carries on, wheels up over the rider. 0 = off, how it comes (the user had it out before).
var whip_past := 0.0
var _deep := false               # one's going on now (_deep_whip)
var _deep_roll := 0.0            # how far over it should be now, rad, right positive (unwrapped)
var _deep_v := 0.0               # ... and how fast that's changing, rad/s
var _deep_ground := 3.0          # s until it lands
var _deep_check := 0
const DEEP_BACK := 3.6           # rad/s back to straight
const DEEP_YAW := 34.0           # deg the nose points off to the side of the whip, laid flat
const DEEP_HOME := 0.55          # s before the ground it's no further over than any whip
var _hips_out := 0.0             # 0..1 hips out of the turn now (more sideways grip: weight on the outside pedal)
const WEIGHT_COM := 0.16          # m the centre of mass moves at full weight forward / back
var in_weight := 0.0              # +1 = forward
var weight := 0.0                 # smoothed weight shift on the ground, +1 = forward (read by the HUD)
var last_landing_clean := false   # the last landing was square to the ground (for a feedback pulse)
## Settings > Riding > Classic air (user: the air physics of 2026-12-13, which felt better): plain
## gravity all the way down, flips and 360s that stop when you let go (nothing is "set" or planned:
## no _flip_step, no _spin_plan), and Preload leaves whips, flips and 360s alone. main.gd also puts
## LB / RB back on the rear whip (no steer_spins) and turns body_throw off.
var classic_air := false:
	set(on):
		if on != classic_air:
			_flip_clear()
			spinning = false
			_spin_shape = 0.0
		classic_air = on
		classic_fall = on
static var classic_fall := false  # the same for flight previews and jump speeds (there's one rider)
var _lip_whip := Vector2.ZERO     # (front, rear) whip held on the lip, fading
var _air_lip := Vector2.ZERO      # what was held on the lip at this jump's takeoff
var _was_airborne := false
var _susp_peak := 0.0             # recent deepest suspension compression (m), fading
var _com_set := RIDER_COM
var _slide_lay := 0.0             # how much of the slide lays the bike further over (not a weight-only slide)

# ---- inputs (written by Main every frame)
var in_throttle := 0.0
var in_brake := 0.0              # the brake control (combined brakes), or the rear brake (separate)
var in_brake_front := 0.0        # the front brake's own control (separate brakes only)
var in_steer := 0.0
var in_pitch := 0.0      # +1 = lean back (nose up)
var split_pitch := false
var offaxis_rotations := false
var _combined_air := false
var in_flip := 0.0       # independent flip axis, including lip preload
var in_whip := 0.0
var in_rear_whip := 0.0
var in_pop := false
## Tuck (Shift / R3): crouch like holding pop (presses into the ground, pumps, tucks in the air)
## but letting go never pops.
var in_tuck := false

# ---- state (readable)
var is_crashed := false
var steer := 0.0
var lean := 0.0
var lean_target := 0.0
var _flick_work := 0.0     # J the leaning put in, not yet taken back out as drag
var _lean_vel := 0.0       # rad/s the asked-for lean is moving at (eased)
## 0..1: how far into a "shlarp" (day2 videos): steer + body lean (arrows) into the turn at speed lays the
## bike past the tyres' grip (up to SLIDE_LEAN), the rear steps out and scrubs speed; let go and
## it stands back up. Read by the body pose / dust.
var slide := 0.0
var _nose_manual := false          # rolling on the front wheel only (nose manual)
var _prev_lv := Vector3.ZERO
var _whip_pitch_lock := INF   # world pitch held while a whip swings back (INF = not holding)
var _turn_lean := 0.0     # lean the bike's actual turn needs (from its sideways acceleration), smoothed
var _brake_lead := 0.0
var _brake_turn := 0.0
var yaw_off := 0.0
# a 360 in progress (_spin_plan)
var spinning := false
var _spin_dir := 1.0                # + = turning left (about world up)
## Fakie: riding backwards, after a 180 or rolling back down off a wall. The wheel drives the cranks
## then (the freehub only lets go the other way), so the feet have to turn backwards with it: holding
## pedal keeps up with them, letting go drags on the wheel, and nothing drives the bike on.
const FAKIE_IN := 1.8               # m/s backwards: it's fakie from here ...
const FAKIE_IN_PEDAL := 3.2         # ... still pushing on the pedals (stalled on a climb: they push it forward)
const FAKIE_OUT := 0.6              # slower than this it's over
const FAKIE_GEAR := 2.6             # turns of the wheel per turn of the cranks
const FAKIE_RPM := 125.0            # the fastest the feet go
const FAKIE_LEGS := 60.0            # N: legs that don't keep up
const FAKIE_CARRY := 60.0           # deg into a half cab: let go past here it carries on round
var fakie := false                  # (kept through the air till it lands)
var fakie_k := 0.0                  # 0..1: how much it is one on the ground now, eased
var fakie_side := -1.0              # the shoulder looked back over (+ = left)
var look_back := false              # the way it's going is behind the rider
var _yaw_true := 0.0                # yaw_off, which in a fakie counts from backwards instead
var _spin_settle := false           # a 180 let go of: settling backwards
var _spin_turned := 0.0             # rad so far, that way
var _spin_left := 0.0               # rad still to go to point down the flight again
var _spin_done := false             # round: held straight for the landing
var _spin_coming := false        # it's on its last way round, slowing to arrive straight
var _spin_shape := 0.0              # 0..1: how far into the trick the body is (0 at the start and end)
var _spin_vis := 0.0                # the same, smoothed for the rider's body
var _flight_t := 3.0                # s until the wheels meet the ground
var _flight_check := 0
var _spin_wind := 0.0               # Preload: wound up on the lip, -1..1 (+ = to spin left)
var _spin_wind_t := 1.0             # s since it was last being wound
var _air_wind := 0.0                # how far it was wound at this jump's takeoff
var speed := 0.0
var fwd_speed := 0.0
var grounded := [false, false]
var since_ground := 0.0
var air_time := 0.0
var load_t := 0.0
var avg_normal := Vector3.UP
## avg_normal smoothed (~0.08 s) for the lean: the bank it leans into and how far it's laid over
## against the ground. (Raw, a faceted berm / bowl wall's normal jumps tick to tick, and the lean
## target and the lay-over guard jerked the bike about with it.)
var lean_normal := Vector3.UP
var _on_wall := 0.0          # 0..1: tyres on a Workshop wallride (see the lean hold)
const WALL_STICK := 7.0      # m/s^2 pressing into a steep Workshop wallride at speed
const LEAN_NORMAL_TC := 0.08
var peak_impact := 0.0     # highest suspension compression speed seen (m/s), for tests
var bottom_outs := 0
var contact_speed := Vector2.ZERO             # rear / front, metres per second
var rear_lateral_speed := 0.0
var contact_skid := Vector2.ZERO
# Snapshot of the actual wheel hit, independent of dust and ride assists.
var contact_material: Array[String] = ["", ""]
var contact_load := Vector2.ZERO
var contact_lock := Vector2.ZERO
var contact_spin := Vector2.ZERO
var pedal_rate := 0.0
var head_stability := 0.0
var limb_soak := 0.0
var brake_shift := 0.0
var trick_ease := 0.0
var trick_physics := true
var _reach_speed := 0.0
var _turn_speed := 0.0
var _limb_momentum := Vector3.ZERO
var _extended_inertia := Vector3.ZERO
var _brace := 0.0
var _absorb := 0.0
signal wheel_hit(wheel: int, speed_in: float)
var _hit_wait := Vector2.ZERO
var contact_position := [Vector3.ZERO, Vector3.ZERO]
var tail_heavy := 0.0                   # career: rad the nose rides high in the air (a soft lip took the back wheel's pop)
var damage: BikeDamage = null           # career, chapter 2 on: what's broken and how it rides (null: nothing ever is)
var front_bend := 0.0                   # ... how bent the front wheel is, 0..1 (drawn here)
var rear_bend := 0.0                    # career: how bent the back wheel is, 0..1 (drawn here; CareerWorld rides it)
var contact_terrain := [false, false]   # each tyre is on the ground itself (RutField digs only there)
const RUT_WALL := 0.35         # how much of a rut wall's slope across the tyre it pushes against (0.7
							   # with the whole slope threw the bike over riding across a groove)
const RUT_WALL_MAX := 0.6      # steepest wall slope that counts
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
const LAND_LEAN_SOAK := 30.0      # 1/s: how hard the legs stop a laid-over landing bouncing back up
const LAND_STANDUP_RATE := 2.0     # rad/s a laid-over landing is stood up at, at most
const PUMP_FORCE := 1500.0         # N per unit of down-slope (sin), pressing into a backside (was 845)
const LAND_CARVE_LEAN := 55.0      # deg: a laid-over landing is caught at about this lean (to the ground)
const LAND_CATCH_DAMP := 1400.0    # Nm per rad/s of falling further over, in the landing
const LAND_CATCH_K := 5000.0       # Nm per rad past LAND_CARVE_LEAN
const LAND_CATCH_MAX := 6000.0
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
const PEDAL_RPM_LOW := 68.0      # cadence pulling away
const PEDAL_RPM_HIGH := 92.0     # cadence at speed (the most a rider keeps up, top gear or freewheeling)
var _pop_was := false
var _upside_t := 0.0
var _vis_counter_roll := 0.0
var _vis_counter_yaw := 0.0
var _vis_bars := 1.0     # drawn bars / real bars: a held whip in the air crosses them further (looks only)
var _vis_body_lean := 0.0
var _vis_stick_x := 0.0           # the right stick side to side, eased, for the drawn body only
var _ws_t := 9.0                  # s since this whip's push began (drawn only)
var _ws_side := 0.0               # the side it's pushed to
var _ws := 0.0                    # 0..1: how much the start-of-whip look shows now
var _vis_bars_add := 0.0          # rad the drawn bars lead the real ones (start of a whip)
var _vis_pitch := 0.0

# ---- button tricks (Tricks): Trick 1-4 in Settings > Controls, the motion is only the rider's
# and the bike's parts; the flight isn't changed by it
var in_trick := 0                   # which trick button is held (1-4, 0 = none)
var trick_slots: Array[int] = [1, 3, 4, 6]      # Tricks.LIST index on each button
var trick := 0                      # the one going on (Tricks.LIST index)
var trick_p := 0.0                  # how far through a spin, 0..1
var trick_e := 0.0                  # how far out a hold is, 0..1
var trick_dir := -1.0               # -1 left, +1 right
var trick_log: Array = []           # this air: [[index, times, seconds held], ...]
var _trick_btn := 0                 # the button that started it
var _trick_n := 0                   # full turns so far
var _trick_top := 0.0               # furthest out this hold got
var _trick_hold := 0.0              # seconds held out
var _trick_press := 99.0            # s since a trick button went down (a press just before the lip still counts)
var _trick_was := 0
var _trick_air := false
var _trick_look := {}
var _trick_ground := 3.0            # s until touchdown
var _trick_check := 0
var _trick_wind := 0.0              # Preload: wound up on the lip, 0..1
var _trick_wind_btn := 0            # for this button
var _trick_wind_t := 0.0            # s since it was last being wound
var _trick_rate := 1.0              # speed of the trick going on (Preload)
var _trick_vis := {}                # Tricks.pose() now ({} = none)
## Controller without button whips: there's no rear whip to hold against the steering, so steering
## all the way on its own (no whip held) asks for the 360.
var steer_spins := false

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
## The front tyre's grip follows its load with a short memory (rubber and casing take a moment to
## let go): a fork rebounding through a quick left-right flick, or a skip over a bump, unloaded it
## for a few hundredths of a second and the front washed out (user's playtesters: "the front slides
## out too easy"; carve: front past its grip 10.8 % of the time, at 1/6 of its usual load).
const FRONT_GRIP_MEMORY := 0.08    # s for the remembered load to fall away (0 = off) (0.12 -> 0.08 with 0.85 -> 0.6, playtesters 2026-12-20: too easy, the front never washed)
const FRONT_GRIP_HOLD := 0.6       # of the remembered load the grip may lean on
var _front_grip_fs := 0.0
## Both tyres remember their load the same way (front only, the rear let go on every light moment
## while the front held: the back end stepped out and kept sliding - players: "more slippery").
## Shlarp_flat: rolls out of the slide at 19 km/h again (front-only: slid to 0.8).
var _grip_mem := [0.0, 0.0]
var _wheel_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)

# ---- rail slides (crankslide / frame slide): the chainring or the frame between the tyres sits
# on a rail or a ledge's edge and slides along it. Rails are found from the world's collision
# (rays): a top narrower than ~12 cm with a drop either side, or a drop on one side (an edge).
const GRIND_DROP := 0.10           # chainring bottom below the BB
const GRIND_MU := 0.18             # sliding friction along the rail (steel on alloy)
const GRIND_LAND_G := 3.5          # the most the rail pushes back while the legs soak up the landing
const GRIND_BITE := 0.9            # sideways: the teeth / frame cradle the rail (x the normal force)
const GRIND_BAL_K := 1400.0        # rider holding the bike over the rail: N·m per rad of COM off it
const GRIND_BAL_D := 600.0         # N·m per rad/s
const GRIND_BAL_TQ := 560.0        # most the hips give: past ~30 deg off the rail it can't be held
const GRIND_LEAN := 0.07           # m: how far steer / lean moves where the rider holds the mass
const GRIND_HIP := 0.15            # m: how far back the hips go against the rail's drag
const GRIND_MIN_SPEED := 0.6       # m/s along the rail
const GRIND_HOP_OUT := 1.0         # m/s sideways off the rail when popping out of a slide
const GRIND_LOST := 35.0           # deg of the mass off the rail: past it the rider slips off the side
var grinding := false
var grind_time := 0.0
var grind_dist := 0.0
var grind_end_why := ""             # (tests) why the last slide ended
var grind_angle := 0.0             # deg between the bike and the rail (crankslide ~30, bash slide ~90)
var grind_slope := 0.0             # deg the rail runs down (handrails)
var grind_edge := false            # on a ledge's edge rather than a rail
var _g_top := Vector3.ZERO         # rail top under the contact, last scan
var _g_axis := Vector3.ZERO        # along the rail (unit)
var _g_off := 0.0                  # no re-catching the rail just left / popped off
var _g_phi := Vector2.ZERO
var _g_lift := 0.0                 # time off the rail (bounced): lets go after a moment
var _g_near := 0.0                 # a rail was under the slide zone a moment ago
var _g_near_y := 0.0               # its top (world y)
var _g_z := 0.0                    # where on the bike it sits (local z): the notch it landed in
var _g_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)
var _g_query := PhysicsShapeQueryParameters3D.new()
var _g_box := BoxShape3D.new()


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
	_use_model(GarageLook.bike_for(GarageLook.get_look()))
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
	mass = RIDER_MASS + h_bike_mass if on else h_bike_mass
	# while ridden, the hard wheel / frame shapes are only backstops for bottoming out: the tyre
	# model does the grip, so they must not add their own Coulomb friction (it would snag
	# the wheels on every hard compression). A riderless bike slides and tumbles with friction.
	if physics_material_override:
		physics_material_override.friction = 0.1 if on else 0.45
	center_of_mass = h_rider_com if on else h_bike_com
	inertia = h_inertia if on else h_bike_inertia


## The solid disc in a wheel. It doesn't move with the suspension: on a motocross bike's 300 mm a bicycle's
## met the ground with 70 mm of travel left, and kicked (a rear wheel landing slapped the front down).
func _size_disc(w: int) -> void:
	(_wheel_shapes[w].shape as CylinderShape3D).radius = 0.21 if moto.is_empty() else minf(0.21, wheel_r - susp_up[w] - 0.02)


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
		_size_disc(_wheel_shapes.size() - 1)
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

## Downward acceleration in the air at this vertical speed (also flight previews / planners).
static func air_gravity(vy: float) -> float:
	return GRAVITY if real_fall else stock_gravity(vy) * gravity


## "" as the game comes, else what's different: "g50" (percent), "real".
static func gravity_tag() -> String:
	if real_fall:
		return "" if classic_fall else "real"
	return "" if gravity == 1.0 else "g%d" % roundi(gravity * 100.0)


static func gravity_name() -> String:
	return "real gravity" if real_fall else "%d%% gravity" % roundi(gravity * 100.0)


## The same as the game comes, whatever the Gravity slider says.
static func stock_gravity(vy: float) -> float:
	if classic_fall:
		return GRAVITY
	return GRAVITY * lerpf(FALL_GRAVITY, 1.0, smoothstep(FALL_FULL, FALL_FROM, vy))



## How much harder the same drop lands than with plain gravity (the crash limits go up with it).
static func fall_speed() -> float:
	return 1.0 if classic_fall else FALL_SPEED


## Preload throws whips, flips and 360s off the lip.
func _air_preload() -> bool:
	return preload_tricks and not classic_air


## Take-off speed (m/s) that carries d metres to a landing dh higher, off a lip at `angle`
## (radians), without air drag; INF if no speed gets there.
static func flight_speed(d: float, dh: float, angle: float) -> float:
	if d * tan(angle) <= dh:
		return INF
	var lo := 0.5
	var hi := 60.0
	for i in 24:
		var v := (lo + hi) * 0.5
		var step := d / maxf(v * cos(angle), 0.01) / 200.0
		var vy := v * sin(angle)
		var y := 0.0
		for k in 200:
			var g := stock_gravity(vy)
			y += (vy - g * step * 0.5) * step
			vy -= g * step
		if y < dh:
			lo = v
		else:
			hi = v
	return hi if hi < 59.9 else INF


# Fold over a low crown only when the ground ahead rolls away gently.
# A sustained climb, steep lip, or open drop keeps its normal takeoff.
func _roller_unload(space: PhysicsDirectSpaceState3D, origin: Vector3, lv: Vector3, normal: Vector3) -> float:
	var along := Vector3(lv.x, 0.0, lv.z)
	var rise := -along.dot(normal)
	if rise <= 0.2 or normal.y <= 0.92:
		return 0.0
	var ahead := origin + along.normalized() * 2.4
	_reach_ray.exclude = [get_rid()]
	_reach_ray.from = ahead + Vector3.UP
	_reach_ray.to = ahead - Vector3.UP * 1.15
	var crown := space.intersect_ray(_reach_ray)
	if crown.is_empty():
		return 0.0
	var drop := origin.y - (crown.position as Vector3).y
	var amount := smoothstep(0.5, 2.4, lv.y) * smoothstep(0.4, 2.0, along.dot(crown.normal) + rise)
	return amount * smoothstep(0.92, 0.975, normal.y) * (1.0 - smoothstep(0.85, 1.15, drop))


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
	if _dr_imp != Vector3.ZERO:
		# the body's move pushes the bike back (Bike._drive_step)
		st.apply_impulse(_dr_imp, _dr_at - xf.origin)
		_dr_imp = Vector3.ZERO
	var ctrl := not is_crashed

	fwd_speed = lv.dot(fwd)
	speed = lv.length()
	_fakie_step(dt, ctrl)
	_climb_step(dt, ctrl, space, lv)
	lean = atan2(-right.y, up.y)
	var lean_rate := av.dot(fwd)

	# ---------------- steering from lean (balance by steering into the fall)
	_track_air_lean()
	var spd := absf(fwd_speed)
	var f_spd := clampf((spd - 1.0) / 5.0, 0.0, 1.0)
	# (backwards, right is still the right of where you're going: the bike's left)
	var steer_cmd := clampf(in_steer * steer_sensitivity * (1.0 - 2.0 * fakie_k), -1.0, 1.0) if ctrl else 0.0
	if damage and ctrl:                    # bent bars
		steer_cmd = clampf(steer_cmd + damage.pull * smoothstep(1.0, 4.0, spd), -1.0, 1.0)
	if body_throw and since_ground < 0.1 and ctrl and absf(in_steer) >= THROW_LOAD:
		# a lip coming up: loading and throwing a 360 turns the shoulders, not the bike off the side of it
		_lip_check -= 1
		if _lip_check <= 0:
			_lip_check = 4
			_lip_near = _lip_ahead(st.get_space_state(), lv)
		if _lip_near:
			steer_cmd *= 1.0 - THROW_STEADY
	else:
		_lip_check = 0
		_lip_near = false
	if _air_preload() and not body_throw and since_ground < 0.1:
		# winding up for a 360: the bike keeps going up the lip instead of turning off it
		steer_cmd *= 1.0 - 0.75 * absf(_spin_wind) * _wind_gate(lv)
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
		bank = asin(clampf(lean_normal.dot(flat_right.normalized()), -1.0, 1.0)) * turn_side
	var lean_flat := deg_to_rad(36.0 if legacy_turning else (LEAN_FLAT if moto.is_empty() else MX_LEAN_FLAT + SIT_LEAN * sit))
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
	var want_slide := ctrl and since_ground < 0.1 and absf(steer_cmd) > 0.6 and body_in > 0.5 and spd > SLIDE_MIN_SPEED and not fakie
	slide = move_toward(slide, 1.0 if want_slide else 0.0, dt * (4.0 if want_slide else SLIDE_RETURN))
	if not moto.is_empty():
		var loose := 0.0
		var back_in := 2.5
		var target_out := 0.0
		if ctrl and since_ground < 0.1 and not fakie:
			var over := absf(atan2(-right.dot(lean_normal), up.dot(lean_normal)))
			if motor_slide > 0.0 and grounded[0] and not grinding and contact_load.x > 30.0:
				var capacity := MU * (contact_load.x + _link_push) * WeatherGround.grip_at(contact_position[0]) * compound_grip()
				var drive := MxTraction.breakaway(in_throttle, _motor_f, capacity, contact_spin.x, wheel_brake(false))
				loose = drive * smoothstep(deg_to_rad(9.0), deg_to_rad(23.0), over) * smoothstep(3.0, 6.0, spd)
				loose *= lerpf(0.4, 1.0, smoothstep(float(moto["hp_min"]), 45.0, motor_hp))
				target_out = deg_to_rad(POWER_SLIDE_OUT) * in_throttle * lerpf(0.35, 1.0, smoothstep(deg_to_rad(10.0), deg_to_rad(38.0), over)) * lerpf(1.0, SIT_SLIDE, sit)
			# still hanging out the other way from the last turn, or nearly round: it grips, and comes in first
			var wrong := absf(yaw_off) if yaw_off * lean > 0.0 else 0.0
			var caught := maxf(smoothstep(deg_to_rad(4.0), deg_to_rad(14.0), wrong), smoothstep(deg_to_rad(42.0), deg_to_rad(60.0), absf(yaw_off)))
			loose *= 1.0 - caught
			if _land_assist > 0.0:           # just down: the gas drives it straight first, no power slide yet
				loose *= 1.0 - smoothstep(0.0, 0.25, _land_assist)
			# it only breaks loose for a moment, then hooks up with the gas still on. A turn the other way
			# has its own; in the same one it takes about a second off the gas (or upright) to get it back
			if over > deg_to_rad(8.0) and signf(lean) != _slide_side:
				_slide_side = signf(lean)
				_slide_left = motor_slide
				_slide_done = false
			_slide_rest = _slide_rest + dt if in_throttle < 0.2 or over < deg_to_rad(6.0) else 0.0
			if _slide_rest > 0.25 and over < deg_to_rad(6.0):
				_slide_side = 0.0  # a fresh corner can turn the same way
			if _slide_rest > 0.5:                 # (a pump of the throttle doesn't count)
				_slide_left = minf(_slide_left + motor_slide * 2.0 * dt, motor_slide)
				_slide_done = _slide_done and _slide_left < motor_slide * 0.9
			# Feathering the throttle spends the slide more slowly. Ease back
			# onto the knobs over the last part of the configured slide time.
			if loose > 0.05 and not _slide_done:
				_slide_left = maxf(0.0, _slide_left - dt * lerpf(0.72, 1.0, loose))
				_slide_done = _slide_left <= 0.0
			var remaining := smoothstep(0.0, maxf(0.001, minf(0.32, motor_slide * 0.62)), _slide_left)
			loose *= 0.0 if _slide_done else remaining
			target_out *= smoothstep(0.02, 0.34, loose)
			back_in = lerpf(4.5, 12.0, caught)
			if over > deg_to_rad(24.0) and in_throttle > 0.4 and spd > 4.0 and _land_assist <= 0.0:
				_mx_exit = 1.0
		_mx_exit = move_toward(_mx_exit, 0.0, dt * (1.0 / MX_EXIT_TIME if in_throttle > 0.4 and in_brake < 0.1 and since_ground < 0.25 else 6.0))
		_slide_out = lerpf(_slide_out, target_out, 1.0 - exp(-dt * (16.0 if target_out > _slide_out else 11.0)))
		power_slide = move_toward(power_slide, loose, dt * (7.0 if loose > power_slide else back_in))
		# the rider stays on it till the bike's straight again, not just till the tyre bites
		if not ctrl or since_ground > 0.3:
			_slide_ride = 0.0
		elif power_slide > 0.0 or absf(yaw_off) < deg_to_rad(5.0) or absf(yaw_off) > 1.6:
			_slide_ride = move_toward(_slide_ride, power_slide, dt * (10.0 if power_slide > _slide_ride else (0.0 if absf(yaw_off) > deg_to_rad(5.0) and absf(yaw_off) < 1.6 else 6.0)))
	_slide_lay = move_toward(_slide_lay, 0.0 if by_weight else slide, dt * 4.0)
	lean_cap = lerpf(lean_cap, minf(lean_cap + deg_to_rad(SLIDE_EXTRA), deg_to_rad(SLIDE_LEAN)), minf(slide, _slide_lay))
	if grip_assist and slide < 0.05:
		# what the tyres hold sideways now: weather under them, less what pedalling / braking uses
		var mu_side := MU * WeatherGround.grip() * _corner_grip()
		if WeatherGround.active() and since_ground < 0.25:
			mu_side = MU * minf(WeatherGround.grip_at(contact_position[0]), WeatherGround.grip_at(contact_position[1])) * _corner_grip()
		var used := clampf(maxf(brake_level() * 0.75, in_throttle * 0.35), 0.0, 0.9)
		mu_side *= sqrt(1.0 - used * used) * 0.85              # (0.85: margin for bumps)
		lean_cap = minf(lean_cap, atan(mu_side + tan(clampf(maxf(bank, 0.0), 0.0, deg_to_rad(LEAN_MAX)))))
	# Trail braking: leave the front tyre room to steer. Ease the rear
	# sideways before committing the rider to a full carve.
	var braking := 0.0
	var can_brace := ctrl and moto.is_empty() and not grinding and _on_wall == 0.0 and since_ground < 0.08 and not want_slide
	if can_brace:
		braking = smoothstep(0.35, 0.95, wheel_brake(false)) * smoothstep(0.12, 0.65, absf(steer_cmd))
		braking *= smoothstep(3.0, 7.0, fwd_speed) * (1.0 - smoothstep(0.0, 0.3, slide))
	_brake_turn = move_toward(_brake_turn, braking, dt * (10.0 if braking > _brake_turn else 6.0))
	var trail_brake := _brake_turn if can_brace else 0.0
	# Keep the normal rear grip curve. Only commit once lean agrees with steering.
	var inside := 0.0
	if grounded[0] and grounded[1] and slide < 0.05 and not in_wheelie():
		inside = smoothstep(0.0, 0.14, steer_cmd * lean) * (1.0 - smoothstep(0.16, 0.32, absf(yaw_off)))
	_brake_lead = steer_cmd * trail_brake * inside
	lean_cap -= minf(lean_cap, lean_flat) * (0.27 - 0.09 * inside) * trail_brake
	var max_lean := lean_cap * f_spd
	# coming back up out of a shlarp the rider lifts the bike slowly (user: slower return)
	var lean_in_rate := 2.0 if legacy_turning else h_lean_rate
	var lean_rate_max := lean_in_rate * (1.0 - (0.35 - 0.12 * inside) * trail_brake) * lerpf(1.0, SIT_CALM, sit)
	if slide > 0.0 and absf(steer_cmd * max_lean) < absf(lean_target):
		lean_rate_max = lerpf(lean_in_rate, SLIDE_LIFT_RATE, smoothstep(0.0, 0.3, slide))
	elif (slide > 0.0 or want_slide) and absf(steer_cmd * max_lean) > absf(lean_target):
		# laying it down into a shlarp: at the pre-Dec-11 rate. The nimble turn-in rate dropped it
		# so fast both tyres left the ground and it fell over (shlarp_flat)
		lean_rate_max = minf(lean_rate_max, SLIDE_LAY_RATE)
	var natural_turn := can_brace and slide < 0.05 and not in_wheelie() and not legacy_turning
	# Ease the last part of standing up. A direction reversal keeps full speed.
	if natural_turn and absf(steer_cmd) < 0.12 and absf(lean_target) < max_lean:
		lean_rate_max *= lerpf(0.45, 1.0, smoothstep(0.0, 0.42, absf(lean_target)))
	var lean_want := steer_cmd * max_lean
	if _on_wall > 0.0 and ctrl and flat_right.length_squared() > 0.01:
		# a wallride: the rider holds the bike square to the wall (it doesn't stand up as soon as
		# the steering eases off); steering leans it a little either side of that
		# (the raw contact normal: a wallride's planks are flat, and the smoothed one lags coming on)
		var hold := asin(clampf(avg_normal.dot(flat_right.normalized()), -1.0, 1.0))
		var angle := absf(hold)
		# Follow the transition as soon as the deck banks. Blend back to
		# normal steering on level boards and the old hold on steep walls.
		var assist := smoothstep(0.0, deg_to_rad(4.0), angle) * (1.0 - smoothstep(deg_to_rad(36.0), deg_to_rad(45.0), angle))
		assist *= smoothstep(3.0, 7.0, spd)
		var wall_hold := smoothstep(deg_to_rad(25.0), deg_to_rad(45.0), angle)
		var entry_hold := smoothstep(deg_to_rad(3.0), deg_to_rad(18.0), angle)
		var steep := lerpf(wall_hold, entry_hold, assist) * _on_wall
		# The bank already turns the bike. Keep fine corrections on top of
		# that lean, leaving countersteering and deliberate hard turns free.
		if steer_cmd * hold > 0.0:
			steer_cmd *= 1.0 - 0.94 * assist * _on_wall * (1.0 - smoothstep(0.60, 1.0, absf(steer_cmd)))
			lean_want = steer_cmd * max_lean
		# For a given turn radius tan(lean) scales with speed squared.
		# Limit the correction and lead the transition a little at speed.
		# Reference speed on the deck is about 39 km/h.
		var ratio := clampf(spd / 10.75, 0.86, 1.22)
		var lead := smoothstep(10.6, 12.5, spd) * deg_to_rad(6.0)
		hold += signf(hold) * lead * assist * (1.0 - smoothstep(deg_to_rad(18.0), deg_to_rad(35.0), angle))
		hold = lerpf(hold, atan(tan(hold) * ratio * ratio), assist)
		if steep > 0.0:
			var on_wall := clampf(hold + steer_cmd * deg_to_rad(15.0), -deg_to_rad(LEAN_MAX), deg_to_rad(LEAN_MAX))
			lean_want = lerpf(lean_want, on_wall, steep)
			max_lean = maxf(max_lean, absf(on_wall) * steep)
	# (past the cap - the ground under it flattened out, a berm ending - it comes down at once: the
	# cap is the tyres' limit, not something to ease toward)
	if legacy_turning or slide > 0.0 or want_slide or LEAN_EASE_ACCEL <= 0.0 or absf(lean_target) > max_lean + 0.02:
		lean_target = move_toward(lean_target, lean_want, dt * lean_rate_max)
		_lean_vel = 0.0
	else:
		# eased in and out (same top rate): it speeds up into the lean and slows into the held
		# angle instead of starting and stopping dead. (A dead start at full rate, with full key
		# steering, whipped the bike over so hard the tyres went light and the lean stuttered.)
		var to_go := lean_want - lean_target
		var v_goal := signf(to_go) * minf(sqrt(2.0 * LEAN_EASE_ACCEL * absf(to_go)), lean_rate_max)
		_lean_vel = move_toward(_lean_vel, v_goal, LEAN_EASE_ACCEL * dt)
		var step := _lean_vel * dt
		if absf(step) >= absf(to_go) and signf(step) == signf(to_go):
			lean_target = lean_want
			_lean_vel = v_goal if absf(to_go) > 0.0001 else 0.0
		else:
			lean_target += step
	# laid over relative to the ground, the fork's steer turns the bike less along the ground
	# (by ~cos of that lean): steer more to match, or the bike leans a lot but turns wide
	# (user: "leaning a lot in the berms but not turning as much as I should")
	var rel_now := atan2(-right.dot(lean_normal), up.dot(lean_normal)) if since_ground < 0.25 else lean
	var rel_cos := maxf(cos(rel_now), 0.45)
	var st_eq := atan(wheelbase * 9.81 * tan(lean_target) / (maxf(fwd_speed * fwd_speed, 1.0) * rel_cos))
	# Follow the corner with the front while the rear drifts. Fade
	# immediately on brake release and let countersteering take priority.
	var corner := trail_brake * smoothstep(0.0, 0.6, wheel_brake(false))
	corner *= smoothstep(0.0, 0.12, steer_cmd * lean_target)
	var turn_gain := 1.0 + 0.40 * corner
	if natural_turn:
		# Fade in with actual lean into the requested turn. Leave the fork
		# grip cap and the initial countersteer intact.
		var committed := smoothstep(0.02, 0.62, lean * signf(steer_cmd))
		var pace := smoothstep(6.0, 17.0, fwd_speed)
		var steer_weight := smoothstep(0.0, 0.35, steer_cmd * lean_target) * smoothstep(1.0, 4.0, fwd_speed)
		var extra := lerpf(0.14, 0.02, pace) * committed - 0.05 * (1.0 - committed) * pace
		turn_gain += (1.0 - smoothstep(0.12, 0.45, absf(bank))) * steer_weight * extra * (1.0 - brake_level())
	# Let the rear break loose progressively and regain grip over several ticks.
	# Restore it sooner if the rear is already well out of line.
	if natural_turn:
		var slip_angle := absf(yaw_off)
		var loose_rear := 0.83 * corner * (1.0 - smoothstep(0.10, 0.29, slip_angle))
		var recovery := lerpf(0.085, 0.018, smoothstep(0.12, 0.30, slip_angle))
		_rear_release = lerpf(_rear_release, loose_rear, 1.0 - exp(-dt / (0.024 if loose_rear > _rear_release else recovery)))
	else:
		_rear_release = 0.0
	var st_cmd := st_eq * turn_gain * f_spd + steer_cmd * deg_to_rad(35.0) * (1.0 - f_spd)
	# the tyres slip, so the fork angle alone turns the bike less than its lean asks: measure the
	# real turn and steer in until it matches the lean (user: "leaning a lot in the berms but not
	# turning as much as I should")
	if since_ground < 0.1 and spd > 4.0 and dt > 0.0:
		var flat_r := Vector3(right.x, 0.0, right.z)
		if flat_r.length_squared() > 0.01:
			var a_lat := ((lv - _prev_lv) / dt).dot(flat_r.normalized())
			_turn_lean = lerpf(_turn_lean, atan(a_lat / 9.81), 1.0 - exp(-dt / 0.12))
		st_cmd += clampf(lean_target - _turn_lean, -0.5, 0.5) * TURN_MATCH * f_spd * absf(steer_cmd) * (1.0 - slide) * (1.0 - _slide_ride)
	else:
		_turn_lean = lerpf(_turn_lean, lean, 0.2)
	_prev_lv = lv
	st_cmd += ((0.6 if legacy_turning else h_countersteer) * (lean - lean_target) + 0.07 * lean_rate) * f_spd   # countersteer kick (was 0.6: snappier turn-in)
	# rear stepped out (shlarp, washed-out carve): steer toward where the bike is going, like the
	# riders hold the drift in the videos, so it slides and comes back instead of spinning round
	# (rear out = nose turned in past the travel: yaw_off has the opposite sign to the lean)
	if since_ground < 0.1 and spd > 3.0 and yaw_off * lean < 0.0:
		# (in a power slide all the way: the front rolls where the bike's going while the back hangs out)
		st_cmd += lerpf(clampf(yaw_off, -0.6, 0.6) * smoothstep(0.08, 0.3, absf(yaw_off)) * CS_GAIN, clampf(yaw_off, -0.7, 0.7) - st_eq * f_spd * POWER_SLIDE_EASE, _slide_ride)
	if fwd_speed < -0.5:
		# backwards: the same lean goes round the same circle, with the steered wheel trailing
		st_cmd = lerpf(steer_cmd * deg_to_rad(20.0), st_eq + 0.35 * (lean - lean_target) + 0.05 * lean_rate, f_spd)
	var max_st := lerpf(deg_to_rad(h_steer_low), deg_to_rad(8.0), clampf(spd / 16.0, 0.0, 1.0))
	# never ask the front tyre for more lateral grip than it has
	# (a banked berm holds far more turn than flat ground: count the bank's support too, or at
	# speed the fork is clamped to ~4 deg and the bike can neither bite into the berm nor flick
	# from one lean to the other)
	var grip_acc := 9.81 * (MU * WeatherGround.grip() * lerpf(_corner_grip(), 1.0, slide) * 0.95 + tan(clampf(absf(bank), 0.0, deg_to_rad(LEAN_MAX))))
	grip_acc *= 1.0 + SIT_FRONT * sit * (1.0 - _sit_rough)       # (sat up by the tank, there's weight on it)
	max_st = minf(max_st, atan(wheelbase * grip_acc / (maxf(spd * spd, 0.01) * rel_cos)))
	if _slide_ride > 0.0 and yaw_off * lean < 0.0:
		max_st += minf(absf(yaw_off), 0.7) * _slide_ride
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
		if spinning:      # the bars turn into it
			st_cmd = -_spin_dir * deg_to_rad(SPIN_BARS) * _spin_shape + in_whip * deg_to_rad(AIR_FORK_WHIP) * 0.5
	var bar_rate := 5.0 * (whip_speed if since_ground > 0.08 and ctrl and not spinning else 1.0)     # (the fork turns in with the whip)
	steer = move_toward(steer, clampf(st_cmd, -max_st, max_st), dt * bar_rate)

	# ---------------- wheels
	var n_ground := 0
	var n_wall := 0
	var n_loaded := 0          # wheels carrying real load (not just a drooped tyre brushing the ground)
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
	# landing laid over and steering the way it leans: carving on into a turn, not landing crossed
	# up. The assists that square the bike to its travel would fight the turn and scrub its speed.
	var carve_in := clampf(steer_cmd * signf(lean), 0.0, 1.0) * smoothstep(deg_to_rad(20.0), deg_to_rad(40.0), absf(lean))
	var landing_contact := landing_start or _landing_window > 0.0
	_susp_peak = maxf(_susp_peak - dt * 0.6, 0.0)     # remembers the last ~0.15 s of compression
	_land_soak = maxf(_land_soak - dt, 0.0)
	var soak := 1.0 + (LAND_SOAK_REB - 1.0) * smoothstep(0.0, LAND_SOAK_TIME * 0.5, _land_soak) if ctrl else 1.0
	var landing_load := 0.0
	var landing_normal_speed := 0.0
	var bottomed_on_landing := false
	var harsh_bottom_out := false
	_hit_wait.x = maxf(0.0, _hit_wait.x - dt)
	_hit_wait.y = maxf(0.0, _hit_wait.y - dt)
	contact_speed = Vector2.ZERO
	rear_lateral_speed = 0.0
	contact_skid = Vector2.ZERO
	contact_load = Vector2.ZERO
	contact_lock = Vector2.ZERO
	contact_spin = Vector2.ZERO
	# the tyre touches where the ground is perpendicular to the hub: cast along the last
	# ground normal, projected into the wheel plane (straight down on flat ground)
	var gn := avg_normal if since_ground < 0.25 else Vector3.UP
	var down_w := -(gn - right * gn.dot(right))
	down_w = down_w.normalized() if down_w.length_squared() > 0.01 else -up
	var unload := 0.0
	if ctrl and moto.is_empty() and not grinding and not landing_contact and not in_pop and not in_tuck \
			and load_t <= 0.0 and _on_wall == 0.0 and since_ground == 0.0 and lv.y > 0.5 and fwd_speed > 4.0:
		unload = _roller_unload(space, xf.origin, lv, gn)
	# Remember the crest across a short hop so the beta rider doesn't
	# stand up for a jump and feed a second impulse back into the bike.
	if unload > 0.1:
		_roller_time = 0.20
	elif in_pop or in_tuck or not ctrl or grinding:
		_roller_time = 0.0
	elif since_ground == 0.0 or since_ground > 0.7:
		_roller_time = maxf(0.0, _roller_time - dt)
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
		if hit.is_empty() and gn == Vector3.UP and up.dot(Vector3.UP) < 0.8:
			# coming onto a wallride from the air, laid over: straight down misses the wall, so
			# feel along the bike's own down too (wallrides only: every other landing is unchanged)
			_wheel_ray.to = origin - up * ray_len
			var wh := space.intersect_ray(_wheel_ray)
			var wc: Object = wh.get("collider")
			if not wh.is_empty() and wc is Node and (wc as Node).has_meta("wallride"):
				hit = wh
				cdir = -up
			_wheel_ray.to = origin + down_w * ray_len
		var x_best := ray_len - origin.distance_to(hit.position) if not hit.is_empty() else -1.0
		var no_air := float(damage.sink[wi]) if damage else 0.0      # (a flat: the hub sits lower)
		if no_air > 0.0 and not hit.is_empty():
			x_best -= no_air
			if x_best <= 0.0:
				hit = {}
				x_best = -1.0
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
				var xe := wheel_r + susp_down - hub_w.distance_to(eh.position) - no_air
				if xe > x_best + 0.004:
					x_best = xe
					hit = eh
					cdir = dir
					edge_n = -dir
			_wheel_ray.from = origin
		contact_terrain[wi] = not hit.is_empty() and hit.collider is Terrain
		if hit.is_empty():
			grounded[wi] = false
			_wheel_air[wi] += dt
			_grip_mem[wi] = 0.0           # off the ground: nothing to remember
			if wi == 1:
				_front_grip_fs = 0.0
			_hub_y[wi] = move_toward(_hub_y[wi], -susp_down, dt * 1.5)
			_omega[wi] *= 0.998
			if wi == 0 and not moto.is_empty() and ctrl:
				_motor_in_air(dt)
			if wheel_brake(front) > 0.2 and ctrl and (not beta_whip or since_ground <= 0.08):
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
		if contact_terrain[wi] and edge_n == Vector3.ZERO:
			# ruts dug into the ground (RutField): the tyre sits down in a groove (and up on a lip),
			# and the groove's walls tilt the surface it pushes on, so a rut holds the wheel in it
			var roll := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z).normalized()
			var rd := RutField.wheel_depth(p, roll, wheel_r, not moto.is_empty())
			if not moto.is_empty():
				rd -= RutField.sink[wi]            # (the soil gives under a tyre that's digging)
			if rd != 0.0:
				x_best += rd * cdir.dot(-Vector3.UP)
				if x_best <= 0.0:
					# only just touching, over a groove: the tyre's above the dug surface
					grounded[wi] = false
					n_ground -= 1
					continue
				p.y += rd
				# only the walls' tilt across the tyre: a tyre always sits at the front end of the
				# groove it's digging, and the floor rising ahead of it must not brake it
				var rs := RutField.slope_at(p)
				var side_flat := Vector2(right.x, right.z)
				side_flat = side_flat.normalized() if side_flat.length_squared() > 0.01 else Vector2.ZERO
				var across := clampf(rs.dot(side_flat), -RUT_WALL_MAX, RUT_WALL_MAX)
				n = (n - Vector3(side_flat.x, 0.0, side_flat.y) * across * RUT_WALL).normalized()
		nsum += ground_n if ground_n != Vector3.ZERO else n
		var hc: Object = hit.get("collider")
		if hc != null and hc is Node and (hc as Node).has_meta("wallride"):
			n_wall += 1
		contact_normal[wi] = ground_n if ground_n != Vector3.ZERO else n
		var x := x_best
		# (sliding: a tyre on the rail itself - the round top of it, at the rail's height - only rubs it)
		if x > 0.05 and not (grinding and (edge_n != Vector3.ZERO or absf(p.y - _g_top.y) < 0.06)):
			n_loaded += 1
		elif grinding or (ctrl and _g_near > 0.0 and p.y < _g_near_y - 0.1):
			# (also: on a rail, a tyre's edge rubbing the rail beside the chainring just rubs)
			# on (or dropping onto) a rail: a hanging tyre that brushes the ground under a low rail
			# carries nothing, and must not grip sideways (the bike slides crossways along a rail).
			# Only well below that rail: a stair nosing or a ledge top reads as an edge too, and a
			# tyre landing on it must take the landing.
			grounded[wi] = false
			n_ground -= 1
			continue
		_susp_peak = maxf(_susp_peak, x)
		var d := ray_len - x
		_hub_y[wi] = up_w + wheel_r - d
		var vc := lv + av.cross(p - com)
		# stroke speed along the ray, less the tyre's sideways travel over the ground. (Laid over in a
		# turn the ray is tilted, and the tyres' sideways travel - the yaw swinging the wheels round,
		# any slip - read as stroke: the dampers jacked the rear up off the ground and the front
		# down. Flat carve: rear tyre light 137 ticks, back stepped out 45 deg, 23 -> 13 km/h.)
		# Sideways is measured on the ground's smoothed slope, not on the normal of the spot the tyre
		# touches: on a log or rock edge hit at an angle that normal is steeply tilted, so its
		# "sideways" held part of the real hit and the damper let off-angle bumps kick the bike over.
		var side_g := fwd.cross(lean_normal)
		side_g = side_g.normalized() if side_g.length_squared() > 0.01 else Vector3.ZERO
		# (with the tyre's contact normal here, angled_rough_fast knocked the bike over 6.5 deg vs 2.0
		# before the change; on the smoothed slope 2.6-3.1 deg, and the carve keeps both tyres down)
		var x_dot := (vc - side_g * vc.dot(side_g)).dot(cdir)
		compression_speed = maxf(compression_speed, x_dot)
		var normal_speed := maxf(-vc.dot(n), 0.0)
		var matched_landing := 0.0
		# a shorter stroke (ts < 1): stiffer, so the bike sags the same share of it, with damping
		# raised to keep the same damping ratio (exactly the V10's numbers at ts = 1)
		var damp_s := 1.0 / sqrt(ts) * damp_k[wi] * (float(damage.damp[wi]) if damage else 1.0)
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
		var prog := 1.0 + k_prog * _end_prog(wi) * 0.5 * minf(x, stroke) / stroke
		# (with real springs the cone is its own valve: it doesn't blow open like the shims, VALVE_V)
		var cone := float(rig.get("hbo", HBO)[wi]) * susp_bottom[wi] * damp_s * smoothstep(HBO_FROM, HBO_FULL, x / stroke)
		if _springs[wi].is_empty():
			compression_damping += cone
			cone = 0.0
		var spring := _spring_at(wi, x) if not _springs[wi].is_empty() else k_spring * _end_k(wi) / ts * spring_k[wi] * susp_spring[wi] * _curve(wi, x / stroke) * x * prog
		var rebound_damping := c_reb * damp_s * susp_reb[wi] * soak
		# Open the early stroke for chatter and let the wheels extend into
		# troughs. Add support at depth and keep Trail's landing recovery.
		if roller_tune and not _roller_setup.is_empty() and not landing_contact and soak <= 1.0:
			var tune: Vector3 = _roller_setup[wi]
			# The linkage curves use a 31% rear sag reference. Keep both
			# ends supple through mid-stroke on those two bikes.
			var depth := smoothstep(0.35, 0.72, x / stroke) if _rear_curve.is_empty() else smoothstep(0.46, 0.78, x / stroke)
			var relief := (1.0 - depth) * (1.0 - smoothstep(1.6, 3.2, absf(x_dot)))
			compression_damping *= 1.0 - tune.x * relief + tune.z * depth
			rebound_damping *= 1.0 - tune.y * relief
		var fs := spring + (compression_damping if x_dot > 0.0 else rebound_damping) * (x_dot if _springs[wi].is_empty() else minf(x_dot, VALVE_V + (x_dot - VALVE_V) * VALVE_OPEN))
		fs += cone * maxf(x_dot, 0.0)
		# bottom-out resistance: a firmer bumper that also starts a little earlier in the travel
		var bottom_x := (bottom_x0 - 0.03 * clampf(susp_bottom[wi] - 1.0, 0.0, 1.0)) * ts
		if ctrl and x > bottom_x:
			fs += K_BOTTOM * h_heft / ts * susp_bottom[wi] * (x - bottom_x)
		if not ctrl:
			# a riderless bike: the same spring / damping ratio scaled to its own weight (the
			# rates for bike + rider fired the 14 kg bike off at 7 g), capped below a catapult
			if moto.is_empty():
				fs = minf(fs * RIDERLESS_SCALE, BIKE_MASS * 9.81 * 6.0)
			else:
				fs = minf(fs * h_bike_mass / (h_bike_mass + RIDER_MASS), h_bike_mass * 9.81 * 3.0)
		peak_impact = maxf(peak_impact, x_dot)
		var bo := x > BOTTOMED * stroke
		if bo and not _bottomed[wi]:
			bottom_outs += 1
		if bo and landing_contact:
			bottomed_on_landing = true
			var peak_normal := maxf(_landing_normal_speed if _landing_window > 0.0 else 0.0, landing_normal_speed)
			landing_load = maxf(landing_load, peak_normal * 0.85 + 1.0)
			# (was 10.4 / 14.0 m/s: big flat landings threw you off too readily)
			harsh_bottom_out = harsh_bottom_out or (peak_normal > lerpf(15.0, 18.0, matched_landing) * fall_speed() * sqrt(maxf(gravity, 1.0)) * susp_capacity[wi]
				and (matched_landing < 0.35 or absf(fwd.dot(n)) > 0.45))
		_bottomed[wi] = bo
		# Never pull the wheel down or weaken bottom-out protection.
		if unload > 0.0 and n_wall == 0:
			fs -= minf(maxf(fs, 0.0) * 0.75, mass * 12.0) * unload * (1.0 - smoothstep(0.76, 1.0, x / stroke))
		fs = maxf(fs, 0.0)
		# tyre frame
		var wdir := fwd.rotated(up.normalized(), -steer) if front else fwd
		var f := wdir - n * wdir.dot(n)
		if f.length_squared() < 1e-4:
			continue
		f = f.normalized()
		var s := f.cross(n)
		var v_lat := vc.dot(s)
		if not front:
			rear_lateral_speed = v_lat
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
		if not front:
			w_grip *= 1.0 + CLIMB_GRIP * _climb
		if mx_tyre != 0 and not moto.is_empty():
			w_grip *= compound_grip()
			w_drag *= 1.10 if mx_tyre == 1 else 0.91
		if damage:
			w_grip *= float(damage.grip[wi])
			w_drag *= float(damage.drag[wi])
		var stop_cap := absf(v_long) * 0.5 * _eff_mass(inverse_mass, inverse_inertia, r, f) / dt
		var f_long := 0.0
		# no pedalling through an edge contact: it would drive the wheel straight up the rock face
		var lat_want := 0.0
		if not front and ctrl and not moto.is_empty():
			lat_want = -v_lat * K_LAT
			f_long += _motor_drive(dt, v_long, p, n, f, com, (fs + _link_push) * w_grip, lat_want, stop_cap)
		elif not front and ctrl and in_throttle > 0.0 and edge_n == Vector3.ZERO and not fakie:
			var spin_out := 1.0 if h_top_speed <= 0.0 else clampf((h_top_speed - v_long) / 2.5, 0.0, 1.0)   # (single speed)
			f_long += in_throttle * minf(DRIVE_MAX, h_power / maxf(absf(v_long), 0.8)) * spin_out * (damage.drive if damage else 1.0) * (1.0 + CLIMB_LEGS * _climb)
		# in a shlarp the brake is the back one: the rear slides, the front keeps steering
		# (eased off: a laid-over tyre dragging behind pulls the nose out of the turn; the scrub
		# comes from both tyres sliding sideways)
		var sl := maxf(slide, 1.0 if want_slide else 0.0)     # rear-only from the first tick (no stoppie)
		var brake := _brake_force(front, sl) if ctrl else 0.0
		if fakie and ctrl and not front and moto.is_empty():
			brake += FAKIE_LEGS * (1.0 - in_throttle)
		f_long -= signf(v_long) * minf(brake + CRR * fs * w_drag, stop_cap)
		var lat_cap := absf(v_lat) * 0.5 * _eff_mass(inverse_mass, inverse_inertia, r, s) / dt
		var f_lat := clampf(-v_lat * K_LAT, -lat_cap, lat_cap)
		if _land_assist < 0.0:
			_land_assist = MX_SIDE_TIME if not moto.is_empty() and in_throttle > MX_SIDE_GAS else LAND_ASSIST_TIME      # first contact after the air
			_land_k = 1.0
			if not moto.is_empty() and not front and in_throttle > 0.4 and since_ground > 0.4:
				_mx_front = MX_FRONT_TIME * smoothstep(0.2, 1.0, since_ground)        # the rear first, on the gas
		var crossed := absf(Vector2(lv.x, lv.z).angle_to(Vector2(fwd.x, fwd.z))) if Vector2(lv.x, lv.z).length() > 2.0 else 0.0
		if up.dot(n) > 0.6:
			crossed = minf(crossed, PI - crossed)          # (backwards is straight too, not over on its back)
		var assist := _land_k * (1.0 - carve_in) * landing_assist * (1.0 - smoothstep(deg_to_rad(lerpf(12.0, 40.0, landing_assist)),
			deg_to_rad(lerpf(30.0, 60.0, landing_assist)), crossed))
		var scrub_to := LAND_SCRUB
		if not moto.is_empty() and in_throttle > MX_SIDE_GAS:       # on the gas the rear drives it straight, from further round
			assist = _land_k * landing_assist * (1.0 - smoothstep(deg_to_rad(58.0), deg_to_rad(78.0), crossed))
			scrub_to = lerpf(LAND_SCRUB, MX_SIDE_SCRUB, smoothstep(deg_to_rad(10.0), deg_to_rad(30.0), crossed))
		var fv := Vector2(f_lat * lerpf(1.0, scrub_to, assist), f_long)
		var grip_fs := fs
		if ctrl and FRONT_GRIP_MEMORY > 0.0:
			_grip_mem[wi] = maxf(fs, lerpf(float(_grip_mem[wi]), fs, 1.0 - exp(-dt / FRONT_GRIP_MEMORY)))
			grip_fs = maxf(fs, float(_grip_mem[wi]) * FRONT_GRIP_HOLD)
			if front:
				_front_grip_fs = _grip_mem[wi]
		if not front and not moto.is_empty():
			grip_fs += _link_push         # (what the chain's pull adds to the tyre's load: a lot, at this power)
		var fmax := MU * grip_fs * w_grip
		var cg := lerpf(_corner_grip(), 1.0, sl)
		if not front and not moto.is_empty() and power_slide > 0.0:
			var rear_angle := atan2(absf(v_lat), maxf(absf(v_long), 2.0))
			var contact_bank := absf(atan2(-right.dot(n), up.dot(n)))
			var limit := MxTraction.side_limit(absf(fv.x), grip_fs, contact_bank, rear_angle, _slide_out, power_slide, POWER_SLIDE_HOLD)
			fv.x = clampf(fv.x, -limit, limit)
		if not front and natural_turn:
			fv.x *= 1.0 - _rear_release
		elif not front and trail_brake > 0.0:
			# Restore grip as the back steps out, before the bike spins.
			var release := 1.0 - smoothstep(deg_to_rad(5.0), deg_to_rad(16.0), absf(yaw_off))
			fv.x *= 1.0 - 0.78 * corner * release
		if not front and _spinout > 0.0:
			fv.x *= lerpf(1.0, SPIN_SIDE, smoothstep(0.5, 4.0, _spinout))
		var fe := Vector2(fv.x / cg, fv.y)
		if front and ctrl and absf(v_long) > 4.0:
			front_ticks += 1
			if fe.length() > fmax:
				front_sat += 1
		# Round the transition into sliding without exceeding available grip.
		if natural_turn and absf(steer_cmd) > 0.05 and fmax > 0.0:
			var demand := fe.length() / fmax
			if demand > 0.90:
				var u := minf(1.0, (demand - 0.90) / 0.20)
				fe *= (0.90 + 0.20 * u - 0.10 * u * u) / demand
		elif fe.length() > fmax:
			fe = fe.normalized() * fmax
		fv = Vector2(fe.x * cg, fe.y)
		# the linkage's own push: the chain's pull holds the back end up under power (anti-squat),
		# the brake pulls it down as the weight goes forward (anti-rise). Shares of the weight the
		# drive / brake moves between the wheels.
		var push := 0.0
		if not front and ctrl and (not _rear_curve.is_empty() or not _springs[0].is_empty()):
			var u := clampf(x / stroke, 0.0, 1.0)
			push = (fv.y * lerpf(_anti_squat[0], _anti_squat[1], u) if fv.y > 0.0
				else fv.y * lerpf(_anti_rise[0], _anti_rise[1], u) * signf(v_long)) * LINK_COM_HEIGHT / wheelbase
			if _climb > 0.0 and not moto.is_empty() and push > 0.0:
				push = lerpf(push, minf(push, fs * CLIMB_LINK), _climb)
		if not front:
			_link_push = maxf(push, 0.0)
			if _clutch_lift > 0.0:
				# As the clutch bites the rider pulls back against the bars.
				# Scale by actual rear traction. Braking or a slide kills the lift.
				var tug := minf(maxf(fv.y, 0.0) * wheel_r, 720.0) * _clutch_lift
				st.apply_torque(right * tug)
				if not grounded[1] and tug > 120.0:
					_mx_front = maxf(_mx_front,0.5)
				_clutch_lift = 0.0
			if _reach_tq > 0.0:
				st.apply_torque(right * -_reach_tq)
				_reach_tq = 0.0
		var force := n * maxf(fs + push, 0.0) + s * fv.x + f * fv.y
		st.apply_force(force, p - xf.origin)
		if not front and _mx_front > 0.0 and not grounded[1]:
			var slap := minf((p - com).cross(force).dot(right), 0.0)
			st.apply_torque(-right * slap * MX_FRONT_SOAK * smoothstep(0.0, 0.5, _mx_front))
		if assist > 0.0:
			# the rider's legs and arms take the sideways part of the landing: the impact and
			# the tyre scrub don't lever the bike over (without this a hard landing a few
			# degrees off the ground's tilt flicked the bike flat in 0.1 s)
			var roll_tq := (p - com).cross(force).dot(fwd)
			st.apply_torque(-fwd * roll_tq * LAND_ROLL_ABSORB * assist)
		var locked := brake > 0.0 and absf(f_long) >= fmax * 0.98
		_omega[wi] = 0.0 if locked else v_long / wheel_r
		if not front and _spinout > 0.0 and not locked:
			_omega[wi] = (v_long + _spinout) / wheel_r
		elif not front and not moto.is_empty() and fv.y > 0.0 and not locked:
			# the driven tyre always turns a little faster than the ground goes by, a lot near its limit
			var used := fv.y / maxf(fmax, 1.0)
			_omega[wi] += (0.03 * used * absf(v_long) + 9.0 * smoothstep(0.6, 1.0, used)) / wheel_r
		if fs > 30.0:
			contact_position[wi] = p
			var material := "trail" if hit.collider is Terrain else ""
			if material == "" and hit.collider is Object:
				material = str(hit.collider.get_meta("audio_surface", hit.collider.get_meta("surface", "")))
			contact_material[wi] = material
			contact_load[wi] = fs
			contact_lock[wi] = float(locked)
			contact_spin[wi] = maxf(absf(_omega[wi]) * wheel_r - absf(v_long), 0.0) if front or _spinout <= 0.0 or locked else _spinout
			if ctrl and normal_speed > 1.45 and _hit_wait[wi] <= 0.0:
				_hit_wait[wi] = 0.115
				wheel_hit.emit(wi, normal_speed)
			contact_speed[wi] = absf(v_long)
			var slip := absf(v_lat) + (absf(v_long) * 0.4 if locked else 0.0)
			contact_skid[wi] = smoothstep(0.15, 2.5, slip) * smoothstep(0.8, 5.0, absf(v_long))
			if not front and _spinout > 0.0:
				contact_skid[wi] = maxf(contact_skid[wi], 0.8 * smoothstep(0.5, 6.0, _spinout))
		if ctrl and fs > 30.0:
			var surface := hit.collider as Terrain
			if surface:
				dust.dirt = surface.trail_surface(p)
			else:   # rocks (TrailRocks) throw no dust
				var top: String = (hit.collider as Object).get_meta("surface", "") if hit.collider is Object else ""
				dust.dirt = 0.0 if top == "rock" else (0.12 if top == HomeYard.GRASS else 1.0)
			dust.point = p + n * 0.055
			# (thrown out behind the way the tread goes: a driven wheel's always forwards, whichever way it's rolling)
			dust.direction = (n * 0.33 - f * (1.0 if not front and _motor_f > 1.0 else signf(v_long)) + s * clampf(v_lat * 0.34, -0.75, 0.75)).normalized()
			var side_load := smoothstep(0.22, 0.85, absf(fv.x) / maxf(fmax, 1.0))
			var pressure := smoothstep(100.0, 920.0, fs)
			var carve := smoothstep(0.11, 0.57, absf(lean)) * smoothstep(0.18, 0.75, absf(steer_cmd))
			var scrub := maxf(maxf(side_load * 0.84, carve * 0.60), maxf(contact_skid[wi], wheel_brake(front) * 0.55))
			dust.strength = smoothstep(2.2, 12.0, absf(v_long)) * pressure * scrub
			if wi == 1:
				dust.strength *= 0.66
			elif _spinout > 0.0:
				dust.strength = maxf(dust.strength, smoothstep(1.0, 9.0, _spinout) * pressure)
			if absf(v_long) > 2.2:
				dust.strength = maxf(dust.strength, previous_dust * exp(-11.0 * dt))
			if wheel_air > 0.11 and normal_speed > 0.7:
				var landing := dust.copy()
				landing.direction = (n * 0.68 - f * signf(v_long) * 0.48).normalized()
				landing.strength = lerpf(0.28, 1.0, smoothstep(0.7, 10.5 if moto.is_empty() else 7.5, normal_speed))
				if not moto.is_empty():
					landing.drive = lerpf(0.4, 1.0, in_throttle)          # (a heavy bike: a bigger cloud, TireDust._land_burst)
				_dust_landings[wi] = landing
				_dust_recorded_landings[wi] = landing

	contact_roughness = smoothstep(0.35, 3.0, compression_speed)
	avg_normal = (nsum / float(n_ground)).normalized() if n_ground > 0 else Vector3.UP
	# on a Workshop wallride (kept through a probe missing for a tick or two)
	_on_wall = move_toward(_on_wall, 1.0 if n_wall > 0 else 0.0, dt * (8.0 if n_wall > 0 else 4.0))
	if n_wall > 0 and ctrl:
		# wallride stick: on a steep wall gravity barely presses the tyres in, and the suspension
		# pushed the bike straight off it. A rider carving along it holds on; fades out below ~4 m/s
		# (Workshop wallrides only)
		var steep := 1.0 - smoothstep(0.55, 0.8, avg_normal.dot(Vector3.UP))
		st.apply_central_force(-avg_normal * mass * WALL_STICK * steep * smoothstep(3.0, 7.0, spd))
	if n_ground > 0 and since_ground < 0.25 and LEAN_NORMAL_TC > 0.0:
		var k := 1.0 - exp(-dt / LEAN_NORMAL_TC)
		# (slerp can't find an axis between two normals this close, and says so every tick)
		lean_normal = (lean_normal.lerp(avg_normal, k) if lean_normal.dot(avg_normal) > 0.99999 \
			else lean_normal.slerp(avg_normal, k)).normalized()
	else:
		lean_normal = avg_normal
	if _land_k > 0.0 and n_ground > 0:
		# the rider swings the bike straight under them (nose to the direction of travel)
		var vg := lv - avg_normal * lv.dot(avg_normal)
		var fg := fwd - avg_normal * fwd.dot(avg_normal)
		if vg.length() > 2.0 and fg.length_squared() > 0.01:
			var ang := fg.normalized().signed_angle_to(vg.normalized(), avg_normal)
			if absf(ang) > deg_to_rad(120.0) and up.dot(avg_normal) > 0.6:
				ang = wrapf(ang + PI, -PI, PI)          # (a 180: square it up backwards)
			var gassed := not moto.is_empty() and in_throttle > MX_SIDE_GAS
			var yaw_k := MX_SIDE_YAW if gassed else 1.0
			if absf(ang) < deg_to_rad(78.0 if gassed else 60.0):
				var rate := av.dot(avg_normal)
				st.apply_torque(avg_normal * clampf(ang * LAND_YAW_GAIN - rate * LAND_YAW_DAMP,
					-LAND_YAW_MAX, LAND_YAW_MAX) * yaw_k * _land_k * (1.0 if gassed else 1.0 - carve_in) * landing_assist * h_heft)
	if ctrl and n_ground > 0 and _land_soak > 0.0:
		# landed still laid over: the suspension points half sideways and can't take the hit, so
		# it sprang the whole bike back into the air (~0.5 m). The legs soak that up instead.
		var vn := lv.dot(avg_normal)
		var laid := smoothstep(deg_to_rad(20.0), deg_to_rad(45.0), absf(lean))
		if vn > 0.3 and laid > 0.0:
			st.apply_central_force(-avg_normal * mass * (vn - 0.3) * LAND_LEAN_SOAK * laid)
	if ctrl and _land_soak > 0.0:
		# landed laid over into a turn (user, from the clips: lands ~60-70 deg over and carves on).
		# The touchdown hit pushes the tyres up beside the weight and rolls the bike further down:
		# it went flat. The rider's legs catch it at a carving lean and it rides on in the turn.
		var rel_l := atan2(-right.dot(avg_normal), up.dot(avg_normal)) if n_ground > 0 else lean
		var past := absf(rel_l) - deg_to_rad(LAND_CARVE_LEAN)
		var falling := lean_rate * signf(rel_l)
		if past > -0.2 and falling > 0.0:
			st.apply_torque(-fwd * h_heft * signf(rel_l) * clampf(falling * LAND_CATCH_DAMP + maxf(past, 0.0) * LAND_CATCH_K, 0.0, LAND_CATCH_MAX))
	if ctrl and n_ground > 0 and since_ground > 0.25:
		_land_soak = LAND_SOAK_TIME             # down from real air: the legs soak up the rebound
	if landing_start and n_ground > 0 and _landing_window <= 0.0 and landing_load > 0.8:
		# square to the ground and going its way: a clean landing (feedback pulse)
		var lv_n := lv.normalized() if lv.length() > 0.5 else fwd
		last_landing_clean = up.dot(avg_normal) > 0.94 and absf(fwd.dot(avg_normal)) < 0.2 and absf(sin(_yaw_true)) < 0.21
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
	_g_off = maxf(_g_off - dt, 0.0)
	_g_near = maxf(_g_near - dt, 0.0)
	if grinding and (not ctrl or n_loaded > 0):
		_grind_end(0.2, "wheel down" if n_loaded > 0 else "crashed")
	if ctrl and not grinding and n_loaded == 0 and _g_off <= 0.0 and rider.visible:
		_grind_find(st, space, xf)
	if grinding:
		_grind_step(st, space, xf, dt)
	if grinding:
		# on the rail: in the air for the air systems, on the ground for the pop
		since_ground = minf(since_ground, 0.1)
		air_time = 0.0
	var airborne := since_ground > 0.08
	# A turn held off a crest is still steering. Only count ground
	# contact so a fresh push at takeoff can still initiate a spin.
	if not ctrl or grinding or absf(in_steer) < 0.25 or _carve_hold * in_steer < 0.0:
		_carve_hold = 0.0
	elif n_ground > 0 and absf(in_steer) > 0.4:
		_carve_hold = signf(in_steer) * minf(absf(_carve_hold) + dt, 0.25)
	# A shallow trail break after a turn can send both wheels clear even
	# while descending. Keep the rider supple through a short coast.
	_jump_recent = 0.25 if in_pop or in_tuck else maxf(0.0, _jump_recent - dt)
	if not airborne or not ctrl or grinding or not moto.is_empty() or _on_wall > 0.0 \
			or _jump_recent > 0.0 or absf(in_pitch) > 0.1 or trick != 0 or spinning \
			or maxf(absf(in_whip), absf(in_rear_whip)) > 0.1 or since_ground > 0.55:
		_coast_hop = false
	elif not _was_airborne:
		_coast_hop = fwd_speed > 4.0 and lv.y < 1.2 and lv.y > -6.0 and _time_to_ground(space, lv) < 0.42
	# A held manual is not a new trick request. Carry it across a short
	# gap unless the rider pops, tucks or releases the stick to re-arm.
	_manual_recent = maxf(0.0, _manual_recent - dt)
	# A stick used for balance on the ground can be the flip axis in flight.
	# Keep that hold through the wheel-contact transition, including diagonal pulls.
	var balancing := in_pitch > 0.1 or (split_pitch and in_flip > 0.1)
	# A manual on a steep descent can still point below the horizon.
	var trail_lift := fwd.dot(avg_normal) if split_pitch else fwd.y
	if grounded[0] and (not grounded[1] or split_pitch) and trail_lift > 0.055 and balancing and (_wheelie_t >= 0.06 or split_pitch):
		_manual_recent = 0.24
	if not ctrl or grinding or in_pop or in_tuck or _pop_was or not balancing or not moto.is_empty():
		_manual_recent = 0.0
	if n_ground > 0:
		_manual_pitch = clampf(asin(clampf(fwd.y, -1.0, 1.0)), deg_to_rad(-35.0) if split_pitch else 0.0, deg_to_rad(32.0))
		_manual_skip = false
	elif balancing and ctrl and moto.is_empty() and _jump_recent <= 0.0 and not grinding \
			and ((split_pitch and since_ground <= dt * 1.5) or (airborne and not _was_airborne and not _manual_skip)):
		if _manual_recent > 0.0 or (split_pitch and _manual_pitch > 0.08):
			_manual_skip = _time_to_ground(space, lv) < 0.85
			if _manual_skip and split_pitch:
				# Catch the rear-wheel kick before the 80 ms airborne threshold.
				# Remove only excess nose-up rate, leaving yaw, roll and speed intact.
				var excess := maxf(0.0, av.dot(right) - 0.65)
				av -= right * excess
				st.angular_velocity = av
	if not balancing or in_pop or in_tuck or grinding or not ctrl or (not split_pitch and beta_whip and maxf(in_brake, in_throttle) > 0.1):
		_manual_skip = false
	if not airborne or grinding or not ctrl:
		_combined_air = false
		spinning = false
		_spin_shape = 0.0
		_spin_settle = false
		if (flipping != 0.0 or _flip_wait) and in_pitch < -0.05:
			_lean_wait = true
		if flipping != 0.0 or _flip_wait or not ctrl:
			_flip_clear()

	# aero drag
	st.apply_central_force(-lv * lv.length() * CDA)
	# the fall (FALL_GRAVITY): eased in over the first moments off the ground, none on a rail
	if ctrl and airborne and not grinding:
		st.apply_central_force(Vector3.DOWN * mass * (air_gravity(lv.y) - GRAVITY) * smoothstep(0.08, 0.16, since_ground))
	elif not ctrl and airborne and gravity != 1.0:
		st.apply_central_force(Vector3.DOWN * mass * (gravity - 1.0) * GRAVITY)

	# ---------------- yaw relative to direction of travel (for whips)
	var hv := Vector3(lv.x, 0, lv.z)
	var bf := Vector3(fwd.x, 0, fwd.z)
	yaw_off = 0.0
	if hv.length() > 1.0 and bf.length() > 0.2:
		yaw_off = -bf.normalized().signed_angle_to(hv.normalized(), Vector3.UP)
	_yaw_true = yaw_off
	if fakie and not spinning and absf(yaw_off) > PI * 0.5:
		yaw_off = wrapf(yaw_off - PI, -PI, PI)          # (straight is backwards here: whips and landings go by that)
	var turned_back := airborne and up.y > 0.3 and absf(_yaw_true) > deg_to_rad(115.0) and (_spin_settle or not spinning)
	look_back = ctrl and hv.length() > 1.0 and (fakie and not (airborne and spinning) or turned_back)
	if turned_back and spinning:
		fakie_side = _spin_dir

	if ctrl:
		var flip_input := in_flip if split_pitch else in_pitch
		if body_throw:
			_throw_read(dt, airborne, lv)
		# what's held on the lip (Preload): follows the input up at once, fades in ~0.25 s
		if not airborne:
			var wv := Vector2(in_whip, in_rear_whip)
			for c in 2:
				if absf(wv[c]) >= absf(_lip_whip[c]) or signf(wv[c]) != signf(_lip_whip[c]):
					_lip_whip[c] = wv[c]
				else:
					_lip_whip[c] = move_toward(_lip_whip[c], 0.0, dt * 4.0)
			if _air_preload() and not body_throw and (in_pop or in_tuck) and absf(flip_input) > 0.5:
				if flip_input * _flip_wind < 0.0:
					_flip_wind = 0.0
				_flip_wind = move_toward(_flip_wind, signf(flip_input), dt / SPIN_WIND_TIME)
				_flip_wind_t = 0.0
			else:
				_flip_wind_t += dt
				if _flip_wind_t > 0.2:
					_flip_wind = move_toward(_flip_wind, 0.0, dt * 5.0)
			var ask := _spin_ask() if _air_preload() and not body_throw else 0.0
			if absf(ask) > 0.35 and (in_pop or in_tuck):
				if ask * _spin_wind < 0.0:
					_spin_wind = 0.0
				_spin_wind = move_toward(_spin_wind, ask, dt / SPIN_WIND_TIME)
				_spin_wind_t = 0.0
			else:
				# stays wound for a moment: pop is let go just before the wheels leave
				_spin_wind_t += dt
				if _spin_wind_t > 0.2:
					_spin_wind = move_toward(_spin_wind, 0.0, dt * 5.0)
		elif not _was_airborne:
			# Scrub a rising lip by soaking up part of the vertical takeoff
			# while laying the bike over. Leave drops and pop tricks alone.
			if mx_air_control and not moto.is_empty() and in_tuck and not in_pop and not grinding:
				var scrub := scrub_lip(lv.y, fwd_speed, in_whip)
				if scrub > 0.0:
					st.apply_central_impulse(Vector3.DOWN * mass * scrub)
					st.apply_torque_impulse(fwd * signf(in_whip) * scrub * 9.0 * h_heft)
			flip_count = 0
			_flip_clear()
			if not _manual_skip and _air_preload() and absf(_flip_wind) > 0.6 and flip_input * _flip_wind > 0.2 and lv.y > FLIP_LIP:
				# still held as the wheels leave a lip: the flip is set (if there's air for it)
				var need := TAU * 0.9 / (AIR_FLIP_RATE * h_air[0] * FLIP_LOADED)
				if landing_assist < 0.25 or _time_to_ground(get_world_3d().direct_space_state, lv) > need:
					_flip_set(signf(_flip_wind), FLIP_LOADED, lv)
					st.apply_torque_impulse(st.inverse_inertia_tensor.inverse() * (right * _flip_wind * FLIP_KICK))
			_flip_wind = 0.0
			_air_lip = _lip_whip if _air_preload() else Vector2.ZERO
			var ask := _spin_ask()
			# (only if the spin is still held: let go before the lip and nothing is thrown)
			_air_wind = _spin_wind if _air_preload() and ask * _spin_wind > 0.0 else 0.0
			_spin_wind = 0.0
			_spin_wind_t = 1.0
			if absf(ask) > 0.35:
				_air_lip.y = 0.0          # the rear whip is asking for the spin here, not a whip
			if absf(_air_wind) > 0.05:
				# unwinds: the shoulders throw the bike round
				st.apply_torque_impulse(st.inverse_inertia_tensor.inverse() * (up * _air_wind * SPIN_KICK * h_air[1]))
			if preload_tricks and _air_lip.length() > 0.1:
				# thrown into the whip off the lip: the same way the air controls lay it over
				var roll_dir := _air_lip.x + _air_lip.y * (55.0 / 68.0)
				var yaw_dir := -_air_lip.x + _air_lip.y * 1.2
				st.apply_torque_impulse((fwd * clampf(roll_dir, -1.0, 1.0) * 9.0 + up * clampf(yaw_dir, -1.0, 1.0) * 5.0) * whip_strength * h_heft)
			if preload_tricks:
				# body english at takeoff: lean back lifts the nose, forward keeps it down
				st.apply_torque_impulse(right * _throw_pitch() * 7.0 * h_heft)
			_thr_open = body_throw
			_thr_spin = 0.0
		if _thr_open:
			_throw_off(st, right, up, lv)
		_was_airborne = airborne
		if not airborne:
			_td_air = false
			_deep = false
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
			var tq_cap := lerpf(760.0, LEAN_TORQUE, nimble) + 2200.0 * pick
			var tq := clampf((lerpf(1500.0, LEAN_STIFF, nimble) + 4000.0 * pick) * (lean_target - lean)
					- (lerpf(380.0, 450.0, nimble) + 450.0 * pick) * (lean_rate - _lean_vel * LEAN_FOLLOW * nimble),
					-tq_cap, tq_cap) * g
			# hard guard: never lay it down far enough for the rider to touch (torso ~75 deg)
			# (relative to the ground: on a berm wall the bike can lie much further over)
			var rel_lean := atan2(-right.dot(lean_normal), up.dot(lean_normal)) if n_ground > 0 else lean
			# (a shlarp lays it further: the torso only meets flat ground at ~82 deg)
			# (in a shlarp laid past ~55 deg one tyre's probe misses the ground now and then: keep
			# guarding on one wheel, or it drops the moment that happens - shlarp_flat)
			var guard_on := 1.0 if riding > 0.0 or (slide > 0.05 and n_ground > 0 and absf(fwd.dot(avg_normal)) < 0.45) else 0.0
			var guard := smoothstep(deg_to_rad(lerpf(50.0, 62.0, slide)), deg_to_rad(lerpf(58.0, 68.0, slide)),
					absf(rel_lean)) * guard_on
			tq -= signf(rel_lean) * guard * (2600.0 + 500.0 * maxf(lean_rate * signf(lean), 0.0))
			if _land_soak > 0.0 and ctrl:
				# just down from a whip still laid over: the bike is stood up under the rider at a
				# rider's pace. (Stood up at the guard's full force, the one-body bike + rider
				# pivoted on its tyres and threw itself ~0.5 m back into the air.)
				var standing := -lean_rate * signf(lean)
				if standing > LAND_STANDUP_RATE:
					tq += signf(lean) * clampf((standing - LAND_STANDUP_RATE) * 900.0, 0.0, 3200.0)
			tq *= h_heft
			st.apply_torque(fwd * tq)
			var flicking := nimble > 0.0 and slide < 0.05 and ctrl
			if flicking:
				# the arc the mass swings over needs pulling down by rate^2 * height: the legs do it
				var arc := FLICK_SOAK * lean_rate * lean_rate * cos(lean) * FLICK_COM_H
				var soak_f := -avg_normal * mass * clampf(arc, 0.0, FLICK_SOAK_MAX)
				st.apply_central_force(soak_f)
				_flick_work += FLICK_WORK_SHARE * (tq * lean_rate + soak_f.dot(lv)) * dt \
					* smoothstep(FLICK_RATE, FLICK_RATE * 2.5, absf(lean_rate))
			# turn-in assist: on both wheels, steering, not sliding
			if not legacy_turning and TURN_ASSIST > 0.0 and riding > 0.0 and slide < 0.05 and spd > 2.0:
				# (reference clips: the bike leans first, then turns) the turn the lean it has holds,
				# a little ahead toward the asked-for one
				var want_yaw := -9.81 * turn_gain * tan(lerpf(lean, lean_target, TURN_ASSIST_LEAD)) / maxf(spd, 3.0)
				if fwd_speed < 0.0:
					want_yaw = -want_yaw          # (backwards round the same circle)
				var have_yaw := av.dot(avg_normal)
				var t_turn := clampf((want_yaw - have_yaw) * TURN_ASSIST_GAIN, -TURN_ASSIST_MAX, TURN_ASSIST_MAX)
				st.apply_torque(avg_normal * h_heft * t_turn * TURN_ASSIST * absf(steer_cmd) * f_spd * (1.0 - smoothstep(0.0, 0.3, _slide_ride)))
			if _slide_ride > 0.0 and riding > 0.0 and absf(yaw_off) < 1.6:
				# the rider holds the slide where the gas asks for it: bars, hips and boot
				var far := -signf(lean) * _slide_out
				var going := (yaw_off - _slide_was) / dt
				var t_slide := clampf(((far - yaw_off) * POWER_SLIDE_RATE - going) * POWER_SLIDE_GAIN, -POWER_SLIDE_MAX, POWER_SLIDE_MAX)
				st.apply_torque(avg_normal * t_slide * smoothstep(0.0, 0.3, _slide_ride))
			_slide_was = yaw_off
			_flick_work = maxf(_flick_work, 0.0)
			if flicking and _flick_work > 0.0 and spd > 1.0:
				var along := lv.slide(avg_normal)
				var drag := minf(_flick_work * FLICK_BLEED / maxf(along.length(), 1.0), 400.0 * h_heft)
				st.apply_central_force(-along.normalized() * drag)
				_flick_work -= drag * along.length() * dt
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
			# (a floor under the front, not a wall: a tyre touching a ledge's face during a hop gives
			# a sideways ground normal and a pitch of ~-90 deg against it, which is no nose manual)
			var floorish := avg_normal.y > 0.6
			var on_nose: bool = pitch_g < deg_to_rad(-4.0) and grounded[1] and not grounded[0] and floorish
			if n_ground == 2 and not on_back and not on_nose and GROUND_PITCH_SOAK > 0.0 and absf(in_pitch) < 0.05 \
					and slide < 0.05 and absf(lean) < deg_to_rad(35.0):
				# both wheels down: the rider's arms and legs soak the bike's nose bobbing a little,
				# so it rounds off small bumps instead of following each one (world pitch rate: a
				# leaned turn's yaw shows up on the bike's own pitch axis and must not be damped)
				var flat_axis := fwd.cross(Vector3.UP)
				if flat_axis.length_squared() > 0.04:
					flat_axis = flat_axis.normalized()
					st.apply_torque(flat_axis * h_heft * -GROUND_PITCH_SOAK * av.dot(flat_axis))
			if pitch_g > deg_to_rad(4.0) or on_nose:
				# the rider's own hips / arms soak up pitch motion while on one wheel
				st.apply_torque(right * h_heft * -MANUAL_DAMP * pitch_rate)
			if on_back or on_nose:
				# the wheel ray runs along the bike's down axis, so on one wheel it meets the ground
				# R·sin(pitch) off the real contact patch: put back the moment that loses, or the
				# balance point never arrives (same sign both ways)
				# (not on a motorbike: _motor_drive holds its front up from where the tyre touches)
				if moto.is_empty() or on_nose:
					st.apply_torque(right * mass * 9.81 * wheel_r * sin(pitch_g))
			_nose_manual = on_nose
			if not moto.is_empty():
				# landed on the rear wheel with the gas on: the rider carries the front for a moment
				# (lean forward, or shut the throttle, sets it down)
				if grounded[1]:
					_mx_front = 0.0
				_mx_front = maxf(_mx_front - dt * (1.0 if in_throttle > 0.3 and in_pitch > -0.1 and in_brake < 0.1 else 8.0), 0.0)
				if _mx_front > 0.0 and grounded[0] and floorish:
					var fade := smoothstep(0.0, 0.45, _mx_front)
					var carry := clampf((deg_to_rad(MX_FRONT_UP) * fade - pitch_g) * 2600.0 - pitch_rate * 330.0, -120.0, MX_FRONT_TQ)
					st.apply_torque(right * carry * h_heft * fade)
			if n_ground > 0:
				_wheelie_t = _wheelie_t + dt if on_back else 0.0
			if in_pitch > -0.05:
				_lean_wait = false
			elif on_back and in_wheelie():
				_lean_wait = true
			var lean_in := lean_input()
			# lean pumping: how long this lean has been held, and what that lets lift a wheel
			if absf(lean_in) > 0.05 and signf(lean_in) == signf(_lean_hold):
				_lean_hold += dt * signf(lean_in)
			else:
				_lean_hold = signf(lean_in) * dt if absf(lean_in) > 0.05 else 0.0
			var lift_k := 1.0
			if lean_pump and n_ground == 2:
				lift_k = smoothstep(PUMP_LIFT_DELAY * 0.7, PUMP_LIFT_DELAY * 1.4, absf(_lean_hold))
			if lean_pump:
				_lean_pump(st, dt, fwd, lean_in)
			if on_nose:
				# on the front wheel alone the mass trails the only contact (a trolley pushed backwards):
				# the rider steers the bars to keep it pointing where it's going
				var hvn := Vector3(lv.x, 0.0, lv.z)
				var fwf := Vector3(fwd.x, 0.0, fwd.z)
				if hvn.length() > 1.0 and fwf.length_squared() > 0.1:
					st.apply_torque((fwf.normalized().cross(hvn.normalized()) * NOSE_ALIGN - Vector3.UP * av.y * NOSE_YAW_DAMP) * h_heft)
			# (the front ray runs along the bike's down axis: well past vertical-ish it loses the
			# ground, so don't ask for contact, just that the rear's up and it was down a moment ago)
			if floorish and not grounded[0] and since_ground < 0.25 and -pitch_g > nose_balance + deg_to_rad(NOSE_OVER):
				_do_crash.call_deferred("Over the bars")
			if on_back and in_pitch < -0.05 and in_wheelie():
				# lean forward in a wheelie lets the front down gently, it doesn't throw you at the bars
				var ease := clampf(MANUAL_RATE_GAIN * (in_pitch * WHEELIE_EASE - pitch_rate), -WHEELIE_SAVE_TQ, MANUAL_SAVE_TQ)
				st.apply_torque(right * ease)
			elif in_pitch > 0.05:
				var near := smoothstep(0.0, balance, pitch_g)
				var want_rate := in_pitch * lerpf(MANUAL_LIFT_RATE, MANUAL_TOP_RATE, near)
				# what lifts it: a pedal stroke (a wheelie), or speed to pull it up on (a manual).
				# Pedalled, each downstroke kicks the front up, so it bobs with the cadence
				var drive := maxf(in_throttle, smoothstep(1.0, 4.5, absf(fwd_speed)))
				var stroke := 1.0
				if in_throttle > 0.05 and grounded[0] and moto.is_empty():
					stroke = lerpf(1.0, 0.55 + 0.9 * pow(cos(_crank), 2.0), WHEELIE_STROKE)
				var tp := clampf(MANUAL_RATE_GAIN * (want_rate - pitch_rate), -MANUAL_SAVE_TQ, 950.0 * drive * stroke)
				st.apply_torque(right * tp * ((lift_k * (_dr_arrive if _bdrive else 1.0)) if tp > 0.0 else 1.0))
			if on_back and in_brake > 0.05 and absf(fwd_speed) > 0.5:
				# rear brake in a wheelie: the wheel's held back under the rider, the front comes down
				# (how a real loop-out is saved)
				st.apply_torque(-right * h_heft * in_brake * WHEELIE_BRAKE_TQ)
			if on_back and in_throttle > 0.05 and _wheelie_t > 0.1 and moto.is_empty():
				# each pedal stroke rocks the bike a little to that side; the rider's knees catch it
				st.apply_torque(fwd * sin(_crank) * WHEELIE_ROCK * in_throttle)
			elif lean_in < -0.05 and grounded[1] and _climb_on:
				pass                              # (up a climb the weight goes forwards, the back wheel stays down)
			elif lean_in < -0.05 and grounded[1] and fwd_speed > 0.5:
				# nose manual: the mirror of the manual, about the front axle. Weight forward lifts
				# the rear at a rate, quick at first and slow near the balance point so it can be
				# feathered there; hold on past it and you go over the bars. Ease off to set it down.
				var nd := -pitch_g
				var near_n := smoothstep(0.0, nose_balance, nd)
				var want_n := in_pitch * lerpf(NOSE_LIFT_RATE, NOSE_TOP_RATE, near_n)    # (negative: nose down)
				var tn := clampf(MANUAL_RATE_GAIN * (want_n - pitch_rate), -NOSE_TQ, NOSE_SAVE_TQ)
				st.apply_torque(right * tn * ((lift_k * (_dr_arrive if _bdrive else 1.0)) if tn < 0.0 else 1.0))
			elif lean_in < -0.05:
				st.apply_torque(right * lean_in * 380.0)
			# pop load_t: rider drives the bike into the ground (tuck too)
			if in_pop or (in_tuck and not _bdrive):
				# (body drive: tuck is the body's own push and the pop's crouch loads the bike itself,
				# see _drive_step)
				load_t = minf(load_t + dt, 0.4)
				if not _bdrive:
					st.apply_central_force(-avg_normal * 650.0)
				if (preload_tricks or in_tuck) and n_ground > 0 and fwd_speed > 1.0:
					# pumping: pressing into a down-slope drives the bike forward (into a rise
					# costs a little). Tuck pumps for everyone (user, from the clips: a jump line
					# ridden without pedalling); letting go of tuck doesn't pop.
					# (how steeply the ground falls the way the bike points: the bike pitches with
					# the ground, so the normal against its own nose always read ~0)
					if in_tuck and lean_pump:
						pass                  # (pumping comes from leaning instead)
					elif in_tuck:
						var slope := clampf(-fwd.y, -0.5, 0.5)
						st.apply_central_force(fwd * PUMP_FORCE * slope * (1.0 if slope > 0.0 else 0.35))
					else:
						# (Preload tricks' pop-pump as it was: the lips and flips are tuned to it)
						var slope_n := clampf(avg_normal.dot(fwd), -0.5, 0.5)
						st.apply_central_force(fwd * 650.0 * slope_n * (1.3 if slope_n > 0.0 else 0.45))
		elif not grinding:
			if combined_input():
				_combined_control(st, right, av)
			else:
				if _combined_air:
					_combined_air = false
					spinning = false
					_spin_shape = 0.0
					_flip_clear()
				_flip_step(dt, fwd, right, lv, av)
				_air_control(st, fwd, right, up, lv, av)
			_trick_reaction(st)
		# pop on release
		if _pop_was and not in_pop:
			if since_ground < 0.15 and load_t > 0.04 and not in_tuck:
				var k := (clampf(load_t / 0.15, 0.6, 1.0) if even_pops else clampf(load_t / 0.3, 0.4, 1.0)) * pop_strength * h_pop * lerpf(1.0, SIT_POP, sit) * (damage.arms if damage else 1.0)
				if preload_tricks:
					# compressed into the lip: the suspension gives it back
					k *= 1.0 + 0.3 * smoothstep(0.04, 0.14, _susp_peak)
				var pdir := (avg_normal + Vector3.UP).normalized()
				# Weight shift: weight forward pops the rear up (nose stays down), back lifts the nose
				var fw := smoothstep(0.3, 0.9, weight) if weight_shift else 0.0
				var bw := smoothstep(0.3, 0.9, -weight) if weight_shift else 0.0
				if _bdrive:
					# the legs and arms straighten hard against the ground: the body goes up first
					# and pulls the bike after it (_drive_step); as high as the old pop
					_dr_pop_v += 4.6 * k * lerpf(1.0, 0.4, fw) * mass / DRIVE_CORE_MASS
				else:
					st.apply_central_impulse(pdir * mass * 4.6 * k * lerpf(1.0, 0.4, fw))
				st.apply_torque_impulse(right * (12.0 + 6.0 * bw - 36.0 * fw) * k * h_heft)
			if grinding:
				# off a slide you hop out the side the front wheel points to (the bike crosses the
				# rail at an angle): straight up along the rail just lands back on it
				var out := fwd - _g_axis * fwd.dot(_g_axis)
				out.y = 0.0
				if out.length() > 0.1:
					st.apply_central_impulse(out.normalized() * mass * GRIND_HOP_OUT)
				_grind_end(0.35, "popped")
			load_t = 0.0
		if not in_pop and not in_tuck:
			load_t = 0.0
		_pop_was = in_pop
		# lying on the ground for a while counts as a crash too
		if up.y < 0.25 and speed < 2.5 and n_ground == 0:
			_upside_t += dt
			if _upside_t > 1.2:
				_do_crash.call_deferred("Hit the ground")
		else:
			_upside_t = 0.0


# ---------------------------------------------------------------- rail slides

## The bike's underside between the tyres: [origin (world), forward (world), z from, z to (local)]
func _grind_line(xf: Transform3D) -> Array:
	var bb: Vector3 = rig.get("bb", Vector3(0, -0.05, 0.15))
	var cy := bb.y - GRIND_DROP
	return [xf * Vector3(0, cy, 0), -xf.basis.z, hub_front.z + wheel_r - 0.01, hub_rear.z - wheel_r + 0.01]


## Closest points of the bike's underside line and the rail line: (u along forward, t along rail)
func _line_closest(o: Vector3, f: Vector3, p: Vector3, a: Vector3) -> Vector2:
	var w := o - p
	var b := f.dot(a)
	var d := f.dot(w)
	var e := a.dot(w)
	var den := 1.0 - b * b
	if den < 0.03:            # (within ~10 deg of parallel: the tyres ride it, not the frame)
		return Vector2(INF, INF)
	return Vector2((b * e - d) / den, (e - b * d) / den)


## A cross-section of the world under c across direction a: the top of a rail or a ledge's edge.
## {} when it's a wide surface, nothing, or not clear.
func _rail_cross(space: PhysicsDirectSpaceState3D, c: Vector3, a: Vector3) -> Dictionary:
	var sx := a.cross(Vector3.UP)
	if sx.length_squared() < 0.05:
		return {}
	sx = sx.normalized()
	const N := 9
	const HALF := 0.14
	var hs: Array[float] = []
	var best := -INF
	for i in N:
		var q := c + sx * (-HALF + 2.0 * HALF * i / (N - 1))
		_g_ray.from = q + Vector3.UP * 0.3
		_g_ray.to = q - Vector3.UP * 0.4
		var h := space.intersect_ray(_g_ray)
		var y: float = h.position.y if not h.is_empty() else -INF
		hs.append(y)
		best = maxf(best, y)
	if best == -INF:
		return {}
	var lo := N
	var hi := -1
	for i in N:
		if hs[i] > best - 0.02:
			lo = mini(lo, i)
			hi = maxi(hi, i)
	# a round rail's shoulders: samples beside the top that fall away from it are the rail too
	while lo > 0 and hs[lo - 1] > best - 0.05 and hs[lo - 1] <= hs[lo] + 0.001:
		lo -= 1
	while hi < N - 1 and hs[hi + 1] > best - 0.05 and hs[hi + 1] <= hs[hi] + 0.001:
		hi += 1
	for i in N:
		if (i < lo or i > hi) and hs[i] > best - 0.1:
			return {}              # something else close by: not a clean rail / edge
	var step := 2.0 * HALF / (N - 1)
	var o := 0.0
	var edge := false
	if lo == 0 and hi == N - 1:
		return {}                  # wide: ground, a box top
	elif lo > 0 and hi < N - 1:
		if (hi - lo) * step > 0.12:
			return {}
		o = -HALF + (lo + hi) * 0.5 * step
	else:
		edge = true                # one side drops away: a ledge's edge (coping)
		o = (-HALF + (hi + 0.4) * step) if lo == 0 else (-HALF + (lo - 0.4) * step)
	var top := c + sx * o
	top.y = best
	return {"top": top, "edge": edge}


func _grind_find(st: PhysicsDirectBodyState3D, space: PhysicsDirectSpaceState3D, xf: Transform3D) -> void:
	if st.linear_velocity.length() < GRIND_MIN_SPEED:
		return
	var gl := _grind_line(xf)
	var o: Vector3 = gl[0]
	var f: Vector3 = gl[1]
	var z0: float = gl[2]
	var z1: float = gl[3]
	# anything just under the slide zone?
	_g_box.size = Vector3(0.07, 0.12, z1 - z0)
	_g_query.shape = _g_box
	_g_query.collision_mask = 1
	_g_query.transform = Transform3D(xf.basis, xf * Vector3(0, (o - xf.origin).dot(xf.basis.y) - 0.03, (z0 + z1) * 0.5))
	var ri := space.get_rest_info(_g_query)
	if ri.is_empty():
		return
	# built things only: not the dirt (heightmap) or rocks
	var shp := PhysicsServer3D.body_get_shape(ri["rid"], int(ri["shape"]))
	if shp.is_valid() and PhysicsServer3D.shape_get_type(shp) == PhysicsServer3D.SHAPE_HEIGHTMAP:
		return
	var col := instance_from_id(int(ri["collider_id"]))
	if col is Node and str((col as Node).get_meta("surface", "")) == "rock":
		return
	var hp: Vector3 = ri["point"]
	# which way it runs: a ring of rays round the touch point
	var on: Array[bool] = []
	for k in 8:
		var d := Vector3(cos(k * PI / 4.0), 0.0, sin(k * PI / 4.0))
		_g_ray.from = hp + d * 0.16 + Vector3.UP * 0.25
		_g_ray.to = hp + d * 0.16 - Vector3.UP * 0.3
		var h := space.intersect_ray(_g_ray)
		on.append(not h.is_empty() and absf(h.position.y - hp.y) < 0.12)     # (a 37 deg handrail drops 0.12 over 0.16)
	var n_on := on.count(true)
	if n_on == 8 or n_on == 0:
		return
	var a := Vector3.ZERO
	for k in 4:
		if on[k] and on[k + 4] and not on[(k + 2) % 8] and not on[(k + 6) % 8]:
			a = Vector3(cos(k * PI / 4.0), 0.0, sin(k * PI / 4.0))
	if a == Vector3.ZERO:
		var m := Vector3.ZERO
		for k in 8:
			if on[k]:
				m += Vector3(cos(k * PI / 4.0), 0.0, sin(k * PI / 4.0))
		if m.length() < 0.5:
			return
		a = Vector3.UP.cross(m).normalized()
	# refine: the top a little either side gives the line (and its slope)
	var c0 := _rail_cross(space, hp - a * 0.2, a)
	var c1 := _rail_cross(space, hp + a * 0.2, a)
	if c0.is_empty() or c1.is_empty():
		return
	var t0: Vector3 = c0["top"]
	var t1: Vector3 = c1["top"]
	if t0.distance_to(t1) < 0.2:
		return
	a = (t1 - t0).normalized()
	if a.dot(st.linear_velocity) < 0.0:
		a = -a
	var cl := _line_closest(o, f, t0, a)
	if cl.x == INF:
		return
	var zc := -cl.x
	if zc < z0 or zc > z1 or absf(f.dot(a)) > 0.96:      # (within 16 deg of parallel: the tyres take it)
		return
	var cw := o + f * cl.x
	var q := t0 + a * cl.y
	var n := (Vector3.UP - a * a.y).normalized()
	var gap := (cw - q).dot(n)
	var lat := (cw - q).dot(a.cross(n).normalized())
	var r := cw - (xf.origin + st.center_of_mass)
	var vn := (st.linear_velocity + st.angular_velocity.cross(r)).dot(n)
	if gap < 0.15 and gap > -0.1 and absf(lat) < 0.1:
		# the chainring is about to land on it: a tyre hanging below the rail stops counting
		_g_near = 0.15
		_g_near_y = q.y
	if gap > 0.06 or gap < -0.1 or absf(lat) > 0.08 or vn > 0.4 or xf.basis.y.dot(n) < 0.75:
		return
	if absf(st.linear_velocity.dot(a)) < GRIND_MIN_SPEED:
		return
	grinding = true
	grind_time = 0.0
	grind_dist = 0.0
	grind_edge = bool(c0["edge"]) and bool(c1["edge"])
	_g_top = q
	_g_axis = a
	_g_z = zc
	_g_lift = 0.0
	_g_phi = Vector2.ZERO


func _grind_end(cooldown: float, why := "") -> void:
	grind_end_why = why
	grinding = false
	_g_off = cooldown


func _grind_step(st: PhysicsDirectBodyState3D, space: PhysicsDirectSpaceState3D, xf: Transform3D, dt: float) -> void:
	var gl := _grind_line(xf)
	var o: Vector3 = gl[0]
	var f: Vector3 = gl[1]
	var a := _g_axis
	# the rail sits in a notch (chainring / crank / frame): the contact stays on the bike where it landed
	var cw := o + f * -_g_z
	# follow the rail: the cross-section under the contact, and a look ahead for bends / kinks
	var cs := _rail_cross(space, _g_top + a * (cw - _g_top).dot(a), a)
	if cs.is_empty():
		_grind_end(0.3, "off the end")
		return
	var q: Vector3 = cs["top"]
	var ahead := _rail_cross(space, q + a * 0.25, a)
	if not ahead.is_empty():
		var a2: Vector3 = ((ahead["top"] as Vector3) - q)
		if a2.length() > 0.15:
			a = a.lerp(a2.normalized(), 0.35).normalized()
	_g_axis = a
	_g_top = q
	q += a * (cw - q).dot(a)
	var n := (Vector3.UP - a * a.y).normalized()
	var s := a.cross(n).normalized()
	var com := xf.origin + st.center_of_mass
	var r := cw - com
	var gap := (cw - q).dot(n)
	if gap > 0.03:
		_g_lift += dt
		if _g_lift > 0.12 or gap > 0.15:
			_grind_end(0.25, "lost")
		return
	_g_lift = 0.0
	var im := st.inverse_mass
	var ii := st.inverse_inertia_tensor
	var vc := st.linear_velocity + st.angular_velocity.cross(r)
	# normal: the rail holds the bike up (velocity-level, with a little push back out of overlap)
	var vn := vc.dot(n)
	# (the rider's legs soak up the landing on the rail: at most GRIND_LAND_G of load)
	var mg_dt := mass * 9.81 * dt
	var jn := clampf(_eff_mass(im, ii, r, n) * (-vn + clampf(-gap * 0.25 / dt, 0.0, 0.5)), 0.0, mg_dt * GRIND_LAND_G)
	# friction: what the bike's own contact carries, the legs' give takes the landing spike off it
	var jf := minf(jn, mg_dt * 1.5)
	# along: sliding friction
	var va := vc.dot(a)
	var ja := clampf(-va * _eff_mass(im, ii, r, a), -GRIND_MU * jf, GRIND_MU * jf)
	# across: the cradle (teeth / frame) holds the rail under the contact
	var lat := (cw - q).dot(s)
	var vs := vc.dot(s)
	var js := clampf(_eff_mass(im, ii, r, s) * (-vs - lat * 0.2 / dt), -GRIND_BITE * jf, GRIND_BITE * jf)
	st.apply_impulse(n * jn + a * ja + s * js, cw - xf.origin)      # (Godot: offset from the body origin)
	if absf(lat) > 0.1:
		_grind_end(0.3, "slipped off the side")
		return
	# The bike pivots on the contact: the rider keeps the mass over it with the hips, both ways.
	# Along the rail the friction drags the contact back, so the rider sits back against it
	# (mu x height behind the contact balances it). Steer / lean shift where they hold it.
	var rel := com - q
	var h := maxf(rel.dot(n), 0.1)
	var right := xf.basis.x
	var tgt := right * clampf(in_steer, -1.0, 1.0) * GRIND_LEAN - f * clampf(in_pitch, -1.0, 1.0) * GRIND_LEAN
	var phi := Vector2(atan2(rel.dot(a) - tgt.dot(a), h),
			atan2(rel.dot(s) - tgt.dot(s), h))          # (off along the rail, off across it)
	if absf(phi.y) > deg_to_rad(GRIND_LOST):
		_grind_end(0.5, "fell off the side")       # (can't be held: slips off, lands beside the rail)
		return
	var phi_rate := (phi - _g_phi) / dt if grind_time > 0.0 else Vector2.ZERO
	_g_phi = phi
	var tq := Vector2(GRIND_BAL_K * phi.x + GRIND_BAL_D * phi_rate.x, -(GRIND_BAL_K * phi.y + GRIND_BAL_D * phi_rate.y))
	tq = tq.clamp(-Vector2.ONE * GRIND_BAL_TQ, Vector2.ONE * GRIND_BAL_TQ)
	# the rail's drag on the contact tips the bike forward: the rider's hips go back to match
	# (their own mass moved back over the bike, up to GRIND_HIP), so the bike itself stays level
	var hip := clampf(-ja / dt * h, -mass * 9.81 * GRIND_HIP, mass * 9.81 * GRIND_HIP)
	st.apply_torque((s * (tq.x + hip) + a * tq.y) * h_heft)
	# yaw held steady
	st.apply_torque(-n * st.angular_velocity.dot(n) * 90.0 * h_heft)
	if in_pop:
		load_t = minf(load_t + dt, 0.4)
	grind_time += dt
	grind_dist += absf(va) * dt
	grind_angle = rad_to_deg(acos(clampf(absf(f.dot(a)), 0.0, 1.0)))
	grind_slope = rad_to_deg(asin(clampf(-a.y, -1.0, 1.0)))
	if absf(va) < GRIND_MIN_SPEED * 0.5 and grind_time > 0.2:
		_grind_end(0.4, "stalled")


# Sample before the wheel queries advance since_ground. This keeps the
# last grounded roll through the 80 ms contact grace period.
func _track_air_lean() -> void:
	if not air_lean or is_crashed or grinding or not moto.is_empty() or _on_wall > 0.0 \
			or in_pop or _pop_was or in_tuck or _jump_recent > 0.0 or load_t > 0.0 \
			or spinning or trick != 0 or flipping != 0.0 or in_wheelie() or _manual_skip \
			or maxf(absf(in_whip), absf(in_rear_whip)) > 0.1 or absf(in_pitch) > 0.15 \
			or since_ground >= 0.8 or in_steer * _lip_steer < -0.08 \
			or (since_ground > 0.0 and absf(in_steer) < 0.2):
		_lip_lean = 0.0
		_lip_steer = 0.0
		_bank_blend = 0.0
	elif since_ground == 0.0:
		_lip_lean = 0.0
		_bank_blend = 0.0
		_lip_steer = in_steer
		if fwd_speed > 3.0 and absf(lean) > deg_to_rad(5.0) and absf(lean) < deg_to_rad(70.0) \
				and absf(in_steer) >= 0.22 and lean * in_steer > 0.0:
			_lip_lean = lean
			_lip_lead = _rider_body.turn_lead


func _air_lean_weight() -> float:
	if not air_lean or _lip_lean == 0.0 or since_ground <= 0.0 or is_crashed:
		return 0.0
	var held := smoothstep(0.0, 0.2, in_steer * signf(_lip_steer))
	return 1.0 - smoothstep(0.11 + 0.29 * held, 0.32 + 0.48 * held, since_ground)


func _carried_turn() -> bool:
	if not air_lean:
		return false
	if _air_lean_weight() > 0.0 and in_steer * _lip_steer > 0.0:
		return true
	var held := absf(_carve_hold) >= 0.14
	return held and not spinning and _jump_recent <= 0.0 \
			and not (body_throw or classic_air or preload_tricks) and moto.is_empty()


## One-stick air controls: 0..1, how much a 360 is being asked for. It takes the stick nearly all the
## way over (user: spun round too easily: half way did it, so a turn carried off a lip was a 360);
## less only points the bike a little. Once it's going, half way keeps it going. Keys are always all
## the way. Body throws ask for it with the flick, and Classic air stays as it was.
func _steer_spin_mix() -> float:
	if _carried_turn():
		return 0.0
	if stick_spin != 0:
		return 1.0 if stick_spin > 0 else 0.0
	if spinning or body_throw or classic_air:
		return smoothstep(0.2, 0.45, absf(in_steer))
	return smoothstep(0.75, 0.98, absf(in_steer))


## Front / rear air controls: 0..1, how much a 360 is being asked for.
func _beta_spin_mix() -> float:
	if _carried_turn() and absf(in_rear_whip) < 0.1:
		return 0.0
	var mix := smoothstep(0.65, 0.98, -in_steer * in_rear_whip)
	if steer_spins and absf(in_rear_whip) < 0.1 and stick_spin != 0:
		mix = 1.0 if stick_spin > 0 else 0.0
	elif steer_spins and absf(in_rear_whip) < 0.1:
		mix = smoothstep(0.75, 0.98, absf(in_steer)) * (1.0 - smoothstep(0.1, 0.35, absf(in_whip)))
	return mix


func air_pitch_input() -> float:
	if flipping != 0.0:
		return flipping                 # set: the rider stays in it
	if _flip_wait:
		return 0.0
	var ask := _air_pitch_raw()
	# a hop off the back wheel in a wheelie is still the wheelie: no throwing yourself forward
	return maxf(ask, 0.0) if in_wheelie() else ask


func _air_pitch_raw() -> float:
	if _manual_skip:
		return 0.0
	if split_pitch:
		return in_flip
	if beta_whip:
		return clampf(in_brake - in_throttle + lean_input() * 0.55, -1.0, 1.0)
	return lean_input()


## The lean control, without a lean forward still held from a wheelie or a flip.
func lean_input() -> float:
	return maxf(in_pitch, 0.0) if _lean_wait else in_pitch


func in_wheelie() -> bool:
	return _wheelie_t >= WHEELIE_SET and since_ground < WHEELIE_HOP


## Is there a lip (or an edge) within THROW_SEE seconds? Feels along the ground ahead for where it
## falls away from the way the bike is going.
func _lip_ahead(space: PhysicsDirectSpaceState3D, lv: Vector3) -> bool:
	var flat := Vector3(lv.x, 0.0, lv.z)
	if flat.length() < 4.0:
		return false
	var last := INF
	var slope := lv.y / flat.length()
	var at := 0.0
	_reach_ray.exclude = [get_rid()]
	for i in THROW_SEE_STEPS:
		var d := flat * THROW_SEE * float(i + 1) / THROW_SEE_STEPS
		var p := global_position + d
		var base := global_position.y if last == INF else last
		_reach_ray.from = Vector3(p.x, base + 2.5, p.z)
		_reach_ray.to = Vector3(p.x, base - 4.0, p.z)
		var hit := space.intersect_ray(_reach_ray)
		if hit.is_empty():
			return true
		var h: float = hit.position.y
		if last != INF:
			var step := d.length() - at
			if h < last + slope * step - 0.45 and slope > 0.12 or h < last - 0.8 - maxf(-slope, 0.0) * step:
				return true
			slope = (h - last) / step
		last = h
		at = d.length()
	return false


func _throw_pitch() -> float:
	return in_flip if split_pitch else clampf(in_pitch - in_weight, -1.0, 1.0)

## Body throws: follow the body on each axis and catch a flick from one side to the other.
func _throw_read(dt: float, airborne: bool, lv: Vector3) -> void:
	var now := [_throw_pitch(), in_steer]
	for i in 2:
		var x: float = now[i]
		_thr_age[i] += dt
		if _thr_side[i] != 0.0 and x * _thr_side[i] <= -THROW_OVER:
			if _thr_load[i] >= THROW_LOAD_MIN and _thr_gap[i] <= THROW_SLOW:
				_thr_dir[i] = signf(x)
				_thr_pow[i] = lerpf(THROW_POWER.y, THROW_POWER.x, clampf(inverse_lerp(THROW_FAST, THROW_SLOW, _thr_gap[i]), 0.0, 1.0)) \
					* lerpf(0.85, 1.0, clampf(_thr_load[i] / THROW_LOAD_FULL, 0.0, 1.0))
				_thr_age[i] = 0.0
			_thr_side[i] = signf(x)       # (and that's the start of a load the other way)
			_thr_load[i] = 0.0
			_thr_gap[i] = 0.0
		elif absf(x) >= THROW_LOAD and (_thr_side[i] == 0.0 or x * _thr_side[i] > 0.0):
			_thr_side[i] = signf(x)
			_thr_gap[i] = 0.0
			if not airborne:
				_thr_load[i] += dt        # (there's nothing to push against in the air)
		else:
			_thr_gap[i] += dt
			if _thr_gap[i] > THROW_SLOW:
				_thr_side[i] = 0.0
				_thr_load[i] = 0.0
	var twist := 0.0
	if not airborne and _thr_gap[1] < 0.05:
		twist = _thr_side[1] * clampf(_thr_load[1] / THROW_LOAD_FULL, 0.0, 1.0) * smoothstep(0.4, 1.4, lv.y)
	_thr_twist = move_toward(_thr_twist, twist, dt * 8.0)


## Leaving the lip (and just after): a flick that's still held goes into a flip or a 360.
func _throw_off(st: PhysicsDirectBodyState3D, right: Vector3, up: Vector3, lv: Vector3) -> void:
	if since_ground > 0.08 + THROW_LATE or grinding:
		_thr_open = false
		return
	var body := _throw_pitch()
	if _thr_age[0] < THROW_KEEP and body * _thr_dir[0] > 0.2 and lv.y > FLIP_LIP - 1.0 and flipping == 0.0:
		var power := _thr_pow[0]
		# (landing assist hurries it round when it has to: FLIP_HURRY)
		var need := TAU * 0.9 / (AIR_FLIP_RATE * h_air[0] * power * 1.2)
		if landing_assist < 0.25 or _time_to_ground(st.get_space_state(), lv) > need:
			_thr_open = false
			throw_power = power
			_flip_set(_thr_dir[0], power, lv)
			st.apply_torque_impulse(st.inverse_inertia_tensor.inverse() * (right * _thr_dir[0] * FLIP_KICK * power))
			return
	var ask := _spin_ask()
	if _thr_age[1] < THROW_KEEP and ask * -_thr_dir[1] > 0.35:
		_thr_open = false
		_thr_spin = -_thr_dir[1]
		_thr_spin_pow = _thr_pow[1]
		throw_power = _thr_spin_pow
		_air_wind = _thr_spin
		st.apply_torque_impulse(st.inverse_inertia_tensor.inverse() * (up * _thr_spin * SPIN_KICK * _thr_spin_pow * h_air[1]))


func _throw_clear() -> void:
	for i in 2:
		_thr_side[i] = 0.0
		_thr_load[i] = 0.0
		_thr_gap[i] = 0.0
		_thr_age[i] = 9.0
	_thr_open = false
	_thr_spin = 0.0
	_thr_twist = 0.0


## Flips. One is set once it has turned FLIP_SET with the lean held, or at takeoff when it was wound
## up on the lip (Preload). From there it goes round until the bike is back on its flight path.
func _flip_step(dt: float, fwd: Vector3, right: Vector3, lv: Vector3, av: Vector3) -> void:
	if classic_air:
		return
	if in_pitch > -0.05:
		_lean_wait = false
	var ask := _air_pitch_raw()
	if _flip_wait and absf(ask) < 0.1:
		_flip_wait = false
	_air_turn += av.dot(right) * dt
	if flipping == 0.0:
		if not body_throw and not spinning and not _flip_wait and absf(_air_turn) > deg_to_rad(FLIP_SET) and ask * signf(_air_turn) > 0.5:
			_flip_set(signf(_air_turn), FLIP_COLD if preload_tricks else 1.0, lv)
		else:
			return
	_flip_turn += av.dot(right) * dt * flipping
	_flip_check -= 1
	if _flip_check <= 0:
		_flip_check = 6
		_flip_tg = _time_to_ground(get_world_3d().direct_space_state, lv)
	else:
		_flip_tg -= dt
	# how far round is left: the nose against the flight path, in the plane it's flying in
	var now := atan2(fwd.y, fwd.dot(_flip_head))
	var path := atan2(lv.y, maxf(Vector2(lv.x, lv.z).length(), 1.0)) * 0.7
	var left := fposmod((path - now) * flipping, TAU)
	if _flip_turn < PI and left < PI * 0.5:
		left += TAU                     # only just started: not nearly round
	var full := AIR_FLIP_RATE * h_air[0] * _flip_power
	var held := ask * flipping > 0.2
	var help := landing_assist >= 0.25
	var again := held and _flip_tg > (left + TAU) / full + 0.15
	if _flip_turn > PI and (left < deg_to_rad(14.0) or left > TAU - deg_to_rad(60.0)):
		flip_count += 1
		if again:
			_flip_turn = 0.0
		else:
			flipping = 0.0
			_flip_wait = true
			return
	var rate := full * (clampf(absf(ask), FLIP_OPEN, 1.0) if held else FLIP_OPEN)
	if help and not again:
		rate = clampf(left / maxf(_flip_tg - 0.12, 0.05), rate, full * FLIP_HURRY)
	if not again and _flip_turn > PI:
		rate = minf(rate, 1.2 + left * 3.0)         # eases out onto the landing
	_flip_rate = rate * flipping


func _flip_set(dir: float, power: float, lv: Vector3) -> void:
	flipping = dir
	_flip_turn = maxf(_air_turn * dir, 0.0)
	_flip_power = power
	_flip_check = 0
	_flip_head = Vector3(lv.x, 0.0, lv.z)
	if _flip_head.length() < 1.0:
		_flip_head = Vector3(-global_basis.z.x, 0.0, -global_basis.z.z)
	_flip_head = _flip_head.normalized()


func _flip_clear() -> void:
	flipping = 0.0
	_flip_wait = false
	_flip_turn = 0.0
	_air_turn = 0.0


func _corner_grip() -> float:
	return (1.0 if legacy_turning else CORNER_GRIP) * (1.0 + 0.15 * _hips_out + sit * (SIT_GRIP - SIT_ROUGH * _sit_rough))


## The 360 being asked for, -1..1 (+ = left): steer on its own, or steer and the rear whip on
## opposite sides with the front / rear air controls.
func _spin_ask() -> float:
	var mix := _steer_spin_mix()
	if beta_whip:
		mix = _beta_spin_mix()
	else:
		mix *= 1.0 - _turndown_ask()      # (a turndown)
	return -signf(in_steer) * smoothstep(0.2, 1.0, absf(in_steer)) * mix


## 0..1: how much of a turndown is being asked for: whip and steer the same way, steered hard
## (Steer turndowns setting), or on a controller the whip stick rolled down (hard_turndowns).
func _turndown_ask() -> float:
	if absf(in_whip) <= 0.2:
		return 0.0
	if steer_turndowns and signf(in_steer) == signf(in_whip):
		return smoothstep(0.35, 0.9, absf(in_steer))
	if hard_turndowns:
		return smoothstep(TD_STICK_FROM, TD_STICK_FULL, td_stick)
	return 0.0


## Rolling backwards: see FAKIE_IN. Landed that way it is one at once.
func _fakie_step(dt: float, ctrl: bool) -> void:
	var down := since_ground < 0.08
	var upright := global_basis.y.dot(avg_normal if down else Vector3.UP) > (0.5 if down else -2.0)     # (tipped over backwards isn't riding backwards)
	if not ctrl or grinding or not upright:
		fakie = false
	elif down and fakie:
		fakie = fwd_speed < -FAKIE_OUT
	elif down and not moto.is_empty() and in_throttle > 0.2 and not _was_airborne:
		pass                                      # (on the gas they're driving out of it, not riding it)
	elif down and fwd_speed < -(FAKIE_IN_PEDAL if in_throttle > 0.2 and not _was_airborne else FAKIE_IN):
		fakie = true
		if not look_back:                         # (off a 180 the head's round already)
			fakie_side = signf(in_steer) if absf(in_steer) > 0.3 else -1.0
	fakie_k = move_toward(fakie_k, 1.0 if fakie and down else 0.0, dt * 6.0)


## Leaning forwards up a climb: see CLIMB_FROM. Not on the way up a lip: there it's for the air.
func _climb_step(dt: float, ctrl: bool, space: PhysicsDirectSpaceState3D, lv: Vector3) -> void:
	var fore := clampf(in_weight - in_pitch, 0.0, 1.0) if ctrl and not fakie else 0.0
	var want := 0.0
	if fore > 0.05 and in_throttle > 0.1 and since_ground < 0.1:
		var way := (-global_basis.z).slide(avg_normal)
		if way.length_squared() > 0.01:
			var steep := Vector2(CLIMB_FROM, CLIMB_FULL) if not moto.is_empty() else CLIMB_PEDAL
			want = fore * smoothstep(sin(deg_to_rad(steep.x)), sin(deg_to_rad(steep.y)), way.normalized().y)
		if want > 0.0 and not _climb_on and not _climb_ahead(space, way.normalized(), lv.length()):
			want = 0.0
	if want > 0.2 and not _climb_on:
		_climb_on = true
		_climb_flip = split_pitch and in_flip < -0.2
	_climb = move_toward(_climb, want, dt * (4.0 if want > _climb else 6.0))
	_climb_front = lerpf(_climb_front, contact_load.y / (mass * GRAVITY), 1.0 - exp(-dt / 0.12))
	_climb_out = clampf(_climb_out + dt * 3.0 * clampf((CLIMB_FRONT - _climb_front) / 0.05, -1.0, 1.0), 0.0, 1.0) if _climb_on else 0.0


## Still leaning forwards since the climb when it leaves the ground: that's not asking for a flip (like a lean held
## from a wheelie, _lean_wait). Let go and push again, or use the other stick, and it is.
func _climb_held() -> void:
	if not _climb_on:
		return
	if is_crashed or in_pitch > -0.05 and in_weight < 0.05 and not (_climb_flip and in_flip < -0.05):
		_climb_on = false
	elif since_ground > 0.05:
		in_pitch = maxf(in_pitch, 0.0)
		in_weight = minf(in_weight, 0.0)
		if _climb_flip:
			in_flip = maxf(in_flip, 0.0)


## Does it go on up for the next CLIMB_SEE seconds, most of it as steep as here?
func _climb_ahead(space: PhysicsDirectSpaceState3D, way: Vector3, v: float) -> bool:
	var to := way * clampf(v * CLIMB_SEE, 3.0, 20.0)
	var base: Vector3 = contact_position[0] if grounded[0] else contact_position[1]
	if grounded[1]:                    # (the front's on it first: that's how steep the face is)
		to.y = maxf(to.y, (-global_basis.z).slide(contact_normal[1]).normalized().y * to.length())
	_reach_ray.exclude = [get_rid()]
	_reach_ray.from = base + to + Vector3.UP * (2.5 + to.length() * 0.7)
	_reach_ray.to = base + Vector3(to.x, to.y * 0.6, to.z)
	return not space.intersect_ray(_reach_ray).is_empty()


## 0..1: how much winding up shows and holds the bike straight. With the simple air controls plain
## steering asks for the spin, so only going up a lip (pressing through a corner is just a corner).
func _wind_gate(lv: Vector3) -> float:
	return 1.0 if beta_whip and not steer_spins else smoothstep(0.4, 1.4, lv.y)


## A 360 from the first push to straight again. ask: the spin asked for (-1..1, + = left). Returns
## the turn rate wanted about the bike's up axis. While `spinning` is off the old yaw control runs.
func _spin_plan(st: PhysicsDirectBodyState3D, ask: float, up: Vector3, lv: Vector3, av: Vector3) -> float:
	var settling := _spin_settle
	_spin_settle = false
	if classic_air:
		return 0.0                    # (steering asks for AIR_SPIN_RATE directly)
	var dt := st.step
	if body_throw and ask * _thr_spin <= 0.0:
		ask = 0.0                     # not thrown off the lip (or not that way)
	var opening := 0.0
	if real_spins and spinning and ask * _spin_dir < 0.0:
		# no swapping direction mid-air: pushing the other way opens the body up, which only slows it
		opening = smoothstep(0.2, 1.0, absf(ask))
		ask = _spin_dir * 0.25
	if not spinning or (ask * _spin_dir < -0.35):
		_spin_shape = 0.0
		if absf(ask) < 0.35 or up.y < 0.35:
			spinning = false
			return 0.0
		if real_spins and since_ground > REAL_SPIN_COMMIT and _air_wind * signf(ask) < 0.3:
			spinning = false          # too late to start one: nothing to push off in the air
			return 0.0
		spinning = true
		_spin_done = false
		_spin_coming = false
		_spin_dir = signf(ask)
		_spin_turned = 0.0
		_flight_check = 0
	if up.y < 0.1:
		spinning = false              # upside down: that's a flip now
		_spin_shape = 0.0
		return 0.0
	_spin_turned += av.y * _spin_dir * dt
	_flight_check -= 1
	if _flight_check <= 0:
		_flight_check = 6
		_flight_t = _time_to_ground(st.get_space_state(), lv)
	else:
		_flight_t -= dt
	var held := ask * _spin_dir > 0.2
	if _spin_done:
		# round and straight: keep it there for the landing (the stick may still be held)
		_spin_shape = 0.0
		_spin_left = 0.0
		if not held:
			spinning = false
		return clampf(-_yaw_true * 6.0, -AIR_YAW_RETURN_RATE, AIR_YAW_RETURN_RATE)
	# what's left of this turn, to where the bike points along its flight (not just 360 degrees)
	var turned := maxf(_spin_turned, 0.0)
	var left := TAU * (floorf(turned / TAU) + 1.0) - turned
	if Vector2(lv.x, lv.z).length() > 2.0:
		left += wrapf(fposmod(-_spin_dir * _yaw_true, TAU) - left, -PI, PI)
		if fakie:                     # (half way round is straight)
			left = fposmod(-_spin_dir * _yaw_true, TAU)
	# Preload: thrown off the lip it's at speed from the start; from nothing in the air it's slower
	var wound := clampf(_air_wind * _spin_dir, 0.0, 1.0)
	var power := _thr_spin_pow if body_throw else (lerpf(SPIN_COLD, SPIN_LOADED, wound) if preload_tricks else 1.0)
	var peak := SPIN_PEAK * power
	var most := SPIN_MAX * power
	var rate := lerpf(lerpf(SPIN_THROW * power, peak, wound), peak, smoothstep(0.0, deg_to_rad(100.0), turned)) * h_air[1]
	var in_time := left / most < _flight_t - 0.08
	var carry := deg_to_rad(FAKIE_CARRY if fakie else SPIN_CARRY)
	# landing it backwards: let go of around half way, or held with only the air for that
	var back_in := left - PI
	var past := turned - (PI if fakie else 0.0)
	var let_go := not held and past > deg_to_rad(SPIN_HALF) and past < deg_to_rad(SPIN_CARRY if in_time else 270.0)
	# (made up early in the turn: past that a hurried one often still gets round)
	var short := held and (settling or back_in > deg_to_rad(80.0) and left / (most * 1.2) > _flight_t + 0.15
		or fakie and past > 0.0 and back_in > 0.0 and left / rate > _flight_t - 0.15 and back_in / most < _flight_t - 0.1)     # (a half cab with air left: a full one)
	if air_assist >= 0.25 and (let_go or short):
		_spin_left = absf(back_in)
		_spin_settle = true
		_spin_shape = move_toward(_spin_shape, 0.0, dt * 3.0)
		var quick := maxf(_spin_left * 5.0, minf(_spin_left / maxf(_flight_t - 0.12, 0.05), most * 1.15))
		return clampf(signf(back_in) * quick, -maxf(peak, most * 1.15), maxf(peak, most * 1.15)) * _spin_dir
	if not held and (turned < carry or air_assist < 0.25 or not in_time and not fakie):
		spinning = false              # let go early: swings back (or stops) as it always did
		_spin_shape = 0.0
		return 0.0
	if held:
		rate *= lerpf(0.6, 1.0, smoothstep(0.2, 0.9, absf(ask)))
	# the last turn there's air for: arrive pointing down the trail, not past it
	var last := not held or _flight_t - left / maxf(rate, 0.1) < (PI if fakie else TAU) / peak + 0.15
	if last and air_assist >= 0.25 and (in_time or fakie) and left < TAU:
		var need := left / maxf(_flight_t - 0.25, 0.1)
		# (a thrown one keeps the speed it was flicked at instead of being stretched to fill the air)
		rate = clampf(need, rate * (0.97 if body_throw else 0.8), maxf(rate, most))
		if fakie:                     # (a half cab off a small hop is a quick one)
			rate = clampf(left / maxf(_flight_t - 0.12, 0.05), rate * 0.8, most * 1.2)
		rate = minf(rate, maxf(left * 5.0, 0.5))
		# (just past straight counts too; but a half cab held on goes past it on its way to a full one)
		if left < deg_to_rad(6.0) or left > deg_to_rad(354.0) and turned > (PI * 0.5 if fakie else PI) and (_spin_coming or not fakie):
			_spin_done = true
	_spin_coming = last and left < PI
	_spin_left = left
	_spin_shape = smoothstep(0.0, deg_to_rad(70.0), turned) * (smoothstep(deg_to_rad(10.0), deg_to_rad(110.0), left) if last else 1.0)
	rate *= lerpf(1.0, REAL_OPEN_SLOW, opening)
	return rate * _spin_dir


## Lean pumping: press the wheel the rider leans over into the ground (forward: front, back: rear).
## The ground pushes back along its normal; on a backside that normal leans forward, so the push
## drives the bike on (into a face it holds it back). Each push lasts PUMP_STROKE.
func _lean_pump(st: PhysicsDirectBodyState3D, dt: float, fwd: Vector3, lean_in: float) -> void:
	var flat := Vector3(fwd.x, 0.0, fwd.z)
	if flat.length_squared() < 0.04 or fwd_speed < 1.0:
		return
	flat = flat.normalized()
	var press := [maxf(lean_in, 0.0), maxf(-lean_in, 0.0)]        # [rear, front]
	for wi in 2:
		var p: float = press[wi]
		var reach: float = _pump_reach[wi]
		var slope := clampf((contact_normal[wi] as Vector3).dot(flat), -0.5, 0.5)
		if p < 0.15 or not grounded[wi]:
			# coming back up unweights the wheel: on the same slope it takes back what the push gave
			# (pressing and rising on a steady hill gains nothing; the gain is pushing on a backside
			# and rising over a crest or a face). In the air it costs nothing: that's a pump jump.
			if reach < 1.0 and grounded[wi]:
				st.apply_central_force(-fwd * PUMP_LEAN_FORCE * float(_pump_p[wi]) * slope
					* (PUMP_STROKE / PUMP_RECOVER) * smoothstep(0.0, 0.25, 1.0 - reach))
			_pump_reach[wi] = minf(reach + dt / PUMP_RECOVER, 1.0)
			continue
		_pump_p[wi] = p
		_pump_reach[wi] = maxf(reach - dt / PUMP_STROKE, 0.0)
		st.apply_central_force(fwd * PUMP_LEAN_FORCE * p * slope * smoothstep(0.0, 0.25, reach))


## Seconds until this flight meets something (3 = not soon): short rays along the arc.
func _time_to_ground(space: PhysicsDirectSpaceState3D, lv: Vector3) -> float:
	var p := global_position
	var v := lv
	var t := 0.0
	_reach_ray.exclude = [get_rid()]
	while t < 3.0:
		v.y -= air_gravity(v.y) * 0.15
		var q := p + v * 0.15
		_reach_ray.from = p
		_reach_ray.to = q + Vector3(0.0, -(wheel_r + 0.1), 0.0)
		var hit := space.intersect_ray(_reach_ray)
		if not hit.is_empty():
			return t + 0.15 * clampf(p.distance_to(hit.position) / maxf(p.distance_to(_reach_ray.to), 0.01), 0.0, 1.0)
		p = q
		t += 0.15
	return 3.0


func combined_input() -> bool:
	if _manual_skip or not offaxis_rotations or not moto.is_empty() or grinding or is_crashed or trick != 0:
		return false
	var pull := in_flip if split_pitch else in_pitch
	if _combined_air:
		# Count the angular momentum remaining just after release, before
		# handing control back to the usual landing and whip assists.
		return flipping > 0.0 or maxf(absf(pull), absf(in_steer)) > 0.08 or angular_velocity.length() > 0.85
	return absf(in_steer) >= 0.45 and (absf(pull) >= 0.35 or flipping > 0.0) and absf(in_whip) < 0.35

# Spin around gravity, flip around the bike's moving axle. The two rates
# stay independent even when upside down. Only the backflip commits.
func _combined_control(st: PhysicsDirectBodyState3D, right: Vector3, av: Vector3) -> void:
	if not _combined_air:
		_combined_air = true
		if not spinning:
			_spin_turned = 0.0
		_spin_dir = -signf(in_steer)
		_spin_done = false
		_thr_open = false
		_whip_pitch_lock = INF
		if flipping < 0.0:
			flipping = 0.0
	var pull := in_flip if split_pitch else in_pitch
	if pull > 0.5 and flipping == 0.0 and not _flip_wait:
		_flip_set(1.0, 1.0, st.linear_velocity)
	var yaw := -in_steer * SPIN_PEAK * h_air[1]
	var pitch := pull * SPIN_PEAK * h_air[0]
	# Ease only backflips while turning. A pure flip keeps its usual rate.
	if pull > 0.0:
		pitch *= lerpf(1.0, 0.8, smoothstep(0.0, 0.7, absf(in_steer)))
	var vertical := Vector3.UP
	var axle := right.slide(vertical).normalized()
	if axle.is_zero_approx():
		axle = right
	var spin_speed := av.dot(vertical)
	var flip_speed := av.dot(axle)
	_spin_turned += spin_speed * _spin_dir * st.step
	_air_turn += flip_speed * st.step
	if flipping > 0.0:
		# Measure nose elevation against the bike's up axis, so turning
		# through 180 degrees of yaw never reverses the landing target.
		var lv := st.linear_velocity
		var nose := atan2(-st.transform.basis.z.y, st.transform.basis.y.y)
		var slope := atan2(lv.y, maxf(Vector2(lv.x, lv.z).length(), 1.0)) * 0.7
		var left := fposmod(slope - nose, TAU)
		if _air_turn < PI and left < PI * 0.5:
			left += TAU
		pitch = AIR_FLIP_RATE * h_air[0]
		if landing_assist >= 0.25:
			_flip_check -= 1
			if _flip_check <= 0:
				_flip_check = 6
				_flip_tg = _time_to_ground(get_world_3d().direct_space_state, lv)
			else:
				_flip_tg -= st.step
			pitch = clampf(left / maxf(_flip_tg - 0.12, 0.05), pitch, pitch * FLIP_HURRY)
		if _air_turn > PI:
			pitch = minf(pitch, 1.2 + left * 3.0)
			if left < deg_to_rad(14.0) or left > TAU - deg_to_rad(60.0):
				flip_count += 1
				flipping = 0.0
				_flip_wait = true
				_air_turn = 0.0
				pitch = 0.0
	elif _flip_wait:
		pitch = 0.0
		if absf(pull) < 0.1:
			_flip_wait = false
	elif absf(_air_turn) >= TAU - deg_to_rad(14.0):
		flip_count += 1
		_air_turn -= signf(_air_turn) * TAU
	spinning = absf(yaw) > 0.1 or absf(spin_speed) > 0.3
	_spin_shape = smoothstep(0.1, 3.0, absf(spin_speed))
	_spin_left = TAU - fposmod(_spin_turned, TAU)
	# Follow the changing axle through the spin with bounded torque.
	var target := vertical * yaw + axle * pitch
	if trick_physics and trick != 0:
		var axes := st.transform.basis.orthonormalized()
		target = axes * _trick_rate_target(axes.transposed() * target)
	var accel := (target - av) * 14.0 + vertical.cross(axle) * spin_speed * flip_speed
	st.apply_torque((st.inverse_inertia_tensor.inverse() * accel).limit_length(560.0 * h_heft))

# Split sticks: trim the existing flight attitude without requesting a flip.
var _rider_pull := 0.0
var _air_reach := 0.0
var _pull_start := 0.0

func _air_trim() -> float:
	if not split_pitch or since_ground <= 0.1 or _coast_hop or _manual_skip or in_wheelie() \
			or spinning or flipping != 0.0 or _flip_wait or _combined_air or trick != 0 or grinding:
		return 0.0
	var pull := in_pitch
	var free := 1.0 - smoothstep(0.1, 0.35, absf(in_flip))
	free *= 1.0 - smoothstep(0.1, 0.6, maxf(absf(in_whip), absf(in_rear_whip)))
	return signf(pull) * smoothstep(0.04, 0.85, absf(pull)) * free * smoothstep(0.1, 0.18, since_ground)


func _air_control(st: PhysicsDirectBodyState3D, fwd: Vector3, right: Vector3, up: Vector3, lv: Vector3, av: Vector3) -> void:
	# The sticks request angular speed. Bounded torque builds momentum into a trick
	# and actively slows it when the player eases off or changes direction.
	var pitch_command := air_pitch_input()
	var pitch_input := signf(pitch_command) * smoothstep(0.1, 1.0, absf(pitch_command))
	var spin_mix := _steer_spin_mix()
	var spin_input := signf(in_steer) * smoothstep(0.2, 1.0, absf(in_steer))
	var settle_beta := beta_whip and maxf(absf(in_steer), maxf(absf(in_whip), absf(in_rear_whip))) < 0.10
	var wanted_roll := in_whip * deg_to_rad(68.0)
	# Preload: a whip the same way as the one held on the lip keeps full authority
	var auth := 1.0
	if _air_preload():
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
		spin_mix = _beta_spin_mix()
	elif not (body_throw or classic_air):
		# short of a 360, steering points the bike a little (as much as with the front / rear controls)
		# (no further over than the front / rear controls go: past that a fast whip tips onto its back)
		var most_roll := maxf(absf(wanted_roll), deg_to_rad(72.0))
		wanted_roll = clampf(wanted_roll - deg_to_rad(in_steer * 13.0) * (1.0 - spin_mix), -most_roll, most_roll)
		wanted_yaw -= deg_to_rad(in_steer * 18.0) * (1.0 - spin_mix)
	if _turndown_ask() > 0.0:
		# bars pushed down the way it's laid over: the nose swings round with the lay-over
		# (simple air controls: steering the same way as the whip turns down instead of spinning;
		# steering the other way still spins)
		# (user's reference clip: laid flat first, ~85-90 deg, then the front wheel drops toward
		# the ground until the bike is nearly upright on its nose from behind, rear wheel up)
		var td := _turndown_ask()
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
			path_h = path_h.normalized() * (-1.0 if fakie and absf(_yaw_true) > PI * 0.5 else 1.0)
			var t_up := Vector3.UP.rotated(path_h, signf(in_whip) * deg_to_rad(TURNDOWN_ROLL))     # the way a whip lays it
			var down_a := deg_to_rad(TURNDOWN_DROP) * drop
			var t_fwd := path_h.rotated(t_up, down_a)
			if t_fwd.y > 0.0:
				t_fwd = path_h.rotated(t_up, -down_a)          # whichever way points the front down
			_td_basis = Basis(t_fwd.cross(t_up).normalized(), t_up, -t_fwd)
			_td_k = td
		if not beta_whip:
			spin_mix *= 1.0 - td
	var spin_rate := _spin_plan(st, -spin_input * spin_mix * (1.0 - smoothstep(0.2, 0.65, absf(pitch_command))), up, lv, av)
	if body_throw and not spinning:
		# no 360 without a throw: the bars only swing it a little
		if not beta_whip:
			wanted_yaw -= spin_input * spin_mix * deg_to_rad(THROW_TRIM)
		spin_mix = 0.0
	if spinning:
		# the bike stays under the rider, banked a little into the turn. (The rear whip that asks for
		# the spin in the front / rear scheme laid it 68 deg over and it tumbled; the front whip
		# still lays it over: a 360 whip.)
		if beta_whip:
			wanted_roll = in_whip * deg_to_rad(68.0)
		wanted_roll -= _spin_dir * deg_to_rad(SPIN_BANK) * _spin_shape
	wanted_roll *= auth
	wanted_yaw *= auth
	var pitch := asin(clampf(fwd.y, -1.0, 1.0))
	var path := asin(clampf(lv.normalized().y, -1.0, 1.0)) if lv.length() > 2.0 else 0.0
	var upright := smoothstep(-0.05, 0.35, up.y)
	if spinning or fakie:
		path *= cos(_yaw_true)          # (going backwards, the flight's climb is the bike's descent)
	# body movement (beta): the rider steers the bike along the flight path, so it comes down nose
	# first to meet the landing instead of staying nose-up (reference clips)
	var path_follow := 0.7
	var follow_gain := 4.5
	if not spinning:
		path_follow = 1.1 if _pose_state == "air_land" else 1.0
		follow_gain = 7.0
	# The rider poses first. Follow the reach developed by that pose, from
	# the attitude at the start of the pull rather than chasing the flight path.
	var trim := _rider_pull if _rider_pull * _air_trim() > 0.0 else 0.0
	var aim := path * path_follow
	if not spinning:
		# ...but not past the ground it lands on: nose first onto a downslope, near level onto flat
		# (following a steep fall off a drop to flat put the bike in ~55 deg nose down: over the bars)
		var land_n := _landing_normal(st.get_space_state(), st.transform.origin + st.center_of_mass, lv)
		if land_n != Vector3.ZERO:
			var along := Vector3(lv.x, 0.0, lv.z).normalized() if Vector2(lv.x, lv.z).length() > 1.0 else Vector3(fwd.x, 0.0, fwd.z).normalized()
			var land_pitch := -atan2(along.dot(land_n), land_n.y)
			if fakie and cos(_yaw_true) < 0.0:
				aim = minf(aim, -land_pitch + deg_to_rad(LAND_NOSE_PAST))          # (the back wheel leads)
			else:
				aim = maxf(aim, land_pitch - deg_to_rad(LAND_NOSE_PAST))
			if not moto.is_empty() and in_throttle > 0.5 and absf(pitch_command) < 0.1:
				aim = maxf(aim, land_pitch + deg_to_rad(MX_NOSE_UP) * smoothstep(0.35, 0.85, since_ground))        # on the gas: the rear wheel first (not off every bump)
	aim += tail_heavy
	var hold_pitch := clampf((aim - pitch) * follow_gain, -2.4, 2.4) * upright * air_assist
	# Apply active trim separately so a saturated path correction cannot swallow it.
	if trim != 0.0:
		var offset := deg_to_rad(20.0 if trim > 0.0 else 17.0) * trim
		if _pose_state == "air_land" and offset < 0.0:
			offset *= 0.3
		var goal_angle := clampf(_pull_start + offset, deg_to_rad(-48.0), deg_to_rad(52.0))
		var active := clampf((goal_angle - pitch) * 6.5, -2.8, 2.8) * upright
		var blend := smoothstep(0.0, 0.65, absf(trim))
		if _pose_state == "air_land":
			blend *= 0.35
		hold_pitch = lerpf(hold_pitch, active, blend)
	# whip swinging back (input let go, bike still rolled / yawed off): keep the nose exactly where
	# it was when the whip was let go: no lift from the swing, no pull toward the flight path (user)
	var whip_in := maxf(absf(in_whip), absf(in_rear_whip))
	var level_now := Vector3.UP - fwd * fwd.y
	var roll_now := level_now.normalized().signed_angle_to(up, fwd) if level_now.length_squared() > 0.01 else 0.0
	var whipped_off := absf(roll_now) > deg_to_rad(6.0) or absf(yaw_off) > deg_to_rad(6.0)
	var pointing := not (beta_whip or classic_air or body_throw) and absf(in_steer) > 0.1     # (held off line with the steering, not swinging back)
	# turndown let go: the nose comes back up toward the flight path while the bike swings
	# straight (reference clips: laid flat, nose down, then it straightens nose-up to land).
	# Held in the world frame: laid over, the bike's own pitch axis can't lift the nose.
	var td_recover := _td_air and whip_in < 0.1 and absf(in_steer) < 0.1 and not spinning \
		and flipping == 0.0 and absf(pitch_command) < 0.1 and not classic_air
	if td_recover:
		_whip_pitch_lock = INF
		hold_pitch = 0.0
	elif is_zero_approx(trim) and whip_in < 0.1 and whipped_off and not pointing and not spinning and absf(pitch_command) < 0.1 and upright > 0.5:
		# the hold follows the nose down while it is still settling (whip momentum) and never
		# lets it rise again: "stays at whatever angle it was at"
		_whip_pitch_lock = minf(_whip_pitch_lock, pitch)
		if _pose_state == "air_land" and path < 0.0 and absf(roll_now) < deg_to_rad(20.0) and absf(yaw_off) < deg_to_rad(15.0):
			# the last moment before touchdown: the arms push the front down to meet the landing
			# (reference clips: whips come down front wheel first), once it's swung nearly straight
			# (laid over or crossed up, a front-first landing dug the front in). Mid-air it still holds.
			_whip_pitch_lock = minf(_whip_pitch_lock, path * 0.7)
		hold_pitch = 0.0         # held below in the world frame (laid over, the bike's own pitch
								 # axis points nearly straight up and cannot hold the nose)
	else:
		_whip_pitch_lock = INF
	var deep_goal := _deep_whip(st, fwd, up, lv, wanted_roll, auth, aim, pitch_command)
	if _deep:
		_whip_pitch_lock = INF
		td_recover = false
	var pitch_goal := lerpf(hold_pitch, pitch_input * AIR_FLIP_RATE * h_air[0],
		smoothstep(0.1, 0.35, absf(pitch_command)))
	if _manual_skip and not spinning and flipping == 0.0:
		# Carry the existing manual angle across the crest. Ease the nose
		# down a little as the rear wheel reaches the far side.
		pitch_goal = clampf((_manual_pitch + minf(path, 0.0) * 0.4 - pitch) * 6.0, -1.6, 0.0)
		_whip_pitch_lock = INF
	if _wheel_pitch != 0.0:
		pitch_goal += _wheel_pitch
		_whip_pitch_lock = INF
	if flipping != 0.0:
		pitch_goal = _flip_rate
	elif body_throw:
		# no flip without a throw: leaning tips the nose up or down, but not over
		if up.y > 0.0 and pitch_goal * pitch_command > 0.0:
			var way := signf(pitch_command)
			var most := maxf((pitch - path) * way / deg_to_rad(50.0), pitch * way / deg_to_rad(65.0))
			pitch_goal = clampf(pitch_goal, -2.0, 2.0) * (1.0 - smoothstep(0.6, 1.0, most))
	elif _air_preload():
		pitch_goal = clampf(pitch_goal, -AIR_FLIP_RATE * h_air[0] * FLIP_COLD, AIR_FLIP_RATE * h_air[0] * FLIP_COLD)

	# Fade angle-based assistance through a flip. The projected vertical is
	# degenerate when the nose points straight up or down, but rate damping is valid there.
	var level_up := Vector3.UP - fwd * fwd.y
	var whip_assist := upright * smoothstep(0.12, 0.5, level_up.length())
	var flip_blend := smoothstep(0.2, 0.65, absf(pitch_command))
	whip_assist *= 1.0 - flip_blend * (0.45 if beta_whip else 1.0)
	# Carry bank only. Do not bend the flight path or add yaw.
	var carry := _air_lean_weight()
	if carry > 0.0 and not spinning and flipping == 0.0 and not _td_air:
		var bank := _lip_lean * 0.88
		if lv.y <= 0.0 and landing_assist > 0.0:
			var n := _landing_normal(st.get_space_state(), st.transform.origin, lv)
			var lateral := fwd.cross(Vector3.UP).normalized()
			if n != Vector3.ZERO and lateral.length_squared() > 0.5:
				var slope := atan2(n.dot(lateral), n.y)
				var adjustment := clampf(slope - bank, -0.28, 0.28)
				var target := adjustment * 0.55 * landing_assist
				_bank_blend = move_toward(_bank_blend, target, st.step * 1.25)
		wanted_roll = lerpf(wanted_roll, bank + _bank_blend, carry)
	var roll_goal := 0.0
	if level_up.length_squared() > 0.01:
		var roll := level_up.normalized().signed_angle_to(up, fwd)
		# swinging back toward straight (input eased off) is slower than whipping out (user)
		var roll_out := AIR_WHIP_RATE * h_air[2] * (1.0 if _td_air else whip_speed)
		var roll_rate := roll_out if absf(wanted_roll) >= absf(roll) - 0.02 or _td_air else AIR_WHIP_RETURN_RATE
		roll_goal = clampf((wanted_roll - roll) * 8.0 * whip_strength,
			-roll_rate, roll_rate) * whip_assist
	var yaw_goal := 0.0
	if absf(yaw_off) < deg_to_rad(85.0):
		var yaw_gain := 8.0 if settle_beta else 6.0
		var yaw_out := 3.0 * (1.0 if _td_air else whip_speed)
		var yaw_rate := yaw_out if absf(wanted_yaw) >= absf(yaw_off) - 0.02 or _td_air else AIR_YAW_RETURN_RATE
		yaw_goal = clampf((wanted_yaw - yaw_off) * yaw_gain * whip_strength, -yaw_rate, yaw_rate) * whip_assist
	var free_yaw := -spin_input * AIR_SPIN_RATE * h_air[1]
	if real_spins and not classic_air:
		# no 360 going: steering nudges the bike round a little and holds it there, it doesn't spin it
		free_yaw = clampf((-spin_input * deg_to_rad(REAL_NUDGE) - yaw_off) * 6.0, -AIR_SPIN_RATE, AIR_SPIN_RATE) * h_air[1]
	yaw_goal = spin_rate if spinning else lerpf(yaw_goal, free_yaw, spin_mix)

	var goal := Vector3(pitch_goal, yaw_goal, roll_goal).limit_length(7.0 if spinning else (6.5 if flipping != 0.0 else 4.7))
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
	if _deep:
		goal = Vector3(deep_goal.dot(right), deep_goal.dot(up), deep_goal.dot(fwd))
	if trick_physics and trick != 0:
		# Controller roll is measured around forward (local -Z).
		var local := _trick_rate_target(Vector3(goal.x, goal.y, -goal.z))
		goal = Vector3(local.x, local.y, -local.z)
	var t_pitch := clampf((goal.x - av.dot(right)) * 155.0, -235.0, 235.0)
	var yaw_torque := (360.0 if _spin_settle or fakie else 230.0) if spinning else (192.0 if settle_beta else 150.0)
	var t_yaw := clampf((goal.y - av.dot(up)) * (132.0 if settle_beta else 105.0), -yaw_torque, yaw_torque)
	var t_roll := clampf((goal.z - av.dot(fwd)) * 180.0, -365.0, 365.0)
	# Air assist: with nothing held on an axis, how hard the bike is brought back / held still
	# (lower: it carries on turning the way you threw it)
	if air_assist < 0.999:
		var idle_k := lerpf(0.3, 1.0, air_assist)     # (0%: the rider's body still damps it a little)
		if absf(pitch_command) < 0.1:
			t_pitch *= lerpf(idle_k, 1.0, absf(trim))
		if whip_in < 0.1 and absf(in_steer) < 0.15:
			t_roll *= idle_k
			t_yaw *= idle_k
	if td_recover:
		t_pitch = 0.0
		var flat_td := Vector3(fwd.x, 0.0, fwd.z)
		if flat_td.length_squared() > 0.0004:
			var nose_td := fwd.cross(Vector3.UP).normalized()     # + = nose up (world)
			var target := minf(path * 0.7, deg_to_rad(5.0))
			var want_td := clampf((target - pitch) * 5.0, -1.0, TD_RECOVER_RATE)
			st.apply_torque(nose_td * h_heft * clampf((want_td - av.dot(nose_td)) * 520.0, -800.0, 800.0))
	elif _whip_pitch_lock != INF:
		t_pitch = 0.0
		var flat_fwd := Vector3(fwd.x, 0.0, fwd.z)
		if flat_fwd.length_squared() > 0.04:
			var nose_axis := fwd.cross(Vector3.UP).normalized()     # + = nose up (world)
			var want := clampf((_whip_pitch_lock - pitch) * 7.0, -2.5, 0.0)
			st.apply_torque(nose_axis * h_heft * clampf((want - av.dot(nose_axis)) * 520.0, -800.0, 800.0) * lerpf(0.3, 1.0, air_assist))
	st.apply_torque((right * t_pitch + up * t_yaw + fwd * t_roll) * h_heft)


## A whip past flat (whip_past): how the bike should be turning, world rad/s. The usual air control
## lets go of a bike that's past flat (it can't tell which way up to bring it), so this one steers
## to a pose instead, like the turndown: along the flight path, rolled over as far as the whip has
## got, the nose off to the side. `flat`: how far over the same push lays any whip.
func _deep_whip(st: PhysicsDirectBodyState3D, fwd: Vector3, up: Vector3, lv: Vector3, flat: float, auth: float, aim: float, lean_ask: float) -> Vector3:
	if whip_past < 1.0 or moto.is_empty() or fakie or spinning or flipping != 0.0 or _td_air or _td_k > 0.0 or _manual_skip \
			or classic_air or body_throw or absf(lean_ask) > 0.6:
		_deep = false
		return Vector3.ZERO
	var ask := in_whip if absf(in_whip) >= absf(in_rear_whip) else in_rear_whip
	var level := Vector3.UP - fwd * fwd.y
	if not _deep:
		if absf(ask) < 0.15 or level.length() < 0.3 or up.y < 0.1:
			return Vector3.ZERO
		_deep = true
		_deep_roll = level.normalized().signed_angle_to(up, fwd)
		_deep_v = 0.0
		_deep_check = 0
	var dt := st.step
	_deep_check -= 1
	if _deep_check <= 0:
		_deep_check = 6
		_deep_ground = _time_to_ground(st.get_space_state(), lv)
	else:
		_deep_ground -= dt
	var want := 0.0
	if absf(ask) > 0.1:
		var most := deg_to_rad(90.0 + minf(whip_past, 70.0)) * auth
		if air_assist >= 0.25:
			# (back to an ordinary whip in time to land it. Little help in the air: that's up to you)
			most = minf(most, absf(flat) + DEEP_BACK * maxf(_deep_ground - DEEP_HOME, 0.0))
		want = signf(ask) * maxf(most * (absf(ask) if analog_whips else 1.0), absf(flat))
	var out := absf(want) > absf(_deep_roll) and want * _deep_roll >= 0.0
	var rate := AIR_WHIP_RATE * h_air[2] * lerpf(whip_speed, 1.0, 0.5) if out else DEEP_BACK
	_deep_v = move_toward(_deep_v, clampf((want - _deep_roll) * 8.0 * whip_strength, -rate, rate), 30.0 * dt)
	_deep_roll += _deep_v * dt
	if want == 0.0 and absf(_deep_roll) < deg_to_rad(5.0):
		_deep = false             # straight again: the usual air control has it
		return Vector3.ZERO
	var way := Vector3(lv.x, 0.0, lv.z)
	if way.length_squared() < 1.0:
		way = Vector3(fwd.x, 0.0, fwd.z)
	if way.length_squared() < 0.0001:
		_deep = false
		return Vector3.ZERO
	var over := absf(_deep_roll)
	way = way.normalized().rotated(Vector3.UP, -signf(_deep_roll) * deg_to_rad(DEEP_YAW) * smoothstep(0.0, 1.4, over))
	var nose := way.rotated(way.cross(Vector3.UP).normalized(), clampf(aim, -0.6, 0.6))
	var top := (Vector3.UP - nose * nose.y).normalized().rotated(nose, _deep_roll)
	var q := (Basis(nose.cross(top).normalized(), top, -nose) * st.transform.basis.inverse()).orthonormalized().get_rotation_quaternion()
	var ang := q.get_angle()
	var ax := q.get_axis() if ang > 0.001 else Vector3.ZERO
	if ang > PI:
		ang -= TAU
	return (nose * _deep_v + ax * ang * 7.0).limit_length(6.5)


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
	_combined_air = false
	_motor_rest()
	trick = 0
	_torso_shape.disabled = true
	_head_shape.disabled = true
	crashed.emit(reason)
	# the rider is gone: what is left is a light bike with a low centre of mass. The body's
	# velocity is its centre of mass's: move it to the bike's own (spinning bodies move
	# differently at the frame than at the rider's chest)
	var old_com := global_transform.basis * center_of_mass
	var new_com := global_transform.basis * h_bike_com
	linear_velocity += angular_velocity.cross(new_com - old_com)
	_set_rider_physics(false)
	rider.visible = false


func reset_to(xf: Transform3D, initial_velocity := Vector3.ZERO) -> void:
	_motor_rest()
	is_crashed = false
	_trick_clear()
	_limb_momentum = Vector3.ZERO
	_extended_inertia = Vector3.ZERO
	trick_log = []
	slide = 0.0
	grinding = false
	_g_off = 0.0
	_rider_body = RiderBody.new()
	_body_frame_ok = false
	_drive_off()
	# body movement's hips start fresh too (they kept the crash's offset, speed and level path)
	_bb_seat_ok = false
	_bb_lv = 0.0
	_bb_lv_f = 0.0
	_bb_lv_v = 0.0
	_bb_off = Vector3(0.0, -BB_SLACK, -BB_FWD)
	_bb_off_v = Vector3.ZERO
	_bb_look = Vector2.ZERO
	_bb_lip = 0.0
	_bb_calm = 1.0
	_bb_was_air = false
	_dr_seat = 0.0
	sit = 0.0
	_dr_crouch = 0.0
	_dr_pump_y = 0.0
	_dr_pump_t = 0.0
	_set_rider_physics(true)
	_torso_shape.disabled = false
	_head_shape.disabled = false
	rider.visible = true
	steer = 0.0
	spinning = false
	_combined_air = false
	_spin_shape = 0.0
	_spin_vis = 0.0
	_spin_wind = 0.0
	_air_wind = 0.0
	_trick_wind = 0.0
	_flip_clear()
	_flip_wind = 0.0
	_throw_clear()
	flip_count = 0
	_wheelie_t = 0.0
	_coast_hop = false
	_jump_recent = 0.0
	_lip_lean = 0.0
	_lip_steer = 0.0
	_bank_blend = 0.0
	_carve_hold = 0.0
	_roller_time = 0.0
	_manual_recent = 0.0
	_manual_skip = false
	_rider_pull = 0.0
	_air_reach = 0.0
	_lean_wait = false
	_lip_whip = Vector2.ZERO
	speed = 0.0
	fwd_speed = 0.0
	air_time = 0.0
	since_ground = 0.0
	contact_speed = Vector2.ZERO
	rear_lateral_speed = 0.0
	contact_skid = Vector2.ZERO
	contact_load = Vector2.ZERO
	contact_lock = Vector2.ZERO
	contact_spin = Vector2.ZERO
	contact_material.fill("")
	contact_roughness = 0.0
	fakie = false
	fakie_k = 0.0
	_climb = 0.0
	_climb_out = 0.0
	_climb_on = false
	look_back = false
	_yaw_true = 0.0
	_hit_wait = Vector2.ZERO
	_brace = 0.0
	_absorb = 0.0
	_reset_motion()
	if rider:
		rider.stance_shift = Vector3.ZERO
	pedal_rate = 0.0
	_landing_window = 0.0
	_landing_load = 0.0
	_landing_normal_speed = 0.0
	_landing_crouch = 0.0
	landing_bottomed = false
	_omega = [0.0, 0.0]
	lean_target = 0.0
	_brake_turn = 0.0
	_brake_lead = 0.0
	_rear_release = 0.0
	_lean_vel = 0.0
	_flick_work = 0.0
	lean_normal = avg_normal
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


# ------------------------------------------------------------------ rewinding (rewind.gd)

## What a rewind leaves as it is now: settings, the bike itself and its set-up, what the player's
## holding. Every other plain value of the bike's is part of the ride and goes back with it.
const NOT_RIDE := ["mx_tyre", "mx_exhaust", "motor_hp", "motor_regen", "motor_slide", "model", "wheel_r", "hub_rear", "hub_front", "wheelbase",
	"susp_up", "susp_down", "travel_scale", "spring_k", "damp_k", "edge_ticks", "edge_lean_ticks", "roller_tune",
	"k_spring", "k_prog", "rear_k", "rear_prog", "c_comp", "bottom_x0", "c_reb", "brake_split", "brake_bias", "brake_power",
	"brake_front_power", "brake_rear_power", "steer_sensitivity", "whip_strength", "whip_speed", "pop_strength", "beta_whip",
	"even_pops", "legacy_turning", "analog_whips", "steer_turndowns", "hard_turndowns", "real_spins", "lean_pump", "air_lean",
	"preload_tricks", "body_throw", "air_assist", "landing_assist", "weight_shift", "grip_assist", "side_weight", "whip_past",
	"classic_air", "split_pitch", "offaxis_rotations", "steer_spins", "head_stability", "limb_soak", "brake_shift", "trick_ease",
	"front_bend", "rear_bend", "tail_heavy", "use_rider_body", "mtb_motion", "mx_motion", "whip_animation", "manual_gears", "manual_clutch", "mx_air_control", "trick_physics",
	"sit_button", "trick_slots", "susp_log", "peak_impact", "bottom_outs", "_drive_log", "_drive_log_every", "_tweaks_rev",
	"_pose_rev", "_preview_id", "_preview_xf", "_preview_freeze", "_wheel_shapes", "_springs", "_anti_squat", "_anti_rise",
	"_roller_setup", "_pedals", "_dust_contacts", "_dust_landings", "_dust_recorded_landings", "_com_set"]
const PLAIN := [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_BASIS, TYPE_QUATERNION, TYPE_TRANSFORM3D,
	TYPE_STRING, TYPE_ARRAY]
static var _ride_names := {}       # class -> the names of its variables that are part of the ride


static func ride_names(o: Object, not_these: Array = []) -> Array:
	var of: Script = o.get_script()
	if not _ride_names.has(of):
		var out: Array[StringName] = []
		for p: Dictionary in o.get_property_list():
			var n: String = p["name"]
			if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(p["type"]) in PLAIN and not n in not_these \
					and not (o is Bike and (n.begins_with("in_") or n.begins_with("h_"))):
				out.append(StringName(n))
		_ride_names[of] = out
	return _ride_names[of]


static func grab(o: Object, not_these: Array = []) -> Array:
	var out := []
	if o:
		for n: StringName in ride_names(o, not_these):
			var v: Variant = o.get(n)
			out.append((v as Array).duplicate(true) if v is Array else v)
	return out


static func put(o: Object, state: Array) -> void:
	if o == null or state.is_empty():
		return
	var names := ride_names(o)
	for i in names.size():
		var v: Variant = state[i]
		o.set(names[i], (v as Array).duplicate(true) if v is Array else v)


## The ride as it is this tick.
func keep_ride() -> Array:
	return [global_transform, linear_velocity, angular_velocity, center_of_mass, grab(self, NOT_RIDE), grab(_rider_body), grab(engine), grab(rider),
		_trick_look, body_pose.duplicate()]


## Back on it there, moving as it was (also after a crash).
func ride_from(state: Array) -> void:
	reset_to(state[0], state[1])
	put(self, state[4])
	put(_rider_body, state[5])
	put(engine, state[6])
	put(rider, state[7])
	_trick_look = state[8]
	body_pose = (state[9] as Dictionary).duplicate()
	is_crashed = false
	_dr_imp = Vector3.ZERO
	center_of_mass = state[3]
	_com_set = state[3]
	for what: Array in [[PhysicsServer3D.BODY_STATE_TRANSFORM, state[0]], [PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, state[1]],
			[PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, state[2]]]:
		PhysicsServer3D.body_set_state(get_rid(), what[0], what[1])
	global_transform = state[0]
	linear_velocity = state[1]
	angular_velocity = state[2]
	reset_physics_interpolation()


# =====================================================================  visuals

# ------------------------------------------------------------------ rider body

## The air controller targets the combined rider and bike. Otherwise
## straightening would immediately brake every kick and throw.
func _trick_rate_target(request: Vector3) -> Vector3:
	return (request * h_inertia - _limb_momentum) / (h_inertia + _extended_inertia)


## Exchange angular momentum with the bike. Only changes in limb motion
## produce an impulse. A held pose cannot keep pumping rotation into a flip.
func _trick_reaction(st: PhysicsDirectBodyState3D) -> void:
	if trick == 0 and _limb_momentum == Vector3.ZERO and _extended_inertia == Vector3.ZERO:
		return
	var carried := Vector3.ZERO
	var extra := Vector3.ZERO
	if trick_physics and trick != 0:
		var id: String = Tricks.info(trick).id
		carried = Tricks.momentum(id, trick_dir, _reach_speed, _turn_speed)
		if trick_e > 0.0:
			var radius := trick_e * clampf(float(_trick_look.get("stretch", 1.0)), 0.5, 1.1)
			extra = (Vector3(1, 2, 1) if id == "nacnac" else Vector3(5, 4, 0)) * radius * radius
	var axes := st.transform.basis.orthonormalized()
	var rate := axes.transposed() * st.angular_velocity
	# Solve (I + I_new) w_new + L_new = (I + I_old) w_old + L_old.
	var transfer := _limb_momentum - carried + (_extended_inertia - extra) * rate
	var impulse := transfer * h_inertia / (h_inertia + extra)
	st.apply_torque_impulse(axes * impulse.limit_length(4.0))
	_limb_momentum = carried
	_extended_inertia = extra


func _trick_clear() -> void:
	_reach_speed = 0.0
	_turn_speed = 0.0
	trick = 0
	trick_p = 0.0
	trick_e = 0.0
	_trick_rate = 1.0
	_trick_n = 0
	_trick_top = 0.0
	_trick_hold = 0.0
	_trick_vis = {}
	if rider:
		rider.trick = {}


## Which way a trick goes: with the spin you're in, the way you steer or whip, else your own side.
func _trick_side() -> float:
	if spinning:
		return -_spin_dir
	if absf(in_steer) > 0.3:
		return signf(in_steer)
	if absf(in_whip) > 0.3:
		return signf(in_whip)
	return 1.0 if Movesets.style_value("side") > 0.0 else -1.0


## Preload: holding pop (or tuck) and a trick button on the ground winds that trick up.
func _wind_trick(dt: float) -> void:
	if in_trick != 0 and in_trick != _trick_wind_btn:
		_trick_wind = 0.0
		_trick_wind_btn = in_trick
	var slot := trick_slots[in_trick - 1] if in_trick > 0 and in_trick <= trick_slots.size() else 0
	if slot > 0 and Tricks.fits(slot, rig) and (in_pop or in_tuck):
		_trick_wind = move_toward(_trick_wind, 1.0, dt / Tricks.WIND_TIME)
		_trick_wind_t = 0.0
		return
	# stays wound for a moment: pop is let go just before the wheels leave
	_trick_wind_t += dt
	if in_trick == 0 or _trick_wind_t > 0.2:
		_trick_wind = move_toward(_trick_wind, 0.0, dt * 5.0)


## Runs the button tricks: starts one when its button goes down in the air (or just before the
## lip), carries it through, and crashes if the wheels touch down in the middle of it.
func _trick_step(dt: float) -> void:
	if in_trick != _trick_was:
		_trick_was = in_trick
		if in_trick != 0:
			_trick_press = 0.0
	else:
		_trick_press += dt
	if is_crashed or freeze:
		return
	var air := since_ground > 0.06 and not grinding
	if air and not _trick_air:
		trick_log = []
	_trick_air = air
	if not air:
		_limb_momentum = Vector3.ZERO
		_extended_inertia = Vector3.ZERO
	if not preload_tricks or grinding:
		_trick_wind = 0.0
	elif since_ground < 0.02:
		_wind_trick(dt)
	if trick == 0:
		var wound := _trick_wind if in_trick == _trick_wind_btn else 0.0
		if air and in_trick == 0:
			_trick_wind = 0.0           # let go before the lip: nothing is thrown
		var sits := sit_button > 0 and in_trick == sit_button and wound < 0.3      # (the same button sits you down)
		if not air or in_trick == 0 or (_trick_press > (0.15 if sits else 0.35) and wound < 0.3):
			return
		if sits and _time_to_ground(get_world_3d().direct_space_state, linear_velocity) < 0.6:
			_trick_press = 99.0         # skipping over the bumps into a turn: they meant to sit
			return
		var want := trick_slots[in_trick - 1] if in_trick <= trick_slots.size() else 0
		_trick_press = 99.0
		if want <= 0 or want >= Tricks.LIST.size() or Tricks.removed(want) or not Tricks.fits(want, rig):
			return
		_trick_clear()
		trick = want
		_trick_rate = lerpf(Tricks.COLD, Tricks.LOADED, wound) if preload_tricks else 1.0
		_trick_wind = 0.0
		_trick_btn = in_trick
		_trick_look = Movesets.trick_look(Tricks.info(trick)["id"])
		_trick_check = 0
		trick_dir = _trick_side()
	var t := Tricks.info(trick)
	var time := float(t["time"]) / maxf(float(_trick_look.get("speed", 1.0)) * _trick_rate, 0.1)
	_trick_check -= 1
	if _trick_check <= 0:
		_trick_check = 6
		_trick_ground = _time_to_ground(get_world_3d().direct_space_state, linear_velocity)
	else:
		_trick_ground -= dt
	var held := in_trick == _trick_btn
	var help := landing_assist >= 0.25
	if int(t["kind"]) == Tricks.SPIN:
		if not air:
			var deg := rad_to_deg(Tricks.angle(trick_p, trick, trick_physics))
			# A fast bar or crank still moving through the catch is unsafe.
			var margin := Tricks.SAFE_DEG
			if trick_physics:
				margin *= lerpf(1.0, 0.45, smoothstep(2.0, 9.0, absf(_turn_speed)))
			if deg > margin and deg < 360.0 - margin:
				_do_crash("Landed in the middle of a " + String(t["name"]).to_lower())
				return
			if deg >= 180.0:
				_trick_n += 1
			_trick_finish()
			return
		var before := trick_p
		trick_p += dt / time
		if trick_physics:
			_turn_speed = (Tricks.angle(trick_p, trick, true) - Tricks.angle(before, trick, true)) / dt
		if trick_p >= 1.0:
			_trick_n += 1
			if held and (not help or _trick_ground > time + 0.12):
				trick_p -= 1.0          # still holding and there's air for it: round again
			else:
				_trick_finish()
		return
	if not air:
		if trick_e > Tricks.SAFE_HOLD:
			_do_crash("Landed in the middle of a " + String(t["name"]).to_lower())
			return
		_trick_finish()
		return
	# Landing assist: back on the bike in time even if the button is still held
	var recovery := Tricks.recovery_time(trick_e, _reach_speed, time) if trick_physics else time
	var out := held and not (help and _trick_ground < recovery + 0.15)
	if not out:
		_trick_btn = -1                 # on the way back: let go and press again for another
	if trick_physics:
		var motion := Tricks.reach(trick_e, _reach_speed, out, time, dt)
		trick_e = motion.x
		_reach_speed = motion.y
	else:
		trick_e = move_toward(trick_e, 1.0 if out else 0.0, dt / time)
	_trick_top = maxf(_trick_top, trick_e)
	if trick_e > 0.95:
		_trick_hold += dt
	if not out and trick_e <= 0.0:
		_trick_finish()


func _trick_finish() -> void:
	var one := _trick_now()
	if not one.is_empty():
		_log_trick(trick_log, one)
	_trick_clear()


## The one going on as a trick_log entry; [] if it doesn't count (yet).
func _trick_now() -> Array:
	if trick == 0:
		return []
	if int(Tricks.info(trick)["kind"]) == Tricks.SPIN:
		return [trick, _trick_n, 0.0] if _trick_n > 0 else []
	return [trick, 1, _trick_hold] if _trick_top >= Tricks.COUNT_HOLD else []


static func _log_trick(log: Array, one: Array) -> void:
	for e: Array in log:
		if e[0] == one[0]:
			e[1] = int(e[1]) + int(one[1])
			e[2] = float(e[2]) + float(one[2])
			return
	log.append(one)


## Tricks done this air (the trick card, Progress). live: with the one going on.
func tricks_done(live := false) -> Array:
	var out := trick_log.duplicate(true)
	var one := _trick_now() if live else []
	if not one.is_empty():
		_log_trick(out, one)
	return out


## The pose to draw now, and after a crash the loose parts swinging back to where they belong.
func _update_trick_visual(delta: float) -> void:
	if is_crashed:
		if not _trick_vis.is_empty():
			var left := 0.0
			for k: String in ["frame", "bars", "cranks"]:
				_trick_vis[k] = move_toward(wrapf(float(_trick_vis[k]), -PI, PI), 0.0, 16.0 * delta)
				left += absf(float(_trick_vis[k]))
			if left <= 0.0:
				_trick_vis = {}
		return
	# Ease the visual extension only. Spins and catches keep their original clock.
	var extension := lerpf(trick_e, smoothstep(0.0, 1.0, trick_e), trick_ease)
	_trick_vis = {} if trick == 0 else Tricks.pose(trick, trick_p, extension, trick_dir, rig, _trick_look, trick_physics)
	if trick != 0 and trick_ease > 0.0:
		var weight_now := float(_trick_vis["w"])
		if weight_now < 1.0:
			_trick_vis["w"] = lerpf(weight_now, smoothstep(0.0, 1.0, weight_now), trick_ease * 0.5)
	rider.trick = _trick_vis


## Garage > Moves: play trick i over and over on the parked bike (i = 0: stop).
var _show_trick := 0
var _show_t := 0.0
func preview_trick(i: int) -> void:
	if i != _show_trick:
		_show_t = 0.0
	_show_trick = i
	if i == 0:
		_trick_clear()


func _tick_preview_trick(delta: float) -> void:
	if _show_trick == 0:
		return
	var t := Tricks.info(_show_trick)
	_trick_look = Movesets.trick_look(t["id"])
	var time := float(t["time"]) / maxf(float(_trick_look["speed"]), 0.1)
	_show_t += delta
	var hold := 0.7 if int(t["kind"]) == Tricks.HOLD else 0.0
	var len := time * (2.0 if hold > 0.0 else 1.0) + hold + 0.8
	_show_t = fmod(_show_t, len)
	var at := _show_t - 0.4
	trick_dir = 1.0 if Movesets.style_value("side") > 0.0 else -1.0
	trick_p = clampf(at / time, 0.0, 1.0)
	trick_e = clampf(minf(at, time * 2.0 + hold - at) / time, 0.0, 1.0)
	if trick_physics:
		trick_e = Tricks.turn_fraction(trick_e, 0.2, 0.2)
	_trick_vis = Tricks.pose(_show_trick, trick_p, trick_e, trick_dir, rig, _trick_look, trick_physics) if at > 0.0 else {}
	rider.trick = _trick_vis


## Dev only (-- --susp-log): prints fork / shock travel % and stroke speed every physics tick,
## to compare with reference telemetry. Never on in a normal run.
static var susp_log := OS.get_cmdline_user_args().has("--susp-log")
var _susp_log_prev := Vector2.ZERO
var _susp_log_t := 0.0


## The motor's push at the rear contact (N, along the wheel: + drives, - brakes), through the rider's
## right hand. 938 Nm at the wheel is about twice what it takes to put the bike on its back, and more
## than the tyre holds, so a rider never has it all: they open it as far as the front stays
## just on the ground (FRONT_LIGHT), further leaning back, and as far as the tyre has grip left over
## from cornering (WRIST_GRIP).
var _motor_f := 0.0
var _engine_gas := 0.0
const DRIVE_REACH := 0.45        # m a rider's weight goes forward for a hard launch (0.22 is what a real one manages:
								# the user wanted it 15 % quicker, and up to ~100 km/h the front lifting is the limit)
const MOTOR_SHOVE := 1.15        # x the motor's real push, for the same reason (the top speed's the gearing's: unchanged)
var _drive_lean := 0.0           # 0..1: how far they've gone (their pose shows it)
var _clutch_lift := 0.0
var _reach_tq := 0.0             # Nm
var _link_push := 0.0            # N the linkage adds to the rear tyre's load under power (last tick's)
func _motor_drive(dt: float, v: float, p: Vector3, n: Vector3, f: Vector3, com: Vector3, load: float, lat: float, stop_cap: float) -> float:
	_wrist = move_toward(_wrist, in_throttle, dt * (4.5 if in_throttle > _wrist else 12.0))
	_air_twist = false
	_wheel_pitch = 0.0
	var top := float(moto["torque"]) / wheel_r * lerpf(0.35, 1.0, motor_hp / float(moto["hp_max"]))
	if engine:
		engine.clutch_step(dt, manual_clutch, in_clutch, _wrist)
		var on := in_throttle > 0.02     # (rolling back with the gas on the clutch slips: it's never turned backwards)
		engine.rolling = (maxf(v, 0.0) if on else absf(v)) / wheel_r
		engine.turn(dt, maxf(_omega[0], 0.0) if on else absf(_omega[0]), engine.rolling, (_wrist if manual_clutch else _engine_gas) if on else 0.0)
	if _wrist < 0.02:
		_spinout = move_toward(_spinout, 0.0, dt * 60.0)
		# off the throttle: the motor brakes the wheel
		var regen := minf(REGEN_F * motor_regen * smoothstep(0.5, 4.0, absf(v)), stop_cap) if in_throttle < 0.02 else 0.0
		motor_load = -motor_regen * smoothstep(0.5, 4.0, absf(v))
		if engine:                         # the engine's own drag through the gears (the setting's stock value: as it is)
			var share := motor_regen * 100.0 / float(moto["regen"])
			regen = minf(engine.brake(mass) * share, stop_cap) if in_throttle < 0.02 else 0.0
			motor_load = -clampf(engine.brake(mass) / 700.0 * share, 0.0, 1.0)
			engine.load = motor_load
			_engine_gas = 0.0
		_motor_f = 0.0
		_drive_lean = move_toward(_drive_lean, 0.0, dt * 4.0)
		return -signf(v) * regen
	var most := minf(top, motor_hp * 745.7 * 0.9 / maxf(absf(v), 0.8)) * clampf((float(moto["top_speed"]) - v) / 0.5, 0.0, 1.0)
	if engine:
		most = engine.force(mass) * motor_hp / float(moto["hp_max"])
	most *= float(moto.get("shove", MOTOR_SHOVE))
	var push := most * pow(_wrist, 1.2)
	# Let the clutch release lighten the front only when upright. The tyre
	# still limits the force, and leaning forward keeps the front down.
	var bite := 0.0
	if engine and engine.hand_clutch and engine.gear <= 1:
		bite = engine.kick * engine.coupling * (1.0 - smoothstep(0.12,0.52,absf(lean)))
		bite *= (1.0 - smoothstep(8.0,16.0,absf(v))) * clampf(1.0 + in_pitch - in_weight,0.0,1.0)
	_clutch_lift = bite * 1.6 * (1.0 - wheel_brake(false)) * (1.0 - smoothstep(0.5,2.0,angular_velocity.dot(global_basis.x)))
	var asked := push
	# the front: weight x how far the tyre is behind it / its height is what lifts it
	var back := (p - com).dot(-f)
	var high := maxf((com - p).dot(n), 0.3)
	var lean_back := clampf(in_pitch - in_weight, 0.0, 1.0)
	var hold := mass * GRAVITY * maxf(n.y, 0.3) * clampf(back, 0.0, 1.2) / high
	var rise := angular_velocity.dot(global_basis.x)
	if _slide_ride > 0.0:                 # (laid over, the turn itself shows up on that axis: it isn't the front lifting)
		var level := (-global_basis.z).cross(Vector3.UP)
		if level.length_squared() > 0.04:
			rise = lerpf(rise, angular_velocity.dot(level.normalized()), _slide_ride)
	# the rider's own weight goes forward against it, as far as they reach (DRIVE_REACH)
	_drive_lean = move_toward(_drive_lean, _wrist * (1.0 - lean_back) * (1.0 if grounded[1] else 0.7), dt * 5.0)
	var reach := RIDER_MASS * GRAVITY * (DRIVE_REACH + CLIMB_REACH * _climb * _climb_out) * _drive_lean * clampf(push * high / maxf(hold * high, 1.0), 0.0, 1.0)
	# out of a turn they stay back over the rear for grip, so the front comes up light
	var light := lerpf(FRONT_LIGHT, 1.28, lean_back)
	var nose := rad_to_deg(asin(clampf((-global_basis.z).dot(n), -1.0, 1.0)))
	var exit := _mx_exit * smoothstep(0.6, 0.95, _wrist) * (1.0 - smoothstep(MX_EXIT_NOSE.x, MX_EXIT_NOSE.y, nose)) if lean_back < 0.1 and in_pitch > -0.2 else 0.0
	reach *= (1.0 - 0.8 * exit) * (1.0 - bite)
	light += 0.65 * bite
	light = lerpf(light, MX_EXIT_LIFT, exit)
	_reach_tq = reach
	hold += reach / high
	var lift := hold * light - maxf(rise, 0.0) * mass * lerpf(5.0, 2.0, lean_back)
	if not grounded[1] and lean_back < 0.1 and _mx_front <= 0.0 and exit < 0.2:
		lift *= 0.85                      # it's come up over a bump or a lip: ease off and set it down
	push = minf(push, maxf(lift, hold * 0.25))
	# the tyre
	var grip := MU * maxf(load, 0.0)
	var side := minf(absf(lat) / _corner_grip(), grip)
	var wrist_grip := lerpf(WRIST_GRIP_UP, WRIST_GRIP, smoothstep(deg_to_rad(3.0), deg_to_rad(10.0), absf(lean)))
	if _slide_ride < 0.05:
		wrist_grip = maxf(wrist_grip, MX_GRIP_HOOK)
	push = minf(push, maxf(sqrt(maxf(pow(grip * lerpf(wrist_grip, 1.0, slide), 2.0) - side * side, 0.0)), grip * lerpf(lerpf(0.3, MX_DRIVE_OUT, _wrist * _wrist), POWER_SLIDE_PUSH, power_slide)))
	if _slide_ride > 0.0:                 # it's coming round: ease off
		push *= lerpf(1.0, 0.3, _slide_ride * smoothstep(maxf(_slide_out, 0.2) * 1.4, maxf(_slide_out, 0.2) * 2.2, absf(yaw_off)))
	# rolling backwards: does it let go, or does it bite
	_spin_dug = move_toward(_spin_dug, 1.0 if _spinout > 1.0 else 0.0, dt / SPIN_DIG)
	var holds := lerpf(SPIN_HOLD, 1.0, _spin_dug)
	if v < -SPIN_FROM and asked > grip * (holds if _spinout > 1.0 else 1.0) and wheel_brake(false) < 0.3:
		_spinout = minf(_spinout + (asked - grip * holds) / SPIN_WEIGHT * dt, lerpf(SPIN_MOST.x, SPIN_MOST.y, _wrist) - v)
	elif _spinout > 0.0:
		_spinout = move_toward(_spinout * exp(-dt / lerpf(0.08, SPIN_HOOK, _wrist)), 0.0, dt * 2.0)
	push = minf(push, grip * lerpf(1.0, holds, smoothstep(0.0, 2.5, _spinout)))
	motor_load = clampf(push / maxf(top, 1.0) * 1.6, 0.0, 1.0)
	if engine:
		engine.load = clampf(push / most, 0.0, 1.0) if most > 1.0 else 0.0
		if engine.pulled and not engine.stalled:
			engine.load = 0.25 * _wrist
		if engine.cut <= 0.0:              # (what the rider's using of it: they change up early on part throttle)
			_engine_gas = engine.load
		if engine.limiting > 0.0:          # (by hand: held on the limiter it's still working, on and off)
			engine.load = 0.0 if engine.stutters() else _wrist
			_engine_gas = _wrist
	_motor_f = push
	return push


## Nobody's hand on it: crashed, or set back on the trail.
func _motor_rest() -> void:
	_spinout = 0.0
	_spin_dug = 0.0
	_engine_gas = 0.0
	_clutch_lift = 0.0
	if engine:
		engine.rest()
	motor_load = 0.0
	_motor_f = 0.0
	_link_push = 0.0
	_reach_tq = 0.0
	_wheel_pitch = 0.0
	_drive_lean = 0.0
	_wrist = 0.0


## Off the ground nothing holds the rear wheel back: opened up it spins faster, and turning it takes the
## bike the other way (nose up); the rear brake stops it, and the nose drops. Only a throttle opened again in the
## air does it: one that's still held from the lip is already turning the wheel.
func _motor_in_air(dt: float) -> void:
	_drive_lean = move_toward(_drive_lean, 0.0, dt * 4.0)
	_motor_f = 0.0
	_spinout = 0.0
	_link_push = 0.0
	if in_throttle < 0.1:
		_air_twist = true
	var was: float = _omega[0]
	var pull := wheel_brake(false)
	_wrist = in_throttle
	var turns := float(moto.get("wheel", WHEEL_SPIN))
	if engine:
		engine.clutch_step(dt, manual_clutch, in_clutch, in_throttle)
		turns += engine.coupling * float(moto["crank"]) * pow(engine.ratio(), 2.0)
	if pull > 0.2:
		_omega[0] = move_toward(was, 0.0, dt * (485.0 if mx_air_control else 320.0) * pull)
		motor_load = 0.0
	elif engine and not engine.stalled and in_throttle > 0.1:
		var share := engine.coupling * in_throttle * motor_hp / float(moto["hp_max"])
		_omega[0] = maxf(was, minf(was + PetrolEngine.torque_at(moto["curve"], engine.rpm) * engine.ratio() * share / turns * dt,
			float(moto["limiter"]) / PetrolEngine.RPM / engine.ratio()))
		motor_load = 0.35 * in_throttle
	elif engine:                           # off the gas they pull the clutch in: the wheel runs on nearly free
		_omega[0] = move_toward(was, 0.0, dt * 9.0)
		motor_load = -0.1
	elif in_throttle > 0.1:
		_omega[0] = move_toward(was, float(moto["top_speed"]) / wheel_r, dt * 150.0 * in_throttle * lerpf(0.4, 1.0, motor_hp / float(moto["hp_max"])))
		motor_load = 0.35 * in_throttle
	else:
		_omega[0] = move_toward(was, 0.0, dt * 30.0 * motor_regen)
		motor_load = -0.3 * motor_regen
	if engine:
		engine.rolling = absf(fwd_speed) / wheel_r
		engine.turn(dt, absf(_omega[0]) if manual_clutch or in_throttle > 0.1 else 0.0, absf(_omega[0]), in_throttle, false)
		engine.load = 0.0 if engine.stalled or engine.stutters() else motor_load
	# A brake tap transfers only the momentum still in the wheel. Once
	# locked, holding the brake cannot pitch the nose any further.
	if since_ground > 0.08 and mx_air_control and pull > 0.2:
		var inertia := float(moto.get("wheel", WHEEL_SPIN))
		if engine:
			inertia += float(moto["crank"]) * engine.ratio() * engine.coupling
		_wheel_pitch = maxf(-1.15, _wheel_pitch + inertia * (maxf(_omega[0],0.0) - maxf(was,0.0)) / h_inertia.x)
	elif since_ground > 0.08 and (_air_twist or pull > 0.2):
		_wheel_pitch += float(moto.get("wheel", WHEEL_SPIN)) * (_omega[0] - was) / h_inertia.x
	_wheel_pitch *= exp(-0.9 * dt)
	if absf(_wheel_pitch) < 0.01:
		_wheel_pitch = 0.0


func _physics_process(delta: float) -> void:
	if susp_log and not is_crashed:
		var tv := suspension_travel()
		var sv := (tv - _susp_log_prev) / maxf(delta, 1e-4) * Vector2(susp_travel(1), susp_travel(0))
		_susp_log_prev = tv
		_susp_log_t += delta
		print("SUSP %.3f %.1f %.1f %.2f %.2f %d %.1f %.1f %.1f %.2f %.2f %.2f %.2f %.0f %.2f" % [_susp_log_t, tv.x * 100.0, tv.y * 100.0, sv.x, sv.y,
			int(grounded[0]) + int(grounded[1]), speed * 3.6, rad_to_deg(lean), rad_to_deg(angular_velocity.y), in_steer, slide, in_throttle, in_brake, float(in_tuck), avg_normal.dot(-global_basis.z)])
	_climb_held()
	_trick_step(delta)
	var down := in_sit and not moto.is_empty() and since_ground < 0.12 and trick == 0 and not is_crashed and not grinding
	sit = move_toward(sit, 1.0 if down else 0.0, delta * (SIT_DOWN if down else SIT_UP))
	_sit_rough = lerpf(_sit_rough, clampf(contact_roughness, 0.0, 1.0), 1.0 - exp(-delta / (0.05 if contact_roughness > _sit_rough else 0.4)))
	# Weight shift: the rider's weight fore / aft moves the centre of mass (only re-set on change)
	if not is_crashed and not freeze:
		var want_com := h_rider_com + Vector3(0.0, 0.0, -weight * WEIGHT_COM)
		if _bdrive:
			# the body's mass is where the body is (_drive_step)
			want_com = h_rider_com + _dr_off * (DRIVE_CORE_MASS / (RIDER_MASS + h_bike_mass))
		if want_com.distance_squared_to(_com_set) > 1e-6:
			center_of_mass = want_com
			_com_set = want_com
	else:
		_com_set = Vector3.INF          # crashed: the riderless bike's own centre (set on reset)
	_ip_steer = steer
	_ip_hub = _hub_y.duplicate()
	if not use_rider_body or freeze or is_crashed or rider == null:
		_ip_body_ok = false
		_drive_off()
		return
	# this runs before the physics step: compare the body with where the bike will be after it
	var com := global_transform * center_of_mass
	var now := global_transform
	var spin_angle := angular_velocity.length() * delta
	var next_basis := (Basis(angular_velocity.normalized(), spin_angle) * now.basis) if spin_angle > 1e-7 else now.basis
	var next_com := com + linear_velocity * delta
	var next := Transform3D(next_basis, next_com - next_basis * center_of_mass)
	var frame := next * rider.transform
	_spin_vis = lerpf(_spin_vis, _spin_shape, 1.0 - exp(-11.0 * delta))
	_update_pose_target(delta)
	# hang / lower / forward are measured in the body's frame (lower = down along the body)
	var pose_off := _pose_offset(body_pose, _rider_body.local_basis(frame) if _rider_body.is_primed() else Basis())
	_last_pose_off = pose_off
	var rest := rider.rest_pelvis() + pose_off
	_rider_body.beta = true
	rider.saddle_tip = 0.40
	rider.saddle_slope = move_toward(rider.saddle_slope, SADDLE_SLOPE if since_ground > 0.08 else 0.0, delta * 2.5)
	rest += _body_beta_offset(delta, frame, absf(_pose_stick.x))
	rest += _drive_step(delta, frame, rest)
	var point := frame * rest
	var point_vel := linear_velocity + angular_velocity.cross(point - next_com)
	var travel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	travel = travel.normalized() if travel.length() > 2.0 else Vector3.ZERO
	var air_pose := _pose_state == "air" or _pose_state == "air_land" or _pose_state == "tuck"
	var roll_w := smoothstep(0.05, 0.6, absf(_pose_stick.x)) if air_pose and BodyPoses.use_whips_in_air else 0.0
	_body_frame = frame
	_body_frame_ok = true
	var lead := _spin_dir * minf(deg_to_rad(SPIN_LEAD) * _spin_vis, maxf(_spin_left, 0.0) * 0.6)
	var lead_w := 1.0 if spinning else smoothstep(0.0, 0.3, _spin_vis)
	var winding := _spin_wind * _wind_gate(linear_velocity) if since_ground < 0.08 else 0.0
	if body_throw and since_ground < 0.2:
		winding = _thr_twist
	if absf(winding) > 0.01:
		# winding up: shoulders turned back the other way, ready to be thrown round
		lead = -winding * deg_to_rad(SPIN_WIND_TWIST)
		lead_w = absf(winding)
	elif _trick_wind > 0.01 and since_ground < 0.08:
		lead = _trick_side() * _trick_wind * deg_to_rad(Tricks.WIND_TWIST)
		lead_w = _trick_wind
	# Lead the turn with the shoulders, without changing steering or tyre forces.
	_rider_body.turn_lead = 0.0
	if trick == 0 and not spinning and not in_pop and not in_tuck:
		_rider_body.turn_lead = clampf(_rider_body.turn_lead + 0.58 * _brake_lead, -1.0, 1.0)
	_rider_body.air_turn_share = _air_lean_weight()
	if since_ground >= 0.08 and _rider_body.air_turn_share > 0.0:
		_rider_body.turn_lead = _lip_lead * (_rider_body.air_turn_share if _coast_hop else 1.0)
	# Passive rider movement stays outside the drive impulse calculation.
	_rider_body.trail_motion = moto.is_empty() and not grinding and _on_wall == 0.0 \
			and since_ground < 0.08 and trick == 0 and not spinning and not in_wheelie() and not in_pop and not in_tuck
	_rider_body.hip_lead = in_steer * smoothstep(2.0, 6.0, fwd_speed) * (1.0 - slide) * (1.0 - brake_level())
	_rider_body.loose = Movesets.style_value("loose")
	_rider_body.bump_response = Movesets.body_value("soak") if moto.is_empty() and not grinding and _on_wall == 0.0 else 1.0
	var prel := _pose_rel(body_pose, signf(lean) if absf(lean) > 0.02 else signf(_pose_stick.x))
	prel += _bb_sway
	var soft := 0.04 if since_ground < 0.1 and trick == 0 and not spinning else 0.0
	soft += Movesets.body_value("arm_bend") if trick == 0 else 0.0
	rider.limb_soft = move_toward(rider.limb_soft, soft, delta * 0.25)
	_rider_body.step(delta, frame, rest, point_vel, angular_velocity, travel, since_ground > 0.08 and not _coast_hop,
		prel, roll_w, lead, lead_w)
	# the limbs set the limits: hands on the grips, feet on the pedals
	var cb := _rider_body.local_basis(frame)
	var original := rest + _rider_body.local_offset(frame, rest)
	var pel := original
	# Brace over the pedals under braking without overriding side input.
	if _brake_turn > 0.0 and since_ground < 0.08 and not spinning and trick == 0 and not grinding and slide < 0.05:
		pel.x = lerpf(pel.x, rest.x, (1.0 - exp(-88.0 * delta)) * _brake_turn)
	var reached := rider.clear_bike(rider.reach_pelvis(pel, cb), cb)
	if reached.distance_squared_to(original) > 0.000001:
		_rider_body.apply_reach(frame, reached, point_vel)
	var lp := frame.affine_inverse() * _rider_body.pos
	var lb := Quaternion(_rider_body.local_basis(frame).orthonormalized())
	_ip_lp = [_ip_lp[1] if _ip_body_ok else lp, lp]
	_ip_lb = [_ip_lb[1] if _ip_body_ok else lb, lb]
	_ip_body_ok = true


## Body movement beta: extra pelvis offset in the rider frame (x side, y up, z back) on top of the
## riding position, from the reference clips:
##  - looks at the ground ~0.3 s ahead: hips back (and a little lower) before a face, forward
##    before a backside, so the weight moves before the bump, not after
##  - jumps: crouch into the lip, stand up as the bike leaves it, pull the bike up into the body
##    in the air, reach it down for the landing
##  - level head: the hips aim for a smoothed path of the seat height (see below)
##  - never frozen: small slow drifts of the hips and chest (_bb_sway)
## Look only: the bike's handling doesn't read any of it.
## Body drive, one tick (before the physics step): the core's mass follows the body's target
## (`rest`, the riding position plus every move the rider and the setting make, in the rider
## frame) and the bike takes each change in its speed back.
func _drive_step(delta: float, frame: Transform3D, rest: Vector3) -> Vector3:
	if grinding:
		_drive_off()
		return Vector3.ZERO
	# The rider's own moves over the bike are held where they are put: weight forward / back (as
	# far as the old centre-of-mass shift, so a manual balances where it did), side weight (the
	# hips across the saddle), crouching and stretching. The drawn-only hip moves (steering,
	# counter-roll, idle drift) are not mass: as mass, the hips following the steering leaned the
	# bike, which steered it more. The stance and pose on top (moveset poses, the setting's level
	# head, look ahead and jump moves) count as moves: a stance held still settles back over the
	# bottom bracket within ~0.6 s, so the bike's balance on flat ground is the one it was tuned with.
	# (the physics' own copies of the drawn body's crouch and seat: those ease per drawn frame)
	var grounded_now := since_ground < 0.08
	var crouch_want := clampf(load_t / 0.25, 0.0, 1.0) if in_pop else 0.0
	if in_tuck and not grounded_now:
		crouch_want = 1.0                 # tucked in the air: knees up, the bike pulled up under you
	# ---- pumping: tuck on the ground pushes the bike down (arms and legs straighten); let go and
	# the body sinks, letting the bike come up into it. Push on a backside and soak the face that
	# follows: the ground pushes back along its slope, forward on a backside, back on a face.
	# The push lasts as long as tuck is held, down the whole backside into the dip (where the curve
	# presses hardest: that's where straightening the legs pays); let go and the arms and legs
	# fold quickly, staying low and ready for the next push, and only stand back up after a while.
	if in_tuck and grounded_now:
		_dr_pump_t = 0.0
		_dr_pump_y = move_toward(_dr_pump_y, DRIVE_PUMP_EXT, DRIVE_PUMP_PUSH * delta)
	else:
		_dr_pump_t += delta
		var rest_y := -DRIVE_PUMP_SOAK * (1.0 - smoothstep(DRIVE_PUMP_HOLD, DRIVE_PUMP_HOLD + 0.6, _dr_pump_t))
		_dr_pump_y = move_toward(_dr_pump_y, rest_y, (DRIVE_PUMP_FOLD if _dr_pump_y > rest_y else 0.3) * delta)
	_dr_pump_rate = (_dr_pump_y - _dr_pump_prev) / delta
	_dr_pump_prev = _dr_pump_y
	var extra := Vector3(0.0, _dr_pump_y, 0.0)
	_dr_crouch = lerpf(_dr_crouch, crouch_want, 1.0 - exp(-22.0 * delta))
	var seat_want := 1.0 if in_wheelie() and in_throttle > 0.05 and since_ground < 0.08 else 0.0
	_dr_seat = lerpf(_dr_seat, seat_want, 1.0 - exp(-5.0 * delta))
	# ---- manuals: hips back behind the bike, arms straight (nose manual: over the bars). The bike
	# lifts as they get there (Bike._integrate_forces reads _dr_arrive), not before: the body leads.
	var li := lean_input() if grounded_now or _manual_skip else 0.0
	var man_want := DRIVE_MANUAL_BACK * maxf(li, 0.0) - DRIVE_NOSE_FWD * maxf(-li, 0.0) * (_climb_out if _climb_on else 1.0)
	_dr_man = lerpf(_dr_man, man_want, 1.0 - exp(-delta / DRIVE_MANUAL_T))
	_dr_arrive = clampf(_dr_man / man_want, 0.0, 1.0) if absf(man_want) > 0.01 else 1.0
	var m_sys := RIDER_MASS + h_bike_mass
	var held := Vector3(0.0 if since_ground > 0.08 else _side * HIPS_SIDE,
		-DRIVE_POP_CROUCH * _dr_crouch * (1.0 - 0.6 * sit) - 0.09 * _dr_seat - SIT_LOW * sit,
		-weight * WEIGHT_COM * (m_sys if moto.is_empty() else RIDER_MASS + BIKE_MASS) / DRIVE_CORE_MASS + 0.02 * _dr_crouch + 0.03 * _dr_seat + _dr_man)
	held.y -= 0.25 * absf(_dr_man)          # (low behind the saddle, or reaching over the bars)
	# (body movement's bump soak, _bb_lv_f, is not a push: holding the hips level is the body's
	# inertia, which the whole-mass rigid body already has. Counted as pushes, the deeper, quicker
	# soak of the 2026-12-20 stance shoved the bike about and tipped pedalled wheelies over. Its
	# other moves, standing up off a lip and reaching for a landing, are pushes and stay. So is
	# the soak through a landing's first ~0.4 s: passive there, a whip still held at touchdown
	# rode away instead of throwing the rider.)
	var passive := smoothstep(0.3, 0.6, _dr_ground_t)
	if _manual_skip or (_roller_time > 0.0 and since_ground > 0.08):
		passive = 1.0
	var moves := rest - rider.rest_pelvis() - Vector3(0.0, _bb_lv_f * passive, 0.0)
	if not _bdrive or not _dr_ok:
		_dr_stance = moves
		_dr_age = 0.0
	_dr_age += delta
	# (the pose eases in over the first second after a respawn: that is no move)
	_dr_stance = _dr_stance.lerp(moves, 1.0 - exp(-delta / (DRIVE_STANCE_T if _dr_age > 1.0 else 0.05)))
	var target := held + extra + (moves - _dr_stance) * DRIVE_MASS_REACH
	if not _bdrive or not _dr_ok:
		_dr_off = target
		_dr_vel = Vector3.ZERO
		_dr_ok = true
		_bdrive = true
		_dr_pump_y = 0.0
		_dr_pop_v = 0.0
		_dr_pump_prev = 0.0
		_dr_pump_rate = 0.0
		return extra
	if flipping != 0.0 or _flip_wait or spinning:
		# a flip or spin's rotation is still worked on the whole: its tucks and throws don't move
		# the mass yet (the body's mass comes to rest where it is, still pushing back as it stops)
		target = _dr_off
	var w := TAU * DRIVE_FREQ
	# (critically damped, semi-implicit: stable at any rate)
	var v := (_dr_vel + (target - _dr_off) * w * w * delta) / (1.0 + 2.0 * w * delta + w * w * delta * delta)
	var dv := (v - _dr_vel).limit_length(DRIVE_MAX_DV)
	_dr_vel += dv
	if _dr_pop_v > 0.0:
		# a pop: the ground pushes the body up through the straightening legs (nothing on the bike
		# yet; the body pulls it up as it slows over the bike, below)
		_dr_vel.y += _dr_pop_v
		_dr_pop_v = 0.0
	_dr_off += _dr_vel * delta
	# Touching down, the body sinking into its arms and legs is the ground stopping the bike, not a
	# push: the bike already stopped with the whole mass on it (pushing back here bounced it off
	# the landing). The rider's own pushes count again as the landing is soaked up.
	_dr_ground_t = _dr_ground_t + delta if since_ground < 0.08 else 0.0
	var active := 1.0 if since_ground >= 0.08 else smoothstep(0.15, 0.45, _dr_ground_t)
	# Automatic stance changes should not kick the bike in midair.
	if _coast_hop:
		active = 0.0
	_dr_imp -= frame.basis * dv * DRIVE_CORE_MASS * active
	# The arms and legs lift the body against gravity and the curve of the ground (moving the mass
	# is free here apart from gravity's share): in a dip the curve presses the rider into the bike,
	# so standing up there costs more than folding over a crest gives back, and that difference
	# is the speed pumping makes. It goes along the way the bike is going. The curve's press is
	# the bike's speed turning over the ground (both wheels down: a manual's pitching is no curve),
	# not the measured load: that one also rose with the rider's own push and made speed on flat.
	var up := frame.basis.y
	var v_lin := Vector3(linear_velocity.x, linear_velocity.y, linear_velocity.z)
	if grounded[0] and grounded[1] and v_lin.length() > 1.5:
		var curve := angular_velocity.cross(v_lin).dot(up)
		# (the pump push's own share counts DRIVE_PUMP_WORK times; every other move as the physics says)
		var extra_w := DRIVE_CORE_MASS * curve * (_dr_vel.y + _dr_pump_rate * (DRIVE_PUMP_WORK - 1.0)) * delta * active
		_dr_imp += v_lin.normalized() * clampf(extra_w / v_lin.length(), -3.0, 3.0)
	# (at the core's centre of mass: over the bottom bracket, the torso and head out over the bars)
	var core := h_rider_com + (h_rider_com - DRIVE_REST_COM) * (m_sys - DRIVE_CORE_MASS) / DRIVE_CORE_MASS
	_dr_at = frame * rider.transform.affine_inverse() * core + frame.basis * _dr_off
	if _drive_log and Engine.get_physics_frames() % _drive_log_every == 0:
		print("DRIVE t=%.2f kmh=%.1f off=%s v=%s J=%.1f lean=%.0f pitch=%.0f wheels=%d slide=%.2f thr=%.1f brk=%.1f steer=%.1f wt=%.2f" % [
			Engine.get_physics_frames() / 120.0, linear_velocity.length() * 3.6, str(_dr_off.snapped(Vector3.ONE * 0.01)),
			str(_dr_vel.snapped(Vector3.ONE * 0.01)), dv.length() * DRIVE_CORE_MASS, rad_to_deg(lean),
			rad_to_deg(asin(clampf(-global_basis.z.y, -1, 1))), int(grounded[0]) + 2 * int(grounded[1]), slide, in_throttle, in_brake, in_steer, weight])
	return extra


## Body drive off (crashed, frozen, grinding, the setting off): the body rides with the bike.
func _drive_off() -> void:
	_bdrive = false
	_dr_ok = false
	_dr_vel = Vector3.ZERO
	_dr_imp = Vector3.ZERO
	_dr_pop_v = 0.0
	_dr_man = 0.0
	_dr_arrive = 1.0


func _body_beta_offset(delta: float, frame: Transform3D, whip: float) -> Vector3:
	var airborne := since_ground > 0.08
	# hips lower and further forward than the normal riding position (knees and elbows bent), so the
	# arms and legs have room both ways: to stretch when the bike drops away and fold when it comes
	# up. In the old stance the hips sat over the rear tyre with the legs nearly straight: ~13 cm
	# of room in all, and over rollers the hips moved 1.1x as much as the bike (clips ~0.5x).
	var want := Vector3(0.0, -BB_SLACK, -BB_FWD)
	var v := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var speed := v.length()
	# ---- looking ahead. The raw reading steps as the probes cross bumps, so it is smoothed on its
	# own (~0.25 s) and held through short hops; it only fades out on a real jump.
	var look := Vector2.ZERO          # x: hips back (+) / forward, y: sink
	var look_ok := false
	if not airborne and speed > 2.0 and trick == 0:
		var dir := v / speed
		var p := global_position
		var ahead := clampf(speed * 0.3, 0.8, 6.0)
		var y0 := p.y
		var a0 := _bb_ground(p - dir * 0.7, y0)
		var a1 := _bb_ground(p + dir * 0.7, y0)
		var b0 := _bb_ground(p + dir * (ahead - 0.7), y0)
		var b1 := _bb_ground(p + dir * (ahead + 0.7), y0)
		if not (is_nan(a0) or is_nan(a1) or is_nan(b0) or is_nan(b1)):
			var slope_now := (a1 - a0) / 1.4
			var slope_ahead := (b1 - b0) / 1.4
			var change := clampf(slope_ahead - slope_now, -0.6, 0.6)
			# a lip: climbing now, the ground ahead falls away -> load up for the take-off
			var lip := smoothstep(0.15, 0.45, slope_now) * smoothstep(0.3, 0.7, slope_now - slope_ahead)
			look = Vector2(change * 0.20, maxf(change, 0.0) * 0.09 + 0.07 * lip)
			look_ok = true
	if look_ok:
		_bb_look = _bb_look.lerp(look, 1.0 - exp(-delta / 0.25))
	elif since_ground > 0.35 or speed <= 2.0 or trick != 0:
		_bb_look = _bb_look.lerp(Vector2.ZERO, 1.0 - exp(-delta / 0.3))
	var ahead_k := Movesets.body_value("ahead")
	want.z += _bb_look.x * ahead_k
	want.y -= _bb_look.y * ahead_k
	# ---- level head: the hips aim for a smoothed path of the seat's height (its up/down speed
	# averaged over ~0.3 s, so slopes are followed and only the bumps are left out), within limb
	# reach. The seat's speed comes from the rigid body (not differenced positions: those jitter).
	# Short hops over crests keep the path going; a real jump starts it again on landing.
	var seat_p := frame * rider.rest_pelvis()
	var seat := seat_p.y
	var seat_vy := (linear_velocity + angular_velocity.cross(seat_p - global_transform * center_of_mass)).y
	if not _bb_seat_ok or absf(_bb_hs - seat) > 2.0:
		_bb_hs = seat                  # first tick, respawn or teleport: start the path here
		_bb_vs = 0.0
	_bb_seat_ok = true
	if since_ground < 0.35 or _coast_hop:
		_bb_vs = lerpf(_bb_vs, clampf(seat_vy, -12.0, 12.0), 1.0 - exp(-delta / BB_PATH_T))
		_bb_hs += _bb_vs * delta
		_bb_hs = lerpf(_bb_hs, seat, 1.0 - exp(-delta / 1.2))    # no drift
		# (soft limits: a hard clamp makes a visible stop)
		var lv := (_bb_hs - seat) * Movesets.body_value("soak") * (1.0 - 0.85 * sit)      # (sat down, the hips go where the saddle goes)
		var most := Movesets.body_value("soak_reach")
		_bb_lv = most * tanh(lv / most)
	else:
		_bb_vs = 0.0                 # (not the falling speed: after landing the path would keep sinking)
		_bb_hs = seat
		_bb_lv = 0.0
	# ---- jumps: stand up as the wheels leave, bike up in the air, reach it down to land
	if airborne and not _bb_was_air and linear_velocity.y > 1.2 and not _coast_hop and not _manual_skip and _roller_time <= 0.0:
		_bb_lip = 0.22
	_bb_was_air = airborne
	_bb_lip = maxf(_bb_lip - delta, 0.0)
	var calm := 1.0 - smoothstep(0.1, 0.4, whip)      # whips and tricks keep their own pose
	if trick != 0 or spinning:
		calm = 0.0
	_bb_calm = lerpf(_bb_calm, calm, 1.0 - exp(-delta / 0.15))
	var jump := Vector3.ZERO
	if _bb_lip > 0.0:
		jump.y = BB_SLACK - 0.02
	elif airborne and since_ground > 0.25 and not _coast_hop and not _manual_skip and _roller_time <= 0.0:
		# (straight airs in the clips: standing fairly tall over the bike, knees only a little bent;
		# the old -0.09 under the slack had the hips 21 cm down, a crouch. User 2026-12-20.)
		if _landing_soon():
			jump = Vector3(0.0, BB_SLACK + 0.01, BB_FWD + 0.03)   # reach the bike down to meet the ground (room to soak it)
		else:
			jump = Vector3(0.0, BB_SLACK - 0.05, BB_FWD)   # tall, the bike just pulled up under you
		# (in the air the hips go back to where the air poses were made: the forward stance is
		# for the ground)
	want += jump * _bb_calm
	# ---- small drifts (a few slow sines each, so it never repeats visibly)
	_bb_t += delta
	var t := _bb_t
	var live := 0.6 + 0.4 * smoothstep(1.0, 8.0, speed)
	want += Vector3(sin(t * 1.3) * 0.005 + sin(t * 2.3 + 1.0) * 0.003,
		sin(t * 1.7 + 2.0) * 0.006 + sin(t * 2.9) * 0.003,
		sin(t * 1.1 + 0.5) * 0.007 + sin(t * 2.1 + 2.5) * 0.003) * live
	# ---- the hips follow `want` through a critically damped spring (a plain lerp starts every move
	# at full speed: that reads as a twitch), quicker for the stand-up off a lip
	var w := TAU * (3.2 if _bb_lip > 0.0 else 2.2)
	var wy := TAU * 3.5
	var acc := (want - _bb_off) * w * w - _bb_off_v * 2.0 * w
	acc.y = (want.y - _bb_off.y) * wy * wy - _bb_off_v.y * 2.0 * wy
	# the soak's share of the hips, through the same spring (passive: see _drive_step)
	var soak_w := TAU * Movesets.body_value("soak_speed")
	_bb_lv_v += ((_bb_lv - _bb_lv_f) * soak_w * soak_w - _bb_lv_v * 2.0 * soak_w) * delta
	_bb_lv_f += _bb_lv_v * delta
	_bb_off_v += acc * delta
	_bb_off += _bb_off_v * delta
	# ---- the chest goes with the legs: folding down tips it forward over the bars, stretching
	# out lifts it, hips back lowers it toward the bars (a body that only slides up and down reads as a piston),
	# plus a slow drift of its own
	var lowered := _bb_off.y + _bb_lv_f + BB_SLACK
	_bb_sway = Vector3(lowered * 0.4 - (_bb_off.z) * 0.6,
		sin(t * 0.9 + 1.9) * 0.025 + sin(t * 1.7) * 0.01,
		sin(t * 1.3 + 0.3) * 0.012) 
	_bb_sway.y *= live * _bb_calm
	_bb_sway.z *= live * _bb_calm
	_bb_sway.x = clampf(_bb_sway.x, -0.28, 0.2) * _bb_calm + (sin(t * 1.0 + 0.7) * 0.02 + sin(t * 2.3) * 0.008) * live * _bb_calm
	return _bb_off + Vector3.UP * _bb_lv_f

## Ground height under a point (ray down from above y; NAN if nothing there).
func _bb_ground(at: Vector3, y: float) -> float:
	_bb_ray.from = Vector3(at.x, y + 2.5, at.z)
	_bb_ray.to = Vector3(at.x, y - 6.0, at.z)
	_bb_ray.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(_bb_ray)
	return NAN if hit.is_empty() else float((hit["position"] as Vector3).y)

var _bb_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)
## Body movement stance and soaking, tuned on cmp_rollers against the clips (2026-12-20): hips
## 0.75x the bike's up and down (was 1.12x, clips ~0.5x), head 0.95x (1.05x), limbs working over
## 19 cm (8 cm, clips 25-35). (0.68x while the soak still counted as pushes: that tipped
## pedalled wheelies over, see _drive_step.) 20 cm forward gave 0.65x but sat the rider on the saddle; 8 cm
## only 0.85x. Quicker soaking (5 Hz) got the hips to 0.6x but the body's moves then lifted the
## front over the rollers. Coasting speed over rollers is unchanged (no free speed).
const BB_SLACK := 0.24         # m the hips sit below the riding position (was 0.12; 0.17 cost a third of the soak)
const BB_FWD := 0.16           # m further forward: off the rear tyre, toward the bottom bracket
# (how much of a bump the arms and legs soak up, how far and how quickly: Movesets.BODY "soak" 1.0 (was
# 0.75), "soak_reach" 0.3 m most off the stance either way (was 0.16 / 0.14), "soak_speed" 3.5 Hz)
const BB_PATH_T := 1.0         # s the hips' level path averages the seat's up / down speed over (was 0.3)
var _bb_vs := 0.0
var _bb_lv := 0.0             # the level path's share of the hips' target (m, up)
var _bb_lv_f := 0.0           # ... as the hips have followed it
var _bb_lv_v := 0.0
var _bb_seat_ok := false
var _bb_hs := 0.0
var _bb_off := Vector3.ZERO
var _bb_off_v := Vector3.ZERO
var _bb_look := Vector2.ZERO
var _bb_calm := 1.0
var _bb_sway := Vector3.ZERO
var _bb_t := 0.0
var _bb_lip := 0.0
var _bb_was_air := false


## Pose rotation relative to the bike (euler YXZ: x chest, y hip twist, z lay-over roll).
## side: which way the bike is laid over (sign of lean).
static func _pose_rel(p: Dictionary, side: float) -> Vector3:
	# whips (lay-over up to ~45 deg): the body un-rolls a little more than the pose says, so the
	# chest stays up while the bike lies flat under it (reference clips). Tables (70) unchanged.
	var lay := float(p["lay_over"])
	lay += WHIP_BODY_UNROLL * (1.0 - smoothstep(45.0, 65.0, lay)) * smoothstep(10.0, 35.0, lay)
	return Vector3(deg_to_rad(float(p["chest"])), deg_to_rad(float(p["hip_twist"])),
		side * deg_to_rad(lay))


## Pelvis offset of a pose in bike space: hang (side), lower (down), fwd (back +) along body_rel
## (the body's orientation relative to the bike, without the chest bend).
static func _pose_offset(p: Dictionary, body_rel: Basis) -> Vector3:
	var e := body_rel.get_euler(EULER_ORDER_YXZ)
	var upright := Basis(Vector3.BACK, e.z) * Basis(Vector3.UP, e.y)
	return upright * Vector3(float(p["hang"]), -float(p["lower"]), float(p["fwd"]))


## Which pose context the rider is in: ground, preload, landing, air, air_land, tuck.
func _body_pose_state() -> String:
	var airborne := since_ground > 0.08 and not _coast_hop
	if not airborne and _air_preload() and grounded[0] and not grounded[1] and fwd_speed > 4.0 			and absf(in_whip) > 0.2:
		airborne = true     # Preload: whip positions begin as the front wheel leaves
	if airborne:
		if in_pop or in_tuck:
			return "tuck"
		return "air_land" if _landing_soon() else "air"
	if in_pop or in_tuck:
		return "preload"
	if _landing_crouch > 0.3:
		return "landing"
	return "ground"


## Seconds of flight ahead the rider starts reaching for the landing (ABOUT TO LAND pose).
const LAND_REACH_TIME := 0.35
const LAND_LOOK_TIME := 0.8          # s of the flight ahead searched for the landing (body movement setting)
const LAND_NOSE_PAST := 8.0          # deg the nose may point below the landing slope (body movement setting)


## The ground the flight comes down on within LAND_LOOK_TIME (its normal; zero if none found).
func _landing_normal(space: PhysicsDirectSpaceState3D, from: Vector3, v: Vector3) -> Vector3:
	if v.y > 1.0 or since_ground < 0.1:
		return Vector3.ZERO
	var g := air_gravity(v.y)
	var prev := from
	for i in 4:
		var t := LAND_LOOK_TIME * float(i + 1) / 4.0
		var p := from + v * t + Vector3(0.0, -0.5 * g * t * t - 0.6, 0.0)
		_land_ray.from = prev
		_land_ray.to = p
		_land_ray.exclude = [get_rid()]
		var hit := space.intersect_ray(_land_ray)
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			return n if n.y > 0.3 else Vector3.ZERO
		prev = p
	return Vector3.ZERO

var _land_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)

## Coming down and the ground is less than LAND_REACH_TIME of flight away: one ray along the fall
## from the bike to where it will be then (plus the wheels' reach below the frame). Called from
## _physics_process, so the physics space can be read.
func _landing_soon() -> bool:
	if linear_velocity.y > -0.5 or since_ground < 0.15:
		return false
	var t := LAND_REACH_TIME
	var from := global_position
	var to := from + linear_velocity * t + Vector3(0.0, -0.5 * air_gravity(linear_velocity.y) * t * t - 0.6, 0.0)
	_reach_ray.from = from
	_reach_ray.to = to
	_reach_ray.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_ray(_reach_ray).is_empty()

var _reach_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, 1)


func _update_pose_target(delta: float) -> void:
	var pitch_in := lean_input() - (weight if weight_shift and since_ground < 0.08 else 0.0)
	if body_throw and since_ground < 0.08:
		pitch_in = clampf(lean_input() - in_weight, -1.0, 1.0)
	if flipping != 0.0 or _flip_wait:
		pitch_in = flipping
	elif in_wheelie():
		pitch_in = maxf(pitch_in, 0.0)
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
	if state == "ground":
		target = _ride_body_layers(target, delta)
	if _spin_vis > 0.02 and not state.begins_with("fp_") and since_ground > 0.08:
		# a 360: pulled in over the bike, chest up so the shoulders can turn, inside knee open
		target = target.duplicate()
		var tuck := {"lower": 0.15, "fwd": 0.05, "chest": -20.0, "elbow_out_l": 34.0, "elbow_out_r": 34.0,
			"knee_out_l": 34.0 if _spin_dir > 0.0 else 4.0, "knee_out_r": 4.0 if _spin_dir > 0.0 else 34.0}
		for key: String in tuck:
			target[key] = lerpf(float(target.get(key, 0.0)), float(tuck[key]), _spin_vis)
	if not state.begins_with("fp_") and trick_pose_free():
		target = _beta_pose_layer(target, state)
	var trim := _air_trim()
	if trim != 0.0 and state in ["air", "tuck", "air_land"]:
		target = target.duplicate()
		if trim > 0.0:
			# Shorten reach to the grips as the front wheel rises.
			target["fwd"] -= 0.18 * trim
			target["chest"] -= 18.0 * trim
			target["lower"] -= 0.20 * trim
		else:
			# Bend the knees with both feet still on the pedals.
			target["fwd"] -= 0.095 * trim
			target["lower"] -= 0.12 * trim
			target["knee_out_l"] -= 6.0 * trim
			target["knee_out_r"] -= 6.0 * trim
	if not state.begins_with("fp_"):
		target = _my_body(target)
	var k := 1.0 - exp(-9.0 * Movesets.style_value("snap") * delta)
	# Track the arm/leg pose with the same response as the rest of the rider.
	if trim * _rider_pull <= 0.0:
		_pull_start = asin(clampf(-global_basis.z.y, -1.0, 1.0))
		_rider_pull = 0.0
	_rider_pull = lerpf(_rider_pull, trim, k)
	_air_reach = move_toward(_air_reach, _rider_pull, delta * 8.0)
	for key: String in target:
		body_pose[key] = lerpf(float(body_pose.get(key, 0.0)), float(target[key]), k)


## Body movement (beta), from the reference clips side by side with ours (2026-12-19): the rider
## rides LOW and FORWARD (hips down, chest flat over the bars, head out past the stem, elbows and
## knees wide), tucks the bike right up under them in the air and reaches it down to land with long
## legs. Added on top of the pose (stick, carve, berm layers keep working).
const BETA_POSE := {
	# side-on clip frames: hips HIGH and back, hinged at the hips so the back is nearly flat, arms
	# long down to the bars, head above and a little ahead of them (not low: that put it through
	# the bars in a crouch)
	# (tech clips side by side, 2026-12-20: chest about 45 deg, head up behind the stem; -13 laid it
	# flat. -5 looked closest but its weight back let a landing with a whip still held ride away.
	# -6, user 2026-12-20: at -9 the arms read just too folded, elbows 85 deg; -6 opens them to
	# 91 and whip_held_landing still throws the rider.)
	"ground": {"lower": -0.13, "fwd": 0.13, "chest": -6.0, "elbow_out": 10.0, "knee_out": 8.0},
	"preload": {"lower": -0.04, "fwd": 0.05, "chest": -8.0, "elbow_out": 10.0, "knee_out": 8.0},
	"landing": {"lower": -0.04, "fwd": 0.05, "chest": -8.0, "elbow_out": 10.0, "knee_out": 8.0},
	"air": {"lower": 0.14, "chest": 10.0, "elbow_out": 14.0, "knee_out": 18.0},
	"tuck": {"lower": 0.08, "chest": 8.0, "elbow_out": 10.0, "knee_out": 16.0},
	"air_land": {"lower": -0.10, "chest": 4.0, "elbow_out": 6.0, "knee_out": 2.0},
}
func _beta_pose_layer(target: Dictionary, state: String) -> Dictionary:
	var add: Dictionary = BETA_POSE.get(state, {})
	if add.is_empty():
		return target
	var out := target.duplicate()
	# whips / tables already have their own body: the tuck stays out of them
	var plain := 1.0 - smoothstep(0.15, 0.5, absf(_pose_stick.x))
	for key: String in add:
		var v: float = float(add[key]) * (plain if state in ["air", "tuck", "air_land"] else 1.0)
		if key == "elbow_out" or key == "knee_out":
			for side: String in ["_l", "_r"]:
				out[key + side] = float(out.get(key + side, 0.0)) + v
		else:
			out[key] = float(out.get(key, 0.0)) + v
	return out


## Your own body on top of whatever pose it is (the tweak menu: Movesets.BODY).
static func _my_body(pose: Dictionary) -> Dictionary:
	if not Movesets.body_shifts:
		return pose
	var out := pose.duplicate()
	for e: Array in [["lower", "hips_up", -1.0], ["fwd", "hips_fwd", -1.0], ["hang", "hips_side", 1.0], ["hip_twist", "hips_twist", -1.0],
			["chest", "chest", 1.0], ["elbow_out_l", "elbow_l", 1.0], ["elbow_out_r", "elbow_r", 1.0],
			["knee_out_l", "knee_l", 1.0], ["knee_out_r", "knee_r", 1.0]]:
		out[e[0]] = float(out.get(e[0], 0.0)) + float(e[2]) * Movesets.body_value(e[1])
	return out


## Let go of a held pop without popping (Flick to hop, cancelled).
func cancel_pop() -> void:
	load_t = 0.0
	_pop_was = false


func trick_pose_free() -> bool:
	return _spin_vis < 0.05


## Reference clips (findings 11, 13, 14, 17, 18, user 2026-12-18): how the rider's body works the
## bike on the ground, layered on the ground pose. Drawing only: none of it changes the handling.
##  - hard turn: hips pushed to the OUTSIDE, the bike tipped further under the rider than the body
##  - berms: lower the harder the turn loads up, then a moment taller on the way out
##  - steep descents: hips back behind the saddle, chest up; on the flat a touch forward
##  - rollers: pushed down into the back side as the nose drops, extended up the face
##  - no look-only knee / foot changes here (item 12 left out by the user)
const BODY_HIPS_OUT := 0.07        # m the hips hang to the outside of a hard turn
const BODY_TIP_UNDER := 14.0       # deg the bike lies under the rider past the body's own lean
const BODY_BERM_LOW := 0.13        # m lower at ~1.5 g of turn
const BODY_EXIT_RISE := 0.06       # m taller for a moment coming out of a loaded turn
const BODY_STEEP_BACK := 0.15      # m hips back on a steep descent
const BODY_FLAT_FWD := 0.03        # m forward on the flat
const BODY_PUMP := 0.07            # m down into the back side of a roller (up on its face)
const HEAD_LEAD := 0.55            # s ahead the head looks round a turn
var _turn_vis := 0.0
var _lead_frame := -1
var _lead := 0.0
var _lead_heading := 0.0
var _lead_rate := 0.0


## How far (rad, + = left) the eyes lead round the turn: from how fast the path itself is curving
## (the heading of the bike's travel), smoothed over ~0.25 s. The bike's own yaw rate and the raw
## steer key jumped on every bump and every key tap, and the old code turned the head pose to the
## outside of the turn while the eyes went inside (2026-12-18 user: "weird and wrong").
func head_lead(delta: float) -> float:
	var frame := Engine.get_process_frames()
	if frame == _lead_frame:
		return _lead
	_lead_frame = frame
	var v := linear_velocity
	var flat := Vector2(-v.x, -v.z)
	if flat.length() < 1.5 or delta <= 0.0:
		_lead_rate = 0.0
		_lead = lerpf(_lead, 0.0, 1.0 - exp(-4.0 * delta))
		if flat.length() > 0.1:
			_lead_heading = atan2(flat.x, flat.y)
		return _lead
	var h := atan2(flat.x, flat.y)        # grows turning left
	var rate := wrapf(h - _lead_heading, -PI, PI) / delta
	_lead_heading = h
	if since_ground > 0.08 or spinning:
		rate = 0.0
	_lead_rate = lerpf(_lead_rate, clampf(rate, -3.0, 3.0), 1.0 - exp(-delta / 0.25))
	# (body beta: looks further round the turn, earlier)
	var want := clampf(_lead_rate * HEAD_LEAD * Movesets.body_value("turn_look") * 1.35, -0.9, 0.9) * smoothstep(2.0, 5.0, fwd_speed)
	_lead = lerpf(_lead, want, 1.0 - exp(-8.0 * delta))
	return _lead
var _exit_rise := 0.0
var _pump_vis := 0.0


func _ride_body_layers(target: Dictionary, delta: float) -> Dictionary:
	var t := target.duplicate()
	var side := signf(lean)
	var turn := smoothstep(0.15, 0.5, absf(lean)) * smoothstep(3.0, 7.0, fwd_speed)
	# hips out, bike under
	t["hang"] = lerpf(float(t.get("hang", 0.0)), -side * BODY_HIPS_OUT * Movesets.body_value("turn_hips"), turn * 0.85)
	t["lay_over"] = float(t.get("lay_over", 0.0)) + BODY_TIP_UNDER * Movesets.body_value("turn_tip") * turn
	# berms: crouch with the turn's load, stand up as it lets go
	var on_ground: bool = grounded[0] or grounded[1]
	var g_lat := absf(fwd_speed * angular_velocity.y) / 9.8 if on_ground else 0.0
	var was := _turn_vis
	_turn_vis = lerpf(_turn_vis, smoothstep(0.35, 1.5, g_lat), 1.0 - exp(-6.0 * delta))
	var letting_go := clampf((was - _turn_vis) / maxf(delta, 0.001) / 1.5, 0.0, 1.0)
	_exit_rise = maxf(_exit_rise * exp(-2.5 * delta), letting_go)
	var lower := float(t.get("lower", 0.0)) + (BODY_BERM_LOW * _turn_vis - BODY_EXIT_RISE * _exit_rise) * Movesets.body_value("berm_low")
	# slope: nose-down pitch puts the weight back
	var down := asin(clampf(global_basis.z.y, -1.0, 1.0))
	var steep := smoothstep(0.10, 0.38, down)
	var flat := 1.0 - smoothstep(0.03, 0.12, absf(down))
	t["fwd"] = float(t.get("fwd", 0.0)) + BODY_STEEP_BACK * Movesets.body_value("steep_back") * steep - BODY_FLAT_FWD * flat
	t["chest"] = float(t.get("chest", 0.0)) + 10.0 * steep
	# rollers: the nose dropping (back side) pushes the body down, rising (face) lets it up
	var pump := 0.0
	if grounded[0] and grounded[1]:
		pump = clampf(-angular_velocity.dot(global_basis.x) / 1.2, -1.0, 1.0) * smoothstep(3.0, 6.0, fwd_speed)
	_pump_vis = lerpf(_pump_vis, pump, 1.0 - exp(-10.0 * delta))
	t["lower"] = lower + BODY_PUMP * Movesets.body_value("rollers") * _pump_vis
	# head round the turn (when the head isn't aimed by the gaze: see _update_gaze)
	# head_turn: + = left (RiderSkin), as is head_lead()
	t["head_turn"] = float(t.get("head_turn", 0.0)) + rad_to_deg(head_lead(delta)) * 0.5
	return t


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
	_reset_motion()
	rider.stance_shift = Vector3.ZERO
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
	preview_trick(0)
	_preview_id = ""
	freeze = _preview_freeze
	_pose_target = {}                      # (worked out afresh: not left in the pose that was shown)
	_rider_body = RiderBody.new()
	_body_frame_ok = false


func is_previewing() -> bool:
	return _preview_id != ""


func _update_preview() -> void:
	_take_tweaks()                         # (how far the feet reach, before the hips are placed)
	var p := _my_body(BodyPoses.pose(_preview_id))
	body_pose = p
	_pose_target = p.duplicate()           # (its own copy: shared, the body layers pile up on it every tick)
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


var _tweaks_rev := -1                # (Movesets.body_rev the rider last took)
func _take_tweaks() -> void:
	if _tweaks_rev != Movesets.body_rev:
		_tweaks_rev = Movesets.body_rev
		rider.take_tweaks()


# Solve the air stance against the actual pedals and grips before limb IK.
func _pose_air_reach(rest: Vector3) -> void:
	var w := smoothstep(0.0, 0.94, absf(_air_reach))
	if w <= 0.0 or not rider.trick.is_empty() or is_crashed:
		return
	var left := rider._foot(-1.0)
	var right := rider._foot(1.0)
	var hips := (left + right) * 0.5
	var torso := rider._torso_dir(Basis.IDENTITY)
	var tilt := atan2(-torso.z, torso.y)
	var angle := deg_to_rad(89.0)
	if _air_reach > 0.0:
		# Stand tall over the cranks. The perpendicular bisector keeps both legs long.
		var axle := Vector3(0, right.y - left.y, right.z - left.z)
		var rise := Vector3(0, axle.z, -axle.y).normalized()
		if rise.y < 0.0:
			rise = -rise
		if rise.y < 0.96:
			rise = Vector3.UP
		var length := rider.L_TH + rider.L_SH - 0.016
		hips += rise * sqrt(maxf(0.0, length * length - axle.length_squared() * 0.25 - 0.0009))
	else:
		# Compress at the knees and open the elbows to just short of full reach.
		hips += Vector3(0, 0.52, 0.17)
		hips = rider.clear_bike(hips, Basis.IDENTITY)
		var grip := rider._grip(1.0)
		var arm := rider.L_UA + rider.L_FA + rider.GRIP_PALM - 0.022
		var offset := grip - hips - Vector3.RIGHT * 0.19
		var trunk := rider.L_TORSO - 0.06
		var radius := maxf(Vector2(offset.y, offset.z).length(), 0.001)
		var cosine := (offset.length_squared() + trunk * trunk - arm * arm) / (2.0 * radius * trunk)
		angle = atan2(-offset.z, offset.y) - acos(clampf(cosine, -1.0, 1.0))
	rider.body_offset = rider.body_offset.lerp(hips - rest, w)
	rider.body_basis = rider.body_basis.slerp(Basis(Vector3.RIGHT, tilt - angle), w)


# Render after the simulated body and before limb IK. Never feed these offsets
# back into the centre of mass, pedal stroke, or the authored pose.
var mtb_motion := 1.0
var mx_motion := 1.0
var _corner_weight := 0.0
var _leg_load := 0.0
var _chest_load := 0.0
var _flight_fold := 0.0
var _pedal_drop := 0.0
var _stance_pitch := 0.0


func _reset_motion() -> void:
	_clear_whip_animation()
	_reset_stance()


func _reset_stance() -> void:
	_corner_weight = 0.0
	_leg_load = 0.0
	_chest_load = 0.0
	_flight_fold = 0.0
	_pedal_drop = 0.0
	_stance_pitch = 0.0
	if rider:
		rider.stance_basis = Basis.IDENTITY


func _rider_motion(delta: float, airborne: bool, onboard: bool) -> void:
	var mx := not moto.is_empty()
	var amount := mx_motion if mx else mtb_motion
	if onboard or is_crashed or amount <= 0.0 or body_pose.is_empty():
		_reset_stance()
		return
	var drive := smoothstep(1.0, 6.0, fwd_speed)
	var weight := amount * drive * (1.0 - clampf(rider._trick_w(), 0.0, 1.0)) * (1.0 - rider.seat)
	var turn := 0.0
	var pressure := 0.0
	if not airborne and not grinding:
		turn = signf(lean) * smoothstep(0.12, 0.64, absf(lean))
		var travel := suspension_travel()
		pressure = maxf(_landing_crouch, smoothstep(0.32, 0.88, maxf(travel.x, travel.y)))
		if in_pop or in_tuck:
			pressure = maxf(pressure, 0.8)
	if mx and sit > 0.0:                 # (sat down at a standstill too)
		weight = lerpf(weight, amount * (1.0 - clampf(rider._trick_w(), 0.0, 1.0)), sit)
	# Legs follow the hit first. The upper body settles later and recovers
	# more slowly, so the bike can move underneath the rider over rollers.
	_corner_weight = lerpf(_corner_weight, turn, 1.0 - exp(-11.0 * delta))
	_leg_load = lerpf(_leg_load, pressure, 1.0 - exp(-(32.0 if pressure > _leg_load else 8.0) * delta))
	_chest_load = lerpf(_chest_load, _leg_load, 1.0 - exp(-10.0 * delta))
	var fold := 0.0
	if airborne and _pose_state != "air_land":
		fold = smoothstep(0.08, 0.24, since_ground)
	_flight_fold = lerpf(_flight_fold, fold, 1.0 - exp(-14.0 * delta))
	var corner := absf(_corner_weight)
	var pel := rider.rest_pelvis() + (rider.body_offset if rider.body_on else Vector3.ZERO)
	var shift := Vector3.ZERO
	# The pose editor and body simulation can already have bent the back
	# deeply. Aim for a back angle on the ground instead of doubling it.
	var torso := rider._torso_dir(rider.upper_basis())
	var bend := rad_to_deg(atan2(-torso.z, torso.y))
	var pitch := 0.0
	var guide := lerpf(0.65, 1.0, corner) * (1.0 - clampf(absf(rider.lean_fb), 0.0, 1.0))
	if airborne or _pose_state == "air_land":
		guide = 0.0
	if mx:
		# Stand tall on the pegs, then slide to the low point by the tank.
		# Target the seat instead of adding to the motor's acceleration lean.
		# Without the Sit button they stay just off the saddle in a turn.
		var low := lerpf(0.70, 0.78, 1.0 - sit)
		shift.y = lerpf(0.085, low - pel.y, corner) - 0.12 * _leg_load - 0.06 * _flight_fold
		shift.z = (0.20 - pel.z) * corner + 0.05 * _leg_load + 0.055 * _flight_fold
		pitch = lerpf(6.0 * _flight_fold, bend - (43.0 - 6.0 * corner), guide) - 9.0 * _chest_load
		if sit > 0.001:
			# Sat down: on the saddle, further up it the harder the turn, back straighter.
			# (the drive already brought part of the way down; this is where they end up)
			var k := smoothstep(0.0, 1.0, sit)
			var at := lerpf(0.24, 0.10, corner)
			shift.y = lerpf(shift.y, rider.saddle_top(at) + Rider.SEAT_CLEAR - 0.015 - pel.y, k)
			shift.z = lerpf(shift.z, at - pel.z, k)
			pitch = lerpf(pitch, bend - lerpf(24.0, 30.0, corner) - 3.0 * _chest_load, k)
	else:
		# Hinge at the hips. Bring the knees up through flight and open
		# them again as the landing pose reaches down for the dirt.
		shift.y = -0.035 - 0.04 * corner - 0.095 * _leg_load - 0.085 * _flight_fold
		shift.z = lerpf(0.015, 0.43 - pel.z, corner) + 0.055 * _leg_load - 0.075 * _flight_fold
		pitch = lerpf(5.0 * _flight_fold, bend - (48.0 + 6.0 * corner), guide) - 7.0 * _chest_load
		# Drop the outside pedal from either leading foot. Fade out as
		# pedalling resumes, without changing the physical crank phase.
		var coast := 1.0 - smoothstep(0.01, 0.15, in_throttle)
		var drop := -cos(_crank) * _corner_weight * coast * deg_to_rad(56.0)
		_pedal_drop = lerpf(_pedal_drop, drop, 1.0 - exp(-14.0 * delta))
		rider.crank += _pedal_drop * weight
	# Keep the hips outside and point the shoulders through the exit.
	shift.x = -_corner_weight * (0.045 if mx else 0.085) - pel.x * corner * 0.65
	rider.stance_shift += shift * weight
	# Ease out of the ground correction as the wheels leave the lip.
	_stance_pitch = lerpf(_stance_pitch, clampf(pitch, -22.0, 44.0), 1.0 - exp(-20.0 * delta))
	var side := _corner_weight * weight
	rider.stance_basis = Basis(Vector3.BACK, deg_to_rad(16.0 if mx else 12.0) * side) \
		* Basis(Vector3.UP, deg_to_rad(-7.0) * side) * Basis(Vector3.RIGHT, deg_to_rad(_stance_pitch) * weight)
	var inside := Vector2(maxf(-side, 0.0), maxf(side, 0.0))
	rider.elbow_out += Vector2.ONE * weight * ((18.0 if mx else 13.0) + 9.0 * _chest_load) + Vector2(inside.y, inside.x) * 10.0
	rider.knee_out += inside * (19.0 if mx else 10.0) + Vector2.ONE * weight * (6.0 * _leg_load + 8.0 * _flight_fold)


# Optional visual layer. The shoulders respond to the push immediately, while
# the hips follow the bike a beat later. Signed filters also handle reversals.
var whip_animation := false
var _whip_shoulders := 0.0
var _whip_hips := 0.0
var _whip_twist := 0.0
var _whip_focus := 0.0


func _clear_whip_animation() -> void:
	_whip_shoulders = 0.0
	_whip_hips = 0.0
	_whip_twist = 0.0
	_whip_focus = 0.0


func _animate_whip(delta: float, airborne: bool, onboard: bool, upright: float) -> void:
	if not whip_animation or onboard or is_crashed or spinning or flipping != 0.0 or body_pose.is_empty():
		_clear_whip_animation()
		return
	var mx := not moto.is_empty()
	var push := clampf(in_whip + in_rear_whip, -1.0, 1.0)
	var load_lip := not airborne and in_pop and fwd_speed > 3.0 and _landing_crouch < 0.1
	var reach := _pose_state == "air_land"
	var target := push * 0.35 if load_lip else 0.0
	if airborne:
		target = push * upright * (0.28 if reach else 1.0)
	var rate := 15.0 if mx else 22.0
	_whip_shoulders = lerpf(_whip_shoulders, target, 1.0 - exp(-rate * delta))
	_whip_hips = lerpf(_whip_hips, _whip_shoulders, 1.0 - exp(-rate * 0.52 * delta))
	# Front and rear whips can yaw in opposite directions. Turn toward the
	# flight path using actual yaw, easing out as the bike comes back in line.
	var aim := clampf(-yaw_off, -0.95, 0.95) * absf(_whip_shoulders) if airborne else 0.0
	_whip_twist = lerpf(_whip_twist, aim, 1.0 - exp(-rate * delta))
	var blend := 1.0 - clampf(rider._trick_w(), 0.0, 1.0)
	var upper := _whip_shoulders * blend
	var hips := _whip_hips * blend
	_whip_focus = maxf(absf(upper), absf(hips))
	if _whip_focus < 0.001:
		return
	var lag := upper - hips
	# Load the pushing side, then let the frame swing out underneath.
	var shift := lag * 0.065 - hips * (0.065 if mx else 0.105)
	var rise := absf(hips) * (0.035 if mx else 0.065) - absf(lag) * 0.075
	if not airborne:
		rise -= _landing_crouch * absf(hips) * 0.12
	rider.stance_shift += Vector3(shift, rise, absf(hips) * (-0.025 if mx else -0.045))
	var roll := upper * deg_to_rad(9.0 if mx else 15.0)
	var turn := _whip_twist * blend * (0.62 if mx else 0.46) - lag * deg_to_rad(16.0)
	rider.stance_basis = Basis(Vector3.BACK, roll) * Basis(Vector3.UP, turn) * rider.stance_basis
	var inside := Vector2(maxf(-upper, 0.0), maxf(upper, 0.0))
	rider.elbow_out += inside * 17.0 - Vector2(inside.y, inside.x) * 6.0
	var knee := Vector2(maxf(-hips, 0.0), maxf(hips, 0.0))
	rider.knee_out += knee * (-10.0 if mx else 12.0) - Vector2(knee.y, knee.x) * 4.0


func _ride_stance(delta: float) -> void:
	if is_crashed or freeze or (brake_shift <= 0.0 and limb_soak <= 0.0):
		_brace = 0.0
		_absorb = 0.0
		rider.stance_shift = Vector3.ZERO
		return
	var brake := 0.0
	var compression := 0.0
	if grounded[0] or grounded[1]:
		brake = brake_level() * smoothstep(0.8, 6.0, speed) * brake_shift
		var travel := suspension_travel()
		var loaded := smoothstep(0.35, 0.9, maxf(travel.x, travel.y))
		compression = maxf(loaded, contact_roughness * 0.85) * limb_soak
	_brace = lerpf(_brace, brake, 1.0 - exp(-8.0 * delta))
	_absorb = lerpf(_absorb, compression, 1.0 - exp(-(24.0 if compression > _absorb else 7.0) * delta))
	rider.stance_shift = Vector3(0.0, -0.038 * _brace - 0.085 * _absorb, 0.11 * _brace)
	if not body_pose.is_empty():
		rider.elbow_out += Vector2.ONE * (9.0 * _absorb + 4.0 * _brace)
		rider.knee_out += Vector2.ONE * (6.0 * _absorb)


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
		# (drawn only: nothing in the physics reads rider.body_offset / body_basis)
		rider.body_offset += Vector3(_vis_stick_x * STICK_HIPS_VIS - _ws_side * _ws * WHIP_START_CENTER, _ws * WHIP_START_LEGS, 0.0)
		if _drive_lean > 0.0:            # (a motor's shove: hips forward and down, against it)
			rider.body_offset += Vector3(0.0, -0.05, -0.24) * smoothstep(0.0, 1.0, _drive_lean) * clampf(1.0 - fwd_speed / 45.0, 0.3, 1.0)
		rider.body_basis = Basis(Vector3.UP, -_ws_side * _ws * deg_to_rad(WHIP_START_TWIST)) \
			* Basis(Vector3.FORWARD, _vis_stick_x * STICK_LEAN_VIS - _ws_side * _ws * WHIP_START_ROLL) * rider.body_basis
		_pose_air_reach(rest)
	else:
		rider.body_lean = _vis_body_lean + _vis_stick_x * STICK_LEAN_VIS
	if not body_pose.is_empty():
		rider.knee_out = Vector2(float(body_pose["knee_out_l"]), float(body_pose["knee_out_r"]))
		rider.elbow_out = Vector2(float(body_pose["elbow_out_l"]), float(body_pose["elbow_out_r"]))
		rider.head_turn = float(body_pose["head_turn"])
	_take_tweaks()
	if not body_pose.is_empty() and _ws > 0.001 and absf(_vis_bars_add) > 0.001:
		# the arm pulling its grip back lifts its elbow out (+z is back in the rider's frame)
		var pull := -1.0 if rider._grip(-1.0).z > rider._grip(1.0).z else 1.0
		if pull < 0.0:
			rider.elbow_out.x += WHIP_START_ELBOW * _ws
		else:
			rider.elbow_out.y += WHIP_START_ELBOW * _ws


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
			qv.y -= air_gravity(qv.y) * 0.05
			q += qv * 0.05
			t += 0.05
			if q.y < _ground_at(q, xf.origin.y) + 0.4:
				break
		var land_dir := Vector3(qv.x, 0.0, qv.z)
		land_dir = land_dir.normalized() if land_dir.length() > 1.0 else dir
		p = q + land_dir * clampf(speed * 0.4, 2.0, 8.0)
		p.y = _ground_at(p, q.y) + 0.3
		if spinning and not _spin_done and _spin_left > deg_to_rad(SPIN_LOOK):
			# the landing is still behind: look round over the leading shoulder, toward where it
			# will come into view, dropping to it as it does
			var nose := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z)
			if nose.length_squared() > 0.01:
				var eye := xf.origin + Vector3.UP * 1.2
				var ahead := nose.normalized().rotated(Vector3.UP, _spin_dir * deg_to_rad(SPIN_LOOK))
				var land := p - eye
				var dist := maxf(Vector2(land.x, land.z).length(), 4.0)
				var fall := lerpf(clampf(land.y, -dist, 0.0), -0.3 * dist, smoothstep(deg_to_rad(SPIN_LOOK), deg_to_rad(SPIN_LOOK + 60.0), _spin_left))
				p = eye + ahead * dist + Vector3.UP * fall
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
	if trick != 0 and Tricks.info(trick)["id"] == "barspin":
		# eyes on the bars until they're caught
		var bars := get_global_transform_interpolated() * (rig["grip"] as Vector3) - head
		want = want.normalized().slerp(bars.normalized(), 0.7 * float(_trick_vis.get("w", 0.0)))
	var lead := head_lead(delta)          # (every frame, so its heading never goes stale)
	if since_ground < 0.08 and not spinning:
		# finding 13: the eyes go round the turn early, toward the exit, before the bike gets there
		want = Basis(Vector3.UP, lead) * want
	want = want.normalized()
	if look_back:
		# over the shoulder, always the same one
		var nose := get_global_transform_interpolated().basis.z
		var turn := wrapf(atan2(-want.x, -want.z) - atan2(nose.x, nose.z), -PI, PI)
		if turn * fakie_side < 0.0 and absf(turn) > PI * 0.5:
			turn += TAU * fakie_side
		turn = clampf(turn, -2.2, 2.2) + atan2(nose.x, nose.z)
		var out := Vector2(want.x, want.z).length()
		want = Vector3(-sin(turn) * out, want.y, -cos(turn) * out)
	if _gaze_dir == Vector3.ZERO:
		_gaze_dir = want
	else:
		_gaze_dir = _gaze_dir.slerp(want, 1.0 - exp(-lerpf(7.0 - 3.5 * head_stability, 18.0, maxf(_spin_vis, _whip_focus)) * delta)).normalized()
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
		_tick_preview_trick(delta)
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
	pedal_rate = 0.0
	if not moto.is_empty():
		_crank = _spin[0] * float(moto["sprockets"])      # (its Cranks node is the front sprocket)
	elif fakie and grounded[0] and not is_crashed:
		# the wheel turns the cranks, not the other way round
		pedal_rate = minf(absf(_omega[0]) / FAKIE_GEAR, FAKIE_RPM * TAU / 60.0)
		_crank += pedal_rate * delta
	elif in_throttle > 0.05 and grounded[0] and not is_crashed:
		# cadence: the rider shifts gear to keep ~70-95 rpm, whatever the speed (a fixed ratio spun
		# the pedals at ~270 rpm at 80 km/h). Slow, the lowest gear sets it; fast, the freewheel
		# lets the feet turn slower than the wheel
		var raw := absf(_omega[0])
		var cad := minf(lerpf(PEDAL_RPM_LOW, PEDAL_RPM_HIGH, smoothstep(2.0, 11.0, speed)) * TAU / 60.0, raw * 1.4)
		pedal_rate = cad
		_crank -= signf(_omega[0]) * cad * delta
	var airborne := since_ground > 0.08 and not is_crashed
	# The rider stays closer to upright as the bike tips and swings through a whip.
	# Fade that counter-motion through vertical and inverted tricks.
	var k := 1.0 - exp(-12.0 * delta)
	var whip_pose := 0.0
	if airborne:
		# (kept on laid flat, ~80-90 deg: the reference clips' rider stays up while the bike lies down;
		# it fades only once the bike is past flat, toward upside down)
		whip_pose = smoothstep(-0.20, 0.12, global_basis.y.y)
		whip_pose *= 1.0 - smoothstep(0.52, 0.93, absf(global_basis.z.y))
	var carry := _air_lean_weight() if airborne else 0.0
	var roll := clampf(-lean * 0.79, -0.82, 0.82) * whip_pose * (1.0 - carry)
	if not airborne and not is_crashed and GROUND_BODY_UPRIGHT > 0.0:
		# (reference clips, berms: the bike lays over ~45-55 deg, the body stays at ~25-35: the
		# bike is tipped under the rider, hips out of the turn) only past ~15 deg of lean
		roll += -signf(lean) * clampf((absf(lean) - deg_to_rad(15.0)) * GROUND_BODY_UPRIGHT, 0.0, deg_to_rad(20.0))
	var yaw_pose := 1.0 - smoothstep(0.82, 1.56, absf(yaw_off))
	# (reference clips: the chest keeps facing down the trail while the bike swings out under it)
	var yaw := clampf(-yaw_off * 0.8, -0.75, 0.75) * whip_pose * yaw_pose
	if look_back:
		yaw += fakie_side * 0.45          # (the shoulders come round with the head)
	var steer_now := in_steer * (1.0 - 2.0 * fakie_k)
	_vis_counter_roll = lerpf(_vis_counter_roll, roll, k)
	_vis_counter_yaw = lerpf(_vis_counter_yaw, yaw, k)
	_vis_body_lean = lerpf(_vis_body_lean, (steer_now * 0.12 + _side * 0.2) if not airborne else _lip_steer * 0.12 * carry, k)
	var cam_now := get_viewport().get_camera_3d() if is_inside_tree() else null
	var onboard_cam := cam_now != null and bool(cam_now.get_meta("onboard", false))
	var stick_x := 0.0 if is_crashed or onboard_cam \
		else clampf(in_whip + in_rear_whip, -1.0, 1.0) * (1.0 - absf(_side)) * (STICK_AIR if airborne else 1.0)
	_vis_stick_x = lerpf(_vis_stick_x, stick_x, 1.0 - exp(-9.0 * delta))
	var wx := clampf(in_whip + in_rear_whip, -1.0, 1.0)
	if absf(wx) > 0.1 and signf(wx) != _ws_side:
		_ws_t = 0.0                   # a new push (or the other way)
		_ws_side = signf(wx)
	elif absf(wx) < 0.05:
		_ws_side = 0.0
		_ws_t = 9.0
	else:
		_ws_t += delta
	var ws_want := 0.0
	if _ws_side != 0.0 and not is_crashed and not spinning and not onboard_cam:
		ws_want = smoothstep(0.0, WHIP_START_RISE, _ws_t) * (1.0 - smoothstep(WHIP_START_FADE[0], WHIP_START_FADE[1], _ws_t))
	_ws = lerpf(_ws, ws_want, 1.0 - exp(-25.0 * delta))
	_vis_pitch = lerpf(_vis_pitch, air_pitch_input() if airborne else (maxf(in_pitch, 0.0) if in_wheelie() else lean_input()), k)
	_landing_crouch *= exp(-(5.5 if moto.is_empty() else 3.6) * delta)
	var pop_crouch := clampf(load_t / 0.25, 0.0, 1.0) if (in_pop or (in_tuck and not (_bdrive and not airborne))) else 0.0
	var life := _rider_life(delta, airborne)
	rider.crouch = lerpf(rider.crouch, maxf(pop_crouch, _landing_crouch * Movesets.body_value("landing") * (1.0 if moto.is_empty() else MX_SQUAT)) + life.y, 1.0 - exp(-22.0 * delta))
	rider.lean_fb = _vis_pitch
	# a wheelie's ridden sat down on the saddle, arms straight (a manual's stood, hips back)
	var seat_want := 1.0 if in_wheelie() and in_throttle > 0.05 and not airborne else 0.0
	if onboard_cam or mx_motion <= 0.0:              # (from the helmet the view comes down with it; else _rider_motion sits them down)
		seat_want = maxf(seat_want, sit)
	rider.seat = lerpf(rider.seat, seat_want, 1.0 - exp(-5.0 * delta))
	rider.body_lean = _vis_body_lean
	rider.counter_roll = _vis_counter_roll
	rider.counter_yaw = _vis_counter_yaw
	# the lean input shows in the hips: they slide across the saddle out of the turn as the bike is
	# pushed down under the rider (steer), and wherever side weight puts them
	var hips_in := 0.0
	if not airborne and not is_crashed:
		hips_in = -clampf(steer_now, -1.0, 1.0) * HIPS_STEER * smoothstep(1.5, 5.0, speed) + _side * HIPS_SIDE
	rider.hip_shift = lerpf(rider.hip_shift, clampf(_vis_counter_roll * 0.16 + hips_in, -0.16, 0.16) + life.x, k)
	var extension := smoothstep(0.08, 0.30, since_ground) * (1.0 - pop_crouch) if airborne else 0.0
	rider.air_extension = lerpf(rider.air_extension, extension * maxf(whip_pose, 0.25), k)
	# reference clips: the bars cross ~45-60 deg in a whip. The real fork stays capped at
	# AIR_FORK_WHIP (it is what the bike lands on), so only the drawn bars go further.
	var bars_k := AIR_WHIP_BARS_VIS / AIR_FORK_WHIP if airborne and not spinning and maxf(absf(in_whip), absf(in_rear_whip)) > 0.1 else 1.0
	if not airborne:
		# (reference clips: at speed the front wheel barely turns, the lean does the turning)
		bars_k = lerpf(1.0, GROUND_BARS_VIS_FAST, smoothstep(5.0, 12.0, speed))
	_vis_bars = lerpf(_vis_bars, bars_k, 1.0 - exp(-10.0 * delta))
	var bars_now := lerpf(_ip_steer, steer, _ip_fraction()) * _vis_bars
	var bars_held := clampf(in_whip + in_rear_whip, -1.0, 1.0) * deg_to_rad(AIR_WHIP_BARS_VIS)
	_vis_bars_add = (bars_held - bars_now) * WHIP_START_BARS * _ws if airborne else 0.0
	rider.steer = bars_now + _vis_bars_add
	if not moto.is_empty():
		pass                                        # (the feet are on pegs)
	elif airborne and not body_pose.is_empty():   # feet level the cranks the way the pose says
		_crank = lerp_angle(_crank, deg_to_rad(float(body_pose["cranks"]) + WHIP_START_CRANK * _ws), 1.0 - exp(-(6.0 + 14.0 * _ws) * delta))
	elif not body_pose.is_empty() and not is_crashed and in_throttle <= 0.05 and not fakie:
		# coasting: the feet bring the pedals level (physicsExampleB: standing on level cranks),
		# whichever foot is nearer the front stays in front
		var want := deg_to_rad(float(body_pose["cranks"]))
		if absf(angle_difference(_crank, want + PI)) < absf(angle_difference(_crank, want)):
			want += PI
		_crank = lerp_angle(_crank, want, 1.0 - exp(-4.0 * delta))
	_update_trick_visual(delta)
	_apply_body_to_rider()
	_ride_stance(delta)
	rider.crank = _crank
	_rider_motion(delta, airborne, onboard_cam)
	_animate_whip(delta, airborne, onboard_cam, whip_pose)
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
		_size_disc(w)
	if rider:
		rider.rig = rig
		rider.frame_xf = Transform3D()
	if _v10:
		_make_visual()
		apply_paint(GarageLook.get_look())


const RIG_POINTS := ["swing_pivot", "steer_pivot", "bb", "grip", "saddle", "pegs"]


func _use_model(i: int) -> void:
	_reset_motion()
	model = i
	rig = MODELS[i]
	_roller_setup = [] if rig.has("moto") else ROLLER_SETUP.get(rig["id"], [])
	if rig.get("model_space", false):
		rig = rig.duplicate()
		for k: String in RIG_POINTS:
			if rig.has(k):
				rig[k] = (rig[k] as Vector3) - Vector3(0, float(rig["down"]), 0)
	wheel_r = rig["r"]
	hub_rear = rig["hub_rear"]
	hub_front = rig["hub_front"]
	wheelbase = hub_rear.z - hub_front.z
	susp_down = rig["down"]
	for w in 2:
		susp_up[w] = rig["up"][w]
		travel_scale[w] = 1.0 if rig.get("reference", false) else (susp_up[w] + susp_down) / (SUSP_UP + SUSP_DOWN)
		spring_k[w] = float(rig.get("spring", [1.0, 1.0])[w])
		damp_k[w] = float(rig.get("damp", [1.0, 1.0])[w])
	_make_rear_curve(rig.get("rear", {}) if not rig.has("springs") else {})
	_make_springs(rig.get("springs", {}))
	if rig.has("springs"):
		_anti_squat = rig["rear"]["anti_squat"]
		_anti_rise = rig["rear"]["anti_rise"]
	h_bike_mass = float(rig.get("bike_mass", BIKE_MASS))
	h_rider_com = rig.get("rider_com", RIDER_COM)
	h_inertia = rig.get("inertia", RIDER_INERTIA)
	h_pop = float(rig.get("pop", 1.0))
	h_lean_rate = float(rig.get("lean_rate", LEAN_IN_RATE))
	h_steer_low = float(rig.get("steer_low", 38.0))
	h_countersteer = float(rig.get("countersteer", 0.75))
	moto = rig.get("moto", {})
	engine = PetrolEngine.new(moto, wheel_r) if moto.has("gears") else null
	if engine:
		engine.manual = manual_gears
	h_heft = (RIDER_MASS + h_bike_mass) / (RIDER_MASS + BIKE_MASS) if not moto.is_empty() else 1.0
	h_bike_com = rig.get("bike_com", BIKE_COM)
	h_bike_inertia = rig.get("bike_inertia", BIKE_INERTIA)
	h_capacity = float(rig.get("capacity", 1.0))
	_motor_rest()
	h_power = float(rig.get("power", POWER))
	h_top_speed = float(rig.get("top_speed", 0.0))
	var air: Array = rig.get("air", [1.0, 1.0, 1.0])
	for k in 3:
		h_air[k] = float(air[k])
	if not is_crashed:
		_set_rider_physics(true)
		_com_set = Vector3.INF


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


## These templates are orphan nodes, so SceneTree teardown cannot free
## them. Destroy their geometry while the rendering server is still alive.
static func release_visual_templates() -> void:
	for template: Node3D in _templates.values():
		template.free()
	_templates.clear()


## A fresh copy of a bike's model with the rig nodes (PART_PATHS), unbatched: this bike and
## other riders' (RemoteRider) are built from it.
static func visual_copy(i: int) -> Node3D:
	i = clampi(i, 0, MODELS.size() - 1)
	if not _templates.has(i):
		var t := (load(MODELS[i]["scene"]) as PackedScene).instantiate() as Node3D
		if MODELS[i].get("fix_stanchions", false):
			_fix_stanchions(t)
		BikeParts.mark_up(t, MODELS[i])       # which part each surface is (Garage > Part colours)
		_templates[i] = t
	var c := (_templates[i] as Node3D).duplicate(0) as Node3D
	c.set_meta("mx_model", BikeCatalog.at(i)["id"])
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
		_v10.set_meta("mx_model", fresh.get_meta("mx_model"))
		if fresh.has_meta("linkage"):
			_v10.set_meta("linkage", fresh.get_meta("linkage"))
		elif _v10.has_meta("linkage"):
			_v10.remove_meta("linkage")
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
## Which materials the Garage repaints, and their stock hues: each bike's "paint" in BikeCatalog
## (BikeCatalog.paintable(), is_frame_paint()).
var _paint := {}          # material name -> ShaderMaterial
const BIKE_KEYS_DEFAULTS := ["frame_on", "frame", "accent_on", "accent", "decal_on", "decal", "fork_on", "fork", "finish"]


## Garage bike look: frame paint / dark accents / decals / fork accents and finish.
## Works on the imported parts and on the web build's batched meshes alike.
func apply_paint(look: Dictionary) -> void:
	if _v10 == null:
		return
	if damage:                                # (career: the parts you've bought come in their own colours)
		look = CareerParts.dressed(look, damage.s)
		paint_tree(_v10, look, _paint, DROOPS if damage.droop != 0.0 else [])
		droop_bars(_paint, rig, damage.droop)
		return
	paint_tree(_v10, look, _paint)


const DROOPS := ["bar", "grips", "levers"]
const DROOP_X := 0.075             # m from the middle: just outside the stem

## Draw the bars with one end turned down (rad, + the right one). `cache`: paint_tree's materials.
static func droop_bars(cache: Dictionary, r: Dictionary, by: float) -> void:
	var g: Vector3 = (r["grip"] as Vector3) - (r["steer_pivot"] as Vector3)
	for m: ShaderMaterial in cache.values():
		m.set_shader_parameter("droop", absf(by))
		m.set_shader_parameter("droop_at", Vector3(DROOP_X * (signf(by) if by != 0.0 else 1.0), g.y, g.z))
		m.set_shader_parameter("droop_parts", Vector3i(BikeParts.number(DROOPS[0]), BikeParts.number(DROOPS[1]), BikeParts.number(DROOPS[2])))


## Paint every V10 surface under `root` (this bike, or another rider's copy of it) with its
## own materials from `cache` (material name -> ShaderMaterial).
## `force`: parts (BikeParts ids) that need these materials even in their stock colours (droop_bars).
static func paint_tree(root: Node, look: Dictionary, cache: Dictionary, force := []) -> void:
	preload("res://scripts/mx_setup.gd").plate(root, look)
	var forced := force.map(func(id: String) -> int: return BikeParts.number(id))
	for k: String in BIKE_KEYS_DEFAULTS:
		if not look.has(k):
			look = look.duplicate()
			look[k] = GarageLook.DEFAULT[k]
	var finish: float = GarageLook.FINISH_ROUGH[clampi(int(look.get("finish", 0)), 0, 3)]
	var part_col := BikeParts.palette(look)
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var base := mi.mesh.surface_get_material(i)
			if base == null and mi.get_surface_override_material(i) == null:
				continue
			var name_key := base.resource_name if base else ""
			# parts with their own colour (Garage > Part colours) among what's merged in this surface
			var own := false
			var parts_in: Array = mi.mesh.get_meta("parts_in", [])
			if i < parts_in.size():
				for n: int in parts_in[i]:
					own = own or part_col[n].a > 0.0 or n in forced
			if not BikeCatalog.paintable().has(name_key):
				if parts_in.is_empty():
					continue
				if own:
					_paint_material(cache, name_key, base as StandardMaterial3D).set_shader_parameter("part_col", part_col)
				mi.set_surface_override_material(i, cache[name_key] if own else null)
				continue
			var sm := _paint_material(cache, name_key, base as StandardMaterial3D)
			sm.set_shader_parameter("part_col", part_col)
			var frame := BikeCatalog.is_frame_paint(name_key)
			var custom := false
			if frame:
				sm.set_shader_parameter("swap_paint", bool(look["frame_on"]))
				sm.set_shader_parameter("paint", GarageLook.col(look, "frame"))
				sm.set_shader_parameter("swap_dark", bool(look["accent_on"]))
				sm.set_shader_parameter("dark", GarageLook.col(look, "accent"))
				sm.set_shader_parameter("swap_light", bool(look["decal_on"]))
				sm.set_shader_parameter("light", GarageLook.col(look, "decal"))
				sm.set_shader_parameter("finish", finish)
				sm.set_shader_parameter("chrome_of", Vector3(_chrome(look, "frame"), _chrome(look, "accent"), _chrome(look, "decal")))
				custom = bool(look["frame_on"]) or bool(look["accent_on"]) or bool(look["decal_on"]) or finish >= 0.0
			else:
				sm.set_shader_parameter("swap_paint", bool(look["fork_on"]))
				sm.set_shader_parameter("paint", GarageLook.col(look, "fork"))
				sm.set_shader_parameter("chrome_of", Vector3(_chrome(look, "fork"), 0.0, 0.0))
				custom = bool(look["fork_on"])
			mi.set_surface_override_material(i, sm if custom or own else null)


## 1 when that paint is on and it's chrome.
static func _chrome(look: Dictionary, key: String) -> float:
	return 1.0 if bool(look[key + "_on"]) and BikeParts.is_chrome(str(look[key])) else 0.0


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
		sm.set_shader_parameter("vertex_tint", base.vertex_color_use_as_albedo)      # (RemoteRider's plain parts)
	BikeParts.add_mirror(sm)
	sm.set_shader_parameter("ref_hue", BikeCatalog.paintable().get(key, 0.0))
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
	batch_rig(_v10, replay_parts())


## The same for any copy of a bike (visual_copy, in the tree). `anchors`: its moving nodes, as replay_parts().
static func batch_rig(_v10: Node3D, anchors: Array) -> void:
	anchors.append(_v10)
	anchors.append_array(BikeLinkage.nodes(_v10))
	var groups := {}
	var parts_of := {}              # SurfaceTool -> [part number, vertices, ...] in the order they went in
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
				parts_of[buffer] = PackedInt32Array()
			var surface: SurfaceTool = by_material[material]
			surface.append_from(source.mesh, i, relative)
			parts_of[surface].append_array([BikeParts.of(source.mesh, i), source.mesh.surface_get_array_len(i)])
		source.hide()
		source.set_meta("batch_hidden", true)
	for anchor: Node3D in groups:
		# merging drops the importer's LODs (wheels alone are ~30k triangles), so rebuild them:
		# far away and in the outer shadow cascades the bike then costs a fraction of that
		var importer := ImporterMesh.new()
		var by_material: Dictionary = groups[anchor]
		var parts := []
		for material: Material in by_material:
			var arrays := (by_material[material] as SurfaceTool).commit_to_arrays()
			parts.append(BikeParts.stamp(arrays, parts_of[by_material[material]]))
			importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, material)
		importer.generate_lods(25.0, 60.0, [])
		var combined := importer.get_mesh()
		combined.set_meta("parts_in", parts)     # per surface, for paint_tree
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
	var pedalling: bool = moto.is_empty() and (in_throttle > 0.05 or fakie) and grounded[0] and not is_crashed and not airborne
	var push := maxf(in_throttle, 0.6 * smoothstep(1.0, 4.0, speed)) if fakie else in_throttle
	_pedal_amt = lerpf(_pedal_amt, push if pedalling else 0.0, 1.0 - exp(-6.0 * delta))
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
	return Vector2(sway, dip) * Movesets.style_value("sway")


func _update_bike_visual() -> void:
	# work in model space (bike space + V10_DROP); travel 0 = topped out
	var drop := Vector3(0, susp_down, 0)
	var f := _ip_fraction()
	var tr_r: float = lerpf(_ip_hub[0], _hub_y[0], f) + susp_down
	var tr_f: float = lerpf(_ip_hub[1], _hub_y[1], f) + susp_down
	# hardtail: the rear wheel is part of the frame, so the whole model rides the rear hub and
	# pitches about it to meet the front; the fork takes what's left, up to its real travel
	var rest_xf := Transform3D(Basis(), Vector3(0, -susp_down, 0))
	if rig["hardtail"]:
		var fork_c := clampf(tr_f - tr_r, 0.0, float(rig["fork"]))
		var lift_f := tr_f - fork_c
		var pitch := atan2(lift_f - tr_r, hub_rear.z - hub_front.z)
		var lift := Transform3D(Basis(Vector3.RIGHT, pitch), Vector3(0, (tr_r + lift_f) * 0.5, 0))
		rest_xf = rest_xf * lift
		if rider:
			rider.frame_xf = lift
		tr_f = fork_c
	elif BikeLinkage.has(_v10):
		BikeLinkage.pose(_v10, tr_r)
	else:
		var piv: Vector3 = rig["swing_pivot"] + drop
		var arm := hub_rear - piv
		var arm_len := Vector2(arm.y, arm.z).length()
		var rest := atan2(arm.y, arm.z)
		var want := asin(clampf((hub_rear.y + tr_r - piv.y) / arm_len, -1.0, 1.0))
		_swing.basis = Basis(Vector3.RIGHT, -(want - rest))
	_rear_spin.basis = Basis(Vector3.RIGHT, _spin[0])
	if rear_bend > 0.0:              # (a bent rim: it wobbles side to side as it turns)
		_rear_spin.basis *= Basis(Vector3.UP, rear_bend * 0.11)
	# front: steer about the head-tube axis; lowers + wheel slide up the stanchions along it
	var axis: Vector3 = rig["steer_axis"]
	var bars := 0.0
	var whip := 0.0
	var flip := 0.0
	if not _trick_vis.is_empty():
		bars = float(_trick_vis["bars"])
		whip = float(_trick_vis["frame"])
		flip = float(_trick_vis["cranks"])
	if whip != 0.0:
		# tailwhip: everything behind the head tube goes round it; the bars and fork stay put
		var head := _steer.position
		rest_xf = rest_xf * Transform3D(Basis(), head) * Transform3D(Basis(axis.normalized(), whip), Vector3.ZERO) * Transform3D(Basis(), -head)
	_v10.transform = rest_xf
	_steer.basis = Basis(axis.normalized(), -(lerpf(_ip_steer, steer, f) * _vis_bars + _vis_bars_add) + bars - whip)
	_fork_lower.position = (hub_front - (rig["steer_pivot"] + drop)) + axis * (maxf(tr_f, 0.0) / axis.y)
	_front_spin.basis = Basis(Vector3.RIGHT, _spin[1])
	if front_bend > 0.0:
		_front_spin.basis *= Basis(Vector3.UP, front_bend * 0.11)
	# cranks (same phase as Rider._pedal); pedals stay level
	var phase := (rider.crank if _preview_id == "" else _crank) + PI + flip
	_cranks.basis = Basis(Vector3.RIGHT, phase)
	for p: Node3D in _pedals:
		p.basis = Basis(Vector3.RIGHT, -phase)
