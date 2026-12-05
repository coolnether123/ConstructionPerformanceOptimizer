# Architecture

CPO appends one instant toil to `JobDriver_PlaceNoCostFrame.MakeNewToils`.
The vanilla toils create the frame and retarget the placement job. The last
toil can then start the standard `FinishFrame` job.

## Job selection

The toil checks the queue, player-forced and prioritized work, draft and
mental state, and lord assignment. Its timetable check uses the placement
job's saved start tick, local time, and the current and adjacent assignments.
Loading a save or rebuilding toils on a joining client uses those same inputs.
The toil also checks food, rest, recreation, serious temperature injury and
actionable chemical needs. With Biotech enabled it checks mech recharge and
work mode, labor, urgent baby feeding, chemical dependency and hemogen.
Work still needs a valid entry for
`ConstructFinishFrames` in the pawn's active normal work-giver list. The
code asks vanilla's eligibility method and respects the work giver's
`ShouldSkip` check.

A job offered to this pawn by vanilla's emergency work pass sends the pawn
back through normal job selection. That pass checks work settings and
target eligibility for firefighting, patient care, rescue and modded work.
CPO runs it only when a finish job is available and the pawn has emergency
work givers. The handoff prefers the placed frame. If it fails, the toil
checks zero-cost terrain frames in distance order within eight cells of the
pawn. A frame needs to be allowed, safe, reachable and reservable. Both
`HasJobOnThing` and `JobOnThing` check
the target with `forced: false`. Only a `FinishFrame` job for that frame
qualifies. The handoff passes the placement's job giver and think tree to
vanilla. With no eligible frame, the placement job ends normally.

The direct handoff can skip the normal ThinkTree wait and select a different
nearby frame or win over other routine work. The deliberate change ends at
job selection.

## Frame validation

The 1.7 r8 candidate uses a 15-tick cadence for the FinishFrame fail predicate
only for non-burning zero-cost terrain frames. Material-backed frames and
burning frames validate on every tick. Pawn IDs stagger the scheduled checks. A separate
guard calls vanilla validation immediately before completion. Between scheduled
checks an invalid frame may still accrue work or XP or incur a botch roll.
The two patches install as a pair. A foreign owner on the validation predicate
at startup disables the pair. Earlier payloads retain vanilla validation.

## Compatibility and payloads

Installation binds the eligibility delegate and registers the placement
patch once. On 1.7 it also installs the validation pair. The build audits the patch target, target framework and
optimization for all eight builds. The package audit checks version routing,
assembly versions and both optional Multiplayer API files. Runtime
compatibility and throughput use their own isolated checks. Results for prior
candidates are recorded separately under `Benchmarks`.
