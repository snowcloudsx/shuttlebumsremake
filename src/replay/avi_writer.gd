extends RefCounted
## Writes a Motion-JPEG .avi with 16-bit stereo PCM sound, a frame at a time, straight to disk.
## The desktop game's "Save video" uses it: no encoder or extra program needed, and the files
## play in Windows Media Player / Films & TV, VLC, and import into any video editor.
##
## OpenDML (AVI 2.0): the file is split into RIFF segments of about 1 GB, each with its own
## per-stream index (ix00 / ix01) listed in a super index (indx) in the header, so 4K 60 fps
## videos aren't capped at 4 GB. The first segment also carries the old idx1 index.

var segment := 1 << 30             # bytes per RIFF segment before a new AVIX one starts
const SUPER_ENTRIES := 512         # room in each stream's super index (512 GB of video)

var _f: FileAccess
var _fps := 30
var _rate := 44100
var _frames := 0
var _samples := 0
var _max_video := 0
var _max_audio := 0
var _first := true                 # still in the first RIFF ('AVI ') segment
var _idx1 := PackedByteArray()
var _riff_pos := 0                 # this segment's RIFF size field
var _movi_size_pos := 0            # this segment's movi LIST size field
var _movi_pos := 0                 # this segment's 'movi' fourcc (idx1 / ix base)
var _seg_video := PackedInt64Array()   # (data position, size) pairs in this segment
var _seg_audio := PackedInt64Array()
var _seg_samples := 0
var _first_frames := 0             # frames in the first segment (avih)
var _super := [[], []]             # per stream: [[ix position, ix size, duration], ...]
var _indx_pos := [0, 0]
var _avih_frames_pos := 0
var _avih_buf_pos := 0
var _vstrh_len_pos := 0
var _astrh_len_pos := 0
var _dmlh_pos := 0
var path := ""


func open(file_path: String, width: int, height: int, fps: int, mix_rate: int) -> bool:
	path = file_path
	_fps = fps
	_rate = mix_rate
	_f = FileAccess.open(file_path, FileAccess.WRITE)
	if _f == null:
		return false
	_four("RIFF")
	_riff_pos = _f.get_position()
	_f.store_32(0)
	_four("AVI ")
	# header list: main header, a video and an audio stream, the OpenDML header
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
	_f.store_32(0x10 | 0x100)      # AVIF_HASINDEX | AVIF_ISINTERLEAVED
	_avih_frames_pos = _f.get_position()
	_f.store_32(0)                 # frames (first segment)
	_f.store_32(0)
	_f.store_32(2)                 # streams
	_avih_buf_pos = _f.get_position()
	_f.store_32(0)                 # suggested buffer size
	_f.store_32(width)
	_f.store_32(height)
	for i in 4:
		_f.store_32(0)
	var indx_size := 24 + 16 * SUPER_ENTRIES
	# video stream
	_four("LIST")
	_f.store_32(4 + 8 + 56 + 8 + 40 + 8 + indx_size)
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
	_indx_pos[0] = _f.get_position()
	_super_index("00dc")
	# audio stream
	_four("LIST")
	_f.store_32(4 + 8 + 56 + 8 + 18 + 8 + indx_size)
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
	_indx_pos[1] = _f.get_position()
	_super_index("01wb")
	# OpenDML header: the real total frame count
	_four("LIST")
	_f.store_32(4 + 8 + 248)
	_four("odml")
	_four("dmlh")
	_f.store_32(248)
	_dmlh_pos = _f.get_position()
	for i in 62:
		_f.store_32(0)
	_patch(hdrl_size_pos, _f.get_position() - hdrl_start)
	_begin_movi()
	return true


## One video frame (JPEG bytes) and the sound that goes with it (stereo samples, -1..1).
func add_frame(jpg: PackedByteArray, sound: PackedVector2Array) -> void:
	if _f.get_position() - (_riff_pos - 4) > segment:
		_end_segment()
		_four("RIFF")
		_riff_pos = _f.get_position()
		_f.store_32(0)
		_four("AVIX")
		_begin_movi()
	_chunk("00dc", jpg, 0)
	_max_video = maxi(_max_video, jpg.size())
	_frames += 1
	var pcm := PackedByteArray()
	pcm.resize(sound.size() * 4)
	for i in sound.size():
		pcm.encode_s16(i * 4, int(clampf(sound[i].x, -1.0, 1.0) * 32767.0))
		pcm.encode_s16(i * 4 + 2, int(clampf(sound[i].y, -1.0, 1.0) * 32767.0))
	if not pcm.is_empty():
		_chunk("01wb", pcm, 1)
		_max_audio = maxi(_max_audio, pcm.size())
		_samples += sound.size()
		_seg_samples += sound.size()


func bytes() -> int:
	return _f.get_position() if _f else 0


func frames() -> int:
	return _frames


func close() -> void:
	if _f == null:
		return
	_end_segment()
	_patch(_avih_frames_pos, _first_frames if _first_frames > 0 else _frames)
	_patch(_avih_buf_pos, maxi(_max_video, _max_audio) + 8)
	_patch(_vstrh_len_pos, _frames)
	_patch(_astrh_len_pos, _samples)
	_patch(_dmlh_pos, _frames)
	for s in 2:
		var entries: Array = _super[s]
		_patch(_indx_pos[s] + 8 + 4, entries.size())       # nEntriesInUse
		var at: int = _indx_pos[s] + 8 + 24
		for e: Array in entries:
			_f.seek(at)
			_f.store_64(e[0])
			_f.store_32(e[1])
			_f.store_32(e[2])
			at += 16
	_f.close()
	_f = null


## Closes and deletes the file (a cancelled video).
func discard() -> void:
	if _f:
		_f.close()
		_f = null
	DirAccess.remove_absolute(path)


func _begin_movi() -> void:
	_four("LIST")
	_movi_size_pos = _f.get_position()
	_f.store_32(0)
	_movi_pos = _f.get_position()
	_four("movi")
	_seg_video = PackedInt64Array()
	_seg_audio = PackedInt64Array()
	_seg_samples = 0


## Ends the RIFF segment: its standard indexes at the end of its movi list (and idx1 after
## the first one's), then the sizes.
func _end_segment() -> void:
	_std_index("ix00", "00dc", _seg_video, 0, _seg_video.size() / 2)
	_std_index("ix01", "01wb", _seg_audio, 1, _seg_samples)
	_patch(_movi_size_pos, _f.get_position() - _movi_pos)
	if _first:
		_four("idx1")
		_f.store_32(_idx1.size())
		_f.store_buffer(_idx1)
		_idx1 = PackedByteArray()
		_first_frames = _frames
		_first = false
	_patch(_riff_pos, _f.get_position() - _riff_pos - 4)


func _std_index(fourcc: String, chunk_id: String, entries: PackedInt64Array, stream: int, duration: int) -> void:
	var n := entries.size() / 2
	if n == 0:
		return
	var at := _f.get_position()
	var size := 24 + 8 * n
	_four(fourcc)
	_f.store_32(size)
	_f.store_16(2)                 # longs per entry
	_f.store_8(0)                  # sub type
	_f.store_8(1)                  # AVI_INDEX_OF_CHUNKS
	_f.store_32(n)
	_four(chunk_id)
	_f.store_64(_movi_pos)         # base offset
	_f.store_32(0)
	var buf := PackedByteArray()
	buf.resize(8 * n)
	for i in n:
		buf.encode_u32(i * 8, entries[i * 2] - _movi_pos)
		buf.encode_u32(i * 8 + 4, entries[i * 2 + 1])
	_f.store_buffer(buf)
	if _super[stream].size() < SUPER_ENTRIES:
		_super[stream].append([at, size + 8, duration])


func _super_index(chunk_id: String) -> void:
	_four("indx")
	_f.store_32(24 + 16 * SUPER_ENTRIES)
	_f.store_16(4)                 # longs per entry
	_f.store_8(0)
	_f.store_8(0)                  # AVI_INDEX_OF_INDEXES
	_f.store_32(0)                 # entries in use (patched)
	_four(chunk_id)
	for i in 3:
		_f.store_32(0)
	var empty := PackedByteArray()
	empty.resize(16 * SUPER_ENTRIES)
	_f.store_buffer(empty)


func _chunk(id: String, data: PackedByteArray, stream: int) -> void:
	var offset := _f.get_position() - _movi_pos
	_four(id)
	_f.store_32(data.size())
	if stream == 0:
		_seg_video.append(_f.get_position())
		_seg_video.append(data.size())
	else:
		_seg_audio.append(_f.get_position())
		_seg_audio.append(data.size())
	_f.store_buffer(data)
	if data.size() % 2 == 1:
		_f.store_8(0)
	if _first:
		var entry := PackedByteArray()
		entry.resize(16)
		for i in 4:
			entry[i] = id.unicode_at(i)
		entry.encode_u32(4, 0x10)
		entry.encode_u32(8, offset)
		entry.encode_u32(12, data.size())
		_idx1.append_array(entry)


func _four(s: String) -> void:
	_f.store_buffer(s.to_ascii_buffer())


func _patch(pos: int, value: int) -> void:
	var here := _f.get_position()
	_f.seek(pos)
	_f.store_32(value)
	_f.seek(here)
