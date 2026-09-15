using System;
using System.ComponentModel;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Extensions.Logging;
using ModelContextProtocol;
using ModelContextProtocol.Server;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using CookdownCommunity.Scom.Mcp.Core.Time;
using CookdownCommunity.Scom.Mcp.DataWarehouse;

namespace CookdownCommunity.Scom.Mcp.Tools;

/// <summary>
/// Performance tools, served from the SCOM data warehouse.
/// </summary>
/// <remarks>
/// The warehouse pre-aggregates, so a month of data is a few hundred rows rather than a few
/// million, and it reaches back further than the operational database's retention.
/// </remarks>
[McpServerToolType]
public sealed class PerformanceTools
{
    private readonly IPerformanceRepository _repository;
    private readonly ILogger<PerformanceTools> _logger;

    public PerformanceTools(IPerformanceRepository repository, ILogger<PerformanceTools> logger)
    {
        _repository = repository;
        _logger = logger;
    }

    [McpServerTool(
        Name = "scom_get_performance_series",
        Title = "Get SCOM performance history",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description(
        "Read historical performance counter data from the SCOM data warehouse — for example CPU, " +
        "memory or disk trends for a server. Identify a metric by counter name, optionally narrowed " +
        "by performance object, instance and entity. The aggregation level is chosen automatically to " +
        "suit the window (raw samples for recent windows, hourly or daily further back), and the level " +
        "actually used is reported in 'resolution' because it changes how the values should be read: " +
        "hourly and daily rows are averages, minima or maxima over the bucket, not instantaneous samples.")]
    public async Task<PerformanceQueryResult> GetPerformanceSeriesAsync(
        [Description("Counter name, e.g. '% Processor Time', 'Available MBytes', '% Free Space'.")]
        string counterName,
        [Description("Performance object name, e.g. 'Processor', 'Memory', 'LogicalDisk'. Omit to match any.")]
        string? objectName = null,
        [Description("Instance name, e.g. '_Total' or 'C:'. Omit to match all instances.")]
        string? instanceName = null,
        [Description("Restrict to one entity, matched against its SCOM path or display name, e.g. 'SQL01.contoso.com'.")]
        string? entity = null,
        [Description("How many hours back to read. Defaults to 24, capped at ten years.")]
        int? lookbackHours = null,
        [Description("Aggregation level: Auto (default, recommended), Raw, Hourly or Daily.")]
        DataResolution resolution = DataResolution.Auto,
        [Description("Which aggregate to read when the level is Hourly or Daily. Defaults to Average.")]
        SummaryValueType summaryValueType = SummaryValueType.Average,
        [Description("Maximum samples to return across all series. Defaults to 1000, capped at 5000. When the cap is hit the most recent samples are kept, across every matching series.")]
        int? limit = null,
        CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(counterName))
        {
            throw new McpException("A counter name is required.");
        }

        var hours = LookbackWindow.ClampOrDefault(lookbackHours, defaultHours: 24);
        var toUtc = DateTime.UtcNow;
        var fromUtc = toUtc.AddHours(-hours);

        _logger.LogDebug(
            "Reading performance counter {CounterName} over the last {Hours} hours.", counterName, hours);

        return await _repository.GetSeriesAsync(
            counterName,
            objectName,
            instanceName,
            entity,
            fromUtc,
            toUtc,
            resolution,
            summaryValueType,
            ResultLimits.ClampSamples(limit),
            cancellationToken).ConfigureAwait(false);
    }
}
