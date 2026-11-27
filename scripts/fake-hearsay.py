#!/usr/bin/env python3
"""A stand-in for Hearsay's dictation route, for TIRO_DEMO=hearsay.

    python3 scripts/fake-hearsay.py <discovery.json> <log>

Answers POST /v1/route with two dictations: one finished, then one that is
still being written down when Tiro lets go, to see that Tiro waits for it.
"""
import json, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

discovery, log = sys.argv[1], sys.argv[2]

def note(line):
    with open(log, "a") as f:
        f.write(line + "\n")

class Route(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        if self.path != "/v1/route":
            self.send_response(404)
            self.end_headers()
            return
        note("claimed by " + body.get("caller", "?"))
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()

        def send(event, data, wait=0.0):
            time.sleep(wait)
            self.wfile.write(f"event: {event}\ndata: {json.dumps(data)}\n\n".encode())
            self.wfile.flush()

        send("route", {"routeId": "R", "caller": body.get("caller")})
        send("state", {"requestId": "1", "state": "recording"}, 0.4)
        send("state", {"requestId": "1", "state": "transcribing"}, 0.3)
        send("result", {"requestId": "1", "status": "completed", "text": "said this"}, 0.3)
        send("state", {"requestId": "2", "state": "recording"}, 1.0)
        send("state", {"requestId": "2", "state": "transcribing"}, 0.8)
        send("result", {"requestId": "2", "status": "completed", "text": "and this"}, 0.4)
        started = time.time()
        self.connection.settimeout(10)
        try:
            gone = self.connection.recv(1) == b""
        except OSError:
            gone = True
        note(f"released after {time.time() - started:.1f}s" if gone else "still held")

server = ThreadingHTTPServer(("127.0.0.1", 0), Route)
with open(discovery, "w") as f:
    json.dump({"host": "127.0.0.1", "port": server.server_address[1], "version": 1}, f)
threading.Thread(target=server.serve_forever, daemon=True).start()
time.sleep(30)
