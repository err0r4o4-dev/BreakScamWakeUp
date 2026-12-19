"""Runs against a fake gateway on this machine. Never reaches a real model."""
import contextlib
import io
import json
import os
import pathlib
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from unittest import mock

import dataset
import evaluate
import predict

GOOD = '{"risk": "high", "tactics": ["fear"]}'
KEY = "fake-key-for-tests"


class FakeGateway(BaseHTTPRequestHandler):
    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.requests.append((self.path, self.headers["Authorization"], body))
        status, content = self.server.reply(len(self.server.requests))
        payload = content if isinstance(content, bytes) else json.dumps(
            {"model": "upstream-a", "choices": [{"message": {"content": content}}]}).encode()
        with contextlib.suppress(OSError):  # the client has gone away in the timeout test
            self.send_response(status)
            if status == 307:
                self.send_header("Location", "/elsewhere")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    def log_message(self, *args):
        pass


class PredictTest(unittest.TestCase):
    def setUp(self):
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), FakeGateway)
        self.server.requests, self.server.reply = [], lambda n: (200, GOOD)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.out = pathlib.Path(tmp.name, "run.jsonl")
        env = mock.patch.dict(os.environ, {
            "NINEROUTER_API_KEY": KEY, "SCAM_MODEL": "test-model",
            "NINEROUTER_BASE_URL": f"http://127.0.0.1:{self.server.server_port}/v1"})
        env.start()
        self.addCleanup(env.stop)

    def run_cli(self, *args):
        self.printed = io.StringIO()
        with contextlib.redirect_stdout(self.printed), contextlib.redirect_stderr(self.printed):
            return predict.main([str(self.out), *args])

    def rows(self):
        return [json.loads(line) for line in self.out.read_text(encoding="utf-8").splitlines()]

    def test_default_run_sends_nothing(self):
        self.assertEqual(self.run_cli(), 0)
        self.assertEqual(self.server.requests, [])
        self.assertFalse(self.out.exists())
        self.assertIn("155", self.printed.getvalue())

    def test_request_has_only_the_conversation_so_far(self):
        self.assertEqual(self.run_cli("--send", "2"), 0)
        conv = next(c for c in dataset.load() if c["split"] == "dev")
        for n, (path, auth, body) in enumerate(self.server.requests, 1):
            self.assertEqual((path, auth), ("/v1/chat/completions", f"Bearer {KEY}"))
            self.assertEqual(body["model"], "test-model")
            self.assertEqual([m["role"] for m in body["messages"]], ["system", "user"])
            self.assertEqual(json.loads(body["messages"][1]["content"]), sum(conv["windows"][:n], []))
            self.assertNotIn(conv["id"], json.dumps(body))
            self.assertNotIn(conv["title"], json.dumps(body, ensure_ascii=False))

    def test_limit_then_resume_completes_a_file_evaluate_accepts(self):
        self.assertEqual(self.run_cli("--send", "3"), 0)
        self.assertEqual((len(self.server.requests), len(self.rows())), (3, 3))
        self.assertEqual(self.run_cli("--send", "999"), 0)
        self.assertEqual(len(self.server.requests), 155)
        convs = [c for c in dataset.load() if c["split"] == "dev"]
        result = evaluate.evaluate(convs, evaluate.check_predictions(convs, self.rows()))
        self.assertEqual(result["scam"]["warnedEver"]["count"], 20)
        self.assertEqual(self.rows()[0]["servedModel"], "upstream-a")

    def test_bad_output_is_recorded_as_unknown_once(self):
        self.server.reply = lambda n: (200, ["not json", '{"risk": "LOW", "tactics": []}', None][n - 1])
        self.assertEqual(self.run_cli("--send", "3"), 0)
        self.assertEqual([(r["risk"], r["status"]) for r in self.rows()], [("unknown", "invalid")] * 3)
        self.assertEqual(len(self.server.requests), 3)

    def test_http_error_stops_without_recording_or_retrying(self):
        self.server.reply = lambda n: (200, GOOD) if n == 1 else (429, b"secret upstream detail")
        self.assertEqual(self.run_cli("--send", "5"), 1)
        self.assertEqual((len(self.server.requests), len(self.rows())), (2, 1))
        self.assertIn("429", self.printed.getvalue())
        self.assertNotIn("secret upstream detail", self.printed.getvalue())

    def test_redirect_is_not_followed(self):
        self.server.reply = lambda n: (307, b"")
        self.assertEqual(self.run_cli("--send", "1"), 1)
        self.assertEqual(len(self.server.requests), 1)

    def test_timeouts_become_unknown_and_stop_after_three(self):
        def slow(n):
            time.sleep(0.4)
            return 200, GOOD
        self.server.reply = slow
        with mock.patch.object(predict, "TIMEOUT", 0.1):
            self.assertEqual(self.run_cli("--send", "9"), 1)
        self.assertEqual([(r["risk"], r["status"]) for r in self.rows()], [("unknown", "timeout")] * 3)
        self.assertEqual(len(self.server.requests), 3)

    def test_refuses_to_mix_runs(self):
        self.run_cli("--send", "1")
        with mock.patch.dict(os.environ, {"SCAM_MODEL": "other-model"}):
            self.assertEqual(self.run_cli("--send", "1"), 2)
        self.assertEqual(self.run_cli("--split", "test", "--send", "1"), 2)
        self.assertEqual(len(self.server.requests), 1)

    def test_refuses_remote_gateway_or_missing_key(self):
        for env in ({"NINEROUTER_BASE_URL": "http://example.com/v1"}, {"NINEROUTER_API_KEY": ""}):
            with mock.patch.dict(os.environ, env):
                self.assertEqual(self.run_cli("--send", "1"), 2)
        self.assertEqual(self.server.requests, [])

    def test_key_is_never_printed_or_saved(self):
        self.run_cli("--send", "1")
        saved = "".join(p.read_text(encoding="utf-8") for p in self.out.parent.iterdir())
        self.assertNotIn(KEY, saved + self.printed.getvalue())


class ParseTest(unittest.TestCase):
    def test_accepts_plain_or_fenced_json(self):
        for text in (GOOD, f"```json\n{GOOD}\n```"):
            self.assertEqual(predict.parse(text), {"risk": "high", "tactics": ["fear"]})

    def test_rejects_everything_else(self):
        for text in (None, "", "[]", "high", f"Sure! {GOOD}", '{"risk": "high"}',
                     '{"risk": "high", "tactics": ["made_up"]}', '{"risk": "high", "tactics": [], "call": "191"}'):
            self.assertIsNone(predict.parse(text), text)

    def test_prompt_lists_every_allowed_value(self):
        prompt = predict.PROMPT.read_text(encoding="utf-8")
        for value in dataset.RISKS + dataset.TACTICS:
            self.assertIn(f"- `{value}`:", prompt)


if __name__ == "__main__":
    unittest.main()
