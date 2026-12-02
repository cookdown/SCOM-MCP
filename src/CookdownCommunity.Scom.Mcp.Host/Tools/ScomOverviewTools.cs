using System;
using System.Collections.Generic;
using System.Text.Json;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public sealed class ScomOverviewTools(IAuthorisedScomConnection connection)
{
    internal const string ToolName = "scom_get_overview";
    internal const int DefaultHours = 24;
    internal const int MinimumHours = 1;
    internal const int MaximumHours = 168;
    internal const string HelpHoursPlaceholder = "[overview hours]";
    private static readonly string HoursRange = FormattableString.Invariant($"{MinimumHours} to {MaximumHours} whole hours");
    internal static readonly string HoursDescription = FormattableString.Invariant($"Use {HoursRange}. Omit hours or pass null for {DefaultHours} hours.");

    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    internal static readonly string Description =
        "Count open alerts in the management group as seen by the configured identity. Open includes all states except 255 (Closed), including custom states. " +
        "openRaisedSince counts only open alerts by raised time, at or after the echoed since. The cutoff is hours before the call. Last-modified time has no effect. " +
        HoursDescription + " openError counts severity 2 (Error, called Critical in the console) at any age or priority. " +
        "Counts are separate reads and do not share a snapshot. A sub-count can exceed open if alerts change between reads. " +
        "A failed count is omitted and named in unavailable, which distinguishes it from a successful zero. Use scom_find_alerts to list open alerts. " +
        "Use scom_list_recent_alerts with since to list alerts raised in the window, including Closed. Use scom_get_management_group_status for management servers and agents." +
        HelpTools.DetailHint;

    [McpServerTool(Name = ToolName, Title = "Get SCOM overview",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult GetOverview(
        [System.ComponentModel.Description("Optional lookback for openRaisedSince.")] int? hours = null)
    {
        var appliedHours = hours ?? DefaultHours;
        if (appliedHours is < MinimumHours or > MaximumHours)
        {
            return InvalidHours();
        }

        try
        {
            var scomOverview = connection.UseManagementGroup(c => c.Alerts.ReadOverview(appliedHours));
            return ToolResults.Structured(JsonSerializer.SerializeToElement(new { scomOverview }, ResultJson));
        }
        catch (Exception ex)
        {
            var error = ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message;
            return ToolResults.Structured(new { error });
        }
    }

    internal static CallToolResult? ValidateWireTypes(IDictionary<string, JsonElement> arguments)
    {
        if (arguments.TryGetValue("hours", out var hours) && hours.ValueKind != JsonValueKind.Null &&
            (hours.ValueKind != JsonValueKind.Number || !hours.TryGetInt32(out _)))
        {
            return InvalidHours();
        }

        return null;
    }

    private static CallToolResult InvalidHours() =>
        ToolResults.Structured(new { error = "hours must be " + HoursRange + "." });
}
