<#
.SYNOPSIS
Uploads verified packages to an existing private Azure container using the release identity.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9]{3,24}$')][string] $Account,
    [Parameter(Mandatory)][ValidatePattern('^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$')][string] $Container,
    [Parameter(Mandatory)][string] $Prefix,
    [string] $ArtifactDirectory = (Join-Path $PSScriptRoot '../artifacts'),
    [switch] $IncludeSymbols
)

$ErrorActionPreference = 'Stop'
$connection = @('--account-name', $Account, '--auth-mode', 'login', '--only-show-errors')
$result = az storage container show @connection --name $Container --output json
if ($LASTEXITCODE -ne 0) { throw "Could not read access settings for container '$Container'." }
$details = $result | ConvertFrom-Json -AsHashtable
if ($null -eq $details.properties -or -not $details.properties.Contains('publicAccess') -or
    $null -ne $details.properties.publicAccess) {
    throw "The build destination must be a private blob container."
}

# Each attempt has its own prefix. Write checksums last so an interrupted upload cannot
# look like a complete download set.
$files = @('cookdown-scom-mcp.mcpb', 'cookdown-scom-mcp.zip')
if ($IncludeSymbols) { $files += 'publish/CookdownCommunity.Scom.Mcp.Adapter.pdb' }
foreach ($file in ($files + 'SHA256SUMS.txt')) {
    $source = Join-Path $ArtifactDirectory $file
    $name = "$Prefix/$([IO.Path]::GetFileName($file))"
    az storage blob upload @connection --container-name $Container --name $name --file $source --overwrite false --output none
    if ($LASTEXITCODE -ne 0) { throw "Could not upload '$name'." }
}
