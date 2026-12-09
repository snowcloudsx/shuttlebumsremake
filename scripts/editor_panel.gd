extends CanvasLayer
## Map editor UI, laid out like the reference video (inspiration/editor/Download(10).mp4):
## a "MAP EDITOR" panel on the left with a numbered tool list, brush rows with - / +
## and a ground readout; a rewind banner at the top; button prompts bottom-right; and
## flight labels ("0.6 s air · 0.2 m to flat", red "crash: ...") pinned to the predicted
## line in the world. Input and editing state live in BuildMode (`editor`).

const Lines := preload("res://scripts/editor_lines.gd")
const ORANGE := Color("#f08a3c")
const RED := Color("#ff4b3e")
const SELECTED_BG := Color(0.47, 0.23, 0.09, 0.95)
const PANEL_BG := Color(0.055, 0.06, 0.07, 0.88)
const TEXT := Color("#e8e8e8")
const DIM := Color("#8e9297")
const CHIP_BG := Color(0.22, 0.23, 0.25, 0.92)
const T := Terrain.Tool

## [hotkey, caption, tool]. Several entries can share a tool (they preset its fields).
const ITEMS := [
	["1", "Raise / lower", T.RAISE],
	["2", "Smooth", T.SMOOTH],
	["3", "Flatten", T.FLATTEN],
	["4", "Trail", T.PATH],
	["5", "Shape (lips)", T.LIP],
	["6", "Kicker (dirt or wood)", T.LIP],
	["7", "Roughen / pinch", T.ROUGHEN],
	["8", "Paint", T.PAINT],
	["9", "Trail paint", T.PAINT],
	["0", "Clear", T.CLEAR],
	["R", "Restore (original)", T.RESTORE],
	["I", "Place (rocks, trees...)", T.OBJECT],
	["N", "North Shore (wood)", T.WOOD],
	["", "Gap jump", T.JUMP],
	["", "Berm", T.BERM],
	["", "Bank wall", T.BERM],
	["", "Erase paint", T.ERASE],
	["", "Start flags", T.SPAWN],
	["", "Race start", T.GATE],
	["", "Race checkpoint", T.GATE],
	["", "Race finish", T.GATE],
]
const ITEM_KEYS := {KEY_1: 0, KEY_2: 1, KEY_3: 2, KEY_4: 3, KEY_5: 4, KEY_6: 5, KEY_7: 6,
	KEY_8: 7, KEY_9: 8, KEY_0: 9, KEY_R: 10, KEY_I: 11, KEY_N: 12}
## Tools that are one list entry with a mode row (Raise / lower; Flatten: level / slope).
const ALIASES := {T.LOWER: T.RAISE, T.TRAIL: T.FLATTEN}

## key -> [caption, min, max, step, format]
const NUMBERS := {
	"radius": ["Size", 1.5, 40.0, 0.5, "%.1f m"],
	"strength": ["Strength", 0.3, 20.0, 1.0, ""],
	"width": ["Width", 2.0, 14.0, 0.25, "%.2f m"],
	"depth": ["Trail cut", -2.0, 5.0, 0.1, "%.1f m"],
	"smoothing": ["Smoothing", 0.0, 12.0, 1.0, "%.0f m"],
	"max_grade": ["Max grade", 0.0, 100.0, 5.0, "%.0f%%"],
	"berm": ["Berm", 0.0, 4.0, 0.1, "%.1f m"],
	"roller_h": ["Rollers", 0.0, 2.5, 0.1, "%.1f m"],
	"roller_gap": ["Roller spacing", 3.0, 16.0, 0.5, "%.1f m"],
	"wall": ["Wall height", 0.5, 5.0, 0.1, "%.1f m"],
	"rise": ["Lip height", 0.25, 8.0, 0.1, "%.1f m"],
	"lip_angle": ["Lip angle", 10.0, 60.0, 1.0, "%.0f°"],
	"top": ["Level top", 0.0, 8.0, 0.25, "%.2f m"],
	"cut": ["Gap depth", 0.0, 10.0, 0.25, "%.2f m"],
	"lift": ["Clearance", 0.15, 12.0, 0.15, "%.2f m"],
	"bank": ["Bank", -65.0, 65.0, 1.0, "%.0f°"],
	"gap": ["Plank gap", 0.0, 10.0, 0.2, "%.1f cm"],
	"scale": ["Scale", 0.5, 5.0, 0.1, "%.1f×"],
	"rotation": ["Rotation", -180.0, 180.0, 5.0, "%.0f°"],
	"point_lift": ["Point lift", -3.0, 14.0, 0.2, "%.1f m"],
	"point_bank": ["Point bank", -65.0, 65.0, 1.0, "%.0f°"],
	"run_in": ["Run-in speed", 0.0, 90.0, 1.0, "%.0f km/h"],
	"gate_width": ["Gate width", 6.0, 40.0, 1.0, "%.0f m"],
}
const PICKS := {
	"surface": ["Surface", ["packed sand", "packed dirt", "loose dirt", "grass", "keep"]],
	"kicker": ["Material", ["dirt", "wood"]],
	"wood_style": ["Style", ["deck", "ladder", "wall ride"]],
	"prop_type": ["Object", ["boulder", "pine", "log", "marker"]],
	"gate": ["Gate", ["start", "checkpoint", "finish"]],
}
const CHECKS := {
	"supports": "Supports", "blend_ends": "Blend ends",
	"show_profile": "Profile", "show_grade": "Grade colours", "contours": "Contours", "lip_drag": "Draw by dragging", "fence": "Wall + fence",
}
const EDGES := [0.9, 0.55, 0.2]
const EDGE_NAMES := ["soft", "medium", "hard"]
const ROW_ORDER := ["lip_drag", "radius", "strength", "mode", "edge", "surface", "kicker", "width", "depth",
	"smoothing", "max_grade", "berm", "roller_h", "roller_gap", "wall", "fence", "rise", "lip_angle", "top", "cut", "lift", "bank",
	"gap", "wood_style", "supports", "blend_ends", "prop_type", "scale", "rotation",
	"point_lift", "point_bank", "run_in", "gate", "gate_width", "show_profile", "show_grade", "contours"]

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
		var bottom := size.y - 4.0
		var previous := Vector2(0.0, bottom - (graph[0].y - low) / spread * (bottom - 8.0))
		var grades: PackedFloat32Array = analysis["grades"]
		for i in range(1, graph.size()):
			var p := graph[i]
			var next := Vector2(size.x * p.x / run, bottom - (p.y - low) / spread * (bottom - 8.0))
			var color := Lines.grade_color(grades[i])
			draw_colored_polygon(PackedVector2Array([previous, next, Vector2(next.x, bottom),
				Vector2(previous.x, bottom)]), Color(color, 0.22))
			draw_line(previous, next, color, 2.0, true)
			previous = next

var editor
var _item := 0
var _item_buttons: Array[Button] = []
var _rows := {}
var _values := {}
var _camera_label: Label
var _ground: Label
var _draft_note: Label
var _commit: Button
var _remove: Button
var _next: Button
var _clear: Button
var _undo: Button
var _redo: Button
var _last: Button
var _trace: Button
var _trace_clear: Button
var _spawn: Button
var _flags_box: VBoxContainer         # Start flags tool: every flag with Ride / Delete
var _flags_sig := ""
var _camera: Button
var _banner: PanelContainer
var _banner_key: Label
var _hint: Label
var _hint_text := ""
var _hint_t := 0.0
var _prompts: HBoxContainer
var _prompt_sig := ""
var _profile_panel: PanelContainer
var _summary: Label
var _graph: Profile
var _flight_root: Control
var _flights: Array = []
var _controller := false
var _focus_mode := false


func _ready() -> void:
	layer = 6
	# Mouse clicks must never leave a panel button holding keyboard focus: Space (fly up),
	# Enter (build) would press it again (Reset..., Back to ride, a value). Controller
	# navigation (Y / Start) keeps focus on purpose.
	# Drop it only once the mouse button is up: a button takes focus on mouse-DOWN, and losing
	# focus while it is held cancels the press, so releasing it straight away ate every click.
	get_viewport().gui_focus_changed.connect(func(c: Control) -> void:
		if not _focus_mode and c is BaseButton and _owns(c):
			_release_after_click(c))
	_flight_root = Control.new()
	_flight_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flight_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_flight_root)
	_build_tool_panel()
	_build_banner()
	_build_prompts()
	_build_profile()
	sync()


# ------------------------------------------------------------------ layout

func _build_tool_panel() -> void:
	var panel := _panel()
	panel.position = Vector2(16, 14)
	var scroller := ScrollContainer.new()
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus = true
	scroller.custom_minimum_size.x = 276
	panel.add_child(scroller)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 1)
	scroller.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 7)
	var bar := ColorRect.new()
	bar.color = ORANGE
	bar.custom_minimum_size = Vector2(3, 22)
	head.add_child(bar)
	head.add_child(_label("MAP EDITOR", 21, TEXT))
	col.add_child(head)
	_camera_label = _label("camera: fly", 11, DIM)
	var cam_row := MarginContainer.new()
	cam_row.add_theme_constant_override("margin_left", 11)
	cam_row.add_theme_constant_override("margin_bottom", 6)
	cam_row.add_child(_camera_label)
	col.add_child(cam_row)

	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.08)
	hover.set_corner_radius_all(3)
	hover.content_margin_left = 8
	for i in ITEMS.size():
		var index := i
		var b := Button.new()
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 21
		b.add_theme_font_size_override("font_size", 13)
		for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
			b.add_theme_color_override(state, TEXT)
		var key: String = ITEMS[i][0]
		b.text = "%s    %s" % [key if key != "" else "·", ITEMS[i][1]]
		b.pressed.connect(func() -> void: select_item(index))
		b.add_theme_stylebox_override("focus", hover)
		b.add_theme_stylebox_override("hover", hover)
		col.add_child(b)
		_item_buttons.append(b)

	var gap := Control.new()
	gap.custom_minimum_size.y = 8
	col.add_child(gap)
	for key: String in ROW_ORDER:
		_add_row(col, key)

	_ground = _label("", 11, DIM)
	var ground_box := MarginContainer.new()
	ground_box.add_theme_constant_override("margin_top", 6)
	ground_box.add_child(_ground)
	col.add_child(ground_box)

	_flags_box = VBoxContainer.new()
	_flags_box.add_theme_constant_override("separation", 2)
	col.add_child(_flags_box)

	_draft_note = _label("", 11, DIM)
	col.add_child(_draft_note)
	var draft := _flow(col)
	_commit = _small(draft, "Build", editor.commit_draft, true)
	_remove = _small(draft, "Remove point", editor.remove_point)
	_next = _small(draft, "Next point", editor.next_point)
	_clear = _small(draft, "Clear draft", editor.clear_draft)

	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 10)
	col.add_child(sep)
	var tools := _flow(col)
	_undo = _small(tools, "Undo", editor.undo_edit)
	_redo = _small(tools, "Redo", editor.redo_edit)
	_small(tools, "Test ride", editor.test_cursor)
	_last = _small(tools, "Test last", editor.test_last)
	_spawn = _small(tools, "Start flags…", editor.test_spawn)
	_trace = _small(tools, "Trace rides: off", editor.toggle_trace)
	_trace_clear = _small(tools, "Clear line", editor.clear_trace)
	_camera = _small(tools, "Camera", editor.switch_camera)
	_small(tools, "Save", editor.save_now)
	_small(tools, "Reset…", _confirm_reset)
	_small(tools, "Back to ride", editor.exit, true)

	# the panel hugs its content but scrolls instead of running under the prompt bar
	var fit := func() -> void:
		var room := get_viewport().get_visible_rect().size.y - 14.0 - 70.0
		scroller.custom_minimum_size.y = minf(col.get_combined_minimum_size().y, room)
		panel.reset_size()
	col.minimum_size_changed.connect(fit)
	get_viewport().size_changed.connect(fit)
	fit.call_deferred()


func _add_row(parent: Control, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var caption := _label(_caption(key), 12, TEXT)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(caption)
	var value := Button.new()
	value.flat = true
	value.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.custom_minimum_size = Vector2(110, 19)
	value.add_theme_font_size_override("font_size", 12)
	value.add_theme_color_override("font_color", TEXT)
	value.set_meta("field", key)
	value.pressed.connect(func() -> void:
		_step(key, 1)
		# a mouse click must not leave keyboard focus here: Space (fly up) / Enter (build)
		# would press this button again and quietly change the value
		if not _focus_mode:
			value.release_focus())
	var focus_box := StyleBoxFlat.new()
	focus_box.bg_color = Color(ORANGE, 0.28)
	focus_box.set_corner_radius_all(3)
	value.add_theme_stylebox_override("focus", focus_box)
	row.add_child(value)
	for d: int in [-1, 1]:
		var b := Button.new()
		b.text = "−" if d < 0 else "+"
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(19, 17)
		b.add_theme_font_size_override("font_size", 11)
		b.add_theme_stylebox_override("normal", _chip_box())
		b.pressed.connect(func() -> void: _step(key, d))
		row.add_child(b)
	parent.add_child(row)
	_rows[key] = row
	_values[key] = value


func _build_banner() -> void:
	_banner = _panel()
	_banner.anchor_left = 0.5
	_banner.anchor_right = 0.5
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 10
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	_banner.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_label("EDITING FROM THE REWIND", 13, ORANGE))
	var chip := _chip("B")
	_banner_key = chip.get_child(0)
	row.add_child(chip)
	row.add_child(_label("back to the moment", 13, TEXT))
	col.add_child(row)
	col.add_child(_label("orange: in the air · grey: how it went", 10, DIM))
	_hint = _shadowed(_label("", 14, TEXT))
	_hint.anchor_left = 0.5
	_hint.anchor_right = 0.5
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.offset_top = 64
	add_child(_hint)


func _build_prompts() -> void:
	_prompts = HBoxContainer.new()
	_prompts.add_theme_constant_override("separation", 6)
	_prompts.anchor_left = 1.0
	_prompts.anchor_right = 1.0
	_prompts.anchor_top = 1.0
	_prompts.anchor_bottom = 1.0
	_prompts.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_prompts.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompts.offset_right = -18
	_prompts.offset_bottom = -12
	add_child(_prompts)


func _build_profile() -> void:
	_profile_panel = _panel()
	_profile_panel.anchor_left = 0.5
	_profile_panel.anchor_right = 0.5
	_profile_panel.anchor_top = 1.0
	_profile_panel.anchor_bottom = 1.0
	_profile_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_profile_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_profile_panel.offset_bottom = -46
	_profile_panel.custom_minimum_size = Vector2(440, 0)
	var col := VBoxContainer.new()
	_profile_panel.add_child(col)
	_summary = _label("", 12, TEXT)
	_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_summary)
	_graph = Profile.new()
	_graph.custom_minimum_size.y = 46
	col.add_child(_graph)


# ------------------------------------------------------------------ editor API

## Called by BuildMode for tool hotkeys; true if the key picked a tool.
func hotkey(code: Key) -> bool:
	if not ITEM_KEYS.has(code):
		return false
	select_item(ITEM_KEYS[code])
	return true


func select_item(index: int) -> void:
	_item = index
	var caption: String = ITEMS[index][1]
	if caption == "Trail paint":
		editor.set_field("surface", 1)
	elif caption.begins_with("Race "):
		editor.set_field("gate", ["Race start", "Race checkpoint", "Race finish"].find(caption))
	elif caption == "Shape (lips)":
		editor.set_field("kicker", 0)
	# jumps, landings and berms come out as pale packed sand like a dirt-jump park (day2video3)
	if caption in ["Shape (lips)", "Kicker (dirt or wood)", "Gap jump", "Berm"]:
		editor.set_field("surface", 0)
	if caption == "Berm":
		editor.set_field("bowl", false)
	elif caption == "Bank wall":
		# tall hardpack bank like one side of a bowl (day2video4)
		editor.set_field("bowl", true)
		editor.set_field("wall", 3.5)
		editor.set_field("surface", 1)
	var want: int = ITEMS[index][2]
	if _canonical(editor.tool) != want:
		editor.select_tool(want)
	sync()


func sync() -> void:
	if editor == null or _item_buttons.is_empty():
		return
	var tool: int = editor.tool
	if ITEMS[_item][2] != _canonical(tool):
		for i in ITEMS.size():
			if ITEMS[i][2] == _canonical(tool):
				_item = i
				break
	for i in _item_buttons.size():
		var on := i == _item
		var box := StyleBoxFlat.new()
		box.bg_color = SELECTED_BG if on else Color(0, 0, 0, 0)
		box.border_color = ORANGE
		box.border_width_left = 3 if on else 0
		box.set_corner_radius_all(3)
		box.content_margin_left = 8
		_item_buttons[i].add_theme_stylebox_override("normal", box)
		_item_buttons[i].add_theme_stylebox_override("pressed", box)
	_camera_label.text = "camera: " + editor.camera_name()
	var shown: Array = editor.visible_fields().duplicate()
	if _canonical(tool) == T.FLATTEN:
		shown.insert(2, "mode")
	if ITEMS[_item][1] == "Shape (lips)":
		shown.erase("kicker")
	var drafting: bool = editor.is_drafting()
	if drafting:
		shown.append_array(["run_in", "show_profile", "show_grade"])
	elif tool == T.SPAWN:
		shown.append("run_in")          # a test start is placed with (and keeps) this speed
	if editor.points.is_empty():
		shown.erase("point_lift")
		shown.erase("point_bank")
	for key: String in _rows:
		_rows[key].visible = key in shown
		if key in shown:
			_values[key].text = _value_text(key)
	(_rows["strength"].get_child(0) as Label).text = "Speed" if tool in [T.RAISE, T.LOWER] else "Strength"
	_commit.visible = drafting
	_commit.disabled = not editor.can_build()
	_remove.visible = drafting and not editor.points.is_empty()
	_next.visible = _remove.visible
	_clear.visible = _remove.visible
	_draft_note.visible = _remove.visible
	_draft_note.text = "%d points · point %s" % [editor.points.size(),
		str(editor.selected_point + 1) if editor.selected_point >= 0 else "–"]
	_undo.disabled = not editor.can_undo()
	_redo.disabled = not editor.can_redo()
	_last.disabled = editor.last_start.is_empty()
	_trace.text = "Trace rides: %s" % ("on" if editor.trace_on else "off")
	_trace_clear.disabled = not editor.tracer.has_kept()
	_camera.text = "Camera: " + editor.camera_name()
	_sync_flags(tool == T.SPAWN)
	_prompt_sig = ""
	_update_prompts()


## The Start flags tool lists every flag: name, run-in speed, Ride and Delete.
func _sync_flags(show: bool) -> void:
	_flags_box.visible = show
	if not show:
		return
	var spawns: Array = editor.terrain.editor_data.get("spawns", [])
	var sig := str(spawns.map(func(s: Dictionary) -> String: return "%s|%s" % [s.get("name", ""), s.get("speed", 0)]))
	if sig == _flags_sig and _flags_box.get_child_count() > 0:
		return
	_flags_sig = sig
	for c in _flags_box.get_children():
		_flags_box.remove_child(c)
		c.queue_free()
	var head := _label("START FLAGS  %d / 24" % spawns.size(), 11, DIM)
	_flags_box.add_child(head)
	if spawns.is_empty():
		var none := _label("None yet: click the ground to place one.", 11, DIM)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD
		_flags_box.add_child(none)
		return
	for i in spawns.size():
		var index := i
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var s: Dictionary = spawns[i]
		var name_l := _label("%s  ·  %.0f km/h" % [BuildMode.start_name(spawns, i), float(s.get("speed", 0.0))], 12, TEXT)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		row.add_child(name_l)
		_small(row, "Ride", func() -> void: editor.ride_start(index))
		var del := _small(row, "Delete", func() -> void: editor.delete_start(index))
		del.add_theme_color_override("font_color", Color("#ff8a80"))
		del.add_theme_color_override("font_hover_color", Color("#ffb3ab"))
		_flags_box.add_child(row)


func update_readout(hit: Variant, message: String, controller: bool, rewind: bool) -> void:
	_ground.text = "Aim at the ground"
	if hit != null:
		var point: Vector3 = hit
		var angle: float = editor.slope_angle(point)
		_ground.text = "Ground %.1f m · slope %.0f° (%.0f%%)" % [point.y, angle,
			tan(deg_to_rad(minf(angle, 89.0))) * 100.0]
	_controller = controller
	_banner.visible = rewind
	_banner_key.text = "Back" if controller else "B"
	if message != _hint_text:
		_hint_text = message
		_hint_t = 5.0
	_update_prompts()


func update_profile(analysis: Dictionary) -> void:
	_flights = analysis.get("flights", [])
	_profile_panel.visible = analysis.has("length") and editor.field_value("show_profile") \
		and editor.is_drafting()
	if not _profile_panel.visible:
		return
	_summary.text = "%.0f m route · %+.1f m drop · %.0f km/h peak" % [analysis.length, analysis.drop, analysis.speed]
	if analysis.air > 0.0:
		_summary.text += " · %.2f s longest air at %.0f km/h" % [analysis.air, analysis.takeoff]
	if not String(analysis.outcome).is_empty():
		_summary.text += " · " + analysis.outcome
	_graph.analysis = analysis
	_graph.queue_redraw()


func _release_after_click(c: Control) -> void:
	while is_instance_valid(c) and c.has_focus() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	await get_tree().process_frame          # let the button handle the release first
	if is_instance_valid(c) and c.has_focus() and not _focus_mode:
		c.release_focus()


func toggle_focus() -> bool:
	_focus_mode = not _focus_mode
	if _focus_mode:
		_item_buttons[_item].grab_focus()
	else:
		leave_focus()
	return _focus_mode


func adjust_focused(direction: int) -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if focused and focused.has_meta("field"):
		_step(focused.get_meta("field"), direction)
		return true
	return false


func leave_focus() -> void:
	_focus_mode = false
	var focused := get_viewport().gui_get_focus_owner()
	if focused:
		focused.release_focus()


# ------------------------------------------------------------------ per frame

func _process(delta: float) -> void:
	if editor == null or not visible:
		return
	_hint_t -= delta
	_hint.visible = _hint_t > 0.0 and _hint_text != ""
	_hint.text = _hint_text
	_hint.modulate.a = clampf(_hint_t, 0.0, 1.0)
	_place_flight_labels()


func _place_flight_labels() -> void:
	var cam: Camera3D = editor.cam
	var used := 0
	for flight: Dictionary in _flights:
		var arc: PackedVector3Array = flight.get("arc", PackedVector3Array())
		if arc.size() < 2 or cam == null:
			continue
		var top := arc[0]
		for p in arc:
			if p.y > top.y:
				top = p
		top += Vector3.UP * 0.9
		if cam.is_position_behind(top):
			continue
		var text := "%.1f s air" % float(flight["time"])
		if flight.get("landed", false):
			var to_flat: float = flight.get("to_flat", 0.0)
			text += (" · %.1f m to flat" % to_flat) if to_flat > 0.05 else " · lands on flat"
		var box := _flight_label(used)
		used += 1
		var main: Label = box.get_child(0).get_child(0)
		var crash: Label = box.get_child(0).get_child(1)
		main.text = text
		crash.text = flight.get("crash", "")
		crash.visible = crash.text != ""
		box.reset_size()
		box.position = cam.unproject_position(top) - Vector2(box.size.x * 0.5, box.size.y)
		box.visible = true
	for i in range(used, _flight_root.get_child_count()):
		_flight_root.get_child(i).visible = false


func _flight_label(i: int) -> PanelContainer:
	if i < _flight_root.get_child_count():
		return _flight_root.get_child(i)
	var box := PanelContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.05, 0.06, 0.07, 0.8)
	pill.set_corner_radius_all(4)
	pill.content_margin_left = 6
	pill.content_margin_right = 6
	pill.content_margin_top = 1
	pill.content_margin_bottom = 2
	box.add_theme_stylebox_override("panel", pill)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(col)
	for c: Color in [ORANGE, RED]:
		var l := _label("", 12, c)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	_flight_root.add_child(box)
	return box


func _update_prompts() -> void:
	if editor == null or _prompts == null:
		return
	var raise: bool = editor.tool in [T.RAISE, T.LOWER]
	var list: Array
	if _controller:
		list = [["RT", "Raise" if raise else "Use"], ["LT", "Lower" if raise else "Opposite"],
			["LB RB", "Tool"], ["Y", "Option"], ["B", "Undo"], ["X", "Test"], ["Back", "Ride"]]
	else:
		list = [["LMB", "Raise" if raise else "Use"], ["Shift", "Lower" if raise else "Opposite"],
			["1-0", "Tool"], ["Ctrl Z", "Undo"], ["Tab", "Camera"], ["F5", "Test"], ["B", "Ride"]]
		if editor.is_drafting():
			list.insert(2, ["Enter", "Build"])
		elif editor.tool < T.PATH:
			list.insert(2, ["Alt", "Pick height" if editor.tool in [T.FLATTEN, T.TRAIL] else "Fine"])
	var sig := str(list)
	if sig == _prompt_sig:
		return
	_prompt_sig = sig
	for c in _prompts.get_children():
		c.queue_free()
	for entry: Array in list:
		_prompts.add_child(_chip(entry[0]))
		_prompts.add_child(_shadowed(_label(entry[1], 12, TEXT)))
		var pad := Control.new()
		pad.custom_minimum_size.x = 6
		_prompts.add_child(pad)


# ------------------------------------------------------------------ fields

func _canonical(tool: int) -> int:
	return ALIASES.get(tool, tool)


func _caption(key: String) -> String:
	if key == "mode":
		return "Mode"
	if key == "edge":
		return "Edge"
	if NUMBERS.has(key):
		return NUMBERS[key][0]
	if PICKS.has(key):
		return PICKS[key][0]
	return CHECKS.get(key, key)


func _value_text(key: String) -> String:
	if key == "mode":
		return "slope (keeps grade)" if editor.tool == T.TRAIL else "level"
	var v: Variant = editor.field_value(key)
	if key == "edge":
		return EDGE_NAMES[_edge_index(v)]
	if key == "strength":
		if editor.tool in [T.RAISE, T.LOWER]:
			return "%.1f m/s" % v
		return "%.0f%%" % (float(v) / 20.0 * 100.0)
	if NUMBERS.has(key):
		if key == "roller_h" and float(v) <= 0.0:
			return "off"
		if key == "max_grade" and float(v) <= 0.0:
			return "off"
		return NUMBERS[key][4] % v
	if PICKS.has(key):
		var names: Array = PICKS[key][1]
		return names[clampi(int(v), 0, names.size() - 1)]
	return "on" if v else "off"


func _edge_index(v: float) -> int:
	var best := 0
	for i in EDGES.size():
		if absf(EDGES[i] - v) < absf(EDGES[best] - v):
			best = i
	return best


func _step(key: String, direction: int) -> void:
	if key == "mode":
		editor.select_tool(T.FLATTEN if editor.tool == T.TRAIL else T.TRAIL)
		return
	var v: Variant = editor.field_value(key)
	if key == "edge":
		editor.set_field(key, EDGES[clampi(_edge_index(v) - direction, 0, EDGES.size() - 1)])
	elif NUMBERS.has(key):
		var spec: Array = NUMBERS[key]
		editor.set_field(key, clampf(snappedf(float(v) + direction * spec[3], spec[3]), spec[1], spec[2]))
	elif PICKS.has(key):
		editor.set_field(key, posmod(int(v) + direction, PICKS[key][1].size()))
	else:
		editor.set_field(key, not v)
	sync()


# ------------------------------------------------------------------ widgets

func _panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 9
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	return panel


func _label(caption: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	return label


func _shadowed(label: Label) -> Label:
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	return label


func _flow(parent: Control) -> HFlowContainer:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 4)
	flow.add_theme_constant_override("v_separation", 4)
	parent.add_child(flow)
	return flow


func _chip_box() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = CHIP_BG
	box.border_color = Color(1, 1, 1, 0.28)
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.content_margin_left = 5
	box.content_margin_right = 5
	box.content_margin_top = 1
	box.content_margin_bottom = 1
	return box


func _chip(caption: String) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel", _chip_box())
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_child(_label(caption, 11, TEXT))
	return chip


func _owns(c: Node) -> bool:
	var n := c
	while n:
		if n == self:
			return true
		n = n.get_parent()
	return false


func _small(parent: Control, caption: String, action: Callable, accent := false) -> Button:
	var b := Button.new()
	b.text = caption
	b.add_theme_font_size_override("font_size", 11)
	b.custom_minimum_size.y = 22
	var box := _chip_box()
	if accent:
		box.bg_color = SELECTED_BG
		box.border_color = ORANGE
	b.add_theme_stylebox_override("normal", box)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _confirm_reset() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset terrain?"
	dialog.dialog_text = "Restore the generated map and remove custom terrain, routes, and objects."
	dialog.confirmed.connect(editor.reset_map)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
