#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $Zip,
    [Parameter(Mandatory)][string] $Mcpb,
    [Parameter(Mandatory)][string] $McpbResolverModule,
    [string] $SdkPath = $env:SCOM_SDK_PATH
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$candidateZip = (Resolve-Path -LiteralPath $Zip).Path
$candidateMcpb = (Resolve-Path -LiteralPath $Mcpb).Path
$resolver = (Resolve-Path -LiteralPath $McpbResolverModule).Path
$sdk = (Resolve-Path -LiteralPath $SdkPath).Path
$outputDirectory = Join-Path $PSScriptRoot '.out'
$testDirectory = Join-Path $outputDirectory ('release-client-' + [guid]::NewGuid().ToString('N'))
$clientHome = Join-Path $testDirectory 'isolated user'
$roamingAppData = Join-Path $testDirectory 'roaming'
$localAppData = Join-Path $testDirectory 'local'
$programData = Join-Path $testDirectory 'program'
$bin = Join-Path $testDirectory 'bin'
$desktopDirectory = Join-Path $roamingAppData 'Claude'
$codeConfig = Join-Path $clientHome '.claude.json'
$desktopConfig = Join-Path $desktopDirectory 'claude_desktop_config.json'
$mockVault = Join-Path $clientHome 'mock-vault-user.txt'
$target = 'scom-test-' + [guid]::NewGuid().ToString('N')
$shell = (Get-Process -Id $PID).Path
$fixtures = Join-Path $PSScriptRoot 'fixtures/setup'

function Assert-That([bool] $Condition, [string] $Message) {
    if (-not $Condition) { throw $Message }
}

function Invoke-IsolatedProcess([string] $FilePath, [string[]] $CommandArguments, [hashtable] $TestEnvironment = @{}) {
    $start = [Diagnostics.ProcessStartInfo]::new($FilePath)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.WorkingDirectory = $testDirectory
    foreach ($name in $TestEnvironment.Keys) { $start.Environment[$name] = [string] $TestEnvironment[$name] }
    foreach ($argument in $CommandArguments) { [void] $start.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit(45000)) {
            $process.Kill($true)
            throw 'The isolated process timed out.'
        }
        @{ exitCode = $process.ExitCode; text = $stdout.GetAwaiter().GetResult() + $stderr.GetAwaiter().GetResult() }
    } finally { $process.Dispose() }
}

function Read-Registration([string] $Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        return (Get-Content -Raw -LiteralPath $Path | ConvertFrom-Json -AsHashtable).mcpServers[$target]
    }
    return $null
}

function Assert-Catalogue($Registration, [bool] $Writes, [bool] $WarehouseOff) {
    $launch = [Diagnostics.ProcessStartInfo]::new([IO.Path]::GetFullPath($Registration.command))
    $launch.UseShellExecute = $false
    $launch.CreateNoWindow = $true
    foreach ($option in $Registration.args) { [void] $launch.ArgumentList.Add($option) }
    foreach ($name in 'SCOM_DISABLE_DATA_WAREHOUSE', 'SCOM_Scom__ManagementServer', 'SCOM_PASSWORD', 'SCOM_CREDENTIAL_TARGET') {
        [void] $launch.Environment.Remove($name)
    }
    foreach ($key in $Registration.env.Keys) { $launch.Environment[$key] = [string] $Registration.env[$key] }
    # A partial synthetic pair blocks any accidental attempt to connect before a vault read.
    $launch.Environment['SCOM_USERNAME'] = 'TEST\offline'
    $catalogue = & (Join-Path $PSScriptRoot 'Invoke-McpStdio.ps1') -Profile offline -LocalLauncher $launch -ListTools |
        Out-String | ConvertFrom-Json -AsHashtable
    $names = @($catalogue.tools.name)
    Assert-That ('scom_test_connection' -cin $names -and 'scom_get_performance_data' -cin $names -and
        ('scom_update_alert' -cin $names) -eq $Writes -and ('scom_execute_action' -cin $names) -eq $Writes -and
        ('scom_get_performance_series' -cin $names) -ne $WarehouseOff) 'The packaged launch resolved to the wrong tool catalogue.'
}

function Invoke-Installer([hashtable] $Overrides = @{}) {
    $envForInstaller = $isolatedEnvironment.Clone()
    foreach ($name in $Overrides.Keys) { $envForInstaller[$name] = $Overrides[$name] }
    Invoke-IsolatedProcess $shell @('-NoProfile', '-NonInteractive', '-File', (Join-Path $fixtures 'Invoke-IsolatedInstaller.ps1')) $envForInstaller
}

try {
    [void] (New-Item -ItemType Directory -Force -Path $clientHome, $desktopDirectory, $localAppData, $programData, $bin)
    $zipFolder = Join-Path $testDirectory 'zip install'
    $bundleFolder = Join-Path $testDirectory 'mcpb install'
    [IO.Compression.ZipFile]::ExtractToDirectory($candidateZip, $zipFolder)
    [IO.Compression.ZipFile]::ExtractToDirectory($candidateMcpb, $bundleFolder)
    $exe = Join-Path $zipFolder 'cookdown-scom-mcp.exe'
    $installer = Join-Path $zipFolder 'Install-CookdownScomMcp.ps1'
    foreach ($name in 'cookdown-scom-mcp.exe', 'cookdown-scom-mcp.exe.config', 'Install-CookdownScomMcp.ps1', 'THIRD-PARTY-NOTICES.txt', 'LICENSE', 'README.md') {
        Assert-That (Test-Path -LiteralPath (Join-Path $zipFolder $name) -PathType Leaf) "ZIP payload is missing $name at the archive root."
        Assert-That (Test-Path -LiteralPath (Join-Path $bundleFolder "server/$name") -PathType Leaf) "MCPB payload is missing server/$name."
    }
    foreach ($root in $zipFolder, $bundleFolder) {
        Assert-That (-not (Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.Extension -eq '.pdb' -or $_.Name -like 'Microsoft.EnterpriseManagement*.dll' })) 'A candidate archive contains a debug symbol or SDK binary.'
    }
    $exeHash = (Get-FileHash -LiteralPath $exe).Hash
    Assert-That ($exeHash -ceq (Get-FileHash -LiteralPath (Join-Path $bundleFolder 'server/cookdown-scom-mcp.exe')).Hash) 'The two packaged executables have different hashes.'
    Write-Output "Passed ZIP/MCPB layout and matching executable SHA-256 $exeHash."

    $stub = Join-Path $bin 'claude.exe'
    $compiler = Join-Path $env:SystemRoot 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
    $built = Invoke-IsolatedProcess $compiler @('/nologo', '/target:exe', "/out:$stub", '/reference:System.Web.Extensions.dll', (Join-Path $fixtures 'ClaudeCodeStub.cs'))
    Assert-That ($built.exitCode -eq 0 -and (Test-Path -LiteralPath $stub -PathType Leaf)) "Could not compile the isolated CLI fixture. $($built.text)"
    $isolatedEnvironment = @{
        USERPROFILE = $clientHome; APPDATA = $roamingAppData; LOCALAPPDATA = $localAppData; ProgramData = $programData
        PATH = $bin + [IO.Path]::PathSeparator + $env:PATH
        SCOM_SETUP_TEST_CLIENT_HOME = $clientHome; SCOM_SETUP_TEST_STUB = $stub; SCOM_SETUP_TEST_TARGET = $target
        SCOM_SETUP_TEST_INSTALLER = $installer; SCOM_SETUP_TEST_SDK = $sdk; SCOM_SETUP_TEST_USERNAME = 'TEST\original'
        SCOM_SETUP_TEST_WRITES = 'true'; SCOM_SETUP_TEST_WAREHOUSE_OFF = 'true'; SCOM_SETUP_TEST_REMOVE = 'false'; SCOM_SETUP_TEST_FAIL_COMMAND = ''
    }

    foreach ($writes in $false, $true) {
        foreach ($warehouseOff in $false, $true) {
            $registered = Invoke-Installer @{ SCOM_SETUP_TEST_WRITES = $writes; SCOM_SETUP_TEST_WAREHOUSE_OFF = $warehouseOff }
            Assert-That ($registered.exitCode -eq 0) "Isolated ZIP installation failed. $($registered.text)"
            $expectedArgs = @($(if ($warehouseOff) { '--disable-data-warehouse' }), $(if ($writes) { '--enable-writes' })) -ne $null
            foreach ($path in $codeConfig, $desktopConfig) {
                $entry = Read-Registration $path
                Assert-That ($entry.command -ieq $exe -and ($entry.args -join ',') -ceq ($expectedArgs -join ',') -and
                    $entry.env.SCOM_CREDENTIAL_TARGET -ceq $target -and $entry.env.SCOM_SDK_PATH -ieq $sdk -and
                    -not ($entry.env.Contains('SCOM_USERNAME') -or $entry.env.Contains('SCOM_PASSWORD'))) 'Installer did not preserve the command, args or safe identity setup.'
                Assert-Catalogue $entry $writes $warehouseOff
            }
        }
    }
    Assert-That ((Get-Content -Raw -LiteralPath $mockVault) -ceq 'TEST\original') 'The isolated credential target was not saved.'
    Assert-That ([bool](Get-ChildItem -LiteralPath $desktopDirectory -Filter '*.bak' -File)) 'Updating the isolated Desktop config did not retain a backup.'
    Write-Output 'Passed clean ZIP registration, replacement, exact arguments and tool discovery for all four modes in both isolated client files.'

    $previousFolder = Join-Path $testDirectory 'previous install'
    [IO.Compression.ZipFile]::ExtractToDirectory($candidateZip, $previousFolder)
    $previous = @{ type = 'stdio'; command = (Join-Path $previousFolder 'cookdown-scom-mcp.exe')
        args = @('--disable-data-warehouse', '--enable-writes', '--Scom:ManagementServer=127.0.0.1')
        env = @{ SCOM_CREDENTIAL_TARGET = $target; SCOM_RAW_RETENTION = '10.00:00:00'; SCOM_SDK_PATH = $sdk } }
    @{ mcpServers = @{ $target = $previous; 'unrelated' = @{ command = 'unrelated-example' } } } |
        ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $codeConfig
    $desktopBefore = (Get-FileHash -LiteralPath $desktopConfig).Hash
    $failed = Invoke-Installer @{ SCOM_SETUP_TEST_FAIL_COMMAND = $exe; SCOM_SETUP_TEST_USERNAME = 'TEST\replacement'; SCOM_SETUP_TEST_WRITES = 'false' }
    Assert-That ($failed.exitCode -ne 0 -and $failed.text -match 'previous .+ entry was restored') 'Expected a failed registration and successful rollback.'
    $restored = Read-Registration $codeConfig
    Assert-That ($restored.command -ceq $previous.command -and ($restored.args -join ',') -ceq ($previous.args -join ',') -and
        $restored.env.Count -eq $previous.env.Count) 'Rollback changed the prior executable, arguments or environment.'
    foreach ($key in $previous.env.Keys) {
        Assert-That ($restored.env[$key] -ceq $previous.env[$key]) 'Rollback changed a prior environment value.'
    }
    Assert-That ((Get-FileHash -LiteralPath $desktopConfig).Hash -ceq $desktopBefore -and
        (Get-Content -Raw -LiteralPath $mockVault) -ceq 'TEST\original' -and
        (Get-Content -Raw -LiteralPath $codeConfig | ConvertFrom-Json -AsHashtable).mcpServers.unrelated.command -ceq 'unrelated-example') 'Failed registration changed Desktop, the mock vault, or an unrelated Code entry.'
    Assert-Catalogue $restored $true $true
    Write-Output 'Passed forced Code rollback, prior argument preservation and rediscovery, with Desktop, unrelated config and credential left intact.'

    $desktopBackup = Get-ChildItem -LiteralPath $desktopDirectory -Filter '*.bak' -File | Where-Object {
        $saved = Read-Registration $_.FullName
        $saved -and @($saved.args).Count -eq 0
    } | Select-Object -First 1
    Assert-That ($null -ne $desktopBackup) 'The earlier Desktop configuration was unavailable for restore.'
    Copy-Item -LiteralPath $desktopBackup.FullName -Destination $desktopConfig -Force
    Assert-Catalogue (Read-Registration $desktopConfig) $false $false
    $desktopBefore = (Get-FileHash -LiteralPath $desktopConfig).Hash
    Write-Output 'Passed manual restore of the isolated Desktop backup and rediscovery of its previous default mode.'

    $brokenSdk = Join-Path $testDirectory 'sdk missing runtime'
    [void] (New-Item -ItemType Directory -Path $brokenSdk)
    foreach ($name in 'Microsoft.EnterpriseManagement.Core.dll', 'Microsoft.EnterpriseManagement.OperationsManager.dll') {
        Copy-Item -LiteralPath (Join-Path $sdk $name) -Destination $brokenSdk
    }
    $codeBefore = (Get-FileHash -LiteralPath $codeConfig).Hash
    $broken = Invoke-Installer @{ SCOM_SETUP_TEST_SDK = $brokenSdk; SCOM_SETUP_TEST_USERNAME = 'TEST\replacement' }
    Assert-That ($broken.exitCode -ne 0 -and $broken.text -match 'Microsoft\.EnterpriseManagement\.Runtime\.dll' -and
        (Get-FileHash -LiteralPath $codeConfig).Hash -ceq $codeBefore -and (Get-FileHash -LiteralPath $desktopConfig).Hash -ceq $desktopBefore -and
        (Get-Content -Raw -LiteralPath $mockVault) -ceq 'TEST\original') 'Missing SDK Runtime was accepted or changed the isolated client state.'
    $removed = Invoke-Installer @{ SCOM_SETUP_TEST_REMOVE = 'true' }
    Assert-That ($removed.exitCode -eq 0 -and -not (Read-Registration $codeConfig) -and -not (Read-Registration $desktopConfig) -and
        -not (Test-Path -LiteralPath $mockVault)) 'Remove left behind an isolated registration or credential.'
    Write-Output 'Passed missing Runtime guard before registration and isolated unregistration.'

    $node = (Get-Command node -CommandType Application | Select-Object -First 1).Source
    $resolved = Invoke-IsolatedProcess $node @((Join-Path $fixtures 'Resolve-BundleConfiguration.mjs'), (Join-Path $bundleFolder 'manifest.json'), $resolver)
    Assert-That ($resolved.exitCode -eq 0) "The upstream MCPB resolver could not generate the client configuration. $($resolved.text)"
    $generated = $resolved.text | ConvertFrom-Json -AsHashtable
    $entryPoint = [IO.Path]::GetFullPath((Join-Path $bundleFolder $generated.entryPoint))
    foreach ($scenario in $generated.contexts) {
        $actualArgs = @($scenario.config.args)
        $writes = $scenario.writes.ToString().ToLowerInvariant()
        $warehouseOff = $scenario.warehouseOff.ToString().ToLowerInvariant()
        Assert-That ($actualArgs -ccontains "--enable-writes=$writes" -and $actualArgs -ccontains "--disable-data-warehouse=$warehouseOff" -and
            -not $scenario.config.env.Contains('SCOM_DISABLE_DATA_WAREHOUSE') -and
            [IO.Path]::GetFullPath($scenario.config.command) -ieq $entryPoint) "The published resolver expanded $($scenario.name) incorrectly."
        Assert-Catalogue $scenario.config $scenario.writes $scenario.warehouseOff
    }
    Write-Output 'Passed actual upstream MCPB boolean substitution, default handling and candidate tool discovery for all four user selections.'

    $guard = Join-Path $testDirectory 'guard'
    $publish = Join-Path $guard 'publish'
    [void] (New-Item -ItemType Directory -Force -Path (Join-Path $publish 'nested'))
    Copy-Item -LiteralPath $exe -Destination $publish
    Copy-Item -LiteralPath (Join-Path $zipFolder 'cookdown-scom-mcp.exe.config') -Destination (Join-Path $publish 'nested/Microsoft.EnterpriseManagement.Core.dll')
    $payload = Join-Path $guard 'payload'
    $stage = Invoke-IsolatedProcess $shell @('-NoProfile', '-NonInteractive', '-File', (Join-Path $repo 'tools/package/New-CookdownScomMcpPackage.ps1'), '-NoBuild', '-BuildOutput', $publish, '-PayloadDirectory', $payload)
    Assert-That ($stage.exitCode -ne 0 -and $stage.text -match 'Microsoft\.EnterpriseManagement\.Core\.dll' -and -not (Test-Path -LiteralPath $payload)) 'Migrated staging failed to reject an SDK-named file before producing a payload.'
    $guardRelative = [IO.Path]::GetRelativePath($repo, $guard)
    $pack = Invoke-IsolatedProcess $shell @('-NoProfile', '-NonInteractive', '-File', (Join-Path $repo 'packaging/build-bundle.ps1'), '-SkipBuild', '-Version', '0.0.0-test', '-OutputDirectory', $guardRelative)
    Assert-That ($pack.exitCode -ne 0 -and $pack.text -match 'Microsoft\.EnterpriseManagement\.Core\.dll' -and
        -not (Get-ChildItem -LiteralPath $guard -Recurse -File | Where-Object Extension -In '.zip', '.mcpb', '.partial')) 'The release packer did not reject the SDK-named file before producing archives.'
    Write-Output 'Passed the donor SDK leak regression against both migrated payload staging and the release ZIP/MCPB builder.'
} finally {
    $safeRoot = [IO.Path]::GetFullPath($outputDirectory) + [IO.Path]::DirectorySeparatorChar
    $resolvedTestDirectory = [IO.Path]::GetFullPath($testDirectory)
    if ($resolvedTestDirectory.StartsWith($safeRoot, [StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $resolvedTestDirectory)) {
        Remove-Item -LiteralPath $resolvedTestDirectory -Recurse -Force
    }
}
