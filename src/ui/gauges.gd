class_name Gauges
extends Control
## Ride gauge cluster (bottom-left): big speed + KM/H, STEER and BODY input dials with an orange
## dot, thin F / R suspension bars, and a red CRASH tag above the speed.
## Reusable: drive it with show_state() from live riding or from replay data.

const ORANGE := Color("#de7a3e")       # clay (Loam palette)
const DIAL_BG := Color(0.12, 0.12, 0.13, 0.75)
const DIAL_RIM := Color(1, 1, 1, 0.18)
const BAR_BG := Color(1, 1, 1, 0.16)
const BAR_FG := Color(1, 1, 1, 0.85)
const LABEL := Color(1, 1, 1, 0.55)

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

var _speed_label: Label
var _unit_label: Label
var _crash_label: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(300, 96)
	size = custom_minimum_size
	_speed_label = _mk_label(52, Color.WHITE)
	_speed_label.position = Vector2(0, 14)
	_unit_label = _mk_label(12, Color(1, 1, 1, 0.7))
	_unit_label.text = "KM/H"
	_crash_label = _mk_label(16, Color(1.0, 0.25, 0.2))
	_crash_label.text = "CRASH"
	_crash_label.position = Vector2(2, -6)
	_crash_label.visible = false


func _mk_label(size_px: int, col: Color) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(l)
	return l


## speed_kmh >= 0; steer, body in -1..1 (x, optional y); susp_f, susp_r in 0..1 (1 = fully compressed).
func show_state(speed_kmh: float, steer: float, body: float, susp_f: float, susp_r: float, crashed: bool,
		steer_y := 0.0, body_y := 0.0) -> void:
	var speed := roundi(speed_kmh)
	if speed != _display_speed:
		_display_speed = speed
		_speed_label.text = str(speed)
		var w := _speed_label.get_theme_font("font").get_string_size(_speed_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 52).x
		_unit_label.position.x = w + 6.0
		_unit_label.position.y = 46.0
	if _crash_label.visible != crashed:
		_crash_label.visible = crashed
	var front := Vector2(clampf(steer, -1, 1), clampf(steer_y, -1, 1)).snapped(Vector2.ONE / 24.0)
	var rear := Vector2(clampf(body, -1, 1), clampf(body_y, -1, 1)).snapped(Vector2.ONE / 24.0)
	var travel := Vector2(clampf(susp_f, 0, 1), clampf(susp_r, 0, 1)).snapped(Vector2.ONE / 96.0)
	if front != _steer or rear != _body or travel != _susp:
		_steer = front
		_body = rear
		_susp = travel
		queue_redraw()


func _draw() -> void:
	var font := get_theme_default_font()
	var x0 := 140.0
	var cy := 50.0
	var r := 19.0
	for i in 2:
		var c := Vector2(x0 + i * 56.0, cy)
		draw_circle(c, r, DIAL_BG)
		draw_arc(c, r, 0, TAU, 40, DIAL_RIM, 1.5, true)
		var v: Vector2 = _steer if i == 0 else _body
		draw_circle(c + v * (r - 7.0), 5.5, ORANGE)
		var t := front_label if i == 0 else rear_label
		var sz := font.get_string_size(t, HORIZONTAL_ALIGNMENT_CENTER, -1, 9)
		draw_string(font, c + Vector2(-sz.x * 0.5, r + 15), t, HORIZONTAL_ALIGNMENT_CENTER, -1, 9, LABEL)
	# suspension bars: fill from the bottom with compression
	for i in 2:
		var bx := x0 + 2 * 56.0 - 8.0 + i * 12.0
		var top := cy - 24.0
		var h := 48.0
		draw_rect(Rect2(bx, top, 5, h), BAR_BG)
		var f: float = _susp.x if i == 0 else _susp.y
		var fill := Color(1.0, 0.25, 0.2) if f >= 0.91 else BAR_FG
		draw_rect(Rect2(bx, top + h * (1.0 - f), 5, h * f), fill)
		var t := "F" if i == 0 else "R"
		draw_string(font, Vector2(bx - 1, top + h + 15), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 9, LABEL)
