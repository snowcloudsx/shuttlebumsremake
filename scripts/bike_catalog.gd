class_name BikeCatalog
## Every bike in the game, in one place. Bike (bike.gd) rides them, the Garage lists them,
## RemoteRider draws other riders' and the autotest rides each one (main.gd _bike_tests).
##
## ADDING A BIKE (see also tools/check_bikes.gd, which checks all of this):
##  1. The model: a scene with the shared rig (bike.gd drives every bike the same way):
##       Frame, Swingarm/RearWheel/RearSpin, Steer/{ForkUpper, Bars, ForkLower/FrontWheel/FrontSpin},
##       Cranks/{PedalL, PedalR}                                        (Bike.PART_PATHS)
##     Model space: -Z forward, +Y up, +X right, the origin midway between the hubs, both hubs
##     at y = 0 with the suspension topped out (fully extended). A hardtail keeps a Swingarm node
##     (pivot at the bottom bracket) so the code paths stay shared.
##     From an OBJ (any up / forward axis, any scale):
##       python tools/obj_bike_pieces.py <bike.obj> assets_src/<bike>/<bike>.pieces --up=+z --fwd=+y --scale=S
##         (rotates it into model space, levels the hubs, splits it into loose pieces; pick S so
##          the tyres / wheelbase / chainstay match the real bike's published numbers)
##       godot --path . --script tools/prep_bike.gd -- --bike <bike> --shots <dir>
##         (add the bike's sorting rules _part_<bike> and colours to its BIKES first; it builds
##          the rig, decimates it to ~100-150k triangles and prints every number below)
##     tools/prep_dirt_jumper.gd is the older, loose-part (SketchUp) version of the same.
##  2. An entry at the END of BIKES (older game versions send / read the list position as
##     look["bike_model"], so existing bikes must keep theirs). Give it a new "id" (saved, sent
##     online: never change it), "tag" (autotest names: b_manual_<tag> ...), "name" (Garage).
##  3. Geometry measured from the model (bike space = model space minus "down" in y, unless
##     "model_space": true, when the points are given in model space and taken down on load).
##  4. Paint: which of its materials the Garage repaints ("paint"), each with its stock hue.
##  5. Handling: leave a key out to ride like the downhill bike (the reference); see below.
##  6. Credit the model in CREDITS.md (and "credit" here), then run tools/check_bikes.gd and
##     the bike rides: run_tests.sh with --only b_manual_<tag>,b_hop_<tag>,b_carve_<tag> ...
##
## Keys:
##   id, tag, name, desc            identity / labels
##   scene                          the rigged model (.glb / .scn)
##   credit                         model credit (also in CREDITS.md)
##   reference                      true on the downhill bike only: physics constants in bike.gd
##                                  are its values; travel / springs of the others scale from it
##   fix_stanchions                 the V10 model's twisted fork tubes get rebuilt (Bike._fix_stanchions)
##   r                              wheel radius, m
##   hub_rear, hub_front            hub positions (bike space, y 0)
##   up [rear, fork], down          travel above / below the top-out-to-origin line, m
##   hardtail, fork                 no rear suspension (the frame rides the rear hub); fork travel, m
##   spring / damp [rear, fork]     x the scaled stock spring / damping
##   hbo [rear, fork]               hydraulic bottom-out, N per m/s (default Bike.HBO)
##   swing_pivot, steer_pivot, steer_axis, bb, crank, grip, grip_half, saddle   rig points
##   bike_mass, rider_com, inertia, pop, lean_rate, steer_low, countersteer, power, top_speed,
##   air [flip, spin, whip]         handling (missing: the reference bike's)
##   rear                           its shock's real curve (Bike.rear_shape), else the preset's: lr = leverage
##                                  ratio at the top / end of the travel, spring "coil" / "air", sag (share of
##                                  the travel, where the curve meets the preset's), anti_squat / anti_rise at
##                                  the top / end (1 = 100 %)
##   parts, part_stock              Garage part colours (BikeParts): "names" = the model's materials are named
##                                  after their parts (tools/prep_bike.gd); {part: stock colour}
##                                  A model with a "linkage" meta (prep_bike.gd) moves its shock and links
##                                  (BikeLinkage)
##   moto                           a motor instead of pedals: torque (Nm at the rear wheel), sprockets (front turns per wheel turn), hp (stock; hp_min ..
##                                  hp_max in the Garage), regen (motor braking, stock %), slide (the rear's slide on the gas, stock, 1/100 s), reduction (motor turns
##                                  per wheel turn), top_speed (m/s). With it: pegs (right footpeg, model space), no
##                                  pedalling, no crank, MotorSynth instead of the freehub (Bike.moto, motor_rate ...)
##   part_names                     {part: Garage label} where BikeParts' own label doesn't fit this bike
##   story                          false: the story puts you on the downhill bike instead
##   springs                        the real spring rates (Bike.spring_force) instead of the presets' curve; with it
##                                  "rear" only gives anti_squat / anti_rise
##   bike_com, bike_inertia, capacity   the bike alone (once the rider's off); x how hard it can land
##   seat_line                      the top of a long seat, back to the mudguard's tip ((z, y) points): the hips stay on it
##   leg_stance                     optional passive suspension offset in rider space (m)
##   stand, stand_lean              where the hips are standing up (bike space) and how much further (deg) the back leans
##   paint {"frame": {material: hue}, "accents": {material: hue}}
##                                  frame materials take frame paint + dark accents + decals,
##                                  accent materials the fork colour; hue = the stock paint's hue

const BIKES := [
	{"id": "v10", "tag": "dh", "name": "Downhill", "desc": "Big travel, stable at speed, made for big hits",
		"scene": "res://assets/v10/v10.glb", "credit": "\"Santa Cruz V10 Downhill Mountain Bicycle\" by Arsen Ismailov (Sketchfab, CC-BY; see CREDITS.md)",
		"reference": true, "fix_stanchions": true,
		"r": 0.36, "hub_rear": Vector3(0, 0, 0.58), "hub_front": Vector3(0, 0, -0.62),
		"up": [0.12, 0.12], "down": 0.10, "hardtail": false,
		"swing_pivot": Vector3(0, -0.06, 0.18), "steer_pivot": Vector3(0, 0.497, -0.284),
		"steer_axis": Vector3(0, 0.871, 0.490), "bb": Vector3(0, -0.10, 0.161), "crank": 0.169,
		"grip": Vector3(0, 0.571, -0.274), "grip_half": 0.33, "saddle": Vector3(0, 0.42, 0.26),
		"paint": {"frame": {"M_Frame": 0.0}, "accents": {"M_Fox40_1": 0.08, "M_FoxDHX2": 0.08}}},
	# 26" hardtail, 68.5 deg head angle, 100 mm fork (up 0.07 + down 0.03). The model's rear
	# wheel is solid with the frame (Bike._update_bike_visual: the frame rides the rear hub). In
	# physics bike and rider are one body, so the rear "stroke" is the rider's legs: 15 cm (the
	# V10's 22). Stiffer / shorter (tyre only, any damping tried) hopped the rear off the ground
	# mid-corner and it spun out (b_carve_dj yaw 95-180 deg); this keeps it planted (yaw 18).
	# Points are measured in model space (tools/prep_dirt_jumper.gd).
	{"id": "dirt_jumper", "tag": "dj", "name": "Dirt jumper", "desc": "Small, light and quick, for street, ramps and the urban spot",
		"scene": "res://assets/dj/dirt_jumper.scn", "credit": "own model (assets_src/dirt_jumper)",
		"r": 0.342, "hub_rear": Vector3(0, 0, 0.521),
		"hub_front": Vector3(0, 0, -0.521), "up": [0.12, 0.07], "down": 0.03, "hardtail": true, "fork": 0.10,
		"spring": [1.0, 1.0], "damp": [1.0, 1.0], "model_space": true,
		"swing_pivot": Vector3(0, -0.0155, 0.1355), "steer_pivot": Vector3(0, 0.423, -0.3207),
		"steer_axis": Vector3(0, 0.9307, 0.3658), "bb": Vector3(0, -0.0155, 0.1355), "crank": 0.156,
		"grip": Vector3(0, 0.628, -0.261), "grip_half": 0.362, "saddle": Vector3(0, 0.357, 0.251),
		# handling (the physics session's DJ plan): light street bike, lower closer bars, quicker
		# turn-in, twitchier at speed, a bit more pop, one gear that spins out ~35 km/h, comes
		# round quicker in the air
		"bike_mass": 11.5, "hbo": [1500.0, 1000.0], "rider_com": Vector3(0, 0.57, 0.03), "inertia": Vector3(14, 9.5, 12),
		"pop": 1.15, "lean_rate": 5.2, "steer_low": 42.0, "countersteer": 0.85,
		"power": 600.0, "top_speed": 9.7, "air": [1.10, 1.15, 1.14],
		"paint": {"frame": {"M_DJ_Frame": 0.5}, "accents": {}}},
	# 27.5" downhill race bike: a 2022 YT Tues Pro Race 27.5 (from bikes/: untextured, no
	# markings). Built by tools/obj_bike_pieces.py + tools/prep_bike.gd --bike tues, which brings
	# the model onto the real numbers (_fit_tues): chainstay 442 mm (440), BB 349 mm off the
	# ground, head angle 63.3 deg (63.5), wheelbase 1264 mm (1256-1302 by size), cranks 165 mm,
	# bars 800 mm. The rear end is worked out from the model's own pivots: 200 mm of travel takes
	# 91 mm of shock (the real one: 267 x 89, air), and its leverage, anti-squat and anti-rise are
	# those pivots' too. 15.6 kg = the listed 15.2 with pedals.
	{"id": "dh27", "tag": "dh27", "name": "Downhill 27.5", "desc": "200 mm race downhill bike: slack, long and planted, air shock that ramps up",
		"scene": "res://assets/tues/tues.scn", "credit": "Downhill 27.5 model (CC0; see CREDITS.md)",
		"r": 0.362, "hub_rear": Vector3(0, 0, 0.63185), "hub_front": Vector3(0, 0, -0.63185),
		"up": [0.110, 0.113], "down": 0.090, "hardtail": false, "model_space": true,
		"swing_pivot": Vector3(0, 0.02947, 0.22261), "steer_pivot": Vector3(0, 0.6096, -0.2841),
		"steer_axis": Vector3(0, 0.89306, 0.44994), "bb": Vector3(0, -0.0125, 0.1901), "crank": 0.165,
		"grip": Vector3(0, 0.7378, -0.2328), "grip_half": 0.323, "saddle": Vector3(0, 0.5969, 0.3145),
		"bike_mass": 15.6, "hbo": [2800.0, 1300.0],      # (the big one: made for the biggest hits)
		"rear": {"lr": [2.72, 1.84], "spring": "air", "sag": 0.31, "anti_squat": [1.57, -0.10], "anti_rise": [0.61, 0.05]},
		"paint": {"frame": {"M_Tues_Frame": 0.551}, "accents": {"M_Tues_Accent": 0.058}},
		"parts": "names",
		"part_stock": {"grips": "#111111", "bar": "#161617", "stem": "#161617", "levers": "#3b3c3f",
			"cables": "#0e0e0e", "saddle": "#131313", "seatpost": "#131313", "tread": "#151413", "sidewall": "#1b1a19",
			"rim": "#8d8f93", "spokes": "#333336", "hub": "#202123", "rotor": "#8d8f93", "caliper": "#3b3c3f",
			"cranks": "#2a2b2e", "chainring": "#2a2b2e", "chain": "#29292b", "cassette": "#202123", "mech": "#2a2b2e",
			"pedals": "#2a2b2e", "lowers": "#18191b", "crown": "#18191b", "stanchion": "#b08a45", "shock": "#202022"},
		"real": {"model": "2022 Tues Pro Race 27.5", "travel_mm": [200, 203], "shock": "267 x 89 mm air", "head_angle": 63.5,
			"wheelbase_mm": "1199 (S) - 1302 (XXL)", "chainstay_mm": "435 (S, M) / 440", "bb_height_mm": 349,
			"crank_mm": 165, "bar_mm": 800, "weight_kg": "15.2 without pedals"}},
	# 29" freeride / big-enduro bike: a 2022 Canyon Torque 29 with a coil shock, as the model has
	# (from bikes/: untextured, no markings). The source model was 0.889x real size: scaled 1.125
	# so the 29 x 2.5 tyres are 0.743 m and the chainstay is the real 440 mm (wheelbase 1271 mm,
	# head angle 63.9 deg, BB 32 mm below the hubs: real 1253-1312, 63.5 / 64, 30). Cranks and
	# bars are brought to 170 / 800 mm (_fit_torque; 170 is the usual size, not a figure found).
	# The model's rear pivots are simplified (the axle on the chainstay, not a Horst link), so the
	# leverage (31 % progression, 170 mm from a 70 mm stroke), anti-squat and anti-rise are the
	# published ones, not worked out from it. The shock you see moves further than the real one.
	{"id": "fr29", "tag": "fr29", "name": "Freeride 29", "desc": "170 mm freeride bike: less travel, livelier, coil shock that stays even all the way",
		# The standard lower stance leaves the hips resting on this saddle over rock steps.
		"leg_stance": Vector3(0, 0.035, -0.155),
		"scene": "res://assets/torque/torque.scn", "credit": "Freeride 29 model (CC0; see CREDITS.md)",
		"r": 0.372, "hub_rear": Vector3(0, 0, 0.6357), "hub_front": Vector3(0, 0, -0.6357),
		"up": [0.093, 0.093], "down": 0.077, "hardtail": false, "model_space": true,
		"swing_pivot": Vector3(0, -0.0273, 0.23695), "steer_pivot": Vector3(0, 0.6557, -0.2750),
		"steer_axis": Vector3(0, 0.89795, 0.44010), "bb": Vector3(0, -0.0315, 0.1972), "crank": 0.170,
		"grip": Vector3(0, 0.7548, -0.2525), "grip_half": 0.318, "saddle": Vector3(0, 0.6447, 0.3578),
		"bike_mass": 15.8, "hbo": [2000.0, 1000.0], "inertia": Vector3(15.2, 10.4, 12.4), "lean_rate": 4.7, "steer_low": 39.0,
		"countersteer": 0.78, "pop": 1.05, "air": [1.04, 1.05, 1.05],
		"rear": {"lr": [2.76, 2.11], "spring": "coil", "sag": 0.31, "anti_squat": [1.3, 0.5], "anti_rise": [0.6, 0.6]},
		"paint": {"frame": {"M_Torque_Frame": 0.938, "M_Torque_Frame2": 0.0}, "accents": {}},      # (Frame2: its black half, "Dark accents")
		"parts": "names",
		"part_stock": {"grips": "#cd5582", "bar": "#121212", "stem": "#b54a72", "levers": "#121212",
			"cables": "#121212", "saddle": "#181818", "seatpost": "#121212", "tread": "#0d0d0d", "sidewall": "#0d0d0d",
			"spokes": "#333336", "rim": "#121212", "hub": "#b54a72", "rotor": "#dcdcdc", "caliper": "#5f5f5f",
			"cranks": "#262626", "chainring": "#262626", "chain": "#29292b", "cassette": "#121212", "mech": "#181818",
			"pedals": "#383838", "lowers": "#121212", "crown": "#121212", "stanchion": "#121212", "spring": "#121212",
			"shock": "#121212"},
		"real": {"model": "2022 Torque 29, coil shock", "travel_mm": [170, 170], "shock": "250 x 70 mm coil (CF 8) / air (CF 9)", "head_angle": "63.5 / 64 (flip chip)",
			"wheelbase_mm": "1253 (M) / 1282 (L) / 1312 (XL)", "chainstay_mm": 440, "bb_drop_mm": 30, "bar_mm": "780 (M) / 800",
			"weight_kg": "15.2 (CF 9, air) / 15.8 (CF 8, coil)"}},
	# Electric motocross bike: a Stark Varg MX. Built from "Stark Varg Mx1" (a .glb) by
	# tools/obj_bike_pieces.py --wheels Object_22 --scale 0.51873 + tools/prep_bike.gd --bike varg,
	# which brings the model onto the real numbers (_fit_varg): wheelbase 1487 mm, rake 27 deg,
	# 80/100-21 and 110/90-19 tyres (347 / 340 mm), a 469 mm shock. Its rear end is worked out from
	# its own pivots: 303 mm of wheel takes 127 mm of shock as on the real one, through a leverage that
	# falls from 2.7 to 1.8 (Stark doesn't publish the curve: that's this linkage's). Springs are
	# Stark's for an 88 kg rider with gear: 56 N/mm on the shock, 2 x 4.8 N/mm in the fork. With 3.5 mm
	# of preload that gives the race sag Stark asks for (102-108 mm) without being told to.
	{"id": "varg", "tag": "mx", "name": "Electric MX", "desc": "Electric motocross bike: 310 mm of travel, 110 kg and up to 80 hp. No pedals: hold the throttle, lean back to lift the front",
		"scene": "res://assets/varg/varg.scn", "credit": "\"Stark Varg Mx1\" by Hari Yojuta (Sketchfab, CC-BY-4.0; see CREDITS.md)",
		"r": 0.344, "hub_rear": Vector3(0, 0, 0.7435), "hub_front": Vector3(0, 0, -0.7435),
		"up": [0.203, 0.210], "down": 0.100, "hardtail": false, "model_space": true,
		"swing_pivot": Vector3(0, 0.15923, 0.18739), "steer_pivot": Vector3(0, 0.68542, -0.30260),
		"steer_axis": Vector3(0, 0.891007, 0.45399), "bb": Vector3(0, 0.16045, 0.12350), "crank": 0.0,
		"grip": Vector3(0, 0.8917, -0.2012), "grip_half": 0.275, "saddle": Vector3(0, 0.630, 0.22),
		"pegs": Vector3(0.170, 0.0910, 0.2035), "stand": Vector3(0, 0.80, 0.37), "stand_lean": 9.0,
		"seat_line": [Vector2(-0.18, 0.728), Vector2(0.01, 0.660), Vector2(0.21, 0.625), Vector2(0.50, 0.648), Vector2(0.70, 0.666), Vector2(1.0, 0.670)],
		"bike_mass": 110.0, "rider_com": Vector3(0, 0.51, 0.09), "inertia": Vector3(37, 31, 22),
		"bike_com": Vector3(0, 0.12, 0.03), "bike_inertia": Vector3(20.5, 17.7, 6.5), "capacity": 1.5,
		"springs": {"rear": {"rate": 56.0, "preload": 3.5, "unsprung": 16.0, "stroke_mm": [0.0, 18.7, 38.0, 58.1, 79.4, 102.2, 127.5]},
			"fork": {"rate": 9.6, "preload": 5.0, "air": 120.0, "air_share": 0.72, "unsprung": 14.0}},
		"rear": {"anti_squat": [1.01, 0.08], "anti_rise": [1.22, 0.48]},
		"damp": [1.55, 1.50], "hbo": [4200.0, 5200.0],
		"pop": 0.48, "lean_rate": 4.3, "steer_low": 40.0, "countersteer": 0.72, "air": [0.84, 0.74, 0.89],
		"moto": {"torque": 938.0, "hp": 80, "hp_min": 10, "hp_max": 80, "regen": 30, "slide": 40, "reduction": 11.27, "sprockets": 3.43, "top_speed": 42.8},
		"story": false,       # (bike_mass: the real one is 118, the user wanted it a little lighter)
		"paint": {"frame": {"M_Varg_Frame": 0.994, "M_Varg_Frame2": 0.0}, "accents": {}},
		"parts": "names",
		"part_stock": {"grips": "#2a2a2a", "bar": "#2b2c2e", "stem": "#8f9596", "levers": "#131314", "cables": "#131314",
			"saddle": "#131314", "tread": "#141413", "rim": "#2a2724", "spokes": "#131314", "hub": "#8f9596", "rotor": "#b0b0b0",
			"caliper": "#8f9596", "chainring": "#8f9596", "chain": "#5a5145", "cassette": "#2b2c2e", "pedals": "#6f7672",
			"lowers": "#131314", "crown": "#8a7440", "stanchion": "#d9dadb", "spring": "#a11217", "shock": "#8a7440"},
		"part_names": {"stem": "Bar mounts", "levers": "Levers & switches", "chainring": "Front sprocket", "cassette": "Rear sprocket",
			"pedals": "Footpegs", "lowers": "Fork guards & feet", "crown": "Fork tubes & clamps", "stanchion": "Fork legs"},
		"real": {"model": "Stark Varg MX", "travel_mm": [303, 310], "shock": "KYB 469 x 127 mm, 56 N/mm", "fork": "KYB 48 mm upside down, 2 x 4.8 N/mm",
			"rake": 27, "wheelbase_mm": 1487, "seat_mm": 960, "weight_kg": 118, "power_hp": "60 / 80", "wheel_torque_nm": 938,
			"race_sag_mm": "102-108", "top_speed_kmh": 154}},
]

## Keys every entry must have (tools/check_bikes.gd).
const REQUIRED := ["id", "tag", "name", "scene", "r", "hub_rear", "hub_front", "up", "down", "hardtail",
	"swing_pivot", "steer_pivot", "steer_axis", "bb", "crank", "grip", "grip_half", "saddle", "paint"]


static func count() -> int:
	return BIKES.size()


## The bike at a list position (clamped).
static func at(i: int) -> Dictionary:
	return BIKES[clampi(i, 0, BIKES.size() - 1)]


## A bike's list position from its id, or `fallback` if there's no such bike.
static func index_of(id: String, fallback := -1) -> int:
	for i in BIKES.size():
		if BIKES[i]["id"] == id:
			return i
	return fallback


static func id_of(i: int) -> String:
	return str(at(i)["id"])


## Garage labels, in list order.
static func names() -> Array:
	return BIKES.map(func(b: Dictionary) -> String: return str(b["name"]))


## Which bike a look rides: its "bike" id when this game knows it, else the "bike_model" list
## position (older games send only that).
static func index_for_look(look: Dictionary) -> int:
	var i := index_of(str(look.get("bike", "")))
	if i >= 0:
		return i
	return clampi(int(look.get("bike_model", 0)), 0, BIKES.size() - 1)


static var _paintable := {}
static var _paint_frames := {}


## Every bike's repaintable materials: material name -> stock hue.
static func paintable() -> Dictionary:
	if _paintable.is_empty():
		for b: Dictionary in BIKES:
			var p: Dictionary = b["paint"]
			for m: String in p.get("frame", {}):
				_paintable[m] = float(p["frame"][m])
				_paint_frames[m] = true
			for m: String in p.get("accents", {}):
				_paintable[m] = float(p["accents"][m])
	return _paintable


## Whether a repaintable material is a frame (frame paint, accents, decals) or an accent (fork colour).
static func is_frame_paint(material: String) -> bool:
	paintable()
	return _paint_frames.has(material)
