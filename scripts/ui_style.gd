class_name UiStyle
## Shared look for the menus (pause, settings): the main menu's style as a Theme.
## Dark translucent rows; the hovered / focused row turns orange with an accent bar on the left.

const ORANGE := Color(0.95, 0.47, 0.16)
const ROW := Color(0.10, 0.10, 0.11, 0.55)
const ROW_ON := Color(0.62, 0.33, 0.15, 0.85)
const PANEL := Color(0.045, 0.05, 0.06, 0.92)
const TEXT := Color(0.93, 0.93, 0.93)
const DIM := Color(1, 1, 1, 0.55)

static var _theme: Theme


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 16
	t.set_color("font_color", "Label", TEXT)

	for type in ["Button", "OptionButton"]:
		t.set_stylebox("normal", type, box(ROW))
		t.set_stylebox("disabled", type, box(Color(ROW, 0.3)))
		for st in ["hover", "focus", "pressed", "hover_pressed"]:
			t.set_stylebox(st, type, box(ROW_ON, true))
		for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color",
				"font_hover_pressed_color"]:
			t.set_color(c, type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(1, 1, 1, 0.3))
	t.set_constant("arrow_margin", "OptionButton", 10)

	# check boxes: no box, just the tick and text; focus gets the orange bar like the rows
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = 6
	plain.content_margin_top = 4
	plain.content_margin_bottom = 4
	for st in ["normal", "pressed", "disabled", "hover", "hover_pressed"]:
		t.set_stylebox(st, "CheckBox", plain)
	var cfocus := box(Color(ROW_ON, 0.35), true)
	cfocus.content_margin_left = 6
	t.set_stylebox("focus", "CheckBox", cfocus)
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color",
			"font_hover_pressed_color"]:
		t.set_color(c, "CheckBox", TEXT)
	t.set_font_size("font_size", "CheckBox", 15)
	t.set_constant("h_separation", "CheckBox", 10)
	t.set_icon("unchecked", "CheckBox", _check_icon(false, 1.0))
	t.set_icon("checked", "CheckBox", _check_icon(true, 1.0))
	t.set_icon("unchecked_disabled", "CheckBox", _check_icon(false, 0.4))
	t.set_icon("checked_disabled", "CheckBox", _check_icon(true, 0.4))

	# sliders: thin grey track, orange fill
	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.16)
	track.set_corner_radius_all(2)
	track.content_margin_top = 2
	track.content_margin_bottom = 2
	t.set_stylebox("slider", "HSlider", track)
	var fill := track.duplicate() as StyleBoxFlat
	fill.bg_color = ORANGE
	t.set_stylebox("grabber_area", "HSlider", fill)
	var fill_hi := track.duplicate() as StyleBoxFlat
	fill_hi.bg_color = ORANGE.lightened(0.2)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	t.set_icon("grabber", "HSlider", _dot(14, Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _dot(16, Color.WHITE))
	t.set_icon("grabber_disabled", "HSlider", _dot(14, Color(1, 1, 1, 0.4)))
	var sfocus := StyleBoxEmpty.new()
	t.set_stylebox("focus", "HSlider", sfocus)

	# drop-down lists
	var pop := StyleBoxFlat.new()
	pop.bg_color = Color(0.07, 0.075, 0.09, 0.98)
	pop.set_corner_radius_all(4)
	pop.set_content_margin_all(4)
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("hover", "PopupMenu", box(ROW_ON, true))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_constant("v_separation", "PopupMenu", 8)

	t.set_stylebox("panel", "PanelContainer", panel())
	_theme = t
	return t


## A row background; `accent` adds the orange bar on the left.
static func box(c: Color, accent := false) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(3)
	s.content_margin_left = 12
	s.content_margin_right = 12
	s.content_margin_top = 7
	s.content_margin_bottom = 7
	if accent:
		s.border_width_left = 4
		s.border_color = ORANGE
	return s


static func panel() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = PANEL
	s.set_corner_radius_all(6)
	s.set_content_margin_all(28)
	return s


static func label(text: String, size_px: int, color := TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Orange caps heading with a hairline under it, like the garage's sections.
static func section(text: String) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	var gap := Control.new()
	gap.custom_minimum_size.y = 6
	v.add_child(gap)
	v.add_child(label(text.to_upper(), 13, ORANGE))
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.1)
	line.custom_minimum_size.y = 1
	v.add_child(line)
	return v


## A key cap like the replay's control hints.
static func chip(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var b := StyleBoxFlat.new()
	b.bg_color = Color(0.22, 0.23, 0.25, 0.92)
	b.border_color = Color(1, 1, 1, 0.3)
	b.set_border_width_all(1)
	b.set_corner_radius_all(3)
	b.content_margin_left = 5
	b.content_margin_right = 5
	p.add_theme_stylebox_override("panel", b)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.add_child(label(text, 11))
	return p


static func shadow(l: Label) -> Label:
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 1)
	return l


static func _dot(d: int, c: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			img.set_pixel(x, y, Color(c, c.a * clampf(r - dist, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


## 18 px rounded square: outlined when off, orange with a white tick when on.
static func _check_icon(on: bool, alpha: float) -> ImageTexture:
	const N := 18
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var half := N * 0.5
	for y in N:
		for x in N:
			# signed distance to a rounded square (corner radius 3)
			var q := Vector2(absf(x + 0.5 - half), absf(y + 0.5 - half)) - Vector2(half - 4.0, half - 4.0)
			var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - 3.0
			var inside := clampf(0.5 - d, 0.0, 1.0)
			var c := Color(0, 0, 0, 0)
			if on:
				c = Color(ORANGE, inside)
			else:
				var ring := clampf(0.5 - absf(d + 0.75), 0.0, 1.0)
				c = Color(Color(1, 1, 1, 0.08), 0.08 * inside).blend(Color(1, 1, 1, 0.6 * ring))
			img.set_pixel(x, y, Color(c, c.a * alpha))
	if on:
		# tick: two strokes
		for seg: Array in [[Vector2(4.5, 9.5), Vector2(7.5, 12.5)], [Vector2(7.5, 12.5), Vector2(13.5, 5.5)]]:
			var a: Vector2 = seg[0]
			var b: Vector2 = seg[1]
			for y in N:
				for x in N:
					var pt := Vector2(x + 0.5, y + 0.5)
					var h := clampf((pt - a).dot(b - a) / (b - a).length_squared(), 0.0, 1.0)
					var cov := clampf(1.6 - (pt - a - (b - a) * h).length(), 0.0, 1.0)
					if cov > 0.0:
						var base := img.get_pixel(x, y)
						img.set_pixel(x, y, base.blend(Color(1, 1, 1, cov * alpha)))
	return ImageTexture.create_from_image(img)
