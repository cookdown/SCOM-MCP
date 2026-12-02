<#
.SYNOPSIS
Builds Cookdown MCP for SCOM and writes a shareable, versioned zip.

.DESCRIPTION
Builds the server in Release into a fresh folder, then writes
artifacts\cookdown-scom-mcp-<version>.zip. Every entry sits under one folder,
cookdown-scom-mcp-<version>\, holding:

- cookdown-scom-mcp.exe, its .config and the DLLs it needs;
- Install-CookdownScomMcp.ps1 and its README.md, so the setup script finds the exe beside it;
- THIRD-PARTY-NOTICES.txt, generated from the NuGet packages that ship.

It never packages Microsoft's SCOM SDK assemblies, which are not redistributable: the build
compiles against them, and each machine supplies its own copy. It stops, without writing a zip,
when the output holds a Microsoft.EnterpriseManagement*.dll, a DLL it can't trace to Cookdown or
to a NuGet package, or a package license it has no text for. Debug symbols are left out.

The version comes from the built exe, which takes it from Directory.Build.props.

-WhatIf builds and checks everything, but writes no zip.

.PARAMETER SdkPath
A folder holding the SCOM SDK assemblies to compile against, such as a copy of the management
server's 'SDK Binaries' folder. Defaults to SCOM_SDK_PATH. Nothing from it is packaged.

.PARAMETER NoBuild
Package an existing build output instead of building.

.PARAMETER BuildOutput
With -NoBuild, the output folder to package. Defaults to the Host's bin\Release\net48.

.PARAMETER OutputPath
The folder for the zip. Defaults to artifacts\ at the repository root.

.PARAMETER Force
Replace an existing zip of the same name.

.PARAMETER PayloadDirectory
Stage the verified flat package contents in a new directory for the release bundle builder.

.EXAMPLE
.\New-CookdownScomMcpPackage.ps1 -SdkPath 'C:\SCOM\SDK Binaries'
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string] $SdkPath,
    [switch] $NoBuild,
    [string] $BuildOutput,
    [string] $OutputPath,
    [string] $PayloadDirectory,
    [switch] $Force
)

Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).ProviderPath
$hostFolder = Join-Path $repo 'src\CookdownCommunity.Scom.Mcp.Host'
$hostProject = Join-Path $hostFolder 'CookdownCommunity.Scom.Mcp.Host.csproj'
$assetsPath = Join-Path $hostFolder 'obj\project.assets.json'
$setupFolder = Join-Path $repo 'tools\setup'
$licenseFolder = Join-Path $PSScriptRoot 'licenses'
$exeName = 'cookdown-scom-mcp.exe'
$product = 'cookdown-scom-mcp'
$sdkPattern = 'Microsoft.EnterpriseManagement*.dll'

function Write-Step([string] $Text) { Write-Host $Text }

# ---------------------------------------------------------------------------------------------
# Tracing: which NuGet package (or Cookdown project) each output DLL comes from.

function Read-Assets {
    if (-not (Test-Path -LiteralPath $assetsPath -PathType Leaf)) {
        throw "There is no $assetsPath. Restore or build the Host project first."
    }
    $assets = [IO.File]::ReadAllText($assetsPath) | ConvertFrom-Json
    $targetNames = @($assets.targets.PSObject.Properties.Name)
    $targetName = @($targetNames | Where-Object { $_ -like 'net48/*' }) + @($targetNames | Where-Object { $_ -eq 'net48' }) | Select-Object -First 1
    if (-not $targetName) { throw "The assets file has no net48 target (it has: $($targetNames -join ', '))." }
    $folders = @($assets.packageFolders.PSObject.Properties.Name)

    $owners = @{}   # DLL file name -> owner record
    foreach ($entry in $assets.targets.$targetName.PSObject.Properties) {
        $library = $entry.Value
        if (-not $library.PSObject.Properties['runtime']) { continue }
        $files = @($library.runtime.PSObject.Properties.Name | Where-Object { $_ -notlike '*/_._' } | ForEach-Object { Split-Path $_ -Leaf })
        if ($files.Count -eq 0) { continue }
        $id, $version = $entry.Name -split '/', 2
        $owner = [pscustomobject]@{ Id = $id; Version = $version; Type = $library.type; Folder = $null; Nuspec = $null }
        if ($library.type -eq 'package') {
            $info = $assets.libraries.($entry.Name)
            foreach ($root in $folders) {
                $candidate = Join-Path $root $info.path
                if (Test-Path -LiteralPath $candidate -PathType Container) { $owner.Folder = $candidate; break }
            }
            if (-not $owner.Folder) { throw "The NuGet package $($entry.Name) is not in any package folder ($($folders -join ', ')). Restore first." }
            $nuspec = @($info.files | Where-Object { $_ -like '*.nuspec' }) | Select-Object -First 1
            if (-not $nuspec) { throw "The NuGet package $($entry.Name) has no .nuspec." }
            $owner.Nuspec = Join-Path $owner.Folder $nuspec
        }
        foreach ($file in $files) { $owners[$file.ToLowerInvariant()] = $owner }
    }
    return $owners
}

function Get-LicenseIds([string] $Expression) {
    # 'MIT', 'MIT OR Apache-2.0', '(MIT AND BSD-3-Clause)', 'GPL-2.0-only WITH Classpath-exception-2.0'
    return @($Expression -split '[\s()]+' | Where-Object { $_ -and $_ -notin @('AND', 'OR', 'WITH') } | Select-Object -Unique)
}

function Get-PackageNotice($Owner, [string[]] $Files) {
    [xml] $xml = [IO.File]::ReadAllText($Owner.Nuspec)
    $metadata = $xml.package.metadata
    $field = { param([string] $Name) $node = $metadata.SelectSingleNode("*[local-name()='$Name']"); if ($node) { $node.InnerText.Trim() } else { '' } }
    $licenseNode = $metadata.SelectSingleNode("*[local-name()='license']")
    $notice = [pscustomobject]@{
        Id = $Owner.Id; Version = $Owner.Version; Files = $Files
        Copyright = (& $field 'copyright'); Project = (& $field 'projectUrl')
        License = ''; LicenseIds = @(); LicenseText = $null; LicenseUrl = (& $field 'licenseUrl')
        Notices = @()
    }
    if ($licenseNode -and $licenseNode.GetAttribute('type') -eq 'expression') {
        $notice.License = $licenseNode.InnerText.Trim()
        $notice.LicenseIds = Get-LicenseIds $notice.License
        foreach ($id in $notice.LicenseIds) {
            if (-not (Test-Path -LiteralPath (Join-Path $licenseFolder "$id.txt") -PathType Leaf)) {
                throw "$($Owner.Id) $($Owner.Version) is licensed under '$id', and there is no tools\package\licenses\$id.txt. Add the license's text and run again."
            }
        }
    } elseif ($licenseNode -and $licenseNode.GetAttribute('type') -eq 'file') {
        $path = Join-Path $Owner.Folder $licenseNode.InnerText.Trim()
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "$($Owner.Id) $($Owner.Version) names a license file, '$($licenseNode.InnerText)', that it does not contain." }
        $notice.License = "see the license text below"
        $notice.LicenseText = [IO.File]::ReadAllText($path)
    } elseif ($notice.LicenseUrl) {
        $notice.License = $notice.LicenseUrl
    } else {
        throw "$($Owner.Id) $($Owner.Version) declares no license in its .nuspec."
    }
    foreach ($candidate in Get-ChildItem -LiteralPath $Owner.Folder -File | Where-Object { $_.Name -match '^THIRD-PARTY-NOTICES(\.txt)?$' }) {
        $notice.Notices += [IO.File]::ReadAllText($candidate.FullName)
    }
    return $notice
}

function New-NoticesText([string] $Version, $Notices) {
    $nl = "`r`n"
    $rule = '=' * 78
    $text = New-Object Text.StringBuilder
    [void] $text.Append("Cookdown MCP for SCOM $Version - third-party notices$nl$nl")
    [void] $text.Append("This package includes the following NuGet packages. Each is used under the license named$nl")
    [void] $text.Append("for it. The license texts and the notices the packages ship follow the list.$nl")
    [void] $text.Append("The package does not include Microsoft's SCOM SDK, which each machine supplies.$nl$nl")
    foreach ($n in $Notices) {
        [void] $text.Append("$($n.Id) $($n.Version)$nl")
        [void] $text.Append("  License:   $($n.License)$nl")
        if ($n.Copyright) { [void] $text.Append("  Copyright: $($n.Copyright)$nl") }
        if ($n.Project) { [void] $text.Append("  Project:   $($n.Project)$nl") }
        [void] $text.Append("  Files:     $($n.Files -join ', ')$nl$nl")
    }
    [void] $text.Append("$rule$nl License texts$nl$rule$nl")
    foreach ($id in @($Notices | ForEach-Object { $_.LicenseIds } | Sort-Object -Unique)) {
        $users = @($Notices | Where-Object { $_.LicenseIds -contains $id } | ForEach-Object { $_.Id })
        [void] $text.Append("$nl$id, used by: $($users -join ', ')$nl$nl")
        [void] $text.Append([IO.File]::ReadAllText((Join-Path $licenseFolder "$id.txt")).TrimEnd() + $nl)
    }
    foreach ($n in @($Notices | Where-Object { $_.LicenseText })) {
        [void] $text.Append("$nl$($n.Id) $($n.Version) license$nl$nl$($n.LicenseText.TrimEnd())$nl")
    }
    $seen = @{}
    $shipped = @()
    foreach ($n in $Notices) {
        foreach ($body in $n.Notices) {
            $key = $body.Trim()
            if ($seen.ContainsKey($key)) { $seen[$key] += $n.Id } else { $seen[$key] = @($n.Id); $shipped += $key }
        }
    }
    if ($shipped.Count -gt 0) {
        [void] $text.Append("$nl$rule$nl Notices shipped with the packages$nl$rule$nl")
        foreach ($body in $shipped) {
            [void] $text.Append("$nl""THIRD-PARTY-NOTICES"" from: $($seen[$body] -join ', ')$nl$nl$body$nl")
        }
    }
    return $text.ToString()
}

# ---------------------------------------------------------------------------------------------
# Main

$buildFolder = $null
$stageFolder = $null
$partial = $null
$exitCode = 0
try {
    if (-not $OutputPath) { $OutputPath = Join-Path $repo 'artifacts' }
    $OutputPath = [IO.Path]::GetFullPath($OutputPath)
    foreach ($file in 'Install-CookdownScomMcp.ps1', 'README.md') {
        if (-not (Test-Path -LiteralPath (Join-Path $setupFolder $file) -PathType Leaf)) { throw "tools\setup\$file is missing." }
    }

    # Build output
    if ($NoBuild) {
        if (-not $BuildOutput) { $BuildOutput = Join-Path $hostFolder 'bin\Release\net48' }
        if (-not (Test-Path -LiteralPath $BuildOutput -PathType Container)) { throw "The build output '$BuildOutput' does not exist." }
        $BuildOutput = (Resolve-Path -LiteralPath $BuildOutput).ProviderPath
    } else {
        if ($BuildOutput) { throw '-BuildOutput needs -NoBuild. A build always writes to a fresh folder.' }
        if (-not $SdkPath) { $SdkPath = $env:SCOM_SDK_PATH }
        if (-not $SdkPath) { throw 'Give -SdkPath or set SCOM_SDK_PATH: the build compiles against the SCOM SDK. Nothing from it is packaged.' }
        $SdkPath = $SdkPath.TrimEnd('\')
        if (-not (Test-Path -LiteralPath (Join-Path $SdkPath 'Microsoft.EnterpriseManagement.Core.dll') -PathType Leaf)) {
            throw "The SDK folder '$SdkPath' has no Microsoft.EnterpriseManagement.Core.dll."
        }
        if (-not (Get-Command dotnet -CommandType Application -ErrorAction SilentlyContinue)) { throw 'dotnet was not found. Install the .NET SDK.' }
        $buildFolder = Join-Path ([IO.Path]::GetTempPath()) ("$product-build-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
        Write-Step "Building $hostProject (Release)..."
        $log = & dotnet build $hostProject -c Release --nologo -o $buildFolder "-p:ScomSdkPath=$SdkPath" 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) {
            $log | Select-Object -Last 25 | ForEach-Object { Write-Host "  $_" }
            throw "The build failed (exit $LASTEXITCODE)."
        }
        $BuildOutput = $buildFolder
    }

    # The SCOM SDK must not ship. Checked before anything else is read from the output.
    $sdkFiles = @(Get-ChildItem -LiteralPath $BuildOutput -Recurse -File -Filter $sdkPattern)
    if ($sdkFiles.Count -gt 0) {
        throw "The build output holds SCOM SDK assemblies, which are not redistributable: $(($sdkFiles | ForEach-Object { $_.FullName.Substring($BuildOutput.Length).TrimStart('\') }) -join ', '). Nothing was written."
    }
    $subfolders = @(Get-ChildItem -LiteralPath $BuildOutput -Directory)
    if ($subfolders.Count -gt 0) {
        throw "The build output has subfolders ($(($subfolders | ForEach-Object { $_.Name }) -join ', ')). The package script ships a flat folder, so check whether they are needed and update the script."
    }

    $exe = Join-Path $BuildOutput $exeName
    if (-not (Test-Path -LiteralPath $exe -PathType Leaf)) { throw "The build output has no $exeName." }
    $config = "$exe.config"
    if (-not (Test-Path -LiteralPath $config -PathType Leaf)) { throw "The build output has no $exeName.config." }

    # Version, from the exe (the SDK appends +<commit> to the product version).
    $version = ((Get-Item -LiteralPath $exe).VersionInfo.ProductVersion -split '\+', 2)[0].Trim()
    if ($version -notmatch '^\d+\.\d+\.\d+(?:-[0-9A-Za-z]+(?:[.-][0-9A-Za-z]+)*)?$') { throw "The exe's product version '$version' is invalid." }
    $root = "$product-$version"
    $zipPath = Join-Path $OutputPath "$root.zip"
    if (-not $PayloadDirectory -and (Test-Path -LiteralPath $zipPath) -and -not $Force) { throw "$zipPath already exists. Give -Force to replace it." }

    # Every DLL must be Cookdown's own or come from a NuGet package with a known license.
    $owners = Read-Assets
    $dlls = @(Get-ChildItem -LiteralPath $BuildOutput -File -Filter '*.dll' | Sort-Object Name)
    $untraced = @($dlls | Where-Object { -not $owners.ContainsKey($_.Name.ToLowerInvariant()) })
    if ($untraced.Count -gt 0) {
        throw "These DLLs are neither Cookdown's nor from a NuGet package the Host restores: $(($untraced | ForEach-Object { $_.Name }) -join ', '). Nothing was written."
    }
    $byPackage = [ordered]@{}
    foreach ($dll in $dlls) {
        $owner = $owners[$dll.Name.ToLowerInvariant()]
        if ($owner.Type -ne 'package') { continue }
        $key = "$($owner.Id)/$($owner.Version)"
        if (-not $byPackage.Contains($key)) { $byPackage[$key] = [pscustomobject]@{ Owner = $owner; Files = @() } }
        $byPackage[$key].Files += $dll.Name
    }
    $notices = @($byPackage.Values | Sort-Object { $_.Owner.Id } | ForEach-Object { Get-PackageNotice $_.Owner $_.Files })
    $left = @(Get-ChildItem -LiteralPath $BuildOutput -File | Where-Object { $_.Extension -ne '.dll' -and $_.Name -ne $exeName -and $_.Name -ne "$exeName.config" })
    if ($left.Count -gt 0) { Write-Verbose "Left out: $(($left | ForEach-Object { $_.Name }) -join ', ')" }

    # Stage
    $stageFolder = Join-Path ([IO.Path]::GetTempPath()) ("$product-stage-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $stage = Join-Path $stageFolder $root
    New-Item -ItemType Directory -Path $stage -WhatIf:$false | Out-Null
    Copy-Item -LiteralPath $exe, $config -Destination $stage -WhatIf:$false
    foreach ($dll in $dlls) { Copy-Item -LiteralPath $dll.FullName -Destination $stage -WhatIf:$false }
    Copy-Item -LiteralPath (Join-Path $setupFolder 'Install-CookdownScomMcp.ps1'), (Join-Path $setupFolder 'README.md') -Destination $stage -WhatIf:$false
    [IO.File]::WriteAllText((Join-Path $stage 'THIRD-PARTY-NOTICES.txt'), (New-NoticesText $version $notices), (New-Object Text.UTF8Encoding $true))
    $staged = @(Get-ChildItem -LiteralPath $stage -File | Sort-Object Name)

    if ($PayloadDirectory) {
        if (Test-Path -LiteralPath $PayloadDirectory) { throw "The payload directory already exists: $PayloadDirectory" }
        if ($PSCmdlet.ShouldProcess($PayloadDirectory, "Stage verified package files")) {
            [void][IO.Directory]::CreateDirectory($PayloadDirectory)
            foreach ($file in $staged) { Copy-Item -LiteralPath $file.FullName -Destination $PayloadDirectory }
        }
        exit 0
    }

    if (-not $PSCmdlet.ShouldProcess($zipPath, "Write $($staged.Count) files under $root\")) {
        Write-Step "Checked $($staged.Count) files for $root ($($notices.Count) NuGet packages). No zip was written."
        return
    }

    # Zip, with '/' entry names (Windows PowerShell 5.1's Compress-Archive can write '\').
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (-not (Test-Path -LiteralPath $OutputPath -PathType Container)) { New-Item -ItemType Directory -Path $OutputPath | Out-Null }
    $partial = "$zipPath.partial"
    if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    $archive = [IO.Compression.ZipFile]::Open($partial, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $staged) {
            [void] [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $file.FullName, "$root/$($file.Name)", [IO.Compression.CompressionLevel]::Optimal)
        }
    } finally { $archive.Dispose() }

    # Read it back.
    $archive = [IO.Compression.ZipFile]::OpenRead($partial)
    try { $entries = @($archive.Entries | ForEach-Object { $_.FullName }) } finally { $archive.Dispose() }
    $bad = @($entries | Where-Object { -not $_.StartsWith("$root/") -or $_.Contains('\') -or $_ -like '*.pdb' -or (Split-Path $_ -Leaf) -like $sdkPattern })
    if ($bad.Count -gt 0) { throw "The written zip has unexpected entries: $($bad -join ', ')." }
    if ($entries.Count -ne $staged.Count) { throw "The written zip has $($entries.Count) entries, not $($staged.Count)." }

    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    Move-Item -LiteralPath $partial -Destination $zipPath
    $partial = $null
    $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash

    Write-Step "Package written"
    Write-Step "  Zip:      $zipPath"
    Write-Step "  Version:  $version"
    Write-Step "  Files:    $($entries.Count), under $root\ ($($notices.Count) NuGet packages in THIRD-PARTY-NOTICES.txt)"
    Write-Step "  SHA-256:  $hash"
} catch {
    Write-Host "New-CookdownScomMcpPackage: $($_.Exception.Message)" -ForegroundColor Red
    $exitCode = 1
} finally {
    foreach ($path in @($partial, $stageFolder, $buildFolder)) {
        if ($path -and (Test-Path -LiteralPath $path)) { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue -WhatIf:$false -Confirm:$false }
    }
}
exit $exitCode
