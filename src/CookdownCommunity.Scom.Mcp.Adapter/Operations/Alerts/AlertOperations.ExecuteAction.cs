using System;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using RuntimeTaskConfiguration = Microsoft.EnterpriseManagement.Runtime.TaskConfiguration;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using static CookdownCommunity.Scom.Mcp.Core.Alerts.ActionExecutionLimits;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal sealed partial class AlertOperations
{
    private const string RepeatUnavailable = "A recent run could not be ruled out. Nothing was run.";
    private const string CheckRefused = "The server's SCOM account could not read the action context. Nothing was run.";

    public object ExecuteAction(ExecuteActionRequest request, Func<Guid?, ActionPreviewToken>? issuePreview, ActionExecutionTiming timing)
    {
        if (request.RunId is Guid existing)
        {
            return ReadActionRun(request, existing, null, null, Stopwatch.StartNew(), timing);
        }

        var checks = Stopwatch.StartNew();
        try
        {
            return CheckAndExecuteAction(request, issuePreview, timing, checks);
        }
        catch (UnauthorizedAccessMonitoringException)
        {
            return new { error = CheckRefused };
        }
    }

    private object CheckAndExecuteAction(ExecuteActionRequest request, Func<Guid?, ActionPreviewToken>? issuePreview,
        ActionExecutionTiming timing, Stopwatch checks)
    {
        var group = Connection.Group;
        ManagementPackTask? task = null;
        ManagementPackDiagnostic? diagnostic = null;
        ManagementPackRecovery? recovery = null;
        try
        {
            switch (request.Kind)
            {
                case Task:
                    task = group.TaskConfiguration.GetTask(request.ActionId);
                    break;
                case Diagnostic:
                    diagnostic = group.Monitoring.GetDiagnostic(request.ActionId);
                    break;
                case Recovery:
                    recovery = group.Monitoring.GetRecovery(request.ActionId);
                    break;
            }
        }
        catch (ObjectNotFoundException)
        {
            return new { error = $"No {request.Kind} has ID {request.ActionId:D}." };
        }

        var definition = (ManagementPackElement?)task ?? (ManagementPackElement?)diagnostic ?? recovery;
        if (definition is null || definition.Id != request.ActionId)
        {
            return new { error = $"No {request.Kind} has ID {request.ActionId:D}." };
        }

        if (task is not null && AlertActionReads.IsHidden(task))
        {
            return new { error = "Hidden tasks cannot be run by this tool." };
        }

        if (recovery?.ResetMonitor == true)
        {
            return new { error = "Recoveries that reset the monitor cannot be run by this tool." };
        }

        if (recovery?.ExecuteOnDiagnostic is not null)
        {
            return new { error = "Recoveries chained to a diagnostic cannot be run by this tool." };
        }

        HealthState? executeOnState = diagnostic?.ExecuteOnState ?? recovery?.ExecuteOnState;
        if (task is null && !executeOnState.HasValue)
        {
            return new { error = $"This {request.Kind} does not declare an executable monitor state." };
        }

        var configuration = task is null ? null : new RuntimeTaskConfiguration();
        if (task is not null && request.Parameters is { Count: > 0 })
        {
            var declared = task.GetOverrideableParameters();
            foreach (var parameter in request.Parameters)
            {
                var matches = declared.Where(item => string.Equals(item.Name, parameter.Key, StringComparison.Ordinal)).Take(2).ToArray();
                if (matches.Length != 1)
                {
                    var names = string.Join(", ", declared.Select(item => item.Name).OrderBy(name => name, StringComparer.Ordinal));
                    return new { error = $"Unknown or ambiguous parameter name '{parameter.Key}'. Declared names: {names}." };
                }

                configuration!.Overrides.Add(new Pair<ManagementPackOverrideableParameter, string>(matches[0], parameter.Value));
            }
        }

        PartialMonitoringObject target;
        try
        {
            target = ObjectOperations.LoadExactObject(group, request.ObjectId);
        }
        catch (ObjectNotFoundException)
        {
            return new { error = $"No object has ID {request.ObjectId:D}." };
        }

        if (target is null)
        {
            return new { error = $"No object has ID {request.ObjectId:D}." };
        }

        var targetClass = diagnostic?.Target ?? recovery?.Target;
        var applicable = task is not null
            ? AlertActionReads.ReadTasks(group, target, new ManagementPackTaskCriteria(IdEquals(request.ActionId)))
                .Any(item => item.Id == request.ActionId)
            : targetClass is not null && target.IsInstanceOf(targetClass.GetElement());
        if (!applicable)
        {
            return new { error = $"The {request.Kind} {request.ActionId:D} does not apply to object {request.ObjectId:D}." };
        }

        MonitoringStateChangeEvent? stateEvent = null;
        ManagementPackMonitor? monitor = null;
        if (executeOnState is HealthState actionState)
        {
            var monitorId = (diagnostic?.Monitor ?? recovery?.Monitor)?.Id;
            if (monitorId is null)
            {
                return new { error = $"This {request.Kind} does not name a monitor." };
            }

            var eventClock = Stopwatch.StartNew();
            monitor = ReadMonitorFresh(monitorId.Value, cacheOnMiss: false).Monitor;
            var state = MonitorStateRead.Read(target, monitor);
            var events = state?.GetStateChangeEvents()?.Where(item => item is not null)
                .OrderByDescending(item => AsScomUtc(item.TimeGenerated)).ThenBy(item => item.Id).ToArray()
                ?? Array.Empty<MonitoringStateChangeEvent>();
            timing.EventMs = eventClock.Elapsed.TotalMilliseconds;
            stateEvent = request.EventId is Guid requested
                ? events.FirstOrDefault(item => item.Id == requested)
                : events.FirstOrDefault(item => item.NewHealthState == actionState);

            if (stateEvent is null)
            {
                return request.EventId is Guid missing
                    ? new { error = $"State change event {missing:D} is no longer retained on this monitor and object. Preview again." }
                    : new { error = $"Monitor {monitor.Id:D} on object {target.Id:D} has no retained event in state {HealthWord(actionState)}." };
            }

            if (stateEvent.MonitorId != monitor.Id || stateEvent.MonitoringObjectId != target.Id)
            {
                return new { error = "The retained event does not belong to this monitor and object. Nothing was run." };
            }

            if (stateEvent.NewHealthState != actionState)
            {
                return new { error = $"The event's new state is {HealthWord(stateEvent.NewHealthState)}, but the action requires {HealthWord(actionState)}." };
            }

            if (events[0].Id != stateEvent.Id)
            {
                var newest = events[0];
                return new { error = FormattableString.Invariant(
                    $"State change event {stateEvent.Id:D} is no longer the latest event. The monitor left that event's state at {AsScomUtc(newest.TimeGenerated):O}, entering {HealthWord(newest.NewHealthState)}. Nothing was run.") };
            }

            if (state?.HealthState != actionState)
            {
                return new { error = "The monitor is no longer in the event's state. Nothing was run." };
            }
        }

        var disabled = task is not null ? !task.Enabled : !AlertActionReads.IsEnabled(diagnostic?.Enabled ?? recovery!.Enabled);
        var warnings = new System.Collections.Generic.List<object>();
        if (disabled)
        {
            warnings.Add(new { code = "disabled", message = "The management pack declares this action disabled." });
        }

        if (stateEvent is not null && DateTime.UtcNow - AsScomUtc(stateEvent.TimeGenerated) > TimeSpan.FromHours(OldEventHours))
        {
            warnings.Add(new { code = "oldEvent", message = FormattableString.Invariant($"The state change event is more than {OldEventHours} hour old.") });
        }

        var visibleWarnings = warnings.Count == 0 ? null : warnings;
        using var coordination = ActionSubmissionMutex.TryAcquire(group.Id, request, stateEvent?.Id);
        if (coordination is null)
        {
            return new { error = "Another local request may be checking or submitting this action. Nothing was run." };
        }

        var repeat = RecentActionRun(request, stateEvent);
        if (repeat is not null)
        {
            return new { error = repeat };
        }

        if (diagnostic is not null && DiagnosticRecoveryGuard.Check(diagnostic.Id,
                () => group.Monitoring.GetRecoveries(ManagementPackRecoveryCriteria.Empty)?.Select(RecoveryDiagnosticLink))
            is string linkError)
        {
            return new { error = linkError };
        }

        timing.PreSubmitMs = checks.Elapsed.TotalMilliseconds;
        if (issuePreview is not null)
        {
            var pack = definition.GetManagementPack();
            var token = issuePreview(stateEvent?.Id);
            return new
            {
                preview = new
                {
                    action = new { kind = request.Kind, id = definition.Id, definition.Name,
                        displayName = NullIfEmpty(definition.DisplayName), managementPack = new { pack.Name, pack.Sealed },
                        disabled, executeOnState = executeOnState.HasValue ? HealthWord(executeOnState.Value) : null },
                    @object = new { target.Id, displayName = NullIfEmpty(target.DisplayName), path = NullIfEmpty(target.Path) },
                    parameters = request.Parameters,
                    monitor = monitor is null ? null : new { monitor.Id, monitor.Name, displayName = NullIfEmpty(monitor.DisplayName) },
                    stateChangeEvent = stateEvent is null ? null : new { stateEvent.Id, time = AsScomUtc(stateEvent.TimeGenerated),
                        oldState = HealthWord(stateEvent.OldHealthState), newState = HealthWord(stateEvent.NewHealthState) },
                    warnings = visibleWarnings,
                    previewToken = token.Value,
                    token.Expires,
                    message = "Nothing was run. After the user approves this preview, call before expires with the same inputs, confirm: true and the previewToken. Include stateChangeEventId for a diagnostic or recovery. Preview again after expiry.",
                },
            };
        }

        if (ActionPreviewToken.ConfirmationError(request.ConfirmedAtUtc, DateTime.UtcNow) is string confirmationError)
        {
            return new { error = confirmationError };
        }

        var from = DateTime.UtcNow;
        var submitClock = Stopwatch.StartNew();
        Guid runId;
        try
        {
            runId = task is not null ? group.TaskRuntime.SubmitTask(target, task, configuration!)
                : diagnostic is not null ? stateEvent!.SubmitDiagnostic(diagnostic)?.Id ?? Guid.Empty
                : stateEvent!.SubmitRecovery(recovery!)?.Id ?? Guid.Empty;
        }
        catch (Exception)
        {
            runId = Guid.Empty;
        }

        var to = DateTime.UtcNow;
        timing.SubmitMs = submitClock.Elapsed.TotalMilliseconds;
        if (runId == Guid.Empty)
        {
            return new { run = new { submitted = true, state = "submissionUnknown", actionKind = request.Kind,
                request.ActionId, request.ObjectId, stateChangeEventId = stateEvent?.Id, warnings = visibleWarnings,
                submitWindow = new { from, to },
                message = "SCOM may have started the run. Do not confirm again. Call without confirm or previewToken to look for a recent run, then check the console's Task Status or Health Explorer. An empty lookup cannot resolve the submission." } };
        }

        return ReadActionRun(request, runId, stateEvent?.Id, visibleWarnings, submitClock, timing);
    }

    private static (Guid RecoveryId, Guid? DiagnosticId) RecoveryDiagnosticLink(ManagementPackRecovery recovery)
    {
        if (recovery is null || recovery.Id == Guid.Empty)
        {
            return default;
        }

        return (recovery.Id, recovery.ExecuteOnDiagnostic?.Id);
    }

    private static string HealthWord(HealthState state) => state switch
    {
        HealthState.Success => nameof(HealthState.Success),
        HealthState.Warning => nameof(HealthState.Warning),
        HealthState.Error => nameof(HealthState.Error),
        HealthState.Uninitialized => nameof(HealthState.Uninitialized),
        _ => ((int)state).ToString(CultureInfo.InvariantCulture),
    };
}
