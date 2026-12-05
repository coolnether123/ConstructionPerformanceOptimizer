"""Join trial receipts by mutation, frame, seed, and observed starting state."""
import argparse
import csv
import json
from pathlib import Path


def rows(roots):
    found = {}
    for root in roots:
        for path in sorted(Path(root).glob("*-result.json")):
            trial = json.loads(path.read_text(encoding="utf-8-sig"))
            key = tuple(trial[k] for k in ("frame", "action", "seed"))
            found[key] = (trial, str(path))
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--vanilla", nargs="+", required=True)
    parser.add_argument("--candidate", nargs="+", required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    vanilla = rows(args.vanilla)
    candidate = rows(args.candidate)
    metrics = ("valid", "workAdded", "xpGained", "rolls", "botched",
               "materialLostOrConsumed", "completed", "ended", "ticksObserved",
               "snowCleared", "sandCleared")
    report = []
    for key in sorted(vanilla.keys() | candidate.keys()):
        row = dict(zip(("frame", "action", "seed"), key))
        status = "paired"
        if key not in vanilla or key not in candidate:
            status = "missing arm"
        else:
            left, right = vanilla[key][0], candidate[key][0]
            for k in ("start", "pawn", "frameId", "held", "workBefore", "drawSeed"):
                if left.get(k, key[2]) != right.get(k, key[2]):
                    status = f"starting state differs at {k}"
                    break
        row["status"] = status
        for arm, data in (("vanilla", vanilla), ("candidate", candidate)):
            trial, path = data.get(key, ({}, ""))
            for name in metrics:
                row[f"{arm}_{name}"] = trial.get(name)
            row[f"{arm}_source"] = path
        report.append(row)
    if not report:
        parser.error("no trial rows")
    with args.out.open("w", newline="", encoding="utf-8") as destination:
        writer = csv.DictWriter(destination, fieldnames=report[0].keys())
        writer.writeheader()
        writer.writerows(report)
    print(f"{sum(r['status'] == 'paired' for r in report)} matched pairs across {len(report)} conditions")


if __name__ == "__main__":
    main()
