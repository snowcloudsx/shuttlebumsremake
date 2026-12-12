class_name TrainMenu
extends CanvasLayer
## Pause menu > Train: make and run a train without typing (TrainRun has the rules, the chat
## commands do the same things). Lists your train (with Kick for the leader) and the other riders
## in the room (Invite), an invite waiting for you (Accept / Decline), and Start run / Leave /
## Disband / the gap between riders. Works with the mouse, keys and a controller (B / Esc: back).

signal closed

var train: TrainRun
var net: Net

var _root: Control
var _box: VBoxContainer
var _status: Label
var _dirty := true


func _ready() -> void:
	layer = 6                     # over the pause menu
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.theme = UiStyle.theme()
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var panel := PanelContainer.new()
	var solid := UiStyle.panel().duplicate() as StyleBoxFlat
	solid.bg_color.a = 1.0                  # the pause menu stays behind it, unseen
	panel.add_theme_stylebox_override("panel", solid)
	panel.custom_minimum_size = Vector2(640, 0)
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)
	col.add_child(UiStyle.heading("TRAIN", 44))
	_status = UiStyle.label("", 15, UiStyle.DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	_box = VBoxContainer.new()
	_box.add_theme_constant_override("separation", 6)
	col.add_child(_box)
	hide()
	train.changed.connect(func() -> void: _dirty = true)
	net.changed.connect(func() -> void: _dirty = true)


func open() -> void:
	show()
	_dirty = true
	_rebuild()


func close() -> void:
	hide()
	closed.emit()


func _process(_d: float) -> void:
	if visible and _dirty:
		_rebuild()


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("menu") or event.is_action_pressed("menu_back") \
			or (event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).physical_keycode == KEY_ESCAPE):
		close()
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ contents

func _rebuild() -> void:
	_dirty = false
	var had_focus := get_viewport().gui_get_focus_owner()
	var focus_text: String = (had_focus as Button).text if had_focus is Button and _box.is_ancestor_of(had_focus) else ""
	for c in _box.get_children():
		_box.remove_child(c)
		c.queue_free()
	var online := net.state == Net.State.ONLINE
	if not online:
		_status.text = "Trains need you online: " + (net.status if net.status != "" else "not connected")
		_button(_box, "Back", close)
		_focus("")
		return
	var inv := train.pending_invite
	if not inv.is_empty():
		var row := _row(_box, "%s invited you to their train" % inv.get("name", "A rider"))
		_button(row, "Accept", func() -> void: train.answer_invite(true))
		_button(row, "Decline", func() -> void: train.answer_invite(false))
	if train.active():
		_status.text = "%s's train  ·  %d rider%s  ·  %s" % [train.name_of(train.leader), train.members.size(),
				"" if train.members.size() == 1 else "s",
				("run %d: riding" % train.run) if train.running else ("%d runs ridden" % train.run if train.run > 0 else "no runs yet")]
		_box.add_child(UiStyle.section("IN THIS TRAIN"))
		for i in train.members.size():
			var s := int(train.members[i])
			var tag := "  (leads)" if s == train.leader else ""
			if s == net.you:
				tag += "  (you)"
			if train.running:
				tag += "  ·  out" if train.down.has(s) else "  ·  riding"
			var row := _row(_box, "%d.  %s%s" % [i + 1, train.name_of(s), tag])
			if train.is_leader() and s != net.you:
				_button(row, "Kick", func() -> void: train.send("kick", {"name": train.name_of(s)}))
	else:
		_status.text = "Ride runs together: everyone starts from the leader's start, one after another. Crash and you watch the others until everyone's out."
	var others := []
	for slot: int in net.players:
		if not train.members.has(slot):
			others.append(slot)
	_box.add_child(UiStyle.section("RIDING HERE"))
	if others.is_empty():
		_box.add_child(UiStyle.label("Nobody else on this map right now.", 14, UiStyle.DIM))
	for slot: int in others:
		var who := str(net.players[slot].name)
		var row := _row(_box, who)
		if not train.active() or train.is_leader():
			_button(row, "Invite", func() -> void: train.invite(who))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	_box.add_child(actions)
	if not train.active():
		_button(actions, "Create train", func() -> void: train.send("create"))
	else:
		if train.is_leader():
			var go := _button(actions, "Start run", func() -> void:
				close()
				train.start_from_menu())
			go.disabled = train.running
			var gap := _button(actions, "Gap %s s" % str(snappedf(train.gap, 0.01)), func() -> void:
				var steps := [0.5, 1.0, 1.5, 2.0, 3.0, 5.0]
				var i := steps.find(snappedf(train.gap, 0.5))
				train.send("settings", {"gap": steps[(i + 1) % steps.size()]}))
			gap.tooltip_text = "Seconds between riders. Press to change."
		_button(actions, "Leave", func() -> void: train.send("leave"))
		if train.is_leader():
			_button(actions, "Disband", func() -> void: train.send("disband"))
	_button(actions, "Back", close)
	_focus(focus_text)


func _row(parent: Control, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := UiStyle.label(text, 18)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(l)
	parent.add_child(row)
	return row


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	UiStyle.style_button(b, 17, text in ["Back", "Leave", "Disband", "Decline", "Kick"])
	b.custom_minimum_size = Vector2(maxf(96, text.length() * 11 + 28), 36)
	b.pressed.connect(cb)
	b.mouse_entered.connect(b.grab_focus)
	parent.add_child(b)
	return b


## Keep the controller's place across rebuilds (same button text), else the first button.
func _focus(text: String) -> void:
	var first: Button = null
	for b in _box.find_children("*", "Button", true, false):
		if (b as Button).disabled:
			continue
		if first == null:
			first = b
		if text != "" and (b as Button).text == text:
			(b as Button).grab_focus.call_deferred()
			return
	if first:
		first.grab_focus.call_deferred()
