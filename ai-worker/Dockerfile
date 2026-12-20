# syntax=docker/dockerfile:1
FROM ghcr.io/astral-sh/uv:0.10.12 AS uv

FROM python:3.12-slim-bookworm AS build
WORKDIR /app
COPY --from=uv /uv /usr/local/bin/uv
ENV UV_PYTHON_DOWNLOADS=never UV_LINK_MODE=copy
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv uv sync --locked --no-dev --no-install-project

FROM python:3.12-slim-bookworm AS runtime
WORKDIR /app
RUN groupadd --system --gid 10001 app && useradd --system --uid 10001 --gid app --no-create-home app
COPY --from=build /app/.venv /app/.venv
COPY worker/ worker/
COPY benchmark/prompts/v1.md benchmark/prompts/v1.md
ENV PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1
USER app
CMD ["/app/.venv/bin/python", "-m", "worker.main"]
