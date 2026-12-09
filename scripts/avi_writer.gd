extends RefCounted
## Writes a Motion-JPEG .avi with 16-bit stereo PCM sound, a frame at a time, straight to disk.
## The desktop game's "Save video" uses it: no encoder or extra program needed, and the files
## play in Windows Media Player / Films & TV, VLC, and import into any video editor.

var _f: FileAccess
var _fps := 30
var _rate := 44100
var _frames := 0
var _samples := 0
var _max_video := 0
var _max_audio := 0
var _index := PackedByteArray()
var _movi_pos := 0
var _riff_size_pos := 0
var _avih_frames_pos := 0
var _vstrh_len_pos := 0
var _astrh_len_pos := 0
var _avih_buf_pos := 0
var _movi_size_pos := 0
var path := ""


func open(file_path: String, width: int, height: int, fps: int, mix_rate: int) -> bool:
	path = file_path
	_fps = fps
	_rate = mix_rate
	_f = FileAccess.open(file_path, FileAccess.WRITE)
	if _f == null:
		return false
	_four("RIFF")
	_riff_size_pos = _f.get_position()
	_f.store_32(0)
	_four("AVI ")
	# header list: main header + a video and an audio stream
	_four("LIST")
	var hdrl_size_pos := _f.get_position()
	_f.store_32(0)
	var hdrl_start := _f.get_position()
	_four("hdrl")
	_four("avih")
	_f.store_32(56)
	_f.store_32(int(1000000.0 / fps))
	_f.store_32(0)                 # max bytes per second
	_f.store_32(0)
	_f.store_32(0x10)              # AVIF_HASINDEX
	_avih_frames_pos = _f.get_position()
	_f.store_32(0)                 # total frames
	_f.store_32(0)
	_f.store_32(2)                 # streams
	_avih_buf_pos = _f.get_position()
	_f.store_32(0)                 # suggested buffer size
	_f.store_32(width)
	_f.store_32(height)
	for i in 4:
		_f.store_32(0)
	# video stream
	_four("LIST")
	_f.store_32(4 + 8 + 56 + 8 + 40)
	_four("strl")
	_four("strh")
	_f.store_32(56)
	_four("vids")
	_four("MJPG")
	_f.store_32(0)                 # flags
	_f.store_16(0)                 # priority
	_f.store_16(0)                 # language
	_f.store_32(0)                 # initial frames
	_f.store_32(1)                 # scale
	_f.store_32(fps)               # rate
	_f.store_32(0)                 # start
	_vstrh_len_pos = _f.get_position()
	_f.store_32(0)                 # length (frames)
	_f.store_32(0)                 # suggested buffer
	_f.store_32(0xFFFFFFFF)        # quality
	_f.store_32(0)                 # sample size
	_f.store_16(0)
	_f.store_16(0)
	_f.store_16(width)
	_f.store_16(height)
	_four("strf")
	_f.store_32(40)
	_f.store_32(40)
	_f.store_32(width)
	_f.store_32(height)
	_f.store_16(1)
	_f.store_16(24)
	_four("MJPG")
	_f.store_32(width * height * 3)
	for i in 4:
		_f.store_32(0)
	# audio stream
	_four("LIST")
	_f.store_32(4 + 8 + 56 + 8 + 18)
	_four("strl")
	_four("strh")
	_f.store_32(56)
	_four("auds")
	_f.store_32(0)
	_f.store_32(0)
	_f.store_16(0)
	_f.store_16(0)
	_f.store_32(0)
	_f.store_32(1)                 # scale
	_f.store_32(mix_rate)          # rate
	_f.store_32(0)
	_astrh_len_pos = _f.get_position()
	_f.store_32(0)                 # length (sample frames)
	_f.store_32(mix_rate * 4)
	_f.store_32(0xFFFFFFFF)
	_f.store_32(4)                 # sample size = block align
	for i in 4:
		_f.store_16(0)
	_four("strf")
	_f.store_32(18)
	_f.store_16(1)                 # PCM
	_f.store_16(2)                 # channels
	_f.store_32(mix_rate)
	_f.store_32(mix_rate * 4)
	_f.store_16(4)                 # block align
	_f.store_16(16)                # bits
	_f.store_16(0)                 # extra size
	_patch(hdrl_size_pos, _f.get_position() - hdrl_start)
	_four("LIST")
	_movi_size_pos = _f.get_position()
	_f.store_32(0)
	_movi_pos = _f.get_position()
	_four("movi")
	return true


## One video frame (JPEG bytes) and the sound that goes with it (stereo samples, -1..1).
func add_frame(jpg: PackedByteArray, sound: PackedVector2Array) -> void:
	_chunk("00dc", jpg, 0x10)
	_max_video = maxi(_max_video, jpg.size())
	_frames += 1
	var pcm := PackedByteArray()
	pcm.resize(sound.size() * 4)
	for i in sound.size():
		pcm.encode_s16(i * 4, int(clampf(sound[i].x, -1.0, 1.0) * 32767.0))
		pcm.encode_s16(i * 4 + 2, int(clampf(sound[i].y, -1.0, 1.0) * 32767.0))
	if not pcm.is_empty():
		_chunk("01wb", pcm, 0x10)
		_max_audio = maxi(_max_audio, pcm.size())
		_samples += sound.size()


func bytes() -> int:
	return _f.get_position() if _f else 0


func frames() -> int:
	return _frames


func close() -> void:
	if _f == null:
		return
	_patch(_movi_size_pos, _f.get_position() - _movi_pos)
	_four("idx1")
	_f.store_32(_index.size())
	_f.store_buffer(_index)
	_patch(_riff_size_pos, _f.get_position() - 8)
	_patch(_avih_frames_pos, _frames)
	_patch(_avih_buf_pos, maxi(_max_video, _max_audio) + 8)
	_patch(_vstrh_len_pos, _frames)
	_patch(_astrh_len_pos, _samples)
	_f.close()
	_f = null


## Closes and deletes the file (a cancelled video).
func discard() -> void:
	if _f:
		_f.close()
		_f = null
	DirAccess.remove_absolute(path)


func _chunk(id: String, data: PackedByteArray, flags: int) -> void:
	var offset := _f.get_position() - _movi_pos
	_four(id)
	_f.store_32(data.size())
	_f.store_buffer(data)
	if data.size() % 2 == 1:
		_f.store_8(0)
	var entry := PackedByteArray()
	entry.resize(16)
	for i in 4:
		entry[i] = id.unicode_at(i)
	entry.encode_u32(4, flags)
	entry.encode_u32(8, offset)
	entry.encode_u32(12, data.size())
	_index.append_array(entry)


func _four(s: String) -> void:
	_f.store_buffer(s.to_ascii_buffer())


func _patch(pos: int, value: int) -> void:
	var here := _f.get_position()
	_f.seek(pos)
	_f.store_32(value)
	_f.seek(here)
