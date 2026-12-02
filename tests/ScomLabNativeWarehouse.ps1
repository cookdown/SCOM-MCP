# Independent native reference for the signed-candidate warehouse acceptance checks.

function New-ScomLabNativeWarehouseConnectionString([string] $Server, [string] $Database, [string] $Override) {
    if ([bool]$Server -ne [bool]$Database) { throw 'Provide both native SQL server and database.' }
    if ($Server) {
        $settings = [System.Data.SqlClient.SqlConnectionStringBuilder]::new()
        $settings['Data Source'] = $Server
        $settings['Initial Catalog'] = $Database
        $settings['Integrated Security'] = $true
        $settings['Connect Timeout'] = 15
    } else {
        if ([string]::IsNullOrWhiteSpace($Override)) { throw 'Provide the native SQL target or an integrated warehouse override.' }
        $settings = [System.Data.SqlClient.SqlConnectionStringBuilder]::new($Override)
    }

    if (-not $settings['Integrated Security'] -or $settings['User ID'] -or $settings['Password'] -or
        -not $settings['Data Source'] -or -not $settings['Initial Catalog']) {
        throw 'Native warehouse checks require a named SQL server and database with integrated Windows authentication.'
    }

    if (-not [string]::IsNullOrWhiteSpace($Override) -and $Server) {
        $configured = [System.Data.SqlClient.SqlConnectionStringBuilder]::new($Override)
        if (-not $configured['Integrated Security'] -or $configured['User ID'] -or $configured['Password'] -or
            $configured['Data Source'] -ine $Server -or $configured['Initial Catalog'] -ine $Database) {
            throw 'The candidate override and explicit native SQL target must match.'
        }
        $settings = $configured
    }

    if ($settings['Connect Timeout'] -eq 0 -or $settings['Connect Timeout'] -gt 30) { $settings['Connect Timeout'] = 30 }
    $settings.ConnectionString
}

function Test-ScomLabWarehouseSampleParity($History, [long[]] $NativeNewestTicks, [int] $Limit, [scriptblock] $GetNativeMultiplicity) {
    $requested = [Collections.Generic.Dictionary[string, object]]::new([StringComparer]::Ordinal)
    $seriesKeys = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $timestamps = [Collections.Generic.List[long]]::new()
    foreach ($series in $History.series) {
        if ($series.entity -isnot [string] -or $series.objectName -isnot [string] -or $series.counterName -isnot [string] -or
            ($null -ne $series.entityPath -and $series.entityPath -isnot [string]) -or
            ($null -ne $series.instanceName -and $series.instanceName -isnot [string]) -or
            $series.samples.Count -eq 0) { return $false }

        $identity = @($series.entity, $series.entityPath, $series.objectName, $series.counterName, $series.instanceName)
        if (-not $seriesKeys.Add((ConvertTo-Json -InputObject $identity -Compress))) { return $false }
        $previous = [long]::MinValue
        foreach ($sample in $series.samples) {
            if ($null -eq $sample.timestampUtc -or $null -eq $sample.value -or
                $sample.value.GetType() -notin @([double], [single], [decimal], [int], [long])) { return $false }
            $utc = ([DateTimeOffset] $sample.timestampUtc).UtcDateTime
            $value = [double] $sample.value
            if (-not [double]::IsFinite($value) -or $utc.Ticks -lt $previous) { return $false }
            $previous = $utc.Ticks
            $timestamps.Add($utc.Ticks)

            $key = ConvertTo-Json -InputObject ($identity + @($utc.Ticks, $value)) -Compress
            if ($requested.ContainsKey($key)) {
                $requested[$key].count++
            } else {
                $requested.Add($key, @{ identity = $identity; utc = $utc; value = $value; count = 1 })
            }
        }
    }

    $expected = @($NativeNewestTicks | Select-Object -First $Limit)
    $observed = @($timestamps | Sort-Object -Descending)
    if ($expected.Count -eq 0 -or $History.sampleCount -ne $expected.Count -or
        $History.truncated -ne ($NativeNewestTicks.Count -gt $Limit) -or ($expected -join ',') -cne ($observed -join ',')) {
        return $false
    }

    # The warehouse tool orders globally by timestamp. At its limit, equivalent timestamps can
    # select different rows. Require the top timestamp multiset and native multiplicity for each
    # exact sample, without expecting SQL to choose a particular order among tied rows.
    foreach ($row in $requested.Values) {
        if ((& $GetNativeMultiplicity $row) -lt $row.count) { return $false }
    }
    $true
}

function Add-ScomLabNativeParameter($Command, [string] $Name, [System.Data.SqlDbType] $Type, $Value, [int] $Size = 0) {
    $parameter = $Command.Parameters.Add($Name, $Type, $Size)
    $parameter.Value = if ($null -eq $Value) { [DBNull]::Value } else { $Value }
}

function Test-ScomLabNativeWarehouse([string] $ConnectionString, $History, [hashtable] $Arguments) {
    # Source names are constant. Bind every value independently of the candidate query builder.
    $source = switch -CaseSensitive ($History.resolution) {
        'Raw' { @{ view = 'Perf.vPerfRaw'; value = 'SampleValue' } }
        'Hourly' { @{ view = 'Perf.vPerfHourly'; value = 'MinValue' } }
        'Daily' { @{ view = 'Perf.vPerfDaily'; value = 'MaxValue' } }
        default { throw 'Unexpected native comparison resolution.' }
    }
    $selection = @"
FROM $($source.view) AS perf
JOIN vManagedEntity AS entity ON entity.ManagedEntityRowId = perf.ManagedEntityRowId
JOIN vPerformanceRuleInstance AS inst ON inst.PerformanceRuleInstanceRowId = perf.PerformanceRuleInstanceRowId
JOIN vPerformanceRule AS perfRule ON perfRule.RuleRowId = inst.RuleRowId
WHERE perf.DateTime >= @start AND perf.DateTime < @finish
  AND perfRule.CounterName = @counter
  AND (@object IS NULL OR perfRule.ObjectName = @object)
  AND (@instance IS NULL OR inst.InstanceName = @instance)
  AND (@entity IS NULL OR entity.ManagedEntityDefaultName = @entity OR entity.Path = @entity)
"@
    $connection = [System.Data.SqlClient.SqlConnection]::new($ConnectionString)
    $command = $connection.CreateCommand()
    try {
        $connection.Open()
        $command.CommandTimeout = 30
        Add-ScomLabNativeParameter $command '@start' DateTime ([DateTimeOffset] $History.fromUtc).UtcDateTime
        Add-ScomLabNativeParameter $command '@finish' DateTime ([DateTimeOffset] $History.toUtc).UtcDateTime
        Add-ScomLabNativeParameter $command '@counter' NVarChar $Arguments.counterName 256
        Add-ScomLabNativeParameter $command '@object' NVarChar $Arguments.objectName 256
        Add-ScomLabNativeParameter $command '@instance' NVarChar $Arguments.instanceName 256
        Add-ScomLabNativeParameter $command '@entity' NVarChar $Arguments.entity 512
        Add-ScomLabNativeParameter $command '@top' Int ($Arguments.limit + 1)

        $command.CommandText = "SELECT TOP (@top) perf.DateTime`n$selection`nORDER BY perf.DateTime DESC;"
        $nativeTimes = [Collections.Generic.List[long]]::new()
        $reader = $command.ExecuteReader()
        try {
            while ($reader.Read()) { $nativeTimes.Add($reader.GetDateTime(0).Ticks) }
        } finally {
            $reader.Dispose()
        }

        # Compare projected text ordinally and keep SQL NULL distinct from an empty path or instance.
        $fields = @(
            "COALESCE(CONVERT(nvarchar(max), entity.ManagedEntityDefaultName), N'')"
            'CONVERT(nvarchar(max), entity.Path)'
            "COALESCE(CONVERT(nvarchar(max), perfRule.ObjectName), N'')"
            "COALESCE(CONVERT(nvarchar(max), perfRule.CounterName), N'')"
            'CONVERT(nvarchar(max), inst.InstanceName)'
        )
        $identityPredicates = for ($i = 0; $i -lt $fields.Count; $i++) {
            $field = $fields[$i]
            "  AND (($field IS NULL AND @key$i IS NULL) OR ($field COLLATE Latin1_General_100_BIN2 = @key$i COLLATE Latin1_General_100_BIN2 AND DATALENGTH($field) = DATALENGTH(@key$i)))"
        }
        $identitySql = $identityPredicates -join "`n"
        $command.CommandText = @"
SELECT COUNT_BIG(*) FROM (
    SELECT TOP (@top) 1 AS matchedRow
    $selection
    AND perf.DateTime = @sampleTime AND perf.$($source.value) = @sampleValue
    $identitySql
) AS matched;
"@
        $baseParameterCount = $command.Parameters.Count
        Test-ScomLabWarehouseSampleParity $History $nativeTimes.ToArray() $Arguments.limit {
            param($row)
            # Do not count beyond the number the candidate returned for this exact value.
            $command.Parameters['@top'].Value = $row.count
            Add-ScomLabNativeParameter $command '@sampleTime' DateTime $row.utc
            Add-ScomLabNativeParameter $command '@sampleValue' Float $row.value
            for ($j = 0; $j -lt $row.identity.Count; $j++) {
                Add-ScomLabNativeParameter $command "@key$j" NVarChar $row.identity[$j] -1
            }
            try { $command.ExecuteScalar() }
            finally {
                while ($command.Parameters.Count -gt $baseParameterCount) {
                    $command.Parameters.RemoveAt($command.Parameters.Count - 1)
                }
            }
        }
    } finally {
        $command.Dispose()
        $connection.Dispose()
    }
}
