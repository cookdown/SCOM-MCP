using System;
using System.ComponentModel;
using System.Globalization;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_test_connection</c>. Optional members are omitted when null.
/// </summary>
public sealed class ConnectionTestResult
{
    [JsonPropertyName("isConnected")]
    public bool IsConnected { get; set; }

    [JsonPropertyName("managementServer")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? ManagementServer { get; set; }

    [JsonPropertyName("managementGroup")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? ManagementGroup { get; set; }

    [JsonPropertyName("identity")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Identity { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }

    /// <summary>Successful reconnects this server process has made, in place or full (story 028). Always present.</summary>
    [JsonPropertyName("reconnects")]
    public int Reconnects { get; set; }

    /// <summary>The most recent successful reconnect, omitted before any.</summary>
    [JsonPropertyName("lastReconnect")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public LastReconnectResult? LastReconnect { get; set; }
}

/// <summary>The time and kind of the most recent successful reconnect (story 028 contract).</summary>
public sealed class LastReconnectResult
{
    /// <summary>When the restored connection was published, ISO 8601 UTC.</summary>
    [JsonPropertyName("atUtc")]
    public string AtUtc { get; set; } = string.Empty;

    /// <summary><c>inPlace</c> or <c>full</c>.</summary>
    [JsonPropertyName("kind")]
    public string Kind { get; set; } = string.Empty;
}

[McpServerToolType]
public sealed class ConnectionTools
{
    private readonly IAuthorisedScomConnection _connection;

    public ConnectionTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    [McpServerTool(
        Name = "scom_test_connection",
        Title = "Test the SCOM connection",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Check the configured SCOM connection, management group and effective identity." + HelpTools.DetailHint)]
    public ConnectionTestResult TestConnection()
    {
        ConnectionTestResult result;
        try
        {
            // Goes through the call-start check, so a lost connection is recovered before this reads it.
            result = _connection.UseManagementGroup(c => new ConnectionTestResult
            {
                IsConnected = c.IsConnected,
                ManagementServer = c.ManagementServer,
                ManagementGroup = c.ManagementGroupName,
                Identity = c.Identity,
            });
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            result = new ConnectionTestResult { IsConnected = false, Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            result = new ConnectionTestResult { IsConnected = false, Error = ex.Message };
        }

        // Read after the call, so a reconnect this call made is counted.
        result.Reconnects = _connection.Reconnects;
        if (_connection.LastReconnect is ReconnectRecord last)
        {
            result.LastReconnect = new LastReconnectResult
            {
                AtUtc = last.AtUtc.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture),
                Kind = last.Kind,
            };
        }

        return result;
    }
}
