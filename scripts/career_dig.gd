class_name CareerDig
extends Node3D
## Beat 4 (career/chapter1_slash_pile.md): rebuilding the step-down's lip with Evan's shovel.
## "Cut out the soft layer, then build the lip back up in thin layers, packing each one. Dirt that's
## too wet won't hold a shape, and dirt that's too dry won't bind." The dirt pile dries in the sun as
## you work; water comes up from the seep in a bucket. A layer packed too dry hides an air pocket
## that gives under the test roll. Done when it takes three slow rolls: raises dig_done.

const CUTS := 3
const LAYERS := 3
const TEST_IT := "It's packed. Get your bike and roll up it slowly, 3 times."
const HITS := 2                    # packs per layer
const WET := 0.62                  # wetter than this smears
const DRY := 0.36                  # drier than this won't ball
const SUN := 0.0095                # how fast the pile dries, per s
const START := 0.80
const DEEP := 0.34                 # m the soft layer's hole is
const ROLL_SPEED := 4.6            # m/s: a slow roll

var world: CareerWorld
var active := false
var damp := START
var cuts := 0
var layers: Array[float] = []      # the damp each layer was packed at
var hits := 0
var thrown := START              # how damp the dirt on the shovel was
var loose := false                 # a layer's been thrown on and isn't packed yet
var soft := false                  # a test roll found an air pocket
var rolls := 0
var bucket := ""                   # "" standing by the pile, "empty" / "full" in your hand

var _lip := 0.0
var _lat := 0.0
var _pile: MeshInstance3D
var _pile_mat: StandardMaterial3D
var _bucket: Node3D
var _water: MeshInstance3D
var _shovel: Node3D
var _from: Transform3D             # taking it off the counter: where it was, how long ago
var _from_t := 9.0
var _low := 0.98                   # how far up the shaft the left hand is
var _spot := Vector3.ZERO          # the middle of the work, the pile, the seep (world)
var _pile_at := Vector3.ZERO
var _seep := Vector3.ZERO
var _anim := ""
var _at := 0.0
var _len := 1.0
var _hit_done := false
var _then := Callable()
var _was_on := false
var _left_full := false            # the bucket was put down with water in it
var _told := ""                    # what the dirt last told you: "wet" / "dry" / ""
var _going := -1.0                 # walking over to the pile to throw a layer: s so far
var _off_far := true
var _chunk: AudioStreamPlayer3D
var _thump: AudioStreamPlayer3D
var _splash: AudioStreamPlayer3D
var _ball: MeshInstance3D
var _crumbs: Array[MeshInstance3D] = []


func _init(w: CareerWorld) -> void:
	world = w
	name = "CareerDig"


func _ready() -> void:
	_lip = float(CareerPit.jump("pit_stepdown")["lip"])
	process_priority = -1                      # what you hold is placed before your hands are
	_shovel = Node3D.new()
	_shovel.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_shovel)
	CareerShop.shovel(_shovel)
	_shovel.visible = false
	_seep = _on_ground(CareerLand.SEEP[0], CareerLand.SEEP[1])
	var p := CareerPit.at(_lip - 2.2, -4.1)
	_pile_at = _on_ground(p.x, p.y)
	_make_pile()
	_make_bucket()
	_chunk = world._player(_dirt_sound(0.32, 900.0, 0.9), -5.0)
	_thump = world._player(_dirt_sound(0.18, 240.0, 1.4), 0.0)
	_splash = world._player(_dirt_sound(0.55, 2600.0, 0.5), -8.0)
	var sm := SphereMesh.new()
	sm.radius = 0.045
	sm.height = 0.09
	_ball = _dirt_ball(sm, 1.0)
	for k in 7:
		_crumbs.append(_dirt_ball(sm, 0.35 + 0.05 * k))
	var f := world.foot
	f.add_thing({"at": Vector3.ZERO, "use": "dig_lip", "label": "", "near": 2.6, "when": _lip_when})
	f.add_thing({"at": _pile_at + Vector3.UP * 0.4, "use": "dig_pile", "label": "", "near": 1.9, "when": _pile_when})
	f.add_thing({"at": _bucket.position + Vector3.UP * 0.3, "use": "dig_bucket", "label": "Take the bucket", "near": 1.5,
		"when": func() -> bool: return active and bucket == "" and _anim == ""})
	f.add_thing({"at": _seep + Vector3.UP * 0.2, "use": "dig_seep", "label": "Fill the bucket", "near": 3.4,
		"when": func() -> bool: return active and bucket == "empty"})
	f.used.connect(_on_used)


func _on_ground(x: float, z: float) -> Vector3:
	return Vector3(x, world.terrain.get_height(x, z), z)


func _thing(use: String) -> Dictionary:
	for t: Dictionary in world.foot.things:
		if t["use"] == use:
			return t
	return {}


# ------------------------------------------------------------------ the state of the job

func _begin() -> void:
	active = true
	damp = START
	cuts = 0
	layers = []
	hits = 0
	loose = false
	soft = false
	rolls = 0
	bucket = ""
	_left_full = false
	_told = ""
	_going = -1.0
	cuts = int(Career.flag("dig_cuts", 0))                    # (as far as you'd got, after a quit)
	for d: float in Career.flag("dig_layers", []):
		layers.append(d)
	_lat = clampf(float(world.state.get("rut_at", 0.0)), -1.6, 1.6)
	var a := CareerPit.at(_lip - 1.1, _lat)
	_spot = _on_ground(a.x, a.y)
	_thing("dig_lip")["at"] = _spot + Vector3.UP * 0.2
	_pile.visible = true
	_bucket.visible = true
	if cuts > 0:
		_shape()


func _end() -> void:
	active = false
	_pile.visible = false
	_bucket.visible = false


func _depth() -> float:
	if cuts < CUTS:
		return lerpf(CareerWorld.SLUMP, DEEP, float(cuts) / CUTS)
	var up := float(layers.size()) + (0.0 if not loose else 1.25)       # (loose dirt stands proud until it's packed)
	return DEEP * (1.0 - up / LAYERS) + (0.10 if soft else 0.0)


## The lip's ground as the job stands.
func _shape() -> void:
	var t := world.terrain
	var deep := _depth()
	for idx: int in world._lip_cells:
		var x := float(idx % Terrain.N) - Terrain.HALF - CareerPit.X
		var s := CareerPit.Z0 - (float(idx / Terrain.N) - Terrain.HALF)
		var k := (1.0 - smoothstep(0.5, CareerWorld.SLUMP_R, absf(x - _lat))) * smoothstep(_lip - 2.8, _lip - 1.0, s)
		if s <= _lip + 0.1:
			t.set_cell(idx, float(world._lip_cells[idx]) - deep * k, t.dirt[idx])
	world._refresh_ground()
	if world._wet:
		world._wet.visible = cuts < CUTS
	_spot = _on_ground(_spot.x, _spot.z)
	_thing("dig_lip")["at"] = _spot + Vector3.UP * 0.2


## Saved as you go.
func _keep() -> void:
	Career.set_flag("dig_cuts", cuts)
	Career.set_flag("dig_layers", layers.duplicate())
	if Career.instance:
		Career.instance.save()


func _wants_layer() -> bool:
	return active and cuts >= CUTS and not loose and not soft and layers.size() < LAYERS


## The next thing to go to (world), for the marker.
func next_at() -> Vector3:
	if not active:
		return _spot + Vector3.UP * 1.5
	if bucket == "empty":
		return _seep + Vector3.UP * 1.2
	if bucket == "full":
		return _pile_at + Vector3.UP * 1.4
	if _wants_layer():
		return _bucket.position + Vector3.UP * 1.1 if _told == "dry" else _pile_at + Vector3.UP * 1.4
	if layers.size() >= LAYERS and not soft and not loose and world.foot.active and not world.foot.pushing:
		return world.bike.global_position + Vector3.UP * 1.2           # (the test rolls want the bike)
	return _spot + Vector3.UP * 1.5


## On the bike by the work, with work to do.
func needs_you() -> bool:
	return active and (layers.size() < LAYERS or soft or loose) and world.where().distance_to(_spot) < 14.0


func _lip_when() -> bool:
	if not active or _anim != "" or _going >= 0.0:
		return false
	var l := ""
	if cuts < CUTS:
		l = "Cut out the soft dirt"
	elif soft:
		l = "Cut out the soft spot"
	elif loose:
		l = "Pack it down"
	elif layers.size() < LAYERS:
		l = "Shovel dirt on"
	else:
		l = "Packed. Now test it with the bike"
	_thing("dig_lip")["label"] = l
	return l != ""


func _pile_when() -> bool:
	if not active or _anim != "" or _going >= 0.0:
		return false
	var l := ""
	if bucket == "full":
		l = "Pour the water on"
	elif bucket == "empty":
		l = "Put the bucket down"
	elif _wants_layer():
		l = "Shovel it on"
	else:
		l = "Squeeze a handful"
	_thing("dig_pile")["label"] = l
	return l != ""


## At the pile with a layer to throw: E throws it, F squeezes a handful first.
func can_throw() -> bool:
	return _wants_layer() and _anim == "" and _going < 0.0 and bucket == "" and str(world.foot.target.get("use", "")) == "dig_pile"


## From the lip: over to the pile, and then the shovel.
func _go_and_throw() -> void:
	var w := world.foot.walker
	var to := w.global_position - _pile_at
	to.y = 0.0
	if to.length() < 1.75:
		throw_layer()
		return
	var at := _pile_at + to.normalized() * 1.45
	w.go_to(at, atan2(-(_pile_at.x - at.x), -(_pile_at.z - at.z)))
	world.foot.locked = true
	_going = 0.0


func _walk_over(dt: float) -> void:
	if _going < 0.0:
		return
	_going += dt
	var w := world.foot.walker
	if w.goal == Vector3.INF and _going > 0.1 or _going > 4.0:
		w.goal = Vector3.INF
		if _going < 4.0 and absf(angle_difference(w._face, w.goal_yaw)) > 0.25:
			return                                 # (still turning to it)
		w.stop_work()
		_going = -1.0
		world.foot.locked = false
		throw_layer()


## The bucket out of your hand, by the pile.
func _drop_bucket() -> void:
	_left_full = bucket == "full"
	bucket = ""
	_stand_bucket()


func throw_layer() -> void:
	thrown = damp
	_play("dig", 1.25, func() -> void:
		loose = true
		hits = 0
		_shape()
		if thrown > WET:                       # "Dirt that's too wet won't hold a shape"
			world.foot.locked = true
			await get_tree().create_timer(0.7).timeout
			world.foot.locked = false
			loose = false
			_chunk.global_position = _spot
			_chunk.play()
			_shape()
			_told = "wet"
			world.foot.note("Too wet. It won't hold a shape."))


func _on_used(what: String) -> void:
	match what:
		"dig_lip":
			if bucket != "":                       # (both hands for the shovel)
				_drop_bucket()
			if cuts < CUTS:
				_play("dig", 1.2, func() -> void:
					cuts += 1
					_shape()
					_keep())
			elif _wants_layer():
				_go_and_throw()
			elif layers.size() >= LAYERS and not soft and not loose:
				world.foot.note(TEST_IT, 6.0)
			elif soft:
				_play("dig", 1.2, func() -> void:
					soft = false
					for k in layers.size():            # (down to the dry layer: all of it comes out)
						if layers[k] < DRY:
							layers.resize(k)
							break
					rolls = 0
					_shape()
					_keep())
			elif loose:
				_play("pack", 0.75, func() -> void:
					hits += 1
					if hits >= HITS:
						loose = false
						layers.append(thrown)
						_shape()
						_keep()
						if layers.size() >= LAYERS:
							world.foot.note(TEST_IT, 6.0))
		"dig_pile":
			if bucket == "full":
				bucket = ""
				_told = ""
				damp = minf(maxf(damp, DRY - 0.10) + 0.27, 0.95)        # (one bucket brings dry dirt back)
				_splash.global_position = _pile_at
				_splash.play()
				_stand_bucket()
			elif bucket == "empty":
				_drop_bucket()
			elif can_throw():
				throw_layer()
			else:
				_squeeze()
		"dig_bucket":
			bucket = "full" if _left_full else "empty"
			_left_full = false
		"dig_seep":
			bucket = "full"
			_splash.global_position = _seep
			_splash.play()


## "Squeeze a handful to check": what it does in your hand is the answer.
func _squeeze() -> void:
	var d := damp
	_play("squeeze", 1.9, func() -> void:
		_told = "wet" if d > WET else ("dry" if d < DRY else "")
		world.foot.note("It smears through your fingers." if d > WET else ("It won't ball." if d < DRY else "It holds, then crumbles.")))


func _play(what: String, secs: float, hit: Callable) -> void:
	_anim = what
	_at = 0.0
	_len = secs
	_hit_done = false
	_then = hit
	world.foot.locked = true


## What's left to do, for the objective line.
func objective() -> String:
	if cuts < CUTS:
		return "Cut out the soft layer"
	if soft:
		return "Soft spot. Cut it out"
	if layers.size() < LAYERS:
		if bucket == "empty":
			return "Fill the bucket at the seep"
		if bucket == "full":
			return "Pour the water on the dirt pile"
		if not loose and _told == "wet":
			return "The dirt's too wet. Give it a minute of sun"
		if not loose and _told == "dry":
			return "The dirt's too dry. Get water from the seep"
		return "Pack the lip in thin layers: %d of %d" % [layers.size(), LAYERS]
	return "Test roll it on the bike, slow: %d of 3" % rolls


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	var want := bool(Career.flag("dig_open", false))
	if want and not active:
		_begin()
	elif not want and active:
		_end()
	var f := world.foot
	var carry := bool(Career.flag("has_shovel", false)) and f.active and not f.pushing and bucket == ""
	if active:
		if world.where().distance_to(_spot) < 45.0:        # (it starts drying when you turn the first of it)
			damp = maxf(damp - SUN * (1.0 if damp > WET else 0.35) * dt, 0.08)
		if _told == "wet" and damp < WET - 0.02 or _told == "dry" and damp > DRY + 0.02:
			_told = ""
	_walk_over(dt)
	if active:
		_pile_mat.albedo_color = Color("#7d6448").lerp(Color("#2c1f15"), smoothstep(0.15, 0.85, damp))
		_pile_mat.roughness = lerpf(0.98, 0.55, smoothstep(0.4, 0.9, damp))
		if world._talk and world.where().distance_to(_spot) < 60.0:
			world._talk.call("objective", objective())
		var gate := layers.size() >= LAYERS and not soft and not loose
		if gate and world.state["rope"]:
			Career.set_flag("rope", false)             # (down for the test rolls)
	_hands(dt, carry)
	_bucket_frame()


func _physics_process(_dt: float) -> void:
	if not active or layers.size() < LAYERS or soft or loose or world.busy():
		return
	var b := world.bike
	var p := b.global_position
	var s := CareerPit.s_of(p)
	var lat := p.x - CareerPit.X - _lat
	var on: bool = absf(lat) < 1.7 and s > _lip - 2.6 and s < _lip + 0.1 and p.y - world.terrain.get_height(p.x, p.z) < 1.1 \
		and not b.is_crashed
	if on and not _was_on and _off_far:
		var v := b.speed if not world.foot.pushing else world.foot.walker.velocity.length()
		if v > ROLL_SPEED:
			world.foot.note("Slower.")
		elif v > 0.15:
			_off_far = false
			var pocket := -1
			for k in layers.size():
				if layers[k] < DRY and pocket < 0:
					pocket = k
			if pocket >= 0:                              # "air pockets that show up as a soft spot"
				soft = true
				rolls = 0
				world._thud.global_position = _spot
				world._thud.play()
				_shape()
				world.foot.note("It gives. There's a soft spot.")
			else:
				rolls += 1
				_thump.global_position = _spot
				_thump.volume_db = -14.0
				_thump.play()
				if rolls == 2 and Career.instance and Career.instance.chapter == 1:      # "as the third roll holds, Evan comes down the trail"
					Career.set_flag("evan_at", "pit")
				if rolls >= 3:
					world._raise("dig_done", {})
				else:
					world.foot.note("It held. %d of 3. Back up and roll it again." % rolls, 4.0)
	_was_on = on
	if s < _lip - 4.2 or s > _lip + 2.0 or absf(lat) > 3.0:
		_off_far = true


# ------------------------------------------------------------------ hands, shovel, bucket

## The shovel by where its blade and its grip are, in the walker's space (x right, -z ahead).
func _set_shovel(blade: Vector3, grip: Vector3, flat := 0.0) -> void:
	var w := world.foot.walker
	var h := Transform3D(Basis(Vector3.UP, w._face), w.get_global_transform_interpolated().origin)
	var y := (grip - blade).normalized()
	var x := Vector3.RIGHT
	var z := x.cross(y).normalized()
	x = y.cross(z).normalized()
	var b := Basis(x, y, z) * Basis(Vector3.UP, flat)
	_shovel.global_transform = h * Transform3D(b, grip - y * 1.31)
	var t := _shovel.global_transform
	# the left hand under the shaft, the right one through the handle
	# (as far down the shaft as the arm goes, bent over like this)
	var sl := h * Vector3(-0.19, 1.24, -0.20)
	var sr := h * Vector3(0.19, 1.24, -0.20)
	var s := 0.92
	while s < 1.14 and (t * Vector3(0, s, 0.012)).distance_to(sl) > 0.64:
		s += 0.01
	_low = lerpf(_low, s, 0.25)
	var at := t * Vector3(0, _low, 0.012)
	var top := t * Vector3(0, 1.31, 0.012)
	var g := CareerHands.on_bar(0, "grip", at, t.basis.y, at - sl + h.basis * Vector3(0.25, 0, 0), h.basis * Vector3(0.3, 0.6, -0.2))
	var d := CareerHands.on_bar(1, "grip", top, t.basis.x, top - sr + h.basis * Vector3(0, 0.1, -0.45), h.basis * Vector3(0, -1, 0.2))
	w.holding = [[g, "grip", "shaft", 0.25], [d, "grip", "handle", 0.25]]


## Off Evan's counter and into your hand.
func take_shovel(from: Transform3D) -> void:
	_from = from
	_from_t = 0.0


func _hands(dt: float, carry: bool) -> void:
	var w := world.foot.walker
	if world.foot.hands_taken:              # at the repair stand: both hands on that
		_shovel.visible = false
		return
	_shovel.visible = carry and _anim != "squeeze"
	w.stoop = 1.0 if _anim in ["dig", "pack"] else 0.0
	if bool(Career.flag("has_shovel", false)) and not world.foot.active and world.bike.rider.visible:
		# riding: slung across your back, the handle over your right shoulder
		var sk: RiderSkin = world.bike.rider.skin
		_shovel.visible = true
		var ch := sk.skeleton.get_bone_global_pose(RiderSkin.B.CHEST)
		var neck := ch * Vector3(0, RiderSkin.NECK_Y - RiderSkin.CHEST_Y, 0)
		var y := (neck - sk.skeleton.get_bone_global_pose(RiderSkin.B.PELVIS).origin).normalized()
		var z := ch.basis.x.cross(y).normalized()
		var b := Basis(y.cross(z), y, z) * Basis(Vector3.BACK, -0.50)
		_shovel.global_transform = sk.skeleton.global_transform * Transform3D(b, neck - y * 0.34 + z * 0.175 - b * Vector3(0, 0.58, 0))
	if _anim == "":
		w.holding[1] = null
		if carry:                                # at his side, the blade by his boot
			var h := Transform3D(Basis(Vector3.UP, w._face), w.get_global_transform_interpolated().origin)
			# carried by the middle at his side, blade ahead and down
			var y := Vector3(0.05, 0.33, 0.94).normalized()
			var x := (Vector3.RIGHT - y * y.x).normalized()
			var b := Basis(x, y, x.cross(y))
			var to := h * Transform3D(b, Vector3(0.29, 0.775, -0.04) - b * Vector3(0, 0.66, 0.012))
			_from_t += dt
			_shovel.global_transform = _from.interpolate_with(to, smoothstep(0.35, 0.95, _from_t)) if _from_t < 0.95 else to
			var g := CareerHands.on_bar(1, "grip", Vector3(0, 0.66, 0.012), Vector3.UP, Vector3(0, 0, 1), Vector3.LEFT)
			w.holding[1] = [_shovel.global_transform * g, "grip", "carry", 0.35]
			if _from_t < 0.60:                    # reaching over for it, palm down
				var on := _shovel.global_transform * Vector3(0, 0.66, 0.012)
				w.holding[1] = [CareerHands.on_bar(1, "grip", on, _shovel.global_basis.y, on - h * Vector3(0.19, 1.40, 0), Vector3.DOWN), "grip", "take", 0.32]
		elif bucket != "" and world.foot.active:
			var h := Transform3D(Basis(Vector3.UP, w._face), w.get_global_transform_interpolated().origin)
			w.holding[1] = [CareerHands.on_bar(1, "grip", h * Vector3(0.31, 0.755, -0.04), h.basis.z, Vector3.DOWN, -h.basis.x), "grip", "bucket", 0.35]
		return
	_at += dt
	var u := clampf(_at / _len, 0.0, 1.0)
	match _anim:
		"dig":
			var k := [[0.0, Vector3(0.12, 0.22, -0.76), Vector3(0.10, 1.16, -0.26)], [0.28, Vector3(0.05, -0.04, -1.04), Vector3(0.05, 1.04, -0.50)],
				[0.45, Vector3(0.05, 0.02, -1.14), Vector3(0.05, 0.86, -0.30)], [0.70, Vector3(0.10, 0.52, -1.10), Vector3(0.14, 0.98, -0.16)],
				[0.86, Vector3(0.95, 0.50, -0.78), Vector3(0.05, 1.00, -0.22)], [1.0, Vector3(0.12, 0.25, -0.76), Vector3(0.10, 1.14, -0.26)]]
			var p := _keys(k, u)
			_set_shovel(p[0], p[1])
			_hit(u, 0.36, _chunk)
		"pack":
			var k := [[0.0, Vector3(0.05, 0.12, -1.06), Vector3(0.08, 1.16, -0.38)], [0.40, Vector3(0.05, 0.42, -1.10), Vector3(0.08, 1.25, -0.36)],
				[0.58, Vector3(0.05, 0.0, -1.14), Vector3(0.08, 1.04, -0.42)], [0.72, Vector3(0.05, 0.0, -1.14), Vector3(0.08, 1.04, -0.42)],
				[1.0, Vector3(0.05, 0.12, -1.06), Vector3(0.08, 1.16, -0.38)]]
			var p := _keys(k, u)
			_set_shovel(p[0], p[1])
			_hit(u, 0.57, _thump)
		"squeeze":
			var h := Transform3D(Basis(Vector3.UP, w._face), w.get_global_transform_interpolated().origin)
			var up := smoothstep(0.0, 0.35, u) - smoothstep(0.90, 1.0, u)
			var at := h * Vector3(0.06, lerpf(0.55, 1.30, up), -0.38)
			# a handful up in front of you, and the fist closes on it
			w.holding = [null, [CareerHands.hold(1, "big", at, h.basis * Vector3(-0.45, 0.05, -0.9), h.basis * Vector3(-0.25, 1, 0.1)), "grip" if u > 0.45 and u < 0.62 else "big", "squeeze", 0.35]]
			_ball_frame(u, at)
			if u > 0.55 and not _hit_done:
				_hit_done = true
				_then.call()
	if u >= 1.0:
		if not _hit_done:
			_then.call()
		_ball.visible = false
		for c in _crumbs:
			c.visible = false
		_anim = ""
		w.holding = [null, null]
		world.foot.locked = false


func _hit(u: float, at: float, snd: AudioStreamPlayer3D) -> void:
	if u < at or _hit_done:
		return
	_hit_done = true
	snd.volume_db = -5.0 if snd == _chunk else 0.0
	snd.global_position = _shovel.global_position
	snd.pitch_scale = randf_range(0.9, 1.1)
	snd.play()
	_then.call()


static func _keys(k: Array, u: float) -> Array:
	for i in range(1, k.size()):
		if u <= float(k[i][0]):
			var t := smoothstep(0.0, 1.0, (u - float(k[i - 1][0])) / (float(k[i][0]) - float(k[i - 1][0])))
			return [(k[i - 1][1] as Vector3).lerp(k[i][1], t), (k[i - 1][2] as Vector3).lerp(k[i][2], t)]
	return [k[-1][1], k[-1][2]]


## The handful: too wet it squashes out flat, right it balls and then breaks, too dry it runs away.
func _ball_frame(u: float, at: Vector3) -> void:
	var m := _pile_mat.albedo_color
	(_ball.material_override as StandardMaterial3D).albedo_color = m
	_ball.visible = u > 0.12
	_ball.global_position = at
	var k := smoothstep(0.45, 0.62, u)
	var loose_k := smoothstep(0.62, 1.0, u)
	if damp > WET:
		_ball.scale = Vector3.ONE.lerp(Vector3(1.9, 0.32, 1.5), k)
	elif damp < DRY:
		_ball.scale = Vector3.ONE * (1.0 - smoothstep(0.30, 0.52, u))
		loose_k = smoothstep(0.30, 0.75, u)
	else:
		_ball.scale = Vector3.ONE * lerpf(1.0, 0.86, k) * (1.0 - smoothstep(0.66, 0.74, u))
		loose_k = smoothstep(0.68, 1.0, u)
	for i in _crumbs.size():
		var c := _crumbs[i]
		c.visible = loose_k > 0.0 and damp <= WET
		var a := TAU * i / _crumbs.size()
		c.global_position = at + Vector3(cos(a), 0, sin(a)) * (0.03 + 0.10 * loose_k) + Vector3.DOWN * loose_k * loose_k * (0.8 + 0.08 * i)
		(c.material_override as StandardMaterial3D).albedo_color = m


func _dirt_ball(mesh: Mesh, k: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.scale = Vector3.ONE * k
	var m := StandardMaterial3D.new()
	m.roughness = 0.95
	mi.material_override = m
	mi.visible = false
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mi)
	return mi


func _make_pile() -> void:
	# a heap of good dirt somebody left by the lip, rough at the edge
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := FastNoiseLite.new()
	n.seed = 5
	n.frequency = 1.3
	var rows := 9
	var cols := 22
	for r in rows + 1:
		for c in cols + 1:
			var a := TAU * c / cols
			var k := float(r) / rows
			var rad := 1.15 * k * (1.0 + 0.16 * n.get_noise_2d(cos(a) * 1.4, sin(a) * 1.4))
			var x := cos(a) * rad
			var z := sin(a) * rad
			var h := 0.62 * pow(cos(k * PI * 0.5), 1.15) + 0.07 * n.get_noise_2d(x * 2.6 + 9.0, z * 2.6) * (1.0 - k * k)
			var g := world.terrain.get_height(_pile_at.x + x, _pile_at.z + z) - _pile_at.y
			st.set_smooth_group(0)
			st.add_vertex(Vector3(x, g + h - 0.04 * k, z))
	for r in rows:
		for c in cols:
			var q := r * (cols + 1) + c
			for v: int in [q, q + 1, q + cols + 1, q + 1, q + cols + 2, q + cols + 1]:
				st.add_index(v)
	st.generate_normals()
	_pile = MeshInstance3D.new()
	_pile.mesh = st.commit()
	_pile_mat = StandardMaterial3D.new()
	_pile_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_pile_mat.normal_enabled = true
	_pile_mat.normal_texture = CareerLandProps._noise_normal(0.05, 6.0)
	_pile_mat.uv1_triplanar = true
	_pile_mat.uv1_scale = Vector3.ONE * 0.8
	_pile.material_override = _pile_mat
	_pile.position = _pile_at
	_pile.visible = false
	add_child(_pile)


func _make_bucket() -> void:
	_bucket = Node3D.new()
	_bucket.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_bucket)
	var k := CareerKit.new()
	k.rod("in_paint", Color("#c9c4b4"), Vector3.ZERO, Vector3(0, 0.33, 0), 0.115, 16, 0.145)
	k.ring("in_paint", Color("#b3ae9e"), Vector3(0, 0.32, 0), Vector3.UP, 0.147, 0.007, 18, 5)
	k.rod("in_paint", Color("#8b9092"), Vector3(-0.146, 0.31, 0), Vector3(-0.07, 0.50, 0), 0.004, 4)
	k.rod("in_paint", Color("#8b9092"), Vector3(0.146, 0.31, 0), Vector3(0.07, 0.50, 0), 0.004, 4)
	k.rod("in_paint", Color("#2a2c2d"), Vector3(-0.07, 0.50, 0), Vector3(0.07, 0.50, 0), 0.011, 6)
	k.rod("in_paint", Color("#26282a"), Vector3(0, 0.331, 0), Vector3(0, 0.332, 0), 0.132, 16)
	k.finish(_bucket, "Bucket", Transform3D.IDENTITY, 80.0)
	_water = MeshInstance3D.new()
	var d := CylinderMesh.new()
	d.top_radius = 0.134
	d.bottom_radius = 0.134
	d.height = 0.002
	_water.mesh = d
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#4c4538")
	m.roughness = 0.05
	_water.material_override = m
	_water.position = Vector3(0, 0.334, 0)
	_bucket.add_child(_water)
	_bucket.visible = false
	_stand_bucket()


func _stand_bucket() -> void:
	var p := CareerPit.at(_lip - 4.0, -5.0)
	_bucket.global_transform = Transform3D(Basis(Vector3.UP, 0.7), _on_ground(p.x, p.y))


func _bucket_frame() -> void:
	_water.visible = bucket == "full" or (bucket == "" and _left_full)
	if bucket == "":
		return
	if not world.foot.active:                   # back on the bike: it stays by the pile
		_drop_bucket()
		return
	var w := world.foot.walker
	var h := Transform3D(Basis(Vector3.UP, w._face), w.get_global_transform_interpolated().origin)
	_bucket.global_transform = h * Transform3D(Basis(Vector3.UP, PI / 2), Vector3(0.31, 0.255, -0.04))


## Dirt off a shovel: a filtered burst.
static func _dirt_sound(sec: float, hz: float, body: float) -> AudioStreamWAV:
	var f := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hz)
	var lp := 0.0
	var lp2 := 0.0
	var a := clampf(hz * TAU / 32000.0, 0.01, 0.9)
	for i in int(sec * 32000.0):
		var t := i / 32000.0
		lp += (rng.randf_range(-1.0, 1.0) - lp) * a
		lp2 += (lp - lp2) * a
		var env := exp(-t * 5.0 / sec) * minf(1.0, t / 0.004)
		f.append((lp2 * 2.2 + sin(TAU * 72.0 * t) * 0.35 * body * exp(-t * 26.0)) * env)
	return CareerWorld._wav(f)
