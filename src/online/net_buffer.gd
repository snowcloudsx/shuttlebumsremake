class_name NetBuffer
extends RefCounted
## Smooth playback of one remote rider's poses (Net).
##
## Frames are kept on the SENDER's clock (their own timestamps), so a better clock estimate
## never reorders or shifts frames already received. Playback runs on its own clock that
## follows "now in sender time, minus a delay"; it only ever speeds up or slows down a little
## (at most SLEW) to follow that target, so a riders never jumps forwards or backwards. The
## delay follows the network jitter seen over the last few seconds. If the next frame is late,
## the rider carries on at their last speed for up to EXTRAPOLATE ms instead of freezing.

const WINDOW_MS := 4000.0         # how far back jitter and the clock estimate look
const MIN_DELAY := 70.0
const MAX_DELAY := 450.0
const SLEW := 0.08                # playback runs at 0.92x .. 1.08x speed while catching up
const EXTRAPOLATE := 250.0
const SNAP_MS := 1000.0           # further off than this (a long stall): jump

var frames: Array = []            # [sender ms, frame]
var _gaps: Array = []             # [local ms, local - sender]
var _play := NAN                  # playback time, sender clock
var _last_now := NAN
var delay := 120.0


func push(sent: float, now: float, frame: Array) -> void:
	if not frames.is_empty():
		var last: float = frames[-1][0]
		if sent <= last:
			if last - sent > 60000.0:
				frames.clear()      # their game restarted (clock went back): start over
				_play = NAN
			else:
				return              # late or duplicate
	frames.append([sent, frame])
	_gaps.append([now, now - sent])
	while _gaps.size() > 2 and float(_gaps[0][0]) < now - WINDOW_MS:
		_gaps.pop_front()
	while frames.size() > 3 and float(frames[1][0]) < (_play if not is_nan(_play) else sent) - 1500.0:
		frames.pop_front()


## The pose to draw at local time `now` (ms), or [] if there is nothing yet.
func sample(now: float) -> Array:
	if frames.is_empty():
		return []
	var lo := INF
	var hi := -INF
	for g: Array in _gaps:
		lo = minf(lo, g[1])
		hi = maxf(hi, g[1])
	# the fastest packet in the window had the least delay: that's the clock offset; the
	# spread above it is the jitter to buffer against (plus a frame interval of headroom)
	delay = clampf((hi - lo) * 1.1 + 70.0, MIN_DELAY, MAX_DELAY)
	var target := now - lo - delay
	if is_nan(_play) or absf(target - _play) > SNAP_MS:
		_play = target
	else:
		var dt := maxf(now - _last_now, 0.0)
		_play += dt
		_play += clampf(target - _play, -SLEW * dt, SLEW * dt)
	_last_now = now
	return _at(_play)


func _at(t: float) -> Array:
	var first: Array = frames[0]
	if t <= float(first[0]):
		return first[1]
	var last: Array = frames[-1]
	if t >= float(last[0]):
		if frames.size() < 2:
			return last[1]
		var prev: Array = frames[-2]
		var span := maxf(float(last[0]) - float(prev[0]), 1.0)
		var ahead := minf(t - float(last[0]), EXTRAPOLATE)
		return _extrapolate(prev[1], last[1], ahead / span)
	var i := frames.size() - 2
	while i > 0 and float(frames[i][0]) > t:
		i -= 1
	var a: Array = frames[i]
	var b: Array = frames[i + 1]
	var w := (t - float(a[0])) / maxf(float(b[0]) - float(a[0]), 1.0)
	return PoseCodec.blend(a[1], b[1], clampf(w, 0.0, 1.0))


## Carry on from b in the direction a -> b (k frame-spans past b): positions only, the pose
## (rotations, limbs) is held.
static func _extrapolate(a: Array, b: Array, k: float) -> Array:
	var ba: Transform3D = a[0]
	var bb: Transform3D = b[0]
	var step := bb.origin - ba.origin
	if step.length() > 12.0:
		return b                    # a respawn between them, not motion
	var move := step * k
	var bike := Transform3D(bb.basis, bb.origin + move)
	var rider := Transform3D((b[1] as Transform3D).basis, (b[1] as Transform3D).origin + move)
	return [bike, rider, b[2], b[3]]
