class_name BikeLinkage
extends RefCounted
## A full-suspension bike's moving linkage (chainstay, seatstay, rocker, shock, coil, chain):
## solved from its real pivot points, so the shock and links move with the rear wheel.
## Only bikes whose model has a "linkage" meta (made by tools/prep_bike.gd) have one; the others
## just swing the Swingarm.
##
## The meta: pivots as Vector2(z, y) in model space, suspension topped out:
##   a  chainstay pivot on the frame       h  chainstay to seatstay
##   r  rocker pivot on the frame          s  rocker to seatstay
##   u  shock's end on the frame           d  shock's moving end
##   w  rear axle                          bb bottom bracket (the chain hangs between it and w)
##   axle_on  "seatstay" (Horst link) or "chainstay"; shock_on  "seatstay" or "rocker" (d = s)
##   coil  [from, to] along the shock, m from u (no such key without a coil)
## A motocross rear end is another kind ("kind": "mx"): the wheel is on a one-piece swingarm, the
## shock stands on a rocker that hangs under it, and a rod from the frame turns the rocker as the
## swingarm comes up, so the shock is squeezed faster the deeper it goes (rising rate):
##   a  swingarm pivot        w  rear axle          f  rod's end on the frame
##   k  rocker's pivot on the swingarm              b  rod's end on the rocker
##   d  shock's end on the rocker                   u  shock's end on the frame
##   bb countershaft (the front sprocket)           coil, as above; high: the table's end (m)
## Its Stay is the rod.
## The Swingarm node carries the rear wheel, so it is the link the axle is on. Everything is
## worked out from how far the wheel is up, which every copy of a bike (replay, ghost, other
## riders) can read off its Swingarm: nothing more is recorded or sent.

const NODE := "Linkage"
const LINKS := ["Stay", "Rocker", "ShockBody", "ShockShaft", "Coil", "ChainRun"]
const STEPS := 64
const LOW := -0.01                 # the table runs from here ...
const HIGH := 0.26                 # ... to here (m of wheel travel)

static var _tables := {}           # hash of the meta -> [per step: {node: Transform3D}]


## The linkage's moving nodes in a bike model (none on most bikes).
static func nodes(bike: Node3D) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var holder := bike.get_node_or_null(NODE)
	if holder:
		for c in holder.get_children():
			out.append(c as Node3D)
	return out


static func has(bike: Node3D) -> bool:
	return bike.has_meta("linkage")


## Pose the Swingarm and the linkage for `lift` m of rear wheel travel.
static func pose(bike: Node3D, lift: float) -> void:
	var at := _at(bike.get_meta("linkage"), lift)
	(bike.get_node("Swingarm") as Node3D).transform = at["Swingarm"]
	_place(bike, at)


## Pose the linkage of a copy whose Swingarm is already placed.
static func follow(bike: Node3D) -> void:
	if not has(bike):
		return
	var m: Dictionary = bike.get_meta("linkage")
	var w: Vector2 = m["w"]
	var rest: Vector2 = m["a"]
	var hub := (bike.get_node("Swingarm") as Node3D).transform * Vector3(0, w.y - rest.y, w.x - rest.x)
	_place(bike, _at(m, hub.y - w.y))


static func _place(bike: Node3D, at: Dictionary) -> void:
	for n in nodes(bike):
		if at.has(String(n.name)):
			n.transform = at[String(n.name)]


static func _at(m: Dictionary, lift: float) -> Dictionary:
	var key := hash(m)
	if not _tables.has(key):
		_tables[key] = _table(m)
	var t: Array = _tables[key]
	var f := clampf((lift - LOW) / (float(m.get("high", HIGH)) - LOW), 0.0, 1.0) * STEPS
	var i := mini(int(f), STEPS - 1)
	var a: Dictionary = t[i]
	var b: Dictionary = t[i + 1]
	var out := {}
	for k: String in a:
		# (neighbouring steps are under a degree apart: a plain blend is exact enough, and keeps the coil's scale)
		var x: Transform3D = a[k]
		var y: Transform3D = b[k]
		var w := f - i
		out[k] = Transform3D(Basis(x.basis.x.lerp(y.basis.x, w), x.basis.y.lerp(y.basis.y, w), x.basis.z.lerp(y.basis.z, w)), x.origin.lerp(y.origin, w))
	return out


static func _table(m: Dictionary) -> Array:
	var out := []
	var turn := -0.1
	var mx: bool = m.get("kind", "") == "mx"
	var prev: Vector2 = m["b"] if mx else m["s"]
	var last := {}
	for i in STEPS + 1:
		var want := lerpf(LOW, float(m.get("high", HIGH)), float(i) / STEPS)
		if mx:
			var q := solve_mx(m, want, prev)
			if not q.is_empty():
				prev = q["b"]
				last = _nodes_at(m, q)
			out.append(last)
			continue
		# the chainstay angle that lifts the axle this far (it only goes up with the angle)
		var lo := turn
		var hi := turn + 0.4
		for it in 26:
			var mid := (lo + hi) * 0.5
			var p := solve(m, mid, prev)
			if p.is_empty() or (p["w"] as Vector2).y - (m["w"] as Vector2).y > want:
				hi = mid
			else:
				lo = mid
		var p := solve(m, lo, prev)
		if p.is_empty():
			out.append(last)           # past what the links can reach: stay there
			continue
		turn = lo - 0.02
		prev = p["s"]
		last = _nodes_at(m, p)
		out.append(last)
	return out


## Where the pivots are with the chainstay turned up by `turn` rad: {h, s, d, w, stay (its turn)}.
static func solve(m: Dictionary, turn: float, near: Vector2) -> Dictionary:
	var a: Vector2 = m["a"]
	var h0: Vector2 = m["h"]
	var s0: Vector2 = m["s"]
	var r: Vector2 = m["r"]
	var h := a + (h0 - a).rotated(turn)
	# the seatstay's top: on the rocker's circle and at the seatstay's length from h
	var gap := h - r
	var ra := s0.distance_to(r)
	var rb := s0.distance_to(h0)
	var dist := gap.length()
	if dist > ra + rb or dist < absf(ra - rb):
		return {}
	var along := (dist * dist + ra * ra - rb * rb) / (2.0 * dist)
	var off := sqrt(maxf(ra * ra - along * along, 0.0))
	var mid := r + gap / dist * along
	var side := gap.orthogonal() / dist * off
	var s := mid + side if (mid + side).distance_to(near) < (mid - side).distance_to(near) else mid - side
	var stay := (s0 - h0).angle_to(s - h)
	var on_stay := func(p: Vector2) -> Vector2: return h + (p - h0).rotated(stay)
	return {"h": h, "s": s, "stay": stay, "chainstay": turn,
		"d": on_stay.call(m["d"]) if m["shock_on"] == "seatstay" else s,
		"w": on_stay.call(m["w"]) if m["axle_on"] == "seatstay" else a + ((m["w"] as Vector2) - a).rotated(turn)}


## The motocross kind with the axle `lift` m up: {turn (the swingarm's), k, b, d, rock (the
## rocker's turn), w}.
static func solve_mx(m: Dictionary, lift: float, near: Vector2) -> Dictionary:
	var a: Vector2 = m["a"]
	var w0: Vector2 = m["w"]
	var arm := w0 - a
	var turn := asin(clampf((w0.y + lift - a.y) / arm.length(), -1.0, 1.0)) - arm.angle()
	var k0: Vector2 = m["k"]
	var b0: Vector2 = m["b"]
	var f: Vector2 = m["f"]
	var k := a + (k0 - a).rotated(turn)
	# the rod's end: on its circle round the rocker's pivot, and at the rod's length from the frame
	var gap := f - k
	var ra := b0.distance_to(k0)
	var rb := b0.distance_to(f)
	var dist := gap.length()
	if dist > ra + rb or dist < absf(ra - rb):
		return {}
	var along := (dist * dist + ra * ra - rb * rb) / (2.0 * dist)
	var off := sqrt(maxf(ra * ra - along * along, 0.0))
	var mid := k + gap / dist * along
	var side := gap.orthogonal() / dist * off
	var b := mid + side if (mid + side).distance_to(near) < (mid - side).distance_to(near) else mid - side
	var rock := (b0 - k0).angle_to(b - k)
	return {"turn": turn, "k": k, "b": b, "rock": rock, "d": k + ((m["d"] as Vector2) - k0).rotated(rock), "w": a + arm.rotated(turn)}


## The nodes' transforms. Each node's origin is its link's own pivot at rest, except the
## Swingarm's, which is always pivot a.
static func _nodes_at(m: Dictionary, p: Dictionary) -> Dictionary:
	var a: Vector2 = m["a"]
	var u: Vector2 = m["u"]
	var d0: Vector2 = m["d"]
	var d: Vector2 = p["d"]
	var shock := (d0 - u).angle_to(d - u)
	var short := (d0 - u).length() - (d - u).length()
	var dir := (d - u).normalized()
	var out := {"ShockBody": _link(u, shock), "ShockShaft": _link(d, shock)}
	if m.get("kind", "") == "mx":
		var f: Vector2 = m["f"]
		out["Swingarm"] = _link(a, p["turn"])
		out["Stay"] = _link(f, ((m["b"] as Vector2) - f).angle_to((p["b"] as Vector2) - f))
		out["Rocker"] = _link(p["k"], p["rock"])
	else:
		var on_stay: bool = m["axle_on"] == "seatstay"
		var seat := _link(p["h"] + (a - (m["h"] as Vector2)).rotated(p["stay"]) if on_stay else p["h"], p["stay"])
		var chain := _link(a, p["chainstay"])
		out["Swingarm"] = seat if on_stay else chain
		out["Stay"] = chain if on_stay else seat             # the other one of the two
		out["Rocker"] = _link(m["r"], ((m["s"] as Vector2) - (m["r"] as Vector2)).angle_to((p["s"] as Vector2) - (m["r"] as Vector2)))
	if m.has("coil"):
		# squeezed between its fixed seat on the body and the one on the shaft
		var c: Array = m["coil"]
		var length := float(c[1]) - float(c[0])
		var k := clampf((length - short) / length, 0.15, 1.2)
		var axis := Vector3(0, (d0 - u).normalized().y, (d0 - u).normalized().x)
		var squeeze := Basis(Vector3(1, 0, 0) + axis * (k - 1.0) * axis.x, Vector3(0, 1, 0) + axis * (k - 1.0) * axis.y,
			Vector3(0, 0, 1) + axis * (k - 1.0) * axis.z)
		var x := _link(u + dir * float(c[0]), shock)
		out["Coil"] = Transform3D(x.basis * squeeze, x.origin)
	var bb: Vector2 = m["bb"]
	out["ChainRun"] = _link(bb, ((m["w"] as Vector2) - bb).angle_to((p["w"] as Vector2) - bb))
	return out


## Vector2(z, y) and a turn in that plane -> a transform. (Angles there run from +z to +y: the
## other way round to a turn about +x.)
static func _link(at: Vector2, turn: float) -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -turn), Vector3(0, at.y, at.x))


## Leverage by rear travel: how far the wheel moves for each mm of shock, at `lift` m.
static func leverage(m: Dictionary, lift: float) -> float:
	const D := 0.004
	return 2.0 * D / maxf(stroke(m, lift + D) - stroke(m, lift - D), 1e-5)


## How far the shock is squeezed with the wheel `lift` m up.
static func stroke(m: Dictionary, lift: float) -> float:
	var at: Transform3D = _at(m, lift)["ShockShaft"]
	var u: Vector2 = m["u"]
	return (m["d"] as Vector2).distance_to(u) - Vector2(at.origin.z, at.origin.y).distance_to(u)


## Rest origins of the nodes, for the model tool: {node: Vector3}.
static func origins(m: Dictionary) -> Dictionary:
	var rest := {"turn": 0.0, "k": m["k"], "b": m["b"], "rock": 0.0, "d": m["d"], "w": m["w"]} if m.get("kind", "") == "mx" \
		else {"h": m["h"], "s": m["s"], "stay": 0.0, "chainstay": 0.0, "d": m["d"], "w": m["w"]}
	var out := {}
	var at := _nodes_at(m, rest)
	for k: String in at:
		out[k] = (at[k] as Transform3D).origin
	return out
