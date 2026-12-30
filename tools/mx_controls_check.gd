extends "res://tools/ride_check_base.gd"
## Run with an isolated XDG_DATA_HOME and --headless --fixed-fps 120 --audio-driver Dummy.

func lever(held: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = JOY_BUTTON_DPAD_RIGHT
	e.pressed = held
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func launch(pull: bool) -> float:
	main.reset_bike()
	gas(0.0)
	await secs(0.6)
	lever(pull)
	if pull:
		await ticks(8)
		gas(1.0)
		await secs(0.48)
		ok("free rev without drive",bike.engine.rpm>8500 and absf(bike.fwd_speed)<0.35 and bike._motor_f==0.0, "%.0f rpm %.2f m/s" % [bike.engine.rpm,bike.fwd_speed])
		lever(false)
	else:
		gas(1.0)
	var peak := 0.0
	for i in 80:
		await physics_frame
		peak = maxf(peak,rad_to_deg(asin(clampf(-bike.global_basis.z.y,-1,1))))
	gas(0.0)
	ok("launch",not bike.engine.stalled and bike.fwd_speed>2.0 and not bike.is_crashed)
	return peak


func jump(scrub: bool) -> float:
	main.reset_bike()
	await secs(0.5)
	main.hud.settings["mx_air_control"] = scrub
	Input.action_press("tuck")
	axis(JOY_AXIS_RIGHT_X,0.9)
	bike.reset_to(main._test_pad,Vector3(0,7,-14))
	var height := 0.0
	for i in 85:
		await physics_frame
		height = maxf(height,bike.global_position.y-main._test_pad.origin.y)
	Input.action_release("tuck")
	axis(JOY_AXIS_RIGHT_X,0.0)
	return height


func _go() -> void:
	await start("ktm")
	ok("assists by default",not bike.manual_clutch and not bike.mx_air_control)
	for model in ["ktm","crf"]:
		use(model)
		main.hud.settings["manual_clutch"] = false
		var normal := await launch(false)
		main.hud.settings["manual_clutch"] = true
		var popped := await launch(true)
		ok(model+" clutch lifts front",popped>normal+2.0,"%.2f vs %.2f" % [popped,normal])
		axis(JOY_AXIS_TRIGGER_LEFT,1.0)
		await secs(2.0)
		ok("stall on stop",bike.engine.stalled and bike.motor_rate()==0 and bike.engine.force(bike.mass)==0)
		lever(true)
		await secs(0.3)
		ok("starter takes time",bike.engine.stalled)
		await secs(0.4)
		ok("restart disconnected",not bike.engine.stalled and bike.engine.rpm>1500 and bike.engine.coupling==0.0)
		axis(JOY_AXIS_TRIGGER_LEFT,0.0)
		lever(false)
		main.reset_bike()
		await secs(0.6)
		ok("spawn safe",not bike.engine.stalled)
	main.hud.settings["mx_air_control"] = true
	use("varg")
	await ticks(10)
	ok("no clutch on electric",not bike.manual_clutch and bike.engine==null)
	bike.reset_to(main._test_pad,Vector3(0,9,-14))
	await secs(0.22)
	gas(1.0)
	await secs(0.14)
	gas(0.0)
	var before := bike._wheel_pitch
	axis(JOY_AXIS_TRIGGER_LEFT,1.0)
	await secs(0.15)
	ok("brake transfers wheel momentum",bike._wheel_pitch < before-0.15 and bike.since_ground>0.2, "%.2f to %.2f" % [before,bike._wheel_pitch])
	var locked := bike._wheel_pitch
	await secs(0.25)
	ok("locked wheel stops pitching",bike._wheel_pitch>=locked-0.01)
	axis(JOY_AXIS_TRIGGER_LEFT,0.0)
	ok("scrub scale",Bike.scrub_lip(5,12,1)>Bike.scrub_lip(5,12,0.5) and Bike.scrub_lip(-1,15,1)==0 and Bike.scrub_lip(4,2,1)==0)
	var regular := await jump(false)
	var scrubbed := await jump(true)
	ok("scrub lowers jump",scrubbed>0.3 and scrubbed<regular-0.2,"%.2f m vs %.2f m" % [scrubbed,regular])
	done("MX controls")
