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
        $expectedStartupCalls = 'Install,ExecuteWhenFinished'
        $forbiddenNames = @('EndCurrentJob','ClosestThingReachable','FailConstruction')
        if ($version -eq '1.7')
        {
            $expectedStartupCalls += ',Install,ExecuteWhenFinished'
            $installer = $module.GetType('ConstructionPerformanceOptimizer.Bootstrap.PatchInstaller')
            $installMethod = $installer.Methods | Where-Object Name -eq 'Install'
            $validationPatches = @($installMethod.Body.Instructions | Where-Object {
                $_.OpCode.Code -eq 'Ldtoken' -and $_.Operand.Namespace -eq 'ConstructionPerformanceOptimizer.Patches'
            } | ForEach-Object { $_.Operand.Name })
            $installerCalls = @($installMethod.Body.Instructions | ForEach-Object { $_.Operand.Name })
            if ($startupCalls[2].Operand.DeclaringType.FullName -ne $installer.FullName -or
                ($validationPatches -join ',') -ne 'FinishFrameCompletionGuardPatch,FinishFrameValidationThrottlePatch' -or
                @($installerCalls | Where-Object { $_ -eq 'Unpatch' }).Count -ne 2)
            {
                throw 'RimWorld 1.7 payload must install the guard before the throttle and roll back both targets.'
            }
        }
        else
        {
            $forbiddenNames += 'CompleteConstruction','CanConstruct','GetPatchInfo'
        }
        $forbidden = @($module.GetMemberReferences() | Where-Object {
            $_.Name -in $forbiddenNames
        })
        $debuggable = $module.Assembly.CustomAttributes |
            Where-Object { $_.AttributeType.FullName -eq 'System.Diagnostics.DebuggableAttribute' }
        $description = $module.Assembly.CustomAttributes |
            Where-Object { $_.AttributeType.FullName -eq 'System.Reflection.AssemblyDescriptionAttribute' }
        if ($startup.Methods.Count -ne 1 -or $startup.Methods[0].Name -ne '.cctor' -or
            $startup.CustomAttributes.AttributeType.FullName -notcontains 'Verse.StaticConstructorOnStartup' -or
            ($startupCalls.Operand.Name -join ',') -ne $expectedStartupCalls -or
            $patchCalls.Count -ne 1 -or $patchedTarget.Count -ne 1 -or $forbidden.Count -ne 0 -or
            @($install.Body.Instructions | Where-Object { $_.Operand.FullName -eq 'RimWorld.JobDriver_PlaceNoCostFrame' }).Count -ne 1 -or
            (($module.GetTypeReferences().FullName -contains 'RimWorld.JobDriver_ConstructFinishFrame') -ne ($version -eq '1.7')) -or
            $module.AssemblyReferences.Name -notcontains '0Harmony' -or
            $module.GetType('<Module>').Methods.Count -ne 0)
        {
            throw "RimWorld $version payload has an unexpected patch startup surface."
        }

        $debugFlags = 0
        if ($debuggable)
        {
            $blob = $debuggable.GetBlob()
            # Windows PowerShell cannot resolve the .NET 10 DebuggingModes enum.
            # Read the enum constructor's serialized Int32 after the 2-byte prolog.
            if ($blob.Length -ne 8 -or $blob[0] -ne 1 -or $blob[1] -ne 0 -or
                $debuggable.Constructor.Parameters[0].ParameterType.Name -ne 'DebuggingModes')
            {
                throw "Unexpected DebuggableAttribute format in RimWorld $version."
            }
            $debugFlags = [BitConverter]::ToInt32($blob, 2)
        }
        $expectedDescription = if ($version -eq '1.7')
        {
            'Guarded frame continuation and paced construction validation for RimWorld.'
        }
        else
        {
            'Guarded frame continuation with vanilla construction validation for RimWorld.'
        }
        if (($debugFlags -band 0x100) -or $description.ConstructorArguments[0].Value -ne $expectedDescription)
        {
            throw "RimWorld $version payload must be optimized and describe guarded continuation."
        }

        Write-Output "RimWorld $version optimized startup patch audit passed ($expectedFramework)."
    }
    finally
    {
        $module.Dispose()
    }
}
