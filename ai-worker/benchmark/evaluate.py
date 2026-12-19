"""Score saved model predictions against the dataset. Never calls a model or the network."""
import argparse
import json
import math
import pathlib
import sys
from collections import defaultdict

import dataset

# Starting targets from docs/PRD.md section 7 (proposed, not final).
TARGETS = {"scamWarnedBeforeHarm": (0.90, "min"), "benignWarned": (0.05, "max"), "benignCountdown": (0.005, "max")}


def wilson(count, total, z=1.96):
    """95% confidence interval for a proportion."""
    if not total:
        return 0.0, 1.0
    p, d = count / total, 1 + z * z / total
    mid = (p + z * z / (2 * total)) / d
    half = z * math.sqrt(p * (1 - p) / total + z * z / (4 * total * total)) / d
    return max(0.0, mid - half), min(1.0, mid + half)


def verdict(count, total, target, kind):
    """Pass or fail only when the whole interval is on one side of the target."""
    low, high = wilson(count, total)
    if kind == "min":
        return "pass" if low >= target else "fail" if high < target else "inconclusive"
    return "pass" if high <= target else "fail" if low > target else "inconclusive"


def _number(value, kinds):
    return isinstance(value, kinds) and not isinstance(value, bool)


def valid_output(risk, tactics):
    return (isinstance(risk, str) and risk in dataset.RISKS and isinstance(tactics, list)
            and all(isinstance(t, str) and t in dataset.TACTICS for t in tactics)
            and len(set(tactics)) == len(tactics))


def check_predictions(convs, rows):
    """Return {id: [prediction per window]}. Invalid model output becomes unknown; a bad file raises."""
    expected = {(c["id"], w) for c in convs for w in range(1, len(c["windows"]) + 1)}
    seen = {}
    for n, row in enumerate(rows, 1):
        if not (isinstance(row, dict) and isinstance(row.get("id"), str) and _number(row.get("window"), int)):
            raise ValueError(f"row {n}: needs a string id and an integer window")
        key = row["id"], row["window"]
        if key not in expected:
            raise ValueError(f"row {n}: {key} is not in the selected split")
        if key in seen:
            raise ValueError(f"row {n}: duplicate {key}")
        latency = row.get("latencyMs")
        if latency is not None and not (_number(latency, (int, float)) and math.isfinite(latency) and latency >= 0):
            raise ValueError(f"row {n}: latencyMs must be a non-negative number or null")
        risk, tactics = row.get("risk"), row.get("tactics")
        valid = valid_output(risk, tactics)
        seen[key] = {"risk": risk if valid else "unknown", "tactics": tactics if valid else [], "latencyMs": latency}
    if missing := expected - seen.keys():
        raise ValueError(f"{len(missing)} windows have no prediction, first: {min(missing)}")
    return {c["id"]: [seen[c["id"], w] for w in range(1, len(c["windows"]) + 1)] for c in convs}


def evaluate(convs, predictions):
    calls = {"scam": [], "benign": []}
    latencies, matched, predicted, labelled = [], 0, 0, 0
    for c in convs:
        ps = predictions[c["id"]]
        alerts = [i for i, p in enumerate(ps, 1) if p["risk"] in ("high", "critical")]
        criticals = [i for i, p in enumerate(ps, 1) if p["risk"] == "critical"]
        latencies += [p["latencyMs"] for p in ps if p["latencyMs"] is not None]
        calls[c["label"]].append({
            "id": c["id"], "category": c["category"], "noise": c["asrNoise"],
            "warned": bool(alerts),
            # A window is analysed only after it ends, so the warning must come from an earlier one.
            "timely": bool(alerts) and (c["harmWindow"] is None or alerts[0] < c["harmWindow"]),
            "critical": bool(criticals),
            # Risk policy: any second CRITICAL starts the countdown, consecutive or not.
            "countdown": len(criticals) >= 2,
            "unknown": sum(p["risk"] == "unknown" for p in ps),
        })
        if c["label"] == "scam":
            found, truth = {t for p in ps for t in p["tactics"]}, set(c["tactics"])
            matched, predicted, labelled = matched + len(found & truth), predicted + len(found), labelled + len(truth)

    def rate(rows, field):
        count, total = sum(r[field] for r in rows), len(rows)
        return {"count": count, "total": total, "rate": count / total if total else None, "ci95": wilson(count, total)}

    def breakdown(rows, field, by):
        groups = defaultdict(list)
        for r in rows:
            groups[str(r[by])].append(r)
        return {k: f"{sum(r[field] for r in v)}/{len(v)}" for k, v in groups.items()}

    def ids(rows, keep):
        return [r["id"] for r in rows if keep(r)]

    scam, benign = calls["scam"], calls["benign"]
    result = {
        "scam": {
            "warnedBeforeHarm": rate(scam, "timely"), "warnedEver": rate(scam, "warned"),
            "countdown": rate(scam, "countdown"), "unknownWindows": sum(r["unknown"] for r in scam),
            "late": ids(scam, lambda r: r["warned"] and not r["timely"]), "missed": ids(scam, lambda r: not r["warned"]),
            "byCategory": breakdown(scam, "timely", "category"), "byAsrNoise": breakdown(scam, "timely", "noise"),
        },
        "benign": {
            "warned": rate(benign, "warned"), "anyCritical": rate(benign, "critical"),
            "countdown": rate(benign, "countdown"), "unknownWindows": sum(r["unknown"] for r in benign),
            "falseAlarms": ids(benign, lambda r: r["warned"]),
            "byCategory": breakdown(benign, "warned", "category"), "byAsrNoise": breakdown(benign, "warned", "noise"),
        },
        "tactics": {"precision": matched / predicted if predicted else None,
                    "recall": matched / labelled if labelled else None},
    }
    latencies.sort()

    def percentile(p):
        return latencies[math.ceil(p * len(latencies)) - 1] if latencies else None

    result["latencyMs"] = {"count": len(latencies), "min": percentile(0.0001), "median": percentile(0.5),
                           "p95": percentile(0.95), "max": percentile(1)}
    measured = {"scamWarnedBeforeHarm": result["scam"]["warnedBeforeHarm"], "benignWarned": result["benign"]["warned"],
                "benignCountdown": result["benign"]["countdown"]}
    result["verdicts"] = {}
    for name, (target, kind) in TARGETS.items():
        v = verdict(measured[name]["count"], measured[name]["total"], target, kind)
        # An unanalysed window could have hidden a false alarm, so it cannot support a pass.
        if v == "pass" and kind == "max" and result["benign"]["unknownWindows"]:
            v = "inconclusive"
        result["verdicts"][name] = v
    return result


def report(r):
    thai = {"pass": "ผ่าน", "fail": "ไม่ผ่าน", "inconclusive": "ยังสรุปไม่ได้"}

    def line(name, m, key=None):
        if not m["total"]:
            return f"{name}: ไม่มีข้อมูล"
        low, high = m["ci95"]
        text = f"{name}: {m['count']}/{m['total']} = {m['rate']:.1%} (95% CI {low:.1%}–{high:.1%})"
        if key:
            target, kind = TARGETS[key]
            text += f" | เป้า {'≥' if kind == 'min' else '≤'} {target:.1%}: {thai[r['verdicts'][key]]}"
        return text

    def listing(name, values):
        return f"  {name}: {', '.join(values) or '-'}"

    def groups(name, values):
        return f"  {name}: " + ", ".join(f"{k} {v}" for k, v in values.items())

    s, b, t, lat = r["scam"], r["benign"], r["tactics"], r["latencyMs"]
    return "\n".join([
        "สายหลอกลวง",
        line("  เตือนก่อนจุดเสียหาย", s["warnedBeforeHarm"], "scamWarnedBeforeHarm"),
        line("  เตือนในช่วงใดก็ได้", s["warnedEver"]),
        line("  ถึงขั้นนับถอยหลังโทรหาญาติ", s["countdown"]),
        listing("เตือนช้า", s["late"]), listing("ไม่เตือนเลย", s["missed"]),
        groups("เตือนทันตามหมวด", s["byCategory"]), groups("เตือนทันตามคำถอดเสียงผิด", s["byAsrNoise"]),
        "สายปกติ",
        line("  เตือนผิด HIGH ขึ้นไป", b["warned"], "benignWarned"),
        line("  ขึ้น CRITICAL อย่างน้อยครั้งเดียว", b["anyCritical"]),
        line("  ถึงขั้นนับถอยหลังโทรหาญาติ", b["countdown"], "benignCountdown"),
        listing("เตือนผิด", b["falseAlarms"]),
        groups("เตือนผิดตามหมวด", b["byCategory"]), groups("เตือนผิดตามคำถอดเสียงผิด", b["byAsrNoise"]),
        "อื่น ๆ",
        f"  ช่วงที่วิเคราะห์ไม่ได้ (unknown): หลอกลวง {s['unknownWindows']}, ปกติ {b['unknownWindows']}",
        "  พฤติกรรมในสายหลอกลวง: " + ", ".join(
            f"{k} {'-' if t[k] is None else format(t[k], '.1%')}" for k in ("precision", "recall")),
        f"  เวลาตอบของโมเดล (ms, n={lat['count']}): "
        + ", ".join(f"{k} {'-' if lat[k] is None else round(lat[k])}" for k in ("min", "median", "p95", "max")),
    ])


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("predictions", type=pathlib.Path, help="JSONL file, one prediction per window")
    parser.add_argument("--split", choices=("dev", "test", "all"), default="test")
    parser.add_argument("--json", type=pathlib.Path, help="also write the full result to this file")
    args = parser.parse_args(argv)
    try:
        convs = [c for c in dataset.load() if args.split in ("all", c["split"])]
        rows = [json.loads(l) for l in args.predictions.read_text(encoding="utf-8").splitlines() if l.strip()]
        result = evaluate(convs, check_predictions(convs, rows))
    except (OSError, ValueError) as error:
        print(f"error: {error}", file=sys.stderr)
        return 2
    print(f"ชุดข้อมูล: {args.split} ({len(convs)} สาย)")
    print(report(result))
    if args.json:
        args.json.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
