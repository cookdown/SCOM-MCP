using System;
using System.ComponentModel;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Workflows;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_get_workflow</c>. Exactly one member is present.
/// </summary>
public sealed class WorkflowDetailResult
{
    [JsonPropertyName("workflow")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public WorkflowDetail? Workflow { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

[McpServerToolType]
public sealed class WorkflowTools
{
    private readonly IAuthorisedScomConnection _connection;

    public WorkflowTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    // The bundled help and parameter descriptions follow WorkflowKnowledgeArticle.MaximumTextLength.
    [McpServerTool(
        Name = "scom_get_workflow",
        Title = "Get one workflow",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Read a rule or monitor definition and pack knowledge by workflow GUID. Use scom_get_object_effective_monitoring for effective Enabled on one object. Other overridden settings are outside these reads." + HelpTools.DetailHint)]
    public WorkflowDetailResult GetWorkflow(
        [Description("Required. The monitor's or rule's GUID, for example an alert's raisedBy.id. The alert's own id is not a workflow ID.")] string workflowId)
    {
        if (!Guid.TryParse(workflowId, out var guid))
        {
            return new WorkflowDetailResult { Error = "workflowId must be a monitor or rule GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An alert's raisedBy.id is a workflow ID; the alert's own id is not." };
        }

        try
        {
            var detail = _connection.UseManagementGroup(c => c.Workflows.GetWorkflow(guid));

            return detail is null
                ? new WorkflowDetailResult { Error = "No monitor or rule has ID " + guid.ToString("D") + "." }
                : new WorkflowDetailResult { Workflow = detail };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new WorkflowDetailResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new WorkflowDetailResult { Error = ex.Message };
        }
    }
}
