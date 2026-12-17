class_name WebVideo
extends RefCounted
## Replay videos in the browser: the game canvas and the game's sound (through the tap that export_presets.cfg
## html/head_include puts on every connection to the speakers) into a downloaded file, in the formats this
## browser can make. The browser's own recorder (MediaRecorder) where it has the format; else its encoders
## (WebCodecs) and an .mp4 written here, which is how Firefox gets H.264 and VP9.
##
## probe() early; formats() once it's answered; prepare() then state() until "ready"; start(); grab() after every
## drawn frame; stop(). state() "error": error().

const JS := r"""
window.mtbRec = window.mtbRec || (function () {
	var R = { state: 'idle', ext: '', error: '', audio: false, formats: null, cancelled: false, dropped: 0, frames: 0 };
	// id, what it's called, bits per pixel and frame, the browser's own recorder, else its encoder (into an MP4 we write)
	var ALL = [
		['h264', 'MP4 (H.264) · plays everywhere', 0.2, ['video/mp4;codecs=avc1.640028,mp4a.40.2', 'video/mp4;codecs=avc1.42E01E,mp4a.40.2', 'video/mp4;codecs=avc1,mp4a.40.2'], 'avc1.640028'],
		['hevc', 'MP4 (H.265) · smaller', 0.12, ['video/mp4;codecs=hvc1.1.6.L123.00,mp4a.40.2'], ''],
		['av1', 'MP4 (AV1) · smallest, needs a fast computer', 0.1, ['video/mp4;codecs=av01.0.08M.08,mp4a.40.2', 'video/mp4;codecs=av01.0.08M.08,opus'], ''],      // (Firefox's own can't keep up: 9 frames a second)
		['vp9', 'VP9 · small', 0.12, ['video/webm;codecs=vp9,opus'], 'vp09.00.41.08'],
		['vp8', 'WebM (VP8)', 0.2, ['video/webm;codecs=vp8,opus', 'video/webm'], '']
	];
	var job = null;
	function size() {                  // even, and no bigger than about 1080p for the encoders that run on the processor
		var c = document.getElementById('canvas'), k = Math.min(1, Math.sqrt(1920 * 1080 / Math.max(1, c.width * c.height)));
		return [Math.max(2, Math.round(c.width * k / 2) * 2), Math.max(2, Math.round(c.height * k / 2) * 2)];
	}
	function videoConfig(f, fps, s) {
		var c = { codec: f[4], width: s[0], height: s[1], framerate: fps, latencyMode: 'realtime', bitrateMode: 'variable',
			bitrate: Math.round(Math.max(3e6, Math.min(20e6, s[0] * s[1] * fps * f[2]))) };
		if (f[0] === 'h264') { c.avc = { format: 'avc' }; }
		return c;
	}
	R.probe = async function () {
		if (R.formats) { return; }
		var out = [];
		for (var i = 0; i < ALL.length; i++) {
			var f = ALL[i], own = window.MediaRecorder ? f[3].find(function (t) { return MediaRecorder.isTypeSupported(t); }) : '';
			if (own) { out.push({ id: f[0], label: f[1], type: own }); continue; }
			if (!f[4] || !window.VideoEncoder || !window.VideoFrame) { continue; }
			try { if ((await VideoEncoder.isConfigSupported(videoConfig(f, 30, size()))).supported) { out.push({ id: f[0], label: f[1], type: '' }); } } catch (e) {}
		}
		R.formats = out;
	};
	function audioContext() { return (window.__mtbAudioCtxs || []).find(function (c) { return c.__mtbTap && c.state !== 'closed'; }); }
	function save(blob) {
		var a = document.createElement('a');
		a.href = URL.createObjectURL(blob);
		a.download = R.name + '.' + R.ext;
		document.body.appendChild(a); a.click(); a.remove();
		setTimeout(function () { URL.revokeObjectURL(a.href); }, 60000);
	}
	function fail(e) { R.error = String(e && e.message || e); R.state = 'error'; job = null; }

	// Everything slow happens here, before the first frame: state goes 'preparing' -> 'ready' (or 'error').
	R.prepare = async function (id, name, fps) {
		R.state = 'preparing'; R.error = ''; R.audio = false; R.cancelled = false; R.dropped = 0; R.frames = 0; R.name = name;
		try {
			await R.probe();
			var f = R.formats.find(function (x) { return x.id === id; }) || R.formats[0];
			if (!f) { throw new Error('this browser cannot record video'); }
			var spec = ALL.find(function (x) { return x[0] === f.id; });
			if (f.type) { ownRecorder(f, spec, fps); } else { await encoders(spec, fps); }
			R.state = 'ready';
		} catch (e) { fail(e); }
	};

	/* the browser's own recorder */
	function ownRecorder(f, spec, fps) {
		var canvas = document.getElementById('canvas'), stream = canvas.captureStream(fps), ctx = audioContext(), chunks = [];
		if (ctx) {
			if (!ctx.__mtbOut) { ctx.__mtbOut = ctx.createMediaStreamDestination(); ctx.__mtbTap.connect(ctx.__mtbOut); }
			ctx.__mtbOut.stream.getAudioTracks().forEach(function (t) { stream.addTrack(t); R.audio = true; });
		}
		R.ext = f.type.indexOf('mp4') >= 0 ? 'mp4' : 'webm';
		var bits = Math.max(4e6, Math.min(20e6, canvas.width * canvas.height * fps * spec[2]));
		var rec = new MediaRecorder(stream, { mimeType: f.type, videoBitsPerSecond: Math.round(bits), audioBitsPerSecond: 192000 });
		rec.ondataavailable = function (e) { if (e.data && e.data.size) { chunks.push(e.data); } };
		rec.onerror = function (e) { R.error = String(e.error && e.error.message || 'recorder error'); };
		rec.onstop = function () {
			stream.getVideoTracks().forEach(function (t) { t.stop(); });
			if (!R.cancelled && chunks.length) { save(new Blob(chunks, { type: f.type.split(';')[0] })); }
			chunks = []; job = null; R.state = 'idle';
		};
		job = { start: function () { rec.start(1000); }, grab: function () {}, stop: function () { if (rec.state !== 'inactive') { rec.stop(); } else { rec.onstop(); } } };
	}

	/* the browser's encoders, for what its recorder can't make */
	async function encoders(spec, fps) {
		var s = size(), canvas = document.getElementById('canvas'), ctx = audioContext();
		var V = track(), A = track(), on = false, t0 = 0, next = 0, lastKey = -1e9, error = null;
		R.ext = 'mp4';
		var video = new VideoEncoder({ output: function (c, m) { if (m && m.decoderConfig) { V.config = m.decoderConfig; } V.add(c); }, error: function (e) { error = e; } });
		video.configure(videoConfig(spec, fps, s));
		var audio = null, node = null, got = 0, hold = [], held = 0, phase = 0;
		if (ctx && window.AudioEncoder && ctx.audioWorklet) {
			var conf = null, tries = ['mp4a.40.2', 'opus'];
			for (var i = 0; i < tries.length && !conf; i++) {
				var c = { codec: tries[i], sampleRate: 48000, numberOfChannels: 2, bitrate: 192000 };
				try { if ((await AudioEncoder.isConfigSupported(c)).supported) { conf = c; } } catch (e) {}
			}
			if (conf) {
				if (!ctx.__mtbWorklet) {
					var url = URL.createObjectURL(new Blob(["registerProcessor('mtb-tap', class extends AudioWorkletProcessor { process(i) { const a = i[0]; if (a && a.length) { this.port.postMessage([a[0].slice(), (a[1] || a[0]).slice()]); } else { this.port.postMessage(0); } return true; } });"], { type: 'text/javascript' }));
					await ctx.audioWorklet.addModule(url); ctx.__mtbWorklet = true;
				}
				audio = new AudioEncoder({ output: function (c, m) { if (m && m.decoderConfig) { A.config = m.decoderConfig; } A.add(c); }, error: function (e) { error = e; } });
				audio.configure(conf); A.codec = conf.codec;
				node = new AudioWorkletNode(ctx, 'mtb-tap', { numberOfInputs: 1, numberOfOutputs: 0, channelCount: 2, channelCountMode: 'explicit' });
				var step = ctx.sampleRate / 48000;
				node.port.onmessage = function (e) {
					if (!on || error) { return; }
					var l = e.data ? e.data[0] : new Float32Array(128), r = e.data ? e.data[1] : l, n = 0, out = new Float32Array(2 * Math.ceil(l.length / step + 2));
					for (; phase < l.length; phase += step) { out[2 * n] = l[phase | 0]; out[2 * n + 1] = r[phase | 0]; n++; }
					phase -= l.length;
					hold.push(out.subarray(0, 2 * n)); held += n;
					if (held >= 960) {
						var all = new Float32Array(held * 2), at = 0;
						hold.forEach(function (h) { all.set(h, at); at += h.length; });
						var d = new AudioData({ format: 'f32', sampleRate: 48000, numberOfFrames: held, numberOfChannels: 2, timestamp: Math.round(got / 48000 * 1e6), data: all });
						audio.encode(d); d.close(); got += held; held = 0; hold = [];
					}
				};
				ctx.__mtbTap.connect(node); R.audio = true;
			}
		}
		job = {
			start: function () { t0 = performance.now(); next = 0; on = true; },
			// right after the game has drawn a frame (the canvas is only readable then)
			grab: function () {
				if (!on) { return; }
				if (error) { on = false; done(); fail(error); return; }
				var t = performance.now() - t0;
				if (t < next - 4) { return; }
				next = Math.max(next + 1000 / fps, t - 1000 / fps);
				if (video.encodeQueueSize > 8) { R.dropped++; return; }       // can't keep up: skip a frame rather than pile them up
				var fr = new VideoFrame(canvas, { timestamp: Math.round(t * 1000) }), key = t - lastKey >= 2000;
				if (key) { lastKey = t; }
				video.encode(fr, { keyFrame: key }); fr.close(); R.frames++;
			},
			stop: async function () {
				on = false;
				try {
					if (!R.cancelled) {
						await video.flush(); if (audio) { await audio.flush(); }
						if (error) { throw error; }
						if (V.list.length) { save(mp4(V, A, s, (performance.now() - t0) * 1000, spec)); }
					}
					done(); R.state = 'idle'; job = null;
				} catch (e) { done(); fail(e); }
			}
		};
		function done() {
			if (node) { try { ctx.__mtbTap.disconnect(node); } catch (e) {} node.port.onmessage = null; node = null; }
			[video, audio].forEach(function (x) { if (x && x.state !== 'closed') { x.close(); } });
		}
	}
	// encoded pieces; moved out of the page's memory (into Blobs) every few MB
	function track() {
		var T = { list: [], parts: [], loose: [], bytes: 0, config: null };
		T.add = function (c) {
			var b = new Uint8Array(c.byteLength); c.copyTo(b);
			T.list.push([c.timestamp, b.length, c.type === 'key']); T.loose.push(b); T.bytes += b.length;
			if (T.bytes > 4e6) { T.seal(); }
		};
		T.seal = function () { if (T.loose.length) { T.parts.push(new Blob(T.loose)); } T.loose = []; T.bytes = 0; };
		T.total = function () { return T.list.reduce(function (a, x) { return a + x[1]; }, 0); };
		return T;
	}

	/* an .mp4 around them */
	function u8(v) { return [v & 255]; }
	function u16(v) { return [v >> 8 & 255, v & 255]; }
	function u32(v) { v = Math.round(v); return [Math.floor(v / 16777216) & 255, v >> 16 & 255, v >> 8 & 255, v & 255]; }
	function txt(s) { return Array.from(s).map(function (c) { return c.charCodeAt(0); }); }
	function join(list) {
		var n = list.reduce(function (a, x) { return a + x.length; }, 0), o = new Uint8Array(n), at = 0;
		list.forEach(function (x) { o.set(x, at); at += x.length; });
		return o;
	}
	function box(type) { var body = join(Array.prototype.slice.call(arguments, 1)); return join([u32(body.length + 8), txt(type), body]); }
	function table(rows, width) { var o = new Uint8Array(rows.length * 4 * width), d = new DataView(o.buffer), i = 0; rows.forEach(function (r) { (width === 1 ? [r] : r).forEach(function (v) { d.setUint32(4 * i++, v); }); }); return o; }
	function bytes(x) { return !x ? new Uint8Array(0) : x instanceof ArrayBuffer ? new Uint8Array(x) : new Uint8Array(x.buffer, x.byteOffset, x.byteLength); }
	function mp4(V, A, s, endUs, spec) {
		V.seal(); A.seal();
		var VT = 90000, AT = 48000, head = box('ftyp', txt('isom'), u32(512), txt('isomiso2mp41')), vBytes = V.total(), aBytes = A.total();
		var big = vBytes + aBytes + 16 > 4294967295, mdat = big ? join([u32(1), txt('mdat'), u32((vBytes + aBytes + 16) / 4294967296 | 0), u32((vBytes + aBytes + 16) % 4294967296)]) : join([u32(vBytes + aBytes + 8), txt('mdat')]);
		var z = function (n) { return new Uint8Array(n); }, matrix = join([u32(65536), z(12), u32(65536), z(12), u32(1073741824)]);
		function runs(list) { var o = []; list.forEach(function (v) { var l = o[o.length - 1]; if (l && l[1] === v) { l[0]++; } else { o.push([1, v]); } }); return o; }
		function trak(T, id, scale, entry, video) {
			// encoders may send frames out of order (each with the time it's shown): decode times are the same ones in
			// order, plus how much later each is shown (ctts, all pushed back so none is negative; the edit list undoes it)
			var shown = T.list.map(function (x) { return Math.round(x[0] * scale / 1e6); }), times = shown.slice().sort(function (a, b) { return a - b; });
			var back = shown.reduce(function (m, t, i) { return Math.max(m, times[i] - t); }, 0), later = runs(shown.map(function (t, i) { return t - times[i] + back; }));
			var first = times[0] || 0, end = Math.max(Math.round(endUs * scale / 1e6), times[times.length - 1] + 1);
			var d = times.map(function (t, i) { return i + 1 < times.length ? Math.max(0, times[i + 1] - t) : video ? Math.min(end - t, scale / 10) : 960; });
			var total = d.reduce(function (a, b) { return a + b; }, 0), keys = [], offs = [], at = head.length + mdat.length + (video ? 0 : vBytes);
			T.list.forEach(function (x, i) { if (x[2]) { keys.push(i + 1); } offs.push(at); at += x[1]; });
			var wide = at > 4294967295, st = runs(d), ms = Math.round(total / scale * 1000);
			var co = wide ? box('co64', u32(0), u32(offs.length), table(offs.map(function (o) { return [Math.floor(o / 4294967296), o % 4294967296]; }), 2)) : box('stco', u32(0), u32(offs.length), table(offs, 1));
			var stbl = [box('stsd', u32(0), u32(1), entry), box('stts', u32(0), u32(st.length), table(st, 2)), box('stsc', u32(0), u32(1), table([[1, 1, 1]], 3)),
				box('stsz', u32(0), u32(0), u32(T.list.length), table(T.list.map(function (x) { return x[1]; }), 1)), co];
			if (back > 0) { stbl.push(box('ctts', u32(0), u32(later.length), table(later, 2))); }
			if (video) { stbl.push(box('stss', u32(0), u32(keys.length), table(keys, 1))); }
			var lead = Math.round(first / scale * 1000);
			return { ms: ms + lead, box: box('trak',
				box('tkhd', [0, 0, 0, 3], z(8), u32(id), z(4), u32(ms + lead), z(8), u16(0), u16(0), u16(video ? 0 : 256), u16(0), matrix, u32(video ? s[0] * 65536 : 0), u32(video ? s[1] * 65536 : 0)),
				box('edts', lead > 0 ? box('elst', u32(0), u32(2), u32(lead), [255, 255, 255, 255], u32(65536), u32(ms), u32(back), u32(65536)) : box('elst', u32(0), u32(1), u32(ms), u32(back), u32(65536))),
				box('mdia', box('mdhd', u32(0), z(8), u32(scale), u32(total), u16(0x55c4), u16(0)),
					box('hdlr', u32(0), z(4), txt(video ? 'vide' : 'soun'), z(12), txt('Loam\0')),
					box('minf', video ? box('vmhd', [0, 0, 0, 1], z(8)) : box('smhd', u32(0), z(4)), box('dinf', box('dref', u32(0), u32(1), box('url ', [0, 0, 0, 1]))), box.apply(null, ['stbl'].concat(stbl))))) };
		}
		var desc = bytes(V.config && V.config.description), codec = (V.config && V.config.codec || spec[4]).split('.'), name, extra;
		if (spec[0] === 'h264') { name = 'avc1'; extra = box('avcC', desc); }
		else { name = 'vp09'; extra = box('vpcC', [1, 0, 0, 0], u8(+codec[1] || 0), u8(+codec[2] || 41), u8((+codec[3] || 8) << 4 | 2), u8(1), u8(1), u8(1), u16(0)); }
		var cs = V.config && V.config.colorSpace, colour = box('colr', txt('nclx'), u16(1), u16(1), u16(cs && /470|170/.test(cs.matrix || '') ? 6 : 1), u8(cs && cs.fullRange ? 128 : 0));
		var ve = box(name, z(6), u16(1), z(16), u16(s[0]), u16(s[1]), u32(0x480000), u32(0x480000), z(4), u16(1), z(32), u16(24), u16(65535), extra, colour);
		var tracks = [trak(V, 1, VT, ve, true)];
		if (A.list.length) {
			var ad = bytes(A.config && A.config.description), ae;
			if (A.codec === 'opus') {
				var skip = ad.length >= 12 ? ad[10] | ad[11] << 8 : 312;
				ae = box('Opus', z(6), u16(1), z(8), u16(2), u16(16), z(4), u32(48000 * 65536), box('dOps', u8(0), u8(2), u16(skip), u32(48000), u16(0), u8(0)));
			} else {
				ae = box('mp4a', z(6), u16(1), z(8), u16(2), u16(16), z(4), u32(48000 * 65536), box('esds', u32(0), [3, 23 + ad.length, 0, 1, 0, 4, 15 + ad.length, 64, 21, 0, 0, 0], u32(192000), u32(192000), [5, ad.length], ad, [6, 1, 2]));
			}
			tracks.push(trak(A, 2, AT, ae, false));
		}
		var long = Math.max.apply(null, tracks.map(function (t) { return t.ms; }));
		var moov = box.apply(null, ['moov', box('mvhd', u32(0), z(8), u32(1000), u32(long), u32(65536), u16(256), z(10), matrix, z(24), u32(3))].concat(tracks.map(function (t) { return t.box; })));
		return new Blob([head, mdat].concat(V.parts, A.parts, [moov]), { type: 'video/mp4' });
	}

	R.start = function () { try { job.start(); R.state = 'recording'; } catch (e) { fail(e); } return R.state; };
	R.grab = function () { if (job && R.state === 'recording') { try { job.grab(); } catch (e) { fail(e); } } return R.state; };
	R.stop = function (cancel) { R.cancelled = !!cancel; if (job) { R.state = 'finishing'; job.stop(); } };
	return R;
})();
"""


static func _eval(code: String) -> Variant:
	return JavaScriptBridge.eval(code, true)


static func probe() -> void:
	_eval(JS)
	_eval("void window.mtbRec.probe()")


## [{id, label}] best first; empty while the browser is still answering.
static func formats() -> Array:
	var got: Variant = JSON.parse_string(str(_eval("JSON.stringify(window.mtbRec && window.mtbRec.formats || [])")))
	return got if got is Array else []


static func prepare(id: String, file_name: String, fps: int) -> void:
	_eval(JS)
	_eval("void window.mtbRec.prepare(%s, %s, %d)" % [JSON.stringify(id), JSON.stringify(file_name), fps])


static func state() -> String:
	return str(_eval("window.mtbRec.state"))


static func start() -> String:
	return str(_eval("window.mtbRec.start()"))


static func grab() -> String:
	return str(_eval("window.mtbRec.grab()"))


static func stop(cancel: bool) -> void:
	_eval("window.mtbRec.stop(%s)" % ("true" if cancel else "false"))


static func error() -> String:
	return str(_eval("window.mtbRec.error"))


static func extension() -> String:
	return str(_eval("window.mtbRec.ext"))


## How much of the last video was skipped because the computer couldn't encode fast enough (0..1).
static func skipped() -> float:
	return float(_eval("window.mtbRec.dropped / Math.max(1, window.mtbRec.dropped + window.mtbRec.frames)"))


static func has_sound() -> bool:
	return bool(_eval("window.mtbRec.audio"))
