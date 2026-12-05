param(
    [Parameter(Mandatory)][string]$OutputRoot,
    [Parameter(Mandatory)][string]$HostConfig,
    [Parameter(Mandatory)][string]$SoilMod,
    [Parameter(Mandatory)][string]$SaveCopy,
    [Parameter(Mandatory)][string]$TimingFlag,
    [string]$Candidate,
    [switch]$CensusOnly,
    [switch]$ContinuationOnly,
    [string]$CensusSaveCopy,
    [int]$OrdinaryFireSeeds = 1,
    [string[]]$Frames = @('Wall','Door','terrain'),
    [string[]]$Actions = @('fire','precomplete','validComplete','control','forbid','cancel','remove','draft','allowed','home','priority','pawn','reload'),
    [int[]]$Seeds = @(1)
)
$ErrorActionPreference = 'Stop'
$rwa = 'H:\Dev\RimWorld\Infrastructure\AgenticHarness\RimWorld-Agent\Tools\rwa.cmd'
New-Item -ItemType Directory -Path $OutputRoot -ErrorAction Stop | Out-Null
function Invoke-Lane($arguments,$name) {
    $receipt = Join-Path $OutputRoot "$name.json"
    & $rwa @arguments -HostConfigPath $HostConfig > $receipt 2> "$receipt.stderr"
    if ($LASTEXITCODE) { throw "RWA failed. See $receipt" }
    Get-Content -Raw $receipt | ConvertFrom-Json
}
function Send($command,$name) {
    $response = Invoke-Lane @('command','-Session',$lane.SessionId,'-Command',$command) $name
    $response.Responses[0].Output
}
function Load-Paused($save,$name) {
    $queued = Send "dev-run load-save $save --pause-after-load" "$name-load"
    $generation = [regex]::Match($queued, '(?m)^loadSave.generation=(\d+)')
    if (!$generation.Success) { throw "Missing load generation for $save" }
    do {
        $state = Send 'dev-run load-state' "$name-state"
        if ($state -match 'loadState.status=(error|failed)') { throw $state }
    } until ($state -match 'loadPending=False' -and $state -match '(?m)^loadState.completedGeneration=(\d+)' -and [int]$Matches[1] -gt [int]$generation.Groups[1].Value -and $state -match 'loadState.mapReady=True' -and $state -match "loadState.lastSaveName=$save\s" -and $state -match 'timeSpeed=Paused')
}
$runtime = @('-Version','1.7','-RuntimeId','waylith-preserved-runtime')
$mods = Join-Path $OutputRoot 'mods.txt'
@($SoilMod,$Candidate) | Where-Object { $_ } | Set-Content $mods
if (Test-Path -LiteralPath $TimingFlag) { throw 'Timing window active' }
$lane = Invoke-Lane (@('start') + $runtime + @('-Purpose','ValidationTrials','-Mode','Benchmark','-ModPath',$PSScriptRoot,
    '-AdditionalModPathsFile',$mods,'-SeedSavePaths',$SaveCopy,'-StartupTimeoutSeconds','600')) 'start'
try {
    $manifest = Get-Content -Raw $lane.Session | ConvertFrom-Json
    if ($manifest.BuildNumber -ne '1.7.4976 rev1043' -or $manifest.Mode -ne 'Benchmark') { throw 'Unexpected admitted runtime' }
    $profile = $manifest.ProfileRoot
    $active = Send 'active-mods' 'active-mods'
    if (($active -match 'coolnether123.constructionperformanceoptimizer') -ne [bool]$Candidate) { throw 'Wrong candidate arm' }
    if ($Candidate) {
        $patches = Send 'harmony-patches coolnether123.constructionperformanceoptimizer' 'patches'
        if (!$ContinuationOnly -and ($patches -notmatch "FinishFrameValidationThrottlePatch" -or $patches -notmatch "FinishFrameCompletionGuardPatch")) { throw 'Missing finish frame patches' }
    }
    if ($CensusOnly -or $CensusSaveCopy) {
        $censusSave = $SaveCopy
        if ($CensusSaveCopy) {
            $censusSave = $CensusSaveCopy
            Copy-Item -LiteralPath $CensusSaveCopy -Destination (Join-Path $profile Saves) -ErrorAction Stop
        }
        Load-Paused ([IO.Path]::GetFileNameWithoutExtension($censusSave)) 'large'
        foreach ($boundary in 'before','after') {
            if ($boundary -eq 'after') {
                foreach ($part in 1..3) {
                    $null = Send 'dev-run measure-ticks 6000' "advance-$part"
                }
            }
            $null = Send 'debug-action CountConstructionCells' "count-$boundary"
            Copy-Item (Join-Path $profile census.json) (Join-Path $OutputRoot "cells-$boundary.json")
        }
        $before = Get-Content (Join-Path $OutputRoot cells-before.json) -Raw | ConvertFrom-Json
        $after = Get-Content (Join-Path $OutputRoot cells-after.json) -Raw | ConvertFrom-Json
        if ($after.tick - $before.tick -ne 18000 -or $before.map -ne $after.map) { throw 'Wrong census interval' }
        $remaining = [Collections.Generic.HashSet[int]]::new([int[]]$after.blueprints)
        $framesLeft = [Collections.Generic.HashSet[int]]::new([int[]]$after.frames)
        $finished = [Collections.Generic.HashSet[int]]::new([int[]]$after.finished)
        $oldTiles = [Collections.Generic.HashSet[int]]::new([int[]]$before.finished)
        $removed = @($before.blueprints | Where-Object { !$remaining.Contains($_) })
        $converted = @($removed | Where-Object { $finished.Contains($_) -and !$oldTiles.Contains($_) })
        $pending = @($removed | Where-Object { $framesLeft.Contains($_) })
        $unaccounted = @($removed | Where-Object { !$framesLeft.Contains($_) -and (!$finished.Contains($_) -or $oldTiles.Contains($_)) })
        [ordered]@{ start=$before.tick; end=$after.tick; initial=$before.blueprints.Count; removed=$removed.Count;
            finished=$converted.Count; framesLeft=$pending.Count; unaccountedCells=$unaccounted } |
            ConvertTo-Json | Set-Content (Join-Path $OutputRoot census-summary.json)
        if ($CensusOnly) { return }
    }
    foreach ($frame in $Frames) {
        foreach ($action in $Actions) {
            $actionSeeds = $Seeds
            if ($action -eq 'fire' -and $frame -ne 'terrain' -and $OrdinaryFireSeeds -gt 1) {
                $actionSeeds = @(($Seeds + (1..$OrdinaryFireSeeds)) | Sort-Object -Unique)
            }
            foreach ($seed in $actionSeeds) {
                $name = "$frame-$action-$seed"
                Load-Paused ([IO.Path]::GetFileNameWithoutExtension($SaveCopy)) $name
                @($frame,$action,$seed) | Set-Content (Join-Path $profile trial.txt)
                $prepared = Send 'debug-action PrepareConstructionTrial' "$name-prepare"
                if ($prepared -notmatch 'debugActionInvoked=true') { throw $prepared }
                if ($action -eq 'reload') {
                    $null = Send "dev-run save-game TrialMidJob" "$name-save"
                    Load-Paused 'TrialMidJob' "$name-reload"
                    $state = Send 'dev-run load-state' "$name-reload-tick"
                    $record = Join-Path $profile prepared.txt
                    $fields = (Get-Content $record -Raw).Trim().Split(' ')
                    $match = [regex]::Match($state, '(?m)^loadState.tickCount=(\d+)')
                    if (!$match.Success -or [int]$match.Groups[1].Value -notin @([int]$fields[0], (1+[int]$fields[0]))) { throw 'Unexpected save load tick' }
                    Copy-Item $record (Join-Path $OutputRoot "$name-before-save.txt")
                    $fields[0] = $match.Groups[1].Value
                    [IO.File]::WriteAllText($record, ($fields -join ' '))
                }
                $result = Join-Path $profile result.json
                if (Test-Path $result) { Remove-Item -LiteralPath $result }
                $measured = Send 'debug-action MeasureConstructionTrial' "$name-measure"
                if ($measured -notmatch 'debugActionInvoked=true') { throw $measured }
                Copy-Item -LiteralPath $result -Destination (Join-Path $OutputRoot "$name-result.json")
            }
        }
    }
} finally {
    $stop = Invoke-Lane @('stop','-Session',$lane.SessionId) 'stop'
    if ($stop.Status -ne 'released' -or $stop.ForcedTermination -or $stop.ExitCode -ne 0) { throw 'Abnormal RWA stop' }
}
