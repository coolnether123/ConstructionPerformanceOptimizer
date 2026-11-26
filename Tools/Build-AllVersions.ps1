param([string[]]$Versions)

$ErrorActionPreference = 'Stop'
$manifest = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'CascadeManifest.json') | ConvertFrom-Json
if (!$Versions)
{
    $Versions = @($manifest.supportVersions + $manifest.sourceVersion + $manifest.candidateVersions |
        Sort-Object { [version]$_ })
}

foreach ($version in $Versions)
{
    & (Join-Path $PSScriptRoot 'Build.ps1') -Version $version
}
Write-Output "Build and offline startup audit passed for $($Versions.Count) versions."
