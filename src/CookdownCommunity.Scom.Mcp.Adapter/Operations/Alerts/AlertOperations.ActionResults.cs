using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Alerts;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using static CookdownCommunity.Scom.Mcp.Core.Alerts.ActionExecutionLimits;
using TaskResultCriteria = Microsoft.EnterpriseManagement.Runtime.TaskResultCriteria;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Alerts;

internal sealed partial class AlertOperations
{
    private static readonly int[] PollWaits = [1, 2, 4, 8];

    private string? RecentActionRun(ExecuteActionRequest request, MonitoringStateChangeEvent? stateEvent)
    {
        var cutoff = DateTime.UtcNow.AddMinutes(-RepeatMinutes);
        try
        {
            IEnumerable<RunRow> candidates;
            if (request.Kind == Task)
            {
                var criterion = FormattableString.Invariant(
                    $"TaskId = '{request.ActionId:D}' AND TargetObjectId = '{request.ObjectId:D}'");
                var runtime = Connection.Group.TaskRuntime;
                var unfinished = runtime.GetTaskResults(new TaskResultCriteria(criterion + " AND TimeFinished IS NULL"));
                if (unfinished.Count >= ResultCap)
                {
                    return RepeatUnavailable;
                }

                var literal = cutoff.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);
                var finished = runtime.GetTaskResults(new TaskResultCriteria(criterion + $" AND TimeFinished >= '{literal}'"));
                candidates = unfinished.Concat(finished).Take(ResultCap)
                    .Select(item => new RunRow(item.BatchId, item.TaskId, item.TargetObjectId, item.Status.ToString(), item.TimeFinished));
            }
            else if (request.Kind == Diagnostic)
            {
                candidates = stateEvent!.GetDiagnosticResults().Take(ResultCap)
                    .Select(item => new RunRow(item.Id, item.DiagnosticId, item.TargetObjectId, item.Status.ToString(), item.TimeFinished));
            }
            else
            {
                candidates = stateEvent!.GetRecoveryResults().Take(ResultCap)
                    .Select(item => new RunRow(item.Id, item.RecoveryId, item.TargetObjectId, item.Status.ToString(), item.TimeFinished));
            }

            var rows = candidates.ToArray();
            if (rows.Length >= ResultCap)
            {
                return RepeatUnavailable;
            }

            var recent = rows.Where(row => row.Matches(request) && (!row.Finished.HasValue || AsScomUtc(row.Finished.Value) >= cutoff))
                .OrderBy(row => row.Finished.HasValue)
                .ThenByDescending(row => row.Finished)
                .FirstOrDefault();
            return recent is null ? null
                : $"A recent or unfinished run has runId {recent.Id:D} and status {recent.Status}. Read it with runId. Nothing was run.";
        }
        catch (Exception)
        {
            return RepeatUnavailable;
        }
    }

    private object ReadActionRun(ExecuteActionRequest request, Guid runId, Guid? submittedEventId,
        IReadOnlyList<object>? warnings, Stopwatch clock, ActionExecutionTiming timing)
    {
        var submitted = !request.RunId.HasValue;
        var deadline = TimeSpan.FromSeconds(WaitSeconds);
        RunRow? lastRow = null;
        for (var index = 0; ; index++)
        {
            var deadlinePoll = clock.Elapsed >= deadline;
            var pollClock = Stopwatch.StartNew();
            try
            {
                var rows = FindRunRows(request.Kind, runId);
                if (rows.Length > 1 || (rows.Length == 1 &&
                    (rows[0].Id != runId || !rows[0].Matches(request))))
                {
                    if (!submitted)
                    {
                        return new { error = $"Run {runId:D} is not one run of this action on this object. Nothing was run." };
                    }

                    lastRow = null;
                    break;
                }

                if (rows.Length == 1)
                {
                    lastRow = rows[0];
                    if (lastRow.Finished.HasValue)
                    {
                        break;
                    }
                }
            }
            catch (Exception)
            {
                if (!submitted)
                {
                    return new { error = "The server could not read the requested SCOM run. Nothing was run." };
                }
            }
            finally
            {
                timing.PollMs ??= pollClock.Elapsed.TotalMilliseconds;
            }

            if (deadlinePoll)
            {
                break;
            }

            var remaining = deadline - clock.Elapsed;
            var delay = index < PollWaits.Length ? TimeSpan.FromSeconds(PollWaits[index]) : remaining;
            var wait = remaining < delay ? remaining : delay;
            if (wait > TimeSpan.Zero)
            {
                Thread.Sleep(wait);
            }
        }

        if (!submitted && lastRow is null)
        {
            return new { error = $"No run with ID {runId:D} is visible for this action and object. It may be unknown, not visible yet, groomed or outside the account's scope. Nothing was run." };
        }

        var output = BoundText(lastRow?.Output);
        var error = BoundText(lastRow?.ErrorText);
        var finished = lastRow?.Finished.HasValue == true;
        return new
        {
            run = new
            {
                runId, submitted, state = finished ? "finished" : "stillRunning", actionKind = request.Kind,
                request.ActionId, request.ObjectId, stateChangeEventId = submittedEventId,
                status = lastRow?.Status,
                time = Utc(lastRow?.Scheduled), started = Utc(lastRow?.Started), finished = Utc(lastRow?.Finished),
                output = output.Text, outputCut = output.Cut, outputLength = output.OriginalLength,
                errorText = error.Text, errorTextCut = error.Cut, errorTextLength = error.OriginalLength,
                errorCode = lastRow?.ErrorCode is null or 0 ? null : lastRow.ErrorCode,
                submittedBy = NullIfEmpty(lastRow?.SubmittedBy), warnings,
                message = finished ? null : "Read this run later with actionKind, actionId, objectId and runId.",
            },
        };
    }

    private RunRow[] FindRunRows(string kind, Guid id)
    {
        var group = Connection.Group;
        if (kind == Task)
        {
            return group.TaskRuntime.GetTaskResultsByBatchId(id).Take(2).Select(row =>
                new RunRow(row.BatchId, row.TaskId, row.TargetObjectId, row.Status.ToString(), row.TimeFinished,
                    row.TimeScheduled, row.TimeStarted, row.Output, row.ErrorMessage, row.ErrorCode, row.SubmittedBy)).ToArray();
        }

        return kind == Diagnostic
            ? group.Monitoring.GetDiagnosticResults(new DiagnosticResultCriteria(IdEquals(id))).Take(2).Select(row =>
                new RunRow(row.Id, row.DiagnosticId, row.TargetObjectId, row.Status.ToString(), row.TimeFinished,
                    row.TimeScheduled, row.TimeStarted, row.Output, row.ErrorMessage, row.ErrorCode, row.SubmittedBy)).ToArray()
            : group.Monitoring.GetRecoveryResults(new RecoveryResultCriteria(IdEquals(id))).Take(2).Select(row =>
                new RunRow(row.Id, row.RecoveryId, row.TargetObjectId, row.Status.ToString(), row.TimeFinished,
                    row.TimeScheduled, row.TimeStarted, row.Output, row.ErrorMessage, row.ErrorCode, row.SubmittedBy)).ToArray();
    }

    private static (string? Text, bool? Cut, int? OriginalLength) BoundText(string? text)
    {
        if (text is null || text.Length <= OutputLength)
        {
            return (text, null, null);
        }

        var cut = char.IsHighSurrogate(text[OutputLength - 1]) && char.IsLowSurrogate(text[OutputLength])
            ? OutputLength - 1 : OutputLength;
        return (text.Substring(0, cut), true, text.Length);
    }

    private static DateTime? Utc(DateTime? date) => date.HasValue ? AsScomUtc(date.Value) : (DateTime?)null;

    private sealed class RunRow(Guid id, Guid actionId, Guid objectId, string status, DateTime? finished,
        DateTime? scheduled = null, DateTime? started = null, string? output = null, string? errorText = null,
        int? errorCode = null, string? submittedBy = null)
    {
        public Guid Id { get; } = id;
        public string Status { get; } = status;
        public DateTime? Finished { get; } = finished;
        public DateTime? Scheduled { get; } = scheduled;
        public DateTime? Started { get; } = started;
        public string? Output { get; } = output;
        public string? ErrorText { get; } = errorText;
        public int? ErrorCode { get; } = errorCode;
        public string? SubmittedBy { get; } = submittedBy;

        public bool Matches(ExecuteActionRequest request) =>
            actionId == request.ActionId && objectId == request.ObjectId;
    }
}
