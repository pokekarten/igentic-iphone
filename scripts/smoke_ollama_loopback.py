#!/usr/bin/env python3
"""Opt-in real CLI transport test using only a synthetic loopback fixture.

This binds port 11434 itself (and fails if another service already owns it).
It must never be used to qualify an actual model or provider.
"""
import argparse
import http.server
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import unittest


class Fixture(http.server.BaseHTTPRequestHandler):
    seen = []
    mode = "ok"

    def log_message(self, *_):
        pass

    def do_GET(self):
        self.seen.append(("GET", self.path))
        self.send_error(404)

    def do_POST(self):
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.seen.append((self.path, request))
        if self.mode == "redirect":
            self.send_response(307)
            self.send_header("Location", "http://127.0.0.1:11434/redirected")
            self.end_headers()
            return
        if self.mode == "http500":
            self.send_error(500)
            return
        reply = {"model": "qwen3:4b", "done": True,
                 "response": "UNEXPECTED" if self.mode == "wrong" else "PONG"}
        body = b"x" * 65537 if self.mode == "oversize" else json.dumps(reply).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try:
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass


class LoopbackTests(unittest.TestCase):
    binary: Path

    def test_synthetic_transport(self):
        # Bind before any CLI dispatch: do not contact an existing daemon.
        server = http.server.HTTPServer(("127.0.0.1", 11434), Fixture)
        self.addCleanup(server.server_close)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)
        for mode in ("ok", "redirect", "http500", "wrong", "oversize", "nonfixture"):
            with self.subTest(mode=mode), tempfile.TemporaryDirectory() as state:
                Fixture.mode = mode
                Fixture.seen.clear()
                task = ("Nicht vorgesehener Auftrag" if mode == "nonfixture" else
                        "Synthetischer Ollama-Test: Antworte nur mit PONG.")

                def run(*args, data=None, code=0):
                    # Even a hostile inherited proxy must not receive the request.
                    env = dict(os.environ)
                    env.update(http_proxy="http://127.0.0.1:1", HTTP_PROXY="http://127.0.0.1:1",
                               ALL_PROXY="http://127.0.0.1:1", all_proxy="http://127.0.0.1:1",
                               NO_PROXY="", no_proxy="")
                    result = subprocess.run([str(self.binary), *args], input=data, text=True,
                                            capture_output=True, timeout=15, env=env)
                    self.assertEqual(result.returncode, code, "unexpected CLI exit status")
                    return result.stdout

                ticket = json.loads(run("ki-begin", state, data=task))
                task_id = ticket["taskId"]
                journal = Path(state) / "host-ki-exchange-v1.json"
                before = journal.read_bytes()
                receipt = run("ki-run-ollama-probe", state, task_id, "qwen3:4b",
                              code=0 if mode == "ok" else 4)
                if mode == "ok":
                    review = json.loads(run("ki-review", state))
                    self.assertEqual(review["id"].lower(), task_id)
                    self.assertEqual(review["answer"], "PONG")
                    self.assertNotIn("PONG", receipt)
                else:
                    self.assertEqual(receipt, "")
                    self.assertEqual(journal.read_bytes(), before)
                if mode == "nonfixture":
                    self.assertEqual(Fixture.seen, [])
                else:
                    self.assertEqual(len(Fixture.seen), 1)
                    path, request = Fixture.seen[0]
                    self.assertEqual(path, "/api/generate")
                    self.assertEqual(request["prompt"], ticket["prompt"])
                    self.assertNotIn(task_id, json.dumps(request))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    args = parser.parse_args()
    LoopbackTests.binary = args.binary.resolve(strict=True)
    unittest.main(argv=[__file__], verbosity=2)
