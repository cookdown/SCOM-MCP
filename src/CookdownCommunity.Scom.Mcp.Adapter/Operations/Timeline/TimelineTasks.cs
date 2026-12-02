using System;
using System.Collections.Generic;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using RuntimeTaskResult = Microsoft.EnterpriseManagement.Runtime.TaskResult;
using RuntimeTaskResultCriteria = Microsoft.EnterpriseManagement.Runtime.TaskResultCriteria;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// The task-runs source (research R9): one read from the target with the three-argument
/// overload, which lab check L3 proved, so the chunked fallback is not used.
/// </summary>
internal static class TimelineTasks
{
    public static TimelineRead Read(
        ManagementGroup group,
        Guid targetId,
        TraversalDepth depth,
        TimelineSet set,
        TimelineSpan span,
        Func<Guid, string> taskNames,
        CancellationToken token)
    {
        var text = "TimeScheduled >= '" + span.Lower + "' AND TimeScheduled <= '" + span.Upper + "'";

        token.ThrowIfCancellationRequested();
        IList<RuntimeTaskResult> rows = group.TaskRuntime.GetTaskResults(targetId, new RuntimeTaskResultCriteria(text), depth);

        var candidates = new List<TimelineCandidate>();

        foreach (var row in rows ?? Array.Empty<RuntimeTaskResult>())
        {
            var info = set.Find(row.TargetObjectId);
            if (info is null)
            {
                continue;
            }

            var time = AsScomUtc(row.TimeScheduled);
            if (time < span.From || time > span.To)
            {
                continue;
            }

            token.ThrowIfCancellationRequested();

            var entry = new TimelineEntry(
                time,
                TimelineSourceSummary.Tasks,
                TimelineEntry.TaskRun,
                @object: new ObjectRef(info.Id, info.DisplayName),
                taskName: taskNames(row.TaskId),
                status: row.Status.ToString(),
                submittedBy: NullIfEmpty(row.SubmittedBy),
                started: row.TimeStarted.HasValue ? AsScomUtc(row.TimeStarted.Value) : (DateTime?)null,
                finished: row.TimeFinished.HasValue ? AsScomUtc(row.TimeFinished.Value) : (DateTime?)null);

            candidates.Add(new TimelineCandidate(entry, row.Id.ToString("D")));
        }

        return TimelineRead.Whole(candidates);
    }
}
