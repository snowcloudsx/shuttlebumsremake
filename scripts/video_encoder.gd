extends RefCounted
## Packs a rendered replay video (AviWriter's Motion-JPEG .avi, about 300 Mbit/s) into an H.264 .mp4
## a fraction of the size. Nothing is shipped with the game for it: on Windows it's the encoder that comes
## with Windows (Media Foundation, through a small PowerShell script), elsewhere an installed ffmpeg.
## find() tries it on a tiny clip first; where neither works the .avi is kept.

const AviWriter := preload("res://scripts/avi_writer.gd")
## id, name, bits per pixel and frame (H.264: 80 Mbit/s at 4K 60, 20 at 1080p 60), Windows' name for it, ffmpeg's options
const CODECS := [
	["h264", "MP4 (H.264), plays everywhere", 0.16, "H264", ["-c:v", "libx264", "-preset", "medium", "-crf", "18"]],
	["hevc", "MP4 (H.265), smaller", 0.1, "HEVC", ["-c:v", "libx265", "-preset", "medium", "-crf", "20", "-tag:v", "hvc1"]],
	["av1", "MP4 (AV1), smallest", 0.08, "AV1", ["-c:v", "libsvtav1", "-preset", "7", "-crf", "26"]],
	["avi", "AVI (every frame whole), for editing", 0.0, "", []],
]
static var _works := {"h264": true, "avi": true}      # codec id -> this computer can make it (probe)
static var _probing := false
## Windows' encoder takes the JPEGs' brightness and colour numbers as they are, but video players expect
## them in another range and mix (BT.709, 16-235): played back, shadows would be crushed. So the frames
## are drawn in those numbers to begin with (this pass sits over everything in the rendering copy).
const TO_VIDEO := "shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_nearest, repeat_disable;
void fragment() {
	vec3 c = clamp(textureLod(screen, SCREEN_UV, 0.0).rgb, 0.0, 1.0);
	float y = dot(c, vec3(0.2126, 0.7152, 0.0722));
	float cb = (c.b - y) / 1.8556 * (224.0 / 255.0);
	float cr = (c.r - y) / 1.5748 * (224.0 / 255.0);
	y = (16.0 + 219.0 * y) / 255.0;
	// back through the JPEG's own (BT.601, full range) mix, so the file ends up with exactly these
	COLOR = vec4(y + 1.402 * cr, y - 0.344136 * cb - 0.714136 * cr, y + 1.772 * cb, 1.0);
}"
const SCRIPT := "param([string]$In, [string]$Out, [uint32]$Mbit, [string]$Codec)
$ErrorActionPreference = 'Stop'
try {
Add-Type -AssemblyName System.Runtime.WindowsRuntime
[void][Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime]
[void][Windows.Storage.StorageFolder, Windows.Storage, ContentType = WindowsRuntime]
[void][Windows.Media.Transcoding.MediaTranscoder, Windows.Media.Transcoding, ContentType = WindowsRuntime]
[void][Windows.Media.MediaProperties.MediaEncodingProfile, Windows.Media.MediaProperties, ContentType = WindowsRuntime]
$m = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 }
$asOp = ($m | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
$asAct = ($m | Where-Object { $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' })[0]
function Wait-Op($op, $type) { $t = $asOp.MakeGenericMethod($type).Invoke($null, @($op)); $t.Wait(); $t.Result }
$src = Wait-Op ([Windows.Storage.StorageFile]::GetFileFromPathAsync($In)) ([Windows.Storage.StorageFile])
$dir = Wait-Op ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync((Split-Path $Out))) ([Windows.Storage.StorageFolder])
$dst = Wait-Op ($dir.CreateFileAsync((Split-Path $Out -Leaf), 1)) ([Windows.Storage.StorageFile])
$p = Wait-Op ([Windows.Media.MediaProperties.MediaEncodingProfile]::CreateFromFileAsync($src)) ([Windows.Media.MediaProperties.MediaEncodingProfile])
$o = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4(1)
if ($Codec -ne 'H264') { $o.Video.Subtype = $Codec }
$o.Video.Width = $p.Video.Width
$o.Video.Height = $p.Video.Height
$o.Video.FrameRate.Numerator = $p.Video.FrameRate.Numerator
$o.Video.FrameRate.Denominator = $p.Video.FrameRate.Denominator
$o.Video.Bitrate = $Mbit * 1000000
$o.Audio.Bitrate = 192000
# tagged as what it holds: BT.709, 16-235
$add = [System.Collections.Generic.IDictionary[Guid, object]].GetMethod('Add')
[void]$add.Invoke($o.Video.Properties, @([Guid]'c21b8ee5-b956-4071-8daf-325edf5cab11', [object][uint32]2))
[void]$add.Invoke($o.Video.Properties, @([Guid]'3e23d450-2c75-4d25-a00e-b91670d12327', [object][uint32]1))
$t = New-Object Windows.Media.Transcoding.MediaTranscoder
$r = Wait-Op ($t.PrepareFileTranscodeAsync($src, $dst, $o)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (-not $r.CanTranscode) { exit 3 }
$asAct.MakeGenericMethod([double]).Invoke($null, @($r.TranscodeAsync())).Wait()
exit 0
} catch { exit 4 }
"


static func _codec(id: String) -> Array:
	for c: Array in CODECS:
		if c[0] == id:
			return c
	return CODECS[0]


static func label(id: String) -> String:
	return str(_codec(id)[1])


static func bits(id: String) -> float:
	return float(_codec(id)[2])


## The next one this computer can make.
static func next(id: String) -> String:
	var ids := CODECS.map(func(c: Array) -> String: return c[0])
	var i := ids.find(id)
	for k in range(1, ids.size() + 1):
		var to: String = ids[(i + k) % ids.size()]
		if _works.get(to, false):
			return to
	return "h264"


## Finds out, in the background, which of them this computer can make (once per start of the game).
static func probe(dir: String, tree: SceneTree) -> void:
	if _probing:
		return
	_probing = true
	for c: Array in CODECS:
		if c[0] in ["h264", "avi"]:
			continue
		for how: String in _ways():
			var parts := _test_files(dir, "probe_%s_%s" % [c[0], how])
			if parts.is_empty():
				return
			var pid := start(how, c[0], parts[0], parts[1], 640, 360, 60)
			var until := Time.get_ticks_msec() + 20000
			while pid > 0 and OS.is_process_running(pid) and Time.get_ticks_msec() < until:
				await tree.create_timer(0.1, true, false, true).timeout
			var ok := _end_test(pid, parts)
			if ok:
				_works[c[0]] = true
				break


static func _ways() -> Array:
	return ["windows", "ffmpeg"] if OS.get_name() == "Windows" else ["ffmpeg"]


## A tiny clip to try an encoder on: [.avi, .mp4 to make], or [] if it can't be written.
static func _test_files(dir: String, name: String) -> PackedStringArray:
	DirAccess.make_dir_recursive_absolute(dir)
	var base := ProjectSettings.globalize_path(dir).path_join(name)
	var avi := AviWriter.new()
	if not avi.open(base + ".avi", 640, 360, 60, 48000):
		return []
	var img := Image.create(640, 360, false, Image.FORMAT_RGB8)
	img.fill(Color(0.4, 0.5, 0.6))
	var jpg := img.save_jpg_to_buffer(0.9)
	var quiet := PackedVector2Array()
	quiet.resize(800)
	for i in 30:
		avi.add_frame(jpg, quiet)
	avi.close()
	return [base + ".avi", base + ".mp4"]


static func _end_test(pid: int, parts: PackedStringArray) -> bool:
	var ok := false
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)
		OS.delay_msec(100)
	else:
		ok = good(pid, parts[1])
	for p in parts:
		DirAccess.remove_absolute(p)
	return ok


## What this computer can make that codec with: "windows", "ffmpeg" or "" (nothing: keep the .avi).
static func find(dir: String, codec: String) -> String:
	for how: String in _ways():
		var parts := _test_files(dir, "encoder_test")
		if parts.is_empty():
			return ""
		var pid := start(how, codec, parts[0], parts[1], 640, 360, 60)
		var until := Time.get_ticks_msec() + 20000
		while pid > 0 and OS.is_process_running(pid) and Time.get_ticks_msec() < until:
			OS.delay_msec(20)
		if _end_test(pid, parts):
			return how
	return ""


## Starts packing `avi` into `mp4` in the background: the process id, or -1.
static func start(how: String, codec: String, avi: String, mp4: String, width: int, height: int, fps: int) -> int:
	var c := _codec(codec)
	var mbit := maxi(3, roundi(width * height * fps * float(c[2]) / 1e6))
	if how == "windows":
		var path := ProjectSettings.globalize_path("user://render/to_mp4.ps1")
		DirAccess.make_dir_recursive_absolute("user://render")
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f == null:
			return -1
		f.store_string(SCRIPT)
		f.close()
		return OS.create_process("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
			"-File", path.replace("/", "\\"), "-In", avi.replace("/", "\\"), "-Out", mp4.replace("/", "\\"),
			"-Mbit", str(mbit), "-Codec", str(c[3])])
	var args := ["-nostdin", "-v", "error", "-y", "-i", avi,
		"-vf", "scale=in_range=full:out_range=tv:in_color_matrix=bt601:out_color_matrix=bt709,format=yuv420p",
		"-color_range", "tv", "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709"]
	args.append_array(c[4])
	if codec == "h264":
		args.append_array(["-maxrate", "%dM" % mbit, "-bufsize", "%dM" % (mbit * 2)])
	args.append_array(["-c:a", "aac", "-b:a", "192k", "-movflags", "+faststart", mp4])
	return OS.create_process("ffmpeg", args)


## Did it finish, with a file to show for it?
static func good(pid: int, mp4: String) -> bool:
	if pid <= 0 or OS.get_process_exit_code(pid) != 0:
		return false
	var f := FileAccess.open(mp4, FileAccess.READ)
	return f != null and f.get_length() > 1000
