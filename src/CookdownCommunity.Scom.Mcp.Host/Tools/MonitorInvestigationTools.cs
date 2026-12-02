using System;
using System.ComponentModel;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using CookdownCommunity.Scom.Mcp.Core.Paging;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public sealed class MonitorInvestigationTools(IAuthorisedScomConnection connection)
{
    private const string EntityDescription = "A monitored object ID from scom_find_objects, a display name, a path or an FQDN. Use an ID when a name is ambiguous.";
    private const string LimitDescription = "Most rows to return, 1 to 500. Defaults to 50.";

    [McpServerTool(Name = "scom_find_objects", Title = "Find monitored objects",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    [Description("Search the visible SCOM estate by name, path, class, health and maintenance status. " +
        "Use a returned object ID with scom_get_object, scom_get_health or scom_get_state_changes. Narrow the search if truncated." + HelpTools.DetailHint)]
    public CallToolResult FindObjects(
        CancellationToken cancellationToken,
        [Description("Literal substring of the display name, internal name or path.")] string? nameContains = null,
        [Description("Literal substring of the path.")] string? pathContains = null,
        [Description("A class display or internal name. Exact matches take precedence over literal substring matches.")] string? className = null,
        [Description("Health state codes. 0 Uninitialized, 1 Success, 2 Warning, 3 Error. Omit for all states.")] int[]? healthStates = null,
        [Description("Only objects whose maintenance status equals this value.")] bool? inMaintenanceMode = null,
        [Description("Include instances of classes derived from the matched classes. Defaults to true.")] bool includeDerived = true,
        [Description(LimitDescription)] int? limit = null)
    {
        if (limit is < 1 or > ResultLimits.MaxLimit)
        {
            return Failure("limit must be from 1 to 500.");
        }

        if (healthStates?.Any(state => state is < 0 or > 3) == true)
        {
            return Failure("healthStates must contain integers from 0 (Uninitialized) to 3 (Error).");
        }

        return Read(objects => objects.FindObjects(nameContains, pathContains, className, healthStates, inMaintenanceMode,
            includeDerived, limit ?? ResultLimits.DefaultLimit, cancellationToken), cancellationToken);
    }

    [McpServerTool(Name = "scom_get_health", Title = "Get local monitor hierarchy",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    [Description("Read the selected object's stored Health Explorer hierarchy with monitor states and depths. " +
        "By default it prunes Success branches. Set includeHealthy for all local branches. " +
        "Use scom_get_object_health_tree to follow unhealthy dependency roll-ups to other objects." + HelpTools.DetailHint)]
    public CallToolResult GetHealth(
        [Description(EntityDescription)] string entity,
        CancellationToken cancellationToken,
        [Description("Include healthy monitors and their children. Defaults to false.")] bool includeHealthy = false,
        [Description("Maximum depth below root (depth 0), 0 to 50. Defaults to 10.")] int? maxDepth = null,
        [Description(LimitDescription)] int? limit = null)
    {
        if (string.IsNullOrWhiteSpace(entity))
        {
            return Failure("entity must be an object ID, display name or path.");
        }

        if (maxDepth is < 0 or > 50)
        {
            return Failure("maxDepth must be from 0 to 50.");
        }

        if (limit is < 1 or > ResultLimits.MaxLimit)
        {
            return Failure("limit must be from 1 to 500.");
        }

        return Read(objects => objects.GetLocalMonitorTree(entity, includeHealthy, maxDepth ?? 10,
            limit ?? ResultLimits.DefaultLimit, cancellationToken), cancellationToken);
    }

    [McpServerTool(Name = "scom_get_state_changes", Title = "Get monitor state changes",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    [Description("Read stored transitions per monitor on one object, newest first. Use a monitor ID or name to include a recovered monitor. " +
        "By default selects monitors currently outside Success. At most 20 matching monitors are read. " +
        "Use the monitor IDs and recorded changes to investigate flapping when the object's top-level health stays the same." + HelpTools.DetailHint)]
    public CallToolResult GetStateChanges(
        [Description(EntityDescription)] string entity,
        CancellationToken cancellationToken,
        [Description("The exact monitor GUID. Use raisedBy.id from a monitor alert or a monitor ID from a health tree.")] string? monitorId = null,
        [Description("Literal substring of the monitor's display or internal name. Supply either this or monitorId.")] string? monitorNameContains = null,
        [Description("Hours of stored history to search, 1 to 87600. Defaults to 168. SCOM grooming determines available coverage.")] int? withinHours = null,
        [Description(LimitDescription)] int? limit = null)
    {
        if (string.IsNullOrWhiteSpace(entity))
        {
            return Failure("entity must be an object ID, display name or path.");
        }

        Guid? monitor = null;
        if (monitorId is not null)
        {
            if (!Guid.TryParse(monitorId, out var id) || id == Guid.Empty || !string.IsNullOrWhiteSpace(monitorNameContains))
            {
                return Failure("Give a monitor GUID in monitorId or use monitorNameContains alone.");
            }

            monitor = id;
        }

        if (withinHours is < 1 or > AlertSearchFilters.MaximumLookbackHours)
        {
            return Failure("withinHours must be from 1 to 87600.");
        }

        if (limit is < 1 or > ResultLimits.MaxLimit)
        {
            return Failure("limit must be from 1 to 500.");
        }

        var monitorName = string.IsNullOrWhiteSpace(monitorNameContains) ? null : monitorNameContains!.Trim();
        return Read(objects => objects.GetMonitorStateHistory(entity, monitor, monitorName, withinHours ?? 168,
            limit ?? ResultLimits.DefaultLimit, cancellationToken), cancellationToken);
    }

    private CallToolResult Read<TResult>(Func<IObjectOperations, TResult> callback, CancellationToken cancellationToken)
    {
        try
        {
            return ToolResults.Structured(connection.UseManagementGroup(group => callback(group.Objects))!);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return Failure(ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message);
        }
    }

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error }, isError: true);
}
