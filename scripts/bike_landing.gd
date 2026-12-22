extends RefCounted
## How much of a landing or a crash reaches the bike (BikeDamage asks). The user: "it should not just
## be large impacts it should mainly be poor landings, and 1 or even 5 shouldn't break it completely
## unless it's a very bad crash". So:
##   how you land counts, not how far you fell: landed square, a big one costs nothing
##   a bunny hop never costs anything, however it's landed
##   a poor landing costs a little, and they add up: about 18 of the worst fold a wheel, 9 flatten a tire
##   an ordinary crash costs about as much as a poor landing or two; only a very bad one breaks things there and then
## All speeds are m/s into the ground, in the game's 1.5x gravity: the biggest hop 5.6 (6.6 over a bump),
## a clean run's first jump at the Pit 8.7, to the flat from 2 m 7.9, 4 m 11.4, 6 m 14.
## Checked by tools/career_break_check.gd.

const HOP := 6.8                   # under this nothing happens, whatever way you land
const HARD := 11.0                 # a poor landing doesn't get worse than it is here
const HUGE := 15.0                 # landed square, it starts to cost something here (at 18.4 it throws you off: bike.gd)
const THROWN := 18.4

const RIM := 0.055                 # out of true a wheel goes from the worst of the poor ones (1: folded)
const RIM_FLAT := 0.09             # ... with no air in the tire
const TUBE := 0.11                 # of a tube's life


## How poorly it came down, 0 (square to the ground, going where it points) .. 1. v and x: how it was
## moving and turned a tick before it touched; n: the ground.
static func poorly(v: Vector3, x: Basis, n: Vector3) -> float:
	var fwd := -x.z
	var flat := fwd.slide(n)
	var way := v.slide(n)
	var sideways := 0.0
	if way.length() > 3.0 and flat.length() > 0.1:
		sideways = smoothstep(deg_to_rad(15.0), deg_to_rad(45.0), flat.angle_to(way))
	var over := smoothstep(deg_to_rad(25.0), deg_to_rad(55.0), asin(clampf(absf(x.x.dot(n)), 0.0, 1.0)))
	var nose := -fwd.dot(n)                       # + pointing into the ground
	# (it noses down by itself on a long way down, 25 to 35 degrees: that's not your doing)
	var tipped := smoothstep(0.42, 0.80, nose) if nose > 0.0 else smoothstep(0.55, 0.88, -nose)
	# came up short: the ground there faces you
	var h := Vector3(v.x, 0.0, v.z)
	var short := smoothstep(0.10, 0.42, -n.dot(h.normalized())) if h.length() > 3.0 else 0.0
	return maxf(maxf(sideways, over), maxf(tipped, short))


## What this landing costs: 0 nothing .. 1 as much as one you ride away from can.
static func cost(vn: float, poor: float) -> float:
	var c := maxf(poor * smoothstep(HOP, HARD, vn), 0.8 * smoothstep(HUGE, THROWN, vn))
	return maxf(c - 0.05, 0.0) / 0.95              # (nobody lands dead square)


## The same as a load on the frame, bars, cranks and pedals (1: what a stock aluminum one just takes).
## Something that's already cracked feels the good landings too.
static func strain(vn: float, c: float, cracked: bool) -> float:
	return maxf(0.45 + 0.35 * c if c > 0.0 else 0.0, vn / 16.0 if cracked else 0.0)


## How bad a crash at this speed (m/s) is: under 6 nothing, an ordinary one up to 0.25, over 13 a very bad one.
static func crash(v: float) -> float:
	return 0.25 * smoothstep(6.0, 12.0, v) + 0.95 * smoothstep(13.0, 21.0, v)


## What it bends: `by` in proportion, and a very bad one finishes it.
static func bends(by: float, hard: float) -> float:
	return by * hard * (1.0 + 1.6 * smoothstep(0.45, 0.95, hard))
