import asyncio
import unittest

from worker.analyzer import AnalyzerDown, Opinion
from worker.backend import Refused, Unreachable
from worker.monitor import Monitor, Timing

FAST = Timing(heartbeat=0.02, startup=0.5, between_requests=0, model_retry=0.01, model_retry_max=0.02, repeat_report=0.005,
              unreachable=0.1)


class FakeAnalyzer:
    model, prompt_version = "m", "v1"

    def __init__(self):
        self.asked, self.answers, self.gate = [], [], None
        self.running = self.most_running = 0

    async def analyze(self, turns):
        self.asked.append([t["text"] for t in turns])
        self.running += 1
        self.most_running = max(self.most_running, self.running)
        try:
            if self.gate:
                await self.gate.wait()
            answer = self.answers.pop(0) if self.answers else "low"
            if isinstance(answer, Exception):
                raise answer
            return Opinion(answer, [], 1)
        finally:
            self.running -= 1


class FakeBackend:
    def __init__(self):
        self.statuses, self.results, self.error, self.result_errors = [], [], None, []

    async def status(self, available):
        if self.error:
            raise self.error
        self.statuses.append(available)

    async def assess(self, sequence, opinion, model, prompt_version):
        if self.result_errors:
            raise self.result_errors.pop(0)
        self.results.append((sequence, opinion.risk))


class MonitorTest(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.analyzer, self.backend = FakeAnalyzer(), FakeBackend()
        self.monitor = Monitor(self.analyzer, self.backend, FAST)
        self.running = asyncio.create_task(self.monitor.run())
        self.addAsyncCleanup(self.stop)
        await asyncio.sleep(0)

    async def stop(self):
        self.running.cancel()
        await asyncio.gather(self.running, return_exceptions=True)

    async def until(self, condition):
        async with asyncio.timeout(2):
            while not condition():
                await asyncio.sleep(0.002)

    async def test_says_nothing_until_the_caller_is_heard(self):
        self.monitor.speech("user", "")
        await asyncio.sleep(0.05)
        self.assertEqual(self.backend.statuses, [])
        self.monitor.speech("caller", "")
        await self.until(lambda: len(self.backend.statuses) >= 3)  # and then keeps reporting
        self.assertEqual(set(self.backend.statuses), {True})
        self.assertEqual(self.analyzer.asked, [])

    async def test_gives_up_when_the_caller_is_never_heard(self):
        await self.until(lambda: self.backend.statuses)
        self.assertEqual(self.backend.statuses[0], False)

    async def test_sends_the_whole_conversation_one_request_at_a_time(self):
        self.analyzer.gate = asyncio.Event()
        self.monitor.speech("caller", "a")
        await self.until(lambda: self.analyzer.asked)
        self.monitor.speech("user", " b ")
        self.monitor.speech("caller", "c")
        await asyncio.sleep(0.03)
        self.assertEqual(self.analyzer.asked, [["a"]])
        self.analyzer.gate.set()
        await self.until(lambda: len(self.backend.results) == 2)
        self.assertEqual(self.analyzer.asked, [["a"], ["a", "b", "c"]])
        self.assertEqual(self.backend.results, [(1, "low"), (2, "low")])
        self.assertEqual(self.analyzer.most_running, 1)

    async def test_forgets_the_oldest_words_of_a_very_long_call(self):
        self.monitor.speech("caller", "first")
        self.monitor.speech("caller", "x" * Monitor.MAX_CHARS)
        await self.until(lambda: self.analyzer.asked)
        self.assertEqual([len(t) for t in self.analyzer.asked[-1]], [Monitor.MAX_CHARS])

    async def test_speech_failure_is_reported_and_recovers(self):
        for speaker in ("caller", "user"):
            self.monitor.speech("caller", "")
            await self.until(lambda: self.backend.statuses[-1:] == [True])
            self.monitor.speech_failed(speaker)
            await self.until(lambda: self.backend.statuses[-1] is False)
            self.monitor.speech(speaker, "")
            await self.until(lambda: self.backend.statuses[-1] is True)

    async def test_caller_who_leaves_is_not_reported_as_heard(self):
        self.monitor.speech("caller", "")
        await self.until(lambda: self.backend.statuses)
        self.monitor.speech_ended("caller")
        await self.until(lambda: self.backend.statuses[-1] is False)

    async def test_model_failure_is_reported_and_the_same_words_are_tried_again(self):
        self.analyzer.answers = [AnalyzerDown("HTTP 500"), AnalyzerDown("HTTP 500"), "high"]
        self.monitor.speech("caller", "a")
        await self.until(lambda: self.backend.results)
        self.assertIn(False, self.backend.statuses)
        self.assertEqual(self.backend.results, [(1, "high")])
        await self.until(lambda: self.backend.statuses[-1] is True)

    async def test_a_result_survives_a_short_backend_failure(self):
        self.backend.result_errors = [Unreachable("x"), Unreachable("x")]
        self.monitor.speech("caller", "a")
        await self.until(lambda: self.backend.results == [(1, "low")])

    async def test_leaves_when_refused(self):
        self.monitor.speech("caller", "a")
        await self.until(lambda: self.backend.results)
        self.backend.error = Refused("HTTP 401")
        await asyncio.wait_for(self.running, 1)
        self.assertEqual(self.monitor._turns, [])

    async def test_leaves_when_a_result_is_refused(self):
        self.backend.result_errors = [Refused("HTTP 401")]
        self.monitor.speech("caller", "a")
        await asyncio.wait_for(self.running, 1)

    async def test_stops_listening_when_the_backend_stays_away(self):
        self.monitor.speech("caller", "")
        self.backend.error = Unreachable("x")
        await asyncio.wait_for(self.running, 1)

    async def test_429_respects_retry_after_and_keeps_call_alive(self):
        sleeps = []
        orig_sleep = asyncio.sleep

        async def fake_sleep(delay):
            sleeps.append(delay)
            await orig_sleep(0)

        with unittest.mock.patch("worker.monitor.asyncio.sleep", side_effect=fake_sleep):
            self.analyzer.answers = [
                AnalyzerDown("HTTP 429", retry_after=0.05),
                AnalyzerDown("HTTP 429", retry_after=None),
                "low",
            ]
            self.monitor.speech("caller", "a")
            await self.until(lambda: self.backend.results)
            self.assertIn(False, self.backend.statuses)
            self.assertEqual(self.backend.results, [(1, "low")])
            self.assertFalse(self.running.done())
            self.assertIn(0.05, sleeps)
            self.assertIn(FAST.model_retry, sleeps)


if __name__ == "__main__":
    unittest.main()
