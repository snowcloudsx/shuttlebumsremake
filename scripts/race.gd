class_name Race
extends Node3D
## Race mode: timed runs on a map's own track, with ghosts and a leaderboard.
##
## A map maker places a start, optional checkpoints (ridden in order) and a finish with the
## Workshop's Race start / Race checkpoint / Race finish tools (terrain.editor_data["race"]).
## Racing is something you choose: RACE on the main menu or Race mode in the pause menu puts
## you behind the start gate (enter()); free riding shows no gates, clock or ghost (leave()).
## Crossing the start gate starts the clock, every checkpoint then the finish stops it; a
## crash ends the run and R puts you back on the start.
##
## Leaderboards are for community maps only: a map downloaded from Community (or your own
## after you share it) is "map-<item id>" while it is unchanged (see remember_map). Your own
## unshared map can still be test-raced, with a local best and ghost, but nothing is posted.
##
## A run on a motorbike (BikeCatalog "moto") is a test run everywhere: its own local best and
## ghost, nothing posted, no medal. Getting on or off one ends the run (see _swapped). The same goes
## for any gravity but the normal one (Settings > Misc > Gravity), each setting on its own.
##
## Ghosts are the bike and rider poses at GHOST_HZ, quantized and zstd-packed (see _encode).

const GHOST_HZ := 15
const GHOST_DIR := "user://ghosts"
const TRACK_FILE := "user://track.cfg"
const GATE_HIT_BELOW := 4.0
const GATE_HIT_ABOVE := 12.0
const GREEN := Color("#5fd38d")
const RED := Color("#ff6b5a")

var terrain: Terrain
var bike: Bike
var hud: Hud
var show_ghost := true
## In race mode (see enter / leave).
var active := false
## This map's track, or {} when it has no start and finish:
## {id, name, ranked, start, checkpoints, finish}; a gate is {point, heading, width}.
var track: Dictionary = {}

## Which track: "" the map's own race (start / checkpoints / finish gates), else a saved trail's id
## (TrailRecords: every timed trail is a track of its own, ids "<map track id>-t-<trail id>").
var choice := ""
## A trail run started by just riding through the trail's start in free ride (no race mode): the
## clock shows, the finish posts the time, then it's back to free riding.
var auto := false
var _auto_leave := 0.0
var _trail_gates: Array = []

var _gates_root: Node3D
var _prev := Vector3.INF
var _run: Dictionary = {}                # t, next, splits, frames
var _pending: Dictionary = {}            # last finish not yet posted: ms, splits, ghost
var _chosen: Dictionary = {}             # ghost picked from the board: {name, ghost}
var _ghost := GhostRider.new()
var _ghost_data: Dictionary = {}
var _best_ghost: Dictionary = {}         # your best on this track, decoded once (enter / new best)
var _parts: Array[Node3D] = []
var _on_model := -1
var _on_gravity := ""                    # Bike.gravity_tag
var _on_moto := false                    # what the clock, best and ghost are set up for

# UI
var _ui: CanvasLayer
var _clock_box: VBoxContainer
var _clock_track: Label
var _clock: Label
var _clock_delta: Label
var _finish: PanelContainer
var _top: VBoxContainer
var _clock_was: Array = []      # (what the clock said before the HUD editor opened)
var _finish_time: Label
var _finish_vs: Label
var _finish_post: Label
var _finish_keys: HBoxContainer
var _board_layer: CanvasLayer
var _board: PanelContainer
var _board_title: Label
var _board_sub: Label
var _board_rows: VBoxContainer
var _board_status: Label
var _board_ghost: Label
var _who: Label
var _post_button: Button
var _board_paused_game := false
var _delta_t := 0.0
# medals (Progress): measured against the track's record, fetched when you enter race mode
var _record_ms := -1                     # -1 not known (offline / loading), 0 no times yet
var _record_for := ""
var _medal_line: Label
var _finish_medal: Label


func setup(p_terrain: Terrain, p_bike: Bike, p_hud: Hud) -> void:
	terrain = p_terrain
	bike = p_bike
	hud = p_hud
	# always: the leaderboard pauses the game but still has to load and take input;
	# timing only advances through tick(), which main calls while riding
	process_mode = Node.PROCESS_MODE_ALWAYS
	_parts = bike.replay_parts()
	_on_moto = _moto()
	_on_gravity = Bike.gravity_tag()
	_gates_root = Node3D.new()
	_gates_root.hide()
	add_child(_gates_root)
	_ghost.build(bike)
	_ghost.hide()
	add_child(_ghost)
	_build_ui()
	refresh()


# ================================================================== race mode

func has_track() -> bool:
	return not track.is_empty()


## On a motorbike?
func _moto() -> bool:
	return not bike.moto.is_empty()


## Nothing the board's times can be held against: a motorbike, or the gravity changed.
func _apart() -> bool:
	return _moto() or Bike.gravity_tag() != ""


## What sets it apart: "Varg", "50% gravity", or both.
func _apart_name() -> String:
	var l := PackedStringArray()
	if _moto():
		l.append(str(bike.rig["name"]))
	if Bike.gravity_tag() != "":
		l.append(Bike.gravity_name())
	return ", ".join(l)


## Whether a run counts: a shared map, on a bicycle, in normal gravity.
func _ranked() -> bool:
	return bool(track.get("ranked", false)) and not _apart()


## Got on a motorbike, or off one, or the gravity's changed: that one's best and ghost, and no run carries over.
func _swapped(what := "You changed bikes") -> void:
	_on_moto = _moto()
	_on_gravity = Bike.gravity_tag()
	var old := _ghost
	_ghost = GhostRider.new()               # (drawn as the bike it's a ghost of)
	_ghost.build(bike)
	_ghost.hide()
	add_child(_ghost)
	old.queue_free()
	_best_ghost = {}
	if not active:
		return
	var riding := not _run.is_empty()
	if auto:
		if riding:
			_fail("", what + " · run over")
		return
	enter()
	if riding:
		_fail(what + " · R to retry")


func enter() -> void:
	if track.is_empty():
		return
	if not active or _best_ghost.get("track", "") != _ghost_path():
		_best_ghost = _local_ghost()
		_best_ghost["track"] = _ghost_path()
	active = true
	_gates_root.show()
	_reset_run()
	_clock_track.text = _track_line()
	_clock.text = fmt(0)
	_clock_delta.text = "Ride through the start gate"
	_clock_delta.add_theme_color_override("font_color", UiStyle.DIM)
	_clock_box.show()
	_show_medal_line()
	if _ranked() and _record_for != track.id:
		_fetch_record()


func _track_line() -> String:
	return String(track.name).to_upper() + ("" if _ranked() or _built_in() else "  ·  TEST RUN") \
		+ ("  ·  %s" % _apart_name().to_upper() if _apart() else "")


## A trail that comes with the game (Ten Stitches), on a bicycle in normal gravity: its times are real ones, kept here.
func _built_in() -> bool:
	return bool(track.get("own_gates", false)) and not _moto() and not _apart()


## The track's record (#1 on the board), for the medal times.
func _fetch_record() -> void:
	var id: String = track.id
	_record_for = id
	_record_ms = -1
	_show_medal_line()
	var r := await _request(HTTPClient.METHOD_GET, "/api/times?track=%s&limit=2" % id.uri_encode())
	if track.is_empty() or track.id != id:
		return
	if r[0]:
		# the fastest time by someone else: your own record can't set your medals (or you could
		# share a map, race it alone and take gold)
		_record_ms = 0
		for e: Dictionary in r[2].get("times", []):
			if str(e.get("name", "")) != Account.user_name:
				_record_ms = int(e.ms)
				break
	else:
		_record_for = ""                     # try again next time
	_show_medal_line()


## Under the clock: the medal times, and the best medal you have here.
func _show_medal_line() -> void:
	if _medal_line == null:
		return
	_medal_line.visible = active and _ranked()
	if not _medal_line.visible:
		return
	var have := int(Progress.medals.get(track.id, 0))
	var mine := ("  ·  YOURS: %s" % Progress.MEDAL_NAMES[have].to_upper()) if have > 0 else ""
	if _record_ms < 0:
		_medal_line.text = "MEDALS: loading the record…" + mine
	elif _record_ms == 0:
		_medal_line.text = "No other riders' times yet: finishing earns bronze" + mine
	else:
		var t := Progress.medal_times(_record_ms)
		_medal_line.text = "GOLD %s  ·  SILVER %s  ·  BRONZE %s%s" % [fmt(t[2]), fmt(t[1]), fmt(t[0]), mine]


func leave() -> void:
	active = false
	auto = false
	_auto_leave = 0.0
	_gates_root.hide()
	_reset_run()
	_clock_box.hide()


## Where race mode puts you: 8 m behind the start gate, facing it (the arch in view).
func spawn() -> Transform3D:
	var g: Dictionary = track.start
	var p: Vector3 = g.point - g.heading * 8.0
	p.y = terrain.get_height(p.x, p.z)
	return Transform3D(Basis.looking_at(g.heading, Vector3.UP), p)


## Main: the bike was reset (R, restart, new ride). In race mode that is a fresh attempt.
func on_reset() -> void:
	_reset_run()
	if auto:
		leave()                    # a trail run you rode into: R is a plain reset
	elif active:
		enter()


## Rewound (rewind.gd): the time doesn't count any more. You can ride on, or start again.
func on_rewind() -> void:
	if not active:
		_prev = Vector3.INF
		return
	_reset_run()
	_clock.text = fmt(0)
	_fail("Rewound · not timed · R to retry", "Rewound · run over")


func _reset_run() -> void:
	_run = {}
	_prev = Vector3.INF
	_ghost.hide()
	if _finish:
		_finish.hide()


# ================================================================== the track

## Re-reads the map's track (after loading a map, leaving the Workshop, sharing).
func refresh() -> void:
	_trail_gates = TrailRecords.timed(terrain)
	if choice != "" and not _trail_gates.any(func(g: Dictionary) -> bool: return g.id == choice):
		choice = ""
	var race: Dictionary = terrain.editor_data.get("race", {})
	if choice == "" and not (race.has("start") and race.has("finish")) and not _trail_gates.is_empty():
		choice = _trail_gates[0].id         # no race gates: the first trail is the track
	track = _read_track()
	_best_ghost = {}
	_build_gates()
	_chosen = {}
	if active:
		if track.is_empty():
			leave()
		else:
			enter()


## The tracks on this map, for the trail map / race picker: [{id ("" = the race gates), name, diff}].
func tracks() -> Array:
	var out: Array = []
	var race: Dictionary = terrain.editor_data.get("race", {})
	if race.has("start") and race.has("finish"):
		out.append({"id": "", "name": "Race track", "diff": -1})
	for g: Dictionary in _trail_gates:
		out.append({"id": g.id, "name": g.name, "diff": g.diff})
	return out


## Picks the track race mode uses (and the leaderboard shows).
func choose(id: String) -> void:
	choice = id
	refresh()


func _read_track() -> Dictionary:
	var race: Dictionary = terrain.editor_data.get("race", {})
	var t := {"checkpoints": [] as Array[Dictionary]}
	var trail := {}
	if choice != "":
		for g: Dictionary in _trail_gates:
			if g.id == choice:
				trail = g
		if trail.is_empty():
			return {}
		t["start"] = _gate(trail.start)
		t["finish"] = _gate(trail.finish)
		for c: Dictionary in trail.get("checkpoints", []):
			t.checkpoints.append(_gate(c))
		t["own_gates"] = bool(trail.get("own_gates", false))
	else:
		if not race.has("start") or not race.has("finish"):
			return {}
		t["start"] = _gate(race.start)
		t["finish"] = _gate(race.finish)
		for c: Dictionary in race.get("checkpoints", []):
			t.checkpoints.append(_gate(c))
	var cf := ConfigFile.new()
	var map_id := 0
	var map_name := ""
	var sig := ""
	var version := 1
	if cf.load(TRACK_FILE) == OK:
		map_id = int(cf.get_value("map", "id", 0))
		map_name = str(cf.get_value("map", "name", ""))
		sig = str(cf.get_value("map", "sig", ""))
		version = int(cf.get_value("map", "version", 1))
	var now := signature(terrain)
	if map_id > 0 and sig == "":
		# first load after a download: this is the map as published
		cf.set_value("map", "sig", now)
		cf.save(TRACK_FILE)
		sig = now
	if map_id > 0 and sig == now:
		t["id"] = "map-%d" % map_id
		t["name"] = map_name if map_name != "" else "Community track"
		t["ranked"] = true
		t["version"] = version          # the map's version on the server (its maker can update it)
	else:
		t["id"] = "local-" + now.left(12)
		t["name"] = (map_name + " (edited)") if map_id > 0 else "Your track"
		t["ranked"] = false
	if not trail.is_empty():
		t["id"] = "%s-t-%s" % [t.id, choice]
		t["name"] = trail.name
		t["trail"] = choice
	return t


func _gate(d: Dictionary) -> Dictionary:
	var h: Vector3 = d.get("heading", Vector3.FORWARD)
	h.y = 0.0
	return {"point": d.point, "heading": h.normalized() if h.length_squared() > 0.001 else Vector3.FORWARD,
		"width": float(d.get("width", 14.0))}


## A fingerprint of the ground and everything placed on it.
static func signature(t: Terrain) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(t.heights.to_byte_array())
	ctx.update(t.dirt.to_byte_array())
	ctx.update(var_to_bytes(t.editor_data.get("objects", [])))
	ctx.update(var_to_bytes(t.editor_data.get("race", {})))
	return ctx.finish().hex_encode()


## Community: the map now on disk is item `id` at `version` (downloaded, shared or updated).
## `sig` is left empty for a download (the next load fills it in) and given for your own share.
static func remember_map(id: int, map_name: String, sig := "", version := 1) -> void:
	var cf := ConfigFile.new()
	cf.set_value("map", "id", id)
	cf.set_value("map", "name", map_name)
	cf.set_value("map", "sig", sig)
	cf.set_value("map", "version", version)
	cf.set_value("map", "file", _save_file_hash())
	cf.save(TRACK_FILE)


## The community map's name if the map on disk is still exactly that download / share (its save
## file unchanged since), else "". Read before the world is built (the loading screen).
static func community_map_name() -> String:
	var cf := ConfigFile.new()
	if cf.load(TRACK_FILE) != OK or int(cf.get_value("map", "id", 0)) <= 0:
		return ""
	var want := str(cf.get_value("map", "file", ""))
	if want == "" or want != _save_file_hash():
		return ""
	return str(cf.get_value("map", "name", ""))


static func _save_file_hash() -> String:
	if not FileAccess.file_exists(Terrain.SAVE_PATH):
		return ""
	return FileAccess.get_sha256(Terrain.SAVE_PATH)


## Which map this is, for riding together (Net): {key, name}. A shared map, unchanged since
## it was downloaded or published: "map-<id>@v<version>" (friends can download it to join);
## anything else: "sig-" + its fingerprint, so riders on identical ground (Green Hills, or the
## same unshared map) still meet.
static func map_identity(t: Terrain) -> Dictionary:
	# in a Workshop build session: one shared riding room for the whole session (fingerprints
	# can differ between its members, e.g. one has the map tracked as a community download)
	if CoEdit.instance and CoEdit.instance.ride_key() != "":
		return {"key": CoEdit.instance.ride_key(), "name": "Build session " + CoEdit.instance.code, "id": 0}
	if Terrain.career_map != "":
		return {"key": "career-" + Terrain.career_map, "name": "The Pit", "id": 0}
	var now := signature(t)
	var cf := ConfigFile.new()
	if cf.load(TRACK_FILE) == OK:
		var id := int(cf.get_value("map", "id", 0))
		var sig := str(cf.get_value("map", "sig", ""))
		if id > 0 and sig == "":
			cf.set_value("map", "sig", now)     # first load after a download: the map as published
			cf.save(TRACK_FILE)
			sig = now
		if id > 0 and sig == now:
			var n := str(cf.get_value("map", "name", ""))
			return {"key": "map-%d@v%d" % [id, int(cf.get_value("map", "version", 1))],
				"name": n if n != "" else "Community map", "id": id}
	var green := t.stock or (t.is_stitches() and t._modified.is_empty() and (t.editor_data.get("objects", []) as Array).is_empty()) \
		or (t._modified.is_empty() and not t._loaded_dense and t.editor_data.is_empty())
	return {"key": "sig-" + now.left(16), "name": t.map_title() if green else "Custom map", "id": 0}


static func forget_map() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TRACK_FILE))


# ================================================================== gates (3D, race mode only)

func _build_gates() -> void:
	for c in _gates_root.get_children():
		c.queue_free()
	if track.is_empty() or bool(track.get("own_gates", false)):
		return
	_arch(track.start, Color("#f08a3c"), "START")
	for c: Dictionary in track.checkpoints:
		_arch(c, Color(1, 1, 1, 0.9), "")
	_arch(track.finish, Color("#1b1d22"), "FINISH")

func _arch(g: Dictionary, colour: Color, text: String) -> void:
	var root := Node3D.new()
	_gates_root.add_child(root)
	var h: Vector3 = g.heading
	var right := h.cross(Vector3.UP).normalized()
	var half := float(g.width) * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	var post_mat := StandardMaterial3D.new()
	post_mat.albedo_color = Color(0.85, 0.85, 0.85)
	var top := 0.0
	for k in 9:                             # across the whole width: a ridge is highest mid-track
		var q: Vector3 = g.point + right * half * lerpf(-1.0, 1.0, k / 8.0)
		top = maxf(top, terrain.get_height(q.x, q.z) + 6.5)   # the chase camera passes under it
	for side in [-1.0, 1.0]:
		var base: Vector3 = g.point + right * half * side
		base.y = terrain.get_height(base.x, base.z) - 0.3
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(0.22, top - base.y, 0.22)
		post.mesh = pm
		post.material_override = post_mat
		root.add_child(post)
		post.global_position = Vector3(base.x, (base.y + top) * 0.5, base.z)
	var banner := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(float(g.width) + 0.22, 0.9 if text != "" else 0.18, 0.08)
	banner.mesh = bm
	banner.material_override = mat
	root.add_child(banner)
	banner.global_transform = Transform3D(Basis.looking_at(h, Vector3.UP), Vector3(g.point.x, top - 0.45, g.point.z))
	if text != "":
		for facing in [1.0, -1.0]:
			var l := Label3D.new()
			l.text = text
			l.font_size = 96
			l.pixel_size = 0.008
			l.outline_size = 0
			l.modulate = Color.WHITE
			banner.add_child(l)
			l.position = Vector3(0, 0, 0.05 * facing)
			if facing < 0.0:
				l.rotation.y = PI




# ================================================================== timing

## Called every physics tick while riding (not in the Workshop or a replay).
func tick(delta: float) -> void:
	if _moto() != _on_moto:
		_swapped()
	elif Bike.gravity_tag() != _on_gravity:
		_swapped("You changed the gravity")
	elif bike.model != _on_model and not _run.is_empty():      # (one bike down a track, not the best one for each bit)
		_fail("", "You changed bikes · run over") if auto else _fail("You changed bikes · R to retry")
	_on_model = bike.model
	if _auto_leave > 0.0:
		_auto_leave -= delta
		if _auto_leave <= 0.0 and auto and _run.is_empty():
			leave()
	if not active:
		_watch_trail_starts()
		return
	var p := bike.global_position
	if _prev == Vector3.INF or delta <= 0.0:
		_prev = p
		return
	var a := _prev
	_prev = p
	if not _run.is_empty():
		if bike.is_crashed:
			_fail("Crashed · R to retry")
			return
		var t0: float = _run.t
		_run.t = t0 + delta
		var cps: Array = track.checkpoints
		if _run.next < cps.size():
			var f := _crossing(cps[_run.next], a, p)
			if f >= 0.0:
				_split(t0 + f * delta)
		elif _run.next == cps.size():
			var f := _crossing(track.finish, a, p)
			if f >= 0.0:
				_run.t = t0 + f * delta
				_sample()
				_finish_run()
				return
		while float(_run.frames.size()) / GHOST_HZ <= _run.t:
			_sample()
	if bike.is_crashed or _finish.visible:
		return
	var f := _crossing(track.start, a, p)
	if f >= 0.0:
		_begin((1.0 - f) * delta)


## Free ride: rolling through a timed trail's start starts a run on it (see `auto`).
func _watch_trail_starts() -> void:
	var p := bike.global_position
	var a := _prev
	_prev = p
	if a == Vector3.INF or _trail_gates.is_empty() or bike.is_crashed:
		return
	for g: Dictionary in _trail_gates:
		var f := _crossing(g.start, a, p)
		if f < 0.0:
			continue
		choice = g.id
		track = _read_track()
		if track.is_empty():
			return
		_best_ghost = _local_ghost()
		_best_ghost["track"] = _ghost_path()
		_build_gates()
		active = true
		auto = true
		_chosen = {}
		_gates_root.show()
		_clock_track.text = _track_line()
		_clock_box.show()
		_show_medal_line()
		if _ranked() and _record_for != track.id:
			_fetch_record()
		_prev = p
		_begin((1.0 - f) * get_physics_process_delta_time())
		return


func _crossing(g: Dictionary, a: Vector3, b: Vector3) -> float:
	var n: Vector3 = g.heading
	var gp: Vector3 = g.point
	var da: float = (a - gp).dot(n)
	var db: float = (b - gp).dot(n)
	if not (da < 0.0 and db >= 0.0):
		return -1.0
	var f: float = da / (da - db)
	var x := a.lerp(b, f)
	var lateral := absf((x - gp).dot(n.cross(Vector3.UP).normalized()))
	var up: float = x.y - gp.y
	if lateral > float(g.width) * 0.5 or up < -GATE_HIT_BELOW or up > GATE_HIT_ABOVE:
		return -1.0
	return f



func _begin(t: float) -> void:
	_run = {"t": t, "next": 0, "splits": [] as Array[int], "frames": []}
	_sample()
	# (a ghost off the board rides a bicycle in normal gravity: anything else only races its own)
	_ghost_data = _chosen.ghost if not _chosen.is_empty() and not _apart() else _best_ghost
	_ghost.visible = show_ghost and _ghost_data.has("frames")
	if _ghost.visible:
		_ghost.set_poses(_ghost_data)
	_clock_delta.text = ""
	_finish.hide()


func _split(at: float) -> void:
	var ms := roundi(at * 1000.0)
	_run.splits.append(ms)
	var i: int = _run.next
	_run.next = i + 1
	var ref: Array = _ghost_data.get("splits", [])
	if i < ref.size():
		_show_delta(ms - int(ref[i]))


func _show_delta(ms: int) -> void:
	_clock_delta.text = ("+" if ms >= 0 else "−") + _secs(absi(ms))
	_clock_delta.add_theme_color_override("font_color", RED if ms > 0 else GREEN)
	_delta_t = 3.0



func _fail(why: String, why_auto := "Crashed · run over") -> void:
	_run = {}
	_ghost.hide()
	if auto:
		_auto_leave = 3.0
		why = why_auto
	_clock_delta.text = why
	_clock_delta.add_theme_color_override("font_color", RED)


func _finish_run() -> void:
	var ms := roundi(float(_run.t) * 1000.0)
	var splits: Array[int] = _run.splits
	var frames: Array = _run.frames
	var ghost := _encode(frames, ms, splits)
	_run = {}
	_ghost.hide()
	_clock.text = fmt(ms)
	_clock_delta.text = ""
	var best := _local_best()
	if best.is_empty() or ms < int(best.ms):
		DirAccess.make_dir_recursive_absolute(GHOST_DIR)
		var f := FileAccess.open(_ghost_path(), FileAccess.WRITE)
		if f:
			f.store_buffer(ghost)
			f.close()
		# the frames just ridden are the new ghost; no need to read the file back
		_best_ghost = {"hz": GHOST_HZ, "ms": ms, "splits": splits, "frames": frames, "track": _ghost_path()}
	_finish_time.text = fmt(ms)
	var on := (" on the %s" % bike.rig["name"] if _moto() else "") + (" at %s" % Bike.gravity_name() if Bike.gravity_tag() != "" else "")
	if best.is_empty():
		_finish_vs.text = "First finish on this track" if on == "" else "First finish here" + on
		_finish_vs.add_theme_color_override("font_color", UiStyle.DIM)
	elif ms < int(best.ms):
		_finish_vs.text = "New personal best%s  ·  −" % on + _secs(int(best.ms) - ms)
		_finish_vs.add_theme_color_override("font_color", GREEN)
	else:
		_finish_vs.text = "+%s off your best%s (%s)" % [_secs(ms - int(best.ms)), on, fmt(int(best.ms))]
		_finish_vs.add_theme_color_override("font_color", UiStyle.DIM)
	if not _chosen.is_empty() and not _apart():
		_show_delta(ms - int(_chosen.ghost.ms))
	_award_medal(ms)
	if auto:
		_auto_leave = 7.0                    # (then back to free riding)
	_finish_keys.get_child(3).visible = _ranked()      # the L / Leaderboard pair
	_finish_keys.get_child(4).visible = _ranked()
	_finish.show()
	if _moto():
		_finish_post.text = "Test run%s: it has a motor, so no leaderboard and no medal.\nYour bicycle times are kept apart." % on
		return
	if _apart():
		_finish_post.text = "Test run%s: no leaderboard and no medal.\nYour normal times are kept apart." % on
		return
	if _built_in():
		_finish_post.text = "Your best run and its ghost are kept on this computer"
		return
	if not track.ranked:
		_finish_post.text = "Test run · share this map in Community to give it a leaderboard"
		return
	_pending = {"track": track.id, "version": int(track.get("version", 1)), "ms": ms, "splits": splits, "ghost": ghost}
	if not Account.signed_in():
		_finish_post.text = "Sign in (profile button on the home screen) to post your times"
	else:
		_post_pending()


## Medal and XP for a finish on a shared track (Progress); test runs give none.
func _award_medal(ms: int) -> void:
	_finish_medal.visible = _ranked()
	if not _ranked():
		return
	var prog: Progress = get_tree().current_scene.get("progress") as Progress if get_tree().current_scene else null
	if _record_ms < 0 or prog == null:
		_finish_medal.text = "Medals need the leaderboard: are you online?"
		_finish_medal.add_theme_color_override("font_color", UiStyle.DIM)
		return
	var m := prog.race_finished(track.id, ms, _record_ms)
	if m > 0:
		_finish_medal.text = "%s MEDAL" % Progress.MEDAL_NAMES[m].to_upper()
		_finish_medal.add_theme_color_override("font_color", Progress.MEDAL_COLORS[m])
	else:
		_finish_medal.text = "Bronze needs %s" % fmt(Progress.medal_times(_record_ms)[0])
		_finish_medal.add_theme_color_override("font_color", UiStyle.DIM)
	if m < 3 and m > 0:
		var next := Progress.medal_times(_record_ms)[m]
		_finish_medal.text += "  ·  %s s to %s" % [_secs(ms - next), Progress.MEDAL_NAMES[m + 1].to_lower()]
	_show_medal_line()


static func _secs(ms: int) -> String:
	return "%.3f" % (ms / 1000.0) if ms < 10 else "%.2f" % (ms / 1000.0)


static func fmt(ms: int) -> String:
	return "%d:%05.2f" % [ms / 60000, (ms % 60000) / 1000.0]


# ================================================================== ghosts

func _sample() -> void:
	_run.frames.append(PoseCodec.sample(bike, _parts))


## Your best on this track, as a ghost ({} if none yet).
func _local_ghost() -> Dictionary:
	if not FileAccess.file_exists(_ghost_path()):
		return {}
	return decode(FileAccess.get_file_as_bytes(_ghost_path()))


## The file of your best here as you ride now: a motorbike's is its own ("-<bike id>"), and so is each
## gravity's ("-g<percent>", "-real"). own false: the one the board's about, whatever you're on.
func _ghost_path(own := true) -> String:
	var v := int(track.get("version", 1))
	return "%s/%s%s%s%s.ghost" % [GHOST_DIR, track.id, "" if v <= 1 else "-v%d" % v, "-%s" % bike.rig["id"] if own and _moto() else "",
		"-" + Bike.gravity_tag() if own and Bike.gravity_tag() != "" else ""]


func _local_best(own := true) -> Dictionary:
	if track.is_empty() or not FileAccess.file_exists(_ghost_path(own)):
		return {}
	var b := FileAccess.get_file_as_bytes(_ghost_path(own))
	if b.size() < 14:
		return {}
	return {"ms": b.decode_u32(10)}


## MTBG v1: "MTBG", u8 version, u8 hz, u32 frames, u32 ms | u8 parts, u8 bones, u8 splits,
## u32 split ms..., u32 body size, zstd body of PoseCodec frames. The server reads only the
## first 14 bytes.
static func _encode(frames: Array, ms: int, splits: Array[int]) -> PackedByteArray:
	var body := StreamPeerBuffer.new()
	for fr: Array in frames:
		PoseCodec.write_frame(body, fr)
	var raw := body.data_array
	var packed := raw.compress(FileAccess.COMPRESSION_ZSTD)
	var out := StreamPeerBuffer.new()
	out.put_data("MTBG".to_ascii_buffer())
	out.put_u8(1)
	out.put_u8(GHOST_HZ)
	out.put_u32(frames.size())
	out.put_u32(ms)
	var first: Array = frames[0]
	out.put_u8((first[2] as Array).size())
	out.put_u8((first[3] as Array).size())
	var kept := splits.slice(0, 255)      # (the count is one byte; a map can have more checkpoints)
	out.put_u8(kept.size())
	for s in kept:
		out.put_u32(s)
	out.put_u32(raw.size())
	out.put_data(packed)
	return out.data_array


## {hz, ms, splits, frames: [[bike, rider, parts[], bones[]], ...]}, or {} if unreadable.
static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 21 or bytes.slice(0, 4).get_string_from_ascii() != "MTBG" or bytes[4] != 1:
		return {}
	var h := StreamPeerBuffer.new()
	h.data_array = bytes
	h.seek(5)
	var hz := h.get_u8()
	var count := h.get_u32()
	var ms := h.get_u32()
	var n_parts := h.get_u8()
	var n_bones := h.get_u8()
	var n_splits := h.get_u8()
	var splits: Array[int] = []
	for i in n_splits:
		splits.append(h.get_u32())
	var raw_size := h.get_u32()
	if hz == 0 or count < 2 or raw_size != count * PoseCodec.frame_size(n_parts, n_bones) or raw_size > 64 * 1024 * 1024:
		return {}
	var raw := bytes.slice(h.get_position()).decompress(raw_size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != raw_size:
		return {}
	var b := StreamPeerBuffer.new()
	b.data_array = raw
	var frames: Array = []
	for i in count:
		frames.append(PoseCodec.read_frame(b, n_parts, n_bones))
	return {"hz": hz, "ms": ms, "splits": splits, "frames": frames}


## A see-through copy of the bike and rider that plays back a ghost, built to be cheap:
## the bike's ~160 meshes are merged into one mesh per moving part at a lower LOD, the spoked
## wheels become a tyre ring and disc, the rider's body is one surface, helmet padding is
## dropped, one unlit see-through material, no shadows, not drawn past FAR, limbs re-posed
## only within LIMBS, and it fades out when it is right on top of you. About 25 draw calls and
## ~25k triangles, against ~145 and ~60k for a plain copy of the bike and rider.
class GhostRider extends Node3D:
	const TINT := Color(0.70, 0.86, 1.0, 0.42)
	const FAR := 160.0              # metres from the camera: not drawn beyond this
	const LIMBS := 40.0             # beyond this only the bike and rider bodies move
	const NEAR_FADE := Vector2(1.2, 4.0)   # fully faded at the first distance, solid at the second
	const KEEP_TRIS := 0.3          # share of the triangles kept (from the imported LODs)
	var _bike: Node3D
	var _rider: RiderSkin
	var _parts: Array[Node3D] = []
	var _data: Dictionary = {}
	var _mat: StandardMaterial3D
	var _alpha := TINT.a
	var _faint: Array[StandardMaterial3D] = []

	func build(src: Bike) -> void:
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = TINT
		_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat.cull_mode = BaseMaterial3D.CULL_BACK
		_mat.disable_receive_shadows = true
		_bike = src._v10.duplicate(0)
		_bike.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_bike)
		for part in src.replay_parts():
			_parts.append(_bike.get_node(src._v10.get_path_to(part)))
		_merge_bike()
		_rider = RiderSkin.new()
		_rider.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(_rider)
		_tint.call_deferred()

	## One mesh per rigid group: the frame (everything not under a moving part) and each moving
	## part. Positions and normals only (the material is unlit and untextured).
	func _merge_bike() -> void:
		var groups: Array[Node3D] = [_bike]
		groups.append_array(_parts)
		groups.append_array(BikeLinkage.nodes(_bike))
		var verts := {}
		var normals := {}
		var indices := {}
		for g in groups:
			verts[g] = PackedVector3Array()
			normals[g] = PackedVector3Array()
			indices[g] = PackedInt32Array()
		var meshes := _bike.find_children("*", "MeshInstance3D", true, false)
		if _bike is MeshInstance3D:
			meshes.append(_bike)
		for n in meshes:
			var mi := n as MeshInstance3D
			if mi.mesh == null or not mi.visible:
				continue
			var owner_group := _bike
			var walk: Node = mi
			while walk != null and walk != _bike:
				if walk in groups:
					owner_group = walk
					break
				walk = walk.get_parent()
			var rel := Transform3D()      # mesh -> group, from local transforms (not in the tree yet)
			walk = mi
			while walk != owner_group and walk is Node3D:
				rel = (walk as Node3D).transform * rel
				walk = walk.get_parent()
			for si in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(si)
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var nrm: Variant = arr[Mesh.ARRAY_NORMAL]
				var idx: Variant = _lod_indices(mi.mesh, si, arr[Mesh.ARRAY_INDEX])
				var base: int = (verts[owner_group] as PackedVector3Array).size()
				var basis := rel.basis.inverse().transposed()
				for k in v.size():
					verts[owner_group].append(rel * v[k])
					normals[owner_group].append((basis * (nrm[k] if nrm is PackedVector3Array and k < nrm.size() else Vector3.UP)).normalized())
				if idx is PackedInt32Array and (idx as PackedInt32Array).size() > 0:
					for x: int in idx:
						indices[owner_group].append(base + x)
				else:
					for k in v.size():
						indices[owner_group].append(base + k)
			mi.mesh = null
		for g in groups:
			var v: PackedVector3Array = verts[g]
			if v.is_empty():
				continue
			if String(g.name).ends_with("Spin"):
				_stand_in_wheel(g, v)
				continue
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = v
			arrays[Mesh.ARRAY_NORMAL] = normals[g]
			arrays[Mesh.ARRAY_INDEX] = indices[g]
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			var merged := MeshInstance3D.new()
			merged.mesh = mesh
			merged.name = "GhostMerged"
			g.add_child(merged)

	## A wheel is hundreds of spoke meshes (~10k triangles): for a see-through ghost a tyre
	## ring and a faint disc read the same at ~600 triangles.
	func _stand_in_wheel(g: Node3D, v: PackedVector3Array) -> void:
		var box := AABB(v[0], Vector3.ZERO)
		for p in v:
			box = box.expand(p)
		var axis := 0                   # the thin side is the axle
		for k in 3:
			if box.size[k] < box.size[axis]:
				axis = k
		var r := 0.0
		for k in 3:
			if k != axis:
				r = maxf(r, box.size[k] * 0.5)
		var turn := Basis()             # Torus / Cylinder axes are Y; point Y along the axle
		if axis == 0:
			turn = Basis(Vector3.BACK, PI / 2)
		elif axis == 2:
			turn = Basis(Vector3.RIGHT, PI / 2)
		var tyre := TorusMesh.new()
		tyre.outer_radius = r
		tyre.inner_radius = r - 0.06
		tyre.rings = 40
		tyre.ring_segments = 8
		var disc := CylinderMesh.new()
		disc.top_radius = r - 0.05
		disc.bottom_radius = r - 0.05
		disc.height = 0.01
		disc.radial_segments = 24
		disc.rings = 1
		var faint := _mat.duplicate() as StandardMaterial3D
		faint.albedo_color.a *= 0.35
		faint.cull_mode = BaseMaterial3D.CULL_DISABLED
		for e: Array in [[tyre, null], [disc, faint]]:
			var mi := MeshInstance3D.new()
			mi.mesh = e[0]
			mi.transform = Transform3D(turn, box.get_center())
			mi.name = "GhostWheel"
			if e[1]:
				mi.set_meta("ghost_material", e[1])
				_faint.append(e[1])
			g.add_child(mi)

	## A coarser index list for surface `si` from the LODs the importer generated: the one
	## nearest KEEP_TRIS of the full count (the full list when there are none).
	static func _lod_indices(mesh: Mesh, si: int, full: Variant) -> Variant:
		if full is not PackedInt32Array or (full as PackedInt32Array).size() < 600:
			return full
		var surf := RenderingServer.mesh_get_surface(mesh.get_rid(), si)
		var vcount: int = surf.get("vertex_count", 0)
		var best: PackedByteArray = PackedByteArray()
		var want := (full as PackedInt32Array).size() * KEEP_TRIS
		var best_err := INF
		for lod: Dictionary in surf.get("lods", []):
			var data: PackedByteArray = lod.get("index_data", PackedByteArray())
			var n := data.size() / (4 if vcount > 65535 else 2)
			if n < 3:
				continue
			var err := absf(n - want)
			if err < best_err:
				best_err = err
				best = data
		if best.is_empty():
			return full
		var out := PackedInt32Array()
		if vcount > 65535:
			out = best.to_int32_array()
		else:
			out.resize(best.size() / 2)
			for k in out.size():
				out[k] = best.decode_u16(k * 2)
		return out

	## The rider's body as one surface (one draw call instead of one per material), at a LOD.
	static func _merge_surfaces(mi: MeshInstance3D) -> void:
		var src := mi.mesh
		if src == null or src.get_surface_count() < 2:
			return
		var keys := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]
		var merged := []
		merged.resize(Mesh.ARRAY_MAX)
		var idx := PackedInt32Array()
		var base := 0
		var eight := false
		for si in src.get_surface_count():
			var a := src.surface_get_arrays(si)
			if a[Mesh.ARRAY_BONES] == null:
				return          # not skinned the way we expect: leave it alone
			var n: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
			eight = eight or (a[Mesh.ARRAY_BONES] as PackedInt32Array).size() == n * 8
			for k in keys:
				if merged[k] == null:
					merged[k] = a[k].duplicate()
				else:
					merged[k].append_array(a[k])
			var part: Variant = _lod_indices(src, si, a[Mesh.ARRAY_INDEX])
			for x: int in part:
				idx.append(base + x)
			base += n
		merged[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, merged, [], {},
			Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if eight else 0)
		mi.mesh = mesh

	func _tint() -> void:
		for n in find_children("*", "GeometryInstance3D", true, false):
			var g := n as GeometryInstance3D
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			g.visibility_range_end = FAR
			if g is MeshInstance3D and String(g.name).contains("cushion"):
				g.visible = false       # helmet padding: inside the shell
			elif g is MeshInstance3D and (g as MeshInstance3D).mesh != null:
				if g is MeshInstance3D and (g as MeshInstance3D).skin != null or g.get_parent() is Skeleton3D:
					_merge_surfaces(g as MeshInstance3D)
				(g as MeshInstance3D).material_override = g.get_meta("ghost_material", _mat)
			else:
				g.visible = false

	func set_poses(data: Dictionary) -> void:
		_data = data
		_tint()
		pose_at(0.0, Vector3.INF, Vector3.INF)

	## `eye` is the camera, `player` the real bike (for the near fade).
	func pose_at(t: float, eye: Vector3, player: Vector3) -> void:
		var frames: Array = _data.get("frames", [])
		if frames.is_empty():
			return
		var x := t * float(_data.hz)
		var i := clampi(floori(x), 0, frames.size() - 1)
		var j := mini(i + 1, frames.size() - 1)
		var w := clampf(x - i, 0.0, 1.0)
		var a: Array = frames[i]
		var b: Array = frames[j]
		var bike_pose := (a[0] as Transform3D).interpolate_with(b[0], w)
		var far := eye != Vector3.INF and bike_pose.origin.distance_squared_to(eye) > FAR * FAR
		if far:
			return                  # not drawn anyway (visibility range); skip the work
		_bike.global_transform = bike_pose
		_rider.global_transform = (a[1] as Transform3D).interpolate_with(b[1], w)
		if player != Vector3.INF:
			var fade := smoothstep(NEAR_FADE.x, NEAR_FADE.y, bike_pose.origin.distance_to(player))
			var alpha := TINT.a * fade
			if absf(alpha - _alpha) > 0.01:
				_alpha = alpha
				_mat.albedo_color.a = alpha
				for m in _faint:
					m.albedo_color.a = alpha * 0.35
		if eye != Vector3.INF and bike_pose.origin.distance_squared_to(eye) > LIMBS * LIMBS:
			return
		for k in mini(_parts.size(), (a[2] as Array).size()):
			_parts[k].transform = (a[2][k] as Transform3D).interpolate_with(b[2][k], w)
		BikeLinkage.follow(_bike)
		var sk := _rider.skeleton
		for k in mini(sk.get_bone_count(), (a[3] as Array).size()):
			sk.set_bone_pose(k, (a[3][k] as Transform3D).interpolate_with(b[3][k], w))


# ================================================================== HUD: clock, finish card

func _process(delta: float) -> void:
	_ui.visible = HudLayout.editing or active and hud.visible and not hud.is_main_menu_open() and not hud.is_menu_open() \
		and not _board.visible
	_top.visible = not HudLayout.editing
	if _finish.visible:                 # under the clock, when that's in the way
		var clock := HudLayout.slot("clock")
		var at := clock.on_screen()
		var over := clock.visible and _clock_box.visible and at.position.y < 160.0 \
			and at.intersects(Rect2(_top.position.x, 18.0, _top.size.x, _finish.size.y))
		_top.offset_top = at.end.y + 8.0 if over else 18.0
	if get_tree().paused or not active:
		return
	if not _run.is_empty():
		_clock.text = fmt(roundi(float(_run.t) * 1000.0))
		if _ghost.visible:
			var cam := get_viewport().get_camera_3d()
			_ghost.pose_at(_run.t, cam.global_position if cam else Vector3.INF, bike.global_position)
	if _delta_t > 0.0:
		_delta_t -= delta
		if _delta_t <= 0.0 and not _run.is_empty():
			_clock_delta.text = ""


## The HUD editor opened (closed): a running clock to place.
func layout_preview(on: bool) -> void:
	if on:
		_clock_was = [_clock_box.visible, _clock_track.text, _clock.text, _clock_delta.text, _medal_line.visible]
		_clock_track.text = "Race track"
		_clock.text = "1:23.45"
		_clock_delta.text = "−0.42"
		_medal_line.hide()
		_clock_box.show()
	elif not _clock_was.is_empty():
		_clock_box.visible = _clock_was[0]
		_clock_track.text = _clock_was[1]
		_clock.text = _clock_was[2]
		_clock_delta.text = _clock_was[3]
		_medal_line.visible = _clock_was[4]
		_clock_was = []


func _unhandled_input(event: InputEvent) -> void:
	if _board.visible or not active or not track.get("ranked", false):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_L \
			and not get_tree().paused and hud.visible and not hud.is_menu_open() and not hud.is_main_menu_open():
		open_leaderboard()
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	_ui = CanvasLayer.new()
	_ui.layer = 2
	_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ui)
	var top := VBoxContainer.new()                # the finish card
	_top = top
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.offset_top = 18
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.add_theme_constant_override("separation", 8)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui.add_child(top)

	_clock_box = VBoxContainer.new()
	_clock_box.add_theme_constant_override("separation", -4)
	_clock_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_clock_box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_clock_box.offset_top = 18
	HudLayout.make("clock", _ui).add_child(_clock_box)
	add_to_group("hud_preview")
	_clock_track = _centered(UiStyle.shadow(UiStyle.caption("", 16, UiStyle.ACCENT_TEXT)))
	_clock_box.add_child(_clock_track)
	_clock = _centered(UiStyle.slanted("0:00.00", 52, Color("#fbf5ea"), 5))
	_clock_box.add_child(_clock)
	_clock_delta = _centered(UiStyle.slanted("", 26, GREEN, 4))
	_clock_box.add_child(_clock_delta)
	_medal_line = _centered(UiStyle.shadow(UiStyle.caption("", 15, Color(1, 1, 1, 0.85))))
	_medal_line.visible = false
	_clock_box.add_child(_medal_line)
	_clock_box.hide()

	_finish = PanelContainer.new()
	_finish.theme = UiStyle.theme()
	var fb := UiStyle.panel()
	fb.set_content_margin_all(20)
	_finish.add_theme_stylebox_override("panel", fb)
	_finish.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(_finish)
	var fv := VBoxContainer.new()
	fv.add_theme_constant_override("separation", 4)
	_finish.add_child(fv)
	fv.add_child(_centered(UiStyle.caption("FINISH", 17, UiStyle.ACCENT_TEXT)))
	_finish_time = _centered(UiStyle.slanted("", 52, Color.WHITE))
	fv.add_child(_finish_time)
	_finish_vs = _centered(UiStyle.label("", 15, UiStyle.DIM))
	fv.add_child(_finish_vs)
	_finish_medal = _centered(UiStyle.label("", 18, Color.WHITE))
	_finish_medal.add_theme_font_override("font", UiStyle.bold_font())
	fv.add_child(_finish_medal)
	_finish_post = _centered(UiStyle.label("", 14, UiStyle.TEXT))
	fv.add_child(_finish_post)
	var keys := HBoxContainer.new()
	_finish_keys = keys
	keys.alignment = BoxContainer.ALIGNMENT_CENTER
	keys.add_theme_constant_override("separation", 6)
	for e: Array in [["R", "Race again"], ["L", "Leaderboard"]]:
		keys.add_child(UiStyle.chip(e[0]))
		keys.add_child(UiStyle.label(e[1], 13))
		var gap := Control.new()
		gap.custom_minimum_size.x = 8
		keys.add_child(gap)
	var km := MarginContainer.new()
	km.add_theme_constant_override("margin_top", 8)
	km.add_child(keys)
	fv.add_child(km)
	_finish.hide()
	_build_board()


func _centered(l: Label) -> Label:
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


# ================================================================== leaderboard panel

func _build_board() -> void:
	_board_layer = CanvasLayer.new()
	_board_layer.layer = 21
	_board_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_board_layer)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board_layer.add_child(center)
	_board = PanelContainer.new()
	_board.theme = UiStyle.theme()
	_board.custom_minimum_size = Vector2(560, 0)
	center.add_child(_board)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_board.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", 0)
	head.add_child(titles)
	titles.add_child(UiStyle.label("LEADERBOARD", 32, Color.WHITE))
	_board_title = UiStyle.label("", 14, UiStyle.ACCENT_TEXT)
	titles.add_child(_board_title)
	_board_sub = UiStyle.label("", 14, UiStyle.DIM)
	v.add_child(_board_sub)
	_board_ghost = UiStyle.label("", 14, UiStyle.DIM)
	v.add_child(_board_ghost)
	var sep := Control.new()
	sep.custom_minimum_size.y = 4
	v.add_child(sep)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 330)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_board_rows = VBoxContainer.new()
	_board_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_board_rows.add_theme_constant_override("separation", 2)
	scroll.add_child(_board_rows)
	_board_status = UiStyle.label("", 14, UiStyle.DIM)
	v.add_child(_board_status)
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	v.add_child(name_row)
	_who = UiStyle.label("", 14, UiStyle.DIM)
	_who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.add_child(_who)
	_post_button = Button.new()
	_post_button.pressed.connect(func() -> void:
		await _post_pending()
		_load_board())
	name_row.add_child(_post_button)
	var bottom := HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override("separation", 8)
	var mine := Button.new()
	mine.text = "Race my best"
	mine.pressed.connect(func() -> void:
		_chosen = {}
		_update_ghost_line())
	bottom.add_child(mine)
	var close := Button.new()
	close.text = "Close"
	close.custom_minimum_size.x = 140
	close.pressed.connect(close_leaderboard)
	bottom.add_child(close)
	var bm := MarginContainer.new()
	bm.add_theme_constant_override("margin_top", 6)
	bm.add_child(bottom)
	v.add_child(bm)
	_board_layer.hide()
	_board.visible = false


## The board for this map's track (community maps only).
func open_leaderboard() -> void:
	if track.is_empty() or not track.ranked:
		return
	_board_paused_game = not get_tree().paused
	get_tree().paused = true
	_board_layer.show()
	_board.visible = true
	_load_board()


func close_leaderboard() -> void:
	_board_layer.hide()
	_board.visible = false
	if _board_paused_game:
		get_tree().paused = false
	_board_paused_game = false


func _input(event: InputEvent) -> void:
	if _board and _board.visible and (event.is_action_pressed("ui_cancel") or event.is_action_pressed("menu")):
		close_leaderboard()
		get_viewport().set_input_as_handled()


func _load_board() -> void:
	var id: String = track.id
	_board_title.text = String(track.name).to_upper()
	var best := _local_best(false)
	_board_sub.text = "Your best here: %s" % (fmt(int(best.ms)) if not best.is_empty() else "no finish yet")
	if _apart():
		_board_sub.text += "  ·  %s: your times don't go on this board" % _apart_name()
	_update_ghost_line()
	for c in _board_rows.get_children():
		c.queue_free()
	_who.text = ("Posting as %s" % Account.user_name) if Account.signed_in() else "Sign in (profile button on the home screen) to post times"
	_post_button.text = "Post %s" % fmt(int(_pending.ms)) if not _pending.is_empty() else ""
	_post_button.visible = not _pending.is_empty() and Account.signed_in()
	_board_status.text = "Loading…"
	var r := await _request(HTTPClient.METHOD_GET, "/api/times?track=%s&limit=50" % id.uri_encode())
	if not _board.visible or track.is_empty() or track.id != id:
		return
	if not r[0]:
		_board_status.text = str(r[2].get("error", "could not load the leaderboard"))
		return
	var times: Array = r[2].get("times", [])
	_board_status.text = "No times yet: be the first." if times.is_empty() else "%d riders" % int(r[2].get("total", times.size()))
	var me := Account.user_name
	if int(r[2].get("version", 0)) > int(track.get("version", 1)):
		_board_status.text += "  ·  Its maker updated this map: download it again from Community to post times."
	var top := int(times[0].ms) if not times.is_empty() else 0
	for e: Dictionary in times:
		_board_rows.add_child(_board_row(e, top, e.name == me))


func _board_row(e: Dictionary, top: int, mine: bool) -> Control:
	var row := PanelContainer.new()
	row.add_theme_stylebox_override("panel", UiStyle.box(UiStyle.ROW_ON if mine else UiStyle.ROW, mine))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	row.add_child(h)
	var rank := UiStyle.label("#%d" % int(e.rank), 16, UiStyle.ACCENT_TEXT if int(e.rank) <= 3 else UiStyle.DIM)
	rank.custom_minimum_size.x = 44
	h.add_child(rank)
	var n := UiStyle.label(str(e.name), 16, Color.WHITE)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	n.clip_text = true
	h.add_child(n)
	var gap := UiStyle.label("" if int(e.ms) == top else "+%.2f" % ((int(e.ms) - top) / 1000.0), 13, UiStyle.DIM)
	gap.custom_minimum_size.x = 60
	gap.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(gap)
	var time := UiStyle.label(fmt(int(e.ms)), 16, Color.WHITE)
	time.custom_minimum_size.x = 76
	time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	h.add_child(time)
	var race := Button.new()
	race.text = "Race ghost"
	race.add_theme_font_size_override("font_size", 13)
	race.pressed.connect(func() -> void: _pick_ghost(e))
	h.add_child(race)
	return row


func _pick_ghost(e: Dictionary) -> void:
	if _moto():
		_board_status.text = "These ghosts ride bicycles: pick a bicycle in the Garage to race them."
		return
	if _apart():
		_board_status.text = "These ghosts ride in normal gravity: set it back to 100% to race them."
		return
	_board_status.text = "Downloading %s's ghost…" % e.name
	var r := await _request(HTTPClient.METHOD_GET, "/api/times/%d/ghost" % int(e.id), null, true)
	if not r[0]:
		_board_status.text = "Could not get that ghost."
		return
	var data := decode(r[2])
	if data.is_empty():
		_board_status.text = "That ghost could not be read."
		return
	_chosen = {"name": str(e.name), "ghost": data}
	_board_status.text = "Racing %s's ghost (%s). Close this and ride through the start gate." % [e.name, fmt(int(e.ms))]
	_update_ghost_line()


func _update_ghost_line() -> void:
	if not _chosen.is_empty() and not _apart():
		_board_ghost.text = "Ghost: %s" % _chosen.name
	else:
		_board_ghost.text = "Ghost: your best" if not _local_best().is_empty() else "Ghost: none yet (finish once)"


# ================================================================== posting

func _post_pending() -> void:
	if _pending.is_empty():
		return
	var run := _pending
	_finish_post.text = "Posting…"
	var r := await _request(HTTPClient.METHOD_POST, "/api/times", {
		"track": run.track, "version": run.version, "ms": run.ms, "splits": run.splits,
		"ghost": Marshalls.raw_to_base64(run.ghost)})
	if not r[0]:
		_finish_post.text = "Not posted: %s" % str(r[2].get("error", "server unreachable"))
		return
	if _pending == run:
		_pending = {}
	var res: Dictionary = r[2]
	if bool(res.get("improved", false)):
		_finish_post.text = "Leaderboard: #%d of %d" % [int(res.rank), int(res.total)]
	else:
		_finish_post.text = "Your leaderboard best is still %s  (#%d of %d)" % [fmt(int(res.best)), int(res.rank), int(res.total)]


## [ok, status, parsed JSON (or raw bytes)]: through the signed-in account.
func _request(method: int, path: String, body: Variant = null, raw := false) -> Array:
	return await Account.request(self, method, path, body, raw)
