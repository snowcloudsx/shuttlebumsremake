class_name Tricks
extends CanvasLayer
## Tricks (BETA, Settings > Beta > Tricks). Hold a button in the air, let go to come back:
##   No-hander       right mouse  /  F  /  pad X
##   One-footer      left mouse   /  C  /  pad X + right stick down   (the foot on the side you steer)
##   Tuck no-hander               Z  /  pad X + right stick up
##   Can-can                      X  /  pad X + right stick sideways
##
## Hands and feet ease out and back at a real speed (rider pose springs). While a hand is off the
## bar there is no steering or whipping. Landing assist: as the ground comes up (~0.3 s before
## touchdown) the rider pulls everything back in by themselves; only a trick still mostly out
## at touchdown (started too late) is a crash.

const OUT_TIME := 0.22           # seconds to reach full extension
const BACK_TIME := 0.2           # seconds to get back on the bike
const ASSIST_TIME := 0.32        # pull back in when touchdown is this close
## kind -> [label, hands (left, right), feet (left, right)]
const TRICKS := {
	"no_hander": ["NO-HANDER", Vector2(1, 1), Vector2.ZERO],
	"tuck": ["TUCK NO-HANDER", Vector2(1, 1), Vector2.ZERO],
	"one_foot_l": ["ONE-FOOTER", Vector2.ZERO, Vector2(1, 0)],
	"one_foot_r": ["ONE-FOOTER", Vector2.ZERO, Vector2(0, 1)],
	"canacan_l": ["CAN-CAN", Vector2.ZERO, Vector2(1, 0)],
	"canacan_r": ["CAN-CAN", Vector2.ZERO, Vector2(0, 1)],
}

var bike: Bike
var hud: Node
var terrain: Terrain
var enabled := true
var ext := 0.0                   # how far the current trick is out, 0..1 (linear; eased for the pose)
var kind := ""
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


## Which trick the held buttons ask for ("" = none).
func _wanted() -> String:
	var side := "r" if bike.in_steer >= 0.0 else "l"
	if Input.is_joy_button_pressed(0, JOY_BUTTON_X):
		var rs := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
		if rs.length() < 0.45:
			return "no_hander"
		if absf(rs.x) > absf(rs.y):
			return "canacan_l" if rs.x < 0.0 else "canacan_r"
		return "one_foot_" + side if rs.y > 0.0 else "tuck"
	if _rmb or Input.is_physical_key_pressed(KEY_F):
		return "no_hander"
	if _lmb or Input.is_physical_key_pressed(KEY_C):
		return "one_foot_" + side
	if Input.is_physical_key_pressed(KEY_Z):
		return "tuck"
	if Input.is_physical_key_pressed(KEY_X):
		return "canacan_" + side
	return ""


## Seconds until the wheels meet the ground (straight-down estimate), INF if not falling.
func _time_to_ground() -> float:
	if terrain == null:
		return INF
	var p := bike.global_position
	var h := p.y - terrain.get_height(p.x, p.z) - 0.4
	var vy := bike.linear_velocity.y
	if h <= 0.0:
		return 0.0
	# h = -vy t + 4.9 t^2  ->  t
	var disc := vy * vy + 19.6 * h
	return (vy + sqrt(disc)) / 9.8


## Runs after Main has read the controls (child of Main), so it can take steering away.
func _physics_process(delta: float) -> void:
	if not _riding():
		_rmb = false
		_lmb = false
		_set_contacts(0.0)
		ext = 0.0
		kind = ""
		return
	if Input.is_joy_button_pressed(0, JOY_BUTTON_X):
		# the right stick picks the trick while X is held, not the lean / whip
		bike.in_pitch = 0.0
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	var air := bike.since_ground > 0.1
	var wanted := _wanted() if air else ""
	if air and _time_to_ground() < ASSIST_TIME:
		wanted = ""                                     # landing assist: back on the bike in time
	if ext <= 0.0:
		kind = wanted
	var target := 1.0 if wanted != "" and wanted == kind else 0.0
	ext = move_toward(ext, target, delta / (OUT_TIME if target > ext else BACK_TIME))
	if ext <= 0.0 and wanted == "":
		kind = ""
	_set_contacts(ext)
	var hands: Vector2 = bike.rider.trick.get("hands", Vector2.ZERO)
	if maxf(hands.x, hands.y) > 0.5:
		bike.in_steer = 0.0                             # nothing to steer or whip with
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	_show_label(delta)


func _set_contacts(amount: float) -> void:
	if bike == null or bike.rider == null:
		return
	if kind == "" or amount <= 0.0:
		if not bike.rider.trick.is_empty():
			bike.rider.trick = {}
		return
	var e := amount * amount * (3.0 - 2.0 * amount)    # ease in and out: limbs accelerate, settle
	var t: Array = TRICKS[kind]
	bike.rider.trick = {"kind": kind, "amount": e, "hands": (t[1] as Vector2) * e, "feet": (t[2] as Vector2) * e}


## Touchdown: only a trick still mostly out (started too late for the assist) is a crash.
func _on_landed(_compression: float) -> void:
	if not enabled or bike.is_crashed:
		return
	var h: Vector2 = bike.rider.trick.get("hands", Vector2.ZERO)
	var f: Vector2 = bike.rider.trick.get("feet", Vector2.ZERO)
	if maxf(h.x, h.y) > 0.75:
		bike._do_crash.call_deferred("Landed without your hands on the bars")
	elif maxf(f.x, f.y) > 0.8:
		bike._do_crash.call_deferred("Landed with a foot off the pedal")


func _show_label(delta: float) -> void:
	if kind != "" and ext > 0.5:
		_label.text = TRICKS[kind][0]
		_label_a = 1.0
	else:
		_label_a = move_toward(_label_a, 0.0, delta * 2.5)
	_label.modulate.a = _label_a
