class_name CareerPeople
extends Node3D
## Evan and Lucas in the world (career/characters.md): where each of them is in every beat, what
## he's doing, and who's saying the line that's up. They're only ever moved out of your sight,
## or they walk.
##
## Evan follows the story's evan_at ("stand" at the truing stand with his back to the door,
## "counter", "bench", "pit" down at the lip, "" gone). Lucas is wherever the beat puts him:
## at the bottom of the Pit by the stump his phone is propped on, at the landing filming, or on
## the rise over Unit Nine; and he gets to each of them on his bike, with you (CareerBuddy).

const EVAN := {"helmet": 2, "beanie_a": "#3d4a3a", "beanie_b": "#2c352b", "beanie_pattern": 0, "beanie_cuff": 1,
	"top_style": 1, "top_pattern": 0, "top_a": "#6a3b30", "top_b": "#4a2a23", "top_fit": 30,
	"bottom_style": 2, "bottom_pattern": 0, "bottom_a": "#5d4f3b", "bottom_b": "#4b4032", "bottom_fit": 18,
	"gloves": "#b98e6c", "shoes": "#4a3524", "soles": "#2f251c", "hair_style": 1}
const LUCAS := {"helmet": 3, "beanie_a": "#c98a2b", "beanie_b": "#e6dfcf", "beanie_pattern": 1, "beanie_cuff": 1,
	"top_style": 1, "top_pattern": 0, "top_a": "#3f5d7a", "top_b": "#26394c", "top_fit": 30,
	"bottom_style": 1, "bottom_pattern": 0, "bottom_a": "#39434f", "bottom_b": "#2c343d", "bottom_fit": 14,
	"gloves": "#c99a78", "shoes": "#d8d2c6", "soles": "#eae5da", "hair_style": 2}
const UNSEEN := 26.0               # m: further from you than this he may be put somewhere else

var world: CareerWorld
var evan: CareerPerson
var lucas: CareerPerson
var _evan_at := "?"
var _lucas_at := "?"
var _yelled := false
var _yell: AudioStreamPlayer3D
var _prop: Node3D                  # his phone, propped on the stump
var _spots := {}
var buddy: CareerBuddy              # Lucas on his bike: he rides with you


static func create(w: CareerWorld) -> CareerPeople:
	var p := CareerPeople.new()
	p.name = "CareerPeople"
	p.world = w
	return p


func _ready() -> void:
	evan = CareerPerson.create("evan", EVAN)
	lucas = CareerPerson.create("lucas", LUCAS)
	for p: CareerPerson in [evan, lucas]:
		add_child(p)
		p.watch = _your_face
		p.show_person(false)
	evan.ground = _evan_ground
	lucas.ground = func(x: float, z: float) -> float: return world.terrain.get_height(x, z)
	_yell = AudioStreamPlayer3D.new()
	_yell.stream = _call_out()
	_yell.unit_size = 14.0
	_yell.max_distance = 260.0
	_yell.position = Vector3(0, 1.6, 0)
	lucas.add_child(_yell)
	_make_spots()
	buddy = CareerBuddy.create(world, lucas, LUCAS)
	add_child(buddy)


func _your_face() -> Vector3:
	return world.where() + Vector3.UP * (1.6 if world.foot.active else 1.1)


## Evan's floor: the shop's when he's in it (the terrain's a hand lower), else the ground.
func _evan_ground(x: float, z: float) -> float:
	if world.shop and (world.shop as CareerShop).inside(Vector3(x, world.shop.position.y + 0.5, z)):
		return world.shop.position.y + (evan.acts.step_up(x, z) if evan.acts else 0.0)
	return world.terrain.get_height(x, z)


func _at(a: Vector2, look: Vector2) -> Transform3D:
	var d := look - a
	return Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)), Vector3(a.x, world.terrain.get_height(a.x, a.y), a.y))


func _make_spots() -> void:
	var last := CareerPit.jump("pit_stepdown")
	var mid := CareerPit.jump("pit_table")
	var foot := float(last["foot"])
	# at the bottom, beside the last landing, looking up the line
	var stump := CareerPit.at(float(last["knuckle"]) + 17.0, 7.6)
	_spots["bottom"] = _at(stump + Vector2(-1.1, 0.5), CareerPit.at(float(last["lip"]), 0.0))
	# filming the second jump from its landing (beat 3: the step-down is roped off)
	_spots["film"] = _at(CareerPit.at(float(mid["knuckle"]) + 7.0, 5.6), CareerPit.at(float(mid["lip"]), 0.0))
	# on the rise beside the brook gap
	var gap := CareerUnit9.jump("unit9_brook")
	_spots["rise"] = _at(CareerUnit9.at(float(gap["lip"]) - 3.0, 7.0), CareerUnit9.at(float(gap["lip"]) - 30.0, 0.0))
	# Evan at the lip he's come to look at, and the way he comes and goes: the Pit's climb-out side
	_spots["lip"] = _at(CareerPit.at(float(last["lip"]) - 1.2, -1.7), CareerPit.at(float(last["lip"]) + 0.2, 0.2))
	_spots["trail"] = _at(CareerPit.at(foot - 26.0, -11.0), CareerPit.at(foot, -3.0))
	# the stump and the phone on it
	var k := CareerKit.new()
	k.rod("in_wood", Color("#6b5a49"), Vector3(0, -0.3, 0), Vector3(0, 0.62, 0), 0.36, 12, 0.29)
	k.rod("in_paint", Color("#a08a69"), Vector3(0, 0.62, 0), Vector3(0, 0.63, 0), 0.27, 14)
	k.block(Vector3(-0.27, 0, -0.27), Vector3(0.27, 0.62, 0.27))
	k.finish(self, "Stump", Transform3D(Basis(), Vector3(stump.x, world.terrain.get_height(stump.x, stump.y), stump.y)), 200.0)
	_prop = Node3D.new()
	var up := _at(stump, CareerPit.at(float(last["lip"]), 0.0))
	_prop.transform = Transform3D(up.basis * Basis(Vector3.RIGHT, -0.18), up.origin + Vector3(0, 0.68, 0))
	add_child(_prop)
	k.bar("in_paint", Color("#141517"), Vector3.ZERO, Vector3(0.150, 0.074, 0.008))
	k.bar("in_paint", Color("#7d6a53"), Vector3(0.0, -0.02, 0.045), Vector3(0.09, 0.05, 0.05), Basis(Vector3.UP, 0.4))
	k.finish(_prop, "Phone", Transform3D.IDENTITY, 60.0)


# ------------------------------------------------------------------ where they are

## Lucas's place in the story as it stands.
func _lucas_wants() -> String:
	var c := Career.instance
	if c == null:
		return ""
	var evening := bool(Career.flag("evening", true))
	match c.beat:
		1, 2: return "bottom" if evening else ""
		3: return "film"
		5: return "rise"
		6: return "rise" if not str(Career.flag("day", "")).begins_with("Friday") else ""
	return ""


func _unseen(p: CareerPerson, to: Vector3) -> bool:
	var me := world.where()
	return world.busy() or ((not p.visible or p.global_position.distance_to(me) > UNSEEN) and to.distance_to(me) > 9.0)


func _process(_dt: float) -> void:
	if evan.acts == null and world.shop:         # his hands know the shop's things
		evan.acts = CareerEvan.new(evan, world.shop as CareerShop)
	if CareerShots.wanted():
		_place_lucas()
	else:
		_ride_lucas()
	_prop.visible = _lucas_at == "bottom" and (Career.instance == null or Career.instance.beat < 4 and Career.instance.chapter == 1)
	_shout()
	_place_evan()
	# who's talking
	var line: Control = world._talk.get("_box") if world._talk else null
	var up := line != null and line.visible
	var name_up := str((world._talk.get("_who") as Label).text) if up else ""
	for p: CareerPerson in [evan, lucas]:
		p.talking = up and name_up == p.who.to_upper()
	if evan.pose == "work":                 # "still not turning around"
		evan.talking = false


func _place_lucas() -> void:
	var want := _lucas_wants()
	if want != _lucas_at:
		var spot: Transform3D = _spots.get(want, Transform3D.IDENTITY)
		if _unseen(lucas, spot.origin) or _lucas_at == "?":
			_lucas_at = want
			lucas.show_person(want != "")
			if want != "":
				lucas.put(spot, "stand" if want == "bottom" else "film")
				lucas.hold = "" if want == "bottom" else "phone"


# ---- on his bike, with you

## What he's up to, from where the story is: a ride with you, a line, or "" (not about).
func _lucas_job() -> String:
	var c := Career.instance
	if c == null:
		return ""
	var step := str(Career.flag("step", ""))
	match c.beat:
		1: return "in"
		2:
			if step == "hit":
				return "out" if world.hopped == "" else ""
			return "drop" if step == "" else ""
		3: return "film" if world.waits_for("line_cleared") or buddy.job == "film" else "in3"
		4:
			if step != "shovel" or world.hopped == "":
				return ""
			return "drop" if buddy.job == "drop" or CareerPit._outside(world.where().x, world.where().z) <= 0.0 else "in4"
		5:
			if world.waits_for("line_cleared") or buddy.job == "rise":
				return "rise"
			return "nine" if world.waits_for("arrived") or buddy.job == "nine" else "stay"
		6: return "" if str(Career.flag("day", "")).begins_with("Friday") else ("rise" if buddy.job == "rise" else "stay9")
	return ""


func _ride_lucas() -> void:
	if Career.instance and Career.instance.chapter > 1 or world.cast and (world.cast as CareerCast).has_lucas():    # (chapter 2: CareerCast says)
		return
	var want := _lucas_job()
	if want == buddy.job or world.moving():
		return
	if want == "":
		if buddy.here and not world.busy() and buddy._seen():
			return                                     # (he doesn't vanish while you're looking)
		lucas_gone()
		return
	_lucas_at = "riding"
	var line := CareerPit.layout()["jumps"] as Array
	var kick: Dictionary = line[0]
	var mid: Dictionary = line[1]
	var last: Dictionary = line[2]
	match want:
		"in": buddy.ride_with(want, 26.0, 3.5)
		"in3": buddy.ride_with(want, 9.0, 4.0)
		"in4": buddy.ride_with(want, -1.0, 4.5)
		"out": buddy.ride_with(want, -1.0, 4.0)
		"nine": buddy.ride_with(want, -1.0, 5.0)
		"stay", "stay9":
			buddy.job = want
			if buddy.here:
				return
			var id := "bottom" if want == "stay" else "rise"
			var spot: Transform3D = _spots[id]
			var by := spot * Vector3(1.5, 0, 1.2)
			buddy.stand_at(spot, by)
			_lucas_at = id
		"drop":                                       # over the kicker and the table, round the wet lip, to the stump
			var stop := float(last["knuckle"]) + 15.0
			buddy.ride_line(want, func(s: float) -> Vector2:
					return CareerPit.at(s, 9.2 * smoothstep(float(mid["end"]) + 5.0, float(last["foot"]) + 2.0, s)),
				3.0, stop, _pit_speeds(kick, mid) + [[float(last["foot"]), 9.5], [float(last["lip"]) + 8.0, 9.0], [stop, 7.0]],
				[_lip(CareerPit.LINE, 0, kick), _lip(CareerPit.LINE, 1, mid)], 1.2, func() -> void:
					buddy.get_off(_spots["bottom"], "stand", "", func() -> void: _lucas_at = "bottom"))
		"film":                                       # over the kicker, then beside the table to its landing
			var stop := float(mid["knuckle"]) + 9.0
			buddy.ride_line(want, func(s: float) -> Vector2:
					return CareerPit.at(s, 7.0 * smoothstep(float(kick["end"]) + 4.0, float(mid["foot"]) + 1.0, s)),
				3.0, stop, _pit_speeds(kick, mid).slice(0, 4) + [[float(mid["foot"]), 9.5], [stop, 8.0]],
				[_lip(CareerPit.LINE, 0, kick)], 0.3, func() -> void:
					buddy.get_off(_spots["film"], "film", "phone", func() -> void: _lucas_at = "film"))
		"rise":                                       # down beside Unit Nine to the rise over the brook
			var gap := CareerUnit9.jump("unit9_brook")
			var stop := float(gap["lip"]) - 5.0
			buddy.ride_line(want, func(s: float) -> Vector2: return CareerUnit9.at(s, 8.2 * smoothstep(7.0, 26.0, s)),
				4.0, stop, [[4.0, 4.0], [20.0, 9.0], [50.0, 12.0], [stop, 12.0]], [], 0.3, func() -> void:
					buddy.get_off(_spots["rise"], "film", "phone", func() -> void: _lucas_at = "rise"))


## Somewhere else, some other time: he's not where he was.
func lucas_gone() -> void:
	buddy.gone()
	lucas.show_person(false)
	_lucas_at = ""


## How fast he rolls the Pit's first two jumps.
static func _pit_speeds(kick: Dictionary, mid: Dictionary) -> Array:
	return [[0.0, 3.0], [CareerPit.PAD, 4.2], [float(kick["lip"]) - 6.0, 8.2], [float(kick["end"]) + 1.0, 8.6],
		[float(mid["lip"]) - 6.0, 11.0], [float(mid["end"]) + 1.0, 11.0]]


## A lip as he leaves it: the flight its landing was laid under. That was measured a moment into the
## air (TutorialCourse.LANES: so far past the lip, so high over it), so it's taken back to the lip.
static func _lip(line: Array, i: int, j: Dictionary) -> Dictionary:
	var off: Array = (line[i][4] as Array)[5]
	var v := float(off[0]) / 3.6
	var a := deg_to_rad(float(off[1]))
	var t := float(off[2]) / (v * cos(a))
	var up := v * sin(a) + Bike.GRAVITY * t
	return {"s": float(j["lip"]), "v": Vector2(v * cos(a), up).length(), "a": atan2(up, v * cos(a))}


## "He yells something. The wind takes it.": from the bottom, up at you.
func _shout() -> void:
	if _lucas_at == "bottom" and not _yelled and Career.instance and Career.instance.beat <= 2 and Career.instance.place == "pit" and not world.busy():
		_yelled = true
		lucas.pose = "wave"
		_yell.play()
		get_tree().create_timer(3.2).timeout.connect(func() -> void:
			if _lucas_at == "bottom":
				lucas.pose = "stand")


var _aside := false

## You need his truing stand (it's black just now): he's at the counter till the story wants him somewhere else.
func aside() -> void:
	if _evan_at != "stand":
		return
	_aside = true
	_evan_at = "counter"
	evan.hold = ""
	evan.put((world.shop as CareerShop).evan_spot("counter"), "counter")


func _place_evan() -> void:
	var want := CareerShop.evan_at() if Career.running() else ""
	if want != "stand":
		_aside = false
	elif _aside:
		want = "counter"
	if want == _evan_at:
		return
	if want == "pit":
		# down the trail with a tyre over his shoulder, to press the lip with his boot
		_evan_at = want
		evan.hold = "tire"
		evan.show_person(true)
		evan.speed = 1.6
		var lip: Transform3D = _spots["lip"]
		if Career.instance.beat >= 5 or Career.instance.chapter > 1:              # (a career picked up here: he's been standing there)
			evan.put(lip, "tire")
			return
		evan.put(_spots["trail"], "tire")
		evan.walk_to([lip.origin], func() -> void:
			evan.rotation.y = lip.basis.get_euler().y
			evan.pose = "boot"
			get_tree().create_timer(1.8).timeout.connect(func() -> void:
				if _evan_at == "pit":
					evan.pose = "tire"
					evan.nod()))
		return
	if _evan_at == "pit" and want == "":
		# off back up the trail; gone once he's out of sight
		_evan_at = want
		evan.pose = "tire"
		evan.walk_to([(_spots["trail"] as Transform3D).origin, _at(CareerPit.at(float(CareerPit.jump("pit_stepdown")["foot"]) - 70.0, -30.0), Vector2.ZERO).origin],
			func() -> void: evan.show_person(false))
		return
	var spot := Transform3D.IDENTITY
	if world.shop and CareerShop.EVAN.has(want):
		spot = (world.shop as CareerShop).evan_spot(want)
	if not (_unseen(evan, spot.origin) or _evan_at == "?"):
		return
	_evan_at = want
	evan.hold = ""
	evan.show_person(want != "")
	if want != "":
		evan.put(spot, {"stand": "work", "counter": "counter", "bench": "work"}[want])


# ------------------------------------------------------------------ what the story asks of them

## Lucas, behind the camera, when you clear Unit Nine: every word of it on the clip.
func scream() -> void:
	_yell.pitch_scale = 1.55
	_yell.volume_db = 5.0
	_yell.play()
	await get_tree().create_timer(1.1).timeout
	_yell.pitch_scale = 1.8
	_yell.play()


## Evan's standing at the lip, having pressed it.
func evan_ready() -> bool:
	return _evan_at == "pit" and evan.going.is_empty() and evan.pose == "tire"


## He slides the shovel across the counter.
func slide_shovel() -> void:
	evan.pose = "slide"
	(world.shop as CareerShop).slid = true
	get_tree().create_timer(3.0).timeout.connect(func() -> void:
		if evan.pose == "slide":
			evan.pose = "counter")


## "He takes the rag off his shoulder and wipes it out." From the counter; `then` once he's back at it.
func wipe_board(then := Callable()) -> void:
	var shop := world.shop as CareerShop
	var at := shop.global_transform * Vector3(CareerEvan.WIPE_AT.x, 0, CareerEvan.WIPE_AT.z)
	var back := shop.evan_spot("counter")
	evan.walk_to([at], func() -> void:
		evan.rotation.y = shop.global_rotation.y + PI
		evan.pose = "wipe"
		await get_tree().create_timer(CareerEvan.WIPE_SECS).timeout
		Career.set_flag("board_lol", "wiped")
		evan.pose = "stand"
		evan.walk_to([back.origin], func() -> void:
			evan.rotation.y = back.basis.get_euler().y
			evan.pose = "counter"
			if then.is_valid():
				then.call()))
	evan.pose = "stand"


## Monday: "He takes it out." The bar end, out of the feed store bag; it stays in his hand.
func bag(then := Callable()) -> void:
	var shop := world.shop as CareerShop
	evan.acts.crate(true)
	evan.pose = "stand"
	evan.walk_to([shop.global_transform * CareerEvan.BAG_AT], func() -> void:
		evan.rotation.y = shop.global_rotation.y
		evan.pose = "bag"
		await get_tree().create_timer(4.2).timeout
		if then.is_valid():
			then.call())


## "He puts it in the drawer with the good tools. Then he takes the old bike off the wall and turns it
## back around." He's back at the counter when `then` is called.
func put_away(then := Callable()) -> void:
	var shop := world.shop as CareerShop
	var g := shop.global_transform
	var acts: CareerEvan = evan.acts
	acts.crate(true)
	evan.pose = "stand"
	evan.walk_to([g * Vector3(-1.2, 0, 1.30), g * CareerEvan.DRAWER_AT], func() -> void:
		evan.rotation.y = shop.global_rotation.y + PI
		evan.pose = "drawer"
		await get_tree().create_timer(CareerEvan.DRAWER_SECS).timeout
		Career.set_flag("bar_end_drawer", true)
		evan.pose = "stand"
		evan.walk_to([g * Vector3(CareerEvan.CRATE.x, 0, 0.75), g * CareerEvan.CRATE], func() -> void:
			evan.rotation.y = shop.global_rotation.y + PI
			evan.pose = "unhook"
			await get_tree().create_timer(CareerEvan.UNHOOK_SECS).timeout
			Career.set_flag("old_bike_turned", false)
			evan.pose = "stand"
			var back := shop.evan_spot("counter")
			evan.walk_to([g * Vector3(CareerEvan.CRATE.x, 0, 0.75), g * Vector3(-1.2, 0, 1.30), back.origin], func() -> void:
				evan.rotation.y = back.basis.get_euler().y
				evan.pose = "counter"
				if then.is_valid():
					then.call())))


## "Evan points with his chin before he leaves."
func point() -> void:
	evan.chin()


## "He turns it over when the bell goes. He watches the clip with the sound off. He watches it again."
func evan_watches(on: bool) -> void:
	evan.pose = "watch" if on else "unwatch"


## A shout from the bottom of the Pit with the words blown out of it: rough voiced syllables, far off.
static func _call_out() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var lp := 0.0
	var ph := 0.0
	for i in 70000:
		var t := i / 32000.0
		var amp := 0.0
		var hz := 240.0
		for s: Array in [[0.05, 0.30, 260.0, 1.0], [0.42, 0.22, 300.0, 0.7], [0.72, 0.55, 330.0, 1.0], [1.45, 0.5, 280.0, 0.6]]:
			var u: float = (t - s[0]) / s[1]
			if u > 0.0 and u < 1.0:
				amp = sin(PI * pow(u, 0.6)) * s[3]
				hz = s[2] * (1.0 - 0.18 * u)
		ph += hz / 32000.0
		var v := (fposmod(ph, 1.0) * 2.0 - 1.0) * 0.6 + sin(ph * TAU * 2.0) * 0.4
		var gust := 0.55 + 0.45 * sin(t * 9.0 + 1.0)
		lp = lerpf(lp, v * amp * gust + rng.randf_range(-1.0, 1.0) * 0.05 * amp, 0.11)
		f.append(lp * 0.9)
	return CareerWorld._wav(f)
