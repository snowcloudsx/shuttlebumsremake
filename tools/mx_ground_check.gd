extends SceneTree
## What the electric motocross bike does to the ground, and how other players see and hear it.
##   Godot [--headless] --audio-driver Dummy --path . -s tools/mx_ground_check.gd -- --pit [--part ground|other] [--shots dir]
## MX GROUND ok / BAD lines, then MX GROUND: ALL OK.

var main: Node
var bike: Bike
var bad := 0
var shots := ""
var fake := false                 # bike.gd doesn't set motor_load (yet): do it here


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	for k in 6000:
		await process_frame
		if main.get("career_world") and main.career_world.foot and not LoadingScreen.up and main.bike and not main.bike.freeze:
			break
	bike = main.bike
	if main.hud._input_ask:                   # (the first launch's question)
		main.hud._input_ask.queue_free()      # (still there, even hidden, it holds the brakes)
		main.hud._input_ask = null
	Bike.TireDust.roost_enabled = true        # (the clods are part of "Dust roosts", which a player may have off)
	var a := OS.get_cmdline_user_args()
	if a.has("--shots"):
		shots = a[a.find("--shots") + 1]
	var part: String = a[a.find("--part") + 1] if a.has("--part") else ""
	if part != "other":
		await _ground()
	if part != "ground":
		await _other()
	print("MX GROUND: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)


func _say(what: String, good: bool) -> void:
	print("MX GROUND %s  %s" % ["ok " if good else "BAD", what])
	bad += int(not good)


func _snap(name: String) -> void:
	if shots != "" and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s/%s.png" % [shots, name])


## One straight run over dirt; returns [most dig, most clods, big cloud ever on, deepest rut m, widest rut cells].
func _run(x: float, v: float, gas: bool, tag: String) -> Array:
	Input.action_release("throttle")
	var z := 84.0
	var b := Basis.looking_at(Vector3.FORWARD)
	main._place_bike(Transform3D(b, Vector3(x, main.terrain.get_height(x, z), z)), -b.z * v)
	main.ruts.clear()
	for k in 30:
		await physics_frame
	if gas:
		Input.action_press("throttle")
	var dig := 0.0
	var clods := false
	var cloud := false
	var pts: Array[Vector3] = []
	for k in 150:
		await physics_frame
		if fake:
			bike.motor_load = bike.in_throttle if not bike.moto.is_empty() else 0.0
		var t: Node = bike._dust
		dig = maxf(dig, Bike.TireDust.motor_dig(bike))
		clods = clods or t._spray.emitting
		if t._cloud.emitting and not cloud:
			cloud = true
			print("MX GROUND      cloud at tick %d: scrub %.2f, drive %.2f, skid %.2f, lean %.2f" % [k, bike._dust_contacts[0].strength, bike._dust_contacts[0].drive, bike.contact_skid[0], bike.lean])
		if k % 5 == 0 and bike.grounded[0]:
			pts.append(bike.contact_position[0])
		if k == 60 or k == 110:
			await _snap("%s_%d" % [tag, k])
			if k == 110 and shots != "":
				var was := root.get_camera_3d()
				var c := Camera3D.new()
				main.add_child(c)
				c.fov = 50.0
				c.look_at_from_position(bike.global_position + Vector3(-3.6, 0.9, 1.6), bike.global_position + Vector3(0, 0.3, 1.0))
				c.make_current()
				await process_frame
				await _snap("%s_side" % tag)
				was.make_current()
				c.queue_free()
	Input.action_release("throttle")
	var ended := bike.speed
	var fell := bike.is_crashed
	bike.motor_load = 0.0
	if not pts.is_empty():                   # back to the middle: only the ground around the bike can be read
		var mid := pts[pts.size() / 2]
		main._place_bike(Transform3D(b, Vector3(mid.x + 1.5, main.terrain.get_height(mid.x + 1.5, mid.z), mid.z)), Vector3.ZERO)
	for k in RutField.FRESH_TICKS + 10:      # (a groove you're still cutting isn't felt yet)
		await physics_frame
	var deep := 0.0
	var wide := 0
	for p in pts.slice(0, -4):
		var n := 0
		for i in range(-8, 9):
			var d: float = RutField.depth_at(p + Vector3(i * 0.0375, 0, 0))
			deep = minf(deep, d)
			n += int(d < -0.001)
		wide = maxi(wide, n)
	return [dig, clods, cloud, -deep, wide, ended, fell]


func _ground() -> void:
	fake = FileAccess.get_file_as_string("res://scripts/bike.gd").count("motor_load") < 2
	if fake:
		print("MX GROUND      (motor_load made up here)")
	var x := CareerPit.X + 5.0
	var got := {}
	for m in ["v10", "varg"]:
		bike.set_model(BikeCatalog.index_of(m))
		for gas in [false, true]:
			var r := await _run(x, 6.0, gas, "%s_%s" % [m, "gas" if gas else "roll"])
			got["%s%d" % [m, int(gas)]] = r
			print("MX GROUND      %s, %s: dig %.2f, clods %s, big cloud %s, rut %.1f mm deep, %d wide, %.1f m/s at the end%s" % [m, "gas" if gas else "rolling", r[0], r[1], r[2], r[3] * 1000.0, r[4], r[5], ", CRASHED" if r[6] else ""])
	_say("a bicycle never digs with a motor", got["v100"][0] == 0.0 and got["v101"][0] == 0.0)
	_say("nor does the MX just rolling", got["varg0"][0] < 0.02 and not got["varg0"][1])
	_say("on the gas it does, with clods", got["varg1"][0] > 0.5 and got["varg1"][1])
	_say("no big cloud in the camera's way from the motor alone", not got["varg1"][2])
	_say("its rut is wider and deeper than a bicycle's", got["varg1"][3] > got["v101"][3] and got["varg1"][4] > got["v101"][4])
	_say("but within what it may dig", got["varg1"][3] <= 0.25)


func _other() -> void:
	var look: Dictionary = GarageLook.current.duplicate(true)
	GarageLook.set_bike(look, BikeCatalog.index_of("varg"))
	var r := RemoteRider.new()
	main.add_child(r)
	r.build(bike, look, "somebody")
	bike.set_model(BikeCatalog.index_of("varg"))
	main._place_bike(Transform3D(Basis.looking_at(Vector3.FORWARD), Vector3(CareerPit.X + 5.0, main.terrain.get_height(CareerPit.X + 5.0, 84.0), 84.0)), Vector3.ZERO)
	for k in 60:
		await process_frame
	_say("it's built as the MX", BikeCatalog.at(r._model)["id"] == "varg")
	var parts: Array = bike.replay_parts().map(func(n: Node3D) -> Transform3D: return n.transform)
	var bones: Array = []
	for k in bike.rider.skin.skeleton.get_bone_count():
		bones.append(bike.rider.skin.skeleton.get_bone_pose(k))
	var at := bike.global_transform.translated(Vector3(2.2, 0, 0))
	var to_rider := bike.global_transform.affine_inverse() * bike.rider.skin.global_transform
	var eye := at.origin + Vector3(6, 2, 0)
	var v := 0.0
	var top := 0.0
	var load_up := 0.0
	var t0 := Time.get_ticks_usec()
	var home := at.origin
	while Time.get_ticks_usec() - t0 < 2500000:
		var t := (Time.get_ticks_usec() - t0) / 1e6
		v = 6.0 * t
		at.origin = home + Vector3.FORWARD * 3.0 * t * t
		r.pose([at, at * to_rider, parts, bones], at.origin + Vector3(6, 2, 0))
		await process_frame
		if r._motor:
			top = maxf(top, r._motor._want_rate)
			load_up = maxf(load_up, r._motor._want_load)
	var ideal: float = v / float(BikeCatalog.at(r._model)["r"]) * float(bike.moto["reduction"])
	_say("its motor follows its speed: %.0f rad/s, %.0f wanted; load %.2f" % [top, ideal, load_up], absf(top - ideal) < ideal * 0.15 and load_up > 0.4)
	if shots != "":
		var c := Camera3D.new()
		main.add_child(c)
		c.fov = 50.0
		c.look_at_from_position(at.origin + Vector3(-3.2, 0.9, -1.4), at.origin + Vector3(0, 0.5, 0))
		c.make_current()
		for k in 4:
			r.pose([at, at * to_rider, parts, bones], at.origin + Vector3(6, 2, 0))
			await process_frame
		await _snap("other")
	for k in 60:
		await process_frame
		OS.delay_msec(8)
	_say("nobody posing it: silent", r._motor != null and r._motor._want_gain == 0.0 and RemoteRider._heard.is_empty())
	r.pose([at, at * to_rider, parts, bones], at.origin + Vector3(200, 2, 0))
	_say("far off: silent", RemoteRider._heard.is_empty())
	GarageLook.set_bike(look, 0)
	r.set_look(look)
	r.pose([at, at * to_rider, parts, bones], at.origin + Vector3(6, 2, 0))
	_say("back on a bicycle: no motor", RemoteRider._heard.is_empty() and BikeCatalog.at(r._model)["id"] == "v10")
	r.free()
	# replays: a saved clip keeps the motor's spray, and one from before it still loads
	var fr = null
	for run in main.replay._runs:
		if not run.frames.is_empty():
			fr = run.frames[-1]
	_say("a replay was recording", fr != null)
	if fr:
		fr.dust.contacts[0].drive = 0.7
		var d: Array = main.replay._pack_frame(fr)
		_say("a saved clip keeps the spray", is_equal_approx(main.replay._unpack_frame(d).dust.contacts[0].drive, 0.7))
		d[13][0][0] = (d[13][0][0] as Array).slice(0, 4)
		_say("an old clip still loads, without", main.replay._unpack_frame(d).dust.contacts[0].drive == 0.0)
