using System;
using System.ComponentModel;
using System.Globalization;
using System.Threading;
using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Warehouse;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using CookdownCommunity.Scom.Mcp.Core.Time;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using ModelContextProtocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>Historical performance reads from the SQL data warehouse.</summary>
[McpServerToolType]
internal sealed class WarehousePerformanceTools
{
    internal const string ToolName = "scom_get_performance_series";

    private readonly WarehousePerformanceRepository _repository;

    public WarehousePerformanceTools(WarehousePerformanceRepository repository) => _repository = repository;

    internal static void RegisterServices(IServiceCollection services, IConfiguration configuration)
    {
        services.AddSingleton(provider => new DataWarehouseLocator(
            provider.GetRequiredService<IAuthorisedScomConnection>(),
            configuration["DW_CONNECTION_STRING"],
            provider.GetRequiredService<ILogger<DataWarehouseLocator>>()));
        services.AddSingleton(provider => new WarehousePerformanceRepository(
            provider.GetRequiredService<DataWarehouseLocator>(),
            ReadDuration(configuration, "DW_TIMEOUT", TimeSpan.FromMinutes(1)),
            ReadDuration(configuration, "RAW_RETENTION", DataResolutionSelector.DefaultRawRetention),
            ReadDuration(configuration, "HOURLY_RETENTION", DataResolutionSelector.DefaultHourlyRetention),
            provider.GetRequiredService<ILogger<WarehousePerformanceRepository>>()));
    }

    [McpServerTool(
        Name = ToolName,
        Title = "Get SCOM performance history",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Read historical performance samples from the SCOM SQL data warehouse by counter name. " +
        "Auto picks raw, hourly or daily data based on the requested window and configured retention. " +
        "For recent operational samples by object ID and series ID, use scom_get_performance_data." + HelpTools.DetailHint)]
    public async Task<PerformanceQueryResult> GetPerformanceSeriesAsync(
        [Description("Counter name, e.g. '% Processor Time', 'Available MBytes', '% Free Space'.")]
        string counterName,
        [Description("Performance object name, e.g. 'Processor', 'Memory', 'LogicalDisk'. Omit to match any.")]
        string? objectName = null,
        [Description("Instance name, e.g. '_Total' or 'C:'. Omit to match all instances.")]
        string? instanceName = null,
        [Description("Restrict to a SCOM entity path or display name, e.g. 'SQL01.contoso.com'.")]
        string? entity = null,
        [Description("How many hours back to read. Defaults to 24, capped at ten years.")]
        int? lookbackHours = null,
        [Description("Aggregation level: Auto (default), Raw, Hourly or Daily.")]
        DataResolution resolution = DataResolution.Auto,
        [Description("Aggregate for Hourly or Daily data: Average (default), Minimum or Maximum.")]
        SummaryValueType summaryValueType = SummaryValueType.Average,
        [Description("Total samples across all series. Defaults to 1000, capped at 5000. Truncation keeps the newest samples.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(counterName))
        {
            throw new McpException("A counter name is required.");
        }

        if (!Enum.IsDefined(typeof(DataResolution), resolution))
        {
            throw new McpException("resolution must be Auto, Raw, Hourly or Daily.");
        }

        if (!Enum.IsDefined(typeof(SummaryValueType), summaryValueType))
        {
            throw new McpException("summaryValueType must be Average, Minimum or Maximum.");
        }

        var hours = LookbackWindow.ClampOrDefault(lookbackHours, defaultHours: 24);
        var toUtc = DateTime.UtcNow;
        try
        {
            return await _repository.GetSeriesAsync(counterName, objectName, instanceName, entity,
                toUtc.AddHours(-hours), toUtc, resolution, summaryValueType, ResultLimits.ClampSamples(limit),
                cancellationToken).ConfigureAwait(false);
        }
        catch (WarehouseReadException ex)
        {
            // Expose only the warehouse diagnosis, never the underlying provider exception or override.
            throw new McpException(ex.Message);
        }
        catch (ScomConnectionLostException ex)
        {
            throw new McpException(ex.Message);
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            throw new McpException(ScomSdkResolver.NotFoundMessage);
        }
    }

    private static TimeSpan ReadDuration(IConfiguration configuration, string key, TimeSpan fallback)
    {
        var configured = configuration[key];
        if (string.IsNullOrWhiteSpace(configured))
        {
            return fallback;
        }

        if (!TimeSpan.TryParse(configured, CultureInfo.InvariantCulture, out var value))
        {
            throw new McpException($"SCOM_{key} must be a duration such as 00:01:00 or 10.00:00:00. Correct the host setting and restart.");
        }

        return value;
    }
}
