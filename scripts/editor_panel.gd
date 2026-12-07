extends CanvasLayer
## Trail workshop panels. Input and editing state live in BuildMode.

const Lines := preload("res://scripts/editor_lines.gd")
const ACCENT := Color("#67e1c9")
const PANEL := Color("#14262d")

class Profile extends Control:
	var analysis: Dictionary = {}

	func _draw() -> void:
		var graph: PackedVector2Array = analysis.get("graph", PackedVector2Array())
		if graph.size() < 2:
			return
		var low := INF
		var high := -INF
		for sample in graph:
			low = minf(low, sample.y)
			high = maxf(high, sample.y)
		var spread := maxf(1.0, high - low)
		var run := maxf(graph[-1].x, 0.01)
		var bottom := size.y - 5.0
		for row in 3:
			var y := lerpf(5.0, bottom, row / 2.0)
			draw_line(Vector2(0, y), Vector2(size.x, y), Color("#38515a"))
		var previous := Vector2(0.0, bottom - (graph[0].y - low) / spread * (bottom - 9.0))
		var grades: PackedFloat32Array = analysis["grades"]
		for i in range(1, graph.size()):
			var p := graph[i]
			var next := Vector2(size.x * p.x / run, bottom - (p.y - low) / spread * (bottom - 9.0))
			var color := Lines.grade_color(grades[i])
			draw_colored_polygon(PackedVector2Array([previous, next, Vector2(next.x, bottom),
				Vector2(previous.x, bottom)]), Color(color, 0.24))
			draw_line(previous, next, color, 2.0, true)
			previous = next

var editor
var _tools := []
var _categories := []
var _rows: Dictionary = {}
var _fields: Dictionary = {}
var _title: Label
var _instructions: Label
var _status: Label
var _ground: Label
var _graph: Profile
var _summary: Label
var _profile_panel: PanelContainer
var _inspector: PanelContainer
var _commit: Button
var _remove: Button
var _undo: Button
var _redo: Button
var _draft_actions: HBoxContainer
var _last: Button
var _spawn: Button
var _camera: Button
var _draft_note: Label
var _control_help: Label
var _focus_mode := false


func _ready() -> void:
	layer = 6
	var top := _panel(Vector2(0, 0), Vector2(1, 0), Vector4(14, 12, -14, 0))
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	top.add_child(bar)
	var title := _label("Trail Workshop", 23)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	for caption in ["Sculpt", "Route", "Structures"]:
		var index := _categories.size()
		var tab := _button(bar, caption, func(): editor.select_category(index))
		tab.toggle_mode = true
		_categories.append(tab)
	_undo = _button(bar, "Undo", editor.undo_edit)
	_redo = _button(bar, "Redo", editor.redo_edit)
	_commit = _button(bar, "Build draft", editor.commit_draft)
	_button(bar, "Test ride", editor.test_cursor)
	_button(bar, "Return to ride", editor.exit)

	_inspector = _panel(Vector2(1, 0), Vector2(1, 1), Vector4(-306, 75, -14, -76))
	var scroller := ScrollContainer.new()
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus = true
	_inspector.add_child(scroller)
	var inspect := VBoxContainer.new()
	inspect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspect.add_theme_constant_override("separation", 7)
	scroller.add_child(inspect)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 5)
	grid.add_theme_constant_override("v_separation", 4)
	inspect.add_child(grid)
	for i: int in editor.TOOL_NAMES.size():
		var index := i
		var button := _button(grid, editor.TOOL_NAMES[i], func(): editor.select_tool(index))
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tools.append(button)
	_title = _label("", 20)
	inspect.add_child(_title)
	_instructions = _label("", 12)
	_instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspect.add_child(_instructions)
	var form := VBoxContainer.new()
	inspect.add_child(form)
	_spin(form, "radius", "Brush radius", 1.5, 40, 0.5, " m")
	_spin(form, "strength", "Strength", 0.3, 20, 0.1)
	_spin(form, "edge", "Edge softness", 0.05, 1.0, 0.05)
	_spin(form, "width", "Width", 2.0, 14.0, 0.25, " m")
	_spin(form, "depth", "Trail cut", -2.0, 5.0, 0.1, " m")
	_spin(form, "smoothing", "Profile smoothing", 0, 12, 1, " m")
	_spin(form, "max_grade", "Grade limit (0 = off)", 0, 100, 5, "%")
	_spin(form, "berm", "Berm height", 0, 4, 0.1, " m")
	_spin(form, "rise", "Lip height", 0.25, 8.0, 0.1, " m")
	_spin(form, "top", "Level top", 0.0, 8.0, 0.25, " m")
	_spin(form, "cut", "Gap depth", 0, 10.0, 0.25, " m")
	_spin(form, "lift", "Deck clearance", 0.15, 12.0, 0.15, " m")
	_spin(form, "bank", "Deck bank", -65, 65, 1, "°")
	_spin(form, "gap", "Plank spacing", 0, 10, 0.2, " cm")
	_spin(form, "scale", "Object scale", 0.5, 5.0, 0.1, "×")
	_spin(form, "rotation", "Object rotation", -180, 180, 5, "°")
	_pick(form, "surface", "Surface", ["Packed dirt", "Loose dirt", "Grass", "Keep surface"])
	_pick(form, "kicker", "Kicker material", ["Dirt", "Timber"])
	_pick(form, "wood_style", "Timber style", ["Deck", "Ladder", "Wall ride"])
	_pick(form, "prop_type", "Object", ["Boulder", "Pine", "Log", "Trail marker"])
	_check(form, "supports", "Show timber supports")
	_check(form, "blend_ends", "Blend deck ends into dirt")
	_draft_note = _label("", 12)
	inspect.add_child(_draft_note)
	_draft_actions = HBoxContainer.new()
	inspect.add_child(_draft_actions)
	_remove = _button(_draft_actions, "Remove", editor.remove_point)
	_button(_draft_actions, "Clear", editor.clear_draft)
	_button(_draft_actions, "Next point", editor.next_point)
	_spin(inspect, "point_lift", "Selected point lift", -3.0, 14.0, 0.2, " m")
	_spin(inspect, "point_bank", "Point bank trim", -65, 65, 1, "°")

	inspect.add_child(HSeparator.new())
	_spin(inspect, "run_in", "Run-in speed", 0.0, 90.0, 1.0, " km/h")
	_check(inspect, "show_profile", "Show route profile")
	_check(inspect, "show_grade", "Color route by grade")
	_camera = _button(inspect, "Camera · Orbit", editor.switch_camera)
	_last = _button(inspect, "Test last built feature", editor.test_last)
	_spawn = _button(inspect, "Test nearest saved start", editor.test_spawn)
	_button(inspect, "Save terrain and features", editor.save_now)
	_button(inspect, "Reset terrain…", _confirm_reset)

	_profile_panel = _panel(Vector2(0, 1), Vector2(1, 1), Vector4(14, -183, -321, -76))
	var profile_root := VBoxContainer.new()
	_profile_panel.add_child(profile_root)
	_summary = _label("", 13)
	_summary.clip_text = true
	profile_root.add_child(_summary)
	_graph = Profile.new()
	_graph.custom_minimum_size.y = 54
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile_root.add_child(_graph)

	var footer := _panel(Vector2(0, 1), Vector2(1, 1), Vector4(14, -64, -14, -12))
	var footer_row := HBoxContainer.new()
	footer.add_child(footer_row)
	_control_help = _label("WASD pan · drag RMB orbit · wheel zoom · F5 test · B ride", 13)
	_control_help.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_control_help.clip_text = true
	footer_row.add_child(_control_help)
	_status = _label("", 13)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.clip_text = true
	footer_row.add_child(_status)
	_ground = _label("", 13)
	footer_row.add_child(_ground)
	sync()


func sync() -> void:
	var category: int = editor.category()
	for i in _categories.size():
		_categories[i].set_pressed_no_signal(i == category)
	for i in _tools.size():
		_tools[i].visible = editor.TOOL_CATEGORIES[i] == category
		_tools[i].set_pressed_no_signal(editor.tool == i)
	_title.text = editor.TOOL_NAMES[editor.tool]
	_instructions.text = editor.tool_help()
	var visible_fields: Array = editor.visible_fields()
	for key in _rows:
		var row: Control = _rows[key]
		row.visible = key in visible_fields or key in ["run_in", "show_profile", "show_grade"]
	var drafting: bool = editor.is_drafting()
	_commit.visible = drafting
	_commit.disabled = not editor.can_build()
	_remove.disabled = editor.points.is_empty()
	_draft_actions.visible = drafting and not editor.points.is_empty()
	if editor.points.is_empty():
		_rows["point_lift"].hide()
		_rows["point_bank"].hide()
	_draft_note.text = "%d points   •   point %s" % [editor.points.size(),
		str(editor.selected_point + 1) if editor.selected_point >= 0 else "–"]
	_draft_note.visible = drafting and not editor.points.is_empty()
	_undo.disabled = not editor.can_undo()
	_redo.disabled = not editor.can_redo()
	_last.disabled = editor.last_start.is_empty()
	_spawn.disabled = editor.terrain.editor_data.get("spawns", []).is_empty()
	_camera.text = "Camera · Free fly" if editor.fly else "Camera · Orbit"
	for key in _fields:
		var control: Control = _fields[key]
		var value: Variant = editor.field_value(key)
		if control is SpinBox:
			control.set_value_no_signal(value)
		elif control is OptionButton:
			control.select(value)
		else:
			control.set_pressed_no_signal(value)


func update_readout(hit: Variant, message: String, controller: bool, rewind: bool) -> void:
	_ground.text = "Aim at the terrain"
	if hit != null:
		var point: Vector3 = hit
		_ground.text = "ELEVATION  %.1f m   ·   GRADE  %.0f°" % [point.y, editor.slope_angle(point)]
	_control_help.text = ("Sticks move · RT use · LB/RB tools · Y controls · X test · Select ride" if controller
		else "WASD move · RMB look · Enter build · F5 test · F6 test last · B ride")
	if rewind:
		_control_help.text += "   ·   Editing from replay"
	_status.text = message
	_status.tooltip_text = message


func update_profile(analysis: Dictionary) -> void:
	_profile_panel.visible = analysis.has("length") and editor.field_value("show_profile")
	if _profile_panel.visible:
		_summary.text = "%.0f m route    %+.1f m drop    %.0f km/h est. peak    %.2f s est. air    %.1f m/s est. impact" % [
			analysis.length, analysis.drop, analysis.speed, analysis.air, analysis.impact]
		_graph.analysis = analysis
		_graph.queue_redraw()


func toggle_focus() -> bool:
	_focus_mode = not _focus_mode
	if _focus_mode:
		var button: Button = _tools[editor.tool]
		button.grab_focus()
	else:
		leave_focus()
	return _focus_mode


func adjust_focused(direction: int) -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused is LineEdit:
		focused = focused.get_parent() as Control
	if focused is SpinBox:
		focused.value += direction * focused.step
		return true
	if focused is OptionButton and focused.item_count > 1:
		var next := posmod(focused.selected + direction, focused.item_count)
		focused.select(next)
		focused.item_selected.emit(next)
		return true
	return false


func leave_focus() -> void:
	_focus_mode = false
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()


func _panel(anchor_min: Vector2, anchor_max: Vector2, offsets: Vector4) -> PanelContainer:
	var panel := PanelContainer.new()
	add_child(panel)
	panel.anchor_left = anchor_min.x
	panel.anchor_top = anchor_min.y
	panel.anchor_right = anchor_max.x
	panel.anchor_bottom = anchor_max.y
	panel.offset_left = offsets.x
	panel.offset_top = offsets.y
	panel.offset_right = offsets.z
	panel.offset_bottom = offsets.w
	var style := StyleBoxFlat.new()
	style.bg_color = Color(PANEL, 0.96)
	style.border_color = Color("#43626b")
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.set_content_margin_all(11)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _label(caption: String, size: int) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", ACCENT if size >= 20 else Color("#d4e1e3"))
	return label


func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.pressed.connect(action)
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_pressed_color", ACCENT)
	button.custom_minimum_size.y = 29
	parent.add_child(button)
	return button


func _row(parent: Control, key: String, caption: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var label := _label(caption, 13)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	parent.add_child(row)
	_rows[key] = row
	return row


func _spin(parent: Control, key: String, caption: String, lo: float, hi: float, step: float, suffix := "") -> void:
	var row := _row(parent, key, caption)
	var input := SpinBox.new()
	input.min_value = lo
	input.max_value = hi
	input.step = step
	input.suffix = suffix
	input.custom_minimum_size.x = 105
	input.value_changed.connect(func(value: float): editor.set_field(key, value))
	row.add_child(input)
	_fields[key] = input


func _pick(parent: Control, key: String, caption: String, items: Array) -> void:
	var row := _row(parent, key, caption)
	var input := OptionButton.new()
	for item: String in items:
		input.add_item(item)
	input.item_selected.connect(func(value: int): editor.set_field(key, value))
	row.add_child(input)
	_fields[key] = input


func _check(parent: Control, key: String, caption: String) -> void:
	var input := CheckBox.new()
	input.text = caption
	input.toggled.connect(func(value: bool): editor.set_field(key, value))
	parent.add_child(input)
	_rows[key] = input
	_fields[key] = input


func _confirm_reset() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset terrain?"
	dialog.dialog_text = "Restore the generated map and remove custom terrain, routes, and objects."
	dialog.confirmed.connect(editor.reset_map)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
