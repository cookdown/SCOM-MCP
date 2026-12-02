#Requires -Version 7
# Shared helper for story 027's checks. It reuses story 026's tested setup-script helper, which
# checks the accounts and the absent names, clears environment credentials, makes the
# registered-entry call and cleans up, with this story's own names (plan, Complexity Tracking).

Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot '../../026-setup-script/tests/SetupScriptCheck.ps1')
$script:StoryName = 'cookdown-scom-mcp-story027'
$script:PackageScript = Join-Path $script:StoryRoot 'tools/package/New-CookdownScomMcpPackage.ps1'

# The SDK copy and lab values, from the checkout's ignored record (tests/fixtures/README.md#package-script).
function Get-Story027Fixture {
    $path = Join-Path $script:StoryRoot 'tests/fixtures/local/package-script.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'BLOCKED: the fixture record tests/fixtures/local/package-script.json is missing.' }
    $fixture = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
    if (-not (Test-Path -LiteralPath (Join-Path $fixture.sdkPath 'Microsoft.EnterpriseManagement.Core.dll') -PathType Leaf)) {
        throw "BLOCKED: the SDK fixture folder '$($fixture.sdkPath)' is missing or incomplete."
    }
    $fixture
}

# Runs the package script in a child PowerShell, because it ends with exit. Returns its exit code and output.
function Invoke-PackageScript([string[]] $Arguments) {
    $output = & (Get-Process -Id $PID).Path -NoProfile -File $script:PackageScript @Arguments 2>&1 | ForEach-Object { "$_" }
    [pscustomobject]@{ ExitCode = $LASTEXITCODE; Output = @($output) }
}

function Get-ZipEntryNames([string] $Path) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($Path)
    try { @($archive.Entries | ForEach-Object { $_.FullName }) } finally { $archive.Dispose() }
}

function New-ScratchFolder([string] $Label) {
    $path = Join-Path ([IO.Path]::GetTempPath()) "story027-$Label-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    New-Item -ItemType Directory -Path $path | Out-Null
    $path
}
