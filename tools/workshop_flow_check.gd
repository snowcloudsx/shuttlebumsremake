extends SceneTree
## XDG_DATA_HOME=$(mktemp -d) godot --headless --audio-driver Dummy --fixed-fps 60 -s tools/workshop_flow_check.gd -- --flow-check
const Lines := preload("res://scripts/editor_lines.gd")
var failures := 0

func check(name: String, good: bool) -> void:
	print("FLOW ", "ok " if good else "FAIL ", name)
	failures += int(not good)

func _initialize() -> void:
	if not OS.get_cmdline_user_args().has("--flow-check") or FileAccess.file_exists(Terrain.SAVE_PATH):
		quit(2)
		return
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"
	Account.token = ""
	Projects.open_flat_grass()
	change_scene_to_file("res://main.tscn")
	while current_scene == null or current_scene._loader == null:
		await process_frame
	while current_scene._loader != null:
		await process_frame
	var m := current_scene
	var h: Hud = m.hud
	if h._input_ask:
		h._input_ask.queue_free()
		h._input_ask = null
	h.show_main_menu()
	h._main.ride_pressed.emit()
	for i in 10:
		await process_frame
	m._enter_build()
	for i in 8:
		await process_frame
	var b: BuildMode = m.build
	var t: Terrain = m.terrain
	var original := t.heights.duplicate()
	var turn := PackedVector3Array([Vector3(-80,0,0),Vector3.ZERO,Vector3(0,0,4),Vector3(-60,0,4)])
	var overshoot := 0.0
	for v in Lines.trail_curve(turn):
		overshoot = maxf(overshoot,v.x)
	check("bounded hairpin",overshoot <= 0.6)
	b.select_tool(Terrain.Tool.PATH)
	b._begin_edit()
	b.points = turn.duplicate()
	b._finish_edit()
	var ui = b._ui
	check("simple settings",ui._rows.width.visible and not ui._rows.max_grade.visible)
	ui._more.pressed.emit()
	check("details expand",ui._rows.max_grade.visible)
	b._begin_edit()
	b._insert_trail_point(Vector3(-40,0,1))
	b._finish_edit()
	check("insert between anchors",b.selected_point==1 and b.points.size()==5 and b.points[2]==Vector3.ZERO)
	b.undo_edit()
	check("undo insert",b.points==turn)
	for i in 160:
		b.tracer.kept.append(Vector3(i*0.5,3.0,40+sin(i*0.065)*6.0))
	b.tracer.kept_air.resize(b.tracer.kept.size())
	b.trace_to_trail()
	check("trace simplified",b.can_build() and b.points.size() < 30 and b.points.size()>5)
	var route := b.points.duplicate()
	b.undo_edit()
	check("undo kept draft",b.points == turn)
	b.redo_edit()
	check("redo trace",b.points == route)
	b.set_field("roller_h",0.65)
	b._update_preview()
	check("preview stays temporary",t.heights==original and b._analysis.has("speeds"))
	var preview: PackedVector3Array = b._analysis.line.duplicate()
	await process_frame
	var click := InputEventMouseButton.new()
	click.position = b._ui._graph.size*0.5
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	b._ui._graph._gui_input(click)
	check("profile picks route",absf(b.focus.x-40.0)<4)
	b.commit_draft()
	var error := 0.0
	for v in preview:
		error = maxf(error,absf(v.y-t.get_height(v.x,v.z)))
	check("preview vs built %.3f m" % error,error < 0.04 and t.heights!=original)
	b.undo_edit()
	check("terrain undo",t.heights==original)
	b.select_tool(Terrain.Tool.JUMP)
	b.points = PackedVector3Array([Vector3(-12,0,0),Vector3.ZERO,Vector3(10,0,0)])
	b.set_field("rise",1.5)
	b.set_field("lip_angle",28.0)
	b.set_field("fit_speed",40.0)
	var lengths := []
	for shape in [2,0,3]:
		b.set_field("gap_shape",shape)
		lengths.append(b._dirt_items()[1].point.x)
	check("step-up < gap < step-down "+str(lengths),lengths[0]<lengths[1] and lengths[1]<lengths[2])
	b.set_field("gap_shape",0)
	b.set_field("fit_speed",0.0)
	b.set_field("gap_shape",1)
	b._update_preview()
	var table: PackedVector3Array = b._analysis.line
	var level := true
	for i in range(1,table.size()):
		if table[i].x <= table[i-1].x or table[i].y > 1.55:
			print("FLOW table ",table[i-1], " to ", table[i])
			level = false
	check("tabletop has no overlapping mound or backtrack",level)
	b.set_field("gap_shape",0)
	for speed in [5,32,45,55]:
		b.set_field("run_in",float(speed))
		b._update_preview()
		var report := b._analysis
		print("FLOW preview ",speed," ",report.outcome," peak ",report.speed)
		for f: Dictionary in report.flights:
			print("FLOW flight ",f.get("point")," at ",f.launch_speed*3.6," ",f.get("warning","")," ",f.get("crash",""))
		if speed==5: check("stop point",report.has("stop"))
		if speed==45: check("launch detected",not report.flights.is_empty())
	b.set_field("run_in",45.0)
	b.points.resize(2)
	b._ui.sync()
	check("guide to landing",ui._fit.visible and not ui._build_ride.visible and "3/3" in ui._draft_note.text)
	var rides := b.test_count
	b.build_and_ride()
	check("no stale test on incomplete draft",b.active and b.test_count==rides)
	ui._fit.pressed.emit()
	check("two-click landing",b.points.size()==3 and b.can_build())
	b._update_preview()
	print("FLOW ",b._analysis.comparison)
	check("fitted on slope","45 on slope" in b._analysis.comparison)
	var predicted: Vector3 = b._analysis.flights[0].point if not b._analysis.flights.is_empty() else Vector3.INF
	for f: Dictionary in b._analysis.flights:
		print("FLOW fitted ",b.points[-1]," hit ",f.get("point")," ",f.get("warning",""))
	for size in [Vector2i(1280,720), Vector2i(1024,768), Vector2i(1366,768)]:
		root.size = size
		for i in 12:
			await process_frame
		check("graph clears sidebar "+str(size),not ui._profile_panel.get_global_rect().intersects(ui._side.get_global_rect()))
		check("shortcuts clear sidebar "+str(size),not ui._prompts.get_global_rect().intersects(ui._side.get_global_rect()))
		check("actions fit "+str(size),ui._build_ride.is_visible_in_tree() and root.get_visible_rect().encloses(ui._side.get_global_rect()) and root.get_visible_rect().encloses(ui._build_ride.get_global_rect()))
	var estimate := float(b._analysis.air)
	ui._build_ride.pressed.emit()
	check("build and ride",not b.active and b.test_count==rides+1 and b.points.is_empty())
	var airtime := 0.0
	var landing := Vector3.ZERO
	var bike: Bike = m.bike
	for k in 420:
		await physics_frame
		if bike.since_ground>airtime:
			airtime = bike.since_ground
			landing = bike.global_position
		if bike.is_crashed or bike.global_position.x > 22: break
	print("FLOW actual ",airtime," ",landing," crashed ",bike.is_crashed)
	check("test ride landed",airtime>0.15 and not bike.is_crashed and bike.since_ground<airtime)
	check("touchdown within one bike length",absf(predicted.x-landing.x)<Bike.WHEELBASE)
	check("airtime within 0.2 s",absf(estimate-airtime)<0.2)
	print("FLOW checks ",failures)
	quit(int(failures>0))
