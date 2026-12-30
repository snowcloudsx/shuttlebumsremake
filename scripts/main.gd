extends Node3D
## Builds the world, wires input to the bike, handles crash / reset / menu.
## Run with `-- --autotest <dir>` to drive a scripted ride, print telemetry and save screenshots.

const RideAudio := preload("res://scripts/ride_audio.gd")
const RideReplay := preload("res://scripts/ride_replay.gd")
const EditorFeatures := preload("res://scripts/editor_features.gd")

var weather: Weather
var terrain: Terrain
var bike: Bike
var cam: ChaseCam
var hud: Hud
var ragdoll: Ragdoll
var ambience: Ambience
## Keep one decoder active. The original master is about 2 dB louder.
const MUSIC_TRACKS := [
	{"path": "res://assets/audio/last_lift.mp3", "title": "Last Lift", "artist": "Loam", "gain": 0.0},
	{"path": "res://assets/audio/blue_hour.mp3", "title": "Blue Hour", "artist": "Loam", "gain": 0.0},
	{"path": "res://assets/audio/loam bg music.mp3", "title": "Loam Theme", "artist": "cobbomusic", "gain": -2.0},
]
var music: AudioStreamPlayer
var music_index := 0
var _music_riding := false
const MUSIC_FADE_IN := 1.5
const MUSIC_FADE_OUT := 1.0
var _music_volume := 0.5     # the Music slider (Settings > Sound)
var _music_fade := 0.0       # 0 = silent .. 1 = full volume
var music_hold := false      # paused with the pause menu player's play / pause
var progress: Progress          # rider XP, levels and race medals (unlock Garage kits)
var _tutorial_after_load := false
var tutorial: Tutorial         # the tutorial (on its own course; main menu > TUTORIAL, Pause > Tutorial)
var combo: ComboScore           # Settings > Riding > HUD > Combos & run score
var media: MediaControl      # Settings > Sound > Use my music app (Spotify etc. on this computer)
var build: BuildMode
var ride_audio: RideAudio
var replay: RideReplay
var community: Community
var race: Race
var net: Net
var net_hud: NetHud
var train: TrainRun          # trains: party runs started together (chat: /train ...)
var train_menu: TrainMenu    # pause menu > Train
var touch: TouchControls
var _touch_was_visible := false
var _test_pad := Transform3D()
var _use_pad := false
var _use_rollers := false
var _editor_start: Dictionary = {}
var start_wheel: StartWheel
var _editor_touch_visible := false
var _web := OS.has_feature("web")

var _auto := false
var _auto_dir := ""
var _auto_t := 0.0

var map_name := "Green Hills"
var career_world: CareerWorld  # career mode's world, on a career map only (null otherwise)
var ruts: RutField             # ruts and brake marks dug into the ground
var canopy: CanopyLight
var features: Node3D


func _exit_tree() -> void:
	Bike.release_visual_templates()


func _ready() -> void:
	var render_job := _arg_after("--render-replay")    # a desktop replay video render (RideReplay)
	if render_job == "" and not StoreBuild.steam() and Updater.boot(get_tree()):
		process_mode = Node.PROCESS_MODE_DISABLED     # restarting into a downloaded update
		return
	if render_job == "" and OS.get_cmdline_user_args().is_empty() and Graphics.renderer_boot(get_tree()):
		process_mode = Node.PROCESS_MODE_DISABLED     # restarting once on the Fast renderer (laptops)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var joining := Net.pending_join != ""     # Join on a friend downloaded their map: ride straight in
	if _web:
		# MSAA, LOD, shadows and view distance come from the Graphics settings (Graphics.apply)
		Engine.max_physics_steps_per_frame = 4
	var args := OS.get_cmdline_user_args()
	var ai := args.find("--autotest")
	if ai >= 0:
		_auto = true
		if not args.has("--loading-shots"):
			Terrain.default_style = Terrain.Style.GREEN_HILLS    # tests and tours keep riding Green Hills
		_auto_dir = args[ai + 1] if args.size() > ai + 1 else "user://"
		# fast-forward: run K physics ticks per real frame while each tick stays 1/120 s,
		# so the physics is identical to the game, just simulated faster (not for screenshots)
		if (not args.has("--tour") or args.has("--moto-tour")) and not args.has("--realtime") and not args.has("--bench"):
			var k := 8
			Engine.physics_ticks_per_second = 120 * k
			Engine.time_scale = float(k)
			Engine.max_physics_steps_per_frame = 16 * k
	var mi := args.find("--map")          # -- --map N: start on this ground (Terrain.Style) if nothing is saved
	if mi >= 0 and args.size() > mi + 1:
		Terrain.default_style = clampi(int(args[mi + 1]), 0, Terrain.STYLE_NAMES.size() - 1)
	if Career.ENABLED and (args.has("--pit") or args.has("--career") and Career.asked()):   # career's first line, straight in (its test start)
		CareerWorld.enter("pit")
	_setup_input()
	_mark("engine + autoloads")
	if not _auto and render_job == "":
		# loading screen: the world is built a step at a time with a frame drawn in between;
		# nothing rides or reads input until it's done
		var style := clampi(Terrain.saved_style(), 0, Terrain.STYLE_NAMES.size() - 1)
		if Terrain.career_map != "":
			style = Terrain.Style.FOREST
		_loader = LoadingScreen.new(Race.community_map_name(), style)
		get_tree().root.add_child.call_deferred(_loader)
		_was_paused = get_tree().paused
		get_tree().paused = true
		_set_main_processing(false)
	await _load_step("Setting up the sky", 0.02)
	_setup_env()
	_mark("env")
	CoEdit.recover_backup()        # a co-editing session's leftover backup of your own map
	terrain = Terrain.new()
	terrain.process_mode = Node.PROCESS_MODE_PAUSABLE
	await _load_step("Shaping the terrain", 0.06)
	var t0 := Time.get_ticks_msec()
	terrain.generate(1337)
	map_name = terrain.map_title()
	Weather.map_mood = terrain.style        # 0 Green Hills, 1 Ridgelands, 2 Badlands, 3 Forest
	Weather.clear_air = terrain.is_virgin()
	print("terrain generated in %d ms" % (Time.get_ticks_msec() - t0))
	add_child(terrain)
	_mark("terrain add")
	await _load_step("Placing jumps and features", 0.30)
	features = EditorFeatures.new()
	features.terrain = terrain
	add_child(features)
	_mark("features")
	await _load_step("Placing rocks", 0.34)
	add_child(TrailRocks.create(terrain))
	if terrain.is_stitches():
		add_child(TenStitches.create(terrain))       # its rock gardens, slabs, roots, logs and signs
	_mark("rocks")
	await _load_step("Dressing the trails", 0.40)
	add_child(TrailProps.create(terrain))
	_mark("props")
	await _load_step("Laying the dirt", 0.46)
	var trail_ground := TrailGround.create(terrain)   # sandy jump sections, scrub + pines (day2video3)
	add_child(trail_ground)
	_mark("trail_ground")
	await _load_step("Growing the undergrowth", 0.52)
	add_child(Undergrowth.create(terrain))              # ferns / bushes beside the trails (day2video2)
	_mark("undergrowth")
	await _load_step("Planting trees", 0.58)
	var scenery := MapScenery.create(terrain)          # Forest trees + lake / Badlands junipers, vista ring
	add_child(scenery)
	_mark("scenery")
	await _load_step("Lighting the forest", 0.64)
	canopy = CanopyLight.create(terrain, weather, trail_ground)   # dappled light under trees (day2video4)
	canopy.scenery = scenery
	add_child(ForestCover.create(terrain))                        # plants on the ground (day2video3)
	add_child(canopy)
	_mark("canopy")
	await _load_step("Building the bike", 0.68)
	bike = Bike.new()
	bike.terrain = terrain
	bike.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(bike)
	_mark("bike")
	WeatherGround.terrain = terrain
	ambience.terrain = terrain
	WeatherFx.wash()                          # a new map: a clean bike
	add_child(WeatherFx.new(bike))
	add_child(WeatherField.new(bike))
	# ruts and brake marks dug into the ground itself (the old flat track / scar overlays,
	# TireTracks and CarveRuts, are no longer added)
	ruts = RutField.new(bike)
	add_child(ruts)
	if Terrain.career_map != "":
		career_world = CareerWorld.new(self)
		add_child(career_world)
	bike.crashed.connect(_on_crash)
	bike.crashed.connect(func(_r: String) -> void: _rumble(0.6, 1.0, 0.45))
	bike.landed.connect(func(load: float) -> void:
		var k := smoothstep(1.0, 9.0, load)
		if k > 0.05:
			_rumble(0.25 + 0.5 * k, 0.9 * k, 0.12 + 0.18 * k)
		elif bike.last_landing_clean and bike.landing_assist < 0.999:
			_rumble(0.3, 0.0, 0.06))       # Landing assist lowered: a light tick for a clean landing
	weather.attach_flashlight(bike)
	cam = ChaseCam.new()
	cam.process_mode = Node.PROCESS_MODE_PAUSABLE
	cam.bike = bike
	cam.terrain = terrain
	add_child(cam)
	cam.make_current()
	await _load_step("Loading sounds", 0.86)
	ride_audio = RideAudio.new()
	ride_audio.bike = bike
	ride_audio.terrain = terrain
	ride_audio.weather = weather
	add_child(ride_audio)
	_mark("audio")
	await _load_step("Setting up menus", 0.90)
	hud = Hud.new()
	hud.map_name = map_name
	add_child(hud)
	hud.tutorial = tutorial      # (made in _setup_env, before the HUD: the main menu's TUTORIAL and Pause > Tutorial use it)
	_mark("hud")
	hud.bike = bike
	hud.reset_requested.connect(func() -> void:
		if at_home():
			_ride_home(house.restart_xf())
		else:
			reset_bike())
	hud.tutorial_requested.connect(func() -> void:
		if _loader:
			_tutorial_after_load = true      # (the first launch's question can be answered while it loads)
		else:
			tutorial.open(""))
	hud.replay_requested.connect(_watch_replay)
	hud.route_requested.connect(_switch_route)
	hud.editor_requested.connect(_open_editor_from_pause)
	hud.ride_requested.connect(_start_ride)
	hud.main_menu_requested.connect(_show_main_menu)
	hud.park_requested.connect(_start_park)
	hud.urban_requested.connect(_start_urban)
	hud.custom_map_requested.connect(_start_custom_map)
	replay = RideReplay.new()
	replay.bike = bike
	replay.terrain = terrain
	replay.audio = ride_audio
	replay.map_name = map_name
	community = Community.new()
	community.terrain = terrain
	add_child(community)
	community.map_loading.connect(func() -> void:
		get_tree().paused = false
		get_tree().reload_current_scene())
	community.closed.connect(func() -> void:
		if race:
			race.refresh()      # a share or download can change which leaderboard this map has
		if net:
			net.refresh_map()   # sharing it makes it joinable by its id
		hud.show()
		hud.refresh_profile()
		hud.refocus.call_deferred()
		touch.visible = _touch_was_visible)
	hud.community_requested.connect(func(section: String) -> void:
		if build.active or community.visible:
			return
		_touch_was_visible = touch.visible
		touch.hide()
		hud.hide()
		if net:
			community.current_map_key = str(net.map.get("key", ""))
			community.current_map_name = str(net.map.get("name", ""))
			community.ride_map_key = str(Race.map_identity(terrain).get("key", ""))
			community.net = net
		community.open(section))
	add_child(replay)
	_mark("replay")
	replay.closed.connect(_return_from_replay)
	rewind = Rewind.new()
	rewind.main = self
	rewind.bike = bike
	rewind.cam = cam
	rewind.replay = replay
	rewind.audio = ride_audio
	rewind.on = not _auto
	add_child(rewind)
	rewind.began.connect(_rewind_began)
	rewind.rode.connect(_rewound)
	rewind.gave_up.connect(_rewind_gave_up)
	replay.edit_requested.connect(_edit_replay_location)
	touch = TouchControls.new()
	add_child(touch)
	build = BuildMode.new()
	build.terrain = terrain
	build.features = features
	add_child(build)
	_mark("build")
	race = Race.new()
	add_child(race)
	race.setup(terrain, bike, hud)
	_mark("race")
	hud.leaderboard_requested.connect(race.open_leaderboard)
	hud.trail_map_requested.connect(open_trail_map)
	hud.race_requested.connect(_set_race_mode)
	await _load_step("Connecting", 0.95)
	net = Net.new()
	replay.net = net
	net.bike = bike
	net.terrain = terrain
	net.ruts = ruts
	add_child(net)
	# controller layer (on-screen keyboard, pointer, scroll follow, PlayStation names)
	var pad := Pad.ensure(get_tree())
	if not pad.device_changed.is_connected(_on_pad_changed):
		pad.device_changed.connect(_on_pad_changed)
	net.changed.connect(func() -> void:
		if hud and hud.pad_active and hud._controls:
			hud._build_hints())
	net_hud = NetHud.new()
	net_hud.net = net
	net_hud.hud = hud
	add_child(net_hud)
	train = TrainRun.new()
	train.main = self
	add_child(train)
	net_hud.train = train
	train_menu = TrainMenu.new()
	train_menu.train = train
	train_menu.net = net
	add_child(train_menu)
	train_menu.closed.connect(hud.refocus_train)
	hud.train_menu_requested.connect(train_menu.open)
	if not _auto and Account.signed_in():
		# riders joining online share one merged bike and body meshes per outfit shape: build them
		# now, on the loading screen, so the first rider to join doesn't stall the ride (~1 s)
		var warm := RemoteRider.new()
		add_child(warm)
		warm.build(bike, {}, "")
		warm.queue_free()
	_mark("net")
	hud.look_changed.connect(net.look_changed)
	hud.bike_swapped.connect(func() -> void:
		if in_house():                       # (where it stands: at that bike's height)
			bike.global_transform = house.repark(bike)
			bike.reset_physics_interpolation()
			house.yard._write_boards())
	community.join_requested.connect(func(rider: String) -> void:
		if rider != "":
			net.join(rider)
		if hud.is_main_menu_open() or at_home():
			hud.leave_main_menu()
			_start_ride(false))
	build.exited.connect(_on_build_exited)
	if render_job == "" and not StoreBuild.steam():        # (Steam updates the game itself)
		add_child(Updater.new())              # desktop auto-update (Settings > Auto-update)
		if not _auto:
			add_child(RemoteNotice.new())
	var co := CoEdit.ensure(get_tree())       # Workshop co-editing (lives across scene reloads)
	co.attach(terrain, build)
	build.test_requested.connect(_start_editor_test)
	# riding in a build session: one shared room for the session (Race.map_identity)
	var co_was := [co.ride_key()]
	co.changed.connect(func() -> void:
		if co.ride_key() != co_was[0]:
			co_was[0] = co.ride_key()
			net.refresh_map())
	if (not _auto and render_job == "") or args.has("--house"):
		await _load_step("Opening up the house", 0.965)
		house = House.new()                   # where the game starts (house.gd)
		add_child(house)
		house.build()
		house.net = net
		house.used.connect(_use_in_house)
		house.yard.off_to_trails.connect(_use_in_house.bind("ride"))
		hud.house_requested.connect(_enter_house)
		hud.has_house()
		community.house_requested.connect(func(rider: String) -> void:
			if rider != "":
				net.join(rider)
			if hud.is_main_menu_open():
				hud.leave_main_menu()
			_enter_house())
		_mark("house")
	start_wheel = StartWheel.new()
	hud.add_child(start_wheel)
	start_wheel.picked.connect(_on_start_picked)
	build.start_wheel_requested.connect(func() -> void: _open_start_wheel(false))
	_mark("start wheel")
	if _auto and not args.has("--terrain"):
		_make_test_pad()
	hud.settings_changed.connect(_apply_settings)
	# -- --weather <preset name, e.g. storm> --time <hour>: for screenshots / quick checks
	var wa := args.find("--weather")
	if wa >= 0 and args.size() > wa + 1:
		var names := Weather.PRESETS.map(func(n: String) -> String: return n.to_lower().replace(" ", "_"))
		var wi: int = names.find(args[wa + 1].to_lower())
		if wi >= 0:
			Weather.use_preset(hud.settings, wi)
	var ca := args.find("--cam")
	if ca >= 0 and args.size() > ca + 1:
		hud.settings["cam_mode"] = int(args[ca + 1])
	var hl := args.find("--head")         # helmet cam head movement 0-2 (comparisons)
	if hl >= 0 and args.size() > hl + 1:
		hud.settings["head_look"] = int(args[hl + 1])
	var pa := args.find("--preset")       # graphics quality preset 0-3 (benchmarks)
	if pa >= 0 and args.size() > pa + 1:
		Graphics.use_preset(hud.settings, int(args[pa + 1]))
	var sa := args.find("--style")        # 0 Classic, 1 Realistic (screenshots / comparisons)
	if sa >= 0 and args.size() > sa + 1:
		hud.settings["gfx_style"] = int(args[sa + 1])
	var ta := args.find("--time")
	if ta >= 0 and args.size() > ta + 1:
		hud.settings["w_time"] = float(args[ta + 1])
	if args.has("--tutorial-check"):
		# TutorialBot: the first launch's riding preset for its device (the rest as a new player has it),
		# straight into the tutorial on the course
		var bot := TutorialBot.new()
		bot.main = self
		add_child(bot)
		var pick: String = Hud.FIRST_PICKS[1 if bot.pad else 0][1]
		hud._apply_tweaks(Hud.TWEAKS.map(func(t: Dictionary) -> String: return t["name"]).find(pick))
		Pad.using_pad = bot.pad
		Tutorial.pending = true
		if args.has("--fast"):
			# the same physics (each tick 1/120 s), simulated 4x faster
			Engine.physics_ticks_per_second = 480
			Engine.time_scale = 4.0
			Engine.max_physics_steps_per_frame = 64
	if _web:
		get_viewport().size_changed.connect(_apply_web_resolution)
	await _load_step("Applying settings", 0.98)
	Keybinds.capture_defaults()     # every action exists now (the Workshop's and the HUD's too)
	_apply_settings()
	hud._build_hints()              # (built earlier, before some keys existed: those read "unbound")
	reset_bike()
	_mark("settings+reset")
	if _loader:
		get_tree().paused = _was_paused
		_set_main_processing(true)
		_loader.finish()
		_loader = null
	if _web:
		bike.warmup_dust()
		build.warmup_cursor(bike.global_position + Vector3.UP * 0.4)
	if args.has("--rider-shots"):
		_rider_shots()
	if render_job != "":
		_render_replay(render_job)
	elif CoEdit.instance.resume and not _auto:
		# back from loading a co-editing session's map: straight into the Workshop
		CoEdit.instance.resume = false
		_start_ride(false)
		_enter_build_at(CoEdit.instance.resume_at, CoEdit.instance.resume_dir)
	elif joining and not _auto:
		_start_ride(false)
	elif _tutorial_after_load and not _auto:
		tutorial.open("")
	elif Tutorial.pending and not _auto:
		# the tutorial's course just loaded for it: straight onto the bike and into it
		Tutorial.pending = false
		if not terrain.is_tutorial() and not Tutorial.reopened:
			Tutorial.reopened = true             # (not on the course, e.g. TutorialBot on another map: once more)
			tutorial.open.call_deferred(Tutorial.pending_from)
		else:
			_start_ride(false)
			if terrain.is_tutorial():
				tutorial.start(Tutorial.step_index(Tutorial.pending_from) if Tutorial.pending_from != "" else -1)
	elif Career.ENABLED and (args.has("--pit") or Career.asked()) and not _auto:
		_start_ride(false)
		if Career.asked():    # career mode's story on the Pit (career.gd)
			Career.attach(self)
		career_world.begin()
		if args.has("--pit-check"):
			var pit_bot := CareerPitBot.new()
			pit_bot.main = self
			add_child(pit_bot)
	elif not _auto:
		if bool(hud.settings.get("start_house", true)):
			_touch_was_visible = touch.visible
			var left := Career.to_menu()        # (you've just left the story)
			_enter_house()
			if left:
				for i in 4:                     # (the menu stops everything: the camera's in the house first)
					await get_tree().process_frame
				_show_main_menu()
		else:
			Career.to_menu()
			_show_main_menu()


var _mark_ms := 0


## Test tool: --rider-shots [--kit N] [--garage-shot]: close-up stills of the rider (model work).
func _rider_shots() -> void:
	for i in 90:
		await get_tree().process_frame
	var ka := OS.get_cmdline_user_args().find("--kit")
	if ka >= 0:
		var look := GarageLook.get_look()
		GarageLook.use_kit(look, int(OS.get_cmdline_user_args()[ka + 1]))
		var ha := OS.get_cmdline_user_args().find("--hair")
		if ha >= 0:
			look["hair_style"] = int(OS.get_cmdline_user_args()[ha + 1])
		GarageLook.apply_rider(look)
		for i in 5:
			await get_tree().process_frame
	if OS.get_cmdline_user_args().has("--pause-shot"):   # the pause menu player: list, then Now playing
		hud.set_replay_available(true)
		hud.toggle_menu()
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("pause_open.png"))
		hud.settings["pocket_pause"] = true      # then the pocket player (Settings > Misc)
		hud.call("_apply_pause_style")
		hud.call("_wheel_scroll", 1)
		hud.call("_wheel_scroll", 1)
		for i in 6:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("pause.png"))
		hud.call("_show_now", true)
		hud.call("_wheel_scroll", -1)
		for i in 10:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("pause_now.png"))
		hud.settings["pocket_pause"] = false
		hud.call("_apply_pause_style")
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--urban-shot"):   # the urban spot: riding, then its editor
		await preload("res://scripts/urban_shots.gd").run(self, _auto_dir)
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--menu-shot"):   # the main menu as you start the game
		hud.call("show_main_menu")
		for i in 20:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("menu.png"))
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--settings-shot"):   # the Settings page as opened from the main menu
		hud.call("show_main_menu")
		for i in 10:
			await get_tree().process_frame
		(hud.get("_main") as Node).emit_signal("settings_pressed")
		for i in 20:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("settings.png"))
		var cats: Array = hud.get("_cat_rows")
		var groups: Array = hud.get("_groups")
		var shot := 0
		for ci in cats.size():      # every group and each of its tabs, the second row selected
			(cats[ci] as Control).grab_focus()
			await get_tree().process_frame
			for t in (groups[ci]["pages"] as Array).size():
				hud.call("_pick_tab", t)
				await get_tree().process_frame
				var page: Control = (groups[ci]["pages"] as Array)[t]
				var rows := page.get_children()
				if rows.size() > 1:
					(rows[1] as Control).emit_signal("mouse_entered")
				for i in 6:
					await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("settings_%d.png" % shot))
				shot += 1
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--trick-shots"):   # every button trick at 8 moments, from the side and the front
		await _trick_shots()
		get_tree().quit()
		return
	if OS.get_cmdline_user_args().has("--garage-shot"):
		hud.call("_open_garage")
		for i in 30:
			await get_tree().process_frame
		var g: Node = hud.get("_garage")
		if g and g.has_method("_show_tab"):
			g.set("_folds_open", {"TROUSERS": true, "PROTECTION": true, "HELMET & GOGGLES": true, "BRAKES": true})
			var ga := OS.get_cmdline_user_args()
			if ga.has("--fold"):
				(g.get("_folds_open") as Dictionary)[ga[ga.find("--fold") + 1]] = true
			g.call("_show_tab", int(ga[ga.find("--tab") + 1]) if ga.has("--tab") else g.get("_tab"))
		for i in (70 if OS.get_cmdline_user_args().has("--tab") else 10):
			await get_tree().process_frame
		if OS.get_cmdline_user_args().has("--fold"):
			for n in get_tree().root.find_children("*", "ScrollContainer", true, false):
				if n.is_visible_in_tree():
					(n as ScrollContainer).scroll_vertical = 99999
			for i in 5:
				await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("garage.png"))
		get_tree().quit()
		return
	bike.freeze = true
	hud.hide()
	var c := Camera3D.new()
	c.fov = 40.0
	add_child(c)
	c.make_current()
	var xf := bike.global_transform
	var focus := xf.origin + Vector3.UP * 1.0
	var views := {"front": Vector3(0, 0.25, -1), "side": Vector3(1, 0.15, 0), "back34": Vector3(-0.7, 0.3, 0.7),
		"front34": Vector3(0.75, 0.2, -0.65), "face": Vector3(0.25, 0.35, -1),
		"head_f": Vector3(0.35, 0.15, -1), "head_b": Vector3(-0.6, 0.25, 0.8), "head_s": Vector3(1, 0.1, 0.05)}
	var head := focus + Vector3.UP * 0.45
	var gog := get_tree().root.find_child("Goggles", true, false) as Node3D
	if gog:
		head = gog.global_transform * (RiderSkin.rest_poses()[RiderSkin.B.HEAD].affine_inverse() * Vector3(0, RiderSkin.NECK_Y + 0.17, 0))
	for n: String in views:
		var d: Vector3 = xf.basis * (views[n] as Vector3).normalized()
		var dist := 1.4 if n == "face" else (0.75 if n.begins_with("head") else 3.4)
		var f := head if n == "face" or n.begins_with("head") else focus
		c.look_at_from_position(f + d * dist, f, Vector3.UP)
		for k in 4:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(_auto_dir.path_join("rider_%s.png" % n))
	get_tree().quit()


func _trick_shots() -> void:
	hud.hide()
	set_physics_process(false)
	if "--dj" in OS.get_cmdline_user_args():
		bike.set_model(1)
	bike.preview_pose("air", Transform3D(Basis(), bike.global_position + Vector3.UP * 40.0))
	bike.set_process(false)
	var c := Camera3D.new()
	c.fov = 42.0
	add_child(c)
	c.make_current()
	var cell := Vector2i(400, 400)
	for i in range(1, Tricks.LIST.size()):
		if Tricks.removed(i):
			continue
		var sheet := Image.create(cell.x * 4, cell.y * 4, false, Image.FORMAT_RGB8)
		var hold: bool = int(Tricks.info(i)["kind"]) == Tricks.HOLD
		bike.preview_trick(i)
		for k in 8:
			var f := (k + 0.5) / 8.0
			bike._show_t = 0.4 + float(Tricks.info(i)["time"]) * (f if not hold else f * 1.25)
			bike._tick_preview_trick(0.0)
			bike._update_preview()
			for v in 2:
				var at := bike.global_position + Vector3(0, 0.45, 0.3)
				var d: Vector3 = [Vector3(1, 0.12, 0), (Vector3(-0.2, -0.12, -1.0) if "--front" in OS.get_cmdline_user_args() else Vector3(-0.75, 0.35, -0.8)).normalized()][v]
				c.look_at_from_position(at + d * 3.6, at, Vector3.UP)
				for n in 3:
					await get_tree().process_frame
				var img := get_viewport().get_texture().get_image()
				img.convert(Image.FORMAT_RGB8)
				var h := img.get_height()
				var crop := img.get_region(Rect2i((img.get_width() - h) / 2, 0, h, h))
				crop.resize(cell.x, cell.y)
				sheet.blit_rect(crop, Rect2i(Vector2i.ZERO, cell), Vector2i((k % 4) * cell.x, (k / 4) * 2 * cell.y + v * cell.y))
		sheet.save_png(_auto_dir.path_join("trick_%s.png" % Tricks.info(i)["id"]))


var _loader: LoadingScreen
var _was_paused := false


## Loading screen: shows the next step and lets a frame draw before it runs.
func _load_step(text: String, done: float) -> void:
	if _loader == null:
		return
	_loader.step(text, done)
	await get_tree().process_frame


func _set_main_processing(on: bool) -> void:
	set_process(on)
	set_physics_process(on)
	set_process_input(on)
	set_process_unhandled_input(on)
	set_process_unhandled_key_input(on)


## Startup timing (--bench only): prints the ms spent since the previous mark.
func _mark(label: String) -> void:
	if not OS.get_cmdline_user_args().has("--bench"):
		return
	var now := Time.get_ticks_msec()
	print("  [startup] %-20s %5d ms" % [label, now - _mark_ms])
	_mark_ms = now


func _arg_after(flag: String) -> String:
	var args := OS.get_cmdline_user_args()
	var i := args.find(flag)
	return args[i + 1] if i >= 0 and args.size() > i + 1 else ""


## This copy of the game was started by the replay's "Save video" (Movie Maker mode) to render
## a clip: no menus or updates, Ultra graphics if asked (not saved to your settings), then the
## replay records the job and quits.
func _render_replay(job: String) -> void:
	hud.hide()
	touch.hide()
	var cfg := ConfigFile.new()
	cfg.load(job.get_basename() + ".cfg")
	var s: Dictionary = hud.settings.duplicate()
	var ultra := bool(cfg.get_value("render", "ultra", true))
	if ultra:
		Graphics.use_preset(s, 3)  # Ultra
	s["gfx_vsync"] = false
	s["gfx_fps"] = 0
	s["gfx_dynres"] = false         # a video renders offline: always the full picture
	var cull: Array[Node] = [features]
	Graphics.apply(self, s, cam, terrain, cull, false)
	weather.apply(hud.settings)
	bike.set_contact_shadow(not Graphics.shadows_on(s))
	if ultra:
		RenderingServer.directional_shadow_atlas_set_size(8192, true)   # crisper sun shadows at 4K
	get_tree().paused = true                   # like watching a replay from the pause menu
	replay.render_job(job)
	# nothing but the replay's own picture overlay belongs in the video: the music card, trick
	# card, race timer, chat... are hidden every frame (some show themselves later)
	get_tree().process_frame.connect(_hide_render_ui)
	_hide_render_ui()


func _hide_render_ui() -> void:
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n == replay:
			continue
		if n is CanvasLayer and (n as CanvasLayer).visible:
			(n as CanvasLayer).hide()
		elif n is Control and n.get_parent() is Window and (n as Control).visible:
			(n as Control).hide()               # a Control straight on the root
		stack.append_array(n.get_children())


func _setup_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var psm := ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.30, 0.48, 0.76)
	psm.sky_horizon_color = Color(0.86, 0.98, 0.99)
	psm.sky_curve = 0.06
	psm.ground_horizon_color = Color(0.47, 0.44, 0.43)
	psm.ground_bottom_color = Color(0.44, 0.41, 0.40)
	psm.ground_curve = 0.015
	psm.sun_angle_max = 20.0
	sky.sky_material = psm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = 0.85
	sun.shadow_enabled = false   # set by Graphics.apply from the Shadows setting
	sun.directional_shadow_max_distance = 70.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)
	weather = Weather.new()
	add_child(weather)
	ambience = Ambience.new()
	ambience.weather = weather
	add_child(ambience)
	if not _auto:
		music = AudioStreamPlayer.new()
		music.name = "Music"
		music.finished.connect(change_track.bind(1))
		music.process_mode = Node.PROCESS_MODE_ALWAYS     # keeps playing in paused menus
		music.volume_db = _music_db(0.0)
		add_child(music)
		change_track(0)
	progress = Progress.new()
	progress.name = "Progress"
	progress.main = self
	add_child(progress)
	combo = ComboScore.new()
	combo.name = "ComboScore"
	combo.main = self
	# (combo.enabled comes from the settings, in _apply_settings)
	add_child(combo)
	progress.trick_landed.connect(combo.on_trick)
	tutorial = Tutorial.new()
	tutorial.main = self
	add_child(tutorial)
	progress.trick_landed.connect(tutorial.on_trick)
	if hud:
		hud.tutorial = tutorial
	if not _auto and _arg_after("--render-replay") == "":
		var sync := AccountSync.new()       # Garage look, level and XP on your account
		sync.name = "AccountSync"
		sync.main = self
		add_child(sync)
	var stats := PlayStats.new()            # Settings > Online > Share anonymous stats
	stats.name = "PlayStats"
	stats.main = self
	add_child(stats)
	media = MediaControl.new()
	media.name = "MediaControl"
	media.process_mode = Node.PROCESS_MODE_ALWAYS    # the pause menu's player works it while paused
	add_child(media)
	weather.setup(env, sun)
	if canopy:
		canopy.weather = weather


# ------------------------------------------------------------------ input

func _add_action(action: String, events: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.15)
	for e: InputEvent in events:
		InputMap.action_add_event(action, e)


## Settings > Riding > Lean on left stick: forward / back lean moves from the right stick's
## up / down to the left stick's (the left stick then steers and leans, the right one only
## whips). Either way the lean follows how far the stick is pushed.
func _lean_stick(left: bool) -> void:
	var axis := JOY_AXIS_LEFT_Y if left else JOY_AXIS_RIGHT_Y
	for pair: Array in [["lean_forward", -1.0], ["lean_back", 1.0]]:
		if Keybinds.is_custom(pair[0], true):
			continue                # set by hand in Settings > Controls: that wins
		for e: InputEvent in InputMap.action_get_events(pair[0]):
			if e is InputEventJoypadMotion:
				InputMap.action_erase_event(pair[0], e)
		InputMap.action_add_event(pair[0], _joy_axis(axis, pair[1]))


## Turning on the ground with a stick (user: harder than with keys). A key is always full steer, a
## stick hardly ever is: full steer comes at ~68 % of the push (was ~77 %; user 2026-12-20: more
## aggressive angle in turns), half a push leans 62 % (was 56 %), and with Lean with the left stick a
## push that's mostly sideways doesn't also lean, which lifted the front wheel mid-turn. Keys come out
## as they went in. Returns (steer, lean).
const STICK_STEER_BOOST := 1.0
static func ground_stick(steer: float, lean: float, one_stick: bool) -> Vector2:
	var s := clampf(steer + STICK_STEER_BOOST * steer * steer * steer, -1.0, 1.0)
	if one_stick and absf(steer) > 0.05:
		lean *= smoothstep(0.4, 0.9, absf(lean) / absf(steer))
	return Vector2(s, lean)


func _key(k: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = k
	return e


func _joy_axis(axis: JoyAxis, v: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = v
	return e


func _joy_btn(b: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = b
	return e


## Controller vibration (Settings > Controller vibration): every connected pad.
func _rumble(weak: float, strong: float, duration: float) -> void:
	if not bool(hud.settings.get("vibration", true)) or _auto:
		return
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), duration)


var _slide_rumble_t := 0.0


## Skids and shlarps rumble while they last (light: the weak motor, the strong one only in a
## full slide).
func _rumble_ride(delta: float) -> void:
	_slide_rumble_t -= delta
	if _slide_rumble_t > 0.0 or bike.is_crashed or hud.is_menu_open() or build.active:
		return
	var skid := maxf(bike.contact_skid[0], bike.contact_skid[1]) * smoothstep(2.0, 8.0, bike.speed)
	var k := maxf(bike.slide, skid * 0.6)
	if k > 0.08:
		_rumble(0.15 + 0.35 * k, 0.4 * bike.slide, 0.12)
		_slide_rumble_t = 0.1


## Settings > Air > Flick to hop: on the ground, the stick that isn't leaning (left, or right with
## Lean on left stick) pulled back holds the pop (the rider crouches and loads it); flicked forward
## lets it go, which pops. Back to the middle for a moment cancels without a pop. Returns "pop held".
var _flick_state := 0          # 0 idle, 1 held back
var _flick_mid := 0.0          # s the stick has been in the middle while held
func _flick_hop(delta: float) -> bool:
	var left := not bool(hud.settings.get("left_stick_lean", false))
	return _flick_step(delta, Input.get_joy_axis(0, JOY_AXIS_LEFT_Y if left else JOY_AXIS_RIGHT_Y), left)


## (y: + = pulled back; the autotests feed it directly)
func _flick_step(delta: float, y: float, left: bool) -> bool:
	if _flick_state == 0:
		if y > 0.6 and bike.since_ground < 0.1 and not bike.is_crashed:
			_flick_state = 1
			_flick_mid = 0.0
		else:
			return false
	if left:
		bike.in_weight = 0.0          # (Weight shift on the same stick: the flick isn't a weight move)
	if y < -0.45:
		_flick_state = 0              # flicked forward: released, the pop fires
		return false
	_flick_mid = _flick_mid + delta if y < 0.3 else 0.0
	if _flick_mid > 0.12 or bike.since_ground > 0.3 or bike.is_crashed:
		_flick_state = 0              # let go to the middle (or left the ground): no pop
		bike.cancel_pop()
		return false
	return true


func _read_pitch(split: bool, left_setting: bool, touching: bool, inv: float) -> void:
	var using_left := left_setting
	bike.split_pitch = split
	if split:
		var left_y := Input.get_axis("body_up", "body_down") * inv
		var right_y := Input.get_axis("flip_up", "flip_down") * inv
		# Balance with either stick on dirt. Only filter steering on left-stick lean.
		if bike.since_ground <= 0.08 and absf(left_y if left_setting else right_y) < 0.1:
			using_left = not left_setting
		bike.in_pitch = left_y if using_left else right_y
		bike.in_flip = right_y if left_setting else left_y
	else:
		bike.in_pitch = Input.get_axis("lean_forward", "lean_back") * inv
		bike.in_flip = 0.0
	bike.hard_turndowns = Pad.using_pad and not touching
	bike.td_stick = maxf(0.0, Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)) if bike.hard_turndowns and not split else 0.0
	if bike.since_ground < 0.1 and not touching and not bike.body_throw:
		var ride := ground_stick(bike.in_steer, bike.in_pitch, using_left)
		bike.in_steer = ride.x
		bike.in_pitch = ride.y
	# (with Lean on left stick the left stick's up / down already leans: no separate weight)
	bike.in_weight = 0.0 if split or left_setting \
		else Input.get_axis("weight_back", "weight_forward") * inv

func _setup_input() -> void:
	# Separate actions keep the two physical axes independent of Left-stick lean.
	_add_action("body_up", [_joy_axis(JOY_AXIS_LEFT_Y, -1.0)])
	_add_action("body_down", [_joy_axis(JOY_AXIS_LEFT_Y, 1.0)])
	_add_action("flip_up", [_joy_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	_add_action("flip_down", [_joy_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_add_action("throttle", [_key(KEY_W), _joy_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)])
	_add_action("brake", [_key(KEY_S), _joy_axis(JOY_AXIS_TRIGGER_LEFT, 1.0)])
	_add_action("brake_front", [_key(KEY_C), _joy_btn(JOY_BUTTON_X)])      # tweak menu > Ride > Brakes: Separate
	_add_action("steer_left", [_key(KEY_A), _joy_axis(JOY_AXIS_LEFT_X, -1.0)])
	_add_action("steer_right", [_key(KEY_D), _joy_axis(JOY_AXIS_LEFT_X, 1.0)])
	_add_action("lean_back", [_key(KEY_DOWN), _joy_axis(JOY_AXIS_RIGHT_Y, 1.0)])
	_add_action("lean_forward", [_key(KEY_UP), _joy_axis(JOY_AXIS_RIGHT_Y, -1.0)])
	# Settings > Riding > Weight shift: body weight fore / aft on the ground (the lean keys do it too)
	_add_action("weight_forward", [_joy_axis(JOY_AXIS_LEFT_Y, -1.0)])
	_add_action("weight_back", [_joy_axis(JOY_AXIS_LEFT_Y, 1.0)])
	for wa: String in ["weight_forward", "weight_back"]:
		InputMap.action_set_deadzone(wa, 0.3)     # steering diagonally shouldn't shift the weight
	_add_action("whip_left", [_key(KEY_LEFT)])
	_add_action("whip_right", [_key(KEY_RIGHT)])
	# controller: Whip left / right are on the bumpers, the Q / E whips on the right stick
	# (swapped 2026-12-13, user's pick). The stick stays analog through whip_q / whip_e.
	_add_action("whip_stick_left", [_joy_btn(JOY_BUTTON_LEFT_SHOULDER)])
	_add_action("whip_stick_right", [_joy_btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add_action("whip_q", [_key(KEY_Q), _joy_axis(JOY_AXIS_RIGHT_X, -1.0)])
	_add_action("whip_e", [_key(KEY_E), _joy_axis(JOY_AXIS_RIGHT_X, 1.0)])
	_add_action("menu_back", [_joy_btn(JOY_BUTTON_B)])      # B: back out of menus (Esc does it on keys)
	# the built-in UI actions have no pad buttons in this project: A presses the focused button,
	# B cancels (D-pad / left stick already move the focus)
	_add_action("ui_accept", [_joy_btn(JOY_BUTTON_A)])
	_add_action("ui_cancel", [_joy_btn(JOY_BUTTON_B)])
	_add_action("pop", [_key(KEY_SPACE), _joy_btn(JOY_BUTTON_A)])
	_add_action("tuck", [_key(KEY_SHIFT), _joy_btn(JOY_BUTTON_RIGHT_STICK)])   # crouch / tuck, never pops
	# button tricks (Tricks, Garage > Moves): LB / RB are free unless Button whips are on
	_add_action("trick_1", [_key(KEY_1), _joy_btn(JOY_BUTTON_LEFT_SHOULDER)])
	_add_action("trick_2", [_key(KEY_2), _joy_btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add_action("trick_3", [_key(KEY_3), _joy_btn(JOY_BUTTON_B)])
	_add_action("trick_4", [_key(KEY_4), _joy_btn(JOY_BUTTON_X)])
	# motorbikes: RB sits you down on the ground (in the air it's still Trick 2). Gears by hand: they go
	# in on the press, so on those bikes the D-pad's up and down are only theirs; the camera is a tap of
	# the rewind button and the start flags are Reset held down (on every bike)
	_add_action("sit", [_key(KEY_C), _joy_btn(JOY_BUTTON_RIGHT_SHOULDER)])
	_add_action("clutch", [_key(KEY_F), _joy_btn(JOY_BUTTON_DPAD_RIGHT)])
	_add_action("gear_up", [_key(KEY_X), _joy_btn(JOY_BUTTON_DPAD_UP)])
	_add_action("gear_down", [_key(KEY_Z), _joy_btn(JOY_BUTTON_DPAD_DOWN)])
	_add_action("rewind", [_key(KEY_BACKSPACE), _joy_btn(JOY_BUTTON_DPAD_LEFT)])
	_add_action("reset", [_key(KEY_R), _joy_btn(JOY_BUTTON_Y)])
	_add_action("camera_cycle", [_key(KEY_V), _joy_btn(JOY_BUTTON_DPAD_UP)])
	_add_action("start_wheel", [_key(KEY_G), _joy_btn(JOY_BUTTON_DPAD_DOWN)])   # hold: start-flag wheel
	_add_action("keep_line", [_key(KEY_K), _joy_btn(JOY_BUTTON_DPAD_LEFT)])     # traced test ride: keep this line
	_add_action("menu", [_key(KEY_ESCAPE), _joy_btn(JOY_BUTTON_START)])
	_add_action("flashlight", [_key(KEY_L), _joy_btn(JOY_BUTTON_LEFT_STICK)])   # Weather: off / low / high
	# your music app (Settings > Sound > Use my music app); on a controller the pause menu's
	# player does it (every pad button is taken while riding)
	_add_action("music_prev", [_key(KEY_F7)])
	_add_action("music_play_pause", [_key(KEY_F8)])
	_add_action("music_next", [_key(KEY_F9)])


# ------------------------------------------------------------------ keyboard hold-to-build whips

## Settings > Controls > Options > Hold-to-build whips: on a keyboard a whip key builds up the
## longer it's held (a tap is a small flick, about WHIP_BUILD s is all the way over) and eases
## back when let go, so keys get the in-between whips a stick has. Only for whips coming from the
## keyboard: a controller's stick and bumpers stay as they are.
const WHIP_BUILD := 0.3           # s from nothing to a full whip while held
const WHIP_EASE := 0.12           # s back to nothing after letting go (or on the way to the other side)
## How the right stick's side-to-side push becomes the whip: strength ^ this (half way = a third; 2.0 was
## a quarter, a bit too soft: user 2026-12-20).
const WHIP_STICK_CURVE := 1.6
const WHIP_ACTIONS := ["whip_q", "whip_e", "whip_left", "whip_right", "whip_stick_left", "whip_stick_right"]
var _kb_whip := false             # the last whip input came from the keyboard
var _intent := StickIntent.new()  # Settings: Consistent tricks (controller)
var _analog_whips_set := false    # Settings: Analog whips
var _built_qe := 0.0
var _built_side := 0.0


## Notes which device the whips come from (never takes the event).
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion):
		return
	if event is InputEventJoypadMotion and absf(event.axis_value) < 0.3:
		return
	for a: String in WHIP_ACTIONS:
		if event.is_action(a):
			_kb_whip = event is InputEventKey
			return


static func _build_whip(cur: float, target: float, delta: float) -> float:
	if target == 0.0 or (cur != 0.0 and signf(target) != signf(cur)):
		return move_toward(cur, 0.0, delta / WHIP_EASE)
	return move_toward(cur, target, delta / WHIP_BUILD)


func _unhandled_input(event: InputEvent) -> void:
	if _auto:
		return
	if community.visible:
		return
	if not build.active and (music or (media and media.live())):
		var hit := true
		if event.is_action_pressed("music_play_pause"):
			hud._music_play_pause()
		elif event.is_action_pressed("music_next") or event.is_action_pressed("music_prev"):
			hud._music_skip(1 if event.is_action_pressed("music_next") else -1)
		else:
			hit = false
		if hit:
			get_viewport().set_input_as_handled()
			return
	if hud.is_main_menu_open():
		if event.is_action_pressed("menu") or event.is_action_pressed("menu_back"):
			hud.main_menu_back()
		return
	if event.is_action_pressed("menu_back") and hud.is_menu_open() and not build.active:
		hud.menu_back()
		get_viewport().set_input_as_handled()
		return
	if replay.active:
		if event.is_action_pressed("menu"):
			replay.close()
		get_viewport().set_input_as_handled()
		return
	if at_home() and house.riding and not hud.is_menu_open() and house.wants_off(event):
		_get_off_home()
		get_viewport().set_input_as_handled()
		return
	if in_house():                     # on foot: none of the riding keys
		if event.is_action_pressed("menu"):
			_show_main_menu()
			get_viewport().set_input_as_handled()
		elif house.walker.control and house.handle(event):
			get_viewport().set_input_as_handled()
		return
	if career_world and not hud.is_menu_open() and not build.active:
		if career_world.foot.handle(event):
			get_viewport().set_input_as_handled()
			return
		if (career_world.foot.active or career_world.busy()) and not event.is_action_pressed("menu"):
			return                         # on foot: none of the riding keys
		if Pad.using_pad and career_world.panel_open() and event is InputEventJoypadButton and not event.is_action_pressed("menu"):
			return                         # the phone / a choice is up: the pad's buttons are for it
	if not build.active and not hud.is_menu_open() and _ride_keys(event):
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("camera_cycle") and not build.active and not hud.is_menu_open():
		_next_camera()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_toggle") and not hud.is_menu_open():
		if urban != null and urban.rider_here() and not build.active:
			urban.editor.open()        # the urban spot has its own editor (no dirt to move)
		elif build.active:
			build.exit()
		else:
			_enter_build()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("menu") and not build.active:
		_sync_race_menu()
		hud.set_replay_available(replay.has_clip() and not build.active)
		hud.set_train_available(net.state == Net.State.ONLINE and not build.active)
		hud.set_roller_route(terrain.has_roller_line and not build.active, _use_rollers)
		hud.toggle_menu()
	elif build.active:
		return
	elif event.is_action_pressed("keep_line") and _tracing() and not hud.is_menu_open():
		_keep_trace()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("start_wheel") and not hud.is_menu_open() and not race.active:
		_open_start_wheel(true)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("reset") and not hud.is_menu_open():
		if at_home():
			_ride_home(house.restart_xf())
		elif not (train and train.handle_reset()):
			reset_bike()
			if not race.active and not tutorial.active():
				_reset_held = 0.0


func _next_camera() -> void:
	var next := (cam.mode + 1) % ChaseCam.Mode.size()
	hud.settings["cam_mode"] = next
	cam.set_mode(next)
	cam.show_mode_name()
	hud.sync_camera_view()


# ------------------------------------------------------------------ gears, rewind (rewind.gd)

const HOLD := 0.2                 # s: the rewind button on a controller, a tap below this
const RESET_HOLD := 0.45          # s: Reset kept down brings up the start flags
var rewind: Rewind
var _rewind_held := -1.0          # s it's been down, -1: not
var _reset_held := -1.0
var _crash_why := ""


## Changing gear yourself: on a bike that has them.
func by_hand() -> bool:
	return bike.engine != null and bike.manual_gears


func can_rewind() -> bool:
	return rewind != null and rewind.ready_to() and not (get_tree().paused or _auto or build.active or at_home() or replay.active
		or hud.is_menu_open() or tutorial.active() or career_world != null or (train != null and train.in_run()))


func _ride_keys(event: InputEvent) -> bool:
	if by_hand():
		for g: Array in [["gear_up", 1], ["gear_down", -1]]:
			if event.is_action_pressed(g[0]):
				if not bike.is_crashed:
					bike.engine.change(g[1])
				return true
	if event.is_action_pressed("rewind"):
		if event is InputEventJoypadButton:
			_rewind_held = 0.0            # (a tap or a hold: _hold_buttons)
		elif can_rewind():
			rewind.open(ragdoll)
		return true
	return false


## Buttons that do one thing tapped and another held down.
func _hold_buttons(delta: float) -> void:
	if _rewind_held >= 0.0:
		_rewind_held += delta
		if get_tree().paused:
			_rewind_held = -1.0
		elif not Input.is_action_pressed("rewind"):
			_rewind_held = -1.0
			if _tracing() and Keybinds.one_input("rewind", "keep_line", true):
				_keep_trace()
			else:
				_next_camera()
		elif _rewind_held > HOLD and can_rewind():
			_rewind_held = -1.0
			rewind.open(ragdoll)
	if _reset_held >= 0.0:
		_reset_held += delta
		if get_tree().paused or not Input.is_action_pressed("reset"):
			_reset_held = -1.0
		elif _reset_held > RESET_HOLD:
			_reset_held = -1.0
			_open_start_wheel(true, "reset")


func _rewind_began() -> void:
	_touch_was_visible = touch.visible
	touch.hide()
	hud.show_crash("")
	hud.tape = rewind


## Riding again (rewind.gd puts the bike and the camera there right after this).
func _rewound(_there: Rewind.Mark) -> void:
	touch.visible = _touch_was_visible
	hud.tape = null
	if ragdoll:
		ragdoll.queue_free()
		ragdoll = null
	cam.crash_focus = null
	race.on_rewind()
	if combo:
		combo.on_rewind()
	if _tracing():
		build.tracer.begin_attempt()
	ride_audio.reset()
	replay.clear()                       # (the clip so far is kept: this is a new one)


func _rewind_gave_up() -> void:
	touch.visible = _touch_was_visible
	hud.tape = null
	hud.show_crash(_crash_why, not (train and train.in_run()))


# ------------------------------------------------------------------ start flags

## Every start on the map for the start wheel: the map's own start, the roller line, and the
## start flags placed in the Workshop (shared with a build session).
func _start_entries() -> Array:
	var cam3d := get_viewport().get_camera_3d()
	var here := cam3d.global_position if cam3d else bike.global_position
	var dist := func(p: Vector3) -> String:
		var d := Vector2(p.x - here.x, p.z - here.z).length()
		return "%d m away" % roundi(d) if d >= 1000.0 or d < 10.0 else "%d m" % roundi(d)
	var out := []
	var xf := terrain.spawn_transform()
	out.append({"name": "Trail start", "xf": xf, "speed": 0.0, "kind": "trail", "note": dist.call(xf.origin)})
	if terrain.has_roller_line:
		var rx := terrain.roller_spawn_transform()
		out.append({"name": "Roller line", "xf": rx, "speed": 0.0, "kind": "rollers", "note": dist.call(rx.origin)})
	var spawns: Array = terrain.editor_data.get("spawns", [])
	for i in spawns.size():
		var s: Dictionary = spawns[i]
		var sx := BuildMode.start_xf(terrain, s)
		var kmh := float(s.get("speed", 0.0))
		out.append({"name": BuildMode.start_name(spawns, i), "xf": sx, "speed": kmh / 3.6, "kind": "flag",
			"start": s, "note": ("%.0f km/h · " % kmh if kmh > 0.5 else "") + str(dist.call(sx.origin))})
	return out


func _open_start_wheel(hold: bool, action := "start_wheel") -> void:
	if start_wheel.is_open():
		return
	start_wheel.open(_start_entries(), hold, action)


func _on_start_picked(e: Dictionary) -> void:
	var kind := str(e.get("kind", ""))
	if build.active:
		if kind == "flag":
			build.ride_from(e["start"])          # leaves the Workshop and rides from the flag
		else:
			build.exit()
			_ride_route(kind == "rollers")
		return
	if train and train.in_run():
		train.handle_reset()                    # mid-run: says who's still riding
		return
	if kind == "flag":
		race.leave()
		_use_rollers = false
		_use_pad = false
		var sx: Transform3D = e["xf"]
		_editor_start = {"spawn": sx, "velocity": -sx.basis.z * float(e.get("speed", 0.0)), "name": str(e["name"])}
		if train and train.is_leader():
			train.start()                       # the whole train goes from this flag
		else:
			reset_bike()                        # R keeps restarting from this flag
	else:
		_ride_route(kind == "rollers")
		if train and train.is_leader():
			train.start()


func _ride_route(rollers: bool) -> void:
	race.leave()
	_use_pad = false
	_use_rollers = rollers and terrain.has_roller_line
	_editor_start.clear()
	reset_bike()


## Also called on natural completion. Skip missing tracks in partial builds.
func change_track(step: int) -> void:
	if not music:
		return
	var index := posmod(music_index + step, MUSIC_TRACKS.size())
	for i in MUSIC_TRACKS.size():
		var path: String = MUSIC_TRACKS[index].path
		if ResourceLoader.exists(path):
			var stream := load(path) as AudioStreamMP3
			if stream:
				stream.loop = false
				music_index = index
				music.stream = stream
				music.volume_db = _music_db(_music_volume * _music_fade) + MUSIC_TRACKS[index].gain
				music.play()
				music.stream_paused = music_hold or _music_fade <= 0.0
				return
		index = posmod(index + (-1 if step < 0 else 1), MUSIC_TRACKS.size())


## Pause after fading so the next menu resumes at the same position.
func _update_music(delta: float) -> void:
	if not music:
		return
	var in_menu := hud.is_menu_open() or community.visible or (in_house() and house.radio)     # (the computer's music)
	# your own music app instead: the game's music stays quiet
	var own_app := media != null and media.live()
	var riding := _music_riding and not in_house() and not build.active
	var target := 1.0 if (in_menu or riding) and _music_volume > 0.0 and not music_hold and not own_app else 0.0
	var fade_time := MUSIC_FADE_IN if target > _music_fade else MUSIC_FADE_OUT
	_music_fade = move_toward(_music_fade, target, delta / fade_time)
	music.stream_paused = _music_fade <= 0.0
	music.volume_db = _music_db(_music_volume * _music_fade) + MUSIC_TRACKS[music_index].gain


## Music slider 0..1 -> dB, a little under the ride sounds at the default 0.5.
static func _music_db(v: float) -> float:
	return linear_to_db(maxf(v, 0.0001) * 0.7)


func _apply_settings() -> void:
	var s := hud.settings
	if canopy:
		canopy.air.configure(s)
	if _web:
		_apply_web_resolution()
	cam.distance = s["cam_distance"]
	cam.height = s["cam_height"]
	cam.base_fov = s["fov"]
	cam.ride_motion = s["ride_motion"]
	cam.trail_look = clampf(float(s.get("trail_look", 0.0)), 0.0, 1.0)
	cam.accel_motion = clampf(float(s.get("accel_motion", 0.0)), 0.0, 1.0)
	cam.speed_fov = clampf(float(s.get("speed_fov", 0.0)), 0.0, 1.0)
	cam.helmet_stability = clampf(float(s.get("helmet_stability", 0.0)), 0.0, 1.0)
	bike.head_stability = clampf(float(s.get("head_stability", 0.0)), 0.0, 1.0)
	bike.whip_animation = bool(s.get("whip_animation", false))
	bike.mtb_motion = clampf(float(s.get("mtb_motion", 1.0)), 0.0, 1.0)
	bike.mx_motion = clampf(float(s.get("mx_motion", 1.0)), 0.0, 1.0)
	bike.limb_soak = clampf(float(s.get("limb_soak", 0.0)), 0.0, 1.0)
	bike.brake_shift = clampf(float(s.get("brake_shift", 0.0)), 0.0, 1.0)
	bike.trick_physics = bool(s.get("trick_physics", true))
	bike.trick_ease = clampf(float(s.get("trick_ease", 0.0)), 0.0, 1.0)
	ruts.trail_wear = clampf(float(s.get("trail_wear", 1.0)), 0.0, 2.0)
	ruts.loose_soil = clampf(float(s.get("loose_soil", 1.0)), 0.0, 2.0)
	ruts.berm_build = clampf(float(s.get("berm_build", 0.0)), 0.0, 1.0)
	ruts.brake_bumps = clampf(float(s.get("brake_bumps", 0.0)), 0.0, 1.0)
	ruts.drive_bumps = clampf(float(s.get("drive_bumps", 0.0)), 0.0, 1.0)
	HeadCam.fisheye = float(s.get("fisheye", HeadCam.FISHEYE))
	HeadCam.gopro_up = float(s.get("gopro_angle", HeadCam.GOPRO_UP))
	HeadCam.look_mode = int(s.get("head_look", 1))
	var bunny := bool(s.get("bunny", false)) and bool(s.get("bunny_found", false))      # (career_shrine.gd)
	if bool(s.get("test_dummy", false)) != RiderSkin.dummy or bunny != RiderSkin.bunny:
		RiderSkin.dummy = bool(s.get("test_dummy", false))
		RiderSkin.bunny = bunny
		RiderSkin.rebuild_all()           # (rebuilds your rider; others keep their own look)
	RiderSkin.cloth_lab = bool(s.get("cloth_lab", false))
	Bike.TireDust.enabled = bool(s.get("dust", true))
	Bike.TireDust.roost_enabled = bool(s.get("dust_roost", true))
	Bike.TireDust.intensity = clampf(float(s.get("dust_amount", 1.0)), 0.1, 2.0)
	if int(s.get("cam_mode", 0)) != cam.mode:
		cam.set_mode(int(s.get("cam_mode", 0)))
	ride_audio.volume = s["ride_volume"]
	RemoteRider.ride_volume = s["ride_volume"]      # (their motors)
	if ambience:
		ambience.volume = float(s.get("amb_volume", 0.7))
	if house:
		house.volume = float(s["ride_volume"])
		house.walker.base_fov = float(s["fov"])
		house.walker.bob = float(s["ride_motion"])
		house.walker.mouse_speed = 0.0022 * float(s.get("walk_look", 1.0))
		house.walker.invert_y = bool(s.get("walk_invert", false))
	if music:
		_music_riding = bool(s.get("music_riding", false))
		_music_volume = float(s.get("music_volume", 0.5))   # _update_music applies it
	Bike.real_fall = bool(s.get("gravity_real", false)) and not _auto
	Bike.gravity = 1.0 if _auto or Bike.real_fall else snappedf(clampf(float(s.get("gravity", 1.0)), 0.1, 3.0), 0.01)
	bike.steer_sensitivity = s["steer_sens"]
	bike.whip_strength = s["whip_strength"]
	bike.whip_past = 0.0 if _auto else float(s.get("mx_whip_past", 0.0))
	bike.pop_strength = s["pop_strength"]
	# front / rear air controls: out of beta, on by default (new key, so old "off" saves switch on too)
	bike.beta_whip = bool(s.get("air_controls", true)) and not _auto
	bike.air_lean = bool(s.get("low_air_spin_control", true))
	bike.legacy_turning = bool(s.get("legacy_turning", false)) and not _auto
	_analog_whips_set = bool(s.get("analog_whips", false)) and not _auto
	bike.analog_whips = _analog_whips_set
	bike.steer_turndowns = bool(s.get("steer_turndowns", false)) and not _auto
	bike.preload_tricks = bool(s.get("preload_tricks", false)) and not _auto
	bike.classic_air = bool(s.get("classic_air", false)) and not _auto
	bike.real_spins = bool(s.get("real_spins", true)) and not _auto
	bike.lean_pump = bool(s.get("lean_pump", false)) and not _auto
	bike.offaxis_rotations = bool(s.get("offaxis_rotations", false)) and not _auto
	bike.body_throw = bool(s.get("body_throw", false)) and not _auto and not bike.classic_air
	bike.air_assist = 1.0 if _auto else float(s.get("air_assist", 1.0))
	bike.landing_assist = 1.0 if _auto else float(s.get("landing_assist", 1.0))
	bike.weight_shift = bool(s.get("weight_shift", false)) and not _auto
	bike.side_weight = bool(s.get("side_weight", false)) and not _auto
	bike.grip_assist = bool(s.get("grip_assist", true)) and not _auto
	if combo:
		combo.enabled = bool(s.get("combo_scoring", false)) and not _auto
	if media:
		media.set_enabled(bool(s.get("music_app", false)) and not _auto)
	if not _auto:
		Keybinds.apply()            # Settings > Controls
		_trick_split = bike.brake_split
		Keybinds.yield_tricks(hud.button_whips_on(), bike.brake_split)
		for i in Tricks.BUTTONS:
			bike.trick_slots[i] = int(s.get("trick_%d" % (i + 1), Tricks.DEFAULT_BUTTONS[i]))
		_sit_button = 0
		for i in Tricks.BUTTONS:
			if Keybinds.one_input("sit", "trick_%d" % (i + 1), true):
				_sit_button = i + 1
	_lean_stick(bool(s.get("left_stick_lean", false)) and not _auto)
	bike.set_suspension_preset(Bike.SUSP_DEFAULT if _auto else int(s.get("susp_preset", Bike.SUSP_DEFAULT)))
	if net:
		net.enabled = bool(s.get("online", true))
		net.show_riders = bool(s.get("show_riders", true))
	build.apply_camera_settings(s)
	_apply_graphics()


func _apply_graphics() -> void:
	var cull: Array[Node] = [features]
	Graphics.apply(self, hud.settings, cam, terrain, cull, _web)
	weather.apply(hud.settings)
	if at_home():
		# a roof needs shadows, whatever the setting: without them the sun shines on the floor. (The
		# map isn't drawn from here, so there's room for it)
		Graphics._apply_shadows(weather.sun, maxi(int(hud.settings["gfx_shadows"]), 1), _web)
	# the cheap contact-shadow quad only stands in when real sun shadows are off
	bike.set_contact_shadow(not Graphics.shadows_on(hud.settings))


func _apply_web_resolution() -> void:
	var viewport := get_viewport()
	var quality := clampi(int(hud.settings["web_quality"]), 0, 2)
	var scale: float = [0.68, 0.84, 1.0][quality]
	if quality < 2:
		# A high-DPI or fullscreen canvas should not silently increase the 3D pixel budget.
		var budget := Vector2(960, 540) if quality == 0 else Vector2(1280, 720)
		var canvas := viewport.get_visible_rect().size
		scale = minf(scale, minf(budget.x / maxf(canvas.x, 1.0), budget.y / maxf(canvas.y, 1.0)))
	if not is_equal_approx(viewport.scaling_3d_scale, scale):
		viewport.scaling_3d_scale = scale


var _sit_button := 0              # the trick button that's also Sit, on a controller (0: none)
var _trick_split := false         # brakes were separate when the trick buttons were set up
var _trick_held := 0

## The trick button held (1-4; the newest when several are), 0 = none.
func _trick_button() -> int:
	for i in range(1, Tricks.BUTTONS + 1):
		if Input.is_action_just_pressed("trick_%d" % i):
			_trick_held = i
	if _trick_held != 0 and not Input.is_action_pressed("trick_%d" % _trick_held):
		_trick_held = 0
	return _trick_held


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if (build.active or in_house()) and not _auto:
		return
	if _auto:
		_auto_drive(delta)
	else:
		hud.update_run(delta)
		replay.record(delta, ragdoll)
		rewind.on = not at_home()
		rewind.record()
		var tracing := _tracing()
		if tracing:
			build.tracer.record(bike, delta)
		if tracing != hud.tracing:
			hud.tracing = tracing
			hud._build_hints()
		race.show_ghost = bool(hud.settings.get("ghost", true))
		race.tick(delta)
		var inv := -1.0 if hud.settings["invert_lean"] else 1.0
		bike.in_throttle = Input.get_action_strength("throttle")
		bike.in_brake = Input.get_action_strength("brake")
		bike.in_brake_front = Input.get_action_strength("brake_front") if bike.brake_split else 0.0
		if bike.brake_split and touch.visible:
			bike.in_brake_front = maxf(bike.in_brake_front, bike.in_brake)     # (touch has one brake)
		bike.in_steer = Input.get_axis("steer_left", "steer_right")
		var split := Pad.using_pad and not touch.visible
		var lean_left := bool(hud.settings.get("left_stick_lean", false))
		_read_pitch(split, lean_left, touch.visible, inv)
		var stick_whip := Input.get_axis("whip_stick_left", "whip_stick_right")
		if bike.beta_whip and bool(hud.settings.get("invert_rear_stick", true)):
			stick_whip = -stick_whip     # the rear whip swings the tail: LB turns the bike left like the stick
		var key_side := Input.get_axis("whip_left", "whip_right")
		var qe := Input.get_axis("whip_q", "whip_e") if hud.settings["qe_whips"] or bike.steer_spins else 0.0
		if not _kb_whip:
			# the right stick side to side: gentle at first, all the way still a full whip (user
			# 2026-12-20: it went from nothing to everything in a few millimetres)
			qe = signf(qe) * pow(absf(qe), WHIP_STICK_CURVE)
		var building := _kb_whip and bool(hud.settings.get("build_whips", false))
		if building:
			_built_side = _build_whip(_built_side, key_side, delta)
			_built_qe = _build_whip(_built_qe, qe, delta)
			key_side = _built_side
			qe = _built_qe
		else:
			_built_side = key_side
			_built_qe = qe
		bike.analog_whips = _analog_whips_set or building    # how far it's built is how far it lays over
		bike.whip_speed = 1.0 if _kb_whip or touch.visible or bike.classic_air else float(hud.settings.get("whip_speed", 0.5))
		var side_whip := clampf(key_side + stick_whip, -1.0, 1.0)
		bike.in_rear_whip = side_whip if bike.beta_whip else 0.0
		var standard_whip := 0.0 if bike.beta_whip else side_whip
		var extra_whip := qe
		bike.in_whip = clampf(standard_whip + extra_whip, -1.0, 1.0)
		if bike.td_stick > 0.0 and not bool(hud.settings.get("left_stick_lean", false)) and bike._turndown_ask() > 0.0:
			bike.in_pitch = 0.0      # (lean on the right stick: rolling the whip down there is the turndown, not a lean back)
		if bike.brake_split != _trick_split:
			_apply_settings()        # the Garage gave the front brake its own button (or took it back)
		# a controller without button whips has no rear whip: the 360 is steering alone
		bike.steer_spins = Pad.using_pad and not hud.button_whips_on()
		var steady: bool = Pad.using_pad and not touch.visible and bool(hud.settings.get("steady_tricks", true))
		bike.even_pops = steady and not bike.classic_air
		if steady and not bike.combined_input():
			if split:
				# Filter the flip axis without rewriting body lean.
				var body_pitch := bike.in_pitch
				bike.in_pitch = bike.in_flip
				_intent.step(bike, delta, not lean_left)
				bike.in_flip = bike.in_pitch
				bike.in_pitch = body_pitch
			else:
				_intent.step(bike, delta, bool(hud.settings.get("left_stick_lean", false)))
		else:
			_intent.clear()
			bike.stick_spin = 0
		bike.in_trick = _trick_button()
		bike.manual_gears = bool(hud.settings.get("manual_gears", true)) and not touch.visible
		bike.manual_clutch = bool(hud.settings.get("manual_clutch",false)) and not touch.visible and bike.engine != null
		bike.mx_air_control = bool(hud.settings.get("mx_air_control",false))
		bike.in_clutch = bike.manual_clutch and Input.is_action_pressed("clutch")
		bike.in_sit = Input.is_action_pressed("sit")
		bike.sit_button = _sit_button if Pad.using_pad and not bike.moto.is_empty() else 0
		var flick := _flick_hop(delta) if split and bool(hud.settings.get("flick_hop", false)) else false
		bike.in_pop = Input.is_action_pressed("pop") or flick
		bike.in_tuck = Input.is_action_pressed("tuck")
		_rumble_ride(delta)
		if net_hud.typing or (career_world != null and (career_world.busy() or CareerWorld.typing() \
				or (Pad.using_pad and career_world.panel_open()))):     # (the stick and A are the phone's then)
			bike.in_throttle = 0.0      # typing a chat message: the keys are for the text box
			bike.in_brake = 0.0
			bike.in_brake_front = 0.0
			bike.in_steer = 0.0
			bike.in_pitch = 0.0
			bike.in_flip = 0.0
			bike.in_weight = 0.0
			bike.in_rear_whip = 0.0
			bike.in_whip = 0.0
			bike.in_pop = false
			bike.in_tuck = false
			bike.in_sit = false
			bike.in_clutch = bike.manual_clutch
			bike.in_trick = 0
	if bike.global_position.y < (-460.0 if _use_pad else (House.ORIGIN.y - 8.0 if at_home() else -120.0)):
		if at_home():
			_ride_home(house.restart_xf())
		else:
			reset_bike()


func _on_pad_changed() -> void:
	if hud and hud._controls:
		hud._build_hints()
	if build and build._ui:
		build._ui._prompt_sig = ""


## Multiplayer is on while you're out riding or building: not on the main menu (or the Garage
## behind it) or watching a replay. The pause menu and Community keep you connected.
var _dyn_ok := -1            # dynamic resolution: not in tests or a replay video render (decided once)


func _process(delta: float) -> void:
	_update_music(delta)
	if rewind:
		_hold_buttons(delta)
	if _dyn_ok < 0:
		_dyn_ok = 1 if not _web and not _auto and _arg_after("--render-replay") == "" else 0
	if _dyn_ok == 1:
		Graphics.dyn_tick(get_viewport(), delta)
	if at_home():
		_house_frame()
	if _auto and _bench_on:
		_bench_frame()
	if net:
		# online in the Workshop too (user: see the people riding while you build); the hidden,
		# frozen bike isn't sent, so others just don't see you until you ride again
		var riding := (not hud.is_main_menu_open() or at_home()) and not replay.active
		net.want = riding and (not _auto or OS.get_cmdline_user_args().has("--online"))


# ------------------------------------------------------------------ crash / reset

func _on_crash(reason: String) -> void:
	_crash_why = reason
	hud.show_crash(reason, not (train and train.in_run()))
	ragdoll = Ragdoll.new()
	ragdoll.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(ragdoll)
	ragdoll.build(bike.rider, bike.linear_velocity, bike.angular_velocity, bike.global_transform * bike.h_rider_com)
	for b: RigidBody3D in ragdoll.bodies.values():
		b.gravity_scale = Bike.gravity
	cam.crash_focus = ragdoll.bodies.get("torso")      # the camera follows the rider, not the bike
	ride_audio.crash_audio(ragdoll)                    # the body thudding / sliding, the bike clattering
	if _auto:
		_st["crash_t"] = _auto_t


func reset_bike() -> void:
	if tutorial and tutorial.handles_reset():
		return                             # (its own start for the step, with a count)
	var spec := train_start_spec()
	if not _use_pad and not (race != null and race.active) and not _editor_start.is_empty() and build.trace_on:
		build.tracer.begin_attempt()          # each restart is a new traced attempt
	_place_bike(spec[0], spec[1])
	if train:
		train.on_free_reset()


var trail_map: TrailMap


## Pause menu > Trail map, the house computer's Trail Map app.
func open_trail_map() -> void:
	if trail_map == null:
		trail_map = TrailMap.new()
		trail_map.terrain = terrain
		trail_map.race = race
		trail_map.bike = bike
		add_child(trail_map)
		trail_map.ride_to.connect(func(xf: Transform3D) -> void:
			if hud.is_menu_open():
				hud.toggle_menu()
			race.leave()
			_editor_start.clear()
			_use_pad = false
			_leave_house()
			_place_bike(xf, Vector3.ZERO))
		trail_map.race_trail.connect(func(id: String) -> void:
			if hud.is_menu_open():
				hud.toggle_menu()
			race.choose(id)
			_set_race_mode(true))
		trail_map.board_trail.connect(func(id: String) -> void:
			race.choose(id)
			_sync_race_menu()
			race.open_leaderboard())
	trail_map.open()


## Where R puts you: [spawn Transform3D, starting velocity]. A train's leader sends this.
func train_start_spec() -> Array:
	if _use_pad:
		return [_test_pad, Vector3.ZERO]
	if race != null and race.active and not race.auto:
		return [race.spawn(), Vector3.ZERO]
	if not _editor_start.is_empty():
		return [_editor_start.spawn, _editor_start.velocity]
	return [terrain.roller_spawn_transform() if _use_rollers else terrain.spawn_transform(), Vector3.ZERO]


## What the start train_start_spec picks is called (the panel in the HUD's corner).
func start_label() -> String:
	if _use_pad:
		return "Test pad"
	if race != null and race.active and not race.auto:
		return "Start gate"
	if not _editor_start.is_empty():
		return str(_editor_start.get("name", "Start flag"))
	return "Roller line" if _use_rollers else "Trail start"


## A train run puts you at its start: `hold` waits there (frozen) until your turn.
func train_place(xf: Transform3D, velocity: Vector3, hold: bool) -> void:
	bike.freeze = false
	_place_bike(xf, velocity)
	bike.freeze = hold


func _place_bike(xf: Transform3D, velocity: Vector3) -> void:
	_leave_house()                     # (every way of starting a ride comes through here)
	if career_world:
		career_world.foot.stop()
	if ragdoll:
		ragdoll.queue_free()
		ragdoll = null
	cam.crash_focus = null
	bike.reset_to(xf, velocity)
	if race:
		race.on_reset()
	ride_audio.reset()
	replay.clear()
	if rewind:
		rewind.clear()
	hud.start_name = start_label()
	hud.reset_run()
	hud.show_crash("")
	cam.snap()


# ------------------------------------------------------------------ the house

var house: House               # null in tests and replay renders
var map_picker: HouseMapPicker  # the house's map board (made the first time it's used)
var desktop: HouseDesktop      # the bedroom computer (likewise)


## Home, on foot (none of the riding keys, no ride HUD).
func in_house() -> bool:
	return house != null and house.active and not house.riding


## Home at all: on foot, or riding round the yard (home_yard.gd).
func at_home() -> bool:
	return house != null and house.active


## Walk around the house (house.gd): you start in the workshop, the bike beside you, frozen until you ride.
func _enter_house() -> void:
	if house == null or build.active or replay.active:
		return
	if Career.running():               # (the house isn't in the story's world)
		Career.finish(self)
		return
	touch.visible = _touch_was_visible
	if in_house():
		return                         # (the menu closed over it)
	if tutorial.active():
		tutorial.stop()
	race.leave()
	_sync_race_menu()
	_editor_start.clear()
	var spot := House.home_spot()
	_place_bike(house.global_transform * spot, Vector3.ZERO)           # (out of the yard too, if you were riding in it)
	bike.freeze = true
	bike.global_transform = house.park(bike, spot)
	bike.reset_physics_interpolation()
	house.map_name = map_name
	house.yard.set_map(map_name)
	House.been_here = true
	hud.on_foot = true
	hud._set_ride_hud(false)
	house.walker.touch = touch.visible
	house.tv.refresh(map_name)          # your saved clips on this map, on the TV
	house.enter()
	net.place = {"key": House.KEY, "name": "The house", "id": 0}
	net.walker = house.walker
	net.refresh_map()
	weather.afoot = true
	weather.house_sky = House.sky()          # the Alps over the house
	_apply_graphics()


## On the bike and round the yard: from where it stands, or from `at` (R, over there).
func _ride_home(at := Transform3D()) -> void:
	if not at_home():
		return
	var from := get_viewport().get_camera_3d()
	var eye := from.global_position if from and not house.riding else Vector3.INF
	var xf := at if at != Transform3D() else house.mount_xf()
	race.leave()
	house.get_on()
	_use_pad = false
	_editor_start = {"spawn": xf, "velocity": Vector3.ZERO, "name": "Home"}
	_staying_home = true
	hud.home_ride = true
	_place_bike(xf, Vector3.ZERO)
	_staying_home = false
	bike.freeze = false
	bike.rider.visible = true
	hud.on_foot = false
	hud._set_ride_hud(true)
	cam.walls = true
	cam.make_current()
	if eye != Vector3.INF:                 # (the picture glides from your eyes to the riding camera)
		cam.global_position = eye
		cam.reset_physics_interpolation()
	net.walker = null
	weather.afoot = false


var _staying_home := false


## Off the bike again, wherever in the yard it stands.
func _get_off_home() -> void:
	bike.linear_velocity = Vector3.ZERO
	bike.angular_velocity = Vector3.ZERO
	bike.freeze = true
	bike.global_transform = house.get_off()
	bike.reset_physics_interpolation()
	ride_audio.reset()
	hud.on_foot = true
	hud.home_ride = false
	hud._set_ride_hud(false)
	net.walker = house.walker
	weather.afoot = true


func _leave_house() -> void:
	if not at_home() or _staying_home:
		return
	house.leave()
	if str(_editor_start.get("name", "")) == "Home":
		_editor_start.clear()              # (R out there isn't back here)
	hud.home_ride = false
	cam.walls = false
	bike.freeze = false
	bike.rider.visible = true
	hud.on_foot = false
	hud._set_ride_hud(true)
	cam.make_current()
	net.place = {}
	net.walker = null
	net.refresh_map()
	weather.afoot = false
	weather.house_sky = {}
	weather.covered = false
	ambience.indoors = 0.0
	_apply_graphics()


func _house_frame() -> void:
	if not house.riding:
		bike.rider.visible = bike.is_previewing()        # (the Garage shows the rider; your parked bike doesn't)
	var eye := get_viewport().get_camera_3d()
	var inside := eye != null and house.roofed(eye.global_position)
	weather.covered = inside
	ambience.indoors = move_toward(ambience.indoors, 1.0 if inside else 0.0, get_process_delta_time() * 2.0)
	if _auto:
		return
	house.walker.touch = touch.visible
	if house.riding:
		house.ride_ui(hud.visible and not hud.is_menu_open() and not community.visible and not get_tree().paused)
		return
	var on := hud.visible and not hud.is_menu_open() and not community.visible and not train_menu.visible \
		and not (map_picker != null and map_picker.visible) and not (desktop != null and desktop.visible) \
		and not net_hud.typing and not get_tree().paused
	if house.set_control(on):
		_show_main_menu()              # Esc in a browser: it lets go of the mouse and keeps the key


func _use_in_house(what: String) -> void:
	if what.begins_with("bike:"):          # one out of the rack: onto it, and off
		GarageLook.swap_bike(bike, int(what.trim_prefix("bike:")))
		house.sort_rack(bike.model)
		hud.look_changed.emit()
		hud.bike_swapped.emit()
		hud._build_hints()
		AccountSync.poke()
		_ride_home(house.rack_start())
		return
	match what:
		"yard_pump", "yard_loop":
			var start := house.yard.track_xf("pump", 0.0) if what == "yard_pump" else house.yard.track_xf("loop", 11.6)
			_ride_home(house.global_transform * start)
		"home":
			_ride_home()
		"off":
			_get_off_home()
		"ride":
			WeatherFx.wash()
			_start_ride(false)
		"maps":
			if map_picker == null:
				map_picker = HouseMapPicker.new()
				add_child(map_picker)
				map_picker.ride_here.connect(_use_in_house.bind("ride"))
				map_picker.more_maps.connect(func() -> void:
					_show_main_menu()
					hud.show_maps())
				map_picker.built_in_map.connect(func(folder: String) -> void:
					_show_main_menu()
					hud._main.custom_map_pressed.emit(folder))
			map_picker.open()
		"garage", "closet":
			_touch_was_visible = touch.visible
			touch.hide()
			hud.open_garage_from_house("shop" if what == "garage" else "closet", house)
		"community":
			hud.community_requested.emit("maps")
		"computer":
			if desktop == null:
				desktop = HouseDesktop.new()
				add_child(desktop)
				desktop.app.connect(_desktop_app)
			desktop.open()


## The computer's apps: each opens the game's own screen for it.
func _desktop_app(what: String) -> void:
	if what.begins_with("clip:"):
		_touch_was_visible = touch.visible
		touch.hide()
		hud.hide()
		replay.open_saved(what.substr(5), ragdoll)
		return
	match what:
		"builder":
			_enter_build()
		"community", "multiplayer", "profile":
			hud.community_requested.emit("maps" if what == "community" else what)
		"outfits":
			house.place_walker(house.mirror.get("stand", Vector3.ZERO))    # (to the mirror: the closet frames you there)
			_use_in_house("closet")
			if hud._garage:
				hud._garage._show_tab(Garage.OUTFITS)
		"tweaks":
			hud.open_tweaks()
		"garage":
			house.place_walker(House.BIKE_AT + Vector3(-1.3, 0, 0))
			_use_in_house("garage")
		"maps":
			_use_in_house("maps")
		"trails":
			open_trail_map()
		"radio":
			house.toggle_radio()


# ------------------------------------------------------------------ main menu

func _show_main_menu() -> void:
	_touch_was_visible = touch.visible
	touch.hide()
	race.leave()
	_sync_race_menu()
	hud.show_main_menu(terrain.has_roller_line)


## Race mode (RACE on the main menu, Race mode in the pause menu): spawn behind the start gate
## with the clock and ghost; off again is plain free riding.
func _set_race_mode(on: bool) -> void:
	touch.visible = _touch_was_visible
	if on and race.has_track():
		_use_rollers = false
		_use_pad = false
		_editor_start.clear()
		race.enter()
	else:
		race.leave()
	_sync_race_menu()
	reset_bike()


func _sync_race_menu() -> void:
	hud.set_race(race.has_track(), race.active, bool(race.track.get("ranked", false)))


## Main menu > Ride / Roller line: fresh run on the chosen route.
func _start_ride(rollers: bool) -> void:
	race.leave()
	touch.visible = _touch_was_visible
	_use_rollers = rollers and terrain.has_roller_line
	_editor_start.clear()
	reset_bike()


func _switch_route() -> void:
	if build.active or not terrain.has_roller_line or not hud.is_menu_open():
		return
	_use_rollers = not _use_rollers
	_editor_start.clear()
	hud.toggle_menu()
	reset_bike()


func _watch_replay() -> void:
	if not hud.is_menu_open() or build.active or not replay.has_clip():
		return
	_touch_was_visible = touch.visible
	touch.hide()
	hud.hide()
	replay.open(ragdoll)


func _return_from_replay() -> void:
	if in_house():
		house.walker.cam.make_current()      # (a clip opened from the computer: back at the desk)
	else:
		cam.make_current()
	hud.show()
	touch.visible = _touch_was_visible
	hud.focus_replay()


# ------------------------------------------------------------------ trail builder

var _pre_build := Transform3D()


func _enter_build() -> void:
	if Terrain.career_map != "":
		return                             # (not a map to edit: it isn't saved)
	var f := -bike.global_transform.basis.z
	_enter_build_at(bike.global_position, Vector3(f.x, 0, f.z).normalized() if Vector2(f.x, f.z).length() > 0.1 else Vector3.FORWARD)


func _open_editor_from_pause() -> void:
	if hud.is_menu_open() and not build.active:
		hud.toggle_menu()
		_enter_build()


func _edit_replay_location(point: Vector3, heading: Vector3, guide: PackedVector3Array) -> void:
	if hud.is_menu_open():
		hud.toggle_menu()
	_enter_build_at(point, heading, guide)


func _enter_build_at(point: Vector3, heading: Vector3, guide := PackedVector3Array()) -> void:
	_leave_house()
	_pre_build = bike.global_transform
	_editor_start.clear()
	bike.freeze = true
	bike.hide()
	if is_instance_valid(ragdoll):
		ragdoll.hide()
	ride_audio.reset()
	replay.clear()
	_editor_touch_visible = touch.visible
	touch.hide()
	hud.hide()
	build.enter(point, heading, guide)


func _leave_editor() -> void:
	bike.freeze = false
	bike.show()
	touch.visible = _editor_touch_visible
	hud.show()
	cam.make_current()


func _start_editor_test(spawn: Transform3D, speed: float) -> void:
	race.leave()
	_leave_editor()
	_editor_start = {"spawn": spawn, "velocity": -spawn.basis.z * speed, "name": "Workshop start"}
	build.tracer.show_live(build.trace_on)
	reset_bike()


## Workshop "Trace rides": test rides from an editor start record their line.
func _tracing() -> bool:
	return build.trace_on and not build.active and not _editor_start.is_empty() and not race.active \
		and not (park != null and park._active)


## Keep line: this attempt's line becomes the traced line and you're back in the Workshop
## looking along it from its start.
func _keep_trace() -> void:
	if not build.tracer.keep():
		return
	var pts: PackedVector3Array = build.tracer.kept
	var h := pts[mini(12, pts.size() - 1)] - pts[0]
	h.y = 0.0
	var start: Transform3D = _editor_start.spawn
	_enter_build_at(pts[0], h.normalized() if h.length() > 0.5 else -start.basis.z)
	build._message = "Kept this line: %s · Make Trail turns this ride into editable points." % build.tracer.kept_info


func _on_build_exited() -> void:
	build.tracer.show_live(false)
	_apply_graphics()   # distance-cull anything placed in the workshop
	race.refresh()      # race gates may have moved; edits can make a track practice-only
	net.refresh_map()   # an edited map is a different room
	_leave_editor()
	if bike.is_crashed:
		reset_bike()
	else:
		# put the rider back where they were, on the (possibly reshaped) ground
		var f := -_pre_build.basis.z
		f.y = 0.0
		var p := _pre_build.origin
		p.y = terrain.get_height(p.x, p.z)
		bike.reset_to(Transform3D(Basis.looking_at(f.normalized() if f.length() > 0.1 else Vector3.FORWARD, Vector3.UP), p))
	cam.snap()


## Settings > Physics test park (physics_park.gd, built on first use): ride from a station's
## start; R restarts it (the start rides on _editor_start), Ride on the main menu leaves.
var park: PhysicsPark


func _start_park(station: int) -> void:
	if build.active:
		return
	if park == null:
		park = PhysicsPark.new()
		park.bike = bike
		add_child(park)
		park.build()
		park.station_requested.connect(_start_park)
	var start := park.spawn(station)
	race.leave()
	_editor_start = {"spawn": start["xf"], "velocity": start["vel"], "name": "Physics park"}
	reset_bike()


## Main menu > Urban spot (urban_spot.gd, built on first use): a concrete street spot off the
## map with its own piece editor (B there). R goes back to its start; Ride on the main menu leaves.
var urban: UrbanSpot


func _start_urban(city := "") -> void:
	if build.active:
		return
	if urban != null and urban.city != city:      # another place: build that one instead
		if urban.editor and urban.editor.active:
			return
		urban.free()
		urban = null
	if urban == null:
		urban = UrbanSpot.new()
		urban.city = city
		urban.bike = bike
		add_child(urban)
		urban.build()
		urban.test_requested.connect(_urban_ride)
		urban.editor_toggled.connect(func(on: bool) -> void:
			hud.visible = not on)
	race.leave()
	_urban_ride(urban.start_xf())


## Main menu > CUSTOM MAPS (custom_map.gd): a converted map from user://maps/, built on demand
## (one at a time) far from the trail world. R goes back to its start.
var custom_map: CustomMap


func _start_custom_map(folder: String) -> void:
	if build.active:
		return
	if custom_map != null and custom_map.folder != folder:
		custom_map.free()
		custom_map = null
	if custom_map == null:
		custom_map = CustomMap.new()
		custom_map.bike = bike
		add_child(custom_map)
		if not custom_map.build(folder):
			custom_map.free()
			custom_map = null
			return
	var xf: Transform3D = await custom_map.wait_spawn()    # (maps without a start search for a floor first)
	race.leave()
	_urban_ride(xf)


func _urban_ride(xf: Transform3D) -> void:
	bike.freeze = false
	_editor_start = {"spawn": xf, "velocity": Vector3.ZERO, "name": "Map start"}
	reset_bike()
	cam.snap()


## Physics test geometry far below the world (see test_world.gd).
var test_world: TestWorld


func _make_test_pad() -> void:
	test_world = TestWorld.new()
	add_child(test_world)
	test_world.build()
	_use_pad = true
	_test_pad = test_world.spawns["flat"]


# ------------------------------------------------------------------ autotest
# Each scenario starts from a reset; inputs are a function of time.

var _sc: Array = []
var _sc_i := -1
var _st := {}


func _scenarios() -> Array:
	var pedal := func(t: float, until: float) -> float: return 1.0 if t > 0.2 and t < until else 0.0
	# Freeride 29 over a 10 degree roller. Keep pulling as the rear
	# leaves the crest, then release. A loop can miss the crash check.
	var bumps := []
	for speed in [10.0, 13.0, 16.0, 19.0]:
		for pull in [1.0, 0.65, 0.0]:
			bumps.append({"name": "roller_%d_%d" % [speed, roundi(pull * 100)], "spawn": "rollers",
				"model": BikeCatalog.index_of("fr29"), "speed": speed, "dur": 25.0 / speed + 0.95,
				"crash": false, "flips": 0, "max_pitch": 45.0, "f": func(_t: float) -> Dictionary:
					var z := bike.global_position.z
					var pitch := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
					var lift := 1.0 if z < 129.0 and pitch < 24.0 else 0.0
					if z < 120.5 and z > 111.0:
						lift = pull
					return {"pitch": lift if pull > 0.0 else 0.0}})
	var combined := []
	for side in [-1.0, 1.0]:
		for pull in [-1.0, 1.0]:
			combined.append({"name": "mix_%s_%s" % ["L" if side < 0 else "R", "back" if pull > 0 else "front"],
				"set": {"offaxis_rotations": true, "split_pitch": true, "beta_whip": true},
				"dur": 6.0, "crash": false, "spun": 300, "flips": 1, "combined": Vector2(-side, pull),
				"f": func(t: float) -> Dictionary:
					_throw_up(t, 10.1 if pull > 0 else 9.0)
					var spin_start := 3.12 if side < 0 else 3.23
					var flip_start := 3.23 if side < 0 else 3.12
					# Brief backflip pull, with either spin or pitch starting first.
					var flip_hold := 1.37 if pull < 0 else 0.20
					var spin_hold := 1.33 if side < 0 else 1.24
					return {"throttle": pedal.call(t, 2.9), "steer": side if t > spin_start and t < spin_start + spin_hold else 0.0,
						"flip": pull if t > flip_start and t < flip_start + flip_hold else 0.0}})
	return _bike_tests(pedal) + bumps + combined + [
		{"name": "mix_together", "set": {"offaxis_rotations": true, "split_pitch": true},
			"dur": 6.0, "crash": false, "spun": 300, "flips": 1, "combined": Vector2(-1, 1),
			"f": func(t: float) -> Dictionary:
				_throw_up(t, 10.1)
				var push := 1.0 if t > 3.12 and t < 4.41 else 0.0
				return {"throttle": pedal.call(t, 2.9), "steer": push, "flip": 1.0 if t > 3.12 and t < 5.0 else 0.0}},
		{"name": "standstill", "dur": 5.0, "crash": false, "f": func(_t: float) -> Dictionary: return {}},
		{"name": "cruise", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary: return {"throttle": pedal.call(t, 7.0)}},
		{"name": "carve_brake", "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.0), "brake": 0.3 if t > 3.0 else 0.0, "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "carve", "dur": 10.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 10.0), "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "pop", "dur": 7.0, "crash": false, "shots": [4.3], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0}},
		# Tuck (Shift / R3): the same hold as the pop above, but letting go must not jump (INFO: air ~0)
		{"name": "tuck_no_pop", "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "tuck": t > 3.7 and t < 4.0}},
		{"name": "whip_return", "dur": 7.0, "crash": false, "shots": [4.35, 4.55], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "whip_slow", "set": {"whip_speed": 0.5, "analog_whips": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:     # (the controller default)
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.4 else 0.0}},
		# Consistent tricks (StickIntent): the left stick still over from the lip doesn't turn a whip into a 360 or a flip
		{"name": "flip_right_stick", "flip_axis": true, "lean_left": true, "dur": 6.5, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 8.5)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "lean_left_stick", "trim": -1.0, "lean_left": true, "dur": 6.5, "crash": false, "flips": 0, "set": {"air_assist": 0.5}, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "flip_left_stick", "flip_axis": true, "lean_left": false, "dur": 6.5, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 8.5)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "lean_right_stick", "trim": 1.0, "lean_left": false, "dur": 6.5, "crash": false, "flips": 0, "set": {"air_assist": 0.5}, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "trim_neutral", "dur": 6.5, "crash": false, "flips": 0, "trim": 0.0, "set": {"split_pitch": true, "air_assist": 0.5}, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "trim_back", "dur": 6.5, "crash": false, "flips": 0, "trim": 1.0, "set": {"split_pitch": true, "air_assist": 0.5}, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "trim_forward", "dur": 6.5, "crash": false, "flips": 0, "trim": -1.0, "set": {"split_pitch": true, "air_assist": 0.5}, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9)}},
		{"name": "whip_spin_L", "sticks": false, "set": {"split_pitch": true, "whip_speed": 0.5}, "dur": 6.5, "crash": false, "spun": 220, "flips": 0, "during_whip": true, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9), "steer": -1.0 if t > 3.25 and t < 4.55 else 0.0, "whip": 0.9 if t > 3.12 and t < 3.95 else 0.0}},
		{"name": "whip_spin_R", "sticks": false, "set": {"split_pitch": true, "whip_speed": 0.5}, "dur": 6.5, "crash": false, "spun": 220, "flips": 0, "during_whip": true, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.9), "steer": 1.0 if t > 3.25 and t < 4.55 else 0.0, "whip": 0.9 if t > 3.12 and t < 3.95 else 0.0}},
		{"name": "sticks_whip_steer", "sticks": true, "set": {"whip_speed": 0.5, "analog_whips": true}, "dur": 6.0, "crash": false, "spun": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 6.0)
			return {"throttle": pedal.call(t, 2.9), "steer": -1.0 if t > 2.92 and t < 3.9 else 0.0, "whip": 0.9 if t > 3.12 and t < 3.75 else 0.0}},
		{"name": "sticks_whip_back", "sticks": true, "set": {"whip_speed": 0.5, "analog_whips": true}, "dur": 6.0, "crash": false, "flips": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 6.0)
			return {"throttle": pedal.call(t, 2.9), "pitch": 1.0 if t > 2.92 and t < 3.9 else 0.0, "whip": 0.9 if t > 3.12 and t < 3.75 else 0.0}},
		{"name": "sticks_whip_right", "sticks": false, "set": {"whip_speed": 0.5, "analog_whips": true}, "dur": 6.0, "crash": false, "flips": 0, "f": func(t: float) -> Dictionary:     # (lean on the right stick, pushed diagonally)
			_throw_up(t, 6.0)
			var on := t > 3.12 and t < 3.75
			return {"throttle": pedal.call(t, 2.9), "pitch": 0.6 if on else 0.0, "whip": 0.75 if on else 0.0}},
		{"name": "sticks_360_diag", "sticks": true, "set": {}, "dur": 6.0, "crash": false, "spun": 220, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 2.9), "steer": -0.7 if t > 3.12 else 0.0, "pitch": 0.5 if t > 3.12 else 0.0}},
		{"name": "sticks_360_lip", "sticks": true, "set": {}, "dur": 6.0, "crash": false, "spun": 220, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 2.9), "steer": -1.0 if t > 2.9 else 0.0}},
		{"name": "sticks_flip", "sticks": true, "set": {}, "dur": 6.5, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 8.5)
			return {"throttle": pedal.call(t, 2.9), "pitch": 0.85 if t > 2.95 else 0.0, "steer": 0.4 if t > 2.95 else 0.0}},
		# the tutorial's steps, done the way they say (Tutorial.how_text), and what they're scored as
		{"name": "tutorial_backflip", "set": {}, "dur": 6.5, "crash": false, "trick": "BACKFLIP", "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.6), "pitch": 1.0 if t > 3.0 and bike._flip_turn < 3.5 and t < 4.2 else 0.0}},
		{"name": "tutorial_text", "set": {}, "dur": 1.0, "crash": false, "trick": "SAID", "f": func(_t: float) -> Dictionary:
			if not _st.has("trick"):
				_st["trick"] = _tutorial_texts()
			return {}},
		{"name": "whip_left_return", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": -1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "whip_held_landing", "dur": 7.0, "crash": true, "shots": [5.2], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 else 0.0}},
		{"name": "wheelie", "dur": 6.0, "crash": false, "shots": [3.5], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 6.0), "pitch": 1.0 if t > 2.5 and t < 3.0 else 0.0}},
		# manuals: no angle limit. Feathering at the balance point holds it; holding back loops out.
		{"name": "manual_down_R", "spawn": "descent", "bump": "right", "lean_left": false, "dur": 5.0, "crash": false, "flips": 0, "set": {"offaxis_rotations": true}, "f": func(_t: float) -> Dictionary: return {}},
		{"name": "manual_down_flip", "spawn": "descent", "bump": "right", "lean_left": true, "dur": 5.0, "crash": false, "flips": 0, "set": {"offaxis_rotations": true}, "f": func(_t: float) -> Dictionary: return {}},
		{"name": "manual_right_on", "bump": "right", "lean_left": true, "dur": 6.0, "crash": false, "flips": 0, "set": {"offaxis_rotations": true}, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4)}},
		{"name": "manual_bump_on", "bump": "left", "lean_left": true, "dur": 6.0, "crash": false, "flips": 0, "set": {"offaxis_rotations": true}, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4)}},
		{"name": "manual_bump_left", "bump": "left", "dur": 6.0, "crash": false, "flips": 0, "set": {"offaxis_rotations": true}, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4)}},
		{"name": "manual_bump_right", "bump": "right", "dur": 6.0, "crash": false, "flips": 0, "set": {"offaxis_rotations": true}, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4)}},
		{"name": "manual_hold", "dur": 9.0, "crash": false, "shots": [5.0], "f": func(t: float) -> Dictionary:
			var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
			return {"throttle": pedal.call(t, 2.4), "pitch": (1.0 if pg < 24.0 else 0.0) if t > 2.5 else 0.0}},
		{"name": "loopout", "dur": 8.0, "crash": true, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4), "pitch": 1.0 if t > 2.5 else 0.0}},
		# the same loop-out, saved: the rear brake brings the front down once it's gone too far
		{"name": "wheelie_brake_save", "dur": 8.0, "crash": false, "f": func(t: float) -> Dictionary:
			var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
			return {"throttle": pedal.call(t, 2.4), "pitch": 1.0 if t > 2.5 else 0.0, "brake": 1.0 if pg > 42.0 else 0.0}},
		{"name": "backflip_attempt", "dur": 7.0, "crash": true, "shots": [4.5], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "pitch": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0}},
		# tweak menu > Ride > Brakes: all rear / all front bias, then separate rear, front and both
		{"name": "brake_bias_rear", "set": {"brake_bias": 0.0}, "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake_bias_front", "set": {"brake_bias": 1.0}, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake_sep_rear", "set": {"brake_split": true}, "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake_sep_front", "set": {"brake_split": true}, "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake_front": 1.0 if t > 4.0 else 0.0}},
		{"name": "brake_sep_both", "set": {"brake_split": true}, "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 else 0.0, "brake_front": 1.0 if t > 4.0 else 0.0}},
		# --- downhill / big-air scenarios (Day 3 riding)
		{"name": "descent", "spawn": "descent", "dur": 9.0, "crash": false, "f": func(_t: float) -> Dictionary: return {}},
		{"name": "descent_carve", "spawn": "descent", "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"steer": (0.35 if fmod(t, 2.4) < 1.2 else -0.35) if t > 2.0 else 0.0}},
		{"name": "descent_brake", "spawn": "descent", "dur": 12.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"brake": 1.0 if t > 5.0 and t < 9.0 else 0.0}},
		# square ledges 10 / 16 / 22 cm at ~21 km/h: the tyre should climb them, not sink into them
		{"name": "rock_steps", "measure": 1.0, "spawn": "steps", "dur": 22.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if t > 0.2 and bike.speed < 6.0 else 0.0}},
		{"name": "rough", "spawn": "rough", "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		# logs 35 deg across the lane at ~25 km/h: hit one side first, the bike must stay up
		{"name": "angled_rough", "spawn": "angled", "speed": 7.0, "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if bike.fwd_speed < 7.0 else 0.0}},
		{"name": "angled_rough_fast", "spawn": "angled", "speed": 11.0, "dur": 9.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if bike.fwd_speed < 11.0 else 0.0}},
		# leaned into a turn when the logs hit (only the first ~3 s are on the logs)
		{"name": "angled_rough_lean", "spawn": "angled", "speed": 9.0, "dur": 6.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if bike.fwd_speed < 9.0 else 0.0, "steer": 0.35 if t > 0.3 and t < 3.5 else 0.0}},
		{"name": "angled_rough_lean_l", "spawn": "angled", "speed": 9.0, "dur": 6.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if bike.fwd_speed < 9.0 else 0.0, "steer": -0.35 if t > 0.3 and t < 3.5 else 0.0}},
		{"name": "angled_rough_weave", "spawn": "angled", "speed": 7.0, "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if bike.fwd_speed < 7.0 else 0.0, "steer": (0.6 if fmod(t, 2.0) < 1.0 else -0.6) if t > 1.0 else 0.0}},
		{"name": "drop_3_flat", "spawn": "drop_3_flat", "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		{"name": "drop_7_flat", "spawn": "drop_7_flat", "dur": 14.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		{"name": "drop_to_slope", "measure": 1.0, "spawn": "drop_to_slope", "dur": 14.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		# --- deeper berm / ground (full-frame-rate video pass)
		{"name": "trees_idle", "dur": 4.0, "crash": false, "shots": [], "f": func(_t: float) -> Dictionary:
			return {}},
		{"name": "brake_inside_L", "dur": 8.0, "crash": false, "inside": -1.0, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 5.0), "steer": -0.85 if t > 5.0 and t < 6.25 else 0.0, "brake": 0.8 if t > 5.25 and t < 6.1 else 0.0}},
		{"name": "brake_inside_R", "dur": 8.0, "crash": false, "inside": 1.0, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 5.0), "steer": 0.85 if t > 5.0 and t < 6.25 else 0.0, "brake": 0.8 if t > 5.25 and t < 6.1 else 0.0}},
		{"name": "shlarp_flat", "dur": 10.0, "crash": false, "shots": [6.6], "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0, "whip": 1.0 if on else 0.0}},
		# --- Settings > Riding extras (Weight shift, Preload, assists): INFO
		{"name": "pop_baseline", "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.4), "pop": t > 3.2 and t < 3.6}},
		{"name": "w_rear_pop", "set": {"weight_shift": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.4), "weight": 1.0 if t > 2.8 and t < 3.9 else 0.0, "pop": t > 3.2 and t < 3.6}},
		{"name": "turn_no_weight", "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0}},
		{"name": "w_shlarp", "set": {"weight_shift": true}, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0, "weight": 1.0 if on else 0.0}},
		{"name": "turn_hips_out", "set": {"side_weight": true}, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0, "whip": -1.0 if on else 0.0}},
		{"name": "turn_grip", "set": {"grip_assist": true}, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0}},
		{"name": "turn_hips_out_grip", "set": {"side_weight": true, "grip_assist": true}, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 5.5 and t < 7.0
			return {"throttle": pedal.call(t, 5.5), "steer": 1.0 if on else 0.0, "whip": -1.0 if on else 0.0}},
		{"name": "carve_snow_hips", "weather": {"wet": 1.0, "snow": 1.0}, "set": {"grip_assist": true, "side_weight": true}, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			var st := (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0
			return {"throttle": pedal.call(t, 10.0), "steer": st, "whip": -st}},
		{"name": "hip_carve", "set": {"side_weight": true}, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 5.5), "whip": 1.0 if t > 5.5 and t < 7.0 else 0.0}},
		{"name": "pop_preload", "set": {"side_weight": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.4), "pop": t > 3.2 and t < 3.6, "whip": 1.0 if t > 2.8 and t < 3.6 else 0.0}},
		{"name": "td_beta_hold", "set": {"steer_turndowns": true, "beta_whip": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 4.05
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if on else 0.0, "steer": 1.0 if on else 0.0}},
		{"name": "td_beta_left", "set": {"steer_turndowns": true, "beta_whip": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 4.05 and t < 4.6
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": -1.0 if on else 0.0, "steer": -1.0 if on else 0.0}},
		{"name": "td_stick_steer_full", "sticks": true, "set": {"whip_speed": 0.3, "analog_whips": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 6.0)
			var on := t > 3.12 and t < 3.75
			bike.hard_turndowns = true
			bike.td_stick = 0.0 if on else 0.0
			return {"throttle": pedal.call(t, 2.9), "whip": 0.9 if on else 0.0, "steer": 1.0 if on else 0.0}},
		{"name": "td_stick_down_half", "sticks": true, "set": {"whip_speed": 0.3, "analog_whips": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 6.0)
			var on := t > 3.12 and t < 3.75
			bike.hard_turndowns = true
			bike.td_stick = 0.3 if on else 0.0
			return {"throttle": pedal.call(t, 2.9), "whip": 0.9 if on else 0.0, "steer": 0.0 if on else 0.0}},
		{"name": "td_stick_down", "sticks": true, "set": {"whip_speed": 0.3, "analog_whips": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 6.0)
			var on := t > 3.12 and t < 3.75
			bike.hard_turndowns = true
			bike.td_stick = 1.0 if on else 0.0
			return {"throttle": pedal.call(t, 2.9), "whip": 0.9 if on else 0.0, "steer": 0.5 if on else 0.0}},
		{"name": "td_simple_whip", "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.6 else 0.0}},
		{"name": "td_beta", "set": {"steer_turndowns": true, "beta_whip": true}, "dur": 6.0, "crash": null, "shots": [4.6], "f": func(t: float) -> Dictionary:
			var on := t > 4.05 and t < 4.6
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if on else 0.0, "steer": 1.0 if on else 0.0}},
		{"name": "td_simple", "set": {"steer_turndowns": true}, "dur": 6.5, "crash": null, "shots": [4.6], "f": func(t: float) -> Dictionary:
			var on := t > 4.05 and t < 4.6
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if on else 0.0, "steer": 1.0 if on else 0.0}},
		{"name": "td_simple_spin", "set": {"steer_turndowns": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			var on := t > 4.05 and t < 4.6
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if on else 0.0, "steer": -1.0 if on else 0.0}},
		# 360s, thrown up into real air: held all the way, let go half way (180), let go late, and a 720
		# realistic spins: a 360 from the takeoff goes round; pushing the other way slows it but never
		# turns it round; one asked for late in the air doesn't start
		# Same full stick on both runs. Only a fresh push after centering should spin.
		{"name": "carry_turn", "set": {"real_spins": true}, "dur": 5.5, "crash": false, "spun": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 6.0)
			return {"throttle": pedal.call(t, 2.7), "steer": -1.0 if t > 2.75 and t < 3.8 else 0.0}},
		{"name": "carry_rearm", "set": {"real_spins": true}, "dur": 6.5, "crash": false, "spun": 220, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			var steer := -1.0 if (t > 2.75 and t < 3.04) or t > 3.14 else 0.0
			return {"throttle": pedal.call(t, 2.7), "steer": steer}},
		{"name": "real_spin_takeoff", "set": {"real_spins": true}, "dur": 7.0, "crash": false, "spun": 220, "one_way": true, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if t > 3.05 and t < 9.0 else 0.0}},
		{"name": "real_spin_reverse", "set": {"real_spins": true}, "dur": 7.0, "crash": false, "one_way": true, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": (-1.0 if t < 3.45 else 1.0) if t > 3.05 and t < 9.0 else 0.0}},
		{"name": "real_spin_late", "set": {"real_spins": true}, "dur": 7.0, "crash": false, "spun": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if t > 3.7 and t < 9.0 else 0.0}},
		{"name": "old_spin_reverse", "set": {}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": (-1.0 if t < 3.45 else 1.0) if t > 3.05 and t < 9.0 else 0.0}},
		{"name": "spin_beta", "set": {"beta_whip": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0, "rear": 1.0 if on else 0.0}},
		{"name": "spin_simple", "set": {}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0}},
		{"name": "spin_half", "set": {"steer_spins": true}, "dur": 7.0, "crash": false, "spun": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": -0.55 if t > 3.2 and t < 9.0 else 0.0}},
		{"name": "spin_three_q", "set": {"steer_spins": true}, "dur": 7.0, "crash": false, "spun": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": -0.75 if t > 3.2 and t < 9.0 else 0.0}},
		{"name": "spin_eased", "set": {"steer_spins": true}, "dur": 7.0, "crash": false, "spun": 220, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			return {"throttle": pedal.call(t, 3.0), "steer": (-1.0 if t < 3.5 else -0.6) if t > 3.2 and t < 9.0 else 0.0}},
		{"name": "spin_180", "set": {}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			var on := t > 3.2 and t < 3.8
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0}},
		{"name": "spin_let_go", "set": {}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			var on := t > 3.2 and t < 4.1
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0}},
		{"name": "spin_720", "set": {"beta_whip": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 18.0)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0, "rear": 1.0 if on else 0.0}},
		{"name": "spin_small", "set": {}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 4.2)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0}},
		# flips: set, then leaning forward / pedalling can't pull you out; let go early; wound up on the lip
		{"name": "flip_set", "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 11.0)
			return {"throttle": pedal.call(t, 3.0), "pitch": 1.0 if t > 3.1 and t < 3.75 else (-1.0 if t >= 3.75 and t < 4.6 else 0.0)}},
		{"name": "flip_let_go", "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 11.0)
			return {"throttle": pedal.call(t, 3.0), "pitch": 1.0 if t > 3.1 and t < 3.75 else 0.0}},
		{"name": "flip_held", "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 11.0)
			return {"throttle": pedal.call(t, 3.0), "pitch": 1.0 if t > 3.1 and t < 5.5 else 0.0}},
		{"name": "flip_pedal", "set": {"beta_whip": true}, "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 11.0)
			return {"throttle": 1.0 if t < 3.0 or t > 3.8 else 0.0, "brake": 1.0 if t > 3.1 and t < 3.8 else 0.0}},
		{"name": "flip_front", "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 11.0)
			return {"throttle": pedal.call(t, 3.0), "pitch": -1.0 if t > 3.1 and t < 3.8 else 0.0}},
		{"name": "flip_wound", "set": {"preload_tricks": true}, "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.6), "pop": t > 2.65 and t < 3.0, "pitch": 1.0 if t > 2.65 and t < 3.3 else 0.0}},
		# Body throws: loaded on the ground, flicked over as the wheels leave (t = 3.0)
		{"name": "throw_flip", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.6), "pitch": -1.0 if t > 2.6 and t < 2.88 else (1.0 if t > 2.93 and t < 3.4 else 0.0)}},
		{"name": "throw_flip_slow", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 11.0)
			return {"throttle": pedal.call(t, 2.4), "pitch": -1.0 if t > 2.4 and t < 2.66 else (1.0 if t > 2.96 and t < 3.4 else 0.0)}},
		{"name": "throw_flip_late", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.6), "pitch": -1.0 if t > 2.7 and t < 3.05 else (1.0 if t > 3.15 and t < 3.6 else 0.0)}},
		{"name": "throw_front", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "flips": 1, "f": func(t: float) -> Dictionary:
			_throw_up(t, 10.0)
			return {"throttle": pedal.call(t, 2.6), "pitch": 1.0 if t > 2.7 and t < 2.9 else (-1.0 if t > 2.95 and t < 3.4 else 0.0)}},
		{"name": "throw_flip_none", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "flips": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.6), "pitch": 1.0 if t > 2.9 and t < 4.2 else 0.0}},
		{"name": "throw_spin", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "spun": 330, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 2.6), "steer": 1.0 if t > 2.7 and t < 2.9 else (-1.0 if t > 2.95 and t < 9.0 else 0.0)}},
		{"name": "throw_spin_beta", "set": {"body_throw": true, "beta_whip": true}, "dur": 7.0, "crash": false, "spun": 330, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			var go := t > 2.95 and t < 9.0
			return {"throttle": pedal.call(t, 2.6), "steer": 1.0 if t > 2.7 and t < 2.9 else (-1.0 if go else 0.0), "rear": 1.0 if go else 0.0}},
		{"name": "throw_spin_none", "set": {"body_throw": true}, "dur": 7.0, "crash": false, "spun": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 2.6), "steer": -1.0 if t > 3.1 and t < 4.0 else 0.0}},
		{"name": "flip_not", "dur": 7.0, "crash": false, "flips": 0, "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 3.0), "pitch": 1.0 if t > 3.1 and t < 3.3 else 0.0}},
		{"name": "wheelie_fwd", "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
			return {"throttle": pedal.call(t, 5.5), "pitch": (-1.0 if t > 3.7 else (1.0 if pg < 24.0 else 0.0)) if t > 2.5 and t < 5.0 else 0.0}},
		# button tricks (Tricks): one press, held for more, held into the ground with and without help
		{"name": "trick_bar", "dur": 6.0, "crash": false, "did": "[[1, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 1 if t > 3.3 and t < 3.4 else 0}},
		{"name": "trick_whip", "dur": 6.0, "crash": false, "did": "[[3, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 2 if t > 2.9 and t < 3.4 else 0}},
		{"name": "trick_whip_hold", "dur": 7.0, "crash": false, "did": "[[3, 3", "f": func(t: float) -> Dictionary:
			_throw_up(t, 13.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 2 if t > 3.1 else 0}},
		{"name": "trick_super", "dur": 6.0, "crash": false, "did": "[[4, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 3 if t > 3.2 else 0}},
		{"name": "trick_super_raw", "set": {"landing_assist": 0.0}, "dur": 6.0, "crash": true, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 3 if t > 3.2 else 0}},
		{"name": "trick_late", "dur": 6.0, "crash": true, "f": func(t: float) -> Dictionary:
			_throw_up(t, 5.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 2 if t > 3.65 and t < 3.8 else 0}},
		{"name": "trick_two", "dur": 7.0, "crash": false, "did": "[[1, 1, 0.0], [6, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 13.0)
			return {"throttle": pedal.call(t, 3.0), "trick": 1 if t > 3.2 and t < 3.3 else (4 if t > 4.05 and t < 4.55 else 0)}},
		{"name": "trick_wound", "set": {"preload_tricks": true}, "dur": 7.0, "crash": false, "did": "[[3, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 5.0)
			return {"throttle": pedal.call(t, 2.6), "pop": t > 2.6 and t < 3.0, "trick": 2 if t > 2.6 and t < 3.5 else 0}},
		{"name": "trick_wound_super", "set": {"preload_tricks": true}, "dur": 7.0, "crash": false, "did": "[[4, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 5.0)
			return {"throttle": pedal.call(t, 2.6), "pop": t > 2.6 and t < 3.0, "trick": 3 if t > 2.6 else 0}},
		{"name": "trick_wound_off", "set": {"preload_tricks": true}, "dur": 7.0, "crash": false, "did": "[]", "f": func(t: float) -> Dictionary:
			_throw_up(t, 5.0)
			return {"throttle": pedal.call(t, 2.6), "pop": t > 2.6 and t < 3.0, "trick": 2 if t > 2.5 and t < 2.9 else 0}},
		{"name": "trick_cold", "set": {"preload_tricks": true}, "dur": 7.0, "crash": false, "did": "[[3, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 9.0)
			return {"throttle": pedal.call(t, 2.6), "trick": 2 if t > 3.4 and t < 3.5 else 0}},
		{"name": "trick_ground", "dur": 4.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.0), "trick": 2 if t > 2.0 and t < 3.0 else 0}},
		{"name": "trick_spin", "dur": 7.0, "crash": false, "did": "[[3, 1", "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0, "trick": 2 if t > 3.4 and t < 3.5 else 0}},
		# controller with button whips off: steering alone is the 360, whip + opposite steer a tabletop
		{"name": "stick_spin", "set": {"beta_whip": true, "steer_spins": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.6)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 3.0), "steer": -1.0 if on else 0.0}},
		{"name": "stick_table", "set": {"beta_whip": true, "steer_spins": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			var on := t > 3.2 and t < 3.9
			return {"throttle": pedal.call(t, 3.0), "whip": 1.0 if on else 0.0, "steer": -1.0 if on else 0.0}},
		# Preload on: wound up before takeoff with pop + the spin, then the same started in the air (slower)
		{"name": "spin_wound", "set": {"preload_tricks": true, "beta_whip": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			_throw_up(t, 3.6)
			var on := t > 2.6 and t < 9.0
			return {"throttle": pedal.call(t, 2.6), "pop": t > 2.6 and t < 3.0, "steer": -1.0 if on else 0.0, "rear": 1.0 if on else 0.0}},
		{"name": "spin_wound_simple", "set": {"preload_tricks": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			var on := t > 2.6 and t < 9.0
			return {"throttle": pedal.call(t, 2.6), "pop": t > 2.6 and t < 3.0, "steer": -1.0 if on else 0.0}},
		{"name": "spin_cold", "set": {"preload_tricks": true, "beta_whip": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			_throw_up(t, 7.0)
			var on := t > 3.2 and t < 9.0
			return {"throttle": pedal.call(t, 2.6), "steer": -1.0 if on else 0.0, "rear": 1.0 if on else 0.0}},
		{"name": "w_manual_back", "set": {"weight_shift": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.4), "weight": -1.0 if t > 2.5 else 0.0}},
		{"name": "coast_rollers", "spawn": "rollers", "dur": 11.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.5)}},
		{"name": "pump_rollers", "spawn": "rollers", "set": {"preload_tricks": true}, "dur": 11.0, "crash": null, "f": func(t: float) -> Dictionary:
			var fwd := -bike.global_basis.z
			return {"throttle": pedal.call(t, 2.5), "pop": t > 2.5 and bike.avg_normal.dot(fwd) > 0.04 and bike.since_ground < 0.05}},
		# tuck pumping: press on the backsides (gains on coasting), or the wrong way round on the faces (loses)
		# (pushed through each dip, folded over each crest; the wrong way round: pushed over the crests)
		{"name": "tuck_pump_rollers", "spawn": "rollers", "dur": 11.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.5), "tuck": t > 2.5 and _pump_press(1.0)}},
		{"name": "tuck_pump_wrong", "spawn": "rollers", "dur": 11.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.5), "tuck": t > 2.5 and _pump_press(-1.0)}},
		# no speed from nothing: pushing and letting go over and over on a steady hill or on the flat
		# gains nothing on coasting it
		{"name": "tuck_pump_hill", "spawn": "descent", "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"tuck": t > 1.0 and fmod(t, 0.8) < 0.45}},
		{"name": "coast_hill", "spawn": "descent", "dur": 6.0, "crash": null, "f": func(_t: float) -> Dictionary:
			return {}},
		{"name": "tuck_pump_flat", "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.0), "tuck": t > 3.0 and fmod(t, 0.8) < 0.45}},
		{"name": "coast_flat", "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.0)}},
		# lean pumping (setting): lean forward while the front is on a backside, back while the rear is;
		# the wrong way round (pressing into the faces) should be slower than coasting
		{"name": "lean_pump_rollers", "spawn": "rollers", "set": {"lean_pump": true}, "dur": 11.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.5), "pitch": _pump_lean(t, 1.0)}},
		# a steady downhill: pressing and letting go over and over gains nothing (vs coasting it)
		{"name": "lean_pump_hill", "spawn": "descent", "set": {"lean_pump": true}, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"pitch": -1.0 if t > 1.0 and fmod(t, 0.7) < 0.4 else 0.0}},
		{"name": "lean_hill_off", "spawn": "descent", "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"pitch": -1.0 if t > 1.0 and fmod(t, 0.7) < 0.4 else 0.0}},
		{"name": "coast_hill", "spawn": "descent", "set": {"lean_pump": true}, "dur": 6.0, "crash": null, "f": func(_t: float) -> Dictionary:
			return {}},
		{"name": "lean_pump_wrong", "spawn": "rollers", "set": {"lean_pump": true}, "dur": 11.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.5), "pitch": _pump_lean(t, -1.0)}},
		{"name": "lip_whip", "set": {"preload_tricks": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 3.8 and t < 4.4 else 0.0}},
		{"name": "late_whip_lipmode", "set": {"preload_tricks": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.25 and t < 4.6 else 0.0}},
		# Classic air (setting): the air of Dec 13. The old hang time, a late whip full size with Preload on,
		# and a flip / 360 that stops when it's let go
		{"name": "air_classic_whip", "set": {"classic_air": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "air_classic_preload", "set": {"classic_air": true, "preload_tricks": true}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.25 and t < 4.6 else 0.0}},
		{"name": "air_classic_pop", "set": {"classic_air": true}, "dur": 7.0, "crash": false, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0}},
		{"name": "late_whip", "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.25 and t < 4.6 else 0.0}},
		{"name": "whip_assist0", "set": {"air_assist": 0.0}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "whip_assist50", "set": {"air_assist": 0.5}, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 3.7), "pop": t > 3.7 and t < 4.0, "whip": 1.0 if t > 4.05 and t < 4.4 else 0.0}},
		{"name": "bowl_weight", "spawn": "bowl", "speed": 16.0, "lean": 68.0, "set": {"weight_shift": true}, "dur": 5.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0, "steer": 0.85, "weight": 1.0 if t > 1.0 and t < 3.0 else 0.0}},
		{"name": "carve_snow", "weather": {"wet": 1.0, "snow": 1.0}, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 10.0), "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "carve_wet_pedal", "weather": {"wet": 1.0}, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if t > 0.2 else 0.0, "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "carve_snow_grip", "weather": {"wet": 1.0, "snow": 1.0}, "set": {"grip_assist": true}, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 10.0), "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "carve_wet_pedal_grip", "weather": {"wet": 1.0}, "set": {"grip_assist": true}, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": 1.0 if t > 0.2 else 0.0, "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "carve_grip", "set": {"grip_assist": true}, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 10.0), "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
		{"name": "drop7_land0", "spawn": "drop_7_flat", "set": {"landing_assist": 0.0}, "dur": 14.0, "crash": null, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 14.0)}},
		{"name": "bowl_carve", "spawn": "bowl", "speed": 16.0, "lean": 68.0, "dur": 5.0, "crash": false, "shots": [2.0], "f": func(_t: float) -> Dictionary:
			return {"throttle": 1.0, "steer": 0.85}},
		# Ruts (RutField), on the map's own ground: a rear-brake skid to a stop.
		# Prints RUTS: the deepest groove and highest lip dug.
		{"name": "rut_skid", "spawn": "terrain", "set": {"brake_bias": 0.0}, "dur": 9.0, "crash": false, "ruts": true, "shots": [6.0, 8.8], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.0), "brake": 1.0 if t > 4.0 and t < 6.5 else 0.0}},
		# Old ruts cut ahead (RutField.test_grooves): four crossing the line at an angle, then one
		# along it. The wheels drop into them and the walls hold the tyre; it must ride through.
		{"name": "rut_cross", "spawn": "terrain", "dur": 7.0, "crash": false, "ruts": true, "shots": [3.0], "f": func(t: float) -> Dictionary:
			if t > 0.2 and not _st.has("dug"):
				_st["dug"] = true
				ruts.test_grooves(bike.global_position, -bike.global_transform.basis.z)
			return {"throttle": pedal.call(t, 3.0), "steer": 0.15 * sin(t * 2.0) if t > 4.0 else 0.0, "brake": 0.5 if t > 5.0 else 0.0}},
		# Against the reference clips' numbers (rider analysis, 2026-12-19): prints a MEASURE line.
		# Rollers: the bike pitches ~15-20 deg, the hips move about half as much as the bike, the
		# head least; the arms and legs stretch ~25-35 cm. Berm: the bike lays over ~45-55 deg, the
		# body stays at ~25-35.
		{"name": "cmp_rollers", "spawn": "rollers", "dur": 11.0, "crash": null, "measure": 2.6, "shots": [3.5, 5.0, 5.6], "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 4.5)}},
		{"name": "cmp_rollers_pump", "spawn": "rollers", "dur": 11.0, "crash": null, "measure": 2.6, "f": func(t: float) -> Dictionary:
			return {"throttle": pedal.call(t, 2.5), "tuck": t > 2.5 and _pump_press(1.0)}},
		{"name": "cmp_berm", "spawn": "bowl", "speed": 16.0, "lean": 68.0, "dur": 5.0, "crash": null, "measure": 1.0, "f": func(_t: float) -> Dictionary:
			return {"throttle": 1.0, "steer": 0.85}},
	]


func _auto_drive(delta: float) -> void:
	if OS.get_cmdline_user_args().has("--bench"):
		_bench(delta)
		return
	if OS.get_cmdline_user_args().has("--tour"):
		_tour(delta)
		return
	if _sc.is_empty():
		_sc = _scenarios()
		progress.trick_landed.connect(func(i: Dictionary) -> void: _st["trick"] = (String(_st.get("trick", "")) + " " + String(i.name)).strip_edges())
		var only := OS.get_cmdline_user_args().find("--only")
		if only >= 0:
			var nm: String = OS.get_cmdline_user_args()[only + 1]
			var names := nm.split(",")
			_sc = _sc.filter(func(d: Dictionary) -> bool: return names.has(d["name"]))
		elif not OS.get_cmdline_user_args().has("--all"):
			# default: a short core set; --all runs every scenario
			var core := ["cruise", "carve", "whip_return", "whip_held_landing", "wheelie", "manual_hold", "loopout", "descent_carve", "drop_to_slope"]
			_sc = _sc.filter(func(d: Dictionary) -> bool: return core.has(d["name"]))
		_next_scenario()
		return
	_auto_t += delta
	var t := _auto_t
	var sc: Dictionary = _sc[_sc_i]
	var inp: Dictionary = (sc["f"] as Callable).call(t)
	bike.in_throttle = inp.get("throttle", 0.0)
	bike.in_brake = inp.get("brake", 0.0)
	bike.in_brake_front = inp.get("brake_front", 0.0)
	bike.in_steer = inp.get("steer", 0.0)
	bike.in_pitch = inp.get("pitch", 0.0)
	bike.in_flip = inp.get("flip", 0.0)
	if sc.has("bump"):
		var hill: bool = sc.get("spawn", "") == "descent"
		var lifted := -bike.global_basis.z.dot(bike.avg_normal) > 0.09 if hill else -bike.global_basis.z.y > 0.32
		if not _st.has("bump_at") and t > 2.5 and lifted:
			if hill:
				bike.linear_velocity += bike.avg_normal * 3.2
				bike.angular_velocity += bike.global_basis.x * 4.5
				print("TRIM lip ", -bike.global_basis.z.y, " ground ", -bike.global_basis.z.dot(bike.avg_normal))
			else:
				bike.linear_velocity.y = 3.2
			_st["bump_at"] = t
		var elapsed := t - float(_st.get("bump_at", t))
		var pull := 0.87 if t > 2.5 and elapsed < 0.47 else 0.0
		Input.parse_input_event(_joy_axis(JOY_AXIS_LEFT_Y, pull if sc.bump == "left" else 0.0))
		Input.parse_input_event(_joy_axis(JOY_AXIS_RIGHT_Y, pull if sc.bump == "right" else 0.0))
		Input.flush_buffered_events()
		_read_pitch(true, bool(sc.get("lean_left", false)), false, 1.0)
		if bike._manual_skip:
			_st["guard"] = true
		if bike.flipping != 0.0:
			_st["committed"] = true
	if sc.has("trim") or sc.has("flip_axis"):
		var lean_left := bool(sc.get("lean_left", true))
		var lean := 0.9 * float(sc.get("trim", 0.0)) if t > 3.65 and t < 4.12 else 0.0
		var flip := 0.95 if sc.has("flip_axis") and t > 2.95 and t < 4.4 else 0.0
		Input.parse_input_event(_joy_axis(JOY_AXIS_LEFT_Y, lean if lean_left else flip))
		Input.parse_input_event(_joy_axis(JOY_AXIS_RIGHT_Y, flip if lean_left else lean))
		Input.flush_buffered_events()
		_read_pitch(true, lean_left, false, 1.0)
	if sc.has("trim") and t >= 3.95 and not _st.has("trim_pitch"):
		var bar := (bike.rider._grip(-1.0) + bike.rider._grip(1.0)) * 0.5
		bike._apply_body_to_rider()
		bike.rider.update_pose()
		var joints := bike.rider.seg
		var pel: Vector3 = joints["torso"][0]
		var chest := pel.lerp(joints["torso"][1], 0.9)
		_st["limbs"] = true
		for side in ["l", "r"]:
			var angles := Vector2.ZERO
			for i in 2:
				var upper: Array = joints[("ua_" if i == 0 else "th_") + side]
				var lower: Array = joints[("fa_" if i == 0 else "sh_") + side]
				angles[i] = rad_to_deg((upper[0] - upper[1] as Vector3).angle_to(lower[1] - upper[1]))
			print("TRIM ", sc.name, " ", side, " elbow/knee ", angles)
			if sc.trim > 0.0:
				_st["limbs"] = _st.limbs and angles.x < 80.0 and angles.y > 140.0 and chest.distance_to(bar) < 0.34
			elif sc.trim < 0.0:
				_st["limbs"] = _st.limbs and angles.x > 140.0 and angles.y < 110.0
		_st["trim_input"] = bike._air_trim()
		_st["response"] = rad_to_deg(asin(-bike.global_basis.z.y) - bike._pull_start) * float(sc.trim)
		_st["trim_pitch"] = rad_to_deg(asin(-bike.global_basis.z.y))
		print("TRIM ", sc.name, " response=", _st.response, " pitch=", _st.trim_pitch, " reach=", chest.distance_to(bar), " hips=", pel, " legs=", pel.distance_to((bike.rider._pedal(-1.0) + bike.rider._pedal(1.0)) * 0.5))
	if sc.has("inside") and bike.in_brake > 0.0:
		var side := float(sc.inside)
		var torso := -bike._rider_body.basis.x.y * side
		_st["lead"] = maxf(float(_st.get("lead", 0.0)), bike._brake_lead * side)
		_st["inside"] = maxf(float(_st.get("inside", 0.0)), torso)
		_st["outward"] = maxf(float(_st.get("outward", 0.0)), -bike.rear_lateral_speed * side)
	if sc.has("combined"):
		var rates: Vector2 = Vector2(bike.angular_velocity.y, bike.angular_velocity.dot(bike.global_basis.x)) * sc.combined
		if rates.x > 2.0 and rates.y > 2.0:
			_st["overlap"] = float(_st.get("overlap", 0.0)) + delta
			if sc.combined.y > 0 and t > 3.6 and t < 4.2:
				_st["mix_rates"] = Vector2(_st.get("mix_rates", Vector2.ZERO)) + rates
	bike.in_whip = inp.get("whip", 0.0)
	bike.in_rear_whip = inp.get("rear", 0.0)
	bike.in_pop = inp.get("pop", false)
	bike.in_tuck = inp.get("tuck", false)
	bike.in_weight = inp.get("weight", 0.0)
	bike.in_trick = inp.get("trick", 0)
	if sc.has("sticks"):               # Consistent tricks, as a controller gets it (true: lean on the left stick)
		_intent.step(bike, delta, bool(sc["sticks"]))
	else:
		bike.stick_spin = 0
	if bike.grounded[1] and not bike.grounded[0] and not bike.is_crashed:
		_st["rear_up"] += delta
	if bike.grounded[0] and not bike.grounded[1] and not bike.is_crashed:
		_st["manual"] += delta
	if bike.grinding:
		_st["grind"] += delta
		_st["grind_d"] = maxf(_st["grind_d"], bike.grind_dist)
	_st["min_pitch"] = minf(_st["min_pitch"], rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1))))
	_st["slide"] = maxf(_st["slide"], bike.slide)
	_st["turned"] += absf(bike.angular_velocity.y) * delta
	_st["end_v"] = bike.speed
	if sc.has("measure") and t >= float(sc["measure"]) and not bike.is_crashed:
		_measure_sample(t)
	_st["dist"] = float(_st.get("dist", 0.0)) + bike.speed * delta      # (mean speed: pumping)
	_st["time"] = float(_st.get("time", 0.0)) + delta
	_st["rise"] = maxf(_st["rise"], bike.global_position.y - _st["y0"])      # bunny hop / ledge
	_st["end_rise"] = bike.global_position.y - _st["y0"]
	var p := bike.global_position
	var gh := terrain.get_height(p.x, p.z)
	var fwd := -bike.global_transform.basis.z
	_st["max_h"] = maxf(_st["max_h"], p.y - gh - 0.42)
	_st["max_v"] = maxf(_st["max_v"], bike.speed)
	_st["max_air"] = maxf(_st["max_air"], bike.air_time)
	if not bike.is_crashed:
		_st["max_lean"] = maxf(_st["max_lean"], absf(rad_to_deg(bike.lean)))
		_st["max_pitch"] = maxf(_st["max_pitch"], rad_to_deg(asin(clampf(fwd.y, -1, 1))))
		_st["max_yaw"] = maxf(_st["max_yaw"], absf(rad_to_deg(bike.yaw_off)))
	if OS.get_cmdline_user_args().has("--verbose") and fmod(t, 0.25) < delta:
		print("  t=%5.2f h=%4.2f v=%4.1f lean=%6.1f pitch=%5.1f yaw=%6.1f st=%5.1f gnd=%s %s" % [t, p.y - gh - 0.42, bike.speed,
			rad_to_deg(bike.lean), rad_to_deg(asin(clampf(fwd.y, -1, 1))), rad_to_deg(bike.yaw_off), rad_to_deg(bike.steer), str(bike.grounded), ("CRASHED" if bike.is_crashed else "") + (" GRIND %.1fm" % bike.grind_dist if bike.grinding else (" [%s]" % bike.grind_end_why if bike.grind_end_why != "" else ""))])
	var shots: Array = sc.get("shots", [])
	for s: float in shots:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/%s_%04.2f.png" % [_auto_dir, sc["name"], s])
	if not bike.trick_log.is_empty():
		_st["tricks"] = str(bike.trick_log)
	if bike.spinning:
		if sc.has("during_whip") and absf(bike.in_whip) > 0.5 and bike._spin_turned > deg_to_rad(30.0) and bike._spin_dir * bike.in_steer < 0.0:
			_st["during_whip"] = true
		_st["spun"] = maxf(float(_st.get("spun", 0.0)), rad_to_deg(bike._spin_turned))
		if bike.spinning:
			if not _st.has("spin_dir"):
				_st["spin_dir"] = bike._spin_dir
			elif float(_st["spin_dir"]) != bike._spin_dir:
				_st["reversed"] = true
	_st["flips"] = maxi(int(_st.get("flips", 0)), bike.flip_count)
	if t >= sc["dur"]:
		var ok: bool = sc["crash"] == null or bike.is_crashed == sc["crash"]
		if sc.has("combined"):
			ok = ok and float(_st.get("overlap", 0.0)) > 0.8
			if sc.combined.y > 0:
				var measured: Vector2 = _st.get("mix_rates", Vector2.ZERO)
				print("Backflip/spin ratio ", measured.y / maxf(measured.x, 0.001))
				ok = ok and measured.y > measured.x * 0.65 and measured.y < measured.x * 0.9
		if sc.has("did"):              # the button tricks this ride should have finished
			ok = ok and str(_st.get("tricks", "[]")).begins_with(sc["did"])
		if sc.get("one_way", false):   # the spin never changed direction in the air
			ok = ok and not _st.get("reversed", false)
		if sc.has("inside"):
			print("BRAKE ", sc.name, " lead=", _st.get("lead"), " torso=", _st.get("inside"), " outward=", _st.get("outward"))
			ok = ok and float(_st.get("lead", 0.0)) > 0.2 and is_zero_approx(bike._brake_lead)
			ok = ok and float(_st.get("inside", 0.0)) > 0.37 and float(_st.get("outward", 0.0)) > 0.1
		if sc.has("trim"):
			ok = ok and _st.get("limbs", false) and is_equal_approx(float(_st.get("trim_input", INF)), float(sc.trim))
			if sc.trim != 0.0:
				ok = ok and float(_st.get("response", 0.0)) > 4.0
			ok = ok and absf(float(_st.get("trim_pitch", INF))) < 50.0 and is_zero_approx(bike._air_trim())
		if sc.has("bump"):
			ok = ok and _st.get("guard", false) and not _st.get("committed", false)
		if sc.has("during_whip"):
			ok = ok and bool(_st.get("during_whip", false))
		if sc.has("spun"):             # at least this far round (0: no 360 at all)
			var spun := float(_st.get("spun", 0.0))
			ok = ok and (spun >= float(sc["spun"]) if float(sc["spun"]) > 0.0 else spun == 0.0)
		if sc.has("trick"):            # what it was scored as
			ok = ok and String(_st.get("trick", "")).contains(String(sc["trick"]))
		if sc.has("max_pitch"):
			ok = ok and _st["max_pitch"] < sc.max_pitch
		if sc.has("flips"):
			ok = ok and int(_st.get("flips", 0)) == int(sc["flips"])
		print("%-18s %s  crashed=%-5s kmh_max=%5.1f air=%4.2f lean_max=%5.1f pitch_max=%5.1f yaw_max=%5.1f impact=%4.1f bottom_outs=%d%s" % [
			sc["name"], ("PASS" if sc["crash"] != null else "INFO") if ok else "FAIL", str(bike.is_crashed), _st["max_v"] * 3.6, _st["max_air"],
			_st["max_lean"], _st["max_pitch"], _st["max_yaw"], bike.peak_impact, bike.bottom_outs, ("  crash_t=%.2f" % _st["crash_t"]) if _st.has("crash_t") else ""]
			+ "  rear_only=%.2f min_pitch=%.1f end_kmh=%.1f mean_kmh=%.1f slide=%.2f turned=%.0f rise=%.2f end_rise=%.2f manual=%.2f grind=%.2f grind_m=%.1f" % [_st["rear_up"], _st["min_pitch"], _st["end_v"] * 3.6, float(_st.get("dist", 0.0)) / maxf(float(_st.get("time", 0.0)), 0.01) * 3.6, _st["slide"], rad_to_deg(_st["turned"]), _st["rise"], _st["end_rise"], _st["manual"], _st["grind"], _st["grind_d"]]
			+ (_measure_report() if sc.has("measure") else "")
			+ (ruts.report() if sc.has("ruts") else "")
			+ ("  spun=%d" % _st["spun"] if _st.has("spun") else "") + ("  front_slip=%.1f%%" % (100.0 * bike.front_sat / maxf(bike.front_ticks, 1.0))) + ("  REVERSED" if _st.get("reversed", false) else "") + ("  flips=%d" % _st["flips"] if int(_st.get("flips", 0)) > 0 else "") + ("  tricks=%s" % _st["tricks"] if _st.has("tricks") else "") + ("  scored=%s" % _st["trick"] if _st.has("trick") else ""))
		_next_scenario()


## The street / dirt jumper rides, once on every bike in BikeCatalog ("model": its list
## position; names end in its tag, b_manual_dh, b_manual_dj ...; INFO): manual, bunny hop,
## 1 m drop, 6-stair at 7 m/s, pop onto a 45 cm ledge, carve at ~25 km/h.
func _bike_tests(pedal: Callable) -> Array:
	var out := []
	for m in BikeCatalog.count():
		var tag: String = BikeCatalog.at(m)["tag"]
		out.append_array([
			{"name": "b_manual_" + tag, "model": m, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
				var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
				return {"throttle": pedal.call(t, 2.4), "pitch": (1.0 if pg < 24.0 else 0.0) if t > 2.5 else 0.0}},
			{"name": "b_hop_" + tag, "model": m, "dur": 6.0, "crash": null, "f": func(t: float) -> Dictionary:
				return {"throttle": pedal.call(t, 3.4), "pop": t > 3.2 and t < 3.6}},
			{"name": "b_drop1_" + tag, "model": m, "spawn": "drop_1_flat", "dur": 12.0, "crash": null, "f": func(t: float) -> Dictionary:
				return {"throttle": pedal.call(t, 12.0)}},
			{"name": "b_stairs_" + tag, "model": m, "spawn": "stairs", "speed": 7.0, "dur": 9.0, "crash": null, "f": func(_t: float) -> Dictionary:
				return {}},
			{"name": "b_ledge_" + tag, "model": m, "spawn": "ledge", "speed": 4.2, "dur": 9.0, "crash": null, "f": func(_t: float) -> Dictionary:
				# crouch ~0.3 s, release (the pop) ~1.2 m before the face
				var z: float = bike.global_position.z - TestWorld.LEDGE_FACE
				return {"throttle": 0.3, "pop": z < 2.5 and z > 1.2}},
			{"name": "b_carve_" + tag, "model": m, "dur": 10.0, "crash": null, "f": func(t: float) -> Dictionary:
				return {"throttle": pedal.call(t, 10.0), "steer": (1.0 if fmod(t, 3.0) < 1.5 else -1.0) if t > 3.0 else 0.0}},
			# nose manual on the flat: weight forward, feathered to hold the tail ~14 deg up
			{"name": "b_nose_" + tag, "model": m, "dur": 9.0, "crash": null, "f": func(t: float) -> Dictionary:
				var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
				return {"throttle": pedal.call(t, 2.4), "pitch": (-1.0 if pg > -14.0 else 0.0) if t > 2.6 else 0.0}},
			# manual the pad: front up before the face, rear rolls up, hold it the length of the box
			{"name": "b_padmanual_" + tag, "model": m, "spawn": "pad", "speed": 5.0, "dur": 8.0, "crash": null, "f": func(_t: float) -> Dictionary:
				var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
				var z: float = bike.global_position.z - TestWorld.LEDGE_FACE
				return {"pitch": (1.0 if pg < 18.0 else 0.0) if z < 4.0 and z > -TestWorld.PAD_LEN - 1.0 else 0.0}},
			# hold the nose manual on past the balance point: over the bars (a 118 kg motorbike won't)
			{"name": "b_noseover_" + tag, "model": m, "dur": 12.0, "crash": null if BikeCatalog.at(m).has("moto") else true, "f": func(t: float) -> Dictionary:
				return {"throttle": pedal.call(t, 2.4), "pitch": -1.0 if t > 2.6 else 0.0}},
			# manual, hop the back wheel up onto the pad from the manual, hold it on top
			{"name": "b_padhop_" + tag, "model": m, "spawn": "pad", "speed": 5.0, "dur": 8.0, "crash": null, "f": func(_t: float) -> Dictionary:
				var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
				var z: float = bike.global_position.z - TestWorld.LEDGE_FACE
				var zr: float = z + bike.wheelbase * 0.5          # (rear axle, roughly)
				return {"pitch": (1.0 if pg < 18.0 else 0.0) if z < 4.0 and z > -TestWorld.PAD_LEN - 1.0 else 0.0,
					"pop": zr < 1.6 and zr > 0.9}},
			# rail slides: dropped onto the flat rail at 30 / 60 / 90 deg to it (crankslide ... bash slide)
			{"name": "b_rail30_" + tag, "model": m, "spawn": "rail", "yaw": 30.0, "speed": 4.5, "dur": 5.0, "crash": null, "f": func(_t: float) -> Dictionary:
				return {}},
			{"name": "b_rail90_" + tag, "model": m, "spawn": "rail", "yaw": 90.0, "speed": 4.5, "dur": 5.0, "crash": null, "f": func(_t: float) -> Dictionary:
				return {}},
			# the same on a round tube (the urban spot's rails): the scan must see its curved top as one rail.
			# 2 s: the slide itself (no input, it stalls ~5 m on and a bike stopped on a tube falls off)
			{"name": "b_round30_" + tag, "model": m, "spawn": "round_rail", "yaw": 30.0, "speed": 4.5, "dur": 2.0, "crash": false, "f": func(_t: float) -> Dictionary:
				return {}},
			{"name": "b_round80_" + tag, "model": m, "spawn": "round_rail", "yaw": 80.0, "speed": 4.5, "dur": 2.0, "crash": false, "f": func(_t: float) -> Dictionary:
				return {}},
			# ride at the flat rail at 25 deg, hop, land the chainring on it (crankslide)
			{"name": "b_railhop_" + tag, "model": m, "spawn": "rail_side", "turn": 25.0, "speed": 5.0, "dur": 6.0, "shots": [1.5, 2.2], "crash": null, "f": func(_t: float) -> Dictionary:
				var side: float = bike.global_position.x - (-185.0)          # across to the rail line
				return {"throttle": 0.4 if side > 1.2 else 0.0, "pop": side < 1.6 and side > 1.2}},
			# slide, then pop off the rail half way (load 0.3 s, let go) and ride away
			{"name": "b_railpop_" + tag, "model": m, "spawn": "rail", "yaw": 30.0, "speed": 4.5, "dur": 5.0, "crash": false, "f": func(t: float) -> Dictionary:
				return {"pop": t > 0.9 and t < 1.2}},
			# down the 30 deg handrail
			{"name": "b_handrail_" + tag, "model": m, "spawn": "handrail", "yaw": 60.0, "speed": 3.0, "set": {"air_assist": 0.0}, "dur": 5.0, "crash": null, "f": func(_t: float) -> Dictionary:
				return {}},
			# the same with the game's default air assist (what most players ride with)
			{"name": "b_handrail_asst_" + tag, "model": m, "spawn": "handrail", "yaw": 60.0, "speed": 3.0, "dur": 5.0, "crash": null, "f": func(_t: float) -> Dictionary:
				return {}},
			# nose manual along the top of the 45 cm ledge and off the end
			{"name": "b_ledgenose_" + tag, "model": m, "spawn": "ledge_top", "speed": 4.5, "dur": 7.0, "crash": null, "f": func(t: float) -> Dictionary:
				var pg := rad_to_deg(asin(clampf(-bike.global_basis.z.y, -1, 1)))
				return {"pitch": (-1.0 if pg > -12.0 else 0.0) if t > 0.3 and t < 2.4 else 0.0}},
		])
	return out


func _next_scenario() -> void:
	_sc_i += 1
	if _sc_i >= _sc.size():
		set_physics_process(false)
		ride_audio.volume = 0.0
		await get_tree().create_timer(0.15, true, false, true).timeout
		get_tree().quit()
		return
	if _use_pad:
		var sp: String = _sc[_sc_i].get("spawn", "flat")
		# "terrain": the map's own start, on the real ground (the test pads are separate bodies)
		_test_pad = terrain.spawn_transform() if sp == "terrain" else test_world.spawns[sp]
	if bike.has_method("set_model"):
		bike.call("set_model", int(_sc[_sc_i].get("model", 0)))     # downhill unless the ride says
	reset_bike()
	# Settings > Riding extras: off unless the scenario turns them on
	var extras := {"weight_shift": false, "preload_tricks": false, "classic_air": false, "body_throw": false, "air_assist": 1.0, "landing_assist": 1.0, "whip_speed": 1.0,
		"grip_assist": false, "side_weight": false, "steer_turndowns": false, "beta_whip": false, "real_spins": false, "lean_pump": false,
		"steer_spins": false, "even_pops": false, "analog_whips": false, "brake_split": false, "brake_bias": Bike.BRAKE_BIAS, "brake_power": 1.0, "brake_front_power": 1.0, "brake_rear_power": 1.0}
	extras["offaxis_rotations"] = false
	extras["split_pitch"] = false
	extras.merge(_sc[_sc_i].get("set", {}), true)
	bike.front_sat = 0
	bike.front_ticks = 0
	progress.score_tests = _sc[_sc_i].has("trick")
	for k: String in extras:
		bike.set(k, extras[k])
	if OS.get_cmdline_user_args().has("--roller-preset"):
		bike.set_suspension_preset(Bike.SUSP_ROLLERS)
	var wx: Dictionary = _sc[_sc_i].get("weather", {})
	weather._wet = float(wx.get("wet", 0.0))          # (weather.gd writes WeatherGround from these)
	weather._snow_cover = float(wx.get("snow", 0.0))
	weather._water = float(wx.get("puddles", 0.0))
	if _use_pad and _sc[_sc_i].has("turn"):
		# set off turned away from the spawn's heading (riding at an angle to a rail)
		var tb := _test_pad.basis.rotated(Vector3.UP, deg_to_rad(float(_sc[_sc_i]["turn"])))
		bike.reset_to(Transform3D(tb, _test_pad.origin), -tb.z * float(_sc[_sc_i].get("speed", 0.0)))
	elif _use_pad and _sc[_sc_i].has("yaw"):
		# dropped onto a rail at an angle to it: the bottom bracket over the spawn's line, moving along it
		var yb := _test_pad.basis.rotated(Vector3.UP, deg_to_rad(float(_sc[_sc_i]["yaw"])))
		var bb: Vector3 = bike.rig.get("bb", Vector3.ZERO)
		var off := yb * Vector3(0, 0, bb.z)
		bike.reset_to(Transform3D(yb, _test_pad.origin - Vector3(off.x, 0, off.z)), -_test_pad.basis.z * float(_sc[_sc_i].get("speed", 0.0)))
	elif _use_pad and _sc[_sc_i].has("speed"):
		bike.reset_to(_test_pad, -_test_pad.basis.z * float(_sc[_sc_i]["speed"]))
		bike.lean_target = float(_sc[_sc_i].get("lean", 0.0)) * PI / 180.0
	_auto_t = 0.0
	bike.peak_impact = 0.0
	bike.bottom_outs = 0
	if OS.get_cmdline_user_args().has("--verbose"):
		print("start %s: mass=%.1f com=%s inertia=%s crashed=%s rider_vis=%s" % [_sc[_sc_i]["name"], bike.mass, bike.center_of_mass, bike.inertia, bike.is_crashed, bike.rider.visible])
	_st = {"max_h": 0.0, "max_v": 0.0, "max_air": 0.0, "max_lean": 0.0, "max_pitch": -90.0, "max_yaw": 0.0,
		"rear_up": 0.0, "manual": 0.0, "grind": 0.0, "grind_d": 0.0, "min_pitch": 90.0, "slide": 0.0, "end_v": 0.0, "turned": 0.0,
		"y0": bike.global_position.y, "rise": 0.0, "end_rise": 0.0}


## Scenario helper: once, at 3 s, throw the bike up at `up` m/s (a jump's worth of air on flat ground).
## The tutorial for a few setups: every step either says how with controls that are set, or which
## setting it needs. "SAID", or what's wrong.
func _tutorial_texts() -> String:
	var one := {"air_controls": false, "button_whips": false}
	# [controller, settings, the lessons that can't be done with them]
	var sets := [[true, one, []], [true, one.merged({"steer_turndowns": true}), []], [true, one.merged({"steady_tricks": false}), []],
		[true, {"button_whips": true}, []], [false, {}, []], [false, one, ["turndown"]], [false, {"qe_whips": false}, ["whip", "flat", "scrub", "combo"]]]
	var keep: Dictionary = hud.settings.duplicate()
	var pad_was := Pad.using_pad
	var wrong := ""
	for s: Array in sets:
		hud.settings = keep.duplicate()
		hud.settings.merge(s[1], true)
		Pad.using_pad = s[0]
		for l: Array in Tutorial.steps():
			if Tricks.index_of(l[0]) > 0:
				continue                  # (depends on what's on the trick buttons)
			var need := tutorial.needs(l[0])
			if (need != "") != (l[0] in s[2]) or need == "" and (tutorial.how_text(l[0]) == "" or tutorial.how_text(l[0]).contains("unbound")):
				wrong += "%s %s %s: '%s' " % [s[0], s[1], l[0], need]
	hud.settings = keep
	Pad.using_pad = pad_was
	return "SAID" if wrong == "" else wrong


## Lean pumping test rider: press the wheel that's on a backside (way = -1: the one on a face).
func _pump_lean(t: float, way: float) -> float:
	if t < 2.5:
		return 0.0
	var flat := -bike.global_basis.z
	flat.y = 0.0
	flat = flat.normalized()
	var rear := (bike.contact_normal[0] as Vector3).dot(flat) * way
	var front := (bike.contact_normal[1] as Vector3).dot(flat) * way
	if absf(bike._lean_hold) > 0.4:
		return 0.0                    # a push is short: let go, then press again
	if front > 0.04 and bike.grounded[1]:
		return -1.0
	if rear > 0.04 and bike.grounded[0]:
		return 1.0
	return 0.0


## The cmp_ tests: one sample a tick of the bike and rider (world heights, pitch, leans).
func _measure_sample(t: float) -> void:
	var m: Array = _st.get("meas", [])
	var xf := bike.global_transform
	var bb := xf * Vector3(0.0, 0.0, 0.13)
	# (the drawn rider: what's seen next to the clips)
	# (the physics body: the drawn skeleton is only updated per drawn frame, few and far between
	# in a headless run; the neck and head sit on it at their drawn offsets)
	var rb = bike._rider_body
	var pel: Vector3 = rb.pos if rb.is_primed() else bb
	var sk: Array = bike.rider.seg["torso"]
	var neck: Vector3 = pel + rb.basis * ((sk[1] as Vector3) - (sk[0] as Vector3))
	var head: Vector3 = pel + rb.basis * ((bike.rider.seg["head"][0] as Vector3) - (sk[0] as Vector3))
	# body lean: how far the plane of the torso and the way the bike's going is tipped (a chest flat
	# over the bars, seen from behind, read as a huge lean)
	var fwd_flat := Vector3(-xf.basis.z.x, 0.0, -xf.basis.z.z).normalized()
	var side := (neck - pel).normalized().cross(fwd_flat)
	m.append({"t": t, "pitch": rad_to_deg(asin(clampf(-xf.basis.z.y, -1, 1))), "bb": bb.y, "pel": pel.y, "head": head.y,
		"limb": (xf.affine_inverse() * pel).y, "lean": rad_to_deg(bike.lean), "body_lean": rad_to_deg(asin(clampf(side.normalized().y, -1.0, 1.0))),
		"ground": bike.since_ground < 0.05})
	_st["meas"] = m


## What the cmp_ test measured, for the result line.
func _measure_report() -> String:
	var m: Array = _st.get("meas", [])
	if m.size() < 60:
		return "  MEASURE too_short"
	# heights with the slow trail shape taken out (each minus its own ~1 s average), so only the
	# bumps' up and down is left
	var cols := ["bb", "pel", "head"]
	var hp := {"bb": [], "pel": [], "head": []}
	var half := 60
	for i in m.size():
		var a := maxi(0, i - half)
		var b := mini(m.size() - 1, i + half)
		for c: String in cols:
			var sum := 0.0
			for j in range(a, b + 1):
				sum += float(m[j][c])
			(hp[c] as Array).append(float(m[i][c]) - sum / float(b - a + 1))
	var rms := {}
	for c: String in cols:
		var q := 0.0
		for v: float in hp[c]:
			q += v * v
		rms[c] = sqrt(q / float(m.size()))
	var pitches: Array = m.map(func(d: Dictionary) -> float: return float(d["pitch"]))
	var limbs: Array = m.map(func(d: Dictionary) -> float: return float(d["limb"]))
	pitches.sort()
	limbs.sort()
	var p5 := func(a: Array) -> float: return float(a[int(a.size() * 0.05)])
	var p95 := func(a: Array) -> float: return float(a[int(a.size() * 0.95)])
	var carving := m.filter(func(d: Dictionary) -> bool: return absf(float(d["lean"])) > 30.0 and bool(d["ground"]))
	var bl := 0.0
	var rl := 0.0
	for d: Dictionary in carving:
		bl += absf(float(d["lean"]))
		rl += absf(float(d["body_lean"]))
	var n := maxf(float(carving.size()), 1.0)
	return "  MEASURE pitch_range=%.1f hips_vs_bike=%.2f head_vs_bike=%.2f limb_range_cm=%.0f bike_lean=%.0f body_lean=%.0f" % [
		p95.call(pitches) - p5.call(pitches), float(rms["pel"]) / maxf(float(rms["bb"]), 1e-4), float(rms["head"]) / maxf(float(rms["bb"]), 1e-4),
		(p95.call(limbs) - p5.call(limbs)) * 100.0, bl / n, rl / n]


## Pump timing for the tuck tests, from the curve the bike rides over (m/s^2 up: + in a dip, - over
## a crest): `side` 1 pushes once the ground curves up under the bike and lets go once it curves
## away; -1 the wrong way round.
func _pump_press(side: float) -> bool:
	var curve := bike.angular_velocity.cross(bike.linear_velocity).dot(bike.global_basis.y) * side
	var pressing: bool = _st.get("pressing", false)
	if bike.since_ground > 0.05:
		pressing = false
	elif not pressing and curve > 0.8:
		pressing = true
	elif pressing and curve < -0.8:
		pressing = false
	_st["pressing"] = pressing
	return pressing


func _throw_up(t: float, up: float) -> void:
	if t >= 3.0 and not _st.get("thrown", false):
		_st["thrown"] = true
		bike.linear_velocity.y = up


var _bench_rows: Array = []
var _bench_last_us := 0
var _bench_paced := OS.get_cmdline_user_args().has("--bench-paced")


## -- --autotest <dir> --bench --terrain [--preset N] [--style N]: rides the course for 20 s
## with VSync and the FPS cap off and prints frame / CPU / GPU / physics times and draw counts.
## Add --bench-paced to keep the saved VSync and frame cap while measuring.
func _bench(delta: float) -> void:
	_auto_t += delta
	var t := _auto_t
	var vp := get_viewport().get_viewport_rid()
	# Graphics.apply restores the saved cap and VSync when settings change.
	if not _bench_paced:
		if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	if _bench_last_us == 0:
		print("PACING vsync=%d cap=%d scale=%.2f" % [DisplayServer.window_get_vsync_mode(), Engine.max_fps, get_viewport().scaling_3d_scale])
		RenderingServer.viewport_set_measure_render_time(vp, true)
		print("STARTUP first ride tick at %d ms after launch" % Time.get_ticks_msec())
		for what in _arg_after("--bench-off").split(",", false):
			_bench_toggle(what)
		_bench_last_us = Time.get_ticks_usec()
		_bench_on = true
		return
	bike.in_throttle = 1.0 if t > 0.3 else 0.0
	bike.in_steer = 0.0
	if bike.is_crashed and t > 1.0:
		reset_bike()
	if OS.get_cmdline_user_args().has("--bench-split"):
		_bench_split(t)
	if t > (70.0 if OS.get_cmdline_user_args().has("--bench-split") else 22.0) and not _bench_done:
		_bench_done = true
		_bench_report()


## --bench-off <what>: switch one GPU feature off to see what it costs (benchmarks only).
func _bench_toggle(what: String) -> void:
	var env: Environment = null
	var sun: DirectionalLight3D = null
	for c in get_children():
		if c is WorldEnvironment:
			env = (c as WorldEnvironment).environment
		elif c is DirectionalLight3D:
			sun = c
	match what:
		"ssao":
			env.ssao_enabled = false
		"shadows":
			sun.shadow_enabled = false
		"terrain_shadow":
			for mi in terrain.find_children("*", "GeometryInstance3D", true, false):
				(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		"terrain_detail":
			Graphics.realism = 0.0
			for mi in terrain.find_children("*", "MeshInstance3D", true, false):
				var m := (mi as MeshInstance3D).mesh.surface_get_material(0) if (mi as MeshInstance3D).mesh else null
				if m is ShaderMaterial:
					(m as ShaderMaterial).set_shader_parameter("realism", 0.0)
		"terrain_flat":
			var plain := StandardMaterial3D.new()
			plain.vertex_color_use_as_albedo = true
			for mi in terrain.find_children("*", "MeshInstance3D", true, false):
				if (mi as MeshInstance3D).mesh:
					(mi as MeshInstance3D).material_override = plain
		"atlas2k":
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
		"physics60":
			Engine.physics_ticks_per_second = 60
		"res":
			print("RES ", get_viewport().get_visible_rect().size)
		"msaa":
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
		"msaa_smaa":
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA
		"msaa_fxaa":
			get_viewport().msaa_3d = Viewport.MSAA_DISABLED
			get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
		"splits2":
			sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			sun.directional_shadow_split_1 = 0.12
		"shadow_hard":
			RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
		"fog":
			env.fog_enabled = false
		"scenery":
			for n in get_children():
				if n is TrailRocks or n is TrailGround or n is Undergrowth or n is MapScenery or n is TrailProps:
					(n as Node3D).hide()
		"bike":
			bike.hide()
		"bike_shadow":
			for mi in bike.find_children("*", "GeometryInstance3D", true, false):
				(mi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if what != "":
		print("BENCH-OFF ", what)


var _bench_on := false
var _bench_done := false


## One row per rendered frame (the driver above runs per physics tick).
func _bench_frame() -> void:
	var vp := get_viewport().get_viewport_rid()
	var now := Time.get_ticks_usec()
	if _auto_t > 2.0:      # skip the first seconds (shader compiles, streaming)
		_bench_rows.append([
			(now - _bench_last_us) / 1000.0,
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			RenderingServer.viewport_get_measured_render_time_cpu(vp),
			RenderingServer.viewport_get_measured_render_time_gpu(vp),
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)])
	if _auto_t > 2.0 and cam:
		# sampled here and now (the camera itself updates later in the frame)
		_bench_cam.append(bike.head_transform().origin if OS.get_cmdline_user_args().has("--bench-head")
			else bike.get_global_transform_interpolated().origin)
		_bench_fwd.append(-cam.global_transform.basis.z)
		_bench_dt.append((Engine.get_physics_frames() + Engine.get_physics_interpolation_fraction()) / float(Engine.physics_ticks_per_second))
	if _split_key != "":
		if not _split_acc.has(_split_key):
			_split_acc[_split_key] = [0.0, 0]
		_split_acc[_split_key][0] += (now - _bench_last_us) / 1000.0
		_split_acc[_split_key][1] += 1
	_bench_last_us = now


var _split_key := ""
var _bench_cam := PackedVector3Array()
var _bench_dt := PackedFloat64Array()
var _bench_fwd := PackedVector3Array()


func _bench_report() -> void:
	# triangles per top-level node, counting only meshes in view range of the camera
	var tri := {}
	var cp := cam.global_position if cam else Vector3.ZERO
	for gi in get_tree().root.find_children("*", "MeshInstance3D", true, false):
		var mi := gi as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var d := mi.global_transform * mi.get_aabb().get_center()
		var dist := d.distance_to(cp)
		if mi.visibility_range_end > 0.0 and dist > mi.visibility_range_end + mi.visibility_range_end_margin:
			continue
		if dist < mi.visibility_range_begin:
			continue
		var n := 0
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			var idx = arr[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		var top: Node = mi
		while top.get_parent() and top.get_parent() != self and top.get_parent() != get_tree().root:
			top = top.get_parent()
		var key: String = top.name + ((":" + (top.get_script() as Script).resource_path.get_file()) if top.get_script() else "")
		tri[key] = int(tri.get(key, 0)) + n
	var keys := tri.keys()
	keys.sort_custom(func(a, b) -> bool: return tri[a] > tri[b])
	var parts := {}
	for gi in bike.find_children("*", "MeshInstance3D", true, false):
		var mi := gi as MeshInstance3D
		if mi.mesh == null or not mi.is_visible_in_tree():
			continue
		var n := 0
		for si in mi.mesh.get_surface_count():
			var idx = mi.mesh.surface_get_arrays(si)[Mesh.ARRAY_INDEX]
			n += (idx.size() if idx != null else 0) / 3
		var lods := RenderingServer.mesh_get_surface(mi.mesh.get_rid(), 0).get("lods", []) as Array
		parts["%s (%s) lods=%d shadow=%d" % [mi.name, mi.get_parent().name, lods.size(), mi.cast_shadow]] = n
	var pk := parts.keys()
	pk.sort_custom(func(a, b) -> bool: return parts[a] > parts[b])
	print("BIKE PARTS:")
	for k in pk.slice(0, 16):
		print("  %-60s %7d" % [k, parts[k]])
	var pr: Dictionary = bike.get_script().get("prof") if bike.get_script().get("prof") != null else {}
	if pr.has("n"):
		print("BIKE PROF per tick: integrate_forces %.1f us, physics_process %.1f us; per frame _process %.1f us total %.0f ms" % [float(pr["if"]) / pr["n"], float(pr["pp"]) / pr["n"], float(pr["proc"]) / maxf(_bench_rows.size(), 1), pr["proc"] / 1000.0])
	print("PHYS active=%d pairs=%d islands=%d" % [Performance.get_monitor(Performance.PHYSICS_3D_ACTIVE_OBJECTS), Performance.get_monitor(Performance.PHYSICS_3D_COLLISION_PAIRS), Performance.get_monitor(Performance.PHYSICS_3D_ISLAND_COUNT)])
	var bodies := {}
	for b in get_tree().root.find_children("*", "CollisionObject3D", true, false):
		var co := b as CollisionObject3D
		var k := "%s %s" % [co.get_class(), "frozen" if (co is RigidBody3D and ((co as RigidBody3D).freeze or (co as RigidBody3D).sleeping)) else ""]
		bodies[k] = int(bodies.get(k, 0)) + 1
	print("BODIES ", bodies)
	var shapes := {}
	for c in get_tree().root.find_children("*", "CollisionShape3D", true, false):
		var cs := c as CollisionShape3D
		if cs.shape and not cs.disabled:
			var nm := cs.shape.get_class()
			var tris := 0
			if cs.shape is ConcavePolygonShape3D:
				tris = (cs.shape as ConcavePolygonShape3D).get_faces().size() / 3
			if not shapes.has(nm):
				shapes[nm] = [0, 0]
			shapes[nm][0] += 1
			shapes[nm][1] += tris
	print("SHAPES ", shapes)
	print("TRIS (in range, LOD0, before frustum culling):")
	for k in keys.slice(0, 14):
		print("  %-40s %9d" % [k, tri[k]])
	if true:
		var names := ["frame_ms", "process_ms", "physics_ms", "render_cpu_ms", "gpu_ms", "draw_calls", "triangles"]
		print("BENCH %d frames, renderer=%s style=%s" % [_bench_rows.size(), RenderingServer.get_current_rendering_method(), str(hud.settings.get("gfx_style"))])
		# camera judder: how far each frame's camera velocity departs from the average of the frames
		# either side (smooth motion -> near 0; 120 Hz steps at 300+ fps -> large)
		var jit := 0.0
		var nj := 0
		for i in range(2, _bench_cam.size()):     # _bench_dt holds simulation time here
			var d1 := _bench_dt[i - 1] - _bench_dt[i - 2]
			var d2 := _bench_dt[i] - _bench_dt[i - 1]
			if d1 < 0.0005 or d2 < 0.0005:
				continue
			var v1 := (_bench_cam[i - 1] - _bench_cam[i - 2]) / d1
			var v2 := (_bench_cam[i] - _bench_cam[i - 1]) / d2
			jit += (v2 - v1).length()
			nj += 1
		print("  camera judder (mean frame-to-frame velocity change): %.3f m/s" % (jit / maxf(nj, 1)))
		# view jitter: frame-to-frame change of the view's turn rate (deg/s), and its mean turn rate
		var rj := 0.0
		var rr := 0.0
		var nr := 0
		for i in range(2, _bench_fwd.size()):
			var d1 := _bench_dt[i - 1] - _bench_dt[i - 2]
			var d2 := _bench_dt[i] - _bench_dt[i - 1]
			if d1 < 0.0005 or d2 < 0.0005:
				continue
			var w1 := rad_to_deg(_bench_fwd[i - 2].angle_to(_bench_fwd[i - 1])) / d1
			var w2 := rad_to_deg(_bench_fwd[i - 1].angle_to(_bench_fwd[i])) / d2
			rj += absf(w2 - w1)
			rr += w2
			nr += 1
		print("  view jitter %.2f deg/s per frame, mean turn rate %.1f deg/s" % [rj / maxf(nr, 1), rr / maxf(nr, 1)])
		var hitches := _bench_rows.filter(func(r: Array) -> bool: return float(r[0]) > 25.0)
		print("  hitches >25 ms: %d  %s" % [hitches.size(), str(hitches.map(func(r: Array) -> int: return int(r[0])).slice(0, 12))])
		for k in names.size():
			var col: Array = _bench_rows.map(func(r: Array) -> float: return float(r[k]))
			col.sort()
			var avg: float = col.reduce(func(a: float, b: float) -> float: return a + b, 0.0) / maxf(col.size(), 1)
			if k == 0:
				var p99 := float(col[int(col.size() * 0.99)])
				print("  %.1f FPS, p99 %.2f ms, %.1f%% of frames over 25 ms" % [
					1000.0 / maxf(avg, 0.001), p99, 100.0 * hitches.size() / col.size()])
			print("  %-14s avg %10.2f   p95 %10.2f   max %10.2f" % [names[k], avg, col[int(col.size() * 0.95)], col[-1]])
		get_tree().quit()


var _split_groups: Array = []      # [script name, [nodes]]
var _split_i := -1
var _split_acc := {}                # name -> [sum ms, frames]


## Profiles which scripts' _process costs most: from 4 s on, each script's nodes stop
## processing for 0.5 s in turn and the process time saved is printed.
func _bench_split(t: float) -> void:
	if _split_groups.is_empty():
		var by := {}
		for n in get_tree().root.find_children("*", "", true, false):
			if n == self or not n.is_processing() or n.get_script() == null:
				continue
			var nm: String = (n.get_script() as Script).resource_path.get_file()
			if not by.has(nm):
				by[nm] = []
			by[nm].append(n)
		for k: String in by:
			_split_groups.append([k, by[k]])
		_split_acc["(base)"] = [0.0, 0]
	var slot := int(floor((t - 4.0) / 1.0))
	var idx := slot - 1 if slot >= 1 else -1     # slot 0 = baseline
	if t < 4.0 or slot > _split_groups.size() + 1:
		return
	if idx != _split_i:
		if _split_i >= 0 and _split_i < _split_groups.size():
			for n: Node in _split_groups[_split_i][1]:
				if is_instance_valid(n):
					n.set_process(true)
		_split_i = idx
		if _split_i >= 0 and _split_i < _split_groups.size():
			for n: Node in _split_groups[_split_i][1]:
				if is_instance_valid(n):
					n.set_process(false)
		_split_key = ""
		return      # skip the switching tick
	_split_key = "(base)" if idx < 0 or idx >= _split_groups.size() else _split_groups[idx][0]
	if slot == _split_groups.size() + 1 and not _split_acc.has("_printed"):
		_split_acc["_printed"] = true
		var base: float = _split_acc["(base)"][0] / maxf(_split_acc["(base)"][1], 1)
		_split_key = ""
		print("SPLIT base frame %.3f ms (CPU, headless)" % base)
		for g: Array in _split_groups:
			var a: Array = _split_acc.get(g[0], [0.0, 0])
			if a[1] > 0:
				print("  %-28s n=%3d  saves %7.3f ms" % [g[0], (g[1] as Array).size(), base - a[0] / a[1]])


## Visual check of the course and the trail builder (screenshots only).
func _tour(delta: float) -> void:
	_auto_t += delta
	var t := _auto_t
	var shots := [0.6, 2.5, 5.0, 8.0]
	if OS.get_cmdline_user_args().has("--replay-tour"):
		_replay_tour(t, delta)
		return
	if OS.get_cmdline_user_args().has("--build-start"):     # (the trails Forest and Badlands start with)
		if t > 1.0:
			(load("res://tools/%s_line.gd" % ("badlands" if terrain.style == Terrain.Style.BADLANDS else "forest")) as GDScript).call("run", self)
		return
	if OS.get_cmdline_user_args().has("--house"):
		(load("res://scripts/house_tour.gd") as GDScript).call("step", self, t, delta)
		return
	if OS.get_cmdline_user_args().has("--loading-shots"):
		preload("res://scripts/loading_shots_tour.gd").step(self, t, delta)
		return
	if OS.get_cmdline_user_args().has("--pose-tour"):
		preload("res://scripts/rider_pose_tour.gd").step(self, t, delta)
		return
	if OS.get_cmdline_user_args().has("--moto-tour"):
		(load("res://scripts/moto_tour.gd") as GDScript).call("step", self, t, delta)
		return
	if OS.get_cmdline_user_args().has("--replay-stress"):
		preload("res://scripts/replay_stress_tour.gd").step(self, t, delta)
		return
	if OS.get_cmdline_user_args().has("--editor-tour"):
		preload("res://scripts/replay_editor_tour.gd").step(self, t, delta)
		return
	if OS.get_cmdline_user_args().has("--look-tour"):
		preload("res://scripts/replay_look_tour.gd").step(self, t, delta)
		return
	if not build.active:
		bike.in_throttle = 1.0 if t > 0.3 and t < 9.0 else 0.0
		bike.in_steer = 0.0
	for s: float in shots:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/tour_%04.1f.png" % [_auto_dir, s])
	if t >= 9.0 and t - delta < 9.0:
		_enter_build()
		build._use_center = true
	if t > 9.5 and t < 11.5:
		# drag a dirt line across the screen centre with the trail tool
		build.select_tool(Terrain.Tool.TRAIL)
		build.radius = 3.0
		build.focus += Vector3(1, 0, 0) * delta * 6.0
		Input.action_press("build_apply")
	elif t > 11.5 and t < 12.5:
		build.select_tool(Terrain.Tool.RAISE)
		build.radius = 7.0
		Input.action_press("build_apply")
	else:
		Input.action_release("build_apply")
	if t >= 12.7 and t - delta < 12.7:
		# draft a gap jump (run-in, lip, landing) ahead of the camera to show the flight preview
		build.select_tool(Terrain.Tool.JUMP)
		build.clear_draft()
		build.set_field("run_in", 60.0)
		var f := -build.cam.global_basis.z
		f.y = 0.0
		f = f.normalized()
		for k: float in [-14.0, 0.0, 9.0]:
			var p := build.focus + f * k
			p.y = terrain.get_height(p.x, p.z)
			build._set_point(p)
		build._moving_point = false
	for s: float in [10.5, 12.6, 13.6]:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/tour_build_%04.1f.png" % [_auto_dir, s])
	if t > 14.0:
		Terrain.clear_saved_edits()
		get_tree().quit()


## Opens the community panel against the live server: shares an outfit and the map, lists
## them, fetches the outfit back by code. Prints the codes so they can be removed after.
## Rides two short runs, then opens the replay and drives its controls for screenshots.
func _replay_tour(t: float, delta: float) -> void:
	if not replay.active:
		bike.in_throttle = 1.0 if t > 0.3 else 0.0
		bike.in_steer = sin(t * 0.8) * 0.12
		replay.record(delta, ragdoll)
	if t >= 4.0 and t - delta < 4.0:
		reset_bike()
	var steps := {
		8.0: func() -> void:
			hud.hide()
			replay.open(ragdoll),
		9.0: func() -> void: replay._seek(1.0),
		9.5: func() -> void: replay._add_cut(),
		10.5: func() -> void: replay._rate_i = 1,
		11.5: func() -> void: replay._set_camera(3),
		12.5: func() -> void: replay._set_camera(4),
		13.5: func() -> void: replay._set_camera(5),
		15.0: func() -> void: replay._set_camera(6),
		16.0: func() -> void:
			replay._mark_slow(),
		16.6: func() -> void:
			replay._mark_slow()
			replay._mark_in(),
		17.0: func() -> void:
			replay._save_clip()
			replay._open_menu(),
		17.6: func() -> void: replay._show_saved(),
		18.2: func() -> void: replay.open_saved(RideReplay.list_saved()[0], ragdoll),
	}
	for k: float in steps:
		if t >= k and t - delta < k:
			steps[k].call()
	for s: float in [8.6, 10.0, 11.0, 12.0, 13.0, 14.8, 15.6, 16.8, 17.3, 17.9, 19.0]:
		if t >= s and t - delta < s:
			_save_shot.call_deferred("%s/rp_%04.1f.png" % [_auto_dir, s])
	if t > 19.3:
		get_tree().quit()


func _save_shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
