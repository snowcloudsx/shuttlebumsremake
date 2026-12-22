class_name CareerRepair
extends Node3D
## Fixing bikes by hand at Evan's (career/chapter2_location_tag.md, beats 2 and 4). A bike goes in the
## repair stand in the middle of the floor; its wheel comes off to the truing stand on the bench.
##
##   offer({"job": "flat" | "hanger" | "true", "bike": a Bike.MODELS index, or -1 for yours})
##
## You can walk away any time and come back to where you were (it's all in the flag "repair", saved).
## When it's done: signal done(job, used) and the event `repaired {job, used}`; `used` is how many
## tubes or hangers it took. Yours is fixed for riding too (bike.damage).
##
## Nobody tells you how it went: the stand does. A sharp thing left in the tyre lets the new tube
## down again; a hanger creaks before it snaps; a rim that isn't true ticks on the pads.
##
## The flat goes wrong once at most. After that it says what's the matter, there's no putting a tube in
## until it's out, and your hand stays on it when you find it (somebody was on their fifth tube).
## Yours is done too when its tire's holding air again some other way: a new one from the parts binder.
##
## Truing: the wheel rolls to a stop by itself where it rubs. Pull the key down, bring it back up, pull again:
## you see the rim come over, never too far; when nothing rubs any more it spins round once and that's it.
##
## own(job) is something wrong with your own bike, picked off the list at the stand (career_bench.gd):
## {"job", "wheel": "r"/"f", "cost"}. It isn't the story's and isn't saved: step away and the bike's back on
## its wheels as it was (a wheel half trued stays half trued). "flat" and "true" are done here, any other job
## by its own file, career_fix_<job>.gd (CareerFix).
##
## Hands: what your hand does is what you do (the user: "less of a pressing e simulator"), on WASD, the left
## stick, the mouse or a finger. swing(): a ratchet, back and forth. haul(): pull or push. pump(): up and
## down. Round the wheel with A / D. E, the left button or X is only for choosing (a new tube in). F or B
## steps away.

##
## hire(job) is somebody else's bike off the same list (CareerWork), and pays. It isn't the story's or saved
## either: step away and it's back among the ones waiting. up() is whichever bike's being worked on.

signal done(job: String, used: int)

const STAND := Vector3(-0.14, 1.48, -2.6)            # the repair stand's jaw (shop space)
## Where the jaw holds each bike: up its seat post, from its middle.
const POST := {"v10": Vector2(0.275, 0.19), "dirt_jumper": Vector2(0.27, 0.16), "dh27": Vector2(0.30, 0.20), "fr29": Vector2(0.32, 0.22)}
const AXLE := CareerShop.STAND + Vector3(0, 0.40, 0)   # the wheel in the truing stand
const FULL := 25.0                                     # psi
const PADS := 0.0                                      # the angle the truing stand's pads are at: the top
const TRUE := 0.0020                                   # m either way that's true enough: over it, it rubs
const LABEL := {"flat": "Fix the flat", "hanger": "Straighten the hanger", "true": "True the wheel"}

var fix: CareerFix                 # who's doing it, when it isn't this
var bench: CareerBench
var shop: CareerShop
var world: CareerWorld
var theirs: CareerTheirs         # a customer's bike, off CareerWork's list
var busy := false                  # you're at it: main and the feet leave your hands alone
var s := {}                        # the job: {job, bike, step, at, thorn, tubes, ...}

var _bike: Node3D                  # what's in the stand (yours: the real one)
var _hub := Vector3.ZERO           # its back axle (shop space)
var _tyre_r := 0.37                # and how far out its tyre is
var _wheel: CareerWheel
var _tube_b: Node3D                # the old tube on the bench
var _shard: Node3D
var _lever: Node3D
var _pump: Node3D
var _pump_rod: Node3D
var _needle: Node3D
var _pads: Node3D
var _key: Node3D
var _mech: Node3D                  # the derailleur's pivot, on a bike whose hanger's bent
var _chain: Node3D
var _gauge: Node3D
var _cam: Camera3D
var _view := []                    # [eye, look, fov] wanted
var _eye := Vector3.ZERO
var _look := Vector3.ZERO
var _fade: ColorRect
var _ui: CanvasLayer
var _chips: Array = []             # [[chip label, text label], ...]
var _hint_btn: Button

var _a := 0.0                      # where your hand is round the wheel
var _side := 1                     # which hand
var _spin := 0.0
var _spin_v := 0.0
var _hold := 0.0                   # 0..1 through something you hold down
var _need_up := true               # let go first: one press doesn't do two things
var _stuck := 0.0
var _found := false
var _psi := 0.0
var _hiss := false
var _pull := 0.0
var _strain := 0.0
var _turned := 0.0
var _tick_was := false
var _drag := 0.0                   # mouse / finger movement since last frame
var _drag_y := 0.0
var _mx := 0.0                     # what the hand has moved this frame, across and toward you; from one end of a swing to the other is 2
var _my := 0.0
var _h := -1.0                     # the ratchet's handle, -1..1
var _rod := 0.0                    # the pump's, or the spoke key: 0 up .. 1 down
var _been: Array = []              # round the wheel: where your thumbs have been
var _touch := false
var _hand_t := 0.0
var _busy_t := 0.0
var _ending := false
var _sound_t := 0.0                # how long yours has been fine without you
var _snd := {}
var _snd_t := {}


func _init(at: CareerShop) -> void:
	shop = at
	world = at.world
	name = "CareerRepair"


func _ready() -> void:
	process_priority = 1               # (after the walker's feet have had their say)
	_build()
	_build_ui()
	bench = CareerBench.new(self)
	add_child(bench)
	if OS.get_cmdline_user_args().has("--repair-check"):
		var chk: Node = load("res://scripts/career_repair_check.gd").new()
		chk.set("r", self)
		add_child(chk)


## Off the save: a job that was on the stand still is.
func sync() -> void:
	var f: Variant = Career.flag("repair", {})
	if busy or not f is Dictionary or _own() or _hired():
		return
	if (f as Dictionary).is_empty():
		if not s.is_empty():
			_clear()
	elif s.is_empty():
		s = f
		s["used"] = mini(int(s.get("used", 1)), 2) if s.get("job", "") == "flat" else int(s.get("used", 0))
		_set_up()


func offer(job: Dictionary) -> void:
	if job["job"] == "hanger" and int(job.get("bike", -1)) < 0:
		push_error("CareerRepair: only a customer's hanger can be bent")
		return
	if bench.is_open:
		bench.close()
	if _own() or _hired():                      # (you were at something of your own: the story's comes first)
		if fix:
			fix.away()
		_on_its_wheels()
		_clear()
		leave()
	_clear()
	var j := {"step": "", "used": 1 if job["job"] == "flat" else 0, "bike": -1, "thorn": job["job"] == "flat", "at": randf_range(0.9, 5.4), "bend": 1.0, "side": []}
	j.merge(job, true)
	s = j
	Career.set_flag("repair", s)
	_set_up()


## Yours, off the list (see the top).
func own(job: Dictionary) -> void:
	if busy or not s.is_empty() or world.bike.damage == null:
		return
	var j := {"step": "", "used": 1 if job["job"] == "flat" else 0, "bike": -1, "thorn": job["job"] == "flat" and randf() < 0.6,
		"at": randf_range(0.9, 5.4), "bend": 1.0, "side": [], "own": true, "wheel": "r", "cost": 0}
	j.merge(job, true)
	s = j
	if not str(s["job"]) in ["flat", "true"]:
		fix = load(CareerFix.FILE % s["job"]).new()
		fix.r = self
		fix.wheel = str(s["wheel"])
		add_child(fix)
	start()


## A customer's, off the list (CareerWork): it pays.
func hire(job: Dictionary) -> void:
	if busy or not s.is_empty() or Career.instance == null:
		return
	world.foot._note_t = 0.0                    # (what you got for the last one)
	s = {"step": "", "used": 1 if job["job"] == "flat" else 0, "thorn": job["job"] == "flat" and randf() < 0.6,
		"at": randf_range(0.9, 5.4), "bend": 1.0, "side": [], "hire": true, "cost": 0, "work": job,
		"job": str(job["job"]), "bike": int(job["bike"]), "wheel": str(job["wheel"])}
	if not str(s["job"]) in ["flat", "true"]:
		fix = load(CareerFix.FILE % s["job"]).new()
		fix.r = self
		fix.wheel = str(s["wheel"])
		add_child(fix)
	start()


func _hired() -> bool:
	return bool(s.get("hire", false))


## The bike that's being worked on: yours, or theirs (a CareerTheirs answers to the same names).
func up() -> Variant:
	return theirs if theirs else world.bike


func _own() -> bool:                   # (it's something of yours off the list)
	return bool(s.get("own", false))


func _front() -> bool:
	return str(s.get("wheel", "r")) == "f"


## Nothing on it any more (the story's gone on).
func drop() -> void:
	if not busy and not (Career.flag("repair", {}) as Dictionary).is_empty():
		_clear()
		Career.set_flag("repair", {})


## How far along: "" before you've started.
func step() -> String:
	return str(s.get("step", ""))


# ------------------------------------------------------------------ what's where

func _yours() -> bool:
	return int(s.get("bike", -1)) < 0


func _set_up() -> void:
	var job := str(s["job"])
	if not _yours() and job != "true":
		_clamp(int(s["bike"]))
	if job == "true" or not _yours():       # (yours goes back in the stand when you start on it)
		_bench_up()
	var use := {"at": shop.transform * (Vector3(AXLE.x, 1.0, 1.9) if job == "true" or _wheel.visible else STAND * Vector3(1, 0, 1) + Vector3(0.1, 1.0, 0.3)),
		"label": LABEL[job], "use": "stand", "near": 1.9, "when": _can_start, "first": 2.5}
	world.foot.remove_thing("stand")
	world.add_use(use)
	if not world.foot.used.is_connected(_on_used):
		world.foot.used.connect(_on_used)


func _bench_up() -> void:
	if str(s["job"]) == "true":
		_wheel_on_bench()
	elif str(s["job"]) == "flat" and not step() in ["", "off", "back"]:
		_wheel_on_bench()
		_show_step()


## Yours has to be in here: push it in and let go of it near the stand.
func _can_start() -> bool:
	if busy or _ending or s.is_empty() or world.busy():
		return false
	return not _yours() or _bike != null or (shop.transform.affine_inverse() * world.bike.global_position).distance_to(STAND * Vector3(1, 0, 1)) < 3.2


func _on_used(what: String) -> void:
	if what == "stand" and _can_start():
		start()


static func _post(id: String) -> Vector2:
	return POST.get(id, POST["v10"])


## A customer's, in the jaw.
func _clamp(model: int) -> void:
	_bike = Bike.visual_copy(model)
	add_child(_bike)
	var p := _post(str(Bike.MODELS[model]["id"]))
	_bike.position += STAND - Vector3(0, p.x, p.y)
	for mi: MeshInstance3D in _bike.find_children("*", "MeshInstance3D", true, false):
		mi.visibility_range_end = 40.0
	_hub = _in(_bike.get_node("Swingarm/RearWheel").global_position)
	_measure()
	if str(s["job"]) == "hanger":
		_find_mech()


func _clamp_theirs() -> void:
	if world.people and world.people.has_method("aside"):
		world.people.aside()
	theirs = CareerTheirs.create(s["work"])
	add_child(theirs)
	var p := _post(str(Bike.MODELS[theirs.model]["id"]))
	theirs.position = STAND - Vector3(0, p.x, p.y)
	_bike = theirs
	_hub = _in(_rear().global_position)
	_measure()


func _clamp_yours() -> void:
	var b := world.bike
	_bike = b
	world.foot.pushing = false
	world.foot.bike_held = true
	var p := _post(str(Bike.MODELS[b.model]["id"]))
	b.steer = 0.0
	b._ip_steer = 0.0
	b.global_transform = shop.transform * Transform3D(Basis(), STAND - Vector3(0, p.x, p.y))
	b.reset_physics_interpolation()
	_hub = _in(_rear().global_position)
	_measure()


func _measure() -> void:
	# (the farthest any of it gets from the axle: a box would grow as the wheel turns)
	_tyre_r = 0.0
	for mi: MeshInstance3D in _rear().find_children("*", "MeshInstance3D", true, false):
		var x := _x().affine_inverse() * mi.global_transform
		for q in mi.mesh.get_surface_count():
			var v: PackedVector3Array = mi.mesh.surface_get_arrays(q)[Mesh.ARRAY_VERTEX]
			for i in range(0, v.size(), maxi(v.size() / 400, 1)):
				var d := x * v[i] - _hub
				_tyre_r = maxf(_tyre_r, Vector2(d.y, d.z).length())


## A hand round the back tyre, `a` up from its rear (radians).
func _on_tyre(i: int, a: float) -> Transform3D:
	var out := Vector3(0, sin(a), cos(a))
	return CareerHands.on_bar(i, "grip", _hub + out * (_tyre_r - 0.012), Vector3(0, cos(a), -sin(a)), Vector3(0.9 if i == 0 else -0.9, 0, 0) - out * 0.5, -out)


func _in(p: Vector3) -> Vector3:
	return _x().affine_inverse() * p


## Where it's all laid out: the shop. (Out on the trail, wherever the bike is: career_pack_hands.gd.)
func _x() -> Transform3D:
	return shop.global_transform


func _rear() -> Node3D:
	if theirs:
		return theirs._front_spin if _front() else theirs._rear_spin
	if _bike != world.bike:
		return _bike.get_node("Swingarm/RearWheel")
	return world.bike._front_spin if _front() else world.bike._rear_spin


func _wheels_back() -> void:
	world.bike._rear_spin.visible = true
	world.bike._front_spin.visible = true


## The derailleur's parts hung from a pivot at the hanger's bolt, so they swing in together.
func _find_mech() -> void:
	_mech = Node3D.new()
	add_child(_mech)
	_mech.position = _hub + Vector3(0.050, -0.012, 0.004)
	for mi: MeshInstance3D in _bike.find_children("*Derailleur*", "MeshInstance3D", true, false):
		mi.reparent(_mech)
	for mi: MeshInstance3D in _bike.get_node("Swingarm").find_children("*M_Chain_*", "MeshInstance3D", true, false):
		if _chain == null:
			_chain = Node3D.new()
			_bike.add_child(_chain)
			_chain.global_position = shop.global_transform * (_hub + Vector3(0.04, -0.06, -0.42))
		mi.reparent(_chain)
	_show_bend()


func _wheel_on_bench() -> void:
	if (_own() or _hired()) and world.people and world.people.has_method("aside"):
		world.people.aside()                    # (Evan's at his truing stand: he makes room)
	_wheel.visible = true
	shop._wheel.visible = false
	if str(s["job"]) == "true":
		var sv: Array = s["side"]
		if sv.is_empty():                       # where somebody landed it
			var by := 1.0
			var at := [[4.0, 0.0062], [12.5, -0.0050], [19.0, 0.0038]]
			if _own() or _hired():                  # (as far out as it's bent)
				by = _bent_now()
				at = at.slice(0, 2 if by < 0.35 else 3)
				by = lerpf(0.7, 1.5, by)
			for i in CareerWheel.N:
				var v := 0.0
				for k: Array in at:
					var d := absf(wrapf(i - k[0], -12.0, 12.0))
					v += k[1] * by * exp(-d * d / 5.0)
				sv.append(v)
			s["side"] = sv
		s["out"] = float(s.get("out", 0.0))
		for i in CareerWheel.N:
			_wheel.side[i] = sv[i]
		_wheel.set_air(1.0)
		_wheel.show_now()
		if s["out"] <= 0.0:
			s["out"] = _wheel.worst()
	if str(s["job"]) == "true" and not _own():
		pass                                    # (theirs came in without the bike)
	elif _yours() or int(s["bike"]) >= 0:
		_rear().visible = false
	_pads.visible = str(s["job"]) == "true"


func _bent_now() -> float:
	if _hired():
		return float((s["work"] as Dictionary).get("bad", 0.6))
	return clampf(absf(float(world.bike.damage.s["rim_" + str(s["wheel"])])), 0.0, 1.0)


## The wheel as it is at this step (after a load).
func _show_step() -> void:
	var off := step() in ["tube", "feel", "in", "on"]
	for i in CareerWheel.N:
		_wheel.open[i] = 1.0 if off else 0.0
	_wheel.tube.visible = step() in ["bead", "tube", "on", "air"]
	_wheel.pull_tube(0.0)
	_wheel.set_air(0.0)
	_tube_b.visible = step() in ["feel", "in", "on", "air", "back"]
	_shard.visible = bool(s["thorn"]) and off
	_put_shard()
	_pump.visible = true
	_wheel.show_now()


func _put_shard() -> void:
	_shard.position = AXLE + CareerWheel.dir(float(s["at"])) * 0.349 + Vector3(0, 0, -0.004)
	_shard.basis = Basis(Vector3.BACK, float(s["at"]))


func _clear() -> void:
	world.foot.remove_thing("stand")
	if _bike and _bike != world.bike:
		_bike.queue_free()
	elif _bike:
		_wheels_back()
		world.foot.bike_held = false
	if fix:
		fix.queue_free()
	fix = null
	if _mech:
		_mech.queue_free()
	_mech = null
	_chain = null
	_bike = null
	theirs = null
	s = {}
	for n: Node3D in [_wheel, _tube_b, _shard, _lever, _pads, _key, _gauge]:
		n.visible = false
	for i in CareerWheel.N:
		_wheel.side[i] = 0.0
		_wheel.open[i] = 0.0
	_wheel.show_now()
	if shop._wheel:
		shop._wheel.visible = true


# ------------------------------------------------------------------ starting, leaving, finishing

func start() -> void:
	if busy or s.is_empty():
		return
	busy = true
	GarageLook.home_bike(world.bike)
	world.foot.locked = true
	world.foot.hands_taken = true
	var w := world.foot.walker
	_eye = _in(w.cam.global_position)               # (from where you're looking now, over to the job)
	_look = _in(w.cam.global_position - w.cam.global_basis.z)
	_cam.fov = w.cam.fov
	_view = [_eye, _look, _cam.fov]
	if _hired():
		await _dip(func() -> void:
			if str(s["job"]) == "true":
				_wheel_on_bench()
			else:
				_clamp_theirs()
			if fix:
				fix.begin())
	elif _yours() and _bike == null and (_own() or str(s["job"]) != "true"):
		await _dip(func() -> void:
			_clamp_yours()
			if fix:
				fix.begin()
			elif not _own():
				_bench_up())
	if fix:
		s["step"] = "fix"
	elif step() == "":
		s["step"] = "off" if _own() else {"flat": "off", "hanger": "bend", "true": "true"}[str(s["job"])]
	_need_up = true
	_hold = 0.0
	_fresh()
	w.first_person = true
	_cam.make_current()
	_ui.visible = true
	_place_you()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if DisplayServer.get_name() != "headless" and not w.touch else Input.mouse_mode


func leave() -> void:
	if not busy:
		return
	busy = false
	_ui.visible = false
	_creak(0.0)
	_lever.visible = false
	_key.visible = false
	_gauge.visible = false
	var w := world.foot.walker
	w.holding = [null, null]
	w.stoop = 0.0
	w.cam.make_current()
	world.foot.locked = false
	world.foot.hands_taken = false
	if _own() or _hired():
		_put_down()
		return
	if not s.is_empty():
		if str(s["job"]) == "true":
			s["side"] = Array(_wheel.side)
		_set_up_use()
		if Career.instance:
			Career.instance.save()


## You stepped away from your own: it's back on its wheels. (Theirs: back with the others.)
func _put_down() -> void:
	if _own() and str(s["job"]) == "true" and float(s.get("out", 0.0)) > 0.0:       # what you've done of it is done
		var d := world.bike.damage
		var k := "rim_" + str(s["wheel"])
		d.s[k] = float(d.s[k]) * clampf(_wheel.worst() / float(s["out"]), 0.0, 1.0)
	if fix:
		fix.away()
	await _dip(func() -> void:
		if _own() or _hired():
			_on_its_wheels()
			_clear())
	if Career.instance:
		Career.instance.save()


func _on_its_wheels() -> void:
	var b := world.bike
	if _bike != b:
		return
	_wheels_back()
	var at := shop.transform * Vector3(0.9, 0, -2.6)
	b.global_transform = Transform3D(shop.global_basis, at + Vector3.UP * world.foot._stand_y)
	world.foot._yaw = CareerFoot._yaw_of(-b.global_basis.z)
	world.foot._stand(CareerFoot.LEAN)
	b.reset_physics_interpolation()
	world.foot.bike_held = false
	_bike = null


func _set_up_use() -> void:
	for t in world.foot.things:
		if t["use"] == "stand":
			t["at"] = shop.transform * (Vector3(AXLE.x, 1.0, 1.9) if _wheel.visible else STAND * Vector3(1, 0, 1) + Vector3(0.1, 1.0, 0.3))


## The tire on yours was seen to while you weren't at it (Evan put a new one on, or a tube in): that's the
## flat fixed. Once you're standing in the shop with nothing else going on, it's back on its wheels.
func _seen_to(dt: float) -> void:
	var d := world.bike.damage
	if _ending or _own() or s.get("job", "") != "flat" or not _yours() or d == null or str(d.s["tire_r"]) == "flat" \
			or not world.foot.active or world.opening() or world.panel_open() or not _in_here(world.where()):
		_sound_t = 0.0
		return
	_sound_t += dt
	if _sound_t < 0.6:
		return
	_ending = true
	s["used"] = 1                               # (he put the tube in with it)
	var f := world.foot                         # (under what he's just told you he put on)
	f.note((f._note.text + "\n" if f._note_t > 0.0 else "") + "Your back tire's fixed. No need for the stand.", 6.0)
	await _finish()
	_ending = false
	_sound_t = 0.0


func _in_here(p: Vector3) -> bool:
	return _in(p).distance_to(STAND * Vector3(1, 0, 1)) < 6.0


## A CareerFix is through.
func fixed() -> void:
	if step() == "fix":
		s["step"] = "done"
		_finish()


func _finish() -> void:
	var job := str(s["job"])
	var used := int(s["used"])
	var yours := _yours()
	var b := world.bike
	var mine := _own()
	var work: Dictionary = s.get("work", {})
	var spoiled := fix != null and fix.spoiled or job == "flat" and used > 1
	if fix:
		fix.finish()
	elif yours and b.damage:
		b.damage.fix({"flat": "tire_", "true": "rim_"}[job] + str(s.get("wheel", "r")) if job != "hanger" else "hanger")
	if mine and int(s["cost"]) > 0:
		Career.instance.earn(-int(s["cost"]) * maxi(used, 1), "Evan's shop: %s" % str(s.get("for", "parts")))
	await get_tree().create_timer(0.5).timeout
	await _dip(func() -> void:
		if yours:                               # back on its wheels, by the stand
			_on_its_wheels()
		_clear())
	s = {}
	leave()
	if not work.is_empty():
		var got := CareerWork.done(work, spoiled)
		world.foot.note(("$%d. What broke came out of your pay." if spoiled else "$%d from Evan. There's more waiting.") % got, 5.0)
		Career.event("job_done", {"job": job, "pay": got})
		done.emit(job, used)
		Career.instance.save()
		return
	if mine:
		Career.event("part_repaired", {"job": job})
		done.emit(job, used)
		if Career.instance:
			Career.instance.save()
		return
	Career.set_flag("repair", {})
	done.emit(job, used)
	Career.event("repaired", {"job": job, "used": used})


## Black for a moment while something heavy moves.
func _dip(what: Callable) -> void:
	_busy_t = 1.0
	_fade.get_parent().visible = true
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.18)
	await tw.finished
	what.call()
	await get_tree().create_timer(0.12).timeout
	tw = create_tween()
	tw.tween_property(_fade, "color:a", 0.0, 0.25)
	_busy_t = 0.0


## Your feet and your eyes for this step.
func _place_you() -> void:
	var w := world.foot.walker
	var at := Vector3.ZERO
	var face := Vector3(0, 0, 1)
	match step():
		"fix":
			var p := fix.place()
			at = p[0]
			face = p[1]
			_view = [p[2], p[3], p[4]]
		"off", "back":
			at = Vector3(_hub.x + 0.74, 0, _hub.z + 0.14)
			face = Vector3(-1, 0, 0)
			_view = [Vector3(_hub.x + 0.56, 1.63, _hub.z + 0.16), _hub + Vector3(0, -0.02, 0), 60.0]
		"bend":
			at = Vector3(_hub.x + 0.20, 0, _hub.z + 0.78)
			face = Vector3(0, 0, -1)
			_view = [_hub + Vector3(0.30, 0.34, 0.50), _hub + Vector3(0.03, -0.07, 0.02), 46.0]
		"air":
			at = Vector3(AXLE.x + 0.20, 0, 1.10)
			_view = [Vector3(AXLE.x + 0.24, 1.64, 1.40), Vector3(AXLE.x + 0.12, 0.76, 1.84), 70.0]
		"true":
			at = Vector3(AXLE.x + 0.10, 0, 1.47)
			_view = [Vector3(AXLE.x + 0.13, 1.79, 1.72), AXLE + Vector3(0.0, 0.17, -0.02), 60.0]
		_:
			at = Vector3(AXLE.x, 0, 1.42)
			_view = [Vector3(AXLE.x, 1.66, 1.50), AXLE + Vector3(0, -0.02, 0), 60.0]
	var x := _x()
	w.place(Transform3D(Basis.looking_at(x.basis * face), x * at + Vector3.UP * 0.02))
	w.stoop = {"bend": 0.34, "off": 0.20, "back": 0.20, "air": 0.26}.get(step(), 0.16)
	if fix:
		w.stoop = float(fix.place()[5])


func _go(to: String) -> void:
	s["step"] = to
	_hold = 0.0
	_fresh()
	_need_up = true
	_place_you()
	if Career.instance:
		Career.instance.save()


# ------------------------------------------------------------------ what your hand does

func _fresh() -> void:
	_drag = 0.0
	_drag_y = 0.0
	_mx = 0.0
	_my = 0.0
	_h = -1.0
	_rod = 0.0
	_been = []


## A ratchet: to the right it turns, to the left the handle comes round again. How much further through
## that's got it, when it takes so many strokes.
func swing(strokes: float) -> float:
	_drag = 0.0
	var was := _h
	_h = clampf(_h + _mx, -1.0, 1.0)
	if int((_h + 1.0) * 4.0) != int((was + 1.0) * 4.0):
		_play("ratchet", randf_range(0.95, 1.05) * (1.0 if _h > was else 1.7))
	return maxf(_h - was, 0.0) * 0.5 / strokes


## Pulled toward you (dir 1) or pushed away (-1): how much further through.
func haul(dir: float, far := 3.0) -> float:
	return maxf(_my * dir, 0.0) / far


## Up and down: the handle follows your hand. How far down it went (1 a whole stroke).
func pump() -> float:
	var was := _rod
	_rod = clampf(_rod + _my * 0.75, 0.0, 1.0)
	return maxf(_rod - was, 0.0)


func moving() -> bool:
	return absf(_mx) > 0.0004


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	if _bike != null and _bike == world.bike and not world.foot.active:      # (main put you on it somewhere else)
		_wheels_back()
		world.foot.bike_held = false
		_bike = null
		_wheel.visible = false
		_tube_b.visible = false
		_shard.visible = false
		shop._wheel.visible = true
	if not busy:
		_seen_to(dt)
		return
	if not world.foot.active:
		leave()
		return
	var act := _act()
	if not act:
		_need_up = false
	var on := act and not _need_up and _busy_t <= 0.0
	var turn := _turn(dt) if _busy_t <= 0.0 else 0.0
	_mx = turn * dt * 4.2 + clampf(_drag * 0.0065, -0.5, 0.5) if _busy_t <= 0.0 else 0.0
	_my = _lift() * dt * 4.2 + clampf(_drag_y * 0.0065, -0.5, 0.5) if _busy_t <= 0.0 else 0.0
	_drag_y = 0.0
	_hand_t += dt
	match step():
		"off", "back": _axle()
		"bead": _bead(turn, dt)
		"tube": _tube(dt)
		"feel": _feel(on, turn, dt)
		"in": _tube_in(turn, dt)
		"on": _tyre_on(turn, dt)
		"air": _air(dt)
		"bend": _bend(turn, dt)
		"true": _true(turn, dt)
		"fix": fix.tick(on, dt)
	if not busy:
		return
	_words()
	var k := 1.0 - exp(-7.0 * dt)
	_eye = _eye.lerp(_view[0], k)
	_look = _look.lerp(_view[1], k)
	_cam.fov = lerpf(_cam.fov, _view[2], k)
	var x := _x()
	_cam.look_at_from_position(x * _eye, x * _look)
	_wheel.rotation.z = _spin


## The axle, out or in, on a ratchet.
func _axle() -> void:
	if _busy_t > 0.0:
		return
	var out := step() == "off"
	_hold += swing(4.0)
	var at := _hub + Vector3(0.075 + (0.05 * _hold if out else 0.05 * (1.0 - _hold)), 0, 0)
	var r := CareerHands.hold(1, "pinch", at, Vector3(-1, -0.05, 0.1), Basis(Vector3.RIGHT, 1.0 * _h) * Vector3.DOWN)
	var e := -1.0 if _front() else 1.0              # (the open side of the wheel: away from the frame)
	var l := CareerHands.on_bar(0, "grip", _hub + Vector3(0.01, 0.02, e * (_tyre_r - 0.012)), Vector3.UP, Vector3(-1, 0, 0.1), Vector3(0, 0, -e))
	_hands(l, "grip", "hold_wheel", r, "pinch", "axle")
	if _hold < 1.0:
		return
	_play("clunk")
	if out:
		_need_up = true
		_hold = 0.0
		var truing := str(s["job"]) == "true"
		await _dip(func() -> void:
			if truing:
				s["step"] = "true"
				_wheel_on_bench()
				_go("true")
				return
			s["step"] = "bead"
			_wheel_on_bench()
			_show_step()
			_go("bead"))
	else:
		_hold = 0.0
		s["step"] = "done"
		_finish()


## Where your hand is round the tyre, and which hand that is.
func _round(turn: float, speed: float, dt: float) -> void:
	_a = wrapf(_a + turn * speed * dt + _drag_turn(), -PI, PI)
	var right := sin(_a)
	if right > 0.25:
		_side = 1
	elif right < -0.25:
		_side = 0


func _seg_near(k: int) -> float:
	return absf(wrapf(TAU * k / CareerWheel.N - _a, -PI, PI))


func _count(open: bool) -> int:
	var n := 0
	for v in _wheel.open:
		n += 1 if (v >= 1.0) == open and (open or v <= 0.0) else 0
	return n


## The near side of the tyre off over the rim: a lever under it, and round.
func _bead(turn: float, dt: float) -> void:
	var on := moving()
	_round(turn, 1.25, dt)
	if on:
		for k in CareerWheel.N:
			if _seg_near(k) < 0.20 and _wheel.open[k] < 1.0:
				var was := _wheel.open[k]
				_wheel.open[k] = minf(was + dt * 5.0, 1.0)
				if was < 0.5 and _wheel.open[k] >= 0.5:
					_play("pop", randf_range(0.85, 1.15))
		_wheel.show_now()
	_tyre_hands(on, true)
	if _count(true) == CareerWheel.N:
		_lever.visible = false
		_go("tube")


func _tube(dt: float) -> void:
	var by := haul(1.0)
	if by > 0.0 and _hold <= 0.0:
		_play("rubber", 0.9)
	_hold = clampf(_hold + (by if by > 0.0 else -dt * 0.3), 0.0, 1.0)
	_wheel.pull_tube(smoothstep(0.0, 1.0, _hold))
	var z := -0.05 - 0.09 * _hold
	_hands(_pinch(0, -1.0, 0.315, z), "pinch", "tube_l", _pinch(1, 1.0, 0.315, z), "pinch", "tube_r")
	if _hold >= 1.0:
		_play("flop")
		_wheel.tube.visible = false
		_tube_b.visible = true
		_shard.visible = bool(s["thorn"])
		_put_shard()
		_found = false
		_a = wrapf(float(s["at"]) + PI, -PI, PI)      # (the far side of it from what did it)
		_go("feel")


## It's gone flat on you once, and what did it is still in there.
func _again() -> bool:
	return bool(s["thorn"]) and int(s["used"]) > 1


## Round the inside with your fingers. What did it stops them.
func _feel(on: bool, turn: float, dt: float) -> void:
	_stuck = maxf(_stuck - dt, 0.0)
	var was := _a
	if _stuck <= 0.0 and not (_again() and _found):
		_round(turn, 1.35, dt)
	else:
		_drag = 0.0
	var at := float(s["at"])
	var here := absf(wrapf(_a - at, -PI, PI)) < 0.13
	if bool(s["thorn"]) and not _found:
		var d0 := wrapf(was - at, -PI, PI)
		var d1 := wrapf(_a - at, -PI, PI)
		if absf(d1) < 1.0 and (absf(d1) < 0.03 or signf(d0) != signf(d1)):
			_a = at
			_found = true
			_stuck = 0.55
			_play("snick")
			_rumble(0.7, 0.12)
	elif absf(wrapf(_a - at, -PI, PI)) > 0.5:
		_found = false                          # (go by it again and it catches you again)
	if absf(_a - was) > 0.0005:
		_scuff()
	var back := 0.030 * clampf(_stuck / 0.55, 0.0, 1.0)           # you flinch
	var p := AXLE + CareerWheel.dir(_a) * (0.335 - back) + Vector3(0, 0, -0.020 - back)
	var h := CareerHands.hold(_side, "flat", p, CareerWheel.dir(_a) * 0.9 + Vector3(0, 0, 0.75), -CareerWheel.dir(_a) * 0.6 + Vector3(0, 0, 0.8))
	_two(h, "flat", "feel%d" % _side)
	if bool(s["thorn"]) and _found and here:
		_hold += haul(1.0, 1.6)
		if _hold >= 1.0:
			s["thorn"] = false
			_shard.visible = false
			_play("tink")
			_hold = 0.0
			_need_up = true
		return
	_hold = 0.0
	if on and not _again():                     # (not another one on top of it)
		_wheel.tube.visible = true
		_wheel.pull_tube(1.0)
		_play("rubber", 1.1)
		_go("in")


## Tucked in with your thumb, all the way round.
func _tube_in(turn: float, dt: float) -> void:
	if _been.size() != CareerWheel.N:
		_been.resize(CareerWheel.N)
		_been.fill(false)
	_round(turn, 2.1, dt)
	for k in CareerWheel.N:
		if moving() and _seg_near(k) < 0.24 and not _been[k]:
			_been[k] = true
			if k % 3 == 0:
				_play("rubber", randf_range(1.1, 1.3))
	_hold = _been.count(true) / float(CareerWheel.N)
	_wheel.pull_tube(1.0 - smoothstep(0.0, 1.0, _hold))
	_tyre_hands(moving(), false)
	if _hold >= 1.0:
		_play("flop", 1.2)
		_shard.visible = false
		_a = PI
		_go("on")


## Back over the rim with your thumbs. The last of it's tight.
func _tyre_on(turn: float, dt: float) -> void:
	var on := moving()
	var left := CareerWheel.N - _count(false)
	var tight := false                            # (your thumbs can't slide on past a bit that's still off)
	for k in CareerWheel.N:
		tight = tight or left <= 4 and _seg_near(k) < 0.20 and _wheel.open[k] > 0.0
	_round(turn, 0.26 if tight else 1.25, dt)
	if on:
		for k in CareerWheel.N:
			if _seg_near(k) < 0.20 and _wheel.open[k] > 0.0:
				var was := _wheel.open[k]
				_wheel.open[k] = maxf(was - dt * (1.1 if left <= 4 else 4.5), 0.0)
				if left <= 4 and _snd_ready("squeak", 0.35):
					_play("squeak", randf_range(0.9, 1.1))
				if was >= 0.5 and _wheel.open[k] < 0.5:
					_play("pop", 0.72 if left <= 2 else randf_range(1.05, 1.3))
		_wheel.show_now()
	_tyre_hands(on, false)
	if left == 0:
		_play("pop", 0.6)
		_psi = 0.0
		_go("air")


## The pump's handle goes where your hand does; what goes down goes in.
func _air(dt: float) -> void:
	var by := pump() if not _hiss else 0.0
	if by > 0.0:
		_psi += by * lerpf(5.0, 3.6, _psi / FULL)
		if _rod > 0.12 and _snd_ready("pump", 0.45):
			_play("pump", lerpf(0.85, 1.25, _psi / FULL))
	if bool(s["thorn"]) and _psi > 9.0 and not _hiss:         # what did it is still in there
		_hiss = true
		_play("leak")
	if _hiss:
		_psi = maxf(_psi - dt * 6.5, 0.0)
	_wheel.set_air(clampf(_psi / FULL, 0.0, 1.0))
	_pump_rod.position.y = 0.30 * (1.0 - _rod)
	_needle.rotation.z = lerpf(2.2, -2.2, clampf(_psi / 40.0, 0.0, 1.0)) + (0.05 * randf() if by > 0.0 else 0.0)
	var g := _pump.position + Vector3(0, 0.72 + _pump_rod.position.y, 0)
	_hands(CareerHands.on_bar(0, "grip", g + Vector3(0.10, 0, 0), Vector3.RIGHT, Vector3(0.1, -0.5, 1), Vector3.DOWN), "grip", "pump_l",
		CareerHands.on_bar(1, "grip", g + Vector3(-0.10, 0, 0), Vector3.RIGHT, Vector3(-0.1, -0.5, 1), Vector3.DOWN), "grip", "pump_r")
	if _hiss and _psi <= 0.0:                   # a tube wasted: off it comes again
		_hiss = false
		s["used"] = mini(int(s["used"]) + 1, 2)
		world.foot.note("Flat again. Whatever did it is still in the tire.", 5.0)
		s["step"] = "bead"
		_show_step()
		_go("bead")
	elif _psi >= FULL and _busy_t <= 0.0:
		_play("knock")
		_busy_t = 1.0
		await get_tree().create_timer(0.35).timeout
		await _dip(func() -> void:
			s["step"] = "back"
			_psi = 0.0
			_wheel.visible = false
			_tube_b.visible = false
			shop._wheel.visible = true
			_rear().visible = true
			_go("back"))


## Ease it back out. It gives a little at a time; lean on it and it lets go for good.
func _bend(turn: float, dt: float) -> void:
	if step() != "bend":
		return
	if s.get("snapped", false):                  # another off the shelf: bolt it on
		_hold += swing(4.0)
		var bolt := _mech.position + Vector3(0.02, 0, 0)
		_hands(_mech_hand(0), "relax", "steady", CareerHands.hold(1, "pinch", bolt + Vector3(0.02, 0, 0), Vector3(-1, 0, -0.4), Basis(Vector3.RIGHT, 1.0 * _h) * Vector3.DOWN), "pinch", "bolt")
		if _hold >= 1.0:
			_play("clunk")
			s["snapped"] = false
			s["bend"] = 0.0
			_mech.visible = true
			_bent_right()
		return
	var want := clampf(turn + _drag * 0.02, -1.0, 1.0) if absf(turn) > 0.05 or absf(_drag) > 0.5 else 0.0
	_drag = 0.0
	# (a key's either down or not: the pull builds while you hold it, so a tap is a gentle one)
	var rate := 0.75 if absf(want) > absf(_pull) and signf(want) == signf(_pull) or _pull == 0.0 else 3.0
	_pull = move_toward(_pull, want, dt * rate)
	var f := absf(_pull)
	var bend := float(s["bend"])
	if f > 0.40:
		bend -= signf(_pull) * (f - 0.40) * 0.42 * dt
	_strain = clampf(_strain + (f - 0.72) * dt * (1.9 if f > 0.72 else 1.1), 0.0, 1.0)
	_creak(smoothstep(0.38, 0.95, f) + _strain * 0.6)
	_rumble_now(_strain * 0.5)
	s["bend"] = clampf(bend, -0.6, 1.2)
	_show_bend()
	_hands(_on_tyre(0, 0.55), "grip", "steady_l",
		_mech_hand(1), "grip", "mech")
	if _strain >= 1.0:
		_play("snap")
		_rumble(1.0, 0.25)
		_creak(0.0)
		_strain = 0.0
		_pull = 0.0
		s["snapped"] = true
		s["used"] = int(s["used"]) + 1
		_mech.visible = false
		_gauge.visible = false
		_hold = 0.0
		_fresh()
	elif f < 0.05 and absf(float(s["bend"])) < 0.045:
		_bent_right()


func _bent_right() -> void:
	s["bend"] = 0.0
	_show_bend()
	s["step"] = "done"
	_finish()


func _show_bend() -> void:
	var b := float(s["bend"])
	if _mech:
		_mech.rotation = Vector3(0, -0.16 * b, -0.42 * b - 0.05 * _pull)
	if _chain:                                    # the chain goes over with it, from the rings back
		_chain.rotation.y = -sin(0.42 * b + 0.05 * _pull) * 0.10 / 0.40
	_gauge.visible = busy and step() == "bend" and not bool(s.get("snapped", false))
	if _mech:
		_gauge.position = _mech.position
		_gauge.basis = Basis(Vector3.BACK, -0.42 * b - 0.05 * _pull)


func _mech_hand(i: int) -> Transform3D:
	var p := _mech.transform * Vector3(0.012, -0.085, 0.02)
	return CareerHands.on_bar(i, "grip", p, _mech.basis * Vector3(0, 1, 0.1), Vector3(-0.35, 0.05, -1), Vector3(-1, 0, 0))


## The places that still rub: [the numbers round the wheel at the middle of each].
func rubs() -> Array[int]:
	var out: Array[int] = []
	var n := CareerWheel.N
	for i in n:
		var v := absf(_wheel.side[i])
		if v >= TRUE and v >= absf(_wheel.side[(i + 1) % n]) and v > absf(_wheel.side[(i + n - 1) % n]):
			out.append(i)
	return out


## How far to roll it (rad) till the nearest place that rubs is at the pads. INF: nothing does.
func _to_rub() -> float:
	var best := INF
	for i in rubs():
		var d := wrapf(PADS - TAU * i / CareerWheel.N - _spin, -PI, PI)
		if absf(d) < absf(best):
			best = d
	return best


## That whole bend in the rim comes over together as you turn it, by so much at its middle: never past true.
func _pull_over(mid: int, by: float) -> void:
	var n := CareerWheel.N
	var v := _wheel.side[mid]
	if absf(v) < 0.0001:
		return
	var k := maxf(absf(v) - by, 0.0) / absf(v)
	_wheel.side[mid] = v * k
	for way: int in [1, -1]:
		for j in range(1, n / 2):
			var i := posmod(mid + way * j, n)
			if signf(_wheel.side[i]) != signf(v):
				break
			_wheel.side[i] *= k
	_wheel.show_now()


## The rim between the pads: spin it, it stops where it rubs, and a few quarter turns on the nipple there.
func _true(turn: float, dt: float) -> void:
	var pushed := absf(_mx) > 0.003 and absf(_mx) > absf(_my) * 1.3      # (a mouse never comes straight down)
	if not pushed:
		_drag = 0.0
	_spin_v += (turn * 5.5 * dt) + _drag * 0.02
	_drag = 0.0
	_spin_v = clampf(_spin_v, -7.0, 7.0) * exp(-(0.35 if absf(turn) > 0.05 else 1.1) * dt)
	if absf(turn) < 0.05 and absf(_spin_v) < 0.12:
		_spin_v = move_toward(_spin_v, 0.0, dt * 0.25)
	var to := _to_rub()
	var there := absf(to) < 0.05
	if absf(to) < 9.0 and not pushed and absf(_spin_v) < 1.6:
		_spin_v = move_toward(_spin_v, clampf(to * 6.0, -1.8, 1.8), dt * 16.0)
	_spin = wrapf(_spin + _spin_v * dt, -PI, PI)
	var here := PADS - _spin
	var off := _wheel.side_at(here)
	var rub := absf(off) >= TRUE
	if rub and not _tick_was and absf(_spin_v) > 0.15:
		_play("rub", lerpf(0.85, 1.3, clampf(absf(_spin_v) / 7.0, 0.0, 1.0)))
	_tick_was = rub
	var pulling := there and absf(_spin_v) < 0.3 and not pushed
	if pulling:
		var by := pump()
		if by > 0.0:
			if _rod > 0.2 and _snd_ready("spoke", 0.35):
				_play("spoke", randf_range(0.94, 1.06) * (1.0 + absf(off) * 30.0))
			_pull_over(roundi(fposmod(here, TAU) / TAU * CareerWheel.N) % CareerWheel.N, 0.0024 * by)
			if absf(_to_rub()) > 0.3:               # (that place is done)
				_play("tink")
	else:
		_rod = 0.0
	var at := AXLE + CareerWheel.dir(-0.10) * 0.262 + Vector3(0, 0, -0.012)
	_key.visible = pulling
	if pulling:
		_key.position = at + Vector3(0, 0, -0.012)
		_key.basis = Basis(Vector3.UP, lerpf(-0.7, 0.8, _rod))
		_hands(_rest(0), "flat", "rest", CareerHands.hold(1, "pinch", at + Vector3(0, 0, -0.030), Vector3(0.15, 0.25, 1), Basis(Vector3.UP, lerpf(-0.5, 0.6, _rod)) * Vector3(1, 0, 0)), "pinch", "nipple")
	else:
		var a := 1.25 + clampf(_spin_v * 0.05, -0.25, 0.25)
		var push := absf(turn) > 0.05
		_hands(_rest(0), "flat", "rest", CareerHands.on_bar(1, "grip" if push else "relax", AXLE + CareerWheel.dir(a) * (0.345 if push else 0.40) + Vector3(0, 0, 0.0 if push else -0.05),
			Vector3(cos(a), sin(a), 0), Vector3(-0.2, 0, 1), -CareerWheel.dir(a)), "grip" if push else "relax", "spin" if push else "wait")
	if rubs().is_empty() and _busy_t <= 0.0:                       # it goes round once more by itself: not a sound
		_spin_v = move_toward(_spin_v, 4.5, dt * 9.0)
		_turned += absf(_spin_v) * dt
		if _turned > TAU:
			_turned = 0.0
			if _own():
				_play("tink")
				await _dip(func() -> void:
					s["step"] = "back"
					_wheel.visible = false
					_pads.visible = false
					_key.visible = false
					shop._wheel.visible = true
					_rear().visible = true
					_go("back"))
				return
			s["step"] = "done"
			_finish()
	elif not rubs().is_empty():
		_turned = 0.0


# ------------------------------------------------------------------ hands

func _hands(l: Transform3D, ls: String, lk: String, r: Transform3D, rs: String, rk: String) -> void:
	var x := _x()
	world.foot.walker.holding = [[x * l, ls, lk, 0.28], [x * r, rs, rk, 0.28]]


func _rest(i: int) -> Transform3D:
	var o := 0.30 if i == 0 else -0.30        # (you face +z: your left is +x)
	return CareerHands.hold(i, "flat", Vector3(AXLE.x + o, CareerEvan.TOP, 1.90), Vector3(-o * 0.6, 0, 1), Vector3.DOWN)


## Fingertips on the tube at one side of the wheel (s: +1 your right).
func _pinch(i: int, sgn: float, r: float, z: float) -> Transform3D:
	var a := sgn * 1.05
	return CareerHands.hold(i, "pinch", AXLE + CareerWheel.dir(a) * r + Vector3(0, 0, z), Vector3(0, 0.15, 1) - CareerWheel.dir(a) * 0.2, -CareerWheel.dir(a))


## The hand that's working, and the other one holding the wheel still.
func _two(h: Transform3D, shape: String, key: String) -> void:
	var o := 1 - _side
	var a := 2.0 if o == 1 else -2.0
	var g := CareerHands.on_bar(o, "grip", AXLE + CareerWheel.dir(a) * 0.350, Vector3(cos(a), sin(a), 0), Vector3(0.2 if o == 0 else -0.2, 0.1, 1), -CareerWheel.dir(a))
	if o == 0:
		_hands(g, "grip", "still0", h, shape, key)
	else:
		_hands(h, shape, key, g, "grip", "still1")


func _tyre_hands(on: bool, lever: bool) -> void:
	var out := CareerWheel.dir(_a)
	var dig := 0.018 if on else 0.0
	var p := AXLE + out * (0.300 - (0.0 if lever else -0.012)) + Vector3(0, 0, -0.050 + dig)
	_lever.visible = lever
	if lever:                                   # its tip under the bead, the rest of it in your hand
		var tilt := 0.95 if on else 0.35
		var d := (Vector3(0, 0, -1) * cos(tilt) - out * sin(tilt)).normalized()
		var tip := AXLE + out * 0.302 + Vector3(0, 0, -0.018)
		_lever.transform = Transform3D(Basis(out.cross(d).normalized(), out.cross(d).normalized().cross(d).normalized() * -1.0, d).orthonormalized(), tip)
		p = tip + d * 0.075
		_two(CareerHands.on_bar(_side, "grip", p, d, Vector3(0, 0, 1) + out * 0.8, out), "grip", "lever%d" % _side)
	else:
		_two(CareerHands.hold(_side, "flat", p + out * 0.02, out * 0.55 + Vector3(0, 0, 0.8), Vector3(0, 0, 0.7) - out * 0.8), "flat", "thumb%d" % _side)


# ------------------------------------------------------------------ what you press

func _act() -> bool:
	if Input.is_physical_key_pressed(KEY_E) or _touch or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		return not get_tree().paused
	for d in _pads_in():
		if Input.is_joy_button_pressed(d, JOY_BUTTON_X):
			return true
	return false


func _pads_in() -> Array[int]:
	var a := Input.get_connected_joypads()
	return a if not a.is_empty() else [0] as Array[int]


## -1 .. 1, right is clockwise.
func _turn(_dt: float) -> float:
	var v := 0.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		v += 1.0
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		v -= 1.0
	for d in _pads_in():
		var x := Input.get_joy_axis(d, JOY_AXIS_LEFT_X)
		if absf(x) > 0.18:
			v += signf(x) * (absf(x) - 0.18) / 0.82
	return clampf(v, -1.0, 1.0)


## The same up and down: + is toward you (S, the stick back, the mouse down).
func _lift() -> float:
	var v := 0.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		v += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		v -= 1.0
	for d in _pads_in():
		var y := Input.get_joy_axis(d, JOY_AXIS_LEFT_Y)
		if absf(y) > 0.18:
			v += signf(y) * (absf(y) - 0.18) / 0.82
	return clampf(v, -1.0, 1.0)


func _drag_turn() -> float:
	var v := clampf(_drag * 0.0032, -0.12, 0.12)
	_drag = 0.0
	return v


func _input(e: InputEvent) -> void:
	if not busy or get_tree().paused or world.panel_open():
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_drag += (e as InputEventMouseMotion).screen_relative.x
		_drag_y += (e as InputEventMouseMotion).screen_relative.y
	elif e is InputEventScreenDrag:
		_drag += (e as InputEventScreenDrag).relative.x
		_drag_y += (e as InputEventScreenDrag).relative.y
	var off: bool = e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_F \
		or e is InputEventJoypadButton and e.pressed and (e as InputEventJoypadButton).button_index == JOY_BUTTON_B
	if off and _busy_t <= 0.0 and step() != "done":
		leave()
		get_viewport().set_input_as_handled()


## What there is to do now: [[how, what it does], ...]. How: "act" the button; "swing" back and forth;
## "round" the wheel; "pull" toward you, "push" away; "pump" up and down; "ease" gently one way.
func wants() -> Array:
	match step():
		"off": return [["swing", "Undo the axle"]]
		"bead": return [["round", "Lever the tire off, all the way round"]]
		"tube": return [["pull", "Pull the tube out"]]
		"feel":
			if bool(s["thorn"]) and _found and absf(wrapf(_a - float(s["at"]), -PI, PI)) < 0.13:
				return [["pull", "Pull it out"]] + ([] if _again() else [["round", "Around"]])
			if _again():
				return [["round", "Feel all the way round for what did it"]]
			return [["round", "Feel inside the tire for what did it"], ["act", "Put a new tube in"]]
		"in": return [["round", "Tuck it in, all the way round"]]
		"on": return [["round", "Push the tire back on, all the way round"]]
		"air": return [] if _hiss else [["pump", "Pump"]]
		"back": return [["swing", "Tighten the axle"]]
		"bend": return [["swing", "Bolt on a new one"]] if bool(s.get("snapped", false)) else [["ease", "Ease it out"]]
		"true":
			var left := rubs().size()
			return [] if left == 0 else [["pump", "Tighten the spoke"], ["round", "Spin it: it rubs in one place" if left == 1 else "Spin it: it rubs in %d places" % left]]
		"fix": return fix.words()
	return []


static func _chip_for(how: String, pad: bool, touch: bool) -> String:
	if how == "act":
		return "Tap" if touch else Pad.glyphs("X") if pad else "E"
	if touch:
		return "Drag"
	if pad:
		return "Left stick"
	return {"swing": "A D", "round": "A D", "ease": "A D", "pull": "S", "push": "W", "pump": "S W"}[how]


func _words() -> void:
	var pad := Pad.using_pad
	var t := world.foot.walker.touch
	var rows := wants()
	for i in 4:
		var c: Array = _chips[i]
		var on := i < rows.size() or i == 3 and step() != "done"
		if on and i < 3:
			(c[0] as Label).text = _chip_for(rows[i][0], pad, t)
			(c[1] as Label).text = rows[i][1]
		elif on:
			(c[0] as Label).text = Pad.glyphs("B") if pad else "F"
			(c[1] as Label).text = "Step away"
		(c[0].get_parent() as Control).visible = on
		(c[1] as Label).visible = on
	_ui.visible = _busy_t <= 0.0 and not get_tree().paused and not world.main.hud.is_menu_open()


# ------------------------------------------------------------------ building it

func _build() -> void:
	_cam = Camera3D.new()
	_cam.near = 0.05
	_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_cam.set_cull_mask_value(20, false)
	add_child(_cam)
	_wheel = CareerWheel.new()
	_wheel.position = AXLE
	add_child(_wheel)
	var steel := Color("#8b9092")
	# ---- the tube that came out, in a heap on the bench
	_tube_b = Node3D.new()
	_tube_b.position = Vector3(AXLE.x + 0.62, CareerEvan.TOP, 2.05)
	add_child(_tube_b)
	var k := CareerKit.new()
	var last := Vector3.INF
	for i in 61:
		var a := TAU * i / 60.0
		var p := Vector3(cos(a) * (0.15 + 0.035 * sin(a * 3.0)), 0.014 + 0.012 * absf(sin(a * 2.5)), sin(a) * (0.085 + 0.02 * cos(a * 2.0)))
		if last != Vector3.INF:
			k.rod("in_paint", Color("#1a1a1c"), last, p, 0.013, 8)
		last = p
	k.rod("in_paint", steel, Vector3(0.12, 0.02, 0.0), Vector3(0.09, 0.03, -0.035), 0.003, 6)
	k.finish(_tube_b, "Heap", Transform3D.IDENTITY, 30.0)
	# ---- a torn edge of a can, standing out of the tread
	_shard = Node3D.new()
	add_child(_shard)
	k = CareerKit.new()
	for q: Array in [[0.0, 0.010, "#b9bec0"], [0.004, 0.0065, "#a8392e"]]:
		k.tri("in_paint", Color(q[2]), Vector3(-0.005 + q[0], 0.004, 0.0), Vector3(0.006 + q[0], 0.004, 0.001), Vector3(0.001 + q[0], -float(q[1]), -0.002))
		k.tri("in_paint", Color(q[2]), Vector3(0.006 + q[0], 0.004, 0.001), Vector3(-0.005 + q[0], 0.004, 0.0), Vector3(0.001 + q[0], -float(q[1]), -0.002))
	k.finish(_shard, "Tin", Transform3D.IDENTITY, 10.0)
	# ---- a tyre lever (its tip at the origin, along +z)
	_lever = Node3D.new()
	add_child(_lever)
	k = CareerKit.new()
	k.bar("in_paint", Color("#2f63a8"), Vector3(0, 0, 0.060), Vector3(0.013, 0.006, 0.115))
	k.bar("in_paint", Color("#2f63a8"), Vector3(0, -0.003, 0.004), Vector3(0.015, 0.004, 0.012), Basis(Vector3.RIGHT, 0.5))
	k.finish(_lever, "Lever", Transform3D.IDENTITY, 10.0)
	# ---- a floor pump by the bench, its gauge up top
	_pump = Node3D.new()
	_pump.position = Vector3(AXLE.x + 0.18, 0, 1.62)
	add_child(_pump)
	k = CareerKit.new()
	k.bar("in_paint", Color("#22252a"), Vector3(0, 0.012, 0), Vector3(0.26, 0.024, 0.09))
	k.rod("in_paint", Color("#a33a2a"), Vector3(0, 0.02, 0), Vector3(0, 0.62, 0), 0.019, 16)
	k.rod("in_paint", Color("#22252a"), Vector3(0, 0.62, 0), Vector3(0, 0.65, 0), 0.024, 16)
	k.rod("in_paint", Color("#22252a"), Vector3(0, 0.60, 0.030), Vector3(0, 0.625, 0.050), 0.046, 24)
	k.rod("in_paint", Color("#ece9df"), Vector3(0, 0.625, 0.050), Vector3(0, 0.6262, 0.051), 0.040, 24)
	last = Vector3(0.0, 0.05, 0.03)
	for i in 24:                                   # the hose, up to the valve
		var u := (i + 1) / 24.0
		var p := Vector3(-0.16 * u + 0.14 * sin(u * PI), lerpf(0.05, 1.03, u * u), lerpf(0.03, 0.56, u) - 0.10 * sin(u * PI))
		k.rod("in_paint", Color("#161719"), last, p, 0.0055, 6)
		last = p
	k.finish(_pump, "Pump", Transform3D.IDENTITY, 40.0)
	_pump_rod = Node3D.new()
	_pump.add_child(_pump_rod)
	k = CareerKit.new()
	k.rod("in_paint", steel, Vector3(0, 0.34, 0), Vector3(0, 0.72, 0), 0.006, 8)
	k.rod("in_oak", Color("#7a5a3c"), Vector3(-0.15, 0.72, 0), Vector3(0.15, 0.72, 0), 0.0155, 12)
	k.finish(_pump_rod, "Rod", Transform3D.IDENTITY, 40.0)
	var dial := Node3D.new()                       # (its face up, tipped toward you)
	dial.transform = Transform3D(Basis(Vector3.RIGHT, 0.0), Vector3(0, 0.6275, 0.0515))
	dial.basis = Basis(Quaternion(Vector3.BACK, Vector3(0, 0.78, 0.63).normalized()))
	_pump.add_child(dial)
	_needle = Node3D.new()
	dial.add_child(_needle)
	k = CareerKit.new()
	k.bar("in_paint", Color("#b8322a"), Vector3(0, 0.012, 0.001), Vector3(0.0028, 0.034, 0.001))
	k.finish(_needle, "Needle", Transform3D.IDENTITY, 10.0)
	k = CareerKit.new()
	for i in 9:
		var a := lerpf(2.2, -2.2, i / 8.0)
		k.bar("in_paint", Color("#1b1c1e") if i != 5 else Color("#b8322a"), Vector3(-sin(a), cos(a), 0) * 0.034 + Vector3(0, 0, 0.0006), Vector3(0.002, 0.008, 0.0006), Basis(Vector3.BACK, a))
	k.finish(dial, "Marks", Transform3D.IDENTITY, 10.0)
	# ---- the truing stand's pads, either side of the rim at the top
	_pads = Node3D.new()
	_pads.position = AXLE + CareerWheel.dir(PADS) * 0.285
	add_child(_pads)
	k = CareerKit.new()
	for z: float in [-1.0, 1.0]:
		k.rod("in_paint", steel, Vector3(0, 0, z * 0.0172), Vector3(0, 0, z * 0.030), 0.0065, 12)
		k.rod("in_paint", Color("#2a3c63"), Vector3(0, 0, z * 0.030), Vector3(0, 0, z * 0.052), 0.0045, 8)
		k.rod("in_paint", Color("#2a3c63"), Vector3(0, 0, z * 0.050), Vector3(0.0, -0.10, z * 0.062), 0.007, 8)
		k.rod("in_paint", Color("#2a3c63"), Vector3(0.0, -0.10, z * 0.062), Vector3(0, -0.29, z * 0.074), 0.009, 8)
	k.finish(_pads, "Pads", Transform3D.IDENTITY, 30.0)
	# ---- a spoke key
	_key = Node3D.new()
	add_child(_key)
	k = CareerKit.new()
	k.rod("in_paint", Color("#b8322a"), Vector3(0, -0.003, 0), Vector3(0, 0.003, 0), 0.0135, 18)
	k.bar("in_paint", steel, Vector3(0, 0, 0.010), Vector3(0.006, 0.006, 0.010))
	k.finish(_key, "SpokeKey", Transform3D.IDENTITY, 10.0)
	# ---- the hanger gauge: a rod from the hanger's bolt to the rim. Straight, it just clears it all the way
	_gauge = Node3D.new()
	add_child(_gauge)
	k = CareerKit.new()
	k.rod("in_paint", Color("#1c1d1f"), Vector3(-0.004, 0, 0), Vector3(0.040, 0, 0), 0.010, 14)
	k.rod("in_paint", steel, Vector3(0.026, 0, 0), Vector3(0.026, -0.205, 0.235), 0.0055, 10)
	k.rod("in_paint", Color("#b8322a"), Vector3(0.026, -0.197, 0.226), Vector3(-0.030, -0.197, 0.226), 0.0035, 8)
	k.finish(_gauge, "Gauge", Transform3D.IDENTITY, 20.0)
	for n: Node3D in [_wheel, _tube_b, _shard, _lever, _pads, _key, _gauge, _pump]:
		n.visible = false
	_make_sounds()


func _build_ui() -> void:
	var l := CanvasLayer.new()
	l.layer = 55
	l.visible = false
	add_child(l)
	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.02, 0.02, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.add_child(_fade)
	_ui = CanvasLayer.new()
	_ui.layer = 6
	_ui.visible = false
	add_child(_ui)
	_hint_btn = Button.new()
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		_hint_btn.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	_hint_btn.focus_mode = Control.FOCUS_NONE
	_hint_btn.anchor_left = 0.5
	_hint_btn.anchor_right = 0.5
	_hint_btn.anchor_top = 1.0
	_hint_btn.anchor_bottom = 1.0
	_hint_btn.offset_left = -420
	_hint_btn.offset_right = 420
	_hint_btn.offset_top = -120
	_hint_btn.offset_bottom = -70
	_hint_btn.button_down.connect(func() -> void: _touch = true)
	_hint_btn.button_up.connect(func() -> void: _touch = false)
	_ui.add_child(_hint_btn)
	var row := HBoxContainer.new()
	row.theme = UiStyle.theme()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_btn.add_child(row)
	for i in 4:
		var chip := UiStyle.chip("E")
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(chip)
		var t := UiStyle.shadow(UiStyle.label("", 20))
		row.add_child(t)
		_chips.append([chip.find_children("*", "Label", true, false)[0], t])


# ------------------------------------------------------------------ sounds

func _play(id: String, pitch := 1.0) -> void:
	var p: AudioStreamPlayer3D = _snd[id]
	p.position = fix.where() if fix else _hub if step() in ["off", "back", "bend"] else AXLE + CareerWheel.dir(_a) * 0.3
	p.pitch_scale = pitch
	p.play()


func _snd_ready(id: String, gap: float) -> bool:
	var now := _hand_t
	if now - float(_snd_t.get(id, -9.0)) < gap:
		return false
	_snd_t[id] = now
	return true


## Fingers along the inside of the casing.
func _scuff() -> void:
	if _snd_ready("scuff", 0.16):
		_play("scuff", randf_range(0.85, 1.15))


func _creak(k: float) -> void:
	var p: AudioStreamPlayer3D = _snd["creak"]
	if k > 0.05 and _snd_ready("creak", lerpf(0.42, 0.10, clampf(k, 0.0, 1.0))):
		p.position = _hub
		p.volume_db = lerpf(-22.0, 0.0, clampf(k, 0.0, 1.0))
		p.pitch_scale = lerpf(0.8, 1.5, clampf(k - 0.3, 0.0, 1.0)) * randf_range(0.93, 1.07)
		p.play()


func _rumble(k: float, secs: float) -> void:
	if Pad.using_pad:
		Input.start_joy_vibration(0, k * 0.6, k, secs)


func _rumble_now(k: float) -> void:
	if k > 0.02:
		_rumble(k, 0.08)


func _make_sounds() -> void:
	var db := {"ratchet": -8.0, "clunk": -2.0, "pop": -3.0, "rubber": -8.0, "flop": -6.0, "snick": -4.0, "tink": -5.0, "scuff": -20.0,
		"squeak": -13.0, "pump": -5.0, "leak": 0.0, "knock": -4.0, "creak": -10.0, "snap": 2.0, "rub": -7.0, "spoke": -9.0}
	for id: String in db:
		var p := AudioStreamPlayer3D.new()
		p.stream = _sound(id)
		p.volume_db = db[id]
		p.unit_size = 2.5
		p.max_distance = 18.0
		add_child(p)
		_snd[id] = p


## Each one made here from what it is: a ring (metal), filtered noise (air, rubber), or both.
static func _sound(id: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(id)
	var secs: float = {"ratchet": 0.07, "clunk": 0.22, "pop": 0.16, "rubber": 0.42, "flop": 0.30, "snick": 0.10, "tink": 0.60, "scuff": 0.14,
		"squeak": 0.22, "pump": 0.62, "leak": 1.5, "knock": 0.22, "creak": 0.13, "snap": 0.55, "rub": 0.10, "spoke": 0.45}[id]
	var f := PackedFloat32Array()
	var lo := 0.0
	var mid := 0.0
	var ph := 0.0
	for i in int(secs * 32000.0):
		var t := i / 32000.0
		var w := rng.randf_range(-1.0, 1.0)
		var v := 0.0
		match id:
			"ratchet":
				lo += (w - lo) * 0.55
				v = (lo * 0.5 + 0.5 * sin(TAU * 2350.0 * t) + 0.25 * sin(TAU * 3910.0 * t)) * exp(-t * 95.0)
			"clunk":
				lo += (w - lo) * 0.12
				v = (sin(TAU * 185.0 * t) * 0.6 + lo * 1.1 + 0.18 * sin(TAU * 1240.0 * t) * exp(-t * 30.0)) * exp(-t * 26.0)
			"pop":                              # a bead letting go of the rim: a thump and a slap of rubber
				lo += (w - lo) * 0.16
				ph += TAU * lerpf(240.0, 105.0, minf(t / 0.05, 1.0)) / 32000.0
				v = (sin(ph) * 0.75 + lo * 1.0) * exp(-t * 34.0) * smoothstep(0.0, 0.0015, t)
			"rubber", "flop":
				lo += (w - lo) * (0.10 if id == "flop" else 0.22)
				mid += (lo - mid) * 0.02
				var e := exp(-t * 14.0) + 0.5 * exp(-absf(t - 0.13) * 60.0) if id == "flop" else sin(PI * t / secs) * (0.55 + 0.45 * sin(TAU * 23.0 * t))
				v = (lo - mid) * 2.0 * e
			"snick":
				lo += (w - lo) * 0.7
				v = (lo * 0.7 + 0.5 * sin(TAU * 4200.0 * t)) * exp(-t * 60.0)
			"tink":                             # a bit of tin in a tin dish
				for h: Array in [[0.0, 1.0], [0.085, 0.5], [0.14, 0.3]]:
					var u: float = t - h[0]
					if u >= 0.0:
						v += float(h[1]) * (0.4 * sin(TAU * 5230.0 * u) + 0.3 * sin(TAU * 7480.0 * u) + 0.2 * sin(TAU * 3120.0 * u)) * exp(-u * 26.0)
			"scuff":
				lo += (w - lo) * 0.3
				mid += (lo - mid) * 0.05
				v = (lo - mid) * 1.6 * sin(PI * t / secs)
			"squeak":
				ph += TAU * (610.0 + 170.0 * sin(TAU * 7.0 * t) + 420.0 * t) / 32000.0
				v = (0.5 * sin(ph) + 0.25 * sin(2.0 * ph) + 0.15 * w) * sin(PI * t / secs) * 0.7
			"pump":                             # down with it: air through a hose, then the valve; up: a sigh
				lo += (w - lo) * lerpf(0.18, 0.40, minf(t / 0.3, 1.0))
				mid += (lo - mid) * 0.04
				var e := smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.24, 0.31, t)) + 0.28 * smoothstep(0.33, 0.40, t) * (1.0 - smoothstep(0.48, 0.60, t))
				v = (lo - mid) * 1.7 * e + 0.5 * sin(TAU * 140.0 * t) * exp(-absf(t - 0.30) * 90.0)
			"leak":
				lo += (w - lo) * 0.62
				mid += (lo - mid) * lerpf(0.22, 0.42, minf(t, 1.0))
				v = (lo - mid) * 0.85 * smoothstep(0.0, 0.003, t) * exp(-t * 1.8) * (0.85 + 0.15 * sin(TAU * 31.0 * t))
			"knock":                            # a knuckle on a hard tyre
				ph += TAU * lerpf(330.0, 215.0, minf(t / 0.03, 1.0)) / 32000.0
				for h: float in [0.0, 0.11]:
					if t >= h:
						v += sin(ph) * exp(-(t - h) * 48.0) * 0.8
			"creak":                            # metal giving: a stick-slip buzz
				ph += TAU * (330.0 + 90.0 * sin(TAU * 19.0 * t)) / 32000.0
				v = (signf(sin(ph)) * 0.22 + 0.35 * sin(ph * 2.7) + 0.2 * w) * sin(PI * t / secs)
			"snap":
				lo += (w - lo) * 0.8
				v = lo * exp(-t * 120.0) + (0.5 * sin(TAU * 1720.0 * t) + 0.35 * sin(TAU * 2890.0 * t) + 0.2 * sin(TAU * 640.0 * t)) * exp(-t * 13.0) * 0.6
			"rub":
				lo += (w - lo) * 0.45
				v = (lo * 0.8 + 0.3 * sin(TAU * 980.0 * t)) * sin(PI * t / secs) * exp(-t * 14.0)
			"spoke":                            # a nipple turning a quarter, then the spoke's own note
				var u := maxf(t - 0.05, 0.0)
				ph += TAU * 520.0 / 32000.0
				v = 0.35 * signf(sin(TAU * 74.0 * t)) * w * exp(-t * 30.0) + 0.4 * (sin(TAU * 415.0 * u) + 0.4 * sin(TAU * 830.0 * u)) * exp(-u * 11.0) * smoothstep(0.0, 0.004, u)
		f.append(clampf(v, -1.0, 1.0) * 0.8 * minf((secs - t) / 0.004, 1.0))
	return CareerWorld._wav(f)
