#!/usr/bin/env python3
"""WiFi Guard Pro - graphical interface server (standard library only).

Serves modules/11-gui/www and a small JSON API on 127.0.0.1 behind a secret
token. Tools are run from a whitelist (the tool catalog), never from raw input.

  GET  /<token>/                 the page
  GET  /<token>/api/state        live numbers + history + static facts
  GET  /<token>/api/catalog      every tool, with missing-dependency info
  GET  /<token>/api/doctor       the 7-layer diagnosis as JSON
  POST /<token>/api/run          start a tool   {"id": N, "param": "host"}
  GET  /<token>/api/job?id=...   output so far of a started tool
  POST /<token>/api/stop         stop a running tool  {"job": "..."}
  GET  /<token>/api/reports      saved TXT reports (+ ?name=... for one)
  GET  /<token>/api/chat/status  is a Groq key set? which models can be used?
  POST /<token>/api/chat/key     check and save a Groq API key (never sent back)
  POST /<token>/api/chat/forget  delete the saved key
  POST /<token>/api/chat         talk to the assistant (streamed reply, NDJSON)
  POST /<token>/api/detective    second AI: runs tests itself, finds the fault (NDJSON)
  POST /<token>/api/world        race to 12 cities, one result per line (NDJSON)
  GET  /<token>/api/doors        ports this computer is listening on
  GET  /<token>/api/sentinel     third AI: the watch rules, their live values and alarms
  POST /<token>/api/sentinel     give an order {"order": "..."}; an empty order stands down
"""
import json, os, re, shutil, signal, subprocess, sys, threading, time, uuid
import urllib.error, urllib.request
import detective
import sentinel
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse, parse_qs

ROOT = os.environ.get("WGP_ROOT") or os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
STATE = os.environ.get("WGP_STATE_DIR") or os.path.expanduser("~/.local/state/wifiguard")
PORT = int(os.environ.get("GUI_PORT", "47653"))
TOKEN = os.environ.get("GUI_TOKEN") or uuid.uuid4().hex[:24]
TARGET = os.environ.get("WGP_PING_TARGET", "8.8.8.8")
WARN_MS = float(os.environ.get("WGP_WARN_MS", "100"))
BAD_MS = float(os.environ.get("WGP_BAD_MS", "250"))
REPORT_DIR = os.environ.get("WGP_REPORT_DIR") or os.path.join(ROOT, "reports")
VERSION = os.environ.get("WGP_VERSION", "")
GUI_DIR = os.path.dirname(os.path.abspath(__file__))
WWW = os.path.join(GUI_DIR, "www")
HIST = 120
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\x1b[()][A-Z0-9]")

# Extra files of the page (a fixed list: no other file can be requested)
STATIC = {"/fx.css": "text/css; charset=utf-8", "/fx.js": "text/javascript; charset=utf-8",
          "/detective.js": "text/javascript; charset=utf-8", "/lab.js": "text/javascript; charset=utf-8",
          "/sentinel.js": "text/javascript; charset=utf-8"}

# Tools that need a real terminal (interactive, endless or full-screen)
TERMINAL_ONLY = {"--ask", "--agent-key", "--radar", "--radar --demo", "--spectrum --live", "--watch live",
                 "--menu", "--dashboard", "--ai-diagnose", "--heatmap", "--qr"}
# Same tool, but bounded so it ends by itself in a browser
OVERRIDES = {"--bandwidth 30": ["--bandwidth", "8"], "--netwatch": ["--netwatch", "--for", "10"]}

# ---- AI chat (Groq, OpenAI-compatible API) ---------------------------------
GROQ_BASE = os.environ.get("WGP_GROQ_BASE") or "https://api.groq.com/openai/v1"   # override is for tests
KEY_FILE = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config"), "wifiguard", "agent.groq.key")
UA = "WiFiGuardPro-GUI/1.0"          # generic client name (no personal details)
MODELS = {"at": 0, "list": []}
SYSTEM = """You are Guard, the friendly assistant inside WiFi Guard Pro, a network monitoring app.
Talk like a helpful person: plain words, short answers (2-6 sentences) unless asked for detail, no headings or tables.
You can chat about anything, but you are especially good at Wi-Fi, internet speed, routers and home networks.
Below are LIVE measurements from the user's own computer. Use them when relevant, never invent numbers, and say
so when something cannot be known from them (router settings, ISP outages). Private details (IP addresses,
Wi-Fi name, device names) are intentionally not shown to you; do not ask for them.
Point the user to the app when useful: the Diagnosis page checks the connection in 7 steps, the Tools page has a
speed test, bufferbloat test, DNS race and Wi-Fi channel advisor."""

lock = threading.Lock()
S = {"lat": [], "ok": [], "rx": [], "tx": [], "score": [], "static": {}, "ifc": "", "gw": "",
     "cur_rx": 0, "cur_tx": 0, "ses_rx": 0, "ses_tx": 0, "since": time.time(), "last_lat": None}
JOBS = {}
WATCH = sentinel.Sentinel(REPORT_DIR)


# ----------------------------------------------------------------- helpers
def quality_score(lat, loss, jit):
    """Same formula as quality_score() in connectivity.sh."""
    if lat is None or loss >= 100:
        return 0
    s = 100.0
    if lat > 20:
        s -= min((lat - 20) / 4, 40)
    s -= min(jit, 20)
    s -= min(loss * 4, 40)
    return max(0, int(s + 0.5))


def grade(s):
    return "A+" if s >= 95 else "A" if s >= 85 else "B" if s >= 70 else "C" if s >= 55 else "D" if s >= 40 else "F"


def default_iface():
    try:
        out = subprocess.run(["ip", "route", "show", "default"], capture_output=True, text=True, timeout=3).stdout
        m = re.search(r"default via (\S+) dev (\S+)", out)
        if m:
            return m.group(2), m.group(1)
    except Exception:
        pass
    return "", ""


def counters(ifc):
    try:
        with open("/proc/net/dev") as f:
            for line in f:
                if line.strip().startswith(ifc + ":"):
                    p = line.split(":", 1)[1].split()
                    return int(p[0]), int(p[8])
    except Exception:
        pass
    return None


def ping_once():
    try:
        out = subprocess.run(["ping", "-n", "-c", "1", "-W", "1", TARGET], capture_output=True, text=True,
                             timeout=4, env={**os.environ, "LC_ALL": "C"}).stdout
        m = re.search(r"time[=<]([\d.]+)", out)
        return float(m.group(1)) if m else None
    except Exception:
        return None


def push(key, val):
    S[key].append(val)
    if len(S[key]) > HIST:
        del S[key][0]


def sampler():
    prev = None
    n = 0
    while True:
        t0 = time.time()
        if n % 15 == 0:
            S["ifc"], S["gw"] = default_iface()
        c = counters(S["ifc"]) if S["ifc"] else None
        lat = ping_once()
        now = time.time()
        with lock:
            if c and prev:
                dt = max(now - prev[0], 0.05)
                drx, dtx = max(c[0] - prev[1], 0), max(c[1] - prev[2], 0)
                S["ses_rx"] += drx
                S["ses_tx"] += dtx
                S["cur_rx"], S["cur_tx"] = drx / dt, dtx / dt
                push("rx", round(S["cur_rx"])); push("tx", round(S["cur_tx"]))
            if c:
                prev = (now, c[0], c[1])
            S["last_lat"] = lat
            push("lat", lat if lat is not None else 0)
            push("ok", 1 if lat is not None else 0)
            win = S["ok"][-60:]
            loss = (len(win) - sum(win)) * 100 / len(win)
            lats = [v for v in S["lat"][-60:] if v > 0]
            jit = sum(abs(a - b) for a, b in zip(lats, lats[1:])) / (len(lats) - 1) if len(lats) > 1 else 0
            avg = sum(lats) / len(lats) if lats else None
            S["loss"], S["jitter"], S["avg"] = round(loss, 1), round(jit, 1), avg
            S["min"], S["max"] = (min(lats), max(lats)) if lats else (None, None)
            sc = quality_score(avg, loss, jit)
            S["cur_score"] = sc
            push("score", sc)
        WATCH.tick({"latency": lat, "jitter": S["jitter"], "loss": S["loss"], "score": sc, "offline": int(lat is None),
                    "download": S["cur_rx"] * 8 / 1e6, "upload": S["cur_tx"] * 8 / 1e6})
        n += 1
        time.sleep(max(0.2, 1.0 - (time.time() - t0)))


def static_refresher():
    script = os.path.join(GUI_DIR, "static.sh")
    while True:
        try:
            out = subprocess.run(["bash", script], capture_output=True, text=True, timeout=40, cwd=ROOT).stdout
            kv = {}
            for line in out.splitlines():
                if "=" in line:
                    k, v = line.split("=", 1)
                    kv[k] = v
            with lock:
                S["static"] = kv
        except Exception:
            pass
        time.sleep(15)


def status_word():
    if S["last_lat"] is None:
        return "offline"
    return "unstable" if S.get("loss", 0) >= 50 else "online"


def state_json():
    with lock:
        sc = S.get("cur_score", 0)
        stat = S["static"]
        d = {
            "version": VERSION, "target": TARGET, "warn_ms": WARN_MS, "bad_ms": BAD_MS, "uptime": int(time.time() - S["since"]),
            "status": status_word() if S["lat"] else "probing", "latency": S["last_lat"], "avg": S.get("avg"), "min": S.get("min"),
            "max": S.get("max"), "jitter": S.get("jitter", 0), "loss": S.get("loss", 0), "score": sc, "grade": grade(sc),
            "rx_rate": S["cur_rx"], "tx_rate": S["cur_tx"], "ses_rx": S["ses_rx"], "ses_tx": S["ses_tx"],
            "iface": S["ifc"], "gateway": S["gw"],
            "hist": {k: S[k][-HIST:] for k in ("lat", "rx", "tx", "score", "ok")},
            "static": stat,
        }
    return d


def doors():
    try:
        p = subprocess.run(["bash", os.path.join(GUI_DIR, "lab.sh"), "doors"], capture_output=True, text=True, timeout=15)
    except Exception:
        return {"error": "Could not read the ports."}
    if p.returncode:
        return {"error": p.stderr.strip() or "Could not read the ports."}
    rows = (line.split("|", 3) for line in p.stdout.splitlines() if line.count("|") >= 3)
    return [{"proto": a, "port": int(b), "scope": c, "program": d} for a, b, c, d in rows if b.isdigit()]


def read_catalog():
    try:
        out = subprocess.run(["bash", os.path.join(GUI_DIR, "catalog.sh")], capture_output=True, text=True,
                             timeout=30, cwd=ROOT, env={**os.environ, "NO_COLOR": "1"}).stdout
    except Exception:
        return []
    cats = []
    for i, line in enumerate(l for l in out.splitlines() if l.count("|") >= 5):
        cat, args, title, desc, script, needs = (line.split("|", 5) + [""])[:6]
        missing = [c for c in needs.split() if not shutil.which(c)]
        param = ""
        m = re.search(r"\{\?([^}]*)\}", args)
        if m:
            param = m.group(1)
        base = re.sub(r"\s*\{\?[^}]*\}", "", args).strip()
        cats.append({"id": i, "cat": cat, "args": base, "title": title, "desc": desc, "script": script,
                     "needs": needs.split(), "missing": missing, "param": param,
                     "terminal": base in TERMINAL_ONLY})
    return cats


CATALOG = []


def groq_key():
    k = os.environ.get("GROQ_API_KEY", "").strip()
    if k:
        return k, "environment"
    try:
        with open(KEY_FILE) as f:
            k = f.read().strip()
        if k:
            return k, "file"
    except OSError:
        pass
    return "", ""


def groq_request(path, key, body=None, timeout=60):
    req = urllib.request.Request(GROQ_BASE + path, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + key, "Content-Type": "application/json", "User-Agent": UA})
    return urllib.request.urlopen(req, timeout=timeout)


def groq_error(e):
    """A friendly sentence for an HTTP or network error (never includes the key)."""
    if isinstance(e, urllib.error.HTTPError):
        try:
            msg = json.loads(e.read().decode("utf-8", "replace")).get("error", {}).get("message", "")
        except Exception:
            msg = ""
        if e.code in (401, 403):
            return "Groq did not accept this API key. Check that you copied all of it."
        if e.code == 429:
            return "Groq says you are sending too many requests. Wait a few seconds and try again."
        return f"Groq returned an error ({e.code}). {msg[:160]}".strip()
    return "Could not reach Groq. Check your internet connection."


def groq_models(key):
    if MODELS["list"] and time.time() - MODELS["at"] < 600:
        return MODELS["list"]
    with groq_request("/models", key, timeout=15) as r:
        data = json.load(r).get("data", [])
    skip = re.compile(r"whisper|guard|tts|playai|orpheus|embed|distil-whisper|safeguard", re.I)
    ids = sorted({m["id"] for m in data if m.get("active", True) and not skip.search(m["id"])})
    MODELS["list"], MODELS["at"] = ids, time.time()
    return ids


def chat_context():
    """Live numbers for the assistant. No IP addresses, Wi-Fi name, MAC or host name."""
    s = state_json()
    st = s.get("static", {})
    fmt = lambda v, u="": "unknown" if v is None else f"{round(v, 1)}{u}"
    lines = [f"Connection: {s['status']} (quality score {s['score']}/100, grade {s['grade']})",
             f"Latency now {fmt(s['latency'], ' ms')}, average {fmt(s['avg'], ' ms')}, jitter {s['jitter']} ms, packet loss {s['loss']}%",
             f"Speed now: download {round(s['rx_rate'] * 8 / 1e6, 2)} Mbit/s, upload {round(s['tx_rate'] * 8 / 1e6, 2)} Mbit/s",
             f"Link type: {st.get('type') or 'unknown'}" + (f", Wi-Fi signal {st['signal']}%" if st.get("signal") else ""),
             f"Outages recorded: {st.get('o_outages', '0')}, outage watcher {'on' if st.get('watch') == '1' else 'off'}"]
    if st.get("q_used_human"):
        lines.append("Data used this month: " + st["q_used_human"] + (f" of a {st['q_cap_gb']} GB cap" if st.get("q_cap_gb", "0") != "0" else " (no cap set)"))
    d = S.get("doctor")
    if d:
        lines.append("Last diagnosis (" + d["time"] + "): " + "; ".join(f"{x['name']} {x['result']}" + (f" ({x['detail']})" if x["result"] != "PASS" else "") for x in d["steps"]))
    return "\n".join(lines)


def strip(text):
    text = ANSI.sub("", text)
    out = []
    for line in text.replace("\r\n", "\n").split("\n"):
        out.append(line.split("\r")[-1] if "\r" in line else line)
    return "\n".join(out)


# ----------------------------------------------------------------- jobs
def start_job(tool, param):
    args = OVERRIDES.get(tool["args"], tool["args"].split())
    if tool["param"] and param:
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,100}", param):
            return None, "That host name is not valid."
        args = args + [param]
    jid = uuid.uuid4().hex[:10]
    job = {"id": jid, "title": tool["title"], "cmd": "wifiguard " + " ".join(args), "out": "", "done": False,
           "rc": None, "started": time.time(), "proc": None}
    JOBS[jid] = job
    for old in [k for k, j in JOBS.items() if j["done"] and time.time() - j["started"] > 1800]:
        del JOBS[old]

    def run():
        try:
            p = subprocess.Popen(["bash", os.path.join(ROOT, "wifiguard.sh"), *args], cwd=ROOT, stdin=subprocess.DEVNULL,
                                 stdout=subprocess.PIPE, stderr=subprocess.STDOUT, start_new_session=True,
                                 env={**os.environ, "NO_COLOR": "1", "TERM": "dumb", "LC_ALL": "C.UTF-8"})
            job["proc"] = p
            timer = threading.Timer(150, lambda: kill_job(job))
            timer.start()
            buf = b""
            while True:
                chunk = p.stdout.read1(4096) if hasattr(p.stdout, "read1") else p.stdout.read(1)
                if not chunk:
                    break
                buf += chunk
                job["out"] = buf.decode("utf-8", "replace")
            timer.cancel()
            job["rc"] = p.wait()
        except Exception as e:  # pragma: no cover
            job["out"] += f"\n[could not run: {e}]"
            job["rc"] = 1
        job["done"] = True

    threading.Thread(target=run, daemon=True).start()
    return job, ""


def kill_job(job):
    p = job.get("proc")
    if p and p.poll() is None:
        try:
            os.killpg(os.getpgid(p.pid), signal.SIGTERM)
        except Exception:
            pass


def doctor():
    try:
        out = subprocess.run(["bash", os.path.join(ROOT, "modules/01-connectivity/diagnose.sh"), "--raw"],
                             capture_output=True, text=True, timeout=90, cwd=ROOT, env={**os.environ, "NO_COLOR": "1"}).stdout
    except Exception:
        return {"steps": [], "verdict": "error"}
    steps = []
    for line in out.splitlines():
        p = (line.split("|", 4) + ["", "", ""])[:5]
        if p[0].isdigit():
            steps.append({"n": int(p[0]), "name": p[1], "result": p[2], "detail": p[3], "fix": p[4]})
    fail = next((s for s in steps if s["result"] == "FAIL"), None)
    warn = [s for s in steps if s["result"] == "WARN"]
    if fail:
        verdict = "fail"
    elif warn:
        verdict = "warn"
    else:
        verdict = "ok"
    res = {"steps": steps, "verdict": verdict, "root": fail, "warnings": warn, "time": time.strftime("%Y-%m-%d %H:%M:%S")}
    S["doctor"] = res
    return res


# ----------------------------------------------------------------- http
class H(BaseHTTPRequestHandler):
    server_version = "WGP-GUI"
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def host_ok(self):
        host = (self.headers.get("Host") or "").split(":")[0].lower()
        return host in ("127.0.0.1", "localhost", "[::1]")

    def send(self, code, body, ctype="application/json; charset=utf-8"):
        if isinstance(body, (dict, list)):
            body = json.dumps(body)
        data = body.encode("utf-8") if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'self' 'unsafe-inline'; img-src 'self' data:")
        self.end_headers()
        self.wfile.write(data)

    def route(self):
        u = urlparse(self.path)
        prefix = "/" + TOKEN
        if not self.host_ok() or not (u.path == prefix or u.path.startswith(prefix + "/")):
            return None, None
        return u.path[len(prefix):] or "/", parse_qs(u.query)

    def chat(self, body):
        key, _ = groq_key()
        if not key:
            return self.send(400, {"error": "Add your Groq API key first."})
        model = str(body.get("model") or "")
        if not re.fullmatch(r"[A-Za-z0-9._/:-]{1,80}", model):
            return self.send(400, {"error": "Choose a model first."})
        msgs = []
        for m in (body.get("messages") or [])[-20:]:
            if isinstance(m, dict) and m.get("role") in ("user", "assistant") and isinstance(m.get("content"), str) and m["content"].strip():
                msgs.append({"role": m["role"], "content": m["content"][:4000]})
        if not msgs or msgs[-1]["role"] != "user":
            return self.send(400, {"error": "Write a message first."})
        payload = {"model": model, "stream": True, "temperature": 0.6, "max_tokens": 700,
                   "messages": [{"role": "system", "content": SYSTEM + "\n\nLIVE MEASUREMENTS\n" + chat_context()}] + msgs}
        try:
            up = groq_request("/chat/completions", key, payload, timeout=60)
        except Exception as e:
            return self.send(502, {"error": groq_error(e)})
        self.stream_start()
        try:
            with up:
                for raw in up:
                    line = raw.decode("utf-8", "replace").strip()
                    if not line.startswith("data:"):
                        continue
                    data = line[5:].strip()
                    if data == "[DONE]":
                        break
                    try:
                        tok = json.loads(data)["choices"][0]["delta"].get("content")
                    except Exception:
                        continue
                    if tok:
                        self.wfile.write((json.dumps({"t": tok}) + "\n").encode()); self.wfile.flush()
            self.wfile.write(b'{"done":true}\n'); self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as e:
            try:
                self.wfile.write((json.dumps({"error": groq_error(e)}) + "\n").encode()); self.wfile.flush()
            except Exception:
                pass

    def stream_start(self):
        """Headers for a reply that arrives as one JSON object per line."""
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ndjson; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Accel-Buffering", "no")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True

    def detect(self, body):
        key, _ = groq_key()
        if not key:
            return self.send(400, {"error": "Add your Groq API key on the Assistant page first."})
        model = str(body.get("model") or "")
        if not re.fullmatch(r"[A-Za-z0-9._/:-]{1,80}", model):
            return self.send(400, {"error": "Choose a model first."})

        def emit(event):
            self.wfile.write((json.dumps(event) + "\n").encode()); self.wfile.flush()

        def ask(payload):
            with groq_request("/chat/completions", key, payload, timeout=60) as r:
                return json.load(r)

        try:
            models = detective.backups(model, groq_models(key))
        except Exception:
            models = [model]
        self.stream_start()
        try:
            detective.investigate(ask, models, str(body.get("case") or "")[:500], str(body.get("drill") or ""), emit)
        except (BrokenPipeError, ConnectionResetError):
            pass                                        # the page was closed or Stop was pressed
        except Exception as e:
            try:
                emit({"type": "error", "error": groq_error(e)})
            except Exception:
                pass

    def world(self):
        """Forward each line of `lab.sh world` as soon as that city answers."""
        self.stream_start()
        p = subprocess.Popen(["bash", os.path.join(GUI_DIR, "lab.sh"), "world"], stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL, text=True)
        try:
            count = 0
            for line in p.stdout:
                region, _, ms = line.strip().partition("|")
                count += 1
                self.wfile.write((json.dumps({"region": region, "ms": int(ms) if ms.isdigit() else None}) + "\n").encode())
                self.wfile.flush()
            if not count:
                self.wfile.write(b'{"error": "The race needs curl:  sudo apt install curl"}\n')
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            p.wait(timeout=30)

    def guard(self, body):
        text = str(body.get("order") or "").strip()[:300]
        if not text:
            WATCH.clear()
            return self.send(200, WATCH.status())
        key, _ = groq_key()
        if not key:
            return self.send(400, {"error": "Add your Groq API key on the Assistant page first."})
        model = str(body.get("model") or "")
        if not re.fullmatch(r"[A-Za-z0-9._/:-]{1,80}", model):
            return self.send(400, {"error": "Choose a model first."})

        def ask(payload):
            with groq_request("/chat/completions", key, payload, timeout=60) as r:
                return json.load(r)

        try:
            WATCH.order(ask, model, text)
        except (KeyError, IndexError, TypeError, ValueError):
            return self.send(502, {"error": "The AI did not return rules. Try saying it another way."})
        except Exception as e:
            return self.send(502, {"error": groq_error(e)})
        return self.send(200, WATCH.status())

    def do_GET(self):
        path, q = self.route()
        if path is None:
            return self.send(404, "Not found", "text/plain")
        if path == "/":
            if urlparse(self.path).path == "/" + TOKEN:
                self.send_response(301); self.send_header("Location", "/" + TOKEN + "/"); self.send_header("Content-Length", "0"); self.end_headers(); return
            with open(os.path.join(WWW, "index.html"), "rb") as f:
                return self.send(200, f.read(), "text/html; charset=utf-8")
        if path in STATIC:
            with open(os.path.join(WWW, path[1:]), "rb") as f:
                return self.send(200, f.read(), STATIC[path])
        if path == "/api/sentinel":
            return self.send(200, WATCH.status())
        if path == "/api/doors":
            return self.send(200, doors())
        if path == "/api/state":
            return self.send(200, state_json())
        if path == "/api/catalog":
            global CATALOG
            if not CATALOG or q.get("refresh"):
                CATALOG = read_catalog()
            for t in CATALOG:
                t["missing"] = [c for c in t["needs"] if not shutil.which(c)]
            return self.send(200, CATALOG)
        if path == "/api/doctor":
            return self.send(200, doctor())
        if path == "/api/job":
            j = JOBS.get((q.get("id") or [""])[0])
            if not j:
                return self.send(404, {"error": "unknown job"})
            return self.send(200, {"id": j["id"], "title": j["title"], "cmd": j["cmd"], "out": strip(j["out"]),
                                   "done": j["done"], "rc": j["rc"], "secs": round(time.time() - j["started"], 1)})
        if path == "/api/chat/status":
            key, src = groq_key()
            out = {"configured": bool(key), "source": src, "models": []}
            if key:
                try:
                    out["models"] = groq_models(key)
                except Exception as e:
                    out["error"] = groq_error(e)
            return self.send(200, out)
        if path == "/api/reports":
            name = (q.get("name") or [""])[0]
            if name:
                if not re.fullmatch(r"[A-Za-z0-9._-]+\.txt", name):
                    return self.send(400, {"error": "bad name"})
                fp = os.path.join(REPORT_DIR, name)
                if not os.path.isfile(fp):
                    return self.send(404, {"error": "not found"})
                with open(fp, encoding="utf-8", errors="replace") as f:
                    return self.send(200, {"name": name, "text": strip(f.read())})
            items = []
            if os.path.isdir(REPORT_DIR):
                for n in os.listdir(REPORT_DIR):
                    if n.endswith(".txt"):
                        st = os.stat(os.path.join(REPORT_DIR, n))
                        items.append({"name": n, "size": st.st_size, "time": st.st_mtime})
            items.sort(key=lambda x: -x["time"])
            return self.send(200, items[:60])
        self.send(404, {"error": "not found"})

    def do_POST(self):
        path, _ = self.route()
        if path is None:
            return self.send(404, "Not found", "text/plain")
        if (self.headers.get("Content-Type") or "").split(";")[0] != "application/json":
            return self.send(415, {"error": "json only"})   # blocks cross-site form posts
        try:
            n = int(self.headers.get("Content-Length") or 0)
            body = json.loads(self.rfile.read(min(n, 4096)) or b"{}")
        except Exception:
            return self.send(400, {"error": "bad json"})
        if path == "/api/run":
            if not CATALOG:
                globals()["CATALOG"] = read_catalog()
            try:
                tool = CATALOG[int(body.get("id"))]
            except Exception:
                return self.send(400, {"error": "unknown tool"})
            if tool["terminal"]:
                return self.send(400, {"error": "This tool needs a terminal: run  wifiguard " + tool["args"]})
            miss = [c for c in tool["needs"] if not shutil.which(c)]
            if miss:
                return self.send(400, {"error": "Missing: " + ", ".join(miss)})
            job, err = start_job(tool, str(body.get("param") or "").strip())
            if not job:
                return self.send(400, {"error": err})
            return self.send(200, {"job": job["id"]})
        if path == "/api/chat/key":
            k = str(body.get("key") or "").strip()
            if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._~+=-]{19,}", k):
                return self.send(400, {"error": "That does not look like an API key. Paste only the key (it starts with gsk_)."})
            try:
                MODELS["list"] = []
                models = groq_models(k)
            except Exception as e:
                return self.send(400, {"error": groq_error(e)})
            os.makedirs(os.path.dirname(KEY_FILE), exist_ok=True)
            fd = os.open(KEY_FILE, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            with os.fdopen(fd, "w") as f:
                f.write(k + "\n")
            os.chmod(KEY_FILE, 0o600)
            return self.send(200, {"ok": True, "models": models})
        if path == "/api/chat/forget":
            try:
                os.remove(KEY_FILE)
            except OSError:
                pass
            MODELS["list"] = []
            return self.send(200, {"ok": True})
        if path == "/api/chat":
            return self.chat(body)
        if path == "/api/sentinel":
            return self.guard(body)
        if path == "/api/world":
            return self.world()
        if path == "/api/detective":
            return self.detect(body)
        if path == "/api/stop":
            j = JOBS.get(str(body.get("job")))
            if j:
                kill_job(j)
            return self.send(200, {"ok": True})
        self.send(404, {"error": "not found"})


def main():
    os.makedirs(STATE, exist_ok=True)
    threading.Thread(target=sampler, daemon=True).start()
    threading.Thread(target=static_refresher, daemon=True).start()
    threading.Thread(target=lambda: globals().__setitem__("CATALOG", read_catalog()), daemon=True).start()
    srv = ThreadingHTTPServer(("127.0.0.1", PORT), H)
    srv.daemon_threads = True
    url = f"http://localhost:{PORT}/{TOKEN}/"
    with open(os.path.join(STATE, "gui.url"), "w") as f:
        f.write(url)
    print("WiFi Guard Pro interface:", url, flush=True)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
