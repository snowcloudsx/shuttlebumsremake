class_name TouchControls
extends CanvasLayer
## On-screen controls for touch screens (mobile web). Drives the same input actions
## as keyboard / gamepad by feeding InputEventAction through Input.parse_input_event,
## so Input.get_action_strength / is_action_pressed and _unhandled_input all see them.
##
## Layout (multi-touch, each finger tracked separately):
##   left stick   - X: steer_left / steer_right, up: throttle, down: brake
##   right stick  - X: whip_left / whip_right, Y: lean_forward (up) / lean_back (down)
##   POP button   - next to the right stick, hold to load, release to pop
##   1 2 3        - trick buttons, above POP
##   reset / menu - small buttons, top right
##
## Shown when the device has a touch screen, or with `-- --touch` for desktop testing
## (with --touch, the mouse also works as one finger).

const STICK_RADIUS := 0.11      # of screen height
const KNOB_RADIUS := 0.045
const DEAD_ZONE := 0.12
const POP_RADIUS := 0.07
const SMALL_RADIUS := 0.035
const TRICK_RADIUS := 0.045
const COL_BASE := Color(1, 1, 1, 0.16)
const COL_RING := Color(1, 1, 1, 0.45)
const COL_ACTIVE := Color(1, 1, 1, 0.55)

var _pad: _Pad
var _mouse_test := false

# finger index -> control id ("ls", "rs", "pop", "reset", "menu")
var _fingers := {}
# control id -> stick state
var _sticks := {
	"ls": {"origin": Vector2.ZERO, "home": Vector2.ZERO, "vec": Vector2.ZERO, "finger": -1},
	"rs": {"origin": Vector2.ZERO, "home": Vector2.ZERO, "vec": Vector2.ZERO, "finger": -1},
}
var _held := {"pop": false, "reset": false, "menu": false, "trick_1": false, "trick_2": false, "trick_3": false}
# last strength sent per action, so we only send changes
var _sent := {}


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	var forced := OS.get_cmdline_user_args().has("--touch")
	_mouse_test = forced
	visible = forced or DisplayServer.is_touchscreen_available()
	_pad = _Pad.new()
	_pad.owner_ctl = self
	_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pad)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _layout() -> void:
	var s := _pad.get_viewport_rect().size
	var h := s.y
	_sticks["ls"]["home"] = Vector2(h * 0.20, h * 0.76)
	_sticks["rs"]["home"] = Vector2(s.x - h * 0.20, h * 0.76)
	for id: String in _sticks:
		if _sticks[id]["finger"] == -1:
			_sticks[id]["origin"] = _sticks[id]["home"]
	_pad.queue_redraw()


func _btn_pos(id: String) -> Vector2:
	var s := _pad.get_viewport_rect().size
	var h := s.y
	match id:
		"pop": return Vector2(s.x - h * 0.46, h * 0.84)
		"trick_1": return Vector2(s.x - h * 0.56, h * 0.66)
		"trick_2": return Vector2(s.x - h * 0.45, h * 0.60)
		"trick_3": return Vector2(s.x - h * 0.33, h * 0.56)
		"reset": return Vector2(s.x - h * 0.16, h * 0.08)
		"menu": return Vector2(s.x - h * 0.06, h * 0.08)
	return Vector2.ZERO


func _btn_radius(id: String) -> float:
	var h := _pad.get_viewport_rect().size.y
	return h * (POP_RADIUS if id == "pop" else (TRICK_RADIUS if id.begins_with("trick") else SMALL_RADIUS))


# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _mouse_test:
		event = _mouse_as_touch(event)
		if event == null:
			return
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			if _touch_down(e.index, e.position):
				get_viewport().set_input_as_handled()
		elif _fingers.has(e.index):
			_touch_up(e.index)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if _fingers.has(d.index):
			_touch_move(d.index, d.position)
			get_viewport().set_input_as_handled()


func _mouse_as_touch(event: InputEvent) -> InputEvent:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var t := InputEventScreenTouch.new()
		t.index = 99
		t.pressed = event.pressed
		t.position = event.position
		return t
	if event is InputEventMouseMotion and _fingers.has(99):
		var d := InputEventScreenDrag.new()
		d.index = 99
		d.position = event.position
		return d
	return event


func _touch_down(finger: int, pos: Vector2) -> bool:
	var paused := get_tree().paused
	# small buttons first (menu works while paused so the menu can be closed)
	for id: String in ["menu", "reset", "pop", "trick_1", "trick_2", "trick_3"]:
		if paused and id != "menu":
			continue
		if pos.distance_to(_btn_pos(id)) <= _btn_radius(id) * 1.25:
			_fingers[finger] = id
			_held[id] = true
			_send(id, 1.0)
			_pad.queue_redraw()
			return true
	if paused:
		return false
	# sticks float: touching anywhere in the left / right lower area grabs that stick
	var s := _pad.get_viewport_rect().size
	if pos.y < s.y * 0.35:
		return false
	var id := "ls" if pos.x < s.x * 0.5 else "rs"
	if _sticks[id]["finger"] != -1:
		return false
	_fingers[finger] = id
	_sticks[id]["finger"] = finger
	_sticks[id]["origin"] = pos
	_sticks[id]["vec"] = Vector2.ZERO
	_pad.queue_redraw()
	return true


func _touch_move(finger: int, pos: Vector2) -> void:
	var id: String = _fingers[finger]
	if not _sticks.has(id):
		return
	var r := _pad.get_viewport_rect().size.y * STICK_RADIUS
	var v: Vector2 = (pos - _sticks[id]["origin"]) / r
	_sticks[id]["vec"] = v.limit_length(1.0)
	_apply_stick(id)
	_pad.queue_redraw()


func _touch_up(finger: int) -> void:
	var id: String = _fingers[finger]
	_fingers.erase(finger)
	if _sticks.has(id):
		_sticks[id]["finger"] = -1
		_sticks[id]["vec"] = Vector2.ZERO
		_sticks[id]["origin"] = _sticks[id]["home"]
		_apply_stick(id)
	else:
		_held[id] = false
		_send(id, 0.0)
	_pad.queue_redraw()


func _apply_stick(id: String) -> void:
	var v: Vector2 = _sticks[id]["vec"]
	var x := _dz(v.x)
	var y := _dz(v.y)
	if id == "ls":
		_send("steer_left", maxf(-x, 0.0))
		_send("steer_right", maxf(x, 0.0))
		_send("throttle", maxf(-y, 0.0))
		_send("brake", maxf(y, 0.0))
	else:
		_send("whip_left", maxf(-x, 0.0))
		_send("whip_right", maxf(x, 0.0))
		_send("lean_forward", maxf(-y, 0.0))
		_send("lean_back", maxf(y, 0.0))


func _dz(a: float) -> float:
	if absf(a) < DEAD_ZONE:
		return 0.0
	return signf(a) * (absf(a) - DEAD_ZONE) / (1.0 - DEAD_ZONE)


func _send(action: String, strength: float) -> void:
	if is_equal_approx(_sent.get(action, 0.0), strength):
		return
	_sent[action] = strength
	var e := InputEventAction.new()
	e.action = action
	e.pressed = strength > 0.0
	e.strength = strength
	Input.parse_input_event(e)


func _notification(what: int) -> void:
	# release everything if the app loses focus mid-touch (tab switch, phone call)
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		for f: int in _fingers.keys():
			_touch_up(f)


# ------------------------------------------------------------------ drawing

class _Pad extends Control:
	var owner_ctl: TouchControls

	func _draw() -> void:
		var c := owner_ctl
		var h := get_viewport_rect().size.y
		var paused := get_tree().paused
		if not paused:
			for id: String in c._sticks:
				var st: Dictionary = c._sticks[id]
				var o: Vector2 = st["origin"]
				var r := h * TouchControls.STICK_RADIUS
				draw_circle(o, r, TouchControls.COL_BASE)
				draw_arc(o, r, 0, TAU, 48, TouchControls.COL_RING, 2.0, true)
				var knob: Vector2 = o + (st["vec"] as Vector2) * r
				draw_circle(knob, h * TouchControls.KNOB_RADIUS,
					TouchControls.COL_ACTIVE if st["finger"] != -1 else TouchControls.COL_RING)
			_button("pop", "POP")
			_button("reset", "R")
			for i in 3:
				_button("trick_%d" % (i + 1), str(i + 1))
		_button("menu", "≡")

	func _button(id: String, text: String) -> void:
		var c := owner_ctl
		var p := c._btn_pos(id)
		var r := c._btn_radius(id)
		draw_circle(p, r, TouchControls.COL_ACTIVE if c._held[id] else TouchControls.COL_BASE)
		draw_arc(p, r, 0, TAU, 40, TouchControls.COL_RING, 2.0, true)
		if text == "≡":           # no glyph for it in the UI font: draw the menu icon
			var t := Icons.tex("menu", 64)
			var side := r * 1.1
			draw_texture_rect(t, Rect2(p - Vector2(side, side) * 0.5, Vector2(side, side)), false)
			return
		var font := get_theme_default_font()
		var fs := int(r * (0.55 if id == "pop" else 0.9))
		var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
		draw_string(font, p + Vector2(-sz.x * 0.5, fs * 0.35), text, HORIZONTAL_ALIGNMENT_CENTER, -1, fs, Color.WHITE)

	func _process(_d: float) -> void:
		# redraw when pause state flips (menu open / closed)
		var p := get_tree().paused
		if p != get_meta("p", false):
			set_meta("p", p)
			queue_redraw()
