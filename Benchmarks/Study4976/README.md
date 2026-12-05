# RimWorld 1.7.4976 paired construction study

This is the December 5 r6 benchmark. It compares vanilla and r6 on the same loaded colony, checks variation between identical configurations, and measures two observer costs. The pinned runtime, save, r6 archive, Harmony, RimWorld Agent and terrain fixture are checked by the runner. The evidence folder holds the saves, generated lanes and report.

## Read existing results

With Python 3.9 or newer, run these commands from this directory. They only read completed batches. The original lane manifests are needed to check the suspension time for the early vanilla IPC batch.

```powershell
$study = 'A:\Dev\Artifacts\cpo-1.7-benefit-20261205'
python -B .\verify-study.py $study
python -B .\summarize-study.py $study
python -B .\record-batch.py "$study\timed4976-large-benefit-idle" --job ab79cc39-68ba-4412-a74b-ad0db3de0013
python -B .\core-top.py "$study\REPORT.md"
```

Verification checks every stopwatch and normal release, and compares recomputed means and percentiles with the original batch receipts. The summary command emits JSON for each completed batch, including all pairs, the load-screened subset, host metrics, counters, blueprint counts and cross-configuration observer costs. The batch renderer emits one Markdown section with arm distributions, paired differences, host CPU, the CPU-adjusted estimate and the three tick windows where available. The last command prints the primary tables from those sections. The unit of replication is one matched pair of fresh processes. All six thousand ticks in a window contribute to one stopwatch reading.

## Reproduce a batch

Use the enclosing repository's RimWorld runtime workflow and an authorized timing window. Stage the base save and terrain mod in the study folder under `fixture`, the extracted r6 candidate under `r6`, and the per-host settings in `study-host.json`. Fixture preparation takes the hashed base save and writes or verifies six save variants. Run `prepare-fixtures.py` beside the staged fixture directory. Run `Invoke-StudyPilots4976.ps1 -StudyRoot $study` to generate each pair of untimed load receipts in a new study directory. Preserve earlier inputs, captures and lane roots.

For a single authorized batch, pass `-StudyRoot`, `-Measure`, `-Scenario`, `-Batch`, a fresh `-OutputRoot` and `-MeasuredTicksPerArm` to `Invoke-Study4976.ps1`. The runner refuses existing outputs, requires a matching pilot, checks RWA doctor and releases its own lane after every arm. A sibling file named `<OutputRoot>-skipped.txt` skips the batch before launch. `Continue-Study.ps1` runs a requested inclusive range of the numbered plan. The archived host paths and estimated durations in `hold-plan.json` describe this machine.

The original five batches used 3,000 ticks per arm. The suspended-condition reruns used 18,000 ticks, as did both sampler batches and the two completed scaling batches. The new runner defaults to 18,000 and accepts 3,000 explicitly to reproduce the earlier method. Alternating order balances first versus second launch. In the benefit batches, CPO always uses the test role. In the 18,000-tick IPC comparison, both roles run three contiguous commands. Test adds an active-mods query between commands. For sampler batches, both roles collect boundary counters and test also samples host load during the measurement. The normal benefit comparison uses the same observer settings in both arms.

`Compare-StudyMethods.ps1` compares 13 pinned methods using Mono.Cecil. The source signature list is in `static-5026-vs-5028.json`. `Run-Equivalence4976.ps1` is the prepared case driver for the six saved inputs in `correctness-inputs.json`. This series ended before those cases ran. Stage those two scripts and their JSON inputs in a separate study root before using them.
