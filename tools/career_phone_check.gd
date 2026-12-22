extends SceneTree
## The career phone by itself, no world: chapter 2's screens driven with a controller's buttons.
##   Godot --path . --audio-driver Dummy -s tools/career_phone_check.gd -- <dir for pictures> [--old <file>]
## (two separate runs: chapter 2's screens, or with --old, chapter 1's; they can go side by side)
## The texts here are test words, not the script's. --old <a copy of an earlier career_phone.gd>:
## chapter 1's screens must come out the same as that one drew them (within 2 levels of 255).

var career: Career
var phone: Node
var dir := ""
var bad := 0
var seen := []


func _initialize() -> void:
	_go()


func _go() -> void:
	var a := OS.get_cmdline_user_args()
	dir = a[0]
	DirAccess.make_dir_recursive_absolute(dir)
	var bg := ColorRect.new()
	bg.color = Color("#39423c")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	await process_frame
	var e := InputEventJoypadButton.new()        # (as main.gd binds it)
	e.button_index = JOY_BUTTON_A
	InputMap.action_add_event("ui_accept", e)
	if a.has("--old"):
		await _chapter1(a[a.find("--old") + 1])
	else:
		await _chapter2()
	print("PHONE CHECK: %s" % ("ALL OK" if bad == 0 else "%d BAD" % bad))
	quit(1 if bad else 0)


func _ok(what: String, good: bool) -> void:
	print("PHONE %s  %s" % ["ok " if good else "BAD", what])
	bad += 0 if good else 1


func _fresh(script: GDScript) -> void:
	if phone:
		phone.queue_free()
		career.queue_free()
		await process_frame
	career = Career.new()
	root.add_child(career)
	career.handle = "pinecone_rider"
	career.flags = {"time": "7:15", "day": "Friday, April 5", "evening": false, "wheel_offer": true, "board": true, "parts_at_cost": true}
	career.earn(60, "Test payout")
	career.add_post("90", "a caption", "DUNMORE CUT, ARDEN FALLS, VT")
	career.update_post(0, 212, "someone: one")
	career.add_post("91", "", "DUNMORE CUT, ARDEN FALLS, VT")
	career.update_post(1, 2000, "acct_0408: two")
	phone = script.new(career)
	root.add_child(phone)
	phone.get("_banners").visible = false            # (they fade on their own clock)
	for k in 3:
		career.add_message("lucas", "Lucas", "test text number %d, long enough to wrap onto a second line" % k)
	await _wait(0.2)


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _pad(b: JoyButton) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b
		e.pressed = down
		e.pressure = 1.0 if down else 0.0
		Input.parse_input_event(e)
		await _wait(0.06)
	await _wait(0.12)


func _picture() -> Image:
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _shot(n: String) -> void:
	await _wait(0.35)
	(await _picture()).save_png(dir.path_join(n + ".png"))


func _focus() -> String:
	var f := root.gui_get_focus_owner()
	return "(none)" if f == null else ((f as Button).text if f is Button else str(f.name))


func _chapter1(old_file: String) -> void:
	var src := FileAccess.get_file_as_string(old_file).replace("class_name CareerPhone", "")
	var old := GDScript.new()
	old.source_code = src
	if old.reload() != OK:
		_ok("the old phone loads", false)
		return
	var pics := {}
	for s: GDScript in [old, load("res://scripts/career_phone.gd")]:
		await _fresh(s)
		career.set_flag("sponsor_msg", true)
		for which in ["home", "messages", "clips", "bank", "store", "board"]:
			phone.open_app(which)
			await _wait(0.7)
			var img := await _picture()
			if s == old:
				pics[which] = img
			else:
				var x: Image = pics[which]
				var same: bool = x.compute_image_metrics(img, false)["max"] <= 2.0
				_ok("chapter 1 '%s' is drawn as before" % which, same)
				if not same:
					x.save_png(dir.path_join("ch1_%s_old.png" % which))
					img.save_png(dir.path_join("ch1_%s_new.png" % which))


func _chapter2() -> void:
	await _fresh(load("res://scripts/career_phone.gd"))
	phone.post_managed.connect(func(i: int, w: String) -> void: seen.append([i, w]))
	phone.request_read.connect(func(f: String) -> void: seen.append([f]))
	career.flags.merge({"receipts": ["mom"], "post_options": true, "sponsor_msg": true,
		"requests": [{"from": "test.sender", "lines": ["A first test line.", "And a second one, longer, so that it has to wrap in the bubble."]}],
		"feed": [{"from": "test.rider", "clip": "92", "caption": "somebody else's caption", "tag": "", "views": 1204, "comments": ["test_a: hm"]}]}, true)
	# ---- texts from somebody new, phone in the pocket
	career.add_message("mom", "Mom", "test text one")
	career.add_message("mom", "Mom", "test text two")
	_ok("two unread from the new thread", career.unread_in("mom") == 2)
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	await _shot("01_home")
	phone.open_app("messages")
	await _shot("02_threads")
	_ok("the list has both threads, the newest first", (root.gui_get_focus_owner() as Button).find_children("*", "Label", true, false)[0].text == "Mom")
	await _pad(JOY_BUTTON_A)
	await _shot("03_thread")
	_ok("A opens the thread", phone._thread == "mom")
	_ok("reading it clears it and leaves a receipt", career.unread_in("mom") == 0 and career.threads["mom"][-1].get("read") == "7:15")
	_ok("lucas's three are still unread", int(Career.flag("unread_messages")) == 3)
	career.add_message("lucas", "Lucas", "while you're in the other thread")
	await _wait(0.2)
	_ok("a text elsewhere doesn't pull you out", phone._thread == "mom" and career.unread_in("lucas") == 4)
	await _pad(JOY_BUTTON_B)
	_ok("B goes back to the list", phone.app == "messages" and phone._thread == "")
	await _shot("04_threads_after")
	await _pad(JOY_BUTTON_B)
	_ok("B again: home", phone.app == "home")
	# ---- the post
	phone.open_app("clips")
	await _shot("05_clips")
	var n := 0
	while _focus() != "•••" and n < 8:
		await _pad(JOY_BUTTON_DPAD_DOWN)
		n += 1
	_ok("the pad reaches the post's options (%d presses)" % n, _focus() == "•••")
	await _pad(JOY_BUTTON_A)
	await _shot("06_options")
	_ok("they open on the first choice", _focus() == "Turn off location")
	await _pad(JOY_BUTTON_B)
	_ok("B shuts them, still in Clips", phone.app == "clips" and _focus() == "•••" and career.post_state(1) == "up")
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_A)
	await _shot("07_tag_off")
	_ok("location off, and what it said is kept", career.post_state(1) == "tag_off" and career.posts[1]["tag_was"] == "DUNMORE CUT, ARDEN FALLS, VT")
	await _pad(JOY_BUTTON_A)
	await _pad(JOY_BUTTON_DPAD_DOWN)
	await _pad(JOY_BUTTON_A)
	await _shot("08_delete_asks")
	_ok("delete asks once first", career.post_state(1) == "tag_off" and _focus().begins_with("Delete it?"))
	await _pad(JOY_BUTTON_A)
	await _wait(0.5)
	await _shot("09_deleted")
	_ok("deleted: gone from the page, kept in the save", career.post_state(1) == "deleted" and career.posts.size() == 2 and phone._shown_posts() == 1)
	career.update_post(1, 9000)
	career.update_post(0, 300)
	await _wait(0.2)
	_ok("the views under your name are the ones still up", (phone._view.find_child("Stats", true, false) as Label).text == "1 post  ·  300 views")
	_ok("the story hears each", seen == [[1, "tag_off"], [1, "deleted"]])
	# ---- somebody else's clip, a request
	phone._feed_tab = true
	phone._show("clips")
	await _shot("10_for_you")
	phone._feed_tab = false
	phone._show("requests")
	await _shot("11_request")
	_ok("the request is read once", Career.flag("requests")[0]["read"] == true and seen[-1] == ["test.sender"])
	await _pad(JOY_BUTTON_B)
	_ok("B from a request: your clips", phone.app == "clips")
	# ---- it survives a save
	career.save()
	var again := Career.new()
	again.load_save()
	_ok("saved and loaded: deleted, receipts, requests", again.post_state(1) == "deleted" and again.threads["mom"][-1].has("read") and again.flags["requests"][0]["read"])
	again.free()
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_ok("D-pad right on the first tab: the second", phone.is_open and _focus() == "For you")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_ok("D-pad right puts it away", not phone.is_open)
