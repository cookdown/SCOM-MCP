using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.ManagementPacks;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public sealed class ManagementPackTools
{
    internal const string ToolName = "scom_find_management_packs";

    internal static string ToolDescription =>
        "Find visible management packs by GUID, exact system or display name, or a name fragment. " +
        "Leave query blank to list all visible packs. Later pages come from the first call's saved matches, which expire " +
        FormattableString.Invariant($"{ManagementPackLimits.SavedResultMinutes} minutes after that call starts. ") +
        "A call without a cursor reads SCOM again." + HelpTools.DetailHint;

    private static readonly JsonSerializerOptions OmitNull = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    private const string InvalidCursor = "Leave cursor out or pass nextCursor unchanged.";
    private const string UnavailableCursor =
        "The saved management pack results have expired or are unavailable. Start a fresh query without a cursor.";

    private readonly IAuthorisedScomConnection _connection;

    public ManagementPackTools(IAuthorisedScomConnection connection) => _connection = connection;

    [McpServerTool(Name = ToolName, Title = "Find management packs", ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult FindManagementPacks(
        CancellationToken cancellationToken,
        [Description("Optional. A pack GUID, exact system or display name, or a name fragment. Leave blank to list all visible packs.")] string? query = null,
        [Description("Optional. Rows per page. See the advertised default and range. Omission and null use the default.")] int? limit = null,
        [Description("Optional. Pass nextCursor unchanged with the same query. Omit, pass null or leave blank for a fresh read.")] string? cursor = null)
    {
        var startedTimestamp = Stopwatch.GetTimestamp();
        var normalizedQuery = query?.Trim() ?? string.Empty;
        if (normalizedQuery.Length > ManagementPackLimits.MaximumQueryLength || HasControlCharacters(normalizedQuery))
        {
            return InvalidQuery();
        }

        var pageSize = limit ?? ManagementPackLimits.DefaultPageSize;
        if (pageSize is < ManagementPackLimits.MinimumPageSize or > ManagementPackLimits.MaximumPageSize)
        {
            return InvalidLimit();
        }

        Guid? position = null;
        if (!string.IsNullOrWhiteSpace(cursor))
        {
            if (!ManagementPackCursor.TryDecode(cursor!, out var parsed))
            {
                return Failure(InvalidCursor);
            }

            position = parsed;
        }

        try
        {
            var page = position is Guid token
                ? _connection.UseManagementGroup(c => c.ManagementPacks.ContinuePage(token, normalizedQuery, pageSize, cancellationToken),
                    existingOnly: true)
                : _connection.UseManagementGroup(c => c.ManagementPacks.Find(normalizedQuery, pageSize, startedTimestamp,
                    cancellationToken));
            return page is null ? Failure(UnavailableCursor) :
                ToolResults.Structured(JsonSerializer.SerializeToElement(new { managementPacks = page }, OmitNull));
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return Failure(ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message);
        }
    }

    internal static CallToolResult? ValidateWireTypes(IDictionary<string, JsonElement> arguments)
    {
        if (!IsOptionalString(arguments, "query"))
        {
            return InvalidQuery();
        }

        if (arguments.TryGetValue("limit", out var limit) && limit.ValueKind != JsonValueKind.Null &&
            (limit.ValueKind != JsonValueKind.Number || !limit.TryGetInt32(out _)))
        {
            return InvalidLimit();
        }

        return IsOptionalString(arguments, "cursor") ? null : Failure(InvalidCursor);
    }

    private static bool IsOptionalString(IDictionary<string, JsonElement> arguments, string name) =>
        !arguments.TryGetValue(name, out var value) || value.ValueKind is JsonValueKind.Null or JsonValueKind.String;

    private static bool HasControlCharacters(string value)
    {
        foreach (var character in value)
        {
            if (char.IsControl(character))
            {
                return true;
            }
        }

        return false;
    }

    private static CallToolResult InvalidQuery() => Failure(FormattableString.Invariant(
        $"query may contain up to {ManagementPackLimits.MaximumQueryLength} characters after trimming and no control characters."));

    private static CallToolResult InvalidLimit() => Failure(FormattableString.Invariant(
        $"limit must be an integer from {ManagementPackLimits.MinimumPageSize} to {ManagementPackLimits.MaximumPageSize}."));

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });
}
