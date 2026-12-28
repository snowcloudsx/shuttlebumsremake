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

## The switch for career mode. Hidden 2026-12-28 (the user: off while the rest of the game is
## polished). false: no CAREER on the main menu, and nothing starts the story or the Pit (not
## --career, not --pit, so the career and Pit checks don't run either). All the code stays; true
## brings it back as it was.
const ENABLED := false

const SAVE_PATH := "user://career.cfg"
const START_MONEY := 300

static var instance: Career = null
## Set by begin() before the scene reloads; main sees it and calls attach() (cleared by finish()).
static var wanted := false
## You've left it since the game was started with --career (play_the_story.bat): don't go back in by itself.
static var _left := false
static var _to_menu := false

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
var over := false                     # you've left: what's saved stays as it was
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
	if not ENABLED:
		return
	wanted = true
	_left = false
	CareerWorld.enter("pit")


## Is this scene to be the story: picked on the main menu, or the game was started with --career?
static func asked() -> bool:
	return ENABLED and (wanted or not _left and OS.get_cmdline_user_args().has("--career"))


## Only once after leaving: the main menu's what you left for.
static func to_menu() -> bool:
	var was := _to_menu
	_to_menu = false
	return was


## Called by main (once the world is built) when a career is wanted: the career, its phone, its
## lines and its story, wired to main.career_world. Pause > Leave story ends the visit.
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
	var story: CareerStory = CareerStory2.new(c, phone, talk) if c.chapter > 1 else CareerStory.new(c, phone, talk)
	main.add_child(story)
	var world: CareerWorld = main.get("career_world")
	if world:
		c.world_changed.connect(func() -> void: world.apply(_for_world(c.flags)))
		world.apply(_for_world(c.flags))
	main.hud.set_story(func() -> void: finish(main))
	if CareerCheck.wanted():
		var chk := CareerCheck.new()
		chk.story = story
		chk.phone = phone
		main.add_child(chk)
	story.run.call_deferred()
	return c


## Off the career map and back to the player's own world, the main menu open (saves first).
static func finish(main: Node) -> void:
	if _to_menu:                          # (already on the way)
		return
	if instance:
		instance.save()
		instance.over = true
	wanted = false
	_left = true
	_to_menu = true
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


## You've had `thread` open. Where the other end gets read receipts (flag "receipts": [thread]),
## the last text keeps when you read it: they know.
func read_thread(thread: String) -> void:
	var left: Dictionary = (flags.get("unread_threads", {}) as Dictionary).duplicate()
	left.erase(thread)
	set_flag("unread_threads", left)
	var n := 0
	for k: String in left:
		n += int(left[k])
	set_flag("unread_messages", n)
	var list: Array = threads.get(thread, [])
	if thread in (flags.get("receipts", []) as Array) and not list.is_empty() and not (list[-1] as Dictionary).has("read"):
		list[-1]["read"] = str(flags.get("time", ""))
		list[-1]["read_pm"] = bool(flags.get("evening", false))


func unread_in(thread: String) -> int:
	return int((flags.get("unread_threads", {}) as Dictionary).get(thread, 0))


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


## Chapter 2: what you do about a post that's already up. It's all kept (what the tag said, what a
## deleted post was), because other people kept it too.
func set_post_tag(i: int, on: bool) -> void:
	var p: Dictionary = posts[i]
	if on:
		p["tag"] = str(p.get("tag_was", p["tag"]))
	elif str(p["tag"]) != "":
		p["tag_was"] = p["tag"]
		p["tag"] = ""
	post_changed.emit(i)


func delete_post(i: int) -> void:
	posts[i]["deleted"] = true
	post_changed.emit(i)


## "up" (as you posted it, tag and all), "untagged" (up, never had a tag), "tag_off" or "deleted".
func post_state(i: int) -> String:
	var p: Dictionary = posts[i]
	if bool(p.get("deleted", false)):
		return "deleted"
	if str(p["tag"]) != "":
		return "up"
	return "tag_off" if str(p.get("tag_was", "")) != "" else "untagged"


# ------------------------------------------------------------------ save

static func has_save() -> bool:
	var cf := ConfigFile.new()
	return cf.load(SAVE_PATH) == OK and cf.has_section_key("career", "beat")


func save() -> void:
	if over:                              # (left: the story's last lines run out with no waits in them)
		return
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
