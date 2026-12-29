extends "res://tools/ten_stitches/ride.gd"
## The timing on Ten Stitches: takes the bike down the line (held, 14 m/s) twice past the start gate, every checkpoint
## and the finish, and prints what Race made of it; then the map's name, key, start flags, a save and a Workshop dig.
##   godot --headless --fixed-fps 60 --path . -s tools/ten_stitches/race_check.gd        (XDG_DATA_HOME = a test folder;
##   again with -- --reload on the same folder: did it keep?)
var bad := 0


func ok(what: String, good: bool, note := "") -> void:
	print("  %s %s%s" % ["ok  " if good else "FAIL", what, "  (" + note + ")" if note != "" else ""])
	bad += 0 if good else 1


func pass_down(speed: float) -> Dictionary:
	var race: Race = main.race
	var seen := {"began": -1.0, "splits": 0, "time": 0.0, "arches": 0, "ghost": false}
	bike.freeze = true
	var s := 6.0
	race._prev = Vector3.INF
	while s < line.size() - 2.0 and not race._finish.visible:
		var k := int(s)
		var p := line[k].lerp(line[k + 1], s - k) + Vector3.UP * 0.6
		bike.global_position = p
		race.tick(1.0 / 60.0)
		if seen["began"] < 0.0 and not race._run.is_empty():
			seen["began"] = s
		if not race._run.is_empty():
			seen["splits"] = maxi(seen["splits"], int(race._run.next))
			seen["time"] = float(race._run.t)
		seen["arches"] = maxi(seen["arches"], race._gates_root.get_child_count())
		seen["ghost"] = seen["ghost"] or race._ghost.visible
		s += speed / 60.0
		if int(s * 4.0) % 40 == 0:
			await process_frame
	seen["finished"] = race._finish.visible
	seen["end"] = s
	seen["ghost_file"] = race._local_ghost().has("frames")
	return seen


func _go() -> void:
	if not await start():
		quit(1)
		return
	build_line(PackedStringArray())
	line = src["line"]
	var t: Terrain = main.terrain
	var race: Race = main.race
	if a.has("--reload"):          # (a second launch on the same test folder: is the dig still there, and only the dig?)
		var spot := line[700]
		var k := (roundi(spot.z) + Terrain.HALF) * Terrain.N + roundi(spot.x) + Terrain.HALF
		ok("the dig is still there", t.heights[k] < t._original_heights[k] - 0.3, "%.2f, was %.2f" % [t.heights[k], t._original_heights[k]])
		ok("nothing else changed", t._modified.size() < 40, "%d points" % t._modified.size())
		ok("still timed", race.tracks().size() == 1)
		ok("rocks and signs built", main.get_node("TenStitches/Signs").get_child_count() > 30)
		Projects.open_world(Terrain.Style.FOREST)
		ok("the Forest world opens its own map", not Projects.on_stitches() and Projects.world_here() == Terrain.Style.FOREST)
		Projects.open_stitches()
		ok("and back", Projects.on_stitches())
		print("RELOAD CHECK: %s" % ("all good" if bad == 0 else "%d bad" % bad))
		quit(bad)
		return
	ok("map title", t.map_title() == TenStitches.TITLE, t.map_title())
	ok("trail on the map", race.tracks().size() == 1 and int(race.tracks()[0].diff) == 3, str(race.tracks()))
	ok("start flags", (t.editor_data["spawns"] as Array).size() == 12, str((t.editor_data["spawns"] as Array).size()))
	var m := Race.map_identity(t)
	ok("room name", m.name == TenStitches.TITLE, "%s %s" % [m.name, m.key])
	for n in 2:
		var r := await pass_down(14.0 + 2.0 * n)
		ok("run %d: starts at the gate" % (n + 1), absf(r["began"] - 14.0) < 1.5, "%.1f m" % r["began"])
		ok("run %d: 8 checkpoints" % (n + 1), r["splits"] == 8, str(r["splits"]))
		ok("run %d: finishes" % (n + 1), r["finished"], "%.1f s at %.0f m" % [r["time"], r["end"]])
		ok("run %d: no arches over the trail" % (n + 1), r["arches"] == 0)
		ok("run %d: ghost kept" % (n + 1), r["ghost_file"], "ghost shown on the way: %s" % r["ghost"])
		race.leave()
		race._finish.hide()
		await process_frame
	# rewound half way (rewind.gd): not timed any more
	var best: int = race._local_best().get("ms", -1)
	race._prev = Vector3.INF
	for k in range(6, 60):
		bike.global_position = line[k] + Vector3.UP * 0.6
		race.tick(1.0 / 14.0)
	var timing := not race._run.is_empty()
	race.on_rewind()
	ok("rewinding ends a timed run", timing and race._run.is_empty() and int(race._local_best().get("ms", -1)) == best, "timing %s" % timing)
	race.leave()
	# the Workshop's Select tool leaves it alone
	ok("Select can't grab the built-in trail", TrailRecords.pick(t, line[300]) == "")
	# dig a hole on the trail, save, read it back: the dig is there, the rest is the trail's own
	var at := line[700]
	var c := (roundi(at.z) + Terrain.HALF) * Terrain.N + roundi(at.x) + Terrain.HALF
	var was := t.heights[c]
	var before := t._modified.size()
	var other := t.get_height(line[400].x, line[400].z)
	for n in 30:
		t.apply_brush(at, 2.0, 2.0, Terrain.Tool.LOWER, 1.0 / 60.0)
	print("  dig: height %.2f -> %.2f, changed points %d -> %d" % [was, t.heights[c], before, t._modified.size()])
	ok("the dig took", t.heights[c] < was - 0.3 and t._modified.size() > before)
	ok("saves", t.save_edits())
	ok("the trail elsewhere is untouched", is_equal_approx(other, t.get_height(line[400].x, line[400].z)))
	print("RACE CHECK: %s" % ("all good" if bad == 0 else "%d bad" % bad))
	quit(bad)
