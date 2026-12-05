"""Summarize all completed rev1043 batches and compare measurement costs."""
import argparse
import json
from pathlib import Path
from study_stats import collect, interaction


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("study", type=Path)
    args = parser.parse_args()
    batches = {p.parent.name.removeprefix("timed4976-"): collect(p.parent)
               for p in sorted(args.study.glob("timed4976-*/summary.json"))}
    interactions = {}
    for treatment, suffix in (("ipc", "-idle"), ("sampler", "")):
        vanilla = batches.get(f"large-{treatment}-vanilla{suffix}")
        cpo = batches.get(f"large-{treatment}-cpo{suffix}")
        if vanilla and cpo:
            interactions[treatment] = {key: interaction(vanilla, cpo, key)
                                       for key in ("inGame", "commandWindow")}
    print(json.dumps(dict(batches=batches, interactions=interactions), indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
