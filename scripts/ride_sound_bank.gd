extends RefCounted
## Original procedural samples. Loops blend across their seam before being encoded.

const RATE := 32000
const SEAM := 960


const CACHE_DIR := "user://cache/sounds"


## A sound, from the cache in user:// when it is there (synthesising every sample in GDScript
## costs ~0.4 s at startup on desktop and several times that in the browser). The cache key holds
## a fingerprint of a few milliseconds of freshly made sound, so a change to the synth below
## makes new files instead of playing stale ones.
static func make(kind: String, duration: float, loop := false, cadence := 0) -> AudioStreamWAV:
	var probe := synth(kind, 0.03, loop, cadence)
	var key := "%s_%d_%d_%d_%08x" % [kind, roundi(duration * RATE), int(loop), cadence,
		hash(probe.data) & 0xffffffff]
	var path := "%s/%s.res" % [CACHE_DIR, key]
	if ResourceLoader.exists(path):
		var cached := ResourceLoader.load(path, "AudioStreamWAV", ResourceLoader.CACHE_MODE_IGNORE) as AudioStreamWAV
		if cached and cached.data.size() > 0:
			return cached
	var wav := synth(kind, duration, loop, cadence)
	if DirAccess.make_dir_recursive_absolute(CACHE_DIR) == OK:
		for old in DirAccess.get_files_at(CACHE_DIR):
			if old.begins_with("%s_%d_%d_%d_" % [kind, roundi(duration * RATE), int(loop), cadence]):
				DirAccess.remove_absolute(CACHE_DIR + "/" + old)     # an older synth's version
		ResourceSaver.save(wav, path, ResourceSaver.FLAG_COMPRESS)
	return wav


static func synth(kind: String, duration: float, loop := false, cadence := 0) -> AudioStreamWAV:
	var random := RandomNumberGenerator.new()
	random.seed = hash(kind) + cadence
	var count := roundi(duration * RATE)
	var seam := SEAM if loop else 0
	var stereo := kind == "wind"
	var samples := PackedVector2Array()
	samples.resize(count + seam)
	var bass := 0.0
	var mid := 0.0
	var treble := 0.0
	var gust := 0.0
	var stereo_air := 0.0
	var pebble := 0.0
	var stroke := 0.0
	for i in samples.size():
		var t := float(i) / RATE
		var raw := random.randf_range(-1.0, 1.0)
		bass = lerpf(bass, raw, 0.016)
		mid = lerpf(mid, raw, 0.126)
		treble = lerpf(treble, raw, 0.42)
		gust = lerpf(gust, raw, 0.0011)
		stereo_air = lerpf(stereo_air, random.randf_range(-1.0, 1.0), 0.065) if stereo else 0.0
		pebble *= 0.983
		if absf(raw) > 0.994:
			pebble += raw * 0.46
		stroke *= 0.997
		if raw > 0.998:
			stroke = random.randf_range(0.18, 0.95)
		var value := 0.0
		match kind:
			"ratchet":
				var tooth := floorf(t * cadence)
				var offset := 0.00038 * sin(tooth * 2.399963)
				var hit := fposmod(t, 1.0 / cadence) - offset
				if hit >= 0.0:
					var pawl := 0.64 + 0.32 * sin(tooth * 1.72 + 0.5)
					var ring := sin(TAU * 2270.0 * hit) + 0.48 * sin(TAU * 3494.0 * hit)
					value = pawl * (ring * exp(-hit * 1400.0) * 0.43
						+ (raw - treble) * exp(-hit * 2700.0) * 0.73)
			"drive":
				var link := fposmod(t, 1.0 / cadence)
				var stride := 0.55 + 0.45 * sin(TAU * 1.7 * t)
				value = (0.7 * (treble - mid) + 0.3 * sin(TAU * 920.0 * link)) * exp(-link * 360.0)
				value *= 0.52 + stride * 0.48
				value += bass * 0.48 + pebble * 0.095
			"dirt":
				value = bass * 0.68 + (mid - bass) * (0.72 + stroke * 0.55)
				value += (treble - mid) * pebble * 1.2 + pebble * 0.26
			"grass":
				value = bass * 0.43 + (treble - mid) * (0.28 + stroke * 1.14) + bass * pebble * 0.7
			"boards":
				# Each joint excites two short deck resonances.
				var joint := fposmod(t, 0.123)
				var knock := sin(TAU * 118.0 * joint) + 0.45 * sin(TAU * 271.0 * joint)
				value = bass * 0.9 + (mid - bass) * 0.23 + knock * exp(-56.0 * joint) * (0.13 + stroke * 0.18)
			"rubber":
				var tread := sin(TAU * 176.0 * t + gust * 4.0)
				value = bass * 1.1 + (mid - bass) * 0.26 + tread * (0.021 + bass * 0.28)
			"sand":
				value = bass * 0.52 + (mid - bass) * 0.46 + (raw - mid) * (0.08 + 0.24 * absf(pebble))
			"spray":
				value = (treble - mid) * (0.4 + 0.6 * stroke) + (raw - treble) * absf(pebble) * 0.72
			"fork":
				var puff := (mid - bass) * 0.78 + treble * 0.21
				value = puff * exp(-16.0 * t) + (mid - bass) * 0.28 * exp(-23.0 * absf(t - 0.105))
			"slap":
				for delay in [0.0, 0.028, 0.069]:
					var age := t - float(delay)
					if age > 0.0:
						var ring := sin(TAU * 893.0 * age) + 0.42 * sin(TAU * 2340.0 * age)
						value += (0.31 * ring + raw * 0.52) * exp(-age * 125.0 - t * 15.0)
			"scrub":
				var ripple := 0.65 + 0.35 * sin(TAU * (11.0 * t + gust * 0.44))
				value = (bass * 0.72 + (treble - bass) * 0.88 + pebble * 0.42) * ripple
			"rotor":
				var grit := maxf(0.0, sin(TAU * 8.0 * t)) * (0.45 + stroke * 0.44)
				var rub := sin(TAU * (1240.0 * t + gust * 0.022))
				value = grit * (rub * 0.25 + (treble - mid) * 0.82)
			"wind":
				# no built-in buffet: a fixed rhythm here repeats with the loop; RideAudio varies the
				# wind's level and pitch while riding instead
				value = (bass * 1.25 + mid * 0.31 + gust * 3.7) * 0.75
			"bottom_out":
				var body := sin(TAU * (62.0 * t - 34.0 * t * t)) * exp(-17.0 * t)
				var click := sin(TAU * 620.0 * t) * exp(-78.0 * t)
				value = body * 0.66 + click * 0.23 + (mid * 0.73 + pebble * 0.4) * exp(-13.0 * t)
			"crash":
				var second := maxf(t - 0.093, 0.0)
				var third := maxf(t - 0.21, 0.0)
				value = (bass * 2.1 + (treble - bass) * 0.62) * exp(-6.3 * t)
				value += sin(TAU * 82.0 * t) * exp(-31.0 * t) * 0.53
				value += sin(TAU * 192.0 * second) * exp(-23.0 * second) * 0.37
				value += sin(TAU * 136.0 * third) * exp(-39.0 * third) * 0.27
			"body_thud":
				# a body landing on the ground: a dull falling thump, the dirt it hits and a few pebbles
				var thump := sin(TAU * (96.0 * t - 48.0 * t * t)) * exp(-15.0 * t)
				value = thump * 0.85 + bass * 1.5 * exp(-9.0 * t) + (mid - bass) * 0.55 * exp(-24.0 * t)
				value += pebble * 0.45 * exp(-8.0 * t)
			"clank":
				# the bike hitting the ground: tube and rim rings (inharmonic), a rattle, a dirt knock
				value = sin(TAU * 523.0 * t) * exp(-9.0 * t) * 0.42 + sin(TAU * 1307.0 * t) * exp(-14.0 * t) * 0.3
				value += sin(TAU * 2161.0 * t) * exp(-21.0 * t) * 0.22 + sin(TAU * 3433.0 * t) * exp(-30.0 * t) * 0.14
				value += (treble - mid) * exp(-38.0 * t) * 0.7 + bass * exp(-18.0 * t) * 0.8
			"body_slide":
				# a body (or the bike) scraping along dirt and gravel
				value = bass * 0.85 + (mid - bass) * (0.6 + stroke * 0.7) + (treble - mid) * pebble * 0.9 + pebble * 0.35
		if not loop:
			value *= smoothstep(0.0, 0.0025, t) * (1.0 - smoothstep(duration - 0.055, duration, t))
		samples[i] = Vector2(value + stereo_air * 0.42, value - stereo_air * 0.42)

	var channels := 2 if stereo else 1
	var pcm := PackedByteArray()
	pcm.resize(count * 2 * channels)
	for i in count:
		var sample := samples[i]
		if i < seam:
			sample = samples[count + i].lerp(sample, smoothstep(0.0, seam, i))
		for channel in channels:
			pcm.encode_s16((i * channels + channel) * 2, roundi(tanh(sample[channel] * 1.5) * 32500.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = stereo
	wav.mix_rate = RATE
	wav.data = pcm
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = count
	return wav
