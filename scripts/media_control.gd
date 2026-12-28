class_name MediaControl
extends Node
## Settings > Sound > Use my music app: the game works the music app already playing on this
## computer (Spotify, a browser tab, any player) like a keyboard's media keys, and reads what's
## playing for the pause menu's Now playing. No accounts or API keys: it goes through the
## system's own media controls.
##  - Linux: MPRIS over the session D-Bus (gdbus, part of GLib).
##  - macOS: Spotify and Apple Music through AppleScript (osascript). macOS asks once whether
##    Loam may control them (the export's privacy/apple_events_usage_description).
##  - Windows: the system media transport controls (Windows 10+), through a small PowerShell
##    helper kept running with a pipe (Windows PowerShell 5.1 can reach WinRT; pwsh 7 can't).
## All the talking happens on a worker thread (a call can take tens of ms, or hang if a player
## is stuck), so the game never waits on it. info() is a copy of the latest state.
##
## Hook-up (main.gd): one node; set_enabled() from the settings; play_pause / next / previous
## from the keys, the controller and the pocket player's wheel.

signal changed                    # info() has something new (title, playing, app)

const POLL := 1.5                 # seconds between reads of what's playing
const MPRIS := "org.mpris.MediaPlayer2."
const HELPER := "user://media_helper.ps1"

var enabled := false
## Settings > Sound > Spotify, once connected: takes over from the computer's media controls
## (what's playing, the keys, the pause menu's player, the HUD card). Works in the web build too.
var spotify: SpotifyLink

var _thread: Thread
var _mutex := Mutex.new()
var _run := false
var _queue: Array[String] = []    # commands for the worker: playpause, next, prev
var _info := {}                   # app, title, artist, playing, position, length (s), at (ms)
var _dest := ""                   # Linux: the MPRIS bus name being followed
var _pipe := {}                   # Windows: the helper's stdio / pid
var _toast: Label
var _toast_tween: Tween


## Whether this build can reach the system's media controls at all.
static func supported() -> bool:
	return OS.get_name() in ["Linux", "FreeBSD", "Windows", "macOS"] and not OS.has_feature("web") and not StoreBuild.steam()


func _exit_tree() -> void:
	set_enabled(false)


func set_enabled(on: bool) -> void:
	on = on and supported()
	if on == enabled:
		return
	enabled = on
	if on:
		_run = true
		_thread = Thread.new()
		_thread.start(_work)
	else:
		_mutex.lock()
		_run = false
		_mutex.unlock()
		# a hung helper would keep the worker waiting on its reply: end it so the read returns
		var pid := int(_pipe.get("pid", -1))
		if pid > 0 and OS.is_process_running(pid):
			OS.kill(pid)
		if _thread != null:
			_thread.wait_to_finish()
			_thread = null
		_mutex.lock()
		_info = {}
		_mutex.unlock()
		changed.emit()


func _ready() -> void:
	spotify = SpotifyLink.new()
	spotify.name = "Spotify"
	add_child(spotify)
	spotify.changed.connect(func() -> void:
		changed.emit()
		_refresh_toast())


## Something is answering: the connected Spotify account, or the computer's music app.
func live() -> bool:
	return enabled or (spotify != null and spotify.active())


func _use_spotify() -> bool:
	return spotify != null and spotify.active() and not (enabled and spotify.playback_denied)


func play_pause() -> void:
	_send("playpause")


func next() -> void:
	_send("next")


func previous() -> void:
	_send("prev")


## The latest state: {} when nothing is known yet, else app, title, artist, playing (bool),
## position and length in seconds (0 when the player doesn't say), at (msec it was read).
func info() -> Dictionary:
	if _use_spotify():
		return spotify.info()
	_mutex.lock()
	var d := _info.duplicate()
	_mutex.unlock()
	return d


## Where the song is now (seconds), counting on from the last read while it plays.
func position() -> float:
	if _use_spotify():
		return spotify.position_now()
	var d := info()
	if d.is_empty():
		return 0.0
	var p: float = d.get("position", 0.0)
	if d.get("playing", false):
		p += (Time.get_ticks_msec() - int(d.get("at", 0))) / 1000.0
	var length: float = d.get("length", 0.0)
	return minf(p, length) if length > 0.0 else p


## "Song — Artist", or what to say when nothing is playing.
func describe() -> String:
	var d := info()
	if str(d.get("title", "")) == "":
		return str(d["error"]) if str(d.get("error", "")) != "" else ("Nothing playing on Spotify" if _use_spotify() else "No music app playing")
	var a := str(d.get("artist", ""))
	return str(d["title"]) + (" — " + a if a != "" else "")


func _send(cmd: String) -> void:
	if _use_spotify():
		spotify.command(cmd)
		_show_toast(cmd)
		return
	if not enabled:
		return
	_mutex.lock()
	_queue.append(cmd)
	_mutex.unlock()
	_show_toast(cmd)


# ---------------------------------------------------------------- toast

## A line at the top of the screen for a moment after a press while riding: what's playing now
## (the song changes a moment later; the next read updates it).
func _show_toast(cmd: String) -> void:
	if _toast == null:
		var layer := CanvasLayer.new()
		layer.layer = 5
		add_child(layer)
		_toast = Label.new()
		_toast.add_theme_font_size_override("font_size", 20)
		_toast.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
		_toast.add_theme_constant_override("shadow_offset_x", 1)
		_toast.add_theme_constant_override("shadow_offset_y", 1)
		_toast.anchor_left = 0.5
		_toast.anchor_right = 0.5
		_toast.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast.offset_top = 78
		layer.add_child(_toast)
		changed.connect(_refresh_toast)
	var verb: String = {"playpause": "PLAY / PAUSE", "next": "NEXT", "prev": "PREVIOUS"}.get(cmd, "")
	_toast.set_meta("verb", verb)
	_refresh_toast()
	_toast.modulate.a = 1.0
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.2)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.5)


func _refresh_toast() -> void:
	if _toast == null or _toast.modulate.a <= 0.0:
		return
	_toast.text = "MUSIC · %s   %s" % [_toast.get_meta("verb", ""), describe()]


# ---------------------------------------------------------------- worker

func _work() -> void:
	var windows := OS.get_name() == "Windows"
	var mac := OS.get_name() == "macOS"
	if windows and not _start_helper():
		_publish({"title": "", "error": "Couldn't start the media helper"})
		return
	var next_poll := 0
	while true:
		_mutex.lock()
		var go := _run
		var cmds := _queue.duplicate()
		_queue.clear()
		_mutex.unlock()
		if not go:
			break
		var acted := false
		for c: String in cmds:
			if windows:
				_publish(_helper_call(c))
			elif mac:
				_publish(_mac_call(c))
			else:
				_mpris_command(c)
			acted = true
		if acted:
			next_poll = Time.get_ticks_msec() + 250        # read the new song soon after
		if Time.get_ticks_msec() >= next_poll:
			_publish(_helper_call("info") if windows else (_mac_call("info") if mac else _mpris_info()))
			next_poll = Time.get_ticks_msec() + int(POLL * 1000.0)
		OS.delay_msec(50)
	if windows:
		_stop_helper()


func _publish(d: Dictionary) -> void:
	d["at"] = Time.get_ticks_msec()
	_mutex.lock()
	var old := _info
	# Windows delivers Spotify timeline updates less often than we poll.
	# Keep the original clock anchor for duplicate samples, reset on seek or pause.
	if OS.get_name() == "Windows" and d.get("app") == "Spotify" and d.get("playing", false) and old.get("playing", false) \
			and old.get("title") == d.get("title") and old.get("artist") == d.get("artist") \
			and old.get("position") == d.get("position") and old.get("app") == d.get("app"):
		d["at"] = old["at"]
	_info = d
	_mutex.unlock()
	for k in ["app", "title", "artist", "playing"]:
		if old.get(k) != d.get(k):
			call_deferred("emit_signal", "changed")
			return


# ---------------------------------------------------------------- macOS: AppleScript

const MAC_APPS := ["Spotify", "Music"]
var _mac_app := ""                # the app being followed


func _osascript(script: String) -> String:
	var out := []
	var code := OS.execute("osascript", ["-e", script], out, true)
	return str(out[0]).strip_edges() if code == 0 and not out.is_empty() else ""


## One call: optionally a command, then the state of the app to follow. Only apps that are
## already running are named in a script (naming one that isn't installed makes macOS ask
## "Where is Spotify?"), and asking whether an app is running never starts it.
func _mac_call(cmd: String) -> Dictionary:
	var running := _osascript('set r to ""\n' +
		'if application "Spotify" is running then set r to r & "Spotify,"\n' +
		'if application "Music" is running then set r to r & "Music,"\n' +
		'return r').split(",", false)
	if running.is_empty():
		_mac_app = ""
		return {"title": ""}
	# follow one that's playing (Spotify first), else the one followed before, else the first
	var states := {}
	for a in running:
		states[a] = _osascript('tell application "%s" to return (player state as text)' % a)
	var pick := ""
	for a in MAC_APPS:
		if running.has(a) and states.get(a) == "playing":
			pick = a
			break
	if pick == "":
		pick = _mac_app if running.has(_mac_app) else running[0]
	_mac_app = pick
	var verb: String = {"playpause": "playpause", "next": "next track", "prev": "previous track"}.get(cmd, "")
	var raw := _osascript('tell application "%s"\n' % pick +
		(verb + "\n" if verb != "" else "") +
		'set s to (player state as text)\n' +
		'try\n' +
		'return s & tab & (name of current track) & tab & (artist of current track) & tab & ' +
		'(player position as text) & tab & (duration of current track as text)\n' +
		'on error\n' +
		'return s\n' +
		'end try\n' +
		'end tell')
	var f := raw.split("\t")
	if f.size() < 5:
		return {"app": pick, "title": "", "playing": f[0] == "playing" if f.size() > 0 else false}
	var length := float(f[4].replace(",", "."))
	if pick == "Spotify":
		length /= 1000.0              # Spotify gives the duration in ms, Music in seconds
	return {
		"app": pick,
		"title": f[1],
		"artist": f[2],
		"playing": f[0] == "playing",
		"position": float(f[3].replace(",", ".")),
		"length": length,
	}


# ---------------------------------------------------------------- Linux: MPRIS

func _gdbus(args: PackedStringArray) -> String:
	var out := []
	args.append_array(["--timeout", "2"])         # a stuck player can't hold the worker up
	var code := OS.execute("gdbus", args, out, true)
	return str(out[0]) if code == 0 and not out.is_empty() else ""


func _players() -> PackedStringArray:
	var names := PackedStringArray()
	var raw := _gdbus(["call", "--session", "--dest", "org.freedesktop.DBus", "--object-path",
			"/org/freedesktop/DBus", "--method", "org.freedesktop.DBus.ListNames"])
	var re := RegEx.create_from_string("'(org\\.mpris\\.MediaPlayer2\\.[^']+)'")
	for m in re.search_all(raw):
		names.append(m.get_string(1))
	return names


func _player_props(dest: String) -> String:
	return _gdbus(["call", "--session", "--dest", dest, "--object-path", "/org/mpris/MediaPlayer2",
			"--method", "org.freedesktop.DBus.Properties.GetAll", "org.mpris.MediaPlayer2.Player"])


## The player to follow: one that's playing (Spotify first), else the one followed before,
## else Spotify, else any.
func _pick_player() -> Dictionary:
	var best := {}
	var best_score := -1
	for n in _players():
		var raw := _player_props(n)
		if raw == "":
			continue
		var playing := _gv_string(raw, "PlaybackStatus") == "Playing"
		var score := (4 if playing else 0) + (2 if n == _dest else 0) + (1 if n.contains("spotify") else 0)
		if score > best_score:
			best_score = score
			best = {"dest": n, "raw": raw}
	return best


func _mpris_info() -> Dictionary:
	var p := _pick_player()
	if p.is_empty():
		_dest = ""
		return {"title": ""}
	_dest = p["dest"]
	var raw: String = p["raw"]
	return {
		"app": _app_name(_dest.trim_prefix(MPRIS)),
		"title": _gv_string(raw, "xesam:title"),
		"artist": _gv_first(raw, "xesam:artist"),
		"playing": _gv_string(raw, "PlaybackStatus") == "Playing",
		"position": _gv_int(raw, "Position") / 1e6,
		"length": _gv_int(raw, "mpris:length") / 1e6,
	}


func _mpris_command(cmd: String) -> void:
	if _dest == "":
		var p := _pick_player()
		if p.is_empty():
			return
		_dest = p["dest"]
	var method: String = {"playpause": "PlayPause", "next": "Next", "prev": "Previous"}[cmd]
	_gdbus(["call", "--session", "--dest", _dest, "--object-path", "/org/mpris/MediaPlayer2",
			"--method", "org.mpris.MediaPlayer2.Player." + method])


## gdbus prints GVariant text: 'key': <'value'> (or <"value"> when the value has a ').
static func _gv_string(raw: String, key: String) -> String:
	var re := RegEx.create_from_string("'" + _re_escape(key) + "': <(?:'((?:[^'\\\\]|\\\\.)*)'|\"((?:[^\"\\\\]|\\\\.)*)\")>")
	var m := re.search(raw)
	if m == null:
		return ""
	return _unescape(m.get_string(1) if m.get_start(1) >= 0 else m.get_string(2))


## The first string of a list value: 'xesam:artist': <['A', 'B']>.
static func _gv_first(raw: String, key: String) -> String:
	var re := RegEx.create_from_string("'" + _re_escape(key) + "': <\\[(?:'((?:[^'\\\\]|\\\\.)*)'|\"((?:[^\"\\\\]|\\\\.)*)\")")
	var m := re.search(raw)
	if m == null:
		return ""
	return _unescape(m.get_string(1) if m.get_start(1) >= 0 else m.get_string(2))


static func _gv_int(raw: String, key: String) -> float:
	var re := RegEx.create_from_string("'" + _re_escape(key) + "': <(?:u?int64 |@[a-z] )?(-?\\d+)>")
	var m := re.search(raw)
	return float(m.get_string(1)) if m != null else 0.0


static func _re_escape(s: String) -> String:
	var out := ""
	for ch in s:
		out += ("\\" + ch) if ch in ".^$*+?()[]{}|\\" else ch
	return out


static func _unescape(s: String) -> String:
	return s.replace("\\'", "'").replace("\\\"", "\"").replace("\\\\", "\\")


## A readable app name from an MPRIS bus name or a Windows app id.
static func _app_name(id: String) -> String:
	var low := id.to_lower()
	for pair: Array in [["spotify", "Spotify"], ["firefox", "Firefox"], ["308046b0af4a39cb", "Firefox"],
			["chrome", "Chrome"], ["chromium", "Chromium"], ["msedge", "Edge"], ["brave", "Brave"],
			["vlc", "VLC"], ["mpv", "mpv"], ["music.ui", "Media Player"], ["zunemusic", "Media Player"]]:
		if low.contains(pair[0]):
			return pair[1]
	var name := id.get_slice(".", 0).get_slice("!", 0).trim_suffix(".exe")
	return name.capitalize() if name != "" else "Music app"


# ---------------------------------------------------------------- Windows: media transport controls

const HELPER_SCRIPT := """
$ErrorActionPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
	$_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and
	$_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Await($op, [Type]$t) {
	$task = $asTask.MakeGenericMethod($t).Invoke($null, @($op))
	$null = $task.Wait(3000)
	$task.Result
}
$null = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime]
$mgrType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]
$propType = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties]
$mgr = Await ($mgrType::RequestAsync()) $mgrType
while ($true) {
	$line = [Console]::In.ReadLine()
	if ($line -eq $null -or $line -eq 'quit') { break }
	$s = $null
	if ($mgr -ne $null) { $s = $mgr.GetCurrentSession() }
	if ($s -eq $null) { [Console]::Out.WriteLine('{"title":""}'); [Console]::Out.Flush(); continue }
	switch ($line) {
		'playpause' { $null = Await ($s.TryTogglePlayPauseAsync()) ([bool]) }
		'next' { $null = Await ($s.TrySkipNextAsync()) ([bool]) }
		'prev' { $null = Await ($s.TrySkipPreviousAsync()) ([bool]) }
	}
	$p = Await ($s.TryGetMediaPropertiesAsync()) $propType
	$pb = $s.GetPlaybackInfo()
	$tl = $s.GetTimelineProperties()
	$o = [ordered]@{
		app = [string]$s.SourceAppUserModelId
		title = [string]$p.Title
		artist = [string]$p.Artist
		playing = ([string]$pb.PlaybackStatus -eq 'Playing')
		position = [double]$tl.Position.TotalSeconds
		length = [double]$tl.EndTime.TotalSeconds
	}
	[Console]::Out.WriteLine(($o | ConvertTo-Json -Compress))
	[Console]::Out.Flush()
}
"""


func _start_helper() -> bool:
	var f := FileAccess.open(HELPER, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(HELPER_SCRIPT)
	f.close()
	_pipe = OS.execute_with_pipe("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy",
			"Bypass", "-WindowStyle", "Hidden", "-File", ProjectSettings.globalize_path(HELPER)])
	return not _pipe.is_empty() and _pipe.get("stdio") != null


func _helper_call(cmd: String) -> Dictionary:
	var io: FileAccess = _pipe.get("stdio")
	if io == null or not OS.is_process_running(int(_pipe.get("pid", -1))):
		return {"title": "", "error": "The media helper stopped"}
	io.store_line(cmd)
	io.flush()
	var line := io.get_line()
	var d: Variant = JSON.parse_string(line)
	if d is not Dictionary:
		return {"title": ""}
	var out: Dictionary = d
	out["app"] = _app_name(str(out.get("app", ""))) if str(out.get("title", "")) != "" else ""
	out["playing"] = bool(out.get("playing", false))
	out["position"] = float(out.get("position", 0.0))
	out["length"] = float(out.get("length", 0.0))
	return out


func _stop_helper() -> void:
	var io: FileAccess = _pipe.get("stdio")
	if io != null:
		io.store_line("quit")
		io.flush()
	var pid := int(_pipe.get("pid", -1))
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
	_pipe = {}
