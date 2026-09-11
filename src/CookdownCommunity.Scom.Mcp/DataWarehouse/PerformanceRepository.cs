using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using CookdownCommunity.Scom.Mcp.Options;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Performance;

namespace CookdownCommunity.Scom.Mcp.DataWarehouse;

/// <summary>Reads performance data from the SCOM data warehouse.</summary>
public interface IPerformanceRepository
{
    /// <summary>Runs a performance query and groups the rows into series.</summary>
    Task<PerformanceQueryResult> GetSeriesAsync(
        string counterName,
        string? objectName,
        string? instanceName,
        string? entity,
        DateTime fromUtc,
        DateTime toUtc,
        DataResolution resolution,
        SummaryValueType summaryValueType,
        int limit,
        CancellationToken cancellationToken);
}

/// <inheritdoc />
public sealed class PerformanceRepository : IPerformanceRepository
{
    private readonly IDataWarehouseLocator _locator;
    private readonly ScomOptions _options;
    private readonly ILogger<PerformanceRepository> _logger;

    public PerformanceRepository(
        IDataWarehouseLocator locator,
        IOptions<ScomOptions> options,
        ILogger<PerformanceRepository> logger)
    {
        _locator = locator;
        _options = options.Value;
        _logger = logger;
    }

    public async Task<PerformanceQueryResult> GetSeriesAsync(
        string counterName,
        string? objectName,
        string? instanceName,
        string? entity,
        DateTime fromUtc,
        DateTime toUtc,
        DataResolution resolution,
        SummaryValueType summaryValueType,
        int limit,
        CancellationToken cancellationToken)
    {
        var effective = DataResolutionSelector.Select(
            resolution,
            DateTime.UtcNow - fromUtc,
            _options.RawDataRetention,
            _options.HourlyDataRetention);

        var sql = PerformanceQueryBuilder.Build(effective, summaryValueType);

        // One extra row tells us the limit was hit without a second COUNT(*) round trip.
        var fetch = limit + 1;

        _logger.LogDebug(
            "Querying {Resolution} performance data for counter {CounterName} between {FromUtc} and {ToUtc}.",
            effective, counterName, fromUtc, toUtc);

        var rows = new List<Row>();
        var connectionString = _locator.GetConnectionString();

        using (var connection = new SqlConnection(connectionString))
        using (var command = new SqlCommand(sql, connection))
        {
            // Never 0: SqlCommand reads that as "wait forever".
            command.CommandTimeout = Math.Max(
                1, (int)_options.DataWarehouseQueryTimeout.TotalSeconds);

            command.Parameters.Add("@limit", SqlDbType.Int).Value = fetch;
            command.Parameters.Add("@fromUtc", SqlDbType.DateTime).Value = fromUtc;
            command.Parameters.Add("@toUtc", SqlDbType.DateTime).Value = toUtc;
            command.Parameters.Add("@counterName", SqlDbType.NVarChar, 256).Value = counterName;
            command.Parameters.Add("@objectName", SqlDbType.NVarChar, 256).Value = AsDbValue(objectName);
            command.Parameters.Add("@instanceName", SqlDbType.NVarChar, 256).Value = AsDbValue(instanceName);
            command.Parameters.Add("@entity", SqlDbType.NVarChar, 512).Value = AsDbValue(entity);

            try
            {
                await connection.OpenAsync(cancellationToken).ConfigureAwait(false);

                using var reader = await command.ExecuteReaderAsync(cancellationToken).ConfigureAwait(false);

                while (await reader.ReadAsync(cancellationToken).ConfigureAwait(false))
                {
                    // Every text column is nullable, including the entity's own display name.
                    // GetString would throw SqlNullValueException, which is not a SqlException
                    // and so sails past the mapping below, failing the query over one bad row.
                    rows.Add(new Row(
                        Entity: ReadString(reader, 0),
                        EntityPath: ReadNullableString(reader, 1),
                        ObjectName: ReadString(reader, 2),
                        CounterName: ReadString(reader, 3),
                        InstanceName: ReadNullableString(reader, 4),
                        TimestampUtc: DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc),
                        Value: reader.GetDouble(6)));
                }
            }
            catch (SqlException ex)
            {
                var builder = new SqlConnectionStringBuilder(connectionString);
                var described = DataWarehouseAccessException.TryDescribe(
                    ex, builder.DataSource, builder.InitialCatalog);

                if (described is null)
                {
                    throw;
                }

                _logger.LogError(ex, "Data warehouse query failed: {Reason}", described.Message);
                throw described;
            }
        }

        var truncated = rows.Count > limit;

        if (truncated)
        {
            rows.RemoveRange(limit, rows.Count - limit);
        }

        var series = rows
            .GroupBy(r => new { r.EntityPath, r.Entity, r.ObjectName, r.CounterName, r.InstanceName })
            .Select(g => new PerformanceSeries
            {
                Entity = g.Key.Entity,
                EntityPath = g.Key.EntityPath,
                ObjectName = g.Key.ObjectName,
                CounterName = g.Key.CounterName,
                InstanceName = g.Key.InstanceName,
                Samples = g
                    .OrderBy(r => r.TimestampUtc)
                    .Select(r => new PerformanceSample { TimestampUtc = r.TimestampUtc, Value = r.Value })
                    .ToList(),
            })
            // Rows arrive newest-first, so grouping order would follow whichever series
            // reported last.
            .OrderBy(s => s.Entity, StringComparer.OrdinalIgnoreCase)
            .ThenBy(s => s.InstanceName, StringComparer.OrdinalIgnoreCase)
            .ToList();

        return new PerformanceQueryResult
        {
            Series = series,
            Resolution = effective,
            SummaryValueType = effective == DataResolution.Raw
                ? null
                : (SummaryValueType?)summaryValueType,
            FromUtc = fromUtc,
            ToUtc = toUtc,
            SampleCount = rows.Count,
            Truncated = truncated,
        };
    }

    private static object AsDbValue(string? value) =>
        string.IsNullOrWhiteSpace(value) ? DBNull.Value : value!;

    private static string ReadString(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? string.Empty : reader.GetString(ordinal);

    private static string? ReadNullableString(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? null : reader.GetString(ordinal);

    private readonly record struct Row(
        string Entity,
        string? EntityPath,
        string ObjectName,
        string CounterName,
        string? InstanceName,
        DateTime TimestampUtc,
        double Value);
}
