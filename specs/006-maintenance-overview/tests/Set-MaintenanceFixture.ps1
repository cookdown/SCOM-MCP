<#
.SYNOPSIS
    Sets up, or ends, the story 006 maintenance fixture in the lab. This is a lab write, run on demand only.
.DESCRIPTION
    Puts the Recursive computer (A) into Recursive maintenance and the OneLevel computer (B) into
    OneLevel maintenance for two hours, reads them back from SCOM, and writes
    tests/fixtures/local/expected-maintenance.json for the story 006 tests.
    -End ends this fixture's windows and touches no other maintenance.

    It is never run by a build or a test script. Its windows are open only while story 006 itself
    is being built or updated (spec FR-011, sequencing).

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager).
    It connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set, as
    tools/scom/Invoke-ScomSdkProbe.ps1 does.
    Contracts: specs/006-maintenance-overview/contracts/test-scripts.md, research R8 and R9.
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\006-maintenance-overview\tests\Set-MaintenanceFixture.ps1 -ManagementServer <server> -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [switch] $AllowLabWrite,
    [switch] $End
)

$ErrorActionPreference = 'Stop'

$Comment = 'Cookdown story 006 fixture'
$WindowHours = 2
$MinimumLeftMinutes = 60
$MaximumLimit = 200     # MaintenanceObjectList.MaximumLimit: the flagged total must stay below it.
$PollSeconds = 60

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$localDir = Join-Path $root 'tests\fixtures\local'
$targetsPath = Join-Path $localDir 'maintenance-fixture-targets.json'
$outputPath = Join-Path $localDir 'expected-maintenance.json'

function Stop-Fixture([string] $Reason) {
    "FAIL $Reason"
    exit 1
}

function Format-Utc([datetime] $Value) {
    # SCOM returns maintenance times with Kind Unspecified; they are UTC (research R5). Label, never convert.
    if ($Value.Kind -eq [DateTimeKind]::Local) { $Value = $Value.ToUniversalTime() }
    else { $Value = [DateTime]::SpecifyKind($Value, [DateTimeKind]::Utc) }
    return $Value.ToString("yyyy'-'MM'-'dd'T'HH':'mm':'ss'.'fff'Z'", [Globalization.CultureInfo]::InvariantCulture)
}

function As-Utc([datetime] $Value) {
    if ($Value.Kind -eq [DateTimeKind]::Local) { return $Value.ToUniversalTime() }
    return [DateTime]::SpecifyKind($Value, [DateTimeKind]::Utc)
}

# The object's current window, or $null when it has none.
function Get-Window($Object) {
    try { return $Object.GetMaintenanceWindow() }
    catch { return $null }
}

# --- Guards that need no connection (research R9).
if (-not $AllowLabWrite) { Stop-Fixture 'guard: -AllowLabWrite is required; this script starts or ends maintenance in the lab.' }
if (-not (Test-Path -LiteralPath $targetsPath -PathType Leaf)) {
    Stop-Fixture "guard: tests/fixtures/local/maintenance-fixture-targets.json does not exist. See specs/006-maintenance-overview/contracts/test-scripts.md."
}
try { $targets = Get-Content -Raw -LiteralPath $targetsPath | ConvertFrom-Json }
catch { Stop-Fixture 'guard: tests/fixtures/local/maintenance-fixture-targets.json is not valid JSON.' }
$roles = @(
    @{ Key = 'recursive'; Name = [string]$targets.recursiveComputer; Depth = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::Recursive }
    @{ Key = 'oneLevel';  Name = [string]$targets.oneLevelComputer;  Depth = [Microsoft.EnterpriseManagement.Common.TraversalDepth]::OneLevel }
)
foreach ($r in $roles) {
    if ([string]::IsNullOrWhiteSpace($r.Name)) { Stop-Fixture "guard: the $($r.Key)Computer key in the targets file is missing or empty." }
}
if ($roles[0].Name -ieq $roles[1].Name) { Stop-Fixture 'guard: recursiveComputer and oneLevelComputer are the same computer.' }

# --- Connect.
if ($env:SCOM_USERNAME -and $env:SCOM_PASSWORD) {
    $secure = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
    $credential = New-Object System.Management.Automation.PSCredential($env:SCOM_USERNAME, $secure)
    New-SCOMManagementGroupConnection -ComputerName $ManagementServer -Credential $credential
}
else {
    New-SCOMManagementGroupConnection -ComputerName $ManagementServer
}
$mg = Get-SCOMManagementGroup

$computerClass = Get-SCOMClass -Name Microsoft.Windows.Computer
$osClass = Get-SCOMClass -Name Microsoft.Windows.OperatingSystem
$computers = @(Get-SCOMClassInstance -Class $computerClass)
$systems = @(Get-SCOMClassInstance -Class $osClass)
$servers = @(Get-SCOMManagementServer | ForEach-Object { $_.DisplayName })

foreach ($r in $roles) {
    $found = @($computers | Where-Object { $_.DisplayName -ieq $r.Name })
    if ($found.Count -ne 1) { Stop-Fixture "guard: computer $($r.Name) was found $($found.Count) times, not once." }
    $r.Computer = $found[0]
    $os = @($systems | Where-Object { $_.Path -ieq $r.Name })
    if ($os.Count -ne 1) { Stop-Fixture "guard: computer $($r.Name) has $($os.Count) operating system objects, not one." }
    $r.Os = $os[0]
    if ($servers -icontains $r.Name) { Stop-Fixture "guard: $($r.Name) is a management server or gateway." }
}

# --- End.
if ($End) {
    foreach ($r in $roles) {
        $w = if ($r.Computer.InMaintenanceMode) { Get-Window $r.Computer } else { $null }
        if ($null -eq $w) { "SKIP $($r.Name): not in maintenance"; continue }
        if ($w.Comments -cne $Comment) { "SKIP $($r.Name): in someone else's maintenance, left alone"; continue }
        $r.Computer.StopMaintenanceMode([DateTime]::UtcNow, $r.Depth)
        "ENDED $($r.Name) ($($r.Depth))"
    }
    $deadline = [DateTime]::UtcNow.AddSeconds($PollSeconds)
    do {
        $flagged = @()
        foreach ($r in $roles) {
            $now = Get-SCOMClassInstance -Id $r.Computer.Id
            if ($now.InMaintenanceMode) { $w = Get-Window $now; if ($null -ne $w -and $w.Comments -ceq $Comment) { $flagged += $r.Name } }
        }
        if ($flagged.Count -eq 0) { 'PASS no fixture window remains'; exit 0 }
        Start-Sleep -Seconds 2
    } while ([DateTime]::UtcNow -lt $deadline)
    Stop-Fixture "end: still in fixture maintenance after $PollSeconds seconds: $($flagged -join ', ')"
}

# --- Guard: someone else's maintenance (before any write).
foreach ($r in $roles) {
    if (-not $r.Computer.InMaintenanceMode) { $r.Action = 'start'; continue }
    $w = Get-Window $r.Computer
    if ($null -eq $w -or $w.Comments -cne $Comment) { Stop-Fixture "guard: $($r.Name) is in maintenance that is not this fixture's; it was left alone." }
    $left = (As-Utc $w.ScheduledEndTime) - [DateTime]::UtcNow
    if ($left.TotalMinutes -lt $MinimumLeftMinutes) {
        # Contract step 2: a fixture window with under an hour left is neither reused nor changed.
        Stop-Fixture "guard: $($r.Name)'s fixture window ends in $([Math]::Floor($left.TotalMinutes)) minutes, under $MinimumLeftMinutes. Run this script with -End, then run it again."
    }
    $r.Action = 'reuse'
}

# --- Reuse or start (research R8).
foreach ($r in $roles) {
    $endUtc = [DateTime]::UtcNow.AddHours($WindowHours)
    switch ($r.Action) {
        'start' {
            $r.Computer.ScheduleMaintenanceMode([DateTime]::UtcNow, $endUtc, [Microsoft.EnterpriseManagement.Monitoring.MaintenanceModeReason]::PlannedOther, $Comment, $r.Depth)
            $r.SentEnd = $endUtc
            "STARTED $($r.Name) ($($r.Depth)) until $(Format-Utc $endUtc)"
        }
        'reuse' {
            $r.SentEnd = As-Utc (Get-Window $r.Computer).ScheduledEndTime
            "REUSED $($r.Name) ($($r.Depth)) until $(Format-Utc $r.SentEnd)"
        }
    }
}

# --- Validate against SCOM's read-back (contract: Validate).
$a = $roles[0]; $b = $roles[1]
$criteria = [Microsoft.EnterpriseManagement.Monitoring.MonitoringObjectGenericCriteria]"InMaintenanceMode = 'True'"
$deadline = [DateTime]::UtcNow.AddSeconds($PollSeconds)
do {
    $failed = $null
    $aNow = Get-SCOMClassInstance -Id $a.Computer.Id
    $aOsNow = Get-SCOMClassInstance -Id $a.Os.Id
    $bNow = Get-SCOMClassInstance -Id $b.Computer.Id
    $bOsNow = Get-SCOMClassInstance -Id $b.Os.Id
    $bWindow = if ($bNow.InMaintenanceMode) { Get-Window $bNow } else { $null }
    $aWindow = if ($aNow.InMaintenanceMode) { Get-Window $aNow } else { $null }
    $total = $mg.GetPartialMonitoringObjects($criteria).Count

    if (-not $aNow.InMaintenanceMode) { $failed = "$($a.Name) is not flagged" }
    elseif (-not $aOsNow.InMaintenanceMode) { $failed = "$($a.Name)'s operating system is not flagged" }
    elseif (-not $bNow.InMaintenanceMode) { $failed = "$($b.Name) is not flagged" }
    elseif ($bOsNow.InMaintenanceMode) { $failed = "$($b.Name)'s operating system is flagged (OneLevel spread)" }
    elseif ($null -eq $aWindow) { $failed = "$($a.Name) has no window" }
    elseif ($null -eq $bWindow) { $failed = "$($b.Name) has no window" }
    elseif ($bWindow.Comments -cne $Comment) { $failed = "$($b.Name)'s window has a different comment" }
    elseif ([Math]::Abs(((As-Utc $bWindow.ScheduledEndTime) - $b.SentEnd).TotalSeconds) -gt 1) { $failed = "$($b.Name)'s window ends at $(Format-Utc $bWindow.ScheduledEndTime), not $(Format-Utc $b.SentEnd)" }
    elseif ($total -lt 3 -or $total -ge $MaximumLimit) { $failed = "the flagged total is $total, not from 3 to $($MaximumLimit - 1)" }

    if ($null -eq $failed) { break }
    Start-Sleep -Seconds 2
} while ([DateTime]::UtcNow -lt $deadline)
if ($null -ne $failed) { Stop-Fixture "validate: $failed after $PollSeconds seconds" }

# --- Record.
$aEnd = As-Utc $aWindow.ScheduledEndTime
$bEnd = As-Utc $bWindow.ScheduledEndTime
$earliest = if ($aEnd -lt $bEnd) { $aEnd } else { $bEnd }
$record = [ordered]@{
    comment       = $Comment
    windowsEndUtc = Format-Utc $earliest
    recursive     = [ordered]@{ computer = $a.Name; id = $a.Computer.Id.ToString('D'); hostedObjectId = $a.Os.Id.ToString('D') }
    oneLevel      = [ordered]@{
        computer = $b.Name; id = $b.Computer.Id.ToString('D'); clearObjectId = $b.Os.Id.ToString('D')
        comments = $bWindow.Comments; scheduledEndTime = Format-Utc $bEnd
    }
    flaggedTotal  = $total
}
$json = $record | ConvertTo-Json -Depth 5
[IO.File]::WriteAllText($outputPath, $json, (New-Object Text.UTF8Encoding($false)))
'PASS fixture validated; wrote tests/fixtures/local/expected-maintenance.json'
$json
exit 0
