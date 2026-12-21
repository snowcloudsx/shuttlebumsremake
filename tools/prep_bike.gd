extends SceneTree
## Asset tool: turns a bike's loose pieces (tools/obj_bike_pieces.py: the source OBJ split into
## connected pieces, already in model space and at real-world size) into a rigged bike with the
## shared rig bike.gd drives (see BikeCatalog):
##   Frame, Swingarm/RearWheel/RearSpin, Steer/{ForkUpper, Bars, ForkLower/FrontWheel/FrontSpin},
##   Cranks/{PedalL, PedalR}
## (and Linkage/{Stay, Rocker, ShockBody, ShockShaft, Coil, ChainRun}: BikeLinkage moves them).
## Each bike has its own sorting rules (which piece rides on which part: _part_<bike>; which
## Garage part it is: _kind_<bike>, BikeParts ids) and size fixes (_fit_<bike>: the source models
## are a few mm off the real bikes' published numbers), then
## the points bike.gd needs are measured from the sorted parts (hubs, steer axis, swingarm
## pivot, BB, pedals, grips, saddle), the parts decimated to a triangle budget, spokes and the
## chain rebuilt light, and the scene saved. It prints the BikeCatalog numbers.
##
##   godot --headless --path . --script tools/prep_bike.gd -- --bike tues
##   godot --path . --script tools/prep_bike.gd -- --bike tues --shots <dir>    + check renders
##
## Model space: -Z forward, +Y up, +X right (drivetrain side), origin midway between the hubs.

enum P { FRAME, SWING, REAR_SPIN, FORK_UPPER, BARS, FORK_LOWER, FRONT_SPIN, CRANKS, PEDAL_L, PEDAL_R, DROP, STAY, ROCKER, SHOCK_BODY, SHOCK_SHAFT, COIL }
const PART_NAMES := ["Frame", "Swingarm", "RearSpin", "ForkUpper", "Bars", "ForkLower", "FrontSpin", "Cranks", "PedalL", "PedalR", "drop", "Stay", "Rocker", "ShockBody", "ShockShaft", "Coil"]
const DEBUG_COLS := [Color(0.85, 0.2, 0.2), Color(0.6, 0.3, 0.1), Color(0.2, 0.7, 0.2), Color(0.2, 0.5, 1.0),
	Color(1.0, 0.85, 0.1), Color(0.7, 0.2, 0.9), Color(0.1, 0.9, 0.8), Color(1.0, 0.5, 0.0), Color(1, 1, 1), Color(0.5, 0.5, 0.5), Color(0, 0, 0),
	Color(1, 0.4, 0.7), Color(0.4, 0.9, 0.3), Color(0.1, 0.3, 0.6), Color(0.9, 0.6, 0.6), Color(1, 1, 0)]

## Per bike: source pieces, output, material prefix, the frame / fork-accent materials and their
## stock colours, and each source material's look (colour, metallic, roughness).
const BIKES := {
	"tues": {
		"src": "res://assets_src/tues/tues.pieces", "out": "res://assets/tues/tues.scn", "prefix": "M_Tues",
		"frame_mat": "Frame", "accent_mats": ["Forks_Sticker_Color", "Damper_Sticker_Color"],
		"looks": {
			"Frame": [Color("#1f5d78"), 0.35, 0.35], "Frame_Guards": [Color("#141414"), 0.0, 0.8],
			"Details_Glossy": [Color("#101010"), 0.2, 0.25], "Tires_Bump": [Color("#151413"), 0.0, 0.92],
			"Tires_Side": [Color("#1b1a19"), 0.0, 0.88], "Wheels1": [Color("#8d8f93"), 0.9, 0.35],
			"Wheels2": [Color("#202123"), 0.7, 0.4], "Forks": [Color("#18191b"), 0.3, 0.45],
			"Forks_Kashima": [Color("#b08a45"), 0.9, 0.25], "Forks_Sticker_Color": [Color("#e0692a"), 0.1, 0.45],
			"Damper": [Color("#202022"), 0.5, 0.4], "Damper_Kashima": [Color("#b08a45"), 0.9, 0.25],
			"Damper_Sticker_Color": [Color("#e0692a"), 0.1, 0.45], "Chain": [Color("#3a3a3c"), 0.8, 0.4],
			"Chain_Guide": [Color("#141414"), 0.0, 0.7], "Drivetrain": [Color("#2a2b2e"), 0.8, 0.35],
			"Headset": [Color("#161617"), 0.4, 0.45], "Headset_Grips": [Color("#111111"), 0.0, 0.95],
			"Seat_Post": [Color("#131313"), 0.2, 0.6], "Brakes": [Color("#3b3c3f"), 0.7, 0.35],
			"Lines": [Color("#0e0e0e"), 0.0, 0.6], "Lines_Ends": [Color("#9a9a9a"), 0.9, 0.3]},
	},
	"torque": {
		"src": "res://assets_src/torque/torque.pieces", "out": "res://assets/torque/torque.scn", "prefix": "M_Torque",
		"frame_mat": "Material.002", "accent_mats": [],
		"frame_dark": "Material.001",      # the black half of the frame: takes the Garage's dark accents
		"tyre_detail": 1.8,                # (its knobs are fine geometry: at 9000 triangles they melt)
		"looks": {},                       # from the .mtl colours (the header's "materials")
	},
}

## Share of each part's triangles kept (the chain and spokes are rebuilt, so not counted).
const KEEP := {P.FRAME: 0.35, P.SWING: 0.35, P.REAR_SPIN: 0.12, P.FORK_UPPER: 0.35, P.BARS: 0.2, P.FORK_LOWER: 0.35,
	P.FRONT_SPIN: 0.12, P.CRANKS: 0.15, P.PEDAL_L: 0.12, P.PEDAL_R: 0.12,
	P.STAY: 0.35, P.ROCKER: 0.4, P.SHOCK_BODY: 0.35, P.SHOCK_SHAFT: 0.35, P.COIL: 0.4}
## Parts whose pieces in the frame's colour take the frame paint.
const FRAME_PARTS := [P.FRAME, P.SWING, P.STAY, P.ROCKER, P.SHOCK_SHAFT]

var bike_id := ""
var cfg: Dictionary
var header: Dictionary
var parts := {}            # P -> Array of piece dicts {group, material, v, n, i, lo, hi, c}
var spokes := {}           # P -> Array of [a, b]
var steer_axis := Vector3.UP
var steer_pivot := Vector3.ZERO
var swing_pivot := Vector3.ZERO
var bb := Vector3.ZERO
var pedal_pts := [Vector3.ZERO, Vector3.ZERO]
var hub_rear := Vector3.ZERO
var hub_front := Vector3.ZERO
var wheel_r := 0.36
var link := {}            # BikeLinkage's meta
var piece := {}           # id (place in the source file) -> piece
var stock := {}           # Garage part -> [its colour, triangles in it] (BikeCatalog "part_stock")
var _mats := {}


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	bike_id = args[args.find("--bike") + 1] if args.has("--bike") else "tues"
	cfg = BIKES[bike_id]
	var shots := args[args.find("--shots") + 1] if args.has("--shots") else ""
	_load()
	_measure()
	var rig := _build()
	_report()
	if shots != "":
		await _render(rig, shots)
	quit()


# ------------------------------------------------------------------ load + sort

func _load() -> void:
	var f := FileAccess.open(str(cfg["src"]), FileAccess.READ)
	header = JSON.parse_string(f.get_line())
	var h: Dictionary = header["hubs"]
	hub_rear = Vector3(0, 0, float(h["rear"][2]))
	hub_front = Vector3(0, 0, float(h["front"][2]))
	wheel_r = (float(h["r_rear"]) + float(h["r_front"])) * 0.5
	for k in P.values():
		parts[k] = []
	var n_spokes := 0
	var id := -1
	for ph: Dictionary in header["pieces"]:
		id += 1
		var nv := int(ph["nv"])
		var ni := int(ph["ni"])
		var v := f.get_buffer(nv * 12).to_float32_array()
		var n := f.get_buffer(nv * 12).to_float32_array()
		var idx := f.get_buffer(ni * 4).to_int32_array()
		var lo := Vector3(ph["lo"][0], ph["lo"][1], ph["lo"][2])
		var hi := Vector3(ph["hi"][0], ph["hi"][1], ph["hi"][2])
		var pc := {"group": str(ph["group"]), "material": str(ph["material"]), "v": v, "n": n, "i": idx,
			"lo": lo, "hi": hi, "c": (lo + hi) * 0.5, "size": hi - lo, "tris": ni / 3, "id": id}
		var k: int = call("_part_" + bike_id, pc)
		pc["kind"] = "spokes" if k == P.DROP else call("_kind_" + bike_id, pc, k)
		piece[id] = pc
		if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and _spoke(pc, k):
			n_spokes += 1
			continue
		parts[k].append(pc)
	call("_fit_" + bike_id)
	print("%s: %d pieces, %d spokes rebuilt" % [bike_id, (header["pieces"] as Array).size(), n_spokes])


func _near(pc: Dictionary, p: Vector3, r: float) -> bool:
	return (pc["c"] as Vector3).distance_to(p) < r


## The Tues (YT, 200 mm DH, Horst-link four bar, shock low in the front triangle).
func _part_tues(pc: Dictionary) -> int:
	var g: String = pc["group"]
	var m: String = pc["material"]
	var c: Vector3 = pc["c"]
	var hi: Vector3 = pc["hi"]
	if g.begins_with("Wheel_R"):
		return P.REAR_SPIN
	if g.begins_with("Wheel_F"):
		return P.FRONT_SPIN
	if g.begins_with("Forks"):
		# the lowers, arch, axle and dropout bits slide; crowns, steerer and stanchions turn
		return P.FORK_LOWER if hi.y < 0.40 else P.FORK_UPPER
	if g.begins_with("Headset"):
		return P.BARS
	if g.begins_with("Seat"):
		return P.FRAME
	if g.begins_with("Damper"):
		# an air shock: the can (and the bolt at its end) slides over the gold sleeve
		return P.SHOCK_SHAFT if int(pc["id"]) in [2, 3, 4, 7, 12] else P.SHOCK_BODY
	if g.begins_with("Frame"):
		# Horst link: the wheel sits on the seatstay (Swingarm), which hangs between the
		# chainstay (Stay) and the rocker
		if int(pc["id"]) in [20, 21, 37, 38, 39, 46, 49, 57, 58]:
			return P.STAY
		if int(pc["id"]) in [17, 18, 41, 43]:
			return P.ROCKER
		return P.SWING if (c.z > 0.25 and c.y < 0.2) or int(pc["id"]) in [19, 42] else P.FRAME
	if g.begins_with("Brakes"):
		if c.y > 0.55:
			return P.BARS                       # levers
		if m.begins_with("Lines"):
			if c.z < -0.2:
				return P.FORK_UPPER
			# hoses out of the frame, over the rocker, into the seatstay
			return P.SWING if c.z > 0.25 else (P.ROCKER if (pc["size"] as Vector3).z > 0.1 else P.FRAME)
		if c.z < -0.3:
			return P.FORK_LOWER                 # front caliper
		if c.z > 0.4:
			return P.SWING                      # rear caliper
		return P.FRAME
	if g.begins_with("Drivetrain"):
		if m == "Chain":
			return P.DROP                       # rebuilt light (_chain_mesh)
		if m == "Chain_Guide":
			return P.FRAME
		if absf(c.x) > 0.11 and c.z < 0.45 and absf(c.y) < 0.12:
			return P.PEDAL_R if c.x > 0.0 else P.PEDAL_L
		if Vector2(c.y, c.z - hub_rear.z).length() < 0.045 and c.x > 0.02:
			return P.REAR_SPIN                  # cassette
		if c.z > 0.42:
			return P.SWING                      # derailleur
		return P.CRANKS
	return P.FRAME


## The Torque (Canyon, 170 mm enduro / freeride, 29").
func _part_torque(pc: Dictionary) -> int:
	var g: String = pc["group"]
	var c: Vector3 = pc["c"]
	var front := c.z < 0.0
	if g.begins_with("Tires") or g.begins_with("Rims") or g.begins_with("Spokes") or g.begins_with("Hubs") \
			or g.begins_with("Brake_Discs"):
		return P.FRONT_SPIN if front else P.REAR_SPIN
	if g.begins_with("Cassette"):
		return P.REAR_SPIN
	if g.begins_with("Chain_"):
		return P.DROP
	if g.begins_with("Fork2") or g.begins_with("Fork_") or g.begins_with("Rebound") or g.begins_with("Compression"):
		# the lower legs (casting, arch, dropouts, rebound knobs) slide; crown, steerer,
		# stanchions and the compression knobs on top turn
		return P.FORK_LOWER if c.y < 0.3 else P.FORK_UPPER
	if g.begins_with("Front_Axle"):
		return P.FORK_LOWER
	if g.begins_with("Brakes._Front"):
		return P.FORK_LOWER
	if g.begins_with("Back_Axle"):
		return P.SWING
	if g.begins_with("Brakes_Back") or g.begins_with("Derailleur"):
		return P.STAY                           # on the seatstays
	if g.begins_with("Shock_Spring"):
		return P.COIL
	if g.begins_with("Damper"):
		return P.SHOCK_BODY                     # (its shaft is cut off it in _fit_torque)
	if g.begins_with("Cables") and int(pc["id"]) == 157:
		return P.FORK_UPPER                     # the front brake's hose
	if g.begins_with("Handlebars") or g.begins_with("Grips") or g.begins_with("Stem"):
		return P.BARS
	if g.begins_with("Pedals"):
		return P.PEDAL_R if c.x > 0.0 else P.PEDAL_L
	if g.begins_with("Cranks") or g.begins_with("Sprocket"):
		return P.CRANKS
	if g.begins_with("ChainGuard"):
		return P.FRAME                          # chain guide + bash guard
	if g.begins_with("Frame2"):
		return P.SWING                          # chainstays (+ their bridge): the wheel is on them
	if g.begins_with("Frame3"):
		return P.STAY                           # seatstays
	if g.begins_with("Frame4"):
		return P.ROCKER
	if g.begins_with("Frame5"):
		return P.SHOCK_SHAFT                    # the yoke from the shock to the rocker
	if g.begins_with("Frame"):
		return P.FRAME                          # front triangle, rocker link, guards
	return P.FRAME


# ------------------------------------------------------------------ Garage parts (BikeParts ids; "" = none)

func _kind_tues(pc: Dictionary, k: int) -> String:
	var m: String = pc["material"]
	var c: Vector3 = pc["c"]
	var size: Vector3 = pc["size"]
	var hub := hub_rear if c.z > 0.0 else hub_front
	match m:
		"Tires_Bump": return "tread"
		"Tires_Side": return "sidewall"
		"Wheels1": return "rotor" if absf(c.x) > 0.02 else "rim"
		"Wheels2":
			if Vector2(c.y, c.z - hub.z).length() > 0.02:
				return "spokes"                 # (and their nipples)
			return "cassette" if size.x < 0.004 else "hub"
		"Forks_Kashima": return "stanchion"
		"Forks": return "lowers" if k == P.FORK_LOWER else "crown"
		"Headset_Grips": return "grips"
		"Headset":
			if absf(c.x) > 0.25: return "grips"          # their clamps
			if absf(c.x) > 0.15: return "levers"         # the shifter
			return "bar" if size.x > 0.5 else "stem"
		"Brakes": return "levers" if c.y > 0.55 else "caliper"
		"Lines", "Lines_Ends": return "cables"
		"Damper", "Damper_Kashima": return "shock"
		"Seat_Post": return "saddle" if size.z > 0.2 else "seatpost"
		"Chain_Guide": return "mech"
		"Drivetrain":
			if k == P.SWING: return "mech"
			if k == P.PEDAL_L or k == P.PEDAL_R: return "pedals"
			return "chainring" if size.y > 0.1 and size.x < 0.02 else ("cassette" if k == P.REAR_SPIN else "cranks")
	return ""


func _kind_torque(pc: Dictionary, k: int) -> String:
	var g: String = pc["group"]
	for e: Array in [["Tires", "tread"], ["Rims", "rim"], ["Spokes", "spokes"], ["Hubs", "hub"], ["Brake_Discs", "rotor"],
			["Brakes", "caliper"], ["Cassette", "cassette"], ["Derailleur", "mech"], ["ChainGuard", "mech"],
			["Cranks", "cranks"], ["Sprocket", "chainring"], ["Pedals", "pedals"], ["Grips", "grips"], ["Handlebars", "bar"],
			["Stem", "stem"], ["Seatpost", "seatpost"], ["Seat", "saddle"], ["Fork2", "stanchion"], ["Damper", "shock"],
			["Shock_Spring", "spring"], ["Cables", "cables"], ["Front_Axle", "lowers"], ["Rebound", "lowers"], ["Compression", "crown"]]:
		if g.begins_with(e[0]):
			return e[1]
	if g.begins_with("Fork_"):
		return "lowers" if k == P.FORK_LOWER else "crown"
	return ""


# ------------------------------------------------------------------ fit: the real bikes' sizes

## Move every vertex of the pieces of parts `ks` by `move` (a point -> where it goes).
func _warp(ks: Array, move: Callable, only := Callable()) -> void:
	for k: int in ks:
		for pc: Dictionary in parts[k]:
			if only.is_valid() and not only.call(pc):
				continue
			var v: PackedFloat32Array = pc["v"]
			var lo := Vector3.INF
			var hi := -Vector3.INF
			for i in range(0, v.size(), 3):
				var p: Vector3 = move.call(Vector3(v[i], v[i + 1], v[i + 2]))
				v[i] = p.x
				v[i + 1] = p.y
				v[i + 2] = p.z
				lo = lo.min(p)
				hi = hi.max(p)
			pc["v"] = v
			pc["lo"] = lo
			pc["hi"] = hi
			pc["c"] = (lo + hi) * 0.5
			pc["size"] = hi - lo
		if spokes.has(k) and not only.is_valid():
			for e: Array in spokes[k]:
				e[0] = move.call(e[0])
				e[1] = move.call(e[1])


## The bars' ends come in by `by` each side; the clamps at the stem and the grips keep their shape.
func _narrow_bars(by: float) -> void:
	_warp([P.BARS], func(p: Vector3) -> Vector3:
		return Vector3(p.x - signf(p.x) * by * smoothstep(0.05, 0.19, absf(p.x)), p.y, p.z))


## Everything along by z, so the origin is midway between the hubs again.
func _recentre() -> void:
	var by := -(hub_rear.z + hub_front.z) * 0.5
	_warp(P.values().filter(func(k: int) -> bool: return k != P.DROP), func(p: Vector3) -> Vector3: return p + Vector3(0, 0, by))
	hub_rear.z += by
	hub_front.z += by


func _pin(id: int) -> Vector2:
	var c: Vector3 = piece[id]["c"]
	return Vector2(c.z, c.y)


## 2022 Tues Pro Race 27.5 (air shock 267 x 89): chainstay 440 mm (the model's: 451), bottom
## bracket 349 mm off the ground (361), 800 mm bars (838).
func _fit_tues() -> void:
	const BACK := 0.0095
	const DOWN := 0.012
	# the front triangle's low middle, the links and the shock come down together, easing out
	# towards the head tube and the axle; the rear end comes in, easing out at the links
	var low := func(p: Vector3) -> float:
		return DOWN * (1.0 - smoothstep(0.06, 0.38, p.y)) * (1.0 - smoothstep(0.25, 0.50, p.z))
	_warp([P.FRAME, P.SWING, P.STAY, P.ROCKER, P.SHOCK_BODY, P.SHOCK_SHAFT], func(p: Vector3) -> Vector3:
		return p - Vector3(0, low.call(p), BACK * smoothstep(0.27, 0.50, p.z)))
	_warp([P.CRANKS, P.PEDAL_L, P.PEDAL_R], func(p: Vector3) -> Vector3: return p - Vector3(0, DOWN, 0))
	_warp([P.REAR_SPIN], func(p: Vector3) -> Vector3: return p - Vector3(0, 0, BACK))
	hub_rear.z -= BACK
	_narrow_bars(0.019)
	_recentre()
	link = {"a": _pin(46), "h": _pin(38), "r": _pin(41), "s": _pin(43), "d": _pin(42), "u": _pin(44),
		"w": Vector2(hub_rear.z, 0.0), "axle_on": "seatstay", "shock_on": "seatstay"}


## Torque 29 with a coil shock (250 x 70): 170 mm cranks (the model's: 183), 800 mm bars (826).
func _fit_torque() -> void:
	var centre := (piece[12]["c"] as Vector3)
	var pr: Vector3 = piece[34]["c"]
	var arm := Vector2(pr.y - centre.y, pr.z - centre.z)
	var dir := arm.normalized()
	const LEN := 0.170
	const BOSS := 0.03
	# the arms get shorter past the axle's boss; pedals and their threads move in whole
	var shorter := func(p: Vector3) -> Vector3:
		var t := Vector2(p.y - centre.y, p.z - centre.z).dot(dir)
		if absf(t) <= BOSS:
			return p
		var to := BOSS + (absf(t) - BOSS) * (LEN - BOSS) / (arm.length() - BOSS) if absf(t) < arm.length() else absf(t) - arm.length() + LEN
		var by := (to - absf(t)) * signf(t)
		return p + Vector3(0, dir.x * by, dir.y * by)
	_warp([P.CRANKS], shorter, func(pc: Dictionary) -> bool: return pc["kind"] == "cranks")
	for k: int in [P.PEDAL_L, P.PEDAL_R]:
		var side := signf(Vector2(_centre(_points(k)).y - centre.y, _centre(_points(k)).z - centre.z).dot(dir))
		var by := (LEN - arm.length()) * side
		_warp([k], func(p: Vector3) -> Vector3: return p + Vector3(0, dir.x * by, dir.y * by))
	_narrow_bars(0.013)
	# the shock is one piece: past the body's end it is the shaft, with the coil's lower seat
	var u := _pin(5)
	var s := Vector2(0.3075, 0.1615)        # the yoke's bolt in the rocker's rear end, on the shock's line
	var line := (s - u).normalized()
	_split(4, P.SHOCK_BODY, P.SHOCK_SHAFT, func(p: Vector3) -> bool: return (Vector2(p.z, p.y) - u).dot(line) > 0.172)
	var c0 := INF
	var c1 := -INF
	for p in _points(P.COIL):
		var t := (Vector2(p.z, p.y) - u).dot(line)
		c0 = minf(c0, t)
		c1 = maxf(c1, t)
	# the brake levers and the bar are one piece: a lever is what's off the bar's tube
	var lever := _split(23, P.BARS, P.BARS, func(p: Vector3) -> bool:
		var out := absf(p.x) - 0.13
		return out > 0.0 and Vector2(p.y - (0.7385 + 0.16 * out), p.z - (-0.270 + 0.11 * out)).length() > 0.0185)
	lever["kind"] = "levers"
	# the brake calipers are inside out
	for id: int in [138, 139, 140, 141, 142, 143, 151, 152, 153, 154, 155, 156]:
		_turn_out(id)
	# the tyres are one piece: the sidewalls are inside the knobs
	for id: int in [39, 40]:
		var hub := hub_rear if (piece[id]["c"] as Vector3).z > 0.0 else hub_front
		# the tyre is drawn over the outside of its rim: tuck its edge in behind the rim's walls
		var it: Dictionary = piece[id]
		_warp([P.REAR_SPIN if hub == hub_rear else P.FRONT_SPIN], func(p: Vector3) -> Vector3:
			return Vector3(p.x * lerpf(0.5, 1.0, smoothstep(0.303, 0.310, Vector2(p.y, p.z - hub.z).length())), p.y, p.z),
			func(pc: Dictionary) -> bool: return is_same(pc, it))
		var k := P.REAR_SPIN if hub == hub_rear else P.FRONT_SPIN
		var side := _split(id, k, k, func(p: Vector3) -> bool: return Vector2(p.y, p.z - hub.z).length() < 0.346)
		side["kind"] = "sidewall"
	link = {"a": _pin(364), "h": Vector2(hub_rear.z, 0.0), "r": _pin(370), "s": s, "d": s, "u": u,
		"w": Vector2(hub_rear.z, 0.0), "axle_on": "chainstay", "shock_on": "rocker", "coil": [c0, c1]}


## Turn a piece the right way out (its triangles and its normals).
func _turn_out(id: int) -> void:
	var idx: PackedInt32Array = piece[id]["i"]
	for t in range(0, idx.size(), 3):
		var was := idx[t]
		idx[t] = idx[t + 1]
		idx[t + 1] = was
	piece[id]["i"] = idx
	var n: PackedFloat32Array = piece[id]["n"]
	for i in n.size():
		n[i] = -n[i]
	piece[id]["n"] = n


## Cut piece `id` in two by triangle: those whose centre passes `test` become a new piece on part `to`.
func _split(id: int, from: int, to: int, test: Callable) -> Dictionary:
	var pc: Dictionary = piece[id]
	var idx: PackedInt32Array = pc["i"]
	var ps := _verts(pc)
	var keep := PackedInt32Array()
	var gone := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		if test.call((ps[idx[t]] + ps[idx[t + 1]] + ps[idx[t + 2]]) / 3.0):
			gone.append_array(idx.slice(t, t + 3))
		else:
			keep.append_array(idx.slice(t, t + 3))
	var cut := pc.duplicate()
	pc["i"] = keep
	pc["tris"] = keep.size() / 3
	cut["i"] = gone
	cut["tris"] = gone.size() / 3
	(parts[to] as Array).append(cut)
	assert(pc in (parts[from] as Array))
	print("piece %d cut: %d + %d triangles" % [id, pc["tris"], cut["tris"]])
	return cut


## A spoke: long and thin, stored as its two ends to be rebuilt as a light 6-sided rod.
func _spoke(pc: Dictionary, k: int) -> bool:
	var size: Vector3 = pc["size"]
	var longest := maxf(size.y, size.z)
	if longest < 0.15 or longest > 0.4 or size.x > 0.05:
		return false
	var ps := _verts(pc)
	var ax := _axis(ps)
	var c := _centre(ps)
	var lo := INF
	var hi := -INF
	var thick := 0.0
	for p in ps:
		var t := (p - c).dot(ax)
		lo = minf(lo, t)
		hi = maxf(hi, t)
		thick = maxf(thick, ((p - c) - ax * t).length())
	if hi - lo < 0.15 or thick > 0.006:
		return false
	if not spokes.has(k):
		spokes[k] = []
	spokes[k].append([c + ax * lo, c + ax * hi])
	return true


# ------------------------------------------------------------------ measure

static func _verts(pc: Dictionary) -> PackedVector3Array:
	var v: PackedFloat32Array = pc["v"]
	var out := PackedVector3Array()
	out.resize(v.size() / 3)
	for i in out.size():
		out[i] = Vector3(v[i * 3], v[i * 3 + 1], v[i * 3 + 2])
	return out


func _points(k: int, filter := Callable()) -> PackedVector3Array:
	var out := PackedVector3Array()
	for pc: Dictionary in parts[k]:
		if filter.is_valid() and not filter.call(pc):
			continue
		out.append_array(_verts(pc))
	return out


static func _centre(ps: PackedVector3Array) -> Vector3:
	var c := Vector3.ZERO
	for p in ps:
		c += p
	return c / maxf(ps.size(), 1)


static func _axis(ps: PackedVector3Array) -> Vector3:
	var c := _centre(ps)
	var m := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	var step := maxi(1, ps.size() / 20000)
	for j in range(0, ps.size(), step):
		var d := ps[j] - c
		for i in 3:
			for k in 3:
				m[i][k] += d[i] * d[k]
	var v := Vector3(0.1, 1.0, -0.3).normalized()
	for it in 60:
		v = Vector3(m[0][0] * v.x + m[0][1] * v.y + m[0][2] * v.z,
			m[1][0] * v.x + m[1][1] * v.y + m[1][2] * v.z,
			m[2][0] * v.x + m[2][1] * v.y + m[2][2] * v.z).normalized()
	return v if v.y > 0.0 else -v


func _measure() -> void:
	# head-tube axis: the stanchions (the long upper fork tubes, one each side) run along it
	var stanch := PackedVector3Array()
	for pc: Dictionary in parts[P.FORK_UPPER]:
		var s: Vector3 = pc["size"]
		if s.y > 0.15 and s.x < 0.06 and absf((pc["c"] as Vector3).x) > 0.04:
			var ps := _verts(pc)
			var c := _centre(ps)
			for p in ps:
				stanch.append(p - Vector3(c.x, 0, 0))      # both legs onto the centre plane
	if stanch.size() < 100:
		stanch = _points(P.FORK_UPPER)
	steer_axis = _axis(stanch)
	steer_axis.x = 0.0
	steer_axis = steer_axis.normalized()
	# pivot: on the axis at the top of the lowers' travel... the axis line through the stanchions
	var sc := _centre(stanch)
	var bars := _points(P.BARS)
	var top := sc + steer_axis * ((_centre(bars).y - 0.08 - sc.y) / steer_axis.y)
	steer_pivot = Vector3(0, top.y, top.z)
	# pedals, BB (midway between the pedals), cranks
	pedal_pts = [_centre(_points(P.PEDAL_L)), _centre(_points(P.PEDAL_R))]
	var mid: Vector3 = (pedal_pts[0] + pedal_pts[1]) * 0.5
	bb = Vector3(0, mid.y, mid.z)
	if not link.is_empty():
		link["bb"] = Vector2(bb.z, bb.y)
		swing_pivot = Vector3(0, (link["a"] as Vector2).y, (link["a"] as Vector2).x)
		return
	# swingarm pivot: the swingarm's front end, low (the chainstay pivot)
	var sw := _points(P.SWING, func(pc: Dictionary) -> bool: return (pc["c"] as Vector3).y < 0.25)
	var zmin := INF
	for p in sw:
		zmin = minf(zmin, p.z)
	var acc := Vector3.ZERO
	var n := 0
	for p in sw:
		if p.z < zmin + 0.03:
			acc += p
			n += 1
	swing_pivot = Vector3(0, acc.y / maxf(n, 1), acc.z / maxf(n, 1) + 0.015)


## The grips (pieces named "...Grips..."): centre (x 0) and half the distance between them;
## the bars' full width too.
func _grip() -> Array:
	var wide := 0.0
	for p in _points(P.BARS):
		wide = maxf(wide, absf(p.x))
	var acc := Vector3.ZERO
	var n := 0
	for pc: Dictionary in parts[P.BARS]:
		if not ("Grips" in str(pc["group"]) or "Grips" in str(pc["material"])) or (pc["size"] as Vector3).x < 0.08:
			continue
		var c: Vector3 = pc["c"]
		acc += Vector3(absf(c.x), c.y, c.z)
		n += 1
	if n == 0:
		return [Vector3.ZERO, 0.0, wide * 2.0]
	acc /= n
	return [Vector3(0, acc.y, acc.z), acc.x, wide * 2.0]


## The saddle: the top of the highest piece of the "Seat..." group, over its middle.
func _saddle() -> Vector3:
	var best: Dictionary = {}
	for pc: Dictionary in parts[P.FRAME]:
		if str(pc["group"]).begins_with("Seat") and (pc["size"] as Vector3).z > 0.15:
			if best.is_empty() or (pc["hi"] as Vector3).y > (best["hi"] as Vector3).y:
				best = pc
	if best.is_empty():
		return Vector3.ZERO
	return Vector3(0, (best["hi"] as Vector3).y, (best["c"] as Vector3).z)


func _report() -> void:
	var g := _grip()
	var ha := rad_to_deg(atan2(steer_axis.y, absf(steer_axis.z)))
	print("\n--- %s (catalog numbers, MODEL space: set \"model_space\": true) ---" % bike_id)
	print("r %.3f  hub_rear %s  hub_front %s  wheelbase %.3f" % [wheel_r, hub_rear, hub_front, hub_rear.z - hub_front.z])
	print("steer_axis %s (head angle %.1f deg)  steer_pivot %s" % [steer_axis, ha, steer_pivot])
	print("swing_pivot %s  bb %s (BB %.0f mm below the hubs)" % [swing_pivot, bb, -bb.y * 1000.0])
	print("crank %.3f  pedals L %s R %s" % [Vector2(pedal_pts[1].y - bb.y, pedal_pts[1].z - bb.z).length(), pedal_pts[0], pedal_pts[1]])
	print("grip %s  grip_half %.3f  (bars %.0f mm)  saddle %s" % [g[0], g[1], float(g[2]) * 1000.0, _saddle()])
	if not link.is_empty():
		var rows := []
		for lift: float in [0.0, 0.05, 0.10, 0.15, 0.17, 0.20]:
			var at := BikeLinkage._at(link, lift)
			var shaft := (at["ShockShaft"] as Transform3D).origin
			var hub := (at["Swingarm"] as Transform3D) * (hub_rear - swing_pivot)
			rows.append("%.0f mm: shock %.1f, axle %.1f back" % [hub.y * 1000.0, Vector2(shaft.z, shaft.y).distance_to(link["u"]) * 1000.0, (hub.z - hub_rear.z) * 1000.0])
		print("linkage %s\n  %s" % [link, "\n  ".join(rows)])
	var cols := []
	for id: String in BikeParts.LIST.map(func(e: Array) -> String: return e[0]):
		if stock.has(id):
			cols.append("\"%s\": \"#%s\"" % [id, (stock[id][0] as Color).to_html(false)])
	print("\"part_stock\": {%s}" % ", ".join(cols))
	print("chainstay (BB to rear hub) %.0f mm" % (Vector2(bb.y, bb.z - hub_rear.z).length() * 1000.0))


# ------------------------------------------------------------------ build

func _pivot(k: int) -> Vector3:
	match k:
		P.SWING: return swing_pivot
		P.REAR_SPIN: return hub_rear
		P.FORK_UPPER, P.BARS: return steer_pivot
		P.FORK_LOWER, P.FRONT_SPIN: return hub_front
		P.CRANKS: return bb
		P.PEDAL_L: return pedal_pts[0]
		P.PEDAL_R: return pedal_pts[1]
		P.STAY, P.ROCKER, P.SHOCK_BODY, P.SHOCK_SHAFT, P.COIL:
			return BikeLinkage.origins(link)[PART_NAMES[k]]
	return Vector3.ZERO


func _build() -> Node3D:
	var root_n := Node3D.new()
	root_n.name = bike_id.capitalize().replace(" ", "")
	var frame := _node(root_n, "Frame", Vector3.ZERO)
	var swing := _node(root_n, "Swingarm", swing_pivot)
	var rw := _node(swing, "RearWheel", hub_rear - swing_pivot)
	var rs := _node(rw, "RearSpin", Vector3.ZERO)
	var steer := _node(root_n, "Steer", steer_pivot)
	var fu := _node(steer, "ForkUpper", Vector3.ZERO)
	var bars := _node(steer, "Bars", Vector3.ZERO)
	var fl := _node(steer, "ForkLower", hub_front - steer_pivot)
	var fw := _node(fl, "FrontWheel", Vector3.ZERO)
	var fs := _node(fw, "FrontSpin", Vector3.ZERO)
	var cr := _node(root_n, "Cranks", bb)
	var pl := _node(cr, "PedalL", pedal_pts[0] - bb)
	var pr := _node(cr, "PedalR", pedal_pts[1] - bb)
	var where := {P.FRAME: frame, P.SWING: swing, P.REAR_SPIN: rs, P.FORK_UPPER: fu, P.BARS: bars,
		P.FORK_LOWER: fl, P.FRONT_SPIN: fs, P.CRANKS: cr, P.PEDAL_L: pl, P.PEDAL_R: pr}
	var chain_at := frame
	var chain_off := Vector3.ZERO
	if not link.is_empty():
		root_n.set_meta("linkage", link)
		var holder := _node(root_n, BikeLinkage.NODE, Vector3.ZERO)
		for k: int in [P.STAY, P.ROCKER, P.SHOCK_BODY, P.SHOCK_SHAFT, P.COIL]:
			if not (parts[k] as Array).is_empty():
				where[k] = _node(holder, PART_NAMES[k], _pivot(k))
		chain_at = _node(holder, "ChainRun", bb)
		chain_off = -bb
	var total := 0
	var src_total := 0
	for k: int in where:
		for pc: Dictionary in parts[k]:
			src_total += int(pc["tris"])
		var mesh := _merge(k)
		if mesh == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = "%sMesh" % PART_NAMES[k]
		mi.mesh = mesh
		(where[k] as Node3D).add_child(mi)
		var t := 0
		for i in mesh.get_surface_count():
			t += mesh.surface_get_array_index_len(i) / 3
		total += t
		print("  %-10s %3d pieces  %7d -> %6d tris" % [PART_NAMES[k], (parts[k] as Array).size(), _tris(k), t])
	var chain := MeshInstance3D.new()
	chain.name = "Chain"
	chain.mesh = _chain_mesh()
	chain.position = chain_off
	chain_at.add_child(chain)
	print("built: %d triangles from %d (chain and %d spokes rebuilt)" % [total, src_total,
		(spokes.get(P.FRONT_SPIN, []) as Array).size() + (spokes.get(P.REAR_SPIN, []) as Array).size()])
	_own(root_n, root_n)
	var packed := PackedScene.new()
	packed.pack(root_n)
	var out := str(cfg["out"])
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var err := ResourceSaver.save(packed, out, ResourceSaver.FLAG_COMPRESS)
	print("saved %s: %s (%d KB)" % [out, error_string(err), FileAccess.get_file_as_bytes(out).size() / 1024])
	return root_n


func _tris(k: int) -> int:
	var t := 0
	for pc: Dictionary in parts[k]:
		t += int(pc["tris"])
	return t


static func _node(parent: Node3D, n: String, pos: Vector3) -> Node3D:
	var x := Node3D.new()
	x.name = n
	x.position = pos
	parent.add_child(x)
	return x


static func _own(n: Node, owner_n: Node) -> void:
	for c in n.get_children():
		c.owner = owner_n
		_own(c, owner_n)


## The game material for a source material on part k: <prefix>_Frame (the frame paint
## material, on the frame and swingarm only: other parts in the same colour keep it) and
## <prefix>_Accent (the fork / shock decals) take the Garage's paint (BikeCatalog "paint");
## the rest are <prefix>_<n>.
##
## A piece of a Garage part (BikeParts) gets its part's own material, named <prefix>_<part>
## (then ~2, ~3 for a part in several colours): BikeParts reads the part off the name.
func _material(src_name: String, k: int, kind := "") -> StandardMaterial3D:
	var frame: bool = src_name == str(cfg["frame_mat"]) and k in FRAME_PARTS and kind == ""
	var key := src_name + ("#frame" if frame else ("#" + kind if kind != "" else ""))
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	var look: Array = (cfg["looks"] as Dictionary).get(src_name, [])
	if look.is_empty():
		var mt: Dictionary = (header.get("materials", {}) as Dictionary).get(src_name, {})
		var kd: Array = mt.get("kd", [0.3, 0.3, 0.3])
		var ns := float(mt.get("ns", 100.0))
		look = [Color(kd[0], kd[1], kd[2]).linear_to_srgb(), 0.6 if ns > 400.0 else 0.2, clampf(1.0 - sqrt(ns / 1000.0), 0.2, 0.9)]
	m.albedo_color = look[0]
	m.metallic = look[1]
	m.roughness = look[2]
	var prefix := str(cfg["prefix"])
	if frame:
		m.resource_name = prefix + "_Frame"
	elif kind == "" and k in FRAME_PARTS and src_name == str(cfg.get("frame_dark", "")):
		m.resource_name = prefix + "_Frame2"
	elif src_name in cfg["accent_mats"]:
		m.resource_name = prefix + "_Accent"
	elif kind != "":
		var same := _mats.keys().filter(func(o: String) -> bool: return o.ends_with("#" + kind)).size()
		m.resource_name = "%s_%s%s" % [prefix, kind, "" if same == 0 else "~%d" % (same + 1)]
	else:
		m.resource_name = "%s_%d" % [prefix, _mats.size()]
	_mats[key] = m
	if frame or src_name in cfg["accent_mats"]:
		print("paint %s: stock colour %s hue %.3f" % [m.resource_name, m.albedo_color.to_html(false), m.albedo_color.h])
	return m


## One surface per material for part k, in its node's space, decimated to KEEP[k].
func _merge(k: int) -> ArrayMesh:
	if (parts[k] as Array).is_empty() and not spokes.has(k):
		return null
	var off := _pivot(k)
	var by_mat := {}                  # material -> [verts, normals, indices]
	for pc: Dictionary in parts[k]:
		var kind: String = pc.get("kind", "")
		var key: String = pc["material"] + "|" + kind
		if kind != "":
			# the Garage's chip shows the part's main colour (its look with the most triangles)
			var col := _material(pc["material"], k, kind).albedo_color
			if not stock.has(kind) or int(pc["tris"]) > int(stock[kind][1]):
				stock[kind] = [col, int(pc["tris"])]
		if not by_mat.has(key):
			by_mat[key] = [PackedVector3Array(), PackedVector3Array(), PackedInt32Array()]
		var acc: Array = by_mat[key]
		var base := (acc[0] as PackedVector3Array).size()
		var v: PackedFloat32Array = pc["v"]
		var n: PackedFloat32Array = pc["n"]
		var vs := PackedVector3Array()
		var ns := PackedVector3Array()
		vs.resize(v.size() / 3)
		ns.resize(v.size() / 3)
		for i in vs.size():
			vs[i] = Vector3(v[i * 3], v[i * 3 + 1], v[i * 3 + 2]) - off
			var nn := Vector3(n[i * 3], n[i * 3 + 1], n[i * 3 + 2])
			ns[i] = nn.normalized() if nn.length_squared() > 1e-8 else Vector3.UP
		var idx: PackedInt32Array = pc["i"]
		var shifted := PackedInt32Array()
		shifted.resize(idx.size())
		# (.obj triangles go round the other way to Godot's: unturned, a bike is drawn inside out)
		for i in range(0, idx.size(), 3):
			shifted[i] = idx[i] + base
			shifted[i + 1] = idx[i + 2] + base
			shifted[i + 2] = idx[i + 1] + base
		# (packed arrays are values: append to a copy and put it back)
		var av: PackedVector3Array = acc[0]
		var an: PackedVector3Array = acc[1]
		var ai: PackedInt32Array = acc[2]
		av.append_array(vs)
		an.append_array(ns)
		ai.append_array(shifted)
		by_mat[key] = [av, an, ai]
	var im := ImporterMesh.new()
	for key: String in by_mat:
		var acc: Array = by_mat[key]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = acc[0]
		arr[Mesh.ARRAY_NORMAL] = acc[1]
		arr[Mesh.ARRAY_INDEX] = acc[2]
		im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, _material(key.get_slice("|", 0), k, key.get_slice("|", 1)), key)
	im.generate_lods(25.0, 60.0, [])
	var out := ArrayMesh.new()
	var keep: float = KEEP.get(k, 0.3)
	for i in im.get_surface_count():
		var key := im.get_surface_name(i)
		var arr := im.get_surface_arrays(i)
		var full: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var best := full
		# the smallest LOD with KEEP of the triangles, or of 6000 if fewer (big parts go further)
		var budget := minf(full.size() * keep * 0.8, 6000 * 3 * keep)
		# tyres (out past 80 % of the wheel's radius): round outlines need far more triangles
		# than the rest of a wheel; at the wheels' budget they come out as polygons
		if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and _radius(arr[Mesh.ARRAY_VERTEX]) > wheel_r * 0.8:
			budget = minf(full.size(), 9000 * 3 * (0.5 if key.ends_with("|sidewall") else float(cfg.get("tyre_detail", 1.0))))
		if key.ends_with("|grips"):
			budget = full.size()          # (thinned out, the bar shows through them)
		for l in im.get_surface_lod_count(i):
			var idx := im.get_surface_lod_indices(i, l)
			if idx.size() >= budget:
				best = idx            # the smallest LOD still above the budget
		arr[Mesh.ARRAY_INDEX] = best
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _compact(arr))
		out.surface_set_material(out.get_surface_count() - 1, im.get_surface_material(i))
	if spokes.has(k):
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _spoke_arrays(spokes[k], Transform3D(Basis(), -off)))
		var sm := StandardMaterial3D.new()
		sm.resource_name = str(cfg["prefix"]) + "_spokes"
		sm.albedo_color = Color(0.2, 0.2, 0.21)
		sm.metallic = 0.8
		sm.roughness = 0.35
		out.surface_set_material(out.get_surface_count() - 1, sm)
	return out


## Largest distance from the node's origin (a wheel's hub) in the wheel plane.
static func _radius(vs: PackedVector3Array) -> float:
	var r := 0.0
	for v in vs:
		r = maxf(r, Vector2(v.y, v.z).length())
	return r


## Drop the vertices a decimated index list no longer uses.
static func _compact(arr: Array) -> Array:
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var remap := PackedInt32Array()
	remap.resize(vs.size())
	remap.fill(-1)
	var nv := PackedVector3Array()
	var nn := PackedVector3Array()
	var ni := PackedInt32Array()
	ni.resize(idx.size())
	for j in idx.size():
		var o := idx[j]
		if remap[o] < 0:
			remap[o] = nv.size()
			nv.append(vs[o])
			nn.append(ns[o])
		ni[j] = remap[o]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = nv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_INDEX] = ni
	return out


static func _spoke_arrays(list: Array, to_local: Transform3D) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r := 0.0011
	for e: Array in list:
		var a: Vector3 = to_local * (e[0] as Vector3)
		var b: Vector3 = to_local * (e[1] as Vector3)
		var ax := (b - a).normalized()
		var x := ax.cross(Vector3.RIGHT if absf(ax.x) < 0.9 else Vector3.UP).normalized()
		var y := ax.cross(x)
		for i in 6:
			var a0 := TAU * i / 6.0
			var a1 := TAU * (i + 1) / 6.0
			var d0 := x * cos(a0) + y * sin(a0)
			var d1 := x * cos(a1) + y * sin(a1)
			for q: Array in [[a, d0], [b, d0], [b, d1], [a, d0], [b, d1], [a, d1]]:
				st.set_normal(q[1])
				st.add_vertex((q[0] as Vector3) + (q[1] as Vector3) * r)
	return st.commit_to_arrays()


## A light chain loop round the chainring and a rear cog (the source chains are 0.4-0.8M
## triangles of single links): a dark band, 6 mm wide, 8 mm deep, on the chainring's line.
func _chain_mesh() -> ArrayMesh:
	var ring := _points(P.CRANKS, func(pc: Dictionary) -> bool:
		var s: Vector3 = pc["size"]
		return s.x < 0.02 and s.y > 0.1 and absf(s.y - s.z) < 0.02)
	var line_x := _centre(ring).x if not ring.is_empty() else 0.05
	var r1 := 0.0
	for p in ring:
		r1 = maxf(r1, Vector2(p.y - bb.y, p.z - bb.z).length())
	r1 = r1 - 0.004 if r1 > 0.05 else 0.075
	var c1 := Vector2(bb.z, bb.y)
	var c2 := Vector2(hub_rear.z, hub_rear.y)
	var r2 := 0.03
	var pts := PackedVector2Array()
	for i in 48:
		var a := TAU * i / 48.0
		pts.append(c1 + Vector2(cos(a), sin(a)) * r1)
		pts.append(c2 + Vector2(cos(a), sin(a)) * r2)
	var hull := Geometry2D.convex_hull(pts)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw := 0.003
	var dep := 0.008
	var centre := (c1 + c2) * 0.5
	for i in hull.size() - 1:
		var a := hull[i]
		var b := hull[i + 1]
		var na := (a - centre).normalized()
		var ai := a - na * dep
		var bi := b - (b - centre).normalized() * dep
		var q := [[Vector3(-hw, a.y, a.x), Vector3(hw, a.y, a.x), Vector3(hw, b.y, b.x), Vector3(-hw, b.y, b.x), Vector3(0, na.y, na.x)],
			[Vector3(-hw, ai.y, ai.x), Vector3(-hw, bi.y, bi.x), Vector3(hw, bi.y, bi.x), Vector3(hw, ai.y, ai.x), Vector3(0, -na.y, -na.x)],
			[Vector3(hw, a.y, a.x), Vector3(hw, ai.y, ai.x), Vector3(hw, bi.y, bi.x), Vector3(hw, b.y, b.x), Vector3.RIGHT],
			[Vector3(-hw, a.y, a.x), Vector3(-hw, b.y, b.x), Vector3(-hw, bi.y, bi.x), Vector3(-hw, ai.y, ai.x), Vector3.LEFT]]
		for f: Array in q:
			st.set_normal(f[4])
			for t in [0, 1, 2, 0, 2, 3]:
				st.add_vertex((f[t] as Vector3) + Vector3(line_x, 0, 0))
	var m := StandardMaterial3D.new()
	m.resource_name = str(cfg["prefix"]) + "_chain"
	stock["chain"] = [Color(0.16, 0.16, 0.17), 1]
	m.albedo_color = Color(0.16, 0.16, 0.17)
	m.metallic = 0.7
	m.roughness = 0.45
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	st.set_material(m)
	return st.commit()


# ------------------------------------------------------------------ check renders

func _render(_rig: Node3D, dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var holder := Node3D.new()
	root.add_child(holder)
	var debug := Node3D.new()
	holder.add_child(debug)
	for k in P.values():
		var mat := StandardMaterial3D.new()
		mat.albedo_color = DEBUG_COLS[k]
		var arrs := []
		for pc: Dictionary in parts[k]:
			var a := []
			a.resize(Mesh.ARRAY_MAX)
			a[Mesh.ARRAY_VERTEX] = _verts(pc)
			a[Mesh.ARRAY_INDEX] = pc["i"]
			arrs.append(a)
		for a: Array in arrs:
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			var mi := MeshInstance3D.new()
			mi.mesh = am
			mi.material_override = mat
			debug.add_child(mi)
	var marks := Node3D.new()
	holder.add_child(marks)
	for pt: Vector3 in [steer_pivot, swing_pivot, bb, hub_rear, hub_front, steer_pivot + steer_axis * 0.3, steer_pivot - steer_axis * 0.6]:
		var s := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = 0.012
		sp.height = 0.024
		s.mesh = sp
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(1, 0, 1)
		sm.no_depth_test = true
		s.material_override = sm
		s.position = pt + Vector3(0.3, 0, 0)
		marks.add_child(s)
	var bike := (load(str(cfg["out"])) as PackedScene).instantiate() as Node3D
	holder.add_child(bike)
	var cam := Camera3D.new()
	root.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.75, 0.78, 0.8)
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.6)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	root.add_child(env)
	var views := {"side": [Vector3(2.6, 0.35, 0), Vector3(0, 0.3, 0)], "fork": [Vector3(0.9, 0.6, -0.9), Vector3(0, 0.4, -0.45)],
		"rear": [Vector3(0.9, 0.4, 1.0), Vector3(0, 0.15, 0.35)], "cranks": [Vector3(0.7, 0.2, 0.3), Vector3(0, 0.0, 0.0)],
		"link": [Vector3(1.05, 0.15, 0.15), Vector3(0, 0.12, 0.2)], "linkl": [Vector3(-1.05, 0.15, 0.15), Vector3(0, 0.12, 0.2)]}
	for pass_i in 3:
		debug.visible = pass_i == 0
		marks.visible = pass_i == 0
		bike.visible = pass_i > 0
		if pass_i == 2:
			# posed like riding: bars 25 deg, fork 80 mm in, swingarm up 6 deg, cranks a quarter turn
			(bike.get_node("Steer") as Node3D).basis = Basis(steer_axis, deg_to_rad(25.0))
			(bike.get_node("Steer/ForkLower") as Node3D).position += steer_axis * 0.08
			if BikeLinkage.has(bike):
				BikeLinkage.pose(bike, 0.12)
			else:
				(bike.get_node("Swingarm") as Node3D).basis = Basis(Vector3.RIGHT, deg_to_rad(6.0))
			(bike.get_node("Cranks") as Node3D).basis = Basis(Vector3.RIGHT, -PI * 0.5)
			for pn in ["Cranks/PedalL", "Cranks/PedalR"]:
				(bike.get_node(pn) as Node3D).basis = Basis(Vector3.RIGHT, PI * 0.5)
		for v: String in views:
			cam.look_at_from_position(views[v][0], views[v][1])
			cam.fov = 40.0
			for i in 4:
				await process_frame
			root.get_viewport().get_texture().get_image().save_png(dir.path_join("%s_%s_%s.png" % [bike_id, ["parts", "bike", "posed"][pass_i], v]))
