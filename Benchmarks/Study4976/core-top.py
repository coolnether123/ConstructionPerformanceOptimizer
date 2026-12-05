"""Print the core tables from the five long-window batch sections of a study report."""
import argparse
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("report", type=Path)
report = parser.parse_args().report.read_text(encoding="utf-8-sig")
contrasts = ("benefit-idle", "aa-vanilla-idle", "aa-cpo-idle", "ipc-vanilla-idle", "ipc-cpo-idle")
pairs, arms, loads, adjusted = [], [], [], []
for contrast in contrasts:
    heading = "## large-" + contrast + "\n"
    section = report.split(heading, 1)[1].split("\n## ", 1)[0]
    for line in section.splitlines():
        if line.startswith("Load-screened adjusted:"):
            adjusted.append(f"- {contrast} {line.removeprefix('Load-screened adjusted:').strip()}")
        elif line.startswith("| Load-screened |"):
            pairs.append("| " + contrast + " |" + line.split("|", 2)[2])
        elif line.startswith(("| Load-screened control", "| Load-screened test")):
            arms.append(line.replace("Load-screened", contrast, 1))
        elif line.startswith("| ") and line.split("|")[1].strip().isdigit():
            loads.append("| " + contrast + " " + line)

for heading, alignment, rows in (
    ("Comparison | Pairs | Paired TPS delta [95% CI] | Paired change % [95% CI] | Command-window change % [95% CI] | Largest absolute change %",
     "---|---:|---|---|---|---:", pairs),
    ("Comparison / role | n | Median TPS | IQR | Mean TPS | SD | Mean 95% CI | CPU % | RAM used GiB | Disk MiB/s | GPU %",
     "---|---:|---:|---:|---:|---:|---|---:|---:|---:|---:", arms),
    ("Comparison | Pair | Control TPS | Control CPU % | Test TPS | Test CPU % | Control / test window start UTC | Load",
     "---|---:|---:|---:|---:|---:|---|---", loads),
):
    print(f"| {heading} |", f"|{alignment}|", *rows, "", sep="\n")
print("Pair-blocked CPU-adjusted effects at equal host CPU", "", *adjusted, sep="\n")
