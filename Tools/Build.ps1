param(
    [ValidateSet('1.0', '1.1', '1.2', '1.3', '1.4', '1.5', '1.6', '1.7')]
    [string]$Version = '1.6'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot

dotnet build (Join-Path $projectRoot 'Source\ConstructionPerformanceOptimizer.csproj') -c $Version -v quiet -p:NuGetAudit=false --nologo
if ($LASTEXITCODE -ne 0)
{
    throw "RimWorld $Version build failed with exit code $LASTEXITCODE."
}

& (Join-Path $PSScriptRoot 'Test-ApiSurface.ps1') -Versions $Version
