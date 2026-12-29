class_name StartWheel
extends Control
## Start-flag wheel: hold G (or D-pad down) while riding and every start on the map shows on
## a ring round the middle of the screen: the map's own start, the roller line, and each start
## flag placed in the Workshop (shared with your build session). Point at one with the mouse
## or a stick and let go to ride from there; let go in the middle (or press Esc / B) to stay.
## It can also be opened from a button, or with a quick tap of G (hold = false): then a click
## picks, Esc cancels.
## The game is paused while it is open.

signal picked(entry: Dictionary)

const R_IN := 70.0
const R_OUT := 250.0
const DEAD := 45.0               # pointer this close to the middle: nothing selected
const FONT := 19
static var ACCENT: Color:
	get:
		return UiStyle.ACCENT

var entries: Array = []          # {name, xf: Transform3D, speed: float, kind: String, note: String}
var selected := -1
var _hold := false
var _action := ""
var _was_paused := false
var _stick := Vector2.ZERO
var _opened_ms := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false


func is_open() -> bool:
	return visible


## Show the wheel. hold: closes (and picks) when `action` is released.
func open(list: Array, hold: bool, action := "start_wheel") -> void:
	if list.is_empty():
		return
	entries = list
	_hold = hold
	_action = action
	selected = -1
	_stick = Vector2.ZERO
	_opened_ms = Time.get_ticks_msec()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	position = Vector2.ZERO
	size = get_viewport_rect().size
	_was_paused = get_tree().paused
	get_tree().paused = true
	visible = true
	grab_focus()
	queue_redraw()


func close(pick: bool) -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = _was_paused
	if pick and selected >= 0 and selected < entries.size():
		picked.emit(entries[selected])


func _process(_delta: float) -> void:
	if not visible:
		return
	# sticks: either one points at an entry
	var s := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	var l := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if l.length() > s.length():
		s = l
	if s.length() > 0.5:
		_stick = s
		_select_dir(s)
	if _hold and _action != "" and not Input.is_action_pressed(_action):
		if selected < 0 and _action == "start_wheel" and Time.get_ticks_msec() - _opened_ms < 300:
			_hold = false            # a quick tap: stay open, pick with a click
			queue_redraw()
		else:
			close(true)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var d := (event as InputEventMouseMotion).position - size * 0.5
		if d.length() < DEAD:
			_set_selected(-1)
		else:
			_select_dir(d)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			close(true)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			close(false)
		elif mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			# the scroll wheel steps round the ring
			var step := 1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1
			_set_selected(posmod((selected if selected >= 0 else (0 if step > 0 else 1)) + step, entries.size()))
	accept_event()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu") or event.is_action_pressed("menu_back") or event.is_action_pressed("ui_cancel"):
		close(false)
		get_viewport().set_input_as_handled()
	elif not _hold and event.is_action_pressed("ui_accept"):
		close(true)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey and (event as InputEventKey).pressed:
		var k := (event as InputEventKey).physical_keycode
		if k >= KEY_1 and k <= KEY_9 and k - KEY_1 < entries.size():
			_set_selected(k - KEY_1)
			close(true)
			get_viewport().set_input_as_handled()


func _select_dir(d: Vector2) -> void:
	var n := entries.size()
	# entry 0 is at the top, going clockwise
	var a := fposmod(atan2(d.x, -d.y), TAU)
	_set_selected(int(round(a / (TAU / n))) % n)


func _set_selected(i: int) -> void:
	if i != selected:
		selected = i
		queue_redraw()


func _angle(i: int) -> float:
	return TAU * i / entries.size()


func _draw() -> void:
	var c := size * 0.5
	var n := entries.size()
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.35))
	var font := get_theme_default_font()
	var seg := TAU / n
	for i in n:
		var a0 := _angle(i) - seg * 0.5 + 0.02
		var a1 := _angle(i) + seg * 0.5 - 0.02
		var pts := PackedVector2Array()
		var steps := maxi(4, int(48.0 / n) + 2)
		for k in steps + 1:
			var a := lerpf(a0, a1, float(k) / steps)
			pts.append(c + Vector2(sin(a), -cos(a)) * R_OUT)
		for k in range(steps, -1, -1):
			var a := lerpf(a0, a1, float(k) / steps)
			pts.append(c + Vector2(sin(a), -cos(a)) * R_IN)
		var on := i == selected
		draw_colored_polygon(pts, Color(ACCENT, 0.92) if on else Color(0.08, 0.09, 0.1, 0.78))
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.5 if on else 0.14), 2.0 if on else 1.0, true)
		# flag icon + name + note, at the middle of the segment
		var e: Dictionary = entries[i]
		var mid := c + Vector2(sin(_angle(i)), -cos(_angle(i))) * (R_IN + R_OUT) * 0.5
		var fs := FONT if n <= 10 else (16 if n <= 16 else 13)
		var name_s := str(e.get("name", ""))
		var flag := mid + Vector2(0, -fs * 1.15)
		var fc := Color.WHITE if on else _kind_colour(str(e.get("kind", "")))
		draw_line(flag + Vector2(-5, 8), flag + Vector2(-5, -9), fc, 2.0)
		draw_colored_polygon(PackedVector2Array([flag + Vector2(-5, -9), flag + Vector2(7, -5.5), flag + Vector2(-5, -2)]), fc)
		var max_w := clampf(R_OUT * seg * 0.62, 70.0, 190.0)
		draw_string(font, mid + Vector2(-max_w * 0.5, fs * 0.35), name_s, HORIZONTAL_ALIGNMENT_CENTER,
			max_w, fs, Color.WHITE)
		var note := str(e.get("note", ""))
		if note != "":
			draw_string(font, mid + Vector2(-max_w * 0.5, fs * 1.4), note, HORIZONTAL_ALIGNMENT_CENTER,
				max_w, fs - 5, Color(1, 1, 1, 0.85 if on else 0.55))
		if i < 9:
			draw_string(font, c + Vector2(sin(_angle(i)), -cos(_angle(i))) * (R_IN + 14) + Vector2(-4, 5),
				str(i + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.4))
	# middle: what letting go does
	draw_circle(c, R_IN - 8, Color(0.05, 0.05, 0.06, 0.85))
	var mid_text := "Ride here" if selected >= 0 else "Cancel"
	var sub := str(entries[selected].get("name", "")) if selected >= 0 else ("Let go to stay" if _hold else "Esc to close")
	var tw := font.get_string_size(mid_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 17).x
	draw_string(font, c + Vector2(-tw * 0.5, -2), mid_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 17,
		ACCENT if selected >= 0 else Color(1, 1, 1, 0.7))
	draw_string(font, c + Vector2(-(R_IN - 14), 16), sub, HORIZONTAL_ALIGNMENT_CENTER, (R_IN - 14) * 2.0, 12,
		Color(1, 1, 1, 0.55))
	var hint := "Point and let go  ·  scroll wheel or 1–9 to pick  ·  Esc to cancel" if _hold \
		else "Click a start  ·  scroll wheel or 1–9  ·  Esc to cancel"
	var hw := font.get_string_size(hint, HORIZONTAL_ALIGNMENT_CENTER, -1, 14).x
	draw_string(font, c + Vector2(-hw * 0.5, R_OUT + 34), hint, HORIZONTAL_ALIGNMENT_CENTER, -1, 14, Color(1, 1, 1, 0.7))


static func _kind_colour(kind: String) -> Color:
	match kind:
		"flag": return Color("#e8423a")
		"rollers": return Color("#4fc3f7")
		_: return Color("#c6e43a")
