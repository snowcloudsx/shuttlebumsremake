class_name Pad
extends CanvasLayer
## Controller support that works on every screen (one instance under the scene root, so it
## lives across map reloads; Main calls Pad.ensure()):
## - remembers whether the last input was a controller (Pad.using_pad) and hides the mouse
##   pointer while you play with one; moving the mouse brings it back
## - every ScrollContainer follows the focused control, so D-pad / stick navigation never walks
##   off screen in long lists (Garage, Community, Settings, replays…)
## - on-screen keyboard: A on a text box opens it (D-pad / stick pick a key, A types,
##   B deletes, X space, Y caps, LB / RB move the caret, Start done, Back cancel)
## - virtual pointer for mouse-only surfaces (a Control with meta "pad_cursor", e.g. the Garage
##   paint canvas): while it has focus the left stick moves a pointer, A clicks / paints,
##   X undoes (Ctrl+Z), B leaves it
## - controller button names: Xbox by default, PlayStation names when one is connected

signal device_changed

static var using_pad := false
static var playstation := false

const NAME := "Pad"
const CURSOR_SPEED := 900.0      # px/s at full stick (viewport pixels)
const ROWS := ["1234567890", "qwertyuiop", "asdfghjkl'", "zxcvbnm,.-"]

var _we_hid := false
var _osk: PanelContainer
var _osk_preview: Label
var _osk_keys: Array[Button] = []
var _osk_target: LineEdit
var _osk_before := ""
var _osk_shift := false
var _cursor: Control
var _vpos := Vector2(-1, -1)
var _vdown := false


## The one instance (created on first use, kept under the scene root).
static func ensure(tree: SceneTree) -> Pad:
	var p := tree.root.get_node_or_null(NAME) as Pad
	if p == null:
		p = Pad.new()
		p.name = NAME
		tree.root.add_child.call_deferred(p)
	return p


## Button names for the connected controller ("A", "LB", "Back"… become Cross, L1, Create… on a
## PlayStation pad). Takes a hint chip's text like "LB RB" or "D-pad up".
static func glyphs(text: String) -> String:
	if not playstation:
		return text
	const PS := {"A": "Cross", "B": "Circle", "X": "Square", "Y": "Triangle", "LB": "L1", "RB": "R1",
		"LT": "L2", "RT": "R2", "Back": "Create", "Select": "Create", "Start": "Options"}
	var out := PackedStringArray()
	for w in text.split(" "):
		out.append(PS.get(w, w))
	return " ".join(out)


func _ready() -> void:
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	_detect_kind()
	Input.joy_connection_changed.connect(func(_d: int, _c: bool) -> void: _detect_kind())
	get_tree().node_added.connect(_on_node_added)
	for n in get_tree().root.find_children("*", "ScrollContainer", true, false):
		_on_node_added(n)
	_cursor = _make_cursor()
	add_child(_cursor)
	_build_osk()


func _detect_kind() -> void:
	var was := playstation
	playstation = false
	for d in Input.get_connected_joypads():
		var n := Input.get_joy_name(d).to_lower()
		for tag in ["ps3", "ps4", "ps5", "dualshock", "dualsense", "playstation", "sony", "wireless controller"]:
			if n.contains(tag):
				playstation = true
	if was != playstation:
		device_changed.emit()


func _on_node_added(n: Node) -> void:
	if n is ScrollContainer:
		(n as ScrollContainer).follow_focus = true


# ------------------------------------------------------------------ device tracking

func _set_pad(on: bool) -> void:
	if on == using_pad:
		return
	using_pad = on
	if on and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		_we_hid = true
	elif not on and _we_hid:
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_we_hid = false
	device_changed.emit()


func _input(event: InputEvent) -> void:
	if event.has_meta("pad"):
		return                                        # our own virtual-pointer events
	if event is InputEventJoypadButton:
		_set_pad(true)
	elif event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) > 0.5:
		_set_pad(true)
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > 2.0:
		_set_pad(false)
	elif event is InputEventMouseButton or event is InputEventKey:
		_set_pad(false)
	if _osk.visible:
		_osk_input(event)
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit and event is InputEventJoypadButton and event.pressed \
			and (event as InputEventJoypadButton).button_index == JOY_BUTTON_A:
		var le := focus as LineEdit
		if le.editable and le.is_visible_in_tree():
			open_keyboard(le)
			get_viewport().set_input_as_handled()
		return
	if _pointer_target() != null:
		_pointer_input(event)


# ------------------------------------------------------------------ on-screen keyboard

func _build_osk() -> void:
	_osk = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.08, 0.96)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	sb.border_color = Color(1, 1, 1, 0.18)
	sb.set_border_width_all(1)
	_osk.add_theme_stylebox_override("panel", sb)
	_osk.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_osk.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_osk.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_osk.offset_bottom = -24
	_osk.visible = false
	add_child(_osk)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	_osk.add_child(col)
	_osk_preview = Label.new()
	_osk_preview.add_theme_font_size_override("font_size", 20)
	_osk_preview.custom_minimum_size = Vector2(560, 34)
	_osk_preview.clip_text = true
	col.add_child(_osk_preview)
	for row: String in ROWS:
		var h := HBoxContainer.new()
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 4)
		col.add_child(h)
		for ch in row:
			h.add_child(_key(ch, _type.bind(ch), 46))
	var last := HBoxContainer.new()
	last.alignment = BoxContainer.ALIGNMENT_CENTER
	last.add_theme_constant_override("separation", 4)
	col.add_child(last)
	last.add_child(_key("Caps", _toggle_shift, 76))
	last.add_child(_key("@", _type.bind("@"), 46))
	last.add_child(_key("_", _type.bind("_"), 46))
	last.add_child(_key("Space", _type.bind(" "), 180))
	last.add_child(_key("Del", _backspace, 64))
	last.add_child(_key("Done", _close_osk.bind(true), 84))
	var help := Label.new()
	help.add_theme_font_size_override("font_size", 13)
	help.modulate = Color(1, 1, 1, 0.6)
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(help)
	help.set_meta("osk_help", true)


func _key(text: String, action: Callable, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(w, 42)
	b.focus_mode = Control.FOCUS_ALL
	b.pressed.connect(action)
	_osk_keys.append(b)
	return b


func open_keyboard(target: LineEdit) -> void:
	_osk_target = target
	_osk_before = target.text
	_osk_shift = false
	_refresh_osk()
	_osk.visible = true
	for c in _osk.find_children("*", "Label", true, false):
		if c.has_meta("osk_help"):
			(c as Label).text = glyphs("A") + " type   " + glyphs("B") + " delete   " + glyphs("X") + " space   " \
				+ glyphs("Y") + " caps   " + glyphs("LB") + " / " + glyphs("RB") + " move   " \
				+ glyphs("Start") + " done   " + glyphs("Back") + " cancel"
	_osk_keys[10].grab_focus.call_deferred()        # "q"


func is_keyboard_open() -> bool:
	return _osk.visible


func _osk_input(event: InputEvent) -> void:
	if not (event is InputEventJoypadButton and event.pressed):
		if event is InputEventKey and event.pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
			_close_osk(false)
			get_viewport().set_input_as_handled()
		return
	var handled := true
	match (event as InputEventJoypadButton).button_index:
		JOY_BUTTON_B: _backspace()
		JOY_BUTTON_X: _type(" ")
		JOY_BUTTON_Y: _toggle_shift()
		JOY_BUTTON_LEFT_SHOULDER: _move_caret(-1)
		JOY_BUTTON_RIGHT_SHOULDER: _move_caret(1)
		JOY_BUTTON_START: _close_osk(true)
		JOY_BUTTON_BACK: _close_osk(false)
		_: handled = false                          # A / D-pad: the focused key, normal GUI
	if handled:
		get_viewport().set_input_as_handled()


func _type(ch: String) -> void:
	var t := _osk_target
	if t == null or not is_instance_valid(t):
		return
	if _osk_shift:
		ch = ch.to_upper()
	if t.max_length > 0 and t.text.length() >= t.max_length:
		return
	var c := t.caret_column
	t.text = t.text.substr(0, c) + ch + t.text.substr(c)
	t.caret_column = c + ch.length()
	t.text_changed.emit(t.text)
	if _osk_shift:
		_osk_shift = false                          # one capital, like a phone keyboard
	_refresh_osk()


func _backspace() -> void:
	var t := _osk_target
	if t == null or not is_instance_valid(t) or t.caret_column <= 0:
		return
	var c := t.caret_column
	t.text = t.text.substr(0, c - 1) + t.text.substr(c)
	t.caret_column = c - 1
	t.text_changed.emit(t.text)
	_refresh_osk()


func _move_caret(d: int) -> void:
	if _osk_target and is_instance_valid(_osk_target):
		_osk_target.caret_column = clampi(_osk_target.caret_column + d, 0, _osk_target.text.length())
		_refresh_osk()


func _toggle_shift() -> void:
	_osk_shift = not _osk_shift
	_refresh_osk()


func _refresh_osk() -> void:
	for b in _osk_keys:
		if b.text.length() == 1:
			b.text = b.text.to_upper() if _osk_shift else b.text.to_lower()
	if _osk_target == null or not is_instance_valid(_osk_target):
		return
	var shown := _osk_target.text
	if _osk_target.secret:
		shown = "•".repeat(shown.length())
	var c := clampi(_osk_target.caret_column, 0, shown.length())
	_osk_preview.text = shown.substr(0, c) + "|" + shown.substr(c)
	if shown == "":
		_osk_preview.text = "|  " + _osk_target.placeholder_text


func _close_osk(submit: bool) -> void:
	_osk.visible = false
	var t := _osk_target
	_osk_target = null
	if t == null or not is_instance_valid(t):
		return
	if not submit:
		t.text = _osk_before
		t.text_changed.emit(t.text)
		if t.has_meta("on_keyboard_cancel"):
			(t.get_meta("on_keyboard_cancel") as Callable).call()
			return
	if t.is_visible_in_tree():
		t.grab_focus()
	if submit:
		t.text_submitted.emit(t.text)


# ------------------------------------------------------------------ virtual pointer

func _pointer_target() -> Control:
	if not using_pad:
		return null
	var f := get_viewport().gui_get_focus_owner()
	if f != null and f.has_meta("pad_cursor") and f.is_visible_in_tree():
		return f
	return null


func _pointer_input(event: InputEvent) -> void:
	var target := _pointer_target()
	if event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		get_viewport().set_input_as_handled()        # the stick moves the pointer, not the focus
		return
	if not (event is InputEventJoypadButton):
		return
	var jb := event as InputEventJoypadButton
	match jb.button_index:
		JOY_BUTTON_A:
			_vdown = jb.pressed
			_send_button(jb.pressed)
		JOY_BUTTON_X:
			if jb.pressed:
				var k := InputEventKey.new()
				k.keycode = KEY_Z
				k.physical_keycode = KEY_Z
				k.ctrl_pressed = true
				k.pressed = true
				k.set_meta("pad", true)
				target.gui_input.emit(k)
		JOY_BUTTON_B:
			if jb.pressed:
				if _vdown:
					_vdown = false
					_send_button(false)
				var next := target.find_prev_valid_focus()
				if next:
					next.grab_focus()
		_:
			return
	get_viewport().set_input_as_handled()


func _send_button(down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = _vpos
	e.global_position = _vpos
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.set_meta("pad", true)
	get_viewport().push_input(e, true)


func _process(delta: float) -> void:
	var target := _pointer_target()
	_cursor.visible = target != null
	if target == null:
		_vpos = Vector2(-1, -1)
		return
	var r := target.get_global_rect()
	if not r.has_point(_vpos):
		_vpos = r.get_center()
	var s := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
	if s.length() > 0.15:
		s = s * ((s.length() - 0.15) / 0.85) / s.length()
		_vpos = (_vpos + s * absf(s.length()) * CURSOR_SPEED * delta).clamp(r.position, r.end - Vector2.ONE)
		var e := InputEventMouseMotion.new()
		e.position = _vpos
		e.global_position = _vpos
		e.relative = s
		e.button_mask = MOUSE_BUTTON_MASK_LEFT if _vdown else 0
		e.set_meta("pad", true)
		get_viewport().push_input(e, true)
	_cursor.position = _vpos - _cursor.size * 0.5


func _make_cursor() -> Control:
	var c := Control.new()
	c.size = Vector2(22, 22)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.visible = false
	c.draw.connect(func() -> void:
		c.draw_arc(Vector2(11, 11), 9.0, 0.0, TAU, 24, Color(0, 0, 0, 0.7), 4.0)
		c.draw_arc(Vector2(11, 11), 9.0, 0.0, TAU, 24, Color.WHITE, 2.0)
		c.draw_circle(Vector2(11, 11), 2.0, Color.WHITE))
	return c


# ---------------------------------------------------------------- steady stick reading

const STICK_DEAD := 0.24          # past this a stick counts (worn sticks drift to ~0.2 at rest)
static var _stick_live := {}      # "<device>:<axis x>" -> true once seen resting near the middle


## One stick of one controller, -1..1 each way, with drift and stuck devices left out: a stick only
## counts after it's been seen resting near the middle (a device that reports an axis stuck at
## an end, like some wheels, pedals, flight sticks and RGB / tablet drivers, never does), and the
## dead zone is rescaled so a gentle push still starts gently. which: JOY_AXIS_LEFT_X or RIGHT_X.
static func stick(device: int, which: JoyAxis) -> Vector2:
	var v := Vector2(Input.get_joy_axis(device, which), Input.get_joy_axis(device, which + 1))
	return steady("%d:%d" % [device, which], v)


## Pad.stick's filter on a raw value (key: which stick of which device).
static func steady(key: String, v: Vector2) -> Vector2:
	if not _stick_live.has(key):
		if v.length() < STICK_DEAD * 0.75:
			_stick_live[key] = true
		return Vector2.ZERO
	var l := v.length()
	if l <= STICK_DEAD:
		return Vector2.ZERO
	return v * (minf((l - STICK_DEAD) / (1.0 - STICK_DEAD), 1.0) / l)

