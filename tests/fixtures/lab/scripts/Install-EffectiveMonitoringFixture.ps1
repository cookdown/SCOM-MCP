#Requires -PSEdition Desktop
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][ValidatePattern('^[\w-]+$')][string] $Profile,
    [Parameter(Mandatory)][guid] $HealthId,
    [Parameter(Mandatory)][string] $ExpectedGroup
)
$ErrorActionPreference = 'Stop'
$checkout = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$packName = 'Cookdown.Lab.Story019.EffectiveMonitoring'
$config = @((Get-Content -Raw -LiteralPath (Join-Path $checkout ".claude/scom-$Profile.json") | ConvertFrom-Json).mcpServers.PSObject.Properties.Value)[0].env
if (!$config.SCOM_Scom__ManagementServer -or !$config.SCOM_USERNAME -or !$config.SCOM_PASSWORD) { throw 'Incomplete assigned lab profile.' }
$template = Join-Path $PSScriptRoot "../management-packs/$packName.xml"
$fixtureDir = Join-Path $checkout 'tests/fixtures/local'
[void][IO.Directory]::CreateDirectory($fixtureDir)
$filePath = Join-Path $fixtureDir "$packName.$($HealthId.ToString('D')).xml"
if (Test-Path -LiteralPath $filePath) { throw 'A rendered pack already exists. Inspect its ownership before retrying.' }
$previousUser = $env:SCOM_USERNAME
$previousPassword = $env:SCOM_PASSWORD
try {
    $env:SCOM_USERNAME = $config.SCOM_USERNAME
    $env:SCOM_PASSWORD = $config.SCOM_PASSWORD
    & (Join-Path $checkout 'tools/scom/Invoke-ScomSdkProbe.ps1') -ManagementServer $config.SCOM_Scom__ManagementServer -Probe {
        param($group)
        if ($group.Name -cne $ExpectedGroup -or $group.GetUserName() -ine $config.SCOM_USERNAME) { throw 'The SDK group or identity differs from the assigned lab.' }
        $get = [Microsoft.EnterpriseManagement.IEntityObjectsManagement].GetMethods() |
            Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and
                $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid] }
        $item = $get.MakeGenericMethod([Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject]).Invoke(
            $group.EntityObjects, [object[]]@($HealthId,[Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::Default))
        $classes = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new("Name = 'Microsoft.SystemCenter.HealthService'")))
        if ($classes.Count -ne 1 -or !$item.IsInstanceOf($classes[0]) -or $item.IsDeleted) { throw 'The target is not a visible health service.' }
        $criteria = [Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$packName'")
        if (@($group.ManagementPacks.GetManagementPacks($criteria)).Count) { throw 'The fixture pack already exists. Coordinate with its owner.' }

        if ($PSCmdlet.ShouldProcess("$ExpectedGroup/$HealthId", "Import scoped fixture pack $packName")) {
            $rendered = (Get-Content -LiteralPath $template -Raw).Replace('__CONTEXT_INSTANCE__',$HealthId.ToString('D'))
            [IO.File]::WriteAllText($filePath,$rendered,[Text.UTF8Encoding]::new($false))
            $pack = [Microsoft.EnterpriseManagement.Configuration.ManagementPack]::new($filePath,$group)
            $pack.Verify()
            $group.ManagementPacks.ImportManagementPack($pack)
            [pscustomobject]@{ group=$group.Name; identity=$group.GetUserName(); contextInstance=$HealthId; name=$pack.Name; id=$pack.Id; version=$pack.Version }
        }
    }
} finally {
    $env:SCOM_USERNAME = $previousUser
    $env:SCOM_PASSWORD = $previousPassword
}
