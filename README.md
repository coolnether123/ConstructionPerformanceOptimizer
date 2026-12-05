# Construction Performance Optimizer

After placing a zero-cost terrain frame, this mod checks the pawn's queue,
work settings, needs, schedule, emergencies and whether the frame can be
worked safely. In those conditions, a pawn may finish the just-placed frame or another zero-cost terrain frame within eight cells instead of re-running the full ThinkTree.
The 1.7 r8 candidate checks active, non-burning zero-cost terrain frames every
15 ticks and again at completion. Material-backed frames and burning frames
keep the original validation frequency.

RimWorld 1.7 is a single-player candidate. The 1.5 and 1.6 builds retain their
optional Multiplayer API files. This candidate has no settings or save data.

## Installation

Install Harmony, then extract the `ConstructionPerformanceOptimizer` folder into
RimWorld's `Mods` folder. RimWorld selects the matching build automatically.

## Build and package

Run a focused build with `Tools/Build.ps1 -Version 1.6`. Run
`Tools/Build-AllVersions.ps1` to build and audit all eight versioned
assemblies. The audit checks the placement patch on all versions and the validation pair
on 1.7. All eight payloads build from the same source.

After the matrix passes, run `Tools/Release.ps1 -OutputRoot <new-directory>`
to validate the versioned payloads and stage the local ZIP, checksums and
changelog. Both scripts run under Windows PowerShell.

The prior optimizer's benchmark protocols and results are under `Benchmarks`.
See `Docs/Architecture.md` for the construction behavior in this candidate.

In development mode, use **Construction Performance Optimizer → Log
continuation counts** in the debug actions menu to write attempts and hits to
the game log. RimWorld 1.0 logs the counts every 256 attempts in development mode.
