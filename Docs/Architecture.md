# Architecture

CPO appends one instant toil to `JobDriver_PlaceNoCostFrame.MakeNewToils`.
The vanilla toils create the frame and retarget the placement job. The last
toil can then start the standard `FinishFrame` job.

## Job selection

The toil checks the queue, player-forced and prioritized work, draft and
mental state, and lord assignment. It checks food, rest, recreation and the
timetable, including edits since placement began and assignment changes at
the adjacent hour boundaries. Work still needs a valid entry for
`ConstructFinishFrames` in the pawn's active normal work-giver list. The
code asks vanilla's eligibility method and respects the work giver's
`ShouldSkip` check.

A home-area fire, a pawn needing tending, or a job offered by vanilla's
emergency work pass sends the pawn back through normal job selection. The
emergency pass can cover rescue and modded emergency work. The handoff
prefers the placed frame. If it fails, the toil checks nearby frames in
distance order within eight cells of the pawn. A frame needs to be allowed,
safe, reachable and reservable. Both `HasJobOnThing` and `JobOnThing` check
the target with `forced: false`. Only a `FinishFrame` job for that frame
qualifies. With no eligible frame, the placement job ends normally.

The direct handoff can skip the normal ThinkTree wait and select a different
nearby frame or win over other routine work. The deliberate change ends at
job selection.

## Frame validation

The vanilla finish driver validates before work and controls all botch
rolls, work, experience, material use and completion. The candidate only
patches the placement driver.

## Compatibility and payloads

Installation binds the eligibility delegate and registers the placement
patch once. The build audits the patch target, target framework and
optimization for all eight builds. The package audit checks version routing,
assembly versions and both optional Multiplayer API files. Runtime
compatibility and throughput use their own isolated checks. Results for prior
candidates are recorded separately under `Benchmarks`.
