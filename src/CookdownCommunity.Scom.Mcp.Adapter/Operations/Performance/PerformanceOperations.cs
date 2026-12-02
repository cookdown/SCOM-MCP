using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using CookdownCommunity.Scom.Mcp.Adapter.Connection;
using CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Performance;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Performance;

/// <summary>
/// The performance operations area (story 012): the object, its computer, the object set, then
/// <see cref="PerformanceReads"/> for the series and their freshness, then the empty explanation.
/// It caches nothing (research R9): class and relationship lookups go through the SDK's own
/// configuration cache. Story 013 adds one series' history: the object, the series, the retention,
/// then <see cref="PerformanceDataReads"/> for the samples and the collection, then
/// <see cref="PerformanceRollup"/>.
/// </summary>
internal sealed class PerformanceOperations : BaseManagementGroupOperation, IPerformanceOperations
{
    /// <summary>The <c>computer.reason</c> when a hosting parent on the way up is not the only one (research R2).</summary>
    internal const string SeveralHostsReason = "The object has more than one hosting parent, so no single computer was found. The object is read alone.";

    /// <summary>The <c>computer.reason</c> when the top-level host is not a computer and none of its containment parents is one (research R2).</summary>
    internal const string NoComputerReason = "The object's top-level host is not a computer, and none of that host's containment parents is a computer. The object is read alone.";

    /// <summary>The <c>computer.reason</c> when the top-level host is not a computer and several of its containment parents are (research R2).</summary>
    internal const string SeveralComputersReason = "The object's top-level host is not a computer, and more than one of that host's containment parents is a computer, as for a clustered instance. The object is read alone.";

    /// <summary>The <c>empty.note</c> for an object that is not a <c>System.Computer</c> (research R7).</summary>
    internal const string EmptyNote = "SCOM holds no performance data for this object. performanceRulesTargeting counts the performance-collection rules that target its classes; such a rule may still be disabled, overridden or not yet run.";

    /// <summary>The <c>empty.note</c> for a <c>System.Computer</c>, with the <c>scope: computer</c> hint (research R7).</summary>
    internal const string EmptyComputerNote = "SCOM holds no performance data for this computer object. performanceRulesTargeting counts the performance-collection rules that target its classes. A computer's processor, memory, disk and network counters are recorded on its operating system, logical disks and network adapters: call again with scope computer.";

    /// <summary>The <c>window.note</c> when the window starts more than the retention period ago (story 013 research R4, 013-Q5).</summary>
    internal const string GroomedNote = "The window starts more than the retention period ago, so SCOM may already have groomed the older samples.";

    /// <summary>The <c>collection</c> part's reason when the rule has no interval parameter (story 013 research R6).</summary>
    internal const string NoIntervalReason = "The rule has no IntervalSeconds or Frequency parameter, so its collection interval is unknown.";

    /// <summary>The <c>collection</c> part's reason when a value is not a literal number; <c>{0}</c> is the parameter's name (story 013 research R6).</summary>
    internal const string NotLiteralReasonFormat = "The rule's {0} is not a literal number in its management pack, so its collection settings are unknown.";

    /// <summary>The class every computer derives from, looked up by name: <see cref="SystemClass"/> has no member for it (research R2).</summary>
    private const string ComputerClassCriteria = "Name = 'System.Computer'";

    public PerformanceOperations(ManagementGroupConnection connection)
        : base(connection)
    {
    }

    public PerformanceCounterList? ListPerformanceCounters(Guid objectId, string scope, string? nameFilter, int limit)
    {
        if (scope != PerformanceCounterScope.Object && scope != PerformanceCounterScope.Computer)
        {
            throw new ArgumentException("Expected " + PerformanceCounterScope.Object + " or " + PerformanceCounterScope.Computer + ".", nameof(scope));
        }

        if (nameFilter is not null
            && (nameFilter.Length < 1 || nameFilter.Length > PerformanceCounterLimits.MaximumNameFilterLength || nameFilter.Any(char.IsControl)))
        {
            throw new ArgumentException("Expected 1 to " + PerformanceCounterLimits.MaximumNameFilterLength + " characters, with no control characters.", nameof(nameFilter));
        }

        if (limit < 1 || limit > PerformanceCounterLimits.MaximumLimit)
        {
            throw new ArgumentOutOfRangeException(nameof(limit), limit, "Expected 1 to " + PerformanceCounterLimits.MaximumLimit + ".");
        }

        var group = Connection.Group;

        // 1. The object (R2, C08), unguarded as in story 007: its failure is the call's error.
        PartialMonitoringObject item;
        try
        {
            item = group.EntityObjects.GetObject<PartialMonitoringObject>(objectId, new ObjectQueryOptions());
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        // Every later part is guarded (R10): a failure leaves the part out and lists it.
        var unavailable = new List<UnavailablePart>();
        var requested = new PerformanceSetObject(item.Id, item.DisplayName ?? string.Empty, PerformanceCounterOwner.Requested);
        var set = new List<PerformanceSetObject> { requested };
        PerformanceComputer? computer = null;
        bool? objectsCut = null;

        // 2. For scope: computer, the computer (R2) and the set (R3).
        if (scope == PerformanceCounterScope.Computer)
        {
            PartialMonitoringObject? found = null;
            try
            {
                var outcome = FindComputer(item);
                computer = outcome.Computer;
                found = outcome.Object;
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.Computer, ex.Message, item.Id));
            }

            if (found is not null)
            {
                set = ReadSet(found, requested, unavailable, out objectsCut);
            }
        }

        // 3. The series read, then the filter, the order and the limit (R4, R5).
        SeriesRead? series = null;
        try
        {
            series = PerformanceReads.ReadSeries(group, set.Select(o => o.Id).ToList());
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Series, ex.Message));
        }

        IReadOnlyList<PerformanceCounterOwner> owners = new ReadOnlyCollection<PerformanceCounterOwner>(Array.Empty<PerformanceCounterOwner>());
        var matched = 0;
        var returned = 0;
        PerformanceCounterEmpty? empty = null;

        if (series is not null)
        {
            var selection = PerformanceReads.Select(series.Rows, set, nameFilter, limit);
            matched = selection.Matched;
            returned = selection.Returned.Count;
            owners = BuildOwners(selection.Returned, set, unavailable);

            // 6. For an empty scope: object result, the rule count (R7).
            if (scope == PerformanceCounterScope.Object && series.Rows.Count == 0)
            {
                empty = Explain(item, unavailable);
            }
        }

        return new PerformanceCounterList(
            item.Id,
            scope,
            owners,
            new PerformanceCounterTotals(set.Count, series?.Rows.Count ?? 0, matched, returned),
            matched > returned,
            nameFilter: nameFilter,
            computer: computer,
            objectsCut: objectsCut,
            seriesCut: series is not null && series.Cut ? true : (bool?)null,
            empty: empty,
            unavailable: unavailable.Count == 0 ? null : new ReadOnlyCollection<UnavailablePart>(unavailable));
    }

    public PerformanceDataOutcome GetPerformanceData(PerformanceDataRequest request)
    {
        if (request is null)
        {
            throw new ArgumentNullException(nameof(request));
        }

        if (request.ObjectId == Guid.Empty)
        {
            throw new ArgumentException("Expected an object GUID that is not empty.", nameof(request));
        }

        if (request.SeriesId == Guid.Empty)
        {
            throw new ArgumentException("Expected a series GUID that is not empty.", nameof(request));
        }

        if (request.Bucket != PerformanceBucket.Auto && !PerformanceBucket.Sizes.Any(s => s.Key == request.Bucket))
        {
            throw new ArgumentException("Expected " + PerformanceBucket.Auto + " or one of " + string.Join(", ", PerformanceBucket.Sizes.Select(s => s.Key)) + ", in lower case.", nameof(request));
        }

        if (request.From > request.To || request.To > request.NowUtc)
        {
            throw new ArgumentException("Expected from no later than to, and to no later than now.", nameof(request));
        }

        var group = Connection.Group;

        // 1. The object (story 013 R3), as story 007 reads it; its other failures are the call's error.
        PartialMonitoringObject item;
        try
        {
            item = group.EntityObjects.GetObject<PartialMonitoringObject>(request.ObjectId, new ObjectQueryOptions());
        }
        catch (ObjectNotFoundException)
        {
            return new PerformanceDataOutcome(PerformanceDataOutcome.NoObject);
        }

        // 2. The series by ID.
        var series = PerformanceDataReads.ReadSeries(group, request.SeriesId);
        if (series is null)
        {
            return new PerformanceDataOutcome(PerformanceDataOutcome.NoSeries);
        }

        // 3. The owner check, with the owner's name read the same way; null when that read fails.
        var ownerId = series.MonitoringObjectId;
        if (ownerId != request.ObjectId)
        {
            string? ownerName = null;
            try
            {
                ownerName = NullIfEmpty(group.EntityObjects.GetObject<PartialMonitoringObject>(ownerId, new ObjectQueryOptions()).DisplayName);
            }
            catch (Exception)
            {
                ownerName = null;
            }

            return new PerformanceDataOutcome(PerformanceDataOutcome.WrongOwner, ownerId: ownerId, ownerDisplayName: ownerName);
        }

        // 4. The retention (R4), then the window check before any sample is read (013-Q4).
        var (retentionDays, retentionSource) = PerformanceDataReads.ReadRetention(group);
        var windowDays = (request.To - request.From).TotalDays;
        if (windowDays > retentionDays)
        {
            return new PerformanceDataOutcome(PerformanceDataOutcome.OverRetention, windowDays: windowDays, retentionDays: retentionDays);
        }

        // R8: a window that not even the largest size fits is refused before any sample is read.
        var largest = PerformanceBucket.Sizes[PerformanceBucket.Sizes.Count - 1].Value;
        if (PerformanceRollup.BucketCount(request.From, request.To, largest) > PerformanceDataLimits.MaximumPoints)
        {
            return new PerformanceDataOutcome(PerformanceDataOutcome.NoBucketFits, windowDays: windowDays);
        }

        // 5. The samples in chunks (R5); a failed read is the call's error.
        var samples = PerformanceDataReads.ReadSamples(series, request.From, request.To);

        // 6. The collection (R6); any failure lists the part with the object's ID.
        var unavailable = new List<UnavailablePart>();
        PerformanceCollection? collection = null;
        try
        {
            var read = PerformanceDataReads.ReadCollection(group, item, series.RuleId);
            collection = read.Collection;
            if (read.Reason is not null)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.Collection, read.Reason, item.Id));
            }
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Collection, ex.Message, item.Id));
        }

        // 7. The rollup (R8 to R11). The window was checked above, so a null here is not expected.
        var rollup = PerformanceRollup.Compute(request.From, request.To, samples.Samples, request.Bucket, collection?.IntervalSeconds, samples.TruncatedChunks);
        if (rollup is null)
        {
            return new PerformanceDataOutcome(PerformanceDataOutcome.NoBucketFits, windowDays: windowDays);
        }

        var note = request.From < request.NowUtc.AddDays(-retentionDays) ? GroomedNote : null;
        var mayStillArrive = request.To >= request.NowUtc.AddMinutes(-PerformanceDataLimits.LateDataMinutes);

        var info = new PerformanceSeriesInfo(
            series.Id,
            new ObjectRef(item.Id, item.DisplayName ?? string.Empty),
            series.ObjectName ?? string.Empty,
            series.CounterName ?? string.Empty,
            series.InstanceName ?? string.Empty,
            new PerformanceRuleRef(series.RuleId, displayName: NullIfEmpty(series.RuleDisplayName)));

        var data = new PerformanceData(
            info,
            PerformanceData.OperationalDatabase,
            new PerformanceWindow(request.From, request.To, retentionDays, retentionSource, note: note),
            rollup.State,
            rollup.Summary,
            rollup.Bucket,
            request.Bucket,
            rollup.Points,
            rollup.PartialBuckets,
            rollup.Gaps,
            mayStillArrive,
            samples.TruncatedChunk is not null,
            collection: collection,
            truncatedChunk: samples.TruncatedChunk,
            unavailable: unavailable.Count == 0 ? null : new ReadOnlyCollection<UnavailablePart>(unavailable));

        return new PerformanceDataOutcome(PerformanceDataOutcome.KindData, data: data);
    }

    /// <summary>
    /// R2: the hosting walk one level at a time, then the top-level host's class, then, when it is
    /// not a computer, its containment parents. The block is the computer, or only the reason when
    /// no single computer was found, with the computer object to read the set from. Failures
    /// propagate, and the caller lists <c>computer</c>.
    /// </summary>
    private (PerformanceComputer Computer, PartialMonitoringObject? Object) FindComputer(PartialMonitoringObject item)
    {
        var group = Connection.Group;
        var hosting = group.EntityTypes.GetRelationshipClass(SystemRelationship.Hosting);

        // 1. The hosting walk. C10: TraversalDepth.Recursive is not the hosting chain, so one level
        // at a time. No row is the top-level host; two or more stop the walk.
        var top = item;
        var seen = new HashSet<Guid> { item.Id };
        while (true)
        {
            var parents = ReadParents(top.Id, hosting);
            if (parents.Count == 0)
            {
                break;
            }

            if (parents.Count > 1)
            {
                return (new PerformanceComputer(reason: SeveralHostsReason), null);
            }

            var parent = parents[0];
            if (!seen.Add(parent.Id))
            {
                throw new InvalidOperationException("SCOM's hosting relationships loop back to object " + parent.Id.ToString("D") + ".");
            }

            top = parent;
        }

        // 2. System.Computer, read on each call.
        var computerClass = ReadComputerClass();

        // 3. A computer at the top: an object that is itself a computer is its own top-level host.
        if (top.IsInstanceOf(computerClass))
        {
            return (new PerformanceComputer(top.Id, top.DisplayName ?? string.Empty, PerformanceComputer.Hosting), top);
        }

        // 4. Otherwise the top-level host's containment parents that are computers.
        var containment = group.EntityTypes.GetRelationshipClass(SystemRelationship.Containment);
        var computers = ReadParents(top.Id, containment)
            .GroupBy(p => p.Id)
            .Select(g => g.First())
            .Where(p => p.IsInstanceOf(computerClass))
            .ToList();

        if (computers.Count == 0)
        {
            return (new PerformanceComputer(reason: NoComputerReason), null);
        }

        if (computers.Count > 1)
        {
            return (new PerformanceComputer(reason: SeveralComputersReason), null);
        }

        var found = computers[0];
        return (new PerformanceComputer(found.Id, found.DisplayName ?? string.Empty, PerformanceComputer.Containment), found);
    }

    /// <summary>R2: the one-level parents of an object over a relationship, derived relationships included, deleted rows dropped.</summary>
    private IReadOnlyList<PartialMonitoringObject> ReadParents(Guid id, ManagementPackRelationship relationship)
    {
        return Connection.Group.EntityObjects
            .GetRelationshipObjectsWhereTarget<PartialMonitoringObject>(
                id, relationship, DerivedClassTraversalDepth.Recursive, TraversalDepth.OneLevel, new ObjectQueryOptions())
            .Where(r => !r.IsDeleted)
            .Select(r => r.SourceObject)
            .ToList()
            .AsReadOnly();
    }

    /// <summary>R2: <c>System.Computer</c> by name, which must return exactly one class.</summary>
    private ManagementPackClass ReadComputerClass()
    {
        var classes = Connection.Group.EntityTypes.GetClasses(new ManagementPackClassCriteria(ComputerClassCriteria));
        if (classes.Count != 1)
        {
            throw new InvalidOperationException("SCOM returned " + classes.Count + " classes named System.Computer.");
        }

        return classes[0];
    }

    /// <summary>
    /// R3: the computer, the requested object when it isn't the computer, then the computer's
    /// containment subtree in the walk's order without the requested object, at most
    /// <see cref="PerformanceCounterLimits.MaximumObjects"/>. A failed walk lists <c>subtree</c>
    /// with the computer's ID, and the set is the requested object and the computer.
    /// </summary>
    private List<PerformanceSetObject> ReadSet(
        PartialMonitoringObject computer,
        PerformanceSetObject requested,
        List<UnavailablePart> unavailable,
        out bool? objectsCut)
    {
        objectsCut = null;
        var set = new List<PerformanceSetObject>();

        if (computer.Id == requested.Id)
        {
            set.Add(requested);
        }
        else
        {
            set.Add(new PerformanceSetObject(computer.Id, computer.DisplayName ?? string.Empty, PerformanceCounterOwner.Computer));
            set.Add(requested);
        }

        IReadOnlyList<(PartialMonitoringObject Item, int Depth)> subtree;
        try
        {
            var containment = Connection.Group.EntityTypes.GetRelationshipClass(SystemRelationship.Containment);
            subtree = ObjectSubtree.Read(Connection.Group, computer.Id, containment);
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Subtree, ex.Message, computer.Id));
            return set;
        }

        var rest = subtree
            .Where(f => f.Item.Id != requested.Id)
            .Select(f => new PerformanceSetObject(f.Item.Id, f.Item.DisplayName ?? string.Empty, PerformanceCounterOwner.OnComputer))
            .ToList();

        var room = PerformanceCounterLimits.MaximumObjects - set.Count;
        if (rest.Count > room)
        {
            objectsCut = true;
        }

        set.AddRange(rest.Take(room));
        return set;
    }

    /// <summary>
    /// R6 and R8: groups the returned rows under their owners in order, with each owner's class
    /// from its first returned row and each row's freshness. A failed lookup or read is listed with
    /// the owner's ID and leaves only that part out.
    /// </summary>
    private IReadOnlyList<PerformanceCounterOwner> BuildOwners(
        IReadOnlyList<SeriesRow> returned,
        IReadOnlyList<PerformanceSetObject> set,
        List<UnavailablePart> unavailable)
    {
        var byId = set.ToDictionary(o => o.Id);
        var groups = new List<(PerformanceSetObject Owner, List<SeriesRow> Rows)>();
        foreach (var row in returned)
        {
            if (groups.Count == 0 || groups[groups.Count - 1].Owner.Id != row.OwnerId)
            {
                groups.Add((byId[row.OwnerId], new List<SeriesRow>()));
            }

            groups[groups.Count - 1].Rows.Add(row);
        }

        // 4. Each returned owner's class, through the SDK's configuration cache (R8).
        var classes = new List<ObjectClassRef?>(groups.Count);
        foreach (var (owner, rows) in groups)
        {
            try
            {
                var found = Connection.Group.EntityTypes.GetClass(rows[0].ClassId);
                classes.Add(new ObjectClassRef(found.Id, found.Name, displayName: NullIfEmpty(found.DisplayName)));
            }
            catch (Exception ex)
            {
                unavailable.Add(new UnavailablePart(UnavailablePart.Classes, ex.Message, owner.Id));
                classes.Add(null);
            }
        }

        // 5. The freshness of each returned row, in order, against one time read before the first (R6).
        var nowUtc = DateTime.UtcNow;
        var owners = new List<PerformanceCounterOwner>(groups.Count);
        for (var i = 0; i < groups.Count; i++)
        {
            var (owner, rows) = groups[i];
            var counters = new List<PerformanceCounter>(rows.Count);
            foreach (var row in rows)
            {
                Freshness? freshness = null;
                try
                {
                    freshness = PerformanceReads.ReadFreshness(row, nowUtc);
                }
                catch (Exception ex)
                {
                    unavailable.Add(new UnavailablePart(UnavailablePart.Freshness, ex.Message, owner.Id));
                }

                counters.Add(new PerformanceCounter(
                    row.Id,
                    row.ObjectName,
                    row.CounterName,
                    new PerformanceRuleRef(row.RuleId, displayName: NullIfEmpty(row.RuleDisplayName)),
                    instanceName: NullIfEmpty(row.InstanceName),
                    lastSample: freshness?.LastSample,
                    samples24h: freshness?.Samples,
                    samplesCut: freshness is not null && freshness.Cut ? true : (bool?)null));
            }

            owners.Add(new PerformanceCounterOwner(
                owner.Id,
                owner.DisplayName,
                owner.Relation,
                new ReadOnlyCollection<PerformanceCounter>(counters),
                @class: classes[i]));
        }

        return new ReadOnlyCollection<PerformanceCounterOwner>(owners);
    }

    /// <summary>
    /// R7: the performance-collection rules that target the object, filtered on the server by
    /// <c>CategoryOld</c> (C39), and the note, with the hint for a computer. A failed rule read
    /// keeps the note and lists <c>rules</c>; a failed <c>System.Computer</c> lookup gives the
    /// object's note and lists <c>computer</c>, both with the object's ID.
    /// </summary>
    private PerformanceCounterEmpty Explain(PartialMonitoringObject item, List<UnavailablePart> unavailable)
    {
        var isComputer = false;
        try
        {
            isComputer = item.IsInstanceOf(ReadComputerClass());
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Computer, ex.Message, item.Id));
        }

        int? rules = null;
        try
        {
            rules = Connection.Group.Monitoring
                .GetRules(item, new ManagementPackRuleCriteria("CategoryOld = '" + ManagementPackCategoryType.PerformanceCollection + "'"))
                .Count;
        }
        catch (Exception ex)
        {
            unavailable.Add(new UnavailablePart(UnavailablePart.Rules, ex.Message, item.Id));
        }

        return new PerformanceCounterEmpty(isComputer ? EmptyComputerNote : EmptyNote, performanceRulesTargeting: rules);
    }
}
