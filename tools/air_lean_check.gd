extends SceneTree
## Run in a scratch project. Give both runs the same upward
## velocity during a turn to isolate the air controls from terrain shape.
var main: Node
var bike: Bike

func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 60000:
		await process_frame
		if main.get("hud"):
			main.hud.settings["start_house"] = false     # (straight to the menu, not in the house)
		if main.get("hud") and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()
			break
	while (paused or main.bike.freeze) and Time.get_ticks_msec() - t0 < 75000:
		await process_frame
	bike = main.bike
	main._make_test_pad()
	for k in 5:
		await physics_frame
	main.set_physics_process(false)
	main.set_process(false)
	var failures := 0
	var control: Button = main.hud._toggles["low_air_spin_control"]
	main.hud._toggles["air_controls"].button_pressed = false
	for model in ["fr29", "v10"]:
		bike.set_model(BikeCatalog.index_of(model))
		for turn in [-0.6, 0.6]:
			for enabled in [false, true]:
				control.button_pressed = enabled
				if bike.air_lean != enabled:
					failures += 1
				var at: Transform3D = main._test_pad
				bike.reset_to(at, -at.basis.z * 12.0)
				var hz := Engine.physics_ticks_per_second
				for f in int(0.74 * hz):
					bike.in_steer = turn if f > hz * 0.25 else 0.0
					await physics_frame
				var lip := rad_to_deg(bike.lean)
				bike.linear_velocity += Vector3.UP * 3.1
				for f in int(0.95 * hz):
					await physics_frame
					if f == int(0.30 * hz) and enabled:
						if bike.lean * turn <= 0.0 or absf(rad_to_deg(bike.lean)) < absf(lip) * 0.75:
							failures += 1
					if f == int(0.85 * hz) and enabled and (bike.is_crashed or bike.since_ground > 0.08):
						failures += 1
					if not enabled and bike._air_lean_weight() != 0.0:
						failures += 1
					if f in [int(0.15 * hz), int(0.30 * hz), int(0.45 * hz), int(0.85 * hz)]:
						var body := bike._rider_body.basis
						print("RUN ",model," ",turn," ",enabled," lip %.1f t %.2f air %.2f roll %.1f rider %.1f carry %.2f crash "%[lip,float(f)/hz,bike.since_ground,rad_to_deg(bike.lean),rad_to_deg(atan2(-body.x.y,body.y.y)),bike._air_lean_weight()],bike.is_crashed)
		# A held full stick requests spin through Consistent tricks after takeoff.
		for turn in [-1.0, 1.0]:
			for enabled in [false, true]:
				control.button_pressed = enabled
				var intent := StickIntent.new()
				var at: Transform3D = main._test_pad
				bike.reset_to(at, -at.basis.z * 12.0)
				var hz := Engine.physics_ticks_per_second
				var spun := false
				for f in int(1.65 * hz):
					bike.in_steer = turn if f > hz * 0.25 else 0.0
					intent.step(bike, 1.0 / hz, false)
					if f == int(0.74 * hz):
						bike.linear_velocity += Vector3.UP * 3.1
					await physics_frame
					spun = spun or bike.spinning
				print("HELD ",model," ",turn," enabled ",enabled," spun ",spun," hold ",bike._carve_hold," air ",bike.since_ground)
				if spun == enabled: failures += 1
		bike.stick_spin = 0
	# Check the state transitions independently of the shape of the test pad.
	bike.reset_to(main._test_pad)
	bike.fwd_speed = 12.0
	bike.lean = 0.45
	bike.in_steer = 0.6
	for input in ["in_pop", "in_whip", "in_rear_whip", "in_pitch", "in_tuck", "in_steer"]:
		bike.since_ground = 0.0
		bike._track_air_lean()
		bike.since_ground = 0.2
		if bike._air_lean_weight() < 0.99:
			failures += 1
		var previous: Variant = bike.get(input)
		bike.set(input, true if previous is bool else -0.8)
		bike._track_air_lean()
		if bike._air_lean_weight() != 0.0:
			failures += 1
		bike.set(input, previous)
	bike.since_ground = 0.0
	bike._track_air_lean()
	bike.since_ground = 0.81
	if bike._air_lean_weight() != 0.0:
		failures += 1
	print("AIR LEAN failures ", failures)
	quit(1 if failures else 0)
