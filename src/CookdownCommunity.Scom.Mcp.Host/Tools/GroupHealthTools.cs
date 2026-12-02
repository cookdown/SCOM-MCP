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
public sealed class GroupHealthTools(IAuthorisedScomConnection connection)
{
    internal const string ToolName = "scom_get_group_health";

    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    internal static string Description => FormattableString.Invariant(
        $"Count every visible direct member of a group without expanding nested groups. List Warning and Error members up to limit ({GroupHealthLimits.Minimum}–{GroupHealthLimits.Maximum}, default {GroupHealthLimits.Default}). ") +
        "Counts use SCOM SDK health names (Success, Warning, Error and Uninitialized) and record availability separately. " +
        "For the group's own health, use scom_get_object." + HelpTools.DetailHint;

    [McpServerTool(Name = ToolName, Title = "Get group health",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult GetGroupHealth(
        [Description("Required. The group's GUID, obtained from SCOM outside this server.")] string objectId,
        [Description("Optional. True returns the counts alone. Omit or pass null for false.")] bool? countsOnly = null,
        [Description("Optional. Maximum rows in the member list. See the advertised default and range. Omit or pass null to use the default.")] int? limit = null)
    {
        if (!Guid.TryParse(objectId, out var id))
        {
            return InvalidId();
        }

        var effectiveLimit = limit ?? GroupHealthLimits.Default;
        if (effectiveLimit is < GroupHealthLimits.Minimum or > GroupHealthLimits.Maximum)
        {
            return InvalidLimit();
        }

        try
        {
            var groupHealth = connection.UseManagementGroup(c => c.Objects.GetGroupHealth(id, countsOnly == true, effectiveLimit));
            return groupHealth is null
                ? Failure($"No object has ID {id:D}.")
                : ToolResults.Structured(JsonSerializer.SerializeToElement(new { groupHealth }, ResultJson));
        }
        catch (Exception ex)
        {
            return Failure(ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message);
        }
    }

    internal static CallToolResult? ValidateWireTypes(IDictionary<string, JsonElement> arguments)
    {
        if (!arguments.TryGetValue("objectId", out var id) || id.ValueKind != JsonValueKind.String)
        {
            return InvalidId();
        }

        if (arguments.TryGetValue("limit", out var limit) && limit.ValueKind != JsonValueKind.Null &&
            (limit.ValueKind != JsonValueKind.Number || !limit.TryGetInt32(out _)))
        {
            return InvalidLimit();
        }

        if (arguments.TryGetValue("countsOnly", out var countsOnly) &&
            countsOnly.ValueKind is not (JsonValueKind.Null or JsonValueKind.True or JsonValueKind.False))
        {
            return Failure("countsOnly must be true, false or null.");
        }

        return null;
    }

    internal static CallToolResult InvalidId() => Failure("objectId must be a group GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e.");

    private static CallToolResult InvalidLimit() => Failure(FormattableString.Invariant(
        $"limit must be an integer from {GroupHealthLimits.Minimum} to {GroupHealthLimits.Maximum}."));

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });
}
