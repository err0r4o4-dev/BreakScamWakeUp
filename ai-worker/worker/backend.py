"""Reports to the Go backend, which decides what happens. Results never include what was said."""
import asyncio

import aiohttp

from .analyzer import Opinion
from .net import is_local

TIMEOUT = aiohttp.ClientTimeout(total=5)


class Refused(Exception):
    """This worker is no longer wanted on the call."""


class Unreachable(Exception):
    """The backend did not confirm the report. Repeating it is safe."""


class Backend:
    def __init__(self, http: aiohttp.ClientSession, base: str, call_id: str, token: str):
        if not (is_local(base) or base.startswith("https://")):
            raise ValueError("API_URL must use https or point to this machine")
        self._http, self._token = http, token
        self._call = f"{base.rstrip('/')}/internal/v1/calls/{call_id}"

    async def status(self, available: bool):
        await self._send("PUT", "analysis-status", {"status": "active" if available else "unavailable"})

    async def assess(self, sequence: int, opinion: Opinion, model: str, prompt_version: str):
        await self._send("POST", "assessments", {
            "sequence": sequence, "risk": opinion.risk, "tactics": opinion.tactics, "model": model,
            "promptVersion": prompt_version, "latencyMs": opinion.latency_ms})

    async def _send(self, method, path, body):
        try:
            async with self._http.request(method, f"{self._call}/{path}", json=body, timeout=TIMEOUT, allow_redirects=False,
                                          headers={"Authorization": f"Bearer {self._token}"}) as response:
                status = response.status
        except (aiohttp.ClientError, asyncio.TimeoutError) as error:
            raise Unreachable(type(error).__name__) from None
        if status in (401, 404, 409):
            raise Refused(f"HTTP {status}")
        if status >= 300:
            raise Unreachable(f"HTTP {status}")
