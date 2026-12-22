class_name BikeParts
extends RefCounted
## (A part, or the frame's paint, can also be chrome: CHROME below.)
## The bike's parts whose colour can be changed in the Garage (Bike > Part colours), on both bikes.
##
## Every surface of a bike model belongs to a part. When a bike is merged for drawing (Bike and
## RemoteRider) the part's number goes into the vertex colour's alpha; garage_paint.gdshader looks
## the colour up in `part_col`. So a repainted part costs no extra draw.
##
## The look holds one key per part, "p_<id>": "" = stock, or "#rrggbb".

## id (saved and sent online: never change one), Garage label, group. New parts can go anywhere.
const LIST := [
	["grips", "Grips", "COCKPIT"],
	["bar", "Handlebar", "COCKPIT"],
	["stem", "Stem", "COCKPIT"],
	["levers", "Brake levers", "COCKPIT"],
	["cables", "Cables", "COCKPIT"],
	["saddle", "Seat", "SEAT"],
	["seatpost", "Seat post", "SEAT"],
	["tread", "Tyre tread", "WHEELS"],
	["sidewall", "Tyre sidewalls", "WHEELS"],
	["rim", "Rims", "WHEELS"],
	["spokes", "Spokes", "WHEELS"],
	["hub", "Hubs", "WHEELS"],
	["rotor", "Brake discs", "BRAKES"],
	["caliper", "Brake calipers", "BRAKES"],
	["cranks", "Cranks", "DRIVETRAIN"],
	["chainring", "Chainring", "DRIVETRAIN"],
	["chain", "Chain", "DRIVETRAIN"],
	["cassette", "Cassette", "DRIVETRAIN"],
	["mech", "Derailleur & chain guide", "DRIVETRAIN"],
	["pedals", "Pedals", "DRIVETRAIN"],
	["lowers", "Fork legs", "SUSPENSION"],
	["crown", "Fork crowns", "SUSPENSION"],
	["stanchion", "Fork tubes", "SUSPENSION"],
	["spring", "Shock spring", "SUSPENSION"],
	["shock", "Shock body", "SUSPENSION"],
]
## Which parts a bike has, with their stock colours (for the Garage's chips). Bikes not listed here
## bring their own as "part_stock" in BikeCatalog.
const STOCK := {
	"v10": {"grips": "#1b1b1c", "bar": "#141415", "stem": "#141415", "levers": "#1b1b1c", "cables": "#0a0a0a", "saddle": "#161617", "seatpost": "#141415", "tread": "#161616", "sidewall": "#121212", "rim": "#0e0e0e", "spokes": "#0a0a0a", "hub": "#0a0a0a", "rotor": "#8c8c8c", "caliper": "#1b1b1c", "cranks": "#2d2d2d", "chainring": "#2d2d2d", "chain": "#3a3a3a", "cassette": "#191919", "mech": "#4a4a4a", "pedals": "#2a2a2b", "lowers": "#141415", "crown": "#141415", "stanchion": "#8a5a3b", "spring": "#f07622", "shock": "#141415"},
	"dirt_jumper": {"grips": "#53b9ed", "bar": "#606060", "stem": "#838383", "levers": "#606060", "saddle": "#606060", "tread": "#131211", "sidewall": "#f3e3cd", "rim": "#606060", "spokes": "#333336", "hub": "#727272", "rotor": "#a8a8a8", "caliper": "#727272", "cranks": "#727272", "chainring": "#9d9d9d", "chain": "#29292b", "cassette": "#606060", "pedals": "#6288df", "lowers": "#727272", "crown": "#606060", "stanchion": "#c8c8c8"},
}
## Chrome, where a colour goes. It's a colour like any other to whatever saves, sends or checks looks
## (and to an older game, which shows it as silver): its alpha is what gives it away.
const CHROME := "#eef1f4fe"
const SLOTS := 32                          # part_col[] in garage_paint.gdshader; 0 = no part
## Printed parts: their logos and coloured accents stay when the part is repainted.
const KEEP_PRINT := ["lowers", "crown"]

## Downhill bike: [words in the mesh's name (any of them), part], first match wins. A part with
## "/" is split by where each triangle is (_region).
const RULES_V10 := [
	["Grips_M_HandleBars", "grips"], ["Handlebar_M_HandleBars", "bar"], ["_M_Stem", "stem"],
	["_M_BrakeLever|_M_Shifter", "levers"], ["_Cable", "cables"],
	["Plane_006_M_Seat|Plane_007_M_Seat", "saddle"], ["_M_Seat", "seatpost"],
	# (the importer takes "Wheel" out of these: "..._M_Wheel_2_0" arrives as "..._M_2_0")
	["Circle_001_M_2|Circle_140_M_2", "/v10_tyre"], ["_M_2_0|_M_Wheel_2", "tread"],
	["Circle_003_M_1|Circle_141_M_1", "hub"], ["_M_1_0|_M_Wheel_1", "spokes"],
	["_M_ShimanoBrake", "rotor"], ["_M_BrakeCaliper|_M_RearBrakeAdapter", "caliper"],
	["_M_Crankset1", "chainring"], ["_M_Crankset2", "cranks"], ["_M_Chainguide|_M_RearDerailleur", "mech"],
	["_M_Chain_", "chain"], ["_M_Cassette", "cassette"], ["_M_Pedals", "pedals"],
	["Circle_004_M_Fox40_1", "lowers"], ["Circle_003_M_Fox40_1", "stanchion"], ["_M_Fox40_1", "crown"],
	["_MetalOrange", "spring"], ["_M_FoxDHX2", "shock"],
]
## Dirt jumper: one mesh per moving part, told apart by material: mesh -> {material (M_DJ_ taken off) -> part}.
const RULES_DJ := {
	"FrameMesh": {"3": "/dj_frame", "Fork": "caliper", "9": "caliper", "10": "caliper"},
	"Chain": {"Chain": "chain"},
	"RearSpinMesh": {"Fork": "hub", "9": "hub", "10": "hub", "4": "/dj_tyre", "12": "sidewall", "13": "tread",
		"3": "rim", "16": "rotor", "17": "rotor", "18": "rotor", "Spokes": "spokes"},
	"FrontSpinMesh": {"Fork": "hub", "10": "hub", "32": "hub", "4": "/dj_tyre", "12": "sidewall", "13": "tread",
		"3": "rim", "Spokes": "spokes"},
	"ForkUpperMesh": {"19": "stanchion", "10": "stanchion", "3": "/dj_crown", "20": "crown", "Fork": "lowers"},
	"ForkLowerMesh": {"Fork": "lowers", "3": "lowers"},
	"BarsMesh": {"3": "/dj_bar", "4": "bar", "22": "bar", "21": "stem", "31": "stem", "23": "/dj_stem", "24": "grips",
		"25": "/dj_grip", "26": "grips", "27": "grips", "9": "grips", "28": "levers", "29": "levers", "30": "levers"},
	"PedalLMesh": {"*": "pedals"}, "PedalRMesh": {"*": "pedals"},
	"CranksMesh": {"Fork": "/dj_cranks", "33": "chainring"},
}

const RULES := {"v10": RULES_V10, "dirt_jumper": RULES_DJ}

static var _numbers := {}


## The rules of a bike (its BikeCatalog entry's own "parts" win): a list like RULES_V10 or a
## dictionary like RULES_DJ. None: no part can be recoloured.
static func rules(bike: Dictionary) -> Variant:
	return bike.get("parts", RULES.get(bike["id"], []))      # ("names": see _rule)


## {part id: stock colour} for a bike: the parts it has.
static func stock(bike: Dictionary) -> Dictionary:
	return bike.get("part_stock", STOCK.get(bike["id"], {}))


## A part's number (1..; 0 = not one of the parts).
static func number(id: String) -> int:
	if _numbers.is_empty():
		for i in LIST.size():
			_numbers[LIST[i][0]] = i + 1
	return int(_numbers.get(id, 0))


## What a part is called on a bike ("part_names" in its catalog entry, else LIST's name).
static func label(bike: Dictionary, id: String) -> String:
	return str(bike.get("part_names", {}).get(id, LIST[number(id) - 1][1] if number(id) > 0 else id))


static func key(id: String) -> String:
	return "p_" + id


static func keys() -> Array:
	return LIST.map(func(p: Array) -> String: return key(p[0]))


## The colour a part is set to in a look ("" = stock). Other riders' looks come off the network.
static func colour(look: Dictionary, id: String) -> String:
	var v: Variant = look.get(key(id), "")
	return v if v is String and v != "" and Color.html_is_valid(v) else ""


static func is_chrome(hex: String) -> bool:
	return hex.to_lower() == CHROME


# ---- what chrome mirrors besides the sky: the ground and the trees, as bright as the day has them

static var _mirrors: Array[WeakRef] = []
static var _ground := Vector3(0.20, 0.14, 0.09)
static var _trees := Vector3(0.05, 0.06, 0.04)

## A paint material that may have chrome in it (Bike._paint_material).
static func add_mirror(m: ShaderMaterial) -> void:
	_mirrors.append(weakref(m))
	m.set_shader_parameter("mirror_ground", _ground)
	m.set_shader_parameter("mirror_trees", _trees)


## Weather, whenever the light changes: the sun on flat ground, and the light in the shade (linear).
static func daylight(sun: Color, shade: Color) -> void:
	var g := Vector3(0.300 * (sun.r + shade.r), 0.215 * (sun.g + shade.g), 0.140 * (sun.b + shade.b))
	var t := Vector3(0.060 * (0.5 * sun.r + shade.r), 0.075 * (0.5 * sun.g + shade.g), 0.042 * (0.5 * sun.b + shade.b))
	if g.distance_to(_ground) < 0.002 and t.distance_to(_trees) < 0.002:
		return
	_ground = g
	_trees = t
	for i in range(_mirrors.size() - 1, -1, -1):
		var m: ShaderMaterial = _mirrors[i].get_ref()
		if m == null:
			_mirrors.remove_at(i)
			continue
		m.set_shader_parameter("mirror_ground", g)
		m.set_shader_parameter("mirror_trees", t)


## part_col for the shader: alpha 0 = stock, 1 = painted, 0.75 = painted but its print stays,
## 0.6 = chrome, 0.53 = chrome but its print stays.
static func palette(look: Dictionary) -> PackedColorArray:
	var out := PackedColorArray()
	out.resize(SLOTS)
	out.fill(Color(0, 0, 0, 0))
	for p: Array in LIST:
		var hex := colour(look, p[0])
		if hex != "":
			var print_stays: bool = p[0] in KEEP_PRINT
			var a := 0.75 if print_stays else 1.0
			if is_chrome(hex):
				a = 0.53 if print_stays else 0.6
			out[number(p[0])] = Color(Color.html(hex), a)
	return out


## The part number of each surface of a model's mesh (mark_up() has been over it).
static func of(mesh: Mesh, surface: int) -> int:
	var nums: PackedInt32Array = mesh.get_meta("bike_parts", PackedInt32Array())
	return nums[surface] if surface < nums.size() else 0


## Once per model: note every surface's part on its mesh, and split the surfaces that hold more
## than one part. `model`: the root of the bike's scene,
## `bike`: its BikeCatalog entry.
static func mark_up(model: Node3D, bike: Dictionary) -> void:
	var by: Variant = rules(bike)
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null:
			continue
		var parts: Array[String] = []
		var split := false
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			var id := _rule(by, str(mi.name), m.resource_name if m else "")
			split = split or id.begins_with("/")
			parts.append(id)
		if split:
			_split(mi, model, parts)
			continue
		var nums := PackedInt32Array()
		for id in parts:
			nums.append(number(id))
		mi.mesh.set_meta("bike_parts", nums)


static func _rule(by: Variant, mesh_name: String, material: String) -> String:
	if by is String:
		# the materials are named after their parts: M_Tues_grips, M_Tues_grips~2 (tools/prep_bike.gd)
		var id := material.get_slice("~", 0).get_slice("_", 2)
		return id if number(id) > 0 else ""
	if by is Dictionary:
		var mats: Dictionary = (by as Dictionary).get(mesh_name, {})
		return mats.get("*", mats.get(material.trim_prefix("M_DJ_"), ""))
	for r: Array in by:
		for word: String in (r[0] as String).split("|"):
			if mesh_name.contains(word):
				return r[1]
	return ""


## Rebuild a mesh with the "/region" surfaces cut into one surface per part.
static func _split(mi: MeshInstance3D, model: Node3D, parts: Array[String]) -> void:
	var to_model := Transform3D()
	var walk: Node = mi
	while walk != model:
		to_model = (walk as Node3D).transform * to_model
		walk = walk.get_parent()
	var out := ImporterMesh.new()
	var nums := PackedInt32Array()
	for i in mi.mesh.get_surface_count():
		var arrays := mi.mesh.surface_get_arrays(i)
		var mat := mi.mesh.surface_get_material(i)
		if not parts[i].begins_with("/"):
			out.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mat)
			nums.append(number(parts[i]))
			continue
		var by := _cut(arrays, to_model, parts[i].substr(1))
		for id: String in by:
			out.add_surface(Mesh.PRIMITIVE_TRIANGLES, _subset(arrays, by[id]), [], {}, mat)
			nums.append(number(id))
	out.generate_lods(25.0, 60.0, [])
	var mesh := out.get_mesh()
	mesh.set_meta("bike_parts", nums)
	mi.mesh = mesh


## Sort a surface's triangles by part: {part: indices}.
static func _cut(arrays: Array, to_model: Transform3D, region: String) -> Dictionary:
	var local: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var v := to_model * local
	var idx := PackedInt32Array()
	if arrays[Mesh.ARRAY_INDEX] != null:
		idx = arrays[Mesh.ARRAY_INDEX]
	if idx.is_empty():
		idx = PackedInt32Array(range(v.size()))
	# wheels: distance from the axle, as a share of the tyre's outside
	var box := AABB(v[idx[0]], Vector3.ZERO)
	for k in idx:
		box = box.expand(v[k])
	var hub := box.get_center()
	var r_max := maxf(box.size.y, box.size.z) * 0.5
	var ring := _thin_pieces(v, idx) if region == "dj_cranks" else {}
	var by := {}
	for t in range(0, idx.size() - 2, 3):
		var c := (v[idx[t]] + v[idx[t + 1]] + v[idx[t + 2]]) / 3.0
		var id := ""
		match region:
			"v10_tyre":
				var r := 0.0
				for q in 3:
					var p := v[idx[t + q]] - hub
					r += Vector2(p.y, p.z).length() / 3.0
				r /= r_max
				id = "rim" if r < 0.857 else ("sidewall" if r < 0.966 else "tread")
			"dj_tyre":           # (the tyre's inner skin; bolts and axle near the hub stay as they are)
				id = "tread" if Vector2(c.y - hub.y, c.z - hub.z).length() > r_max * 0.8 else ""
			"dj_frame":          # the seat, and the rear cog
				id = "saddle" if c.z < 0.4 else "cassette"
			"dj_crown":          # the crown, and the seals on top of the legs
				id = "crown" if c.y > 0.35 else "lowers"
			"dj_bar":            # the brake lever's body, the stem's top cap, and prints on the bar
				id = "levers" if c.x > -0.262 and c.x < -0.19 else ("stem" if absf(c.x) < 0.03 and c.z > -0.27 else "bar")
			"dj_stem":           # the stem, and the plugs in the ends of the grips
				id = "grips" if absf(c.x) > 0.3 else "stem"
			"dj_grip":
				id = "levers" if c.y < 0.585 else "grips"
			"dj_cranks":
				id = "chainring" if ring.has(t) else "cranks"
		if not by.has(id):
			by[id] = PackedInt32Array()
		for q in 3:
			by[id].append(idx[t + q])
	return by


## Triangles (by first index) in pieces under 1 cm thick across the bike: the chainring among the crank arms.
static func _thin_pieces(v: PackedVector3Array, idx: PackedInt32Array) -> Dictionary:
	var first := {}              # position -> the vertex that stands for it
	var up := PackedInt32Array()
	up.resize(v.size())
	for i in v.size():
		var at := v[i].snapped(Vector3.ONE * 0.0002)
		if not first.has(at):
			first[at] = i
		up[i] = first[at]
	var top := func(i: int) -> int:
		while up[i] != i:
			i = up[i]
		return i
	for t in range(0, idx.size() - 2, 3):
		var a: int = top.call(idx[t])
		for q in [1, 2]:
			var b: int = top.call(idx[t + q])
			if a != b:
				up[b] = a
	var span := {}
	for i in idx:
		var a: int = top.call(i)
		var s: Vector2 = span.get(a, Vector2(INF, -INF))
		span[a] = Vector2(minf(s.x, v[i].x), maxf(s.y, v[i].x))
	var out := {}
	for t in range(0, idx.size() - 2, 3):
		var s: Vector2 = span[top.call(idx[t])]
		if s.y - s.x < 0.01:
			out[t] = true
	return out


## Only the vertices these triangles use.
static func _subset(arrays: Array, idx: PackedInt32Array) -> Array:
	var remap := {}
	var used := PackedInt32Array()
	var new_idx := PackedInt32Array()
	for i in idx:
		if not remap.has(i):
			remap[i] = used.size()
			used.append(i)
		new_idx.append(remap[i])
	var count := (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	for a in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV]:
		var src: Variant = arrays[a]
		if src == null or src.size() == 0:
			continue
		var per: int = src.size() / count
		var dst: Variant = src.duplicate()
		dst.resize(used.size() * per)
		for k in used.size():
			for q in per:
				dst[k * per + q] = src[used[k] * per + q]
		out[a] = dst
	out[Mesh.ARRAY_INDEX] = new_idx
	return out


## Write the part numbers into a merged surface's vertex colours (alpha). `runs`: [part number,
## vertices, ...] in the order they were merged. Returns the numbers in it.
static func stamp(arrays: Array, runs: PackedInt32Array) -> Array:
	var colours := PackedColorArray()
	var seen := {}
	for r in range(0, runs.size(), 2):
		var run := PackedColorArray()
		run.resize(runs[r + 1])
		run.fill(Color(1, 1, 1, runs[r] / 255.0))
		colours.append_array(run)
		seen[runs[r]] = true
	if colours.size() != (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		return []                 # (no part colours on it, rather than the wrong ones)
	arrays[Mesh.ARRAY_COLOR] = colours
	return seen.keys()
