#Requires -PSEdition Desktop
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[\w-]+$')][string] $Profile,
    [Parameter(Mandatory)][guid] $HealthId,
    [Parameter(Mandatory)][guid] $ComputerId,
    [ValidatePattern('^Cookdown\.[A-Za-z0-9.]+$')][string] $PackName='Cookdown.Lab.Story019.EffectiveMonitoring'
)
$ErrorActionPreference='Stop'
$checkout=(Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$levelNames=@('Microsoft.SystemCenter.OperationalDataReporting.SubmitOperationalDataFailed.Alert','Microsoft.SystemCenter.HealthService.Credentials.NotFound.Monitor')
function Hash-Json($Value) {
    $json=ConvertTo-Json -InputObject $Value -Compress -Depth 12
    $hash=[Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($json))).Replace('-','').ToLowerInvariant() }
    finally { $hash.Dispose() }
}
function Ordered-Result($Rows) {
    $ordered=[Collections.Generic.List[object]]::new()
    foreach ($row in $Rows){ $ordered.Add($row) }
    $ordered.Sort([Comparison[object]]{
        param($left,$right)
        $a=if ($left.override) {0} elseif ($left.effective -ceq 'unknown') {1} elseif ($left.effective -ceq 'disabled') {2} else {3}
        $b=if ($right.override) {0} elseif ($right.effective -ceq 'unknown') {1} elseif ($right.effective -ceq 'disabled') {2} else {3}
        if ($a -ne $b) { return [int]($a-$b) }
        if ([string]::IsNullOrEmpty($left.displayName) -ne [string]::IsNullOrEmpty($right.displayName)) {
            if ([string]::IsNullOrEmpty($left.displayName)) {return 1}; return -1
        }
        $d=[StringComparer]::OrdinalIgnoreCase.Compare([string]$left.displayName,[string]$right.displayName)
        if ($d) {return $d}
        $d=[StringComparer]::Ordinal.Compare([string]$left.name,[string]$right.name)
        if ($d) {return $d}
        return [StringComparer]::Ordinal.Compare([string]$left.id,[string]$right.id)
    })
    return $ordered.ToArray()
}
function Get-Counts($Rows,[int]$Limit) {
    $counts=[ordered]@{workflows=0;rules=0;monitors=0;enabled=0;disabled=0;unknown=0;overridden=0;returned=0}
    foreach ($row in $Rows) {
        $counts.workflows++; if ($row.kind -ceq 'rule') {$counts.rules++} else {$counts.monitors++}
        $counts[$row.effective]++
        if ($row.override) {$counts.overridden++}
    }
    $counts.returned=[Math]::Min($Limit,$counts.workflows)
    return $counts
}
function Get-TreeItems($Node) {
    if ($null -eq $Node) { return }
    if ($Node.Item) { $Node.Item }
    foreach ($child in $Node.ChildNodes) { Get-TreeItems $child }
}
function Get-Workflows($Item) {
    $rules=@($group.Monitoring.GetRules($Item,[Microsoft.EnterpriseManagement.Configuration.ManagementPackRuleCriteria]::Empty))
    $monitors=@(Get-TreeItems ($group.Monitoring.GetMonitorHierarchy($Item)) | Sort-Object Id -Unique)
    foreach ($kind in 'rule','monitor') {
        $names=[Collections.Generic.SortedDictionary[string,object]]::new([StringComparer]::Ordinal)
        $workflows=if ($kind -eq 'rule') {$rules} else {$monitors}
        foreach ($wf in $workflows) { $names.Add([string]$wf.Name,$wf) }
        foreach ($wf in $names.Values) { [pscustomobject]@{ kind=$kind; workflow=$wf } }
    }
}
function Resolve-Enabled($Item,$Workflow) {
    $set=$group.Overrides.GetResultantOverrides($Item,$Workflow)
    foreach ($prop in $set.ResultantPropertyOverrides.GetEnumerator()) {
        if ($prop.Key.ToString() -ceq 'Enabled') { return $prop.Value }
    }
}
function Pack-Ref($Pack) { return [ordered]@{name=[string]$Pack.Name;sealed=[bool]$Pack.Sealed} }
function Workflow-Row($Entry,$Enabled) {
    $wf=$Entry.workflow
    $row=[ordered]@{id=$wf.Id.ToString('D');kind=$Entry.kind}
    if ($Entry.kind -ceq 'monitor') {
        $row.monitorType=if ($wf -is [Microsoft.EnterpriseManagement.Configuration.ManagementPackUnitMonitor]) {'unit'}
            elseif ($wf -is [Microsoft.EnterpriseManagement.Configuration.ManagementPackAggregateMonitor]) {'aggregate'}
            elseif ($wf -is [Microsoft.EnterpriseManagement.Configuration.ManagementPackDependencyMonitor]) {'dependency'}
            else { throw "Unexpected monitor type: $($wf.GetType().FullName)" }
    }
    $row.name=[string]$wf.Name
    if (![string]::IsNullOrEmpty($wf.DisplayName)) { $row.displayName=[string]$wf.DisplayName }
    $row.managementPack=Pack-Ref ($wf.GetManagementPack())
    $row.defaultValue=$wf.Enabled.ToString()
    $row.effectiveValue=if ($null -eq $Enabled) {$row.defaultValue} else {[string]$Enabled.EffectiveValue}
    $row.effective=if ($row.effectiveValue -ieq 'true') {'enabled'} elseif ($row.effectiveValue -ieq 'false') {'disabled'} else {'unknown'}
    if ($row.effective -ceq 'unknown') {$row.unknownReason='monitoringLevel'}
    if ($null -ne $Enabled -and $Enabled.EffectiveOverride) {
        $winner=$Enabled.EffectiveOverride
        $row.override=[ordered]@{id=$winner.Id.ToString('D');name=[string]$winner.Name;managementPack=Pack-Ref ($winner.GetManagementPack())}
    }
    return [pscustomobject]$row
}
function Full-Oracle($Item,[int]$Limit) {
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $all=@(foreach ($entry in Get-Workflows $Item) { Workflow-Row $entry (Resolve-Enabled $Item $entry.workflow) })
    $rows=@(Ordered-Result $all)
    $clock.Stop()
    return [ordered]@{object=[ordered]@{id=$Item.Id.ToString('D');displayName=$Item.DisplayName};settingsEstablished=$true;
        fullResultantReads=$all.Count; elapsedMs=$clock.Elapsed.TotalMilliseconds; counts=Get-Counts $rows $Limit;
        rows=$rows; digest=Hash-Json $rows}
}
function Selected-Trace($Item,$Full) {
    $catalog=@(Get-Workflows $Item)
    $budget=[Diagnostics.Stopwatch]::StartNew()
    $stored=@($group.Overrides.GetOverrides())
    $storedMs=$budget.Elapsed.TotalMilliseconds
    $ids=[Collections.Generic.HashSet[guid]]::new()
    foreach($itemOverride in $stored) {
        foreach ($property in 'Rule','Monitor') {
            $value=$itemOverride.PSObject.Properties[$property]
            if ($value -and $value.Value) { [void]$ids.Add($value.Value.Id) }
        }
    }
    $selected=@(foreach ($entry in $catalog) {
        $wf=$entry.workflow
        if ($ids.Contains($wf.Id) -or $wf.Enabled.ToString() -notin 'true','false') { $entry }
    })
    $selectedIds=[Collections.Generic.HashSet[guid]]::new()
    $expectedById=@{}
    foreach ($row in $Full.rows) { $expectedById[$row.id]=$row }
    $position=0
    $trace=@(foreach ($entry in $selected) {
        $position++
        $wf=$entry.workflow
        [void]$selectedIds.Add($wf.Id)
        $elapsedBefore=$budget.Elapsed.TotalMilliseconds
        if ($elapsedBefore -ge 60000) { throw 'Healthy selected route unexpectedly exhausted the genuine 60 s budget.' }
        $clock=[Diagnostics.Stopwatch]::StartNew()
        $enabled=Resolve-Enabled $Item $wf
        $clock.Stop()
        $row=Workflow-Row $entry $enabled
        if ((Hash-Json $row) -cne (Hash-Json $expectedById[$row.id])) { throw "Unpaused selected read disagreed with full oracle: $($row.name)" }
        [ordered]@{ordinal=$position;id=$row.id;kind=$row.kind;name=$row.name;elapsedAtCheckMs=$elapsedBefore;
            readElapsedMs=$clock.Elapsed.TotalMilliseconds;hasNamedStored=$ids.Contains($wf.Id);defaultValue=$row.defaultValue;
            effectiveValue=$row.effectiveValue;winner=$row.override;observed='reached'}
    })
    $budget.Stop()
    # Calibrate the exact normal prefilter against the independently resolved remainder, including winning overrides.
    foreach ($entry in $catalog) {
        if ($selectedIds.Contains($entry.workflow.Id)) { continue }
        $unchanged=Workflow-Row $entry $null
        if ((Hash-Json $unchanged) -cne (Hash-Json $expectedById[$unchanged.id])) { throw "Prefilter skipped a resultant value or winner for $($unchanged.name)." }
    }
    if ($catalog.Count -ne $Full.rows.Count) {throw 'Applicable catalogue size changed.'}
    return [ordered]@{storedCount=$stored.Count;storedElapsedMs=$storedMs; totalOverridePhaseMs=$budget.Elapsed.TotalMilliseconds;
        reached=$trace.Count;unreached=0;budgetMs=60000;selected=$trace}
}
function Project-Boundary($Full,$Trace) {
    $levels=@($Trace.selected | Where-Object { $_.name -cin $levelNames })
    if ($levels.Count -ne 2 -or @($levels | Where-Object { $_.effectiveValue -cne 'onStandardMonitoring' -or
        $_.defaultValue -cne 'onEssentialMonitoring' -or !$_.winner -or $_.winner.managementPack.name -cne 'Microsoft.SystemCenter.OperationsManager.Internal' }).Count) {
        throw 'The two required monitoring-level values and winners were not established.'
    }
    if ($levels[0].name -cne $levelNames[0] -or $levels[0].winner.name -cne 'CategoryOverrideAlert' -or
        $levels[1].name -cne $levelNames[1] -or $levels[1].winner.name -cne 'CategoryOverrideCustom') { throw 'Monitoring-level winner identity changed.' }
    $boundary=1+[int]$levels[-1].ordinal
    $tail=@($Trace.selected | Where-Object { $_.ordinal -ge $boundary })
    if (!$tail.Count) {throw 'There is no selected read after both monitoring-level winners.'}
    $tailIds=@($tail | ForEach-Object { $_.id })
    $projected=@(foreach ($row in $Full.rows) {
        if ($row.id -notin $tailIds) { $row; continue }
        $updated=[ordered]@{}
        foreach ($prop in $row.PSObject.Properties) {
            if ($prop.Name -notin 'effective','effectiveValue','override','reason','unknownReason') { $updated[$prop.Name]=$prop.Value }
        }
        $updated.effective='unknown'; $updated.unknownReason='timedOut'
        [pscustomobject]$updated
    })
    $ordered=@(Ordered-Result $projected)
    $page=@($ordered | Select-Object -First 200)
    $visibility=@(for($i=0;$i -lt $page.Count;$i++) {
        if ($page[$i].id -in $tailIds -or $page[$i].name -cin $levelNames) {
            [ordered]@{rank=$i+1;id=$page[$i].id;name=$page[$i].name;unknownReason=$page[$i].unknownReason}
        }
    })
    if (!@($visibility | Where-Object { $_.id -in $tailIds }).Count -or @($visibility | Where-Object { $_.name -cin $levelNames }).Count -ne 2) {
        throw 'The proposed boundary cannot qualify both monitoring-level rows and a timed-out row in the first 200.'
    }
    return [ordered]@{kind='hypothetical suffix projection only; no pause or incomplete result observed';firstUnstarted=$tail[0];
        immediatelyPreceding=$Trace.selected[($boundary-2)];monitoringLevels=$levels;tail=$tail;
        projectionCountsAt200=Get-Counts $ordered 200;first200Ids=@($page | ForEach-Object id);projectedVisible=$visibility}
}

$config=@((Get-Content -Raw -LiteralPath (Join-Path $checkout ".claude/scom-$Profile.json") | ConvertFrom-Json).mcpServers.PSObject.Properties.Value)[0].env
if (!$config.SCOM_Scom__ManagementServer -or !$config.SCOM_USERNAME -or !$config.SCOM_PASSWORD) {throw 'Incomplete assigned lab profile.'}
$previousUser=$env:SCOM_USERNAME; $previousPassword=$env:SCOM_PASSWORD
try {
    $env:SCOM_USERNAME=$config.SCOM_USERNAME; $env:SCOM_PASSWORD=$config.SCOM_PASSWORD
    $result=& (Join-Path $checkout 'tools/scom/Invoke-ScomSdkProbe.ps1') -ManagementServer $config.SCOM_Scom__ManagementServer -Probe {
        param($group)
        $identity=$group.GetUserName()
        if (!$group.Name -or !$identity -or $identity -ine $config.SCOM_USERNAME) {throw "The SDK did not confirm the selected profile group and identity."}
        $start=[DateTime]::UtcNow
        $pack=@($group.ManagementPacks.GetManagementPacks([Microsoft.EnterpriseManagement.Configuration.ManagementPackCriteria]::new("Name = '$PackName'")))
        if ($pack.Count -ne 1 -or $pack[0].Sealed) { throw 'Assigned unsealed instance pack does not resolve uniquely.' }
        $eo=[Microsoft.EnterpriseManagement.IEntityObjectsManagement]
        $method=@($eo.GetMethods() | Where-Object { $_.Name -eq 'GetObject' -and $_.IsGenericMethodDefinition -and
            $_.GetParameters().Count -eq 2 -and $_.GetParameters()[0].ParameterType -eq [guid] })[0].MakeGenericMethod([Microsoft.EnterpriseManagement.Monitoring.PartialMonitoringObject])
        $options=[Microsoft.EnterpriseManagement.Common.ObjectQueryOptions]::Default
        $health=$method.Invoke($group.EntityObjects,[object[]]@($healthId,$options))
        $control=$method.Invoke($group.EntityObjects,[object[]]@($computerId,$options))
        $healthOracle=Full-Oracle $health 25
        $computerOracle=Full-Oracle $control 200
        $instance=@($healthOracle.rows | Where-Object { $_.managementPack.name -ceq $PackName })
        if ($instance.Count -ne 2 -or @($instance | Where-Object { $_.kind -cne 'rule' -or !$_.override -or
            $_.override.managementPack.name -cne $PackName -or $_.effectiveValue -ieq $_.defaultValue }).Count -or
            @($instance | Where-Object effective -eq 'enabled').Count -ne 1 -or @($instance | Where-Object effective -eq 'disabled').Count -ne 1) { throw 'Both opposite instance winners are required.' }
        $expectedWinners = @(
            @{ name='Microsoft.Windows.Server.10.0.Process.HealthStateSubscription.Rule'; kind='rule'; effective='enabled';
               winner='ProcessHealthStateSubscriptionDwhEnabledOverride'; pack='Microsoft.Windows.Server.2016.ProcessPortMonitoring' },
            @{ name='Microsoft.SystemCenter.HealthService.SCOMpercentageCPUTimeMonitor'; kind='monitor'; effective='disabled';
               winner='Microsoft.SystemCenter.HealthService.SCOMpercentageCPUTimeMonitor.DisableForManagementServer'; pack='Microsoft.SystemCenter.2007' }
        )
        if ($healthOracle.rows.Count -le 200 -or $computerOracle.rows.Count -ne 39 -or $computerOracle.counts.overridden -ne 0) {
            throw 'Expected more than 200 health-service workflows and the unoverridden 39-row computer control.'
        }
        $defaultPage = @($healthOracle.rows | Select-Object -First 25)
        foreach ($known in $expectedWinners) {
            $match = @($defaultPage | Where-Object { $_.name -ceq $known.name })
            if ($match.Count -ne 1 -or $match[0].kind -cne $known.kind -or $match[0].effective -cne $known.effective -or
                $match[0].override.name -cne $known.winner -or $match[0].override.managementPack.name -cne $known.pack) {
                throw "Named fixture override does not qualify in the default page: $($known.name)."
            }
        }
        $instanceIds = @($instance | ForEach-Object { $_.override.id })
        if (@($defaultPage | Where-Object { $_.override.id -cin $instanceIds }).Count -ne 2) {
            throw 'Both owned instance overrides must appear on the default page.'
        }
        $healthClass = @($group.EntityTypes.GetClasses([Microsoft.EnterpriseManagement.Configuration.ManagementPackClassCriteria]::new(
            "Name = 'Microsoft.SystemCenter.HealthService'")))
        if ($healthClass.Count -ne 1 -or !$health.IsInstanceOf($healthClass[0])) { throw 'The fixture target is not a HealthService.' }
        $storedWinners = @($pack[0].GetOverrides() | Where-Object { $_.Id.ToString('D') -cin $instanceIds })
        if ($storedWinners.Count -ne 2) { throw 'The owned pack must contain both recorded winning override IDs.' }
        foreach ($winner in $storedWinners) {
            if ($winner -isnot [Microsoft.EnterpriseManagement.Configuration.ManagementPackRulePropertyOverride] -or
                $winner.ContextInstance -ne $HealthId -or $winner.Context.Id -ne $healthClass[0].Id) {
                throw 'An owned winner is not a property override on the selected health-service instance.'
            }
        }

        $trace=Selected-Trace $health $healthOracle
        $boundary=Project-Boundary $healthOracle $trace
        $readIds=@($trace.selected | ForEach-Object { "$($_.kind)/$($_.id)" })
        $digests=[ordered]@{health=$healthOracle.digest;computer=$computerOracle.digest;selection=Hash-Json $readIds}
        [ordered]@{qualified=$true;profile=$Profile;group=$group.Name;
            identity=$identity;observedStartUtc=$start.ToString('o');observedEndUtc=[DateTime]::UtcNow.ToString('o');
            pack=[ordered]@{name=$PackName;id=$pack[0].Id.ToString('D');version=$pack[0].Version.ToString();sealed=$false};
            health=$healthOracle;computer=$computerOracle;normalHealthTrace=$trace;boundaryProjection=$boundary;digests=$digests}
    }
    ConvertTo-Json -InputObject $result -Depth 16
} finally {
    $env:SCOM_USERNAME=$previousUser; $env:SCOM_PASSWORD=$previousPassword
}
