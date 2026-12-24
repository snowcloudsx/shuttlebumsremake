class_name Garage
extends Control
## Garage (from the main menu): dress the rider and paint the bike. Changes show live on the
## rider and bike behind the panel, through a turntable camera you can drag.
## Tabs:
##   RIDER   stock kits, then one row per colour showing just the current colour (click it
##           to open the palette), helmet / goggles, skin and hair.
##   BIKE    stock paint, then frame / accents / decals / fork colours and finish.
##   DESIGN  draw your own gear on the shirt, trousers or helmet (GarageDesigner).
##   UPLOAD  put a photo on your gear, and share this outfit with the community.
##   OUTFITS community outfits: browse, search and wear them.
##   MOVES   how the rider moves (Movesets): pick or make a moveset, the trick buttons, how tricks
##           look (playing on the bike), the body positions, and sharing movesets.
## In the house (stage = the House) it opens where you are instead of the showroom: "shop" at the
## workbench (Bike, Moves: the real bike in its work stand, and you go and do each change to it)
## or "closet" at the mirror (the outfit tabs, on you). Moves still shows the showroom.

signal closed
signal body_requested      # Moves > Stance, whips and body positions (hud.gd swaps to the pose editor)

const ORANGE := Color("#d4743c")       # clay (Loam palette, UiStyle)
const PANEL_W := 500.0
const TAB_NAMES := ["RIDER", "BIKE", "MOVES", "DESIGN", "UPLOAD", "OUTFITS"]
enum { RIDER, BIKE, MOVES, DESIGN, UPLOAD, OUTFITS }

var bike: Node3D
var _look: Dictionary
var _tab := 0
var _tabs: Array[Button] = []
var _list: VBoxContainer          # where rows go: the tab, or the open fold's body
var _tab_list: VBoxContainer      # the tab itself
var _folds_open := {}             # fold title -> open (remembered while the Garage is open)
var _scroll: ScrollContainer
var _cam: Camera3D
var _prev_cam: Camera3D
var _yaw := 2.35
var _pitch := 0.16
var _dist := 4.4
var _dragging := false
var _kit_buttons: Array[Button] = []
var _design := ""          # "shirt" / "pants" / "helmet" while the outfit designer is open
var _designer: GarageDesigner
var _cloth_studio: Control
var _focus := Vector3.ZERO     # smoothed camera target
var _want_dist := 4.4
var _want_yaw := NAN           # NAN = free (auto-turn / drag)
var _painting3d := false
var _open_palette: Control         # the one colour palette that's open (one at a time)
var _status: Label                 # Upload / Outfits messages
var _outfit_sort := "new"
var _outfit_search := ""
var _thumbs := {}
var _confirm_delete := 0
var _reset_button: Button
var stage = null                  # (a House, untyped: no class cycle) set before it's added: the Garage is in the house (see above)
var stage_mode := ""              # "shop" / "closet"
var _snap := {}                   # the look as last applied: what a change changed


func _init(the_bike: Node3D) -> void:
	bike = the_bike


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	process_mode = Node.PROCESS_MODE_ALWAYS
	_look = GarageLook.get_look()
	_snap = _look.duplicate()
	if stage:
		stage.stage_begin(stage_mode)
		_yaw = PI - 0.5 if stage_mode == "closet" else 0.85
		_pitch = 0.10 if stage_mode == "closet" else 0.2
		_want_dist = _home_dist()
		_dist = _want_dist
	else:
		_enter_showroom()
	_build_ui()
	_setup_camera()
	_show_tab(_tab_ok(0))


## Esc / (B): leave the designer first, then the Garage.
func back() -> void:
	if is_instance_valid(_cloth_studio):
		_cloth_studio.close(false)
		return
	if _design != "":
		_design = ""
		_show_tab(_tab)
	else:
		close()


func close() -> void:
	GarageLook.save()
	_leave_showroom()
	if stage:
		stage.stage_end()
	if _prev_cam and is_instance_valid(_prev_cam):
		_prev_cam.current = true
	if _cam:
		_cam.queue_free()
		_cam = null
	set_process(false)
	closed.emit()


# ------------------------------------------------------------------ showroom

## The Garage shows the bike and rider upright, alone in the sky: high above wherever they
## were (the fog hides the ground that far down), so the map, a crash or the trail never
## clutter the preview. Everything goes back exactly as it was when the Garage closes.
const SHOWROOM_LIFT := 900.0
var _saved_xf := Transform3D()
var _saved_freeze := false
var _in_showroom := false


func _enter_showroom() -> void:
	var b := bike as Bike
	if b == null or _in_showroom:
		return
	var main := get_tree().current_scene
	if b.is_crashed and main and main.has_method("reset_bike"):
		main.call("reset_bike")          # a crashed bike comes back upright with its rider
	_saved_xf = b.global_transform
	_saved_freeze = b.freeze
	var yaw := Vector3(-_saved_xf.basis.z.x, 0.0, -_saved_xf.basis.z.z)
	yaw = yaw.normalized() if yaw.length_squared() > 0.01 else Vector3.FORWARD
	var at := Transform3D(Basis.looking_at(yaw, Vector3.UP), _saved_xf.origin + Vector3.UP * SHOWROOM_LIFT)
	b.preview_pose("neutral", at)
	b.reset_physics_interpolation()
	_in_showroom = true


func _leave_showroom() -> void:
	var b := bike as Bike
	if b == null or not _in_showroom:
		return
	_in_showroom = false
	b.end_preview()
	b.global_transform = _saved_xf
	b.freeze = _saved_freeze
	b.linear_velocity = Vector3.ZERO
	b.angular_velocity = Vector3.ZERO
	b.reset_physics_interpolation()
	if b.rider:
		b.rider.update_pose()


# ------------------------------------------------------------------ preview camera

func _setup_camera() -> void:
	_prev_cam = get_viewport().get_camera_3d()
	_cam = Camera3D.new()
	_cam.fov = 38.0 if stage == null else (56.0 if stage_mode == "closet" else 48.0)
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
		if _here():
			return stage.stage_focus()
		return bike.global_position + Vector3.UP * 0.62
	var s := sk.skeleton
	var bone := func(b: int) -> Transform3D: return s.global_transform * s.get_bone_global_pose(b)
	match _design:
		"shirt":
			return (bone.call(RiderSkin.B.CHEST) as Transform3D).origin
		"pants":
			var hip: Vector3 = (bone.call(RiderSkin.B.PELVIS) as Transform3D).origin
			var knees: Vector3 = ((bone.call(RiderSkin.B.SH_L) as Transform3D).origin + (bone.call(RiderSkin.B.SH_R) as Transform3D).origin) * 0.5
			return hip.lerp(knees, 0.6)
		"helmet", "beanie":
			return (bone.call(RiderSkin.B.HEAD) as Transform3D) * Vector3(0, 0.19, 0)
	return bike.global_position + Vector3.UP * 0.62


## The rider shown in the garage (the live skin nearest the bike).
func _rider() -> RiderSkin:
	if stage_mode == "closet":
		return stage.get("walker").skin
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
	var heading: Vector3 = stage.stage_heading() if _here() else -bike.global_transform.basis.z
	heading.y = 0.0
	var base := atan2(heading.x, heading.z)
	var dir := Vector3(sin(base + _yaw) * cos(_pitch), sin(_pitch), cos(base + _yaw) * cos(_pitch))
	var reach: float = stage.room(target, dir * _dist) if _here() else _dist        # (walls pull it in)
	_cam.global_position = target + dir * reach
	_cam.look_at(target, Vector3.UP)
	_cam.h_offset = -0.75 * _dist / 3.5     # keep the subject clear of the panel at any zoom


func _process(delta: float) -> void:
	_tick_hub_preview(delta)
	var k := 1.0 - exp(-delta * 6.0)
	if not is_nan(_want_yaw):
		_yaw = lerp_angle(_yaw, _want_yaw, k)
	elif not _dragging and _design == "" and not _here():
		_yaw += delta * 0.12
	if _here() and _design == "":
		_want_dist = _home_dist()
		if stage_mode == "shop" and not _dragging:          # framing the job you're doing
			_want_yaw = stage.stage_yaw()
			_pitch = lerpf(_pitch, stage.stage_pitch(), k)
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
			JOY_BUTTON_LEFT_SHOULDER: _show_tab(_tab_ok(posmod(_tab - 1, TAB_NAMES.size()), -1))
			JOY_BUTTON_RIGHT_SHOULDER: _show_tab(_tab_ok(posmod(_tab + 1, TAB_NAMES.size()), 1))


# ------------------------------------------------------------------ layout

func _build_ui() -> void:
	theme = UiStyle.theme()      # drop-downs, check boxes and sliders in the menus' style
	var g := Gradient.new()
	g.set_color(0, Color(0.05, 0.035, 0.025, 0.92))
	g.set_color(1, Color(0.05, 0.035, 0.025, 0.0))
	g.add_point(0.62, Color(0.05, 0.035, 0.025, 0.78))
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
	var title := _text({"shop": "WORKSHOP", "closet": "CLOSET"}.get(stage_mode, "GARAGE"), 76, UiStyle.TEXT)
	title.add_theme_font_override("font", UiStyle.heavy_font())
	title.add_theme_constant_override("line_spacing", -14)
	panel.add_child(title)
	panel.add_child(_text({"shop": "TUNE AND PAINT THE BIKE", "closet": "WHAT TO WEAR"}.get(stage_mode, "DRESS THE RIDER  ·  PAINT THE BIKE"), 15, ORANGE))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	panel.add_child(tabs)
	for i in TAB_NAMES.size():
		var b := _button(TAB_NAMES[i], func() -> void:
			_design = ""
			_show_tab(i), 18)
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.text = String(TAB_NAMES[i]).to_upper()
		tabs.add_child(b)
		_tabs.append(b)
		b.visible = _tab_ok(i) == i
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(_scroll)
	_tab_list = VBoxContainer.new()
	_tab_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tab_list.add_theme_constant_override("separation", 6)
	_scroll.add_child(_tab_list)
	_list = _tab_list
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	panel.add_child(bottom)
	var done := _button("DONE", close, 26, true)
	done.custom_minimum_size = Vector2(180, 50)
	bottom.add_child(done)
	_reset_button = _button("Reset tab", _reset_tab, 20)
	_reset_button.custom_minimum_size = Vector2(140, 50)
	_reset_button.theme_type_variation = "ButtonDark"
	UiStyle.style_button(_reset_button, 20, true)
	bottom.add_child(_reset_button)
	UiStyle.add_pointer(panel)
	var hint := _text(("Drag to look around" if stage else "Drag the bike to turn it") + " · wheel to zoom · Esc / (B) back", 12, Color(1, 1, 1, 0.5))
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.offset_left = -420
	hint.offset_top = -40
	add_child(hint)


func _show_tab(i: int) -> void:
	_tab = i
	if stage_mode == "shop":              # Moves plays tricks on the bike: in the showroom
		if i == MOVES:
			_enter_showroom()
		else:
			_leave_showroom()
	_play(_trick_shown if i == MOVES else 0)
	for k in _tabs.size():
		_tabs[k].button_pressed = k == i
		_style(_tabs[k], k == i)
	_list = _tab_list
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_kit_buttons.clear()
	_open_palette = null
	_status = null
	if _reset_button:
		_reset_button.visible = i in [RIDER, BIKE, DESIGN] and _design == ""
		_reset_button.text = "CLEAR DRAWINGS" if i == DESIGN else "RESET TAB"
	_confirm_delete = 0
	if _designer != null and _design == "":
		_want_yaw = NAN        # leaving the designer: back to the slow turntable
		_want_dist = _home_dist()
		_pitch = 0.16
	_designer = null
	if _design != "":
		var d := GarageDesigner.new(_design, _style)
		d.finished.connect(back)
		d.view_requested.connect(func(yaw: float) -> void: _want_yaw = yaw)
		_list.add_child(d)
		_designer = d
		_want_dist = {"shirt": 1.7, "pants": 2.1, "helmet": 1.0, "beanie": 0.9}[_design]
		_want_yaw = {"helmet": 0.55, "beanie": 0.35}.get(_design, 0.0)
		_pitch = 0.12
	else:
		match i:
			RIDER: _build_rider()
			BIKE: _build_bike()
			MOVES: _build_moves()
			DESIGN: _build_design()
			UPLOAD: _build_upload()
			OUTFITS: _build_outfits()
	_scroll.scroll_vertical = 0
	if not _kit_buttons.is_empty():
		var first := _kit_buttons[0]
		(func() -> void:
			if is_instance_valid(first) and first.is_inside_tree():
				first.grab_focus()).call_deferred()


func _reset_tab() -> void:
	if _tab in [OUTFITS, UPLOAD, MOVES]:
		return
	if _tab == DESIGN:
		for layer: String in GarageLook.ART:
			GarageLook.set_art(layer, null)
		_changed()
		_show_tab(_tab)
		return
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
	_link("Cloth Lab — cut & sew", _open_cloth_studio)
	_kits("Stock kit", GarageLook.KITS, "kit", func(i: int) -> void: GarageLook.use_kit(_look, i))
	_fold("TOP")
	_choice("Style", "top_style", GarageLook.TOP_STYLES, true)
	_fit_row("top_fit")
	_choice("Pattern", "top_pattern", GarageLook.TOP_PATTERNS, true)
	_colors("Main colour", "top_a", GarageLook.SWATCHES, true)
	_colors("Second colour", "top_b", GarageLook.SWATCHES, true)
	_colors("Accent colour", "top_c", GarageLook.SWATCHES, true)
	_fold("TROUSERS")
	_choice("Style", "bottom_style", GarageLook.BOTTOM_STYLES, true)
	_fit_row("bottom_fit")
	_choice("Pattern", "bottom_pattern", GarageLook.BOTTOM_PATTERNS, true)
	_colors("Main colour", "bottom_a", GarageLook.SWATCHES, true)
	_colors("Second colour", "bottom_b", GarageLook.SWATCHES, true)
	_colors("Accent colour", "bottom_c", GarageLook.SWATCHES, true)
	_fold("PROTECTION")
	_choice("Armour", "armor", GarageLook.ARMOR, true)
	if int(_look["armor"]) != 0:
		_colors("Plates", "armor_a", GarageLook.SWATCHES, true)
		_colors("Straps & trim", "armor_b", GarageLook.SWATCHES, true)
		if int(_look["armor"]) >= 2 and int(_look["bottom_style"]) in [1, 2, 5]:
			_list.add_child(_text("Knee pads go under jeans, work pants and trail pants.", 12, Color(1, 1, 1, 0.55)))
	_fold("GLOVES & SHOES")
	_colors("Gloves", "gloves", GarageLook.SWATCHES, true)
	_choice("Shoe style", "shoe_style", GarageLook.SHOE_STYLES, true)
	if int(_look["shoe_style"]) == RiderSkin.Garments.BOOTS and int(_look["bottom_style"]) not in RiderSkin.SHORTS:
		_choice("Trouser legs", "boot_fit", GarageLook.BOOT_FITS, true)
	_colors("Shoes", "shoes", GarageLook.SWATCHES, true)
	if int(_look["shoe_style"]) != 0:
		_colors("Shoe trim", "shoe_trim", GarageLook.SWATCHES, true)
	_colors("Soles", "soles", GarageLook.SWATCHES, true)
	_fold("HEADWEAR & GOGGLES")
	if int(_look["helmet"]) == 1:
		_look["helmet"] = 0           # (an outfit from before the half shell went)
	_choice("Headwear", "helmet", GarageLook.HELMETS, true, true, GarageLook.HELMET_IDS)
	if int(_look["helmet"]) == 0:
		_paint_row("Shell", "fh_shell_on", "fh_shell", true)
		_paint_row("Visor & accents", "fh_accent_on", "fh_accent", true)
		_toggle("Mud splatter", "fh_clean", true)
		_toggle("Sponsor stickers", "fh_stickers", false)
		_choice("Helmet finish", "fh_finish", GarageLook.FINISHES, true)
	if int(_look["helmet"]) >= 2:
		_choice("Style", "beanie_cuff", GarageLook.BEANIE_STYLES, true)
		var toque := int(_look["beanie_cuff"]) == 0
		var patterns: Array = GarageLook.BEANIE_PATTERNS.duplicate()
		if toque:
			patterns = patterns.map(func(n: String) -> String: return n.replace("Cuff", "Hem").replace("cuff", "hem"))
		_choice("Knit", "beanie_pattern", patterns, true)
		_colors("Toque" if toque else "Beanie", "beanie_a", GarageLook.SWATCHES, true)
		_colors(("Hem" if toque else "Cuff") + (", stripes & pom-pom" if int(_look["helmet"]) == 3 else " & stripes"), "beanie_b", GarageLook.SWATCHES, true)
		_list.add_child(_text("Draw on it or put a photo of a real beanie on it in the Design and Upload tabs.", 12, Color(1, 1, 1, 0.55)))
	else:
		_colors("Goggle frame", "goggle", GarageLook.SWATCHES, true)
		_colors("Lens", "lens", ["#08080a", "#c9a227", "#d8452a", "#2a7de1", "#7a3fc4", "#3fa34d", "#b9bcbf"], true)
	_fold("RIDER")
	_colors("Skin tone", "skin", GarageLook.SKIN_TONES, true)
	_choice("Hair style", "hair_style", GarageLook.HAIR_STYLES, true, false)
	_colors("Hair", "hair", ["#2a1c14", "#5a3a22", "#9a6a3a", "#d8b26a", "#151515", "#8a8a8a", "#b8442a"], true)
	_list = _tab_list
	_section("RIDING STYLE")
	_link("Stance, whips and tricks", func() -> void: _show_tab(MOVES))


func _link(text: String, cb: Callable) -> void:
	var b := _button(text, cb, 15)
	b.custom_minimum_size = Vector2(0, 40)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	Icons.on_button(b, "chevron_right", 14)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_list.add_child(b)


# ------------------------------------------------------------------ moves tab (Movesets, Tricks)

var _trick_shown := 1              # Tricks.LIST index playing on the bike while the tab is open
var _move_search := ""
var _move_sort := "new"


## Play a trick over and over on the bike (0 = stop).
func _play(i: int) -> void:
	if bike and bike.has_method("preview_trick"):
		bike.call("preview_trick", i if Tricks.fits(i, bike.rig) else 0)


func _build_moves() -> void:
	Movesets.ensure_loaded()
	_section("MOVESET")
	_list.add_child(_wrap("How you ride: stance, whips, how loose you are and how tricks look. Make as many as you like and switch between them."))
	_drop("Using", Movesets.sets.map(func(s: Dictionary) -> String:
			return str(s["name"]) + (" (by %s)" % s["by"] if str(s["by"]) != "" else "")), Movesets.active,
		func(i: int) -> void:
			Movesets.use(i)
			_show_tab(MOVES))
	var row := HBoxContainer.new()
	var l := _text("Name", 15, Color.WHITE)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var name_edit := LineEdit.new()
	name_edit.text = str(Movesets.current()["name"])
	name_edit.max_length = 40
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t: String) -> void: Movesets.rename(t))
	row.add_child(name_edit)
	_list.add_child(row)
	_drop("Start a new one", ["Pick a style…", "Copy of this one"] + Movesets.STOCK.map(func(s: Array) -> String: return s[0]), 0,
		func(i: int) -> void:
			if i == 0:
				return
			var ok: bool = Movesets.add(Movesets.current().duplicate(true)) if i == 1 else Movesets.add_stock(i - 2)
			_show_tab(MOVES)
			if not ok:
				_say("That's %d movesets: delete one first." % Movesets.MAX),
		"\n".join(Movesets.STOCK.map(func(s: Array) -> String: return "%s: %s" % [s[0], s[1]])))
	if Movesets.sets.size() > 1:
		var del := _button("Delete this moveset", Callable(), 14)
		del.pressed.connect(func() -> void:
			if del.text != "Sure?":
				del.text = "Sure?"
				return
			Movesets.remove_active()
			_show_tab(MOVES))
		_list.add_child(del)

	_section("TRICK BUTTONS")
	var hud := get_parent()
	while hud and not hud.get("settings") is Dictionary:
		hud = hud.get_parent()
	if hud:
		for i in Tricks.BUTTONS:
			var key := "trick_%d" % (i + 1)
			var on := Keybinds.live(key, Pad.using_pad)
			var label := "Trick %d  (%s)" % [i + 1, Keybinds.name_of(on) if on else "no button"]
			var ids := Tricks.shown()
			_drop(label, Tricks.shown_names(), maxi(ids.find(int(hud.settings[key])), 0), func(pick: int) -> void:
				var k: int = ids[pick]
				hud.settings[key] = k
				hud.call("sync_tricks")
				if k > 0:
					_trick_shown = k
					_play(k)
				if bike and not bike.moto.is_empty():
					_show_tab_here())            # (the line saying what this bike can't do)
			var no := Tricks.why_not(int(hud.settings[key]), bike.rig) if bike else ""
			if no != "":
				_list.add_child(_wrap("Does nothing on the %s: %s." % [bike.rig["name"], no]))
		_list.add_child(_wrap("Buttons are yours, not the moveset's: using someone's moveset doesn't change them. Change the keys in Settings > Controls > Keys & buttons."))

	_section("HOW TRICKS LOOK")
	var id: String = Tricks.info(_trick_shown)["id"]
	var look_ids := Tricks.shown()
	look_ids.remove_at(0)
	var names := look_ids.map(func(i: int) -> String: return String(Tricks.info(i)["name"]))
	_drop("Trick", names, maxi(look_ids.find(_trick_shown), 0), func(i: int) -> void:
		_trick_shown = look_ids[i]
		_show_tab_here())
	_list.add_child(_wrap(Tricks.info(_trick_shown)["desc"]))
	if bike and not Tricks.fits(_trick_shown, bike.rig):
		_list.add_child(_wrap("Not on the %s: %s. This is how it looks on your other bikes." % [bike.rig["name"], Tricks.why_not(_trick_shown, bike.rig)]))
	var look := Movesets.trick_look(id)
	for k: String in Movesets.TRICK:
		var d: Array = Movesets.TRICK[k]
		if k == "stretch" and id == "crankflip":
			continue
		_slide(d[3], d[0], d[1], 1.0 if k == "tilt" else 0.01, float(look[k]), _percent_or_deg.bind(k == "tilt"), d[4],
			func(v: float) -> void: Movesets.set_trick(id, k, v))

	_section("HOW YOU MOVE")
	for k: String in Movesets.STYLE:
		var d: Array = Movesets.STYLE[k]
		if k == "side":
			_drop(d[3], ["Left", "Right"], 1 if Movesets.style_value(k) > 0.0 else 0,
				func(i: int) -> void: Movesets.set_style("side", 1.0 if i == 1 else -1.0), d[4])
			continue
		_slide(d[3], d[0], d[1], 0.01, Movesets.style_value(k), _percent_or_deg.bind(false), d[4],
			func(v: float) -> void: Movesets.set_style(k, v))
	_link("Stance, whips and body positions", func() -> void: body_requested.emit())
	_list.add_child(_wrap("18 positions: riding, carving, preloading, landing, whips, tables and more. What you change is saved in this moveset."))

	_section("SHARE IT")
	if Account.signed_in():
		_list.add_child(_wrap("Everyone can find it below. You can update or delete it later."))
		var share := _button("Share “%s” as %s" % [str(Movesets.current()["name"]).left(24), Account.user_name], _share_moveset, 16, true)
		share.custom_minimum_size = Vector2(0, 42)
		_list.add_child(share)
	else:
		_list.add_child(_wrap("Sign in to share movesets: use the profile button at the top right of the home screen."))
	_status = _text("", 14, ORANGE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(_status)

	_section("OTHER RIDERS' MOVESETS")
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var search := LineEdit.new()
	search.placeholder_text = "Search movesets, riders or codes"
	search.text = _move_search
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(search)
	var sort := OptionButton.new()
	for e: String in ["Newest", "Most liked", "Most used"]:
		sort.add_item(e)
	sort.select(["new", "top", "downloads"].find(_move_sort))
	top.add_child(sort)
	_list.add_child(top)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_list.add_child(box)
	search.text_submitted.connect(func(t: String) -> void:
		_move_search = t.strip_edges()
		_load_movesets(box))
	sort.item_selected.connect(func(i: int) -> void:
		_move_sort = ["new", "top", "downloads"][i]
		_load_movesets(box))
	_load_movesets(box)


## Rebuild the tab without losing the place in it.
func _show_tab_here() -> void:
	var at := _scroll.scroll_vertical
	_show_tab(_tab)
	for k in 3:
		await get_tree().process_frame
	if is_instance_valid(_scroll):
		_scroll.scroll_vertical = at


static func _percent_or_deg(v: float, deg: bool) -> String:
	return "%+d°" % roundi(v) if deg else "%d%%" % roundi(v * 100.0)


func _drop(label: String, items: Array, at: int, cb: Callable, help := "") -> void:
	var row := HBoxContainer.new()
	row.tooltip_text = help
	var l := _text(label, 15, Color.WHITE)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var ob := OptionButton.new()
	for it: String in items:
		ob.add_item(it)
	ob.select(clampi(at, 0, items.size() - 1))
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.tooltip_text = help
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.item_selected.connect(cb)
	row.add_child(ob)
	_list.add_child(row)


func _slide(label: String, lo: float, hi: float, step: float, at: float, say: Callable, help: String, cb: Callable) -> void:
	var row := HBoxContainer.new()
	row.tooltip_text = help
	var l := _text(label, 15, Color.WHITE)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = at
	s.tooltip_text = help
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := _text(say.call(at), 15, Color.WHITE)
	v.custom_minimum_size = Vector2(64, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	var gap := Control.new()           # (clear of the scroll bar)
	gap.custom_minimum_size.x = 8
	row.add_child(gap)
	s.value_changed.connect(func(x: float) -> void:
		v.text = say.call(x)
		cb.call(x))
	_list.add_child(row)


static func _moves_error(r: Array) -> String:
	var e := str(r[2].get("error", "no connection"))
	return "Sharing movesets isn't switched on yet. Yours are saved on this device." if e == "bad kind" else e


func _share_moveset() -> void:
	var name: String = Movesets.current()["name"]
	_say("Uploading…")
	var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items", {"kind": "moveset", "name": name,
		"data": Marshalls.raw_to_base64(Movesets.export_active())})
	if not r[0]:
		_say(_moves_error(r))
		return
	DisplayServer.clipboard_set(str(r[2].code))
	if _tab == MOVES:
		await _show_tab_here()
	_say("Shared “%s”! Code %s (copied)." % [name, r[2].code])


func _load_movesets(box: VBoxContainer) -> void:
	for c in box.get_children():
		c.queue_free()
	var note := _text("Loading…", 13, Color(1, 1, 1, 0.55))
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(note)
	var want := _move_search + _move_sort
	var q := "/api/items?kind=moveset&sort=%s&limit=40" % _move_sort
	if _move_search != "":
		q += "&q=" + _move_search.uri_encode()
	var r := await Account.request(self, HTTPClient.METHOD_GET, q)
	if not is_instance_valid(box) or not is_instance_valid(note) or want != _move_search + _move_sort:
		return
	if not r[0]:
		note.text = _moves_error(r)
		return
	var items: Array = r[2].get("items", [])
	note.text = "Nothing here yet. Share yours!" if items.is_empty() else ""
	note.visible = items.is_empty()
	for it: Dictionary in items:
		box.add_child(_moveset_row(it))


func _moveset_row(it: Dictionary) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _box(Color(0.15, 0.115, 0.085, 0.8), false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", -2)
	h.add_child(col)
	var n := _text(str(it.name), 15, Color.WHITE)
	n.clip_text = true
	col.add_child(n)
	col.add_child(Icons.stats([["", "by %s" % it.author], ["heart", str(int(it.likes))], ["", str(it.code)]]))
	var mine: bool = Account.signed_in() and bool(it.get("owned", false)) and str(it.author) == Account.user_name
	if mine:
		var upd := _button("Update", func() -> void:
			_say("Updating “%s”…" % it.name)
			var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id),
				{"data": Marshalls.raw_to_base64(Movesets.export_active())})
			_say("Updated “%s” with the moveset you're using." % it.name if r[0] else _moves_error(r)), 13)
		upd.tooltip_text = "Replace it with the moveset you're using now"
		h.add_child(upd)
	else:
		var like := _button("", func() -> void:
			var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
			_say("Liked “%s”." % it.name if r[0] else _moves_error(r)), 13)
		Icons.on_button(like, "heart", 16)
		like.tooltip_text = "Like"
		h.add_child(like)
	if mine or Account.is_admin:
		var del := _button("Delete", Callable(), 13)
		del.pressed.connect(func() -> void:
			if del.text != "Sure?":
				del.text = "Sure?"
				return
			var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/delete" % int(it.id), {})
			_say("Deleted “%s”." % it.name if r[0] else _moves_error(r))
			if r[0] and is_instance_valid(row):
				row.queue_free())
		h.add_child(del)
	h.add_child(_button("Use", func() -> void: _use_moveset(it), 14, true))
	return row


func _use_moveset(it: Dictionary) -> void:
	_say("Getting “%s”…" % it.name)
	var r := await Account.request(self, HTTPClient.METHOD_GET, "/api/items/%d" % int(it.id))
	if not r[0]:
		_say(_moves_error(r))
		return
	var d := Movesets.parse(Marshalls.base64_to_raw(str(r[2].get("data", ""))))
	if d.is_empty():
		_say("That moveset could not be read.")
		return
	d["name"] = str(it.name)
	d["by"] = str(it.author)
	var ok := Movesets.add(d)
	if _tab == MOVES:
		_show_tab(MOVES)
	_say("Using “%s” by %s. It's your copy now: change what you like." % [it.name, it.author] if ok
		else "You have %d movesets already: delete one first." % Movesets.MAX)


# ------------------------------------------------------------------ design tab

func _build_design() -> void:
	_link("Cloth Lab — cut & sew", _open_cloth_studio)
	_section("DRAW YOUR OWN GEAR")
	_list.add_child(_wrap("Paint, fill, add stickers and text straight onto your gear. It goes over the colours from the Rider tab."))
	_name_row()
	var layers: Array = [["Shirt", "shirt"], ["Trousers", "pants"]]
	if int(_look["helmet"]) == 0:
		layers.append(["Helmet", "helmet"])
	elif int(_look["helmet"]) >= 2:
		layers.append(["Beanie", "beanie"])
	for pair: Array in layers:
		var layer: String = pair[1]
		var drawn := not GarageLook.art_blank(layer)
		var b := _button("Draw on the %s%s" % [String(pair[0]).to_lower(), "   (drawn)" if drawn else ""], func() -> void:
			_design = layer
			_show_tab(_tab), 16, true)
		b.custom_minimum_size = Vector2(0, 44)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_list.add_child(b)


func _open_cloth_studio() -> void:
	if is_instance_valid(_cloth_studio):
		return
	var lab: Control = (load("res://scripts/sewn_studio.gd") as GDScript).new(int(_look.top_style), int(_look.top_fit), _rider())
	_cloth_studio = lab
	# Keep the real bike and original Garage state in their showroom.
	# The separate SubViewport never touches riding physics.
	lab.finished.connect(func(applied: bool, top: int):
		_cloth_studio = null
		if applied:
			_look.top_style = top
			_changed()
			GarageLook.save()
			_show_tab(_tab))
	add_child(lab)

func _name_row() -> void:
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


# ------------------------------------------------------------------ upload tab

func _build_upload() -> void:
	_section("A PICTURE ON YOUR GEAR")
	_list.add_child(_wrap("Pick a photo of a real shirt, trousers or beanie: it's cut out and fitted onto your rider. You can touch it up in the drawing tools after."))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	_list.add_child(grid)
	for e: Array in [["Shirt front", "shirt", false], ["Shirt back", "shirt", true],
			["Trousers front", "pants", false], ["Trousers back", "pants", true],
			["Beanie front", "beanie", false], ["Beanie back", "beanie", true]]:
		var layer: String = e[1]
		var back_side: bool = e[2]
		var b := _button("Photo on " + String(e[0]).to_lower(), func() -> void:
			if layer == "beanie" and int(_look["helmet"]) < 2:
				_look["helmet"] = 2             # put a beanie on to show the photo
				_look["kit"] = -1
				_changed()
			_design = layer
			_show_tab(_tab)
			if _designer:
				_designer._pick_photo(back_side), 15)
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)

	_section("SHARE THIS OUTFIT")
	if not Account.signed_in():
		_list.add_child(_wrap("Sign in to share outfits: use the profile button at the top right of the home screen."))
	else:
		_list.add_child(_wrap("Everyone can find it under Outfits. You can update or delete it here later."))
		_name_row()
		var share := _button("Share outfit as %s" % Account.user_name, _share_outfit, 16, true)
		share.custom_minimum_size = Vector2(0, 42)
		_list.add_child(share)
	_status = _text("", 14, ORANGE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(_status)
	if Account.signed_in():
		_section("YOUR SHARED OUTFITS")
		var mine := VBoxContainer.new()
		mine.add_theme_constant_override("separation", 6)
		_list.add_child(mine)
		_load_my_outfits(mine)


func _outfit_payload() -> Dictionary:
	GarageLook.save()
	var outfit := GarageLook.export_outfit()
	var tex := {}
	var thumb := PackedByteArray()
	for layer_name: String in outfit.textures:
		tex[layer_name] = Marshalls.raw_to_base64(outfit.textures[layer_name])
	if outfit.textures.has("shirt"):
		var img := Image.new()
		if img.load_png_from_buffer(outfit.textures.shirt) == OK:
			img.resize(192, 96)
			thumb = img.save_png_to_buffer()
	if thumb.is_empty():
		# no drawing: a swatch strip of the outfit's colours
		var img := Image.create(192, 96, false, Image.FORMAT_RGB8)
		var keys := ["top_a", "top_b", "top_c", "bottom_a",
			["fh_shell", "helmet_a", "beanie_a", "beanie_a"][clampi(int(_look["helmet"]), 0, 3)]]
		for i in keys.size():
			img.fill_rect(Rect2i(i * 192 / keys.size(), 0, 192 / keys.size() + 1, 96), GarageLook.col(_look, keys[i]))
		thumb = img.save_png_to_buffer()
	outfit.textures = tex
	return {"name": str(outfit.name), "data": Marshalls.raw_to_base64(JSON.stringify(outfit).to_utf8_buffer()),
		"thumb": Marshalls.raw_to_base64(thumb)}


func _share_outfit() -> void:
	var body := _outfit_payload()
	body["kind"] = "outfit"
	_say("Uploading…")
	var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items", body)
	if not r[0]:
		_say(str(r[2].get("error", "upload failed")))
		return
	DisplayServer.clipboard_set(str(r[2].code))
	_show_tab(UPLOAD)
	_say("Shared “%s”! Code %s (copied): friends can type it in under Outfits." % [body.name, r[2].code])


func _load_my_outfits(box: VBoxContainer) -> void:
	var r := await Account.request(self, HTTPClient.METHOD_GET,
		"/api/items?kind=outfit&owner=%s&limit=60" % Account.user_name.uri_encode())
	if not is_instance_valid(box):
		return
	if not r[0]:
		box.add_child(_text(str(r[2].get("error", "could not load")), 13, Color(1, 1, 1, 0.55)))
		return
	var items: Array = r[2].get("items", [])
	if items.is_empty():
		box.add_child(_text("Nothing shared yet.", 13, Color(1, 1, 1, 0.55)))
	for it: Dictionary in items:
		box.add_child(_outfit_row(it, true))


func _update_outfit(it: Dictionary) -> void:
	var body := _outfit_payload()
	body.erase("name")
	_say("Updating “%s”…" % it.name)
	var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id), body)
	_thumbs.erase(int(it.id))
	if not r[0]:
		_say(str(r[2].get("error", "update failed")))
		return
	_show_tab(UPLOAD)
	_say("Updated “%s” with what you're wearing now." % it.name)


func _delete_outfit(it: Dictionary, button: Button, mine := true) -> void:
	if _confirm_delete != int(it.id):
		_confirm_delete = int(it.id)
		button.text = "Sure?"
		_say("Press Sure? to delete “%s” by %s for everyone." % [it.name, it.author])
		return
	var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/delete" % int(it.id), {})
	if not r[0]:
		_say(str(r[2].get("error", "delete failed")))
		return
	_show_tab(UPLOAD if mine else OUTFITS)
	_say("Deleted “%s”." % it.name)


# ------------------------------------------------------------------ outfits tab (community)

func _build_outfits() -> void:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var search := LineEdit.new()
	search.placeholder_text = "Search outfits, riders or codes"
	search.text = _outfit_search
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search.text_submitted.connect(func(t: String) -> void:
		_outfit_search = t.strip_edges()
		_show_tab(OUTFITS))
	top.add_child(search)
	var sort := OptionButton.new()
	for e: String in ["Newest", "Most liked", "Most worn"]:
		sort.add_item(e)
	sort.select(["new", "top", "downloads"].find(_outfit_sort))
	sort.item_selected.connect(func(i: int) -> void:
		_outfit_sort = ["new", "top", "downloads"][i]
		_show_tab(OUTFITS))
	top.add_child(sort)
	_list.add_child(top)
	if AccountSync.has_kept():
		_list.add_child(_wrap("Signing in put on your account's outfit. The one this device had is still here."))
		var again := _button("Wear this device's outfit", func() -> void:
			if AccountSync.wear_kept():
				_look = GarageLook.get_look()
				_changed()
				_say("Swapped. Press it again to go back."), 15)
		again.custom_minimum_size = Vector2(0, 40)
		_list.add_child(again)
	_status = _text("Loading…", 14, ORANGE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(_status)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	_list.add_child(box)
	await Account.refresh_me(self)       # moderators get Delete on every outfit
	if not is_instance_valid(box):
		return
	var q := "/api/items?kind=outfit&sort=%s&limit=40" % _outfit_sort
	if _outfit_search != "":
		q += "&q=" + _outfit_search.uri_encode()
	var r := await Account.request(self, HTTPClient.METHOD_GET, q)
	if not is_instance_valid(box):
		return
	if not r[0]:
		_say(str(r[2].get("error", "could not load outfits")))
		return
	var items: Array = r[2].get("items", [])
	_say("" if not items.is_empty() else "No outfits found. Share yours from the Upload tab!")
	for it: Dictionary in items:
		box.add_child(_outfit_row(it, false))


func _outfit_row(it: Dictionary, mine: bool) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", _box(Color(0.15, 0.115, 0.085, 0.8), false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(72, 36)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	h.add_child(thumb)
	if it.get("has_thumb", false):
		_load_thumb(int(it.id), thumb)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", -2)
	h.add_child(col)
	var n := _text(str(it.name), 15, Color.WHITE)
	n.clip_text = true
	col.add_child(n)
	if mine:
		col.add_child(_text("code %s" % it.code, 12, Color(1, 1, 1, 0.55)))
	else:
		col.add_child(Icons.stats([["", "by %s" % it.author], ["heart", str(int(it.likes))]]))
	if mine:
		var upd := _button("Update", func() -> void: _update_outfit(it), 13)
		upd.tooltip_text = "Replace it with what you're wearing now"
		h.add_child(upd)
		var del := _button("Delete", Callable(), 13)
		del.pressed.connect(func() -> void: _delete_outfit(it, del))
		h.add_child(del)
		return row
	var like := _button("", func() -> void:
		var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
		_say("Liked “%s”." % it.name if r[0] else str(r[2].get("error", ""))), 13)
	Icons.on_button(like, "heart", 16)
	like.tooltip_text = "Like"
	h.add_child(like)
	var wear := _button("Wear", func() -> void: _wear(it), 14, true)
	h.add_child(wear)
	if Account.is_admin:
		var del := _button("Delete", Callable(), 13)
		del.tooltip_text = "Moderator: delete this for everyone"
		del.pressed.connect(func() -> void: _delete_outfit(it, del, false))
		h.add_child(del)
	return row


func _wear(it: Dictionary) -> void:
	_say("Getting “%s”…" % it.name)
	var r := await Account.request(self, HTTPClient.METHOD_GET, "/api/items/%d" % int(it.id))
	if not r[0]:
		_say(str(r[2].get("error", "download failed")))
		return
	var parsed: Variant = JSON.parse_string(Marshalls.base64_to_raw(str(r[2].get("data", ""))).get_string_from_utf8())
	if parsed is not Dictionary:
		_say("That outfit could not be read.")
		return
	var tex := {}
	var src: Dictionary = parsed.get("textures", {})
	for layer_name: String in src:
		tex[layer_name] = Marshalls.base64_to_raw(str(src[layer_name]))
	parsed["textures"] = tex
	GarageLook.import_outfit(parsed)
	_look = GarageLook.get_look()
	_changed()
	_say("Wearing “%s” by %s. Tweak it on the Rider tab." % [it.name, it.author])


func _load_thumb(id: int, target: TextureRect) -> void:
	if _thumbs.has(id):
		target.texture = _thumbs[id]
		return
	var r := await Account.request(self, HTTPClient.METHOD_GET, "/api/items/%d/thumb" % id, null, true)
	if not r[0] or not is_instance_valid(target):
		return
	var img := Image.new()
	if img.load_png_from_buffer(r[2]) == OK:
		_thumbs[id] = ImageTexture.create_from_image(img)
		target.texture = _thumbs[id]


func _say(t: String) -> void:
	if _status and is_instance_valid(_status):
		_status.text = t


func _wrap(t: String) -> Label:
	var l := _text(t, 13, Color(1, 1, 1, 0.6))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


# ------------------------------------------------------------------ bike tab

func _build_bike() -> void:
	var kind := BikeCatalog.at(GarageLook.bike_for(_look))
	var moto := not (kind.get("moto", {}) as Dictionary).is_empty()
	# which bike (shown once bike.gd can switch: set_model)
	if bike and bike.has_method("set_model"):
		var ids: Array = range(BikeCatalog.count())
		if Terrain.career_map != "":           # (the story's bikes: GarageLook.bike_for)
			ids = ids.filter(func(i: int) -> bool: return bool(BikeCatalog.at(i).get("story", true)))
		_choice("Bike", "bike_model", ids.map(func(i: int) -> String: return BikeCatalog.names()[i]), false, false, ids)
		# the picked bike's own line (BikeCatalog "desc"; the tab rebuilds when the bike changes)
		_list.add_child(_wrap(str(kind.get("desc", ""))))
	_kits("Stock paint", GarageLook.BIKE_KITS, "bike_kit", func(i: int) -> void: GarageLook.use_bike_kit(_look, i))
	_fold("CUSTOM PAINT", true)
	_paint_row("Frame", "frame_on", "frame")
	_paint_row("Frame accents", "accent_on", "accent")
	_paint_row("Decals", "decal_on", "decal")
	_paint_row("Fork & shock accents", "fork_on", "fork")
	_choice("Finish", "finish", GarageLook.FINISHES, false)
	_part_colours()
	if moto:
		_build_motor(kind["moto"])
	else:                                      # (a motorbike's hub doesn't freewheel)
		_section("PARTS")
		var hubs: Array = FreehubSynth.PROFILES.map(func(p: Dictionary) -> String: return str(p.name))
		_choice("Rear hub", "hub", hubs, false, false)
		_list.add_child(_wrap("Fart hub: the loud, high-pitched buzz. Recorded BMX freewheel: a real hub recording."))
	_build_brakes()
	_build_suspension()


# ------------------------------------------------------------------ motor

## An electric motorbike's power and motor braking (`m`: its BikeCatalog "moto").
func _build_motor(m: Dictionary) -> void:
	_fold("MOTOR", true)
	_list.add_child(_wrap("How much power the throttle gives you, how hard the motor slows you when you let go of it, and how long the back slides on the gas."))
	_tune_row("Power", "motor_hp", int(m["hp_min"]), int(m["hp_max"]), "Stock is %d hp. Less is easier to hold on to: full power lifts the front and spins the back wheel." % int(m["hp"]),
		func(x: float) -> String: return "%d hp" % int(x))
	_tune_row("Motor braking", "motor_regen", 0, 100, "Stock is %d%%. 0%% rolls on freely when you let go of the throttle; 100%% slows you like a dragging rear brake." % int(m["regen"]))
	_tune_row("Rear slide", "motor_slide", 0, 300, "Stock is 1.0 s. How long the back steps out when you open the throttle in a turn, before the tyre hooks up again. Off keeps it on its line.",
		func(x: float) -> String: return "Off" if x < 0.5 else "%.2f s" % (x / 100.0))
	var reset := Button.new()
	reset.text = "RESET MOTOR TO STOCK"
	UiStyle.style_button(reset, 16, true)
	reset.custom_minimum_size.y = 40
	reset.pressed.connect(func() -> void:
		_look["motor_hp"] = int(m["hp"])
		_look["motor_regen"] = int(m["regen"])
		_look["motor_slide"] = 100
		_changed()
		_show_tab(_tab))
	_list.add_child(reset)


# ------------------------------------------------------------------ suspension tuning

## [key suffix, label, min %, max %, help]
const SUSP_ROWS := [
	["spring", "Spring rate", 50, 200, "Firmer = less sag, harder to bottom out; softer = more grip and comfort."],
	["comp", "Compression", 25, 300, "Slows the squish: more holds you up on big hits, too much feels harsh."],
	["reb", "Rebound", 25, 300, "Slows the spring back: less = poppy, more = calm but packs down."],
	["bottom", "Bottom-out", 25, 400, "The end-stroke ramp: more saves heavy landings from bottoming out (and crashing)."],
]

## Damper clicks and volume spacers, as on a real fork. Stored as % of stock like the rows above.
const CLICKS := 24                 # from closed; stock is half way
const SPACERS := 8                 # stock is 4


static func _click_pct(c: float) -> float:
	var t := (c - CLICKS * 0.5) / (CLICKS * 0.5)
	return 100.0 * (pow(3.0, -t) if t < 0.0 else pow(0.25, t))


static func _pct_click(pct: float) -> float:
	var r := pct / 100.0
	return roundf(CLICKS * 0.5 * (1.0 - (log(r) / log(3.0) if r > 1.0 else log(r) / log(4.0))))


## The suspension in the units a rider sets a real bike up with.
func _build_real_suspension() -> void:
	_list.add_child(_wrap("Set it up like a real bike: pick the travel, set the sag, then clicks and spacers. Measured at the wheel, with the rider (88 kg) stood on the %s." % ("pedals" if bike.moto.is_empty() else "footpegs")))
	for wi: int in [1, 0]:
		var legs: bool = wi == 0 and bike.rig.get("hardtail", false)
		var p := "fork_" if wi == 1 else "shock_"
		_list.add_child(_text("FORK (FRONT)" if wi == 1 else ("REAR (YOUR LEGS)" if legs else "SHOCK (REAR)"), 14, ORANGE))
		if legs:
			_list.add_child(_wrap("A hardtail has no shock. This is how your knees and ankles take the hits."))
		var info := _wrap("")
		var refresh := func() -> void:
			var k: float = bike.susp_rate(wi) / 1000.0
			info.text = "Sag is %d%% of the travel. Spring %.1f N/mm (%d lb/in)." % [
				roundi(100.0 * bike.susp_sag(wi) / bike.susp_travel(wi)), k, roundi(k * 5.710)]
		var say_sag := func(_x: float) -> String: return "%d mm" % roundi(bike.susp_sag(wi) * 1000.0)
		if not legs:
			var full := roundi((float(bike.rig["up"][wi]) + bike.susp_down) * 1000.0)
			_real_row("Travel", full * Bike.TRAVEL_MIN, full, 1 if not bike.moto.is_empty() else (5 if full > 120 else 2), full * float(_look[p + "travel"]) / 100.0,
				func(x: float) -> String: return "%d mm" % roundi(x),
				"How far the wheel can move. Less is firmer and more direct, but bottoms out sooner on big hits.",
				func(x: float) -> void:
					_look[p + "travel"] = roundi(100.0 * x / full)
					_changed()
					if sag_labels.has(wi):
						(sag_labels[wi] as Label).text = say_sag.call(0.0)
					refresh.call())
		# (dragged right = more sag = a softer spring)
		var sag := _real_row("Sag", -200, -50, 1, -float(_look[p + "spring"]), say_sag,
			"How far it sinks under you before you hit anything. More sag: softer, more grip. Less: firmer, harder to bottom out.",
			func(x: float) -> void:
				_look[p + "spring"] = roundi(-x)
				_changed()
				refresh.call())
		sag_labels[wi] = sag
		_list.add_child(info)
		refresh.call()
		var clicks := func(x: float) -> String: return "closed" if x < 0.5 else ("%d click%s" % [roundi(x), "" if roundi(x) == 1 else "s"])
		for d: Array in [["Compression", "comp", "Clicks out from closed (stock 12). Fewer clicks: slower squish, more support. More clicks: plusher over bumps."],
				["Rebound", "reb", "Clicks out from closed (stock 12). Fewer clicks: the spring comes back slower and calmer. More clicks: faster and poppier."]]:
			_real_row(d[0], 0, CLICKS, 1, _pct_click(float(_look[p + d[1]])), clicks, d[2],
				func(x: float) -> void:
					_look[p + d[1]] = roundi(_click_pct(x))
					_changed())
		_real_row("Volume spacers", 0, SPACERS, 1, roundf(4.0 + 2.0 * log(float(_look[p + "bottom"]) / 100.0) / log(2.0)),
			func(x: float) -> String: return str(roundi(x)),
			"Stock is 4. More spacers ramp up harder at the end of the travel, so big landings don't bottom out (and throw you off).",
			func(x: float) -> void:
				_look[p + "bottom"] = roundi(100.0 * pow(2.0, (x - 4.0) / 2.0))
				_changed())


var sag_labels := {}               # wheel -> the Sag row's value label


## _slide, returning its value label; the value is written after cb so it can read the bike.
func _real_row(label: String, lo: float, hi: float, step: float, at: float, say: Callable, help: String, cb: Callable) -> Label:
	var row := HBoxContainer.new()
	row.tooltip_text = help
	var l := _text(label, 15, Color.WHITE)
	l.custom_minimum_size = Vector2(130, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = at
	s.tooltip_text = help
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := _text(say.call(s.value), 15, Color.WHITE)
	v.custom_minimum_size = Vector2(80, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	s.value_changed.connect(func(x: float) -> void:
		cb.call(x)
		v.text = say.call(x))
	_list.add_child(row)
	return v


func _build_suspension() -> void:
	_fold("SUSPENSION")
	if bike and bike.has_method("susp_sag"):
		_choice("Show in", "susp_units", GarageLook.SUSP_UNITS, false, false)
		if int(_look["susp_units"]) == 0:
			_build_real_suspension()
			_susp_reset()
			return
	_list.add_child(_wrap("Tune the fork and shock (100% = stock). Heavy flat landings crash when the suspension bottoms out: more Bottom-out or Spring helps."))
	for end: Array in [["fork_", "FORK (FRONT)"], ["shock_", "SHOCK (REAR)"]]:
		_list.add_child(_text(end[1], 14, ORANGE))
		for r: Array in SUSP_ROWS:
			_tune_row(r[1], end[0] + r[0], r[2], r[3], r[4])
		if end[0] == "fork_" or not (bike and bike.rig.get("hardtail", false)):
			_tune_row("Travel", end[0] + "travel", 60, 100, "How far the wheel can move. Less is firmer, but bottoms out sooner.")
	_susp_reset()


func _susp_reset() -> void:
	var reset := Button.new()
	reset.text = "RESET SUSPENSION TO STOCK"
	UiStyle.style_button(reset, 16, true)
	reset.custom_minimum_size.y = 40
	reset.pressed.connect(func() -> void:
		for k: String in GarageLook.SUSPENSION_KEYS:
			_look[k] = 100
		_changed()
		_show_tab(_tab))
	_list.add_child(reset)


# ------------------------------------------------------------------ brakes

## Combined (one control, with a front / rear bias) or separate brakes, and how strong they are.
func _build_brakes() -> void:
	_fold("BRAKES")
	_choice("Brakes", "brake_mode", GarageLook.BRAKE_MODES, false, false)
	if int(_look["brake_mode"]) == 1:
		_list.add_child(_wrap(Keybinds.fill("Each brake has its own control: rear {key:brake} / {pad:brake}, front {key:brake_front} / {pad:brake_front}. Change them in Settings > Controls. With the front turned up, a hard stop can throw you over the bars.")))
		_tune_row("Front power", "brake_front", 50, 150, "The front brake stops you hardest; too much locks the wheel.")
		_tune_row("Rear power", "brake_rear", 50, 150, "More locks the rear sooner, for skids.")
	else:
		_list.add_child(_wrap(Keybinds.fill("One control works both brakes ({key:brake} / {pad:brake}). Bias sets how much of it goes to the front: more rear skids sooner, more front stops harder. Past about 70% front, a hard stop can throw you over the bars.")))
		_tune_row("Front / rear", "brake_bias", 0, 100, "Stock is 45% front, 55% rear.",
			func(x: float) -> String: return "%d / %d" % [int(x), 100 - int(x)])
		_tune_row("Power", "brake_power", 50, 150, "How hard both brakes pull together.")
	var reset := Button.new()
	reset.text = "RESET BRAKES TO STOCK"
	UiStyle.style_button(reset, 16, true)
	reset.custom_minimum_size.y = 40
	reset.pressed.connect(func() -> void:
		for k: String in GarageLook.BRAKE_KEYS:
			_look[k] = GarageLook.DEFAULT[k]
		_changed()
		_show_tab(_tab))
	_list.add_child(reset)


func _tune_row(label: String, key: String, lo: int, hi: int, help: String, shown := Callable()) -> void:
	var say := shown if shown.is_valid() else func(x: float) -> String: return "%d%%" % int(x)
	var row := HBoxContainer.new()
	row.tooltip_text = help
	var l := _text(label, 15, Color.WHITE)
	l.custom_minimum_size = Vector2(130, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 5
	s.value = float(_look.get(key, 100))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.tooltip_text = help
	row.add_child(s)
	var v := _text(say.call(s.value), 15, Color.WHITE)
	v.custom_minimum_size = Vector2(64, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	s.value_changed.connect(func(x: float) -> void:
		_look[key] = int(x)
		v.text = say.call(x)
		_changed())
	_list.add_child(row)


## Bagginess slider: 0 skin tight .. 30 as the style is cut .. 100 the baggiest thing ever.
## A tick marks the default (as cut), the slider snaps to it when dragged close, and Default
## puts it back. The mesh is rebuilt when you let go of the slider (or on each step from keys / a pad).
func _fit_row(key: String) -> void:
	var row := HBoxContainer.new()
	var l := _text("Bagginess", 15, Color.WHITE)
	l.custom_minimum_size = Vector2(110, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0
	s.max_value = 100
	s.step = 1
	s.value = float(_look.get(key, RiderSkin.FIT_DEFAULT))
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.tooltip_text = "Skin tight on the left, the default (as the style is cut) at the tick, the baggiest thing ever on the right."
	row.add_child(s)
	var tick := Control.new()
	tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tick.set_anchors_preset(Control.PRESET_FULL_RECT)
	tick.draw.connect(func() -> void:
		var g := s.get_theme_icon("grabber").get_width()
		var x := lerpf(g * 0.5, tick.size.x - g * 0.5, float(RiderSkin.FIT_DEFAULT) / 100.0)
		var my := tick.size.y * 0.5
		tick.draw_line(Vector2(x, my - 9.0), Vector2(x, my - 4.0), Color(1, 1, 1, 0.8), 2.0)
		tick.draw_line(Vector2(x, my + 4.0), Vector2(x, my + 9.0), Color(1, 1, 1, 0.8), 2.0))
	tick.resized.connect(tick.queue_redraw)
	s.add_child(tick)
	var v := _text(_fit_name(int(s.value)), 15, Color.WHITE)
	v.custom_minimum_size = Vector2(84, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(v)
	var apply := func() -> void:
		if int(_look.get(key, -1)) != int(s.value):
			_look[key] = int(s.value)
			_changed()
	s.value_changed.connect(func(x: float) -> void:
		if s.has_meta("dragging") and x != RiderSkin.FIT_DEFAULT and absf(x - RiderSkin.FIT_DEFAULT) <= 3.0:
			s.value = RiderSkin.FIT_DEFAULT          # snap onto the default
			return
		v.text = _fit_name(int(x))
		if not s.has_meta("dragging"):
			apply.call())
	s.drag_started.connect(func() -> void: s.set_meta("dragging", true))
	s.drag_ended.connect(func(_c: bool) -> void:
		s.remove_meta("dragging")
		apply.call())
	var reset := Button.new()
	reset.text = "Default"
	reset.flat = true
	reset.add_theme_font_size_override("font_size", 13)
	for st: String in ["font_color", "font_focus_color"]:
		reset.add_theme_color_override(st, Color(1, 1, 1, 0.6))
	for st: String in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		reset.add_theme_color_override(st, Color(1, 1, 1))
	reset.focus_mode = Control.FOCUS_ALL
	reset.tooltip_text = "Back to the default bagginess (as the style is cut)."
	reset.pressed.connect(func() -> void: s.value = RiderSkin.FIT_DEFAULT)
	row.add_child(reset)
	_list.add_child(row)


static func _fit_name(x: int) -> String:
	if x <= 5:
		return "Skin tight"
	if x < 22:
		return "Fitted"
	if x <= 38:
		return "As cut"
	if x < 55:
		return "Loose"
	if x < 75:
		return "Baggy"
	if x < 95:
		return "Huge"
	return "Baggiest ever"


## A colour that can be "stock" (from the kit) or custom: the row says which; the palette has
## a Use stock button.
## One colour row per part this bike has (BikeParts), "stock" until you pick one.
func _part_colours() -> void:
	var kind := BikeCatalog.at(GarageLook.bike_for(_look))
	var stock := BikeParts.stock(kind)
	if stock.is_empty():
		return
	_fold("PART COLOURS", true)
	var group := ""
	for p: Array in BikeParts.LIST:
		if not stock.has(p[0]):
			continue
		if p[2] != group:
			group = p[2]
			_section(group)
		_color_row(BikeParts.label(kind, p[0]), BikeParts.key(p[0]), GarageLook.SWATCHES, false, "", str(stock[p[0]]))


func _paint_row(label: String, on_key: String, color_key: String, rider := false) -> void:
	_color_row(label, color_key, GarageLook.SWATCHES, rider, on_key)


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


## The stock kits as one dropdown ("Custom" shows when you've changed anything).
func _kits(label: String, kits: Array, key: String, use: Callable) -> void:
	# rider level, and what the next level unlocks (Progress)
	var lp := Progress.level_progress()
	var lv := _text("RIDER LEVEL %d  ·  %d / %d XP" % [Progress.level(), lp.x, lp.y], 14, ORANGE)
	lv.add_theme_font_override("font", UiStyle.bold_font())
	_list.add_child(lv)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 4)
	bar.max_value = lp.y
	bar.value = lp.x
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	var fg := StyleBoxFlat.new()
	fg.bg_color = ORANGE
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fg)
	_list.add_child(bar)
	var kind := "kit" if key == "kit" else "bike"
	var row := HBoxContainer.new()
	var l := _text(label, 16, Color.WHITE)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var ob := OptionButton.new()
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.custom_minimum_size.y = 40
	ob.fit_to_longest_item = false     # (locked items are long: they would stretch the whole panel)
	ob.clip_text = true
	ob.add_theme_font_size_override("font_size", 16)
	for i in kits.size():
		var why := Progress.lock_reason(kind, i)
		ob.add_item(kits[i][0] if why == "" else "%s  ·  %s" % [kits[i][0], why])
		if why != "":
			ob.set_item_disabled(i, true)        # earned by riding: Progress.UNLOCKS
	var current := int(_look[key])
	if current < 0:
		ob.add_item("Custom")
		ob.select(kits.size())
	else:
		ob.select(clampi(current, 0, kits.size() - 1))
	ob.item_selected.connect(func(i: int) -> void:
		if i >= kits.size() or Progress.lock_reason(kind, i) != "":
			return
		use.call(i)
		_changed()
		_show_tab(_tab))
	row.add_child(ob)
	_list.add_child(row)
	_kit_buttons.append(ob)
	var gap := Control.new()
	gap.custom_minimum_size.y = 4
	_list.add_child(gap)


## A collapsible group of rows: a header you click to open or close; rows added after it
## (until the next fold or _list = _tab_list) go inside.
func _fold(title: String, open_default := false) -> void:
	_list = _tab_list
	var open: bool = _folds_open.get(title, open_default)
	var head := Button.new()
	head.custom_minimum_size = Vector2(0, 42)
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	head.text = title
	Icons.on_button(head, "chevron_down" if open else "chevron_right", 14)
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		head.add_theme_color_override(c, ORANGE)
	head.add_theme_font_size_override("font_size", 15)
	_row_style(head)
	head.add_theme_font_override("font", UiStyle.bold_font())
	head.add_theme_font_size_override("font_size", 19)
	head.text = title.to_upper()
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		head.add_theme_color_override(c, ORANGE)
	_tab_list.add_child(head)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 6)
	body.visible = open
	_tab_list.add_child(body)
	head.pressed.connect(func() -> void:
		body.visible = not body.visible
		_folds_open[title] = body.visible
		head.icon = Icons.tex("chevron_down" if body.visible else "chevron_right", 28))
	_list = body


## values: what each item saves as (default: its index).
func _choice(label: String, key: String, items: Array, rider: bool, marks_kit := true, values: Array = []) -> void:
	var row := HBoxContainer.new()
	var l := _text(label, 15, Color.WHITE)
	l.custom_minimum_size = Vector2(150, 0)
	row.add_child(l)
	var ob := OptionButton.new()
	for it: String in items:
		ob.add_item(it)
	ob.select(maxi(values.find(int(_look[key])), 0) if not values.is_empty() else clampi(int(_look[key]), 0, items.size() - 1))
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.item_selected.connect(func(i: int) -> void:
		_look[key] = values[i] if not values.is_empty() else i
		if key == "bike_model":
			GarageLook.set_bike(_look, int(_look[key]))      # (the id too: it's what picks the bike)
		if marks_kit:
			_look["kit" if rider else "bike_kit"] = -1
		_changed()
		if key == "hub":
			_preview_hub(i)
		if key in ["helmet", "armor", "bottom_style", "bike_model"]:
			_show_tab(_tab)
		elif key in ["brake_mode", "susp_units", "shoe_style"]:      # (far down the list: stay there)
			var at := _scroll.scroll_vertical
			_show_tab(_tab)
			for k in 3:
				await get_tree().process_frame
			if is_instance_valid(_scroll):
				_scroll.scroll_vertical = at)
	row.add_child(ob)
	_list.add_child(row)


var _hub_preview: FreehubSynth
var _hub_t := -1.0


## Hear the hub: a coast-down from ~35 km/h over a couple of seconds.
func _preview_hub(i: int) -> void:
	if _hub_preview == null:
		_hub_preview = FreehubSynth.new()
		_hub_preview.unit_size = 40.0
		_hub_preview.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		add_child(_hub_preview)
	_hub_preview.use_profile(i)
	_hub_t = 2.6


func _tick_hub_preview(delta: float) -> void:
	if _hub_preview == null or _hub_t < 0.0:
		return
	_hub_t -= delta
	var cam := get_viewport().get_camera_3d()
	if cam and _hub_preview.is_inside_tree():
		_hub_preview.global_position = cam.global_position
	var k := clampf(_hub_t / 2.6, 0.0, 1.0)
	var omega := 28.0 * k             # rear wheel rad/s: ~35 km/h down to a stop
	_hub_preview.set_state(_hub_preview.clicks(omega), 0.8 * smoothstep(0.0, 0.15, k))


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
	_color_row(label, key, swatches, rider, "")


## One row: the label, the current colour and a chevron. Click it to open its palette
## (closing any other), pick a swatch or any colour, and the row updates.
## stock_hex: for a key that is "" while it's stock (part colours): the colour that is.
func _color_row(label: String, key: String, swatches: Array, rider: bool, on_key: String, stock_hex := "") -> void:
	var row := Button.new()
	row.custom_minimum_size = Vector2(0, 40)
	_row_style(row)
	_list.add_child(row)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -10
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(h)
	var l := _text(label, 15, Color.WHITE)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	var note := _text("", 12, Color(1, 1, 1, 0.5))
	note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(note)
	var chip := Panel.new()
	chip.custom_minimum_size = Vector2(54, 24)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(chip)
	var arrow := Icons.rect("chevron_right", 14, Color(1, 1, 1, 0.6))
	h.add_child(arrow)
	var palette := VBoxContainer.new()
	palette.hide()
	_list.add_child(palette)

	var show_current := func() -> void:
		var stock: bool = str(_look[key]) == "" if stock_hex != "" else on_key != "" and not bool(_look[on_key])
		var c := Color.html(stock_hex) if stock and stock_hex != "" else GarageLook.col(_look, key)
		var st := StyleBoxFlat.new()
		st.bg_color = c
		st.set_corner_radius_all(4)
		st.set_border_width_all(1)
		st.border_color = Color(1, 1, 1, 0.35)
		var plated := not stock and not rider and BikeParts.is_chrome(str(_look[key]))
		chip.add_theme_stylebox_override("panel", _chrome_style(1, st.border_color) if plated else st)
		chip.modulate.a = 0.45 if stock else 1.0
		note.text = "stock" if stock else "chrome" if plated else ""
	show_current.call()

	row.pressed.connect(func() -> void:
		var opening := not palette.visible
		if _open_palette and is_instance_valid(_open_palette) and _open_palette != palette:
			_open_palette.hide()
			var other: TextureRect = _open_palette.get_meta("arrow")
			if is_instance_valid(other):
				other.texture = Icons.tex("chevron_right", 28)
		if opening and palette.get_child_count() == 0:
			if on_key != "" or stock_hex != "":
				var stock_b := _button("Use stock colour", func() -> void:
					if stock_hex != "":
						_look[key] = ""
					else:
						_look[on_key] = false
					_look["kit" if rider else "bike_kit"] = -1
					_changed()
					show_current.call(), 13)
				stock_b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
				palette.add_child(stock_b)
			_swatch_grid(palette, key, swatches, rider, func() -> void:
				if on_key != "":
					_look[on_key] = true
				show_current.call())
			var pad := Control.new()
			pad.custom_minimum_size.y = 4
			palette.add_child(pad)
		palette.visible = opening
		arrow.texture = Icons.tex("chevron_down" if opening else "chevron_right", 28)
		_open_palette = palette if opening else null)
	palette.set_meta("arrow", arrow)


func _swatch_grid(parent: Control, key: String, swatches: Array, rider: bool, also: Callable) -> void:
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 5)
	flow.add_theme_constant_override("v_separation", 5)
	parent.add_child(flow)
	var current := GarageLook.col(_look, key) if str(_look[key]) != "" else Color(0, 0, 0, 0)     # (a stock part)
	var buttons: Array[Button] = []
	var picker := ColorPickerButton.new()
	if not rider:                                  # (the bike's paint can be plated as well)
		swatches = [BikeParts.CHROME] + swatches
	var pick := func(c: Color, chrome := false) -> void:
		_look[key] = BikeParts.CHROME if chrome else "#" + c.to_html(false)
		_look["kit" if rider else "bike_kit"] = -1
		if also.is_valid():
			also.call()
		for b in buttons:
			_swatch_style(b, Color.html(b.get_meta("c")), str(b.get_meta("c")) == BikeParts.CHROME if chrome else Color.html(b.get_meta("c")).is_equal_approx(c))
		picker.color = Color(c, 1.0)
		_changed()
	for hex: String in swatches:
		var b := Button.new()
		b.custom_minimum_size = Vector2(30, 30)
		b.set_meta("c", hex)
		b.focus_mode = Control.FOCUS_ALL
		var chrome := hex == BikeParts.CHROME
		b.tooltip_text = "Chrome" if chrome else hex
		_swatch_style(b, Color.html(hex), BikeParts.is_chrome(str(_look[key])) if chrome else Color.html(hex).is_equal_approx(current))
		b.pressed.connect(func() -> void: pick.call(Color.html(hex), chrome))
		flow.add_child(b)
		buttons.append(b)
	picker.custom_minimum_size = Vector2(44, 30)
	picker.color = Color(current, 1.0)
	picker.edit_alpha = false
	picker.tooltip_text = "Any colour"
	picker.text = "+"
	picker.color_changed.connect(func(c: Color) -> void: pick.call(c))
	flow.add_child(picker)


## A chip that looks plated: sky, a hard dark horizon, the ground.
func _chrome_style(border: int, edge: Color) -> StyleBoxTexture:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.40, 0.50, 0.53, 0.72, 1.0])
	g.colors = PackedColorArray([Color("#8fb0cc"), Color("#f7fbff"), Color("#e6edf2"), Color("#3a3b3d"), Color("#8a7f75"), Color("#e3dcd4")])
	var img := Image.create(30, 30, false, Image.FORMAT_RGBA8)
	for y in 30:
		for x in 30:
			var rim := x < border or y < border or x >= 30 - border or y >= 30 - border
			img.set_pixel(x, y, Color(edge, 1.0) if rim else g.sample(clampf((y + 0.18 * (x - 15)) / 29.0, 0.0, 1.0)))
	var s := StyleBoxTexture.new()
	s.texture = ImageTexture.create_from_image(img)
	s.set_texture_margin_all(border)
	return s


func _swatch_style(b: Button, c: Color, selected: bool) -> void:
	if str(b.get_meta("c", "")) == BikeParts.CHROME:
		for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
			var lit: bool = st in ["hover", "focus"]
			b.add_theme_stylebox_override(st, _chrome_style(3 if selected else 2 if lit else 1, Color.WHITE if selected else ORANGE if lit else Color(0.4, 0.4, 0.42)))
		return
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
	if stage:
		var keys := []
		for k: String in _look:
			if not _snap.has(k) or _snap[k] != _look[k]:
				keys.append(k)
		_snap = _look.duplicate()
		if not keys.is_empty():
			stage.stage_changed(keys)


## In the house, and looking at it (not at the showroom).
func _here() -> bool:
	return stage != null and not _in_showroom


func _home_dist() -> float:
	if stage == null:
		return 4.4
	return 2.0 if stage_mode == "closet" else stage.stage_dist()


## Tab i if this Garage has it, else the next one it has (going `dir`).
func _tab_ok(i: int, dir := 1) -> int:
	var have: Array = {"shop": [BIKE, MOVES], "closet": [RIDER, DESIGN, UPLOAD, OUTFITS]}.get(stage_mode, [])
	if have.is_empty():
		return i
	for n in TAB_NAMES.size():
		var j := posmod(i + n * dir, TAB_NAMES.size())
		if j in have:
			return j
	return i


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
	if cb.is_valid():
		b.pressed.connect(cb)
	_style(b, accent)
	return b


## Buttons: the menus' cream pill with bold condensed text; selected / main action = clay.
func _style(b: Button, on: bool) -> void:
	var face := ORANGE if on else UiStyle.CREAM
	var ink := Color.WHITE if on else UiStyle.INK
	b.add_theme_font_override("font", UiStyle.bold_font())
	var ring := func(c: Color, border: bool) -> StyleBoxFlat:
		var p := UiStyle.pill(c)
		p.content_margin_left = 12
		p.content_margin_right = 12
		p.content_margin_top = 3
		p.content_margin_bottom = 2
		if border:
			p.set_border_width_all(2)
			p.border_width_bottom = 3
			p.border_color = Color.WHITE if on else ORANGE
		return p
	b.add_theme_stylebox_override("normal", ring.call(face, false))
	b.add_theme_stylebox_override("disabled", ring.call(Color(face, 0.35), false))
	b.add_theme_stylebox_override("hover", ring.call(face.darkened(0.07), false))
	b.add_theme_stylebox_override("pressed", ring.call(face.darkened(0.12), false))
	b.add_theme_stylebox_override("hover_pressed", ring.call(face.darkened(0.12), false))
	b.add_theme_stylebox_override("focus", ring.call(face, true))
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(c, ink)
	for c in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		b.add_theme_color_override(c, ink)
	b.add_theme_color_override("font_disabled_color", Color(ink, 0.4))


## Setting rows that hold their own labels (colour rows, fold headers): dark row, clay bar on hover.
func _row_style(b: Button) -> void:
	var on := false
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, _box(Color(0.55, 0.29, 0.14, 0.9) if on else Color(0.15, 0.115, 0.085, 0.8), on))
	# selected = filled orange; hover / keyboard focus = outlined, so they don't look selected
	var hover := _box(Color(0.55, 0.29, 0.14, 0.9) if on else Color(0.23, 0.18, 0.14, 0.9), true)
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
