extends SceneTree
## Run headless with --audio-driver Dummy and a scratch user data directory.
const Ride := preload("res://scripts/ride_audio.gd")
const Replay := preload("res://scripts/ride_replay.gd")
var failures := 0


func _initialize() -> void:
	_check.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _check() -> void:
	root.add_child(Camera3D.new())
	var mixer := Ride.new()
	var bike := Bike.new()
	mixer.bike = bike
	root.add_child(mixer)
	mixer.set_replaying(true)
	var frame := Ride.Frame.new()
	frame.surface = Vector2i(Ride.Surface.WOOD, Ride.Surface.HARD)
	frame.roll = Vector2(13, 13)
	frame.brakes = Vector2(0.9, 0.0)
	frame.cadence = 8.0
	frame.hits.x = 6.0
	var replay := Replay.new()
	var clip := Replay.Frame.new()
	clip.audio = frame
	clip.dust = Replay.TireDust.Frame.new()
	var packed := replay._pack_frame(clip)
	var audio := replay._unpack_frame(packed).audio
	check(audio.surface == frame.surface and audio.hits == frame.hits, "replay retains wheel contacts")
	mixer.mix_frame(audio, 0.1, 0.5)
	check(mixer._boards[0].playing and mixer._rubber[1].playing, "separate wheel materials")
	check(mixer._rotors[0].playing and not mixer._rotors[1].playing, "rear brake only")
	mixer.play_events(audio, 0.5)
	check(mixer._hits[0].playing and not mixer._hits[1].playing, "rear-first landing")
	check(mixer._slap.playing and mixer._fork.playing, "mechanical response")
	mixer.silence_replay()
	for voice in mixer._voices:
		check(not voice.playing, "quiet when seeking")
	packed[12] = {"roll": Vector2(12, 12), "dirt": Vector2(0, 1), "landing": 4.0}
	var old := replay._unpack_frame(packed).audio
	mixer.mix_frame(old, 0.1, 1.0)
	mixer.play_events(old, 1.0)
	check(mixer._grass[0].playing and mixer._dirt[1].playing and mixer._touchdown.playing, "legacy clip")
	mixer.reset()
	frame.water.y = 1.0
	frame.locked.x = 1.0
	mixer.mix_frame(frame, 0.1, 1.0)
	check(mixer._scrub[0].playing and not mixer._boards[0].playing, "locked tyre drags")
	check(mixer._spray[1].playing, "puddle")
	mixer.volume = 0.0
	mixer.play_events(frame, 1.0)
	for voice in mixer._voices:
		check(not voice.playing, "ride volume muted")
	var nearby: Array[RemoteRider] = []
	for i in 4:
		var rider := RemoteRider.new()
		root.add_child(rider)
		nearby.append(rider)
		rider._going = 10.0
		rider._pass_by(Vector3.ZERO, 16.0 - i * 4.0)
	check(RemoteRider._passing.size() == 3 and not nearby[0]._tyre_voice.playing, "nearest riders get the voices")
	for rider in nearby:
		rider.free()
	check(RemoteRider._passing.is_empty(), "departing riders release voices")
	replay.free()
	bike.free()
	mixer.queue_free()
	await process_frame
	print("Ride audio failures: ", failures)
	quit(int(failures > 0))
