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
	var canopy: CanopyLight = main.canopy
	var air := canopy.air
	var w: Weather = main.weather
	hud._pick_category(2)
	hud._pick_tab(hud._groups[2].names.find("Atmosphere"))
	var keys := ["valley_mist", "wind_dust", "sun_shafts"]
	for key: String in keys:
		var slider: HSlider = hud._w_sliders[key][0]
		expect(hud._open_page().is_ancestor_of(slider), key + " page")
		slider.value = 0.0
	expect(air.strength == Vector3.ZERO and not air.visible, "all disabled")
	for key: String in keys:
		hud._w_sliders[key][0].value = 0.75
	expect(air.strength == Vector3.ONE * 0.75, "live strength")
	hud._save()
	var saved := ConfigFile.new()
	saved.load("user://settings.cfg")
	for key: String in keys:
		expect(is_equal_approx(saved.get_value("settings", key, -1.0), 0.75), key + " save")
	w.house_sky = {}
	w.covered = false
	w.sun.rotation_degrees = Vector3(-50, 30, 0)
	w.state().merge({"w_rain": 0.0, "w_snow": 0.0}, true)
	WeatherGround.wet = 0.0
	WeatherGround.snow = 0.0
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.make_current()
	air.update_air(0.2, main.terrain, w, 1.0)
	expect(air.visible and air.multimesh.visible_instance_count > 0, "outdoor batch")
	var weights: Vector3 = air._mat.get_shader_parameter("weights")
	expect(weights.x > 0 and weights.y > 0 and weights.z > 0, "dry daylight")
	var total := air.multimesh.visible_instance_count
	# Synchronize the rendering thread before reading the uploaded instance data.
	RenderingServer.force_sync()
	var dusty: Array[Vector3] = []
	for i in air.multimesh.visible_instance_count:
		if air.multimesh.get_instance_custom_data(i).g > 0.5:
			dusty.append(air.multimesh.get_instance_transform(i).origin)
	air.configure({"valley_mist": 0.0, "wind_dust": 0.75, "sun_shafts": 0.0})
	air.update_air(0.2, main.terrain, w, 1.0)
	RenderingServer.force_sync()
	var dust_count := air.multimesh.visible_instance_count
	print("Air batch ", total, " dust ", dusty.size(), " isolated ", dust_count, " first ", air.multimesh.get_instance_custom_data(0))
	expect(dust_count > 0 and dust_count < total, "dust alone")
	# The dummy renderer discards per-instance transforms and colours.
	if DisplayServer.get_name() != "headless":
		expect(dusty.size() == dust_count, "independent dust count")
	for i in mini(dusty.size(), air.multimesh.visible_instance_count):
		expect(dusty[i] == air.multimesh.get_instance_transform(i).origin, "stable dust position")
	air.configure({"valley_mist": 0.75, "wind_dust": 0.0, "sun_shafts": 0.75})
	air.update_air(0.2, main.terrain, w, 1.0)
	expect(dust_count + air.multimesh.visible_instance_count == total, "independent batches")
	air.configure(hud.settings)
	WeatherGround.wet = 1.0
	air.update_air(0.2, main.terrain, w, 0.0)
	weights = air._mat.get_shader_parameter("weights")
	expect(weights.x > 0 and weights.y == 0 and weights.z == 0, "wet overcast")
	w.covered = true
	air.update_air(0.01, main.terrain, w, 1.0)
	expect(not air.visible, "under cover")
	print("Atmosphere failures: ", failures)
	quit(int(failures > 0))
