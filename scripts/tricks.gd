class_name Tricks
extends RefCounted
## The button tricks: what each one is, how long it takes and where the rider's hands, feet and
## body go through it. Bike runs the clock (Bike._trick_step), Rider draws the pose.
##
## Two kinds:
##  SPIN  one press throws it (a barspin, a tailwhip, a crankflip); keep holding to go again.
##  HOLD  stretches out while the button is held and comes back when it's let go.
##
## Shapes and timing follow real riders, frame by frame: a tailwhip is kicked out and back under the
## feet in about 0.65 s with the hands staying on; a barspin is thrown and caught in about half a
## second, both hands throwing it and both catching it; a crankflip flicks the cranks backwards
## under feet that barely lift; a superman takes about a third of a second to get out and to get back.
## The game runs them all about 1.3 to 1.4x slower than that (user), so there's time to see them.

enum { SPIN, HOLD }

## Order matters: settings save the index. Only ever add to the end.
const LIST := [
	{"id": "", "name": "None", "kind": SPIN, "time": 1.0, "xp": 0, "desc": "Nothing on this button."},
	{"id": "barspin", "name": "Barspin", "kind": SPIN, "time": 0.74, "xp": 60,
		"desc": "Throw the bars all the way round and catch them."},
	# removed 2026-12-19 (user): kept here so the saved indices after it don't move, and so old
	# replays / riders on older builds still draw it; it can't be picked or done
	{"id": "tailwhip", "name": "Tailwhip", "kind": SPIN, "time": 0.95, "xp": 110, "removed": true,
		"desc": "Kick the bike round under you while you hold the bars."},
	{"id": "crankflip", "name": "Crankflip", "kind": SPIN, "time": 0.60, "xp": 50,
		"desc": "Flick the cranks backwards once round and land back on the pedals."},
	{"id": "superman", "name": "Superman", "kind": HOLD, "time": 0.46, "xp": 80,
		"desc": "Both feet off, stretched out flat behind the bike."},
	{"id": "seatgrab", "name": "Seat grab", "kind": HOLD, "time": 0.48, "xp": 110,
		"desc": "A superman with one hand on the saddle."},
	{"id": "nacnac", "name": "Nac nac", "kind": HOLD, "time": 0.40, "xp": 60,
		"desc": "Swing one leg over the back wheel and kick it out the other side."},
]
## Preload on (Settings > Riding): how fast a trick goes when it was started in the air, and when it
## was wound up on the lip (pop or tuck held with the trick button for WIND_TIME).
const COLD := 0.8
const LOADED := 1.1
const WIND_TIME := 0.3
const WIND_TWIST := 20.0                     # deg the shoulders turn back, ready to throw it
const BUTTONS := 4
const DEFAULT_BUTTONS := [1, 3, 4, 6]        # barspin, crankflip, superman, nac nac

## Landing with this much of a spin still to go (degrees), or a hold this far out, is a crash.
const SAFE_DEG := 45.0
const SAFE_HOLD := 0.35
const COUNT_HOLD := 0.75                     # a hold has to get this far out to score


static func info(i: int) -> Dictionary:
	return LIST[clampi(i, 0, LIST.size() - 1)]


static func index_of(id: String) -> int:
	for i in LIST.size():
		if LIST[i]["id"] == id:
			return i
	return 0


static func names() -> Array:
	return LIST.map(func(t: Dictionary) -> String: return t["name"])


static func removed(i: int) -> bool:
	return bool(info(i).get("removed", false))


## The tricks a player can pick, as LIST indices (None first), without removed ones.
static func shown() -> Array:
	return range(LIST.size()).filter(func(i: int) -> bool: return not removed(i))


## Tricks a motocross bike (BikeCatalog "moto") can't do, and why.
const NOT_ON_MOTO := {
	"barspin": "the bars hit the tank",
	"tailwhip": "it's far too heavy to kick round",
	"crankflip": "it has no cranks or pedals",
}


## Whether trick `i` can be done on a bike (`rig`: its BikeCatalog entry).
static func fits(i: int, rig: Dictionary) -> bool:
	return why_not(i, rig) == ""


## Why trick `i` can't be done on a bike, "" when it can.
static func why_not(i: int, rig: Dictionary) -> String:
	return "" if rig.get("moto", {}).is_empty() else str(NOT_ON_MOTO.get(info(i)["id"], ""))


## Names for a picker built from shown().
static func shown_names() -> Array:
	return shown().map(func(i: int) -> String: return String(LIST[i]["name"]))


## Integral of a constant torque throw, free rotation and braking catch.
## The hands guide the bars longer than the feet push the cranks.
static func turn_fraction(p: float, push: float, catch_time: float) -> float:
	p = clampf(p, 0.0, 1.0)
	var cruise := 1.0 / (1.0 - 0.5 * (push + catch_time))
	if p < push:
		return cruise * p * p / (2.0 * push)
	if p > 1.0 - catch_time:
		return 1.0 - cruise * (1.0 - p) * (1.0 - p) / (2.0 * catch_time)
	return cruise * (p - push * 0.5)


static func angle(p: float, index := 0, momentum := false) -> float:
	p = clampf(p, 0.0, 1.0)
	if momentum:
		return TAU * (turn_fraction(p, 0.11, 0.16) if info(index).id == "crankflip" else turn_fraction(p, 0.23, 0.25))
	return TAU * lerpf(p, smoothstep(0.0, 1.0, p), 0.7)


## x is extension, y is velocity in full reaches per second. A full
## stroke spends one fifth accelerating, three fifths cruising and one
## fifth braking. Releasing mid-kick has to brake the outgoing leg first.
const REACH_SPEED := 1.25
const REACH_ACCEL := 6.25


static func reach(x: float, v: float, out: bool, time: float, dt: float) -> Vector2:
	var a := REACH_ACCEL / (time * time)
	var remaining := (1.0 - x) if out else x
	# Leave braking room after this tick, including the distance travelled
	# during it. Otherwise a late release slams into full extension.
	var along := v if out else -v
	var half := 0.5 * a * dt
	var safe := sqrt(maxf(0.0, half * half + a * (2.0 * remaining - along * dt))) - half
	var limit := clampf(safe, 0.0, REACH_SPEED / time)
	var next := move_toward(v, limit if out else -limit, a * dt)
	var position := x + 0.5 * (v + next) * dt
	if position <= 0.000001 or position >= 0.999999:
		return Vector2(roundf(position), 0.0)
	return Vector2(position, next)


## Time to stop an outward kick, then pull back to the pedals. Short
## reaches reverse before the rider gets up to full speed.
static func recovery_time(x: float, v: float, time: float) -> float:
	var a := REACH_ACCEL / (time * time)
	var vmax := REACH_SPEED / time
	var speed := maxf(v, 0.0)
	var distance := minf(1.0, x + speed * speed / (2.0 * a))
	if distance < vmax * vmax / a:
		return speed / a + 2.0 * sqrt(distance / a)
	return speed / a + distance / vmax + vmax / a


## Approximate angular momentum carried by the moving limbs or rotating
## parts in bike-local axes, in kg m²/s. These are effective inertias,
## reduced for motion of the hips and torso in the opposite direction.
static func momentum(id: String, side: float, reach_speed: float, turn_speed: float) -> Vector3:
	match id:
		"barspin": return Vector3(0, 0.32 * turn_speed * side, 0)
		"crankflip": return Vector3(0.055 * turn_speed, 0, 0)
		"superman": return Vector3(-3.4, 0, 0) * reach_speed
		"seatgrab": return Vector3(-3.0, 0.7 * side, -0.6 * side) * reach_speed
		"nacnac": return Vector3(-1.1, -1.9 * side, -1.4 * side) * reach_speed
	return Vector3.ZERO


## The rider and bike at one moment of a trick, in the rider's frame (bike space).
## i: index in LIST; p: how far through a spin (0..1); e: how far out a hold is (0..1);
## dir: -1 left / +1 right; rig: Bike.MODELS entry; look: Movesets.trick_look(id).
## Returns {w, pel, alpha, yaw, roll: the body (blended in by w), hand_off / foot_off (x left,
## y right: 0 on the grip / pedal .. 1 at hand_at / foot_at), bars, frame, cranks: extra turns (rad)}.
static func pose(i: int, p: float, e: float, dir: float, rig: Dictionary, look: Dictionary, physical := false) -> Dictionary:
	var grip: Vector3 = rig["grip"]
	var bb: Vector3 = rig["bb"]
	var saddle: Vector3 = rig["saddle"]
	var stretch := float(look.get("stretch", 1.0))
	var tilt := deg_to_rad(float(look.get("tilt", 0.0)))
	var out := {"w": 0.0, "pel": Vector3(0, 0.70, 0.40), "alpha": deg_to_rad(38.0), "yaw": 0.0, "roll": 0.0,
		"hand_off": Vector2.ZERO, "hand_at": [Vector3.ZERO, Vector3.ZERO], "seat_hand": 0,
		"foot_off": Vector2.ZERO, "foot_at": [Vector3.ZERO, Vector3.ZERO], "toes": 0.0,
		"bars": 0.0, "frame": 0.0, "cranks": 0.0}
	match String(info(i)["id"]):
		"barspin":
			# (from the user's clip, frame by frame) Stood tall over a pinched saddle. Both hands throw
			# the bars through the first quarter turn: the one on `dir`'s side pushes its grip forward,
			# the other pulls into the lap. Then the throwing hand flicks up beside the head and drops
			# to the hip to meet its grip coming back past; the other tucks low over the belly, comes
			# up and reaches over the top for its own. Both ride the last bit round to straight.
			out.bars = angle(p, i, physical) * dir
			out.w = smoothstep(0.0, 0.2, p) * (1.0 - smoothstep(0.80, 1.0, p))
			var pel := Vector3(0, saddle.y + 0.36, saddle.z - 0.06)
			out.pel = pel
			out.alpha = deg_to_rad(lerpf(30.0, 17.0, smoothstep(0.2, 0.42, p)) + 10.0 * smoothstep(0.62, 0.8, p)) + tilt
			# the throwing shoulder follows the push, then the other comes round to catch
			out.yaw = dir * deg_to_rad(_keys(p, [0.0, 0.0, 0.26, 20.0, 0.5, 4.0, 0.72, -12.0, 0.95, 0.0]))
			var thrown := smoothstep(0.27, 0.36, p) * (1.0 - smoothstep(0.70, 0.79, p))
			var pulled := smoothstep(0.21, 0.31, p) * (1.0 - smoothstep(0.72, 0.82, p))
			out.hand_off = Vector2(pulled, thrown) if dir > 0.0 else Vector2(thrown, pulled)
			var t := 1 if dir > 0.0 else 0
			var up := 0.30 * (stretch - 1.0)
			out.hand_at[t] = pel + Vector3(
				dir * _keys(p, [0.28, 0.20, 0.42, 0.40 + up, 0.54, 0.38 + up, 0.70, 0.22]),
				_keys(p, [0.28, 0.20, 0.42, 0.62 + up, 0.54, 0.56 + up, 0.70, 0.02]),
				_keys(p, [0.28, -0.44, 0.42, -0.20, 0.54, -0.20, 0.70, -0.16]))
			out.hand_at[1 - t] = pel + Vector3(
				-dir * _keys(p, [0.22, 0.16, 0.36, 0.14, 0.50, 0.06, 0.62, 0.12, 0.74, 0.26]),
				_keys(p, [0.22, 0.02, 0.36, 0.05, 0.50, 0.15, 0.62, 0.29, 0.74, 0.06]),
				_keys(p, [0.22, -0.16, 0.36, -0.20, 0.50, -0.27, 0.62, -0.38, 0.74, -0.50]))
		"tailwhip":
			# hands stay on; the feet kick it off to one side, hang tucked while the frame goes round
			# in front, then reach down for the pedals as it comes back
			var off := smoothstep(0.02, 0.16, p) * (1.0 - smoothstep(0.84, 1.0, p))
			var kick := smoothstep(0.02, 0.18, p) * (1.0 - smoothstep(0.25, 0.6, p))
			out.frame = angle(p) * dir
			out.w = smoothstep(0.0, 0.2, p) * (1.0 - smoothstep(0.75, 1.0, p))
			out.pel = Vector3(-dir * 0.06 * kick, saddle.y + 0.42, 0.34)
			out.alpha = deg_to_rad(46.0) + tilt
			out.yaw = -dir * deg_to_rad(8.0) * kick
			out.foot_off = Vector2(off, off)
			out.toes = 0.35 * off
			for s in 2:
				var side := -1.0 if s == 0 else 1.0
				# the kicking foot (the side the back end leaves by) follows the frame out
				var out_x := 0.34 * kick * stretch if side == dir else 0.10 * kick
				out.foot_at[s] = Vector3(side * 0.13 + dir * out_x, bb.y + 0.34 + 0.10 * kick, 0.30 + 0.14 * kick)
		"crankflip":
			var off := smoothstep(0.0, 0.14, p) * (1.0 - smoothstep(0.82, 1.0, p))
			out.cranks = angle(p, i, physical)                      # backwards
			out.w = 0.8 * smoothstep(0.0, 0.2, p) * (1.0 - smoothstep(0.75, 1.0, p))
			out.pel = Vector3(0, saddle.y + 0.38, 0.36)
			out.alpha = deg_to_rad(36.0) + tilt
			out.foot_off = Vector2(off, off)
			out.toes = 0.15 * off
			for s in 2:
				var side := -1.0 if s == 0 else 1.0
				var front := -1.0 if side > 0.0 else 1.0
				out.foot_at[s] = bb + Vector3(side * (0.13 + 0.07 * stretch), float(rig["crank"]) + 0.11, front * -0.06)
		"superman", "seatgrab":
			var seat := String(info(i)["id"]) == "seatgrab"
			var k := e * stretch
			# arms long off the grips, body one line behind the bike
			var sh := grip + (Vector3(dir * 0.03, 0.15, 0.50) if seat else Vector3(0, 0.30, 0.54))
			var alpha := deg_to_rad(80.0 if seat else 84.0) + tilt
			out.w = clampf(k, 0.0, 1.1)
			out.pel = sh + Vector3(0, -cos(alpha), sin(alpha)) * 0.44
			out.alpha = alpha
			out.roll = -dir * deg_to_rad(14.0) if seat else 0.0
			out.yaw = -dir * deg_to_rad(10.0) if seat else 0.0
			var leg := Vector3(0, -cos(alpha) * 0.6 + 0.02, sin(alpha)).normalized() * 0.875
			for s in 2:
				var side := -1.0 if s == 0 else 1.0
				out.foot_at[s] = (out.pel as Vector3) + leg + Vector3(side * 0.10, 0.05 * side * dir, 0.0)
			var fo := smoothstep(0.02, 0.22, e)
			out.foot_off = Vector2(fo, fo)
			out.toes = smoothstep(0.2, 0.8, e)
			# the feet swing up and over the back tyre, not through it
			for s in 2:
				out.foot_at[s] = _arc(_pedal_at(rig, s), out.foot_at[s], e * clampf(stretch, 0.5, 1.05), 0.10)
			if seat:
				var h := 1 if dir > 0.0 else 0
				var ho := smoothstep(0.15, 0.75, e)
				out.hand_off = Vector2(ho if h == 0 else 0.0, ho if h == 1 else 0.0)
				out.hand_at[h] = saddle + Vector3(dir * 0.04, -0.04, 0.08)
				out.seat_hand = int(dir)
		"nacnac":
			# the leg on `dir`'s side swings over the back wheel and kicks out behind on the other
			# side; the body turns to follow it and the other foot stays planted
			var k := e * clampf(stretch, 0.5, 1.1)
			out.w = clampf(k, 0.0, 1.1)
			out.pel = Vector3(-dir * 0.15, saddle.y + 0.30, 0.50)
			out.alpha = deg_to_rad(50.0) + tilt
			out.yaw = dir * deg_to_rad(26.0)
			out.roll = -dir * deg_to_rad(10.0)
			var s := 1 if dir > 0.0 else 0
			var to := (out.pel as Vector3) + Vector3(-dir * 0.50, -0.10, 0.64).normalized() * 0.86
			var fo := smoothstep(0.0, 0.18, e)
			out.foot_off = Vector2(fo if s == 0 else 0.0, fo if s == 1 else 0.0)
			out.foot_at[s] = _arc(_pedal_at(rig, s), to, k, 0.20)
			out.toes = smoothstep(0.3, 0.9, e)
	return out


## A value eased between keys [p0, v0, p1, v1, ...].
static func _keys(p: float, k: Array) -> float:
	for i in range(2, k.size(), 2):
		if p < float(k[i]):
			return lerpf(float(k[i - 1]), float(k[i + 1]), smoothstep(float(k[i - 2]), float(k[i]), p))
	return float(k[-1])


static func _pedal_at(rig: Dictionary, s: int) -> Vector3:
	return (rig["bb"] as Vector3) + Vector3(-0.13 if s == 0 else 0.13, 0.05, 0.0)


static func _arc(a: Vector3, b: Vector3, t: float, lift: float) -> Vector3:
	return a.lerp(b, t) + Vector3.UP * lift * sin(PI * clampf(t, 0.0, 1.0))


## The words on the trick card and the XP for a list of finished tricks [[index, times, seconds held], ...].
static func score(done: Array) -> Dictionary:
	var words: Array[String] = []
	var xp := 0.0
	for d: Array in done:
		var t := info(int(d[0]))
		var n := int(d[1])
		words.append((["", "", "DOUBLE ", "TRIPLE ", "QUAD "][mini(n, 4)] if n > 1 else "") + String(t["name"]).to_upper())
		if int(t["kind"]) == SPIN:
			xp += float(t["xp"]) * n * (1.0 + 0.5 * (n - 1))
		else:
			xp += float(t["xp"]) * (1.0 + minf(float(d[2]), 1.5))
	return {"words": words, "xp": xp, "n": done.size()}
