"""Authenticated DeepSeek catalog fixture for offline hatch testing."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import ssl
import sys


class Catalog(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path != "/models":
            self.send_error(404)
            return
        if self.headers.get("Authorization") != "Bearer " + os.environ["VELLUM_AIO_TEST_KEY"]:
            self.send_error(401)
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps({"data": [
            {"id": "deepseek-fixture", "name": "DeepSeek Fixture"},
            {
                "id": "deepseek-fixture-pro",
                "name": "DeepSeek Fixture Pro",
                "context_window": 1048576,
                "max_output_tokens": 393216,
            },
        ]}).encode())


certificate, key = sys.argv[1:]
server = ThreadingHTTPServer(("127.0.0.1", 443), Catalog)
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(certificate, key)
server.socket = tls.wrap_socket(server.socket, server_side=True)
server.serve_forever()
