<#
.SYNOPSIS
    Records the story 013 performance data fixture from SCOM. It only reads SCOM.
.DESCRIPTION
    The fixture is story 012's: the Reporting Services instance on SQL01 and its series
    SQL RS Instance \ Memory Used By Other Processes (%). This script reads objectId and ssrsSeriesId
    from tests/fixtures/local/expected-performance-counters.json (written by story 012's recorder),
    reads that series, its collecting rule and the rule's resultant overrides on the object back from
    SCOM, and writes tests/fixtures/local/expected-performance-data.json:
    - seriesId, objectId: copied from the shared record; the series' owner must be objectId;
    - collection.intervalSeconds: the rule's overrideable IntervalSeconds or Frequency, the effective
      value when an override wins on objectId, otherwise the literal pack default;
    - collection.optimized: true when the same module also has overrideable MaximumSampleSeparation
      and Tolerance;
    - collection.overridden: true when any of those parameters has a winning override on objectId;
    - recordedAt: when the script ran, UTC.

    It also runs lab check L3 (the rule's interval is a literal number, parsed as an integer in the
    invariant culture). It prints every value it records.

    It calls only reading members: it starts, inserts and updates nothing. Run it after story 012's
    recorder, before each happy run. It is never run by a build or a test script. A missing input, an
    owner mismatch or an L3 failure stops it with FAIL <reason>, and it writes nothing.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager).
    It connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set, as
    specs/012-list-performance-counters/tests/Get-PerformanceCountersFixture.ps1 does.
    Contracts: specs/013-get-performance-data/research.md R6 and R15, tests/fixtures/README.md (Performance data).
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\013-get-performance-data\tests\Get-PerformanceDataFixture.ps1 -ManagementServer <management server> }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer
)

$ErrorActionPreference = 'Stop'

$IntervalNames = @('IntervalSeconds', 'Frequency')   # research R6, in this order
$SeparationName = 'MaximumSampleSeparation'
$ToleranceName = 'Tolerance'
$Invariant = [Globalization.CultureInfo]::InvariantCulture

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$localDir = Join-Path $root 'tests\fixtures\local'
$inputPath = Join-Path $localDir 'expected-performance-counters.json'
$outputPath = Join-Path $localDir 'expected-performance-data.json'

# Write-Host, not the output stream: a FAIL inside a function whose output is assigned must still be seen.
function Stop-Fixture([string] $Reason) {
    Write-Host "FAIL $Reason"
    exit 1
}

function Format-Utc([DateTime] $t) {
    return [DateTime]::SpecifyKind($t, 'Utc').ToString("yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'", $Invariant)
}

$recordedAt = [DateTime]::UtcNow

# --- Input: the shared record.
if (-not (Test-Path -LiteralPath $inputPath -PathType Leaf)) {
    Stop-Fixture "input: $inputPath is missing. Run story 012's recorder first."
}
$shared = $null
try { $shared = [IO.File]::ReadAllText($inputPath) | ConvertFrom-Json }
catch { Stop-Fixture "input: $inputPath could not be read as JSON: $($_.Exception.Message)" }
function Read-SharedId([string] $Key) {
    $text = $shared.$Key
    if ([string]::IsNullOrWhiteSpace($text)) { Stop-Fixture "input: $inputPath has no $Key." }
    $id = [guid]::Empty
    if (-not [guid]::TryParse($text, [ref] $id) -or $id -eq [guid]::Empty) { Stop-Fixture "input: $Key '$text' in $inputPath is not a GUID." }
    return $id
}
$objectId = Read-SharedId 'objectId'
$seriesId = Read-SharedId 'ssrsSeriesId'
"input: objectId=$($objectId.ToString('D')) ssrsSeriesId=$($seriesId.ToString('D')) from $inputPath (recordedAt $($shared.recordedAt))"

# --- Connect.
if ($env:SCOM_USERNAME -and $env:SCOM_PASSWORD) {
    $secure = ConvertTo-SecureString $env:SCOM_PASSWORD -AsPlainText -Force
    $credential = New-Object System.Management.Automation.PSCredential($env:SCOM_USERNAME, $secure)
    New-SCOMManagementGroupConnection -ComputerName $ManagementServer -Credential $credential
}
else {
    New-SCOMManagementGroupConnection -ComputerName $ManagementServer
}
$group = Get-SCOMManagementGroup

# --- The object, as an EnterpriseManagementObject (GetResultantOverrides takes one).
# Windows PowerShell 5.1 has no generic-method syntax, so GetObject<T> goes through reflection, and the
# options are passed as their base object inside an [object[]].
$eo = [Microsoft.EnterpriseManagement.IEntityObjectsManagement]
$emoType = [Microsoft.EnterpriseManagement.Common.EnterpriseManagementObject]
$qo = [Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]
$item = $null
try {
    $get = @($eo.GetMethods() | Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid] })[0].MakeGenericMethod($emoType)
    $options = [Activator]::CreateInstance($qo)
    $item = $get.Invoke($group.EntityObjects, [object[]]@($objectId, $options.psobject.BaseObject))
}
catch { Stop-Fixture "object: $objectId could not be loaded: $($_.Exception.Message)" }
if ($null -eq $item) { Stop-Fixture "object: $objectId could not be loaded." }
"object: $($objectId.ToString('D')) ($($item.DisplayName)) loaded with GetObject<EnterpriseManagementObject>"

# --- The series.
$series = $null
try { $series = $group.OperationalData.GetMonitoringPerformanceDataById($seriesId) }
catch { Stop-Fixture "series: $seriesId could not be read: $($_.Exception.Message)" }
if ($null -eq $series) { Stop-Fixture "series: $seriesId was not found." }
$ownerId = [guid]$series.MonitoringObjectId
"series: $($seriesId.ToString('D')) $($series.ObjectName) \ $($series.CounterName), owner $($ownerId.ToString('D')), rule $($series.RuleId) ($($series.RuleDisplayName))"
if ($ownerId -ne $objectId) { Stop-Fixture "series: the owner of $seriesId is $ownerId, not objectId $objectId." }

# --- The rule and its overrideable parameters (research R6).
$rule = $null
try { $rule = $group.Monitoring.GetRule([guid]$series.RuleId) }
catch { Stop-Fixture "rule: $($series.RuleId) could not be read: $($_.Exception.Message)" }
if ($null -eq $rule) { Stop-Fixture "rule: $($series.RuleId) was not found." }
"rule: $($rule.Id) $($rule.Name) ($($rule.DisplayName))"

$byModule = $null
try { $byModule = $rule.GetOverrideableParametersByModule() }
catch { Stop-Fixture "rule: the overrideable parameters of $($rule.Name) could not be read: $($_.Exception.Message)" }

$module = $null; $intervalParameter = $null
foreach ($entry in $byModule.GetEnumerator()) {
    $names = @($entry.Value | ForEach-Object { $_.Name })
    "rule: module $($entry.Key.Name) has overrideable parameters: $($names -join ', ')"
    if ($null -ne $module) { continue }
    foreach ($candidate in $IntervalNames) {
        $found = @($entry.Value | Where-Object { $_.Name -ceq $candidate })
        if ($found.Count -ge 1) { $module = $entry.Key; $intervalParameter = $found[0]; break }
    }
}
if ($null -eq $module) { Stop-Fixture "L3: the rule $($rule.Name) has no overrideable $($IntervalNames -join ' or ') parameter. This is a blocking condition: ask the owner." }
$moduleParameters = @($byModule[$module])
$separationParameter = @($moduleParameters | Where-Object { $_.Name -ceq $SeparationName })[0]
$toleranceParameter = @($moduleParameters | Where-Object { $_.Name -ceq $ToleranceName })[0]
$optimized = ($null -ne $separationParameter) -and ($null -ne $toleranceParameter)
"rule: collecting module $($module.Name), interval parameter $($intervalParameter.Name) (selector $($intervalParameter.Selector)), optimized=$optimized"

# --- Pack values: the module's configuration, wrapped in a root element, DTDs prohibited.
$configuration = $null
try {
    $settings = New-Object Xml.XmlReaderSettings
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $reader = [Xml.XmlReader]::Create((New-Object IO.StringReader("<Configuration>$($module.Configuration)</Configuration>")), $settings)
    try {
        $configuration = New-Object Xml.XmlDocument
        $configuration.XmlResolver = $null
        $configuration.Load($reader)
    }
    finally { $reader.Dispose() }
}
catch { Stop-Fixture "L3: the configuration of module $($module.Name) could not be read: $($_.Exception.Message)" }

# The text of the single top-level element that a $Config/<Name>$ selector names, or $null with a reason.
function Get-PackValue($Parameter) {
    $selector = "$($Parameter.Selector)"
    if ($selector -notmatch '^\$Config/([A-Za-z_][A-Za-z0-9_.-]*)\$$') { return @($null, "selector '$selector' is not `$Config/<Name>`$") }
    $name = $Matches[1]
    $elements = @($configuration.DocumentElement.ChildNodes | Where-Object { $_.NodeType -eq 'Element' -and $_.LocalName -ceq $name })
    if ($elements.Count -ne 1) { return @($null, "the configuration has $($elements.Count) top-level $name elements; expected 1") }
    if (@($elements[0].ChildNodes | Where-Object { $_.NodeType -eq 'Element' }).Count -gt 0) { return @($null, "the $name element is not a single text element") }
    return @($elements[0].InnerText, $null)
}

# --- Overrides: the resultant set for this rule on this object.
$set = $null
try { $set = $group.Overrides.GetResultantOverrides($item, $rule) }
catch { Stop-Fixture "overrides: the resultant overrides of $($rule.Name) on $objectId could not be read: $($_.Exception.Message)" }
$resultant = @{}
if ($null -ne $set -and $null -ne $set.ResultantConfigurationOverrides) {
    foreach ($entry in $set.ResultantConfigurationOverrides.GetEnumerator()) {
        if ($null -ne $entry.Key -and $null -ne $entry.Value -and $null -ne $entry.Value.EffectiveOverride) {
            $resultant["$($entry.Key.Id)"] = $entry.Value
        }
    }
}
"overrides: $($resultant.Count) configuration parameter(s) of $($rule.Name) have a winning override on $objectId"

# The value in force for one parameter: the winning override's effective value, otherwise the pack default.
# Returns @(value, overridden, failure reason or $null, description).
function Get-Setting($Parameter) {
    $winner = $resultant["$($Parameter.Id)"]
    if ($null -ne $winner) {
        return @("$($winner.EffectiveValue)", $true, $null, "$($Parameter.Name) overridden, effective value '$($winner.EffectiveValue)' (override $($winner.EffectiveOverride.Name))")
    }
    $pack = Get-PackValue $Parameter
    if ($null -ne $pack[1]) { return @($null, $false, $pack[1], "$($Parameter.Name) pack value unreadable: $($pack[1])") }
    return @($pack[0], $false, $null, "$($Parameter.Name) pack value '$($pack[0])', not overridden")
}

$interval = Get-Setting $intervalParameter
"setting: $($interval[3])"
if ($null -ne $interval[2]) { Stop-Fixture "L3: the interval $($intervalParameter.Name) of $($rule.Name) is not a literal: $($interval[2]). This is a blocking condition: ask the owner." }
$intervalSeconds = 0
if (-not [int]::TryParse($interval[0], [Globalization.NumberStyles]::Integer, $Invariant, [ref] $intervalSeconds)) {
    Stop-Fixture "L3: the interval $($intervalParameter.Name) of $($rule.Name) is '$($interval[0])', not a literal number. This is a blocking condition: ask the owner."
}
"L3: $($intervalParameter.Name)=$intervalSeconds, a literal number (invariant culture)"

$overridden = [bool]$interval[1]
foreach ($parameter in @($separationParameter, $toleranceParameter)) {
    if ($null -ne $parameter -and $resultant.ContainsKey("$($parameter.Id)")) { $overridden = $true }
}
"collection: intervalSeconds=$intervalSeconds optimized=$optimized overridden=$overridden"

# --- Write.
$record = [ordered]@{
    recordedAt = Format-Utc $recordedAt
    seriesId   = $seriesId.ToString('D')
    objectId   = $objectId.ToString('D')
    collection = [ordered]@{
        intervalSeconds = $intervalSeconds
        optimized       = $optimized
        overridden      = $overridden
    }
}
$json = $record | ConvertTo-Json -Depth 3
[IO.File]::WriteAllText($outputPath, $json, (New-Object Text.UTF8Encoding($false)))
$json
'PASS fixture recorded; wrote tests/fixtures/local/expected-performance-data.json'
exit 0
