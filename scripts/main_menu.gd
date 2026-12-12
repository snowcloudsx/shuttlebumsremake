class_name MainMenu
extends Control
## Title screen shown at launch (and from Pause > Main menu): the LOAM wordmark top-left, clay map
## name, and rows (RIDE, MULTIPLAYER, COMMUNITY MAPS, GARAGE, SETTINGS; RACE appears under RIDE when
## the map has a track). Top right: your profile button (account, friends, your posts).
## Roller line and Trail Workshop are in the pause menu; Body position is in the Garage.
## The paused world stays visible behind a dark gradient on the left.

signal ride_pressed
signal race_pressed
signal community_pressed
signal multiplayer_pressed
signal profile_pressed
signal garage_pressed
signal settings_pressed
signal quit_pressed

const ORANGE := Color("#d4743c")       # clay (Loam palette, UiStyle)
const ROW_W := 420.0

var map_name := "Green Hills"
var _rows: Array[Button] = []
var _last_row: Button                  # refocus(): back to the row a controller left from
var _race: Button
var _list: VBoxContainer
var _pfp: Button
var _pfp_letter: Label
var _pfp_user: TextureRect
var _pfp_name: Label
var _pfp_online: Label
var _pfp_dot: TextureRect
var _online_req := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	# dark gradient on the left so the menu reads over the world
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.035, 0.025, 0.9))
	g.set_color(1, Color(0.05, 0.035, 0.025, 0.0))
	g.add_point(0.45, Color(0.05, 0.035, 0.025, 0.72))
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
	col.add_child(_wordmark())
	var sub := _text(map_name.to_upper(), 15, ORANGE)
	col.add_child(sub)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 26)
	col.add_child(gap)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 8)
	col.add_child(_list)
	_row("RIDE", "free ride", func() -> void: ride_pressed.emit())
	_race = _row("RACE", "timed run", func() -> void: race_pressed.emit())
	_race.hide()
	_row("MULTIPLAYER", "ride with others online", func() -> void: multiplayer_pressed.emit())
	_row("COMMUNITY MAPS", "ride other people's trails", func() -> void: community_pressed.emit())
	# the generated ground: Green Hills, Ridgelands, Badlands or Forest (your edits on each are kept
	# separately); the row steps to the next one
	var cur := Terrain.saved_style()
	var other := (cur + 1) % Terrain.STYLE_NAMES.size()
	_row("MAP: " + String(Terrain.STYLE_NAMES[cur]).to_upper(), "switch to " + String(Terrain.STYLE_NAMES[other]),
		func() -> void:
			Terrain.switch_style(other)
			get_tree().reload_current_scene())
	_row("GARAGE", "kit, paint, outfits", func() -> void: garage_pressed.emit())
	_row("SETTINGS", "", func() -> void: settings_pressed.emit())
	if OS.get_name() != "Web":
		_row("QUIT", "", func() -> void: quit_pressed.emit())
	UiStyle.add_pointer(_list)
	_build_profile_button()
	var hint := _text("Enter / (A)  select      Arrows / D-pad  move", 12, Color(UiStyle.DIM, 0.45))
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.offset_left = 64
	hint.offset_top = -48
	add_child(hint)


## Select the row last used (or the first) so a controller can carry on.
func refocus() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f != null and f.is_visible_in_tree():
		return
	if is_instance_valid(_last_row) and _last_row.is_visible_in_tree():
		_last_row.grab_focus()
	elif not _rows.is_empty():
		_rows[0].grab_focus()


func open(_rollers_available := false) -> void:
	set_interactive(true)
	show()
	update_profile()
	_rows[0].grab_focus()


# ------------------------------------------------------------------ profile button (top right)

func _build_profile_button() -> void:
	_pfp = Button.new()
	_pfp.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_pfp.offset_left = -300
	_pfp.offset_right = -40
	_pfp.offset_top = 40
	_pfp.offset_bottom = 104
	_pfp.focus_mode = Control.FOCUS_ALL
	_pfp.tooltip_text = "Your profile: friends, your maps and outfits, account"
	for st in ["normal", "disabled"]:
		_pfp.add_theme_stylebox_override(st, _pill(UiStyle.ROW, false))
	for st in ["hover", "focus", "pressed", "hover_pressed"]:
		_pfp.add_theme_stylebox_override(st, _pill(Color(0.23, 0.18, 0.14, 0.88), true))
	_pfp.pressed.connect(func() -> void: profile_pressed.emit())
	add_child(_pfp)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_right = -10
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pfp.add_child(h)
	var names := VBoxContainer.new()
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", -2)
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(names)
	_pfp_name = _text("", 18, Color.WHITE)
	_pfp_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	names.add_child(_pfp_name)
	var online_row := HBoxContainer.new()
	online_row.alignment = BoxContainer.ALIGNMENT_END
	online_row.add_theme_constant_override("separation", 5)
	online_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.add_child(online_row)
	_pfp_dot = Icons.rect("dot", 9, Color("#5fd38d"))
	_pfp_dot.hide()
	online_row.add_child(_pfp_dot)
	_pfp_online = _text("", 12, UiStyle.DIM)
	_pfp_online.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	online_row.add_child(_pfp_online)
	var avatar := Panel.new()
	avatar.custom_minimum_size = Vector2(48, 48)
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var round := StyleBoxFlat.new()
	round.bg_color = ORANGE
	round.set_corner_radius_all(24)
	avatar.add_theme_stylebox_override("panel", round)
	h.add_child(avatar)
	_pfp_letter = _text("", 24, Color.WHITE)
	_pfp_letter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pfp_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pfp_letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	avatar.add_child(_pfp_letter)
	_pfp_user = Icons.rect("user", 28)
	_pfp_user.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pfp_user.offset_left = -14
	_pfp_user.offset_top = -14
	_pfp_user.offset_right = 14
	_pfp_user.offset_bottom = 14
	avatar.add_child(_pfp_user)


## Name, initial and how many friends are online (asks the server when signed in).
func update_profile() -> void:
	if _pfp == null:
		return
	if not Account.signed_in():
		_pfp_name.text = "Sign in"
		_pfp_online.text = "friends · your maps"
		_pfp_letter.text = ""
		_pfp_user.show()
		_pfp_dot.hide()
		return
	_pfp_name.text = Account.user_name
	_pfp_letter.text = Account.user_name.left(1).to_upper()
	_pfp_user.hide()
	_pfp_online.text = "profile & friends"
	_online_req += 1
	var req := _online_req
	var r := await Account.request(self, HTTPClient.METHOD_GET, "/api/friends")
	if req != _online_req or not r[0]:
		return
	var online := 0
	for f: Dictionary in r[2].get("friends", []):
		if f.get("online", false):
			online += 1
	var waiting: int = (r[2].get("incoming", []) as Array).size()
	var bits: Array[String] = []
	if online > 0:
		bits.append("%d friend%s online" % [online, "" if online == 1 else "s"])
	if waiting > 0:
		bits.append("%d request%s" % [waiting, "" if waiting == 1 else "s"])
	_pfp_online.text = "  ·  ".join(bits) if not bits.is_empty() else "profile & friends"
	_pfp_online.add_theme_color_override("font_color", Color("#5fd38d") if online > 0 else UiStyle.DIM)
	_pfp_dot.visible = online > 0


func _pill(c: Color, accent: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(32)
	if accent:
		s.set_border_width_all(2)
		s.border_color = ORANGE
	return s


## RACE shows only when this map has a track (a start and a finish from the Workshop).
func set_race(available: bool, ranked: bool) -> void:
	_race.visible = available
	var hint := _race.get_child(0) as Label
	if hint:
		hint.text = "timed run · leaderboard" if ranked else "timed test run"


func focus_row(label: String) -> void:
	for b in _rows:
		if b.text.strip_edges() == label:
			b.grab_focus()


## Turned off while the settings panel is open on top, so focus can't wander into the rows.
func set_interactive(on: bool) -> void:
	for b: Button in _rows + ([_pfp] as Array[Button]):
		b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	_list.modulate.a = 1.0 if on else 0.35
	_pfp.modulate.a = 1.0 if on else 0.35


## The title: LOAM in wide-spaced heavy capitals over three thin soil layers (moss, clay, loam).
func _wordmark() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	var title := _text("LOAM", 104, UiStyle.TEXT)
	title.add_theme_font_override("font", UiStyle.heavy_font())
	title.add_theme_constant_override("line_spacing", -18)
	title.add_theme_constant_override("shadow_offset_y", 3)
	box.add_child(title)
	var strata := VBoxContainer.new()
	strata.add_theme_constant_override("separation", 2)
	for band: Array in [[UiStyle.MOSS, 4.0, 250.0], [ORANGE, 3.0, 214.0], [Color(0.36, 0.25, 0.17), 3.0, 168.0]]:
		var r := ColorRect.new()
		r.color = band[0]
		r.custom_minimum_size = Vector2(band[2], band[1])
		r.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		strata.add_child(r)
	box.add_child(strata)
	var pad := Control.new()
	pad.custom_minimum_size.y = 8
	box.add_child(pad)
	return box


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
	b.custom_minimum_size = Vector2(ROW_W, 50)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = label
	UiStyle.style_button(b, 28, label == "QUIT")
	b.mouse_entered.connect(b.grab_focus)
	b.focus_entered.connect(func() -> void: _last_row = b)
	b.pressed.connect(cb)
	if hint != "":
		var h := _text(hint, 14, Color(UiStyle.INK, 0.6))
		h.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
		b.focus_entered.connect(func() -> void: h.add_theme_color_override("font_color", Color(1, 1, 1, 0.85)))
		b.focus_exited.connect(func() -> void: h.add_theme_color_override("font_color", Color(UiStyle.INK, 0.6)))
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
