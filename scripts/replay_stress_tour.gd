extends RefCounted
## Dev check of the whole replay editor: `-- --autotest <dir> --tour --replay-stress [--map N] [--home] [--long]`.
## Rides 8 s, then uses every look, lens, frame, camera and edit once, printing each step and its longest frame,
## saves a clip, a photo and (web) a video, and reopens it a few times. --home: at the map's own start;
## --long: as if you'd ridden the full 10 minutes.
static var q: Array = []
static var i := -1
static var wait := 0.0
static var t0 := 0
static var last := 0
static var worst := 0
static var label := ""
static func step(m: Node, t: float, delta: float) -> void:
	var r = m.replay
	var now := Time.get_ticks_msec()
	if last > 0: worst = maxi(worst, now - last)
	last = now
	if OS.get_cmdline_user_args().has("--home") and t - delta < 0.5 and t >= 0.5: m.bike.reset_to(m.terrain.spawn_transform(), Vector3.ZERO)
	if not r.active and i < 0:
		m.bike.in_throttle = 1.0 if t > 0.3 else 0.0
		r.record(delta, m.ragdoll)
		if t >= 4.0 and t - delta < 4.0: m.reset_bike()
		if t < 8.0: return
		_build(m, r); i = 0; worst = 0
		print("WS graphics style %d msaa %d scale %.2f win %s" % [int(m.hud.settings.get("gfx_style", -1)), m.get_viewport().msaa_3d, m.get_viewport().scaling_3d_scale, m.get_viewport().get_visible_rect().size])
	wait -= 1.0
	if wait > 0.0: return
	if label != "": print("WS   done %-28s worst frame %d ms  static %.0f MB  video %.0f MB  nodes %d" % [label, worst, OS.get_static_memory_usage() / 1048576.0, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])
	if i >= q.size():
		print("WS ALL DONE")
		wait = 1e9
		if not OS.has_feature("web"):      # (a browser tab can lock up while the engine shuts down; players have no Quit there)
			m.get_tree().quit()
		return
	label = q[i][0]; print("WS > ", label); worst = 0; last = Time.get_ticks_msec(); wait = q[i][2]
	(q[i][1] as Callable).call(); i += 1
static func _add(n: String, c: Callable, frames := 12) -> void: q.append([n, c, float(frames)])
static func _build(m: Node, r: Object) -> void:
	if OS.get_cmdline_user_args().has("--long"):
		var src: Array = r._runs[0].frames.duplicate()
		for run in r._runs:
			while run.frames.size() < 9000:
				var f = src[run.frames.size() % src.size()]
				var g = r.Frame.new()
				for k in ["bike_pose", "rider_pose", "heading", "speed", "crashed", "steer", "body", "susp", "head", "chest", "head_basis", "audio", "dust"]: g.set(k, f.get(k))
				g.parts = f.parts.duplicate(); g.bones = f.bones.duplicate()
				run.frames.append(g)
		print("WS LONG runs %d frames %s parts %d bones %d" % [r._runs.size(), r._runs.map(func(x): return x.frames.size()), src[0].parts.size(), src[0].bones.size()])
	_add("open", func() -> void: m.hud.hide(); r.open(m.ragdoll), 40)
	for k in r.LOOKS.size(): _add("look " + r.LOOKS[k], r._set_look.bind(k))
	_add("look clean", r._set_look.bind(0))
	for k in r.LENSES.size(): _add("lens " + r.LENSES[k], r._set_lens.bind(k))
	_add("lens auto", r._set_lens.bind(0))
	for k in r.FRAMES.size(): _add("frame " + r.FRAMES[k], func() -> void: r._fx.frame = k)
	_add("frame full", func() -> void: r._fx.frame = 0)
	for k in r.CAMERAS.size(): _add("cam " + r.CAMERAS[k], r._set_camera.bind(k))
	_add("cam chase", r._set_camera.bind(0))
	_add("dof", func() -> void: r._fx.dof = 1)
	_add("dof off", func() -> void: r._fx.dof = 0)
	_add("fx panel", r._toggle_fx_panel); _add("fx panel off", r._toggle_fx_panel)
	_add("line", func() -> void: r._show_line = true); _add("bars", func() -> void: r._bars = true)
	_add("editor", r._toggle_editor, 30)
	_add("split", func() -> void: r._seek_prog(2.0); r._split_here())
	_add("crossfade", func() -> void: r._seq[1].tr = r.TR_CROSSFADE; r._seq[1].td = 1.0; r._seq_changed(); r._seek_prog(1.2); r._set_playing(true), 90)
	_add("whip etc", func() -> void: r._seq[1].tr = 4; r._seq_changed(); r._seek_prog(1.2); r._set_playing(true), 90)
	_add("title", func() -> void: r._add_title(), 20)
	_add("key", func() -> void: r._seek_prog(0.5); r._add_key(), 20); _add("key2", func() -> void: r._seek_prog(2.5); r._add_key(), 20)
	_add("key menu", func() -> void: r._key_menu(0, Vector2(300, 300)), 20); _add("go to key", r._go_to_key.bind(0), 20)
	_add("auto edit", r._auto_edit, 90); _add("undo", r._undo_edit)
	_add("menu", r._open_menu, 20); _add("menu video", r._open_menu.bind("main", "video"), 20)
	_add("saved list", r._show_saved, 20)
	_add("save clip", r._save_clip, 20); _add("photo", r._take_photo, 30)
	_add("saved list2", r._show_saved, 20)
	if OS.get_cmdline_user_args().has("--edit-loop"):      # ("Edit the map from here", over and over, anywhere in the ride)
		q.clear()
		var kept: Array = r._runs.duplicate()
		for k in 60:
			_add("open %d" % k, func() -> void:
				r._runs.assign(kept); m.hud.hide(); r.open(m.ragdoll), 30)
			_add("edit %d" % k, func() -> void:
				r._seek_prog(randf() * r._seq_total); print("WS AT %.2f" % r._playhead); r._edit_here(), 45)
			_add("back %d" % k, func() -> void: m.build.exit(), 20)
		return
	if OS.get_cmdline_user_args().has("--formats"):      # (each format the browser has, a video apiece)
		q.clear()
		_add("open", func() -> void: m.hud.hide(); r.open(m.ragdoll), 90)
		_add("keep", func() -> void: r._keep_prog(1.0, 6.0); r._seq_changed())
		for f in ["h264", "hevc", "av1", "vp9", "vp8"]:
			_add("video " + f, func() -> void:
				var has := WebVideo.formats().any(func(x: Dictionary) -> bool: return x.id == f)
				print("WS FORMAT %s %s" % [f, has])
				if has: r._web_format = f; r._record_video(), 900)
			_add("state " + f, func() -> void: print("WS STATE %s frames %s dropped %s error %s" % [WebVideo.state(), WebVideo._eval("window.mtbRec.frames"), WebVideo._eval("window.mtbRec.dropped"), WebVideo.error()]), 30)
		_add("video page", func() -> void: r._open_menu("video"), 60)
		return
	_add("video", r._record_video, 4000 if OS.get_cmdline_user_args().has("--long") else 1500)
	for k in 6:
		_add("close %d" % k, r.close, 20); _add("reopen %d" % k, func() -> void: r.open(m.ragdoll), 30)
	_add("edit here", r._edit_here, 60)
