#!/usr/bin/env python3
"""Tiny file share for files.schoolcalender.org.

Drop a file on the page, get a link. Uploading, listing and deleting need the upload key
(kept in <data>/key, made on first start); anyone with a link can download.

  python3 fileshare.py --port 8081 --data /opt/fileshare

Files live in <data>/files/<id>/<name>. Links are https://files.../<id>/<name>.
Python 3.8+, standard library only (the VPS runs 3.8).
"""
import argparse, hmac, html, json, mimetypes, os, re, secrets, shutil, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MAX_BYTES = 2 * 1024 ** 3          # one file
KEEP_FREE = 1 * 1024 ** 3          # never fill the disk past this
CHUNK = 1 << 20
ID_RE = re.compile(r"^[A-Za-z0-9_-]{6,16}$")

DATA = ""
KEY = ""


def safe_name(name: str) -> str:
    name = os.path.basename(name.replace("\\", "/")).strip()
    name = re.sub(r"[\x00-\x1f/]", "", name)
    name = name.lstrip(".") or "file"
    return name[:150]


def files_dir() -> str:
    return os.path.join(DATA, "files")


def entry(fid: str) -> dict:
    d = os.path.join(files_dir(), fid)
    names = [n for n in os.listdir(d) if not n.startswith(".")] if os.path.isdir(d) else []
    if not names:
        return {}
    p = os.path.join(d, names[0])
    st = os.stat(p)
    return {"id": fid, "name": names[0], "size": st.st_size, "time": int(st.st_mtime),
            "url": "/%s/%s" % (fid, urllib.parse.quote(names[0]))}


PAGE = """<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>files</title>
<style>
 :root{--bg:#141210;--panel:#1e1b18;--ink:#efe6d8;--dim:#9a8f80;--clay:#d9773a;--line:#3a342e}
 *{box-sizing:border-box} body{margin:0;background:var(--bg);color:var(--ink);font:15px/1.5 ui-monospace,Menlo,Consolas,monospace}
 main{max-width:720px;margin:0 auto;padding:48px 20px}
 h1{font:700 34px/1 system-ui,sans-serif;margin:0 0 6px} .sub{color:var(--dim);margin:0 0 28px}
 #drop{border:2px dashed var(--line);border-radius:10px;padding:56px 20px;text-align:center;cursor:pointer;background:var(--panel)}
 #drop.over{border-color:var(--clay)} #drop b{color:var(--clay)}
 .row{display:flex;gap:10px;align-items:center;padding:10px 0;border-bottom:1px solid var(--line)}
 .row .n{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap} .row .s{color:var(--dim);font-size:13px}
 a{color:var(--ink)} button{font:inherit;background:#2b2621;color:var(--ink);border:0;border-radius:6px;padding:6px 12px;cursor:pointer}
 button:hover{background:#3a332c} button.del{color:var(--dim)}
 .bar{height:10px;background:var(--line);border-radius:5px;flex:1} .bar i{display:block;height:100%;background:var(--clay);width:0;border-radius:5px;transition:width .2s}
 #drop.busy{border-style:solid;border-color:var(--clay);cursor:default} #drop .big{font:700 28px/1.2 system-ui,sans-serif;margin:6px 0}
 #drop .bar{margin:14px auto 8px;max-width:420px} #drop.done{border-color:#6fae5a} #drop.done .big{color:#8fd07a}
 .up{background:var(--panel);border-radius:8px;padding:10px 12px;margin-top:10px;border:0}
 #key{display:none;margin:0 0 20px;gap:8px} #key input{flex:1;font:inherit;background:var(--panel);color:var(--ink);border:1px solid var(--line);border-radius:6px;padding:8px}
 h2{font:600 13px/1 ui-monospace,monospace;color:var(--clay);letter-spacing:.08em;margin:36px 0 4px}
 .empty{color:var(--dim)}
</style></head><body><main>
<h1>files</h1><p class="sub">Drop a file, get a link. Anyone with the link can download it.</p>
<div id="key" class="row"><input id="k" type="password" placeholder="Upload key"><button id="ks">Save</button></div>
<div id="drop"></div>
<input id="pick" type="file" multiple hidden>
<div id="up"></div>
<h2>YOUR FILES</h2><div id="list"><p class="empty">Enter the upload key to see them.</p></div>
</main><script>
const $=s=>document.querySelector(s);
let key=localStorage.getItem("fkey")||"";
const fmt=b=>b<1024?b+" B":b<1048576?(b/1024).toFixed(0)+" KB":b<1073741824?(b/1048576).toFixed(1)+" MB":(b/1073741824).toFixed(2)+" GB";
const full=u=>location.origin+u;
const IDLE='<b>Drop files here</b> or click to pick<br><span style="color:var(--dim)">up to 2 GB each · paste works too</span>';
let queue=[],busy=0,doneT=0;
const drop=$("#drop");drop.innerHTML=IDLE;
function dropShow(html,cls){drop.className=cls||"";drop.innerHTML=html}
function idle(){if(!busy){dropShow(IDLE);document.title="files"}}
const speed=b=>fmt(Math.round(b))+"/s";
const eta=s=>s<60?Math.ceil(s)+" s":Math.floor(s/60)+" min "+Math.round(s%60)+" s";
function askKey(msg){$("#key").style.display="flex";$("#k").placeholder=msg||"Upload key";$("#k").focus()}
$("#ks").onclick=()=>{key=$("#k").value.trim();localStorage.setItem("fkey",key);$("#key").style.display="none";load();
 const q=queue;queue=[];if(!busy)idle();q.forEach(upload)};
$("#k").onkeydown=e=>{if(e.key==="Enter")$("#ks").click()};
function copy(u,b){navigator.clipboard.writeText(full(u));b.textContent="Copied";setTimeout(()=>b.textContent="Copy link",1200)}
function row(f){const d=document.createElement("div");d.className="row";
 d.innerHTML='<a class="n" target="_blank"></a><span class="s"></span><button>Copy link</button><button class="del">Delete</button>';
 d.querySelector("a").textContent=f.name;d.querySelector("a").href=f.url;
 d.querySelector(".s").textContent=fmt(f.size);
 d.querySelector("button").onclick=e=>copy(f.url,e.target);
 d.querySelector(".del").onclick=async()=>{if(!confirm("Delete "+f.name+"?"))return;
  await fetch("/api/delete",{method:"POST",headers:{"X-Key":key,"Content-Type":"application/json"},body:JSON.stringify({id:f.id})});load()};
 return d}
async function load(){if(!key){askKey();return}
 const r=await fetch("/api/list",{headers:{"X-Key":key}});
 if(r.status===403){key="";askKey("Wrong key, try again");return}
 const fs=await r.json(),l=$("#list");l.innerHTML="";
 if(!fs.length)l.innerHTML='<p class="empty">Nothing yet.</p>';fs.forEach(f=>l.appendChild(row(f)))}
function upload(file){if(!key){queue.push(file);askKey();
  dropShow('<div class="big">Enter the upload key</div>'+queue.length+' file'+(queue.length>1?'s':'')+' waiting: '+esc(queue.map(f=>f.name).join(", "))+'<br><span style="color:var(--dim)">They start as soon as you press Save</span>',"busy");return}
 busy++;
 const d=document.createElement("div");d.className="row up";
 d.innerHTML='<span class="n"></span><div class="bar"><i></i></div><span class="s">waiting</span>';
 d.querySelector(".n").textContent=file.name;$("#up").prepend(d);
 const t0=performance.now();
 const show=(p,line)=>{d.querySelector("i").style.width=p+"%";d.querySelector(".s").textContent=p+"%";
  if(busy===1){dropShow('<div>Uploading</div><div class="big">'+esc(file.name)+'</div><div class="bar"><i style="width:'+p+'%"></i></div><div>'+line+'</div>',"busy");document.title=p+"% · files"}
  else{dropShow('<div class="big">Uploading '+busy+' files</div><div>'+esc(file.name)+': '+line+'</div><span style="color:var(--dim)">drop more any time</span>',"busy");document.title=busy+" uploading · files"}};
 show(0,"starting… · "+fmt(file.size));
 const x=new XMLHttpRequest();x.open("POST","/upload");
 x.setRequestHeader("X-Key",key);x.setRequestHeader("X-Name",encodeURIComponent(file.name));
 x.upload.onprogress=e=>{if(!e.lengthComputable)return;const p=Math.floor(e.loaded/e.total*100),sec=(performance.now()-t0)/1000,v=e.loaded/Math.max(sec,0.1);
  show(p,p>=100?"finishing…":fmt(e.loaded)+" of "+fmt(e.total)+" · "+speed(v)+" · "+eta((e.total-e.loaded)/Math.max(v,1))+" left")};
 const end=()=>{busy--;clearTimeout(doneT)};
 x.onload=()=>{end();if(x.status===403){d.remove();key="";localStorage.removeItem("fkey");upload(file);askKey("Wrong key, try again");return}
  if(x.status!==200){d.querySelector(".s").textContent="failed";dropShow('<div class="big">Upload failed</div>'+esc(file.name)+': '+esc(x.responseText||("error "+x.status)),"busy");doneT=setTimeout(idle,6000);return}
  const f=JSON.parse(x.responseText);d.replaceWith(row(f));
  const copied=navigator.clipboard?navigator.clipboard.writeText(full(f.url)).then(()=>1,()=>0):Promise.resolve(0);
  copied.then(ok=>{if(busy)return;dropShow('<div class="big">Done</div>'+esc(f.name)+(ok?' · link copied':'')+'<br><span style="color:var(--dim)">drop another file</span>',"done");document.title="Done · files";doneT=setTimeout(idle,5000)});
  load()};
 x.onerror=()=>{end();d.querySelector(".s").textContent="failed";dropShow('<div class="big">Upload failed</div>'+esc(file.name)+': connection lost',"busy");doneT=setTimeout(idle,6000)};
 x.send(file)}
const esc=t=>t.replace(/[&<>"]/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));
window.onbeforeunload=()=>busy?"Uploads are still running":undefined;
drop.onclick=()=>{if(!busy)$("#pick").click()};
$("#pick").onchange=e=>{[...e.target.files].forEach(upload);e.target.value=""};
document.ondragover=e=>{e.preventDefault();drop.classList.add("over")};document.ondragleave=e=>{if(!e.relatedTarget)drop.classList.remove("over")};
document.ondrop=e=>{e.preventDefault();drop.classList.remove("over");[...e.dataTransfer.files].forEach(upload)};
document.onpaste=e=>[...e.clipboardData.files].forEach(upload);
load();
</script></body></html>
"""


class Handler(BaseHTTPRequestHandler):
    server_version = "files"
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        pass

    def _send(self, code, body=b"", ctype="text/plain; charset=utf-8", extra=None):
        if isinstance(body, str):
            body = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("X-Content-Type-Options", "nosniff")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(body)

    def _json(self, obj, code=200):
        self._send(code, json.dumps(obj), "application/json")

    def _authed(self) -> bool:
        return hmac.compare_digest(self.headers.get("X-Key", ""), KEY)

    def _drain(self):
        n = int(self.headers.get("Content-Length") or 0)
        while n > 0:
            got = self.rfile.read(min(n, CHUNK))
            if not got:
                break
            n -= len(got)

    def do_HEAD(self):
        self.do_GET()

    def do_GET(self):
        path = urllib.parse.urlsplit(self.path).path
        if path == "/":
            return self._send(200, PAGE, "text/html; charset=utf-8", {"Cache-Control": "no-cache"})
        if path == "/api/list":
            if not self._authed():
                return self._json({"error": "key"}, 403)
            out = [entry(f) for f in os.listdir(files_dir())]
            out = sorted([e for e in out if e], key=lambda e: -e["time"])
            return self._json(out)
        parts = path.strip("/").split("/")
        if len(parts) == 2 and ID_RE.match(parts[0]):
            name = urllib.parse.unquote(parts[1])
            p = os.path.join(files_dir(), parts[0], safe_name(name))
            if name == safe_name(name) and os.path.isfile(p):
                return self._file(p, name)
        self._send(404, "Not found")

    def _file(self, p, name):
        size = os.path.getsize(p)
        ctype = mimetypes.guess_type(name)[0] or "application/octet-stream"
        # pictures, video, audio and PDFs open in the browser; anything else (html included) downloads
        inline = ctype.split("/")[0] in ("image", "video", "audio") or ctype == "application/pdf"
        if ctype == "image/svg+xml":
            inline = False
        disp = "%s; filename*=UTF-8''%s" % ("inline" if inline else "attachment", urllib.parse.quote(name))
        start, end = 0, size - 1
        rng = re.match(r"bytes=(\d*)-(\d*)$", self.headers.get("Range", ""))
        code = 200
        if rng and size > 0:
            a, b = rng.groups()
            if a == "":
                start = max(0, size - int(b or 0))
            else:
                start = int(a)
                end = min(size - 1, int(b)) if b else size - 1
            if start > end or start >= size:
                return self._send(416, "", extra={"Content-Range": "bytes */%d" % size})
            code = 206
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(end - start + 1))
        self.send_header("Content-Disposition", disp)
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "sandbox")
        self.send_header("Cache-Control", "public, max-age=86400")
        if code == 206:
            self.send_header("Content-Range", "bytes %d-%d/%d" % (start, end, size))
        self.end_headers()
        if self.command == "HEAD":
            return
        with open(p, "rb") as f:
            f.seek(start)
            left = end - start + 1
            try:
                while left > 0:
                    chunk = f.read(min(CHUNK, left))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    left -= len(chunk)
            except (BrokenPipeError, ConnectionResetError):
                pass

    def do_POST(self):
        path = urllib.parse.urlsplit(self.path).path
        if not self._authed():
            self._drain()
            return self._json({"error": "key"}, 403)
        if path == "/upload":
            return self._upload()
        if path == "/api/delete":
            n = int(self.headers.get("Content-Length") or 0)
            try:
                fid = json.loads(self.rfile.read(min(n, 4096)) or b"{}").get("id", "")
            except ValueError:
                fid = ""
            if not ID_RE.match(str(fid)):
                return self._json({"error": "id"}, 400)
            shutil.rmtree(os.path.join(files_dir(), fid), ignore_errors=True)
            return self._json({"ok": True})
        self._drain()
        self._send(404, "Not found")

    def _upload(self):
        try:
            n = int(self.headers.get("Content-Length") or -1)
        except ValueError:
            n = -1
        if n < 0:
            return self._send(411, "Length required")
        if n > MAX_BYTES:
            self._drain()
            return self._send(413, "Too big (2 GB max)")
        if shutil.disk_usage(DATA).free - n < KEEP_FREE:
            self._drain()
            return self._send(507, "Server is full")
        name = safe_name(urllib.parse.unquote(self.headers.get("X-Name", "file")))
        fid = secrets.token_urlsafe(6)
        d = os.path.join(files_dir(), fid)
        os.makedirs(d)
        tmp = os.path.join(d, ".part")
        left = n
        try:
            with open(tmp, "wb") as f:
                while left > 0:
                    chunk = self.rfile.read(min(CHUNK, left))
                    if not chunk:
                        raise ConnectionError("upload cut short")
                    f.write(chunk)
                    left -= len(chunk)
        except Exception:
            shutil.rmtree(d, ignore_errors=True)
            self.close_connection = True
            return
        os.replace(tmp, os.path.join(d, name))
        self._json(entry(fid))


def main():
    global DATA, KEY
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8081)
    ap.add_argument("--data", default="/opt/fileshare")
    a = ap.parse_args()
    DATA = a.data
    os.makedirs(files_dir(), exist_ok=True)
    kp = os.path.join(DATA, "key")
    if not os.path.exists(kp):
        with open(kp, "w") as f:
            f.write(secrets.token_urlsafe(12))
        os.chmod(kp, 0o600)
    KEY = open(kp).read().strip()
    print("files on http://%s:%d  (data %s)" % (a.host, a.port, DATA), flush=True)
    ThreadingHTTPServer((a.host, a.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
