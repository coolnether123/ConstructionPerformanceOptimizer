param(
    [string[]]$Versions,
    [string]$PackageRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'
$manifest = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'CascadeManifest.json') | ConvertFrom-Json
$controlledVersions = @($manifest.supportVersions + $manifest.sourceVersion + $manifest.candidateVersions)
if (!$Versions)
{
    $Versions = $controlledVersions
}

$cecilPath = 'A:\Dev\Tools\ILSpy\.store\ilspycmd\9.1.0.7988\ilspycmd\9.1.0.7988\tools\net8.0\any\Mono.Cecil.dll'
Add-Type -Path $cecilPath

foreach ($version in $Versions)
{
    if ($version -notin $controlledVersions)
    {
        throw "Unsupported CPO audit version: $version"
    }

    $path = Join-Path $PackageRoot "$version\Assemblies\Construction Performance Optimizer.dll"
    $module = [Mono.Cecil.ModuleDefinition]::ReadModule($path)
    try
    {
        $expectedFramework = switch ($version)
        {
            '1.0' { '.NETFramework,Version=v3.5' }
            '1.7' { '.NETCoreApp,Version=v10.0' }
            default { '.NETFramework,Version=v4.7.2' }
        }
        $expectedRuntime = if ($version -eq '1.0') { 'v2.0.50727' } else { 'v4.0.30319' }
        $framework = $module.Assembly.CustomAttributes |
            Where-Object { $_.AttributeType.FullName -eq 'System.Runtime.Versioning.TargetFrameworkAttribute' }
        if ($module.RuntimeVersion -ne $expectedRuntime -or
            ($framework -and $framework.ConstructorArguments[0].Value -ne $expectedFramework) -or
            (!$framework -and $version -ne '1.0'))
        {
            throw "RimWorld $version payload must target $expectedFramework and CLR $expectedRuntime."
        }

        $startup = $module.GetType('ConstructionPerformanceOptimizer.Bootstrap.ConstructionPerformanceOptimizerStartup')
        $patcher = $module.GetType('ConstructionPerformanceOptimizer.Continuation.FrameContinuation')
        $install = $patcher.Methods | Where-Object Name -eq 'Install'
        $startupCalls = @($startup.Methods.Body.Instructions | Where-Object { $_.OpCode.Code -in 'Call','Ldftn' })
        $patchCalls = @($patcher.Methods.Body.Instructions | Where-Object { $_.Operand.Name -eq 'Patch' })
        $patchedTarget = @($install.Body.Instructions | Where-Object {
            $_.OpCode.Code -eq 'Ldstr' -and $_.Operand -eq 'MakeNewToils'
        })
        $forbidden = @($module.GetMemberReferences() | Where-Object {
            $_.Name -in 'EndCurrentJob','ClosestThingReachable','FailConstruction','CompleteConstruction',
                'CanConstruct','GetPatchInfo'
        })
        $debuggable = $module.Assembly.CustomAttributes |
            Where-Object { $_.AttributeType.FullName -eq 'System.Diagnostics.DebuggableAttribute' }
        $description = $module.Assembly.CustomAttributes |
            Where-Object { $_.AttributeType.FullName -eq 'System.Reflection.AssemblyDescriptionAttribute' }
        if ($startup.Methods.Count -ne 1 -or $startup.Methods[0].Name -ne '.cctor' -or
            $startup.CustomAttributes.AttributeType.FullName -notcontains 'Verse.StaticConstructorOnStartup' -or
            ($startupCalls.Operand.Name -join ',') -ne 'Install,ExecuteWhenFinished' -or
            $patchCalls.Count -ne 1 -or $patchedTarget.Count -ne 1 -or $forbidden.Count -ne 0 -or
            @($install.Body.Instructions | Where-Object { $_.Operand.FullName -eq 'RimWorld.JobDriver_PlaceNoCostFrame' }).Count -ne 1 -or
            $module.GetTypeReferences().FullName -contains 'RimWorld.JobDriver_ConstructFinishFrame' -or
            $module.AssemblyReferences.Name -notcontains '0Harmony' -or
            $module.GetType('<Module>').Methods.Count -ne 0)
        {
            throw "RimWorld $version payload must only patch the placement toil sequence."
        }

        if (($debuggable -and ([int]$debuggable.ConstructorArguments[0].Value -band 0x100)) -or
            $description.ConstructorArguments[0].Value -notlike 'Guarded frame continuation with vanilla construction validation*')
        {
            throw "RimWorld $version payload must be optimized and describe guarded continuation."
        }

        Write-Output "RimWorld $version optimized placement patch audit passed ($expectedFramework)."
    }
    finally
    {
        $module.Dispose()
    }
}
