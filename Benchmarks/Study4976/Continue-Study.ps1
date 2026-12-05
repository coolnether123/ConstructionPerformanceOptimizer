[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$StudyRoot,
    [Parameter(Mandatory)][ValidateRange(1,12)][int]$First,
    [Parameter(Mandatory)][ValidateRange(1,12)][int]$Last,
    [ValidateSet(3000,18000)][int]$MeasuredTicksPerArm=18000,
    [switch]$IdleRerun
)
$ErrorActionPreference = 'Stop'
if ($First -gt $Last) { throw 'First must be less than or equal to Last.' }
$plan = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'hold-plan.json') | ConvertFrom-Json
foreach ($number in $First..$Last) {
    $batch = $plan[$number-1]
    $name = "timed4976-$($batch.scenario)-$($batch.batch)"
    if ($IdleRerun) { $name += '-idle' }
    & (Join-Path $PSScriptRoot 'Invoke-Study4976.ps1') -StudyRoot $StudyRoot -Measure -Scenario $batch.scenario -Batch $batch.batch -MeasuredTicksPerArm $MeasuredTicksPerArm -OutputRoot (Join-Path $StudyRoot $name)
}
