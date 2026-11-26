# Architecture

The 1.1.0 candidate keeps the package identity and all eight version folders.
On 1.6 and 1.7 CPO uses Harmony to track the handoff between a zero-cost
terrain placement job and the next normal job search. The handoff lives in
memory. The older versions retain a logging-only startup.

## Job selection

RimWorld ends the zero-cost terrain placement job before returning to the
think tree. That transition is observable. A queued order, allowed-area
restriction, emergency, need, schedule or higher-priority work can change
which job wins. Work tab mods can also change the active work-giver list.
Even if the same pawn eventually finishes the same frame, skipping the
vanilla handoff can change when that work starts and which pawn reserves it.

CPO preserves the one-tick vanilla wait and runs its checks at most once
per placement, after the think tree reaches the standard finish-frame
scanner. Work-giver eligibility, `ShouldSkip` and all earlier work givers
have already run. CPO can bypass the region traversal when the frame is
the sole reachable candidate in the starting region, under the standard
unprioritized scanner arguments. Its checks also cover queued and forced
jobs, danger, allowed areas, reservations, duty, needs and timetable changes.
Vanilla's validator calls `HasJobOnThing` and the job giver calls
`JobOnThing` with `forced: false`. A rejected candidate falls through to
the vanilla search, replaying its first validation result once.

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

The binary audit checks every startup and target framework and limits the
modern Harmony hooks to the placement handoff and frame search. When the
runtime search API differs or another Harmony owner patches the search,
CPO uses the regular traversal. The package audit checks version routing,
assembly versions and the two optional Multiplayer API bridge files.

The benchmark directories preserve evidence for earlier builds. Their
measurements do not describe this candidate.
