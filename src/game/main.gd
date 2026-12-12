extends Node3D
## The game's root node (src/game/main.tscn). Open main.tscn to see every part of the game as a
## node: sky and sun, weather, terrain, bike, camera, sound, HUD and menus, the Workshop editor,
## race mode and multiplayer.
##
## How startup works: every node in main.tscn starts with Process Mode = Disabled. _ready()
## below switches them on one at a time and calls each one's setup() (the terrain's is
## generate()), letting a frame draw between the slow steps so the loading bar moves. Things
## that only exist once the map is known (rocks, trees, tyre tracks) are made in code and put
## in the Scenery and Trails nodes. The order matters: later parts use earlier ones.
##
## After startup this script:
##   - reads the rider's input every physics tick (_read_ride_input) and hands it to the bike;
##   - handles crashes and resets (_on_crash, reset_bike);
##   - opens the menus, replays, the start wheel and the Workshop, and switches between them.
## Test runs (-- --autotest <dir> ...) are driven by src/debug/autotest.gd.

const RideAudio := preload("res://src/audio/ride_audio.gd")
const RideReplay := preload("res://src/replay/ride_replay.gd")

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun: DirectionalLight3D = $Sun
@onready var weather: Weather = $Weather
@onready var ambience: Ambience = $Ambience
@onready var terrain: Terrain = $Terrain
@onready var features: Node3D = $Features            ## Workshop-built jumps, structures and start flags
@onready var scenery: Node3D = $Scenery              ## rocks, props, trees, undergrowth (made in code)
@onready var bike: Bike = $Bike
@onready var trails: Node3D = $Trails                ## tyre tracks and carve ruts (made in code)
@onready var cam: ChaseCam = $ChaseCam
@onready var ride_audio: RideAudio = $RideAudio
@onready var hud: Hud = $Hud
@onready var community: Community = $Community
@onready var replay: RideReplay = $Replay
@onready var touch: TouchControls = $TouchControls
@onready var build: BuildMode = $Workshop
@onready var race: Race = $Race
@onready var net: Net = $Net
@onready var net_hud: NetHud = $NetHud

var ragdoll: Ragdoll           # the thrown rider after a crash (until reset)
var ruts: CarveRuts            # carve scars left in the ground
var canopy: CanopyLight
var start_wheel: StartWheel
var park: PhysicsPark          # Settings > Physics test park, built on first use
var autotest: Autotest         # only when started with test flags
var map_name := "Green Hills"

# where the next reset puts the bike (see reset_bike)
var _use_rollers := false              # the map's roller line instead of the trail start
var _editor_start: Dictionary = {}     # a start flag / Workshop test start: {spawn, velocity}
var _use_pad := false                  # tests: the flat test pad
var _test_pad := Transform3D()

var _touch_was_visible := false
var _editor_touch_visible := false
var _pre_build := Transform3D()        # where the bike was when the Workshop opened
var _slide_rumble_t := 0.0
var _web := OS.has_feature("web")
var _auto := false                     # an automated test run

# startup
var _loader: LoadingScreen
var _was_paused := false
var _mark_ms := 0


# =================================================================================  startup

func _ready() -> void:
	var render_job := _arg_after("--render-replay")    # a desktop replay video render (RideReplay)
	if render_job == "" and Updater.boot(get_tree()):
		process_mode = Node.PROCESS_MODE_DISABLED     # restarting into a downloaded update
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	var joining := Net.pending_join != ""     # Join on a friend downloaded their map: ride straight in
	if _web:
		# MSAA, LOD, shadows and view distance come from the Graphics settings (Graphics.apply)
		Engine.max_physics_steps_per_frame = 4
	var args := OS.get_cmdline_user_args()
	var auto_dir := _read_test_flags(args)
	_mark("engine + autoloads")
	if not _auto and render_job == "":
		_show_loading_screen()

	await _load_step("Setting up the sky", 0.02)
	_setup_env()
	_mark("env")
	CoEdit.recover_backup()        # a co-editing session's leftover backup of your own map
	await _build_terrain()
	await _build_scenery()
	await _load_step("Building the bike", 0.68)
	_setup_bike()
	_setup_camera()
	await _load_step("Loading sounds", 0.86)
	_setup_audio()
	await _load_step("Setting up menus", 0.90)
	_setup_hud()
	_setup_community()
	_setup_replay()
	_switch_on(touch)
	touch.setup()
	_setup_workshop()
	_setup_race()
	await _load_step("Connecting", 0.95)
	_setup_online()
	_connect_workshop(render_job)
	_setup_start_wheel()
	if _auto or args.has("--rider-shots"):
		autotest = Autotest.new(self, auto_dir)
		add_child(autotest)
		if _auto and not args.has("--terrain"):
			autotest.make_test_pad()
	hud.settings_changed.connect(_apply_settings)
	_apply_command_line(args)
	if _web:
		get_viewport().size_changed.connect(_apply_web_resolution)

	await _load_step("Applying settings", 0.98)
	_apply_settings()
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
		autotest.rider_shots()
	if render_job != "":
		_render_replay(render_job)
	elif CoEdit.instance.resume and not _auto:
		# back from loading a co-editing session's map: straight into the Workshop
		CoEdit.instance.resume = false
		_start_ride(false)
		_enter_build_at(CoEdit.instance.resume_at, CoEdit.instance.resume_dir)
	elif joining and not _auto:
		_start_ride(false)
	elif not _auto:
		_show_main_menu()


## -- --autotest <dir>: a test run. Returns the folder for its results ("" if not testing).
func _read_test_flags(args: PackedStringArray) -> String:
	var ai := args.find("--autotest")
	if ai < 0:
		return ""
	_auto = true
	# fast-forward: run K physics ticks per real frame while each tick stays 1/120 s, so the
	# physics is identical to the game, just simulated faster (not for screenshots)
	if not args.has("--tour") and not args.has("--realtime") and not args.has("--bench"):
		var k := 8
		Engine.physics_ticks_per_second = 120 * k
		Engine.time_scale = float(k)
		Engine.max_physics_steps_per_frame = 16 * k
	return args[ai + 1] if args.size() > ai + 1 else "user://"


## The world is built a step at a time with a frame drawn in between; nothing rides or reads
## input until it's done.
func _show_loading_screen() -> void:
	_loader = LoadingScreen.new(Terrain.STYLE_NAMES[clampi(Terrain.saved_style(), 0, Terrain.STYLE_NAMES.size() - 1)])
	get_tree().root.add_child.call_deferred(_loader)
	_was_paused = get_tree().paused
	get_tree().paused = true
	_set_main_processing(false)


## The sky, ambient light and sun start as set on the WorldEnvironment and Sun nodes in
## main.tscn (what the editor shows). Weather then takes them over: it swaps in its own
## animated sky and moves the sun with the time of day (src/world/weather/weather.gd).
func _setup_env() -> void:
	_switch_on(weather)
	ambience.weather = weather
	_switch_on(ambience)
	ambience.setup()
	weather.setup(world_env.environment, sun)
	if canopy:
		canopy.weather = weather


func _build_terrain() -> void:
	_switch_on(terrain, Node.PROCESS_MODE_PAUSABLE)
	await _load_step("Shaping the terrain", 0.06)
	var t0 := Time.get_ticks_msec()
	terrain.generate(terrain.world_seed)
	map_name = terrain.map_title()
	Weather.map_mood = terrain.style        # 0 Green Hills, 1 Ridgelands, 2 Badlands, 3 Forest
	print("terrain generated in %d ms" % (Time.get_ticks_msec() - t0))
	_mark("terrain add")


## Workshop features, then the scenery made from the map (each its own loading step).
func _build_scenery() -> void:
	await _load_step("Placing jumps and features", 0.30)
	features.terrain = terrain
	_switch_on(features)
	features.setup()
	_mark("features")
	await _load_step("Placing rocks", 0.34)
	scenery.add_child(TrailRocks.create(terrain))
	_mark("rocks")
	await _load_step("Dressing the trails", 0.40)
	scenery.add_child(TrailProps.create(terrain))
	_mark("props")
	await _load_step("Laying the dirt", 0.46)
	var trail_ground := TrailGround.create(terrain)   # sandy jump sections, scrub + pines
	scenery.add_child(trail_ground)
	_mark("trail_ground")
	await _load_step("Growing the undergrowth", 0.52)
	scenery.add_child(Undergrowth.create(terrain))              # ferns / bushes beside the trails
	_mark("undergrowth")
	await _load_step("Planting trees", 0.58)
	var map_scenery := MapScenery.create(terrain)          # Forest trees + lake / Badlands junipers, vista ring
	scenery.add_child(map_scenery)
	_mark("scenery")
	await _load_step("Lighting the forest", 0.64)
	canopy = CanopyLight.create(terrain, weather, trail_ground)   # dappled light under trees
	canopy.scenery = map_scenery
	scenery.add_child(canopy)
	_mark("canopy")


func _setup_bike() -> void:
	bike.terrain = terrain
	_switch_on(bike, Node.PROCESS_MODE_PAUSABLE)
	bike.setup()
	_mark("bike")
	trails.add_child(TireTracks.new(bike))
	ruts = CarveRuts.new(bike, map_name)
	trails.add_child(ruts)
	bike.crashed.connect(_on_crash)
	bike.crashed.connect(func(_r: String) -> void: _rumble(0.6, 1.0, 0.45))
	bike.landed.connect(func(load: float) -> void:
		var k := smoothstep(1.0, 9.0, load)
		if k > 0.05:
			_rumble(0.25 + 0.5 * k, 0.9 * k, 0.12 + 0.18 * k))
	weather.attach_flashlight(bike)


func _setup_camera() -> void:
	cam.bike = bike
	cam.terrain = terrain
	_switch_on(cam, Node.PROCESS_MODE_PAUSABLE)
	cam.setup()
	cam.make_current()


func _setup_audio() -> void:
	ride_audio.bike = bike
	ride_audio.terrain = terrain
	_switch_on(ride_audio)
	ride_audio.setup()
	_mark("audio")


## The HUD and its menus (pause menu, main menu, settings): their buttons call back in here.
func _setup_hud() -> void:
	hud.map_name = map_name
	_switch_on(hud)
	hud.setup()
	_mark("hud")
	hud.bike = bike
	hud.reset_requested.connect(reset_bike)
	bike.landed.connect(hud.show_landing)
	hud.replay_requested.connect(_watch_replay)
	hud.route_requested.connect(_switch_route)
	hud.editor_requested.connect(_open_editor_from_pause)
	hud.ride_requested.connect(_start_ride)
	hud.main_menu_requested.connect(_show_main_menu)
	hud.park_requested.connect(_start_park)


## Community: shared maps, leaderboards, friends.
func _setup_community() -> void:
	replay.bike = bike
	replay.terrain = terrain
	replay.audio = ride_audio
	replay.map_name = map_name
	community.terrain = terrain
	_switch_on(community)
	community.setup()
	community.map_loading.connect(func() -> void:
		get_tree().paused = false
		get_tree().reload_current_scene())
	community.closed.connect(func() -> void:
		race.refresh()      # a share or download can change which leaderboard this map has
		net.refresh_map()   # sharing it makes it joinable by its id
		hud.show()
		hud.refresh_profile()
		touch.visible = _touch_was_visible)
	hud.community_requested.connect(func(section: String) -> void:
		if build.active or community.visible:
			return
		_touch_was_visible = touch.visible
		touch.hide()
		hud.hide()
		community.current_map_key = str(net.map.get("key", ""))
		community.current_map_name = str(net.map.get("name", ""))
		community.net = net
		community.open(section))


func _setup_replay() -> void:
	_switch_on(replay)
	replay.setup()
	_mark("replay")
	replay.closed.connect(_return_from_replay)
	replay.edit_requested.connect(_edit_replay_location)


func _setup_workshop() -> void:
	build.terrain = terrain
	build.features = features
	_switch_on(build)
	build.setup()
	_mark("build")


func _setup_race() -> void:
	_switch_on(race)
	race.setup(terrain, bike, hud)
	_mark("race")
	hud.leaderboard_requested.connect(race.open_leaderboard)
	hud.race_requested.connect(_set_race_mode)


## Multiplayer: other riders on the same map, chat.
func _setup_online() -> void:
	net.bike = bike
	net.terrain = terrain
	_switch_on(net)
	net.setup()
	net_hud.net = net
	net_hud.hud = hud
	_switch_on(net_hud)
	net_hud.setup()
	_mark("net")
	hud.look_changed.connect(net.look_changed)
	community.join_requested.connect(func(rider: String) -> void:
		if rider != "":
			net.join(rider)
		if hud.is_main_menu_open():
			hud.leave_main_menu()
			_start_ride(false))


## Workshop exits and test rides, the updater, and co-editing sessions.
func _connect_workshop(render_job: String) -> void:
	build.exited.connect(_on_build_exited)
	if render_job == "":
		add_child(Updater.new())              # desktop auto-update (Settings > Auto-update)
	var co := CoEdit.ensure(get_tree())       # Workshop co-editing (lives across scene reloads)
	co.attach(terrain, build)
	build.test_requested.connect(_start_editor_test)
	# riding in a build session: one shared room for the session (Race.map_identity)
	var co_was := [co.ride_key()]
	co.changed.connect(func() -> void:
		if co.ride_key() != co_was[0]:
			co_was[0] = co.ride_key()
			net.refresh_map())


func _setup_start_wheel() -> void:
	start_wheel = StartWheel.new()
	hud.add_child(start_wheel)
	start_wheel.picked.connect(_on_start_picked)
	build.start_wheel_requested.connect(func() -> void: _open_start_wheel(false))
	_mark("start wheel")


## Command-line overrides for screenshots, benchmarks and comparisons, e.g.
##   -- --weather storm --time 18 --cam 2 --head 1 --preset 3 --style 1
func _apply_command_line(args: PackedStringArray) -> void:
	var wa := args.find("--weather")              # weather preset by name
	if wa >= 0 and args.size() > wa + 1:
		var names := Weather.PRESETS.map(func(n: String) -> String: return n.to_lower().replace(" ", "_"))
		var wi: int = names.find(args[wa + 1].to_lower())
		if wi >= 0:
			Weather.use_preset(hud.settings, wi)
	var ca := args.find("--cam")
	if ca >= 0 and args.size() > ca + 1:
		hud.settings["cam_mode"] = int(args[ca + 1])
	var hl := args.find("--head")         # helmet cam head movement 0-2
	if hl >= 0 and args.size() > hl + 1:
		hud.settings["head_look"] = int(args[hl + 1])
	var pa := args.find("--preset")       # graphics quality preset 0-3
	if pa >= 0 and args.size() > pa + 1:
		Graphics.use_preset(hud.settings, int(args[pa + 1]))
	var sa := args.find("--style")        # 0 Classic, 1 Realistic
	if sa >= 0 and args.size() > sa + 1:
		hud.settings["gfx_style"] = int(args[sa + 1])
	var ta := args.find("--time")         # hour of the day
	if ta >= 0 and args.size() > ta + 1:
		hud.settings["w_time"] = float(args[ta + 1])


## Every node in main.tscn starts Disabled so nothing runs before it is set up; this turns one
## on (Inherit = runs whenever Main runs; Pausable = stops while the game is paused).
func _switch_on(node: Node, mode := Node.PROCESS_MODE_INHERIT) -> void:
	node.process_mode = mode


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
		Graphics.use_preset(s, Graphics.PRESETS.size() - 1)
	s["gfx_vsync"] = false
	s["gfx_fps"] = 0
	var cull: Array[Node] = [features]
	Graphics.apply(self, s, cam, terrain, cull, false)
	weather.apply(hud.settings)
	bike.set_contact_shadow(not Graphics.shadows_on(s))
	if ultra:
		RenderingServer.directional_shadow_atlas_set_size(8192, true)   # crisper sun shadows at 4K
	get_tree().paused = true                   # like watching a replay from the pause menu
	replay.render_job(job)


# =================================================================================  every tick

func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	if build.active and not _auto:
		return
	if _auto:
		autotest.drive(delta)
	else:
		hud.update_run(delta)
		replay.record(delta, ragdoll)
		var tracing := _tracing()
		if tracing:
			build.tracer.record(bike, delta)
		if tracing != hud.tracing:
			hud.tracing = tracing
			hud._build_hints()
		race.show_ghost = bool(hud.settings.get("ghost", true))
		race.tick(delta)
		_read_ride_input()
		_rumble_ride(delta)
	if bike.global_position.y < (-460.0 if _use_pad else -120.0):
		reset_bike()       # fell off the world


## Hands the player's input to the bike (its in_* fields). The actions (throttle, pop, ...) and
## their keys / buttons are in Project Settings > Input Map.
func _read_ride_input() -> void:
	if net_hud.typing:
		# typing a chat message: the keys are for the text box
		bike.in_throttle = 0.0
		bike.in_brake = 0.0
		bike.in_steer = 0.0
		bike.in_pitch = 0.0
		bike.in_rear_whip = 0.0
		bike.in_whip = 0.0
		bike.in_pop = false
		bike.in_tailwhip = false
		return
	var inv := -1.0 if hud.settings["invert_lean"] else 1.0
	bike.in_throttle = Input.get_action_strength("throttle")
	bike.in_brake = Input.get_action_strength("brake")
	bike.in_steer = Input.get_axis("steer_left", "steer_right")
	bike.in_pitch = Input.get_axis("lean_forward", "lean_back") * inv
	bike.in_rear_whip = Input.get_axis("whip_left", "whip_right") if bike.beta_whip else 0.0
	var standard_whip := 0.0 if bike.beta_whip else Input.get_axis("whip_left", "whip_right")
	var extra_whip := Input.get_axis("whip_q", "whip_e") if hud.settings["qe_whips"] else 0.0
	bike.in_whip = clampf(standard_whip + extra_whip, -1.0, 1.0)
	bike.in_pop = Input.is_action_pressed("pop")
	bike.in_tailwhip = Input.is_action_pressed("tailwhip")


## Multiplayer is on while you're out riding: not on the main menu (or the Garage behind it),
## in the Workshop or watching a replay. The pause menu and Community keep you connected.
func _process(_delta: float) -> void:
	if autotest:
		autotest.bench_frame()
	if net:
		var riding := not hud.is_main_menu_open() and not build.active and not replay.active
		net.want = riding and (not _auto or OS.get_cmdline_user_args().has("--online"))


# =================================================================================  input
# The actions (throttle, brake, pop, ...) are in Project Settings > Input Map.

## Controller vibration (Settings > Controller vibration): every connected pad.
func _rumble(weak: float, strong: float, duration: float) -> void:
	if not bool(hud.settings.get("vibration", true)) or _auto:
		return
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, clampf(weak, 0.0, 1.0), clampf(strong, 0.0, 1.0), duration)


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


func _unhandled_input(event: InputEvent) -> void:
	if _auto:
		return
	if community.visible:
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
	if event.is_action_pressed("camera_cycle") and not build.active and not hud.is_menu_open():
		var next := (cam.mode + 1) % ChaseCam.Mode.size()
		hud.settings["cam_mode"] = next
		cam.set_mode(next)
		cam.show_mode_name()
		hud.sync_camera_view()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("build_toggle") and not hud.is_menu_open():
		if build.active:
			build.exit()
		else:
			_enter_build()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("menu") and not build.active:
		_sync_race_menu()
		hud.set_replay_available(replay.has_clip() and not build.active)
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
		reset_bike()


# =================================================================================  start flags and routes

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


func _open_start_wheel(hold: bool) -> void:
	if start_wheel.is_open():
		return
	start_wheel.open(_start_entries(), hold)


func _on_start_picked(e: Dictionary) -> void:
	var kind := str(e.get("kind", ""))
	if build.active:
		if kind == "flag":
			build.ride_from(e["start"])          # leaves the Workshop and rides from the flag
		else:
			build.exit()
			_ride_route(kind == "rollers")
		return
	if kind == "flag":
		race.leave()
		_use_rollers = false
		_use_pad = false
		var sx: Transform3D = e["xf"]
		_editor_start = {"spawn": sx, "velocity": -sx.basis.z * float(e.get("speed", 0.0))}
		reset_bike()                            # R keeps restarting from this flag
	else:
		_ride_route(kind == "rollers")


func _ride_route(rollers: bool) -> void:
	race.leave()
	_use_pad = false
	_use_rollers = rollers and terrain.has_roller_line
	_editor_start.clear()
	reset_bike()


# =================================================================================  settings

## Settings menu values -> camera, sound, bike feel, graphics. Runs at startup and on every change.
func _apply_settings() -> void:
	var s := hud.settings
	if _web:
		_apply_web_resolution()
	cam.distance = s["cam_distance"]
	cam.height = s["cam_height"]
	cam.base_fov = s["fov"]
	cam.ride_motion = s["ride_motion"]
	HeadCam.fisheye = float(s.get("fisheye", HeadCam.FISHEYE))
	HeadCam.look_mode = int(s.get("head_look", 1))
	Bike.TireDust.roost_enabled = bool(s.get("dust_roost", true))
	if int(s.get("cam_mode", 0)) != cam.mode:
		cam.set_mode(int(s.get("cam_mode", 0)))
	ride_audio.volume = s["ride_volume"]
	if ambience:
		ambience.volume = float(s.get("amb_volume", 0.7))
	bike.steer_sensitivity = s["steer_sens"]
	bike.whip_strength = s["whip_strength"]
	bike.pop_strength = s["pop_strength"]
	# front / rear air controls: out of beta, on by default (new key, so old "off" saves switch on too)
	bike.beta_whip = bool(s.get("air_controls", true)) and not _auto
	if net:
		net.enabled = bool(s.get("online", true))
		net.show_riders = bool(s.get("show_riders", true))
	build.apply_camera_settings(s)
	_apply_graphics()


func _apply_graphics() -> void:
	var cull: Array[Node] = [features]
	Graphics.apply(self, hud.settings, cam, terrain, cull, _web)
	weather.apply(hud.settings)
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


# =================================================================================  crash and reset

func _on_crash(reason: String) -> void:
	hud.show_crash(reason + "  -  Y / R to reset")
	ragdoll = Ragdoll.new()
	ragdoll.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(ragdoll)
	ragdoll.build(bike.rider, bike.linear_velocity, bike.angular_velocity, bike.global_transform * Bike.RIDER_COM)
	cam.crash_focus = ragdoll.bodies.get("torso")      # the camera follows the rider, not the bike
	if _auto:
		autotest.on_crash()


func reset_bike() -> void:
	if ragdoll:
		ragdoll.queue_free()
		ragdoll = null
	cam.crash_focus = null
	var spawn := terrain.roller_spawn_transform() if _use_rollers else terrain.spawn_transform()
	if _use_pad:
		bike.reset_to(_test_pad)
	elif race != null and race.active:
		bike.reset_to(race.spawn())
	elif not _editor_start.is_empty():
		bike.reset_to(_editor_start.spawn, _editor_start.velocity)
		if build.trace_on:
			build.tracer.begin_attempt()      # each restart is a new traced attempt
	else:
		bike.reset_to(spawn)
	if race:
		race.on_reset()
	ride_audio.reset()
	replay.clear()
	hud.reset_run()
	hud.show_crash("")
	cam.snap()


# =================================================================================  menus and replays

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
	cam.make_current()
	hud.show()
	touch.visible = _touch_was_visible
	hud.focus_replay()


# =================================================================================  Workshop (trail editor)

func _enter_build() -> void:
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
	_editor_start = {"spawn": spawn, "velocity": -spawn.basis.z * speed}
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
	build._message = "Kept this line: %s · test again to compare, Clear line to remove it." % build.tracer.kept_info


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
	_editor_start = {"spawn": start["xf"], "velocity": start["vel"]}
	reset_bike()
