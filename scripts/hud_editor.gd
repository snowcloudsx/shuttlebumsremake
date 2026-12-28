class_name HudEditor
extends CanvasLayer
## Settings > Visuals > HUD > HUD editor. Every piece of the riding HUD shows at once, with something
## in it, over the paused world: drag one to move it, drag its corner (or turn the wheel) to resize
## it, turn it off, and pick the accent colour. A small panel holds the rest; drag that by its title.
## Keys: arrows nudge (Shift: further), H on / off, Ctrl+Z / Ctrl+Y undo / redo, Esc done.
## Controller: LB / RB pick a piece, right stick moves it, D-pad and A work the panel, B done.
## What's changed is kept as you go (hud_layout.gd).

signal closed

const SNAP := 7.0              # px: how near an edge or a middle line pulls
const EDGE := Hud.EDGE         # the gap most pieces keep from the window's edge
const GRIP := 12.0             # the corner square
const STICK_SPEED := 520.0     # px/s, right stick all the way over
const SAME := 0.7              # s: nudges and wheel clicks closer than this undo together
const MOUSE_HELP := "Drag to move, scroll to resize.\nArrows nudge. Shift: no snapping."
const PAD_HELP := "%s / %s pick a piece, right stick moves it.\n%s when you're done."

var hud: Hud
var ids: Array[String] = []
var picked := ""

var _board: Control
var _panel: PanelContainer
var _pick: OptionButton
var _on: Button
var _size: HSlider
var _size_text: Label
var _back: Button
var _done: Button
var _undo_b: Button
var _redo_b: Button
var _help: Label
var _swatches: Array[Button] = []

var _hover := ""
var _drag := ""                # "", "move" or "size"
var _grab := Vector2.ZERO      # move: the mouse from the piece's corner. size: the held point
var _from := 1.0               # size: how big it was
var _reach := Vector2.ONE      # size: the corner from the held point, then
var _guides: Array[Rect2] = [] # the lines it snapped to
var _panel_grab := Vector2.INF
var _filling := false          # (the panel is being filled in, not used)

var _now := {}                 # the state as last kept
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _tag := ""
var _tag_at := -INF


func _init(h: Hud) -> void:
	hud = h


func _ready() -> void:
	layer = 95
	process_mode = Node.PROCESS_MODE_ALWAYS
	for p: Array in HudLayout.PARTS:
		if p[0] != "music" or not StoreBuild.steam():
			ids.append(p[0])
	_board = Control.new()
	_board.set_anchors_preset(Control.PRESET_FULL_RECT)
	_board.gui_input.connect(_on_board)
	_board.draw.connect(_draw_board)
	_board.mouse_exited.connect(func() -> void: _hover = "")
	add_child(_board)
	_build_panel()
	_now = _state()
	pick(ids[0])
	_place_panel.call_deferred()
	get_viewport().size_changed.connect(_place_panel)
	_on.grab_focus.call_deferred()


func back() -> void:
	_keep()
	HudLayout.picked = ""
	closed.emit()


# ------------------------------------------------------------------ the pieces

func _setting(id: String) -> String:
	return HudLayout.part(id)[3]


func is_on(id: String) -> bool:
	var key := _setting(id)
	return not HudLayout.hidden.has(id) if key == "" else bool(hud.settings[key])


func pick(id: String) -> void:
	picked = id
	HudLayout.picked = id
	_refresh()


func _step(by: int) -> void:
	pick(ids[posmod(ids.find(picked) + by, ids.size())])


func set_on(id: String, on: bool) -> void:
	if _setting(id) != "":
		hud.set_toggle(_setting(id), on)
	elif on:
		HudLayout.hidden.erase(id)
	else:
		HudLayout.hidden[id] = true
	_refresh()


func set_size(id: String, k: float) -> void:
	k = clampf(snappedf(k, 0.05), HudLayout.SMALLEST, HudLayout.BIGGEST)
	if is_equal_approx(k, 1.0):
		HudLayout.sizes.erase(id)
	else:
		HudLayout.sizes[id] = k
	_refresh()


## Put the piece's top left corner here, held by whichever edge or corner of the window it's nearest.
func move_to(id: String, corner: Vector2) -> void:
	var win := _win()
	var r := HudLayout.slot(id).on_screen()
	corner = HudLayout.inside(corner, r.size, win)
	var mid := (corner + r.size * 0.5) / win
	var hold := Vector2.ZERO
	for i in 2:
		hold[i] = 0.0 if mid[i] < 0.34 else (1.0 if mid[i] > 0.66 else 0.5)
	HudLayout.places[id] = {"hold": hold, "off": corner + r.size * hold - win * hold}
	_refresh()


## The piece the way it came.
func put_back(id: String) -> void:
	HudLayout.places.erase(id)
	HudLayout.sizes.erase(id)
	HudLayout.hidden.erase(id)
	_refresh()
	_keep()


## Everything the way it came. (Combo scoring is a way to play as well as a piece: left as it is.)
func reset_all() -> void:
	HudLayout.restore({})
	for id in ids:
		if _setting(id) != "" and id != "combo":
			hud.set_toggle(_setting(id), true)
	UiStyle.set_accent(Color(str(HudLayout.COLOURS[0][1])), get_tree())
	_refresh()
	_keep()


func set_colour(c: Color) -> void:
	UiStyle.set_accent(c, get_tree())
	_refresh()
	_keep()


func _win() -> Vector2:
	return _board.get_viewport_rect().size


func _refresh() -> void:
	HudLayout.off.clear()
	for id in ids:
		if not is_on(id):
			HudLayout.off[id] = true
	HudLayout.place_all()
	hud._fit_hints()
	if _pick == null:
		return
	_filling = true
	for i in ids.size():
		_pick.set_item_text(i, HudLayout.part(ids[i])[1] + ("" if is_on(ids[i]) else "  (off)"))
	_pick.select(ids.find(picked))
	_on.button_pressed = is_on(picked)
	_on.text = "Showing" if _on.button_pressed else "Off"
	_size.value = HudLayout.size_of(picked)
	_size_text.text = "%d%%" % roundi(HudLayout.size_of(picked) * 100.0)
	_back.disabled = not (HudLayout.places.has(picked) or HudLayout.sizes.has(picked) or HudLayout.hidden.has(picked))
	_undo_b.disabled = _undo.is_empty()
	_redo_b.disabled = _redo.is_empty()
	for b in _swatches:
		b.queue_redraw()
	_filling = false


# ------------------------------------------------------------------ undo

func _state() -> Dictionary:
	var on := {}
	for id in ids:
		if _setting(id) != "":
			on[id] = is_on(id)
	return {"layout": HudLayout.snapshot(), "on": on, "accent": UiStyle.ACCENT}


## Keep what's changed, as one step of undo. Steps with the same `tag` close together are one.
func _keep(tag := "") -> void:
	var s := _state()
	if s == _now:
		return
	var t := Time.get_ticks_msec() / 1000.0
	if tag == "" or tag != _tag or t - _tag_at > SAME:
		_undo.append(_now)
		if _undo.size() > 100:
			_undo.pop_front()
	_redo.clear()
	_tag = tag
	_tag_at = t
	_now = s
	HudLayout.save()
	_refresh()


func _go(from: Array[Dictionary], to: Array[Dictionary]) -> void:
	_keep()
	if from.is_empty():
		return
	to.append(_now)
	var s: Dictionary = from.pop_back()
	HudLayout.restore(s.layout)
	for id: String in s.on:
		hud.set_toggle(_setting(id), s.on[id])
	UiStyle.set_accent(s.accent, get_tree())
	_now = _state()
	_tag = ""
	HudLayout.save()
	_refresh()


func undo() -> void:
	_go(_undo, _redo)


func redo() -> void:
	_go(_redo, _undo)


# ------------------------------------------------------------------ on the board

func _rect(id: String) -> Rect2:
	return HudLayout.slot(id).on_screen().grow(4.0)


func _shown(id: String) -> bool:
	var s := HudLayout.slot(id)
	return s != null and s.visible


## The corner that resizes it: the one away from the edge it's held by.
func _corner(id: String) -> Vector2:
	var h := _held(id)
	return Vector2(0.0 if h.x == 1.0 else 1.0, 0.0 if h.y == 1.0 else 1.0)


func _held(id: String) -> Vector2:
	var at: Dictionary = HudLayout.places.get(id, {})
	return at.hold if not at.is_empty() else (HudLayout.part(id)[2] as Vector2).snapped(Vector2(0.5, 0.5))


func _grip(id: String) -> Rect2:
	var r := _rect(id)
	return Rect2(r.position + r.size * _corner(id) - Vector2.ONE * GRIP * 0.5, Vector2.ONE * GRIP)


## The piece under the mouse: the smallest, where they overlap.
func _at(p: Vector2) -> String:
	var best := ""
	for id in ids:
		if _shown(id) and _rect(id).has_point(p) and (best == "" or _rect(id).get_area() < _rect(best).get_area()):
			best = id
	return best


func _on_board(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	var mm := event as InputEventMouseMotion
	if mb and mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
		if _shown(picked) and _grip(picked).grow(5.0).has_point(mb.position):
			_drag = "size"
			var r := HudLayout.slot(picked).on_screen()
			_grab = r.position + r.size * _held(picked)
			_reach = r.position + r.size * _corner(picked) - _grab
			_from = HudLayout.size_of(picked)
			return
		var id := _at(mb.position)
		if id != "":
			pick(id)
			_drag = "move"
			_grab = mb.position - HudLayout.slot(id).on_screen().position
	elif mb and mb.button_index == MOUSE_BUTTON_LEFT:
		_drag = ""
		_guides.clear()
		_keep()
	elif mb and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if _drag == "":
			set_size(picked, HudLayout.size_of(picked) + (0.05 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -0.05))
			_keep("size " + picked)
	elif mm and _drag == "move":
		var to := mm.position - _grab
		_guides.clear()
		move_to(picked, to if mm.shift_pressed else _snap(to))
	elif mm and _drag == "size":
		set_size(picked, _from * (mm.position - _grab).dot(_reach) / maxf(_reach.length_squared(), 1.0))
	elif mm:
		_hover = _at(mm.position)
		_board.mouse_default_cursor_shape = Control.CURSOR_ARROW
		if _shown(picked) and _grip(picked).grow(5.0).has_point(mm.position):
			var c := _corner(picked)
			_board.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE if c.x == c.y else Control.CURSOR_BDIAGSIZE
		elif _hover != "":
			_board.mouse_default_cursor_shape = Control.CURSOR_MOVE


## `corner` pulled onto the window's margins and middle, or in line with another piece.
func _snap(corner: Vector2) -> Vector2:
	var win := _win()
	var size := HudLayout.slot(picked).on_screen().size
	for i in 2:
		var lines: Array[float] = [EDGE, win[i] - EDGE, win[i] * 0.5]
		for id in ids:
			if id != picked and _shown(id):
				var r := HudLayout.slot(id).on_screen()
				lines.append_array([r.position[i], r.end[i], r.get_center()[i]])
		var best := SNAP
		var pull := 0.0
		var line := 0.0
		for at in lines:
			for part: float in [0.0, 0.5, 1.0]:
				var d := at - (corner[i] + size[i] * part)
				if absf(d) < best:
					best = absf(d)
					pull = d
					line = at
		if best < SNAP:
			corner[i] += pull
			var g := Rect2(Vector2.ZERO, win)
			g.position[i] = line - 0.5
			g.size[i] = 1.0
			_guides.append(g)
	return corner


func _draw_board() -> void:
	var font := UiStyle.caps_font()
	for g in _guides:
		_board.draw_rect(g, Color(UiStyle.STICKER_TEXT, 0.7))
	for id in ids:
		if not _shown(id):
			continue
		var r := _rect(id)
		var on := id == picked
		var lit := on or id == _hover
		_board.draw_rect(r.grow(1.0), Color(UiStyle.STICKER_INK, 0.6), false, 1.0)
		_board.draw_rect(r, UiStyle.ACCENT_TEXT if on else Color(UiStyle.STICKER_TEXT, 0.95 if lit else 0.35), false, 2.0 if on else 1.0)
		if on:
			_board.draw_rect(_grip(id).grow(1.5), UiStyle.STICKER_INK)
			_board.draw_rect(_grip(id), UiStyle.ACCENT_TEXT)
		if lit:
			var name: String = HudLayout.part(id)[1] + ("" if is_on(id) else " (off)")
			var w := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 12.0
			var at := Vector2(clampf(r.position.x, 0.0, _win().x - w), r.position.y - 22.0 if r.position.y >= 24.0 else r.end.y + 3.0)
			_board.draw_rect(Rect2(at, Vector2(w, 20.0)), UiStyle.STICKER_INK)
			_board.draw_string(font, at + Vector2(6.0, 15.0), name, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, UiStyle.STICKER_TEXT)


# ------------------------------------------------------------------ keys and controller

func _input(event: InputEvent) -> void:
	if _pick.get_popup().visible:
		return
	var used := true
	if event is InputEventKey and event.pressed:
		var k := (event as InputEventKey).physical_keycode
		var ctrl: bool = event.ctrl_pressed or event.meta_pressed
		var by: Vector2 = {KEY_LEFT: Vector2.LEFT, KEY_RIGHT: Vector2.RIGHT, KEY_UP: Vector2.UP, KEY_DOWN: Vector2.DOWN}.get(k, Vector2.ZERO)
		if by != Vector2.ZERO:
			_nudge(by * (10.0 if event.shift_pressed else 1.0))
		elif event.echo:
			used = false
		elif k == KEY_ESCAPE:
			back()
		elif ctrl and (event.keycode == KEY_Y or event.keycode == KEY_Z and event.shift_pressed):
			redo()
		elif ctrl and event.keycode == KEY_Z:
			undo()
		elif k == KEY_H and not ctrl:
			set_on(picked, not is_on(picked))
			_keep()
		else:
			used = false
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER: _step(-1)
			JOY_BUTTON_RIGHT_SHOULDER: _step(1)
			JOY_BUTTON_B, JOY_BUTTON_START: back()
			_: used = false
	else:
		used = false
	if used:
		get_viewport().set_input_as_handled()


func _nudge(by: Vector2) -> void:
	if _drag != "" or not _shown(picked):
		return
	move_to(picked, HudLayout.slot(picked).on_screen().position + by)
	_keep("move " + picked)


func _process(delta: float) -> void:
	var stick := Vector2.ZERO
	for d in Input.get_connected_joypads():
		var v := Vector2(Input.get_joy_axis(d, JOY_AXIS_RIGHT_X), Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y))
		if v.length() > 0.2 and v.length() > stick.length():
			stick = v
	if stick != Vector2.ZERO:
		_nudge(stick * stick.length() * STICK_SPEED * minf(delta, 0.05))
	_help.text = PAD_HELP % [Pad.glyphs("LB"), Pad.glyphs("RB"), Pad.glyphs("B")] if Pad.using_pad else MOUSE_HELP
	_board.queue_redraw()          # (the pieces change size as what's in them does)


# ------------------------------------------------------------------ the panel

func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.theme = UiStyle.theme()
	var face := UiStyle.panel()
	face.set_content_margin_all(16)
	_panel.add_theme_stylebox_override("panel", face)
	add_child(_panel)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 310
	col.add_theme_constant_override("separation", 9)
	_panel.add_child(col)

	var top := HBoxContainer.new()
	col.add_child(top)
	var title := UiStyle.slanted("HUD EDITOR", 26, UiStyle.STICKER_TEXT)
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.mouse_default_cursor_shape = Control.CURSOR_MOVE
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.gui_input.connect(_on_title)
	top.add_child(title)
	_done = _button("Done", back)
	UiStyle.primary(_done, 17)
	top.add_child(_done)

	_pick = OptionButton.new()
	for id in ids:
		_pick.add_item(HudLayout.part(id)[1])
	_pick.item_selected.connect(func(i: int) -> void: pick(ids[i]))
	col.add_child(_pick)

	_on = Button.new()
	_on.toggle_mode = true
	_on.toggled.connect(func(on: bool) -> void:
		if not _filling:
			set_on(picked, on)
			_keep())
	_back = _button("Put back", func() -> void: put_back(picked))
	_side_by_side(col, [_on, _back])

	_size = HSlider.new()
	_size.min_value = HudLayout.SMALLEST
	_size.max_value = HudLayout.BIGGEST
	_size.step = 0.05
	_size.custom_minimum_size.x = 170
	_size.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_size.value_changed.connect(func(v: float) -> void:
		if not _filling:
			set_size(picked, v)
			_keep("size " + picked))
	_size_text = UiStyle.label("100%", 16)
	_size_text.custom_minimum_size.x = 46
	_size_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_row(col, "Size", [_size, _size_text])

	var paints: Array = []
	for e: Array in HudLayout.COLOURS:
		var b := Button.new()
		b.custom_minimum_size = Vector2(30, 30)
		b.tooltip_text = e[0]
		var c := Color(str(e[1]))
		for n: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			b.add_theme_stylebox_override(n, StyleBoxEmpty.new())
		b.draw.connect(func() -> void:          # (drawn, so a new accent doesn't repaint it)
			var r := Rect2(Vector2.ZERO, b.size)
			var mine := c.is_equal_approx(UiStyle.ACCENT)
			if mine or b.has_focus() or b.is_hovered():
				b.draw_rect(r, UiStyle.STICKER_TEXT if mine or b.has_focus() else Color(UiStyle.STICKER_TEXT, 0.5), false, 2.0)
			b.draw_rect(r.grow(-7.0 if mine and b.has_focus() else -4.0), c))
		b.pressed.connect(set_colour.bind(c))
		_swatches.append(b)
		paints.append(b)
	_row(col, "Colour", paints, 4)

	_undo_b = _button("Undo", undo)
	_redo_b = _button("Redo", redo)
	_side_by_side(col, [_undo_b, _redo_b, _button("Reset all", reset_all)])

	_help = UiStyle.label(MOUSE_HELP, 13, UiStyle.DIM)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.custom_minimum_size = Vector2(310, 38)
	col.add_child(_help)


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _side_by_side(col: Control, what: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for b: Button in what:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(b)
	col.add_child(row)


func _row(col: Control, text: String, what: Array, gap := 10) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", gap)
	var l := UiStyle.label(text, 17)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	for c: Control in what:
		row.add_child(c)
	col.add_child(row)


## Low on the right, where no piece starts out (on a small window it covers the least there).
func _place_panel() -> void:
	_panel.reset_size()
	var win := _win()
	_panel.position = Vector2(win.x - _panel.size.x - EDGE, win.y - _panel.size.y - 72.0).max(Vector2.ZERO).round()


func _on_title(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		_panel_grab = _panel.get_global_mouse_position() - _panel.position if mb.pressed else Vector2.INF
	elif event is InputEventMouseMotion and _panel_grab != Vector2.INF:
		_panel.position = (_panel.get_global_mouse_position() - _panel_grab).clamp(Vector2.ZERO, (_win() - _panel.size).max(Vector2.ZERO))
