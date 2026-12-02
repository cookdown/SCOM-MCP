using System;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.ManagementPacks;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

internal static class ToolArguments
{
    public static void CloseInputSchema(McpServerTool tool)
    {
        var schema = JsonObject.Create(tool.ProtocolTool.InputSchema)!;
        schema["additionalProperties"] = false;
        if (tool.ProtocolTool.Name == AlertTools.FindAlertsName)
        {
            var properties = schema["properties"]!.AsObject();
            var limit = properties["limit"]!.AsObject();
            limit["default"] = FindAlertLimits.DefaultPageSize;
            limit["minimum"] = FindAlertLimits.MinimumPageSize;
            limit["maximum"] = FindAlertLimits.MaximumPageSize;
            var state = properties["resolutionState"]!.AsObject();
            state["minimum"] = 0;
            state["maximum"] = FindAlertLimits.MaximumResolutionState;
            var states = properties["resolutionStates"]!["items"]!.AsObject();
            states["minimum"] = 0;
            states["maximum"] = FindAlertLimits.MaximumResolutionState;
            var severities = properties["severities"]!["items"]!.AsObject();
            severities["minimum"] = 0;
            severities["maximum"] = 2;
            var lookback = properties["raisedWithinHours"]!.AsObject();
            lookback["minimum"] = 1;
            lookback["maximum"] = AlertSearchFilters.MaximumLookbackHours;
            tool.ProtocolTool.Description = AlertTools.FindAlertsDescription;
        }

        if (tool.ProtocolTool.Name == ManagementPackTools.ToolName)
        {
            var limit = schema["properties"]!["limit"]!.AsObject();
            limit["default"] = ManagementPackLimits.DefaultPageSize;
            limit["minimum"] = ManagementPackLimits.MinimumPageSize;
            limit["maximum"] = ManagementPackLimits.MaximumPageSize;
            tool.ProtocolTool.Description = ManagementPackTools.ToolDescription;
        }

        if (tool.ProtocolTool.Name == GroupHealthTools.ToolName)
        {
            var limit = schema["properties"]!["limit"]!.AsObject();
            limit["default"] = GroupHealthLimits.Default;
            limit["minimum"] = GroupHealthLimits.Minimum;
            limit["maximum"] = GroupHealthLimits.Maximum;
            tool.ProtocolTool.Description = GroupHealthTools.Description;
        }

        if (tool.ProtocolTool.Name == EffectiveMonitoringTools.ToolName)
        {
            var limit = schema["properties"]!["limit"]!.AsObject();
            limit["default"] = EffectiveMonitoringLimits.Default;
            limit["minimum"] = EffectiveMonitoringLimits.Minimum;
            limit["maximum"] = EffectiveMonitoringLimits.Maximum;
            tool.ProtocolTool.Description = EffectiveMonitoringTools.Description;
        }

        if (tool.ProtocolTool.Name == ObjectHealthTreeTools.ToolName)
        {
            var limit = schema["properties"]!["limit"]!.AsObject();
            limit["default"] = HealthTreeLimits.Default;
            limit["minimum"] = HealthTreeLimits.Minimum;
            limit["maximum"] = HealthTreeLimits.Maximum;
            limit["description"] = ObjectHealthTreeTools.LimitDescription;
            tool.ProtocolTool.Description = ObjectHealthTreeTools.Description;
        }

        if (tool.ProtocolTool.Name == MonitoringInventoryTools.ToolName)
        {
            var properties = schema["properties"]!.AsObject();
            var limit = properties["limit"]!.AsObject();
            limit["default"] = MonitoringInventoryLimits.Default;
            limit["minimum"] = MonitoringInventoryLimits.Minimum;
            limit["maximum"] = MonitoringInventoryLimits.Maximum;
            properties["match"]!["enum"] = JsonSerializer.SerializeToNode(MonitoringInventoryTools.MatchModes.Append(null));
            properties["match"]!["default"] = "exact";
            properties["type"]!["enum"] = JsonSerializer.SerializeToNode(MonitoringInventoryTools.InventoryTypes.Append(null));
            tool.ProtocolTool.Description = MonitoringInventoryTools.Description;
        }

        if (tool.ProtocolTool.Name == ScomOverviewTools.ToolName)
        {
            var hours = schema["properties"]!["hours"]!.AsObject();
            hours["default"] = ScomOverviewTools.DefaultHours;
            hours["minimum"] = ScomOverviewTools.MinimumHours;
            hours["maximum"] = ScomOverviewTools.MaximumHours;
            tool.ProtocolTool.Description = ScomOverviewTools.Description;
        }

        if (tool.ProtocolTool.Name == ExecuteActionTools.ToolName)
        {
            tool.ProtocolTool.Description = ExecuteActionTools.Description;
        }

        tool.ProtocolTool.InputSchema = JsonSerializer.SerializeToElement(schema);
    }

    public static McpRequestHandler<CallToolRequestParams, CallToolResult> RejectUnknown(
        McpRequestHandler<CallToolRequestParams, CallToolResult> next) =>
        (request, cancellationToken) =>
        {
            if (request.MatchedPrimitive is not McpServerTool tool)
            {
                return next(request, cancellationToken);
            }

            var arguments = request.Params?.Arguments;
            if (arguments is null || arguments.Count == 0)
            {
                return tool.ProtocolTool.Name switch
                {
                    ObjectHealthTreeTools.ToolName => new ValueTask<CallToolResult>(ObjectHealthTreeTools.InvalidId()),
                    ExecuteActionTools.ToolName => new ValueTask<CallToolResult>(ExecuteActionTools.ValidateWireTypes(arguments)!),
                    GroupHealthTools.ToolName => new ValueTask<CallToolResult>(GroupHealthTools.InvalidId()),
                    EffectiveMonitoringTools.ToolName => new ValueTask<CallToolResult>(EffectiveMonitoringTools.InvalidId()),
                    PerformanceTools.DataToolName => new ValueTask<CallToolResult>(PerformanceTools.InvalidObjectId()),
                    _ => next(request, cancellationToken),
                };
            }

            var schema = tool.ProtocolTool.InputSchema;
            var acceptedArguments = schema.TryGetProperty("properties", out var properties)
                ? properties.EnumerateObject().Select(property => property.Name)
                    .OrderBy(name => name, StringComparer.Ordinal).ToArray()
                : Array.Empty<string>();
            var unknownArguments = arguments.Keys.Except(acceptedArguments, StringComparer.Ordinal)
                .OrderBy(name => name, StringComparer.Ordinal).ToArray();
            if (unknownArguments.Length == 0)
            {
                if (tool.ProtocolTool.Name == AlertTools.FindAlertsName &&
                    AlertTools.ValidateFindWireTypes(arguments) is CallToolResult invalid)
                {
                    return new ValueTask<CallToolResult>(invalid);
                }

                if (tool.ProtocolTool.Name == ManagementPackTools.ToolName &&
                    ManagementPackTools.ValidateWireTypes(arguments) is CallToolResult invalidPack)
                {
                    return new ValueTask<CallToolResult>(invalidPack);
                }

                if (tool.ProtocolTool.Name == GroupHealthTools.ToolName &&
                    GroupHealthTools.ValidateWireTypes(arguments) is CallToolResult invalidGroupHealth)
                {
                    return new ValueTask<CallToolResult>(invalidGroupHealth);
                }

                if (tool.ProtocolTool.Name == EffectiveMonitoringTools.ToolName &&
                    EffectiveMonitoringTools.ValidateWireTypes(arguments) is CallToolResult invalidMonitoring)
                {
                    return new ValueTask<CallToolResult>(invalidMonitoring);
                }

                if (tool.ProtocolTool.Name == ObjectHealthTreeTools.ToolName &&
                    ObjectHealthTreeTools.ValidateWireTypes(arguments) is CallToolResult invalidTree)
                {
                    return new ValueTask<CallToolResult>(invalidTree);
                }

                if (tool.ProtocolTool.Name == MonitoringInventoryTools.ToolName &&
                    MonitoringInventoryTools.ValidateWireTypes(arguments) is CallToolResult invalidInventory)
                {
                    return new ValueTask<CallToolResult>(invalidInventory);
                }

                if (tool.ProtocolTool.Name == ScomOverviewTools.ToolName &&
                    ScomOverviewTools.ValidateWireTypes(arguments) is CallToolResult invalidOverview)
                {
                    return new ValueTask<CallToolResult>(invalidOverview);
                }

                if (tool.ProtocolTool.Name == ExecuteActionTools.ToolName &&
                    ExecuteActionTools.ValidateWireTypes(arguments) is CallToolResult invalidAction)
                {
                    return new ValueTask<CallToolResult>(invalidAction);
                }

                if (tool.ProtocolTool.Name == PerformanceTools.DataToolName &&
                    PerformanceTools.ValidateWireTypes(arguments) is CallToolResult invalidPerformanceData)
                {
                    return new ValueTask<CallToolResult>(invalidPerformanceData);
                }

                return next(request, cancellationToken);
            }

            var failure = JsonSerializer.SerializeToElement(new
            {
                code = "unknown_argument",
                tool = tool.ProtocolTool.Name,
                unknownArguments,
                acceptedArguments,
                recovery = "Use the advertised input schema or call scom_get_help for this tool's accepted arguments.",
            });
            return new ValueTask<CallToolResult>(new CallToolResult
            {
                IsError = true,
                StructuredContent = failure,
                Content = [new TextContentBlock { Text = failure.GetRawText() }],
            });
        };
}
