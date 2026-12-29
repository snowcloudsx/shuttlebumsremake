class_name House
extends Node3D
## The house: where the game starts, in the workshop beside your bike, the door open. A living room, a kitchen,
## upstairs a bedroom and a walk-in closet, a porch and a yard with a fire pit, far off the map (like urban_spot.gd). You walk around in it
## (walker.gd), sit down on anything made for it, and use the things in it: the bike (go riding),
## the map board (house_map_picker.gd), the workbench (Garage), the computer (house_desktop.gd), the TV
## (your clips, house_tv.gd). Few things, each worth looking at (snow, 2026-12-28: it had got cluttered).
## Everyone in the house online shares one multiplayer room (KEY).
##
## What it looks like is in house_build.gd (built in code with house_kit.gd); what you bump into is
## a separate set of plain boxes. Main owns what the things do: it listens to `used`.

signal used(what: String)          # home (ride round here) / ride (the map) / maps / garage / closet / computer

## The photographed sky over the house (Poly Haven "Alps Field", CC0): 2k on desktop, 1k on the web.
## Sun at (u, v) in the panorama and its sky's average luminance, measured once from the file.
static func sky() -> Dictionary:
	var big := "res://assets/realworld/sky_alps_field.hdr"
	var path := big if ResourceLoader.exists(big) else "res://assets/house/sky_alps_field_1k.hdr"
	if not ResourceLoader.exists(path):
		return {}
	return {"tex": load(path), "u": 0.5996, "v": 0.2656, "lum": 0.305}

const ORIGIN := Vector3(0, 0, -3000)
const KEY := "sig-10a3000000000001"       # the multiplayer room (the relay takes any sig- key)
const REACH := 1.5
const SMALL := 32                          # collision layer for thin things the camera ignores
const BIKE_AT := Vector3(4.15, 0, 1.5)
const BIKE_LIFT := 0.24                    # in the work stand: the wheels hang clear of the floor
const DRIVE := Vector3(4.6, HouseBuild.LAWN, 11.4)        # where R puts you when that's the nearest start
const RACK := 3                             # places in the workshop's rack: the bikes you're not on
const MIRROR_LAYER := 1 << 18              # only the closet mirror sees this layer

static var been_here := false              # this run (survives a map change)

var net: Net
var walker: Walker
var active := false                         # you're home: on foot, or ...
var riding := false                        # ... on the bike, round the yard (home_yard.gd)
var yard: HomeYard
var map_name := ""                         # the map the road leads to
var cows: Array[Dictionary] = []           # {n, ap, run, dir, turn, [walk]}
var parked := Transform3D()                # the bike's place: on the ground, facing -Z of it (house space)
var in_stand := false                      # ... or up in the work stand
var radio := false                         # music on (the computer): Main fades it in
var volume := 0.7                          # Main: the ride sounds' volume setting
var seats: Array[Dictionary] = []          # {xf, h, recline, foot, reach, label, [use]}
var things: Array[Dictionary] = []         # {at, label, use, near}
var target := {}                           # what E would use now

var lamps: Array[OmniLight3D] = []
var fires: Array[Dictionary] = []          # {light, flames, energy}
var glow: StandardMaterial3D
var tv_mat: StandardMaterial3D
var tv_light: OmniLight3D
var tv_pics: Array[Texture2D] = []
var mats := {}                             # HouseBuild's materials
var mirror := {}                           # HouseBuild: {at, size, n, room, stand}
var bike: Bike
var _stand: MeshInstance3D
var _stage := ""                           # the Garage is open here: "shop" / "closet"
var _work_t := 0.0
var _work_focus := Vector3.INF
var _up := false
var _trees: Node3D
var _trees_rich := -1
var _trees_t := 0.0
var _mirror_vp: SubViewport
var _mirror_cam: Camera3D
var _mirror_body: MeshInstance3D

var _tv_on := true
var _tv_t := 0.0
var _prompt: Button
var _prompt_text: Label
var _prompt_chip: Label
var _prompt2: Button
var _prompt2_text: Label
var _prompt2_chip: Label
var _title: VBoxContainer
var _title_sub: Label
var _hint: HBoxContainer
var _slow_t := 0.0                         # how long you've been (nearly) standing still on the bike
var _bike_thing := {}
var _bike_solid: StaticBody3D
var _kick: MeshInstance3D                  # the parked bike's kickstand
var _ui: CanvasLayer
var _steps: Array[AudioStreamWAV] = []
var _step_player: AudioStreamPlayer
var _fire_player: AudioStreamPlayer3D
var _captured := false
var _hint_t := 0.0
var _hint_mode := -1
var _time := 0.0
var _cow_anims: Array[AnimationPlayer] = []
var tv: HouseTV
var _cow_walk: Array[Dictionary] = []


func build() -> void:
	position = ORIGIN
	HouseBuild.new(self).run()
	_sounds()
	walker = Walker.new()
	walker.name = "Walker"
	add_child(walker)
	walker.collision_mask = 1 | SMALL
	walker.stepped.connect(_on_step)
	_build_mirror()
	_cows()
	yard = HomeYard.new()
	yard.name = "HomeYard"
	add_child(yard)
	yard.build(self, mats)
	_fill_rack()
	_bike_thing = {"at": Vector3.ZERO, "label": "Ride", "use": "home", "label2": "Go to %s", "use2": "ride", "near": 1.3, "reach": 2.8}
	things.append(_bike_thing)
	things.append({"at": yard.arch.origin + Vector3(0, 1.0, 0), "label": "Go to the trails", "use": "ride", "near": 2.0})
	_bike_solid = StaticBody3D.new()           # (what you bump into: it goes where the bike's left)
	_bike_solid.collision_layer = 1
	_bike_solid.collision_mask = 0
	for e: Array in [[Vector3(0, 0.62, 0), Vector3(0.34, 1.24, 1.9)], [Vector3(0, 0.95, -0.45), Vector3(0.76, 0.5, 0.26)]]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = e[1]
		cs.shape = box
		cs.position = e[0]
		_bike_solid.add_child(cs)
	add_child(_bike_solid)
	tv = HouseTV.new()
	tv.name = "TV"
	tv.house = self
	add_child(tv)
	_build_ui()
	process_mode = Node.PROCESS_MODE_PAUSABLE
	hide()
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	_ui.hide()


# ---------------------------------------------------------------- cows

const COW := "res://assets/house/cow.fbx"      # Quaternius "Farm Animals" (CC0), animated
const COW_SCALE := 0.27                         # its 9 m to a cow's 2.4 m

## Cows out on the meadow, some black-and-white, some Swiss brown: most stand chewing (Idle,
## each at its own point in the loop), two wander slowly round a loop.
func _cows() -> void:
	if not ResourceLoader.exists(COW):
		return
	var scene: PackedScene = load(COW)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var brown: StandardMaterial3D
	var lawn := HouseBuild.LAWN
	for e: Array in [[-19.0, 13.0, 60.0], [-24.0, 17.0, 200.0], [-31.0, 24.0, 80.0], [28.0, 46.0, -40.0],
			[-30.0, -18.0, 120.0], [-22.0, -24.0, 15.0], [12.0, -28.0, 250.0], [34.0, 44.0, 140.0],
			[-38.0, 6.0, 0.0, 9.0], [28.0, -20.0, 0.0, 7.0]]:
		var cow: Node3D = scene.instantiate()
		cow.scale = Vector3.ONE * COW_SCALE * rng.randf_range(0.92, 1.06)
		cow.position = Vector3(e[0], lawn + HouseBuild.ground(e[0], e[1]), e[1])
		cow.rotation.y = deg_to_rad(e[2])
		add_child(cow)
		if rng.randf() < 0.5:
			for mi in cow.find_children("*", "MeshInstance3D", true, false):
				var m := mi as MeshInstance3D
				if brown == null:
					brown = (m.mesh.surface_get_material(0) as StandardMaterial3D).duplicate()
					brown.albedo_color = Color("#7a4a2c")
				m.set_surface_override_material(0, brown)
		var ap: AnimationPlayer = cow.find_child("AnimationPlayer", true, false)
		if ap == null:
			continue
		var walk := e.size() > 3
		var anim := "Armature|WalkSlow" if walk else "Armature|Idle"
		if ap.has_animation(anim):
			ap.get_animation(anim).loop_mode = Animation.LOOP_LINEAR
			ap.play(anim)
			ap.seek(rng.randf() * ap.current_animation_length, true)
			ap.speed_scale = rng.randf_range(0.8, 1.1)
		ap.active = false
		_cow_anims.append(ap)
		cows.append({"n": cow, "ap": ap, "run": 0.0, "dir": Vector3.FORWARD, "turn": 1.0 if rng.randf() < 0.5 else -1.0, "calm": anim, "pace": ap.speed_scale})
		if walk:
			var r: float = e[3]
			_cow_walk.append({"n": cow, "o": Vector3(e[0], lawn, e[1]), "r": r, "a": rng.randf() * TAU,
				"w": 0.45 / r * (1.0 if rng.randf() < 0.5 else -1.0)})
			cows[-1]["walk"] = _cow_walk[-1]


## A startled cow: running, and after that back to what it was doing, wherever it got to.
func cow_play(c: Dictionary, anim: String) -> void:
	var ap: AnimationPlayer = c["ap"]
	if not ap.has_animation(anim):
		return
	ap.get_animation(anim).loop_mode = Animation.LOOP_LINEAR
	ap.play(anim, 0.2)
	ap.speed_scale = 1.15 if anim.ends_with("Run") else float(c["pace"])


func cow_rest(c: Dictionary) -> void:
	c["run"] = 0.0
	cow_play(c, c["calm"])
	if c.has("walk"):                            # its loop goes on from here
		var w: Dictionary = c["walk"]
		var a: float = w["a"]
		w["o"] = (c["n"] as Node3D).position - Vector3(cos(a), 0, sin(a)) * float(w["r"])


# ---------------------------------------------------------------- things you can switch

## You're downstairs and near enough the TV to see it (else it isn't filmed: a second 3D view costs).
func _tv_near() -> bool:
	if get_viewport().get_camera_3d() != walker.cam:
		return false                          # (the clip editor or a menu's camera: the puppet would be in its shot)
	var l := to_local(walker.global_position)
	return l.y < 2.0 and l.distance_to(Vector3(-6.45, 1.1, 1.8)) < HouseTV.NEAR


func toggle_tv() -> void:
	# showing your clips: the next one, and off after the last
	if _tv_on and tv.has_clips():
		if tv.next():
			return
	_tv_on = not _tv_on
	if _tv_on and tv.has_clips():
		tv.next()
	if tv_mat:
		tv_mat.albedo_color = Color.WHITE if _tv_on else Color(0.015, 0.015, 0.02)
	if tv_light:
		tv_light.visible = _tv_on


func toggle_radio() -> void:
	radio = not radio


# ---------------------------------------------------------------- sound

func _sounds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	const RATE := 22050
	for i in 4:                        # footsteps: a dull thump with a little scuff
		var n := int(RATE * 0.11)
		var data := PackedByteArray()
		data.resize(n * 2)
		var low := 0.0
		var f := 88.0 + 12.0 * i
		for s in n:
			var t := float(s) / RATE
			low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.16)
			var v := low * exp(-t * 70.0) * 0.9 + sin(TAU * f * t) * exp(-t * 42.0) * 0.5
			data.encode_s16(s * 2, int(clampf(v * minf(t * 900.0, 1.0), -1.0, 1.0) * 20000.0))
		_steps.append(_wav(data, RATE, false))
	_step_player = AudioStreamPlayer.new()
	add_child(_step_player)
	# the fire: a soft rumble with pops
	var m := RATE * 3
	var crackle := PackedFloat32Array()
	crackle.resize(m)
	var b := 0.0
	for s in m:
		b = lerpf(b, rng.randf_range(-1.0, 1.0), 0.05)
		crackle[s] = b * 0.25
	for p in 42:
		var at := rng.randi() % (m - 900)
		var gain := pow(rng.randf(), 2.5) * 0.9 + 0.05
		for s in 500:
			crackle[at + s] += rng.randf_range(-1.0, 1.0) * gain * exp(-s / 50.0)
	var fd := PackedByteArray()
	fd.resize(m * 2)
	for s in m:
		fd.encode_s16(s * 2, int(clampf(crackle[s], -1.0, 1.0) * 16000.0))
	_fire_player = AudioStreamPlayer3D.new()
	_fire_player.stream = _wav(fd, RATE, true)
	_fire_player.unit_size = 1.6
	_fire_player.max_distance = 9.0
	_fire_player.position = Vector3(0.8, 0.4, 0.2)
	add_child(_fire_player)


static func _wav(data: PackedByteArray, rate: int, loop: bool) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = data.size() / 2
	return w


func _on_step(hard: bool) -> void:
	_step_player.stream = _steps[randi() % _steps.size()]
	var tone := 0.92
	var level := 0.0
	for i in walker.get_slide_collision_count():
		var hit := walker.get_slide_collision(i)
		if hit.get_normal().y < 0.5 or not hit.get_collider() is Node:
			continue
		var floor_node := hit.get_collider() as Node
		match floor_node.get_meta("audio_surface", floor_node.get_meta("surface", "")):
			"grass":
				tone = 0.75
				level = -4.0
			"wood": tone = 1.05
			"concrete": tone = 1.22
		break
	_step_player.pitch_scale = randf_range(0.93, 1.07) * tone
	_step_player.volume_db = linear_to_db(maxf(volume, 0.0001)) + level + (-15.0 if hard else -21.0)
	_step_player.play()


# ---------------------------------------------------------------- being there

## Your bike as you come home: on its mat in the workshop, its nose to the open door (house space).
static func home_spot() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI), BIKE_AT)


## You start in the workshop by your bike, looking past it out of the door (Main parked it: park()).
func enter() -> void:
	active = true
	riding = false
	show()
	_on_foot(true)
	_fire_player.play()
	var xf := HouseBuild.at(2.95, -0.85, 184)
	walker.place(Transform3D(xf.basis, to_global(xf.origin)))
	walker.cam.make_current()
	_hint_t = 14.0
	_title_sub.text = ("Hop on and ride around, or take the road to %s" % map_name) if map_name != "" else "Hop on and ride around"
	_plant_trees()
	_skin_floor(true)


func _on_foot(on: bool) -> void:
	walker.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
	walker.visible = on
	walker.skin.visible = on
	for cs: CollisionShape3D in _bike_solid.get_children():
		cs.disabled = not on
	if _kick:
		_kick.visible = on and not in_stand


# ---------------------------------------------------------------- the rack: your other bikes

var _rack: Array[Dictionary] = []          # {model, n (its copy), thing, paint}
var _rack_on := -1                         # the bike you were on when it was last put in order
var _rack_look := 0
var _rack_t := 0.0

## A place in the rack, on the floor (house space): front wheel to the wall, at a slant.
static func rack_xf(i: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, -PI * 0.5 + 0.42), Vector3(5.95, 0.0, 3.55 - i * 1.2))


## IDs survive catalogue changes. Keep valid slots in place even if the
## current bike changed elsewhere or a saved model is no longer available.
func _rack_models(on: int) -> Array[int]:
	var cfg := ConfigFile.new()
	cfg.load(HomeYard.SAVE)
	var slots: Array[int] = []
	for slot in mini(RACK, BikeCatalog.count() - 1):
		var id := str(cfg.get_value("rack", str(slot), ""))
		var model := BikeCatalog.index_of(id)
		slots.append(model if model != on and not slots.has(model) else -1)
	for slot in slots.size():
		if slots[slot] >= 0:
			continue
		for i in BikeCatalog.count():
			var model := posmod(i - RACK, BikeCatalog.count())
			if model != on and not slots.has(model):
				slots[slot] = model
				break
	return slots


func _save_rack() -> void:
	var cfg := ConfigFile.new()
	cfg.load(HomeYard.SAVE)
	for i in _rack.size():
		cfg.set_value("rack", str(i), BikeCatalog.at(_rack[i]["model"])["id"])
	if cfg.save(HomeYard.SAVE) != OK:
		yard.say("Couldn’t save the bike rack")


func _cycle_rack(slot: int) -> void:
	var current := int(_rack[slot]["model"])
	for step in range(1, BikeCatalog.count()):
		var model := (current + step) % BikeCatalog.count()
		if model == _rack_on or _rack.any(func(e: Dictionary) -> bool: return e["model"] == model):
			continue
		_rack_put(slot, model)
		_paint_rack()
		_save_rack()
		return


## Copies of the bikes you're not on, in your paint. Walk up to one and ride it; yours takes its place.
func _fill_rack() -> void:
	if OS.has_feature("web"):
		return                               # (that many bikes at once is a lot for a browser)
	var on := BikeCatalog.index_for_look(GarageLook.get_look())
	_rack_on = on
	for i in _rack_models(on):
		var at := rack_xf(_rack.size())
		var thing := {"at": at * Vector3(0, 0.9, 0.35), "label": "", "use": "", "near": 1.4, "reach": 1.7}
		thing["label2"] = "Change display bike"
		thing["use2"] = _cycle_rack.bind(_rack.size())
		things.append(thing)
		var body := StaticBody3D.new()
		body.collision_layer = 1
		body.collision_mask = 0
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(0.36, 1.2, 1.9)
		cs.shape = box
		cs.position = Vector3(0, 0.6, 0)
		body.add_child(cs)
		body.transform = at
		add_child(body)
		_rack.append({"model": -1, "n": null, "thing": thing, "paint": {}})
		_rack_put(_rack.size() - 1, i)
	_paint_rack()


func _rack_put(slot: int, model: int) -> void:
	var e := _rack[slot]
	if e["n"]:
		(e["n"] as Node3D).queue_free()
	var m: Dictionary = Bike.MODELS[model]
	var n := Bike.visual_copy(model)
	n.transform = rack_xf(slot) * Transform3D(Basis(), Vector3(0, float(m["r"]) + 0.024, 0))
	n.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 15.0
	add_child(n)
	e["n"] = n
	e["model"] = model
	e["paint"] = {}
	var thing: Dictionary = e["thing"]
	thing["label"] = "Ride the %s" % BikeCatalog.at(model)["name"]
	thing["use"] = "bike:%d" % model


func _paint_rack() -> void:
	var look := GarageLook.get_look()
	_rack_look = _paint_key(look)
	for e in _rack:
		Bike.paint_tree(e["n"], look, e["paint"])


func _paint_key(look: Dictionary) -> int:
	var v := []
	for key: String in GarageLook.BIKE_KEYS:
		if key != "bike" and key != "bike_model":
			v.append(look.get(key))
	return hash(v)


## You're on another bike (from the rack, the Garage, Settings): the one you had goes where it was.
func sort_rack(now: int) -> void:
	if _rack.is_empty():
		return
	if now != _rack_on:
		for i in _rack.size():
			if int(_rack[i]["model"]) == now:
				_rack_put(i, _rack_on)
				_save_rack()
				_rack_look = 0
				break
		_rack_on = now
	if _rack_look != _paint_key(GarageLook.get_look()):
		_paint_rack()


## Where you set off on a bike out of the rack (world).
func rack_start() -> Transform3D:
	return global_transform * Transform3D(Basis(Vector3.UP, PI), Vector3(3.85, 0.0, 2.6))


# ---------------------------------------------------------------- your bike, here

## Stood on its kickstand at `at` (on the ground, house space, facing its -Z). Returns where that puts the
## bike in the world.
func park(b: Bike, at: Transform3D) -> Transform3D:
	bike = b
	yard.bike = b
	if _stand == null:
		stand_bike(b)                        # (the work stand's there, empty)
	in_stand = false
	_stand.hide()
	parked = at
	var up := b.wheel_r + float(b.rig["down"])
	var lean := Basis(Vector3.BACK, deg_to_rad(7.0))       # over to the left, onto the stand
	var xf := at * Transform3D(lean, lean * Vector3(0, up, 0))
	var k := HouseKit.new()
	var bb: Vector3 = b.rig["bb"]
	var top := xf * (bb + Vector3(-0.05, -0.02, 0.12))
	var foot := at * Vector3(-0.27, 0.0, bb.z + 0.2)
	k.cyl("metal", top, foot, 0.011, 0.011, Color("#1c1d20"), 8)
	k.box("metal", foot + Vector3(0, 0.008, 0), Vector3(0.05, 0.016, 0.07), Color("#1c1d20"), at.basis)
	if _kick == null:
		_kick = MeshInstance3D.new()
		add_child(_kick)
	_kick.mesh = k.mesh(mats)
	_kick.visible = true
	_bike_placed(at)
	return global_transform * xf


func _bike_placed(at: Transform3D) -> void:
	_bike_thing["at"] = at * Vector3(0, 0.85, 0)
	_bike_solid.transform = at


## The same spot, another bike (the Garage, Settings > Bike).
func repark(b: Bike) -> Transform3D:
	return stand_bike(b) if in_stand else park(b, parked)


## Where you ride off from (world, on the ground): out of the stand, or just as it's parked.
func mount_xf() -> Transform3D:
	var at := parked
	if in_stand:
		at = Transform3D(Basis(Vector3.UP, PI), BIKE_AT + Vector3(-0.55, 0, 0.9))
	return global_transform * at


func get_on() -> void:
	riding = true
	_slow_t = 0.0
	target = {}
	walker.control = false
	if walker.sitting():
		walker.seat = {}
		walker.sit_k = 0.0
	_on_foot(false)
	_free_mouse()
	yard.fresh()


## Slow enough to step off?
func can_get_off() -> bool:
	return riding and bike != null and not bike.is_crashed and bike.since_ground < 0.1 and bike.speed < 1.8


## Off the bike, right here: it stands where you stopped, and you beside it. Returns where the bike goes (world).
func get_off() -> Transform3D:
	riding = false
	yard.fresh()
	var space := get_world_3d().direct_space_state
	var f := -bike.global_basis.z
	f = Vector3(f.x, 0, f.z).normalized()
	var down := func(p: Vector3) -> Vector3:
		var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.8, p + Vector3.DOWN * 2.5, 1)
		var hit := space.intersect_ray(q)
		return hit["position"] if not hit.is_empty() else p + Vector3.DOWN * (bike.wheel_r + float(bike.rig["down"]))
	var a: Vector3 = down.call(bike.global_position + f * 0.6)
	var b: Vector3 = down.call(bike.global_position - f * 0.6)
	if (a - b).length() < 0.4:
		a = b + f
	var at := global_transform.affine_inverse() * Transform3D(Basis.looking_at((a - b).normalized()), (a + b) * 0.5)
	var to := park(bike, at)
	_on_foot(true)
	# onto free ground: the left, the right, behind, in front
	var shape := CapsuleShape3D.new()
	shape.radius = Walker.RADIUS + 0.02
	shape.height = Walker.HEIGHT
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = walker.collision_mask
	var spot := to_global(at * Vector3(-0.85, 0.05, 0.1))
	for e: Vector3 in [Vector3(-0.85, 0, 0.1), Vector3(0.85, 0, 0.1), Vector3(-1.1, 0, 0.7), Vector3(1.1, 0, 0.7), Vector3(0, 0, 1.6), Vector3(0, 0, -1.6),
			Vector3(-1.6, 0, 0), Vector3(1.6, 0, 0)]:
		var p: Vector3 = down.call(to_global(at * e))
		q.transform = Transform3D(Basis(), p + Vector3(0, Walker.HEIGHT * 0.5 + 0.05, 0))
		if space.intersect_shape(q, 1).is_empty():
			spot = p + Vector3(0, 0.02, 0)
			break
	walker.place(Transform3D(Basis.looking_at(f), spot))
	walker.cam.make_current()
	_skin_floor(true)
	return to


## Where R puts you while you ride here (world): the nearest place to start from.
func restart_xf() -> Transform3D:
	var p := to_local(bike.global_position)
	var best := Transform3D(Basis(Vector3.UP, PI), DRIVE)
	for e: Transform3D in [yard.track_xf("loop", 11.6), yard.track_xf("pump", 0.4), yard.track_xf("loop", 131.0),
			Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(HomeYard.BARN.position.x + 1.5, HouseBuild.LAWN + 0.03, HomeYard.BARN.get_center().y))]:
		if e.origin.distance_to(p) < best.origin.distance_to(p):
			best = e
	return global_transform * best


## Every frame from Main while you ride here: `on`: nothing's open over it.
func ride_ui(on: bool) -> void:
	_ui.visible = on


## E / X while riding: off the bike, if it's standing still.
func wants_off(event: InputEvent) -> bool:
	if event.is_echo() or _slow_t < 0.2 or not can_get_off():
		return false
	var key := (event as InputEventKey).physical_keycode if event is InputEventKey and event.pressed else KEY_NONE
	var btn: int = (event as InputEventJoypadButton).button_index if event is InputEventJoypadButton and event.pressed else -1
	return key == KEY_E or btn == JOY_BUTTON_X


func _physics_process(dt: float) -> void:
	if not active or yard == null:
		return
	if riding:
		yard.ride_step(dt)


func leave() -> void:
	active = false
	riding = false
	hide()
	walker.show()
	yard.fresh()
	yard._ui.hide()
	walker.control = false
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	walker.seat = {}
	_ui.hide()
	_fire_player.stop()
	_free_mouse()
	stage_end()
	_skin_floor(true)
	_mirror_frame()


## Under a roof at p (world)? Rain and snow stay out.
func roofed(p: Vector3) -> bool:
	var l := to_local(p)
	if HomeYard.BARN.has_point(Vector2(l.x, l.z)):
		return l.y < 8.0
	return absf(l.x) < 7.3 and l.z > -5.3 and l.z < (7.8 if l.x < 1.6 else 5.3) and l.y < 8.0


func _process(dt: float) -> void:
	if _cow_anims.size() > 0 and _cow_anims[0].active != active:
		for ap in _cow_anims:
			ap.active = active                   # (no cows chewing while you're out riding)
	if not active:
		if tv:
			tv.pause()
		return
	_time += dt
	for cow in cows:
		if cow.has("walk"):
			(cow["walk"] as Dictionary)["off"] = float(cow["run"]) > 0.0
	for c: Dictionary in _cow_walk:              # the two that wander: slowly round a loop
		if bool(c.get("off", false)):
			continue
		c["a"] = float(c["a"]) + dt * float(c["w"])
		var o: Vector3 = c["o"]
		var r: float = c["r"]
		var a := float(c["a"])
		var n: Node3D = c["n"]
		var cp := o + Vector3(cos(a), 0, sin(a)) * r
		cp.y = HouseBuild.LAWN + HouseBuild.ground(cp.x, cp.z)
		n.position = cp
		n.rotation.y = -a + (PI if float(c["w"]) > 0.0 else 0.0)
	if not riding and walker.global_position.y < ORIGIN.y - 6.0:          # (shouldn't happen; never leave you falling)
		enter()
	walker.pace = 1.0 if roofed(walker.global_position) else 1.35
	yard.frame(dt, riding, _ui.visible)
	if not active:
		return                               # (out through the arch: the map's loading in)
	_slow_t = _slow_t + dt if can_get_off() and not Input.is_action_pressed("throttle") else 0.0       # (not as you set off)
	var up := to_local(walker.global_position).y > HouseBuild.F - 1.0
	for e in _rack:                          # (the floor hides them from you upstairs, but not from the graphics card)
		(e["n"] as Node3D).visible = not up
	_rack_t -= dt
	if _rack_t <= 0.0 and bike:
		_rack_t = 0.5
		if _stage == "":
			sort_rack(bike.model)
	for i in fires.size():
		var f: Dictionary = fires[i]
		var flick := 0.85 + 0.10 * sin(_time * 9.0 + i) + 0.08 * sin(_time * 23.0 + i * 2.0) + 0.05 * sin(_time * 41.0)
		(f["light"] as OmniLight3D).light_energy = float(f["energy"]) * flick
		var fl: Array = f["flames"]
		for j in fl.size():
			var s := 0.78 + 0.22 * sin(_time * (6.0 + j * 1.3) + j * 2.1) + 0.10 * sin(_time * 17.0 + j)
			(fl[j] as Node3D).scale = Vector3(1.0 + 0.12 * sin(_time * 8.0 + j), s, 1.0)
	if _tv_on and tv_mat and tv.has_clips():                # your saved clips, when you're near enough to see
		tv_mat.albedo_texture = tv.texture()
		tv_mat.albedo_color = Color.WHITE
		tv.play(dt, _tv_near())
	else:
		tv.pause()
	if not tv.has_clips() and _tv_on and tv_mat and tv_pics.size() > 1:    # else the TV goes through the maps
		_tv_t += dt
		tv_mat.albedo_texture = tv_pics[int(_tv_t / 7.0) % tv_pics.size()]
		var part := fmod(_tv_t, 7.0)
		var v := clampf(minf(part, 7.0 - part) / 0.35, 0.0, 1.0)
		tv_mat.albedo_color = Color(v, v, v)
	_trees_t -= dt
	if _trees_t <= 0.0:
		_trees_t = 0.5
		_plant_trees()
	_skin_floor()
	_mirror_frame()
	_stage_frame(dt)
	_find_target()
	_update_ui(dt)


## The seat or thing in reach that you're facing most.
func _find_target() -> void:
	target = {}
	if not walker.control or walker.sitting():
		return
	var me := to_local(walker.global_position)
	var look := -walker.heading().z
	var best := -INF
	for group: Array in [seats, things]:
		for e: Dictionary in group:
			var seat := e.has("xf")
			var at: Vector3 = (e["xf"] as Transform3D) * (e.get("aim", Vector3.ZERO) as Vector3) + Vector3(0, float(e["h"]) + 0.25, 0) if seat else e["at"]
			var to := Vector3(at.x - me.x, 0, at.z - me.z)
			var d := to.length()
			if d > (REACH if seat else float(e.get("reach", REACH + 0.35))):
				continue
			var face := to.normalized().dot(look) if d > 0.25 else 1.0
			if face < 0.35:
				continue
			var score := face * 1.6 - d
			if score <= best or (seat and _taken(e)):
				continue
			# nothing in the way (a wall, the back of the sofa)
			var ray := PhysicsRayQueryParameters3D.create(to_global(me + Vector3(0, 1.25, 0)), to_global(at), 1)
			var hit := walker.get_world_3d().direct_space_state.intersect_ray(ray)
			if not hit.is_empty() and (hit["position"] as Vector3).distance_to(to_global(at)) > (0.12 if seat else float(e["near"])):
				continue
			best = score
			target = e


## Somebody else is sitting there.
func _taken(s: Dictionary) -> bool:
	if net == null:
		return false
	var at := to_global((s["xf"] as Transform3D).origin)
	for p: Dictionary in net.players.values():
		if p.rider == null or not is_instance_valid(p.rider):
			continue
		var r: RemoteRider = p.rider
		if r.visible and r._rider:
			var o := r._rider.global_position
			if Vector2(o.x - at.x, o.z - at.z).length() < 0.35:
				return true
	return false


## F / Y: the other thing it's for (the bike: straight to the map).
func interact_other() -> void:
	if not riding and not walker.sitting() and target.has("use2"):
		if target["use2"] is Callable:
			(target["use2"] as Callable).call()
		else:
			used.emit(str(target["use2"]))


## E / X: sit, get up, or use what's in front of you.
func interact() -> void:
	if riding:
		if can_get_off():
			used.emit("off")
		return
	if walker.sitting():
		if walker.seated() and walker.seat.has("use"):
			used.emit(str(walker.seat["use"]))
		else:
			get_up()
		return
	if target.is_empty():
		return
	if target.has("xf"):
		var s := target.duplicate()
		s["xf"] = global_transform * (target["xf"] as Transform3D)
		walker.sit(s)
	elif target["use"] is Callable:
		(target["use"] as Callable).call()
	else:
		used.emit(str(target["use"]))


## Out of a seat onto free floor: in front of it if there's room, else beside or behind it.
func get_up() -> void:
	if not walker.seated():
		return
	var xf: Transform3D = walker.seat["xf"]
	var spots: Array = walker.seat.get("exits", []).duplicate()
	var shape := CapsuleShape3D.new()
	shape.radius = Walker.RADIUS + 0.015
	shape.height = Walker.HEIGHT
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = walker.collision_mask
	spots.append_array([Vector3(0, 0, -0.72), Vector3(0, 0, -0.86), Vector3(0.45, 0, -0.80), Vector3(-0.45, 0, -0.80),
			Vector3(0.75, 0, 0), Vector3(-0.75, 0, 0), Vector3(0.75, 0, -0.4), Vector3(-0.75, 0, -0.4),
			Vector3(0, 0, 0.75), Vector3(0.6, 0, 0.6), Vector3(-0.6, 0, 0.6)])
	for e: Vector3 in spots:
		var p := xf * e
		q.transform = Transform3D(Basis(), p + Vector3(0, Walker.HEIGHT * 0.5 + 0.03, 0))
		if walker.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			walker.stand_up(p)
			return
	walker.stand_up(to_global(Vector3(-0.3, 0, 3.7)))


# ---------------------------------------------------------------- input (from Main)

## True if the house used it. Main only calls this while nothing is open over the house.
func handle(event: InputEvent) -> bool:
	if event.is_echo():
		return false
	var key := (event as InputEventKey).physical_keycode if event is InputEventKey and event.pressed else KEY_NONE
	var btn: int = (event as InputEventJoypadButton).button_index if event is InputEventJoypadButton and event.pressed else -1
	if (key == KEY_F or btn == JOY_BUTTON_Y) and target.has("use2") and not walker.sitting():
		interact_other()
	elif key == KEY_E or key == KEY_F or btn == JOY_BUTTON_X:
		interact()
	elif event.is_action_pressed("camera_cycle"):
		walker.first_person = not walker.first_person
	elif event.is_action_pressed("pop"):
		if walker.sitting():
			get_up()
		else:
			walker.jump()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and not walker.touch and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED       # (a browser only gives the mouse on a click)
	else:
		return false
	return true


## Every frame from Main: `on` while you're in control (no menu, chat or panel open).
## Returns true when the browser took the mouse back (Esc there): time for the menu.
func set_control(on: bool) -> bool:
	walker.control = on
	_ui.visible = on and _stage == ""         # (no "Go riding" prompt under the Garage)
	if not on:
		_free_mouse()
		return false
	if walker.seated() and walker._move_input().length() > 0.5:
		get_up()
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_captured = true
	elif OS.has_feature("web"):
		if _captured:
			_captured = false
			return true
	elif not walker.touch and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_captured = true
	return false


func _free_mouse() -> void:
	if not _captured:
		return
	_captured = false
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var pad := get_tree().root.get_node_or_null(Pad.NAME) as Pad
	if pad and Pad.using_pad:              # a controller keeps the pointer hidden in menus
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		pad._we_hid = true


# ---------------------------------------------------------------- prompts

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 6                          # (over the touch sticks, so the prompt can be tapped)
	add_child(_ui)
	var root := Control.new()
	root.theme = UiStyle.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(root)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	col.grow_horizontal = Control.GROW_DIRECTION_BOTH
	col.grow_vertical = Control.GROW_DIRECTION_BEGIN
	col.offset_bottom = -118
	col.add_theme_constant_override("separation", 7)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(col)
	var made := []
	for i in 2:                            # E: use it; F: the other thing it's for
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		for st in ["normal", "hover", "pressed", "focus", "disabled"]:
			b.add_theme_stylebox_override(st, UiStyle.glass(16.0, 7.0))
		b.pressed.connect(interact if i == 0 else interact_other)
		col.add_child(b)
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(row)
		var chip := UiStyle.chip("E" if i == 0 else "F")
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(chip)
		var text := UiStyle.slanted("", 23 if i == 0 else 18, UiStyle.CREAM)
		text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(text)
		row.minimum_size_changed.connect(func() -> void: b.custom_minimum_size = row.get_combined_minimum_size() + Vector2(34, 12))
		made.append([b, text, chip.find_children("*", "Label", true, false)[0]])
	_prompt = made[0][0]
	_prompt_text = made[0][1]
	_prompt_chip = made[0][2]
	_prompt2 = made[1][0]
	_prompt2_text = made[1][1]
	_prompt2_chip = made[1][2]
	# where you are, and the keys along the bottom, for the first seconds
	_title = VBoxContainer.new()
	_title.position = Vector2(34, 26)
	_title.add_theme_constant_override("separation", -4)
	_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_title)
	_title.add_child(UiStyle.slanted("HOME", 50, UiStyle.CREAM, 3))
	_title_sub = UiStyle.shadow(UiStyle.caption("", 15, UiStyle.TEXT))
	_title.add_child(_title_sub)
	_hint = HBoxContainer.new()
	_hint.alignment = BoxContainer.ALIGNMENT_CENTER
	_hint.add_theme_constant_override("separation", 22)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_bottom = -26
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hint)


func _prompt_label() -> String:
	if walker.seated():
		return str(walker.seat["label_use"]) if walker.seat.has("use") else "Get up"
	if target.is_empty():
		return ""
	match str(target["label"]):
		"TV":
			return "Turn the TV %s" % ("off" if _tv_on else "on")
	return str(target["label"])


func _update_ui(dt: float) -> void:
	if not _ui.visible:
		return
	var pad := Pad.using_pad
	var label := _prompt_label() if not riding else ("Get off" if _slow_t > 0.35 else "")
	var other := str(target.get("label2", "")) if not riding and not walker.sitting() else ""
	if other.contains("%s"):
		other = other % map_name
	_prompt.visible = label != ""
	_prompt_text.text = label.to_upper()
	_prompt_chip.text = "Tap" if walker.touch else (Pad.glyphs("X") if pad else "E")
	_prompt2.visible = other != ""
	_prompt2_text.text = other.to_upper()
	_prompt2_chip.text = "Tap" if walker.touch else (Pad.glyphs("Y") if pad else "F")
	_hint_t -= dt
	var web_click := OS.has_feature("web") and not riding and not pad and not walker.touch and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED
	_title.visible = _hint_t > 0.0 and not riding
	_title.modulate.a = clampf(_hint_t, 0.0, 1.0)
	_hint.visible = (_hint_t > 0.0 and not riding) or web_click
	_hint.modulate.a = 1.0 if web_click else clampf(_hint_t, 0.0, 1.0)
	var mode := 0 if web_click else (1 if walker.touch else (2 if pad else 3))
	if mode != _hint_mode:                  # (key names are looked up once, not every frame)
		_hint_mode = mode
		for c in _hint.get_children():
			_hint.remove_child(c)
			c.queue_free()
		var keys := []
		match mode:
			0: keys = [["Click", "Look around"]]
			2: keys = [["LS", "Walk"], ["L3", "Run"], [Pad.glyphs("A"), "Jump"], ["D-pad up", "First / third person"], [Pad.glyphs("Start"), "Menu"]]
			3: keys = [["WASD", "Walk"], ["Shift", "Run"], ["Space", "Jump"], [Keybinds.short("camera_cycle", false), "First / third person"], ["Esc", "Menu"]]
		for e: Array in keys:
			_hint.add_child(UiStyle.prompt(e[0], e[1], 14))


# ---------------------------------------------------------------- upstairs light, the mirror

## Lamps light through floors, so each floor's lamps only light that floor's layer. You carry
## yours with you: the skin is on the downstairs layer, or the upstairs one once you're up there.
func _skin_floor(force := false) -> void:
	var up := active and to_local(walker.global_position).y > 1.5
	if up == _up and not force:
		return
	_up = up
	for mi: VisualInstance3D in walker.skin.find_children("*", "VisualInstance3D", true, false):
		if mi.layers & (1 | HouseBuild.UP):
			mi.set_layer_mask_value(1, not up)
			mi.set_layer_mask_value(11, up)


## The closet's long mirror: a second camera, the eye's mirror image behind the glass, whose near
## plane is the glass itself (so the wall it stands behind is never in the picture). It only draws
## while the camera is in the closet. In first person your own body has no head (set_pov), so the
## mirror sees a whole copy of it that only it can see.
func _build_mirror() -> void:
	if mirror.is_empty():
		return
	var sz: Vector2 = mirror["size"]
	_mirror_vp = SubViewport.new()
	_mirror_vp.size = Vector2i(roundi(sz.x * 320.0), roundi(sz.y * 320.0))
	_mirror_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_mirror_vp)
	_mirror_cam = Camera3D.new()
	_mirror_cam.projection = Camera3D.PROJECTION_FRUSTUM
	_mirror_cam.keep_aspect = Camera3D.KEEP_HEIGHT
	_mirror_cam.size = sz.y
	_mirror_cam.far = 40.0
	_mirror_vp.add_child(_mirror_cam)
	var q := QuadMesh.new()
	q.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = _mirror_vp.get_texture()
	m.albedo_color = Color(0.92, 0.94, 0.95)
	m.uv1_scale = Vector3(-1, 1, 1)            # (a mirror image: left and right swap)
	m.uv1_offset = Vector3(1, 0, 0)
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.layers = HouseBuild.UP
	mi.position = mirror["at"]
	add_child(mi)
	walker.cam.set_cull_mask_value(19, false)


func _mirror_frame() -> void:
	if _mirror_vp == null:
		return
	var eye := get_viewport().get_camera_3d()
	var on := active and eye != null and (mirror["room"] as AABB).has_point(to_local(eye.global_position))
	var n: Vector3 = global_basis * (mirror["n"] as Vector3)
	var at := to_global(mirror["at"])
	var dist := (eye.global_position - at).dot(n) if on else 0.0
	on = on and dist > 0.05
	_mirror_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	_mirror_body_frame(on)
	if not on:
		return
	var r := eye.global_position - n * dist * 2.0
	var z := -n
	var x := Vector3.UP.cross(z).normalized()
	_mirror_cam.global_transform = Transform3D(Basis(x, z.cross(x), z), r)
	_mirror_cam.near = dist
	var o := at - r
	_mirror_cam.frustum_offset = Vector2(o.dot(x), o.dot(z.cross(x)))


func _mirror_body_frame(on: bool) -> void:
	var mi := walker.skin.mesh_instance
	var full: Mesh = null
	if on and mi and mi.mesh and mi.mesh.has_meta("full"):
		full = (mi.mesh.get_meta("full") as WeakRef).get_ref()
	if full == null:
		if _mirror_body:
			_mirror_body.visible = false
		return
	if _mirror_body == null or not is_instance_valid(_mirror_body) or _mirror_body.get_parent() != mi.get_parent():
		if _mirror_body and is_instance_valid(_mirror_body):
			_mirror_body.queue_free()
		_mirror_body = MeshInstance3D.new()
		_mirror_body.layers = MIRROR_LAYER
		mi.get_parent().add_child(_mirror_body)
	_mirror_body.transform = mi.transform
	_mirror_body.skin = mi.skin
	_mirror_body.skeleton = _mirror_body.get_path_to(mi.get_node(mi.skeleton))
	if _mirror_body.mesh != full:
		_mirror_body.mesh = full
	for i in full.get_surface_count():
		_mirror_body.set_surface_override_material(i, mi.get_surface_override_material(i))
	_mirror_body.visible = true


# ---------------------------------------------------------------- trees (the Forest map's own)

## The Forest's pines round the yard, a few in it: its realistic ones when the graphics draw those,
## else its low-poly ones (and back again if the graphics change). Ferns and bushes inside the fence.
func _plant_trees() -> void:
	var rich := 1 if ForestPlants.on() else 0
	if rich == _trees_rich:
		return
	_trees_rich = rich
	if _trees:
		_trees.queue_free()
	_trees = Node3D.new()
	_trees.name = "Trees"
	add_child(_trees)
	var rng := RandomNumberGenerator.new()
	rng.seed = 21
	var lawn := HouseBuild.LAWN
	var spots := []                       # [foot, height, seed, spruce]
	# groves of spruce out on the meadow (gaps between, so the mountains show), a few lone ones
	for g: Array in [[-30.0, -20.0, 9], [92.0, 12.0, 7], [-62.0, 34.0, 12], [60.0, -16.0, 10], [10.0, -48.0, 8], [-24.0, 76.0, 9], [58.0, 77.0, 8]]:
		for i in int(g[2]):
			var p := Vector3(float(g[0]) + rng.randf_range(-7.0, 7.0), lawn, float(g[1]) + rng.randf_range(-7.0, 7.0))
			p.y += HouseBuild.ground(p.x, p.z) - 0.3
			spots.append([p, rng.randf_range(10.0, 18.0), rng.randi() & 0xFFFFFF, true])
	for i in 10:
		var a := rng.randf() * TAU
		var p := Vector3(cos(a), 0, sin(a)) * rng.randf_range(22.0, 60.0) + Vector3(0, lawn, 4.0)
		if not HomeYard.clear_at(p.x, p.z, 1.5):
			continue                          # (the drive, the tracks)
		p.y += HouseBuild.ground(p.x, p.z) - 0.3
		spots.append([p, rng.randf_range(7.0, 13.0), rng.randi() & 0xFFFFFF, true])
	var inside: Array[Vector3] = [Vector3(-11.6, lawn, -8.4), Vector3(11.4, lawn, -8.6), Vector3(-11.8, lawn, 16.6)]
	for p in inside:
		spots.append([p, rng.randf_range(6.0, 9.0), rng.randi() & 0xFFFFFF, false])
	if rich == 1:
		var groups := {}
		for e: Array in spots:
			var v := int(e[2]) % ForestPlants.VARIANTS
			if not groups.has(v):
				groups[v] = [[] as Array[Transform3D], PackedColorArray()]
			groups[v][0].append(ForestPlants.tree_transform(e[0], e[1], e[2]))
			groups[v][1].append(ForestPlants.tree_tint(e[2]))
		for v: int in groups:
			var mm := MultiMeshInstance3D.new()
			mm.multimesh = ForestPlants.multimesh(ForestPlants.pine(v), groups[v][0], groups[v][1], PackedColorArray())
			_trees.add_child(mm)
	else:
		var trunks := TrailRocks.Geo.new()
		trunks.collide = false
		var foliage := TrailRocks.Geo.new()
		foliage.collide = false
		for e: Array in spots:
			var tr := RandomNumberGenerator.new()
			tr.seed = e[2]
			Trees.pine(trunks, foliage, tr, e[0], e[1], Trees.Kind.SPRUCE if e[3] else Trees.Kind.PINE)
		for g: TrailRocks.Geo in [trunks, foliage]:
			var mi := MeshInstance3D.new()
			mi.mesh = g.mesh(Trees.material())
			_trees.add_child(mi)
	if rich == 1:
		_grass(rng)
	else:
		# ferns and bushes along the fence, inside
		var shrubs := TrailRocks.Geo.new()
		shrubs.collide = false
		for i in 90:
			var side := i % 4
			var t := rng.randf()
			var inset := rng.randf_range(0.5, 1.6)
			var p := [Vector3(lerpf(-13.6, 7.6, t), lawn, -11.0 + inset), Vector3(-13.8 + inset, lawn, lerpf(-10.6, 4.0, t)),
				Vector3(lerpf(-13.6, 0.6, t), lawn, 19.0 - inset), Vector3(-13.8 + inset, lawn, lerpf(-10.6, 18.6, t))][side] as Vector3
			if absf(p.z - 3.0) < 1.8 and p.x < -11.0:
				continue                          # (the bench)
			if rng.randf() < 0.6:
				Undergrowth.fern(shrubs, rng, p, rng.randf_range(0.5, 0.95))
			else:
				TrailGround.bush(shrubs, rng, p, rng.randf_range(0.5, 0.9))
		var sm := StandardMaterial3D.new()
		sm.vertex_color_use_as_albedo = true
		sm.vertex_color_is_srgb = true
		sm.roughness = 0.95
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		var smi := MeshInstance3D.new()
		smi.mesh = shrubs.mesh(sm)
		_trees.add_child(smi)
	# the trunks are solid
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var trunk := CylinderShape3D.new()
	trunk.radius = 0.3
	trunk.height = 5.0
	for e: Array in spots:
		var foot: Vector3 = e[0]
		if Vector2(foot.x, foot.z - 4.0).length() > HomeYard.EDGE:
			continue
		var cs := CollisionShape3D.new()
		cs.shape = trunk
		cs.position = foot + Vector3(0, 2.4, 0)
		body.add_child(cs)
	_trees.add_child(body)


## Realistic / Real life: a light row of ferns, weeds and grass along the inside of the fence, from
## the Forest's photo cards (ForestPlants). In squares, each hidden past its own range.
func _grass(rng: RandomNumberGenerator) -> void:
	const SQ := 16.0
	var lawn := HouseBuild.LAWN
	var chunks := {}
	const STEP := 0.6
	for j in int(30.0 / STEP):
		for i in int(28.0 / STEP):
			var x := -14.0 + (i + rng.randf()) * STEP
			var z := -11.0 + (j + rng.randf()) * STEP
			var r1 := rng.randf()
			var r2 := rng.randf()
			if not (x < -12.4 or z < -9.4 or z > 17.4) or r1 > 0.17:
				continue                                  # (only the band along the fence, and thinly)
			if (x > 0.5 and z > 5.0) or x > 8.0:
				continue                                  # (the drive, and the way to the tracks)
			var pick := rng.randf()
			var cell := ForestPlants.FERN if pick < 0.35 else (ForestPlants.LEAFY if pick < 0.5 else ForestPlants.GREEN_GRASS)
			var size := lerpf(0.35, 0.75, rng.randf())
			var w := size * 1.25
			var key := Vector2i(floori(x / SQ), floori(z / SQ))
			if not chunks.has(key):
				chunks[key] = [[] as Array[Transform3D], PackedColorArray(), PackedColorArray()]
			chunks[key][0].append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(w, size * 0.9 * 1.25, w)), Vector3(x, lawn - 0.02, z)))
			chunks[key][1].append(Color(0.95, 1.0, 0.85) * lerpf(0.8, 1.1, r2))
			chunks[key][2].append(Color(cell.position.x, cell.position.y, cell.size.x, cell.size.y))
	for key: Vector2i in chunks:
		var e: Array = chunks[key]
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = ForestPlants.multimesh(ForestPlants.cards(), e[0], e[1], e[2])
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 70.0
		mi.visibility_range_end_margin = 10.0
		mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		_trees.add_child(mi)


# ---------------------------------------------------------------- the work stand

## Where the bike hangs (world): in the work stand, its wheels off the floor. Builds the stand to
## fit this bike (the clamp on its seat post), so call it again when the bike changes.
func stand_bike(b: Bike) -> Transform3D:
	bike = b
	in_stand = true
	if _kick:
		_kick.visible = false
	_bike_placed(Transform3D(Basis(Vector3.UP, PI), BIKE_AT))
	var xf := Transform3D(Basis(Vector3.UP, PI), to_global(BIKE_AT + Vector3.UP * (b.wheel_r + float(b.rig["down"]) + BIKE_LIFT)))
	if _stand:
		_stand.queue_free()
	var k := HouseKit.new()
	var c := to_local(xf * (b.rig["saddle"] as Vector3).lerp(b.rig["bb"] as Vector3, 0.32))
	var m := Vector3(c.x + 0.46, 0, c.z)                   # the mast, on the far side from you
	var steel := Color("#2a2d31")
	k.cyl("metal", m, m + Vector3(0, c.y + 0.02, 0), 0.024, 0.022, steel, 10)
	k.cyl("metal", m + Vector3(0, c.y, 0), Vector3(c.x + 0.07, c.y, c.z), 0.02, 0.02, steel, 8)
	k.box("metal", Vector3(c.x + 0.035, c.y, c.z), Vector3(0.07, 0.10, 0.075), Color("#b8342a"))
	k.cyl("metal", Vector3(c.x + 0.10, c.y, c.z), Vector3(c.x + 0.10, c.y, c.z + 0.12), 0.008, 0.008, steel, 6)
	for i in 3:
		var a := TAU * i / 3.0 + 0.5
		k.cyl("metal", m + Vector3(0, 0.40, 0), m + Vector3(cos(a) * 0.46, 0.015, sin(a) * 0.46), 0.014, 0.014, steel, 7)
		k.ball("plain", m + Vector3(cos(a) * 0.46, 0.012, sin(a) * 0.46), Vector3(0.03, 0.012, 0.03), Color("#111111"), 4, 8)
	k.box("metal", m + Vector3(0, 0.95, 0), Vector3(0.26, 0.02, 0.18), steel)       # the tool tray
	k.box("metal", m + Vector3(-0.05, 0.975, 0.03), Vector3(0.14, 0.02, 0.03), Color("#8d9094"))
	k.cyl("plain", m + Vector3(0.07, 0.96, -0.04), m + Vector3(0.07, 1.07, -0.04), 0.025, 0.025, Color("#c8482f"), 10)
	_stand = MeshInstance3D.new()
	_stand.mesh = k.mesh(mats)
	add_child(_stand)
	return xf


# ---------------------------------------------------------------- the Garage, here (stage)

## The Garage opened at the workbench ("shop": you work on the real bike in its stand) or at the
## closet mirror ("closet": you try clothes on). Garage asks where to look and says what changed.
## Puts you somewhere in the house at once (the computer's apps: the closet's mirror, the bike).
func place_walker(local: Vector3) -> void:
	if walker.sitting():
		walker.seat = {}
		walker.sit_k = 0.0
	walker.velocity = Vector3.ZERO
	walker.global_position = to_global(local + Vector3(0, 0.05, 0))


func stage_begin(mode: String) -> void:
	_stage = mode
	if walker.sitting():
		walker.seat = {}
		walker.sit_k = 0.0
	walker.shown = true
	walker.velocity = Vector3.ZERO
	_work_t = 0.0
	_work_focus = Vector3.INF
	var spot: Vector3 = mirror["stand"] if mode == "closet" else _shop_spot(BIKE_AT.z)
	if to_local(walker.global_position).distance_to(spot) > 6.0:
		place_walker(spot)                       # (from out in the yard: walls in between)
	if mode == "closet":
		walker.go_to(to_global(mirror["stand"]), 0.0)
	else:
		if not in_stand and bike:              # up into the stand to work on
			bike.global_transform = stand_bike(bike)
			bike.reset_physics_interpolation()
		walker.go_to(to_global(_shop_spot(BIKE_AT.z)), -PI * 0.5)


func stage_end() -> void:
	_stage = ""
	walker.shown = false
	walker.stop_work()


func stage_focus() -> Vector3:
	if _stage == "closet":
		return walker.skin.global_position + Vector3.UP * 0.98
	if _work_focus != Vector3.INF:
		return _work_focus
	return bike.global_transform * ((bike.rig["bb"] as Vector3).lerp(bike.rig["steer_pivot"] as Vector3, 0.45))


## Yaw 0 for the Garage's camera: in front of you (closet) / of the bike (shop).
func stage_heading() -> Vector3:
	if _stage == "closet":
		return global_basis * Vector3.FORWARD
	return -bike.global_basis.z


func stage_dist() -> float:
	return 1.75 if _work_focus != Vector3.INF else 3.0


## The Garage camera's yaw (from the bike's front) while you work: from the far side of the bike,
## so you're seen doing it rather than in the way; round to the front or back for those parts.
func stage_yaw() -> float:
	if _stage != "shop":
		return NAN
	if _work_focus == Vector3.INF:
		return 0.85
	var z := (bike.global_transform.affine_inverse() * _work_focus).z
	return PI * 0.5 + clampf(z * 1.1, -0.75, 0.75)


func stage_pitch() -> float:
	return 0.32 if _work_focus != Vector3.INF else 0.2


## How far a small ball gets from `at` along `by` before it touches a wall (m).
func room(at: Vector3, by: Vector3) -> float:
	return walker._clear(at, by)


func _shop_spot(z: float) -> Vector3:
	return Vector3(BIKE_AT.x - 0.70, 0, clampf(z, BIKE_AT.z - 0.95, BIKE_AT.z + 0.95))


## Garage values changed (keys of GarageLook): go and do it to the bike.
func stage_changed(keys: Array) -> void:
	if _stage != "shop" or bike == null:
		return
	if keys.has("bike_model"):
		bike.global_transform = stand_bike(bike)
		bike.reset_physics_interpolation()
	var job := _job(keys)
	if job.is_empty():
		return
	_work_t = 6.0
	var hand: Vector3 = job[1]
	if not walker.work.is_empty() and walker.work.get("kind", "") == job[0] and (walker.work["hand"] as Vector3).distance_to(hand) < 0.05:
		return                                # (still on it: a slider being dragged)
	_work_focus = hand
	var q := to_local(hand)
	var spot := _shop_spot(q.z)
	var d := Vector3(q.x - spot.x, 0, q.z - spot.z)
	walker.go_to(to_global(spot), atan2(-d.x, -d.z))
	walker.work = {"kind": job[0], "hand": hand, "hold": job[2]}


## [what you do, where your hand goes, where the other hand holds the bike] (world), or [].
func _job(keys: Array) -> Array:
	var r: Dictionary = bike.rig
	var xf := bike.global_transform
	var hf := bike.hub_front
	var hr := bike.hub_rear
	var steer: Vector3 = r["steer_pivot"]
	var bb: Vector3 = r["bb"]
	var saddle: Vector3 = r["saddle"]
	var grip: Vector3 = r["grip"]
	var hold := xf * steer.lerp(saddle, 0.5)
	var near_side := Vector3(0.06, 0, 0)          # (the bike's +X is your side of it)
	for k: String in keys:
		if k in ["fork", "fork_on"]:
			return ["paint", xf * (hf.lerp(steer, 0.45) + near_side), hold]
		if k.begins_with("fork_"):
			return ["pump", xf * (hf.lerp(steer, 0.80) + near_side), hold]
		if k.begins_with("shock_"):
			return ["wrench", xf * (bb.lerp(saddle, 0.45).lerp(steer, 0.18) + near_side), hold]
		if k.begins_with("brake_"):
			return ["lever", xf * Vector3(float(r.get("grip_half", 0.36)) - 0.08, grip.y, grip.z), xf * steer]
		if k == "hub":
			return ["spin", xf * (hr + Vector3(0.08, 0.12, 0)), xf * saddle]
		if k in ["frame", "frame_on", "accent", "accent_on", "decal", "decal_on", "finish"]:
			return ["paint", xf * ((bb + steer + saddle) / 3.0 + near_side), hold]
		if k.begins_with("p_"):                       # a part's colour (BikeParts)
			var at: Vector3 = bb + near_side
			if k in ["p_grips", "p_bar", "p_stem", "p_levers", "p_cables"]:
				at = Vector3(0.12, grip.y, grip.z)
			elif k in ["p_saddle", "p_seatpost"]:
				at = saddle + near_side
			elif k in ["p_tread", "p_sidewall", "p_rim", "p_spokes", "p_hub", "p_rotor", "p_caliper", "p_cassette"]:
				at = hr + Vector3(0.08, 0.2, 0)
			elif k in ["p_lowers", "p_crown", "p_stanchion"]:
				at = hf.lerp(steer, 0.45) + near_side
			return ["paint", xf * at, hold]
		if k == "bike_model":
			return ["hold", xf * Vector3(float(r.get("grip_half", 0.36)) - 0.05, grip.y, grip.z), xf * Vector3(-float(r.get("grip_half", 0.36)) + 0.05, grip.y, grip.z)]
	return []


func _stage_frame(dt: float) -> void:
	if _stage != "shop":
		return
	_work_t -= dt
	if _work_t <= 0.0 and not walker.work.is_empty():
		walker.work = {}
		_work_focus = Vector3.INF
