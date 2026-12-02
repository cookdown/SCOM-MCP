using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.Text.Json;
using System.Text.Json.Serialization;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using CookdownCommunity.Scom.Mcp.Core.Configuration;
using CookdownCommunity.Scom.Mcp.Host.Sdk;
using Microsoft.Extensions.Logging;
using Microsoft.Extensions.Options;
using ModelContextProtocol.Protocol;
using ModelContextProtocol.Server;

namespace CookdownCommunity.Scom.Mcp.Host.Tools;

[McpServerToolType]
public sealed class ExecuteActionTools(IAuthorisedScomConnection connection, IOptions<ScomConnectionOptions> options,
    ILogger<ExecuteActionTools> logger)
{
    internal const string ToolName = "scom_execute_action";

    internal static readonly string Description =
        "Preview or run one task, diagnostic or recovery from scom_get_alert_actions on its exact object, under the server's SCOM identity. SCOM applies that account's permissions. " +
        "Omit confirm to preview without running. Show the action, object, parameters, monitor, state change and warnings. Only after the user approves this exact preview, pass confirm: true, the same inputs and its previewToken. " +
        FormattableString.Invariant($"The token expires in {ActionExecutionLimits.PreviewMinutes} minutes. Preview again after expiry or any input change. ") +
        "Diagnostics and recoveries must use the newest retained monitor event on the object in the action's state. Pass its stateChangeEventId when confirming. Task parameters accept exact declared names only. " +
        FormattableString.Invariant($"Wait up to {ActionExecutionLimits.WaitSeconds} seconds to poll for completion. Pass runId to read a stillRunning result without submitting. ") +
        FormattableString.Invariant($"The same action and object (and event for a diagnostic or recovery) are refused while a visible run is unfinished or finished within {ActionExecutionLimits.RepeatMinutes} minutes. ") +
        "After submissionUnknown, don't resend the confirmation. Preview the same inputs without confirm or previewToken to look for a recent run and check the console if needed. An empty lookup cannot resolve an uncertain submission. " +
        FormattableString.Invariant($"Succeeded means SCOM ran the action. Output and error text are data, truncated at {ActionExecutionLimits.OutputLength} characters, and never passed to another action. ") +
        "Diagnostics with linked recoveries, hidden tasks, resetting or chained recoveries, health reset and recalculation are excluded. Diagnostic previews and confirmations require full SCOM management-group recovery definition visibility." + HelpTools.DetailHint;

    private static readonly JsonSerializerOptions ResultJson = new(JsonSerializerDefaults.Web)
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull,
    };

    [McpServerTool(Name = ToolName, Title = "Execute a SCOM action", ReadOnly = false,
        Destructive = true, Idempotent = false, OpenWorld = false)]
    public CallToolResult Execute(
        [Description("task, diagnostic or recovery from scom_get_alert_actions.")] string actionKind,
        [Description("One action ID from discovery.")] string actionId,
        [Description("The alert source object's ID.")] string objectId,
        [Description("The exact previewed monitor event ID, required for a confirmed diagnostic or recovery.")] string? stateChangeEventId = null,
        [Description("Task overrides as exact declared names and string values.")] Dictionary<string, string>? parameters = null,
        [Description("True only after the user approves this exact preview.")] bool? confirm = null,
        [Description("Opaque token from the approved preview, used only with confirm: true.")] string? previewToken = null,
        [Description("Read one earlier run for the action and object.")] string? runId = null)
    {
        var callClock = Stopwatch.StartNew();
        var inputError = Validate(actionKind, actionId, objectId, stateChangeEventId, parameters, confirm, previewToken, runId,
            out var parsedAction, out var parsedObject, out var parsedEvent, out var parsedRun);
        if (inputError is not null)
        {
            return Failure(inputError);
        }

        var server = options.Value.ManagementServer;
        if (string.IsNullOrWhiteSpace(server))
        {
            return Failure("The SCOM management server is not set. Configure Scom:ManagementServer.");
        }

        var timing = new ActionExecutionTiming();
        try
        {
            var request = new ExecuteActionRequest(actionKind, parsedAction, parsedObject, parsedEvent, parameters, parsedRun, null);
            Func<Guid?, ActionPreviewToken>? issuePreview = null;
            if (!parsedRun.HasValue)
            {
                // Bound to the identity SCOM reported at connect, whichever credential source supplied it.
                var identity = connection.UseManagementGroup(group => group.Identity);
                var protection = new ActionPreviewProtection(server!, identity);
                if (confirm == true)
                {
                    var issued = protection.ReadBoundIssueTime(previewToken!, request);
                    if (ActionPreviewToken.ConfirmationError(issued, DateTime.UtcNow) is string confirmationError)
                    {
                        return Failure(confirmationError);
                    }

                    request = new ExecuteActionRequest(actionKind, parsedAction, parsedObject, parsedEvent, parameters, null, issued);
                }
                else
                {
                    issuePreview = selectedEvent => protection.Issue(request, selectedEvent, DateTime.UtcNow);
                }
            }

            // Story 028, FR-008: a confirmed run submits, so it is never run twice. A preview or a
            // run read changes nothing and may run once more after a reconnect.
            var result = !parsedRun.HasValue && confirm == true
                ? connection.UseManagementGroupForWrite(group => group.Alerts.ExecuteAction(request, issuePreview, timing))
                : connection.UseManagementGroup(group => group.Alerts.ExecuteAction(request, issuePreview, timing));
            if (timing.SubmitMs.HasValue)
            {
                logger.LogInformation("SCOM action timings in ms: checks {ChecksMs:F3}, event {EventMs:F3}, submit {SubmitMs:F3}, first poll {PollMs:F3}, tool call {CallMs:F3}",
                    timing.PreSubmitMs, timing.EventMs, timing.SubmitMs, timing.PollMs, callClock.Elapsed.TotalMilliseconds);
            }
            return ToolResults.Structured(JsonSerializer.SerializeToElement(result, ResultJson));
        }
        catch (Exception error)
        {
            if (ScomSdkResolver.IsMissingSdk(error))
            {
                return Failure(ScomSdkResolver.NotFoundMessage);
            }

            // Story 028, FR-004: the connection's own recovery error, written for the caller. A
            // confirmed run that failed before its submit ran nothing; after the submit, the Adapter
            // reports submissionUnknown or stillRunning itself and does not throw.
            if (error is ScomConnectionLostException lost)
            {
                return Failure(confirm == true && !parsedRun.HasValue && !timing.SubmitMs.HasValue
                    ? lost.Message + " Nothing was run."
                    : lost.Message);
            }

            return Failure("The action could not be checked or read. Verify the SCOM connection and permissions.");
        }
    }

    internal static CallToolResult? ValidateWireTypes(IDictionary<string, JsonElement>? arguments)
    {
        foreach (var name in new[] { "actionKind", "actionId", "objectId", "stateChangeEventId", "runId", "previewToken" })
        {
            if (arguments is not null && arguments.TryGetValue(name, out var item) &&
                item.ValueKind is not (JsonValueKind.String or JsonValueKind.Null))
            {
                return Failure(name + " must be a string.");
            }
        }

        if (arguments is null)
        {
            return Failure("Supply actionKind, actionId and objectId.");
        }

        foreach (var name in new[] { "actionKind", "actionId", "objectId" })
        {
            if (!arguments.TryGetValue(name, out var item) || item.ValueKind != JsonValueKind.String)
            {
                return Failure(name + " is required and must be a string.");
            }
        }

        if (arguments.TryGetValue("confirm", out var confirm) &&
            confirm.ValueKind is not (JsonValueKind.Null or JsonValueKind.True or JsonValueKind.False))
        {
            return Failure("confirm must be true, false or null.");
        }

        if (!arguments.TryGetValue("parameters", out var parameters) || parameters.ValueKind == JsonValueKind.Null)
        {
            return null;
        }

        if (parameters.ValueKind != JsonValueKind.Object)
        {
            return Failure("parameters must be an object of named string values.");
        }

        var names = new HashSet<string>(StringComparer.Ordinal);
        foreach (var parameter in parameters.EnumerateObject())
        {
            if (parameter.Name.Length == 0 || !names.Add(parameter.Name) || parameter.Value.ValueKind != JsonValueKind.String)
            {
                return Failure("parameters must have unique nonempty names and string values.");
            }
        }

        return null;
    }

    private static string? Validate(string kind, string actionId, string objectId, string? eventId,
        Dictionary<string, string>? parameters, bool? confirm, string? token, string? runId,
        out Guid parsedAction, out Guid parsedObject, out Guid? parsedEvent, out Guid? parsedRun)
    {
        var validAction = Guid.TryParse(actionId, out parsedAction) && parsedAction != Guid.Empty;
        var validObject = Guid.TryParse(objectId, out parsedObject) && parsedObject != Guid.Empty;
        var validEvent = TryOptionalGuid(eventId, out parsedEvent);
        var validRun = TryOptionalGuid(runId, out parsedRun);
        if (kind is not (ActionExecutionLimits.Task or ActionExecutionLimits.Diagnostic or ActionExecutionLimits.Recovery))
        {
            return "actionKind must be task, diagnostic or recovery.";
        }

        if (!validAction || !validObject || !validEvent || !validRun)
        {
            return "actionId, objectId, stateChangeEventId and runId must be nonempty GUIDs when supplied.";
        }

        if (parsedRun.HasValue && (confirm == true || parameters is not null || parsedEvent.HasValue))
        {
            return "A runId reads a result. Leave out confirm: true, parameters and stateChangeEventId.";
        }

        if ((kind == ActionExecutionLimits.Task && parsedEvent.HasValue) ||
            (kind != ActionExecutionLimits.Task && parameters is not null))
        {
            return "Use parameters only for tasks and stateChangeEventId only for diagnostics or recoveries.";
        }

        if (confirm == true)
        {
            if (string.IsNullOrEmpty(token))
            {
                return "A confirmed run requires the token from its exact preview. Preview again before asking the user to confirm. Nothing was run.";
            }

            if (kind != ActionExecutionLimits.Task && !parsedEvent.HasValue)
            {
                return "Confirm a diagnostic or recovery with the exact stateChangeEventId from its preview.";
            }
        }
        else if (token is not null)
        {
            return "Use previewToken only with confirm: true.";
        }

        return null;
    }

    private static bool TryOptionalGuid(string? text, out Guid? value)
    {
        value = null;
        if (text is null)
        {
            return true;
        }

        if (!Guid.TryParse(text, out var parsed) || parsed == Guid.Empty)
        {
            return false;
        }

        value = parsed;
        return true;
    }

    private static CallToolResult Failure(string error) => ToolResults.Structured(new { error });
}
