extends SceneTree
## Shared by gears_check.gd and rewind_check.gd: starts the game on a big flat pad, and presses real
## controller buttons (so the input map, main.gd and the menus are all in it).
var main: Node
var bike: Bike
var bad := 0
var a := OS.get_cmdline_user_args()
const PAD := {"A": JOY_BUTTON_A, "B": JOY_BUTTON_B, "Y": JOY_BUTTON_Y, "RB": JOY_BUTTON_RIGHT_SHOULDER, "up": JOY_BUTTON_DPAD_UP,
	"down": JOY_BUTTON_DPAD_DOWN, "left": JOY_BUTTON_DPAD_LEFT}


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	pass


func ok(what: String, good: bool, note := "") -> void:
	print("  %s %s%s" % ["ok  " if good else "FAIL", what, "  (" + note + ")" if note != "" else ""])
	bad += 0 if good else 1


func done(what: String) -> void:
	print("%s: %s" % [what, "all good" if bad == 0 else "%d bad" % bad])
	quit(bad)


func start(model: String) -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.hud:
			main.hud.settings["start_house"] = false
		if not Career.ENABLED and main.hud and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()
			break
	for k in 90:                         # (a first launch asks: controller, no tutorial)
		await process_frame
		if main.hud._input_ask:
			main.hud._answer_input(1)
		if main.hud._tut_ask:
			main.hud._answer_tutorial(false)
	bike = main.bike
	main._make_test_pad()
	var floor_ := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(6000, 10, 6000)
	floor_.add_child(shape)
	floor_.collision_layer = 0xFFFFFFFF
	main.add_child(floor_)
	floor_.global_position = Vector3(0, -453, 0)       # (its top at -448: main.gd resets a bike that falls below -460)
	for k in 20:
		await process_frame
	use(model)
	await ticks(5)


func use(model: String) -> void:
	bike.set_model(BikeCatalog.index_of(model))
	main._test_pad = Transform3D(Basis(), Vector3(1200, -448 + bike.wheel_r + 0.35, 1400))
	main._use_pad = true
	main.reset_bike()


func ticks(n: int) -> void:
	for i in n:
		await physics_frame


func secs(s: float) -> void:
	await ticks(roundi(s * 120.0))


func button(id: String, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = PAD[id]
	e.pressed = down
	e.pressure = 1.0 if down else 0.0
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func tap(id: String, s := 0.06) -> void:
	button(id, true)
	await secs(s)
	button(id, false)
	await ticks(2)


func axis(which: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = which
	e.axis_value = v
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func gas(v: float) -> void:
	axis(JOY_AXIS_TRIGGER_RIGHT, v)


func steer(v: float) -> void:
	axis(JOY_AXIS_LEFT_X, v)


func kmh() -> float:
	return bike.speed * 3.6
