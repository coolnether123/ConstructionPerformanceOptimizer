# Construction Performance Optimizer

This 1.1.0 candidate can skip the region search after placing a zero-cost
terrain frame on RimWorld 1.6 and 1.7. It takes the shortcut only when
vanilla reaches the finish-frame work giver and the just-placed frame is
the sole candidate in the first region. RimWorld handles job selection,
finish validation and botch rolls.

RimWorld 1.7 is a single-player candidate. The 1.5 and 1.6 builds retain their
optional Multiplayer API files. This candidate has no settings or save data.

## Installation

Install Harmony, then extract the `ConstructionPerformanceOptimizer` folder into
RimWorld's `Mods` folder. RimWorld selects the matching build automatically.

## Build and package

Run a focused build with `Tools/Build.ps1 -Version 1.6`. Run
`Tools/Build-AllVersions.ps1` to build and audit all eight versioned
assemblies. The audit checks the patch entry points on 1.6 and 1.7 and the
logging-only startup on 1.0 through 1.5. The historical `Support/*`
branches retain their earlier implementations.

After the matrix passes, run `Tools/Release.ps1 -OutputRoot <new-directory>`
to validate the versioned payloads and stage the local ZIP, checksums and
changelog. Both scripts run under Windows PowerShell.

The prior optimizer's benchmark protocols and results are under `Benchmarks`.
See `Docs/Architecture.md` for the construction behavior in this candidate.
