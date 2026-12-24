"""The Sentinel: a third AI (same Groq key). You give an order in plain words and it stands guard.

The AI is asked only once, to turn the order into simple rules. From then on this
file checks the rules against every live sample (about one a second), so watching
costs nothing, never hits the rate limit and keeps going with the page closed.
Every alarm is written to a TXT report with its date and time.
"""
import json, os, threading, time

METRICS = {"latency": "ms", "jitter": "ms", "loss": "%", "download": "Mbps", "upload": "Mbps", "score": "/100", "offline": ""}
MAX_RULES = 5

SYSTEM = """You turn a user's order into watch rules for a network monitor. Always call set_rules.
Metrics: latency (ms), jitter (ms), loss (packet loss %), download and upload (Mbps being used now),
score (connection quality 0-100, higher is better), offline (the internet is unreachable).
Pick sensible numbers when the user is vague: "slow" = latency above 150; "video call" = latency above 150, jitter above 30,
loss above 2; "someone downloading" = download above 5. For offline use when "above" and value 0.
seconds = how long it must stay true before alarming (default 3). Write message as a short warning in plain words.
If the order asks for something these metrics cannot watch (emails, blocking devices, websites), return no rule for it
and say so in reply. reply = one friendly sentence saying what you will watch."""

TOOL = {"type": "function", "function": {"name": "set_rules", "description": "Set the watch rules.", "parameters": {
    "type": "object", "required": ["rules", "reply"], "properties": {
        "reply": {"type": "string"},
        "rules": {"type": "array", "items": {"type": "object", "required": ["metric", "when", "value", "seconds", "message"], "properties": {
            "metric": {"type": "string", "enum": list(METRICS)}, "when": {"type": "string", "enum": ["above", "below"]},
            "value": {"type": "number"}, "seconds": {"type": "integer"}, "message": {"type": "string"}}}}}}}}


def clean_rules(raw):
    """Keep only well-formed rules: the AI's answer is never trusted as it is."""
    out = []
    for r in raw if isinstance(raw, list) else []:
        try:
            metric, when = r["metric"], r["when"]
            if metric not in METRICS or when not in ("above", "below"):
                continue
            out.append({"metric": metric, "when": "above" if metric == "offline" else when,
                        "value": 0 if metric == "offline" else max(0.0, min(100000.0, float(r["value"]))),
                        "seconds": max(1, min(60, int(r.get("seconds", 3)))), "unit": METRICS[metric],
                        "message": str(r.get("message") or metric + " alarm")[:120], "held": 0, "firing": False, "now": None})
        except (KeyError, TypeError, ValueError):
            continue
    return out[:MAX_RULES]


class Sentinel:
    def __init__(self, report_dir):
        self.report_dir = report_dir
        self.rules, self.alarms, self.reply, self.count = [], [], "", 0
        self.lock = threading.Lock()

    def order(self, ask, model, text):
        payload = {"model": model, "temperature": 0.1, "max_tokens": 900,
                   "messages": [{"role": "system", "content": SYSTEM}, {"role": "user", "content": text}],
                   "tools": [TOOL], "tool_choice": {"type": "function", "function": {"name": "set_rules"}}}
        if "gpt-oss" in model:
            payload["reasoning_effort"] = "low"
        args = json.loads(ask(payload)["choices"][0]["message"]["tool_calls"][0]["function"]["arguments"])
        with self.lock:
            self.rules = clean_rules(args.get("rules"))
            self.reply = str(args.get("reply") or "")[:200]

    def clear(self):
        with self.lock:
            self.rules, self.alarms, self.reply = [], [], ""

    def tick(self, sample):
        """sample: metric -> current value (None = unknown). An alarm fires once, then waits for the value to recover."""
        with self.lock:
            for r in self.rules:
                v = r["now"] = sample.get(r["metric"])
                bad = v is not None and (v > r["value"] if r["when"] == "above" else v < r["value"])
                r["held"] = r["held"] + 1 if bad else 0
                if not bad:
                    r["firing"] = False
                elif r["held"] >= r["seconds"] and not r["firing"]:
                    r["firing"] = True
                    self.alarm(r, v)

    def alarm(self, rule, value):
        self.count += 1
        what = "no internet" if rule["metric"] == "offline" else f"{rule['metric']} {round(value, 1)} {rule['unit']}".strip()
        entry = {"id": self.count, "time": time.strftime("%Y-%m-%d %H:%M:%S"), "message": rule["message"], "what": what}
        self.alarms = ([entry] + self.alarms)[:30]
        try:
            os.makedirs(self.report_dir, exist_ok=True)
            with open(os.path.join(self.report_dir, "sentinel_" + entry["time"][:10] + ".txt"), "a", encoding="utf-8") as f:
                f.write(f"{entry['time']}  ALARM  {entry['message']}  ({what})\n")
        except OSError:
            pass                                        # a full disk must not stop the watching

    def status(self):
        with self.lock:
            return {"reply": self.reply, "alarms": list(self.alarms), "rules": [dict(r) for r in self.rules]}
