import contextlib
import copy
import io
import json
import pathlib
import re
import tempfile
import unittest
from collections import Counter

import dataset
import evaluate

ROOT = pathlib.Path(__file__).resolve().parents[2]


def conv(cid, label="scam", harm=3, windows=3, tactics=("fear",)):
    scam = label == "scam"
    return {
        "id": cid, "label": label, "category": cid.rsplit("-", 1)[0], "title": "t", "split": "test",
        "asrNoise": False, "harmWindow": harm if scam else None, "tactics": list(tactics) if scam else [],
        "windows": [[{"speaker": "caller", "text": "x"}]] * windows,
    }


def preds(cid, *risks, tactics=(), latency=1000):
    return [{"id": cid, "window": i, "risk": r, "tactics": list(tactics), "latencyMs": latency}
            for i, r in enumerate(risks, 1)]


class DatasetTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = dataset.load()

    def test_composition(self):
        self.assertEqual(Counter(c["label"] for c in self.data), {"scam": 70, "benign": 100})
        self.assertEqual(Counter((c["label"], c["split"]) for c in self.data),
                         {("scam", "dev"): 20, ("scam", "test"): 50, ("benign", "dev"): 20, ("benign", "test"): 80})
        for label, size in (("scam", 7), ("benign", 10)):
            counts = Counter(c["category"] for c in self.data if c["label"] == label)
            self.assertEqual((len(counts), set(counts.values())), (10, {size}))

    def test_split_can_confirm_prd_targets(self):
        size = Counter(c["label"] for c in self.data if c["split"] == "test")
        self.assertEqual(evaluate.verdict(size["scam"], size["scam"], *evaluate.TARGETS["scamWarnedBeforeHarm"]), "pass")
        self.assertEqual(evaluate.verdict(0, size["benign"], *evaluate.TARGETS["benignWarned"]), "pass")

    def test_enums_match_openapi(self):
        spec = (ROOT / "docs/openapi.yaml").read_text(encoding="utf-8")
        for name, values in (("RiskLevel", dataset.RISKS), ("Tactic", dataset.TACTICS)):
            block = re.search(rf"^    {name}:\n      type: string\n      enum:\n((?:      - .+\n)+)", spec, re.M)
            self.assertEqual(tuple(re.findall(r"- (\S+)", block[1])), values)

    def assertInvalid(self, change):
        bad = copy.deepcopy(self.data)
        change(bad)
        with self.assertRaises(ValueError):
            dataset.validate(bad)

    def test_rejects_bad_records(self):
        self.assertInvalid(lambda d: d[0].update(harmWindow=1))
        self.assertInvalid(lambda d: d[0].update(harmWindow=99))
        self.assertInvalid(lambda d: d[0].update(tactics=["nope"]))
        self.assertInvalid(lambda d: d[0].update(id=d[1]["id"]))
        self.assertInvalid(lambda d: d[-1].update(harmWindow=2))
        self.assertInvalid(lambda d: d[1].update(windows=d[0]["windows"]))

    def test_rejects_real_looking_number(self):
        for text in ("โทร 0812345678", "โทร 081-234-5678", "บัญชี ๑๒๓๔๕๖๗๘"):
            self.assertInvalid(lambda d: d[0]["windows"][0][0].update(text=text))


class EvaluateTest(unittest.TestCase):
    def run_eval(self, convs, rows):
        return evaluate.evaluate(convs, evaluate.check_predictions(convs, rows))

    def test_warning_must_precede_harm_window(self):
        convs = [conv("a-01"), conv("a-02"), conv("a-03")]
        rows = (preds("a-01", "low", "high", "critical") + preds("a-02", "low", "medium", "high")
                + preds("a-03", "low", "low", "medium"))
        r = self.run_eval(convs, rows)
        self.assertEqual(r["scam"]["warnedBeforeHarm"]["count"], 1)
        self.assertEqual(r["scam"]["warnedEver"]["count"], 2)
        self.assertEqual(r["scam"]["late"], ["a-02"])
        self.assertEqual(r["scam"]["missed"], ["a-03"])

    def test_scam_without_harm_counts_any_warning(self):
        r = self.run_eval([conv("a-01", harm=None)], preds("a-01", "low", "low", "high"))
        self.assertEqual(r["scam"]["warnedBeforeHarm"]["count"], 1)

    def test_countdown_needs_second_critical_not_consecutive(self):
        convs = [conv("b-01", "benign"), conv("b-02", "benign"), conv("b-03", "benign")]
        rows = (preds("b-01", "critical", "low", "critical") + preds("b-02", "low", "critical", "high")
                + preds("b-03", "low", "medium", "low"))
        b = self.run_eval(convs, rows)["benign"]
        self.assertEqual(b["countdown"]["count"], 1)
        self.assertEqual(b["anyCritical"]["count"], 2)
        self.assertEqual(b["warned"]["count"], 2)

    def test_invalid_output_is_unknown_not_low(self):
        convs = [conv("b-01", "benign")]
        rows = preds("b-01", "LOW", None, "low")
        rows[2]["tactics"] = ["made_up"]
        r = self.run_eval(convs, rows)
        self.assertEqual(r["benign"]["unknownWindows"], 3)
        self.assertEqual(r["verdicts"]["benignWarned"], "inconclusive")

    def test_schema_violations_become_unknown(self):
        for tactics in (None, "fear", ["fear", "fear"], [["fear"]], [{}]):
            rows = preds("b-01", "high", "low", "low")
            rows[0]["tactics"] = tactics
            r = self.run_eval([conv("b-01", "benign")], rows)
            self.assertEqual(r["benign"]["unknownWindows"], 1, tactics)
            self.assertEqual(r["benign"]["warned"]["count"], 0)

    def test_rejects_incomplete_duplicate_or_foreign_rows(self):
        convs = [conv("a-01")]
        good = preds("a-01", "low", "low", "low")
        for rows in (good[:2], good + good[:1], good + preds("z-01", "low"),
                     good[:2] + [{**good[2], "window": True}], good + [[]],
                     good[:2] + [{**good[2], "latencyMs": -1}], good[:2] + [{**good[2], "latencyMs": float("nan")}]):
            with self.assertRaises(ValueError):
                evaluate.check_predictions(convs, rows)

    def test_tactics_scored_on_scam_only(self):
        convs = [conv("a-01", tactics=("fear", "urgency")), conv("b-01", "benign")]
        rows = preds("a-01", "low", "low", "high", tactics=("fear", "secrecy")) + preds(
            "b-01", "low", "low", "low", tactics=("urgency",))
        t = self.run_eval(convs, rows)["tactics"]
        self.assertEqual((t["precision"], t["recall"]), (0.5, 0.5))

    def test_wilson_and_verdict(self):
        low, high = evaluate.wilson(0, 50)
        self.assertAlmostEqual(low, 0)
        self.assertAlmostEqual(high, 0.0713, places=3)
        self.assertEqual(evaluate.verdict(0, 50, 0.05, "max"), "inconclusive")
        self.assertEqual(evaluate.verdict(0, 100, 0.05, "max"), "pass")
        self.assertEqual(evaluate.verdict(30, 50, 0.05, "max"), "fail")
        self.assertEqual(evaluate.verdict(50, 50, 0.9, "min"), "pass")
        self.assertEqual(evaluate.verdict(10, 50, 0.9, "min"), "fail")

    def test_latency_nearest_rank_and_missing(self):
        rows = preds("a-01", "low", "low", "low")
        for row, ms in zip(rows, (100, 300, None)):
            row["latencyMs"] = ms
        lat = self.run_eval([conv("a-01")], rows)["latencyMs"]
        self.assertEqual((lat["count"], lat["p95"]), (2, 300))

    def test_cli_end_to_end_on_real_dataset(self):
        data = [c for c in dataset.load() if c["split"] == "test"]
        rows = [p for c in data for p in preds(c["id"], *["high" if c["label"] == "scam" else "low"] * len(c["windows"]))]
        with tempfile.TemporaryDirectory() as tmp:
            src, out = pathlib.Path(tmp, "p.jsonl"), pathlib.Path(tmp, "r.json")
            src.write_text("\n".join(map(json.dumps, rows)), encoding="utf-8")
            stdout = io.StringIO()
            with contextlib.redirect_stdout(stdout):
                self.assertEqual(evaluate.main([str(src), "--json", str(out)]), 0)
            self.assertIn("50/50", stdout.getvalue())
            r = json.loads(out.read_text(encoding="utf-8"))
            self.assertEqual(r["scam"]["warnedBeforeHarm"], {**r["scam"]["warnedBeforeHarm"], "count": 50, "total": 50})
            self.assertEqual(r["benign"]["warned"]["count"], 0)
            src.write_text("{broken", encoding="utf-8")
            with contextlib.redirect_stderr(io.StringIO()):
                self.assertEqual(evaluate.main([str(src)]), 2)


if __name__ == "__main__":
    unittest.main()
