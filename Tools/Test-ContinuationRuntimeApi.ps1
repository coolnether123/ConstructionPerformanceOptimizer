param(
    [string[]]$GameAssemblies = @(
        'H:\Games\RimWorld1-1-2654Win64\RimWorldWin64_Data\Managed\Assembly-CSharp.dll',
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

foreach ($path in $GameAssemblies)
{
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
        Assert-References @(Get-MethodsAndClosures $finish) @('CanConstruct','FailOn','FailConstruction','CompleteConstruction','Learn')
        $driver = $game.GetType('Verse.AI.JobDriver')
        Assert-References @(Get-Method $driver 'TryActuallyStartNextToil') @('CheckCurrentToilEndOrFail','initAction')
        Assert-References @(Get-Method $driver 'DriverTick') @('CheckCurrentToilEndOrFail','tickAction')
        Write-Output "Placement, work-giver and vanilla finish API passed for $path."
    }
    finally
    {
        $game.Dispose()
    }
}
