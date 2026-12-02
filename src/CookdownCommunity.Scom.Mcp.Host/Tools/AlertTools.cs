using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Linq;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using ModelContextProtocol.Server;
using AlertDetails = CookdownCommunity.Scom.Mcp.Core.Alerts.Details;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

/// <summary>
/// Structured result of <c>scom_list_resolution_states</c>. Exactly one member is present.
/// </summary>
public sealed class ResolutionStatesResult
{
    [JsonPropertyName("resolutionStates")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<ResolutionState>? ResolutionStates { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

/// <summary>
/// Structured result of <c>scom_list_recent_alerts</c>. On success every member but
/// <see cref="Error"/> is present; on failure only <see cref="Error"/> is.
/// </summary>
public sealed class RecentAlertsResult
{
    [JsonPropertyName("since")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public DateTime? Since { get; set; }

    [JsonPropertyName("limit")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public int? Limit { get; set; }

    [JsonPropertyName("truncated")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public bool? Truncated { get; set; }

    [JsonPropertyName("alerts")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<RecentAlert>? Alerts { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

/// <summary>
/// Structured result of <c>scom_get_alert</c>. Exactly one member is present.
/// </summary>
public sealed class AlertDetailResult
{
    [JsonPropertyName("alert")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public AlertDetails.AlertDetail? Alert { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

/// <summary>
/// Structured result of <c>scom_update_alert</c>. Exactly one of <see cref="Alert"/>,
/// <see cref="ConfirmationNeeded"/> and <see cref="Error"/> is present; <see cref="Changed"/> and
/// <see cref="HistoryEntry"/> go with <see cref="Alert"/> only, and <see cref="CurrentAlert"/> and
/// <see cref="RecentHistory"/> go only with the error for an update whose outcome is unknown.
/// </summary>
public sealed class UpdateAlertResult
{
    [JsonPropertyName("alert")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public UpdatedAlert? Alert { get; set; }

    [JsonPropertyName("changed")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<string>? Changed { get; set; }

    [JsonPropertyName("historyEntry")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public AlertDetails.AlertHistoryEntry? HistoryEntry { get; set; }

    [JsonPropertyName("confirmationNeeded")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public MonitorCloseConfirmation? ConfirmationNeeded { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }

    /// <summary>
    /// Story 028, FR-008: when the connection was lost after the update was sent, a fresh read of
    /// the alert from the restored connection, if that read succeeded, in the same shape as
    /// <see cref="Alert"/>. It shows the alert as SCOM holds it now; whether this call's change is
    /// in it is for the caller to judge.
    /// </summary>
    [JsonPropertyName("currentAlert")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public UpdatedAlert? CurrentAlert { get; set; }

    /// <summary>
    /// With <see cref="CurrentAlert"/>: the alert's newest history rows, newest first, so a
    /// comment-bearing change can be checked before trying again.
    /// </summary>
    [JsonPropertyName("recentHistory")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<AlertDetails.AlertHistoryEntry>? RecentHistory { get; set; }
}

/// <summary>
/// Structured result of <c>scom_get_alert_actions</c>. Exactly one member is present.
/// </summary>
public sealed class AlertActionsResult
{
    [JsonPropertyName("actions")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public AlertActions? Actions { get; set; }

    [JsonPropertyName("error")]
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? Error { get; set; }
}

[McpServerToolType]
public sealed partial class AlertTools
{
    private readonly IAuthorisedScomConnection _connection;

    public AlertTools(IAuthorisedScomConnection connection)
    {
        _connection = connection;
    }

    [McpServerTool(
        Name = "scom_list_resolution_states",
        Title = "List alert resolution states",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("List this management group's configured alert resolution codes and names, including custom states." + HelpTools.DetailHint)]
    public ResolutionStatesResult ListResolutionStates()
    {
        try
        {
            return new ResolutionStatesResult
            {
                ResolutionStates = _connection.UseManagementGroup(c => c.Alerts.GetResolutionStates()),
            };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new ResolutionStatesResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new ResolutionStatesResult { Error = ex.Message };
        }
    }

    [McpServerTool(
        Name = "scom_list_recent_alerts",
        Title = "List recent alerts",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("List alerts by raised time, newest first, including Closed. Use scom_find_alerts for active alerts of any age or for an exact resolution state. Use scom_get_overview for whole-group open alert counts." + HelpTools.DetailHint)]
    public RecentAlertsResult ListRecentAlerts(
        [Description("Optional. ISO 8601 UTC time ending in Z or an offset, for example 2026-11-18T09:00:00Z. Lists alerts raised at or after it. Default: 24 hours ago.")] string? since = null,
        [Description("Optional. Most alerts to return, 1 to 200. Default: 25.")] int? limit = null)
    {
        var limitValue = limit ?? 25;
        if (limitValue < 1 || limitValue > 200)
        {
            return new RecentAlertsResult { Error = "limit must be from 1 to 200." };
        }

        DateTime sinceUtc;
        if (since is null)
        {
            sinceUtc = DateTime.UtcNow.AddHours(-24);
        }
        else if (Regex.IsMatch(since, @"(Z|z|[+-]\d{2}:\d{2})$")
            && DateTimeOffset.TryParse(since, CultureInfo.InvariantCulture, DateTimeStyles.None, out var value))
        {
            sinceUtc = value.UtcDateTime;
        }
        else
        {
            return new RecentAlertsResult { Error = "since must be an ISO 8601 UTC time ending in Z or an offset, for example 2026-11-18T09:00:00Z." };
        }

        try
        {
            var list = _connection.UseManagementGroup(c => c.Alerts.GetManagementGroupAlerts(sinceUtc, limitValue));

            return new RecentAlertsResult
            {
                Since = list.Since,
                Limit = list.Limit,
                Truncated = list.Truncated,
                Alerts = list.Alerts,
            };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new RecentAlertsResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new RecentAlertsResult { Error = ex.Message };
        }
    }

    [McpServerTool(
        Name = "scom_get_alert",
        Title = "Get one alert",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Read one alert by alert GUID for its source object, raising monitor or rule, and captured trigger context. Request audit history, rendered management-pack knowledge or populated custom fields as needed. " +
        "When explaining a hosted alert, read alert.source.id with scom_get_object, then read object.host.id when present. " +
        "Report the host's observed health and qualify any link to the trigger. lastModified dates an alert edit. " +
        "Use scom_get_state_changes with the source object and raising monitor IDs to investigate flapping." + HelpTools.DetailHint)]
    public AlertDetailResult GetAlert(
        [Description("Required. The alert's GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e.")] string id,
        CancellationToken cancellationToken,
        [Description("Include captured trigger context. Defaults to true.")] bool includeContext = true,
        [Description("Include the latest 200 audit entries. Defaults to false. Requires separate SCOM reads.")] bool includeHistory = false,
        [Description("Include the raising workflow's knowledge as Markdown, when available. Defaults to false. Requires separate SCOM reads.")] bool includeKnowledge = false,
        [Description("Include populated custom alert fields. Defaults to false.")] bool includeCustomFields = false)
    {
        if (!Guid.TryParse(id, out var guid) || guid == Guid.Empty)
        {
            return new AlertDetailResult { Error = "id must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e." };
        }

        try
        {
            var alert = _connection.UseManagementGroup(c => c.Alerts.GetAlert(guid, includeContext,
                includeHistory, includeKnowledge, includeCustomFields, cancellationToken));

            return alert is null
                ? new AlertDetailResult { Error = "No alert has ID " + guid.ToString("D") + "." }
                : new AlertDetailResult { Alert = alert };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new AlertDetailResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex)
        {
            return new AlertDetailResult { Error = ex.Message };
        }
    }

    // The numbers 50 and 200 in the limit parameter description repeat
    // AlertActionLimits.DefaultLimit and MaximumLimit: attribute text must be a compile-time string
    // (story 011 plan, Complexity Tracking).
    [McpServerTool(
        Name = "scom_get_alert_actions",
        Title = "List the actions for an alert",
        ReadOnly = true,
        Idempotent = true,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Discover possible actions for an alert GUID. Returns server or console routes and pack settings. Runs nothing." + HelpTools.DetailHint)]
    public AlertActionsResult GetAlertActions(
        McpServer server,
        [Description("Required. The alert's GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e. An object's ID is not an alert ID.")] string alertId,
        [Description("Optional. Most rows in each of the task, diagnostic and recovery lists, 1 to 200. Default: 50.")] int? limit = null)
    {
        // alertId first, then limit, both before reaching SCOM (research R8).
        if (!Guid.TryParse(alertId, out var guid))
        {
            return new AlertActionsResult { Error = "alertId must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e." };
        }

        var limitValue = limit ?? AlertActionLimits.DefaultLimit;
        if (limitValue < 1 || limitValue > AlertActionLimits.MaximumLimit)
        {
            return new AlertActionsResult { Error = "limit must be from 1 to " + AlertActionLimits.MaximumLimit.ToString(CultureInfo.InvariantCulture) + "." };
        }

        try
        {
            var writes = HelpTools.HasTool(server, AlertActions.UpdateToolName) && HelpTools.HasTool(server, ExecuteActionTools.ToolName);
            var actions = _connection.UseManagementGroup(c => c.Alerts.GetAlertActions(guid, limitValue, writes));

            return actions is null
                ? new AlertActionsResult { Error = "No alert has ID " + guid.ToString("D") + "." }
                : new AlertActionsResult { Actions = actions };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new AlertActionsResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new AlertActionsResult { Error = ex.Message };
        }
    }

    // The numbers 2,000, 255, 150 and 255 in the parameter descriptions repeat AlertUpdateLimits
    // (CommentMaxLength, OwnerMaxLength, TicketIdMaxLength and CustomFieldMaxLength): attribute
    // text must be a compile-time string (plan, Complexity Tracking).
    [McpServerTool(
        Name = "scom_update_alert",
        Title = "Update an alert",
        ReadOnly = false,
        Destructive = true,
        Idempotent = false,
        OpenWorld = false,
        UseStructuredContent = true)]
    [Description("Write fields or a permanent comment to one alert. Obtain approval for the exact comment before sending. Confirm monitor closure separately. SCOM enforces the configured account's permissions." + HelpTools.DetailHint)]
    public UpdateAlertResult UpdateAlert(
        [Description("Required. The alert's GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e.")] string alertId,
        [Description("Optional. Text added to the alert's history, saying why the change was made. 1 to 2,000 characters. Show the user the exact text first.")] string? comment = null,
        [Description("Optional. A code from scom_list_resolution_states, 0 to 255. 255 closes the alert and 0 reopens it.")] int? resolutionState = null,
        [Description("Optional. Free text, 1 to 255 characters, such as a person's or team's name.")] string? owner = null,
        [Description("Optional. 1 to 150 characters.")] string? ticketId = null,
        [Description("Optional. Custom field 1, 1 to 255 characters.")] string? customField1 = null,
        [Description("Optional. Custom field 2, 1 to 255 characters.")] string? customField2 = null,
        [Description("Optional. Custom field 3, 1 to 255 characters.")] string? customField3 = null,
        [Description("Optional. Custom field 4, 1 to 255 characters.")] string? customField4 = null,
        [Description("Optional. Custom field 5, 1 to 255 characters.")] string? customField5 = null,
        [Description("Optional. Custom field 6, 1 to 255 characters.")] string? customField6 = null,
        [Description("Optional. Custom field 7, 1 to 255 characters.")] string? customField7 = null,
        [Description("Optional. Custom field 8, 1 to 255 characters.")] string? customField8 = null,
        [Description("Optional. Custom field 9, 1 to 255 characters.")] string? customField9 = null,
        [Description("Optional. Custom field 10, 1 to 255 characters.")] string? customField10 = null,
        [Description("Optional. Fields to empty: owner, ticketId, customField1 to customField10.")] string[]? clear = null,
        [Description("Optional. Set true only after the user approves closing this monitor-generated alert. The group's closure setting can reset the monitor's health. Default false.")] bool confirmMonitorClose = false)
    {
        // Research R8's order; the first failure is returned, before reaching SCOM.

        // 1. alertId is a GUID.
        if (!Guid.TryParse(alertId, out var guid))
        {
            return new UpdateAlertResult { Error = "alertId must be an alert GUID, for example 9d1c7b0e-1f5a-4c39-9b0d-2a6e3f4c5d6e." };
        }

        // The value inputs in the input table's order, with each one's limit.
        var customValues = new[] { customField1, customField2, customField3, customField4, customField5, customField6, customField7, customField8, customField9, customField10 };
        var values = new List<(string Field, string? Value, int Limit)>
        {
            (AlertUpdateRequest.OwnerField, owner, AlertUpdateLimits.OwnerMaxLength),
            (AlertUpdateRequest.TicketIdField, ticketId, AlertUpdateLimits.TicketIdMaxLength),
        };
        for (var n = AlertUpdateRequest.FirstCustomField; n <= AlertUpdateRequest.LastCustomField; n++)
        {
            values.Add((AlertUpdateRequest.CustomFieldName(n), customValues[n - AlertUpdateRequest.FirstCustomField], AlertUpdateLimits.CustomFieldMaxLength));
        }

        // 2. No value input is an empty string; an empty comment gets step 3's whitespace error.
        foreach (var (field, value, _) in values)
        {
            if (value is not null && value.Length == 0)
            {
                return new UpdateAlertResult { Error = field + " is empty. To empty a field, list it in clear instead." };
            }
        }

        // 3. Each text is within its limit (UTF-16 code units, research R4), and the comment has a
        // character that is not whitespace.
        if (comment is not null)
        {
            if (comment.Length > AlertUpdateLimits.CommentMaxLength)
            {
                return new UpdateAlertResult { Error = TooLong("comment", comment.Length, AlertUpdateLimits.CommentMaxLength) };
            }

            if (string.IsNullOrWhiteSpace(comment))
            {
                return new UpdateAlertResult { Error = "comment must contain at least one character that is not whitespace." };
            }
        }

        foreach (var (field, value, limit) in values)
        {
            if (value is not null && value.Length > limit)
            {
                return new UpdateAlertResult { Error = TooLong(field, value.Length, limit) };
            }
        }

        // 4. resolutionState is from 0 to 255.
        if (resolutionState is int code && (code < 0 || code > 255))
        {
            return new UpdateAlertResult { Error = "resolutionState must be a code from 0 to 255, from scom_list_resolution_states." };
        }

        // 5. Every clear entry names a field that can be cleared, and no field is both set and cleared.
        var cleared = new List<string>();
        foreach (var entry in clear ?? Array.Empty<string>())
        {
            var match = values.Select(v => v.Field).FirstOrDefault(f => string.Equals(f, entry, StringComparison.OrdinalIgnoreCase));
            if (match is null)
            {
                return new UpdateAlertResult { Error = "clear can name only owner, ticketId and customField1 to customField10; '" + entry + "' is not one of them." };
            }

            if (!cleared.Contains(match))
            {
                cleared.Add(match);
            }
        }

        foreach (var (field, value, _) in values)
        {
            if (value is not null && cleared.Contains(field))
            {
                return new UpdateAlertResult { Error = field + " is both set and listed in clear. Set it or clear it, not both." };
            }
        }

        // 6. At least one change is given; a comment counts.
        if (comment is null && resolutionState is null && cleared.Count == 0 && values.All(v => v.Value is null))
        {
            return new UpdateAlertResult { Error = "Nothing to update: give a comment, resolutionState, owner, ticketId, a custom field, or fields to clear." };
        }

        var customFields = new Dictionary<int, string>();
        for (var n = AlertUpdateRequest.FirstCustomField; n <= AlertUpdateRequest.LastCustomField; n++)
        {
            var value = customValues[n - AlertUpdateRequest.FirstCustomField];
            if (value is not null)
            {
                customFields[n] = value;
            }
        }

        var request = new AlertUpdateRequest(
            guid,
            customFields,
            cleared.AsReadOnly(),
            confirmMonitorClose,
            comment: comment,
            resolutionState: resolutionState,
            owner: owner,
            ticketId: ticketId);

        try
        {
            // Story 028, FR-008: a write is never sent twice.
            var outcome = _connection.UseManagementGroupForWrite(c => c.Alerts.UpdateAlert(request));

            switch (outcome.Kind)
            {
                case AlertUpdateOutcome.UpdatedKind:
                    return new UpdateAlertResult { Alert = outcome.Alert, Changed = outcome.Changed, HistoryEntry = outcome.HistoryEntry };
                case AlertUpdateOutcome.ConfirmationNeededKind:
                    return new UpdateAlertResult { ConfirmationNeeded = outcome.Confirmation };
                case AlertUpdateOutcome.NotFoundKind:
                    return new UpdateAlertResult { Error = "No alert has ID " + guid.ToString("D") + "." };
                default:
                    return new UpdateAlertResult { Error = outcome.Message };
            }
        }
        catch (WriteOutcomeUnknownException unknown)
        {
            var current = ReadAfterUnknownWrite(unknown.AlertId);
            return new UpdateAlertResult { Error = unknown.Message, CurrentAlert = current?.Alert, RecentHistory = current?.RecentHistory };
        }
        catch (Exception ex) when (ScomSdkResolver.IsMissingSdk(ex))
        {
            return new UpdateAlertResult { Error = ScomSdkResolver.NotFoundMessage };
        }
        catch (Exception ex)
        {
            return new UpdateAlertResult { Error = ex.Message };
        }
    }

    /// <summary>One best-effort read on the restored connection; never a second write.</summary>
    private AlertAfterUnknownUpdate? ReadAfterUnknownWrite(Guid alertId)
    {
        try
        {
            // Only on a connection that is held: after a failed recovery this starts no new connect.
            return _connection.UseManagementGroup<AlertAfterUnknownUpdate>(c => c.Alerts.ReadAfterUnknownUpdate(alertId)!, existingOnly: true);
        }
        catch (Exception)
        {
            return null;
        }
    }

    private static string TooLong(string input, int length, int limit) =>
        input + " is " + length.ToString(CultureInfo.InvariantCulture) + " characters; the limit is " + limit.ToString(CultureInfo.InvariantCulture) + ".";
}
