# Gated continuation runtime comparisons

Run each case from a fresh copy of its paused fixture, once with CPO disabled
and once with the staged candidate. Use the same game build, harness, mods,
save, commands, random seed and tick boundaries within each pair. Use
1.6.4871, 1.7.4976 and 1.7.5014. Run the canonical harness doctor for each build
before starting an isolated lane.

Use a normal free colonist and a zero-cost terrain frame for the handoff
cases. Keep the pawn next to the frame when its placement job ends. Put the
frame in the pawn's starting region and keep it the only frame there unless
the case says otherwise. Set Anything for the surrounding hours and top up
food, rest and joy. Turn on Construction and provide conflicting work only
where specified. Capture the placement end tick, the wait end tick and
the next job's start tick, def, target, forced status and work giver.

| Case | Fixture or scripted change | Compare |
| --- | --- | --- |
| Eligible continuation | No conflicting work, sole reachable frame in the starting region | Both arms finish the same frame after the same wait. Verify that the candidate visits its shortcut. |
| Competing frames | Add another frame in the starting region, once nearer and once tied | Same target and tick. |
| Queue | Queue a separate Shift order during placement, and repeat during the one-tick wait | The queued job wins in both arms. |
| Forced order | Prioritize the placement outside the pawn's allowed area | Same intermediate jobs and target after the force ends. |
| Work giver excluded | Disable only ConstructFinishFrames in Better Work Tab, then use another enabled Construction giver | Same work-giver order and target. |
| Work-giver eligibility | Disable the pawn's required capacity or apply its work-giver eligibility restriction before the handoff | The finish scanner does not offer a job. |
| Work-giver skip | Use a controlled work-giver fixture to make ShouldSkip true | The finish scanner is skipped. |
| Candidate rejected | Make the frame incomplete or set its skill requirement above the pawn's skill | HasJobOnThing rejects it. Compare the fallback target and checks. |
| Job creation rejected | Use a controlled work-giver fixture with HasJobOnThing true and JobOnThing returning null for the frame | Compare the next job. Record that the foreign patch fence is active if the fixture uses Harmony. |
| Forbidden | Forbid the frame after placement | Both arms skip that frame. |
| Area | Remove the frame cell from the pawn's allowed area after placement | Compare the chosen target even if vanilla will still allow reaching from an adjacent cell. |
| Danger | Place fire or another hazard at the frame before the search | Compare job and start tick. |
| Reservation | Have the second pawn reserve the frame before the search | Compare job and target. |
| Drafted | Draft the pawn before the handoff | Compare job and standing state. |
| Mental state | Begin a mental state before the handoff | Compare job and mental state. |
| Lord duty | Assign a lord and duty before the handoff | Compare job and duty. |
| Low food | Set food below the race's want-to-eat threshold and provide food | Compare job, tick and target. |
| Low rest | Set rest immediately below 30% and provide a bed | Compare job, tick and target. |
| Low joy | Set joy immediately below 35% in Anything after tick 5000 and provide recreation | Compare job, tick and target. |
| Schedule | Change the assignment during the hour and repeat with the handoff across a change at the hour boundary | Compare job, tick and assignment. |
| Earlier work | Give the pawn eligible higher-priority work, then enable earlier work without an eligible target as a control | Compare the work giver and job in both fixture variants. |
| Foreign search owner | Add a controlled observer to an audited search method | Both arms reach vanilla traversal. |

For finish validation, seed a zero-cost terrain frame and a material-backed
frame in separate scenarios. Snapshot the frame's work and material stacks,
the pawn's construction XP and the job state. In separate pairs, obstruct
the frame or set it on fire before toil entry and during active work. Include
an active tick immediately before completion. Record the end condition and
tick, any botch, changes to work and XP, the exact material counts left in the
frame or dropped, and whether a completed thing appears. Run a valid
material-backed control with a fixed botch seed to compare loss when vanilla
does roll a botch. A failed pair includes any difference in these outcomes.

The harness construction probe can show aggregate validation and completion
counts. Its Harmony hooks can trigger the candidate's foreign-owner check.
Use an uninstrumented lane for throughput and a debugger or dedicated fixture
observer for the eligible path and event-by-event evidence.
