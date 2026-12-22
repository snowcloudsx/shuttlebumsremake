class_name CareerCast
extends Node3D
## Chapter 2's people and where they are (career/chapter2_location_tag.md). The story says who's
## where with one flag, `cast` (a dictionary, somebody -> a place), and hears `cast` {who, what} back
## when they've done it (career/PLAN.md, "The cast"). Nobody appears or goes while you're looking,
## unless they ride or walk off. Chapter 1 never sets it, and nothing here exists until it's set.
##
## nora:   "gate" on her bike before the wall, then leads you in; "stump" at the back of the big stump;
##         "berm" rides down to it, two fingers in the hole; "leave" goes out the way she came;
##         "counter" in by the shop's door to it; "pay" the ten, and her spoke; "stand" stops by you;
##         "out" goes
## evan:   "ride" up to the farm gate with you
## lucas:  "hang" down by the Pit's last landing, nothing in his hands; "shop" across the counter from Evan;
##         "ride" likewise; "trail" at the big stump with the camcorder down, "film" up at his eye;
##         "brook" filming there; "pit" on the stump at the bottom of the Pit, the camcorder on his
##         knee; "home" gets on his bike and goes, off up the road by himself; "dig" on the other side
##         of the lip, badly
## The camcorder is the node `camcorder`: whoever makes it puts it in there (the body's middle at 0,
## the lens -z, up +y; the right palm's on x 0.058, the top handle's bar at y 0.095, z along it).
## kit:    true: two in matching kit outside the shop, filming the sign
## rise:   how many are sitting along the rise over Unit Nine
## jersey: "dig" in the landing with his back to you; "show" holding it up

const NORA := {"helmet": 2, "beanie_a": "#6b3b3f", "beanie_b": "#4a282b", "beanie_pattern": 0, "beanie_cuff": 1,
	"top_style": 1, "top_pattern": 0, "top_a": "#4e6156", "top_b": "#36453d", "top_fit": 24,
	"bottom_style": 2, "bottom_pattern": 0, "bottom_a": "#3b4148", "bottom_b": "#2c3137", "bottom_fit": 12,
	"gloves": "#c08d6e", "skin": "#cf9f80", "shoes": "#f0efe9", "soles": "#d8653a", "hair_style": 3, "hair": "#6b5f58"}
const NORA_BIKE := ["dirt_jumper", "#5b2f33"]
const EVAN_BIKE := ["dirt_jumper", "#4a5136"]
const KIT := {"helmet": 2, "beanie_a": "#1f6f78", "beanie_b": "#d8dade", "beanie_pattern": 1, "beanie_cuff": 1, "hair": "#4a3323", "hair_style": 2,
	"top_style": 1, "top_pattern": 4, "top_a": "#1f6f78", "top_b": "#d8dade", "top_c": "#1f6f78", "top_fit": 24,
	"bottom_style": 0, "bottom_a": "#1b2226", "bottom_b": "#1f6f78", "gloves": "#1b2226", "shoes": "#d8dade", "soles": "#1b2226"}

var world: CareerWorld
var nora: CareerPerson
var guide: CareerGuide
var evan_bike: CareerBuddy
var test := {}                     # the check's own `cast`, with no story running
var _is := {}                      # somebody -> where they are now
var _sat: Array[CareerPerson] = []
var _kit: Array[CareerPerson] = []
var _jersey: CareerPerson
var _end: Node3D                   # the bar end in his hand
var _hit := false
var camcorder: Node3D
var _shovel: Node3D
var _dirt: CPUParticles3D
var _snd: AudioStreamPlayer3D
var _note: Node3D                  # Nora's ten, and the spoke she came for
var _spoke: Node3D
var _brace := []                   # [skin, node]
var _done := false                 # the ride with you: at the gate


static func create(w: CareerWorld) -> CareerCast:
	var c := CareerCast.new()
	c.name = "CareerCast"
	c.world = w
	return c


func has_lucas() -> bool:
	return str(_is.get("lucas", "")) != "" or str(_want().get("lucas", "")) != ""


func say(who: String, what: String) -> void:
	if OS.get_cmdline_user_args().has("--cast-check"):
		print("CAST %s: %s" % [who, what])
	world._raise("cast", {"who": who, "what": what})


func _want() -> Dictionary:
	if not test.is_empty():
		return test
	return Career.flag("cast", {}) if Career.running() else {}


func _ready() -> void:
	if CareerCastCheck.wanted():
		var chk := CareerCastCheck.new()
		chk.cast = self
		add_child(chk)


func _process(_dt: float) -> void:
	_wear_brace()
	var want := _want()
	if want.is_empty() and _is.is_empty():
		return
	for who: String in ["nora", "evan", "lucas", "kit", "rise", "jersey"]:
		var to: Variant = want.get(who, "")
		if str(_is.get(who, "")) != str(to) and _go(who, to, _is.get(who, "")):
			_is[who] = to
	# the lip's done: he stops digging it
	if str(_is.get("lucas", "")) == "dig" and test.is_empty() and not bool(Career.flag("dig_open", false)):
		var l := (world.people as CareerPeople).lucas
		if l.pose == "dig":
			l.pose = "stand"
	# up at the gate with them: once you've stopped there, they get off where they've stopped
	if str(_is.get("evan", "")) == "ride" or str(_is.get("lucas", "")) == "ride":
		for b: CareerBuddy in [evan_bike, (world.people as CareerPeople).buddy]:
			if b and b.here and b.riding and b.job == "gate" and not b.done and b.speed < 0.05 and b._len[-1] - b._len[b._you] < 16.0 and b._len[-1] - b._s < 22.0:
				b.done = true
				b._then.call()


## Where nobody sees them come or go.
func _unseen(at: Vector3) -> bool:
	if world.busy() or world.opening() or not test.is_empty():
		return true
	var cam := get_viewport().get_camera_3d()
	return cam == null or cam.global_position.distance_to(at) > 70.0 or (not cam.is_position_in_frustum(at + Vector3.UP) and world.where().distance_to(at) > 12.0)


func _person(id: String, look: Dictionary) -> CareerPerson:
	var p := CareerPerson.create(id, look)
	add_child(p)
	p.ground = func(x: float, z: float) -> float: return world.terrain.get_height(x, z)
	p.watch = func() -> Vector3: return world.where() + Vector3.UP * (1.6 if world.foot.active else 1.1)
	p.show_person(false)
	return p


func _facing(a: Vector2, look: Vector2) -> Transform3D:
	var d := look - a
	return Transform3D(Basis(Vector3.UP, atan2(-d.x, -d.y)), Vector3(a.x, world.terrain.get_height(a.x, a.y), a.y))


## Send somebody somewhere; false: not yet (you'd see it happen).
func _go(who: String, to: Variant, from: Variant) -> bool:
	if world.moving():
		return false
	match who:
		"nora": return _nora(str(to), str(from))
		"evan": return _evan(str(to))
		"lucas": return _lucas(str(to))
		"kit": return _kits(bool(to) if to is bool else false)
		"rise": return _rise(int(to) if to is int else 0)
		"jersey": return _dig(str(to))
	return true


# ------------------------------------------------------------------ Nora

func _nora(to: String, from: String) -> bool:
	if nora == null:
		if to == "":
			return true
		nora = _person("nora", NORA)
		guide = CareerGuide.make(world, nora, NORA, NORA_BIKE[0], NORA_BIKE[1])
		add_child(guide)
	match to:
		"":
			if guide.here and not _unseen(guide.where()) or nora.visible and not _unseen(nora.global_position):
				return false
			guide.gone()
		"gate":
			var p: Array = CareerMap.OLD_WAY[0]
			if not _unseen(Vector3(p[0], world.terrain.get_height(p[0], p[1]), p[1])):
				return false
			guide.gone()
			guide.wait_at_wall()
			guide._then = func() -> void: say("nora", "at_stump")
		"stump":
			var spot := stump_spot()
			if guide.here and guide.riding:
				if not guide.done:
					return false
				guide.get_off(spot, "stand", "", func() -> void: say("nora", "by_stump"))
			else:
				if not _unseen(spot.origin):
					return false
				guide.stand_at(spot, spot * Vector3(-1.6, 0, 1.4))
		"counter", "pay", "stand", "out": return _shopping(to)
		"berm": _to_berm()
		"leave":
			guide.ride_line("leave", _along(_out_from_berm() if from == "berm" else guide._back(CareerMap.line(CareerMap.OLD_WAY))), 0.0, 9999.0,
				[[0.0, 3.6]], [], 0.6, func() -> void: say("nora", "gone"))
			guide.over = true
	return true


## At the back of the big stump, looking at it.
static func stump() -> Vector2:
	return CareerUnit9.at(CareerUnit9.START_S - 1.0, 3.1)


func stump_spot() -> Transform3D:
	var back := Vector2(-0.8, 0.6)
	var a := stump() + back * 1.45 + Vector2(0.6, 0.8) * 0.75
	return _facing(a, stump())


## A way (points) as ride_line wants it: metres along it -> the map.
static func _along(pts: PackedVector3Array) -> Callable:
	var l := PackedFloat32Array([0.0])
	for i in range(1, pts.size()):
		l.append(l[-1] + Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length())
	return func(s: float) -> Vector2:
		if s >= l[-1]:
			return Vector2(INF, 0.0)
		var i := clampi(l.bsearch(s) - 1, 0, l.size() - 2)
		var p := pts[i].lerp(pts[i + 1], clampf((s - l[i]) / maxf(l[i + 1] - l[i], 0.01), 0.0, 1.0))
		return Vector2(p.x, p.z)


## Down beside Unit Nine and across where the brook's narrow, to the hole in the landing.
func _down_nine() -> PackedVector3Array:
	var best := PackedVector3Array()
	var least := INF
	for side in range(5, 21):                  # (the side of the line where the ground's kindest)
		var way := _beside_nine(float(side))
		var worst := 0.0
		for i in range(1, way.size()):
			var d := Vector2(way[i].x - way[i - 1].x, way[i].z - way[i - 1].z).length()
			worst = maxf(worst, absf(world.terrain.get_height(way[i].x, way[i].z) - world.terrain.get_height(way[i - 1].x, way[i - 1].z)) / maxf(d, 0.1))
		if worst < least - 0.01:
			least = worst
			best = way
	if OS.get_cmdline_user_args().has("--cast-check"):
		print("CAST down beside Unit Nine: %.1f m off it at most, steepest %.0f deg" % [_wide(best), rad_to_deg(atan(least))])
	return best


func _wide(way: PackedVector3Array) -> float:
	var w := 0.0
	for p in way:
		w = maxf(w, absf(p.x - CareerUnit9.X))
	return w


func _beside_nine(side: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var hole := berm_hole()
	var stop := CareerUnit9.s_of(hole) - 1.6
	var s := 1.0
	while s < stop:
		var lat := side * smoothstep(4.0, 30.0, s) * (1.0 - smoothstep(stop - 13.0, stop - 1.0, s)) + 2.3 * smoothstep(stop - 13.0, stop - 1.0, s)
		var a := CareerUnit9.at(s, lat)
		out.append(Vector3(a.x, 0, a.y))
		s += 1.0
	return out


func _out_from_berm() -> PackedVector3Array:
	var out := CareerBuddy._back(_down_nine())
	out.append_array(CareerBuddy._back(CareerMap.line(CareerMap.OLD_WAY)))
	return out


func berm_hole() -> Vector3:
	for c in world.get_children():
		if c is CareerLandProps:
			return (c as CareerLandProps).bar_end_at
	return Vector3.ZERO


func _to_berm() -> void:
	var hole := berm_hole()
	guide.over = true
	guide.ride_line("berm", _along(_down_nine()), 0.0, 9999.0, [[0.0, 3.0], [20.0, 6.0], [220.0, 6.0]], [], 0.5, func() -> void:
		var spot := _facing(Vector2(hole.x, hole.z) + Vector2(0.14, -0.36), Vector2(hole.x + 0.10, hole.z))
		guide.get_off(spot, "stand", "", func() -> void:
			say("nora", "at_berm")
			await get_tree().create_timer(2.6).timeout
			if _is.get("nora") == "berm":
				nora.touch = hole + Vector3(0, -0.02, 0)
				nora.pose = "crouch"
				await get_tree().create_timer(5.0).timeout
				if _is.get("nora") == "berm":
					nora.pose = "stand"
					say("nora", "seen_hole")))


## Nora in Evan's shop, on foot. She knows how to lift the door a little so it doesn't stick.
func _shopping(to: String) -> bool:
	var shop := world.shop as CareerShop
	var g := shop.global_transform
	var f := CareerShop.FRONT
	nora.ground = (world.people as CareerPeople)._evan_ground
	nora.speed = 1.15
	var turn := func(at: Vector3) -> void:
		var d := at - nora.global_position
		nora.rotation.y = atan2(-d.x, -d.z)
	match to:
		"counter":
			if guide.here:
				if not _unseen(guide.where()):
					return false
				guide.gone()
			nora.show_person(true)
			nora.put(g * Transform3D(Basis(), Vector3(8.6, 0, f - 1.6)), "stand")
			shop.set("caller", nora)                     # (the door, and its bell, know her too)
			nora.walk_to([g * Vector3(3.3, 0, f - 1.3), g * Vector3(3.2, 0, f + 1.4), g * Vector3(-0.6, 0, -2.0), g * Vector3(-2.5, 0, -0.52)], func() -> void:
				turn.call(g * Vector3(-2.5, 0, 0.6))
				say("nora", "at_counter"))
		"pay":
			_pay()
		"stand":
			var me := world.where()
			var l := g.affine_inverse() * me
			if not shop.inside(me):                          # (you've gone out: by the stand anyway)
				l = CareerRepair.STAND + Vector3(0.4, 0, -0.5)
			var by := g * Vector3(clampf(l.x + 0.95, -4.8, 4.8), 0, clampf(l.z - 0.75, f + 0.8, -0.7))
			nora.walk_to([by], func() -> void:
				turn.call(world.where())
				say("nora", "at_stand"))
		"out":
			nora.walk_to([g * Vector3(3.2, 0, f + 1.4), g * Vector3(3.3, 0, f - 1.3), g * Vector3(9.5, 0, f - 1.6)], func() -> void:
				nora.show_person(false)
				shop.set("caller", null)
				if _note:
					_note.visible = false
				say("nora", "gone"))
	return true


func _pay() -> void:
	var g := (world.shop as CareerShop).global_transform
	if _note == null:
		var k := CareerKit.new()
		_note = Node3D.new()
		add_child(_note)
		k.bar("in_paint", Color("#9aa88a"), Vector3.ZERO, Vector3(0.156, 0.0012, 0.066))
		k.bar("in_paint", Color("#7d8f74"), Vector3(0, 0.0008, 0), Vector3(0.034, 0.0008, 0.044))
		k.finish(_note, "Ten", Transform3D.IDENTITY, 20.0)
		_spoke = Node3D.new()
		nora.add_child(_spoke)
		k.rod("in_paint", Color("#c4c9cb"), Vector3(0, -0.13, 0), Vector3(0, 0.15, 0), 0.0011, 6)
		k.rod("in_paint", Color("#a9afb1"), Vector3(0, -0.133, 0), Vector3(0, -0.12, 0), 0.0022, 8)
		k.finish(_spoke, "Spoke", Transform3D.IDENTITY, 20.0)
	_note.visible = false
	_spoke.visible = false
	var on := g * Vector3(-2.35, 1.043, 0.02)
	nora.touch = on + Vector3(0, 0.004, 0)
	nora.pose = "pay"
	await get_tree().create_timer(1.0).timeout
	_note.global_transform = Transform3D(g.basis * Basis(Vector3.UP, 0.22), on)
	_note.visible = true
	nora.touch = on + g.basis * Vector3(-0.26, 0.012, 0.05)
	await get_tree().create_timer(0.8).timeout
	nora.carry = _spoke
	nora.carry_xf = Transform3D(Basis(Vector3.RIGHT, 0.4), CareerHands.TOUCH["pinch"])
	_spoke.visible = true
	nora.touch = Vector3.INF
	nora.pose = "stand"
	say("nora", "paid")


# ------------------------------------------------------------------ riding up together

func _evan(to: String) -> bool:
	var people := world.people as CareerPeople
	if evan_bike == null:
		if to == "":
			return true
		evan_bike = CareerBuddy.new()
		evan_bike.name = "Evan on a bike"
		CareerBuddy.dress(evan_bike, world, people.evan, CareerPeople.EVAN, EVAN_BIKE[0], EVAN_BIKE[1])
		evan_bike._side = -1.0
		add_child(evan_bike)
	if to == "":
		if evan_bike.here and not _unseen(evan_bike.where()):
			return false
		evan_bike.gone()
		people._evan_at = "?"                      # (back to wherever he'd be)
	elif to == "ride":
		people.evan.hold = ""
		evan_bike.ride_with("gate", -1.0, -4.5)
		evan_bike._then = func() -> void:
			var g := Vector2(CareerMap.GATE[0], CareerMap.GATE[1])
			evan_bike.get_off(_facing(g + Vector2(-2.6, 0.2), g), "stand", "", func() -> void: say("evan", "at_gate"))
	return true


func _lucas(to: String) -> bool:
	var people := world.people as CareerPeople
	var b := people.buddy
	var l := people.lucas
	if camcorder == null and to != "":
		camcorder = Node3D.new()
		camcorder.name = "Camcorder"
		l.add_child(camcorder)
	l.watch = func() -> Vector3: return world.where() + Vector3.UP * (1.6 if world.foot.active else 1.1)
	if camcorder:
		camcorder.visible = to in ["trail", "film", "brook", "pit"]
	if _shovel:
		_shovel.visible = to == "dig"
	var spots := ["trail", "film", "brook", "pit", "dig", "hang", "shop"]
	if to in spots:
		var spot := _lucas_spot(to)
		l.hold = "camera" if to in ["trail", "film", "brook", "pit"] else ""
		l.carry = _his_shovel() if to == "dig" else camcorder
		var pose: String = {"film": "camera", "brook": "camera", "pit": "perch", "dig": "dig"}.get(to, "stand")
		l.ground = people._evan_ground                   # (the shop's floor inside it, the ground everywhere else)
		if l.visible and l.global_position.distance_to(spot.origin) < 60.0 and to in ["trail", "film", "brook"]:
			if l.global_position.distance_to(spot.origin) < 0.4:
				l.pose = pose
			else:                                        # off down there, the camcorder in his hand
				l.pose = "stand"
				l.speed = 2.0
				var d := spot.origin - l.global_position
				var out := spot.origin - d * 0.5 + Vector3(-d.z, 0, d.x).normalized() * 1.5
				l.walk_to([out, spot.origin], func() -> void:
					l.rotation.y = spot.basis.get_euler().y
					l.pose = pose
					say("lucas", "at_" + to))
			return true
		if not _unseen(spot.origin):
			return to == "dig" and _lucas_walks_in(spot)      # (you're stood right there: he has to come to you)
		var by := spot * Vector3(1.9, 0, 1.2)
		if to == "shop":                                 # (his bike's against the front of it)
			by = (world.shop as CareerShop).global_transform * Vector3(-3.4, 0, CareerShop.FRONT - 1.1)
			by.y = world.terrain.get_height(by.x, by.z)
		b.stand_at(spot, by)
		l.pose = pose
		l.put(spot, pose)
		return true
	l.carry = null
	match to:
		"":
			if b.here and not _unseen(b.where()):
				return false
			b.gone()
		"ride":
			b.ride_with("gate", -1.0, 4.0)
			b._then = func() -> void:
				var g := Vector2(CareerMap.GATE[0], CareerMap.GATE[1])
				b.get_off(_facing(g + Vector2(-3.4, 2.0), g), "stand", "", func() -> void: say("lucas", "at_gate"))
		"home":
			var way := PackedVector3Array()
			for part: Array in b._way("home"):
				way.append_array(part[0])
			l.hold = ""
			l.pose = "stand"
			b.ride_line("home", _along(way), 0.0, 9999.0, [[0.0, 3.4], [30.0, 5.5]], [], 0.4, func() -> void: say("lucas", "gone"))
	return true


## To the lip with his shovel while you're at it: from where you're not looking, his bike left there. False: nowhere yet.
func _lucas_walks_in(spot: Transform3D) -> bool:
	var people := world.people as CareerPeople
	var l := people.lucas
	var side := spot.origin + Vector3(3.2, 0, 0)     # (round your side of the hole, not through it)
	side.y = world.terrain.get_height(side.x, side.z)
	for far: float in [15.0, 19.0, 24.0, 30.0]:
		for k in 16:
			var turn := (0.5 * k if k % 2 == 0 else -0.5 * (k + 1)) * TAU / 16.0
			var at := side + Vector3(far, 0, 0).rotated(Vector3.UP, turn)
			at.y = world.terrain.get_height(at.x, at.z)
			if not _unseen(at) or not _walkable(at, side):
				continue
			var by := at + Vector3(1.0, 0, 1.4)
			by.y = world.terrain.get_height(by.x, by.z)
			people.buddy.stand_at(_facing(Vector2(at.x, at.z), Vector2(side.x, side.z)), by)
			l.pose = "stand"
			l.speed = 1.7
			l.walk_to([side, spot.origin], func() -> void:
				l.rotation.y = spot.basis.get_euler().y
				l.pose = "dig"
				say("lucas", "at_dig"))
			return true
	return false


## Nothing on the way steeper than you'd walk down with a shovel.
func _walkable(a: Vector3, b: Vector3) -> bool:
	var n := int(ceilf(a.distance_to(b)))
	var was := a.y
	for i in range(1, n + 1):
		var p := a.lerp(b, float(i) / n)
		var y: float = world.terrain.get_height(p.x, p.z)
		if absf(y - was) > 0.75:
			return false
		was = y
	return true


func _lucas_spot(id: String) -> Transform3D:
	var gap := CareerUnit9.jump("unit9_brook")
	match id:
		"hang": return (world.people as CareerPeople)._spots["bottom"]
		"shop": return (world.shop as CareerShop).global_transform * Transform3D(Basis(Vector3.UP, 2.45), Vector3(-1.75, 0, -0.75))
		"trail", "film": return _facing(stump() + Vector2(0.9, 1.25), CareerUnit9.at(CareerUnit9.START_S - 4.0, 0.0))
		"brook": return _facing(CareerUnit9.at(float(gap["lip"]) + 1.5, 4.6), CareerUnit9.at(float(gap["lip"]) - 9.0, 0.0))
		"pit":
			var last := CareerPit.jump("pit_stepdown")
			return _facing(CareerPit.at(float(last["knuckle"]) + 17.0, 7.6), CareerPit.at(float(last["knuckle"]) + 9.0, 0.0))
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	return _facing(CareerPit.at(lip - 1.3, 2.1), CareerPit.at(lip - 0.2, 0.3))


## His own shovel, and what comes off it.
func _his_shovel() -> Node3D:
	if _shovel:
		return _shovel
	var l := (world.people as CareerPeople).lucas
	_shovel = Node3D.new()
	l.add_child(_shovel)
	CareerShop.shovel(_shovel)
	_dirt = CPUParticles3D.new()
	_dirt.emitting = false
	_dirt.one_shot = true
	_dirt.amount = 22
	_dirt.lifetime = 0.8
	_dirt.explosiveness = 0.85
	_dirt.spread = 26.0
	_dirt.initial_velocity_min = 0.7
	_dirt.initial_velocity_max = 2.4
	_dirt.scale_amount_min = 0.4
	_dirt.scale_amount_max = 1.5
	var clod := SphereMesh.new()
	clod.radius = 0.016
	clod.height = 0.026
	clod.radial_segments = 6
	clod.rings = 3
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#4a3423")
	m.roughness = 1.0
	clod.material = m
	_dirt.mesh = clod
	add_child(_dirt)
	_snd = AudioStreamPlayer3D.new()
	_snd.unit_size = 3.0
	_snd.max_distance = 45.0
	add_child(_snd)
	var stab := CareerDig._dirt_sound(0.20, 900.0, 0.35)
	var fling := CareerDig._dirt_sound(0.34, 1500.0, 0.10)
	l.dig_hit.connect(func(what: String) -> void:
		var tip := _shovel.global_transform * Vector3(0, 0.12, 0)
		_snd.global_position = tip
		_snd.stream = stab if what == "stab" else fling
		_snd.pitch_scale = randf_range(0.9, 1.12)
		_snd.volume_db = -3.0 if what == "stab" else -8.0
		_snd.play()
		_dirt.global_position = tip
		_dirt.direction = Vector3.UP if what == "stab" else (l.global_basis * Vector3(0.8, 0.5, -0.4)).normalized()
		_dirt.amount = 8 if what == "stab" else 22
		_dirt.restart())
	return _shovel


# ------------------------------------------------------------------ the brace

## Your left hand, while it heals (flag `brace`): on whichever of you is out, bike or foot.
func _wear_brace() -> void:
	var on: bool = test.get("brace", false) or Career.running() and bool(Career.flag("brace", false))
	if not on and _brace.is_empty():
		return
	var skin: RiderSkin = world.foot.walker.skin if world.foot.active else world.bike.rider.skin
	if not _brace.is_empty() and (not on or not is_instance_valid(_brace[0]) or _brace[0] != skin):
		if is_instance_valid(_brace[1]):
			(_brace[1] as Node3D).queue_free()
		_brace = []
	if not on or skin == null:
		return
	if _brace.is_empty():
		var n := Node3D.new()
		skin.skeleton.add_child(n)
		_brace = [skin, n]
		var k := CareerKit.new()
		var black := Color("#1d1f22")
		# (the forearm's own space: down it is +y)
		k.rod("in_paint", black, Vector3(0, 0.135, 0), Vector3(0, 0.262, 0), 0.042, 16, 0.036)
		for i in 3:
			k.ring("in_paint", Color("#4b5054"), Vector3(0, 0.150 + 0.045 * i, 0), Vector3.UP, 0.0415 - 0.0022 * i, 0.0045, 18, 5)
			k.bar("in_paint", Color("#8d9296"), Vector3(0.030, 0.150 + 0.045 * i, 0.028), Vector3(0.016, 0.018, 0.005), Basis(Vector3.UP, 0.8))
		k.finish(n, "Brace", Transform3D.IDENTITY, 30.0)
	(_brace[1] as Node3D).transform = skin.skeleton.get_bone_global_pose(RiderSkin.B.FA_L)


# ------------------------------------------------------------------ strangers off their bikes

## Two in the same kit on the sidewalk: one films the sign, the other's telling him how.
func _kits(on: bool) -> bool:
	if _kit.is_empty():
		if not on:
			return true
		for i in 2:
			var look := KIT.duplicate()
			if i == 1:
				look.merge({"skin": "#8a5a3c", "hair": "#120d0a"}, true)
			_kit.append(_person("kit%d" % i, look))
	var shop := world.shop as CareerShop
	var a := shop.global_transform * Vector3(-1.6, 0, CareerShop.FRONT - 2.7)
	if not _unseen(a):
		return false
	for p in _kit:
		p.show_person(on)
	if on:
		var sign_at := shop.global_transform * Vector3(-0.4, 3.6, CareerShop.FRONT)
		var b := shop.global_transform * Vector3(-0.5, 0, CareerShop.FRONT - 3.1)
		_kit[0].watch = func() -> Vector3: return sign_at
		_kit[1].watch = func() -> Vector3: return _kit[0].global_position + Vector3.UP * 1.6
		_kit[0].put(_facing(Vector2(a.x, a.z), Vector2(sign_at.x, sign_at.z)), "film")
		_kit[0].hold = "phone"
		_kit[1].put(_facing(Vector2(b.x, b.z), Vector2(a.x, a.z)), "stand")
	return true


## Along the top of the rise over the brook, feet hanging.
func _rise(n: int) -> bool:
	var gap := CareerUnit9.jump("unit9_brook")
	var mid := CareerUnit9.at(float(gap["lip"]), 7.0)
	if not _unseen(Vector3(mid.x, world.terrain.get_height(mid.x, mid.y), mid.y)):
		return false
	while _sat.size() < n:
		var w: Dictionary = CareerStrangers.WHO[1 + _sat.size() % (CareerStrangers.WHO.size() - 1)]
		_sat.append(_person("rise%d" % _sat.size(), w["look"]))
	for i in _sat.size():
		_sat[i].show_person(i < n)
		if i < n:
			var s := float(gap["lip"]) - 7.5 + 2.1 * i + 0.5 * sin(i * 2.3)
			var a := CareerUnit9.at(s, 6.6 + 0.35 * sin(i * 1.7))
			_sat[i].put(_facing(a, CareerUnit9.at(s + 1.5, 0.0)), "sit")
			if i == 1:
				_sat[i].hold = "phone"
	return true


## The white jersey in the landing, his back to you, and what he's found.
func _dig(to: String) -> bool:
	var hole := berm_hole()
	if to == "dig" and not _unseen(hole):
		return false
	if _jersey == null:
		if to == "":
			return true
		_jersey = _person("jersey", CareerStrangers.WHO[0]["look"])
		_end = Node3D.new()
		_jersey.add_child(_end)
		var k := CareerKit.new()
		k.rod("in_paint", Color("#6b2199"), Vector3(0, -0.055, 0), Vector3(0, 0.05, 0), 0.0125, 12)
		k.rod("in_paint", Color("#6b2199"), Vector3(0, 0.05, 0), Vector3(0.045, 0.105, 0), 0.0125, 12, 0.012)
		k.rod("in_paint", Color("#3b2a1e"), Vector3(0, -0.058, 0), Vector3(0, -0.02, 0), 0.0135, 12)      # (ten years of dirt)
		k.finish(_end, "BarEnd", Transform3D.IDENTITY, 40.0)
		_jersey.carry = _end
		_jersey.carry_xf = Transform3D(Basis(), CareerHands.TOUCH["pinch"])
	match to:
		"":
			if not _unseen(_jersey.global_position):
				return false
			_jersey.show_person(false)
		"dig":
			_hit = false
			_jersey.show_person(true)
			_end.visible = false
			_jersey.touch = hole + Vector3(0, 0.02, 0)
			_jersey.put(_facing(Vector2(hole.x, hole.z) + Vector2(0.0, -0.33), Vector2(hole.x, hole.z)), "scrape")
		"show":
			_jersey.touch = Vector3.INF
			_end.visible = true
			_jersey.pose = "show"
			_jersey.watch = func() -> Vector3: return _sat[0].head() if not _sat.is_empty() and _sat[0].visible else world.where() + Vector3.UP
	return true


## "There's nowhere to put the bike": come down that landing with him in it and you go down.
func _physics_process(_dt: float) -> void:
	if _hit or _is.get("jersey", "") != "dig" or world.busy() or world.foot.active or world.bike.is_crashed:
		return
	var b := world.bike
	var d := b.global_position - _jersey.global_position
	if absf(d.x) < 3.2 and d.z > -2.6 and d.z < 1.5 and b.linear_velocity.length() > 3.0:
		_hit = true
		var v := b.linear_velocity.length()
		b.linear_velocity = b.linear_velocity.slide(Vector3.UP) * 0.72 + Vector3(signf(d.x if d.x != 0.0 else 1.0) * 1.8, 0.4, 0)
		b.angular_velocity += b.global_basis.x * -3.4      # over the bars, away from him
		if b.damage:
			b.damage.sprain(0.75)
		b._do_crash.call_deferred("There was somebody in the landing")
		Career.event("hit_stranger", {"who": "jersey", "speed": v})
