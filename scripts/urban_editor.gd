class_name UrbanEditor
extends Node
## The urban spot's own editor (B while you're at the spot). No dirt tools: you place, move,
## turn, resize and delete pieces (UrbanSpot.CATALOG): concrete street stuff, wooden ramps,
## furniture and buildings. Everything snaps to a 25 cm grid and 15 degree turns.
##
## Mouse: left click places the armed piece (Shift keeps it armed) or picks one up to drag;
## right drag orbits, middle drag or WASD pans, wheel zooms. Keys: Q / E turn (Shift 90),
## PgUp / PgDn raise / lower, F sit on what's under it, Del delete, Ctrl+D copy, Ctrl+Z undo,
## T test ride from the middle of the screen, B / Esc done (saved).

const SNAP := 0.25
const TURN := 15.0
static var OUTLINE: Color:
	get:
		return UiStyle.ACCENT

var spot: UrbanSpot
var active := false
var cam: Camera3D
var _prev_cam: Camera3D
var _focus := Vector3.ZERO
var _yaw := 0.0
var _pitch := -0.8
var _dist := 24.0
var _sel := -1
var _arm := ""
var _ghost: MeshInstance3D
var _ghost_yaw := 0.0
var _dragging := false
var _drag_y := 0.0
var _drag_off := Vector3.ZERO
var _drag_snapshot: Variant = null
var _orbit := false
var _pan := false
var _right_down := Vector2.ZERO
var _undo: Array = []
var _outline: MeshInstance3D
var _layer: CanvasLayer
var _props: VBoxContainer
var _msg: Label
var _rows := {}               # catalog key -> Button
var _mouse_mode := Input.MOUSE_MODE_VISIBLE


func open() -> void:
	if active:
		return
	active = true
	_build_ui()
	_prev_cam = get_viewport().get_camera_3d()
	if cam == null:
		cam = Camera3D.new()
		cam.far = 900.0
		add_child(cam)
	var b := spot.bike
	_focus = b.global_position
	var f := -b.global_basis.z
	_yaw = atan2(-f.x, -f.z) if Vector2(f.x, f.z).length() > 0.1 else 0.0
	_place_cam()
	cam.make_current()
	b.set("freeze", true)
	_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_layer.show()
	_outline.show()
	_select(-1)
	_say("Pick a piece on the left, then click to place it.")
	spot.editor_toggled.emit(true)


## Leaves (saved). test: ride from xf; otherwise back where the bike was.
func close(test := false, xf := Transform3D()) -> void:
	if not active:
		return
	active = false
	_disarm()
	_dragging = false
	_orbit = false
	_pan = false
	spot.save()
	_layer.hide()
	_outline.hide()
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.make_current()
	Input.mouse_mode = _mouse_mode
	spot.bike.set("freeze", false)
	spot.editor_toggled.emit(false)
	if test:
		spot.test_requested.emit(xf)


func _place_cam() -> void:
	_pitch = clampf(_pitch, -1.5, -0.08)
	_dist = clampf(_dist, 3.0, 160.0)
	var b := Basis(Vector3.UP, _yaw) * Basis(Vector3.RIGHT, _pitch)
	cam.global_transform = Transform3D(b, _focus + b * Vector3(0, 0, _dist))


# ------------------------------------------------------------------ picking

func _ray(screen: Vector2) -> Dictionary:
	var from := cam.project_ray_origin(screen)
	var q := PhysicsRayQueryParameters3D.create(from, from + cam.project_ray_normal(screen) * 600.0, 1)
	q.exclude = _exclude()
	return cam.get_world_3d().direct_space_state.intersect_ray(q)


func _exclude() -> Array[RID]:
	var ex: Array[RID] = []
	if spot.bike is CollisionObject3D:
		ex.append((spot.bike as CollisionObject3D).get_rid())
	return ex


func _hit_piece(hit: Dictionary) -> int:
	if hit.is_empty():
		return -1
	var c: Object = hit["collider"]
	return int(c.get_meta("urban_i")) if c and c.has_meta("urban_i") else -1


func _surface_y(world: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(world + Vector3(0, 30, 0), world - Vector3(0, 30, 0), 1)
	q.exclude = _exclude()
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(q)
	return (hit["position"] as Vector3).y if not hit.is_empty() else UrbanSpot.ORIGIN.y


static func _snap(v: float) -> float:
	return snappedf(v, SNAP)


func _plane_hit(screen: Vector2, y: float) -> Variant:
	var o := cam.project_ray_origin(screen)
	var n := cam.project_ray_normal(screen)
	if absf(n.y) < 0.0001:
		return null
	var t := (y - o.y) / n.y
	return o + n * t if t > 0.0 else null


# ------------------------------------------------------------------ selection + edits

func _select(i: int) -> void:
	_sel = i
	_update_outline()
	_fill_props()


func _update_outline() -> void:
	var node := spot.piece_node(_sel)
	if node == null or node.get_child_count() == 0:
		_outline.visible = false
		return
	var mi := node.get_child(0) as MeshInstance3D
	var bb := mi.get_aabb().grow(0.06) if mi and mi.mesh else AABB(Vector3(-0.5, 0, -0.5), Vector3.ONE)
	var im := _outline.mesh as ImmediateMesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for e in 12:
		var corners := _edge(bb, e)
		im.surface_add_vertex(corners[0])
		im.surface_add_vertex(corners[1])
	im.surface_end()
	_outline.global_transform = node.global_transform
	_outline.visible = active


static func _edge(bb: AABB, e: int) -> Array:
	var a := bb.position
	var s := bb.size
	var c := func(x: int, y: int, z: int) -> Vector3: return a + Vector3(s.x * x, s.y * y, s.z * z)
	var edges := [[0, 0, 0, 1, 0, 0], [0, 0, 1, 1, 0, 1], [0, 1, 0, 1, 1, 0], [0, 1, 1, 1, 1, 1],
		[0, 0, 0, 0, 1, 0], [1, 0, 0, 1, 1, 0], [0, 0, 1, 0, 1, 1], [1, 0, 1, 1, 1, 1],
		[0, 0, 0, 0, 0, 1], [1, 0, 0, 1, 0, 1], [0, 1, 0, 0, 1, 1], [1, 1, 0, 1, 1, 1]]
	var k: Array = edges[e]
	return [c.call(k[0], k[1], k[2]), c.call(k[3], k[4], k[5])]


func _snapshot() -> Dictionary:
	return {"pieces": spot.pieces.duplicate(true), "spawn": spot.spawn.duplicate()}


func _push_undo(snap: Variant = null) -> void:
	_undo.append(snap if snap != null else _snapshot())
	if _undo.size() > 80:
		_undo.pop_front()


func _undo_last() -> void:
	if _undo.is_empty():
		_say("Nothing to undo.")
		return
	var s: Dictionary = _undo.pop_back()
	spot.set_all(s["pieces"])
	spot.spawn = s["spawn"]
	_select(-1)
	_say("Undone.")


func _turn(deg: float) -> void:
	if _arm != "":
		_ghost_yaw = fposmod(_ghost_yaw + deg, 360.0)
		return
	if _sel < 0:
		return
	_push_undo()
	var d: Dictionary = spot.pieces[_sel]
	d["r"] = fposmod(float(d["r"]) + deg, 360.0)
	spot.move_piece(_sel)
	_update_outline()


func _raise(dy: float) -> void:
	if _sel < 0:
		return
	_push_undo()
	var d: Dictionary = spot.pieces[_sel]
	d["y"] = maxf(snappedf(float(d["y"]) + dy, 0.01), -2.0)
	spot.move_piece(_sel)
	_update_outline()
	_fill_props()


## F: sit the piece on whatever is under its middle (the floor, a plaza, a box).
func _drop() -> void:
	if _sel < 0:
		return
	_push_undo()
	var d: Dictionary = spot.pieces[_sel]
	var node := spot.piece_node(_sel)
	var shape_owner := node as CollisionObject3D
	var w := UrbanSpot.ORIGIN + Vector3(float(d["x"]), 40.0, float(d["z"]))
	var q := PhysicsRayQueryParameters3D.create(w, w - Vector3(0, 80, 0), 1)
	var ex: Array[RID] = []
	if shape_owner:
		ex.append(shape_owner.get_rid())
	if spot.bike is CollisionObject3D:
		ex.append((spot.bike as CollisionObject3D).get_rid())
	q.exclude = ex
	var hit := cam.get_world_3d().direct_space_state.intersect_ray(q)
	d["y"] = (hit["position"] as Vector3).y - UrbanSpot.ORIGIN.y if not hit.is_empty() else 0.0
	spot.move_piece(_sel)
	_update_outline()
	_fill_props()


func _delete() -> void:
	if _sel < 0:
		return
	_push_undo()
	spot.remove_piece(_sel)
	_select(-1)
	_say("Deleted (Ctrl+Z brings it back).")


func _duplicate() -> void:
	if _sel < 0:
		return
	_push_undo()
	var d: Dictionary = (spot.pieces[_sel] as Dictionary).duplicate(true)
	var b := Basis(Vector3.UP, deg_to_rad(float(d["r"])))
	var off := b * Vector3(2.0, 0, 0)
	d["x"] = _snap(float(d["x"]) + off.x)
	d["z"] = _snap(float(d["z"]) + off.z)
	_select(spot.add_piece(d))


func _set_param(key: String, dir: int) -> void:
	if _sel < 0:
		return
	var d: Dictionary = spot.pieces[_sel]
	var spec: Array = (UrbanSpot.CATALOG[d["t"]][2] as Dictionary)[key]
	var v := clampf(UrbanSpot.param(d, key) + float(spec[3]) * dir, float(spec[1]), float(spec[2]))
	_push_undo()
	d[key] = snappedf(v, float(spec[3]))
	spot.refresh(_sel)
	_update_outline.call_deferred()
	_fill_props()


## Where a test ride / the start goes: the ground in the middle of the screen, facing away from
## the camera.
func _here_xf() -> Transform3D:
	var p := _focus
	var hit := _ray(get_viewport().get_visible_rect().size * 0.5)
	if not hit.is_empty():
		p = hit["position"]
	p.y = _surface_y(p)
	var f := -cam.global_basis.z
	f.y = 0.0
	f = f.normalized() if f.length() > 0.01 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(f, Vector3.UP), p + Vector3(0, 0.05, 0))


func _set_start() -> void:
	_push_undo()
	var xf := _here_xf()
	var local := xf.origin - UrbanSpot.ORIGIN
	var f := -xf.basis.z
	spot.spawn = {"x": snappedf(local.x, 0.01), "y": snappedf(local.y - 0.05, 0.01), "z": snappedf(local.z, 0.01),
		"r": rad_to_deg(atan2(-f.x, -f.z))}
	_say("Start set: R and Ride now put you here.")


# ------------------------------------------------------------------ placing

func _arm_piece(key: String) -> void:
	if _arm == key:
		_disarm()
		return
	_disarm()
	_arm = key
	_ghost = spot.visual(UrbanSpot.new_piece(key, Vector3.ZERO, 0.0))
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(OUTLINE, 0.45)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost.material_override = m
	add_child(_ghost)
	_ghost.hide()
	if _rows.has(key):
		(_rows[key] as Button).button_pressed = true
	_select(-1)
	_say("Click to place a %s. Q / E turn it, Shift+click places more, right click or Esc stops." % String(UrbanSpot.CATALOG[key][0]).to_lower())


func _disarm() -> void:
	if _ghost:
		_ghost.queue_free()
		_ghost = null
	if _rows.has(_arm):
		(_rows[_arm] as Button).button_pressed = false
	_arm = ""


func _ghost_pos(screen: Vector2) -> Variant:
	var hit := _ray(screen)
	if hit.is_empty():
		return null
	var p: Vector3 = hit["position"]
	return Vector3(_snap(p.x - UrbanSpot.ORIGIN.x), snappedf(p.y - UrbanSpot.ORIGIN.y, 0.01), _snap(p.z - UrbanSpot.ORIGIN.z))


func _place(screen: Vector2, keep: bool) -> void:
	var pos: Variant = _ghost_pos(screen)
	if pos == null:
		return
	_push_undo()
	var key := _arm
	var i := spot.add_piece(UrbanSpot.new_piece(key, pos, _ghost_yaw))
	if not keep:
		_disarm()
		_select(i)
	_say("Placed. Drag it to move, Q / E to turn, the panel changes its size.")


# ------------------------------------------------------------------ input

func _input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventKey and event.pressed:
		var k := event as InputEventKey
		var handled := true
		var shift := k.shift_pressed
		match k.keycode:
			KEY_ESCAPE:
				if _arm != "":
					_disarm()
				else:
					close()
			KEY_B:
				close()
			KEY_Q:
				_turn(-(90.0 if shift else TURN))
			KEY_E:
				_turn(90.0 if shift else TURN)
			KEY_PAGEUP:
				_raise(0.5 if shift else 0.05)
			KEY_PAGEDOWN:
				_raise(-(0.5 if shift else 0.05))
			KEY_F:
				_drop()
			KEY_DELETE, KEY_BACKSPACE:
				_delete()
			KEY_T:
				close(true, _here_xf())
			KEY_Z:
				if k.ctrl_pressed:
					_undo_last()
			KEY_D:
				if k.ctrl_pressed:
					_duplicate()
			KEY_W, KEY_A, KEY_S, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_SHIFT, KEY_R, KEY_SPACE, KEY_ENTER, KEY_TAB:
				pass        # panning is polled in _process; keep these from the ride
			_:
				handled = false
		if handled:
			get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		get_viewport().set_input_as_handled()      # releases too, so the ride never sees half a press


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if _arm != "":
						_place(mb.position, mb.shift_pressed)
					else:
						var i := _hit_piece(_ray(mb.position))
						_select(i)
						if i >= 0:
							var d: Dictionary = spot.pieces[i]
							_drag_y = UrbanSpot.ORIGIN.y + float(d["y"])
							var ph: Variant = _plane_hit(mb.position, _drag_y)
							if ph != null:
								_dragging = true
								_drag_snapshot = _snapshot()
								_drag_off = UrbanSpot.ORIGIN + Vector3(float(d["x"]), float(d["y"]), float(d["z"])) - (ph as Vector3)
				else:
					if _dragging and _drag_snapshot == null:
						_fill_props()
					_dragging = false
			MOUSE_BUTTON_RIGHT:
				_orbit = mb.pressed
				if mb.pressed:
					_right_down = mb.position
				elif _arm != "" and mb.position.distance_to(_right_down) < 5.0:
					_disarm()          # a right click (not a look-round drag) stops placing
					_say("Stopped placing.")
			MOUSE_BUTTON_MIDDLE:
				_pan = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_dist *= 0.88
					_place_cam()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_dist /= 0.88
					_place_cam()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _orbit:
			_yaw -= mm.relative.x * 0.006
			_pitch -= mm.relative.y * 0.005
			_place_cam()
		elif _pan:
			var right := cam.global_basis.x
			var fwd := Vector3(-sin(_yaw), 0, -cos(_yaw))
			_focus += (-right * mm.relative.x + fwd * mm.relative.y) * _dist * 0.0018
			_place_cam()
		elif _dragging and _sel >= 0:
			var ph: Variant = _plane_hit(mm.position, _drag_y)
			if ph != null:
				var w := (ph as Vector3) + _drag_off - UrbanSpot.ORIGIN
				var d: Dictionary = spot.pieces[_sel]
				var nx := _snap(w.x)
				var nz := _snap(w.z)
				if nx != float(d["x"]) or nz != float(d["z"]):
					if _drag_snapshot != null:
						_push_undo(_drag_snapshot)
						_drag_snapshot = null
					d["x"] = nx
					d["z"] = nz
					spot.move_piece(_sel)
					_update_outline()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active:
		return
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		v.y += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		if not Input.is_physical_key_pressed(KEY_CTRL):
			v.x += 1.0
	if v != Vector2.ZERO:
		var speed := (2.5 if Input.is_physical_key_pressed(KEY_SHIFT) else 1.0) * maxf(_dist, 8.0) * 0.9
		var b := Basis(Vector3.UP, _yaw)
		_focus += b * Vector3(v.x, 0, v.y).normalized() * speed * delta
		_focus.y = lerpf(_focus.y, _surface_y(_focus), minf(delta * 6.0, 1.0))
		_place_cam()
	if _ghost:
		var mp := get_viewport().get_mouse_position()
		var over_ui := _over_panel(mp)
		var pos: Variant = null if over_ui else _ghost_pos(mp)
		_ghost.visible = pos != null
		if pos != null:
			_ghost.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(_ghost_yaw)), UrbanSpot.ORIGIN + (pos as Vector3))


func _over_panel(p: Vector2) -> bool:
	var panel := _layer.get_child(0) as Control
	return panel.get_global_rect().has_point(p)


# ------------------------------------------------------------------ panel

func _say(text: String) -> void:
	if _msg:
		_msg.text = text


func _build_ui() -> void:
	if _layer:
		return
	_outline = MeshInstance3D.new()
	_outline.mesh = ImmediateMesh.new()
	var om := StandardMaterial3D.new()
	om.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	om.albedo_color = OUTLINE
	om.no_depth_test = true
	_outline.material_override = om
	_outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_outline)

	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.04, 0.03, 0.86)
	sb.content_margin_left = 28
	sb.content_margin_right = 20
	sb.content_margin_top = 24
	sb.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	panel.offset_right = 330
	panel.theme = UiStyle.theme()
	_layer.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)
	col.add_child(UiStyle.heading("URBAN EDITOR", 40))
	col.add_child(UiStyle.label("Place, move and resize pieces. No dirt here.", 15, UiStyle.DIM))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 1)
	scroll.add_child(list)
	for group: String in UrbanSpot.GROUPS:
		var gl := UiStyle.label(group.to_upper(), 13, UiStyle.ACCENT_TEXT)
		gl.add_theme_font_override("font", UiStyle.bold_font())
		var pad := Control.new()
		pad.custom_minimum_size = Vector2(0, 8)
		list.add_child(pad)
		list.add_child(gl)
		for key: String in UrbanSpot.CATALOG:
			if UrbanSpot.CATALOG[key][1] != group:
				continue
			var b := _row_button(String(UrbanSpot.CATALOG[key][0]), 18)
			b.toggle_mode = true
			b.pressed.connect(_arm_piece.bind(key))
			list.add_child(b)
			_rows[key] = b
	_props = VBoxContainer.new()             # the selected piece's settings, always in view
	_props.add_theme_constant_override("separation", 1)
	col.add_child(_props)

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 1)
	col.add_child(actions)
	for a: Array in [["TEST RIDE HERE  (T)", func() -> void: close(true, _here_xf())],
			["SET START HERE", _set_start],
			["UNDO  (Ctrl+Z)", _undo_last],
			["RESET TO THE DEFAULT SPOT", _reset_spot],
			["DONE  (B)", func() -> void: close()]]:
		var b := _row_button(a[0], 18)
		b.pressed.connect(a[1])
		actions.add_child(b)
	_msg = UiStyle.label("", 15, UiStyle.TEXT)
	_msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_msg.custom_minimum_size = Vector2(280, 0)
	col.add_child(_msg)

	var help := UiStyle.label("Left click place / pick up · drag move · Q E turn · PgUp PgDn height · F sit down · Del delete · Ctrl+D copy · Ctrl+Z undo · right drag look · middle drag or WASD move · wheel zoom · T test · B done", 14, UiStyle.DIM)
	help.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	help.offset_left = 350
	help.offset_top = -34
	help.offset_bottom = -12
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	help.add_theme_constant_override("outline_size", 5)
	_layer.add_child(help)
	_layer.hide()


func _reset_spot() -> void:
	_push_undo()
	spot.reset_default()
	_select(-1)
	_say("Back to the default spot (Ctrl+Z undoes it).")


func _row_button(text: String, size_px: int) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_NONE
	UiStyle.style_button(b, size_px)
	b.add_theme_color_override("font_color", Color(UiStyle.TEXT, 0.7))
	b.add_theme_stylebox_override("pressed", UiStyle.pill(UiStyle.ACCENT))
	return b


func _fill_props() -> void:
	if _props == null:
		return
	for c in _props.get_children():
		c.queue_free()
	if _sel < 0 or _sel >= spot.pieces.size():
		return
	var d: Dictionary = spot.pieces[_sel]
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 10)
	_props.add_child(gap)
	var title := UiStyle.label("SELECTED: %s" % String(UrbanSpot.CATALOG[d["t"]][0]).to_upper(), 13, UiStyle.ACCENT_TEXT)
	title.add_theme_font_override("font", UiStyle.bold_font())
	_props.add_child(title)
	var spec: Dictionary = UrbanSpot.CATALOG[d["t"]][2]
	for key: String in spec:
		_props.add_child(_stepper("%s  %s" % [spec[key][4], _fmt(UrbanSpot.param(d, key), float(spec[key][3]))],
			_set_param.bind(key, -1), _set_param.bind(key, 1)))
	_props.add_child(_stepper("Turn  %d°" % roundi(float(d["r"])), _turn.bind(-TURN), _turn.bind(TURN)))
	_props.add_child(_stepper("Raise  %.2f m" % float(d["y"]), _raise.bind(-0.05), _raise.bind(0.05)))
	var row := HBoxContainer.new()
	for a: Array in [["COPY", _duplicate], ["SIT DOWN", _drop], ["DELETE", _delete]]:
		var b := _row_button(a[0], 15)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(a[1])
		row.add_child(b)
	_props.add_child(row)


static func _fmt(v: float, step: float) -> String:
	return str(int(v)) if step >= 1.0 else ("%.2f" % v if step < 0.1 else "%.1f" % v)


func _stepper(text: String, minus: Callable, plus: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := UiStyle.label(text, 16, UiStyle.TEXT)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.clip_text = true
	h.add_child(l)
	for pair: Array in [["-", minus], ["+", plus]]:
		var b := _row_button(pair[0], 18)
		b.custom_minimum_size = Vector2(38, 0)
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.pressed.connect(func() -> void:
			(pair[1] as Callable).call()
			_fill_props.call_deferred())
		h.add_child(b)
	return h
