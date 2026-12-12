extends RefCounted

const RideReplay := preload("res://scripts/ride_replay.gd")
## Dev check of the replay picture: `-- --autotest <dir> --tour --look-tour [--tag name]`.
## Rides a few seconds, opens the replay, pauses on the rider and saves one screenshot per
## lens / look / camera combination, so lens and look sharpness can be compared before and after.

## [camera, lens, look]
const SHOTS := [
	[0, 0, 0], [0, 0, 1], [0, 0, 2], [0, 0, 3], [0, 0, 4], [0, 0, 5], [0, 0, 6], [0, 0, 7],
	[0, 1, 0], [0, 2, 0], [0, 4, 0], [0, 7, 0], [0, 8, 0], [0, 9, 0],
	[5, 0, 0], [5, 1, 0], [5, 8, 4], [3, 0, 0], [3, 1, 0], [6, 9, 1],
]
const OPEN_T := 6.0
const STEP_T := 0.5


static func step(m: Node, t: float, delta: float) -> void:
	var replay = m.replay
	if not replay.active:
		m.bike.in_throttle = 1.0 if t > 0.3 else 0.0
		m.bike.in_steer = sin(t * 0.7) * 0.15
		replay.record(delta, m.ragdoll)
	if t >= OPEN_T and t - delta < OPEN_T:
		m.hud.hide()
		replay.open(m.ragdoll)
	if t < OPEN_T + 0.5:
		return
	var i := int(floorf((t - OPEN_T - 0.5) / STEP_T))
	var phase := fmod(t - OPEN_T - 0.5, STEP_T)
	if i >= SHOTS.size():
		# back to riding: the live view must draw its 3D again
		var after := t - OPEN_T - 0.5 - SHOTS.size() * STEP_T
		if replay.active:
			replay.close()
			m.hud.show()
		if after >= 0.4 and after - delta < 0.4:
			m._save_shot.call_deferred("%s/live_after_close.png" % m._auto_dir)
			print("LOOKTOUR closed disable_3d=%s" % m.get_viewport().disable_3d)
		if after > 0.8:
			m.get_tree().quit()
		return
	var s: Array = SHOTS[i]
	if delta > 0.15:
		print("SLOW t=%.2f shot=%d delta=%.3f buf=%s" % [t, i, delta, replay._buf.size])
	if phase < delta * 1.5:
		replay._set_playing(false)
		replay._hide_ui = true
		replay._set_camera(s[0])
		replay._set_lens(s[1])
		replay._set_look(s[2])
		replay._seek(4.0)
		replay._toast_t = 0.0
	var mid := STEP_T * 0.7
	if phase >= mid and phase - delta < mid:
		var args := OS.get_cmdline_user_args()
		var tag := args[args.find("--tag") + 1] if args.has("--tag") else "shot"
		var name := "%s/%s_%02d_cam%d_lens-%s_look-%s.png" % [m._auto_dir, tag, i, s[0],
			String(RideReplay.LENSES[s[1]]).replace(" ", ""), String(RideReplay.LOOKS[s[2]]).replace(" ", "").replace("&", "")]
		m._save_shot.call_deferred(name)
		print("LOOKTOUR %s fps=%d buffer=%s ss=%.2f" % [name.get_file(), Engine.get_frames_per_second(), replay._buf.size, replay._supersample])
