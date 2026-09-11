using System;
using System.Data.SqlClient;
using System.Linq;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using CookdownCommunity.Scom.Mcp.Options;
using CookdownCommunity.Scom.Mcp.Scom;

namespace CookdownCommunity.Scom.Mcp.DataWarehouse;

/// <summary>
/// Discovers the SCOM data warehouse through the management group.
/// </summary>
/// <remarks>
/// Read from the <c>Microsoft.SystemCenter.DataWarehouse</c> instance, which needs only
/// ordinary read permission. The obvious alternative,
/// <c>Administration.Settings.GetDefaultValue</c>, requires SCOM administrator rights and so
/// fails for exactly the read-only operator this server expects to be. Cached for the process
/// lifetime: the warehouse does not move and discovery costs a round trip.
/// </remarks>
public sealed class DataWarehouseLocator : IDataWarehouseLocator
{
    private const string DataWarehouseClassName = "Microsoft.SystemCenter.DataWarehouse";

    private readonly IScomConnection _connection;
    private readonly ScomOptions _options;
    private readonly ILogger<DataWarehouseLocator> _logger;
    private readonly object _sync = new object();

    private string? _cached;

    public DataWarehouseLocator(
        IScomConnection connection,
        IOptions<ScomOptions> options,
        ILogger<DataWarehouseLocator> logger)
    {
        _connection = connection;
        _options = options.Value;
        _logger = logger;
    }

    public string GetConnectionString()
    {
        if (!string.IsNullOrWhiteSpace(_options.DataWarehouseConnectionString))
        {
            return _options.DataWarehouseConnectionString!;
        }

        if (_cached is not null)
        {
            return _cached;
        }

        lock (_sync)
        {
            return _cached ??= Discover();
        }
    }

    private string Discover()
    {
        _logger.LogInformation("Discovering the SCOM data warehouse through the management group.");

        var managementGroup = _connection.ManagementGroup;

        var dataWarehouseClass = managementGroup.EntityTypes
            .GetClasses(new ManagementPackClassCriteria($"Name = '{DataWarehouseClassName}'"))
            .FirstOrDefault();

        if (dataWarehouseClass is null)
        {
            throw new DataWarehouseNotFoundException(
                $"The {DataWarehouseClassName} class is not present in this management group, " +
                "so the data warehouse could not be discovered. Set Scom:DataWarehouseConnectionString to override.");
        }

        var dataWarehouse = managementGroup.EntityObjects
            .GetObjectReader<MonitoringObject>(dataWarehouseClass, ObjectQueryOptions.Default)
            .FirstOrDefault();

        if (dataWarehouse is null)
        {
            throw new DataWarehouseNotFoundException(
                "No data warehouse instance was found. Either reporting is not deployed, or the " +
                "current user cannot see the instance. Set Scom:DataWarehouseConnectionString to override.");
        }

        var server = ReadProperty(dataWarehouse, "MainDatabaseServerName");
        var database = ReadProperty(dataWarehouse, "MainDatabaseName");

        _logger.LogInformation(
            "Discovered data warehouse {Database} on {Server}.", database, server);

        // Integrated Security is the point: queried as the invoking user, no credential held.
        var builder = new SqlConnectionStringBuilder
        {
            DataSource = server,
            InitialCatalog = database,
            IntegratedSecurity = true,
            ApplicationName = "Cookdown SCOM MCP",
            ConnectTimeout = 15,
        };

        return builder.ConnectionString;
    }

    private static string ReadProperty(MonitoringObject entity, string propertyName)
    {
        var property = entity.GetProperties()
            .FirstOrDefault(p => string.Equals(p.Name, propertyName, StringComparison.OrdinalIgnoreCase));

        if (property is null)
        {
            throw new DataWarehouseNotFoundException(
                $"The data warehouse instance has no '{propertyName}' property.");
        }

        var value = entity[property]?.ToString();

        if (string.IsNullOrWhiteSpace(value))
        {
            throw new DataWarehouseNotFoundException(
                $"The data warehouse instance's '{propertyName}' property is empty.");
        }

        return value!;
    }
}
