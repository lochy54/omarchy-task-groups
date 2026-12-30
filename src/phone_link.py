#!/usr/bin/python3 -IB
"""The computer's end of the line to the phone. The plugin starts it, and talks
to it in lines of JSON; it keeps nothing on disk and runs nothing.

In:   {"seed": "...", "relays": ["wss://..."]}   first, once
      {"state": {...}, "at": seconds, "name": "state"}   something to leave for
                                                 the phone, in place of the last
      {"say": {...}}                             something for a phone that's open
Out:  {"relays": 3}                              how many are connected
      {"command": {...}}                         what was pressed on the phone
      {"talk": {...}}                            what an open phone says
      {"seen": true}                             a phone has just been opened
It ends when its input does, so it never outlives the plugin."""
import base64
import hashlib
import json
import os
import re
import secrets
import socket
import ssl
import struct
import sys
import threading
import time
from urllib.parse import urlsplit

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import phone_crypto as crypto  # noqa: E402

KEPT, PASSING, DAY = 30078, 20078, 86400
MAX_MESSAGE = 256 * 1024
MAX_COMMAND = 64 * 1024


class Closed(Exception):
    pass


class WebSocket:
    """A client for wss, or ws to this computer for tests."""

    def __init__(self, url):
        u = urlsplit(url)
        local = u.scheme == "ws" and u.hostname in ("127.0.0.1", "localhost")
        if u.scheme != "wss" and not local:
            raise Closed("not wss")
        s = socket.create_connection((u.hostname, u.port or (80 if local else 443)), timeout=10)
        try:
            s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            self.socket = s if local else ssl.create_default_context().wrap_socket(s, server_hostname=u.hostname)
            key = base64.b64encode(secrets.token_bytes(16)).decode()
            self.socket.sendall((f"GET {u.path or '/'} HTTP/1.1\r\nHost: {u.netloc}\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                                 f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
            self.buffer = b""
            while b"\r\n\r\n" not in self.buffer:
                self._more()
                if len(self.buffer) > 16384:
                    raise Closed("no handshake")
            head, self.buffer = self.buffer.split(b"\r\n\r\n", 1)
            lines = head.decode("latin-1").split("\r\n")
            headers = {k.strip().lower(): v.strip() for k, _, v in (line.partition(":") for line in lines[1:])}
            want = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
            if lines[0].split(" ")[1:2] != ["101"] or headers.get("sec-websocket-accept") != want:
                raise Closed("refused")
        except BaseException:
            s.close()
            raise
        self.lock = threading.Lock()
        self.parts = b""

    def _more(self):
        data = self.socket.recv(65536)
        if not data:
            raise Closed("ended")
        self.buffer += data

    def _send(self, kind, data):
        n, mask = len(data), secrets.token_bytes(4)
        size = bytes([0x80 | n]) if n < 126 else b"\xfe" + struct.pack(">H", n) if n < 65536 else b"\xff" + struct.pack(">Q", n)
        pad = (mask * (n // 4 + 1))[:n]
        body = (int.from_bytes(data, "big") ^ int.from_bytes(pad, "big")).to_bytes(n, "big")
        with self.lock:
            self.socket.sendall(bytes([0x80 | kind]) + size + mask + body)

    def send(self, text):
        self._send(1, text.encode())

    def ping(self):
        self._send(9, b"")

    def receive(self):
        """The next message, or None after a ping or pong. A timeout leaves
        what has arrived in place, for the next call."""
        while True:
            b = self.buffer
            if len(b) >= 2:
                n, at = b[1] & 0x7F, 2
                if n == 126:
                    n, at = (struct.unpack(">H", b[2:4])[0] if len(b) >= 4 else None), 4
                elif n == 127:
                    n, at = (struct.unpack(">Q", b[2:10])[0] if len(b) >= 10 else None), 10
                if n is not None:
                    if b[1] & 0x80 or n + len(self.parts) > MAX_MESSAGE:
                        raise Closed("bad frame")
                    if len(b) >= at + n:
                        data, self.buffer = b[at:at + n], b[at + n:]
                        kind = b[0] & 15
                        if kind == 8:
                            raise Closed("closed")
                        if kind == 9:
                            self._send(10, data)
                        if kind > 2:
                            return None
                        self.parts += data
                        if b[0] & 0x80:
                            text, self.parts = self.parts.decode("utf-8", "replace"), b""
                            return text
                        continue
            self._more()

    def close(self):
        try:
            self.socket.close()
        except OSError:
            pass


class Link:
    def __init__(self, seed, relays, tell):
        self.key = hashlib.sha256(seed + b"pc").digest()
        self.public = crypto.public_key(self.key).hex()
        self.other = crypto.public_key(hashlib.sha256(seed + b"phone").digest())
        self.conversation = crypto.conversation_key(self.key, self.other)
        self.tell, self.lock = tell, threading.Lock()
        self.open, self.latest, self.seen, self.answered = {}, {}, {}, 0.0
        for url in relays:
            threading.Thread(target=self.keep, args=(url,), daemon=True).start()

    def seal(self, message, at=None, name="state"):
        kept = at is not None
        at = at or int(time.time())
        tags = [["d", name], ["expiration", str(at + 28 * DAY)]] if kept else []
        e = {"pubkey": self.public, "created_at": at, "kind": KEPT if kept else PASSING, "tags": tags,
             "content": crypto.encrypt(json.dumps(message, ensure_ascii=False, separators=(",", ":")), self.conversation)}
        e["id"] = self.digest(e)
        e["sig"] = crypto.sign(self.key, bytes.fromhex(e["id"])).hex()
        return json.dumps(["EVENT", e], separators=(",", ":"))

    @staticmethod
    def digest(e):
        return hashlib.sha256(json.dumps([0, e["pubkey"], e["created_at"], e["kind"], e["tags"], e["content"]], ensure_ascii=False, separators=(",", ":")).encode()).hexdigest()

    def send(self, text):
        with self.lock:
            lines = list(self.open.values())
        for w in lines:
            try:
                w.send(text)
            except OSError:
                w.close()

    def leave(self, state, at, name):
        text = self.seal(state, at, name)
        with self.lock:
            self.latest[name] = text
        self.send(text)

    def keep(self, url):
        """Stays connected to a relay for as long as the plugin runs."""
        tries = 0
        while True:
            try:
                w = WebSocket(url)
                try:
                    w.send(json.dumps(["REQ", "all", {"kinds": [KEPT, PASSING], "authors": [self.other.hex()], "since": int(time.time()) - 28 * DAY}]))
                    with self.lock:
                        self.open[url] = w
                        latest, n = list(self.latest.values()), len(self.open)
                    tries = 0
                    self.tell({"relays": n})
                    for text in latest:
                        w.send(text)
                    self.listen(w)
                finally:
                    w.close()
            except (OSError, Closed, ValueError):
                pass
            with self.lock:
                was, n = self.open.pop(url, None), len(self.open)
            if was:
                self.tell({"relays": n})
            time.sleep(min(60, 2 ** tries) * (0.75 + secrets.randbelow(50) / 100))
            tries = min(tries + 1, 6)

    def listen(self, w):
        # By the wall clock, which goes on while the computer sleeps: a line
        # from before is dropped soon after it wakes.
        w.socket.settimeout(10)
        heard = time.time()
        while True:
            try:
                text = w.receive()
                heard = time.time()
                if text:
                    self.read(text)
            except TimeoutError:
                quiet = time.time() - heard
                if quiet > 45:
                    raise Closed("silent")
                if quiet > 18:
                    w.ping()

    def read(self, text):
        try:
            m = json.loads(text)
            if not isinstance(m, list) or m[:2] != ["EVENT", "all"]:
                return
            e = m[2]
            if e["pubkey"] != self.other.hex() or e["kind"] not in (KEPT, PASSING) or len(e["content"]) > MAX_COMMAND:
                return
            with self.lock:
                if e["id"] in self.seen:
                    return
            if self.digest(e) != e["id"] or not crypto.verify(self.other, bytes.fromhex(e["id"]), bytes.fromhex(e["sig"])):
                return
            c = json.loads(crypto.decrypt(e["content"], self.conversation))
            with self.lock:
                if e["id"] in self.seen:
                    return
                self.seen[e["id"]] = True
                if len(self.seen) > 5000:
                    del self.seen[next(iter(self.seen))]
        except (ValueError, KeyError, IndexError, TypeError, RecursionError):
            return
        if not isinstance(c, dict):
            return
        if e["kind"] == KEPT:
            self.tell({"command": c})
        elif c.get("do") == "talk":
            self.tell({"talk": c})
        elif c.get("do") == "hello" and time.monotonic() - self.answered > 0.5:
            self.answered = time.monotonic()
            self.tell({"seen": True})
            self.send(self.seal({"here": int(time.time() * 1000)}))


def main():
    lock = threading.Lock()

    def tell(m):
        with lock:
            try:
                print(json.dumps(m), flush=True)
            except OSError:
                os._exit(0)

    first = json.loads(sys.stdin.readline())
    if not re.fullmatch(r"[A-Za-z0-9_-]{43}", first["seed"]):
        sys.exit("no key")
    link = Link(base64.urlsafe_b64decode(first["seed"] + "="), first["relays"], tell)
    for line in sys.stdin:
        m = json.loads(line)
        try:
            if "say" in m:
                link.send(link.seal(m["say"]))
            else:
                link.leave(m["state"], int(m["at"]), str(m.get("name", "state")))
        except ValueError:
            tell({"problem": "large"})
    os._exit(0)


if __name__ == "__main__":
    main()
