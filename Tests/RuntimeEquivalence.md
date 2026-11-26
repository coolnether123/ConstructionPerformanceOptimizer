# Near-vanilla continuation runtime comparisons

Run each case from a fresh copy of its paused fixture, once with CPO disabled
and once with the staged candidate. Use the same game build, harness, mods,
save, commands and tick boundaries within a pair. Use 1.6.4871, 1.7.4976 and
1.7.5014. Run the canonical harness doctor before starting an isolated lane.

Use a free colonist and a zero-cost terrain frame. Set Anything for the
surrounding hours, top up food, rest and joy, and enable Construction.
Capture the placement end and next job start, def, target, forced status
and work giver. Read the CPO attempt and hit counters before and after
each case. A handoff case with a sole ineligible candidate requires zero hits.

| Case | Fixture or scripted change |
| --- | --- |
| Eligible continuation | Leave one reachable frame and no urgent work. Confirm one direct handoff. |
| Nearby continuation | Make the placed frame ineligible and provide two eligible alternatives at different distances. Confirm selection of the nearer frame. |
| Queue | Add another Shift order during placement. |
| Forced order | Prioritize placement outside the pawn's allowed area. |
| Prioritized work | Set `priorityWork` while the pawn is finishing a normal placement. |
| Work giver disabled | Disable ConstructFinishFrames in Better Work Tab and leave another construction giver enabled. |
| Work-giver eligibility | Remove the work giver's required capacity during placement. |
| Work-giver skip | Configure the work giver fixture so ShouldSkip returns true. |
| Target rejected | Have HasJobOnThing reject the sole frame, then repeat with HasJobOnThing true and JobOnThing returning null. |
| Forbidden | Forbid the frame after placement. |
| Area | Remove the frame's cell from the pawn's allowed area. |
| Danger | Add danger at the frame. |
| Reservation | Have a second pawn reserve the frame. |
| Drafted | Draft the pawn during placement. |
| Mental state | Start a mental state during placement. |
| Lord duty | Assign a lord duty during placement. |
| Low food | Lower food just below the race's want-to-eat threshold and provide food. |
| Low rest | Lower rest just below 30% and provide a bed. |
| Low joy | Lower recreation just below 35% in Anything after tick 5000 and provide recreation. |
| Schedule | Edit the current hour during placement, then repeat with an assignment change at the hour boundary. |
| Home fire | Add a fire inside the home area away from the build, then repeat with a burning pawn moving into the area. |
| Tending | Add a player-care patient needing active tending. |
| Emergency doctor or firefighter | Have the emergency work pass offer rescue or firefighting and record the selected job. |

For validation, start the same finish job in both arms with the same random
state. Compare a zero-cost terrain frame and a material-backed frame. Block,
forbid or ignite the frame before toil entry and during active work. Include
an active tick immediately before completion. Record the end condition and
tick, any botch, changes in work and construction XP, the exact material
counts left in the frame or dropped, and whether a completed thing appears.
Use a valid material-backed control with a fixed botch seed to compare
material loss when vanilla rolls a botch.
