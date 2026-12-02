using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using System.Threading;
using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using Microsoft.Extensions.Logging;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Warehouse;

/// <summary>Reads raw or aggregated performance samples from a SCOM data warehouse.</summary>
public sealed class WarehousePerformanceRepository : IDisposable
{
    private readonly DataWarehouseLocator _locator;
    private readonly int _commandTimeoutSeconds;
    private readonly TimeSpan _rawRetention;
    private readonly TimeSpan _hourlyRetention;
    private readonly ILogger<WarehousePerformanceRepository> _logger;
    private readonly WarehouseReadGate _readGate = new(TimeSpan.FromMinutes(5));

    public WarehousePerformanceRepository(
        DataWarehouseLocator locator, TimeSpan commandTimeout, TimeSpan rawRetention, TimeSpan hourlyRetention,
        ILogger<WarehousePerformanceRepository> logger)
    {
        _locator = locator;
        _commandTimeoutSeconds = (int)Math.Min(int.MaxValue, Math.Max(1, commandTimeout.TotalSeconds));
        _rawRetention = rawRetention;
        _hourlyRetention = hourlyRetention;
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
        var effective = DataResolutionSelector.Select(resolution, toUtc - fromUtc, _rawRetention, _hourlyRetention);
        var sql = PerformanceQueryBuilder.Build(effective, summaryValueType);
        var rows = await _readGate.RunAsync(async token =>
        {
            var connectionString = _locator.GetConnectionString(token);
            token.ThrowIfCancellationRequested();

            using var connection = new SqlConnection(connectionString);
            using var command = new SqlCommand(sql, connection) { CommandTimeout = _commandTimeoutSeconds };
            // One extra row detects truncation without a second query.
            command.Parameters.Add("@limit", SqlDbType.Int).Value = limit + 1;
            command.Parameters.Add("@fromUtc", SqlDbType.DateTime).Value = fromUtc;
            command.Parameters.Add("@toUtc", SqlDbType.DateTime).Value = toUtc;
            command.Parameters.Add("@counterName", SqlDbType.NVarChar, 256).Value = counterName;
            command.Parameters.Add("@objectName", SqlDbType.NVarChar, 256).Value = AsDbValue(objectName);
            command.Parameters.Add("@instanceName", SqlDbType.NVarChar, 256).Value = AsDbValue(instanceName);
            command.Parameters.Add("@entity", SqlDbType.NVarChar, 512).Value = AsDbValue(entity);

            var opened = false;
            try
            {
                _logger.LogDebug("Opening a SQL connection for warehouse performance history.");
                await connection.OpenAsync(token).ConfigureAwait(false);
                opened = true;
                token.ThrowIfCancellationRequested();
                _logger.LogDebug("Executing a SQL command for warehouse performance history.");
                return await ReadRowsAsync(command, token).ConfigureAwait(false);
            }
            catch (SqlException ex)
            {
                token.ThrowIfCancellationRequested();
                throw DescribeFailure(ex, connection.DataSource, connection.Database, opened);
            }
        }, cancellationToken).ConfigureAwait(false);

        return WarehousePerformanceRows.Group(rows, fromUtc, toUtc, effective, summaryValueType, limit);
    }

    public void Dispose() => _readGate.Dispose();

    private static async Task<List<WarehousePerformanceRow>> ReadRowsAsync(SqlCommand command, CancellationToken cancellationToken)
    {
        using var reader = await command.ExecuteReaderAsync(cancellationToken).ConfigureAwait(false);
        var rows = new List<WarehousePerformanceRow>();
        while (await reader.ReadAsync(cancellationToken).ConfigureAwait(false))
        {
            rows.Add(new WarehousePerformanceRow(
                entity: ReadNullableString(reader, 0) ?? string.Empty,
                entityPath: ReadNullableString(reader, 1),
                objectName: ReadNullableString(reader, 2) ?? string.Empty,
                counterName: ReadNullableString(reader, 3) ?? string.Empty,
                instanceName: ReadNullableString(reader, 4),
                timestampUtc: DateTime.SpecifyKind(reader.GetDateTime(5), DateTimeKind.Utc),
                value: reader.GetDouble(6)));
        }

        return rows;
    }

    private static WarehouseReadException DescribeFailure(SqlException exception, string server, string database, bool opened)
    {
        var accessReason = exception.Number switch
        {
            229 or 230 or 297 or 300 => $"The SQL account cannot read from the SCOM data warehouse '{database}' on '{server}'.",
            4060 or 916 => $"The SQL account cannot open the SCOM data warehouse database '{database}' on '{server}'.",
            18456 => $"SQL Server on '{server}' rejected the warehouse login.",
            _ => null,
        };

        if (accessReason is not null)
        {
            return new WarehouseReadException(accessReason +
                $" Ask a DBA to verify the SQL login and its 'OpsMgrReader' role on '{database}'." +
                " For integrated SQL, use the Windows account running this host. SDK tools remain available under the configured SCOM identity." +
                " This host will retry the warehouse after five minutes or after a restart.",
                isAccessDenied: true, innerException: exception);
        }

        var message = exception.Number switch
        {
            2 or 53 or 40615 => $"The SCOM data warehouse server '{server}' is unreachable. Check the server name, network and SQL Server availability, then try again.",
            -2 or 258 when !opened => $"The connection to SCOM data warehouse server '{server}' timed out. Verify the SQL target and network, then try again.",
            -2 or 258 => $"The query against SCOM data warehouse '{database}' on '{server}' timed out. Shorten the window or choose Hourly or Daily.",
            208 => $"The expected SCOM reporting views are unavailable in '{database}' on '{server}'. Verify that reporting is deployed and the database is correct.",
            _ => FormattableString.Invariant($"The SCOM data warehouse query failed with SQL Server error {exception.Number}. Check warehouse availability and SQL Server diagnostics, then try again."),
        };

        return new WarehouseReadException(message, innerException: exception);
    }

    private static object AsDbValue(string? value) => string.IsNullOrWhiteSpace(value) ? DBNull.Value : value!;

    private static string? ReadNullableString(SqlDataReader reader, int ordinal) =>
        reader.IsDBNull(ordinal) ? null : reader.GetString(ordinal);
}
