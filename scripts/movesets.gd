class_name Movesets
extends RefCounted
## Movesets: how the rider moves. One moveset is every body position (BodyPoses: stance, whips,
## tables, carving, landing), the way the body follows the bike (STYLE) and how each button trick
## looks (TRICK). The player keeps up to MAX of their own, switches between them in Garage > Moves
## and can share them (kind "moveset" on the community server).
##
## The one in use is always one of the player's own: the styles the game comes with and other
## people's are copied in, so changing one never touches the original and nothing gets lost.
## Which trick is on which button isn't part of a moveset (that's the player's controls).

const PATH := "user://movesets.cfg"
const VERSION := 1
const MAX := 24

## name -> [min, max, default, label, hint]
const STYLE := {
	"loose": [0.7, 1.5, 1.0, "Looseness", "How much the body trails behind the bike. Low: tight and quick. High: loose, the bike moves around under you."],
	"snap": [0.5, 1.8, 1.0, "Snap", "How fast you move from one position to the next."],
	"sway": [0.0, 2.0, 1.0, "Movement", "The small weight shifts while you ride along and pedal."],
	"side": [-1.0, 1.0, -1.0, "Trick side", "Which way tricks go when you aren't steering."],
}
const TRICK := {
	"speed": [0.75, 1.35, 1.0, "Speed", "How quick it is. Slower looks better but needs more air."],
	"stretch": [0.55, 1.08, 1.0, "Stretch", "How far it's pushed out."],
	"tilt": [-25.0, 25.0, 0.0, "Body angle", "Sit up or fold down through it."],
}

## The styles the game comes with: [name, what it is, style, tricks, poses (differences from stock)].
const STOCK := [
	["Standard", "The way Loam rides out of the box.", {}, {}, {}],
	["Steezy", "Loose and low. Whips hang out, tricks are stretched.", {"loose": 1.3, "snap": 0.75, "sway": 1.5},
		{"superman": {"speed": 0.85, "stretch": 1.08}, "seatgrab": {"speed": 0.85, "stretch": 1.08},
			"nacnac": {"speed": 0.85, "stretch": 1.08}, "tailwhip": {"speed": 0.9, "stretch": 1.08}},
		{"neutral": {"chest": -20.0, "lower": 0.05, "fwd": 0.17, "knee_out_l": 26.0, "knee_out_r": 26.0},
			"air": {"chest": -40.0, "lower": 0.14, "fwd": 0.16, "knee_out_l": 30.0, "knee_out_r": 30.0},
			"whip_left": {"lay_over": 46.0, "hip_twist": 40.0, "hang": 0.25, "lower": 0.32, "head_turn": 14.0},
			"whip_right": {"lay_over": 46.0, "hip_twist": -40.0, "hang": -0.25, "lower": 0.32, "head_turn": -14.0},
			"tuck": {"lower": 0.24, "fwd": 0.05}}],
	["Race", "Low, tight and quick. Everything close to the bike.", {"loose": 0.8, "snap": 1.4, "sway": 0.6},
		{"barspin": {"speed": 1.15}, "tailwhip": {"speed": 1.15}, "superman": {"speed": 1.2, "stretch": 0.85}},
		{"neutral": {"chest": -30.0, "lower": 0.08, "fwd": 0.10, "elbow_out_l": 58.0, "elbow_out_r": 58.0},
			"air": {"chest": -44.0, "lower": 0.16, "fwd": 0.10, "elbow_out_l": 54.0, "elbow_out_r": 54.0},
			"whip_left": {"lay_over": 32.0, "lower": 0.32}, "whip_right": {"lay_over": 32.0, "lower": 0.32},
			"tuck": {"lower": 0.28, "fwd": 0.02}, "carve_left": {"chest": -42.0}, "carve_right": {"chest": -42.0}}],
	["Dirt jumper", "Stood up and relaxed, knees in, big clean tricks.", {"loose": 1.1, "snap": 0.9, "sway": 1.2},
		{"barspin": {"stretch": 1.08, "tilt": -6.0}, "tailwhip": {"stretch": 1.08, "tilt": -8.0}},
		{"neutral": {"chest": 2.0, "fwd": 0.10, "elbow_out_l": 30.0, "elbow_out_r": 30.0, "knee_out_l": 6.0, "knee_out_r": 6.0},
			"air": {"chest": -10.0, "fwd": 0.08, "lower": 0.10, "elbow_out_l": 28.0, "elbow_out_r": 28.0, "knee_out_l": 10.0, "knee_out_r": 10.0}}],
]

static var style := {}                 # STYLE values now
static var tricks := {}                # trick id -> {TRICK values that differ}
static var sets: Array[Dictionary] = []    # the player's own: {name, style, tricks, poses, whips, by}
static var active := 0
static var _loaded := false
static var _busy := false


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(PATH) == OK:
		for d: Variant in cf.get_value("movesets", "sets", []):
			if d is Dictionary:
				sets.append(clean(d))
		active = clampi(int(cf.get_value("movesets", "active", 0)), 0, maxi(sets.size() - 1, 0))
	if sets.is_empty():
		# first time: the body positions the player already had become their first moveset
		sets.append(clean({"name": "My moveset", "poses": BodyPoses.export_values(), "whips": BodyPoses.use_whips_in_air}))
		active = 0
		_put_on(sets[0])
		save()
	else:
		_put_on(sets[active])


static func current() -> Dictionary:
	ensure_loaded()
	return sets[active]


static func style_value(key: String) -> float:
	ensure_loaded()
	return float(style.get(key, STYLE[key][2]))


static func set_style(key: String, v: float) -> void:
	ensure_loaded()
	style[key] = clampf(v, STYLE[key][0], STYLE[key][1])
	capture()


## {speed, stretch, tilt} for one trick.
static func trick_look(id: String) -> Dictionary:
	ensure_loaded()
	var out := {}
	var mine: Dictionary = tricks.get(id, {})
	for k: String in TRICK:
		out[k] = float(mine.get(k, TRICK[k][2]))
	return out


static func set_trick(id: String, key: String, v: float) -> void:
	ensure_loaded()
	if not tricks.has(id):
		tricks[id] = {}
	tricks[id][key] = clampf(v, TRICK[key][0], TRICK[key][1])
	capture()


## Write what's in use now back into the active moveset (BodyPoses calls this when a pose changes).
static func capture() -> void:
	if _busy or not _loaded or sets.is_empty():
		return
	var s := sets[active]
	s["style"] = style.duplicate()
	s["tricks"] = tricks.duplicate(true)
	s["poses"] = BodyPoses.export_values()
	s["whips"] = BodyPoses.use_whips_in_air
	save()


static func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("movesets", "sets", sets)
	cf.set_value("movesets", "active", active)
	cf.save(PATH)


static func use(i: int) -> void:
	ensure_loaded()
	capture()
	active = clampi(i, 0, sets.size() - 1)
	_put_on(sets[active])
	save()


static func rename(text: String) -> void:
	ensure_loaded()
	sets[active]["name"] = _name(text)
	save()


## Copy a moveset in and use it. Returns false when there's no room.
static func add(d: Dictionary) -> bool:
	ensure_loaded()
	if sets.size() >= MAX:
		return false
	capture()
	var s := clean(d)
	s["name"] = _free_name(str(s["name"]))
	sets.append(s)
	active = sets.size() - 1
	_put_on(s)
	save()
	return true


static func add_stock(i: int) -> bool:
	var s: Array = STOCK[i]
	return add({"name": s[0], "style": s[2], "tricks": s[3], "poses": s[4], "whips": true})


static func remove_active() -> void:
	ensure_loaded()
	if sets.size() <= 1:
		return
	sets.remove_at(active)
	active = mini(active, sets.size() - 1)
	_put_on(sets[active])
	save()


static func _put_on(s: Dictionary) -> void:
	_busy = true
	style = (s["style"] as Dictionary).duplicate()
	tricks = (s["tricks"] as Dictionary).duplicate(true)
	BodyPoses.import_values(s["poses"], bool(s["whips"]))
	_busy = false


static func _name(t: String) -> String:
	t = t.strip_edges().replace("\n", " ").left(40)
	return t if t != "" else "My moveset"


static func _free_name(t: String) -> String:
	var taken := sets.map(func(s: Dictionary) -> String: return s["name"])
	if t not in taken:
		return t
	var n := 2
	while "%s %d" % [t.left(36), n] in taken:
		n += 1
	return "%s %d" % [t.left(36), n]


## Only what a moveset can hold, every number inside its limits (shared ones come from anyone).
static func clean(d: Dictionary) -> Dictionary:
	var out := {"name": _name(str(d.get("name", ""))), "by": str(d.get("by", "")).left(24), "style": {}, "tricks": {}, "poses": {},
		"whips": d.get("whips", true) != false}
	var st: Variant = d.get("style", {})
	if st is Dictionary:
		for k: String in STYLE:
			if _num(st.get(k)):
				out["style"][k] = clampf(float(st[k]), STYLE[k][0], STYLE[k][1])
	var tr: Variant = d.get("tricks", {})
	if tr is Dictionary:
		for t: Dictionary in Tricks.LIST:
			var id: String = t["id"]
			if id == "" or not tr.get(id) is Dictionary:
				continue
			var one := {}
			for k: String in TRICK:
				if _num(tr[id].get(k)):
					one[k] = clampf(float(tr[id][k]), TRICK[k][0], TRICK[k][1])
			if not one.is_empty():
				out["tricks"][id] = one
	out["poses"] = BodyPoses.clean_values(d.get("poses", {}))
	return out


static func _num(v: Variant) -> bool:
	return (v is float and is_finite(v)) or v is int


# ------------------------------------------------------------------ sharing

static func export_active() -> PackedByteArray:
	capture()
	var d := current().duplicate(true)
	d.erase("by")
	d["format"] = "loam-moveset"
	d["version"] = VERSION
	return JSON.stringify(d).to_utf8_buffer()


## A shared moveset's data -> something for add(), or {} if it isn't one.
static func parse(data: PackedByteArray) -> Dictionary:
	if data.size() > 200000:
		return {}
	var v: Variant = JSON.parse_string(data.get_string_from_utf8())
	if v is not Dictionary or str(v.get("format", "")) != "loam-moveset":
		return {}
	return clean(v)
