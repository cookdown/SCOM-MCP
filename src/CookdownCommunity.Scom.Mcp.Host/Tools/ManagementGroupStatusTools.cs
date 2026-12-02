using System;
using System.Text.Json;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public sealed class ManagementGroupStatusTools(IAuthorisedScomConnection connection)
{
    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private const string Description =
        "Read the management group's status without arguments. For each management server, report its health service's own stored health and availability, " +
        "the version SCOM reports, and counts of open alerts by severity for the server's computer, the roles it hosts and the health service watcher. " +
        "Gateways and resource pools are excluded. Use scom_get_overview for whole-group alert counts or scom_find_alerts for rows. " +
        "Group-wide agent counts cover total, available, not available (gray), each stored health state, and maintenance. " +
        "Availability and stored health are independent: a gray agent can have stored Success, and an agent in maintenance can be available and Uninitialized. " +
        "Health states use the SCOM SDK names Success, Warning, Error and Uninitialized. Parts that could not be read are omitted and identified in unavailable." +
        HelpTools.DetailHint;

    [McpServerTool(Name = "scom_get_management_group_status", Title = "Get management group status",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    [System.ComponentModel.Description(Description)]
    public CallToolResult GetManagementGroupStatus()
    {
        try
        {
            var managementGroupStatus = connection.UseManagementGroup(c => c.ManagementGroupStatus.Read());
            return ToolResults.Structured(JsonSerializer.SerializeToElement(new { managementGroupStatus }, ResultJson));
        }
        catch (Exception ex)
        {
            var error = ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message;
            return ToolResults.Structured(new { error });
        }
    }
}
