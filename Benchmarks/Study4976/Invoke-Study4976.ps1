
[CmdletBinding(DefaultParameterSetName = 'DryRun')]
param(
    [Parameter(ParameterSetName = 'DryRun', Mandatory)][switch]$DryRun,
    [Parameter(ParameterSetName = 'Measure', Mandatory)][switch]$Measure,
    [ValidateSet('benefit','aa-vanilla','aa-cpo','ipc-vanilla','ipc-cpo','sampler-vanilla','sampler-cpo')][string]$Batch='benefit',
    [ValidateSet('large','medium','small','none','mixed','one-builder')][string]$Scenario='large',
    [string]$StudyRoot=$PSScriptRoot,
    [ValidateSet(3000,18000)][int]$MeasuredTicksPerArm=18000,
    [Parameter(Mandatory)][string]$OutputRoot
)

$ErrorActionPreference = 'Stop'
$rwa = 'H:\Dev\RimWorld\Infrastructure\AgenticHarness\RimWorld-Agent\Tools\rwa.cmd'
$hostConfig = (Join-Path $StudyRoot 'study-host.json')
$runtime = 'H:\Games\RimWorld1-7-4976-rev1043-Waylith'
$version = '1.7'
$build = '1.7.4976 rev1043'
$runtimeId = 'waylith-preserved-runtime'
$exeHash = 'EB7DB15592D9AAF9C952F1E82D96320C713B2952BED08ACFB4E880149C78B46A'
$assemblyHash = 'A75352BE43FF6FE20A45F014DD0969E90842EE6468C60655D02B9F5138EB69E7'
$zipSha = 'CBBBBE76B90D85394F26C21348952C6EF36CE1EE719FD7FB6EC9E96222F100B6'
$soil = Join-Path $StudyRoot 'fixture\TilledSoil17'
$candidate = Join-Path $StudyRoot 'r6\ConstructionPerformanceOptimizer'
$zip = 'A:\Dev\Artifacts\cpo-17-20261124\r6-near-vanilla\ConstructionPerformanceOptimizer-1.1.0-r6.zip'
$spec = (Get-Content (Join-Path $StudyRoot 'fixture/study-fixtures.json') -Raw | ConvertFrom-Json).$Scenario
$fixture = $spec.path
$fixtureSha = $spec.sha
$saveName = [IO.Path]::GetFileNameWithoutExtension($fixture)
$pairCount = if ($Batch -eq 'benefit' -and $Scenario -eq 'large') {8} else {4}
$ticks = $MeasuredTicksPerArm
$longWindows = $Measure -and $ticks -eq 18000
$mode = if ($DryRun) { 'Normal' } else { 'Benchmark' }

function Assert-Pin($path, $sha) {
    if ((Get-FileHash -LiteralPath $path).Hash -ne $sha) { throw "SHA-256 mismatch for $path" }
}

function Write-Json($path, $value) {
    $value | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $path -Encoding UTF8
}

function Invoke-Rwa([string[]]$Arguments, [string]$Name) {
    $path = Join-Path $OutputRoot "$Name.json"
    & $rwa @Arguments -HostConfigPath $hostConfig 2> "$path.stderr" | Set-Content -LiteralPath $path -Encoding UTF8
    if ($LASTEXITCODE -ne 0) {
        $errorText = (Get-Content -LiteralPath "$path.stderr" -TotalCount 3) -join ' '
        throw "RWA $($Arguments[0]) exited $LASTEXITCODE. $errorText Receipt $path"
    }
    Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
}

function Send-Game([string]$Session, [string]$Command, [string]$Name) {
    $result = Invoke-Rwa @('command','-Session',$Session,'-Command',$Command) $Name
    $output = $result.Responses[0].Output
    if (!$output) { throw "RWA returned no output for $Command. Receipt $Name" }
    return $output
}

function Read-Counts($Lane, [string]$Name) {
    $manifest = Get-Content -LiteralPath $Lane.Session -Raw | ConvertFrom-Json
    $pattern = '\[Construction Performance Optimizer\] continuation attempts=(\d+) hits=(\d+)\s*$'
    $existing = @(Select-String -LiteralPath $manifest.LogPath -Pattern $pattern).Count
    if ((Send-Game $Lane.SessionId 'debug-action LogContinuationCounts' $Name) -notmatch 'debugActionInvoked=true') {
        throw "CPO continuation counter action failed in $Name"
    }
    foreach ($retry in 1..10) {
        $entries = @(Select-String -LiteralPath $manifest.LogPath -Pattern $pattern)
        if ($entries.Count -gt $existing) {
            $match = $entries[-1].Matches[0]
            return [pscustomobject]@{ Attempts = [long]$match.Groups[1].Value; Hits = [long]$match.Groups[2].Value }
        }
        Start-Sleep -Milliseconds 250
    }
    throw "CPO continuation counters missing in $Name"
}

function Start-HostSamples {
    $samples = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    $finished = [System.Threading.ManualResetEvent]::new($false)
    $ready = [System.Threading.ManualResetEvent]::new($false)
    $worker = [powershell]::Create()
    $null = $worker.AddScript({
        param($Samples,$Finished,$Ready)
        $ErrorActionPreference = 'Stop'
        $cpu = [System.Diagnostics.PerformanceCounter]::new('Processor','% Processor Time','_Total',$true)
        $disk = [System.Diagnostics.PerformanceCounter]::new('PhysicalDisk','Disk Bytes/sec','_Total',$true)
        $ram = [System.Diagnostics.PerformanceCounter]::new('Memory','Available MBytes',$true)
        try {
            $gpuCategory = [Diagnostics.PerformanceCounterCategory]::new('GPU Engine')
            $gpu = @($gpuCategory.GetInstanceNames() | ForEach-Object {
                $counter = [Diagnostics.PerformanceCounter]::new('GPU Engine','Utilization Percentage',$_,$true)
                $null = $counter.NextValue()
                [pscustomobject]@{Counter=$counter; Engine=$_ -replace '^pid_\d+_', ''}
            })
            if (!$gpu.Count) { throw 'No WDDM GPU engine counters' }
            $null = $disk.NextValue()
            $null = $cpu.NextValue()
            $Ready.Set() | Out-Null
            while (!$Finished.WaitOne(1000)) {
                $Samples.Enqueue([pscustomobject]@{
                    GpuPercent = ($gpu | Group-Object Engine | ForEach-Object {
                        ($_.Group | ForEach-Object {$_.Counter.NextValue()} | Measure-Object -Sum).Sum
                    } | Measure-Object -Maximum).Maximum
                    Utc = [DateTime]::UtcNow
                    DiskMiBPerSecond = [double]$disk.NextValue() / 1MB
                    CpuPercent = [double]$cpu.NextValue()
                    AvailableRamMiB = [double]$ram.NextValue()
                })
            }
        } finally { $disk.Dispose(); $cpu.Dispose(); $ram.Dispose() }
    }).AddArgument($samples).AddArgument($finished).AddArgument($ready)
    $handle = $worker.BeginInvoke()
    if (!$ready.WaitOne(15000)) {
        $worker.Stop()
        $errorText = @($worker.InvocationStateInfo.Reason; $worker.Streams.Error) -join ' '
        $worker.Dispose()
        $finished.Dispose()
        $ready.Dispose()
        throw "Host CPU/RAM counters could not start. $errorText"
    }
    $ready.Dispose()
    [pscustomobject]@{ Worker=$worker; Handle=$handle; Finished=$finished; Samples=$samples }
}

function Stop-HostSamples($Sampler) {
    try {
        $Sampler.Finished.Set() | Out-Null
        $null = $Sampler.Worker.EndInvoke($Sampler.Handle)
        if ($Sampler.Worker.HadErrors) { throw ($Sampler.Worker.Streams.Error -join ' ') }
    } finally { $Sampler.Worker.Dispose(); $Sampler.Finished.Dispose() }
    return $Sampler.Samples.ToArray()
}

function Get-Statistics([double[]]$Values) {
    $ordered = @($Values | Sort-Object)
    $quartiles = foreach ($fraction in 0.25,0.5,0.75) {
        $offset = ($ordered.Count - 1) * $fraction
        $lo = [int][Math]::Floor($offset)
        $hi = [int][Math]::Ceiling($offset)
        $ordered[$lo] + ($offset - $lo) * ($ordered[$hi] - $ordered[$lo])
    }
    $mean = ($Values | Measure-Object -Average).Average
    $squares = ($Values | ForEach-Object { [Math]::Pow($_ - $mean, 2) } | Measure-Object -Sum).Sum
    # Two-sided 95% Student t interval across independent pairs.
    $n = $Values.Count
    $sd = [Math]::Sqrt($squares / ($n - 1))
    $critical = @{4=3.182446305; 8=2.364624252}[$n]
    if (!$critical) {throw "unsupported pair count $n"}
    $margin = $critical * $sd / [Math]::Sqrt($n)
    [pscustomobject]@{ N=$Values.Count; SD=$sd; Median=$quartiles[1]; Q1=$quartiles[0]; Q3=$quartiles[2]
        IQR=$quartiles[2]-$quartiles[0]; Mean=$mean; Lower95=$mean-$margin; Upper95=$mean+$margin }
}

if ($Measure -and (Test-Path -LiteralPath "$OutputRoot-skipped.txt")) {
    Write-Host "Skipping batch per $OutputRoot-skipped.txt"
    return
}
if (Test-Path -LiteralPath $OutputRoot) { throw "Output already exists $OutputRoot" }
New-Item -ItemType Directory -Path $OutputRoot | Out-Null
Assert-Pin (Join-Path $runtime 'RimWorld.exe') $exeHash
Assert-Pin (Join-Path $runtime 'Assembly-CSharp.dll') $assemblyHash
Assert-Pin $fixture $fixtureSha
Assert-Pin $zip $zipSha
Assert-Pin (Join-Path $soil 'Defs\Terrain.xml') '4C318387747CB3C4533804BBD23115F83F78B377F88D389A5B65773371948ACB'
Assert-Pin 'H:/Dev/RimWorld/Deliverables/BWT-1.7-port/default-live-packages-01/Harmony/1.7/Assemblies/0Harmony.dll' 'FD77B88724F4104440DF0CF979A851D35EEC75EA3A7E86297D04ABE47C71AFF6'
Assert-Pin 'H:/Dev/RimWorld/Deliverables/BWT-1.7-port/normal-final-packages-03/RimWorldAgent/1.7/Assemblies/RimWorld Agent.dll' '3B1755254361ED9821D2E9EB25DB4E86E412DEE2A16DB4B702727FB5F96BF864'
$checksums = Join-Path $candidate 'SHA256SUMS'
foreach ($entry in (Get-Content -LiteralPath $checksums)) {
    $pin = $entry -split '  ',2
    Assert-Pin (Join-Path $candidate $pin[1]) $pin[0]
}
$payload = Join-Path $candidate '1.7\Assemblies\Construction Performance Optimizer.dll'
$payloadSha = (Get-FileHash -LiteralPath $payload).Hash
$dryReceipt = Join-Path $StudyRoot "pilot4976-$Scenario/dry-run.json"
if ($Measure) {
    $dry = Get-Content -LiteralPath $dryReceipt -Raw | ConvertFrom-Json
    if ($dry.Build -ne $build -or $dry.FixtureSha -ne $fixtureSha -or $dry.PayloadSha -ne $payloadSha -or
        $dry.ArmCount -ne 2 -or $dry.TotalTimedPairs -ne 0) { throw 'Dry run receipt does not match these inputs' }
    $expectedBlueprints = $dry.Blueprints
}
$doctor = Invoke-Rwa @('doctor','-Version',$version,'-RuntimeId',$runtimeId) 'doctor'
if (!$doctor.Ready -or $doctor.SelectedRuntime.BuildNumber -ne $build -or
    $doctor.SelectedRuntime.GameExecutable -ne (Join-Path $runtime 'RimWorld.exe')) { throw 'RWA did not admit the pinned runtime' }
if ($Measure -and (@($doctor.ResourceLeases).Count -gt 0 -or @($doctor.UnregisteredGameProcesses).Count -gt 0)) { throw 'Another lease or unregistered game is present. See doctor.json' }
$totalRam = (Get-CimInstance Win32_OperatingSystem).TotalVisibleMemorySize / 1024

# Each pair starts from the same save in fresh processes. Launch order alternates.
$seriesStarted = [DateTime]::UtcNow
$armResults = foreach ($pair in 1..$(if ($DryRun) { 1 } else { $pairCount })) {
    $order = if ($pair % 2 -eq 1) { 'control','test' } else { 'test','control' }
    $pairTick = $null
    foreach ($role in $order) {
        $arm = if ($DryRun -or $Batch -eq 'benefit') { if ($role -eq 'control') {'vanilla'} else {'cpo'} } else { $Batch.Split('-')[1] }
        $useSampler = !($Batch.StartsWith('sampler') -and $role -eq 'control')
        $useIpc = $Batch.StartsWith('ipc') -and $role -eq 'test'
        $armStart = [DateTime]::UtcNow
        $name = "pair-$pair-$role-$arm"
        Assert-Pin $fixture $fixtureSha
        Assert-Pin $payload $payloadSha
        $args = @('start','-Version',$version,'-RuntimeId',$runtimeId,'-Mode',$mode,
            '-Purpose',"CPO r6 $version $name",'-ModPath',$soil,'-SeedSavePaths',$fixture,'-StartupTimeoutSeconds','600')
        if ($arm -eq 'cpo') { $args += @('-AdditionalModPaths',$candidate) }
        $lane = Invoke-Rwa $args "$name-start"
        if (!$lane.SessionId) { throw 'RWA returned no owned session' }
        try {
            $mods = Send-Game $lane.SessionId 'active-mods' "$name-mods"
            $activeIds = @([regex]::Matches($mods,'(?m)^packageId=([^ ]+)') | ForEach-Object { $_.Groups[1].Value.ToLowerInvariant() })
            $expectedIds = @('ludeon.rimworld','brrainz.harmony','coolnether123.rimworldagent','gt.sam.tilledsoil')
            if ($arm -eq 'cpo') { $expectedIds += 'coolnether123.constructionperformanceoptimizer' }
            if (Compare-Object $expectedIds $activeIds) { throw "Unexpected package set in $name" }
            $hasCpo = $mods -match 'coolnether123\.constructionperformanceoptimizer'
            if ($hasCpo -ne ($arm -eq 'cpo') -or $mods -notmatch 'gt\.sam\.tilledsoil') {
                throw "Unexpected active mods in $name-mods.json"
            }
            $null = Send-Game $lane.SessionId "dev-run load-save $saveName --pause-after-load" "$name-load"
            $count = $null
            foreach ($poll in 1..15) {
                $report = Send-Game $lane.SessionId 'dev-run construction-fixture report 12000 GT_SoilTilled' "$name-fixture-$poll"
                $match = [regex]::Match($report, '(?m)^constructionFixture\.total=(\d+)\s*$')
                if ($match.Success -and ([int]$match.Groups[1].Value -gt 0 -or $Scenario -eq 'none')) {
                    $count = [int]$match.Groups[1].Value
                    break
                }
                Start-Sleep -Seconds 2
            }
            $state = Send-Game $lane.SessionId 'dev-run load-state' "$name-loaded"
            $tick = [regex]::Match($state, '(?m)^loadState.tickCount=(\d+)\s*$')
            if (!$tick.Success -or $state -notmatch '(?im)^loadState.mapReady=true\s*$' -or $state -notmatch ([regex]::Escape("loadState.lastSaveName=$saveName"))) {throw "Unverified save load: $name"}
            $startTick = [long]$tick.Groups[1].Value
            if ($null -ne $pairTick -and $pairTick -ne $startTick) {throw "Mismatched arm starting ticks: $pairTick, $startTick"}
            $pairTick=$startTick
            if ($Scenario -eq 'mixed') {
                foreach ($definition in 'Door','Wall','DiningChair') {
                    $targetMaterial=$spec.counts.("Blueprint_$definition")
                    $material=Send-Game $lane.SessionId "dev-run construction-fixture report-material $targetMaterial $definition WoodLog" "$name-$definition"
                    if ($material -notmatch "(?m)^constructionMaterial.blueprints=$targetMaterial\s*$") {throw "Wrong $definition count in $name"}
                }
            }
            if ($DryRun -and $arm -eq 'vanilla') {
                $target = [int]$spec.counts.Blueprint_GT_SoilTilled
                if ($null -eq $count -or ($count -ne $target -and !($target -gt 0 -and $count -eq ($target-1)))) { throw "Unexpected fixture size $count (target $target)" }
                $expectedBlueprints = $count
            }
            if ($count -ne $expectedBlueprints) { throw "Wrong blueprint count in $name. Found $count. Expected $expectedBlueprints" }
            if ($arm -eq 'cpo') {
                $patch = Send-Game $lane.SessionId 'harmony-patches coolnether123.constructionperformanceoptimizer' "$name-harmony"
                if ($patch -notmatch 'PlaceNoCostFrame') { throw "Missing r6 placement patch" }
            }
            if ($arm -eq 'cpo') { $before = Read-Counts $lane "$name-counts-before" }
            $logPath = (Get-Content -Raw -LiteralPath $lane.Session | ConvertFrom-Json).LogPath
            $beforeLogLength = (Get-Item -LiteralPath $logPath).Length
            $sampler = if ($useSampler) { Start-HostSamples }
            if ($Batch.StartsWith('sampler')) {
                $boundaryCpu=[Diagnostics.PerformanceCounter]::new('Processor','% Processor Time','_Total',$true)
                $boundaryDisk=[Diagnostics.PerformanceCounter]::new('PhysicalDisk','Disk Bytes/sec','_Total',$true)
                $boundaryRam=[Diagnostics.PerformanceCounter]::new('Memory','Available MBytes',$true)
                $cpuStart=$boundaryCpu.NextSample()
                $diskStart=$boundaryDisk.NextSample()
                $ramStart=$boundaryRam.NextValue()
            }
            $timingStart = [DateTime]::UtcNow
            try {
                if ($DryRun) { Start-Sleep -Milliseconds 2400 }
                else {
                    $parts = if ($useIpc -or $longWindows) {3} else {1}
                    $steps = $ticks / $parts
                    $seconds = 0.0
                    $end = $null
                    foreach ($part in 1..$parts) {
                        if ($useIpc -and $part -gt 1) { $null = Send-Game $lane.SessionId 'active-mods' "$name-probe-$part" }
                        $result = Send-Game $lane.SessionId "dev-run measure-ticks $steps" "$name-measure-$part"
                        $r = [regex]::Match($result,'(?m)^startTick=(\d+)\r?\nendTick=(\d+)')
                        $e = [regex]::Match($result,'(?m)^elapsedSeconds=([0-9.]+)')
                        if (!$r.Success -or ($part -eq 1 -and [long]$r.Groups[1].Value -ne $startTick) -or !$e.Success -or [long]$r.Groups[2].Value-[long]$r.Groups[1].Value -ne $steps -or
                            ($null -ne $end -and $end -ne [long]$r.Groups[1].Value)) { throw 'Noncontiguous or incomplete measurement' }
                        $end = [long]$r.Groups[2].Value
                        $seconds += [double]$e.Groups[1].Value
                    }
                }
            } finally {
                $timingEnd = [DateTime]::UtcNow
                if ($Batch.StartsWith('sampler')) {
                    $boundaryCpuMean=[Diagnostics.CounterSample]::Calculate($cpuStart,$boundaryCpu.NextSample())
                    $boundaryDiskMean=[Diagnostics.CounterSample]::Calculate($diskStart,$boundaryDisk.NextSample())/1MB
                    $boundaryRamUsed=$totalRam-($ramStart+$boundaryRam.NextValue())/2
                    $boundaryCpu.Dispose()
                    $boundaryRam.Dispose()
                    $boundaryDisk.Dispose()
                }
                $samples = if ($useSampler) { @(Stop-HostSamples $sampler) }
            }
            if ($Measure) {
                $stream = [IO.File]::Open($logPath,'Open','Read','ReadWrite')
                try {
                    $null = $stream.Seek($beforeLogLength,'Begin')
                    $reader = [IO.StreamReader]::new($stream)
                    try { $windowLog = $reader.ReadToEnd() } finally { $reader.Dispose() }
                } finally { $stream.Dispose() }
                $windowLog | Set-Content -LiteralPath (Join-Path $OutputRoot "$name-window.log")
                if ($windowLog -match '(?im)^.*\bERROR\s|^Unhandled exception') {throw "Game error during measurement in $name-window.log"}
            }
            if ($useSampler -and !$samples.Count) { throw "Missing CPU/RAM samples for $name" }
            $samples | Export-Csv -NoTypeInformation -LiteralPath (Join-Path $OutputRoot "$name-host.csv")
            $cpu = $samples.CpuPercent | Measure-Object -Average -Minimum -Maximum
            $avail = $samples.AvailableRamMiB | Measure-Object -Average -Minimum -Maximum
            $tps = $null
            $attempts = $null
            $hits = $null
            if ($Measure) {
                $tps = $ticks / $seconds
                if ($tps -le 0) { throw "Invalid TPS for $name" }
                $remaining = Send-Game $lane.SessionId 'dev-run construction-fixture report 12000 GT_SoilTilled' "$name-after-fixture"
                $remainingMatch=[regex]::Match($remaining,'(?m)^constructionFixture\.total=(\d+)\s*$')
                if (!$remainingMatch.Success) {throw "Missing post-measurement count in $name"}
                $remainingTerrain = [int]$remainingMatch.Groups[1].Value
                if ($Scenario -eq 'mixed') {
                    foreach ($definition in 'Door','Wall','DiningChair') {
                        $null = Send-Game $lane.SessionId "dev-run construction-fixture report-material 1 $definition WoodLog" "$name-after-$definition"
                    }
                }
                if ($arm -eq 'cpo') {
                    $after = Read-Counts $lane "$name-counts-after"
                    $attempts = $after.Attempts - $before.Attempts
                    $hits = $after.Hits - $before.Hits
                    if ($attempts -lt 0 -or $hits -lt 0 -or $hits -gt $attempts) { throw "Invalid CPO counter delta for $name" }
                }
            }
            $row = [pscustomobject]@{
                StartTick=$startTick; Pair=$pair; Role=$role; Arm=$arm; Batch=$Batch; Scenario=$Scenario
                EndToEndTPS=$(if ($Measure) {$ticks/($timingEnd-$timingStart).TotalSeconds})
                DiskMeanMiBPerSecond=($samples.DiskMiBPerSecond | Measure-Object -Average).Average
                GpuMeanPercent=($samples.GpuPercent | Measure-Object -Average).Average; TPS=$tps; Blueprints=$count; Attempts=$attempts; Hits=$hits
                EndTerrainBlueprints=$(if ($Measure) {$remainingTerrain}); HostSamples=$samples.Count; CpuMeanPercent=$cpu.Average; CpuMinPercent=$cpu.Minimum; CpuMaxPercent=$cpu.Maximum
                RamMeanUsedMiB=$(if ($useSampler){$totalRam-$avail.Average}); RamMinUsedMiB=$(if ($useSampler){$totalRam-$avail.Maximum}); RamMaxUsedMiB=$(if ($useSampler){$totalRam-$avail.Minimum})
                RamTotalVisibleMiB=$totalRam; SampleWindowStartUtc=$timingStart.ToString('o'); SampleWindowEndUtc=$timingEnd.ToString('o')
            }
        } finally {
            $stop = Invoke-Rwa @('stop','-Session',$lane.SessionId) "$name-stop"
            if ($stop.Status -ne 'released' -or $stop.ForcedTermination -or $stop.ExitCode -ne 0) {throw "Abnormal lane stop: $name"}
        }
        if ($Batch.StartsWith('sampler')) {
            $row.CpuMeanPercent=$boundaryCpuMean
            $row.DiskMeanMiBPerSecond=$boundaryDiskMean
            $row.RamMeanUsedMiB=$boundaryRamUsed
            if (!$useSampler) {$row.GpuMeanPercent=$null}
        }
        $row | Add-Member -NotePropertyName WallSeconds -NotePropertyValue ([DateTime]::UtcNow-$armStart).TotalSeconds
        Write-Json (Join-Path $OutputRoot "$name.json") $row
        Write-Host "$name blueprints=$count TPS=$tps wall=$([Math]::Round($row.WallSeconds))s"
        $row
    }
}
$armResults | Export-Csv -NoTypeInformation -LiteralPath (Join-Path $OutputRoot 'arms.csv')
$receipt = [ordered]@{
    Build=$build; Runtime=$runtime; AssemblySha=$assemblyHash; Fixture=$fixture; FixtureSha=$fixtureSha
    PackageZip=$zip; PackageSha=$zipSha; PayloadSha=$payloadSha; ArmCount=@($armResults).Count
    Blueprints=$expectedBlueprints; WallSeconds=([DateTime]::UtcNow-$seriesStarted).TotalSeconds
}
if ($DryRun) {
    $receipt.TotalTimedPairs = 0
    Write-Json (Join-Path $OutputRoot 'dry-run.json') $receipt
    return
}
$receipt.TotalTimedPairs = $pairCount
$receipt.MeasuredTicksPerArm = $ticks
$control = @($armResults | Where-Object Role -eq 'control')
$test = @($armResults | Where-Object Role -eq 'test')
$pairs = foreach ($i in 0..($pairCount-1)) {
    $a=$control[$i]
    $b=$test[$i]
    if ($a.Pair -ne $b.Pair) {throw 'Unmatched pair'}
    [pscustomobject]@{Pair=$a.Pair; DeltaTPS=$b.TPS-$a.TPS; DeltaPercent=100*($b.TPS/$a.TPS-1)
        EndToEndPercent=100*($b.EndToEndTPS/$a.EndToEndTPS-1)}
}
$pairs | Export-Csv -NoTypeInformation -LiteralPath (Join-Path $OutputRoot 'pairs.csv')
$receipt.Control=Get-Statistics $control.TPS
$receipt.Test=Get-Statistics $test.TPS
$receipt.DeltaTPS=Get-Statistics $pairs.DeltaTPS
$receipt.DeltaPercent=Get-Statistics $pairs.DeltaPercent
$receipt.EndToEndPercent=Get-Statistics $pairs.EndToEndPercent
Write-Json (Join-Path $OutputRoot 'summary.json') $receipt
