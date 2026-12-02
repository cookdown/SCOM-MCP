using System;
using System.ComponentModel;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_get_object</c>. Exactly one member is present.
/// </summary>
public sealed class ObjectDetailResult
{
    [JsonPropertyName("object")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public ObjectDetail? Object { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

[McpServerToolType]
public sealed class ObjectTools
{
    internal const string InvalidObjectIdMessage = "objectId must be an object GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's source.id is an object ID; the alert's own id is not.";

    private readonly IAuthorisedScomConnection _connection;

    public ObjectTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    // The numbers 10 and 50 repeat ObjectHistory.DefaultLimit and MaximumLimit: attribute text must
    // be a compile-time string (plan, complexity tracking).
    [McpServerTool(
        Name = "scom_get_object",
        Title = "Get one object",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Read current health and maintenance plus retained top-monitor history for one monitored object GUID. Use scom_get_object_health_tree to follow unhealthy monitor branches." + HelpTools.DetailHint)]
    public ObjectDetailResult GetObject(
        [Description("Required. The monitored object's GUID, for example an alert's source.id. The alert's own id is not an object ID.")] string objectId,
        [Description("Optional. Most health changes to return, 1 to 50. Default: 10.")] int? historyLimit = null)
    {
        if (!Guid.TryParse(objectId, out var guid))
        {
            return new ObjectDetailResult { Error = InvalidObjectIdMessage };
        }

        var limit = historyLimit ?? ObjectHistory.DefaultLimit;
        if (limit < 1 || limit > ObjectHistory.MaximumLimit)
        {
            return new ObjectDetailResult { Error = "historyLimit must be from 1 to " + ObjectHistory.MaximumLimit + "." };
        }

        try
        {
            var detail = _connection.UseManagementGroup(c => c.Objects.GetObject(guid, limit));

            return detail is null
                ? new ObjectDetailResult { Error = "No object has ID " + guid.ToString("D") + "." }
                : new ObjectDetailResult { Object = detail };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new ObjectDetailResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new ObjectDetailResult { Error = ex.Message };
        }
    }
}
