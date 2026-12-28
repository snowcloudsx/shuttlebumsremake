class_name BodyPoses
extends RefCounted
## Rider body positions (day2video2 "BODY POSITION" screen): one pose per stick direction on
## the ground and in the air. The rider body (RiderBody / Rider) blends toward the pose picked
## by the body stick; the editor (pose editor UI) changes the values and they are saved as you go.
##
## Physics params move the body that the physics simulates; "look" params only change how the
## limbs are drawn.

const SAVE_PATH := "user://body_poses.cfg"

## Physics params: name -> [min, max, default, unit, label]
const PHYSICS := {
	"lay_over": [0.0, 90.0, 0.0, "deg", "Bike laid over under you"],
	"hip_twist": [-60.0, 60.0, 0.0, "deg", "Hips twisted"],
	"chest": [-60.0, 40.0, 0.0, "deg", "Chest down / up"],
	"hang": [-0.35, 0.35, 0.0, "m", "Body hangs off the side"],
	"lower": [-0.10, 0.40, 0.0, "m", "Body lower"],
	"fwd": [-0.30, 0.30, 0.0, "m", "Body forward / back"],
	"cranks": [0.0, 360.0, 0.0, "deg", "Cranks"],
}
## Look-only params (drawing only)
const LOOK := {
	"knee_out_l": [-20.0, 60.0, 8.0, "deg", "Left knee out"],
	"knee_out_r": [-20.0, 60.0, 8.0, "deg", "Right knee out"],
	"elbow_out_l": [-20.0, 60.0, 20.0, "deg", "Left elbow out"],
	"elbow_out_r": [-20.0, 60.0, 20.0, "deg", "Right elbow out"],
	"head_turn": [-60.0, 60.0, 0.0, "deg", "Head turn"],
}

## id, title, description, "ground" / "air", stick direction (x right, y forward)
const POSES := [
	["neutral", "RIDING", "On the ground, body stick centred", "ground", Vector2(0, 0)],
	["lean_left", "LEAN LEFT", "On the ground, body stick left", "ground", Vector2(-1, 0)],
	["lean_right", "LEAN RIGHT", "On the ground, body stick right", "ground", Vector2(1, 0)],
	["forward", "WEIGHT FORWARD", "On the ground, body stick forward", "ground", Vector2(0, 1)],
	["back", "WEIGHT BACK", "On the ground, body stick back", "ground", Vector2(0, -1)],
	["preload", "PRELOAD", "Holding pop, before the lip", "ground", Vector2(0, 0)],
	["landing", "LANDING", "Soaking up a landing", "ground", Vector2(0, 0)],
	["carve_left", "CARVE LEFT", "Leaning hard into a left turn (blends in with the lean)", "ground", Vector2(0, 0)],
	["carve_right", "CARVE RIGHT", "Leaning hard into a right turn (blends in with the lean)", "ground", Vector2(0, 0)],
	["air", "IN THE AIR", "In the air, body stick centred", "air", Vector2(0, 0)],
	["air_land", "ABOUT TO LAND", "Coming down, the last moment before the wheels touch", "air", Vector2(0, 0)],
	["air_forward", "NOSE DOWN", "In the air, body stick forward", "air", Vector2(0, 1)],
	["whip_left", "WHIP: LEAN IN LEFT", "In the air, body stick left", "air", Vector2(-1, 0)],
	["whip_right", "WHIP: LEAN IN RIGHT", "In the air, body stick right", "air", Vector2(1, 0)],
	["air_back", "NOSE UP", "In the air, body stick back", "air", Vector2(0, -1)],
	["table_left", "TABLE LEFT", "In the air, body stick back-left", "air", Vector2(-1, -1)],
	["table_right", "TABLE RIGHT", "In the air, body stick back-right", "air", Vector2(1, -1)],
	["tuck", "TUCK", "In the air, holding pop", "air", Vector2(0, 0)],
]

## Values the game ships with (anything not listed is the param default).
const DEFAULTS := {
	"lean_left": {"hang": -0.06, "hip_twist": -6.0},
	"lean_right": {"hang": 0.06, "hip_twist": 6.0},
	"forward": {"fwd": -0.02, "chest": -40.0},
	"back": {"fwd": 0.24, "lower": 0.09, "chest": -12.0},
	# squat down over the pedals, not back onto the rear tyre (was lower .18 / fwd .12: the seat
	# bones sat on the tyre)
	"preload": {"lower": 0.10, "fwd": 0.03, "chest": -4.0},
	"landing": {"lower": 0.24, "fwd": 0.12},
	# day2video4 0.4-2 s: hips dropped into the turn, inside knee out, outside leg long, chest low
	"carve_left": {"lower": 0.14, "hang": -0.16, "hip_twist": -12.0, "chest": -34.0, "fwd": 0.12, "knee_out_l": 42.0, "knee_out_r": 0.0, "head_turn": 14.0},
	"carve_right": {"lower": 0.14, "hang": 0.16, "hip_twist": 12.0, "chest": -34.0, "fwd": 0.12, "knee_out_r": 42.0, "knee_out_l": 0.0, "head_turn": -14.0},
	# inspiration clips (downlaod8, day2video3, Download(14)): on the way down the chest is low over
	# the bars, hips back over the rear wheel, elbows and knees out wide
	"air": {"chest": -34.0, "fwd": 0.12, "lower": 0.08, "elbow_out_l": 40.0, "elbow_out_r": 40.0,
		"knee_out_l": 13.0, "knee_out_r": 13.0},
	# just before touchdown the arms and legs reach out and push the bike down to the ground, the
	# body staying high and back, ready to soak up the landing
	"air_land": {"chest": -20.0, "fwd": 0.16, "lower": -0.06, "elbow_out_l": 32.0, "elbow_out_r": 32.0,
		"knee_out_l": 8.0, "knee_out_r": 8.0},
	"air_forward": {"fwd": -0.08, "chest": -12.0},
	# whips: the hips hang a little off the HIGH side and the legs stay long, pushing the bike out (reference
	# clips, 2026-12-20). Hang was the other way and lower 0.29 / chest -29: the body sank onto the
	# laid-over bike, legs folded to ~67 %, curled up in a ball. (hang 0.20 rode out a whip held into
	# the landing with Body movement beta on: the hips pulled the bike back up.)
	"whip_left": {"lay_over": 39.0, "hip_twist": 32.0, "chest": -8.0, "hang": -0.12, "lower": 0.06, "fwd": -0.12, "knee_out_l": 32.0},
	"whip_right": {"lay_over": 39.0, "hip_twist": -32.0, "chest": -8.0, "hang": 0.12, "lower": 0.06, "fwd": -0.12, "knee_out_r": 32.0},
	"air_back": {"fwd": 0.12, "chest": 8.0},
	"table_left": {"lay_over": 70.0, "hip_twist": 20.0, "hang": 0.12, "lower": 0.22, "fwd": 0.02},
	"table_right": {"lay_over": 70.0, "hip_twist": -20.0, "hang": -0.12, "lower": 0.22, "fwd": 0.02},
	"tuck": {"lower": 0.16, "fwd": 0.0},
}

## The riding stance under every pose that doesn't set its own value (inspiration clips: hinged at
## the hips - hips high and back, legs long, chest low over the bars; the old stance stood bolt
## upright).
## Body params only for the ground poses; the elbow / knee look for every pose.
const STANCE := {"chest": -13.0, "lower": 0.0, "fwd": 0.14}
## (knees out like the clips' riders from behind, but 28 splayed the legs too wide and 16 still a
## little (user 2026-12-20; the air poses came in by the same 7);
## elbows 40: at 50, once elbow out really swung them out, the arms read as folded chicken wings)
const STANCE_LOOK := {"elbow_out_l": 40.0, "elbow_out_r": 40.0, "knee_out_l": 9.0, "knee_out_r": 9.0}

## settings toggles ("WHIPS IN THE AIR")
static var use_whips_in_air := true

static var _values := {}     # pose id -> {param -> float}
static var _loaded := false
static var revision := 0     # bumps on every change (cheap "changed?" check for users)


static func pose_ids() -> Array:
	return POSES.map(func(p: Array) -> String: return p[0])


static func pose_info(id: String) -> Array:
	for p: Array in POSES:
		if p[0] == id:
			return p
	return POSES[0]


static func param_info(param: String) -> Array:
	return PHYSICS[param] if PHYSICS.has(param) else LOOK[param]


static func is_physics(param: String) -> bool:
	return PHYSICS.has(param)


static func default_value(id: String, param: String) -> float:
	var d: Dictionary = DEFAULTS.get(id, {})
	if d.has(param):
		return float(d[param])
	if STANCE_LOOK.has(param):
		return float(STANCE_LOOK[param])
	if STANCE.has(param) and pose_info(id)[3] == "ground":
		return float(STANCE[param])
	return float(param_info(param)[2])


static func get_value(id: String, param: String) -> float:
	_ensure_loaded()
	var v: Dictionary = _values.get(id, {})
	return float(v.get(param, default_value(id, param)))


## Sets one value (clamped), saves, bumps revision.
static func set_value(id: String, param: String, value: float) -> void:
	_ensure_loaded()
	var info := param_info(param)
	if not _values.has(id):
		_values[id] = {}
	_values[id][param] = clampf(value, info[0], info[1])
	revision += 1
	save()


static func reset_pose(id: String) -> void:
	_ensure_loaded()
	_values.erase(id)
	revision += 1
	save()


## All params of one pose.
static func pose(id: String) -> Dictionary:
	var out := {}
	for p: String in PHYSICS:
		out[p] = get_value(id, p)
	for p: String in LOOK:
		out[p] = get_value(id, p)
	return out


## The pose for a body stick (x right, y forward, each -1..1), blended between the neutral pose
## and the stick-direction poses. state: "ground", "air", "air_land", "preload", "landing", "tuck".
static func blend(stick: Vector2, state: String) -> Dictionary:
	var air := state == "air" or state == "air_land" or state == "tuck"
	var base_id := "neutral"
	match state:
		"air":
			base_id = "air"
		"air_land":
			base_id = "air_land"
		"tuck":
			base_id = "tuck"
		"preload":
			base_id = "preload"
		"landing":
			base_id = "landing"
	var base := pose(base_id)
	var out := base.duplicate()
	if air and not use_whips_in_air:
		return out
	var ctx := "air" if air else "ground"
	# weight of every direction pose of this context by how well the stick points at it
	var m := minf(stick.length(), 1.0)
	if m < 0.02:
		return out
	var dir := stick.normalized()
	var weights := {}
	var total := 0.0
	for p: Array in POSES:
		var sd: Vector2 = p[4]
		if p[3] != ctx or sd == Vector2.ZERO:
			continue
		var w := maxf(0.0, dir.dot(sd.normalized()))
		w = pow(w, 4.0)    # mostly the nearest direction
		if w > 0.0:
			weights[p[0]] = w
			total += w
	if total <= 0.0:
		return out
	for id: String in weights:
		var target := pose(id)
		var w: float = weights[id] / total * m
		for k: String in out:
			out[k] = float(out[k]) + (float(target[k]) - float(base[k])) * w
	return out


## Everything changed from stock, as plain data (Movesets saves and shares it).
static func export_values() -> Dictionary:
	_ensure_loaded()
	return _values.duplicate(true)


static func import_values(v: Dictionary, whips := true) -> void:
	_ensure_loaded()
	_values = clean_values(v)
	use_whips_in_air = whips
	revision += 1
	save()


## Only poses and params that exist, inside their limits.
static func clean_values(v: Variant) -> Dictionary:
	var out := {}
	if v is not Dictionary:
		return out
	for p: Array in POSES:
		var src: Variant = v.get(p[0])
		if src is not Dictionary:
			continue
		var one := {}
		for k: String in PHYSICS.keys() + LOOK.keys():
			var x: Variant = src.get(k)
			if x is int or (x is float and is_finite(x)):
				one[k] = clampf(float(x), param_info(k)[0], param_info(k)[1])
		if not one.is_empty():
			out[p[0]] = one
	return out


static func save() -> void:
	Movesets.capture()
	if Movesets.hold:
		return
	var cf := ConfigFile.new()
	for id: String in _values:
		for p: String in _values[id]:
			cf.set_value(id, p, _values[id][p])
	cf.set_value("settings", "use_whips_in_air", use_whips_in_air)
	cf.save(SAVE_PATH)


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	for id: String in cf.get_sections():
		if id == "settings":
			continue
		_values[id] = {}
		for p: String in cf.get_section_keys(id):
			if PHYSICS.has(p) or LOOK.has(p):
				_values[id][p] = float(cf.get_value(id, p))
	use_whips_in_air = bool(cf.get_value("settings", "use_whips_in_air", true))
