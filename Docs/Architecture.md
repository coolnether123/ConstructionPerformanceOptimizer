# Architecture

The 1.1.0 candidate keeps the package identity and all eight version folders.
Its startup class logs that RimWorld owns construction. CPO installs no
Harmony patches and stores no gameplay state. The optional Multiplayer API
files in the 1.5 and 1.6 folders retain the previous package layout.

## Job selection

RimWorld ends the zero-cost terrain placement job before returning to the
think tree. That transition is observable. A queued order, allowed-area
restriction, emergency, need, schedule or higher-priority work can change
which job wins. Work tab mods can also change the active work-giver list.
Even if the same pawn eventually finishes the same frame, skipping the
vanilla handoff can change when that work starts and which pawn reserves it.

CPO therefore uses the full vanilla transition for every frame placement.
RimWorld and work tab mods apply their own work-giver gates, forced-job rules,
reservation checks and work ordering through their normal paths.

## Frame validation

RimWorld checks construction eligibility before starting the build toil and
during work. A frame can become invalid even on a tick when it would neither
botch nor complete. Skipping the check can change when the pawn stops and
how much work, experience or material is consumed. A guard at the end of the
work action cannot undo those effects. Material-free jobs still accrue work
and can delay later choices.

The candidate leaves every validation check and completion action in the
game's normal call chain. There is no cadence or paired completion guard.
Other mods retain their existing control of these paths.

## Compatibility and payloads

The candidate compiles the same logging-only startup for every supported
version. The older reference pins and their target frameworks come from the
version-specific branches. The new build does not advance those branches.
The binary audit checks the startup method and target framework for every
payload. The package audit checks version routing, assembly versions and the
presence of the two optional bridge files.

The benchmark directories preserve evidence for earlier builds. Their
measurements do not describe this candidate.
