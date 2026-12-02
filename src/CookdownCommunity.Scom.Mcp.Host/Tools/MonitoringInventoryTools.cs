using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Text.Json;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public sealed class MonitoringInventoryTools(IAuthorisedScomConnection connection)
{
    internal const string ToolName = "scom_find_monitoring_inventory";
    internal const string HelpLimitPlaceholder = "[inventory page limit]";
    internal static readonly string[] MatchModes = ["exact", "prefix", "contains"];
    internal static readonly string[] InventoryTypes = ["server", "disk", "iisSite", "database", "any"];
    internal static readonly string LimitDescription = FormattableString.Invariant(
        $"Return up to limit distinct rows per page across all roles. The default is {MonitoringInventoryLimits.Default} and the allowed range is {MonitoringInventoryLimits.Minimum}–{MonitoringInventoryLimits.Maximum}.");
    internal static readonly string Description =
        "Find monitored computers by short or qualified name. With withinObjectId, find evidenced descendants grouped by role. " +
        "Without type, search Windows and Linux/UNIX servers in the estate, or any monitored class under a root. " +
        "Use exact names by default. Follow nextCursor with the same search criteria and check coverage before concluding a match is unique or absent. " +
        LimitDescription + HelpTools.DetailHint;

    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    [McpServerTool(Name = ToolName, Title = "Find monitoring inventory",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult FindMonitoringInventory(
        [Description("Optional literal object name. Server search uses both the discovered short and fully qualified name.")] string? query = null,
        [Description("Optional case-insensitive name match mode. Defaults to exact.")] string? match = null,
        [Description("Optional class family. Defaults to server in the estate or any under a root.")] string? type = null,
        [Description("Optional monitored-object GUID. Search only evidenced descendants of this root.")] string? withinObjectId = null,
        [Description("Optional maximum distinct rows across roles on this page.")] int? limit = null,
        [Description("Opaque nextCursor from a previous page of the same search.")] string? cursor = null)
    {
        var mode = match ?? "exact";
        if (Array.IndexOf(MatchModes, mode) < 0)
        {
            return Failure("match must be exact, prefix or contains.");
        }

        var selectedType = type ?? (withinObjectId is null ? "server" : "any");
        if (Array.IndexOf(InventoryTypes, selectedType) < 0)
        {
            return Failure("type must be server, disk, iisSite, database or any.");
        }

        if (withinObjectId is not null && !Guid.TryParse(withinObjectId, out _))
        {
            return Failure("withinObjectId must be a monitored-object GUID.");
        }

        if (cursor is not null && !Guid.TryParseExact(cursor, "N", out _))
        {
            return Failure("cursor must be the returned nextCursor. Start a fresh search without cursor.");
        }

        var pageSize = limit ?? MonitoringInventoryLimits.Default;
        if (pageSize is < MonitoringInventoryLimits.Minimum or > MonitoringInventoryLimits.Maximum)
        {
            return InvalidLimit();
        }

        var criteria = new InventoryCriteria(query, mode, selectedType, withinObjectId is null ? null : Guid.Parse(withinObjectId));
        try
        {
            // Story 028, FR-006: a resume never starts a first connect and never runs twice.
            var inventory = cursor is null
                ? connection.UseManagementGroup(group => group.Objects.FindMonitoringInventory(criteria, pageSize, null))
                : connection.UseManagementGroup(group => group.Objects.FindMonitoringInventory(
                    criteria, pageSize, Guid.ParseExact(cursor, "N")), existingOnly: true);
            return inventory is null
                ? Failure("The inventory cursor expired or is unavailable. Start a fresh search without cursor.")
                : ToolResults.Structured(JsonSerializer.SerializeToElement(new { inventory }, ResultJson));
        }
        catch (Exception ex)
        {
            return Failure(ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message);
        }
    }

    internal static CallToolResult? ValidateWireTypes(IDictionary<string, JsonElement> arguments)
    {
        foreach (var name in new[] { "query", "match", "type", "withinObjectId", "cursor" })
        {
            if (arguments.TryGetValue(name, out var value) && value.ValueKind is not (JsonValueKind.String or JsonValueKind.Null))
            {
                return Failure(name == "cursor"
                    ? "cursor must be the returned nextCursor. Start a fresh search without cursor."
                    : name + " must be a string.");
            }
        }

        return arguments.TryGetValue("limit", out var limit) && limit.ValueKind != JsonValueKind.Null &&
            (limit.ValueKind != JsonValueKind.Number || !limit.TryGetInt32(out _))
            ? InvalidLimit()
            : null;
    }

    private static CallToolResult InvalidLimit() => Failure(FormattableString.Invariant(
        $"limit must be an integer from {MonitoringInventoryLimits.Minimum} to {MonitoringInventoryLimits.Maximum}."));

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });
}
