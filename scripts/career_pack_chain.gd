extends CareerFix
## A snapped chain, the bike on its back: the two loose ends pulled together, a quick link pushed through
## them, and a good pull till it clicks. A chain that's worn right out is still worn out: this gets you a
## good way further, a new one's at Evan's.
## (The bike's own chain isn't drawn meanwhile: this is one of its own, in links, so it can hang.)

const PITCH := 0.0127
const RING := 0.072                # how big round it runs at the front, and at the back
const COG := 0.046

var _out := -1.0
var _x := 0.0                      # how far to the side it runs
var _from := Vector3.ZERO          # where the loose run leaves the back end, and the ring
var _to := Vector3.ZERO
var _links: Array = []             # [[from the back: a node each], [from the ring]]
var _quick: Array = []             # its two halves


func begin() -> void:
	var b := r.world.bike
	var h := hub(false)
	var bb := r._in(b.global_transform * (b.rig["bb"] as Vector3))
	_out = signf(r._in(b.global_transform * Vector3(1, 0, 0)).x - r._in(b.global_position).x)
	var mid := part_at("chain", (h + bb) * 0.5, 0.8)
	_x = mid.x if mid.x < 1e6 else h.x + _out * 0.05
	r.lift_out("chain", mid, INF, mid if mid.x < 1e6 else h, self).visible = false
	var m := part_at("mech", h, 0.34)
	h.x = _x
	bb.x = _x
	var along := (bb - h).normalized()
	var up := Vector3.RIGHT.cross(along).normalized()
	up *= signf(up.y)
	# ---- what's still on it: round the ring, along underneath, round the cog, up to the derailleur
	var way: Array[Vector3] = []
	for i in 13:
		way.append(bb + (up * cos(PI * i / 12.0) + along * sin(PI * i / 12.0)) * RING)
	for i in 13:
		way.append(h + (-up * cos(PI * i / 12.0) - along * sin(PI * i / 12.0)) * COG)
	_from = h + up * COG
	if m.x < 1e6:                                 # (its lower wheel, uppermost now)
		_from = Vector3(_x, maxf(m.y + 0.05, h.y + COG), m.z)
		way.append(_from)
	_to = way[0]
	var k := CareerKit.new()
	var n := 0
	for i in way.size() - 1:
		var l := way[i].distance_to(way[i + 1])
		var c := maxi(roundi(l / PITCH), 1)
		for j in c:
			_link(k, way[i].lerp(way[i + 1], (j + 0.5) / c), way[i + 1] - way[i], n % 2 == 0)
			n += 1
	k.finish(self, "Chain", Transform3D.IDENTITY, 12.0)
	# ---- the two ends
	var half := int(_from.distance_to(_to) * 0.5 / PITCH)
	for e in 2:
		var row := []
		for i in half:
			var one := Node3D.new()
			add_child(one)
			k = CareerKit.new()
			_link(k, Vector3.ZERO, Vector3.BACK, i % 2 == 0)
			k.finish(one, "Link", Transform3D.IDENTITY, 12.0)
			row.append(one)
		_links.append(row)
	for e in 2:                                   # the quick link: a plate with a pin each
		var one := Node3D.new()
		add_child(one)
		k = CareerKit.new()
		var gold := Color("#c79a2e")
		k.bar("in_paint", gold, Vector3.ZERO, Vector3(0.0014, 0.0085, 0.0200))
		var pin := -0.0075 if e == 0 else 0.0075
		k.rod("in_paint", gold.lightened(0.2), Vector3(0, 0, pin), Vector3((-_out if e == 0 else _out) * 0.007, 0, pin), 0.0018, 8)
		k.finish(one, "Quick", Transform3D.IDENTITY, 12.0)
		one.visible = false
		_quick.append(one)
	step = "ends"
	_show()


static func _link(k: CareerKit, at: Vector3, way: Vector3, wide: bool) -> void:
	var z := way.normalized()
	var y := z.cross(Vector3.RIGHT).normalized()
	var bas := Basis(Vector3.RIGHT, y, z)
	var c := Color("#8b9092") if wide else Color("#5d6265")
	k.bar("in_paint", c, at, Vector3(0.0072 if wide else 0.0050, 0.0088, PITCH * 1.25), bas)


## Where the two loose ends are.
func _ends() -> Array:
	var way := (_to - _from).normalized()
	var mid := (_from + _to) * 0.5
	var t := smoothstep(0.0, 1.0, hold) if step == "ends" else 1.0
	var apart := lerpf(0.085, 0.0075, t) + (0.0025 * hold if step == "snap" else 0.0)
	var low := lerpf(0.085, 0.004, t)
	return [mid - way * apart + Vector3.DOWN * low, mid + way * apart + Vector3.DOWN * low * 0.8]


func _show() -> void:
	var e := _ends()
	for k in 2:
		var a := _from if k == 0 else _to
		var b: Vector3 = e[k]
		var row: Array = _links[k]
		# (its length's always the same: what it isn't pulled out to, it hangs)
		var slack := maxf(row.size() * PITCH - a.distance_to(b), 0.0)
		var c := (a + b) * 0.5 + Vector3.DOWN * (sqrt(slack * a.distance_to(b)) * 0.9 + 0.003)
		for i in row.size():
			var u := (i + 0.5) / row.size()
			var p := a.lerp(c, u).lerp(c.lerp(b, u), u)
			var z := (c - a).lerp(b - c, u).normalized()
			(row[i] as Node3D).transform = Transform3D(Basis(Vector3.RIGHT, z.cross(Vector3.RIGHT).normalized(), z), p)
	var mid: Vector3 = (e[0] + e[1]) * 0.5
	var z := ((e[1] as Vector3) - (e[0] as Vector3)).normalized()
	var bas := Basis(Vector3.RIGHT, z.cross(Vector3.RIGHT).normalized(), z)
	for k in 2:
		var q: Node3D = _quick[k]
		q.visible = step in ["link", "snap"]
		var off := lerpf(0.045 if k == 0 else 0.022, 0.0042, hold if step == "link" else 1.0)
		q.transform = Transform3D(bas, mid + Vector3((_out if k == 0 else -_out) * off, 0, 0))


func place() -> Array:
	var mid := (_from + _to) * 0.5
	var k: Array = r.down_at(mid, Vector3(_out, 0, 0), 0.58)
	return [k[0], k[1], k[2], mid + Vector3(0, -0.02, 0), 50.0, 0.0]


func where() -> Vector3:
	return (_from + _to) * 0.5


func tick(_on: bool, _dt: float) -> void:
	match step:
		"ends":
			var was := hold
			if through(r.haul(1.0, 2.6)):
				r._play("tink", 0.8)
				go("link")
			elif int(was * 9.0) != int(hold * 9.0):
				r._play("ratchet", randf_range(1.5, 1.8))
		"link":
			if through(r.haul(-1.0, 2.2)):
				r._play("tink", 1.2)
				go("snap")
		"snap":
			var by := r.haul(1.0, 3.0)
			if by > 0.0 and r._snd_ready("spoke", 0.5):
				r._play("spoke", 0.7)
			if through(by):
				step = "whole"
				r._play("snick", 0.8)
				r._rumble(0.8, 0.1)
				_show()
				done()
	_show()
	_hold_it()


func _hold_it() -> void:
	var e := _ends()
	var way := (_to - _from).normalized()
	var a: Vector3 = (e[1] as Vector3) + way * 0.016      # the ring's end (toward the front)
	var b: Vector3 = (e[0] as Vector3) - way * 0.016
	var i_front := 0 if _out < 0.0 else 1                 # (which of your hands is on that side)
	var h := [null, null]
	h[i_front] = CareerHands.hold(i_front, "pinch", a, Vector3(-_out * 0.9, -0.35, 0.45), Vector3(0, -0.5, 0.8))
	h[1 - i_front] = CareerHands.hold(1 - i_front, "pinch", b, Vector3(-_out * 0.9, -0.35, -0.45), Vector3(0, -0.5, -0.8))
	if step == "link":                                    # one hand holds them, the other has the link
		var q: Vector3 = (_quick[0] as Node3D).position
		h[1 - i_front] = CareerHands.hold(1 - i_front, "pinch", q + Vector3(_out * 0.004, 0, -0.004), Vector3(-_out, -0.2, -0.35), Vector3(-_out * 0.3, -0.7, -0.4))
	r._hands(h[0], "pinch", "c_l", h[1], "pinch", "c_r")


func words() -> Array:
	match step:
		"ends": return [["pull", "Pull the two ends together"]]
		"link": return [["push", "Push the quick link through"]]
		"snap": return [["pull", "Pull it tight till it clicks"]]
	return []


func finish() -> void:
	var d := damage()
	for book in ["broke", "heard"]:
		(d.s[book] as Dictionary).erase("chain")
	# (worn out is when it goes: a link doesn't make it new, but it isn't to go again round the next corner)
	d.s["tired"]["chain"] = minf(d._of("tired", "chain"), 0.88)
	d._work_out(0.0)
	Career.event("part_fixed", {"part": "chain"})
