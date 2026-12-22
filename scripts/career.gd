class_name Career
extends Node
## Career mode: the save, and the seam between the story and the world (career/PLAN.md).
##
## One Career node lives under main while a career is being played (Career.instance; null
## otherwise). Everything else talks to it through the static functions below, so the world
## (Track B: the Pit, the shop, the dig) and the story (career_story.gd) never call into each
## other: the world reports what happened with Career.event(), the story listens to `happened`;
## the story asks for changes with set_flag(), the world listens to `world_changed`.
##
## Saved in user://career.cfg (one career for now): chapter, beat, money, handle, flags, the
## messages and posts the phone shows. The story saves at the start of every beat, so quitting
## mid-beat replays that beat from its start.

signal happened(name: String, data: Dictionary)     # the world: something happened (see PLAN.md)
signal world_changed                                 # the story changed a flag the world shows
signal money_changed(amount: int, delta: int)
signal message_added(thread: String, msg: Dictionary)
signal post_changed(index: int)

const SAVE_PATH := "user://career.cfg"
const START_MONEY := 300

static var instance: Career = null
## Set by begin() before the scene reloads; main sees it and calls attach() (cleared by finish()).
static var wanted := false

var chapter := 1
var beat := 1
var money := START_MONEY
var handle := ""
var place := ""                       # where the rider is: "road", "pit", "shop", "unit9", ...
var flags := {}
## thread -> [{from, text, t (career clock, s)}]; "lucas" is the only thread in chapter 1
var threads := {}
## [{clip (replay path or ""), caption, tag (location or ""), views, comments: [text], t}]
var posts: Array = []
var clock := 0.0                      # seconds played in this career (for message times)
## the bank's history, oldest first: [{text, delta, day}] (the phone's Bank app)
var ledger: Array = []


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _process(delta: float) -> void:
	clock += delta


# ------------------------------------------------------------------ starting and leaving

## Main menu > CAREER: onto the career map; the caller reloads the scene, then main calls attach().
static func begin() -> void:
	wanted = true
	CareerWorld.enter("pit")


## Called by main (once the world is built) when a career is wanted: the career, its phone, its
## lines and its story, wired to main.career_world. Leaving to the main menu ends the visit.
static func attach(main: Node) -> Career:
	var c := Career.new()
	c.name = "Career"
	main.add_child(c)
	if CareerCheck.wanted():
		erase_save()                   # (the test start: a fresh career every run)
	c.load_save()
	CareerCheck.seed_beat(c)
	c.place = ""                       # (the world says where you are: CareerWorld, CareerMap.PLACES)
	var phone := CareerPhone.new(c)
	main.add_child(phone)
	var talk := CareerDialogue.new()
	main.add_child(talk)
	var story := CareerStory.new(c, phone, talk)
	main.add_child(story)
	var world: CareerWorld = main.get("career_world")
	if world:
		c.world_changed.connect(func() -> void: world.apply(_for_world(c.flags)))
		world.apply(_for_world(c.flags))
	main.hud.main_menu_requested.connect(func() -> void: finish(main), CONNECT_ONE_SHOT)
	if CareerCheck.wanted():
		var chk := CareerCheck.new()
		chk.story = story
		chk.phone = phone
		main.add_child(chk)
	story.run.call_deferred()
	return c


## Off the career map and back to the player's own world (saves first).
static func finish(main: Node) -> void:
	if instance:
		instance.save()
	wanted = false
	CareerWorld.leave()
	main.get_tree().paused = false
	main.get_tree().reload_current_scene.call_deferred()


## The story's flags in the world's words (CareerWorld.apply): only the keys it knows.
static func _for_world(f: Dictionary) -> Dictionary:
	var out := {}
	if f.has("lip"):
		out["lip"] = f["lip"]
	if f.has("rope"):
		out["rope"] = f["rope"]
	if f.has("wheel"):
		out["wheel"] = CareerWorld.BENT if f["wheel"] == "bent" else 0.0
	return out


# ------------------------------------------------------------------ the seam (static)

## The world reports something (names in career/PLAN.md). No career running: nothing happens.
static func event(name: String, data := {}) -> void:
	if instance:
		if name == "arrived":
			instance.place = str(data.get("place", ""))
		instance.happened.emit(name, data)


static func running() -> bool:
	return instance != null


static func flag(name: String, default: Variant = false) -> Variant:
	return instance.flags.get(name, default) if instance else default


## Set a flag the world shows (rope up, lip state, time of day...); the world re-reads world_state().
static func set_flag(name: String, value: Variant) -> void:
	if instance == null or instance.flags.get(name) == value:
		return
	instance.flags[name] = value
	instance.world_changed.emit()


## Everything the world needs to draw the story's state, in one place.
static func world_state() -> Dictionary:
	if instance == null:
		return {}
	return instance.flags.duplicate()


static func set_place(p: String) -> void:
	if instance and instance.place != p:
		event("arrived", {"place": p})


# ------------------------------------------------------------------ money, messages, posts

func pay(amount: int, why := "") -> bool:
	if amount > money:
		return false
	money -= amount
	_book(why, -amount)
	money_changed.emit(money, -amount)
	return true


func earn(amount: int, why := "") -> void:
	money += amount
	_book(why, amount)
	money_changed.emit(money, amount)


func _book(why: String, delta: int) -> void:
	if why == "":
		why = str(flags.get("money_reason", "Card"))
	ledger.append({"text": why, "delta": delta, "day": str(flags.get("day", ""))})


func add_message(thread: String, from: String, text: String) -> Dictionary:
	var m := {"from": from, "text": text, "t": clock, "day": str(flags.get("day", "")), "time": str(flags.get("time", "")), "pm": bool(flags.get("evening", false))}
	if not threads.has(thread):
		threads[thread] = []
	(threads[thread] as Array).append(m)
	message_added.emit(thread, m)
	return m


func add_post(clip: String, caption: String, tag: String) -> int:
	posts.append({"clip": clip, "caption": caption, "tag": tag, "views": 0, "comments": [], "t": clock})
	post_changed.emit(posts.size() - 1)
	return posts.size() - 1


func update_post(i: int, views: int, comment := "") -> void:
	var p: Dictionary = posts[i]
	p["views"] = views
	if comment != "":
		(p["comments"] as Array).append(comment)
	post_changed.emit(i)


# ------------------------------------------------------------------ save

static func has_save() -> bool:
	var cf := ConfigFile.new()
	return cf.load(SAVE_PATH) == OK and cf.has_section_key("career", "beat")


func save() -> void:
	var cf := ConfigFile.new()
	for k in ["chapter", "beat", "money", "handle", "flags", "threads", "posts", "clock", "ledger"]:
		cf.set_value("career", k, get(k))
	cf.save(SAVE_PATH)


func load_save() -> bool:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return false
	chapter = int(cf.get_value("career", "chapter", 1))
	beat = int(cf.get_value("career", "beat", 1))
	money = int(cf.get_value("career", "money", START_MONEY))
	handle = str(cf.get_value("career", "handle", ""))
	flags = cf.get_value("career", "flags", {})
	threads = cf.get_value("career", "threads", {})
	posts = cf.get_value("career", "posts", [])
	clock = float(cf.get_value("career", "clock", 0.0))
	ledger = cf.get_value("career", "ledger", [])
	return true


static func erase_save() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
