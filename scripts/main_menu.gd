class_name MainMenu
extends Control
## Title screen shown at launch (and from Pause > Main menu): LOAM and the map name top-left, then
## plain text rows, kept short like the pause menu (RIDE, ONLINE, MAPS, GARAGE, SETTINGS, QUIT):
## the selected one bright with a short red bar. ONLINE opens its own rows in place (MULTIPLAYER,
## COMMUNITY MAPS, BACK); MAPS lists the maps, then TUTORIAL, URBAN and CUSTOM MAPS (those two open
## their own rows, BACK returns to MAPS).
## RACE is hidden until the race system is redone. Top right: your profile (account, friends,
## your posts).
## Roller line and Trail Workshop are in the pause menu; body positions are in the tweak menu.
## The paused world stays visible behind a dark gradient on the left.

signal ride_pressed
signal tutorial_pressed        # TUTORIAL: onto the tutorial's course and into it
signal career_pressed          # CAREER: Career.begin()
signal race_pressed
signal community_pressed
signal multiplayer_pressed
signal profile_pressed
signal garage_pressed
signal custom_map_pressed(folder: String)   # main menu > CUSTOM MAPS > a converted map (custom_map.gd)
signal urban_pressed(city: String)    # the urban spot (urban_spot.gd); "" = the street spot, else a real city (urban_city.gd)
signal settings_pressed
signal quit_pressed
signal house_pressed                   # the house (house.gd); from inside it, back to walking

static var ACCENT: Color:
	get:
		return UiStyle.ACCENT
static var ACCENT_TEXT: Color:
	get:
		return UiStyle.ACCENT_TEXT
const ROW_W := 360.0

var map_name := "Green Hills"
var _rows: Array[Button] = []
var _last_row: Button                  # refocus(): back to the row a controller left from
var _race: Button
var _list: VBoxContainer
var _online_list: VBoxContainer       # ONLINE's rows, shown in place of the main ones
var _urban_list: VBoxContainer        # URBAN's rows: the street spot and the real cities
var _urban_row: Button
var _maps_list: VBoxContainer        # CHANGE MAP's rows: one per generated map
var _maps_row: Button
var _custom_list: VBoxContainer       # CUSTOM MAPS: the maps in user://maps/, rebuilt each time it opens
var _custom_row: Button
var _dl: MapDownloads                 # the server's custom maps (map_downloads.gd)
var _map_rows := {}                   # folder -> [row, entry]
var _dl_msg := ""                     # the last download's problem, shown as a row
var _online_row: Button
var _sub: Label
var _map_text := ""
var _pfp: Button
var _pfp_letter: Label
var _pfp_user: TextureRect
var _pfp_name: Label
var _pfp_online: Label
var _pfp_dot: TextureRect
var _online_req := 0


var _house_row: Button
var _tut_row: Button                  # MAPS > TUTORIAL
var _flat_row: Button
var _stitches_row: Button
var _gap: Control
const EGG := "jivjibb the goat"         # hidden: click the title five times
const EGG_BIG := "\"#ILOVEBIGFATSTINKYSWEATYMEN\"\n- WSA_IVY 2026"   # shown with it, big, in the middle
const EGG_CORNER := "\"I <3 tel aviv\" - rkbcreeper 2026"   # shown with it, bottom left, the same size
var _egg_clicks := 0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	# dark gradient on the left so the menu reads over the world
	var g := Gradient.new()
	g.set_color(0, Color(0.04, 0.03, 0.02, 0.78))
	g.set_color(1, Color(0.04, 0.03, 0.02, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(1, 0)
	var bg := TextureRect.new()
	bg.texture = gt
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	bg.offset_right = 760
	add_child(bg)

	var col := VBoxContainer.new()
	col.position = Vector2(72, 72)
	col.add_theme_constant_override("separation", 0)
	add_child(col)
	col.add_child(_wordmark())
	var cur := Terrain.saved_style()
	var virgin := Projects.on_virgin()
	var on_tut := Projects.on_tutorial()
	var flat := Projects.on_flat_grass()
	var stitches := Projects.on_stitches()
	_map_text = TenStitches.TITLE if stitches else "Virgin Ridges" if virgin else ("Tutorial course" if on_tut else ("Flat Grass" if flat else String(Terrain.STYLE_NAMES[cur])))
	_sub = _text(_map_text, 18, UiStyle.DIM)
	col.add_child(_sub)
	_gap = Control.new()
	_gap.custom_minimum_size = Vector2(0, 40)
	col.add_child(_gap)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	col.add_child(_list)
	_online_list = VBoxContainer.new()
	_online_list.add_theme_constant_override("separation", 2)
	_online_list.hide()
	col.add_child(_online_list)
	_urban_list = VBoxContainer.new()
	_urban_list.add_theme_constant_override("separation", 2)
	_urban_list.hide()
	col.add_child(_urban_list)
	_maps_list = VBoxContainer.new()
	_maps_list.add_theme_constant_override("separation", 2)
	_maps_list.hide()
	col.add_child(_maps_list)
	_custom_list = VBoxContainer.new()
	_custom_list.add_theme_constant_override("separation", 2)
	_custom_list.hide()
	col.add_child(_custom_list)
	_row("RIDE", func() -> void: ride_pressed.emit())
	if Career.ENABLED:                   # (hidden for now: career.gd)
		_row("CAREER", func() -> void: career_pressed.emit()).tooltip_text = "Chapter 1: Slash Pile"
	_house_row = _row("THE HOUSE", func() -> void: house_pressed.emit())
	_house_row.tooltip_text = "Walk around, sit down, see who's there"
	_house_row.hide()
	_race = _row("RACE", func() -> void: race_pressed.emit())
	_race.hide()
	_online_row = _row("ONLINE", _show_online.bind(true))
	_row("MULTIPLAYER", func() -> void: multiplayer_pressed.emit(), _online_list)
	_row("COMMUNITY MAPS", func() -> void: community_pressed.emit(), _online_list)
	_row("BACK", _show_online.bind(false), _online_list)
	# the generated ground: Green Hills, Ridgelands, Badlands or Forest (your edits on each are kept
	# separately)
	_maps_row = _row("MAPS", _show_maps.bind(true))
	_maps_row.tooltip_text = "Pick a map, the tutorial, street riding or a custom map. Your trails on each one are kept"
	for st in Terrain.STYLE_NAMES.size():
		var here := st == cur and not virgin and not on_tut and not flat and not stitches
		var name_up := String(Terrain.STYLE_NAMES[st]).to_upper()
		_row(name_up + ("   ·   YOU'RE HERE" if here else ""), func() -> void:
			if here:
				_show_maps(false)
				return
			Projects.open_world(st)      # (Virgin Ridges, Flat Grass and the tutorial are projects on a world: its own map back)
			get_tree().reload_current_scene(), _maps_list)
	# real ground (USGS elevation data): a project on the Badlands world, opened from here
	if not Terrain.virgin_heights().is_empty():
		var vr := _row("VIRGIN RIDGES (RECOMMENDED)" + ("   ·   YOU'RE HERE" if virgin else ""), func() -> void:
			if virgin:
				_show_maps(false)
				return
			if on_tut:
				Projects.leave_tutorial()
			Projects.open_virgin()
			get_tree().reload_current_scene(), _maps_list)
		vr.tooltip_text = "Real desert ridges near Virgin, Utah, from USGS elevation data: knife-edge spines, chutes and drops"
	# the long technical descent: a project on the Forest world, opened from here
	if TenStitches.available():
		_stitches_row = _row(TenStitches.TITLE.to_upper() + ("   ·   YOU'RE HERE" if stitches else ""), func() -> void:
			if stitches:
				_show_maps(false)
				return
			Projects.open_stitches()
			get_tree().reload_current_scene(), _maps_list)
		_stitches_row.tooltip_text = "Double black downhill, top to bottom: rock gardens, root webs, stairs, a slab and a creek"
	# level grass with nothing on it, to build on: a project on the Green Hills world, opened from here
	_flat_row = _row("FLAT GRASS" + ("   ·   YOU'RE HERE" if flat else ""), func() -> void:
		if flat:
			_show_maps(false)
			return
		Projects.open_flat_grass()
		get_tree().reload_current_scene(), _maps_list)
	_flat_row.tooltip_text = "Level grass with nothing on it: open the Trail Workshop and build your own trails"
	for b: Array in CustomMap.built_in():
		var folder: String = b[0]
		var r := _row(String(b[1]).to_upper(), func() -> void: custom_map_pressed.emit(folder), _maps_list)
		r.tooltip_text = String(b[2])
	var tut := _row("TUTORIAL" + ("   ·   YOU'RE HERE" if on_tut else ""), func() -> void: tutorial_pressed.emit(), _maps_list)
	_tut_row = tut
	tut.tooltip_text = "Everything in the game, one step at a time, on its own course"
	_urban_row = _row("URBAN", _show_urban.bind(true), _maps_list)
	_urban_row.tooltip_text = "Street riding: your own spot, or a real city"
	var street := _row("STREET SPOT", func() -> void: urban_pressed.emit(""), _urban_list)
	street.tooltip_text = "Concrete, rails and wooden ramps, with its own editor"
	for c: Array in UrbanCity.CITIES:
		var city: String = c[0]
		var r := _row(String(c[1]), func() -> void: urban_pressed.emit(city), _urban_list)
		r.tooltip_text = "The real streets (OpenStreetMap); add ledges, stairs and rails with B"
	_row("BACK", _show_urban.bind(false), _urban_list)
	if OS.get_name() != "Web" and not StoreBuild.steam():
		_custom_row = _row("CUSTOM MAPS", _show_custom.bind(true), _maps_list)
		_custom_row.tooltip_text = "Extra maps, downloaded from the game server"
	_row("BACK", _show_maps.bind(false), _maps_list)
	_row("GARAGE", func() -> void: garage_pressed.emit())
	_row("SETTINGS", func() -> void: settings_pressed.emit())
	if OS.get_name() != "Web":
		_row("QUIT", func() -> void: quit_pressed.emit())
	_build_profile_button()


func show_house() -> void:
	_house_row.show()


## Select the row last used (or the first) so a controller can carry on.
func refocus() -> void:
	var f := get_viewport().gui_get_focus_owner()
	if f != null and f.is_visible_in_tree():
		return
	if is_instance_valid(_last_row) and _last_row.is_visible_in_tree():
		_last_row.grab_focus()
	elif not _rows.is_empty():
		_rows[0].grab_focus()


func open(_rollers_available := false) -> void:
	set_interactive(true)
	show()
	update_profile()
	if _online_list.visible:
		_show_online(false)
	if _urban_list.visible:
		_show_urban(false)
	if _custom_list.visible:
		_show_custom(false)
	if _maps_list.visible:
		_show_maps(false)
	_rows[0].grab_focus()


## ONLINE's rows in place of the main ones (open), or back to the main rows on ONLINE.
func _show_online(open: bool) -> void:
	_online_list.visible = open
	_list.visible = not open
	_sub.text = "Online" if open else _map_text
	if open:
		(_online_list.get_child(0) as Button).grab_focus()
	else:
		_online_row.grab_focus()


## URBAN's rows in place of MAPS' rows, or back to them.
func _show_urban(open: bool) -> void:
	_urban_list.visible = open
	_maps_list.visible = not open
	_sub.text = "Urban" if open else "Maps"
	if open:
		(_urban_list.get_child(0) as Button).grab_focus()
	else:
		_urban_row.grab_focus()


## CHANGE MAP's rows in place of the main ones (starting on the map you're on), or back.
func _show_maps(open: bool) -> void:
	_maps_list.visible = open
	_list.visible = not open
	_gap.custom_minimum_size.y = 0.0 if open else 40.0       # (the longest list: BACK has to fit on a 768 screen)
	_sub.text = "Maps" if open else _map_text
	if open:
		# (Virgin Ridges' row comes right after the worlds')
		var row := Terrain.STYLE_NAMES.size() if Projects.on_virgin() else Terrain.saved_style()
		if Projects.on_tutorial():
			_tut_row.grab_focus()
		elif Projects.on_flat_grass():
			_flat_row.grab_focus()
		elif Projects.on_stitches() and _stitches_row:
			_stitches_row.grab_focus()
		else:
			(_maps_list.get_child(row) as Button).grab_focus()
	else:
		_maps_row.grab_focus()


## CUSTOM MAPS' rows (rebuilt from user://maps/ each time) in place of MAPS' rows, or back.
func _show_custom(open: bool) -> void:
	var keep := -1                 # (rebuilt while open: keep the focused row)
	for i in _custom_list.get_child_count():
		if _custom_list.get_child(i).has_focus():
			keep = i
	for b in _custom_list.get_children():
		_rows.erase(b)
		_custom_list.remove_child(b)
		b.queue_free()
	_map_rows.clear()
	if open:
		if _dl == null:
			_dl = MapDownloads.new()
			add_child(_dl)
			_dl.catalog_changed.connect(func() -> void:
				if _custom_list.visible:
					_show_custom(true))
			_dl.progress.connect(_map_progress)
			_dl.finished.connect(func(folder: String, ok: bool, msg: String) -> void:
				_dl_msg = "" if ok else msg
				if _custom_list.visible:
					_show_custom(true)
				if ok and _custom_list.visible:
					custom_map_pressed.emit(folder))
		if not _custom_list.visible:
			_dl.fetch_catalog()
		var maps := _dl.entries()
		for e: Dictionary in maps:
			var f: String = e["folder"]
			var b := _row(_map_label(e), func() -> void: _pick_map(e), _custom_list)
			b.tooltip_text = "Downloads once from the game server, then it's yours" if not e["local"] else ""
			_map_rows[f] = [b, e]
		if maps.is_empty():
			_row("NO MAPS YET" if Account.server != "" else "NO SERVER SET (PROFILE)", func() -> void: pass, _custom_list)
		if _dl_msg != "":
			_row(_dl_msg.to_upper(), func() -> void: pass, _custom_list)
		var fold := _row("OPEN MAPS FOLDER", func() -> void:
			DirAccess.make_dir_recursive_absolute(CustomMap.maps_folder())
			OS.shell_open(CustomMap.maps_folder()), _custom_list)
		fold.tooltip_text = CustomMap.maps_folder()
		_row("BACK", _show_custom.bind(false), _custom_list)
	_custom_list.visible = open
	_maps_list.visible = not open
	_sub.text = "Custom maps" if open else "Maps"
	if open:
		var n := _custom_list.get_child_count()
		if n > 0:
			(_custom_list.get_child(clampi(keep, 0, n - 1)) as Button).grab_focus.call_deferred()
	else:
		_dl_msg = ""
		if _custom_row:
			_custom_row.grab_focus()


func _map_label(e: Dictionary) -> String:
	var t := String(e["title"]).to_upper()
	if _dl and _dl.busy == e["folder"]:
		return t + "   ·   DOWNLOADING…  (PRESS TO STOP)"
	if not e["local"]:
		return t + "   ·   DOWNLOAD %d MB" % maxi(1, roundi(int(e["size"]) / 1048576.0))
	if e["update"]:
		return t + "   ·   UPDATE %d MB" % maxi(1, roundi(int(e["size"]) / 1048576.0))
	return t


func _pick_map(e: Dictionary) -> void:
	var f: String = e["folder"]
	if _dl.busy == f:
		_dl.cancel()
	elif _dl.busy != "":
		return                      # one download at a time
	elif not e["local"] or e["update"]:
		_dl_msg = ""
		_dl.download(f)
		_show_custom(true)
	else:
		custom_map_pressed.emit(f)


func _map_progress(folder: String, done: int, total: int) -> void:
	if not _map_rows.has(folder):
		return
	var b: Button = _map_rows[folder][0]
	var t := String(_map_rows[folder][1]["title"]).to_upper()
	b.text = t + "   ·   %d%%  (%d / %d MB)  PRESS TO STOP" % [roundi(100.0 * done / maxf(total, 1.0)), done / 1048576, maxi(total / 1048576, 1)]


## Esc / B: out of the ONLINE or MAPS rows, or from URBAN / CUSTOM MAPS back to MAPS. True if it did something.
func back() -> bool:
	if _online_list.visible:
		_show_online(false)
		return true
	if _urban_list.visible:
		_show_urban(false)
		return true
	if _maps_list.visible:
		_show_maps(false)
		return true
	if _custom_list.visible:
		_show_custom(false)
		return true
	return false


# ------------------------------------------------------------------ profile button (top right)

func _build_profile_button() -> void:
	_pfp = Button.new()
	_pfp.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_pfp.offset_left = -300
	_pfp.offset_right = -40
	_pfp.offset_top = 40
	_pfp.offset_bottom = 104
	_pfp.focus_mode = Control.FOCUS_ALL
	_pfp.tooltip_text = "Your profile: friends, your maps and outfits, account"
	for st in ["normal", "disabled", "hover", "pressed", "hover_pressed"]:
		_pfp.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var ring := StyleBoxFlat.new()          # controller focus: a thin underline, nothing more
	ring.bg_color = Color(0, 0, 0, 0)
	ring.border_width_bottom = 2
	ring.border_color = ACCENT
	_pfp.add_theme_stylebox_override("focus", ring)
	_pfp.pressed.connect(func() -> void: profile_pressed.emit())
	add_child(_pfp)
	var h := HBoxContainer.new()
	h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 10
	h.offset_right = -10
	h.alignment = BoxContainer.ALIGNMENT_END
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pfp.add_child(h)
	var names := VBoxContainer.new()
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", -2)
	names.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(names)
	_pfp_name = _text("", 18, Color.WHITE)
	_pfp_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	names.add_child(_pfp_name)
	var online_row := HBoxContainer.new()
	online_row.alignment = BoxContainer.ALIGNMENT_END
	online_row.add_theme_constant_override("separation", 5)
	online_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	names.add_child(online_row)
	_pfp_dot = Icons.rect("dot", 9, Color("#5fd38d"))
	_pfp_dot.hide()
	online_row.add_child(_pfp_dot)
	_pfp_online = _text("", 12, UiStyle.DIM)
	_pfp_online.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	online_row.add_child(_pfp_online)
	var avatar := Panel.new()
	avatar.custom_minimum_size = Vector2(40, 40)
	avatar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var round := StyleBoxFlat.new()
	round.bg_color = ACCENT
	round.set_corner_radius_all(20)
	avatar.add_theme_stylebox_override("panel", round)
	h.add_child(avatar)
	_pfp_letter = _text("", 24, Color.WHITE)
	_pfp_letter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pfp_letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pfp_letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	avatar.add_child(_pfp_letter)
	_pfp_user = Icons.rect("user", 28)
	_pfp_user.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_pfp_user.offset_left = -14
	_pfp_user.offset_top = -14
	_pfp_user.offset_right = 14
	_pfp_user.offset_bottom = 14
	avatar.add_child(_pfp_user)


## Name, initial and how many friends are online (asks the server when signed in).
func update_profile() -> void:
	if _pfp == null:
		return
	if not Account.signed_in():
		_pfp_name.text = "Sign in"
		_pfp_online.text = ""
		_pfp_letter.text = ""
		_pfp_user.show()
		_pfp_dot.hide()
		return
	_pfp_name.text = Account.user_name
	_pfp_letter.text = Account.user_name.left(1).to_upper()
	_pfp_user.hide()
	_pfp_online.text = ""
	_online_req += 1
	var req := _online_req
	var r := await Account.request(self, HTTPClient.METHOD_GET, "/api/friends")
	if req != _online_req or not r[0]:
		return
	var online := 0
	for f: Dictionary in r[2].get("friends", []):
		if f.get("online", false):
			online += 1
	var waiting: int = (r[2].get("incoming", []) as Array).size()
	var bits: Array[String] = []
	if online > 0:
		bits.append("%d friend%s online" % [online, "" if online == 1 else "s"])
	if waiting > 0:
		bits.append("%d request%s" % [waiting, "" if waiting == 1 else "s"])
	_pfp_online.text = "  ·  ".join(bits)
	_pfp_online.add_theme_color_override("font_color", Color("#5fd38d") if online > 0 else UiStyle.DIM)
	_pfp_dot.visible = online > 0


## RACE shows only when this map has a track (a start and a finish from the Workshop).
func set_race(available: bool, ranked: bool) -> void:
	_race.visible = false and available       # hidden until the race system is redone
	_race.tooltip_text = "Timed run · leaderboard" if ranked else "Timed test run"


func focus_row(label: String) -> void:
	for b in _rows:
		if b.text.strip_edges() == label:
			var in_online := b.get_parent() == _online_list
			if in_online != _online_list.visible:
				_online_list.visible = in_online
				_list.visible = not in_online
				_sub.text = "Online" if in_online else _map_text
			b.grab_focus()


## Turned off while the settings panel is open on top, so focus can't wander into the rows.
func set_interactive(on: bool) -> void:
	for b: Button in _rows + ([_pfp] as Array[Button]):
		b.focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
		b.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	_list.modulate.a = 1.0 if on else 0.35
	_online_list.modulate.a = _list.modulate.a
	_urban_list.modulate.a = _list.modulate.a
	_maps_list.modulate.a = _list.modulate.a
	_custom_list.modulate.a = _list.modulate.a
	_pfp.modulate.a = 1.0 if on else 0.35


## The title: LOAM in heavy capitals, nothing else.
func _wordmark() -> Control:
	var title := _text("LOAM", 88, UiStyle.TEXT)
	title.add_theme_font_override("font", UiStyle.wordmark_font())
	title.add_theme_constant_override("line_spacing", -18)
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title.gui_input.connect(func(e: InputEvent) -> void:
		var mb := e as InputEventMouseButton
		if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_egg_clicks += 1
			if _egg_clicks >= 5:
				_egg_clicks = 0
				_show_egg())
	return title


func _show_egg() -> void:
	if _sub.text == EGG:
		return
	var was := _sub.text
	_sub.text = EGG
	_sub.add_theme_color_override("font_color", ACCENT_TEXT)
	var corner := _text(EGG_CORNER, 18, ACCENT_TEXT)
	corner.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_KEEP_SIZE, 28)
	corner.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(corner)
	get_tree().create_timer(4.0).timeout.connect(corner.queue_free)
	# (sized to the window: the long line fits across a small one too)
	var big := _text(EGG_BIG, clampi(int(get_viewport_rect().size.x / 28.0), 24, 96), ACCENT_TEXT)
	big.add_theme_font_override("font", UiStyle.wordmark_font())
	big.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	big.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	big.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(big)
	get_tree().create_timer(4.0).timeout.connect(big.queue_free)
	await get_tree().create_timer(4.0).timeout
	if _sub.text == EGG:           # (opening ONLINE etc. has already changed it)
		_sub.text = was
	_sub.add_theme_color_override("font_color", UiStyle.DIM)


func _text(t: String, size_px: int, c: Color) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", c)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.5))
	l.add_theme_constant_override("shadow_offset_x", 1)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## A plain text row: dim until selected (mouse over or controller focus), then a red sticker.
func _row(label: String, cb: Callable, into: VBoxContainer = null) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(ROW_W, 46)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = label
	UiStyle.menu_row(b, 33, Color(UiStyle.TEXT, 0.78 if label not in ["QUIT", "BACK"] else 0.5))
	b.mouse_entered.connect(b.grab_focus)
	b.focus_entered.connect(func() -> void: _last_row = b)
	b.pressed.connect(cb)
	(into if into else _list).add_child(b)
	_rows.append(b)
	return b


func _box(c: Color, accent: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.set_corner_radius_all(3)
	s.content_margin_left = 10
	if accent:
		s.border_width_left = 4
		s.border_color = ACCENT
	return s
