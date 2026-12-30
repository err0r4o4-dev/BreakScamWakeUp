"""Follows one call: collects what was said, asks for opinions, and reports honestly whether it can listen."""
import asyncio
import logging
import math
import time
from dataclasses import dataclass

from .analyzer import Analyzer, AnalyzerDown
from .backend import Backend, Refused, Unreachable

log = logging.getLogger("worker")


@dataclass(frozen=True)
class Timing:
    heartbeat: float = 5  # the backend gives up after 15 (workerTimeout)
    startup: float = 25  # the backend gives up after 30 (workerStartTimeout)
    between_requests: float = 3
    model_retry: float = 10
    model_retry_max: float = 60
    retry_after_max: float = 600
    repeat_report: float = 1
    # Without the backend the user can neither see nor stop the analysis, so it must not go on.
    unreachable: float = 30


class Monitor:
    MAX_CHARS = 20_000

    def __init__(self, analyzer: Analyzer, backend: Backend, timing: Timing = Timing()):
        self._analyzer, self._backend, self._timing = analyzer, backend, timing
        self._turns: list[dict[str, str]] = []
        self._new_speech, self._changed = asyncio.Event(), asyncio.Event()
        self._heard: set[str] = set()
        self._failed: set[str] = set()
        self._model_down = False

    def speech(self, speaker: str, text: str):
        """Empty text means the speech provider works but has nothing to report."""
        if speaker not in self._heard or speaker in self._failed:
            self._heard.add(speaker)
            self._failed.discard(speaker)
            self._changed.set()
        if text := text.strip():
            self._turns.append({"speaker": speaker, "text": text})
            while sum(len(t["text"]) for t in self._turns) > self.MAX_CHARS and len(self._turns) > 1:
                self._turns.pop(0)
            self._new_speech.set()

    def speech_failed(self, speaker: str):
        self._failed.add(speaker)
        self._changed.set()

    def speech_ended(self, speaker: str):
        """The speaker left, or is reconnecting."""
        self._heard.discard(speaker)
        self._failed.discard(speaker)
        self._changed.set()

    @property
    def available(self) -> bool | None:
        """None until the caller's side is known to work."""
        if self._failed or self._model_down:
            return False
        return True if "caller" in self._heard else None

    async def run(self):
        """Returns when the worker must leave the call."""
        tasks = [asyncio.create_task(self._report()), asyncio.create_task(self._analyze())]
        try:
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
        except Refused:
            pass
        finally:
            for task in tasks:
                task.cancel()
            await asyncio.gather(*tasks, return_exceptions=True)
            self._turns.clear()

    async def _report(self):
        started = reached = time.monotonic()
        while True:
            self._changed.clear()
            if self.available is not None or time.monotonic() - started >= self._timing.startup:
                try:
                    await self._backend.status(self.available is True)
                    reached = time.monotonic()
                except Unreachable as error:
                    log.warning("backend did not take the status: %s", error)
                    if time.monotonic() - reached >= self._timing.unreachable:
                        return
                    await asyncio.sleep(self._timing.repeat_report)
                    continue
            else:
                reached = time.monotonic()
            try:
                await asyncio.wait_for(self._changed.wait(), self._timing.heartbeat)
            except asyncio.TimeoutError:
                pass

    async def _analyze(self):
        sequence, retry = 0, self._timing.model_retry
        while True:
            await self._new_speech.wait()
            self._new_speech.clear()
            try:
                opinion = await self._analyzer.analyze(list(self._turns))
            except AnalyzerDown as error:
                log.warning("model unavailable: %s", error)
                self._set_model_down(True)
                retry_after = error.retry_after if error.retry_after is not None and math.isfinite(error.retry_after) else None
                if retry_after is not None:
                    wait = min(max(retry_after, self._timing.model_retry), self._timing.retry_after_max)
                else:
                    wait = retry
                    retry = min(retry * 2, self._timing.model_retry_max)
                await asyncio.sleep(wait)
                self._new_speech.set()
                continue
            retry = self._timing.model_retry
            self._set_model_down(False)
            sequence += 1
            await self._submit(sequence, opinion)
            await asyncio.sleep(self._timing.between_requests)

    def _set_model_down(self, value: bool):
        if self._model_down != value:
            self._model_down = value
            self._changed.set()

    async def _submit(self, sequence, opinion):
        # The backend drops a sequence it already has, so repeating is safe.
        for attempt in range(3):
            try:
                return await self._backend.assess(sequence, opinion, self._analyzer.model, self._analyzer.prompt_version)
            except Unreachable as error:
                log.warning("backend did not take the result: %s", error)
                await asyncio.sleep(self._timing.repeat_report)
