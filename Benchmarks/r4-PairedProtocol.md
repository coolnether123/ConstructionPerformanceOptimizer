# r4 paired throughput protocol

Start only after runtime clearance. Use the canonical RimWorld Agent harness.
See `Tests/RuntimeEquivalence.md` for the gameplay cases.

| Build | Fixture |
| --- | --- |
| 1.7.4976 rev1043 | Preserved 7,127-blueprint Tilled Soil fixture from r2. |
| 1.7.4976 rev1043 | New mixed-construction fixture with a 120-cell Tilled Soil field, small wooden rooms and furniture. |
| 1.6.4871 rev573 | New native Tilled Soil fixture with the r2 colony and 12,000-blueprint target. Pin the actual loaded count. |

Use the original quickstart colony and 30 free colonists for the 1.6 stress
fixture. For the 1.7 mixed save, use a normal quickstart scenario with three
free colonists, ordinary work settings, and existing survival needs and
tasks. Include 120 Tilled Soil blueprints, 36 wooden walls, four wooden
doors, eight wooden beds, and eight wooden dining chairs. Place them around
the colony so jobs include hauling, material-backed construction and
zero-cost placement. Supply wood in an accessible stockpile. If seeding
through the harness, use the `construction-fixture build` and
`construction-fixture build-material` commands and verify the exact counts
before saving. Keep the save paused and pin its SHA-256. Do not reseed either
arm of a pair.

Run `Invoke-GatedPairedSeries.ps1` with the build, staged candidate directory,
pinned fixture path and hash, blueprint count and a fresh output root. Use
`-Scenario MixedConstruction` for the mixed fixture. Each arm starts its own
isolated session with the same fixture, Core, Harmony, Tilled Soil, and the
harness. The candidate arm adds CPO. The runner alternates arm order for nine
pairs and measures 3,000 paused simulation ticks per arm. Keep the three
series serial on the benchmark host.

The runner captures the counter before and after timing. A hit is a started
direct handoff. The hit rate divides total candidate hits by total candidate
attempts. For TPS it reports each arm's arithmetic mean, the mean of the
nine paired percentage changes, and the two-sided Student t 95% interval.
Also retain the per-pair output for fixture load, counter capture and session
cleanup. Use `-ReadExisting` to recalculate statistics offline.
