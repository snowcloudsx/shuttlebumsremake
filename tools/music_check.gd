extends SceneTree
## Exercise the built-in playlist without --autotest. Use a scratch XDG_DATA_HOME and Dummy audio.
var failures := 0


func expect(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	Account.ensure_loaded()
	Account.server = "http://127.0.0.1:9"
	var main := load("res://main.tscn").instantiate() as Node
	root.add_child(main)
	current_scene = main
	while not main.get("hud") or LoadingScreen.up:
		await process_frame
	var hud: Hud = main.hud
	expect(main.music != null and main.music_index == 0, "CHECK first track")
	expect(not main._music_riding, "CHECK riding off by default")
	hud._toggles["music_riding"].button_pressed = true
	expect(main._music_riding, "CHECK live riding toggle")
	hud._now_page.visible = true
	for i in main.MUSIC_TRACKS.size():
		hud._update_screen(0.0)
		expect(main.music_index == i and hud._now_title.text == main.MUSIC_TRACKS[i].title, "CHECK title")
		expect(main.music.stream.get_length() > 80.0 and not main.music.stream.loop, "CHECK playable track")
		hud._music_skip(1)
	expect(main.music_index == 0, "CHECK wrap")
	hud._music_play_pause()
	main._update_music(2.0)
	hud._music_skip(-1)
	expect(main.music_index == 2 and main.music.stream_paused, "CHECK paused reverse wrap")
	hud._music_play_pause()
	main._music_fade = 1.0
	main.music.stream_paused = false
	main.music.seek(main.music.stream.get_length() - 0.2)
	await create_timer(1.0).timeout
	expect(main.music_index == 0, "CHECK automatic advance")
	print("Music failures ", failures)
	quit(int(failures > 0))
