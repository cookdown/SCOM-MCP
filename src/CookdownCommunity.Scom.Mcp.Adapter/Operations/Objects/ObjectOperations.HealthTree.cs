using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Runtime.Caching;
using CookdownCommunity.Scom.Mcp.Core.Objects;
using CookdownCommunity.Scom.Mcp.Core.Workflows;
using Microsoft.EnterpriseManagement;
using Microsoft.EnterpriseManagement.Common;
using Microsoft.EnterpriseManagement.Configuration;
using Microsoft.EnterpriseManagement.Monitoring;
using static CookdownCommunity.Scom.Mcp.Adapter.Operations.ScomValues;

namespace CookdownCommunity.Scom.Mcp.Adapter.Operations.Objects;

internal sealed partial class ObjectOperations
{
    private readonly object _treeCacheLock = new();
    private MemoryCache? _treeMonitorCache;
    private int _treeCacheGeneration;

    public ObjectHealthTree? GetObjectHealthTree(Guid id, int limit)
    {
        if (limit is < HealthTreeLimits.Minimum or > HealthTreeLimits.Maximum)
        {
            throw new ArgumentOutOfRangeException(nameof(limit));
        }

        var group = Connection.Group;
        PartialMonitoringObject root;
        try
        {
            root = LoadExactObject(group, id);
        }
        catch (ObjectNotFoundException)
        {
            return null;
        }

        int generation;
        lock (_treeCacheLock)
        {
            generation = _treeCacheGeneration;
        }

        var readAt = DateTime.UtcNow;
        var elapsed = Stopwatch.StartNew();
        var hierarchy = ReadRootHierarchy(id, root.GetStateHierarchy);
        return new HealthTreeWalk(this, group, limit, generation, elapsed).Read(root, hierarchy, readAt);
    }

    private static HierarchyNode<MonitoringState> ReadRootHierarchy(Guid id, Func<HierarchyNode<MonitoringState>?> readHierarchy)
    {
        HierarchyNode<MonitoringState>? hierarchy;
        try
        {
            hierarchy = readHierarchy();
        }
        catch (ObjectNotFoundException ex)
        {
            // The object was already loaded. This SDK method uses this exception for absent state data.
            throw new InvalidOperationException($"Stored health is unavailable for object {id:D}. {ex.Message}", ex);
        }
        catch (InvalidDatabaseDataException ex)
        {
            throw new InvalidOperationException($"Stored health is unavailable for object {id:D}. {ex.Message}", ex);
        }

        return hierarchy?.Item is not null
            ? hierarchy
            : throw new InvalidOperationException($"Stored health is unavailable for object {id:D}. SCOM returned no state tree.");
    }

    public override void ClearCache()
    {
        _savedInventories.Clear();
        lock (_treeCacheLock)
        {
            _treeCacheGeneration++;
            _treeMonitorCache?.Dispose();
            _treeMonitorCache = null;
            base.ClearCache();
        }
    }

    private MonitorDefinition? GetCachedTreeMonitor(Guid id, int generation)
    {
        lock (_treeCacheLock)
        {
            return generation == _treeCacheGeneration
                ? (_treeMonitorCache?.Get(id.ToString("D")) as Lazy<MonitorDefinition>)?.Value
                : null;
        }
    }

    private void StoreTreeMonitor(Guid id, MonitorDefinition fresh, int generation)
    {
        lock (_treeCacheLock)
        {
            if (generation != _treeCacheGeneration)
            {
                return;
            }

            _treeMonitorCache ??= new MemoryCache("ObjectHealthTreeMonitors");
            var prior = _treeMonitorCache.AddOrGetExisting(
                id.ToString("D"), new Lazy<MonitorDefinition>(() => fresh),
                DateTimeOffset.UtcNow.AddSeconds(ConfigurationCacheSeconds)) as Lazy<MonitorDefinition>;
            if (prior is not null && !prior.Value.HasSameFacts(fresh))
            {
                MarkCacheDirty();
            }
        }
    }

    // A value tuple supplies structural comparison when two missing-only batches overlap.
    private readonly struct MonitorDefinition(
        string? name, string? displayName, string? kind, string? algorithm,
        string? algorithmParameter = null, string? memberInMaintenance = null, string? memberUnavailable = null)
    {
        private readonly (string? Name, string? DisplayName, string? Kind, string? Algorithm,
            string? AlgorithmParameter, string? MemberInMaintenance, string? MemberUnavailable) _fields =
            (name, displayName, kind, algorithm, algorithmParameter, memberInMaintenance, memberUnavailable);

        public string? Name => _fields.Name;
        public string? DisplayName => _fields.DisplayName;
        public string? Kind => _fields.Kind;
        public HealthTreeRollup? Rollup => _fields.Algorithm is string value
            ? new HealthTreeRollup(value, _fields.AlgorithmParameter, _fields.MemberInMaintenance, _fields.MemberUnavailable)
            : null;

        public bool HasSameFacts(MonitorDefinition other) => _fields.Equals(other._fields);
    }

    private sealed class HealthTreeWalk(
        ObjectOperations owner, EnterpriseManagementGroup group, int limit, int generation, Stopwatch elapsed)
    {
        private const int DependencyReadLimit = 50;
        private const int DependencyDeadlineSeconds = 30;
        private const int UnhealthyMemberLimit = 100;
        private const string DefinitionPart = "monitorDefinitions";
        private const string ObjectPart = "memberObjects";

        private static readonly HealthTreeCut NodeLimit = new("nodeLimit", "The node limit was reached.");
        private static readonly HealthTreeCut CallBudget = new("callBudget", "The dependency read budget was exhausted.");
        private static readonly HealthTreeCut TimedOut = new("timedOut", "The dependency read deadline expired.");
        private static readonly HealthTreeCut MemberLimit = new("memberLimit", "The dependency member limit was reached.");

        private readonly Dictionary<Guid, MonitorDefinition?> _definitions = new();
        private readonly Dictionary<Guid, string> _definitionFailures = new();
        private readonly HashSet<Guid> _missingNamesForOrdering = new();
        private readonly HashSet<Guid> _requestedObjects = new();
        private readonly Dictionary<Guid, HealthTreeObject> _objectFacts = new();
        private readonly Dictionary<(Guid ObjectId, Guid MonitorId), KeptNode> _byKey = new();
        private readonly List<KeptNode> _nodes = new();
        private readonly List<UnavailablePart> _unavailable = new();
        private int _dependencyReads;

        internal ObjectHealthTree Read(PartialMonitoringObject root, HierarchyNode<MonitoringState> hierarchy, DateTime readAt)
        {
            var rootFacts = ObjectFacts(root, StateName(hierarchy.Item.HealthState));
            _requestedObjects.Add(root.Id);

            var nextHop = new List<(KeptNode? Parent, IReadOnlyList<HierarchyNode<MonitoringState>> Roots)>
            {
                (null, new[] { hierarchy }),
            };
            while (nextHop.Count != 0)
            {
                ReadDefinitions(nextHop.SelectMany(groupOfRoots => groupOfRoots.Roots));
                var first = _nodes.Count;
                WalkHop(nextHop);
                ReadMemberObjects(first);
                nextHop = ReadDependencies(first);
            }

            return ProjectResult(rootFacts, readAt);
        }

        private ObjectHealthTree ProjectResult(HealthTreeObject rootFacts, DateTime readAt)
        {
            RecordDefinitionFailures();
            var nodes = _nodes.Select(ProjectNode).ToArray();
            var paths = _nodes.Where(node => node.Cut is not null || IsDeepest(node)).Select(ProjectPath).ToArray();
            var memberObjects = _nodes.Select(node => node.State.ObjectId).Distinct()
                .Where(id => id != rootFacts.Id)
                .Select(id => _objectFacts.TryGetValue(id, out var facts) ? facts : new HealthTreeObject(id))
                .ToArray();
            return new ObjectHealthTree(rootFacts, readAt,
                _unavailable.Count == 0 && _nodes.All(node => node.Cut is null),
                nodes, paths, memberObjects, _unavailable.Count == 0 ? null : _unavailable.ToArray());
        }

        private void WalkHop(List<(KeptNode? Parent, IReadOnlyList<HierarchyNode<MonitoringState>> Roots)> groups)
        {
            var queue = new Queue<(KeptNode? Parent, HierarchyNode<MonitoringState> Tree)>();
            foreach (var (parent, roots) in groups)
            {
                // The first hop contains the root even when it is healthy.
                var ordered = parent is null ? roots : Order(roots);
                if (parent is not null && ordered.Count > UnhealthyMemberLimit)
                {
                    parent.Cut ??= MemberLimit;
                    ordered = ordered.Take(UnhealthyMemberLimit).ToArray();
                }

                foreach (var tree in ordered)
                {
                    queue.Enqueue((parent, tree));
                }
            }

            while (queue.Count != 0)
            {
                var (parent, tree) = queue.Dequeue();
                var state = tree.Item;
                var key = (state.ObjectId, state.MonitorId);
                if (_byKey.TryGetValue(key, out var existing))
                {
                    if (parent is not null && existing.Number != 1 && !existing.Parents.Contains(parent.Number))
                    {
                        existing.Parents.Add(parent.Number);
                    }

                    continue;
                }

                if (_nodes.Count == limit)
                {
                    if (parent is not null)
                    {
                        parent.Cut ??= NodeLimit;
                    }

                    continue;
                }

                var node = new KeptNode(_nodes.Count + 1, state);
                if (parent is not null)
                {
                    node.Parents.Add(parent.Number);
                }

                _nodes.Add(node);
                _byKey.Add(key, node);
                if (!Unhealthy(state.HealthState) || state is ExternalRollupMonitoringState)
                {
                    continue;
                }

                var children = Order(UnhealthyNodes(tree.ChildNodes));
                node.HasUnhealthyChildren = children.Count != 0;
                foreach (var child in children)
                {
                    queue.Enqueue((node, child));
                }
            }
        }

        private List<(KeptNode? Parent, IReadOnlyList<HierarchyNode<MonitoringState>> Roots)> ReadDependencies(int first)
        {
            var next = new List<(KeptNode?, IReadOnlyList<HierarchyNode<MonitoringState>>)>();
            // Number this hop before reading its dependency peers. A peer read
            // consumes the read budget, but its members use slots in the next hop.
            for (var index = first; index < _nodes.Count; index++)
            {
                var node = _nodes[index];
                if (node.State is not ExternalRollupMonitoringState dependency || !Unhealthy(dependency.HealthState))
                {
                    continue;
                }

                node.Cut ??= _nodes.Count == limit ? NodeLimit
                    : _dependencyReads == DependencyReadLimit ? CallBudget
                    : elapsed.Elapsed.TotalSeconds >= DependencyDeadlineSeconds ? TimedOut
                    : null;
                if (node.Cut is not null)
                {
                    continue;
                }

                IList<HierarchyNode<MonitoringState>> members;
                _dependencyReads++;
                try
                {
                    members = dependency.GetExternalStateHierarchies()
                        ?? throw new InvalidOperationException("SCOM returned no dependency member list.");
                }
                catch (Exception ex)
                {
                    node.Cut = new HealthTreeCut("failed", ex.Message);
                    continue;
                }

                node.MemberCount = members.Count;
                var unhealthy = UnhealthyNodes(members).ToArray();
                node.HasUnhealthyChildren = unhealthy.Length != 0;
                if (unhealthy.Length != 0)
                {
                    next.Add((node, unhealthy));
                }
            }

            return next;
        }

        private IReadOnlyList<HierarchyNode<MonitoringState>> Order(IEnumerable<HierarchyNode<MonitoringState>> candidates)
        {
            var rows = candidates.ToArray();
            foreach (var stateGroup in rows.GroupBy(row => row.Item.HealthState))
            {
                if (stateGroup.Count() > 1)
                {
                    foreach (var row in stateGroup)
                    {
                        if (_definitions[row.Item.MonitorId]?.Name is null)
                        {
                            _missingNamesForOrdering.Add(row.Item.MonitorId);
                        }
                    }
                }
            }

            return rows.OrderBy(row => row.Item.HealthState == HealthState.Error ? 0 : 1)
                .ThenBy(row => _definitions[row.Item.MonitorId]?.Name is null)
                .ThenBy(row => _definitions[row.Item.MonitorId]?.Name, StringComparer.Ordinal)
                .ThenBy(row => row.Item.ObjectId.ToString("D"), StringComparer.Ordinal)
                .ThenBy(row => row.Item.MonitorId.ToString("D"), StringComparer.Ordinal)
                .ToArray();
        }

        private void ReadDefinitions(IEnumerable<HierarchyNode<MonitoringState>> roots)
        {
            var stack = new Stack<HierarchyNode<MonitoringState>>(roots);
            var visited = new HashSet<HierarchyNode<MonitoringState>>();
            var missing = new List<Guid>();
            while (stack.Count != 0)
            {
                var tree = stack.Pop();
                if (!visited.Add(tree))
                {
                    continue;
                }

                var state = tree.Item;
                if (!_definitions.ContainsKey(state.MonitorId))
                {
                    var cached = owner.GetCachedTreeMonitor(state.MonitorId, generation);
                    _definitions.Add(state.MonitorId, cached);
                    if (cached is null)
                    {
                        missing.Add(state.MonitorId);
                    }
                }

                if (Unhealthy(state.HealthState) && state is not ExternalRollupMonitoringState)
                {
                    foreach (var child in UnhealthyNodes(tree.ChildNodes))
                    {
                        stack.Push(child);
                    }
                }
            }

            if (missing.Count == 0)
            {
                return;
            }

            var wanted = new HashSet<Guid>(missing);
            var criteria = "Id IN (" + string.Join(",", missing.Select(id => $"'{id:D}'")) + ")";
            string? failure = null;
            try
            {
                foreach (var row in group.Monitoring.GetMonitors(new ManagementPackMonitorCriteria(criteria)))
                {
                    if (!wanted.Contains(row.Id))
                    {
                        continue;
                    }

                    var definition = ToDefinition(row);
                    _definitions[row.Id] = definition;
                    owner.StoreTreeMonitor(row.Id, definition, generation);
                }
            }
            catch (Exception ex)
            {
                failure = ex.Message;
            }

            foreach (var id in missing)
            {
                if (_definitions[id] is null)
                {
                    _definitionFailures[id] = failure ?? $"SCOM omitted monitor definition {id:D}.";
                }
            }
        }

        private void ReadMemberObjects(int first)
        {
            var ids = _nodes.Skip(first).Select(node => node.State.ObjectId).Where(_requestedObjects.Add).ToList();
            if (ids.Count == 0)
            {
                return;
            }

            string? failure = null;
            try
            {
                var buffer = group.EntityObjects.GetObjectReader<PartialMonitoringObject>(ids, ObjectQueryOptions.Default);
                foreach (var member in buffer)
                {
                    _objectFacts[member.Id] = ObjectFacts(member);
                }
            }
            catch (Exception ex)
            {
                failure = ex.Message;
            }

            foreach (var id in ids.Where(id => !_objectFacts.ContainsKey(id)))
            {
                AddUnavailable(ObjectPart, failure ?? $"SCOM omitted member object {id:D}.");
            }
        }

        private void RecordDefinitionFailures()
        {
            foreach (var id in _nodes.Select(node => node.State.MonitorId).Concat(_missingNamesForOrdering).Distinct())
            {
                if (_definitions[id] is not { Name: not null, Kind: not null })
                {
                    AddUnavailable(DefinitionPart, _definitionFailures.TryGetValue(id, out var reason)
                        ? reason : $"SCOM omitted required facts for monitor {id:D}.");
                }
            }
        }

        private void AddUnavailable(string part, string reason)
        {
            if (!_unavailable.Any(row => row.Part == part && row.Reason == reason))
            {
                _unavailable.Add(new UnavailablePart(part, reason));
            }
        }

        private HealthTreeNode ProjectNode(KeptNode node)
        {
            var id = node.State.MonitorId;
            var definition = _definitions[id];
            var kind = node.State is ExternalRollupMonitoringState ? WorkflowDetail.DependencyMonitorType : definition?.Kind;
            return new HealthTreeNode(node.Number, node.State.ObjectId,
                new HealthTreeMonitor(id, definition?.Name, definition?.DisplayName, kind),
                StateName(node.State.HealthState), node.Number == 1 ? null : node.Parents.ToArray(),
                definition?.Rollup, node.MemberCount, node.Cut);
        }

        private HealthTreePath ProjectPath(KeptNode node)
        {
            var end = node.Cut is not null ? "cut" : "deepest";
            var numbers = new List<int> { node.Number };
            while (node.Parents.Count != 0)
            {
                node = _nodes[node.Parents[0] - 1];
                numbers.Add(node.Number);
            }

            numbers.Reverse();
            return new HealthTreePath(end, numbers.ToArray());
        }

        private static bool IsDeepest(KeptNode node) =>
            Unhealthy(node.State.HealthState) && !node.HasUnhealthyChildren;

        private static bool Unhealthy(HealthState state) => state is HealthState.Warning or HealthState.Error;

        private static IEnumerable<HierarchyNode<MonitoringState>> UnhealthyNodes(IEnumerable<HierarchyNode<MonitoringState>>? nodes) =>
            (nodes ?? Enumerable.Empty<HierarchyNode<MonitoringState>>())
                .Where(node => node?.Item is { } state && Unhealthy(state.HealthState));

        private static string StateName(HealthState state) => Enum.GetName(typeof(HealthState), state)
            ?? ((int)state).ToString(CultureInfo.InvariantCulture);

        private static HealthTreeObject ObjectFacts(PartialMonitoringObject item, string? state = null) =>
            new(item.Id, item.DisplayName ?? string.Empty, NullIfEmpty(item.Path), item.InMaintenanceMode, item.IsAvailable, state);

        private static MonitorDefinition ToDefinition(ManagementPackMonitor monitor)
        {
            var name = NullIfEmpty(monitor.Name);
            var displayName = NullIfEmpty(monitor.DisplayName);
            var kind = MonitorKind(monitor);
            return monitor switch
            {
                ManagementPackAggregateMonitor aggregate => new MonitorDefinition(name, displayName, kind, aggregate.Algorithm.ToString()),
                ManagementPackDependencyMonitor dependency => new MonitorDefinition(name, displayName, kind,
                    dependency.Algorithm.ToString(), NullIfEmpty(dependency.AlgorithmParameter),
                    dependency.MemberInMaintenance?.ToString(), dependency.MemberUnAvailable?.ToString()),
                _ => new MonitorDefinition(name, displayName, kind, null),
            };
        }

        private sealed class KeptNode(int number, MonitoringState state)
        {
            internal int Number { get; } = number;
            internal MonitoringState State { get; } = state;
            internal List<int> Parents { get; } = new();
            internal bool HasUnhealthyChildren { get; set; }
            internal int? MemberCount { get; set; }
            internal HealthTreeCut? Cut { get; set; }
        }
    }
}
