param(
    [string[]]$GameAssemblies = @(
        'H:\Games\RimWorld1-6-4871Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-7-4976-rev1043-Waylith\Assembly-CSharp.dll',
        'H:\Games\RimWorld1-7-5014-rev1195-Waylith\Assembly-CSharp.dll')
)

$ErrorActionPreference = 'Stop'
Add-Type -Path 'A:\Dev\Tools\ILSpy\.store\ilspycmd\9.1.0.7988\ilspycmd\9.1.0.7988\tools\net8.0\any\Mono.Cecil.dll'

function Get-Method($type, [string]$method)
{
    $matches = @($type.Methods | Where-Object Name -ceq $method)
    if (!$matches) { throw "Missing game method $($type.FullName)::$method" }
    return $matches
}

function Assert-Calls($method, [string[]]$expected)
{
    $calls = @($method.Body.Instructions | Where-Object OpCode -in 'call','callvirt')
    foreach ($name in $expected)
    {
        if ($calls.Operand.Name -cnotcontains $name) { throw "$($method.FullName) must call $name" }
    }
}

foreach ($path in $GameAssemblies)
{
    $game = [Mono.Cecil.ModuleDefinition]::ReadModule($path)
    try
    {
        $giver = $game.GetType('RimWorld.JobGiver_Work')
        $closure = $giver.NestedTypes | Where-Object Name -ceq '<>c__DisplayClass3_1'
        $validator = Get-Method $closure '<TryIssueJobPackage>g__Validator|0'
        $scanner = $closure.Fields | Where-Object Name -ceq 'scanner'
        if ($scanner.FieldType.FullName -cne 'RimWorld.WorkGiver_Scanner' -or
            !$scanner.IsPublic -or $validator.IsStatic -or
            $validator.ReturnType.FullName -cne 'System.Boolean' -or
            $validator.Parameters.Count -ne 1 -or $validator.Parameters[0].ParameterType.FullName -cne 'Verse.Thing')
        {
            throw "Unexpected frame validator shape in $path."
        }
        Assert-Calls (Get-Method $giver 'TryIssueJobPackage') @('PawnCanUseWorkGiver','ClosestThingReachable','JobOnThing')
        Assert-Calls $validator @('IsForbidden','HasJobOnThing')
        Assert-Calls (Get-Method ($game.GetType('RimWorld.WorkGiver_Scanner')) 'HasJobOnThing') @('JobOnThing')

        $search = $game.GetType('Verse.GenClosest')
        Assert-Calls (Get-Method $search 'ClosestThingReachable') @('EarlyOutSearch','RegionwiseBFSWorker')
        Assert-Calls (Get-Method $search 'RegionwiseBFSWorker') @('GetRegion','SetParameters','BreadthFirstTraverse','Clear')
        $processor = $game.GetType('Verse.RegionProcessorClosestThingReachable')
        Assert-Calls (Get-Method $processor 'RegionProcessor') @('ShouldCountRegion','Allows','ThingsMatching','ProcessThing')
        Assert-Calls (Get-Method $processor 'ProcessThing') @('ThingFromRegionListerReachable','Invoke')
        $worker = $game.GetType('Verse.RegionTraverser').NestedTypes | Where-Object Name -ceq 'BFSWorker'
        Assert-Calls (Get-Method $worker 'BreadthFirstTraverseWork') @('QueueNewOpenRegion','Invoke')

        $endJob = Get-Method ($game.GetType('Verse.AI.Pawn_JobTracker')) 'EndCurrentJob'
        Assert-Calls $endJob @('StartJob','TryFindAndStartJob')
        if ($endJob.Body.Instructions.Operand.Name -cnotcontains 'Wait_MaintainPosture')
        {
            throw "No vanilla wait in $($endJob.FullName)."
        }
    }
    finally
    {
        $game.Dispose()
    }
    Write-Output "Continuation runtime API passed for $path."
}
