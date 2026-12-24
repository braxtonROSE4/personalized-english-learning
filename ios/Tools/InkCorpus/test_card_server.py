import contextlib
import http.client
import tempfile
import threading
import unittest
from http.server import ThreadingHTTPServer
from pathlib import Path

from card_server import handler, publish, sha
from shelf import key


class ServerTests(unittest.TestCase):
    def test_one_protected_card(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fp, token = "a" * 24, "f" * 32
            raw = b"image fixture"
            image = root / sha(raw)
            image.write_bytes(raw)
            row = dict(word="test", fingerprint=fp, digest=sha(raw), cardCue="Test.")
            signer = key(root)
            dest = root / "server"
            publish([row], root, dest, signer)
            blob = (dest / fp).read_bytes()
            signer.public_key().verify(blob[4:68], bytes.fromhex(sha(blob[68:])))
            image.write_bytes(b"other")
            with self.assertRaises(ValueError):
                publish([row], root, dest, signer)
            with ThreadingHTTPServer(("127.0.0.1", 0), handler(dest, token)) as server:
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    for name, auth, status in [
                        (fp, "", 401),
                        ("b" * 24, token, 404),
                        ("../personal.key", token, 404),
                        (fp, token, 200),
                    ]:
                        with contextlib.closing(http.client.HTTPConnection(*server.server_address)) as c:
                            c.request("GET", "/cards/" + name, headers={"Authorization": "Bearer " + auth})
                            result = c.getresponse()
                            self.assertEqual(result.status, status)
                            if status == 200:
                                self.assertEqual(result.read(), blob)
                                self.assertIn("no-store", result.getheader("Cache-Control"))
                finally:
                    server.shutdown()
                    thread.join()
