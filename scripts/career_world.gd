class_name CareerWorld
extends Node3D
## Career mode's world (career/PLAN.md, track B): what's on the Pit and what happens to it. It never
## knows which beat the story is on. It raises events (the `event` signal, and Career.event when the
## career layer is there) and shows the state it's given (apply).
##
## Main adds it when Terrain.career_map is set. enter() / leave() switch the career map on and off
## (reload the scene afterwards); career maps are never written to the player's own map save.

signal event(what: String, data: Dictionary)

const WHEEL_BACK := 0.6            # m: the rear axle behind the bike's centre
const BENT := 0.3                  # how bent two broken spokes leave the back wheel (1 = it folds)
const TAIL := 0.42                 # rad the nose rides high after the lip gives (it lands on the back wheel)
const SLUMP := 0.24                # m the wet lip sinks under the tyre
const SLUMP_R := 2.0               # m: how far from the tyre it still gives

var main: Node
var bike: Bike
var terrain: Terrain
## lip: "wet" | "dry" | "rutted" | "rebuilt"; rope: the step-down is roped off; wheel: 0 true .. 1 folded
var state := {"lip": "wet", "rope": false, "wheel": 0.0}

var _lip_cells := {}               # cell -> its height as built
var _wet: MeshInstance3D
var _rope: Node3D
var _tick: AudioStreamPlayer3D
var _thud: AudioStreamPlayer3D
var _slump_t := -1.0               # s until the lip's ground gives (once the bike is off it)
var _slump_lat := 0.0
var _pending := {}                 # the jump the bike is in the air over
var _cleared: Array = []
const SETTLED := 0.18              # s with a wheel down: that's a landing, not a brush of the ground
var _left_s := -INF                # m along the line (and across it) where the wheels were last down
var _left_lat := 0.0
var _touch_s := -INF               # the furthest it touched down on this flight, and whether it came in square
var _touch_clean := false
var _air_t := 0.0                  # s off the ground on this flight
var _down_t := 0.0                 # s back on it
var _s_was := INF
var _judged := ""                  # the last jump that's been counted or missed
var _line_done := false            # said once a run
var _run_on := ""                  # the line this run's on
var _off_t := 0.0                  # s off either line
var _gave := false                 # the wet lip gave way under this jump
var _spin_was := 0.0
var _at_top := true
var _lip_seen := false
var _line := ""                    # the line you're on: "pit_line" | "unit9"
var foot: CareerFoot
var route: CareerRoute
var town: Node3D
var shop: Node3D
var people: Node3D
var cast: Node3D                   # CareerCast: chapter 2's people
var dig: CareerDig
var clip: CareerClip
var _film_t := 0.0                 # s he keeps filming after the line's cleared
var _hush := -1.0                  # s into the brook gap's silence
var _bus_db := 0.0
var _hush_for := 1.0
var _brush: Node3D                 # what lies across the way to Unit Nine until Evan points it out
var _story: Node                   # CareerStory, for what it's waiting for (the way marker)
var _phone: Node
var _talk: Node
var _poll := 0.0
var _busy := false                 # fading to another time of day
var _moving := false               # that fade hasn't put you where you'll be yet
var hopped := ""                   # the long bit of this way that's been skipped ("home", "woods", "rim")
var _beat_was := 0
var home: Node3D
var parts: Node3D                  # buying parts at Evan's (career_parts_shop.gd)
var _when := []                    # [day, evening] shown now
var _when_dirty := false
var _card_day := ""                # the last day the black between times of day has named
var _fade: ColorRect
var _clock: Label


static func enter(map := "pit") -> void:
	Terrain.career_map = map


static func leave() -> void:
	Terrain.career_map = ""


func _init(m: Node = null) -> void:
	main = m
	name = "CareerWorld"
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _ready() -> void:
	bike = main.bike
	terrain = main.terrain
	add_child(CareerPitScenery.create(terrain))
	add_child(CareerLandProps.create(terrain))
	add_child(CareerTrees.create(terrain))
	foot = CareerFoot.new(main)
	add_child(foot)
	foot.used.connect(func(what: String) -> void: _raise("used", {"thing": what}))
	route = CareerRoute.new(main)
	add_child(route)
	_build_fade()
	# the buildings and the people (career_town.gd ...: they may not be written yet)
	town = _part("res://scripts/career_town.gd")
	shop = _part("res://scripts/career_shop.gd")
	home = _part("res://scripts/career_home.gd")
	people = _part("res://scripts/career_people.gd")
	_part("res://scripts/career_strangers.gd")
	cast = _part("res://scripts/career_cast.gd")
	parts = _part("res://scripts/career_parts_shop.gd")
	_part("res://scripts/career_pack.gd")          # what's in your pack, and fixing the bike with it out there
	_part("res://scripts/career_shrine.gd")        # (out where nobody goes)
	dig = CareerDig.new(self)
	add_child(dig)
	clip = CareerClip.new(self)
	add_child(clip)
	if OS.get_cmdline_user_args().has("--career-shots"):
		var shots := CareerShots.new()
		shots.main = main
		add_child(shots)
	if CareerPoses.wanted():
		var poses := CareerPoses.new()
		poses.main = main
		add_child(poses)
	_tick = _player(_click(0.035, 2600.0, 0.35), -9.0)
	_thud = _player(_squelch(), -2.0)
	bike.landed.connect(_on_landed)
	bike.crashed.connect(func(_r: String) -> void: _came_off())
	var j := CareerPit.jump("pit_stepdown")
	for r in range(-3, 2):
		for c in range(-4, 5):
			var idx := _cell(CareerPit.at(float(j["lip"]) + r, float(c)))
			_lip_cells[idx] = terrain.heights[idx]
	_show_ground()
	_show_rope()
	_damage_on.call_deferred()


func _part(path: String) -> Node3D:
	if not ResourceLoader.exists(path):
		return null
	var n: Node3D = load(path).create(self)
	if n and n.get_parent() == null:
		add_child(n)
	return n


## Is the story waiting for this event?
func _waits(what: String) -> bool:
	if _story == null:
		return false
	if what == "line_cleared" and _story.get("line_next") != "":      # (he's still talking, but it counts)
		return true
	var w: Array = _story.get("waiting_for")
	return not w.is_empty() and str(w[0]) == what


func waits_for(what: String) -> bool:
	return _waits(what)


## The thing, place or line the story's waiting for ("" = nothing).
func waits_what() -> String:
	if _story == null:
		return ""
	var w: Array = _story.get("waiting_for")
	if w.is_empty():
		return ""
	var d: Dictionary = w[1]
	return str(d.get("thing", d.get("place", d.get("id", ""))))


## Lucas's camera is running: you're about to ride the line for it, or you've just done it.
func _filming() -> bool:
	return _film_t > 0.0 or _waits("line_cleared")


## Something the script has happen between lines. Returns when the next line may be said.
func scene(what: String) -> void:
	var p := people as CareerPeople
	match what:
		"wheel":                               # "Evan rebuilds the wheel while they wait."
			await _fade_to("8:31", 1.6)
		"slide_shovel":
			if p:
				p.slide_shovel()
				await get_tree().create_timer(3.1).timeout
		"evan_comes":                          # down the trail, a boot on the lip, a nod
			var t := 0.0
			while p and not p.evan_ready() and t < 26.0:
				await get_tree().process_frame
				t += get_process_delta_time()
			await get_tree().create_timer(0.9).timeout
		"point":
			if p:
				p.point()
		"watch":                               # the clip, sound off, twice
			if p:
				await get_tree().create_timer(1.0).timeout
				p.evan_watches(true)
				await get_tree().create_timer(8.6).timeout
		"watched":
			if p:
				p.evan_watches(false)
		"bell_wind":
			if shop:
				(shop as CareerShop).ring_bell(0.22)
		"dog":
			var d := _player(_bark(), -4.0)
			d.unit_size = 30.0
			d.global_position = where() + Vector3(60, 12, -45)
			for k in 3:
				d.play()
				await get_tree().create_timer(0.55 + 0.35 * (k % 2)).timeout
			d.queue_free()


static func _bark() -> AudioStreamWAV:
	var f := PackedFloat32Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var ph := 0.0
	var lp := 0.0
	for i in 9000:
		var t := i / 32000.0
		ph += (430.0 - 900.0 * absf(t - 0.05)) / 32000.0
		var v := (fposmod(ph, 1.0) * 2.0 - 1.0) * 0.7 + rng.randf_range(-0.6, 0.6)
		lp = lerpf(lp, v, 0.22)
		f.append(lp * minf(t / 0.012, 1.0) * exp(-t * 15.0) * 0.9)
	return _wav(f)


## Black, the clock, and back: time passes and you're still where you were.
func _fade_to(clock: String, secs: float) -> void:
	_busy = true
	foot.locked = true
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", 1.0, 0.6)
	await tw.finished
	_clock.text = clock
	await get_tree().create_timer(secs).timeout
	_clock.text = ""
	_busy = false
	foot.locked = false
	tw = create_tween()
	tw.tween_property(_fade, "modulate:a", 0.0, 0.7)


## Slash and cane dragged across the start of the way to Unit Nine (gone once Evan's pointed at it).
func _show_brush() -> void:
	var want: bool = Career.running() and Career.instance.chapter == 1 and Career.instance.beat < 5
	if want == (_brush != null):
		return
	if not want:
		_brush.queue_free()
		_brush = null
		return
	_brush = Node3D.new()
	add_child(_brush)
	var pts := CareerMap.line(CareerLand.rim())
	var k := mini(26, pts.size() - 2)
	var f := (pts[k + 1] - pts[k - 1]) * Vector3(1, 0, 1)
	f = f.normalized()
	var r := Vector3(-f.z, 0, f.x)
	var g := TrailRocks.Geo.new()
	g.collide = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 44
	for n in 46:
		var a := pts[k] + r * rng.randf_range(-3.2, 3.2) + f * rng.randf_range(-0.9, 0.9)
		a.y = terrain.get_height(a.x, a.z) + rng.randf_range(0.0, 0.9)
		var d := (r * rng.randf_range(-1.0, 1.0) + f * rng.randf_range(-0.5, 0.5) + Vector3.UP * rng.randf_range(-0.25, 0.35)).normalized()
		var l := rng.randf_range(0.9, 2.8)
		var rad := rng.randf_range(0.012, 0.05) if n > 6 else rng.randf_range(0.08, 0.13)
		CareerPitScenery.limb(g, a - d * l * 0.5, a + d * l * 0.5, rad, rad * 0.6, CareerPitScenery._bark(rng), Color(0.55, 0.47, 0.36) if n <= 6 else Color(0, 0, 0, 0))
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(CareerPitScenery.material())
	_brush.add_child(mi)
	var body := StaticBody3D.new()
	body.collision_layer = 1
	_brush.add_child(body)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(7.0, 1.9, 1.7)
	cs.shape = bs
	cs.transform = Transform3D(Basis.looking_at(f), Vector3(pts[k].x, terrain.get_height(pts[k].x, pts[k].z) + 0.5, pts[k].z))
	body.add_child(cs)


## "The sound drops out for a second. Then Lucas, screaming behind the camera."
func _brook_air(delta: float) -> void:
	var over: bool = _line == "unit9" and str(_pending.get("id", "")) == "unit9_brook" and bike.since_ground > 0.18
	if over and _hush < 0.0:
		_hush = 0.0
		_bus_db = AudioServer.get_bus_volume_db(0)
	if _hush < 0.0:
		return
	_hush += delta
	var k := smoothstep(0.0, 0.10, _hush) * (1.0 - smoothstep(_hush_for, _hush_for + 0.25, _hush))
	AudioServer.set_bus_volume_db(0, _bus_db - 46.0 * k)
	if _hush > _hush_for + 0.3 and not over:
		AudioServer.set_bus_volume_db(0, _bus_db)
		_hush = -1.0
		_hush_for = 1.0


## The same drop, when the story asks for it (it may already be on: you were over the brook).
func hush(secs: float) -> void:
	if _hush < 0.0:
		_hush = 0.0
		_bus_db = AudioServer.get_bus_volume_db(0)
	_hush_for = _hush + secs


func _exit_tree() -> void:
	if _hush >= 0.0:
		AudioServer.set_bus_volume_db(0, _bus_db)


## Something to walk up to and use: {at (world), label, use, near, [when: Callable -> bool]}. Raises used {thing}.
func add_use(t: Dictionary) -> void:
	foot.add_thing(t)


## Where you are, on the bike or on foot.
func where() -> Vector3:
	return foot.walker.global_position if foot.active else bike.global_position


## Moving you to another time of day: no riding, no pressing.
func busy() -> bool:
	return _busy


## The story hasn't opened yet: still black, or about to be.
func opening() -> bool:
	return _busy or _when_dirty or LoadingScreen.up


## You're about to be put somewhere else.
func moving() -> bool:
	return _moving or _when_dirty or LoadingScreen.up


## A text box has the keys.
static func typing() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	return tree != null and tree.root.gui_get_focus_owner() is LineEdit


## The phone or a choice is up: the pointer is theirs.
func panel_open() -> bool:
	return parts != null and bool(parts.get("is_open")) or shop != null and shop.repair != null and shop.repair.bench != null and shop.repair.bench.is_open or (_phone != null and bool(_phone.get("is_open"))) or (_talk != null and (_talk.get("_choices") as Node).get_child_count() > 0)


# ------------------------------------------------------------------ time of day, and where a day starts

## The story's clock as the sky's (Weather w_time) and its cloud.
const SKIES := {"dusk": [17.72, 0.42], "morning": [7.05, 0.62], "day": [15.2, 0.5]}


func _sky_now() -> Array:
	if Career.running() and Career.instance.chapter > 1:      # (chapter 2 gives its hour: 0..24)
		return [clampf(float(Career.flag("hour", 10.0)), 6.4, 17.72), 0.42 if bool(Career.flag("evening", false)) else (0.6 if CareerSeason.rained() else 0.34)]
	if bool(Career.flag("evening", true)) or not Career.running():
		return SKIES["dusk"]
	return SKIES["day"] if str(Career.flag("time", "")).begins_with("4") else SKIES["morning"]


func _show_sky() -> void:
	var k := _sky_now()
	main.weather.train_wx = CareerSeason.sky({"w_time": k[0], "w_speed": 0.0, "w_clouds": k[1], "w_rain": 0.0, "w_snow": 0.0, "w_fog": 0.06,
		"w_wind": 0.25, "w_sky": 0, "w_sky_amt": 0.6, "w_lightning": false, "w_ground": 2})
	main.weather.apply(main.hud.settings)


func _build_fade() -> void:
	var l := CanvasLayer.new()
	l.layer = 56
	add_child(l)
	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.018, 0.015)
	_fade.modulate.a = 0.0
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	l.add_child(_fade)
	_clock = UiStyle.label("", 34)
	_clock.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fade.add_child(_clock)


## Main, once the career is attached (or the test start without one): where this visit starts.
func begin() -> void:
	_show_sky()
	# the story opens from black, on its clock (not over the pictures' and the bots' first seconds)
	var plain := CareerShots.wanted() or OS.get_cmdline_user_args().has("--pit-check")
	if Career.instance and not plain:
		_fade.modulate.a = 1.0
		_when_dirty = true
	else:
		_when = [str(Career.flag("day", "")), bool(Career.flag("evening", true))]
	for n in main.get_children():
		if n is CareerStory:
			_story = n
		elif n is CareerPhone:
			_phone = n
		elif n is CareerDialogue:
			_talk = n
	if Career.instance:
		Career.instance.world_changed.connect(func() -> void: _when_dirty = true)
	var a := OS.get_cmdline_user_args()
	if a.has("--at"):
		_start_at(a[a.find("--at") + 1])
	elif a.has("--pit") or a.has("--pit-check"):
		_start_at("pit")
	else:
		_start_at(_day_start())


## Where you are when this part of the story starts: near what it's about, not across the map from it.
func _day_start() -> String:
	var c := Career.instance
	if c == null:
		return "home"
	if c.chapter > 1:                              # (chapter 2 says where its days start)
		var at := str(Career.flag("start_at", "home"))
		return at if at != "" else "home"
	var step := str(Career.flag("step", ""))
	match c.beat:
		1: return "mill"
		2: return {"": "pit", "hit": "bottom"}.get(step, "home")
		3: return "gate"
		4: return "woods" if step == "shovel" else "shopfront"
		5: return "unit9" if step == "nine" else "lip"
		6: return "shopfront" if str(Career.flag("day", "")).begins_with("Friday") else "unit9"
	return "home"


## Places a ride starts from: [x, z, heading x, heading z].
const RIDES := {
	"mill": [-190.6, 52.0, 0.0, 1.0],                # past the last house, the mill beside you
	"home": [-191.8, -30.0, 0.0, -1.0],
	"shopfront": [-191.8, -176.0, 0.0, 1.0],
	"gate": [-143.0, 194.5, 0.82, 0.57],             # on the road, the farm gate ahead
	"woods": [-45.0, 178.0, 0.77, -0.64],            # nearly there
	"rim": [62.0, -78.0, 0.08, -1.0],                # round behind the Pit
}


## Onto the bike at a story place, a building's front, or home's piece of road.
func _start_at(id: String) -> void:
	var h := {}
	if id == "pit":
		h = CareerPit.home()
	elif id == "unit9":
		h = CareerUnit9.home()
	elif id == "bottom" or id == "lip":              # down in the Pit: past the step-down, or before it
		var j := CareerPit.jump("pit_stepdown")
		var a := CareerPit.at(float(j["knuckle"]) + 12.0 if id == "bottom" else float(j["foot"]) - 6.0, -1.0)
		h = {"point": Vector3(a.x, 0, a.y), "heading": Vector3(0, 0, -1), "name": "The Pit"}
	elif RIDES.has(id):
		var r: Array = RIDES[id]
		h = {"point": Vector3(r[0], 0, r[1]), "heading": Vector3(r[2], 0, r[3]).normalized(), "name": "Arden Falls"}
	else:
		var z: float = CareerMap.START[1]
		if CareerMap.LOTS.has(id):
			z = float((CareerMap.LOTS[id]["at"] as Array)[1])
		elif CareerMap.PLACES.has(id):
			z = CareerMap.PLACES[id][1]
		h = {"point": Vector3(CareerMap.STREET_X - 1.8, 0, z), "heading": Vector3(0, 0, 1), "name": "Arden Falls"}
	terrain.editor_data["home"] = h
	main.reset_bike()


func _new_time() -> void:
	_busy = true
	_moving = true
	foot.locked = true
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", 1.0, 0.7)
	await tw.finished
	var day := str(Career.flag("day", ""))
	var turned := Career.instance.chapter > 1 and day != "" and day != _card_day
	_card_day = day
	_clock.text = (day + "\n" if turned else "") + str(Career.flag("time", ""))
	_show_sky()
	_put_at(_day_start())
	await get_tree().create_timer(2.4 if turned else 1.5).timeout
	_clock.text = ""
	_busy = false
	foot.locked = false
	tw = create_tween()
	tw.tween_property(_fade, "modulate:a", 0.0, 0.9)


func _put_at(id: String) -> void:
	hopped = ""
	if people:
		(people as CareerPeople).lucas_gone()
	_start_at(id)
	_moving = false


## The long, empty part of a way, skipped: black for a moment, and you're riding the end of it.
func _hop(name_it: String, clock: String, to: String) -> void:
	_busy = true
	_moving = true
	foot.locked = true
	var rolling := not foot.active and bike.speed > 2.0
	var tw := create_tween()
	tw.tween_property(_fade, "modulate:a", 1.0, 0.45)
	await tw.finished
	_clock.text = clock
	_put_at(to)
	hopped = name_it
	await get_tree().create_timer(1.1 if clock != "" else 0.35).timeout
	_clock.text = ""
	_busy = false
	foot.locked = false
	if rolling and to != "home":
		bike.linear_velocity = -bike.global_basis.z * 4.0
	tw = create_tween()
	tw.tween_property(_fade, "modulate:a", 0.0, 0.6)


## Is this the point where nothing more happens till you're there?
func _watch_hops(p: Vector3) -> void:
	if Career.running() and Career.instance.beat != _beat_was:
		_beat_was = Career.instance.beat
		hopped = ""
	if not Career.running() or Career.instance.chapter > 1 or hopped != "" or (_talk and (_talk.get("_box") as Control).visible):
		return
	var leg := waits_what()
	match Career.instance.beat:
		2:                                     # out of the Pit with the bent wheel: the road home in the dark
			if leg == "home" and p.z > -8.0 and p.x < -20.0 or leg == "home" and p.z > 88.0:
				_hop("home", "8:26", "home")
		4:                                     # off down Main Street with the shovel
			if _waits("dig_done") and Vector2(p.x - CareerMap.PLACES["shop"][0], p.z - CareerMap.PLACES["shop"][1]).length() > 20.0 and p.x < -120.0 and not foot.active:
				_hop("woods", "4:38", "woods")
			elif _waits("dig_done") and p.x > -120.0:
				hopped = "woods"
		5:                                     # up out of the Pit, and round the rim
			if leg == "unit9" and p.x < -20.0 and p.z > -30.0 or leg == "unit9" and p.z > 88.0 and p.x < 20.0:
				_hop("rim", "", "rim")


## The way marker's goal, from what the story waits for.
func _find_goal() -> void:
	var g := ""
	if _story:
		var w: Array = _story.get("waiting_for")
		if not w.is_empty():
			match str(w[0]):
				"arrived": g = str(w[1].get("place", ""))
				"stepdown_hit_wet": g = "stepdown"
				"dig_done":
					g = "stepdown"
					if CareerPit._outside(where().x, where().z) <= 0.0:
						g = "point"
						route.point = dig.next_at()
				"used":
					g = "point"
					route.point = (home as CareerHome).way_to(str(w[1].get("thing", "")), where())
				"line_cleared": g = "unit9" if str(w[1].get("id", "")) == "unit9" else "pit"
				"hit_can": g = "pit"
		if _story.get("goal_at") != null:            # (chapter 2 can point anywhere)
			g = "point"
			route.point = _story.get("goal_at")
	var p := where()
	if g == "pit" and CareerPit._outside(p.x, p.z) <= 0.0 and str((_story.get("waiting_for") as Array)[0]) in ["line_cleared", "hit_can"]:
		g = ""                       # (you're in it: ride)
	if g == "unit9" and _line == "unit9":
		g = ""
	route.goal = g if g == "stepdown" or g == "point" or CareerMap.PLACES.has(g) else ""


## Four times a second: where you are, for the story, the marker and R.
func _look_round() -> void:
	if LoadingScreen.up or (_story and Career.instance.handle == ""):
		return
	if _when_dirty and not _busy:
		_when_dirty = false
		var now := [str(Career.flag("day", "")), bool(Career.flag("evening", true))]
		if now != _when and not CareerShots.wanted():
			_when = now
			_new_time()
			return
	_show_brush()
	if _busy:
		return
	_find_goal()
	var p := where()
	_watch_hops(p)
	if _busy:
		return
	var c := Career.instance
	if c:
		var at := ""
		for id: String in CareerMap.PLACES:
			var pl: Array = CareerMap.PLACES[id]
			if id == "shop" and shop != null:
				at = "shop" if c.place == "shop" and shop.inside(p) else at       # (its own door says so; not if you were put somewhere else)
				continue
			var d := Vector2(p.x - float(pl[0]), p.z - float(pl[1])).length()
			if d < float(pl[2]) * (1.5 if c.place == id else 1.0):
				at = id
		if at == "":
			c.place = ""
		else:
			Career.set_place(at)
	if foot.active or bike.is_crashed or not bike.grounded[0] or not bike.grounded[1]:
		return
	var back: Variant = null
	if CareerPit._outside(p.x, p.z) <= 0.0 and CareerPit.s_of(p) > 0.0:
		back = CareerPit.home()
	elif _on_unit9(p):
		back = CareerUnit9.home()
	elif absf(p.x - CareerUnit9.X) > 40.0 and (CareerLand.road_off(p.x, p.z) < 1.5 or CareerLand.old_off(p.x, p.z) < 1.5) and bike.speed > 1.5 and bike.global_basis.y.y > 0.8:
		back = {"point": Vector3(p.x, 0, p.z), "heading": CareerFoot._flat(-bike.global_basis.z), "name": "Arden Falls"}
	if back != null:
		terrain.editor_data["home"] = back


static func _on_unit9(p: Vector3) -> bool:
	var s := CareerUnit9.s_of(p)
	return absf(p.x - CareerUnit9.X) < 12.0 and s > -3.0 and s < float(CareerUnit9.layout()["end"]) + 34.0


## The story's state for the world (any of state's keys). Only what changed is remade: the story
## sends its whole state on every flag, also while the bike is in the air off the wet lip.
func apply(to: Dictionary) -> void:
	var was := state.duplicate()
	state.merge(to, true)
	if float(was["wheel"]) > 0.0 and is_equal_approx(float(state["wheel"]), BENT):
		state["wheel"] = was["wheel"]          # (still bent: it keeps the wear it has)
	bike.rear_bend = float(state["wheel"])
	if state["lip"] != was["lip"] or state.get("rut_at", 0.0) != was.get("rut_at", 0.0):
		_slump_t = -1.0
		_show_ground()
	if state["rope"] != was["rope"]:
		_show_rope()
	_damage_on()


## Chapter 2 on (the story's flag `damage`, or `--damage`): what you do to the bike stays done.
func _damage_on() -> void:
	var on := bool(Career.flag("damage", false)) or OS.get_cmdline_user_args().has("--damage")
	if on == (bike.damage != null):
		return
	if not on:
		bike.damage.queue_free()
		return
	var c := Career.instance
	var parts: Dictionary = {}
	var hurt: Dictionary = {}
	if c:                                      # (the same dictionaries: saved with the story)
		if not c.flags.has("bike"):
			c.flags["bike"] = parts
		if not c.flags.has("hurt"):
			c.flags["hurt"] = hurt
		parts = c.flags["bike"]
		hurt = c.flags["hurt"]
	bike.add_child(BikeDamage.create(bike, parts, hurt))
	if BikeDamageCheck.wanted():
		var chk := BikeDamageCheck.new()
		chk.world = self
		add_child(chk)


func _show_ground() -> void:
	for idx: int in _lip_cells:
		terrain.set_cell(idx, _lip_cells[idx], terrain.dirt[idx])
	if state["lip"] == "rutted":
		_sink(float(state.get("rut_at", 0.0)))
	_refresh_ground()
	_show_wet()


## Back at the top of the line. A lip that gave before the story was waiting for it is wet again
## (or the story would wait for ever), and a folded wheel is only bent again (or it could never be
## ridden or walked anywhere). On the test start, with no story, every run starts fresh.
func _back_at_top() -> void:
	bike.tail_heavy = 0.0
	if not Career.running():
		if not OS.get_cmdline_user_args().has("--pit-check"):
			apply({"lip": "wet", "wheel": 0.0})
	elif state["lip"] == "rutted" and Career.flag("lip", "") == "wet":
		apply({"lip": "wet", "wheel": 0.0})
	elif float(state["wheel"]) >= 1.0:
		state["wheel"] = BENT
		bike.rear_bend = BENT


## How many of the line's jumps make a cleared line: with Evan's rope up it ends one jump early.
func _line_jumps() -> int:
	if _line == "unit9":
		return CareerUnit9.LINE.size()
	return CareerPit.LINE.size() - (1 if state["rope"] else 0)


func _jumps() -> Array:
	return CareerUnit9.layout()["jumps"] if _line == "unit9" else CareerPit.layout()["jumps"]


func _raise(what: String, data := {}) -> void:
	event.emit(what, data)
	if ResourceLoader.exists("res://scripts/career.gd"):      # (track A's half; not needed to ride)
		load("res://scripts/career.gd").event(what, data)


# ------------------------------------------------------------------ riding

func _physics_process(delta: float) -> void:
	_poll -= delta
	if _poll <= 0.0:
		_poll = 0.25
		_look_round()
	_film_t = maxf(_film_t - delta, 0.0)
	_brook_air(delta)
	if bike.freeze:
		return
	var p := bike.global_position
	var on := "unit9" if _on_unit9(p) else ("pit_line" if CareerPit._outside(p.x, p.z) <= 0.0 else "")
	if on != _line:
		_line = on
		if on != "" and on != _run_on:       # (a wheel over the edge and back is still the same run)
			_run_on = on
			_new_run()
		_at_top = true
	_off_t = _off_t + delta if on == "" else 0.0
	if _off_t > 4.0 and _run_on != "":
		_run_on = ""
		_new_run()
	if on == "unit9":
		if CareerUnit9.s_of(p) < CareerUnit9.PAD:
			_new_run()
		_watch_jumps(CareerUnit9.s_of(p), CareerUnit9.X - p.x)
	elif on == "pit_line":
		var s := CareerPit.s_of(p)
		if s < CareerPit.PAD:
			_new_run()
			if not _at_top:
				_back_at_top()
		_at_top = s < CareerPit.PAD
		_watch_jumps(s, p.x - CareerPit.X)
	if float(state["wheel"]) >= 1.0 and not bike.is_crashed and bike.speed < 0.5:
		state["wheel"] = 0.85              # (kicked back into something like round: it'll fold again)
		bike.rear_bend = 0.85
	if state["lip"] == "wet" and not bike.is_crashed:
		_watch_lip()
	if _slump_t > 0.0:
		_slump_t -= delta
		if _slump_t <= 0.0:
			_sink(_slump_lat)
			_refresh_ground()
			_show_wet()
	_ride_wheel(delta)


## One flight at a time, from where the wheels left to where they stay down. A tyre that brushes the
## ground on the way doesn't end it, and going far isn't a miss: staying on it is what counts.
func _watch_jumps(s: float, lat: float) -> void:
	if bike.is_crashed:
		return
	var up: bool = not bike.grounded[0] and not bike.grounded[1]
	if up:
		if _pending.is_empty():
			for j: Dictionary in _jumps():
				if s > float(j["lip"]) and _left_s > float(j["lip"]) - 9.0 and _left_s < _last_takeoff(j) and absf(_left_lat) < 4.0:
					_pending = j
					_touch_s = -INF
		_down_t = 0.0
		_air_t += get_physics_process_delta_time()
	else:
		_left_s = s
		_left_lat = lat
		if not _pending.is_empty():
			if _down_t <= 0.0:
				_touch_s = maxf(_touch_s, s)
				_touch_clean = bike.last_landing_clean
			_down_t += get_physics_process_delta_time()
			if _down_t >= SETTLED or s > float(_pending["end"]) + 14.0:
				_down()
		if _pending.is_empty():
			_air_t = 0.0
	# over one with the wheels on the ground (or a hop too small to be a jump)
	if _pending.is_empty():
		for j: Dictionary in _jumps():
			if _s_was <= float(j["end"]) and s > float(j["end"]) and s - _s_was < 3.0 and _judged != str(j["id"]):
				_missed(str(j["id"]), "rolled")
	_s_was = s


## The furthest along a jump the wheels can still leave the ground for it to be that jump.
static func _last_takeoff(j: Dictionary) -> float:
	var lip := float(j["lip"])
	return maxf(lip + 1.4, lerpf(lip, float(j["knuckle"]), 0.5) if j["table"] else 0.0)


## Down, and still on it.
func _down() -> void:
	var j := _pending
	var id := str(j["id"])
	var lip := float(j["lip"])
	var knuckle := float(j["knuckle"])
	var enough := lerpf(lip, knuckle, 0.5) if j["table"] else knuckle - 1.5      # (over a table's middle; across a gap)
	_pending = {}
	if _touch_s < enough:
		_missed(id, "short")
		return
	if _air_t < 0.15:
		_missed(id, "rolled")
		return
	_judged = id
	_raise("jump_landed", {"id": id, "clean": _touch_clean and not _gave})
	if _gave:
		_cleared = []              # (the lip gave way: that's not the line ridden)
	elif not _cleared.has(id):
		_cleared.append(id)
	_gave = false
	if _line_done or not _whole_line():
		return
	_line_done = true
	_film_t = 2.2
	_raise("line_cleared", {"id": _line})
	if _line == "unit9" and people:
		(people as CareerPeople).scream()


func _whole_line() -> bool:
	var all := _jumps()
	for k in _line_jumps():
		if not _cleared.has(str(all[k]["id"])):
			return false
	return true


## A jump that didn't count. The ones you've landed still do: go back up to it, or start again.
func _missed(id: String, why: String) -> void:
	_judged = id
	_gave = false
	_cleared.erase(id)
	_raise("jump_failed", {"id": id, "why": why})


## A new run: from the top, onto the other line, or after coming off.
func _new_run() -> void:
	_pending = {}
	_cleared = []
	_gave = false
	_judged = ""
	_line_done = false
	_air_t = 0.0
	_down_t = 0.0
	_left_s = -INF
	_s_was = INF


func _came_off() -> void:
	var id := str(_pending.get("id", ""))
	_new_run()
	if id != "":
		_raise("jump_failed", {"id": id, "why": "crash"})


## The step-down's lip while it's wet: it holds the front wheel and gives under the back one.
func _watch_lip() -> void:
	var w := bike.global_transform * Vector3(0.0, 0.0, WHEEL_BACK)
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	var s := CareerPit.s_of(w)
	var lat := w.x - CareerPit.X
	var by := s > lip - 3.0 and s < lip + 2.0 and absf(lat) < 6.0
	if by and not _lip_seen:                   # (in the log: how each pass at it went)
		print("career: at the wet lip: s %.2f (lip %.2f) lat %.2f speed %.1f rear on the ground %s" % [s, lip, lat, bike.speed, bike.grounded[0]])
	_lip_seen = by
	# the back wheel on the lip's face or its top: anywhere across the line's width, at any speed
	# you'd ride it at (a front wheel lifted early still leaves the back one on the dirt)
	if not bike.grounded[0] or bike.speed < 1.2:
		return
	if s < lip - 1.5 or s > lip + 0.45 or absf(lat) > CareerPit.W * 0.5 + 1.0:
		return
	print("career: the wet lip gave: s %.2f lat %.2f speed %.1f" % [s, lat, bike.speed])
	_gave = true
	state["lip"] = "rutted"
	state["rut_at"] = w.x - CareerPit.X
	_slump_lat = w.x - CareerPit.X
	_slump_t = 0.12                        # (the ground follows once the wheel is off it)
	# some of the pop goes into the dirt, and the back end drops: it lands rear-heavy
	bike.linear_velocity.y -= 0.7
	bike.angular_velocity += bike.global_basis.x * 0.55
	bike.tail_heavy = TAIL
	_thud.global_position = w
	_thud.play()
	_bend(BENT)
	_raise("stepdown_hit_wet", {})


# ------------------------------------------------------------------ the bent wheel

func _bend(by: float) -> void:
	state["wheel"] = minf(float(state["wheel"]) + by, 1.0)
	bike.rear_bend = float(state["wheel"])


func _on_landed(load: float) -> void:
	bike.tail_heavy = 0.0
	if float(state["wheel"]) > 0.0 and _slump_t <= 0.0 and load > 2.0:
		_bend(minf((load - 2.0) * 0.02, 0.12))


## It ticks once a turn, rubs, and gets worse the further and faster it's ridden, until it folds.
func _ride_wheel(delta: float) -> void:
	var bend := float(state["wheel"])
	var spin: float = bike._spin[0]
	if bend > 0.0 and not bike.is_crashed:
		if absf(spin - _spin_was) > PI and bike.speed > 0.4:        # (wrapped: one turn)
			_tick.global_position = bike.global_transform * Vector3(0.0, 0.0, WHEEL_BACK)
			_tick.pitch_scale = randf_range(0.94, 1.06)
			_tick.volume_db = lerpf(-14.0, -4.0, bend)
			_tick.play()
		if bike.grounded[0] and bike.speed > 0.6:
			var v := bike.linear_velocity
			bike.apply_central_force(-v.normalized() * bike.mass * 0.45 * bend)
			_bend(bike.speed * delta * 0.0006)
		if float(state["wheel"]) >= 1.0:
			_raise("wheel_folded", {})
			bike._do_crash("The back wheel folded")
	_spin_was = spin


# ------------------------------------------------------------------ the lip

static func _cell(a: Vector2) -> int:
	return clampi(roundi(a.y + Terrain.HALF), 0, Terrain.N - 1) * Terrain.N \
		+ clampi(roundi(a.x + Terrain.HALF), 0, Terrain.N - 1)


## The lip slumped where a tyre went through it, `lat` m across, with the tyre's rut in it.
func _sink(lat: float) -> void:
	var lip := float(CareerPit.jump("pit_stepdown")["lip"])
	for idx: int in _lip_cells:
		var x := float(idx % Terrain.N) - Terrain.HALF - CareerPit.X
		var s := CareerPit.Z0 - (float(idx / Terrain.N) - Terrain.HALF)
		var k := (1.0 - smoothstep(0.3, SLUMP_R, absf(x - lat))) * smoothstep(lip - 2.6, lip - 0.4, s)
		if s <= lip + 0.1 and k > 0.0:
			terrain.set_cell(idx, float(_lip_cells[idx]) - SLUMP * k, terrain.dirt[idx])
	if main.ruts:
		var a := CareerPit.at(lip - 2.4, lat)
		var b := CareerPit.at(lip, lat)
		for k in 6:
			main.ruts._dig(Vector3(a.x, 0.0, a.y), Vector3(b.x, 0.0, b.y), 1.4, 0.7, Vector3.RIGHT, 0.0)


func _refresh_ground() -> void:
	if terrain.has_dirty():
		var t0 := Time.get_ticks_usec()
		terrain.rebuild_dirty()
		terrain.commit_collision()
		if OS.get_cmdline_user_args().has("--pit-check"):
			print("PITBOT   ground remade in %.1f ms" % ((Time.get_ticks_usec() - t0) / 1000.0))


## The damp dirt: darker, and it shines a little. Gone once the lip is dry or rebuilt.
func _show_wet() -> void:
	if _wet:
		_wet.queue_free()
		_wet = null
	if not (state["lip"] in ["wet", "rutted", "rebuilt"]) or CareerSeason.lip_dry() and state["lip"] == "rutted":
		return
	var j := CareerPit.jump("pit_stepdown")
	var from := float(j["foot"]) - 0.6
	var to := float(j["lip"])
	var half := CareerPit.W * 0.5 + 0.7
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := int(half * 2.0 / 0.25)
	var rows := int((to - from) / 0.25)
	for r in rows + 1:
		for c in cols + 1:
			var s := lerpf(from, to, float(r) / rows)
			var lat := lerpf(-half, half, float(c) / cols)
			var a := CareerPit.at(s, lat)
			var edge := 0.35 * sin(lat * 3.1) + 0.25 * sin(s * 4.3 + lat)
			var k := smoothstep(0.0, 1.5, s - from + edge) \
				* (1.0 - smoothstep(half - 1.1, half - 0.1, absf(lat) + 0.4 * edge))
			st.set_color(Color(0.17, 0.105, 0.065, (0.80 if state["lip"] != "rebuilt" else 0.34) * k))
			st.set_normal(terrain._normal_at(clampi(roundi(a.x + Terrain.HALF), 1, Terrain.N - 2),
				clampi(roundi(a.y + Terrain.HALF), 1, Terrain.N - 2)))
			st.add_vertex(Vector3(a.x, terrain.get_height(a.x, a.y) + 0.03, a.y))
	for r in rows:
		for c in cols:
			var q := r * (cols + 1) + c
			for v: int in [q, q + cols + 1, q + 1, q + 1, q + cols + 1, q + cols + 2]:
				st.add_index(v)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 0.62
	m.metallic_specular = 0.28
	_wet = MeshInstance3D.new()
	_wet.mesh = st.commit()
	_wet.material_override = m
	_wet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_wet)


## Evan's baling twine across the step-down's run-in, between two stakes.
func _show_rope() -> void:
	if _rope:
		_rope.queue_free()
		_rope = null
	if not state["rope"]:
		return
	_rope = Node3D.new()
	add_child(_rope)
	var s := float(CareerPit.jump("pit_stepdown")["foot"]) - 3.0
	var g := TrailRocks.Geo.new()
	var tops: Array = []
	for side: float in [-1.0, 1.0]:
		var a := CareerPit.at(s, side * (CareerPit.W * 0.5 + 0.3))
		var base := Vector3(a.x, terrain.get_height(a.x, a.y) - 0.2, a.y)
		tops.append(base + Vector3(side * 0.05, 1.2, 0.0))
		CareerPitScenery.limb(g, base, tops[-1], 0.035, 0.03, Color(0.47, 0.37, 0.25))
	for hang: float in [0.12, 0.42]:
		var last := Vector3.ZERO
		for k in 13:
			var t := k / 12.0
			var q: Vector3 = (tops[0] as Vector3).lerp(tops[1], t) - Vector3.UP * (hang + 0.14 * sin(PI * t))
			if k > 0:
				CareerPitScenery.limb(g, last, q, 0.006, 0.006, Color(0.86, 0.45, 0.16))
			last = q
	var mi := MeshInstance3D.new()
	mi.mesh = g.mesh(CareerPitScenery.material())
	_rope.add_child(mi)


# ------------------------------------------------------------------ sounds

func _player(stream: AudioStreamWAV, db: float) -> AudioStreamPlayer3D:
	var a := AudioStreamPlayer3D.new()
	a.stream = stream
	a.volume_db = db
	a.unit_size = 6.0
	a.max_distance = 45.0
	add_child(a)
	return a


static func _wav(f: PackedFloat32Array) -> AudioStreamWAV:
	var b := PackedByteArray()
	b.resize(f.size() * 2)
	for i in f.size():
		b.encode_s16(i * 2, int(clampf(f[i], -1.0, 1.0) * 32000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = 32000
	w.data = b
	return w


## A loose spoke against the frame.
static func _click(sec: float, hz: float, noise: float) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var f := PackedFloat32Array()
	f.resize(int(sec * 32000.0))
	for i in f.size():
		var t := i / 32000.0
		f[i] = exp(-t * 170.0) * (0.55 * sin(TAU * hz * t) + 0.3 * sin(TAU * hz * 1.73 * t)
			+ noise * rng.randf_range(-1.0, 1.0))
	return _wav(f)


## Wet dirt giving way.
static func _squelch() -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var f := PackedFloat32Array()
	f.resize(int(0.42 * 32000.0))
	var low := 0.0
	var band := 0.0
	for i in f.size():
		var t := i / 32000.0
		var cut := lerpf(0.16, 0.03, minf(t / 0.3, 1.0))
		low += (rng.randf_range(-1.0, 1.0) - low) * cut
		band += (low - band) * 0.02
		var glug := 0.6 + 0.4 * sin(TAU * (26.0 - 30.0 * t) * t)
		f[i] = ((low - band) * 2.6 * glug + 0.5 * sin(TAU * (85.0 - 90.0 * t) * t) * exp(-t * 11.0)) \
			* smoothstep(0.0, 0.006, t) * exp(-t * 7.0)
	return _wav(f)
