/* Keeps the browser game from freezing while it builds its shaders.
 *
 * The engine compiles every variant of every material the moment it's made (about 80, over a second each on
 * Windows browsers), waiting for each one: the page was locked up for a minute at the start, and again when
 * something new came on screen. This sits between the engine and WebGL. shader_bank.json (made by
 * tools/web_shaders.py from a real run) lists those shaders and what the engine asks about them, so:
 *   - a listed shader is answered from the list at once, and only built if something is drawn with it;
 *   - the ones known to be drawn are built while the game downloads, without ever waiting on them.
 * A shader that isn't in the list (after a change, or on another setup) just works the old way, and without
 * the list this file does nothing. window.mtbBank.record = true before the engine starts: recording mode. */
(function () {
	'use strict';
	if (!window.WebGL2RenderingContext || window.mtbBank) { return; }      // (there already: web_shaders.py is recording)
	var P = WebGL2RenderingContext.prototype, O = {};
	var LINK = 0x8B82, COMPILE = 0x8B81, UNIFORMS = 0x8B86, BLOCKS = 0x8A36, DONE_KHR = 0x91B1;
	var B = window.mtbBank = { record: false, recorded: [], progress: null, built: 0, late: 0, missed: 0, skipped: 0, log: [] };
	var bank = new Map(), known = new Set(), cur = null;

	function hash(s) {            // cyrb53
		var a = 0xdeadbeef, b = 0x41c6ce57, i, c;
		for (i = 0; i < s.length; i++) { c = s.charCodeAt(i); a = Math.imul(a ^ c, 2654435761); b = Math.imul(b ^ c, 1597334677); }
		a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
		b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
		return (4294967296 * (2097151 & b) + (a >>> 0)).toString(36) + '_' + s.length;
	}
	function key(d) { return hash(d.v) + '|' + hash(d.f) + '|' + JSON.stringify([d.a, d.t, d.m]); }
	Object.getOwnPropertyNames(P).forEach(function (n) { var x = Object.getOwnPropertyDescriptor(P, n); if (typeof x.value === 'function') { O[n] = x.value; } });
	function wrap(name, fn) { P[name] = fn; }

	/* ---- building for real */
	function build(gl, d, p) {
		p = p || O.createProgram.call(gl);
		[[gl.VERTEX_SHADER, d.v], [gl.FRAGMENT_SHADER, d.f]].forEach(function (x) {
			var s = O.createShader.call(gl, x[0]);
			O.shaderSource.call(gl, s, x[1]); O.compileShader.call(gl, s); O.attachShader.call(gl, p, s); O.deleteShader.call(gl, s);
		});
		d.a.forEach(function (x) { O.bindAttribLocation.call(gl, p, x[0], x[1]); });
		if (d.t) { O.transformFeedbackVaryings.call(gl, p, d.t, d.m); }
		O.linkProgram.call(gl, p);
		return p;
	}
	/* a virtual program gets a real one behind it, and everything it was told so far */
	function realize(gl, v) {
		if (v.r) { return v.r; }
		v.r = v.e.ready.pop();
		if (!v.r) { B.late++; B.log.push(v.e.n); v.r = build(gl, v.e.d); }
		v.blocks.forEach(function (binding, i) {
			var at = O.getUniformBlockIndex.call(gl, v.r, v.e.b[i]);
			if (at !== 0xFFFFFFFF) { O.uniformBlockBinding.call(gl, v.r, at, binding); }
		});
		O.useProgram.call(gl, v.r);
		v.q.forEach(function (c) { c[1][0] = real(gl, c[1][0]); O[c[0]].apply(gl, c[1]); });
		v.q = [];
		return v.r;
	}
	function real(gl, l) {
		if (l.at === undefined) { l.at = O.getUniformLocation.call(gl, l.v.r, l.name); }
		return l.at;
	}

	/* ---- shaders: nothing happens until a program is linked */
	wrap('createShader', function (type) { var s = O.createShader.call(this, type); if (s) { s.mtbType = type; } return s; });
	wrap('createProgram', function () { var p = O.createProgram.call(this); if (p) { p.mtb = { sh: [], a: [], t: null, m: 0 }; } return p; });
	wrap('shaderSource', function (s, src) { s.mtbSrc = src; s.mtbKnown = !B.record && known.size > 0 && known.has(hash(src)); if (!s.mtbKnown) { O.shaderSource.call(this, s, src); } });
	wrap('compileShader', function (s) { if (!s.mtbKnown) { O.compileShader.call(this, s); } });
	wrap('getShaderParameter', function (s, q) { return s.mtbKnown && q === COMPILE ? true : O.getShaderParameter.call(this, s, q); });
	wrap('getShaderInfoLog', function (s) { return s.mtbKnown ? '' : O.getShaderInfoLog.call(this, s); });
	wrap('attachShader', function (p, s) { if (p.mtb) { p.mtb.sh.push(s); } else { O.attachShader.call(this, p, s); } });
	wrap('detachShader', function (p, s) { if (p.mtb && !p.mtb.linked) { p.mtb.sh = p.mtb.sh.filter(function (x) { return x !== s; }); } else if (!p.mtbV) { O.detachShader.call(this, p, s); } });
	wrap('bindAttribLocation', function (p, i, n) { if (p.mtb) { p.mtb.a.push([i, n]); } O.bindAttribLocation.call(this, p, i, n); });
	wrap('transformFeedbackVaryings', function (p, v, m) { if (p.mtb) { p.mtb.t = v; p.mtb.m = m; } O.transformFeedbackVaryings.call(this, p, v, m); });
	wrap('linkProgram', function (p) {
		var gl = this, m = p.mtb;
		if (!m || m.linked) { O.linkProgram.call(gl, p); return; }
		var d = { v: '', f: '', a: m.a, t: m.t, m: m.m };
		m.sh.forEach(function (s) { d[s.mtbType === gl.VERTEX_SHADER ? 'v' : 'f'] = s.mtbSrc || ''; });
		var e = !B.record && bank.size ? bank.get(key(d)) : null;
		if (e && !e.bad) {
			p.mtb = null;
			p.mtbV = { e: e, r: null, q: [], blocks: new Map(), locs: {} };
			B.skipped++;
			return;
		}
		m.linked = true;
		m.sh.forEach(function (s) {
			if (s.mtbKnown) { s.mtbKnown = false; O.shaderSource.call(gl, s, s.mtbSrc); O.compileShader.call(gl, s); }
			O.attachShader.call(gl, p, s);
		});
		m.sh = [];
		if (bank.size) { B.missed++; }
		O.linkProgram.call(gl, p);
		if (B.record && O.getProgramParameter.call(gl, p, LINK)) { p.mtbRec = reflect(gl, p, d); B.recorded.push(p.mtbRec); }
	});
	function reflect(gl, p, d) {
		var r = { d: d, u: [], b: [], used: 0 }, i, u;
		for (i = 0; i < O.getProgramParameter.call(gl, p, UNIFORMS); i++) { u = O.getActiveUniform.call(gl, p, i); r.u.push([u.name, u.type, u.size]); }
		for (i = 0; i < O.getProgramParameter.call(gl, p, BLOCKS); i++) { r.b.push(O.getActiveUniformBlockName.call(gl, p, i)); }
		return r;
	}

	/* ---- what the engine asks */
	wrap('getProgramParameter', function (p, q) {
		var v = p && p.mtbV;
		if (!v) { return O.getProgramParameter.call(this, p, q); }
		if (q === LINK) { return true; }
		if (q === UNIFORMS) { return v.e.u.length; }
		if (q === BLOCKS) { return v.e.b.length; }
		return O.getProgramParameter.call(this, hold(this, v), q);
	});
	function hold(gl, v) {        // (an odd question: needs the real one, without changing what's bound)
		var was = cur; realize(gl, v);
		if (was !== v) { O.useProgram.call(gl, was ? was.r : B.bound || null); }
		return v.r;
	}
	wrap('getProgramInfoLog', function (p) { return p.mtbV ? '' : O.getProgramInfoLog.call(this, p); });
	wrap('getActiveUniform', function (p, i) {
		var v = p.mtbV; if (!v) { return O.getActiveUniform.call(this, p, i); }
		var u = v.e.u[i]; return u ? { name: u[0], type: u[1], size: u[2] } : null;
	});
	wrap('getActiveUniformBlockName', function (p, i) { return p.mtbV ? p.mtbV.e.b[i] : O.getActiveUniformBlockName.call(this, p, i); });
	wrap('getActiveAttrib', function (p, i) { return O.getActiveAttrib.call(this, p.mtbV ? hold(this, p.mtbV) : p, i); });
	wrap('getAttribLocation', function (p, n) { return O.getAttribLocation.call(this, p.mtbV ? hold(this, p.mtbV) : p, n); });
	wrap('getUniformLocation', function (p, name) {
		var v = p.mtbV; if (!v) { return O.getUniformLocation.call(this, p, name); }
		if (v.locs[name] === undefined) { v.locs[name] = v.e.names.has(name.replace(/\[\d+\]$/, '')) ? { v: v, name: name, at: undefined } : null; }
		return v.locs[name];
	});
	wrap('getUniformBlockIndex', function (p, name) {
		var v = p.mtbV; if (!v) { return O.getUniformBlockIndex.call(this, p, name); }
		var i = v.e.b.indexOf(name); return i < 0 ? 0xFFFFFFFF : i;
	});
	wrap('uniformBlockBinding', function (p, i, binding) {
		var v = p.mtbV; if (!v) { O.uniformBlockBinding.call(this, p, i, binding); return; }
		v.blocks.set(i, binding);
		if (v.r) { O.uniformBlockBinding.call(this, v.r, O.getUniformBlockIndex.call(this, v.r, v.e.b[i]), binding); }
	});
	wrap('useProgram', function (p) {
		var v = p && p.mtbV;
		cur = v || null;
		if (B.record) { B.using = p && p.mtbRec; }
		if (!v) { B.bound = p; O.useProgram.call(this, p); } else if (v.r) { O.useProgram.call(this, v.r); }
	});
	wrap('deleteProgram', function (p) {
		var v = p && p.mtbV;
		if (v && v.r) {           // the next map asks for the same ones: keep a few built
			if (cur === v) { cur = null; }
			if (v.e.ready.length < 3) { v.e.ready.push(v.r); } else { O.deleteProgram.call(this, v.r); }
			v.r = null; v.locs = {};
		}
		O.deleteProgram.call(this, p);
	});
	Object.getOwnPropertyNames(P).filter(function (n) { return /^uniform(Matrix)?\d/.test(n); }).forEach(function (n) {
		wrap(n, function (l) {
			if (!l || !l.v) { O[n].apply(this, arguments); return; }
			if (l.v.r) { arguments[0] = real(this, l); O[n].apply(this, arguments); return; }
			var a = Array.prototype.slice.call(arguments), k = n.indexOf('Matrix') > 0 ? 2 : 1;
			if (ArrayBuffer.isView(a[k])) {            // the engine's memory moves on: keep a copy
				var from = a[k + 1] || 0;
				a[k] = a[k + 2] ? a[k].slice(from, from + a[k + 2]) : a[k].slice(from);
				a.length = k + 1;
			}
			l.v.q.push([n, a]);
		});
	});
	['drawArrays', 'drawElements', 'drawArraysInstanced', 'drawElementsInstanced', 'drawRangeElements', 'beginTransformFeedback'].forEach(function (n) {
		wrap(n, function () {
			if (cur && !cur.r) { realize(this, cur); }
			if (B.record && B.using) { B.using.used = B.using.used || ++B.order; }
			O[n].apply(this, arguments);
		});
	});
	B.order = 0;

	/* ---- before the game starts: build what it will draw with, never waiting on the graphics card */
	function wait(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
	async function prepare() {
		var j;
		try {
			var r = await fetch('shader_bank.json');
			if (!r.ok) { return; }
			j = await r.json();
		} catch (e) { return; }
		while (document.readyState === 'loading') { await wait(10); }
		var canvas = document.getElementById('canvas');
		var gl = canvas && canvas.getContext('webgl2', j.attrs);      // the engine asks again and gets this one
		if (!gl) { return; }
		var text = function (l) { return l.map(function (i) { return j.lines[i]; }).join('\n'); };
		var src = j.sources.map(text), todo = [];
		j.programs.forEach(function (x, n) {
			var d = { v: src[x.v], f: src[x.f], a: x.a, t: x.t, m: x.m };
			var e = { n: n, d: d, u: x.u.map(function (i) { return j.uniforms[i]; }), b: x.b.map(function (i) { return j.blocks[i]; }), ready: [], bad: false };
			e.names = new Set(e.u.map(function (u) { return u[0].replace(/\[0\]$/, ''); }));
			bank.set(key(d), e);
			e.slow = !!x.s;
			for (var k = 0; k < x.n; k++) { todo.push(e); }
		});
		src.forEach(function (s) { known.add(hash(s)); });
		var ext = gl.getExtension('KHR_parallel_shader_compile'), total = todo.length;
		B.progress = [0, total];
		var finish = function (e, p) {
			if (O.getProgramParameter.call(gl, p, LINK)) { e.ready.push(p); B.built++; } else { e.bad = true; }
			B.progress[0]++;
		};
		if (ext) {
			var open = [];
			for (var i = 0; i < todo.length; i++) { open.push([todo[i], build(gl, todo[i].d)]); if (i % 4 === 3) { await wait(0); } }
			while (open.length) {
				open = open.filter(function (x) {
					if (!O.getProgramParameter.call(gl, x[1], DONE_KHR)) { return true; }
					finish(x[0], x[1]); return false;
				});
				if (open.length) { await wait(30); }
			}
		} else {
			// Firefox can't say whether one is done without waiting for it. Most take under 0.1 s: wait, with a pause in
			// between. The slow ones (the ground, over a second) go last, behind fences: those come in late but don't block.
			var quick = todo.filter(function (e) { return !e.slow; }), slow = todo.filter(function (e) { return e.slow; });
			for (var q = 0; q < quick.length; q++) { finish(quick[q], build(gl, quick[q].d)); await wait(0); }
			slow = slow.map(function (e) { var p = build(gl, e.d), s = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0); gl.flush(); return [e, p, s]; });
			for (var z = 0; z < slow.length; z++) {
				while (gl.getSyncParameter(slow[z][2], gl.SYNC_STATUS) !== gl.SIGNALED && !gl.isContextLost()) { await wait(15); }
				gl.deleteSync(slow[z][2]); B.progress[0]++;
			}
			B.progress[0] -= slow.length;
			slow.forEach(function (x) { finish(x[0], x[1]); });
		}
	}
	var ready = null;
	B.start = function () { ready = ready || prepare().catch(function (e) { console.warn('shader bank: ' + e); }); return ready; };
	if (!/[?&]nobank\b/.test(location.search)) {
		['instantiate', 'instantiateStreaming'].forEach(function (n) {
			var f = WebAssembly[n];
			if (f) { WebAssembly[n] = function () { var t = this, a = arguments; return (B.record ? Promise.resolve() : B.start()).then(function () { return f.apply(t, a); }); }; }
		});
		setTimeout(function () { if (!B.record) { B.start(); } }, 0);
	}
})();
