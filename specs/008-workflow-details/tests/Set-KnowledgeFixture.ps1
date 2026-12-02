<#
.SYNOPSIS
    Sets up the story 008 knowledge fixture in the lab. This is a lab write, run on demand only.
.DESCRIPTION
    Finds the monitor and rule that raised story 005's two fixture alerts, then:
    - creates the unsealed pack Cookdown.Lab.Knowledge if it is missing;
    - adds an ENU company article for the monitor to Cookdown.Lab.Knowledge, if missing;
    - adds an ENU article for the rule to the rule's own unsealed pack, if missing;
    - reads both workflows back from SCOM and writes tests/fixtures/local/expected-workflow-details.json.

    It is idempotent: an article that already exists for the same workflow, language and pack is
    left as it is. It is never run by a build or a test script.

    Run inside tools/scom/Invoke-ScomPowerShell.ps1 (Windows PowerShell 5.1 with OperationsManager).
    It connects as the Windows user, or with SCOM_USERNAME and SCOM_PASSWORD when both are set, as
    specs/006-maintenance-overview/tests/Set-MaintenanceFixture.ps1 does.
    Contracts: specs/008-workflow-details/research.md R13, tests/fixtures/README.md (Workflow details).
.EXAMPLE
    .\tools\scom\Invoke-ScomPowerShell.ps1 { & .\specs\008-workflow-details\tests\Set-KnowledgeFixture.ps1 -ManagementServer <server> -AllowLabWrite }
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $ManagementServer,
    [switch] $AllowLabWrite
)

$ErrorActionPreference = 'Stop'

$CompanyPackName = 'Cookdown.Lab.Knowledge'
$CompanyPhrase = "Cookdown lab company knowledge for story 008: check the DNS servers set on this domain controller's network adapters."
$RulePhrase = 'Cookdown lab knowledge for story 008: the party checkout endpoint raised a test event.'
$MamlNamespace = 'http://schemas.microsoft.com/maml/2004/10'
$PhraseLength = 60

$root = Split-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) -Parent
$localDir = Join-Path $root 'tests\fixtures\local'
$alertsPath = Join-Path $localDir 'expected-alert-details.json'
$outputPath = Join-Path $localDir 'expected-workflow-details.json'

function Stop-Fixture([string] $Reason) {
    "FAIL $Reason"
    exit 1
}

# --- Guards that need no connection.
if (-not $AllowLabWrite) { Stop-Fixture 'guard: -AllowLabWrite is required; this script adds knowledge articles in the lab.' }
if (-not (Test-Path -LiteralPath $alertsPath -PathType Leaf)) {
    Stop-Fixture 'guard: tests/fixtures/local/expected-alert-details.json does not exist. See tests/fixtures/README.md (Alert details).'
}
try { $alerts = Get-Content -Raw -LiteralPath $alertsPath | ConvertFrom-Json }
catch { Stop-Fixture 'guard: tests/fixtures/local/expected-alert-details.json is not valid JSON.' }
$alertIds = @{}
foreach ($role in 'monitorAlert', 'ruleAlert') {
    $value = [string]$alerts.$role.id
    $parsed = [guid]::Empty
    if (-not [guid]::TryParse($value, [ref]$parsed)) { Stop-Fixture "guard: $role.id in expected-alert-details.json is missing or not a GUID." }
    $alertIds[$role] = $parsed
}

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
# ManagementGroup.Monitoring hides a base-class property of the same name, so take the declared one.
$monitoring = [Microsoft.EnterpriseManagement.ManagementGroup].GetProperty('Monitoring', [Reflection.BindingFlags]'Public, Instance, DeclaredOnly').GetValue($group)

# --- Find the workflows.
function Get-Workflows {
    $m = $monitoring.GetMonitor($group.OperationalData.GetMonitoringAlert($alertIds['monitorAlert']).MonitoringRuleId)
    $r = $monitoring.GetRule($group.OperationalData.GetMonitoringAlert($alertIds['ruleAlert']).MonitoringRuleId)
    return @($m, $r)
}
try { $monitor, $rule = Get-Workflows }
catch { Stop-Fixture "find: a fixture alert or its workflow could not be read: $($_.Exception.Message)" }

function Get-PackByName([string] $Name) {
    $criteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$Name'")
    return @($group.ManagementPacks.GetManagementPacks($criteria)) | Select-Object -First 1
}

function Get-Articles($Element) {
    $criteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackKnowledgeArticleCriteria]::new(
        "KnowledgeReferenceId = '$($Element.Id.ToString('D'))'")
    return @($group.Knowledge.GetKnowledgeArticles($criteria))
}

# --- Company pack (prototype A06).
$companyPack = Get-PackByName $CompanyPackName
if ($null -eq $companyPack) {
    try {
        $new = [Microsoft.EnterpriseManagement.Configuration.ManagementPack]::new($CompanyPackName, $CompanyPackName, [Version]'1.0.0.0', $group)
        $new.References.Add('R0', [Microsoft.EnterpriseManagement.Configuration.ManagementPackReference]::new($monitor.GetManagementPack()))
        $new.AcceptChanges()
        $group.ManagementPacks.ImportManagementPack($new)
    }
    catch { Stop-Fixture "pack: $CompanyPackName could not be created: $($_.Exception.Message)" }
    $companyPack = Get-PackByName $CompanyPackName
    if ($null -eq $companyPack) { Stop-Fixture "pack: $CompanyPackName was imported but cannot be read back." }
    "CREATED pack $CompanyPackName"
}
else { "EXISTS pack $CompanyPackName $($companyPack.Version)" }
if ($companyPack.Sealed) { Stop-Fixture "pack: $CompanyPackName is sealed." }

# --- Articles.
function Add-FixtureArticle($Element, $Pack, [string] $Phrase) {
    $existing = @(Get-Articles $Element | Where-Object { $_.LanguageCode -eq 'ENU' -and $_.GetManagementPack().Name -eq $Pack.Name })
    if ($existing.Count -gt 0) { "EXISTS article for $($Element.Name) in $($Pack.Name)"; return }
    try {
        $article = [Microsoft.EnterpriseManagement.Configuration.ManagementPackKnowledgeArticle]::new($Element, 'ENU', $Pack)
        $article.Visible = $true
        $article.MamlContent = '<maml:section xmlns:maml="' + $MamlNamespace + '"><maml:title>Cookdown lab fixture</maml:title><maml:para>' +
            [Security.SecurityElement]::Escape($Phrase) + '</maml:para></maml:section>'
        $results = @($Pack.TryAcceptChanges())
    }
    catch { Stop-Fixture "article: adding $($Element.Name)'s article to $($Pack.Name) failed: $($_.Exception.Message)" }
    $errors = @($results | Where-Object { "$($_.Category)" -eq 'Error' })
    if ($errors.Count -gt 0) { Stop-Fixture "article: $($Pack.Name) verification failed: $(($errors | ForEach-Object { $_.Message }) -join ' | ')" }
    "ADDED article for $($Element.Name) in $($Pack.Name)"
}

Add-FixtureArticle $monitor $companyPack $CompanyPhrase
Add-FixtureArticle $rule $rule.GetManagementPack() $RulePhrase

# --- Read back.
$monitor, $rule = Get-Workflows
$monitorPack = $monitor.GetManagementPack()
$rulePack = $rule.GetManagementPack()
$monitorTarget = $group.EntityTypes.GetClass($monitor.Target.Id)
$ruleTarget = $group.EntityTypes.GetClass($rule.Target.Id)
if ($null -eq $monitor.ParentMonitorID) { Stop-Fixture 'read-back: the fixture monitor has no parent monitor.' }
$parent = $monitoring.GetMonitor($monitor.ParentMonitorID.Id)

function Select-Visible($Element) {
    return @(Get-Articles $Element | Where-Object { $_.Visible -and $_.LanguageCode -like 'EN*' -and $null -ne $_.MamlContent })
}
$monitorArticles = Select-Visible $monitor
$ruleArticles = @(Get-Articles $rule | Where-Object { $_.Visible -and $_.LanguageCode -like 'EN*' })
$product = @($monitorArticles | Where-Object { $_.LanguageCode -eq 'ENU' -and $_.GetManagementPack().Name -eq $monitorPack.Name })
$company = @($monitorArticles | Where-Object { $_.LanguageCode -eq 'ENU' -and $_.GetManagementPack().Name -eq $CompanyPackName })

if (-not $monitorPack.Sealed) { Stop-Fixture "read-back: the monitor's pack $($monitorPack.Name) is not sealed." }
if ($product.Count -ne 1) { Stop-Fixture "read-back: the monitor has $($product.Count) visible ENU MAML articles in its own pack, not 1." }
if ($company.Count -ne 1) { Stop-Fixture "read-back: the monitor has $($company.Count) visible ENU MAML articles in $CompanyPackName, not 1." }
if ($rulePack.Sealed) { Stop-Fixture "read-back: the rule's pack $($rulePack.Name) is sealed." }
if ($ruleArticles.Count -ne 1) { Stop-Fixture "read-back: the rule has $($ruleArticles.Count) visible English articles, not 1." }
if ($ruleArticles[0].GetManagementPack().Name -ne $rulePack.Name) { Stop-Fixture "read-back: the rule's English article is not in its own pack." }

# --- Product phrase (research R7's reader settings).
function Get-ProductPhrase([string] $Maml) {
    $settings = New-Object Xml.XmlReaderSettings
    $settings.ConformanceLevel = [Xml.ConformanceLevel]::Fragment
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.IgnoreComments = $true
    $settings.IgnoreProcessingInstructions = $true
    $names = New-Object Xml.NameTable
    $manager = New-Object Xml.XmlNamespaceManager($names)
    $manager.AddNamespace('maml', $MamlNamespace)
    $context = New-Object Xml.XmlParserContext($names, $manager, $null, [Xml.XmlSpace]::None)
    $reader = [Xml.XmlReader]::Create((New-Object IO.StringReader($Maml)), $settings, $context)
    $doc = New-Object Xml.XmlDocument
    $wrapper = $doc.AppendChild($doc.CreateElement('root'))
    try {
        [void]$reader.MoveToContent()
        while (-not $reader.EOF) {
            if ($reader.NodeType -eq [Xml.XmlNodeType]::Element) { [void]$wrapper.AppendChild($doc.ReadNode($reader)) }
            else { [void]$reader.Read() }
        }
    }
    finally { $reader.Dispose() }
    foreach ($para in $doc.SelectNodes("//*[local-name()='para']")) {
        if ($null -ne $para.SelectSingleNode(".//*[local-name()='navigationLink']")) { continue }
        $text = ($para.InnerText -replace '\s+', ' ').Trim()
        if ($text.Length -eq 0) { continue }
        if ($text.Length -gt $PhraseLength) {
            $cut = $text.LastIndexOf(' ', $PhraseLength)
            $text = if ($cut -gt 0) { $text.Substring(0, $cut) } else { $text.Substring(0, $PhraseLength) }
        }
        return $text
    }
    return $null
}
try { $productPhrase = Get-ProductPhrase $product[0].MamlContent }
catch { Stop-Fixture "read-back: the monitor's product article could not be parsed: $($_.Exception.Message)" }
if ([string]::IsNullOrWhiteSpace($productPhrase)) { Stop-Fixture "read-back: the monitor's product article has no paragraph without a link." }

# Stop-Fixture is called outside the assignment, so its FAIL line is printed, not captured.
$monitorType = if ($monitor -is [Microsoft.EnterpriseManagement.Configuration.ManagementPackUnitMonitor]) { 'unit' }
elseif ($monitor -is [Microsoft.EnterpriseManagement.Configuration.ManagementPackAggregateMonitor]) { 'aggregate' }
elseif ($monitor -is [Microsoft.EnterpriseManagement.Configuration.ManagementPackDependencyMonitor]) { 'dependency' }
else { $null }
if ($null -eq $monitorType) { Stop-Fixture "read-back: the monitor's type $($monitor.GetType().Name) is not unit, aggregate or dependency." }

# --- Record.
$record = [ordered]@{
    monitor = [ordered]@{
        id                    = $monitor.Id.ToString('D')
        name                  = $monitor.Name
        displayName           = $monitor.DisplayName
        monitorType           = $monitorType
        category              = $monitor.Category.ToString()
        managementPackName    = $monitorPack.Name
        managementPackVersion = $monitorPack.Version.ToString()
        managementPackSealed  = [bool]$monitorPack.Sealed
        targetName            = $monitorTarget.Name
        parentName            = $parent.Name
        productPhrase         = $productPhrase
        companyPhrase         = $CompanyPhrase
    }
    rule    = [ordered]@{
        id                    = $rule.Id.ToString('D')
        name                  = $rule.Name
        displayName           = $rule.DisplayName
        category              = $rule.Category.ToString()
        managementPackName    = $rulePack.Name
        managementPackVersion = $rulePack.Version.ToString()
        managementPackSealed  = [bool]$rulePack.Sealed
        targetName            = $ruleTarget.Name
        rulePhrase            = $RulePhrase
    }
    alertId = $alertIds['monitorAlert'].ToString('D')
}
if (-not (Test-Path -LiteralPath $localDir)) { [void](New-Item -ItemType Directory -Path $localDir) }
$json = $record | ConvertTo-Json -Depth 4
[IO.File]::WriteAllText($outputPath, $json, (New-Object Text.UTF8Encoding($false)))
$json
'PASS fixture validated; wrote tests/fixtures/local/expected-workflow-details.json'
exit 0
