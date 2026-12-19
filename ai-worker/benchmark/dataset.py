"""Load and validate the synthetic conversation dataset."""
import json
import pathlib
import re

HERE = pathlib.Path(__file__).resolve().parent
# Must match RiskLevel and Tactic in docs/openapi.yaml (checked by a test).
RISKS = ("unknown", "low", "medium", "high", "critical")
TACTICS = ("impersonate_authority", "impersonate_relative", "fear", "urgency", "secrecy", "isolation",
           "trust_building", "money_request", "credential_request", "remote_access", "investment_offer")
FIELDS = {"id", "label", "category", "title", "split", "asrNoise", "harmWindow", "tactics", "windows"}
# Seven or more digits, separators allowed, could be a real phone, card, or account number.
LONG_NUMBER = re.compile(r"(?:\d[\s-]?){7,}")


def load():
    data = [c for label in ("scam", "benign")
            for c in json.loads((HERE / "dataset" / f"{label}.json").read_text(encoding="utf-8"))]
    validate(data)
    return data


def validate(data):
    ids, texts = set(), set()
    for c in data:
        def check(ok, message):
            if not ok:
                raise ValueError(f"{c.get('id')}: {message}")

        check(set(c) == FIELDS, "unexpected or missing fields")
        check(c["id"] not in ids, "duplicate id")
        ids.add(c["id"])
        check(c["id"].rsplit("-", 1)[0] == c["category"], "id does not match category")
        check(c["label"] in ("scam", "benign") and c["split"] in ("dev", "test"), "bad label or split")
        check(isinstance(c["asrNoise"], bool), "asrNoise must be boolean")
        check(len(c["windows"]) >= 3 and all(c["windows"]), "needs at least 3 non-empty windows")
        check(len(set(c["tactics"])) == len(c["tactics"]) and set(c["tactics"]) <= set(TACTICS), "bad tactics")
        if c["label"] == "scam":
            check(c["tactics"], "scam needs tactics")
            # Harm in window 1 would leave no earlier window to warn in.
            check(c["harmWindow"] is None or 2 <= c["harmWindow"] <= len(c["windows"]), "bad harmWindow")
        else:
            check(c["harmWindow"] is None and not c["tactics"], "benign must not have harmWindow or tactics")
        for turn in (t for w in c["windows"] for t in w):
            check(set(turn) == {"speaker", "text"} and turn["speaker"] in ("caller", "user"), "bad turn")
            check(turn["text"].strip() and not LONG_NUMBER.search(turn["text"]), "empty text or long number")
        whole = json.dumps(c["windows"], ensure_ascii=False)
        check(whole not in texts, "duplicate conversation")
        texts.add(whole)
