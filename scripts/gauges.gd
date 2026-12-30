class_name Gauges
extends Control
## Ride gauges. mode picks what this one draws:
##   RIDE - the riding HUD's cockpit, bottom middle, unboxed: the speed between the two input dials,
##          like the middle of a pair of bars, with the fork's travel on the left end and the shock's on
##          the right. `inputs` off (Settings > Visuals > HUD "Input display") leaves just the speed.
##   ALL  - everything in a row on one panel (the replay)
## A crash turns the speed red.
## Reusable: drive it with show_state() from live riding or from replay data.

static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
static var ACCENT_TEXT: Color:
	get:
		return UiStyle.ACCENT_TEXT
const INK := UiStyle.STICKER_INK
const CREAM := UiStyle.STICKER_TEXT
const DIAL_BG := Color(0.08, 0.063, 0.047, 0.78)
const DIAL_RIM := Color(0.98, 0.96, 0.92, 0.85)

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

enum Mode { ALL, RIDE }
var mode := Mode.ALL
var _font: Font
var _small_font: Font
var _speed_w := 0.0            # the speed's slot: three digits wide, so it doesn't shift as it changes
var _crashed := false
var _panel_box: StyleBoxFlat

# layout: one panel; the speed, the two dials and the two bars share a centre line, and every
# small label shares one baseline
const PAD := 16.0
const H := 80.0
const MID := 33.0              # centre line of the dials and bars
const LABEL_Y := 67.0          # baseline of KM/H, STEER, BODY, F, R
const SPEED_PX := 44
const SMALL_PX := 13
const R := 17.0                # dial radius
const BAR_H := 34.0
const BAR_W := 7.0

# the cockpit
const RIDE_SIZE := Vector2(330.0, 86.0)
const RIDE_PX := 62            # the speed
const DIAL_OUT := 98.0         # middle to each dial
const BAR_OUT := 138.0         # middle to each travel bar
const GEAR_H := 27.0           # the gear and the revs, over the speed (a motorbike with gears)
const REV_BITS := 8            # each side of it

var inputs := true:            # (RIDE) the dials and travel bars either side of the speed
	set(value):
		if inputs != value:
			inputs = value
			queue_redraw()
var clutch_status := "":
	set(value):
		if clutch_status != value:
			clutch_status = value
			queue_redraw()
var gear := 0:                 # (RIDE) 1: first; 0: no gears, nothing drawn
	set(value):
		if gear != value:
			var tall := (gear > 0) != (value > 0)
			gear = value
			if tall:
				custom_minimum_size.y = RIDE_SIZE.y + (GEAR_H if gear > 0 else 0.0)
				offset_top = offset_bottom - custom_minimum_size.y
			queue_redraw()
var revs := 0.0:               # (RIDE) 0 ticking over .. 1 on the limiter
	set(value):
		value = snappedf(value, 0.5 / REV_BITS)
		if revs != value:
			revs = value
			queue_redraw()
var top_speed := 0:            # (RIDE) the fastest of this run, km/h
	set(value):
		if top_speed != value:
			top_speed = value
			queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UiStyle.slant_font()
	_small_font = UiStyle.caps_font()
	_speed_w = _font.get_string_size("888", HORIZONTAL_ALIGNMENT_LEFT, -1, SPEED_PX).x
	_panel_box = UiStyle.glass()
	custom_minimum_size = RIDE_SIZE if mode == Mode.RIDE else Vector2(_bars_x() + BAR_W * 2.0 + 8.0 + PAD, H)
	size = custom_minimum_size


func _dial_x(i: int) -> float:
	return PAD + _speed_w + 18.0 + R + i * (R * 2.0 + 18.0)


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


func _small(text: String, centre_x: float) -> void:
	var w := _small_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_PX).x
	_text(_small_font, Vector2(centre_x - w * 0.5, LABEL_Y), text, SMALL_PX, CREAM, 2)


## Text with a dark edge, so it reads over bright ground without a box behind it.
func _text(font: Font, pos: Vector2, t: String, px: int, col: Color, edge: int) -> void:
	draw_string_outline(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, edge * 2, INK)
	draw_string(font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _draw() -> void:
	if mode == Mode.RIDE:
		_draw_ride()
		return
	draw_style_box(_panel_box, Rect2(Vector2.ZERO, size))
	# speed: right-aligned in its slot, KM/H under it
	var t := str(maxi(_display_speed, 0))
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, SPEED_PX).x
	var unit := "CRASH" if _crashed else "KM/H"
	var uw := _small_font.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, SMALL_PX).x
	_text(_font, Vector2(PAD + _speed_w - w, MID + SPEED_PX * 0.36), t, SPEED_PX, ACCENT_TEXT if _crashed else CREAM, 2)
	_text(_small_font, Vector2(PAD + _speed_w - uw, LABEL_Y), unit, SMALL_PX, ACCENT_TEXT, 2)
	# a hairline between the speed and the inputs
	var dx := PAD + _speed_w + 9.0
	draw_line(Vector2(dx, 14.0), Vector2(dx, H - 14.0), Color(1, 1, 1, 0.1), 1.0)
	for i in 2:
		_draw_dial(i, _dial_x(i))
		_draw_bar(i, _bars_x() + i * (BAR_W + 9.0) + BAR_W * 0.5)


## The speed in the middle, "km/h" and this run's fastest under it; the bars' ends either side.
func _draw_ride() -> void:
	var mid := size.x * 0.5
	if gear > 0:
		_draw_gear(mid)
		draw_set_transform(Vector2(0.0, GEAR_H))
	var t := str(maxi(_display_speed, 0))
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, RIDE_PX).x
	_text(_font, Vector2(mid - w * 0.5, 54.0), t, RIDE_PX, ACCENT_TEXT if _crashed else CREAM, 4)
	var under := "km/h" if top_speed <= 0 else "km/h  ·  max %d" % top_speed
	var uw := _small_font.get_string_size(under, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	_text(_small_font, Vector2(mid - uw * 0.5, 76.0), under, 16, CREAM, 3)
	if inputs:
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			_draw_dial(i, mid + side * DIAL_OUT)
			_draw_bar(i, mid + side * BAR_OUT)


## The gear, and the revs closing in on it from both sides: when they meet, change up.
func _draw_gear(mid: float) -> void:
	if clutch_status != "":
		var label_width := _font.get_string_size(clutch_status, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		_text(_font, Vector2(mid - label_width * 0.5, 18.0), clutch_status, 15, ACCENT_TEXT, 2)
		if clutch_status != "CLUTCH":
			return
		for i in REV_BITS:
			draw_rect(Rect2(mid - REV_BITS * 4.0 + i * 8.0, 22.0, 6.0, 3.0), ACCENT_TEXT if i < revs * REV_BITS else Color(CREAM,0.3))
		return
	var full := revs > 0.93
	var t := str(gear)
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 32).x
	_text(_font, Vector2(mid - w * 0.5 - 1.0, 25.0), t, 32, ACCENT_TEXT if full else CREAM, 3)
	for side: float in [-1.0, 1.0]:
		for i in REV_BITS:
			var x := mid + side * (17.0 + 8.0 * (REV_BITS - 1 - i))
			var on := revs * REV_BITS >= i + 0.5
			var h := 7.0 + 0.6 * i
			var a := Vector2(x + side * 5.0, 17.0)
			var bit := PackedVector2Array([a, Vector2(x, 17.0), Vector2(x + 2.0, 17.0 - h), a + Vector2(2.0, -h)])
			var edge := bit.duplicate()
			edge.append(edge[0])
			draw_polyline(edge, INK, 3.0, true)
			draw_colored_polygon(bit, (ACCENT_TEXT if full or i >= REV_BITS - 1 else CREAM) if on else Color(CREAM, 0.22))


## Input dial i (0 steer, 1 body): where the stick / keys are pushing.
func _draw_dial(i: int, x: float) -> void:
	var c := Vector2(x, MID)
	draw_circle(c, R, DIAL_BG, true, -1.0, true)
	draw_arc(c, R + 1.5, 0, TAU, 40, INK, 2.0, true)
	draw_arc(c, R, 0, TAU, 40, DIAL_RIM, 2.0, true)
	draw_circle(c, 1.5, Color(1, 1, 1, 0.3))
	var at := c + (_steer if i == 0 else _body) * (R - 7.0)
	draw_circle(at, 7.0, INK, true, -1.0, true)
	draw_circle(at, 5.5, ACCENT, true, -1.0, true)
	_small(front_label if i == 0 else rear_label, c.x)


## Suspension bar i (0 fork, 1 shock): fills from the bottom with compression, red near bottom-out.
func _draw_bar(i: int, x: float) -> void:
	var top := MID - BAR_H * 0.5
	var left := x - BAR_W * 0.5
	draw_rect(Rect2(left - 1.5, top - 1.5, BAR_W + 3.0, BAR_H + 3.0), INK)
	var f: float = _susp.x if i == 0 else _susp.y
	draw_rect(Rect2(left, top + BAR_H * (1.0 - f), BAR_W, BAR_H * f), ACCENT_TEXT if f >= 0.91 else CREAM)
	_small("F" if i == 0 else "R", x)
