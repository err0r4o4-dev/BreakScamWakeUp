"""Turns one person's audio into text. Audio and text stay in memory."""
import asyncio
from collections.abc import AsyncIterator
from typing import Protocol

import aiohttp
from livekit import rtc
from livekit.agents import APIConnectOptions, APIError, stt
from livekit.plugins import deepgram

SAMPLE_RATE = 16000


class TranscriberDown(Exception):
    """The provider stopped working for this stream."""


class Transcriber(Protocol):
    def listen(self, frames: AsyncIterator[rtc.AudioFrame]) -> AsyncIterator[str]:
        """Yields finished phrases, and "" whenever the provider is known to take audio. Raises TranscriberDown."""


class Deepgram:
    def __init__(self, http: aiohttp.ClientSession | None = None, **options):
        # mip_opt_out: Deepgram keeps audio to improve its models otherwise.
        self._stt = deepgram.STT(model="nova-3", language="th", mip_opt_out=True, filler_words=False, endpointing_ms=300,
                                 sample_rate=SAMPLE_RATE, **({"http_session": http} if http else {}), **options)

    async def listen(self, frames):
        # No hidden retries: the caller must know at once that nobody is listening.
        stream = self._stt.stream(conn_options=APIConnectOptions(max_retry=0, timeout=10))

        async def feed():
            async for frame in frames:
                stream.push_frame(frame)
            stream.end_input()

        feeding = asyncio.create_task(feed())
        try:
            async for event in stream:
                if event.type == stt.SpeechEventType.FINAL_TRANSCRIPT and event.alternatives:
                    yield event.alternatives[0].text
                else:
                    yield ""
        except (APIError, aiohttp.ClientError, OSError) as error:
            raise TranscriberDown(type(error).__name__) from None
        finally:
            feeding.cancel()
            await asyncio.gather(feeding, return_exceptions=True)
            await stream.aclose()
