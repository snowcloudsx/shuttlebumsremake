class_name CareerEvan
extends RefCounted
## What Evan's hands do in his shop (CareerPerson asks every frame): truing the wheel in the stand,
## leaning on the counter, laying the shovel on it and sliding it over, turning his phone up to watch
## the clip and putting it back face down. Everything he touches is really in his hand; the wheel
## turns because he turns it.
##
## Points are in his own space: x his right, y up, -z ahead. A hand: [CareerHands.hold(..), shape, key, seconds].

const RIM := 0.290                 # the wheel's, to where a hand goes round it
const TOP := 0.93                  # the bench
const COUNTER := 1.04
const CYCLE := 8.2                 # s: spin it, watch it, stop it, turn a nipple
const KEY_AT := Vector3(2.02, TOP + 0.006, 1.93)       # the spoke key, when he puts it down (shop space)
const PHONE_AT := Vector3(2.70, TOP + 0.006, 1.99)     # the phone, face down
const SHOVEL_AT := Vector3(-2.85, 0.0, 0.94)           # leaning on his side of the counter

var p: CareerPerson
var shop: CareerShop
var eyes := Vector3.INF            # what he's looking at

var _key: Node3D
var _phone: Node3D
var _screen: MeshInstance3D
var _has_key := true
var _t := 0.0                      # into the cycle
var _rot := 0.0                    # the wheel's turn, his way round
var _spin := 0.0
var _rot_a := 0.0
var _rot_b := 0.0
var _stage := ""
var _clip: Array[ImageTexture] = []
var _in: Transform3D               # shop space -> his
var _was := ""


func _init(who: CareerPerson, s: CareerShop) -> void:
	p = who
	shop = s
	var k := CareerKit.new()
	_key = Node3D.new()
	shop.add_child(_key)
	k.ring("in_paint", Color("#a8272b"), Vector3.ZERO, Vector3.BACK, 0.013, 0.0045, 14, 5)
	k.bar("in_paint", Color("#8b9092"), Vector3(0, 0.015, 0), Vector3(0.011, 0.010, 0.008))
	k.finish(_key, "Key", Transform3D.IDENTITY, 20.0)
	_phone = Node3D.new()
	shop.add_child(_phone)
	CareerPerson.phone_body(k)
	k.finish(_phone, "Phone", Transform3D.IDENTITY, 40.0)
	_screen = MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.066, 0.138)
	_screen.mesh = q
	_screen.transform = Transform3D(Basis(Vector3.BACK, -PI / 2), Vector3(0, 0, 0.0052))      # its top toward his thumb
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color("#0c0d0f")
	_screen.material_override = m
	_phone.add_child(_screen)
	_phone.visible = false


## The two hands for this frame; empty when he isn't at anything here.
func hands(dt: float) -> Array:
	_in = p.global_transform.affine_inverse() * shop.global_transform
	eyes = Vector3.INF
	if p.pose != _was:
		_was = p.pose
		if p.pose == "work":
			_t = 3.9
			_stage = ""
	_phone.visible = str(Career.flag("evan_at", "")) == "bench"
	if not p.pose in ["watch", "unwatch"]:
		_phone.transform = _face_down()
		_dark()
	if not _has_key:
		_key.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2), KEY_AT)
	match p.pose:
		"work": return _work(dt)
		"counter": return _counter()
		"slide": return _slide(p.pose_t)
		"watch": return _watch(p.pose_t)
		"unwatch": return _unwatch(p.pose_t)
	return []


# ------------------------------------------------------------------ the wheel

## A point on the rim, `a` round from his right.
func _on_rim(a: float, r := RIM) -> Vector3:
	return _in * shop._wheel.position + Vector3(cos(a), sin(a), 0) * r


func _rim_hand(a: float) -> Transform3D:
	var out := Vector3(cos(a), sin(a), 0)
	return CareerHands.on_bar(0, "grip", _on_rim(a), Vector3(-out.y, out.x, 0), Vector3(0.25, 0, -1), -out)


## His fingers on the key lying on the bench.
func _at_key() -> Transform3D:
	return CareerHands.hold(1, "pinch", _in * KEY_AT + Vector3(0, 0.004, 0), Vector3(-0.1, -0.75, -0.65), Vector3(-0.2, -0.6, 0.75))


func _work(dt: float) -> Array:
	if not _has_key:                       # pick the spoke key up first
		if p.hands.there(1, "key_up"):
			_has_key = true
		eyes = _in * KEY_AT
		return [[_rest(0), "flat", "rest", 0.4], [_at_key(), "pinch", "key_up", 0.45]]
	_t = fposmod(_t + dt, CYCLE)
	var stage := "reach" if _t < 0.55 else "pull" if _t < 0.90 else "coast" if _t < 3.75 else "brake" if _t < 4.15 else "true"
	var a0 := deg_to_rad(148.0)
	var pull := deg_to_rad(52.0)
	if stage != _stage:
		_stage = stage
		_rot_a = _rot
		match stage:
			"coast": _spin = 2.0 * pull / 0.35
			"brake":                              # to a stop with a nipple by the key
				var step := TAU / 16.0
				_rot_b = ceilf((_rot + _spin * 0.2) / step) * step
	var left: Array
	match stage:
		"reach":
			left = [_rim_hand(a0), "grip", "rim_up", 0.5]
		"pull":
			var u := (_t - 0.55) / 0.35
			_rot = _rot_a + pull * u * u
			left = [_rim_hand(a0 + pull * u * u), "grip", "rim_up", 0.5]
		"coast":
			_rot += _spin * dt
			_spin *= exp(-0.42 * dt)
			if _t < 3.3:
				left = [_rest(0), "flat", "rest", 0.55]
			else:
				left = [_rim_hand(deg_to_rad(188.0)).translated(Vector3(-0.035, 0, 0.02)), "relax", "near_rim", 0.42]
		"brake":
			var u := (_t - 3.75) / 0.40
			_rot = lerpf(_rot_a, _rot_b, 1.0 - (1.0 - u) * (1.0 - u))
			left = [_rim_hand(deg_to_rad(188.0)), "grip", "rim_low", 0.15]
		_:
			_rot = _rot_b
			left = [_rim_hand(deg_to_rad(188.0)), "grip", "rim_low", 0.15]
	shop._wheel.rotation.z = -_rot
	# the key: on the nipple nearest his right hand, quarter turns, off and round again between them
	var a := -PI / 4
	var out := Vector3(cos(a), sin(a), 0)
	var tang := Vector3(-out.y, out.x, 0)
	var nip := _on_rim(a, RIM - 0.030)
	var on := 0.0
	var turn := 0.0
	if _t > 4.75 and _t < 7.6:
		var u := fposmod(_t - 4.75, 0.95) / 0.95
		on = 1.0 - smoothstep(0.62, 0.72, u) * (1.0 - smoothstep(0.92, 1.0, u))
		turn = lerpf(-0.55, 0.55, smoothstep(0.10, 0.58, u)) if u < 0.66 else lerpf(0.55, -0.55, smoothstep(0.70, 0.94, u))
	var by := _t > 4.25 and _t < 7.75
	var at := nip + (Vector3(0, 0, 0.022) * (1.0 - on) if by else Vector3(0.05, -0.05, 0.13))
	var right := CareerHands.hold(1, "pinch", at, Vector3(0.0, 0.12, -1), Basis(out, turn) * -tang)
	var h := p.hands.hand(1)                  # (the key goes where his fingers are)
	var kb := h.basis * Basis(Vector3.RIGHT, PI / 2)
	_key.transform = _in.affine_inverse() * Transform3D(kb, CareerHands.touch(1, "pinch", h))
	eyes = nip if stage == "true" else _on_rim(deg_to_rad(80.0), RIM * 0.9)
	return [left, [right, "pinch", "key_on" if by else "key_off", 0.45]]


## A hand flat on the bench's edge.
func _rest(i: int) -> Transform3D:
	var s := -1.0 if i == 0 else 1.0
	return CareerHands.hold(i, "flat", Vector3(s * 0.31, TOP, (_in * Vector3(0, 0, 1.93)).z), Vector3(-s * 0.25, 0, -1), Vector3.DOWN)


# ------------------------------------------------------------------ the counter, the shovel

func _lean(i: int) -> Transform3D:
	var s := -1.0 if i == 0 else 1.0
	return CareerHands.hold(i, "flat", Vector3(s * 0.27, COUNTER, (_in * Vector3(0, 0, 0.55)).z), Vector3(-s * 0.35, 0, -1), Vector3.DOWN)


func _counter() -> Array:
	var right := [_lean(1), "flat", "counter", 0.5]
	if p.talking:                             # a hand that helps the words along
		right = p.talk_hand(Vector3(0.20, 1.21, -0.42))
	return [[_lean(0), "flat", "counter", 0.5], right]


## The shovel before he's touched it: blade on the floor, its handle over the counter's edge beside him.
static func shovel_lean() -> Transform3D:
	return Transform3D(Basis(Vector3.RIGHT, -0.235), SHOVEL_AT)


## By where he has it (1.1 m up the shaft), how far it's tipped over to his right, and how flat it is.
func _shovel_at(at: Vector3, tip: float, flat: float) -> Transform3D:
	var b := Basis(Vector3.BACK, -tip)
	b = Basis(b.y, -flat * PI / 2) * b
	return Transform3D(b, at - b * Vector3(0, 1.10, 0.012))


func _slide(t: float) -> Array:
	var z0 := (_in * Vector3(0, 0, 0.50)).z
	var first := _in * shovel_lean()
	var y := COUNTER + 0.006
	var keys := [
		[0.50, first],
		[0.95, _shovel_at(Vector3(0.46, 1.33, -0.24), 0.75, 0.0)],
		[1.35, _shovel_at(Vector3(0.36, 1.24, -0.34), PI / 2, 0.35)],
		[1.70, _shovel_at(Vector3(0.30, y, z0), PI / 2, 1.0)],
		[1.95, _shovel_at(Vector3(0.30, y, z0), PI / 2, 1.0)],
		[2.50, _shovel_at(Vector3(0.30, y, z0 - 0.25), PI / 2, 1.0)],
		[2.90, _shovel_at(Vector3(0.30, y, z0 - 0.31), PI / 2, 1.0)]]
	var xf: Transform3D = keys[-1][1]
	for k in keys.size() - 1:
		if t < keys[k + 1][0]:
			var u := clampf((t - keys[k][0]) / (keys[k + 1][0] - keys[k][0]), 0.0, 1.0)
			u = 1.0 - (1.0 - u) * (1.0 - u) if k == keys.size() - 2 else smoothstep(0.0, 1.0, u)
			xf = (keys[k][1] as Transform3D).interpolate_with(keys[k + 1][1], u)
			break
	shop._shovel.transform = _in.affine_inverse() * xf
	eyes = xf * Vector3(0, 0.8, 0) if t < 2.3 else Vector3.INF
	var right: Array
	var left: Array = [_lean(0), "flat", "counter", 0.5]
	if t < 1.55:                               # his fist round the shaft
		var g := CareerHands.on_bar(1, "grip", Vector3(0, 1.10, 0.012), Vector3.UP, Vector3(-0.25, 0, -1), Vector3(-1, 0, 0))
		right = [xf * g, "grip", "shaft", 0.48]
	elif t < 2.55:                             # both palms on it, and over it goes
		right = [CareerHands.hold(1, "flat", xf * Vector3(0, 1.10, 0.030), Vector3(-0.25, 0, -1), Vector3.DOWN), "flat", "push", 0.28]
	else:
		right = [_lean(1), "flat", "counter", 0.5]
	if t > 1.35 and t < 2.55:
		left = [CareerHands.hold(0, "flat", xf * Vector3(0, 0.58, 0.030), Vector3(0.25, 0, -1), Vector3.DOWN), "flat", "push", 0.35]
	return [left, right]


# ------------------------------------------------------------------ the phone

## On the bench, screen down (shop space).
func _face_down() -> Transform3D:
	var x := Vector3(-0.94, 0, 0.34).normalized()          # its top, away to his right
	return Transform3D(Basis(x, Vector3.DOWN.cross(x), Vector3.DOWN), PHONE_AT)


## Up in front of him, the screen to his face (his space).
func _to_face() -> Transform3D:
	var at := Vector3(-0.03, 1.205 + 0.004 * sin(p._t * 1.3), -0.40)
	var z := (Vector3(0, 1.60, -0.10) - at).normalized()
	var up := Vector3(0.10, 1, 0)
	var x := (up - z * z.dot(up)).normalized()
	return Transform3D(Basis(x, z.cross(x), z), at)


func _hand_on(phone: Transform3D) -> Transform3D:
	return phone * CareerHands.PHONE.affine_inverse()


func _turn(u: float) -> Transform3D:
	var k := smoothstep(0.0, 1.0, u)
	var t := (_in * _face_down()).interpolate_with(_to_face(), k)
	t.origin += Vector3(0, 0.05, 0.03) * sin(k * PI)
	return t


func _watch(t: float) -> Array:
	var right: Array
	if t < 0.45 and _has_key:                 # the key goes down first
		right = [_at_key(), "pinch", "key_down", 0.42]
		_key.position = _in.affine_inverse() * CareerHands.touch(1, "pinch", p.hands.hand(1))
	else:
		_has_key = false
		right = [_rest(1), "flat", "rest", 0.45]
	var ph := _turn((t - 0.5) / 0.75) if t > 0.5 else _in * _face_down()
	_phone.transform = _in.affine_inverse() * ph
	eyes = ph.origin
	for k: float in [1.45, 5.2]:               # play; and again
		if t > k and t < k + 0.55:
			var near := ph * Vector3(0.0, 0.0, 0.006 + 0.03 * absf((t - k) - 0.33))
			right = [CareerHands.hold(1, "point", near, Vector3(-0.55, 0.25, -0.75), Vector3(-0.65, -0.55, 0.3)), "point", "tap", 0.30]
	_play(t - 1.80)
	return [[_hand_on(ph), "phone", "phone", 0.46], right]


func _unwatch(t: float) -> Array:
	var ph := _turn(1.0 - clampf(t / 0.75, 0.0, 1.0))
	_phone.transform = _in.affine_inverse() * ph
	eyes = ph.origin
	_dark()
	if t > 0.95:
		p.pose = "work"
	return [[_hand_on(ph), "phone", "phone", 0.3], [_rest(1), "flat", "rest", 0.45]]


func _dark() -> void:
	var m := _screen.material_override as StandardMaterial3D
	m.albedo_texture = null
	m.albedo_color = Color("#0c0d0f")
	_clip = []


## Your run on Unit Nine, on his screen.
func _play(t: float) -> void:
	if t < 0.0:
		return
	var m := _screen.material_override as StandardMaterial3D
	if _clip.is_empty() and m.albedo_color != Color("#5b7f8f"):
		_clip = CareerClip.frames(6)
	m.albedo_color = Color.WHITE if not _clip.is_empty() else Color("#5b7f8f")
	if not _clip.is_empty():
		# (it's twenty-odd seconds: he skips to the end of it, and there again the second time)
		var s := fposmod(t, 3.75) + maxf(_clip.size() / CareerClip.FPS - 7.0, 0.0)
		m.albedo_texture = _clip[mini(int(s * CareerClip.FPS), _clip.size() - 1)]
