# Run: python3 -m unittest discover -s tests/phone -p '*_test.py'
import csv, hashlib, json, pathlib, sys, unittest
here = pathlib.Path(__file__).parent
sys.path.insert(0, str(here.parent.parent / "src"))
import phone_crypto as c
b = bytes.fromhex
nip44 = json.loads((here / "vectors/nip44.json").read_text())["v2"]


class Bip340(unittest.TestCase):
    def test_vectors(self):
        with open(here / "vectors/bip340.csv", newline="") as f:
            rows = list(csv.DictReader(f))
        self.assertGreater(len(rows), 14)
        for r in rows:
            with self.subTest(r["index"]):
                if r["secret key"]:
                    self.assertEqual(c.public_key(b(r["secret key"])), b(r["public key"]))
                    self.assertEqual(c.sign(b(r["secret key"]), b(r["message"]), b(r["aux_rand"])), b(r["signature"]))
                self.assertEqual(c.verify(b(r["public key"]), b(r["message"]), b(r["signature"])), r["verification result"] == "TRUE")


class Nip44(unittest.TestCase):
    def test_keys(self):
        for v in nip44["valid"]["get_conversation_key"]:
            self.assertEqual(c.conversation_key(b(v["sec1"]), b(v["pub2"])).hex(), v["conversation_key"])
        for v in nip44["invalid"]["get_conversation_key"]:
            with self.subTest(v["note"]), self.assertRaises(ValueError):
                c.conversation_key(b(v["sec1"]), b(v["pub2"]))
        m = nip44["valid"]["get_message_keys"]
        for v in m["keys"]:
            self.assertEqual([k.hex() for k in c._message_keys(b(m["conversation_key"]), b(v["nonce"]))], [v["chacha_key"], v["chacha_nonce"], v["hmac_key"]])

    def test_padding(self):
        for n, padded in nip44["valid"]["calc_padded_len"]:
            self.assertEqual(c.padded_length(n), padded)

    def test_messages(self):
        for v in nip44["valid"]["encrypt_decrypt"]:
            key = c.conversation_key(b(v["sec1"]), c.public_key(b(v["sec2"])))
            self.assertEqual(key.hex(), v["conversation_key"])
            self.assertEqual(c.encrypt(v["plaintext"], key, b(v["nonce"])), v["payload"])
            self.assertEqual(c.decrypt(v["payload"], key), v["plaintext"])
        for v in nip44["valid"]["encrypt_decrypt_long_msg"]:
            text = v["pattern"] * v["repeat"]
            sealed = c.encrypt(text, b(v["conversation_key"]), b(v["nonce"]))
            self.assertEqual(hashlib.sha256(sealed.encode()).hexdigest(), v["payload_sha256"])
            self.assertEqual(c.decrypt(sealed, b(v["conversation_key"])), text)

    def test_what_is_refused(self):
        for v in nip44["invalid"]["decrypt"]:
            with self.subTest(v["note"]), self.assertRaises(ValueError):
                c.decrypt(v["payload"], b(v["conversation_key"]))
        for text in ("", "x" * 65536):
            with self.assertRaises(ValueError):
                c.encrypt(text, bytes(32))


if __name__ == "__main__":
    unittest.main()
