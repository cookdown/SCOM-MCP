#Requires -Version 7
<#
.SYNOPSIS
Redacts secrets from a harness run summary, checks it for the profile's secrets, and writes the committed result.

.DESCRIPTION
Called by a story test script only after every assertion holds. The labs are isolated and use
generic names, so server, group, account, alert and other lab values are kept as they are
(constitution, "Redaction"). Only values that look like a password or secret key are replaced
with <redacted>: any property whose name looks like a secret, and any "password=..." style
pair inside a string. It then searches the final JSON text for the profile's secret values
(env variables and args whose names look like a secret). If one is found it writes nothing,
names the field (never the value) on stderr and exits 1. Otherwise it writes the result to
-ResultPath and exits 0.
#>
param(
    [Parameter(Mandatory)] [object] $Summary,
    [Parameter(Mandatory)] [string] $ProfilePath,
    [Parameter(Mandatory)] [string] $ResultPath,
    [Parameter(Mandatory)] [string] $Test,
    [Parameter(Mandatory)] [AllowEmptyCollection()] [string[]] $Assertions,
    [Parameter(Mandatory)] [hashtable] $Notes
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# A name that looks like it holds a secret. Deliberately not plain "key", which the summary uses
# for the server key.
$secretWords = 'password|passwd|pwd|secret|token|api[-_]?key|access[-_]?key|private[-_]?key|credential'
$secretName = "(?i)($secretWords)"
# A "name=value" or "name: value" pair inside free text whose name looks like a secret.
$secretPair = "(?i)(?<![a-z])($secretWords)\s*[=:]\s*(""[^""]*""|'[^']*'|[^\s;,""']+)"

function Hide-Secrets([object] $Node) {
    if ($null -eq $Node) { return }
    if ($Node -is [System.Collections.IList]) {
        for ($i = 0; $i -lt $Node.Count; $i++) {
            if ($Node[$i] -is [string]) { $Node[$i] = $Node[$i] -replace $secretPair, '$1=<redacted>' }
            else { Hide-Secrets $Node[$i] }
        }
        return
    }
    if ($Node -isnot [System.Management.Automation.PSCustomObject]) { return }
    foreach ($property in $Node.PSObject.Properties) {
        if ($property.Name -match $secretName) {
            $property.Value = '<redacted>'
        }
        elseif ($property.Value -is [string]) {
            $property.Value = $property.Value -replace $secretPair, '$1=<redacted>'
        }
        else {
            Hide-Secrets $property.Value
        }
    }
}

$result = [ordered]@{
    test       = $Test
    passedAt   = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
    summary    = $Summary
    assertions = $Assertions
    notes      = $Notes
}
# Redact a deep copy of the complete result, including notes, so caller data stays intact.
$result = $result | ConvertTo-Json -Depth 20 | ConvertFrom-Json -Depth 20
Hide-Secrets $result
$json = $result | ConvertTo-Json -Depth 20

# Leak check: collect the profile's secret values as plain strings, each with the field it came from.
$servers = (Get-Content -LiteralPath $ProfilePath -Raw | ConvertFrom-Json -AsHashtable)['mcpServers']
if ($null -eq $servers -or $servers.Count -ne 1) {
    [Console]::Error.WriteLine('Leak check failed: the profile does not name exactly one server')
    exit 1
}
$server = @($servers.Values)[0]

$candidates = [System.Collections.Generic.List[object]]::new()
if ($server.ContainsKey('args') -and $null -ne $server['args']) {
    $argList = @($server['args'])
    for ($i = 0; $i -lt $argList.Count; $i++) {
        $value = [string]$argList[$i]
        $eq = $value.IndexOf('=')
        if ($eq -lt 0 -or $value.Substring(0, $eq) -notmatch $secretName) { continue }
        $candidates.Add(@{ Field = "args[$i]"; Value = $value.Substring($eq + 1) })
    }
}
if ($server.ContainsKey('env') -and $null -ne $server['env']) {
    foreach ($name in $server['env'].Keys) {
        if ($name -notmatch $secretName) { continue }
        $candidates.Add(@{ Field = "env:$name"; Value = [string]$server['env'][$name] })
    }
}

foreach ($candidate in $candidates) {
    $value = $candidate.Value
    if ($value.Length -lt 4) { continue }
    # Also look for the value as JSON writes it, since \ and " are escaped in the text.
    $escaped = ($value | ConvertTo-Json -Compress)
    $escaped = $escaped.Substring(1, $escaped.Length - 2)
    if ($json.IndexOf($value, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
        $json.IndexOf($escaped, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        [Console]::Error.WriteLine("Leak check failed: a secret from $($candidate.Field) would be committed")
        exit 1
    }
}

$folder = Split-Path -Parent $ResultPath
if ($folder -and -not (Test-Path -LiteralPath $folder)) {
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
}
Set-Content -LiteralPath $ResultPath -Value $json -Encoding utf8NoBOM
exit 0
