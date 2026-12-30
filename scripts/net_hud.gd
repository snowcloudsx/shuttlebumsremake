class_name NetHud
extends CanvasLayer
## Multiplayer on screen while riding: an "online" chip (top right), the chat feed (bottom
## left), the chat box (Enter to type, Enter to send, Esc to cancel) and, while Tab is held,
## the list of riders in your room.

const FEED_LINES := 8
const FEED_FOR := 10.0            # seconds a line stays before fading

var net: Net
var hud: Hud
var train: TrainRun
var typing := false               # main: the bike gets no input while this is on
var _dpad_t := -1.0                # controller: D-pad right held since (tap = chat, hold = rider list)

var _chip: PanelContainer
var _chip_dot: TextureRect
var _chip_text: Label
var _feed: VBoxContainer
const MUTED_FILE := "user://muted.cfg"
var _muted := {}                    # lower case rider name -> as typed (/mute): their chat is hidden
var _chat_edit: LineEdit
var _input_box: PanelContainer
var _list: PanelContainer
var _list_text: Label


func _ready() -> void:
	layer = 3
	add_to_group("hud_preview")
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UiStyle.theme()
	add_child(root)

	_chip = PanelContainer.new()
	_chip.add_theme_stylebox_override("panel", UiStyle.glass(12.0, 4.0))
	_chip.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_chip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_chip.offset_right = -20
	_chip.offset_top = 16
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudLayout.make("online", root).add_child(_chip)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	_chip.add_child(row)
	_chip_dot = Icons.rect("dot", 10, Color.WHITE)
	_chip_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_chip_dot)
	_chip_text = Label.new()
	_chip_text.add_theme_font_override("font", UiStyle.caps_font())
	_chip_text.add_theme_font_size_override("font_size", 17)
	row.add_child(_chip_text)

	_feed = VBoxContainer.new()
	_feed.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_feed.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_feed.offset_left = 20
	_feed.offset_bottom = -150
	_feed.custom_minimum_size = Vector2(420, 0)
	_feed.alignment = BoxContainer.ALIGNMENT_END
	_feed.add_theme_constant_override("separation", 3)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chat := HudLayout.make("chat", root, func() -> Rect2:      # (the lines and the box you type in)
		var tall := maxf(_feed.size.y, 52.0)
		return Rect2(20.0, _feed.get_parent_area_size().y - 150.0 - tall, 420.0, tall + 40.0))
	chat.add_child(_feed)

	_input_box = PanelContainer.new()
	_input_box.add_theme_stylebox_override("panel", _panel(0.8, 8))
	_input_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_input_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_input_box.offset_left = 20
	_input_box.offset_bottom = -110
	_input_box.custom_minimum_size = Vector2(420, 0)
	_input_box.visible = false
	chat.add_child(_input_box)
	_chat_edit = LineEdit.new()
	_chat_edit.placeholder_text = "Say something (Enter to send, Esc to cancel)"
	_chat_edit.max_length = 120
	_chat_edit.add_theme_font_size_override("font_size", 15)
	_chat_edit.text_submitted.connect(_send)
	_input_box.add_child(_chat_edit)

	_list = PanelContainer.new()
	_list.add_theme_stylebox_override("panel", _panel(0.8, 18))
	_list.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_list.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_list.offset_top = 110
	_list.visible = false
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_list)
	_list_text = Label.new()
	_list_text.add_theme_font_size_override("font_size", 16)
	_list_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_list.add_child(_list_text)

	net.changed.connect(_refresh)
	var cf := ConfigFile.new()
	if cf.load(MUTED_FILE) == OK:
		for n: String in cf.get_value("chat", "muted", []):
			_muted[n.to_lower()] = n
	net.chat_received.connect(func(who: String, text: String) -> void:
		if not _muted.has(who.to_lower()):
			_add_line(who, text))
	_refresh()


func _panel(alpha: float, pad: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.055, 0.042, alpha)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = pad
	sb.content_margin_right = pad
	sb.content_margin_top = 6 if pad < 16 else 14
	sb.content_margin_bottom = 6 if pad < 16 else 14
	return sb


func _riding() -> bool:
	return hud.visible and not hud.is_menu_open() and not hud.is_main_menu_open()


func _process(delta: float) -> void:
	var show := _riding()
	_chip.visible = HudLayout.editing or show and (net.state != Net.State.OFF or net.status != "")
	_feed.visible = show or HudLayout.editing
	if typing and not show:
		_close_input()
	var held := _dpad_t >= 0.0 and Time.get_ticks_msec() / 1000.0 - _dpad_t > 0.3
	_list.visible = show and net.state == Net.State.ONLINE and (Input.is_physical_key_pressed(KEY_TAB) or held) and not typing
	for line: Label in _feed.get_children():
		line.horizontal_alignment = HudLayout.side("chat")
		if HudLayout.editing:
			line.modulate.a = 1.0
			continue
		var t: float = line.get_meta("t") - delta
		line.set_meta("t", t)
		line.modulate.a = clampf(t / 1.5, 0.0, 1.0) if not typing else 1.0
		if t <= 0.0 and not typing:
			line.queue_free()


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == JOY_BUTTON_DPAD_RIGHT \
			and not typing and _riding():
		if net.bike and net.bike.manual_clutch and net.bike.engine and event.is_action("clutch"):
			_dpad_t = -1.0
			return
		var now := Time.get_ticks_msec() / 1000.0
		if event.pressed:
			_dpad_t = now
		else:
			if _dpad_t >= 0.0 and now - _dpad_t <= 0.3 and net.state == Net.State.ONLINE and not HudLayout.hidden.has("chat"):
				_open_input()
				var pad := get_tree().root.get_node_or_null(Pad.NAME) as Pad
				if pad:
					pad.open_keyboard(_chat_edit)
			_dpad_t = -1.0
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k := (event as InputEventKey).physical_keycode
	if typing:
		if k == KEY_ESCAPE:
			_close_input()
			get_viewport().set_input_as_handled()
		return
	if (k == KEY_ENTER or k == KEY_KP_ENTER) and _riding() and net.state == Net.State.ONLINE and not HudLayout.hidden.has("chat"):
		_open_input()
		get_viewport().set_input_as_handled()


func _open_input() -> void:
	typing = true
	_input_box.visible = true
	_chat_edit.text = ""
	_chat_edit.grab_focus()
	_chat_edit.set_meta("on_keyboard_cancel", _close_input)


func _send(text: String) -> void:
	if text.strip_edges().begins_with("/"):
		command(text.strip_edges())
	else:
		net.send_chat(text)
	_close_input()


## A grey line in the chat feed that only you see.
func add_note(text: String) -> void:
	if text != "":
		_add_line("", text)


# ------------------------------------------------------------------ chat commands

const HELP := [
	"/train create · invite <name> · accept · decline · leave",
	"/train start · stop · list · settings [gap <seconds>] · kick <name> · disband",
	"/riders  who's here    /join <name>  ride in their room    /clear  empty the chat",
	"/mute <name>  hide a rider's messages    /unmute <name>    /muted  who you've muted",
]


## Lines that start with "/": run here, not sent as chat.
func command(line: String) -> void:
	var words := line.substr(1).split(" ", false)
	var cmd := words[0].to_lower() if words.size() > 0 else ""
	var arg := " ".join(words.slice(1)) if words.size() > 1 else ""
	match cmd:
		"help", "?", "commands":
			for h: String in HELP:
				add_note(h)
		"train", "t":
			_train_command(words.slice(1))
		"riders", "who", "list":
			add_note("Riding here: " + ", ".join(PackedStringArray([Account.user_name + " (you)"] + net.rider_names())))
		"join":
			if arg == "":
				add_note("/join <rider name>")
			else:
				add_note("Joining %s…" % arg)
				net.join(arg)
		"mute", "block":
			if arg == "":
				add_note("/mute <rider name>")
			elif arg.to_lower() == Account.user_name.to_lower():
				add_note("That's you")
			else:
				_set_muted(arg, true)
				add_note("Muted %s. /unmute %s to undo" % [arg, arg])
		"unmute", "unblock":
			add_note("Unmuted %s" % arg if _muted.has(arg.to_lower()) else "%s isn't muted" % arg if arg != "" else "/unmute <rider name>")
			_set_muted(arg, false)
		"muted":
			add_note("Muted: " + ", ".join(PackedStringArray(_muted.values())) if not _muted.is_empty() else "Nobody's muted")
		"clear":
			for c in _feed.get_children():
				c.queue_free()
		_:
			add_note("No command /%s: /help lists them" % cmd)


## Muted riders stay muted between sessions (user://muted.cfg).
func _set_muted(who: String, on: bool) -> void:
	if who == "":
		return
	if on:
		_muted[who.to_lower()] = who
	else:
		_muted.erase(who.to_lower())
	var cf := ConfigFile.new()
	cf.set_value("chat", "muted", _muted.values())
	cf.save(MUTED_FILE)


func _train_command(words: PackedStringArray) -> void:
	if not net.place.is_empty():
		add_note("Trains start out on the trails: go riding first")
		return
	var sub := words[0].to_lower() if words.size() > 0 else "list"
	var arg := " ".join(words.slice(1)) if words.size() > 1 else ""
	match sub:
		"create", "new":
			train.send("create")
		"invite", "inv", "add":
			if arg == "":
				add_note("/train invite <rider name>")
			else:
				train.send("invite", {"name": arg})
		"accept", "yes", "join":
			train.send("accept")
		"decline", "no":
			train.send("decline")
		"leave", "quit":
			train.send("leave")
		"disband", "end":
			train.send("disband")
		"kick", "remove":
			if arg == "":
				add_note("/train kick <rider name>")
			else:
				train.send("kick", {"name": arg})
		"start", "go":
			if not train.active():
				add_note("You're not in a train: /train create")
			else:
				train.start()
		"stop":
			train.send("stop")
		"settings", "set":
			if words.size() >= 3 and words[1].to_lower() == "gap":
				train.send("settings", {"gap": words[2].to_float()})
			elif not train.active():
				add_note("You're not in a train: /train create")
			else:
				add_note("Gap between riders: %s s. Leader: /train settings gap <0.5 – 5>" % str(snappedf(train.gap, 0.01)))
		"list", "info", "":
			if not train.active():
				add_note("You're not in a train. /train create, then /train invite <name>")
				return
			var names := PackedStringArray()
			for i in train.members.size():
				var s := int(train.members[i])
				var tag := " (leads)" if s == train.leader else ""
				if train.running:
					tag += " – down" if train.down.has(s) else " – riding"
				names.append("%d. %s%s" % [i + 1, train.name_of(s), tag])
			add_note("Train (%s s gap): %s" % [str(snappedf(train.gap, 0.01)), ", ".join(names)])
		"help":
			for h: String in HELP.slice(0, 2):
				add_note(h)
		_:
			add_note("No /train %s: /help lists the commands" % sub)


func _close_input() -> void:
	typing = false
	_chat_edit.release_focus()
	_input_box.visible = false


func _refresh() -> void:
	if net.state == Net.State.ONLINE:
		var n := net.rider_count()
		_chip_text.text = "ONLINE  ·  %s  ·  %d rider%s" % [net.map.get("name", ""), n, "" if n == 1 else "s"]
		_chip_dot.modulate = Color("#4cd07d")
	else:
		_chip_text.text = net.status if net.status != "" else "Offline"
		_chip_dot.modulate = Color("#e0b23a") if net.state == Net.State.CONNECTING else Color("#8a8f96")
	var names := net.rider_names()
	_list_text.text = "RIDING HERE\n\n" + "\n".join(PackedStringArray([Account.user_name + "   LV %d  (you)" % Progress.level()] + names)) \
		+ "\n\n" + ("%s to chat" % Pad.glyphs("D-pad right") if Pad.using_pad else "Enter to chat")


## The HUD editor opened (closed): a badge and some chat to place.
func layout_preview(on: bool) -> void:
	_refresh()
	if on:
		if net.state != Net.State.ONLINE:
			_chip_text.text = "ONLINE  ·  3 riders"
			_chip_dot.modulate = Color("#4cd07d")
		for e: Array in [["Rider", "that drop is huge"], ["Rider", "wait for me at the start"]]:
			_add_line(e[0], e[1])
			_feed.get_child(-1).set_meta("sample", true)
		return
	for line in _feed.get_children():
		if line.has_meta("sample"):
			_feed.remove_child(line)
			line.queue_free()


func _add_line(who: String, text: String) -> void:
	var l := Label.new()
	l.add_theme_font_override("font", UiStyle.caps_font())
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_outline_color", UiStyle.STICKER_INK)
	l.add_theme_constant_override("outline_size", 6)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(420, 0)
	if who == "":
		l.text = text
		l.add_theme_color_override("font_color", Color(0.75, 0.78, 0.8))
	else:
		l.text = "%s:  %s" % [who, text]
		if who == Account.user_name:
			l.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT.lightened(0.25))
	l.set_meta("t", FEED_FOR)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_feed.add_child(l)
	while _feed.get_child_count() > FEED_LINES:
		var old := _feed.get_child(0)
		_feed.remove_child(old)
		old.queue_free()
