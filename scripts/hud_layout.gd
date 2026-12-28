class_name HudLayout
## Where the pieces of the riding HUD sit, how big they are, which are hidden, and the accent
## colour: what the player set up in the HUD editor (hud_editor.gd), kept in user://hud_layout.cfg.
##
## Each piece lives in a Slot. One nobody has moved stays where its own script puts it. A moved one
## is held by its nearest edge or corner (or the middle): `hold` says which point (0, 0.5 or 1 each
## way) and `off` how many pixels that point is from the same point of the window. So it keeps its
## place in any window, and a trick with a long name grows away from the edge it's near.

const FILE := "user://hud_layout.cfg"
const SMALLEST := 0.5
const BIGGEST := 2.0
const MARGIN := 8.0           # px: a moved piece keeps this far inside the window (its lettering has an edge)

## id, what the editor calls it, the point it's resized about where it starts out, and the setting
## that shows it (none: hidden here, in `hidden`).
const PARTS := [
	["cockpit", "Speed and dials", Vector2(0.5, 1.0), ""],
	["hints", "Key hints", Vector2(0.5, 1.0), "show_controls"],
	["drop", "Map and start", Vector2(0.0, 0.0), "show_start"],
	["tricks", "Tricks", Vector2(0.975, 0.4), "xp_popups"],
	["level", "Level up", Vector2(0.975, 0.24), ""],
	["crash", "Crash", Vector2(0.5, 0.0), ""],
	["clock", "Race clock", Vector2(0.5, 0.0), ""],
	["combo", "Combo score", Vector2(0.5, 0.0), "combo_scoring"],
	["music", "Music", Vector2(0.0, 0.0), "np_card"],
	["online", "Online", Vector2(1.0, 0.0), ""],
	["chat", "Chat", Vector2(0.0, 1.0), ""],
]

## The accents to pick from. All dark enough for the cream lettering that goes on them.
const COLOURS := [["Red", "#d2343f"], ["Moss", "#5b7f2b"], ["Teal", "#1b7f78"], ["Blue", "#2f72b8"],
	["Violet", "#7a55c4"], ["Slate", "#5d6c7b"]]

static var places := {}        # id -> {"hold": Vector2, "off": Vector2}
static var sizes := {}         # id -> 0.5..2
static var hidden := {}        # id -> true
static var editing := false    # the editor's open: every piece shows something (its owner's layout_preview)
static var picked := ""        # (editing) the one selected: shows, faintly, even when it's off
static var off := {}           # (editing) the ones their setting turns off
static var _slots := {}        # id -> Slot
static var _loaded := false


static func part(id: String) -> Array:
	for p: Array in PARTS:
		if p[0] == id:
			return p
	return []


static func moved(id: String) -> bool:
	ensure()
	return places.has(id)


static func size_of(id: String) -> float:
	ensure()
	return float(sizes.get(id, 1.0))


## `corner` moved so a piece this big is in the window.
static func inside(corner: Vector2, piece: Vector2, win: Vector2) -> Vector2:
	var most := win - piece - Vector2.ONE * MARGIN
	return corner.min(most).max(Vector2.ONE * MARGIN).min((win - piece).max(Vector2.ZERO))


## Which side the piece's lettering lines up on: the side of the screen it's on.
static func side(id: String) -> HorizontalAlignment:
	ensure()
	var x: float = (places[id].hold if places.has(id) else part(id)[2] as Vector2).x
	return HORIZONTAL_ALIGNMENT_LEFT if x < 0.3 else (HORIZONTAL_ALIGNMENT_RIGHT if x > 0.7 else HORIZONTAL_ALIGNMENT_CENTER)


## The box round the lettering of `labels` in `c`, a column wider than they are (`least`: at least this wide).
static func text_rect(id: String, c: Control, labels: Array, least := 0.0) -> Rect2:
	var w := least
	for l: Label in labels:
		if l.text != "":
			w = maxf(w, l.get_theme_font("font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x + 4.0)
	w = minf(w, c.size.x)
	var spare := c.size.x - w
	var at := side(id)
	return Rect2(c.position + Vector2(0.0 if at == HORIZONTAL_ALIGNMENT_LEFT else (spare if at == HORIZONTAL_ALIGNMENT_RIGHT else spare * 0.5), 0.0),
		Vector2(w, c.size.y))


static func slot(id: String) -> Slot:
	var s = _slots.get(id)
	return s if is_instance_valid(s) else null


## A new slot for piece `id`, under `parent`: put the piece in it. `measure` gives the piece's box in
## the slot's own coordinates, for one that isn't a single control in the slot.
static func make(id: String, parent: Node, measure := Callable()) -> Slot:
	ensure()
	var s := Slot.new()
	s.id = id
	s.measure = measure
	_slots[id] = s
	parent.add_child(s)
	return s


static func place_all() -> void:
	for id: String in _slots:
		var s := slot(id)
		if s:
			s.place()


# ------------------------------------------------------------------ keeping it

static func ensure() -> void:
	if not _loaded:
		_loaded = true
		restore(_read())


static func _read() -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load(FILE) != OK:
		return {}
	return {"places": cf.get_value("hud", "places", {}), "sizes": cf.get_value("hud", "sizes", {}),
		"hidden": cf.get_value("hud", "hidden", {})}


static func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("hud", "places", places)
	cf.set_value("hud", "sizes", sizes)
	cf.set_value("hud", "hidden", hidden)
	cf.set_value("hud", "accent", UiStyle.ACCENT.to_html(false))
	cf.save(FILE)


## The layout as it stands (undo keeps these).
static func snapshot() -> Dictionary:
	return {"places": places.duplicate(true), "sizes": sizes.duplicate(), "hidden": hidden.duplicate()}


## Back to a snapshot, or what the file said: anything that isn't a piece or a sane number is dropped.
static func restore(d: Dictionary) -> void:
	places = {}
	sizes = {}
	hidden = {}
	for p: Array in PARTS:
		var id: String = p[0]
		var at = (d.get("places", {}) as Dictionary).get(id) if d.get("places") is Dictionary else null
		if at is Dictionary and at.get("hold") is Vector2 and at.get("off") is Vector2 and (at.off as Vector2).is_finite():
			places[id] = {"hold": (at.hold as Vector2).clamp(Vector2.ZERO, Vector2.ONE).snapped(Vector2(0.5, 0.5)), "off": at.off}
		var k = (d.get("sizes", {}) as Dictionary).get(id) if d.get("sizes") is Dictionary else null
		if (k is float or k is int) and is_finite(k) and not is_equal_approx(k, 1.0):
			sizes[id] = clampf(k, SMALLEST, BIGGEST)
		if d.get("hidden") is Dictionary and (d.hidden as Dictionary).get(id) is bool and d.hidden[id]:
			hidden[id] = true


## One piece of the HUD: the size of the window, shifted and scaled to put what's in it in its place.
class Slot extends Control:
	var id := ""
	var measure := Callable()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		process_mode = Node.PROCESS_MODE_ALWAYS
		get_viewport().size_changed.connect(place)
		place()

	func _process(_delta: float) -> void:
		if HudLayout.places.has(id):       # (what's in it changes size: a trick's name, chat lines)
			place()

	## The piece's box, in here.
	func box() -> Rect2:
		if measure.is_valid():
			return measure.call()
		var c := get_child(0) as Control
		return Rect2(c.position, c.size)

	## The piece's box on the screen.
	func on_screen() -> Rect2:
		var r := box()
		return Rect2(position + r.position * scale, r.size * scale)

	func place() -> void:
		var win := get_viewport_rect().size
		var k := HudLayout.size_of(id)
		size = win
		scale = Vector2(k, k)
		var gone: bool = HudLayout.hidden.has(id) or HudLayout.editing and HudLayout.off.has(id)
		visible = not gone or HudLayout.editing and HudLayout.picked == id
		modulate.a = 0.45 if gone else 1.0
		if get_child_count() == 0:         # (still being built)
			return
		var at: Dictionary = HudLayout.places.get(id, {})
		if at.is_empty():
			position = (HudLayout.part(id)[2] as Vector2) * win * (1.0 - k)
			return
		var r := box()
		var hold: Vector2 = at.hold
		var corner := win * hold + (at.off as Vector2) - r.size * hold * k      # its top left
		position = HudLayout.inside(corner, r.size * k, win) - r.position * k
