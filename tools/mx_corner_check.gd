extends SceneTree
## How the motorbikes go round a corner, on the flat test pad: into it at a speed, steer hard over, the gas (and the
## brakes before it). What comes out: how long 90 degrees takes, the tightest it goes, how far it's laid over, how far
## the back hangs out, how light the front gets, what speed it leaves with.
##   Godot --headless --fixed-fps 120 --audio-driver Dummy --path . -s tools/mx_corner_check.gd -- [--bike varg,crf] [--at 7,10] [--plan full,brake] [--sit] [--trace]
var main: Node
var bike: Bike
var why := ""
var a := OS.get_cmdline_user_args()
var rows := {}


func _init() -> void:
	_go.call_deferred()


func _arg(k: String, d: String) -> String:
	return a[a.find(k) + 1] if a.has(k) else d


func _go() -> void:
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
	bike = main.bike
	main._make_test_pad()
	var floor_ := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(4000, 10, 4000)
	floor_.add_child(shape)
	floor_.collision_layer = 0xFFFFFFFF
	main.add_child(floor_)
	floor_.global_position = Vector3(0, -905, 0)
	for k in 5:
		await physics_frame
	main.set_physics_process(false)
	main.set_process(false)
	bike.crashed.connect(func(w: String) -> void: why = w)
	for id: String in _arg("--bike", "crf").split(","):
		bike.set_model(BikeCatalog.index_of(id))
		await physics_frame
		main._test_pad = Transform3D(Basis(), Vector3(1200, -900 + bike.wheel_r + 0.35, 900))      # (well away from what stands on the pad)
		for v: float in (Array(_arg("--at", "7,10,14,19").split_floats(","))):
			for plan: String in _arg("--plan", "coast,half,full,brake,exit").split(","):
				await _corner(id, v, plan)
	quit()


func _corner(id: String, v: float, plan: String) -> void:
	var at: Transform3D = main._test_pad
	bike.reset_to(at, -at.basis.z * v)
	why = ""
	var hz := float(Engine.physics_ticks_per_second)
	var head := 0.0
	var last := Vector3.ZERO
	var t90 := -1.0
	var t180 := -1.0
	var v90 := 0.0
	var tight := INF
	var lean := 0.0
	var out := 0.0
	var held := 0.0
	var n := 0
	var front := 0.0
	var tl := -1.0
	var line := ""
	for k in int(4.5 * hz):
		var t := k / hz
		var turning := t > 0.5
		var out_of_it := plan == "exit" and absf(head) > deg_to_rad(75.0)
		bike.in_steer = 1.0 if turning and not out_of_it else 0.0
		bike.in_sit = a.has("--sit") and t > 0.2 and not out_of_it
		bike.in_brake = 1.0 if plan == "brake" and t > 0.25 and t < 0.95 else 0.0
		bike.in_throttle = {"coast": 0.0, "half": 0.5 if t > 0.9 else 0.0, "full": 1.0 if t > 0.9 else 0.0, "brake": 0.8 if t > 1.15 else 0.0, "exit": 1.0 if t > 0.9 else 0.0}[plan]
		await physics_frame
		var g := Vector3(bike.linear_velocity.x, 0, bike.linear_velocity.z)
		if turning and last.length() > 1.0 and g.length() > 1.0:
			var d := last.signed_angle_to(g, Vector3.UP)
			head += d
			if absf(d) * hz > 0.2 and t > 0.8:
				tight = minf(tight, g.length() / (absf(d) * hz))
		last = g
		var out_now := rad_to_deg(bike.yaw_off) * -signf(bike.lean) if absf(bike.lean) > 0.05 else 0.0
		lean = maxf(lean, absf(rad_to_deg(bike.lean)))
		if tl < 0.0 and absf(rad_to_deg(bike.lean)) > 30.0:
			tl = t - 0.5
		out = maxf(out, out_now)
		if t > 1.6 and absf(head) < PI:
			held += out_now
			n += 1
		front = maxf(front, rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1))))
		if t90 < 0.0 and absf(head) > PI * 0.5:
			t90 = t - 0.5
			v90 = bike.speed
		if t180 < 0.0 and absf(head) > PI:
			t180 = t - 0.5
		if bike.is_crashed:
			break
		if a.has("--trace") and k % 12 == 0:
			line += "%.1fs %.0fkmh L%.0f out%.0f nose%.0f slip%.2f ride%.2f st%.0f g%d%d\n    " % [t, bike.speed * 3.6, absf(rad_to_deg(bike.lean)), out_now, rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1))), bike.power_slide, bike._slide_ride, rad_to_deg(bike.steer) * signf(bike.lean), int(bike.grounded[0]), int(bike.grounded[1])]
	print("CORNER %-7s %3.0f km/h %-5s  90 in %5.2f s  180 in %5.2f s  tightest %5.1f m  lean %2.0f (30 deg in %.2f s)  rear out %2.0f, held %4.1f  nose %2.0f  leaves 90 at %2.0f km/h, ends at %2.0f%s" % [
		id, v * 3.6, plan, t90, t180, tight, lean, tl, out, held / maxf(n, 1), front, v90 * 3.6, bike.speed * 3.6, "  CRASHED: " + why if bike.is_crashed else ""])
	if line != "":
		print("    " + line)
