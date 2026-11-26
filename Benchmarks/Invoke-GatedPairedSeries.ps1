[CmdletBinding(DefaultParameterSetName = 'Measure')]
param(
    [Parameter(Mandatory = $true)][string]$OutputRoot,
    [Parameter(Mandatory = $true, ParameterSetName = 'Measure')]
    [ValidateSet('1.7.4976', '1.6.4871')][string]$Build,
    [Parameter(Mandatory = $true, ParameterSetName = 'Measure')][string]$CandidateRoot,
    [Parameter(Mandatory = $true, ParameterSetName = 'Measure')][string]$Fixture,
    [Parameter(Mandatory = $true, ParameterSetName = 'Measure')][string]$FixtureSha256,
    [Parameter(Mandatory = $true, ParameterSetName = 'Measure')][ValidateRange(1, 12000)][int]$Blueprints,
    [Parameter(ParameterSetName = 'Measure')]
    [ValidateSet('TilledSoil', 'MixedConstruction')][string]$Scenario = 'TilledSoil',
    [Parameter(Mandatory = $true, ParameterSetName = 'Read')][switch]$ReadExisting
)

$ErrorActionPreference = 'Stop'
$rwa = 'H:\Dev\RimWorld\Infrastructure\AgenticHarness\RimWorld-Agent\Tools\rwa.cmd'
$soil = 'D:\Steam Library\steamapps\workshop\content\294100\725747149'
$pairs = 9
$ticks = 3000
$mixedMaterials = @(
    @{ Def = 'Wall'; Stuff = 'WoodLog'; Count = 36 }
    @{ Def = 'Door'; Stuff = 'WoodLog'; Count = 4 }
    @{ Def = 'Bed'; Stuff = 'WoodLog'; Count = 8 }
    @{ Def = 'DiningChair'; Stuff = 'WoodLog'; Count = 8 }
)

function Read-Measurement([string]$path)
{
    $series = @(Select-String -LiteralPath $path -Pattern '^ticksPerSecond=(\d+(?:\.\d+)?)$')
    if ($series.Count -ne 1) { throw "Expected one TPS measurement in $path" }
    $value = [double]::Parse($series[0].Matches[0].Groups[1].Value, [Globalization.CultureInfo]::InvariantCulture)
    if ($value -le 0) { throw "Invalid TPS in $path" }
    return $value
}

function Write-Summary
{
    $rows = foreach ($pair in 1..$pairs)
    {
        $baseline = Read-Measurement (Join-Path $OutputRoot "baseline-$pair.txt")
        $candidate = Read-Measurement (Join-Path $OutputRoot "candidate-$pair.txt")
        $counterPath = Join-Path $OutputRoot "candidate-$pair-counts.json"
        $counts = if (Test-Path -LiteralPath $counterPath)
        {
            Get-Content -Raw -LiteralPath $counterPath | ConvertFrom-Json
        }
        [pscustomobject]@{ Pair = $pair; BaselineTPS = $baseline; CandidateTPS = $candidate
            PairedPercent = 100 * ($candidate / $baseline - 1)
            Attempts = $counts.Attempts; Hits = $counts.Hits }
    }
    $mean = ($rows.PairedPercent | Measure-Object -Average).Average
    $sumSquares = ($rows | ForEach-Object { [Math]::Pow($_.PairedPercent - $mean, 2) } |
        Measure-Object -Sum).Sum
    # Two-sided Student t interval with eight degrees of freedom.
    $margin = 2.306004135 * [Math]::Sqrt($sumSquares / (($pairs - 1) * $pairs))
    $counterPairs = @($rows | Where-Object { $null -ne $_.Attempts }).Count
    if ($counterPairs -ne $pairs -and (!$ReadExisting -or $counterPairs -ne 0))
    {
        throw "Expected counters for all $pairs candidate pairs. Found $counterPairs."
    }
    $attempts = if ($counterPairs) { ($rows.Attempts | Measure-Object -Sum).Sum }
    $hits = if ($counterPairs) { ($rows.Hits | Measure-Object -Sum).Sum }
    if (!$ReadExisting) { $rows | Export-Csv -LiteralPath (Join-Path $OutputRoot 'pairs.csv') -NoTypeInformation }
    [pscustomobject]@{
        Pairs = $pairs
        BaselineMeanTPS = ($rows.BaselineTPS | Measure-Object -Average).Average
        CandidateMeanTPS = ($rows.CandidateTPS | Measure-Object -Average).Average
        MeanPairedPercent = $mean
        Lower95 = $mean - $margin
        Upper95 = $mean + $margin
        Attempts = $attempts
        Hits = $hits
        HitRatePercent = if ($attempts -gt 0) { 100 * $hits / $attempts }
    }
}

if ($ReadExisting)
{
    Write-Summary
    return
}

if (Test-Path -LiteralPath $OutputRoot) { throw "Benchmark output already exists: $OutputRoot" }
$CandidateRoot = (Resolve-Path -LiteralPath $CandidateRoot).ProviderPath
$Fixture = (Resolve-Path -LiteralPath $Fixture).ProviderPath
$hash = (Get-FileHash -LiteralPath $Fixture).Hash
if ($hash -ne $FixtureSha256) { throw "Fixture SHA-256 changed: $hash" }
$saveName = [IO.Path]::GetFileNameWithoutExtension($Fixture)
if ($saveName -notmatch '^[A-Za-z0-9_-]+$') { throw 'Use a simple fixture save name.' }

$version = '1.7'
$runtimeId = 'waylith-preserved-runtime'
$expected = '1.7.4976 rev1043'
if ($Build -eq '1.6.4871')
{
    $version = '1.6'
    $runtimeId = 'runtime-depot'
    $expected = '1.6.4871 rev573'
}
$payload = Join-Path $CandidateRoot "$version\Assemblies\Construction Performance Optimizer.dll"
$payloadHash = (Get-FileHash -LiteralPath $payload).Hash
New-Item -ItemType Directory -Path $OutputRoot | Out-Null

function Invoke-Harness([string[]]$arguments, [string]$rawLog, [switch]$RetryBusy)
{
    $deadline = [DateTime]::UtcNow.AddMinutes(20)
    do
    {
        $raw = & $rwa @arguments 2>&1 | Out-String
        Add-Content -LiteralPath $rawLog -Value $raw
        if ($LASTEXITCODE -eq 0) { return ($raw | ConvertFrom-Json) }
        if (!$RetryBusy -or $raw -notmatch 'RWA-COORDINATION-BUSY|RWA-LEASE-BLOCKED' -or
            [DateTime]::UtcNow -ge $deadline) { throw "$($arguments[0]) failed. See $rawLog" }
        Start-Sleep -Seconds 30
    } while ($true)
}

$doctor = Invoke-Harness @('doctor', '-Version', $version, '-RuntimeId', $runtimeId) (Join-Path $OutputRoot 'doctor.json')
if (!$doctor.Ready -or $doctor.RequestedVersion -ne $version -or $doctor.LeaseBlockers.Count -ne 0 -or
    $doctor.SelectedRuntime.RuntimeId -ne $runtimeId -or $doctor.SelectedRuntime.BuildNumber -ne $expected)
{
    throw "Doctor did not admit $expected ($runtimeId). See $OutputRoot\doctor.json"
}
[pscustomobject]@{ Build = $expected; RuntimeId = $runtimeId; Fixture = $Fixture; FixtureSha256 = $hash
    Scenario = $Scenario; Blueprints = $Blueprints
    MaterialBlueprints = if ($Scenario -eq 'MixedConstruction') { $mixedMaterials }
    Candidate = $CandidateRoot; CandidateDllSha256 = $payloadHash
    Pairs = $pairs; MeasuredTicks = $ticks } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutputRoot 'series.json')

function Send-Command([string]$command)
{
    $result = Invoke-Harness @('command', '-Session', $lane.SessionId, '-Command', $command) $rawLog -RetryBusy
    $out = $result.Responses[0].Output
    if (!$out) { throw "No output for $command. See $rawLog" }
    Add-Content -LiteralPath $log -Value @(">> $command", $out)
    return $out
}

function Read-ContinuationCounts
{
    $manifest = Get-Content -Raw -LiteralPath $lane.Session | ConvertFrom-Json
    $playerLog = $manifest.LogPath
    if (!$playerLog) { throw "Harness returned no player log for $($lane.SessionId)." }
    $pattern = '\[Construction Performance Optimizer\] continuation attempts=(\d+) hits=(\d+)\s*$'
    $before = @(Select-String -LiteralPath $playerLog -Pattern $pattern).Count
    $result = Send-Command 'debug-action LogContinuationCounts'
    if ($result -notmatch 'debugActionInvoked=true') { throw "Continuation counter action failed. See $log" }
    for ($read = 0; $read -lt 10; $read++)
    {
        $entries = @(Select-String -LiteralPath $playerLog -Pattern $pattern)
        if ($entries.Count -gt $before)
        {
            $match = $entries[-1].Matches[0]
            return @{ Attempts = [long]$match.Groups[1].Value; Hits = [long]$match.Groups[2].Value }
        }
        Start-Sleep -Milliseconds 250
    }
    throw "Continuation counter was not written to $playerLog."
}

foreach ($pair in 1..$pairs)
{
    $order = if ($pair % 2 -eq 0) { 'candidate', 'baseline' } else { 'baseline', 'candidate' }
    foreach ($arm in $order)
    {
        $log = Join-Path $OutputRoot "$arm-$pair.txt"
        $rawLog = Join-Path $OutputRoot "$arm-$pair.harness.log"
        if ((Get-FileHash -LiteralPath $Fixture).Hash -ne $hash -or (Get-FileHash -LiteralPath $payload).Hash -ne $payloadHash)
        {
            throw 'Fixture or candidate changed during the series.'
        }
        $options = @('start', '-Version', $version, '-RuntimeId', $runtimeId, '-Mode', 'Benchmark',
            '-Purpose', "CPO r4 $Build $Scenario $arm $pair", '-ModPath', $soil, '-SeedSavePaths', $Fixture)
        if ($arm -eq 'candidate') { $options += @('-AdditionalModPaths', $CandidateRoot) }
        $lane = Invoke-Harness $options $rawLog -RetryBusy
        if (!$lane.SessionId) { throw "Harness start returned no session ID. See $rawLog" }
        try
        {
            Set-Content -LiteralPath $log -Value "Session $($lane.SessionId)"
            Send-Command "dev-run load-save $saveName --pause-after-load" | Out-Null
            $loaded = $false
            for ($attempt = 0; $attempt -lt 20; $attempt++)
            {
                $fixtureState = Send-Command 'dev-run construction-fixture report 12000 GT_SoilTilled'
                if ($fixtureState -match "(?m)^constructionFixture\.total=$Blueprints\s*$")
                {
                    $loaded = $true
                    break
                }
                Start-Sleep -Seconds 3
            }
            if (!$loaded) { throw "The expected $Blueprints blueprints did not load. See $log" }
            if ($Scenario -eq 'MixedConstruction')
            {
                foreach ($item in $mixedMaterials)
                {
                    $state = Send-Command "dev-run construction-fixture report-material $($item.Count) $($item.Def) $($item.Stuff)"
                    if ($state -notmatch "(?m)^constructionMaterial\.blueprints=$($item.Count)\s*$")
                    {
                        throw "Expected $($item.Count) $($item.Stuff) $($item.Def) blueprints. See $log"
                    }
                }
            }
            if ($arm -eq 'candidate') { $before = Read-ContinuationCounts }
            Send-Command "dev-run measure-ticks $ticks" | Out-Null
            $tps = Read-Measurement $log
            if ($arm -eq 'candidate')
            {
                $after = Read-ContinuationCounts
                $attempts = $after.Attempts - $before.Attempts
                $hits = $after.Hits - $before.Hits
                if ($attempts -lt 0 -or $hits -lt 0 -or $hits -gt $attempts)
                {
                    throw "Invalid continuation counter delta for pair $pair. See $log."
                }
                [pscustomobject]@{ Attempts = $attempts; Hits = $hits } | ConvertTo-Json |
                    Set-Content -LiteralPath (Join-Path $OutputRoot "candidate-$pair-counts.json")
            }
            Send-Command 'dev-run construction-fixture report 12000 GT_SoilTilled' | Out-Null
            Write-Output "$Build pair $pair $arm $tps TPS"
        }
        finally
        {
            Invoke-Harness @('stop', '-Session', $lane.SessionId) $rawLog -RetryBusy | Out-Null
            Add-Content -LiteralPath $log -Value 'Owned session stopped'
        }
    }
}
$summary = Write-Summary
$summary | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutputRoot 'summary.json')
$summary
