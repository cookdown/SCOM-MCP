using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Core.Timeline;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;
using TaskStatus = System.Threading.Tasks.TaskStatus;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Timeline;

/// <summary>
/// The timeline operations area (research R2, R3, R10, R11). Phase 1 reads the anchor, the target
/// and the object set one after another; phase 2 reads the sources together under one time limit.
/// The window, the target, the set and each finished source are cached for at most
/// <see cref="TimelineLimits.CacheSeconds"/>.
/// </summary>
internal sealed class TimelineOperations : BaseManagementGroupOperation, ITimelineOperations
{
    private const string TimelineKeyPrefix = "timeline:";

    private const string TaskKeyPrefix = "config:task:";

    public TimelineOperations(ManagementGroupConnection connection)
        : base(connection)
    {
    }

    public TimelineLookup GetTimeline(TimelineRequest request)
    {
        Check(request);

        // Step 2: sweep and look up the cache (R11). A lost connection is recovered before this
        // call starts, with a new connection and an empty cache (story 028, FR-001 and FR-005).
        Sweep(request.NowUtc);

        var isAlert = request.AlertId.HasValue;
        var id = isAlert ? request.AlertId!.Value : request.ObjectId!.Value;
        var key = TimelineKeyPrefix + (isAlert ? "alert" : "object") + ":" + id.ToString("D") + ":" + request.Children + ":" + request.Hours.ToString(CultureInfo.InvariantCulture);

        CacheEntry entry;
        if (Cache.TryGetValue(key, out var cached)
            && cached is Timed<CacheEntry> timed
            && (request.NowUtc - timed.ReadAtUtc).TotalSeconds <= TimelineLimits.CacheSeconds)
        {
            entry = timed.Value;
        }
        else
        {
            // Step 3: phase 1, on a miss (R2, R3).
            var lookup = ReadPhaseOne(request, isAlert, id, out var fresh);
            if (lookup is not null)
            {
                return lookup;
            }

            entry = fresh!;
            Cache[key] = new Timed<CacheEntry>(entry, request.NowUtc);
        }

        // Step 4: choose the sources to read.
        var served = new Dictionary<string, CachedSource>(StringComparer.Ordinal);
        var toRead = new List<string>();

        foreach (var name in TimelineSourceSummary.AllSources)
        {
            if (!request.Sources.Contains(name))
            {
                continue;
            }

            if (entry.Sources.TryGetValue(name, out var source)
                && (request.Limit <= source.LimitUsed || source.Complete))
            {
                served[name] = source;
            }
            else
            {
                toRead.Add(name);
            }
        }

        // Step 5: phase 2 (R10).
        var results = toRead.Count == 0
            ? new Dictionary<string, (IReadOnlyList<TimelineCandidate> Kept, TimelineSourceSummary Summary)>(StringComparer.Ordinal)
            : ReadPhaseTwo(request, entry, toRead);

        // Step 6: served sources, chosen again for this call's limit.
        foreach (var pair in served)
        {
            var source = pair.Value;
            results[pair.Key] = TimelineSelection.Select(
                new TimelineRead(source.Kept, source.Total, source.Complete, source.CutReason),
                entry.Span.Anchor,
                request.Limit,
                pair.Key,
                source.ReadAt);
        }

        // Step 7: the result.
        var summaries = new List<TimelineSourceSummary>();
        var candidates = new List<TimelineCandidate>();

        foreach (var name in TimelineSourceSummary.AllSources)
        {
            if (!results.TryGetValue(name, out var result))
            {
                continue;
            }

            summaries.Add(result.Summary);
            candidates.AddRange(result.Kept);
        }

        var entries = TimelineSelection.Merge(candidates).Select(c => c.Entry).ToList().AsReadOnly();

        return new TimelineLookup(new TimelineResult(entry.Target, entry.Window, summaries.AsReadOnly(), entries));
    }

    /// <summary>Step 1: the request's ranges, as <c>ObjectOperations.GetObject</c> checks its own.</summary>
    private static void Check(TimelineRequest request)
    {
        if (request is null)
        {
            throw new ArgumentNullException(nameof(request));
        }

        if (request.AlertId.HasValue == request.ObjectId.HasValue)
        {
            throw new ArgumentException("Pass exactly one of AlertId and ObjectId.", nameof(request));
        }

        if (request.Hours < TimelineLimits.MinimumHours || request.Hours > TimelineLimits.MaximumHours)
        {
            throw new ArgumentOutOfRangeException(nameof(request), request.Hours, "Expected Hours of " + TimelineLimits.MinimumHours + " to " + TimelineLimits.MaximumHours + ".");
        }

        if (request.Limit < 1 || request.Limit > TimelineLimits.MaximumLimit)
        {
            throw new ArgumentOutOfRangeException(nameof(request), request.Limit, "Expected Limit of 1 to " + TimelineLimits.MaximumLimit + ".");
        }

        if (request.Children != TimelineTarget.Hosting && request.Children != TimelineTarget.Containment && request.Children != TimelineTarget.None)
        {
            throw new ArgumentOutOfRangeException(nameof(request), request.Children, "Expected Children of " + TimelineTarget.Hosting + ", " + TimelineTarget.Containment + " or " + TimelineTarget.None + ".");
        }

        if (request.Sources is null || request.Sources.Count == 0)
        {
            throw new ArgumentException("Pass at least one source.", nameof(request));
        }

        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var name in request.Sources)
        {
            if (name is null || !TimelineSourceSummary.AllSources.Contains(name))
            {
                throw new ArgumentOutOfRangeException(nameof(request), name, "Expected sources from " + string.Join(", ", TimelineSourceSummary.AllSources) + ".");
            }

            if (!seen.Add(name))
            {
                throw new ArgumentException("Source " + name + " is repeated.", nameof(request));
            }
        }
    }

    /// <summary>Removes every timeline entry older than <see cref="TimelineLimits.CacheSeconds"/>.</summary>
    private void Sweep(DateTime nowUtc)
    {
        foreach (var pair in Cache)
        {
            if (pair.Key.StartsWith(TimelineKeyPrefix, StringComparison.Ordinal)
                && pair.Value is Timed<CacheEntry> timed
                && (nowUtc - timed.ReadAtUtc).TotalSeconds > TimelineLimits.CacheSeconds)
            {
                Cache.TryRemove(pair.Key, out _);
            }
        }
    }

    /// <summary>
    /// Phase 1 (R2, R3): the anchor, the target, the group check, the object set and the window.
    /// Returns a not-found lookup, which is not cached, or null with <paramref name="entry"/> set.
    /// Any other exception propagates as the call's error.
    /// </summary>
    private TimelineLookup? ReadPhaseOne(TimelineRequest request, bool isAlert, Guid id, out CacheEntry? entry)
    {
        entry = null;
        var group = Connection.Group;

        Guid objectId;
        DateTime? raised = null;

        if (isAlert)
        {
            var properties = new[]
            {
                MonitoringAlertProperty.Id,
                MonitoringAlertProperty.MonitoringObjectId,
                MonitoringAlertProperty.TimeRaised,
                MonitoringAlertProperty.LastModified,
            };

            // As story 004: LastModified is required or the server refuses the query; the
            // lastModified argument is a changed-since filter and stays null.
            IDictionary<MonitoringAlertProperty, object>? row = null;
            using (var reader = group.OperationalData.GetPartialMonitoringAlertReader(
                new MonitoringAlertCriteria("Id = '" + id.ToString("D") + "'"), null, properties))
            {
                if (reader.Read())
                {
                    row = reader.GetPartialMonitoringAlert();
                }
            }

            if (row is null)
            {
                return new TimelineLookup(notFound: "No alert has ID " + id.ToString("D") + ".");
            }

            objectId = (Guid)Required(row, MonitoringAlertProperty.MonitoringObjectId, nameof(MonitoringAlertProperty.MonitoringObjectId));
            raised = AsScomUtc((DateTime)Required(row, MonitoringAlertProperty.TimeRaised, nameof(MonitoringAlertProperty.TimeRaised)));
        }
        else
        {
            objectId = id;
        }

        PartialMonitoringObject target;
        try
        {
            target = group.EntityObjects.GetObject<PartialMonitoringObject>(objectId, new ObjectQueryOptions());
        }
        catch (ObjectNotFoundException)
        {
            return new TimelineLookup(notFound: isAlert
                ? "Alert " + id.ToString("D") + " was raised on object " + objectId.ToString("D") + ", which SCOM no longer has."
                : "No object has ID " + id.ToString("D") + ".");
        }

        var isGroup = target.IsInstanceOf(group.EntityTypes.GetClass(SystemClass.Group));
        var set = TimelineObjectSet.Read(group, target, request.Children, isGroup);

        var now = request.NowUtc;
        DateTime from;
        DateTime to;
        DateTime anchor;

        if (raised.HasValue)
        {
            var half = TimeSpan.FromHours(request.Hours / 2.0);
            from = raised.Value - half;
            to = raised.Value + half;
            if (to > now)
            {
                from = now - TimeSpan.FromHours(request.Hours);
                to = now;
            }

            anchor = raised.Value;
        }
        else
        {
            from = now - TimeSpan.FromHours(request.Hours);
            to = now;
            anchor = now;
        }

        var targetRecord = new TimelineTarget(
            new TimelineObject(target.Id, target.DisplayName ?? string.Empty, AsScomUtc(target.TimeAdded), path: NullIfEmpty(target.Path)),
            request.Children,
            set.Objects.Count,
            alertId: request.AlertId,
            readAsGroup: set.ReadAsGroup ? true : null,
            objectsCut: set.Cut ? true : null);

        entry = new CacheEntry(targetRecord, new TimelineWindow(from, to), TimelineSpan.Create(from, to, anchor), set);
        return null;
    }

    /// <summary>
    /// Phase 2 (R10): one task per source, all sharing one token and one deadline. A finished
    /// source is chosen for the call's limit and cached; a failed or timed-out one is not.
    /// </summary>
    private Dictionary<string, (IReadOnlyList<TimelineCandidate> Kept, TimelineSourceSummary Summary)> ReadPhaseTwo(
        TimelineRequest request, CacheEntry entry, List<string> toRead)
    {
        var group = Connection.Group;
        var set = entry.Set;
        var span = entry.Span;
        var targetId = entry.Target.Object.Id;
        var depth = set.Objects.Count > 1 ? TraversalDepth.Recursive : TraversalDepth.OneLevel;

        // Read before the tasks start, and only when alerts are read; story 003 caches them. A
        // failure here fails only the alerts source, as any phase 2 exception does (contract).
        IReadOnlyDictionary<int, string> stateNames = new Dictionary<int, string>();
        Exception? stateNamesError = null;
        if (toRead.Contains(TimelineSourceSummary.Alerts))
        {
            try
            {
                var names = new Dictionary<int, string>();
                foreach (var state in Connection.Alerts.GetResolutionStates())
                {
                    names[state.Code] = state.Name;
                }

                stateNames = names;
            }
            catch (Exception ex)
            {
                stateNamesError = ex;
            }
        }

        Func<Guid, string> taskNames = taskId => TaskName(taskId, request.NowUtc);

        var phaseStart = DateTime.UtcNow;
        var deadline = phaseStart.AddSeconds(TimelineLimits.SourceTimeLimitSeconds);

        // Not disposed: a timed-out task may still hold its token after this call returns (plan,
        // Complexity Tracking).
        var cts = new CancellationTokenSource();
        var token = cts.Token;

        var tasks = new List<(string Name, Task<TimelineRead> Task)>();
        foreach (var name in toRead)
        {
            if (name == TimelineSourceSummary.Alerts && stateNamesError is not null)
            {
                tasks.Add((name, Task.FromException<TimelineRead>(stateNamesError)));
                continue;
            }

            Func<TimelineRead> read;
            switch (name)
            {
                case TimelineSourceSummary.Alerts:
                    read = () => TimelineAlerts.Read(group, targetId, depth, set, span, stateNames, Connection.Alerts.MarkCacheDirty, token);
                    break;
                case TimelineSourceSummary.Events:
                    read = () => TimelineEvents.Read(group, targetId, depth, set, span, token);
                    break;
                case TimelineSourceSummary.StateChanges:
                    read = () => TimelineStateChanges.Read(group, set, span, token);
                    break;
                case TimelineSourceSummary.Maintenance:
                    read = () => TimelineMaintenance.Read(group, set, span, token);
                    break;
                case TimelineSourceSummary.Tasks:
                    read = () => TimelineTasks.Read(group, targetId, depth, set, span, taskNames, token);
                    break;
                default:
                    throw new InvalidOperationException("Unknown source " + name + ".");
            }

            tasks.Add((name, Task.Run(read)));
        }

        foreach (var (_, task) in tasks)
        {
            var remaining = deadline - DateTime.UtcNow;
            if (remaining <= TimeSpan.Zero)
            {
                break;
            }

            try
            {
                task.Wait(remaining);
            }
            catch (AggregateException)
            {
                // A faulted task; its exception is read below.
            }
        }

        // Each task's state is taken before the cancel, so a task cancelled now still counts as timed out.
        var outcomes = tasks.Select(t => (t.Name, t.Task, t.Task.Status)).ToList();
        cts.Cancel();

        var results = new Dictionary<string, (IReadOnlyList<TimelineCandidate> Kept, TimelineSourceSummary Summary)>(StringComparer.Ordinal);

        foreach (var (name, task, status) in outcomes)
        {
            if (status == TaskStatus.RanToCompletion)
            {
                var read = task.Result;
                var selected = TimelineSelection.Select(read, span.Anchor, request.Limit, name, phaseStart);
                var complete = selected.Summary.Status == TimelineSourceSummary.Complete || selected.Summary.Status == TimelineSourceSummary.None;
                entry.Sources[name] = new CachedSource(selected.Kept, selected.Summary, request.Limit, phaseStart, read.Total, complete, read.CutReason);
                results[name] = selected;
            }
            else if (status == TaskStatus.Faulted)
            {
                var reason = task.Exception?.GetBaseException().Message ?? "The read failed.";
                results[name] = (Array.Empty<TimelineCandidate>(), new TimelineSourceSummary(name, TimelineSourceSummary.Failed, 0, reason: reason));
            }
            else
            {
                results[name] = (Array.Empty<TimelineCandidate>(), new TimelineSourceSummary(
                    name,
                    TimelineSourceSummary.TimedOut,
                    0,
                    reason: "The read did not finish within " + TimelineLimits.SourceTimeLimitSeconds.ToString(CultureInfo.InvariantCulture) + " seconds."));
            }
        }

        return results;
    }

    /// <summary>The task's display name, else its name, else its ID when SCOM no longer has it (R9, R11).</summary>
    private string TaskName(Guid taskId, DateTime nowUtc)
    {
        var key = TaskKeyPrefix + taskId.ToString("D");

        if (Cache.TryGetValue(key, out var cached)
            && cached is Timed<string> timed
            && (nowUtc - timed.ReadAtUtc).TotalSeconds <= ConfigurationCacheSeconds)
        {
            return timed.Value;
        }

        string name;
        try
        {
            var task = Connection.Group.TaskConfiguration.GetTask(taskId);
            name = NullIfEmpty(task.DisplayName) ?? NullIfEmpty(task.Name) ?? taskId.ToString("D");
        }
        catch (ObjectNotFoundException)
        {
            name = taskId.ToString("D");
        }

        Cache[key] = new Timed<string>(name, nowUtc);
        return name;
    }

    /// <summary>A column's value, or a plain error naming the column when the reader did not return it.</summary>
    private static object Required(IDictionary<MonitoringAlertProperty, object> row, MonitoringAlertProperty property, string propertyName)
    {
        if (!row.TryGetValue(property, out var value))
        {
            throw new InvalidOperationException("The partial alert reader did not return " + propertyName + ".");
        }

        return value;
    }

    /// <summary>One cached timeline: the target, the window, the set and each finished source.</summary>
    private sealed class CacheEntry
    {
        public CacheEntry(TimelineTarget target, TimelineWindow window, TimelineSpan span, TimelineSet set)
        {
            Target = target;
            Window = window;
            Span = span;
            Set = set;
        }

        public TimelineTarget Target { get; }

        public TimelineWindow Window { get; }

        public TimelineSpan Span { get; }

        public TimelineSet Set { get; }

        public ConcurrentDictionary<string, CachedSource> Sources { get; } = new ConcurrentDictionary<string, CachedSource>(StringComparer.Ordinal);
    }

    /// <summary>
    /// One source's cached read. <see cref="Complete"/> is true only when the status was
    /// <c>complete</c> or <c>none</c>, so <see cref="Kept"/> holds every entry the read matched.
    /// <see cref="Total"/> and <see cref="CutReason"/> are the read's own.
    /// </summary>
    private sealed class CachedSource
    {
        public CachedSource(
            IReadOnlyList<TimelineCandidate> kept,
            TimelineSourceSummary summary,
            int limitUsed,
            DateTime readAt,
            int? total,
            bool complete,
            string? cutReason)
        {
            Kept = kept;
            Summary = summary;
            LimitUsed = limitUsed;
            ReadAt = readAt;
            Total = total;
            Complete = complete;
            CutReason = cutReason;
        }

        public IReadOnlyList<TimelineCandidate> Kept { get; }

        public TimelineSourceSummary Summary { get; }

        public int LimitUsed { get; }

        public DateTime ReadAt { get; }

        public int? Total { get; }

        public bool Complete { get; }

        public string? CutReason { get; }
    }
}
