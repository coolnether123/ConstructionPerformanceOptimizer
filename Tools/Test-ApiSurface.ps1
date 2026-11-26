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

        # The corrected payload may log that it loaded. Any other code path could
        # reintroduce construction changes, even without a Harmony reference.
        $type = @($module.Types | Where-Object Name -ne '<Module>')
        if ($type.Count -ne 1 -or
            $type[0].FullName -ne 'ConstructionPerformanceOptimizer.Bootstrap.ConstructionPerformanceOptimizerStartup' -or
            @($type[0].CustomAttributes | Where-Object {
                $_.AttributeType.FullName -eq 'Verse.StaticConstructorOnStartup'
            }).Count -ne 1 -or
            $type[0].HasNestedTypes -or $type[0].HasFields -or $type[0].Methods.Count -ne 1 -or
            $module.GetType('<Module>').Methods.Count -ne 0 -or
            $module.AssemblyReferences.Name -contains '0Harmony')
        {
            throw "RimWorld $version payload must contain only the vanilla-mode startup logger."
        }

        $startup = $type[0].Methods[0]
        $instructions = @($startup.Body.Instructions | Where-Object { $_.OpCode.Code -ne 'Nop' })
        $opcodes = $instructions.OpCode.Code -join ','
        $logsOnly = ($opcodes -eq 'Ldstr,Call,Ret' -and
                $instructions[1].Operand.FullName -eq 'System.Void Verse.Log::Message(System.String)') -or
            ($opcodes -eq 'Ldstr,Ldc_I4_0,Call,Ret' -and
                $instructions[2].Operand.FullName -eq 'System.Void Verse.Log::Message(System.String,System.Boolean)')
        if ($startup.Name -ne '.cctor' -or $startup.Body.HasExceptionHandlers -or
            !$logsOnly)
        {
            throw "RimWorld $version startup must only write a log message."
        }
    }
    finally
    {
        $module.Dispose()
    }

    Write-Output "RimWorld $version startup audit passed ($expectedFramework, logging only)."
}
