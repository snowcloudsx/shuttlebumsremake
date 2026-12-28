class_name UiStyle
## Shared look for the menus (pause, settings): the main menu's style as a Theme.
## Loam palette: dark soil-brown panels, warm cream text, a red accent (the hovered / focused row
## turns red with a red bar on the left) and moss green for the odd highlight.

const MOSS := Color("#9fbf63")
const SOIL := Color(0.07, 0.055, 0.042)
const ROW := Color(0.15, 0.115, 0.085, 0.6)
const PANEL := Color(0.07, 0.055, 0.042, 0.92)
const TEXT := Color("#efe7da")
const DIM := Color(0.94, 0.89, 0.80, 0.55)
const CREAM := Color("#efe7da")               # cream (headings; asked for as a button face it gives a flat row)
const INK := Color("#efe7da")                 # text on a button (buttons are flat rows on the dark now)
const INK_ON_CREAM := Color("#2b211a")        # dark text, for the few things still drawn on cream
const BTN_DARK := Color(0.17, 0.13, 0.10, 0.96)   # secondary buttons (Main menu, Quit, Back)
const UiPointer := preload("res://scripts/ui_pointer.gd")

const STICKER_INK := Color("#15100c")         # a sticker's hard shadow, and the dark ones themselves
const STICKER_TEXT := Color("#fbf5ea")        # lettering on a sticker
const TILT := -2.5                            # degrees: every sticker leans the same way

# the accent: red unless another was picked in the HUD editor (HudLayout.COLOURS)
static var ACCENT := _saved_accent()          # solid fills, bars and edges (cream lettering on it)
static var ACCENT_TEXT := lettering(ACCENT)   # lighter: lettering on a dark panel
static var ACCENT_DEEP := ACCENT.darkened(0.15)       # a main button's face
static var ROW_ON := _row_on(ACCENT)

static var _theme: Theme
static var _slant: FontVariation
static var _caps: Font
static var _bold: Font
static var _heavy: Font
static var _body: Font


## IBM Plex (SIL OFL, assets/fonts, OFL-IBMPlex.txt): a raw, utility look. Plex Mono for
## buttons, labels, numbers and body text; Barlow Condensed (OFL.txt) for headings and stickers.
## Plex Mono SemiBold: buttons and emphasised labels.
static func bold_font() -> Font:
	if _bold == null:
		_bold = load("res://assets/fonts/IBMPlexMono-SemiBold.ttf")
	return _bold


## Plex Mono Regular: body text (labels, hints, check boxes).
static func body_font() -> Font:
	if _body == null:
		_body = load("res://assets/fonts/IBMPlexMono-Regular.ttf")
	return _body


## Headings: the stickers' lettering, so the menus and what's on screen while riding match.
static func heavy_font() -> Font:
	return slant_font()


## Plex Sans Bold (a weight of the variable font): the LOAM wordmark.
static func wordmark_font() -> Font:
	if _heavy == null:
		var v := FontVariation.new()
		v.base_font = load("res://assets/fonts/IBMPlexSans.ttf")
		var ts := TextServerManager.get_primary_interface()
		v.variation_opentype = {ts.name_to_tag("wght"): 700, ts.name_to_tag("wdth"): 100}
		_heavy = v
	return _heavy


# ------------------------------------------------------------------ on screen while riding
# Bold stickers stuck on the picture (tricks, crash, level up, the speed's unit) and quiet
# see-through panels (start, music, online), so what just happened shouts and the rest doesn't.

## Barlow Condensed ExtraBold, slanted and spaced: sticker lettering, big numbers, menu rows.
static func slant_font() -> FontVariation:
	if _slant == null:
		_slant = FontVariation.new()
		_slant.base_font = load("res://assets/fonts/BarlowCondensed-ExtraBold.ttf")
		_slant.variation_transform = Transform2D(Vector2(1, 0), Vector2(-0.2, 1), Vector2.ZERO)
		_slant.spacing_glyph = 2
	return _slant


## Barlow Condensed Bold, upright: small captions and prompts.
static func caps_font() -> Font:
	if _caps == null:
		var v := FontVariation.new()
		v.base_font = load("res://assets/fonts/BarlowCondensed-Bold.ttf")
		v.spacing_glyph = 1
		_caps = v
	return _caps


## A solid slanted sticker with a hard shadow. Tilt what it's on by TILT.
static func sticker(face: Color, pad_x := 12.0, pad_y := 3.0, drop := 4.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = face
	s.skew = Vector2(0.09, 0.0)
	s.set_corner_radius_all(2)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y + 1.0
	s.shadow_color = STICKER_INK
	s.shadow_size = 1
	s.shadow_offset = Vector2(drop * 0.75, drop)
	return s


## Lettering for a sticker, or straight on the picture with a dark outline (`edge` px).
static func slanted(text: String, size_px: int, color := STICKER_TEXT, edge := 0) -> Label:
	var l := label(text, size_px, color)
	l.add_theme_font_override("font", slant_font())
	if edge > 0:
		l.add_theme_constant_override("outline_size", edge * 2)
		l.add_theme_color_override("font_outline_color", STICKER_INK)
	return l


static func caption(text: String, size_px := 12, color := Color(CREAM, 0.72)) -> Label:
	var l := label(text, size_px, color)
	l.add_theme_font_override("font", caps_font())
	return l


## The quiet see-through panel.
static func glass(pad_x := 14.0, pad_y := 7.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(SOIL, 0.58)
	s.set_corner_radius_all(7)
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	return s


## A key cap and what it does, kept together when a row of them wraps.
static func prompt(key: String, does: String, size_px := 15) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(chip(key))
	h.add_child(shadow(caption(does.to_upper(), size_px, TEXT)))
	return h


## A big menu row (main menu, pause, settings groups): dim lettering, and the one you're on
## becomes a solid red sticker.
static func menu_row(b: Button, size_px: int, dim: Color, indent := 18.0) -> void:
	b.add_theme_font_override("font", slant_font())
	b.add_theme_font_size_override("font_size", size_px)
	b.add_theme_color_override("font_color", dim)
	for k: String in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(k, STICKER_TEXT)
	var plain := StyleBoxEmpty.new()
	plain.content_margin_left = indent
	var lit := sticker(ACCENT, indent, 0.0, 4.0)
	for st: String in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, plain)
	for st: String in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, lit)


## A button face in the main menu's style: a flat, faintly lit row on the dark; an accent face
## (selected / hovered / the main action) instead gets the menu's accent bar on its left and a
## little more light. `c`'s alpha still fades it (disabled buttons).
static func pill(c: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	var accent := Vector3(c.r - ACCENT.r, c.g - ACCENT.g, c.b - ACCENT.b).length() < 0.2      # (or a shade of it)
	s.bg_color = Color(1, 1, 1, (0.13 if accent else 0.06) * c.a)
	s.set_corner_radius_all(2)
	if accent:
		s.border_width_left = 4
		s.border_color = Color(ACCENT, c.a)
	s.content_margin_left = 16
	s.content_margin_right = 16
	s.content_margin_top = 6
	s.content_margin_bottom = 5
	return s


## Cream button with dark condensed text; accent when hovered / focused. dark: the secondary look.
static func style_button(b: Button, size_px := 22, dark := false) -> void:
	var face := BTN_DARK if dark else CREAM
	var text := CREAM if dark else INK
	b.add_theme_font_override("font", bold_font())
	b.add_theme_font_size_override("font_size", size_px)
	b.add_theme_stylebox_override("normal", pill(face))
	b.add_theme_stylebox_override("disabled", pill(Color(face, 0.3)))
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, pill(ACCENT))
	b.add_theme_color_override("font_color", text)
	for c in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(text, 0.4))


# ------------------------------------------------------------------ the accent colour

static func _saved_accent() -> Color:
	var cf := ConfigFile.new()
	var c := ""
	if cf.load(HudLayout.FILE) == OK:
		c = str(cf.get_value("hud", "accent", ""))
	for e: Array in HudLayout.COLOURS:
		if Color(str(e[1])).to_html(false) == c:
			return Color(str(e[1]))
	return Color(str(HudLayout.COLOURS[0][1]))


## A lighter shade of `c` that reads as small lettering on the dark panels.
static func lettering(c: Color) -> Color:
	var out := c
	for i in 20:
		out = c.lightened(0.04 * (i + 1))
		if (out.srgb_to_linear().get_luminance() + 0.05) / (SOIL.srgb_to_linear().get_luminance() + 0.05) >= 5.6:
			break
	return out


static func _row_on(c: Color) -> Color:
	return Color(c.darkened(0.45), 0.88)


## Change the accent everywhere at once: what's drawn from here on, and everything already built.
static func set_accent(c: Color, tree: SceneTree) -> void:
	if c.is_equal_approx(ACCENT):
		return
	var swap := [[ACCENT, c], [ACCENT_TEXT, lettering(c)], [ACCENT_DEEP, c.darkened(0.15)], [ROW_ON, _row_on(c)],
		[ACCENT.lightened(0.2), c.lightened(0.2)]]        # (the last: a slider held)
	ACCENT = swap[0][1]
	ACCENT_TEXT = swap[1][1]
	ACCENT_DEEP = swap[2][1]
	ROW_ON = swap[3][1]
	var seen := {}
	for type in theme().get_stylebox_type_list():
		for n in _theme.get_stylebox_list(type):
			_recolour_box(_theme.get_stylebox(n, type), swap, seen)
	for type in _theme.get_color_type_list():
		for n in _theme.get_color_list(type):
			var was := _theme.get_color(n, type)
			var now := _swapped(was, swap)
			if now != was:
				_theme.set_color(n, type, now)
	_theme.set_icon("checked", "CheckBox", _check_icon(true, 1.0))
	_theme.set_icon("checked_disabled", "CheckBox", _check_icon(true, 0.4))
	for node in tree.root.find_children("*", "Control", true, false):
		var ctl := node as Control
		for n: String in ["normal", "hover", "pressed", "hover_pressed", "focus", "disabled", "panel", "fill",
				"background", "slider", "grabber_area", "grabber_area_highlight"]:
			if ctl.has_theme_stylebox_override(n):
				_recolour_box(ctl.get_theme_stylebox(n), swap, seen)
		for n: String in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color",
				"font_hover_pressed_color", "icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
			if ctl.has_theme_color_override(n):
				var was := ctl.get_theme_color(n)
				var now := _swapped(was, swap)
				if now != was:
					ctl.add_theme_color_override(n, now)
		if ctl is ColorRect:
			(ctl as ColorRect).color = _swapped((ctl as ColorRect).color, swap)
		ctl.queue_redraw()                 # (the ones that draw themselves)


static func _recolour_box(b: StyleBox, swap: Array, seen: Dictionary) -> void:
	var f := b as StyleBoxFlat
	if f == null or seen.has(f):
		return
	seen[f] = true
	f.bg_color = _swapped(f.bg_color, swap)
	f.border_color = _swapped(f.border_color, swap)
	f.shadow_color = _swapped(f.shadow_color, swap)


## The new colour for one that was an accent (however see-through), or `c` as it was.
static func _swapped(c: Color, swap: Array) -> Color:
	for e: Array in swap:
		var was: Color = e[0]
		if absf(c.r - was.r) < 0.002 and absf(c.g - was.g) < 0.002 and absf(c.b - was.b) < 0.002:
			var now: Color = e[1]
			return Color(now, c.a if not is_equal_approx(was.a, now.a) or not is_equal_approx(c.a, was.a) else now.a)
	return c


## A pointer arrow for this menu (see ui_pointer.gd).
static func add_pointer(menu: Control) -> void:
	menu.add_child(UiPointer.new())


static func heading(text: String, size_px: int, color := CREAM) -> Label:
	var l := label(text, size_px, color)
	l.add_theme_font_override("font", heavy_font())
	return l


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = body_font()
	t.default_font_size = 17
	t.set_color("font_color", "Label", TEXT)

	# buttons: cream faces, dark condensed text, accent when hovered / focused ("ButtonDark" variation:
	# the secondary look for Back / Main menu / Quit)
	for type in ["Button", "OptionButton", "ButtonDark"]:
		var face := BTN_DARK if type == "ButtonDark" else CREAM
		var ink := CREAM if type == "ButtonDark" else INK
		t.set_stylebox("normal", type, pill(face))
		t.set_stylebox("disabled", type, pill(Color(face, 0.3)))
		for st in ["hover", "focus", "pressed", "hover_pressed"]:
			t.set_stylebox(st, type, pill(ACCENT))
		t.set_color("font_color", type, ink)
		for c in ["font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
			t.set_color(c, type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(ink, 0.4))
		t.set_font("font", type, bold_font())
		t.set_font_size("font_size", type, 19)
	t.set_type_variation("ButtonDark", "Button")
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
	t.set_font_size("font_size", "CheckBox", 17)
	t.set_font("font", "CheckBox", body_font())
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
	fill.bg_color = ACCENT
	t.set_stylebox("grabber_area", "HSlider", fill)
	var fill_hi := track.duplicate() as StyleBoxFlat
	fill_hi.bg_color = ACCENT.lightened(0.2)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill_hi)
	t.set_icon("grabber", "HSlider", _dot(14, Color.WHITE))
	t.set_icon("grabber_highlight", "HSlider", _dot(16, Color.WHITE))
	t.set_icon("grabber_disabled", "HSlider", _dot(14, Color(1, 1, 1, 0.4)))
	var sfocus := StyleBoxEmpty.new()
	t.set_stylebox("focus", "HSlider", sfocus)

	# drop-down lists
	var pop := StyleBoxFlat.new()
	pop.bg_color = Color(0.085, 0.066, 0.05, 0.98)
	pop.set_corner_radius_all(4)
	pop.set_content_margin_all(4)
	t.set_stylebox("panel", "PopupMenu", pop)
	t.set_stylebox("hover", "PopupMenu", box(ROW_ON, true))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_constant("v_separation", "PopupMenu", 8)

	# text boxes: a dark field with room round the text, accent edge while you type in it
	for st: String in ["normal", "read_only"]:
		t.set_stylebox(st, "LineEdit", _field(Color(0.94, 0.89, 0.80, 0.14)))
	var typing := _field(ACCENT)
	typing.draw_center = false
	t.set_stylebox("focus", "LineEdit", typing)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", Color(DIM, 0.42))
	t.set_color("caret_color", "LineEdit", ACCENT)

	t.set_stylebox("panel", "PanelContainer", panel())
	_theme = t
	return t


static func _field(edge: Color) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1, 1, 1, 0.045)
	s.border_color = edge
	s.set_border_width_all(1)
	s.set_corner_radius_all(3)
	s.content_margin_left = 10
	s.content_margin_right = 10
	s.content_margin_top = 5
	s.content_margin_bottom = 5
	return s


## An outline round whatever has the focus (drawn over the button's own face).
static func outline(c: Color, width := 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.draw_center = false
	s.border_color = c
	s.set_border_width_all(width)
	s.set_corner_radius_all(3)
	return s


## A tab, or one of a few choices side by side: plain text, the picked one underlined. The one the
## controller is on gets an outline instead, so the two can't be mixed up.
static func tab(b: Button, size_px := 18) -> void:
	b.toggle_mode = true
	b.add_theme_font_size_override("font_size", size_px)
	for st: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var on := st.contains("pressed")
		var s := StyleBoxFlat.new()
		s.bg_color = Color(1, 1, 1, 0.05 if st.contains("hover") else 0.0)
		s.border_color = ACCENT
		s.border_width_bottom = 3 if on else 0
		s.content_margin_left = 14
		s.content_margin_right = 14
		s.content_margin_top = 7
		s.content_margin_bottom = 7
		b.add_theme_stylebox_override(st, s)
	b.add_theme_stylebox_override("focus", outline(Color(CREAM, 0.7)))
	b.add_theme_color_override("font_color", DIM)
	for c: String in ["font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(c, TEXT)
	for c: String in ["font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)


## The one thing to press on a page: solid red.
static func primary(b: Button, size_px := 20) -> void:
	b.add_theme_font_size_override("font_size", size_px)
	for st: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var s := box({"normal": ACCENT_DEEP, "disabled": Color(ACCENT_DEEP, 0.35)}.get(st, ACCENT))
		s.content_margin_left = 18
		s.content_margin_right = 18
		b.add_theme_stylebox_override(st, s)
	b.add_theme_stylebox_override("focus", outline(CREAM))
	b.add_theme_color_override("font_color", Color.WHITE)


## Something you rarely need (Report, Delete, Remove): just the words until you're on it.
static func quiet(b: Button, size_px := 15) -> void:
	b.add_theme_font_override("font", body_font())
	b.add_theme_font_size_override("font_size", size_px)
	for st: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var s := box(Color(1, 1, 1, 0.07 if st.contains("hover") or st == "pressed" else 0.0))
		b.add_theme_stylebox_override(st, s)
	b.add_theme_stylebox_override("focus", outline(Color(CREAM, 0.7)))
	b.add_theme_color_override("font_color", DIM)


## A row background; `accent` adds the red bar on the left.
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
		s.border_color = ACCENT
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
	v.add_child(label(text.to_upper(), 13, ACCENT_TEXT))
	var line := ColorRect.new()
	line.color = Color(0.94, 0.89, 0.80, 0.12)
	line.custom_minimum_size.y = 1
	v.add_child(line)
	return v


## A key cap like the replay's control hints.
static func chip(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var b := StyleBoxFlat.new()
	b.bg_color = Color(0.24, 0.19, 0.15, 0.92)
	b.border_color = Color(0.94, 0.89, 0.80, 0.3)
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
				c = Color(ACCENT, inside)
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


## A button that asks first: one press changes its text to `ask` (and calls `asked`), a second does
## it. Leaving the button takes the question back.
static func sure(b: Button, ask: String, cb: Callable, asked := Callable()) -> void:
	var was := b.text
	const HOT := ["font_focus_color", "font_hover_color"]
	var before := []
	var calm := func() -> void:
		if b.text == ask:
			b.text = was
			for i in HOT.size():
				b.add_theme_color_override(HOT[i], before[i])
	b.pressed.connect(func() -> void:
		if b.text != ask:
			b.text = ask
			before.assign(HOT.map(func(c: String) -> Color: return b.get_theme_color(c)))
			for c: String in HOT:
				b.add_theme_color_override(c, ACCENT_TEXT)
			if asked.is_valid():
				asked.call()
			return
		calm.call()
		cb.call())
	b.focus_exited.connect(calm)
