using System;
using System.Collections.Generic;
using System.Linq;
using System.Threading;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// The health-changes source (research R7): the top monitor's changes, read only for objects
/// whose health changed at or after the window's start.
/// </summary>
internal static class TimelineStateChanges
{
    public static TimelineRead Read(ManagementGroup group, TimelineSet set, TimelineSpan span, CancellationToken token)
    {
        var ids = set.Objects
            .Where(o => o.StateLastModified.HasValue && o.StateLastModified.Value >= span.From)
            .Select(o => o.Id)
            .ToList();

        if (ids.Count == 0)
        {
            return TimelineRead.Empty();
        }

        var found = group.Monitoring.GetMonitors(new ManagementPackMonitorCriteria("Name = 'System.Health.EntityState'"));
        if (found is null || found.Count != 1)
        {
            throw new InvalidOperationException("SCOM returned " + (found?.Count ?? 0) + " monitors named System.Health.EntityState.");
        }

        // Typed as IEnumerable so the current overload is chosen: an array binds to the
        // [Obsolete] ICollection overload (CS0618).
        IEnumerable<ManagementPackMonitor> monitors = new[] { found[0] };

        var candidates = new List<TimelineCandidate>();

        // The lab reader is not IDisposable; dispose it if a later SDK's is (story 006).
        var reader = group.EntityObjects.GetObjectReader<PartialMonitoringObject>(ids, ObjectQueryOptions.Default);
        try
        {
            foreach (var obj in reader)
            {
                token.ThrowIfCancellationRequested();

                var state = obj.GetMonitoringStates(monitors)?.FirstOrDefault();
                if (state is null || state.Id is null)
                {
                    continue;
                }

                var events = state.GetStateChangeEvents();
                if (events is null)
                {
                    continue;
                }

                var @object = new ObjectRef(obj.Id, obj.DisplayName ?? string.Empty);

                foreach (var change in events)
                {
                    var time = AsScomUtc(change.TimeGenerated);
                    if (time < span.From || time > span.To)
                    {
                        continue;
                    }

                    var entry = new TimelineEntry(
                        time,
                        TimelineSourceSummary.StateChanges,
                        TimelineEntry.HealthChange,
                        @object: @object,
                        oldState: ObjectOperations.Words(change.OldHealthState),
                        newState: ObjectOperations.Words(change.NewHealthState));

                    candidates.Add(new TimelineCandidate(entry, change.Id.ToString("D")));
                }
            }
        }
        finally
        {
            (reader as IDisposable)?.Dispose();
        }

        return TimelineRead.Whole(candidates);
    }
}
