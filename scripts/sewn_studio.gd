extends Control
## In-game pattern workbench, built independently of the riding scene.
signal finished(applied: bool, top: int)
const Pattern = preload("res://scripts/sewn_pattern.gd")
const Cloth = preload("res://scripts/sewn_cloth.gd")
const CuttingTable = preload("res://scripts/sewn_pattern_view.gd")
const BG := Color("#151917")
const PANEL := Color("#222925")
const INK := Color("#e8e8de")
const MUTED := Color("#96a49b")
static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
var top := 0
var fit := 30
var cfg: Dictionary
var pattern: Pattern
var sim: Cloth
var preview: RiderSkin
var cloth_node: MeshInstance3D
var seam_lines: MeshInstance3D
var viewport: SubViewport
var camera: Camera3D
var table: CuttingTable
var status: Label
var seam_info: Label
var seam_pick: OptionButton
var panel_pick: OptionButton
var panel_scale: HSlider
var panel_height: HSlider
var seam_toggle: Button
var controls: VBoxContainer
var fabric_mat: ShaderMaterial
var skin_img: Image
var designs := OptionButton.new()
var title_field := LineEdit.new()
var png_view := TextureRect.new()
var png_toggle := CheckButton.new()
var pending_upload := false
var playing := true
var layout := false
var show_pins := true
var speed := 0.0
var selected_panel := 0
var selected_seam := -1
var pose_mode := 0
var yaw := -0.23
var zoom := 1.68
var ride_pose: Array[Transform3D] = []
var active_dialog: FileDialog
var _pending := false
var _closed := false

func _init(initial_top := 0, initial_fit := 30, source: RiderSkin = null) -> void:
	top = initial_top if initial_top in [0, 1, 2, 3] else 0
	fit = initial_fit
	if source:
		for i in source.skeleton.get_bone_count():
			ride_pose.append(source.skeleton.get_bone_pose(i))

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = UiStyle.theme()
	cfg = Pattern.saved(top)
	skin_img = Pattern.load_skin(top)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	column.add_child(header)
	header.add_child(_label("CLOTH LAB", 30, INK))
	var template_pick := OptionButton.new()
	for name in ["T-shirt", "Long-sleeve jersey", "Long tee", "Hoodie"]: template_pick.add_item(name)
	template_pick.selected = top
	template_pick.item_selected.connect(_change_top)
	header.add_child(template_pick)
	var space := Control.new()
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(space)
	header.add_child(_button("Export pattern", func(): _file("pattern")))
	header.add_child(_button("PNG template", func(): _file("png")))
	header.add_child(_button("Import pattern", func(): _file("import")))
	header.add_child(_button("Import PNG", func(): _file("skin")))
	header.add_child(_button("Discard / back", func(): close(false)))
	var shelf := HBoxContainer.new()
	column.add_child(shelf)
	designs.fit_to_longest_item = false
	designs.clip_text = true
	designs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	designs.item_selected.connect(_load_design)
	shelf.add_child(designs)
	title_field.placeholder_text = "Design name"
	title_field.max_length = 60
	title_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shelf.add_child(title_field)
	shelf.add_child(_button("Save design", _save_design))
	var work := HBoxContainer.new()
	work.size_flags_vertical = Control.SIZE_EXPAND_FILL
	work.add_theme_constant_override("separation", 10)
	column.add_child(work)
	var live_box := VBoxContainer.new()
	live_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	live_box.size_flags_stretch_ratio = 1.15
	work.add_child(live_box)
	live_box.add_child(_label("3D FITTING", 15, MUTED))
	var vc := SubViewportContainer.new()
	vc.stretch = true
	vc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vc.mouse_filter = Control.MOUSE_FILTER_STOP
	vc.gui_input.connect(_orbit)
	live_box.add_child(vc)
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vc.add_child(viewport)
	_make_preview()
	var views := HBoxContainer.new()
	live_box.add_child(views)
	var pose := OptionButton.new()
	for name in ["Relaxed", "T-pose", "Riding pose"]: pose.add_item(name)
	if ride_pose.is_empty(): pose.set_item_disabled(2, true)
	pose.item_selected.connect(func(i: int): pose_mode = i; _set_pose(); sim.reset())
	views.add_child(pose)
	views.add_child(_button("Drape / assembly", func(): layout = not layout; _set_pose(); sim.reset(); _draw_cloth()))
	var pins := CheckButton.new()
	pins.text = "Anchors"
	pins.button_pressed = true
	pins.toggled.connect(func(on: bool): show_pins = on; table.show_pins = on; table.queue_redraw(); _draw_lines())
	views.add_child(pins)
	views.add_child(_button("Reset view", func(): yaw = -0.23; zoom = 1.68; _camera()))
	var cut_box := VBoxContainer.new()
	cut_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cut_box.size_flags_stretch_ratio = 1.0
	work.add_child(cut_box)
	var cut_header := HBoxContainer.new()
	cut_box.add_child(cut_header)
	cut_header.add_child(_label("CUTTING TABLE", 15, MUTED))
	var grid := CheckButton.new()
	grid.text = "Mesh"
	grid.toggled.connect(func(on: bool): table.show_mesh = on; table.queue_redraw())
	cut_header.add_child(grid)
	table = CuttingTable.new()
	table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	table.panel_selected.connect(_select_panel)
	cut_box.add_child(table)
	png_toggle.text = "PNG"
	png_toggle.toggled.connect(func(on: bool): png_view.visible = on; table.visible = not on)
	cut_header.add_child(png_toggle)
	png_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	png_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	png_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cut_box.add_child(png_view)
	var side := ScrollContainer.new()
	side.custom_minimum_size.x = 275
	side.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	work.add_child(side)
	controls = VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_theme_constant_override("separation", 7)
	side.add_child(controls)
	var footer := HBoxContainer.new()
	column.add_child(footer)
	var play := CheckButton.new()
	play.text = "Simulate"
	play.button_pressed = true
	play.toggled.connect(func(on: bool): playing = on)
	footer.add_child(play)
	footer.add_child(_button("Reset cloth", func(): sim.reset(); _tick(1.0/60.0)))
	footer.add_child(_label("Test airflow", 14, MUTED))
	var air := HSlider.new()
	air.min_value = 0
	air.max_value = 25
	air.step = 1
	air.custom_minimum_size.x = 160
	var wind_text := _label("0 m/s", 14, INK)
	air.value_changed.connect(func(v: float): speed = v; wind_text.text = "%d m/s" % v)
	footer.add_child(air)
	footer.add_child(wind_text)
	status = _label("", 13, MUTED)
	status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(status)
	footer.add_child(_button("Save & wear", _apply, true))
	_rebuild_controls()
	_build()
	_refresh_shelf()

func _label(t: String, px: int, color: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", px)
	l.add_theme_color_override("font_color", color)
	return l

func _button(t: String, cb: Callable, accent := false) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size.y = 32
	UiStyle.style_button(b, 14, not accent)
	b.pressed.connect(cb)
	return b

func _make_preview() -> void:
	var look := GarageLook.get_look().duplicate()
	look.top_style = 0
	look.bottom_style = 6
	look.armor = 0
	look.helmet = 2
	preview = RiderSkin.for_other_rider(look)
	preview.external_cloth = true
	viewport.add_child(preview)
	preview.set_process(false)
	var hide_mat := ShaderMaterial.new()
	hide_mat.shader = Shader.new()
	hide_mat.shader.code = "shader_type spatial; void fragment() { discard; }"
	for i in preview.mesh_instance.mesh.get_surface_count():
		if preview.mesh_instance.mesh.surface_get_material(i) == RiderSkin.mat("shirt"):
			preview.mesh_instance.set_surface_override_material(i, hide_mat)
	fabric_mat = (RiderSkin.mat("shirt") as ShaderMaterial).duplicate()
	fabric_mat.set_shader_parameter("hem_motion", Vector3.ZERO)
	cloth_node = MeshInstance3D.new()
	viewport.add_child(cloth_node)
	seam_lines = MeshInstance3D.new()
	viewport.add_child(seam_lines)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#353c38")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#dedfd7")
	env.ambient_light_energy = 0.65
	camera = Camera3D.new()
	camera.environment = env
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	viewport.add_child(camera)
	camera.current = true
	for angles in [Vector3(-35, -35, 0), Vector3(-20, 130, 0)]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = angles
		light.light_energy = 0.85
		viewport.add_child(light)
	_camera()
	_set_pose()

func _camera() -> void:
	var focus := Vector3(0, 1.06, 0)
	camera.position = focus + Vector3(sin(yaw) * 3.0, 0.16, -cos(yaw) * 3.0)
	camera.look_at(focus)
	camera.size = zoom

func _orbit(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & (MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT):
		yaw -= event.relative.x * 0.012
		_camera()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom + (-0.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 0.12), 0.85, 2.3)
			_camera()

func _set_pose() -> void:
	var sk := preview.skeleton
	var rests := RiderSkin.rest_poses()
	for i in rests.size(): sk.set_bone_pose(i, rests[i])
	if pose_mode == 2 and not layout and not ride_pose.is_empty():
		for i in ride_pose.size(): sk.set_bone_pose(i, ride_pose[i])
	else:
		var angle := PI / 2.0 if layout or pose_mode == 1 else deg_to_rad(20)
		for side in 2:
			var s := -1.0 if side == 0 else 1.0
			var first := RiderSkin.B.UA_L + side * 3
			var joint := rests[first].origin
			var rot := Basis(Vector3.BACK, s * angle)
			var xf := Transform3D(rot, joint - rot * joint)
			for i in range(first, first + 3): sk.set_bone_pose(i, xf * rests[i])

func _change_top(i: int) -> void:
	top = i
	cfg = Pattern.saved(top)
	skin_img = Pattern.load_skin(top)
	selected_panel = 0
	selected_seam = -1
	_rebuild_controls()
	_build()
	_refresh_shelf()

func _rebuild_controls() -> void:
	for child in controls.get_children():
		controls.remove_child(child)
		child.queue_free()
	controls.add_child(_label("GARMENT FIT", 17, INK))
	for entry in [["width", "Bagginess / width"], ["length", "Body length"], ["sleeve", "Sleeve length"], ["thickness_mm", "Thickness (mm)"], ["stretch", "Stretch"], ["bend", "Bending stiffness"], ["damping", "Damping"], ["wind", "Air response"], ["shoulder", "Shoulder support"]]:
		var key: String = entry[0]
		var limit: Array = Pattern.LIMITS[key]
		var control := _slider(entry[1], limit[0], limit[1], float(cfg[key]), func(v: float): cfg[key] = v; _schedule())
		control.name = key
	controls.add_child(HSeparator.new())
	controls.add_child(_label("PANELS", 17, INK))
	panel_pick = OptionButton.new()
	for name in Pattern.TITLES: panel_pick.add_item(name)
	panel_pick.selected = selected_panel
	panel_pick.item_selected.connect(_select_panel)
	controls.add_child(panel_pick)
	panel_scale = _slider("Cut width", 0.90, 1.12, float(cfg.panel_width.get(Pattern.IDS[selected_panel], 1.0)), func(v: float):
		cfg.panel_width[Pattern.IDS[selected_panel]] = v
		_schedule())
	panel_height = _slider("Cut height", 0.90, 1.12, float(cfg.panel_height.get(Pattern.IDS[selected_panel], 1.0)), func(v: float):
		cfg.panel_height[Pattern.IDS[selected_panel]] = v
		_schedule())
	controls.add_child(HSeparator.new())
	controls.add_child(_label("SEAM CONNECTIONS", 17, INK))
	seam_pick = OptionButton.new()
	seam_pick.item_selected.connect(func(i: int):
		selected_seam = i - 1
		_inspect_seam())
	controls.add_child(seam_pick)
	seam_info = _label("", 14, MUTED)
	seam_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	controls.add_child(seam_info)
	seam_toggle = _button("Unsew", _toggle_seam)
	controls.add_child(seam_toggle)
	controls.add_child(HSeparator.new())
	controls.add_child(_label("CUSTOM SKIN", 17, INK))
	controls.add_child(_button("Use Garage colours", func(): skin_img = null; cfg.erase("black_trim"); _build(); _refresh_shelf()))
	controls.add_child(_button("Restore standard cut", func():
		var trim := bool(cfg.get("black_trim", false))
		cfg = Pattern.defaults(top)
		if trim: cfg.black_trim = true
		selected_seam = -1
		_rebuild_controls()
		_build()))

func _slider(name: String, lo: float, hi: float, v: float, cb: Callable) -> HSlider:
	var line := HBoxContainer.new()
	var name_l := _label(name, 14, MUTED)
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(name_l)
	var val := _label("%.2f" % v, 14, INK)
	line.add_child(val)
	controls.add_child(line)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = 0.01
	slider.value = v
	slider.set_meta("value_label", val)
	slider.value_changed.connect(func(x: float): val.text = "%.2f" % x; cb.call(x))
	controls.add_child(slider)
	return slider

func _schedule() -> void:
	if not _pending:
		_pending = true
		_build.call_deferred()

func _build() -> void:
	_pending = false
	if _closed:
		return
	pattern = Pattern.new(top, cfg, fit)
	fabric_mat.set_shader_parameter("fabric", 2 if top == 3 else (1 if top == 1 else 0))
	fabric_mat.set_shader_parameter("top_long", pattern.long_sleeves())
	fabric_mat.set_shader_parameter("panel_live", false)
	fabric_mat.set_shader_parameter("has_sewn_skin", skin_img != null)
	fabric_mat.set_shader_parameter("black_trim", top == 3 and skin_img != null and cfg.get("black_trim", false))
	if skin_img:
		var img := skin_img.duplicate() as Image
		img.generate_mipmaps()
		fabric_mat.set_shader_parameter("sewn_skin", ImageTexture.create_from_image(img))
	sim = Cloth.new(pattern, fabric_mat)
	table.pattern = pattern
	table.selected = selected_panel
	seam_pick.clear()
	seam_pick.add_item("Choose a connection")
	for seam in pattern.seams:
		seam_pick.add_item(seam.name + ("  · open" if not seam.closed else ""))
	seam_pick.selected = selected_seam + 1
	_inspect_seam()
	_tick(1.0 / 60.0)
	status.text = "%d particles · %d / %d seams sewn" % [sim.p.size(), pattern.seams.size() - cfg.open_seams.size(), pattern.seams.size()]
	if not RiderSkin.cloth_lab: status.text += " · To wear it on the bike, turn on Settings > Visuals > Graphics > More options > Cloth Lab shirts."
	if int(GarageLook.get_look().armor) in [1, 3]: status.text += " · Remove chest armour to wear simulated fabric."

func _select_panel(i: int) -> void:
	selected_panel = i
	panel_pick.selected = i
	panel_scale.set_value_no_signal(float(cfg.panel_width.get(Pattern.IDS[i], 1.0)))
	panel_height.set_value_no_signal(float(cfg.panel_height.get(Pattern.IDS[i], 1.0)))
	(panel_scale.get_meta("value_label") as Label).text = "%.2f" % panel_scale.value
	(panel_height.get_meta("value_label") as Label).text = "%.2f" % panel_height.value
	table.selected = i
	table.queue_redraw()
	_draw_lines()

func _inspect_seam() -> void:
	table.seam_selected = selected_seam
	table.queue_redraw()
	seam_toggle.disabled = selected_seam < 0
	if selected_seam < 0:
		seam_info.text = "Select a seam to see the joined edges and stitch points."
	else:
		var seam: Dictionary = pattern.seams[selected_seam]
		seam_info.text = "%s · %s\n%s · %s\n%.1f / %.1f cm · %d stitches" % [pattern.panels[seam.panel_a].name, seam.edge_a, pattern.panels[seam.panel_b].name, seam.edge_b, pattern.edge_length(seam.a) * 100, pattern.edge_length(seam.b) * 100, seam.a.size()]
		seam_toggle.text = "Unsew selected edge" if seam.closed else "Sew selected edge"
	_draw_lines()

func _toggle_seam() -> void:
	if selected_seam < 0: return
	var seam: Dictionary = pattern.seams[selected_seam]
	if seam.closed: cfg.open_seams.append(seam.name)
	else: cfg.open_seams.erase(seam.name)
	_build()

func _draw_lines() -> void:
	if not seam_lines or not sim or not (layout or show_pins or selected_seam >= 0):
		if seam_lines: seam_lines.mesh = null
		return
	var points := sim.layout_positions() if layout else sim.render_positions
	if not sim.ready or points.is_empty():
		return
	var lines := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = ACCENT
	mat.no_depth_test = true
	lines.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	var total := 0
	if show_pins:
		for i in pattern.rest.size():
			if pattern.pin[i] <= 0.0: continue
			var p := points[i]
			for axis in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
				lines.surface_add_vertex(p - axis * 0.008)
				lines.surface_add_vertex(p + axis * 0.008)
				total += 2
		for side in 2:
			var edge: PackedInt32Array = pattern.panels[side + 2].edges.cuff
			for i in range(1, edge.size()):
				lines.surface_add_vertex(points[edge[i - 1]])
				lines.surface_add_vertex(points[edge[i]])
				total += 2
	if selected_seam >= 0:
		var seam: Dictionary = pattern.seams[selected_seam]
		for i in seam.a.size():
			if layout or not seam.closed:
				lines.surface_add_vertex(points[seam.a[i]])
				lines.surface_add_vertex(points[seam.b[i]])
				total += 2
			elif i > 0:
				lines.surface_add_vertex(points[seam.a[i - 1]])
				lines.surface_add_vertex(points[seam.a[i]])
				total += 2
	if total > 0:
		lines.surface_end()
		seam_lines.mesh = lines
	else:
		seam_lines.mesh = null

func _draw_cloth() -> void:
	cloth_node.mesh = sim.update_mesh(layout)
	_draw_lines()

func _tick(dt: float) -> void:
	if sim.advance(dt, preview.skeleton, Vector3.BACK * speed, Vector3.DOWN * 9.81):
		_draw_cloth()

func _process(dt: float) -> void:
	if playing and not layout and sim:
		_tick(dt)

func _file(kind: String) -> void:
	if is_instance_valid(active_dialog):
		active_dialog.queue_free()
	var dlg := FileDialog.new()
	active_dialog = dlg
	dlg.access = FileDialog.ACCESS_FILESYSTEM
	dlg.file_mode = FileDialog.FILE_MODE_OPEN_FILE if kind in ["import", "skin"] else FileDialog.FILE_MODE_SAVE_FILE
	dlg.filters = PackedStringArray(["*.png ; PNG image"] if kind in ["skin", "png"] else ["*.json ; Loam pattern"])
	dlg.current_file = "loam_" + str(top) + (".png" if kind in ["skin", "png"] else ".json")
	dlg.file_selected.connect(func(path: String): _file_selected(kind, path); dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered_ratio(0.75)

func _file_selected(kind: String, path: String) -> void:
	match kind:
		"pattern":
			status.text = "Pattern JSON exported." if pattern.export_pattern(path) else "Could not write pattern."
		"png":
			status.text = "Add artwork on a new layer, hide the guides, then import the PNG." if pattern.export_png(path) else "Could not write PNG."
		"import":
			var f := FileAccess.open(path, FileAccess.READ)
			if not f or f.get_length() > 262144:
				status.text = "Invalid pattern file."
				return
			var data := Pattern.validate(JSON.parse_string(f.get_as_text()), top)
			if data.is_empty():
				status.text = "Incompatible pattern. Choose the matching garment type."
				return
			cfg = data
			_rebuild_controls()
			_build()
		"skin":
			var f := FileAccess.open(path, FileAccess.READ)
			if not f or f.get_length() > 33554432:
				status.text = "PNG must be smaller than 32 MB."
				return
			var img := Image.load_from_file(path)
			if not Pattern.valid_skin(img, top):
				status.text = "Use a 2:3 or square hoodie PNG, max 4096 px." if top == 3 else "Use a square PNG up to 4096 px."
				return
			img.convert(Image.FORMAT_RGBA8)
			pattern.orient_png(img)
			cfg.erase("black_trim")
			skin_img = img
			_build()
			pending_upload = true
			title_field.text = path.get_file().get_basename().left(60)
			designs.select(0)
			_preview_png(true)
			status.text = "Save design to keep a copy, or Save & wear."

func _preview_png(show_image: bool) -> void:
	png_view.texture = null
	png_toggle.disabled = skin_img == null
	if skin_img:
		var original := skin_img.duplicate() as Image
		pattern.orient_png(original)
		png_view.texture = ImageTexture.create_from_image(original)
	png_view.visible = show_image and skin_img != null
	table.visible = not png_view.visible
	png_toggle.set_pressed_no_signal(png_view.visible)

func _folder() -> String:
	return "user://cloth_wardrobe/%d/" % top

func _refresh_shelf(active := "") -> void:
	pending_upload = false
	title_field.text = active
	designs.clear()
	designs.add_item("Saved designs")
	designs.set_item_disabled(0, true)
	if DirAccess.dir_exists_absolute(_folder()):
		for file in DirAccess.get_files_at(_folder()):
			if file.ends_with(".json") and FileAccess.file_exists(_folder() + file.get_basename() + ".png"):
				designs.add_item(file.get_basename())
				if file.get_basename() == active:
					designs.select(designs.item_count - 1)
	_preview_png(active != "")

func _save_design() -> bool:
	if not skin_img:
		status.text = "Import a PNG first."
		return false
	var base := title_field.text.strip_edges().validate_filename().left(60).trim_suffix(".")
	if base.is_empty() or base == ".":
		status.text = "Enter a design name."
		return false
	var label := base
	var number := 2
	while FileAccess.file_exists(_folder() + label + ".json") or FileAccess.file_exists(_folder() + label + ".png"):
		label = "%s (%d)" % [base, number]
		number += 1
	var path := _folder() + label
	if DirAccess.make_dir_recursive_absolute(_folder()) != OK or skin_img.save_png(path + ".png") != OK:
		status.text = "Could not save artwork."
		return false
	var file := FileAccess.open(path + ".json", FileAccess.WRITE)
	if not file or not file.store_string(JSON.stringify(cfg)):
		DirAccess.remove_absolute(path + ".png")
		status.text = "Could not save pattern."
		return false
	file.close()
	_refresh_shelf(label)
	status.text = "Saved " + label
	return true

func _load_design(index: int) -> void:
	if index <= 0: return
	var label := designs.get_item_text(index)
	var path := _folder() + label
	var data := Pattern.validate(JSON.parse_string(FileAccess.get_file_as_string(path + ".json")), top)
	var img := Image.load_from_file(path + ".png")
	if data.is_empty() or not Pattern.valid_skin(img, top):
		status.text = "Could not open design."
		designs.select(0)
		return
	cfg = data
	skin_img = img
	title_field.text = label
	pending_upload = false
	selected_panel = 0
	selected_seam = -1
	_rebuild_controls()
	_build()
	_preview_png(true)

func _apply() -> void:
	if not cfg.open_seams.is_empty():
		status.text = "Sew every open edge before wearing the garment."
		return
	if pending_upload and not _save_design(): return
	if skin_img:
		if skin_img.save_png(Pattern.skin_path(top)) != OK:
			status.text = "Could not save your skin."
			return
	elif FileAccess.file_exists(Pattern.skin_path(top)):
		DirAccess.remove_absolute(Pattern.skin_path(top))
	if not Pattern.save_settings(top, cfg):
		status.text = "Could not save the pattern."
		return
	close(true)

func close(applied: bool) -> void:
	if _closed: return
	_closed = true
	finished.emit(applied, top)
	queue_free()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close(false)
