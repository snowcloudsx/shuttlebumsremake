class_name PocketPlayer
extends Control
## The pause menu's device: a pocket music player held up over the paused world. A cream body,
## a small screen at the top (hud.gd puts the menu list in `screen`) and a click wheel below:
## the centre button selects, the top of the ring is MENU (back), the sides are previous / next,
## the bottom is play / pause. Dragging round the ring (or the mouse wheel anywhere on the
## device) scrolls. Our own design in the Loam colours: no maker's name or logo on it.

signal scrolled(step: int)        # +1 down the list / louder, -1 up / quieter
signal select_pressed
signal menu_pressed
signal play_pressed
signal prev_pressed
signal next_pressed

const W := 360.0
const H := 640.0
const BODY := Color("#ebe3d5")
const BODY_EDGE := Color("#c9bfae")
const BEZEL := Color(0.09, 0.07, 0.055)
const SCREEN_RECT := Rect2(26, 26, W - 52, 316)
const WHEEL_C := Vector2(W * 0.5, 498)
const WHEEL_R := 116.0
const CENTRE_R := 42.0
const STEP_ANGLE := 0.42         # radians of ring drag per list step
const MARK := Color(0.55, 0.50, 0.44)

var screen: Control              # the menu goes in here (clipped to the screen)
var _drag := false
var _drag_angle := 0.0
var _drag_sum := 0.0
var _press_at := Vector2.ZERO
var _press_part := ""
var _lit := ""                    # the wheel part being pressed (drawn darker)


func _init() -> void:
	custom_minimum_size = Vector2(W, H)
	size = Vector2(W, H)
	mouse_filter = Control.MOUSE_FILTER_STOP
	screen = Control.new()
	screen.position = SCREEN_RECT.position + Vector2(4, 4)
	screen.size = SCREEN_RECT.size - Vector2(8, 8)
	screen.clip_contents = true
	add_child(screen)


func _draw() -> void:
	# soft shadow, body, a thin lighter rim along the top
	var body := StyleBoxFlat.new()
	body.bg_color = BODY
	body.set_corner_radius_all(38)
	body.border_color = BODY_EDGE
	body.set_border_width_all(2)
	body.shadow_color = Color(0, 0, 0, 0.45)
	body.shadow_size = 26
	body.shadow_offset = Vector2(0, 10)
	body.anti_aliasing = true
	draw_style_box(body, Rect2(Vector2.ZERO, size))
	var sheen := StyleBoxFlat.new()
	sheen.bg_color = Color(1, 1, 1, 0.0)
	sheen.border_color = Color(1, 1, 1, 0.55)
	sheen.border_width_top = 2
	sheen.set_corner_radius_all(36)
	draw_style_box(sheen, Rect2(Vector2(3, 3), size - Vector2(6, 6)))
	# screen: dark bezel round a pale display
	var bez := StyleBoxFlat.new()
	bez.bg_color = BEZEL
	bez.set_corner_radius_all(10)
	draw_style_box(bez, SCREEN_RECT)
	var lcd := StyleBoxFlat.new()
	lcd.bg_color = Color("#f4efe6")
	lcd.set_corner_radius_all(6)
	draw_style_box(lcd, SCREEN_RECT.grow(-4))

	# click wheel: a slightly darker ring with a hairline edge, labels at the four points
	var ring := Color("#f7f2ea")
	draw_circle(WHEEL_C, WHEEL_R + 1.5, BODY_EDGE, true, -1.0, true)
	draw_circle(WHEEL_C, WHEEL_R, ring, true, -1.0, true)
	if _lit in ["menu", "prev", "next", "play"]:
		var dirs := {"menu": -PI * 0.5, "next": 0.0, "play": PI * 0.5, "prev": PI}
		var a: float = dirs[_lit]
		var pts := PackedVector2Array([WHEEL_C])
		for i in 17:
			var t := a - PI * 0.25 + PI * 0.5 * i / 16.0
			pts.append(WHEEL_C + Vector2(cos(t), sin(t)) * WHEEL_R)
		draw_colored_polygon(pts, Color(0, 0, 0, 0.06))
	var f := UiStyle.bold_font()
	draw_string(f, WHEEL_C + Vector2(-40, -WHEEL_R + 30), "MENU", HORIZONTAL_ALIGNMENT_CENTER, 80, 17, MARK)
	_skip_icon(WHEEL_C + Vector2(WHEEL_R - 30, 0), 1.0)
	_skip_icon(WHEEL_C + Vector2(-WHEEL_R + 30, 0), -1.0)
	_play_pause_icon(WHEEL_C + Vector2(0, WHEEL_R - 28))
	# centre button: body colour, a faint ring
	draw_circle(WHEEL_C, CENTRE_R + 1.5, Color(BODY_EDGE, 0.8), true, -1.0, true)
	draw_circle(WHEEL_C, CENTRE_R, BODY.darkened(0.06) if _lit == "centre" else BODY, true, -1.0, true)


func _skip_icon(c: Vector2, dir: float) -> void:
	for k in 2:
		var x := c.x + dir * (k * 8.0 - 8.0)
		draw_colored_polygon(PackedVector2Array([Vector2(x, c.y - 6), Vector2(x + dir * 9, c.y),
			Vector2(x, c.y + 6)]), MARK)
	draw_rect(Rect2(c.x + dir * 10.0 - 1.0, c.y - 6, 2.5, 12), MARK)


func _play_pause_icon(c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([Vector2(c.x - 13, c.y - 6), Vector2(c.x - 4, c.y),
		Vector2(c.x - 13, c.y + 6)]), MARK)
	draw_rect(Rect2(c.x + 2, c.y - 6, 3, 12), MARK)
	draw_rect(Rect2(c.x + 8, c.y - 6, 3, 12), MARK)


func _part_at(p: Vector2) -> String:
	var d := p - WHEEL_C
	var r := d.length()
	if r <= CENTRE_R:
		return "centre"
	if r > WHEEL_R:
		return ""
	var a := d.angle()       # 0 right, +PI/2 down
	if absf(a) < PI * 0.25:
		return "next"
	if absf(a) > PI * 0.75:
		return "prev"
	return "play" if a > 0.0 else "menu"


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb:
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			scrolled.emit(1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			accept_event()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_press_part = _part_at(mb.position)
			if _press_part == "":
				return
			_press_at = mb.position
			_drag = _press_part != "centre"
			_drag_angle = (mb.position - WHEEL_C).angle()
			_drag_sum = 0.0
			_lit = _press_part
			queue_redraw()
			accept_event()
		elif _press_part != "":
			# a click (not a drag round the ring) presses the part under it
			if absf(_drag_sum) < STEP_ANGLE * 0.5:
				match _press_part:
					"centre": select_pressed.emit()
					"menu": menu_pressed.emit()
					"play": play_pressed.emit()
					"prev": prev_pressed.emit()
					"next": next_pressed.emit()
			_drag = false
			_press_part = ""
			_lit = ""
			queue_redraw()
			accept_event()
	var mm := event as InputEventMouseMotion
	if mm and _drag:
		var a := (mm.position - WHEEL_C).angle()
		var da := wrapf(a - _drag_angle, -PI, PI)
		_drag_angle = a
		var before := floori(_drag_sum / STEP_ANGLE)
		_drag_sum += da
		var after := floori(_drag_sum / STEP_ANGLE)
		if after != before:
			_lit = ""        # it's a scroll, not a button press
			queue_redraw()
			scrolled.emit(signi(after - before))
		accept_event()
