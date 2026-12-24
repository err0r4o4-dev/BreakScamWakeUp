"""Checks remaining quota/balance of Deepgram and 9router without sending audio or model requests."""
import asyncio
import json
import os
from dataclasses import dataclass

import aiohttp

from .analyzer import parse_retry_after
from .net import is_local

UNKNOWN = "ไม่ทราบ"
TIMEOUT = 10
DEEPGRAM_BASE_URL = "https://api.deepgram.com"


@dataclass(frozen=True)
class QuotaInfo:
    provider: str
    status: str
    remaining: str = UNKNOWN
    limit: str = UNKNOWN
    reset: str = UNKNOWN


def _format_reset(headers) -> str:
    if retry := parse_retry_after(headers.get("Retry-After")):
        return f"อีก {round(retry)} วินาที"
    for key in ("X-RateLimit-Reset", "X-RateLimit-Reset-Requests"):
        if val := headers.get(key):
            return str(val)
    return UNKNOWN


def _format_header_quota(headers) -> tuple[str, str, str]:
    remaining = UNKNOWN
    for key in ("X-RateLimit-Remaining", "X-RateLimit-Remaining-Requests"):
        if val := headers.get(key):
            remaining = str(val)
            break
    limit = UNKNOWN
    for key in ("X-RateLimit-Limit", "X-RateLimit-Limit-Requests"):
        if val := headers.get(key):
            limit = str(val)
            break
    return remaining, limit, _format_reset(headers)


def _error_quota(provider: str, status: int, headers) -> QuotaInfo:
    if status in (401, 403):
        return QuotaInfo(provider, "key ผิดหรือไม่มีสิทธิ์")
    if status == 429:
        return QuotaInfo(provider, "ถูกจำกัดคำขอ (429)", reset=_format_reset(headers))
    return QuotaInfo(provider, f"ผิดพลาด (HTTP {status})")


async def check_deepgram(http: aiohttp.ClientSession, api_key: str, base_url: str = DEEPGRAM_BASE_URL) -> QuotaInfo:
    if not api_key:
        return QuotaInfo("Deepgram", "ไม่ได้ตั้งค่า DEEPGRAM_API_KEY")
    base = base_url.rstrip("/")
    headers = {"Authorization": f"Token {api_key}"}
    timeout = aiohttp.ClientTimeout(total=TIMEOUT)
    try:
        async with http.get(f"{base}/v1/projects", headers=headers, allow_redirects=False, timeout=timeout) as resp:
            if resp.status != 200:
                return _error_quota("Deepgram", resp.status, resp.headers)
            projects = json.loads(await resp.read()).get("projects") or []
            if not projects:
                return QuotaInfo("Deepgram", "เช็กได้ (ไม่พบโปรเจกต์)")
            project_id = projects[0]["project_id"]

        async with http.get(f"{base}/v1/projects/{project_id}/balances", headers=headers, allow_redirects=False, timeout=timeout) as resp:
            if resp.status != 200:
                return _error_quota("Deepgram", resp.status, resp.headers)
            balances = json.loads(await resp.read()).get("balances") or []
            _, limit, reset = _format_header_quota(resp.headers)
            if not balances:
                return QuotaInfo("Deepgram", "เช็กได้", remaining=UNKNOWN, limit=limit, reset=reset)
            totals: dict[str, float] = {}
            for item in balances:
                unit = str(item.get("units") or "").upper() or "UNITS"
                totals[unit] = totals.get(unit, 0.0) + float(item.get("amount", 0.0))
            remaining = ", ".join(f"{amount:.2f} {unit}" for unit, amount in totals.items())
            return QuotaInfo("Deepgram", "เช็กได้", remaining=remaining, limit=limit, reset=reset)
    except (aiohttp.ClientError, asyncio.TimeoutError, ValueError, KeyError, TypeError):
        return QuotaInfo("Deepgram", "เชื่อมต่อไม่ได้")


async def check_ninerouter(http: aiohttp.ClientSession, api_key: str, base_url: str | None = None) -> QuotaInfo:
    if not api_key:
        return QuotaInfo("9router", "ไม่ได้ตั้งค่า NINEROUTER_API_KEY")
    base = (base_url or os.environ.get("NINEROUTER_BASE_URL", "http://localhost:20128/v1")).rstrip("/")
    if not is_local(base):
        return QuotaInfo("9router", "NINEROUTER_BASE_URL ต้องชี้มาที่เครื่องนี้เท่านั้น")
    headers = {"Authorization": f"Bearer {api_key}"}
    timeout = aiohttp.ClientTimeout(total=TIMEOUT)
    try:
        async with http.get(f"{base}/models", headers=headers, allow_redirects=False, timeout=timeout) as resp:
            if resp.status != 200:
                return _error_quota("9router", resp.status, resp.headers)
            remaining, limit, reset = _format_header_quota(resp.headers)
            return QuotaInfo("9router", "เช็กได้", remaining=remaining, limit=limit, reset=reset)
    except (aiohttp.ClientError, asyncio.TimeoutError):
        return QuotaInfo("9router", "เชื่อมต่อไม่ได้")


def format_report(items: list[QuotaInfo]) -> str:
    lines = []
    for item in items:
        lines.append(f"[{item.provider}] สถานะ: {item.status} | ยอดเหลือ: {item.remaining} | ขีดจำกัด: {item.limit} | รีเซ็ต: {item.reset}")
    return "\n".join(lines)


async def run() -> list[QuotaInfo]:
    deepgram_key = os.environ.get("DEEPGRAM_API_KEY", "")
    ninerouter_key = os.environ.get("NINEROUTER_API_KEY", "")
    async with aiohttp.ClientSession() as http:
        return list(await asyncio.gather(
            check_deepgram(http, deepgram_key),
            check_ninerouter(http, ninerouter_key),
        ))


def main():
    print(format_report(asyncio.run(run())))


if __name__ == "__main__":
    main()
