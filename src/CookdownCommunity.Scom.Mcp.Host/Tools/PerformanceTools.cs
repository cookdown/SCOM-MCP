using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_list_performance_counters</c>. Exactly one member is present.
/// </summary>
public sealed class PerformanceCountersResult
{
    [JsonPropertyName("counters")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public PerformanceCounterList? Counters { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

/// <summary>
/// Structured result of <c>scom_get_performance_data</c>. Exactly one member is present.
/// </summary>
public sealed class PerformanceDataResult
{
    [JsonPropertyName("data")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public PerformanceData? Data { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

[McpServerToolType]
public sealed class PerformanceTools
{
    /// <summary>The <c>objectId</c> error, story 007's text.</summary>
    internal const string ObjectIdError = "objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not.";

    /// <summary>The <c>seriesId</c> error (story 013 contract).</summary>
    internal const string SeriesIdError = "seriesId must be a series GUID from scom_list_performance_counters.";

    /// <summary>The <c>from</c> or <c>to</c> error; <c>{0}</c> is the input's name (story 013 contract).</summary>
    internal const string TimeErrorFormat = "{0} must be an ISO 8601 time in UTC ending in Z, for example 2026-11-19T10:00:00Z.";

    /// <summary>The error when <c>from</c> is after <c>to</c> (story 013 contract).</summary>
    internal const string OrderError = "from must not be later than to.";

    /// <summary>The error when <c>to</c> is after now (story 013 contract).</summary>
    internal const string FutureError = "to must not be later than now. Leave it out to end the window now.";

    /// <summary>The <c>bucket</c> error (story 013 contract).</summary>
    internal const string BucketError = "bucket must be auto, 5m, 15m, 1h or 1d.";

    private static readonly string[] ScopeValues =
    {
        PerformanceCounterScope.Object,
        PerformanceCounterScope.Computer,
    };

    private static readonly string[] BucketValues =
    {
        PerformanceBucket.Auto,
        PerformanceBucket.FiveMinutes,
        PerformanceBucket.FifteenMinutes,
        PerformanceBucket.OneHour,
        PerformanceBucket.OneDay,
    };

    private readonly IAuthorisedScomConnection _connection;

    public PerformanceTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    // The bundled help and parameter descriptions follow PerformanceCounterLimits.
    [McpServerTool(
        Name = "scom_list_performance_counters",
        Title = "List performance counters",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Discover collected performance series, owners and recent sample counts for an object or its computer. Pass a series ID and its owner object ID to scom_get_performance_data for its history." + HelpTools.DetailHint)]
    public PerformanceCountersResult ListPerformanceCounters(
        [Description("Required. The monitored object's GUID, for example an alert's source.id. The alert's own id is not an object ID.")] string objectId,
        [Description("Optional. object (this object alone) or computer (its computer and every object on it). Default: object.")] string? scope = null,
        [Description("Optional. Keeps the counters whose object, counter or instance name contains this text, ignoring case, for example memory. 1 to 256 characters.")] string? nameFilter = null,
        [Description("Optional. The most counters to return, 1 to 200. Default: 50.")] int? limit = null)
    {
        // The checks run in the contract's order, all before SCOM: objectId, scope, nameFilter, limit.
        if (!Guid.TryParse(objectId, out var guid))
        {
            return new PerformanceCountersResult { Error = "objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not." };
        }

        var scopeValue = PerformanceCounterScope.Object;
        if (scope is not null)
        {
            var match = ScopeValues.FirstOrDefault(v => string.Equals(v, scope, StringComparison.OrdinalIgnoreCase));
            if (match is null)
            {
                return new PerformanceCountersResult { Error = "scope must be object or computer." };
            }

            scopeValue = match;
        }

        if (nameFilter is not null
            && (nameFilter.Length < 1 || nameFilter.Length > PerformanceCounterLimits.MaximumNameFilterLength || nameFilter.Any(char.IsControl)))
        {
            return new PerformanceCountersResult { Error = "nameFilter must be 1 to " + PerformanceCounterLimits.MaximumNameFilterLength + " characters, with no control characters." };
        }

        var rowLimit = limit ?? PerformanceCounterLimits.DefaultLimit;
        if (rowLimit < 1 || rowLimit > PerformanceCounterLimits.MaximumLimit)
        {
            return new PerformanceCountersResult { Error = "limit must be from 1 to " + PerformanceCounterLimits.MaximumLimit + "." };
        }

        try
        {
            var list = _connection.UseManagementGroup(c => c.Performance.ListPerformanceCounters(guid, scopeValue, nameFilter, rowLimit));

            return list is null
                ? new PerformanceCountersResult { Error = "No object has ID " + guid.ToString("D") + "." }
                : new PerformanceCountersResult { Counters = list };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new PerformanceCountersResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new PerformanceCountersResult { Error = ex.Message };
        }
    }

    internal const string DataToolName = "scom_get_performance_data";

    /// <summary>
    /// The advertised form only: date, T, time with optional seconds and fraction, then Z or an offset.
    /// ASCII digits only, and anchored with <c>\z</c> so a trailing newline is refused too.
    /// </summary>
    private static readonly System.Text.RegularExpressions.Regex Iso8601Utc = new(
        @"^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}(:[0-9]{2}(\.[0-9]{1,7})?)?(Z|[+-][0-9]{2}:[0-9]{2})\z",
        System.Text.RegularExpressions.RegexOptions.CultureInvariant);

    private static readonly string DefaultWindowUnderflowError = string.Format(CultureInfo.InvariantCulture,
        "With from omitted, to must be at least {0} hours after 0001-01-01T00:00:00Z. Pass from as well.",
        PerformanceDataLimits.DefaultWindowHours);

    // The selection description names no limit; the bundled help carries the detail. The numbers 24
    // and 200 in the parameter descriptions repeat
    // PerformanceDataLimits (DefaultWindowHours and MaximumPoints): attribute text must be a
    // compile-time string (story 013 plan, Complexity Tracking).
    [McpServerTool(
        Name = DataToolName,
        Title = "Get performance data",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Read one performance series' history for its owning object as a summary, time buckets and gaps. Pass the owner object ID and series ID that scom_list_performance_counters lists." + HelpTools.DetailHint)]
    public PerformanceDataResult GetPerformanceData(
        [Description("Required. The GUID of the object that owns the series, as scom_list_performance_counters lists it.")] string objectId,
        [Description("Required. The counter's series ID from scom_list_performance_counters.")] string seriesId,
        [Description("Optional. The window's start, ISO 8601 UTC with Z or +00:00, for example 2026-11-19T10:00:00Z. Default: 24 hours before to.")] string? from = null,
        [Description("Optional. The window's end, ISO 8601 UTC with Z or +00:00, no later than now. Default: now.")] string? to = null,
        [Description("Optional. auto, 5m, 15m, 1h or 1d. Default: auto, which picks the bucket from the collection interval. A bucket that would give more than 200 points is widened.")] string? bucket = null)
    {
        // The checks run in the contract's order, all before SCOM (research R2): objectId, seriesId,
        // from, to, the window, then bucket.
        if (!Guid.TryParse(objectId, out var objectGuid))
        {
            return new PerformanceDataResult { Error = ObjectIdError };
        }

        if (!Guid.TryParse(seriesId, out var seriesGuid))
        {
            return new PerformanceDataResult { Error = SeriesIdError };
        }

        DateTime? fromUtc = null;
        if (from is not null)
        {
            if (!TryParseUtc(from, out var parsed))
            {
                return new PerformanceDataResult { Error = string.Format(CultureInfo.InvariantCulture, TimeErrorFormat, "from") };
            }

            fromUtc = parsed;
        }

        DateTime? toUtc = null;
        if (to is not null)
        {
            if (!TryParseUtc(to, out var parsed))
            {
                return new PerformanceDataResult { Error = string.Format(CultureInfo.InvariantCulture, TimeErrorFormat, "to") };
            }

            toUtc = parsed;
        }

        // One clock for the default window, the future check, the retention check and mayStillArrive.
        var now = DateTime.UtcNow;
        var windowTo = toUtc ?? now;
        var defaultSpan = TimeSpan.FromHours(PerformanceDataLimits.DefaultWindowHours);
        if (fromUtc is null && windowTo.Ticks < defaultSpan.Ticks)
        {
            // The default start would fall before DateTime.MinValue.
            return new PerformanceDataResult { Error = DefaultWindowUnderflowError };
        }

        var windowFrom = fromUtc ?? windowTo - defaultSpan;

        if (windowFrom > windowTo)
        {
            return new PerformanceDataResult { Error = OrderError };
        }

        if (windowTo > now)
        {
            return new PerformanceDataResult { Error = FutureError };
        }

        var bucketValue = PerformanceBucket.Auto;
        if (bucket is not null)
        {
            var match = BucketValues.FirstOrDefault(v => string.Equals(v, bucket, StringComparison.OrdinalIgnoreCase));
            if (match is null)
            {
                return new PerformanceDataResult { Error = BucketError };
            }

            bucketValue = match;
        }

        var request = new PerformanceDataRequest(objectGuid, seriesGuid, windowFrom, windowTo, bucketValue, now);

        try
        {
            var outcome = _connection.UseManagementGroup(c => c.Performance.GetPerformanceData(request));
            return ToResult(outcome, request);
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new PerformanceDataResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new PerformanceDataResult { Error = ex.Message };
        }
    }

    /// <summary>
    /// Wire types checked before the SDK binder, in the handler's order, so a missing or wrong-typed
    /// input returns the handler's structured <c>error</c> instead of an MCP error (story 013 FR-004).
    /// </summary>
    internal static CallToolResult? ValidateWireTypes(IDictionary<string, JsonElement> arguments)
    {
        if (!arguments.TryGetValue("objectId", out var objectId) || objectId.ValueKind != JsonValueKind.String)
        {
            return InvalidObjectId();
        }

        if (!arguments.TryGetValue("seriesId", out var seriesId) || seriesId.ValueKind != JsonValueKind.String)
        {
            return Failure(SeriesIdError);
        }

        foreach (var name in new[] { "from", "to" })
        {
            if (!IsOptionalString(arguments, name))
            {
                return Failure(string.Format(CultureInfo.InvariantCulture, TimeErrorFormat, name));
            }
        }

        return IsOptionalString(arguments, "bucket") ? null : Failure(BucketError);
    }

    /// <summary>The handler's result for a missing or malformed <c>objectId</c>.</summary>
    internal static CallToolResult InvalidObjectId() => Failure(ObjectIdError);

    private static bool IsOptionalString(IDictionary<string, JsonElement> arguments, string name) =>
        !arguments.TryGetValue(name, out var value) || value.ValueKind is JsonValueKind.String or JsonValueKind.Null;

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });

    /// <summary>
    /// R2: an ISO 8601 time through <see cref="DateTimeOffset"/> with
    /// <see cref="DateTimeStyles.RoundtripKind"/>, with an offset of zero written as <c>Z</c> or
    /// <c>+00:00</c>. A time with no offset is refused too: <see cref="DateTimeOffset"/> would take the
    /// machine's offset for it, which is zero on a UTC machine, so the parse is repeated as a
    /// <see cref="DateTime"/>, whose kind stays <see cref="DateTimeKind.Unspecified"/> without one.
    /// </summary>
    private static bool TryParseUtc(string text, out DateTime value)
    {
        value = default;
        // Only the advertised ISO 8601 form reaches the parser, so a culture-shaped string such as
        // "11/01/2026 01:00:00 GMT" is refused rather than read as a date.
        if (!Iso8601Utc.IsMatch(text)
            || !DateTimeOffset.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var parsed)
            || parsed.Offset != TimeSpan.Zero
            || !DateTime.TryParse(text, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out var plain)
            || plain.Kind == DateTimeKind.Unspecified)
        {
            return false;
        }

        value = parsed.UtcDateTime;
        return true;
    }

    /// <summary>R12: the data, or the contract's error text for each outcome kind.</summary>
    private static PerformanceDataResult ToResult(PerformanceDataOutcome outcome, PerformanceDataRequest request)
    {
        switch (outcome.Kind)
        {
            case PerformanceDataOutcome.KindData:
                return new PerformanceDataResult { Data = outcome.Data };

            case PerformanceDataOutcome.NoObject:
                return new PerformanceDataResult { Error = "No object has ID " + request.ObjectId.ToString("D") + "." };

            case PerformanceDataOutcome.NoSeries:
                return new PerformanceDataResult { Error = "No performance series has ID " + request.SeriesId.ToString("D") + ", or it is not visible to this account." };

            case PerformanceDataOutcome.WrongOwner:
                var owner = outcome.OwnerId.GetValueOrDefault().ToString("D");
                return new PerformanceDataResult
                {
                    Error = outcome.OwnerDisplayName is null
                        ? "Series " + request.SeriesId.ToString("D") + " belongs to object " + owner + ", not " + request.ObjectId.ToString("D") + ". Call again with that objectId."
                        : "Series " + request.SeriesId.ToString("D") + " belongs to object " + owner + " (" + outcome.OwnerDisplayName + "), not " + request.ObjectId.ToString("D") + ". Call again with that objectId.",
                };

            case PerformanceDataOutcome.OverRetention:
                var kept = outcome.RetentionDays.GetValueOrDefault().ToString(CultureInfo.InvariantCulture);
                return new PerformanceDataResult { Error = "The window is " + Days(outcome.WindowDays) + " days; SCOM keeps " + kept + " days of performance data. Ask for " + kept + " days or less." };

            case PerformanceDataOutcome.NoBucketFits:
                return new PerformanceDataResult { Error = NoBucketFitsError(outcome.WindowDays, request.To) };

            default:
                throw new InvalidOperationException("Unknown performance data outcome '" + outcome.Kind + "'.");
        }
    }

    /// <summary>
    /// The no-bucket-fits text with a retry that always fits. The closed window touches one daily
    /// bucket per UTC day it covers, so for the requested end the earliest start is the start of the
    /// UTC day <see cref="PerformanceDataLimits.MaximumPoints"/> minus one days before the end's day
    /// (an exact 200-day window touches 201 daily buckets).
    /// </summary>
    private static string NoBucketFitsError(double? windowDays, DateTime to)
    {
        var maximum = PerformanceDataLimits.MaximumPoints;
        var endDay = new DateTime(to.Ticks - (to.Ticks % TimeSpan.TicksPerDay), DateTimeKind.Utc);
        var earliest = endDay.AddDays(-(maximum - 1));
        // The to is named in the text, because when the caller omitted it the end was this call's now,
        // and a retry after the next UTC midnight would move the end day.
        return string.Format(CultureInfo.InvariantCulture,
            "The window is {0} days, which touches more than {1} daily buckets. Ask for a window of {3} days or less, or pass to {4:yyyy-MM-dd'T'HH:mm:ss'Z'} with a from of {2:yyyy-MM-dd'T'HH:mm:ss'Z'} or later.",
            Days(windowDays), maximum, earliest, maximum - 1, to);
    }

    /// <summary>A window's length in days with one decimal place, invariant culture.</summary>
    private static string Days(double? days) => days.GetValueOrDefault().ToString("0.0", CultureInfo.InvariantCulture);
}
