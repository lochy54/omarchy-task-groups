# The helper against a relay of our own that misbehaves.
import base64, hashlib, json, pathlib, socket, struct, subprocess, sys, threading, time, unittest
here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent.parent / "src"))
import phone_crypto as c, phone_link as l
SEED = b"\7" * 32
TEXT = base64.urlsafe_b64encode(SEED).decode().rstrip("=")


def frame(data, kind=1, last=True):
    n = len(data)
    return bytes([(0x80 if last else 0) | kind]) + (bytes([n]) if n < 126 else b"\x7e" + struct.pack(">H", n)) + data


def event(message, key=hashlib.sha256(SEED + b"phone").digest(), kind=30078):
    pc = c.public_key(hashlib.sha256(SEED + b"pc").digest())
    e = {"pubkey": c.public_key(key).hex(), "created_at": int(time.time()), "kind": kind, "tags": [["d", "x"]], "content": c.encrypt(json.dumps(message), c.conversation_key(key, pc))}
    e["id"] = l.Link.digest(e)
    e["sig"] = c.sign(key, bytes.fromhex(e["id"])).hex()
    return e


class Relay:
    def __init__(self, act):
        self.s = socket.create_server(("127.0.0.1", 0))
        self.url, self.act, self.visits = f"ws://127.0.0.1:{self.s.getsockname()[1]}", act, 0
        threading.Thread(target=self.run, daemon=True).start()

    def run(self):
        while True:
            try:
                k, _ = self.s.accept()
            except OSError:
                return
            self.visits += 1
            head = b""
            while b"\r\n\r\n" not in head:
                head += k.recv(1)
            key = next(x.split(": ")[1] for x in head.decode().split("\r\n") if x.startswith("Sec-WebSocket-Key"))
            accept = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest())
            k.sendall(b"HTTP/1.1 101 OK\r\nSec-WebSocket-Accept: " + accept + b"\r\n\r\n")
            self.act(k, self.visits)


def start(*urls):
    p = subprocess.Popen([str(here.parent.parent / "src/phone_link.py")], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    p.stdin.write(json.dumps({"seed": TEXT, "relays": urls}) + "\n")
    p.stdin.flush()
    return p


class Helper(unittest.TestCase):
    def test_only_what_the_phone_signed_gets_through(self):
        good, changed, other = event({"id": "good"}), event({"id": "changed"}), event({"id": "other"}, b"\5" * 32)
        changed["created_at"] += 1
        forged = {**event({"id": "forged"}), "sig": "0" * 128}
        posing = {**other, "pubkey": good["pubkey"]}
        junk = [b"", b"{", b"[]", b"[" * 60000, b'["EVENT","all"]', b'["EVENT","all",{}]', b'["EVENT","all",{"pubkey":1}]', b'["NOTICE","x"]', b"\xff\xfe"]

        def act(k, visit):
            for e in (changed, other, forged, posing):
                k.sendall(frame(json.dumps(["EVENT", "all", e]).encode()))
            for j in junk:
                k.sendall(frame(j))
            whole = json.dumps(["EVENT", "all", good]).encode()
            k.sendall(frame(whole[:50], 1, False) + frame(b"hi", 9) + frame(whole[50:], 0))
            k.sendall(frame(whole))
            time.sleep(.5)
            k.sendall(frame(json.dumps(["EVENT", "all", event({"id": "end"})]).encode()))
        p = start(Relay(act).url)
        got = []
        while not got or got[-1] != {"command": {"id": "end"}}:
            got.append(json.loads(p.stdout.readline()))
        self.assertEqual(got, [{"relays": 1}, {"command": {"id": "good"}}, {"command": {"id": "end"}}])
        p.stdin.close()
        self.assertEqual(p.wait(3), 0)
        p.stdout.close()

    def test_a_relay_that_sends_too_much_or_hangs_up_is_tried_again(self):
        def act(k, visit):
            if visit == 1:
                k.sendall(b"\x81\x7f" + struct.pack(">Q", 2**40))
            elif visit == 2:
                k.close()
            else:
                k.sendall(frame(json.dumps(["EVENT", "all", event({"id": "end"})]).encode()))
        p = start(Relay(act).url)
        while json.loads(p.stdout.readline()) != {"command": {"id": "end"}}:
            pass
        p.stdin.close()
        self.assertEqual(p.wait(3), 0)
        p.stdout.close()

    def test_a_talk_goes_both_ways_and_each_list_is_left_again(self):
        got, back = [], threading.Event()

        def act(k, visit):
            k.sendall(frame(json.dumps(["EVENT", "all", event({"do": "talk", "q": "one"}, kind=20078)]).encode()))
            k.settimeout(3)
            try:
                while len(got) < (4 if visit == 1 else 6):
                    head = k.recv(2, socket.MSG_WAITALL)
                    n = head[1] & 127
                    if n == 126:
                        n = struct.unpack(">H", k.recv(2, socket.MSG_WAITALL))[0]
                    mask, body = k.recv(4, socket.MSG_WAITALL), k.recv(n, socket.MSG_WAITALL)
                    m = json.loads(bytes(b ^ mask[i % 4] for i, b in enumerate(body)))
                    if m[0] == "EVENT":
                        key = hashlib.sha256(SEED + b"phone").digest()
                        text = json.loads(c.decrypt(m[1]["content"], c.conversation_key(key, bytes.fromhex(m[1]["pubkey"]))))
                        got.append((m[1]["kind"], m[1]["tags"][:1], text))
            except (OSError, IndexError):
                pass
            k.close()
            if visit == 2:
                back.set()
        p = start(Relay(act).url)
        self.assertEqual([json.loads(p.stdout.readline()) for _ in range(2)], [{"relays": 1}, {"talk": {"do": "talk", "q": "one"}}])
        now = int(time.time())
        for m in ({"state": {"notes": []}, "at": now, "name": "rest"}, {"state": {"tasks": []}, "at": now, "name": "state"}, {"say": {"answer": 1}}, {"say": {"answer": 2}}):
            p.stdin.write(json.dumps(m) + "\n")
        p.stdin.flush()
        self.assertTrue(back.wait(8))
        rest, state = (30078, [["d", "rest"]], {"notes": []}), (30078, [["d", "state"]], {"tasks": []})
        self.assertEqual(got, [rest, state, (20078, [], {"answer": 1}), (20078, [], {"answer": 2}), rest, state])
        p.stdin.close()
        p.wait(3)
        p.stdout.close()

    def test_no_plain_connection_leaves_this_computer(self):
        for url in ("ws://example.com", "http://example.com", "file:///etc/passwd"):
            with self.assertRaises(l.Closed):
                l.WebSocket(url)


if __name__ == "__main__":
    unittest.main()
