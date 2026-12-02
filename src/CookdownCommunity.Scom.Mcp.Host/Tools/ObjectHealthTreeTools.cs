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
public sealed class ObjectHealthTreeTools(IAuthorisedScomConnection connection)
{
    internal const string ToolName = "scom_get_object_health_tree";
    internal const string HelpLimitPlaceholder = "[health tree limit]";
    private const string ObjectIdDescription =
        "Use the object's GUID, such as alert.source.id. The alert's own id is not an object ID.";
    private static readonly string LimitRange = FormattableString.Invariant(
        $"an integer from {HealthTreeLimits.Minimum} to {HealthTreeLimits.Maximum}");
    internal static readonly string LimitDescription = FormattableString.Invariant(
        $"Retain at most limit nodes, including the root. Pass {LimitRange}. Omit limit or pass null for {HealthTreeLimits.Default}.");
    internal static readonly string Description =
        "Trace an object's stored Warning and Error health from its top monitor. Follow aggregate children and cross dependency roll-ups to member objects. " +
        ObjectIdDescription + " Success and Uninitialized branches are skipped. " +
        "A roll-up that stays Success is never opened, including a BestOf or Percentage roll-up with unhealthy members. " +
        "Each path ends at the deepest unhealthy monitor observed or at a cut. A cut leaves the branch below it unknown. " +
        "complete is false if a branch was cut or required facts are missing. States are stored SCOM values read during the call, " +
        "with readAt marking the start. The tool does not recalculate health or identify a cause. " + LimitDescription + HelpTools.DetailHint;

    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    [McpServerTool(Name = ToolName, Title = "Get object health tree",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult GetObjectHealthTree(
        [Description("Required. " + ObjectIdDescription)] string objectId,
        [Description("Optional maximum nodes, including the root.")] int? limit = null)
    {
        if (!Guid.TryParse(objectId, out var id))
        {
            return InvalidId();
        }

        var nodeLimit = limit ?? HealthTreeLimits.Default;
        if (nodeLimit is < HealthTreeLimits.Minimum or > HealthTreeLimits.Maximum)
        {
            return InvalidLimit();
        }

        try
        {
            var objectHealthTree = connection.UseManagementGroup(group => group.Objects.GetObjectHealthTree(id, nodeLimit));
            return objectHealthTree is null
                ? Failure($"No object has ID {id:D}.")
                : ToolResults.Structured(JsonSerializer.SerializeToElement(new { objectHealthTree }, ResultJson));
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

        return arguments.TryGetValue("limit", out var limit) && limit.ValueKind != JsonValueKind.Null &&
            (limit.ValueKind != JsonValueKind.Number || !limit.TryGetInt32(out _))
            ? InvalidLimit()
            : null;
    }

    internal static CallToolResult InvalidId() => Failure(ObjectTools.InvalidObjectIdMessage);

    private static CallToolResult InvalidLimit() => Failure("limit must be " + LimitRange + ".");

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });
}
