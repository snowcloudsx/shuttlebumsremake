extends RefCounted
## The same plate is used by the live bike, garage rack and remote visual copies.
const LIVERIES := ["Factory", "Signal", "Glacier", "Limewire", "Desert"]
const COLOURS := [
	["#f6f4e8","#171920","#e64729"], ["#db3520","#1d1928","#ffcf43"],
	["#e7f5ff","#102544","#26c9dc"], ["#172824","#def544","#41be93"],
	["#e9bb84","#3a2433","#ff6635"]]
const MOUNTS := {"varg":Vector3(0,0.766,-0.418), "ktm":Vector3(0,0.771,-0.467),
	"crf":Vector3(0,0.756,-0.458), "surron":Vector3(0,0.614,-0.451)}
const SUSP := ["Stock", "Rough ground", "Race", "Big hits", "Custom"]
const TUNES := [[100,100,100,100],[94,78,91,106],[106,112,104,120],[110,124,110,152]]

static func suspension(look: Dictionary, index: int) -> void:
	if index < 0 or index >= TUNES.size():
		return
	for end in ["fork_", "shock_"]:
		for i in 4:
			look[end + ["spring","comp","reb","bottom"][i]] = TUNES[index][i]

static func preset(look: Dictionary) -> int:
	for i in TUNES.size():
		var match_look := look.duplicate()
		suspension(match_look, i)
		if look == match_look:
			return i
	return TUNES.size()

static func graphics(look: Dictionary, with_gear := false) -> void:
	var index := clampi(int(look.get("mx_graphic", 0)), 0, COLOURS.size()-1)
	var colours: Array = COLOURS[index]
	if with_gear:
		look.merge({"kit":-1, "top_pattern":1, "bottom_pattern":1, "top_a":colours[0], "top_b":colours[1],
			"top_c":colours[2], "bottom_a":colours[1], "bottom_c":colours[2], "gloves":colours[1],
			"helmet_a":colours[0], "helmet_b":colours[2], "fh_shell_on":true, "fh_shell":colours[0],
			"fh_accent_on":true, "fh_accent":colours[2], "goggles_on":1, "goggle":colours[2], "lens":"#182336"}, true)
		return
	look["bike_kit"] = -1
	for k in ["frame","accent","decal","fork"]:
		look[k + "_on"] = index > 0
	look.merge({"frame":colours[0], "accent":colours[1], "decal":colours[2], "fork":colours[2]}, true)

static func _panel(parent: Node3D, at: Vector3, size: Vector3, colour: Color) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	mat.roughness = 0.48
	box.material = mat
	mi.mesh = box
	mi.position = at
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

static func plate(root: Node, look: Dictionary) -> void:
	var steer := root.get_node_or_null("Steer") as Node3D
	if not steer:
		return
	var id := str(root.get_meta("mx_model", ""))
	var number := clampi(int(look.get("mx_number",0)),0,999)
	var kit := clampi(int(look.get("mx_graphic",0)),0,COLOURS.size()-1)
	var old := steer.get_node_or_null("RacePlate")
	var key := [id,number,kit]
	if old:
		if old.get_meta("key") == key:
			return
		steer.remove_child(old)
		old.queue_free()
	if number == 0 or not MOUNTS.has(id):
		return
	var board := Node3D.new()
	board.name = "RacePlate"
	board.set_meta("key",key)
	steer.add_child(board)
	board.position = (MOUNTS[id] as Vector3) - steer.position
	board.basis = Basis(Vector3.RIGHT,0.39) * Basis(Vector3.UP,PI)
	if id == "surron":
		board.scale = Vector3.ONE * 0.82
	var colours: Array = COLOURS[kit]
	_panel(board, Vector3.ZERO, Vector3(0.246,0.186,0.012), Color(colours[1]))
	_panel(board, Vector3(0,-0.005,0.007), Vector3(0.231,0.159,0.004), Color(colours[0]))
	_panel(board, Vector3(0,0.081,0.007), Vector3(0.231,0.012,0.004), Color(colours[2]))
	var digits := Label3D.new()
	digits.font = UiStyle.heavy_font()
	digits.font_size = 96
	digits.outline_size = 0
	digits.pixel_size = 0.0011 if number >= 100 else 0.0015
	digits.text = str(number)
	digits.modulate = Color(colours[1])
	digits.position = Vector3(0,-0.004,0.011)
	digits.double_sided = false
	digits.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
	board.add_child(digits)
