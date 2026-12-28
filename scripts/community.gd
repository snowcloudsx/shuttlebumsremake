class_name Community
extends CanvasLayer
## Community pages, in three sections, backed by server/share_server.py:
##   "maps" (COMMUNITY MAPS on the home screen / pause menu): Browse (one search box: names, riders
##     or a share code), My maps, and Share a map (the map you're on, with the picture it gets).
##   "multiplayer" (MULTIPLAYER on the home screen): Live rides (who rides online now, by map,
##     with Join) and Friends.
##   "profile" (the profile button, top right of the home screen): Friends, My posts (maps and
##     outfits) and Account (sign in, password, server).
## Maps show as cards. Picking one opens its own page (_open_item) with everything you can do with
## it: ride, remix, like, copy its code; for your own also edit, replace and delete.
## Community outfits live in the Garage (garage.gd, Outfits and Upload tabs).
## Sharing, posting race times and friends need an account (see Account); browsing doesn't.
##
## Maps: the Trail Workshop save (Terrain.SAVE_PATH) is uploaded as-is. Downloading one
## backs up the current map to user://maps/ first, then loads the new map by reloading
## the scene. Outfits: GarageLook.export_outfit() as JSON, with PNG layers base64-encoded.
## Every upload gets a 6-letter share code; friends can type it in the search to find that item.

signal closed
signal map_loading            # main.gd reloads the scene after this
signal house_requested(rider: String)  # join someone in the house (house.gd)
signal join_requested(rider: String)   # ride with a friend on this same map (main.gd -> Net)

## Set by main: the map you're on (Race.map_identity key), to tell when a friend shares it.
var current_map_key := ""
var ride_map_key := ""          # the loaded map's, also while you're in the house
var current_map_name := ""
var net: Net                  # set by main: connection state for the Live tab

const BACKUP_DIR := "user://maps"
const HEARTBEAT := 120.0      # while signed in, tell the server you're online this often
const MARGIN_X := 56.0
const GAP := 16               # between cards
const CARD_MIN := 280.0       # px a card is never narrower than (as many to a row as fit)
const LIST_W := 900.0         # px, widest a list of rows gets: the name and its buttons stay together
const ACCOUNT_W := 460.0
const SIDE_W := 360.0         # the column of buttons on a map's page
const PAGE := 24              # maps loaded at a time
const TYPE_WAIT := 0.4        # s after the last letter before the search runs
const PICTURE := Vector2i(480, 270)
const PICTURE_MAX := 200 * 1024   # bytes (the server drops pictures over 256 KB)
const GREEN := Color("#5fd38d")
const SORTS := [["new", "Newest"], ["top", "Most liked"], ["downloads", "Most ridden"]]
const DIFFS := ["Green", "Blue", "Black", "Double black"]
const DIFF_MARKS := ["●", "■", "◆", "◆◆"]
const USE := {"map": "Ride", "outfit": "Wear", "moveset": "Use"}

var terrain: Terrain

var _section := "maps"        # maps | profile | multiplayer
var _tab := "map"             # map | mine | share | friends | account | live
var _live_t := 0.0
var _live_was := ""           # what the Live list shows, to leave it alone while nothing changes
var _sort := "new"
var _offset := 0
var _profile := ""            # browsing this rider's maps (from a map or the friends list)
var _profile_from := ""       # the section you came to them from, to go back to
var _seq := 0                 # goes up with every page shown: a late answer for an old one is dropped
var _type_t := 0.0
var _root: Control
var _title: Label
var _subtitle: Label
var _tabs_row: HBoxContainer
var _tab_buttons := {}
var _pad_hint: Label
var _filter_row: HBoxContainer
var _search: LineEdit
var _sort_row: HBoxContainer
var _scroll: ScrollContainer
var _list: VBoxContainer
var _grid: GridContainer      # browse: the map cards
var _more: Button
var _item_scroll: ScrollContainer   # one map's page, over the list
var _item_box: HBoxContainer
var _item_from: Control       # the card it was opened from
var _status: Label
var _thumbs := {}             # id -> ImageTexture
var _liked := {}              # id -> true, this session
var _shot := PackedByteArray()      # the picture on the Share page
var _typed_name := ""
var _beat := 0.0


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	Account.ensure_loaded()
	_build()
	hide()


func _process(delta: float) -> void:
	if visible:
		_pad_hint.visible = Pad.using_pad and _shown_tabs().size() > 1
		if _tab == "live":
			_live_t -= delta
			if _live_t <= 0.0:
				_live_t = 5.0
				_show_live(true)
		if _type_t > 0.0:
			_type_t -= delta
			if _type_t <= 0.0 and _tab == "map":
				_refresh()
	if not Account.signed_in():
		return
	_beat -= delta
	if _beat <= 0.0:
		_beat = HEARTBEAT
		Account.request(self, HTTPClient.METHOD_GET, "/api/me")    # presence, for friends


func open(section := "maps", tab := "") -> void:
	_section = section
	show()
	_profile = ""
	_profile_from = ""
	_search.text = ""
	_set_tabs()
	var first: String = tab if tab != "" else {"maps": "map", "multiplayer": "live"}.get(section,
		"friends" if Account.signed_in() else "account")
	_show_tab(first)
	_focus(_tab_buttons[first])
	_check_admin()


## Moderators get Delete on everything: ask the server (the button is on each map's page).
func _check_admin() -> void:
	await Account.refresh_me(self)
	_set_tabs()


func close() -> void:
	hide()
	closed.emit()


## Back / Esc / (B): one step at a time. A map's page, then a rider's maps, then out.
func _back() -> void:
	if _item_scroll.visible:
		_close_item()
	elif _profile != "":
		_profile = ""
		if _profile_from != "":
			open(_profile_from, "friends")
		else:
			_show_tab("map")
			_focus(_tab_buttons["map"])
	else:
		close()


## Where the keys and the controller are now. With the mouse nothing's outlined until you use them.
static func _focus(c: Control) -> void:
	if is_instance_valid(c) and c.is_inside_tree():
		c.grab_focus(not Pad.using_pad)


func _shown_tabs() -> Array[String]:
	var out: Array[String] = []
	for t: String in _tab_buttons:
		if (_tab_buttons[t] as Button).visible:
			out.append(t)
	return out


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu")):
		_back()
		get_viewport().set_input_as_handled()
	elif visible and event is InputEventJoypadButton and event.pressed:
		# controller: LB / RB step through the tabs shown for this section
		var d := 0
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER: d = -1
			JOY_BUTTON_RIGHT_SHOULDER: d = 1
		if d == 0:
			return
		var shown := _shown_tabs()
		if shown.size() > 1:
			var next := shown[posmod(shown.find(_tab) + d, shown.size())]
			_profile = ""
			_show_tab(next)
			_focus(_tab_buttons[next])
		get_viewport().set_input_as_handled()


func _request(method: int, path: String, body: Variant = null, raw := false) -> Array:
	return await Account.request(self, method, path, body, raw)


# ================================================================== tabs

func _show_tab(tab: String) -> void:
	_tab = tab
	_seq += 1
	_live_was = ""
	_hide_item()
	for t: String in _tab_buttons:
		(_tab_buttons[t] as Button).set_pressed_no_signal(t == tab)
	_filter_row.visible = tab == "map" and _profile == ""
	_set_status("")
	match tab:
		"map":
			_refresh()
		"mine":
			_show_mine()
		"share":
			_show_share()
		"friends":
			_show_friends()
		"account":
			_show_account()
		"live":
			_live_t = 5.0
			_show_live()


func _clear_list() -> void:
	_more.hide()
	_scroll.scroll_vertical = 0
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()


## Which tabs this section has, what they're called and the title over them.
func _set_tabs() -> void:
	var on := Account.signed_in()
	var shown: Array = {"maps": ["map", "mine", "share"], "multiplayer": ["live", "friends"],
		"profile": ["friends", "mine", "account"] if on else ["account"]}[_section]
	for t: String in _tab_buttons:
		(_tab_buttons[t] as Button).visible = t in shown
	_tabs_row.visible = shown.size() > 1
	(_tab_buttons["mine"] as Button).text = "My maps" if _section == "maps" else "My posts"
	_title.text = {"maps": "COMMUNITY MAPS", "multiplayer": "MULTIPLAYER"}.get(_section,
		Account.user_name.to_upper() if on else "SIGN IN")
	_subtitle.text = {"maps": "Trails built by other riders. Pick one to ride it, or share yours.",
		"multiplayer": "See who's riding online and ride with them."}.get(_section,
		"Your friends, what you've shared and your account." if on else "To share maps and outfits, post race times and add friends.")
	if Account.is_admin:
		_subtitle.text += "  (moderator)"


# ================================================================== browse

func _refresh(append := false) -> void:
	_type_t = 0.0
	_seq += 1
	var me := _seq
	var text := _search.text.strip_edges() if _profile == "" else ""
	if not append:
		_offset = 0
		if _list.get_child_count() == 0 or _grid == null or not is_instance_valid(_grid) or not _grid.is_inside_tree():
			_clear_list()
			_list.add_child(_message("Loading…"))
	_more.disabled = true
	var q := "/api/items?kind=map&sort=%s&offset=%d&limit=%d" % [_sort, _offset, PAGE]
	if _profile != "":
		q += "&owner=" + _profile.uri_encode()
	elif text != "":
		q += "&q=" + text.uri_encode()
	var r := await _request(HTTPClient.METHOD_GET, q)
	if me != _seq:
		return
	_more.disabled = false
	if not r[0]:
		_failed(r, _refresh.bind(append))
		return
	var items: Array = r[2].get("items", [])
	if items.is_empty() and not append and _is_code(text):
		items = await _other_by_code(text)
		if me != _seq:
			return
	if not append:
		_clear_list()
		if _profile != "":
			_list.add_child(_profile_header(_profile, items.size(), bool(r[2].get("more", false))))
		_grid = _new_grid()
		_list.add_child(_grid)
	for it: Dictionary in items:
		_grid.add_child(_card(it))
	_fit_grid(_grid)
	_offset += items.size()
	_more.visible = bool(r[2].get("more", false))
	if items.is_empty() and not append:
		if _profile != "":
			_list.add_child(_message("%s hasn't shared any maps yet." % _profile))
		elif text != "":
			_list.add_child(_message("Nothing found for “%s”." % text, "Try part of a map's name, a rider's name, or a 6-letter share code.",
				"Show all maps", func() -> void:
					_search.text = ""
					_refresh()))
		else:
			_list.add_child(_message("No maps shared yet.", "Be the first!", "Share a map", func() -> void: _show_tab("share")))


static func _is_code(t: String) -> bool:
	return RegEx.create_from_string("^[A-Za-z2-9]{6}$").search(t) != null


## A share code that isn't a map's: the outfit or moveset it belongs to, if any.
func _other_by_code(code: String) -> Array:
	for kind: String in ["outfit", "moveset"]:
		var r := await _request(HTTPClient.METHOD_GET, "/api/items?kind=%s&q=%s&limit=10" % [kind, code.uri_encode()])
		if r[0]:
			var hit: Array = (r[2].get("items", []) as Array).filter(func(it: Dictionary) -> bool: return str(it.code) == code.to_upper())
			if not hit.is_empty():
				return hit
	return []


func _new_grid() -> GridContainer:
	var g := GridContainer.new()
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", GAP)
	g.add_theme_constant_override("v_separation", GAP)
	g.resized.connect(_fit_grid.bind(g))
	return g


## As many cards to a row as fit, all the same width, the pictures 16:9.
func _fit_grid(g: GridContainer) -> void:
	var w := g.size.x if g.size.x > 1.0 else _content_w()
	g.columns = maxi(1, int((w + GAP) / (CARD_MIN + GAP)))
	var card := floorf((w - GAP * (g.columns - 1)) / g.columns)
	for c in g.get_children():
		(c as Control).custom_minimum_size.x = card
		(c.get_meta("picture") as Control).custom_minimum_size.y = roundf(card * 9.0 / 16.0)


func _content_w() -> float:
	return _root.get_viewport_rect().size.x - MARGIN_X * 2.0 - 12.0


static func _is_mine(it: Dictionary) -> bool:
	return Account.signed_in() and bool(it.get("owned", false)) and str(it.author).to_lower() == Account.user_name.to_lower()


static func _count(n: int) -> String:
	return str(n) if n < 1000 else ("%.1fk" % (n / 1000.0)).replace(".0k", "k")


func _picture(it: Dictionary) -> Control:
	var frame := ColorRect.new()
	frame.color = Color(1, 1, 1, 0.035)
	frame.clip_contents = true
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var thumb := TextureRect.new()
	thumb.set_anchors_preset(Control.PRESET_FULL_RECT)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(thumb)
	if it.get("has_thumb", false):
		_load_thumb(int(it.id), thumb)
	return frame


## "◆ Black" on a dark tag (the double-black diamonds can't be read straight on a picture).
func _difficulty_tag(diff: int, face := Color(0.05, 0.04, 0.03, 0.82)) -> Control:
	var tag := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = face
	s.set_corner_radius_all(3)
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 2
	s.content_margin_bottom = 2
	tag.add_theme_stylebox_override("panel", s)
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(UiStyle.label(DIFF_MARKS[diff], 13, [Color("#58c763"), Color("#5b96f2"), Color.WHITE, Color.WHITE][diff]))
	h.add_child(UiStyle.label(DIFFS[diff], 13, UiStyle.TEXT))
	tag.add_child(h)
	return tag


## A map as a card: picture, name, maker, likes and rides. All of it is one button.
func _card(it: Dictionary) -> Control:
	var card := PanelContainer.new()
	var sb := UiStyle.box(UiStyle.ROW, false)
	sb.set_content_margin_all(0)
	card.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	card.add_child(col)
	var pic := _picture(it)
	card.set_meta("picture", pic)
	col.add_child(pic)
	var diff := int(it.get("difficulty", -1))
	if diff >= 0:
		var tag := _difficulty_tag(clampi(diff, 0, 3))
		tag.position = Vector2(8, 8)
		pic.add_child(tag)
	var pad := MarginContainer.new()
	for side: String in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	pad.add_theme_constant_override("margin_top", 8)
	pad.add_theme_constant_override("margin_bottom", 10)
	col.add_child(pad)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	pad.add_child(body)
	var title := _one_line(str(it.name), 18, UiStyle.TEXT)
	title.add_theme_font_override("font", UiStyle.bold_font())
	body.add_child(title)
	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", 10)
	body.add_child(meta)
	var kind := {"outfit": "Outfit", "moveset": "Moveset"}.get(str(it.kind), "Map") as String
	var by := "by " + str(it.author)
	if _is_mine(it):
		by = "code " + str(it.code) if _tab == "mine" else "by you"
	elif it.kind != "map":
		by = "%s by %s" % [kind, it.author]
	var who := _one_line(by, 14, UiStyle.DIM)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_child(who)
	meta.add_child(Icons.stats([["heart", _count(int(it.likes))], ["download", _count(int(it.downloads))]], 13, UiStyle.DIM))
	var b := Button.new()
	b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	for st: String in ["hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, UiStyle.outline(Color(UiStyle.CREAM, 0.5)))
	b.add_theme_stylebox_override("focus", UiStyle.outline(UiStyle.ACCENT, 3))
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func() -> void: _open_item(it, b))
	card.add_child(b)
	return card


func _one_line(text: String, size_px: int, color: Color) -> Label:
	var l := UiStyle.label(text, size_px, color)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _load_thumb(id: int, target: TextureRect) -> void:
	if _thumbs.has(id):
		target.texture = _thumbs[id]
		return
	var r := await _request(HTTPClient.METHOD_GET, "/api/items/%d/thumb" % id, null, true)
	if not r[0] or not is_instance_valid(target):
		return
	var img := Image.new()
	if img.load_png_from_buffer(r[2]) == OK:
		_thumbs[id] = ImageTexture.create_from_image(img)
		target.texture = _thumbs[id]


# ================================================================== one map's page

func _hide_item() -> void:
	_item_scroll.hide()
	_scroll.show()
	for c in _item_box.get_children():
		_item_box.remove_child(c)
		c.queue_free()


## Back to the cards, on the one you came from.
func _close_item() -> void:
	_hide_item()
	_filter_row.visible = _tab == "map" and _profile == ""
	_set_status("")
	if is_instance_valid(_item_from) and _item_from.is_visible_in_tree():
		_focus(_item_from)
	else:
		_focus(_tab_buttons[_tab])


## Everything about one map (or outfit / moveset), and everything you can do with it.
func _open_item(it: Dictionary, from: Control = null) -> void:
	_hide_item()
	_item_from = from
	_scroll.hide()
	_filter_row.hide()
	_item_scroll.show()
	_item_scroll.scroll_vertical = 0
	_set_status("")
	var mine := _is_mine(it)
	var is_map: bool = it.kind == "map"

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	_item_box.add_child(left)
	var pic := _picture(it)
	left.set_meta("picture", pic)
	left.add_child(pic)
	var about := str(it.get("description", ""))
	if about != "":
		var l := UiStyle.label(about, 17, UiStyle.TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		left.add_child(l)

	var side := VBoxContainer.new()
	side.custom_minimum_size.x = SIDE_W
	side.add_theme_constant_override("separation", 8)
	_item_box.add_child(side)
	var diff := int(it.get("difficulty", -1))
	if diff >= 0:
		side.add_child(_difficulty_tag(clampi(diff, 0, 3), Color(1, 1, 1, 0.09)))
	var title := UiStyle.heading(str(it.name), 32)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(title)
	if bool(it.get("owned", false)) and not mine:
		var by := LinkButton.new()
		by.text = "by " + str(it.author)
		by.underline = LinkButton.UNDERLINE_MODE_ON_HOVER
		by.add_theme_font_size_override("font_size", 17)
		by.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT)
		by.add_theme_stylebox_override("focus", UiStyle.outline(Color(UiStyle.CREAM, 0.7)))
		by.tooltip_text = "See the maps %s shared" % it.author
		by.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		by.pressed.connect(func() -> void: _open_profile(str(it.author)))
		side.add_child(by)
	else:
		side.add_child(UiStyle.label("by you" if mine else "by " + str(it.author), 17, UiStyle.DIM))
	var facts := _note(_facts(it))
	side.add_child(facts)
	if it.get("remix_of") != null and str(it.get("remix_name", "")) != "":
		side.add_child(_note("Remix of “%s” by %s" % [it.remix_name, it.get("remix_author", "?")]))
	side.add_child(_spacer(4))

	var use := _button(String(USE.get(it.kind, "Use")).to_upper())
	use.custom_minimum_size.y = 54
	UiStyle.primary(use, 24)
	use.pressed.connect(func() -> void:
		use.disabled = true
		await _download(int(it.id), str(it.name))
		if is_instance_valid(use):
			use.disabled = false)
	side.add_child(use)
	if is_map:
		var remix := _button("Open a copy in the Workshop" if mine else "Remix it in the Workshop")
		remix.tooltip_text = "It opens as a new project of yours to change. " + ("" if mine else "Sharing it credits %s." % it.author)
		remix.pressed.connect(func() -> void: _remix(int(it.id), str(it.name)))
		side.add_child(remix)
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 8)
	side.add_child(pair)
	if not mine:
		var like := _button("")
		like.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_like_face(like, it)
		like.pressed.connect(func() -> void:
			var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
			if not r[0]:
				_set_status(str(r[2].get("error", "")), true)
				return
			if not r[2].get("already", false):
				it.likes = int(it.likes) + 1
			_liked[int(it.id)] = true
			if is_instance_valid(like):
				_like_face(like, it)
				facts.text = _facts(it))
		pair.add_child(like)
	var code := _button("Copy code  " + str(it.code))
	code.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code.tooltip_text = "Send it to a friend: typing it in the search finds this %s" % ("map" if is_map else it.kind)
	code.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(str(it.code))
		_set_status("Copied %s. Anyone can type it in the search to find this." % it.code))
	pair.add_child(code)

	if mine:
		_owner_tools(it, side)
	else:
		var small := HBoxContainer.new()
		side.add_child(small)
		var report := _button("Report")
		UiStyle.quiet(report)
		_sure(report, "Report it? Press again", func() -> void:
			var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/report" % int(it.id), {})
			_set_status("Reported. Thanks!" if r[0] else str(r[2].get("error", "")), not r[0]))
		small.add_child(report)
		if Account.is_admin:
			var del := _button("Delete (moderator)")
			UiStyle.quiet(del)
			_sure(del, "Delete for everyone? Press again", func() -> void: _delete_item(it))
			small.add_child(del)
	_fit_item()
	# (the list follows the focus, and would before the page has its real height: back to the top after)
	await get_tree().process_frame
	_focus(use)
	for k in 2:
		await get_tree().process_frame
	if is_instance_valid(use) and use.is_inside_tree():
		_item_scroll.scroll_vertical = 0


func _facts(it: Dictionary) -> String:
	var rides: String = {"map": "rides", "outfit": "wears"}.get(str(it.kind), "uses")
	var out := "%s %s  ·  %s %s" % [_count(int(it.likes)), "like" if int(it.likes) == 1 else "likes",
		_count(int(it.downloads)), rides.trim_suffix("s") if int(it.downloads) == 1 else rides]
	out += "\nShared " + _day(float(it.get("created", 0)))
	if int(it.get("version", 1)) > 1 and it.get("updated") != null:
		out += ", updated " + _day(float(it.updated))
	return out


static func _day(unix: float) -> String:
	var d := Time.get_datetime_dict_from_unix_time(int(unix + Time.get_time_zone_from_system().bias * 60.0))
	return "%s %d, %d" % [["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][int(d.month) - 1], d.day, d.year]


func _like_face(b: Button, it: Dictionary) -> void:
	var done := _liked.has(int(it.id))
	b.text = "Liked" if done else "Like"
	b.disabled = done
	Icons.on_button(b, "heart" if done else "heart_outline", 18)


## Picture and buttons side by side, the picture as large as the window leaves room for.
func _fit_item() -> void:
	if _item_box.get_child_count() == 0:
		return
	var left := _item_box.get_child(0) as Control
	var w := clampf(_content_w() - SIDE_W - 32.0, 240.0, 720.0)
	left.custom_minimum_size.x = w
	(_item_box.get_child(1) as Control).custom_minimum_size.x = clampf(_content_w() - w - 32.0, SIDE_W, ACCOUNT_W)
	(left.get_meta("picture") as Control).custom_minimum_size.y = roundf(w * 9.0 / 16.0)


## Your own: its name, description and difficulty, then replace or delete it.
func _owner_tools(it: Dictionary, side: VBoxContainer) -> void:
	var is_map: bool = it.kind == "map"
	side.add_child(UiStyle.section("Edit"))
	var fields := _details_form(side, str(it.name), str(it.get("description", "")), int(it.get("difficulty", -1)), is_map)
	var save := _button("Save changes")
	save.pressed.connect(func() -> void:
		var body: Dictionary = fields.call()
		if body.name == "":
			_set_status("It needs a name.", true)
			return
		save.disabled = true
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id), body)
		if is_instance_valid(save):
			save.disabled = false
		if not r[0]:
			_set_status(str(r[2].get("error", "could not save it")), true)
			return
		it.merge(body, true)
		await _reload_behind(it)
		_set_status("Saved."))
	side.add_child(save)
	side.add_child(_spacer(6))
	var swap := _button("Replace with the map you're on" if is_map else "Replace with what you're wearing")
	swap.tooltip_text = "Same page and share code, new %s" % ("trails. Its leaderboard starts over." if is_map else "outfit.")
	if is_map:
		_sure(swap, "Replace it? Press again", func() -> void: _update_item(it),
			"This puts the map you're on now (%s) in place of “%s”. Its leaderboard starts over." % [_here_name(), it.name])
	else:
		_sure(swap, "Replace it? Press again", func() -> void: _update_item(it))
	if it.kind != "moveset":
		side.add_child(swap)
	var del := _button("Delete")
	UiStyle.quiet(del)
	del.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_sure(del, "Delete for everyone? Press again", func() -> void: _delete_item(it),
		"“%s” goes for everyone%s. This can't be undone." % [it.name, ", with its leaderboard" if is_map else ""])
	side.add_child(del)


## After a change: the list behind this page loads again, then the page itself.
func _reload_behind(it: Dictionary) -> void:
	_item_from = null
	if _tab == "mine":
		await _show_mine()
	else:
		await _refresh()
	if visible:
		_open_item(it)


## Name, description and difficulty boxes. Returns what gives you their values.
func _details_form(into: VBoxContainer, item_name: String, about: String, diff: int, is_map := true) -> Callable:
	into.add_child(_field_label("Name"))
	var n := LineEdit.new()
	n.text = item_name
	n.max_length = 40
	n.placeholder_text = "Like “Pine Ridge jump line”" if is_map else ""
	into.add_child(n)
	if not is_map:
		return func() -> Dictionary: return {"name": n.text.strip_edges()}
	into.add_child(_field_label("Description (optional)"))
	var d := LineEdit.new()
	d.text = about
	d.max_length = 300
	d.placeholder_text = "What's it like to ride?"
	into.add_child(d)
	into.add_child(_field_label("How hard is it?"))
	var pick := OptionButton.new()
	pick.add_item("Not set")
	for i in DIFFS.size():
		pick.add_item("%s  %s" % [DIFF_MARKS[i], DIFFS[i]])
	pick.select(clampi(diff, -1, 3) + 1)
	into.add_child(pick)
	return func() -> Dictionary:
		return {"name": n.text.strip_edges(), "description": d.text.strip_edges(), "difficulty": pick.selected - 1}


## A button that asks first (UiStyle.sure); `why` goes in the status line with the question.
func _sure(b: Button, ask: String, cb: Callable, why := "") -> void:
	UiStyle.sure(b, ask, cb, func() -> void:
		if why != "":
			_set_status(why))


var _remix_next := false


## Remix: download a map as a project of your own and open the Workshop on it.
func _remix(id: int, item_name: String) -> void:
	_remix_next = true
	await _download(id, item_name)
	_remix_next = false


func _download(id: int, item_name: String) -> void:
	_set_status("Downloading “%s”…" % item_name)
	var r := await _request(HTTPClient.METHOD_GET, "/api/items/%d" % id)
	if not r[0]:
		_set_status(str(r[2].get("error", "download failed")), true)
		return
	_apply_item(r[2])


func _apply_item(it: Dictionary) -> void:
	var bytes := Marshalls.base64_to_raw(str(it.get("data", "")))
	if it.get("kind") == "moveset":
		var moves := Movesets.parse(bytes)
		if moves.is_empty():
			_set_status("That moveset could not be read.", true)
			return
		moves["name"] = str(it.get("name", "Moveset"))
		moves["by"] = str(it.get("author", ""))
		_set_status("Using “%s”. Change it in Garage > Moves." % moves["name"] if Movesets.add(moves)
			else "You have %d movesets already: delete one in Garage > Moves first." % Movesets.MAX)
		return
	if it.get("kind") == "outfit":
		var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if parsed is not Dictionary:
			_set_status("That outfit could not be read.", true)
			return
		var tex := {}
		var src: Dictionary = parsed.get("textures", {})
		for layer_name: String in src:
			tex[layer_name] = Marshalls.base64_to_raw(str(src[layer_name]))
		parsed["textures"] = tex
		GarageLook.import_outfit(parsed)
		_set_status("Wearing “%s”." % it.get("name", "outfit"))
	else:
		if not _valid_map(bytes):
			_set_status("That map could not be read.", true)
			return
		_backup_current_map()
		# it comes in as a new Workshop project on its own world: your maps stay as they are
		var tmp := "user://share_in.bin"
		var t := FileAccess.open(tmp, FileAccess.WRITE)
		t.store_buffer(bytes)
		t.close()
		var st := Terrain.style_of_file(tmp)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		if st != Terrain.saved_style():
			Terrain.switch_style(st)
		Projects.create(str(it.get("name", "Community map")), "")
		# where it came from: sharing it (changed or not) credits the original as a remix
		Projects._set_field(st, Projects.active_id(st), "origin",
			{"id": int(it.get("id", 0)), "name": str(it.get("name", "")), "author": str(it.get("author", ""))})
		if _remix_next:
			_remix_next = false
			if CoEdit.instance:
				CoEdit.instance.resume = true          # straight into the Workshop on it
				CoEdit.instance.resume_at = Vector3(Terrain.SPAWN.x, 0.0, Terrain.SPAWN.y)
				CoEdit.instance.resume_dir = Vector3.FORWARD
		var f := FileAccess.open(Terrain.SAVE_PATH, FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
		# its leaderboard: this exact version of the map
		Race.remember_map(int(it.get("id", 0)), str(it.get("name", "")), "", int(it.get("version", 1)))
		_set_status("Loading “%s”… (it's a new Workshop project: your own maps are in MAP > Projects)" % it.get("name", "map"))
		hide()
		map_loading.emit()


func _valid_map(bytes: PackedByteArray) -> bool:
	var tmp := "user://share_check.bin"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var r := FileAccess.open_compressed(tmp, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	var ok := r != null and r.get_length() > 8 and r.get_32() > 0 and r.get_32() == Terrain.N
	r = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	return ok


func _backup_current_map() -> void:
	if not FileAccess.file_exists(Terrain.SAVE_PATH):
		return
	DirAccess.make_dir_recursive_absolute(BACKUP_DIR)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(Terrain.SAVE_PATH),
		ProjectSettings.globalize_path("%s/map_%s.bin" % [BACKUP_DIR, stamp]))


func _has_backup() -> bool:
	var dir := DirAccess.open(BACKUP_DIR)
	return dir != null and not dir.get_files().is_empty()


## Puts the newest backup back (undo for a downloaded map).
func _restore_backup() -> void:
	var dir := DirAccess.open(BACKUP_DIR)
	if dir == null or dir.get_files().is_empty():
		_set_status("No map backup yet.", true)
		return
	var files := Array(dir.get_files())
	files.sort()
	DirAccess.copy_absolute(ProjectSettings.globalize_path(BACKUP_DIR + "/" + files[-1]),
		ProjectSettings.globalize_path(Terrain.SAVE_PATH))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(BACKUP_DIR + "/" + files[-1]))
	Race.forget_map()
	hide()
	map_loading.emit()


# ================================================================== share / your posts

## What you'd upload for `kind` right now: [data, thumb] (empty data = nothing to share).
func _current(kind: String) -> Array:
	var thumb := PackedByteArray()
	if kind == "map":
		if terrain:
			terrain.save_edits()
		if not FileAccess.file_exists(Terrain.SAVE_PATH):
			return [PackedByteArray(), thumb]
		return [FileAccess.get_file_as_bytes(Terrain.SAVE_PATH), await _take_picture()]
	var outfit := GarageLook.export_outfit()
	var tex := {}
	for layer_name: String in outfit.textures:
		tex[layer_name] = Marshalls.raw_to_base64(outfit.textures[layer_name])
	if outfit.textures.has("shirt"):
		var img := Image.new()
		if img.load_png_from_buffer(outfit.textures.shirt) == OK:
			img.resize(192, 96)
			thumb = img.save_png_to_buffer()
	outfit.textures = tex
	return [JSON.stringify(outfit).to_utf8_buffer(), thumb]


## The name of the map you're on: its project's.
func _here_name() -> String:
	return str(Projects.active(Terrain.saved_style()).get("name", current_map_name))


## The map you're on, as others will see it: its picture beside its name, description and difficulty.
func _show_share() -> void:
	_clear_list()
	var me := _seq
	if not Account.signed_in():
		_sign_in_here("Sign in to share your map with other riders.")
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	_list.add_child(row)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	var w := clampf(_content_w() - ACCOUNT_W - 32.0, 240.0, 720.0)
	left.custom_minimum_size.x = w
	row.add_child(left)
	var frame := ColorRect.new()
	frame.color = Color(1, 1, 1, 0.035)
	frame.custom_minimum_size.y = roundf(w * 9.0 / 16.0)
	left.add_child(frame)
	var pic := TextureRect.new()
	pic.set_anchors_preset(Control.PRESET_FULL_RECT)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(pic)
	left.add_child(_note("This is the picture others see: the view behind this menu. For a better one, ride to a good spot, pause there and come back here."))
	var form := VBoxContainer.new()
	form.custom_minimum_size.x = ACCOUNT_W
	form.add_theme_constant_override("separation", 8)
	row.add_child(form)
	form.add_child(_note("You're sharing the map you're on: %s." % _here_name()))
	var origin: Dictionary = Projects.active(Terrain.saved_style()).get("origin", {})
	if str(origin.get("author", "")) != "" and str(origin.author).to_lower() != Account.user_name.to_lower():
		form.add_child(_note("It started as “%s” by %s, so it goes up as a remix that credits them." % [origin.get("name", "a map"), origin.author]))
	# (a made-up default like "My Forest" is no help to anyone browsing: that starts empty)
	var here := _here_name()
	var fields := _details_form(form, "" if here.begins_with("My ") else here, "", -1)
	form.add_child(_spacer(6))
	var share := _button("Share this map")
	share.custom_minimum_size.y = 46
	UiStyle.primary(share)
	share.pressed.connect(func() -> void: _share(fields.call(), share))
	form.add_child(share)
	form.add_child(_note("Anyone can ride it or make a remix that credits you. You can change or delete it later under My maps."))
	_shot = await _take_picture()
	if me != _seq or not is_instance_valid(pic):
		return
	var img := Image.new()
	if not _shot.is_empty() and img.load_png_from_buffer(_shot) == OK:
		pic.texture = ImageTexture.create_from_image(img)
	_offer_update(form, me)


## Shared this very map before? Changing that post keeps its code, likes and page.
func _offer_update(form: VBoxContainer, me: int) -> void:
	var p := Projects.active(Terrain.saved_style())
	var ids := [int(p.get("shared", 0)), int((p.get("origin", {}) as Dictionary).get("id", 0))]
	if ids.max() <= 0:
		return
	var r := await _request(HTTPClient.METHOD_GET, "/api/items?kind=map&owner=%s&limit=60" % Account.user_name.uri_encode())
	if me != _seq or not r[0] or not is_instance_valid(form):
		return
	for it: Dictionary in r[2].get("items", []):
		if int(it.id) in ids:
			var b := _button("Update “%s” instead" % str(it.name).left(22))
			b.tooltip_text = "You've shared this map before. This keeps its page, code and likes; its leaderboard starts over."
			_sure(b, "Replace it? Press again", func() -> void: _update_item(it),
				"“%s” gets the map as it is now. Its leaderboard starts over." % it.name)
			form.add_child(_note("You've shared this map before."))
			form.add_child(b)
			return


func _share(body: Dictionary, button: Button) -> void:
	if body.name == "":
		_set_status("Give your map a name first, so riders can find it.", true)
		return
	button.disabled = true
	_set_status("Uploading…")
	var shot := _shot
	var data: PackedByteArray = PackedByteArray()
	if terrain:
		terrain.save_edits()
	if FileAccess.file_exists(Terrain.SAVE_PATH):
		data = FileAccess.get_file_as_bytes(Terrain.SAVE_PATH)
	if data.is_empty():
		button.disabled = false
		_set_status("There's nothing to share yet: build something in the Trail Workshop first.", true)
		return
	body.merge({"kind": "map", "data": Marshalls.raw_to_base64(data)})
	# a map that started as someone else's download is published as a remix of it (credit to them)
	var style := Terrain.saved_style()
	var origin: Dictionary = Projects.active(style).get("origin", {})
	if int(origin.get("id", 0)) > 0:
		body["remix_of"] = int(origin.id)
	if not shot.is_empty():
		body["thumb"] = Marshalls.raw_to_base64(shot)
	var r := await _request(HTTPClient.METHOD_POST, "/api/items", body)
	if is_instance_valid(button):
		button.disabled = false
	if not r[0]:
		_set_status(str(r[2].get("error", "upload failed")), true)
		return
	var code := str(r[2].get("code", ""))
	Projects._set_field(style, Projects.active_id(style), "shared", int(r[2].get("id", 0)))
	if terrain:
		# you're riding the map you just published: its leaderboard is yours to race now
		Race.remember_map(int(r[2].get("id", 0)), str(body.name), Race.signature(terrain), int(r[2].get("version", 1)))
	DisplayServer.clipboard_set(code)
	if _tab == "share":
		_shared(str(body.name), code)


func _shared(item_name: String, code: String) -> void:
	_seq += 1
	_set_status("")
	_clear_list()
	var box := _box(ACCOUNT_W)
	box.add_child(UiStyle.heading("“%s” is shared" % item_name, 28))
	(box.get_child(0) as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_note("Its share code is copied. Send it to friends: typing it in the search on Browse finds your map."))
	box.add_child(UiStyle.heading(code, 56, UiStyle.ACCENT_TEXT))
	var again := _button("Copy the code again")
	again.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(code)
		_set_status("Copied %s." % code))
	box.add_child(again)
	var see := _button("See it in My maps")
	see.pressed.connect(func() -> void:
		_show_tab("mine")
		_focus(_tab_buttons["mine"]))
	box.add_child(see)
	_focus.call_deferred(see)


func _show_mine() -> void:
	_seq += 1
	var me := _seq
	_clear_list()
	if not Account.signed_in():
		_sign_in_here("Sign in to see and change the maps you've shared.")
		return
	_list.add_child(_message("Loading…"))
	var kinds: Array = ["map"] if _section == "maps" else ["map", "outfit"]
	var found := {}
	for kind: String in kinds:
		var r := await _request(HTTPClient.METHOD_GET, "/api/items?kind=%s&owner=%s&limit=60" % [kind, Account.user_name.uri_encode()])
		if me != _seq:
			return
		if not r[0]:
			_failed(r, _show_mine)
			return
		found[kind] = r[2].get("items", [])
	_clear_list()
	var total := 0
	for kind: String in kinds:
		var items: Array = found[kind]
		total += items.size()
		if items.is_empty():
			continue
		if kinds.size() > 1:
			_list.add_child(UiStyle.section("Maps" if kind == "map" else "Outfits"))
		var g := _new_grid()
		_list.add_child(g)
		for it: Dictionary in items:
			g.add_child(_card(it))
		_fit_grid(g)
	if total == 0:
		if _section == "maps":
			_list.add_child(_message("You haven't shared a map yet.", "Build something in the Trail Workshop, or change a map you like, then share it here.",
				"Share a map", func() -> void:
					_show_tab("share")
					_focus(_tab_buttons["share"])))
		else:
			_list.add_child(_message("You haven't shared anything yet.", "Share maps under Community maps, and outfits on the Garage's Upload tab."))
	if _section == "maps" and _has_backup():
		_list.add_child(_spacer(10))
		var undo := _button("Put back the map I had before my last download")
		UiStyle.quiet(undo)
		undo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_sure(undo, "Swap the map you're on for it? Press again", _restore_backup)
		_list.add_child(undo)


func _update_item(it: Dictionary) -> void:
	_set_status("Updating “%s”…" % it.name)
	var cur: Array = await _current(str(it.kind))
	var data: PackedByteArray = cur[0]
	if data.is_empty():
		_set_status("There's nothing to share yet: build something in the Trail Workshop first.", true)
		return
	var body := {"data": Marshalls.raw_to_base64(data)}
	if not (cur[1] as PackedByteArray).is_empty():
		body["thumb"] = Marshalls.raw_to_base64(cur[1])
	var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id), body)
	if not r[0]:
		_set_status(str(r[2].get("error", "update failed")), true)
		return
	if it.kind == "map":
		var style := Terrain.saved_style()
		Projects._set_field(style, Projects.active_id(style), "shared", int(it.id))
		if terrain:
			Race.remember_map(int(it.id), str(it.name), Race.signature(terrain), int(r[2].get("version", 1)))
	_thumbs.erase(int(it.id))
	_show_tab("mine")
	_set_status("Updated “%s”. Its code is still %s." % [it.name, it.code] + (
		" Its leaderboard starts over." if it.kind == "map" else ""))


func _delete_item(it: Dictionary) -> void:
	var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/delete" % int(it.id), {})
	if not r[0]:
		_set_status(str(r[2].get("error", "delete failed")), true)
		return
	_item_from = null
	_show_tab(_tab)
	_focus(_tab_buttons[_tab])
	_set_status("Deleted “%s”." % it.name)


## What the game's camera sees, without the menus, as a small PNG. In the house that's a room, not
## the map: the Workshop's own picture of the map then, if it has one.
func _take_picture() -> PackedByteArray:
	if current_map_key == House.KEY:
		var style := Terrain.saved_style()
		var path := Projects.thumb_path(style, Projects.active_id(style))
		var kept := Image.load_from_file(path) if FileAccess.file_exists(path) else null
		if kept and not kept.is_empty():
			return _small_png(kept)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return PackedByteArray()
	var vp := SubViewport.new()
	vp.size = PICTURE * 2                # (drawn at twice the size and shrunk: smooth edges)
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var c := cam.duplicate(0) as Camera3D
	vp.add_child(c)
	add_child(vp)                       # (shares this world)
	c.global_transform = cam.global_transform
	c.make_current()
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return PackedByteArray() if img == null or img.is_empty() else _small_png(img)


static func _small_png(img: Image) -> PackedByteArray:
	var w := mini(PICTURE.x, img.get_width())
	while true:
		var small := img.duplicate() as Image
		small.convert(Image.FORMAT_RGB8)
		small.resize(w, int(float(w) * img.get_height() / img.get_width()), Image.INTERPOLATE_LANCZOS)
		var png := small.save_png_to_buffer()
		if png.size() <= PICTURE_MAX or w <= 200:
			return png
		w = int(w * 0.85)
	return PackedByteArray()


# ================================================================== riders and friends

## A rider's maps. From a friends list, Back goes there again.
func _open_profile(rider: String) -> void:
	var from := _section if _section != "maps" else ""
	if from != "":
		open("maps")
	_profile_from = from
	_profile = rider
	_show_tab("map")
	_focus(_tab_buttons["map"])


func _badge(rider: String, px := 40) -> Control:
	var badge := PanelContainer.new()
	var bs := StyleBoxFlat.new()
	bs.bg_color = Color.from_hsv(fmod(absf(float(rider.to_lower().hash())) * 0.0001, 1.0), 0.42, 0.5)
	bs.set_corner_radius_all(px / 2)
	badge.add_theme_stylebox_override("panel", bs)
	badge.custom_minimum_size = Vector2(px, px)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var letter := UiStyle.heading(rider.left(1).to_upper(), px / 2, Color.WHITE)
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(letter)
	return badge


func _profile_header(rider: String, n: int, more: bool) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	h.add_child(_badge(rider, 48))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 0)
	h.add_child(col)
	col.add_child(UiStyle.heading(rider, 24))
	col.add_child(UiStyle.label("%d%s shared %s" % [n, "+" if more else "", "map" if n == 1 and not more else "maps"], 14, UiStyle.DIM))
	if Account.signed_in() and rider.to_lower() != Account.user_name.to_lower():
		var add := _button("Add friend")
		add.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add.pressed.connect(func() -> void: _friend_action("request", rider))
		h.add_child(add)
	var all := _button("All maps")
	all.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	all.pressed.connect(func() -> void:
		_profile = ""
		_show_tab("map")
		_focus(_tab_buttons["map"]))
	h.add_child(all)
	return h


func _show_friends() -> void:
	_seq += 1
	var me := _seq
	_clear_list()
	if not Account.signed_in():
		_sign_in_here("Sign in to add friends, see when they're online and ride with them.")
		return
	_list.add_child(_message("Loading…"))
	var r := await _request(HTTPClient.METHOD_GET, "/api/friends")
	if me != _seq:
		return
	if not r[0]:
		_failed(r, _show_friends)
		return
	_clear_list()
	var box := _box(LIST_W)
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 8)
	var who := LineEdit.new()
	who.placeholder_text = "Add a friend by rider name"
	who.max_length = 20
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_row.add_child(who)
	var add := _button("Send request")
	var send := func(_t := "") -> void:
		if who.text.strip_edges() != "":
			_friend_action("request", who.text.strip_edges())
	add.pressed.connect(send)
	who.text_submitted.connect(send)
	add_row.add_child(add)
	box.add_child(add_row)
	var incoming: Array = r[2].get("incoming", [])
	if not incoming.is_empty():
		box.add_child(UiStyle.section("Friend requests (%d)" % incoming.size()))
		for n: String in incoming:
			box.add_child(_friend_row(n, "wants to be your friend", [["Accept", "accept"], ["Decline", "remove"]]))
	var friends: Array = r[2].get("friends", [])
	box.add_child(UiStyle.section("Friends (%d)" % friends.size()))
	if friends.is_empty():
		box.add_child(_note("No friends yet. Add someone by their rider name, or from their maps."))
	# riding first, then online, then the rest
	var place := func(f: Dictionary) -> int: return 0 if f.get("riding") is Dictionary else (1 if f.online else 2)
	friends.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if place.call(a) != place.call(b):
			return place.call(a) < place.call(b)
		return str(a.name).to_lower() < str(b.name).to_lower())
	for f: Dictionary in friends:
		var riding: Variant = f.get("riding")
		var actions := [["Their maps", "maps"], ["Remove", "remove"]]
		var state := "online" if f.online else "offline"
		if riding is Dictionary:
			state = "riding %s" % str(riding.get("map", "a map"))
			actions.push_front(["Join", "join"])
			_riding[str(f.name)] = riding
		box.add_child(_friend_row(str(f.name), state, actions, f.online))
	var outgoing: Array = r[2].get("outgoing", [])
	if not outgoing.is_empty():
		box.add_child(UiStyle.section("Waiting for an answer"))
		for n: String in outgoing:
			box.add_child(_friend_row(n, "hasn't answered yet", [["Cancel", "remove"]]))


## A row in a list: something on the left, a name with a line under it, then its buttons.
func _row(icon: Control, title: String, line: String, line_color := UiStyle.DIM, dot := false) -> PanelContainer:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.ROW, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	row.add_child(h)
	if icon:
		h.add_child(icon)
		var gap := Control.new()
		gap.custom_minimum_size.x = 2
		h.add_child(gap)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.add_theme_constant_override("separation", 0)
	h.add_child(col)
	var t := _one_line(title, 17, UiStyle.TEXT)
	t.add_theme_font_override("font", UiStyle.bold_font())
	col.add_child(t)
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", 6)
	if dot:
		sub.add_child(Icons.rect("dot", 9, GREEN))
	var l := _one_line(line, 14, line_color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub.add_child(l)
	col.add_child(sub)
	return row


func _friend_row(rider: String, state: String, actions: Array, online := false) -> Control:
	var row := _row(_badge(rider), rider, state, GREEN if online else UiStyle.DIM, online)
	for a: Array in actions:
		var b := _button(a[0])
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var what: String = a[1]
		var act := func() -> void:
			if what == "maps":
				_open_profile(rider)
			elif what == "join":
				_join(rider)
			else:
				_friend_action(what, rider)
		if what in ["join", "accept"]:
			UiStyle.primary(b, 17)
		if a[0] == "Remove":
			UiStyle.quiet(b)
			_sure(b, "Sure?", act, "Press Sure? to take %s off your friends." % rider)
		else:
			b.pressed.connect(act)
		row.get_child(0).add_child(b)
	return row


func _friend_action(what: String, rider: String) -> void:
	var r := await _request(HTTPClient.METHOD_POST, "/api/friends/" + what, {"name": rider})
	if not r[0]:
		_set_status(str(r[2].get("error", "error")), true)
		return
	var status := str(r[2].get("status", ""))
	var shown := str(r[2].get("name", rider))
	if _tab == "friends":
		await _show_friends()
		_focus(_tab_buttons["friends"])
	_set_status({"friends": "You and %s are friends." % shown, "requested": "Friend request sent to %s." % shown,
		"none": "Removed %s." % rider}.get(status, ""))


var _riding := {}                 # friend -> where they ride ({key, map, room, map_id})


## Ride with a friend: same map, straight into their room; a shared map you don't have is
## downloaded first (Net.pending_join carries the friend across the reload).
func _join(rider: String) -> void:
	_join_ride(_riding.get(rider, {}), rider)


## Into the room `rider` rides in (`where`: {key, map, map_id}); "" rider: just ride online here.
func _join_ride(where: Dictionary, rider: String) -> void:
	if where.is_empty():
		return
	if not Account.signed_in():
		_set_status("Sign in first to ride online.", true)
		return
	var key := str(where.get("key", ""))
	if key == House.KEY:
		hide()
		closed.emit()
		house_requested.emit(rider)
		return
	if key == current_map_key or (key != "" and key == ride_map_key):
		hide()
		closed.emit()
		join_requested.emit(rider)
		return
	var id := int(where.get("map_id", 0))
	if id <= 0:
		_set_status("%s is riding a map that isn't shared, so you can't load it. Ask them to share it." % rider, true)
		return
	Net.pending_join = rider
	await _download(id, str(where.get("map", "their map")))
	if visible:
		Net.pending_join = ""        # the download failed: stay here


# ================================================================== live rides (multiplayer)

func _show_live(quiet := false) -> void:
	if not quiet:
		_seq += 1
		_clear_list()
		_list.add_child(_message("Loading…"))
	var me := _seq
	var r := await _request(HTTPClient.METHOD_GET, "/api/live")
	if me != _seq or _tab != "live" or not visible:
		return
	if not r[0]:
		if not quiet or _live_was != "":
			_live_was = ""
			_failed(r, _show_live)
		return
	var rooms: Array = r[2].get("rooms", [])
	var friends := {}
	if Account.signed_in():
		var fr := await _request(HTTPClient.METHOD_GET, "/api/friends")
		if me != _seq or _tab != "live" or not visible:
			return
		if fr[0]:
			for f: Dictionary in fr[2].get("friends", []):
				friends[str(f.name)] = true
	# asked every few seconds: redrawn only when something changed, and the controller stays on its row
	var now := JSON.stringify([rooms, friends.keys(), Account.user_name, net.state if net else -1, net.enabled if net else true])
	if now == _live_was:
		return
	_live_was = now
	var focus := get_viewport().gui_get_focus_owner()
	var on := str(focus.get_meta("room", "")) if focus and _list.is_ancestor_of(focus) else ""
	var at := _scroll.scroll_vertical
	_clear_list()                  # only now: the old list stays up while loading
	var box := _box(LIST_W)

	box.add_child(UiStyle.section("The map you're on"))
	var here := 0
	for room: Dictionary in rooms:
		if str(room.get("key", "")) == current_map_key:
			here += (room.get("riders", []) as Array).size()
	var line := "Nobody else is here yet. Ride online and others can join you."
	var button := "Ride online here"
	if not Account.signed_in():
		line = "Sign in to ride with other riders."
		button = "Sign in"
	elif net and not net.enabled:
		line = "Riding online is off. Turn it on under Settings > Online > Multiplayer."
		button = ""
	elif net and net.state == Net.State.ONLINE:
		line = "You're riding online here."
		button = ""
	elif here > 0:
		line = "%d %s here now." % [here, "rider is" if here == 1 else "riders are"]
	var mine_row := _row(null, current_map_name if current_map_name != "" else "This map", line)
	if button != "":
		var go := _live_button(button, "here")
		UiStyle.primary(go, 17)
		go.pressed.connect(func() -> void:
			if Account.signed_in():
				_join_ride({"key": current_map_key}, "")
			else:
				open("profile"))
		mine_row.get_child(0).add_child(go)
	box.add_child(mine_row)

	var others_here := rooms.filter(func(room: Dictionary) -> bool:
		return (room.get("riders", []) as Array).any(func(n: String) -> bool: return n != Account.user_name))
	box.add_child(UiStyle.section("Riding now (%d)" % int(r[2].get("riders", 0))))
	for room: Dictionary in others_here:
		box.add_child(_room_row(room, friends))
	if others_here.is_empty():
		box.add_child(_note("Nobody else is riding online right now. When you ride, friends can join you from their list."))
	box.add_child(_spacer(4))
	box.add_child(_note("While you ride online: Enter to chat, hold Tab to see who's there."))
	_scroll.set_deferred("scroll_vertical", at)
	if on != "":
		for b: Button in box.find_children("*", "Button", true, false):
			if str(b.get_meta("room", "")) == on:
				_focus.call_deferred(b)
				return
		_focus(_tab_buttons["live"])


func _live_button(text: String, room: String) -> Button:
	var b := _button(text)
	b.custom_minimum_size.x = 190
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.set_meta("room", room)
	return b


## One room: the map (with its picture if it's shared), who's in it, and Join.
func _room_row(room: Dictionary, friends: Dictionary) -> Control:
	var riders: Array = room.get("riders", [])
	var others: Array = riders.filter(func(n: String) -> bool: return n != Account.user_name)
	others.sort_custom(func(a: String, b: String) -> bool:           # friends first
		return friends.has(a) and not friends.has(b) if friends.has(a) != friends.has(b) else a.to_lower() < b.to_lower())
	var names := PackedStringArray()
	var has_friend := false
	for n: String in others:
		names.append(n + (" (friend)" if friends.has(n) else ""))
		has_friend = has_friend or friends.has(n)
	var id := int(room.get("map_id", 0))
	var pic := _picture({"id": id, "has_thumb": id > 0})
	pic.custom_minimum_size = Vector2(96, 54)
	var row := _row(pic, str(room.get("map", "Map")), "%d of 8  ·  %s" % [riders.size(), ", ".join(names)],
		GREEN if has_friend else UiStyle.DIM, has_friend)
	var same := str(room.get("key", "")) in [current_map_key, ride_map_key, House.KEY]
	var why := ""
	var text := "Join"
	if riders.has(Account.user_name):
		text = "You're here"
		why = "You're riding here."
	elif riders.size() >= 8:
		text = "Full"
		why = "Eight riders is the most a ride can have."
	elif not same and id <= 0:
		text = "Not shared"
		why = "Its maker hasn't shared this map, so it can't be loaded."
	var b := _live_button(text, "%s/%d" % [room.get("key", ""), int(room.get("room", 0))])
	b.disabled = why != ""
	b.tooltip_text = why if why != "" else ("" if same else "Loads the map first, then you're in")
	b.pressed.connect(func() -> void: _join_ride(room, str(others[0])))
	row.get_child(0).add_child(b)
	return row


# ================================================================== account

var _create_mode := false
var _server_open := false
var _password_open := false


## Profile > Sign in / Account: a compact form (not stretched across the screen). Sign in and
## Create account are two modes of one form; the server address hides under "Server".
func _show_account() -> void:
	_clear_list()
	_set_status("")
	var card := _box(ACCOUNT_W)
	if Account.signed_in():
		_account_signed_in(card)
	else:
		_account_form(card)
	_account_server(card)


## A page that needs an account, signed out: the form right there, then on with that page.
func _sign_in_here(why: String) -> void:
	_clear_list()
	var card := _box(ACCOUNT_W)
	var l := UiStyle.label(why, 18, UiStyle.TEXT)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card.add_child(l)
	card.add_child(_spacer(4))
	_account_form(card)


func _field_label(text: String) -> Label:
	var l := UiStyle.label(text, 15, UiStyle.TEXT)
	return l


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c


func _account_form(card: VBoxContainer) -> void:
	# mode switch: Sign in | Create account
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 0)
	for m: Array in [[false, "Sign in"], [true, "Create account"]]:
		var b := Button.new()
		b.text = m[1]
		UiStyle.tab(b)
		b.button_pressed = _create_mode == m[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var want: bool = m[0]
		b.pressed.connect(func() -> void:
			_create_mode = want
			_show_tab(_tab))
		modes.add_child(b)
	card.add_child(modes)
	card.add_child(_spacer(4))
	if _create_mode:
		card.add_child(_note("Just a rider name and a password. No email."))
	card.add_child(_field_label("Rider name"))
	var name_edit := LineEdit.new()
	name_edit.max_length = 20
	name_edit.text = _typed_name
	name_edit.text_changed.connect(func(t: String) -> void: _typed_name = t)
	name_edit.custom_minimum_size.y = 38
	if _create_mode:
		name_edit.placeholder_text = "3-20 letters, numbers, _ or -"
	card.add_child(name_edit)
	card.add_child(_spacer(4))
	card.add_child(_field_label("Password"))
	var pw_row := HBoxContainer.new()
	pw_row.add_theme_constant_override("separation", 4)
	var pw := LineEdit.new()
	pw.secret = true
	pw.custom_minimum_size.y = 38
	pw.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if _create_mode:
		pw.placeholder_text = "8 or more characters"
	pw_row.add_child(pw)
	var show := _button("Show")
	show.toggle_mode = true
	show.custom_minimum_size = Vector2(72, 38)
	show.focus_mode = Control.FOCUS_NONE
	pw_row.add_child(show)
	card.add_child(pw_row)
	var confirm := LineEdit.new()
	confirm.secret = true
	confirm.custom_minimum_size.y = 38
	if _create_mode:
		card.add_child(_spacer(4))
		card.add_child(_field_label("Password again"))
		card.add_child(confirm)
	show.toggled.connect(func(on: bool) -> void:
		pw.secret = not on
		confirm.secret = not on
		show.text = "Hide" if on else "Show")
	var err := UiStyle.label("", 14, UiStyle.ACCENT_TEXT)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err.visible = false
	card.add_child(_spacer(6))
	card.add_child(err)
	var go_b := _button("Create account" if _create_mode else "Sign in")
	go_b.custom_minimum_size.y = 46
	UiStyle.primary(go_b)
	card.add_child(go_b)
	var say := func(t: String) -> void:
		err.text = t
		err.visible = t != ""
	var go := func() -> void:
		var n := name_edit.text.strip_edges()
		var check := RegEx.create_from_string("^[A-Za-z0-9_-]{3,20}$")
		if check.search(n) == null:
			say.call("Rider name: 3-20 letters, numbers, _ or -.")
			name_edit.grab_focus()
			return
		if pw.text.length() < (8 if _create_mode else 1):
			say.call("Password: 8 or more characters." if _create_mode else "Type your password.")
			pw.grab_focus()
			return
		if _create_mode and confirm.text != pw.text:
			say.call("The two passwords don't match.")
			confirm.grab_focus()
			return
		say.call("")
		go_b.disabled = true
		go_b.text = "Creating your account…" if _create_mode else "Signing in…"
		var e: String = await Account.sign_in(self, n, pw.text, _create_mode)
		if not is_instance_valid(go_b):
			return
		if e != "":
			go_b.disabled = false
			go_b.text = "Create account" if _create_mode else "Sign in"
			say.call(e)
			return
		var created := _create_mode
		_create_mode = false
		if AccountSync.instance:
			AccountSync.instance.sync()      # this account's outfit, level and XP
		_typed_name = ""
		_set_tabs()
		_show_tab(_tab)
		_focus(_tab_buttons[_tab])
		_set_status(("Welcome, %s!" if created else "Signed in as %s.") % Account.user_name)
	go_b.pressed.connect(go)
	name_edit.text_submitted.connect(func(_t: String) -> void: pw.grab_focus())
	pw.text_submitted.connect(func(_t: String) -> void:
		if _create_mode:
			confirm.grab_focus()
		else:
			go.call())
	confirm.text_submitted.connect(func(_t: String) -> void: go.call())
	name_edit.grab_focus.call_deferred()


func _account_signed_in(card: VBoxContainer) -> void:
	var who := HBoxContainer.new()
	who.add_theme_constant_override("separation", 12)
	who.add_child(_badge(Account.user_name, 48))
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", -2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_child(UiStyle.label(Account.user_name, 22, Color.WHITE))
	var lv := UiStyle.label("Rider level %d" % Progress.level(), 13, UiStyle.DIM)
	names.add_child(lv)
	who.add_child(names)
	var out := _button("Sign out")
	out.custom_minimum_size = Vector2(120, 38)
	out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	out.pressed.connect(func() -> void:
		out.disabled = true
		if AccountSync.instance:
			await AccountSync.instance.sync()     # the last of your XP goes along
		await Account.sign_out(self)
		_set_tabs()
		_show_tab("account")
		_set_status("Signed out."))
	who.add_child(out)
	card.add_child(who)
	if AccountSync.instance:
		var saved := UiStyle.label("", 14, UiStyle.DIM)
		saved.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.add_child(saved)
		var show_saved := func() -> void:
			saved.text = AccountSync.instance.status if AccountSync.instance else ""
			lv.text = "Rider level %d" % Progress.level()
		show_saved.call()
		AccountSync.instance.status_changed.connect(show_saved)
		saved.tree_exiting.connect(func() -> void:
			if AccountSync.instance and AccountSync.instance.status_changed.is_connected(show_saved):
				AccountSync.instance.status_changed.disconnect(show_saved))
	card.add_child(_spacer(8))
	if not _password_open:
		var open_it := _button("Change password…")
		open_it.pressed.connect(func() -> void:
			_password_open = true
			_show_account())
		card.add_child(open_it)
		return
	_password_open = false           # (folded again the next time you come here)
	card.add_child(UiStyle.section("Change password"))
	card.add_child(_field_label("Current password"))
	var old := LineEdit.new()
	old.secret = true
	old.custom_minimum_size.y = 38
	card.add_child(old)
	card.add_child(_field_label("New password"))
	var new := LineEdit.new()
	new.secret = true
	new.placeholder_text = "8 or more characters"
	new.custom_minimum_size.y = 38
	card.add_child(new)
	var msg := UiStyle.label("", 14, UiStyle.ACCENT_TEXT)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.visible = false
	card.add_child(msg)
	var change := _button("Change password")
	change.pressed.connect(func() -> void:
		if new.text.length() < 8:
			msg.text = "New password: 8 or more characters."
			msg.visible = true
			return
		change.disabled = true
		var r := await _request(HTTPClient.METHOD_POST, "/api/me/password", {"old": old.text, "new": new.text})
		if not is_instance_valid(change):
			return
		change.disabled = false
		old.text = ""
		new.text = ""
		msg.text = "Password changed. Your other devices are signed out." if r[0] else str(r[2].get("error", "error"))
		msg.add_theme_color_override("font_color", UiStyle.MOSS if r[0] else UiStyle.ACCENT_TEXT)
		msg.visible = true)
	card.add_child(change)
	old.grab_focus.call_deferred()


## The server address: tucked away (players never need it), one click to show.
func _account_server(card: VBoxContainer) -> void:
	card.add_child(_spacer(18))
	var host := Account.server.replace("https://", "").replace("http://", "").trim_suffix("/")
	var toggle := _button(("Server: %s   (hide)" if _server_open else "Server: %s   (change)") % host)
	UiStyle.quiet(toggle, 13)
	toggle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	toggle.pressed.connect(func() -> void:
		_server_open = not _server_open
		_show_account())
	card.add_child(toggle)
	if _server_open:
		var server := LineEdit.new()
		server.placeholder_text = "https://your-server.example.com"
		server.text = Account.server
		server.custom_minimum_size.y = 34
		server.text_changed.connect(func(t: String) -> void: Account.set_server(t))
		card.add_child(server)
		card.add_child(_note("Only change this if you run your own server."))


# ================================================================== UI

func _set_status(t: String, bad := false) -> void:
	_status.text = t
	_status.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT if bad else UiStyle.TEXT)


func _note(text: String) -> Label:
	var l := UiStyle.label(text, 15, UiStyle.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


## A column in the list no wider than `w` (and never wider than the window).
func _box(w: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = minf(w, _content_w())
	v.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_theme_constant_override("separation", 6)
	_list.add_child(v)
	return v


## A page with nothing on it: what's going on, and what to do about it.
func _message(title: String, line := "", button := "", cb := Callable()) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.add_child(_spacer(12))
	v.add_child(UiStyle.label(title, 20, UiStyle.TEXT if button != "" or line != "" else UiStyle.DIM))
	if line != "":
		v.add_child(_note(line))
	if button != "":
		var b := _button(button)
		b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		b.pressed.connect(cb)
		v.add_child(b)
	return v


func _failed(r: Array, again: Callable) -> void:
	var e := str(r[2].get("error", "error"))
	_clear_list()
	_list.add_child(_message("Can't reach the community server." if int(r[1]) == 0 else e.left(1).to_upper() + e.substr(1),
		"Check your internet connection, then try again." if int(r[1]) == 0 else "", "Try again", again))


func _build() -> void:
	# full screen in the main menu's style: dark over the world, title top left, tabs under it
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.035, 0.028, 0.022, 0.95)
	_root.theme = UiStyle.theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(MARGIN_X))
	margin.add_theme_constant_override("margin_right", int(MARGIN_X))
	margin.add_theme_constant_override("margin_top", 28)
	margin.add_theme_constant_override("margin_bottom", 16)
	_root.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	margin.add_child(col)

	var head := HBoxContainer.new()
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -2)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	_title = UiStyle.heading("", 48)
	titles.add_child(_title)
	_subtitle = _one_line("", 16, UiStyle.DIM)
	titles.add_child(_subtitle)
	var back := _button("Back")
	Icons.on_button(back, "chevron_left", 14)
	back.custom_minimum_size = Vector2(120, 42)
	back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(_back)
	head.add_child(back)
	col.add_child(head)

	var bar := VBoxContainer.new()
	bar.add_theme_constant_override("separation", 0)
	col.add_child(bar)
	_tabs_row = HBoxContainer.new()
	_tabs_row.add_theme_constant_override("separation", 4)
	bar.add_child(_tabs_row)
	for e: Array in [["map", "Browse"], ["live", "Live rides"], ["friends", "Friends"], ["mine", "My maps"],
			["share", "Share a map"], ["account", "Account"]]:
		var b := Button.new()
		b.text = e[1]
		UiStyle.tab(b)
		var t: String = e[0]
		b.pressed.connect(func() -> void:
			_profile = ""
			_show_tab(t))
		_tab_buttons[t] = b
		_tabs_row.add_child(b)
	_pad_hint = UiStyle.label(Pad.glyphs("LB RB") + " to switch", 13, UiStyle.DIM)
	_tabs_row.add_child(_pad_hint)
	var rule := ColorRect.new()
	rule.color = Color(0.94, 0.89, 0.80, 0.12)
	rule.custom_minimum_size.y = 1
	bar.add_child(rule)

	_filter_row = HBoxContainer.new()
	_filter_row.add_theme_constant_override("separation", 20)
	_search = LineEdit.new()
	_search.placeholder_text = "Search by map, rider or share code"
	_search.clear_button_enabled = true
	_search.custom_minimum_size = Vector2(0, 38)
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t: String) -> void: _type_t = TYPE_WAIT)
	_search.text_submitted.connect(func(_t: String) -> void: _refresh())
	_filter_row.add_child(_search)
	_sort_row = HBoxContainer.new()
	var group := ButtonGroup.new()
	for s: Array in SORTS:
		var b := Button.new()
		b.text = s[1]
		UiStyle.tab(b, 16)
		b.button_group = group
		b.button_pressed = s[0] == _sort
		var key: String = s[0]
		b.pressed.connect(func() -> void:
			_sort = key
			_refresh())
		_sort_row.add_child(b)
	_filter_row.add_child(_sort_row)
	col.add_child(_filter_row)

	_scroll = _new_scroll(col)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.add_theme_constant_override("separation", GAP)
	_scroll.add_child(inner)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 12)
	inner.add_child(_list)
	_more = _button("Show more maps")
	_more.hide()
	_more.pressed.connect(func() -> void: _refresh(true))
	inner.add_child(_more)

	_item_scroll = _new_scroll(col)
	_item_scroll.hide()
	_item_box = HBoxContainer.new()
	_item_box.add_theme_constant_override("separation", 32)
	_item_scroll.add_child(_item_box)

	_status = _one_line("", 16, UiStyle.TEXT)
	col.add_child(_status)
	_root.resized.connect(_fit_item)


func _new_scroll(into: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	into.add_child(s)
	return s


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 38
	b.add_theme_font_size_override("font_size", 17)
	return b
