class_name AccountSync
extends Node
## Keeps the player's Garage look, rider level / XP, medals and Trick school progress on their
## account (POST /api/me/sync, server/share_server.py), so they follow them to any device.
##
## XP adds up across devices: each device reports what was earned on it, the account's total is the
## sum (Progress.earned_here / merge), so a repeated or late request can't count twice. Medals keep
## the best, lessons stay done. The look is one document with a revision: the latest change wins;
## the first time a device signs in, the account's look wins and the one it had is kept aside
## (Garage > Outfits offers it back). Signed out, everything stays on this device as before.
##
## Syncs at start, after signing in, before signing out, when the Garage or the tweak menu closes, and while riding
## when there's new XP. A look from the account is only put on at the main menu, never mid-ride.

signal status_changed

const META := "user://account_sync.cfg"
const KEPT := "user://outfit_before_sync.json"
const CHECK := 30.0          # s between looks for something new to send
const REFRESH := 600.0       # s: ask the account anyway (another device may have changed it)
const RETRY := 60.0          # s after a failed try

static var instance: AccountSync

var main: Node               # main.gd (null in tests)
var status := ""
var _busy := false
var _next := 1.0
var _idle := 0.0
var _sent_progress := ""     # what the account has, as far as we know
var _pending := {}           # a look from the account waiting for the main menu: {pack, rev, key, hash}
var _hash := ""
var _hash_at := -1


func _enter_tree() -> void:
	instance = self
	process_mode = Node.PROCESS_MODE_ALWAYS


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _process(delta: float) -> void:
	if not _pending.is_empty() and _can_dress():
		_put_on()
	_next -= delta
	_idle += delta
	if _next > 0.0 or _busy:
		return
	_next = CHECK
	if Account.signed_in() and (_idle >= REFRESH or _sent_progress == "" or _progress_state() != _sent_progress or _look_changed()):
		sync()


## Sync soon (the Garage closed, an outfit was put on).
static func poke() -> void:
	if instance:
		instance._next = minf(instance._next, 0.2)


## The account this is about: ids are only unique per server.
static func account_key() -> String:
	return "%s#%d" % [Account.server.trim_suffix("/"), Account.user_id] if Account.signed_in() else ""


## Send what's new and take what the account has. Returns false if it couldn't.
func sync() -> bool:
	while _busy:
		await get_tree().process_frame
	if not Account.signed_in():
		return false
	_busy = true
	var ok := await _sync()
	_busy = false
	_idle = 0.0
	_next = CHECK if ok else RETRY
	return ok


func _sync() -> bool:
	var key := account_key()
	Progress.bind_account(key)
	var body := {"device": Progress.device, "xp": Progress.earned_here(), "medals": Progress.medals.duplicate(),
		"school": Progress.school_done.keys()}
	var state := _progress_state()
	var meta := _meta(key)
	var rev := int(meta.rev)
	var here := ""
	var look_too := not _garage_open()
	if look_too:
		here = _look_hash()
		body["look_rev"] = rev
		# (a look never touched on a new device isn't worth saving: it would only be in the way)
		if here != str(meta.hash) and (rev > 0 or here != ""):
			body["look"] = GarageLook.pack()
			body["force"] = rev > 0
	_say("Saving…")
	var r := await Account.request(self, HTTPClient.METHOD_POST, "/api/me/sync", body)
	if account_key() != key:
		return false             # signed out or switched while it was on its way
	if not r[0]:
		_say("Not saved to your account yet (%s). It will try again." % str(r[2].get("error", "error")))
		return false
	var d: Dictionary = r[2]
	var level_was := Progress.level()
	Progress.merge_account(int(d.get("xp", 0)), int(d.get("xp_here", 0)), d.get("medals", {}), d.get("school", []))
	if d.has("map_xp") and main and main.get("progress"):
		main.progress.maps_paid(key, int(d.map_xp))
	_sent_progress = state if _same_progress(body, d) else ""
	if Progress.level() != level_was and main and main.get("net"):
		main.net.look_changed()
	if look_too:
		var now_rev := int(d.get("look_rev", 0))
		if d.get("look") is Dictionary:
			_pending = {"pack": d.look, "rev": now_rev, "key": key, "hash": here, "first": rev == 0}
		elif now_rev < rev:
			_set_meta(key, rev, "-")       # the server lost it (a restored backup): send ours again
		elif now_rev > 0:
			_set_meta(key, now_rev, here)
	_say("Your outfit, level and XP are saved to this account.")
	return true


## Nothing newer came back than what went out: no need to send again until something changes.
static func _same_progress(sent: Dictionary, got: Dictionary) -> bool:
	return int(got.get("xp_here", -1)) >= int(sent.xp)


func _progress_state() -> String:
	return "%s %d %d %d" % [account_key(), Progress.earned_here(), hash(Progress.medals), Progress.school_done.size()]


# ------------------------------------------------------------------ the look

func _hud_prop(n: String) -> Variant:
	var hud: Variant = main.get("hud") if main else null
	return hud.get(n) if hud else null


func _garage_open() -> bool:
	return _hud_prop("_garage") != null or _hud_prop("tweaks") != null


func _can_dress() -> bool:
	if main == null:
		return true
	var hud: Variant = main.get("hud")
	return hud != null and hud.is_main_menu_open() and not _garage_open()


## What's being worn, as a short text ("" = all stock). Only worked out again after a save.
func _look_hash() -> String:
	if _hash_at != GarageLook.saves:
		_hash = GarageLook.fingerprint()
		_hash_at = GarageLook.saves
	return _hash


func _look_changed() -> bool:
	if _garage_open() or not _pending.is_empty():
		return false
	var meta := _meta(account_key())
	return _look_hash() != str(meta.hash) and (int(meta.rev) > 0 or _look_hash() != "")


func _put_on() -> void:
	var p := _pending
	_pending = {}
	if p.key != account_key():
		return
	var here := _look_hash()
	if here != str(p.hash) and not bool(p.first):
		poke()                   # changed here meanwhile: that's the latest, it goes out next
		return
	var unsaved := here != "" and here != str(_any_meta_hash())
	var old := GarageLook.pack()
	GarageLook.unpack(p.pack)
	GarageLook.apply_all(main.get("bike") if main else null)
	GarageLook.save()
	if unsaved and here != _look_hash():
		_keep(old)
	_set_meta(str(p.key), int(p.rev), _look_hash())
	if main:
		if main.get("net"):
			main.net.look_changed()
		main.hud._build_hints()


static func _meta(key: String) -> Dictionary:
	var cf := ConfigFile.new()
	if cf.load(META) == OK and str(cf.get_value("look", "account", "")) == key:
		return {"rev": int(cf.get_value("look", "rev", 0)), "hash": str(cf.get_value("look", "hash", ""))}
	return {"rev": 0, "hash": ""}


## The look last known to be on some account, whoever's.
static func _any_meta_hash() -> String:
	var cf := ConfigFile.new()
	cf.load(META)
	return str(cf.get_value("look", "hash", ""))


static func _set_meta(key: String, rev: int, look_hash: String) -> void:
	var cf := ConfigFile.new()
	cf.set_value("look", "account", key)
	cf.set_value("look", "rev", rev)
	cf.set_value("look", "hash", look_hash)
	cf.save(META)


# ------------------------------------------------------------------ the outfit this device had

static func _keep(pack: Dictionary) -> void:
	var f := FileAccess.open(KEPT, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(pack))


static func has_kept() -> bool:
	return FileAccess.file_exists(KEPT)


## Wear it again; what you had on is kept in its place.
static func wear_kept() -> bool:
	var d: Variant = JSON.parse_string(FileAccess.get_file_as_string(KEPT))
	if d is not Dictionary:
		return false
	var now := GarageLook.pack()
	GarageLook.unpack(d)
	GarageLook.save()
	_keep(now)
	return true


func _say(t: String) -> void:
	if t != status:
		status = t
		status_changed.emit()
