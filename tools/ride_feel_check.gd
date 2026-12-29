extends SceneTree
## Exercise the actual settings page. Use a scratch XDG_DATA_HOME and Dummy audio.
var failures := 0


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"
	var main := load("res://main.tscn").instantiate() as Node
	root.add_child(main)
	current_scene = main
	while not main.get("hud") or LoadingScreen.up:
		await process_frame
	var hud: Hud = main.hud
	var bike: Bike = main.bike
	var cam: ChaseCam = main.cam
	var field: RutField = main.ruts
	hud._pick_category(0)
	hud._pick_tab(hud._groups[0].names.find("Ride feel"))
	var rows := {
		cam: ["trail_look", "accel_motion", "speed_fov", "helmet_stability"],
		bike: ["head_stability", "limb_soak", "brake_shift", "trick_ease"],
		field: ["trail_wear", "loose_soil", "berm_build", "brake_bumps"]
	}
	for target: Object in rows:
		for key: String in rows[target]:
			var slider: HSlider = hud._w_sliders[key][0]
			expect(hud._open_page().is_ancestor_of(slider), key + " missing from page")
			expect(slider.value == (1.0 if key in ["trail_wear", "loose_soil"] else 0.0), key + " default")
			slider.value = 0.75
			expect(is_equal_approx(target.get(key), 0.75), key + " live change")
	hud._save()
	var saved := ConfigFile.new()
	saved.load("user://settings.cfg")
	for target: Object in rows:
		for key: String in rows[target]:
			expect(is_equal_approx(saved.get_value("settings", key, -1.0), 0.75), key + " save")
	bike.freeze = false
	bike.grounded[0] = true
	bike.linear_velocity = Vector3.FORWARD * 22.0
	bike.speed = 22.0
	bike.in_brake = 1.0
	bike.contact_roughness = 1.0
	bike._ride_stance(0.1)
	expect(bike.rider.stance_shift.z > 0 and bike.rider.stance_shift.y < 0, "brake and bump response")
	cam.mode = ChaseCam.Mode.CHASE
	cam._last_speed = 20.0
	cam._ride_framing(0.1, true)
	expect(cam._surge > 0 and cam._extra_fov > 0, "camera response")
	cam.snap()
	expect(cam._surge == 0 and cam._extra_fov == 0, "camera reset")
	field.clear()
	field._follow(Vector3.ZERO)
	var start := Vector3(0.0375, 0, 3)
	var end := start + Vector3.FORWARD * 6.0
	field.trail_wear = 0.0
	field._dig(start, end, 1.0, 1.0, Vector3.RIGHT, 1.0, 1.0, 1.0)
	expect(RutField._h.count(128) == RutField._h.size(), "wear disabled")
	field.trail_wear = 1.0
	for i in 6:
		field._dig(start, end, 1.0, 1.0, Vector3.RIGHT, 1.0, 1.0, 1.0)
	var heights: Array[float] = []
	for i in 60:
		heights.append(RutField._read(start + Vector3.FORWARD * (0.0375 + i * 0.075), 1 << 60))
	expect(heights.max() - heights.min() > 0.01, "braking corrugations")
	expect((Array(RutField._h).max() - 128) * RutField.SCALE > 0.04, "outside berm")
	field.clear()
	field.loose_soil = 0.0
	field._dig(start, end, 1.0, 1.0, Vector3.RIGHT, 1.0, 1.0, 1.0)
	expect(Array(RutField._h).max() == 128 and Array(RutField._h).min() < 128, "cut without side piles")
	field.clear()
	field.trail_wear = 2.0
	field.loose_soil = 2.0
	for i in 5:
		field._plough(start, end, 1.5, 1.0, Vector2.RIGHT, 1.0, 1.0, 1.0)
	expect(Array(RutField._d).min() < 128 and Array(RutField._h).max() > 128, "MX deep layer and banks")
	print("Ride feel failures: ", failures)
	quit(int(failures > 0))
