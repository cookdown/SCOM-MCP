using System;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Text.Json;
using System.Text.Json.Nodes;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public static class HelpTools
{
    internal const string DetailHint = " For usage and examples, call scom_get_help with this tool's name.";
    private const string CatalogueHint = "Call scom_get_help with no arguments to list installed tool names. Copy tools[].name without the MCP client's prefix.";
    private static readonly JsonElement Guides = LoadGuides();

    [McpServerTool(Name = "scom_get_help", Title = "Get help for installed tools",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    [Description("Lists installed tools or explains how to use one by exact name. Works offline without a SCOM connection.")]
    public static CallToolResult GetHelp(McpServer server,
        [Description("Optional. Exact, case-sensitive installed name from tools[].name, such as scom_get_alert. Omit the client's prefix. Omit toolName or pass null for the catalogue.")] string? toolName = null)
    {
        var installed = server.ServerOptions.ToolCollection
            ?? throw new InvalidOperationException("The installed tool collection is unavailable.");
        var version = server.ServerOptions.ServerInfo!.Version;
        if (toolName is null)
        {
            var tools = installed.Select(entry => entry.ProtocolTool)
                .OrderBy(tool => tool.Name, StringComparer.Ordinal)
                .Select(tool => new { name = tool.Name, purpose = Purpose(tool), changesScom = tool.Annotations?.ReadOnlyHint != true });
            return ToolResults.Structured(new { serverVersion = version, tools, detailHint = "Call scom_get_help with toolName set to a name in this catalogue." });
        }

        var selected = installed.Select(entry => entry.ProtocolTool)
            .FirstOrDefault(tool => string.Equals(tool.Name, toolName, StringComparison.Ordinal));
        if (selected is null)
        {
            return ToolResults.Structured(new { error = "Unknown tool.", requestedName = toolName, recovery = CatalogueHint }, isError: true);
        }

        if (!Guides.TryGetProperty(toolName, out var guide))
        {
            return ToolResults.Structured(new
            {
                error = "Installed tool is missing bundled guidance.",
                requestedName = toolName,
                recovery = "Report the missing guidance for this server version.",
                serverVersion = version
            }, isError: true);
        }

        return ToolResults.Structured(new
        {
            serverVersion = version,
            name = selected.Name,
            purpose = Purpose(selected),
            changesScom = selected.Annotations?.ReadOnlyHint != true,
            inputSchema = selected.InputSchema,
            guide = RenderGuide(guide, HasTool(server, AlertActions.UpdateToolName)),
        });
    }

    internal static bool HasTool(McpServer server, string name) =>
        server.ServerOptions.ToolCollection?.Any(tool => tool.ProtocolTool.Name == name) == true;

    private static JsonElement RenderGuide(JsonElement guide, bool writes)
    {
        if (!guide.TryGetProperty("nextStepWithWrites", out var writeNextStep))
        {
            return guide;
        }

        var rendered = JsonObject.Create(guide)!;
        rendered.Remove("nextStepWithWrites");
        if (writes)
        {
            rendered["nextStep"] = writeNextStep.GetString();
        }

        return JsonSerializer.SerializeToElement(rendered);
    }

    private static string Purpose(Tool tool)
    {
        var description = tool.Description ?? tool.Title ?? tool.Name;
        return description.EndsWith(DetailHint, StringComparison.Ordinal)
            ? description.Substring(0, description.Length - DetailHint.Length)
            : description;
    }

    private static JsonElement LoadGuides()
    {
        using var stream = typeof(HelpTools).Assembly.GetManifestResourceStream("ToolHelp.json")
            ?? throw new InvalidOperationException("The host is missing its embedded ToolHelp.json.");
        using var reader = new StreamReader(stream);
        var text = reader.ReadToEnd()
            .Replace(ScomOverviewTools.HelpHoursPlaceholder, ScomOverviewTools.HoursDescription)
            .Replace(ObjectHealthTreeTools.HelpLimitPlaceholder, ObjectHealthTreeTools.LimitDescription)
            .Replace(MonitoringInventoryTools.HelpLimitPlaceholder, MonitoringInventoryTools.LimitDescription);
        using var document = JsonDocument.Parse(text);
        return document.RootElement.Clone();
    }
}
