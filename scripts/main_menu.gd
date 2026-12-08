class_name MainMenu
extends Control
## Title screen shown at launch (and from Pause > Main menu), styled like the game in the
## reference videos: big title top-left, orange map name, full-width rows with an orange
## highlight + accent bar on the focused row and grey hints on the right. The paused world
## stays visible behind a dark gradient on the left.

signal ride_pressed
signal rollers_pressed
signal workshop_pressed
signal garage_pressed
signal body_pressed
signal settings_pressed
signal quit_pressed

const ORANGE := Color(0.95, 0.47, 0.16)
const ROW_W := 420.0

var map_name := "Green Hills"
var _rows: Array[Button] = []
var _rollers: Button
var _list: VBoxContainer


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	# dark gradient on the left so the menu reads over the world
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.03, 0.04, 0.88))
	g.set_color(1, Color(0.03, 0.03, 0.04, 0.0))
	g.add_point(0.45, Color(0.03, 0.03, 0.04, 0.7))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	bg.offset_right = 900
	add_child(bg)

	var col := VBoxContainer.new()
	col.position = Vector2(64, 60)
	col.add_theme_constant_override("separation", 0)
	add_child(col)
	var title := _text("MTB SIM", 64, Color.WHITE)
	col.add_child(title)
	var sub := _text(map_name.to_upper(), 15, ORANGE)
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	col.add_child(gap)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	col.add_child(_list)
	_row("RIDE", "ridge start", func() -> void: ride_pressed.emit())
	_rollers = _row("ROLLER LINE", "five-crest practice", func() -> void: rollers_pressed.emit())
	_row("GARAGE", "rider kit, bike paint", func() -> void: garage_pressed.emit())
	_row("BODY POSITION", "whips, tables, how you stand", func() -> void: body_pressed.emit())
	_row("TRAIL WORKSHOP", "sculpt, paint, build trails", func() -> void: workshop_pressed.emit())
	_row("SETTINGS", "", func() -> void: settings_pressed.emit())
	if OS.get_name() != "Web":
		_row("QUIT", "", func() -> void: quit_pressed.emit())
	var hint := _text("Enter / (A)  select      Arrows / D-pad  move", 12, Color(1, 1, 1, 0.45))
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 64
	hint.offset_top = -48
	add_child(hint)


func open(rollers_available: bool) -> void:
	_rollers.visible = rollers_available
	set_interactive(true)
	show()
	_rows[0].grab_focus()


func focus_row(label: String) -> void:
	for b in _rows:
		if b.text.strip_edges() == label:
			b.grab_focus()


## Turned off while the settings panel is open on top, so focus can't wander into the rows.
func set_interactive(on: bool) -> void:
	for b in _rows:
		b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	_list.modulate.a = 1.0 if on else 0.35


func _text(t: String, size_px: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _row(label: String, hint: String, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(ROW_W, 42)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "  " + label
	b.add_theme_font_size_override("font_size", 22)
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, _box(Color(0.10, 0.10, 0.11, 0.55), false))
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, _box(Color(0.62, 0.33, 0.15, 0.85), true))
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	b.mouse_entered.connect(b.grab_focus)
	b.pressed.connect(cb)
	if hint != "":
		var h := _text(hint, 13, Color(1, 1, 1, 0.55))
		h.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		h.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_right = -14
		b.add_child(h)
	_list.add_child(b)
	_rows.append(b)
	return b


func _box(c: Color, accent: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(3)
	s.content_margin_left = 10
	if accent:
		s.border_width_left = 4
		s.border_color = ORANGE
	return s
