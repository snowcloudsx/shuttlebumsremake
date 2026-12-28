class_name CareerPartsShop
extends Node3D
## Buying parts at Evan's (chapter 2 on): the parts binder on his counter. It opens on your bike: what's
## on it and what state it's in on the left, the part you're looking at in the middle, what he can get
## you on the right. He fits it there and then.
##
## Bends, flats and worn parts anybody can see. A crack inside carbon nobody can: "Have Evan check it
## over" finds them all.
##
## You're never stuck with a bike you can't ride and can't fix: something in two and no money, he puts
## the cheapest one on the tab; in two while he's shut, the old one you took off goes back on.

const AT := Vector3(-2.75, 1.04, 0.20)           # the binder (shop space)
const CHECK := 15                                 # what he takes for looking it over
const BEND := 10                                  # ... and for bending something back
const TUBE := 9                                   # ... and a tube, as on his board
const NEAR := 24.0                                # m from the shop your bike may stand

const CRACKED := Color("#e0533d")
const WORN := Color("#e0a33d")

var world: CareerWorld
var is_open := false
var slot := "bar"
var casing := "trail"
var _ui: CanvasLayer
var _root: Control
var _slots: VBoxContainer
var _opts: VBoxContainer
var _mid: VBoxContainer
var _title: Label
var _money: Label
var _say: Label
var _vp: SubViewport
var _bike: RemoteRider
var _cam: Camera3D
var _yaw := 0.7
var _aim := Vector3.ZERO
var _dist := 2.6
var _trying := ""                  # the option the picture shows
const NONE := "-"
var _armed := NONE                 # the option pressed once: "Fit it for $24?"
var _checked := ""
var _work: AudioStreamPlayer
var _was_down := false
var _fitted: Array[String] = []     # what he put on this time, told again once the binder's shut
var _card: PanelContainer          # "ON YOUR BIKE", big, over the picture
var _card_t := 0.0


static func create(w: CareerWorld) -> CareerPartsShop:
	var p := CareerPartsShop.new()
	p.name = "CareerPartsShop"
	p.world = w
	return p


func _ready() -> void:
	transform = CareerMap.lot("shop")
	var k := CareerKit.new()                      # a fat ring binder, open a little from use
	var b := Basis(Vector3.UP, -0.22)
	k.bar("in_paint", Color("#7c2620"), Vector3(0, 0.006, 0), Vector3(0.27, 0.008, 0.31), b)
	k.bar("in_paint", Color("#e4dfd0"), Vector3(0, 0.034, 0), Vector3(0.235, 0.046, 0.285), b)
	k.bar("in_paint", Color("#7c2620"), Vector3(0, 0.063, 0), Vector3(0.27, 0.008, 0.31), b * Basis(Vector3.BACK, 0.03))
	k.bar("in_paint", Color("#6a1f1a"), b * Vector3(-0.134, 0.034, 0), Vector3(0.008, 0.062, 0.31), b)
	k.bar("in_paint", Color("#ece7d8"), b * Vector3(0.02, 0.068, 0), Vector3(0.13, 0.002, 0.07), b)
	k.finish(self, "Binder", Transform3D(Basis(), AT), 25.0)
	_work = AudioStreamPlayer.new()
	_work.stream = _ratchet()
	_work.volume_db = -8.0
	add_child(_work)
	world.add_use({"at": global_transform * AT, "label": "Look through the parts", "use": "parts", "near": 1.7, "when": _can_open, "first": 0.4})
	world.foot.used.connect(func(what: String) -> void:
		if what == "parts" and _can_open():
			open())
	if OS.get_cmdline_user_args().has("--parts-check"):
		var chk: Node = load("res://scripts/career_parts_check.gd").new()
		chk.set("shop", self)
		add_child(chk)


func _can_open() -> bool:
	return not is_open and Career.running() and world.bike.damage != null and world.shop.is_open() and not world.busy() \
		and not world.panel_open() and not world.shop.repair.busy and not _talking()


## Somebody's saying something.
func _talking() -> bool:
	return world._talk != null and (world._talk.get("_box") as Control).visible


# ------------------------------------------------------------------ in and out

func open() -> void:
	is_open = true
	GarageLook.home_bike(world.bike)
	world.foot.locked = true
	_checked = ""
	_armed = NONE
	_trying = ""
	_build()
	var bad := world.bike.damage.anything_broke()
	pick(bad if bad != "" else slot)
	_fill_slots(true)


func close() -> void:
	if not is_open:
		return
	is_open = false
	world.foot.locked = false
	_ui.queue_free()
	_ui = null
	_bike = null
	_card = null
	if not _fitted.is_empty():
		world.foot.note("On your bike now: %s" % ", ".join(_fitted), 6.0)
		_fitted.clear()
	if Career.instance:
		Career.instance.save()


func _input(e: InputEvent) -> void:
	if not is_open or get_tree().paused:
		return
	var off: bool = e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode in [KEY_ESCAPE, KEY_E] \
		or e is InputEventJoypadButton and e.pressed and (e as InputEventJoypadButton).button_index in [JOY_BUTTON_B, JOY_BUTTON_START]
	if off:
		get_viewport().set_input_as_handled()
		if _armed != NONE:
			_armed = NONE
			_fill_opts()
		else:
			close()
		return
	# across from the list to what he's got, and back
	var f: Control = get_viewport().gui_get_focus_owner()
	var to: Control = null
	if e.is_action_pressed("ui_right") and (f == null or _slots.is_ancestor_of(f)):
		for b: Node in _opts.find_children("*", "Button", true, false):
			if to == null and b.has_meta("opt") and not str(b.get_meta("opt")).begins_with("casing:"):
				to = b
	elif e.is_action_pressed("ui_left") and (f == null or _opts.is_ancestor_of(f) and not str(f.get_meta("opt", "")).begins_with("casing:")):
		to = _mid_button()
		for b in _slots.get_children():
			if to == null and str(b.get_meta("slot", "")) == slot:
				to = b
	elif e.is_action_pressed("ui_left") and f and _mid.is_ancestor_of(f):
		for b in _slots.get_children():
			if str(b.get_meta("slot", "")) == slot:
				to = b
	elif e.is_action_pressed("ui_right") and f and _mid.is_ancestor_of(f):
		for b: Node in _opts.find_children("*", "Button", true, false):
			if to == null and b.has_meta("opt"):
				to = b
	if to:
		to.grab_focus()
		get_viewport().set_input_as_handled()


## "Straighten it", "New tube": the button under the picture, when there is one.
func _mid_button() -> Control:
	for b in _mid.get_children():
		if b is Button:
			return b
	return null


func _process(dt: float) -> void:
	_look_after()
	if not is_open or _bike == null:
		return
	if _talking():                                 # (the story's gone on: it has the floor)
		close()
		return
	_yaw += dt * 0.22
	_card_t = maxf(_card_t - dt, 0.0)
	_card.modulate.a = clampf(_card_t * 2.0, 0.0, 1.0)
	_card.visible = _card_t > 0.0
	var eye := _aim + Vector3(sin(_yaw), 0.30, cos(_yaw)) * _dist
	_cam.position = _cam.position.lerp(eye, 1.0 - exp(-dt * 6.0))
	_cam.look_at(_cam.position + (_aim - _cam.position).normalized(), Vector3.UP)


## In two on a day the story's nowhere near his shop (it's open, but that's a long push): once you're up again you've put the old one back on, with the life it had left.
func _look_after() -> void:
	var b := world.bike
	if b.is_crashed:
		_was_down = true
		return
	if not _was_down or b.damage == null:
		return
	_was_down = false
	if Career.running() and str(Career.flag("evan_at", "")) in ["stand", "counter", "bench"]:
		return
	for sl: String in (b.damage.s["broke"] as Dictionary).keys():
		b.damage.fit(sl, "", 0.55)
		world.foot.note("Old %s back on" % CareerParts.label(sl).to_lower(), 3.5)


# ------------------------------------------------------------------ what he does

## The price of an option now: what's asked, and whether it goes on the tab.
func terms(o: Dictionary, used := false) -> Dictionary:
	var c := Career.instance
	var cost := CareerParts.price(slot, o, used)
	var tab := false
	if cost > c.money and world.bike.damage.is_broke(slot):
		var least := 1 << 30
		for x: Dictionary in CareerParts.options(slot, _kind()):
			least = mini(least, CareerParts.price(slot, x))
			if x.has("used"):
				least = mini(least, CareerParts.price(slot, x, true))
		tab = c.money < least and cost == least
	return {"cost": cost, "tab": tab, "can": cost <= c.money or tab}


func buy(o: Dictionary, used := false) -> bool:
	var t := terms(o, used)
	if not t["can"] or not bike_here():
		return false
	_charge(int(t["cost"]), "Evan's shop: %s" % str(o["name"]), t["tab"])
	world.bike.damage.fit(slot, str(o["id"]), 0.35 if used else 0.0)
	_done("%s on." % str(o["name"]))
	_tell_fitted(str(o["name"]) + (", used" if used else ""))
	Career.event("part_bought", {"slot": slot, "id": o["id"], "used": used, "cost": t["cost"]})
	return true


## You've got it, and where it is: there's no box, he puts it straight on.
func _tell_fitted(what: String) -> void:
	_fitted.append("%s (%s)" % [what, CareerParts.label(slot).to_lower()])
	if _card == null:
		return
	for c in _card.get_children():
		_card.remove_child(c)
		c.queue_free()
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	_card.add_child(v)
	for l: Label in [UiStyle.heading("ON YOUR BIKE", 34), UiStyle.label(what, 19), UiStyle.label("Evan fitted it: %s" % CareerParts.label(slot).to_lower(), 15)]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(l)
	_card.modulate.a = 1.0
	_card.visible = true
	_card_t = 4.0


func _charge(cost: int, why: String, tab := false) -> void:
	if tab:
		Career.instance.earn(-cost, why)          # (below zero: he's written it down)
	else:
		Career.instance.pay(cost, why)


func straighten() -> void:
	if Career.instance.money < BEND or not bike_here():
		return
	_charge(BEND, "Evan's shop: straightening")
	world.bike.damage.straighten(slot)
	_done("Straight again.")


func new_tube() -> void:
	if Career.instance.money < TUBE or not bike_here():
		return
	_charge(TUBE, "Evan's shop: a tube")
	world.bike.damage.fix(slot)
	_done("Holding air.")


func new_hanger() -> void:
	if Career.instance.money < BEND or not bike_here():
		return
	_charge(BEND, "Evan's shop: a hanger")
	world.bike.damage.fix("hanger")
	_done("New hanger on.")


## Every crack there is, wherever it is.
func check_over() -> void:
	if Career.instance.money < CHECK or not bike_here():
		return
	_charge(CHECK, "Evan's shop: a look over")
	var d := world.bike.damage
	var found: Array[String] = []
	for sl: String in d.s["crack"]:
		if float(d.s["crack"][sl]) > 0.0:
			d.s["known"][sl] = true
			found.append(CareerParts.label(sl).to_lower())
	_checked = "Nothing cracked." if found.is_empty() else "Cracked: %s." % ", ".join(found)
	_done(_checked)


func _done(what: String) -> void:
	_armed = NONE
	_work.play()
	if Career.instance:
		Career.instance.save()
	if is_open:
		_say.text = what
		_fill_slots()
		_fill_opts()
		_fill_mid()
		_show(_trying)


func bike_here() -> bool:
	return world.bike.global_position.distance_to(global_position) < NEAR


func _kind() -> Dictionary:
	return BikeCatalog.at(maxi(world.bike.model, 0))


# ------------------------------------------------------------------ what state it's in

## A word for it and its colour; "" = nothing you'd notice.
func condition(sl: String) -> Array:
	var d := world.bike.damage
	if d.is_broke(sl):
		return ["snapped", CRACKED]
	if sl.begins_with("tire_") and str(d.s[sl]) == "flat":
		return ["flat", CRACKED]
	var crack := float((d.s["crack"] as Dictionary).get(sl, 0.0))
	if crack > 0.0 and (bool((d.s["known"] as Dictionary).get(sl, false)) or crack > 0.3 and not CareerParts.is_carbon(d.on(sl))):
		return ["cracked", CRACKED]
	if sl == "mech" and float(d.s["hanger"]) > 0.05:
		return ["hanger snapped" if float(d.s["hanger"]) >= 1.0 else "hanger bent", WORN]
	if str(CareerParts.slot(sl)[4]) == "break" and d.bend_of(sl) > 0.08:
		return ["bent", WORN]
	var t := float((d.s["tired"] as Dictionary).get(sl, 0.0))
	if sl == "pads":
		t = maxf(float(d.s["brake_f"]), float(d.s["brake_r"]))
	if t > 0.85:
		return ["worn out", CRACKED]
	if t > 0.5:
		return ["worn", WORN]
	return ["", Color.WHITE]


# ------------------------------------------------------------------ the screen

func _build() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 59                                 # (over the story's lines, under the phone's banners)
	add_child(_ui)
	_root = Control.new()
	_root.theme = UiStyle.theme()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(UiStyle.SOIL, 0.97)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(bg)
	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for m in ["left", "right"]:
		pad.add_theme_constant_override("margin_" + m, 34)
	for m in ["top", "bottom"]:
		pad.add_theme_constant_override("margin_" + m, 24)
	_root.add_child(pad)
	var all := VBoxContainer.new()
	all.add_theme_constant_override("separation", 14)
	pad.add_child(all)
	# ---- the head: whose it is, what you've got
	var head := HBoxContainer.new()
	all.add_child(head)
	head.add_child(UiStyle.heading("PARTS", 38))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(gap)
	_money = UiStyle.heading("", 30)
	head.add_child(_money)
	# ---- three columns
	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 22)
	all.add_child(cols)
	_slots = _column(cols, 296)
	var mid := VBoxContainer.new()
	mid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mid.add_theme_constant_override("separation", 10)
	cols.add_child(mid)
	var box := SubViewportContainer.new()
	box.stretch = true
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(box)
	_picture(box)
	var over := CenterContainer.new()              # (on the picture's top edge)
	over.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over.custom_minimum_size.y = 0
	mid.add_child(over)
	mid.move_child(over, 0)
	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st: StyleBox = UiStyle.pill(UiStyle.ACCENT)
	for side in [SIDE_LEFT, SIDE_RIGHT]:
		st.set_content_margin(side, 34)
	for side in [SIDE_TOP, SIDE_BOTTOM]:
		st.set_content_margin(side, 10)
	_card.add_theme_stylebox_override("panel", st)
	_card.visible = false
	over.add_child(_card)
	_mid = VBoxContainer.new()
	_mid.add_theme_constant_override("separation", 5)
	_mid.custom_minimum_size.y = 176
	mid.add_child(_mid)
	var right := VBoxContainer.new()
	right.custom_minimum_size.x = 436
	right.add_theme_constant_override("separation", 8)
	cols.add_child(right)
	_title = UiStyle.heading("", 24)
	right.add_child(_title)
	_opts = _column(right, 436)
	# ---- the foot
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 14)
	all.add_child(foot)
	foot.add_child(_button("Have Evan check it over  $%d" % CHECK, check_over))
	_say = UiStyle.label("", 17, UiStyle.MOSS)
	_say.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_say.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	foot.add_child(_say)
	foot.add_child(_button("Done", close, true))
	UiStyle.add_pointer(_root)


func _column(to: Control, wide: float) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.x = wide
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	to.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 3)
	sc.add_child(v)
	return v


func _button(text: String, what: Callable, dark := false) -> Button:
	var b := Button.new()
	b.text = text
	UiStyle.style_button(b, 17, dark)
	b.pressed.connect(what)
	return b


func _clear(v: Control) -> void:
	for c in v.get_children():
		v.remove_child(c)
		c.queue_free()


## A row you can press, with a line at each end of it and one under them.
func _row(left: String, right: String, under := "", right_col := UiStyle.TEXT, on := false) -> Button:
	var b := Button.new()
	UiStyle.style_button(b, 16)
	if on:
		b.add_theme_stylebox_override("normal", UiStyle.pill(UiStyle.ACCENT))
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 14
	v.offset_right = -12
	v.offset_top = 5
	v.offset_bottom = -4
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 1)
	b.add_child(v)
	var h := HBoxContainer.new()
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(h)
	var a := UiStyle.label(left, 16)
	a.add_theme_font_override("font", UiStyle.bold_font())
	a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	a.clip_text = true
	h.add_child(a)
	h.add_child(UiStyle.label(right, 15, right_col))
	b.custom_minimum_size.y = 30
	if under != "":
		var u := UiStyle.label(under, 14, UiStyle.DIM)
		u.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		u.custom_minimum_size.x = 390
		v.add_child(u)
		b.custom_minimum_size.y = 34 + 18 * ceilf(UiStyle.body_font().get_string_size(under, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x / 372.0)
	return b


func _fill_slots(focus := false) -> void:
	_money.text = ("-$%d" % -Career.instance.money) if Career.instance.money < 0 else "$%d" % Career.instance.money
	var had: Control = _root.get_viewport().gui_get_focus_owner()
	var in_here := focus or had != null and _slots.is_ancestor_of(had)
	_clear(_slots)
	var group := ""
	for r: Array in CareerParts.slots_of(_kind()):
		if r[2] != group:
			group = r[2]
			var g := UiStyle.label(group, 12, UiStyle.ACCENT_TEXT)
			g.custom_minimum_size.y = 24
			g.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			_slots.add_child(g)
		var c := condition(r[0])
		var b := _row(r[1], c[0], "", c[1], r[0] == slot)
		b.set_meta("slot", r[0])
		b.pressed.connect(func() -> void:
			pick(r[0])
			_fill_slots(true))
		_slots.add_child(b)
		if r[0] == slot and in_here:
			_focus.call_deferred(b)


## (Later in the frame, when it's laid out; it may have been made again by then.)
func _focus(b: Variant) -> void:
	if is_instance_valid(b) and (b as Control).is_inside_tree():
		(b as Control).grab_focus()


func pick(sl: String) -> void:
	slot = sl
	_armed = NONE
	_say.text = ""
	_title.text = CareerParts.label(sl).to_upper()
	var now := str((world.bike.damage.s["fit"] as Dictionary).get(sl, ""))
	if now.contains(":"):
		casing = now.get_slice(":", 1)
	_fill_opts()
	_fill_mid()
	_show(now)


static func _weight(kg: float) -> String:
	return "Same weight" if absf(kg) < 0.005 else "%s%d g" % ["+" if kg > 0.0 else "-", roundi(absf(kg) * 1000.0)]


static func _facts(o: Dictionary) -> String:
	var bits: Array[String] = []
	if str(o["mat"]) != "":
		bits.append(str(o["mat"]))
	if o["id"] != "":
		bits.append(_weight(float(o["kg"])))
	bits.append(str(o["why"]))
	return ". ".join(bits)


func _fill_opts() -> void:
	var had: Control = _root.get_viewport().gui_get_focus_owner()
	var at := str(had.get_meta("opt", "")) if had and _opts.is_ancestor_of(had) else ""
	_clear(_opts)
	var d := world.bike.damage
	var now := str((d.s["fit"] as Dictionary).get(slot, ""))
	if slot.begins_with("tire_"):
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		_opts.add_child(h)
		for c: Array in CareerParts.CASINGS:
			var cb := _button(c[1], func() -> void:
				casing = c[0]
				_armed = NONE
				_fill_opts())
			cb.tooltip_text = c[5]
			cb.set_meta("opt", "casing:" + str(c[0]))
			cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			if c[0] == casing:
				cb.add_theme_stylebox_override("normal", UiStyle.pill(UiStyle.ACCENT))
				_opts.add_child(_note("%s casing. %s" % [c[1], c[5]]))
			h.add_child(cb)
	for o: Dictionary in CareerParts.options(slot, _kind()):
		if slot.begins_with("tire_") and o["id"] != "":
			o = CareerParts.part(slot, "%s:%s" % [o["id"], casing])
		_offer(o, false, now)
		if o.has("used"):
			_offer(o, true, now)
	for b: Node in _opts.find_children("*", "Button", true, false):
		if at != "" and str(b.get_meta("opt", "")) == at:
			_focus.call_deferred(b)


func _note(t: String) -> Label:
	var l := UiStyle.label(t, 14, UiStyle.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _offer(o: Dictionary, used: bool, now: String) -> void:
	var t := terms(o, used)
	var key := str(o["id"]) + ("#used" if used else "")
	var on: bool = o["id"] == now and not used
	var right := "$%d" % int(t["cost"])
	var col := UiStyle.TEXT if t["can"] else Color(CRACKED, 0.85)
	if t["tab"]:
		right += " on the tab"
	if _armed == key:
		right = "Fit it for $%d?" % int(t["cost"])
		col = UiStyle.MOSS
	elif on:
		right = "on your bike   " + right
	var b := _row(str(o["name"]) + (", used" if used else ""), right, "Came off something. Some of its life is gone." if used else _facts(o), col, _armed == key)
	b.set_meta("opt", key)
	b.focus_entered.connect(func() -> void: _show(str(o["id"])))
	b.mouse_entered.connect(func() -> void: _show(str(o["id"])))
	b.pressed.connect(func() -> void:
		if not bike_here():
			_say.text = "Your bike isn't here."
		elif not terms(o, used)["can"]:
			_say.text = "Not enough money."
		elif _armed != key:
			_armed = key
			_say.text = ""
			_fill_opts()
		else:
			buy(o, used))
	_opts.add_child(b)


## What's on now, and what can be done about it without buying another.
func _fill_mid() -> void:
	_clear(_mid)
	var d := world.bike.damage
	var p := d.on(slot)
	var c := condition(slot)
	var h := HBoxContainer.new()
	_mid.add_child(h)
	var n := UiStyle.heading(str(p["name"]) + (", %s casing" % str(p["casing"]).to_lower() if p.has("casing") else ""), 20)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.clip_text = true
	h.add_child(n)
	h.add_child(UiStyle.label(c[0], 17, c[1]))
	_mid.add_child(_note(_facts(p)))
	match str(p["mat"]):
		CareerParts.ALLOY: _mid.add_child(_note("Aluminum bends where you can see it. Every bad landing takes some of its life, and in the end it cracks."))
		CareerParts.CARBON: _mid.add_child(_note("Carbon doesn't bend. A hard hit can crack it inside, where nothing shows. Listen for it."))
		CareerParts.STEEL: _mid.add_child(_note("Steel bends before it breaks, and it can be bent back."))
		CareerParts.PLASTIC: _mid.add_child(_note("Composite doesn't bend. A hard hit cracks it."))
	if d.can_straighten(slot) and d.bend_of(slot) > 0.08:
		_mid.add_child(_button("Straighten it  $%d" % BEND, straighten))
	if slot.begins_with("tire_") and str(d.s[slot]) == "flat" and not d.is_broke("rim_" + slot.right(1)):
		_mid.add_child(_button("New tube  $%d" % TUBE, new_tube))
	if slot == "mech" and float(d.s["hanger"]) > 0.05:
		_mid.add_child(_button("New hanger  $%d" % BEND, new_hanger))


# ------------------------------------------------------------------ the picture: your bike, with that part on

func _picture(box: Control) -> void:
	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_4X
	box.add_child(_vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#1a1511")
	var sky := Sky.new()
	var m := ProceduralSkyMaterial.new()
	m.sky_top_color = Color("#d9dde0")
	m.sky_horizon_color = Color("#8f8a82")
	m.ground_horizon_color = Color("#4a4038")
	m.ground_bottom_color = Color("#1c1713")
	sky.sky_material = m
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	_vp.add_child(we)
	for l: Array in [[Vector3(-48, 35, 0), 1.25, Color("#fff1dc")], [Vector3(-20, 200, 0), 0.55, Color("#cfe0ff")]]:
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = l[0]
		sun.light_energy = l[1]
		sun.light_color = l[2]
		_vp.add_child(sun)
	_bike = RemoteRider.new()
	_bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_vp.add_child(_bike)
	_bike._build_bike(maxi(world.bike.model, 0))
	_cam = Camera3D.new()
	_cam.fov = 38.0
	_cam.near = 0.02
	_vp.add_child(_cam)
	_cam.position = Vector3(1.8, 0.7, 1.8)
	_cam.make_current()


func _show(id: String) -> void:
	_trying = id
	if _bike == null:
		return
	var s := {"fit": (world.bike.damage.s["fit"] as Dictionary).duplicate()}
	if id == "":
		s["fit"].erase(slot)
	else:
		s["fit"][slot] = id
	var look := GarageLook.get_look().duplicate()
	for k: String in GarageLook.DEFAULT:
		if not look.has(k):
			look[k] = GarageLook.DEFAULT[k]
	look = CareerParts.dressed(look, s)
	var droop := world.bike.damage.droop if slot != "bar" or id == str((world.bike.damage.s["fit"] as Dictionary).get("bar", "")) else 0.0
	Bike.paint_tree(_bike._bike, look, _bike._paint, Bike.DROOPS if droop != 0.0 else [])
	Bike.droop_bars(_bike._paint, world.bike.rig, droop)
	_bike._paint_far_tyres(look)
	var rig := world.bike.rig
	var bb: Vector3 = rig["bb"]
	var grip: Vector3 = rig["grip"]
	var where: Array = {
		"frame": [bb.lerp(grip, 0.42), 2.1], "fork": [grip.lerp(rig["hub_front"], 0.55), 1.7], "shock": [bb + Vector3(0, 0.22, -0.02), 1.0],
		"headset": [grip + Vector3(0, -0.10, 0), 0.9], "bar": [grip, 1.35], "stem": [grip + Vector3(0, -0.04, 0), 0.8], "grips": [grip, 1.35],
		"saddle": [rig["saddle"], 1.0], "post": [(rig["saddle"] as Vector3) + Vector3(0, -0.14, 0), 1.1],
		"rim_f": [rig["hub_front"], 1.6], "tire_f": [rig["hub_front"], 1.6], "rim_r": [rig["hub_rear"], 1.6], "tire_r": [rig["hub_rear"], 1.6],
		"inside": [rig["hub_rear"], 1.6], "spokes": [rig["hub_rear"], 1.3], "hubs": [rig["hub_rear"], 0.8], "rotors": [rig["hub_front"], 0.8],
		"brakes": [grip, 1.1], "pads": [rig["hub_front"], 0.8], "cassette": [rig["hub_rear"], 0.8], "mech": [(rig["hub_rear"] as Vector3) + Vector3(0, -0.12, 0), 0.8],
	}.get(slot, [bb, 1.0])
	_aim = where[0]
	_dist = where[1]


## A ratchet, four quick pulls.
static func _ratchet() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 23
	var f := PackedFloat32Array()
	f.resize(27000)
	for pull in 3:
		for n in 9:
			var i0 := int((pull * 0.25 + n * 0.0165 * (1.0 + 0.03 * n)) * 32000.0)
			var a := 0.35 + 0.25 * sin(PI * n / 8.0)
			for i in 420:
				if i0 + i < f.size():
					var t := i / 32000.0
					f[i0 + i] += a * exp(-t * 420.0) * (sin(TAU * 2900.0 * t) * 0.6 + sin(TAU * 4700.0 * t) * 0.3 + rng.randf_range(-0.4, 0.4))
	return CareerWorld._wav(f)
