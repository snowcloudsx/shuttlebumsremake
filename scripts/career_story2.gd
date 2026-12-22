class_name CareerStory2
extends CareerStory
## Chapter 2, "Location Tag" (career/chapter2_location_tag.md, revision 1), beat by beat.
##
## Every spoken line, text and sign is the script's, word for word: change the words in the Story room
## first, then there, then here. What the script tells but doesn't write out is in TALL_ORDER, JERSEY
## and PAY below, and nowhere else.
##
## Who's where is one flag, `cast` (career_cast.gd); what's lying about is a flag each (career_gate.gd);
## the days start at `start_at`. Quitting picks up at the last _step().

const TAG_SAT := "Saturday, April 27"
const UNIT9_VIEWS := 41000

# ---- told in the script, not written out there:
const TALL_ORDER := ["We're a small company. We make handlebars.",
	"We want ninety seconds of Unit Nine, the name of the spot, and where it is.",
	"We also want a new kicker built at the bottom of the brook, ready for our spring tour.",
	"Eight hundred dollars, and a set of bars."]
const JERSEY := {"from": "bigring_brady", "views": 18200}
const PAY := {"flat": 9, "hanger": 12, "true": 16}
const JOB_WORDS := {"flat": "a flat", "hanger": "a hanger", "true": "a wheel"}
const JERSEY_CLIP := 90

var goal_at: Variant = null        # where the marker points when it isn't one of the map's places (Vector3)
var _heard: Array = []             # what's happened since _listen(): [name, data]


func run() -> void:
	career.happened.connect(func(n: String, d: Dictionary) -> void: _heard.append([n, d]))
	phone.closed.connect(func() -> void: Career.event("phone_closed"))
	phone.request_read.connect(func(from: String) -> void: Career.event("request_read", {"from": from}))
	world = get_parent().get("career_world")
	while LoadingScreen.up:
		await _frame()
	while world and world.opening():
		await _frame()
	for r: Dictionary in Career.flag("requests", []):       # (a save from before the offer went up)
		if str(r.get("from", "")) == "TALL ORDER":
			r["lines"] = TALL_ORDER
	while career.beat <= BEATS:
		career.save()
		_heard.clear()
		match career.beat:
			1: await _plates()
			2: await _the_board()
			3: await _sponsor()
			4: await _light_duty()
			5: await _old_way()
			6: await _notice()
		career.beat += 1
		career.flags["step"] = ""
	_world({"evan_at": ""})                        # (the story's over, his shop isn't)
	_cast({})
	career.save()
	chapter_ended.emit()


## A finished chapter 1 becomes the start of chapter 2 (in the save: the map's built again after it).
static func open(c: Career) -> void:
	c.chapter = 2
	c.beat = 1
	for k in ["wheel_offer", "evan_at", "shovel_on_counter", "has_shovel", "dig_open", "dig_cuts", "dig_layers", "rope"]:
		c.flags.erase(k)
	c.flags.merge({"season": "dry", "step": "", "day": TAG_SAT, "time": "10:12", "hour": 10.2, "evening": false, "start_at": "mill",
		"lip": "rutted", "wheel": "ok", "rope": false, "damage": true, "evan_at": "", "bar_end": "berm",
		"strangers": 4, "gate_cars": 6, "drone": true, "cast": {"lucas": "hang"}}, true)


# ------------------------------------------------------------------ BEAT 1: PLATES

func _plates() -> void:
	if not _at_step("can"):
		_world({"day": TAG_SAT, "time": "10:12", "hour": 10.2, "evening": false, "start_at": "mill", "lip": "rutted", "strangers": 4, "gate_cars": 6, "drone": true, "can": false})
		_cast({"lucas": "hang"})
		_objective("Ride to the Pit")
		await _until_at(func() -> bool: return world.where().x > -132.0 and world.where().z > 120.0, "woods road")
		await _texts("lucas", "Lucas", ["we have fans??", "theres a guy here with a DRONE", "get here"])
		await _wait("arrived", {"place": "pit"})
		_world({"start_at": "pit"})
		_step("can")
	_objective("Ride the line")
	_on_the_line()
	await _until("hit_can")
	_riding_can = false
	_objective("")
	await _pause(2.4)
	await _say("LUCAS", "That's not even our garbage.")


const DONE_TODAY := "You're done for today. Go home to bed, or call it a day at the shop door"

var _riding_can := false
var _told := false

## While you ride it: the can's in the cane for the end of a clean run, and only then. The first one of
## them you hit has something to say.
func _on_the_line() -> void:
	_riding_can = true
	var landed := {}
	var need := CareerPit.LINE.size()
	while _riding_can and is_inside_tree():
		var got: Array = await career.happened
		match str(got[0]):
			"jump_landed":
				if str(got[1]["id"]) == str(CareerPit.LINE[0][0]):
					landed.clear()                 # (from the top again)
				landed[got[1]["id"]] = true
				if landed.size() >= need - 1:
					_world({"can": true})
			"jump_failed":
				# (the ruts bring you up short on the last one: stay on and it's still a run to the bottom)
				if str(got[1]["why"]) == "crash":
					landed.clear()
					_world({"can": false})
			"hit_stranger":
				landed.clear()
				if not _told:
					_told = true
					_bro()


func _bro() -> void:
	await _pause(1.3)
	await _say("STRANGER", "Bro. There's a line.")


# ------------------------------------------------------------------ BEAT 2: THE BOARD

func _the_board() -> void:
	var i := career.posts.size() - 1
	if not _at_step("night") and not _at_step("shop_over"):
		if not _at_step("post"):
			await _the_flat()
			_step("post")
		_world({"post_options": true})
		var views := CareerViews.got(career, i, UNIT9_VIEWS)
		if i >= 0:
			career.update_post(i, views)
		phone.banner("CLIPS", "Your clip passed %s views." % CareerViews.passed(views), 5.0, "clips")
		_objective("Look at your Unit Nine post")
		await _pause(1.0)
		phone.open_app("clips")
		await _until("phone_closed")
		phone.close()
		_objective("")
		_world({"tag_choice": career.post_state(i) if i >= 0 else "up"})
		await _pause(1.2)
		_step("shop_over")
	if _at_step("shop_over"):
		await _day_over("Go home, or call it a day at the shop door", "home")
		_step("night")
	_world({"day": TAG_SAT, "time": "9:41", "hour": 17.72, "evening": true, "start_at": "home", "traffic": 0, "strangers": 0, "gate_cars": 0, "drone": false,
		"evan_at": "", "receipts": ["mom"]})
	_cast({})
	await _settled()
	await _pause(2.5)
	if (career.threads.get("mom", []) as Array).size() < 3:
		await _texts("mom", "Mom", (["Ava at work showed me your video", "I didn't know you could do that", "Be safe. Proud of you. In that order"]).slice(
			(career.threads.get("mom", []) as Array).size()))
	_objective("Go to bed")
	await _wait("used", {"thing": "bed"})
	_objective("")
	await _pause(0.6)


## Evan's, on a flat: the tube, the stand, and what's on the whiteboard.
func _the_flat() -> void:
	_world({"traffic": 3, "evan_at": "counter", "board_lol": "up"})
	_cast({"kit": true, "lucas": "hang"})
	if not _at_step("stand"):
		_objective("Get it to Evan's")
		await _wait("arrived", {"place": "shop"})
		_world({"start_at": "shopfront"})
		_objective("")
		await _say("EVAN", "Tubes are nine. You know where the levers are.")
		await _buy_tube()
		_step("stand")
	if (Career.flag("repair", {}) as Dictionary).is_empty():      # (also: quit just as it was done)
		world.shop.repair.offer({"job": "flat", "bike": -1})
	_objective("Fix the flat at the stand")
	goal_at = world.shop.global_transform * Vector3(-0.1, 1.0, -2.4)
	var got := await _until("repaired", {"job": "flat"})
	world.shop.repair.drop()
	goal_at = null
	for extra in maxi(int(got.get("used", 1)) - 1, 0):       # one you put in over what did it
		_bill(9, "Evan's shop: another tube")
	_objective("")
	await _pause(0.8)
	if world.people.has_method("wipe_board"):
		var done := [false]
		world.people.wipe_board(func() -> void: done[0] = true)
		var t := 0.0
		while not done[0] and t < 14.0:
			t += get_process_delta_time()
			await _frame()
	_world({"board_lol": "wiped"})
	await _say("EVAN", "Third one since Thursday.")


func _buy_tube() -> void:
	while true:
		await talk.choose("", "", ["Buy a tube ($9)"])
		if career.money >= 9:
			_pay(9, "Evan's shop: a tube")
			return
		_bill(9, "Evan's shop: a tube")            # (he writes it down: you're not stuck for nine dollars)
		return


# ------------------------------------------------------------------ BEAT 3: SPONSOR INTEREST

func _sponsor() -> void:
	_world({"day": "Sunday, April 28", "evening": false, "traffic": 1, "strangers": 3, "gate_cars": 6, "drone": false, "worn": true, "evan_at": "", "bar_end": "berm"})
	if _at_step(""):
		_world({"time": "9:24", "hour": 9.4, "start_at": "home"})
		_cast({"lucas": "trail"})
		if (Career.flag("requests", []) as Array).is_empty():
			_world({"requests": [{"from": "TALL ORDER", "lines": TALL_ORDER, "read": false}]})
		await _settled()
		await _pause(1.6)
		phone.banner("CLIPS", "sponsor interest, 1 new message", 5.0, "clips")
		_objective("Open the message in Clips")
		await _until("request_read")
		await _until("phone_closed")
		phone.close()
		_step("ride")
	if _at_step("ride"):
		_cast({"lucas": "trail"})
		_objective("Meet Lucas at Unit Nine")
		await _wait("arrived", {"place": "unit9"})
		_objective("")
		_camera()
		await _say("LUCAS", "Okay, don't be mad. I already said yes.")
		await _say("LUCAS", "Eight hundred dollars. That's a bus ticket. That's like, eighteen bus tickets.")
		_world({"start_at": "unit9"})
		_step("take1")
	if _at_step("take1"):
		_cast({"lucas": "film"})
		await _take(1)
		await _say("LUCAS", "That was perfect. Do it again.")
		_step("take2")
	if _at_step("take2"):
		_cast({"lucas": "brook"})
		await _take(2)
		await _pause(1.4)
		await _playback()
		await _say("LUCAS", "That was perfect. One more. I had my thumb on it.")
		_step("take3")
	if _at_step("take3"):
		_cast({"lucas": "brook", "rise": 6, "jersey": "dig"})
		_camera()
		_objective("Ride Unit Nine again")
		goal_at = _top_of_nine()
		await _until("hit_stranger", {"who": "jersey"})
		goal_at = null
		_objective("")
		world.hush(3.4)
		if world.bike.damage and float((Career.flag("hurt", {}) as Dictionary).get("wrist", 0.0)) < 0.7:
			world.bike.damage.sprain(0.8)
		await _pause(3.9)
		await _say("LUCAS", "Don't get up. Don't. Okay, you're getting up.")
		_cast({"lucas": "brook", "rise": 6, "jersey": "show"})
		_world({"bar_end": "gone"})
		if world.cast and world.cast.get("_jersey"):
			await _film_him()
		_step("texts")
	await _pause(1.6)
	var had := (career.threads.get("mom", []) as Array).size() - 3
	if had < 2:
		await _texts("mom", "Mom", (["Call me when you can", "I know. Just be safe"]).slice(maxi(had, 0)))
	await _pause(1.5)
	await _day_over("Go home, or call it a day here", "home", "Call it a day", _by_you())


## Where you are now, a step off: for calling it a day out on the trail.
func _by_you() -> Vector3:
	var p: Vector3 = world.where()
	return _ground(p.x, p.z) + Vector3.UP


func _top_of_nine() -> Vector3:
	var h := CareerUnit9.home()
	var p: Vector3 = h["point"]
	return Vector3(p.x, world.terrain.get_height(p.x, p.z) + 1.2, p.z)


func _take(n: int) -> void:
	_camera()
	world.clip.take = n
	_objective("Ride Unit Nine for the camera")
	await _until("line_cleared", {"id": "unit9"})
	_objective("")
	await _pause(2.4)


## His uncle's camcorder, in his hands.
func _camera() -> void:
	await _frame()
	var cast: Node = world.cast
	if cast and cast.get("camcorder") and (cast.camcorder as Node3D).get_child_count() == 0:
		(cast.camcorder as Node3D).add_child(CareerCamcorder.build())


## He shows you the frame he's picked: the bike over the brook, the frame before the berm.
func _playback() -> void:
	var clip: CareerClip = world.clip
	var shots := clip.shown()
	clip.keep_still()
	var secs := 3727.0 + shots.size() / CareerClip.FPS
	_world({"tape_at": secs + clampi(clip.pick, 0, maxi(shots.size() - 1, 0)) / CareerClip.FPS})
	if shots.is_empty():
		return
	var show := CareerCamcorder.Playback.new(shots, clip.pick, secs)
	add_child(show)
	await show.over


## One of his friends, on a phone: him holding it up.
func _film_him() -> void:
	var him: Node3D = world.cast._jersey
	var end: Node3D = world.cast._end
	await _pause(0.8)
	await world.clip.shoot(JERSEY_CLIP, him, end, 5.0)


# ------------------------------------------------------------------ BEAT 4: LIGHT DUTY

func _light_duty() -> void:
	if _at_step(""):
		_world({"day": "Monday, April 29", "time": "9:05", "hour": 9.1, "evening": false, "start_at": "shopfront", "traffic": 2, "strangers": 0, "gate_cars": 0, "worn": true, "evan_at": "counter"})
		_cast({})
		await _settled()
		var door := _clinic()
		world.foot.remove_thing("clinic")
		world.add_use({"at": door, "label": "Go in", "use": "clinic", "near": 2.4})
		_objective("Go to the walk-in clinic")
		goal_at = door
		await _until("used", {"thing": "clinic"})
		goal_at = null
		world.foot.remove_thing("clinic")
		_objective("")
		await world._fade_to("10:50", 1.8)
		_world({"brace": true, "time": "10:50", "hour": 10.8})
		_bill(140, "Arden Falls Walk-In")
		_step("monday")
	if _at_step("monday"):
		_world({"start_at": "shopfront", "evan_at": "counter", "board_oos": true})
		_objective("Go to Evan's")
		await _wait("arrived", {"place": "shop"})
		_objective("")
		await _say("EVAN", "Can you hold a wrench?")
		await _say("EVAN", "Then you're not hurt, you're slow.")
		_step("flat")
	if _at_step("flat"):
		await _job("flat", 2)
		_step("hanger")
	if _at_step("hanger"):
		await _job("hanger", 0)
		_step("monday_over")
	if _at_step("monday_over"):
		await _day_over(DONE_TODAY)
		_step("tuesday")
	if _at_step("tuesday"):
		_world({"day": "Tuesday, April 30", "time": "1:15", "hour": 13.25, "start_at": "shopfront", "evan_at": "counter", "pit_fund": 38, "old_bike_turned": true})
		await _settled()
		_objective("Go to Evan's")
		await _wait("arrived", {"place": "shop"})
		await _job("true", 3)
		await _pause(1.0)
		var cap := "found this in the wild lol. any1 know what its off"
		if (Career.flag("feed", []) as Array).is_empty():
			_world({"feed": [{"from": JERSEY["from"], "clip": JERSEY_CLIP, "caption": cap, "tag": "", "views": JERSEY["views"], "comments": []}]})
		phone.banner(str(JERSEY["from"]), cap, 6.0, "clips")
		_step("tuesday_over")
	if _at_step("tuesday_over"):
		await _day_over(DONE_TODAY)
		_step("nora")
	if _at_step("wednesday_over"):
		await _day_over(DONE_TODAY)
		return
	_world({"day": "Wednesday, May 1", "time": "5:48", "hour": 17.2, "start_at": "shopfront", "evan_at": "stand"})
	await _settled()
	_objective("Go to Evan's")
	await _wait("arrived", {"place": "shop"})
	_objective("")
	await _pause(2.5)
	_cast({"nora": "counter"})
	await _until("cast", {"who": "nora", "what": "at_counter"}, 40.0)
	await _say("NORA", "You still charge four bucks a spoke?")
	await _pause(3.2)                              # he looks up; he looks for a while; then back to the wheel
	await _say("EVAN", "Four for locals.")
	await _pause(0.9)
	await _say("NORA", "So, nine.")
	_cast({"nora": "pay"})
	await _until("cast", {"who": "nora", "what": "paid"}, 20.0)
	_cast({"nora": "stand"})
	await _until("cast", {"who": "nora", "what": "at_stand"}, 20.0)
	await _pause(1.4)
	await _say("NORA", "You're the one who cleared it.")
	await _pause(1.0)
	match str(Career.flag("acct_0408", "ignore")):
		"reply": await _say("NORA", "You wrote back. I didn't think you would.")
		"post": await _say("NORA", "You didn't write back, you just posted another one. I'd have done that too, at your age.")
		_: await _say("NORA", "You didn't write back. Good.")
	_cast({"nora": "out"})
	await _until("cast", {"who": "nora", "what": "gone"}, 25.0)
	_step("wednesday_over")
	await _day_over(DONE_TODAY)


## The work's done, the day isn't: your own bike, the binder, a ride. It ends when you say so, never by
## itself: at `at` (the shop's door), or by `how`: in your bed, or "home" when you get there ("" neither).
func _day_over(words: String, how := "bed", label := "Call it a day", at := Vector3.INF) -> void:
	if at == Vector3.INF:
		at = world.shop.global_transform * Vector3(3.2, 1.0, CareerShop.FRONT - 1.3)
	world.foot.remove_thing("day_over")
	world.add_use({"at": at, "label": label, "use": "day_over", "near": 1.8, "first": -0.6})
	_objective(words)
	_heard = _heard.filter(func(h: Array) -> bool: return not h[0] in ["used", "arrived"])
	match how:                                     # (what's waited for is also where the marker leads)
		"bed": waiting_for = ["used", {"thing": "bed"}]
		"home": waiting_for = ["arrived", {"place": "home"}]
		_:
			waiting_for = ["used", {"thing": "day_over"}]
			goal_at = at
	var over := false
	while not over:
		await _frame()
		if not is_inside_tree():
			return
		for h: Array in _heard:
			over = over or _fits(h[1], {"thing": "day_over"}) or h[0] == waiting_for[0] and _fits(h[1], waiting_for[1])
	_heard = _heard.filter(func(h: Array) -> bool: return not h[0] in ["used", "arrived"])
	waiting_for = []
	goal_at = null
	world.foot.remove_thing("day_over")
	_objective("")


## One of theirs, at the stand, with one good hand. Evan charges them, and pays you for it.
func _job(job: String, model: int) -> void:
	if (Career.flag("repair", {}) as Dictionary).is_empty():
		world.shop.repair.offer({"job": job, "bike": model})
	_objective({"flat": "Fix the flat", "hanger": "Straighten the hanger", "true": "True the wheel"}[job])
	var bench: bool = job == "true"
	goal_at = world.shop.global_transform * (Vector3(2.3, 1.0, 1.7) if bench else Vector3(-0.1, 1.0, -2.4))
	await _until("repaired", {"job": job})
	world.shop.repair.drop()
	goal_at = null
	_objective("")
	await _pause(0.6)
	_pay(-int(PAY[job]), "Evan's shop: %s" % JOB_WORDS[job])
	await _pause(1.2)


func _clinic() -> Vector3:
	var at := CareerMap.lot("store_e2")
	var c: Variant = (CareerMap as Script).get_script_constant_map().get("CLINIC")
	if c is Array:
		return Vector3(c[0], at.origin.y + 1.1, c[1])
	return at * Vector3(0, 1.1, -CareerMap.lot_size("store_e2").y * 0.5 - 0.6)


# ------------------------------------------------------------------ BEAT 5: THE OLD WAY IN

func _old_way() -> void:
	var came := _at_step("")                       # (not carried on from a save: then she's stood there already)
	if _at_step(""):
		_world({"day": "Saturday, May 4", "time": "7:20", "hour": 7.4, "evening": false, "start_at": "gate", "traffic": 0, "gate_cars": 0, "strangers": 0, "worn": true, "evan_at": "",
			"brace": false, "hurt": {"wrist": 0.5}})
		_cast({"nora": "gate"})
		await _settled()
		var w: Array = CareerMap.OLD_WAY[0]
		var wall := _ground(w[0], w[1])
		_objective("Meet Nora at the farm gate")
		goal_at = wall + Vector3.UP
		await _near(wall, 15.0, "gate")
		goal_at = null
		_objective("")
		await _say("NORA", "Keep up. I'm only going to remember this once.")
		_objective("Follow Nora")
		_mark_nora()
		await _until("cast", {"who": "nora", "what": "at_stump"})
		_following = false
		goal_at = null
		_world({"start_at": "unit9"})
		_step("stump")
	if _at_step("stump"):
		_cast({"nora": "stump"})
		if came:
			await _until("cast", {"who": "nora", "what": "by_stump"}, 15.0)
		await _near(world.cast.stump_spot().origin, 8.0, "stump")
		_objective("")
		await _pause(3.5)                            # (you've only seen the front of it)
		await _say("NORA", "There were five of us. We named it the Pit because Unit Eight was taken.")
		_cast({"nora": "berm"})
		_objective("Go down to the berm")
		goal_at = world.cast.berm_hole()
		await _near(world.cast.berm_hole(), 11.0, "berm")          # (she may be there first, or you may)
		goal_at = null
		await _until("cast", {"who": "nora", "what": "seen_hole"}, 100.0)
		_objective("")
		await _pause(3.0)
		await _say("NORA", "I sent you that message. The handlebar people, the eight hundred. I wanted to see if anybody would still keep it quiet.")
		await _say("NORA", "You know who told me the name? Took him about a minute. He's a nice kid.")
		_step("lucas")
	_cast({"nora": "leave", "lucas": "pit"})
	_camera()
	_objective("Find Lucas")
	var l: Node3D = world.people.lucas
	var bottom: Vector3 = world.cast._lucas_spot("pit").origin
	goal_at = bottom + Vector3.UP
	await _near(bottom, 7.5, "lucas")
	goal_at = null
	_objective("")
	await _say("LUCAS", "She said eight hundred dollars. She asked what we call it. It's just a name.")
	await _pause(2.4)
	await talk.murmur()
	await _pause(1.8)
	await _say("LUCAS", "You're gonna leave too. You just get to be good at something first.")
	_cast({"lucas": "home"})
	await _pause(5.0)
	_objective("Go home")
	await _wait("arrived", {"place": "home"})
	_objective("")
	await _pause(1.0)


var _following := false

## Lost her, or gone on past her: the marker's where she's waiting. With her, there's none.
func _mark_nora() -> void:
	_following = true
	while _following and is_inside_tree():
		var g: CareerGuide = world.cast.guide if world.cast else null
		var p := g.where() if g and g.here else Vector3.INF
		goal_at = p + Vector3.UP if p != Vector3.INF and p.distance_to(world.where()) > 22.0 else null
		await _pause(0.5)


# ------------------------------------------------------------------ BEAT 6: NOTICE

func _notice() -> void:
	if _at_step(""):
		_world({"day": "Sunday, May 5", "time": "6:35", "hour": 6.7, "evening": false, "start_at": "woods", "rained": true, "lip": "rutted", "evan_at": "", "gate_cars": 0, "strangers": 0,
			"traffic": 0, "has_shovel": true, "dig_cuts": 0, "dig_layers": [], "dig_open": true, "hurt": {"wrist": 0.35}})
		_cast({})
		_step("dig")
	if _at_step("dig"):
		_world({"has_shovel": true, "dig_open": true})
		await _settled()
		_objective("Rebuild the lip on the step-down")
		_and_lucas()
		await _until("dig_done")
		_world({"lip": "rebuilt", "rained": false, "dig_open": false, "dig_cuts": 0, "dig_layers": []})
		_objective("")
		await _pause(1.5)
		_step("sunday_over")
	if _at_step("sunday_over"):
		await _settled()
		await _day_over("Ride it. Go home when you're done, or call it a day here", "home", "Call it a day", _by_you())
		_step("monday")
	if _at_step("monday"):
		_world({"day": "Monday, May 6", "time": "8:00", "hour": 8.0, "start_at": "shopfront", "evan_at": "counter", "has_shovel": false, "bag": true, "traffic": 1, "hurt": {"wrist": 0.2}})
		_cast({"lucas": "shop"})
		await _settled()
		_objective("Go to the shop")
		await _wait("arrived", {"place": "shop"})
		_objective("")
		await _pause(1.2)
		await _does("bag")
		await _say("EVAN", "Where'd this come from?")
		await _pause(0.6)
		await _say("LUCAS", "Worcester. It's four buses. I counted.")
		await _does("put_away")
		_world({"bag": false, "bar_end_drawer": true, "old_bike_turned": false})
		await _say("EVAN", "Pit fund's at thirty-eight. Buy yourself a coffee.")
		_step("morning_over")
	if _at_step("morning_over"):
		await _day_over("Ride up with Evan and Lucas when you're ready: the shop door", "", "Ride up with them")
		_step("gate")
	_world({"notice": true, "gate_cars": 0, "strangers": 0, "drone": false})
	await _jump({"day": "Monday, May 6", "time": "3:40", "hour": 15.6, "start_at": "mill", "evan_at": "away"})
	_cast({"evan": "ride", "lucas": "ride"})
	_objective("Ride up with them")
	_hang_printout()
	var gate: CareerGate = world.find_child("CareerGate", true, false)
	goal_at = _ground(CareerMap.GATE[0], CareerMap.GATE[1]) + Vector3.UP
	await _until("cast", {"who": "evan", "what": "at_gate"})
	await _near(goal_at, 12.0, "gate")
	goal_at = null
	_objective("")
	await _pause(5.5)                              # he reads it; he reads it again
	await _say("EVAN", "They spelled Dunmore right.")
	var at: Transform3D = gate.notice_at()
	world.foot.remove_thing("notice")
	world.add_use({"at": at.origin, "label": "Read it", "use": "notice", "near": 2.2, "first": 1.5})
	_objective("Read what's on the gate")
	goal_at = at.origin
	await _until("used", {"thing": "notice"})
	goal_at = null
	world.foot.remove_thing("notice")
	_objective("")
	await _read(at)
	await talk.chapter_end("CHAPTER END")


## Halfway through, another shovel starts on the other side of the lip.
func _and_lucas() -> void:
	while _at_step("dig") and int(Career.flag("dig_cuts", 0)) < CareerDig.CUTS:
		await _pause(0.4)
		if not is_inside_tree():
			return
	if not _at_step("dig"):
		return
	_cast({"lucas": "dig"})
	while _at_step("dig") and not (world.people.lucas.visible and world.people.lucas.pose == "dig"):      # (he walks in)
		await _pause(0.3)
		if not is_inside_tree():
			return
	await _pause(4.0)
	await _say("LUCAS", "It's too wet, right? It smears. That means wait.")


## Something Evan does with his hands (career_people.gd), when that's in; the story goes on either way.
func _does(what: String) -> void:
	if not world.people.has_method(what):
		await _pause(2.0)
		return
	var done := [false]
	world.people.call(what, func() -> void: done[0] = true)
	var t := 0.0
	while not done[0] and t < 30.0:
		t += get_process_delta_time()
		await _frame()


func _hang_printout() -> void:
	var paper := CareerPrintout.new(career)
	add_child(paper)
	for k in 20:                                   # (the gate puts the notice up when it sees the flag)
		var gate: CareerGate = world.find_child("CareerGate", true, false)
		if gate and gate.printout:
			paper.hang(gate.printout)
			return
		await _pause(0.25)


## Your eyes go to the notice, then down to what's stapled behind it, and stay there.
func _read(at: Transform3D) -> void:
	var foot: CareerFoot = world.foot
	foot.locked = true
	foot.hands_taken = true
	var cam := Camera3D.new()
	cam.near = 0.03
	cam.fov = 40.0
	add_child(cam)
	var old := get_viewport().get_camera_3d()
	var was := old.global_transform
	var gate: CareerGate = world.find_child("CareerGate", true, false)
	var top := at * Transform3D(Basis(), Vector3(0, 0.12, 0.72))
	var paper: Transform3D = gate.printout.global_transform if gate and gate.printout else at
	var low := paper * Transform3D(Basis(), Vector3(0, 0.0, 0.64))              # all of it
	var tag := paper * Transform3D(Basis(), Vector3(0, -0.105, 0.36))           # then down to what's under the picture
	cam.global_transform = was
	cam.make_current()
	var tw := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(cam, "global_transform", top, 1.6)
	tw.tween_interval(3.6)
	tw.tween_property(cam, "global_transform", low, 2.2)
	tw.tween_interval(3.4)
	tw.tween_property(cam, "global_transform", tag, 3.0)
	tw.tween_interval(3.6)
	await tw.finished
	_after_read = func() -> void:
		cam.queue_free()
		if is_instance_valid(old):
			old.make_current()
		foot.locked = false
		foot.hands_taken = false
	get_tree().create_timer(3.0).timeout.connect(func() -> void: _after_read.call())     # (under the black)


var _after_read := Callable()


# ------------------------------------------------------------------ helpers

func _cast(who: Dictionary) -> void:
	Career.set_flag("cast", who)


## Money that goes whether you've got it or not (a clinic, a tube you wasted): the bank shows it below zero.
func _bill(amount: int, why: String) -> void:
	career.earn(-amount, why)


func _ground(x: float, z: float) -> Vector3:
	return Vector3(x, world.terrain.get_height(x, z), z)


## The clock, the sky and where you are, when only the time of day has moved.
func _jump(f: Dictionary) -> void:
	_world(f)
	world._when = [str(Career.flag("day", "")), bool(Career.flag("evening", true))]
	await world._new_time()


## Until the world's caught up with a new day: the black's over and you're standing in it.
func _settled() -> void:
	await _pause(0.6)
	while world.opening():
		await _frame()


## Like _wait, but it may have happened already, while somebody was talking. secs > 0: don't wait past
## that (somebody's walk that got stuck mustn't stop the story).
func _until(name: String, want := {}, secs := 0.0) -> Dictionary:
	for h: Array in _heard:
		if h[0] == name and _fits(h[1], want):
			_heard.erase(h)
			return h[1]
	waiting_for = [name, want]
	var t := 0.0
	while secs <= 0.0 or t < secs:
		await _frame()
		t += get_process_delta_time()
		for h: Array in _heard:
			if h[0] == name and _fits(h[1], want):
				waiting_for = []
				_heard.erase(h)
				return h[1]
	waiting_for = []
	push_warning("CareerStory2: went on without %s %s" % [name, want])
	return {}


static func _fits(d: Dictionary, want: Dictionary) -> bool:
	for k: String in want:
		if d.get(k) != want[k]:
			return false
	return true


func _near(at: Vector3, r: float, place: String) -> void:
	await _until_at(func() -> bool:
		var d: Vector3 = world.where() - at
		return Vector2(d.x, d.z).length() < r, place)


## Until you're somewhere (a test can send the event "near" {place} instead).
func _until_at(there: Callable, place: String) -> void:
	waiting_for = ["near", {"place": place}]
	while not there.call():
		await _frame()
		for h: Array in _heard:
			if h[0] == "near" and str(h[1].get("place", "")) == place:
				_heard.erase(h)
				waiting_for = []
				return
	waiting_for = []
