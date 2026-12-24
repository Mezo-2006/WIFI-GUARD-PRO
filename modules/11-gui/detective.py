"""The Detective: a second AI (same Groq key as the Assistant) that investigates.

The Assistant only talks. The Detective acts: it picks which test to run, reads
the real result, decides what to test next, and finally names the broken hop.
The tests themselves are Bash (probe.sh); this file only runs the loop.

Drill mode replaces some results with pretend faults so it can be demonstrated.
Nothing on the computer is changed, and the AI is not told it is a drill.
"""
import json, os, random, re, subprocess, time, urllib.error

HERE = os.path.dirname(os.path.abspath(__file__))
HOPS = {
    "traffic": "how much data this computer is moving right now (is something hogging the line?)",
    "adapter": "the computer's network adapter and whether it has an address",
    "wifi": "the Wi-Fi signal between the computer and the router",
    "router": "whether the home router answers, and how fast",
    "internet": "whether a public server on the internet answers by number (tests the provider)",
    "dns": "whether names like google.com can be turned into addresses",
    "web": "whether a real web page loads (finds hotspot login pages)",
}
MAX_TURNS = 10

# drill name -> (guilty hop, pretend results)
_DNS = "bad|failed|DNS cannot turn google.com into an address."
_WEB = "bad|failed|Web pages do not load (HTTP 000)."
_NET = "bad|no reply|No public server is reachable by its number: the provider link is down."
DRILLS = {
    "wifi": ("wifi", {"wifi": "bad|17%|Wi-Fi signal is very weak (17%).",
                      "router": "warn|148 ms|Router replied in 148 ms on average with 25% loss.",
                      "internet": "warn|231 ms|A public server replied in 231 ms on average with 25% loss."}),
    "router": ("router", {"router": "bad|no reply|The router does not answer at all.",
                          "internet": _NET, "dns": _DNS, "web": _WEB}),
    "internet": ("internet", {"router": "ok|2.1 ms|Router replied in 2.1 ms on average with 0% loss.",
                              "internet": _NET, "dns": _DNS, "web": _WEB}),
    "dns": ("dns", {"dns": _DNS, "web": _WEB}),
    "web": ("web", {"web": "warn|HTTP 302|The web request was redirected: a hotspot login page is probably in the way."}),
    "traffic": ("traffic", {"traffic": "warn|46.2 Mbps|This machine is downloading 46.2 Mbps and uploading 0.9 Mbps right now. "
                                       "Something is using a lot of the line.",
                            "internet": "warn|312 ms|A public server replied in 312 ms on average with 0% loss."}),
}

SYSTEM = """You are the Detective inside a network monitoring app. A user reports a problem and you find the cause by
running tests, like a careful technician.
Rules:
- Run one test at a time and let each result decide the next one. Skip tests that cannot matter.
- Run at least 3 tests before closing the case.
- If the complaint is slowness, freezing, lag or buffering, run check_traffic first.
- A WARN result is a clue you must explain. High delay with a busy line means traffic is the culprit.
- Trust only test results. Never invent a measurement.
- The path is: computer -> Wi-Fi -> router -> provider (internet) -> DNS -> web page. The culprit is the FIRST thing
  on that path that is broken; later failures are usually its consequences.
- If everything is fine, say so: culprit "none".
- Finish by calling close_case. Write for someone who is not technical: short, plain sentences.
- Do not put IP addresses or private names in any text."""


def _fn(name, desc, props):
    return {"type": "function", "function": {"name": name, "description": desc, "parameters": {
        "type": "object", "properties": props, "required": list(props)}}}


def tools():
    why = {"why": {"type": "string", "description": "One short plain sentence: why you are running this test now."}}
    out = [_fn("check_" + hop, "Test " + desc + ".", why) for hop, desc in HOPS.items()]
    out.append(_fn("close_case", "Give your final answer.", {
        "culprit": {"type": "string", "enum": list(HOPS) + ["none"]},
        "headline": {"type": "string", "description": "The verdict in under 10 words."},
        "explanation": {"type": "string", "description": "Which results prove it, in 1-3 sentences."},
        "fix": {"type": "string", "description": "What the user should do now, 1-2 sentences."},
        "confidence": {"type": "integer", "description": "0-100"}}))
    return out


def parse_probe(line):
    status, metric, finding = (line.strip().split("|", 2) + ["", ""])[:3]
    if status not in ("ok", "warn", "bad"):
        return {"status": "warn", "metric": "?", "finding": "This test could not run."}
    return {"status": status, "metric": metric, "finding": finding}


def run_probe(hop, drill):
    pretend = DRILLS[drill][1].get(hop) if drill in DRILLS else None
    if pretend:
        return parse_probe(pretend)
    try:
        out = subprocess.run(["bash", os.path.join(HERE, "probe.sh"), hop], capture_output=True, text=True, timeout=30,
                             env={**os.environ, "NO_COLOR": "1"}).stdout
    except Exception:
        out = ""
    return parse_probe(out.strip().split("\n")[-1])


def pick_drill(name):
    """'mystery' becomes a random drill; unknown names mean no drill."""
    if name == "mystery":
        return random.choice(list(DRILLS))
    return name if name in DRILLS else ""


def patient_ask(ask, payload, models, emit):
    """Groq limits each model separately: when one is busy, try the next, and wait only if all are."""
    for attempt in range(3):
        wait = 30
        for model in models:
            body = {**payload, "model": model}
            if "gpt-oss" in model:
                body["reasoning_effort"] = "low"            # fewer tokens, so fewer limits
            try:
                reply = ask(body)
                if model != models[0]:                      # stay with the model that works
                    models.remove(model)
                    models.insert(0, model)
                return reply
            except urllib.error.HTTPError as e:
                if e.code != 429:
                    raise
                try:
                    wait = min(wait, float(e.headers.get("retry-after") or 30))
                except ValueError:
                    pass
                last = e
        if attempt < 2:
            emit({"type": "wait", "seconds": int(wait) + 1})
            time.sleep(wait + 1)
    raise last


def backups(model, available):
    """The chosen model first, then other models that can call tools."""
    return [model] + [m for m in available if m != model and re.search(r"gpt-oss|qwen|llama-3\.3|llama-4", m)]


def objection(seen, culprit):
    """Why a verdict cannot be accepted yet ('' when it can). seen: hop -> "STATUS: finding"."""
    if len(seen) < 3:
        return "Too early: run at least 3 tests first."
    slow = any(seen.get(h, "").startswith("WARN") for h in ("router", "internet", "dns"))
    if slow and "traffic" not in seen:
        return "Something is slow and you have not explained why: run check_traffic."
    if culprit == "none" and any(not r.startswith("OK") for r in seen.values()):
        return "A test did not pass, so you cannot say nothing is wrong. Name the culprit."
    return ""


def investigate(ask, models, case, drill, emit):
    """ask(payload) returns the decoded chat completion; emit(dict) sends one event to the page."""
    drill = pick_drill(drill)
    msgs = [{"role": "system", "content": SYSTEM},
            {"role": "user", "content": "The problem I have: " + (case or "I want a health check of my connection.")}]
    seen, failures = {}, 0
    for turn in range(MAX_TURNS):
        payload = {"temperature": 0.2, "max_tokens": 700, "messages": msgs, "tools": tools(),
                   "tool_choice": "required"}
        if turn == MAX_TURNS - 1:
            payload["tool_choice"] = {"type": "function", "function": {"name": "close_case"}}
        try:
            msg = patient_ask(ask, payload, models, emit)["choices"][0]["message"]
        except urllib.error.HTTPError as e:
            # models sometimes write a malformed tool call (400): ask again
            failures += 1
            if e.code != 400 or failures > 2:
                raise
            continue
        calls = (msg.get("tool_calls") or [])[:1]
        if not calls:
            failures += 1
            if failures > 2:
                break
            msgs.append({"role": "user", "content": "Call one of the tools."})
            continue
        call = calls[0]
        name = call["function"]["name"]
        try:
            args = json.loads(call["function"].get("arguments") or "{}")
        except ValueError:
            args = {}
        msgs.append({"role": "assistant", "content": msg.get("content") or "", "tool_calls": calls})
        reply = lambda text: msgs.append({"role": "tool", "tool_call_id": call["id"], "content": text})

        if name == "close_case":
            culprit = args.get("culprit") if args.get("culprit") in HOPS else "none"
            refusal = objection(seen, culprit)
            if refusal and turn < MAX_TURNS - 2:            # the last turns must end the case
                reply(refusal)
                continue
            try:
                confidence = max(0, min(100, int(args.get("confidence", 0))))
            except (TypeError, ValueError):
                confidence = 0
            verdict = {"type": "verdict", "culprit": culprit, "confidence": confidence,
                       **{k: str(args.get(k, ""))[:400] for k in ("headline", "explanation", "fix")}}
            if drill:
                verdict["drill"] = {"hop": DRILLS[drill][0], "solved": culprit == DRILLS[drill][0]}
            emit(verdict)
            return

        hop = name[len("check_"):]
        if hop not in HOPS:
            reply("There is no such tool.")
            continue
        if hop in seen:
            reply("Already tested: " + seen[hop])
            continue
        emit({"type": "probe", "hop": hop, "why": str(args.get("why", ""))[:200]})
        r = run_probe(hop, drill)
        emit({"type": "result", "hop": hop, **r})
        seen[hop] = f"{r['status'].upper()}: {r['finding']}"
        reply(seen[hop])
    emit({"type": "error", "error": "The Detective could not reach a verdict. Try again, or pick another model."})
