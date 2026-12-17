"""Makes web/shader_bank.json: the shaders the browser game builds, for web/shader_bank.js (which keeps the page
from freezing while they're built). Run it after changing a shader, a material, the graphics options or Godot:

    python tools/web_shaders.py <folder of a web export> [--add] [--only <words in the run's name>] [--show]

--add keeps what's in the list already (a run can be redone, or added, on its own); --show opens a window.

Opens the export in Chrome (Playwright, needs `pip install playwright`), from a local server with no internet,
and plays it: the menu and a ride on every map, bad weather, the Workshop, the garage and the whole replay editor.
A stale list isn't dangerous: shaders that aren't in it are just built the old, slow way."""
import functools, http.server, json, os, sys, threading, time

from playwright.sync_api import sync_playwright

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "web", "shader_bank.json")
TOUR = ["--", "--autotest", "user://", "--tour"]
PLAY = [("Enter", 2), ("w", 9), ("b", 5), ("Escape", 2)]      # menu > Ride, pedal, Workshop
def change(menu_row, steps):      # main menu > Change map > that many rows down (up if negative)
    return [("ArrowDown", 0.3)] * menu_row + [("Enter", 1.5)] + [("ArrowDown" if steps > 0 else "ArrowUp", 0.3)] * abs(steps) + [("Enter", 18)]


# name, game arguments, keys (key, seconds held / waited), seconds at most
RUNS = [("menu + ride, map %d" % m, ["--", "--map", str(m)], PLAY, 60) for m in range(4)] + [
    ("rain", ["--", "--map", "0", "--weather", "storm"], PLAY, 60),
    ("snow", ["--", "--map", "3", "--weather", "snow"], PLAY, 60),
    ("night", ["--", "--map", "1", "--time", "22"], PLAY, 60),
    ("realistic", ["--", "--map", "1", "--style", "1"], PLAY, 60),
    ("change maps 1 2 3", ["--", "--map", "1"], change(3, 1) + change(2, 1) + PLAY, 60),      # (some shaders come out different then)
    ("change maps 3 0", ["--", "--map", "3"], change(3, -3) + PLAY, 60),
    ("change maps 2 1", ["--", "--map", "2"], change(3, -1) + PLAY, 60),
    ("garage", TOUR + ["--garage-shot"], [], 30),
    ("urban", TOUR + ["--urban-shot"], [], 40)] + [
    ("replay, map %d" % m, TOUR + ["--replay-stress", "--home", "--map", str(m)], [], 70) for m in range(4)]


SLOW_MS = 400
TIME_JS = """(d) => {
 const gl = window.gl = window.gl || document.getElementById('c').getContext('webgl2'), p = gl.createProgram(), salt = '\\n// ' + Math.random();
 const t0 = performance.now();
 for (const [type, s] of [[gl.VERTEX_SHADER, d.v], [gl.FRAGMENT_SHADER, d.f]]) { const h = gl.createShader(type); gl.shaderSource(h, s + salt); gl.compileShader(h); gl.attachShader(p, h); }
 if (d.t) gl.transformFeedbackVaryings(p, d.t, d.m);
 gl.linkProgram(p); gl.getProgramParameter(p, gl.LINK_STATUS); return performance.now() - t0; }"""


def serve(folder):
    class Handler(http.server.SimpleHTTPRequestHandler):
        args = []

        def log_message(self, *a):
            pass

        def do_GET(self):
            if self.path.split("?")[0] in ("/", "/index.html"):
                t = open(os.path.join(folder, "index.html"), encoding="utf-8").read()
                t = t.replace('"args":[]', '"args":' + json.dumps(Handler.args))
                body = t.encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            super().do_GET()
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Handler, directory=folder))
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    return srv, Handler


def main():
    folder = os.path.abspath(sys.argv[1])
    js = open(os.path.join(HERE, "..", "web", "shader_bank.js"), encoding="utf-8").read()
    srv, handler = serve(folder)
    merged, attrs = {}, None
    if "--add" in sys.argv and os.path.isfile(OUT):
        old = json.load(open(OUT, encoding="utf-8"))
        attrs = old["attrs"]
        text = ["\n".join(old["lines"][i] for i in s) for s in old["sources"]]
        for n, m in enumerate(old["programs"]):
            d = {"v": text[m["v"]], "f": text[m["f"]], "a": m["a"], "t": m["t"], "m": m["m"]}
            merged[json.dumps(d, sort_keys=True)] = {"d": d, "u": [old["uniforms"][i] for i in m["u"]], "b": [old["blocks"][i] for i in m["b"]],
                                                     "n": m["n"], "first": n, "runs": m["r"]}
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else ""
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="chrome", headless="--show" not in sys.argv, args=["--mute-audio", "--window-position=40,40", "--use-angle=d3d11", "--enable-gpu", "--ignore-gpu-blocklist",
            "--disable-backgrounding-occluded-windows", "--disable-renderer-backgrounding"])
        for name, args, keys, limit in [r for r in RUNS if only in r[0]]:
            handler.args = args
            ctx = browser.new_context(viewport={"width": 1280, "height": 720})
            page = ctx.new_page()
            page.route("**/*", lambda r: r.continue_() if "127.0.0.1" in r.request.url or r.request.url.startswith(("blob:", "data:")) else r.abort())
            page.add_init_script(js + """
;window.mtbBank.record = true;
(function () { var g = HTMLCanvasElement.prototype.getContext; HTMLCanvasElement.prototype.getContext = function (k, a) {
 if (k === 'webgl2' && this.id === 'canvas') { window.__attrs = JSON.parse(JSON.stringify(a || {})); } return g.apply(this, arguments); }; })();""")
            done = []
            page.on("console", lambda m: done.append(1) if "WS ALL DONE" in m.text else None)
            t0 = time.time()
            page.goto("http://127.0.0.1:%d/index.html" % srv.server_port)
            seen, calm = -1, 0
            while time.time() - t0 < 150 and calm < 6:            # until the game stands still: nothing new built for 3 s
                page.wait_for_timeout(500)
                n = page.evaluate("() => document.getElementById('status') ? -1 : window.mtbBank.recorded.length")
                calm = calm + 1 if n == seen and n > 0 else 0
                seen = n
            for key, secs in keys:
                page.keyboard.down(key)
                page.wait_for_timeout(int(secs * 1000) if len(key) == 1 and key == "w" else 120)
                page.keyboard.up(key)
                page.wait_for_timeout(int(secs * 1000))
            t1 = time.time()
            while not keys and not done and time.time() - t1 < limit:
                page.wait_for_timeout(500)
            got = page.evaluate("() => window.mtbBank.recorded")
            attrs = attrs or page.evaluate("() => window.__attrs")
            count = {}
            for r in got:
                k = json.dumps(r["d"], sort_keys=True)
                m = merged.setdefault(k, {"d": r["d"], "u": r["u"], "b": r["b"], "n": 0, "first": 1e9, "runs": 0})
                if r["used"]:
                    count[k] = count.get(k, 0) + 1
                    m["first"] = min(m["first"], r["used"])
            for k, n in count.items():
                merged[k]["n"] = max(merged[k]["n"], n)
                merged[k]["runs"] += 1
            print("%-24s %3d built, %3d drawn with  (%d / %d in all, %.0f s)" % (name, len(got), sum(1 for r in got if r["used"]),
                  sum(1 for m in merged.values() if m["n"]), len(merged), time.time() - t0), flush=True)
            page.screenshot(path=os.path.join(folder, "..", "bank_%s.png" % name.replace(" ", "_").replace(",", "").replace("+", "")))
            ctx.close()
        # how long each one really takes, on a page of its own (over 0.4 s: "slow", shader_bank.js treats those apart)
        handler.args = []
        ctx = browser.new_context()
        page = ctx.new_page()
        page.route("**/*", lambda r: r.fulfill(body="<canvas id=c></canvas>", content_type="text/html"))
        page.goto("http://127.0.0.1:%d/time" % srv.server_port)
        for m in merged.values():
            m["ms"] = page.evaluate(TIME_JS, m["d"]) if m["n"] else 0
        browser.close()
    slow = sorted((m["ms"] for m in merged.values() if m["ms"] > SLOW_MS), reverse=True)
    print("slow: " + ", ".join("%d ms" % x for x in slow))

    if sum(1 for m in merged.values() if m["n"]) < 40:
        sys.exit("Too few shaders recorded, the old list stays: did the game start?")

    def index(table, key):
        return table.setdefault(key, len(table))
    lines, sources, uniforms, blocks, programs = {}, {}, {}, {}, []
    for m in sorted(merged.values(), key=lambda m: (-m["runs"], m["first"])):
        d = m["d"]
        src = [index(sources, tuple(index(lines, l) for l in d[s].split("\n"))) for s in ("v", "f")]
        programs.append({"v": src[0], "f": src[1], "a": d["a"], "t": d["t"], "m": d["m"], "n": m["n"], "r": m["runs"], "s": int(m["ms"] > SLOW_MS),
                         "u": [index(uniforms, tuple(u)) for u in m["u"]], "b": [index(blocks, b) for b in m["b"]]})
    data = {"attrs": attrs, "lines": list(lines), "sources": [list(s) for s in sources], "uniforms": [list(u) for u in uniforms],
            "blocks": list(blocks), "programs": programs}
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(data, f, separators=(",", ":"), ensure_ascii=False)
    print("%d shaders, %d drawn with, %d built ahead -> %s (%.0f KB)" % (len(programs), sum(1 for m in programs if m["n"]),
          sum(m["n"] for m in programs), os.path.normpath(OUT), os.path.getsize(OUT) / 1024))


main()
