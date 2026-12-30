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
##           look (playing on the bike), and sharing movesets.
## How the bike and your body ride (suspension, brakes, motor, stance, poses) is the tweak menu's
## (TweakMenu), where you feel each change: here there's only the way to it.
## In the house (stage = the House) it opens where you are instead of the showroom: "shop" at the
## workbench (Bike, Moves: the real bike in its work stand, and you go and do each change to it)
## or "closet" at the mirror (the outfit tabs, on you). Moves still shows the showroom.

signal closed
signal tweaks_requested    # Bike and Moves > Tweak menu (hud.gd: out on the ride, with it open)

static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
static var ACCENT_TEXT: Color:
	get:
		return UiStyle.ACCENT_TEXT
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
var _liked := {}               # id -> true, this session
var _thumbs := {}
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
	# The showroom can rebuild the live rider while gameplay is paused.
	if RiderSkin.cloth_lab and int(_look.top_style) != GarageLook.NO_SHIRT:
		var preview := _rider()
		if preview and (not preview.can_process() or not preview.is_processing()):
			preview._cloth(delta)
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
	panel.add_child(_text({"shop": "PAINT THE BIKE", "closet": "WHAT TO WEAR"}.get(stage_mode, "DRESS THE RIDER  ·  PAINT THE BIKE"), 15, ACCENT_TEXT))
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
	_link("Cloth Lab: cut & sew (experimental)", _open_cloth_studio)
	_kits("Stock kit", GarageLook.KITS, "kit", func(i: int) -> void: GarageLook.use_kit(_look, i))
	_fold("TOP")
	_choice("Style", "top_style", GarageLook.TOP_STYLES, true)
	if int(_look.top_style) == 3 and RiderSkin.cloth_lab:      # (its hoodie only shows with Cloth Lab shirts on)
		_choice("Model", "hoodie_model", ["Standard", "Cloth Lab"], true, true, [GarageLook.HOODIE_STANDARD, GarageLook.HOODIE_LAB])
	if int(_look.top_style) != GarageLook.NO_SHIRT:
		_design_row(int(_look.top_style))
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
	if int(_look.helmet) == GarageLook.POC:
		_colors("Shell", "poc_shell", GarageLook.SWATCHES, true)
		_colors("Visor", "poc_visor", GarageLook.SWATCHES, true)
		_colors("Rear panel", "poc_panel", GarageLook.SWATCHES, true)
		_colors("Side logo", "poc_logo", GarageLook.SWATCHES, true)
		_colors("Chin straps", "poc_strap", GarageLook.SWATCHES, true)
		_link("Reset helmet colours", func():
			var at := _scroll.scroll_vertical
			for key in ["poc_shell", "poc_visor", "poc_panel", "poc_logo", "poc_strap"]:
				_look[key] = GarageLook.DEFAULT[key]
			_look.kit = -1
			_changed()
			_show_tab(_tab)
			_scroll.set_deferred("scroll_vertical", at))
	if int(_look["helmet"]) == 0:
		_paint_row("Shell", "fh_shell_on", "fh_shell", true)
		_paint_row("Visor & accents", "fh_accent_on", "fh_accent", true)
		_toggle("Mud splatter", "fh_clean", true)
		_toggle("Sponsor stickers", "fh_stickers", false)
		_choice("Helmet finish", "fh_finish", GarageLook.FINISHES, true)
	if int(_look["helmet"]) in [2, 3]:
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
		_choice("Goggles", "goggles_on", ["Off", "On"], true)
		if int(_look.helmet) == GarageLook.POC:
			_ora_controls()
		else:
			_colors("Goggle frame", "goggle", GarageLook.SWATCHES, true)
			_colors("Lens", "lens", ["#08080a", "#c9a227", "#d8452a", "#2a7de1", "#7a3fc4", "#3fa34d", "#b9bcbf"], true)
	_fold("RIDER")
	_colors("Skin tone", "skin", GarageLook.SKIN_TONES, true)
	_choice("Hair style", "hair_style", GarageLook.HAIR_STYLES, true, false)
	_colors("Hair", "hair", ["#2a1c14", "#5a3a22", "#9a6a3a", "#d8b26a", "#151515", "#8a8a8a", "#b8442a"], true)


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
	_list.add_child(_wrap("How you ride as one set: your body, whips and tricks. Make as many as you like and switch between them."))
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

	_section("HOW YOU RIDE")
	_link("Your body and how you move: Tweak menu", tweaks_requested.emit)

	_section("SHARE IT")
	if Account.signed_in():
		_list.add_child(_wrap("Everyone can find it below. You can update or delete it later."))
		var share := _button("Share “%s” as %s" % [str(Movesets.current()["name"]).left(24), Account.user_name], _share_moveset, 16, true)
		share.custom_minimum_size = Vector2(0, 42)
		_list.add_child(share)
	else:
		_list.add_child(_wrap("Sign in to share movesets: use the profile button at the top right of the home screen."))
	_status = _text("", 14, UiStyle.CREAM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	_list.add_child(_status)

	_section("OTHER RIDERS' MOVESETS")
	var box := _shared_list()
	_list.add_child(_search_row("Search movesets, riders or codes", _move_search, _move_sort, "Most used", func(text: String, sort: String) -> void:
		_move_search = text
		_move_sort = sort
		_load_movesets(box)))
	_list.add_child(box.get_parent())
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
	var mine: bool = Account.signed_in() and bool(it.get("owned", false)) and str(it.author) == Account.user_name
	var row := _shared_row(it, mine, false)
	var h := row.get_child(0) as HBoxContainer
	if mine:
		var upd := _button("Update", Callable(), 14)
		upd.tooltip_text = "Replace it with the moveset you're using now"
		UiStyle.sure(upd, "Sure?", func() -> void:
			_say("Updating “%s”…" % it.name)
			var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id),
				{"data": Marshalls.raw_to_base64(Movesets.export_active())})
			_say("Updated “%s” with the moveset you're using." % it.name if r[0] else _moves_error(r)))
		h.add_child(upd)
	if mine or Account.is_admin:
		var del := _button("Delete", Callable(), 14)
		UiStyle.quiet(del, 14)
		UiStyle.sure(del, "Sure?", func() -> void:
			var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/delete" % int(it.id), {})
			_say("Deleted “%s”." % it.name if r[0] else _moves_error(r))
			if r[0] and is_instance_valid(row):
				row.queue_free())
		h.add_child(del)
	h.add_child(_button("Use", func() -> void: _use_moveset(it), 16))
	return row


# ------------------------------------------------------------------ lists of what riders shared

## Search (as you type) and order, over a shared list. `cb`(text, sort) loads it again.
func _search_row(hint: String, text: String, sort: String, third: String, cb: Callable) -> Control:
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	var search := LineEdit.new()
	search.placeholder_text = hint
	search.text = text
	search.clear_button_enabled = true
	search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(search)
	const KEYS := ["new", "top", "downloads"]
	var order := OptionButton.new()
	order.add_theme_font_size_override("font_size", 16)
	for e: String in ["Newest", "Most liked", third]:
		order.add_item(e)
	order.select(KEYS.find(sort))
	top.add_child(order)
	var wait := Timer.new()
	wait.one_shot = true
	wait.wait_time = 0.4
	top.add_child(wait)
	var go := func(_x: Variant = null) -> void:
		wait.stop()
		cb.call(search.text.strip_edges(), KEYS[order.selected])
	wait.timeout.connect(go)
	search.text_changed.connect(func(_t: String) -> void: wait.start())
	search.text_submitted.connect(go)
	order.item_selected.connect(go)
	return top


## The rows' column, clear of the scroll bar: add its parent to the tab.
func _shared_list() -> VBoxContainer:
	var clear := MarginContainer.new()
	clear.add_theme_constant_override("margin_right", 10)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear.add_child(box)
	return box


## A shared outfit or moveset: its picture, name, maker and likes (your own: its code), then Like.
## The caller adds the buttons that do something to it.
func _shared_row(it: Dictionary, mine: bool, picture := true) -> PanelContainer:
	var row := PanelContainer.new()
	var face := _box(Color(0.15, 0.115, 0.085, 0.8), false)
	face.set_content_margin_all(8)
	row.add_theme_stylebox_override("panel", face)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	if picture:
		var thumb := TextureRect.new()
		thumb.custom_minimum_size = Vector2(96, 48)
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		h.add_child(thumb)
		if it.get("has_thumb", false):
			_load_thumb(int(it.id), thumb)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 0)
	h.add_child(col)
	for e: Array in [[str(it.name), 16, UiStyle.TEXT], ["code %s" % it.code if mine else "by %s" % it.author, 13, UiStyle.DIM]]:
		var l := _text(e[0], e[1], e[2])
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		l.tooltip_text = e[0]
		col.add_child(l)
	if mine:
		return row
	var like := _button("", Callable(), 14)
	UiStyle.quiet(like, 14)
	var show_likes := func(done: bool) -> void:
		like.text = str(int(it.likes))
		like.disabled = done
		Icons.on_button(like, "heart" if done else "heart_outline", 16)
	show_likes.call(_liked.has(int(it.id)))
	like.tooltip_text = "Like"
	like.pressed.connect(func() -> void:
		var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
		if not r[0]:
			_say(str(r[2].get("error", "")))
			return
		if not r[2].get("already", false):
			it.likes = int(it.likes) + 1
		_liked[int(it.id)] = true
		if is_instance_valid(like):
			show_likes.call(true))
	h.add_child(like)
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
	_link("Cloth Lab: cut & sew (experimental)", _open_cloth_studio)
	_section("DRAW YOUR OWN GEAR")
	_list.add_child(_wrap("Paint, fill, add stickers and text straight onto your gear. It goes over the colours from the Rider tab."))
	_name_row()
	var layers: Array = [["Shirt", "shirt"], ["Trousers", "pants"]]
	if int(_look["helmet"]) == 0:
		layers.append(["Helmet", "helmet"])
	elif int(_look["helmet"]) in [2, 3]:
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


const Wardrobe = preload("res://scripts/sewn_pattern.gd")

func _wear_lab(top: int) -> void:
	_look.top_style = top
	_look.kit = -1
	if top == 3:
		_look.hoodie_model = GarageLook.HOODIE_LAB

	_look.armor = int(_look.armor) & 2
	if get_parent() is Hud:
		get_parent().set_toggle("cloth_lab", true)
	RiderSkin.cloth_lab = true

func _design_row(top: int) -> void:
	var names := Wardrobe.designs(top)
	if names.is_empty():
		return
	var row := HBoxContainer.new()
	var caption := _text("Saved design", 15, Color.WHITE)
	caption.custom_minimum_size.x = 150
	row.add_child(caption)
	var pick := OptionButton.new()
	pick.fit_to_longest_item = false
	pick.clip_text = true
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.add_item("Garage colours")
	for label in names:
		pick.add_item(label)
	var active := names.find(Wardrobe.active_design(top)) + 1
	if not RiderSkin.cloth_lab or int(_look.armor) in [1, 3] or (top == 3 and int(_look.hoodie_model) != GarageLook.HOODIE_LAB):
		active = 0
	pick.select(active)
	var error := _wrap("Could not load this design. Check its PNG and pattern.")
	error.hide()
	pick.item_selected.connect(func(index: int):
		if not Wardrobe.equip(top, "" if index == 0 else names[index - 1]):
			pick.select(active)
			error.show()
			return
		if index > 0:
			_wear_lab(top)
		elif top == 3:
			_look.hoodie_model = GarageLook.HOODIE_STANDARD
		_changed()
		GarageLook.save()
		_show_tab(_tab))
	row.add_child(pick)
	_list.add_child(row)
	_list.add_child(error)
	if int(_look.armor) in [1, 3]:
		_list.add_child(_wrap("Wearing a saved design removes the chest protector."))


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
			_wear_lab(top)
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
			if layer == "beanie" and int(_look["helmet"]) not in [2, 3]:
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
	_status = _text("", 14, UiStyle.CREAM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	_list.add_child(_status)
	if Account.signed_in():
		_section("YOUR SHARED OUTFITS")
		var mine := _shared_list()
		_list.add_child(mine.get_parent())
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


func _delete_outfit(it: Dictionary, mine := true) -> void:
	var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/items/%d/delete" % int(it.id), {})
	if not r[0]:
		_say(str(r[2].get("error", "delete failed")))
		return
	_show_tab(UPLOAD if mine else OUTFITS)
	_say("Deleted “%s”." % it.name)


# ------------------------------------------------------------------ outfits tab (community)

func _build_outfits() -> void:
	var box := _shared_list()
	_list.add_child(_search_row("Search outfits, riders or codes", _outfit_search, _outfit_sort, "Most worn", func(text: String, sort: String) -> void:
		_outfit_search = text
		_outfit_sort = sort
		_load_outfits(box)))
	if AccountSync.has_kept():
		_list.add_child(_wrap("Signing in put on your account's outfit. The one this device had is still here."))
		var again := _button("Wear this device's outfit", func() -> void:
			if AccountSync.wear_kept():
				_look = GarageLook.get_look()
				_changed()
				_say("Swapped. Press it again to go back."), 15)
		again.custom_minimum_size = Vector2(0, 40)
		_list.add_child(again)
	_status = _text("", 14, UiStyle.CREAM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.hide()
	_list.add_child(_status)
	_list.add_child(box.get_parent())
	_say("Loading…")
	await Account.refresh_me(self)       # moderators get Delete on every outfit
	if is_instance_valid(box):
		_load_outfits(box)


func _load_outfits(box: VBoxContainer) -> void:
	var want := _outfit_search + "|" + _outfit_sort
	var q := "/api/items?kind=outfit&sort=%s&limit=60" % _outfit_sort
	if _outfit_search != "":
		q += "&q=" + _outfit_search.uri_encode()
	var r := await Account.request(self, HTTPClient.METHOD_GET, q)
	if not is_instance_valid(box) or want != _outfit_search + "|" + _outfit_sort:
		return
	if not r[0]:
		_say(str(r[2].get("error", "could not load outfits")))
		return
	for c in box.get_children():
		c.queue_free()
	var items: Array = r[2].get("items", [])
	_say("" if not items.is_empty() else ("Nothing found for “%s”." % _outfit_search if _outfit_search != ""
		else "No outfits yet. Share yours from the Upload tab!"))
	for it: Dictionary in items:
		box.add_child(_outfit_row(it, false))


func _outfit_row(it: Dictionary, mine: bool) -> Control:
	var row := _shared_row(it, mine)
	var h := row.get_child(0) as HBoxContainer
	if mine:
		var upd := _button("Update", Callable(), 14)
		upd.tooltip_text = "Replace it with what you're wearing now"
		UiStyle.sure(upd, "Sure?", func() -> void: _update_outfit(it), func() -> void:
			_say("Press Sure? to replace “%s” with what you're wearing now." % it.name))
		h.add_child(upd)
	else:
		h.add_child(_button("Wear", func() -> void: _wear(it), 16))
	if mine or Account.is_admin:
		var del := _button("Delete", Callable(), 14)
		UiStyle.quiet(del, 14)
		if not mine:
			del.tooltip_text = "Moderator: delete this for everyone"
		UiStyle.sure(del, "Sure?", func() -> void: _delete_outfit(it, mine), func() -> void:
			_say("Press Sure? to delete “%s” by %s for everyone." % [it.name, it.author]))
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
		_status.visible = t != ""        # (no empty line while there's nothing to say)


func _wrap(t: String) -> Label:
	var l := _text(t, 13, Color(1, 1, 1, 0.6))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


# ------------------------------------------------------------------ bike tab

const MxSetup := preload("res://scripts/mx_setup.gd")

func _mx_options(kind: Dictionary) -> void:
	_section("RACE KIT")
	var row := HBoxContainer.new()
	row.add_child(_text("Race number", 15, Color.WHITE))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var number := SpinBox.new()
	number.max_value = 999
	number.custom_minimum_size = Vector2(140, 38)
	number.value = int(_look["mx_number"])
	number.value_changed.connect(func(v: float) -> void:
		_look["mx_number"] = int(v)
		_changed())
	row.add_child(number)
	_list.add_child(row)
	_list.add_child(_wrap("1–999 on the front plate. Set to 0 to remove it."))
	_choice("Graphics", "mx_graphic", MxSetup.LIVERIES, false)
	_link("Match riding kit and goggles", func() -> void:
		MxSetup.graphics(_look, true)
		_changed())
	_choice("Tyres", "mx_tyre", ["All-round", "Soft soil", "Hardpack"], false, false)
	_list.add_child(_wrap("Soft soil bites in the wet. Hardpack rolls faster on dry ground."))
	if (kind["moto"] as Dictionary).has("gears"):
		_choice("Exhaust sound", "mx_exhaust", ["Stock", "Quiet trail", "Open race"], false, false)
	var tune := OptionButton.new()
	for label in MxSetup.SUSP:
		tune.add_item("Suspension  ·  " + label)
	tune.select(MxSetup.preset(_look))
	tune.set_item_disabled(4, true)
	tune.custom_minimum_size.y = 40
	tune.item_selected.connect(func(i: int) -> void:
		MxSetup.suspension(_look, i)
		_changed())
	_list.add_child(tune)
	_list.add_child(_wrap("Presets replace the shared spring and damping settings. Fine tune in the tweak menu."))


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
	if moto:
		_mx_options(kind)
	_link("Suspension, brakes%s: Tweak menu" % (" and motor" if moto else ""), tweaks_requested.emit)
	_kits("Stock paint", GarageLook.BIKE_KITS, "bike_kit", func(i: int) -> void: GarageLook.use_bike_kit(_look, i))
	_fold("CUSTOM PAINT", true)
	_paint_row("Frame", "frame_on", "frame")
	_paint_row("Frame accents", "accent_on", "accent")
	_paint_row("Decals", "decal_on", "decal")
	_paint_row("Fork & shock accents", "fork_on", "fork")
	_choice("Finish", "finish", GarageLook.FINISHES, false)
	_part_colours()
	if not moto:                               # (a motorbike's hub doesn't freewheel)
		_section("PARTS")
		var hubs: Array = FreehubSynth.PROFILES.map(func(p: Dictionary) -> String: return str(p.name))
		_choice("Rear hub", "hub", hubs, false, false)
		_list.add_child(_wrap("Fart hub: the loud, high-pitched buzz. Recorded BMX freewheel: a real hub recording."))


## Bagginess slider: 0 skin tight .. 30 as the style is cut .. 100 the baggiest thing ever.
## A tick marks the default (as cut), the slider snaps to it when dragged close, and Default
## puts it back. The mesh is rebuilt when you let go of the slider (or on each step from keys / a pad).
func _ora_controls() -> void:
	_colors("Loam frame", "ora_frame", GarageLook.SWATCHES, true)
	_colors("Strap", "ora_strap", GarageLook.SWATCHES, true)
	_colors("Strap logo", "ora_logo", GarageLook.SWATCHES, true)
	_colors("Lens", "ora_lens", GarageLook.SWATCHES, true)
	var row := HBoxContainer.new()
	row.add_child(_text("Lens darkness", 15, Color.WHITE))
	var slider := HSlider.new()
	slider.min_value = 10
	slider.max_value = 100
	slider.step = 1
	slider.value = _look.ora_tint
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(slider)
	var value := _text("%d%%" % slider.value, 15, Color.WHITE)
	row.add_child(value)
	slider.value_changed.connect(func(v: float):
		_look.ora_tint = int(v)
		value.text = "%d%%" % v
		_look.kit = -1
		_changed())
	_list.add_child(row)
	_link("Reset Loam goggle colours", func():
		var at := _scroll.scroll_vertical
		for key in ["ora_frame", "ora_strap", "ora_logo", "ora_lens", "ora_tint"]:
			_look[key] = GarageLook.DEFAULT[key]
		_look.kit = -1
		_changed()
		_show_tab(_tab)
		_scroll.set_deferred("scroll_vertical", at))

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
	var l := _text(t, 13, ACCENT_TEXT)
	_list.add_child(l)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.12)
	line.custom_minimum_size = Vector2(0, 1)
	_list.add_child(line)


## The stock kits as one dropdown ("Custom" shows when you've changed anything).
func _kits(label: String, kits: Array, key: String, use: Callable) -> void:
	# rider level, and what the next level unlocks (Progress)
	var lp := Progress.level_progress()
	var lv := _text("RIDER LEVEL %d  ·  %d / %d XP" % [Progress.level(), lp.x, lp.y], 14, ACCENT_TEXT)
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
	fg.bg_color = ACCENT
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
		head.add_theme_color_override(c, ACCENT_TEXT)
	head.add_theme_font_size_override("font_size", 15)
	_row_style(head)
	head.add_theme_font_override("font", UiStyle.bold_font())
	head.add_theme_font_size_override("font_size", 19)
	head.text = title.to_upper()
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		head.add_theme_color_override(c, ACCENT_TEXT)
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
		if key == "mx_graphic":
			MxSetup.graphics(_look)
		if key == "bike_model":
			GarageLook.set_bike(_look, int(_look[key]))      # (the id too: it's what picks the bike)
		if marks_kit:
			_look["kit" if rider else "bike_kit"] = -1
		_changed()
		if key == "hub":
			_preview_hub(i)
		if key in ["helmet", "armor", "top_style", "hoodie_model", "bottom_style", "bike_model"]:
			_show_tab(_tab)
		elif key in ["shoe_style", "mx_graphic"]:      # (far down the list: stay there)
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
			b.add_theme_stylebox_override(st, _chrome_style(3 if selected else 2 if lit else 1, Color.WHITE if selected else ACCENT if lit else Color(0.4, 0.4, 0.42)))
		return
	for st in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var s := StyleBoxFlat.new()
		s.bg_color = c
		s.set_corner_radius_all(4)
		var w := 3 if selected else (2 if st in ["hover", "focus"] else 1)
		s.set_border_width_all(w)
		s.border_color = Color.WHITE if selected else (ACCENT if st in ["hover", "focus"] else Color(1, 1, 1, 0.18))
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


## Buttons: the menus' cream pill with bold condensed text; selected / main action = red.
func _style(b: Button, on: bool) -> void:
	var face := ACCENT if on else UiStyle.CREAM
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
			p.border_color = Color.WHITE if on else ACCENT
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


## Setting rows that hold their own labels (colour rows, fold headers): dark row, red bar on hover.
func _row_style(b: Button) -> void:
	var on := false
	for st in ["normal", "disabled"]:
		b.add_theme_stylebox_override(st, _box(Color(UiStyle.ROW_ON, 0.9) if on else Color(0.15, 0.115, 0.085, 0.8), on))
	# selected = filled orange; hover / keyboard focus = outlined, so they don't look selected
	var hover := _box(Color(UiStyle.ROW_ON, 0.9) if on else Color(0.23, 0.18, 0.14, 0.9), true)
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
		s.border_color = ACCENT
	return s
