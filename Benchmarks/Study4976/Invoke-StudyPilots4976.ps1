[CmdletBinding()]
param([string]$StudyRoot=$PSScriptRoot)
$ErrorActionPreference='Stop'
foreach ($scenario in 'large','none','small','medium','mixed','one-builder') {
    $result = Join-Path $StudyRoot "pilot4976-$scenario"
    if (Test-Path (Join-Path $result 'dry-run.json')) { continue }
    & (Join-Path $PSScriptRoot 'Invoke-Study4976.ps1') -StudyRoot $StudyRoot -Scenario $scenario -DryRun -OutputRoot $result
}
