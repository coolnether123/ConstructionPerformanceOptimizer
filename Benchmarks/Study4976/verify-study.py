"""Cross-check offline summaries against the original RWA and runner receipts."""
import argparse
import csv
import math
import re
from pathlib import Path
from study_stats import collect, read_json


def check_batch(folder):
    result = collect(folder)
    original = read_json(folder / "summary.json")
    with (folder / "arms.csv").open(encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
    for role in ("control", "test"):
        expected = original[role.title()]
        derived = result["recorded"][role]["TPS"]
        for key in ("Mean", "Median", "SD", "IQR"):
            if not math.isclose(expected[key], derived[key.lower()], abs_tol=1e-8):
                raise ValueError(f"{folder} {role} {key} mismatch")
    if not math.isclose(original["DeltaPercent"]["Mean"], result["recorded"]["inGame"]["mean"], abs_tol=1e-8):
        raise ValueError(f"{folder} paired delta mismatch")
    for row in rows:
        stem = f"pair-{row['Pair']}-{row['Role']}-{row['Arm']}"
        stop = read_json(folder / f"{stem}-stop.json")
        if stop["Status"] != "released" or stop["ForcedTermination"] or stop["ExitCode"] != 0:
            raise ValueError(f"{folder} {stem} abnormal stop")
        seconds = 0
        first_tick = next_tick = int(row["StartTick"])
        for receipt in sorted(folder.glob(f"{stem}-measure-*.json")):
            output = read_json(receipt)["Responses"][0]["Output"]
            begin, end = (int(re.search(fr"(?m)^{key}=(\d+)", output)[1]) for key in ("startTick","endTick"))
            if begin != next_tick or end <= begin:
                raise ValueError(f"{receipt} discontinuous ticks")
            next_tick = end
            seconds += float(re.search(r"elapsedSeconds=([0-9.]+)", output)[1])
        ticks = next_tick-first_tick
        if ticks != result["ticks"] or not math.isclose(ticks/seconds, float(row["TPS"]), rel_tol=1e-9):
            raise ValueError(f"{folder} {stem} stopwatch mismatch")
    return len(rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("study", type=Path)
    args = parser.parse_args()
    summaries = sorted(args.study.glob("timed4976-*/summary.json"))
    if not summaries:
        parser.error("No terminal batch summaries in the study folder")
    count = sum(check_batch(path.parent) for path in summaries)
    print(f"{len(summaries)} batches, {count // 2} pairs, {count} arm receipts verified.")


if __name__ == "__main__":
    main()
