class_name ReplayClip
## What a replay is made of, and the .mtbreplay file it's saved as.
##
## A recording is a list of Runs (one per restart); each Run is a list of Frames sampled 30
## times a second. A Frame holds everything needed to redraw that moment: the bike and its
## moving parts, the rider's bones, the camera mounts, and the sound and dust state.
##
## Files (user://replays/*.mtbreplay) are a Godot Variant dictionary, zstd-compressed:
##   {version, title, map, date, length, camera, runs: [{number, frames: [packed Frame]}],
##    cuts, slow, keys}
## Frames are packed into plain arrays (pack_frame / unpack_frame). To add a field to Frame,
## append it at the END of the packed array and read it only when the array is long enough, so
## older clips still load.

const STEP := 1.0 / 30.0                  # seconds between frames
const SAVE_DIR := "user://replays"
const FILE_EXT := ".mtbreplay"
const FILE_VERSION := 2                   # 2: camera keyframes (1 still loads)

const RideAudio := preload("res://src/audio/ride_audio.gd")
const TireDust := preload("res://src/bike/tire_dust.gd")


class Frame:
	var bike_pose: Transform3D
	var rider_pose: Transform3D
	var parts: Array[Transform3D] = []      # the bike's moving parts (BikeModel.moving_parts)
	var bones: Array[Transform3D] = []      # the rider's skeleton
	var heading: Vector3
	var speed: float
	var crashed: bool
	var steer := 0.0
	var steer_y := 0.0
	var body := 0.0
	var body_y := 0.0
	var susp := Vector2.ZERO
	var head := Vector3(0, 1.3, 0)          # helmet-cam and chin-cam mounts, in bike-frame space
	var chest := Vector3(0, 1.2, -0.3)      # (the chin mount; the name is kept for saved clips)
	var head_basis := Basis()               # head orientation in bike-frame space
	var audio: RideAudio.Frame
	var dust: TireDust.Frame


class Run:
	var frames: Array[Frame] = []
	var number := 1

	func length() -> float:
		return maxf(0.0, (frames.size() - 1) * STEP)


# ------------------------------------------------------------------ files

static func write(path: String, data: Dictionary) -> bool:
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return false
	f.store_var(data)
	f.close()
	return true


## The saved clips in user://replays, newest first.
static func list_saved() -> Array:
	var out: Array = []
	var dir := DirAccess.open(SAVE_DIR)
	if dir == null:
		return out
	for f in dir.get_files():
		if f.ends_with(FILE_EXT):
			out.append(SAVE_DIR + "/" + f)
	out.sort()
	out.reverse()
	return out


## Title, length and map of a clip file, without unpacking its frames ({} if it isn't one).
static func read_header(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d: Variant = f.get_var()
	if d is not Dictionary:
		return {}
	return {"title": d.get("title", path.get_file()), "length": d.get("length", 0.0), "map": d.get("map", "")}


## A whole clip file, with its runs unpacked into Run objects ({} if it can't be read).
static func read(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d: Variant = f.get_var()
	if d is not Dictionary or int(d.get("version", 0)) < 1 or int(d.get("version", 0)) > FILE_VERSION:
		return {}
	var runs: Array[Run] = []
	for rd: Dictionary in d["runs"]:
		var run := Run.new()
		run.number = rd.get("number", runs.size() + 1)
		for fd: Array in rd["frames"]:
			run.frames.append(unpack_frame(fd))
		if run.frames.size() > 1:
			runs.append(run)
	if runs.is_empty():
		return {}
	d["runs"] = runs
	return d


static func pack_frame(fr: Frame) -> Array:
	var dust := []
	for list: Array in [fr.dust.contacts, fr.dust.landings]:
		var packed := []
		for s: TireDust.Sample in list:
			packed.append(null if s == null else [s.point, s.direction, s.strength, s.dirt])
		dust.append(packed)
	return [fr.bike_pose, fr.rider_pose, fr.parts, fr.bones, fr.heading, fr.speed, fr.crashed,
		fr.steer, fr.steer_y, fr.body, fr.body_y, fr.susp, _pack_object(fr.audio), dust, fr.head, fr.chest, fr.head_basis]


static func unpack_frame(d: Array) -> Frame:
	var fr := Frame.new()
	fr.bike_pose = d[0]
	fr.rider_pose = d[1]
	fr.parts.assign(d[2])
	fr.bones.assign(d[3])
	fr.heading = d[4]
	fr.speed = d[5]
	fr.crashed = d[6]
	fr.steer = d[7]
	fr.steer_y = d[8]
	fr.body = d[9]
	fr.body_y = d[10]
	fr.susp = d[11]
	if d.size() > 15:       # newer clips: camera mounts
		fr.head = d[14]
		fr.chest = d[15]
	if d.size() > 16:
		fr.head_basis = d[16]
	fr.audio = RideAudio.Frame.new()
	var ad: Dictionary = d[12]
	for k: String in ad:
		fr.audio.set(k, ad[k])
	fr.dust = TireDust.Frame.new()
	for li in 2:
		var target: Array = fr.dust.contacts if li == 0 else fr.dust.landings
		for sd: Variant in d[13][li]:
			if sd == null:
				target.append(null)
				continue
			var s := TireDust.Sample.new()
			s.point = sd[0]
			s.direction = sd[1]
			s.strength = sd[2]
			s.dirt = sd[3]
			target.append(s)
	return fr


## Every script variable of a small data object, by name, so new fields save too.
static func _pack_object(o: Object) -> Dictionary:
	var out := {}
	for p: Dictionary in o.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out[p.name] = o.get(p.name)
	return out
