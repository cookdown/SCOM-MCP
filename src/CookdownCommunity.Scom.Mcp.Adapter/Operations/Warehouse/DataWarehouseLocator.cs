using System;
using System.Data.SqlClient;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Warehouse;

/// <summary>Resolves the configured warehouse or discovers it through the authorised SCOM connection.</summary>
public sealed class DataWarehouseLocator
{
    private const string WarehouseClassName = "Microsoft.SystemCenter.DataWarehouse";

    private readonly IAuthorisedScomConnection _connection;
    private readonly string? _configuredConnectionString;
    private readonly ILogger<DataWarehouseLocator> _logger;
    private readonly object _discoveryLock = new();
    private string? _cachedConnectionString;

    public DataWarehouseLocator(
        IAuthorisedScomConnection connection, string? configuredConnectionString, ILogger<DataWarehouseLocator> logger)
    {
        _connection = connection;
        _configuredConnectionString = configuredConnectionString;
        _logger = logger;
    }

    internal string GetConnectionString(CancellationToken cancellationToken)
    {
        lock (_discoveryLock)
        {
            cancellationToken.ThrowIfCancellationRequested();
            return _cachedConnectionString ??= string.IsNullOrWhiteSpace(_configuredConnectionString)
                ? DiscoverThroughScom()
                : ValidateOverride(_configuredConnectionString!);
        }
    }

    private string DiscoverThroughScom()
    {
        _logger.LogDebug("Discovering the SCOM data warehouse through the management group.");
        return _connection.UseManagementGroup(Discover);
    }

    private static string ValidateOverride(string connectionString)
    {
        try
        {
            return new SqlConnectionStringBuilder(connectionString).ConnectionString;
        }
        catch (ArgumentException)
        {
            // The parser may quote the offending key. Keep all override text out of errors.
            throw new WarehouseReadException("SCOM_DW_CONNECTION_STRING is invalid. Check the configured SQL connection string and restart the host.");
        }
    }

    private static string Discover(ManagementGroupConnection connection)
    {
        // Reading the warehouse instance works for an ordinary SCOM operator. Reading the
        // equivalent administration setting requires SCOM administrator permissions.
        var group = connection.Group;
        var warehouseClass = group.EntityTypes
            .GetClasses(new ManagementPackClassCriteria($"Name = '{WarehouseClassName}'"))
            .FirstOrDefault();

        if (warehouseClass is null)
        {
            throw new WarehouseReadException(
                $"This management group has no {WarehouseClassName} class. Verify that reporting is deployed, or set SCOM_DW_CONNECTION_STRING.");
        }

        var warehouse = group.EntityObjects
            .GetObjectReader<MonitoringObject>(warehouseClass, ObjectQueryOptions.Default)
            .FirstOrDefault();

        if (warehouse is null)
        {
            throw new WarehouseReadException(
                "No data warehouse instance is visible in this management group. Verify that reporting is deployed and that the SCOM account can see the warehouse, or set SCOM_DW_CONNECTION_STRING.");
        }

        return new SqlConnectionStringBuilder
        {
            DataSource = ReadProperty(warehouse, "MainDatabaseServerName"),
            InitialCatalog = ReadProperty(warehouse, "MainDatabaseName"),
            // The SDK can have its own credential. Integrated SQL uses the process identity.
            IntegratedSecurity = true,
            ApplicationName = "Cookdown SCOM MCP",
            ConnectTimeout = 15,
        }.ConnectionString;
    }

    private static string ReadProperty(MonitoringObject warehouse, string propertyName)
    {
        var property = warehouse.GetProperties()
            .FirstOrDefault(item => string.Equals(item.Name, propertyName, StringComparison.OrdinalIgnoreCase));
        var value = property is null ? null : warehouse[property]?.ToString();
        if (string.IsNullOrWhiteSpace(value))
        {
            throw new WarehouseReadException(
                $"The data warehouse instance has no value for '{propertyName}'. Check the reporting configuration or set SCOM_DW_CONNECTION_STRING.");
        }

        return value!;
    }
}
