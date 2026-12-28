class_name HouseDesktop
extends CanvasLayer
## The bedroom computer: a desktop with an app for each of the game's tools. Icons in a grid
## (mouse, keys or stick), a taskbar with the clock, and the Clips app as a window on the desktop
## (your saved clips: open one in the clip editor). The other apps hand off to Main, which opens
## the real screen (trail builder, community maps, outfits, the workshop...). Esc / B: a window
## closes, then the desktop (back to the chair).

const RideReplay := preload("res://scripts/ride_replay.gd")

signal app(what: String)              # builder / community / outfits / garage / tweaks / multiplayer / profile / maps / radio / clip:<path>
signal closed

## [id, name, colour, glyph]
const APPS := [
	["clips", "Clip Editor", "#c8482f", "▶"],
	["builder", "Trail Builder", "#7d9a58", "✎"],
	["community", "Community Maps", "#3c6e71", "⛰"],
	["outfits", "Outfit Browser", "#7b4b6b", "👕"],
	["garage", "Bike Workshop", "#d9b36a", "⚙"],
	["tweaks", "Tweak Menu", "#b23a48", "≡"],
	["maps", "Map Board", "#5a6f8a", "◈"],
	["trails", "Trail Map", "#4f7a3a", "⌇"],
	["multiplayer", "Ride Online", "#2f4d5c", "⇄"],
	["profile", "Profile", "#8c4a35", "ID"],
	["radio", "Record Player", "#a7713a", "♪"],
]

var _icons: Array[Button] = []
var _win: PanelContainer
var _win_list: VBoxContainer
var _clock: Label
var _status: Label
var _root: Control


func _init() -> void:
	layer = 105
	visible = false
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiStyle.theme()
	add_child(_root)
	# wallpaper: a dusk gradient with the house's mountains in it
	var wall := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color("#1d2b3a"))
	g.set_color(1, Color("#c4673a"))
	g.add_point(0.62, Color("#5a6f8a"))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0.5, 0)
	gt.fill_to = Vector2(0.5, 1)
	wall.texture = gt
	wall.set_anchors_preset(Control.PRESET_FULL_RECT)
	wall.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_root.add_child(wall)
	var peaks := Control.new()
	peaks.set_anchors_preset(Control.PRESET_FULL_RECT)
	peaks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	peaks.draw.connect(func() -> void:
		var s := peaks.size
		for layer_i in 3:
			var pts := PackedVector2Array()
			var base := s.y * (0.62 + layer_i * 0.1)
			pts.append(Vector2(0, s.y))
			for i in 25:
				var x := s.x * i / 24.0
				var h := (0.5 + 0.5 * sin(i * 1.7 + layer_i * 2.3)) * (0.5 + 0.5 * sin(i * 0.6 + layer_i)) * s.y * (0.22 - layer_i * 0.05)
				pts.append(Vector2(x, base - h))
			pts.append(Vector2(s.x, s.y))
			peaks.draw_colored_polygon(pts, Color(0.06, 0.07, 0.1, 0.35 + layer_i * 0.2)))
	_root.add_child(peaks)
	var brand := UiStyle.label("LOAM OS", 120, Color(1, 1, 1, 0.08))
	brand.add_theme_font_override("font", UiStyle.heavy_font())
	brand.set_anchors_preset(Control.PRESET_CENTER)
	brand.offset_left = -300
	brand.offset_right = 300
	brand.offset_top = -120
	brand.offset_bottom = 20
	brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	brand.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(brand)
	# the icons
	var grid := GridContainer.new()
	grid.columns = 3
	grid.position = Vector2(48, 44)
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 14)
	_root.add_child(grid)
	for a: Array in APPS:
		var b := Button.new()
		b.flat = true
		b.custom_minimum_size = Vector2(132, 132)
		b.focus_mode = Control.FOCUS_ALL
		var hi := StyleBoxFlat.new()
		hi.bg_color = Color(1, 1, 1, 0.14)
		hi.border_color = UiStyle.ACCENT
		hi.set_border_width_all(2)
		hi.set_corner_radius_all(8)
		b.add_theme_stylebox_override("focus", hi)
		b.add_theme_stylebox_override("hover", hi)
		var tile := Panel.new()
		var ts := StyleBoxFlat.new()
		ts.bg_color = Color(String(a[2]))
		ts.set_corner_radius_all(16)
		ts.shadow_color = Color(0, 0, 0, 0.35)
		ts.shadow_size = 6
		ts.shadow_offset = Vector2(0, 3)
		tile.add_theme_stylebox_override("panel", ts)
		tile.position = Vector2(30, 10)
		tile.size = Vector2(72, 72)
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(tile)
		var glyph := UiStyle.label(String(a[3]), 38, Color.WHITE)
		glyph.set_anchors_preset(Control.PRESET_FULL_RECT)
		glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(glyph)
		var name_l := UiStyle.label(String(a[1]), 16, Color.WHITE)
		UiStyle.shadow(name_l)
		name_l.position = Vector2(0, 88)
		name_l.size = Vector2(132, 40)
		name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		name_l.autowrap_mode = TextServer.AUTOWRAP_WORD
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(name_l)
		b.pressed.connect(_launch.bind(String(a[0])))
		b.mouse_entered.connect(b.grab_focus)
		b.focus_entered.connect(func() -> void: _status.text = String(a[1]))
		grid.add_child(b)
		_icons.append(b)
	# the taskbar
	var bar := PanelContainer.new()
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color(0.05, 0.04, 0.035, 0.92)
	bs.content_margin_left = 14
	bs.content_margin_right = 18
	bar.add_theme_stylebox_override("panel", bs)
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -52
	_root.add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	bar.add_child(row)
	var start := UiStyle.label("◆ LOAM", 20, UiStyle.ACCENT_TEXT)
	start.add_theme_font_override("font", UiStyle.heavy_font())
	row.add_child(start)
	_status = UiStyle.label("", 18, UiStyle.DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_status)
	var off := Button.new()
	off.text = "Log off"
	off.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(off, 16, true)
	off.pressed.connect(close)
	row.add_child(off)
	_clock = UiStyle.label("", 20, Color.WHITE)
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_clock)
	# the Clips window
	_win = PanelContainer.new()
	var wsb := UiStyle.panel()
	wsb.border_color = UiStyle.ACCENT
	wsb.set_border_width_all(2)
	wsb.set_corner_radius_all(8)
	_win.add_theme_stylebox_override("panel", wsb)
	_win.set_anchors_preset(Control.PRESET_CENTER)
	_win.offset_left = -360
	_win.offset_right = 420
	_win.offset_top = -260
	_win.offset_bottom = 240
	_win.hide()
	_root.add_child(_win)
	var wv := VBoxContainer.new()
	wv.add_theme_constant_override("separation", 10)
	_win.add_child(wv)
	var head := HBoxContainer.new()
	wv.add_child(head)
	var wt := UiStyle.label("▶  CLIP EDITOR", 24, Color.WHITE)
	wt.add_theme_font_override("font", UiStyle.heavy_font())
	wt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(wt)
	var x := Button.new()
	x.text = "✕"
	x.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(x, 18, true)
	x.pressed.connect(_close_window)
	head.add_child(x)
	wv.add_child(UiStyle.label("Your saved clips. Pick one to open it in the editor.", 16, UiStyle.DIM))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	wv.add_child(scroll)
	_win_list = VBoxContainer.new()
	_win_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_win_list.add_theme_constant_override("separation", 4)
	scroll.add_child(_win_list)
	UiStyle.add_pointer(_root)


func open() -> void:
	visible = true
	_win.hide()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_icons[0].grab_focus.call_deferred()


func close() -> void:
	visible = false
	closed.emit()


func _process(_dt: float) -> void:
	if visible:
		var t := Time.get_time_dict_from_system()
		_clock.text = "%02d:%02d" % [t.hour, t.minute]


func _launch(what: String) -> void:
	if what == "clips":
		_open_clips()
		return
	if what != "radio":
		visible = false                      # (the app's own screen takes over)
	app.emit(what)


func _open_clips() -> void:
	for c in _win_list.get_children():
		c.queue_free()
	var files := RideReplay.list_saved()
	if files.is_empty():
		_win_list.add_child(UiStyle.label("No clips yet. Watch a replay after a ride and use Save clip.", 18, UiStyle.DIM))
	var first: Button
	for path: String in files:
		var h := RideReplay.read_header(path)
		var len_s := float(h.get("length", 0.0))
		var b := Button.new()
		b.text = "%s      %d:%02d" % [String(h.get("title", path.get_file())), int(len_s) / 60, int(len_s) % 60]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UiStyle.style_button(b, 18)
		b.pressed.connect(func() -> void:
			visible = false
			app.emit("clip:" + path))
		_win_list.add_child(b)
		if first == null:
			first = b
	_win.show()
	if first:
		first.grab_focus.call_deferred()


func _close_window() -> void:
	_win.hide()
	_icons[0].grab_focus()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu_back") or event.is_action_pressed("menu") or event.is_action_pressed("ui_cancel"):
		if _win.visible:
			_close_window()
		else:
			close()
		get_viewport().set_input_as_handled()
