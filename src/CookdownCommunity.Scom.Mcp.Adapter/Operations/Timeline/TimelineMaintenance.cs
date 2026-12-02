using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// The maintenance source (research R8): each window history read only for objects in
/// maintenance now or whose maintenance changed at or after the window's start. Identical windows
/// on several objects merge into one entry.
/// </summary>
internal static class TimelineMaintenance
{
    public static TimelineRead Read(ManagementGroup group, TimelineSet set, TimelineSpan span, CancellationToken token)
    {
        var ids = set.Objects
            .Where(o => o.InMaintenanceMode || (o.MaintenanceModeLastModified.HasValue && o.MaintenanceModeLastModified.Value >= span.From))
            .Select(o => o.Id)
            .ToList();

        if (ids.Count == 0)
        {
            return TimelineRead.Empty();
        }

        var groups = new List<WindowGroup>();
        var byKey = new Dictionary<(DateTime Start, DateTime? End, string Comments), WindowGroup>();

        // The lab reader is not IDisposable; dispose it if a later SDK's is (story 006).
        var reader = group.EntityObjects.GetObjectReader<PartialMonitoringObject>(ids, ObjectQueryOptions.Default);
        try
        {
            foreach (var obj in reader)
            {
                token.ThrowIfCancellationRequested();

#pragma warning disable CS0618
                // C23: the SDK's only maintenance history read is [Obsolete].
                var history = obj.GetMaintenanceWindowHistory();
#pragma warning restore CS0618

                if (history is null)
                {
                    continue;
                }

                var @object = new ObjectRef(obj.Id, obj.DisplayName ?? string.Empty);

                foreach (var window in history)
                {
                    var start = AsScomUtc(window.StartTime);
                    var end = window.EndTime.HasValue ? AsScomUtc(window.EndTime.Value) : (DateTime?)null;

                    // C23 saw a row ending before it started: an empty interval.
                    if (end.HasValue && end.Value < start)
                    {
                        continue;
                    }

                    if (start > span.To || (end.HasValue && end.Value < span.From))
                    {
                        continue;
                    }

                    var key = (start, end, window.Comments ?? string.Empty);
                    if (!byKey.TryGetValue(key, out var windowGroup))
                    {
                        windowGroup = new WindowGroup(
                            start,
                            end,
                            window.Reason.ToString(),
                            NullIfEmpty(window.Comments),
                            window.User ?? string.Empty,
                            AsScomUtc(window.ScheduledEndTime));
                        byKey[key] = windowGroup;
                        groups.Add(windowGroup);
                    }

                    if (!windowGroup.Objects.Any(o => o.Id == @object.Id))
                    {
                        windowGroup.Objects.Add(@object);
                    }
                }
            }
        }
        finally
        {
            (reader as IDisposable)?.Dispose();
        }

        var candidates = new List<TimelineCandidate>();

        foreach (var windowGroup in groups)
        {
            var objects = windowGroup.Objects
                .OrderBy(o => o.DisplayName, StringComparer.OrdinalIgnoreCase)
                .ThenBy(o => o.Id)
                .ToList();

            var start = windowGroup.Start;
            var end = windowGroup.End;

            if (start >= span.From && start <= span.To)
            {
                Add(candidates, windowGroup, objects, start, TimelineEntry.MaintenanceStarted);
            }

            if (end.HasValue && end.Value >= span.From && end.Value <= span.To)
            {
                Add(candidates, windowGroup, objects, end.Value, TimelineEntry.MaintenanceEnded);
            }

            if (start < span.From && (!end.HasValue || end.Value > span.From))
            {
                Add(candidates, windowGroup, objects, span.From, TimelineEntry.MaintenanceOngoing);
            }
        }

        return TimelineRead.Whole(candidates);
    }

    private static void Add(List<TimelineCandidate> candidates, WindowGroup windowGroup, List<ObjectRef> objects, DateTime time, string kind)
    {
        var entry = new TimelineEntry(
            time,
            TimelineSourceSummary.Maintenance,
            kind,
            @object: objects.Count == 1 ? objects[0] : null,
            objects: objects.Count > 1 ? objects.AsReadOnly() : null,
            reason: windowGroup.Reason,
            comments: windowGroup.Comments,
            user: windowGroup.User,
            start: windowGroup.Start,
            scheduledEnd: windowGroup.ScheduledEnd);

        var id = objects[0].Id.ToString("D") + ":" + windowGroup.Start.Ticks.ToString(CultureInfo.InvariantCulture) + ":" + kind;
        candidates.Add(new TimelineCandidate(entry, id));
    }

    /// <summary>The windows with one start, end and comments, across objects; the first window's fields.</summary>
    private sealed class WindowGroup
    {
        public WindowGroup(DateTime start, DateTime? end, string reason, string? comments, string user, DateTime scheduledEnd)
        {
            Start = start;
            End = end;
            Reason = reason;
            Comments = comments;
            User = user;
            ScheduledEnd = scheduledEnd;
        }

        public DateTime Start { get; }

        public DateTime? End { get; }

        public string Reason { get; }

        public string? Comments { get; }

        public string User { get; }

        public DateTime ScheduledEnd { get; }

        public List<ObjectRef> Objects { get; } = new List<ObjectRef>();
    }
}
