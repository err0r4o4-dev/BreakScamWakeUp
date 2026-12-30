"""Runs against fake servers on this machine. Never reaches Deepgram, a model, or the backend."""
import asyncio
from datetime import datetime, timezone
import json
import pathlib
import re
import sys
import unittest
from unittest import mock

import aiohttp
from aiohttp import web
from aiohttp.test_utils import TestServer
from livekit import rtc

from worker import analyzer, main
from worker.analyzer import AnalyzerDown, Gateway, Opinion
from worker.backend import Backend, Refused, Unreachable
from worker.speech import Deepgram, TranscriberDown

ROOT = pathlib.Path(__file__).resolve().parents[2]
TURNS = [{"speaker": "caller", "text": "สวัสดี"}]


class ServerTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.seen, self.respond = [], lambda request: web.Response()
        app = web.Application()
        app.router.add_route("*", "/{path:.*}", self.handle)
        self.server = TestServer(app)
        await self.server.start_server()
        self.addAsyncCleanup(self.server.close)
        self.http = aiohttp.ClientSession()
        self.addAsyncCleanup(self.http.close)
        self.base = str(self.server.make_url("")).rstrip("/")

    async def handle(self, request):
        self.seen.append((request.method, request.path, request.headers.get("Authorization"), await request.text()))
        result = self.respond(request)
        return await result if asyncio.iscoroutine(result) else result


class GatewayTest(ServerTest):
    def gateway(self):
        with mock.patch.dict("os.environ", {"NINEROUTER_BASE_URL": f"{self.base}/v1", "NINEROUTER_API_KEY": "key", "SCAM_MODEL": "m"}):
            return Gateway(self.http)

    def answer(self, content):
        self.respond = lambda _: web.json_response({"choices": [{"message": {"content": content}}]})

    async def test_asks_what_the_benchmark_asked(self):
        self.answer('{"risk": "high", "tactics": ["fear"]}')
        opinion = await self.gateway().analyze(TURNS)
        self.assertEqual((opinion.risk, opinion.tactics), ("high", ["fear"]))
        method, path, key, body = self.seen[0]
        body = json.loads(body)
        self.assertEqual((method, path, key), ("POST", "/v1/chat/completions", "Bearer key"))
        self.assertEqual((body["model"], body["max_tokens"], body["stream"]), ("m", 2000, False))
        self.assertEqual([m["role"] for m in body["messages"]], ["system", "user"])
        self.assertEqual(body["messages"][0]["content"], analyzer.PROMPT.read_text(encoding="utf-8"))
        self.assertEqual(json.loads(body["messages"][1]["content"]), TURNS)

    async def test_unusable_answers_are_unknown(self):
        for content in ("", "low", '{"risk": "HIGH", "tactics": []}', '{"risk": "low"}', None,
                        '{"risk": "low", "tactics": ["fear", "fear"]}', '{"risk": "low", "tactics": [], "note": "x"}'):
            self.answer(content)
            opinion = await self.gateway().analyze(TURNS)
            self.assertEqual((opinion.risk, opinion.tactics), ("unknown", []), content)

    async def test_a_slow_answer_is_unknown(self):
        answered = asyncio.Event()

        async def slow():
            await answered.wait()
            return web.Response()
        self.respond = lambda _: slow()
        with mock.patch.object(analyzer, "TIMEOUT", 1):  # long enough for the request to arrive on a busy machine
            self.assertEqual((await self.gateway().analyze(TURNS)).risk, "unknown")
        answered.set()
        self.assertEqual(len(self.seen), 1)

    async def test_gateway_failure_is_not_an_opinion(self):
        for status in (302, 401, 429, 500):
            self.respond = lambda _, status=status: web.Response(status=status, headers={"Location": "/elsewhere"})
            with self.assertRaises(AnalyzerDown):
                await self.gateway().analyze(TURNS)
        self.assertEqual({path for _, path, *_ in self.seen}, {"/v1/chat/completions"})
        await self.server.close()
        with self.assertRaises(AnalyzerDown):
            await self.gateway().analyze(TURNS)

    async def test_gateway_429_parses_retry_after(self):
        self.respond = lambda _: web.Response(status=429, headers={"Retry-After": "12"})
        with self.assertRaises(AnalyzerDown) as ctx:
            await self.gateway().analyze(TURNS)
        self.assertEqual(ctx.exception.retry_after, 12.0)

        self.respond = lambda _: web.Response(status=429)
        with self.assertRaises(AnalyzerDown) as ctx_none:
            await self.gateway().analyze(TURNS)
        self.assertIsNone(ctx_none.exception.retry_after)

        for raw in ("inf", "-inf", "nan"):
            self.respond = lambda _, raw=raw: web.Response(status=429, headers={"Retry-After": raw})
            with self.assertRaises(AnalyzerDown) as ctx_bad:
                await self.gateway().analyze(TURNS)
            self.assertIsNone(ctx_bad.exception.retry_after, raw)

    def test_parse_retry_after_edge_cases(self):
        now = datetime(2026, 12, 30, 12, 0, 0, tzinfo=timezone.utc)
        self.assertEqual(analyzer.parse_retry_after("0", now=now), 0.0)
        self.assertEqual(analyzer.parse_retry_after("-5", now=now), 0.0)
        self.assertEqual(analyzer.parse_retry_after("Wed, 21 Oct 2015 07:28:00 GMT", now=now), 0.0)
        self.assertEqual(analyzer.parse_retry_after("45", now=now), 45.0)
        self.assertEqual(analyzer.parse_retry_after("3600", now=now), 3600.0)
        for bad in ("inf", "+inf", "-inf", "Infinity", "nan", "NaN", "not-a-date", "", None):
            self.assertIsNone(analyzer.parse_retry_after(bad, now=now), bad)

    async def test_refuses_a_gateway_elsewhere(self):
        with mock.patch.dict("os.environ", {"NINEROUTER_BASE_URL": "https://example.com/v1", "NINEROUTER_API_KEY": "key"}):
            with self.assertRaises(ValueError):
                Gateway(self.http)


class BackendTest(ServerTest):
    async def test_reports(self):
        backend = Backend(self.http, self.base, "call-1", "token")
        await backend.status(True)
        await backend.status(False)
        await backend.assess(3, Opinion("high", ["fear"], 12), "m", "v1")
        self.assertEqual([(m, p, t, json.loads(b)) for m, p, t, b in self.seen], [
            ("PUT", "/internal/v1/calls/call-1/analysis-status", "Bearer token", {"status": "active"}),
            ("PUT", "/internal/v1/calls/call-1/analysis-status", "Bearer token", {"status": "unavailable"}),
            ("POST", "/internal/v1/calls/call-1/assessments", "Bearer token",
             {"sequence": 3, "risk": "high", "tactics": ["fear"], "model": "m", "promptVersion": "v1", "latencyMs": 12})])

    async def test_errors(self):
        backend = Backend(self.http, self.base, "call-1", "token")
        for status, error in ((401, Refused), (404, Refused), (409, Refused), (422, Unreachable), (500, Unreachable), (302, Unreachable)):
            self.respond = lambda _, status=status: web.Response(status=status)
            with self.assertRaises(error):
                await backend.status(True)
        await self.server.close()
        with self.assertRaises(Unreachable):
            await backend.status(True)

    async def test_never_sends_the_token_unencrypted_to_another_machine(self):
        with self.assertRaises(ValueError):
            Backend(self.http, "http://192.168.1.2:8080", "call-1", "token")


class DeepgramTest(ServerTest):
    """Speaks the provider's protocol, as the installed plugin understands it."""

    async def frames(self, count=120):  # 6 seconds, past the first usage report
        for _ in range(count):
            yield rtc.AudioFrame.create(16000, 1, 800)
            await asyncio.sleep(0)

    def transcriber(self):
        return Deepgram(self.http, api_key="key", base_url=f"{self.base}/v1/listen")

    async def test_transcribes_without_letting_the_provider_keep_audio(self):
        self.received, self.query, self.auth = 0, None, None

        async def serve(request):
            self.query, self.auth = dict(request.query), request.headers["Authorization"]
            ws = web.WebSocketResponse()
            await ws.prepare(request)
            async for message in ws:
                if message.type == aiohttp.WSMsgType.BINARY:
                    self.received += len(message.data)
                elif json.loads(message.data)["type"] == "CloseStream":
                    await ws.send_json({"type": "Results", "is_final": True, "speech_final": True, "start": 0, "duration": 1,
                                        "metadata": {"request_id": "r"}, "channel": {"alternatives": [
                                            {"transcript": "สวัสดีครับ", "confidence": 1, "words": []}]}})
                    break
            await ws.close()
            return ws

        self.respond = serve
        heard = [text async for text in self.transcriber().listen(self.frames())]
        self.assertIn("", heard)
        self.assertEqual([t for t in heard if t], ["สวัสดีครับ"])
        self.assertEqual(self.received, 120 * 1600)
        self.assertEqual(self.auth, "Token key")
        self.assertEqual({k: self.query[k] for k in ("model", "language", "mip_opt_out", "sample_rate")},
                         {"model": "nova-3", "language": "th", "mip_opt_out": "true", "sample_rate": "16000"})

    async def test_failure_is_raised_at_once(self):
        self.respond = lambda _: web.Response(status=401)
        with self.assertRaises(TranscriberDown):
            async for _ in self.transcriber().listen(self.frames()):
                self.fail("claimed to work")
        self.assertEqual(len(self.seen), 1)


class ContractTest(unittest.TestCase):
    def test_codes_match_the_contract(self):
        spec = (ROOT / "docs" / "openapi.yaml").read_text(encoding="utf-8")
        for name, codes in (("RiskLevel", analyzer.RISKS), ("Tactic", analyzer.TACTICS)):
            block = re.search(rf"\n    {name}:\n      type: string\n      enum:\n((?:      - .*\n)+)", spec)[1]
            self.assertEqual(set(re.findall(r"- (\S+)", block)), codes)

    def test_reads_answers_as_the_benchmark_did(self):
        sys.path.insert(0, str(ROOT / "ai-worker" / "benchmark"))
        self.addCleanup(sys.path.pop, 0)
        import predict
        self.assertEqual((predict.PROMPT, predict.TIMEOUT, predict.MAX_TOKENS),
                         (analyzer.PROMPT, analyzer.TIMEOUT, analyzer.MAX_TOKENS))
        for content in ('{"risk": "low", "tactics": []}', '```json\n{"risk": "high", "tactics": ["fear"]}\n```', "{}", "[]", "x", None, 1,
                        '{"risk": "low", "tactics": "fear"}', '{"risk": ["low"], "tactics": []}', '{"risk": "low", "tactics": [[]]}'):
            expected = predict.parse(content)
            self.assertEqual(analyzer.parse(content), expected and (expected["risk"], expected["tactics"]), content)

    def test_backend_sends_work_to_this_worker(self):
        rooms = (ROOT / "backend" / "internal" / "rooms" / "livekit.go").read_text(encoding="utf-8")
        self.assertIn(f'WorkerName = "{main.AGENT_NAME}"', rooms)


class StartTest(unittest.TestCase):
    def test_refuses_to_start_outside_development_or_without_keys(self):
        for env in ({}, {"APP_ENV": "production"}, {"APP_ENV": "development"}):
            with mock.patch.dict("os.environ", env, clear=True), self.assertRaises(SystemExit):
                main.main()


if __name__ == "__main__":
    unittest.main()
