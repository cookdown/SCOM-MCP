using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Text.Json;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

public sealed partial class AlertTools
{
    internal const string FindAlertsName = "scom_find_alerts";

    internal static string FindAlertsDescription =>
        "Find alerts in all active (non-Closed) states of any age by default. Filter by configured state codes, severity, alert name, source display name and time raised. " +
        "Use state 255 for Closed. Follow nextCursor through saved results using the same filters. " +
        "They expire " + FindAlertLimits.SavedResultSeconds.ToString(CultureInfo.InvariantCulture) +
        " seconds after the query starts. Start without a cursor for fresh data. Use scom_list_recent_alerts for raised-since searches " +
        "and scom_get_alert for one known alert ID." + HelpTools.DetailHint;

    [McpServerTool(Name = FindAlertsName, Title = "Find alerts",
        ReadOnly = true, Idempotent = true, OpenWorld = false)]
    public CallToolResult FindAlerts(
        CancellationToken cancellationToken,
        [Description("Optional. One configured integer from scom_list_resolution_states. Omit or pass null for all non-Closed states. Repeat the same state filter on continuation.")] int? resolutionState = null,
        [Description("Optional. Page size. See the advertised default and range. Omission and null use the default.")] int? limit = null,
        [Description("Optional. Pass nextCursor verbatim with the original filters. Omit to start a fresh traversal.")] string? cursor = null,
        [Description("Optional. Configured SCOM state codes, including 255 for Closed. Supply either this list or resolutionState.")] int[]? resolutionStates = null,
        [Description("Optional. Severity codes: 0 Information, 1 Warning, 2 Critical. Omit for all severities.")] int[]? severities = null,
        [Description("Optional. Literal substring of the alert name.")] string? nameContains = null,
        [Description("Optional. Exact display name of the monitored object that raised the alert.")] string? entityDisplayName = null,
        [Description("Optional. Only alerts raised in the preceding 1 to 87600 hours. Omit for any age.")] int? raisedWithinHours = null)
    {
        var startedAtUtc = DateTime.UtcNow;
        var startedTimestamp = Stopwatch.GetTimestamp();

        var pageSize = limit ?? FindAlertLimits.DefaultPageSize;
        if (pageSize < FindAlertLimits.MinimumPageSize || pageSize > FindAlertLimits.MaximumPageSize)
        {
            return InvalidFindLimit();
        }

        if (resolutionState is < 0 or > FindAlertLimits.MaximumResolutionState)
        {
            return InvalidFindResolutionState();
        }

        if (resolutionStates?.Any(state => state is < 0 or > FindAlertLimits.MaximumResolutionState) == true ||
            resolutionState.HasValue && resolutionStates is { Length: > 0 })
        {
            return InvalidFindResolutionStates();
        }

        if (severities?.Any(severity => severity is < 0 or > 2) == true)
        {
            return InvalidFindSeverities();
        }

        if (raisedWithinHours is < 1 or > AlertSearchFilters.MaximumLookbackHours)
        {
            return InvalidFindLookback();
        }

        var filters = new AlertSearchFilters(resolutionState, resolutionStates, severities, nameContains, entityDisplayName, raisedWithinHours);

        Guid? position = null;
        if (cursor is not null)
        {
            if (!Guid.TryParseExact(cursor, "N", out var parsed))
            {
                return InvalidFindCursor();
            }

            position = parsed;
        }

        try
        {
            // Story 028, FR-006: a resume never starts a first connect and never runs twice.
            var page = position.HasValue
                ? _connection.UseManagementGroup(c => c.Alerts.FindAlerts(
                    filters, pageSize, position, startedAtUtc, startedTimestamp, cancellationToken), existingOnly: true)
                : _connection.UseManagementGroup(c => c.Alerts.FindAlerts(
                    filters, pageSize, position, startedAtUtc, startedTimestamp, cancellationToken));
            return page is null
                ? FindFailure("cursor_unavailable", "The cursor's saved results have expired or are unavailable.", restart: true)
                : ToolResults.Structured(page);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (FindAlertsException ex)
        {
            return FindFailure(ex.Code, ex.Message, restart: ex.Code.StartsWith("cursor_", StringComparison.Ordinal));
        }
        catch (Exception ex)
        {
            var message = ScomSdkResolver.IsMissingSdk(ex) ? ScomSdkResolver.NotFoundMessage : ex.Message;
            return position.HasValue
                ? FindFailure("cursor_unavailable", message, restart: true)
                : FindFailure("capture_failed", message);
        }
    }

    // The SDK binder accepts JSON strings for numeric parameters. Require the advertised types
    // before binding, after the shared check for unknown argument names.
    internal static CallToolResult? ValidateFindWireTypes(IDictionary<string, JsonElement> arguments)
    {
        if (!IsOptionalInteger(arguments, "limit"))
        {
            return InvalidFindLimit();
        }

        if (!IsOptionalInteger(arguments, "resolutionState"))
        {
            return InvalidFindResolutionState();
        }

        if (!IsOptionalIntegerArray(arguments, "resolutionStates"))
        {
            return InvalidFindResolutionStates();
        }

        if (!IsOptionalIntegerArray(arguments, "severities"))
        {
            return InvalidFindSeverities();
        }

        if (!IsOptionalInteger(arguments, "raisedWithinHours"))
        {
            return InvalidFindLookback();
        }

        foreach (var name in new[] { "nameContains", "entityDisplayName" })
        {
            if (arguments.TryGetValue(name, out var value) && value.ValueKind is not (JsonValueKind.Null or JsonValueKind.String))
            {
                return FindFailure("invalid_filter", name + " must be a string.");
            }
        }

        return arguments.TryGetValue("cursor", out var cursor) &&
            cursor.ValueKind is not (JsonValueKind.Null or JsonValueKind.String)
            ? InvalidFindCursor()
            : null;
    }

    private static bool IsOptionalInteger(IDictionary<string, JsonElement> arguments, string name) =>
        !arguments.TryGetValue(name, out var value) || value.ValueKind == JsonValueKind.Null ||
        (value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out _));

    private static bool IsOptionalIntegerArray(IDictionary<string, JsonElement> arguments, string name) =>
        !arguments.TryGetValue(name, out var value) || value.ValueKind == JsonValueKind.Null ||
        (value.ValueKind == JsonValueKind.Array && value.EnumerateArray().All(item => item.ValueKind == JsonValueKind.Number && item.TryGetInt32(out _)));

    private static CallToolResult InvalidFindLimit() =>
        FindFailure("invalid_limit", FormattableString.Invariant(
            $"limit must be an integer from {FindAlertLimits.MinimumPageSize} to {FindAlertLimits.MaximumPageSize}."));

    private static CallToolResult InvalidFindResolutionState() =>
        FindFailure("invalid_resolution_state", FormattableString.Invariant(
            $"resolutionState must be a configured integer from 0 to {FindAlertLimits.MaximumResolutionState}. Use scom_list_resolution_states."));

    private static CallToolResult InvalidFindResolutionStates() =>
        FindFailure("invalid_resolution_state", "resolutionStates must contain configured integers from 0 to 255. Supply either resolutionStates or resolutionState.");

    private static CallToolResult InvalidFindSeverities() =>
        FindFailure("invalid_severity", "severities must contain integers 0 (Information), 1 (Warning) or 2 (Critical).");

    private static CallToolResult InvalidFindLookback() =>
        FindFailure("invalid_lookback", FormattableString.Invariant($"raisedWithinHours must be an integer from 1 to {AlertSearchFilters.MaximumLookbackHours}."));

    private static CallToolResult InvalidFindCursor() =>
        FindFailure("invalid_cursor", "The cursor is malformed.", restart: true);

    private static CallToolResult FindFailure(string code, string error, bool restart = false) =>
        ToolResults.Structured(new
        {
            code,
            error,
            recovery = restart ? "Start a fresh query without a cursor." : null,
        }, isError: true);
}
