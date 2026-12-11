class_name Tricks
extends CanvasLayer
## Tricks (BETA, Settings > Beta > Tricks). A "trick stick" picks and drives a trick in the air:
##   mouse:     hold the right button and move the mouse (how far = how far you extend)
##   keyboard:  hold Shift and use the arrow keys
##   pad:       hold X and use the right stick
## up = no-hander, down = tuck no-hander, up-left / up-right = can-can (left / right foot over),
## down-left / down-right = one-footer (left / right foot off). Straight left / right is kept for
## tailwhips later.
##
## Physics rules, not animations: hands and feet travel out and back at a real speed (springs in
## the rider pose); while a hand is off the bar there is no steering or whipping; landing with a
## hand off the bar or a foot off its pedal is a crash. Tricks start only in the air.

const FULL_MOUSE := 110.0        # pixels of mouse travel for a full stick (user: more sensitive)
const OUT_RATE := 4.8            # extension per second going out (~0.2 s to full)
const BACK_RATE := 4.2           # ... and coming back (~0.25 s)
const KEY_RATE := 3.0            # how fast Shift + arrows push the stick
## kind -> [label, hands (left, right), feet (left, right), stick direction]
const TRICKS := {
	"no_hander": ["NO-HANDER", Vector2(1, 1), Vector2.ZERO, Vector2(0, 1)],
	"tuck": ["TUCK NO-HANDER", Vector2(1, 1), Vector2.ZERO, Vector2(0, -1)],
	"canacan_l": ["CAN-CAN", Vector2.ZERO, Vector2(1, 0), Vector2(-0.71, 0.71)],
	"canacan_r": ["CAN-CAN", Vector2.ZERO, Vector2(0, 1), Vector2(0.71, 0.71)],
	"one_foot_l": ["ONE-FOOTER", Vector2.ZERO, Vector2(1, 0), Vector2(-0.71, -0.71)],
	"one_foot_r": ["ONE-FOOTER", Vector2.ZERO, Vector2(0, 1), Vector2(0.71, -0.71)],
}

var bike: Bike
var hud: Node
var enabled := true
var stick := Vector2.ZERO        # the trick stick, x right / y up, length 0..1
var ext := 0.0                   # how far the current trick is out, 0..1 (spring-timed)
var kind := ""
var _mouse_held := false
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
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed and _riding():
			_mouse_held = true
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			get_viewport().set_input_as_handled()
		elif not event.pressed and _mouse_held:
			_release_mouse()
	elif event is InputEventMouseMotion and _mouse_held:
		stick = (stick + Vector2(event.relative.x, -event.relative.y) / FULL_MOUSE).limit_length(1.0)


func _release_mouse() -> void:
	_mouse_held = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Runs after Main has read the controls (child of Main), so it can take steering away.
func _physics_process(delta: float) -> void:
	if not _riding():
		if _mouse_held:
			_release_mouse()
		_set_contacts(0.0)
		ext = 0.0
		stick = Vector2.ZERO
		return
	var shift := Input.is_physical_key_pressed(KEY_SHIFT)
	var pad := Input.is_joy_button_pressed(0, JOY_BUTTON_X)
	var held := _mouse_held or shift or pad
	if shift:
		var keys := Vector2(Input.get_axis("whip_left", "whip_right"), Input.get_axis("lean_back", "lean_forward"))
		if keys != Vector2.ZERO:
			stick = (stick + keys.normalized() * KEY_RATE * delta).limit_length(1.0)
	if pad:
		stick = Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), -Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)).limit_length(1.0)
	if not held:
		stick = Vector2.ZERO
	if shift or pad:
		# the arrows / right stick drive the trick, not the lean and whip
		bike.in_pitch = 0.0
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	var air := bike.since_ground > 0.12
	# the stick's direction picks the trick (every direction maps to one); pointing somewhere
	# else mid-air pulls the current trick back in and starts the new one
	var wanted_kind := _nearest(stick) if stick.length() > 0.12 else ""
	if ext < 0.03 and wanted_kind != "" and air:
		kind = wanted_kind
	var want := 0.0
	if held and air and kind != "" and wanted_kind == kind:
		want = clampf((stick.length() - 0.1) / 0.5, 0.0, 1.0)      # full at ~65 px of mouse
	ext = move_toward(ext, want, (OUT_RATE if want > ext else BACK_RATE) * delta)
	if ext <= 0.0:
		kind = ""
	_set_contacts(ext)
	# hands off the bars: nothing to steer or whip with
	var hands: Vector2 = bike.rider.trick.get("hands", Vector2.ZERO)
	if maxf(hands.x, hands.y) > 0.5:
		bike.in_steer = 0.0
		bike.in_whip = 0.0
		bike.in_rear_whip = 0.0
	_show_label(delta)


## Four wide sectors, no gaps: up = no-hander, down = tuck; to the side, the upper half is the
## can-can and the lower half the one-footer (left or right foot by side).
func _nearest(s: Vector2) -> String:
	var a := rad_to_deg(atan2(s.y, s.x))      # 0 = right, 90 = up
	if a > 50.0 and a < 130.0:
		return "no_hander"
	if a < -50.0 and a > -130.0:
		return "tuck"
	var left := absf(a) > 90.0
	if s.y >= 0.0:
		return "canacan_l" if left else "canacan_r"
	return "one_foot_l" if left else "one_foot_r"


func _set_contacts(amount: float) -> void:
	if bike == null or bike.rider == null:
		return
	if kind == "" or amount <= 0.0:
		if not bike.rider.trick.is_empty():
			bike.rider.trick = {}
		return
	var t: Array = TRICKS[kind]
	bike.rider.trick = {"kind": kind, "hands": (t[1] as Vector2) * amount, "feet": (t[2] as Vector2) * amount}


## Landing: hands must be back on the bars and feet on the pedals.
func _on_landed(_compression: float) -> void:
	if not enabled or bike.is_crashed:
		return
	var h: Vector2 = bike.rider.trick.get("hands", Vector2.ZERO)
	var f: Vector2 = bike.rider.trick.get("feet", Vector2.ZERO)
	if maxf(h.x, h.y) > 0.5:
		bike._do_crash.call_deferred("Landed without your hands on the bars")
	elif maxf(f.x, f.y) > 0.55:
		bike._do_crash.call_deferred("Landed with a foot off the pedal")


func _show_label(delta: float) -> void:
	if kind != "" and ext > 0.35:
		_label.text = TRICKS[kind][0]
		_label_a = 1.0
	else:
		_label_a = move_toward(_label_a, 0.0, delta * 2.5)
	_label.modulate.a = _label_a
