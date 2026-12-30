#!/usr/bin/env python3
"""Mock instinct-chat backend for the emulator tests.

Endpoints (shape taken from 0.1.69 smali):
  POST /api/login                     -> {"token": "..."}
  GET  /api/conversations             -> {"conversations": [ ... ]}
  GET  /api/messages?after=N&conversation_id=C[&limit=50] -> {"messages": [ ... ]}
  GET  /api/poll?conversation_id=C&after=N&wait=20        -> {"messages": [ ... ]}
  GET  /api/file..., /api/audio...    -> bytes from MEDIA_DIR
  anything else                       -> {}

Scenario file (JSON, path in env SCENARIO):
  {
    "conversations": [ {..} ],
    "messages": [ {..} ],
    "events": [ {"at_s": 12, "messages": [ {..} ]}, ... ],
    "delay_s": 0.0            # applied to every response
  }
Every request is appended to LOG (env LOG or ./server.log) as one JSON line.
"""
import json, os, threading, time, urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SCENARIO = os.environ.get("SCENARIO", "scenario.json")
LOG = os.environ.get("LOG", "server.log")
MEDIA_DIR = os.environ.get("MEDIA_DIR", "media")
LOCK = threading.Lock()

state = {"messages": [], "events": [], "conversations": [], "delay_s": 0.0, "t0": time.time()}


def load():
    with open(SCENARIO, encoding="utf-8") as f:
        s = json.load(f)
    state["messages"] = list(s.get("messages", []))
    state["events"] = sorted(s.get("events", []), key=lambda e: e["at_s"])
    state["conversations"] = list(s.get("conversations", []))
    state["delay_s"] = float(s.get("delay_s", 0.0))
    state["t0"] = time.time()


def pump():
    """Move due scenario events into the message list."""
    while True:
        with LOCK:
            now = time.time() - state["t0"]
            due = [e for e in state["events"] if e["at_s"] <= now]
            for e in due:
                state["messages"].extend(e.get("messages", []))
                state["events"].remove(e)
                log({"event": "inject", "at_s": e["at_s"], "ids": [m.get("id") for m in e.get("messages", [])]})
        time.sleep(0.2)


def log(obj):
    obj["ts"] = time.strftime("%Y-%m-%dT%H:%M:%S")
    line = json.dumps(obj, ensure_ascii=False)
    with open(LOG, "a", encoding="utf-8") as f:
        f.write(line + "\n")


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _send(self, code, body, ctype="application/json; charset=utf-8"):
        if isinstance(body, str):
            body = body.encode("utf-8")
        self.send_response(code)
        self.send_header("content-type", ctype)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _json(self, obj, code=200):
        self._send(code, json.dumps(obj, ensure_ascii=False))

    def do_POST(self):
        self.do_GET()

    def do_GET(self):
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        log({"method": self.command, "path": u.path, "query": u.query,
             "auth": self.headers.get("authorization", "")[:40]})
        if state["delay_s"]:
            time.sleep(state["delay_s"])
        p = u.path
        if p == "/api/login":
            return self._json({"token": "seed-token-local", "user": "tarek"})
        if p == "/api/hosts":
            return self._json({"hosts": []})
        if p == "/api/conversations":
            with LOCK:
                return self._json({"conversations": state["conversations"]})
        if p in ("/api/messages", "/api/poll"):
            try:
                after = int(q.get("after", ["0"])[0])
            except ValueError:
                after = 0
            wait = 0.0
            if p == "/api/poll":
                try:
                    wait = float(q.get("wait", ["0"])[0])
                except ValueError:
                    wait = 0.0
            deadline = time.time() + min(wait, 25.0)
            while True:
                with LOCK:
                    out = [m for m in state["messages"] if int(m.get("id", 0)) > after]
                if out or time.time() >= deadline:
                    return self._json({"messages": out})
                time.sleep(0.25)
        if p.startswith("/api/file") or p.startswith("/api/audio") or p.startswith("/media"):
            name = os.path.basename(q.get("name", q.get("id", [""]))[0]) or "sample"
            for cand in (name, "sample.png", "sample.m4a"):
                fp = os.path.join(MEDIA_DIR, cand)
                if os.path.isfile(fp):
                    ctype = "image/png" if fp.endswith(".png") else "audio/mp4"
                    with open(fp, "rb") as f:
                        return self._send(200, f.read(), ctype)
            return self._send(404, b"", "text/plain")
        return self._json({})

    def log_message(self, *a):
        pass


if __name__ == "__main__":
    load()
    threading.Thread(target=pump, daemon=True).start()
    port = int(os.environ.get("PORT", "8099"))
    log({"event": "start", "port": port, "scenario": SCENARIO,
         "messages": len(state["messages"]), "events": len(state["events"])})
    ThreadingHTTPServer(("0.0.0.0", port), H).serve_forever()
