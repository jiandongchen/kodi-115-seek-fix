#!/usr/bin/env python3
"""Serve one file over HTTP/1.1 with byte ranges, allowing at most LIMIT
concurrent downloads of it. A download that ends keeps its slot for LAG
seconds, the way a CDN that counts connections per file may release a
closed connection late. A request that finds no free slot gets 403.

Usage: limit_server.py FILE [PORT] [LIMIT] [LAG]
"""
import os
import re
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PATH = sys.argv[1]
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8765
LIMIT = int(sys.argv[3]) if len(sys.argv) > 3 else 2
LAG = float(sys.argv[4]) if len(sys.argv) > 4 else 1.0
SIZE = os.path.getsize(PATH)

lock = threading.Lock()
active = set()
released = []  # times at which closed downloads free their slot
seq = 0
start = time.time()


def log(msg):
    print(f"{time.time() - start:8.3f}s {msg}", flush=True)


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):
        pass

    def handle(self):
        try:
            super().handle()
        except ConnectionResetError:
            pass

    def _range(self):
        m = re.match(r"bytes=(\d*)-(\d*)$", self.headers.get("Range", ""))
        if not m:
            return 0, SIZE - 1, False
        first = int(m.group(1)) if m.group(1) else SIZE - int(m.group(2))
        last = int(m.group(2)) if m.group(1) and m.group(2) else SIZE - 1
        return first, min(last, SIZE - 1), True

    def _headers(self, code, first, last, partial):
        self.send_response(code)
        self.send_header("Content-Type", "video/x-matroska")
        self.send_header("Accept-Ranges", "bytes")
        self.send_header("Content-Length", str(last - first + 1))
        if partial:
            self.send_header("Content-Range", f"bytes {first}-{last}/{SIZE}")
        self.end_headers()

    def do_HEAD(self):
        self._headers(200, 0, SIZE - 1, False)

    def do_GET(self):
        global seq
        first, last, partial = self._range()
        with lock:
            now = time.time()
            released[:] = [t for t in released if t > now]
            busy = len(active) + len(released)
            if busy >= LIMIT:
                log(f"REFUSE range={first}- active={len(active)} closing={len(released)} -> 403")
                body = b"connection limit reached\n"
                self.send_response(403)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)
                return
            seq += 1
            cid = seq
            active.add(cid)
            log(f"OPEN   #{cid} range={first}- active={len(active)} closing={len(released)}")
        sent = 0
        try:
            self._headers(206 if partial else 200, first, last, partial)
            with open(PATH, "rb") as f:
                f.seek(first)
                left = last - first + 1
                while left > 0:
                    chunk = f.read(min(65536, left))
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    sent += len(chunk)
                    left -= len(chunk)
        except (BrokenPipeError, ConnectionResetError):
            pass
        finally:
            with lock:
                active.discard(cid)
                released.append(time.time() + LAG)
                log(f"CLOSE  #{cid} sent={sent // 1048576}MB active={len(active)}")


log(f"serving {PATH} ({SIZE} bytes) on 127.0.0.1:{PORT}, limit={LIMIT}, lag={LAG}s")
ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
