param(
    [string[]]$GameAssemblies = @(
        'H:\Games\RimWorld1-0-2559Win64-incomplete-20260807\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-1-2654Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-2-3062Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-3-3389Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-4-3901Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-5-4409Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-6-4871Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-7-4976-rev1043-Waylith\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-7-5014-rev1195-Waylith\Assembly-CSharp.dll')
)

$ErrorActionPreference = 'Stop'
Add-Type -Path 'A:\Dev\Tools\ILSpy\.store\ilspycmd\9.1.0.7988\ilspycmd\9.1.0.7988\tools\net8.0\any\Mono.Cecil.dll'

function Get-Method($type, [string]$name)
{
    $matches = @($type.Methods | Where-Object Name -ceq $name)
    if ($matches.Count -ne 1) { throw "Expected one $($type.FullName)::$name" }
    return $matches[0]
}

function Get-MethodsAndClosures($type)
{
    $type.Methods
    foreach ($nested in $type.NestedTypes) { Get-MethodsAndClosures $nested }
}

function Assert-References($methods, [string[]]$expected)
{
    $members = @($methods | Where-Object HasBody | ForEach-Object { $_.Body.Instructions.Operand.Name })
    foreach ($name in $expected)
    {
        if ($members -cnotcontains $name) { throw "Missing $name in $($methods[0].DeclaringType.FullName)." }
    }
}

function Assert-PayloadReferences($game, [string]$version)
{
    $project = Split-Path -Parent $PSScriptRoot
    $payloadPath = Join-Path $project "$version/Assemblies/Construction Performance Optimizer.dll"
    $resolver = [Mono.Cecil.DefaultAssemblyResolver]::new()
    $resolver.AddSearchDirectory((Split-Path -Parent $game.FileName))
    $register = $resolver.GetType().GetMethod('RegisterAssembly', [Reflection.BindingFlags]'NonPublic,Instance')
    $register.Invoke($resolver, @($game.Assembly)) | Out-Null
    $parameters = [Mono.Cecil.ReaderParameters]::new()
    $parameters.AssemblyResolver = $resolver
    $payload = $null
    try
    {
        $payload = [Mono.Cecil.ModuleDefinition]::ReadModule($payloadPath, $parameters)
        $references = @($payload.GetTypeReferences() | Where-Object { $_.Scope.Name -ceq 'Assembly-CSharp' })
        $references += @($payload.GetMemberReferences() |
            Where-Object { $_.DeclaringType.Scope.Name -ceq 'Assembly-CSharp' })
        foreach ($reference in $references)
        {
            $definition = $reference.Resolve()
            if (!$definition) { throw "Unresolved $($reference.FullName) in $($game.FileName)." }
            $module = if ($definition -is [Mono.Cecil.TypeDefinition]) { $definition.Module } else { $definition.DeclaringType.Module }
            if ($module.FileName -cne $game.FileName) { throw "Resolved $($reference.FullName) against $($module.FileName)." }
        }
        return $references.Count
    }
    finally
    {
        if ($payload) { $payload.Dispose() }
        $resolver.Dispose()
    }
}

$passed = 0
foreach ($path in $GameAssemblies)
{
    if ($path -notmatch 'RimWorld(1)[.-]([0-7])') { throw "Cannot identify the payload version for $path." }
    $version = "$($Matches[1]).$($Matches[2])"
    $game = [Mono.Cecil.ModuleDefinition]::ReadModule($path)
    try
    {
        $giver = $game.GetType('RimWorld.JobGiver_Work')
        $eligibility = Get-Method $giver 'PawnCanUseWorkGiver'
        if ($eligibility.IsStatic -or $eligibility.ReturnType.FullName -cne 'System.Boolean' -or
            ($eligibility.Parameters.ParameterType.FullName -join ',') -cne 'Verse.Pawn,RimWorld.WorkGiver')
        {
            throw "Unexpected work-giver eligibility signature in $path."
        }
        Assert-References @($eligibility) @('ShouldSkip','MissingRequiredCapacity')
        Assert-References @(Get-Method $giver 'TryIssueJobPackage') @('get_WorkGiversInOrderEmergency','PawnCanUseWorkGiver')
        Assert-References @(Get-Method ($game.GetType('RimWorld.WorkGiver_Scanner')) 'HasJobOnThing') @('JobOnThing')

        $placement = $game.GetType('RimWorld.JobDriver_PlaceNoCostFrame')
        $sequence = Get-Method $placement 'MakeNewToils'
        if ($sequence.ReturnType.FullName -cne 'System.Collections.Generic.IEnumerable`1<Verse.AI.Toil>')
        {
            throw "Unexpected placement iterator signature in $path."
        }
        Assert-References @(Get-MethodsAndClosures $placement) @('MakeSolidThingFromBlueprintIfNecessary')
        Assert-References @(Get-MethodsAndClosures ($game.GetType('RimWorld.Toils_Construct'))) @('SetTarget')

        $finish = $game.GetType('RimWorld.JobDriver_ConstructFinishFrame')
        $frame = $game.GetType('RimWorld.Frame')
        $cost = if ([version]$version -lt [version]'1.5') { 'MaterialsNeeded' } else { 'TotalMaterialCost' }
        Assert-References @(Get-Method $frame $cost) @('get_Stuff','CostListAdjusted')
        Assert-References @(Get-MethodsAndClosures $finish) @('CanConstruct','FailOn','FailConstruction','CompleteConstruction','Learn')
        $driver = $game.GetType('Verse.AI.JobDriver')
        Assert-References @(Get-Method $driver 'TryActuallyStartNextToil') @('CheckCurrentToilEndOrFail','initAction')
        Assert-References @(Get-Method $driver 'DriverTick') @('CheckCurrentToilEndOrFail','tickAction')
        Assert-References @(Get-Method $driver 'ExposeData') @('SetupToils')

        $job = $game.GetType('Verse.AI.Job')
        Assert-References @(Get-Method $job 'ExposeData') @('startTick')
        $tracker = $game.GetType('Verse.AI.Pawn_JobTracker')
        $start = Get-Method $tracker 'StartJob'
        $parameters = @($start.Parameters.Name)
        if ($parameters -cnotcontains 'jobGiver' -or $parameters -cnotcontains 'thinkTree' -or
            ($parameters -ccontains 'canReturnCurJobToPool') -ne ($version -ne '1.0'))
        {
            throw "Unexpected StartJob context or pooling parameters in $path."
        }
        if ($version -eq '1.0')
        {
            Assert-References @($start) @('lastJobGiver','lastJobGiverThinkTree')
        }
        else
        {
            Assert-References @($start) @('jobGiver','jobGiverThinkTree')
        }

        $temperature = $game.GetType('RimWorld.JobGiver_SeekSafeTemperature')
        Assert-References @(Get-MethodsAndClosures $temperature) @('HasTemperatureInjury')
        if ([version]$version -ge [version]'1.4')
        {
            $energy = $game.GetType('RimWorld.JobGiver_GetEnergy')
            Assert-References @(Get-Method $energy 'GetPriority') @('ShouldAutoRecharge')
            $babySafety = $game.GetType('RimWorld.JobGiver_BringBabyToSafety')
            Assert-References @(Get-Method $babySafety 'TryGiveJob') @('FindUnsafeBaby','BringBabyToSafetyUnforced')
        }

        $referenceCount = Assert-PayloadReferences $game $version
        $passed++
        Write-Output "RimWorld $version API and $referenceCount payload references passed for $path."
    }
    finally
    {
        $game.Dispose()
    }
}
Write-Output "Continuation runtime API passed for $passed game assemblies."
