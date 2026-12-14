"""A relying party for the WebAuthn VM test (webauthn-vm-test.nix, #819).

TEST ONLY. It keeps one user's credentials in memory and verifies every
answer on the server side with python-fido2: the client data's origin and
challenge, the RP ID hash, the signature, and the user-verified flag when
it asked for one. nginx on the test server proxies /rp/ to it.

  POST /rp/register/begin[?uv=required][&exclude=1]   -> creation options (JSON)
  POST /rp/register/complete                          <- PublicKeyCredential.toJSON()
  POST /rp/authenticate/begin[?uv=required]           -> request options (JSON)
  POST /rp/authenticate/complete                      <- PublicKeyCredential.toJSON()
  POST /rp/reset                                      forget every credential

A refused answer is 400 with the reason as text.
"""

import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from urllib.parse import parse_qs, urlparse

from fido2.server import Fido2Server
from fido2.webauthn import PublicKeyCredentialRpEntity, PublicKeyCredentialUserEntity

RP_ID = sys.argv[1]
PORT = int(sys.argv[2])

server = Fido2Server(PublicKeyCredentialRpEntity(id=RP_ID, name="vwebbrowser test RP"))
user = PublicKeyCredentialUserEntity(id=b"alice-id", name="alice", display_name="Alice")
credentials = []
states = {}


class Handler(BaseHTTPRequestHandler):
    def do_POST(self):
        url = urlparse(self.path)
        query = parse_qs(url.query)
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length) if length else b""
        uv = "required" if query.get("uv") == ["required"] else "discouraged"
        try:
            if url.path == "/rp/register/begin":
                # exclude=1: the credentials it has are excluded, as a site
                # does to stop a key being registered twice.
                known = credentials if query.get("exclude") == ["1"] else []
                options, states["register"] = server.register_begin(
                    user, known, user_verification=uv, authenticator_attachment="cross-platform"
                )
                self.answer(200, json.dumps(dict(options)))
            elif url.path == "/rp/register/complete":
                data = server.register_complete(states.pop("register"), json.loads(body))
                credentials.append(data.credential_data)
                self.answer(200, json.dumps({"credentials": len(credentials)}))
            elif url.path == "/rp/authenticate/begin":
                options, states["authenticate"] = server.authenticate_begin(credentials, user_verification=uv)
                self.answer(200, json.dumps(dict(options)))
            elif url.path == "/rp/authenticate/complete":
                server.authenticate_complete(states.pop("authenticate"), credentials, json.loads(body))
                self.answer(200, json.dumps({"verified": True}))
            elif url.path == "/rp/reset":
                credentials.clear()
                states.clear()
                self.answer(200, "{}")
            else:
                self.answer(404, "no such endpoint")
        except Exception as e:  # noqa: BLE001 - every refusal is the test's to read
            self.answer(400, f"{type(e).__name__}: {e}")

    def answer(self, status, text):
        data = text.encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json" if status == 200 else "text/plain")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)


HTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
