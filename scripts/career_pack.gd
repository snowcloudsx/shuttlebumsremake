extends Node3D
## What's in your pack, and fixing your own bike with it out on the trail (chapter 2 on; the user's notes,
## "Repair or replace": on the trail from your pack, the rest at the shop).
##
##   a flat         a tube and a pump                  a snapped chain    a quick link
##   bent hanger    your hands (it might snap)         bent bars          a tree
##
## You buy it from the box on Evan's counter. It's in the story's flag "pack": {tube, pump, link}, saved.
## Get off, stand at the bike, "Fix it here": a list of what's wrong that you can do something about. The
## doing of it is career_pack_hands.gd (CareerRepair, laid out round the bike instead of in the shop) and
## career_pack_chain.gd / _hanger.gd / _bars.gd (each a CareerFix).
## None of it's there until the story's own flat is behind you (Evan has wiped the board): that one's his.
## No class_name on these files: a game that's already imported finds them all the same.
## Tests: career_pack_check.gd.

const Hands := preload("res://scripts/career_pack_hands.gd")

const AT := Vector3(-4.02, 1.04, 0.22)           # the box on the counter (shop space)
## id, name, price, how many fit, what for
const ITEMS := [
	["tube", "Spare tube", 9, 2, "For a flat, front or back."],
	["pump", "Mini pump", 22, 1, "You need it with the tube. You keep it."],
	["link", "Quick link", 4, 2, "Puts a snapped chain back together."],
]
const TREE := 2.6                  # m from the bike a trunk may be

var world: CareerWorld
var hands: Hands
var _box_n: Node3D
var is_open := false
var _ui: CanvasLayer
var _box: VBoxContainer
var _here := {}                    # the thing to use at the bike (its `at` goes with it)
var _list: Array = []
var _look_t := 0.0
var _told := {}                    # what you've been told about this time out
var _was_afoot := false


static func create(w: CareerWorld) -> Node3D:
	var p := new()
	p.name = "CareerPack"
	p.world = w
	return p


func _ready() -> void:
	hands = Hands.new(world.shop)
	hands.pack = self
	add_child(hands)
	_build_box()
	world.add_use({"at": world.shop.global_transform * AT, "label": "Stock your pack", "use": "pack", "near": 1.7, "when": _can_shop, "first": 0.3})
	_here = {"at": Vector3.ZERO, "label": "Fix it here", "use": "fix_here", "near": CareerFoot.BIKE_REACH, "when": _can_fix, "first": 1.3}
	world.add_use(_here)
	world.foot.used.connect(func(what: String) -> void:
		if what == "pack" and _can_shop():
			_open_shop()
		elif what == "fix_here" and _can_fix():
			_open_list())
	if OS.get_cmdline_user_args().has("--pack-check"):
		var chk: Node = load("res://scripts/career_pack_check.gd").new()
		chk.set("r", hands)
		chk.set("pack", self)
		add_child(chk)


# ------------------------------------------------------------------ what you've got

static func has(id: String) -> int:
	return int((Career.flag("pack", {}) as Dictionary).get(id, 0))


static func put(id: String, n: int) -> void:
	if Career.instance == null:
		return
	var p: Dictionary = (Career.flag("pack", {}) as Dictionary).duplicate()
	p[id] = maxi(int(p.get(id, 0)) + n, 0)
	Career.set_flag("pack", p)


## What a job takes out of it.
static func spend(job: String) -> void:
	match job:
		"flat": put("tube", -1)
		"chain": put("link", -1)


# ------------------------------------------------------------------ what's wrong that you can do out here

## [{job, wheel, name, what, [no: why not now]}]
func problems() -> Array:
	var out := []
	var d := world.bike.damage
	if d == null:
		return out
	for w: String in ["r", "f"]:
		if str(d.s["tire_" + w]) != "flat" or d.is_broke("rim_" + w) or absf(float(d.s["rim_" + w])) >= 0.85:
			continue
		var p := {"job": "flat", "wheel": w, "name": "Back tire" if w == "r" else "Front tire", "what": "Flat."}
		if has("tube") < 1 or has("pump") < 1:
			p["no"] = "You need a tube and a pump." if has("tube") + has("pump") == 0 else "You need a tube." if has("tube") < 1 else "You need a pump."
		out.append(p)
	if d.is_broke("chain") and not d.is_broke("cranks"):
		var p := {"job": "chain", "wheel": "r", "name": "Chain", "what": "Snapped."}
		if has("link") < 1:
			p["no"] = "You need a quick link."
		out.append(p)
	var h := float(d.s["hanger"])
	if h >= BikeDamage.SKIP and h < 1.0:
		out.append({"job": "hanger", "wheel": "r", "name": "Derailleur hanger", "what": "Bent. Go easy: it can snap."})
	if d.bend_of("bar") >= 0.12 and not d.is_broke("bar") and d.can_straighten("bar"):
		var p := {"job": "bars", "wheel": "r", "name": "Handlebar", "what": "Bent. A tree will do."}
		if tree().is_empty():
			p["no"] = "Push the bike up to a tree."
		out.append(p)
	return out


## The nearest trunk to the bike: {at: its middle on the ground, r}. {}: none near enough.
func tree() -> Dictionary:
	var b := world.bike.global_position
	var disc := CylinderShape3D.new()              # (at the height of the bars. The ground's a thousand triangles: not that)
	disc.radius = TREE
	disc.height = 0.2
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = disc
	q.transform = Transform3D(Basis(), b + Vector3.UP * 0.6)
	q.collision_mask = 1
	q.exclude = [world.bike.get_rid(), world.main.terrain.get_rid()]
	var best := {}
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(q, 64):
		# (the trunks are straight in the physics server, CareerTrees._trunks: nothing in the scene has them)
		if hit["collider"] != null:
			continue
		var sh := PhysicsServer3D.body_get_shape(hit["rid"], hit["shape"])
		if PhysicsServer3D.shape_get_type(sh) != PhysicsServer3D.SHAPE_CYLINDER:
			continue
		var at := PhysicsServer3D.body_get_shape_transform(hit["rid"], hit["shape"]).origin
		var d := Vector2(at.x - b.x, at.z - b.z).length()
		if best.is_empty() or d < float(best["d"]):
			best = {"d": d, "at": Vector3(at.x, at.y - 1.9, at.z), "r": float(PhysicsServer3D.shape_get_data(sh)["radius"])}
	return best


func _free() -> bool:
	return not is_open and open_yet() and not world.busy() and not world.opening() and not world.panel_open() \
		and not hands.busy and not world.shop.repair.busy and not _talking()


## Chapter 2, and Evan's done with the flat the story gives you.
func open_yet() -> bool:
	return Career.instance != null and world.bike.damage != null and str(Career.flag("board_lol", "")) == "wiped"


func _talking() -> bool:
	return world._talk != null and (world._talk.get("_box") as Control).visible


func _can_shop() -> bool:
	return _free() and world.shop.is_open()


## Out on the trail, and something you can do now. (In the shop there's the stand.)
func _can_fix() -> bool:
	if world.foot.bike_held or not _free() or _in_shop():
		return false
	for p: Dictionary in _list:
		if not p.has("no"):
			return true
	return false


func _in_shop() -> bool:
	return world.bike.global_position.distance_to(world.shop.global_position) < 9.0


func _process(dt: float) -> void:
	_box_n.visible = open_yet()
	if is_open and _talking():                      # (the story's gone on: it has the floor)
		close()
	if not world.foot.active:
		_was_afoot = false
		return
	_here["at"] = world.bike.global_position + Vector3.UP * 0.4
	_look_t -= dt
	if _look_t <= 0.0:
		_look_t = 0.3
		_list = problems()
		if not _was_afoot and _free() and not _in_shop():
			_was_afoot = true
			_tell()


## Just off the bike, and what's wrong needs something you haven't got: once each.
func _tell() -> void:
	for p: Dictionary in _list:
		if not p.has("no"):
			return
	for p: Dictionary in _list:
		if _told.has(p["job"]):
			continue
		_told[p["job"]] = true
		world.foot.note({"flat": "A tube and a pump in your pack would fix this. Evan has both.", "chain": "A quick link in your pack would fix this. Evan has them.",
			"bars": "Bent bars. Push it up to a tree and you can bend them back."}[p["job"]], 6.0)
		return


# ------------------------------------------------------------------ the two lists

func _open(title: String, under: String) -> void:
	is_open = true
	world.foot.locked = true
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
	_box = VBoxContainer.new()
	_box.custom_minimum_size.x = 470
	_box.add_theme_constant_override("separation", 8)
	box.add_child(_box)
	_box.add_child(UiStyle.heading(title, 30))
	if under != "":
		_box.add_child(UiStyle.label(under, 17, UiStyle.DIM))
	UiStyle.add_pointer(root)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE


func close() -> void:
	if not is_open:
		return
	is_open = false
	world.foot.locked = false
	_ui.queue_free()
	_ui = null
	_look_t = 0.0


func _plain(text: String, what: Callable) -> Button:
	var b := Button.new()
	b.text = text
	UiStyle.style_button(b, 17)
	b.pressed.connect(what)
	_box.add_child(b)
	return b


func _open_list() -> void:
	GarageLook.home_bike(world.bike)
	_list = problems()
	_open("FIX IT HERE", "")
	var first: Button = null
	for p: Dictionary in _list:
		var takes: String = {"flat": "uses a tube", "chain": "uses a quick link"}.get(p["job"], "")
		var b: Button = world.parts._row(p["name"], "" if p.has("no") else takes, str(p["what"]) + (" " + str(p["no"]) if p.has("no") else ""),
			CareerPartsShop.CRACKED if p.has("no") else UiStyle.DIM)
		b.set_meta("job", p)
		b.disabled = p.has("no")
		if b.disabled:
			b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(pick.bind(p))
		_box.add_child(b)
		if first == null and not b.disabled:
			first = b
	var ride := _plain("Ride it like this", func() -> void:
		close()
		world.foot.get_on())
	_plain("Leave it", close)
	(first if first else ride).grab_focus()


func pick(p: Dictionary) -> void:
	if p.has("no"):
		return
	close()
	hands.trail(p)


func _open_shop(at := 0) -> void:
	_open("YOUR PACK", "You have $%d" % Career.instance.money)
	var rows := []
	for i in ITEMS.size():
		var it: Array = ITEMS[i]
		var n := has(it[0])
		var full := n >= int(it[3])
		var poor := Career.instance.money < int(it[2])
		var b: Button = world.parts._row(it[1], "got it" if full and int(it[3]) == 1 else "%d of %d" % [n, it[3]] if full else "$%d" % it[2],
			str(it[4]) + (" You have %d." % n if n > 0 and int(it[3]) > 1 else "") + (" Not enough money." if poor and not full else ""), UiStyle.MOSS if full else CareerPartsShop.CRACKED if poor else UiStyle.TEXT)
		b.set_meta("item", it[0])
		b.pressed.connect(buy.bind(i))
		_box.add_child(b)
		rows.append(b)
	_plain("Done", close)
	(rows[at] as Button).grab_focus()


func buy(i: int) -> bool:
	var it: Array = ITEMS[i]
	if has(it[0]) >= int(it[3]) or Career.instance.money < int(it[2]):
		return false
	Career.instance.pay(int(it[2]), "Evan's shop: a %s" % str(it[1]).to_lower())
	put(it[0], 1)
	hands._play_here("snick")
	Career.instance.save()
	Career.event("pack_bought", {"item": it[0]})
	world.foot.note("%s: in your pack." % it[1], 3.0)
	if is_open:
		close()
		_open_shop(i)
	return true


func _input(e: InputEvent) -> void:
	if not is_open or get_tree().paused:
		return
	if e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_ESCAPE \
			or e is InputEventJoypadButton and e.pressed and (e as InputEventJoypadButton).button_index in [JOY_BUTTON_B, JOY_BUTTON_START]:
		get_viewport().set_input_as_handled()
		close()


## A cardboard box on the counter with its flaps out: tubes rolled up in it, a few pumps on end, little bags.
func _build_box() -> void:
	var n := Node3D.new()
	_box_n = n
	add_child(n)
	n.global_transform = world.shop.global_transform * Transform3D(Basis(Vector3.UP, 0.16), AT)
	var k := CareerKit.new()
	var card := Color("#a98558")
	for s: Array in [[Vector3(0, 0.055, -0.115), Vector3(0.34, 0.11, 0.005)], [Vector3(0, 0.055, 0.115), Vector3(0.34, 0.11, 0.005)],
			[Vector3(-0.17, 0.055, 0), Vector3(0.005, 0.11, 0.235)], [Vector3(0.17, 0.055, 0), Vector3(0.005, 0.11, 0.235)], [Vector3(0, 0.004, 0), Vector3(0.34, 0.006, 0.23)]]:
		k.bar("in_paint", card, s[0], s[1])
	k.bar("in_paint", card.lightened(0.1), Vector3(0, 0.103, -0.150), Vector3(0.33, 0.004, 0.075), Basis(Vector3.RIGHT, -0.35))
	for i in 4:                                   # tubes, rolled
		var p := Vector3(-0.115 + 0.075 * (i % 2), 0.058 + 0.006 * i, -0.055 + 0.105 * (i / 2))
		for q in 3:
			k.ring("in_paint", Color("#1b1b1d"), p + Vector3(0, 0.012 * q, 0), Vector3(0.1, 1, 0.1 * (i - 1.5)), 0.034 - 0.003 * q, 0.009, 16, 6)
	for i in 3:                                   # pumps
		var p := Vector3(0.045 + 0.030 * i, 0.01, -0.06 + 0.012 * i)
		k.rod("in_paint", Color("#2b2e33"), p, p + Vector3(0.012, 0.165, 0.0), 0.011, 12)
		k.rod("in_paint", Color("#b8bdbf"), p + Vector3(0.012, 0.165, 0), p + Vector3(0.013, 0.180, 0), 0.0125, 12)
	for i in 5:                                   # quick links in little bags
		k.bar("in_paint", Color("#cfd3cc"), Vector3(0.085 + 0.012 * (i % 3), 0.02 + 0.012 * i, 0.055), Vector3(0.060, 0.002, 0.075), Basis(Vector3.UP, 0.4 * i))
		k.bar("in_paint", Color("#c79a2e"), Vector3(0.085 + 0.012 * (i % 3), 0.0225 + 0.012 * i, 0.055), Vector3(0.016, 0.003, 0.007), Basis(Vector3.UP, 0.4 * i + 0.3))
	k.finish(n, "PackBox", Transform3D.IDENTITY, 25.0)
