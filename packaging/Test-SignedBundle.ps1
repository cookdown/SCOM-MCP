<#
.SYNOPSIS
Verifies the release checksums, signed executable and packaged host modes in both archives.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Version,
    [string] $ArtifactDirectory = (Join-Path $PSScriptRoot '../artifacts')
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$names = @('cookdown-scom-mcp.mcpb', 'cookdown-scom-mcp.zip')
$checksums = @{}
foreach ($line in Get-Content -LiteralPath (Join-Path $ArtifactDirectory 'SHA256SUMS.txt')) {
    if ($line -notmatch '^([0-9a-f]{64})  (cookdown-scom-mcp\.(?:zip|mcpb))$') {
        throw 'Invalid release checksum entry.'
    }
    $checksums.Add($Matches[2], $Matches[1])
}
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd([IO.Path]::DirectorySeparatorChar)
$extractRoot = Join-Path $tempRoot ('scom-verify-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($extractRoot)
try {
    $binaryHash = $null
    foreach ($name in $names) {
        $archive = (Resolve-Path -LiteralPath (Join-Path $ArtifactDirectory $name)).Path
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $checksums[$name]) {
            throw "Checksum mismatch for $name."
        }
        $directory = Join-Path $extractRoot ([IO.Path]::GetExtension($name).Substring(1))
        [IO.Compression.ZipFile]::ExtractToDirectory($archive, $directory)
        $payload = $directory
        if ($name.EndsWith('.mcpb')) {
            $manifest = Get-Content -Raw -LiteralPath (Join-Path $directory 'manifest.json') | ConvertFrom-Json
            if ($manifest.version -cne $Version -or $manifest.server.entry_point -cne 'server/cookdown-scom-mcp.exe') {
                throw 'The MCPB version or entry point differs from the release contract.'
            }
            $payload = Join-Path $directory 'server'
        }
        if (Get-ChildItem -LiteralPath $directory -Recurse -File -Filter 'Microsoft.EnterpriseManagement*.dll') {
            throw "SCOM SDK binaries found in $name."
        }
        foreach ($required in 'LICENSE','THIRD-PARTY-NOTICES.txt','Install-CookdownScomMcp.ps1') {
            if (-not (Test-Path -LiteralPath (Join-Path $payload $required) -PathType Leaf)) { throw "$name lacks $required." }
        }
        $exe = Join-Path $payload 'cookdown-scom-mcp.exe'
        $signature = Get-AuthenticodeSignature -LiteralPath $exe
        if ($signature.Status -ne 'Valid' -or -not $signature.TimeStamperCertificate) {
            throw "Invalid or untimestamped Authenticode signature in $name."
        }
        $publisher = $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
        if ($publisher -ne 'Squared Up Ltd') { throw "Unexpected Authenticode publisher in $name." }
        $hash = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
        if ($binaryHash -and $binaryHash -ne $hash) { throw 'Packaged executables differ.' }
        $binaryHash = $hash
        & (Join-Path $repo 'tests/Test-HostModes.ps1') -HostExecutable $exe
        if (-not $?) { throw "Packaged host checks failed for $name." }
        Write-Output "$name verified. Publisher $publisher. Executable SHA-256 $hash."
    }
}
finally {
    $absolute = [IO.Path]::GetFullPath($extractRoot)
    if ([IO.Path]::GetDirectoryName($absolute) -eq $tempRoot -and [IO.Path]::GetFileName($absolute) -match '^scom-verify-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $absolute -Recurse -Force
    }
}
