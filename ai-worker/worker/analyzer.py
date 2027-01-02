"""Asks the model how risky a conversation is. Never logs what was said."""
import asyncio
import email.utils
import json
import math
import os
import pathlib
import re
import time
from dataclasses import dataclass
from datetime import datetime, timezone
from typing import Protocol

import aiohttp

from .net import is_local

# The prompt that was measured is the prompt that runs. Change it there, as a new file, and measure again.
PROMPT = pathlib.Path(__file__).resolve().parents[1] / "benchmark" / "prompts" / "v1.md"
TIMEOUT = 30
MAX_TOKENS = 2000
# Must match RiskLevel and Tactic in docs/openapi.yaml (checked by a test).
RISKS = frozenset({"unknown", "low", "medium", "high", "critical"})
TACTICS = frozenset({"impersonate_authority", "impersonate_relative", "fear", "urgency", "secrecy", "isolation",
                     "trust_building", "money_request", "credential_request", "remote_access", "investment_offer"})


class AnalyzerDown(Exception):
    """The provider cannot serve requests now."""

    def __init__(self, message: str = "", retry_after: float | None = None):
        super().__init__(message)
        self.retry_after = retry_after


def parse_retry_after(value: str | None, now: datetime | None = None) -> float | None:
    """Parse an HTTP Retry-After header (seconds or HTTP-date) into non-negative seconds."""
    if not value:
        return None
    text = value.strip()
    if not text:
        return None
    try:
        seconds = float(text)
        return max(0.0, seconds) if math.isfinite(seconds) else None
    except ValueError:
        pass
    try:
        target = email.utils.parsedate_to_datetime(text)
    except (TypeError, ValueError):
        return None
    if target.tzinfo is None:
        target = target.replace(tzinfo=timezone.utc)
    ref = now or datetime.now(timezone.utc)
    return max(0.0, (target - ref).total_seconds())


@dataclass(frozen=True)
class Opinion:
    risk: str
    tactics: list[str]
    latency_ms: int


class Analyzer(Protocol):
    model: str
    prompt_version: str

    async def analyze(self, turns: list[dict[str, str]]) -> Opinion:
        """One request, never retried. An unusable answer is `unknown`. Raises AnalyzerDown."""


def parse(content):
    """Return (risk, tactics), or None when the output breaks the schema."""
    if not isinstance(content, str):
        return None
    fenced = re.fullmatch(r"\s*```(?:json)?\s*(.*?)\s*```\s*", content, re.S)
    try:
        value = json.loads(fenced[1] if fenced else content)
    except ValueError:
        return None
    if not isinstance(value, dict) or set(value) != {"risk", "tactics"}:
        return None
    risk, tactics = value["risk"], value["tactics"]
    if not (isinstance(risk, str) and risk in RISKS and isinstance(tactics, list)
            and all(isinstance(t, str) and t in TACTICS for t in tactics) and len(set(tactics)) == len(tactics)):
        return None
    return risk, tactics


class Gateway:
    """The local 9router gateway. Development with synthetic conversations only."""

    def __init__(self, http: aiohttp.ClientSession):
        base = os.environ.get("NINEROUTER_BASE_URL", "http://localhost:20128/v1").rstrip("/")
        if not is_local(base):
            raise ValueError("NINEROUTER_BASE_URL must point to this machine")
        self._url, self._key, self._http = f"{base}/chat/completions", os.environ["NINEROUTER_API_KEY"], http
        self._prompt = PROMPT.read_text(encoding="utf-8")
        self.model, self.prompt_version = os.environ.get("SCAM_MODEL", "LLM-Model"), PROMPT.stem

    async def analyze(self, turns):
        body = {"model": self.model, "stream": False, "max_tokens": MAX_TOKENS, "messages": [
            {"role": "system", "content": self._prompt},
            {"role": "user", "content": json.dumps(turns, ensure_ascii=False)}]}
        start, output = time.perf_counter(), None
        try:
            async with self._http.post(self._url, json=body, headers={"Authorization": f"Bearer {self._key}"},
                                       allow_redirects=False, timeout=aiohttp.ClientTimeout(total=TIMEOUT)) as response:
                if response.status != 200:
                    retry_after = parse_retry_after(response.headers.get("Retry-After")) if response.status == 429 else None
                    raise AnalyzerDown(f"HTTP {response.status}", retry_after=retry_after)
                reply = json.loads(await response.read())
                output = parse(reply["choices"][0]["message"]["content"])
        except asyncio.TimeoutError:
            pass
        except aiohttp.ClientError as error:
            raise AnalyzerDown(type(error).__name__) from None
        except (ValueError, LookupError, TypeError):
            pass
        risk, tactics = output or ("unknown", [])
        return Opinion(risk, tactics, round((time.perf_counter() - start) * 1000))
