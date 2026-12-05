$ErrorActionPreference='Stop'
$rwa='H:/Dev/RimWorld/Infrastructure/AgenticHarness/RimWorld-Agent/Tools/rwa.cmd'
$hostPath=Join-Path $PSScriptRoot 'study-host.json'
$candidate=Join-Path $PSScriptRoot 'r6/ConstructionPerformanceOptimizer'
$version='1.7'
$runtime='waylith-preserved-runtime'
$soil='A:/Dev/Artifacts/cpo-17-20261124/r6-live/r5-live/TerrainFixture'
$caseRoot=Join-Path $PSScriptRoot 'correctness4976'
if(Test-Path -LiteralPath $caseRoot){throw 'Existing case output'}
$null=New-Item -ItemType Directory -Path $caseRoot
$failed=$false
function Invoke-Rwa([string[]]$Arguments) {
    $raw = (& $rwa @Arguments -HostConfigPath $hostPath 2>&1) -join "`n"
    $code = $LASTEXITCODE
    Add-Content -LiteralPath $receipt -Value @("$(Get-Date -Format o) exit=$code $($Arguments -join ' ')", $raw)
    if ($code -ne 0) { throw "$($Arguments[0]) exit $code. See $receipt" }
    return ($raw | ConvertFrom-Json)
}

function Game($lane, [string]$Command) {
    $response = Invoke-Rwa @('command','-Session',$lane.SessionId,'-Command',$Command)
    if (!$response.Responses.Count -or $null -eq $response.Responses[0].Output) {
        throw "No game response to $Command"
    }
    return [string]$response.Responses[0].Output
}

function Wait-Map($lane) {
    $heartbeat = Join-Path (Split-Path $lane.Session) 'ipc/heartbeat.txt'
    $until = [DateTime]::UtcNow.AddMinutes(3)
    do {
        if (Test-Path -LiteralPath $heartbeat) {
            if ((Get-Content -LiteralPath $heartbeat -Raw -ErrorAction SilentlyContinue) -match 'mapReady=True') { return }
        }
        Start-Sleep -Seconds 3
    } while ([DateTime]::UtcNow -lt $until)
    throw 'Lane did not reach a map.'
}

function Start-Lane([string]$label, [string[]]$extra) {
    $doctor = Invoke-Rwa @('doctor','-Version',$version,'-RuntimeId',$runtime)
    if (!$doctor.Ready -or $doctor.UnregisteredGameProcesses.Count -gt 0 -or
        $doctor.SelectedRuntime.GameExecutable -ne 'H:\Games\RimWorld1-7-4976-rev1043-Waylith\RimWorld.exe') {
        throw 'Doctor declined the isolated runtime.'
    }
    $lane = Invoke-Rwa (@('start','-Version',$version,'-RuntimeId',$runtime,'-Mode','Normal',
        '-Purpose',"CPO r6 $version $label",'-ModPath',$soil) + $extra)
    if (!$lane.SessionId) { throw 'Start returned no session.' }
    return $lane
}

function Stop-Lane($lane) {
    if ($lane.SessionId) {
        $stop = Invoke-Rwa @('stop','-Session',$lane.SessionId)
        if ($stop.ForcedTermination -or $stop.ExitCode -ne 0) { throw 'Lane stop reported an anomaly.' }
    }
}

function Assert-Candidate($lane) {
    if ((Game $lane 'active-mods') -notmatch 'coolnether123.constructionperformanceoptimizer') { throw 'CPO missing from active mods.' }
    if ((Game $lane 'harmony-patches coolnether123.constructionperformanceoptimizer') -notmatch 'PlaceNoCostFrame') { throw 'CPO continuation patch missing.' }
}

function Job-Sample($lane, $pawn) {
    $state = Game $lane "dev-run pawn-state $pawn"
    [pscustomobject]@{
        Def = [regex]::Match($state, '(?m)^pawnState\.job\.def=([^\r\n]+)').Groups[1].Value
        Id = [regex]::Match($state, '(?m)^pawnState\.job\.id=([^\r\n]+)').Groups[1].Value
        Target = [regex]::Match($state, '(?m)^pawnState\.job\.targetA=([^\r\n]+)').Groups[1].Value
        Forced = [regex]::Match($state, '(?m)^pawnState\.job\.playerForced=([^\r\n]+)').Groups[1].Value
    }
}
function Open-Fixture($lane) {
    Game $lane "dev-run load-save $saveName --pause-after-load" | Out-Null
    $ready=$false
    foreach ($i in 1..40) {
        $state=Game $lane 'dev-run load-state'
        if ($state -match '(?im)^loadState.mapReady=true\s*$' -and
            $state -match ('(?im)^loadState.lastSaveName='+[regex]::Escape($saveName)+'\s*$')) {$ready=$true; break}
        Start-Sleep -Milliseconds 300
    }
    if (!$ready) {throw "Wrong save state for $saveName"}
    $before = Job-Sample $lane $pawn
    if ($before.Def -ne 'PlaceNoCostFrame') { throw "Recorded save did not resume placement: $($before.Def)" }
    $before
}

function Counter($lane) {
    $manifest = Get-Content $lane.Session -Raw | ConvertFrom-Json
    $pattern = 'continuation attempts=(\d+) hits=(\d+)'
    $previous = @(Select-String -LiteralPath $manifest.LogPath -Pattern $pattern).Count
    Game $lane 'debug-action LogContinuationCounts' | Out-Null
    for ($read=0; $read -lt 10; $read++) {
        $entries = @(Select-String -LiteralPath $manifest.LogPath -Pattern $pattern)
        if ($entries.Count -gt $previous) { break }
        Start-Sleep -Milliseconds 250
    }
    if ($entries.Count -le $previous) { throw 'The game did not record new CPO counters.' }
    $entry = $entries[-1]
    if (!$entry) { throw 'The CPO counters were absent.' }
    return [pscustomobject]@{Attempts=[long]$entry.Matches[0].Groups[1].Value; Hits=[long]$entry.Matches[0].Groups[2].Value}
}

$fixtures=foreach ($f in (Get-Content -Raw (Join-Path $PSScriptRoot 'correctness-inputs.json') | ConvertFrom-Json)) {
    if ((Get-FileHash -LiteralPath $f.Path).Hash -ne $f.Hash) {throw 'Fixture hash mismatch'}
    $doc=[xml](Get-Content -Raw -LiteralPath $f.Path)
    $pawn=$doc.SelectSingleNode('//curJob[def="PlaceNoCostFrame"]').ParentNode.ParentNode.id -replace '^Human',''
    $name=[IO.Path]::GetFileNameWithoutExtension($f.Path)
    [pscustomobject]@{Case=$name.Substring(8).Replace('_','-');Name=$name;Save=$f.Path;SHA256=$f.Hash;Pawn=$pawn}
}
    foreach ($arm in 'candidate','baseline') {
        $receipt = Join-Path $caseRoot "$version-$arm.log"
        $lane = $null
        try {
            $extra = @('-SeedSavePaths',$fixtures[0].Save)
            if ($arm -eq 'candidate') { $extra += @('-AdditionalModPaths',$candidate) }
            $lane = Start-Lane "CPO cases $arm" $extra
            $owned = Split-Path $lane.Session
            $manifest = Get-Content $lane.Session -Raw | ConvertFrom-Json
            $profile = Get-Item -LiteralPath $manifest.ProfileRoot
            $saves = Get-Item -LiteralPath (Join-Path $profile.FullName 'Saves')
            if (!$profile.FullName.StartsWith($owned + '\',[StringComparison]::OrdinalIgnoreCase) -or
                [bool]($profile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                [bool]($saves.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Save destination is not a physical directory in this lane.' }
            foreach ($item in ($fixtures | Select-Object -Skip 1)) {
                [IO.File]::Copy($item.Save, (Join-Path $saves.FullName "$($item.Name).rws"), $false)
            }
            if ($arm -eq 'candidate') { Assert-Candidate $lane }
            foreach ($item in $fixtures) {
                try {
                    $saveName = $item.Name
                    $pawn=$item.Pawn
                    $before = Open-Fixture $lane
                    $beforeCounts = if ($arm -eq 'candidate') { Counter $lane }
                    $skip = if ($version -eq '1.7') { 25 } else { 12 }
                    $tick = Game $lane "dev-run tick-once $skip"
                    $after = Job-Sample $lane $pawn
                    for ($step=$skip; $step -lt $skip+12 -and $after.Id -eq $before.Id; $step++) {
                        $tick = Game $lane 'dev-run tick-once 1'
                        $after = Job-Sample $lane $pawn
                    }
                    if ($after.Id -eq $before.Id) { throw 'The placement job did not transition within the sampling window.' }
                    $afterCounts = if ($arm -eq 'candidate') { Counter $lane }
                    $next = $after
                    if ($item.Case -eq 'eligible' -and $after.Def -ne 'FinishFrame') {
                        Game $lane 'dev-run tick-once 3' | Out-Null
                        $next = Job-Sample $lane $pawn
                    }
                    [pscustomobject]@{Version=$version; Arm=$arm; Case=$item.Case; FixtureHash=$item.SHA256
                        Before=$before; First=$after; FirstTick=$tick; Followup=$next
                        Attempts=$(if($beforeCounts){$afterCounts.Attempts-$beforeCounts.Attempts});
                        Hits=$(if($beforeCounts){$afterCounts.Hits-$beforeCounts.Hits})} |
                        ConvertTo-Json -Depth 6 | Set-Content (Join-Path $caseRoot "$version-$arm-$($item.Case).json")
                    Write-Output "$version $arm $($item.Case): $($after.Def) then $($next.Def)."
                } catch { $failed = $true; Write-Output "$version $arm $($item.Case) incomplete. $_" }
            }
        } catch { $failed = $true; Write-Output "$version $arm incomplete. $_" }
        finally {
            try { Stop-Lane $lane } catch { $failed = $true; Write-Output "$version $arm release incomplete. $_" }
        }
    }
if ($failed) {exit 1}
