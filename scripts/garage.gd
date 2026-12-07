class_name Garage
extends Control
## Garage (from the main menu): dress the rider and paint the bike. Pick a stock kit, or
## design your own (clothing style, pattern and colours, gloves, shoes, helmet, goggles,
## skin and hair; bike frame paint, accents, decals, fork accents and finish). Changes show
## live on the rider and bike behind the panel, through a turntable camera you can drag.

signal closed

const ORANGE := Color(0.95, 0.47, 0.16)
const PANEL_W := 470.0

var bike: Node3D
var _look: Dictionary
var _tab := 0
var _tabs: Array[Button] = []
var _list: VBoxContainer
var _scroll: ScrollContainer
var _cam: Camera3D
var _prev_cam: Camera3D
var _yaw := 2.35
var _pitch := 0.16
var _dist := 3.5
var _dragging := false
var _kit_buttons: Array[Button] = []
var _design := ""          # "shirt" / "pants" / "helmet" while the outfit designer is open
var _designer: GarageDesigner
var _focus := Vector3.ZERO     # smoothed camera target
var _want_dist := 3.5
var _want_yaw := NAN           # NAN = free (auto-turn / drag)
var _painting3d := false


func _init(the_bike: Node3D) -> void:
	bike = the_bike


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	process_mode = Node.PROCESS_MODE_ALWAYS
	_look = GarageLook.get_look()
	_build_ui()
	_setup_camera()
	_show_tab(0)


## Esc / (B): leave the designer first, then the Garage.
func back() -> void:
	if _design != "":
		_design = ""
		_show_tab(0)
	else:
		close()


func close() -> void:
	GarageLook.save()
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	if _cam:
		_cam.queue_free()
		_cam = null
	set_process(false)
	closed.emit()


# ------------------------------------------------------------------ preview camera

func _setup_camera() -> void:
	_prev_cam = get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.near = 0.05
	_cam.h_offset = -0.75          # bike sits right of centre, clear of the panel
	_cam.process_mode = Node.PROCESS_MODE_ALWAYS
	bike.get_parent().add_child(_cam)
	_cam.current = true
	_focus = _target()
	_place_camera()


## What the camera looks at: the whole bike, or the part being designed.
func _target() -> Vector3:
	var sk := _rider()
	if _design == "" or sk == null:
		return bike.global_position + Vector3.UP * 0.85
	var s := sk.skeleton
	var bone := func(b: int) -> Transform3D: return s.global_transform * s.get_bone_global_pose(b)
	match _design:
		"shirt":
			return (bone.call(RiderSkin.B.CHEST) as Transform3D).origin
		"pants":
			var hip: Vector3 = (bone.call(RiderSkin.B.PELVIS) as Transform3D).origin
			var knees: Vector3 = ((bone.call(RiderSkin.B.SH_L) as Transform3D).origin + (bone.call(RiderSkin.B.SH_R) as Transform3D).origin) * 0.5
			return hip.lerp(knees, 0.6)
		"helmet":
			return (bone.call(RiderSkin.B.HEAD) as Transform3D) * Vector3(0, 0.19, 0)
	return bike.global_position + Vector3.UP * 0.85


## The rider shown in the garage (the live skin nearest the bike).
func _rider() -> RiderSkin:
	var best: RiderSkin = null
	var best_d := INF
	for w in RiderSkin._skins:
		var sk := w.get_ref() as RiderSkin
		if sk and sk.is_inside_tree() and sk.is_visible_in_tree():
			var d := sk.global_position.distance_squared_to(bike.global_position)
			if d < best_d:
				best_d = d
				best = sk
	return best


func _place_camera() -> void:
	if _cam == null or not is_instance_valid(bike):
		return
	var target := _focus
	var heading := -bike.global_transform.basis.z
	heading.y = 0.0
	var base := atan2(heading.x, heading.z)
	var dir := Vector3(sin(base + _yaw) * cos(_pitch), sin(_pitch), cos(base + _yaw) * cos(_pitch))
	_cam.global_position = target + dir * _dist
	_cam.look_at(target, Vector3.UP)
	_cam.h_offset = -0.75 * _dist / 3.5     # keep the subject clear of the panel at any zoom


func _process(delta: float) -> void:
	var k := 1.0 - exp(-delta * 6.0)
	if not is_nan(_want_yaw):
		_yaw = lerp_angle(_yaw, _want_yaw, k)
	elif not _dragging and _design == "":
		_yaw += delta * 0.12
	_focus = _focus.lerp(_target(), k)
	_dist = lerpf(_dist, _want_dist, k)
	_place_camera()


func _gui_input(event: InputEvent) -> void:
	# drags on the open area (outside the panel) turn the bike; in the designer the left
	# button paints straight onto the rider and the right button turns
	var designing := _designer != null and is_instance_valid(_designer)
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and designing:
			if mb.pressed:
				_paint_ray(mb.position, true)
			else:
				_painting3d = false
				_designer.release()
		elif mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
			if mb.pressed:
				_want_yaw = NAN
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_want_dist = maxf(0.7 if designing else 2.2, _want_dist * 0.9)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_want_dist = minf(6.0, _want_dist / 0.9)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _painting3d:
			_paint_ray(mm.position, false)
		elif _dragging:
			_yaw -= mm.relative.x * 0.008
			_pitch = clampf(_pitch + mm.relative.y * 0.005, -0.4, 0.9)


## Paint where the mouse ray meets the rider (only on the garment being designed).
func _paint_ray(pos: Vector2, press: bool) -> void:
	if _cam == null:
		return
	if press:
		_designer.build_pick(_rider())
	var hit = _designer.pick(_cam.project_ray_origin(pos), _cam.project_ray_normal(pos))
	if hit is Vector2 and (hit as Vector2).x >= 0.0:
		if press or not _painting3d:
			_painting3d = true
			_designer.press_at(hit)
		else:
			_designer.drag_to(hit)
	elif press:
		_painting3d = true     # started off the garment: keep tracking, paint once it's reached


func _unhandled_input(event: InputEvent) -> void:
	# right stick / shoulder buttons also turn the preview
	if event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis == JOY_AXIS_RIGHT_X:
		_yaw -= (event as InputEventJoypadMotion).axis_value * 0.08
	elif event is InputEventJoypadButton and event.pressed:
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER: _show_tab(0)
			JOY_BUTTON_RIGHT_SHOULDER: _show_tab(1)


# ------------------------------------------------------------------ layout

func _build_ui() -> void:
	var g := Gradient.new()
	g.set_color(0, Color(0.03, 0.03, 0.04, 0.92))
	g.set_color(1, Color(0.03, 0.03, 0.04, 0.0))
	g.add_point(0.62, Color(0.03, 0.03, 0.04, 0.78))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_to = Vector2(1, 0)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	bg.offset_right = PANEL_W + 260
	add_child(bg)

	var panel := VBoxContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_left = 48
	panel.offset_top = 40
	panel.offset_right = 48 + PANEL_W
	panel.offset_bottom = -28
	panel.add_theme_constant_override("separation", 10)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)
	panel.add_child(_text("GARAGE", 48, Color.WHITE))
	panel.add_child(_text("DRESS THE RIDER  ·  PAINT THE BIKE", 13, ORANGE))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	panel.add_child(tabs)
	for i in 2:
		var b := _button(["RIDER", "BIKE"][i], func() -> void:
			_design = ""
			_show_tab(i), 18)
		b.custom_minimum_size = Vector2(140, 38)
		tabs.add_child(b)
		_tabs.append(b)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	_scroll.add_child(_list)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	panel.add_child(bottom)
	var done := _button("DONE", close, 20, true)
	done.custom_minimum_size = Vector2(160, 44)
	bottom.add_child(done)
	var reset := _button("Reset tab", _reset_tab, 15)
	reset.custom_minimum_size = Vector2(120, 44)
	bottom.add_child(reset)
	var hint := _text("Drag the bike to turn it · wheel to zoom · Esc / (B) back", 12, Color(1, 1, 1, 0.5))
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.offset_left = -420
	hint.offset_top = -40
	add_child(hint)


func _show_tab(i: int) -> void:
	_tab = i
	for k in _tabs.size():
		_tabs[k].button_pressed = k == i
		_style(_tabs[k], k == i)
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_kit_buttons.clear()
	if _designer != null and _design == "":
		_want_yaw = NAN        # leaving the designer: back to the slow turntable
		_want_dist = 3.5
		_pitch = 0.16
	_designer = null
	if _design != "":
		var d := GarageDesigner.new(_design, _style)
		d.finished.connect(back)
		d.view_requested.connect(func(yaw: float) -> void: _want_yaw = yaw)
		_list.add_child(d)
		_designer = d
		_want_dist = {"shirt": 1.7, "pants": 2.1, "helmet": 1.0}[_design]
		_want_yaw = 0.55 if _design == "helmet" else 0.0
		_pitch = 0.12
	elif i == 0:
		_build_rider()
	else:
		_build_bike()
	_scroll.scroll_vertical = 0
	if not _kit_buttons.is_empty():
		var first := _kit_buttons[0]
		(func() -> void:
			if is_instance_valid(first) and first.is_inside_tree():
				first.grab_focus()).call_deferred()


func _reset_tab() -> void:
	var keys := GarageLook.RIDER_KEYS if _tab == 0 else GarageLook.BIKE_KEYS
	for k: String in keys:
		_look[k] = GarageLook.DEFAULT[k]
	_look["kit" if _tab == 0 else "bike_kit"] = 0
	if _tab == 0:
		for layer: String in GarageLook.ART:
			GarageLook.set_art(layer, null)
	_changed()
	_show_tab(_tab)


# ------------------------------------------------------------------ rider tab

func _build_rider() -> void:
	_section("STOCK KITS")
	_kits(GarageLook.KITS, "kit", func(i: int) -> void: GarageLook.use_kit(_look, i))
	_section("DRAW YOUR OWN GEAR")
	var name_row := HBoxContainer.new()
	var nl := _text("Outfit name", 15, Color.WHITE)
	nl.custom_minimum_size = Vector2(150, 0)
	name_row.add_child(nl)
	var name_edit := LineEdit.new()
	name_edit.text = str(_look.get("name", "My outfit"))
	name_edit.max_length = 40
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t: String) -> void: _look["name"] = t)
	name_row.add_child(name_edit)
	_list.add_child(name_row)
	var paint_row := HBoxContainer.new()
	paint_row.add_theme_constant_override("separation", 6)
	var layers: Array = [["Shirt", "shirt"], ["Trousers", "pants"]]
	if int(_look["helmet"]) == 0:
		layers.append(["Helmet", "helmet"])
	for pair: Array in layers:
		var layer: String = pair[1]
		var b := _button(pair[0] + ("  ●" if not GarageLook.art_blank(layer) else ""), func() -> void:
			_design = layer
			_show_tab(0), 15, true)
		b.custom_minimum_size = Vector2(0, 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		paint_row.add_child(b)
	_list.add_child(paint_row)
	_list.add_child(_text("Paint, fill, stickers and text over the colours below.", 12, Color(1, 1, 1, 0.55)))
	_section("DESIGN YOUR OWN — TOP")
	_choice("Style", "top_style", GarageLook.TOP_STYLES, true)
	_choice("Pattern", "top_pattern", GarageLook.TOP_PATTERNS, true)
	_colors("Main colour", "top_a", GarageLook.SWATCHES, true)
	_colors("Second colour", "top_b", GarageLook.SWATCHES, true)
	_colors("Accent colour", "top_c", GarageLook.SWATCHES, true)
	_section("TROUSERS")
	_choice("Pattern", "bottom_pattern", GarageLook.BOTTOM_PATTERNS, true)
	_colors("Main colour", "bottom_a", GarageLook.SWATCHES, true)
	_colors("Second colour", "bottom_b", GarageLook.SWATCHES, true)
	_colors("Accent colour", "bottom_c", GarageLook.SWATCHES, true)
	_section("GLOVES & SHOES")
	_colors("Gloves", "gloves", GarageLook.SWATCHES, true)
	_colors("Shoes", "shoes", GarageLook.SWATCHES, true)
	_colors("Soles", "soles", GarageLook.SWATCHES, true)
	_section("HELMET & GOGGLES")
	_choice("Helmet", "helmet", GarageLook.HELMETS, true)
	if int(_look["helmet"]) == 0:
		_paint_row("Shell", "fh_shell_on", "fh_shell", true)
		_paint_row("Visor & accents", "fh_accent_on", "fh_accent", true)
		_toggle("Mud splatter", "fh_clean", true)
		_toggle("Sponsor stickers", "fh_stickers", false)
		_choice("Helmet finish", "fh_finish", GarageLook.FINISHES, true)
	if int(_look["helmet"]) == 1:
		_colors("Shell", "helmet_a", GarageLook.SWATCHES, true)
		_colors("Stripe & visor", "helmet_b", GarageLook.SWATCHES, true)
	_colors("Goggle frame", "goggle", GarageLook.SWATCHES, true)
	_colors("Lens", "lens", ["#08080a", "#c9a227", "#d8452a", "#2a7de1", "#7a3fc4", "#3fa34d", "#b9bcbf"], true)
	_section("RIDER")
	_colors("Skin tone", "skin", GarageLook.SKIN_TONES, true)
	_colors("Hair", "hair", ["#2a1c14", "#5a3a22", "#9a6a3a", "#d8b26a", "#151515", "#8a8a8a", "#b8442a"], true)


# ------------------------------------------------------------------ bike tab

func _build_bike() -> void:
	_section("STOCK PAINT")
	_kits(GarageLook.BIKE_KITS, "bike_kit", func(i: int) -> void: GarageLook.use_bike_kit(_look, i))
	_section("CUSTOM PAINT")
	_paint_row("Frame", "frame_on", "frame")
	_paint_row("Frame accents", "accent_on", "accent")
	_paint_row("Decals", "decal_on", "decal")
	_paint_row("Fork & shock accents", "fork_on", "fork")
	_choice("Finish", "finish", GarageLook.FINISHES, false)


func _paint_row(label: String, on_key: String, color_key: String, rider := false) -> void:
	var head := HBoxContainer.new()
	var l := _text(label, 15, Color.WHITE)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var cb := CheckBox.new()
	cb.text = "custom"
	cb.button_pressed = bool(_look[on_key])
	cb.toggled.connect(func(on: bool) -> void:
		_look[on_key] = on
		_look["kit" if rider else "bike_kit"] = -1
		_changed())
	head.add_child(cb)
	_list.add_child(head)
	_swatch_grid(color_key, GarageLook.SWATCHES, rider, func() -> void:
		_look[on_key] = true
		cb.set_pressed_no_signal(true))


# ------------------------------------------------------------------ widgets

func _section(t: String) -> void:
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 6)
	_list.add_child(gap)
	var l := _text(t, 13, ORANGE)
	_list.add_child(l)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.12)
	line.custom_minimum_size = Vector2(0, 1)
	_list.add_child(line)


func _kits(kits: Array, key: String, use: Callable) -> void:
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_list.add_child(grid)
	for i in kits.size():
		var b := _button(kits[i][0], func() -> void:
			use.call(i)
			_changed()
			_show_tab(_tab), 14)
		b.custom_minimum_size = Vector2(146, 36)
		_style(b, int(_look[key]) == i)
		grid.add_child(b)
		_kit_buttons.append(b)
	if int(_look[key]) < 0:
		var note := _text("Custom design (edit below, or pick a kit to start from)", 12, Color(1, 1, 1, 0.55))
		_list.add_child(note)


func _choice(label: String, key: String, items: Array, rider: bool) -> void:
	var row := HBoxContainer.new()
	var l := _text(label, 15, Color.WHITE)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var ob := OptionButton.new()
	for it: String in items:
		ob.add_item(it)
	ob.select(clampi(int(_look[key]), 0, items.size() - 1))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.item_selected.connect(func(i: int) -> void:
		_look[key] = i
		_look["kit" if rider else "bike_kit"] = -1
		_changed()
		if key == "helmet":
			_show_tab(_tab))
	row.add_child(ob)
	_list.add_child(row)


## On/off row. inverted: the box shows "on" when the key is false (e.g. mud shown = not clean).
func _toggle(label: String, key: String, inverted: bool) -> void:
	var cb := CheckBox.new()
	cb.text = label
	cb.add_theme_font_size_override("font_size", 15)
	cb.button_pressed = bool(_look[key]) != inverted
	cb.toggled.connect(func(on: bool) -> void:
		_look[key] = on != inverted
		_look["kit"] = -1
		_changed())
	_list.add_child(cb)


func _colors(label: String, key: String, swatches: Array, rider: bool) -> void:
	_list.add_child(_text(label, 15, Color.WHITE))
	_swatch_grid(key, swatches, rider, Callable())


func _swatch_grid(key: String, swatches: Array, rider: bool, also: Callable) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 5)
	_list.add_child(flow)
	var current := GarageLook.col(_look, key)
	var buttons: Array[Button] = []
	var picker := ColorPickerButton.new()
	var pick := func(c: Color) -> void:
		_look[key] = "#" + c.to_html(false)
		_look["kit" if rider else "bike_kit"] = -1
		if also.is_valid():
			also.call()
		for b in buttons:
			_swatch_style(b, Color.html(b.get_meta("c")), Color.html(b.get_meta("c")).is_equal_approx(c))
		picker.color = c
		_changed()
	for hex: String in swatches:
		var b := Button.new()
		b.custom_minimum_size = Vector2(30, 30)
		b.set_meta("c", hex)
		b.focus_mode = Control.FOCUS_ALL
		b.tooltip_text = hex
		_swatch_style(b, Color.html(hex), Color.html(hex).is_equal_approx(current))
		b.pressed.connect(func() -> void: pick.call(Color.html(hex)))
		flow.add_child(b)
		buttons.append(b)
	picker.custom_minimum_size = Vector2(44, 30)
	picker.color = current
	picker.edit_alpha = false
	picker.tooltip_text = "Any colour"
	picker.text = "+"
	picker.color_changed.connect(func(c: Color) -> void: pick.call(c))
	flow.add_child(picker)


func _swatch_style(b: Button, c: Color, selected: bool) -> void:
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.set_corner_radius_all(4)
		var w := 3 if selected else (2 if st in ["hover", "focus"] else 1)
		s.set_border_width_all(w)
		s.border_color = Color.WHITE if selected else (ORANGE if st in ["hover", "focus"] else Color(1, 1, 1, 0.18))
		b.add_theme_stylebox_override(st, s)


func _changed() -> void:
	GarageLook.apply_rider(_look)
	GarageLook.apply_bike(bike, _look)


func _text(t: String, size_px: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(t: String, cb: Callable, size_px := 15, accent := false) -> Button:
	var b := Button.new()
	b.text = t
	b.add_theme_font_size_override("font_size", size_px)
	b.pressed.connect(cb)
	_style(b, accent)
	return b


func _style(b: Button, on: bool) -> void:
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, _box(Color(0.62, 0.33, 0.15, 0.9) if on else Color(0.12, 0.12, 0.13, 0.8), on))
	# selected = filled orange; hover / keyboard focus = outlined, so they don't look selected
	var hover := _box(Color(0.62, 0.33, 0.15, 0.9) if on else Color(0.2, 0.2, 0.22, 0.9), true)
	for st in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, hover)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_corner_radius_all(3)
	focus.set_border_width_all(2)
	focus.border_color = Color(1, 0.75, 0.5)
	b.add_theme_stylebox_override("focus", focus)
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, Color.WHITE)


func _box(c: Color, accent: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(3)
	s.content_margin_left = 8
	s.content_margin_right = 8
	if accent:
		s.border_width_left = 4
		s.border_color = ORANGE
	return s
