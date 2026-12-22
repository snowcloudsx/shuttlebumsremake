class_name CareerStranger
extends CareerBuddy
## Somebody you don't know at the Pit (chapter 2): queues at the top, rides the line his own way,
## climbs back out and queues again. CareerStrangers runs the queue and says who goes. Run into one
## and he comes off like you do: a Ragdoll in his clothes and his bike as a loose body; then he gets
## up, picks the bike up and carries on.
##
## The way round is one loop, the same for all of them: his place at the front of the queue, down the
## line, over to the climb, up it and back to that place. `s` on it is metres down the Pit's line
## (CareerPit.s_of) as far as the climb, then metres further along.

const QUEUE_LAT := 2.6             # m right of the line: where they wait
const FRONT := 2.0                 # s of the front of the queue
const GAP := 2.7                   # m from one to the next
const TURN := 201.0                # s where the line meets the climb (CareerLand.CLIMB's foot)
const PUSH_FROM := 208.0           # along the loop, just round the turn: where he gets off to push it back up
const TEXT_AT := 10.0              # m past the second landing: as soon as he can stop
const UP_S := 2.0                  # s getting to his feet
const LIFT_S := 1.0                # s standing the bike up

static var _loop: Array = []       # [points, s of each]

var who := {}                      # CareerStrangers.WHO
var crew: Node3D                   # CareerStrangers
var stage := ""                    # "" riding or waiting; "down", "up", "walk", "lift"
var laps := 0
var text_t := -1.0                 # s left stopped on the landing with his phone (-1: not this lap yet)
var ragdoll: Ragdoll
var wreck: RigidBody3D
var _st_t := 0.0
var _from := {}                    # getting up: how he lay
var _x0 := Transform3D()           # standing the bike up: from, to
var _x1 := Transform3D()
var _top := 1.0                    # the side its bars lie on (1 right, -1 left)
var _wob := 0.0
var landings: Array = []           # [s, how hard] of every jump he's come down from (the test reads it)
var _apart := false                # he's clear of his bike: they knock into each other again
var _phone: Node3D
var _phone_k := 0.0
var _aside := 0.0


static func make(w: CareerWorld, c: Node3D, his: Dictionary) -> CareerStranger:
	var s := CareerStranger.new()
	s.name = "Stranger " + str(his["id"])
	s.who = his
	s.crew = c
	s._lip_min = 0.72
	var p := CareerPerson.create(str(his["id"]), his["look"])
	p.ground = func(x: float, z: float) -> float: return w.terrain.get_height(x, z)
	c.add_child(p)
	p.show_person(false)
	dress(s, w, p, his["look"], str(his["bike"]), str(his["frame"]))
	s._phone = Node3D.new()
	s.add_child(s._phone)
	var k := CareerKit.new()
	CareerPerson.phone_body(k)
	k.finish(s._phone, "Phone", Transform3D.IDENTITY, 40.0)
	s._phone.hide()
	return s


# ------------------------------------------------------------------ the way round

static func loop() -> Array:
	if not _loop.is_empty():
		return _loop
	var way := PackedVector3Array()
	var s := FRONT
	while s < TURN - 3.0:
		var p := CareerPit.at(s, QUEUE_LAT * (1.0 - smoothstep(FRONT, 11.0, s)))
		way.append(Vector3(p.x, 0, p.y))
		s += 1.0
	for p: Vector3 in CareerMap.line(CareerLand.CLIMB):
		if p.x < -3.0 or p.z < 0.0:            # (its last metres go to the start: they go to the queue)
			way.append(Vector3(p.x, 0, p.z))
	var front := CareerPit.at(FRONT, QUEUE_LAT)
	for p: Vector2 in [Vector2(-1.5, 105.3), Vector2(0.9, 104.9), Vector2(2.4, 103.4), front + Vector2(0, 7.0), front + Vector2(0, 4.0), front]:
		way.append(Vector3(p.x, 0, p.y))
	var half := PackedFloat32Array()
	half.resize(way.size())
	var pts: PackedVector3Array = _smooth(way, half)[0]
	var ls := PackedFloat32Array()
	var at := FRONT
	for i in pts.size():
		if i > 0:
			at = CareerPit.s_of(pts[i]) if pts[i].z > Z_TURN and i < pts.size() / 2 else at + Vector2(pts[i].x - pts[i - 1].x, pts[i].z - pts[i - 1].z).length()
		ls.append(at)
	_loop = [pts, ls]
	return _loop

const Z_TURN := CareerPit.Z0 - TURN + 4.0


static func loop_end() -> float:
	return (loop()[1] as PackedFloat32Array)[-1]


## Into the queue, `place` from the front (nobody's looking).
func queue_up(place: int) -> void:
	_drop_all()
	_ride()
	_s = _len[-1] - place * GAP
	_set_down()
	_place()
	_pose(0.0)


## Onto the loop: from the queue, or from where he and his bike are.
func _ride() -> void:
	job = "loop"
	done = false
	_run = true
	_then = Callable()
	_wait = 0.0
	var j: Array = CareerPit.layout()["jumps"]
	var up := float(who["climb"])
	var end := loop_end()
	_speeds = CareerPeople._pit_speeds(j[0], j[1]) + [[float(j[2]["foot"]), 11.0], [float(j[2]["end"]) + 1.0, 12.0],
		[float(j[2]["end"]) + 14.0, 7.5], [TURN - 4.0, 4.6], [TURN + 8.0, up], [end - 14.0, up], [end, 2.2]]
	_lips = []
	for i in 3:
		var l := CareerPeople._lip(CareerPit.LINE, i, j[i])
		if i == 0:
			l["v"] = float(l["v"]) * float(who["kicker"])
		_lips.append(l)
	_lay([[(loop()[0] as PackedVector3Array).duplicate(), 0.0]], (loop()[1] as PackedFloat32Array).duplicate())


## Why go round? He gets off at the bottom and pushes it straight back up the middle of the line.
func _push_up() -> void:
	stage = "push"
	var out := PackedVector3Array()
	var s := TURN - 4.0
	while s > 13.0:
		var a := CareerPit.at(s, _push_lat(s))
		out.append(Vector3(a.x, 0, a.y))
		s -= 1.5
	for a: Vector2 in [CareerPit.at(9.0, -2.9), CareerPit.at(1.0, -3.1), Vector2(-3.0, 103.6), Vector2(-2.6, 105.2)]:
		out.append(Vector3(a.x, 0, a.y))
	push(out, 1.75, func() -> void:
		man.show_person(false)
		stage = ""
		riding = true
		speed = 0.0
		_dab = 1.0
		_show()
		_ride()
		_wait = 0.6)


## Round the lips he can't get a wheel up, else up the middle.
func _push_lat(s: float) -> float:
	var lat := 0.55
	for j: Dictionary in CareerPit.layout()["jumps"]:
		if j["id"] == "pit_stepdown":
			lat = lerpf(lat, 3.4, smoothstep(float(j["knuckle"]) + 5.0, float(j["knuckle"]), s) * smoothstep(float(j["foot"]) - 3.0, float(j["foot"]) + 1.0, s))
	return lat


func _back_up(dt: float) -> void:
	_pushing(dt)
	# somebody's coming down at him: he leans over a bit. He doesn't stop.
	var near: bool = crew.coming(self)
	_aside = move_toward(_aside, 1.0 if near else 0.0, dt * 0.9)
	if not man.going.is_empty():
		var s := CareerPit.s_of(man.going[0])
		if s > 14.0:
			var a := CareerPit.at(s, _push_lat(s) + 1.5 * _aside)
			man.going[0] = Vector3(a.x, 0, a.y)


## Where he is on the loop (s).
func along() -> float:
	if stage == "push":
		return CareerPit.s_of(_x.origin)
	return _ls[_at(_s)] if _ls.size() > 1 else 0.0


## At the front, foot down.
func ready_to_go() -> bool:
	return stage == "" and done


func go() -> void:
	done = false
	laps += 1
	text_t = -1.0
	_ride_again()


func _ride_again() -> void:
	here = false                               # (the loop from its start: he's standing on it)
	_ride()
	here = true
	_s = 0.0
	_lat = 0.0
	_lat_was = 0.0


func _room() -> float:
	var left := _len[-1] - _s
	if float(who["text"]) > 0.0 and text_t != 0.0:           # stops on a landing to look at his phone
		var to := float(CareerPit.jump("pit_table")["end"]) + TEXT_AT - along()
		if to > -3.0 and to < 60.0:
			left = minf(left, maxf(to, 0.0))
	if who.get("pushes", false) and along() < PUSH_FROM + 6.0:     # (he's not going round: he stops there)
		left = minf(left, maxf(PUSH_FROM - along(), 0.0))
	return minf(left, crew.room(self))


func _down(hard: float) -> void:
	landings.append([snappedf(along(), 1.0), snappedf(hard, 0.1)])
	if hard > 5.0 or (float(who["kicker"]) < 1.0 and along() < 80.0):
		_wob = 1.0
		_squat = 0.95
		if world._thud:
			world._thud.global_position = _x.origin
			world._thud.play()
		if float(who["kicker"]) < 1.0 and along() < 80.0:       # "cases the kicker, laughs, and rides off"
			_laughs()


static var _ha: AudioStreamWAV
var _laugh: AudioStreamPlayer3D
var laughs := 0

func _laughs() -> void:
	if _ha == null:
		_ha = _laugh_sound()
	if _laugh == null:
		_laugh = AudioStreamPlayer3D.new()
		_laugh.stream = _ha
		_laugh.unit_size = 7.0
		_laugh.max_distance = 110.0
		_laugh.position = Vector3(0, 1.1, 0)
		_body.add_child(_laugh)
	laughs += 1
	_laugh.pitch_scale = randf_range(0.95, 1.06)
	get_tree().create_timer(0.55).timeout.connect(_laugh.play)


## Six "ha"s inside a full-face helmet, running down as his breath does.
static func _laugh_sound() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var ph := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	var lp := 0.0
	for i in 48000:
		var t := i / 32000.0
		var amp := 0.0
		var breath := 0.0
		var hz := 180.0
		for n in 6:
			var u := (t - 0.02 - 0.205 * n - 0.006 * n * n) / 0.15
			if u > -0.35 and u < 0.0:
				breath = 0.5 * (1.0 - absf(u + 0.17) / 0.18)
			if u >= 0.0 and u < 1.0:
				amp = pow(sin(PI * pow(u, 0.55)), 1.3) * (1.0 - 0.11 * n)
				hz = (232.0 - 13.0 * n) * (1.06 - 0.16 * u)
		ph = fposmod(ph + hz / 32000.0, 1.0)
		var src := (1.0 - 2.0 * ph) * amp + rng.randf_range(-1.0, 1.0) * (0.10 * amp + 0.22 * maxf(breath, 0.0))
		# an open "a": two resonances
		var y1 := src * 0.03 + 1.9614 * a1 - 0.9800 * b1
		b1 = a1
		a1 = y1
		var y2 := src * 0.05 + 1.9240 * a2 - 0.9760 * b2
		b2 = a2
		a2 = y2
		lp = lerpf(lp, y1 * 0.6 + y2 * 0.55, 0.42)              # (the helmet)
		f.append(clampf(lp * 0.30, -1.0, 1.0))
	return CareerWorld._wav(f)


# ------------------------------------------------------------------ every frame

func _process(dt: float) -> void:
	if not here:
		return
	match stage:
		"":
			if text_t < 0.0 and float(who["text"]) > 0.0 and speed < 0.3 and absf(along() - float(CareerPit.jump("pit_table")["end"]) - TEXT_AT) < 3.0:
				text_t = float(who["text"])
			elif text_t > 0.0:
				text_t = maxf(text_t - dt, 0.0)
			_wob = move_toward(_wob, 0.0, dt * 0.9)
			if _wob > 0.0 and speed > 1.0:
				_roll += sin(_t * 13.0) * _wob * 1.6 * minf(dt, 0.05)
			super(dt)
			if who.get("pushes", false) and speed < 0.05 and absf(along() - PUSH_FROM) < 6.0:
				_push_up()
		"down": _lying(minf(dt, 0.1))
		"up": _getting_up(minf(dt, 0.1))
		"walk":
			_put_bike()
		"lift": _lifting(minf(dt, 0.1))
		"push": _back_up(minf(dt, 0.1))
	# riding up behind you he can be right where your camera is: don't look out from inside his helmet
	var cam := get_viewport().get_camera_3d()
	visible = cam == null or cam.global_position.distance_to(_x.origin + _x.basis.y * 0.9) > 1.35


func _pose(dt: float) -> void:
	super(dt)
	var on := text_t > 0.4 and _dab > 0.9
	_phone_k = move_toward(_phone_k, 1.0 if on else 0.0, dt * 2.2)
	_phone.visible = _phone_k > 0.35 and _body.visible
	if _phone_k <= 0.0 or _body.trick.is_empty():
		return
	var k := smoothstep(0.0, 1.0, _phone_k)
	var hand := Vector3(0.13, 0.90, -0.12)
	_body.trick["hand_off"] = Vector2(0.0, k)
	_body.trick["hand_at"] = [Vector3.ZERO, hand]
	_body.gaze = _body.gaze.lerp((hand + Vector3(0, 0.02, -0.05) - Vector3(0, 1.25, 0.05)).normalized(), k).normalized()
	_body.update_pose()
	_phone.global_transform = _x * Transform3D(Basis(Vector3.RIGHT, -0.75) * Basis(Vector3.BACK, PI * 0.5), hand + Vector3(-0.01, 0.045, -0.055))


# ------------------------------------------------------------------ knocked off

## Off the bike with this much speed (world, m/s) and spin.
func knock(v: Vector3, spin: Vector3) -> void:
	if stage == "push":                        # (he was walking it: as he goes down he's off his feet anyway)
		man.going = []
		man.holds = []
		man.show_person(false)
		_body.visible = true
		_dab = 1.0
		_pose(0.016)
	elif stage != "" or not riding:
		return
	stage = "down"
	_st_t = 0.0
	_air = false
	speed = 0.0
	riding = false
	_phone.hide()
	_phone_k = 0.0
	text_t = 0.0
	ragdoll = Ragdoll.new()
	ragdoll.process_mode = Node.PROCESS_MODE_PAUSABLE
	world.main.add_child(ragdoll)
	ragdoll.build(_body, v, spin, _x.origin + _x.basis.y * 0.5)
	wreck = RigidBody3D.new()
	wreck.mass = 15.0
	wreck.collision_layer = 4
	wreck.collision_mask = 1 | 2 | 4
	wreck.continuous_cd = true
	wreck.angular_damp = 0.6
	var pm := PhysicsMaterial.new()
	pm.friction = 0.7
	pm.bounce = 0.15
	wreck.physics_material_override = pm
	var r := float(_rig["r"])
	for w: float in [float((_rig["hub_rear"] as Vector3).z), float((_rig["hub_front"] as Vector3).z)]:
		var cy := CylinderShape3D.new()
		cy.radius = r
		cy.height = 0.06
		_shape(cy, Transform3D(Basis(Vector3.BACK, PI * 0.5), Vector3(0, 0, w)))
	for b: Array in [[Vector3(0.06, 0.42, 0.7), Vector3(0, 0.22, 0)], [Vector3(0.74, 0.05, 0.06), Vector3(0, 0.62, -0.42)], [Vector3(0.34, 0.05, 0.12), Vector3(0, 0.0, 0.05)]]:
		var bx := BoxShape3D.new()
		bx.size = b[0]
		_shape(bx, Transform3D(Basis(), b[1]))
	world.main.add_child(wreck)
	wreck.global_transform = _x
	# he goes over the bars and it's left behind, off to one side
	var out := _x.basis.x * (1.0 if randf() < 0.5 else -1.0)
	wreck.linear_velocity = v * 0.62 + Vector3(out.x, 0.0, out.z) * 1.6
	wreck.angular_velocity = spin + _x.basis.z * randf_range(-2.5, 2.5) + Vector3.UP * randf_range(-1.5, 1.5)
	for b: RigidBody3D in ragdoll.bodies.values():
		wreck.add_collision_exception_with(b)       # (he starts inside it: till he's clear)
	_apart = false
	world.main.ride_audio.crash_audio(ragdoll, wreck)
	_show()


func _shape(s: Shape3D, at: Transform3D) -> void:
	var cs := CollisionShape3D.new()
	cs.shape = s
	cs.transform = at
	wreck.add_child(cs)


func _drop_all() -> void:
	if is_instance_valid(ragdoll):
		ragdoll.queue_free()
	if is_instance_valid(wreck):
		wreck.queue_free()
	ragdoll = null
	wreck = null
	stage = ""
	_wob = 0.0
	text_t = 0.0
	man.holds = []
	man.show_person(false)


func gone() -> void:
	_drop_all()
	_phone.hide()
	super()


func _follow_wreck() -> void:
	if wreck:
		_x = wreck.get_global_transform_interpolated()
	_put_bike()


func _lying(dt: float) -> void:
	_st_t += dt
	_follow_wreck()
	var chest: RigidBody3D = ragdoll.bodies["torso"]
	if not _apart and _clear_of_it():
		_apart = true
		for b: RigidBody3D in ragdoll.bodies.values():
			wreck.remove_collision_exception_with(b)
	if (_st_t > float(who["lies"]) and chest.linear_velocity.length() < 0.4) or _st_t > 8.0:
		_begin_up()


func _clear_of_it() -> bool:
	for b: RigidBody3D in ragdoll.bodies.values():
		if b.global_position.distance_to(wreck.global_position) < 0.95:
			return false
	return true


func _end_of(n: String, top: bool) -> Vector3:
	var b: RigidBody3D = ragdoll.bodies[n]
	var s: Array = _body.seg[n]
	var h := (s[0] as Vector3).distance_to(s[1]) * 0.5
	return b.get_global_transform_interpolated() * Vector3(0, h if top else -h, 0)


## His own body takes over from the ragdoll, lying just as it lies.
func _begin_up() -> void:
	stage = "up"
	_st_t = 0.0
	var pel := _end_of("torso", false)
	var neck := _end_of("torso", true)
	var chest: Basis = (ragdoll.bodies["torso"] as RigidBody3D).global_basis
	var prone := (-chest.z).y < 0.0
	var dir := (neck - pel) * (1.0 if prone else -1.0)      # up off his hands, or sat up toward his feet
	dir.y = 0.0
	if dir.length() < 0.05:
		dir = -chest.z
		dir.y = 0.0
	dir = dir.normalized()
	man.show_person(true)
	man.put(Transform3D(Basis(Vector3.UP, atan2(-dir.x, -dir.z)), Vector3(pel.x, world.terrain.get_height(pel.x, pel.z), pel.z)), "stand")
	man.set_process(false)
	var inv := man.global_transform.affine_inverse()
	_from = {"pel": inv * pel, "neck": inv * neck, "prone": prone}
	for sn: String in ["l", "r"]:
		_from["hand_" + sn] = inv * _end_of("fa_" + sn, true)
		_from["foot_" + sn] = inv * _end_of("sh_" + sn, true)
	ragdoll.queue_free()
	ragdoll = null
	_getting_up(0.0)


## Lying -> down on his hands (or sat, knees up) -> on his feet.
func _getting_up(dt: float) -> void:
	_st_t += dt
	_follow_wreck()
	var u := clampf(_st_t / UP_S, 0.0, 1.0)
	var a := smoothstep(0.0, 0.5, u)
	var b := smoothstep(0.42, 1.0, u)
	var prone: bool = _from["prone"]
	var mid := {"pel": Vector3(0, 0.50, 0.16), "neck": Vector3(0, 0.80, -0.26)} if prone else {"pel": Vector3(0, 0.36, 0.22), "neck": Vector3(0, 0.80, 0.02)}
	var pel := (_from["pel"] as Vector3).lerp(mid["pel"], a).lerp(Vector3(0, 0.984, 0), b)
	var lean: Vector3 = ((_from["neck"] as Vector3) - (_from["pel"] as Vector3)).normalized().slerp(((mid["neck"] as Vector3) - mid["pel"]).normalized(), a) if a < 1.0 else ((mid["neck"] as Vector3) - mid["pel"]).normalized()
	lean = lean.slerp(Vector3(0, cos(0.03), -sin(0.03)), b).normalized()
	var neck: Vector3 = pel + lean * Rider.L_TORSO
	var seg := {"torso": [pel, neck], "head": [neck, neck]}
	var side := Vector3.RIGHT
	for i in 2:
		var sn := "l" if i == 0 else "r"
		var sg := -1.0 if i == 0 else 1.0
		var foot := (_from["foot_" + sn] as Vector3).lerp(_grounded(Vector3(0.14 * sg, 0.11, 0.02 if i == 0 else 0.16)), a).lerp(_grounded(Vector3(0.115 * sg, 0.11, 0.04 if i == 0 else -0.02)), b)
		foot.y += 0.10 * sin(PI * a) * (0.6 if i == 0 else 1.0) * (1.0 - b)
		var hand_mid := _grounded(Vector3(0.24 * sg, 0.10, -0.42)) if prone else (_grounded(Vector3(0.30 * sg, 0.10, 0.44)) if i == 0 else Vector3(0.16, 0.56, -0.16))
		var hand := (_from["hand_" + sn] as Vector3).lerp(hand_mid, a).lerp(pel + Vector3(sg * 0.255, -0.165, -0.04), b)
		var sh: Vector3 = neck - lean * 0.06 + side * 0.19 * sg
		var arm := U.ik(sh, hand, Rider.L_UA, Rider.L_FA, Vector3(0.45 * sg, -0.2, 0.9))
		seg["ua_" + sn] = [sh, arm[0]]
		seg["fa_" + sn] = [arm[0], arm[1]]
		var hip := pel + side * 0.1 * sg
		var leg := U.ik(hip, foot, Rider.L_TH, Rider.L_SH, Vector3(0.14 * sg, 0.35, -1.0))
		seg["th_" + sn] = [hip, leg[0]]
		seg["sh_" + sn] = [leg[0], leg[1]]
	man.skin.pose_rider(seg)
	if u >= 1.0:
		man.set_process(true)
		_to_bike()


func _grounded(p: Vector3) -> Vector3:
	var w := man.global_transform * p
	return p + Vector3(0, clampf(world.terrain.get_height(w.x, w.z) - man.global_position.y, -0.4, 0.4), 0)


## Over to the bike, on the side its bars are lying.
func _to_bike() -> void:
	stage = "walk"
	_x0 = wreck.global_transform
	wreck.queue_free()
	wreck = null
	var f := -_x0.basis.z
	if Vector2(f.x, f.z).length() < 0.2:
		f = _x0.basis.y
	var wheels := _x0 * Vector3(0, -float(_rig["r"]), 0)
	_yaw = atan2(-f.x, -f.z)
	var right := Basis(Vector3.UP, _yaw) * Vector3.RIGHT
	_top = 1.0 if _x0.basis.y.dot(right) > 0.0 else -1.0
	riding = false
	_x = Transform3D(Basis(), wheels)
	_park()
	_x1 = _x
	_x = _x0
	_put_bike()
	man.speed = 1.5
	# round the end of it that's nearer, not through it
	var to := _stand_by(1.15)
	var way := [to]
	var fwd := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	var me := man.global_position - _x1.origin
	if me.dot(right) * _top < 0.5:
		var end := 1.0 if me.dot(fwd) > 0.0 else -1.0
		way = [_x1.origin + fwd * end * 1.45 + right * clampf(me.dot(right), -0.6, 0.6), _x1.origin + fwd * end * 1.3 + right * _top * 1.0, to]
	man.walk_to(way, func() -> void:
		stage = "lift"
		_st_t = 0.0)


func _stand_by(off: float) -> Vector3:
	var right := Basis(Vector3.UP, _yaw) * Vector3.RIGHT
	var p := _x1.origin + right * _top * off
	p.y = world.terrain.get_height(p.x, p.z)
	return p


func _lifting(dt: float) -> void:
	_st_t += dt
	var u := smoothstep(0.45, 0.45 + LIFT_S, _st_t)
	var turn := _x0.basis.get_rotation_quaternion().slerp(_x1.basis.get_rotation_quaternion(), u)
	# it comes up round its tyres, which stay where they are
	var r := float(_rig["r"])
	var foot := (_x0 * Vector3(0, -r, 0)).lerp(_x1 * Vector3(0, -r, 0), u)
	_x = Transform3D(Basis(turn), foot + Basis(turn) * Vector3(0, r, 0))
	_put_bike()
	var to := _x1.origin - man.global_position
	man.rotation.y = lerp_angle(man.rotation.y, atan2(-to.x, -to.z), 1.0 - exp(-10.0 * dt))
	man.global_position = _stand_by(lerpf(1.15, 0.58, u))
	man.pose = "lift" if u < 0.55 else "stand"
	var bar := [_x * Vector3(0, 0.60, -0.42), _x.basis.x]
	var seat := [_x * Vector3(0, 0.46, 0.30), _x.basis.z]
	man.holds = [seat, bar] if _top > 0.0 else [bar, seat]
	if _st_t > 0.45 + LIFT_S + 0.35:
		man.holds = []
		man.speed = 1.35
		man.show_person(false)
		stage = ""
		riding = true
		speed = 0.0
		_dab = 1.0
		_show()
		text_t = 0.0
		_ride()
		_wait = 0.8
