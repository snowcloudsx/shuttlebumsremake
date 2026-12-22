class_name CareerFoot
extends Node3D
## Career mode off the bike (career/PLAN.md): at a standstill E / X gets you off it, then you walk
## (walker.gd, as in the house), use things, push the bike beside you, and get back on where it
## stands. CareerWorld owns one; main asks active() and hands it the input while you're on foot.

signal used(what: String)

const REACH := 1.9
const BIKE_REACH := 1.7
const OFF_SPEED := 1.4             # m/s: slower than this you can step off
const SIDE := 0.56                 # m the pushed bike is to your left
const LEAN := deg_to_rad(9.0)      # how far it leans when it's left standing
const PUSH_AHEAD := 0.62           # m the head tube is ahead of you while you push

var main: Node
var bike: Bike
var terrain: Terrain
var walker: Walker
var active := false
var pushing := false
var things: Array[Dictionary] = []     # {at, label, use, near, [when: Callable], [first: how much it beats what's beside it by]}
var target := {}
var locked := false                    # the world is moving you (a fade): nothing to press
var hands_taken := false               # the repair stand has your hands and the mouse (career_repair.gd)
var bike_held := false                 # the bike's in the stand with a wheel off: not to ride or push
var _ui: CanvasLayer
var _prompt: Button
var _text: Label
var _chip: Label
var _text2: Label
var _chip2: Label
var _captured := false
var _note: Label
var _note_t := 0.0
var _stand_y := 0.4                    # the bike's origin over the ground as it stood
var _yaw := 0.0                        # the bike's while it's off its wheels' own steering
var _front := Vector3.ZERO             # pushing: where the front hub is (flat)
var _rear := Vector3.ZERO              # ... and the back one
var _wb := 1.2                         # m between them
var _bars := 0.0                       # rad the bars are turned
var _held := false                     # the hubs above are laid for this push
var _steps: Array[AudioStreamWAV] = []
var _step: AudioStreamPlayer


func _init(m: Node) -> void:
	main = m
	name = "CareerFoot"


func _ready() -> void:
	bike = main.bike
	terrain = main.terrain
	walker = Walker.new()
	walker.name = "CareerWalker"
	add_child(walker)
	walker.hands = CareerHands.new(walker.skin, false)
	walker.zoom = 2.7
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	walker.hide()
	walker.skin.hide()
	walker.stepped.connect(_on_step)
	for k in 4:
		_steps.append(_make_step(k))
	_step = AudioStreamPlayer.new()
	add_child(_step)
	_build_ui()


# ------------------------------------------------------------------ on and off the bike

## Slow, upright and on the ground: you could step off here.
func can_get_off() -> bool:
	return not active and not locked and not bike.is_crashed and bike.speed < OFF_SPEED and bike.grounded[0] and bike.grounded[1]


func get_off() -> void:
	var p := bike.global_position
	var f := _flat(-bike.global_basis.z)
	var left := Vector3(f.z, 0, -f.x)
	var at := p + left * 0.75
	at.y = _floor(at)
	start(Transform3D(Basis.looking_at(f), at))


## On foot at `xf` (world); the bike stays where it stands.
func start(xf: Transform3D) -> void:
	if active:
		walker.place(xf)
		return
	active = true
	pushing = false
	_stand_y = clampf(bike.global_position.y - _floor(bike.global_position), 0.25, 0.75)
	_yaw = _yaw_of(-bike.global_basis.z)
	bike.linear_velocity = Vector3.ZERO
	bike.angular_velocity = Vector3.ZERO
	bike.freeze = true
	_stand(LEAN)
	bike.rider.visible = false
	walker.process_mode = Node.PROCESS_MODE_INHERIT
	walker.show()
	walker.skin.show()
	walker.base_fov = float(main.hud.settings["fov"])
	walker.bob = float(main.hud.settings["ride_motion"])
	walker.mouse_speed = 0.0022 * float(main.hud.settings.get("walk_look", 1.0))
	walker.invert_y = bool(main.hud.settings.get("walk_invert", false))
	walker.place(xf)
	walker.cam.make_current()
	main.hud.on_foot = true
	main.hud._set_ride_hud(false)
	main.weather.afoot = true


## Off your feet: main does this whenever it puts the bike somewhere (every way of starting to ride).
func stop() -> void:
	if not active:
		return
	active = false
	pushing = false
	walker.holding = [null, null]
	walker.control = false
	walker.seat = {}
	walker.process_mode = Node.PROCESS_MODE_DISABLED
	walker.hide()
	walker.skin.hide()
	bike.freeze = false
	bike.rider.visible = true
	main.hud.on_foot = false
	main.hud._set_ride_hud(true)
	main.weather.afoot = false
	main.cam.make_current()
	_free_mouse()


func get_on() -> void:
	var p := bike.global_position
	var y := _floor(p)
	main._place_bike(Transform3D(Basis(Vector3.UP, _yaw), Vector3(p.x, y, p.z)), Vector3.ZERO)


## The bike standing at (or pushed to) where it is: level with the ground under both wheels.
func _stand(lean: float) -> void:
	var f := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	var p := bike.global_position
	var a := p + f * 0.6
	var b := p - f * 0.6
	var ya := _floor(a)
	var yb := _floor(b)
	var bas := Basis.looking_at(Vector3(f.x * 1.2, ya - yb, f.z * 1.2).normalized())
	bas = bas * Basis(Vector3.BACK, lean)
	bike.global_transform = Transform3D(bas, Vector3(p.x, (ya + yb) * 0.5 + _stand_y - 0.02, p.z))


func _physics_process(dt: float) -> void:
	if not active:
		return
	if pushing:
		if not _held:
			_take_bike()
			_held = true
			walker.add_collision_exception_with(bike)     # (your own legs don't trip on it)
		_push(dt)
	elif _held:
		_held = false
		walker.remove_collision_exception_with(bike)
	if walker.global_position.y < terrain.get_height(walker.global_position.x, walker.global_position.z) - 3.0:
		var w := walker.global_position          # (shouldn't happen: never leave you falling)
		walker.place(Transform3D(walker.heading(), Vector3(w.x, terrain.get_height(w.x, w.z) + 0.1, w.z)))


## Walking it: your hand pulls the bars along beside you and the back wheel follows where the
## front has been (it rolls, it doesn't skate), so it tracks inside on a turn; the bars turn
## to where they're being pulled, and each wheel spins by what it rolled.
func _push(dt: float) -> void:
	var face := Basis(Vector3.UP, walker._face)
	var left := face * Vector3.LEFT
	var fwd := face * Vector3.FORWARD
	# where the head tube wants to be: beside you, a little ahead (you walk by the front wheel)
	var bf := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	var w := walker.global_position
	var want := Vector3(w.x, 0, w.z) + left * SIDE + fwd * PUSH_AHEAD
	var front := Vector3(_front.x, 0, _front.z)
	front = front.lerp(want, 1.0 - exp(-14.0 * dt))
	# the back wheel: dragged along its own line, a wheelbase behind the front
	var rear := Vector3(_rear.x, 0, _rear.z)
	var d := front - rear
	if d.length() < 0.2:
		d = bf
	rear = front - d.normalized() * _wb
	var nf := (front - rear).normalized()
	var was := _yaw
	_yaw = _yaw_of(nf)
	# the bars point where the front is being pulled
	var moved := front - Vector3(_front.x, 0, _front.z)
	var st := 0.0
	if moved.length() > 0.002:
		st = clampf(wrapf(_yaw_of(moved.normalized()) - _yaw, -PI, PI), -0.7, 0.7)
		if moved.dot(nf) < 0.0:                     # (going backwards: the bars follow, not lead)
			st = 0.0
	_bars = lerpf(_bars, st, 1.0 - exp(-8.0 * dt))
	bike.steer = _bars
	bike._ip_steer = _bars
	# the bike's middle from its two hubs
	var hub_f: Vector3 = bike.hub_front
	var hub_r: Vector3 = bike.hub_rear
	var mid := rear + nf * (hub_r.z / (hub_r.z - hub_f.z)) * _wb
	var rolled := [ (rear - Vector3(_rear.x, 0, _rear.z)).dot(nf), moved.dot(nf) ]
	_front = front
	_rear = rear
	bike.global_position = Vector3(mid.x, bike.global_position.y, mid.z)
	_stand(-deg_to_rad(4.0))
	for i in 2:
		if absf(float(rolled[i])) < 1.0:
			bike._spin[i] = wrapf(bike._spin[i] - float(rolled[i]) / bike.wheel_r, -TAU, TAU)
	if absf(wrapf(_yaw - was, -PI, PI)) > 0.5:
		bike.reset_physics_interpolation()


## Pushing starts from where the bike stands.
func _take_bike() -> void:
	var bf := Basis(Vector3.UP, _yaw) * Vector3.FORWARD
	_wb = absf(bike.hub_rear.z - bike.hub_front.z)
	var p := bike.global_position
	_front = p + bf * -bike.hub_front.z
	_rear = p - bf * bike.hub_rear.z
	_bars = 0.0


func world_dig() -> CareerDig:
	return main.career_world.dig


## A line at the bottom of the screen for a moment: what your hands or eyes just told you.
func note(t: String, secs := 2.6) -> void:
	_note.text = t
	_note_t = secs


func _process(dt: float) -> void:
	_note_t = maxf(_note_t - dt, 0.0)
	_note.modulate.a = clampf(_note_t * 2.5, 0.0, 1.0)
	var free := _free()
	if active and hands_taken:
		walker.control = false
		walker.touch = main.touch.visible
	elif active:
		_control(free and not locked)
		if world_dig() and world_dig()._anim != "":
			pass                                    # (the dig has his hands)
		else:
			walker.holding[0] = null                  # (the right one's the dig's: shovel, bucket)
			if pushing:                               # it's on your left: that hand on its near grip
				var b := bike.get_global_transform_interpolated()
				var g: Vector3 = bike.rig["grip"] + Vector3(float(bike.rig["grip_half"]), 0, 0)
				walker.holding[0] = [CareerHands.on_bar(0, "grip", b * g, b.basis.x, -b.basis.z - b.basis.y * 0.5, Vector3.DOWN), "grip", "bike", 0.35]
		_find()
	_show_prompts(free)


## Nothing is open over the world.
func _free() -> bool:
	var h: Node = main.hud
	return h.visible and not h.is_menu_open() and not h.is_main_menu_open() and not main.community.visible \
		and not main.net_hud.typing and not get_tree().paused and not main.replay.active and not main.build.active \
		and not CareerWorld.typing() and not main.career_world.panel_open()


# ------------------------------------------------------------------ things to use

func add_thing(t: Dictionary) -> void:
	things.append(t)


func remove_thing(use: String) -> void:
	things = things.filter(func(t: Dictionary) -> bool: return str(t["use"]) != use)


## What's in reach that you're facing most: a thing, or your bike.
func _find() -> void:
	target = {}
	if locked or pushing or not walker.control:
		return
	var me := walker.global_position
	var look := -walker.heading().z
	var best := -INF
	var all: Array = things.duplicate()
	if not bike_held:
		all.append({"at": bike.global_position + Vector3.UP * 0.4, "label": "Ride", "use": "bike", "near": BIKE_REACH})
	for t: Dictionary in all:
		if t.has("when") and not (t["when"] as Callable).call():
			continue
		var at: Vector3 = t["at"]
		var to := Vector3(at.x - me.x, 0, at.z - me.z)
		var d := to.length()
		if d > float(t.get("near", REACH)) or absf(at.y - me.y - 1.0) > 2.2:
			continue
		var face := to.normalized().dot(look) if d > 0.4 else 1.0
		if face < 0.2:
			if t["use"] != "bike":       # (the bike's there beside you: no need to look at it)
				continue
			face = -1.0
		var score := face * 1.6 - d + float(t.get("first", 0.0))
		if score > best:
			best = score
			target = t


func interact() -> void:
	if locked:
		return
	if not active:
		if can_get_off():
			get_off()
	elif pushing:
		get_on()
	elif not target.is_empty():
		if str(target["use"]) == "bike":
			get_on()
		else:
			used.emit(str(target["use"]))


func toggle_push() -> void:
	if active and world_dig().can_throw():
		world_dig()._squeeze()
		return
	if pushing:
		pushing = false
		_stand(LEAN)
		bike.reset_physics_interpolation()
	elif str(target.get("use", "")) == "bike":
		pushing = true


## Input from main. True: used it.
func handle(event: InputEvent) -> bool:
	if event.is_echo() or not _free() or locked:
		return false
	var key := (event as InputEventKey).physical_keycode if event is InputEventKey and event.pressed else KEY_NONE
	var btn: int = (event as InputEventJoypadButton).button_index if event is InputEventJoypadButton and event.pressed else -1
	if not active:
		if (key == KEY_E or btn == JOY_BUTTON_X) and can_get_off():
			get_off()
			return true
		return false
	if key == KEY_E or btn == JOY_BUTTON_X:
		interact()
	elif key == KEY_F or btn == JOY_BUTTON_Y:
		toggle_push()
	elif event.is_action_pressed("camera_cycle"):
		walker.first_person = not walker.first_person
	elif event.is_action_pressed("pop"):
		if not pushing:
			walker.jump()
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and not walker.touch and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		return false
	return true


func _control(on: bool) -> void:
	walker.control = on
	walker.touch = main.touch.visible
	if not on:
		_free_mouse()
	elif not walker.touch and not OS.has_feature("web") and DisplayServer.get_name() != "headless" \
			and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_captured = true
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_captured = true


func _free_mouse() -> void:
	if not _captured:
		return
	_captured = false
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if Pad.using_pad else Input.MOUSE_MODE_VISIBLE


# ------------------------------------------------------------------ prompts

func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 6
	add_child(_ui)
	var root := Control.new()
	root.theme = UiStyle.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ui.add_child(root)
	_prompt = Button.new()
	_prompt.focus_mode = Control.FOCUS_NONE
	for st in ["normal", "hover", "pressed", "focus", "disabled"]:
		_prompt.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	_prompt.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.offset_left = -320
	_prompt.offset_right = 320
	_prompt.offset_top = -190
	_prompt.offset_bottom = -140
	_prompt.pressed.connect(interact)
	root.add_child(_prompt)
	_note = UiStyle.shadow(UiStyle.label("", 22))
	_note.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_note.offset_left = -500
	_note.offset_right = 500
	_note.offset_top = -260
	_note.offset_bottom = -220
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_note)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_prompt.add_child(row)
	for k in 2:
		var chip := UiStyle.chip("E" if k == 0 else "F")
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(chip)
		var l := UiStyle.shadow(UiStyle.label("", 20))
		row.add_child(l)
		var cl: Label = chip.find_children("*", "Label", true, false)[0]
		if k == 0:
			_chip = cl
			_text = l
		else:
			_chip2 = cl
			_text2 = l


func _show_prompts(free: bool) -> void:
	var one := ""
	var two := ""
	if free and not locked:
		if not active:
			if can_get_off() and bike.speed < 0.6:
				one = "Get off and dig" if world_dig().needs_you() else "Get off"
		elif pushing:
			one = "Ride"
			two = "Let go"
		elif not target.is_empty():
			one = str(target["label"])
			if str(target["use"]) == "bike":
				two = "Push it"
			elif world_dig().can_throw():
				two = "Squeeze a handful"
	_prompt.visible = one != ""
	if one == "":
		return
	_text.text = one
	_text2.text = two
	_text2.visible = two != ""
	(_chip2.get_parent() as Control).visible = two != ""
	_chip.text = "Tap" if walker.touch else (Pad.glyphs("X") if Pad.using_pad else "E")
	_chip2.text = Pad.glyphs("Y") if Pad.using_pad else "F"


# ------------------------------------------------------------------ helpers

func _floor(p: Vector3) -> float:
	# the ground, or a floor / sidewalk just over it
	var y := terrain.get_height(p.x, p.z)
	if not is_inside_tree():
		return y
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, maxf(p.y, y) + 0.9, p.z), Vector3(p.x, y - 0.3, p.z), 1)
	q.exclude = [bike.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return maxf(y, (hit["position"] as Vector3).y) if not hit.is_empty() else y


static func _flat(v: Vector3) -> Vector3:
	var f := Vector3(v.x, 0, v.z)
	return f.normalized() if f.length() > 0.01 else Vector3.FORWARD


static func _yaw_of(f: Vector3) -> float:
	return atan2(-f.x, -f.z)


func _on_step(hard: bool) -> void:
	_step.stream = _steps[randi() % _steps.size()]
	_step.pitch_scale = randf_range(0.88, 1.12)
	_step.volume_db = linear_to_db(maxf(float(main.hud.settings["ride_volume"]), 0.0001)) + (-13.0 if hard else -18.0)
	_step.play()


## A boot on wet grit: a dull knock with some gravel in it.
static func _make_step(k: int) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 40 + k
	var f := PackedFloat32Array()
	var lp := 0.0
	for i in 4200:
		var t := i / 32000.0
		var n := rng.randf_range(-1.0, 1.0)
		lp = lerpf(lp, n, 0.16)
		f.append((lp * 1.6 * exp(-t * 38.0) + n * 0.16 * exp(-t * 60.0)) + sin(TAU * (80.0 + k * 6.0) * t) * 0.3 * exp(-t * 55.0))
	return CareerWorld._wav(f)
