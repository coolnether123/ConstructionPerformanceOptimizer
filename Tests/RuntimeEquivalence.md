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
| Nearby continuation | Make the placed frame ineligible. Provide two eligible zero-cost terrain frames at different distances and a closer material-backed frame. Confirm selection of the nearest zero-cost frame. |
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
| Schedule | Change the current assignment during placement, then repeat with a job that crosses an hour boundary. Save during placement and compare the handoff before and after loading. On 1.5 and 1.6, repeat with a second player joining during placement and compare the next job and simulation clocks. |
| Serious temperature injury | Test at the Serious stage of heatstroke or hypothermia, with a path to a safe temperature. Repeat at the preceding stage. |
| Chemical addiction | Use withdrawal from an allowed drug with a reachable dose. Repeat with no available dose. |
| Mech auto-recharge and work mode | With Biotech enabled, place as a constructoid just below and at the vanilla auto-recharge threshold. Repeat above the threshold in a non-Work mode. |
| Labor | Start labor on a pawn in the placement job with Biotech enabled. |
| Urgent baby feeding | Have the builder eligible to feed a reachable baby with urgent autofeeding and a valid food source. Repeat without a valid source. |
| Baby outdoors in winter | Leave a baby outdoors in unsafe temperatures with the builder set as an Urgent caregiver. While the caregiver walks to place a tilled-soil frame, make the vanilla safety job available. Confirm the safety job takes precedence and CPO records zero hits. |
| Mech switched to Recharge | Switch a Constructoid's control group from Work to Recharge mid-walk on a tilled-soil placement job. Confirm vanilla interrupts placement and CPO records zero hits. |
| Chemical dependency | Use a due dependency with a reachable dose. Repeat with no available dose. |
| Hemogen | Use a pawn with an actionable hemogen need and a reachable source. Repeat with no available source. |
| Home fire | Test a reachable home-area fire for a pawn assigned to firefighting. Repeat with a fire that pawn cannot fight. |
| Tending | Give a doctor a reachable patient eligible for emergency care. Repeat with only an animal needing minor tending elsewhere on the map. |
| Emergency doctor or firefighter | Have the emergency work pass offer rescue or firefighting and record the selected job. |

An eligible handoff can defer these vanilla checks by one finish job:

- Seeking the allowed area and dropping unused inventory.
- Picking up a dropped weapon, optimizing apparel, styling and dyeing hair,
  stocking or unloading inventory, and packing food.
- Taking drugs under the drug policy, age reversal, moving drugs into
  inventory, neural supercharge, deathrest, meditating in bed, learning,
  meditating, and reloading.

For validation, start the same finish job in both arms with the same random
state. Compare a zero-cost terrain frame and a material-backed frame. Block,
forbid or ignite the frame before toil entry and during active work. Include
an active tick immediately before completion. Record the end condition and
tick, any botch, changes in work and construction XP, the exact material
counts left in the frame or dropped, and whether a completed thing appears.
Use a valid material-backed control with a fixed botch seed to compare
material loss when vanilla rolls a botch.
