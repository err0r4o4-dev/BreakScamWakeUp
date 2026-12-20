"""Waits for the backend to send it to a call. Development only: see ai-worker/README.md."""
import asyncio
import contextlib
import json
import logging
import os
import sys

import aiohttp
from livekit import rtc
from livekit.agents import AgentServer, AutoSubscribe, JobContext, WorkerPermissions

from .analyzer import Analyzer, Gateway
from .backend import Backend
from .monitor import Monitor
from .speech import SAMPLE_RATE, Deepgram, Transcriber, TranscriberDown

# Must match WorkerName in backend/internal/rooms/livekit.go.
AGENT_NAME = "scam-analysis"
CALLER = "caller"
SPEECH_RETRY = (1, 2, 5, 10)

log = logging.getLogger("worker")


async def transcribe(track: rtc.Track, speaker: str, transcriber: Transcriber, monitor: Monitor):
    failures = 0
    try:
        while True:
            audio = rtc.AudioStream(track, sample_rate=SAMPLE_RATE, num_channels=1)
            frames = (event.frame async for event in audio)
            try:
                async for text in transcriber.listen(frames):
                    failures = 0
                    monitor.speech(speaker, text)
                return
            except Exception as error:  # whatever broke, nobody is listening until the next try
                log.warning("speech to text unavailable: %s", error if isinstance(error, TranscriberDown) else type(error).__name__)
                monitor.speech_failed(speaker)
            finally:
                await audio.aclose()
            await asyncio.sleep(SPEECH_RETRY[min(failures, len(SPEECH_RETRY) - 1)])
            failures += 1
    finally:
        # Cancelled means a newer track took over, and its state must stay.
        if not asyncio.current_task().cancelling():
            monitor.speech_ended(speaker)


async def follow_call(ctx: JobContext, http: aiohttp.ClientSession, transcriber: Transcriber, analyzer: Analyzer):
    """Listens to the caller and the user only, until the backend or the room says it is over."""
    job = json.loads(ctx.job.metadata)
    speakers = {CALLER: "caller", job["user"]: "user"}
    monitor = Monitor(analyzer, Backend(http, os.environ.get("API_URL", "http://127.0.0.1:8080"), job["callId"], job["token"]))
    listening: dict[str, asyncio.Task] = {}
    left = asyncio.Event()

    def wanted(publication: rtc.RemoteTrackPublication, participant: rtc.RemoteParticipant):
        if participant.identity in speakers and publication.source == rtc.TrackSource.SOURCE_MICROPHONE:
            publication.set_subscribed(True)

    def start(track: rtc.Track, _publication, participant: rtc.RemoteParticipant):
        speaker = speakers.get(participant.identity)
        if speaker is None or track.kind != rtc.TrackKind.KIND_AUDIO:
            return
        if old := listening.get(speaker):
            old.cancel()
        listening[speaker] = asyncio.create_task(transcribe(track, speaker, transcriber, monitor))

    ctx.room.on("track_published", wanted)
    ctx.room.on("track_subscribed", start)
    ctx.room.on("disconnected", lambda *_: left.set())
    await ctx.connect(auto_subscribe=AutoSubscribe.SUBSCRIBE_NONE)
    for participant in ctx.room.remote_participants.values():
        for publication in participant.track_publications.values():
            wanted(publication, participant)

    ends = [asyncio.create_task(monitor.run()), asyncio.create_task(left.wait())]
    try:
        done, _ = await asyncio.wait(ends, return_when=asyncio.FIRST_COMPLETED)
        for task in done:
            task.result()
    finally:
        tasks = [*ends, *listening.values()]
        for task in tasks:
            task.cancel()
        await asyncio.gather(*tasks, return_exceptions=True)
        ctx.shutdown()


async def entrypoint(ctx: JobContext):
    async with aiohttp.ClientSession() as http:
        await follow_call(ctx, http, Deepgram(http), Gateway(http))


def make_server(entry) -> AgentServer:
    # It only listens: it cannot speak, send data, or change anything in the room.
    # SDK debug logs can hold what was said, so the log level stays at INFO.
    server = AgentServer(
        log_level="INFO",
        ws_url=os.environ.get("LIVEKIT_URL", "ws://127.0.0.1:7880").replace("http", "ws", 1), host="127.0.0.1",
        permissions=WorkerPermissions(can_publish=False, can_publish_data=False, can_update_metadata=False))
    server.rtc_session(entry, agent_name=AGENT_NAME)
    return server


async def serve(server: AgentServer):
    try:
        await server.run(devmode=True)
    finally:
        await server.aclose()


def main():
    if os.environ.get("APP_ENV") != "development":
        sys.exit("error: APP_ENV must be development: the model gateway is for synthetic conversations only")
    for name in ("LIVEKIT_API_KEY", "LIVEKIT_API_SECRET", "DEEPGRAM_API_KEY", "NINEROUTER_API_KEY"):
        if not os.environ.get(name):
            sys.exit(f"error: {name} is not set")
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s")
    with contextlib.suppress(KeyboardInterrupt):
        asyncio.run(serve(make_server(entrypoint)))


if __name__ == "__main__":
    main()
