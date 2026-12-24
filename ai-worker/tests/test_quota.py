import unittest

from aiohttp import web

from tests.test_providers import ServerTest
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
