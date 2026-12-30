"""What Nostr messages need, with only Python's own library: BIP-340 signatures
and NIP-44 (version 2) encryption. Checked against both standards' vectors.

Python's integers don't run in constant time. Nobody but the user's own
programs can time this, and those could read the key itself."""
import base64
import hashlib
import hmac
import secrets
import struct

P = 2**256 - 2**32 - 977
N = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
G = (0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798,
     0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8)


def _double(p):
    x, y, z = p
    if not y:
        return (0, 1, 0)
    s = 4 * x * y * y % P
    m = 3 * x * x % P
    nx = (m * m - 2 * s) % P
    return (nx, (m * (s - nx) - 8 * pow(y, 4, P)) % P, 2 * y * z % P)


def _add(p, q):
    if not p[2]:
        return q
    if not q[2]:
        return p
    z1, z2 = p[2] * p[2] % P, q[2] * q[2] % P
    u1, u2 = p[0] * z2 % P, q[0] * z1 % P
    s1, s2 = p[1] * z2 * q[2] % P, q[1] * z1 * p[2] % P
    if u1 == u2:
        return _double(p) if s1 == s2 else (0, 1, 0)
    h, r = u2 - u1, s2 - s1
    h2 = h * h % P
    h3, v = h * h2 % P, u1 * h2 % P
    x = (r * r - h3 - 2 * v) % P
    return (x, (r * (v - x) - s1 * h3) % P, h * p[2] * q[2] % P)


def _times(point, k):
    out, p = (0, 1, 0), (point[0], point[1], 1)
    while k:
        if k & 1:
            out = _add(out, p)
        p = _double(p)
        k >>= 1
    return out


def _flat(p):
    if not p[2]:
        return None
    i = pow(p[2], -1, P)
    return (p[0] * i * i % P, p[1] * i * i * i % P)


def _lift(x):
    if x >= P:
        raise ValueError("not a point")
    c = (pow(x, 3, P) + 7) % P
    y = pow(c, (P + 1) // 4, P)
    if y * y % P != c:
        raise ValueError("not a point")
    return (x, y if y % 2 == 0 else P - y)


def _hash(tag, data):
    t = hashlib.sha256(tag.encode()).digest()
    return hashlib.sha256(t + t + data).digest()


def _secret(key):
    d = int.from_bytes(key, "big")
    if len(key) != 32 or not 0 < d < N:
        raise ValueError("not a key")
    return d


def public_key(key):
    return _flat(_times(G, _secret(key)))[0].to_bytes(32, "big")


def sign(key, message, aux=None):
    d = _secret(key)
    x, y = _flat(_times(G, d))
    if y % 2:
        d = N - d
    px = x.to_bytes(32, "big")
    mask = int.from_bytes(_hash("BIP0340/aux", secrets.token_bytes(32) if aux is None else aux), "big")
    k = int.from_bytes(_hash("BIP0340/nonce", (d ^ mask).to_bytes(32, "big") + px + message), "big") % N
    if not k:
        raise ValueError("no nonce")
    rx, ry = _flat(_times(G, k))
    if ry % 2:
        k = N - k
    r = rx.to_bytes(32, "big")
    e = int.from_bytes(_hash("BIP0340/challenge", r + px + message), "big") % N
    return r + ((k + e * d) % N).to_bytes(32, "big")


def verify(public, message, signature):
    if len(public) != 32 or len(signature) != 64:
        return False
    r, s = int.from_bytes(signature[:32], "big"), int.from_bytes(signature[32:], "big")
    if r >= P or s >= N:
        return False
    try:
        point = _lift(int.from_bytes(public, "big"))
    except ValueError:
        return False
    e = int.from_bytes(_hash("BIP0340/challenge", signature[:32] + public + message), "big") % N
    got = _flat(_add(_times(G, s), _times(point, N - e)))
    return got is not None and got[1] % 2 == 0 and got[0] == r


def conversation_key(key, public):
    shared = _flat(_times(_lift(int.from_bytes(public, "big")), _secret(key)))
    return hmac.digest(b"nip44-v2", shared[0].to_bytes(32, "big"), "sha256")


def _chacha20(key, nonce, data):
    start = struct.unpack("<16I", b"expand 32-byte k" + key + b"\0\0\0\0" + nonce)
    out = bytearray()
    m = 0xFFFFFFFF
    turns = ((0, 4, 8, 12), (1, 5, 9, 13), (2, 6, 10, 14), (3, 7, 11, 15),
             (0, 5, 10, 15), (1, 6, 11, 12), (2, 7, 8, 13), (3, 4, 9, 14)) * 10
    for n in range(0, len(data), 64):
        s = list(start)
        s[12] = n // 64
        w = s[:]
        for a, b, c, d in turns:
            wa, wb, wc, wd = w[a], w[b], w[c], w[d]
            wa = wa + wb & m; wd ^= wa; wd = (wd << 16 | wd >> 16) & m
            wc = wc + wd & m; wb ^= wc; wb = (wb << 12 | wb >> 20) & m
            wa = wa + wb & m; wd ^= wa; wd = (wd << 8 | wd >> 24) & m
            wc = wc + wd & m; wb ^= wc; wb = (wb << 7 | wb >> 25) & m
            w[a], w[b], w[c], w[d] = wa, wb, wc, wd
        block = data[n:n + 64]
        stream = struct.pack("<16I", *[x + y & m for x, y in zip(w, s)])[:len(block)]
        out += (int.from_bytes(block, "big") ^ int.from_bytes(stream, "big")).to_bytes(len(block), "big")
    return bytes(out)


def _message_keys(conversation, nonce):
    out = last = b""
    for i in range(1, 4):
        last = hmac.digest(conversation, last + nonce + bytes([i]), "sha256")
        out += last
    return out[:32], out[32:44], out[44:76]


def padded_length(n):
    if n <= 32:
        return 32
    power = 1 << (n - 1).bit_length()
    chunk = 32 if power <= 256 else power // 8
    return chunk * ((n - 1) // chunk + 1)


def encrypt(text, conversation, nonce=None):
    data = text.encode()
    if not 1 <= len(data) <= 65535:
        raise ValueError("too long, or empty")
    nonce = secrets.token_bytes(32) if nonce is None else nonce
    key, iv, mac = _message_keys(conversation, nonce)
    sealed = _chacha20(key, iv, struct.pack(">H", len(data)) + data + bytes(padded_length(len(data)) - len(data)))
    return base64.b64encode(b"\2" + nonce + sealed + hmac.digest(mac, nonce + sealed, "sha256")).decode()


def decrypt(payload, conversation):
    if not 132 <= len(payload) <= 87472 or payload[0] == "#":
        raise ValueError("not a message")
    raw = base64.b64decode(payload, validate=True)
    if len(raw) < 99 or raw[0] != 2:
        raise ValueError("not a message")
    nonce, sealed, tag = raw[1:33], raw[33:-32], raw[-32:]
    key, iv, mac = _message_keys(conversation, nonce)
    if not hmac.compare_digest(hmac.digest(mac, nonce + sealed, "sha256"), tag):
        raise ValueError("changed on the way")
    text = _chacha20(key, iv, sealed)
    n = struct.unpack(">H", text[:2])[0]
    if not n or len(text) != 2 + padded_length(n):
        raise ValueError("bad padding")
    return text[2:2 + n].decode()
