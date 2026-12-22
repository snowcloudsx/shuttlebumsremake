class_name CareerSeason
extends RefCounted
## Which season the story's map is in: "mud" (chapter 1, and anything that doesn't say) or "dry"
## (chapter 2: the first dry Saturday). The ground is shaped and coloured by it, so it's read once,
## as the map is built (Terrain.generate), from the save's flag `season`. A story that changes it
## calls turn() while the screen's black: the map is built again.
##
## At "mud" everything here hands back what it was given: the map is chapter 1's, to the last blade.
## Tests: `-- --career --season dry` (`--pit --season dry` without the story).

## Words that belong to the script (career/chapter2_location_tag.md, approved 2026-12-21), as they're
## written there. plates: state -> its name; stump: what's cut into its back; notice: the state's notice.
## The script says "five sets of initials" and not which: these are stand-ins (E and N are Evan and Nora).
const SCRIPT := {
	"plates": {"ma": "MASSACHUSETTS", "ny": "NEW YORK", "ct": "CONNECTICUT", "vt": "VERMONT"},
	"stump": ["ED", "NP", "JR", "TK", "SB", "4-08"],
	"notice": ["UNAUTHORIZED TRAIL CONSTRUCTION", "DUNMORE CUT", "AREA CLOSED PENDING REVIEW"]}

static var _dry := false


## Terrain, before it shapes the career map.
static func read() -> void:
	_dry = _wanted() == "dry"


static func dry() -> bool:
	return _dry


static func _wanted() -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--season")
	if i >= 0 and i + 1 < a.size():
		return a[i + 1]
	if Career.instance:
		return str(Career.flag("season", "mud"))
	if not (Career.wanted or a.has("--career")) or CareerCheck.wanted():
		return "mud"                       # (no story running, or a test that starts a fresh one)
	var cf := ConfigFile.new()
	if cf.load(Career.SAVE_PATH) != OK:
		return "mud"
	return str((cf.get_value("career", "flags", {}) as Dictionary).get("season", "mud"))


## The story's in another season than the map that's standing.
static func stale() -> bool:
	return Career.instance != null and _wanted() != ("dry" if _dry else "mud")


## Saves and builds the map again in the story's season. Call it between beats (the story picks up
## from the save), with the screen black.
static func turn(main: Node) -> void:
	if not stale():
		return
	Career.instance.save()
	main.get_tree().reload_current_scene.call_deferred()


## It rained in the night (chapter 2's last beat, flag `rained`): the lip's wet, the rest is drying out.
static func rained() -> bool:
	return _dry and (bool(Career.flag("rained", false)) or OS.get_cmdline_user_args().has("--rained"))


## Is the rutted lip as dry as the rest of it? (Chapter 1's is always wet.)
static func lip_dry() -> bool:
	return _dry and not rained()


## The sky the world was going to show, on a dry day: high thin cloud, clear air, dry ground.
static func sky(wx: Dictionary) -> Dictionary:
	if _dry:
		wx["w_clouds"] = float(wx["w_clouds"]) * 0.36
		wx["w_fog"] = 0.015
		wx["w_wind"] = 0.32
		wx["w_ground"] = 1
		if rained():                       # the front's just gone through: washed, low cloud breaking up
			wx["w_clouds"] = clampf(float(wx["w_clouds"]) * 2.0, 0.35, 0.6)
			wx["w_fog"] = 0.06
			wx["w_ground"] = 2
	return wx


## What a colour is once it's dried out.
static func tone(mud: Color, dried: Color) -> Color:
	return dried if _dry else mud
