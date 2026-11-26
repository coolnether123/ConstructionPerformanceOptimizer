# Construction Performance Optimizer

This 1.1.0 candidate restores vanilla construction behavior on RimWorld
1.0 through 1.7. It leaves job selection, construction validation and botch
rolls to RimWorld. The previous version's shortcuts could override work
priorities or let a pawn keep working after a frame became invalid.

RimWorld 1.7 is a single-player candidate. The 1.5 and 1.6 builds retain their
optional Multiplayer API files. This candidate has no settings or save data.

## Installation

Install Harmony, then extract the `ConstructionPerformanceOptimizer` folder into
RimWorld's `Mods` folder. RimWorld selects the matching build automatically.

## Build and package

Run a focused build with `Tools/Build.ps1 -Version 1.6`. Run
`Tools/Build-AllVersions.ps1` to build all eight versioned assemblies and audit
that each startup method only logs the active vanilla mode. This branch can
build the entire matrix from one source file because the candidate uses no
version-specific construction APIs. The historical `Support/*` branches
retain the original implementation and its version-specific adaptations.

After the matrix passes, run `Tools/Release.ps1 -OutputRoot <new-directory>`
to validate the versioned payloads and stage the local ZIP, checksums and
changelog. Both scripts run under Windows PowerShell.

The prior optimizer's benchmark protocols and results are under `Benchmarks`.
See `Docs/Architecture.md` for the construction behavior in this candidate.
