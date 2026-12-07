class_name Community
extends CanvasLayer
## Community sharing for maps and outfits, backed by server/share_server.py on the user's VPS.
##
## Maps: the Trail Workshop save (Terrain.SAVE_PATH) is uploaded as-is. Downloading one
## backs up the current map to user://maps/ first, then loads the new map by reloading
## the scene.
## Outfits: GarageLook.export_outfit() as JSON, with PNG layers base64-encoded.
## Every upload gets a 6-letter share code; friends can type it in to fetch that item.

signal closed
signal map_loading            # main.gd reloads the scene after this

const CFG := "user://share.cfg"
const BACKUP_DIR := "user://maps"
const ORANGE := Color("#f08a3c")
const TEXT := Color("#ececec")
const DIM := Color("#9a9ea4")

var terrain: Terrain
var server := ""
var author := ""

var _kind := "map"
var _sort := "new"
var _offset := 0
var _root: PanelContainer
var _list: VBoxContainer
var _status: Label
var _server_edit: LineEdit
var _author_edit: LineEdit
var _search: LineEdit
var _code_edit: LineEdit
var _name_edit: LineEdit
var _tab_buttons := {}
var _sort_option: OptionButton
var _more: Button
var _thumbs := {}            # id -> ImageTexture
var _busy := 0


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cf := ConfigFile.new()
	cf.load(CFG)
	server = str(cf.get_value("share", "server", ProjectSettings.get_setting("application/config/share_server", "")))
	author = str(cf.get_value("share", "author", ""))
	_build()
	hide()


func open() -> void:
	show()
	_server_edit.text = server
	_author_edit.text = author
	_refresh()
	(_tab_buttons[_kind] as Button).grab_focus()


func close() -> void:
	_save_cfg()
	hide()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu")):
		close()
		get_viewport().set_input_as_handled()


func _save_cfg() -> void:
	server = _server_edit.text.strip_edges().trim_suffix("/")
	author = _author_edit.text.strip_edges().left(24)
	var cf := ConfigFile.new()
	cf.set_value("share", "server", server)
	cf.set_value("share", "author", author)
	cf.save(CFG)


# ================================================================== HTTP

## Sends one request; returns [ok, status, parsed JSON or raw bytes].
func _request(method: int, path: String, body: Variant = null, raw := false) -> Array:
	_save_cfg()
	if server == "":
		return [false, 0, {"error": "Set the server address first (top of this panel)."}]
	var http := HTTPRequest.new()
	http.timeout = 30.0
	add_child(http)
	var headers := PackedStringArray(["Content-Type: application/json"])
	var err := http.request(server + path, headers, method, "" if body == null else JSON.stringify(body))
	if err != OK:
		http.queue_free()
		return [false, 0, {"error": "could not start the request (%d)" % err}]
	_busy += 1
	var res: Array = await http.request_completed
	_busy -= 1
	http.queue_free()
	var result: int = res[0]
	var code: int = res[1]
	var bytes: PackedByteArray = res[3]
	if result != HTTPRequest.RESULT_SUCCESS:
		return [false, 0, {"error": "server unreachable (%d)" % result}]
	if raw:
		return [code == 200, code, bytes]
	var parsed: Variant = JSON.parse_string(bytes.get_string_from_utf8())
	if parsed is not Dictionary:
		parsed = {"error": "bad reply (HTTP %d)" % code}
	return [code >= 200 and code < 300, code, parsed]


# ================================================================== browse

func _refresh(append := false) -> void:
	if not append:
		_offset = 0
		for c in _list.get_children():
			c.queue_free()
	_set_status("Loading…")
	var q := "/api/items?kind=%s&sort=%s&offset=%d&limit=20" % [_kind, _sort, _offset]
	if _search.text.strip_edges() != "":
		q += "&q=" + _search.text.strip_edges().uri_encode()
	var r := await _request(HTTPClient.METHOD_GET, q)
	if not r[0]:
		_set_status(str(r[2].get("error", "error")))
		return
	var items: Array = r[2].get("items", [])
	for it: Dictionary in items:
		_list.add_child(_item_row(it))
	_offset += items.size()
	_more.visible = bool(r[2].get("more", false))
	_set_status("" if _list.get_child_count() > 0 or items.size() > 0 else "Nothing shared yet. Be the first!")


func _item_row(it: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var thumb := TextureRect.new()
	thumb.custom_minimum_size = Vector2(96, 54)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	row.add_child(thumb)
	if it.get("has_thumb", false):
		_load_thumb(int(it.id), thumb)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(_label(str(it.name), 16, TEXT))
	col.add_child(_label("by %s  ·  ♥ %d  ·  ⤓ %d  ·  code %s" % [it.author, int(it.likes), int(it.downloads), it.code], 12, DIM))
	row.add_child(col)
	var get_b := _button("Ride" if _kind == "map" else "Wear")
	get_b.pressed.connect(func() -> void: _download(int(it.id), str(it.name)))
	row.add_child(get_b)
	var like := _button("♥")
	like.tooltip_text = "Like"
	like.pressed.connect(func() -> void:
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/like" % int(it.id), {})
		_set_status("Liked “%s”" % it.name if r[0] else str(r[2].get("error", ""))))
	row.add_child(like)
	var report := _button("Report")
	report.pressed.connect(func() -> void:
		var r := await _request(HTTPClient.METHOD_POST, "/api/items/%d/report" % int(it.id), {})
		_set_status("Reported. Thanks!" if r[0] else str(r[2].get("error", ""))))
	row.add_child(report)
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
		var f := FileAccess.open(Terrain.SAVE_PATH, FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
		_set_status("Loading “%s”… (your old map is saved in Maps backup)" % it.get("name", "map"))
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
	hide()
	map_loading.emit()


# ================================================================== share

func _share() -> void:
	var item_name := _name_edit.text.strip_edges()
	var data: PackedByteArray
	var thumb := PackedByteArray()
	if _kind == "map":
		if terrain:
			terrain.save_edits()
		if not FileAccess.file_exists(Terrain.SAVE_PATH):
			_set_status("Build something in the Trail Workshop first.")
			return
		data = FileAccess.get_file_as_bytes(Terrain.SAVE_PATH)
		thumb = await _screenshot()
		if item_name == "":
			item_name = "My trails"
	else:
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
		if item_name == "":
			item_name = str(outfit.name)
		data = JSON.stringify(outfit).to_utf8_buffer()
	_set_status("Uploading…")
	var body := {"kind": _kind, "name": item_name, "author": _author_edit.text.strip_edges(),
		"data": Marshalls.raw_to_base64(data)}
	if not thumb.is_empty():
		body["thumb"] = Marshalls.raw_to_base64(thumb)
	var r := await _request(HTTPClient.METHOD_POST, "/api/items", body)
	if not r[0]:
		_set_status(str(r[2].get("error", "upload failed")))
		return
	var code := str(r[2].get("code", ""))
	DisplayServer.clipboard_set(code)
	await _refresh()
	_set_status("Shared! Code %s (copied). Friends can type it in to get it." % code)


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


# ================================================================== UI

func _set_status(t: String) -> void:
	_status.text = t


func _build() -> void:
	_root = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.065, 0.075, 0.97)
	style.set_corner_radius_all(8)
	style.set_content_margin_all(18)
	_root.add_theme_stylebox_override("panel", style)
	_root.set_anchors_preset(Control.PRESET_CENTER)
	_root.custom_minimum_size = Vector2(820, 600)
	_root.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_root.grow_vertical = Control.GROW_DIRECTION_BOTH
	add_child(_root)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_root.add_child(col)

	var head := HBoxContainer.new()
	head.add_child(_label("COMMUNITY", 26, TEXT))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	for k: String in ["map", "outfit"]:
		var b := _button("Maps" if k == "map" else "Outfits")
		b.toggle_mode = true
		b.button_pressed = k == _kind
		b.pressed.connect(func() -> void:
			_kind = k
			for kk: String in _tab_buttons:
				(_tab_buttons[kk] as Button).button_pressed = kk == k
			_name_edit.placeholder_text = _name_hint()
			_refresh())
		_tab_buttons[k] = b
		head.add_child(b)
	var close_b := _button("Close")
	close_b.pressed.connect(close)
	head.add_child(close_b)
	col.add_child(head)

	var cfg := HBoxContainer.new()
	cfg.add_child(_label("Server", 13, DIM))
	_server_edit = LineEdit.new()
	_server_edit.placeholder_text = "https://your-vps.example.com"
	_server_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_server_edit.text_submitted.connect(func(_t: String) -> void: _refresh())
	cfg.add_child(_server_edit)
	cfg.add_child(_label("Your name", 13, DIM))
	_author_edit = LineEdit.new()
	_author_edit.custom_minimum_size.x = 160
	_author_edit.max_length = 24
	cfg.add_child(_author_edit)
	col.add_child(cfg)

	var share := HBoxContainer.new()
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = _name_hint()
	_name_edit.max_length = 40
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	share.add_child(_name_edit)
	var share_b := _button("Share mine")
	share_b.pressed.connect(_share)
	share.add_child(share_b)
	share.add_child(_label("  Code", 13, DIM))
	_code_edit = LineEdit.new()
	_code_edit.placeholder_text = "ABC234"
	_code_edit.max_length = 6
	_code_edit.custom_minimum_size.x = 90
	_code_edit.text_submitted.connect(func(_t: String) -> void: _fetch_code())
	share.add_child(_code_edit)
	var get_b := _button("Get")
	get_b.pressed.connect(_fetch_code)
	share.add_child(get_b)
	col.add_child(share)

	var filt := HBoxContainer.new()
	_search = LineEdit.new()
	_search.placeholder_text = "Search names, authors or codes"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_submitted.connect(func(_t: String) -> void: _refresh())
	filt.add_child(_search)
	_sort_option = OptionButton.new()
	for s: String in ["Newest", "Most liked", "Most downloaded"]:
		_sort_option.add_item(s)
	_sort_option.item_selected.connect(func(i: int) -> void:
		_sort = ["new", "top", "downloads"][i]
		_refresh())
	filt.add_child(_sort_option)
	var undo := _button("Undo map download")
	undo.tooltip_text = "Put back the map you had before the last download"
	undo.pressed.connect(_restore_backup)
	filt.add_child(undo)
	col.add_child(filt)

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

	_status = _label("", 14, ORANGE)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)


func _name_hint() -> String:
	return "Name for your map" if _kind == "map" else "Name for your outfit (designed in the Garage)"


func _button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 30
	return b


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l
