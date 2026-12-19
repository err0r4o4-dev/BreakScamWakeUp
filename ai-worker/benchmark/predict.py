"""Ask the development model to rate every window. Sends nothing unless --send is given."""
import argparse
import hashlib
import json
import os
import pathlib
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import dataset
import evaluate

PROMPT = dataset.HERE / "prompts" / "v1.md"
TIMEOUT = 30
MAX_TOKENS = 2000
MAX_TIMEOUTS = 3


class Stop(Exception):
    """The gateway cannot serve this run, so sending more requests would only waste quota."""


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


# No proxy and no redirects: the key and conversations go to the configured gateway only.
OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect)


def parse(content):
    """Return {"risk", "tactics"}, or None when the output breaks the schema."""
    if not isinstance(content, str):
        return None
    fenced = re.fullmatch(r"\s*```(?:json)?\s*(.*?)\s*```\s*", content, re.S)
    try:
        value = json.loads(fenced[1] if fenced else content)
    except ValueError:
        return None
    if not isinstance(value, dict) or set(value) != {"risk", "tactics"}:
        return None
    return value if evaluate.valid_output(value["risk"], value["tactics"]) else None


def ask(url, key, model, prompt, turns):
    """Send one request, never retried. Returns the row fields for this window."""
    body = {"model": model, "stream": False, "max_tokens": MAX_TOKENS, "messages": [
        {"role": "system", "content": prompt},
        {"role": "user", "content": json.dumps(turns, ensure_ascii=False)}]}
    request = urllib.request.Request(url, json.dumps(body).encode(), {
        "Content-Type": "application/json", "Authorization": f"Bearer {key}"})
    unknown = {"risk": "unknown", "tactics": [], "latencyMs": None, "servedModel": None}
    start = time.perf_counter()
    try:
        with OPENER.open(request, timeout=TIMEOUT) as response:
            raw = response.read()
    except urllib.error.HTTPError as error:
        error.close()
        raise Stop(f"gateway answered HTTP {error.code}") from None
    except OSError as error:
        if isinstance(error, TimeoutError) or isinstance(getattr(error, "reason", None), TimeoutError):
            return {**unknown, "status": "timeout"}
        raise Stop(f"connection failed ({type(error).__name__}); the last request may have been processed") from None
    latency = round((time.perf_counter() - start) * 1000)
    try:
        reply = json.loads(raw)
        content, served = reply["choices"][0]["message"]["content"], reply.get("model")
    except (ValueError, LookupError, TypeError, AttributeError):
        content = served = None
    output = parse(content)
    return {**unknown, **(output or {}), "latencyMs": latency, "servedModel": served,
            "status": "ok" if output else "invalid"}


def gateway():
    base = os.environ.get("NINEROUTER_BASE_URL", "http://localhost:20128/v1").rstrip("/")
    if urllib.parse.urlsplit(base).hostname not in ("localhost", "127.0.0.1"):
        raise ValueError("NINEROUTER_BASE_URL must point to this machine")
    key = os.environ.get("NINEROUTER_API_KEY")
    if not key:
        raise ValueError("NINEROUTER_API_KEY is not set")
    return f"{base}/chat/completions", key


def load_done(out, meta_path, meta):
    """Return the windows already answered, refusing a file made with other settings."""
    if not out.exists():
        return set()
    if not meta_path.exists() or json.loads(meta_path.read_text(encoding="utf-8")) != meta:
        raise ValueError(f"{out.name} was made with another model, split, prompt, or dataset; use a new file name")
    rows = [json.loads(line) for line in out.read_text(encoding="utf-8").splitlines()]
    return {(r["id"], r["window"]) for r in rows}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=pathlib.Path, help="JSONL file to create or continue")
    parser.add_argument("--split", choices=("dev", "test"), default="dev")
    parser.add_argument("--send", type=int, default=0, metavar="N", help="send at most N requests (uses quota)")
    args = parser.parse_args(argv)
    meta_path = args.out.with_suffix(".meta.json")
    try:
        convs = [c for c in dataset.load() if c["split"] == args.split]
        prompt, model = PROMPT.read_text(encoding="utf-8"), os.environ.get("SCAM_MODEL", "LLM-Model")
        meta = {"model": model, "split": args.split, "prompt": PROMPT.stem, "maxTokens": MAX_TOKENS, "timeout": TIMEOUT,
                "promptSha256": hashlib.sha256(prompt.encode()).hexdigest(),
                "datasetSha256": hashlib.sha256(json.dumps(convs, sort_keys=True).encode()).hexdigest()}
        done = load_done(args.out, meta_path, meta)
        todo = [(c, w) for c in convs for w in range(1, len(c["windows"]) + 1) if (c["id"], w) not in done]
        print(f"{args.split}: ตอบแล้ว {len(done)} เหลือ {len(todo)} คำขอ โมเดล {model}")
        if args.send <= 0:
            print("ยังไม่ได้ส่งคำขอ ใส่ --send N เพื่อส่งไม่เกิน N คำขอ (ใช้โควตา)")
            return 0
        url, key = gateway()
        args.out.parent.mkdir(parents=True, exist_ok=True)
        meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    except (OSError, ValueError, LookupError, TypeError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    counts, timeouts = {"ok": 0, "invalid": 0, "timeout": 0}, 0
    try:
        # Each answer is saved at once, so an interrupted run never pays for it again.
        with args.out.open("a", encoding="utf-8") as file:
            for conv, window in todo[:args.send]:
                row = ask(url, key, model, prompt, sum(conv["windows"][:window], []))
                file.write(json.dumps({"id": conv["id"], "window": window, **row}) + "\n")
                file.flush()
                counts[row["status"]] += 1
                timeouts = timeouts + 1 if row["status"] == "timeout" else 0
                if timeouts == MAX_TIMEOUTS:
                    raise Stop(f"{timeouts} timeouts in a row")
    except Stop as error:
        print(f"stopped: {error}", file=sys.stderr)
        return 1
    finally:
        print(f"บันทึกแล้ว: ตอบถูกรูปแบบ {counts['ok']} ผิดรูปแบบ {counts['invalid']} หมดเวลา {counts['timeout']}")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
