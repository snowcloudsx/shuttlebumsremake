extends SceneTree
## The electric motocross bike's power slide, on the flat test pad: into a turn, then the gas.
##   Godot --headless --audio-driver Dummy --path . -s tools/mx_slide_check.gd -- --pit [--flick] [--wet] [--hp n] [--time s] [--pump] [--at 7,11] [--only m/s --steer s --gas g --trace] [--shots dir]
var main: Node
var bike: Bike
var bad := 0
var why := ""
var a := OS.get_cmdline_user_args()


func _init() -> void:
	_go.call_deferred()


func _under(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.DOWN * 10.0)
	q.exclude = [bike.get_rid()]
	var hit := bike.get_world_3d().direct_space_state.intersect_ray(q)
	return hit.position.y if not hit.is_empty() else p.y - 0.5


func _arg(k: String, d: float) -> float:
	return float(a[a.find(k) + 1]) if a.has(k) else d


func _go() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.hud:
			main.hud.settings["start_house"] = false
		if main.get("career_world") and main.career_world.foot and not LoadingScreen.up and main.bike and not main.bike.freeze:
			break
		if not Career.ENABLED and main.hud and main.hud._main and main.hud._main.visible and not LoadingScreen.up:
			main.hud._main.ride_pressed.emit()       # (career mode's off: from the main menu, on the saved map)
			break
	bike = main.bike
	main._make_test_pad()
	var floor_ := StaticBody3D.new()         # (the pad has edges and things on it: this one hasn't)
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(4000, 10, 4000)
	floor_.add_child(shape)
	floor_.collision_layer = 0xFFFFFFFF
	main.add_child(floor_)
	floor_.global_position = Vector3(0, -905, 0)
	main._test_pad = Transform3D(Basis(), Vector3(0, -900 + main._test_pad.origin.y - _under(main._test_pad.origin), 0))
	for k in 5:
		await physics_frame
	bike.set_model(BikeCatalog.index_of("varg"))
	main.set_physics_process(false)      # (it reads the keys into the bike)
	main.set_process(false)
	if main.career_world:
		main.career_world.process_mode = Node.PROCESS_MODE_DISABLED
	bike.motor_slide = _arg("--time", 0.4)
	bike.crashed.connect(func(w: String) -> void: why = w)
	bike.motor_hp = _arg("--hp", bike.motor_hp)
	if a.has("--wet"):
		WeatherGround.wet = 1.0
		WeatherGround.affects_riding = true
		print("SLIDE wet: grip %.2f" % WeatherGround.grip())
	if a.has("--shots"):
		await _pictures()
		quit()
		return
	if a.has("--flick"):
		for v: float in [8.0, 13.0, 19.0]:
			for every: float in [0.5, 0.9, 1.5]:
				await _flick(v, every)
		print("SLIDE CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
		quit()
		return
	if a.has("--only"):
		await _turn(_arg("--only", 16.0), _arg("--steer", 1.0), _arg("--gas", 1.0))
		quit()
		return
	for v: float in (Array(a[a.find("--at") + 1].split_floats(",")) if a.has("--at") else [7.0, 11.0, 16.0]):
		for steer: float in [0.25, 0.5, 1.0]:
			for gas: float in [0.0, 0.5, 1.0] :
				await _turn(v, steer, gas)
	print("SLIDE CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)


## A turn from 0.5 s, the gas from 1.5 s, held in the same turn until 4.5 s; then everything let go.
## With --pump the gas is let off for 0.3 s in every 0.8: that mustn't keep it sliding.
func _turn(v: float, steer: float, gas: float) -> void:
	var at: Transform3D = main._test_pad
	bike.reset_to(at, -at.basis.z * v)
	bike._slide_side = 0.0
	var hz := Engine.physics_ticks_per_second
	var most := 0.0
	var loose := 0.0             # s with the back out more than 8 deg
	var late := 0.0              # ... the most of it in the last second on the gas
	var after := 0.0
	var vend := 0.0
	var line := ""
	for k in int(5.6 * hz):
		var t := k / float(hz)
		bike.in_steer = steer if t > 0.5 and t < 4.5 else 0.0
		bike.in_throttle = gas if t > 1.5 and t < 4.5 and not (a.has("--pump") and fmod(t - 1.5, 0.8) > 0.5) else 0.0
		await physics_frame
		var y := rad_to_deg(bike.yaw_off) * -signf(bike.lean) if absf(bike.lean) > 0.05 else 0.0
		if t > 1.5 and t < 4.5:
			most = maxf(most, y)
			loose += 1.0 / hz if y > 8.0 else 0.0
			late = maxf(late, y) if t > 3.5 else 0.0
			vend = bike.speed
		if t > 5.3:
			after = absf(rad_to_deg(bike.yaw_off))
		if bike.is_crashed:
			break
		if a.has("--trace") and k % int(hz / 10) == 0:
			line += "%.0f/%.0f " % [y, absf(rad_to_deg(bike.lean))]
	print("SLIDE %4.0f km/h steer %4.2f gas %.1f: out %2.0f deg, for %.2f s, the last second %2.0f deg, %3.0f km/h, let go %2.0f%s" % [v * 3.6, steer, gas, most, loose, late,
		vend * 3.6, after, "  CRASHED: " + why if bike.is_crashed else ""])
	if line != "":
		print("   " + line)
	var good := not bike.is_crashed and most < 45.0 and after < 5.0
	var want := bike.motor_slide
	if gas == 0.0 or absf(steer) < 0.3 or want == 0.0:
		good = good and most < 14.0              # no gas, a gentle bend, or switched off: it stays on its line
	elif bike.motor_hp > 40.0 and want < 1.6:         # (a short slide doesn't get as far out)
		good = good and most > 9.0 * minf(want, 1.0) and late < 8.0 and loose < want + 0.35
	if not good:
		print("SLIDE BAD  ^")
	bad += int(not good)


## Flat out, from one side to the other and back.
func _flick(v: float, every: float) -> void:
	var at: Transform3D = main._test_pad
	bike.reset_to(at, -at.basis.z * v)
	var hz := Engine.physics_ticks_per_second
	var most := 0.0
	var sides := [0.0, 0.0]
	for k in int(6.0 * hz):
		var t := k / float(hz)
		bike.in_throttle = 1.0 if t > 0.3 and t < 5.0 else 0.0
		bike.in_steer = (1.0 if int(t / every) % 2 == 0 else -1.0) if t < 5.0 else 0.0
		await physics_frame
		most = maxf(most, absf(rad_to_deg(bike.yaw_off)))
		sides[int(bike.lean > 0.0)] = maxf(sides[int(bike.lean > 0.0)], rad_to_deg(bike.yaw_off) * -signf(bike.lean))
		if bike.is_crashed:
			break
	if bike.is_crashed or most > 60.0:
		print("   why: %s, at %s, %.2f s off the ground" % [why, bike.global_position.round(), bike.since_ground])
	print("SLIDE flick %2.0f km/h every %.1f s: rear out %2.0f / %2.0f deg, most %3.0f, ends %2.0f deg at %2.0f km/h%s" % [v * 3.6, every, sides[0], sides[1], most, absf(rad_to_deg(bike.yaw_off)), bike.speed * 3.6, "  CRASHED" if bike.is_crashed else ""])
	bad += int(bike.is_crashed or most > 60.0)


func _pictures() -> void:
	if main.hud._input_ask:
		main.hud._input_ask.hide()
	var dir := a[a.find("--shots") + 1]
	var at: Transform3D = Transform3D(Basis.looking_at(Vector3.FORWARD), Vector3(CareerPit.X + 5.0, 0, 84.0))
	at.origin.y = main.terrain.get_height(at.origin.x, at.origin.z)
	at = main._test_pad if a.has("--pad") else at
	bike.reset_to(at, -at.basis.z * 11.0)
	var c := Camera3D.new()
	main.add_child(c)
	c.make_current()
	if a.has("--pad"):
		var m := MeshInstance3D.new()
		m.mesh = PlaneMesh.new()
		(m.mesh as PlaneMesh).size = Vector2(600, 600)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.45, 0.36, 0.27)
		m.material_override = mat
		main.add_child(m)
		m.global_position = Vector3(0, -900, 0)
	for k in 330:
		var t := k / 120.0
		bike.in_steer = 0.8 if t > 0.4 else 0.0
		bike.in_throttle = 1.0 if t > 0.9 else 0.0
		await physics_frame
		if k in [100, 150, 200, 260]:
			var b := bike.global_transform
			var going := bike.linear_velocity.normalized()
			c.look_at_from_position(b.origin - going * 4.2 + Vector3.UP * 1.7, b.origin + Vector3.UP * 0.4)
			await process_frame
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("%s/slide_%d.png" % [dir, k])
