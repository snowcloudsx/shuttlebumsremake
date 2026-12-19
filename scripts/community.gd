class_name Community
extends CanvasLayer
## Community panel, in two sections, backed by server/share_server.py:
##   "maps" (COMMUNITY MAPS on the home screen / pause menu): Browse (search, share yours,
##     fetch by code) and My maps (update with your current map, rename, delete).
##   "profile" (the profile button, top right of the home screen): Friends (requests, online
##     status, their maps), My posts (maps and outfits) and Account (sign in, password, server).
##   "multiplayer" (MULTIPLAYER on the home screen): Live rides (who rides online now, by map,
##     with Join) and Friends.
## Community outfits live in the Garage (garage.gd, Outfits and Upload tabs).
## Sharing, posting race times and friends need an account (see Account); browsing doesn't.
##
## Maps: the Trail Workshop save (Terrain.SAVE_PATH) is uploaded as-is. Downloading one
## backs up the current map to user://maps/ first, then loads the new map by reloading
## the scene. Outfits: GarageLook.export_outfit() as JSON, with PNG layers base64-encoded.
## Every upload gets a 6-letter share code; friends can type it in to fetch that item.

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

var terrain: Terrain

var _section := "maps"        # maps | profile | multiplayer
var _tab := "map"             # map | mine | friends | account | live
var _live_t := 0.0
var _sort := "new"
var _offset := 0
var _profile := ""            # browsing this rider's maps (from a name or the friends list)
var _root: Control
var _subtitle: Label
var _grid: GridContainer      # browse: the map cards
var _list: VBoxContainer
var _status: Label
var _search: LineEdit
var _code_edit: LineEdit
var _name_edit: LineEdit
var _desc_edit: LineEdit                # map description (optional)
var _diff_pick: OptionButton            # map difficulty (none, green .. double black)
var _tab_buttons := {}
var _sort_option: OptionButton
var _share_row: HBoxContainer
var _filter_row: HBoxContainer
var _more: Button
var _thumbs := {}             # id -> ImageTexture
var _confirm_delete := 0      # item id waiting for a second Delete press
var _beat := 0.0
var _title: Label


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	Account.ensure_loaded()
	_build()
	hide()


func _process(delta: float) -> void:
	if visible and _tab == "live":
		_live_t -= delta
		if _live_t <= 0.0:
			_live_t = 5.0
			_show_live(true)
	if not Account.signed_in():
		return
	_beat -= delta
	if _beat <= 0.0:
		_beat = HEARTBEAT
		Account.request(self, HTTPClient.METHOD_GET, "/api/me")    # presence, for friends


func open(section := "maps") -> void:
	_section = section
	show()
	_profile = ""
	var maps := section == "maps"
	var mp := section == "multiplayer"
	(_tab_buttons["map"] as Button).visible = maps
	(_tab_buttons["live"] as Button).visible = mp
	(_tab_buttons["friends"] as Button).visible = not maps
	(_tab_buttons["account"] as Button).visible = section == "profile" or (mp and not Account.signed_in())
	(_tab_buttons["mine"] as Button).visible = not mp
	(_tab_buttons["mine"] as Button).text = "My maps" if maps else "My posts"
	_update_account_tab()
	_set_tabs_for_account()
	var first := "map" if maps else ("live" if mp else ("friends" if Account.signed_in() else "account"))
	_show_tab(first)
	(_tab_buttons[first] as Button).grab_focus()
	_check_admin()


## Moderators get Delete on everything: ask the server, and redraw the cards if it changed.
func _check_admin() -> void:
	var was := Account.is_admin
	await Account.refresh_me(self)
	_update_account_tab()
	if Account.is_admin != was and visible and _tab == "map":
		_refresh()


func close() -> void:
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu")):
		close()
		get_viewport().set_input_as_handled()
	elif visible and event is InputEventJoypadButton and event.pressed:
		# controller: LB / RB step through the tabs shown for this section
		var d := 0
		match (event as InputEventJoypadButton).button_index:
			JOY_BUTTON_LEFT_SHOULDER: d = -1
			JOY_BUTTON_RIGHT_SHOULDER: d = 1
		if d == 0:
			return
		var shown: Array[String] = []
		for t: String in _tab_buttons:
			if (_tab_buttons[t] as Button).visible:
				shown.append(t)
		var i := shown.find(_tab)
		if shown.size() > 1:
			var next := shown[posmod(i + d, shown.size())]
			_show_tab(next)
			(_tab_buttons[next] as Button).grab_focus()
		get_viewport().set_input_as_handled()


func _request(method: int, path: String, body: Variant = null, raw := false) -> Array:
	return await Account.request(self, method, path, body, raw)


# ================================================================== tabs

func _show_tab(tab: String) -> void:
	_tab = tab
	_confirm_delete = 0
	for t: String in _tab_buttons:
		(_tab_buttons[t] as Button).button_pressed = t == tab
	var browsing := tab == "map"
	_share_row.visible = browsing
	_filter_row.visible = browsing
	_name_edit.placeholder_text = "Name for your map"
	_set_status("")
	match tab:
		"map":
			_refresh()
		"mine":
			_show_mine()
		"friends":
			_show_friends()
		"account":
			_show_account()
		"live":
			_live_t = 5.0
			_show_live()


func _clear_list() -> void:
	_more.hide()
	for c in _list.get_children():
		c.queue_free()


func _update_account_tab() -> void:
	(_tab_buttons["account"] as Button).text = "Account" if Account.signed_in() else "Sign in"
	_title.text = "COMMUNITY MAPS" if _section == "maps" else ("MULTIPLAYER" if _section == "multiplayer" else (
		Account.user_name.to_upper() if Account.signed_in() else "PROFILE"))
	_subtitle.text = {"maps": "Trails built by other riders. Ride one, or share yours.",
		"multiplayer": "See who's riding online and ride with them.",
		"profile": "Your friends, your posts and your account."}.get(_section, "")
	if Account.is_admin:
		_subtitle.text += "   (moderator)"


# ================================================================== browse

func _refresh(append := false) -> void:
	if not append:
		_offset = 0
		_clear_list()
	var kind := "map"
	_set_status("Loading…")
	var q := "/api/items?kind=%s&sort=%s&offset=%d&limit=20" % [kind, _sort, _offset]
	if _profile != "":
		q += "&owner=" + _profile.uri_encode()
	elif _search.text.strip_edges() != "":
		q += "&q=" + _search.text.strip_edges().uri_encode()
	var r := await _request(HTTPClient.METHOD_GET, q)
	if not r[0]:
		_set_status(str(r[2].get("error", "error")))
		return
	if _profile != "" and not append:
		_list.add_child(_profile_header(_profile))
	if not append or _grid == null or not is_instance_valid(_grid):
		_grid = GridContainer.new()
		_grid.columns = _card_columns()
		_grid.add_theme_constant_override("h_separation", 14)
		_grid.add_theme_constant_override("v_separation", 14)
		_list.add_child(_grid)
	var items: Array = r[2].get("items", [])
	for it: Dictionary in items:
		_grid.add_child(_item_card(it))
	_offset += items.size()
	_more.visible = bool(r[2].get("more", false))
	if items.is_empty() and not append:
		_set_status("%s hasn't shared any yet." % _profile if _profile != "" else "Nothing shared yet. Be the first!")
	else:
		_set_status("")


func _card_columns() -> int:
	var w := get_viewport().get_visible_rect().size.x
	return 4 if w >= 2200.0 else (3 if w >= 1150.0 else 2)


func _card_width() -> float:
	var w := get_viewport().get_visible_rect().size.x - MARGIN_X * 2.0 - 24.0
	var n := _card_columns()
	return floorf((w - 14.0 * (n - 1)) / n)


## A map in the browse grid: big picture, name, maker and counts, then Ride, like and report
## (and Delete for moderators).
func _item_card(it: Dictionary) -> Control:
	var card := PanelContainer.new()
	var sb := UiStyle.box(UiStyle.ROW, false)
	sb.content_margin_left = 0
	sb.content_margin_right = 0
	sb.content_margin_top = 0
	sb.content_margin_bottom = 10
	card.add_theme_stylebox_override("panel", sb)
	var w := _card_width()
	card.custom_minimum_size.x = w
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(w, roundf(w * 9.0 / 16.0))
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	thumb.clip_contents = true
	col.add_child(thumb)
	if it.get("has_thumb", false):
		_load_thumb(int(it.id), thumb)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 2)
	var pad := MarginContainer.new()
	for side: String in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	pad.add_child(body)
	col.add_child(pad)
	var title := UiStyle.label(str(it.name), 22, UiStyle.TEXT)
	title.add_theme_font_override("font", UiStyle.bold_font())
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(title)
	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", 10)
	body.add_child(meta)
	if it.get("owned", false):
		var by := LinkButton.new()
		by.text = "by " + str(it.author)
		by.add_theme_font_size_override("font_size", 15)
		by.add_theme_color_override("font_color", UiStyle.ORANGE)
		by.tooltip_text = "See everything %s shared" % it.author
		by.pressed.connect(func() -> void: _open_profile(str(it.author)))
		meta.add_child(by)
	else:
		meta.add_child(UiStyle.label("by %s" % it.author, 15, UiStyle.DIM))
	meta.add_child(Icons.stats([["heart", str(int(it.likes))], ["download", str(int(it.downloads))],
		["", "code %s" % it.code]], 14, UiStyle.DIM))
	var diff := int(it.get("difficulty", -1))
	if diff >= 0 or str(it.get("description", "")) != "":
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 8)
		if diff >= 0:
			var chip := UiStyle.label(["● GREEN", "■ BLUE", "◆ BLACK", "◆◆ DOUBLE BLACK"][clampi(diff, 0, 3)], 13,
				TrailRecords.DIFF_COLORS[diff] if diff < 2 else Color(0.85, 0.85, 0.85))
			chip.add_theme_font_override("font", UiStyle.bold_font())
			line.add_child(chip)
		var desc := UiStyle.label(str(it.get("description", "")), 14, UiStyle.TEXT)
		desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		desc.clip_text = true
		desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		desc.tooltip_text = desc.text
		line.add_child(desc)
		body.add_child(line)
	if it.get("remix_of") != null and str(it.get("remix_name", "")) != "":
		body.add_child(UiStyle.label("Remix of “%s” by %s" % [it.remix_name, it.get("remix_author", "?")], 13, UiStyle.DIM))
	var acts := HBoxContainer.new()
	acts.add_theme_constant_override("separation", 6)
	body.add_child(acts)
	var ride := _button("Ride" if it.kind == "map" else "Wear")
	ride.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ride.pressed.connect(func() -> void: _download(int(it.id), str(it.name)))
	acts.add_child(ride)
	if it.kind == "map":
		var remix := _button("Remix")
		remix.tooltip_text = "Make it your own: it opens in the Workshop as a new project. Sharing it credits %s." % it.author
		remix.pressed.connect(func() -> void: _remix(int(it.id), str(it.name)))
		acts.add_child(remix)
	var like := _button("")
	Icons.on_button(like, "heart", 16)
	like.tooltip_text = "Like"
	like.custom_minimum_size.x = 44
	like.pressed.connect(func() -> void:
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
		_set_status("Liked “%s”" % it.name if r[0] else str(r[2].get("error", ""))))
	acts.add_child(like)
	var report := _button("Report")
	report.pressed.connect(func() -> void:
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/report" % int(it.id), {})
		_set_status("Reported. Thanks!" if r[0] else str(r[2].get("error", ""))))
	acts.add_child(report)
	if Account.is_admin:
		var del := _button("Delete")
		del.tooltip_text = "Moderator: delete this for everyone"
		del.add_theme_color_override("font_color", UiStyle.ORANGE)
		del.pressed.connect(func() -> void: _delete_item(it, del))
		acts.add_child(del)
	return card


func _item_row(it: Dictionary, mine := false) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.ROW, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	row.add_child(h)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(96, 54)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	h.add_child(thumb)
	if it.get("has_thumb", false):
		_load_thumb(int(it.id), thumb)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 0)
	h.add_child(col)
	col.add_child(UiStyle.label(str(it.name), 16, Color.WHITE))
	var meta := HBoxContainer.new()
	meta.add_theme_constant_override("separation", 4)
	col.add_child(meta)
	if it.get("owned", false) and not mine:
		var by := LinkButton.new()
		by.text = "by " + str(it.author)
		by.add_theme_font_size_override("font_size", 12)
		by.add_theme_color_override("font_color", UiStyle.ORANGE)
		by.tooltip_text = "See everything %s shared" % it.author
		by.pressed.connect(func() -> void: _open_profile(str(it.author)))
		meta.add_child(by)
	elif not mine:
		meta.add_child(UiStyle.label("by %s" % it.author, 12, UiStyle.DIM))
	var pairs: Array = []
	if mine:
		pairs.append(["", "Map" if it.kind == "map" else "Outfit"])
	pairs.append(["heart", str(int(it.likes))])
	pairs.append(["download", str(int(it.downloads))])
	pairs.append(["", "code %s" % it.code])
	if mine and int(it.get("version", 1)) > 1:
		pairs.append(["", "v%d" % int(it.version)])
	if not mine:
		var gap := Control.new()
		gap.custom_minimum_size.x = 6
		meta.add_child(gap)
	meta.add_child(Icons.stats(pairs, 12, UiStyle.DIM))
	var get_b := _button("Ride" if it.kind == "map" else "Wear")
	get_b.pressed.connect(func() -> void: _download(int(it.id), str(it.name)))
	h.add_child(get_b)
	if mine:
		var upd := _button("Update")
		upd.tooltip_text = "Replace it with your current %s (same code; a map's leaderboard restarts)" % (
			"map" if it.kind == "map" else "outfit")
		upd.pressed.connect(func() -> void: _update_item(it))
		h.add_child(upd)
		var ren := _button("Rename")
		ren.tooltip_text = "Rename it to the text in the New name box"
		ren.pressed.connect(func() -> void: _rename_item(it))
		h.add_child(ren)
		var del := _button("Delete")
		del.pressed.connect(func() -> void: _delete_item(it, del))
		h.add_child(del)
		return row
	var like := _button("")
	Icons.on_button(like, "heart", 16)
	like.tooltip_text = "Like"
	like.pressed.connect(func() -> void:
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
		_set_status("Liked “%s”" % it.name if r[0] else str(r[2].get("error", ""))))
	h.add_child(like)
	var report := _button("Report")
	report.pressed.connect(func() -> void:
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/report" % int(it.id), {})
		_set_status("Reported. Thanks!" if r[0] else str(r[2].get("error", ""))))
	h.add_child(report)
	return row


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
		_set_status(str(r[2].get("error", "download failed")))
		return
	_apply_item(r[2])


func _fetch_code() -> void:
	var code := _code_edit.text.strip_edges().to_upper()
	if code.length() != 6:
		_set_status("Share codes have 6 letters.")
		return
	_set_status("Looking up %s…" % code)
	var r := await _request(HTTPClient.METHOD_GET, "/api/code/" + code)
	if not r[0]:
		_set_status("No item with code %s." % code)
		return
	_apply_item(r[2])


func _apply_item(it: Dictionary) -> void:
	var bytes := Marshalls.base64_to_raw(str(it.get("data", "")))
	if it.get("kind") == "moveset":
		var moves := Movesets.parse(bytes)
		if moves.is_empty():
			_set_status("That moveset could not be read.")
			return
		moves["name"] = str(it.get("name", "Moveset"))
		moves["by"] = str(it.get("author", ""))
		_set_status("Using “%s”. Change it in Garage > Moves." % moves["name"] if Movesets.add(moves)
			else "You have %d movesets already: delete one in Garage > Moves first." % Movesets.MAX)
		return
	if it.get("kind") == "outfit":
		var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
		if parsed is not Dictionary:
			_set_status("That outfit could not be read.")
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
			_set_status("That map could not be read.")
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


## Puts the newest backup back (undo for a downloaded map).
func _restore_backup() -> void:
	var dir := DirAccess.open(BACKUP_DIR)
	if dir == null or dir.get_files().is_empty():
		_set_status("No map backup yet.")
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
		return [FileAccess.get_file_as_bytes(Terrain.SAVE_PATH), await _screenshot()]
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


func _share() -> void:
	if not Account.signed_in():
		_set_status("Sign in to share maps: use the profile button (top right of the home screen), or Sign in below.")
		_clear_list()
		_list.add_child(_note("Signing in takes a rider name and a password."))
		var go := _button("Sign in / create account")
		go.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		go.pressed.connect(func() -> void: open("profile"))
		_list.add_child(go)
		return
	var kind := "map"
	var item_name := _name_edit.text.strip_edges()
	var cur: Array = await _current(kind)
	var data: PackedByteArray = cur[0]
	if data.is_empty():
		_set_status("Build something in the Trail Workshop first.")
		return
	if item_name == "":
		item_name = "My trails" if kind == "map" else str(GarageLook.export_outfit().name)
	_set_status("Uploading…")
	var body := {"kind": kind, "name": item_name, "data": Marshalls.raw_to_base64(data),
		"description": _desc_edit.text.strip_edges(), "difficulty": _diff_pick.selected - 1}
	# a map that started as someone else's download is published as a remix of it (credit to them)
	var origin: Dictionary = Projects.active(Terrain.saved_style()).get("origin", {})
	if int(origin.get("id", 0)) > 0:
		body["remix_of"] = int(origin.id)
	if not (cur[1] as PackedByteArray).is_empty():
		body["thumb"] = Marshalls.raw_to_base64(cur[1])
	var r := await _request(HTTPClient.METHOD_POST, "/api/items", body)
	if not r[0]:
		_set_status(str(r[2].get("error", "upload failed")))
		return
	var code := str(r[2].get("code", ""))
	if kind == "map" and terrain:
		# you're riding the map you just published: its leaderboard is yours to race now
		Race.remember_map(int(r[2].get("id", 0)), item_name, Race.signature(terrain), int(r[2].get("version", 1)))
	DisplayServer.clipboard_set(code)
	_name_edit.text = ""
	_desc_edit.text = ""
	await _refresh()
	_set_status("Shared! Code %s (copied). Change or delete it any time under My maps." % code)


func _show_mine() -> void:
	_clear_list()
	if not Account.signed_in():
		_list.add_child(_note("Sign in to see and manage what you've shared."))
		return
	_set_status("Loading…")
	var found := 0
	for kind: String in (["map"] if _section == "maps" else ["map", "outfit"]):
		var r := await _request(HTTPClient.METHOD_GET, "/api/items?kind=%s&owner=%s&limit=60" % [kind, Account.user_name.uri_encode()])
		if _tab != "mine":
			return
		if not r[0]:
			_set_status(str(r[2].get("error", "error")))
			return
		var items: Array = r[2].get("items", [])
		if not items.is_empty():
			_list.add_child(UiStyle.section("Your maps" if kind == "map" else "Your outfits"))
		for it: Dictionary in items:
			_list.add_child(_item_row(it, true))
		found += items.size()
	_set_status("" if found > 0 else "You haven't shared anything yet. Maps: Share mine on Community Maps. Outfits: the Garage's Upload tab.")
	if found > 0:
		_list.add_child(_note("Update replaces it with your current map or outfit (same share code). Rename: type the new name below, then press Rename."))
		_list.add_child(_rename_box())


func _update_item(it: Dictionary) -> void:
	var cur: Array = await _current(str(it.kind))
	var data: PackedByteArray = cur[0]
	if data.is_empty():
		_set_status("Build something in the Trail Workshop first.")
		return
	_set_status("Updating “%s”…" % it.name)
	var body := {"data": Marshalls.raw_to_base64(data)}
	if not (cur[1] as PackedByteArray).is_empty():
		body["thumb"] = Marshalls.raw_to_base64(cur[1])
	var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id), body)
	if not r[0]:
		_set_status(str(r[2].get("error", "update failed")))
		return
	if it.kind == "map" and terrain:
		Race.remember_map(int(it.id), str(it.name), Race.signature(terrain), int(r[2].get("version", 1)))
	_thumbs.erase(int(it.id))
	await _show_mine()
	_set_status("Updated “%s” (code %s)." % [it.name, it.code] + (
		" Its leaderboard starts fresh for the new version." if it.kind == "map" else ""))


var _rename_edit: LineEdit


func _rename_box() -> LineEdit:
	_rename_edit = LineEdit.new()
	_rename_edit.placeholder_text = "New name"
	_rename_edit.max_length = 40
	return _rename_edit


func _rename_item(it: Dictionary) -> void:
	var n := _rename_edit.text.strip_edges() if is_instance_valid(_rename_edit) else ""
	if n == "":
		n = _name_edit.text.strip_edges()
	if n == "":
		_set_status("Type the new name in the box under the list first.")
		return
	var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/update" % int(it.id), {"name": n})
	if not r[0]:
		_set_status(str(r[2].get("error", "rename failed")))
		return
	_name_edit.text = ""
	await _show_mine()
	_set_status("Renamed to “%s”." % n)


func _delete_item(it: Dictionary, button: Button) -> void:
	if _confirm_delete != int(it.id):
		_confirm_delete = int(it.id)
		button.text = "Sure?"
		_set_status("Press Sure? to delete “%s” by %s for everyone (its leaderboard goes too)." % [it.name, it.author])
		return
	_confirm_delete = 0
	var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/delete" % int(it.id), {})
	if not r[0]:
		_set_status(str(r[2].get("error", "delete failed")))
		return
	if _tab == "mine":
		await _show_mine()
	else:
		await _refresh()
	_set_status("Deleted “%s”." % it.name)


## A screenshot of the game without this panel or the pause menu, as a small PNG.
func _screenshot() -> PackedByteArray:
	var hidden: Array[CanvasLayer] = []
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		var cl := n as CanvasLayer
		if cl.visible:
			cl.visible = false
			hidden.append(cl)
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	for cl in hidden:
		cl.visible = true
	img.resize(320, int(320.0 * img.get_height() / img.get_width()), Image.INTERPOLATE_BILINEAR)
	return img.save_png_to_buffer()


# ================================================================== riders and friends

func _open_profile(rider: String) -> void:
	if _section != "maps":
		open("maps")
	_tab = "map"
	for t: String in _tab_buttons:
		(_tab_buttons[t] as Button).button_pressed = t == "map"
	_share_row.hide()
	_filter_row.hide()
	_profile = rider
	await _refresh()


func _profile_header(rider: String) -> Control:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var t := UiStyle.label(rider.to_upper() + "'S MAPS", 18, Color.WHITE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	if Account.signed_in() and rider.to_lower() != Account.user_name.to_lower():
		var add := _button("Add friend")
		add.pressed.connect(func() -> void: _friend_action("request", rider))
		h.add_child(add)
	var back := _button("All maps")
	back.pressed.connect(func() -> void:
		_profile = ""
		_show_tab("map"))
	h.add_child(back)
	return h


func _show_friends() -> void:
	_clear_list()
	if not Account.signed_in():
		_list.add_child(_note("Sign in to add friends. They'll see when you're online and can find your maps here."))
		return
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 8)
	var who := LineEdit.new()
	who.placeholder_text = "Rider name"
	who.max_length = 20
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_row.add_child(who)
	var add := _button("Add friend")
	var send := func(_t := "") -> void:
		if who.text.strip_edges() != "":
			_friend_action("request", who.text.strip_edges())
	add.pressed.connect(send)
	who.text_submitted.connect(send)
	add_row.add_child(add)
	_list.add_child(add_row)
	_set_status("Loading…")
	var r := await _request(HTTPClient.METHOD_GET, "/api/friends")
	if _tab != "friends":
		return
	if not r[0]:
		_set_status(str(r[2].get("error", "error")))
		return
	_set_status("")
	var incoming: Array = r[2].get("incoming", [])
	if not incoming.is_empty():
		_list.add_child(UiStyle.section("Friend requests"))
		for n: String in incoming:
			_list.add_child(_friend_row(n, "wants to be friends", [["Accept", "accept"], ["Decline", "remove"]]))
	var friends: Array = r[2].get("friends", [])
	_list.add_child(UiStyle.section("Friends (%d)" % friends.size()))
	if friends.is_empty():
		_list.add_child(_note("No friends yet: add someone by their rider name, or from the “by …” link on a map."))
	friends.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.online and not b.online)
	for f: Dictionary in friends:
		var riding: Variant = f.get("riding")
		var actions := [["Maps", "maps"], ["Remove", "remove"]]
		var state := "online" if f.online else "offline"
		if riding is Dictionary:
			state = "riding %s" % str(riding.get("map", "a map"))
			actions.push_front(["Join", "join"])
			_riding[str(f.name)] = riding
		_list.add_child(_friend_row(str(f.name), state, actions, f.online))
	var outgoing: Array = r[2].get("outgoing", [])
	if not outgoing.is_empty():
		_list.add_child(UiStyle.section("Waiting for them"))
		for n: String in outgoing:
			_list.add_child(_friend_row(n, "request sent", [["Cancel", "remove"]]))


func _friend_row(rider: String, state: String, actions: Array, online := false) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.ROW, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	row.add_child(h)
	var n := UiStyle.label(rider, 16, Color.WHITE)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(n)
	if online:
		h.add_child(Icons.rect("dot", 10, Color("#5fd38d")))
	h.add_child(UiStyle.label(state, 13, Color("#5fd38d") if online else UiStyle.DIM))
	for a: Array in actions:
		var b := _button(a[0])
		var what: String = a[1]
		b.pressed.connect(func() -> void:
			if what == "maps":
				_open_profile(rider)
			elif what == "join":
				_join(rider)
			else:
				_friend_action(what, rider))
		h.add_child(b)
	return row


func _friend_action(what: String, rider: String) -> void:
	var r := await _request(HTTPClient.METHOD_POST, "/api/friends/" + what, {"name": rider})
	if not r[0]:
		_set_status(str(r[2].get("error", "error")))
		return
	var status := str(r[2].get("status", ""))
	var shown := str(r[2].get("name", rider))
	if _tab == "friends":
		await _show_friends()
	_set_status({"friends": "You and %s are friends." % shown, "requested": "Friend request sent to %s." % shown,
		"none": "Removed."}.get(status, ""))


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
		_set_status("Sign in first to ride online.")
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
		_set_status("%s is riding a map that isn't shared, so you can't load it. Ask them to share it." % rider)
		return
	Net.pending_join = rider
	await _download(id, str(where.get("map", "their map")))
	if visible:
		Net.pending_join = ""        # the download failed: stay here


# ================================================================== live rides (multiplayer)

func _show_live(quiet := false) -> void:
	if not quiet:
		_clear_list()
		_set_status("Loading…")
	var r := await _request(HTTPClient.METHOD_GET, "/api/live")
	if _tab != "live" or not visible:
		return
	if not r[0]:
		_set_status(str(r[2].get("error", "Can't reach the server")))
		return
	var rooms: Array = r[2].get("rooms", [])
	var friends := {}
	if Account.signed_in():
		var fr := await _request(HTTPClient.METHOD_GET, "/api/friends")
		if _tab != "live" or not visible:
			return
		if fr[0]:
			for f: Dictionary in fr[2].get("friends", []):
				friends[str(f.name)] = true
	_clear_list()                  # only now: the old list stays up while loading
	_set_status("")
	# you
	_list.add_child(UiStyle.section("You"))
	var here := 0
	for room: Dictionary in rooms:
		if str(room.get("key", "")) == current_map_key:
			here += (room.get("riders", []) as Array).size()
	var me_line := ""
	var can_ride := true
	if not Account.signed_in():
		me_line = "Sign in to ride online with other riders."
		can_ride = false
	elif net and not net.enabled:
		me_line = "Riding online is off (Settings > Online > Multiplayer)."
		can_ride = false
	elif net and net.state == Net.State.ONLINE:
		me_line = "You're riding online here."
	else:
		me_line = "%d riding this map now." % here if here > 0 else "Nobody else on this map yet: ride and others will see you."
	var me := _live_row(current_map_name if current_map_name != "" else "This map", me_line, [], false)
	if can_ride:
		var go := _button("Ride online here")
		go.pressed.connect(func() -> void: _join_ride({"key": current_map_key}, ""))
		(me.get_child(0) as HBoxContainer).add_child(go)
	elif not Account.signed_in():
		var si := _button("Sign in")
		si.pressed.connect(func() -> void: _show_tab("account"))
		(me.get_child(0) as HBoxContainer).add_child(si)
	_list.add_child(me)
	# everyone else
	var total := int(r[2].get("riders", 0))
	_list.add_child(UiStyle.section("Riding now (%d)" % total))
	var shown := 0
	for room: Dictionary in rooms:
		var riders: Array = room.get("riders", [])
		var others: Array = riders.filter(func(n: String) -> bool: return n != Account.user_name)
		if others.is_empty():
			continue
		shown += 1
		var names := PackedStringArray()
		var has_friend := false
		for n: String in others:
			names.append(n + (" (friend)" if friends.has(n) else ""))
			has_friend = has_friend or friends.has(n)
		var line := "%d/8  ·  %s" % [riders.size(), ", ".join(names)]
		var same := str(room.get("key", "")) in [current_map_key, ride_map_key, House.KEY]
		var mine := riders.has(Account.user_name)
		var label := "You're here" if mine else ("Join" if same else (
			"Load map + join" if int(room.get("map_id", 0)) > 0 else "Not shared"))
		var row := _live_row(str(room.get("map", "Map")), line, [], has_friend)
		var b := _button(label)
		b.disabled = mine or label == "Not shared" or riders.size() >= 8
		if riders.size() >= 8 and not mine:
			b.text = "Full"
		b.tooltip_text = "Its maker hasn't shared this map, so it can't be loaded." if label == "Not shared" else ""
		var where := room
		var who: String = others[0]
		b.pressed.connect(func() -> void: _join_ride(where, who))
		(row.get_child(0) as HBoxContainer).add_child(b)
		_list.add_child(row)
	if shown == 0:
		_list.add_child(_note("Nobody else is riding online right now. Ride a map and anyone who loads it will see you; friends can Join you from their list."))
	_list.add_child(_note("In a ride: Enter to chat, hold Tab to see who's there."))


func _live_row(title: String, line: String, _actions: Array, highlight: bool) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.ROW, false))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	row.add_child(h)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	h.add_child(col)
	col.add_child(UiStyle.label(title, 16, Color.WHITE))
	var sub := HBoxContainer.new()
	sub.add_theme_constant_override("separation", 6)
	if highlight:
		sub.add_child(Icons.rect("dot", 9, Color("#5fd38d")))
	sub.add_child(UiStyle.label(line, 13, Color("#5fd38d") if highlight else UiStyle.DIM))
	col.add_child(sub)
	return row


# ================================================================== account

var _create_mode := false
var _server_open := false


## Profile > Sign in / Account: a compact form (not stretched across the screen). Sign in and
## Create account are two modes of one form; the server address hides under "Server".
func _show_account() -> void:
	_clear_list()
	_set_status("")
	var card := VBoxContainer.new()
	card.custom_minimum_size.x = ACCOUNT_W
	card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	card.add_theme_constant_override("separation", 6)
	_list.add_child(card)
	if Account.signed_in():
		_account_signed_in(card)
	else:
		_account_form(card)
	_account_server(card)


const ACCOUNT_W := 460.0


func _field_label(text: String) -> Label:
	var l := UiStyle.label(text, 15, UiStyle.TEXT)
	return l


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	return c


func _primary(b: Button) -> Button:
	b.custom_minimum_size.y = 44
	b.add_theme_stylebox_override("normal", UiStyle.box(UiStyle.ROW_ON))
	b.add_theme_font_override("font", UiStyle.bold_font())
	b.add_theme_font_size_override("font_size", 18)
	return b


func _account_form(card: VBoxContainer) -> void:
	# mode switch: Sign in | Create account
	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 4)
	for m: Array in [[false, "Sign in"], [true, "Create account"]]:
		var b := _button(m[1])
		b.toggle_mode = true
		b.button_pressed = _create_mode == m[0]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 38
		var want: bool = m[0]
		b.pressed.connect(func() -> void:
			_create_mode = want
			_show_account())
		modes.add_child(b)
	card.add_child(modes)
	card.add_child(_spacer(4))
	var intro := _note("Welcome back. Your rider name and password." if not _create_mode
		else "Share maps and outfits, post race times and add friends. Just a rider name and a password.")
	card.add_child(intro)
	card.add_child(_spacer(6))
	card.add_child(_field_label("Rider name"))
	var name_edit := LineEdit.new()
	name_edit.max_length = 20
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
	var err := UiStyle.label("", 14, UiStyle.ORANGE)
	err.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	err.visible = false
	card.add_child(_spacer(6))
	card.add_child(err)
	var go_b := _primary(_button("Create account" if _create_mode else "Sign in"))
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
		_update_account_tab()
		_set_tabs_for_account()
		_show_account()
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
	var badge := PanelContainer.new()
	var bs := StyleBoxFlat.new()
	bs.bg_color = UiStyle.ORANGE
	bs.set_corner_radius_all(24)
	badge.add_theme_stylebox_override("panel", bs)
	badge.custom_minimum_size = Vector2(48, 48)
	var letter := UiStyle.heading(Account.user_name.left(1).to_upper(), 26, Color.WHITE)
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(letter)
	who.add_child(badge)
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
		_update_account_tab()
		_set_tabs_for_account()
		_show_account()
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
	var msg := UiStyle.label("", 14, UiStyle.ORANGE)
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	msg.visible = false
	card.add_child(msg)
	var change := _button("Change password")
	change.custom_minimum_size.y = 38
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
		msg.add_theme_color_override("font_color", UiStyle.MOSS if r[0] else UiStyle.ORANGE)
		msg.visible = true)
	card.add_child(change)


## The server address: tucked away (players never need it), one click to show.
func _account_server(card: VBoxContainer) -> void:
	card.add_child(_spacer(18))
	var host := Account.server.replace("https://", "").replace("http://", "").trim_suffix("/")
	var toggle := _button(("Server: %s   (hide)" if _server_open else "Server: %s   (change)") % host)
	toggle.flat = true
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	toggle.add_theme_color_override("font_color", UiStyle.DIM)
	toggle.add_theme_font_size_override("font_size", 13)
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


## Signed out on the Profile page: Friends / My posts only say "sign in first", so show just
## the sign-in form (and its tab).
func _set_tabs_for_account() -> void:
	if _section != "profile":
		return
	var on := Account.signed_in()
	(_tab_buttons["friends"] as Button).visible = on
	(_tab_buttons["mine"] as Button).visible = on
	(_tab_buttons["account"] as Button).visible = true


# ================================================================== UI

func _set_status(t: String) -> void:
	_status.text = t


func _note(text: String) -> Label:
	var l := UiStyle.label(text, 14, UiStyle.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


const MARGIN_X := 72.0


func _build() -> void:
	# full screen in the main menu's style: dark over the world, big title top left, flat tabs
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0.035, 0.028, 0.022, 0.94)
	_root.theme = UiStyle.theme()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", int(MARGIN_X))
	margin.add_theme_constant_override("margin_right", int(MARGIN_X))
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 36)
	_root.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", -4)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(titles)
	_title = UiStyle.heading("COMMUNITY", 72)
	titles.add_child(_title)
	_subtitle = UiStyle.label("", 18, UiStyle.DIM)
	titles.add_child(_subtitle)
	var close_b := _button("Back")
	close_b.custom_minimum_size = Vector2(110, 40)
	close_b.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close_b.pressed.connect(close)
	head.add_child(close_b)
	col.add_child(head)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	col.add_child(tabs)
	for e: Array in [["map", "Browse"], ["live", "Live rides"], ["friends", "Friends"], ["mine", "My maps"], ["account", "Sign in"]]:
		var b := _button(e[1])
		b.toggle_mode = true
		var t: String = e[0]
		b.pressed.connect(func() -> void:
			_profile = ""
			_show_tab(t))
		_tab_buttons[t] = b
		b.custom_minimum_size = Vector2(120, 38)
		tabs.add_child(b)
	var rule := ColorRect.new()
	rule.color = Color(1, 1, 1, 0.08)
	rule.custom_minimum_size.y = 1
	col.add_child(rule)

	_share_row = HBoxContainer.new()
	_share_row.add_theme_constant_override("separation", 6)
	_name_edit = LineEdit.new()
	_name_edit.max_length = 40
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_share_row.add_child(_name_edit)
	_desc_edit = LineEdit.new()
	_desc_edit.max_length = 300
	_desc_edit.placeholder_text = "Description (optional)"
	_desc_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desc_edit.size_flags_stretch_ratio = 1.6
	_share_row.add_child(_desc_edit)
	_diff_pick = OptionButton.new()
	for d in ["No difficulty", "Green", "Blue", "Black", "Double black"]:
		_diff_pick.add_item(d)
	_diff_pick.tooltip_text = "How hard your map rides"
	_share_row.add_child(_diff_pick)
	var share_b := _button("Share mine")
	share_b.pressed.connect(_share)
	_share_row.add_child(share_b)
	_share_row.add_child(UiStyle.label("  Code", 13, UiStyle.DIM))
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "ABC234"
	_code_edit.max_length = 6
	_code_edit.custom_minimum_size.x = 90
	_code_edit.text_submitted.connect(func(_t: String) -> void: _fetch_code())
	_share_row.add_child(_code_edit)
	var get_b := _button("Get")
	get_b.pressed.connect(_fetch_code)
	_share_row.add_child(get_b)
	col.add_child(_share_row)

	_filter_row = HBoxContainer.new()
	_filter_row.add_theme_constant_override("separation", 6)
	_search = LineEdit.new()
	_search.placeholder_text = "Search names, riders or codes"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_submitted.connect(func(_t: String) -> void: _refresh())
	_filter_row.add_child(_search)
	_sort_option = OptionButton.new()
	for s: String in ["Newest", "Most liked", "Most downloaded"]:
		_sort_option.add_item(s)
	_sort_option.item_selected.connect(func(i: int) -> void:
		_sort = ["new", "top", "downloads"][i]
		_refresh())
	_filter_row.add_child(_sort_option)
	var undo := _button("Undo map download")
	undo.tooltip_text = "Put back the map you had before the last download"
	undo.pressed.connect(_restore_backup)
	_filter_row.add_child(undo)
	col.add_child(_filter_row)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	var inner := VBoxContainer.new()
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(inner)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 6)
	inner.add_child(_list)
	_more = _button("Load more")
	_more.hide()
	_more.pressed.connect(func() -> void: _refresh(true))
	inner.add_child(_more)

	_status = UiStyle.label("", 16, UiStyle.ORANGE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 30
	return b
