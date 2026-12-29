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

enum P { FRAME, SWING, REAR_SPIN, FORK_UPPER, BARS, FORK_LOWER, FRONT_SPIN, CRANKS, PEDAL_L, PEDAL_R, DROP, STAY, ROCKER, SHOCK_BODY, SHOCK_SHAFT, COIL, CHAIN }
const PART_NAMES := ["Frame", "Swingarm", "RearSpin", "ForkUpper", "Bars", "ForkLower", "FrontSpin", "Cranks", "PedalL", "PedalR", "drop", "Stay", "Rocker", "ShockBody", "ShockShaft", "Coil", "ChainRun"]
const DEBUG_COLS := [Color(0.85, 0.2, 0.2), Color(0.6, 0.3, 0.1), Color(0.2, 0.7, 0.2), Color(0.2, 0.5, 1.0),
	Color(1.0, 0.85, 0.1), Color(0.7, 0.2, 0.9), Color(0.1, 0.9, 0.8), Color(1.0, 0.5, 0.0), Color(1, 1, 1), Color(0.5, 0.5, 0.5), Color(0, 0, 0),
	Color(1, 0.4, 0.7), Color(0.4, 0.9, 0.3), Color(0.1, 0.3, 0.6), Color(0.9, 0.6, 0.6), Color(1, 1, 0), Color(0.3, 0.3, 0.3)]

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
	# a motocross bike (from a .glb): its fork is upside down, its rear end a rising-rate linkage
	"varg": {
		"src": "res://assets_src/varg/varg.pieces", "out": "res://assets/varg/varg.scn", "prefix": "M_Varg",
		"frame_mat": "Body", "accent_mats": [], "frame_dark": "Main-Frame",
		"frame_parts": [P.FRAME, P.SWING, P.STAY, P.ROCKER, P.SHOCK_SHAFT, P.FORK_UPPER],   # (its front fender turns with the fork)
		"detail": 1.7, "tyre_detail": 1.6, "spokes_as_is": true,
		"looks": {
			"Body": [Color("#c4161c"), 0.0, 0.30], "Body-white": [Color("#e8e8e6"), 0.0, 0.35],
			"Main-Frame": [Color("#17181a"), 0.25, 0.5], "Black-Seals": [Color("#131314"), 0.0, 0.7],
			"Aluminium": [Color("#a9adb1"), 0.75, 0.42], "Subframe": [Color("#9da2a6"), 0.75, 0.42],
			"Shock-bronze": [Color("#8a7440"), 0.8, 0.38], "Nuts-Bolts": [Color("#8f9596"), 0.8, 0.45],
			"Spring": [Color("#a11217"), 0.35, 0.42], "Shock-sliver": [Color("#8b9298"), 0.7, 0.42],
			"Sproket": [Color("#2b2c2e"), 0.6, 0.5], "Wire": [Color("#d2701f"), 0.0, 0.45],
			"material": [Color("#6f7672"), 0.75, 0.32], "Chrome": [Color("#d9dadb"), 1.0, 0.16],
			"Rubber": [Color("#141413"), 0.0, 0.95], "Rim-Alloy": [Color("#2a2724"), 0.6, 0.38],
			"Disc": [Color("#b0b0b0"), 0.9, 0.3], "Grips": [Color("#2a2a2a"), 0.0, 0.85],
			"Livers": [Color("#2a2c2e"), 0.6, 0.45], "Chain": [Color("#5a5145"), 0.6, 0.45]},
	},
	# Three motorbikes that come textured (obj_bike_pieces.py --uv). "tex": the materials that keep a texture
	# {source material: [the game's material name, albedo, metal / rough texture ("" = none), metallic, roughness]};
	# "metal": metallic and roughness of the plain ones, by the name before a swatch's ":"
	"ktm": {
		"src": "res://assets_src/ktm/ktm.pieces", "out": "res://assets/ktm/ktm.scn", "prefix": "M_Ktm",
		"frame_mat": "T_Orange_Plastics", "accent_mats": [], "frame_more": {"T_Factory": "_Frame2"},
		"frame_parts": [P.FRAME, P.SWING, P.FORK_UPPER, P.FORK_LOWER],
		"detail": 1.5, "tyre_detail": 1.4, "spoke_r": 0.0019,
		"tex": {"T_Factory": ["Graphics", "res://assets/ktm/graphics.png", "", 0.0, 0.32]},
		"metal": {"T_Alloy": [0.75, 0.38], "T_Polymer": [0.0, 0.62]},
		"looks": {"T_Orange_Plastics": [Color("#f55f05"), 0.0, 0.32]},
	},
	"crf": {
		"src": "res://assets_src/crf/crf.pieces", "out": "res://assets/crf/crf.scn", "prefix": "M_Crf",
		"frame_mat": "FORKGUARD", "accent_mats": [], "frame_parts": [P.FRAME, P.FORK_UPPER, P.FORK_LOWER],
		"frame_more": {"FENDERS": "_Frame2", "SHROUDS": "_Frame3", "NUMBERPLATES": "_Frame4"},
		"detail": 1.7, "tyre_detail": 1.4, "spoke_r": 0.0019,
		"tex": {"FENDERS": ["Fenders", "res://assets/crf/fenders.png", "", 0.0, 0.34],
			"SHROUDS": ["Shrouds", "res://assets/crf/shrouds.png", "", 0.0, 0.34],
			"NUMBERPLATES": ["Plates", "res://assets/crf/plates.png", "", 0.0, 0.34]},
		"looks": {"FORKGUARD": [Color("#e30000"), 0.0, 0.34], "METAL": [Color("#8d8f92"), 0.7, 0.42], "HOSE": [Color("#0f0f10"), 0.0, 0.6],
			"RIMS": [Color("#141415"), 0.5, 0.32], "brakes": [Color("#8f9194"), 0.85, 0.32], "TIRE": [Color("#131312"), 0.0, 0.95],
			"FORK": [Color("#a5752a"), 0.8, 0.32], "FORK_LOWERS": [Color("#a5a6a8"), 0.8, 0.35], "BARPAD": [Color("#0f0f10"), 0.0, 0.6],
			"HANDLEBAR": [Color("#17181a"), 0.1, 0.7], "BLACK_PLASTICS": [Color("#161718"), 0.0, 0.5], "SEAT": [Color("#1a1a1b"), 0.0, 0.85],
			"EXHAUST_FLAT": [Color("#6f675b"), 0.85, 0.42], "EXHAUST_SHINE": [Color("#7d6a4c"), 0.9, 0.28], "EXHAUST_BLACK": [Color("#1a1a1a"), 0.2, 0.7],
			"Honda_Red": [Color("#c40808"), 0.2, 0.45]},
	},
	"surron": {
		"src": "res://assets_src/surron/surron.pieces", "out": "res://assets/surron/surron.scn", "prefix": "M_Lbee",
		"frame_mat": "EDirtBike_Chassis", "accent_mats": [], "detail": 1.7, "tyre_detail": 1.2,
		"frame_more": {"EDirtBike_Body": "_Frame2", "EDirtBike_Cockpit": "_Frame3"}, "frame_parts": [P.FRAME, P.SWING, P.FORK_UPPER],
		 "spoke_r": 0.0014, "spokes_as_is": true,
		"tex": {"EDirtBike_Body": ["Body", "res://assets/surron/body.png", "res://assets/surron/body_mr.png", 1.0, 1.0],
			"EDirtBike_Wheels": ["Wheels", "res://assets/surron/wheels.png", "res://assets/surron/wheels_mr.png", 1.0, 1.0],
			"EDirtBike_Cockpit": ["Cockpit", "res://assets/surron/cockpit.png", "res://assets/surron/cockpit_mr.png", 1.0, 1.0],
			"EDirtBike_Chassis": ["Chassis", "res://assets/surron/chassis.png", "res://assets/surron/chassis_mr.png", 1.0, 1.0]},
		"looks": {},
	},
}

## Share of each part's triangles kept (the chain and spokes are rebuilt, so not counted).
const KEEP := {P.FRAME: 0.35, P.SWING: 0.35, P.REAR_SPIN: 0.12, P.FORK_UPPER: 0.35, P.BARS: 0.2, P.FORK_LOWER: 0.35,
	P.FRONT_SPIN: 0.12, P.CRANKS: 0.15, P.PEDAL_L: 0.12, P.PEDAL_R: 0.12,
	P.STAY: 0.35, P.ROCKER: 0.4, P.SHOCK_BODY: 0.35, P.SHOCK_SHAFT: 0.35, P.COIL: 0.4, P.CHAIN: 0.35}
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
var steer_known := false   # _fit_<bike> set the steering axis itself
var pegs := Vector3.ZERO  # the right footpeg (no pedals)
var link := {}            # BikeLinkage's meta
var piece := {}           # id (place in the source file) -> piece
var stock := {}           # Garage part -> [its colour, triangles in it] (BikeCatalog "part_stock")
var _mats := {}
var _images := {}         # texture -> its picture (_seen)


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
		var uv := f.get_buffer(nv * 8).to_float32_array() if header.get("uv", false) else PackedFloat32Array()
		var idx := f.get_buffer(ni * 4).to_int32_array()
		var lo := Vector3(ph["lo"][0], ph["lo"][1], ph["lo"][2])
		var hi := Vector3(ph["hi"][0], ph["hi"][1], ph["hi"][2])
		var pc := {"group": str(ph["group"]), "material": str(ph["material"]), "v": v, "n": n, "i": idx, "uv": uv,
			"lo": lo, "hi": hi, "c": (lo + hi) * 0.5, "size": hi - lo, "tris": ni / 3, "id": id}
		var k: int = call("_part_" + bike_id, pc)
		pc["kind"] = "spokes" if k == P.DROP else call("_kind_" + bike_id, pc, k)
		piece[id] = pc
		if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and not cfg.get("spokes_as_is", false) and _spoke(pc, k):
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


## The Stark Varg MX. Its meshes are one per material, so nearly everything is told by place. The
## drive side is the left.
const VARG := {
	P.FORK_LOWER: [23, 24, 27, 50, 57, 62, 310, 311, 607, 608, 610],
	P.FORK_UPPER: [19, 20, 21, 22, 30, 33, 44, 45, 46, 47, 48, 605, 606, 621, 622, 625, 626],
	P.BARS: [0, 1, 2, 3, 4, 6, 7, 28, 29, 255, 429, 469, 470, 474, 475, 590, 591, 592, 593, 635, 636, 637, 638, 639, 640, 641],
	P.SWING: [15, 16, 25, 31, 32, 34, 35, 36, 54, 55, 65, 483, 528, 529, 609, 628, 629, 630, 631, 632, 633],
	P.STAY: [465, 485, 486], P.ROCKER: [523], P.COIL: [484],
	P.SHOCK_BODY: [61, 63, 246, 247, 471, 478, 482, 513, 514, 516, 527, 588, 589],
	P.SHOCK_SHAFT: [479, 480, 481, 525, 554],
	P.CRANKS: [58, 308, 309],              # the front sprocket: turned by the motor
	P.DROP: [526, 582],                    # the rocker's plates: made new, with its third corner (_fit_varg)
}

func _part_varg(pc: Dictionary) -> int:
	var id := int(pc["id"])
	for k: int in VARG:
		if id in VARG[k]:
			return k
	var c: Vector3 = pc["c"]
	var size: Vector3 = pc["size"]
	var m: String = pc["material"]
	var longest := maxf(size.x, maxf(size.y, size.z))
	if m == "Chain" or (absf(c.x + 0.081) < 0.0125 and longest < 0.035 and size.x < 0.018 and m in ["Black-Seals", "Shock-sliver"]):
		return P.CHAIN
	for w: Array in [[hub_front, P.FRONT_SPIN], [hub_rear, P.REAR_SPIN]]:
		if absf(c.x) < 0.083 and Vector2(c.y, c.z - (w[0] as Vector3).z).length() + maxf(size.y, size.z) * 0.5 < 0.36:
			return w[1]
	return P.FRAME


## The KTM 450 SX-F: its meshes are assemblies, told by name; the linkage's pieces by number.
const KTM := {
	P.FRONT_SPIN: ["Object_30", "Object_31"], P.REAR_SPIN: ["Object_49", "Object_50"],
	P.FORK_LOWER: ["Object_27", "Object_28", "Object_33", "Object_34", "Object_35", "Object_38", "Object_39", "Object_40"],
	P.FORK_UPPER: ["Object_24", "Object_25", "Object_43", "Object_44", "Object_45", "Object_21"],
	P.BARS: ["Object_5", "Object_7", "Object_15", "Object_19"],
	P.SWING: ["Object_68", "Object_69"], P.CHAIN: ["Object_17"], P.SHOCK_BODY: ["Object_65", "Object_66"],
	P.DROP: ["Object_6", "Object_13", "Object_22", "Object_36", "Object_41", "Object_70", "Object_73"],      # stickers (sponsors' logos)
}

func _part_ktm(pc: Dictionary) -> int:
	var id := int(pc["id"])
	var g: String = pc["group"]
	var c: Vector3 = pc["c"]
	var k := P.FRAME
	for q: int in KTM:
		if g in KTM[q]:
			k = q
	if (g in ["Object_25", "Object_28"] and pc["material"].get_slice(":", 1) in ["4", "5", "6", "7", "10"]) or id in [1542, 1553, 1565, 1569]:
		return P.DROP                           # (... and on the fork and the shock)
	if k == P.SWING:
		if id == 1296: return P.ROCKER
		if id == 1297: return P.STAY
		if absf(c.z - 0.340) < 0.008 and absf(c.y - 0.001) < 0.006 and (pc["size"] as Vector3).y < 0.035: return P.ROCKER
	if k == P.SHOCK_BODY:
		if id == 1398: return P.COIL
		if c.y < 0.112 or id == 1418: return P.SHOCK_SHAFT
	if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and pc["material"] == "T_Polymer:5":
		return P.DROP                           # (lettering on the tyres)
	if g in ["Object_9", "Object_10"] and pc["material"] in ["T_Polymer:5", "T_Polymer:8", "T_Polymer:10"]:
		return P.DROP                           # (... on the engine covers)
	return k


## The Honda CRF450R: every part is its own mesh, named after what it is.
const CRF := [
	["FRONT TIRE", P.FRONT_SPIN], ["REAR RIM.001", P.FRONT_SPIN], ["REAR TIRE", P.REAR_SPIN], ["REAR RIM", P.REAR_SPIN],
	["FORK LOWERS", P.FORK_LOWER], ["Circle.010", P.FORK_LOWER], ["Circle.011", P.FORK_LOWER], ["Cylinder.001", P.FORK_LOWER],
	["FORK UPPERS", P.FORK_UPPER], ["Circle.012", P.FORK_UPPER], ["FRAME.001", P.FORK_UPPER],
	["HANDLEBARS", P.BARS], ["BARPAD", P.BARS], ["BezierCurve.005", P.BARS], ["BezierCurve.006", P.BARS], ["BezierCurve.007", P.BARS], ["BezierCurve.008", P.BARS],
	["SWINGARM", P.SWING], ["Circle.007", P.SWING], ["Circle.008", P.SWING], ["Cylinder.002", P.SWING], ["BezierCurve.010", P.SWING],
	["Circle.003", P.ROCKER], ["Circle.009", P.ROCKER], ["Circle.004", P.STAY], ["Circle.014", P.SHOCK_SHAFT], ["Circle.002", P.SHOCK_BODY],
	["Spiral", P.COIL], ["Circle.005", P.CHAIN], ["FRONT SPROCKET", P.CRANKS],
]

func _part_crf(pc: Dictionary) -> int:
	var g: String = pc["group"]
	if pc["material"] in ["FENDERS", "NUMBERPLATES"]:
		return P.FORK_UPPER if (pc["c"] as Vector3).z < -0.2 else P.FRAME
	for q: Array in CRF:
		if g.begins_with(q[0]):
			return q[1]
	return P.FRAME


## The Surron Light Bee: meshes named after what they are; its fork and rear linkage by place.
func _part_surron(pc: Dictionary) -> int:
	var id := int(pc["id"])
	var c: Vector3 = pc["c"]
	if id == 80:
		return P.DROP                           # (the side stand's spring: nothing it hangs on is there to see)
	match String(pc["group"]):
		"FrontTire", "FrontWheel": return P.FRONT_SPIN
		"RearTire", "RearWheel": return P.REAR_SPIN
		"Handlebar", "Dash": return P.BARS
		"FrontFairing", "HeadlightLens": return P.FORK_UPPER
		"Chain": return P.CHAIN
		"Swingarm": return P.SWING
		"Fork": return P.FORK_LOWER if c.z < -0.5 else P.FORK_UPPER
		"Suspension":
			if id in [200, 1656]: return P.STAY
			if id in [447, 1430, 217, 185, 1828]: return P.ROCKER
			if id in [222, 1546, 227, 189, 1777]: return P.SWING
			if id == 602: return P.COIL
			return P.SHOCK_SHAFT if id in [635, 679, 1146, 916] else P.SHOCK_BODY
	return P.FRAME


# ------------------------------------------------------------------ Garage parts (BikeParts ids; "" = none)

func _kind_ktm(pc: Dictionary, k: int) -> String:
	var g: String = pc["group"]
	var m: String = pc["material"]
	var size: Vector3 = pc["size"]
	var c: Vector3 = pc["c"]
	if m in ["T_Factory", "T_Orange_Plastics"]: return ""
	if k == P.FRONT_SPIN or k == P.REAR_SPIN:
		if m.begins_with("T_Polymer"): return "cassette" if c.x < -0.06 else "tread"
		if m == "T_Alloy:12": return "rim"
		if m == "T_Alloy:9": return "rotor"
		return "hub" if Vector2(c.y, c.z - (hub_front if k == P.FRONT_SPIN else hub_rear).z).length() < 0.08 else "spokes"
	match k:
		P.CHAIN: return "chain"
		P.COIL: return "spring"
		P.SHOCK_BODY, P.SHOCK_SHAFT: return "shock"
		P.FORK_UPPER: return "crown" if g == "Object_24" and not m == "T_Alloy:9" else ("cables" if m == "T_Alloy:9" or size.y > 0.08 else "")
		P.FORK_LOWER: return "stanchion" if m == "T_Alloy:2" else ("cables" if m == "T_Alloy:9" else ("caliper" if m == "T_Alloy:15" else ("lowers" if m.begins_with("T_Alloy") else "")))
		P.BARS:
			if m == "T_Polymer:12": return "grips"
			if g in ["Object_15", "Object_19"]: return "levers"
			if g == "Object_7": return "stem" if absf(c.x - 0.0075) < 0.1 else "levers"
			if absf(size.x) > 0.7: return "bar"
			return "cables" if size.y > 0.15 else ("levers" if absf(c.x) > 0.12 else "")
		P.SWING: return "caliper" if m == "T_Alloy:15" else ""
	if g == "Object_12" and m == "T_Alloy:1" and absf(c.x) > 0.13: return "pedals"
	if g == "Object_10" and int(pc["tris"]) > 5000 and c.y > 0.58 and c.z > 0.2: return "saddle"
	return ""


func _kind_crf(pc: Dictionary, k: int) -> String:
	var g: String = pc["group"]
	var m: String = pc["material"]
	if m in ["FENDERS", "SHROUDS", "NUMBERPLATES", "FORKGUARD"]: return ""
	if m == "SEAT": return "saddle"
	if m == "HOSE": return "cables"
	if k == P.FRONT_SPIN or k == P.REAR_SPIN:
		if m == "TIRE": return "tread"
		if m == "brakes": return "rotor"
		if m == "FORK": return "cassette"
		var size: Vector3 = pc["size"]
		if size.y > 0.4: return "rim"
		if (pc["c"] as Vector3).x < -0.065: return "cassette"
		return "hub" if int(pc["tris"]) > 100 else "spokes"
	match k:
		P.CHAIN: return "chain"
		P.CRANKS: return "chainring"
		P.COIL: return "spring"
		P.SHOCK_BODY, P.SHOCK_SHAFT: return "shock"
		P.FORK_UPPER: return "" if g.begins_with("FRAME") else "crown"
		P.FORK_LOWER: return "stanchion" if m == "RIMS" else ("caliper" if g.begins_with("Cylinder.001") else "lowers")
		P.BARS: return "grips" if g.begins_with("HANDLEBARS.002") else ("bar" if g.begins_with("HANDLEBARS_") else ("levers" if g.begins_with("HANDLEBARS") else ""))
		P.SWING: return "caliper" if g.begins_with("Cylinder.002_METAL") else ""
	return "pedals" if g.begins_with("Plane.001") else ""


func _kind_surron(pc: Dictionary, k: int) -> String:
	var id := int(pc["id"])
	var g: String = pc["group"]
	var size: Vector3 = pc["size"]
	match g:
		"FrontTire", "RearTire": return "tread"
		"Seat": return "saddle"
		"Handlebar": return "bar" if id == 3 else ("grips" if id in [2, 2023, 0, 2024] else "levers")
	if k == P.FRONT_SPIN or k == P.REAR_SPIN:
		if size.y > 0.4: return "rim"
		if id == 1758: return "cassette"
		if id in [230, 261]: return "rotor"
		return "hub"
	match k:
		P.CHAIN: return "chain"
		P.COIL: return "spring"
		P.SHOCK_BODY, P.SHOCK_SHAFT: return "shock"
		P.FORK_UPPER: return ("cables" if id in [99, 132] else "crown") if g == "Fork" else ""
		P.FORK_LOWER: return "stanchion" if id in [72, 1930] else ("caliper" if id in [155, 355, 175, 147, 148] else "lowers")
		P.SWING: return "caliper" if id in [149, 263] else ""
	return "pedals" if id in [19, 1990] else ""


func _kind_varg(pc: Dictionary, k: int) -> String:
	var id := int(pc["id"])
	var m: String = pc["material"]
	var size: Vector3 = pc["size"]
	if id in [8, 429]: return "cables"
	if id == 9: return "saddle"
	if id in [5, 634]: return "pedals"
	if id in [23, 27, 607, 610, 57, 62, 50]: return "lowers"
	if id in [310, 311, 609]: return "caliper"
	if id in [312, 313]: return "cassette"
	if k == P.CRANKS: return "chainring"
	if k == P.CHAIN: return "chain"
	if k == P.COIL: return "spring"
	if k == P.SHOCK_BODY or k == P.SHOCK_SHAFT: return "shock"
	if k == P.FORK_UPPER: return "" if id in [19, 20] else "crown"
	match m:
		"Rubber": return "tread"
		"Rim-Alloy": return "rim"
		"Disc": return "rotor"
		"Chrome": return "stanchion" if k == P.FORK_LOWER else ""
		"Grips": return "grips"
		"Livers": return "levers"
		"Wire": return "cables"
	if k == P.BARS:
		return "bar" if id == 3 else ("stem" if id in [28, 29, 469, 470, 590, 591] else ("levers" if absf((pc["c"] as Vector3).x) > 0.15 else "stem"))
	if k == P.FRONT_SPIN or k == P.REAR_SPIN:
		return "spokes" if size.x < 0.075 and maxf(size.y, size.z) > 0.09 else "hub"
	return ""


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


## Stark Varg MX, 118 kg: 310 mm of KYB fork (48 mm, upside down), 303 mm of rear travel from a
## 469 x 127 mm shock, 27 deg rake, 1487 mm wheelbase, 80/100-21 and 110/90-19 tyres. The model is
## the right shape and topped out, with these put right:
##  - its fork stands at 25.4 deg: turned to 27 about the head tube, and slid down in its clamps
##    until the axles are level again. That makes it 2 % long: scaled back to the real wheelbase,
##    which brings the front tyre to the real 347 mm; the rear one is grown to its own 340.
##  - its linkage is drawn with the rod and the rocker on one bolt, so it could never move. The
##    rocker gets its third corner: where the rod has to be for the real 127 mm of shock over the
##    303 mm of wheel.
func _fit_varg() -> void:
	const RAKE := 27.0
	const WHEELBASE := 1.487
	const REAR_R := 0.340
	const SHOCK := 0.469
	const TRAVEL := 0.303
	# --- the fork
	var stub: Vector3 = piece[515]["c"]            # the head tube
	var leg := _axis(_verts(piece[22]))
	var now := atan2(leg.z, leg.y)
	var by := deg_to_rad(RAKE) - now
	var turn := Basis(Vector3.RIGHT, by)
	var front := [P.FORK_UPPER, P.BARS, P.FORK_LOWER, P.FRONT_SPIN]
	_warp(front, func(p: Vector3) -> Vector3: return stub + turn * (p - stub))
	_turn_normals(front, turn)
	var hub := stub + turn * (hub_front - stub)
	steer_axis = Vector3(0, cos(deg_to_rad(RAKE)), sin(deg_to_rad(RAKE)))
	var slide := -steer_axis * (hub.y / steer_axis.y)
	# (the legs slide in the clamps: tubes, guards, wheel; the clamps, bars and fender stay)
	_warp([P.FORK_LOWER, P.FRONT_SPIN], func(p: Vector3) -> Vector3: return p + slide)
	_warp([P.FORK_UPPER], func(p: Vector3) -> Vector3: return p + slide,
		func(pc: Dictionary) -> bool: return int(pc["id"]) in [21, 22, 605, 606])
	hub += slide
	hub_front = Vector3(0, 0, hub.z)
	print("varg: fork turned %.2f deg, slid %.1f mm" % [rad_to_deg(by), slide.length() * 1000.0])
	# --- the size
	var k := WHEELBASE / (hub_rear.z - hub_front.z)
	var all := P.values().filter(func(p: int) -> bool: return p != P.DROP)
	_warp(all, func(p: Vector3) -> Vector3: return p * k)
	hub_rear *= k
	hub_front *= k
	_recentre()
	var shift := hub_rear.z - 0.7435 * k            # (what _recentre moved everything by)
	var pin := func(id: int) -> Vector2:
		var c: Vector3 = piece[id]["c"]
		return Vector2(c.z, c.y)
	steer_pivot = piece[515]["c"]
	steer_known = true
	# the rear tyre: rubber only, from the rim out
	var r0 := 0.0
	for p in _verts(piece[432]):
		r0 = maxf(r0, Vector2(p.y, p.z - hub_rear.z).length())
	var rim := r0 * 0.735
	_warp([P.REAR_SPIN], func(p: Vector3) -> Vector3:
		var q := Vector2(p.y, p.z - hub_rear.z)
		var r := q.length()
		var to := r * (rim + (r - rim) * (REAR_R - rim) / (r0 - rim)) / r if r > rim else r
		return Vector3(p.x, q.x * to / r, hub_rear.z + q.y * to / r) if r > 0.001 else p,
		func(pc: Dictionary) -> bool: return int(pc["id"]) == 432)
	wheel_r = 0.344
	# --- the linkage
	var a: Vector2 = pin.call(55)
	var rk := pin.call(483) as Vector2               # the rocker's bolt in the swingarm's lug
	var f: Vector2 = pin.call(465)
	var u: Vector2 = pin.call(514)
	var d: Vector2 = pin.call(523)
	var line := (d - u).normalized()
	var longer := SHOCK - u.distance_to(d)
	_shift([P.SHOCK_BODY], -line * longer * 0.5)
	_shift([P.SHOCK_SHAFT, P.ROCKER], line * longer * 0.5)
	u -= line * longer * 0.5
	d += line * longer * 0.5
	link = {"kind": "mx", "a": a, "w": Vector2(hub_rear.z, 0.0), "f": f, "k": rk, "d": d, "u": u, "high": TRAVEL + 0.015,
		"b": rk + Vector2(0.01424, -0.04240), "bb": pin.call(309)}
	# the rod turns down to its new bolt, and gets longer between its eyes
	var b: Vector2 = link["b"]
	var was := (rk - f).normalized()
	var to := (b - f).normalized()
	var more := f.distance_to(b) - f.distance_to(rk)
	var ang := was.angle_to(to)
	_warp([P.STAY], func(p: Vector3) -> Vector3:
		var q := Vector2(p.z, p.y) - f
		var t := smoothstep(0.02, f.distance_to(rk) - 0.02, q.dot(was))
		q = f + (q + was * more * t).rotated(ang)
		return Vector3(p.x, q.y, q.x))
	_turn_normals([P.STAY], Basis(Vector3.RIGHT, -ang))
	# the rocker: two plates round its three bolts
	for side: float in [-1.0, 1.0]:
		parts[P.ROCKER].append(_plate([rk, b, d], [0.0155, 0.0135, 0.0165], side * 0.0135 + 0.0015, 0.0075))
	parts[P.ROCKER].append(_pin_piece(b, 0.0065, 0.046))
	parts[P.ROCKER].append(_pin_piece(rk, 0.0070, 0.034))
	# the coil, between its two seats
	var c0 := INF
	var c1 := -INF
	for p in _points(P.COIL):
		var t := (Vector2(p.z, p.y) - u).dot(line)
		c0 = minf(c0, t)
		c1 = maxf(c1, t)
	# (the shaft's seat moved down with the shaft: the coil reaches it)
	var s0 := c0 - longer * 0.5
	var grow := (c1 - c0 + longer) / (c1 - c0)
	_warp([P.COIL], func(p: Vector3) -> Vector3:
		var t := (Vector2(p.z, p.y) - u).dot(line)
		var move := line * (s0 + longer * 0.5 + (t - c0) * grow - longer * 0.5 - t)
		return p + Vector3(0, move.y, move.x))
	link["coil"] = [c0 - longer * 0.5, c0 - longer * 0.5 + (c1 - c0) * grow]
	# --- hoses that go from one moving part to another are cut where they pass between them
	_split(429, P.BARS, P.FORK_LOWER, func(p: Vector3) -> bool: return p.y < 0.31 * k)
	var over: Dictionary = _split(429, P.BARS, P.FORK_UPPER, func(p: Vector3) -> bool: return p.y < 0.80 * k)
	over["kind"] = "cables"
	_split(8, P.FRAME, P.BARS, func(p: Vector3) -> bool: return p.y > 0.70 * k and p.z < -0.17 + shift)
	_split(8, P.FRAME, P.SWING, func(p: Vector3) -> bool: return p.y < 0.24 * k and p.z > 0.20 + shift)
	# seals and guards reach down the legs as slivers: only what's on the tube turns with it
	for id: int in [21, 605]:
		_split(id, P.FORK_UPPER, P.DROP, func(p: Vector3) -> bool: return p.y < 0.285 * k)
	# the frame's casting by the pegs is inside out; the plastics are sheets, seen from both sides
	_turn_out(17)
	piece[17]["fine"] = true
	for id: int in [10, 12, 19, 20, 27, 53, 610]:
		piece[id]["both"] = true         # (_merge gives them a back)
	var peg: Vector3 = piece[634]["c"]
	pegs = Vector3(peg.x, (piece[634]["hi"] as Vector3).y, peg.z)


## KTM 450 SX-F 2026, at its real size as it is: wheelbase 1493 mm (58.8 in), 26.1 deg rake, 22 mm of
## triple clamp offset, 310 / 300 mm of travel. Its linkage has all its bolts where they go.
func _fit_ktm() -> void:
	_centre_x(0.0075)
	_fit_mx([2442, 2443], Vector2(-0.3075, 0.782), {"a": Vector2(0.177, 0.129), "f": Vector2(0.198, 0.051), "k": Vector2(0.340, 0.048),
		"b": Vector2(0.340, 0.001), "d": Vector2(0.273, -0.003), "u": Vector2(0.135, 0.420), "bb": Vector2(0.101, 0.1365)}, 0.300)
	pegs = Vector3(0.152, 0.089, 0.172)
	wheel_r = (0.3378 + 0.3445) * 0.5


## Honda CRF450R, scaled to its real 1481 mm wheelbase (58.3 in); 27.1 deg rake, 310 / 315 mm of
## travel. Its Pro-Link has all its bolts where they go too.
func _fit_crf() -> void:
	_fit_mx(_ids("FORK UPPERS_FORK_0"), Vector2(-0.3505, 0.683), {"a": Vector2(0.1735, 0.140), "f": Vector2(0.1715, 0.062), "k": Vector2(0.332, 0.0515),
		"b": Vector2(0.327, 0.006), "d": Vector2(0.2605, 0.0205), "u": Vector2(0.1635, 0.396), "bb": Vector2(0.1135, 0.137)}, 0.315)
	# the front brake's hose: the bars' end of it stays with them
	_split(_ids("BezierCurve.008")[0], P.BARS, P.FORK_LOWER, func(p: Vector3) -> bool: return p.y < 0.27)
	pegs = Vector3(0.145, 0.069, 0.165)
	wheel_r = (0.3356 + 0.3502) * 0.5


## Surron Light Bee, scaled to its real 1260 mm wheelbase; 200 / 210 mm of travel from an 85 mm stroke.
func _fit_surron() -> void:
	_fit_mx([45, 1903], Vector2(-0.297, 0.5145), {"a": Vector2(0.1695, 0.1165), "f": Vector2(0.172, 0.2115), "k": Vector2(0.284, 0.174),
		"b": Vector2(0.294, 0.222), "d": Vector2(0.261, 0.157), "u": Vector2(0.112, 0.338), "bb": Vector2(0.032, 0.077)}, 0.210)
	for id: int in [99, 132]:
		_split(id, P.FORK_UPPER, P.FORK_LOWER, func(p: Vector3) -> bool: return p.y < 0.30)
	pegs = Vector3(0.155, 0.027, 0.186)
	wheel_r = (0.3025 + 0.3066) * 0.5


## A motorbike whose model is right as it is. `tubes`: the fork's outer tubes (they give the rake);
## `stem`: a point (z, y) on the steering axis; `bolts`: BikeLinkage's "mx" pivots.
func _fit_mx(tubes: Array, stem: Vector2, bolts: Dictionary, travel: float) -> void:
	var ps := PackedVector3Array()
	for id: int in tubes:
		var side := _verts(piece[id])
		var mid := _centre(side)
		for p in side:
			ps.append(p - Vector3(mid.x, 0, 0))
	steer_axis = _axis(ps)
	steer_axis.x = 0.0
	steer_axis = steer_axis.normalized()
	steer_pivot = Vector3(0, stem.y, stem.x)
	steer_known = true
	print("%s: rake %.2f deg, trail %.0f mm" % [bike_id, rad_to_deg(atan2(steer_axis.z, steer_axis.y)),
		(steer_pivot.z + (steer_pivot.y + 0.345) * steer_axis.z / steer_axis.y * -1.0 - hub_front.z) * -1000.0])
	link = {"kind": "mx", "w": Vector2(hub_rear.z, 0.0), "high": travel + 0.015}
	link.merge(bolts)
	var u: Vector2 = link["u"]
	var line := ((link["d"] as Vector2) - u).normalized()
	var c0 := INF
	var c1 := -INF
	for p in _points(P.COIL):
		var t := (Vector2(p.z, p.y) - u).dot(line)
		c0 = minf(c0, t)
		c1 = maxf(c1, t)
	link["coil"] = [c0, c1]


func _ids(group: String) -> Array:
	return piece.keys().filter(func(i: int) -> bool: return String(piece[i]["group"]).begins_with(group))


## The bike's middle is `x` off the model's: put it at 0.
func _centre_x(x: float) -> void:
	_warp(P.values().filter(func(k: int) -> bool: return k != P.DROP), func(p: Vector3) -> Vector3: return p - Vector3(x, 0, 0))


## Move whole parts by (z, y).
func _shift(ks: Array, by: Vector2) -> void:
	_warp(ks, func(p: Vector3) -> Vector3: return p + Vector3(0, by.y, by.x))


func _turn_normals(ks: Array, turn: Basis) -> void:
	for k: int in ks:
		for pc: Dictionary in parts[k]:
			var n: PackedFloat32Array = pc["n"]
			for i in range(0, n.size(), 3):
				var q := turn * Vector3(n[i], n[i + 1], n[i + 2])
				n[i] = q.x
				n[i + 1] = q.y
				n[i + 2] = q.z
			pc["n"] = n


## A new piece from flat faces (each a fan of points, seen from outside anticlockwise).
func _made(faces: Array, material: String) -> Dictionary:
	var v := PackedFloat32Array()
	var n := PackedFloat32Array()
	var idx := PackedInt32Array()
	var lo := Vector3.INF
	var hi := -Vector3.INF
	for face: PackedVector3Array in faces:
		var nn := (face[1] - face[0]).cross(face[2] - face[0]).normalized()
		var base := v.size() / 3
		for p in face:
			v.append_array([p.x, p.y, p.z])
			n.append_array([nn.x, nn.y, nn.z])
			lo = lo.min(p)
			hi = hi.max(p)
		for i in range(1, face.size() - 1):
			idx.append_array([base, base + i, base + i + 1])
	return {"group": "made", "material": material, "v": v, "n": n, "i": idx, "lo": lo, "hi": hi, "c": (lo + hi) * 0.5,
		"size": hi - lo, "tris": idx.size() / 3, "id": -1, "kind": ""}


## A plate round some bolts (z, y), each with its own radius, `half` thick either side of x.
func _plate(bolts: Array, radii: Array, x: float, half: float) -> Dictionary:
	var pts := PackedVector2Array()
	for i in bolts.size():
		for j in 20:
			pts.append((bolts[i] as Vector2) + Vector2.from_angle(TAU * j / 20.0) * float(radii[i]))
	return _prism(Geometry2D.convex_hull(pts), x, half, "Aluminium")


func _pin_piece(at: Vector2, r: float, half: float) -> Dictionary:
	var pts := PackedVector2Array()
	for j in 14:
		pts.append(at + Vector2.from_angle(TAU * j / 14.0) * r)
	return _prism(Geometry2D.convex_hull(pts), 0.0015, half, "Nuts-Bolts")


## An outline (z, y) pulled out along x.
func _prism(hull: PackedVector2Array, x: float, half: float, material: String) -> Dictionary:
	var ring := hull.slice(0, hull.size() - 1)          # (a hull repeats its first point)
	var area := 0.0
	for i in ring.size():
		area += ring[i].cross(ring[(i + 1) % ring.size()])
	if area < 0.0:
		ring.reverse()                                    # now from +z towards +y
	var left := PackedVector3Array()
	var right := PackedVector3Array()
	for p in ring:
		left.append(Vector3(x - half, p.y, p.x))
		right.append(Vector3(x + half, p.y, p.x))
	var faces := [left]
	var back := right.duplicate()
	back.reverse()
	faces.append(back)
	for i in ring.size():
		var j := (i + 1) % ring.size()
		faces.append(PackedVector3Array([left[i], right[i], right[j], left[j]]))
	for i in faces.size():
		# (outward: away from the middle)
		var face: PackedVector3Array = faces[i]
		var mid := Vector3.ZERO
		for p in face:
			mid += p / face.size()
		var centre := Vector3(x, 0, 0)
		for p in ring:
			centre += Vector3(0, p.y, p.x) / ring.size()
		if (face[1] - face[0]).cross(face[2] - face[0]).dot(mid - centre) < 0.0:
			face.reverse()
			faces[i] = face
	return _made(faces, material)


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
	if steer_known:
		# (a motocross bike: no pedals; the "bottom bracket" is the front sprocket)
		var at: Vector2 = link["bb"]
		bb = Vector3(0, at.y, at.x)
		pedal_pts = [bb, bb]
		swing_pivot = Vector3(0, (link["a"] as Vector2).y, (link["a"] as Vector2).x)
		return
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
		if not ("Grips" in str(pc["group"]) or "Grips" in str(pc["material"]) or pc["kind"] == "grips") or (pc["size"] as Vector3).x < 0.08:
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
		if (str(pc["group"]).begins_with("Seat") or pc["kind"] == "saddle") and (pc["size"] as Vector3).z > 0.15:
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
		if link.get("kind", "") == "mx":
			for lift: float in [0.0, 0.05, 0.105, 0.15, 0.20, 0.25, 0.303]:
				rows.append("%.0f mm: shock in %.1f, leverage %.2f" % [lift * 1000.0, BikeLinkage.stroke(link, lift) * 1000.0, BikeLinkage.leverage(link, lift)])
			print("pegs %s" % pegs)
			print("stroke_mm %s   (BikeCatalog \"springs\")" % [range(7).map(func(i: int) -> float: return snappedf(BikeLinkage.stroke(link, 0.303 * i / 6.0) * 1000.0, 0.1))])
		for lift: float in [0.0, 0.05, 0.10, 0.15, 0.17, 0.20] if rows.is_empty() else []:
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
		P.STAY, P.ROCKER, P.SHOCK_BODY, P.SHOCK_SHAFT, P.COIL, P.CHAIN:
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
		if not (parts[P.CHAIN] as Array).is_empty():
			where[P.CHAIN] = chain_at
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
	if (parts[P.CHAIN] as Array).is_empty():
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
	var painted: Array = cfg.get("frame_parts", FRAME_PARTS)
	var more: Dictionary = cfg.get("frame_more", {})      # (paint spread over several textures: one material each)
	var frame: bool = (src_name == str(cfg["frame_mat"]) or more.has(src_name)) and k in painted and kind == ""
	var key := src_name + ("#frame" if frame else ("#" + kind if kind != "" else ""))
	if _mats.has(key):
		return _mats[key]
	var m := StandardMaterial3D.new()
	var look: Array = (cfg["looks"] as Dictionary).get(src_name, [])
	var tex: Array = cfg.get("tex", {}).get(src_name, [])
	if not tex.is_empty():
		look = [Color.WHITE, tex[3], tex[4]]
		m.albedo_texture = load(tex[1])
		if tex[2] != "":
			m.metallic_texture = load(tex[2])
			m.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
			m.roughness_texture = m.metallic_texture
			m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	if look.is_empty():
		var mt: Dictionary = (header.get("materials", {}) as Dictionary).get(src_name, {})
		var kd: Array = mt.get("kd", [0.3, 0.3, 0.3])
		var ns := float(mt.get("ns", 100.0))
		look = [Color(kd[0], kd[1], kd[2]).linear_to_srgb(), 0.6 if ns > 400.0 else 0.2, clampf(1.0 - sqrt(ns / 1000.0), 0.2, 0.9)]
		if cfg.get("metal", {}).has(src_name.get_slice(":", 0)):
			look = [look[0]] + cfg["metal"][src_name.get_slice(":", 0)]
	m.albedo_color = look[0]
	m.metallic = look[1]
	m.roughness = look[2]
	var prefix := str(cfg["prefix"])
	if frame:
		m.resource_name = prefix + str(more.get(src_name, "_Frame"))
	elif kind == "" and k in FRAME_PARTS and src_name == str(cfg.get("frame_dark", "")):
		m.resource_name = prefix + "_Frame2"
	elif src_name in cfg["accent_mats"]:
		m.resource_name = prefix + "_Accent"
	elif kind != "":
		var same := _mats.keys().filter(func(o: String) -> bool: return o.ends_with("#" + kind)).size()
		m.resource_name = "%s_%s%s" % [prefix, kind, "" if same == 0 else "~%d" % (same + 1)]
	elif not tex.is_empty():
		m.resource_name = "%s_%s" % [prefix, tex[0]]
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
		var key: String = pc["material"] + "|" + kind + ("|both" if pc.get("both", false) else ("|fine" if pc.get("fine", false) else ""))
		if kind != "":
			# the Garage's chip shows the part's main colour (its look with the most triangles)
			var col := _seen(pc, _material(pc["material"], k, kind))
			if not stock.has(kind) or int(pc["tris"]) > int(stock[kind][1]):
				stock[kind] = [col, int(pc["tris"])]
		if not by_mat.has(key):
			by_mat[key] = [PackedVector3Array(), PackedVector3Array(), PackedInt32Array(), PackedVector2Array()]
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
		var auv: PackedVector2Array = acc[3]
		if cfg.get("tex", {}).has(pc["material"]):
			var uv: PackedFloat32Array = pc["uv"]
			for i in vs.size():
				auv.append(Vector2(uv[i * 2], uv[i * 2 + 1]))
		by_mat[key] = [av, an, ai, auv]
	var im := ImporterMesh.new()
	for key: String in by_mat:
		var acc: Array = by_mat[key]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = acc[0]
		arr[Mesh.ARRAY_NORMAL] = acc[1]
		arr[Mesh.ARRAY_INDEX] = acc[2]
		if not (acc[3] as PackedVector2Array).is_empty():
			arr[Mesh.ARRAY_TEX_UV] = acc[3]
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
		var budget := minf(full.size() * keep * 0.8, 6000 * 3 * keep * float(cfg.get("detail", 1.0)))
		if cfg.has("detail") and full.size() < 1200 * 3:
			budget = full.size() * 0.8      # (small ones: whole)
		# tyres (out past 80 % of the wheel's radius): round outlines need far more triangles
		# than the rest of a wheel; at the wheels' budget they come out as polygons
		if (k == P.FRONT_SPIN or k == P.REAR_SPIN) and _radius(arr[Mesh.ARRAY_VERTEX]) > wheel_r * 0.8:
			budget = minf(full.size(), 9000 * 3 * (0.5 if key.ends_with("|sidewall") else float(cfg.get("tyre_detail", 1.0))))
		if key.ends_with("|fine"):
			budget = 5000 * 3
		if key.ends_with("|grips") and cfg.has("detail"):
			budget = full.size() * 0.3
		elif key.ends_with("|grips") or ((key.ends_with("|spokes") or key.ends_with("|rim")) and cfg.get("spokes_as_is", false)):
			budget = full.size()          # (thinned out, the bar shows through them)
		for l in im.get_surface_lod_count(i):
			var idx := im.get_surface_lod_indices(i, l)
			if idx.size() >= budget * (0.45 if cfg.has("detail") and not (key.ends_with("|tread") or key.ends_with("|fine")) else 1.0):
				best = idx            # the smallest LOD still above the budget
		if OS.get_cmdline_user_args().has("--surfaces"):
			print("    %-28s %7d -> %6d (wanted %d)" % [key, full.size() / 3, best.size() / 3, budget / 3])
		arr[Mesh.ARRAY_INDEX] = best
		arr = _compact(arr)
		if key.ends_with("|both"):
			arr = _backed(arr)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		out.surface_set_material(out.get_surface_count() - 1, im.get_surface_material(i))
	if spokes.has(k):
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _spoke_arrays(spokes[k], Transform3D(Basis(), -off), float(cfg.get("spoke_r", 0.0011))))
		var sm := StandardMaterial3D.new()
		sm.resource_name = str(cfg["prefix"]) + "_spokes"
		sm.albedo_color = Color(0.2, 0.2, 0.21)
		sm.metallic = 0.8
		sm.roughness = 0.35
		out.surface_set_material(out.get_surface_count() - 1, sm)
	return out


## A piece's colour as you see it: its material's, or the middle of its texture's.
func _seen(pc: Dictionary, m: StandardMaterial3D) -> Color:
	if m.albedo_texture == null:
		return m.albedo_color
	if not _images.has(m.albedo_texture):
		var im := m.albedo_texture.get_image()
		if im.is_compressed():
			im.decompress()
		_images[m.albedo_texture] = im
	var img: Image = _images[m.albedo_texture]
	var uv: PackedFloat32Array = pc["uv"]
	var sum := Color(0, 0, 0)
	var n := 0
	for i in range(0, uv.size(), 2 * maxi(1, uv.size() / 1000)):
		sum += img.get_pixel(int(fposmod(uv[i], 1.0) * (img.get_width() - 1)), int(fposmod(uv[i + 1], 1.0) * (img.get_height() - 1)))
		n += 1
	return Color(sum.r / n, sum.g / n, sum.b / n)


## Largest distance from the node's origin (a wheel's hub) in the wheel plane.
static func _radius(vs: PackedVector3Array) -> float:
	var r := 0.0
	for v in vs:
		r = maxf(r, Vector2(v.y, v.z).length())
	return r


## Sheets with nothing behind them get a back. (After thinning: with one already there nothing on them can be joined up.)
static func _backed(arr: Array) -> Array:
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var count := vs.size()
	vs.append_array(vs.duplicate())
	for i in count:
		ns.append(-ns[i])
	for t in range(0, idx.size(), 3):
		idx.append_array([idx[t] + count, idx[t + 2] + count, idx[t + 1] + count])
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_NORMAL] = ns
	arr[Mesh.ARRAY_INDEX] = idx
	return arr


## Drop the vertices a decimated index list no longer uses.
static func _compact(arr: Array) -> Array:
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var nu := PackedVector2Array()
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
			if not uvs.is_empty():
				nu.append(uvs[o])
		ni[j] = remap[o]
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = nv
	out[Mesh.ARRAY_NORMAL] = nn
	out[Mesh.ARRAY_INDEX] = ni
	if not nu.is_empty():
		out[Mesh.ARRAY_TEX_UV] = nu
	return out


static func _spoke_arrays(list: Array, to_local: Transform3D, r := 0.0011) -> Array:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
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
	if link.get("kind", "") == "mx":
		views.merge({"peg": [Vector3(0.6, 0.35, 0.45), Vector3(0.05, 0.15, 0.2)], "under": [Vector3(0.35, -0.22, 0.65), Vector3(0, 0.06, 0.3)],
			"fender": [Vector3(0.7, 0.35, -1.1), Vector3(0, 0.45, -0.6)], "cockpit": [Vector3(0.45, 1.25, 0.35), Vector3(0, 0.8, -0.25)],
			"quarter": [Vector3(1.5, 0.75, -1.5), Vector3(0, 0.25, 0)], "back": [Vector3(-1.3, 0.8, 1.6), Vector3(0, 0.25, 0.1)]})
	for pass_i in 3:
		debug.visible = pass_i == 0
		marks.visible = pass_i == 0
		bike.visible = pass_i > 0
		if pass_i == 2:
			# posed like riding: bars 25 deg, fork 80 mm in, swingarm up 6 deg, cranks a quarter turn
			(bike.get_node("Steer") as Node3D).basis = Basis(steer_axis, deg_to_rad(25.0))
			(bike.get_node("Steer/ForkLower") as Node3D).position += steer_axis * 0.08
			if BikeLinkage.has(bike):
				BikeLinkage.pose(bike, float(link.get("high", 0.12)))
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
