class_name BikeDamage
extends Node3D
## What riding does to the bike, and what a broken bike rides like (career chapter 2 on;
## career/chapter2_notes.md "Mechanics"). Off, `bike.damage` is null and nothing here is asked:
## chapter 1, the open world, races and online are exactly as they were.
##
## `s` is the state, the story's flag "bike" (saved with it), read and written by Evan's stand too:
##   tire_f, tire_r   "ok" / "flat"
##   rim_f, rim_r     0..1 out of true (1: folded)
##   bar              -1..1 bent, + pulls right
##   hanger           0..1 bent (chain skips from 0.25); 1: snapped, no drive
##   brake_f, brake_r 0..1 worn
##   spoke_f, spoke_r how many spokes are gone (0..2): the wheel's weaker, and wobbles
##   air_f, air_r     0..1 air in that brake: the lever comes back to the bar
## and by slot of CareerParts, for what's on it and what it's been through:
##   fit      part id (missing: the part it came with)
##   tired    0..1 worn, or how much of an aluminum part's life is gone
##   crack    0..1 how far through a crack is     heard   times it has creaked
##   bent     0..1 (frame, cranks, pedals; bars and rims have their own above)
##   broke    true: it's in two                   known   true: Evan has found the crack
##   straight times it's been straightened
## and `hurt` {"wrist": 0..1} the rider's own.
##
## What it's made of decides how it goes (_load):
##   aluminum   bends when it's overloaded, and every load takes some of its life; near the end of it
##              it cracks, and a crack grows
##   carbon     never bends and never tires. A hit that's too hard cracks it inside, where nothing shows;
##              it creaks, faintly, and one day an ordinary landing goes through it
##   steel      heavy; it bends, and it can always be bent back
## Nothing snaps without having creaked first, and nothing snaps rolling along: it takes a landing, a
## crash or a hard stroke on the pedals.
## It's a child of the bike, so its sounds come from where they're made.
## The bike asks for the numbers under "what the bike asks"; they're worked out once a tick here.
##
## Nothing on the screen says any of it: you hear it and feel it.

signal damaged(part: String, how: String)

const BOOKS := ["fit", "tired", "crack", "heard", "bent", "broke", "known", "straight"]
## m/s into the ground that a stock aluminum one just takes, and how much of it reaches it [front, rear wheel]
const LIMIT := {"bar": [8.8, 1.0, 0.75], "frame": [9.4, 0.92, 1.0], "cranks": [9.4, 0.7, 1.0], "pedals": [9.0, 0.8, 1.0]}
const RIM_LIMIT := 8.6
const TIRES_OUT := 0.030           # of an aluminum part's life that a load right at its limit takes
const WARN := 4.0                  # times you hear one before it can go
const CREAK := 0.12                # a crack this far through is heard
## m that wears a stock one out: rolled, or pedalled flat out
const LIFE := {"tire_f": 34000.0, "tire_r": 26000.0, "headset": 45000.0, "grips": 60000.0, "hubs": 60000.0,
	"chain": 24000.0, "cassette": 60000.0, "ring": 48000.0, "bb": 26000.0}
const SPENT := 0.6                 # worn this far you notice
signal hit(wheel: int, speed: float, poor: float)          # every landing, broken or not (tests)

const PARTS := {"tire_f": "ok", "tire_r": "ok", "rim_f": 0.0, "rim_r": 0.0, "bar": 0.0, "hanger": 0.0, "brake_f": 0.0, "brake_r": 0.0,
	"spoke_f": 0, "spoke_r": 0, "spin_f": 0.0, "spin_r": 0.0,     # (spin: how near the next spoke is to going)
	"air_f": 0.0, "air_r": 0.0,
	"tube_f": 0.0, "tube_r": 0.0}          # (tube: how far through its life the poor landings have brought it; at 1 it's flat)
const NAMES := ["r", "f"]          # the bike's wheels: 0 rear, 1 front

const SAFE := 5.6                  # m/s into the ground a wheel takes for nothing (a clean landing is 2.5 to 4)
const PINCH := 8.3                 # ... that pinches the tube against the rim
const BikeLanding := preload("res://scripts/bike_landing.gd")      # what a landing costs
const SKIP := 0.25                 # a hanger bent this much skips under power
const SPONGY := 0.25               # this much air and you notice
const SPOKE := 0.12                # of what it takes to break a spoke, from the worst of the poor landings
const SPOKE_OUT := 0.10            # out of true, for each one gone
const PAD_LIFE := 5200.0           # m of full braking that wears a set of pads out

# ---- what the bike asks (0 rear, 1 front)
var grip := [1.0, 1.0]
var drag := [1.0, 1.0]
var sink := [0.0, 0.0]             # m the hub sits lower: no air in it
var brake := [1.0, 1.0]
var drive := 1.0
var pull := 0.0                    # steer the bars give by themselves (-1..1 of the stick)
var arms := 1.0                    # how hard he can pull up
var damp := [1.0, 1.0]             # shock, fork: x its damping

var bike: Bike
var s := {}
var hurt := {}
var said: Array = []               # [part, how] in the order it happened (tests)

var _v := Vector3.ZERO             # the bike's, a tick ago
var _p := Vector3.ZERO
var _air := 0.0
var _turn := [0.0, 0.0]            # how far round each wheel is
var _skip := 0.0                   # s the chain's jumping now
var _next_skip := 0.0
var _t := 0.0
var _hit_t := 0.0
var _x: Basis
var _clack: AudioStreamPlayer3D
var _rim: AudioStreamPlayer3D
var _flap: AudioStreamPlayer3D
var _hiss: AudioStreamPlayer3D
var _creak: AudioStreamPlayer3D
var _snap: AudioStreamPlayer3D
var _ping: AudioStreamPlayer3D
var _part := {}                    # slot -> what's fitted (CareerParts), read once
var _fitted_on := -1               # the bike model they were read for
var _heat := [0.0, 0.0]            # the brakes: 1 = hot enough to fade
var _shock_hot := 0.0
var _creak_t := 0.0                # s till it may creak again
var _stroke := 0                   # half turns of the cranks
var droop := 0.0                   # rad one end of the bars hangs (+ the right one): drawn, and where that hand is
var _spin_k := 1.0                 # heavy wheels are slow to get going


static func create(b: Bike, state: Dictionary, his: Dictionary) -> BikeDamage:
	var d := BikeDamage.new()
	d.name = "BikeDamage"
	d.bike = b
	d.s = state
	d.hurt = his
	d.s.merge(PARTS)
	for book: String in BOOKS:
		if not d.s.has(book):
			d.s[book] = {}
	d.hurt.merge({"wrist": 0.0})
	return d


func _ready() -> void:
	bike.damage = self
	bike.crashed.connect(_on_crash)
	_clack = _voice(CareerWorld._click(0.05, 1500.0, 0.8), -5.0)
	_rim = _voice(CareerWorld._click(0.09, 520.0, 0.9), -3.0)
	_flap = _voice(_thup(), -9.0)
	_hiss = _voice(_leak(), -2.0)
	_creak = _voice(_crk(), -14.0)
	_snap = _voice(_bang(), 3.0)
	_ping = _voice(_twang(), -4.0)
	refit()
	_work_out(0.0)


func _exit_tree() -> void:
	if bike and bike.damage == self:
		bike.damage = null
		bike.rider.droop = 0.0
		for p: Node3D in bike._pedals:
			p.visible = true
		_weigh(0.0, 0.0)
		bike.apply_paint(GarageLook.get_look())
		bike.rear_bend = 0.0
		bike.front_bend = 0.0


# ------------------------------------------------------------------ what's on it

func on(slot: String) -> Dictionary:
	return _part.get(slot, {})


func _k(slot: String, what: String, or_else := 1.0) -> float:
	return float((_part[slot] as Dictionary).get(what, or_else))


func _of(book: String, slot: String) -> float:
	return float((s[book] as Dictionary).get(slot, 0.0))


func is_broke(slot: String) -> bool:
	return bool((s["broke"] as Dictionary).get(slot, false))


func anything_broke() -> String:
	for slot: String in s["broke"]:
		if s["broke"][slot]:
			return slot
	return ""


## Put a part on ("": the kind it came with), new, or with some of its life gone already.
func fit(slot: String, id: String, tired := 0.0) -> void:
	if id == "":
		(s["fit"] as Dictionary).erase(slot)
	else:
		s["fit"][slot] = id
	for b: String in BOOKS:
		if b != "fit":
			(s[b] as Dictionary).erase(slot)
	if tired > 0.0:
		s["tired"][slot] = tired
	match slot:
		"bar": s["bar"] = 0.0
		"rim_f", "rim_r":
			s[slot] = 0.0
			s["tire_" + slot.right(1)] = "ok"      # (a tube goes in with it)
			s["spoke_" + slot.right(1)] = 0
		"spokes":
			s["spoke_f"] = 0
			s["spoke_r"] = 0
		"brakes":
			s["air_f"] = 0.0
			s["air_r"] = 0.0
		"tire_f", "tire_r": s[slot] = "ok"
		"inside":
			s["tire_f"] = "ok"
			s["tire_r"] = "ok"
		"mech":
			s["hanger"] = 0.0
			(s["straight"] as Dictionary).erase("hanger")
		"pads":
			s["brake_f"] = 0.0
			s["brake_r"] = 0.0
	refit()


## Riding a motorbike (Settings > Misc > Bike): it's not the bike the story's about, so nothing that's
## wrong with that one is wrong here, and nothing done to this one is kept.
func _spare() -> bool:
	return not bike.moto.is_empty()


func _stand_in() -> void:
	var wrist := float(hurt["wrist"])
	for wi in 2:
		grip[wi] = 1.0
		drag[wi] = 1.0
		sink[wi] = 0.0
		brake[wi] = 1.0 - 0.45 * wrist * wi
		damp[wi] = 1.0
	drive = 1.0
	pull = 0.0
	arms = 1.0 - 0.35 * wrist
	bike.rear_bend = 0.0
	bike.front_bend = 0.0
	_air = 0.0
	_skip = 0.0
	if droop != 0.0:
		droop = 0.0
		bike.rider.droop = 0.0
	bike.apply_paint(GarageLook.get_look())


## Read what's fitted again: what it weighs, how it looks, how its hub sounds.
func refit() -> void:
	_fitted_on = bike.model
	var kind: Dictionary = BikeCatalog.at(maxi(bike.model, 0) if not _spare() else 0)
	var kg := 0.0
	var wheels := 0.0
	_part.clear()
	for r: Array in CareerParts.SLOTS:
		var p := CareerParts.on(s, r[0], kind)
		_part[r[0]] = p
		kg += float(p["kg"])
		if r[0] in ["rim_f", "rim_r", "tire_f", "tire_r", "inside", "spokes"]:
			wheels += float(p["kg"])
	if _spare():
		_stand_in()
		return
	_weigh(kg, wheels)
	bike.apply_paint(GarageLook.get_look())
	_work_out(0.0)                             # (it may be standing still: nothing else would)


## Which hub you hear (FreehubSynth profile; RideAudio asks).
func hub(or_else: int) -> int:
	return int((_part["hubs"] as Dictionary).get("hub", or_else))


## A light bike comes up and round easier; light wheels most of all.
func _weigh(kg: float, wheels: float) -> void:
	var rig := bike.rig
	bike.h_bike_mass = float(rig.get("bike_mass", Bike.BIKE_MASS)) + kg
	bike.h_pop = float(rig.get("pop", 1.0)) * clampf(1.0 - 0.018 * kg, 0.9, 1.06)
	bike.h_lean_rate = float(rig.get("lean_rate", Bike.LEAN_IN_RATE)) * clampf(1.0 - 0.045 * wheels - 0.01 * kg, 0.88, 1.08)
	var air: Array = rig.get("air", [1.0, 1.0, 1.0])
	for k in 3:
		bike.h_air[k] = float(air[k]) * clampf(1.0 - 0.02 * kg - 0.04 * wheels, 0.86, 1.10)
	_spin_k = clampf(1.0 - 0.07 * wheels, 0.86, 1.08)
	if not bike.is_crashed:
		bike._set_rider_physics(true)
		bike._com_set = Vector3.INF


## What's left of a part's strength, x a stock one's.
func strength(slot: String) -> float:
	return _k(slot, "str") * (1.0 - 0.8 * _of("crack", slot)) * (1.0 - 0.22 * _of("tired", slot)) * pow(0.82, _of("straight", slot) if str(_part[slot]["mat"]) == CareerParts.ALLOY else 0.0)


## Something loads a part this hard (1: all a new stock one takes).
func _load(slot: String, x: float) -> void:
	if x < 0.25 or is_broke(slot):
		return
	var crack: Dictionary = s["crack"]
	var c := _of("crack", slot)
	if c >= CREAK:
		_creaks(slot, x)
		if x >= strength(slot):
			if _of("heard", slot) >= WARN:
				snap(slot)
				return
			c = minf(c, 0.9)                         # (you've to have heard it first)
	var of_it := x / (_k(slot, "str") * pow(0.82, _of("straight", slot)))
	match str(_part[slot]["mat"]):
		CareerParts.CARBON, CareerParts.PLASTIC:
			if of_it > 0.82:
				crack[slot] = clampf(c + 0.10 + (of_it - 0.82) * 1.1, 0.0, 0.92)
				if c < CREAK:
					_tell(slot, "cracked")
			elif c > 0.0 and of_it > 0.28:
				crack[slot] = minf(c + 0.11 * of_it * of_it, 0.92)
		CareerParts.ALLOY:
			var t := minf(_of("tired", slot) + TIRES_OUT * pow(of_it, 4.0), 1.0)
			s["tired"][slot] = t
			if of_it > 1.0 and not slot in ["bar", "rim_f", "rim_r"]:
				_bent(slot, (of_it - 1.0) * 1.1 + 0.05)
			if c > 0.0:
				crack[slot] = minf(c + 0.09 * of_it * of_it, 0.92)
			elif t > 0.72 and of_it > 0.45:
				crack[slot] = 0.14
				_tell(slot, "cracked")
		CareerParts.STEEL:
			if of_it > 1.05 and not slot in ["bar", "rim_f", "rim_r"]:
				_bent(slot, (of_it - 1.05) * 0.8 + 0.04)


func _bent(slot: String, by: float) -> void:
	s["bent"][slot] = clampf(_of("bent", slot) + by, 0.0, 1.0)
	_tell(slot, "bent")


## Bent back. Steel doesn't mind; aluminum takes it once, and isn't what it was.
func straighten(slot: String) -> void:
	s["straight"][slot] = _of("straight", slot) + 1.0
	(s["bent"] as Dictionary).erase(slot)
	if slot == "bar" or slot.begins_with("rim_"):
		s[slot] = 0.0
	_work_out(0.0)


func bend_of(slot: String) -> float:
	return absf(float(s[slot])) if slot == "bar" or slot.begins_with("rim_") else _of("bent", slot)


func can_straighten(slot: String) -> bool:
	var m := str(_part[slot]["mat"])
	return bend_of(slot) > 0.04 and not is_broke(slot) and (m == CareerParts.STEEL or m == CareerParts.ALLOY and _of("straight", slot) < 1.0)


## It goes.
func snap(slot: String) -> void:
	s["broke"][slot] = true
	_snap.position = _where(slot)
	_snap.pitch_scale = (0.8 if slot == "frame" else 1.25 if slot == "pedals" else 1.0) * randf_range(0.95, 1.05)
	_snap.play()
	if slot.begins_with("rim_"):
		s[slot] = 0.9
		s["tire_" + slot.right(1)] = "flat"
	_tell(slot, "snapped")
	var why: String = {"bar": "The bars snapped", "frame": "The frame snapped", "cranks": "The crank snapped", "pedals": "The pedal snapped",
		"rim_f": "The front rim broke", "rim_r": "The back rim broke"}[slot]
	# a foot with nothing under it only throws you if you were standing hard on it at speed
	if not bike.is_crashed and (not slot in ["cranks", "pedals"] or bike.speed > 4.0):
		bike._do_crash(why)


func _where(slot: String) -> Vector3:
	match slot:
		"bar": return bike.rig["grip"]
		"rim_f": return _hub(1)
		"rim_r": return _hub(0)
	return bike.rig["bb"]


## The only warning there is. Aluminum groans; carbon ticks, and you have to listen for it.
func _creaks(slot: String, x: float) -> void:
	if _creak_t > 0.0:
		return
	_creak_t = randf_range(0.35, 0.9)
	s["heard"][slot] = _of("heard", slot) + 1.0
	var faint := CareerParts.is_carbon(_part[slot])
	_creak.position = _where(slot)
	_creak.pitch_scale = (1.7 if faint else 0.92) * randf_range(0.93, 1.07)
	_creak.volume_db = (-17.0 if faint else -8.0) + 7.0 * minf(x, 1.0) + 5.0 * _of("crack", slot)
	_creak.play()


# ------------------------------------------------------------------ what happens to it

## The tube's gone: a can in the cane, a pinch.
func puncture(front: bool) -> void:
	var k: String = "tire_" + str(NAMES[int(front)])
	if s[k] == "flat":
		return
	s[k] = "flat"
	s["tube_" + str(NAMES[int(front)])] = 0.0
	_hiss.position = _hub(int(front))
	_hiss.play()
	_tell(k, "flat")


func _tell(part: String, how: String) -> void:
	said.append([part, how])
	if OS.get_cmdline_user_args().has("--damage"):
		print("BROKE %s %s, %s" % [part, how, s])
	damaged.emit(part, how)
	Career.event("part_damaged", {"part": part, "how": how})


func bend(part: String, by: float) -> void:
	if by <= 0.0:
		return
	var was := float(s[part])
	s[part] = clampf(was + by, -1.0, 1.0)
	if int(was * 5.0) != int(float(s[part]) * 5.0):      # (told in fifths, not every knock)
		_tell(part, "snapped" if part == "hanger" and float(s[part]) >= 1.0 else "bent")


## A spoke lets go: a ping, and the wheel's not quite round any more.
func break_spoke(front: bool) -> void:
	var n: String = NAMES[int(front)]
	s["spin_" + n] = 0.0
	if int(s["spoke_" + n]) >= 2 or is_broke("rim_" + n):
		return
	s["spoke_" + n] = int(s["spoke_" + n]) + 1
	_ping.position = _hub(int(front))
	_ping.play()
	_tell("spoke_" + n, "snapped")


func _strain_spokes(n: String, by: float) -> void:
	s["spin_" + n] = float(s["spin_" + n]) + by / _k("spokes", "rimsafe")
	if float(s["spin_" + n]) >= 1.0:
		break_spoke(n == "f")


## Air in a brake's hose: a hard knock on its lever, or the fluid boiling.
func let_air(front: bool, by: float) -> void:
	var k: String = "air_" + str(NAMES[int(front)])
	var was := float(s[k])
	s[k] = clampf(was + by, 0.0, 1.0)
	if was < SPONGY and float(s[k]) >= SPONGY:
		_tell(k, "spongy")


## How far out of true a wheel runs, the spokes it hasn't got and all.
func wobble(n: String) -> float:
	return minf(float(s["rim_" + n]) + SPOKE_OUT * int(s["spoke_" + n]), 1.0)


func fix(part: String) -> void:
	s[part] = PARTS[part]
	_work_out(0.0)
	Career.event("part_fixed", {"part": part})


## A landing goes through the whole bike.
func _jolt(wi: int, vn: float, cost: float) -> void:
	for slot: String in LIMIT:
		_load(slot, BikeLanding.strain(vn, cost, _of("crack", slot) > 0.0) * float(LIMIT[slot][2 - wi]))


## A wheel meets the ground this hard (m/s into it), and this poorly landed (0..1): BikeLanding says what it costs.
func _slam(wi: int, vn: float, poor: float) -> void:
	hit.emit(wi, vn, poor)
	var cost := BikeLanding.cost(vn, poor)
	if cost > 0.0 and OS.get_cmdline_user_args().has("--damage"):
		print("BROKE? wheel %d, %.1f m/s into it, %.2f poorly, costs %.2f, after %.2f s in the air at %s" % [wi, vn, poor, cost, _air, bike.global_position])
	_jolt(wi, vn, cost)
	if bike.is_crashed:                        # (something let go)
		return
	if is_broke("frame") and vn > 2.6:
		bike._do_crash("The frame folded")
		return
	var n: String = NAMES[wi]
	var rim := "rim_" + n
	var flat: bool = s["tire_" + n] == "flat"
	if cost > 0.0 or flat and vn > 2.0:        # (no air in it: you hear every one)
		_knock_rim(wi, vn)
	var x := BikeLanding.strain(vn, cost, _of("crack", rim) > 0.0)
	if flat:                                   # nothing between the rim and the ground
		_dent(rim, BikeLanding.RIM_FLAT * cost / _k(rim, "str"), x * 1.2)
		return
	var soft := _k("inside", "rimsafe") * _k("spokes", "rimsafe")
	_dent(rim, BikeLanding.RIM * cost * (1.0 + 0.25 * int(s["spoke_" + n])) / (_k(rim, "str") * soft), x / soft)
	_strain_spokes(n, SPOKE * cost)
	if bike.is_crashed or cost <= 0.0:
		return
	s["tube_" + n] = float(s["tube_" + n]) + BikeLanding.TUBE * cost / (_k("tire_" + n, "pinch") * _k("inside", "pinch"))
	if float(s["tube_" + n]) >= 1.0:
		puncture(wi == 1)


## Aluminum dents; carbon doesn't, until it does. x: the load, 1 what a stock aluminum one just takes.
func _dent(rim: String, by: float, x: float) -> void:
	if not CareerParts.is_carbon(_part[rim]):
		bend(rim, by)
	_load(rim, x)


func _knock_rim(wi: int, vn: float) -> void:
	_rim.position = _hub(wi) + Vector3(0, -0.3, 0)
	_rim.volume_db = lerpf(-12.0, 1.0, clampf(vn / 8.0, 0.0, 1.0))
	_rim.pitch_scale = randf_range(0.9, 1.08)
	_rim.play()


## What a crash does depends on how you went down.
func _on_crash(_why: String) -> void:
	if _spare():
		return
	var v := maxf(_v.length(), bike.linear_velocity.length())
	var hard := BikeLanding.crash(v)
	if hard <= 0.0:                            # (tipped over: scuffs)
		return
	var right := _x.x
	var nose := -_x.z
	if nose.y < -0.45:                         # over the bars: they and the front wheel take it
		bend_bar(BikeLanding.bends(0.35, hard))
		_knock_about({"bar": 0.62 + 0.75 * hard, "rim_f": 0.55 + 0.6 * hard, "frame": 0.45 + 0.5 * hard})
		_bash_rim("rim_f", BikeLanding.bends(0.30, hard))
		_strain_spokes("f", BikeLanding.bends(0.45, hard))
		sprain((0.95 if bool(on("pedals").get("clip", false)) else 0.8) * hard)
	elif right.y < -0.55:                      # down on the right: the side the derailleur's on
		if not bool(on("mech").get("bolted", false)):
			bend("hanger", BikeLanding.bends(0.50, hard) / _k("mech", "str"))
		let_air(false, BikeLanding.bends(0.32, hard))      # (each lever's on the side it's on: the back brake's on the right)
		bend_bar(BikeLanding.bends(0.12, hard))
		_knock_about({"pedals": 0.6 + 0.55 * hard, "cranks": 0.5 + 0.5 * hard, "bar": 0.4 + 0.4 * hard})
	elif right.y > 0.55:                       # on the left: bars and lever ends
		bend_bar(BikeLanding.bends(0.28, hard))
		let_air(true, BikeLanding.bends(0.32, hard))
		_knock_about({"pedals": 0.6 + 0.55 * hard, "bar": 0.55 + 0.55 * hard})
	else:                                      # still up when it stopped: straight into something
		_bash_rim("rim_f", BikeLanding.bends(0.22, hard))
		bend_bar(BikeLanding.bends(0.15, hard))
		_knock_about({"frame": 0.55 + 0.6 * hard, "rim_f": 0.5 + 0.55 * hard})


## What the crash loads, on top of what it bends. (He's off it already: nothing more to throw him.)
func _knock_about(what: Dictionary) -> void:
	for slot: String in what:
		_load(slot, float(what[slot]))


func _bash_rim(rim: String, by: float) -> void:
	if not CareerParts.is_carbon(_part[rim]):
		bend(rim, by / _k(rim, "str"))


## The bars turned in the crash: they pull whichever way they already did, else the way he fell.
func bend_bar(by: float) -> void:
	match str(_part["bar"]["mat"]):
		CareerParts.CARBON: return                     # (it doesn't: _knock_about cracks it)
		CareerParts.STEEL: by *= 0.4
	by /= _k("bar", "str")
	if by < 0.02:
		return
	var was := float(s["bar"])
	var to := signf(was) if was != 0.0 else (1.0 if _x.x.y < 0.0 else -1.0)
	s["bar"] = clampf(was + by * to, -1.0, 1.0)
	_tell("bar", "bent")


func sprain(by: float) -> void:
	if by < 0.25:
		return
	hurt["wrist"] = clampf(maxf(float(hurt["wrist"]), by), 0.0, 1.0)
	Career.event("hurt", {"what": "wrist", "how": hurt["wrist"]})


# ------------------------------------------------------------------ every tick

func _physics_process(dt: float) -> void:
	if bike.freeze:
		return
	if bike.model != _fitted_on:                        # (another bike from the Garage)
		refit()
		_v = bike.linear_velocity
		_x = bike.global_basis
		_air = 0.0
	if _spare():
		return
	_t += dt
	_creak_t = maxf(_creak_t - dt, 0.0)
	_hit_t = maxf(_hit_t - dt, 0.0)
	if bike.global_position.distance_to(_p) > 3.0:      # put somewhere else: that's not a fall
		_air = 0.0
		_hit_t = 0.4
	_p = bike.global_position
	if not bike.is_crashed:
		_watch_ground(dt)
		_roll(dt)
		_x = bike.global_basis
		_v = bike.linear_velocity
	_work_out(dt)


## Down from the air: which wheel, and how hard into the ground.
func _watch_ground(dt: float) -> void:
	var down: bool = bike.grounded[0] or bike.grounded[1]
	if not down:
		_air += dt
		return
	if _air > 0.12 and _hit_t <= 0.0:
		_hit_t = 0.25
		var vn := maxf(-_v.dot(bike.avg_normal), 0.0)
		var both: bool = bike.grounded[0] and bike.grounded[1]
		var nose := (-bike.global_basis.z).dot(bike.avg_normal)
		var poor := BikeLanding.poorly(_v, _x, bike.avg_normal)
		if both or absf(nose) < 0.06:          # both together: they share it
			_slam(0, vn * 0.9, poor)
			_slam(1, vn * 0.9, poor)
		else:                                  # one first takes most of it
			_slam(0 if nose > 0.0 else 1, vn * (1.0 + 0.12 * smoothstep(0.1, 0.4, absf(nose))), poor)
	_air = 0.0


func _roll(dt: float) -> void:
	for wi in 2:
		if not bike.grounded[wi]:
			continue
		var n: String = NAMES[wi]
		var gone := bike.speed * dt
		var was: float = _turn[wi]
		_turn[wi] = fposmod(was + gone / bike.wheel_r, TAU)
		var round_once: bool = _turn[wi] < was
		_wear("tire_" + n, gone * (1.0 + 2.5 * bike.slide))
		if s["tire_" + n] == "flat":
			if round_once and bike.speed < 9.0:
				_flap.position = _hub(wi) + Vector3(0, -0.3, 0)
				_flap.pitch_scale = randf_range(0.92, 1.06)
				_flap.play()
			# rolling on it cuts into the rim, the faster the worse
			var w := gone * 0.00008 * smoothstep(5.0, 11.0, bike.speed)
			s["rim_" + n] = minf(float(s["rim_" + n]) + w, 1.0)
		if round_once and wobble(n) > 0.06 and bike.speed > 0.6:
			_knock_rim(wi, 1.0 + 3.0 * wobble(n))
		if float(s["rim_" + n]) >= 1.0 and bike.speed > 3.0:
			s["rim_" + n] = 0.9                 # (kicked back to something that turns)
			_tell("rim_" + n, "folded")
			bike._do_crash("The %s wheel folded" % ("front" if wi == 1 else "back"))
			return
		var b := bike.wheel_brake(wi == 1)
		if b > 0.05:
			s["brake_" + n] = minf(float(s["brake_" + n]) + b * gone / (PAD_LIFE * _k("pads", "life")), 1.0)
		var cool := _k("rotors", "cool") * _k("brakes", "cool")
		_heat[wi] = maxf(float(_heat[wi]) + dt * (0.010 * b * bike.speed / cool - float(_heat[wi]) * (0.05 + 0.01 * bike.speed)), 0.0)
		if float(_heat[wi]) > 1.05:                # (boiling: it leaves air behind)
			let_air(wi == 1, dt * 0.04 * (float(_heat[wi]) - 1.05))
	_wear("headset", bike.speed * dt)
	_wear("grips", bike.speed * dt)
	_shock_hot = maxf(_shock_hot + dt * (0.0013 * bike.speed - 0.014 * _shock_hot), 0.0)
	_pedal(dt)


func _wear(slot: String, gone: float) -> void:
	s["tired"][slot] = minf(_of("tired", slot) + gone / (float(LIFE[slot]) * _k(slot, "life")), 1.0)


## Pushing on the pedals: the chain wears, and wears what it runs on; a cracked crank hears every stroke.
func _pedal(dt: float) -> void:
	if not bike.grounded[0] or bike.in_throttle < 0.05:
		return
	var gone := bike.in_throttle * bike.speed * dt
	var old_chain := 1.0 + 2.0 * smoothstep(SPENT, 1.0, _of("tired", "chain"))
	_wear("chain", gone)
	_wear("cassette", gone * old_chain)
	_wear("ring", gone * old_chain)
	_wear("bb", gone)
	_wear("hubs", gone)
	if is_broke("chain") or drive <= 0.0:
		return
	var st := int(floorf(bike._crank / PI))
	if st == _stroke:
		return
	_stroke = st
	for slot in ["cranks", "pedals", "frame"]:
		if _of("crack", slot) >= CREAK:
			_load(slot, bike.in_throttle * (0.52 if slot != "frame" else 0.34))
	# a chain worn right out has been skipping for a long time: one more hard stroke
	if _of("tired", "chain") > 0.97 and bike.in_throttle > 0.9 and bike.speed < 6.0 and randf() < 0.05:
		s["broke"]["chain"] = true
		_snap.position = _where("cranks")
		_snap.pitch_scale = 1.6
		_snap.play()
		_tell("chain", "snapped")


func _work_out(dt: float) -> void:
	for wi in 2:
		var n: String = NAMES[wi]
		var flat: bool = s["tire_" + n] == "flat"
		var rim := wobble(n)
		# a flat holds half as well, and not evenly: the casing folds under and lets go
		var tire: String = "tire_" + n
		grip[wi] = (0.52 + 0.10 * sin(_t * 5.1 + wi * 2.0)) if flat \
			else _k(tire, "grip") * _k("inside", "grip") * (1.0 - 0.20 * smoothstep(0.35, 1.0, _of("tired", tire)))
		drag[wi] = (4.2 if flat else _k(tire, "roll")) + 2.2 * rim
		sink[wi] = 0.030 if flat else 0.0
		# a bent rim runs in and out of the pads
		brake[wi] = (1.0 - 0.62 * float(s["brake_" + n])) * (1.0 - 0.60 * smoothstep(0.08, 1.0, float(s["air_" + n]))) * (1.0 - rim * (0.30 + 0.30 * sin(_turn[wi]))) \
			* _k("brakes", "brake") * _k("rotors", "brake") * _k("pads", "brake") * (1.0 - _k("pads", "fade", 0.3) * smoothstep(0.55, 1.05, float(_heat[wi])))
	damp[0] = _k("shock", "damp") * (1.0 - _k("shock", "fade", 0.0) * smoothstep(0.35, 0.95, _shock_hot))
	damp[1] = _k("fork", "damp")
	var wrist := float(hurt["wrist"])
	brake[1] *= 1.0 - 0.45 * wrist
	arms = (1.0 - 0.35 * wrist) * _k("bar", "arms") * _k("grips", "arms") * _k("pedals", "arms") * (1.0 - 0.15 * smoothstep(SPENT, 1.0, _of("tired", "grips")))
	var bar := float(s["bar"])
	pull = 0.0 if absf(bar) < 0.05 else bar * 0.22
	var hangs := 0.95 if is_broke("bar") else 0.0 if absf(bar) < 0.05 else bar * 0.30
	if absf(hangs - droop) > 0.004:
		droop = hangs
		bike.rider.droop = droop
		bike.apply_paint(GarageLook.get_look())
	for p: Node3D in bike._pedals:                       # one's on the trail back there
		p.visible = p.name != "PedalR" or not (is_broke("pedals") or is_broke("cranks"))
	# a frame that's bent doesn't track; a worn headset wanders, and sticks where it's straight
	pull += 0.10 * _of("bent", "frame") * (1.0 if bar >= 0.0 else -1.0)
	pull += 0.055 * smoothstep(SPENT, 1.0, _of("tired", "headset")) * sin(_t * 1.7) * smoothstep(0.0, 0.5, absf(sin(_t * 0.6)))
	drag[0] += 0.9 * _of("bent", "frame")
	if is_broke("bar"):                                 # half a bar
		pull += 0.30
		arms *= 0.25
		brake[1] *= 0.35
	if is_broke("frame"):
		grip[0] = minf(grip[0], 0.75)
		drag[0] += 5.0
		pull += 0.10 * sin(_t * 2.3)
		arms *= 0.2
	if is_broke("pedals"):
		arms *= 0.5
	bike.rear_bend = wobble("r")
	bike.front_bend = wobble("f")
	if is_broke("frame"):                                # (the back end's only hanging on)
		bike.rear_bend = maxf(bike.rear_bend, 0.8)
	# ---- the chain
	var h := float(s["hanger"])
	if h >= 1.0 or is_broke("cranks") or is_broke("chain"):
		drive = 0.0
		return
	# worn teeth and a stretched chain let go the same way, and so does a tired freehub
	for slot in ["chain", "cassette", "ring", "hubs"]:
		h = maxf(h, 0.85 * smoothstep(SPENT, 1.05, _of("tired", slot)))
	var push := _spin_k * _k("ring", "power") * (1.0 - 0.14 * smoothstep(SPENT, 1.0, _of("tired", "bb")))
	# a bent crank or pedal axle: the stroke has a lump in it
	push *= 1.0 - maxf(_of("bent", "cranks"), _of("bent", "pedals")) * (0.18 + 0.18 * sin(bike._crank))
	if is_broke("pedals"):
		push *= 0.45
	if is_broke("frame"):
		push *= 0.5
	_skip = maxf(_skip - dt, 0.0)
	if h >= SKIP and bike.in_throttle > 0.35 and bike.speed > 0.8:
		_next_skip -= dt * (0.4 + bike.in_throttle)
		if _next_skip <= 0.0:
			_next_skip = lerpf(1.7, 0.45, h) * randf_range(0.6, 1.4)
			_skip = 0.11 + 0.10 * h
			_clack.position = _hub(0)
			_clack.pitch_scale = randf_range(0.85, 1.15)
			_clack.play()
	drive = 0.0 if _skip > 0.0 else push


# ------------------------------------------------------------------ sounds

func _hub(wi: int) -> Vector3:
	return bike.hub_front if wi == 1 else bike.hub_rear


func _voice(st: AudioStreamWAV, db: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = st
	a.volume_db = db
	a.unit_size = 6.0
	a.max_distance = 45.0
	add_child(a)
	return a


## A crack working: a few dry ticks that run into each other.
static func _crk() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var f := PackedFloat32Array()
	f.resize(7000)
	var at := 0.0
	for n in 11:
		var i0 := int(at * 32000.0)
		var hz := rng.randf_range(900.0, 1500.0)
		var a := rng.randf_range(0.35, 1.0)
		for i in 700:
			if i0 + i < f.size():
				var t := i / 32000.0
				f[i0 + i] += a * 0.5 * exp(-t * 260.0) * (sin(TAU * hz * t) + 0.5 * sin(TAU * hz * 2.31 * t) + 0.35 * rng.randf_range(-1.0, 1.0))
		at += rng.randf_range(0.007, 0.026) * (1.0 + n * 0.06)
	return CareerWorld._wav(f)


## One going: a crack like a branch, and the hollow tube after it.
static func _bang() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 17
	var f := PackedFloat32Array()
	var low := 0.0
	for i in 12000:
		var t := i / 32000.0
		var w := rng.randf_range(-1.0, 1.0)
		low += (w - low) * 0.35
		f.append(clampf(w * exp(-t * 190.0) * 0.9 + low * exp(-t * 46.0) * 0.7 + 0.30 * sin(TAU * 410.0 * t) * exp(-t * 34.0) + 0.22 * sin(TAU * 173.0 * t) * exp(-t * 20.0), -0.98, 0.98))
	return CareerWorld._wav(f)


## A spoke going: a plucked wire, gone as soon as it's there.
static func _twang() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	for i in 14000:
		var t := i / 32000.0
		var v := 0.0
		for h: Array in [[1180.0, 0.5, 13.0], [2390.0, 0.3, 20.0], [3610.0, 0.2, 34.0], [5040.0, 0.15, 60.0]]:
			v += float(h[1]) * sin(TAU * float(h[0]) * t * (1.0 - 0.02 * t)) * exp(-t * float(h[2]))
		f.append(v * 0.8 * smoothstep(0.0, 0.0006, t))
	return CareerWorld._wav(f)


## A dead tyre slapping round.
static func _thup() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var f := PackedFloat32Array()
	var low := 0.0
	for i in 3800:
		var t := i / 32000.0
		low += (rng.randf_range(-1.0, 1.0) - low) * 0.10
		f.append((low * 2.2 + 0.35 * sin(TAU * 92.0 * t)) * smoothstep(0.0, 0.004, t) * exp(-t * 38.0))
	return CareerWorld._wav(f)


## The air going out of it: a sharp start, then thinner and thinner.
static func _leak() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var f := PackedFloat32Array()
	var a := 0.0
	var b := 0.0
	for i in 41600:
		var t := i / 32000.0
		var w := rng.randf_range(-1.0, 1.0)
		a += (w - a) * 0.62
		b += (a - b) * lerpf(0.22, 0.42, minf(t, 1.0))
		f.append((a - b) * 0.85 * smoothstep(0.0, 0.003, t) * exp(-t * 2.6) * (0.85 + 0.15 * sin(TAU * 31.0 * t)))
	return CareerWorld._wav(f)
