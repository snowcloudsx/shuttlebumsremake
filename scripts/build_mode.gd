class_name BuildMode
extends Node3D
## Editing state and input for the in-game trail workshop.

signal exited
signal test_requested(spawn: Transform3D, speed: float)
signal start_wheel_requested           # "Start flags…": main shows the start wheel

const MAX_TRAIL_POINTS := 256
const Lines := preload("res://scripts/editor_lines.gd")
const Prediction := preload("res://scripts/editor_prediction.gd")
const WorkshopPanel := preload("res://scripts/editor_panel.gd")
const Features := preload("res://scripts/editor_features.gd")
const TOOL_NAMES := ["Raise", "Lower", "Smooth", "Flatten", "Grade brush", "Erase paint",
	"Roughen", "Paint", "Clear area", "Restore", "Draw trail", "Shape lip", "Build gap",
	"Place object", "Timber deck", "Save start", "Berm", "Race gate", "Blocks", "Freeride", "Delete", "Plants", "Jump line",
	"Select", "Naturalize", "Rock garden"]
const TOOL_CATEGORIES := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 2, 2, 2, 1, 2, 1, 1, 2, 2, 1, 2, 0, 1]
const Shapes := preload("res://scripts/freeride_shapes.gd")
const BlockSculpt := preload("res://scripts/block_sculpt.gd")

var terrain: Terrain
var features: Features
var active := false
var tool := Terrain.Tool.RAISE
var radius := 6.0
var strength := 1.2
var fly := false               # true in the free-look modes (fly / walk)
## Camera modes: orbit round a point, free fly, top-down plan view, walk at eye height.
enum Cam { ORBIT, FLY, TOP, WALK }
const CAM_NAMES := ["orbit", "fly", "top", "walk"]
const EYE_H := 1.7
var cam_mode := Cam.ORBIT
var _entered_once := false
var _panning := false
var _orbit_pitch := deg_to_rad(52.0)
var _flat_locked := false        # Flatten: Alt+click picked a target height
const FINE := 0.25               # Alt held: brushes work at a quarter strength
## Each brush keeps its own strength: Raise / Lower is a speed in m/s, the rest a 0..20 rate.
var _tool_strength := {}
## Built dirt jumps are terrain, but each one is remembered (editor_data "jumps", TerrainJumps
## records) so it can be picked again: grab its handle to move it, change its height / angle /
## top / width, Backspace removes it. Changes go on as a difference, keeping brush work on it.
var selected_jump := -1
var _moving_jump := false
var _jump_grab_point := Vector3.ZERO
## Lip brush (Shape (lips), "Draw: drag"): press where the transition starts and pull toward
## where the lip goes; the drag length and Lip angle set the transition (height = L·tan(θ/2)).
var _lip_from := Vector3.INF
var _lip_item := {}
## Editor camera settings (Settings > Editor camera), set by main via apply_camera_settings.
var fly_speed := 14.0
var look_sensitivity := 1.0
var invert_look := false
var start_in_fly := false
var _fly_pos := Vector3.ZERO
var points := PackedVector3Array()
var selected_point := -1
var last_start := {}
var cam: Camera3D
var focus := Vector3.ZERO
var yaw := 0.0
var pitch := deg_to_rad(52.0)
var dist := 38.0

var _hit: Variant = null
var _ray_from := Vector3.INF     # the pointer's ray (Delete picks scenery along it)
var _ray_dir := Vector3.DOWN
var _flat_h := 0.0
var _painting := false
var _was_painting := false
var _rotating := false
var _use_center := false
var _panel_focus := false
var _moving_point := false
var _moving_all := false
var _grab_aim := Vector3.ZERO
var _grab_point := Vector3.ZERO
var _grab_route := PackedVector3Array()
var _deck_banks := PackedFloat32Array()
var _last_brush := Vector3.ZERO
var _rebuild_t := 0.0
var _analysis_t := 0.0
var _readout_t := 0.0
var _cursor_point := Vector3.INF
var _cursor_radius := 0.0
var _cursor_w := 0.0                 # ring width it was drawn with (follows the camera distance)
var _cursor_mode := -1
var _save_t := -1.0
var _message := ""
var _draft_tool := Terrain.Tool.PATH
var _rewind := PackedVector3Array()
var _analysis := {}
var _dirty_preview := true
var _metadata_before := {}
var _editing := false
var _undo: Array[Dictionary] = []
var _redo: Array[Dictionary] = []
var _edit_label := ""             # a name for the step _finish_edit records ("" = from the tool)
var _edit_reverts := {}           # the history step the edit being recorded takes back
var _field := {
	"edge": 0.95, "width": 4.0, "depth": 0.0, "smoothing": 4.0, "max_grade": 0.0,
	"berm": 0.8, "rise": 2.5, "top": 0.75, "cut": 2.0, "lift": 0.8, "bank": 0.0,
	"gap": 1.8, "scale": 1.0, "rotation": 0.0, "surface": 1, "kicker": 0,
	"wood_style": 0, "prop_type": 0, "supports": true, "blend_ends": true, "run_in": 28.0,
	"run_len": 0.0,                   # Run-in length: a straight packed run-in built into each feature (0 = none)
	"show_profile": true, "show_grade": true, "lip_angle": 32.0, "wall": 2.0,
	"roller_h": 0.0, "roller_gap": 7.0, "contours": true, "lip_drag": true,
	"gate": 0, "gate_width": 16.0,
	"polish": true,                   # iron short bumps out along a built trail / berm / run-in
	"bowl": false, "fence": true,     # Berm tool as a tall bank wall (day2video4) + brick wall / fence on top
	# Blocks tool (block_sculpt.gd)
	"block_h": 0.25, "block_brush": 0, "block_mode": 0, "block_smooth": 1.0,
	# Freeride tool (freeride_shapes.gd): spine / chute / drop / bench / hip
	"fr_shape": 0, "fr_h": 3.0, "fr_top": 1.2, "fr_side": 50.0, "fr_depth": 2.0,
	"hip_angle": 35.0, "hip_gap": 6.0, "drop_landing": true,
	"side": 50.0,                     # how steep a built jump's shoulders are
	"roll": 0.0,                      # degrees a built lip / landing leans sideways
	# Jump line tool: a whole line of dirt jumps along a drawn route; Plants brush
	"line_jumps": 3.0, "line_gap": 6.0, "dress": true, "plant": 0,
	# Naturalize brush; Rock garden tool (rock garden / roots)
	"nat_rocks": true, "nat_roots": true, "rock_kind": 0, "rock_size": 1.0, "rock_density": 1.0,
	# Gap jump shapes (gap, tabletop, step-up, step-down, road gap) and the jump helper's speed
	"gap_shape": 0, "fit_speed": 0.0,
}
var blocks: BlockSculpt
var _block_target := {}
var _block_level := 0.0
var _block_done := {}
var _ghost: Node3D          # see-through preview of dirt kickers / landings while drafting
var _brush: MeshInstance3D
var _overlay_material := StandardMaterial3D.new()
var _brush_im := ImmediateMesh.new()
var _route: MeshInstance3D
var _route_im := ImmediateMesh.new()
var _ui: WorkshopPanel
var sel: EditorSelect                # Select tool (editor_select.gd)
var test_count := 0                  # test rides started (the tutorial watches it)
const TraceLine := preload("res://scripts/trace_line.gd")
## "Trace rides": each test ride draws its line; K / D-pad left keeps the one you like (trace_line.gd)
var trace_on := false
var tracer: TraceLine


func _ready() -> void:
	_setup_input()
	_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay_material.vertex_color_use_as_albedo = true
	_overlay_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	cam = Camera3D.new()
	cam.fov = 60.0
	cam.far = 4000.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(cam)
	_brush = _overlay_mesh(_brush_im)
	# the brush ring is drawn over everything: on bumpy ground or a big brush parts of a ring
	# that hugs the ground sink under it and the cursor seemed to vanish
	var ring_mat := _overlay_material.duplicate() as StandardMaterial3D
	ring_mat.no_depth_test = true
	ring_mat.render_priority = 2
	ring_mat.disable_fog = true
	_brush.material_override = ring_mat
	_route = _overlay_mesh(_route_im)
	tracer = TraceLine.new()
	tracer.terrain = terrain
	add_child(tracer)
	blocks = BlockSculpt.new()
	blocks.terrain = terrain
	blocks.step = _field["block_h"]
	add_child(blocks)
	sel = EditorSelect.new()
	sel.editor = self
	sel.terrain = terrain
	add_child(sel)
	_load_draft()
	_ui = WorkshopPanel.new()
	_ui.editor = self
	add_child(_ui)
	_set_active(false)


func _overlay_mesh(mesh: ImmediateMesh) -> MeshInstance3D:
	var overlay := MeshInstance3D.new()
	overlay.mesh = mesh
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	overlay.material_override = _overlay_material
	add_child(overlay)
	return overlay


func warmup_cursor(at: Vector3) -> void:
	# The first brush should not be the first WebGL draw of its transparent line shader.
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP)
	for axis in [Vector3.LEFT, Vector3.FORWARD, Vector3.RIGHT]:
		mesh.surface_set_color(Color(1.0, 1.0, 1.0, 0.0))
		mesh.surface_add_vertex(at + axis * 0.5)
	mesh.surface_end()
	var overlay := _overlay_mesh(mesh)
	await get_tree().create_timer(0.18).timeout
	overlay.queue_free()


func _add_action(action: String, events: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for e: InputEvent in events:
		InputMap.action_add_event(action, e)


func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _jb(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


func _ja(a: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	return e


func _setup_input() -> void:
	_add_action("build_toggle", [_key(KEY_B), _jb(JOY_BUTTON_BACK)])
	_add_action("build_apply", [_ja(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_add_action("build_move_all", [_key(KEY_CTRL), _jb(JOY_BUTTON_LEFT_STICK)])
	_add_action("build_invert", [_key(KEY_SHIFT), _ja(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_add_action("build_tool_next", [_jb(JOY_BUTTON_RIGHT_SHOULDER)])
	_add_action("build_tool_prev", [_jb(JOY_BUTTON_LEFT_SHOULDER)])
	_add_action("build_bigger", [_key(KEY_BRACKETRIGHT), _jb(JOY_BUTTON_DPAD_RIGHT)])
	_add_action("build_smaller", [_key(KEY_BRACKETLEFT), _jb(JOY_BUTTON_DPAD_LEFT)])
	_add_action("build_stronger", [_key(KEY_EQUAL), _jb(JOY_BUTTON_DPAD_UP)])
	_add_action("build_weaker", [_key(KEY_MINUS), _jb(JOY_BUTTON_DPAD_DOWN)])
	_add_action("build_pan_left", [_key(KEY_A), _ja(JOY_AXIS_LEFT_X, -1.0)])
	_add_action("build_pan_right", [_key(KEY_D), _ja(JOY_AXIS_LEFT_X, 1.0)])
	_add_action("build_pan_fwd", [_key(KEY_W), _ja(JOY_AXIS_LEFT_Y, -1.0)])
	_add_action("build_pan_back", [_key(KEY_S), _ja(JOY_AXIS_LEFT_Y, 1.0)])
	_add_action("build_rot_left", [_key(KEY_Q), _ja(JOY_AXIS_RIGHT_X, -1.0)])
	_add_action("build_rot_right", [_key(KEY_E), _ja(JOY_AXIS_RIGHT_X, 1.0)])
	_add_action("build_zoom_in", [_key(KEY_Z), _ja(JOY_AXIS_RIGHT_Y, -1.0)])
	_add_action("build_zoom_out", [_key(KEY_X), _ja(JOY_AXIS_RIGHT_Y, 1.0)])


func enter(at: Vector3, heading: Vector3, guide := PackedVector3Array()) -> void:
	_snap_open = false                 # each visit snapshots the map once before it first changes it
	focus = at
	yaw = atan2(-heading.x, -heading.z)
	if not _entered_once:
		# first visit: the default view (or fly, per Settings)
		_entered_once = true
		dist = 38.0
		fly = false
		cam_mode = Cam.ORBIT
		pitch = deg_to_rad(52.0)
		if start_in_fly:
			pitch = deg_to_rad(35.0)
			fly = true
			cam_mode = Cam.FLY
	# coming back (after a test ride): same camera mode, zoom and angle, centred on the spot
	var look := Vector3(-sin(yaw), 0, -cos(yaw))
	if cam_mode == Cam.FLY:
		_fly_pos = at + Vector3.UP * sin(pitch) * 14.0 - look * cos(pitch) * 14.0
	elif cam_mode == Cam.WALK:
		_fly_pos = at - look * 4.0
		_fly_pos.y = terrain.get_height(_fly_pos.x, _fly_pos.z) + EYE_H
	_rewind = guide
	_hit = terrain.raycast(at + Vector3.UP * 4.0, Vector3.DOWN, 150.0)
	_ray_from = at + Vector3.UP * 4.0
	_ray_dir = Vector3.DOWN
	_dirty_preview = true
	_message = "Edits autosave after each stroke."
	tracer.show_live(false)
	tracer.refresh()
	if trace_on and tracer.has_kept():
		_message = "Traced line: %s" % tracer.kept_info
	_set_active(true)
	cam.make_current()
	if WorkshopTutorial.should_offer() and not (CoEdit.instance and CoEdit.instance.in_session()) \
			and not DisplayServer.get_name() == "headless":
		_ui.start_tutorial(0)
	# coming back from a test ride: drop any hover left over from riding / the button that started
	# it, and redraw the cursor and previews from scratch
	var vp := get_viewport()
	if vp.has_method("update_mouse_cursor_state"):
		vp.call("update_mouse_cursor_state")
	_cursor_point = Vector3.INF
	_cursor_radius = -1.0
	_analysis_t = 0.0


func exit() -> void:
	if active:
		if not (CoEdit.instance and CoEdit.instance.in_session()):
			capture_thumb()                # (the project list shows each map as you left it)
		_close()
		exited.emit()


func _close() -> void:
	_set_highlight({})
	_finish_edit()
	_flush_geometry()
	if _save_t >= 0.0:
		save_now()
	_set_active(false)


func _set_active(on: bool) -> void:
	active = on
	_brush.visible = on
	terrain.set_contours(0.55 if on and bool(_field["contours"]) else 0.0)
	_route.visible = on
	blocks.visible = on
	sel.visible = on
	if _ghost:
		_ghost.visible = on
	_ui.visible = on
	features.show_spawns(on)
	set_process(on)
	set_process_input(on)
	set_process_unhandled_input(on)
	_painting = false
	_was_painting = false
	_rotating = false
	_panel_focus = false
	if on:
		_ui.sync()
	else:
		_ui.leave_focus()


func _input(event: InputEvent) -> void:
	var pad_node := get_tree().root.get_node_or_null(Pad.NAME) as Pad
	if pad_node and pad_node.is_keyboard_open():
		return                                   # the on-screen keyboard has the controller
	if event is InputEventKey and event.is_pressed() and not event.is_echo() \
			and (event as InputEventKey).physical_keycode == KEY_TAB \
			and get_viewport().gui_get_focus_owner() is not LineEdit:
		switch_camera()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadMotion:
		# a real push of a stick or trigger switches the cursor to the screen centre; a drifting
		# stick (or any joystick-like device) mustn't steal it from the mouse
		if absf(event.axis_value) > 0.6:
			_use_center = true
		return
	if event is not InputEventJoypadButton or not event.is_pressed():
		return
	_use_center = true
	# controller layout: A build · B undo (LT+B redo) · X test here (LT+X last start) ·
	# Y remove point / deselect / start flags · Start panel · R3 camera · LB RB tool · Back ride
	var shift := Input.is_action_pressed("build_invert")
	match event.button_index:
		JOY_BUTTON_START: _panel_focus = _ui.toggle_focus()
		JOY_BUTTON_RIGHT_STICK:
			if not _panel_focus:
				switch_camera()
		JOY_BUTTON_LEFT_SHOULDER: select_tool((tool + TOOL_NAMES.size() - 1) % TOOL_NAMES.size())
		JOY_BUTTON_RIGHT_SHOULDER: select_tool((tool + 1) % TOOL_NAMES.size())
		_:
			if _panel_focus:
				if event.button_index in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
					if _ui.adjust_focused(-1 if event.button_index == JOY_BUTTON_DPAD_LEFT else 1):
						get_viewport().set_input_as_handled()
				return
			match event.button_index:
				JOY_BUTTON_A:
					if shift and is_drafting():
						build_and_ride()
					else:
						commit_draft()
				JOY_BUTTON_B:
					if shift:
						redo_edit()
					else:
						undo_edit()
				JOY_BUTTON_X:
					if shift:
						test_last()
					else:
						test_cursor()
				JOY_BUTTON_Y: _pad_y()
				_: return
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.pressed and get_viewport().gui_get_focus_owner() is LineEdit:
			get_viewport().gui_release_focus()      # (a click on the ground ends typing)
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_painting = event.pressed
				_use_center = false
			MOUSE_BUTTON_RIGHT: _rotating = event.pressed
			MOUSE_BUTTON_MIDDLE:
				# orbit / top: middle-drag pans the ground; fly / walk: it looks like RMB
				if fly:
					_rotating = event.pressed
				else:
					_panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
					if event.ctrl_pressed:
						set_field("radius", clampf(radius * pow(1.12, direction), 0.4, 40.0))
					elif cam_mode == Cam.FLY:
						_fly_pos += _look_dir() * direction * fly_speed * 0.12
					elif cam_mode == Cam.WALK:
						fly_speed = clampf(fly_speed * pow(1.12, direction), 3.0, 60.0)
						_message = "Walk speed %.0f m/s" % (fly_speed * 0.5)
					else:
						dist = clampf(dist * pow(0.90, direction), 4.0, 260.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_use_center = false
		if _panning and not fly:
			var right := Vector3(cos(yaw), 0, -sin(yaw))
			var forward := Vector3(-sin(yaw), 0, -cos(yaw))
			var k := dist * 0.0016
			focus += (-right * event.relative.x + forward * event.relative.y) * k
		elif _rotating:
			var invert := -1.0 if invert_look else 1.0
			yaw -= event.relative.x * 0.006 * look_sensitivity
			if cam_mode != Cam.TOP:
				pitch = clampf(pitch + event.relative.y * 0.005 * look_sensitivity * invert,
					deg_to_rad(-85.0 if fly else 5.0), deg_to_rad(88.0))
	elif event is InputEventKey and event.is_pressed() and not event.is_echo():
		var code: Key = event.physical_keycode
		if tool == Terrain.Tool.SELECT and _select_key(event):
			get_viewport().set_input_as_handled()
			return
		if (event.ctrl_pressed or event.meta_pressed) and code == KEY_Z:
			if event.shift_pressed:
				redo_edit()
			else:
				undo_edit()
		elif (event.ctrl_pressed or event.meta_pressed) and code == KEY_Y:
			redo_edit()
		elif code == KEY_SLASH or ((event.ctrl_pressed or event.meta_pressed) and code == KEY_F):
			_ui.focus_search()
			get_viewport().set_input_as_handled()
		elif not (event.ctrl_pressed or event.meta_pressed) and _ui.hotkey(code):
			pass  # tool hotkeys use the video's numbering (editor_panel.gd ITEM_KEYS)
		else:
			match code:
				KEY_ENTER, KEY_KP_ENTER:
					if (event.ctrl_pressed or event.meta_pressed) and is_drafting():
						build_and_ride()
					else:
						commit_draft()
				KEY_BACKSPACE: remove_point()
				KEY_F5: test_cursor()
				KEY_F6: test_last()
				KEY_ESCAPE:
					if selected_jump >= 0:
						selected_jump = -1
						_dirty_preview = true
						_ui.sync()
					else:
						exit()
				_: return
		get_viewport().set_input_as_handled()


## Select tool keys: R / Shift+R turn, M mirror, Delete / Backspace remove, Ctrl+C / Ctrl+V / Ctrl+D
## copy, paste, duplicate, Esc stops pasting or lets go.
func _select_key(event: InputEventKey) -> bool:
	var code: Key = event.physical_keycode
	var ctrl := event.ctrl_pressed or event.meta_pressed
	if ctrl and code == KEY_C:
		sel.copy()
	elif ctrl and code == KEY_V:
		sel.start_paste()
	elif ctrl and code == KEY_D:
		sel.duplicate_selection()
	elif ctrl:
		return false
	elif code == KEY_R and (sel.has_selection() or sel.pasting):
		sel.turn(-1.0 if event.shift_pressed else 1.0)
	elif code == KEY_M and (sel.has_selection() or sel.pasting):
		sel.mirror()
	elif code in [KEY_DELETE, KEY_BACKSPACE] and sel.has_selection():
		sel.delete_selection()
	elif code == KEY_ESCAPE and (sel.pasting or sel.has_selection()):
		if sel.pasting:
			sel.pasting = false
			say("Stopped pasting.")
		else:
			sel.clear()
			say("")
	else:
		return false
	_ui.sync()
	return true


## For the Select tool (and other helpers): the message line, the panel, one undo step.
func say(text: String) -> void:
	_message = text
	_readout_t = 0.0


func ui_sync() -> void:
	_ui.sync()


func begin_edit() -> void:
	_finish_edit()
	_begin_edit()


func finish_edit(label := "") -> void:
	_edit_label = label
	_finish_edit()


## After the Select tool changed the world: redraw placed things, the fine ground, the previews.
func after_change(features_changed: bool) -> void:
	if features_changed:
		features.rebuild()
	terrain.sync_fine()
	_dirty_preview = true
	_ui.sync()


## Controller Y: take back the last route point, else let go of a selected jump, else pick a
## start flag to ride from.
func _pad_y() -> void:
	if not points.is_empty():
		remove_point()
	elif selected_jump >= 0:
		selected_jump = -1
		_dirty_preview = true
		_ui.sync()
	else:
		test_spawn()


func select_tool(index: int) -> void:
	if index < 0 or index >= TOOL_NAMES.size():
		return
	_finish_edit()
	_tool_strength[_strength_key(tool)] = strength
	if tool != index:
		_message = ""                   # the last tool's hint (e.g. a gap's speed) isn't about this one
	tool = index as Terrain.Tool
	if tool != Terrain.Tool.SELECT:
		sel.clear()
	if not _jump_tool():
		selected_jump = -1
	strength = _tool_strength.get(_strength_key(tool), 1.2 if _strength_key(tool) == Terrain.Tool.RAISE else 5.0)
	if is_drafting() and _draft_tool != tool:
		_draft_tool = tool
		_load_draft()
	_dirty_preview = true
	_ui.sync()


static func _strength_key(t: int) -> int:
	return Terrain.Tool.RAISE if t in [Terrain.Tool.RAISE, Terrain.Tool.LOWER] else t


func select_category(index: int) -> void:
	if category() != index:
		select_tool(TOOL_CATEGORIES.find(index))


func category() -> int:
	return TOOL_CATEGORIES[tool]


func is_drafting() -> bool:
	return tool in [Terrain.Tool.PATH, Terrain.Tool.LIP, Terrain.Tool.JUMP, Terrain.Tool.WOOD, Terrain.Tool.BERM, Terrain.Tool.FREERIDE, Terrain.Tool.LINE, Terrain.Tool.ROCKS]


func fr_shape() -> int:
	return int(_field["fr_shape"])


## Freeride hip: a dirt kicker + landing pair like a gap jump, turned (TerrainJumps).
func _is_hip() -> bool:
	return _draft_tool == Terrain.Tool.FREERIDE and fr_shape() == Shapes.Shape.HIP


## Two-click freeride shapes (run-in, then the lip / edge); the others take a line of points.
func _fr_two_click() -> bool:
	return fr_shape() in [Shapes.Shape.DROP, Shapes.Shape.HIP]


func _fr_item() -> Dictionary:
	return {"shape": fr_shape(), "points": points, "height": float(_field["fr_h"]), "top": float(_field["fr_top"]),
		"width": float(_field["width"]), "depth": float(_field["fr_depth"]), "side": float(_field["fr_side"])}


func _fr_help() -> String:
	match fr_shape():
		Shapes.Shape.SPINE: return "Click along the ridge line (2 or more points), then Build. A sharp-topped spine rises out of the ground along it; set its height, top width and how steep the sides are."
		Shapes.Shape.CHUTE: return "Click from the top of the roll-in down the face (2 or more points). It digs a channel with steep walls; set depth, floor width and wall steepness."
		Shapes.Shape.DROP: return "Click where you ride in from, then the edge of the drop. A level deck builds up to a sharp edge; Landing adds a ramp below it."
		Shapes.Shape.BENCH: return "Click along a steep face (2 or more points). It cuts a flat shelf into the hill and fills the downhill side, like a trail traversing a cliff."
		Shapes.Shape.HIP: return "Click where you ride in from, then the lip. The landing is set off to the side by the Turn angle (negative = left). Check the orange flight line."
	return ""


func tool_help() -> String:
	match tool:
		Terrain.Tool.PATH: return "Click or press RT to extend. Drag points to shape turns. Ctrl-click near a segment to insert a point."
		Terrain.Tool.LINE: return "Click along the way you want to ride, bends too, then Build. It packs a sand trail, spaces the jumps out on the straights and puts a berm in every bend. " + _line_note()
		Terrain.Tool.PLANTS: return "Brush plants onto the ground on any map. Pick None to clear a patch. Shift or LT puts the map's own plants back."
		Terrain.Tool.LIP: return "Click where you ride in from, then where the lip goes. Set height and lip angle; the transition is sized for you."
		Terrain.Tool.JUMP:
			var shape: String = ["gap jump", "tabletop (the gap filled in)", "step-up (landing higher)", "step-down (landing lower)", "road gap (a gravel road through the gap)"][clampi(int(_field["gap_shape"]), 0, 4)]
			return "For a %s, place the approach and lip. Use Fit landing or place point 3 yourself. Run-in speed is at the start. Green lands on the slope. Red flags a miss." % shape
		Terrain.Tool.BERM:
			if bool(_field["bowl"]):
				return "Click along the bottom of the bank: start, middle, end. It rises on the outside of the curve (right side if straight)."
			return "Click the turn's entry, its apex, then the exit. The wall builds on the outside of the turn."
		Terrain.Tool.WOOD: return "Place deck points. Adjust point height or bank. Ctrl-drag or L3 + RT moves the whole draft."
		Terrain.Tool.OBJECT: return "Click or press RT to place. Shift or LT removes a nearby object."
		Terrain.Tool.SPAWN: return "Click to place a start flag facing the camera, with the run-in speed. Click a flag again to re-aim it and set its speed; Shift or LT removes one. Riders pick flags with G (D-pad down)."
		Terrain.Tool.GATE: return _gate_help()
		Terrain.Tool.FREERIDE: return _fr_help()
		Terrain.Tool.BLOCKS: return "Click to stack blocks (Shift removes, Alt = quarter-height blocks). Build the rough shape of a lip or bump step by step, then press Enter to smooth it into the ground."
		Terrain.Tool.CLEAR: return "Brush away paint and scenery: trees, bushes, rocks, ferns and placed objects. Restore brings the map's own scenery back."
		Terrain.Tool.DELETE: return "Point at anything (it gets a red outline) and click or press RT to delete it: the map's own rocks, roots, plants and trees, or things you placed (objects, North Shore, kickers, bank fences, start flags and race gates). Ctrl+Z brings it back; the Restore brush brings the map's own pieces back too."
		Terrain.Tool.RESTORE: return "Restore the original ground shape and surface under the brush."
		Terrain.Tool.ROUGHEN: return "Add texture to the ground. Shift or LT smooths it."
		Terrain.Tool.SELECT:
			if sel.pasting:
				return "Click to place the copy. R turns it (Shift+R the other way), M mirrors it, Esc stops."
			if sel.has_selection():
				return sel.describe()
			return "Click anything you built to pick it: an object, a jump, a start flag, a race gate or a trail. Drag over open ground to box an area: its shaped ground and everything in it. Shift+drag always boxes."
		Terrain.Tool.NATURE: return "Brush along a trail to make it look ridden: small bumps and ruts, darker wear, a few rocks and roots at the sides. Shift or LT wears it smooth again."
		Terrain.Tool.ROCKS: return "Click along the trail (2 or more points), then Build. A rock garden scatters rocks across the line; roots lay root ridges across it. They're solid: ride them."
	return "Hold LMB or RT to brush. Shift or LT reverses height and paint tools."


## The settings rows for the current tool, plus Point X / Z / height when one point is picked:
## a draft point (any tool that places points) or, with Select, a point of a placed thing or trail.
func visible_fields() -> Array:
	var out: Array = _tool_fields().duplicate()
	if tool == Terrain.Tool.SELECT:
		if sel.trail_handle >= 0 and sel.sel.get("kind", "") in ["item", "trail"]:
			out += ["pt_x", "pt_z"] + (["pt_h"] if sel.sel.kind == "item" else [])
	elif is_drafting() and selected_point >= 0 and selected_point < points.size():
		out += ["pt_x", "pt_z"] + ([] if tool == Terrain.Tool.WOOD else ["pt_h"])     # (wood: Point lift)
	return out


func _tool_fields() -> Array:
	match tool:
		Terrain.Tool.PATH: return ["width", "depth", "smoothing", "max_grade", "berm", "roller_h", "roller_gap", "polish", "surface"]
		Terrain.Tool.LIP: return ["lip_drag", "width", "rise", "lip_angle", "roll", "top", "side", "run_len", "surface", "kicker"]
		Terrain.Tool.JUMP: return ["gap_shape", "width", "rise", "lip_angle", "roll", "top", "side", "fit_speed", "run_len", "polish", "surface"]
		Terrain.Tool.BERM: return ["wall", "fence", "run_len", "polish", "surface"] if bool(_field["bowl"]) else ["width", "wall", "run_len", "polish", "surface"]
		Terrain.Tool.WOOD: return ["width", "lift", "bank", "gap", "wood_style", "supports", "blend_ends", "run_len", "point_lift", "point_bank"]
		Terrain.Tool.OBJECT: return ["prop_type", "scale", "rotation"]
		Terrain.Tool.SPAWN: return []
		Terrain.Tool.DELETE: return []
		Terrain.Tool.GATE: return ["gate_width"]
		Terrain.Tool.BLOCKS: return ["block_mode", "block_brush", "block_h", "block_smooth", "surface"]
		Terrain.Tool.FREERIDE:
			match fr_shape():
				Shapes.Shape.SPINE: return ["fr_h", "fr_top", "fr_side", "run_len", "surface"]
				Shapes.Shape.CHUTE: return ["fr_depth", "width", "fr_side", "run_len", "surface"]
				Shapes.Shape.DROP: return ["fr_h", "width", "fr_side", "drop_landing", "run_len", "surface"]
				Shapes.Shape.BENCH: return ["width", "fr_side", "run_len", "surface"]
				Shapes.Shape.HIP: return ["width", "rise", "lip_angle", "side", "hip_angle", "hip_gap", "run_len", "surface"]
		Terrain.Tool.LINE: return ["line_jumps", "rise", "lip_angle", "line_gap", "width", "side", "wall", "dress", "polish", "surface"]
		Terrain.Tool.PLANTS: return ["plant", "radius"]
		Terrain.Tool.SELECT:
			if sel.sel.get("kind", "") == "trail":
				return ["tr_diff", "tr_width", "tr_berm", "tr_roller_h", "tr_roller_gap", "tr_surface", "tr_polish", "tr_timed"] \
					if sel.trail_section < 0 else ["tr_width", "tr_berm", "tr_roller_h", "tr_surface"]
			return []
		Terrain.Tool.NATURE: return ["radius", "strength", "nat_rocks", "nat_roots"]
		Terrain.Tool.ROCKS: return ["rock_kind", "width", "rock_size", "rock_density", "polish"]
		Terrain.Tool.PAINT: return ["radius", "strength", "edge", "surface", "contours"]
	return ["radius", "strength", "edge", "contours"]


func field_value(key: String) -> Variant:
	if key.begins_with("pt_"):
		var p := _picked_point()
		if p == Vector3.INF:
			return 0.0
		match key:
			"pt_x": return p.x
			"pt_z": return p.z
			_: return p.y - terrain.get_height(p.x, p.z)
	if key.begins_with("tr_") and sel.sel.get("kind", "") == "trail":
		var k := key.substr(3)
		if k in ["diff", "timed", "name"]:
			return TrailRecords.get_rec(terrain, sel.sel.id).get(k, 0 if k == "diff" else (true if k == "timed" else ""))
		return TrailRecords.value(terrain, sel.sel.id, sel.trail_section, k)
	var rec := _selected_rec()
	if not rec.is_empty():
		match key:
			"rise": return rec["height"]
			"lip_angle": return rec["asked"]
			"top": return rec.get("deck", 0.0)
			"width": return rec["width"]
			"side": return TerrainJumps.side_slope(rec)
			"roll": return TerrainJumps.roll(rec)
	match key:
		"radius": return radius
		"strength": return strength
		"point_lift":
			if selected_point >= 0 and selected_point < points.size():
				var p := points[selected_point]
				return p.y - terrain.get_height(p.x, p.z)
			return _field["lift"]
		"point_bank":
			return _deck_banks[selected_point] if selected_point >= 0 and selected_point < _deck_banks.size() else 0.0
	return _field[key]


func set_field(key: String, value: Variant) -> void:
	if key.begins_with("pt_"):
		var p := _picked_point()
		if p == Vector3.INF:
			return
		var h := p.y - terrain.get_height(p.x, p.z)
		match key:
			"pt_x": p.x = clampf(float(value), -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
			"pt_z": p.z = clampf(float(value), -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
			_: h = float(value)
		p.y = terrain.get_height(p.x, p.z) + h          # (keeps its height above the ground)
		if tool == Terrain.Tool.SELECT:
			sel.move_handle(p)
		else:
			_begin_edit()
			points[selected_point] = p
			_finish_edit()
			_dirty_preview = true
		_ui.sync()
		return
	if key.begins_with("tr_"):
		if sel.sel.get("kind", "") != "trail":
			return
		var k := key.substr(3)
		begin_edit()
		TrailRecords.set_value(terrain, sel.sel.id, sel.trail_section if k in TrailRecords.SECTION_KEYS else -1, k, value)
		finish_edit()
		after_change(k in ["diff", "name", "timed"])
		return
	if selected_jump >= 0 and key in ["rise", "lip_angle", "top", "width", "side", "roll"]:
		_edit_jump(key, value)
		return
	match key:
		"radius": radius = value
		"strength": strength = value
		"point_lift":
			if selected_point >= 0 and selected_point < points.size() and tool == Terrain.Tool.WOOD:
				_begin_edit()
				var p := points[selected_point]
				p.y = terrain.get_height(p.x, p.z) + float(value)
				points[selected_point] = p
				_finish_edit()
		"point_bank":
			if tool == Terrain.Tool.WOOD and selected_point >= 0 and selected_point < _deck_banks.size():
				_begin_edit()
				_deck_banks[selected_point] = value
				_finish_edit()
		"lift":
			_begin_edit()
			var change := float(value) - float(_field[key])
			for i in points.size():
				points[i] += Vector3.UP * change
			_field[key] = value
			_finish_edit()
		"roller_h", "roller_gap":
			_field[key] = value
			var amp := float(_field["roller_h"]) * 0.5
			if amp > 0.0:
				# above this speed the crest asks for more than 1 g and the rollers launch you
				var v := float(_field["roller_gap"]) / TAU * sqrt(9.81 / amp)
				_message = "Rollers stay on the ground up to ~%d km/h; faster and they launch you." % roundi(v * 3.6)
		"contours":
			_field[key] = value
			terrain.set_contours(0.55 if bool(value) and active else 0.0)
		"wood_style":
			_field[key] = value
			if int(value) == 2 and absf(float(_field["bank"])) < 12.0:
				_field["bank"] = 40.0
		"fr_shape":
			_field[key] = value
			if tool == Terrain.Tool.FREERIDE and _fr_two_click() and points.size() > 2:
				points.resize(2)          # drop / hip take two clicks; keep the first two of a line
				selected_point = 1
		"block_h":
			_field[key] = value
			blocks.step = float(value)
			blocks.load_data(blocks.to_data())     # redraw the layers at the new block height
		_: _field[key] = value
	_dirty_preview = true
	_ui.sync()


func _surface() -> float:
	# packed sand is stored above 1 (see Terrain.trail_sand / terrain_ground.gdshader)
	return [2.0, 1.0, 0.58, 0.0, -1.0][int(_field["surface"])]


func _load_draft() -> void:
	var drafts: Dictionary = terrain.editor_data.get("drafts", {})
	var saved: PackedVector3Array = drafts.get(str(_draft_tool), PackedVector3Array())
	points = saved.duplicate()
	_deck_banks.clear()
	if _draft_tool == Terrain.Tool.WOOD:
		var banks: PackedFloat32Array = terrain.editor_data.get("draft_banks", PackedFloat32Array())
		_deck_banks = banks.duplicate()
		_deck_banks.resize(points.size())
	selected_point = points.size() - 1
	last_start = terrain.editor_data.get("last_start", {}).duplicate()
	if blocks:
		blocks.load_data(terrain.editor_data.get("blocks", {}))


func _store_draft() -> void:
	var drafts: Dictionary = terrain.editor_data.get("drafts", {})
	var key := str(_draft_tool)
	if points.is_empty():
		drafts.erase(key)
	else:
		drafts[key] = points.duplicate()
	if not drafts.is_empty() or terrain.editor_data.has("drafts"):
		terrain.editor_data["drafts"] = drafts
	if blocks:
		var bd := blocks.to_data()
		if bd.is_empty():
			terrain.editor_data.erase("blocks")
		else:
			terrain.editor_data["blocks"] = bd
	if _draft_tool == Terrain.Tool.WOOD:
		if _deck_banks.is_empty():
			terrain.editor_data.erase("draft_banks")
		else:
			terrain.editor_data["draft_banks"] = _deck_banks.duplicate()


func _begin_edit() -> void:
	if not _editing:
		_editing = true
		_metadata_before = terrain.editor_data.duplicate(true)
		terrain.begin_edit()


func _finish_edit() -> void:
	if not _editing:
		return
	_editing = false
	_store_draft()
	var patch := terrain.end_edit()
	if patch.is_empty() and _metadata_before == terrain.editor_data:
		_edit_label = ""
		_edit_reverts = {}
		return
	var diff := _data_diff(_metadata_before, terrain.editor_data, _undo_lists)
	var entry := {"patch": patch, "data": diff, "label": _edit_label if _edit_label != "" else _auto_label(diff),
		"time": Time.get_unix_time_from_system()}
	if not _edit_reverts.is_empty():
		entry["reverts"] = _edit_reverts
		_edit_reverts["reverted"] = true
	_edit_label = ""
	_edit_reverts = {}
	_undo.append(entry)
	_metadata_before = {}
	tracer.refresh()
	if _undo.size() > UNDO_STEPS:
		_undo.pop_front()
	_redo.clear()
	_dirty_preview = true
	_save_t = 0.75
	if tool != Terrain.Tool.DELETE:
		_message = "Changes pending save."
	_ui.sync()


## CoEdit: a collaborator changed the editor data (jumps, objects, gates, spawns).
func remote_data_changed(features_changed: bool) -> void:
	if features_changed:
		features.rebuild()
	if selected_jump >= _jumps().size():
		selected_jump = -1
	_dirty_preview = true
	_save_t = maxf(_save_t, 0.75)


## CoEdit: a collaborator changed terrain cells: save them with your edits.
func remote_cells_changed() -> void:
	_save_t = maxf(_save_t, 0.75)


## CoEdit: the map file is about to be replaced: drop any pending autosave of this one.
func cancel_autosave() -> void:
	_save_t = -1.0
	_editing = false


## Where the brush is (for collaborators' view), or INF.
func cursor_point() -> Vector3:
	return _hit if _hit != null and active else Vector3.INF


## The point the X / Y / Z fields edit (world), or INF.
func _picked_point() -> Vector3:
	if tool == Terrain.Tool.SELECT:
		return sel.handle_point()
	if is_drafting() and selected_point >= 0 and selected_point < points.size():
		return points[selected_point]
	return Vector3.INF


## The edit history, oldest first: {label, time, reverted?} per step (the Workshop's history list).
func history() -> Array[Dictionary]:
	return _undo


## A name for a history step from the tool and what it changed ("Raise ground", "Gap jump · 2
## jumps", "Objects & riding: +1 object").
func _auto_label(diff: Dictionary) -> String:
	var name: String = TOOL_NAMES[tool] if tool >= 0 and tool < TOOL_NAMES.size() else "Edit"
	var bits: Array[String] = []
	for key: String in ["jumps", "objects", "spawns", "checkpoints"]:
		if diff.has(key) and (diff[key] as Array).size() == 2:
			var b: Variant = diff[key][0]
			var a: Variant = diff[key][1]
			var nb := (b as Array).size() if b is Array else 0
			var na := (a as Array).size() if a is Array else 0
			if na != nb:
				bits.append("%+d %s" % [na - nb, key.trim_suffix("s") if absi(na - nb) == 1 else key])
	if diff.has(TrailRecords.KEY):
		bits.append("trail")
	return name + (" · " + ", ".join(bits) if not bits.is_empty() else "")


## Takes back ONE step from anywhere in the history and leaves everything done since on top:
## the ground goes back by what that step changed (heights as a difference, so later digging
## or building there stays), the things it placed are taken out and the things it removed come
## back. The revert is itself a new step (undo it to bring the edit back).
func revert_step(entry: Dictionary) -> void:
	_finish_edit()
	if entry.get("reverted", false) or not _undo.has(entry):
		return
	_begin_edit()
	var patch: Dictionary = entry["patch"]
	for index: int in patch:
		var c: Vector4 = patch[index]
		var h := terrain.heights[index] - (c.z - c.x)
		var d: float = terrain.dirt[index]
		d = c.y if is_equal_approx(d, c.w) else d - (c.w - c.y)
		terrain.set_cell(index, h, d)
	var features_changed := false
	var diff: Dictionary = entry["data"]
	for key: Variant in diff:
		var d: Array = diff[key]
		features_changed = features_changed or str(key) in ["objects", "spawns", "race", "jumps", TrailRecords.KEY]
		if d.size() == 3:
			# a dictionary: entries this step changed go back if nothing changed them since
			var cur: Dictionary = (terrain.editor_data.get(key, {}) as Dictionary).duplicate()
			var bd: Dictionary = d[1]
			var ad: Dictionary = d[2]
			for k: Variant in ad:
				var now: Variant = cur.get(k, MISSING)
				if typeof(now) != typeof(ad[k]) or now != ad[k]:
					continue
				if typeof(bd[k]) == TYPE_STRING and bd[k] == MISSING:
					cur.erase(k)
				else:
					cur[k] = _copy(bd[k])
			terrain.editor_data[key] = cur
			continue
		var before: Variant = d[0]
		var after: Variant = d[1]
		var now: Variant = terrain.editor_data.get(key, MISSING)
		if before is Array or after is Array:
			# a list (jumps, objects, flags): out with what it added, back with what it removed
			var b: Array = before if before is Array else []
			var a: Array = after if after is Array else []
			var cur: Array = (now as Array).duplicate(true) if now is Array else []
			var in_b := {}
			var in_a := {}
			for item: Variant in b:
				in_b[item] = true
			for item: Variant in a:
				in_a[item] = true
			for item: Variant in a:
				if not in_b.has(item):
					var at := cur.find(item)
					if at >= 0:
						cur.remove_at(at)
			for item: Variant in b:
				if not in_a.has(item) and not cur.has(item):
					cur.append(_copy(item))
			if cur.is_empty() and not (now is Array):
				terrain.editor_data.erase(key)
			else:
				terrain.editor_data[key] = cur
		elif typeof(now) == typeof(after) and now == after:
			if typeof(before) == TYPE_STRING and before == MISSING:
				terrain.editor_data.erase(key)
			else:
				terrain.editor_data[key] = _copy(before)
	if features_changed:
		features.rebuild()
	_edit_reverts = entry
	_edit_label = "Took back: " + str(entry.get("label", "edit"))
	_finish_edit()
	terrain.sync_fine()
	_load_draft()
	_message = "Took back \"%s\". Everything since stays." % str(entry.get("label", "edit"))
	_ui.sync()


func can_undo() -> bool: return not _undo.is_empty()
func can_redo() -> bool: return not _redo.is_empty()


func undo_edit() -> void:
	_finish_edit()
	if can_undo():
		_redo.append(_undo.pop_back())
		_restore_history(_redo[-1], false)


func redo_edit() -> void:
	_finish_edit()
	if can_redo():
		_undo.append(_redo.pop_back())
		_restore_history(_undo[-1], true)


## What one edit changed in the editor data, both ways: {key: [before, after]}, a value MISSING
## where the key wasn't there. A dictionary that stayed one (the smoothing marks: thousands of
## points, a build adds a few hundred) keeps only its changed entries: {key: [DICT, before, after]}.
## (100 steps of whole copies would be hundreds of MB on a big map.)
const MISSING := "@@undo:missing@@"
const DICT := "@@undo:dict@@"
const UNDO_STEPS := 100


## A list (objects, jumps) keeps the entries it has in common with the step before as the same
## ones, not copies (`lists`: key -> that step's list): maps have no limit on objects, and 100
## steps with every one of them twice would fill the memory. History entries are never changed.
var _undo_lists := {}

static func _data_diff(before: Dictionary, after: Dictionary, lists := {}) -> Dictionary:
	var out := {}
	for key: Variant in before.keys() + after.keys():
		if out.has(key):
			continue
		var b: Variant = before.get(key, MISSING)
		var a: Variant = after.get(key, MISSING)
		if typeof(a) == typeof(b) and a == b:
			continue
		if b is Dictionary and a is Dictionary:
			var bd := {}
			var ad := {}
			for k: Variant in (b as Dictionary).keys() + (a as Dictionary).keys():
				var bv: Variant = b.get(k, MISSING)
				var av: Variant = a.get(k, MISSING)
				if typeof(av) != typeof(bv) or av != bv:
					bd[k] = _copy(bv)
					ad[k] = _copy(av)
			out[key] = [DICT, bd, ad]
		elif b is Array or a is Array:
			var shared_b: Variant = _share_list(b, lists.get(key, [])) if b is Array else b
			var shared_a: Variant = _share_list(a, shared_b if b is Array else []) if a is Array else a
			if a is Array:
				lists[key] = shared_a
			out[key] = [shared_b, shared_a]
		else:
			out[key] = [_copy(b), _copy(a)]
	return out


## A copy of `list` that takes the entries equal to `with`'s, from the start and from the end,
## from there instead of copying them.
static func _share_list(list: Array, with: Array) -> Array:
	var out := list.duplicate()
	var n := list.size()
	var m := with.size()
	var a := 0
	while a < n and a < m and typeof(list[a]) == typeof(with[a]) and list[a] == with[a]:
		out[a] = with[a]
		a += 1
	var b := 0
	while b < n - a and b < m - a and typeof(list[n - 1 - b]) == typeof(with[m - 1 - b]) and list[n - 1 - b] == with[m - 1 - b]:
		out[n - 1 - b] = with[m - 1 - b]
		b += 1
	for i in range(a, n - b):
		out[i] = _copy(list[i])
	return out


static func _copy(v: Variant) -> Variant:
	return v.duplicate(true) if v is Array or v is Dictionary else v


func _restore_history(edit: Dictionary, redo: bool) -> void:
	sel.clear()
	if edit.has("reverts"):
		(edit["reverts"] as Dictionary)["reverted"] = redo
	terrain.restore_patch(edit.patch, redo)
	var changed := false
	# only the entries this edit changed go back: a collaborator's changes to the rest stay
	var diff: Dictionary = edit.data
	for key: Variant in diff:
		var d: Array = diff[key]
		changed = changed or str(key) in ["objects", "spawns", "race", TrailRecords.KEY]
		if d.size() == 3:
			var to: Dictionary = d[2] if redo else d[1]
			var cur: Dictionary = (terrain.editor_data.get(key, {}) as Dictionary).duplicate()
			for k: Variant in to:
				if typeof(to[k]) == TYPE_STRING and to[k] == MISSING:
					cur.erase(k)
				else:
					cur[k] = _copy(to[k])
			terrain.editor_data[key] = cur
			continue
		var v: Variant = d[1] if redo else d[0]
		if typeof(v) == TYPE_STRING and v == MISSING:
			terrain.editor_data.erase(key)
		else:
			terrain.editor_data[key] = _copy(v)
	if changed:
		features.rebuild()
	terrain.sync_fine()
	_load_draft()
	_dirty_preview = true
	_save_t = 0.75
	_message = "Redid edit." if redo else "Undid edit."
	_ui.sync()


func _flush_geometry() -> void:
	if terrain.has_dirty():
		terrain.rebuild_dirty()
	terrain.commit_collision()


const SNAP_EVERY := 300.0              # seconds between automatic snapshots while you build
var _snap_open := false                # this Workshop visit's "as it was" snapshot is taken
var _snap_last := 0.0


func save_now() -> void:
	_finish_edit()
	# snapshots (not in a build-together session: the map there is the group's, and yours is kept
	# aside by CoEdit): the map as it was before this visit's first save, then every few minutes
	var solo := not (CoEdit.instance and CoEdit.instance.in_session())
	if solo and not _snap_open:
		_snap_open = true
		if Terrain.take_snapshot("open"):
			_snap_last = Time.get_unix_time_from_system()
	var saved := terrain.save_edits()
	if saved and solo:
		Projects.touch(terrain.style)
	if saved and solo and Time.get_unix_time_from_system() - _snap_last >= SNAP_EVERY:
		if Terrain.take_snapshot("auto"):
			_snap_last = Time.get_unix_time_from_system()
	_save_t = -1.0 if saved else 4.0
	_message = "Terrain and features saved." if saved else "Save failed. The editor will retry."


func reset_map() -> void:
	_finish_edit()
	terrain.save_edits()
	Terrain.take_snapshot("reset")       # (a reset can be taken back from MAP > Snapshots)
	var tpl := str(terrain.editor_data.get(Terrain.TEMPLATE, ""))
	Terrain.clear_saved_edits()
	if tpl != "":
		Terrain._write_blank(terrain.style, {Terrain.TEMPLATE: tpl})     # a flat / hillside project stays one
	get_tree().reload_current_scene()


## The open project's thumbnail: what the Workshop camera sees now, small.
func capture_thumb() -> void:
	if cam == null or not is_instance_valid(cam):
		return
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 180)
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var c := Camera3D.new()
	c.fov = cam.fov
	c.far = cam.far
	vp.add_child(c)
	add_child(vp)                       # (shares this world)
	c.global_transform = cam.global_transform
	c.make_current()
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	if img and not img.is_empty():
		var st := terrain.style
		DirAccess.make_dir_recursive_absolute(Projects.DIR % Terrain.STYLE_KEYS[st])
		img.save_png(Projects.thumb_path(st, Projects.active_id(st)))


## MAP > Projects: open another of this world's maps (yours is saved and kept), or start a new one.
func open_project(id: String) -> void:
	await _leave_project()
	Projects.open(id)
	_reload_into_workshop(false)


func new_project(name: String, template: String) -> void:
	await _leave_project()
	Projects.create(name, template)
	_reload_into_workshop(true)


func duplicate_project(id: String) -> void:
	if id == Projects.active_id(terrain.style):
		save_now()
		await capture_thumb()
	Projects.duplicate_project(terrain.style, id)


func _leave_project() -> void:
	save_now()
	await capture_thumb()
	_save_t = -1.0


## Reloads the scene and comes back into the Workshop: where you were, or at a new map's start.
func _reload_into_workshop(at_start: bool) -> void:
	CoEdit.instance.resume = true
	CoEdit.instance.resume_at = focus
	CoEdit.instance.resume_dir = Vector3(-sin(yaw), 0, -cos(yaw))
	if at_start:
		CoEdit.instance.resume_at = Vector3(Terrain.SPAWN.x, 0.0, Terrain.SPAWN.y)
		CoEdit.instance.resume_dir = Vector3.FORWARD
	get_tree().reload_current_scene()


## MAP > Snapshots: put an older copy of this map back, and come back into the Workshop where you are.
func restore_snapshot(path: String) -> void:
	_finish_edit()
	terrain.save_edits()
	if not Terrain.restore_snapshot(path):
		_message = "Couldn't restore that snapshot."
		_ui.sync()
		return
	_save_t = -1.0
	_reload_into_workshop(false)


func clear_draft() -> void:
	if tool == Terrain.Tool.BLOCKS:
		if not blocks.is_empty():
			_begin_edit()
			blocks.clear()
			_finish_edit()
			_message = "Blocks cleared."
		return
	if not points.is_empty():
		_begin_edit()
		points.clear()
		_deck_banks.clear()
		selected_point = -1
		_finish_edit()


func next_point() -> void:
	if not points.is_empty():
		selected_point = (selected_point + 1) % points.size()
		_dirty_preview = true
		_ui.sync()


func remove_point() -> void:
	if tool == Terrain.Tool.BLOCKS:
		if not _block_target.is_empty():
			_begin_edit()
			var k: int = _block_target.index
			blocks.set_top(k, blocks.top(k) - _block_step())
			_finish_edit()
		return
	if selected_jump >= 0 and points.is_empty():
		_delete_jump()
		return
	if not points.is_empty():
		_begin_edit()
		var index := clampi(selected_point, 0, points.size() - 1)
		points.remove_at(index)
		if _draft_tool == Terrain.Tool.WOOD:
			_deck_banks.remove_at(index)
		selected_point = mini(selected_point, points.size() - 1)
		_finish_edit()


func can_build() -> bool:
	if tool == Terrain.Tool.BLOCKS:
		return not blocks.is_empty()
	return is_drafting() and draft_issue().is_empty()


## Keep the action hint and the actual build rules in sync.
func draft_issue() -> String:
	var n := points.size()
	var fixed := tool in [Terrain.Tool.JUMP, Terrain.Tool.LIP, Terrain.Tool.BERM] or (tool == Terrain.Tool.FREERIDE and _fr_two_click())
	var spacing := 3.0 if fixed else 1.0
	for i in range(1, n):
		if _flat(points[i]).distance_to(_flat(points[i - 1])) < spacing:
			return "Move points %d and %d at least %d m apart." % [i, i + 1, spacing]
	if tool == Terrain.Tool.JUMP and n < 3:
		return ["1/3   Place the approach.", "2/3   Place the lip at least 3 m ahead.", "3/3   Place a landing or use Fit Landing."][n]
	if tool == Terrain.Tool.BERM and n < 3:
		return ["1/3   Place the turn entry.", "2/3   Place the middle of the turn.", "3/3   Place the exit."][n]
	if tool == Terrain.Tool.LIP and n < 2:
		if _lip_brush():
			return "Drag from the approach to the lip."
		return "Place the approach." if n == 0 else "Place the lip at least 3 m ahead."
	if n < 2:
		return "Place the first point." if n == 0 else "Place the next point at least %d m away." % spacing
	return ""


func build_and_ride() -> void:
	if not is_drafting():
		return
	if not can_build():
		_message = draft_issue()
		return
	commit_draft()
	# A successful build consumes its draft and records the new run-in.
	if points.is_empty():
		test_last()


func _make_sketch() -> PackedVector3Array:
	match _draft_tool:
		Terrain.Tool.PATH:
			var line := Lines.trail(terrain, points, _field["depth"], int(_field["smoothing"]), _field["max_grade"] / 100.0)
			return _rollers(line) if float(_field["roller_h"]) > 0.0 else line
		Terrain.Tool.JUMP, Terrain.Tool.LIP:
			if _draft_tool == Terrain.Tool.LIP and int(_field["kicker"]) == 1 and points.size() >= 2:
				return Lines.spline(_kicker_anchors())
			return _dirt_line()
		Terrain.Tool.LINE:
			return Lines.trail(terrain, points, 0.0, 6, 0.0)
		Terrain.Tool.BERM:
			return _berm_line()
		Terrain.Tool.WOOD, Terrain.Tool.ROCKS:
			return Lines.spline(points)
		Terrain.Tool.FREERIDE:
			if _is_hip():
				return _dirt_line()
			return Shapes.centre(terrain, _fr_item())
	return PackedVector3Array()


## Rollers (day2video3): resample the trail every 0.5 m and add a smooth bump train
## (1 - cos) of `roller_h` every `roller_gap` metres, eased in and out over the first and last
## roller. build_corridor follows the line's y, so the built tread gets the same rollers.
func _rollers(line: PackedVector3Array) -> PackedVector3Array:
	if line.size() < 2:
		return line
	var amp: float = _field["roller_h"]
	var gap: float = maxf(float(_field["roller_gap"]), 2.0)
	var total := 0.0
	for i in range(1, line.size()):
		total += line[i - 1].distance_to(line[i])
	if total < gap:
		return line
	var out := PackedVector3Array()
	var seg := 1
	var seg_s := 0.0
	var s := 0.0
	while s <= total:
		while seg < line.size() - 1 and seg_s + line[seg - 1].distance_to(line[seg]) < s:
			seg_s += line[seg - 1].distance_to(line[seg])
			seg += 1
		var a := line[seg - 1]
		var b := line[seg]
		var p := a.lerp(b, clampf((s - seg_s) / maxf(a.distance_to(b), 0.001), 0.0, 1.0))
		var ease := smoothstep(0.0, gap, s) * smoothstep(0.0, gap, total - s)
		p.y += amp * 0.5 * (1.0 - cos(TAU * s / gap)) * ease
		out.append(p)
		s += 0.5
	if out[-1].distance_to(line[-1]) > 0.05:
		out.append(line[-1])
	else:
		out[-1] = line[-1]
	return out


## Dirt kicker (and, for a gap, its landing) the current draft would build.
func _dirt_items() -> Array:
	return _raw_dirt_items().map(_fine)


## Marks a jump to be built: exact shape at 25 cm, shoulders as steep as asked.
func _fine(item: Dictionary) -> Dictionary:
	item["fine"] = true
	item["side"] = float(_field["side"])
	if absf(float(_field["roll"])) > 0.01:
		item["roll"] = float(_field["roll"])
	return item


func _raw_dirt_items() -> Array:
	if points.size() < 2:
		return []
	var forward := (_flat(points[1]) - _flat(points[0])).normalized()
	var angle: float = _field["lip_angle"]
	if _is_hip():
		# kicker turned half the hip angle, landing set off along it and facing the full turn
		var turn := deg_to_rad(-float(_field["hip_angle"]))      # + = right
		var kick := forward.rotated(Vector3.UP, turn * 0.5)
		var lip := TerrainJumps.snap_point(points[1], true)
		var knuckle := TerrainJumps.snap_point(lip + kick * float(_field["hip_gap"]), true)
		knuckle.y = terrain.get_height(knuckle.x, knuckle.z)
		return [{"kind": "dirt", "role": "kicker", "point": lip, "forward": kick,
			"height": float(_field["rise"]), "angle": angle, "width": float(_field["width"]), "deck": 0.0},
			{"kind": "dirt", "role": "landing", "point": knuckle, "forward": forward.rotated(Vector3.UP, turn),
			"height": float(_field["rise"]) * 0.85, "angle": minf(angle + 4.0, 50.0),
			"width": float(_field["width"]) + 0.8, "deck": 1.5}]
	var items := [{"kind": "dirt", "role": "kicker", "point": TerrainJumps.snap_point(points[1], true), "forward": forward,
		"height": float(_field["rise"]), "angle": angle, "width": float(_field["width"]), "deck": float(_field["top"])}]
	if _draft_tool == Terrain.Tool.JUMP and points.size() >= 3:
		var land_dir := (_flat(points[2]) - _flat(points[1])).normalized()
		var knuckle := points[2]
		var shape := int(_field["gap_shape"])
		var rise := float(_field["rise"])
		var land := {"kind": "dirt", "role": "landing", "point": TerrainJumps.snap_point(knuckle, true), "forward": land_dir,
			"height": rise * 0.85, "angle": minf(angle + 4.0, 50.0), "width": float(_field["width"]) + 0.8, "deck": 1.5}
		match shape:
			1:   # tabletop: the top filled in from the lip to the knuckle, the landing meeting it
				land["height"] = rise
				land["deck"] = 0.5
			2:   # step-up: the landing higher than the lip
				land["height"] = rise * 1.7
				land["deck"] = 3.0
				land["angle"] = minf(angle, 40.0)
			3:   # step-down: the landing well below the lip, steeper
				land["height"] = maxf(rise * 0.3, 0.3)
				land["angle"] = minf(angle + 8.0, 55.0)
		if float(_field["fit_speed"]) > 0.0:
			# Fitting is in the takeoff direction. The landing's actual
			# height differs for a table, a gap, a step-up and a step-down.
			var fit := _fit_knuckle(items[0], forward, float(_field["fit_speed"]) / 3.6, land.height)
			if fit.is_finite():
				land.point = TerrainJumps.snap_point(fit, true)
				land.forward = forward
			else:
				land["fit_failed"] = true
		if shape == 1:
			# The two stamps add. Line up the falling and rising faces
			# so their combined height stays level across the table.
			var span := _flat(land.point - items[0].point).length()
			var back := tan(deg_to_rad(clampf(float(_field["side"]), TerrainJumps.BACK_SLOPE, 50.0)))
			items[0]["tabletop"] = true
			items[0].deck = maxf(0.35, span - land.deck - rise / back)
		items.append(land)
	return items


## One-shot placement using the previewed speed at the lip. Unlike a
## locked speed, the resulting third point is free to drag and undo.
func fit_landing() -> void:
	if tool != Terrain.Tool.JUMP or points.size() < 2:
		return
	var kicker: Dictionary = _dirt_items()[0]
	kicker.deck = float(_field["top"])
	var approach := _draft_start()
	var line := _trim_run_in(_dirt_line([kicker]), approach)
	var report := Prediction.predict(terrain, line, _field["run_in"], approach, _field["width"], true, true, [kicker])
	var shape := int(_field["gap_shape"])
	var height := float(_field["rise"]) * float([0.85, 1.0, 1.7, 0.3, 0.85][shape])
	if shape == 3:
		height = maxf(height, 0.3)
	for f: Dictionary in report.flights:
		var from: Vector3 = f.arc[0]
		if _flat(from - kicker.point).length() > 2.5:
			continue
		var distance := Prediction.fit_distance(terrain, from, kicker.forward, f.angle, f.launch_speed, height)
		if distance < 3.25:
			break
		var target := TerrainJumps.snap_point(from + kicker.forward * (distance * 0.94), true)
		if _flat(target - points[1]).length() < 3.0:
			break
		target.y = terrain.get_height(target.x, target.z)
		_begin_edit()
		_edit_label = "Fit landing"
		_field["fit_speed"] = 0.0
		points.resize(3)
		points[2] = target
		selected_point = 2
		_finish_edit()
		return
	_message = "No clear flight. Increase Run-in speed, lower the lip or move the approach back."


func _trim_run_in(line: PackedVector3Array, start: Dictionary) -> PackedVector3Array:
	var heading: Vector3 = start.heading
	var skip := 0
	while skip < line.size() - 2 and (line[skip] - start.point).dot(heading) < 0:
		skip += 1
	return line.slice(skip)


## Jump helper: where a lip ridden at `v` m/s lands (the knuckle a little short of the flight's
## end on flat ground: the landing's slope catches the rest).
func _fit_knuckle(kicker: Dictionary, dir: Vector3, v: float, height: float) -> Vector3:
	var lip: Vector3 = kicker.point
	lip.y = terrain.get_height(lip.x, lip.z) + float(kicker.height)
	var distance := Prediction.fit_distance(terrain, lip, dir, deg_to_rad(float(kicker.angle)), v, height)
	if distance < 3.25:
		return Vector3.INF
	var at := lip + dir * maxf(3.0, distance * 0.94)
	at.y = terrain.get_height(at.x, at.z)
	return at


## Road gap: a level gravel strip across the gap between the lip and the landing.
func _build_road(kicker: Dictionary, landing: Dictionary) -> void:
	var a: Vector3 = kicker.point
	var b: Vector3 = landing.point
	var mid := (a + b) * 0.5
	var f := _flat(b - a).normalized()
	var side := Vector3(-f.z, 0.0, f.x)
	var half := float(_field["width"]) * 0.5 + 6.0
	var h := terrain.get_height(mid.x, mid.z)
	var road := PackedVector3Array()
	for k in 13:
		var p := mid + side * lerpf(-half, half, k / 12.0)
		road.append(Vector3(p.x, h, p.z))
	var gap := _flat(b - a).length()
	terrain.build_corridor(road, clampf(gap - 4.0, 2.0, 5.0), 0.58, 0.0)


## Ride line over the draft's dirt shapes: run-in on the ground, the kicker profile, the gap on
## the ground and the landing, then a short run-out.
func _dirt_line(items := []) -> PackedVector3Array:
	if items.is_empty():
		items = _dirt_items()
	if items.is_empty():
		return points.duplicate()
	var line := PackedVector3Array()
	var first := TerrainJumps.line(terrain, items[0])
	var forward: Vector3 = items[0]["forward"]
	for i in range(8, 0, -1):
		var p := first[0] - forward * float(i)
		line.append(Vector3(p.x, terrain.get_height(p.x, p.z), p.z))
	line.append_array(first)
	var tail_dir := forward
	if items.size() > 1:
		var landing := TerrainJumps.line(terrain, items[1])
		# Sample overlapping profiles once, in riding order.
		var join: Vector3 = (items[0].point + items[1].point) * 0.5
		while line.size() > 2 and (line[-1] - join).dot(forward) > 0.0:
			line.resize(line.size() - 1)
		var skip := 0
		while skip < landing.size() - 1 and (landing[skip] - join).dot(items[1].forward) <= 0.0:
			skip += 1
		landing = landing.slice(skip)
		var a := line[-1]
		var b := landing[0]
		var steps := maxi(1, ceili(_flat(b).distance_to(_flat(a))))
		for i in range(1, steps):
			var p := a.lerp(b, float(i) / steps)
			line.append(Vector3(p.x, terrain.get_height(p.x, p.z), p.z))
		line.append_array(landing)
		tail_dir = items[1]["forward"]
	var end := line[-1]
	for i in range(1, 7):
		var p := end + tail_dir * float(i)
		line.append(Vector3(p.x, terrain.get_height(p.x, p.z), p.z))
	return line


func _berm_line() -> PackedVector3Array:
	var line := Lines.trail_curve(points, 0.5)
	for i in line.size():
		var p := line[i]
		line[i] = Vector3(p.x, terrain.get_height(p.x, p.z), p.z)
	return line


## +1 left-hand turn, -1 right-hand (sign used by Terrain.build_berm for the outside).
func _berm_turn() -> float:
	if points.size() < 3:
		return 1.0
	var a := Vector2(points[1].x - points[0].x, points[1].z - points[0].z)
	var b := Vector2(points[2].x - points[1].x, points[2].z - points[1].z)
	return -signf(a.cross(b)) if absf(a.cross(b)) > 0.001 else 1.0


func _update_ghost() -> void:
	if _ghost == null:
		_ghost = Node3D.new()
		add_child(_ghost)
	if active and _draft_tool in [Terrain.Tool.PATH, Terrain.Tool.BERM, Terrain.Tool.LINE] and tool == _draft_tool:
		_ground_ghost()
		return
	_ghost_key = ""
	_ground_analysis = {}
	for c in _ghost.get_children():
		c.queue_free()
	var shape_ghost := _draft_tool == Terrain.Tool.FREERIDE and not _is_hip()
	if not active or not (_draft_tool in [Terrain.Tool.LIP, Terrain.Tool.JUMP] or _is_hip() or shape_ghost) or (_draft_tool == Terrain.Tool.LIP and int(_field["kicker"]) == 1):
		return
	var ghost_mat := StandardMaterial3D.new()
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.albedo_color = Color(0.95, 0.62, 0.32, 0.55)
	ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	ghost_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ghost_mat.no_depth_test = false
	if shape_ghost:
		if points.size() < 2:
			return
		var mesh := Shapes.preview_mesh(terrain, _fr_item())
		if mesh:
			var smi := MeshInstance3D.new()
			smi.mesh = mesh
			smi.material_override = ghost_mat
			if fr_shape() in [Shapes.Shape.CHUTE, Shapes.Shape.BENCH]:
				# dug ground sits under today's surface: draw it through the ground, cool blue
				var cut_mat := ghost_mat.duplicate() as StandardMaterial3D
				cut_mat.no_depth_test = true
				cut_mat.albedo_color = Color(0.45, 0.7, 0.95, 0.45)
				smi.material_override = cut_mat
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_ghost.add_child(smi)
		if fr_shape() == Shapes.Shape.DROP and bool(_field["drop_landing"]):
			var lmi := MeshInstance3D.new()
			lmi.mesh = TerrainJumps.preview_mesh(terrain, _drop_landing())
			lmi.material_override = ghost_mat
			lmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_ghost.add_child(lmi)
		return
	# exactly the ground TerrainJumps.stamp will build (not a stand-in shape)
	var ghost_items := [_lip_item] if not _lip_item.is_empty() else _dirt_items()
	for item: Dictionary in ghost_items:
		var mi := MeshInstance3D.new()
		mi.mesh = TerrainJumps.preview_mesh(terrain, item)
		mi.material_override = ghost_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.add_child(mi)


var _ghost_key := ""
var _ground_analysis := {}

## Draw trail / Berm / Bank wall: rehearse the real build on the ground (Terrain.dry_run) and show
## the result see-through: new / raised ground warm, ground dug below today's surface blue.
## While a point is being dragged the polish pass is left out (it is the slow part).
func _ground_ghost() -> void:
	var polish := not _moving_point
	var key := "%d|%s|%s|%s|%s|%d" % [tool, str(points), str(_field), polish, terrain.editor_data.get("jumps", []).size(), terrain.edit_serial]
	if key == _ghost_key:
		return
	_ghost_key = key
	_ground_analysis = {}
	for c in _ghost.get_children():
		c.queue_free()
	if not can_build():
		return
	var line := _make_sketch()
	# Sample the actual cut, fill, banking and jump-line stamps before
	# dry_run restores the ground. No second build and no persistent dirt.
	var entry := _draft_start()
	var saved_recs := _line_recs
	_line_recs = []
	var build := func() -> void: _build_line_ground(line, polish)
	var patch := terrain.dry_run(build, func() -> void:
		for i in line.size():
			line[i].y = terrain.get_height(line[i].x, line[i].z)
		_ground_analysis = Prediction.predict(terrain, line, _field["run_in"], entry, _field["width"], false, false))
	_line_recs = saved_recs
	var meshes := terrain.patch_mesh(patch)
	var fill_mat := StandardMaterial3D.new()
	fill_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fill_mat.vertex_color_use_as_albedo = true
	fill_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var cut_mat := fill_mat.duplicate() as StandardMaterial3D
	cut_mat.no_depth_test = true
	for k in 2:
		if meshes[k] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[k]
		mi.material_override = fill_mat if k == 0 else cut_mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.add_child(mi)


func _kicker_anchors() -> PackedVector3Array:
	var rise: float = _field["rise"]
	var lip := points[1] + Vector3.UP * rise
	var middle := points[0].lerp(lip, 0.53) - Vector3.UP * (rise * 0.23)
	var anchors := PackedVector3Array([points[0] + Vector3.UP * 0.07, middle, lip])
	if float(_field["top"]) > 0.08:
		var direction := (_flat(lip) - _flat(points[0])).normalized()
		anchors.append(lip + direction * float(_field["top"]))
	return anchors


func _draft_start() -> Dictionary:
	var direction := (_flat(points[1]) - _flat(points[0])).normalized()
	var approach := 7.0 if _draft_tool in [Terrain.Tool.LIP, Terrain.Tool.JUMP] or _is_hip() else 2.0
	var entry := _run_in_entry()
	if float(_field["run_len"]) > 0.0 and not entry.is_empty():
		# the test (F6) starts at the far end of the run-in
		var e: Vector3 = entry["point"]
		var d: Vector3 = entry["dir"]
		return {"point": e - d * (float(_field["run_len"]) + 1.0), "heading": d}
	return {"point": points[0] - direction * approach, "heading": direction}


## Where a feature is ridden into, and the way in: {point, dir} (empty if there is no draft).
## Wooden features with blended ends start where the ramp down from the deck meets the ground.
func _run_in_entry() -> Dictionary:
	if points.size() < 2:
		return {}
	var a := points[0]
	var dir := (_flat(points[1]) - _flat(a)).normalized()
	if dir.length_squared() < 0.5:
		return {}
	if tool == Terrain.Tool.WOOD and bool(_field["blend_ends"]):
		var rise := a.y - terrain.get_height(a.x, a.z)
		if rise >= 0.15:
			a -= dir * clampf(rise * 4.5, 3.5, 27.0)          # (_build_deck_approach's length)
	a.y = terrain.get_height(a.x, a.z)
	return {"point": a, "dir": dir}


## Run-in length: a straight, packed run-in of that many metres leading into the feature, the
## ground along it evened out and eased into the terrain at its far end.
func _build_run_in() -> void:
	var length := float(_field["run_len"])
	var entry := _run_in_entry()
	if length < 1.0 or entry.is_empty():
		return
	var e: Vector3 = entry["point"]
	var d: Vector3 = entry["dir"]
	var path := PackedVector3Array()
	var n := ceili(length)
	for i in n + 1:
		var p := e - d * (length * (1.0 - float(i) / n))
		p.y = terrain.get_height(p.x, p.z)
		path.append(p)
	path = _even_heights(path, 4.0)
	# meet the feature's entry at its own height
	for i in path.size():
		var t := smoothstep(maxf(length - 4.0, 0.0), length, length * float(i) / n)
		path[i].y = lerpf(path[i].y, e.y, t)
	var width := float(_field["width"]) + 1.0
	terrain.build_corridor(path, width, _surface(), 0.0)
	if bool(_field["polish"]):
		terrain.polish_line(path, width, 1.0, _jump_points())


## Build the draft. The ground it moves is remembered as built (Terrain.SMOOTH): drawn and
## ridden as a smooth surface instead of 1 m flat triangles.
func commit_draft() -> void:
	terrain.mark_smooth = OS.get_environment("LOAM_NO_SMOOTH") != "1"     # (tests compare without)
	_commit_draft()
	terrain.mark_smooth = false
	terrain.sync_fine()


func _commit_draft() -> void:
	if tool == Terrain.Tool.BLOCKS:
		_bake_blocks()
		return
	if not can_build():
		if is_drafting():
			_message = draft_issue()
		return
	_finish_edit()
	_begin_edit()
	var built_note := ""
	# the run-in first: the feature is then built onto the end of it
	if tool in [Terrain.Tool.JUMP, Terrain.Tool.LIP, Terrain.Tool.BERM, Terrain.Tool.WOOD, Terrain.Tool.FREERIDE]:
		_build_run_in()
	var line := _make_sketch()
	var kicker := tool == Terrain.Tool.LIP and int(_field["kicker"]) == 1
	var dirt := tool == Terrain.Tool.JUMP or (tool == Terrain.Tool.LIP and not kicker) or _is_hip()
	if tool == Terrain.Tool.FREERIDE and not dirt:
		if fr_shape() == Shapes.Shape.DROP and bool(_field["drop_landing"]):
			# landing first: the drop deck is laid over it (max), never the other way round
			var recs: Array = terrain.editor_data.get("jumps", [])
			recs.append(TerrainJumps.stamp(terrain, _drop_landing(), _surface()))
			terrain.editor_data["jumps"] = recs
		Shapes.apply(terrain, _fr_item(), _surface())
	elif dirt:
		# pack and paint the run-in ground, then dig / pile the kicker (and landing) INTO the
		# terrain: afterwards it is plain ground that every brush can refine (TerrainJumps)
		var items := _dirt_items()
		var ground := line.duplicate()
		for i in ground.size():
			ground[i].y = terrain.get_height(ground[i].x, ground[i].z)
		if bool(_field["polish"]):
			ground = _even_heights(ground, 5.0)
		terrain.build_corridor(ground, float(_field["width"]) + 1.0, _surface(), 0.0)
		if bool(_field["polish"]):
			terrain.polish_line(ground, float(_field["width"]) + 1.0, 1.0, _jump_points())
		var recs: Array = terrain.editor_data.get("jumps", [])
		for item: Dictionary in items:
			recs.append(TerrainJumps.stamp(terrain, item, _surface()))
		terrain.editor_data["jumps"] = recs
		if tool == Terrain.Tool.JUMP and int(_field["gap_shape"]) == 4 and items.size() >= 2:
			_build_road(items[0], items[1])
	elif tool == Terrain.Tool.BERM and bool(_field["bowl"]):
		var fence := _build_line_ground(line, true)
		if bool(_field["fence"]) and fence.size() >= 2:
			var objects: Array = terrain.editor_data.get("objects", [])
			objects.append({"kind": "bankfence", "points": fence})
			terrain.editor_data["objects"] = objects
			features.rebuild()
	elif tool == Terrain.Tool.BERM:
		_build_line_ground(line, true)
	elif tool == Terrain.Tool.ROCKS:
		var objects: Array = terrain.editor_data.get("objects", [])
		objects.append({"kind": "garden", "style": int(_field["rock_kind"]), "points": points.duplicate(),
			"width": float(_field["width"]), "size": float(_field["rock_size"]), "density": float(_field["rock_density"]),
			"seed": randi() % 1000000})
		terrain.editor_data["objects"] = objects
		features.rebuild()
	elif tool == Terrain.Tool.WOOD or kicker:
		var objects: Array = terrain.editor_data.get("objects", [])
		var anchors := points.duplicate()
		var bank: float = _field["bank"]
		var style: int = _field["wood_style"]
		if kicker:
			anchors = _kicker_anchors()
			bank = 0.0
			style = 0
		elif style == 5 or style == 2:
			pass                             # a teeter-totter stands on its own pivot; a wallride is ridden onto from the side
		elif bool(_field["blend_ends"]):
			_build_deck_approach(anchors[0], _flat(anchors[0] - anchors[1]).normalized())
			if style != 4:                   # a drop deck ends in a sharp edge: you drop off it
				_build_deck_approach(anchors[-1], _flat(anchors[-1] - anchors[-2]).normalized())
		var point_banks := _deck_banks.duplicate() if not kicker else PackedFloat32Array()
		var width := float(_field["width"])
		if style == 3:
			width = 0.45                     # a skinny
		if style == 5:
			var a := anchors[0]
			var b := anchors[anchors.size() - 1]
			objects.append({"kind": "teeter", "points": PackedVector3Array([a, b]), "width": 0.6, "lift": float(_field["lift"])})
		else:
			objects.append({"kind": "wood", "points": anchors, "width": width, "bank": bank, "point_banks": point_banks,
				"style": style, "gap": float(_field["gap"]) * 0.01, "supports": _field["supports"]})
		terrain.editor_data["objects"] = objects
		features.rebuild()
	else:
		_line_recs = []
		var trail := tool == Terrain.Tool.PATH
		if trail:
			terrain.capture = {}           # (what the trail moves: so it can be taken out and relaid)
		_build_line_ground(line, true)
		if trail:
			var changes: Dictionary = terrain.capture
			terrain.capture = null
			var settings := {}
			for k: String in TrailRecords.DEFAULTS:
				settings[k] = _field[k]
			var id := TrailRecords.remember(terrain, points, settings, changes, line)
			built_note = "Built \"%s\". The Select tool (V) picks it again: name it, set its difficulty, drag its points." % TrailRecords.get_rec(terrain, id).name
		if tool == Terrain.Tool.LINE:
			var recs: Array = terrain.editor_data.get("jumps", [])
			recs.append_array(_line_recs)
			terrain.editor_data["jumps"] = recs
			if bool(_field["dress"]):
				_dress_line()
	last_start = _draft_start()
	terrain.editor_data["last_start"] = last_start
	if dirt:
		line = _trim_run_in(line, last_start)
	terrain.editor_data["last_line"] = line
	terrain.editor_data["last_line_is_deck"] = tool == Terrain.Tool.WOOD or kicker   # dirt jumps are ground now
	terrain.editor_data["last_line_width"] = _field["width"]
	points.clear()
	_deck_banks.clear()
	selected_point = -1
	_finish_edit()
	_message = built_note if built_note != "" else "Feature built. F6 tests the run-in."
	if built_note != "":
		features.rebuild()                 # (the trail's sign)


## The ground part of a Draw trail / Berm / Bank wall build (shared by Build and the preview,
## so the preview is exactly what Build makes). Returns the bank wall's deck line (fence).
func _build_line_ground(line: PackedVector3Array, polish: bool) -> PackedVector3Array:
	var fence := PackedVector3Array()
	if tool == Terrain.Tool.LINE:
		_build_jump_line(line, polish)
		return fence
	var reach := float(_field["width"])
	if tool == Terrain.Tool.BERM and bool(_field["bowl"]):
		fence = BankWall.build(terrain, line, float(_field["wall"]), _surface())
		reach = float(_field["wall"]) * 3.0 + 4.0
	elif tool == Terrain.Tool.BERM:
		terrain.build_berm(line, _field["width"], _field["wall"], _berm_turn(), _surface())
		reach = float(_field["width"]) + float(_field["wall"]) * 2.0
	else:
		terrain.build_corridor(line, _field["width"], _surface(), _field["berm"] if tool == Terrain.Tool.PATH else 0.0)
	if polish and bool(_field["polish"]) and tool in [Terrain.Tool.PATH, Terrain.Tool.BERM]:
		# a drawn trail's tread is its own (smoothed, rollered) profile already: iron the shoulders
		var tread := float(_field["width"]) if tool == Terrain.Tool.PATH else 0.0
		terrain.polish_line(line, reach, 1.0, _jump_points(), tread)
	return fence


# ------------------------------------------------------------------ jump line

var _line_recs: Array = []


## Where everything in a jump line goes: {"jumps": [[lip, forward, landing]], "berms": [[from, to]]
## (indices into the line), "asked"}. The bends (clicked points that turn more than 30 degrees) get
## berms; the jumps share out the straights between them by the room each one has.
func _line_plan(line: PackedVector3Array) -> Dictionary:
	var out := {"jumps": [], "berms": [], "asked": int(_field["line_jumps"])}
	if line.size() < 4:
		return out
	var s := PackedFloat32Array([0.0])
	for k in range(1, line.size()):
		s.append(s[k - 1] + _flat(line[k]).distance_to(_flat(line[k - 1])))
	var total := s[-1]
	var cuts: Array = []
	for k in range(1, points.size() - 1):
		var turn := rad_to_deg((_flat(points[k]) - _flat(points[k - 1])).angle_to(_flat(points[k + 1]) - _flat(points[k])))
		if turn < 30.0:
			continue
		var at := s[_nearest_point(points[k], line)]
		var half := clampf(turn / 90.0 * 8.0, 4.0, 13.0)
		cuts.append(Vector2(maxf(at - half, 1.0), minf(at + half, total - 1.0)))
	var runs: Array = []
	var from := 5.0                     # a little run-in before the first lip
	for c: Vector2 in cuts:
		out["berms"].append([_index_at(s, c.x), _index_at(s, c.y)])
		runs.append(Vector2(from, c.x))
		from = c.y
	runs.append(Vector2(from, total - 1.0))
	var h := float(_field["rise"])
	var ang := deg_to_rad(float(_field["lip_angle"]))
	var up := h / maxf(1.0 - cos(ang), 0.05) * sin(ang)
	var gap := float(_field["line_gap"])
	var each := up + gap + h * 0.9 / tan(deg_to_rad(_land_angle())) + 5.0
	var got := PackedInt32Array()
	got.resize(runs.size())
	for _n in int(out["asked"]):
		var best := -1
		var room := 0.0
		for r in runs.size():
			var left: float = runs[r].y - runs[r].x - each * (got[r] + 1)
			if left >= 0.0 and (best < 0 or left > room):
				best = r
				room = left
		if best < 0:
			break
		got[best] += 1
	for r in runs.size():
		for k in got[r]:
			var space: float = (runs[r].y - runs[r].x) / got[r]
			var lip: float = runs[r].x + space * k + (space - each) * 0.6 + up
			var a := line[_index_at(s, lip - 2.0)]
			var b := line[_index_at(s, lip + gap)]
			var f := (_flat(b) - _flat(a)).normalized()
			var p := line[_index_at(s, lip)]
			out["jumps"].append([p, f, p + f * gap])
	return out


func _land_angle() -> float:
	return clampf(float(_field["lip_angle"]) - 12.0, 24.0, 40.0)


static func _index_at(s: PackedFloat32Array, at: float) -> int:
	return clampi(s.bsearch(at), 0, s.size() - 1)


func _line_note() -> String:
	if points.size() < 2:
		return ""
	var plan := _line_plan(_make_sketch())
	var n: int = plan["jumps"].size()
	# climbing the face costs speed: what matters to a rider is how fast to come in
	var lip_v := Bike.flight_speed(float(_field["line_gap"]), 0.0, deg_to_rad(float(_field["lip_angle"])))
	var v := sqrt(lip_v * lip_v + 2.0 * 11.0 * float(_field["rise"])) * 3.6
	if n < int(plan["asked"]):
		return "Room for %d of %d jumps: make the route longer, or the gap or lip smaller. Ride in at ~%d km/h." % [n, plan["asked"], roundi(v)]
	return "%d jump%s, %d berm%s. Ride into each at ~%d km/h." % [n, "" if n == 1 else "s", plan["berms"].size(), "" if plan["berms"].size() == 1 else "s", roundi(v)]


func _build_jump_line(line: PackedVector3Array, polish: bool) -> void:
	var width := float(_field["width"])
	var plan := _line_plan(line)
	var ground := line.duplicate()
	if polish:
		ground = _even_heights(ground, 6.0)
	terrain.build_corridor(ground, width + 1.0, _surface(), 0.0)
	if polish and bool(_field["polish"]):
		terrain.polish_line(ground, width + 1.0, 1.0, _jump_points(), width + 1.0)
	for b: Array in plan["berms"]:
		var part := line.slice(b[0], int(b[1]) + 1)
		if part.size() >= 4:
			terrain.build_berm(part, width + 1.2, float(_field["wall"]), 1.0, _surface())
	var h := float(_field["rise"])
	for j: Array in plan["jumps"]:
		var lip := TerrainJumps.snap_point(j[0], true)
		var knuckle := TerrainJumps.snap_point(j[2], true)
		for item: Dictionary in [
				{"kind": "dirt", "role": "kicker", "point": lip, "forward": j[1], "height": h,
					"angle": float(_field["lip_angle"]), "width": width, "deck": 0.35},
				{"kind": "dirt", "role": "landing", "point": knuckle, "forward": j[1], "height": h * 0.9,
					"angle": _land_angle(), "width": width + 0.8, "deck": 0.8}]:
			item["point"].y = terrain.get_height(item["point"].x, item["point"].z)
			_line_recs.append(TerrainJumps.stamp(terrain, _fine(item), _surface()))


## Rope on stakes beside the landings, a table, white posts and a fallen trunk, as at a dug park.
func _dress_line() -> void:
	var objects: Array = terrain.editor_data.get("objects", [])
	var off := float(_field["width"]) * 0.5 + float(_field["rise"]) * 1.4 + 1.6
	var side := 1.0
	var n := 0
	for rec: Dictionary in _line_recs:
		if rec["role"] != "landing":
			continue
		var f: Vector3 = rec["forward"]
		var r := Vector3(-f.z, 0, f.x) * side
		var along := atan2(-f.x, -f.z)
		var add := func(type: int, p: Vector3, yaw_: float, size: float) -> void:
			p.y = terrain.get_height(p.x, p.z)
			if p.y > terrain.water_level + 0.3 and terrain.trail_surface(p) < 0.15:
				objects.append({"kind": "prop", "type": type, "point": p, "size": size, "yaw": yaw_})
		var at: Vector3 = rec["point"]
		add.call(5, at + r * off, along, 1.0)
		match n % 3:
			0: add.call(4, at - f * 2.0 - r * (off + 2.5), along + 0.5, 1.0)
			1: add.call(7, at + f * 5.0 - r * (off + 3.0), along + 1.1, 1.0)
			2: add.call(6, at - f * 3.0 - r * off, 0.0, 1.0)
		side = -side
		n += 1
	terrain.editor_data["objects"] = objects
	features.rebuild()


## Plants brush: what grows in each 2 m square under it (ForestCover.KEY).
func _paint_plants(hit: Vector3, reverse: bool) -> void:
	var plots: Dictionary = terrain.editor_data.get(ForestCover.KEY, {})
	var grow := int(_field["plant"]) + 1
	var r := maxf(radius, 1.0)
	var k := ceili(r / ForestCover.PLOT)
	for j in range(-k, k + 1):
		for i in range(-k, k + 1):
			var at := hit + Vector3(i, 0, j) * ForestCover.PLOT
			if absf(at.x) >= Terrain.HALF or absf(at.z) >= Terrain.HALF or Vector2(i, j).length() * ForestCover.PLOT > r:
				continue
			var plot := ForestCover.plot_at(at.x, at.z)
			if reverse:
				plots.erase(plot)
			else:
				plots[plot] = grow
	if plots.is_empty():
		terrain.editor_data.erase(ForestCover.KEY)
	else:
		terrain.editor_data[ForestCover.KEY] = plots
	_save_t = maxf(_save_t, 0.75)


## Heights along a line averaged over +-radius metres (by distance along it): a run-in laid on
## the raw ground copies every bump; this keeps its rise and fall but irons the bumps out.
static func _even_heights(line: PackedVector3Array, radius: float) -> PackedVector3Array:
	var n := line.size()
	if n < 3:
		return line
	var s := PackedFloat32Array([0.0])
	for k in range(1, n):
		s.append(s[k - 1] + Vector2(line[k].x - line[k - 1].x, line[k].z - line[k - 1].z).length())
	var out := line.duplicate()
	for k in n:
		var r := minf(radius, minf(s[k], s[n - 1] - s[k]))   # shrinks at the ends: they stay put
		var acc := 0.0
		var wsum := 0.0
		for q in n:
			var d := absf(s[q] - s[k])
			if d > r:
				continue
			var w := 1.0 - d / (r + 0.01)
			acc += line[q].y * w
			wsum += w
		out[k].y = acc / wsum if wsum > 0.0 else line[k].y
	return out


## Where jumps were built (polish leaves the ground around them alone).
func _jump_points() -> Array:
	var out := []
	for rec: Variant in terrain.editor_data.get("jumps", []):
		if rec is Dictionary and rec.has("point"):
			out.append(rec["point"])
	return out


## The ramp under a freeride drop: knuckle a little past the edge, about half the drop high.
func _drop_landing() -> Dictionary:
	var forward := (_flat(points[1]) - _flat(points[0])).normalized()
	var h := float(_field["fr_h"])
	var knuckle := TerrainJumps.snap_point(points[1] + forward * (1.0 + h * 0.45))
	knuckle.y = terrain.get_height(knuckle.x, knuckle.z)
	return {"kind": "dirt", "role": "landing", "fine": true, "side": float(_field["side"]), "point": knuckle, "forward": forward,
		"height": clampf(h * 0.5, 0.4, 4.0), "angle": 30.0, "width": float(_field["width"]) + 1.0, "deck": 0.0}


func _build_deck_approach(anchor: Vector3, outward: Vector3) -> void:
	var rise := anchor.y - terrain.get_height(anchor.x, anchor.z)
	if rise < 0.15:
		return
	var length := clampf(rise * 4.5, 3.5, 27.0)
	var path := PackedVector3Array()
	for i in range(ceili(length) + 1):
		var t := minf(i / length, 1.0)
		var p := anchor + outward * (length * t)
		p.y = lerpf(anchor.y - 0.12, terrain.get_height(p.x, p.z), smoothstep(0.0, 1.0, t))
		path.append(p)
	terrain.build_corridor(path, _field["width"], 1.0, 0.0)


## Insert at the cursor between the nearest pair of trail anchors.
## The normal press/release transaction makes the change a single undo.
func _insert_trail_point(hit: Vector3) -> void:
	if points.size() >= MAX_TRAIL_POINTS:
		_message = "Draft is full. Drag a point or build this trail."
		return
	var best := INF
	var index := -1
	for i in range(1, points.size()):
		var near := Geometry3D.get_closest_point_to_segment(_flat(hit), _flat(points[i-1]), _flat(points[i]))
		var d := near.distance_squared_to(_flat(hit))
		if d < best:
			index = i
			best = d
	if index < 1:
		return
	for j in [index-1, index]:
		if _flat(hit - points[j]).length() < 1.0:
			_message = "Insert at least 1 m from the points on either side."
			return
	points.insert(index, hit)
	selected_point = index
	_edit_label = "Insert trail point"
	_dirty_preview = true
	_ui.sync()


func _set_point(hit: Vector3) -> void:
	var nearest := _nearest_point(hit, points)
	if nearest >= 0 and _flat(points[nearest]).distance_to(_flat(hit)) < 1.8:
		selected_point = nearest
		_moving_point = true
		_grab_aim = hit
		_grab_point = points[nearest]
		_ui.sync()
		return
	var maximum := 40
	if tool == Terrain.Tool.PATH:
		maximum = MAX_TRAIL_POINTS
	elif tool in [Terrain.Tool.JUMP, Terrain.Tool.BERM]:
		maximum = 3
	elif tool == Terrain.Tool.LIP or (tool == Terrain.Tool.FREERIDE and _fr_two_click()):
		maximum = 2
	elif tool == Terrain.Tool.WOOD:
		maximum = 16
	if points.size() >= maximum:
		_message = "Draft is full. Drag a point or build this feature."
		return
	if not points.is_empty() and _flat(points[-1]).distance_to(_flat(hit)) > 110.0:
		_message = "Place an intermediate point to span this distance."
		return
	if tool == Terrain.Tool.WOOD:
		hit.y += float(_field["lift"])
		_deck_banks.append(0.0)
	points.append(hit)
	selected_point = points.size() - 1
	_dirty_preview = true
	_ui.sync()


func _nearest_point(at: Vector3, candidates: PackedVector3Array) -> int:
	var best := INF
	var index := -1
	for i in candidates.size():
		var distance := _flat(at).distance_squared_to(_flat(candidates[i]))
		if distance < best:
			best = distance
			index = i
	return index


func _place_object(hit: Vector3, reverse: bool) -> void:
	var key := "spawns" if tool == Terrain.Tool.SPAWN else "objects"
	var items: Array = terrain.editor_data.get(key, [])
	if reverse:
		var index := -1
		var best := 7.0
		for i in items.size():
			var item: Dictionary = items[i]
			var candidates: PackedVector3Array = item["points"] if item.has("points") else PackedVector3Array([item["point"]])
			var nearest := _nearest_point(hit, candidates)
			if nearest >= 0:
				var distance := _flat(hit).distance_to(_flat(candidates[nearest]))
				if distance < best:
					best = distance
					index = i
		if index < 0:
			return
		items.remove_at(index)
	elif tool == Terrain.Tool.SPAWN:
		# a start flag remembers the run-in speed it was placed with (the field resets every
		# session). Clicking an existing flag re-aims it and updates its speed instead.
		var heading := Vector3(-sin(yaw), 0.0, -cos(yaw))
		var near := -1
		var best := 3.0
		for i in items.size():
			var d := _flat(hit).distance_to(_flat(items[i]["point"]))
			if d < best:
				best = d
				near = i
		if near >= 0:
			var it: Dictionary = (items[near] as Dictionary).duplicate()
			it["heading"] = heading
			it["speed"] = float(_field["run_in"])
			it["name"] = start_name(items, near)
			items[near] = it
			_message = "%s re-aimed: %.0f km/h run-in." % [it["name"], it["speed"]]
		else:
			var n := 1
			var used := {}
			for i in items.size():
				used[start_name(items, i)] = true
			while used.has("Start %d" % n):
				n += 1
			items.append({"point": hit, "heading": heading, "speed": float(_field["run_in"]), "name": "Start %d" % n})
			_message = "Placed Start %d." % n
	else:
		items.append({"kind": "prop", "type": _field["prop_type"], "point": hit,
			"size": _field["scale"], "yaw": yaw + deg_to_rad(_field["rotation"])})
	terrain.editor_data[key] = items
	features.rebuild()


func _gate_help() -> String:
	var race: Dictionary = terrain.editor_data.get("race", {})
	var what: String = ["start", "checkpoint", "finish"][clampi(int(_field["gate"]), 0, 2)]
	var status := "Track: start %s, %d checkpoints, finish %s." % [
		"placed" if race.has("start") else "not placed", race.get("checkpoints", []).size(), "placed" if race.has("finish") else "not placed"]
	return "Click to place the %s, facing the way riders go (the camera's direction). Shift or LT removes the nearest gate. %s" % [what, status]


## Race gates live in editor_data["race"]: {start, checkpoints: [...], finish}, each
## {point, heading, width}. Start and finish are unique (placing one moves it).
func _place_gate(hit: Vector3, reverse: bool) -> void:
	var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
	var checkpoints: Array = race.get("checkpoints", [])
	if reverse:
		var best := 10.0
		var which := ""
		var index := -1
		for key in ["start", "finish"]:
			if race.has(key) and _flat(race[key].point).distance_to(_flat(hit)) < best:
				best = _flat(race[key].point).distance_to(_flat(hit))
				which = key
		for i in checkpoints.size():
			var d := _flat(checkpoints[i].point).distance_to(_flat(hit))
			if d < best:
				best = d
				which = "checkpoint"
				index = i
		if which == "":
			return
		if which == "checkpoint":
			checkpoints.remove_at(index)
		else:
			race.erase(which)
		_message = "Removed the %s." % which
	else:
		var gate := {"point": hit, "heading": Vector3(-sin(yaw), 0.0, -cos(yaw)), "width": float(_field["gate_width"])}
		match int(_field["gate"]):
			0:
				race["start"] = gate
				_message = "Start gate placed."
			1:
				checkpoints.append(gate)
				_message = "Checkpoint %d placed (ride them in this order)." % checkpoints.size()
			_:
				race["finish"] = gate
				_message = "Finish line placed."
	race["checkpoints"] = checkpoints
	if not race.has("start") or not race.has("finish"):
		_message += "  Add a %s to make RACE available on this map." % ("start" if not race.has("start") else "finish")
	else:
		_message += "  RACE is on for this map (main menu or pause menu)."
	terrain.editor_data["race"] = race
	features.rebuild()


# ------------------------------------------------------------------ delete tool

const DELETE_REACH := 8.0
var _del_sig := ""
var _del_said := 0               # msec: when "Deleted the ..." was shown (kept up a moment)


## What a Delete click at `at` would take: the map's own scenery under the pointer (key
## "scenery": {id, name, src, item}) or the placed thing nearest `at` (within DELETE_REACH):
## {key, index, name, points}, key "objects", "spawns" or a race gate ("start", "finish",
## "checkpoint"). {} when there's nothing.
func _delete_target(at: Vector3) -> Dictionary:
	var placed := _placed_target(at)
	var scen := _scenery_target(at)
	if scen.is_empty() or placed.is_empty():
		return placed if scen.is_empty() else scen
	# the pointer right on a rock or a plant beats a placed thing a metre or more away (a placed
	# thing the pointer is right on has d under 1: whichever of the two is nearer along the ray)
	if float(placed.d) < 1.0 and float(scen.miss) <= 0.0:
		return placed if float(placed.d) * 1000.0 < float(scen.t) else scen
	return scen if float(scen.miss) <= 0.0 and float(placed.d) > 1.0 else placed


var _scen_key := []
var _scen_cache := {}


## The map's own scenery piece on the pointer's ray (SceneryPick), or {}.
func _scenery_target(at: Vector3) -> Dictionary:
	if _ray_from == Vector3.INF:
		return {}
	var key := [_ray_from.snapped(Vector3.ONE * 0.005), _ray_dir.snapped(Vector3.ONE * 0.0002),
			(terrain.editor_data.get(SceneryPick.KEY, []) as Array).hash(), terrain.edit_serial]
	if key == _scen_key:
		return _scen_cache
	_scen_key = key
	var reach := _ray_from.distance_to(at) + 0.3
	var cands: Array = []
	for n in get_tree().get_nodes_in_group(SceneryPick.GROUP):
		if n.is_inside_tree() and (n as Node3D).is_visible_in_tree():
			n.pick(_ray_from, _ray_dir, reach, cands)
	# a piece deleted this frame may not be hidden yet (the scenery catches up in its _process)
	var removed: Array = terrain.editor_data.get(SceneryPick.KEY, [])
	if not removed.is_empty():
		cands = cands.filter(func(c: Dictionary) -> bool: return not removed.has(c.id))
	var found := SceneryPick.resolve(cands, _ray_from, _ray_dir, reach)
	if not found.is_empty():
		var p: Vector2 = found.item["p"]
		found["key"] = "scenery"
		found["points"] = PackedVector3Array([Vector3(p.x, terrain.get_height(p.x, p.y), p.y)])
	_scen_cache = found
	return found


func _placed_target(at: Vector3) -> Dictionary:
	var found := {"d": DELETE_REACH, "out": {}}      # lambdas copy locals: keep the best in a dictionary
	var consider := func(key: String, index: int, name: String, pts: PackedVector3Array) -> void:
		var d := INF
		for i in pts.size():
			d = minf(d, _flat(at).distance_to(_flat(pts[i])))
			if i > 0:
				d = minf(d, _seg_dist(_flat(at), _flat(pts[i - 1]), _flat(pts[i])))
		# the pointer on the thing itself (a flag pole, a gate's post or banner) wins wherever the
		# ground behind it is: the nearer along the ray, the better
		var ray_t := _ray_hits_item(key, index)
		if ray_t < INF:
			d = minf(d, 0.001 * ray_t)
		if d < float(found.d):
			found.d = d
			found.out = {"key": key, "index": index, "name": name, "points": pts, "d": d}
	var objects: Array = terrain.editor_data.get("objects", [])
	for i in features.near(at, DELETE_REACH, _ray_from, _ray_dir):
		if i >= objects.size():
			break
		var item: Dictionary = objects[i]
		var pts: PackedVector3Array = item["points"] if item.has("points") else PackedVector3Array([item.get("point", Vector3.INF)])
		var name := "object"
		match item.get("kind", ""):
			"prop": name = String(Features.PROP_NAMES[clampi(int(item.get("type", 0)), 0, Features.PROP_NAMES.size() - 1)]).to_lower()
			"wood": name = "North Shore section"
			"dirt": name = "landing" if item.get("role", "kicker") == "landing" else "kicker"
			"bankfence": name = "bank fence"
		consider.call("objects", i, name, pts)
	var spawns: Array = terrain.editor_data.get("spawns", [])
	for i in spawns.size():
		consider.call("spawns", i, "start flag \"%s\"" % start_name(spawns, i), PackedVector3Array([spawns[i]["point"]]))
	var race: Dictionary = terrain.editor_data.get("race", {})
	for key in ["start", "finish"]:
		if race.has(key):
			consider.call(key, 0, "race %s" % key, _gate_span(race[key]))
	var cps: Array = race.get("checkpoints", [])
	for i in cps.size():
		consider.call("checkpoint", i, "checkpoint %d" % (i + 1), _gate_span(cps[i]))
	return found.out


## A race gate as its line from post to post (it can be 16 m wide: the middle is empty air).
static func _gate_span(g: Dictionary) -> PackedVector3Array:
	var p: Vector3 = g.get("point", Vector3.ZERO)
	var h: Vector3 = g.get("heading", Vector3.FORWARD)
	var side := Vector3(-h.z, 0.0, h.x).normalized() * float(g.get("width", 8.0)) * 0.5
	return PackedVector3Array([p - side, p, p + side])


## How far along the pointer's ray it first meets one of the item's drawn parts (INF: misses).
func _ray_hits_item(key: String, index: int) -> float:
	if _ray_from == Vector3.INF:
		return INF
	var best := INF
	for g: GeometryInstance3D in features.nodes_for(key, index):
		if not g.is_visible_in_tree():
			continue
		var inv := g.global_transform.affine_inverse()
		var box := g.get_aabb().grow(0.12)
		var hit: Variant = box.intersects_ray(inv * _ray_from, inv.basis * _ray_dir)
		if hit != null:
			best = minf(best, _ray_from.distance_to(g.global_transform * (hit as Vector3)))
	return best


func _seg_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((p - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _delete_at(hit: Vector3) -> void:
	var t := _delete_target(hit)
	if t.is_empty():
		_message = "Nothing here to delete."
		_ui.sync()
		return
	var key: String = t.key
	if key == "scenery":
		var removed: Array = (terrain.editor_data.get(SceneryPick.KEY, []) as Array).duplicate()
		if not removed.has(t.id):
			removed.append(t.id)
		terrain.editor_data[SceneryPick.KEY] = removed
		_del_said = Time.get_ticks_msec()
		_message = "Deleted the %s (Ctrl+Z brings it back)." % t.name
		_set_highlight({})
		_ui.sync()
		return
	if key in ["objects", "spawns"]:
		var items: Array = (terrain.editor_data.get(key, []) as Array).duplicate()
		if key == "spawns":
			# the other flags keep their names (numbered ones get theirs written in first)
			for k in items.size():
				var it: Dictionary = (items[k] as Dictionary).duplicate()
				it["name"] = start_name(items, k)
				items[k] = it
		items.remove_at(int(t.index))
		terrain.editor_data[key] = items
	else:
		var race: Dictionary = terrain.editor_data.get("race", {}).duplicate(true)
		if key == "checkpoint":
			(race["checkpoints"] as Array).remove_at(int(t.index))
		else:
			race.erase(key)
		terrain.editor_data["race"] = race
	features.rebuild()
	_del_said = Time.get_ticks_msec()
	_message = "Deleted the %s (Ctrl+Z brings it back)." % t.name
	_ui.sync()


static func _item_sig(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	return str(t.id) if t.key == "scenery" else "%s:%s" % [t.key, t.index]


var _hl_sig := ""
var _hl_rev := -1                    # features.revision it was put on at
var _hl_nodes: Array = []            # placed parts wearing the outline as material_overlay
var _hl_piece: MeshInstance3D        # a copy of the scenery piece, drawn as the outline


## Outlines what Delete points at (t from _delete_target; {} clears it).
func _set_highlight(t: Dictionary) -> void:
	var sig := _item_sig(t)
	if sig == _hl_sig and _hl_rev == features.revision and _hl_nodes.all(func(n: Variant) -> bool: return is_instance_valid(n)):
		return
	_hl_sig = sig
	_hl_rev = features.revision
	for n: Variant in _hl_nodes:
		if is_instance_valid(n):
			(n as GeometryInstance3D).material_overlay = null
	_hl_nodes.clear()
	if _hl_piece != null:
		_hl_piece.visible = false
	if t.is_empty():
		return
	if t.key == "scenery":
		if _hl_piece == null:
			_hl_piece = MeshInstance3D.new()
			_hl_piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_hl_piece.material_override = SceneryPick.highlight_material()
			add_child(_hl_piece)
		_hl_piece.mesh = SceneryPick.outline_mesh(t.src.item_geo(t.item))
		_hl_piece.visible = _hl_piece.mesh != null
		return
	for n: Variant in features.nodes_for(t.key, int(t.index)):
		(n as GeometryInstance3D).material_overlay = SceneryPick.highlight_material()
		_hl_nodes.append(n)


## Delete tool cursor: a red outline (and a ring) on what a click would delete.
func _draw_delete_cursor() -> void:
	_brush_im.clear_surfaces()
	_cursor_point = Vector3.INF
	var t := _delete_target(_hit) if _hit != null else {}
	_set_highlight(t)
	var sig := _item_sig(t)
	if sig != _del_sig and Time.get_ticks_msec() - _del_said > 1800:
		_del_sig = sig
		_message = ("Click to delete the %s." % t.name) if not t.is_empty() else "Point at something to delete it."
		_ui.sync()
	if t.is_empty():
		if _hit != null:
			_ring(_hit, 0.6, Color(1, 1, 1, 0.5))
		return
	if t.key == "scenery":
		return                       # the outline is enough
	var red := Color("#ff4a3d")
	var pts: PackedVector3Array = t.points
	for p: Vector3 in pts:
		_ring(p, 1.6 if pts.size() == 1 else 0.9, red)
	for i in range(1, pts.size()):
		var a := pts[i - 1]
		var b := pts[i]
		var steps := clampi(int(a.distance_to(b) / 0.8), 1, 200)
		for k in steps:
			if k % 2 == 0:
				var p := a.lerp(b, (k + 0.5) / steps)
				_disc(Vector3(p.x, terrain.get_height(p.x, p.z), p.z), 0.18, red)


## Restore brush: the map's own pieces deleted under it come back (SceneryPick ids).
func _restore_scenery(hit: Vector3) -> void:
	var removed: Array = terrain.editor_data.get(SceneryPick.KEY, [])
	if removed.is_empty():
		return
	var keep := removed.filter(func(id: Variant) -> bool:
		var p := SceneryPick.id_point(str(id))
		return p == Vector2.INF or p.distance_to(Vector2(hit.x, hit.z)) > radius)
	if keep.size() == removed.size():
		return
	if keep.is_empty():
		terrain.editor_data.erase(SceneryPick.KEY)
	else:
		terrain.editor_data[SceneryPick.KEY] = keep


func _clear_props(hit: Vector3) -> void:
	var items: Array = terrain.editor_data.get("objects", [])
	var remaining := items.filter(func(item: Dictionary) -> bool:
		return item.kind != "prop" or _flat(item.point).distance_to(_flat(hit)) > radius)
	if remaining.size() != items.size():
		terrain.editor_data["objects"] = remaining
		features.rebuild()


# ------------------------------------------------------------------ built jumps / lip brush

func _jump_tool() -> bool:
	return tool in [Terrain.Tool.LIP, Terrain.Tool.JUMP] and not (tool == Terrain.Tool.LIP and int(_field["kicker"]) == 1)


func _lip_brush() -> bool:
	return tool == Terrain.Tool.LIP and int(_field["kicker"]) == 0 and bool(_field["lip_drag"])


func _jumps() -> Array:
	return terrain.editor_data.get("jumps", [])


func _selected_rec() -> Dictionary:
	var recs := _jumps()
	return recs[selected_jump] if selected_jump >= 0 and selected_jump < recs.size() else {}


## Picks the built jump whose lip / knuckle handle is within 2.5 m of `at`.
func _pick_jump(at: Vector3) -> bool:
	var best := -1
	var best_d := 2.5
	var recs := _jumps()
	for i in recs.size():
		var d := _flat(recs[i]["point"]).distance_to(_flat(at))
		if d < best_d:
			best_d = d
			best = i
	if best < 0:
		return false
	selected_jump = best
	_moving_jump = true
	_grab_aim = at
	_jump_grab_point = recs[best]["point"]
	var rec: Dictionary = recs[best]
	_message = "%s selected: %.1f m, %.0f°. Drag to move, change the values, Backspace removes." % [
		"Lip" if rec["role"] == "kicker" else "Landing", rec["height"], rec["asked"]]
	_dirty_preview = true
	_ui.sync()
	return true


## Swaps a built jump for an edited copy: its old shape comes off, the new one goes on.
func _replace_jump(index: int, rec: Dictionary) -> void:
	var recs := _jumps()
	TerrainJumps.apply(terrain, recs[index], -1.0, -1.0)
	TerrainJumps.apply(terrain, rec, 1.0, _surface())
	recs[index] = rec
	terrain.editor_data["jumps"] = recs
	_dirty_preview = true


func _edit_jump(key: String, value: Variant) -> void:
	var rec := _selected_rec().duplicate()
	match key:
		"rise": rec["height"] = clampf(float(value), 0.25, 8.0)
		"lip_angle":
			rec["asked"] = float(value)
			TerrainJumps.relevel(rec)
		"top": rec["deck"] = maxf(float(value), 0.0)
		"width": rec["width"] = float(value)
		"side":
			rec["side"] = float(value)
			rec["fine"] = true
		"roll":
			rec["roll"] = clampf(float(value), -TerrainJumps.ROLL_MAX, TerrainJumps.ROLL_MAX)
			rec["fine"] = true
	_begin_edit()
	_replace_jump(selected_jump, rec)
	_finish_edit()
	_message = "Jump: %.1f m, %.0f°, top %.2f m, %.1f m wide." % [rec["height"], rec["asked"], rec.get("deck", 0.0), rec["width"]]
	_ui.sync()


func _drag_jump(hit: Vector3) -> void:
	var rec := _selected_rec().duplicate()
	if rec.is_empty():
		return
	var fine: bool = rec.get("fine", false)
	var to := TerrainJumps.snap_point(_jump_grab_point + _flat(hit - _grab_aim), fine)
	if _flat(to).distance_to(_flat(rec["point"])) < (0.2 if fine else 0.5):
		return
	rec["point"] = to
	_replace_jump(selected_jump, rec)


func _delete_jump() -> void:
	var recs := _jumps()
	_begin_edit()
	TerrainJumps.apply(terrain, recs[selected_jump], -1.0, -1.0)
	recs.remove_at(selected_jump)
	terrain.editor_data["jumps"] = recs
	selected_jump = -1
	_finish_edit()
	_message = "Jump removed."
	_dirty_preview = true
	_ui.sync()


## Gap jump draft: the take-off speed that lands on the knuckle, from the lip angle, the gap
## and the height difference (Bike.flight_speed: the bike's own gravity in the air).
func _gap_speed_text() -> String:
	var items := _dirt_items()
	if items.size() < 2:
		return "Click the landing knuckle."
	if items[1].get("fit_failed", false):
		return "No room to fit at that speed. Using your placed landing. Raise lip speed or reduce the rise."
	var lip: Vector3 = items[0]["point"]
	var knuckle: Vector3 = items[1]["point"]
	var lip_y := terrain.get_height(lip.x, lip.z) + float(items[0]["height"])
	var knuckle_y := terrain.get_height(knuckle.x, knuckle.z) + float(items[1]["height"])
	var d := _flat(knuckle - lip).length()
	var dh := knuckle_y - lip_y
	var th := deg_to_rad(float(items[0]["angle"]))
	var lip_v := Bike.flight_speed(d, dh, th)
	if is_inf(lip_v):
		return "Too steep a step up for this lip angle: lower the landing or steepen the lip."
	var v := lip_v * 3.6
	var note := "  (flat-ground pedalling tops out near 30 km/h: you'll need a drop-in)" if v > 30.0 else ""
	return "Needs ~%d km/h at the lip to reach the knuckle (%.1f m gap).%s" % [roundi(v), d, note]


## Lip brush: the kicker the current drag would build (transition from the press point to here).
func _drag_lip(hit: Vector3) -> void:
	var run := _flat(hit - _lip_from)
	var length := run.length()
	if length < 1.0:
		_lip_item = {}
		_update_ghost()
		return
	var ang := deg_to_rad(clampf(float(_field["lip_angle"]), 8.0, 65.0))
	var height := clampf(length * tan(ang * 0.5), 0.3, 8.0)
	_lip_item = {"kind": "dirt", "role": "kicker", "fine": true, "side": float(_field["side"]), "roll": float(_field["roll"]), "point": TerrainJumps.snap_point(hit, true), "forward": run / length,
		"height": height, "angle": float(_field["lip_angle"]), "width": float(_field["width"]), "deck": float(_field["top"])}
	_message = "Lip %.1f m high at %.0f° (%.1f m transition). Release to shape it." % [height, _field["lip_angle"], length]
	_update_ghost()


func _release_lip() -> void:
	if not _lip_item.is_empty():
		var recs := _jumps()
		recs.append(TerrainJumps.stamp(terrain, _lip_item, _surface()))
		terrain.editor_data["jumps"] = recs
		_field["rise"] = _lip_item["height"]
		selected_jump = recs.size() - 1
		_message = "Lip shaped: %.1f m. It's ground now: brush it, or grab its handle to change it." % _lip_item["height"]
	_lip_item = {}
	_lip_from = Vector3.INF
	_update_ghost()
	_dirty_preview = true
	_ui.sync()


func _flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)


## Tab / the panel's Camera button: orbit -> fly -> top -> walk -> orbit.
func switch_camera() -> void:
	set_camera_mode((int(cam_mode) + 1) % Cam.size())


func camera_name() -> String:
	return CAM_NAMES[cam_mode]


## Each switch keeps the view where it is: free-look modes start at the current camera
## position, orbit / top pivot round whatever the camera is looking at.
func set_camera_mode(m: int) -> void:
	m = clampi(m, 0, Cam.size() - 1)
	if m == cam_mode:
		return
	var was_free := fly
	var free := m == Cam.FLY or m == Cam.WALK
	if free and not was_free:
		_fly_pos = cam.global_position
		if cam_mode == Cam.TOP:
			pitch = deg_to_rad(40.0)
	elif not free and was_free:
		var look := _look_dir()
		var hit: Variant = terrain.raycast(_fly_pos, look, 300.0)
		var target: Vector3 = hit if hit != null else _fly_pos + look * 30.0
		target.y = terrain.get_height(target.x, target.z)
		dist = clampf(_fly_pos.distance_to(target), 4.0, 260.0)
		focus = target
		if cam_mode == Cam.WALK:
			# from eye height: step back up to a working view of the same spot
			dist = maxf(dist, 22.0)
			pitch = maxf(pitch, deg_to_rad(40.0))
	if m == Cam.TOP:
		if cam_mode == Cam.ORBIT:
			_orbit_pitch = pitch
		pitch = deg_to_rad(89.5)
		dist = maxf(dist, 30.0)
	elif m == Cam.ORBIT:
		pitch = clampf(_orbit_pitch if cam_mode == Cam.TOP else pitch, deg_to_rad(5.0), deg_to_rad(88.0))
	elif m == Cam.WALK:
		pitch = deg_to_rad(8.0)       # eye level, looking a little down the trail
		_fly_pos.y = terrain.get_height(_fly_pos.x, _fly_pos.z) + EYE_H
	cam_mode = m as Cam
	fly = free
	_panning = false
	_message = "Camera: %s  (Tab: next)" % CAM_NAMES[cam_mode]
	_ui.sync()


## Kept for callers of the old two-mode switch.
func _set_fly(on: bool) -> void:
	set_camera_mode(Cam.FLY if on else Cam.ORBIT)


func _look_dir() -> Vector3:
	var heading := Vector3(-sin(yaw), 0, -cos(yaw))
	return (heading * cos(pitch) + Vector3.DOWN * sin(pitch)).normalized()


func apply_camera_settings(settings: Dictionary) -> void:
	fly_speed = float(settings.get("ed_fly_speed", fly_speed))
	look_sensitivity = float(settings.get("ed_look_sens", look_sensitivity))
	invert_look = bool(settings.get("ed_invert", invert_look))
	start_in_fly = bool(settings.get("ed_start_fly", start_in_fly))
	if cam:
		cam.fov = float(settings.get("ed_fov", cam.fov))


func slope_angle(point: Vector3) -> float:
	var gx := terrain.get_height(point.x + 1.0, point.z) - terrain.get_height(point.x - 1.0, point.z)
	var gz := terrain.get_height(point.x, point.z + 1.0) - terrain.get_height(point.x, point.z - 1.0)
	return rad_to_deg(atan(Vector2(gx, gz).length() * 0.5))


func test_cursor() -> void:
	if _hit != null:
		_test_ride({"point": _hit, "heading": Vector3(-sin(yaw), 0.0, -cos(yaw))})


## Workshop "Trace rides" toggle: every test ride draws its line; keep the attempt you like.
func toggle_trace() -> void:
	trace_on = not trace_on
	tracer.show_kept(trace_on)
	_message = "Trace rides on: test ride, then press K (D-pad left) on the attempt you like to keep its line." \
		if trace_on else "Trace rides off."
	_ui.sync()


## Convert a test ride into points only. Building and changing dirt is
## still a separate action, and undo restores any previous draft.
func trace_to_trail() -> void:
	var route := Lines.trace_points(tracer.kept)
	if route.size() < 2:
		_message = "Keep a longer ride inside the map first."
		return
	if route.size() > MAX_TRAIL_POINTS:
		_message = "Trace a shorter section (over %d waypoints)." % MAX_TRAIL_POINTS
		return
	for i in route.size():
		route[i].y = terrain.get_height(route[i].x, route[i].z)
	select_tool(Terrain.Tool.PATH)
	_begin_edit()
	_edit_label = "Trail from test ride"
	points = route
	selected_point = 0
	_finish_edit()
	_field["show_profile"] = true
	focus_profile(route[0])
	_dirty_preview = true
	_message = "%d editable points from your ride. Check gaps before building. Undo restores the previous draft." % route.size()
	_ui.sync()


func focus_profile(at: Vector3) -> void:
	if fly:
		set_camera_mode(Cam.ORBIT)
	focus = at
	dist = clampf(dist, 10.0, 32.0)


func clear_trace() -> void:
	tracer.clear_kept()
	_message = "Traced line cleared."
	_ui.sync()


func test_last() -> void:
	if not last_start.is_empty():
		_test_ride(last_start)


## "Start flags…": pick any start on the map from the start wheel (main shows it).
func test_spawn() -> void:
	start_wheel_requested.emit()


## Workshop panel: delete start flag i (undoable; shared with a build session). The others keep
## their names (numbered flags without a stored name get it written in first).
func delete_start(i: int) -> void:
	var items: Array = terrain.editor_data.get("spawns", [])
	if i < 0 or i >= items.size():
		return
	_begin_edit()
	var kept := []
	for k in items.size():
		var it: Dictionary = (items[k] as Dictionary).duplicate()
		it["name"] = start_name(items, k)
		if k != i:
			kept.append(it)
	var gone := start_name(items, i)
	terrain.editor_data["spawns"] = kept
	features.rebuild()
	_finish_edit()
	_message = "Deleted %s (Ctrl+Z brings it back)." % gone
	_ui.sync()


## Workshop panel: ride from start flag i.
func ride_start(i: int) -> void:
	var items: Array = terrain.editor_data.get("spawns", [])
	if i >= 0 and i < items.size():
		_test_ride(items[i])


## Ride from a start flag (or any {point, heading, speed?}).
func ride_from(start: Dictionary) -> void:
	_test_ride(start)


func _test_ride(start: Dictionary) -> void:
	test_count += 1
	if not active:
		return
	var spawn := start_xf(terrain, start)
	_close()
	test_requested.emit(spawn, float(start.get("speed", _field["run_in"])) / 3.6)


## Where a start {point, heading} puts the bike: on the ground, facing along it, pitched to
## the slope.
static func start_xf(t: Terrain, start: Dictionary) -> Transform3D:
	var p: Vector3 = start.point
	p.x = clampf(p.x, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
	p.z = clampf(p.z, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
	p.y = t.get_height(p.x, p.z)
	var heading: Vector3 = start.get("heading", Vector3.FORWARD)
	heading.y = 0.0
	heading = heading.normalized() if heading.length_squared() > 1e-4 else Vector3.FORWARD
	var a := p - heading * 0.7
	var b := p + heading * 0.7
	heading.y = (t.get_height(b.x, b.z) - t.get_height(a.x, a.z)) / 1.4
	return Transform3D(Basis.looking_at(heading.normalized(), Vector3.UP), p)


## A start flag's name (older flags have none: numbered by position).
static func start_name(spawns: Array, i: int) -> String:
	var n := str((spawns[i] as Dictionary).get("name", ""))
	return n if n != "" else "Start %d" % (i + 1)


func _process(delta: float) -> void:
	_move_camera(delta)
	var vp := get_viewport()
	var pointer := vp.get_visible_rect().size * 0.5 if _use_center else vp.get_mouse_position()
	var over_panel := not _use_center and _pointer_on_ui(vp.gui_get_hovered_control())
	if not over_panel:
		_ray_from = cam.project_ray_origin(pointer)
		_ray_dir = cam.project_ray_normal(pointer)
		_hit = terrain.raycast(_ray_from, _ray_dir)
	if _painting and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_painting = false
	if _rotating and not (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE)):
		_rotating = false
	if tool == Terrain.Tool.BLOCKS and not over_panel:
		_block_target = blocks.pick(cam.project_ray_origin(pointer), cam.project_ray_normal(pointer), _hit)
	else:
		_block_target = {}
	blocks.show_target(_block_target if active else {}, int(_field["block_brush"]) + 1, _block_step(),
		Input.is_action_pressed("build_invert"))
	var controller := _use_center and Input.is_action_pressed("build_apply")
	var painting := not _panel_focus and (_painting or controller) and not over_panel and _hit != null
	if painting:
		var hit: Vector3 = _hit
		var reverse := Input.is_action_pressed("build_invert")
		if not _was_painting and tool in [Terrain.Tool.FLATTEN, Terrain.Tool.TRAIL] 				and Input.is_key_pressed(KEY_ALT):
			# Alt+click with Flatten: pick this height as the level to flatten to
			_flat_h = hit.y
			_flat_locked = true
			_message = "Flatten height set to %.2f m. Alt+click elsewhere to change." % hit.y
			_ui.sync()
			_was_painting = true
			return
		if not _was_painting:
			_begin_edit()
			if not _flat_locked:
				_flat_h = hit.y
			_last_brush = hit
			_moving_point = false
			_moving_all = false
			_moving_jump = false
			_lip_from = Vector3.INF
			if _jump_tool() and points.is_empty() and _pick_jump(hit):
				pass                      # grabbed a built jump's handle (drag moves it)
			elif _jump_tool() and selected_jump >= 0 and points.is_empty():
				selected_jump = -1        # clicking off a selected jump just lets go of it
				_message = "Jump deselected."
				_dirty_preview = true
				_ui.sync()
			elif _lip_brush():
				_lip_from = hit
			elif is_drafting():
				if tool == Terrain.Tool.WOOD and Input.is_action_pressed("build_move_all") and not points.is_empty():
					_moving_all = true
					_grab_aim = hit
					_grab_route = points.duplicate()
				elif reverse:
					remove_point()
				elif tool == Terrain.Tool.PATH and points.size() >= 2 and Input.is_action_pressed("build_move_all"):
					_insert_trail_point(hit)
				else:
					_set_point(hit)
			elif tool == Terrain.Tool.BLOCKS:
				_block_start(reverse)
			elif tool == Terrain.Tool.GATE:
				_place_gate(hit, reverse)
			elif tool in [Terrain.Tool.OBJECT, Terrain.Tool.SPAWN]:
				_place_object(hit, reverse)
			elif tool == Terrain.Tool.DELETE:
				_delete_at(hit)
			elif tool == Terrain.Tool.SELECT:
				_finish_edit()                # (Select makes its own undo steps)
				sel.press(hit, Input.is_key_pressed(KEY_SHIFT))
		if tool == Terrain.Tool.SELECT:
			sel.drag(hit)
		elif _moving_jump:
			_drag_jump(hit)
		elif _lip_from != Vector3.INF:
			_drag_lip(hit)
		elif is_drafting():
			if _moving_all:
				for i in _grab_route.size():
					points[i] = _dragged_point(_grab_route[i], hit)
				_dirty_preview = true
			elif _moving_point and selected_point >= 0:
				points[selected_point] = _dragged_point(_grab_point, hit)
				_dirty_preview = true
		elif tool == Terrain.Tool.BLOCKS:
			_block_stroke(reverse)
		elif tool not in [Terrain.Tool.OBJECT, Terrain.Tool.SPAWN, Terrain.Tool.GATE, Terrain.Tool.DELETE, Terrain.Tool.ROCKS]:
			_paint(hit, reverse, delta)
	elif _was_painting:
		if tool == Terrain.Tool.SELECT:
			sel.release(_hit if _hit != null else Vector3.ZERO)
		if _lip_from != Vector3.INF:
			_release_lip()
		_moving_jump = false
		_finish_edit()
	_was_painting = painting
	_rebuild_t -= delta
	if terrain.has_dirty() and _rebuild_t <= 0.0:
		terrain.rebuild_dirty(1 if terrain.web_rendering else 0, 12.0)    # (smooth built ground: a few blocks a time)
		_rebuild_t = 0.030 if terrain.web_rendering else 0.065
	_analysis_t -= delta
	if _dirty_preview and _analysis_t <= 0.0:
		_update_preview()
		_analysis_t = 0.09
	if not painting and not terrain.has_dirty() and _save_t >= 0.0:
		_save_t = maxf(0.0, _save_t - delta)
		if _save_t == 0.0:
			save_now()
	_draw_cursor(not over_panel and not _panel_focus)
	_readout_t -= delta
	if _readout_t <= 0.0:
		_ui.update_readout(_hit, _message, _use_center, not _rewind.is_empty())
		_readout_t = 0.083


# ------------------------------------------------------------------ Blocks tool

func _block_step() -> float:
	return float(_field["block_h"]) * (FINE if Input.is_key_pressed(KEY_ALT) else 1.0)


## A click: Stack adds a block on every column it touches (one each per stroke); Level fills
## every column it touches up to the height the first click made. Shift / LT removes blocks.
func _block_start(reverse: bool) -> void:
	_block_done.clear()
	if _block_target.is_empty():
		return
	var k: int = _block_target.index
	if _block_target.face == "side" and blocks.top(k) < float(_block_target.level) - 0.001:
		_block_level = float(_block_target.level)
	else:
		_block_level = blocks.top(k) + _block_step()
	_block_stroke(reverse)


func _block_stroke(reverse: bool) -> void:
	if _block_target.is_empty():
		return
	var s := _block_step()
	var level_mode := int(_field["block_mode"]) == 1
	for k in BlockSculpt.brush(_block_target.index, int(_field["block_brush"]) + 1):
		if _block_done.has(k):
			continue
		_block_done[k] = true
		if reverse:
			blocks.set_top(k, blocks.top(k) - s)
		elif level_mode:
			if blocks.top(k) < _block_level - 0.001:
				blocks.set_top(k, _block_level)
		elif _block_target.face == "side" and blocks.top(k) < float(_block_target.level) - 0.001:
			blocks.set_top(k, float(_block_target.level))
		else:
			blocks.set_top(k, blocks.top(k) + s)
	var t: int = _block_target.index
	var h := blocks.height_of(t)
	_message = "Column %.2f m high (%d block%s) · %d columns · Enter smooths them into the ground" % [
		h, ceili(h / maxf(blocks.step, 0.01) - 0.001), "" if ceili(h / maxf(blocks.step, 0.01) - 0.001) == 1 else "s",
		blocks.cols.size()]
	_ui.sync()


func _bake_blocks() -> void:
	if blocks.is_empty():
		_message = "Place some blocks first, then Enter smooths them into the ground."
		return
	_finish_edit()
	_begin_edit()
	var n := blocks.bake(float(_field["block_smooth"]), _surface())
	_finish_edit()
	_message = "Smoothed into the ground (%d points changed). Ctrl+Z undoes it." % n
	_ui.sync()


func _dragged_point(original: Vector3, hit: Vector3) -> Vector3:
	var point := original + _flat(hit - _grab_aim)
	var lift := original.y - terrain.get_height(original.x, original.z)
	point.x = clampf(point.x, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
	point.z = clampf(point.z, -Terrain.HALF + 1.0, Terrain.HALF - 1.0)
	point.y = terrain.get_height(point.x, point.z) + lift
	return point


func _paint(hit: Vector3, reverse: bool, delta: float) -> void:
	if tool == Terrain.Tool.PLANTS:
		_paint_plants(hit, reverse)
		return
	if tool == Terrain.Tool.NATURE:
		_naturalize(hit, reverse, delta)
		return
	var paint_tool := tool
	if reverse:
		match tool:
			Terrain.Tool.RAISE: paint_tool = Terrain.Tool.LOWER
			Terrain.Tool.LOWER: paint_tool = Terrain.Tool.RAISE
			Terrain.Tool.TRAIL, Terrain.Tool.PAINT: paint_tool = Terrain.Tool.ERASE
			Terrain.Tool.ERASE: paint_tool = Terrain.Tool.PAINT
	if tool == Terrain.Tool.CLEAR:
		_clear_props(hit)
	elif tool == Terrain.Tool.RESTORE:
		_restore_scenery(hit)
	if paint_tool == Terrain.Tool.PAINT and _surface() < 0.0:
		return
	var steps := clampi(ceili(_flat(hit - _last_brush).length() / (radius * 0.55)), 1, 10)
	for i in range(1, steps + 1):
		var position := _last_brush.lerp(hit, float(i) / steps)
		var power := strength * (FINE if Input.is_key_pressed(KEY_ALT) else 1.0)
		terrain.apply_brush(position, radius, power, paint_tool, minf(delta, 0.05) / steps,
			_flat_h, _field["edge"], maxf(_surface(), 0.0), reverse)
	_last_brush = hit
	_dirty_preview = true


## Naturalize brush: a light roughen (small bumps and ruts) on the tread, and now and then a small
## rock or root at the trail's sides ("scatter" records of SCATTER_CHUNK pieces). Shift wears it smooth and
## takes the scattered pieces under the brush away.
const SCATTER_CHUNK := 150             # then a new record: a new piece remakes only its own
var _nat_t := 0.0

func _naturalize(hit: Vector3, reverse: bool, delta: float) -> void:
	var power := strength * 0.25 * (FINE if Input.is_key_pressed(KEY_ALT) else 1.0)
	terrain.apply_brush(hit, radius, power, Terrain.Tool.SMOOTH if reverse else Terrain.Tool.ROUGHEN,
		minf(delta, 0.05), _flat_h, _field["edge"], 0.0, reverse)
	_dirty_preview = true
	var objects: Array = (terrain.editor_data.get("objects", []) as Array).duplicate()
	if reverse:
		var kept: Array = []
		var changed := false
		for item: Dictionary in objects:
			if item.get("kind", "") != "scatter":
				kept.append(item)
				continue
			var pts: PackedVector3Array = item.points
			var kinds: PackedByteArray = item.kinds
			var keep := PackedVector3Array()
			var keep_k := PackedByteArray()
			for i in pts.size():
				if _flat(pts[i] - hit).length() > radius:
					keep.append(pts[i])
					keep_k.append(kinds[i] if i < kinds.size() else 0)   # (older maps: none written)
			if keep.size() == pts.size():
				kept.append(item)
				continue
			changed = true
			if not keep.is_empty():
				var rest := item.duplicate(true)
				rest["points"] = keep
				rest["kinds"] = keep_k
				kept.append(rest)
		if changed:
			terrain.editor_data["objects"] = kept
			features.rebuild()
		return
	_nat_t -= delta
	if _nat_t > 0.0 or not (bool(_field["nat_rocks"]) or bool(_field["nat_roots"])):
		return
	_nat_t = 0.35
	var k := -1                                  # the last record, while it has room
	for i in objects.size():
		if objects[i].get("kind", "") == "scatter":
			k = i if (objects[i].points as PackedVector3Array).size() < SCATTER_CHUNK else -1
	var rec: Dictionary = {"kind": "scatter", "points": PackedVector3Array(), "kinds": PackedByteArray()} if k < 0 \
		else (objects[k] as Dictionary).duplicate(true)
	var pts: PackedVector3Array = rec.points
	# the sides of the tread: where the dirt fades into the ground (or anywhere, off a trail)
	for attempt in 6:
		var a := randf() * TAU
		var r := sqrt(randf()) * radius
		var p := hit + Vector3(cos(a) * r, 0.0, sin(a) * r)
		var idx := int(roundf(p.z + Terrain.HALF)) * Terrain.N + int(roundf(p.x + Terrain.HALF))
		if idx < 0 or idx >= terrain.dirt.size():
			continue
		var d := terrain.dirt[idx]
		if d > 0.75 and randf() < 0.8:
			continue                          # keep the middle of the tread mostly clean
		var root := bool(_field["nat_roots"]) and (not bool(_field["nat_rocks"]) or randf() < 0.4)
		p.y = terrain.get_height(p.x, p.z)
		var kinds: PackedByteArray = rec.kinds       # (appending through `as` fills a copy)
		kinds.resize(pts.size())                     # older maps have pieces without a kind: rocks
		kinds.append(1 if root else 0)
		rec["kinds"] = kinds
		pts.append(p)
		break
	rec["points"] = pts
	if k < 0:
		objects.append(rec)
	else:
		objects[k] = rec
	terrain.editor_data["objects"] = objects
	features.rebuild()


func _move_camera(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return                   # typing (a session code): keys are text, not camera moves
	if fly:
		_move_fly(delta)
		return
	if not _panel_focus:
		var pan := Input.get_vector("build_pan_left", "build_pan_right", "build_pan_fwd", "build_pan_back")
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		var forward := Vector3(-sin(yaw), 0, -cos(yaw))
		focus += (right * pan.x - forward * pan.y) * dist * 0.8 * delta
		yaw -= Input.get_axis("build_rot_left", "build_rot_right") * 1.8 * delta
		var zoom := Input.get_axis("build_zoom_in", "build_zoom_out")
		dist = clampf(dist * exp(zoom * 1.4 * delta), 4.0, 260.0)
	focus.y = lerpf(focus.y, terrain.get_height(focus.x, focus.z), 1.0 - exp(-4.0 * delta))
	if not _panel_focus:
		var size := Input.get_axis("build_smaller", "build_bigger")
		var power := Input.get_axis("build_weaker", "build_stronger")
		if absf(size) > 0.0 or absf(power) > 0.0:
			radius = clampf(radius * exp(size * 1.2 * delta), 0.4, 40.0)
			strength = clampf(strength * exp(power * 1.2 * delta), 0.3, 20.0)
			_ui.sync()
	focus.x = clampf(focus.x, -Terrain.HALF, Terrain.HALF)
	focus.z = clampf(focus.z, -Terrain.HALF, Terrain.HALF)
	if cam_mode == Cam.TOP:
		pitch = deg_to_rad(89.5)
	var heading := Vector3(-sin(yaw), 0, -cos(yaw))
	var eye := focus + Vector3.UP * sin(pitch) * dist - heading * cos(pitch) * dist
	eye.y = maxf(eye.y, terrain.get_height(eye.x, eye.z) + 0.8)
	cam.global_position = eye
	# straight down needs an explicit up (the view's "up" is where you were heading)
	cam.look_at(focus, heading if cam_mode == Cam.TOP else Vector3.UP)


## Free-fly camera: WASD / left stick move where you look, Space / X rise, C / Z sink,
## RMB drag or the right stick look, Q / E turn, the wheel dollies, Shift is fast.
func _move_fly(delta: float) -> void:
	if not _panel_focus:
		var look := _look_dir()
		var right := Vector3(cos(yaw), 0, -sin(yaw))
		var pan := Input.get_vector("build_pan_left", "build_pan_right", "build_pan_fwd", "build_pan_back")
		var up := float(Input.is_physical_key_pressed(KEY_SPACE)) - float(Input.is_physical_key_pressed(KEY_C))
		up += Input.get_axis("build_zoom_in", "build_zoom_out") * float(not _joy_look())
		var boost := 3.0 if (Input.is_physical_key_pressed(KEY_SHIFT) or Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_STICK)) \
			and not _painting else 1.0
		var speed := fly_speed * boost
		if cam_mode == Cam.WALK:
			# walk: move over the ground at eye height, looking freely
			var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
			_fly_pos += (fwd * -pan.y + right * pan.x) * speed * 0.5 * delta
		else:
			_fly_pos += (look * -pan.y + right * pan.x + Vector3.UP * up) * speed * delta
		var invert := -1.0 if invert_look else 1.0
		yaw -= Input.get_axis("build_rot_left", "build_rot_right") * 1.8 * look_sensitivity * delta
		var stick_y := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		if absf(stick_y) > 0.2:
			pitch = clampf(pitch + stick_y * 1.4 * look_sensitivity * invert * delta, deg_to_rad(-85.0), deg_to_rad(88.0))
		var size := Input.get_axis("build_smaller", "build_bigger")
		var power := Input.get_axis("build_weaker", "build_stronger")
		if absf(size) > 0.0 or absf(power) > 0.0:
			radius = clampf(radius * exp(size * 1.2 * delta), 0.4, 40.0)
			strength = clampf(strength * exp(power * 1.2 * delta), 0.3, 20.0)
			_ui.sync()
	_fly_pos.x = clampf(_fly_pos.x, -Terrain.HALF, Terrain.HALF)
	_fly_pos.z = clampf(_fly_pos.z, -Terrain.HALF, Terrain.HALF)
	var ground := terrain.get_height(_fly_pos.x, _fly_pos.z)
	if cam_mode == Cam.WALK:
		_fly_pos.y = lerpf(_fly_pos.y, ground + EYE_H, 1.0 - exp(-14.0 * delta))
	_fly_pos.y = clampf(_fly_pos.y, ground + 0.6, 400.0)
	cam.global_position = _fly_pos
	cam.look_at(_fly_pos + _look_dir())


## True while the right stick is held vertically (it looks up / down in fly mode rather
## than driving the zoom action).
func _joy_look() -> bool:
	return absf(Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)) > 0.2


## Is the mouse really on a panel the Workshop should yield to? Only a control that's on screen
## counts: a stale hover left on something hidden (the HUD, a closed menu, a button that just
## started a test ride) used to hide the brush cursor and stop the aim until the mouse moved
## onto and off a panel again.
func _pointer_on_ui(h: Control) -> bool:
	if h == null or not h.is_visible_in_tree():
		return false
	var n: Node = h
	while n != null and not (n is CanvasLayer):
		n = n.get_parent()
	return n == null or (n as CanvasLayer).visible


func _draw_cursor(visible_cursor: bool) -> void:
	if tool == Terrain.Tool.BLOCKS:
		visible_cursor = false               # the block outline (BlockSculpt.show_target) is the cursor
	if tool == Terrain.Tool.DELETE and visible_cursor:
		_draw_delete_cursor()
		return
	if tool == Terrain.Tool.SELECT:
		_set_highlight({})
		if _brush_im.get_surface_count() > 0:
			_brush_im.clear_surfaces()
			_cursor_point = Vector3.INF
		sel.draw(_hit if visible_cursor else null)
		return
	_set_highlight({})
	if not visible_cursor or _hit == null:
		if _brush_im.get_surface_count() > 0:
			_brush_im.clear_surfaces()
			_cursor_point = Vector3.INF
		return
	var center: Vector3 = _hit
	# the reach Terrain.apply_brush really uses (small brushes still reach the next grid points)
	var reach := radius
	if reach < 1.0:
		reach = lerpf(1.15, 1.5, clampf((reach - 0.4) / 0.6, 0.0, 1.0))
	else:
		reach += 0.5 * (1.0 - smoothstep(1.0, 2.6, reach))
	var brush := tool < Terrain.Tool.PATH or tool == Terrain.Tool.PLANTS
	if tool == Terrain.Tool.PLANTS:
		reach = maxf(radius, 1.0)
	var extent := reach if brush else (float(_field["width"]) * 0.5 if is_drafting() else 1.2)
	var ring_w := snappedf(_ring_width(center), 0.01)
	if (not _was_painting and _cursor_point.distance_squared_to(center) < 0.0025
			and is_equal_approx(extent, _cursor_radius) and _cursor_mode == tool and is_equal_approx(ring_w, _cursor_w)):
		return
	_cursor_w = ring_w
	_cursor_point = center
	_cursor_radius = extent
	_cursor_mode = tool
	_brush_im.clear_surfaces()
	var color := Color("#8fffe0") if is_drafting() else Color("#ffd27a")
	if brush:
		_disc(center, extent, Color(color, 0.10))
		_disc(center, maxf(_ring_width(center) * 1.6, 0.12), Color(color, 0.95))     # centre dot
	_ring(center, extent, color)
	if tool < Terrain.Tool.PATH:
		# inner ring: where the brush works at full strength (the falloff is outside it)
		var soft := clampf(maxf(maxf(0.3, float(_field["edge"])), 2.5 / maxf(extent, 0.1)), 0.0, 1.0)
		var inner := extent * (1.0 - soft)
		if inner > 0.3:
			_ring(center, inner, Color(color, 0.45))
		if tool in [Terrain.Tool.FLATTEN, Terrain.Tool.TRAIL] and _flat_locked:
			# the picked flatten level, drawn flat at its height
			_ring(Vector3(center.x, _flat_h, center.z), extent * 0.98, Color("#ffd166"), true)


## The brush ring: a band a few pixels wide (it scales with the camera distance) with a dark
## edge under it, so it reads over grass, dirt and the contour lines alike.
func _ring(center: Vector3, r: float, color: Color, level := false) -> void:
	var w := _ring_width(center)
	# thin dark edges either side of the bright band (not under it: draw order isn't guaranteed)
	var dark := Color(0.05, 0.03, 0.02, 0.5 * color.a)
	_band(center, r - w * 0.7, w * 0.4, dark, level)
	_band(center, r + w * 0.7, w * 0.4, dark, level)
	_band(center, r, w, color, level)


func _ring_width(center: Vector3) -> float:
	return clampf(cam.global_position.distance_to(center) * 0.0065, 0.06, 2.0)


func _band(center: Vector3, r: float, w: float, color: Color, level: bool) -> void:
	_brush_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var segments := clampi(int(r * 6.0), 48, 160)
	for segment in segments + 1:
		var angle := TAU * segment / float(segments)
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		for side: float in [-0.5, 0.5]:
			var p := center + dir * maxf(r + side * w, 0.0)
			p.y = center.y if level else terrain.get_height(p.x, p.z) + 0.15
			_brush_im.surface_set_color(color)
			_brush_im.surface_add_vertex(p)
	_brush_im.surface_end()


func _disc(center: Vector3, r: float, color: Color) -> void:
	_brush_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var segments := clampi(int(r * 4.0), 24, 96)
	var mid := Vector3(center.x, terrain.get_height(center.x, center.z) + 0.15, center.z)
	var prev := Vector3.ZERO
	for segment in segments + 1:
		var angle := TAU * segment / float(segments)
		var p := center + Vector3(cos(angle), 0.0, sin(angle)) * r
		p.y = terrain.get_height(p.x, p.z) + 0.15
		if segment > 0:
			for v: Vector3 in [mid, prev, p]:
				_brush_im.surface_set_color(color)
				_brush_im.surface_add_vertex(v)
		prev = p
	_brush_im.surface_end()


func _update_preview() -> void:
	_dirty_preview = false
	var sketch := _make_sketch()
	var draft := sketch.size() >= 2
	var deck := false
	var start := last_start
	var width: float = _field["width"]
	if draft:
		start = _draft_start()
		deck = _draft_tool in [Terrain.Tool.WOOD, Terrain.Tool.LIP, Terrain.Tool.JUMP, Terrain.Tool.FREERIDE]
	elif is_drafting():
		# the last built line stays up for checking, but only while a line tool is out
		var built: PackedVector3Array = terrain.editor_data.get("last_line", PackedVector3Array())
		sketch = built.duplicate()
		deck = terrain.editor_data.get("last_line_is_deck", false)
		width = terrain.editor_data.get("last_line_width", width)
		if not deck:
			for i in sketch.size():
				var p := sketch[i]
				p.y = terrain.get_height(p.x, p.z)
				sketch[i] = p
	_update_ghost()
	if draft and not _ghost_key.is_empty() and not _ground_analysis.is_empty():
		_analysis = _ground_analysis
		sketch = _analysis.line
	else:
		var dirt := []
		if draft and (_draft_tool == Terrain.Tool.JUMP or _is_hip() or (_draft_tool == Terrain.Tool.LIP and int(_field["kicker"]) == 0)):
			dirt = _dirt_items()
			# The drawn run-in may begin behind F6's start. Don't coast
			# backwards to that point, then turn around for the jump.
			sketch = _trim_run_in(sketch, start)
		_analysis = Prediction.predict(terrain, sketch, _field["run_in"], start, width, draft, deck, dirt)
	if draft and _draft_tool == Terrain.Tool.JUMP:
		_message = _gap_speed_text()
	_ui.update_profile(_analysis)
	_route_im.clear_surfaces()
	var handles := _jump_tool() and not _jumps().is_empty()
	if sketch.size() < 2 and points.is_empty() and _rewind.size() < 2 and not handles:
		return
	_route_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var grades: PackedFloat32Array = _analysis.get("grades", PackedFloat32Array())
	for i in range(1, sketch.size()):
		var color := Lines.grade_color(grades[i]) if _field["show_grade"] else Color.WHITE
		_segment(sketch[i - 1], sketch[i], color, 0.18)
	for flight: Dictionary in _analysis.get("flights", []):
		var arc: PackedVector3Array = flight["arc"]
		var color := Color("#ff624d") if flight.has("crash") or flight.has("warning") else (Color("#55dbc2") if flight.has("on_landing") else Color("#f08a3c"))
		for i in range(1, arc.size()):
			_segment(arc[i - 1], arc[i], color, 0.42)
		if flight["landed"]:
			var touchdown: Vector3 = flight["point"]
			_segment(touchdown - Vector3.RIGHT * 0.45, touchdown + Vector3.RIGHT * 0.45, color, 0.42)
			_segment(touchdown - Vector3.FORWARD * 0.45, touchdown + Vector3.FORWARD * 0.45, color, 0.42)
	if _analysis.has("stop"):
		var stop: Vector3 = _analysis.stop
		_segment(stop, stop + Vector3.UP * 1.8, Color("#ff624d"), 0.15)
		_segment(stop - Vector3.RIGHT * 0.5, stop + Vector3.RIGHT * 0.5, Color("#ff624d"), 1.6)
	for i in range(1, _rewind.size()):
		var p := _rewind[i]
		var above_ground := p.y - terrain.get_height(p.x, p.z)
		_segment(_rewind[i - 1], p, Color("#f08a3c") if above_ground > 0.85 else Color("#9a9ea3"), 0.12)
	if handles:
		# built jumps: a handle on each lip / knuckle (gold, white when selected)
		var recs := _jumps()
		for i in recs.size():
			var q: Vector3 = recs[i]["point"]
			q.y = terrain.get_height(q.x, q.z)
			var col := Color.WHITE if i == selected_jump else Color("#ffd166")
			_segment(q, q + Vector3.UP * 1.8, col, 0.12)
			var f: Vector3 = recs[i]["forward"]
			_segment(q + Vector3.UP * 1.8, q + Vector3.UP * 1.8 + f * 0.9, col, 0.12)
	for i in points.size():
		var point := points[i]
		var color := Color.WHITE if i == selected_point else Color("#67e1c9")
		_segment(point, point + Vector3.UP * 1.4, color, 0.16)
		_segment(point + Vector3.UP * 1.37 - Vector3.RIGHT * 0.28,
			point + Vector3.UP * 1.37 + Vector3.RIGHT * 0.28, color, 0.16)
	_route_im.surface_end()


func _segment(a: Vector3, b: Vector3, color: Color, lift: float) -> void:
	_route_im.surface_set_color(color)
	_route_im.surface_add_vertex(a + Vector3.UP * lift)
	_route_im.surface_set_color(color)
	_route_im.surface_add_vertex(b + Vector3.UP * lift)
