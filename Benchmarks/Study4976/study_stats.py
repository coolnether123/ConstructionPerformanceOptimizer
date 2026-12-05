"""Shared descriptive statistics and pair exclusions for the rev1043 study."""
import csv
import json
import math
import statistics
from datetime import datetime
from pathlib import Path

# Two-sided t(0.975), indexed by degrees of freedom for this 4/8-pair design.
T95 = (None, 12.7062, 4.30265, 3.18245, 2.77645, 2.57058, 2.44691, 2.36462)
SUSPENDED = datetime.fromisoformat("2026-12-05T13:10:48+00:00")


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def stats(values):
    values = list(values)
    if not values:
        return None
    n = len(values)
    mean = statistics.mean(values)
    if n == 1:
        return dict(n=n, mean=mean, median=mean, ci95=None, sd=None, iqr=0)
    sd = statistics.stdev(values)
    margin = T95[n - 1] * sd / math.sqrt(n)
    q1, median, q3 = statistics.quantiles(values, n=4, method="inclusive")
    return dict(n=n, mean=mean, median=median, q1=q1, q3=q3, iqr=q3-q1,
                sd=sd, ci95=[mean-margin, mean+margin], min=min(values), max=max(values))


def reasons(folder, first, second):
    flags = []
    if abs(float(first["CpuMeanPercent"]) - float(second["CpuMeanPercent"])) > 15:
        flags.append("arm CPU difference above 15 percentage points")
    if folder.name == "timed4976-large-aa-vanilla" and first["Pair"] == "4":
        flags.append("Gradle jobs and storage sweep")
    if folder.name == "timed4976-large-ipc-vanilla":
        for row in (first, second):
            stem = f"pair-{row['Pair']}-{row['Role']}-{row['Arm']}"
            lane = read_json(Path(read_json(folder / f"{stem}-start.json")["Session"]))
            if datetime.fromisoformat(lane["CreatedUtc"].replace("Z", "+00:00")) < SUSPENDED:
                flags.append("launch began before suspension")
                break
    return flags


def collect(folder):
    receipt = read_json(folder / "summary.json")
    with (folder / "arms.csv").open(encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
    pairs = {}
    for row in rows:
        pair = pairs.setdefault(int(row["Pair"]), {})
        if row["Role"] in pair:
            raise ValueError(f"Duplicate role in {folder}, pair {row['Pair']}")
        pair[row["Role"]] = row
    n = receipt["TotalTimedPairs"]
    if len(rows) != receipt["ArmCount"] or set(pairs) != set(range(1, n+1)):
        raise ValueError(f"Incomplete batch at {folder}")
    flagged = {}
    for i, pair in pairs.items():
        flags = reasons(folder, pair["control"], pair["test"])
        if flags:
            flagged[i] = flags
    kept = [pair for i, pair in pairs.items() if i not in flagged]
    return dict(ticks=receipt["MeasuredTicksPerArm"], pairs=n, flags=flagged,
                recorded=summarize(list(pairs.values())), screened=summarize(kept))


def summarize(pairs):
    result = {}
    for role in ("control", "test"):
        rows = [pair[role] for pair in pairs]
        fields = ("TPS", "CpuMeanPercent", "GpuMeanPercent", "DiskMeanMiBPerSecond",
                  "RamMeanUsedMiB", "EndToEndTPS", "Attempts", "Hits", "EndTerrainBlueprints")
        arm = {key: stats(float(row[key]) for row in rows if row[key]) for key in fields}
        arm["commandWindowVsInGamePercent"] = stats(
            100 * (float(r["EndToEndTPS"])/float(r["TPS"]) - 1) for r in rows)
        result[role] = arm
    for source, label in (("TPS", "inGame"), ("EndToEndTPS", "commandWindow")):
        changes = [100 * (float(p["test"][source])/float(p["control"][source]) - 1) for p in pairs]
        result[label] = stats(changes)
    result["extraBlueprintsCleared"] = stats(
        int(p["control"]["EndTerrainBlueprints"]) - int(p["test"]["EndTerrainBlueprints"]) for p in pairs)
    return result


def interaction(a, b, key):
    # Independent batches. The smaller degrees of freedom gives a conservative interval.
    vanilla, cpo = a["screened"][key], b["screened"][key]
    if not vanilla or not cpo or min(vanilla["n"], cpo["n"]) < 2:
        return None
    df = min(vanilla["n"], cpo["n"]) - 1
    change = cpo["mean"] - vanilla["mean"]
    se = math.sqrt(vanilla["sd"]**2/vanilla["n"] + cpo["sd"]**2/cpo["n"])
    return dict(points=change, ci95=[change-T95[df]*se, change+T95[df]*se], df=df)
