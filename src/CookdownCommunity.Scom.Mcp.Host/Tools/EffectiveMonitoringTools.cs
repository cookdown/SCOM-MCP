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
public sealed class EffectiveMonitoringTools(IAuthorisedScomConnection connection)
{
    internal const string ToolName = "scom_get_object_effective_monitoring";

    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    internal static string Description => FormattableString.Invariant(
        $"Read applicable rules and every monitor-tree node for one object. Each row includes the pack default, effective Enabled resolved by SCOM, and its winning override when present. Return overridden, unknown, disabled and enabled rows in that order, up to limit ({EffectiveMonitoringLimits.Minimum}–{EffectiveMonitoringLimits.Maximum}, default {EffectiveMonitoringLimits.Default}), with counts over all workflows. ") +
        "Each monitor has monitorType. Aggregate and dependency monitors roll up other monitors. Discoveries are omitted. Call again with each hosted object's ID. Monitoring levels such as onEssentialMonitoring are unknown with the raw values. A false settingsEstablished identifies incomplete settings. Enabled describes configuration only. A count of zero Enabled overrides leaves thresholds and intervals unverified." + HelpTools.DetailHint;

    [McpServerTool(Name = ToolName, Title = "Get object effective monitoring",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult GetEffectiveMonitoring(
        [Description("Required. The monitored object's GUID, for example an alert's source.id.")] string objectId,
        [Description("Optional. Maximum returned workflows. Omit or pass null to use the advertised default.")] int? limit = null)
    {
        if (!Guid.TryParse(objectId, out var id))
        {
            return InvalidId();
        }

        var effectiveLimit = limit ?? EffectiveMonitoringLimits.Default;
        if (effectiveLimit is < EffectiveMonitoringLimits.Minimum or > EffectiveMonitoringLimits.Maximum)
        {
            return InvalidLimit();
        }

        try
        {
            var effectiveMonitoring = connection.UseManagementGroup(c => c.Objects.GetEffectiveMonitoring(id, effectiveLimit));
            return effectiveMonitoring is null
                ? Failure($"No object has ID {id:D}.")
                : ToolResults.Structured(JsonSerializer.SerializeToElement(new { effectiveMonitoring }, ResultJson));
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

        return null;
    }

    internal static CallToolResult InvalidId() => Failure("objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not.");

    private static CallToolResult InvalidLimit() => Failure(FormattableString.Invariant(
        $"limit must be an integer from {EffectiveMonitoringLimits.Minimum} to {EffectiveMonitoringLimits.Maximum}."));

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });
}
