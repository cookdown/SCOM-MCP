#Requires -Version 7
# Story 027, happy path: the package script writes a zip; a downloaded copy is unblocked and extracted
# to a fresh folder; the bundled setup script runs from there unattended, with no -ExePath; Claude
# Code then calls scom_test_connection on the registered entry and connects as the saved account.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidatePattern('^[a-zA-Z0-9_-]+$')]
    [string] $Profile
)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/PackageCheck.ps1"
$root = $script:StoryRoot

$fixture = Get-Story027Fixture
$run = Start-Story026Run $Profile
$lines = @()
$identityCheck = 'unverified'
$call = $null
$setup = $null
$zipName = $null
$version = $null
$hash = $null
$entries = @()
$cleaned = @()
$scratch = New-ScratchFolder 'happy'
try {
    # 1. Package.
    $package = Invoke-PackageScript @('-SdkPath', $fixture.sdkPath, '-OutputPath', (Join-Path $scratch 'out'))
    $zips = @(Get-ChildItem -LiteralPath (Join-Path $scratch 'out') -File -ErrorAction SilentlyContinue)
    if ($package.ExitCode -ne 0 -or $zips.Count -ne 1 -or $zips[0].Name -notmatch '^cookdown-scom-mcp-(\d+\.\d+\.\d+)\.zip$') {
        throw "The package script did not write one versioned zip (exit $($package.ExitCode), files: $(($zips | ForEach-Object Name) -join ', ')): $(($package.Output | Select-Object -Last 3) -join ' | ')"
    }
    $lines += 'PASS the package script exits 0 and writes one versioned zip'
    $zipName = $zips[0].Name
    $version = $Matches[1]
    $hash = (Get-FileHash -LiteralPath $zips[0].FullName -Algorithm SHA256).Hash
    $folderName = "cookdown-scom-mcp-$version"

    # 2. The zip's entries.
    $entries = @(Get-ZipEntryNames $zips[0].FullName)
    $problems = @()
    $outside = @($entries | Where-Object { -not $_.StartsWith("$folderName/") -or $_.Contains('\') })
    if ($outside.Count -gt 0) { $problems += "entries outside $folderName/: $($outside -join ', ')" }
    $leaves = @($entries | ForEach-Object { $_.Substring($_.IndexOf('/') + 1) })
    if (@($leaves | Where-Object { $_.Contains('/') }).Count -gt 0) { $problems += 'entries in subfolders' }
    $pdb = @($leaves | Where-Object { $_ -like '*.pdb' })
    if ($pdb.Count -gt 0) { $problems += "debug symbols: $($pdb -join ', ')" }
    $sdk = @($leaves | Where-Object { $_ -like 'Microsoft.EnterpriseManagement*' })
    if ($sdk.Count -gt 0) { $problems += "SCOM SDK files: $($sdk -join ', ')" }
    foreach ($required in 'cookdown-scom-mcp.exe', 'cookdown-scom-mcp.exe.config', 'Install-CookdownScomMcp.ps1', 'README.md', 'THIRD-PARTY-NOTICES.txt') {
        if ($leaves -notcontains $required) { $problems += "no $required" }
    }
    $lines += if ($problems.Count -eq 0) { "PASS the zip holds $($entries.Count) entries under $folderName/, with the exe, setup script, README and notices, and no .pdb or SDK file" } else { "FAIL zip contents: $($problems -join '; ')" }

    # 3. A downloaded copy: marked, unblocked, extracted to a fresh folder.
    $download = Join-Path $scratch 'download'
    New-Item -ItemType Directory -Path $download | Out-Null
    $downloaded = Join-Path $download $zipName
    Copy-Item -LiteralPath $zips[0].FullName -Destination $downloaded
    Set-Content -LiteralPath $downloaded -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3"
    $marked = [bool] (Get-Item -LiteralPath $downloaded -Stream Zone.Identifier -ErrorAction SilentlyContinue)
    Unblock-File -LiteralPath $downloaded
    $stillMarked = [bool] (Get-Item -LiteralPath $downloaded -Stream Zone.Identifier -ErrorAction SilentlyContinue)
    $lines += if ($marked -and -not $stillMarked) { 'PASS Unblock-File clears the download mark on the zip' } else { "FAIL unblock: marked $marked, still marked $stillMarked" }
    $install = Join-Path $scratch 'install'
    Expand-Archive -LiteralPath $downloaded -DestinationPath $install
    $folder = Join-Path $install $folderName
    $extractedExe = Join-Path $folder 'cookdown-scom-mcp.exe'
    $exeVersion = ((Get-Item -LiteralPath $extractedExe).VersionInfo.ProductVersion -split '\+', 2)[0]
    $lines += if ($exeVersion -eq $version) { "PASS the zip name's version equals the exe's product version ($version)" } else { "FAIL version: zip $version, exe $exeVersion" }

    # 4. The bundled setup script, unattended, with no -ExePath.
    $script:SetupScript = Join-Path $folder 'Install-CookdownScomMcp.ps1'
    $setup = Invoke-SetupScript @{
        ManagementServer = $run.Server
        Credential       = $run.Credential
        SdkPath          = $fixture.sdkPath
        Client           = 'Code'
        Name             = $run.Name
        CredentialTarget = $run.Name
    }
    $lines += if ($setup.ExitCode -eq 0) { 'PASS the bundled setup script exits 0' } else { "FAIL setup exits 0: exit $($setup.ExitCode): $(($setup.Output | Select-Object -Last 3) -join ' | ')" }

    $entry = Get-ClaudeUserEntry $run.Name
    if ($null -eq $entry) {
        $lines += 'FAIL registered entry: no user-scope entry in .claude.json'
    } else {
        $problems = @()
        $envBlock = if ($entry.Contains('env')) { $entry.env } else { @{} }
        if ([IO.Path]::GetFullPath($entry.command) -ine [IO.Path]::GetFullPath($extractedExe)) { $problems += "command is '$($entry.command)', not the extracted exe" }
        foreach ($name in 'SCOM_USERNAME', 'SCOM_PASSWORD') { if ($envBlock.Contains($name)) { $problems += "env holds $name" } }
        $lines += if ($problems.Count -eq 0) { 'PASS the registered command is the extracted exe, with no credential variables' } else { "FAIL registered entry: $($problems -join ', ')" }

        # 5. One client call through the registered entry.
        $call = Invoke-RegisteredEntryCall $run $entry 'Call the scom_test_connection tool once, then report its result.'
        $summary = $call.Summary
        if ($call.HarnessExitCode -ne 0) {
            $lines += "FAIL harness: $($summary.failure)"
        } else {
            $lines += if ($summary.toolCalls -eq 1) { 'PASS exactly 1 call' } else { "FAIL exactly 1 call: toolCalls is $($summary.toolCalls)" }
            $results = if ($null -eq $summary.results) { @() } else { @($summary.results) }
            $r = if ($results.Count -ge 1) { $results[0] } else { $null }
            if ($null -eq $r) {
                $lines += 'FAIL connected as the saved account: no structured result'
            } else {
                $problems = @()
                $isConnected = Get-ResultField $r 'isConnected'
                $group = Get-ResultField $r 'managementGroup'
                $identity = Get-ResultField $r 'identity'
                if (-not ($isConnected -is [bool] -and $isConnected)) { $problems += 'isConnected is not JSON true' }
                if (-not ($group -is [string] -and $group -eq $fixture.managementGroup)) { $problems += "managementGroup '$group' is not '$($fixture.managementGroup)'" }
                if (-not ($identity -is [string])) {
                    $problems += 'identity is missing or not a string'
                } else {
                    if ($identity -ine $run.AccountB) { $problems += "identity '$identity' is not $($run.AccountB)" }
                    if ($identity -ieq $run.AccountA) { $problems += 'identity is the Windows account running the check' }
                    $identityCheck = if ($identity -ceq $run.StoredUserName) { 'unverified' } else { 'verified' }
                }
                $lines += if ($problems.Count -eq 0) { 'PASS connected as the saved account' } else { "FAIL connected as the saved account: $($problems -join ', ')" }
            }
            $lines += if ($summary.mcpErrors -eq 0) { 'PASS no MCP errors' } else { "FAIL no MCP errors: mcpErrors is $($summary.mcpErrors)" }
        }
    }
    $lines += if (($setup.Output -join "`n").Contains($run.Password)) { 'FAIL password appears in the setup output' } else { 'PASS password absent from the setup output' }

    # 6. -Remove from the extracted folder, then delete it.
    $removal = Invoke-SetupScript @{ Remove = $true; Name = $run.Name; CredentialTarget = $run.Name; Client = 'Code' }
    $problems = @()
    if ($removal.ExitCode -ne 0) { $problems += "exit $($removal.ExitCode)" }
    if ([Story026.Vault]::Exists($run.Name)) { $problems += 'the Credential Manager entry remains' }
    if ($null -ne (Get-ClaudeUserEntry $run.Name) -or (Test-ClaudeRegistration $run.Name)) { $problems += 'the Claude Code entry remains' }
    Remove-Item -LiteralPath $install -Recurse -Force
    if (Test-Path -LiteralPath $install) { $problems += 'the extracted folder could not be deleted' }
    $lines += if ($problems.Count -eq 0) { 'PASS -Remove leaves no entry or registration, and the extracted folder is deleted' } else { "FAIL -Remove: $($problems -join ', ')" }
} catch {
    $lines += "FAIL $($_.Exception.Message)"
} finally {
    $cleaned = Complete-Story026Run $run
    Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
}
if ($cleaned.Count -gt 0) { $lines += "FAIL cleanup was needed after the run: $($cleaned -join ', ')" }
$lines += "INFO identity check $identityCheck (stored '$($run.StoredUserName)')"

if ($null -ne $call) { $call.Summary | ConvertTo-Json -Depth 20 }
$lines

if ($lines -match '^FAIL ') { exit 1 }

$checkLine = @($setup.Output | Where-Object { $_ -match '^\s*Check:' }) | Select-Object -First 1
& "$root/tests/Save-McpTestResult.ps1" -Summary $call.Summary -ProfilePath $run.Profile.Path `
    -ResultPath "$root/specs/027-package-script/tests/results/test-package-happy.json" `
    -Test test-package-happy -Assertions $lines -Notes @{
        windowsAccount = $run.AccountA
        entryName      = $run.Name
        entryTarget    = $run.Name
        storedUserName = $run.StoredUserName
        identityCheck  = $identityCheck
        zipName        = $zipName
        version        = $version
        zipSha256      = $hash
        zipEntries     = $entries
        setupSelfCheck = if ($checkLine) { $checkLine.Trim() } else { $null }
        shell          = "PowerShell $($PSVersionTable.PSVersion)"
    }
exit $LASTEXITCODE
