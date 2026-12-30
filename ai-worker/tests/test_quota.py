import unittest
from unittest import mock

from aiohttp import web

from tests.test_providers import ServerTest
from worker import quota
from worker.quota import UNKNOWN, check_deepgram, check_ninerouter, format_report


class QuotaTest(ServerTest):
    async def test_check_success_without_guessing_missing_fields(self):
        def handle(request):
            if request.path == "/v1/projects":
                return web.json_response({"projects": [{"project_id": "proj-1"}]})
            if request.path == "/v1/projects/proj-1/balances":
                return web.json_response({"balances": [{"amount": 195.5, "units": "usd"}]})
            if request.path == "/v1/models":
                return web.json_response({"data": []})
            return web.Response(status=404)

        self.respond = handle
        dg = await check_deepgram(self.http, "dg-secret-key", self.base)
        nr = await check_ninerouter(self.http, "nr-secret-key", f"{self.base}/v1")

        self.assertEqual((dg.status, dg.remaining, dg.limit, dg.reset), ("เช็กได้", "195.50 USD", UNKNOWN, UNKNOWN))
        self.assertEqual((nr.status, nr.remaining, nr.limit, nr.reset), ("เช็กได้", UNKNOWN, UNKNOWN, UNKNOWN))
        # Never calls model completion or audio endpoints.
        self.assertEqual([p for _, p, *_ in self.seen], ["/v1/projects", "/v1/projects/proj-1/balances", "/v1/models"])

    async def test_invalid_key_hides_key_and_error_body(self):
        self.respond = lambda _: web.Response(status=401, text="secret-provider-error-body")
        dg = await check_deepgram(self.http, "dg-secret-key", self.base)
        nr = await check_ninerouter(self.http, "nr-secret-key", f"{self.base}/v1")
        report = format_report([dg, nr])

        self.assertEqual(dg.status, "key ผิดหรือไม่มีสิทธิ์")
        self.assertEqual(nr.status, "key ผิดหรือไม่มีสิทธิ์")
        for secret in ("dg-secret-key", "nr-secret-key", "secret-provider-error-body"):
            self.assertNotIn(secret, report)

    async def test_429_rate_limited(self):
        self.respond = lambda r: web.Response(
            status=429,
            text="upstream-quota-details",
            headers={"Retry-After": "45"} if r.path.startswith("/v1/projects") else {},
        )
        dg = await check_deepgram(self.http, "dg-secret-key", self.base)
        nr = await check_ninerouter(self.http, "nr-secret-key", f"{self.base}/v1")
        report = format_report([dg, nr])

        self.assertEqual((dg.status, dg.reset), ("ถูกจำกัดคำขอ (429)", "อีก 45 วินาที"))
        self.assertEqual((nr.status, nr.reset), ("ถูกจำกัดคำขอ (429)", UNKNOWN))
        self.assertNotIn("upstream-quota-details", report)

    async def test_unreachable_provider(self):
        await self.server.close()
        dg = await check_deepgram(self.http, "dg-secret-key", self.base)
        nr = await check_ninerouter(self.http, "nr-secret-key", f"{self.base}/v1")

        self.assertEqual(dg.status, "เชื่อมต่อไม่ได้")
        self.assertEqual(nr.status, "เชื่อมต่อไม่ได้")

    async def test_malformed_json_list_and_non_json_responses(self):
        for body in ("[]", "not-json"):
            self.respond = lambda _, body=body: web.Response(status=200, text=body, content_type="application/json")
            dg = await check_deepgram(self.http, "dg-secret-key", self.base)
            nr = await check_ninerouter(self.http, "nr-secret-key", f"{self.base}/v1")
            self.assertEqual((dg.status, dg.remaining, dg.limit, dg.reset), ("คำตอบผิดรูปแบบ", UNKNOWN, UNKNOWN, UNKNOWN), body)
            self.assertEqual((nr.status, nr.remaining, nr.limit, nr.reset), ("คำตอบผิดรูปแบบ", UNKNOWN, UNKNOWN, UNKNOWN), body)

        for body in ("[]", "<html>bad</html>"):
            def handle(request, body=body):
                if request.path == "/v1/projects":
                    return web.json_response({"projects": [{"project_id": "proj-1"}]})
                return web.Response(status=200, text=body)

            self.respond = handle
            dg = await check_deepgram(self.http, "dg-secret-key", self.base)
            self.assertEqual((dg.status, dg.remaining, dg.limit, dg.reset), ("คำตอบผิดรูปแบบ", UNKNOWN, UNKNOWN, UNKNOWN), body)

    async def test_malformed_balances_and_amount_types(self):
        bad_payloads = [
            {"balances": "not-a-list"},
            {"balances": [123]},
            {"balances": [{"amount": "not-a-number", "units": "usd"}]},
            {"balances": [{"amount": None, "units": "usd"}]},
            {"balances": [{"amount": True, "units": "usd"}]},
            {"balances": [{"units": "usd"}]},
        ]
        for payload in bad_payloads:
            def handle(request, payload=payload):
                if request.path == "/v1/projects":
                    return web.json_response({"projects": [{"project_id": "proj-1"}]})
                return web.json_response(payload)

            self.respond = handle
            dg = await check_deepgram(self.http, "dg-secret-key", self.base)
            self.assertEqual((dg.status, dg.remaining, dg.limit, dg.reset), ("คำตอบผิดรูปแบบ", UNKNOWN, UNKNOWN, UNKNOWN), payload)

    async def test_429_with_retry_after_inf_does_not_crash(self):
        self.respond = lambda _: web.Response(status=429, headers={"Retry-After": "inf"})
        dg = await check_deepgram(self.http, "dg-secret-key", self.base)
        nr = await check_ninerouter(self.http, "nr-secret-key", f"{self.base}/v1")
        self.assertEqual((dg.status, dg.reset), ("ถูกจำกัดคำขอ (429)", UNKNOWN))
        self.assertEqual((nr.status, nr.reset), ("ถูกจำกัดคำขอ (429)", UNKNOWN))

    async def test_one_provider_failure_still_reports_other_provider(self):
        def handle(request):
            if request.path == "/v1/projects":
                return web.Response(status=200, text="[]", content_type="application/json")
            if request.path == "/v1/models":
                return web.json_response({"data": []})
            return web.Response(status=404)

        self.respond = handle
        env = {
            "DEEPGRAM_API_KEY": "dg-key",
            "NINEROUTER_API_KEY": "nr-key",
            "NINEROUTER_BASE_URL": f"{self.base}/v1",
        }
        with mock.patch.dict("os.environ", env, clear=False), mock.patch.object(quota, "DEEPGRAM_BASE_URL", self.base):
            items = await quota.run()

        by_provider = {item.provider: item for item in items}
        self.assertEqual(by_provider["Deepgram"].status, "คำตอบผิดรูปแบบ")
        self.assertEqual(by_provider["9router"].status, "เช็กได้")
