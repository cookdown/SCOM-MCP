# Exercise the Azure upload without an Azure account or network access.
$ErrorActionPreference = 'Stop'
$uploads = [Collections.Generic.List[string]]::new()

function az {
    $global:LASTEXITCODE = 0
    if ($args[1] -eq 'container') {
        if ($access -eq 'unreadable') { $global:LASTEXITCODE = 1; return }
        if ($access -eq 'missing') { return '{"properties":{}}' }
        return (@{ properties = @{ publicAccess = $access } } | ConvertTo-Json)
    }
    if ($args[1] -ne 'blob' -or $args[2] -ne 'upload') { throw "Unexpected Azure command: $args" }
    $name = $args[[array]::IndexOf($args, '--name') + 1]
    $uploads.Add($name)
    if ($name -eq $failOnBlob) { $global:LASTEXITCODE = 1 }
}

$scriptPath = Join-Path $PSScriptRoot '../packaging/Save-PrivateBuild.ps1'
$parameters = @{ Account = 'buildstore'; Container = 'packages'; Prefix = 'v1.0.0/123-1' }
$failOnBlob = ''
foreach ($access in 'blob', 'container', 'missing', 'unreadable') {
    $failure = $null
    try { & $scriptPath @parameters } catch { $failure = $_ }
    if (-not $failure -or $uploads.Count) { throw "Uploaded or succeeded with an unverified destination: $access" }
}

$access = $null
foreach ($candidate in $false, $true) {
    $uploads.Clear()
    & $scriptPath @parameters -IncludeSymbols:$candidate
    $expected = @('cookdown-scom-mcp.mcpb', 'cookdown-scom-mcp.zip')
    if ($candidate) { $expected += 'CookdownCommunity.Scom.Mcp.Adapter.pdb' }
    $expected = ($expected + 'SHA256SUMS.txt') | ForEach-Object { "$($parameters.Prefix)/$_" }
    if (($uploads -join '|') -cne ($expected -join '|')) { throw "Unexpected blob set: $uploads" }
}

$uploads.Clear()
$failOnBlob = "$($parameters.Prefix)/cookdown-scom-mcp.zip"
$failure = $null
try { & $scriptPath @parameters } catch { $failure = $_ }
if (-not $failure -or $uploads[-1] -ne $failOnBlob) { throw 'An interrupted upload must stop before checksums.' }
Write-Output 'Private Blob Storage checks passed.'
