class_name HouseProps
extends RefCounted
## The house's things that move or switch (House calls update() every frame): the fridge (its door
## swings open on a lit inside; grab a drink and it's in your hand a while), the fireplace and the
## fire pit (light / put out), the kitchen tap (water runs) and the stove (burners glow).

const FRIDGE_AT := Vector3(-0.76, 0, -4.56)          # (house space; its front faces +Z)
const OPEN := deg_to_rad(-105.0)

var house: House
var _door: Node3D
var _door_k := 0.0
var _fridge_open := false
var _fridge_light: OmniLight3D
var _fridge_thing: Dictionary
var _drink_thing: Dictionary
var _can: Node3D
var _can_t := 0.0
var _water: MeshInstance3D
var _water_t := 0.0
var _burners: Array[Node3D] = []
var _fire_on: Array[bool] = [true, true]


func _init(h: House) -> void:
	house = h


func build() -> void:
	_build_fridge()
	_build_tap()
	_build_stove()
	# fires: House.fires[0] is the fireplace, [1] the pit outside
	for i in mini(2, house.fires.size()):
		var p: Vector3 = [Vector3(0.55, 0.55, 0.2), Vector3(-5.0, HouseBuild.LAWN + 0.5, 12.6)][i]
		var d := {"at": p, "label": "Put out the fire", "near": 0.9}
		d["use"] = func() -> void:
			_fire_on[i] = not _fire_on[i]
			var f: Dictionary = house.fires[i]
			(f["light"] as OmniLight3D).visible = _fire_on[i]
			for fl: Node3D in f["flames"]:
				fl.visible = _fire_on[i]
			d["label"] = "Put out the fire" if _fire_on[i] else "Light the fire"
		house.things.append(d)


# ---------------------------------------------------------------- the fridge

func _build_fridge() -> void:
	var root := Node3D.new()
	root.name = "Fridge"
	root.transform = HouseBuild.at(FRIDGE_AT.x, FRIDGE_AT.z, 180)
	house.add_child(root)
	var k := HouseKit.new()
	var body := Color("#c8c4b8")
	var liner := Color("#eef0ee")
	# the cabinet: open at the front below the freezer, white inside
	k.box("metal", Vector3(0, 0.95, 0.32), Vector3(0.74, 1.86, 0.04), body)                 # back
	for s: float in [-1.0, 1.0]:
		k.box("metal", Vector3(s * 0.35, 0.95, 0), Vector3(0.04, 1.86, 0.68), body)          # sides
	k.box("metal", Vector3(0, 1.86, 0), Vector3(0.74, 0.04, 0.68), body)                    # top
	k.box("metal", Vector3(0, 0.04, 0), Vector3(0.74, 0.08, 0.68), body)                    # foot
	k.box("metal", Vector3(0, 1.28, 0), Vector3(0.70, 0.03, 0.66), liner)                   # freezer floor
	k.rbox("metal", Vector3(0, 1.57, -0.34), Vector3(0.74, 0.57, 0.05), 0.02, body)         # freezer door
	k.cyl("metal", Vector3(-0.30, 1.42, -0.375), Vector3(-0.30, 1.62, -0.375), 0.011, 0.011, HouseBuild.STEEL, 8)
	for e: Array in [[0.1, 1.62, "#d9b36a"], [0.2, 1.50, "#7d2f27"], [-0.05, 1.53, "#3c6e71"]]:
		k.box("plain", Vector3(e[0], e[1], -0.367), Vector3(0.075, 0.095, 0.004), Color(String(e[2])), Basis(Vector3.BACK, e[0]))
	k.box("plain", Vector3(0, 0.66, 0.295), Vector3(0.66, 1.16, 0.01), liner)               # inside, back
	for s: float in [-1.0, 1.0]:
		k.box("plain", Vector3(s * 0.325, 0.66, 0), Vector3(0.01, 1.16, 0.6), liner)
	var glass := Color(0.85, 0.92, 0.95)
	for y: float in [0.42, 0.74, 1.02]:
		k.box("plain", Vector3(0, y, 0.02), Vector3(0.64, 0.012, 0.56), glass)               # shelves
	k.rbox("plain", Vector3(0, 0.2, 0.02), Vector3(0.62, 0.2, 0.52), 0.02, Color(0.8, 0.9, 0.85))   # crisper
	# the food: milk, juice, bottles, cans, cheese, eggs, leftovers, a cake
	k.box("plain", Vector3(-0.2, 0.53, 0.1), Vector3(0.09, 0.2, 0.09), Color.WHITE)
	k.box("plain", Vector3(-0.2, 0.585, 0.055), Vector3(0.092, 0.05, 0.002), Color("#3a7bd5"))
	k.box("plain", Vector3(-0.08, 0.52, 0.12), Vector3(0.08, 0.18, 0.08), Color("#f0a030"))
	for i in 4:
		k.cyl("plain", Vector3(0.06 + i * 0.065, 0.43, 0.0), Vector3(0.06 + i * 0.065, 0.55, 0.0), 0.032, 0.032,
			[Color("#c8482f"), Color("#2f8f4f"), Color("#d9b36a"), Color("#3a3a8f")][i], 10)
	k.box("plain", Vector3(-0.15, 0.78, 0.05), Vector3(0.22, 0.06, 0.14), Color("#e9c95a"))
	for i in 6:
		k.ball("plain", Vector3(0.06 + (i % 3) * 0.06, 0.785, -0.05 + (i / 3) * 0.06), Vector3(0.024, 0.032, 0.024), Color("#f2e6d0"), 4, 7)
	k.cyl("plain", Vector3(0.12, 1.03, 0.08), Vector3(0.12, 1.11, 0.08), 0.12, 0.12, Color("#f4d3dc"), 14)
	k.cyl("plain", Vector3(0.12, 1.11, 0.08), Vector3(0.12, 1.125, 0.08), 0.12, 0.10, Color("#f7f2ea"), 14)
	k.ball("plain", Vector3(0.12, 1.14, 0.08), Vector3.ONE * 0.025, Color("#c8102e"), 4, 7)
	k.rbox("plain", Vector3(-0.17, 1.07, 0.06), Vector3(0.2, 0.08, 0.16), 0.02, Color(0.9, 0.95, 1.0))
	k.box("plain", Vector3(-0.17, 1.06, 0.06), Vector3(0.18, 0.05, 0.14), Color("#c96f3a"))
	for i in 3:
		k.ball("plain", Vector3(-0.15 + i * 0.12, 0.24, 0.0), Vector3(0.05, 0.05, 0.05), [Color("#d8473a"), Color("#e9a23b"), Color("#7d9a58")][i], 5, 8)
	_mesh(root, k, "FridgeBody")
	# the door, hinged on its right edge (seen from the front)
	_door = Node3D.new()
	_door.position = Vector3(0.37, 0, -0.34)
	root.add_child(_door)
	var d := HouseKit.new()
	d.rbox("metal", Vector3(-0.37, 0.66, -0.025), Vector3(0.74, 1.24, 0.05), 0.02, body)
	d.cyl("metal", Vector3(-0.67, 0.92, -0.06), Vector3(-0.67, 1.20, -0.06), 0.011, 0.011, HouseBuild.STEEL, 8)
	for y: float in [0.92, 1.20]:
		d.box("metal", Vector3(-0.67, y, -0.04), Vector3(0.02, 0.02, 0.04), HouseBuild.STEEL)
	for e: Array in [[-0.3, 1.1, "#c8482f"], [-0.2, 1.0, "#d9b36a"], [-0.45, 0.95, "#3c6e71"]]:
		d.box("plain", Vector3(e[0], e[1], -0.052), Vector3(0.09, 0.07, 0.004), Color(String(e[2])), Basis(Vector3.BACK, float(e[0]) * 0.6))
	d.box("plain", Vector3(-0.37, 0.7, 0.002), Vector3(0.66, 1.1, 0.01), liner)             # inside of the door
	for y: float in [0.35, 0.72, 1.05]:
		d.box("plain", Vector3(-0.37, y, 0.06), Vector3(0.62, 0.012, 0.1), glass)
		d.box("plain", Vector3(-0.37, y + 0.05, 0.11), Vector3(0.62, 0.1, 0.008), Color(0.85, 0.92, 0.95))
	for i in 5:
		var x := -0.62 + i * 0.12
		var c: Color = [Color("#2f8f4f"), Color("#c8482f"), Color("#f2e6d0"), Color("#7b4b6b"), Color("#f0a030")][i]
		d.cyl("plain", Vector3(x, 0.36, 0.06), Vector3(x, 0.55, 0.06), 0.03, 0.03, c, 8)
		d.cyl("plain", Vector3(x, 0.55, 0.06), Vector3(x, 0.6, 0.06), 0.03, 0.012, c, 8)
	for i in 3:
		d.box("plain", Vector3(-0.55 + i * 0.18, 0.79, 0.06), Vector3(0.1, 0.13, 0.06), [Color("#d8473a"), Color("#e6dac2"), Color("#e9c95a")][i])
	_mesh(_door, d, "FridgeDoor")
	_fridge_light = OmniLight3D.new()
	_fridge_light.position = Vector3(0, 1.15, 0.0)
	_fridge_light.light_color = Color("#e8f4ff")
	_fridge_light.light_energy = 0.0
	_fridge_light.omni_range = 1.6
	_fridge_light.light_cull_mask = 0xFFFFF & ~HouseBuild.UP
	root.add_child(_fridge_light)
	# using it: open / close; with it open, grab a drink
	_fridge_thing = {"at": FRIDGE_AT + Vector3(0, 1.0, 0.36), "label": "Open the fridge", "near": 0.7}
	_fridge_thing["use"] = _toggle_fridge
	house.things.append(_fridge_thing)
	_drink_thing = {"at": FRIDGE_AT + Vector3(0.1, 0.55, 0.2), "label": "Grab a drink", "near": 0.8}
	_drink_thing["use"] = _grab_drink


func _mesh(parent: Node3D, k: HouseKit, title: String) -> void:
	var mi := MeshInstance3D.new()
	mi.name = title
	mi.mesh = k.mesh(house.mats)
	parent.add_child(mi)


func _toggle_fridge() -> void:
	_fridge_open = not _fridge_open
	_fridge_thing["label"] = "Close the fridge" if _fridge_open else "Open the fridge"
	if _fridge_open:
		house.things.append(_drink_thing)
	else:
		house.things.erase(_drink_thing)


## A can of something cold, in your right hand for a while.
func _grab_drink() -> void:
	_drop_can()
	var skin: RiderSkin = house.walker.skin
	if skin == null or skin.skeleton == null:
		return
	var bone := skin.skeleton.find_bone("hand_r")
	if bone < 0:
		return
	var att := BoneAttachment3D.new()
	att.bone_idx = bone
	skin.skeleton.add_child(att)
	var k := HouseKit.new()
	var c: Color = [Color("#c8482f"), Color("#2f8f4f"), Color("#3a3a8f"), Color("#d9b36a")][randi() % 4]
	k.cyl("metal", Vector3(0, -0.06, 0), Vector3(0, 0.06, 0), 0.033, 0.033, c, 12)
	k.cyl("metal", Vector3(0, 0.06, 0), Vector3(0, 0.07, 0), 0.033, 0.026, HouseBuild.STEEL, 12)
	k.box("plain", Vector3(0, 0.0, -0.034), Vector3(0.04, 0.05, 0.002), Color.WHITE)
	var mi := MeshInstance3D.new()
	mi.mesh = k.mesh(house.mats)
	mi.position = Vector3(0, -0.07, -0.04)
	mi.rotation = Vector3(0, 0, 0)
	att.add_child(mi)
	_can = att
	_can_t = 60.0
	_toggle_fridge()                         # (and shut the door behind you)


func _drop_can() -> void:
	if _can and is_instance_valid(_can):
		_can.queue_free()
	_can = null


# ---------------------------------------------------------------- tap and stove

func _build_tap() -> void:
	var spout := Vector3(-3.10, 1.15, -4.63)
	_water = MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.011
	cm.bottom_radius = 0.016
	cm.height = 0.23
	cm.radial_segments = 8
	_water.mesh = cm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.82, 0.93, 1.0, 0.85)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.roughness = 0.05
	m.emission_enabled = true
	m.emission = Color(0.35, 0.45, 0.55)
	_water.material_override = m
	_water.position = spout + Vector3(0, -0.115, 0)
	_water.visible = false
	house.add_child(_water)
	var d := {"at": Vector3(-3.10, 1.05, -4.45), "label": "Turn on the tap", "near": 0.6}
	d["use"] = func() -> void:
		_water.visible = not _water.visible
		d["label"] = "Turn off the tap" if _water.visible else "Turn on the tap"
	house.things.append(d)


func _build_stove() -> void:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color("#ff5a1f")
	for x: float in [-5.65, -5.95]:
		for z: float in [-4.48, -4.72]:
			var mi := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = 0.045
			tm.outer_radius = 0.07
			tm.rings = 16
			tm.ring_segments = 6
			mi.mesh = tm
			mi.material_override = m
			mi.scale = Vector3(1, 0.15, 1)
			mi.position = Vector3(x, 0.93, z)
			mi.visible = false
			house.add_child(mi)
			_burners.append(mi)
	var glow := OmniLight3D.new()
	glow.light_color = Color("#ff7a3a")
	glow.light_energy = 0.4
	glow.omni_range = 1.2
	glow.position = Vector3(-5.8, 1.0, -4.6)
	glow.visible = false
	glow.light_cull_mask = 0xFFFFF & ~HouseBuild.UP
	house.add_child(glow)
	_burners.append(glow)
	var d := {"at": Vector3(-5.8, 1.0, -4.35), "label": "Turn on the stove", "near": 0.6}
	d["use"] = func() -> void:
		var on := not _burners[0].visible
		for b in _burners:
			b.visible = on
		d["label"] = "Turn off the stove" if on else "Turn on the stove"
	house.things.append(d)


# ---------------------------------------------------------------- every frame

func update(dt: float) -> void:
	var want := 1.0 if _fridge_open else 0.0
	if _door_k != want:
		_door_k = move_toward(_door_k, want, dt * 2.2)
		_door.rotation.y = OPEN * (1.0 - pow(1.0 - _door_k, 3.0) if _fridge_open else _door_k * _door_k * (3.0 - 2.0 * _door_k))
		_fridge_light.light_energy = 0.7 * smoothstep(0.0, 0.3, _door_k)
	if _water.visible:
		_water_t += dt
		_water.scale = Vector3(1.0 + 0.12 * sin(_water_t * 31.0), 1, 1.0 + 0.12 * cos(_water_t * 27.0))
	if _can:
		_can_t -= dt
		if _can_t <= 0.0:
			_drop_can()


## Leaving the house: put the can down.
func leave() -> void:
	_drop_can()
