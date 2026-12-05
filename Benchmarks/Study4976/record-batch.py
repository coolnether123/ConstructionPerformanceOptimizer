"""Render one completed batch as Markdown without launching RimWorld."""
import argparse
import csv
import math
import re
import statistics
from pathlib import Path
from study_stats import T95, collect, read_json, stats


def number(value):
    return "n/a" if value is None else f"{value:.2f}"


def interval(summary):
    if not summary:
        return "n/a"
    ci = summary["ci95"]
    bounds = ", ".join(map(number, ci)) if ci else "n/a"
    return f"{number(summary['mean'])} [{bounds}]"


def table(header, rows):
    print("| " + " | ".join(header) + " |")
    print("|" + "---|" * len(header))
    for row in rows:
        print("| " + " | ".join(map(str, row)) + " |")
    print()


def adjusted(pairs):
    n = len(pairs)
    if n < 3:
        return f"insufficient degrees of freedom (n={n})."
    x = [float(t["CpuMeanPercent"]) - float(c["CpuMeanPercent"]) for c, t in pairs]
    y = [float(t["TPS"]) - float(c["TPS"]) for c, t in pairs]
    xm, ym = statistics.mean(x), statistics.mean(y)
    xx = sum((v-xm)**2 for v in x)
    if xx == 0:
        return "CPU slope unidentified."
    slope = sum((u-xm)*(v-ym) for u, v in zip(x, y)) / xx
    effect = ym - slope*xm
    residual = sum((v-effect-slope*u)**2 for u, v in zip(x, y))
    half = T95[n-2] * math.sqrt(residual/(n-2) * (1/n + xm*xm/xx))
    return (f"{effect:+.2f} TPS (95% CI {effect-half:+.2f} to {effect+half:+.2f}), "
            f"CPU slope {slope:+.2f} TPS/point, n={n}.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--job", required=True)
    args = parser.parse_args()
    folder = args.folder
    batch = collect(folder)
    with (folder / "arms.csv").open(encoding="utf-8-sig", newline="") as source:
        rows = list(csv.DictReader(source))
    pairs = {}
    for row in rows:
        pairs.setdefault(int(row["Pair"]), {})[row["Role"]] = row
    print("## " + folder.name.removeprefix("timed4976-"))
    print(f"\nJob `{args.job}`. [Per-arm receipts]({folder.name}/)\n")
    distributions, deltas, adjusted_lines = [], [], []
    for key, label in (("recorded", "All recorded"), ("screened", "Load-screened")):
        chosen = [(p["control"], p["test"]) for i,p in pairs.items()
                  if key == "recorded" or i not in batch["flags"]]
        if not chosen:
            continue
        for index, role in enumerate(("control", "test")):
            arm = batch[key][role]
            tps = arm["TPS"]
            ci = tps["ci95"]
            loads = []
            for field, divisor in (("CpuMeanPercent", 1), ("RamMeanUsedMiB", 1024),
                                   ("DiskMeanMiBPerSecond", 1), ("GpuMeanPercent", 1)):
                loads.append(number(arm[field]["mean"]/divisor if arm[field] else None))
            distributions.append([f"{label} {role} ({chosen[0][index]['Arm']})", len(chosen),
                                  *[number(tps[f]) for f in ("median", "iqr", "mean", "sd")],
                                  " to ".join(map(number, ci)) if ci else "n/a", *loads])
        absolute = stats(float(t["TPS"])-float(c["TPS"]) for c,t in chosen)
        change = batch[key]["inGame"]
        largest = max(abs(100*(float(t["TPS"])/float(c["TPS"])-1)) for c,t in chosen)
        deltas.append([label, len(chosen), interval(absolute), interval(change),
                       interval(batch[key]["commandWindow"]), number(largest)])
        adjusted_lines.append(f"{label} adjusted: {adjusted(chosen)}")

    table(["Set / role","n","Median TPS","IQR","Mean TPS","SD","Mean 95% CI","CPU %",
           "RAM used GiB","Disk MiB/s","GPU %"], distributions)
    table(["Set","Pairs","Paired TPS delta [95% CI]","Paired change % [95% CI]",
           "Command-window change % [95% CI]","Max absolute TPS change %"], deltas)
    pair_rows = []
    for i, p in pairs.items():
        values = [number(float(p[role][field])) for role in ("control","test")
                  for field in ("TPS","CpuMeanPercent")]
        times = " / ".join(p[r]["SampleWindowStartUtc"][11:19] for r in ("control","test"))
        pair_rows.append([i,*values,times,", ".join(batch["flags"].get(i, ["within screen"]))])
    table(["Pair","Control TPS","Control CPU %","Test TPS","Test CPU %","Window starts UTC","Load"],pair_rows)
    print(*adjusted_lines, "", sep="\n")
    if batch["ticks"] == 18000:
        windows = []
        for row in rows:
            stem = f"pair-{row['Pair']}-{row['Role']}-{row['Arm']}"
            rates = []
            for part in (1,2,3):
                receipt = read_json(folder / f"{stem}-measure-{part}.json")
                output = receipt["Responses"][0]["Output"]
                seconds = float(re.search(r"elapsedSeconds=([0-9.]+)", output)[1])
                rates.append(6000/seconds)
            windows.append([row["Pair"]+" "+row["Role"], number(float(row["CpuMeanPercent"])),
                            *map(number, rates),number(statistics.stdev(rates))])
        table(["Pair / role","Mean CPU %","Window 1 TPS","Window 2 TPS","Window 3 TPS",
               "Within-process SD TPS"], windows)


if __name__ == "__main__":
    main()
