#Requires -Version 7
# Synthetic regression checks for the committed-result writer. No lab is required.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$folder = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString())
$null = New-Item -ItemType Directory -Path $folder
$profilePath = Join-Path $folder 'profile.json'
$resultPath = Join-Path $folder 'result.json'
$helperPath = Join-Path $PSScriptRoot 'Save-McpTestResult.ps1'

try {
    foreach ($password in @('synthetic-value=', 'synthetic=value==')) {
        @{ mcpServers = @{ scom = @{ args = @("--Scom:Password=$password") } } } |
            ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $profilePath
        Set-Content -LiteralPath $resultPath -Value 'previous passing result'
        $before = Get-Content -LiteralPath $resultPath -Raw
        & $helperPath -Summary ([pscustomobject]@{ error = $password }) `
            -ProfilePath $profilePath -ResultPath $resultPath -Test synthetic `
            -Assertions @('PASS synthetic') -Notes @{}
        if ($LASTEXITCODE -ne 1 -or (Get-Content -LiteralPath $resultPath -Raw) -cne $before) {
            throw 'A credential containing equals must block the write and preserve the previous result'
        }
    }
    'PASS credential arguments preserve embedded and trailing equals'

    @{ mcpServers = @{ scom = @{ args = @() } } } |
        ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $profilePath
    $summary = [pscustomobject]@{
        profile = 'synthetic-lab'
        server = @{ key = 'scom' }
        apiToken = 829174
        password = @('synthetic-array-secret')
        credentials = @{ value = 'synthetic-object-secret' }
        results = @(@{ identity = 'LAB\reader'; count = 7; detail = 'password=synthetic-text-secret' })
    }
    $notes = @{
        clientSecret = 'synthetic-note-secret'
        nested = @(@{ accessKey = 123456; text = 'token=synthetic-nested-secret' })
        count = 2
    }
    $assertions = @('PASS token=synthetic-assertion-secret')
    & $helperPath -Summary $summary -ProfilePath $profilePath -ResultPath $resultPath `
        -Test synthetic -Assertions $assertions -Notes $notes
    if ($LASTEXITCODE -ne 0) { throw 'Redacted result should save successfully' }
    $saved = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
    foreach ($value in @($saved.summary.apiToken, $saved.summary.password,
            $saved.summary.credentials, $saved.notes.clientSecret, $saved.notes.nested[0].accessKey)) {
        if ($value -cne '<redacted>') { throw 'Every secret-named field must be redacted regardless of value type' }
    }
    if ($saved.summary.results[0].detail -cne 'password=<redacted>' -or
        $saved.notes.nested[0].text -cne 'token=<redacted>' -or
        $saved.assertions[0] -cne 'PASS token=<redacted>') {
        throw 'Secret pairs must be redacted throughout the saved result'
    }
    if ($saved.summary.profile -cne 'synthetic-lab' -or $saved.summary.server.key -cne 'scom' -or
        $saved.summary.results[0].identity -cne 'LAB\reader' -or
        $saved.summary.results[0].count -ne 7 -or $saved.notes.count -ne 2) {
        throw 'Lab names and ordinary values must be preserved'
    }
    if ($summary.apiToken -ne 829174 -or $notes.clientSecret -cne 'synthetic-note-secret' -or
        $assertions[0] -cne 'PASS token=synthetic-assertion-secret') {
        throw 'Redaction must preserve caller data'
    }
    'PASS complete result redaction preserves lab values and caller data'
} finally {
    foreach ($path in @($profilePath, $resultPath)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    Remove-Item -LiteralPath $folder
}
