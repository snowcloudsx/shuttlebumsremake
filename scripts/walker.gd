class_name Walker
extends CharacterBody3D
## You on foot (the house, house.gd): walk, run, jump, sit down, in first or third person.
##
## Movement is a capsule that slides along plain shapes at 120 Hz; what you see is drawn from its
## interpolated position every frame, and the camera turns straight from the mouse, so it stays
## smooth at any frame rate. The body is the rider's own skinned character (RiderSkin: your Garage
## outfit), posed here: the feet follow the ground covered, so they don't slide, in any direction.
##
## Controls: W A S D / left stick, mouse / right stick, Shift / L3 run, Space / A jump, V / D-pad up
## first or third person, wheel zoom. House handles E / X (use, sit) through sit() and stand().

signal stepped(hard: bool)

const RADIUS := 0.27
const HEIGHT := 1.74
const WALK := 2.3
const RUN := 4.6
const JUMP := 3.5
const EYE := 1.63
const SIT_TIME := 0.55
const SHOULDER := Vector3(0.32, 1.52, 0.0)      # third person: the camera looks past this
const LOOK_SPEED := 2.8                         # rad/s at full stick

var cam: Camera3D
var skin: RiderSkin
var control := false             # House: no menu open, not typing
var touch := false               # on-screen sticks drive the riding actions
var first_person := false
var mouse_speed := 0.0022
var invert_y := false
var bob := 1.0                   # Settings > Camera > Camera motion
var base_fov := 72.0
var yaw := 0.0                   # where you look
var pitch := -0.08
var zoom := 2.5
var seat := {}                   # sitting (or on the way): see House.seats
var sit_k := 0.0                 # 0 standing .. 1 sitting
var shown := false               # another camera is on you (the Garage here): whole, head and all
var goal := Vector3.INF          # walk here by yourself (world) ...
var goal_yaw := NAN              # ... and then face this way
var work := {}                   # at the bike: {kind, hand, hold} (world points), see House._job
var work_k := 0.0
var _work_last := {}
var hands: CareerHands            # career mode: real hands (null: the riding fists)
var stoop := 0.0                  # 1 = bent over a shovel
var _stoop := 0.0
var holding: Array = [null, null] # what each has hold of: [CareerHands.hold(..) in the world, shape, key, seconds] or null
var _tool: MeshInstance3D
var _tools := {}

var _face := 0.0                 # where the body points
var _phase := 0.0                # walk cycle, 0 .. 1 is one left + right step
var _stride := 0.0               # how much of a walk this is (0 standing)
var _fast := 0.0                 # 0 walk .. 1 run
var _dir := Vector3.FORWARD      # the way it's going, in the body's space
var _air := 0.0
var _dip := 0.0                  # knees bend on landing
var _dip_v := 0.0
var _fall := 0.0
var _arm := 2.5                  # camera distance now (pulled in by walls)
var _view := 1.0                 # 0 first person .. 1 third
var _feet := Vector3.INF         # smoothed draw position
var _sit_from := Transform3D()
var _getting_up := false
var _jump_want := 0.0
var _coyote := 0.0
var _probe := SphereShape3D.new()
var _look_yaw := 0.0             # the head, relative to the body
var _look_pitch := 0.0
var _time := 0.0
var _foot_was := [0.0, 0.0]
var pace := 1.0                  # outdoors you cover ground quicker (House)
var spring := false              # on the trampoline (HomeYard)
var flips := 0                   # done all the way round since the last landing
var _flip := 0.0                 # 0 .. 1 through a flip
var _flip_dir := 0.0             # -1 back, 1 forward, 0 none
var _sprung := false             # the trampoline threw you up

signal flipped                   # landed one


func _ready() -> void:
	collision_layer = 16
	collision_mask = 1
	floor_max_angle = deg_to_rad(50.0)
	floor_snap_length = 0.3
	floor_constant_speed = true
	floor_block_on_wall = true
	wall_min_slide_angle = 0.0
	safe_margin = 0.01
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = RADIUS
	cap.height = HEIGHT
	cs.shape = cap
	cs.position.y = HEIGHT * 0.5
	add_child(cs)
	_probe.radius = 0.16
	skin = RiderSkin.new()
	skin.top_level = true
	skin.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(skin)
	cam = Camera3D.new()
	cam.top_level = true
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cam.near = 0.06
	add_child(cam)


func place(xf: Transform3D) -> void:
	global_transform = Transform3D(Basis(), xf.origin)
	velocity = Vector3.ZERO
	reset_physics_interpolation()
	var f := -xf.basis.z
	yaw = atan2(-f.x, -f.z)
	_face = yaw
	pitch = -0.08
	seat = {}
	sit_k = 0.0
	_getting_up = false
	_feet = Vector3.INF
	_arm = zoom


func sitting() -> bool:
	return not seat.is_empty()


func seated() -> bool:
	return sitting() and not _getting_up and sit_k >= 1.0


## The way you look, flat.
func heading() -> Basis:
	return Basis(Vector3.UP, yaw)


# ---------------------------------------------------------------- input

func _look_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var rel := (event as InputEventMouseMotion).screen_relative
		turn(Vector2(rel.x, rel.y) * mouse_speed)
	elif event is InputEventMouseButton and event.pressed and not first_person:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom = maxf(zoom - 0.25, 1.3)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom = minf(zoom + 0.25, 4.0)


func _unhandled_input(event: InputEvent) -> void:
	if control:
		_look_input(event)


func turn(by: Vector2) -> void:
	yaw = wrapf(yaw - by.x, -PI, PI)
	pitch = clampf(pitch + (by.y if invert_y else -by.y), deg_to_rad(-80.0), deg_to_rad(80.0))


func _key(a: Key, b: Key) -> float:
	return 1.0 if Input.is_physical_key_pressed(a) or Input.is_physical_key_pressed(b) else 0.0


func _stick(x: JoyAxis, y: JoyAxis) -> Vector2:
	var best := Vector2.ZERO
	for d in Input.get_connected_joypads():
		var v := Vector2(Input.get_joy_axis(d, x), Input.get_joy_axis(d, y))
		if v.length() > best.length():
			best = v
	var l := best.length()
	return best / l * smoothstep(0.15, 0.95, l) if l > 0.15 else Vector2.ZERO


func _button(b: JoyButton) -> bool:
	for d in Input.get_connected_joypads():
		if Input.is_joy_button_pressed(d, b):
			return true
	return false


var auto_move := Vector2.ZERO      # tests drive it with these
var auto_run := false
var auto := false

## Walk to p (world) by yourself, then turn to face_yaw.
func go_to(p: Vector3, face_yaw: float) -> void:
	goal = p
	goal_yaw = face_yaw


func stop_work() -> void:
	goal = Vector3.INF
	goal_yaw = NAN
	work = {}


## (right, back), each up to 1.
func _move_input() -> Vector2:
	if goal != Vector3.INF:
		var d := Vector3(goal.x - global_position.x, 0, goal.z - global_position.z)
		if d.length() < 0.04:
			goal = Vector3.INF
			if not is_nan(goal_yaw):
				yaw = goal_yaw
			return Vector2.ZERO
		yaw = atan2(-d.x, -d.z)
		return Vector2(0, -clampf(d.length() * 2.2, 0.2, 0.6))
	if auto:
		return auto_move
	if not control:
		return Vector2.ZERO
	var v := Vector2(_key(KEY_D, KEY_RIGHT) - _key(KEY_A, KEY_LEFT), _key(KEY_S, KEY_DOWN) - _key(KEY_W, KEY_UP))
	v += _stick(JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y)
	if touch:
		v += Vector2(Input.get_axis("steer_left", "steer_right"), Input.get_axis("throttle", "brake"))
	return v.limit_length(1.0)


func _running() -> bool:
	return auto_run if auto else control and (Input.is_physical_key_pressed(KEY_SHIFT) or _button(JOY_BUTTON_LEFT_STICK))


func jump() -> void:
	if _sprung and _flip_dir == 0.0 and not is_on_floor() and absf(velocity.y) < 6.5:
		_flip = 0.0                    # up off the trampoline: a flip (forward if you're walking that way)
		_flip_dir = 1.0 if _move_input().y < -0.3 else -1.0
		return
	_jump_want = 0.12


## Space / A held (the trampoline: higher every time).
func _springing() -> bool:
	return auto_spring if auto else control and Input.is_action_pressed("pop")


var auto_spring := false


# ---------------------------------------------------------------- moving

func _physics_process(dt: float) -> void:
	_jump_want -= dt
	if sitting():
		velocity = Vector3.ZERO
		return
	var m := _move_input()
	var want := heading() * Vector3(m.x, 0, m.y) * (RUN if _running() and m.length() > 0.5 else WALK) * pace
	if _sprung:
		want *= 0.45                   # (stay over the trampoline)
	var flat := Vector3(velocity.x, 0, velocity.z)
	var on := is_on_floor()
	_coyote = 0.1 if on else _coyote - dt
	# quick to start and stop without snapping; little steering in the air
	var rate := 26.0 if on else 7.0
	if want.length() < flat.length():
		rate = 30.0 if on else 3.0
	flat = flat.move_toward(want, rate * dt)
	velocity.x = flat.x
	velocity.z = flat.z
	if on:
		if _fall < -1.5:
			_dip_v += clampf(_fall * 0.35, -2.2, 0.0)
			stepped.emit(true)
		velocity.y = 0.0
		if _sprung or _flip_dir != 0.0:
			if _flip_dir != 0.0:
				_dip_v -= 1.6              # short of the whole way round: in a heap, and up again
			elif flips > 0:
				flipped.emit()
			flips = 0
			_flip = 0.0
			_flip_dir = 0.0
			_sprung = false
		if spring and _fall < -1.2:
			velocity.y = minf(-_fall * 0.92 + 1.3, 8.4) if _springing() else -_fall * 0.72
			if velocity.y > 1.6:
				_sprung = true
				_coyote = 0.0
			else:
				velocity.y = 0.0
	else:
		velocity.y = maxf(velocity.y - 11.0 * dt, -30.0)
		if _flip_dir != 0.0:
			_flip += dt / 0.72
			if _flip >= 1.0:
				_flip = 0.0
				_flip_dir = 0.0
				flips += 1
	if _jump_want > 0.0 and _coyote > 0.0:
		velocity.y = JUMP
		_jump_want = 0.0
		_coyote = 0.0
	_fall = velocity.y
	move_and_slide()


## Sit on a seat (House.seats): an eased move onto it.
func sit(s: Dictionary) -> void:
	_sit_from = Transform3D(Basis(Vector3.UP, _face), _feet if _feet != Vector3.INF else global_position)
	seat = s
	_getting_up = false
	sit_k = 0.0
	velocity = Vector3.ZERO
	# turn the view to the front the short way round
	var f := -(s["xf"] as Transform3D).basis.z
	_seat_yaw = atan2(-f.x, -f.z)
	_turn_left = wrapf(_seat_yaw - yaw, -PI, PI)


var _seat_yaw := 0.0
var _turn_left := 0.0


func stand_up(at: Vector3) -> void:
	if not seated():
		return
	_getting_up = true
	_sit_from = Transform3D(Basis(Vector3.UP, _seat_yaw), at)
	global_position = at
	reset_physics_interpolation()


# ---------------------------------------------------------------- drawing

func _process(dt: float) -> void:
	if get_tree().paused:
		return
	tick(dt)


func tick(dt: float) -> void:
	_time += dt
	if control and not auto:
		var l := _stick(JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y)
		if touch:
			l += Vector2(Input.get_axis("whip_left", "whip_right"), Input.get_axis("lean_forward", "lean_back"))
		turn(Vector2(l.x, l.y * 0.7) * LOOK_SPEED * dt)
	var body := Transform3D()
	if sitting():
		sit_k = move_toward(sit_k, 0.0 if _getting_up else 1.0, dt / SIT_TIME)
		var k := smoothstep(0.0, 1.0, sit_k)
		var to: Transform3D = seat["xf"]
		if not _getting_up and absf(_turn_left) > 0.001:
			var step := _turn_left * minf(dt * 7.0, 1.0)
			yaw = wrapf(yaw + step, -PI, PI)
			_turn_left -= step
		var fy := lerp_angle(atan2(-(-_sit_from.basis.z).x, -(-_sit_from.basis.z).z), _seat_yaw, smoothstep(0.0, 0.7, k))
		_face = fy
		body = Transform3D(Basis(Vector3.UP, fy), _sit_from.origin.lerp(to.origin, k))
		_feet = body.origin
		_stride = move_toward(_stride, 0.0, dt * 4.0)
		if _getting_up and sit_k <= 0.0:
			seat = {}
			_getting_up = false
	else:
		body = _walk_body(dt)
	# landing: the knees give and come back
	_dip_v += (-_dip * 160.0 - _dip_v * 19.0) * dt
	_dip = clampf(_dip + _dip_v * dt, -0.22, 0.05)
	_air = move_toward(_air, 0.0 if sitting() or is_on_floor() or _coyote > 0.0 else 1.0, dt * 6.0)
	_view = move_toward(_view, 0.0 if first_person else 1.0, dt * 5.0)
	var at_work := not work.is_empty() and goal == Vector3.INF and not sitting()
	if at_work:
		_work_last = work
	work_k = move_toward(work_k, 1.0 if at_work else 0.0, dt * 2.2)
	# the head follows where you look, as far as a neck goes
	var off := wrapf(yaw - _face, -PI, PI)
	var ly := clampf(off, -1.15, 1.15) if absf(off) < 2.4 else 0.0
	_look_yaw = lerpf(_look_yaw, ly, 1.0 - exp(-10.0 * dt))
	_look_pitch = lerpf(_look_pitch, clampf(pitch, -0.6, 0.6), 1.0 - exp(-12.0 * dt))
	skin.global_transform = body
	if _flip_dir != 0.0:
		var hips := Transform3D(Basis(), Vector3(0, 0.95, 0))
		skin.global_transform = body * hips * Transform3D(Basis(Vector3.RIGHT, -_flip_dir * TAU * smoothstep(0.0, 1.0, _flip)), Vector3.ZERO) * hips.affine_inverse()
	var eye := _pose()
	_camera(dt, body, eye)
	_tool_frame()


func _walk_body(dt: float) -> Transform3D:
	var p := get_global_transform_interpolated().origin
	if _feet == Vector3.INF or _feet.distance_to(p) > 1.5:
		_feet = p
	# steps and slopes: the height eases, the rest is exact
	_feet = Vector3(p.x, lerpf(_feet.y, p.y, 1.0 - exp(-(22.0 if is_on_floor() else 60.0) * dt)), p.z)
	var v := Vector3(velocity.x, 0, velocity.z)
	var sp := v.length()
	var was := _face
	if first_person:
		# the body stays under your view, catching up once you've turned your head far enough
		var d := wrapf(yaw - _face, -PI, PI)
		if sp > 0.3:
			_face = lerp_angle(_face, yaw, 1.0 - exp(-14.0 * dt))
		elif absf(d) > 0.75:
			_face = wrapf(yaw - signf(d) * 0.75, -PI, PI)
	elif sp > 0.3:
		_face = lerp_angle(_face, atan2(-v.x, -v.z), 1.0 - exp(-11.0 * dt))
	if goal == Vector3.INF and not is_nan(goal_yaw) and sp < 0.3:
		_face = lerp_angle(_face, goal_yaw, 1.0 - exp(-7.0 * dt))
	var turned := absf(wrapf(_face - was, -PI, PI))
	var loc := Basis(Vector3.UP, -_face) * v
	if sp > 0.2:
		_dir = _dir.lerp(loc / sp, 1.0 - exp(-12.0 * dt)).normalized()
	_fast = lerpf(_fast, smoothstep(WALK + 0.3, RUN - 0.4, sp), 1.0 - exp(-8.0 * dt))
	_stride = lerpf(_stride, clampf(sp / 1.2, 0.0, 1.0), 1.0 - exp(-10.0 * dt))
	_phase = fposmod(_phase + (sp * dt / _cycle_len() + turned * 0.16) , 1.0)
	if turned > 0.004 and sp < 0.3:
		_stride = maxf(_stride, 0.35)         # shuffling round on the spot
	return Transform3D(Basis(Vector3.UP, _face), _feet)


## Metres covered by a left and a right step.
func _cycle_len() -> float:
	return lerpf(1.45, 2.7, _fast)


## Where a foot is in its cycle (0 .. 1): [along the way it's going, lift, pitch of the foot].
func _foot(ph: float) -> Vector3:
	var plant := lerpf(0.60, 0.36, _fast)           # this share of the cycle it's on the ground
	var reach := _cycle_len() * plant * 0.5          # ... moving back exactly as fast as you go forward
	if ph < plant:
		var a := ph / plant
		return Vector3(lerpf(reach, -reach, a), 0.0, lerpf(0.22, 0.0, minf(a * 4.0, 1.0)) - 0.5 * smoothstep(0.7, 1.0, a))
	var s := (ph - plant) / (1.0 - plant)
	return Vector3(lerpf(-reach, reach, smoothstep(0.0, 1.0, s)), sin(s * PI) * lerpf(0.09, 0.26, _fast),
		lerpf(-0.5, 0.22, smoothstep(0.0, 0.8, s)))


## Poses the skin (its own space: feet at 0, -Z forward) and returns where the eyes are in it.
func _pose() -> Vector3:
	var w := _stride * (1.0 - _air)
	var pel := Vector3(0, 0.965 - 0.03 * w - 0.05 * _fast * w + _dip, 0)
	pel.y += cos(_phase * TAU * 2.0) * lerpf(0.014, 0.03, _fast) * -w
	pel.x += sin(_phase * TAU) * 0.018 * w * (1.0 - _fast)
	var breathe := sin(_time * 1.5) * 0.004
	var lean := (0.03 + 0.05 * w + 0.16 * _fast * w) * clampf(-_dir.z, -0.4, 1.0) * w + 0.02
	var feet: Array[Vector3] = []
	var tips: Array[float] = []
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var f := _foot(fposmod(_phase + 0.5 * i, 1.0))
		if f.y <= 0.0 and _foot_was[i] > 0.0 and w > 0.5:
			stepped.emit(_fast > 0.5)
		_foot_was[i] = f.y
		var g := _dir * f.x * w + Vector3(side * 0.105, 0.11 + f.y * w, 0.02)
		feet.append(g.lerp(Vector3(side * 0.11, 0.30 if i == 0 else 0.19, 0.16 if i == 0 else -0.08) + Vector3(0, 0.05, 0), _air))
		tips.append(lerpf(f.z * w * clampf(-_dir.z, -0.3, 1.0), -0.45, _air))
	_stoop = lerpf(_stoop, stoop, 1.0 - exp(-7.0 * get_process_delta_time()))
	lean += 0.80 * _stoop
	pel += Vector3(0, -0.07, 0.13) * _stoop
	var tdir := Vector3(0, cos(lean), -sin(lean))
	var hand_at: Array[Vector3] = []
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var sw := sin((_phase + 0.5 * i) * TAU + 0.5) * w * clampf(-_dir.z + 0.4, 0.25, 1.0)
		# walking the arms hang and swing; running they're bent
		var hang := Vector3(side * (0.27 + breathe), -0.575, -0.05 - 0.17 * sw)
		var run := Vector3(side * 0.20, -0.34 + 0.10 * sw, -0.20 - 0.22 * sw)
		var h := hang.lerp(run, _fast * w).lerp(Vector3(side * 0.40, -0.36, -0.16), _air * 0.8)
		hand_at.append(pel + tdir * 0.44 + h)
	var head_b := Basis(Vector3.UP, _look_yaw) * Basis(Vector3.RIGHT, _look_pitch)
	var k := smoothstep(0.0, 1.0, sit_k)
	if k > 0.0:
		var sh := float(seat.get("h", 0.45))
		var rec := deg_to_rad(float(seat.get("recline", 14.0)))
		var rest := float(seat.get("foot", 0.0))
		var out := float(seat.get("reach", 0.42))
		var sp := Vector3(0, sh + 0.11, 0)
		var sd := Vector3(0, cos(rec), sin(rec))
		# over the seat's front edge on the way down, not through it
		pel = pel.lerp(sp, k) + Vector3(0, 0, -0.12 * sin(k * PI))
		tdir = tdir.slerp(sd, k)
		tdir = Vector3(tdir.x, tdir.y, tdir.z - 0.42 * sin(k * PI)).normalized()
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			feet[i] = feet[i].lerp(Vector3(side * 0.13, 0.11 + rest, -out - 0.03 * side), k)
			tips[i] = lerpf(tips[i], 0.0, k)
			hand_at[i] = hand_at[i].lerp(sp + Vector3(side * 0.15, 0.10 + breathe, -0.30), k)
	# lying down (a seat with "lie"): flat on the back, head on the pillow, the left knee up, the left
	# hand behind the head and the right one on the belly, toes up, looking at the ceiling
	var lk := k if bool(seat.get("lie", false)) else 0.0
	if lk > 0.0:
		var sh := float(seat.get("h", 0.45))
		var lp := Vector3(0, sh + 0.05 + breathe * 0.5, 0.05)
		var ld := Vector3(0, sin(0.16), cos(0.16))
		pel = pel.lerp(lp, lk)
		tdir = tdir.slerp(ld, lk).normalized()
		var lneck := lp + ld * Rider.L_TORSO
		feet[0] = feet[0].lerp(Vector3(-0.16, sh + 0.04, -0.50), lk)
		feet[1] = feet[1].lerp(Vector3(0.14, sh + 0.05, -0.93), lk)
		tips[0] = lerpf(tips[0], 0.05, lk)
		tips[1] = lerpf(tips[1], 1.25, lk)
		hand_at[0] = hand_at[0].lerp(lneck + Vector3(-0.04, 0.06, 0.16), lk)
		hand_at[1] = hand_at[1].lerp(lp + ld * 0.22 + Vector3(0.02, 0.13 + breathe, 0), lk)
		var lie_head := Basis(Vector3.RIGHT, ld, Vector3.RIGHT.cross(ld)) * Basis(Vector3.RIGHT, -0.30) \
			* Basis(Vector3.UP, clampf(_look_yaw, -0.6, 0.6) * 0.5)
		head_b = head_b.slerp(lie_head, lk)
	# at the bike: crouch to the part, one hand on it, the other holding the bike, eyes on the job
	var wk := smoothstep(0.0, 1.0, work_k)
	if wk > 0.0 and not _work_last.is_empty():
		var inv := skin.global_transform.affine_inverse()
		var hp: Vector3 = inv * (_work_last["hand"] as Vector3)
		var hold: Vector3 = inv * (_work_last["hold"] as Vector3)
		var kind: String = _work_last["kind"]
		var low := clampf((1.0 - hp.y) / 0.62, 0.0, 1.0)
		pel = pel.lerp(Vector3(0, lerpf(0.93, 0.47, low) + breathe, 0.10 * low), wk)
		var bend := lerpf(0.28, 0.66, low)
		tdir = tdir.slerp(Vector3(0, cos(bend), -sin(bend)), wk)
		var t := _time
		var off := Vector3.ZERO
		match kind:
			"wrench": off = Vector3(cos(t * 5.0), sin(t * 5.0), 0) * 0.022
			"pump": off = Vector3(0, absf(sin(t * 3.4)) * 0.10 - 0.05, 0)
			"spin": off = Vector3(0, 0, sin(t * 4.2) * 0.09)
			"paint": off = Vector3(0, sin(t * 1.7) * 0.05, sin(t * 2.3) * 0.24)
			"lever": off = Vector3(0, -absf(sin(t * 2.6)) * 0.025, 0)
		var main_i := 1 if hp.x >= -0.05 else 0
		hand_at[main_i] = hand_at[main_i].lerp(hp + off, wk)
		hand_at[1 - main_i] = hand_at[1 - main_i].lerp(hold, wk)
		for i in 2:
			var side := -1.0 if i == 0 else 1.0
			feet[i] = feet[i].lerp(Vector3(side * lerpf(0.13, 0.21, low), 0.11, 0.04 * low - 0.06 * side * (1.0 - low)), wk)
			tips[i] = lerpf(tips[i], 0.0, wk)
		var to := hp - (pel + tdir * 0.62)
		var lb := Basis(Vector3.UP, clampf(atan2(-to.x, -to.z), -1.0, 1.0)) * Basis(Vector3.RIGHT, clampf(atan2(to.y, Vector2(to.x, to.z).length()), -1.1, 0.4))
		head_b = head_b.slerp(lb, wk)
	var neck := pel + tdir * Rider.L_TORSO
	var seg := {"torso": [pel, neck], "head": [neck, neck]}
	var into := skin.global_transform.affine_inverse()
	var arms := []
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var sn := "l" if i == 0 else "r"
		var shoulder := neck - tdir * 0.06 + Vector3(side * 0.19, 0, 0)
		var pole := Vector3(0.35 * side, -0.4, 1.0).lerp(Vector3(side, 0.5, 0.1), lk)
		var arm: Array
		if hands:
			var does: Array = [null, "relax", "hang", 0.35]
			if holding[i] != null:
				does = (holding[i] as Array).duplicate()
				does[0] = into * (does[0] as Transform3D)
			arm = hands.arm(i, shoulder, pole, does, hand_at[i], get_process_delta_time())
			arms.append(arm)
		else:
			arm = U.ik(shoulder, hand_at[i], Rider.L_UA, Rider.L_FA, pole)
		seg["ua_" + sn] = [shoulder, arm[0]]
		seg["fa_" + sn] = [arm[0], arm[1]]
		var hip := pel + Vector3(0.1 * side, 0, 0)
		var leg := U.ik(hip, feet[i], Rider.L_TH, Rider.L_SH, Vector3(0.1 * side, 0.15, -1.0).lerp(Vector3(0.15 * side, 1.0, -0.2), lk))
		seg["th_" + sn] = [hip, leg[0]]
		seg["sh_" + sn] = [leg[0], leg[1]]
		feet[i] = leg[1]
	skin.pose_rider(seg)
	# upright: the back straight, the head level (the riding pose hunches and cranes it)
	var spine := Basis(Vector3.RIGHT, tdir.cross(Vector3.RIGHT).normalized() * -1.0, Vector3.ZERO)
	spine = Basis(Vector3.RIGHT, tdir, Vector3.RIGHT.cross(tdir))
	var twist := sin(_phase * TAU) * 0.07 * w
	var chest := Basis(Vector3.UP, twist + _look_yaw * 0.15) * spine * Basis(Vector3.RIGHT, -0.05)
	var pelvis := Basis(Vector3.UP, -twist) * spine
	skin._set_bone(RiderSkin.B.PELVIS, pelvis, pel)
	skin._set_bone(RiderSkin.B.SPINE, pelvis.slerp(chest, 0.5), pel)
	skin._set_bone(RiderSkin.B.CHEST, chest, neck - chest * Vector3(0, RiderSkin.NECK_Y - RiderSkin.CHEST_Y, 0))
	var top := neck + chest * Vector3(0, RiderSkin.NECK_TOP, 0)
	skin._set_bone(RiderSkin.B.HEAD, head_b, top - head_b * Vector3(0, RiderSkin.NECK_TOP, 0))
	for i in 2:
		skin._set_bone(RiderSkin.B.FOOT_L + 3 * i, Basis(Vector3.RIGHT, tips[i]), feet[i])
	for i in arms.size():
		hands.finish(i, arms[i])
	return top + Vector3(0, 0.10, 0)


func _camera(dt: float, body: Transform3D, eye: Vector3) -> void:
	var look := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch)
	# first person: at the eyes, but steadier than the head (standing height, a light bob)
	var k := smoothstep(0.0, 1.0, sit_k)
	var sway := bob * _stride * (1.0 - _air) * lerpf(0.011, 0.022, _fast)
	var local := Vector3(0, lerpf(EYE + _dip, eye.y, k), lerpf(0.0, eye.z, k))
	local.y += -cos(_phase * TAU * 2.0) * sway
	# looking down, the eyes lean out over the chest (else it's all shoulders)
	var lean_out := -0.10 - 0.24 * maxf(-sin(pitch), 0.0) * (1.0 - k)
	var head := body * local + Basis(Vector3.UP, yaw) * Vector3(sin(_phase * TAU) * sway * 0.6, -0.08 * maxf(-sin(pitch), 0.0), lean_out)
	# third person: over the right shoulder, pulled in by walls at once and let out gently
	var flat := Basis(Vector3.UP, yaw)
	var pivot := body.origin + Vector3(0, lerpf(SHOULDER.y + _dip * 0.5, eye.y + 0.02, k), 0)
	if k > 0.0:
		pivot += body.basis * Vector3(0, 0, eye.z * k)
	var side := _clear(pivot, flat * Vector3(SHOULDER.x, 0, 0))
	var from := pivot + flat * Vector3(side, 0, 0)
	var room := _clear(from, look.z * zoom)
	_arm = room if room < _arm else lerpf(_arm, room, 1.0 - exp(-5.0 * dt))
	var behind := from + look.z * _arm
	var v := smoothstep(0.0, 1.0, _view)
	cam.global_transform = Transform3D(look, head.lerp(behind, v))
	cam.fov = lerpf(base_fov, minf(base_fov, 68.0), v)
	var inside := _view < 0.35 and not shown
	cam.set_cull_mask_value(20, not inside)
	skin.set_pov(inside)
	# backed right up against a wall: don't look through your own head
	skin.visible = shown or inside or cam.global_position.distance_to(pivot) > 0.5


## How far a small ball gets from `at` along `by` before it touches something (m).
func _clear(at: Vector3, by: Vector3) -> float:
	var l := by.length()
	if l < 0.001:
		return 0.0
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _probe
	q.transform = Transform3D(Basis(), at)
	q.motion = by
	q.collision_mask = 1
	var r := get_world_3d().direct_space_state.cast_motion(q)
	return l * (r[0] if r.size() > 0 else 1.0)


## This frame for the others in the house (PoseCodec frame): you, and your bike out of sight
## below the ground (everyone's stands on the same mat). The name
## tag hangs a fixed height over the skin's origin, so that goes up a little (and the bones down).
const TAG_LIFT := 0.35

func net_frame(parts: Array[Node3D]) -> Array:
	var xs: Array[Transform3D] = []
	for p in parts:
		xs.append(p.transform)
	var bones: Array[Transform3D] = []
	for i in skin.skeleton.get_bone_count():
		var b := skin.skeleton.get_bone_pose(i)
		b.origin.y -= TAG_LIFT
		bones.append(b)
	return [Transform3D(Basis(), skin.global_position + Vector3.DOWN * 20.0), skin.global_transform.translated(Vector3.UP * TAG_LIFT), xs, bones]


# ---------------------------------------------------------------- tools

## What's in the working hand: a wrench, a shock pump, a spray can (else nothing).
func _tool_frame() -> void:
	var kind: String = _work_last.get("kind", "") if work_k > 0.4 else ""
	var want := {"wrench": "wrench", "pump": "pump", "paint": "can"}.get(kind, "") as String
	if _tool and _tool.get_meta("kind", "") != want:
		_tool.visible = false
		_tool = null
	if want == "":
		return
	if _tool == null:
		if not _tools.has(want):
			_tools[want] = _make_tool(want)
		_tool = _tools[want]
		_tool.visible = true
	var hp: Vector3 = skin.global_transform.affine_inverse() * (_work_last["hand"] as Vector3)
	var bi := RiderSkin.B.HAND_R if hp.x >= -0.05 else RiderSkin.B.HAND_L
	var sk := skin.skeleton
	var hand := sk.global_transform * sk.get_bone_global_pose(bi).origin
	var elbow := sk.global_transform * sk.get_bone_global_pose(bi - 1).origin
	var d := (hand - elbow).normalized()
	var up := Vector3.UP if absf(d.y) < 0.9 else Vector3.RIGHT
	var tb := Basis.looking_at(d, up)
	if want != "wrench":
		tb = tb * Basis(Vector3.RIGHT, PI * 0.5)          # (a cylinder stands along its Y)
	_tool.global_transform = Transform3D(tb, hand + d * 0.05)


func _make_tool(kind: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.top_level = true
	mi.set_meta("kind", kind)
	var m := StandardMaterial3D.new()
	m.roughness = 0.35
	m.metallic = 0.6
	if kind == "wrench":
		var b := BoxMesh.new()
		b.size = Vector3(0.022, 0.008, 0.17)
		m.albedo_color = Color("#9a9ea3")
		mi.mesh = b
	elif kind == "pump":
		var c := CylinderMesh.new()
		c.top_radius = 0.016
		c.bottom_radius = 0.016
		c.height = 0.24
		m.albedo_color = Color("#1d1d20")
		mi.mesh = c
	else:
		var c := CylinderMesh.new()
		c.top_radius = 0.03
		c.bottom_radius = 0.03
		c.height = 0.15
		m.albedo_color = Color("#c8482f")
		m.metallic = 0.3
		mi.mesh = c
	mi.material_override = m
	add_child(mi)
	return mi
