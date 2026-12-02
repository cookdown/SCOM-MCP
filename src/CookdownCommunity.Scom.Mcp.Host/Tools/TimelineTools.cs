using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Linq;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_get_timeline</c>. Exactly one member is present.
/// </summary>
public sealed class TimelineToolResult
{
    [JsonPropertyName("timeline")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public TimelineResult? Timeline { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

[McpServerToolType]
public sealed class TimelineTools
{
    private static readonly string[] ChildrenValues =
    {
        TimelineTarget.Hosting,
        TimelineTarget.Containment,
        TimelineTarget.None,
    };

    private readonly IAuthorisedScomConnection _connection;

    public TimelineTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    // The bundled help and parameter descriptions follow TimelineLimits.
    [McpServerTool(
        Name = "scom_get_timeline",
        Title = "Get one object's timeline",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Read a bounded multi-source timeline around an alert or up to now for an object. Check per-source status and readAt." + HelpTools.DetailHint)]
    public TimelineToolResult GetTimeline(
        [Description("Give this or objectId. The alert's GUID; the window is centred on when it was raised.")] string? alertId = null,
        [Description("Give this or alertId. The monitored object's GUID, for example an alert's source.id; the window ends now.")] string? objectId = null,
        [Description("Optional. The window size in hours, 1 to 168. Default: 24.")] int? hours = null,
        [Description("Optional. hosting (the object and everything it hosts), containment (also what it contains) or none (the object alone). Default: hosting.")] string? children = null,
        [Description("Optional. The sources to read: any of alerts, events, stateChanges, maintenance and tasks, none repeated. Default, or an empty list: all five.")] string[]? include = null,
        [Description("Optional. The most entries per source, 1 to 200. Default: 50.")] int? limit = null)
    {
        var hasAlert = !string.IsNullOrWhiteSpace(alertId);
        var hasObject = !string.IsNullOrWhiteSpace(objectId);
        if (hasAlert == hasObject)
        {
            return new TimelineToolResult { Error = "Give exactly one of alertId (an alert's GUID) or objectId (an object's GUID, for example an alert's source.id)." };
        }

        Guid? alertGuid = null;
        Guid? objectGuid = null;
        if (hasAlert)
        {
            if (!Guid.TryParse(alertId, out var parsed))
            {
                return new TimelineToolResult { Error = "alertId must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e." };
            }

            alertGuid = parsed;
        }
        else
        {
            if (!Guid.TryParse(objectId, out var parsed))
            {
                return new TimelineToolResult { Error = "objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not." };
            }

            objectGuid = parsed;
        }

        var windowHours = hours ?? TimelineLimits.DefaultHours;
        if (windowHours < TimelineLimits.MinimumHours || windowHours > TimelineLimits.MaximumHours)
        {
            return new TimelineToolResult { Error = "hours must be from " + TimelineLimits.MinimumHours + " to " + TimelineLimits.MaximumHours + "." };
        }

        var childrenValue = TimelineTarget.Hosting;
        if (children is not null)
        {
            var match = ChildrenValues.FirstOrDefault(v => string.Equals(v, children, StringComparison.OrdinalIgnoreCase));
            if (match is null)
            {
                return new TimelineToolResult { Error = "children must be hosting, containment or none." };
            }

            childrenValue = match;
        }

        IReadOnlyList<string> sources = TimelineSourceSummary.AllSources;
        if (include is not null && include.Length > 0)
        {
            var chosen = new List<string>(include.Length);
            foreach (var value in include)
            {
                var match = TimelineSourceSummary.AllSources.FirstOrDefault(s => string.Equals(s, value, StringComparison.OrdinalIgnoreCase));
                if (match is null || chosen.Contains(match))
                {
                    return new TimelineToolResult { Error = "include may name alerts, events, stateChanges, maintenance and tasks, each at most once." };
                }

                chosen.Add(match);
            }

            sources = chosen.AsReadOnly();
        }

        var entryLimit = limit ?? TimelineLimits.DefaultLimit;
        if (entryLimit < 1 || entryLimit > TimelineLimits.MaximumLimit)
        {
            return new TimelineToolResult { Error = "limit must be from 1 to " + TimelineLimits.MaximumLimit + "." };
        }

        var request = new TimelineRequest(alertGuid, objectGuid, windowHours, childrenValue, sources, entryLimit, DateTime.UtcNow);

        try
        {
            var lookup = _connection.UseManagementGroup(c => c.Timeline.GetTimeline(request));

            return lookup.NotFound is not null
                ? new TimelineToolResult { Error = lookup.NotFound }
                : new TimelineToolResult { Timeline = lookup.Timeline };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new TimelineToolResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new TimelineToolResult { Error = ex.Message };
        }
    }
}
