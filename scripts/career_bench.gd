class_name CareerBench
extends Node
## "Work at the stand" at Evan's, any time he's open: a list with two sides. On the left the bikes that are
## waiting and what they pay (CareerWork; CareerRepair.hire). On the right your own: what's wrong with it
## that you'd notice and what each one costs (CareerRepair.own); it has to be in here with you. What can't
## be put right by hand says so, and the red binder sells the part.

const TUBE := 9

var r: CareerRepair
var is_open := false
var _ui: CanvasLayer
var _list: Array = []


func _init(at: CareerRepair) -> void:
	r = at
	name = "CareerBench"


func _ready() -> void:
	r.world.add_use({"at": r.shop.transform * (CareerRepair.STAND * Vector3(1, 0, 1) + Vector3(0.1, 1.0, 0.3)), "label": "Work at the stand", "use": "bench",
		"near": 1.9, "when": _can_open, "first": 0.9})
	if not r.world.foot.used.is_connected(_on_used):
		r.world.foot.used.connect(_on_used)


func _on_used(what: String) -> void:
	if what == "bench" and _can_open():
		open()


func near() -> bool:
	return (r.shop.transform.affine_inverse() * r.world.bike.global_position).distance_to(CareerRepair.STAND * Vector3(1, 0, 1)) < 3.2


func _can_open() -> bool:
	var w := r.world
	if is_open or r.busy or r._ending or not r.s.is_empty() or w.bike.damage == null or not w.shop.is_open() or w.busy() or w.panel_open() or talking():
		return false
	return not str((Career.flag("cast", {}) as Dictionary).get("nora", "")) in ["counter", "pay", "stand"]      # (she's come in: that first)


func talking() -> bool:
	return r.world._talk != null and (r.world._talk.get("_box") as Control).visible


## [{job, wheel, name, what, cost, for, no}]
static func problems(d: BikeDamage) -> Array:
	var out := []
	for w: String in ["r", "f"]:
		var end := "Back" if w == "r" else "Front"
		var rim := absf(float(d.s["rim_" + w]))
		var gone := d.is_broke("rim_" + w) or rim >= 0.85
		if gone:
			out.append({"job": "true", "wheel": w, "name": end + " wheel", "what": "Folded.", "cost": 0, "no": "Past truing. It needs a new rim."})
			continue
		if str(d.s["tire_" + w]) == "flat":
			out.append({"job": "flat", "wheel": w, "name": end + " tire", "what": "Flat.", "cost": TUBE, "for": "a tube"})
		if rim >= 0.05:
			var p := {"job": "true", "wheel": w, "name": end + " wheel", "what": "A bit out of true." if rim < 0.3 else "Well out of true. It rubs.", "cost": 0}
			if CareerParts.is_carbon(d.on("rim_" + w)):
				p["no"] = "Carbon doesn't bend back. It needs a new rim."
			out.append(p)
	for job: String in CareerFix.JOBS:
		if ResourceLoader.exists(CareerFix.FILE % job):
			for p: Dictionary in load(CareerFix.FILE % job).problems(d):
				p["job"] = job
				out.append(p)
	return out


## No money: a tube goes on the tab (you'd never get home). Anything else waits.
static func on_tab(p: Dictionary) -> bool:
	return int(p.get("cost", 0)) > Career.instance.money and str(p["job"]) == "flat"


static func can(p: Dictionary) -> bool:
	return not p.has("no") and (int(p.get("cost", 0)) <= Career.instance.money or on_tab(p))


# ------------------------------------------------------------------ the list

func open() -> void:
	is_open = true
	r.world.foot.locked = true
	_list = problems(r.world.bike.damage)
	_ui = CanvasLayer.new()
	_ui.layer = 59
	add_child(_ui)
	var root := Control.new()
	root.theme = UiStyle.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(root)
	var dark := ColorRect.new()
	dark.color = Color(UiStyle.SOIL, 0.55)
	dark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dark)
	var mid := CenterContainer.new()
	mid.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(mid)
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", UiStyle.panel())
	mid.add_child(box)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	box.add_child(v)
	var two := HBoxContainer.new()
	two.add_theme_constant_override("separation", 28)
	v.add_child(two)
	var left := _side(two, "WORK")
	var first: Button = null
	for j: Dictionary in CareerWork.waiting():
		var b: Button = r.world.parts._row(CareerWork.title(j), "+$%d" % CareerWork.pay(j), CareerWork.whose(j), UiStyle.ORANGE)
		b.set_meta("work", j)
		b.pressed.connect(take.bind(j))
		left.add_child(b)
		if first == null:
			first = b
	var m := Career.instance.money
	var right := _side(two, "YOUR BIKE", ("-$%d" % -m) if m < 0 else "$%d" % m)
	if not near():
		right.add_child(_line("It's not here. Push it over to the stand and it can go up too."))
		_list = []
	elif _list.is_empty():
		right.add_child(_line("Nothing wrong with it."))
	for p: Dictionary in _list:
		var cost := int(p.get("cost", 0))
		var price := "" if p.has("no") else "free" if cost == 0 else "$%d on the tab" % cost if on_tab(p) else "$%d" % cost
		var b: Button = r.world.parts._row(p["name"], price, str(p["what"]) + (" " + str(p["no"]) if p.has("no") else "" if can(p) else " Not enough money."),
			UiStyle.TEXT if can(p) else CareerPartsShop.CRACKED)
		b.set_meta("job", p)
		b.pressed.connect(pick.bind(p))
		b.disabled = not can(p)
		if b.disabled:
			b.focus_mode = Control.FOCUS_NONE
		right.add_child(b)
	var off := Button.new()
	off.text = "Leave it"
	UiStyle.style_button(off, 17)
	off.pressed.connect(close)
	v.add_child(off)
	(first if first else off).grab_focus()


## One side of it: a heading, and a list under it that scrolls when there's a lot wrong.
func _side(to: Container, title: String, extra := "") -> VBoxContainer:
	var v := VBoxContainer.new()
	v.custom_minimum_size.x = 430
	v.add_theme_constant_override("separation", 8)
	to.add_child(v)
	var h := HBoxContainer.new()
	v.add_child(h)
	var t := UiStyle.heading(title, 28)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	if extra != "":
		h.add_child(UiStyle.label(extra, 18))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 330
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	v.add_child(sc)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 8)
	sc.add_child(rows)
	return rows


func _line(t: String) -> Label:
	var l := UiStyle.label(t, 16, UiStyle.DIM)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 400
	return l


func close() -> void:
	if not is_open:
		return
	is_open = false
	r.world.foot.locked = false
	_ui.queue_free()
	_ui = null


func pick(p: Dictionary) -> void:
	if not is_open or not can(p):
		return
	close()
	r.own(p)


func take(j: Dictionary) -> void:
	if not is_open:
		return
	close()
	r.hire(j)


func _process(_dt: float) -> void:
	if is_open and talking():                       # (the story's gone on)
		close()


func _input(e: InputEvent) -> void:
	if not is_open or get_tree().paused:
		return
	if e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_ESCAPE \
			or e is InputEventJoypadButton and e.pressed and (e as InputEventJoypadButton).button_index in [JOY_BUTTON_B, JOY_BUTTON_START]:
		get_viewport().set_input_as_handled()
		close()
