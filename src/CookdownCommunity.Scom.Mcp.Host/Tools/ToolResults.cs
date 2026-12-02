using System.Text.Json;
using ModelContextProtocol.Protocol;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

internal static class ToolResults
{
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    public static CallToolResult Structured(object value, bool isError = false)
    {
        var json = JsonSerializer.SerializeToElement(value, Json);
        return new CallToolResult
        {
            StructuredContent = json,
            Content = [new TextContentBlock { Text = json.GetRawText() }],
            IsError = isError,
        };
    }
}
