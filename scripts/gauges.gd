class_name Gauges
extends Control
## Ride gauges. mode picks what this one draws:
##   SPEED  - the speed and KM/H on their own, unboxed (the riding HUD's bottom-left)
##   INPUTS - STEER and BODY input dials with an orange dot and F / R suspension bars, unboxed
##            (the riding HUD's bottom-middle, Settings > Screen "Input display")
##   ALL    - everything on one panel (the replay)
## A crash turns the speed red and reads CRASH.
## Reusable: drive it with show_state() from live riding or from replay data.

const ORANGE := Color("#de7a3e")       # clay (Loam palette)
const DIAL_BG := Color(0.12, 0.12, 0.13, 0.75)
const DIAL_RIM := Color(1, 1, 1, 0.18)
const BAR_BG := Color(0.1, 0.1, 0.1, 0.35)
const BAR_FG := Color(1, 1, 1, 0.85)
const LABEL := Color(1, 1, 1, 0.75)

var _display_speed := -1
var _steer := Vector2.ZERO
var _body := Vector2.ZERO
var _susp := Vector2.ZERO       # x = front, y = rear, 0..1 compression
var front_label := "STEER":
	set(value):
		if front_label != value:
			front_label = value
			queue_redraw()
var rear_label := "BODY":
	set(value):
		if rear_label != value:
			rear_label = value
			queue_redraw()

enum Mode { ALL, SPEED, INPUTS }
var mode := Mode.ALL
var _font: Font
var _speed_w := 0.0            # the speed's slot: three digits wide, so it doesn't shift as it changes
var _crashed := false

# layout: one panel; the speed, the two dials and the two bars share a centre line, and every
# small label shares one baseline
const PAD := 16.0
const H := 80.0
const MID := 33.0              # centre line of the dials and bars
const LABEL_Y := 66.0          # baseline of KM/H, STEER, BODY, F, R
const SPEED_PX := 40
const SMALL_PX := 10
const R := 16.0                # dial radius
const BAR_H := 34.0
const BAR_W := 5.0
const PANEL := Color(0.07, 0.055, 0.042, 0.62)     # the online chip's colour (net_hud.gd)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	_speed_w = _font.get_string_size("888", HORIZONTAL_ALIGNMENT_LEFT, -1, SPEED_PX).x
	match mode:
		Mode.SPEED:
			custom_minimum_size = Vector2(_speed_w + 4.0, H - 10.0)
		_:
			custom_minimum_size = Vector2(_bars_x() + BAR_W * 2.0 + 8.0 + PAD, H)
	size = custom_minimum_size


func _dial_x(i: int) -> float:
	var x0 := PAD if mode == Mode.INPUTS else PAD + _speed_w + 18.0
	return x0 + R + i * (R * 2.0 + 16.0)


func _bars_x() -> float:
	return _dial_x(1) + R + 18.0


## speed_kmh >= 0; steer, body in -1..1 (x, optional y); susp_f, susp_r in 0..1 (1 = fully compressed).
func show_state(speed_kmh: float, steer: float, body: float, susp_f: float, susp_r: float, crashed: bool,
		steer_y := 0.0, body_y := 0.0) -> void:
	var speed := roundi(speed_kmh)
	var front := Vector2(clampf(steer, -1, 1), clampf(steer_y, -1, 1)).snapped(Vector2.ONE / 24.0)
	var rear := Vector2(clampf(body, -1, 1), clampf(body_y, -1, 1)).snapped(Vector2.ONE / 24.0)
	var travel := Vector2(clampf(susp_f, 0, 1), clampf(susp_r, 0, 1)).snapped(Vector2.ONE / 96.0)
	if speed != _display_speed or crashed != _crashed or front != _steer or rear != _body or travel != _susp:
		_display_speed = speed
		_crashed = crashed
		_steer = front
		_body = rear
		_susp = travel
		queue_redraw()


func _small(text: String, centre_x: float, col := LABEL) -> void:
	var w := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_PX).x
	_text(Vector2(centre_x - w * 0.5, LABEL_Y), text, SMALL_PX, col)


## Text with a soft drop shadow, so it reads over bright ground without a box behind it.
func _text(pos: Vector2, t: String, px: int, col: Color) -> void:
	draw_string(_font, pos + Vector2(1.5, 1.5), t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, Color(0, 0, 0, 0.5 * col.a))
	draw_string(_font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _draw() -> void:
	if mode == Mode.ALL:
		var panel := StyleBoxFlat.new()
		panel.bg_color = PANEL
		panel.set_corner_radius_all(8)
		draw_style_box(panel, Rect2(Vector2.ZERO, size))
	if mode != Mode.INPUTS:
		# speed: right-aligned in its slot, KM/H under it
		var px := PAD if mode == Mode.ALL else 0.0
		var t := str(maxi(_display_speed, 0))
		var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, SPEED_PX).x
		var red := Color(1.0, 0.36, 0.3)
		var unit := "CRASH" if _crashed else "KM/H"
		var uw := _font.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_PX).x
		if mode == Mode.SPEED:
			# on its own: left-aligned to the screen edge, bigger, unit tucked under
			var big := SPEED_PX + 8
			_text(Vector2(0, 44), t, big, red if _crashed else Color.WHITE)
			_text(Vector2(2, 62), unit, SMALL_PX + 1, red if _crashed else Color(1, 1, 1, 0.75))
			return
		_text(Vector2(px + _speed_w - w, MID + SPEED_PX * 0.36), t, SPEED_PX, red if _crashed else Color.WHITE)
		draw_string(_font, Vector2(px + _speed_w - uw, LABEL_Y), unit, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_PX,
			red if _crashed else LABEL)
		# a hairline between the speed and the inputs
		var dx := PAD + _speed_w + 9.0
		draw_line(Vector2(dx, 14.0), Vector2(dx, H - 14.0), Color(1, 1, 1, 0.1), 1.0)
	# input dials: where the stick / keys are pushing
	for i in 2:
		var c := Vector2(_dial_x(i), MID)
		draw_circle(c, R, DIAL_BG)
		draw_arc(c, R, 0, TAU, 40, DIAL_RIM, 1.5, true)
		draw_circle(c, 1.5, Color(1, 1, 1, 0.25))
		var v: Vector2 = _steer if i == 0 else _body
		draw_circle(c + v * (R - 6.0), 5.0, ORANGE)
		_small(front_label if i == 0 else rear_label, c.x)
	# suspension bars: fill from the bottom with compression, red near bottom-out
	for i in 2:
		var bx := _bars_x() + i * (BAR_W + 8.0)
		var top := MID - BAR_H * 0.5
		draw_rect(Rect2(bx, top, BAR_W, BAR_H), BAR_BG)
		var f: float = _susp.x if i == 0 else _susp.y
		var fill := Color(1.0, 0.36, 0.3) if f >= 0.91 else BAR_FG
		draw_rect(Rect2(bx, top + BAR_H * (1.0 - f), BAR_W, BAR_H * f), fill)
		_small("F" if i == 0 else "R", bx + BAR_W * 0.5)
