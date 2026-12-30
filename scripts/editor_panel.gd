extends CanvasLayer
## Map editor UI (Loam style): a toolbar across the top (WORKSHOP, category tabs, undo / redo /
## camera / save, and the group's tools as cream pills), the selected tool's settings in a card on
## the right with test ride / back to ride under it, key prompts bottom-left, a rewind banner; and
## flight labels ("0.6 s air · 0.2 m to flat", red "crash: ...") pinned to the predicted
## line in the world. Input and editing state live in BuildMode (`editor`).

const Lines := preload("res://scripts/editor_lines.gd")
static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
static var ACCENT_TEXT: Color:
	get:
		return UiStyle.ACCENT_TEXT
const RED := Color("#ff4b3e")
const SELECTED_BG := Color(0.42, 0.22, 0.11, 0.95)
const PANEL_BG := Color(0.07, 0.055, 0.042, 0.9)
const TEXT := Color("#efe7da")
const DIM := Color("#a39a8c")
const CHIP_BG := Color(0.24, 0.19, 0.15, 0.92)
const T := Terrain.Tool
const SIDE_W := 318.0

## [hotkey, caption, tool]. Several entries can share a tool (they preset its fields).
const ITEMS := [
	["1", "Raise / lower", T.RAISE],
	["2", "Smooth", T.SMOOTH],
	["3", "Flatten", T.FLATTEN],
	["4", "Trail", T.PATH],
	["5", "Shape lips", T.LIP],
	["6", "Kicker", T.LIP],
	["7", "Roughen", T.ROUGHEN],
	["8", "Paint", T.PAINT],
	["9", "Trail paint", T.PAINT],
	["0", "Clear", T.CLEAR],
	["R", "Restore", T.RESTORE],
	["I", "Place objects", T.OBJECT],
	["N", "North Shore", T.WOOD],
	["", "Gap jump", T.JUMP],
	["", "Berm", T.BERM],
	["", "Bank wall", T.BERM],
	["", "Erase paint", T.ERASE],
	["", "Start flags", T.SPAWN],
	["", "Race start", T.GATE],
	["", "Checkpoint", T.GATE],
	["", "Race finish", T.GATE],
	["", "Blocks", T.BLOCKS],
	["", "Spine", T.FREERIDE],
	["", "Chute", T.FREERIDE],
	["", "Drop", T.FREERIDE],
	["", "Hip", T.FREERIDE],
	["", "Bench", T.FREERIDE],
	["", "Delete objects", T.DELETE],
	["", "Jump line", T.LINE],
	["", "Plants", T.PLANTS],
	["V", "Select", T.SELECT],
	["", "Naturalize", T.NATURE],
	["", "Rock garden", T.ROCKS],
	["", "Roots", T.ROCKS],
	["", "Tabletop", T.JUMP],
	["", "Step-up", T.JUMP],
	["", "Step-down", T.JUMP],
	["", "Road gap", T.JUMP],
	["", "Skinny", T.WOOD],
	["", "Drop deck", T.WOOD],
	["", "Teeter-totter", T.WOOD],
	["", "Wallride", T.WOOD],
	["", "Ladder bridge", T.WOOD],
]
## Freeride item captions -> FreerideShapes.Shape (ITEMS share the FREERIDE tool).
const FREERIDE_ITEMS := {"Spine": 0, "Chute": 1, "Drop": 2, "Bench": 3, "Hip": 4}
## The tool list in groups (ITEMS indices): what each tool is for reads at a glance.
const GROUPS := [
	["GROUND", [0, 1, 2, 6, 9, 10, 31]],
	["TRAILS & JUMPS", [3, 28, 4, 5, 21, 13, 34, 35, 36, 37, 14, 15, 32, 33]],
	["FREERIDE", [22, 23, 24, 25, 26, 12, 38, 39, 40, 41, 42]],
	["PAINT", [7, 8, 16]],
	["OBJECTS & RIDING", [11, 29, 27, 17, 18, 19, 20]],
]
const SELECT_ITEM := 30                 # Select: beside the search box, whichever group is open
const ITEM_KEYS := {KEY_1: 0, KEY_2: 1, KEY_3: 2, KEY_4: 3, KEY_5: 4, KEY_6: 5, KEY_7: 6,
	KEY_8: 7, KEY_9: 8, KEY_0: 9, KEY_R: 10, KEY_I: 11, KEY_N: 12, KEY_V: 30}
## Gap jump items -> its shape (BuildMode "gap_shape"); North Shore items -> its style.
const GAP_ITEMS := {"Gap jump": 0, "Tabletop": 1, "Step-up": 2, "Step-down": 3, "Road gap": 4}
const WOOD_ITEMS := {"North Shore": 0, "Ladder bridge": 1, "Wallride": 2, "Skinny": 3, "Drop deck": 4, "Teeter-totter": 5}
## Tools that are one list entry with a mode row (Raise / lower; Flatten: level / slope).
const ALIASES := {T.LOWER: T.RAISE, T.TRAIL: T.FLATTEN}

## key -> [caption, min, max, step, format]
const NUMBERS := {
	"radius": ["Size", 0.4, 40.0, 0.1, "%.1f m"],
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
	"pt_x": ["Point X", -256.0, 256.0, 0.5, "%.1f m"],
	"pt_z": ["Point Z", -256.0, 256.0, 0.5, "%.1f m"],
	"pt_h": ["Point height", -4.0, 20.0, 0.1, "%.1f m above ground"],
	"point_bank": ["Point bank", -65.0, 65.0, 1.0, "%.0f°"],
	"run_in": ["Run-in speed", 0.0, 90.0, 1.0, "%.0f km/h"],
	"run_len": ["Run-in length", 0.0, 60.0, 1.0, "%.0f m"],
	"gate_width": ["Gate width", 6.0, 40.0, 1.0, "%.0f m"],
	"block_h": ["Block height", 0.05, 1.0, 0.05, "%.2f m"],
	"block_smooth": ["Extra rounding", 0.0, 4.0, 0.5, "%.1f m"],
	"fr_h": ["Height", 0.5, 20.0, 0.25, "%.2f m"],
	"fr_top": ["Top width", 0.5, 6.0, 0.25, "%.2f m"],
	"fr_side": ["Side steepness", 25.0, 80.0, 1.0, "%.0f°"],
	"fr_depth": ["Depth", 0.5, 10.0, 0.25, "%.2f m"],
	"side": ["Side steepness", 25.0, 65.0, 1.0, "%.0f°"],
	"roll": ["Roll (tilt)", -30.0, 30.0, 1.0, "%+.0f°"],
	"line_jumps": ["Jumps", 1.0, 10.0, 1.0, "%.0f"],
	"line_gap": ["Gap", 2.0, 16.0, 0.5, "%.1f m"],
	"hip_angle": ["Turn", -90.0, 90.0, 5.0, "%.0f°"],
	"hip_gap": ["Gap", 2.0, 20.0, 0.5, "%.1f m"],
	"tr_width": ["Width", 1.0, 14.0, 0.25, "%.2f m"],
	"tr_berm": ["Berms", 0.0, 4.0, 0.1, "%.1f m"],
	"tr_roller_h": ["Rollers", 0.0, 2.5, 0.1, "%.1f m"],
	"tr_roller_gap": ["Roller spacing", 3.0, 16.0, 0.5, "%.1f m"],
	"rock_size": ["Rock size", 0.3, 3.0, 0.1, "%.1f×"],
	"rock_density": ["How many", 0.25, 3.0, 0.25, "%.2f×"],
	"fit_speed": ["Fit at lip speed", 0.0, 90.0, 1.0, "%.0f km/h"],
}
const PICKS := {
	"surface": ["Surface", ["packed sand", "packed dirt", "loose dirt", "grass", "keep"]],
	"kicker": ["Material", ["dirt", "wood"]],
	"wood_style": ["Style", ["deck", "ladder bridge", "wall ride", "skinny", "drop deck", "teeter-totter"]],
	"tr_surface": ["Surface", ["packed sand", "packed dirt", "loose dirt", "grass", "keep"]],
	"tr_diff": ["Difficulty", ["green", "blue", "black", "double black"]],
	"rock_kind": ["Kind", ["rock garden", "roots"]],
	"gap_shape": ["Shape", ["gap", "tabletop", "step-up", "step-down", "road gap"]],
	"prop_type": ["Object", ["boulder", "pine", "log", "marker", "picnic table", "rope line", "white post", "fallen trunk", "limestone rocks", "tall pine", "juniper", "granite rollover", "granite drop"]],
	"plant": ["Grow", ["mixed", "bushes", "little pines", "grass", "none"]],
	"gate": ["Gate", ["start", "checkpoint", "finish"]],
	"block_brush": ["Brush", ["1×1", "2×2", "3×3"]],
	"block_mode": ["Mode", ["stack", "level"]],
}
const CHECKS := {
	"supports": "Supports", "blend_ends": "Blend ends",
	"show_profile": "Profile", "show_grade": "Grade colours", "contours": "Contours", "lip_drag": "Draw by dragging", "fence": "Wall + fence", "drop_landing": "Landing ramp",
	"polish": "Polish", "dress": "Ropes + props",
	"tr_polish": "Polish", "tr_timed": "Timed (start + finish)", "nat_rocks": "Rocks", "nat_roots": "Roots",
}
const EDGES := [0.9, 0.55, 0.2]
const EDGE_NAMES := ["soft", "medium", "hard"]
const ROW_ORDER := ["run_in", "pt_x", "pt_z", "pt_h", "tr_diff", "tr_width", "tr_berm", "tr_roller_h", "tr_roller_gap", "tr_surface", "tr_polish", "tr_timed",
	"rock_kind", "gap_shape", "lip_drag", "plant", "line_jumps", "block_mode", "block_brush", "block_h", "block_smooth", "radius", "strength", "mode", "edge", "surface", "kicker", "width", "depth",
	"smoothing", "max_grade", "berm", "roller_h", "roller_gap", "polish", "dress", "wall", "fence", "fr_h", "fr_depth", "fr_top", "fr_side", "drop_landing", "rise", "lip_angle", "roll", "line_gap", "side", "hip_angle", "hip_gap", "top", "cut", "lift", "bank",
	"gap", "wood_style", "supports", "blend_ends", "prop_type", "scale", "rotation",
	"point_lift", "point_bank", "run_len", "fit_speed", "gate", "gate_width", "nat_rocks", "nat_roots", "rock_size", "rock_density",
	"show_profile", "show_grade", "contours"]

class Profile extends Control:
	signal picked(at: Vector3)
	signal readout(text: String)
	var analysis: Dictionary = {}
	var cursor := -1.0

	func _ready() -> void:
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_exited.connect(func() -> void:
			cursor = -1.0
			readout.emit("")
			queue_redraw())

	func _gui_input(event: InputEvent) -> void:
		var click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed
		if not click and not event is InputEventMouseMotion:
			return
		if analysis.is_empty() or size.x <= 0:
			return
		cursor = clampf(event.position.x / size.x, 0.0, 1.0)
		var at := cursor * float(analysis.length)
		var graph: PackedVector2Array = analysis.graph
		var i := clampi(graph.bsearch(Vector2(at, -INF)), 1, graph.size() - 1)
		var w := (at - graph[i-1].x) / maxf(0.001,graph[i].x - graph[i-1].x)
		var line: PackedVector3Array = analysis.line
		var world := line[i-1].lerp(line[i], w)
		var speeds: PackedVector2Array = analysis.speeds
		var label := "Beyond coast"
		if at <= speeds[-1].x + 0.01:
			var j := clampi(speeds.bsearch(Vector2(at, -INF)), 1, speeds.size() - 1)
			var t := clampf((at - speeds[j-1].x) / maxf(0.001,speeds[j].x - speeds[j-1].x), 0, 1)
			label = "~%.0f km/h" % lerpf(speeds[j-1].y, speeds[j].y, t)
		readout.emit("%.1f m   ·   %+.0f%% grade   ·   %s   ·   Click to focus" % [at, float(analysis.grades[i]) * 100.0, label])
		queue_redraw()
		if click:
			picked.emit(world)
			accept_event()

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
		# A separate speed curve stops at the point where coasting ends.
		var peak := maxf(1.0, analysis.speed)
		var speeds: PackedVector2Array = analysis.speeds
		var curve := PackedVector2Array()
		for sample in speeds:
			var pos := Vector2(clampf(sample.x / run, 0, 1) * size.x, bottom - sample.y / peak * (size.y - 8.0))
			if curve.is_empty() or pos.distance_squared_to(curve[-1]) > 0.5:
				curve.append(pos)
		if curve.size() >= 2:
			draw_polyline(curve, Color("#8bc9ff"), 1.6, true)
		if analysis.has("stop"):
			draw_circle(Vector2(clampf(speeds[-1].x / run, 0, 1) * size.x, bottom), 4, Color("#ff624d"))
		if cursor >= 0:
			draw_line(Vector2(cursor * size.x,0), Vector2(cursor * size.x,size.y), Color.WHITE, 1.0)

var editor
var _item := 0
var _item_buttons: Array[Button] = []
var _rows := {}
var _values := {}
var _bar: PanelContainer              # top toolbar (tabs + tool strip)
var _strip: HFlowContainer
var _tabs: Array[Button] = []
var _group_last := {}
var _side: VBoxContainer               # right column (settings card + actions)
var _tool_title: Label
var _ground: Label
var _help: Label
var _test_head: Label
var _draft_note: Label
var _fit: Button
var _commit: Button
var _build_ride: Button
var _primary: HFlowContainer
var _more: Button
var _expanded := {}
var _settings_tool := -1
var _settings_scroll: ScrollContainer
const DETAIL_FIELDS := ["pt_x", "pt_z", "pt_h", "show_profile", "show_grade", "polish", "side", "roll", "top", "run_len", "supports", "blend_ends", "smoothing", "max_grade", "dress"]
var _remove: Button
var _next: Button
var _clear: Button
var _undo: Button
var _redo: Button
var _history_btn: Button
var _history_panel: PanelContainer
var _history_rows: VBoxContainer
var _history_shown := -1           # history size the list was last built for
var _last: Button
var _trace: Button
var _trace_clear: Button
var _trace_trail: Button
var _spawn: Button
var _flags_box: VBoxContainer         # Start flags tool: every flag with Ride / Delete
var _flags_sig := ""
var _select_box: VBoxContainer         # Select tool: turn / mirror / copy / paste / delete, a trail's name
var _select_sig := ""
var _camera: Button
var _map_button: Button
var _search: LineEdit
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
	# ---- top toolbar: WORKSHOP, category tabs, undo / redo / camera / save; the tools strip below
	_bar = _panel()
	_bar.anchor_right = 1.0
	_bar.offset_left = 16
	_bar.offset_right = -16
	_bar.offset_top = 12
	var bar_col := VBoxContainer.new()
	bar_col.add_theme_constant_override("separation", 8)
	_bar.add_child(bar_col)
	# title and tabs on the left, the buttons on the right; _fit_bar makes them fit the window
	var line := HFlowContainer.new()
	line.add_theme_constant_override("h_separation", 6)
	line.add_theme_constant_override("v_separation", 6)
	bar_col.add_child(line)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(top)
	_bar_left = top
	var title_col := VBoxContainer.new()
	title_col.add_theme_constant_override("separation", -4)
	title_col.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_child(title_col)
	var title := _label("WORKSHOP", 30, TEXT)
	title.add_theme_font_override("font", UiStyle.heavy_font())
	title.add_theme_constant_override("line_spacing", -6)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_col.add_child(title)
	_bar_title = title
	# the open project (MAP ▾ > Projects)
	var project := str(Projects.active(Terrain.saved_style()).get("name", ""))
	var project_label := _label(project.left(25) + "…" if project.length() > 26 else project, 12, DIM)
	project_label.visible = project != ""
	title_col.add_child(project_label)
	var title_gap := Control.new()
	title_gap.custom_minimum_size.x = 14
	top.add_child(title_gap)
	for g in GROUPS.size():
		var tab := _pill_button(top, GROUPS[g][0], 18)
		tab.custom_minimum_size.y = 36
		tab.pressed.connect(_show_group.bind(g))
		_tabs.append(tab)
	top = HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	line.add_child(top)
	_bar_right = top
	_undo = _pill_button(top, "UNDO", 17, editor.undo_edit)
	_redo = _pill_button(top, "REDO", 17, editor.redo_edit)
	_history_btn = _pill_button(top, "HISTORY ▾", 17, _toggle_history)
	_history_btn.tooltip_text = "Every edit you've made, newest first: take back any one of them"
	_camera = _pill_button(top, "CAMERA", 17, editor.switch_camera)
	_pill_button(top, "SAVE", 17, editor.save_now)
	_map_button = _pill_button(top, "MAP ▾", 17, _open_map_menu)
	_map_button.tooltip_text = "This map: projects, snapshots, building together, reset"
	_strip = HFlowContainer.new()
	_strip.add_theme_constant_override("h_separation", 6)
	_strip.add_theme_constant_override("v_separation", 6)
	bar_col.add_child(_strip)
	_search = LineEdit.new()
	_search.placeholder_text = "Find a tool…"
	_search.custom_minimum_size = Vector2(150, 30)
	_search.add_theme_font_size_override("font_size", 15)
	_search.clear_button_enabled = true
	_search.tooltip_text = "Type what you want to build (/ or Ctrl F). Enter picks the first match."
	_search.text_changed.connect(func(_t: String) -> void: sync())
	_search.text_submitted.connect(func(_t: String) -> void:
		var hits := _search_hits()
		_search.text = ""
		_search.release_focus()
		if not hits.is_empty():
			select_item(hits[0])
		else:
			sync())
	_search.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey and e.pressed and (e as InputEventKey).keycode == KEY_ESCAPE:
			_search.text = ""
			_search.release_focus()
			sync()
			_search.accept_event())
	_strip.add_child(_search)
	_item_buttons.resize(ITEMS.size())
	_add_item(_strip, SELECT_ITEM)
	for group: Array in GROUPS:
		for i: int in group[1]:
			_add_item(_strip, i)

	# ---- right column: the selected tool's settings, then test ride / back to ride
	_side = VBoxContainer.new()
	_side.anchor_left = 1.0
	_side.anchor_right = 1.0
	_side.anchor_bottom = 1.0
	_side.offset_left = -16 - SIDE_W
	_side.offset_right = -16
	_side.offset_bottom = -14
	_side.add_theme_constant_override("separation", 10)
	_side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_side)
	var panel := _panel(_side)
	var scroller := ScrollContainer.new()
	_settings_scroll = scroller
	scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroller.follow_focus = true
	panel.add_child(scroller)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 3)
	scroller.add_child(col)
	_tool_title = _label("", 26, TEXT)
	_tool_title.add_theme_font_override("font", UiStyle.heavy_font())
	col.add_child(_tool_title)
	var strata := ColorRect.new()
	strata.color = ACCENT
	strata.custom_minimum_size = Vector2(54, 3)
	strata.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	col.add_child(strata)
	_help = _label("", 12, DIM)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.custom_minimum_size.x = SIDE_W - 30
	var help_box := MarginContainer.new()
	help_box.add_theme_constant_override("margin_top", 6)
	help_box.add_theme_constant_override("margin_bottom", 8)
	help_box.add_child(_help)
	col.add_child(help_box)
	_more = _small(col, "MORE SETTINGS", _toggle_details)
	for key: String in ROW_ORDER:
		_add_row(col, key)
	_ground = _label("", 11, DIM)
	var ground_box := MarginContainer.new()
	ground_box.add_theme_constant_override("margin_top", 6)
	ground_box.add_child(_ground)
	col.add_child(ground_box)
	_flags_box = VBoxContainer.new()
	_flags_box.add_theme_constant_override("separation", 4)
	col.add_child(_flags_box)
	_select_box = VBoxContainer.new()
	_select_box.add_theme_constant_override("separation", 6)
	col.add_child(_select_box)
	var draft := _flow(col)
	_remove = _small(draft, "REMOVE POINT", editor.remove_point)
	_next = _small(draft, "NEXT POINT", editor.next_point)
	_clear = _small(draft, "CLEAR DRAFT", editor.clear_draft)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_side.add_child(spacer)
	var actions := _panel(_side)
	var acol := VBoxContainer.new()
	acol.add_theme_constant_override("separation", 6)
	actions.add_child(acol)
	_draft_note = _label("", 13, ACCENT_TEXT)
	_draft_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	acol.add_child(_draft_note)
	_primary = _flow(acol)
	_fit = _small(_primary, "FIT LANDING", editor.fit_landing, true)
	_fit.tooltip_text = "Place an editable landing for a coast at the selected run-in speed."
	_commit = _small(_primary, "BUILD", editor.commit_draft)
	_commit.tooltip_text = "Build and stay in the Workshop (Enter)."
	_build_ride = _small(_primary, "BUILD & RIDE", editor.build_and_ride, true)
	_build_ride.tooltip_text = "Build and immediately ride from this run-in (Ctrl+Enter)."
	_test_head = _label("TEST RIDE", 13, ACCENT_TEXT)
	_test_head.add_theme_font_override("font", UiStyle.bold_font())
	acol.add_child(_test_head)
	var test_row := _flow(acol)
	_small(test_row, "FROM HERE", editor.test_cursor, true)
	_last = _small(test_row, "LAST START", editor.test_last)
	_spawn = _small(test_row, "START FLAGS…", editor.test_spawn)
	_trace = _small(test_row, "TRACE: OFF", editor.toggle_trace)
	_trace_trail = _small(test_row, "MAKE TRAIL", editor.trace_to_trail, true)
	_trace_trail.tooltip_text = "Replace the trail draft with editable waypoints from the kept ride. Undo restores the previous draft. Terrain stays unchanged until Build."
	_trace_clear = _small(test_row, "CLEAR LINE", editor.clear_trace)
	var map_row := HBoxContainer.new()
	map_row.add_theme_constant_override("separation", 6)
	acol.add_child(map_row)
	var back := _pill_button(map_row, "BACK TO RIDE", 20, editor.exit)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_button(back, ACCENT, Color.WHITE)

	# the settings card hugs its rows but scrolls instead of running into the buttons below
	var fit := func() -> void:
		# A tall settings list can already have stretched the VBox past
		# the viewport. Size from its anchors, never its current height.
		var available := _side.get_viewport_rect().size.y + _side.offset_bottom - _side.offset_top
		var room := available - actions.get_combined_minimum_size().y - 20.0 - 22.0
		scroller.custom_minimum_size.y = maxf(minf(col.get_combined_minimum_size().y, room), 80.0)
	col.minimum_size_changed.connect(fit)
	actions.minimum_size_changed.connect(fit)
	_side.resized.connect(fit)
	_bar.resized.connect(fit, CONNECT_DEFERRED)
	get_viewport().size_changed.connect(fit, CONNECT_DEFERRED)
	# everything else starts under the toolbar (it grows if the tools wrap on a narrow window)
	_bar.resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	# (after the containers have settled: changed in the middle of that, they'd miss it)
	get_viewport().size_changed.connect(_fit_bar, CONNECT_DEFERRED)
	_fit_bar.call_deferred()
	_layout.call_deferred()
	fit.call_deferred()


## The top line at the biggest of these sizes that fits the window (smaller still: the buttons on the
## right go on a line of their own). SAVE and MAP were off the edge of a 1366 wide screen.
const BAR_SIZES := [1.0, 0.92, 0.84]
var _bar_left: HBoxContainer
var _bar_right: HBoxContainer
var _bar_title: Label
var _bar_wide := -1.0


func _fit_bar() -> void:
	var wide := get_viewport().get_visible_rect().size.x
	if wide == _bar_wide:
		return
	_bar_wide = wide
	for k: float in BAR_SIZES:
		_bar_title.add_theme_font_size_override("font_size", roundi(30 * k))
		for b: Button in _tabs + _bar_right.get_children():
			b.add_theme_font_size_override("font_size", roundi((18 if b in _tabs else 17) * k))
			b.set_meta("pad", roundf(12.0 * k * k))
			_paint_button(b, b.get_meta("face"), b.get_meta("ink"))
		# (as wide as its longest name, so the bar doesn't move as you switch)
		var font := _camera.get_theme_font("font")
		var most := 0.0
		for n: String in BuildMode.CAM_NAMES:
			most = maxf(most, font.get_string_size("CAMERA: " + n.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, _camera.get_theme_font_size("font_size")).x)
		_camera.custom_minimum_size.x = ceilf(most) + 2.0 * float(_camera.get_meta("pad"))
		var edges := _bar.get_theme_stylebox("panel").get_minimum_size().x
		if _bar_left.get_combined_minimum_size().x + 6.0 + _bar_right.get_combined_minimum_size().x + edges <= wide - 32.0:
			return


func _layout() -> void:
	var below := _bar.position.y + _bar.size.y + 10.0
	_side.offset_top = below
	if _profile_panel:
		var wide := get_viewport().get_visible_rect().size.x
		var shift := minf(0.0, wide * 0.5 - SIDE_W - 30.0 - _profile_panel.custom_minimum_size.x * 0.5)
		_profile_panel.offset_left = shift
		_profile_panel.offset_right = shift
	if _banner:
		_banner.offset_top = below
	if _hint:
		_hint.offset_top = below + 54.0


## The category tabs: show that group's tools (and pick the one last used there).
## Everyday words for each tool, so a search finds it by what you want to build.
const SEARCH_WORDS := {
	"Raise / lower": "height dig hill mound hole terrain ground sculpt",
	"Smooth": "soften even out blur", "Flatten": "level slope grade pad",
	"Trail": "path singletrack line route track flow roller pump", "Shape lips": "jump takeoff lip ramp",
	"Kicker": "jump ramp takeoff lip", "Roughen": "bumpy rough rocky chatter braking bumps",
	"Paint": "dirt grass colour color surface", "Trail paint": "dirt surface tread",
	"Clear": "remove dirt grass", "Restore": "original reset undo natural",
	"Place objects": "rocks logs trees props stuff", "North Shore": "wood deck ladder bridge skinny boardwalk timber",
	"Gap jump": "jump double tabletop table landing", "Berm": "turn corner bank",
	"Bank wall": "wallride wall bowl bank", "Erase paint": "remove paint",
	"Start flags": "spawn start teleport", "Race start": "race timer start gate",
	"Checkpoint": "race gate", "Race finish": "race end gate", "Blocks": "box ledge rail kerb curb stairs manual pad",
	"Spine": "transfer ridge", "Chute": "gully trough", "Drop": "drop off cliff ledge", "Hip": "hip jump turn",
	"Bench": "bench step shelf", "Delete objects": "remove erase objects", "Jump line": "jumps dirt jumps set line",
	"Plants": "trees bushes grass flowers",
	"Select": "move rotate turn mirror flip copy paste duplicate pick edit delete box area trail name difficulty saved builds prefab",
	"Naturalize": "worn ridden natural rocks roots wear ruts", "Rock garden": "rocks rocky technical garden boulders",
	"Roots": "roots technical rooty", "Tabletop": "jump table top", "Step-up": "jump step up",
	"Step-down": "jump step down drop", "Road gap": "jump gap road", "Skinny": "wood skinny balance beam narrow",
	"Drop deck": "wood drop deck platform", "Teeter-totter": "wood teeter seesaw see saw",
	"Wallride": "wood wall ride", "Ladder bridge": "wood ladder bridge",
}


## Tools whose name or words start with what's typed (every word of it), best first.
func _search_hits() -> Array:
	var q := _search.text.strip_edges().to_lower() if _search else ""
	if q == "":
		return []
	var out := []
	var loose := []
	for i in ITEMS.size():
		var name := String(ITEMS[i][1]).to_lower()
		var words := (name + " " + str(SEARCH_WORDS.get(ITEMS[i][1], ""))).replace("/", " ").split(" ", false)
		var all := true
		for part in q.split(" ", false):
			var found := false
			for w in words:
				if w.begins_with(part):
					found = true
					break
			all = all and found
		if all:
			(out if name.begins_with(q) else loose).append(i)
	return out + loose


func focus_search() -> void:
	if _search:
		_search.grab_focus()


var _shown_group := 0


func _show_group(g: int) -> void:
	_shown_group = g
	var items: Array = GROUPS[g][1]
	select_item(_group_last.get(g, items[0]))


func _group_of(i: int) -> int:
	if i == SELECT_ITEM:
		return _shown_group                 # (Select belongs to every group: the tab stays)
	for g in GROUPS.size():
		if i in GROUPS[g][1]:
			return g
	return 0


func _add_item(parent: Control, i: int) -> void:
	var b := _pill_button(parent, String(ITEMS[i][1]).to_upper(), 16)
	b.custom_minimum_size.y = 30
	var key: String = ITEMS[i][0]
	if key != "":
		# the hotkey, small in the corner like a key cap
		b.tooltip_text = "Hotkey %s" % key
		for st in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
			var box := b.get_theme_stylebox(st) as StyleBoxFlat
			box.content_margin_left = 24
		var k := _label(key, 14, Color(UiStyle.INK, 0.55))
		k.add_theme_font_override("font", UiStyle.bold_font())
		k.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		k.offset_left = 10
		k.offset_bottom = -2
		k.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		k.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(k)
		b.set_meta("key_label", k)
	b.pressed.connect(func() -> void: select_item(i))
	_item_buttons[i] = b


func _add_row(parent: Control, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var caption := _label(_caption(key), 14, TEXT)
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(caption)
	var value := Button.new()
	value.flat = true
	value.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.custom_minimum_size = Vector2(104, 26)
	value.add_theme_font_override("font", UiStyle.bold_font())
	value.add_theme_font_size_override("font_size", 17)
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		value.add_theme_color_override(c, TEXT)
	value.set_meta("field", key)
	value.pressed.connect(func() -> void:
		_step(key, 1)
		# a mouse click must not leave keyboard focus here: Space (fly up) / Enter (build)
		# would press this button again and quietly change the value
		if not _focus_mode:
			value.release_focus())
	var focus_box := StyleBoxFlat.new()
	focus_box.bg_color = Color(ACCENT, 0.35)
	focus_box.set_corner_radius_all(5)
	focus_box.content_margin_right = 6
	value.add_theme_stylebox_override("focus", focus_box)
	value.add_theme_stylebox_override("hover", focus_box)
	row.add_child(value)
	for d: int in [-1, 1]:
		var b := _pill_button(row, "−" if d < 0 else "+", 18)
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(28, 26)
		for st in ["normal", "hover", "focus", "pressed", "hover_pressed"]:
			var box := b.get_theme_stylebox(st) as StyleBoxFlat
			box.content_margin_left = 0
			box.content_margin_right = 0
		b.pressed.connect(func() -> void: _step(key, d))
	parent.add_child(row)
	_rows[key] = row
	_values[key] = value


func _build_banner() -> void:
	_banner = _panel()
	_banner.anchor_left = 0.5
	_banner.anchor_right = 0.5
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 130
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 1)
	_banner.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(_label("EDITING FROM THE REWIND", 13, ACCENT_TEXT))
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
	_hint.offset_top = 184
	add_child(_hint)


func _build_prompts() -> void:
	_prompts = HBoxContainer.new()
	_prompts.add_theme_constant_override("separation", 6)
	_prompts.anchor_top = 1.0
	_prompts.anchor_bottom = 1.0
	_prompts.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_prompts.offset_left = 18
	_prompts.offset_bottom = -14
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
	_graph.custom_minimum_size.y = 54
	col.add_child(_graph)
	var hint := "Blue = estimated coast speed    ·    Click graph to focus"
	var info := _label(hint, 12, Color("#8bc9ff"))
	col.add_child(info)
	_graph.readout.connect(func(text: String) -> void: info.text = text if text != "" else hint)
	_graph.picked.connect(editor.focus_profile)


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
	elif caption.begins_with("Race ") or caption == "Checkpoint":
		editor.set_field("gate", ["Race start", "Checkpoint", "Race finish"].find(caption))
	elif caption == "Shape lips":
		editor.set_field("kicker", 0)
	# jumps, landings and berms come out as pale packed sand like a dirt-jump park (day2video3)
	if caption in ["Shape lips", "Kicker", "Gap jump", "Berm", "Blocks"]:
		editor.set_field("surface", 0)
	if caption == "Jump line" and _canonical(editor.tool) != T.LINE:
		# steep, narrow lips in pale sand (day2video3)
		for f: Array in [["surface", 0], ["width", 2.0], ["rise", 2.2], ["lip_angle", 50.0], ["side", 52.0], ["wall", 1.8]]:
			editor.set_field(f[0], f[1])
	if FREERIDE_ITEMS.has(caption):
		editor.set_field("fr_shape", FREERIDE_ITEMS[caption])
		editor.set_field("surface", 1 if caption in ["Bench", "Hip", "Drop"] else 4)
	if caption == "Berm":
		editor.set_field("bowl", false)
	elif caption == "Bank wall":
		# tall hardpack bank like one side of a bowl (day2video4)
		editor.set_field("bowl", true)
		editor.set_field("wall", 3.5)
		editor.set_field("surface", 1)
	if GAP_ITEMS.has(caption):
		editor.set_field("gap_shape", GAP_ITEMS[caption])
		if caption != "Gap jump":
			editor.set_field("surface", 0)
	if WOOD_ITEMS.has(caption):
		editor.set_field("wood_style", WOOD_ITEMS[caption])
		match caption:
			"Skinny":
				editor.set_field("width", 2.0)        # (the field's floor: a skinny is narrower, see Features)
				editor.set_field("lift", 0.6)
				editor.set_field("bank", 0.0)
			"Drop deck":
				editor.set_field("lift", 1.5)
				editor.set_field("bank", 0.0)
			"Teeter-totter":
				editor.set_field("lift", 0.6)
				editor.set_field("bank", 0.0)
			"Wallride":
				editor.set_field("bank", 70.0)
	if caption in ["Rock garden", "Roots"]:
		editor.set_field("rock_kind", 0 if caption == "Rock garden" else 1)
	var want: int = ITEMS[index][2]
	if _canonical(editor.tool) != want:
		editor.select_tool(want)
	sync()


func _toggle_details() -> void:
	_expanded[editor.tool] = not _expanded.get(editor.tool, false)
	sync()


func sync() -> void:
	if editor == null or _item_buttons.is_empty():
		return
	var tool: int = editor.tool
	if tool != _settings_tool:
		_settings_tool = tool
		_settings_scroll.scroll_vertical = 0
	if tool == T.FREERIDE:
		_item = 22 + [0, 1, 2, 4, 3][editor.fr_shape()]          # Spine, Chute, Drop, Hip, Bench
	elif tool == T.JUMP:
		_item = [13, 34, 35, 36, 37][clampi(int(editor.field_value("gap_shape")), 0, 4)]
	elif tool == T.WOOD:
		_item = [12, 42, 41, 38, 39, 40][clampi(int(editor.field_value("wood_style")), 0, 5)]
	elif tool == T.ROCKS:
		_item = 32 if int(editor.field_value("rock_kind")) == 0 else 33
	elif ITEMS[_item][2] != _canonical(tool):
		for i in ITEMS.size():
			if ITEMS[i][2] == _canonical(tool):
				_item = i
				break
	var group := _group_of(_item)
	_shown_group = group
	if _item != SELECT_ITEM:
		_group_last[group] = _item
	var hits := _search_hits()
	var searching := _search != null and _search.text.strip_edges() != ""
	for i in _item_buttons.size():
		var on := i == _item
		var b := _item_buttons[i]
		b.visible = i in hits if searching else (i in GROUPS[group][1] or i == SELECT_ITEM)
		if not b.has_meta("on") or b.get_meta("on") != on:
			b.set_meta("on", on)
			_paint_button(b, ACCENT if on else UiStyle.CREAM, Color.WHITE if on else UiStyle.INK)
			if b.has_meta("key_label"):
				(b.get_meta("key_label") as Label).add_theme_color_override("font_color",
					Color(1, 1, 1, 0.7) if on else Color(UiStyle.INK, 0.55))
	for g in _tabs.size():
		var on := g == group
		if not _tabs[g].has_meta("on") or _tabs[g].get_meta("on") != on:
			_tabs[g].set_meta("on", on)
			_paint_button(_tabs[g], ACCENT if on else UiStyle.BTN_DARK, Color.WHITE if on else UiStyle.CREAM)
	_tool_title.text = String(ITEMS[_item][1]).to_upper()
	var shown: Array = editor.visible_fields().duplicate()
	if _canonical(tool) == T.FLATTEN:
		shown.insert(2, "mode")
	if ITEMS[_item][1] == "Shape lips":
		shown.erase("kicker")
	var drafting: bool = editor.is_drafting()
	if drafting:
		shown.append_array(["run_in", "show_profile", "show_grade"])
	elif tool == T.SPAWN:
		shown.append("run_in")          # a test start is placed with (and keeps) this speed
	if editor.points.is_empty():
		shown.erase("point_lift")
		shown.erase("point_bank")
	var details: bool = _expanded.get(tool, false)
	_more.visible = drafting
	_more.text = "FEWER SETTINGS" if details else "MORE SETTINGS"
	for key: String in _rows:
		_rows[key].visible = key in shown and (not drafting or details or key not in DETAIL_FIELDS)
		if key in shown:
			_values[key].text = _value_text(key)
	(_rows["strength"].get_child(0) as Label).text = "Speed" if tool in [T.RAISE, T.LOWER] else "Strength"
	_fit.visible = tool == T.JUMP and editor.points.size() >= 2
	_fit.disabled = _fit.visible and editor._flat(editor.points[0] - editor.points[1]).length() < 3.0
	var issue: String = editor.draft_issue() if drafting else ""
	_commit.visible = drafting and issue.is_empty()
	_commit.disabled = not _commit.visible
	_build_ride.visible = _commit.visible
	_remove.visible = drafting and not editor.points.is_empty()
	_next.visible = _remove.visible
	_clear.visible = _remove.visible
	_draft_note.visible = drafting and editor.selected_jump < 0
	_draft_note.text = issue
	if drafting and _draft_note.text.is_empty():
		_draft_note.text = "Ready to build   ·   Point %d of %d" % [editor.selected_point + 1, editor.points.size()] if editor.selected_point >= 0 else "Ready to build"
	_help.text = editor.tool_help()
	_wire_pad_focus.call_deferred()
	_commit.text = "BUILD"
	_clear.text = "CLEAR DRAFT"
	if tool == T.BLOCKS:
		var cols: int = editor.blocks.cols.size()
		_commit.visible = cols > 0
		_commit.disabled = cols == 0
		_commit.text = "SMOOTH INTO GROUND"
		_clear.visible = cols > 0
		_clear.text = "CLEAR BLOCKS"
		_draft_note.visible = cols > 0
		_draft_note.text = "%d column%s of blocks" % [cols, "" if cols == 1 else "s"]
	_primary.visible = _commit.visible or _fit.visible
	_undo.disabled = not editor.can_undo()
	_redo.disabled = not editor.can_redo()
	if _history_panel and _history_panel.visible:
		_fill_history()
	_last.disabled = editor.last_start.is_empty()
	_trace.text = "TRACE: %s" % ("ON" if editor.trace_on else "OFF")
	_trace_clear.visible = editor.tracer.has_kept()
	_trace_trail.visible = _trace_clear.visible
	_camera.text = "CAMERA: " + editor.camera_name().to_upper()
	_sync_flags(tool == T.SPAWN)
	_sync_select(tool == T.SELECT)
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
	var head := _label("START FLAGS  %d / 24" % spawns.size(), 12, DIM)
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
		_small(row, "RIDE", func() -> void: editor.ride_start(index), true)
		var del := _small(row, "DELETE", func() -> void: editor.delete_start(index))
		_paint_button(del, UiStyle.BTN_DARK, Color("#ff9a8f"))
		_flags_box.add_child(row)


## The Select tool's buttons (and the selected trail's name).
func _sync_select(show: bool) -> void:
	_select_box.visible = show
	if not show:
		return
	var s = editor.sel
	var kind := str(s.sel.get("kind", ""))
	var trail: Dictionary = TrailRecords.get_rec(editor.terrain, s.sel.id) if kind == "trail" else {}
	var sig := "%s|%s|%s|%s|%s|%s" % [str(s.sel), s.trail_section, s.pasting, s.clip.is_empty(), trail.get("name", ""), s.trail_handle]
	if sig == _select_sig and _select_box.get_child_count() > 0:
		return
	_select_sig = sig
	for c in _select_box.get_children():
		_select_box.remove_child(c)
		c.queue_free()
	if kind == "trail":
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 6)
		name_row.add_child(_label("Name", 14, TEXT))
		var edit := LineEdit.new()
		edit.text = str(trail.get("name", ""))
		edit.max_length = 32
		edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		edit.add_theme_font_size_override("font_size", 15)
		var id: String = s.sel.id
		var commit := func(t: String) -> void:
			t = t.strip_edges()
			if t != "" and t != str(TrailRecords.get_rec(editor.terrain, id).get("name", "")):
				editor.sel.sel = {"kind": "trail", "id": id}
				editor.set_field("tr_name", t)
		edit.text_submitted.connect(func(t: String) -> void:
			commit.call(t)
			edit.release_focus())
		edit.focus_exited.connect(func() -> void: commit.call(edit.text))
		name_row.add_child(edit)
		_select_box.add_child(name_row)
		var where := _label("Editing: %s" % ("section %d (only this stretch)" % (s.trail_section + 1) if s.trail_section >= 0 else "the whole trail"), 12, ACCENT_TEXT)
		_select_box.add_child(where)
		if s.trail_section >= 0:
			var sec := _flow(_select_box)
			_small(sec, "WHOLE TRAIL", func() -> void:
				editor.sel.trail_section = -1
				sync())
			_small(sec, "CLEAR SECTION CHANGES", func() -> void:
				editor.begin_edit()
				TrailRecords.clear_section(editor.terrain, id, editor.sel.trail_section)
				editor.finish_edit("Trail: cleared a section's changes")
				editor.after_change(false))
	var row := _flow(_select_box)
	if s.pasting:
		_small(row, "TURN ⟲", func() -> void: editor.sel.turn(-1.0))
		_small(row, "TURN ⟳", func() -> void: editor.sel.turn(1.0))
		_small(row, "MIRROR", editor.sel.mirror)
		_small(row, "STOP PASTING", func() -> void:
			editor.sel.pasting = false
			sync(), true)
	elif kind != "":
		_small(row, "TURN ⟲", func() -> void: editor.sel.turn(-1.0))
		_small(row, "TURN ⟳", func() -> void: editor.sel.turn(1.0))
		_small(row, "MIRROR", editor.sel.mirror)
		_small(row, "COPY", func() -> void:
			editor.sel.copy()
			sync())
		_small(row, "DUPLICATE", editor.sel.duplicate_selection)
		var del := _small(row, "DELETE" if not (kind == "trail" and s.trail_handle >= 0) else "DELETE POINT", func() -> void:
			editor.sel.delete_selection()
			sync())
		_paint_button(del, UiStyle.BTN_DARK, Color("#ff9a8f"))
	var lib := _flow(_select_box)
	if not s.clip.is_empty() and not s.pasting:
		_small(lib, "PASTE", func() -> void:
			editor.sel.start_paste()
			sync(), true)
	if kind != "":
		_small(lib, "SAVE AS BUILD…", _save_build_dialog)
	_small(lib, "SAVED BUILDS…", _show_builds)


var _tutorial: WorkshopTutorial


func start_tutorial(from: int) -> void:
	if _tutorial == null or not is_instance_valid(_tutorial):
		_tutorial = WorkshopTutorial.new()
		_tutorial.editor = editor
		add_child(_tutorial)
	_tutorial.start(from)


func _save_build_dialog() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Save this build"
	dialog.ok_button_text = "Save"
	var col := VBoxContainer.new()
	var note := _label("Saved builds can be placed on any map (Select > Saved builds), and shared as a code.", 13, DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 380
	col.add_child(note)
	var edit := LineEdit.new()
	edit.placeholder_text = "Name, e.g. Triple step-down"
	edit.max_length = 40
	col.add_child(edit)
	dialog.add_child(col)
	dialog.register_text_enter(edit)
	dialog.confirmed.connect(func() -> void:
		var ok: bool = editor.sel.save_build(edit.text)
		editor.say("Saved \"%s\". Place it from Saved builds." % edit.text.strip_edges() if ok else "Couldn't save that build."))
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
	edit.grab_focus.call_deferred()


## Select > Saved builds: place one, copy its share code, delete it; or paste a code from a friend.
func _show_builds() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Saved builds"
	dialog.ok_button_text = "Close"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	var note := _label("Select something and press SAVE AS BUILD to keep it here. A share code is text: send it in chat, and your friend pastes it below.", 13, DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 480
	col.add_child(note)
	var list := EditorSelect.builds()
	if list.is_empty():
		col.add_child(_label("No saved builds yet.", 14, TEXT))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(500, mini(list.size(), 7) * 44)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(rows)
	col.add_child(scroll)
	for b: Dictionary in list:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var name_l := _label(str(b.name), 15, TEXT)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		row.add_child(name_l)
		_small(row, "PLACE", func() -> void:
			var cl := EditorSelect.load_build(b.path)
			dialog.hide()
			if cl.is_empty():
				editor.say("That build couldn't be read.")
				return
			if editor.tool != T.SELECT:
				editor.select_tool(T.SELECT)
			editor.sel.start_paste(cl)
			sync(), true)
		_small(row, "COPY CODE", func() -> void:
			var cl := EditorSelect.load_build(b.path)
			if not cl.is_empty():
				DisplayServer.clipboard_set(EditorSelect.CODE_PREFIX + Marshalls.raw_to_base64(EditorSelect._pack(cl)))
				editor.say("Share code for \"%s\" copied." % b.name))
		var del := _small(row, "DELETE", func() -> void:
			EditorSelect.delete_build(b.path)
			row.queue_free())
		_paint_button(del, UiStyle.BTN_DARK, Color("#ff9a8f"))
		rows.add_child(row)
	var imp := HBoxContainer.new()
	imp.add_theme_constant_override("separation", 6)
	var code := LineEdit.new()
	code.placeholder_text = "Paste a share code (LOAMBUILD1:…)"
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	imp.add_child(code)
	_small(imp, "PLACE IT", func() -> void:
		var cl := EditorSelect.from_code(code.text)
		if cl.is_empty():
			code.text = ""
			code.placeholder_text = "That isn't a build code."
			return
		dialog.hide()
		if editor.tool != T.SELECT:
			editor.select_tool(T.SELECT)
		editor.sel.start_paste(cl)
		sync(), true)
	col.add_child(imp)
	dialog.add_child(col)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()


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
	_profile_panel.visible = analysis.has("length") and editor.field_value("show_profile") \
		and editor.is_drafting()
	# flight labels only belong to the line on screen (not a line tool's leftovers)
	_flights = analysis.get("flights", []) if editor.is_drafting() else []
	if not _profile_panel.visible:
		return
	var last_built: bool = editor.points.size() < 2
	_summary.text = ("Last built line · " if last_built else "") + "%.0f m route · %+.1f m drop · %.0f km/h peak" % [analysis.length, analysis.drop, analysis.speed]
	if analysis.air > 0.0:
		_summary.text += " · %.2f s longest air at %.0f km/h" % [analysis.air, analysis.takeoff]
	if not String(analysis.outcome).is_empty():
		_summary.text += " · " + analysis.outcome
	if analysis.has("comparison"):
		_summary.text += "\n" + analysis.comparison
	_graph.analysis = analysis
	_graph.queue_redraw()


func _release_after_click(c: Control) -> void:
	while is_instance_valid(c) and c.has_focus() and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	await get_tree().process_frame          # let the button handle the release first
	if is_instance_valid(c) and c.has_focus() and not _focus_mode:
		c.release_focus()


## Controller: the tools sit in a row at the top and their settings in a column on the right,
## too far apart for Godot's own direction search. Link them: down from a tool goes into the
## settings column, the column runs top to bottom (into the test buttons), and left / up from
## its top comes back to the selected tool.
func _wire_pad_focus() -> void:
	if editor == null or _item_buttons.is_empty() or not is_inside_tree():
		return
	var w := get_viewport().get_visible_rect().size.x
	var column: Array[Control] = []
	for c in find_children("*", "Control", true, false):
		var cc := c as Control
		if cc.is_visible_in_tree() and cc.focus_mode == Control.FOCUS_ALL and not cc is LineEdit \
				and cc.get_global_rect().position.x > w * 0.6 and cc.get_global_rect().position.y > 120.0:
			column.append(cc)
	column.sort_custom(func(a: Control, b: Control) -> bool:
		var ra := a.get_global_rect()
		var rb := b.get_global_rect()
		return ra.position.y < rb.position.y - 4.0 or (absf(ra.position.y - rb.position.y) <= 4.0 and ra.position.x < rb.position.x))
	if column.is_empty():
		return
	var tool_b: Control = _item_buttons[_item]
	for b in _item_buttons:
		if b.is_visible_in_tree():
			b.focus_neighbor_bottom = b.get_path_to(column[0])
	for i in column.size():
		var cc := column[i]
		cc.focus_neighbor_left = cc.get_path_to(tool_b)
		cc.focus_neighbor_top = cc.get_path_to(column[i - 1] if i > 0 else tool_b)
		if i + 1 < column.size():
			cc.focus_neighbor_bottom = cc.get_path_to(column[i + 1])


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
		var text := "%.0f km/h  ·  %.1f s air" % [float(flight.launch_speed) * 3.6, float(flight.time)]
		if flight.get("on_landing", false):
			text += " · downslope"
		elif flight.get("landed", false) and flight.has("to_flat") and not flight.has("warning"):
			var to_flat: float = flight.get("to_flat", 0.0)
			text += (" · %.1f m to flat" % to_flat) if to_flat > 0.05 else " · lands on flat"
		var box := _flight_label(used)
		used += 1
		var main: Label = box.get_child(0).get_child(0)
		var crash: Label = box.get_child(0).get_child(1)
		main.text = text
		crash.text = flight.get("crash", flight.get("warning", ""))
		crash.visible = crash.text != ""
		box.reset_size()
		box.position = cam.unproject_position(top) - Vector2(box.size.x * 0.5, box.size.y)
		var screen := get_viewport().get_visible_rect().grow(-8.0)
		box.visible = screen.encloses(Rect2(box.position, box.size))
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
	for c: Color in [Color("#e6b84a"), RED]:
		var l := _label("", 12, c)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(l)
	_flight_root.add_child(box)
	return box


func _update_prompts() -> void:
	if editor == null or _prompts == null:
		return
	var raise: bool = editor.tool in [T.RAISE, T.LOWER]
	var compact := get_viewport().get_visible_rect().size.x < 1440
	var list: Array
	if _controller:
		list = [["RT", "Raise" if raise else "Use"], ["LT", "Lower" if raise else "Opposite"],
			["LB RB", "Tool"], ["D-pad", "Size / strength"]]
		if editor.tool == T.BLOCKS:
			list.append(["A", "Smooth in"])
		elif editor.is_drafting():
			list.append_array([["A", "Build"], ["LT+A", "Build & ride"], ["Y", "Remove"]])
		else:
			list.append(["Y", "Start flags"])
		list.append_array([["B", "Undo"], ["LT+B", "Redo"], ["X", "Test here"], ["LT+X", "Last start"],
			["R3", "Camera"], ["Start", "Panel"], ["Back", "Ride"]])
		if compact and editor.is_drafting():
			list = [["RT", "Place"], ["Y", "Remove"], ["A", "Build"], ["LT+A", "Build & ride"], ["B", "Undo"], ["Start", "Panel"]]
		for e: Array in list:
			e[0] = Pad.glyphs(str(e[0]).replace("+", " + ")).replace(" + ", "+")
	else:
		list = [["LMB", "Raise" if raise else "Use"], ["Shift", "Lower" if raise else "Opposite"],
			["1-0", "Tool"], ["/", "Find"], ["Ctrl Z", "Undo"], ["Tab", "Camera"], ["F5", "Test"], ["B", "Ride"]]
		if editor.tool == T.BLOCKS:
			list = [["LMB", "Add"], ["Shift", "Remove"], ["Alt", "Fine"], ["Enter", "Smooth in"], ["1-0", "Tool"],
				["Ctrl Z", "Undo"], ["Tab", "Camera"], ["F5", "Test"], ["B", "Ride"]]
		elif editor.is_drafting():
			list[1] = ["Shift", "Remove"]
			list[2] = ["Enter", "Build"]
			list.insert(3, ["Ctrl Enter", "Build & ride"])
			if compact:
				list = list.slice(0, 6)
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
		if key in ["roller_h", "tr_roller_h", "tr_berm", "fit_speed"] and float(v) <= 0.0:
			return "off"
		if key == "block_smooth" and float(v) <= 0.0:
			return "off"
		if key == "max_grade" and float(v) <= 0.0:
			return "off"
		if key == "run_len" and float(v) <= 0.0:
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


# ------------------------------------------------------------------ edit history

## HISTORY ▾: a list under the top bar of every edit this visit (up to the 100 undo keeps),
## newest first, each with TAKE BACK: that one edit is undone and everything since stays.
func _toggle_history() -> void:
	if _history_panel == null:
		_history_panel = _panel()
		_history_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_history_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_history_panel.offset_top = 112
		_history_panel.offset_right = -16
		_history_panel.custom_minimum_size = Vector2(470, 0)
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 6)
		_history_panel.add_child(col)
		var head := HBoxContainer.new()
		var title := _label("EDIT HISTORY", 18, TEXT)
		title.add_theme_font_override("font", UiStyle.bold_font())
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(title)
		_small(head, "CLOSE", _toggle_history)
		col.add_child(head)
		var note := _label("Newest first. TAKE BACK undoes just that edit; everything you did after it stays. Taking one back is itself an edit you can undo.", 12, DIM)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.custom_minimum_size.x = 440
		col.add_child(note)
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.custom_minimum_size = Vector2(450, 380)
		_history_rows = VBoxContainer.new()
		_history_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_history_rows.add_theme_constant_override("separation", 4)
		scroll.add_child(_history_rows)
		col.add_child(scroll)
		_history_panel.visible = false
	_history_panel.visible = not _history_panel.visible
	_history_btn.text = "HISTORY ▴" if _history_panel.visible else "HISTORY ▾"
	if _history_panel.visible:
		_history_shown = -1
		_fill_history()


func _fill_history() -> void:
	var list: Array[Dictionary] = editor.history()
	var stamp := list.size() * 1000 + list.filter(func(e: Dictionary) -> bool: return e.get("reverted", false)).size()
	if stamp == _history_shown:
		return
	_history_shown = stamp
	for c in _history_rows.get_children():
		c.queue_free()
	if list.is_empty():
		_history_rows.add_child(_label("Nothing yet: every change you make shows up here.", 14, TEXT))
		return
	var now := Time.get_unix_time_from_system()
	for k in range(list.size() - 1, -1, -1):
		var e: Dictionary = list[k]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var gone := bool(e.get("reverted", false))
		var num := _label("%d" % (k + 1), 13, DIM)
		num.custom_minimum_size.x = 28
		row.add_child(num)
		var text := _label(str(e.get("label", "Edit")), 14, DIM if gone else TEXT)
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.clip_text = true
		text.tooltip_text = str(e.get("label", "Edit"))
		row.add_child(text)
		row.add_child(_label(_ago(now - float(e.get("time", now))), 12, DIM))
		if gone:
			row.add_child(_label("taken back", 12, DIM))
		else:
			_small(row, "TAKE BACK", func() -> void:
				editor.revert_step(e)
				_history_shown = -1
				_fill_history())
		_history_rows.add_child(row)


static func _ago(sec: float) -> String:
	if sec < 60.0:
		return "just now"
	if sec < 3600.0:
		return "%d min ago" % int(sec / 60.0)
	return "%d h ago" % int(sec / 3600.0)


# ------------------------------------------------------------------ widgets

func _panel(parent: Node = self) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = PANEL_BG
	style.set_corner_radius_all(10)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 12
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	return panel


## A cream pill button with bold condensed caps (the menus' look); `action` is optional.
func _pill_button(parent: Control, caption: String, size_px: int, action := Callable()) -> Button:
	var b := Button.new()
	b.text = caption
	b.add_theme_font_override("font", UiStyle.bold_font())
	b.add_theme_font_size_override("font_size", size_px)
	_paint_button(b, UiStyle.CREAM, UiStyle.INK)
	if action.is_valid():
		b.pressed.connect(action)
	parent.add_child(b)
	return b


## Face + text colour for a pill button; hover darkens a touch, focus (controller) gets a ring.
func _paint_button(b: Button, face: Color, ink: Color) -> void:
	b.set_meta("face", face)
	b.set_meta("ink", ink)
	var margin_l := 12.0
	var margin_r := float(b.get_meta("pad", 12.0))
	var old := b.get_theme_stylebox("normal") as StyleBoxFlat
	if b.has_theme_stylebox_override("normal") and old:
		margin_l = old.content_margin_left
	if b.has_meta("pad"):
		margin_l = margin_r
	var make := func(c: Color, ring: bool) -> StyleBoxFlat:
		var s := UiStyle.pill(c)
		s.set_corner_radius_all(6)
		s.content_margin_left = margin_l
		s.content_margin_right = margin_r
		s.content_margin_top = 2
		s.content_margin_bottom = 2
		if ring:
			s.set_border_width_all(2)
			s.border_width_bottom = 3
			s.border_color = Color.WHITE if c == ACCENT else ACCENT
		return s
	b.add_theme_stylebox_override("normal", make.call(face, false))
	b.add_theme_stylebox_override("pressed", make.call(face.darkened(0.12), false))
	b.add_theme_stylebox_override("hover", make.call(face.darkened(0.07) if face.v > 0.5 else face.lightened(0.12), false))
	b.add_theme_stylebox_override("hover_pressed", make.call(face.darkened(0.12), false))
	b.add_theme_stylebox_override("focus", make.call(face, true))
	b.add_theme_stylebox_override("disabled", make.call(Color(face, 0.35), false))
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, ink)
	b.add_theme_color_override("font_disabled_color", Color(ink, 0.35))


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
	var b := _pill_button(parent, caption, 15, action)
	b.custom_minimum_size.y = 28
	if accent:
		_paint_button(b, ACCENT, Color.WHITE)
	return b


## MAP ▾: things for the whole map, out of the way of the tools.
func _open_map_menu() -> void:
	var menu := PopupMenu.new()
	menu.add_theme_font_override("font", UiStyle.bold_font())
	menu.add_theme_font_size_override("font_size", 17)
	menu.add_item("Projects…", 2)
	menu.add_item("Snapshots…", 0)
	menu.add_item("Build together…", 3)
	menu.add_item("Tutorial", 4)
	menu.add_separator()
	menu.add_item("Reset map…", 1)
	menu.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			_show_snapshots()
		elif id == 1:
			_confirm_reset()
		elif id == 2:
			_show_projects()
		elif id == 3 and CoEdit.instance:
			CoEdit.instance.panel_open = true
		elif id == 4:
			start_tutorial(0)
	)
	menu.popup_hide.connect(menu.queue_free)
	add_child(menu)
	var r := _map_button.get_global_rect()
	menu.popup(Rect2i(Vector2i(r.position.x + r.size.x - 200, r.end.y + 4), Vector2i(200, 0)))


## MAP ▾ > Projects: this world's maps (thumbnail, name, when you last built on it). Open one,
## rename, copy or delete it, or start a new one from the generated ground, flat or a hillside.
func _show_projects(fresh_thumb := true) -> void:
	if fresh_thumb and not (CoEdit.instance and CoEdit.instance.in_session()):
		await editor.capture_thumb()       # (the open map as it is now)
	var style := Terrain.saved_style()
	var dialog := AcceptDialog.new()
	dialog.title = "Projects on " + Terrain.STYLE_NAMES[style]
	dialog.ok_button_text = "Close"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	var shared := CoEdit.instance and CoEdit.instance.in_session()
	if shared:
		col.add_child(_label("Not while building together: leave the session first.", 14, ACCENT_TEXT))
	var list := Projects.list(style)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(620, mini(list.size(), 4) * 100)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	scroll.add_child(rows)
	col.add_child(scroll)
	var open_id := Projects.active_id(style)
	var refresh := func() -> void:
		dialog.hide()
		_show_projects.call_deferred(false)
	for p: Dictionary in list:
		var id: String = p.id
		var here := id == open_id
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var pic := TextureRect.new()
		pic.custom_minimum_size = Vector2(160, 90)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		var img := Image.load_from_file(Projects.thumb_path(style, id)) \
			if FileAccess.file_exists(Projects.thumb_path(style, id)) else null
		if img:
			pic.texture = ImageTexture.create_from_image(img)
		else:
			var blank := ColorRect.new()
			blank.color = UiStyle.BTN_DARK
			blank.set_anchors_preset(Control.PRESET_FULL_RECT)
			pic.add_child(blank)
		row.add_child(pic)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_constant_override("separation", 2)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		var name := _label(str(p.name), 17, TEXT)
		name.add_theme_font_override("font", UiStyle.bold_font())
		name_row.add_child(name)
		if here:
			name_row.add_child(_label("OPEN NOW", 12, ACCENT_TEXT))
		text.add_child(name_row)
		var kind: String = Projects.TEMPLATES.get(str(p.get("template", "")), "Generated")
		text.add_child(_label("%s ground · built on %s" % [kind, _when(float(p.get("edited", 0)))], 12, DIM))
		var buttons := HFlowContainer.new()
		buttons.add_theme_constant_override("h_separation", 6)
		text.add_child(buttons)
		if not here:
			var go := _small(buttons, "OPEN", func() -> void:
				dialog.hide()
				editor.open_project(id), true)
			go.disabled = shared
		_small(buttons, "RENAME", func() -> void:
			var edit := LineEdit.new()
			edit.text = str(p.name)
			edit.max_length = 40
			edit.custom_minimum_size.x = 260
			edit.add_theme_font_size_override("font_size", 16)
			name_row.add_child(edit)
			name_row.move_child(edit, 0)
			name.hide()
			edit.grab_focus()
			edit.select_all()
			edit.text_submitted.connect(func(t: String) -> void:
				Projects.rename(style, id, t)
				refresh.call()))
		var copy := _small(buttons, "COPY", func() -> void:
			await editor.duplicate_project(id)
			refresh.call())
		copy.disabled = shared
		if not here:
			var del := _small(buttons, "DELETE", func() -> void:
				var ask := ConfirmationDialog.new()
				ask.title = "Delete project?"
				ask.dialog_text = "Delete \"%s\" and its snapshots? This can't be undone." % p.name
				ask.confirmed.connect(func() -> void:
					Projects.remove(style, id)
					refresh.call())
				ask.visibility_changed.connect(func(): if not ask.visible: ask.queue_free())
				dialog.add_child(ask)
				ask.popup_centered())
			_paint_button(del, UiStyle.BTN_DARK, UiStyle.CREAM)
		row.add_child(text)
		rows.add_child(row)
	# new project
	var new_head := _label("NEW PROJECT", 13, ACCENT_TEXT)
	new_head.add_theme_font_override("font", UiStyle.bold_font())
	col.add_child(new_head)
	var new_row := HBoxContainer.new()
	new_row.add_theme_constant_override("separation", 6)
	col.add_child(new_row)
	var new_name := LineEdit.new()
	new_name.placeholder_text = "Name"
	new_name.text = "Map %d" % (list.size() + 1)
	new_name.max_length = 40
	new_name.custom_minimum_size.x = 200
	new_name.add_theme_font_size_override("font_size", 16)
	new_row.add_child(new_name)
	var tpls: Array[String] = ["", "flat", "hillside"]
	if Terrain.saved_style() == Terrain.Style.BADLANDS and not Terrain.virgin_heights().is_empty():
		tpls.append(Terrain.VIRGIN_TEMPLATE)      # (real desert ridges: on the Badlands world, with its clay)
	if Terrain.saved_style() == Terrain.Style.FOREST and TenStitches.available():
		tpls.append(Terrain.STITCHES_TEMPLATE)    # (a copy of the downhill trail to dig on: the menu's one stays as it is)
	for tpl: String in tpls:
		var b := _small(new_row, (Projects.TEMPLATES[tpl] as String).to_upper(), func() -> void:
			dialog.hide()
			editor.new_project(new_name.text if new_name.text.strip_edges() != "" else "New map", tpl))
		b.disabled = shared
		b.tooltip_text = {"": "This world's generated ground and trail", "flat": "Level ground, nothing on it",
			"hillside": "A long smooth slope with a gully: room for a line top to bottom",
			"virgin": "Real desert ridges near Virgin, Utah (USGS elevation data): knife-edge spines and chutes, no trail cut",
			"stitches": "A copy of the double black downhill trail, to change as you like"}[tpl]
	var hint := _label("Your open map is saved and kept when you open or start another.", 12, DIM)
	col.add_child(hint)
	dialog.add_child(col)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()


const SNAP_WHY := {"open": "As it was when you opened the Workshop", "auto": "Saved while building",
	"restore": "Before you restored a snapshot", "reset": "Before you reset the map"}


## MAP ▾ > Snapshots: the copies the Workshop keeps of this map, newest first; any can go back.
func _show_snapshots() -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Snapshots of this map"
	dialog.ok_button_text = "Close"
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	var note := _label("The Workshop keeps a copy of your map when you start changing it, then every few "
		+ "minutes. Restoring one keeps a copy of what's there now, so you can always go back.", 13, DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 460
	col.add_child(note)
	var shared := CoEdit.instance and CoEdit.instance.in_session()
	var list := Terrain.snapshots()
	if shared:
		col.add_child(_label("Not while building together: leave the session first.", 14, ACCENT_TEXT))
	elif list.is_empty():
		col.add_child(_label("None yet. One is kept as soon as you change something.", 14, TEXT))
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(480, mini(list.size(), 7) * 46)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	scroll.add_child(rows)
	col.add_child(scroll)
	for snap: Dictionary in list:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_theme_constant_override("separation", 0)
		text.add_child(_label(_when(snap.time), 15, TEXT))
		text.add_child(_label(SNAP_WHY.get(snap.why, "Saved"), 12, DIM))
		row.add_child(text)
		var go := _small(row, "RESTORE", func() -> void:
			dialog.hide()
			editor.restore_snapshot(snap.path), true)
		go.disabled = shared
		rows.add_child(row)
	dialog.add_child(col)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()


## "Today 14:05 · 12 min ago" for a unix time.
static func _when(t: float) -> String:
	var now := Time.get_unix_time_from_system()
	var off: int = int(Time.get_time_zone_from_system().bias) * 60
	var d := Time.get_datetime_dict_from_unix_time(int(t) + off)
	var today := Time.get_datetime_dict_from_unix_time(int(now) + off)
	var clock := "%02d:%02d" % [d.hour, d.minute]
	var ago := now - t
	var rel := "just now" if ago < 60 else ("%d min ago" % int(ago / 60) if ago < 3600 else
		("%d h ago" % int(ago / 3600) if ago < 86400 else "%d days ago" % int(ago / 86400)))
	var day := "Today" if d.year == today.year and d.month == today.month and d.day == today.day \
		else "%d/%d" % [d.day, d.month]
	return "%s %s · %s" % [day, clock, rel]


func _confirm_reset() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "Reset terrain?"
	dialog.dialog_text = "Restore the generated map and remove custom terrain, routes, and objects.\n(A snapshot is kept: MAP > Snapshots can bring it back.)"
	dialog.confirmed.connect(editor.reset_map)
	dialog.visibility_changed.connect(func(): if not dialog.visible: dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered()
