extends CareerFix
## The chain. Snapped: push what's left of the bad link out, draw the two ends together and close them with a
## quick link; it's still as worn as it was. Worn out: the same with a new one, all the way round.

const LINK := 4                    # dollars, a quick link
const PITCH := 0.0127
const SLACK := 0.34                # rad the bottom run hangs while you're at it: down where you can get at it
const FALLS := 0.95                # rad an end hangs, let go

var _new := false
var _bike: Variant                 # (the one it's on: it's still here when this goes)
var _back: Node3D                  # the two ends of the bottom run, from the back and from the front
var _front: Node3D
var _belt: Node3D                  # the rest of it
var _tool: Node3D
var _knob: Node3D
var _quick: Node3D
var _bad: Node3D
var _a := Vector3.ZERO             # where the bottom run starts, and ends
var _z := Vector3.ZERO
var _turned := Transform3D.IDENTITY
var _hang := FALLS
var _hang_to := FALLS


static func problems(d: BikeDamage) -> Array:
	var out := []
	var worn := d._of("tired", "chain")
	if d.is_broke("chain"):
		out.append({"name": "Chain", "what": "Snapped. A quick link gets it going.", "cost": LINK, "for": "a quick link"})
	if worn > BikeDamage.SPENT:
		out.append({"name": "New chain", "wheel": "new", "what": "It skips. It's worn out." if worn > 0.85 else "It's worn: it skips now and then.",
			"cost": CareerParts.price("chain", d.on("chain")), "for": "a chain"})
	return out


func begin() -> void:
	_new = wheel == "new"
	_bike = r.up()
	_turned = _bike._cranks.transform      # (the pedal's in the way: round to the front with it)
	_bike._cranks.rotation.x = 0.0
	_bike._cranks.rotation.x = _forward()
	_cut()
	_tool = Node3D.new()                          # a link pusher: a jaw round the link and a screw through it
	add_child(_tool)
	var k := CareerKit.new()
	k.bar("in_paint", Color("#2a3c63"), Vector3(0, -0.004, 0), Vector3(0.034, 0.014, 0.018))
	k.bar("in_paint", Color("#2a3c63"), Vector3(-0.014, 0.008, 0), Vector3(0.006, 0.014, 0.018))
	k.bar("in_paint", Color("#2a3c63"), Vector3(0.014, 0.008, 0), Vector3(0.006, 0.014, 0.018))
	k.finish(_tool, "Jaw", Transform3D.IDENTITY, 12.0)
	_knob = Node3D.new()
	_tool.add_child(_knob)
	k = CareerKit.new()
	k.rod("in_paint", Color("#b9bec0"), Vector3(0.006, 0, 0), Vector3(0.050, 0, 0), 0.0030, 10)
	k.rod("in_paint", Color("#b9bec0"), Vector3(0.047, 0, -0.024), Vector3(0.047, 0, 0.024), 0.0026, 8)
	k.finish(_knob, "Screw", Transform3D.IDENTITY, 12.0)
	_quick = Node3D.new()
	add_child(_quick)
	k = CareerKit.new()
	_link(k, 0.0, true, Color("#c9a24a"))
	k.finish(_quick, "Quick", Transform3D.IDENTITY, 12.0)
	_quick.visible = false
	_hang = SLACK if _new else FALLS
	_hang_to = _hang
	step = "pin"
	_show(0.0)


## The cranks' turn that has the right pedal out in front.
func _forward() -> float:
	var b: Variant = r.up()
	var p: Vector3 = b._cranks.transform.basis * (b._pedals[1] as Node3D).position
	return -atan2(p.y, -p.z) - 0.25


func _exit_tree() -> void:
	super()
	if is_instance_valid(_bike) and (_new or _turned != Transform3D.IDENTITY):
		_bike._cranks.transform = _turned


## One link along +z from `z`: two plates, and the rollers at its ends.
static func _link(k: CareerKit, z: float, outer: bool, c: Color) -> void:
	var x := 0.0036 if outer else 0.0024
	for s: float in [-1.0, 1.0]:
		k.bar("in_paint", c, Vector3(s * x, 0, z + PITCH * 0.5), Vector3(0.0011, 0.0062, PITCH * 0.62))
		for e: float in [0.0, 1.0]:
			k.bar("in_paint", c, Vector3(s * x, 0, z + PITCH * e), Vector3(0.0012, 0.0082, 0.0072))
	k.rod("in_paint", c.lightened(0.15), Vector3(-0.0046, 0, z), Vector3(0.0046, 0, z), 0.0024, 8)


## The bottom run comes off the bike's own chain, and its two halves are links you can move.
func _cut() -> void:
	var inv := at().affine_inverse()
	var h := hub(false)
	_a = h + Vector3(0.05, -0.10, -0.08)          # (a chain that isn't like the others)
	_z = h + Vector3(0.05, -0.09, -0.42)
	_belt = lift_off("chain", h + Vector3(0.05, -0.04, -0.24), 0.30, Vector3.ZERO)
	for c: MeshInstance3D in _belt.get_children():
		var x := inv * c.global_transform
		var from: Array = c.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = from[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = from[Mesh.ARRAY_INDEX] if from[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(v.size()))
		var keep := PackedInt32Array()
		var lo := [Vector3.ZERO, Vector3.ZERO]
		var n := [0, 0]
		for t in range(0, idx.size(), 3):
			var p := [x * v[idx[t]], x * v[idx[t + 1]], x * v[idx[t + 2]]]
			var z0 := minf(minf(p[0].z, p[1].z), p[2].z)
			var z1 := maxf(maxf(p[0].z, p[1].z), p[2].z)
			if z1 - z0 > 0.18 and (p[0].y + p[1].y + p[2].y) / 3.0 < h.y - 0.01:
				for q: Vector3 in p:
					var e := 0 if q.z > (z0 + z1) * 0.5 else 1
					lo[e] += q
					n[e] += 1
			else:
				keep.append_array([idx[t], idx[t + 1], idx[t + 2]])
		if n[0] > 0 and n[1] > 0:
			_a = lo[0] / n[0]
			_z = lo[1] / n[1]
			from[Mesh.ARRAY_INDEX] = keep
			var m := ArrayMesh.new()
			m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, from)
			c.mesh = m
		else:                                     # (only loose bits of the bottom run modelled: from the last to the first)
			var ends := [[Vector3.ZERO, 0], [Vector3.ZERO, 0]]
			for q: Vector3 in v:
				var p := x * q
				var e := 0 if p.z > h.z - 0.07 else 1 if p.z < h.z - 0.36 else -1
				if e >= 0:
					ends[e][0] += p
					ends[e][1] += 1
			if ends[0][1] > 0 and ends[1][1] > 0:
				_a = ends[0][0] / ends[0][1]
				_z = ends[1][0] / ends[1][1]
				c.visible = false
	_back = _half(_a.distance_to(_z) * 0.5)
	_front = _half(_a.distance_to(_z) * 0.5)
	_bad = Node3D.new()                           # what's left of the link that went
	_back.add_child(_bad)
	var k := CareerKit.new()
	k.bar("in_paint", Color("#8a6a4a"), Vector3(0.0040, 0.004, 0.006), Vector3(0.0011, 0.0070, 0.015), Basis(Vector3.RIGHT, 0.5) * Basis(Vector3.UP, 0.5))
	k.finish(_bad, "Bad", Transform3D.IDENTITY, 12.0)
	_bad.position.z = _len()


func _len() -> float:
	return floorf((_a.distance_to(_z) * 0.5 / cos(SLACK) - PITCH * 0.4) / PITCH) * PITCH


func _half(_l: float) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var k := CareerKit.new()
	for i in int(_len() / PITCH):
		_link(k, i * PITCH, i % 2 == 0, Color("#7a7c80"))
	k.finish(n, "Links", Transform3D.IDENTITY, 14.0)
	return n


## Both ends, hanging by so much; `away` m out toward you (the old one going, the new one coming).
func _show(away_by: float) -> void:
	var off := Vector3(away_by, -away_by * 0.5, 0)
	var way := (_z - _a).normalized()
	var side := Vector3.RIGHT
	var up := way.cross(side).normalized()
	if up.y < 0.0:
		up = -up
	for e in 2:
		var d := way if e == 0 else -way
		d = (d * cos(_hang) - up * sin(_hang)).normalized()
		var n := _back if e == 0 else _front
		n.transform = Transform3D(Basis(Vector3.UP.cross(d).normalized(), d.cross(Vector3.UP.cross(d).normalized()), d), (_a if e == 0 else _z) + off)
	_belt.position = off
	var x := Vector3.UP.cross(way).normalized()
	_quick.transform = Transform3D(Basis(x, way.cross(x), way), (_end() + _front.transform * Vector3(0, 0, _len())) * 0.5 - way * PITCH * 0.5)


## Where the two ends meet.
func _mid() -> Vector3:
	return (_a + _z) * 0.5 - Vector3(0, _a.distance_to(_z) * 0.5 * tan(SLACK), 0)


## The loose end of the back half.
func _end() -> Vector3:
	return _back.transform * Vector3(0, 0, _len())


func place() -> Array:
	var m := _mid()
	if step in ["pin"]:
		m = _end() if not _new else _mid()
	return [Vector3(m.x + 0.68, 0, m.z + 0.12), Vector3(-1, 0, 0), m + Vector3(0.44, 0.10, 0.03), m + Vector3(0, 0.012, 0.0), 34.0, 0.34]


func where() -> Vector3:
	return _mid()


func tick(_on: bool, dt: float) -> void:
	_hang = move_toward(_hang, _hang_to, dt * 3.5)
	var out := 0.0
	match step:
		"pin":
			var p := _end()
			_tool.visible = true
			_tool.transform = Transform3D(_back.basis, p)
			_knob.position.x = 0.012 * (1.0 - hold)
			_knob.rotation.x = 1.0 * r._h
			var screw := _tool.transform * Vector3(0.050 + 0.012 * (1.0 - hold), 0, 0)
			_work(screw, true, p)
			if through(r.swing(3.0)):
				r._play("tink")
				_bad.visible = false
				_tool.visible = false
				_hang_to = FALLS
				go("off" if _new else "join")
		"off":
			out = 0.42 * smoothstep(0.0, 1.0, hold)
			_work(_end() + Vector3(0.006, 0.02, 0), false, _mid())
			if through(r.haul(1.0, 2.6)):
				r._play("flop")
				go("on")
			_rattle()
		"on":
			out = 0.42 * (1.0 - smoothstep(0.0, 1.0, hold))
			_work(_end() + Vector3(0.006, 0.02, 0), false, _mid())
			if through(r.haul(-1.0, 2.6)):
				r._play("clunk", 1.4)
				go("join")
			_rattle()
		"join":
			_hang_to = lerpf(FALLS, SLACK, smoothstep(0.0, 1.0, hold))
			_hang = _hang_to
			_both()
			if through(r.haul(1.0, 2.4)):
				r._play("tink", 1.2)
				_quick.visible = true
				go("lock")
			_rattle()
		"lock":
			_both()
			r._creak(0.35 * hold)
			if through(r.haul(1.0, 1.6)):
				r._play("snick")
				r._rumble(0.4, 0.08)
				done()
	_show(out)
	if step in ["off", "on"]:
		_belt.visible = out < 0.40


func _rattle() -> void:
	if r._my != 0.0 and r._snd_ready("ratchet", 0.16):
		r._play("ratchet", randf_range(0.75, 0.95))


## Your left hand does it, in from the back of the bike, so your arm's not over it; the other one steadies the stay.
func _work(p: Vector3, turning: bool, by: Vector3) -> void:
	var palm := Basis(Vector3.RIGHT, 0.8 * r._h) * Vector3.DOWN if turning else Vector3(-0.75, -0.35, 0.1)
	var h := CareerHands.hold(0, "pinch", p, Vector3(-0.45, 0.25, -0.85), palm)
	r._hands(h, "pinch", "work", CareerHands.hold(1, "pinch", by + Vector3(0.004, -0.004, -0.10), Vector3(-0.40, 0.55, 0.70), Vector3(-0.8, 0.2, 0)), "pinch", "steady")


## An end in each hand.
func _both() -> void:
	var g := 0.050
	var a := _back.transform * Vector3(0.004, 0.004, _len() - g)
	var b := _front.transform * Vector3(0.004, 0.004, _len() - g)
	r._hands(CareerHands.hold(0, "pinch", a, Vector3(-0.40, 0.50, -0.75), Vector3(-0.8, 0.2, 0)), "pinch", "end_l",
		CareerHands.hold(1, "pinch", b, Vector3(-0.40, 0.50, 0.75), Vector3(-0.8, 0.2, 0)), "pinch", "end_r")


func words() -> Array:
	match step:
		"pin": return [["swing", "Push the pin out" if _new else "Push the broken link out"]]
		"off": return [["pull", "Pull the old chain off"]]
		"on": return [["push", "Feed the new one round"]]
		"join": return [["pull", "Draw the ends together"]]
		"lock": return [["pull", "Pull the quick link till it clicks"]]
	return []


func finish() -> void:
	var d := damage()
	if _new:
		d.fit("chain", str((d.s["fit"] as Dictionary).get("chain", "")))
	(d.s["broke"] as Dictionary).erase("chain")
	if not _new:                                  # (the worst of it's out: it won't go again in the next hundred yards)
		d.s["tired"]["chain"] = minf(d._of("tired", "chain"), 0.90)
	d._work_out(0.0)
	Career.event("part_fixed", {"part": "chain"})
