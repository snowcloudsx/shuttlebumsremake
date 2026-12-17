extends RefCounted
## Dev check of the replay clip editor: `-- --autotest <dir> --tour --editor-tour`.
## Rides two runs, opens the replay and drives the editor (marks, keep, split, add, move,
## transitions, titles, undo, save + reload); prints the clips after each step and saves screenshots.

const OPEN_T := 9.0


static func _state(r: Object, what: String) -> void:
	var segs := []
	for c: Dictionary in r._seq:
		segs.append("[%.2f-%.2f tr%d]" % [c.a, c.b, c.tr])
	print("EDTOUR %-22s clips=%d total=%.2f titles=%d  %s" % [what, r._seq.size(), r._seq_total, r._titles.size(), " ".join(segs)])


static func step(m: Node, t: float, delta: float) -> void:
	var r = m.replay
	if not r.active:
		m.bike.in_throttle = 1.0 if t > 0.3 else 0.0
		m.bike.in_steer = sin(t * 0.7) * 0.15
		r.record(delta, m.ragdoll)
	if t >= 4.5 and t - delta < 4.5:
		m.reset_bike()
	var steps := {
		OPEN_T: func() -> void:
			m.hud.hide()
			r.open(m.ragdoll)
			r._set_playing(false)
			r._toggle_editor()
			_state(r, "open"),
		OPEN_T + 0.6: func() -> void:
			r._seek_prog(1.0)
			r._mark_in()
			r._seek_prog(6.0)
			r._mark_out()
			r._seek_prog(3.0),
		OPEN_T + 1.2: func() -> void:
			r._keep_selection()
			_state(r, "keep 1..6"),
		OPEN_T + 1.6: func() -> void:
			r._seek_prog(2.0)
			r._split_here()
			_state(r, "split at 2"),
		OPEN_T + 2.0: func() -> void:
			r._add_run(0)
			_state(r, "add run 1"),
		OPEN_T + 2.4: func() -> void:
			r._move_seg(2, 0)
			_state(r, "move 3 to front"),
		OPEN_T + 2.8: func() -> void:
			r._seq[1].tr = r.TR_CROSSFADE
			r._seq[1].td = 1.0
			r._seq[2].tr = r.TR_DIP_BLACK
			r._seq[2].td = 1.0
			r._seq_changed()
			r._seek_prog(r._seq_starts[1] - 0.6)
			r._add_title()
			r._titles[-1].text = "Loam test title"
			r._select("seg", 1)
			_state(r, "transitions + title"),
		OPEN_T + 3.3: func() -> void:
			r._seek_prog(r._seq_starts[1] - 0.3)
			r._set_playing(true),
		OPEN_T + 6.0: func() -> void:
			r._set_playing(false)
			r._delete_seg(0)
			_state(r, "delete clip 1")
			r._undo_edit()
			_state(r, "undo"),
		OPEN_T + 6.4: func() -> void:
			r._seek_prog(0.2)
			r._mark_slow()
			r._seek_prog(1.4)
			r._mark_slow()
			var long: int = r._count_render_frames(30)
			r._set_slow_speed(0, 0.15)
			var longer: int = r._count_render_frames(30)
			r._undo_edit()
			var undone: float = r._slow[0].z
			r._set_slow_speed(0, 0.15)
			print("EDTOUR slow-mo frames %d -> %d, undone to x%.2f" % [long, longer, undone])
			r._save_clip()
			var path: String = r.list_saved()[0]
			var n: int = r._seq.size()
			var total: float = r._seq_total
			r.open_saved(path, m.ragdoll)
			r._set_playing(false)
			_state(r, "reloaded")
			print("EDTOUR slow-mo speed kept ok=%s" % [r._slow.size() == 1 and is_equal_approx(r._slow[0].z, 0.15)])
			print("EDTOUR reload ok=%s (clips %d vs %d, total %.2f vs %.2f)" % [
				n == r._seq.size() and absf(total - r._seq_total) < 0.1, r._seq.size(), n, r._seq_total, total]),
		OPEN_T + 6.6: func() -> void:
			# an old (v2) clip: trim + a removed section become clips
			var seq: Array = r._seq_from_file({"trim": Vector2(1.0, 4.0), "removed": [Vector2(2.0, 2.5)]})
			print("EDTOUR v2 convert %s (want [1-2] [2.5-4])" % [seq.map(func(c: Dictionary) -> String: return "[%.1f-%.1f]" % [c.a, c.b])]),
		OPEN_T + 6.65: func() -> void:
			r._slow_menu(0, Vector2(500, 560)),
		OPEN_T + 6.9: func() -> void:
			r._toggle_editor()
			r._append_saved(r.list_saved()[0])
			_state(r, "append saved"),
	}
	for k: float in steps:
		if t >= k and t - delta < k:
			steps[k].call()
	# screenshots: the editor, mid-crossfade (playing), the dip, the title
	for sh: Array in [[OPEN_T + 0.4, "editor_open"], [OPEN_T + 2.9, "editor_edited"], [OPEN_T + 3.55, "crossfade"],
			[OPEN_T + 6.8, "slow_menu"], [OPEN_T + 7.3, "after_append"]]:
		if t >= sh[0] and t - delta < sh[0]:
			m._save_shot.call_deferred("%s/ed_%s.png" % [m._auto_dir, sh[1]])
	if r.active and r._playing:
		var tr: Dictionary = r._transition_state()
		if float(tr.xfade) > 0.3 and float(tr.xfade) < 0.7 and not r.has_meta("shot_x"):
			r.set_meta("shot_x", true)
			print("EDTOUR mid crossfade xfade=%.2f" % tr.xfade)
			m._save_shot.call_deferred("%s/ed_xfade_mid.png" % m._auto_dir)
		if float(tr.fade) > 0.4 and not r.has_meta("shot_d"):
			r.set_meta("shot_d", true)
			print("EDTOUR dip fade=%.2f" % tr.fade)
			m._save_shot.call_deferred("%s/ed_dip.png" % m._auto_dir)
	if t >= OPEN_T + 7.6 and t - delta < OPEN_T + 7.6:
		if OS.get_cmdline_user_args().has("--render-test"):
			# a short phone-shaped video with a crossfade in it, through the real render path
			r._fx.frame = 1
			r._keep_prog(0.5, 3.0)
			r._seq_changed()
			r._render_size = 2
			r._render_ultra = false
			r._start_render("%s/test_phone.mp4" % ProjectSettings.globalize_path(m._auto_dir))
			print("EDTOUR render started pid=%d frames=%d size=%s" % [r._render_pid, r._render_total, r._render_frame_size()])
		else:
			m.get_tree().quit()
	if t > OPEN_T + 8.0 and r._render_pid < 0:
		var out := "%s/test_phone.mp4" % ProjectSettings.globalize_path(m._auto_dir)
		if FileAccess.file_exists(out):
			print("EDTOUR render done %s bytes=%d result=%s" % [out, FileAccess.open(out, FileAccess.READ).get_length(),
				FileAccess.get_file_as_string(r.RENDER_DIR.path_join("result.txt"))])
		m.get_tree().quit()
	if t > OPEN_T + 400.0:
		m.get_tree().quit()
