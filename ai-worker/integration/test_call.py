"""A whole analyzed call against the LiveKit server in infra/compose.yaml and the real Go API.

Speech to text and the model are fakes, so nothing leaves this machine and no quota is used.
Needs Go, port 8080 free, and the variables of backend/README.md.
"""
import asyncio
import io
import json
import logging
import os
import pathlib
import subprocess
import tempfile
import unittest

import aiohttp
import numpy as np
from livekit import rtc

from worker import main
from worker.analyzer import AnalyzerDown, Opinion
from worker.speech import TranscriberDown

BACKEND = pathlib.Path(__file__).resolve().parents[2] / "backend"
API = "http://127.0.0.1:8080"
LOUD, QUIET = 12000, 3000  # the caller and the user, told apart by volume


def volume(frame):
    return int(np.abs(np.frombuffer(frame.data, np.int16).astype(int)).max())


class FakeTranscriber:
    """Says which voice it hears, so a mixed or swapped stream shows."""
    broken = False

    async def listen(self, frames):
        count = 0
        async for frame in frames:
            if FakeTranscriber.broken:
                raise TranscriberDown("broken by the test")
            if volume(frame) < QUIET / 2:
                continue
            count += 1
            if count % 50 == 0:
                yield "loud voice" if volume(frame) > (LOUD + QUIET) / 2 else "quiet voice"


class FakeAnalyzer:
    model, prompt_version = "fake", "v1"
    broken = False
    asked = []

    async def analyze(self, turns):
        if FakeAnalyzer.broken:
            raise AnalyzerDown("broken by the test")
        FakeAnalyzer.asked.append(turns)
        return Opinion("high" if len(turns) >= 4 else "low", ["urgency"] if len(turns) >= 4 else [], 1)


async def entry(ctx):
    async with aiohttp.ClientSession() as http:
        await main.follow_call(ctx, http, FakeTranscriber(), FakeAnalyzer())


class Person:
    """Joins a room, talks at one volume, and notes how loud the others are."""

    @classmethod
    async def join(cls, access, level):
        self = cls()
        self.heard, self.room, self.tasks, self.gone = [], rtc.Room(), [], asyncio.Event()
        self.room.on("track_subscribed", lambda track, *_: self.tasks.append(asyncio.create_task(self.hear(track))))
        self.room.on("disconnected", lambda *_: self.gone.set())
        await self.room.connect(access["url"], access["token"])
        source = rtc.AudioSource(48000, 1)
        await self.room.local_participant.publish_track(
            rtc.LocalAudioTrack.create_audio_track("mic", source), rtc.TrackPublishOptions(source=rtc.TrackSource.SOURCE_MICROPHONE))
        self.tasks.append(asyncio.create_task(self.talk(source, level)))
        return self

    async def talk(self, source, level):
        tone = (np.sin(np.arange(4800) * 2 * np.pi * 440 / 48000) * level).astype(np.int16).tobytes()
        while True:
            await source.capture_frame(rtc.AudioFrame(tone, 48000, 1, 4800))

    async def hear(self, track):
        async for event in rtc.AudioStream(track):
            self.heard.append(volume(event.frame))

    def others(self):
        return {p.identity for p in self.room.remote_participants.values()}

    def agents(self):
        return [p for p in self.room.remote_participants.values() if p.kind == rtc.ParticipantKind.PARTICIPANT_KIND_AGENT]

    async def leave(self):
        for task in self.tasks:
            task.cancel()
        await self.room.disconnect()


class CallTest(unittest.IsolatedAsyncioTestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.bin, cls.suffix = tmp.name, ".exe" if os.name == "nt" else ""
        for name in ("api", "devcall"):
            subprocess.run(["go", "build", "-o", f"{cls.bin}/{name}{cls.suffix}", f"./cmd/{name}"], cwd=BACKEND, check=True)

    async def asyncSetUp(self):
        FakeTranscriber.broken = FakeAnalyzer.broken = False
        FakeAnalyzer.asked = []
        self.user_token = "integration-user-token-" + "x" * 32
        env = {**os.environ, "APP_ENV": "development", "DEV_USER_TOKEN": self.user_token}
        self.api_log = open(f"{self.bin}/{self._testMethodName}.log", "w+", encoding="utf-8")
        self.addCleanup(self.api_log.close)
        self.api = subprocess.Popen([f"{self.bin}/api{self.suffix}"], env=env, stdout=self.api_log, stderr=self.api_log)
        self.addCleanup(self.api.wait)
        self.addCleanup(self.api.kill)
        self.http = aiohttp.ClientSession()
        self.addAsyncCleanup(self.http.close)
        self.worker_log = io.StringIO()
        handler = logging.StreamHandler(self.worker_log)
        logging.basicConfig(level=logging.INFO, handlers=[handler], force=True)
        self.server = main.make_server(entry)
        self.worker = asyncio.create_task(main.serve(self.server))
        self.addAsyncCleanup(self.stop_worker)

        access = json.loads(subprocess.run([f"{self.bin}/devcall{self.suffix}"], env=env, check=True, capture_output=True).stdout)
        await self.until(self.ready, "the API is ready")
        self.caller = await Person.join(access, LOUD)
        self.addAsyncCleanup(self.caller.leave)
        self.path = None
        await self.until(self.ringing, "the call rings")
        _, access = await self.request("POST", "/answer")
        self.user = await Person.join(access, QUIET)
        self.addAsyncCleanup(self.user.leave)

    async def stop_worker(self):
        self.worker.cancel()
        await asyncio.gather(self.worker, return_exceptions=True)

    async def until(self, condition, what, seconds=20):
        try:
            async with asyncio.timeout(seconds):
                while not await condition():
                    await asyncio.sleep(0.1)
        except TimeoutError:
            self.api_log.seek(0)
            self.fail(f"never happened: {what}\n{self.worker_log.getvalue()[-3000:]}\n{self.api_log.read()[-1500:]}")

    async def request(self, method, path="", base=None):
        async with self.http.request(method, API + (base or self.path) + path,
                                     headers={"Authorization": f"Bearer {self.user_token}"}) as response:
            return response.status, await response.json() if response.status in (200, 202) else None

    async def ready(self):
        try:
            async with self.http.get(f"{API}/readyz") as response:
                return response.status == 200 and self.server.worker_info.http_port is not None and self.server.id != "unregistered"
        except aiohttp.ClientError:
            return False

    async def ringing(self):
        _, body = await self.request("GET", base="/v1/calls")
        if body["items"]:
            self.path = f"/v1/calls/{body['items'][0]['id']}"
        return self.path is not None

    async def shows(self, status, risk=None):
        async def check():
            _, body = await self.request("GET")
            return body["call"]["analysisStatus"] == status and risk in (None, body["call"]["currentRisk"])
        await self.until(check, f"analysis {status}, risk {risk}", 30)

    async def still_talking(self):
        """Both people hear each other now, whatever happened to the analysis."""
        self.user.heard.clear()
        self.caller.heard.clear()

        async def both():
            return max(self.user.heard, default=0) > LOUD / 2 and max(self.caller.heard, default=0) > QUIET / 2
        await self.until(both, "both sides hear each other")
        _, body = await self.request("GET")
        self.assertEqual(body["call"]["status"], "active")

    async def test_risk_appears_during_the_call_and_stop_means_stop(self):
        await self.still_talking()
        self.assertEqual((self.user.agents(), FakeAnalyzer.asked), ([], []), "listened before the user asked")
        self.assertEqual((await self.request("POST", "/analysis/start"))[0], 202)
        await self.shows("active", "high")
        _, body = await self.request("GET")
        self.assertEqual(body["tactics"], ["urgency"])
        self.assertEqual({(t["speaker"], t["text"]) for t in FakeAnalyzer.asked[-1]}, {("caller", "loud voice"), ("user", "quiet voice")})
        agent, = self.user.agents()
        self.assertFalse(agent.permissions.can_publish or agent.permissions.can_publish_data)

        self.assertEqual((await self.request("POST", "/analysis/stop"))[0], 200)

        async def left():
            return not self.user.agents()
        await self.until(left, "the worker leaves the room", 10)
        asked = len(FakeAnalyzer.asked)
        await self.still_talking()
        self.assertEqual(len(FakeAnalyzer.asked), asked)
        await self.shows("stopped", "high")  # a warning stays

        self.assertEqual((await self.request("POST", "/analysis/start"))[0], 202)
        await self.shows("active", "high")
        self.assertEqual((await self.request("POST", "/end"))[0], 204)
        await asyncio.wait_for(self.user.gone.wait(), 10)

        self.api_log.seek(0)
        livekit = subprocess.run(["docker", "compose", "-f", str(BACKEND.parent / "infra" / "compose.yaml"), "logs", "--no-color"],
                                 capture_output=True, check=True, encoding="utf-8", errors="replace").stdout
        for name, log in (("api", self.api_log.read()), ("worker", self.worker_log.getvalue()), ("livekit", livekit)):
            self.assertTrue(log, name)
            for private in ("loud voice", "quiet voice", self.user_token, '"token"', '\\"token\\"', "urgency"):
                self.assertFalse(private in log, f"{name} log holds {private}")

    async def test_the_call_survives_every_analysis_failure(self):
        FakeTranscriber.broken = True
        await self.request("POST", "/analysis/start")
        await self.shows("unavailable", "unknown")
        await self.still_talking()
        FakeTranscriber.broken = False
        await self.shows("active")

        FakeAnalyzer.broken = True
        await self.shows("unavailable")
        await self.still_talking()
        FakeAnalyzer.broken = False
        await self.shows("active")

        await self.stop_worker()
        await self.shows("unavailable")
        await self.still_talking()


if __name__ == "__main__":
    unittest.main()
