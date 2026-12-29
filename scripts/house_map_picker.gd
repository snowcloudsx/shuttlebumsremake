class_name HouseMapPicker
extends CanvasLayer
## The map board in the house: a card per map along the bottom. Whichever card is highlighted
## (keys, stick, or the mouse over it) grows, and the whole screen fades into that map's picture
## and slowly pushes in, so you're already "in" it. Press it to go; Esc / B to walk away.

signal ride_here                     # picked the map you're already on: go riding
signal more_maps                     # the last card: the main menu's other maps (custom, urban)
signal built_in_map(folder: String)  # a map that comes with the game (CustomMap.built_in()): cards after the worlds
signal closed

const BLURB := ["Rolling grass and fast flow", "Long ridges, big views", "Clay spines and drops", "Roots, ferns and granite slabs"]
const STITCHES_PIC := "res://assets/loading/ten_stitches.jpg"
const ZOOM_TIME := 9.0

var _cards: Array[Button] = []
var _bg: Array[TextureRect] = []     # [under, over]: the over one fades in on a new highlight
var _pics: Array[Texture2D] = []
var _title: Label
var _sub: Label
var _hi := -1
var _t := 0.0
var _fade := 1.0
var _black: ColorRect
var _going := false


func _init() -> void:
	layer = 110
	visible = false
	for key: String in Terrain.STYLE_KEYS:
		var path := "res://assets/loading/%s.jpg" % key
		_pics.append(load(path) if ResourceLoader.exists(path) else null)
	if TenStitches.available():
		_pics.append(load(STITCHES_PIC) if ResourceLoader.exists(STITCHES_PIC) else null)
	for b: Array in CustomMap.built_in():
		var path := String(b[0]) + "/card.jpg"
		_pics.append(load(path) if ResourceLoader.exists(path) else null)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UiStyle.theme()
	add_child(root)
	var back := ColorRect.new()
	back.color = UiStyle.SOIL
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(back)
	for i in 2:
		var tr := TextureRect.new()
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.add_child(tr)
		_bg.append(tr)
	# darkened toward the bottom and the top-left, so the words read on any picture
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.35))
	g.set_color(1, Color(0, 0, 0, 0.85))
	g.add_point(0.55, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.5, 0)
	gt.fill_to = Vector2(0.5, 1)
	shade.texture = gt
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(shade)
	var head := VBoxContainer.new()
	head.position = Vector2(64, 48)
	root.add_child(head)
	var small := UiStyle.label("THE MAP BOARD", 18, UiStyle.ACCENT_TEXT)
	UiStyle.shadow(small)
	head.add_child(small)
	_title = UiStyle.heading("", 72)
	_title.add_theme_font_override("font", UiStyle.heavy_font())
	UiStyle.shadow(_title)
	head.add_child(_title)
	_sub = UiStyle.label("", 22)
	UiStyle.shadow(_sub)
	head.add_child(_sub)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_top = -330
	row.offset_bottom = -70
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 26)
	root.add_child(row)
	for i in _names().size() + 1:
		var more := i == _names().size()
		var b := Button.new()
		b.custom_minimum_size = Vector2(300, 220)
		b.focus_mode = Control.FOCUS_ALL
		b.flat = true
		var card := Panel.new()
		card.set_anchors_preset(Control.PRESET_FULL_RECT)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.name = "Card"
		b.add_child(card)
		if not more and _pics[i]:
			var pic := TextureRect.new()
			pic.texture = _pics[i]
			pic.set_anchors_preset(Control.PRESET_FULL_RECT)
			pic.offset_left = 6; pic.offset_top = 6; pic.offset_right = -6; pic.offset_bottom = -52
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(pic)
		var name_l := UiStyle.label("MORE MAPS" if more else String(_names()[i]).to_upper(), 22)
		name_l.add_theme_font_override("font", UiStyle.bold_font())
		name_l.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		name_l.offset_top = -46
		name_l.offset_bottom = -8
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_l.name = "Name"
		name_l.clip_text = true
		b.add_child(name_l)
		if more:
			var plus := UiStyle.label("+", 90, UiStyle.DIM)
			plus.set_anchors_preset(Control.PRESET_FULL_RECT)
			plus.offset_bottom = -46
			plus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			plus.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			plus.mouse_filter = Control.MOUSE_FILTER_IGNORE
			b.add_child(plus)
		b.focus_entered.connect(_highlight.bind(i))
		b.mouse_entered.connect(b.grab_focus)
		b.pressed.connect(_pick.bind(i))
		row.add_child(b)
		_cards.append(b)
	var hint := UiStyle.label("← →  pick      Enter / A  go      Esc / B  back", 18, UiStyle.DIM)
	hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	hint.offset_top = -50
	hint.offset_bottom = -20
	hint.offset_left = -400
	hint.offset_right = 400
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(hint)
	_black = ColorRect.new()
	_black.color = Color(0, 0, 0, 0)
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_black)
	UiStyle.add_pointer(root)


func open() -> void:
	visible = true
	_going = false
	_black.color.a = 0.0
	_hi = -1
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_fit_cards()
	_cards[Terrain.STYLE_NAMES.size() if Projects.on_stitches() and not _extra().is_empty() else Terrain.saved_style()].grab_focus.call_deferred()


## Six cards don't fit 300 px wide on a 1280 screen: share the width out (the picked one grows 14%).
func _fit_cards() -> void:
	var vw := get_viewport().get_visible_rect().size.x
	var n := _cards.size()
	var w := clampf((vw - 120.0 - 26.0 * (n - 1)) / n, 170.0, 300.0)
	for b in _cards:
		b.custom_minimum_size = Vector2(w, 220.0 * clampf(w / 300.0, 0.8, 1.0))
		(b.get_node("Name") as Label).add_theme_font_size_override("font_size", 22 if w >= 260.0 else 17)


## Card titles: the four worlds, Ten Stitches, then the maps that come with the game.
func _names() -> Array:
	return Terrain.STYLE_NAMES + _extra() + CustomMap.built_in().map(func(b: Array) -> String: return b[1])


func _extra() -> Array:
	return [TenStitches.TITLE] if TenStitches.available() else []


## The Ten Stitches card (the one after the worlds).
func _is_stitches(i: int) -> bool:
	return i == Terrain.STYLE_NAMES.size() and not _extra().is_empty()


func close() -> void:
	visible = false
	closed.emit()


func _highlight(i: int) -> void:
	if i == _hi:
		return
	_hi = i
	var here := i == Projects.world_here()
	var more := i >= _names().size()
	var world := i < Terrain.STYLE_NAMES.size()
	_title.text = "MORE MAPS" if more else String(_names()[i]).to_upper()
	if more:
		_sub.text = "Flat grass to build on, custom maps and the street spot"
	elif world:
		_sub.text = BLURB[i] + ("   ·   YOU'RE HERE" if here else "   ·   your trails here are kept")
	elif _is_stitches(i):
		_sub.text = "Double black downhill: rock gardens, root webs and a slab" + ("   ·   YOU'RE HERE" if Projects.on_stitches() else "")
	else:
		_sub.text = String(CustomMap.built_in()[i - Terrain.STYLE_NAMES.size() - _extra().size()][2])
	# the old picture goes underneath; the new one fades in over it and starts pushing in
	_bg[0].texture = _bg[1].texture
	_bg[0].scale = _bg[1].scale
	_bg[0].pivot_offset = _bg[1].pivot_offset
	_bg[1].texture = null if more else _pics[i]
	_bg[1].modulate.a = 0.0
	_fade = 0.0
	_t = 0.0
	for j in _cards.size():
		var on := j == i
		var card: Panel = _cards[j].get_node("Card")
		var sb := UiStyle.box(UiStyle.ROW_ON if on else Color(0.07, 0.055, 0.042, 0.85), on)
		sb.border_color = UiStyle.ACCENT if on else Color(1, 1, 1, 0.12)
		sb.set_border_width_all(4 if on else 1)
		card.add_theme_stylebox_override("panel", sb)


func _process(dt: float) -> void:
	if not visible:
		return
	_t += dt
	_fade = minf(_fade + dt / 0.45, 1.0)
	_bg[1].modulate.a = smoothstep(0.0, 1.0, _fade)
	var vp := _bg[1].get_viewport_rect().size
	for tr in _bg:
		tr.pivot_offset = vp * Vector2(0.55, 0.45)
	_bg[1].scale = Vector2.ONE * (1.0 + 0.16 * smoothstep(0.0, 1.0, minf(_t / ZOOM_TIME, 1.0)))
	_bg[0].scale *= 1.0 + dt * 0.016          # (the one fading out keeps drifting)
	# the highlighted card grows, the others ease back
	for j in _cards.size():
		var b := _cards[j]
		b.pivot_offset = b.size * Vector2(0.5, 1.0)
		var want := 1.14 if j == _hi else 0.94
		b.scale = b.scale.lerp(Vector2.ONE * want, minf(dt * 12.0, 1.0))
		b.modulate.a = lerpf(b.modulate.a, 1.0 if j == _hi else 0.75, minf(dt * 10.0, 1.0))
	if _going:
		_black.color.a = minf(_black.color.a + dt / 0.5, 1.0)
		_bg[1].scale *= 1.0 + dt * 0.6          # dive in
		if _black.color.a >= 1.0:
			_going = false
			if _is_stitches(_hi):
				Projects.open_stitches()
			else:
				Projects.open_world(_hi)
			get_tree().reload_current_scene()


func _pick(i: int) -> void:
	if _going:
		return
	if i >= _names().size():
		visible = false
		more_maps.emit()
	elif _is_stitches(i):
		if Projects.on_stitches():
			visible = false
			ride_here.emit()
		else:
			_going = true
	elif i >= Terrain.STYLE_NAMES.size():
		visible = false
		built_in_map.emit(String(CustomMap.built_in()[i - Terrain.STYLE_NAMES.size() - _extra().size()][0]))
	elif i == Projects.world_here():
		visible = false
		ride_here.emit()
	else:
		_going = true


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("menu") or event.is_action_pressed("ui_cancel"):
		if not _going:
			close()
		get_viewport().set_input_as_handled()
