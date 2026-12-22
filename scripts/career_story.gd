class_name CareerStory
extends Node
## Chapter 1, "Slash Pile" (career/chapter1_slash_pile.md), beat by beat (career/PLAN.md, Track A).
##
## Every line here is the script's, word for word: change the words in the Story room first, then
## here. A beat is one coroutine: it sets the world's flags, shows the objective, sends texts and
## lines, and waits for the world's events (Career.event). The career is saved as each beat starts
## and at the steps inside the long ones (_step), so quitting picks up from there.
##
## For testing, started with --career-skip: F10 sends the event the story is waiting for
## (`waiting_for`), so the whole chapter can be played through on any map.

signal chapter_ended
signal _never                    # (nothing sends it: what waits on it stays where it is, _frame)

const LOCATION := "DUNMORE CUT, ARDEN FALLS, VT"
const BEATS := 6
const CareerViews := preload("res://scripts/career_views.gd")      # how many views a run gets (the script's, for an ordinary one)

var career: Career
var phone: CareerPhone
var talk: CareerDialogue
var world: Node                  # CareerWorld: the scenes between the lines (scene())
var waiting_for := []            # [event name, data it must match] while a beat waits on the world


func _init(c: Career, p: CareerPhone, d: CareerDialogue) -> void:
	career = c
	phone = p
	talk = d


func run() -> void:
	world = get_parent().get("career_world")
	while LoadingScreen.up:            # (nobody talks over the loading screen)
		await _frame()
	if career.handle == "":
		await _pick_handle()
	while world and world.opening():   # (nor over the black it opens from)
		await _frame()
	while career.beat <= BEATS:
		career.save()
		match career.beat:
			1: await _beat1()
			2: await _beat2()
			3: await _beat3()
			4: await _beat4()
			5: await _beat5()
			6: await _beat6()
		career.beat += 1
		career.flags["step"] = ""
	career.save()
	chapter_ended.emit()
	if not CareerCheck.wanted():
		_next_chapter()


## Straight on into chapter 2: three weeks later, on dry ground (the map's built again for it).
func _next_chapter() -> void:
	if world:
		await create_tween().tween_property(world._fade, "modulate:a", 1.0, 0.8).finished
	CareerStory2.open(career)
	CareerSeason.turn(get_parent())


# ------------------------------------------------------------------ BEAT 1: DUSK

func _beat1() -> void:
	_world({"time": "7:48", "day": "Tuesday, April 2", "evening": true, "lip": "wet", "rope": false,
		"wheel": "ok", "evan_at": "", "shovel_on_counter": false})
	_objective("Ride to the Pit")
	await _pause(3.0)
	await _texts("lucas", "Lucas", ["u home", "dumb question. where else would you be",
		"evan fixed the lip on the step down", "he said don't touch it till it dries",
		"so obviously we're going tonight"])
	await _wait("arrived", {"place": "pit"})


# ------------------------------------------------------------------ BEAT 2: STILL WET

func _beat2() -> void:
	if _at_step("morning"):
		await _beat2_morning()
		return
	if not _at_step("hit"):
		_objective("Ride the line")
		await _wait("stepdown_hit_wet")
		_world({"lip": "rutted", "wheel": "bent"})
		_step("hit")
		await _say("LUCAS", "Okay. Okay. He's gonna know.")
	_objective("Get the bike home")
	_world({"wheel_offer": true})
	await _wait("arrived", {"place": "home"})
	_objective("Go inside")
	await _wait("used", {"thing": "home_door"})
	_objective("")
	# "That night the phone offers a way out": it's there to buy, and nothing stops you
	_world({"time": "9:37"})
	await _pause(1.5)
	phone.banner("STORE", "Rear wheel, complete. $140. Delivered Thursday.", 4.0, "store")
	await _pause(1.2)
	phone.open_app("store")
	_objective("Put the phone away (%s)" % ("D-pad right" if Pad.using_pad else "P"))
	var waited := 0.0
	while phone.is_open and waited < (3.0 if CareerCheck.wanted() else 40.0):
		waited += get_process_delta_time()
		await _frame()
	phone.close()
	_objective("Go to bed")
	await _wait("used", {"thing": "bed"})
	_objective("")
	_step("morning")
	await _beat2_morning()


func _beat2_morning() -> void:
	_world({"time": "7:56", "day": "Wednesday, April 3", "evening": false, "evan_at": "stand"})
	_objective("Take the wheel to Evan's shop. It opens at eight.")
	await _wait("arrived", {"place": "shop"})
	_objective("")
	await _say("EVAN", "Your back wheel's held together by hope and two spokes. Hope's free. Spokes are four bucks.")
	await _pause(0.8)
	await _say("EVAN", "And there's a tire track in my lip.")
	while true:
		var pick := await talk.choose("", "", ["Buy two spokes ($8)"])
		if pick == 0 and _pay(8, "Evan's shop: two spokes"):
			break
	await _scene("wheel")
	_world({"wheel": "ok"})
	await _say("EVAN", "New rim's a hundred and forty. Used one's sixty and somebody else's problem.")
	await _say("EVAN", "Don't buy new if you're gonna keep riding my jumps wet.")
	_world({"wheel": "ok", "rope": true, "board": true})


# ------------------------------------------------------------------ BEAT 3: FIRST CLIP

func _beat3() -> void:
	_world({"time": "6:41", "day": "Wednesday, April 3", "evening": true, "evan_at": "", "rope": true})
	_objective("Meet Lucas at the Pit")
	await _wait("arrived", {"place": "pit"})
	_expect_line("pit_line")
	await _say("LUCAS", "Okay. You're gonna hit it clean, and then you're gonna look at me like you didn't see me. Do it.")
	_objective("Ride the line while Lucas films")
	await _wait("line_cleared", {"id": "pit_line"})
	_objective("")
	await _pause(2.2)
	var i: int = await _post(3)
	await _feed(i, CareerViews.got(career, i, 212), ["who is this, genuinely. i know everyone who rides in vermont", "flats?? ok",
		"is that dunmore? my uncle cut timber up there in the 80s", "the trees in the background go hard",
		"pause at 0:04"], 16.0)
	await _pause(1.5)
	_scene("dog")
	await _say("LUCAS", "%s! You're famous in the slash pile." % CareerViews.said(CareerViews.got(career, i, 212)))
	await _pause(2.0)
	phone.close()


# ------------------------------------------------------------------ BEAT 4: THE SHOVEL

func _beat4() -> void:
	if not _at_step("shovel"):
		await _beat4_shop()
	_world({"dig_open": true, "has_shovel": true, "evan_at": ""})
	_objective("Rebuild the lip on the step-down")
	await _wait("dig_done")
	_world({"lip": "rebuilt", "rope": false, "dig_open": false, "evan_at": "pit", "dig_cuts": 0, "dig_layers": []})
	_objective("")
	await _scene("evan_comes")
	await _say("EVAN", "Good. Now you're useful.")
	_world({"parts_at_cost": true, "has_shovel": false})
	phone.banner("", "Board updated: used rim, chain, pads now at cost.", 5.0, "board")


func _beat4_shop() -> void:
	_world({"dig_open": false, "has_shovel": false, "dig_cuts": 0, "dig_layers": []})
	_world({"time": "4:12", "day": "Thursday, April 4", "evening": false, "evan_at": "counter", "shovel_on_counter": true})
	if bool(Career.flag("ordered_wheel", false)) and not bool(Career.flag("wheel_delivered", false)):
		_world({"wheel_delivered": true})
		await _pause(1.5)
		phone.banner("STORE", "Delivered: Rear wheel, complete. Left at the front door.", 4.5, "store")
	_objective("Go see Evan")
	await _wait("arrived", {"place": "shop"})
	_objective("")
	await _say("EVAN", "%s views. That's a number that wants something." % CareerViews.said(CareerViews.got(career, career.posts.size() - 1, 212)))
	await _say("EVAN", "Here's what I want. You put a rut in my lip. You fix my lip.")
	await _say("EVAN", "Do it right and I'll sell you parts at cost. Cost is what I paid. Not what the internet thinks it's worth.")
	await _scene("slide_shovel")
	_world({"shovel_on_counter": false, "has_shovel": true})
	await _say("EVAN", "It's the shop's. Bring it back cleaner than you found it.")
	_step("shovel")


# ------------------------------------------------------------------ BEAT 5: UNIT NINE

func _beat5() -> void:
	if not _at_step("nine"):
		_world({"evan_at": "pit"})
		await _scene("evan_comes")
		_scene("point")
		await _say("EVAN", "Back of the Pit, past the big stump. Don't ride that one wet either.")
		_world({"evan_at": ""})
		_objective("Find the line at the back of the Pit")
		await _wait("arrived", {"place": "unit9"})
		_step("nine")
	_expect_line("unit9")
	await _say("LUCAS", "Nobody's cleared that since he built it.")
	await _say("LUCAS", "Including him.")
	_objective("Ride Unit Nine")
	await _wait("line_cleared", {"id": "unit9"})


# ------------------------------------------------------------------ BEAT 6: CLEAN

func _beat6() -> void:
	_objective("")
	var i := career.posts.size() - 1
	if not _at_step("morning"):
		i = await _beat6_post()
		_step("morning")
	else:
		_world({"day": "Friday, April 5", "evening": false, "evan_at": "bench"})
	_objective("Go to the shop")
	await _wait("arrived", {"place": "shop"})
	_objective("")
	await _scene("watch")                     # he turns the phone over and watches it, twice, no sound
	await _say("EVAN", "Good line.")
	await _scene("watched")
	await _pause(2.0)
	await _scene("bell_wind")                 # the bell over the door moves once; nobody looks up
	await _pause(3.0)
	career.update_post(i, CareerViews.got(career, i, 2000), "acct_0408: where is the pit")
	phone.banner("acct_0408", "commented: where is the pit", 8.0, "clips")
	phone.open_app("clips")
	await _pause(5.0)
	# "The screen holds. Reply, ignore it, or post again."
	var pick: int = await talk.choose("", "", ["Reply", "Ignore it", "Post again"])
	_world({"acct_0408": ["reply", "ignore", "post"][pick]})
	phone.close()
	await talk.chapter_end("CHAPTER END")


## Unit Nine's clip, posted, and the morning after; returns the post.
func _beat6_post() -> int:
	await _pause(2.6)
	var i: int = await _post(6)
	await _feed(i, CareerViews.got(career, i, 640), ["who is this", "unit nine??? someone cleared unit nine", "pause at 0:22", "where is that"], 14.0)
	await _pause(2.0)
	# by morning
	_world({"time": "7:15", "day": "Friday, April 5", "evening": false, "evan_at": "bench"})
	career.update_post(i, CareerViews.got(career, i, 2000))
	phone.banner("CLIPS", "Your clip passed %s views." % CareerViews.passed(CareerViews.got(career, i, 2000)), 4.0)
	await _pause(1.6)
	phone.banner("newengland.dirt", "reposted your clip: \"arden falls?? anyone know this spot\"", 5.0, "clips")
	await _pause(1.6)
	_pay(-60, "Clips: creator payout")
	phone.banner("BANK", "+$60  Clips: creator payout", 4.0)
	await _pause(1.8)
	_world({"sponsor_msg": true})
	phone.banner("CLIPS", "sponsor interest, 1 new message", 5.0)
	return i


# ------------------------------------------------------------------ the post flow

## The post screen (location tag on, never explained); returns the new post's index.
func _post(clip: int) -> int:
	if world:
		world.clip.keep(clip)
	phone.open_review(clip)
	await phone.reviewed
	_objective("Post the clip")
	var out := [null]
	phone.open_post(LOCATION, func(cap: String, tag: String) -> void: out[0] = career.add_post(str(clip), cap, tag), clip)
	while out[0] == null:
		await _frame()
	_objective("")
	CareerViews.give(career, int(out[0]))
	return int(out[0])


## Views climb to `views` over `secs`; the comments arrive spread through it.
func _feed(i: int, views: int, comments: Array, secs: float) -> void:
	var t := 0.0
	var next := 0
	while t < secs:
		t += get_process_delta_time()
		var k := t / secs
		var v := int(views * (1.0 - pow(1.0 - minf(k, 1.0), 2.2)))
		var c := ""
		if next < comments.size() and k > (next + 0.6) / (comments.size() + 0.6):
			c = str(comments[next])
			next += 1
		career.update_post(i, v, c)
		await _frame()
	while next < comments.size():
		career.update_post(i, views, str(comments[next]))
		next += 1
	career.update_post(i, views)


# ------------------------------------------------------------------ helpers

func _world(f: Dictionary) -> void:
	for k: String in f:
		Career.set_flag(k, f[k])


## How far into the beat you are, saved: quitting picks it up from here, not from the beat's start.
func _step(s: String) -> void:
	career.flags["step"] = s
	career.save()


func _at_step(s: String) -> bool:
	return str(Career.flag("step", "")) == s


func _objective(t: String) -> void:
	talk.objective(t)


func _say(who: String, line: String) -> void:
	await talk.say(who, line)


## What happens between lines, in the world (CareerWorld.scene). No world: nothing.
func _scene(what: String) -> void:
	if world:
		await world.scene(what)


## The next frame. Once you've left the story (it's out of the tree) this never comes back, so nothing after
## it runs: the wait goes when the story's freed.
func _frame() -> void:
	if is_inside_tree():
		await get_tree().process_frame
	if not is_inside_tree():
		await _never


func _pause(s: float) -> void:
	if is_inside_tree():
		await get_tree().create_timer(s).timeout
	if not is_inside_tree():               # (as in _frame)
		await _never


## Texts arrive one by one: a typing bubble, then the text, then a beat before the next.
func _texts(thread: String, from: String, lines: Array) -> void:
	for l: String in lines:
		phone.typing(thread, true)
		await _pause(0.6 + 0.035 * l.length())
		career.add_message(thread, from, l)
		await _pause(0.9)


func _pay(amount: int, why: String) -> bool:
	if amount < 0:
		career.earn(-amount, why)
		return true
	if not career.pay(amount, why):
		phone.banner("BANK", "Not enough money.", 3.0, "bank")
		return false
	return true


var line_next := ""               # the line to ride now: it counts (and he films it) from here, talking or not
var _line_ridden := false
var _rides: Node                  # CareerViews, watching how you ride it


func _expect_line(id: String) -> void:
	line_next = id
	_line_ridden = false
	if not career.happened.is_connected(_on_line):
		career.happened.connect(_on_line)
	if world:
		if _rides == null:
			_rides = CareerViews.new(career, get_parent())
			add_child(_rides)
		_rides.watch(id)


func _on_line(what: String, d: Dictionary) -> void:
	if what == "line_cleared" and line_next != "" and str(d.get("id", "")) == line_next:
		_line_ridden = true
		line_next = ""


## Wait for the world's event `name` whose data contains `want`. Waiting to arrive somewhere the
## rider already is: done at once.
func _wait(name: String, want := {}) -> Dictionary:
	if name == "arrived" and career.place == str(want.get("place", "")):
		return want
	if name == "line_cleared" and _line_ridden:          # (while somebody was still talking)
		_line_ridden = false
		return want
	waiting_for = [name, want]
	while true:
		var got: Array = await career.happened
		if got[0] != name:
			continue
		var d: Dictionary = got[1]
		var ok := true
		for k: String in want:
			ok = ok and d.get(k) == want[k]
		if ok:
			waiting_for = []
			_line_ridden = false
			return d
	return {}


func _unhandled_input(e: InputEvent) -> void:
	if OS.get_cmdline_user_args().has("--career-skip") and e is InputEventKey and e.pressed and not e.echo and (e as InputEventKey).physical_keycode == KEY_F10 and not waiting_for.is_empty():
		var w := waiting_for
		Career.event(w[0], w[1])
		get_viewport().set_input_as_handled()


# ------------------------------------------------------------------ the handle

## The rider's handle, asked once (the script: not starting with E or L, so it reads apart from
## Evan and Lucas in the feed). The game doesn't say why; it just won't take one.
func _pick_handle() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 70
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(520, 0)
	box.position = -Vector2(260, 90)
	box.add_theme_constant_override("separation", 10)
	dim.add_child(box)
	var l := Label.new()
	l.text = "Pick a handle for your clips"
	l.add_theme_font_override("font", UiStyle.heavy_font())
	l.add_theme_font_size_override("font_size", 28)
	box.add_child(l)
	var ed := LineEdit.new()
	ed.name = "HandleEdit"
	ed.placeholder_text = "@"
	ed.max_length = 20
	ed.add_theme_font_size_override("font_size", 22)
	box.add_child(ed)
	var hint := Label.new()
	hint.add_theme_font_size_override("font_size", 16)
	hint.add_theme_color_override("font_color", UiStyle.DIM)
	box.add_child(hint)
	ed.grab_focus.call_deferred()
	if Pad.using_pad:                          # (on a pad: straight into its keyboard; Start is done)
		hint.text = Pad.glyphs("Start") + " when you're done"
		var pad := get_tree().root.get_node_or_null(Pad.NAME) as Pad
		if pad:
			pad.open_keyboard.call_deferred(ed)
	var done := [""]
	ed.text_submitted.connect(func(t: String) -> void:
		var h := t.strip_edges().trim_prefix("@").to_lower().replace(" ", "_")
		if h.length() < 3:
			hint.text = "At least 3 letters."
		elif h[0] in ["e", "l"]:
			hint.text = "That one's taken."
		elif not h.is_valid_ascii_identifier() and not h.replace(".", "").is_valid_ascii_identifier():
			hint.text = "Letters, numbers, _ and . only."
		else:
			done[0] = h)
	while done[0] == "":
		await _frame()
	career.handle = done[0]
	layer.queue_free()
