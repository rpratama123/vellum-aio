"""Offline HTTPS fixture for supported first-party text APIs."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import ssl
import sys
from urllib.parse import urlsplit


DEEPSEEK_MODELS = [
    {"id": "deepseek-flash", "name": "DeepSeek Flash"},
    {
        "id": "deepseek-v4-pro",
        "name": "DeepSeek V4 Pro",
        "context_window": 1048576,
        "max_output_tokens": 393216,
    },
]
REPLY = "First-party usage fixture"
# Saturday, outside DeepSeek's peak hours.
CREATED = 1796436000


class FirstPartyHandler(BaseHTTPRequestHandler):
    def authorized(self):
        key = os.environ["VELLUM_AIO_TEST_KEY"]
        if self.headers["Host"] == "api.anthropic.com":
            valid = self.headers.get("x-api-key") == key
        else:
            valid = self.headers.get("Authorization") == "Bearer " + key
        if not valid:
            self.send_error(401)
        return valid

    def send_json(self, body):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(body).encode())

    def start_stream(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()

    def send_events(self, events):
        self.start_stream()
        for event in events:
            self.wfile.write(("event: " + event["type"] + "\n").encode())
            self.wfile.write(b"data: " + json.dumps(event).encode() + b"\n\n")

    def do_GET(self):
        if urlsplit(self.path).path not in ("/models", "/v1/models"):
            self.send_error(404)
        elif self.authorized():
            self.send_json({"data": DEEPSEEK_MODELS})

    def do_POST(self):
        if not self.authorized():
            return
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        path = urlsplit(self.path).path
        if path == "/v1/messages/count_tokens":
            self.send_json({"input_tokens": 1000})
            return
        if path == "/v1/messages":
            self.send_anthropic(body)
            return
        if path not in ("/chat/completions", "/api/paas/v4/chat/completions"):
            self.send_error(404)
            return

        if path == "/chat/completions":
            cache = {"prompt_cache_hit_tokens": 800, "prompt_cache_miss_tokens": 200}
        else:
            cache = {"prompt_tokens_details": {"cached_tokens": 800}}
        usage = {"prompt_tokens": 1000, "completion_tokens": 100, **cache}
        self.start_stream()
        for choices, token_usage in [
            ([{"index": 0, "delta": {"role": "assistant", "content": REPLY},
               "finish_reason": None}], None),
            ([{"index": 0, "delta": {}, "finish_reason": "stop"}], None),
            ([], usage),
        ]:
            chunk = {
                "id": "fixture",
                "object": "chat.completion.chunk",
                "created": CREATED,
                "model": body["model"],
                "choices": choices,
                "usage": token_usage,
            }
            self.wfile.write(b"data: " + json.dumps(chunk).encode() + b"\n\n")
        self.wfile.write(b"data: [DONE]\n\n")

    def send_anthropic(self, body):
        usage = {"input_tokens": 200, "cache_read_input_tokens": 800,
                 "cache_creation_input_tokens": 0, "output_tokens": 0}
        self.send_events([
            {"type": "message_start", "message": {
                "id": "msg_fixture", "type": "message", "role": "assistant",
                "model": body["model"], "content": [], "stop_reason": None,
                "stop_sequence": None, "usage": usage,
            }},
            {"type": "content_block_start", "index": 0,
             "content_block": {"type": "text", "text": ""}},
            {"type": "content_block_delta", "index": 0,
             "delta": {"type": "text_delta", "text": REPLY}},
            {"type": "content_block_stop", "index": 0},
            {"type": "message_delta", "delta": {"stop_reason": "end_turn"},
             "usage": {"output_tokens": 100}},
            {"type": "message_stop"},
        ])


certificate, key = sys.argv[1:]
server = ThreadingHTTPServer(("127.0.0.1", 443), FirstPartyHandler)
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(certificate, key)
server.socket = tls.wrap_socket(server.socket, server_side=True)
server.serve_forever()
