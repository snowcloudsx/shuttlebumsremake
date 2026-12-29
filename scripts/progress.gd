class_name Progress
extends CanvasLayer
## Rider level and medals: something to work toward.
##
## XP comes from riding: distance (DIST_XP every DIST_STEP metres), tricks you land (whips scored
## by how far the bike is laid over, 360s, flips; several in one air multiply), airtime, finishing a
## race (FINISH_XP) and medals (the first time you reach each one on a track). A trick only pays once
## the landing is ridden away (LAND_CHECK s without a crash); crash it and it shows BAILED. Levels need a little more XP each time (xp_for_level). New
## levels show how much you've ridden; they unlock nothing (2026-12-19, user: "remove rewards just have the levels
## be a marking of how much you played": any picture can go on the rider and bike anyway).
##
## Medals are per race track, measured against its record (the fastest time by someone other than
## you): gold within 10%, silver 25%, bronze 50% (MEDAL_STEPS); with no one else's time yet,
## finishing is bronze. The best medal you've earned on a track is kept
## even if the record gets faster later. Only shared (ranked) tracks give medals.
##
## On screen (setting "Trick & XP popups"): a tilted trick sticker at the right edge that builds the
## trick's name as you do it ("RIGHT 360 FLAT WHIP HIGH"), then gets a tag on landing (CLEAN /
## BAILED, metres, XP counting up) and a
## LEVEL UP sticker above it with a fanfare (the only sound). Both hug the right edge, and wait while a menu is open. Everything is kept in user://progress.cfg. One instance (main.gd); the Garage, race and pause
## menu read it through the static functions.

signal changed                    # XP, level or medals changed
## A trick (or plain air, or a manual) ridden away clean: {name, tricks, air (s)} (Tutorial).
signal trick_landed(info: Dictionary)

const SAVE := "user://progress.cfg"
const DIST_STEP := 200.0
const DIST_XP := 5
const MIN_AIR := 0.6                         # seconds of air before airtime pays
const AIR_XP := 10.0                         # per second of air
const LAND_CHECK := 0.6                      # ride away this long without crashing for it to count
## Whips: degrees the bike is laid over (peak), and the name for each step up.
const WHIP_TIERS := [[25.0, "WHIP"], [45.0, "TWEAKED WHIP"], [65.0, "FLAT WHIP"], [80.0, "PANCAKE WHIP"]]
const WHIP_XP := 0.004                       # × degrees²: 30° 4, 50° 10, 70° 20, 85° 29
const WHIP_XP_MOST := 100.0                  # (past flat, on the motocross bike with that turned up, pays no more than this)
## Laid over, the trick is named by where the nose points against the way you're flying (at the
## deepest lay-over): nearly straight is a TABLETOP (flat but still pointing where you go: the
## hardest to hold), turned against the lay-over is a WHIP, turned with it a TURNDOWN.
const TABLE_STRAIGHT := 22.0                 # degrees of nose off the travel direction
const TABLE_STEERED := 37.0                  # ... steered against the whip, which is how you ask for a tabletop
const TABLE_TIERS := [[40.0, "TABLETOP"], [65.0, "FLAT TABLETOP"], [80.0, "FULL TABLE"]]
const TURNDOWN_TIERS := [[30.0, "TURNDOWN"], [50.0, "DEEP TURNDOWN"], [70.0, "FULL TURNDOWN"]]
const TABLE_XP := 1.3                        # × the whip XP for the same lay-over
const TURNDOWN_XP := 1.2
## SCRUB: off a lip laid over, flying lower than the lip would throw you, or absorbing it: tuck held
## up the lip until the wheels leave (that's how you scrub with body drive, where the bike leaves
## at the angle it climbs, so the angles alone can't tell).
const SCRUB_LIP := 10.0                      # degrees: a lip at least this steep
const SCRUB_LOW := 0.6                       # launched at most this much of the lip's angle
const SCRUB_LEAN := 25.0                     # laid over at least this much leaving it
const SCRUB_XP := 25
## Manuals: riding on one wheel (rear: MANUAL, or WHEELIE when pedalling; front: NOSE MANUAL),
## scored per metre once they last MANUAL_MIN_T s; a quick tap of the other wheel is forgiven.
const MANUAL_MIN_T := 0.8
const MANUAL_GRACE := 0.15
const MANUAL_XP := {"MANUAL": 2.0, "WHEELIE": 1.0, "NOSE MANUAL": 4.0}
## Rail slides (bike.gd grinding): named by how crossed up the bike sits on the rail, per metre.
const GRIND_MIN_T := 0.3
const GRIND_XP := 6.0
const SPIN_XP := 150                         # per 360 (a 180 a quarter of it)
## Fakie: landing backwards, spinning out of it (a HALF CAB is 180, a FULL CAB 360), tricks done
## from it, and riding it, per metre once it's lasted FAKIE_MIN_T s.
const FAKIE_LAND_XP := 30
const CAB_XP := 45
const FAKIE_TRICK_XP := 25
const FAKIE_XP := 2.5
const FAKIE_MIN_T := 0.8
const FAKIE_MOST := 80.0                     # metres: rolling down a whole hill pays no more than this
const FLIP_XP := 250                         # per flip
const COMBO_STEP := 0.5                      # each extra trick in one air adds ×0.5
static var CARD: Color:                  # the trick sticker
	get:
		return UiStyle.ACCENT
const CARD_GOLD := Color("#e6b84a")          # PANCAKE whips, flips, 720s: gold lettering on a black one
const CARD_BAIL := Color("#a39a90")           # washed out
const CARD_PAPER := Color("#f1e7d3")
const CARD_INK := UiStyle.STICKER_INK
const TAG_BG := UiStyle.STICKER_INK          # the tag hung on its corner
const GREEN := Color("#b5e35a")              # CLEAN (lime)
const FINISH_XP := 30
const MEDAL_XP := [0, 50, 100, 200]          # none, bronze, silver, gold (the first time)
const MEDAL_NAMES := ["", "Bronze", "Silver", "Gold"]
const MEDAL_COLORS := [Color.WHITE, Color("#cd8a52"), Color("#c9ced6"), Color("#f2c94c")]
const MEDAL_STEPS := [0.0, 1.5, 1.25, 1.10]  # × the record: at or under this for bronze / silver / gold

## What unlocks: [kind ("kit" rider, "bike" paint), index in GarageLook.KITS / BIKE_KITS, needs].
## needs: a level (int), or "gold" (a gold medal on any track). Kits not listed are always open.
## [kind ("kit" rider, "bike" paint), index, needs: a level or "gold"]: empty, everything is open.
## (Was 5 kits and 5 paints up to level 10 and a gold medal.)
const UNLOCKS := []

static var xp := 0
static var medals := {}           # track id -> 1 bronze, 2 silver, 3 gold
static var school_done := {}      # Tutorial step "t:" + id -> true (older: Trick school lesson ids)
static var _loaded := false
## The account this progress belongs to (AccountSync.account_key; "" = none yet), the XP that account
## earned on other devices (part of xp), and this install's id for it. Other accounts that played
## here keep theirs in _others_here until they sign in again.
static var account := ""
static var xp_elsewhere := 0
static var device := ""
static var _others_here := {}


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SAVE) == OK:
		xp = int(cf.get_value("rider", "xp", 0))
		medals = cf.get_value("rider", "medals", {})
		school_done = cf.get_value("rider", "school", {})
		account = str(cf.get_value("account", "key", ""))
		xp_elsewhere = int(cf.get_value("account", "xp_elsewhere", 0))
		map_xp_seen = cf.get_value("account", "map_xp_seen", {})
		_base = cf.get_value("rider", "curve_base", [])
		device = str(cf.get_value("account", "device", ""))
		_others_here = cf.get_value("account", "others_here", {})
		if _base.is_empty() and xp > 0:
			_set_base()            # first start with the slower curve: keep the level this save has
			_write()
	if device == "":
		device = Crypto.new().generate_random_bytes(12).hex_encode()


static func _write() -> void:
	var cf := ConfigFile.new()
	cf.set_value("rider", "xp", xp)
	cf.set_value("rider", "curve_base", _base)
	cf.set_value("rider", "medals", medals)
	cf.set_value("rider", "school", school_done)
	cf.set_value("account", "key", account)
	cf.set_value("account", "xp_elsewhere", xp_elsewhere)
	cf.set_value("account", "map_xp_seen", map_xp_seen)
	cf.set_value("account", "device", device)
	cf.set_value("account", "others_here", _others_here)
	cf.save(SAVE)


## XP earned on this device (what it reports to the account).
static func earned_here() -> int:
	ensure_loaded()
	return maxi(xp - xp_elsewhere, 0)


## This progress is `key`'s now. Progress from before any account joins the first one that signs
## in; another account's is put aside, so nobody takes someone else's level.
static func bind_account(key: String) -> void:
	ensure_loaded()
	if key == account or key == "":
		return
	if account != "":
		_others_here[account] = {"xp": xp, "elsewhere": xp_elsewhere, "medals": medals, "school": school_done}
		var mine: Dictionary = _others_here.get(key, {})
		_others_here.erase(key)
		xp = int(mine.get("xp", 0))
		xp_elsewhere = int(mine.get("elsewhere", 0))
		medals = mine.get("medals", {})
		school_done = mine.get("school", {})
	account = key
	_write()


## What the account has: its total XP, how much of that it knows from this device, medals, lessons.
static func merge_account(total: int, from_here: int, their_medals: Dictionary, lessons: Array) -> void:
	var here := maxi(earned_here(), from_here)      # (XP earned while the request was out stays)
	xp_elsewhere = maxi(total - from_here, 0)
	xp = xp_elsewhere + here
	for id: String in their_medals:
		medals[id] = maxi(int(medals.get(id, 0)), clampi(int(their_medals[id]), 0, 3))
	for id: Variant in lessons:
		school_done[str(id)] = true
	_write()


## XP needed to go from level n to n + 1: 200, 300, 400 … up to level 10, then half as much again
## each level (1650 for 10 -> 11, 1800, 1950 …; 2026-12-19, user: people levelled too fast).
const SLOW_FROM := 10
const SLOW_BY := 1.5


static func xp_for_level(n: int) -> int:
	var base := 200 + 100 * (n - 1)
	return base if n < SLOW_FROM else roundi(base * SLOW_BY)


static func _old_xp_for_level(n: int) -> int:
	return 200 + 100 * (n - 1)


## Nobody lost a level to the slower curve: the XP a save had when it came in is counted on the old
## curve (_base = [xp, level, XP into it]), and only what comes after on the new one.
static var _base := []


static func _set_base() -> void:
	var n := 1
	var left := xp
	while left >= _old_xp_for_level(n):
		left -= _old_xp_for_level(n)
		n += 1
	_base = [xp, n, left]


static func level() -> int:
	ensure_loaded()
	return level_of(xp).x


## XP into the current level, and the XP that level needs.
static func level_progress() -> Vector2i:
	ensure_loaded()
	var l := level_of(xp)
	return Vector2i(l.y, l.z)


## For a total XP: (level, XP into it, XP it needs).
static func level_of(total: int) -> Vector3i:
	var n := 1
	var left := total
	if _base.size() == 3 and total >= int(_base[0]):
		n = int(_base[1])
		left = int(_base[2]) + total - int(_base[0])
	while left >= xp_for_level(n):
		left -= xp_for_level(n)
		n += 1
	return Vector3i(n, left, xp_for_level(n))


static func has_gold() -> bool:
	ensure_loaded()
	return medals.values().has(3)


## What a stock kit needs: "" when it's open, else e.g. "Level 4" or "A gold medal".
static func lock_reason(kind: String, index: int) -> String:
	for u: Array in UNLOCKS:
		if u[0] == kind and int(u[1]) == index:
			if str(u[2]) == "gold":
				return "" if has_gold() else "Win a gold medal on any race track"
			return "" if level() >= int(u[2]) else "Reach rider level %d" % int(u[2])
	return ""


static func medal_for(ms: int, record_ms: int) -> int:
	if record_ms <= 0:
		return 1                  # nobody else's time to beat yet: bronze for finishing
	var m := 0
	for i in range(1, 4):
		if ms <= roundi(record_ms * MEDAL_STEPS[i]):
			m = i
	return m


## The time each medal needs on a track whose record is record_ms: [bronze, silver, gold].
static func medal_times(record_ms: int) -> Array[int]:
	var out: Array[int] = []
	for i in range(1, 4):
		out.append(roundi(record_ms * MEDAL_STEPS[i]))
	return out


# ---------------------------------------------------------------- earning

var main: Node
var _dist := 0.0
var _save_in := 0.0
var _dirty := false
# the jump in progress
var _air := false
var _air_t := 0.0
var _takeoff_roll := 0.0
var _roll_peak := 0.0                        # degrees, signed by side
var score_tests := false                     # main.gd's riding tests that check what a trick is scored as
var _turned_down := false                     # a Turndown by steering was thrown this air (Bike._td_air)
var _steered_t := 0.0                        # s steered firmly against the whip this air (a tabletop)
var _spin := 0.0                             # radians turned about the vertical
var _flip := 0.0                             # radians turned nose over tail
var _from_fakie := false                     # it left the ground backwards
var _land_t := 0.0                           # > 0: checking the landing
var _landed: Dictionary = {}                 # the jump waiting on a clean landing (_air_score + dist)
var _takeoff_pos := Vector3.ZERO
var _last_pos := Vector3.INF
var _peak_t := 0.0                           # air time when the whip was deepest
var _peak_yaw := 0.0                         # nose off the travel direction then (degrees)
var _lip := 0.0                              # steepest climb just before leaving the ground (deg)
var _lip_at := 0.0
var _launch := 0.0                           # the angle you actually left at (deg)
var _early_roll := 0.0                       # lay-over while leaving the lip
var _tuck_lip := false                       # tuck held on the ground, the last moment before leaving it
var _absorbed := false                       # ... for this air
# a manual in progress
var _man_kind := ""
var _man_t := 0.0
var _man_dist := 0.0
var _man_gap := 0.0
var _man_pedal := 0.0
# riding backwards
var _fk_t := 0.0
var _fk_dist := 0.0
var _fk_gap := 0.0
# on screen
var _root: Control
# the trick card: a tilted sticker right of the rider, with a tag hanging off its corner
var _card_box: Control
var _card_move: Control
var _card: PanelContainer
var _card_style: StyleBoxFlat
var _card_text: Label
var _tag: PanelContainer
var _tag_status: Label
var _tag_dist: Label
var _tag_xp: Label
var _card_tween: Tween
var _card_name := ""
var _banner: Control
var _banner_card: PanelContainer
var _banner_tag: PanelContainer
var _banner_num: Label
var _banner_sub: Label
var _flash: ColorRect
var _queue: Array = []                       # level-ups waiting: [level, unlocked text]
var _banner_t := 0.0
# sound
var _players: Array[AudioStreamPlayer] = []
var _next_player := 0
var _notes := {}


func _ready() -> void:
	layer = 6
	add_to_group("hud_preview")
	process_mode = Node.PROCESS_MODE_ALWAYS
	ensure_loaded()
	_build_ui()
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_players.append(p)


func _popups_on() -> bool:
	var hud = main.get("hud") if main else null
	return hud == null or bool(hud.settings.get("xp_popups", true))


## Called by Race at a ranked finish. Returns the medal earned on this run (0 none).
func race_finished(track_id: String, ms: int, record_ms: int) -> int:
	var m := medal_for(ms, record_ms)
	var had := int(medals.get(track_id, 0))
	var gold_before := has_gold()
	if m > had:
		medals[track_id] = m
		var gain: int = MEDAL_XP[m] - MEDAL_XP[had] + FINISH_XP
		_card_land("%s MEDAL" % MEDAL_NAMES[m].to_upper(), "FINISH", GREEN if m == 3 and not gold_before else Color.WHITE,
			"", gain, 2 + m, MEDAL_COLORS[m])
		add_xp(gain, "medal")
	else:
		_card_land("FINISHED", "RACE", Color.WHITE, "", FINISH_XP, 1)
		add_xp(FINISH_XP, "finish")
	_dirty = true
	_save_in = 0.0
	changed.emit()
	return m


## Your maps' download XP (the server pays it into the account; it comes in with the account's
## total). Shows a card for what's new since last time; returns the new XP.
static var map_xp_seen := {}           # account -> the map XP already shown


func maps_paid(key: String, total: int) -> int:
	ensure_loaded()
	if key == "":
		return 0
	var had := int(map_xp_seen.get(key, -1))
	map_xp_seen[key] = total
	_write()
	if had < 0 or total <= had:
		return 0                       # (the first sync on this device just learns it)
	var gain := total - had
	var n := maxi(gain / 50, 1)
	_card_land("YOUR MAP WAS DOWNLOADED" if n == 1 else "YOUR MAPS: %d DOWNLOADS" % n, "COMMUNITY", GREEN, "", gain, 2)
	return gain


func add_xp(amount: int, _why: String) -> void:
	if amount <= 0 or (Engine.time_scale < 0.99 and not score_tests):      # (none in slow motion: the tweak menu)
		return
	var before := level()
	xp += amount
	_dirty = true
	var after := level()
	for n in range(before + 1, after + 1):
		var got := []
		for u: Array in UNLOCKS:
			if typeof(u[2]) == TYPE_INT and int(u[2]) == n:
				var kits: Array = GarageLook.KITS if u[0] == "kit" else GarageLook.BIKE_KITS
				got.append("%s %s" % [kits[int(u[1])][0], "kit" if u[0] == "kit" else "paint"])
		_queue.append([n, ("Unlocked: " + ", ".join(got) + " in the Garage") if not got.is_empty() else ""])
	if after > before and main and main.get("net"):
		main.net.look_changed()              # your level rides along with your outfit
	changed.emit()


func _riding() -> bool:
	if main == null or (bool(main.get("_auto")) and not score_tests):
		return false
	var hud = main.get("hud")
	if hud == null or (hud.is_menu_open() and not score_tests):
		return false
	for k in ["replay", "build"]:
		var n = main.get(k)
		if n and bool(n.get("active")):
			return false
	return true


func _process(delta: float) -> void:
	var hud = main.get("hud") if main and is_instance_valid(main) else null
	var covered: bool = hud != null and hud.is_menu_open()
	_root.visible = not covered or HudLayout.editing      # (stickers wait behind the menus)
	if not covered:
		_animate(delta)
	_save_in -= delta
	if _dirty and _save_in <= 0.0:      # (not only on quit: a closed browser tab never says so)
		_dirty = false
		_save_in = 10.0
		_write()
	if main == null or not is_instance_valid(main):
		return
	var bike = main.get("bike")
	if bike == null or not is_instance_valid(bike):
		return
	var ok: bool = _riding() and not bool(bike.get("is_crashed")) and not bool(bike.get("freeze"))
	if _land_t > 0.0 and not _air:
		_land_t -= delta
		if bool(bike.get("is_crashed")):
			_land_t = 0.0
			if not _landed.is_empty():
				_bail()
			_landed = {}
		elif _land_t <= 0.0:
			_pay_landing()
	if not ok:
		if _air and _land_t <= 0.0:
			_card_out()
		_air = false
		if _gr_name != "":
			if bool(bike.get("is_crashed")):
				_card_land(_gr_name, "BAILED", Color("#ff6b5a"), "", 0, -1)
			_gr_name = ""
		if _man_kind != "":
			if bool(bike.get("is_crashed")) and _man_t >= MANUAL_MIN_T:
				_card_land(_man_name(), "BAILED", Color("#ff6b5a"), "", 0, -1)
			_man_kind = ""
			_man_t = 0.0
		if _fk_t > 0.0:
			if bool(bike.get("is_crashed")) and _fk_t >= FAKIE_MIN_T:
				_card_land(_fakie_name(), "BAILED", Color("#ff6b5a"), "", 0, -1)
			_fk_t = 0.0
		return
	var v: Vector3 = bike.linear_velocity
	if v.length() > 2.0:
		_dist += v.length() * minf(delta, 0.1)
		if _dist >= DIST_STEP:
			_dist -= DIST_STEP
			add_xp(DIST_XP, "distance")
	if float(bike.get("since_ground")) < 0.05 and v.length() > 4.0:
		# the lip: the steepest the bike has been climbing over the last moment on the ground
		_lip = maxf(_lip - delta * 40.0, rad_to_deg(asin(clampf(v.y / v.length(), -1.0, 1.0))))
		if float(bike.get("since_ground")) < 0.01:
			_tuck_lip = bool(bike.get("in_tuck"))      # (while a wheel is still on the lip)
	_track_manual(bike, delta)
	_track_grind(bike)
	_track_air(bike, delta)
	_track_fakie(bike, delta)


# ---------------------------------------------------------------- tricks

static func _roll_of(b: Basis) -> float:
	var fwd := -b.z
	var lvl := Vector3.UP - fwd * fwd.y
	if lvl.length_squared() < 0.04:
		return 0.0
	return rad_to_deg(lvl.normalized().signed_angle_to(b.y, fwd))


func _track_air(bike: Node3D, delta: float) -> void:
	var since := float(bike.get("since_ground"))
	var b := bike.global_transform.basis
	# a reset (R) or any teleport mid-air or mid-landing is not a landing: drop the trick
	var jumped := _last_pos.distance_to(bike.global_position) > maxf(6.0, bike.linear_velocity.length() * delta * 4.0)
	_last_pos = bike.global_position
	if jumped:
		_air = false
		_landed = {}
		_land_t = 0.0
		_fk_t = 0.0
		_card_out()
		return
	if not _air:
		if since > 0.15:
			_air = true
			_air_t = since
			_takeoff_roll = _roll_of(b)
			_takeoff_pos = bike.global_position
			_roll_peak = 0.0
			_peak_t = 0.0
			_peak_yaw = 0.0
			_spin = 0.0
			_flip = 0.0
			_from_fakie = bool(bike.get("fakie"))
			_turned_down = false
			_steered_t = 0.0
			_lip_at = _lip
			_absorbed = _tuck_lip
			_lip = 0.0
			var v: Vector3 = bike.linear_velocity
			# the angle it left at: undo the gravity of the time since (the lip was `since` s ago)
			_launch = rad_to_deg(asin(clampf((v.y + 9.8 * since) / maxf(v.length(), 0.1), -1.0, 1.0)))
			_early_roll = absf(_takeoff_roll)
		return
	if since < 0.05 or bool(bike.get("grinding")):      # (onto a rail lands the air)
		_air = false
		_on_land(bike.global_position)
		return
	_air_t = since
	_turned_down = _turned_down or bool(bike.get("_td_air"))
	if float(bike.get("in_whip")) * float(bike.get("in_steer")) < -0.4 and not bool(bike.get("spinning")):
		_steered_t += delta
	if since < 0.4 / clampf(float(bike.get("whip_speed")), 0.3, 1.0):      # (a slower whip gets longer to lay over)
		_early_roll = maxf(_early_roll, absf(_roll_of(b)))
	var w: Vector3 = bike.angular_velocity
	_spin += w.dot(Vector3.UP) * delta
	_flip += w.dot(b.x) * delta
	if absf(-b.z.y) < 0.8 and absf(_flip) < deg_to_rad(60.0):
		var r := _roll_of(b)
		# off a leaned take-off (a berm) only what you add counts
		var added := r - _takeoff_roll * 0.7 if signf(r) == signf(_takeoff_roll) else r
		if absf(added) > absf(_roll_peak):
			if absf(added) > absf(_roll_peak) + 4.0:
				_peak_t = _air_t                 # when the whip got (nearly) its deepest
			_roll_peak = added
			_peak_yaw = rad_to_deg(float(bike.get("yaw_off")))
	var sc := _air_score(false)
	if sc.name != "" and _popups_on():
		_card_live(sc)


## On one wheel on the ground: the card counts the metres up; it pays when both wheels are back
## down (or you take off); a crash in it is BAILED.
func _track_manual(bike: Node3D, delta: float) -> void:
	var g: Array = bike.get("grounded")
	var pitch := rad_to_deg(asin(clampf(-bike.global_transform.basis.z.y, -1.0, 1.0)))
	var v: Vector3 = bike.linear_velocity
	var kind := ""
	if v.length() > 3.0 and float(bike.get("since_ground")) < 0.05:
		if g[0] and not g[1] and pitch > 4.0:
			kind = "MANUAL"
		elif g[1] and not g[0] and pitch < -3.0:
			kind = "NOSE MANUAL"
	if kind != "" and (_man_kind == "" or kind == _man_kind or _man_kind == "WHEELIE" and kind == "MANUAL"):
		if _man_kind == "":
			_man_kind = kind
			_man_t = 0.0
			_man_dist = 0.0
			_man_pedal = 0.0
		_man_gap = 0.0
		_man_t += delta
		_man_dist += v.length() * delta
		if kind == "MANUAL" and float(bike.get("in_throttle")) > 0.3:
			_man_pedal += delta
		var name := _man_name()
		if _man_t >= MANUAL_MIN_T and _popups_on() and not _air:
			_card_live({"name": name, "tier": 2 if _man_kind == "NOSE MANUAL" else 1})
		return
	if _man_kind == "":
		return
	_man_gap += delta
	if _man_gap < MANUAL_GRACE and float(bike.get("since_ground")) < 0.05:
		return                                   # a quick tap of the other wheel
	var word := _man_word()
	var t := _man_t
	var dist := _man_dist
	_man_kind = ""
	_man_t = 0.0
	if t < MANUAL_MIN_T:
		return
	var gain := roundi(dist * float(MANUAL_XP.get(word, 2.0)))
	_card_land("%s %d M" % [word, roundi(dist)], "CLEAN", GREEN, "%.1f S" % t, gain, 2 if word == "NOSE MANUAL" else 1)
	add_xp(gain, "manual")
	trick_landed.emit({"name": "%s %d M" % [word, roundi(dist)], "tricks": 1, "air": 0.0, "xp": gain})


## Riding backwards: the card counts the metres; it pays when that's over (you hop out of it, turn
## round or stop), and a crash in it is BAILED.
func _track_fakie(bike: Node3D, delta: float) -> void:
	var v: Vector3 = bike.linear_velocity
	if bool(bike.get("fakie")) and float(bike.get("since_ground")) < 0.08 and v.length() > 1.5:
		if _fk_t <= 0.0:
			_fk_dist = 0.0
		_fk_gap = 0.0
		_fk_t += delta
		_fk_dist += v.length() * delta
		# (the 180 that got you here keeps its card a while)
		if _fk_t >= FAKIE_MIN_T and _popups_on() and _land_t <= 0.0 and _man_kind == "" and (not _tag.visible or _fk_t > 2.0):
			_card_live({"name": _fakie_name(), "tier": 1})
		return
	if _fk_t <= 0.0:
		return
	_fk_gap += delta
	if _fk_gap < 0.2 and bool(bike.get("fakie")) and v.length() > 1.5:
		return                                   # a bump
	var t := _fk_t
	_fk_t = 0.0
	if t < FAKIE_MIN_T:
		return
	var gain := roundi(minf(_fk_dist, FAKIE_MOST) * FAKIE_XP)
	_card_land(_fakie_name(), "CLEAN", GREEN, "%.1f S" % t, gain, 1)
	add_xp(gain, "fakie")
	trick_landed.emit({"name": _fakie_name(), "tricks": 1, "air": 0.0, "xp": gain})


func _fakie_name() -> String:
	return "FAKIE %d M" % roundi(_fk_dist)


var _gr_name := ""              # the slide going on (named once it's held GRIND_MIN_T)
var _gr_dist := 0.0
var _gr_t := 0.0


## On a rail: the card names the slide and counts the metres; it pays when the bike leaves the
## rail still riding (a crash on it is BAILED, above).
func _track_grind(bike: Node3D) -> void:
	if bool(bike.get("grinding")):
		_gr_t = float(bike.get("grind_time"))
		_gr_dist = float(bike.get("grind_dist"))
		if _gr_t < GRIND_MIN_T:
			return
		var ang := float(bike.get("grind_angle"))
		var word := "BASH SLIDE" if ang > 65.0 else "CRANKSLIDE"
		if bool(bike.get("grind_edge")):
			word = "LEDGE " + word
		elif float(bike.get("grind_slope")) > 12.0:
			word = "HANDRAIL " + word
		_gr_name = "%s %d M" % [word, roundi(_gr_dist)]
		if _popups_on():
			_card_live({"name": _gr_name, "tier": 2 if _gr_dist > 4.0 else 1})
		return
	if _gr_name == "":
		return
	var name := _gr_name
	_gr_name = ""
	var gain := roundi(maxf(_gr_dist, 1.0) * GRIND_XP)
	_card_land(name, "CLEAN", GREEN, "%.1f S" % _gr_t, gain, 2 if _gr_dist > 4.0 else 1)
	add_xp(gain, "grind")
	trick_landed.emit({"name": name, "tricks": 1, "air": 0.0, "xp": gain})


func _man_word() -> String:
	if _man_kind == "MANUAL" and _man_pedal > _man_t * 0.5:
		return "WHEELIE"                         # pedalled most of the way: a wheelie, not a manual
	return _man_kind


func _man_name() -> String:
	return "%s %d M" % [_man_word(), roundi(_man_dist)]


## This air so far as one trick: {name, xp, tier 0..4, tricks}. The name is built the way riders
## say it: side, scrub, flip, spin, whip, HIGH ("RIGHT 360 FLAT WHIP HIGH"); name "" when
## nothing counts yet. `landed` adds what's only known at the end (airtime).
func _air_score(landed: bool) -> Dictionary:
	var words: Array[String] = []
	var gain := 0.0
	var tricks := 0
	var tier := 0
	var deg := absf(_roll_peak)
	# which lay-over trick: by where the nose points (see TABLE_STRAIGHT)
	var bt := main.get("bike") as Bike if main else null
	var tiers: Array = WHIP_TIERS
	var style_xp := 1.0
	if _turned_down:
		# Turndown by steering: the nose drops toward the ground, so it hardly points off to a side
		tiers = TURNDOWN_TIERS
		style_xp = TURNDOWN_XP
	elif deg >= TABLE_TIERS[0][0] and absf(_peak_yaw) < (TABLE_STEERED if _steered_t > 0.2 else TABLE_STRAIGHT):
		tiers = TABLE_TIERS
		style_xp = TABLE_XP
	elif absf(_peak_yaw) >= TABLE_STRAIGHT and signf(_peak_yaw) == signf(_roll_peak):
		tiers = TURNDOWN_TIERS
		style_xp = TURNDOWN_XP
	var wt := -1
	for i in tiers.size():
		if deg >= tiers[i][0]:
			wt = i
	var whip := wt >= 0 and _air_t >= 0.3
	# the trick buttons (Tricks)
	var btn := Tricks.score(bt.tricks_done(not landed)) if bt else {"words": [], "xp": 0.0, "n": 0}
	var scrub := _lip_at >= SCRUB_LIP and (_launch <= _lip_at * SCRUB_LOW or _absorbed) and _early_roll >= SCRUB_LEAN and _air_t >= 0.3
	var halves := floori((absf(_spin) + deg_to_rad(50.0)) / PI)
	var backwards := landed and bt != null and bt.fwd_speed < -1.5
	var flips := floori((absf(_flip) + deg_to_rad(90.0 if landed else 60.0)) / TAU)
	if bt and flips == 0 and bt.flip_count > 0 and absf(_flip) > PI:
		flips = 1              # went right round: the take-off and landing slopes took some of the turn
	if landed and flips == 0 and (halves % 2 == 1) != (backwards != _from_fakie) \
			and absf(_spin) - halves * PI > deg_to_rad(45.0):
		halves += 1            # a little short, but pulled round straight on the ground: it's ridden away as one
	if flips > 0 and halves % 2 == 1 and backwards == _from_fakie:
		halves -= 1            # (a flip's own twist, not a 180)
	if whip:
		words.append("RIGHT" if _roll_peak > 0.0 else "LEFT")
	elif halves > 0:
		words.append("LEFT" if _spin > 0.0 else "RIGHT")
	if scrub:
		words.append("SCRUB")
		gain += SCRUB_XP
		tricks += 1
		tier = maxi(tier, 2)
	if flips > 0:
		words.append(["", "", "DOUBLE ", "TRIPLE "][mini(flips, 3)] + ("BACKFLIP" if _flip > 0.0 else "FRONTFLIP"))
		gain += FLIP_XP * flips * flips
		tricks += 1
		tier = 4
	if halves > 0:
		if _from_fakie:
			words.append("HALF CAB" if halves == 1 else ("FULL CAB" if halves == 2 else "FAKIE %d" % (halves * 180)))
			gain += CAB_XP
		else:
			words.append(str(halves * 180))
		gain += SPIN_XP * halves * halves / 4.0
		tricks += 1
		tier = maxi(tier, mini(2 + halves / 2, 4))
	for w: String in btn.words:
		words.append(w)
	if int(btn.n) > 0:
		gain += float(btn.xp)
		tricks += int(btn.n)
		tier = maxi(tier, 2 if float(btn.xp) < 100.0 else 3)
	if whip:
		words.append(tiers[wt][1])
		gain += WHIP_XP * pow(minf(deg, WHIP_XP_MOST), 2.0) * style_xp
		tricks += 1
		tier = maxi(tier, wt + 1 + (1 if tiers == TABLE_TIERS else 0))
	if _from_fakie and halves == 0 and tricks > 0:
		words.push_front("FAKIE")
		gain += FAKIE_TRICK_XP
	var to_fakie := backwards and not _from_fakie and _air_t >= 0.3
	if to_fakie:
		if tricks == 0:
			words.append("AIR")              # up a wall and back down it
			tricks += 1
		gain += FAKIE_LAND_XP
	if landed and _air_t >= MIN_AIR:
		gain += _air_t * AIR_XP
	if tricks > 0:
		if _air_t >= 1.6:
			words.append("SKY HIGH" if _air_t >= 2.6 else "HIGH")
	elif landed and _air_t >= 1.2:
		words.append("HUGE AIR" if _air_t >= 2.2 else "BIG AIR")
	if to_fakie:
		words.append("TO FAKIE")
	return {"name": " ".join(words), "xp": roundi(gain), "tier": tier, "tricks": tricks}


func _on_land(at: Vector3) -> void:
	var sc := _air_score(true)
	sc["dist"] = Vector2(at.x - _takeoff_pos.x, at.z - _takeoff_pos.z).length()
	sc["air"] = _air_t
	if sc.xp <= 0:
		if _land_t <= 0.0:
			_card_out()
		return
	# a bounce while the last landing is still being checked adds to it rather than replacing it
	if _land_t > 0.0 and not _landed.is_empty():
		var was: Dictionary = _landed
		if sc.name != "" and was.name != "":
			sc.name = was.name + " TO " + sc.name
		elif sc.name == "":
			sc.name = was.name
		sc.xp += was.xp
		sc.tricks += was.tricks
		sc.tier = maxi(sc.tier, was.tier)
		sc.dist += was.dist
		sc.air = maxf(float(sc.air), float(was.get("air", 0.0)))
	_landed = sc
	_land_t = LAND_CHECK
	if sc.name != "" and _popups_on():
		_card_live(sc)


func _pay_landing() -> void:
	_land_t = 0.0
	if _landed.is_empty():
		return
	var sc: Dictionary = _landed
	_landed = {}
	var mult := 1.0 + COMBO_STEP * maxi(int(sc.tricks) - 1, 0)
	var gain := roundi(sc.xp * mult)
	if sc.name != "":                          # a small hop just fills the bar
		var status := "CLEAN" if mult <= 1.0 else "CLEAN ×%s" % str(snappedf(mult, 0.5)).trim_suffix(".0")
		_card_land(sc.name, status, GREEN, "%d M" % roundi(sc.dist), gain, int(sc.tier))
	add_xp(gain, "tricks")
	trick_landed.emit({"name": sc.name, "tricks": int(sc.tricks), "air": float(sc.get("air", 0.0)), "xp": gain})


func _bail() -> void:
	if not _popups_on() or _landed.get("name", "") == "":
		_card_out()
		return
	_card_land(_landed.name, "BAILED", Color("#ff6b5a"), "", 0, -1)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if _dirty:
			_write()


# ---------------------------------------------------------------- sound

## A bell-ish note (sine with a little 2nd and 3rd harmonic, quick attack, ringing decay).
func _note(freq: float, dur: float, gain := 0.6) -> void:
	if not _popups_on():
		return
	var key := "%d:%d" % [roundi(freq), roundi(dur * 100)]
	if not _notes.has(key):
		var rate := 44100
		var n := int(rate * dur)
		var data := PackedByteArray()
		data.resize(n * 2)
		for k in n:
			var t := float(k) / rate
			var env := minf(1.0, t / 0.004) * exp(-t * 7.0 / dur) * minf(1.0, (n - k) / 300.0)
			var s := sin(TAU * freq * t) + 0.35 * sin(TAU * freq * 2.0 * t) * exp(-t * 18.0) + 0.12 * sin(TAU * freq * 3.0 * t)
			data.encode_s16(k * 2, int(clampf(9000.0 * env * s, -32000.0, 32000.0)))
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.mix_rate = rate
		w.data = data
		_notes[key] = w
	var p := _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.stream = _notes[key]
	var hud = main.get("hud") if main else null
	var vol := float(hud.settings.get("ride_volume", 0.8)) if hud else 0.8
	p.volume_db = linear_to_db(maxf(gain * vol, 0.001))
	p.play()


## Notes one after another (step s apart), the last one ringing.
func _chord(freqs: Array, step: float, gain: float) -> void:
	for i in freqs.size():
		var last := i == freqs.size() - 1
		if i == 0:
			_note(freqs[i], 0.5 if last else 0.22, gain)
		else:
			get_tree().create_timer(step * i, true).timeout.connect(_note.bind(freqs[i], 0.7 if last else 0.22, gain))


# ---------------------------------------------------------------- on screen

func _build_ui() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_flash = ColorRect.new()
	_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.color = Color(1.0, 0.85, 0.55, 0.0)
	_root.add_child(_flash)

	_build_card()

	# LEVEL UP: a dark sticker left of the rider (the trick card is on the right), tag underneath
	_banner = Control.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.anchor_left = 0.975
	_banner.anchor_right = 0.975
	_banner.anchor_top = 0.24
	_banner.anchor_bottom = 0.24
	_banner.rotation = deg_to_rad(UiStyle.TILT)
	_banner.modulate.a = 0.0
	HudLayout.make("level", _root, func() -> Rect2:
		return Rect2(_banner.position + _banner_card.position, _banner_card.size).merge(Rect2(_banner.position + _banner_tag.position, _banner_tag.size))
		).add_child(_banner)
	_banner_card = PanelContainer.new()
	var bs := UiStyle.sticker(UiStyle.STICKER_INK, 14.0, 1.0)
	bs.shadow_color = CARD
	_banner_card.add_theme_stylebox_override("panel", bs)
	_banner_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(_banner_card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	_banner_card.add_child(row)
	var words := Label.new()
	words.text = "LEVEL\nUP"
	words.add_theme_font_override("font", UiStyle.slant_font())
	words.add_theme_font_size_override("font_size", 18)
	words.add_theme_constant_override("line_spacing", -8)
	words.add_theme_color_override("font_color", Color("#f3ead8"))
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(words)
	_banner_num = Label.new()
	_banner_num.add_theme_font_override("font", UiStyle.slant_font())
	_banner_num.add_theme_font_size_override("font_size", 46)
	_banner_num.add_theme_color_override("font_color", UiStyle.ACCENT_TEXT)
	row.add_child(_banner_num)
	_banner_tag = PanelContainer.new()
	var bt := UiStyle.sticker(CARD, 9.0, 0.0, 3.0)
	_banner_tag.add_theme_stylebox_override("panel", bt)
	_banner_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.add_child(_banner_tag)
	_banner_sub = Label.new()
	_banner_sub.add_theme_font_override("font", UiStyle.slant_font())
	_banner_sub.add_theme_font_size_override("font_size", 14)
	_banner_sub.add_theme_color_override("font_color", UiStyle.STICKER_TEXT)
	_banner_tag.add_child(_banner_sub)


func _label(text: String, size: int, colour: Color, bold: bool) -> Label:
	var l := UiStyle.shadow(UiStyle.label(text, size, colour))
	if bold:
		l.add_theme_font_override("font", UiStyle.bold_font())
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_constant_override("outline_size", 8 if size > 20 else 5)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	return l


## Centred across the screen at `y` (0 top, 1 bottom), scaling about its own middle.
func _centre(c: Control, y: float) -> void:
	c.anchor_left = 0.5
	c.anchor_right = 0.5
	c.anchor_top = y
	c.anchor_bottom = y
	c.grow_horizontal = Control.GROW_DIRECTION_BOTH
	c.grow_vertical = Control.GROW_DIRECTION_BOTH
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.resized.connect(func() -> void: c.pivot_offset = c.size / 2.0)
	_root.add_child(c)


func _build_card() -> void:
	var font := UiStyle.slant_font()
	_card_box = Control.new()
	_card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_box.anchor_left = 0.975
	_card_box.anchor_right = 0.975
	_card_box.anchor_top = 0.4
	_card_box.anchor_bottom = 0.4
	_card_box.rotation = deg_to_rad(UiStyle.TILT)
	_card_box.modulate.a = 0.0
	HudLayout.make("tricks", _root, func() -> Rect2:      # (with room for the tag, there or not)
		return Rect2(_card_box.position + _card.position, _card.size + Vector2(0.0, 20.0))).add_child(_card_box)
	_card_move = Control.new()             # slides the card off (the box keeps its anchors)
	_card_move.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_box.add_child(_card_move)

	_card = PanelContainer.new()
	_card_style = UiStyle.sticker(CARD, 18.0, 5.0, 5.0)
	_card_style.content_margin_bottom = 9.0          # (the tag hangs over the bottom edge)
	_card.add_theme_stylebox_override("panel", _card_style)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_move.add_child(_card)
	_card_text = Label.new()
	_card_text.add_theme_font_override("font", font)
	_card_text.add_theme_font_size_override("font_size", 24)
	_card_text.add_theme_color_override("font_color", CARD_INK)
	_card_text.add_theme_constant_override("line_spacing", -7)
	_card_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card.add_child(_card_text)

	_tag = PanelContainer.new()
	var ts := UiStyle.sticker(TAG_BG, 10.0, 0.0)
	ts.shadow_size = 0
	_tag.add_theme_stylebox_override("panel", ts)
	_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_move.add_child(_tag)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 9)
	_tag.add_child(h)
	_tag_status = Label.new()
	_tag_dist = Label.new()
	_tag_xp = Label.new()
	for l: Label in [_tag_status, _tag_dist, _tag_xp]:
		l.add_theme_font_override("font", font)
		l.add_theme_font_size_override("font_size", 17)
		h.add_child(l)
	_tag_dist.add_theme_color_override("font_color", CARD_PAPER)
	_tag_xp.add_theme_color_override("font_color", CARD_GOLD)
	_tag.hide()


## The name in one or two lines (split near the middle once it gets long).
static func _card_lines(name: String) -> String:
	if name.length() <= 20:
		return name
	var words := name.split(" ")
	var best := ""
	var best_d := 999
	for i in range(1, words.size()):
		var a := " ".join(words.slice(0, i))
		var d := absi(a.length() - (name.length() - a.length() - 1))
		if d < best_d:
			best_d = d
			best = a + "\n" + " ".join(words.slice(i))
	return best


## Lay the card out round its anchor, and hang the tag off its bottom left corner.
func _card_layout() -> void:
	_card.reset_size()
	_card.position = Vector2(-_card.size.x, -_card.size.y / 2.0)
	_tag.reset_size()
	_tag.position = Vector2(_card.position.x + 10.0, _card.position.y + _card.size.y - 6.0)
	_tag.pivot_offset = _tag.size / 2.0


func _set_card(name: String, colour: Color) -> bool:
	var lines := _card_lines(name)
	var changed := lines != _card_text.text
	_card_text.text = lines
	_card_name = name
	var dark := colour != CARD and colour != CARD_BAIL      # gold tricks, medals: a black sticker lettered in it
	_card_style.bg_color = CARD_INK if dark else colour
	_card_style.shadow_color = colour if dark else CARD_INK
	_card_text.add_theme_color_override("font_color", colour if dark else (UiStyle.STICKER_TEXT if colour == CARD else CARD_INK))
	_card_layout()
	return changed


## In the air: the card builds up as the trick does (no tag until it lands).
func _card_live(sc: Dictionary) -> void:
	var colour := CARD_GOLD if int(sc.tier) >= 4 else CARD
	var showing := _card_box.modulate.a > 0.5 and not _tag.visible
	if not showing:
		if _card_tween:
			_card_tween.kill()
		_tag.hide()
		_set_card(sc.name, colour)
		_card_box.modulate.a = 1.0
		_card_move.position = Vector2.ZERO
		_card_box.scale = Vector2.ONE * 0.7
		_card_box.rotation = deg_to_rad(UiStyle.TILT - 4.0)
		_card_tween = create_tween().set_parallel()
		_card_tween.tween_property(_card_box, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_card_tween.tween_property(_card_box, "rotation", deg_to_rad(UiStyle.TILT), 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif sc.name != _card_name:
		# a new word: a little punch and a tick
		_set_card(sc.name, colour)
		if _card_tween:
			_card_tween.kill()
		_card_box.scale = Vector2.ONE * 1.04
		_card_tween = create_tween()
		_card_tween.tween_property(_card_box, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Landed (or bailed / a race result): the tag drops in with the status, distance and XP counting
## up, the card holds a moment and slides off. tier -1 greys the card out (bailed).
func _card_land(name: String, status: String, status_colour: Color, dist: String, gain: int, tier: int,
		colour: Color = Color(0, 0, 0, 0)) -> void:
	if not _popups_on():
		return
	if _card_tween:
		_card_tween.kill()
	if colour.a == 0.0:
		colour = CARD_BAIL if tier < 0 else (CARD_GOLD if tier >= 4 else CARD)
	_tag_status.text = status
	_tag_status.add_theme_color_override("font_color", status_colour)
	_tag_dist.text = dist
	_tag_dist.visible = dist != ""
	_tag_xp.text = "+0 XP"
	_tag_xp.visible = gain > 0
	_tag.show()
	_set_card(name, colour)
	_card_box.modulate.a = 1.0
	_card_move.position = Vector2.ZERO
	_card_box.rotation = deg_to_rad(UiStyle.TILT)
	var tw := create_tween()
	_card_tween = tw
	if tier < 0:
		tw.tween_property(_card_box, "rotation", deg_to_rad(3.0), 0.18).set_trans(Tween.TRANS_QUAD)
	else:
		_card_box.scale = Vector2.ONE * (1.06 + 0.02 * tier)
		tw.tween_property(_card_box, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_tag.scale = Vector2(1.3, 1.3)
	tw.parallel().tween_property(_tag, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).set_delay(0.06)
	if gain > 0:
		tw.parallel().tween_method(func(v: float) -> void:
			_tag_xp.text = "+%d XP" % roundi(v)
			_card_layout(), 0.0, float(gain), 0.45 + 0.08 * maxi(tier, 0)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.3 + 0.15 * maxi(tier, 0))
	tw.tween_property(_card_move, "position:x", -70.0 if HudLayout.side("tricks") == HORIZONTAL_ALIGNMENT_LEFT else 70.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(_card_box, "modulate:a", 0.0, 0.35)


## Nothing landed worth showing (or riding stopped): the card just fades.
func _card_out() -> void:
	if _card_box.modulate.a <= 0.0 or _tag.visible:
		return
	if _card_tween:
		_card_tween.kill()
	_card_tween = create_tween()
	_card_tween.tween_property(_card_box, "modulate:a", 0.0, 0.2)


func _banner_layout() -> void:
	_banner_card.reset_size()
	_banner_card.position = Vector2(-_banner_card.size.x, -_banner_card.size.y / 2.0)
	_banner_tag.reset_size()
	_banner_tag.position = Vector2(_banner_card.position.x + _banner_card.size.x - _banner_tag.size.x, _banner_card.position.y + _banner_card.size.y - 4.0)


## The HUD editor opened (closed): a trick and a level-up to place.
func layout_preview(on: bool) -> void:
	if _card_tween:
		_card_tween.kill()
	_tag.visible = on
	_banner_t = 0.0
	_card_box.modulate.a = 1.0 if on else 0.0
	_banner.modulate.a = _card_box.modulate.a
	if not on:
		return
	_tag_status.text = "CLEAN"
	_tag_status.add_theme_color_override("font_color", GREEN)
	_tag_dist.text = "12 M"
	_tag_dist.show()
	_tag_xp.text = "+240 XP"
	_tag_xp.show()
	_tag.scale = Vector2.ONE
	_card_box.scale = Vector2.ONE
	_card_box.rotation = deg_to_rad(UiStyle.TILT)
	_card_move.position = Vector2.ZERO
	_set_card("BACKFLIP TABLETOP", CARD)
	_banner_num.text = "12"
	_banner_sub.text = "UNLOCKED  MOTO KIT"
	_banner.scale = Vector2.ONE
	_banner_layout()


func _flash_screen(a: float) -> void:
	var tw := create_tween()
	_flash.color.a = a
	tw.tween_property(_flash, "color:a", 0.0, 0.35)


func _animate(delta: float) -> void:
	# LEVEL UP banners, one at a time
	if _banner_t > 0.0:
		_banner_t -= delta
		if _banner_t <= 0.4:
			_banner.modulate.a = maxf(0.0, _banner_t / 0.4)
		return
	if _queue.is_empty():
		return
	# several levels at once: one banner for the highest, with everything they unlocked
	var top_level := 0
	var unlocked := []
	for q: Array in _queue:
		top_level = maxi(top_level, int(q[0]))
		if str(q[1]).begins_with("Unlocked: "):
			unlocked.append(str(q[1]).trim_prefix("Unlocked: ").trim_suffix(" in the Garage"))
	_queue.clear()
	_banner_num.text = str(top_level)
	_banner_sub.text = ("UNLOCKED  " + ", ".join(unlocked)).to_upper() if not unlocked.is_empty() else "LEVEL UP"
	_banner_layout()
	_banner.modulate.a = 1.0
	_banner.scale = Vector2.ONE * 0.4
	var tw := create_tween()
	tw.tween_property(_banner, "scale", Vector2.ONE, 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	_banner_t = 3.2
	# fanfare: a run up the major chord, then the chord rings
	_chord([392.0, 523.25, 659.25, 783.99, 1046.5], 0.075, 0.7)
	for f: float in [1046.5, 1318.5, 1567.98]:
		get_tree().create_timer(0.42, true).timeout.connect(_note.bind(f, 1.3, 0.35))
