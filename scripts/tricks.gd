class_name Tricks
extends CanvasLayer
## Tricks (BETA, Settings > Beta > Tricks). In the air:
##   Tuck no-hander      hold right mouse / F / pad X        folds over the bars, knees bring the bike to the chest, hands out
##   Tailwhip            hold left mouse / C / pad X + right stick sideways
##                       holding keeps kicking the frame round the head tube (it speeds up); let go
##                       and it slows and stops where it is. It's caught only when it comes back
##                       round straight, so you hold for as long as it takes: let go early and it
##                       hangs sideways until you push it on, hold through a turn for a double.
##                       The way you steer (A / D) picks the direction.
##
## Physics rules, not canned animations:
## - hands / feet ease off and back at a real speed; with the hands off there's no steering or whips
## - the tailwhip kick sets the spin speed, air drag slows it a little, and the rider catches the
##   frame when it comes round (feet back on the pedals)
## - landing assist: a no-hander pulls back in ~0.3 s before touchdown, and a tailwhip only starts
##   if there's time to finish it; land with the hands off or the frame mid-spin and you crash

const OUT_TIME := 0.22           # seconds to let go and tuck
const BACK_TIME := 0.2           # ... and to get back on the bars
const ASSIST_TIME := 0.32        # pull the hands back when touchdown is this close
const WHIP_ACCEL := 24.0         # rad/s^2 while the button is held (user: heavier bike)
const WHIP_MAX := 12.0           # rad/s top spin (a held turn takes ~0.75 s)
const WHIP_DRAG := 5.0           # /s: let go and the spin dies (a heavy frame coasts ~speed / 5 rad)
const WHIP_STOP := 0.8           # rad/s: slower than this it stops where it is
const CATCH_GRAB := 0.25         # rad: let go this close before straight (slow) and the rider grabs it
const CATCH_PAST := 1.0          # rad: let go up to this far past straight and the feet still catch it
const FEET_TIME := 0.05          # feet snap off / back on the pedals
const WHIP_KICK := 8.0           # rad/s the first kick gives straight away (not a full turn on its own)
const TUCK_LIFT := Vector3(0.0, 0.26, 0.12)   # how far the bike comes up and back into the rider
const CATCH_SLACK := 0.6         # rad either side of straight that still counts as caught at touchdown

var bike: Bike
var hud: Node
var terrain: Terrain
var enabled := true
var ext := 0.0                   # tuck no-hander: how far into the tuck, 0..1
var whip_angle := 0.0            # tailwhip: frame angle round the head tube (rad, grows past TAU)
var whip_speed := 0.0            # rad/s, signed
var whip_count := 0
var feet := 0.0                  # tailwhip: feet off the pedals, 0..1
var _lmb := false
var _rmb := false
var _label: Label
var _label_a := 0.0


func _ready() -> void:
	layer = 4
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_label = Label.new()
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	_label.anchor_left = 0.5
	_label.anchor_right = 0.5
	_label.offset_top = 96
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.modulate.a = 0.0
	add_child(_label)
	bike.landed.connect(_on_landed)


func _riding() -> bool:
	return enabled and bike and not bike.is_crashed and not bike.freeze and not get_tree().paused \
		and not (hud and hud.has_method("is_menu_open") and hud.is_menu_open())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_rmb = event.pressed and _riding()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			_lmb = event.pressed and _riding()
		else:
			return
		if _riding():
			get_viewport().set_input_as_handled()


func _pad_stick() -> Vector2:
	return Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))


func _want_tuck() -> bool:
	if Input.is_joy_button_pressed(0, JOY_BUTTON_X) and absf(_pad_stick().x) < 0.5:
		return true
	return _rmb or Input.is_physical_key_pressed(KEY_F)


## 0 = no tailwhip asked for, else the direction (+1 / -1).
func _want_whip() -> float:
	if Input.is_joy_button_pressed(0, JOY_BUTTON_X) and absf(_pad_stick().x) >= 0.5:
		return signf(_pad_stick().x)
	if _lmb or Input.is_physical_key_pressed(KEY_C):
		return -1.0 if Input.get_axis("steer_left", "steer_right") < -0.2 else 1.0
	return 0.0


## Seconds until the wheels meet the ground (straight-down estimate), INF if far.
func _time_to_ground() -> float:
	if terrain == null:
		return INF
	var p := bike.global_position
	var h := p.y - terrain.get_height(p.x, p.z) - 0.4
	if h <= 0.0:
		return 0.0
	var vy := bike.linear_velocity.y
	return (vy + sqrt(vy * vy + 19.6 * h)) / 9.8


## Runs after Main has read the controls (child of Main), so it can take steering away.
func _physics_process(delta: float) -> void:
	if not _riding():
		_rmb = false
		_lmb = false
		_reset()
		return
	if Input.is_joy_button_pressed(0, JOY_BUTTON_X):
		bike.in_pitch = 0.0                           # the right stick is the trick stick while X is held
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	var air := bike.since_ground > 0.1
	var ttg := _time_to_ground() if air else 0.0
	_tailwhip(delta, air, ttg)
	# tuck no-hander (not while the frame is spinning: the hands hold the bars for that)
	var want := 1.0 if air and _want_tuck() and whip_speed == 0.0 and whip_angle == 0.0 and ttg > ASSIST_TIME else 0.0
	ext = move_toward(ext, want, delta / (OUT_TIME if want > ext else BACK_TIME))
	_set_pose()
	if ext > 0.5:
		bike.in_steer = 0.0                           # nothing to steer or whip with
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	_show_label(delta)


func _tailwhip(delta: float, air: bool, ttg: float) -> void:
	var dir := _want_whip() if air else 0.0
	var spinning := whip_speed != 0.0 or whip_angle != 0.0
	if dir != 0.0 and ext < 0.2 and not spinning and ttg > 0.2:
		whip_speed = dir * WHIP_KICK                  # the kick: the back end snaps round
		whip_count = 0
	elif dir != 0.0 and ext < 0.2 and spinning:
		# pushing: keep going the way it's already turning, else the way asked
		var way := signf(whip_speed) if whip_speed != 0.0 else (signf(whip_angle) if whip_angle != 0.0 else dir)
		whip_speed = clampf(whip_speed + way * WHIP_ACCEL * delta, -WHIP_MAX, WHIP_MAX)
	elif whip_speed != 0.0:
		whip_speed *= maxf(0.0, 1.0 - WHIP_DRAG * delta)
		if absf(whip_speed) < WHIP_STOP:
			whip_speed = 0.0
	if whip_speed != 0.0 or whip_angle != 0.0:
		var before := whip_angle
		whip_angle += whip_speed * delta
		var turns_before := floorf(absf(before) / TAU)
		var turns_now := floorf(absf(whip_angle) / TAU)
		if turns_now > turns_before:
			whip_count = int(turns_now)
		# caught: let go and it's at (or just reached) straight
		if dir == 0.0:
			var k := roundf(whip_angle / TAU)
			var off := whip_angle - k * TAU
			var crossed := turns_now > turns_before
			var past := off * signf(whip_speed) if whip_speed != 0.0 else absf(off)
			var just_past := k != 0.0 and past >= 0.0 and past < CATCH_PAST
			if crossed or just_past or (absf(off) < CATCH_GRAB and absf(whip_speed) < 6.0):
				whip_angle = 0.0
				whip_speed = 0.0
	var off_straight := absf(whip_angle - roundf(whip_angle / TAU) * TAU)
	if whip_speed != 0.0 or off_straight > 0.05:
		feet = move_toward(feet, 1.0, delta / FEET_TIME)
		bike.in_steer = 0.0
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	else:
		feet = move_toward(feet, 0.0, delta / FEET_TIME)
	bike.tailwhip_angle = whip_angle


func _reset() -> void:
	ext = 0.0
	feet = 0.0
	whip_angle = 0.0
	whip_speed = 0.0
	whip_count = 0
	if bike:
		bike.tailwhip_angle = 0.0
	_set_pose()


func _set_pose() -> void:
	if bike == null or bike.rider == null:
		return
	if ext > 0.0:
		var e := ext * ext * (3.0 - 2.0 * ext)       # ease in and out
		bike.trick_lift = TUCK_LIFT * e
		bike.rider.trick = {"kind": "tuck", "amount": e, "lift": TUCK_LIFT * e, "hands": Vector2(e, e), "feet": Vector2.ZERO}
	elif feet > 0.0:
		bike.trick_lift = Vector3.ZERO
		var f := feet                                  # tailwhip: sharp, no easing
		# the body twists against the frame (angular momentum), most while it's spinning fastest;
		# the kick foot shoves the back end for the first quarter turn
		var way := signf(whip_speed) if whip_speed != 0.0 else signf(whip_angle)
		var twist := -way * 0.35 * clampf(absf(whip_speed) / WHIP_MAX, 0.0, 1.0) * f
		var phase := absf(whip_angle) / TAU
		var kick := (1.0 - smoothstep(0.1, 0.2, phase)) if whip_count == 0 and whip_speed != 0.0 else 0.0
		bike.rider.trick = {"kind": "tailwhip", "amount": f, "hands": Vector2.ZERO, "feet": Vector2(f, f),
			"twist": twist, "kick": kick, "kick_side": -way}
	else:
		bike.trick_lift = Vector3.ZERO
		if not bike.rider.trick.is_empty():
			bike.rider.trick = {}


## Touchdown: hands must be on the bars and the frame caught.
func _on_landed(_compression: float) -> void:
	if not enabled or bike.is_crashed:
		return
	var off := fposmod(whip_angle + PI, TAU) - PI     # -PI..PI from straight
	if absf(off) > CATCH_SLACK:
		bike._do_crash.call_deferred("Didn't catch the tailwhip")
	elif ext > 0.75:
		bike._do_crash.call_deferred("Landed without your hands on the bars")
	# close enough to straight: the frame snaps the last bit
	whip_angle = 0.0
	whip_speed = 0.0
	bike.tailwhip_angle = 0.0


func _show_label(delta: float) -> void:
	var text := ""
	if ext > 0.5:
		text = "TUCK NO-HANDER"
	elif whip_count > 0 or whip_speed != 0.0 or whip_angle != 0.0:
		text = ["TAILWHIP", "TAILWHIP", "DOUBLE WHIP", "TRIPLE WHIP"][mini(whip_count, 3)]
	if text != "" and (whip_speed != 0.0 or whip_angle != 0.0 or ext > 0.5):
		_label.text = text
		_label_a = 1.0
	else:
		_label_a = move_toward(_label_a, 0.0, delta * 1.5)
		if _label_a <= 0.0:
			whip_count = 0
	_label.modulate.a = _label_a
