param(
    [Parameter(Mandatory = $true)][string]$OutputRoot
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$OutputRoot = [IO.Path]::GetFullPath($OutputRoot)
if (Test-Path -LiteralPath $OutputRoot)
{
    throw "Release output already exists: $OutputRoot"
}

$manifest = Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'CascadeManifest.json') | ConvertFrom-Json
$versions = @($manifest.supportVersions + $manifest.sourceVersion + $manifest.candidateVersions |
    Sort-Object { [version]$_ })
& (Join-Path $PSScriptRoot 'Validate-Package.ps1') -PackageRoot $projectRoot

$packageName = 'ConstructionPerformanceOptimizer'
$packageRoot = Join-Path $OutputRoot $packageName
$archiveName = 'ConstructionPerformanceOptimizer-1.1.0-r4.zip'
$archivePath = Join-Path $OutputRoot $archiveName
$files = @('About/About.xml', 'About/Preview.png', 'About/PublishedFileId.txt', 'LICENSE', 'LoadFolders.xml')
$textFiles = @('About/About.xml', 'About/PublishedFileId.txt', 'LICENSE', 'LoadFolders.xml')
foreach ($version in $versions)
{
    $files += "$version/Assemblies/Construction Performance Optimizer.dll"
    if ($version -in @('1.5', '1.6'))
    {
        $files += "$version/Assemblies/0MultiplayerAPI.dll"
    }
}

New-Item -ItemType Directory -Path $packageRoot | Out-Null
$checksums = foreach ($file in $files)
{
    $destination = Join-Path $packageRoot $file
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $destination) | Out-Null
    $sourcePath = Join-Path $projectRoot $file
    if ($file -in $textFiles)
    {
        # Git can check out text with CRLF. Use the same bytes in every archive.
        $contents = [IO.File]::ReadAllText($sourcePath).Replace("`r`n", "`n")
        [IO.File]::WriteAllText($destination, $contents)
    }
    else
    {
        Copy-Item -LiteralPath $sourcePath -Destination $destination
    }
    "$((Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash)  $file"
}
& (Join-Path $PSScriptRoot 'Validate-Package.ps1') -PackageRoot $packageRoot -Distribution
Set-Content -LiteralPath (Join-Path $packageRoot 'SHA256SUMS') -Encoding ascii -Value $checksums
Copy-Item -LiteralPath (Join-Path $projectRoot 'CHANGELOG.md') -Destination $OutputRoot

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::Open($archivePath, [IO.Compression.ZipArchiveMode]::Create)
try
{
    foreach ($file in $files + 'SHA256SUMS')
    {
        $entry = $archive.CreateEntry("$packageName/$file", [IO.Compression.CompressionLevel]::Optimal)
        # Stable timestamps keep identical inputs byte-for-byte reproducible.
        $entry.LastWriteTime = [DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
        $archiveStream = $entry.Open()
        try
        {
            $source = [IO.File]::OpenRead((Join-Path $packageRoot $file))
            try
            {
                $source.CopyTo($archiveStream)
            }
            finally
            {
                $source.Dispose()
            }
        }
        finally
        {
            $archiveStream.Dispose()
        }
    }
}
finally
{
    $archive.Dispose()
}

$archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
$sha256 = [Security.Cryptography.SHA256]::Create()
try
{
    foreach ($file in $files + 'SHA256SUMS')
    {
        $entry = $archive.GetEntry("$packageName/$file")
        $stream = $entry.Open()
        try
        {
            $actual = [BitConverter]::ToString($sha256.ComputeHash($stream)).Replace('-', '')
        }
        finally
        {
            $stream.Dispose()
        }
        $expected = (Get-FileHash -LiteralPath (Join-Path $packageRoot $file) -Algorithm SHA256).Hash
        if ($actual -ne $expected)
        {
            throw "Archive checksum mismatch: $file"
        }
    }
}
finally
{
    $sha256.Dispose()
    $archive.Dispose()
}

$hash = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash
Set-Content -LiteralPath "$archivePath.sha256" -Encoding ascii -Value "$hash  $archiveName"
Write-Output "Archive verified with $($files.Count) payload files and SHA256SUMS."
Write-Output "$hash  $archivePath"
